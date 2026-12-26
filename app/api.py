from __future__ import annotations

import asyncio
import json
import logging
import mimetypes
import re
import secrets
import uuid
from datetime import date, timedelta
from typing import Any
from urllib.parse import quote

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    Query,
    Request,
    UploadFile,
    status,
)
from fastapi.responses import FileResponse, Response
from sse_starlette.sse import EventSourceResponse

from app import __version__
from app import tts as speech
from app.agents import (
    MODEL_TIERS,
    PRESET_DESCRIPTIONS,
    USAGE_CURRENCY,
    preset_tools,
    resolve_model,
)
from app.attachments import (
    AttachmentError,
    AttachmentTooLarge,
    load_upload,
    save_upload,
    upload_path,
)
from app.automations import compute_next_ts, describe_schedule
from app.pricing import load_price_overrides, resolve_price
from app.rooms import RoomBusyError, RoomNotFoundError
from app.search import search_all
from app.config import get_settings
from app.memory import append_note, delete_note, notes_path, read_notes
from app.runtime import (
    BotNotFoundError,
    RuntimeManager,
    SessionBusyError,
    SessionNotFoundError,
    SessionRuntime,
    SessionStateError,
)
from app.schemas import (
    ApprovalRequest,
    ArtifactInfo,
    AutomationCreate,
    AutomationInfo,
    AutomationUpdate,
    BotCreate,
    BotInfo,
    BotUpdate,
    EventFrame,
    HealthResponse,
    MemoryNoteCreate,
    MessageCreate,
    ModelInfo,
    ModelPriceInfo,
    PresetInfo,
    RoomCreate,
    RoomMessageCreate,
    RoomUpdate,
    SessionCreate,
    SessionInfo,
    SessionUpdate,
    TtsRequest,
    UploadInfo,
)
from app.storage import utc_now


logger = logging.getLogger("starbot.api")

router = APIRouter()


def require_auth(request: Request) -> None:
    expected = get_settings().harness_api_token.get_secret_value()
    if not expected:
        return
    header = request.headers.get("authorization", "")
    provided = header[7:] if header.lower().startswith("bearer ") else ""
    provided = provided or request.headers.get("x-api-key", "")
    provided = provided or request.query_params.get("token", "")
    if not secrets.compare_digest(provided, expected):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="invalid or missing API token",
        )


def get_manager(request: Request) -> RuntimeManager:
    return request.app.state.manager


async def _runtime(manager: RuntimeManager, session_id: str) -> SessionRuntime:
    try:
        return await manager.get(session_id)
    except SessionNotFoundError as exc:
        raise HTTPException(status_code=404, detail="session not found") from exc
    except Exception as exc:  # noqa: BLE001 - loading may fail on bad config
        logger.exception("failed to load session %s", session_id)
        raise HTTPException(
            status_code=500, detail=f"failed to load session: {exc}"
        ) from exc


@router.get("/health", response_model=HealthResponse, dependencies=[Depends(require_auth)])
async def health() -> HealthResponse:
    settings = get_settings()
    return HealthResponse(
        status="ok",
        version=__version__,
        model=settings.harness_default_model,
        presets=list(PRESET_DESCRIPTIONS.keys()),
        features=[
            "bots",
            "memory",
            "automations",
            "artifacts",
            "approvals",
            "model_switch",
            "attachments",
            "vision",
            "search",
            "usage",
            "references",
            "compaction",
            "room_memory",
            "pricing",
            "tts",
        ],
    )


@router.post("/tts", dependencies=[Depends(require_auth)])
async def synthesize_speech(body: TtsRequest) -> Response:
    text = body.text.strip()
    if not text:
        raise HTTPException(status_code=400, detail="text is empty")
    try:
        audio = await speech.synthesize(text, voice=body.voice, rate=body.rate)
    except Exception as exc:
        logger.exception("speech synthesis failed")
        raise HTTPException(
            status_code=502, detail="speech synthesis failed"
        ) from exc
    return Response(content=audio, media_type="audio/mpeg")


@router.get("/models", dependencies=[Depends(require_auth)])
async def models() -> dict[str, Any]:
    settings = get_settings()
    overrides = load_price_overrides(settings.harness_pricing_file)
    items = []
    for tier, attribute in MODEL_TIERS.items():
        model_id = getattr(settings, attribute)
        price = resolve_price(model_id, overrides)
        items.append(
            ModelInfo(
                tier=tier,
                model=model_id,
                pricing=(
                    ModelPriceInfo(
                        input=price.input,
                        output=price.output,
                        cache_read=price.cache_read,
                        cache_write=price.cache_write,
                        source=price.source,
                        currency=USAGE_CURRENCY,
                    )
                    if price is not None
                    else None
                ),
            )
        )
    return {
        "models": items,
        "default": settings.harness_default_model,
        "strong": settings.harness_default_model_strong,
        "fast": settings.harness_default_model_fast,
        "currency": USAGE_CURRENCY,
    }


@router.get("/presets", response_model=list[PresetInfo], dependencies=[Depends(require_auth)])
async def presets() -> list[PresetInfo]:
    return [
        PresetInfo(
            name=name,
            description=description,
            tools=preset_tools(name),  # type: ignore[arg-type]
        )
        for name, description in PRESET_DESCRIPTIONS.items()
    ]


@router.get("/search", dependencies=[Depends(require_auth)])
async def search(
    q: str = Query(min_length=1, max_length=100),
    limit: int = Query(default=40, ge=1, le=80),
    manager: RuntimeManager = Depends(get_manager),
) -> dict[str, Any]:
    settings = get_settings()
    items = search_all(
        manager.store,
        settings.sessions_dir,
        settings.data_dir / "rooms",
        q.strip(),
        limit,
    )
    return {"query": q, "items": items}


def _empty_usage() -> dict[str, float]:
    return {
        "prompt_tokens": 0,
        "completion_tokens": 0,
        "cache_read_tokens": 0,
        "cache_write_tokens": 0,
        "reasoning_tokens": 0,
        "cost": 0.0,
        "turns": 0,
    }


def _add_usage(target: dict[str, Any], row: dict[str, Any]) -> None:
    for key in (
        "prompt_tokens",
        "completion_tokens",
        "cache_read_tokens",
        "cache_write_tokens",
        "reasoning_tokens",
    ):
        target[key] = int(target.get(key) or 0) + int(row.get(key) or 0)
    target["cost"] = float(target.get("cost") or 0) + float(row.get("cost") or 0)
    target["turns"] = int(target.get("turns") or 0) + int(row.get("turns") or 0)


@router.get("/usage", dependencies=[Depends(require_auth)])
async def usage(
    days: int = Query(default=7, ge=1, le=365),
    manager: RuntimeManager = Depends(get_manager),
) -> dict[str, Any]:
    today = date.today()
    since = today - timedelta(days=days - 1)
    rows = manager.store.usage_rows(since.isoformat())
    bots = {bot["id"]: bot for bot in manager.store.list_bots()}

    daily = []
    daily_index: dict[str, dict[str, Any]] = {}
    for offset in range(days):
        day = (since + timedelta(days=offset)).isoformat()
        item = {"day": day, **_empty_usage()}
        daily.append(item)
        daily_index[day] = item

    total = _empty_usage()
    by_bot: dict[str, dict[str, Any]] = {}
    by_model: dict[str, dict[str, Any]] = {}
    for row in rows:
        bucket = daily_index.get(str(row.get("day") or ""))
        if bucket is not None:
            _add_usage(bucket, row)
        _add_usage(total, row)

        bot_id = str(row.get("bot_id") or "")
        bot_entry = by_bot.setdefault(bot_id, {"bot_id": bot_id, **_empty_usage()})
        _add_usage(bot_entry, row)

        model = str(row.get("model") or "未知模型")
        model_entry = by_model.setdefault(model, {"model": model, **_empty_usage()})
        _add_usage(model_entry, row)

    bot_items = []
    for entry in by_bot.values():
        bot = bots.get(entry["bot_id"]) or {}
        bot_items.append(
            {
                **entry,
                "name": bot.get("name") or ("未绑定 Agent" if not entry["bot_id"] else "已删除的 Agent"),
                "emoji": bot.get("emoji") or "🤖",
                "avatar": bot.get("avatar") or "avatar-user",
            }
        )
    bot_items.sort(key=lambda item: (item["cost"], item["prompt_tokens"]), reverse=True)
    model_items = list(by_model.values())
    model_items.sort(
        key=lambda item: (item["cost"], item["prompt_tokens"]), reverse=True
    )
    for item in [total, *daily, *bot_items, *model_items]:
        item["tokens"] = item["prompt_tokens"] + item["completion_tokens"]

    return {
        "days": days,
        "since": since.isoformat(),
        "currency": USAGE_CURRENCY,
        "total": total,
        "daily": daily,
        "by_bot": bot_items,
        "by_model": model_items,
    }


def _bot_info(record: dict[str, Any], last: dict[str, Any] | None = None) -> BotInfo:
    return BotInfo(
        id=record["id"],
        name=record["name"],
        emoji=record["emoji"],
        avatar=record.get("avatar") or "avatar-user",
        role=record["role"],
        preset=record["preset"],
        model=record["model"],
        model_id=resolve_model(record["model"], record["preset"]),
        pinned=bool(record.get("pinned")),
        created_at=record["created_at"],
        updated_at=record["updated_at"],
        last_session=last,
    )


@router.get("/bots", response_model=list[BotInfo], dependencies=[Depends(require_auth)])
async def list_bots(manager: RuntimeManager = Depends(get_manager)) -> list[BotInfo]:
    latest = manager.store.last_sessions_by_bot()
    return [_bot_info(bot, latest.get(bot["id"])) for bot in manager.store.list_bots()]


@router.post(
    "/bots",
    response_model=BotInfo,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(require_auth)],
)
async def create_bot(
    body: BotCreate, manager: RuntimeManager = Depends(get_manager)
) -> BotInfo:
    now = utc_now()
    record = {
        "id": str(uuid.uuid4()),
        "name": body.name.strip(),
        "emoji": body.emoji.strip() or "🤖",
        "avatar": body.avatar or "avatar-user",
        "role": body.role.strip(),
        "preset": body.preset,
        "model": body.model,
        "pinned": body.pinned,
        "created_at": now,
        "updated_at": now,
    }
    manager.store.create_bot(record)
    return _bot_info(record)


@router.put(
    "/bots/{bot_id}",
    response_model=BotInfo,
    dependencies=[Depends(require_auth)],
)
@router.patch(
    "/bots/{bot_id}",
    response_model=BotInfo,
    dependencies=[Depends(require_auth)],
)
async def update_bot(
    bot_id: str,
    body: BotUpdate,
    manager: RuntimeManager = Depends(get_manager),
) -> BotInfo:
    record = manager.store.get_bot(bot_id)
    if record is None:
        raise HTTPException(status_code=404, detail="bot not found")
    fields: dict[str, Any] = {}
    if body.name is not None:
        fields["name"] = body.name.strip()
    if body.emoji is not None:
        fields["emoji"] = body.emoji.strip() or "🤖"
    if body.avatar is not None:
        fields["avatar"] = body.avatar or "avatar-user"
    if body.role is not None:
        fields["role"] = body.role.strip()
    if body.preset is not None:
        fields["preset"] = body.preset
    if body.model is not None:
        fields["model"] = body.model
    if body.pinned is not None:
        fields["pinned"] = body.pinned
    if not fields:
        raise HTTPException(status_code=400, detail="no fields to update")
    manager.store.update_bot(bot_id, **fields)
    record = manager.store.get_bot(bot_id) or record
    latest = manager.store.last_sessions_by_bot().get(bot_id)
    return _bot_info(record, latest)


@router.delete(
    "/bots/{bot_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    dependencies=[Depends(require_auth)],
)
async def delete_bot(
    bot_id: str, manager: RuntimeManager = Depends(get_manager)
) -> None:
    if manager.store.get_bot(bot_id) is None:
        raise HTTPException(status_code=404, detail="bot not found")
    manager.store.delete_bot(bot_id)


def _automation_info(
    record: dict[str, Any], bot: dict[str, Any] | None
) -> AutomationInfo:
    return AutomationInfo(
        id=record["id"],
        name=record["name"],
        bot_id=record["bot_id"],
        bot_name=(bot or {}).get("name", ""),
        bot_emoji=(bot or {}).get("emoji", "🤖"),
        bot_avatar=(bot or {}).get("avatar", "avatar-user"),
        prompt=record["prompt"],
        schedule_kind=record["schedule_kind"],
        schedule_text=describe_schedule(record),
        time_of_day=record["time_of_day"],
        weekdays=list(record.get("weekdays") or []),
        interval_minutes=int(record.get("interval_minutes") or 60),
        enabled=bool(record["enabled"]),
        next_run_ts=record.get("next_run_ts"),
        last_run_ts=record.get("last_run_ts"),
        last_status=record.get("last_status"),
        last_error=record.get("last_error"),
        last_session_id=record.get("last_session_id"),
        created_at=record["created_at"],
        updated_at=record["updated_at"],
    )


def _rooms(request: Request):
    return request.app.state.rooms


@router.get("/rooms", dependencies=[Depends(require_auth)])
async def list_rooms(request: Request) -> list[dict[str, Any]]:
    return _rooms(request).list_rooms()


@router.post(
    "/rooms", status_code=status.HTTP_201_CREATED, dependencies=[Depends(require_auth)]
)
async def create_room(body: RoomCreate, request: Request) -> dict[str, Any]:
    try:
        return _rooms(request).create(
            body.name, body.emoji, body.member_ids, body.mode
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.get("/rooms/{room_id}", dependencies=[Depends(require_auth)])
async def get_room(room_id: str, request: Request) -> dict[str, Any]:
    room = _rooms(request).get_room(room_id)
    if room is None:
        raise HTTPException(status_code=404, detail="room not found")
    return room


@router.put("/rooms/{room_id}", dependencies=[Depends(require_auth)])
@router.patch("/rooms/{room_id}", dependencies=[Depends(require_auth)])
async def update_room(
    room_id: str, body: RoomUpdate, request: Request
) -> dict[str, Any]:
    try:
        return _rooms(request).update(
            room_id,
            name=body.name,
            emoji=body.emoji,
            member_ids=body.member_ids,
            mode=body.mode,
        )
    except RoomNotFoundError as exc:
        raise HTTPException(status_code=404, detail="room not found") from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.delete(
    "/rooms/{room_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    dependencies=[Depends(require_auth)],
)
async def delete_room(room_id: str, request: Request) -> None:
    try:
        _rooms(request).delete(room_id)
    except RoomNotFoundError as exc:
        raise HTTPException(status_code=404, detail="room not found") from exc


@router.get("/rooms/{room_id}/messages", dependencies=[Depends(require_auth)])
async def list_room_messages(room_id: str, request: Request) -> dict[str, Any]:
    service = _rooms(request)
    if service.get_room(room_id) is None:
        raise HTTPException(status_code=404, detail="room not found")
    messages = service.read_messages(room_id)
    return {
        "messages": messages,
        "pending": any(item.get("status") == "pending" for item in messages),
    }


@router.post(
    "/rooms/{room_id}/messages",
    status_code=status.HTTP_202_ACCEPTED,
    dependencies=[Depends(require_auth)],
)
async def send_room_message(
    room_id: str, body: RoomMessageCreate, request: Request
) -> dict[str, Any]:
    try:
        return await _rooms(request).send(room_id, body.content)
    except RoomNotFoundError as exc:
        raise HTTPException(status_code=404, detail="room not found") from exc
    except RoomBusyError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.get(
    "/rooms/{room_id}/memory", dependencies=[Depends(require_auth)]
)
async def list_room_memory(room_id: str, request: Request) -> dict[str, Any]:
    service = _rooms(request)
    if service.get_room(room_id) is None:
        raise HTTPException(status_code=404, detail="room not found")
    return {"notes": service.memory_notes(room_id)}


@router.post(
    "/rooms/{room_id}/memory",
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(require_auth)],
)
async def add_room_memory(
    room_id: str, body: MemoryNoteCreate, request: Request
) -> dict[str, Any]:
    try:
        return _rooms(request).add_memory(room_id, body.text)
    except RoomNotFoundError as exc:
        raise HTTPException(status_code=404, detail="room not found") from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.delete(
    "/rooms/{room_id}/memory/{note_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    dependencies=[Depends(require_auth)],
)
async def delete_room_memory(
    room_id: str, note_id: str, request: Request
) -> None:
    try:
        removed = _rooms(request).delete_memory(room_id, note_id)
    except RoomNotFoundError as exc:
        raise HTTPException(status_code=404, detail="room not found") from exc
    if not removed:
        raise HTTPException(status_code=404, detail="memory note not found")


@router.get(
    "/automations",
    response_model=list[AutomationInfo],
    dependencies=[Depends(require_auth)],
)
async def list_automations(
    manager: RuntimeManager = Depends(get_manager),
) -> list[AutomationInfo]:
    bots = {bot["id"]: bot for bot in manager.store.list_bots()}
    return [
        _automation_info(record, bots.get(record["bot_id"]))
        for record in manager.store.list_automations()
    ]


@router.post(
    "/automations",
    response_model=AutomationInfo,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(require_auth)],
)
async def create_automation(
    body: AutomationCreate,
    manager: RuntimeManager = Depends(get_manager),
) -> AutomationInfo:
    bot = manager.store.get_bot(body.bot_id)
    if bot is None:
        raise HTTPException(status_code=404, detail="bot not found")
    now = utc_now()
    record = {
        "id": str(uuid.uuid4()),
        "name": body.name.strip(),
        "bot_id": body.bot_id,
        "prompt": body.prompt.strip(),
        "schedule_kind": body.schedule_kind,
        "time_of_day": body.time_of_day,
        "weekdays": body.weekdays,
        "interval_minutes": body.interval_minutes,
        "enabled": body.enabled,
        "last_status": None,
        "last_error": None,
        "created_at": now,
        "updated_at": now,
    }
    record["next_run_ts"] = compute_next_ts(record)
    manager.store.create_automation(record)
    return _automation_info(record, bot)


@router.put(
    "/automations/{automation_id}",
    response_model=AutomationInfo,
    dependencies=[Depends(require_auth)],
)
@router.patch(
    "/automations/{automation_id}",
    response_model=AutomationInfo,
    dependencies=[Depends(require_auth)],
)
async def update_automation(
    automation_id: str,
    body: AutomationUpdate,
    manager: RuntimeManager = Depends(get_manager),
) -> AutomationInfo:
    record = manager.store.get_automation(automation_id)
    if record is None:
        raise HTTPException(status_code=404, detail="automation not found")
    fields: dict[str, Any] = {}
    for key in ("name", "prompt", "schedule_kind", "time_of_day"):
        value = getattr(body, key)
        if value is not None:
            fields[key] = value.strip() if isinstance(value, str) else value
    if body.weekdays is not None:
        fields["weekdays"] = body.weekdays
    if body.interval_minutes is not None:
        fields["interval_minutes"] = body.interval_minutes
    if body.enabled is not None:
        fields["enabled"] = body.enabled
    if body.bot_id is not None:
        if manager.store.get_bot(body.bot_id) is None:
            raise HTTPException(status_code=404, detail="bot not found")
        fields["bot_id"] = body.bot_id
    if not fields:
        raise HTTPException(status_code=400, detail="no fields to update")

    merged = {**record, **fields}
    fields["next_run_ts"] = compute_next_ts(merged)
    manager.store.update_automation(automation_id, **fields)
    record = manager.store.get_automation(automation_id) or merged
    bot = manager.store.get_bot(record["bot_id"])
    return _automation_info(record, bot)


@router.delete(
    "/automations/{automation_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    dependencies=[Depends(require_auth)],
)
async def delete_automation(
    automation_id: str, manager: RuntimeManager = Depends(get_manager)
) -> None:
    if manager.store.get_automation(automation_id) is None:
        raise HTTPException(status_code=404, detail="automation not found")
    manager.store.delete_automation(automation_id)


@router.post(
    "/automations/{automation_id}/run",
    dependencies=[Depends(require_auth)],
)
async def run_automation(
    automation_id: str,
    request: Request,
    manager: RuntimeManager = Depends(get_manager),
) -> dict[str, Any]:
    record = manager.store.get_automation(automation_id)
    if record is None:
        raise HTTPException(status_code=404, detail="automation not found")
    scheduler = getattr(request.app.state, "scheduler", None)
    if scheduler is None:
        raise HTTPException(status_code=503, detail="scheduler is not running")
    asyncio.create_task(scheduler.run(automation_id, manual=True))
    return {"status": "accepted", "automation_id": automation_id}


@router.get(
    "/bots/{bot_id}/memory",
    dependencies=[Depends(require_auth)],
)
async def list_bot_memory(
    bot_id: str, manager: RuntimeManager = Depends(get_manager)
) -> dict[str, Any]:
    if manager.store.get_bot(bot_id) is None:
        raise HTTPException(status_code=404, detail="bot not found")
    path = notes_path(get_settings().data_dir, bot_id)
    return {"notes": read_notes(path)}


@router.post(
    "/bots/{bot_id}/memory",
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(require_auth)],
)
async def add_bot_memory(
    bot_id: str,
    body: MemoryNoteCreate,
    manager: RuntimeManager = Depends(get_manager),
) -> dict[str, Any]:
    if manager.store.get_bot(bot_id) is None:
        raise HTTPException(status_code=404, detail="bot not found")
    path = notes_path(get_settings().data_dir, bot_id)
    try:
        note = append_note(path, body.text, source="manual")
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    return note


@router.delete(
    "/bots/{bot_id}/memory/{note_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    dependencies=[Depends(require_auth)],
)
async def delete_bot_memory(
    bot_id: str,
    note_id: str,
    manager: RuntimeManager = Depends(get_manager),
) -> None:
    if manager.store.get_bot(bot_id) is None:
        raise HTTPException(status_code=404, detail="bot not found")
    path = notes_path(get_settings().data_dir, bot_id)
    if not delete_note(path, note_id):
        raise HTTPException(status_code=404, detail="memory note not found")


@router.post(
    "/sessions",
    response_model=SessionInfo,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(require_auth)],
)
async def create_session(
    body: SessionCreate, manager: RuntimeManager = Depends(get_manager)
) -> SessionInfo:
    try:
        runtime = await manager.create(body)
    except BotNotFoundError as exc:
        raise HTTPException(status_code=404, detail="bot not found") from exc
    except RuntimeError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("failed to create session")
        raise HTTPException(status_code=500, detail=f"failed to create session: {exc}") from exc
    return runtime.info()


@router.get(
    "/sessions", response_model=list[SessionInfo], dependencies=[Depends(require_auth)]
)
async def list_sessions(
    include_internal: bool = Query(
        default=False, description="Include technical sessions owned by rooms"
    ),
    manager: RuntimeManager = Depends(get_manager),
) -> list[SessionInfo]:
    return manager.list_infos(include_internal=include_internal)


@router.get(
    "/sessions/{session_id}",
    response_model=SessionInfo,
    dependencies=[Depends(require_auth)],
)
async def get_session(
    session_id: str, manager: RuntimeManager = Depends(get_manager)
) -> SessionInfo:
    runtime = await _runtime(manager, session_id)
    return runtime.info()


@router.put(
    "/sessions/{session_id}",
    response_model=SessionInfo,
    dependencies=[Depends(require_auth)],
)
@router.patch(
    "/sessions/{session_id}",
    response_model=SessionInfo,
    dependencies=[Depends(require_auth)],
)
async def update_session(
    session_id: str,
    body: SessionUpdate,
    manager: RuntimeManager = Depends(get_manager),
) -> SessionInfo:
    if body.title is None and body.pinned is None and body.model is None:
        raise HTTPException(status_code=400, detail="no fields to update")
    runtime = await _runtime(manager, session_id)
    title = body.title.strip() if isinstance(body.title, str) else None
    if body.title is not None and not title:
        raise HTTPException(status_code=400, detail="title must not be empty")
    info = runtime.update_session(title=title, pinned=body.pinned)
    if body.model:
        try:
            info = await runtime.switch_model(body.model)
        except (SessionBusyError, SessionStateError) as exc:
            raise HTTPException(status_code=409, detail=str(exc)) from exc
    return info


@router.delete(
    "/sessions/{session_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    dependencies=[Depends(require_auth)],
)
async def delete_session(
    session_id: str,
    purge: bool = Query(default=False, description="Also delete workspace and persisted events"),
    manager: RuntimeManager = Depends(get_manager),
) -> None:
    try:
        await manager.delete(session_id, purge=purge)
    except SessionNotFoundError as exc:
        raise HTTPException(status_code=404, detail="session not found") from exc


@router.post(
    "/sessions/{session_id}/uploads",
    response_model=UploadInfo,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(require_auth)],
)
async def upload_session_file(
    session_id: str,
    file: UploadFile = File(...),
    name: str | None = Form(default=None),
    manager: RuntimeManager = Depends(get_manager),
) -> UploadInfo:
    runtime = await _runtime(manager, session_id)
    settings = get_settings()
    try:
        meta = await save_upload(
            runtime.workspace,
            file,
            max_bytes=settings.harness_attachment_max_mb * 1024 * 1024,
            max_text_chars=settings.harness_attachment_max_chars,
            display_name=name,
        )
    except AttachmentTooLarge as exc:
        raise HTTPException(status_code=413, detail=str(exc)) from exc
    except AttachmentError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    return UploadInfo(**meta)


def _upload_response(path, meta: dict[str, Any]) -> FileResponse:
    """Serve an uploaded file as a download.

    ``inline`` would let an uploaded HTML/SVG page run scripts on the API
    origin; attachments are still rendered by the clients through the image
    and file preview screens.
    """
    return FileResponse(
        path,
        media_type=str(meta.get("mime") or "application/octet-stream"),
        filename=str(meta.get("name") or "file"),
        content_disposition_type="attachment",
    )


@router.get(
    "/sessions/{session_id}/uploads/{upload_id}",
    dependencies=[Depends(require_auth)],
)
async def get_session_upload(
    session_id: str,
    upload_id: str,
    manager: RuntimeManager = Depends(get_manager),
) -> FileResponse:
    runtime = await _runtime(manager, session_id)
    try:
        meta = load_upload(runtime.workspace, upload_id)
        path = upload_path(runtime.workspace, upload_id, meta)
    except AttachmentError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc
    return _upload_response(path, meta)


@router.post(
    "/sessions/{session_id}/messages",
    status_code=status.HTTP_202_ACCEPTED,
    dependencies=[Depends(require_auth)],
)
async def send_message(
    session_id: str,
    body: MessageCreate,
    manager: RuntimeManager = Depends(get_manager),
) -> dict[str, Any]:
    runtime = await _runtime(manager, session_id)
    try:
        await runtime.send_message(
            body.content, body.attachment_ids, body.reference_session_ids
        )
    except SessionBusyError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    except SessionStateError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    return {"status": "accepted", "session": runtime.info().model_dump()}


@router.get(
    "/sessions/{session_id}/pending",
    dependencies=[Depends(require_auth)],
)
async def pending_actions(
    session_id: str, manager: RuntimeManager = Depends(get_manager)
) -> dict[str, Any]:
    runtime = await _runtime(manager, session_id)
    actions = [item.model_dump() for item in runtime.pending_payload()]
    return {"count": len(actions), "actions": actions}


@router.post(
    "/sessions/{session_id}/approval",
    response_model=SessionInfo,
    dependencies=[Depends(require_auth)],
)
async def resolve_approval(
    session_id: str,
    body: ApprovalRequest,
    manager: RuntimeManager = Depends(get_manager),
) -> SessionInfo:
    runtime = await _runtime(manager, session_id)
    try:
        await runtime.resolve_approval(body.decision, body.reason)
    except SessionStateError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    return runtime.info()


@router.post(
    "/sessions/{session_id}/interrupt",
    response_model=SessionInfo,
    dependencies=[Depends(require_auth)],
)
async def interrupt_session(
    session_id: str, manager: RuntimeManager = Depends(get_manager)
) -> SessionInfo:
    runtime = await _runtime(manager, session_id)
    await runtime.interrupt()
    return runtime.info()


@router.post(
    "/sessions/{session_id}/compact",
    response_model=SessionInfo,
    dependencies=[Depends(require_auth)],
)
async def compact_session(
    session_id: str, manager: RuntimeManager = Depends(get_manager)
) -> SessionInfo:
    runtime = await _runtime(manager, session_id)
    try:
        await runtime.compact()
    except (SessionBusyError, SessionStateError) as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    return runtime.info()


@router.get(
    "/sessions/{session_id}/artifacts",
    response_model=list[ArtifactInfo],
    dependencies=[Depends(require_auth)],
)
async def list_artifacts(
    session_id: str, manager: RuntimeManager = Depends(get_manager)
) -> list[ArtifactInfo]:
    runtime = await _runtime(manager, session_id)
    return [ArtifactInfo(**item) for item in runtime.list_artifacts()]


@router.get(
    "/sessions/{session_id}/artifacts/{artifact_path:path}",
    dependencies=[Depends(require_auth)],
)
async def download_artifact(
    session_id: str,
    artifact_path: str,
    manager: RuntimeManager = Depends(get_manager),
) -> FileResponse:
    runtime = await _runtime(manager, session_id)
    try:
        path = runtime.artifact_path(artifact_path)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except FileNotFoundError as exc:
        raise HTTPException(status_code=404, detail="artifact not found") from exc
    media_type = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    if media_type.startswith("text/"):
        media_type += "; charset=utf-8"
    return FileResponse(path, media_type=media_type)


@router.get(
    "/sessions/{session_id}/export",
    dependencies=[Depends(require_auth)],
)
async def export_session(
    session_id: str,
    format: str = Query(default="md", pattern="^(md|json)$"),
    manager: RuntimeManager = Depends(get_manager),
) -> Response:
    """Download a session transcript without loading the agent runtime."""
    record = manager.store.get(session_id)
    if record is None:
        raise HTTPException(status_code=404, detail="session not found")
    frames = _read_frames(get_settings().sessions_dir / session_id / "events.jsonl")
    messages: list[dict[str, Any]] = []
    usage_by_turn: dict[str, dict[str, Any]] = {}
    for frame in frames:
        frame_type = frame.get("type")
        data = frame.get("data")
        if not isinstance(data, dict):
            continue
        if frame_type == "message":
            source = data.get("source")
            if source not in {"user", "agent"}:
                continue
            text = str(data.get("content") or "").strip()
            attachments = data.get("attachments") or []
            if not text and not attachments:
                continue
            messages.append(
                {
                    "role": "user" if source == "user" else "assistant",
                    "content": text,
                    "attachments": attachments,
                    "ts": frame.get("ts"),
                }
            )
        elif frame_type == "usage" and data.get("turn_id"):
            usage_by_turn[str(data["turn_id"])] = data
    usage = _sum_turn_usage(usage_by_turn.values())
    title = str(record.get("title") or "未命名会话")
    stamp = re.sub(r'[\\/:*?"<>|\x00-\x1f]', "_", title).strip()[:60] or "session"
    filename = f"{stamp}-{session_id[:8]}.{format}"
    fallback = f"star-bot-{session_id[:8]}.{format}"
    if format == "json":
        payload = {
            "session": {
                "id": record.get("id"),
                "title": title,
                "preset": record.get("preset"),
                "model": record.get("model"),
                "created_at": record.get("created_at"),
                "updated_at": record.get("updated_at"),
            },
            "messages": messages,
            "usage": usage,
        }
        content = json.dumps(payload, ensure_ascii=False, indent=2, default=str)
        media_type = "application/json; charset=utf-8"
    else:
        content = _session_markdown(record, messages, usage)
        media_type = "text/markdown; charset=utf-8"
    return Response(
        content,
        media_type=media_type,
        headers={
            "Content-Disposition": (
                f'attachment; filename="{fallback}"; '
                f"filename*=UTF-8''{quote(filename, safe='')}"
            )
        },
    )


def _read_frames(path) -> list[dict[str, Any]]:
    if not path.is_file():
        return []
    frames: list[dict[str, Any]] = []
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
                    frames.append(frame)
    except OSError:
        return []
    return frames


def _sum_turn_usage(turns) -> dict[str, Any] | None:
    totals = {
        "prompt_tokens": 0,
        "completion_tokens": 0,
        "cache_read_tokens": 0,
        "cache_write_tokens": 0,
        "reasoning_tokens": 0,
        "cost": 0.0,
    }
    currency = "CNY"
    counted = 0
    for data in turns:
        for key in totals:
            totals[key] += float(data.get(key) or 0)
        currency = str(data.get("currency") or currency)
        counted += 1
    if not counted:
        return None
    return {
        "currency": currency,
        "turns": counted,
        **{key: int(round(value)) for key, value in totals.items() if key != "cost"},
        "cost": round(totals["cost"], 6),
    }


def _session_markdown(
    record: dict[str, Any],
    messages: list[dict[str, Any]],
    usage: dict[str, Any] | None,
) -> str:
    lines = [
        f"# {record.get('title') or '未命名会话'}",
        "",
        f"- 会话 ID：{record.get('id')}",
        f"- 模型：{record.get('model')}",
        f"- 创建时间：{record.get('created_at')}",
        f"- 更新时间：{record.get('updated_at')}",
    ]
    if usage:
        lines.append(
            f"- 用量：{usage['prompt_tokens']} 输入 / {usage['completion_tokens']} 输出，"
            f"约 ¥{usage['cost']:.4f}"
        )
    lines.append("")
    if not messages:
        lines.append("_该会话还没有消息。_")
    for message in messages:
        lines.append("## 用户" if message["role"] == "user" else "## 助手")
        lines.append("")
        if message["content"]:
            lines.append(message["content"])
            lines.append("")
        for attachment in message["attachments"]:
            name = attachment.get("name") or "file"
            lines.append(f"> 附件：{name}")
        if message["attachments"]:
            lines.append("")
    return "\n".join(lines).rstrip() + "\n"


@router.get("/sessions/{session_id}/events", dependencies=[Depends(require_auth)])
async def stream_events(
    session_id: str,
    request: Request,
    after: int = Query(default=0, ge=0, description="Resume after this sequence number"),
    manager: RuntimeManager = Depends(get_manager),
) -> EventSourceResponse:
    runtime = await _runtime(manager, session_id)
    header_value = request.headers.get("last-event-id")
    if header_value:
        try:
            after = max(after, int(header_value))
        except ValueError:
            pass

    queue = runtime.subscribe_events()

    async def generator():
        last_sent = after
        try:
            # Page the persisted log so long sessions never hit the old 5000-frame ceiling.
            cursor = after
            while True:
                page = runtime.event_tail(cursor, limit=1000)
                if not page:
                    break
                for frame in page:
                    seq = frame.get("seq")
                    if seq is not None:
                        last_sent = max(last_sent, int(seq))
                    yield _sse_item(frame)
                cursor = int(page[-1].get("seq") or cursor)
                if len(page) < 1000:
                    break
            while True:
                try:
                    frame = await asyncio.wait_for(queue.get(), timeout=15)
                except asyncio.TimeoutError:
                    if await request.is_disconnected():
                        break
                    continue
                if await request.is_disconnected():
                    break
                seq = frame.get("seq")
                if seq is not None:
                    if int(seq) <= last_sent:
                        continue
                    last_sent = int(seq)
                yield _sse_item(frame)
                if frame.get("type") == "gap":
                    # The bus dropped this subscriber; closing the stream makes
                    # the client reconnect and replay the hole via Last-Event-ID.
                    break
        finally:
            runtime.unsubscribe_events(queue)

    return EventSourceResponse(generator(), ping=15)


def _sse_item(frame: dict[str, Any]) -> dict[str, Any]:
    item: dict[str, Any] = {
        "event": frame["type"],
        "data": json.dumps(frame, ensure_ascii=False, default=str),
    }
    if frame.get("seq") is not None:
        item["id"] = str(frame["seq"])
    return item


@router.get(
    "/sessions/{session_id}/raw-events",
    response_model=list[EventFrame],
    dependencies=[Depends(require_auth)],
)
async def raw_events(
    session_id: str,
    after: int = Query(default=0, ge=0),
    limit: int = Query(default=5000, ge=1, le=20000),
    manager: RuntimeManager = Depends(get_manager),
) -> list[EventFrame]:
    runtime = await _runtime(manager, session_id)
    return [EventFrame(**frame) for frame in runtime.event_tail(after, limit)]


__all__ = ["router", "require_auth"]
