from __future__ import annotations

import json
import threading
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

_LOCKS: dict[str, threading.Lock] = {}
_LOCKS_GUARD = threading.Lock()


def _lock_for(path: Path) -> threading.Lock:
    key = str(path)
    with _LOCKS_GUARD:
        lock = _LOCKS.get(key)
        if lock is None:
            lock = threading.Lock()
            _LOCKS[key] = lock
        return lock


def notes_path(root: Path, bot_id: str) -> Path:
    return root / "bots" / bot_id / "memory.jsonl"


def read_notes(path: Path) -> list[dict[str, Any]]:
    if not path.exists():
        return []
    notes: list[dict[str, Any]] = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            item = json.loads(line)
        except json.JSONDecodeError:
            continue
        if isinstance(item, dict) and item.get("text"):
            notes.append(item)
    return notes


def append_note(
    path: Path,
    text: str,
    *,
    source: str = "manual",
    session_id: str = "",
) -> dict[str, Any]:
    clean = " ".join(text.split()).strip()
    if not clean:
        raise ValueError("memory text is empty")
    note = {
        "id": str(uuid.uuid4()),
        "text": clean[:500],
        "source": source,
        "session_id": session_id,
        "created_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    with _lock_for(path):
        with path.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(note, ensure_ascii=False) + "\n")
    return note


def delete_note(path: Path, note_id: str) -> bool:
    if not path.exists():
        return False
    with _lock_for(path):
        notes = read_notes(path)
        kept = [item for item in notes if item.get("id") != note_id]
        if len(kept) == len(notes):
            return False
        body = "".join(json.dumps(item, ensure_ascii=False) + "\n" for item in kept)
        path.write_text(body, encoding="utf-8")
    return True


def memory_prompt(path: Path, limit: int = 40, max_chars: int = 3000) -> str:
    """Render the latest notes as a compact persona block."""
    notes = read_notes(path)[-limit:]
    if not notes:
        return ""
    lines: list[str] = []
    total = 0
    for note in reversed(notes):
        text = str(note.get("text") or "").strip()
        if not text:
            continue
        if total + len(text) > max_chars:
            break
        lines.append(f"- {text}")
        total += len(text)
    if not lines:
        return ""
    body = "\n".join(reversed(lines))
    return (
        "\n## 你记得的事情\n"
        "以下是你在过去的对话里确认过的偏好和事实，需要主动参考；"
        "与当前用户说法冲突时，以用户当前说法为准。\n"
        f"{body}\n"
    )
