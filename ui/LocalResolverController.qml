pragma ComponentBehavior: Bound

import QtQuick 2.15
import SP.Plugin 1.0

// Plugin protocol orchestration only. SP owns downloads, installation, routes
// and process trees. One parser at a time bounds memory for batch input.
Item {
    id: root
    objectName: "ytbLocalResolver"
    property var spPlugin: null
    property var dialogParent: parent
    property var queue: []
    property var current: null
    property var components: []
    property int componentIndex: 0
    property string platform: ""
    property string backendId: ""
    property string backendMethod: ""
    property string processId: ""
    property string playlistNetworkId: ""
    property string downloadRequestId: ""
    property string downloadTaskId: ""
    property bool approved: false
    property bool declined: false
    signal statusChanged(string taskId, string message)
    signal resolved(string taskId, var result)
    signal failed(string taskId, string message)
    signal unavailable(string taskId)
    signal downloadReady(string taskId, var plan)
    signal downloadFailed(string taskId, string message)
    signal playlistFinished(string taskId, var inputs, string message)
    signal channelFinished(string taskId, var result, string message)

    function beginPlaylist(taskId, input, route, channel, maxItems) {
        const next = root.queue.slice()
        next.push({"id": taskId, "input": input, "route": route,
                   "purpose": channel ? "channel" : "playlist",
                   "maxItems": Math.max(0, Number(maxItems || 0))})
        root.queue = next
        root.statusChanged(taskId, channel ? "正在准备获取频道视频" : "正在准备获取播放清单")
        root.pump()
    }

    function prepareDownload(taskId, plan, route) {
        const next = root.queue.slice()
        next.push({"id": taskId, "route": route, "purpose": "merge", "plan": plan})
        root.queue = next
        root.statusChanged(taskId, "正在检查本地音视频合并组件")
        root.pump()
    }

    function begin(taskId, input, route, waitingMessage, audioSelection) {
        const next = root.queue.slice()
        next.push({"id": taskId, "input": input, "route": route,
                   "installedOnly": false, "audioSelection": audioSelection === true})
        root.queue = next
        root.statusChanged(taskId, String(waitingMessage
                                          || "在线解析不可用，等待本地备用解析"))
        root.pump()
    }

    function beginInstalled(taskId, input, route) {
        const next = root.queue.slice()
        next.push({"id": taskId, "input": input, "route": route,
                   "installedOnly": true})
        root.queue = next
        root.statusChanged(taskId, "正在检查已安装的本地解析组件")
        root.pump()
    }

    function pump() {
        if (root.current || root.queue.length === 0)
            return
        const next = root.queue.slice()
        root.current = next.shift()
        root.queue = next
        if (root.declined) {
            root.finish(null, "已取消安装本地解析组件")
            return
        }
        const program = root.spPlugin.programInfo("") || ({})
        if (!program.ok) {
            root.finish(null, String(program.error || "宿主不支持本地解析组件"))
            return
        }
        root.platform = String(program.platform || "")
        root.callBackend("local_components", {"platform": root.platform,
            "route": root.current.route,
            "purpose": root.current.purpose === "merge" ? "merge" : "resolve"})
    }

    function callBackend(method, params) {
        root.backendMethod = method
        root.backendId = String(root.spPlugin.call(method, params, 30000) || "")
        if (!root.backendId.length)
            root.finish(null, "无法调用本地解析后台")
    }

    function installed(asset) {
        const info = root.spPlugin.programInfo(asset.program) || ({})
        const receipts = root.spPlugin.get("localResolverComponents", ({})) || ({})
        return info.ok && info.available && receipts[asset.program] === asset.sha256
    }

    function ensureComponents() {
        while (root.componentIndex < root.components.length
               && root.installed(root.components[root.componentIndex]))
            ++root.componentIndex
        if (root.componentIndex >= root.components.length) {
            if (root.current.purpose === "merge") {
                root.finish(root.current.plan, "")
                return
            }
            root.statusChanged(root.current.id, root.current.purpose === "playlist"
                                ? "正在获取播放清单" : root.current.purpose === "channel"
                                  ? "正在刷新频道视频" : "正在通过所选 SP 代理进行本地解析")
            root.callBackend(root.current.purpose === "channel" ? "channel_request"
                             : root.current.purpose === "playlist"
                             ? "playlist_request" : "local_resolve_request", {"input": root.current.input,
                "route": root.current.route, "platform": root.platform,
                "maxItems": Math.max(0, Number(root.current.maxItems || 0))})
            return
        }
        if (!root.approved) {
            root.statusChanged(root.current.id, "等待确认安装本地解析组件")
            installConfirm.openCentered(root.dialogParent)
            return
        }
        const asset = root.components[root.componentIndex]
        const options = Object.assign({}, asset.download, {
            "kind": "ytb-component", "showProgressToast": false,
            "restartCompleted": false
        })
        root.statusChanged(root.current.id, "正在下载 " + options.displayName)
        root.downloadRequestId = String(root.spPlugin.download(options) || "")
        if (!root.downloadRequestId.length)
            root.finishComponentError("无法创建组件下载任务")
    }

    function finishUnavailable() {
        if (!root.current)
            return
        const id = root.current.id
        root.current = null
        root.components = []
        root.componentIndex = 0
        root.backendId = ""
        root.backendMethod = ""
        root.processId = ""
        root.downloadRequestId = ""
        root.downloadTaskId = ""
        root.unavailable(id)
        root.pump()
    }

    function applyComponentDownload(row) {
        if (!root.current || !row)
            return
        const status = String(row.status || "")
        if (status === "completed") {
            const asset = root.components[root.componentIndex]
            const result = root.spPlugin.installProgram(
                        asset.program, String(row.path || ""), asset.sha256) || ({})
            root.spPlugin.controlDownload("remove", root.downloadTaskId, true)
            root.downloadTaskId = ""
            if (!result.ok) {
                root.finishComponentError(String(result.error || "组件校验或安装失败"))
                return
            }
            const receipts = Object.assign({}, root.spPlugin.get("localResolverComponents", ({})))
            receipts[asset.program] = asset.sha256
            root.spPlugin.set("localResolverComponents", receipts)
            ++root.componentIndex
            root.ensureComponents()
        } else if (status === "error" || status === "canceled" || status === "removed") {
            root.finishComponentError(String(row.error || "组件下载未完成"))
        } else if (status === "paused") {
            root.statusChanged(root.current.id, "组件下载已暂停，可在下载管理中继续")
        } else {
            const asset = root.components[root.componentIndex]
            root.statusChanged(root.current.id, "正在下载 " + asset.download.displayName + " "
                               + Math.round(Number(row.progress || 0)) + "%")
        }
    }

    function finishComponentError(error) {
        const asset = root.components[root.componentIndex]
        const name = asset ? String(asset.download.displayName || asset.program) : "组件"
        const message = name + " 下载或安装失败：" + error
        root.spPlugin.log("YTB " + message)
        root.finish(null, message, true)
    }

    function finish(result, error, componentFailure) {
        if (!root.current)
            return
        const id = root.current.id
        const installedOnly = root.current.installedOnly === true
        const merging = root.current.purpose === "merge"
        const playlist = root.current.purpose === "playlist"
        const channel = root.current.purpose === "channel"
        const cancelled = root.current.cancelled === true
        root.current = null
        root.components = []
        root.componentIndex = 0
        root.backendId = ""
        root.backendMethod = ""
        root.processId = ""
        root.playlistNetworkId = ""
        root.downloadRequestId = ""
        root.downloadTaskId = ""
        if (cancelled) {
            root.pump()
            return
        }
        if (playlist)
            root.playlistFinished(id, result ? result.inputs || [] : [], error)
        else if (channel)
            root.channelFinished(id, result, error)
        else if (merging && error)
            root.downloadFailed(id, error)
        else if (merging)
            root.downloadReady(id, result)
        else if (error && installedOnly)
            root.unavailable(id)
        else if (error)
            root.failed(id, (componentFailure ? "本地解析组件准备失败：" : "本地备用解析失败：") + error)
        else
            root.resolved(id, result)
        root.pump()
    }

    function discard(taskId) {
        root.queue = root.queue.filter(function(row) { return row.id !== taskId })
        if (!root.current || root.current.id !== taskId)
            return
        // Shared component installation can finish for other queued items.
        if (root.downloadRequestId.length || root.downloadTaskId.length)
            return
        const remaining = root.queue.slice()
        root.cancel()
        root.queue = remaining
        root.pump()
    }

    function cancelPlaylist(taskId) {
        root.queue = root.queue.filter(function(row) { return row.id !== taskId })
        if (!root.current || root.current.id !== taskId)
            return
        if (root.downloadRequestId.length) {
            // The host has not returned the download task identity yet. Retain
            // ownership until its receipt so cancellation can remove that task.
            root.current.cancelled = true
            return
        }
        const remaining = root.queue.slice()
        root.cancel()
        root.queue = remaining
        root.pump()
    }

    function cancel() {
        const backend = root.backendId
        const process = root.processId
        const network = root.playlistNetworkId
        const download = root.downloadTaskId
        root.queue = []
        root.current = null
        root.backendId = ""
        root.backendMethod = ""
        root.processId = ""
        root.playlistNetworkId = ""
        root.downloadRequestId = ""
        root.downloadTaskId = ""
        root.components = []
        root.approved = false
        root.declined = false
        installConfirm.close()
        if (backend.length)
            root.spPlugin.cancel(backend)
        if (process.length)
            root.spPlugin.stopProcess(process)
        if (network.length)
            root.spPlugin.cancelRequest(network)
        if (download.length)
            root.spPlugin.controlDownload("remove", download, true)
    }

    function continuePlaylist(inputs) {
        if (!root.current || !inputs || !inputs.length) {
            root.finish(null, "播放清单没有可访问的视频")
            return
        }
        const last = String(inputs[inputs.length - 1] || "")
        const match = last.match(/[?&]v=([A-Za-z0-9_-]{11})$/)
        const list = String(root.current.input || "").match(/[?&]list=([A-Za-z0-9_-]+)(?:[&#]|$)/)
        if (!match || !list) {
            root.finish(null, "播放清单地址无效")
            return
        }
        root.current.playlistInputs = inputs
        root.playlistNetworkId = String(root.spPlugin.request({
            "url": "https://www.youtube.com/watch?v=" + match[1] + "&list=" + list[1],
            "method": "GET", "route": root.current.route, "timeoutMs": 30000,
            "maxBytes": 4 * 1024 * 1024, "headers": {"Accept": "text/html"}
        }) || "")
        if (!root.playlistNetworkId.length)
            root.finish(null, "无法获取播放清单续页")
    }

    ConfirmDialog {
        id: installConfirm
        objectName: "ytbLocalInstallDialog"
        dialogTitle: "安装本地备用解析组件"
        message: root.current && root.current.purpose === "merge"
            ? "此画质需要合并音视频。是否下载 FFmpeg（ImageIO 发行版），校验后保存到本插件的 bin 目录？下载使用所选 SP 代理，FFmpeg 只合并本地文件，不单独放行防火墙。"
            : root.current && root.current.purpose === "playlist"
              ? "获取播放清单需要 yt-dlp 和 QuickJS。是否下载并校验后保存到本插件的 bin 目录？只使用当前所选 SP 代理。"
            : root.current && root.current.purpose === "channel"
              ? "获取频道视频需要 yt-dlp 和 QuickJS。是否下载并校验后保存到本插件的 bin 目录？只使用当前所选 SP 代理。"
            : root.current && root.current.audioSelection
              ? "在线线路未提供所需语音信息。是否下载并校验 yt-dlp 和 QuickJS，检查音轨？只使用当前所选 SP 代理；有中文时优先中文，没有时使用原声。合并组件在下载前另行按需准备。"
            : "在线解析或远端下载线路不可用。是否下载 yt-dlp 和 QuickJS，校验后保存到本插件的 bin 目录？解析和下载使用所选 SP 代理；选择分离音视频画质时，再按需下载并校验 FFmpeg（ImageIO 发行版），只用于本地合并，不单独放行防火墙。"
        confirmText: "下载并安装"
        onConfirmed: {
            root.approved = true
            if (root.current)
                root.ensureComponents()
        }
        onCanceled: {
            root.declined = true
            root.finish(null, "已取消安装本地解析组件")
        }
    }

    Connections {
        target: root.spPlugin
        function onBackendFinished(requestId, method, response) {
            if (!root.current || requestId !== root.backendId)
                return
            const operation = root.backendMethod
            root.backendId = ""
            root.backendMethod = ""
            if (!response || !response.ok) {
                root.finish(null, String((response && response.error) || "后台处理失败"))
                return
            }
            const value = response.result || ({})
            if (operation === "local_components") {
                root.components = value.components || []
                root.componentIndex = 0
                if (root.components.length === 0) {
                    if (root.current.installedOnly === true)
                        root.finishUnavailable()
                    else
                        root.finish(null, "没有当前平台的解析组件")
                } else if (root.current.installedOnly === true) {
                    while (root.componentIndex < root.components.length
                           && root.installed(root.components[root.componentIndex]))
                        ++root.componentIndex
                    if (root.componentIndex < root.components.length)
                        root.finishUnavailable()
                    else
                        root.ensureComponents()
                } else {
                    root.ensureComponents()
                }
            } else if (operation === "local_resolve_request"
                       || operation === "channel_request"
                       || operation === "playlist_request") {
                root.current.processOperation = operation
                root.current.discoverUploads = value.discoverUploads === true
                root.processId = String(root.spPlugin.startProcess(value.process) || "")
                if (!root.processId.length)
                    root.finish(null, "无法启动本地解析进程")
            } else if (operation === "normalize_channel" && root.current.discoverUploads) {
                root.spPlugin.log("YTB normalize_channel discoverUploads uploadsId=" + String(value.uploadsId || "") + " label=" + String(value.label || ""))
                if (!value.uploadsId) {
                    root.finish(null, "未找到频道的全部上传列表")
                    return
                }
                root.current.channelLabel = value.label
                root.callBackend("channel_request", {input: root.current.input, route: root.current.route,
                    platform: root.platform, uploadsId: value.uploadsId,
                    maxItems: Math.max(0, Number(root.current.maxItems || 0))})
            } else if (operation === "normalize_local_resolve" || operation === "normalize_channel") {
                if (operation === "normalize_channel" && root.current.channelLabel)
                    value.label = root.current.channelLabel
                root.finish(value, "")
            } else if (operation === "normalize_playlist") {
                root.continuePlaylist(value.entries || value.inputs || [])
            } else if (operation === "normalize_playlist_watch") {
                const previous = root.current.playlistInputs || []
                const inputs = value.inputs || []
                let merged = []
                for (let start = 0; start < previous.length; ++start) {
                    if (String(previous[start]) !== String(inputs[0]))
                        continue
                    const overlap = previous.length - start
                    if (overlap > inputs.length)
                        continue
                    let matches = true
                    for (let i = 0; matches && i < overlap; ++i)
                        matches = String(previous[start + i]) === String(inputs[i])
                    if (matches) {
                        merged = previous.concat(inputs.slice(overlap))
                        break
                    }
                }
                if (!merged.length && Number(value.notices || 0) > 0
                        && previous.length === Number(value.total || 0)) {
                    let cursor = 0
                    for (let index = 0; index < previous.length && cursor < inputs.length; ++index) {
                        if (String(previous[index]) === String(inputs[cursor]))
                            ++cursor
                    }
                    if (cursor === inputs.length)
                        merged = previous
                }
                if (!merged.length || merged.length > Number(value.total || 0)
                        || (merged.length < Number(value.total || 0)
                            && merged.length <= previous.length)) {
                    root.spPlugin.log("YTB playlist continuation mismatch: previous=" + previous.length
                                      + " current=" + inputs.length + " total=" + Number(value.total || 0)
                                      + " merged=" + merged.length)
                    root.finish(null, "播放清单续页不完整或顺序发生变化，请重试")
                } else if (merged.length === Number(value.total || 0)) {
                    root.finish({"inputs": merged}, "")
                } else {
                    root.continuePlaylist(merged)
                }
            }
        }
        function onRequestFinished(requestId, response) {
            if (!root.current || requestId !== root.playlistNetworkId)
                return
            root.playlistNetworkId = ""
            if (!response || !response.ok) {
                root.finish(null, String((response && response.error) || "播放清单续页获取失败"))
                return
            }
            root.callBackend("normalize_playlist_watch", {"input": root.current.input,
                "body": String(response.body || "")})
        }
        function onProcessStarted(id, response) {
            if (id === root.processId && response && !response.ok)
                root.finish(null, String(response.error || "解析进程启动失败"))
        }
        function onProcessFinished(id, response) {
            if (!root.current || id !== root.processId)
                return
            root.processId = ""
            const value = response || ({})
            // stderr is bounded by the host; keep actionable extractor errors
            // without writing large signed media URLs or metadata to logs.
            const operation = String(root.current.processOperation || "")
            const stderrPreview = String(value.stderr || "").replace(/https?:\/\/\S+/g, "[URL]").trim().slice(-300)
            root.spPlugin.log("YTB process finished op=" + operation + " ok=" + (value.ok === true)
                              + " stdoutLen=" + String(value.stdout || "").length
                              + (value.error ? " err=" + String(value.error) : "")
                              + (stderrPreview ? " stderr=" + stderrPreview : ""))
            root.callBackend(operation === "channel_request" ? "normalize_channel"
                             : operation === "playlist_request" ? "normalize_playlist"
                             : "normalize_local_resolve", {
                "body": String(value.stdout || ""), "route": root.current.route,
                "discoverUploads": root.current.discoverUploads === true,
                "processOk": value.ok === true, "error": String(value.error || ""),
                "stderr": String(value.stderr || "")
            })
        }
        function onDownloadStarted(requestId, response) {
            if (!root.current || requestId !== root.downloadRequestId)
                return
            root.downloadRequestId = ""
            const rows = response && response.result ? response.result.rows || [] : []
            if (root.current.cancelled === true) {
                if (rows.length && rows[0].task_id)
                    root.spPlugin.controlDownload("remove", String(rows[0].task_id), true)
                root.finish(null, "已取消获取播放清单")
                return
            }
            if (!response || !response.ok || !rows.length || !rows[0].task_id) {
                root.finishComponentError(String((response && response.error) || "组件下载未返回任务"))
                return
            }
            root.downloadTaskId = String(rows[0].task_id)
            root.applyComponentDownload(rows[0])
        }
        function onDownloadProgress(task) {
            if (root.downloadTaskId.length && String(task.task_id || "") === root.downloadTaskId)
                root.applyComponentDownload(task)
        }
    }
    Component.onDestruction: root.cancel()
}
