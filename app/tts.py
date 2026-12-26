from __future__ import annotations

import edge_tts


ZH_VOICE = "zh-CN-XiaoxiaoNeural"
EN_VOICE = "en-US-AriaNeural"


def _voice_for(text: str, voice: str | None) -> str:
    if voice:
        return voice
    cjk = sum(1 for char in text if "\u4e00" <= char <= "\u9fff")
    return ZH_VOICE if cjk / max(len(text), 1) >= 0.1 else EN_VOICE


def _rate_for(rate: float) -> str:
    # flutter_tts 0.5 is normal speed; convert to Edge's signed percentage.
    percent = round((rate / 0.5 - 1) * 100)
    percent = max(-50, min(50, percent))
    return f"{percent:+d}%"


async def synthesize(
    text: str,
    *,
    voice: str | None = None,
    rate: float = 0.5,
) -> bytes:
    communicate = edge_tts.Communicate(
        text,
        _voice_for(text, voice),
        rate=_rate_for(rate),
    )
    audio = bytearray()
    async for chunk in communicate.stream():
        if chunk["type"] == "audio" and chunk["data"]:
            audio.extend(chunk["data"])
    if not audio:
        raise RuntimeError("speech engine returned no audio")
    return bytes(audio)
