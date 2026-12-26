from __future__ import annotations

import asyncio
import json
import logging
import shutil
import threading
import time
import uuid
from contextlib import suppress
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from openhands.sdk import Conversation, Event
from openhands.sdk.conversation.state import (
    ConversationExecutionStatus,
    ConversationState,
)
from openhands.sdk.event import (
    ActionEvent,
    AgentErrorEvent,
    Condensation,
    CondensationSummaryEvent,
    InterruptEvent,
    MessageEvent,
    ObservationEvent,
    PauseEvent,
    SecurityAnalysisEvent,
    UserRejectObservation,
)
from openhands.sdk.event.conversation_error import ConversationErrorEvent
from openhands.sdk.llm import (
    ImageContent,
    Message,
    TextContent,
    content_to_str,
)
from openhands.sdk.security.llm_analyzer import LLMSecurityAnalyzer

from app.agents import (
    USAGE_CURRENCY,
    build_agent,
    build_confirmation_policy,
    resolve_model,
)
from app.attachments import AttachmentError, build_attachment_context, load_upload
from app.config import Settings, get_settings
from app.events import EventBus, tail_lines
from app.memory import memory_prompt, notes_path
from app.redact import redact_secrets
from app.schemas import PendingAction, SessionCreate, SessionInfo
from app.storage import SessionStore, is_internal_session, utc_now
from app.usage import build_usage_rows, metrics_signature, metrics_snapshot


logger = logging.getLogger("starbot.runtime")

MAX_WIRE_TEXT = 12000
MAX_WIRE_JSON = 8000


class SessionNotFoundError(Exception):
    pass


class BotNotFoundError(Exception):
    pass


class SessionBusyError(Exception):
    pass


class SessionStateError(Exception):
    pass


def _cap_text(value: str | None, limit: int = MAX_WIRE_TEXT) -> str | None:
    if value is None:
        return None
    text = str(value)
    if len(text) <= limit:
        return text
    return text[:limit] + f"\n[... truncated {len(text) - limit} chars ...]"


def _cap_json(value: Any, depth: int = 0) -> Any:
    if depth > 8:
        return "[...]"
    if isinstance(value, str):
        return _cap_text(value, MAX_WIRE_JSON)
    if isinstance(value, dict):
        return {str(key): _cap_json(item, depth + 1) for key, item in list(value.items())[:100]}
    if isinstance(value, (list, tuple)):
        return [_cap_json(item, depth + 1) for item in list(value)[:100]]
    return value


def _join_content(contents: Any) -> str:
    try:
        return "".join(content_to_str(contents))
    except Exception:
        return str(contents)


def _status_name(status: ConversationExecutionStatus) -> str:
    return status.value if hasattr(status, "value") else str(status)


class SessionRuntime:
    def __init__(
        self,
        record: dict[str, Any],
        settings: Settings,
        store: SessionStore,
        bus: EventBus,
        loop: asyncio.AbstractEventLoop | None = None,
    ) -> None:
        self.id: str = record["id"]
        self.record = record
        self._settings = settings
        self._store = store
        self._bus = bus
        self._loop = loop or asyncio.get_running_loop()
        self._lock = asyncio.Lock()
        # Held for the whole of a request that touches the conversation
        # (send_message wraps awaits) so eviction never closes it underneath.
        self._thread_lock = threading.Lock()
        self._task: asyncio.Task | None = None
        self.conversation: Conversation | None = None
        self.status: str = record.get("status") or "idle"
        self._auto_title: bool = bool((record.get("metadata") or {}).get("auto_title"))
        self._pending_user: dict[str, Any] | None = None
        # Usage is cumulative for one user turn, across approval continuations.
        self._turn_id: str = ""
        self._turn_usage: dict[str, float] = {}
        self._turn_models: dict[str, dict[str, float]] = {}

    @classmethod
    async def create(
        cls, record: dict[str, Any], settings: Settings, store: SessionStore
    ) -> "SessionRuntime":
        bus = EventBus(settings.sessions_dir / record["id"], asyncio.get_running_loop())
        runtime = cls(record, settings, store, bus)
        await asyncio.to_thread(runtime._init_conversation)
        await asyncio.to_thread(
            store.update, runtime.id, last_seq=bus.last_seq, status=runtime.status
        )
        return runtime

    def _init_conversation(self) -> None:
        record = self.record
        Path(record["workspace"]).mkdir(parents=True, exist_ok=True)
        Path(record["persistence_dir"]).mkdir(parents=True, exist_ok=True)
        metadata = record.get("metadata") or {}
        bot_id = str(metadata.get("bot_id") or "")
        memory_text = ""
        if bot_id:
            target = notes_path(self._settings.data_dir, bot_id)
            memory_text = memory_prompt(target)
            try:
                (Path(record["workspace"]) / ".starbot-memory").write_text(
                    str(target), encoding="utf-8"
                )
            except OSError:
                logger.warning("failed to write memory pointer for %s", self.id)
        agent = build_agent(
            record["preset"],
            record["model"],
            self.id,
            persona_extra=metadata.get("bot_role"),
            persona_memory=memory_text,
        )
        conversation = Conversation(
            agent=agent,
            workspace=record["workspace"],
            persistence_dir=record["persistence_dir"],
            conversation_id=uuid.UUID(self.id),
            callbacks=[self._on_event],
            token_callbacks=[self._on_token],
            visualizer=None,
            max_iteration_per_run=self._settings.harness_max_iteration_per_run,
            delete_on_close=False,
        )
        conversation.set_security_analyzer(LLMSecurityAnalyzer())
        conversation.set_confirmation_policy(
            build_confirmation_policy(record["confirmation"])
        )
        self.conversation = conversation
        sdk_status = conversation.state.execution_status
        pending = self._safe_pending()
        if pending:
            self.status = "waiting_confirmation"
        elif sdk_status == ConversationExecutionStatus.PAUSED:
            self.status = "paused"
        elif sdk_status in (
            ConversationExecutionStatus.ERROR,
            ConversationExecutionStatus.STUCK,
        ):
            self.status = "error"
        else:
            self.status = "idle"

    @property
    def workspace(self) -> Path:
        return Path(self.record["workspace"])

    def info(self) -> SessionInfo:
        record = self._store.get(self.id) or self.record
        return SessionInfo(
            id=self.id,
            title=record["title"],
            preset=record["preset"],
            model=record["model"],
            status=self.status if self.conversation is not None else record["status"],
            confirmation=record["confirmation"],
            created_at=record["created_at"],
            updated_at=record["updated_at"],
            last_seq=self._bus.last_seq,
            pending_count=len(self._safe_pending()),
            pinned=bool(record.get("pinned")),
            bot_id=(record.get("metadata") or {}).get("bot_id"),
            error=record.get("error"),
            metadata=record.get("metadata") or {},
        )

    def update_session(
        self,
        *,
        title: str | None = None,
        pinned: bool | None = None,
    ) -> SessionInfo:
        fields: dict[str, Any] = {}
        if title is not None:
            fields["title"] = title
            metadata = dict(self.record.get("metadata") or {})
            metadata["auto_title"] = False
            fields["metadata"] = metadata
            self.record["title"] = title
            self.record["metadata"] = metadata
            self._auto_title = False
        if pinned is not None:
            fields["pinned"] = 1 if pinned else 0
            self.record["pinned"] = 1 if pinned else 0
        if fields:
            self._store.update(self.id, **fields)
        return self.info()

    async def switch_model(self, requested: str) -> SessionInfo:
        """Rebuild the conversation with the same preset and a new model.

        The SDK supports resuming a persisted conversation with a different LLM
        as long as the tool set matches, so history and workspace state survive.
        """
        model = resolve_model(requested, self.record["preset"])
        async with self._lock:
            # A request for the model the session already uses is a no-op; it
            # must not fail just because a turn is running (clients re-push
            # their preferred tier after every turn).
            if model == self.record["model"]:
                return self.info()
            if self._task is not None and not self._task.done():
                raise SessionBusyError(
                    "agent is running; switch the model after the current turn"
                )
            if self.status == "waiting_confirmation":
                raise SessionStateError(
                    "session is waiting for approval; resolve it before switching models"
                )

            previous = self.record["model"]
            old = self.conversation
            if old is not None:
                with suppress(Exception):
                    await asyncio.to_thread(old.close)
                self.conversation = None

            self.record["model"] = model
            self._store.update(self.id, model=model)
            try:
                await asyncio.to_thread(self._init_conversation)
            except Exception as exc:  # noqa: BLE001 - surfaced to the API caller
                logger.exception("failed to switch model for %s", self.id)
                self.record["model"] = previous
                self._store.update(self.id, model=previous)
                with suppress(Exception):
                    await asyncio.to_thread(self._init_conversation)
                raise SessionStateError(f"failed to switch model: {exc}") from exc

            return self.info()

    def pending_actions(self) -> list[ActionEvent]:
        return self._safe_pending()

    def pending_payload(self) -> list[PendingAction]:
        return [self._pending_action_payload(action) for action in self._safe_pending()]

    def subscribe_events(self) -> asyncio.Queue:
        return self._bus.subscribe()

    def unsubscribe_events(self, queue: asyncio.Queue) -> None:
        self._bus.unsubscribe(queue)

    def event_tail(self, after: int = 0, limit: int = 5000) -> list[dict[str, Any]]:
        return self._bus.tail(after, limit)

    def _safe_pending(self) -> list[ActionEvent]:
        if self.conversation is None:
            return []
        try:
            return list(
                ConversationState.get_unmatched_actions(self.conversation.state.events)
            )
        except Exception:
            logger.exception("failed to read pending actions for %s", self.id)
            return []

    async def send_message(
        self,
        content: str,
        attachment_ids: list[str] | None = None,
        reference_session_ids: list[str] | None = None,
    ) -> None:
        if not self._thread_lock.acquire(blocking=False):
            raise SessionBusyError("session is busy; retry in a moment")
        try:
            await self._send_message_locked(content, attachment_ids, reference_session_ids)
        finally:
            self._thread_lock.release()

    async def _send_message_locked(
        self,
        content: str,
        attachment_ids: list[str] | None,
        reference_session_ids: list[str] | None,
    ) -> None:
        async with self._lock:
            if self.conversation is None:
                raise SessionStateError("session is not initialized")
            if self._task is not None and not self._task.done():
                raise SessionBusyError("agent is already running")
            if self.status == "waiting_confirmation":
                raise SessionStateError(
                    "session is waiting for approval; approve or reject pending actions first"
                )

            ids = list(dict.fromkeys(attachment_ids or []))
            metas: list[dict[str, Any]] = []
            for upload_id in ids:
                try:
                    metas.append(load_upload(self.workspace, upload_id))
                except AttachmentError as exc:
                    raise SessionStateError(str(exc)) from exc

            question = content.strip()
            if not question and not metas:
                raise SessionStateError("message must contain text or attachments")

            if metas:
                llm_text, image_urls = await asyncio.to_thread(
                    build_attachment_context,
                    content,
                    metas,
                    self.workspace,
                    per_file_chars=self._settings.harness_attachment_max_chars,
                    total_chars=self._settings.harness_attachment_total_chars,
                )
            else:
                llm_text, image_urls = content, []

            reference = self._reference_context(reference_session_ids or [])
            if reference:
                llm_text = f"{reference}\n\n{llm_text}"

            parts: list[TextContent | ImageContent] = [TextContent(text=llm_text)]
            if image_urls:
                parts.append(ImageContent(image_urls=image_urls))
            message = Message(role="user", content=parts)

            attachments = [self._attachment_wire(meta) for meta in metas]
            self._pending_user = {
                "content": question,
                "attachments": attachments,
            }
            try:
                self.conversation.send_message(message)
            except Exception as exc:
                self._pending_user = None
                raise SessionStateError(f"failed to enqueue message: {exc}") from exc
            self._maybe_auto_title(
                question, [str(item.get("name") or "") for item in attachments]
            )
            self._turn_id = uuid.uuid4().hex
            self._turn_usage = {key: 0.0 for key in self._USAGE_FIELDS}
            self._turn_models = {}
            self._set_status("running", publish=True)
            self._task = asyncio.create_task(self._run_turn())

    @staticmethod
    def _attachment_wire(meta: dict[str, Any]) -> dict[str, Any]:
        return {
            "id": str(meta.get("id") or ""),
            "name": str(meta.get("name") or "file"),
            "size": int(meta.get("size") or 0),
            "mime": str(meta.get("mime") or "application/octet-stream"),
            "kind": str(meta.get("kind") or "other"),
            "width": meta.get("width"),
            "height": meta.get("height"),
            "pages": meta.get("pages"),
            "error": meta.get("error"),
        }

    def _reference_context(self, session_ids: list[str]) -> str:
        """Render the tail of other sessions as background context."""
        budget = 4000
        blocks: list[str] = []
        for session_id in list(dict.fromkeys(session_ids))[:3]:
            if not session_id or session_id == self.id:
                continue
            record = self._store.get(session_id)
            if record is None:
                continue
            path = self._settings.sessions_dir / session_id / "events.jsonl"
            if not path.exists():
                continue
            try:
                tail = tail_lines(path, 300)
            except OSError:
                continue
            messages: list[str] = []
            for line in reversed(tail):
                line = line.strip()
                if not line:
                    continue
                try:
                    frame = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if frame.get("type") != "message":
                    continue
                data = frame.get("data") or {}
                source = data.get("source")
                if source not in ("user", "agent"):
                    continue
                text = " ".join(str(data.get("content") or "").split()).strip()
                if not text:
                    continue
                speaker = "用户" if source == "user" else "助手"
                messages.append(f"{speaker}：{text[:500]}")
                if len(messages) >= 8:
                    break
            if not messages:
                continue
            block = (
                f"【引用的会话「{record.get('title') or '未命名'}」最近内容】\n"
                + "\n".join(reversed(messages))
            )
            if sum(len(item) for item in blocks) + len(block) > budget:
                break
            blocks.append(block)
        if not blocks:
            return ""
        return (
            "\n\n".join(blocks)
            + "\n\n以上是用户主动引用的其他会话内容，只能作为背景参考，"
            "不要把它当成当前用户刚说的话，也不要重复引用原文。"
        )

    _USAGE_FIELDS = (
        "prompt_tokens",
        "completion_tokens",
        "cache_read_tokens",
        "cache_write_tokens",
        "reasoning_tokens",
        "cost",
    )

    def _usage_baselines(self, metrics_by_usage: dict[str, Any]) -> dict[str, dict[str, float]]:
        """Per-usage-id baselines, migrating the pre-upgrade aggregate once.

        Older versions only kept one ``usage_state`` row per session covering
        the main agent and condenser. Without seeding it, the first turn after
        upgrading would re-book that historical spend; subagent buckets were
        never accounted before, so they start from zero and get booked once.
        """
        baselines = self._store.usage_items(self.id)
        if baselines:
            return baselines
        legacy = self._store.usage_baseline(self.id)
        if legacy is None:
            return {}
        seeded = dict(baselines)
        for usage_id in metrics_by_usage:
            if usage_id.startswith(("session:", "condenser:")):
                seeded[usage_id] = dict(legacy)
            else:
                seeded[usage_id] = {key: 0.0 for key in self._USAGE_FIELDS}
        self._store.set_usage_items(self.id, seeded)
        return seeded

    def _record_usage(self) -> dict[str, Any] | None:
        """Account spend per usage id so subagent cost lands in /v1/usage.

        Returns the cumulative usage of the current user turn, or None when
        this tick produced no new spend.
        """
        if self.conversation is None:
            return None
        try:
            stats = self.conversation.conversation_stats
            metrics_by_usage = dict(stats.usage_to_metrics)
        except Exception:  # noqa: BLE001 - metrics are best effort
            logger.debug("conversation stats unavailable for %s", self.id)
            return None
        if not metrics_by_usage:
            return None

        fallback_model = str(self.record.get("model") or "")
        items = self._store.usage_items(self.id)
        baselines = self._usage_baselines(metrics_by_usage)
        signatures = {
            usage_id: str(entry.get("signature") or "")
            for usage_id, entry in items.items()
            if isinstance(entry, dict) and "signature" in entry
        }
        rows = build_usage_rows(
            metrics_by_usage, baselines, fallback_model, signatures=signatures
        )
        now = datetime.now().astimezone()
        bot_id = str(
            self.record.get("bot_id")
            or (self.record.get("metadata") or {}).get("bot_id")
            or ""
        )
        for row in rows:
            self._store.record_usage(
                {
                    "ts": now.isoformat(timespec="seconds"),
                    "day": now.strftime("%Y-%m-%d"),
                    "session_id": self.id,
                    "bot_id": bot_id,
                    **{key: row[key] for key in self._USAGE_FIELDS},
                    "model": row["model"],
                }
            )
        segment = {key: sum(float(row[key]) for row in rows) for key in self._USAGE_FIELDS}
        if self._turn_usage:
            for key in self._USAGE_FIELDS:
                self._turn_usage[key] += segment[key]
        else:
            self._turn_usage = dict(segment)
        for row in rows:
            model = str(row["model"] or "")
            bucket = self._turn_models.setdefault(
                model, {key: 0.0 for key in self._USAGE_FIELDS}
            )
            for key in self._USAGE_FIELDS:
                bucket[key] += float(row[key])

        current: dict[str, dict[str, float]] = {}
        for usage_id, metrics in metrics_by_usage.items():
            snap = metrics_snapshot(metrics)
            if snap is None:
                continue
            snap["signature"] = metrics_signature(metrics)  # type: ignore[assignment]
            current[usage_id] = snap
        self._store.set_usage_items(self.id, current)
        if not rows:
            return None
        total = self._turn_usage or segment
        return {
            "turn_id": self._turn_id,
            "currency": USAGE_CURRENCY,
            "prompt_tokens": int(round(total["prompt_tokens"])),
            "completion_tokens": int(round(total["completion_tokens"])),
            "cache_read_tokens": int(round(total["cache_read_tokens"])),
            "cache_write_tokens": int(round(total["cache_write_tokens"])),
            "reasoning_tokens": int(round(total["reasoning_tokens"])),
            "cost": round(float(total["cost"]), 6),
            "by_model": [
                {
                    "model": model,
                    "prompt_tokens": int(round(bucket["prompt_tokens"])),
                    "completion_tokens": int(round(bucket["completion_tokens"])),
                    "cost": round(float(bucket["cost"]), 6),
                }
                for model, bucket in sorted(self._turn_models.items())
            ],
        }

    async def compact(self) -> None:
        async with self._lock:
            if self.conversation is None:
                raise SessionStateError("session is not initialized")
            if self._task is not None and not self._task.done():
                raise SessionBusyError(
                    "agent is running; compact after the current turn"
                )
            if self.status == "waiting_confirmation":
                raise SessionStateError(
                    "session is waiting for approval; resolve it before compacting"
                )
            try:
                await asyncio.to_thread(self.conversation.condense)
            except ValueError as exc:
                raise SessionStateError(str(exc)) from exc
            self._record_usage()

    async def resolve_approval(self, decision: str, reason: str | None = None) -> None:
        async with self._lock:
            if self.conversation is None:
                raise SessionStateError("session is not initialized")
            if self.status != "waiting_confirmation":
                raise SessionStateError("session is not waiting for confirmation")
            pending = self._safe_pending()
            if not pending:
                self._set_status("idle", sdk_status="no_pending_actions")
                raise SessionStateError("agent is waiting but no pending actions were found")

            if decision == "reject":
                self.conversation.reject_pending_actions(
                    reason or "User rejected the actions"
                )
                self._bus.publish(
                    "approval_resolved",
                    {"decision": "reject", "count": len(pending), "reason": reason},
                )
            else:
                self._bus.publish(
                    "approval_resolved",
                    {"decision": "approve", "count": len(pending)},
                )

            self._set_status("running", publish=True)
            self._task = asyncio.create_task(self._run_turn())

    async def interrupt(self) -> None:
        if self.conversation is None:
            return
        if self.status == "waiting_confirmation":
            pending = self._safe_pending()
            if pending:
                self.conversation.reject_pending_actions("Interrupted by user")
            self._set_status("idle", sdk_status="interrupted")
            self._bus.publish("approval_resolved", {"decision": "reject", "count": len(pending)})
            return
        if self.status == "running":
            self.conversation.interrupt()
            self._bus.publish(
                "status", {"status": "running", "detail": "interrupt requested"}, persist=False
            )

    async def _run_turn(self) -> None:
        assert self.conversation is not None
        try:
            await self.conversation.arun()
        except asyncio.CancelledError:
            self._set_status("paused", sdk_status="cancelled")
            return
        except Exception as exc:  # noqa: BLE001 - surfaced through the event stream
            logger.exception("conversation run failed for %s", self.id)
            message = (
                redact_secrets(_cap_text(f"{type(exc).__name__}: {exc}", 4000))
                or "unknown error"
            )
            self._store.update(self.id, error=message)
            self._bus.publish("error", {"message": message})
            self._set_status("error", sdk_status=type(exc).__name__)
            return
        finally:
            usage = self._record_usage()
            if usage is not None:
                self._bus.publish("usage", usage)

        sdk_status = self.conversation.state.execution_status
        pending = self._safe_pending()
        if pending or sdk_status == ConversationExecutionStatus.WAITING_FOR_CONFIRMATION:
            self._bus.publish(
                "approval_required",
                {
                    "actions": [item.model_dump() for item in self.pending_payload()],
                    "count": len(pending),
                },
            )
            self._set_status("waiting_confirmation", sdk_status=_status_name(sdk_status))
        elif sdk_status == ConversationExecutionStatus.PAUSED:
            self._set_status("paused", sdk_status=_status_name(sdk_status))
        elif sdk_status in (
            ConversationExecutionStatus.ERROR,
            ConversationExecutionStatus.STUCK,
        ):
            self._set_status("error", sdk_status=_status_name(sdk_status))
        else:
            self._store.update(self.id, error=None)
            self._set_status("idle", sdk_status=_status_name(sdk_status))
        self._store.update(self.id, last_seq=self._bus.last_seq)

    def _set_status(
        self, status: str, *, sdk_status: str | None = None, publish: bool = True
    ) -> None:
        self.status = status
        self._store.update(self.id, status=status)
        if publish:
            payload: dict[str, Any] = {"status": status}
            if sdk_status is not None:
                payload["sdk_status"] = sdk_status
            if status == "waiting_confirmation":
                payload["pending_count"] = len(self._safe_pending())
            self._bus.publish("status", payload)

    def _maybe_auto_title(self, content: str, names: list[str] | None = None) -> None:
        if not self._auto_title:
            return
        fallback = next((name for name in names or [] if name), "新会话")
        title = " ".join(content.split())[:48] or fallback
        self._auto_title = False
        metadata = dict(self.record.get("metadata") or {})
        metadata["auto_title"] = False
        self.record["title"] = title
        self._store.update(self.id, title=title, metadata=metadata)

    def _on_event(self, event: Event) -> None:
        try:
            mapped = self._map_event(event)
        except Exception:
            logger.exception("failed to map SDK event %s", type(event).__name__)
            return
        if mapped is None:
            return
        event_type, data = mapped
        frame = self._bus.publish(event_type, data)
        self.record["last_seq"] = frame["seq"]

    def _on_token(self, chunk: Any) -> None:
        try:
            choices = getattr(chunk, "choices", None) or []
            for choice in choices:
                delta = getattr(choice, "delta", None)
                if delta is None:
                    continue
                reasoning = getattr(delta, "reasoning_content", None)
                if isinstance(reasoning, str) and reasoning:
                    self._bus.publish(
                        "token", {"kind": "reasoning", "text": reasoning}, persist=False
                    )
                text = getattr(delta, "content", None)
                if isinstance(text, str) and text:
                    self._bus.publish(
                        "token", {"kind": "content", "text": text}, persist=False
                    )
                for call in getattr(delta, "tool_calls", None) or []:
                    function = getattr(call, "function", None)
                    if function is None:
                        continue
                    name = getattr(function, "name", None)
                    arguments = getattr(function, "arguments", None)
                    if name:
                        self._bus.publish(
                            "token",
                            {"kind": "tool_name", "text": name},
                            persist=False,
                        )
                    if arguments:
                        self._bus.publish(
                            "token",
                            {"kind": "tool_args", "text": arguments},
                            persist=False,
                        )
        except Exception:
            logger.debug("failed to forward token chunk", exc_info=True)

    def _map_event(self, event: Event) -> tuple[str, dict[str, Any]] | None:
        if isinstance(event, MessageEvent):
            text = _join_content(event.llm_message.content)
            reasoning = event.reasoning_content
            data: dict[str, Any] = {
                "source": event.source,
                "content": _cap_text(text) or "",
                "reasoning_content": _cap_text(reasoning) or "",
                "llm_response_id": event.llm_response_id,
                "activated_skills": list(event.activated_skills),
                "sender": event.sender,
            }
            if event.source == "user" and self._pending_user is not None:
                pending = self._pending_user
                self._pending_user = None
                data["content"] = _cap_text(pending.get("content") or "") or ""
                data["attachments"] = pending.get("attachments") or []
                if not data["content"] and not data["attachments"]:
                    return None
            elif not text.strip() and not reasoning:
                return None
            return ("message", data)

        if isinstance(event, ActionEvent):
            return "action", self._action_payload(event)

        if isinstance(event, ObservationEvent):
            text = _join_content(event.observation.to_llm_content)
            return (
                "observation",
                {
                    "tool_name": event.tool_name,
                    "tool_call_id": event.tool_call_id,
                    "action_id": event.action_id,
                    "content": redact_secrets(_cap_text(text)) or "",
                    "is_error": bool(event.observation.is_error),
                    "observation_type": type(event.observation).__name__,
                },
            )

        if isinstance(event, UserRejectObservation):
            return (
                "rejection",
                {
                    "tool_name": event.tool_name,
                    "action_id": event.action_id,
                    "reason": event.rejection_reason,
                },
            )

        if isinstance(event, AgentErrorEvent):
            return (
                "error",
                {
                    "message": redact_secrets(_cap_text(event.error, 4000)) or "",
                    "tool_name": event.tool_name,
                },
            )

        if isinstance(event, ConversationErrorEvent):
            return (
                "error",
                {
                    "message": redact_secrets(_cap_text(event.detail, 4000)) or "",
                    "code": event.code,
                },
            )

        if isinstance(event, SecurityAnalysisEvent):
            return (
                "security",
                {
                    "analyzer": event.analyzer,
                    "policy": event.policy,
                    "risks": {
                        str(key): getattr(value, "value", str(value))
                        for key, value in event.risks.items()
                    },
                },
            )

        if isinstance(event, (Condensation, CondensationSummaryEvent)):
            return (
                "condensation",
                {
                    "summary": _cap_text(getattr(event, "summary", "") or ""),
                    "forgotten": len(getattr(event, "forgotten_event_ids", set()) or set()),
                },
            )

        if isinstance(event, (PauseEvent, InterruptEvent)):
            return (
                "status",
                {
                    "status": "paused",
                    "detail": "interrupted" if isinstance(event, InterruptEvent) else "paused",
                },
            )

        return None

    def _action_payload(self, event: ActionEvent) -> dict[str, Any]:
        return {
            "id": event.id,
            "tool_name": event.tool_name,
            "tool_call_id": event.tool_call_id,
            "summary": event.summary or event.tool_name,
            "security_risk": getattr(event.security_risk, "value", str(event.security_risk)),
            "thought": _cap_text(_join_content(event.thought)) or "",
            "reasoning_content": _cap_text(event.reasoning_content) or "",
            "action": _cap_json(
                event.action.model_dump(mode="json") if event.action is not None else None
            ),
        }

    def _pending_action_payload(self, event: ActionEvent) -> PendingAction:
        payload = self._action_payload(event)
        return PendingAction(
            id=payload["id"],
            tool_name=payload["tool_name"],
            tool_call_id=payload["tool_call_id"],
            summary=payload["summary"],
            security_risk=payload["security_risk"],
            action=payload["action"],
            thought=payload["thought"],
        )

    def list_artifacts(self, limit: int = 500) -> list[dict[str, Any]]:
        root = self.workspace.resolve()
        if not root.exists():
            return []
        items: list[dict[str, Any]] = []
        for path in root.rglob("*"):
            if not path.is_file():
                continue
            relative = path.relative_to(root)
            if any(part.startswith(".") for part in relative.parts):
                continue
            try:
                stat = path.stat()
            except OSError:
                continue
            items.append(
                {
                    "path": relative.as_posix(),
                    "size": stat.st_size,
                    "modified_at": datetime.fromtimestamp(
                        stat.st_mtime, tz=timezone.utc
                    ).isoformat(timespec="seconds"),
                }
            )
        items.sort(key=lambda item: item["modified_at"], reverse=True)
        return items[:limit]

    def artifact_path(self, relative: str) -> Path:
        root = self.workspace.resolve()
        target = (root / relative).resolve()
        if not target.is_relative_to(root):
            raise ValueError("artifact path escapes the session workspace")
        if not target.is_file():
            raise FileNotFoundError(relative)
        return target

    def can_evict(self) -> bool:
        """Safe to drop from memory: no turn, no SSE subscriber, no in-flight request."""
        lock = getattr(self, "_thread_lock", None)
        if lock is not None:
            if not lock.acquire(blocking=False):
                return False
            lock.release()
        task_running = self._task is not None and not self._task.done()
        return (
            not task_running
            and self._bus.subscriber_count == 0
            and self.status in ("idle", "error")
        )

    async def close(self) -> None:
        task = self._task
        if task is not None and not task.done():
            if self.conversation is not None:
                with suppress(Exception):
                    self.conversation.interrupt()
            task.cancel()
            with suppress(Exception):
                await asyncio.wait_for(task, timeout=10)
        if self.conversation is not None:
            with suppress(Exception):
                await asyncio.to_thread(self.conversation.close)
        self._store.update(self.id, last_seq=self._bus.last_seq)


class RuntimeManager:
    def __init__(
        self,
        settings: Settings | None = None,
        runtime_factory: Any = None,
        max_open_sessions: int | None = None,
    ) -> None:
        self._settings = settings or get_settings()
        self._store = SessionStore(self._settings.db_path)
        self._runtimes: dict[str, SessionRuntime] = {}
        self._lock = asyncio.Lock()
        self._runtime_factory = (
            runtime_factory
            or (lambda record: SessionRuntime.create(record, self._settings, self._store))
        )
        self._max_open_sessions = (
            max_open_sessions
            if max_open_sessions is not None
            else self._settings.harness_max_open_sessions
        )
        self._last_used: dict[str, float] = {}

    @property
    def store(self) -> SessionStore:
        return self._store

    def _touch(self, session_id: str) -> None:
        self._last_used[session_id] = time.monotonic()

    async def _evict_if_needed(self, keep: str | None = None) -> None:
        """Close least-recently-used idle runtimes until under the cap.

        Persisted state lets an evicted session be re-created on demand, so
        this only frees memory; it never loses conversation history.
        """
        while len(self._runtimes) > self._max_open_sessions:
            candidates = [
                (self._last_used.get(sid, 0.0), sid)
                for sid, runtime in self._runtimes.items()
                if sid != keep and runtime.can_evict()
            ]
            if not candidates:
                return
            _, victim = min(candidates)
            runtime = self._runtimes.pop(victim)
            self._last_used.pop(victim, None)
            with suppress(Exception):
                await runtime.close()
            logger.info("evicted idle runtime %s from memory", victim)

    def mark_stale_running_sessions(self) -> None:
        for record in self._store.list():
            if record["status"] == "running":
                self._store.update(record["id"], status="idle")

    async def get(self, session_id: str) -> SessionRuntime:
        runtime = self._runtimes.get(session_id)
        if runtime is not None:
            self._touch(session_id)
            return runtime
        async with self._lock:
            runtime = self._runtimes.get(session_id)
            if runtime is not None:
                self._touch(session_id)
                return runtime
            record = self._store.get(session_id)
            if record is None:
                raise SessionNotFoundError(session_id)
            runtime = await self._runtime_factory(record)
            self._runtimes[session_id] = runtime
            self._touch(session_id)
        await self._evict_if_needed(keep=session_id)
        return runtime

    def peek(self, session_id: str) -> SessionRuntime | None:
        return self._runtimes.get(session_id)

    async def create(self, request: SessionCreate) -> SessionRuntime:
        session_id = str(uuid.uuid4())
        workspace = self._settings.workspaces_dir / session_id
        persistence = self._settings.persistence_dir / session_id
        bot: dict[str, Any] | None = None
        if request.bot_id:
            bot = self._store.get_bot(request.bot_id)
            if bot is None:
                raise BotNotFoundError(request.bot_id)
        workspace.mkdir(parents=True, exist_ok=True)
        persistence.mkdir(parents=True, exist_ok=True)
        metadata = dict(request.metadata or {})
        metadata["auto_title"] = request.title is None
        if bot is not None:
            metadata.update(
                {
                    "bot_id": bot["id"],
                    "bot_name": bot["name"],
                    "bot_emoji": bot["emoji"],
                    "bot_avatar": bot.get("avatar") or "avatar-user",
                    "bot_role": bot["role"],
                }
            )
        preset = bot["preset"] if bot is not None else request.preset
        requested_model = bot["model"] if bot is not None else request.model
        record = {
            "id": session_id,
            "title": request.title or (bot["name"] if bot is not None else "新会话"),
            "preset": preset,
            "model": resolve_model(requested_model, preset),
            "status": "idle",
            "confirmation": request.confirmation,
            "workspace": str(workspace),
            "persistence_dir": str(persistence),
            "created_at": utc_now(),
            "updated_at": utc_now(),
            "last_seq": 0,
            "error": None,
            "metadata": metadata,
        }
        self._store.create(record)
        try:
            runtime = await self._runtime_factory(record)
        except Exception:
            self._store.delete(session_id)
            shutil.rmtree(workspace, ignore_errors=True)
            shutil.rmtree(persistence, ignore_errors=True)
            raise
        self._runtimes[session_id] = runtime
        self._touch(session_id)
        await self._evict_if_needed(keep=session_id)
        return runtime

    def list_infos(self, include_internal: bool = False) -> list[SessionInfo]:
        infos: list[SessionInfo] = []
        for record in self._store.list():
            if not include_internal and is_internal_session(record):
                continue
            runtime = self._runtimes.get(record["id"])
            if runtime is not None:
                infos.append(runtime.info())
                continue
            infos.append(
                SessionInfo(
                    id=record["id"],
                    title=record["title"],
                    preset=record["preset"],
                    model=record["model"],
                    status=record["status"],
                    confirmation=record["confirmation"],
                    created_at=record["created_at"],
                    updated_at=record["updated_at"],
                    last_seq=record["last_seq"],
                    pending_count=0,
                    pinned=bool(record.get("pinned")),
                    bot_id=(record.get("metadata") or {}).get("bot_id"),
                    error=record.get("error"),
                    metadata=record.get("metadata") or {},
                )
            )
        return infos

    async def delete(self, session_id: str, *, purge: bool = False) -> None:
        record = self._store.get(session_id)
        if record is None:
            raise SessionNotFoundError(session_id)
        runtime = self._runtimes.pop(session_id, None)
        if runtime is not None:
            await runtime.close()
        self._store.delete(session_id)
        if purge:
            shutil.rmtree(record["workspace"], ignore_errors=True)
            shutil.rmtree(record["persistence_dir"], ignore_errors=True)
            shutil.rmtree(self._settings.sessions_dir / session_id, ignore_errors=True)

    async def close_all(self) -> None:
        runtimes = list(self._runtimes.values())
        self._runtimes.clear()
        for runtime in runtimes:
            with suppress(Exception):
                await runtime.close()
