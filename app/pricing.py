"""Single source of truth for model pricing.

Priority: local overrides (``data/pricing.json``) -> built-in CNY table ->
LiteLLM catalog (USD converted to CNY) -> no price.

All prices in this module are CNY per 1,000,000 tokens.
"""

from __future__ import annotations

import json
import logging
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import litellm


logger = logging.getLogger("starbot.pricing")

USD_TO_CNY = 7.1

_PRICE_FIELDS = ("input", "output", "cache_read", "cache_write")
_LITELLM_PREFIXES = ("dashscope/", "openai/", "")
_PROVIDER_PREFIXES = (
    "litellm_proxy/",
    "openai/",
    "dashscope/",
    "aihubmix/",
    "qwencloud/",
)


@dataclass(frozen=True)
class ModelPrice:
    input: float
    output: float
    cache_read: float
    cache_write: float
    source: str


# Aliyun Bailian (Beijing) list prices, standard window, CNY per 1M tokens.
# Cache write defaults to 1.25x input when the console does not publish it.
DEFAULT_PRICES_CNY: dict[str, dict[str, float]] = {
    "qwen3.8-27b": {"input": 3.0, "output": 12.0, "cache_read": 0.6, "cache_write": 3.75},
    "qwen3.8-flash": {"input": 0.8, "output": 2.7, "cache_read": 0.1, "cache_write": 1.25},
    "qwen3.8-max": {"input": 12.0, "output": 36.0, "cache_read": 1.2, "cache_write": 15.0},
    "qwen3.8-max-prime": {"input": 24.0, "output": 72.0, "cache_read": 2.4, "cache_write": 30.0},
    "deepseek-v4.1-flash": {"input": 2.0, "output": 8.0, "cache_read": 0.2, "cache_write": 2.0},
    "deepseek-v4-pro": {"input": 12.0, "output": 24.0, "cache_read": 2.4, "cache_write": 15.0},
    "deepseek-v4-pro-0813": {"input": 9.0, "output": 27.0, "cache_read": 0.9, "cache_write": 11.25},
    "qwen3.8-2.4t-a95b": {"input": 12.0, "output": 36.0, "cache_read": 1.2, "cache_write": 15.0},
    "kimi-k3": {"input": 20.0, "output": 100.0, "cache_read": 2.0, "cache_write": 20.0},
}

_SORTED_KEYS = sorted(DEFAULT_PRICES_CNY, key=len, reverse=True)
_REGISTERED: set[str] = set()
# Aliases this project wrote into litellm.model_cost. They hold CNY already, so
# the USD fallback must never read them back (that would convert 7.1x twice).
_CNY_ALIASES: dict[str, float] = {}
# USD catalog entry that a fallback price came from, preserved because
# register_price overwrites ``source_key`` with the CNY alias.
_FALLBACK_SOURCES: dict[str, tuple[str, dict[str, Any]]] = {}


def normalize_model_id(model_id: str) -> str:
    """Strip provider prefixes and lowercase the id."""
    bare = (model_id or "").strip()
    changed = True
    while changed:
        changed = False
        for prefix in _PROVIDER_PREFIXES:
            if bare.lower().startswith(prefix):
                bare = bare[len(prefix) :]
                changed = True
                break
    return bare.lower()


def _coerce_price(raw: Any, source: str) -> ModelPrice | None:
    """Build a price from a table/override entry.

    ``input`` and ``output`` are required. Cache fields fall back to
    ``cache_read = 0.1 * input`` and ``cache_write = 1.25 * input`` (the
    Bailian ratio) when omitted.
    """
    if not isinstance(raw, dict):
        return None
    values: dict[str, float] = {}
    for field in ("input", "output"):
        value = raw.get(field)
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            return None
        if value < 0:
            return None
        values[field] = float(value)
    for field, default in (
        ("cache_read", round(values["input"] * 0.1, 6)),
        ("cache_write", round(values["input"] * 1.25, 6)),
    ):
        raw_value = raw.get(field, default)
        if isinstance(raw_value, bool) or not isinstance(raw_value, (int, float)):
            return None
        if raw_value < 0:
            return None
        values[field] = float(raw_value)
    return ModelPrice(source=source, **values)


def load_price_overrides(path: Path | None) -> dict[str, dict[str, float]]:
    """Read local overrides from ``path``; invalid entries are skipped."""
    if path is None:
        return {}
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}
    except (OSError, json.JSONDecodeError) as exc:
        logger.warning("pricing overrides unreadable at %s: %s", path, exc)
        return {}
    if not isinstance(data, dict):
        logger.warning("pricing overrides at %s must be a JSON object", path)
        return {}
    result: dict[str, dict[str, float]] = {}
    for key, raw in data.items():
        price = _coerce_price(raw, "override")
        if price is None:
            logger.warning("ignoring invalid pricing override for %r", key)
            continue
        result[normalize_model_id(str(key))] = {
            "input": price.input,
            "output": price.output,
            "cache_read": price.cache_read,
            "cache_write": price.cache_write,
        }
    return result


def _table_price(bare: str) -> ModelPrice | None:
    for name in _SORTED_KEYS:
        if bare == name or bare.startswith(f"{name}-"):
            return _coerce_price(DEFAULT_PRICES_CNY[name], "table")
    return None




def _litellm_entry(bare: str) -> dict[str, Any] | None:
    candidates = [f"{prefix}{bare}" for prefix in _LITELLM_PREFIXES]
    stem = bare.rsplit("-", 1)[0]
    if stem and stem != bare and stem.rsplit("-", 1)[-1].isdigit():
        candidates.extend(f"{prefix}{stem}" for prefix in _LITELLM_PREFIXES)
    for key in candidates:
        if key in _CNY_ALIASES or key in _REGISTERED:
            continue
        entry = litellm.model_cost.get(key)
        if isinstance(entry, dict):
            return entry
    preserved = _FALLBACK_SOURCES.get(bare)
    if preserved is not None:
        return preserved[1]
    for key, entry in litellm.model_cost.items():
        if key in _CNY_ALIASES or key in _REGISTERED:
            continue
        if isinstance(entry, dict) and key.lower().rsplit("/", 1)[-1] == bare:
            return entry
    return None


def _is_usd_catalog_entry(entry: dict[str, Any]) -> bool:
    """Project aliases carry CNY prices; catalog entries carry USD."""
    return not (entry.get("litellm_provider") == "openai" and entry.get("mode") == "chat")


def _litellm_price(bare: str) -> ModelPrice | None:
    entry = _litellm_entry(bare)
    if entry is None:
        return None
    input_usd = entry.get("input_cost_per_token")
    output_usd = entry.get("output_cost_per_token")
    if input_usd is None and output_usd is None:
        return None
    input_cny = float(input_usd or 0) * 1_000_000 * USD_TO_CNY
    output_cny = float(output_usd or 0) * 1_000_000 * USD_TO_CNY
    cache_read_cny = float(entry.get("cache_read_input_token_cost") or 0) * 1_000_000 * USD_TO_CNY
    cache_write_raw = entry.get("cache_creation_input_token_cost")
    cache_write_cny = (
        float(cache_write_raw) * 1_000_000 * USD_TO_CNY
        if cache_write_raw is not None
        else input_cny * 1.25
    )
    return ModelPrice(
        input=input_cny,
        output=output_cny,
        cache_read=cache_read_cny,
        cache_write=cache_write_cny,
        source="litellm",
    )


def resolve_price(
    model_id: str,
    overrides: dict[str, dict[str, float]] | None = None,
) -> ModelPrice | None:
    bare = normalize_model_id(model_id)
    if not bare:
        return None
    if overrides:
        raw = overrides.get(bare)
        if raw is not None:
            price = _coerce_price(raw, "override")
            if price is not None:
                return price
    table = _table_price(bare)
    if table is not None:
        return table
    return _litellm_price(bare)


def _write_alias(alias: str, price: ModelPrice) -> bool:
    entry = {
        "input_cost_per_token": price.input / 1_000_000,
        "output_cost_per_token": price.output / 1_000_000,
        "cache_read_input_token_cost": price.cache_read / 1_000_000,
        "cache_creation_input_token_cost": price.cache_write / 1_000_000,
        "litellm_provider": "openai",
        "mode": "chat",
    }
    try:
        litellm.model_cost[alias] = entry
    except Exception as exc:  # noqa: BLE001 - best effort registry write
        logger.warning("failed to register price for %s: %s", alias, exc)
        return False
    _REGISTERED.add(alias)
    _CNY_ALIASES[alias] = price.input
    return True


def register_price(
    model_id: str,
    overrides: dict[str, dict[str, float]] | None = None,
) -> tuple[ModelPrice | None, bool]:
    """Resolve and register an ``openai/<model>`` alias in LiteLLM.

    Returns ``(price, registered)``. The alias is rewritten whenever the
    resolved input price changes (e.g. an edited ``data/pricing.json``), so
    billing never follows a stale entry. ``registered`` is False only when
    LiteLLM rejected the write; callers should then pass per-token costs to
    the LLM directly.
    """
    bare = normalize_model_id(model_id)
    price = resolve_price(bare, overrides)
    if price is None:
        return None, False
    alias = f"openai/{bare}"
    if not overrides and _table_price(bare) is None and bare not in _FALLBACK_SOURCES:
        source = _litellm_entry(bare)
        if source is not None and _is_usd_catalog_entry(source):
            _FALLBACK_SOURCES[bare] = (source.get("litellm_provider", ""), source)
    entry = litellm.model_cost.get(alias)
    if (
        alias in _REGISTERED
        and isinstance(entry, dict)
        and entry.get("input_cost_per_token") == price.input / 1_000_000
    ):
        return price, True
    return price, _write_alias(alias, price)


__all__ = [
    "DEFAULT_PRICES_CNY",
    "ModelPrice",
    "USD_TO_CNY",
    "load_price_overrides",
    "normalize_model_id",
    "register_price",
    "resolve_price",
]
