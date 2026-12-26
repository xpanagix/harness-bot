from __future__ import annotations

from typing import Any, Literal

from pydantic import BaseModel, Field


PresetName = Literal["auto", "research", "research_team", "general"]
ConfirmationMode = Literal["risky", "always", "never"]
SessionStatus = Literal["idle", "running", "waiting_confirmation", "paused", "error"]
ScheduleKind = Literal["daily", "weekly", "interval"]


class SessionCreate(BaseModel):
    title: str | None = Field(default=None, max_length=200)
    preset: PresetName = "auto"
    model: str | None = Field(
        default=None,
        description="Model tier (default/strong/fast) or a raw Qwen model id.",
        max_length=100,
    )
    confirmation: ConfirmationMode = "risky"
    metadata: dict[str, Any] | None = None
    bot_id: str | None = Field(
        default=None,
        description="Agent (bot) that owns this conversation; preset/model/persona come from it.",
        max_length=64,
    )


class BotCreate(BaseModel):
    name: str = Field(min_length=1, max_length=40)
    emoji: str = Field(default="🤖", max_length=8)
    avatar: str = Field(default="avatar-user", max_length=40)
    role: str = Field(default="", max_length=2000)
    preset: PresetName = "auto"
    model: str = Field(default="default", max_length=100)
    pinned: bool = False


class BotUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=40)
    emoji: str | None = Field(default=None, max_length=8)
    avatar: str | None = Field(default=None, max_length=40)
    role: str | None = Field(default=None, max_length=2000)
    preset: PresetName | None = None
    model: str | None = Field(default=None, max_length=100)
    pinned: bool | None = None


class MemoryNoteCreate(BaseModel):
    text: str = Field(min_length=1, max_length=500)


RoomMode = Literal["single", "roundtable"]


class RoomCreate(BaseModel):
    name: str = Field(min_length=1, max_length=40)
    emoji: str = Field(default="👥", max_length=8)
    member_ids: list[str] = Field(min_length=1)
    mode: RoomMode = "single"


class RoomUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=40)
    emoji: str | None = Field(default=None, max_length=8)
    member_ids: list[str] | None = None
    mode: RoomMode | None = None


class RoomMessageCreate(BaseModel):
    content: str = Field(min_length=1, max_length=4000)


class AutomationCreate(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    bot_id: str = Field(min_length=1, max_length=64)
    prompt: str = Field(min_length=1, max_length=4000)
    schedule_kind: ScheduleKind = "daily"
    time_of_day: str = Field(default="09:00", max_length=5)
    weekdays: list[str] = Field(default_factory=list)
    interval_minutes: int = Field(default=60, ge=5, le=10080)
    enabled: bool = True


class AutomationUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    bot_id: str | None = Field(default=None, min_length=1, max_length=64)
    prompt: str | None = Field(default=None, min_length=1, max_length=4000)
    schedule_kind: ScheduleKind | None = None
    time_of_day: str | None = Field(default=None, max_length=5)
    weekdays: list[str] | None = None
    interval_minutes: int | None = Field(default=None, ge=5, le=10080)
    enabled: bool | None = None


class AutomationInfo(BaseModel):
    id: str
    name: str
    bot_id: str
    bot_name: str = ""
    bot_emoji: str = "🤖"
    bot_avatar: str = "avatar-user"
    prompt: str
    schedule_kind: ScheduleKind
    schedule_text: str = ""
    time_of_day: str
    weekdays: list[str] = Field(default_factory=list)
    interval_minutes: int
    enabled: bool
    next_run_ts: int | None = None
    last_run_ts: int | None = None
    last_status: str | None = None
    last_error: str | None = None
    last_session_id: str | None = None
    created_at: str
    updated_at: str


class BotInfo(BaseModel):
    id: str
    name: str
    emoji: str
    avatar: str = "avatar-user"
    role: str
    preset: PresetName
    model: str
    model_id: str
    pinned: bool
    created_at: str
    updated_at: str
    last_session: dict[str, Any] | None = None


class SessionInfo(BaseModel):
    id: str
    title: str
    preset: PresetName
    model: str
    status: SessionStatus
    confirmation: ConfirmationMode
    created_at: str
    updated_at: str
    last_seq: int
    pending_count: int = 0
    pinned: bool = False
    bot_id: str | None = None
    error: str | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)


class SessionUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=200)
    pinned: bool | None = None
    model: str | None = Field(
        default=None,
        description="Model tier (default/strong/fast) or a raw Qwen model id.",
        max_length=100,
    )


class MessageCreate(BaseModel):
    content: str = Field(default="", max_length=200_000)
    attachment_ids: list[str] = Field(default_factory=list, max_length=6)
    reference_session_ids: list[str] = Field(default_factory=list, max_length=3)


class UploadInfo(BaseModel):
    id: str
    name: str
    size: int
    mime: str = "application/octet-stream"
    kind: str = "other"
    path: str
    extracted_chars: int = 0
    pages: int | None = None
    width: int | None = None
    height: int | None = None
    error: str | None = None
    created_at: str | None = None


class ApprovalRequest(BaseModel):
    decision: Literal["approve", "reject"]
    reason: str | None = Field(default=None, max_length=2000)


class PendingAction(BaseModel):
    id: str
    tool_name: str
    tool_call_id: str
    summary: str
    security_risk: str
    action: dict[str, Any] | None = None
    thought: str | None = None


class EventFrame(BaseModel):
    seq: int | None
    type: str
    ts: str
    data: dict[str, Any]


class ArtifactInfo(BaseModel):
    path: str
    size: int
    modified_at: str


class ModelPriceInfo(BaseModel):
    input: float
    output: float
    cache_read: float
    cache_write: float
    source: str
    currency: str = "CNY"


class ModelInfo(BaseModel):
    tier: str
    model: str
    pricing: ModelPriceInfo | None = None


class PresetInfo(BaseModel):
    name: PresetName
    description: str
    tools: list[str]


class HealthResponse(BaseModel):
    status: str
    version: str
    model: str
    presets: list[str]
    features: list[str] = Field(default_factory=list)


class TtsRequest(BaseModel):
    text: str = Field(min_length=1, max_length=6000)
    rate: float = Field(default=0.5, ge=0.2, le=1.0)
    voice: str | None = Field(default=None, max_length=80)
