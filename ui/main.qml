pragma ComponentBehavior: Bound

import QtQuick 2.15
import QtQuick.Controls 2.15
import SP.Plugin 1.0
import "AudioTrackSelection.js" as AudioSelection
import "CoverDownload.js" as CoverDownload
import "ChannelPresetData.js" as ChannelInput

PluginWorkspacePage {
    id: root

    toolbarHorizontalInset: 0
    toolbarUsesFloatingPlaceholder: false
    fitWindowToImplicitContent: false
    preserveWindowWidthOnImplicitHeightChange: true
    readonly property int fittedContentHeight: Math.max(PluginTheme.dp(480),
                                                        root.contentMargin * 2
                                                        + PluginTheme.controlHeight * 3
                                                        + root.sectionSpacing * 3
                                                        + root.listViewportHeight)
    minimumWindowContentHeight: Math.min(root.minimumPluginHeight,
                                         root.fittedContentHeight)
    preferredWindowContentHeight: root.fittedContentHeight

    property int currentTabIndex: 0
    property int queueRevision: 0
    property int queueBadgeCount: 0
    property int maxConcurrentDownloads: 3
    property int channelMaxVideos: 30
    property int channelRecentDays: 0
    property var downloadedVideoIds: ({})
    readonly property int downloadedRecordCount: Object.keys(root.downloadedVideoIds || ({})).length
    property string saveDirectoryPath: String(root.spPlugin.get("saveDirectory", "") || "")
    readonly property alias taskModelRef: taskModel

    readonly property var routeOptions: [
        {"label": "二级代理", "value": "second"},
        {"label": "一级代理", "value": "front"}
    ]
    property string routeValue: String(root.spPlugin.get("route", "second"))
    property bool unifiedProxy: root.spPlugin.get("unifiedProxy", true) !== false
    property int unifiedQualityHeight: 720
    readonly property var unifiedQualityOptions: [
        {"label": "统一画质", "height": 0},
        {"label": "2160p", "height": 2160}, {"label": "1440p", "height": 1440},
        {"label": "1080p", "height": 1080}, {"label": "720p", "height": 720},
        {"label": "480p", "height": 480}, {"label": "360p", "height": 360},
        {"label": "240p", "height": 240}, {"label": "144p", "height": 144}
    ]
    property string pendingDirectoryId: ""
    property string pendingPresetDirectoryId: ""
    property string pendingPresetFileId: ""
    property int nextTaskNumber: 0
    property string playlistRequestId: ""
    property string playlistRequestRoute: ""
    property int nextPlaylistRequest: 0
    property string playlistStatus: ""
    property string channelRequestId: ""
    property string channelRequestUrl: ""
    property string channelRequestRoute: ""
    property string channelStatus: ""
    property string channelErrorText: ""
    property var channelPresets: {
        const stored = spPlugin.get("channelPresets", [])
        const saved = []
        const count = stored && stored.length !== undefined ? Number(stored.length) : 0
        for (let i = 0; i < count; ++i) {
            const entry = stored[i]
            saved.push(entry && entry.kind === "group"
                       ? Object.assign({}, entry, {expanded: false}) : entry)
        }
        return saved
    }
    property var presetResolvedVideos: spPlugin.get("presetResolvedVideos", ({})) || ({})
    property string playlistPresetUrl: ""
    property string playlistSourceUrl: ""
    property bool channelPresetRefresh: false
    readonly property string currentPresetUrl: ChannelInput.presetUrl(root.parseInputLines())
    readonly property string channelInput: ChannelInput.canonicalUrl(root.parseInputLines())
    property var backendRequests: ({})
    property var networkRequests: ({})
    property var downloadRequests: ({})
    property var downloadTaskOwners: ({})
    property var controlRequests: ({})
    property var resolveQueue: []
    property int activeResolveCount: 0
    readonly property int maximumConcurrentResolves: 4
    property int resolvingCount: 0
    property int channelResolvingCount: 0
    property int playlistResolvingCount: 0
    readonly property bool channelParsing: channelRequestId.length > 0 || channelResolvingCount > 0
    readonly property bool playlistParsing: playlistRequestId.length > 0 || playlistResolvingCount > 0
    property int preparingCount: 0
    property int activeDownloadCount: 0
    property int waitingCertificateCount: 0
    property int pausedDownloadCount: 0
    property int readyTaskCount: 0
    property int completedTaskCount: 0
    property int selectedTaskCount: 0
    property int selectedDownloadableCount: 0
    readonly property int preparationStallTimeoutMs: 60000
    readonly property int preparationMaximumRequestFailures: 3
    readonly property int taskSpacing: PluginTheme.dp(8)
    property bool batchMode: false
    readonly property bool showPerTaskRoute: !root.unifiedProxy
    readonly property int taskCardHeight: PluginTheme.dp(78)
                                          + PluginTheme.controlHeight
                                          + PluginTheme.dp(4)
                                          + PluginTheme.dp(8)
    property int visibleTaskRows: 4
    readonly property int listViewportHeight: root.visibleTaskRows
                                              * root.taskCardHeight
                                              + (root.visibleTaskRows - 1)
                                              * root.taskSpacing

    ListModel {
        id: taskModel
        dynamicRoles: true
    }

    ChannelPresetStore {
        id: presetStore
        entries: root.channelPresets
        commit: root.saveChannelPresets
    }

    LocalResolverController {
        id: localResolver
        spPlugin: root.spPlugin
        dialogParent: root
        onStatusChanged: function(taskId, message) {
            if (taskId === root.channelRequestId && taskId.length) {
                root.channelStatus = message
                root.statusText = message
            } else if (taskId === root.playlistRequestId && taskId.length) {
                root.playlistStatus = message
                root.statusText = message
            }
            else {
                const task = root.taskSnapshot(root.taskIndex(taskId))
                root.patchTask(taskId, {"statusText": root.fetchingCachedAddress(task)
                    ? "获取下载地址 · " + message : message})
            }
        }
        onChannelFinished: function(taskId, result, message) {
            if (taskId !== root.channelRequestId || !taskId.length)
                return
            root.channelRequestId = ""
            root.channelStatus = ""
            root.finishChannel(result, message)
        }
        onPlaylistFinished: function(taskId, inputs, message) {
            if (taskId !== root.playlistRequestId || !taskId.length)
                return
            const route = root.playlistRequestRoute
            const presetUrl = root.playlistPresetUrl
            const sourceUrl = root.playlistSourceUrl
            root.playlistRequestId = ""
            root.playlistRequestRoute = ""
            root.playlistStatus = ""
            root.playlistPresetUrl = ""
            root.playlistSourceUrl = ""
            if (message.length) {
                root.statusText = "获取播放清单失败：" + message
            } else if (!inputs.length) {
                root.statusText = "播放清单没有可获取的视频"
            } else {
                if (presetUrl.length) {
                    const rows = inputs.map(input => ({videoId: root.inputIdentity(input).slice(6), title: ""}))
                    root.savePresetRows(presetUrl, rows, "")
                    root.refreshPresetVideos(rows, route, "playlist", sourceUrl)
                } else {
                    root.replaceIdleListResults(sourceUrl, inputs)
                    root.enqueueInputs(inputs, route, false, "playlist", sourceUrl)
                }
            }
        }
        onResolved: function(taskId, result) {
            root.acceptResolveResult(taskId, result)
        }
        onFailed: function(taskId, message) {
            root.failAction(taskId, "local_resolve", message)
        }
        onUnavailable: function(taskId) {
            root.beginRemoteResolveTask(taskId)
        }
        onDownloadReady: function(taskId, plan) {
            const index = root.taskIndex(taskId)
            if (index >= 0) {
                const paused = taskModel.get(index).videoPauseRequested === true
                localMedia.begin(taskId, plan)
                if (paused)
                    localMedia.control(taskId, "pause")
            }
        }
        onDownloadFailed: function(taskId, message) {
            root.patchTask(taskId, {"videoTaskStatus": "error", "statusText": message})
            root.spPlugin.log("YTB 本地下载组件准备失败: " + message)
        }
    }

    LocalMediaDownload {
        id: localMedia
        spPlugin: root.spPlugin
        formatBytes: root.formatBytes
        onTaskUpdated: function(taskId, patch) { root.patchTask(taskId, patch) }
        onDownloadSourceExpired: function(taskId, reason) {
            root.beginLocalDownloadRefresh(taskId, reason)
        }
    }

    function routeIndex(value) {
        const target = String(value || "second")
        for (let index = 0; index < root.routeOptions.length; ++index) {
            if (String(root.routeOptions[index].value || "") === target)
                return index
        }
        return 0
    }

    function selectedToolbarRoute() {
        return String(root.routeValue || "second") === "front" ? "front" : "second"
    }

    function taskIndex(taskId) {
        const target = String(taskId || "")
        for (let index = 0; index < taskModel.count; ++index) {
            if (String(taskModel.get(index).taskUid || "") === target)
                return index
        }
        return -1
    }

    function taskSnapshot(index) {
        return index >= 0 && index < taskModel.count ? taskModel.get(index) : null
    }

    function taskCount() {
        return taskModel.count
    }

    function firstTaskId() {
        return taskModel.count > 0 ? String(taskModel.get(0).taskUid || "") : ""
    }

    function patchTask(taskId, values) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return false
        const patch = values || ({})
        const keys = Object.keys(patch)
        for (let keyIndex = 0; keyIndex < keys.length; ++keyIndex)
            taskModel.setProperty(index, keys[keyIndex], patch[keys[keyIndex]])
        root.recomputeTaskSummary()
        return true
    }

    function taskRows(task, role) {
        const value = task && task[role] !== undefined ? task[role] : []
        return value && value.length !== undefined ? value : []
    }

    function selectedTaskOption(task, rowsRole, indexRole) {
        const rows = root.taskRows(task, rowsRole)
        if (rows.length <= 0)
            return ({})
        const index = Math.max(0, Math.min(rows.length - 1,
                                           Number(task[indexRole] || 0)))
        return rows[index] || ({})
    }

    function taskDownloadActive(status) {
        const value = String(status || "")
        return root.taskDownloadPausable(value)
               || value === "waiting_certificate_confirmation"
    }

    function taskDownloadPausable(status) {
        const value = String(status || "")
        return value === "queued" || value === "downloading"
               || value === "submitting"
    }

    function taskFullyCompleted(task) {
        const subtitle = root.selectedTaskOption(task, "subtitleRows", "subtitleIndex")
        const subtitleStatus = String(task.subtitleTaskStatus || "")
        return String(task.videoTaskStatus || "") === "completed"
                && (subtitleStatus === "completed" || (!String(subtitle.key || "").length && !subtitleStatus.length))
    }

    function fetchingCachedAddress(task) {
        return !!task && task.cachedResolution === true && task.resolving === true
                && task.downloadAfterResolve === true
    }

    function recomputeTaskSummary() {
        let resolving = 0
        let channelResolving = 0
        let playlistResolving = 0
        let fetchingAddresses = 0
        let preparing = 0
        let active = 0
        let waitingCertificate = 0
        let paused = 0
        let ready = 0
        let completed = 0
        let selected = 0
        let selectedDownloadable = 0
        let queueBadge = 0
        let polling = false
        for (let index = 0; index < taskModel.count; ++index) {
            const task = taskModel.get(index)
            if (task.inQueue === true) {
                const qCat = root.queueItemCategory(task)
                if (qCat === "active" || qCat === "paused")
                    ++queueBadge
            }
            if (task.downloadSelected) {
                ++selected
                if (root.canStartSelected(task))
                    ++selectedDownloadable
            }
            if (task.resolving === true) {
                ++resolving
                if (task.resolveBatch === "channel") ++channelResolving
                if (task.resolveBatch === "playlist") ++playlistResolving
            }
            if (root.fetchingCachedAddress(task))
                ++fetchingAddresses
            if (task.preparing === true)
                ++preparing
            if (String(task.serverSessionId || "").length > 0
                    && task.preparing === true)
                polling = true
            const videoStatus = String(task.videoTaskStatus || "")
            const subtitleStatus = String(task.subtitleTaskStatus || "")
            if (root.taskDownloadPausable(videoStatus))
                ++active
            if (root.taskDownloadPausable(subtitleStatus))
                ++active
            if (videoStatus === "waiting_certificate_confirmation")
                ++waitingCertificate
            if (subtitleStatus === "waiting_certificate_confirmation")
                ++waitingCertificate
            if (videoStatus === "paused")
                ++paused
            if (subtitleStatus === "paused")
                ++paused
            const qualities = root.taskRows(task, "qualityRows")
            if (qualities.length > 0)
                ++ready
            if (root.taskFullyCompleted(task)) {
                ++completed
                root.recordVideoDownloaded(task)
            }
        }
        root.resolvingCount = resolving
        root.channelResolvingCount = channelResolving
        root.playlistResolvingCount = playlistResolving
        root.preparingCount = preparing
        root.activeDownloadCount = active
        root.waitingCertificateCount = waitingCertificate
        root.pausedDownloadCount = paused
        root.readyTaskCount = ready
        root.completedTaskCount = completed
        root.selectedTaskCount = selected
        root.selectedDownloadableCount = selectedDownloadable
        root.queueBadgeCount = queueBadge
        ++root.queueRevision
        Qt.callLater(root.pumpDownloadQueue)
        if (root.playlistRequestId.length)
            root.statusText = root.playlistStatus
        else if (root.channelRequestId.length)
            root.statusText = root.channelStatus
        else if (fetchingAddresses > 0) {
            root.statusText = "正在获取 " + fetchingAddresses + " 个视频的下载地址"
            if (resolving > fetchingAddresses)
                root.statusText += "，解析中 " + (resolving - fetchingAddresses) + " 个"
        } else if (resolving > 0)
            root.statusText = "正在解析 " + resolving + " 个视频"
        else if (preparing > 0)
            root.statusText = "正在准备 " + preparing + " 个视频"
        else if (active > 0)
            root.statusText = "正在下载 " + active + " 个文件"
        else if (waitingCertificate > 0)
            root.statusText = "等待确认下载服务证书"
        else if (paused > 0)
            root.statusText = "已暂停 " + paused + " 个下载"
        else if (taskModel.count > 0 && completed === ready && ready > 0)
            root.statusText = "全部下载完成"
        else if (taskModel.count > 0 && ready === taskModel.count)
            root.statusText = taskModel.count > 1
                    ? "已解析 " + taskModel.count + " 个视频" : "解析完成"
        else if (taskModel.count > 0 && resolving <= 0)
            root.statusText = "部分视频未能解析"
        if (polling)
            progressScheduler.start()
        else
            progressScheduler.stop()
    }

    function batchBusy() {
        return root.resolvingCount > 0 || root.preparingCount > 0
                || root.activeDownloadCount > 0
                || root.waitingCertificateCount > 0
                || root.pausedDownloadCount > 0
    }

    function batchActionText() {
        if (root.preparingCount > 0)
            return "取消准备"
        if (root.activeDownloadCount > 0)
            return "暂停下载"
        if (root.waitingCertificateCount > 0)
            return "等待确认"
        if (root.pausedDownloadCount > 0)
            return "继续下载"
        if (root.readyTaskCount > 0
                && root.completedTaskCount === root.readyTaskCount)
            return "下载完成"
        return "开始下载"
    }

    function batchCountText() {
        const total = taskModel.count
        if (total <= 0)
            return ""
        if (root.activeDownloadCount > 0)
            return "正在下载：" + root.completedTaskCount + "/" + total + "个"
        if (root.preparingCount > 0)
            return "正在准备：" + root.completedTaskCount + "/" + total + "个"
        if (root.pausedDownloadCount > 0)
            return "已暂停：" + root.completedTaskCount + "/" + total + "个"
        if (root.completedTaskCount === total)
            return "已下载：" + total + "个"
        return "已解析：" + root.readyTaskCount
                + (root.readyTaskCount === total ? "个" : "/" + total + "个")
    }

    function operationFamily(kind) {
        const value = String(kind || "")
        if (value.indexOf("resolve") >= 0)
            return "resolve"
        if (value.indexOf("prepare") >= 0)
            return "prepare"
        if (value.indexOf("progress") >= 0)
            return "progress"
        return value
    }

    function runWorker(taskId, kind, method, params) {
        const requestId = String(root.spPlugin.call(
                                     method, params || ({}), 30000) || "")
        if (requestId.length > 0) {
            const pending = Object.assign({}, root.backendRequests)
            pending[requestId] = {"taskId": taskId, "kind": kind}
            root.backendRequests = pending
        }
        return requestId
    }

    function startNetwork(taskId, kind, options) {
        const requestId = String(root.spPlugin.request(options || ({})) || "")
        if (requestId.length > 0) {
            const pending = Object.assign({}, root.networkRequests)
            pending[requestId] = {"taskId": taskId, "kind": kind}
            root.networkRequests = pending
        }
        return requestId
    }

    function startDownload(taskId, kind, options) {
        const values = Object.assign({}, options || ({}))
        values.kind = String(values.kind || kind || "file")
        values.showProgressToast = false
        const requestId = String(root.spPlugin.download(values) || "")
        if (!requestId.length) {
            root.failAction(taskId, kind + "_download", "无法创建下载任务")
            return ""
        }
        const pending = Object.assign({}, root.downloadRequests)
        pending[requestId] = {"taskId": taskId, "kind": kind}
        root.downloadRequests = pending
        if (kind === "video") {
            root.patchTask(taskId, {
                "videoTaskId": "",
                "videoTaskStatus": "submitting",
                "statusText": "正在提交视频下载",
                "progressValue": 50
            })
        } else if (kind === "subtitle") {
            root.patchTask(taskId, {
                "subtitleTaskId": "",
                "subtitleTaskStatus": "submitting"
            })
        }
        return requestId
    }

    function firstRow(rows) {
        return rows && rows.length !== undefined && rows.length > 0
                ? (rows[0] || ({})) : ({})
    }

    function formatBytes(value) {
        let size = Math.max(0, Number(value || 0))
        const units = ["B", "KB", "MB", "GB"]
        let unit = 0
        while (size >= 1024 && unit < units.length - 1) {
            size /= 1024
            ++unit
        }
        return (unit === 0 ? Math.round(size)
                           : size.toFixed(size >= 100 ? 0 : 1))
                + " " + units[unit]
    }

    function fileUrl(path) {
        const normalized = String(path || "").replace(/\\/g, "/")
        return encodeURI(/^[A-Za-z]:\//.test(normalized)
                         ? "file:///" + normalized : "file://" + normalized)
    }

    function parseInputLines() {
        const lines = String(resolvePanel ? resolvePanel.urlText : "").replace(/\r/g, "").split("\n")
        const result = []
        for (let index = 0; index < lines.length; ++index) {
            const value = String(lines[index] || "").trim()
            if (value.length > 0)
                result.push(value)
        }
        return result
    }

    function playlistInput() {
        const inputs = root.parseInputLines()
        if (inputs.length !== 1)
            return ""
        const match = inputs[0].match(/^https?:\/\/(?:www\.|m\.)?(?:youtube\.com|youtu\.be)\/[^?#\s]*\?([^#\s]*)(?:#[^\s]*)?$/i)
        if (!match)
            return ""
        const values = match[1].split("&").filter(function(part) { return part.indexOf("list=") === 0 })
        return values.length === 1 && /^list=[A-Za-z0-9_-]+$/.test(values[0]) ? inputs[0] : ""
    }

    function togglePlaylist() {
        if (root.playlistRequestId.length) {
            root.cancelListRequest("playlist")
            root.statusText = "已取消获取播放清单"
            return
        }
        if (root.playlistResolvingCount) {
            root.stopBatchResolution("playlist")
            return
        }
        root.openPlaylist()
    }

    function openPlaylist() {
        const input = root.playlistInput()
        if (!input.length)
            return
        root.channelErrorText = ""
        const sourceUrl = root.currentPresetUrl
        const presetRoute = presetStore.effectiveRoute(sourceUrl)
        const route = (presetRoute === "front" || presetRoute === "second")
                ? presetRoute : root.selectedToolbarRoute()
        if (root.playlistRequestId.length && root.playlistSourceUrl === sourceUrl)
            return
        root.cancelListRequest("playlist")
        root.cancelListRequest("channel")
        const preset = root.channelPresets.find(row => row.url === sourceUrl)
        if (preset && preset.rows && preset.rows.length)
            root.mergeChannelVideos(preset.rows, route, sourceUrl)
        if (!root.spPlugin.checkProxy(route, "获取播放清单"))
            return
        root.playlistRequestId = "playlist-" + (++root.nextPlaylistRequest)
        root.playlistRequestRoute = route
        root.playlistPresetUrl = preset ? preset.url : ""
        root.playlistSourceUrl = sourceUrl
        localResolver.beginPlaylist(root.playlistRequestId, input, route)
    }

    function inputIdentity(input) {
        const value = String(input || "").trim()
        const match = value.match(/(?:youtube\.com\/shorts\/|youtu\.be\/|youtube\.com\/watch\?[^#]*\bv=)([A-Za-z0-9_-]{11})(?:[&#?]|$)/i)
        if (match)
            return "video:" + match[1]
        return /^[A-Za-z0-9_-]{11}$/.test(value) ? "video:" + value : "input:" + value
    }

    function initialTaskValues(taskId, input, route) {
        return {
            "taskUid": taskId,
            "inputText": String(input || ""),
            "routeValue": String(route || "second"),
            "downloadSelected": true,
            "channelPreview": false,
            "presetVideo": false,
            "listSourceUrl": "",
            "cachedResolution": false,
            "info": ({}),
            "qualityRows": [],
            "qualityIndex": 0,
            "subtitleRows": [],
            "subtitleIndex": 0,
            "coverSource": "",
            "coverLoadFailed": false,
            "coverDownloadPlan": ({}),
            "coverPending": false,
            "coverTaskId": "",
            "coverDownloadRoute": "",
            "resolving": true,
            "resolveBatch": "",
            "resolveStarted": false,
            "localResolveAttempted": false,
            "localDownloadFallbackAttempted": false,
            "localDownloadFallbackPending": false,
            "localAudioProbePending": false,
            "localFallbackAudioLanguage": "",
            "localDownloadRefreshPending": false,
            "localDownloadRefreshAttempts": 0,
            "localDownloadNeedsRefresh": false,
            "localFallbackQualityWidth": 0,
            "localFallbackQualityHeight": 0,
            "localFallbackQualityLabel": "",
            "localFallbackQualityExtension": "",
            "preparing": false,
            "progressPending": false,
            "downloadAfterPrepare": false,
            "downloadAfterResolve": false,
            "preparedDownload": ({}),
            "preparedQualityId": "",
            "serverSessionId": "",
            "preparationLastAdvanceAt": 0,
            "preparationProgressSignature": "",
            "preparationStage": "",
            "preparationCompletedBytes": 0,
            "preparationTotalBytes": 0,
            "preparationRequestFailures": 0,
            "videoTaskId": "",
            "videoTaskStatus": "",
            "videoPauseRequested": false,
            "subtitleTaskId": "",
            "subtitleTaskStatus": "",
            "subtitlePauseRequested": false,
            "statusText": "等待解析（排队中）",
            "progressValue": 0,
            "inQueue": false,
            "queuedWaiting": false
        }
    }

    function appendTask(input, route) {
        ++root.nextTaskNumber
        const taskId = "video-" + root.nextTaskNumber + "-" + Date.now()
        taskModel.append(root.initialTaskValues(taskId, input, route))
        return taskId
    }

    function resetFailedTaskForResolve(taskId, route, downloadAfterResolve) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return false
        const input = String(taskModel.get(index).inputText || "")
        const values = root.initialTaskValues(taskId, input, route)
        values.downloadSelected = taskModel.get(index).downloadSelected === true
        values.presetVideo = taskModel.get(index).presetVideo === true
        values.listSourceUrl = String(taskModel.get(index).listSourceUrl || "")
        values.downloadAfterResolve = downloadAfterResolve === true
        if (taskModel.get(index).channelPreview)
            values.info = taskModel.get(index).info
        const keys = Object.keys(values)
        for (let keyIndex = 0; keyIndex < keys.length; ++keyIndex)
            taskModel.setProperty(index, keys[keyIndex], values[keys[keyIndex]])
        root.recomputeTaskSummary()
        return true
    }

    function cancelPendingRequests() {
        root.channelRequestId = ""
        root.playlistRequestId = ""
        root.playlistRequestRoute = ""
        root.playlistStatus = ""
        localResolver.cancel()
        localMedia.cancel()
        const networkIds = Object.keys(root.networkRequests)
        for (let index = 0; index < networkIds.length; ++index)
            root.spPlugin.cancelRequest(networkIds[index])
        const backendIds = Object.keys(root.backendRequests)
        for (let backendIndex = 0; backendIndex < backendIds.length; ++backendIndex)
            root.spPlugin.cancel(backendIds[backendIndex])
        root.networkRequests = ({})
        root.backendRequests = ({})
        root.resolveQueue = []
        root.activeResolveCount = 0
    }

    function beginResolveTask(taskId) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return false
        const task = taskModel.get(index)
        root.patchTask(taskId, {
            "resolveStarted": true,
            "statusText": "正在解析视频"
        })
        ++root.activeResolveCount
        return root.beginRemoteResolveTask(taskId)
    }

    function beginRemoteResolveTask(taskId) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return false
        const task = taskModel.get(index)
        root.patchTask(taskId, {"statusText": root.fetchingCachedAddress(task)
            ? "正在获取有效下载地址" : "正在通过在线线路解析视频"})
        if (!root.runWorker(taskId, "resolve_request", "resolve_request", {
                                "input": String(task.inputText || ""),
                                "route": String(task.routeValue || "second")
                            })) {
            root.failAction(taskId, "resolve_request", "无法提交在线解析请求")
            return false
        }
        return true
    }

    function pumpResolveQueue() {
        let queue = root.resolveQueue.slice()
        while (queue.length > 0
               && root.activeResolveCount < root.maximumConcurrentResolves) {
            const taskId = String(queue.shift() || "")
            root.resolveQueue = queue.slice()
            root.beginResolveTask(taskId)
            queue = root.resolveQueue.slice()
        }
        root.resolveQueue = queue
    }

    function parseVideo() {
        root.channelErrorText = ""
        if (root.channelParsing) {
            root.cancelListRequest("channel")
            root.stopBatchResolution("channel")
            return
        }
        if (root.channelInput.length) {
            root.openChannel(root.channelInput, root.channelPresets.some(row => row.url === root.channelInput))
            return
        }
        const inputs = root.parseInputLines()
        if (inputs.length <= 0) {
            root.statusText = "请粘贴 YouTube 视频链接或视频 ID"
            return
        }
        root.channelErrorText = ""
        const presetRoute = inputs.length === 1 ? presetStore.effectiveRoute(inputs[0]) : ""
        const route = (presetRoute === "front" || presetRoute === "second")
                ? presetRoute : root.selectedToolbarRoute()
        if (!root.spPlugin.checkProxy(route, "解析视频"))
            return
        root.enqueueInputs(inputs, route)
    }

    function cancelListRequest(batch) {
        const request = batch === "channel" ? root.channelRequestId : root.playlistRequestId
        if (!request.length)
            return
        if (batch === "channel") {
            root.channelRequestId = ""
            root.channelStatus = ""
        } else {
            root.playlistRequestId = ""
            root.playlistRequestRoute = ""
            root.playlistStatus = ""
            root.playlistPresetUrl = ""
            root.playlistSourceUrl = ""
        }
        localResolver.cancelPlaylist(request)
    }

    function stopBatchResolution(batch) {
        const stopped = new Set()
        for (let index = 0; index < taskModel.count; ++index) {
            const task = taskModel.get(index)
            if (!task.resolving || task.resolveBatch !== batch)
                continue
            stopped.add(String(task.taskUid))
            if (task.resolveStarted)
                root.activeResolveCount = Math.max(0, root.activeResolveCount - 1)
            taskModel.set(index, {resolving: false, resolveStarted: false, resolveBatch: "",
                                  downloadAfterResolve: false, statusText: "已停止解析"})
        }
        root.resolveQueue = root.resolveQueue.filter(id => !stopped.has(id))
        for (const id of stopped) {
            root.cancelTaskPreparationRequests(id, true)
            localResolver.cancelPlaylist(id)
        }
        root.recomputeTaskSummary()
        root.pumpResolveQueue()
        root.statusText = "已停止解析"
    }

    function saveChannelPresets(rows) {
        if (!root.spPlugin.set("channelPresets", rows))
            return false
        root.channelPresets = rows
        return true
    }


    function setTaskSelection(index, selected) {
        if (index < 0) {
            for (let row = 0; row < taskModel.count; ++row)
                taskModel.setProperty(row, "downloadSelected", selected)
        } else if (index < taskModel.count) {
            taskModel.setProperty(index, "downloadSelected", selected)
        }
        root.recomputeTaskSummary()
    }

    function extractVideoId(text) {
        const value = String(text || "").trim()
        let m = value.match(/[?&]v=([A-Za-z0-9_-]{11})(?:[&#]|$)/)
        if (m) return m[1]
        m = value.match(/youtube\.com\/shorts\/([A-Za-z0-9_-]{11})(?:[/?#]|$)/i)
        if (m) return m[1]
        m = value.match(/youtu\.be\/([A-Za-z0-9_-]{11})(?:[/?#]|$)/i)
        if (m) return m[1]
        return /^[A-Za-z0-9_-]{11}$/.test(value) ? value : ""
    }

    function recordVideoDownloaded(task) {
        if (!task)
            return
        const info = task.info || ({})
        const vid = root.extractVideoId(info.id || task.inputText || "")
        if (!vid || (root.downloadedVideoIds && root.downloadedVideoIds[vid] !== undefined))
            return
        const next = Object.assign({}, root.downloadedVideoIds || ({}))
        next[vid] = Date.now()
        const keys = Object.keys(next)
        if (keys.length > 5000) {
            keys.sort(function(a, b) { return Number(next[a] || 0) - Number(next[b] || 0) })
            for (let i = 0; i < keys.length - 5000; ++i)
                delete next[keys[i]]
        }
        root.downloadedVideoIds = next
        root.spPlugin.set("downloadedVideoIds", next)
    }

    function isWithinRecentDays(uploadDateStr, days) {
        if (!days || days <= 0)
            return true
        const raw = String(uploadDateStr || "").trim()
        if (!/^\d{8}$/.test(raw))
            return true
        const y = Number(raw.slice(0, 4))
        const m = Number(raw.slice(4, 6)) - 1
        const d = Number(raw.slice(6, 8))
        const uploaded = new Date(y, m, d).getTime()
        const cutoff = Date.now() - days * 86400000
        return uploaded >= cutoff
    }

    function filterChannelRows(rows) {
        let list = []
        const count = rows && rows.length !== undefined ? Number(rows.length) : 0
        for (let i = 0; i < count; ++i)
            list.push(rows[i])
        if (root.channelMaxVideos > 0 && list.length > root.channelMaxVideos)
            list = list.slice(0, root.channelMaxVideos)
        if (root.channelRecentDays > 0) {
            const known = root.downloadedVideoIds || ({})
            list = list.filter(function(row) {
                const vid = String((row && row.videoId) || "")
                if (vid && known[vid] !== undefined)
                    return false
                if (row && row.uploadDate && !root.isWithinRecentDays(row.uploadDate, root.channelRecentDays))
                    return false
                return true
            })
        }
        return list
    }

    function openChannel(url, refreshPreset) {
        if (root.channelRequestId.length && root.channelRequestUrl === url)
            return
        root.cancelListRequest("channel")
        root.cancelListRequest("playlist")
        root.channelErrorText = ""
        const presetRoute = presetStore.effectiveRoute(url)
        const route = (presetRoute === "front" || presetRoute === "second")
                ? presetRoute : root.selectedToolbarRoute()
        const preset = root.channelPresets.find(row => row.url === url)
        if (preset && preset.rows && preset.rows.length) {
            const filteredCached = root.filterChannelRows(preset.rows)
            if (filteredCached.length)
                root.mergeChannelVideos(filteredCached, route, url)
        }
        if (!root.spPlugin.checkProxy(route, "获取频道视频")) {
            root.statusText = "所选代理不可用，已保留缓存"
            return
        }
        root.channelRequestUrl = url
        root.channelRequestRoute = route
        root.channelPresetRefresh = refreshPreset === true
        root.channelRequestId = "channel-" + (++root.nextPlaylistRequest)
        root.spPlugin.log("YTB openChannel id=" + root.channelRequestId + " url=" + url
                          + " route=" + route + " maxVideos=" + root.channelMaxVideos
                          + " recentDays=" + root.channelRecentDays)
        localResolver.beginPlaylist(root.channelRequestId, url, route, true, root.channelMaxVideos)
    }

    function finishChannel(result, error) {
        if (error.length) {
            root.spPlugin.log("YTB finishChannel failed route=" + root.channelRequestRoute + " error=" + error)
            root.channelErrorText = "获取频道失败：" + error
                    + (root.channelRequestRoute === "second"
                       ? "\n提示：当前使用「二级代理」，若二级代理未连通或被拦截，请到「设置」切换为「一级代理」后重试。" : "")
            root.statusText = "获取频道失败：" + error
            return
        }
        const url = root.channelRequestUrl
        const allRows = result.rows || []
        const saved = root.savePresetRows(url, allRows, result.label)
        const rows = root.filterChannelRows(allRows)
        root.spPlugin.log("YTB finishChannel ok allRows=" + allRows.length
                          + " filteredRows=" + rows.length
                          + " refresh=" + root.channelPresetRefresh
                          + " saved=" + saved)
        if (allRows.length > 0 && rows.length === 0 && root.channelRecentDays > 0) {
            root.channelErrorText = "频道最新 " + allRows.length + " 个视频均已下载或超出最近 " + root.channelRecentDays + " 天筛选范围"
        } else {
            root.channelErrorText = ""
        }
        if (root.channelRecentDays > 0 && rows.length < allRows.length)
            root.statusText = "已按最近 " + root.channelRecentDays + " 天内未下载筛选出 " + rows.length + " 个视频"
        if (root.channelPresetRefresh) {
            if (rows.length > 0)
                root.refreshPresetVideos(rows, root.channelRequestRoute, "channel", url)
            if (!saved)
                root.statusText = "无法保存频道预设"
        } else {
            const status = root.statusText
            if (rows.length > 0)
                root.mergeChannelVideos(rows, root.channelRequestRoute, url)
            root.statusText = saved ? status : "无法保存频道预设"
        }
    }

    function savePresetRows(url, rows, label) {
        const presets = root.channelPresets.slice()
        const index = presets.findIndex(row => row.url === url)
        const known = new Set(index < 0 ? [] : (presets[index].rows || []).map(row => row.videoId))
        const added = rows.filter(row => !known.has(row.videoId)).length
        const previous = index < 0 ? {} : presets[index]
        const preset = Object.assign({}, previous, {url: url, label: label || previous.label || url.split("/").pop(), rows: rows})
        if (index < 0)
            presets.push(preset)
        else
            presets[index] = preset
        const saved = root.saveChannelPresets(presets)
        root.statusText = added ? "新获取 " + added + " 个视频" : "没有新视频"
        return saved
    }

    function refreshPresetVideos(rows, route, batch, sourceUrl) {
        root.mergeChannelVideos(rows, route, sourceUrl)
        root.enqueueInputs(rows.map(row => "https://www.youtube.com/watch?v=" + row.videoId), route, true, batch, sourceUrl)
    }

    function cachedPresetResolution(key) {
        const entry = root.presetResolvedVideos[key]
        return entry && entry.info && entry.qualityRows && entry.qualityRows.length ? entry : null
    }

    function rememberPresetResolution(task, cover) {
        if (!task.presetVideo)
            return
        const key = root.inputIdentity(task.inputText)
        const snapshot = ChannelInput.resolutionSnapshot(task, cover)
        if (JSON.stringify(root.presetResolvedVideos[key]) === JSON.stringify(snapshot))
            return
        const updated = Object.assign({}, root.presetResolvedVideos)
        updated[key] = snapshot
        root.presetResolvedVideos = updated
        if (!root.spPlugin.set("presetResolvedVideos", updated))
            root.statusText = "无法保存预设解析记录"
    }

    function replaceIdleListResults(sourceUrl, inputs) {
        if (!sourceUrl)
            return
        const incoming = new Set(inputs.map(root.inputIdentity))
        for (let index = taskModel.count - 1; index >= 0; --index) {
            const task = taskModel.get(index)
            if (!task.listSourceUrl || task.listSourceUrl === sourceUrl)
                continue
            if (incoming.has(root.inputIdentity(task.inputText))) {
                taskModel.setProperty(index, "listSourceUrl", sourceUrl)
                continue
            }
            const downloading = task.preparing || task.downloadAfterResolve || task.localDownloadFallbackPending
                    || root.taskDownloadActive(task.videoTaskStatus) || root.taskDownloadActive(task.subtitleTaskStatus)
                    || task.videoTaskStatus === "paused" || task.subtitleTaskStatus === "paused"
            if (!downloading)
                root.removeTask(String(task.taskUid), index, true)
        }
    }

    function mergeChannelVideos(rows, route, sourceUrl) {
        root.replaceIdleListResults(sourceUrl, rows.map(row => row.videoId))
        ChannelInput.mergeVideos(taskModel, rows, route, root.inputIdentity, function(input, taskRoute, title) {
            const id = "video-" + (++root.nextTaskNumber) + "-" + Date.now()
            const task = root.initialTaskValues(id, input, taskRoute)
            task.channelPreview = true
            task.downloadSelected = false
            task.resolving = false
            task.presetVideo = true
            task.listSourceUrl = sourceUrl || ""
            task.info = {title: title}
            task.statusText = "待选择下载"
            const cached = root.cachedPresetResolution(root.inputIdentity(input))
            if (cached) {
                Object.assign(task, cached)
                task.channelPreview = false
                task.cachedResolution = true
                task.statusText = "已解析，待选择下载"
                if (root.unifiedQualityHeight > 0)
                    task.qualityIndex = root.unifiedQualityIndex(task.qualityRows, root.unifiedQualityHeight, task.qualityIndex)
            }
            return task
        })
        root.batchMode = taskModel.count > 1
        root.visibleTaskRows = Math.max(1, Math.min(4, taskModel.count))
        root.recomputeTaskSummary()
        root.pumpResolveQueue()
    }

    function enqueueInputs(inputs, route, presetOnly, batch, sourceUrl) {
        const existing = Object.create(null)
        for (let existingIndex = 0; existingIndex < taskModel.count; ++existingIndex) {
            const task = taskModel.get(existingIndex)
            const input = String(task.inputText || "").trim()
            const key = root.inputIdentity(input)
            if (input.length > 0 && existing[key] === undefined)
                existing[key] = {"id": String(task.taskUid || ""), "index": existingIndex}
        }
        const seen = Object.create(null)
        const queue = root.resolveQueue.slice()
        let added = 0
        for (let index = 0; index < inputs.length; ++index) {
            const key = root.inputIdentity(inputs[index])
            if (seen[key] === true)
                continue
            seen[key] = true
            const found = existing[key]
            const existingId = found ? found.id : ""
            const existingIndex = found ? found.index : -1
            const existingTask = root.taskSnapshot(existingIndex)
            if (presetOnly && root.cachedPresetResolution(key) && existingTask && existingTask.cachedResolution)
                continue
            if (existingTask && (existingTask.resolving === true
                    || root.taskRows(existingTask, "qualityRows").length > 0)) {
                if (presetOnly) {
                    taskModel.setProperty(existingIndex, "presetVideo", true)
                    if (root.taskRows(existingTask, "qualityRows").length > 0)
                        root.rememberPresetResolution(existingTask, existingTask.coverDownloadPlan)
                }
                continue
            }
            const taskId = existingTask
                    ? existingId : root.appendTask(inputs[index], route)
            if (existingTask)
                root.resetFailedTaskForResolve(taskId, route)
            else if (sourceUrl)
                taskModel.setProperty(taskModel.count - 1, "listSourceUrl", sourceUrl)
            if (presetOnly)
                taskModel.setProperty(root.taskIndex(taskId), "presetVideo", true)
            if (batch)
                taskModel.setProperty(root.taskIndex(taskId), "resolveBatch", batch)
            queue.push(taskId)
            ++added
        }
        if (added <= 0) {
            root.batchMode = taskModel.count > 1
            root.visibleTaskRows = Math.max(1, Math.min(4, taskModel.count))
            root.recomputeTaskSummary()
            root.pumpResolveQueue()
            root.statusText = "没有新的链接需要解析"
            return
        }
        root.batchMode = taskModel.count > 1
        root.visibleTaskRows = Math.max(1, Math.min(4, taskModel.count))
        root.resolveQueue = queue
        root.pumpResolveQueue()
        root.recomputeTaskSummary()
        root.statusText = added > 1
                ? "正在解析新加入的 " + added + " 个视频" : "正在解析视频"
    }

    function cancelTaskPreparationRequests(taskId, allRequests) {
        const network = Object.assign({}, root.networkRequests)
        const networkIds = Object.keys(network)
        for (let index = 0; index < networkIds.length; ++index) {
            const requestId = networkIds[index]
            const owner = network[requestId] || ({})
            const family = root.operationFamily(owner.kind)
            if (String(owner.taskId || "") !== String(taskId || "")
                    || (!allRequests && family !== "prepare" && family !== "progress"))
                continue
            delete network[requestId]
            root.spPlugin.cancelRequest(requestId)
        }
        root.networkRequests = network

        const backend = Object.assign({}, root.backendRequests)
        const backendIds = Object.keys(backend)
        for (let backendIndex = 0; backendIndex < backendIds.length; ++backendIndex) {
            const backendId = backendIds[backendIndex]
            const owner = backend[backendId] || ({})
            const family = root.operationFamily(owner.kind)
            if (String(owner.taskId || "") !== String(taskId || "")
                    || (!allRequests && family !== "prepare" && family !== "progress"))
                continue
            delete backend[backendId]
            root.spPlugin.cancel(backendId)
        }
        root.backendRequests = backend
    }

    function stopTaskPreparation(taskId, message) {
        root.cancelTaskPreparationRequests(taskId)
        root.patchTask(taskId, {
            "preparing": false,
            "progressPending": false,
            "downloadAfterPrepare": false,
            "serverSessionId": "",
            "preparationLastAdvanceAt": 0,
            "preparationProgressSignature": "",
            "preparationStage": "",
            "preparationCompletedBytes": 0,
            "preparationTotalBytes": 0,
            "preparationRequestFailures": 0,
            "statusText": String(message || "视频准备已停止")
        })
        root.spPlugin.log("YTB " + String(message || "视频准备已停止"))
    }

    function isRemoteCertificateError(message) {
        const value = String(message || "").toLowerCase()
        if (!value.length)
            return false
        return value.indexOf("certificate") >= 0
                || value.indexOf("hostname mismatch") >= 0
                || value.indexOf("host name did not match") >= 0
                || value.indexOf("证书") >= 0
                || value.indexOf("主机名不匹配") >= 0
    }

    function isYtbServiceDownload(task) {
        const prepared = task && task.preparedDownload
                ? task.preparedDownload : ({})
        const url = String(prepared.download_link_direct || "").toLowerCase()
        return /^https:\/\/([a-z0-9-]+\.)*ytbdl\.undo\.it(?::[0-9]+)?(?:\/|$)/.test(url)
    }

    function canUseLocalDownloadFallback(task, message) {
        const info = task && task.info ? task.info : ({})
        return task && info.resolver !== "yt-dlp"
                && task.localDownloadFallbackAttempted !== true
                && root.isYtbServiceDownload(task)
                && root.isRemoteCertificateError(message)
    }

    function beginLocalDownloadFallback(taskId, message) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return false
        const task = taskModel.get(index)
        if (!root.canUseLocalDownloadFallback(task, message))
            return false
        const quality = root.selectedTaskOption(task, "qualityRows", "qualityIndex")
        const userMessage = "远端视频下载线路证书异常，正在自动切换本地备用下载"
        root.patchTask(taskId, {
            "localResolveAttempted": true,
            "localDownloadFallbackAttempted": true,
            "localDownloadFallbackPending": true,
            "localFallbackQualityWidth": Math.max(0, Number(quality.width || 0)),
            "localFallbackQualityHeight": Math.max(0, Number(quality.height || 0)),
            "localFallbackQualityLabel": String(quality.label || ""),
            "localFallbackQualityExtension": String(quality.video_ext || ""),
            "localFallbackAudioLanguage": String(quality.audio_language || ""),
            "resolving": true,
            "preparing": false,
            "progressPending": false,
            "downloadAfterPrepare": false,
            "serverSessionId": "",
            "videoTaskId": "",
            "videoTaskStatus": "",
            "statusText": userMessage,
            "progressValue": 0
        })
        root.spPlugin.log("YTB " + userMessage + "：" + String(message || "证书校验失败"))
        localResolver.begin(taskId, String(task.inputText || ""),
                            String(task.routeValue || "second"), userMessage)
        return true
    }

    function beginLocalDownloadRefresh(taskId, reason, manualRetry) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return false
        const task = taskModel.get(index)
        const quality = root.selectedTaskOption(task, "qualityRows", "qualityIndex")
        localMedia.discard(taskId)
        const attempts = manualRetry === true
                ? 1 : Number(task.localDownloadRefreshAttempts || 0) + 1
        if (attempts > 2) {
            root.patchTask(taskId, {
                "resolving": false,
                "localDownloadFallbackPending": false,
                "localDownloadRefreshPending": false,
                "localDownloadRefreshAttempts": attempts,
                "localDownloadNeedsRefresh": true,
                "videoTaskId": "",
                "videoTaskStatus": "error",
                "statusText": "重新解析后下载地址仍被拒绝，请更换节点后点击开始下载",
                "progressValue": 0
            })
            return false
        }
        root.patchTask(taskId, {
            "localDownloadFallbackPending": true,
            "localDownloadRefreshPending": true,
            "localDownloadRefreshAttempts": attempts,
            "localDownloadNeedsRefresh": false,
            "localFallbackQualityWidth": Math.max(0, Number(quality.width || 0)),
            "localFallbackQualityHeight": Math.max(0, Number(quality.height || 0)),
            "localFallbackQualityLabel": String(quality.label || ""),
            "localFallbackQualityExtension": String(quality.video_ext || ""),
            "localFallbackAudioLanguage": String(quality.audio_language || ""),
            "resolving": true,
            "videoTaskId": "",
            "videoTaskStatus": "",
            "statusText": "下载地址已失效，正在重新解析并继续下载",
            "progressValue": 0
        })
        root.spPlugin.log("YTB 下载地址已失效，正在重新解析")
        localResolver.begin(taskId, String(task.inputText || ""),
                            String(task.routeValue || "second"),
                            "正在重新解析下载地址")
        return true
    }

    function localFallbackQualityIndex(rows, task, defaultIndex) {
        if (!rows || rows.length <= 0)
            return 0
        const targetWidth = Math.max(0, Number(task.localFallbackQualityWidth || 0))
        const targetHeight = Math.max(0, Number(task.localFallbackQualityHeight || 0))
        const targetLabel = String(task.localFallbackQualityLabel || "")
        const targetExtension = String(task.localFallbackQualityExtension || "")
        const wantedLanguage = AudioSelection.wantedLanguage(rows, task, defaultIndex)
        const selected = Object.assign({}, root.selectedTaskOption(task, "qualityRows", "qualityIndex"))
        // The explicit audio probe follows the Chinese/original preference;
        // refreshing an already selected track must retain its original role.
        if (task.localAudioProbePending)
            selected.audio_original = false
        // Prefer the same format across resolver changes. If it is absent,
        // retain the established nearest-quality rule within the wanted audio.
        const exact = ChannelInput.matchingQualityIndex(rows,
            Object.assign({}, selected, {audio_language: wantedLanguage}),
            row => AudioSelection.languageMatches(row, wantedLanguage))
        if (exact >= 0)
            return exact
        let bestIndex = -1
        let bestScore = Number.MAX_VALUE
        for (let index = 0; index < rows.length; ++index) {
            const row = rows[index] || ({})
            if (!AudioSelection.languageMatches(row, wantedLanguage)
                    || !ChannelInput.preservesAudioRole(row, selected))
                continue
            const width = Math.max(0, Number(row.width || 0))
            const height = Math.max(0, Number(row.height || 0))
            let score = 0
            if (targetHeight > 0)
                score += Math.abs(height - targetHeight) * 10000
            else if (String(row.label || "") !== targetLabel)
                score += 1000000
            if (targetWidth > 0)
                score += Math.abs(width - targetWidth)
            if (targetExtension.length
                    && String(row.video_ext || "") !== targetExtension)
                score += 100000000
            if (score < bestScore) {
                bestScore = score
                bestIndex = index
            }
        }
        return bestIndex
    }

    function finishLocalDownloadFallbackFailure(taskId, message) {
        const index = root.taskIndex(taskId)
        const task = index >= 0 ? taskModel.get(index) : null
        const detail = String(message || "本地备用下载不可用")
        const refreshFailed = task && task.localDownloadRefreshPending === true
        if (task && task.resolveStarted)
            root.activeResolveCount = Math.max(0, root.activeResolveCount - 1)
        const userMessage = task && task.localAudioProbePending === true
                ? "检查音轨失败：" + detail
                : refreshFailed
                ? "重新解析下载地址失败：" + detail
                : "远端视频下载线路证书异常，本地备用下载也失败：" + detail
        root.patchTask(taskId, {
            "resolving": false,
            "resolveStarted": false,
            "downloadAfterResolve": false,
            "localDownloadFallbackPending": false,
            "localAudioProbePending": false,
            "localDownloadRefreshPending": false,
            "localDownloadNeedsRefresh": refreshFailed,
            "videoTaskStatus": "error",
            "statusText": userMessage,
            "progressValue": 0
        })
        root.spPlugin.log("YTB " + userMessage)
        root.pumpResolveQueue()
    }

    function failAction(taskId, kind, message) {
        if (root.taskIndex(taskId) < 0)
            return
        if (kind === "cover_download") {
            CoverDownload.failed(root, taskId, message)
            return
        }
        const task = taskModel.get(root.taskIndex(taskId))
        if (task.localDownloadFallbackPending === true
                && root.operationFamily(kind) === "resolve") {
            root.finishLocalDownloadFallbackFailure(taskId, message)
            return
        }
        if (kind === "video_download"
                && root.beginLocalDownloadFallback(taskId, message))
            return
        if ((kind === "resolve_request" || kind === "resolve" || kind === "normalize_resolve")
                && task.localResolveAttempted !== true) {
            root.patchTask(taskId, {"localResolveAttempted": true})
            root.spPlugin.log("YTB 在线解析失败，尝试本地备用解析: " + message)
            localResolver.begin(taskId, String(task.inputText || ""),
                                String(task.routeValue || "second"))
            return
        }
        const family = root.operationFamily(kind)
        const patch = {"statusText": String(message || "操作失败")}
        if (family === "resolve") {
            patch.resolving = false
            patch.resolveBatch = ""
            patch.downloadAfterResolve = false
        }
        if (family === "prepare" || family === "progress") {
            patch.preparing = false
            patch.downloadAfterPrepare = false
            patch.serverSessionId = ""
            patch.progressPending = false
        }
        if (kind === "video_download")
            patch.videoTaskStatus = "error"
        if (kind === "subtitle_download")
            patch.subtitleTaskStatus = "error"
        const currentIndex = root.taskIndex(taskId)
        const currentTask = currentIndex >= 0 ? taskModel.get(currentIndex) : null
        if (family === "resolve" && currentTask
                && currentTask.resolveStarted === true) {
            root.activeResolveCount = Math.max(0, root.activeResolveCount - 1)
            patch.resolveStarted = false
        }
        root.patchTask(taskId, patch)
        root.spPlugin.log("YTB " + kind + "失败: " + patch.statusText)
        if (family === "resolve")
            root.pumpResolveQueue()
    }

    function setTaskRoute(taskId, route) {
        const nextRoute = String(route || "second")
        root.spPlugin.checkProxy(nextRoute, "选择下载线路")
        if (root.unifiedProxy && taskModel.count > 1) {
            for (let index = 0; index < taskModel.count; ++index)
                taskModel.setProperty(index, "routeValue", nextRoute)
            root.routeValue = nextRoute
            root.spPlugin.set("route", nextRoute)
            root.recomputeTaskSummary()
            return
        }
        root.patchTask(taskId, {"routeValue": nextRoute})
    }

    function setUnifiedProxyEnabled(enabled) {
        root.unifiedProxy = enabled === true
        root.spPlugin.set("unifiedProxy", root.unifiedProxy)
        if (!root.unifiedProxy || taskModel.count <= 1)
            return
        const route = String(taskModel.get(0).routeValue || "second")
        for (let index = 1; index < taskModel.count; ++index)
            taskModel.setProperty(index, "routeValue", route)
        root.routeValue = route
        root.spPlugin.set("route", route)
        root.recomputeTaskSummary()
    }

    function unifiedQualityIndex(rows, height, fallback) {
        let below = -1, belowHeight = -1, above = -1, aboveHeight = Number.MAX_VALUE
        for (let index = 0; index < rows.length; ++index) {
            const row = rows[index] || ({})
            const width = Number(row.width || 0)
            const rowHeight = Number(row.height || 0)
            const value = width > 0 && rowHeight > 0 ? Math.min(width, rowHeight) : rowHeight
            if (value > 0 && value <= height && value > belowHeight) {
                below = index
                belowHeight = value
            } else if (value > height && value < aboveHeight) {
                above = index
                aboveHeight = value
            }
        }
        return below >= 0 ? below : above >= 0 ? above : fallback
    }

    function setUnifiedQuality(height) {
        root.unifiedQualityHeight = Math.max(0, Number(height || 0))
        if (!root.unifiedQualityHeight)
            return
        for (let index = 0; index < taskModel.count; ++index) {
            const task = taskModel.get(index)
            const rows = root.taskRows(task, "qualityRows")
            if (rows.length && !task.resolving && !task.preparing
                    && !String(task.videoTaskStatus || "").length) {
                const selected = root.unifiedQualityIndex(rows, root.unifiedQualityHeight, task.qualityIndex)
                if (selected !== task.qualityIndex)
                    root.setTaskQuality(task.taskUid, selected)
            }
        }
    }

    function setTaskQuality(taskId, index) {
        root.patchTask(taskId, {
            "qualityIndex": Math.max(0, Number(index || 0)),
            "preparedDownload": ({}),
            "preparedQualityId": "",
            "downloadAfterPrepare": false,
            "videoTaskId": "",
            "videoTaskStatus": "",
            "progressValue": 0,
            "statusText": "画质已更新"
        })
    }

    function setTaskSubtitle(taskId, index) {
        root.patchTask(taskId, {
            "subtitleIndex": Math.max(0, Number(index || 0)),
            "subtitleTaskId": "",
            "subtitleTaskStatus": ""
        })
    }

    function beginVideoPreparation(taskId) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return
        const task = taskModel.get(index)
        const quality = root.selectedTaskOption(task, "qualityRows", "qualityIndex")
        root.patchTask(taskId, {
            "preparing": true,
            "preparedDownload": ({}),
            "preparedQualityId": String(quality.qid || ""),
            "preparationLastAdvanceAt": Date.now(),
            "preparationProgressSignature": "",
            "preparationStage": "",
            "preparationCompletedBytes": 0,
            "preparationTotalBytes": 0,
            "preparationRequestFailures": 0,
            "statusText": "正在请求服务端生成下载文件",
            "progressValue": 0
        })
        if (!root.runWorker(taskId, "prepare_request", "prepare_request", {
                                "info": task.info || ({}),
                                "quality": quality,
                                "route": String(task.routeValue || "second")
                            })) {
            root.failAction(taskId, "prepare_request", "无法启动视频准备")
        }
    }

    function submitPreparedVideoDownload(taskId) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return
        const task = taskModel.get(index)
        if (!root.runWorker(taskId, "video_download", "video_download", {
                                "taskId": taskId,
                                "info": task.info || ({}),
                                "quality": root.selectedTaskOption(
                                               task, "qualityRows", "qualityIndex"),
                                "prepared": task.preparedDownload || ({}),
                                "directory": root.saveDirectoryPath,
                                "route": String(task.routeValue || "second")
                            })) {
            root.failAction(taskId, "video_download", "无法启动视频下载")
        } else {
            root.patchTask(taskId, {
                "videoTaskStatus": "submitting",
                "statusText": "正在提交视频下载",
                "progressValue": 50
            })
        }
    }

    function startVideoForTask(taskId) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return
        CoverDownload.ensure(root, taskId)
        const task = taskModel.get(index)
        const quality = root.selectedTaskOption(task, "qualityRows", "qualityIndex")
        if (!String(quality.qid || "").length)
            return
        if (quality.resolve_audio_tracks === true) {
            AudioSelection.beginProbe(root, taskId, localResolver)
            return
        }
        if (task.localDownloadNeedsRefresh === true) {
            root.beginLocalDownloadRefresh(taskId, "", true)
            return
        }
        if (localMedia.owns(taskId)) {
            localMedia.control(taskId, "retry")
            return
        }
        const prepared = task.preparedDownload || ({})
        if ((task.info || {}).resolver === "yt-dlp") {
            root.submitPreparedVideoDownload(taskId)
            return
        }
        if (String(prepared.download_link_direct || "").length > 0
                && String(task.preparedQualityId || "") === String(quality.qid || "")) {
            root.submitPreparedVideoDownload(taskId)
            return
        }
        root.patchTask(taskId, {"downloadAfterPrepare": true})
        root.beginVideoPreparation(taskId)
    }

    function startSubtitleForTask(taskId) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return
        CoverDownload.ensure(root, taskId)
        const task = taskModel.get(index)
        const subtitle = root.selectedTaskOption(task, "subtitleRows", "subtitleIndex")
        if (!String(subtitle.key || "").length)
            return
        root.patchTask(taskId, {"subtitleTaskStatus": "submitting"})
        if (!root.runWorker(taskId, "subtitle_download", "subtitle_download", {
                                "info": task.info || ({}),
                                "subtitle": subtitle,
                                "directory": root.saveDirectoryPath,
                                "route": String(task.routeValue || "second")
                            })) {
            root.failAction(taskId, "subtitle_download", "无法启动字幕下载")
        }
    }

    function shouldStartVideo(task) {
        if (root.taskRows(task, "qualityRows").length <= 0)
            return false
        const status = String(task.videoTaskStatus || "")
        return status !== "completed" && !root.taskDownloadActive(status)
                && status !== "paused"
    }

    function canStartSelected(task) {
        return !task.resolving && !task.preparing
                && (task.channelPreview || root.shouldStartVideo(task) || root.shouldStartSubtitle(task))
    }

    function shouldStartSubtitle(task) {
        if (root.taskRows(task, "qualityRows").length <= 0)
            return false
        const subtitle = root.selectedTaskOption(task, "subtitleRows", "subtitleIndex")
        const status = String(task.subtitleTaskStatus || "")
        return String(subtitle.key || "").length > 0
                && status !== "completed" && !root.taskDownloadActive(status)
                && status !== "paused"
    }

    function selectedRoutesAvailable(actionLabel) {
        const checked = ({})
        for (let index = 0; index < taskModel.count; ++index) {
            const task = taskModel.get(index)
            if (!task.downloadSelected || !root.canStartSelected(task))
                continue
            const route = String(task.routeValue || "second")
            if (checked[route] === true)
                continue
            if (!root.spPlugin.checkProxy(route, actionLabel))
                return false
            checked[route] = true
        }
        return true
    }

    function startBatchDownloads() {
        if (!root.selectedDownloadableCount)
            return
        if (!String(root.saveDirectoryPath || "").trim().length) {
            root.statusText = "请先在「设置」中选择保存目录"
            root.currentTabIndex = 3
            root.chooseSaveDirectory()
            return
        }
        if (!root.selectedRoutesAvailable("下载视频"))
            return
        let started = 0
        const previews = []
        for (let index = 0; index < taskModel.count; ++index) {
            const task = taskModel.get(index)
            if (!task.downloadSelected || !root.canStartSelected(task))
                continue
            if (task.cachedResolution) {
                root.queueCachedDownload(task)
                continue
            }
            if (task.channelPreview) {
                const id = String(task.taskUid)
                if (root.resetFailedTaskForResolve(id, task.routeValue, true))
                    previews.push(id)
                continue
            }
            if (root.shouldStartVideo(task)) {
                root.startVideoForTask(String(task.taskUid || ""))
                ++started
            }
            if (root.shouldStartSubtitle(task)) {
                root.startSubtitleForTask(String(task.taskUid || ""))
            }
        }
        if (previews.length) {
            root.resolveQueue = root.resolveQueue.concat(previews)
            root.recomputeTaskSummary()
        }
        root.pumpResolveQueue()
        root.statusText = started > 1 ? "已开始批量下载 " + started + " 个视频"
                                      : (started === 1 ? "已开始下载" : root.statusText)
    }

    function queueCachedDownload(task) {
        const id = String(task.taskUid)
        root.patchTask(id, {resolving: true, localResolveAttempted: false,
                            downloadAfterResolve: true, statusText: "等待获取有效下载地址"})
        root.resolveQueue = root.resolveQueue.concat([id])
    }

    function requestDownloadControl(taskId, kind, action, nativeTaskId) {
        const intent = ({})
        intent[kind + "PauseRequested"] = action === "pause"
        root.patchTask(taskId, intent)
        if (kind === "video" && localMedia.owns(taskId)) {
            localMedia.control(taskId, action)
            return
        }
        if (!String(nativeTaskId || "").length) {
            const patch = ({})
            patch[kind + "PauseRequested"] = action === "pause"
            patch[kind + "TaskStatus"] = action === "pause" ? "paused" : "submitting"
            root.patchTask(taskId, patch)
            return
        }
        const requestId = String(root.spPlugin.controlDownload(
                                     action, nativeTaskId, false) || "")
        if (!requestId.length) {
            root.failAction(taskId, kind + "_download", "无法控制下载任务")
            return
        }
        const pending = Object.assign({}, root.controlRequests)
        pending[requestId] = {"taskId": taskId, "kind": kind}
        root.controlRequests = pending
    }

    function taskActionText(task) {
        if (task.channelPreview)
            return "开始"
        if (!task.resolving && !root.taskRows(task, "qualityRows").length)
            return "重新解析"
        if (task.preparing === true)
            return "暂停"
        if (root.taskDownloadPausable(task.videoTaskStatus)
                || root.taskDownloadPausable(task.subtitleTaskStatus))
            return "暂停"
        if (task.videoTaskStatus === "paused" || task.subtitleTaskStatus === "paused")
            return "继续"
        return "开始"
    }

    function controlTaskDownloads(taskId, action) {
        const task = root.taskSnapshot(root.taskIndex(taskId))
        if (!task)
            return
        if (action === "resume")
            CoverDownload.ensure(root, taskId)
        for (const kind of ["video", "subtitle"]) {
            const status = String(task[kind + "TaskStatus"] || "")
            if ((action === "pause" && root.taskDownloadPausable(status))
                    || (action === "resume" && status === "paused"))
                root.requestDownloadControl(taskId, kind, action, String(task[kind + "TaskId"] || ""))
        }
    }

    function handleTaskAction(taskId) {
        const task = root.taskSnapshot(root.taskIndex(taskId))
        if (!task || task.resolving)
            return
        if (task.channelPreview || root.taskActionText(task) === "重新解析") {
            const route = String(task.routeValue || "second")
            if (task.channelPreview && !String(root.saveDirectoryPath || "").trim().length) {
                root.currentTabIndex = 3
                root.chooseSaveDirectory()
                return
            }
            if (!root.spPlugin.checkProxy(route, task.channelPreview ? "下载频道视频" : "重新解析视频")) {
                root.patchTask(taskId, {"statusText": "所选代理不可用，未提交解析"})
                return
            }
            if (root.resetFailedTaskForResolve(taskId, route, task.channelPreview)) {
                root.resolveQueue = [taskId].concat(root.resolveQueue)
                if (!task.channelPreview)
                    root.patchTask(taskId, {"statusText": "等待重新解析（已优先排队）"})
                root.pumpResolveQueue()
            }
            return
        }
        if (task.preparing) {
            root.stopTaskPreparation(taskId, "视频准备已暂停")
            return
        }
        if (root.taskActionText(task) === "暂停") {
            root.controlTaskDownloads(taskId, "pause")
            return
        }
        if (!String(root.saveDirectoryPath || "").trim().length) {
            root.currentTabIndex = 3
            root.chooseSaveDirectory()
            return
        }
        if (!root.spPlugin.checkProxy(String(task.routeValue || "second"), "下载视频"))
            return
        if (task.cachedResolution) {
            root.queueCachedDownload(task)
            root.pumpResolveQueue()
            return
        }
        root.controlTaskDownloads(taskId, "resume")
        if (root.shouldStartVideo(task))
            root.startVideoForTask(taskId)
        if (root.shouldStartSubtitle(task))
            root.startSubtitleForTask(taskId)
    }

    function removeTask(taskId, indexHint, deferSummary) {
        const index = indexHint !== undefined && indexHint >= 0 && indexHint < taskModel.count
                      && String(taskModel.get(indexHint).taskUid || "") === String(taskId)
                      ? indexHint : root.taskIndex(taskId)
        if (index < 0)
            return
        const task = taskModel.get(index)
        if (task.resolveStarted)
            root.activeResolveCount = Math.max(0, root.activeResolveCount - 1)
        root.resolveQueue = root.resolveQueue.filter(function(id) { return id !== taskId })
        root.cancelTaskPreparationRequests(taskId, true)
        const localVideo = localMedia.owns(taskId)
        localMedia.discard(taskId)
        localResolver.discard(taskId)
        const owners = Object.assign({}, root.downloadTaskOwners)
        const nativeIds = [localVideo ? "" : String(task.videoTaskId || ""), String(task.subtitleTaskId || "")]
        for (const id of Object.keys(owners)) {
            if (owners[id].taskId !== taskId)
                continue
            delete owners[id]
            nativeIds.push(id)
        }
        for (const id of nativeIds.filter(function(id, index, ids) {
            return id.length > 0 && ids.indexOf(id) === index
        }))
            root.spPlugin.controlDownload("remove", id, false)
        root.downloadTaskOwners = owners
        taskModel.remove(index)
        if (deferSummary !== true) {
            root.recomputeTaskSummary()
            root.pumpResolveQueue()
        }
    }

    function clearCompletedTasks() {
        for (let index = taskModel.count - 1; index >= 0; --index) {
            const task = taskModel.get(index)
            if (root.taskFullyCompleted(task))
                root.removeTask(String(task.taskUid || ""), index, true)
        }
        root.recomputeTaskSummary()
        root.pumpResolveQueue()
    }

    function controlAllDownloads(action) {
        for (let index = 0; index < taskModel.count; ++index) {
            const task = taskModel.get(index)
            const taskId = String(task.taskUid || "")
            root.controlTaskDownloads(taskId, action)
        }
    }

    function handleBatchAction() {
        if (root.preparingCount > 0) {
            for (let index = 0; index < taskModel.count; ++index) {
                const task = taskModel.get(index)
                if (task.preparing === true)
                    root.stopTaskPreparation(String(task.taskUid || ""), "已取消视频准备")
            }
            return
        }
        if (root.activeDownloadCount > 0) {
            root.controlAllDownloads("pause")
            return
        }
        if (root.pausedDownloadCount > 0) {
            root.controlAllDownloads("resume")
            return
        }
        if (root.selectedDownloadableCount > 0)
            root.startBatchDownloads()
    }

    function favoriteCurrentInput() {
        const lines = root.parseInputLines()
        if (!lines.length) {
            root.statusText = "请先在输入框填写要收藏的链接"
            return
        }
        const single = ChannelInput.favoriteUrl(lines)
        if (single) {
            if (presetStore.add(single, "", "")) {
                root.statusText = "已收藏到预设管理"
            } else {
                root.statusText = "该链接已在预设管理中"
            }
            return
        }
        const res = presetStore.addFromText(lines.join("\n"), "", "")
        if (res.added > 0)
            root.statusText = "已收藏 " + res.added + " 条链接到预设管理"
        else if (res.duplicates > 0)
            root.statusText = "所选链接已在预设管理中"
        else
            root.statusText = "未识别到可收藏的 YouTube 频道、播放清单或视频链接"
    }

    function openPresetUrl(url) {
        const target = String(url || "").trim()
        if (!target.length)
            return
        resolvePanel.urlText = target
        root.currentTabIndex = 0
        if (root.playlistInput().length) {
            root.openPlaylist()
        } else if (ChannelInput.canonicalUrl([target]).length > 0) {
            root.openChannel(target, true)
        } else {
            root.parseVideo()
        }
    }

    function queueItemCategory(task) {
        if (!task)
            return "active"
        if (root.taskFullyCompleted(task))
            return "completed"
        const vStatus = String(task.videoTaskStatus || "")
        const sStatus = String(task.subtitleTaskStatus || "")
        if (vStatus === "failed" || sStatus === "failed" || vStatus === "error" || sStatus === "error")
            return "failed"
        if (vStatus === "paused" || sStatus === "paused")
            return "paused"
        return "active"
    }

    function isQueueSlotActive(task) {
        if (!task || task.inQueue !== true || task.queuedWaiting === true)
            return false
        return task.preparing === true
               || root.fetchingCachedAddress(task)
               || root.taskDownloadActive(task.videoTaskStatus)
               || root.taskDownloadActive(task.subtitleTaskStatus)
    }

    function startSingleTaskDownload(taskId) {
        const idx = root.taskIndex(taskId)
        if (idx < 0)
            return
        const task = root.taskSnapshot(idx)
        if (task.cachedResolution) {
            root.queueCachedDownload(task)
            root.pumpResolveQueue()
            return
        }
        if (task.channelPreview) {
            if (root.resetFailedTaskForResolve(taskId, task.routeValue, true)) {
                root.resolveQueue = root.resolveQueue.concat([taskId])
                root.pumpResolveQueue()
            }
            return
        }
        if (root.shouldStartVideo(task))
            root.startVideoForTask(taskId)
        if (root.shouldStartSubtitle(task))
            root.startSubtitleForTask(taskId)
    }

    function pumpDownloadQueue() {
        let activeCount = 0
        const waitingIds = []
        for (let i = 0; i < taskModel.count; ++i) {
            const task = taskModel.get(i)
            if (task.inQueue !== true)
                continue
            if (root.isQueueSlotActive(task))
                ++activeCount
            else if (task.queuedWaiting === true)
                waitingIds.push(String(task.taskUid || ""))
        }
        const limit = Math.max(1, Number(root.maxConcurrentDownloads || 3))
        for (let i = 0; i < waitingIds.length && activeCount < limit; ++i) {
            const id = waitingIds[i]
            root.patchTask(id, {"queuedWaiting": false, "statusText": "正在启动下载"})
            root.startSingleTaskDownload(id)
            ++activeCount
        }
    }

    function handleBatchActionAndJump() {
        if (root.preparingCount > 0 || root.activeDownloadCount > 0 || root.pausedDownloadCount > 0) {
            root.handleBatchAction()
            root.currentTabIndex = 2
            return
        }
        if (!root.selectedDownloadableCount)
            return
        if (!String(root.saveDirectoryPath || "").trim().length) {
            root.statusText = "请先在「设置」中选择保存目录"
            root.currentTabIndex = 3
            root.chooseSaveDirectory()
            return
        }
        if (!root.selectedRoutesAvailable("下载视频"))
            return
        let queued = 0
        for (let i = 0; i < taskModel.count; ++i) {
            const task = taskModel.get(i)
            if (!task.downloadSelected || !root.canStartSelected(task))
                continue
            const id = String(task.taskUid || "")
            taskModel.setProperty(i, "inQueue", true)
            taskModel.setProperty(i, "queuedWaiting", true)
            taskModel.setProperty(i, "statusText", "排队中")
            ++queued
        }
        if (queued > 0) {
            root.currentTabIndex = 2
            root.recomputeTaskSummary()
            root.pumpDownloadQueue()
            root.statusText = "已将 " + queued + " 个任务加入下载队列"
        }
    }

    function handleTaskActionAndJump(taskId) {
        const idx = root.taskIndex(taskId)
        if (idx < 0)
            return
        const task = root.taskSnapshot(idx)
        const action = root.taskActionText(task)
        if (action === "重新解析" && !task.channelPreview) {
            root.handleTaskAction(taskId)
            return
        }
        if (!String(root.saveDirectoryPath || "").trim().length) {
            root.statusText = "请先在「设置」中选择保存目录"
            root.currentTabIndex = 3
            root.chooseSaveDirectory()
            return
        }
        if (!root.spPlugin.checkProxy(String(task.routeValue || "second"), "下载视频"))
            return
        root.patchTask(taskId, {"inQueue": true, "queuedWaiting": false})
        root.currentTabIndex = 2
        root.handleTaskAction(taskId)
    }

    function pauseAllQueuedDownloads() {
        for (let i = 0; i < taskModel.count; ++i) {
            const task = taskModel.get(i)
            if (task.inQueue !== true)
                continue
            const id = String(task.taskUid || "")
            if (task.queuedWaiting === true) {
                taskModel.setProperty(i, "queuedWaiting", false)
                taskModel.setProperty(i, "videoTaskStatus", "paused")
                taskModel.setProperty(i, "statusText", "已暂停（排队中）")
            } else if (task.preparing === true) {
                root.stopTaskPreparation(id, "视频准备已暂停")
            } else {
                root.controlTaskDownloads(id, "pause")
            }
        }
        root.recomputeTaskSummary()
    }

    function resumeAllQueuedDownloads() {
        for (let i = 0; i < taskModel.count; ++i) {
            const task = taskModel.get(i)
            if (task.inQueue !== true)
                continue
            const cat = root.queueItemCategory(task)
            if (cat === "paused") {
                const id = String(task.taskUid || "")
                const vStatus = String(task.videoTaskStatus || "")
                const sStatus = String(task.subtitleTaskStatus || "")
                if (vStatus === "paused" && !String(task.videoTaskId || "").length && !localMedia.owns(id)) {
                    taskModel.setProperty(i, "videoTaskStatus", "")
                    taskModel.setProperty(i, "queuedWaiting", true)
                    taskModel.setProperty(i, "statusText", "排队中")
                } else {
                    root.controlTaskDownloads(id, "resume")
                }
            }
        }
        root.recomputeTaskSummary()
        root.pumpDownloadQueue()
    }

    function retryAllFailedQueuedDownloads() {
        for (let i = 0; i < taskModel.count; ++i) {
            const task = taskModel.get(i)
            if (task.inQueue !== true)
                continue
            if (root.queueItemCategory(task) === "failed") {
                taskModel.setProperty(i, "videoTaskStatus", "")
                taskModel.setProperty(i, "subtitleTaskStatus", "")
                taskModel.setProperty(i, "queuedWaiting", true)
                taskModel.setProperty(i, "statusText", "排队重试中")
            }
        }
        root.recomputeTaskSummary()
        root.pumpDownloadQueue()
    }

    function clearCompletedQueueTasks() {
        for (let i = taskModel.count - 1; i >= 0; --i) {
            const task = taskModel.get(i)
            if (task.inQueue === true && root.taskFullyCompleted(task)) {
                taskModel.setProperty(i, "inQueue", false)
                taskModel.setProperty(i, "queuedWaiting", false)
            }
        }
        root.recomputeTaskSummary()
    }

    function removeFromQueue(taskId) {
        const idx = root.taskIndex(taskId)
        if (idx < 0)
            return
        const task = taskModel.get(idx)
        if (task.preparing === true)
            root.stopTaskPreparation(taskId, "已从队列移除")
        if (root.taskDownloadActive(task.videoTaskStatus) || root.taskDownloadActive(task.subtitleTaskStatus))
            root.controlTaskDownloads(taskId, "pause")
        root.patchTask(taskId, {"inQueue": false, "queuedWaiting": false})
        root.pumpDownloadQueue()
    }

    function preparationStallMessage(task) {
        const seconds = Math.max(1, Math.round(
                                     root.preparationStallTimeoutMs / 1000))
        if (String(task.preparationStage || "") === "download"
                && Number(task.preparationCompletedBytes || 0) <= 0) {
            return "远端服务连续 " + seconds
                    + " 秒仍为 0 B，视频尚未进入 SP 文件下载，请重试或更换画质"
        }
        if (String(task.preparationStage || "") === "queue")
            return "远端服务连续 " + seconds + " 秒未开始处理视频，请重试或更换画质"
        if (String(task.preparationStage || "") === "merge")
            return "远端服务连续 " + seconds + " 秒未完成视频合并，请重试或更换画质"
        return "远端服务连续 " + seconds + " 秒无下载进展，请重试或更换画质"
    }

    function pollProgressForTask(taskId) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return
        const task = taskModel.get(index)
        if (!String(task.serverSessionId || "").length
                || task.progressPending === true)
            return
        root.patchTask(taskId, {"progressPending": true})
        if (!root.runWorker(taskId, "progress_request", "progress_request", {
                                "session_id": String(task.serverSessionId || ""),
                                "route": String(task.routeValue || "second")
                            })) {
            root.patchTask(taskId, {"progressPending": false})
        }
    }

    function pollAllProgress() {
        for (let index = 0; index < taskModel.count; ++index) {
            const task = taskModel.get(index)
            if (task.preparing === true
                    && String(task.serverSessionId || "").length > 0)
                root.pollProgressForTask(String(task.taskUid || ""))
        }
    }

    function handleProgressRequestFailure(taskId, message) {
        const index = root.taskIndex(taskId)
        if (index < 0)
            return
        const task = taskModel.get(index)
        const failures = Number(task.preparationRequestFailures || 0) + 1
        if (failures >= root.preparationMaximumRequestFailures) {
            root.stopTaskPreparation(
                        taskId, "连续 " + root.preparationMaximumRequestFailures
                        + " 次获取服务端进度失败："
                        + String(message || "网络请求失败"))
            return
        }
        root.patchTask(taskId, {
            "progressPending": false,
            "preparationRequestFailures": failures,
            "statusText": "获取服务端进度失败（" + failures + "/"
                          + root.preparationMaximumRequestFailures + "），正在重试"
        })
    }

    function acceptResolveResult(taskId, result) {
        try {
            root.applyWorkerResult(taskId, "normalize_resolve", result)
        } catch (error) {
            root.spPlugin.log("YTB 解析结果处理异常：" + String(error))
            const task = root.taskSnapshot(root.taskIndex(taskId))
            if (task && task.resolving)
                root.failAction(taskId, "local_resolve", "解析结果处理失败，请重试")
        }
    }

    function applyWorkerResult(taskId, kind, result) {
        if (kind === "user_home") {
            if (result && String(result.directory || "") === root.saveDirectoryPath)
                root.setSaveDirectory(root.saveDirectoryPath, result.home)
            return
        }
        if (kind === "export_presets") {
            root.statusText = "预设已导出：" + String((result || {}).path || "")
            return
        }
        if (kind === "import_presets") {
            const imported = presetStore.mergeImported((result || {}).entries || [])
            if (!imported.success) {
                root.statusText = "导入失败，无法保存合并后的预设"
                return
            }
            const savedResolved = root.presetResolvedVideos || ({})
            const mergedResolved = Object.assign({}, savedResolved)
            let resolvedAdded = 0
            const incomingResolved = (result || {}).resolved || ({})
            for (const key of Object.keys(incomingResolved)) {
                if (!Object.prototype.hasOwnProperty.call(mergedResolved, key)) {
                    mergedResolved[key] = incomingResolved[key]
                    ++resolvedAdded
                }
            }
            if (resolvedAdded > 0) {
                root.presetResolvedVideos = mergedResolved
                if (!root.spPlugin.set("presetResolvedVideos", mergedResolved)) {
                    root.statusText = "预设已合并，但解析缓存保存失败"
                    return
                }
            }
            root.statusText = "导入合并完成：新增 " + imported.groupsAdded + " 个分组、"
                    + imported.linksAdded + " 条链接；重复 " + imported.duplicates
                    + " 条、无效 " + imported.invalid + " 条、超出上限 " + imported.limited + " 条"
            return
        }
        const index = root.taskIndex(taskId)
        if (index < 0)
            return
        const task = taskModel.get(index)
        let value = result || ({})
        if (kind === "resolve_request") {
            if (!root.startNetwork(taskId, "resolve", value.request))
                root.failAction(taskId, kind, "无法创建解析请求")
        } else if (kind === "normalize_resolve") {
            value = AudioSelection.prepareResult(value)
            if (!(value.qualities || []).length) {
                root.failAction(taskId, kind, String(value.message || "在线解析未返回可下载画质"))
                return
            }
            const incoming = value.subtitles || []
            const subtitles = incoming.length > 0
                    ? [{"label": "不下载字幕", "key": ""}] : []
            const resolveWasStarted = task.resolveStarted === true
            const downloadAfterResolve = task.downloadAfterResolve === true
            const downloadFallbackPending = task.localDownloadFallbackPending === true
            const downloadRefreshPending = task.localDownloadRefreshPending === true
            if (root.channelRecentDays > 0 && !downloadAfterResolve && !downloadFallbackPending
                    && !downloadRefreshPending && !task.inQueue
                    && (task.resolveBatch === "channel" || String(task.listSourceUrl || "").length > 0)) {
                const resolvedVid = root.extractVideoId((value.info || {}).id || task.inputText || "")
                const alreadyDownloaded = resolvedVid && root.downloadedVideoIds && root.downloadedVideoIds[resolvedVid] !== undefined
                if (alreadyDownloaded || !root.isWithinRecentDays((value.info || {}).upload_date, root.channelRecentDays)) {
                    root.removeTask(taskId)
                    return
                }
            }
            let qualityIndex = downloadFallbackPending
                    ? root.localFallbackQualityIndex(value.qualities || [], task, value.default_quality)
                    : root.unifiedQualityHeight > 0
                      ? root.unifiedQualityIndex(value.qualities || [], root.unifiedQualityHeight,
                                                 Math.max(0, Number(value.default_quality || 0)))
                      : Math.max(0, Number(value.default_quality || 0))
            if (downloadFallbackPending && qualityIndex < 0) {
                root.finishLocalDownloadFallbackFailure(taskId, "原来选择的语音已不可用，未自动更换语音")
                return
            }
            for (let subtitleIndex = 0; subtitleIndex < incoming.length; ++subtitleIndex)
                subtitles.push(incoming[subtitleIndex])
            let subtitleIndex = 0
            const refreshingCache = task.cachedResolution && downloadAfterResolve
            const subtitleAlreadyStarted = root.taskDownloadActive(task.subtitleTaskStatus)
                    || task.subtitleTaskStatus === "paused" || task.subtitleTaskStatus === "completed"
            if (downloadFallbackPending || refreshingCache) {
                const subtitle = root.selectedTaskOption(task, "subtitleRows", "subtitleIndex")
                subtitleIndex = ChannelInput.matchingSubtitleIndex(subtitles, subtitle)
            }
            const subtitleUnavailable = subtitleIndex < 0 && !subtitleAlreadyStarted
            let qualityUnavailable = false
            if (refreshingCache) {
                const selected = root.selectedTaskOption(task, "qualityRows", "qualityIndex")
                const quality = ChannelInput.matchingQualityIndex(value.qualities, selected)
                qualityUnavailable = quality < 0
                if (quality >= 0)
                    qualityIndex = quality
            }
            root.patchTask(taskId, {
                "resolving": false,
                "resolveStarted": false,
                "resolveBatch": "",
                "downloadAfterResolve": false,
                "cachedResolution": false,
                "preparedDownload": ({}),
                "preparedQualityId": "",
                "info": value.info || ({}),
                "qualityRows": value.qualities || [],
                "qualityIndex": qualityIndex,
                "subtitleRows": subtitles,
                "subtitleIndex": Math.max(0, subtitleIndex),
                "localDownloadFallbackPending": false,
                "localAudioProbePending": false,
                "localDownloadRefreshPending": false,
                "localDownloadNeedsRefresh": false,
                "statusText": qualityUnavailable ? "无法匹配原选画质，请重新选择"
                              : subtitleUnavailable ? "无法匹配原选字幕，请重新选择"
                              : (value.qualities || []).length > 0
                              ? (downloadFallbackPending
                                 ? (downloadRefreshPending
                                    ? "下载地址已更新，正在继续下载视频"
                                    : "本地备用解析完成，正在继续下载视频")
                                 : String(value.message || "解析完成"))
                              : "没有可下载画质",
                "progressValue": 0
            })
            if (resolveWasStarted)
                root.activeResolveCount = Math.max(0, root.activeResolveCount - 1)
            root.rememberPresetResolution(task, value.cover_download || task.coverDownloadPlan)
            root.pumpResolveQueue()
            if (value.cover_download) {
                root.patchTask(taskId, {"coverDownloadPlan": value.cover_download})
                CoverDownload.ensure(root, taskId)
            }
            if (!qualityUnavailable && !subtitleUnavailable && (downloadFallbackPending || downloadAfterResolve))
                root.startVideoForTask(taskId)
            if (!qualityUnavailable && refreshingCache && subtitleIndex > 0
                    && root.shouldStartSubtitle(task))
                root.startSubtitleForTask(taskId)
        } else if (kind === "prepare_request") {
            if (!root.startNetwork(taskId, "prepare", value.request))
                root.failAction(taskId, kind, "无法创建视频准备请求")
        } else if (kind === "normalize_prepare") {
            if (value.ready === true) {
                root.patchTask(taskId, {
                    "preparing": false,
                    "progressPending": false,
                    "serverSessionId": "",
                    "preparedDownload": value.download || ({}),
                    "statusText": String(value.message || "视频准备完成"),
                    "progressValue": 50
                })
                const updated = taskModel.get(root.taskIndex(taskId))
                if (updated.downloadAfterPrepare === true) {
                    root.patchTask(taskId, {"downloadAfterPrepare": false})
                    root.submitPreparedVideoDownload(taskId)
                }
            } else {
                const sessionId = String(value.session_id || "")
                if (!sessionId.length) {
                    root.failAction(taskId, kind, "服务端没有返回任务标识")
                    return
                }
                root.patchTask(taskId, {
                    "serverSessionId": sessionId,
                    "preparationLastAdvanceAt": Date.now(),
                    "statusText": String(value.message || "服务端正在准备视频")
                })
                root.pollProgressForTask(taskId)
            }
        } else if (kind === "progress_request") {
            if (!root.startNetwork(taskId, "progress", value.request)) {
                root.patchTask(taskId, {
                    "progressPending": false,
                    "statusText": "无法创建进度查询请求，稍后重试"
                })
            }
        } else if (kind === "normalize_progress") {
            const currentIndex = root.taskIndex(taskId)
            if (currentIndex < 0)
                return
            const currentTask = taskModel.get(currentIndex)
            if (value.ready === true) {
                root.patchTask(taskId, {
                    "progressPending": false,
                    "preparationRequestFailures": 0,
                    "serverSessionId": "",
                    "preparing": false,
                    "preparedDownload": value.download || ({}),
                    "statusText": String(value.message || "视频准备完成"),
                    "progressValue": 50
                })
                const readyTask = taskModel.get(root.taskIndex(taskId))
                if (readyTask.downloadAfterPrepare === true) {
                    root.patchTask(taskId, {"downloadAfterPrepare": false})
                    root.submitPreparedVideoDownload(taskId)
                }
            } else {
                const signature = String(value.progress_signature || "")
                const stage = String(value.stage || "")
                const now = Date.now()
                let lastAdvance = Number(currentTask.preparationLastAdvanceAt || 0)
                if (signature.length > 0
                        && signature !== String(currentTask.preparationProgressSignature || ""))
                    lastAdvance = now
                const completed = Math.max(0, Number(value.completed_bytes || 0))
                const total = Math.max(0, Number(value.total_bytes || 0))
                let progress = 0
                if (stage === "download" && total > 0)
                    progress = Math.min(49, completed * 50 / total)
                else if (stage === "merge")
                    progress = 50
                root.patchTask(taskId, {
                    "progressPending": false,
                    "preparationRequestFailures": 0,
                    "preparationProgressSignature": signature,
                    "preparationStage": stage,
                    "preparationLastAdvanceAt": lastAdvance,
                    "preparationCompletedBytes": completed,
                    "preparationTotalBytes": total,
                    "statusText": String(value.message || ""),
                    "progressValue": progress
                })
                const checkedTask = taskModel.get(root.taskIndex(taskId))
                if (lastAdvance > 0
                        && now - lastAdvance >= root.preparationStallTimeoutMs)
                    root.stopTaskPreparation(taskId,
                                             root.preparationStallMessage(checkedTask))
            }
        } else if (kind === "video_download" || kind === "subtitle_download") {
            if (kind === "video_download" && value.tracks) {
                const task = taskModel.get(root.taskIndex(taskId))
                root.patchTask(taskId, {"videoTaskStatus": "submitting"})
                localResolver.prepareDownload(taskId, value, String(task.routeValue || "second"))
                return
            }
            root.startDownload(taskId,
                               kind === "video_download" ? "video" : "subtitle",
                               value.download)
        }
    }

    function applyDownloadTask(taskId, kind, row) {
        const taskIndexValue = root.taskIndex(taskId)
        if (taskIndexValue < 0)
            return
        const task = taskModel.get(taskIndexValue)
        const status = String(row.status || "")
        const nativeTaskId = String(row.task_id || "")
        if (nativeTaskId.length
                && (status === "completed" || status === "error"
                    || status === "canceled" || status === "removed")) {
            const owners = Object.assign({}, root.downloadTaskOwners)
            delete owners[nativeTaskId]
            root.downloadTaskOwners = owners
        }
        if (kind === "cover") {
            CoverDownload.apply(root, taskId, row)
            return
        }
        if (kind === "subtitle") {
            const subtitlePatch = {
                "subtitleTaskId": String(row.task_id || task.subtitleTaskId || ""),
                "subtitleTaskStatus": status
            }
            if (!root.taskDownloadActive(String(task.videoTaskStatus || ""))
                    && task.preparing !== true && task.resolving !== true) {
                if (status === "completed")
                    subtitlePatch.statusText = "字幕下载完成: " + String(row.path || "")
                else if (status === "error")
                    subtitlePatch.statusText = String(row.error || "字幕下载失败")
            }
            root.patchTask(taskId, subtitlePatch)
            return
        }
        if (kind === "video" && status === "error"
                && (task.info || ({})).resolver === "yt-dlp"
                && localMedia.sourceExpired(row)) {
            root.beginLocalDownloadRefresh(taskId, String(row.error || ""))
            return
        }
        if (status === "error"
                && root.beginLocalDownloadFallback(taskId,
                                                   String(row.error || "视频下载失败")))
            return
        const completedBytes = Math.max(0, Number(row.completed_bytes || 0))
        const totalBytes = Math.max(0, Number(row.total_bytes || 0))
        const speed = Math.max(0, Number(row.speed_bytes_per_second || 0))
        let statusText = ""
        let progress = 50 + Math.max(0, Math.min(100, Number(row.progress || 0))) / 2
        if (status === "completed") {
            statusText = "视频下载完成: " + String(row.path || "")
            progress = 100
        } else if (status === "error") {
            statusText = String(row.error || "视频下载失败")
        } else if (status === "paused") {
            statusText = "视频下载已暂停  " + root.formatBytes(completedBytes)
                         + " / " + root.formatBytes(totalBytes)
        } else if (status === "queued" || status === "submitting") {
            statusText = "视频下载任务已提交"
        } else if (status === "waiting_certificate_confirmation") {
            statusText = "等待确认下载服务证书"
        } else if (status === "downloading") {
            statusText = "正在下载  " + root.formatBytes(completedBytes)
                    + " / " + root.formatBytes(totalBytes)
                    + "  " + root.formatBytes(speed) + "/s"
        }
        root.patchTask(taskId, {
            "videoTaskId": String(row.task_id || task.videoTaskId || ""),
            "videoTaskStatus": status,
            "statusText": statusText,
            "progressValue": progress
        })
        if (status === "error")
            root.spPlugin.log("YTB 文件下载失败: " + statusText)
    }

    function normalizeSaveDirectory(path, homeDirectory) {
        const original = String(path || "")
        const normalized = original.replace(/\\/g, "/")
        const home = String(homeDirectory || "").replace(/\\/g, "/").replace(/\/+$/, "")
        const profile = /^[a-z]:\/Users\/([^/]+)(\/.*)?$/i.exec(normalized)
        if (!profile || !/^[a-z]:\//i.test(home)
                || /^(Public|Default|Default User|All Users)$/i.test(profile[1])
                || /(^|\/)\.\.?(\/|$)/.test(profile[2] || ""))
            return original
        return home + (profile[2] || "")
    }

    function setSaveDirectory(path, homeDirectory) {
        root.saveDirectoryPath = root.normalizeSaveDirectory(path, homeDirectory)
        if (String(root.spPlugin.get("saveDirectory", "")) !== root.saveDirectoryPath)
            root.spPlugin.set("saveDirectory", root.saveDirectoryPath)
    }

    function chooseSaveDirectory() {
        if (!root.pendingDirectoryId.length) {
            root.pendingDirectoryId = String(root.spPlugin.chooseDirectory(
                                                 "选择视频保存目录",
                                                 String(root.saveDirectoryPath || "")) || "")
        }
    }

    function choosePresetExportDirectory() {
        if (root.pendingPresetDirectoryId.length)
            return
        root.pendingPresetDirectoryId = String(root.spPlugin.chooseDirectory(
                                                   "选择预设导出目录", "") || "")
        if (!root.pendingPresetDirectoryId.length)
            root.statusText = "无法打开预设导出目录选择窗口"
    }

    function choosePresetImportFile() {
        if (root.pendingPresetFileId.length)
            return
        root.pendingPresetFileId = String(root.spPlugin.chooseFiles(
                                              "选择要导入的预设文件",
                                              "JSON 文件 (*.json)", false) || "")
        if (!root.pendingPresetFileId.length)
            root.statusText = "无法打开预设文件选择窗口"
    }

    Timer {
        id: progressScheduler
        interval: 2500
        repeat: true
        onTriggered: root.pollAllProgress()
    }

    Connections {
        target: root.spPlugin

        function onBackendFinished(requestId, method, response) {
            const owner = root.backendRequests[requestId]
            if (!owner)
                return
            const pending = Object.assign({}, root.backendRequests)
            delete pending[requestId]
            root.backendRequests = pending
            if (!response || !response.ok) {
                if (owner.kind === "export_presets" || owner.kind === "import_presets") {
                    root.statusText = String((response && response.error) || "预设导入/导出失败")
                    root.spPlugin.log("YTB 预设操作失败：" + root.statusText)
                    return
                }
                root.failAction(String(owner.taskId || ""), String(owner.kind || ""),
                                String((response && response.error) || "后台处理失败"))
                return
            }
            if (owner.kind === "normalize_resolve")
                root.acceptResolveResult(String(owner.taskId || ""), response.result)
            else
                root.applyWorkerResult(String(owner.taskId || ""),
                                       String(owner.kind || ""), response.result)
        }

        function onRequestFinished(requestId, response) {
            const owner = root.networkRequests[requestId]
            if (!owner)
                return
            const pending = Object.assign({}, root.networkRequests)
            delete pending[requestId]
            root.networkRequests = pending
            const taskId = String(owner.taskId || "")
            const kind = String(owner.kind || "")
            if (!response || !response.ok) {
                if (kind === "progress") {
                    root.handleProgressRequestFailure(
                                taskId,
                                String((response && response.error) || "网络请求失败"))
                    return
                }
                root.failAction(taskId, kind,
                                String((response && response.error) || "网络请求失败"))
                return
            }
            const taskIndexValue = root.taskIndex(taskId)
            if (taskIndexValue < 0)
                return
            const task = taskModel.get(taskIndexValue)
            const workerKind = "normalize_" + kind
            const submitted = root.runWorker(taskId, workerKind, workerKind, {
                               "body": String(response.body || "{}"),
                               "route": String(task.routeValue || "second")
                            })
            if (!submitted && kind === "resolve")
                root.failAction(taskId, workerKind, "无法提交在线解析结果")
        }

        function onDirectorySelected(requestId, path, completed) {
            if (requestId === root.pendingPresetDirectoryId) {
                root.pendingPresetDirectoryId = ""
                if (!completed || !String(path || "").length)
                    return
                const submitted = root.runWorker("", "export_presets", "export_presets", {
                    "directory": String(path),
                    "entries": root.channelPresets,
                    "resolved": root.presetResolvedVideos
                })
                if (!submitted)
                    root.statusText = "无法启动预设导出"
                return
            }
            if (requestId !== root.pendingDirectoryId)
                return
            root.pendingDirectoryId = ""
            if (!completed || !String(path || "").length)
                return
            root.setSaveDirectory(path)
        }

        function onFilesSelected(requestId, paths, completed) {
            if (requestId !== root.pendingPresetFileId)
                return
            root.pendingPresetFileId = ""
            const hasPaths = paths && paths.length !== undefined && Number(paths.length) > 0
            if (!completed || !hasPaths || !String(paths[0] || "").length)
                return
            const submitted = root.runWorker("", "import_presets", "import_presets", {
                "path": String(paths[0])
            })
            if (!submitted)
                root.statusText = "无法启动预设导入"
        }

        function onDownloadStarted(requestId, response) {
            const owner = root.downloadRequests[requestId]
            if (!owner)
                return
            const pending = Object.assign({}, root.downloadRequests)
            delete pending[requestId]
            root.downloadRequests = pending
            const taskId = String(owner.taskId || "")
            const kind = String(owner.kind || "file")
            if (!response || !response.ok) {
                root.failAction(taskId, kind + "_download",
                                String((response && response.error)
                                       || "下载任务创建失败"))
                return
            }
            const rows = response.result && response.result.rows
                    ? response.result.rows : []
            const row = root.firstRow(rows)
            const nativeTaskId = String(row.task_id || "")
            if (root.taskIndex(taskId) < 0) {
                if (nativeTaskId.length)
                    root.spPlugin.controlDownload("remove", nativeTaskId, false)
                return
            }
            if (!nativeTaskId.length) {
                root.failAction(taskId, kind + "_download",
                                "下载任务没有返回任务标识")
                return
            }
            const owners = Object.assign({}, root.downloadTaskOwners)
            owners[nativeTaskId] = {"taskId": taskId, "kind": kind}
            root.downloadTaskOwners = owners
            root.applyDownloadTask(taskId, kind, row)
            if (root.taskSnapshot(root.taskIndex(taskId))[kind + "PauseRequested"] === true)
                root.requestDownloadControl(taskId, kind, "pause", nativeTaskId)
        }

        function onDownloadProgress(task) {
            const row = task || ({})
            const owner = root.downloadTaskOwners[String(row.task_id || "")]
            if (!owner)
                return
            root.applyDownloadTask(String(owner.taskId || ""),
                                   String(owner.kind || "file"), row)
        }

        function onDownloadControlFinished(requestId, response) {
            const owner = root.controlRequests[requestId]
            if (!owner)
                return
            const pending = Object.assign({}, root.controlRequests)
            delete pending[requestId]
            root.controlRequests = pending
            if (!response || !response.ok) {
                root.failAction(String(owner.taskId || ""),
                                String(owner.kind || "") + "_download",
                                String((response && response.error) || "下载控制失败"))
                return
            }
            const rows = response.result && response.result.rows
                    ? response.result.rows : []
            const row = root.firstRow(rows)
            if (row.task_id !== undefined) {
                root.applyDownloadTask(String(owner.taskId || ""),
                                       String(owner.kind || "file"), row)
            }
        }
    }

    Row {
        anchors.fill: parent
        spacing: root.sectionSpacing

        SideNavRail {
            id: sideNav
            height: parent.height
            currentIndex: root.currentTabIndex
            presetBadgeCount: root.channelPresets.length
            queueBadgeCount: root.queueBadgeCount
            onTabSelected: function(index) {
                root.currentTabIndex = index
            }
        }

        Item {
            width: Math.max(0, parent.width - sideNav.width - parent.spacing)
            height: parent.height

            ResolvePanel {
                id: resolvePanel
                anchors.fill: parent
                visible: root.currentTabIndex === 0
                hostPage: root
                taskModel: taskModel
            }

            PresetManagerPanel {
                id: presetManagerPanel
                anchors.fill: parent
                visible: root.currentTabIndex === 1
                presetStore: presetStore
                clipboardTextProvider: function() { return root.spPlugin.clipboardText() }
                copyTextProvider: function(text) { return root.spPlugin.copyText(text) }
                onParsePresetRequested: function(url) { root.openPresetUrl(url) }
                onStatusMessage: function(message) { root.statusText = message }
                onExportPresetsRequested: root.choosePresetExportDirectory()
                onImportPresetsRequested: root.choosePresetImportFile()
            }

            DownloadQueuePanel {
                id: downloadQueuePanel
                anchors.fill: parent
                visible: root.currentTabIndex === 2
                hostPage: root
                queueRevision: root.queueRevision
            }

            SettingsPanel {
                id: settingsPanel
                anchors.fill: parent
                visible: root.currentTabIndex === 3
                routeValue: root.routeValue
                routeOptions: root.routeOptions
                unifiedProxy: root.unifiedProxy
                saveDirectoryPath: root.saveDirectoryPath
                maxConcurrentDownloads: root.maxConcurrentDownloads
                unifiedQualityHeight: root.unifiedQualityHeight
                unifiedQualityOptions: root.unifiedQualityOptions
                channelMaxVideos: root.channelMaxVideos
                channelRecentDays: root.channelRecentDays
                downloadedRecordCount: root.downloadedRecordCount
                routeSwitchLocked: root.batchBusy()
                onRouteChanged: function(route) {
                    root.routeValue = route
                    root.spPlugin.checkProxy(route, "选择下载线路")
                    root.spPlugin.set("route", route)
                    if (root.unifiedProxy) {
                        for (let i = 0; i < taskModel.count; ++i)
                            taskModel.setProperty(i, "routeValue", route)
                    }
                }
                onUnifiedProxyToggled: function(enabled) {
                    root.setUnifiedProxyEnabled(enabled)
                }
                onChooseDirectoryRequested: root.chooseSaveDirectory()
                onCopyDirectoryRequested: {
                    if (root.saveDirectoryPath.length) {
                        root.spPlugin.copyText(root.saveDirectoryPath)
                        root.statusText = "已复制保存目录路径"
                    }
                }
                onConcurrencyChanged: function(count) {
                    root.maxConcurrentDownloads = Math.max(1, count)
                    root.spPlugin.set("maxConcurrentDownloads", root.maxConcurrentDownloads)
                    root.pumpDownloadQueue()
                }
                onDefaultQualityChanged: function(height) {
                    root.setUnifiedQuality(height)
                    root.spPlugin.set("unifiedQualityHeight", height)
                }
                onChannelMaxVideosSelected: function(limit) {
                    root.channelMaxVideos = Math.max(0, Number(limit || 0))
                    root.spPlugin.set("channelMaxVideos", root.channelMaxVideos)
                }
                onChannelRecentDaysSelected: function(days) {
                    root.channelRecentDays = Math.max(0, Number(days || 0))
                    root.spPlugin.set("channelRecentDays", root.channelRecentDays)
                }
                onClearDownloadedHistoryRequested: function() {
                    root.downloadedVideoIds = ({})
                    root.spPlugin.set("downloadedVideoIds", ({}))
                    root.statusText = "已清空历史已下载记录"
                }
            }
        }
    }

    footerActions: Row {
        visible: root.currentTabIndex === 0
        height: visible ? PluginTheme.controlHeight : 0
        spacing: root.sectionSpacing

        Text {
            objectName: "ytbBatchCount"
            visible: taskModel.count > 0
            height: parent.height
            text: root.batchCountText()
            color: PluginTheme.mutedText
            font.family: PluginTheme.fontFamily
            font.pixelSize: PluginTheme.controlFontSize
            verticalAlignment: Text.AlignVCenter
        }

        Loader {
            id: unifiedQualityLoader
            objectName: "ytbUnifiedQualityLoader"
            width: active ? PluginTheme.dp(110) : 0
            height: parent.height
            active: root.batchMode
            sourceComponent: Component {
                AppSelect {
                    objectName: "ytbUnifiedQualitySelect"
                    model: root.unifiedQualityOptions
                    textRole: "label"
                    controlled: true
                    currentIndex: root.unifiedQualityOptions.findIndex(function(row) {
                        return row.height === root.unifiedQualityHeight
                    })
                    onActivated: function(index) {
                        const height = root.unifiedQualityOptions[index].height
                        root.setUnifiedQuality(height)
                        root.spPlugin.set("unifiedQualityHeight", height)
                    }
                }
            }
        }

        AppButton {
            id: downloadButton
            objectName: "ytbVideoDownloadButton"
            height: parent.height
            text: root.batchActionText()
            primary: true
            enabled: (root.resolvingCount <= 0 || root.preparingCount > 0
                         || root.activeDownloadCount > 0
                         || root.pausedDownloadCount > 0)
                     && (root.selectedDownloadableCount > 0
                         || root.preparingCount > 0
                         || root.activeDownloadCount > 0
                         || root.pausedDownloadCount > 0)
            activityRunning: root.preparingCount > 0
            onClicked: root.handleBatchActionAndJump()
        }
    }

    Component.onCompleted: {
        root.setSaveDirectory(root.spPlugin.get("saveDirectory", ""))
        if (/^[a-z]:[\\/]Users[\\/]/i.test(root.saveDirectoryPath))
            root.runWorker("", "user_home", "user_home", {"directory": root.saveDirectoryPath})
        const savedRoute = String(root.spPlugin.get("route", "second"))
        root.routeValue = savedRoute === "front" ? "front" : "second"
        if (savedRoute !== root.routeValue)
            root.spPlugin.set("route", root.routeValue)
        const savedQuality = root.spPlugin.get("unifiedQualityHeight", 720)
        root.unifiedQualityHeight = savedQuality === undefined || savedQuality === null ? 720 : Number(savedQuality)
        root.maxConcurrentDownloads = Math.max(1, Number(root.spPlugin.get("maxConcurrentDownloads", 3) || 3))
        const savedMaxVideos = root.spPlugin.get("channelMaxVideos", 30)
        root.channelMaxVideos = savedMaxVideos === undefined || savedMaxVideos === null ? 30 : Math.max(0, Number(savedMaxVideos))
        root.channelRecentDays = Math.max(0, Number(root.spPlugin.get("channelRecentDays", 0) || 0))
        root.downloadedVideoIds = root.spPlugin.get("downloadedVideoIds", ({})) || ({})
        root.recomputeTaskSummary()
    }

    Component.onDestruction: {
        progressScheduler.stop()
        root.cancelPendingRequests()
    }
}
