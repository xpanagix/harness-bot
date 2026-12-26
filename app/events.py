from __future__ import annotations

import asyncio
import json
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


def tail_lines(path: Path, max_lines: int) -> list[str]:
    """Last ``max_lines`` non-empty lines, read from the end of the file."""
    if max_lines <= 0:
        return []
    try:
        with path.open("rb") as handle:
            handle.seek(0, 2)
            size = handle.tell()
            block = 64 * 1024
            data = b""
            position = size
            while position > 0 and data.count(b"\n") <= max_lines:
                step = min(block, position)
                position -= step
                handle.seek(position)
                data = handle.read(step) + data
    except OSError:
        return []
    lines = data.decode("utf-8", errors="replace").splitlines()
    lines = [line for line in lines if line.strip()]
    return lines[-max_lines:]


class EventBus:
    """Per-session wire event log plus live fan-out.

    Persisted frames are appended to events.jsonl with a monotonically
    increasing sequence number so SSE clients can resume with Last-Event-ID.
    Transient frames (token deltas) are only delivered to live subscribers.
    """

    def __init__(self, session_dir: Path, loop: asyncio.AbstractEventLoop) -> None:
        self._path = session_dir / "events.jsonl"
        self._loop = loop
        self._lock = threading.Lock()
        self._subscribers: set[asyncio.Queue] = set()
        self._seq = 0
        self._path.parent.mkdir(parents=True, exist_ok=True)
        self._load_last_seq()

    def _load_last_seq(self) -> None:
        if not self._path.exists():
            return
        with self._path.open("r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    self._seq = max(self._seq, int(json.loads(line).get("seq") or 0))
                except (ValueError, TypeError, json.JSONDecodeError):
                    continue

    @property
    def last_seq(self) -> int:
        return self._seq

    def publish(
        self,
        event_type: str,
        data: dict[str, Any],
        *,
        persist: bool = True,
    ) -> dict[str, Any]:
        if persist:
            with self._lock:
                self._seq += 1
                frame = {
                    "seq": self._seq,
                    "type": event_type,
                    "ts": _now(),
                    "data": data,
                }
                with self._path.open("a", encoding="utf-8") as handle:
                    handle.write(json.dumps(frame, ensure_ascii=False, default=str) + "\n")
        else:
            frame = {"seq": None, "type": event_type, "ts": _now(), "data": data}
        self._broadcast(frame)
        return frame

    def _broadcast(self, frame: dict[str, Any]) -> None:
        subscribers = list(self._subscribers)
        if not subscribers:
            return
        for queue in subscribers:
            try:
                self._loop.call_soon_threadsafe(self._offer, queue, frame)
            except RuntimeError:
                self._subscribers.discard(queue)

    def _offer(self, queue: asyncio.Queue, frame: dict[str, Any]) -> None:
        try:
            queue.put_nowait(frame)
            return
        except asyncio.QueueFull:
            pass
        # A slow subscriber lost frames. Persisted frames can be replayed with
        # ``after=<seq>``, so tell the client where the hole is and close this
        # subscription instead of silently continuing out of order.
        dropped: list[dict[str, Any]] = []
        while True:
            try:
                dropped.append(queue.get_nowait())
            except asyncio.QueueEmpty:
                break
        from_seq = next(
            (item.get("seq") for item in dropped if item.get("seq") is not None),
            None,
        )
        gap = {
            "seq": None,
            "type": "gap",
            "ts": _now(),
            "data": {
                "from_seq": from_seq,
                "to_seq": frame.get("seq"),
                "dropped": len(dropped),
            },
        }
        try:
            queue.put_nowait(gap)
        except asyncio.QueueFull:
            pass
        self._subscribers.discard(queue)

    def subscribe(self) -> asyncio.Queue:
        queue: asyncio.Queue = asyncio.Queue(maxsize=2000)
        self._subscribers.add(queue)
        return queue

    def unsubscribe(self, queue: asyncio.Queue) -> None:
        self._subscribers.discard(queue)

    def tail(self, after: int = 0, limit: int = 5000) -> list[dict[str, Any]]:
        """Persisted frames with ``seq > after``, at most ``limit``.

        Clients page with ``after=<last seq>`` until fewer than ``limit``
        frames come back.
        """
        if not self._path.exists() or limit <= 0:
            return []
        frames: list[dict[str, Any]] = []
        with self._path.open("r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    frame = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if int(frame.get("seq") or 0) > after:
                    frames.append(frame)
                    if len(frames) >= limit:
                        break
        return frames

    @property
    def subscriber_count(self) -> int:
        return len(self._subscribers)
