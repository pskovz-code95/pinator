from __future__ import annotations

from datetime import datetime, timedelta, timezone

import pytest

from app.db import rotation_index
from app.main import create_app
from app.settings import load_settings
from app.seed_quotes import SEED_QUOTES
from tests.conftest import csrf_from, login

BODO = SEED_QUOTES[0][0]
NIGHT = SEED_QUOTES[1][0]
CERVANTES = SEED_QUOTES[2][0]


def utc_today():
    return datetime.now(timezone.utc).date()


def test_rotation_vector_matches_ios_contract():
    from datetime import date

    assert (date(2026, 11, 28) - date(2020, 1, 1)).days == 2523
    assert rotation_index(date(2026, 11, 28), 10) == 3
    assert rotation_index(date(2020, 1, 1), 10) == 0
    assert rotation_index(date(2024, 2, 29), 7) == 1520 % 7


def test_health_and_seed(client):
    health = client.get("/api/health")
    assert health.status_code == 200
    assert health.json()["ok"] is True
    assert health.json()["approved"] == len(SEED_QUOTES)

    quotes = client.get("/api/v1/quotes")
    texts = [item["text"] for item in quotes.json()]
    assert BODO in texts
    assert NIGHT in texts
    assert CERVANTES in texts
    by_text = {item["text"]: item["author"] for item in quotes.json()}
    assert by_text[BODO] == "Бодо Шефер"
    assert by_text[NIGHT] is None
    assert by_text[CERVANTES] == "Miguel de Cervantes Saavedra"
    assert all("status" not in item for item in quotes.json())


def test_sync_is_stable_and_backfills_gaps(client):
    today = utc_today()
    first = client.get("/api/v1/sync", params={"date": today.isoformat()})
    assert first.status_code == 200
    body = first.json()
    assert body["date"] == today.isoformat()
    assert any(item["date"] == today.isoformat() for item in body["assignments"])
    assert body["quotes"]
    again = client.get("/api/v1/sync", params={"date": today.isoformat()})
    assert again.json()["assignments"] == body["assignments"]

    later = today + timedelta(days=2)
    filled = client.get("/api/v1/sync", params={"date": later.isoformat()})
    dates = [item["date"] for item in filled.json()["assignments"]]
    assert today.isoformat() in dates
    assert (today + timedelta(days=1)).isoformat() in dates
    assert later.isoformat() in dates
    today_again = client.get("/api/v1/sync", params={"date": today.isoformat()})
    original = next(item for item in body["assignments"] if item["date"] == today.isoformat())
    kept = next(item for item in today_again.json()["assignments"] if item["date"] == today.isoformat())
    assert kept == original


def test_rejects_far_and_garbage_dates(client):
    far = utc_today() + timedelta(days=30)
    assert client.get("/api/v1/sync", params={"date": far.isoformat()}).status_code == 422
    assert client.get("/api/v1/sync", params={"date": "2026-13-40"}).status_code == 422
    assert client.get("/api/v1/sync", params={"date": "28.11.2026"}).status_code == 422


def test_submission_validation_duplicate_and_moderation(client):
    short = client.post("/api/v1/submissions", json={"text": "коротко"})
    assert short.status_code == 422
    assert "10" in short.json()["detail"]

    created = client.post(
        "/api/v1/submissions",
        json={"text": "Своя мысль, которой ещё рано к читателям.", "author": "  "},
    )
    assert created.status_code == 201
    payload = created.json()
    assert payload["status"] == "pending"
    quote_id = payload["id"]

    listed = [item["id"] for item in client.get("/api/v1/quotes").json()]
    assert quote_id not in listed
    synced = client.get("/api/v1/sync", params={"date": utc_today().isoformat()}).json()
    assert quote_id not in [item["id"] for item in synced["quotes"]]
    assert all(item["quote"]["id"] != quote_id for item in synced["assignments"])

    duplicate = client.post(
        "/api/v1/submissions",
        json={"text": "  Своя   мысль, которой ещё рано к читателям. "},
    )
    assert duplicate.status_code == 409

    blocked = client.post(f"/admin/quotes/{quote_id}/approve", data={"csrf_token": "no"})
    assert blocked.status_code == 303
    assert blocked.headers["location"] == "/admin/login"

    token = login(client)
    approved = client.post(
        f"/admin/quotes/{quote_id}/approve",
        data={"csrf_token": token},
    )
    assert approved.status_code == 303
    assert quote_id in [item["id"] for item in client.get("/api/v1/quotes").json()]


def test_wrong_password_and_csrf(client):
    page = client.get("/admin/login")
    token = csrf_from(page.text)
    bad = client.post("/admin/login", data={"password": "not-the-password", "csrf_token": token})
    assert bad.status_code == 401
    assert "Неверный пароль" in bad.text

    login(client)
    denied = client.post("/admin/quotes/1/reject", data={"csrf_token": "wrong-token"})
    assert denied.status_code == 400


def test_reject_removes_quote_from_today(client):
    today = utc_today().isoformat()
    sync = client.get("/api/v1/sync", params={"date": today}).json()
    current = next(item for item in sync["assignments"] if item["date"] == today)
    quote_id = current["quote"]["id"]
    token = login(client)
    rejected = client.post(f"/admin/quotes/{quote_id}/reject", data={"csrf_token": token})
    assert rejected.status_code == 303
    again = client.get("/api/v1/sync", params={"date": today}).json()
    new_id = next(item for item in again["assignments"] if item["date"] == today)["quote"]["id"]
    assert new_id != quote_id
    assert quote_id not in [item["id"] for item in again["quotes"]]


def test_owner_adds_edits_and_cannot_delete_assigned_quote(client):
    token = login(client)
    added = client.post(
        "/admin/quotes",
        data={
            "csrf_token": token,
            "text": "Текст, который владелец публикует сам, без очереди.",
            "author": "Тайская пословица",
        },
    )
    assert added.status_code == 303
    quotes = client.get("/api/v1/quotes").json()
    own = next(item for item in quotes if item["text"].startswith("Текст, который владелец"))
    assert own["author"] == "Тайская пословица"

    page = client.get(f"/admin/quotes/{own['id']}")
    assert page.status_code == 200
    edited = client.post(
        f"/admin/quotes/{own['id']}",
        data={
            "csrf_token": token,
            "text": "Текст, который владелец чуть поправил после публикации.",
            "author": "Тайская пословица",
        },
    )
    assert edited.status_code == 303
    texts = [item["text"] for item in client.get("/api/v1/quotes").json()]
    assert "Текст, который владелец чуть поправил после публикации." in texts

    today = utc_today().isoformat()
    synced = client.get("/api/v1/sync", params={"date": today}).json()
    assigned_id = next(item for item in synced["assignments"] if item["date"] == today)["quote"]["id"]
    removed = client.post(
        f"/admin/quotes/{assigned_id}/delete",
        data={"csrf_token": token},
    )
    assert removed.headers["location"].endswith("msg=blocked")
    assert any(item["id"] == assigned_id for item in client.get("/api/v1/quotes").json())


def test_report_and_html_escaping(client):
    nasty = '<script>alert(1)</script> это не должно исполниться'
    created = client.post("/api/v1/submissions", json={"text": nasty})
    assert created.status_code == 201
    token = login(client)
    page = client.get("/admin?status=pending")
    assert "<script>alert" not in page.text
    assert "&lt;script&gt;" in page.text

    missing = client.post("/api/v1/reports", json={"quote_id": 999999, "reason": "spam"})
    assert missing.status_code == 404
    reported = client.post("/api/v1/reports", json={"quote_id": 1, "reason": "offensive"})
    assert reported.status_code == 201
    bad_reason = client.post("/api/v1/reports", json={"quote_id": 1, "reason": "whatever"})
    assert bad_reason.status_code == 422
    dashboard = client.get("/admin?status=approved")
    assert "Жалобы:" in dashboard.text


def test_export_requires_login(client):
    blocked = client.get("/admin/export.json")
    assert blocked.status_code == 303
    login(client)
    exported = client.get("/admin/export.json")
    assert exported.status_code == 200
    assert len(exported.json()["quotes"]) == len(SEED_QUOTES)


def test_rate_limit(tmp_path, monkeypatch):
    from app import limiter

    monkeypatch.setenv("DATABASE_PATH", str(tmp_path / "pinator.db"))
    monkeypatch.setenv("ADMIN_PASSWORD", "test-secret-9")
    monkeypatch.setenv("SESSION_SECRET", "test-session-secret-value")
    monkeypatch.setenv("PINATOR_ENV", "test")
    monkeypatch.setenv("SUBMISSIONS_PER_HOUR", "2")
    limiter.submissions.reset()
    from fastapi.testclient import TestClient

    with TestClient(create_app(), follow_redirects=False) as client:
        for index in range(2):
            response = client.post(
                "/api/v1/submissions",
                json={"text": f"Отдельная мысль номер {index} для проверки лимита."},
            )
            assert response.status_code == 201
        overflow = client.post(
            "/api/v1/submissions",
            json={"text": "Третья мысль уже не должна пройти в этот час."},
        )
        assert overflow.status_code == 429


def test_production_refuses_weak_secrets(monkeypatch):
    monkeypatch.setenv("PINATOR_ENV", "production")
    monkeypatch.setenv("ADMIN_PASSWORD", "pinator-dev")
    monkeypatch.setenv("SESSION_SECRET", "x" * 32)
    with pytest.raises(RuntimeError):
        load_settings()


def test_public_pages(client):
    home = client.get("/")
    assert home.status_code == 200
    assert "Пинатор" in home.text
    privacy = client.get("/privacy")
    assert privacy.status_code == 200
    assert "аккаунтов" in privacy.text
    support = client.get("/support")
    assert support.status_code == 200
    assert "Пожаловаться" in support.text
    assert "SUPPORT_EMAIL" not in support.text
    assert "User-agent" in client.get("/robots.txt").text
