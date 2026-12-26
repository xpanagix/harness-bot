from __future__ import annotations

import ipaddress
import re
import socket
from collections.abc import Sequence
from typing import Any
from urllib.parse import urljoin, urlparse

import httpx
import trafilatura
from bs4 import BeautifulSoup
from pydantic import Field

from openhands.sdk import Action, Observation, TextContent, ToolDefinition
from openhands.sdk.tool import ToolExecutor

from app.config import get_settings
from app.tools.web_search import USER_AGENT


REDIRECT_CODES = {301, 302, 303, 307, 308}
ALLOWED_CONTENT_TYPES = (
    "text/html",
    "application/xhtml+xml",
    "text/plain",
    "text/markdown",
    "application/json",
    "application/xml",
    "text/xml",
    "application/rss+xml",
    "application/atom+xml",
)
MAX_REDIRECTS = 5


class FetchUrlAction(Action):
    url: str = Field(description="Public http(s) URL to read.")
    max_chars: int = Field(
        default=20000,
        ge=1000,
        le=100000,
        description="Maximum characters of extracted text to return.",
    )


class FetchUrlObservation(Observation):
    requested_url: str = ""
    final_url: str = ""
    status_code: int | None = None
    content_type: str | None = None
    title: str | None = None
    truncated: bool = False


class FetchUrlExecutor(ToolExecutor[FetchUrlAction, FetchUrlObservation]):
    def __init__(self) -> None:
        self._settings = get_settings()

    def __call__(
        self, action: FetchUrlAction, conversation: Any = None  # noqa: ARG002
    ) -> FetchUrlObservation:
        max_chars = min(action.max_chars, self._settings.harness_fetch_max_chars)
        try:
            status, final_url, content_type, body, truncated_bytes = self._download(
                action.url
            )
        except Exception as exc:  # noqa: BLE001 - reported back to the model
            return FetchUrlObservation(
                content=[
                    TextContent(
                        text=(
                            f"Failed to fetch {action.url}: {type(exc).__name__}: {exc}. "
                            "Check the URL, or try another source."
                        )
                    )
                ],
                is_error=True,
                requested_url=action.url,
            )

        if content_type and not any(
            content_type.lower().startswith(item) for item in ALLOWED_CONTENT_TYPES
        ):
            return FetchUrlObservation(
                content=[
                    TextContent(
                        text=(
                            f"Unsupported content type {content_type!r} at {final_url}. "
                            "Only HTML/text/JSON/XML pages can be extracted. "
                            "For PDFs or binaries, find an HTML version."
                        )
                    )
                ],
                is_error=True,
                requested_url=action.url,
                final_url=final_url,
                status_code=status,
                content_type=content_type,
            )

        charset = self._charset(content_type)
        raw_text = body.decode(charset, errors="replace")
        title, text = self._extract(raw_text, final_url, content_type)
        text = text.strip()
        if not text:
            text = "(The page returned no extractable text.)"
        truncated = truncated_bytes or len(text) > max_chars
        if len(text) > max_chars:
            text = text[:max_chars].rstrip() + "\n\n[... truncated ...]"

        header = f"Fetched {final_url}"
        if title:
            header += f"\nTitle: {title}"
        if truncated_bytes:
            header += "\nNote: download was capped at the byte limit."
        body_text = f"{header}\n\n{text}"

        return FetchUrlObservation(
            content=[TextContent(text=body_text)],
            requested_url=action.url,
            final_url=final_url,
            status_code=status,
            content_type=content_type,
            title=title,
            truncated=truncated,
        )

    def _download(self, url: str) -> tuple[int, str, str | None, bytes, bool]:
        max_bytes = self._settings.harness_fetch_max_bytes
        headers = {
            "User-Agent": USER_AGENT,
            "Accept": "text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.5",
            "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
        }
        with httpx.Client(
            headers=headers,
            timeout=httpx.Timeout(30.0, connect=10.0),
            follow_redirects=False,
            trust_env=True,
        ) as client:
            current = url
            for _ in range(MAX_REDIRECTS + 1):
                self._validate_public_url(current)
                with client.stream("GET", current) as response:
                    if response.status_code in REDIRECT_CODES:
                        location = response.headers.get("location")
                        if not location:
                            raise RuntimeError(
                                f"HTTP {response.status_code} without Location header"
                            )
                        current = urljoin(str(response.url), location)
                        continue

                    body = bytearray()
                    truncated = False
                    for chunk in response.iter_bytes():
                        body.extend(chunk)
                        if len(body) >= max_bytes:
                            truncated = True
                            break
                    return (
                        response.status_code,
                        str(response.url),
                        response.headers.get("content-type"),
                        bytes(body),
                        truncated,
                    )
            raise RuntimeError("Too many redirects")

    @staticmethod
    def _validate_public_url(url: str) -> None:
        parsed = urlparse(url)
        if parsed.scheme not in ("http", "https"):
            raise ValueError("Only http and https URLs are allowed")
        if not parsed.hostname:
            raise ValueError("URL has no hostname")
        if parsed.username or parsed.password:
            raise ValueError("URLs with embedded credentials are not allowed")

        host = parsed.hostname.rstrip(".").lower()
        if host == "localhost" or host.endswith(".local"):
            raise ValueError("Local addresses are not allowed")

        port = parsed.port or (443 if parsed.scheme == "https" else 80)
        try:
            infos = socket.getaddrinfo(host, port, proto=socket.IPPROTO_TCP)
        except socket.gaierror as exc:
            raise ValueError(f"Cannot resolve hostname {host!r}") from exc

        for info in infos:
            address = ipaddress.ip_address(info[4][0])
            if (
                address.is_private
                or address.is_loopback
                or address.is_link_local
                or address.is_reserved
                or address.is_multicast
                or address.is_unspecified
            ):
                raise ValueError("URL resolves to a non-public address")

    @staticmethod
    def _charset(content_type: str | None) -> str:
        if not content_type:
            return "utf-8"
        match = re.search(r"charset=([\w\-]+)", content_type, re.I)
        if match:
            try:
                return match.group(1)
            except LookupError:
                pass
        return "utf-8"

    @staticmethod
    def _extract(html_text: str, url: str, content_type: str | None) -> tuple[str | None, str]:
        ctype = (content_type or "").lower()
        if ctype.startswith(("application/json", "text/plain", "application/xml", "text/xml")):
            title = url
            return title, html_text

        title: str | None = None
        soup = BeautifulSoup(html_text, "html.parser")
        if soup.title and soup.title.string:
            title = soup.title.string.strip()

        extracted: str | None = None
        try:
            extracted = trafilatura.extract(
                html_text,
                url=url,
                output_format="markdown",
                include_links=True,
                include_tables=True,
                include_comments=False,
                favor_precision=True,
            )
        except Exception:
            extracted = None

        if not extracted:
            for tag in soup(["script", "style", "noscript", "svg"]):
                tag.decompose()
            extracted = soup.get_text("\n", strip=True)
        return title, extracted


class FetchUrlTool(ToolDefinition[FetchUrlAction, FetchUrlObservation]):
    @classmethod
    def create(cls, conv_state: Any = None, **params: Any) -> Sequence[ToolDefinition]:  # noqa: ARG003
        return [
            cls(
                description=(
                    "Fetch a public web page and return its readable text as markdown. "
                    "Use it to read primary sources before citing them. Private and "
                    "local network addresses are blocked. PDFs and binaries are not "
                    "supported."
                ),
                action_type=FetchUrlAction,
                observation_type=FetchUrlObservation,
                executor=FetchUrlExecutor(),
            )
        ]


__all__ = ["FetchUrlAction", "FetchUrlObservation", "FetchUrlTool"]
