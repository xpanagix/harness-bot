from __future__ import annotations

import re
from collections.abc import Sequence
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath
from typing import Any

from pydantic import BaseModel, Field

from openhands.sdk import Action, Observation, TextContent, ToolDefinition
from openhands.sdk.tool import ToolExecutor


class ReportSource(BaseModel):
    title: str = ""
    url: str
    note: str = ""


class WriteReportAction(Action):
    title: str = Field(description="Report title.")
    filename: str = Field(
        description="File name under reports/, e.g. 'ai-agent-market-2026.md'. "
        "A .md suffix is added when missing."
    )
    content: str = Field(
        description="Full report body in Markdown. Do not include a sources "
        "section; pass sources separately."
    )
    sources: list[ReportSource] = Field(
        default_factory=list,
        description="Sources cited in the report. Each source needs a URL.",
    )


class WriteReportObservation(Observation):
    path: str = ""
    bytes_written: int = 0
    sources_count: int = 0


class WriteReportExecutor(ToolExecutor[WriteReportAction, WriteReportObservation]):
    def __init__(self, working_dir: str) -> None:
        self._workspace = Path(working_dir).resolve()

    def __call__(
        self, action: WriteReportAction, conversation: Any = None  # noqa: ARG002
    ) -> WriteReportObservation:
        try:
            relative = self._normalize_filename(action.filename)
        except ValueError as exc:
            return WriteReportObservation(
                content=[TextContent(text=f"Invalid filename: {exc}")],
                is_error=True,
            )

        target = (self._workspace / "reports" / relative).resolve()
        reports_root = (self._workspace / "reports").resolve()
        if not target.is_relative_to(reports_root):
            return WriteReportObservation(
                content=[TextContent(text="Refusing to write outside reports/.")],
                is_error=True,
            )

        body = self._render(action)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(body, encoding="utf-8")
        relative_path = target.relative_to(self._workspace).as_posix()
        return WriteReportObservation(
            content=[
                TextContent(
                    text=(
                        f"Report written to {relative_path} "
                        f"({len(body.encode('utf-8'))} bytes, "
                        f"{len(action.sources)} sources)."
                    )
                )
            ],
            path=relative_path,
            bytes_written=len(body.encode("utf-8")),
            sources_count=len(action.sources),
        )

    @staticmethod
    def _normalize_filename(filename: str) -> str:
        raw = filename.strip().replace("\\", "/")
        if not raw:
            raise ValueError("filename is empty")
        if raw.startswith("reports/"):
            raw = raw[len("reports/") :]
        path = PurePosixPath(raw)
        if path.is_absolute() or any(part in ("", ".", "..") for part in path.parts):
            raise ValueError("filename must be a simple relative path")
        if not path.suffix:
            path = path.with_suffix(".md")
        if path.suffix.lower() not in (".md", ".markdown"):
            raise ValueError("only .md report files are allowed")
        safe_parts = [
            re.sub(r'[<>:"|?*]', "_", part).strip() or "report"
            for part in path.parts
        ]
        return str(PurePosixPath(*safe_parts))

    @staticmethod
    def _render(action: WriteReportAction) -> str:
        generated = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
        parts = [f"# {action.title.strip() or 'Report'}", "", f"> 生成时间：{generated}", ""]
        parts.append(action.content.strip())
        if action.sources:
            parts.extend(["", "## 参考来源", ""])
            for index, source in enumerate(action.sources, start=1):
                label = source.title.strip() or source.url
                line = f"{index}. [{label}]({source.url})"
                if source.note.strip():
                    line += f" — {source.note.strip()}"
                parts.append(line)
        parts.append("")
        return "\n".join(parts)


class WriteReportTool(ToolDefinition[WriteReportAction, WriteReportObservation]):
    @classmethod
    def create(cls, conv_state: Any, **params: Any) -> Sequence[ToolDefinition]:  # noqa: ARG003
        working_dir = str(conv_state.workspace.working_dir)
        return [
            cls(
                description=(
                    "Write a finished Markdown report into the session workspace "
                    "under reports/. Provide the full body and a structured source "
                    "list; the tool appends a formatted reference section. Use this "
                    "for the final deliverable instead of pasting long reports into chat."
                ),
                action_type=WriteReportAction,
                observation_type=WriteReportObservation,
                executor=WriteReportExecutor(working_dir),
            )
        ]


__all__ = [
    "ReportSource",
    "WriteReportAction",
    "WriteReportObservation",
    "WriteReportTool",
]
