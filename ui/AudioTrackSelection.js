.pragma library

// Selection intent stays in the existing task model. Processes, component
// installation and downloads still belong to their existing shared owners.
function prepareResult(value) {
    if (!value || value.audio_preference_checked !== true
            || (value.info || {}).resolver === "yt-dlp"
            || value.preferred_audio_available === true
            || !(value.qualities || []).length)
        return value
    const rows = value.qualities.slice()
    return Object.assign({}, value, {qualities: rows.map(function(row) {
        return Object.assign({}, row, {resolve_audio_tracks: true})
    })})
}

function beginProbe(page, taskId, resolver) {
    const index = page.taskIndex(taskId)
    if (index < 0)
        return
    const task = page.taskSnapshot(index)
    const quality = page.selectedTaskOption(task, "qualityRows", "qualityIndex")
    page.patchTask(taskId, {
        localAudioProbePending: true, localDownloadFallbackPending: true,
        localDownloadRefreshPending: false,
        localFallbackQualityWidth: Math.max(0, Number(quality.width || 0)),
        localFallbackQualityHeight: Math.max(0, Number(quality.height || 0)),
        localFallbackQualityExtension: String(quality.video_ext || ""),
        localFallbackQualityLabel: String(quality.label || ""),
        localFallbackAudioLanguage: "", resolving: true,
        preparing: false, progressPending: false, downloadAfterPrepare: false,
        preparedDownload: ({}), serverSessionId: "", progressValue: 0,
        statusText: "正在检查中文语音"
    })
    resolver.begin(taskId, String(task.inputText || ""),
                   String(task.routeValue || "second"), "正在检查中文语音", true)
}

function wantedLanguage(rows, task, defaultIndex) {
    const fallback = rows[Math.max(0, Number(defaultIndex || 0))] || ({})
    return String(task.localFallbackAudioLanguage || fallback.audio_language || "")
            .replace(/_/g, "-").toLowerCase()
}

function languageMatches(row, wanted) {
    if (wanted === "zh")
        return /^(zh|cmn|yue)(-|$)/.test(String(row.audio_language || "").replace(/_/g, "-").toLowerCase())
    return !wanted || String(row.audio_language || "").replace(/_/g, "-").toLowerCase() === wanted
}
