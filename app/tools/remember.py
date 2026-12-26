from __future__ import annotations

from collections.abc import Sequence
from pathlib import Path
from typing import Any, Literal

from pydantic import Field

from openhands.sdk import Action, Observation, TextContent, ToolDefinition
from openhands.sdk.tool import ToolExecutor

from app.memory import append_note, read_notes


class RememberAction(Action):
    text: str = Field(
        description=(
            "A short, standalone sentence worth remembering across conversations, "
            "for example '用户偏好中文回答' or '项目后端使用 FastAPI + OpenHands SDK'. "
            "Write it in the user's language."
        )
    )
    category: Literal["preference", "fact", "project"] = Field(
        default="fact",
        description="preference = how the user likes things; fact = stable info about the user; project = ongoing project context.",
    )


class RememberObservation(Observation):
    saved: bool = False
    total: int = 0


class RememberExecutor(ToolExecutor[RememberAction, RememberObservation]):
    def __init__(self, target: Path, session_id: str) -> None:
        self._target = target
        self._session_id = session_id

    def __call__(
        self, action: RememberAction, conversation: Any = None  # noqa: ARG002
    ) -> RememberObservation:
        try:
            note = append_note(
                self._target,
                action.text,
                source="agent",
                session_id=self._session_id,
            )
        except ValueError as exc:
            return RememberObservation(
                content=[TextContent(text=f"没有记住：{exc}")],
                is_error=True,
            )
        total = len(read_notes(self._target))
        return RememberObservation(
            content=[TextContent(text=f"已记住：{note['text']}（当前共 {total} 条记忆）")],
            saved=True,
            total=total,
        )


class RememberTool(ToolDefinition[RememberAction, RememberObservation]):
    @classmethod
    def create(cls, conv_state: Any, **params: Any) -> Sequence[ToolDefinition]:  # noqa: ARG003
        try:
            workspace = Path(str(conv_state.workspace.working_dir))
            pointer = workspace / ".starbot-memory"
            if not pointer.exists():
                return []
            target = Path(pointer.read_text(encoding="utf-8").strip())
        except Exception:
            return []
        if not str(target):
            return []
        return [
            cls(
                name="remember",
                description=(
                    "Save a durable memory for this agent. Use it when the user states a "
                    "stable preference, personal fact, or long-running project context that "
                    "should still hold in future conversations. Do not store transient task "
                    "details, one-off numbers, secrets, tokens or passwords. Keep each memory "
                    "to one short sentence; prefer 1-3 memories per turn over many."
                ),
                action_type=RememberAction,
                observation_type=RememberObservation,
                executor=RememberExecutor(target, workspace.name),
            )
        ]


__all__ = [
    "RememberAction",
    "RememberObservation",
    "RememberTool",
]
