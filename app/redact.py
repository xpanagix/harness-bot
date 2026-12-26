"""Remove credentials from text that leaves the process.

Errors and tool output are persisted to ``events.jsonl`` and pushed to
clients, so a leaked key would outlive the request that produced it.
"""

from __future__ import annotations

import re


_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"sk-[A-Za-z0-9_-]{8,}"), "sk-***"),
    (re.compile(r"(?i)(bearer\s+)[A-Za-z0-9._~+/=-]{8,}"), r"\1***"),
    (
        re.compile(
            r"(?i)((?:^|[?&\s])(?:api[_-]?key|access[_-]?token|auth[_-]?token|token|secret)=)"
            r"[^&\s\"']+"
        ),
        r"\1***",
    ),
)


def redact_secrets(text: str | None) -> str | None:
    if text is None:
        return None
    for pattern, replacement in _PATTERNS:
        text = pattern.sub(replacement, text)
    return text


__all__ = ["redact_secrets"]
