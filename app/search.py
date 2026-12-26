from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from app.storage import is_internal_session


def _snippet(text: str, query: str, radius: int = 48) -> str:
    clean = " ".join(text.split())
    index = clean.casefold().find(query.casefold())
    if index < 0:
        return clean[: radius * 2]
    start = max(0, index - radius)
    end = min(len(clean), index + len(query) + radius)
    prefix = "…" if start > 0 else ""
    suffix = "…" if end < len(clean) else ""
    return f"{prefix}{clean[start:end]}{suffix}"


def _iter_frames(path: Path):
    try:
        with path.open("r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    frame = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if isinstance(frame, dict):
                    yield frame
    except OSError:
        return


def search_all(
    store: Any,
    sessions_dir: Path,
    rooms_dir: Path,
    query: str,
    limit: int = 40,
) -> list[dict[str, Any]]:
    needle = query.casefold()
    results: list[dict[str, Any]] = []
    per_session = 2

    sessions = sorted(
        store.list(), key=lambda item: item.get("updated_at") or "", reverse=True
    )
    for record in sessions:
        if len(results) >= limit:
            break
        if is_internal_session(record):
            continue
        title = str(record.get("title") or "新会话")
        if needle in title.casefold():
            results.append(
                {
                    "kind": "session",
                    "session_id": record["id"],
                    "title": title,
                    "bot_id": str(record.get("bot_id") or (record.get("metadata") or {}).get("bot_id") or ""),
                    "snippet": title,
                    "ts": record.get("updated_at") or "",
                    "seq": None,
                    "source": "",
                }
            )

    for record in sessions:
        if len(results) >= limit:
            break
        if is_internal_session(record):
            continue
        title = str(record.get("title") or "新会话")
        path = sessions_dir / record["id"] / "events.jsonl"
        if not path.exists():
            continue
        hits = 0
        for frame in _iter_frames(path):
            if len(results) >= limit or hits >= per_session:
                break
            if frame.get("type") != "message":
                continue
            data = frame.get("data") or {}
            source = data.get("source")
            if source not in ("user", "agent"):
                continue
            content = str(data.get("content") or "")
            if needle not in content.casefold():
                continue
            results.append(
                {
                    "kind": "message",
                    "session_id": record["id"],
                    "title": title,
                    "bot_id": str(
                        record.get("bot_id")
                        or (record.get("metadata") or {}).get("bot_id")
                        or ""
                    ),
                    "snippet": _snippet(content, query),
                    "ts": frame.get("ts") or "",
                    "seq": frame.get("seq"),
                    "source": source,
                }
            )
            hits += 1

    if len(results) < limit and rooms_dir.exists():
        bots = {bot["id"]: bot for bot in store.list_bots()}
        rooms = sorted(
            store.list_rooms(), key=lambda item: item.get("updated_at") or "", reverse=True
        )
        for room in rooms:
            if len(results) >= limit:
                break
            title = f"房间 · {room.get('name') or '未命名'}"
            path = rooms_dir / room["id"] / "messages.json"
            if not path.exists():
                continue
            try:
                messages = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
            if not isinstance(messages, list):
                continue
            hits = 0
            for message in reversed(messages):
                if len(results) >= limit or hits >= per_session:
                    break
                text = str(message.get("text") or "")
                if needle not in text.casefold():
                    continue
                bot = bots.get(message.get("bot_id") or "")
                results.append(
                    {
                        "kind": "room",
                        "room_id": room["id"],
                        "message_id": message.get("id") or "",
                        "title": title,
                        "bot_id": message.get("bot_id") or "",
                        "bot_name": (bot or {}).get("name") or "成员",
                        "bot_emoji": (bot or {}).get("emoji") or "",
                        "bot_avatar": (bot or {}).get("avatar") or "avatar-user",
                        "snippet": _snippet(text, query),
                        "ts": message.get("created_at") or "",
                        "seq": None,
                        "source": "user" if message.get("role") == "user" else "agent",
                    }
                )
                hits += 1

    results.sort(key=lambda item: item.get("ts") or "", reverse=True)
    return results[:limit]
