"""HTTP API приложения и веб-модерация для владельца."""

from __future__ import annotations

import hmac
import logging
import secrets
from pathlib import Path

from urllib.parse import urlparse

from fastapi import FastAPI, Form, HTTPException, Request
from fastapi.exception_handlers import http_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.responses import HTMLResponse, JSONResponse, RedirectResponse, Response
from fastapi.templating import Jinja2Templates
from pydantic import BaseModel, Field
from starlette.middleware.sessions import SessionMiddleware

from app import limiter
from app.db import (
    add_report,
    assignment_count,
    connect,
    counts,
    delete_quote,
    drop_recent_assignments,
    ensure_assignments,
    blank_to_none,
    delete_support_method,
    export_payload,
    fetch_sync,
    insert_support_method,
    move_support_method,
    set_support_enabled,
    set_support_intro,
    find_duplicate,
    init_db,
    insert_quote,
    list_quotes,
    parse_day,
    quote_row,
    set_status,
    support_intro,
    support_methods,
    support_public,
    today_utc,
    update_quote_text,
    update_support_method,
)
from app.settings import Settings, load_settings

log = logging.getLogger("pinator")
TEMPLATES = Jinja2Templates(directory=str(Path(__file__).parent / "templates"))

SOURCE_LABEL = {
    "seed": "стартовый набор",
    "owner": "добавлена вами",
    "user": "от читателя",
}
REASON_LABEL = {
    "offensive": "оскорбление",
    "spam": "спам",
    "other": "другое",
}
MESSAGES = {
    "approved": "Цитата одобрена и может попасть в дневную выдачу.",
    "rejected": "Цитата снята. Сегодня и завтра она больше не выбирается.",
    "saved": "Текст сохранён.",
    "added": "Цитата сразу добавлена в ротацию.",
    "deleted": "Цитата удалена.",
    "blocked": "Нельзя удалить цитату, которая уже стоит на каком-то дне. Снимите её с ротации или поправьте текст.",
    "missing": "Цитата не найдена.",
    "duplicate": "Такая цитата уже есть.",
    "invalid": "Проверьте текст: от 10 до 800 символов, автор — до 80.",
    "support-saved": "Текст поддержки сохранён.",
    "support-added": "Способ поддержки добавлен.",
    "support-updated": "Способ поддержки сохранён.",
    "support-deleted": "Способ поддержки удалён.",
    "support-invalid": "Нужно название до 80 символов. Ссылка, если она есть, начинается с https://.",
}


class SubmissionIn(BaseModel):
    text: str = Field(min_length=1, max_length=2000)
    author: str | None = Field(default=None, max_length=200)


class ReportIn(BaseModel):
    quote_id: int
    reason: str = Field(min_length=1, max_length=40)


def clean_author(value: str | None) -> str | None:
    if value is None:
        return None
    author = " ".join(value.split())
    return author or None


def clean_text(value: str) -> str:
    lines = [" ".join(line.split()) for line in value.replace("\r\n", "\n").split("\n")]
    compact: list[str] = []
    blank = False
    for line in lines:
        if not line:
            if compact and not blank:
                compact.append("")
            blank = True
            continue
        blank = False
        compact.append(line)
    return "\n".join(compact).strip()


def validate_quote(text: str, author: str | None) -> tuple[str, str | None]:
    text = clean_text(text)
    author = clean_author(author)
    if len(text) < 10:
        raise HTTPException(status_code=422, detail="Напишите цитату целиком — хотя бы 10 символов.")
    if len(text) > 800:
        raise HTTPException(status_code=422, detail="Слишком длинный текст. Уложитесь в 800 символов.")
    if author and len(author) > 80:
        raise HTTPException(status_code=422, detail="Имя автора слишком длинное.")
    return text, author


def clean_support_fields(
    title: str, description: str, url: str, copy_value: str
) -> dict | None:
    name = " ".join(title.split())
    if not name or len(name) > 80:
        return None
    about = blank_to_none(description)
    if about and len(about) > 500:
        return None
    link = blank_to_none(url)
    if link:
        parsed = urlparse(link)
        if parsed.scheme not in {"http", "https"} or not parsed.netloc:
            return None
    value = blank_to_none(copy_value)
    if value and len(value) > 160:
        return None
    return {"title": name, "description": about, "url": link, "copy_value": value}


def client_ip(request: Request, settings: Settings) -> str:
    if settings.trust_proxy:
        forwarded = request.headers.get("x-forwarded-for", "")
        if forwarded:
            return forwarded.split(",")[0].strip() or "unknown"
    if request.client is None:
        return "unknown"
    return request.client.host


def ensure_csrf(request: Request) -> str:
    token = request.session.get("csrf")
    if not isinstance(token, str) or len(token) < 16:
        token = secrets.token_urlsafe(32)
        request.session["csrf"] = token
    return token


def check_csrf(request: Request, token: str) -> None:
    expected = request.session.get("csrf", "")
    if not isinstance(expected, str) or not secrets.compare_digest(expected, token or ""):
        raise HTTPException(status_code=400, detail="Сессия устарела. Обновите страницу и войдите снова.")


def logged_in(request: Request) -> bool:
    return bool(request.session.get("admin"))


def require_admin(request: Request) -> None:
    if not logged_in(request):
        raise HTTPException(status_code=401, detail="Нужно войти.")


def render(request: Request, name: str, status_code: int = 200, **context):
    context["request"] = request
    context["csrf_token"] = ensure_csrf(request)
    context["source_label"] = SOURCE_LABEL
    context["reason_label"] = REASON_LABEL
    try:
        response = TEMPLATES.TemplateResponse(request, name, context)
    except TypeError:
        response = TEMPLATES.TemplateResponse(name, context)
    response.status_code = status_code
    return response


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or load_settings()
    init_db(settings.database_path)
    if not settings.production and settings.admin_password == "pinator-dev":
        log.warning("Админка использует пароль разработки pinator-dev. Для публикации задайте ADMIN_PASSWORD.")

    app = FastAPI(title="Пинатор", docs_url="/docs", redoc_url=None)
    app.state.settings = settings
    app.add_middleware(
        SessionMiddleware,
        secret_key=settings.session_secret,
        session_cookie="pinator_session",
        max_age=14 * 24 * 3600,
        same_site="lax",
        https_only=settings.production,
    )

    @app.middleware("http")
    async def security_headers(request: Request, call_next):
        response = await call_next(request)
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["X-Frame-Options"] = "DENY"
        return response

    @app.exception_handler(RequestValidationError)
    async def validation_error(_request: Request, _exc: RequestValidationError):
        return JSONResponse(
            status_code=422,
            content={"detail": "Проверьте поля: нужен текст цитаты."},
        )

    @app.exception_handler(HTTPException)
    async def admin_auth_redirect(request: Request, exc: HTTPException):
        if exc.status_code == 401 and request.url.path.startswith("/admin"):
            return RedirectResponse("/admin/login", status_code=303)
        return await http_exception_handler(request, exc)

    @app.get("/api/health")
    def health():
        with connect(settings.database_path) as conn:
            approved = counts(conn)["approved"]
        return {"ok": True, "approved": approved}

    @app.get("/api/v1/support")
    def support_info():
        with connect(settings.database_path) as conn:
            return support_public(conn)

    @app.get("/api/v1/quotes")
    def public_quotes():
        with connect(settings.database_path) as conn:
            payload = fetch_sync(conn, today_utc())
        return payload["quotes"]

    @app.get("/api/v1/sync")
    def sync(date: str):
        try:
            day = parse_day(date)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        try:
            with connect(settings.database_path) as conn:
                ensure_assignments(conn, day, today_utc())
                return fetch_sync(conn, day)
        except LookupError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc

    @app.post("/api/v1/submissions", status_code=201)
    def submit(body: SubmissionIn, request: Request):
        ip = client_ip(request, settings)
        if not limiter.submissions.allow(f"sub:{ip}", settings.submissions_per_hour, 3600):
            raise HTTPException(
                status_code=429,
                detail="Слишком много отправок. Попробуйте через час.",
            )
        text, author = validate_quote(body.text, body.author)
        with connect(settings.database_path) as conn:
            if find_duplicate(conn, text):
                raise HTTPException(
                    status_code=409,
                    detail="Такая цитата уже есть и ждёт проверки или уже в ротации.",
                )
            quote_id = insert_quote(
                conn, text=text, author=author, status="pending", source="user"
            )
        log.info("submission %s queued", quote_id)
        return {"id": quote_id, "status": "pending"}

    @app.post("/api/v1/reports", status_code=201)
    def report(body: ReportIn, request: Request):
        if body.reason not in REASON_LABEL:
            raise HTTPException(status_code=422, detail="Неизвестная причина жалобы.")
        ip = client_ip(request, settings)
        if not limiter.reports.allow(f"rep:{ip}", 20, 3600):
            raise HTTPException(status_code=429, detail="Слишком много жалоб. Попробуйте позже.")
        with connect(settings.database_path) as conn:
            row = quote_row(conn, body.quote_id)
            if row is None or row["status"] != "approved":
                raise HTTPException(status_code=404, detail="Цитата не найдена.")
            add_report(conn, body.quote_id, body.reason)
        log.info("report on quote %s (%s)", body.quote_id, body.reason)
        return {"ok": True}

    @app.get("/", response_class=HTMLResponse)
    def home(request: Request):
        return render(request, "home.html", support_email=settings.support_email)

    @app.get("/privacy", response_class=HTMLResponse)
    def privacy(request: Request):
        return render(request, "privacy.html", support_email=settings.support_email)

    @app.get("/support", response_class=HTMLResponse)
    def support(request: Request):
        return render(request, "support.html", support_email=settings.support_email)

    @app.get("/robots.txt")
    def robots():
        return Response("User-agent: *\nDisallow: /admin\n", media_type="text/plain")

    @app.get("/admin/login", response_class=HTMLResponse)
    def login_form(request: Request):
        if logged_in(request):
            return RedirectResponse("/admin", status_code=303)
        return render(request, "login.html", error=None)

    @app.post("/admin/login")
    def login(request: Request, password: str = Form(...), csrf_token: str = Form(...)):
        check_csrf(request, csrf_token)
        ip = client_ip(request, settings)
        if not limiter.logins.allow(f"login:{ip}", 8, 15 * 60):
            return render(
                request,
                "login.html",
                error="Слишком много попыток. Подождите пятнадцать минут.",
                status_code=429,
            )
        ok = hmac.compare_digest(password.encode(), settings.admin_password.encode())
        if not ok:
            return render(request, "login.html", error="Неверный пароль.", status_code=401)
        request.session["admin"] = True
        return RedirectResponse("/admin", status_code=303)

    @app.post("/admin/logout")
    def logout(request: Request, csrf_token: str = Form(...)):
        check_csrf(request, csrf_token)
        request.session.clear()
        return RedirectResponse("/admin/login", status_code=303)

    @app.get("/admin", response_class=HTMLResponse)
    def dashboard(request: Request, status: str = "pending", msg: str = ""):
        require_admin(request)
        if status not in {"pending", "approved", "rejected"}:
            status = "pending"
        with connect(settings.database_path) as conn:
            rows = list_quotes(conn, status)
            totals = counts(conn)
        return render(
            request,
            "dashboard.html",
            status=status,
            rows=rows,
            totals=totals,
            notice=MESSAGES.get(msg, ""),
        )

    @app.post("/admin/quotes")
    def add_quote(
        request: Request,
        text: str = Form(...),
        author: str = Form(""),
        csrf_token: str = Form(...),
    ):
        require_admin(request)
        check_csrf(request, csrf_token)
        try:
            cleaned, author_value = validate_quote(text, author)
        except HTTPException:
            return RedirectResponse("/admin?status=approved&msg=invalid", status_code=303)
        with connect(settings.database_path) as conn:
            if find_duplicate(conn, cleaned):
                return RedirectResponse("/admin?status=approved&msg=duplicate", status_code=303)
            quote_id = insert_quote(
                conn,
                text=cleaned,
                author=author_value,
                status="approved",
                source="owner",
            )
        log.info("owner added quote %s", quote_id)
        return RedirectResponse("/admin?status=approved&msg=added", status_code=303)

    @app.get("/admin/quotes/{quote_id}", response_class=HTMLResponse)
    def edit_form(request: Request, quote_id: int):
        require_admin(request)
        with connect(settings.database_path) as conn:
            row = quote_row(conn, quote_id)
        if row is None:
            return RedirectResponse("/admin?msg=missing", status_code=303)
        return render(request, "edit.html", row=row)

    @app.post("/admin/quotes/{quote_id}")
    def edit_quote(
        request: Request,
        quote_id: int,
        text: str = Form(...),
        author: str = Form(""),
        csrf_token: str = Form(...),
    ):
        require_admin(request)
        check_csrf(request, csrf_token)
        try:
            cleaned, author_value = validate_quote(text, author)
        except HTTPException:
            return RedirectResponse("/admin?msg=invalid", status_code=303)
        with connect(settings.database_path) as conn:
            row = quote_row(conn, quote_id)
            if row is None:
                return RedirectResponse("/admin?msg=missing", status_code=303)
            other = find_duplicate(conn, cleaned)
            if other is not None and other["id"] != quote_id:
                return RedirectResponse(
                    f"/admin?status={row['status']}&msg=duplicate",
                    status_code=303,
                )
            update_quote_text(conn, quote_id, cleaned, author_value)
            status = row["status"]
        return RedirectResponse(f"/admin?status={status}&msg=saved", status_code=303)

    @app.post("/admin/quotes/{quote_id}/approve")
    def approve(request: Request, quote_id: int, csrf_token: str = Form(...)):
        require_admin(request)
        check_csrf(request, csrf_token)
        with connect(settings.database_path) as conn:
            row = quote_row(conn, quote_id)
            if row is None:
                return RedirectResponse("/admin?msg=missing", status_code=303)
            set_status(conn, quote_id, "approved")
        log.info("approved quote %s", quote_id)
        return RedirectResponse("/admin?status=approved&msg=approved", status_code=303)

    @app.post("/admin/quotes/{quote_id}/reject")
    def reject(request: Request, quote_id: int, csrf_token: str = Form(...)):
        require_admin(request)
        check_csrf(request, csrf_token)
        with connect(settings.database_path) as conn:
            row = quote_row(conn, quote_id)
            if row is None:
                return RedirectResponse("/admin?msg=missing", status_code=303)
            set_status(conn, quote_id, "rejected")
            drop_recent_assignments(conn, quote_id, today_utc())
        log.info("rejected quote %s", quote_id)
        return RedirectResponse("/admin?status=rejected&msg=rejected", status_code=303)

    @app.post("/admin/quotes/{quote_id}/delete")
    def remove(request: Request, quote_id: int, csrf_token: str = Form(...)):
        require_admin(request)
        check_csrf(request, csrf_token)
        with connect(settings.database_path) as conn:
            row = quote_row(conn, quote_id)
            if row is None:
                return RedirectResponse("/admin?msg=missing", status_code=303)
            if assignment_count(conn, quote_id):
                return RedirectResponse(
                    f"/admin?status={row['status']}&msg=blocked",
                    status_code=303,
                )
            delete_quote(conn, quote_id)
        log.info("deleted quote %s", quote_id)
        return RedirectResponse("/admin?status=rejected&msg=deleted", status_code=303)

    @app.get("/admin/support", response_class=HTMLResponse)
    def support_admin(request: Request, msg: str = ""):
        require_admin(request)
        with connect(settings.database_path) as conn:
            intro = support_intro(conn)
            methods = support_methods(conn)
        return render(
            request,
            "support_admin.html",
            intro=intro,
            methods=methods,
            notice=MESSAGES.get(msg, ""),
        )

    @app.post("/admin/support/intro")
    def save_support_intro(request: Request, intro: str = Form(""), csrf_token: str = Form(...)):
        require_admin(request)
        check_csrf(request, csrf_token)
        text = intro.replace("\r\n", "\n").strip()
        if len(text) > 2000:
            return RedirectResponse("/admin/support?msg=support-invalid", status_code=303)
        with connect(settings.database_path) as conn:
            set_support_intro(conn, text)
        return RedirectResponse("/admin/support?msg=support-saved", status_code=303)

    @app.post("/admin/support/methods")
    def add_support_method(
        request: Request,
        title: str = Form(...),
        description: str = Form(""),
        url: str = Form(""),
        copy_value: str = Form(""),
        csrf_token: str = Form(...),
    ):
        require_admin(request)
        check_csrf(request, csrf_token)
        cleaned = clean_support_fields(title, description, url, copy_value)
        if cleaned is None:
            return RedirectResponse("/admin/support?msg=support-invalid", status_code=303)
        with connect(settings.database_path) as conn:
            insert_support_method(conn, **cleaned)
        return RedirectResponse("/admin/support?msg=support-added", status_code=303)

    @app.post("/admin/support/methods/{method_id}")
    def edit_support_method(
        request: Request,
        method_id: int,
        title: str = Form(...),
        description: str = Form(""),
        url: str = Form(""),
        copy_value: str = Form(""),
        csrf_token: str = Form(...),
    ):
        require_admin(request)
        check_csrf(request, csrf_token)
        cleaned = clean_support_fields(title, description, url, copy_value)
        if cleaned is None:
            return RedirectResponse("/admin/support?msg=support-invalid", status_code=303)
        with connect(settings.database_path) as conn:
            if not update_support_method(conn, method_id, **cleaned):
                return RedirectResponse("/admin/support?msg=missing", status_code=303)
        return RedirectResponse("/admin/support?msg=support-updated", status_code=303)

    @app.post("/admin/support/methods/{method_id}/toggle")
    def toggle_support_method(
        request: Request,
        method_id: int,
        enabled: str = Form(...),
        csrf_token: str = Form(...),
    ):
        require_admin(request)
        check_csrf(request, csrf_token)
        with connect(settings.database_path) as conn:
            set_support_enabled(conn, method_id, enabled == "1")
        return RedirectResponse("/admin/support?msg=support-updated", status_code=303)

    @app.post("/admin/support/methods/{method_id}/move")
    def move_method(
        request: Request,
        method_id: int,
        direction: str = Form(...),
        csrf_token: str = Form(...),
    ):
        require_admin(request)
        check_csrf(request, csrf_token)
        step = -1 if direction == "up" else 1
        with connect(settings.database_path) as conn:
            move_support_method(conn, method_id, step)
        return RedirectResponse("/admin/support", status_code=303)

    @app.post("/admin/support/methods/{method_id}/delete")
    def remove_support_method(request: Request, method_id: int, csrf_token: str = Form(...)):
        require_admin(request)
        check_csrf(request, csrf_token)
        with connect(settings.database_path) as conn:
            delete_support_method(conn, method_id)
        return RedirectResponse("/admin/support?msg=support-deleted", status_code=303)

    @app.get("/admin/export.json")
    def export_json(request: Request):
        require_admin(request)
        with connect(settings.database_path) as conn:
            payload = export_payload(conn)
        return JSONResponse(
            payload,
            headers={"Content-Disposition": "attachment; filename=pinator-export.json"},
        )

    return app
