from __future__ import annotations

from datetime import datetime
import json
from pathlib import Path
from typing import Any


def user_home(context, params):
    return {"home": str(Path.home()), "directory": str(params.get("directory") or "")}


def export_presets(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    directory = str(params.get("directory") or "").strip()
    if not directory:
        raise ValueError("未选择导出目录")
    target_dir = Path(directory)
    if not target_dir.is_dir():
        raise ValueError("导出目录不存在")
    entries = params.get("entries") or []
    resolved = params.get("resolved") or {}
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    out_path = target_dir / f"sp-ytb-presets-{stamp}.json"
    payload = {
        "schema": 1,
        "plugin": "sp-ytb-download-v1",
        "exportedAt": datetime.now().isoformat(timespec="seconds"),
        "entries": entries,
        "resolved": resolved,
    }
    out_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    return {"path": str(out_path), "count": len(entries)}


def import_presets(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    raw_path = str(params.get("path") or "").strip()
    if not raw_path:
        raise ValueError("未选择预设文件")
    file_path = Path(raw_path)
    if not file_path.is_file():
        raise ValueError("预设文件不存在")
    data = json.loads(file_path.read_text(encoding="utf-8"))
    if isinstance(data, list):
        entries = data
        resolved = {}
    elif isinstance(data, dict) and isinstance(data.get("entries"), list):
        entries = data.get("entries") or []
        resolved = data.get("resolved") if isinstance(data.get("resolved"), dict) else {}
    else:
        raise ValueError("预设文件格式无效，请选择导出的 JSON 文件")
    return {"entries": entries, "resolved": resolved}


from .local_resolver import (
    channel_request,
    normalize_channel,
    local_components,
    local_merge_request,
    local_resolve_request,
    normalize_local_resolve,
    playlist_request,
    normalize_playlist,
    normalize_playlist_watch,
)
from .service import (
    normalize_prepare,
    normalize_progress,
    normalize_resolve,
    prepare_request,
    progress_request,
    resolve_request,
    subtitle_download,
    video_download,
)


__all__ = (
    "user_home",
    "export_presets",
    "import_presets",
    "local_components",
    "channel_request",
    "normalize_channel",
    "local_merge_request",
    "local_resolve_request",
    "normalize_local_resolve",
    "playlist_request",
    "normalize_playlist",
    "normalize_playlist_watch",
    "normalize_prepare",
    "normalize_progress",
    "normalize_resolve",
    "prepare_request",
    "progress_request",
    "resolve_request",
    "subtitle_download",
    "video_download",
)
