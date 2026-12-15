"""Shared audio metadata and preference; never infer speech from subtitles."""
from __future__ import annotations

import re
from typing import Any


def describe_audio(source: dict[str, Any], *, local: bool = False) -> dict[str, Any]:
    nested = source.get("audio") if isinstance(source.get("audio"), dict) else {}
    language = str(source.get("audio_language") or nested.get("language")
                   or (source.get("language") if local else "") or "").strip()
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,40}", language):
        language = ""
    normalized = language.replace("_", "-").lower()
    note = str(source.get("format_note") or "").lower() if local else ""
    original = source.get("audio_original") is True or bool(re.search(r"\boriginal\b", note))
    descriptive = normalized.endswith("-desc") or source.get("audio_descriptive") is True
    name = {"zh": "中文", "cmn": "普通话", "yue": "粤语", "en": "英语"}.get(
        normalized.split("-")[0], language)
    label = name or "语音未标明"
    if original:
        label += "（原声）"
    if descriptive:
        label += "（视障解说）"
    preference = source.get("language_preference") if local else source.get("audio_preference")
    try:
        preference = float(preference or 0)
    except (TypeError, ValueError):
        preference = 0
    return {"audio_language": language, "audio_label": label,
            "audio_original": original, "audio_descriptive": descriptive,
            "audio_preference": preference}


def audio_rank(row: dict[str, Any], preferred: str = "zh") -> tuple:
    language = str(row.get("audio_language") or "").replace("_", "-").lower()
    wanted = str(preferred or "zh").replace("_", "-").lower()
    family = language.split("-")[0]
    if wanted == "original":
        match = int(row.get("audio_original") is True)
    elif wanted == "zh":
        match = 2 if family in {"zh", "cmn"} else 1 if family == "yue" else 0
    else:
        match = 2 if language == wanted else int(family == wanted.split("-")[0])
    return (match, not row.get("audio_descriptive", False),
            row.get("audio_original", False), row.get("audio_preference", 0))


def audio_choices(formats: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Best compatible encoding per language/kind, not one bitrate winner."""
    groups: dict[tuple, dict[str, Any]] = {}
    for source in formats:
        row = {**source, **describe_audio(source, local=True)}
        key = (row["audio_language"].replace("_", "-").lower(),
               row["audio_original"], row["audio_descriptive"])
        old = groups.get(key)
        if old is None or (row.get("abr") or row.get("tbr") or 0) > (
                old.get("abr") or old.get("tbr") or 0):
            groups[key] = row
    return list(groups.values())
