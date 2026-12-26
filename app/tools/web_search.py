from __future__ import annotations

import html
import xml.etree.ElementTree as ET
from collections.abc import Sequence
from typing import Any
from urllib.parse import parse_qs, quote_plus, urlparse

import httpx
from bs4 import BeautifulSoup
from pydantic import BaseModel, Field

from openhands.sdk import Action, Observation, TextContent, ToolDefinition
from openhands.sdk.tool import ToolExecutor

from app.config import get_settings


USER_AGENT = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)


class SearchHit(BaseModel):
    title: str
    url: str
    snippet: str = ""


class WebSearchAction(Action):
    query: str = Field(description="Search query. Use specific keywords, not a full sentence.")
    num_results: int = Field(
        default=8,
        ge=1,
        le=20,
        description="How many results to return (1-20).",
    )
    recency: str | None = Field(
        default=None,
        description="Optional recency hint: day, week, month or year.",
    )


class WebSearchObservation(Observation):
    query: str = ""
    provider: str = ""
    results: list[SearchHit] = Field(default_factory=list)


class WebSearchExecutor(ToolExecutor[WebSearchAction, WebSearchObservation]):
    def __init__(self) -> None:
        self._settings = get_settings()

    def __call__(
        self, action: WebSearchAction, conversation: Any = None  # noqa: ARG002
    ) -> WebSearchObservation:
        attempts: list[str] = []
        for provider, search in self._provider_chain():
            try:
                hits = search(action.query, action.num_results, action.recency)
            except Exception as exc:  # noqa: BLE001 - aggregated for the model
                attempts.append(f"{provider}: {type(exc).__name__}: {exc}")
                continue
            if hits:
                text = self._format(action.query, provider, hits)
                return WebSearchObservation(
                    content=[TextContent(text=text)],
                    query=action.query,
                    provider=provider,
                    results=hits,
                )
            attempts.append(f"{provider}: no results")

        detail = "; ".join(attempts) or "no provider configured"
        return WebSearchObservation(
            content=[
                TextContent(
                    text=(
                        f"Web search failed for {action.query!r}. Attempts: {detail}. "
                        "Try a different query, or use fetch_url on a known URL."
                    )
                )
            ],
            is_error=True,
            query=action.query,
            results=[],
        )

    def _provider_chain(self) -> list[tuple[str, Any]]:
        configured = self._settings.harness_search_provider.strip().lower()
        chain: list[tuple[str, Any]] = []
        if configured in ("auto", "tavily") and self._settings.tavily_api_key.get_secret_value():
            chain.append(("tavily", self._search_tavily))
        if configured in ("auto", "bocha") and self._settings.bocha_api_key.get_secret_value():
            chain.append(("bocha", self._search_bocha))
        if configured in ("auto", "bing"):
            chain.append(("bing", self._search_bing))
        if configured in ("auto", "duckduckgo", "ddg"):
            chain.append(("duckduckgo", self._search_duckduckgo))
        if configured not in ("auto", "tavily", "bocha", "bing", "duckduckgo", "ddg"):
            chain.extend(
                [
                    ("bing", self._search_bing),
                    ("duckduckgo", self._search_duckduckgo),
                ]
            )
        return chain

    @staticmethod
    def _format(query: str, provider: str, hits: list[SearchHit]) -> str:
        lines = [f"Search results for {query!r} via {provider}:"]
        for index, hit in enumerate(hits, start=1):
            lines.append(f"\n{index}. {hit.title}\n   URL: {hit.url}")
            if hit.snippet:
                lines.append(f"   {hit.snippet}")
        lines.append(
            "\nUse fetch_url on the most authoritative URLs before citing them."
        )
        return "\n".join(lines)

    def _client(self, **kwargs: Any) -> httpx.Client:
        return httpx.Client(
            headers={"User-Agent": USER_AGENT},
            timeout=httpx.Timeout(25.0, connect=10.0),
            follow_redirects=True,
            **kwargs,
        )

    def _search_tavily(
        self, query: str, limit: int, recency: str | None
    ) -> list[SearchHit]:
        payload: dict[str, Any] = {
            "api_key": self._settings.tavily_api_key.get_secret_value(),
            "query": query,
            "max_results": limit,
            "search_depth": "advanced",
            "include_answer": False,
        }
        if recency:
            payload["time_range"] = recency
        with self._client() as client:
            response = client.post("https://api.tavily.com/search", json=payload)
            response.raise_for_status()
            data = response.json()
        return [
            SearchHit(
                title=item.get("title") or item.get("url", ""),
                url=item.get("url", ""),
                snippet=item.get("content", ""),
            )
            for item in data.get("results", [])[:limit]
            if item.get("url")
        ]

    def _search_bocha(
        self, query: str, limit: int, recency: str | None  # noqa: ARG002
    ) -> list[SearchHit]:
        headers = {
            "Authorization": f"Bearer {self._settings.bocha_api_key.get_secret_value()}"
        }
        payload = {"query": query, "count": limit, "summary": True}
        with self._client(headers=headers) as client:
            response = client.post(
                "https://api.bochaai.com/v1/web-search", json=payload
            )
            response.raise_for_status()
            data = response.json()
        pages = ((data.get("data") or {}).get("webPages") or {}).get("value") or []
        return [
            SearchHit(
                title=page.get("name", ""),
                url=page.get("url", ""),
                snippet=page.get("summary") or page.get("snippet") or "",
            )
            for page in pages[:limit]
            if page.get("url")
        ]

    def _search_bing(
        self, query: str, limit: int, recency: str | None  # noqa: ARG002
    ) -> list[SearchHit]:
        url = (
            "https://www.bing.com/search?q="
            f"{quote_plus(query)}&format=rss&count={limit}"
        )
        with self._client() as client:
            response = client.get(url)
            response.raise_for_status()
        root = ET.fromstring(response.content)
        hits: list[SearchHit] = []
        for item in root.iter("item"):
            link = (item.findtext("link") or "").strip()
            if not link:
                continue
            hits.append(
                SearchHit(
                    title=html.unescape((item.findtext("title") or link).strip()),
                    url=link,
                    snippet=html.unescape(
                        BeautifulSoup(
                            item.findtext("description") or "", "html.parser"
                        ).get_text(" ", strip=True)
                    ),
                )
            )
            if len(hits) >= limit:
                break
        return hits

    def _search_duckduckgo(
        self, query: str, limit: int, recency: str | None  # noqa: ARG002
    ) -> list[SearchHit]:
        with self._client() as client:
            response = client.post(
                "https://html.duckduckgo.com/html/", data={"q": query}
            )
            response.raise_for_status()
        soup = BeautifulSoup(response.text, "html.parser")
        hits: list[SearchHit] = []
        for block in soup.select("div.result"):
            anchor = block.select_one("a.result__a")
            if anchor is None:
                continue
            href = self._clean_ddg_url(anchor.get("href", ""))
            if not href:
                continue
            snippet_node = block.select_one(".result__snippet")
            hits.append(
                SearchHit(
                    title=anchor.get_text(" ", strip=True),
                    url=href,
                    snippet=(
                        snippet_node.get_text(" ", strip=True)
                        if snippet_node is not None
                        else ""
                    ),
                )
            )
            if len(hits) >= limit:
                break
        return hits

    @staticmethod
    def _clean_ddg_url(href: str) -> str:
        if not href:
            return ""
        if href.startswith("//"):
            href = "https:" + href
        parsed = urlparse(href)
        if "duckduckgo.com" in parsed.netloc and parsed.path.startswith("/l/"):
            target = parse_qs(parsed.query).get("uddg", [])
            if target:
                return target[0]
        return href


class WebSearchTool(ToolDefinition[WebSearchAction, WebSearchObservation]):
    @classmethod
    def create(cls, conv_state: Any = None, **params: Any) -> Sequence[ToolDefinition]:  # noqa: ARG003
        return [
            cls(
                description=(
                    "Search the public web. Returns titles, URLs and snippets. "
                    "Use several focused queries from different angles, then fetch "
                    "the primary sources before citing them. Never invent URLs."
                ),
                action_type=WebSearchAction,
                observation_type=WebSearchObservation,
                executor=WebSearchExecutor(),
            )
        ]


__all__ = ["WebSearchAction", "WebSearchObservation", "WebSearchTool", "SearchHit"]
