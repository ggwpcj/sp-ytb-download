"""yt-dlp metadata adapter; all network, installation and processes belong to SP."""
from __future__ import annotations

import json

import re
from typing import Any
from urllib.parse import parse_qs, urlsplit

from .audio_tracks import audio_choices, describe_audio

from .service import (
    SUPPORTED_VIDEO_EXTENSIONS,
    _download,
    _json_object,
    _route,
    _safe_file_name,
    _video_id,
    normalize_resolve,
)


# Pinned upstream releases. No runtime self-update or unverified remote scripts.
YTDLP_VERSION = "2026.08.19"
QUICKJS_VERSION = "v0.16.2"
FFMPEG_REVISION = "f8f64710ea88e7e4a352c0f7d8c0deac9f5fd685"
# ImageIO's FFmpeg distribution, cross-checked against imageio-ffmpeg 0.6.0
# wheel RECORD entries by dev/tools/inspect_ytb_ffmpeg_assets.py.
FFMPEG_ASSETS = {
    "windows-x64": ("ffmpeg-win-x86_64-v7.1.exe", "2ce797a0f88d7f067180338fb227f7b1928ea727bd9a4d7a1d022f7c52af71a3"),
    "windows-x86": ("ffmpeg-win32-v4.2.2.exe", "67f43fd32c252d35948c5154486145c73c59e95c57e718c54fe650ff7f25fe48"),
    "linux-x64": ("ffmpeg-linux-x86_64-v7.0.2", "e7e7fb30477f717e6f55f9180a70386c62677ef8a4d4d1a5d948f4098aa3eb99"),
    "linux-arm64": ("ffmpeg-linux-aarch64-v7.0.2", "6bb182d0d75d23028db82e9e4f723ca69b853d055698486e6984ddb2c06fb8ce"),
}
ASSETS = {
    "windows-x86": (
        ("yt-dlp_x86.exe", "a8f91bd41452506bc81ebd2f369b186fea0ee7075413ba00cef9fd346a0a5d0c"),
        ("qjs-windows-x86.exe", "1354a90a4587e2d917e65506d7b22a8ef9f76e53ff6e6c0027b3976210e83273"),
    ),
    "linux-x64": (
        ("yt-dlp_linux", "58162f9bfdc27458ea47bfcb311cf47028f17d8154a8bf7d689861d46399230a"),
        ("qjs-linux-x86_64", "c5e1b16adfa36def7ac523d6ba54edc77ef66a4dfd65d73e6eae19025f9b7b0a"),
    ),
    "linux-arm64": (
        ("yt-dlp_linux_aarch64", "b16e4dab368a816cd05d477d698a605a6ae87ccee1c8ffd38fa21d7254141fcc"),
        ("qjs-linux-aarch64", "5fb05fd4e81f26c0039f7166ed9af1050968a0e252c981c461a6aa3376244e6b"),
    ),
}


def local_components(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    purpose = str(params.get("purpose") or "all")
    if purpose not in {"all", "resolve", "merge"}:
        raise ValueError("Unknown local component purpose")
    platform = str(params.get("platform") or "")
    native_platform = platform
    if platform == "windows-x64":
        platform = "windows-x86"
    if platform not in ASSETS:
        raise ValueError("当前平台没有已验证的本地解析组件，请使用在线解析")
    suffix = ".exe" if platform.startswith("windows-") else ""
    result = []
    for name, repository, version, asset in zip(
        ("yt-dlp", "qjs"), ("yt-dlp/yt-dlp", "quickjs-ng/quickjs"),
        (YTDLP_VERSION, QUICKJS_VERSION), ASSETS[platform],
    ):
        filename, sha256 = asset
        result.append({
            "program": f"bin/{name}{suffix}", "sha256": sha256,
            "download": {
                "url": f"https://github.com/{repository}/releases/download/{version}/{filename}",
                "fileName": filename, "displayName": f"YTB {name} {version}",
                "sha256": sha256, "taskKey": f"ytb-tool-{name}-{version}-{platform}",
                "route": _route(params.get("route")), "autoRename": False,
            },
        })
    filename, digest = FFMPEG_ASSETS[native_platform]
    result.append({
        "program": f"bin/ffmpeg{suffix}", "sha256": digest,
        "download": {
            "url": f"https://raw.githubusercontent.com/imageio/imageio-binaries/{FFMPEG_REVISION}/ffmpeg/{filename}",
            "fileName": filename, "displayName": "YTB FFmpeg（ImageIO 发行版）",
            "sha256": digest, "taskKey": f"ytb-tool-ffmpeg-{native_platform}-{digest[:12]}",
            "route": _route(params.get("route")), "autoRename": False,
        },
    })
    # One pinned manifest and installer, but only acquire what this operation
    # uses. Metadata extraction and progressive/subtitle downloads need no muxer.
    return {"components": result[:2] if purpose == "resolve"
            else result[2:] if purpose == "merge" else result}


def local_resolve_request(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    video_id = _video_id(params.get("input"))
    if len(video_id) != 11:
        raise ValueError("视频 ID 必须是 11 位")
    components = local_components(None, {**params, "purpose": "resolve"})["components"]
    return {"process": {
        "program": components[0]["program"],
        "route": _route(params.get("route")), "proxyArgument": "--proxy",
        "captureOutput": True, "maxOutputBytes": 4 * 1024 * 1024, "timeoutMs": 120000,
        "arguments": [
            "--ignore-config", "--no-plugin-dirs", "--no-playlist", "--no-cache-dir",
            "--no-js-runtimes", "--js-runtimes", "quickjs:" + components[1]["program"],
            "--no-remote-components", "--skip-download", "--dump-single-json",
            "--socket-timeout", "20", "--retries", "1", "--extractor-retries", "1",
            "--", "https://www.youtube.com/watch?v=" + video_id,
        ],
    }}


def _process_failure(params: dict[str, Any]) -> None:
    if params.get("processOk") is not False:
        return
    stderr = str(params.get("stderr") or "")
    if "Sign in to confirm" in stderr or "not a bot" in stderr:
        raise ValueError("YouTube 要求登录或人机验证，当前代理出口无法匿名解析；请更换代理后重试")
    errors = [line.strip() for line in stderr.splitlines() if "ERROR:" in line]
    reason = errors[-1] if errors else str(params.get("error") or "解析进程未正常完成")
    raise ValueError(re.sub(r"https?://\S+", "[URL]", reason)[:800])


def _playlist_id(params: dict[str, Any]) -> str:
    url = urlsplit(str(params.get("input") or "").strip())
    host = (url.hostname or "").lower()
    ids = parse_qs(url.query, keep_blank_values=True).get("list", [])
    if (url.scheme not in {"http", "https"} or url.username or url.password
            or url.port is not None
            or host not in {"youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be", "www.youtu.be"}
            or len(ids) != 1 or not re.fullmatch(r"[A-Za-z0-9_-]+", ids[0])):
        raise ValueError("请输入包含有效播放清单的 YouTube 链接")
    return ids[0]


def playlist_request(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    playlist_id = _playlist_id(params)
    components = local_components(None, {**params, "purpose": "resolve"})["components"]
    return {"process": {
        "program": components[0]["program"], "route": _route(params.get("route")),
        "proxyArgument": "--proxy", "captureOutput": True,
        "maxOutputBytes": 8 * 1024 * 1024, "timeoutMs": 300000,
        "arguments": ["--ignore-config", "--no-plugin-dirs", "--no-cache-dir",
                      "--no-js-runtimes", "--js-runtimes", "quickjs:" + components[1]["program"],
                      "--no-remote-components", "--flat-playlist", "--no-ignore-errors", "--print", "%(id)s",
                      "--socket-timeout", "20", "--retries", "1", "--extractor-retries", "1",
                      "--", "https://www.youtube.com/playlist?list=" + playlist_id],
    }}


def channel_request(context: Any, params: dict[str, Any]) -> dict[str, Any]:
    url = urlsplit(str(params.get("input") or ""))
    match = re.fullmatch(r"/(@[^/?#%\s\\]+|(?:channel|c|user)/[\w.-]+)(?:/(videos|shorts|streams))?/?", url.path)
    if (url.scheme != "https" or url.netloc != "www.youtube.com"
            or not match or url.query or url.fragment):
        raise ValueError("请输入有效的 YouTube 频道链接")
    components = local_components(context, {**params, "purpose": "resolve"})["components"]
    uploads = str(params.get("uploadsId") or "")
    if uploads and (match[2] or not re.fullmatch(r"UU[A-Za-z0-9_-]{22}", uploads)):
        raise ValueError("Invalid channel uploads playlist")
    target = ("https://www.youtube.com/playlist?list=" + uploads if uploads
              else "https://www.youtube.com" + url.path.rstrip("/"))
    discovery = not match[2] and not uploads
    max_items = 0
    if not discovery:
        try:
            max_items = max(0, int(params.get("maxItems") or 0))
        except (TypeError, ValueError):
            max_items = 0
    limit_args = ["--playlist-end", "1"] if discovery else (
        ["--playlist-end", str(max_items)] if max_items > 0 else []
    )
    return {"discoverUploads": discovery, "process": {
        "program": components[0]["program"], "route": _route(params.get("route")),
        "proxyArgument": "--proxy", "captureOutput": True,
        "maxOutputBytes": 8 * 1024 * 1024, "timeoutMs": 300000,
        "arguments": ["--ignore-config", "--no-plugin-dirs", "--no-cache-dir",
                      "--no-js-runtimes", "--js-runtimes", "quickjs:" + components[1]["program"],
                      "--no-remote-components", "--flat-playlist", "--no-ignore-errors",
                       *limit_args,
                       "--print", '%(.{id,title,upload_date,timestamp,release_timestamp,playlist_title,playlist_channel_id,playlist_uploader})j',
                      "--socket-timeout", "20", "--retries", "1", "--extractor-retries", "1",
                       "--", target],
    }}


def _flat_upload_date(value: dict[str, Any]) -> str:
    raw = str(value.get("upload_date") or "").strip()
    if re.fullmatch(r"\d{8}", raw):
        return raw
    for key in ("release_timestamp", "timestamp"):
        ts = value.get(key)
        if isinstance(ts, (int, float)) and ts > 0:
            from datetime import datetime, timezone
            return datetime.fromtimestamp(float(ts), tz=timezone.utc).strftime("%Y%m%d")
    return ""


def normalize_channel(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    _process_failure(params)
    if params.get("discoverUploads"):
        for line in str(params.get("body") or "").splitlines():
            value = json.loads(line)
            channel_id = str(value.get("playlist_channel_id") or "")
            if re.fullmatch(r"UC[A-Za-z0-9_-]{22}", channel_id):
                return {"uploadsId": "UU" + channel_id[2:],
                        "label": str(value.get("playlist_uploader") or "")[:180]}
        raise ValueError("未找到频道的全部上传列表")
    rows = {}
    label = ""
    for line in str(params.get("body") or "").splitlines():
        value = json.loads(line)
        video_id = str(value.get("id") or "")
        title = value.get("title")
        if not re.fullmatch(r"[A-Za-z0-9_-]{11}", video_id) or not isinstance(title, str):
            raise ValueError("频道返回了无法识别的视频条目")
        entry: dict[str, Any] = {"videoId": video_id, "title": title[:500]}
        upload_date = _flat_upload_date(value)
        if upload_date:
            entry["uploadDate"] = upload_date
        rows.setdefault(video_id, entry)
        if not label and isinstance(value.get("playlist_title"), str):
            label = value["playlist_title"][:180]
    return {"rows": list(rows.values()), "label": label}


def normalize_playlist(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    _process_failure(params)
    ids = str(params.get("body") or "").splitlines()
    seen = set()
    inputs = []
    entries = []
    for value in ids:
        video_id = value.strip()
        if not re.fullmatch(r"[A-Za-z0-9_-]{11}", video_id):
            raise ValueError("播放清单返回了无法识别的条目，未导入不完整结果")
        entries.append("https://www.youtube.com/watch?v=" + video_id)
        if video_id not in seen:
            seen.add(video_id)
            inputs.append("https://www.youtube.com/watch?v=" + video_id)
    return {"inputs": inputs, "entries": entries}


def normalize_playlist_watch(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    playlist_id = _playlist_id(params)
    body = str(params.get("body") or "")
    match = re.search(r"\bytInitialData\s*=\s*", body)
    if not match:
        raise ValueError("播放清单页面未返回有效数据")
    try:
        data = json.JSONDecoder().raw_decode(body[match.end():])[0]
        panel = data["contents"]["twoColumnWatchNextResults"]["playlist"]["playlist"]
        total = int(panel["totalVideos"])
        rows = panel["contents"]
    except (ValueError, KeyError, TypeError) as error:
        raise ValueError("播放清单页面格式无效") from error
    if panel.get("playlistId") != playlist_id or total < 1 or not isinstance(rows, list):
        raise ValueError("播放清单身份或数量不匹配")
    ids = []
    notices = 0
    for row in rows:
        if isinstance(row, dict) and set(row) == {"messageRenderer"}:
            message = row["messageRenderer"]
            if not isinstance(message, dict) or not isinstance(message.get("subtext"), dict):
                raise ValueError("播放清单提示格式无效")
            notices += 1
            continue
        item = row.get("playlistPanelVideoRenderer") if isinstance(row, dict) else None
        if not isinstance(item, dict):
            raise ValueError("播放清单包含不可识别的条目")
        video_id = str(item.get("videoId") or "")
        if not re.fullmatch(r"[A-Za-z0-9_-]{11}", video_id):
            raise ValueError("播放清单包含不可用的视频")
        ids.append(video_id)
    if not ids or len(ids) > total:
        raise ValueError("播放清单数量不匹配")
    return {"total": total, "notices": notices,
            "inputs": ["https://www.youtube.com/watch?v=" + value for value in ids]}


def _https_url(value: Any) -> str:
    url = str(value or "")
    parts = urlsplit(url)
    return url if parts.scheme == "https" and parts.hostname and not parts.username else ""


def _headers(value: Any) -> dict[str, str]:
    # Host/proxy authentication and connection headers belong to the host.
    return {str(key): str(item) for key, item in (value or {}).items()
            if str(key).lower() in {"user-agent", "referer", "accept", "accept-language"}}


def _video_codec_label(value: Any) -> str:
    codec = str(value or "").strip().lower()
    if codec.startswith(("avc1", "avc3")):
        return "H.264"
    if codec.startswith("av01"):
        return "AV1"
    if codec.startswith(("vp09", "vp9")):
        return "VP9"
    return codec.split(".")[0].upper()


def normalize_local_resolve(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    _process_failure(params)
    payload = _json_object(params.get("body"))
    if payload.get("_type") in {"playlist", "multi_video"} or payload.get("is_live"):
        raise ValueError("本地备用解析暂不支持播放列表和直播")
    formats = [item for item in payload.get("formats") or [] if isinstance(item, dict)
               and item.get("protocol") == "https" and not item.get("has_drm")
               and _https_url(item.get("url"))]
    audio_formats = [item for item in formats if item.get("vcodec") == "none"
                     and item.get("acodec") not in {None, "none"}]
    qualities = []
    for item in formats:
        url = _https_url(item.get("url"))
        extension = item.get("ext")
        if item.get("vcodec") in {None, "none"} or extension not in SUPPORTED_VIDEO_EXTENSIONS:
            continue
        candidates = [None]
        if item.get("acodec") in {None, "none"}:
            compatible = [row for row in audio_formats
                          if row.get("ext") == ("m4a" if extension == "mp4" else "webm")]
            if not compatible:
                continue
            candidates = audio_choices(compatible)
        for audio in candidates:
            metadata = describe_audio(audio or item, local=True)
            video_id = str(item.get("format_id") or "")
            audio_id = str(audio.get("format_id") or "") if audio else ""
            # Retain legacy anonymous single-track identity, but never dedupe
            # distinct named audio tracks as the same video download.
            qid = video_id + "+" + audio_id if audio and (
                metadata["audio_language"] or len(candidates) > 1) else video_id
            qualities.append({
                **metadata, "qid": qid, "video_qid": video_id, "video_ext": extension,
                "width": item.get("width") or 0, "height": item.get("height") or 0,
                "fps": item.get("fps") or 0,
                "size": (item.get("filesize") or item.get("filesize_approx") or 0)
                        + ((audio.get("filesize") or audio.get("filesize_approx") or 0) if audio else 0),
                "how": _video_codec_label(item.get("vcodec")), "url": url,
                "headers": _headers(item.get("http_headers") or payload.get("http_headers")),
                "audio": ({"url": audio["url"], "ext": audio["ext"],
                           "qid": audio_id, "language": metadata["audio_language"],
                           "headers": _headers(audio.get("http_headers") or payload.get("http_headers"))}
                          if audio else None),
            })
    if not qualities:
        raise ValueError("YouTube 未返回可下载的视频轨道及匹配音轨，请更换代理后重新解析")
    qualities.sort(
        key=lambda item: (
            item["height"], item["width"], item["how"] == "H.264",
        ),
        reverse=True,
    )
    subtitles = []
    for code, rows in (payload.get("subtitles") or {}).items():
        for row in sorted(rows, key=lambda item: item.get("ext") != "vtt"):
            if row.get("ext") not in {"vtt", "srt"} or not _https_url(row.get("url")):
                continue
            subtitles.append({"key": code, "code": code, "name": row.get("name") or code,
                              "ext": row["ext"], "url": row["url"],
                              "headers": _headers(payload.get("http_headers"))})
            break
    import json
    normalized = normalize_resolve(None, {
        "body": json.dumps({"id": payload.get("id"), "title": payload.get("title"),
                            "upload_date": payload.get("upload_date"),
                            "webpage_url": payload.get("webpage_url"),
                            "resolver": "yt-dlp", "qualities": qualities, "subtitles": subtitles}),
        "route": params.get("route"),
        "audioLanguage": params.get("audioLanguage") or "zh",
    })
    normalized["message"] = "本地解析完成"
    return normalized


def local_video_download(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    info = params.get("info") or {}
    quality = params.get("quality") or {}
    directory = str(params.get("directory") or "").strip()
    url = _https_url(quality.get("url"))
    if not directory or not url:
        raise ValueError("保存目录或视频下载地址无效，请重新解析")
    extension = str(quality.get("video_ext") or "mp4")
    name = _safe_file_name(str(info.get("title") or "video") + "." + extension, "video.mp4")
    audio = quality.get("audio")
    if isinstance(audio, dict):
        audio_url = _https_url(audio.get("url"))
        if not audio_url or extension not in {"mp4", "webm"}:
            raise ValueError("音视频轨道无效，请重新解析")
        token = re.sub(r"[^A-Za-z0-9_-]", "", str(params.get("taskId") or info.get("id")))
        tracks = []
        for label, track_url, ext, headers in (
            ("video", url, extension, quality.get("headers")),
            ("audio", audio_url, audio.get("ext"), audio.get("headers")),
        ):
            tracks.append(_download(
                kind="video-part", url=track_url, directory="",
                file_name=_safe_file_name(f"{info.get('title') or 'video'}-{token}-{label}.{ext}", "track.bin"),
                task_key=f"video-track-{token}-{quality.get('qid')}-{label}",
                route=_route(params.get("route")), certificate_sha256="", headers=_headers(headers),
            ))
        return {"tracks": tracks, "output": {"directory": directory, "fileName": name},
                "container": extension}
    return {"download": _download(
        kind="video", url=url, file_name=name, directory=directory,
        task_key=f"video-local-{info.get('id')}-{quality.get('qid')}",
        route=_route(params.get("route")), certificate_sha256="", headers=_headers(quality.get("headers")),
    )}


def local_merge_request(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    paths = params.get("paths") or []
    container = str(params.get("container") or "")
    if len(paths) != 2 or container not in {"mp4", "webm"}:
        raise ValueError("本地合并参数无效")
    for path in paths:
        # Paths originate from SP download receipts; reject URLs and relative
        # arguments even if a malformed receipt is supplied.
        value = str(path or "")
        if not (value.startswith("/") or re.match(r"^[A-Za-z]:[/\\]", value)):
            raise ValueError("合并只能读取 SP 下载完成的本地文件")
    suffix = ".exe" if str(params.get("platform") or "").startswith("windows-") else ""
    return {"process": {
        "program": "bin/ffmpeg" + suffix, "captureOutput": True,
        "maxOutputBytes": 65536, "timeoutMs": 300000,
        "outputFile": params.get("output") or {},
        "cleanupDownloads": params.get("taskIds") or [],
        "arguments": ["-hide_banner", "-loglevel", "error", "-nostdin", "-y",
            "-protocol_whitelist", "file,pipe", "-i", str(paths[0]),
            "-protocol_whitelist", "file,pipe", "-i", str(paths[1]),
            "-map", "0:v:0", "-map", "1:a:0", "-c", "copy",
            "-f", container, "{output}"],
    }}


def local_subtitle_download(_context: Any, params: dict[str, Any]) -> dict[str, Any]:
    info = params.get("info") or {}
    subtitle = params.get("subtitle") or {}
    directory = str(params.get("directory") or "").strip()
    url = _https_url(subtitle.get("url"))
    if not directory or not url:
        raise ValueError("保存目录或字幕下载地址无效，请重新解析")
    extension = "srt" if subtitle.get("ext") == "srt" else "vtt"
    name = _safe_file_name(f"{info.get('title') or 'video'}-{subtitle.get('key')}.{extension}", "subtitle." + extension)
    return {"download": _download(
        kind="subtitle", url=url, file_name=name, directory=directory,
        task_key=f"subtitle-local-{info.get('id')}-{subtitle.get('key')}",
        route=_route(params.get("route")), certificate_sha256="", headers=_headers(subtitle.get("headers")),
    )}
