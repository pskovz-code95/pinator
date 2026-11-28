"""Настройки процесса. Секреты только из окружения, не из репозитория."""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

BACKEND_ROOT = Path(__file__).resolve().parents[1]
WEAK_PASSWORDS = {
    "",
    "change-me",
    "changeme",
    "pinator",
    "pinator-dev",
    "admin",
    "password",
    "secret",
}


@dataclass(frozen=True)
class Settings:
    env: str
    database_path: Path
    admin_password: str
    session_secret: str
    support_email: str
    submissions_per_hour: int
    trust_proxy: bool

    @property
    def production(self) -> bool:
        return self.env == "production"


def load_settings() -> Settings:
    env = os.environ.get("PINATOR_ENV", "development").strip().lower()
    database = Path(
        os.environ.get("DATABASE_PATH", str(BACKEND_ROOT / "data" / "pinator.db"))
    )
    password = os.environ.get("ADMIN_PASSWORD", "")
    secret = os.environ.get("SESSION_SECRET", "")
    email = os.environ.get("SUPPORT_EMAIL", "").strip()
    per_hour = int(os.environ.get("SUBMISSIONS_PER_HOUR", "8"))
    trust_proxy = os.environ.get("TRUST_PROXY", "").strip() in {"1", "true", "yes"}

    if env == "production":
        if len(password) < 10 or password.casefold() in WEAK_PASSWORDS:
            raise RuntimeError(
                "В production задайте ADMIN_PASSWORD длиной от 10 символов "
                "и не используйте шаблонный пароль вроде pinator-dev."
            )
        if len(secret) < 24 or secret.startswith("dev-"):
            raise RuntimeError(
                "В production задайте SESSION_SECRET — случайную строку от 24 символов."
            )
    else:
        if not password:
            password = "pinator-dev"
        if not secret:
            secret = "dev-session-secret-not-for-production"

    return Settings(
        env=env,
        database_path=database,
        admin_password=password,
        session_secret=secret,
        support_email=email,
        submissions_per_hour=max(1, per_hour),
        trust_proxy=trust_proxy,
    )
