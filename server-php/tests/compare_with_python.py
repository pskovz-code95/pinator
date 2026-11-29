#!/usr/bin/env python3
"""Сверяет ответы API PHP-сервера и Python-сервера на одинаковой стартовой базе.

Запуск из корня репозитория (нужны php-cli, php-sqlite3 и зависимости backend/requirements.txt):
    python3 server-php/tests/compare_with_python.py

Оба сервера стартуют с пустой базой, получают одну и ту же последовательность
запросов, которые делает iOS-приложение, и ответы сравниваются побайтно.
"""

from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
PHP_ROOT = REPO / "server-php"
BACKEND = REPO / "backend"


def free_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def wait(port: int) -> None:
    for _ in range(100):
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                return
        except OSError:
            time.sleep(0.1)
    raise RuntimeError(f"порт {port} не открылся")


def call(base: str, method: str, path: str, body: bytes | None = None) -> tuple[int, bytes, str]:
    req = urllib.request.Request(base + path, data=body, method=method)
    if body is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            return resp.status, resp.read(), resp.headers.get("Content-Type", "")
    except urllib.error.HTTPError as err:
        return err.code, err.read(), err.headers.get("Content-Type", "")


def main() -> int:
    tmp = Path(tempfile.mkdtemp(prefix="pinator-compare-"))
    py_port, php_port = free_port(), free_port()
    env = dict(os.environ)
    env.update(
        DATABASE_PATH=str(tmp / "py.db"),
        ADMIN_PASSWORD="test-secret-9",
        SESSION_SECRET="test-session-secret-value",
        PINATOR_ENV="test",
        SUBMISSIONS_PER_HOUR="50",
    )
    python = os.environ.get("PINATOR_PYTHON", sys.executable)
    py = subprocess.Popen(
        [python, "-m", "uvicorn", "app.main:create_app", "--factory", "--port", str(py_port), "--log-level", "warning"],
        cwd=BACKEND, env=env,
    )
    config = tmp / "config.php"
    config.write_text(
        "<?php return ['ADMIN_PASSWORD' => 'test-secret-9', 'SESSION_SECRET' => 'test-session-secret-value-0123', "
        f"'SUBMISSIONS_PER_HOUR' => 50, 'DB_DRIVER' => 'sqlite', 'DB_PATH' => '{tmp / 'php.sqlite'}'];"
    )
    php = subprocess.Popen(
        ["php", "-S", f"127.0.0.1:{php_port}", "index.php"],
        cwd=PHP_ROOT, env={**os.environ, "PINATOR_CONFIG": str(config)},
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    try:
        wait(py_port)
        wait(php_port)
        today = datetime.now(timezone.utc).date()
        d = lambda n: (today + timedelta(days=n)).isoformat()  # noqa: E731
        j = lambda obj: json.dumps(obj, ensure_ascii=False).encode()  # noqa: E731
        steps = [
            ("GET", "/api/health", None),
            ("GET", "/api/v1/quotes", None),
            ("GET", "/api/v1/support", None),
            ("GET", f"/api/v1/sync?date={d(0)}", None),
            ("GET", f"/api/v1/sync?date={d(0)}", None),
            ("GET", f"/api/v1/sync?date={d(2)}", None),
            ("GET", f"/api/v1/sync?date={d(-1)}", None),
            ("GET", f"/api/v1/sync?date={d(1)}", None),
            ("GET", f"/api/v1/sync?date={d(30)}", None),
            ("GET", "/api/v1/sync?date=2026-13-40", None),
            ("GET", "/api/v1/sync?date=28.11.2026", None),
            ("GET", "/api/v1/sync", None),
            ("POST", "/api/v1/submissions", j({"text": "коротко"})),
            ("POST", "/api/v1/submissions", j({"text": "Своя мысль, которой ещё рано к читателям.", "author": "  "})),
            ("POST", "/api/v1/submissions", j({"text": "  Своя   мысль, которой ещё рано к читателям. "})),
            ("POST", "/api/v1/submissions", j({"text": "Мысль\r\n\r\n\r\nс абзацами   и  пробелами.", "author": "  Автор   Имя "})),
            ("POST", "/api/v1/submissions", j({"text": "х" * 801})),
            ("POST", "/api/v1/submissions", j({"text": "Нормальный текст цитаты тут.", "author": "А" * 81})),
            ("POST", "/api/v1/submissions", j({"author": "x"})),
            ("POST", "/api/v1/submissions", b"not json"),
            ("POST", "/api/v1/submissions", j({"text": "Цитата без автора, null явно.", "author": None})),
            ("POST", "/api/v1/reports", j({"quote_id": 999999, "reason": "spam"})),
            ("POST", "/api/v1/reports", j({"quote_id": 1, "reason": "offensive"})),
            ("POST", "/api/v1/reports", j({"quote_id": 1, "reason": "whatever"})),
            ("POST", "/api/v1/reports", j({"quote_id": 37, "reason": "spam"})),
            ("POST", "/api/v1/reports", j({"reason": "spam"})),
            ("GET", "/api/v1/quotes", None),
            ("GET", f"/api/v1/sync?date={d(0)}", None),
            ("GET", "/api/health", None),
            ("GET", "/api/nope", None),
            ("POST", "/api/v1/sync", j({})),
        ]
        failures = 0
        for method, path, body in steps:
            a = call(f"http://127.0.0.1:{py_port}", method, path, body)
            b = call(f"http://127.0.0.1:{php_port}", method, path, body)
            same = a[0] == b[0] and a[1] == b[1] and a[2].split(";")[0] == b[2].split(";")[0]
            label = f"{method} {path[:60]}"
            if same:
                print(f"  same  {a[0]}  {label}  ({len(a[1])} байт)")
            else:
                failures += 1
                print(f"  DIFF  {label}\n    python {a[0]} {a[2]} {a[1][:300]!r}\n    php    {b[0]} {b[2]} {b[1][:300]!r}")
        print(f"\n{len(steps)} запросов, расхождений: {failures}")
        return 1 if failures else 0
    finally:
        py.terminate()
        php.terminate()


if __name__ == "__main__":
    sys.exit(main())
