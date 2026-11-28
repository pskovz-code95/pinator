from __future__ import annotations

import re

import pytest
from fastapi.testclient import TestClient

from app import limiter
from app.main import create_app


@pytest.fixture
def client(tmp_path, monkeypatch):
    monkeypatch.setenv("DATABASE_PATH", str(tmp_path / "pinator.db"))
    monkeypatch.setenv("ADMIN_PASSWORD", "test-secret-9")
    monkeypatch.setenv("SESSION_SECRET", "test-session-secret-value")
    monkeypatch.setenv("PINATOR_ENV", "test")
    monkeypatch.setenv("SUBMISSIONS_PER_HOUR", "8")
    limiter.submissions.reset()
    limiter.reports.reset()
    limiter.logins.reset()
    with TestClient(create_app(), follow_redirects=False) as test_client:
        yield test_client


def csrf_from(html: str) -> str:
    match = re.search(r'name="csrf_token" value="([^"]+)"', html)
    assert match, html[:400]
    return match.group(1)


def login(client: TestClient) -> str:
    page = client.get("/admin/login")
    assert page.status_code == 200
    token = csrf_from(page.text)
    response = client.post(
        "/admin/login",
        data={"password": "test-secret-9", "csrf_token": token},
    )
    assert response.status_code == 303
    assert response.headers["location"] == "/admin"
    return token
