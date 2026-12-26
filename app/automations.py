from __future__ import annotations

import asyncio
import logging
import time
from datetime import datetime, timedelta
from typing import Any

from app.schemas import SessionCreate

logger = logging.getLogger("starbot.automations")

WEEKDAY_KEYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]


def _wait_outcome(
    status: str, error: str | None, timeout_message: str
) -> tuple[str, str] | None:
    """Terminal result for a finished/blocked session, or None to keep waiting."""
    if status == "waiting_confirmation":
        return ("waiting", "等待审批")
    if status == "paused":
        return ("paused", "任务已暂停")
    if status == "error":
        return ("error", error)
    return None


def _parse_hhmm(value: str | None) -> tuple[int, int]:
    text = (value or "09:00").strip()
    try:
        hour, minute = text.split(":", 1)
        return max(0, min(23, int(hour))), max(0, min(59, int(minute)))
    except (ValueError, AttributeError):
        return 9, 0


def compute_next_ts(record: dict[str, Any], now_ts: int | None = None) -> int:
    now = int(now_ts if now_ts is not None else time.time())
    kind = record.get("schedule_kind") or "daily"

    if kind == "interval":
        minutes = max(5, int(record.get("interval_minutes") or 60))
        base = int(record.get("last_run_ts") or now)
        return max(now, base) + minutes * 60

    hour, minute = _parse_hhmm(record.get("time_of_day"))

    if kind == "weekly":
        days = {str(item).lower() for item in (record.get("weekdays") or [])}
        days &= set(WEEKDAY_KEYS)
        if not days:
            days = {"mon"}
        for offset in range(0, 8):
            candidate = datetime.fromtimestamp(now + offset * 86400).replace(
                hour=hour, minute=minute, second=0, microsecond=0
            )
            ts = int(candidate.timestamp())
            if ts > now and WEEKDAY_KEYS[candidate.weekday()] in days:
                return ts
        return now + 7 * 86400

    candidate = datetime.fromtimestamp(now).replace(
        hour=hour, minute=minute, second=0, microsecond=0
    )
    ts = int(candidate.timestamp())
    if ts <= now:
        ts += 86400
    return ts


def describe_schedule(record: dict[str, Any]) -> str:
    kind = record.get("schedule_kind") or "daily"
    hour, minute = _parse_hhmm(record.get("time_of_day"))
    clock = f"{hour:02d}:{minute:02d}"
    if kind == "interval":
        minutes = max(5, int(record.get("interval_minutes") or 60))
        if minutes % 60 == 0:
            return f"每 {minutes // 60} 小时"
        return f"每 {minutes} 分钟"
    if kind == "weekly":
        days = [d for d in WEEKDAY_KEYS if d in set(record.get("weekdays") or [])]
        labels = {"mon": "一", "tue": "二", "wed": "三", "thu": "四", "fri": "五", "sat": "六", "sun": "日"}
        if len(days) == 5 and set(days) == {"mon", "tue", "wed", "thu", "fri"}:
            return f"工作日 {clock}"
        if days:
            return "周" + "、".join(labels[d] for d in days) + f" {clock}"
        return f"每周 {clock}"
    return f"每天 {clock}"


class AutomationScheduler:
    """In-process scheduler: one asyncio loop that dispatches due automations."""

    def __init__(self, manager: Any, poll_seconds: int = 20) -> None:
        self._manager = manager
        self._poll = poll_seconds
        self._task: asyncio.Task | None = None
        self._running: set[str] = set()

    def start(self) -> None:
        if self._task is None or self._task.done():
            self._task = asyncio.create_task(self._loop())

    async def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            try:
                await self._task
            except asyncio.CancelledError:
                pass
            self._task = None

    async def _loop(self) -> None:
        while True:
            try:
                await self.tick()
            except Exception:  # noqa: BLE001 - keep the scheduler alive
                logger.exception("automation tick failed")
            await asyncio.sleep(self._poll)

    async def tick(self) -> None:
        store = self._manager.store
        now = int(time.time())
        for record in store.list_automations():
            if not record["enabled"] or record["id"] in self._running:
                continue
            next_ts = record.get("next_run_ts")
            if next_ts is None:
                store.update_automation(
                    record["id"], next_run_ts=compute_next_ts(record, now)
                )
                continue
            if int(next_ts) <= now:
                asyncio.create_task(self.run(record["id"], manual=False))

    async def run(self, automation_id: str, manual: bool = True) -> None:
        store = self._manager.store
        record = store.get_automation(automation_id)
        if record is None:
            raise ValueError("automation not found")
        if not record["enabled"] and not manual:
            return
        if automation_id in self._running:
            return

        self._running.add(automation_id)
        now = int(time.time())
        store.update_automation(
            automation_id,
            last_run_ts=now,
            last_status="running",
            last_error=None,
            next_run_ts=compute_next_ts({**record, "last_run_ts": now}, now),
        )
        try:
            runtime = await self._manager.create(
                SessionCreate(
                    bot_id=record["bot_id"],
                    title=record["name"],
                    confirmation="risky",
                    metadata={"automation_id": automation_id},
                )
            )
            store.update_automation(automation_id, last_session_id=runtime.id)
            await runtime.send_message(record["prompt"])
            status, error = await self._wait(runtime)
            store.update_automation(
                automation_id, last_status=status, last_error=error
            )
        except Exception as exc:  # noqa: BLE001 - surfaced on the automation card
            logger.exception("automation %s failed", automation_id)
            store.update_automation(
                automation_id, last_status="error", last_error=str(exc)[:500]
            )
        finally:
            self._running.discard(automation_id)

    async def _wait(self, runtime: Any, timeout: int = 900) -> tuple[str, str | None]:
        deadline = time.time() + timeout
        while time.time() < deadline:
            await asyncio.sleep(4)
            info = runtime.info()
            if info.status == "idle":
                return "ok", None
            outcome = _wait_outcome(info.status, info.error, "运行超时")
            if outcome is not None:
                return outcome
        return "timeout", "运行超时"
