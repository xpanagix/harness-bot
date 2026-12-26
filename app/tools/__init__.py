from __future__ import annotations

from openhands.sdk.tool import register_tool

from app.tools.fetch_url import FetchUrlTool
from app.tools.remember import RememberTool
from app.tools.report import WriteReportTool
from app.tools.web_search import WebSearchTool


_REGISTERED = False


def register_builtin_tools() -> None:
    global _REGISTERED
    if _REGISTERED:
        return
    register_tool(WebSearchTool.name, WebSearchTool)
    register_tool(FetchUrlTool.name, FetchUrlTool)
    register_tool(WriteReportTool.name, WriteReportTool)
    register_tool(RememberTool.name, RememberTool)
    _REGISTERED = True


__all__ = [
    "FetchUrlTool",
    "RememberTool",
    "WebSearchTool",
    "WriteReportTool",
    "register_builtin_tools",
]
