.pragma library

function canonicalUrl(inputs) {
    if (inputs.length !== 1)
        return ""
    const match = inputs[0].match(/^https?:\/\/(?:(?:www|m)\.)?youtube\.com\/(@[^/?#\s\\]+|(?:channel|c|user)\/[a-z0-9_.-]+)(?:\/(videos|featured|shorts|streams))?\/?(?:[?#][^\s]*)?$/i)
    if (!match || /[?&]list=/.test(inputs[0]))
        return ""
    let path
    try { path = decodeURIComponent(match[1]) } catch (_) { return "" }
    if (path.startsWith("@") && /[/\\?#%\s\u0000-\u001f\u007f]/.test(path))
        return ""
    const tab = String(match[2] || "").toLowerCase()
    return "https://www.youtube.com/" + path
            + (["videos", "shorts", "streams"].includes(tab) ? "/" + tab : "")
}

// Update the existing task model without replacing live download rows.
function presetUrl(inputs) {
    const match = inputs.length === 1 && inputs[0].match(/^https?:\/\/(?:(?:www|m)\.)?(?:youtube\.com|youtu\.be)\/[^?#\s]*\?([^#\s]*)/i)
    const ids = match ? match[1].split("&").filter(part => part.startsWith("list=")) : []
    if (ids.length)
        return ids.length === 1 && /^list=[A-Za-z0-9_-]+$/.test(ids[0])
                ? "https://www.youtube.com/playlist?" + ids[0] : ""
    return canonicalUrl(inputs)
}

function singleVideoUrl(input) {
    const text = String(input || "").trim()
    if (!text)
        return ""
    let match = text.match(/^https?:\/\/(?:(?:www|m)\.)?youtube\.com\/watch\?[^#]*\bv=([A-Za-z0-9_-]{11})(?:[&#]|$)/i)
    if (match)
        return "https://www.youtube.com/watch?v=" + match[1]
    match = text.match(/^https?:\/\/(?:(?:www|m)\.)?youtube\.com\/shorts\/([A-Za-z0-9_-]{11})(?:[/?#]|$)/i)
    if (match)
        return "https://www.youtube.com/shorts/" + match[1]
    match = text.match(/^https?:\/\/youtu\.be\/([A-Za-z0-9_-]{11})(?:[/?#]|$)/i)
    if (match)
        return "https://www.youtube.com/watch?v=" + match[1]
    if (/^[A-Za-z0-9_-]{11}$/.test(text))
        return "https://www.youtube.com/watch?v=" + text
    return ""
}

function favoriteUrl(inputs) {
    const list = Array.isArray(inputs) ? inputs : [String(inputs || "").trim()]
    if (list.length !== 1 || !list[0])
        return ""
    const preset = presetUrl(list)
    if (preset)
        return preset
    return singleVideoUrl(list[0])
}

function mergeVideos(model, rows, route, identity, makeTask) {
    const positions = new Map()
    for (let i = 0; i < model.count; ++i)
        positions.set(identity(model.get(i).inputText), model.get(i).taskUid)
    for (let i = 0; i < rows.length; ++i) {
        const input = "https://www.youtube.com/watch?v=" + rows[i].videoId
        const id = positions.get(identity(input))
        let index = i
        while (id && index < model.count && model.get(index).taskUid !== id)
            ++index
        if (id && index < model.count) {
            if (index !== i)
                model.move(index, i, 1)
            if (model.get(i).channelPreview && rows[i].title)
                model.setProperty(i, "info", {title: rows[i].title})
        } else {
            const task = makeTask(input, route, rows[i].title)
            const qualities = task.qualityRows
            const subtitles = task.subtitleRows
            task.qualityRows = []
            task.subtitleRows = []
            model.insert(i, task)
            // Match the normal resolver: set array roles after insertion.
            model.setProperty(i, "qualityRows", qualities)
            model.setProperty(i, "subtitleRows", subtitles)
        }
    }
}

function resolutionSnapshot(task, cover) {
    const info = task.info || {}
    const qualityRows = Array.from(task.qualityRows, row => ({
        qid: String(row.qid || ""), label: String(row.label || ""),
        width: Number(row.width || 0), height: Number(row.height || 0),
        fps: Number(row.fps || 0),
        video_ext: String(row.video_ext || ""), audio_language: String(row.audio_language || ""),
        how: String(row.how || ""), audio_original: row.audio_original === true,
        audio_descriptive: row.audio_descriptive === true
    }))
    const subtitleRows = Array.from(task.subtitleRows, row => ({
        key: String(row.key || ""), code: String(row.code || ""), label: String(row.label || "")
    }))
    const snapshot = {
        info: {title: String(info.title || ""), upload_date: String(info.upload_date || "")},
        qualityRows, subtitleRows, qualityIndex: task.qualityIndex
    }
    // The public thumbnail is reusable; signed media URLs and headers are not.
    if (cover && /^https:\/\/i\.ytimg\.com\/vi\/[A-Za-z0-9_-]{11}\/mqdefault\.jpg$/.test(cover.url)) {
        snapshot.coverDownloadPlan = {url: cover.url, fileName: cover.fileName,
                                      taskKey: cover.taskKey, autoRename: false}
    }
    return snapshot
}

function matchingQualityIndex(rows, selected, acceptsAudio) {
    const width = Number(selected.width || 0)
    const height = Number(selected.height || 0)
    const fps = Number(selected.fps || 0)
    const extension = String(selected.video_ext || "").toLowerCase()
    const language = normalizedLanguage(selected)
    const codec = videoCodec(selected)
    const matches = []
    for (let index = 0; index < rows.length; ++index) {
        const row = rows[index]
        if (Number(row.width || 0) !== width || Number(row.height || 0) !== height
                || (fps && Number(row.fps || 0) !== fps)
                || String(row.video_ext || "").toLowerCase() !== extension
                || (acceptsAudio ? !acceptsAudio(row) : language && normalizedLanguage(row) !== language)
                || !preservesAudioRole(row, selected)
                || (codec && videoCodec(row) !== codec))
            continue
        // Older snapshots may lack dimensions; require the displayed quality
        // to match rather than treating all dimensionless options as equivalent.
        if ((!width || !height) && (!selected.label || row.label !== selected.label))
            continue
        matches.push(index)
    }
    if (matches.length === 1)
        return matches[0]
    if (matches.length === 0)
        return -1

    // Equivalent rows may differ only in transport. Use the resolver's
    // existing order, provided that the audio choice stays the same.
    const first = rows[matches[0]]
    const sameAudio = matches.every(index => {
        const row = rows[index]
        return normalizedLanguage(row) === normalizedLanguage(first)
                && (row.audio_original === true) === (first.audio_original === true)
                && (row.audio_descriptive === true) === (first.audio_descriptive === true)
    })
    const sameFrameRate = matches.every(index => Number(rows[index].fps || 0) === Number(first.fps || 0))
    if (!sameAudio || !sameFrameRate)
        return -1
    if (matches.every(index => videoCodec(rows[index]) === videoCodec(first))
            && videoCodec(first))
        return matches[0]
    // An unspecified codec does not distinguish MP4 variants.
    if (!codec && extension === "mp4")
        return matches.find(index => videoCodec(rows[index]) === "avc") ?? -1
    return -1
}

function preservesAudioRole(row, selected) {
    return (row.audio_descriptive === true) === (selected.audio_descriptive === true)
            && (selected.audio_original !== true || row.audio_original === true)
}

function matchingSubtitleIndex(rows, selected) {
    if (!selected.key)
        return 0
    const code = String(selected.code || "").trim().replace(/_/g, "-").toLowerCase()
    const matches = []
    for (let index = 1; index < rows.length; ++index) {
        const row = rows[index]
        const currentCode = String(row.code || "").trim().replace(/_/g, "-").toLowerCase()
        if (code && currentCode ? code === currentCode : row.key === selected.key)
            matches.push(index)
    }
    if (matches.length === 1)
        return matches[0]
    const sameLabel = matches.filter(index => selected.label && rows[index].label === selected.label)
    return sameLabel.length === 1 ? sameLabel[0] : -1
}

function normalizedLanguage(row) {
    return String(row.audio_language || "").trim().replace(/_/g, "-").toLowerCase()
}

function videoCodec(row) {
    const label = (String(row.how || "") + " " + String(row.label || "")).toLowerCase()
    if (/h\.?264|avc1/.test(label)) return "avc"
    if (/h\.?265|hevc|hev1|hvc1/.test(label)) return "hevc"
    if (/av01|\bav1\b/.test(label)) return "av1"
    if (/vp0?9/.test(label)) return "vp9"
    if (/vp0?8/.test(label)) return "vp8"
    return ""
}
