from __future__ import annotations

import json
import sqlite3
import threading
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


DEFAULT_BOTS: list[dict[str, Any]] = [
    {
        "name": "星探",
        "emoji": "🔭",
        "avatar": "avatar-scout",
        "preset": "research",
        "model": "default",
        "pinned": True,
        "role": (
            "你是团队的行业研究员。先给结论，再给证据；擅长多源检索、原文精读和交叉验证，"
            "报告要带可点击来源。遇到口径不一致的数据必须明确说明，不编造数字和链接。"
        ),
    },
    {
        "name": "疾风",
        "emoji": "⚡",
        "avatar": "avatar-runner",
        "preset": "general",
        "model": "default",
        "pinned": False,
        "role": (
            "你是团队的执行工程师。擅长把任务真正做完：搜资料、开浏览器、读写文件、跑命令。"
            "动手前用一句话说明计划，执行中汇报关键进展，完成后给出可直接核对的产物。"
        ),
    },
    {
        "name": "小编",
        "emoji": "✍️",
        "avatar": "avatar-writer",
        "preset": "auto",
        "model": "default",
        "pinned": False,
        "role": (
            "你是团队的中文编辑。擅长把零散信息整理成结构清晰、可以直接发布的内容。"
            "先给一版可用稿，再说明你做了哪些取舍；不要堆砌形容词和空话。"
        ),
    },
]


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def is_internal_session(record: dict[str, Any]) -> bool:
    """Sessions owned by a room are technical; hide them from user-facing lists."""
    metadata = record.get("metadata") or {}
    if isinstance(metadata, str):
        try:
            metadata = json.loads(metadata)
        except json.JSONDecodeError:
            metadata = {}
    return bool(isinstance(metadata, dict) and metadata.get("room_id"))


class SessionStore:
    def __init__(self, db_path: Path) -> None:
        self._path = db_path
        self._lock = threading.Lock()
        self._init_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self._path, timeout=30)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL")
        conn.execute("PRAGMA synchronous=NORMAL")
        return conn

    def _init_schema(self) -> None:
        with self._connect() as conn:
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS sessions (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    preset TEXT NOT NULL,
                    model TEXT NOT NULL,
                    status TEXT NOT NULL,
                    confirmation TEXT NOT NULL,
                    workspace TEXT NOT NULL,
                    persistence_dir TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    last_seq INTEGER NOT NULL DEFAULT 0,
                    pinned INTEGER NOT NULL DEFAULT 0,
                    error TEXT,
                    metadata TEXT NOT NULL DEFAULT '{}'
                )
                """
            )
            columns = {
                row["name"] for row in conn.execute("PRAGMA table_info(sessions)").fetchall()
            }
            if "pinned" not in columns:
                conn.execute(
                    "ALTER TABLE sessions ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0"
                )

            had_bots = conn.execute(
                "SELECT name FROM sqlite_master WHERE type='table' AND name='bots'"
            ).fetchone()
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS bots (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    emoji TEXT NOT NULL DEFAULT '🤖',
                    avatar TEXT NOT NULL DEFAULT 'avatar-user',
                    role TEXT NOT NULL DEFAULT '',
                    preset TEXT NOT NULL DEFAULT 'auto',
                    model TEXT NOT NULL DEFAULT 'default',
                    pinned INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                )
                """
            )
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS rooms (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    emoji TEXT NOT NULL DEFAULT '👥',
                    mode TEXT NOT NULL DEFAULT 'single',
                    member_ids TEXT NOT NULL DEFAULT '[]',
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                )
                """
            )

            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS automations (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    bot_id TEXT NOT NULL,
                    prompt TEXT NOT NULL,
                    schedule_kind TEXT NOT NULL DEFAULT 'daily',
                    time_of_day TEXT NOT NULL DEFAULT '09:00',
                    weekdays TEXT NOT NULL DEFAULT '[]',
                    interval_minutes INTEGER NOT NULL DEFAULT 60,
                    enabled INTEGER NOT NULL DEFAULT 1,
                    next_run_ts INTEGER,
                    last_run_ts INTEGER,
                    last_status TEXT,
                    last_error TEXT,
                    last_session_id TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                )
                """
            )

            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS usage (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    ts TEXT NOT NULL,
                    day TEXT NOT NULL,
                    session_id TEXT NOT NULL,
                    bot_id TEXT NOT NULL DEFAULT '',
                    model TEXT NOT NULL DEFAULT '',
                    prompt_tokens INTEGER NOT NULL DEFAULT 0,
                    completion_tokens INTEGER NOT NULL DEFAULT 0,
                    cache_read_tokens INTEGER NOT NULL DEFAULT 0,
                    cache_write_tokens INTEGER NOT NULL DEFAULT 0,
                    reasoning_tokens INTEGER NOT NULL DEFAULT 0,
                    cost REAL NOT NULL DEFAULT 0
                )
                """
            )
            conn.execute(
                "CREATE INDEX IF NOT EXISTS idx_usage_day ON usage(day)"
            )
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS usage_state (
                    session_id TEXT PRIMARY KEY,
                    prompt_tokens INTEGER NOT NULL DEFAULT 0,
                    completion_tokens INTEGER NOT NULL DEFAULT 0,
                    cache_read_tokens INTEGER NOT NULL DEFAULT 0,
                    cache_write_tokens INTEGER NOT NULL DEFAULT 0,
                    reasoning_tokens INTEGER NOT NULL DEFAULT 0,
                    cost REAL NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL
                )
                """
            )
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS usage_state_items (
                    session_id TEXT PRIMARY KEY,
                    items TEXT NOT NULL DEFAULT '{}',
                    updated_at TEXT NOT NULL
                )
                """
            )

            room_columns = {
                row["name"] for row in conn.execute("PRAGMA table_info(rooms)").fetchall()
            }
            if room_columns and "mode" not in room_columns:
                conn.execute(
                    "ALTER TABLE rooms ADD COLUMN mode TEXT NOT NULL DEFAULT 'single'"
                )

            bot_columns = {
                row["name"] for row in conn.execute("PRAGMA table_info(bots)").fetchall()
            }
            if "avatar" not in bot_columns:
                conn.execute(
                    "ALTER TABLE bots ADD COLUMN avatar TEXT NOT NULL DEFAULT 'avatar-user'"
                )
                conn.execute(
                    """
                    UPDATE bots SET avatar = CASE emoji
                        WHEN '🔭' THEN 'avatar-scout'
                        WHEN '⚡' THEN 'avatar-runner'
                        WHEN '✍️' THEN 'avatar-writer'
                        ELSE 'avatar-user'
                    END
                    """
                )

            if not had_bots:
                now = utc_now()
                for item in DEFAULT_BOTS:
                    conn.execute(
                        """
                        INSERT INTO bots (
                            id, name, emoji, avatar, role, preset, model, pinned,
                            created_at, updated_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            str(uuid.uuid4()),
                            item["name"],
                            item["emoji"],
                            item.get("avatar") or "avatar-user",
                            item["role"],
                            item["preset"],
                            item["model"],
                            1 if item.get("pinned") else 0,
                            now,
                            now,
                        ),
                    )

    def _row_to_dict(self, row: sqlite3.Row) -> dict[str, Any]:
        data = dict(row)
        data["metadata"] = json.loads(data.get("metadata") or "{}")
        return data

    def create(self, record: dict[str, Any]) -> dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO sessions (
                    id, title, preset, model, status, confirmation, workspace,
                    persistence_dir, created_at, updated_at, last_seq, pinned, error, metadata
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    record["id"],
                    record["title"],
                    record["preset"],
                    record["model"],
                    record["status"],
                    record["confirmation"],
                    record["workspace"],
                    record["persistence_dir"],
                    record["created_at"],
                    record["updated_at"],
                    record.get("last_seq", 0),
                    1 if record.get("pinned") else 0,
                    record.get("error"),
                    json.dumps(record.get("metadata") or {}, ensure_ascii=False),
                ),
            )
        return self.get(record["id"])  # type: ignore[return-value]

    def get(self, session_id: str) -> dict[str, Any] | None:
        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT * FROM sessions WHERE id = ?", (session_id,)).fetchone()
        return self._row_to_dict(row) if row else None

    def list(self) -> list[dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM sessions ORDER BY pinned DESC, updated_at DESC"
            ).fetchall()
        return [self._row_to_dict(row) for row in rows]

    def update(self, session_id: str, **fields: Any) -> None:
        if not fields:
            return
        if "metadata" in fields and not isinstance(fields["metadata"], str):
            fields["metadata"] = json.dumps(fields["metadata"], ensure_ascii=False)
        fields["updated_at"] = utc_now()
        assignments = ", ".join(f"{key} = ?" for key in fields)
        values = list(fields.values()) + [session_id]
        with self._lock, self._connect() as conn:
            conn.execute(f"UPDATE sessions SET {assignments} WHERE id = ?", values)

    def delete(self, session_id: str) -> None:
        with self._lock, self._connect() as conn:
            conn.execute("DELETE FROM sessions WHERE id = ?", (session_id,))

    # ---------------------------------------------------------------- bots

    @staticmethod
    def _bot_row(row: sqlite3.Row) -> dict[str, Any]:
        data = dict(row)
        data["pinned"] = bool(data.get("pinned"))
        return data

    def list_bots(self) -> list[dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM bots ORDER BY pinned DESC, created_at ASC"
            ).fetchall()
        return [self._bot_row(row) for row in rows]

    def get_bot(self, bot_id: str) -> dict[str, Any] | None:
        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT * FROM bots WHERE id = ?", (bot_id,)).fetchone()
        return self._bot_row(row) if row else None

    def create_bot(self, record: dict[str, Any]) -> dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO bots (
                    id, name, emoji, avatar, role, preset, model, pinned, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    record["id"],
                    record["name"],
                    record["emoji"],
                    record.get("avatar") or "avatar-user",
                    record["role"],
                    record["preset"],
                    record["model"],
                    1 if record.get("pinned") else 0,
                    record["created_at"],
                    record["updated_at"],
                ),
            )
        return self.get_bot(record["id"])  # type: ignore[return-value]

    def update_bot(self, bot_id: str, **fields: Any) -> None:
        if not fields:
            return
        if "pinned" in fields:
            fields["pinned"] = 1 if fields["pinned"] else 0
        fields["updated_at"] = utc_now()
        assignments = ", ".join(f"{key} = ?" for key in fields)
        values = list(fields.values()) + [bot_id]
        with self._lock, self._connect() as conn:
            conn.execute(f"UPDATE bots SET {assignments} WHERE id = ?", values)

    def delete_bot(self, bot_id: str) -> None:
        with self._lock, self._connect() as conn:
            conn.execute("DELETE FROM bots WHERE id = ?", (bot_id,))

    # --------------------------------------------------------------- rooms

    @staticmethod
    def _room_row(row: sqlite3.Row) -> dict[str, Any]:
        data = dict(row)
        if "mode" not in data:
            data["mode"] = "single"
        try:
            data["member_ids"] = json.loads(data.get("member_ids") or "[]")
        except json.JSONDecodeError:
            data["member_ids"] = []
        return data

    def list_rooms(self) -> list[dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM rooms ORDER BY updated_at DESC"
            ).fetchall()
        return [self._room_row(row) for row in rows]

    def get_room(self, room_id: str) -> dict[str, Any] | None:
        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT * FROM rooms WHERE id = ?", (room_id,)).fetchone()
        return self._room_row(row) if row else None

    def create_room(self, record: dict[str, Any]) -> dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO rooms (id, name, emoji, mode, member_ids, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    record["id"],
                    record["name"],
                    record["emoji"],
                    record.get("mode") or "single",
                    json.dumps(record.get("member_ids") or [], ensure_ascii=False),
                    record["created_at"],
                    record["updated_at"],
                ),
            )
        return self.get_room(record["id"])  # type: ignore[return-value]

    def update_room(self, room_id: str, **fields: Any) -> None:
        if not fields:
            return
        if "member_ids" in fields and not isinstance(fields["member_ids"], str):
            fields["member_ids"] = json.dumps(fields["member_ids"], ensure_ascii=False)
        fields["updated_at"] = utc_now()
        assignments = ", ".join(f"{key} = ?" for key in fields)
        values = list(fields.values()) + [room_id]
        with self._lock, self._connect() as conn:
            conn.execute(f"UPDATE rooms SET {assignments} WHERE id = ?", values)

    def delete_room(self, room_id: str) -> None:
        with self._lock, self._connect() as conn:
            conn.execute("DELETE FROM rooms WHERE id = ?", (room_id,))

    # ---------------------------------------------------------- automations

    @staticmethod
    def _automation_row(row: sqlite3.Row) -> dict[str, Any]:
        data = dict(row)
        data["enabled"] = bool(data.get("enabled"))
        try:
            data["weekdays"] = json.loads(data.get("weekdays") or "[]")
        except json.JSONDecodeError:
            data["weekdays"] = []
        return data

    def list_automations(self) -> list[dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM automations ORDER BY created_at ASC"
            ).fetchall()
        return [self._automation_row(row) for row in rows]

    def get_automation(self, automation_id: str) -> dict[str, Any] | None:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM automations WHERE id = ?", (automation_id,)
            ).fetchone()
        return self._automation_row(row) if row else None

    def create_automation(self, record: dict[str, Any]) -> dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO automations (
                    id, name, bot_id, prompt, schedule_kind, time_of_day, weekdays,
                    interval_minutes, enabled, next_run_ts, last_run_ts, last_status,
                    last_error, last_session_id, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    record["id"],
                    record["name"],
                    record["bot_id"],
                    record["prompt"],
                    record["schedule_kind"],
                    record["time_of_day"],
                    json.dumps(record.get("weekdays") or [], ensure_ascii=False),
                    record.get("interval_minutes", 60),
                    1 if record.get("enabled", True) else 0,
                    record.get("next_run_ts"),
                    record.get("last_run_ts"),
                    record.get("last_status"),
                    record.get("last_error"),
                    record.get("last_session_id"),
                    record["created_at"],
                    record["updated_at"],
                ),
            )
        return self.get_automation(record["id"])  # type: ignore[return-value]

    def update_automation(self, automation_id: str, **fields: Any) -> None:
        if not fields:
            return
        if "weekdays" in fields and not isinstance(fields["weekdays"], str):
            fields["weekdays"] = json.dumps(fields["weekdays"], ensure_ascii=False)
        if "enabled" in fields:
            fields["enabled"] = 1 if fields["enabled"] else 0
        fields["updated_at"] = utc_now()
        assignments = ", ".join(f"{key} = ?" for key in fields)
        values = list(fields.values()) + [automation_id]
        with self._lock, self._connect() as conn:
            conn.execute(
                f"UPDATE automations SET {assignments} WHERE id = ?", values
            )

    def delete_automation(self, automation_id: str) -> None:
        with self._lock, self._connect() as conn:
            conn.execute("DELETE FROM automations WHERE id = ?", (automation_id,))

    def last_sessions_by_bot(self) -> dict[str, dict[str, Any]]:
        """Map bot_id -> most recently updated session (metadata snapshot)."""
        latest: dict[str, dict[str, Any]] = {}
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM sessions ORDER BY updated_at DESC"
            ).fetchall()
        for row in rows:
            data = self._row_to_dict(row)
            bot_id = str((data.get("metadata") or {}).get("bot_id") or "")
            if bot_id and bot_id not in latest and not is_internal_session(data):
                latest[bot_id] = {
                    "id": data["id"],
                    "title": data["title"],
                    "status": data["status"],
                    "updated_at": data["updated_at"],
                }
        return latest

    # ---------------------------------------------------------------- usage

    _USAGE_FIELDS = (
        "prompt_tokens",
        "completion_tokens",
        "cache_read_tokens",
        "cache_write_tokens",
        "reasoning_tokens",
        "cost",
    )

    def record_usage(self, record: dict[str, Any]) -> None:
        """Insert an accounting row; ``record["model"]`` names the model."""
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO usage (
                    ts, day, session_id, bot_id, model, prompt_tokens,
                    completion_tokens, cache_read_tokens, cache_write_tokens,
                    reasoning_tokens, cost
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    record["ts"],
                    record["day"],
                    record["session_id"],
                    record.get("bot_id") or "",
                    record.get("model") or "",
                    int(record.get("prompt_tokens") or 0),
                    int(record.get("completion_tokens") or 0),
                    int(record.get("cache_read_tokens") or 0),
                    int(record.get("cache_write_tokens") or 0),
                    int(record.get("reasoning_tokens") or 0),
                    float(record.get("cost") or 0),
                ),
            )

    def usage_baseline(self, session_id: str) -> dict[str, float] | None:
        """Deprecated: superseded by :meth:`usage_items` (per usage id)."""
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM usage_state WHERE session_id = ?", (session_id,)
            ).fetchone()
        if row is None:
            return None
        data = dict(row)
        return {key: float(data.get(key) or 0) for key in self._USAGE_FIELDS}

    def set_usage_baseline(
        self, session_id: str, values: dict[str, float]
    ) -> None:
        payload = tuple(
            float(values.get(key) or 0) for key in self._USAGE_FIELDS
        ) + (utc_now(), session_id)
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO usage_state (
                    prompt_tokens, completion_tokens, cache_read_tokens,
                    cache_write_tokens, reasoning_tokens, cost, updated_at,
                    session_id
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(session_id) DO UPDATE SET
                    prompt_tokens = excluded.prompt_tokens,
                    completion_tokens = excluded.completion_tokens,
                    cache_read_tokens = excluded.cache_read_tokens,
                    cache_write_tokens = excluded.cache_write_tokens,
                    reasoning_tokens = excluded.reasoning_tokens,
                    cost = excluded.cost,
                    updated_at = excluded.updated_at
                """,
                payload,
            )

    def usage_items(self, session_id: str) -> dict[str, dict[str, float]]:
        """Per-usage-id baselines (``session:<id>``, ``task:<id>``, ...)."""
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT items FROM usage_state_items WHERE session_id = ?",
                (session_id,),
            ).fetchone()
        if row is None:
            return {}
        try:
            data = json.loads(row["items"] or "{}")
        except json.JSONDecodeError:
            return {}
        return data if isinstance(data, dict) else {}

    def set_usage_items(
        self, session_id: str, items: dict[str, dict[str, float]]
    ) -> None:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO usage_state_items (session_id, items, updated_at)
                VALUES (?, ?, ?)
                ON CONFLICT(session_id) DO UPDATE SET
                    items = excluded.items,
                    updated_at = excluded.updated_at
                """,
                (session_id, json.dumps(items, ensure_ascii=False), utc_now()),
            )

    def usage_rows(self, since_day: str) -> list[dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                """
                SELECT day, session_id, bot_id, model,
                       SUM(prompt_tokens) AS prompt_tokens,
                       SUM(completion_tokens) AS completion_tokens,
                       SUM(cache_read_tokens) AS cache_read_tokens,
                       SUM(cache_write_tokens) AS cache_write_tokens,
                       SUM(reasoning_tokens) AS reasoning_tokens,
                       SUM(cost) AS cost,
                       COUNT(*) AS turns
                FROM usage WHERE day >= ?
                GROUP BY day, session_id, bot_id, model
                ORDER BY day ASC
                """,
                (since_day,),
            ).fetchall()
        return [dict(row) for row in rows]

