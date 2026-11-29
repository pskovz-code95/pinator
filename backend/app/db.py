"""SQLite: цитаты, очередь модерации, назначение цитаты на день.

День — это строка YYYY-MM-DD, которую присылает телефон (локальная дата
пользователя). Уже записанные дни не пересчитываются. Новый день получает
цитату по той же формуле, что и приложение без сети:

    (дата − 2020-01-01).days % число_одобренных_цитат

Индекс считается по id одобренных цитат по возрастанию. Вектор для сверки
с iOS: 2026-11-28 отстоит от 2020-01-01 на 2523 дня; 2523 % 10 = 3.
"""

from __future__ import annotations

import sqlite3
from contextlib import contextmanager
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Iterator

from app.seed_quotes import SEED_QUOTES

ANCHOR = date(2020, 1, 1)
MAX_BACKFILL_DAYS = 120

SCHEMA = """
CREATE TABLE IF NOT EXISTS quotes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    text TEXT NOT NULL,
    author TEXT,
    status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
    source TEXT NOT NULL CHECK (source IN ('seed', 'owner', 'user')),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    reviewed_at TEXT
);

CREATE TABLE IF NOT EXISTS daily_assignments (
    day TEXT PRIMARY KEY,
    quote_id INTEGER NOT NULL REFERENCES quotes(id),
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS reports (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    quote_id INTEGER NOT NULL REFERENCES quotes(id),
    reason TEXT NOT NULL,
    created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_quotes_status ON quotes(status);
CREATE INDEX IF NOT EXISTS idx_reports_quote ON reports(quote_id);

CREATE TABLE IF NOT EXISTS support_settings (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    intro TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS support_methods (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    description TEXT,
    url TEXT,
    copy_value TEXT,
    enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
    sort_order INTEGER NOT NULL,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
"""

SUPPORT_INTRO = (
    "Пинатор без рекламы и платной подписки. Сервер с цитатами и время на проверку "
    "чужих текстов держатся на поддержке читателей. Если дневная мысль была кстати, "
    "её можно отблагодарить удобным способом."
)
SUPPORT_EXAMPLE_TITLE = "Пример: номер карты (замените в админке)"


def utcnow() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def today_utc() -> date:
    return datetime.now(timezone.utc).date()


def rotation_index(day: date, count: int) -> int:
    if count <= 0:
        return 0
    return (day - ANCHOR).days % count


def normalize_text(text: str) -> str:
    return " ".join(text.split()).casefold()


@contextmanager
def connect(path: Path) -> Iterator[sqlite3.Connection]:
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=15)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    conn.execute("PRAGMA busy_timeout = 5000")
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def init_db(path: Path) -> None:
    with connect(path) as conn:
        conn.executescript(SCHEMA)
        count = conn.execute("SELECT COUNT(*) AS n FROM quotes").fetchone()["n"]
        if count == 0:
            now = utcnow()
            conn.executemany(
                """
                INSERT INTO quotes (text, author, status, source, created_at, updated_at, reviewed_at)
                VALUES (?, ?, 'approved', 'seed', ?, ?, ?)
                """,
                [(text, author, now, now, now) for text, author in SEED_QUOTES],
            )
        ensure_support(conn)


def quote_dict(row: sqlite3.Row) -> dict:
    return {"id": row["id"], "text": row["text"], "author": row["author"]}


def approved_ids(conn: sqlite3.Connection) -> list[int]:
    rows = conn.execute(
        "SELECT id FROM quotes WHERE status = 'approved' ORDER BY id ASC"
    ).fetchall()
    return [row["id"] for row in rows]


def parse_day(value: str) -> date:
    try:
        day = date.fromisoformat(value)
    except ValueError as exc:
        raise ValueError("Некорректная дата.") from exc
    if day.isoformat() != value:
        raise ValueError("Некорректная дата.")
    return day


def assignment_window(today: date) -> tuple[date, date]:
    return today - timedelta(days=1), today + timedelta(days=2)


def _insert_assignment(conn: sqlite3.Connection, day: date) -> None:
    ids = approved_ids(conn)
    if not ids:
        raise LookupError("Пока нет одобренных цитат.")
    quote_id = ids[rotation_index(day, len(ids))]
    conn.execute(
        """
        INSERT OR IGNORE INTO daily_assignments (day, quote_id, created_at)
        VALUES (?, ?, ?)
        """,
        (day.isoformat(), quote_id, utcnow()),
    )


def ensure_assignments(conn: sqlite3.Connection, target: date, today: date) -> None:
    """Заполняет пропуски от первого известного дня до target, но не глубже 120 дней.

    Дни за окном «вчера…послезавтра» не создаются, если их ещё не было:
    иначе любой запрос мог бы занять цитаты на произвольные даты.
    """
    earliest, latest = assignment_window(today)
    existing = [
        date.fromisoformat(row["day"])
        for row in conn.execute("SELECT day FROM daily_assignments").fetchall()
    ]
    if target < earliest or target > latest:
        if target not in existing:
            raise ValueError("Эту дату ещё нельзя открыть.")
        return

    if not existing:
        _insert_assignment(conn, target)
        return

    start = min(existing)
    if target < start:
        _insert_assignment(conn, target)
        start = target
    end = max(target, max(existing))
    if (end - start).days > MAX_BACKFILL_DAYS:
        start = end - timedelta(days=MAX_BACKFILL_DAYS)
    known = set(existing)
    cursor = start
    while cursor <= end:
        if cursor not in known:
            _insert_assignment(conn, cursor)
        cursor += timedelta(days=1)


def fetch_sync(conn: sqlite3.Connection, target: date) -> dict:
    quotes = [
        quote_dict(row)
        for row in conn.execute(
            """
            SELECT id, text, author FROM quotes
            WHERE status = 'approved'
            ORDER BY id ASC
            LIMIT 5000
            """
        ).fetchall()
    ]
    since = (target - timedelta(days=MAX_BACKFILL_DAYS)).isoformat()
    assignments = []
    rows = conn.execute(
        """
        SELECT a.day, q.id, q.text, q.author
        FROM daily_assignments a
        JOIN quotes q ON q.id = a.quote_id
        WHERE a.day <= ? AND a.day >= ?
        ORDER BY a.day ASC
        """,
        (target.isoformat(), since),
    ).fetchall()
    for row in rows:
        assignments.append(
            {
                "date": row["day"],
                "quote": {"id": row["id"], "text": row["text"], "author": row["author"]},
            }
        )
    return {"date": target.isoformat(), "quotes": quotes, "assignments": assignments}


def find_duplicate(conn: sqlite3.Connection, text: str) -> sqlite3.Row | None:
    wanted = normalize_text(text)
    rows = conn.execute(
        "SELECT id, text, status FROM quotes WHERE status != 'rejected'"
    ).fetchall()
    for row in rows:
        if normalize_text(row["text"]) == wanted:
            return row
    return None


def insert_quote(
    conn: sqlite3.Connection,
    *,
    text: str,
    author: str | None,
    status: str,
    source: str,
) -> int:
    now = utcnow()
    reviewed = now if status == "approved" else None
    cur = conn.execute(
        """
        INSERT INTO quotes (text, author, status, source, created_at, updated_at, reviewed_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        """,
        (text, author, status, source, now, now, reviewed),
    )
    return int(cur.lastrowid)


def set_status(conn: sqlite3.Connection, quote_id: int, status: str) -> None:
    now = utcnow()
    conn.execute(
        """
        UPDATE quotes
        SET status = ?, updated_at = ?, reviewed_at = ?
        WHERE id = ?
        """,
        (status, now, now, quote_id),
    )


def drop_recent_assignments(conn: sqlite3.Connection, quote_id: int, today: date) -> None:
    cutoff = (today - timedelta(days=1)).isoformat()
    conn.execute(
        "DELETE FROM daily_assignments WHERE quote_id = ? AND day >= ?",
        (quote_id, cutoff),
    )


def update_quote_text(
    conn: sqlite3.Connection, quote_id: int, text: str, author: str | None
) -> None:
    conn.execute(
        "UPDATE quotes SET text = ?, author = ?, updated_at = ? WHERE id = ?",
        (text, author, utcnow(), quote_id),
    )


def quote_row(conn: sqlite3.Connection, quote_id: int) -> sqlite3.Row | None:
    return conn.execute("SELECT * FROM quotes WHERE id = ?", (quote_id,)).fetchone()


def assignment_count(conn: sqlite3.Connection, quote_id: int) -> int:
    row = conn.execute(
        "SELECT COUNT(*) AS n FROM daily_assignments WHERE quote_id = ?",
        (quote_id,),
    ).fetchone()
    return int(row["n"])


def delete_quote(conn: sqlite3.Connection, quote_id: int) -> None:
    conn.execute("DELETE FROM reports WHERE quote_id = ?", (quote_id,))
    conn.execute("DELETE FROM quotes WHERE id = ?", (quote_id,))


def add_report(conn: sqlite3.Connection, quote_id: int, reason: str) -> None:
    conn.execute(
        "INSERT INTO reports (quote_id, reason, created_at) VALUES (?, ?, ?)",
        (quote_id, reason, utcnow()),
    )


def list_quotes(conn: sqlite3.Connection, status: str) -> list[sqlite3.Row]:
    return conn.execute(
        """
        SELECT q.*,
               (SELECT COUNT(*) FROM reports r WHERE r.quote_id = q.id) AS report_count
        FROM quotes q
        WHERE q.status = ?
        ORDER BY q.created_at DESC, q.id DESC
        LIMIT 200
        """,
        (status,),
    ).fetchall()


def counts(conn: sqlite3.Connection) -> dict[str, int]:
    result = {"pending": 0, "approved": 0, "rejected": 0, "reports": 0}
    for row in conn.execute(
        "SELECT status, COUNT(*) AS n FROM quotes GROUP BY status"
    ):
        result[row["status"]] = row["n"]
    result["reports"] = conn.execute("SELECT COUNT(*) AS n FROM reports").fetchone()["n"]
    return result


def export_payload(conn: sqlite3.Connection) -> dict:
    quotes = [dict(row) for row in conn.execute("SELECT * FROM quotes ORDER BY id")]
    assignments = [
        dict(row)
        for row in conn.execute("SELECT * FROM daily_assignments ORDER BY day")
    ]
    reports = [dict(row) for row in conn.execute("SELECT * FROM reports ORDER BY id")]
    settings = conn.execute("SELECT intro, updated_at FROM support_settings WHERE id = 1").fetchone()
    methods = [
        dict(row)
        for row in conn.execute(
            "SELECT * FROM support_methods ORDER BY sort_order ASC, id ASC"
        )
    ]
    return {
        "quotes": quotes,
        "assignments": assignments,
        "reports": reports,
        "support": {
            "intro": settings["intro"] if settings else "",
            "updated_at": settings["updated_at"] if settings else None,
            "methods": methods,
        },
    }


def ensure_support(conn: sqlite3.Connection) -> None:
    row = conn.execute("SELECT id FROM support_settings WHERE id = 1").fetchone()
    if row is not None:
        return
    now = utcnow()
    conn.execute(
        "INSERT INTO support_settings (id, intro, updated_at) VALUES (1, ?, ?)",
        (SUPPORT_INTRO, now),
    )
    conn.execute(
        """
        INSERT INTO support_methods
            (title, description, url, copy_value, enabled, sort_order, created_at, updated_at)
        VALUES (?, ?, NULL, ?, 1, 10, ?, ?)
        """,
        (
            SUPPORT_EXAMPLE_TITLE,
            "Образец. Удалите эту карточку и добавьте свой способ: карту, кошелёк или телефон.",
            "0000 0000 0000 0000",
            now,
            now,
        ),
    )


def blank_to_none(value: str | None) -> str | None:
    if value is None:
        return None
    cleaned = value.strip()
    return cleaned or None


def support_public(conn: sqlite3.Connection) -> dict:
    settings = conn.execute("SELECT intro FROM support_settings WHERE id = 1").fetchone()
    methods = []
    rows = conn.execute(
        """
        SELECT id, title, description, url, copy_value
        FROM support_methods
        WHERE enabled = 1
        ORDER BY sort_order ASC, id ASC
        """
    ).fetchall()
    for row in rows:
        methods.append(
            {
                "id": row["id"],
                "title": row["title"],
                "description": row["description"],
                "url": row["url"],
                "copy_value": row["copy_value"],
            }
        )
    return {"intro": settings["intro"] if settings else "", "methods": methods}


def support_methods(conn: sqlite3.Connection) -> list[sqlite3.Row]:
    return conn.execute(
        "SELECT * FROM support_methods ORDER BY sort_order ASC, id ASC"
    ).fetchall()


def support_intro(conn: sqlite3.Connection) -> str:
    row = conn.execute("SELECT intro FROM support_settings WHERE id = 1").fetchone()
    return row["intro"] if row else ""


def set_support_intro(conn: sqlite3.Connection, intro: str) -> None:
    conn.execute(
        "UPDATE support_settings SET intro = ?, updated_at = ? WHERE id = 1",
        (intro, utcnow()),
    )


def insert_support_method(
    conn: sqlite3.Connection,
    *,
    title: str,
    description: str | None,
    url: str | None,
    copy_value: str | None,
) -> int:
    now = utcnow()
    current = conn.execute("SELECT COALESCE(MAX(sort_order), 0) AS n FROM support_methods").fetchone()
    order = int(current["n"]) + 10
    cursor = conn.execute(
        """
        INSERT INTO support_methods
            (title, description, url, copy_value, enabled, sort_order, created_at, updated_at)
        VALUES (?, ?, ?, ?, 1, ?, ?, ?)
        """,
        (title, description, url, copy_value, order, now, now),
    )
    return int(cursor.lastrowid)


def update_support_method(
    conn: sqlite3.Connection,
    method_id: int,
    *,
    title: str,
    description: str | None,
    url: str | None,
    copy_value: str | None,
) -> bool:
    cursor = conn.execute(
        """
        UPDATE support_methods
        SET title = ?, description = ?, url = ?, copy_value = ?, updated_at = ?
        WHERE id = ?
        """,
        (title, description, url, copy_value, utcnow(), method_id),
    )
    return cursor.rowcount > 0


def set_support_enabled(conn: sqlite3.Connection, method_id: int, enabled: bool) -> bool:
    cursor = conn.execute(
        "UPDATE support_methods SET enabled = ?, updated_at = ? WHERE id = ?",
        (1 if enabled else 0, utcnow(), method_id),
    )
    return cursor.rowcount > 0


def delete_support_method(conn: sqlite3.Connection, method_id: int) -> bool:
    cursor = conn.execute("DELETE FROM support_methods WHERE id = ?", (method_id,))
    return cursor.rowcount > 0


def move_support_method(conn: sqlite3.Connection, method_id: int, direction: int) -> None:
    rows = conn.execute(
        "SELECT id FROM support_methods ORDER BY sort_order ASC, id ASC"
    ).fetchall()
    ids = [row["id"] for row in rows]
    if method_id not in ids:
        return
    index = ids.index(method_id)
    target = index + direction
    if target < 0 or target >= len(ids):
        return
    ids[index], ids[target] = ids[target], ids[index]
    now = utcnow()
    for position, item_id in enumerate(ids, start=1):
        conn.execute(
            "UPDATE support_methods SET sort_order = ?, updated_at = ? WHERE id = ?",
            (position * 10, now, item_id),
        )
