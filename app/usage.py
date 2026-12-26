"""Per-usage-id accounting for the ``usage`` table.

The SDK tracks metrics per ``usage_id`` (``session:<id>``, ``condenser:<id>``,
``task:<child-id>`` for subagents, ...). Accounting each id separately is what
makes subagent spend visible in ``/v1/usage``.
"""

from __future__ import annotations

from typing import Any


USAGE_FIELDS: tuple[str, ...] = (
    "prompt_tokens",
    "completion_tokens",
    "cache_read_tokens",
    "cache_write_tokens",
    "reasoning_tokens",
    "cost",
)

_PLACEHOLDER_MODELS = {"", "default", "unknown"}
_PROVIDER_PREFIXES = (
    "litellm_proxy/",
    "openai/",
    "dashscope/",
    "aihubmix/",
    "qwencloud/",
)


def _strip_provider(name: str | None) -> str:
    value = (name or "").strip()
    changed = True
    while changed:
        changed = False
        for prefix in _PROVIDER_PREFIXES:
            if value.lower().startswith(prefix):
                value = value[len(prefix) :]
                changed = True
                break
    return value


def _number(value: Any) -> float:
    try:
        return float(value or 0)
    except (TypeError, ValueError):
        return 0.0


def metrics_snapshot(metrics: Any) -> dict[str, float] | None:
    """Flatten an SDK ``Metrics`` object into the accounting fields.

    A bucket with neither cost nor tokens carries no spend (e.g. an LLM that
    was constructed but never called), so it returns None instead of a row of
    zeros.
    """
    usage = getattr(metrics, "accumulated_token_usage", None)
    if usage is None:
        return None
    snapshot = {
        "prompt_tokens": _number(getattr(usage, "prompt_tokens", 0)),
        "completion_tokens": _number(getattr(usage, "completion_tokens", 0)),
        "cache_read_tokens": _number(getattr(usage, "cache_read_tokens", 0)),
        "cache_write_tokens": _number(getattr(usage, "cache_write_tokens", 0)),
        "reasoning_tokens": _number(getattr(usage, "reasoning_tokens", 0)),
        "cost": _number(getattr(metrics, "accumulated_cost", 0)),
    }
    if not any(value > 0 for value in snapshot.values()):
        return None
    return snapshot


def usage_delta(
    current: dict[str, float], baseline: dict[str, float] | None
) -> dict[str, float]:
    """Current minus baseline; falls back to current if any field went backwards."""
    if not baseline:
        return {key: float(current.get(key, 0)) for key in USAGE_FIELDS}
    delta = {
        key: float(current.get(key, 0)) - float(baseline.get(key, 0) or 0)
        for key in USAGE_FIELDS
    }
    if any(value < -1e-6 for value in delta.values()):
        return {key: float(current.get(key, 0)) for key in USAGE_FIELDS}
    return delta


def model_label(usage_id: str, metrics: Any, fallback: str) -> str:
    """Best model name for a metrics bucket.

    ``get_combined_metrics()`` (used for subagents) sets ``model_name`` to
    ``default``; the last per-call ``token_usages`` entry carries the real id.
    """
    name = _strip_provider(getattr(metrics, "model_name", ""))
    if name.lower() not in _PLACEHOLDER_MODELS:
        return name
    for attribute in ("token_usages", "costs"):
        items = getattr(metrics, attribute, None) or []
        if items:
            candidate = _strip_provider(getattr(items[-1], "model", ""))
            if candidate.lower() not in _PLACEHOLDER_MODELS:
                return candidate
    return fallback


def metrics_signature(metrics: Any) -> str:
    """Identity of the conversation that produced a metrics bucket.

    The task tool names children ``task_00000001`` again whenever the parent
    reloads, so the same bucket key can hold a different child later. The child
    conversation id (or its last response id) tells them apart.
    """
    for attribute in ("conversation_id", "id"):
        value = getattr(metrics, attribute, None)
        if value is None:
            continue
        text = getattr(value, "value", value)
        if text:
            return str(text)
    for usage in reversed(getattr(metrics, "token_usages", None) or []):
        response_id = getattr(usage, "response_id", "")
        if response_id:
            return str(response_id)
    return ""


def build_usage_rows(
    metrics_by_usage: dict[str, Any],
    baseline: dict[str, dict[str, float]],
    fallback_model: str,
    signatures: dict[str, str] | None = None,
) -> list[dict[str, Any]]:
    """Rows to append to the ``usage`` table for this tick.

    Only buckets with a positive token or cost delta produce a row, so
    repeated calls without new spend are no-ops. When ``signatures`` shows a
    bucket now belongs to a different child conversation, the replacement is
    booked in full under ``<usage_id>#<signature>`` so old spend stays intact.
    """
    known = signatures or {}
    rows: list[dict[str, Any]] = []
    for usage_id, metrics in metrics_by_usage.items():
        current = metrics_snapshot(metrics)
        if current is None:
            continue
        signature = metrics_signature(metrics)
        previous = known.get(usage_id) or known.get(usage_id.replace(":", "_", 1))
        replaced = bool(
            usage_id.startswith("task:") and previous and signature and previous != signature
        )
        row_id = f"{usage_id}#{signature}" if replaced else usage_id
        base = {} if replaced else baseline.get(usage_id)
        delta = usage_delta(current, base)
        if not any(value > 0 for value in delta.values()):
            continue
        rows.append(
            {
                "usage_id": row_id,
                "model": model_label(usage_id, metrics, fallback_model),
                **{key: max(0.0, delta[key]) for key in USAGE_FIELDS},
            }
        )
    return rows


__all__ = [
    "USAGE_FIELDS",
    "build_usage_rows",
    "metrics_signature",
    "metrics_snapshot",
    "model_label",
    "usage_delta",
]
