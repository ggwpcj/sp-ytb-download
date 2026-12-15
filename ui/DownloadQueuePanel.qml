pragma ComponentBehavior: Bound

import QtQuick 2.15
import QtQuick.Controls 2.15
import SP.Plugin 1.0

Item {
    id: root
    objectName: "ytbDownloadQueuePanel"

    required property var hostPage
    property string statusFilter: "all" // all | active | paused | completed | failed
    property int queueRevision: 0

    readonly property var queueSummary: {
        const rev = root.queueRevision
        const model = root.hostPage ? root.hostPage.taskModelRef : null
        let total = 0, active = 0, paused = 0, completed = 0, failed = 0
        if (model) {
            for (let i = 0; i < model.count; ++i) {
                const task = model.get(i)
                if (task.inQueue !== true)
                    continue
                ++total
                const st = root.hostPage.queueItemCategory(task)
                if (st === "active") ++active
                else if (st === "paused") ++paused
                else if (st === "completed") ++completed
                else if (st === "failed") ++failed
            }
        }
        return {total: total, active: active, paused: paused, completed: completed, failed: failed}
    }

    readonly property var filteredRows: {
        const rev = root.queueRevision
        const model = root.hostPage ? root.hostPage.taskModelRef : null
        const rows = []
        if (!model)
            return rows
        for (let i = 0; i < model.count; ++i) {
            const task = model.get(i)
            if (task.inQueue !== true)
                continue
            const cat = root.hostPage.queueItemCategory(task)
            if (root.statusFilter === "all" || root.statusFilter === cat) {
                rows.push(root.hostPage.taskSnapshot(i))
            }
        }
        return rows
    }

    readonly property var filterTabs: [
        {"key": "all", "label": "全部", "count": root.queueSummary.total},
        {"key": "active", "label": "进行中", "count": root.queueSummary.active},
        {"key": "paused", "label": "已暂停", "count": root.queueSummary.paused},
        {"key": "completed", "label": "已完成", "count": root.queueSummary.completed},
        {"key": "failed", "label": "失败", "count": root.queueSummary.failed}
    ]

    Column {
        anchors.fill: parent
        spacing: PluginTheme.dp(8)

        // 顶部状态筛选与全局队列控制
        Row {
            id: queueFilterBar
            width: parent.width
            height: PluginTheme.controlHeight
            spacing: PluginTheme.dp(6)

            Row {
                id: filterRow
                height: parent.height
                spacing: PluginTheme.dp(4)

                Repeater {
                    model: root.filterTabs
                    delegate: AppButton {
                        required property var modelData
                        readonly property bool selected: root.statusFilter === String(modelData.key)
                        height: parent.height
                        text: String(modelData.label) + (Number(modelData.count) > 0 ? " (" + Number(modelData.count) + ")" : "")
                        primary: selected
                        outlineGhost: !selected
                        minWidth: 0
                        horizontalPadding: PluginTheme.dp(8)
                        onClicked: root.statusFilter = String(modelData.key)
                    }
                }
            }
        }

        Row {
            id: queueActionBar
            width: parent.width
            height: PluginTheme.controlHeight
            spacing: PluginTheme.dp(6)

            AppButton {
                height: parent.height
                text: "全部暂停"
                outlineGhost: true
                enabled: root.queueSummary.active > 0
                horizontalPadding: PluginTheme.dp(8)
                onClicked: root.hostPage.pauseAllQueuedDownloads()
            }

            AppButton {
                height: parent.height
                text: "全部恢复"
                outlineGhost: true
                enabled: root.queueSummary.paused > 0
                horizontalPadding: PluginTheme.dp(8)
                onClicked: root.hostPage.resumeAllQueuedDownloads()
            }

            AppButton {
                height: parent.height
                text: "失败重试"
                outlineGhost: true
                enabled: root.queueSummary.failed > 0
                horizontalPadding: PluginTheme.dp(8)
                onClicked: root.hostPage.retryAllFailedQueuedDownloads()
            }

            AppButton {
                objectName: "ytbClearCompletedButton"
                height: parent.height
                text: "清除已完成"
                outlineGhost: true
                enabled: root.queueSummary.completed > 0
                horizontalPadding: PluginTheme.dp(8)
                onClicked: root.hostPage.clearCompletedQueueTasks()
            }

            Text {
                width: Math.max(0, parent.width - x)
                height: parent.height
                text: "最大并发: " + root.hostPage.maxConcurrentDownloads
                color: PluginTheme.mutedText
                font.family: PluginTheme.fontFamily
                font.pixelSize: Math.max(11, PluginTheme.controlFontSize - 1)
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }

        // 队列列表（沿用现版 YtbTaskCard 视频卡片样式：封面 + 标题 + 画质 + 字幕 + 进度条 + 状态 + 控制按钮）
        Item {
            width: parent.width
            height: Math.max(0, parent.height - queueFilterBar.height - queueActionBar.height - PluginTheme.dp(16))

            ListView {
                id: queueListView
                objectName: "ytbQueueListView"
                anchors.fill: parent
                model: root.filteredRows
                spacing: root.hostPage.taskSpacing
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: AppScrollBar {
                    policy: queueListView.count > 4 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    alwaysVisible: queueListView.count > 4
                }

                delegate: YtbTaskCard {
                    id: queueCard
                    required property var modelData
                    width: Math.max(0, queueListView.width - (queueListView.count > 4 ? PluginTheme.dp(10) : 0))
                    height: root.hostPage.taskCardHeight
                    taskId: String(modelData.taskUid || "")
                    routeValue: String(modelData.routeValue || "second")
                    routeOptions: root.hostPage.routeOptions
                    info: modelData.info || ({})
                    qualityRows: modelData.qualityRows || []
                    qualityIndex: Number(modelData.qualityIndex || 0)
                    subtitleRows: modelData.subtitleRows || []
                    subtitleIndex: Number(modelData.subtitleIndex || 0)
                    coverSource: String(modelData.coverSource || "")
                    coverLoadFailed: modelData.coverLoadFailed === true
                    statusText: String(modelData.statusText || "")
                    progressValue: Number(modelData.progressValue || 0)
                    resolving: modelData.resolving === true
                    fetchingDownloadAddress: root.hostPage.fetchingCachedAddress(modelData)
                    resolveStarted: modelData.resolveStarted === true
                    actionText: root.hostPage.taskActionText(modelData)
                    selectionVisible: false
                    selectedForDownload: false
                    actionEnabled: !modelData.resolving && (modelData.preparing
                                    || modelData.channelPreview
                                    || actionText === "重新解析"
                                    || actionText === "重试"
                                    || root.hostPage.taskDownloadPausable(modelData.videoTaskStatus)
                                    || root.hostPage.taskDownloadPausable(modelData.subtitleTaskStatus)
                                    || modelData.videoTaskStatus === "paused"
                                    || modelData.subtitleTaskStatus === "paused"
                                    || root.hostPage.shouldStartVideo(modelData)
                                    || root.hostPage.shouldStartSubtitle(modelData))
                    showTaskActions: true
                    onActionRequested: function(taskId) { root.hostPage.handleTaskAction(taskId) }
                    onRemoveRequested: function(taskId) { root.hostPage.removeFromQueue(taskId) }
                    operationLocked: modelData.resolving === true
                                     || modelData.preparing === true
                                     || root.hostPage.taskDownloadActive(modelData.videoTaskStatus)
                                     || root.hostPage.taskDownloadActive(modelData.subtitleTaskStatus)
                                     || String(modelData.videoTaskStatus || "") === "paused"
                                     || String(modelData.subtitleTaskStatus || "") === "paused"
                                     || modelData.queuedWaiting === true
                    showRouteSelector: false
                    onQualitySelected: function(taskId, index) { root.hostPage.setTaskQuality(taskId, index) }
                    onSubtitleSelected: function(taskId, index) { root.hostPage.setTaskSubtitle(taskId, index) }
                    onCoverFailed: function(taskId) {
                        root.hostPage.patchTask(taskId, {
                            "coverLoadFailed": true,
                            "statusText": "缩略图文件无法显示"
                        })
                    }
                }
            }

            Text {
                visible: queueListView.count === 0
                anchors.centerIn: parent
                text: root.queueSummary.total === 0
                      ? "下载队列为空\n可在「频道列表」选择视频后点击下载"
                      : "当前筛选条件下没有任务"
                horizontalAlignment: Text.AlignHCenter
                color: PluginTheme.mutedText
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize
            }
        }
    }
}
