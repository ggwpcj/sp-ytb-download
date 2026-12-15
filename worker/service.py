from __future__ import annotations

import json
import re
from typing import Any
from urllib.parse import quote, urlencode

from .audio_tracks import audio_rank, describe_audio


SERVICE_ROOT = "https://ytbdl.undo.it"
DIRECT_SERVICE_CERTIFICATE_SHA256 = (
    "37336652083310bea2ed60fe5f8cd1f1539b87ba0d5f55af279471af53e00877"
)
SERVICE_HEADERS = {
    "Accept": "application/json, text/plain, */*",
    "Accept-Language": "en-US,en;q=0.5",
    "Accept-Encoding": "identity",
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/131.0 Safari/537.36"
    ),
}
SUPPORTED_VIDEO_EXTENSIONS = frozenset({"mp4"})
_VIDEO_ID_PATTERNS = (
    re.compile(r"youtube\.com/watch\?[^#]*\bv=([A-Za-z0-9_-]+)", re.I),
    re.compile(r"youtube\.com/shorts/([A-Za-z0-9_-]+)", re.I),
    re.compile(r"youtu\.be/([A-Za-z0-9_-]+)", re.I),
    re.compile(r"^([A-Za-z0-9_-]+)$"),
)


def _route(value: Any) -> str:
    route = str(value or "second").strip().lower()
    return route if route in {"second", "front"} else "second"


def _service_url(path: str, values: dict[str, Any] | None = None) -> str:
    query = urlencode({key: str(value) for key, value in (values or {}).items()})
    return SERVICE_ROOT + path + ("?" + query if query else "")


def _request(url: str, route: str, timeout_ms: int = 30_000) -> dict[str, Any]:
    return {
        "url": url,
        "method": "GET",
        "route": route,
        "timeoutMs": timeout_ms,
        "maxBytes": 4 * 1024 * 1024,
        # Keep the request identity used by the legacy plugin.  Some media
        # services reject or degrade non-browser API clients even after the
        # initial resolve request has succeeded.
        "headers": dict(SERVICE_HEADERS),
    }


def _download(
    *,
    kind: str,
    url: str,
    file_name: str,
    directory: str,
    task_key: str,
    route: str,
    certificate_sha256: str = DIRECT_SERVICE_CERTIFICATE_SHA256,
    headers: dict[str, str] | None = None,
) -> dict[str, Any]:
    payload = {
        "url": url,
        "directory": directory,
        "fileName": file_name,
        "displayName": file_name or kind,
        "taskKey": task_key,
        "kind": kind,
        "route": route,
        "autoRename": kind != "cover",
    }
    if certificate_sha256:
        payload["certificateSha256"] = certificate_sha256
        payload["certificateTrustScope"] = "ytbdl-media"
    if headers:
        payload["headers"] = dict(headers)
    return payload


def _json_object(body: Any) -> dict[str, Any]:
    value = json.loads(str(body or "{}"))
    if not isinstance(value, dict):
        raise ValueError("服务端响应格式无效")
    return value


def _video_id(text: Any) -> str:
    value = str(text or "").strip()
    for pattern in _VIDEO_ID_PATTERNS:
        match = pattern.search(value)
        if match:
            return match.group(1)
    raise ValueError("视频链接格式不正确")


def _safe_file_name(value: Any, fallback: str) -> str:
    name = str(value or "").strip()
    name = re.sub(r'[<>:"/\\|?*]', "_", name).rstrip(". ")
    return name or fallback


def _quality_label(row: dict[str, Any]) -> str:
    width = int(row.get("width") or 0)
    height = int(row.get("height") or 0)
    size = int(row.get("size") or 0)
    tags = " / ".join(
        value
        for value in (
            str(row.get("how") or "").strip(),
            str(row.get("video_ext") or "").upper(),
            "已缓存" if row.get("cached") is True else "",
        )
        if value
    )
    return f"{width}x{height}  {_format_bytes(size)}" + (f"  {tags}" if tags else "")


def _supported_video_quality(row: dict[str, Any]) -> bool:
    return str(row.get("video_ext") or "").strip().lower() in SUPPORTED_VIDEO_EXTENSIONS


def _format_bytes(value: Any) -> str:
    size = max(0.0, float(value or 0))
    units = ("B", "KB", "MB", "GB")
    unit = 0
    while size >= 1024 and unit < len(units) - 1:
        size /= 1024
        unit += 1
    number = str(round(size)) if unit == 0 or size >= 100 else f"{size:.1f}"
    return f"{number} {units[unit]}"


def resolve_request(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    video_id = _video_id(params.get("input"))
    return {
        "video_id": video_id,
        "request": _request(
            _service_url("/api/resolve", {"vid": video_id}),
            _route(params.get("route")),
        ),
    }


def normalize_resolve(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    info = _json_object(params.get("body"))
    qualities: list[dict[str, Any]] = []
    for value in info.get("qualities") or []:
        if not isinstance(value, dict):
            continue
        row = dict(value)
        if not _supported_video_quality(row):
            continue
        row.update(describe_audio(row))
        row["label"] = _quality_label(row)
        qualities.append(row)
    # Audio selection is internal; expose the original quality-only menu.
    chinese = [row for row in qualities if audio_rank(row, "zh")[0] > 0]
    if chinese:
        best_audio = max(audio_rank(row, "zh") for row in chinese)
        qualities = [row for row in chinese if audio_rank(row, "zh") == best_audio]
    else:
        original = [row for row in qualities if row.get("audio_original") is True]
        if original:
            best_audio = max(audio_rank(row, "original") for row in original)
            qualities = [row for row in original if audio_rank(row, "original") == best_audio]
    subtitles: list[dict[str, Any]] = []
    for value in info.get("subtitles") or []:
        if not isinstance(value, dict):
            continue
        row = dict(value)
        row["label"] = str(row.get("name") or row.get("code") or "字幕")
        subtitles.append(row)
    info["qualities"] = qualities
    info["subtitles"] = subtitles
    default_quality = next(
        (
            index
            for index, row in enumerate(qualities)
            if row.get("cached") is True
            and str(row.get("how") or "").strip() == "标清"
        ),
        next(
            (index for index, row in enumerate(qualities) if row.get("cached") is True),
            next(
                (
                    index
                    for index, row in enumerate(qualities)
                    if str(row.get("how") or "").strip() == "标清"
                ),
                0,
            ),
        ),
    )
    if qualities:
        preferred = str(params.get("audioLanguage") or "zh")
        best_rank = max(audio_rank(row, preferred) for row in qualities)
        if audio_rank(qualities[default_quality], preferred) != best_rank:
            default_quality = next(index for index, row in enumerate(qualities)
                                   if audio_rank(row, preferred) == best_rank)
    video_id = str(info.get("id") or "").strip()
    cover = None
    if re.fullmatch(r"[A-Za-z0-9_-]{11}", video_id):
        cover = _download(
            kind="cover",
            url=f"https://i.ytimg.com/vi/{quote(video_id, safe='')}/mqdefault.jpg",
            file_name=f"ytb-cover-16x9-{video_id}.jpg",
            directory="",
            task_key=f"cover-16x9-{video_id}",
            route=_route(params.get("route")),
            certificate_sha256="",
            headers={"Accept": "image/jpeg"},
        )
    return {
        "info": info,
        "audio_preference_checked": True,
        "preferred_audio_available": any(audio_rank(row, str(params.get("audioLanguage") or "zh"))[0] > 0
                                         for row in qualities),
        "qualities": qualities,
        "subtitles": subtitles,
        "default_quality": default_quality,
        "cover_download": cover,
    }


def prepare_request(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    info = params.get("info") if isinstance(params.get("info"), dict) else {}
    quality = params.get("quality") if isinstance(params.get("quality"), dict) else {}
    if quality.get("resolve_audio_tracks"):
        raise ValueError("请先检查可用音轨")
    rid = str(info.get("rid") or "").strip()
    qid = str(quality.get("qid") or "").strip()
    if not rid or not qid:
        raise ValueError("视频或画质信息不完整")
    return {
        "request": _request(
            _service_url("/api/download", {"rid": rid, "qid": qid}),
            _route(params.get("route")),
        )
    }


def normalize_prepare(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    payload = _json_object(params.get("body"))
    ready = payload.get("cached") is True or int(payload.get("progress") or 0) == 4
    return {
        "ready": ready,
        "session_id": "" if ready else str(payload.get("sid") or ""),
        "download": payload if ready else {},
        "message": "视频准备完成，可以下载" if ready else "服务端正在准备视频",
    }


def progress_request(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    session_id = str(params.get("session_id") or "").strip()
    if not session_id:
        raise ValueError("服务端任务标识为空")
    return {
        "request": _request(
            _service_url("/api/progress", {"sid": session_id}),
            _route(params.get("route")),
        )
    }


def normalize_progress(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    payload = _json_object(params.get("body"))
    state = int(payload.get("progress") or 0)
    if state == 4:
        return {
            "ready": True,
            "download": payload,
            "message": "视频准备完成，可以下载",
            "stage": "ready",
            "progress_signature": "ready",
        }
    current = int(payload.get("downpart_video") or 0) + int(
        payload.get("downpart_audio") or 0
    )
    total = int(payload.get("filesize_video") or 0) + int(
        payload.get("filesize_audio") or 0
    )
    if state == 3:
        stage = "merge"
        message = "服务端正在合并视频"
    elif state in {1, 2}:
        stage = "download"
        message = f"服务端正在下载  {_format_bytes(current)} / {_format_bytes(total)}"
    else:
        stage = "queue"
        message = "服务端正在排队"
    return {
        "ready": False,
        "download": {},
        "message": message,
        "stage": stage,
        "completed_bytes": current,
        "total_bytes": total,
        "progress_signature": f"{state}:{current}:{total}",
    }


def video_download(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    info = params.get("info") if isinstance(params.get("info"), dict) else {}
    if (params.get("quality") or {}).get("resolve_audio_tracks"):
        raise ValueError("请先检查可用音轨")
    if info.get("resolver") == "yt-dlp":
        from .local_resolver import local_video_download
        return local_video_download(_context, params)
    quality = params.get("quality") if isinstance(params.get("quality"), dict) else {}
    prepared = params.get("prepared") if isinstance(params.get("prepared"), dict) else {}
    url = str(prepared.get("download_link_direct") or "").strip()
    directory = str(params.get("directory") or "").strip()
    if not url:
        raise ValueError("请先准备视频")
    if not directory:
        raise ValueError("请先选择保存目录")
    extension = str(quality.get("video_ext") or "mp4").strip() or "mp4"
    title = _safe_file_name(info.get("title"), "video")
    file_name = _safe_file_name(f"{title}.{extension}", f"video.{extension}")
    return {
        "download": _download(
            kind="video",
            url=url,
            file_name=file_name,
            directory=directory,
            task_key=f"video-v2-{info.get('id') or ''}-{quality.get('qid') or ''}",
            route=_route(params.get("route")),
        )
    }


def subtitle_download(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    info = params.get("info") if isinstance(params.get("info"), dict) else {}
    if info.get("resolver") == "yt-dlp":
        from .local_resolver import local_subtitle_download
        return local_subtitle_download(_context, params)
    subtitle = params.get("subtitle") if isinstance(params.get("subtitle"), dict) else {}
    directory = str(params.get("directory") or "").strip()
    key = str(subtitle.get("key") or "").strip()
    if not key:
        raise ValueError("该视频没有字幕")
    if not directory:
        raise ValueError("请先选择保存目录")
    base = _safe_file_name(info.get("title"), str(info.get("id") or "subtitle"))
    subtitle_name = _safe_file_name(subtitle.get("name"), "subtitle")
    file_name = f"{base}-{subtitle_name}.srt"
    url = _service_url(
        "/download/subtitle/" + quote(file_name, safe=""),
        {"key": key, "rid": str(info.get("rid") or "")},
    )
    return {
        "download": _download(
            kind="subtitle",
            url=url,
            file_name=file_name,
            directory=directory,
            task_key=f"subtitle-{info.get('id') or ''}-{key}",
            route=_route(params.get("route")),
        )
    }
