from __future__ import annotations

from pathlib import Path


def user_home(context, params):
    return {"home": str(Path.home()), "directory": str(params.get("directory") or "")}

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
