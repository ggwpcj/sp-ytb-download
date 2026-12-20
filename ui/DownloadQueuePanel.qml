pragma ComponentBehavior: Bound

import QtQuick 2.15
import QtQuick.Controls 2.15
import SP.Plugin 1.0

Item {
    id: root
    objectName: "ytbDownloadQueuePanel"

    required property var hostPage
    property string statusFilter: "active"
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
            if (root.statusFilter === cat) {
                rows.push(root.hostPage.taskSnapshot(i))
            }
        }
        return rows
    }

    readonly property var filterTabs: [
        {"key": "active", "label": "正在下载", "count": root.queueSummary.active},
        {"key": "failed", "label": "下载失败", "count": root.queueSummary.failed}
    ]

    Column {
        anchors.fill: parent
        spacing: PluginTheme.dp(8)

        Flickable {
            id: queueFilterBar
            width: parent.width
            height: PluginTheme.controlHeight
            contentWidth: queueToolbarRow.implicitWidth
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.horizontal: AppScrollBar {
                policy: queueToolbarRow.implicitWidth > queueFilterBar.width
                        ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            }

            Row {
                id: queueToolbarRow
                height: parent.height
                spacing: PluginTheme.dp(5)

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
                        horizontalPadding: PluginTheme.dp(6)
                        onClicked: root.statusFilter = String(modelData.key)
                    }
                }

                Rectangle {
                    width: PluginTheme.physicalPixel
                    height: PluginTheme.dp(22)
                    anchors.verticalCenter: parent.verticalCenter
                    color: PluginTheme.border
                }

                AppButton {
                    objectName: "ytbStartAllQueuedButton"
                    height: parent.height
                    text: "全部开始"
                    outlineGhost: true
                    enabled: root.queueSummary.paused > 0
                    horizontalPadding: PluginTheme.dp(6)
                    onClicked: root.hostPage.resumeAllQueuedDownloads()
                }

                AppButton {
                    objectName: "ytbPauseAllQueuedButton"
                    height: parent.height
                    text: "全部暂停"
                    outlineGhost: true
                    enabled: root.queueSummary.active > 0
                    horizontalPadding: PluginTheme.dp(6)
                    onClicked: root.hostPage.pauseAllQueuedDownloads()
                }

                AppButton {
                    objectName: "ytbRetryFailedQueuedButton"
                    height: parent.height
                    text: "失败重试"
                    outlineGhost: true
                    enabled: root.queueSummary.failed > 0
                    horizontalPadding: PluginTheme.dp(6)
                    onClicked: root.hostPage.retryAllFailedQueuedDownloads()
                }

                AppButton {
                    objectName: "ytbClearCompletedButton"
                    height: parent.height
                    text: "清除已完成"
                    outlineGhost: true
                    enabled: root.queueSummary.completed > 0
                    horizontalPadding: PluginTheme.dp(6)
                    onClicked: clearCompletedDialog.open()
                }

                Text {
                    height: parent.height
                    text: "最大并发: " + root.hostPage.maxConcurrentDownloads
                    color: PluginTheme.mutedText
                    font.family: PluginTheme.fontFamily
                    font.pixelSize: Math.max(11, PluginTheme.controlFontSize - 1)
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
            }
        }

        // 队列列表（沿用现版 YtbTaskCard 视频卡片样式：封面 + 标题 + 画质 + 字幕 + 进度条 + 状态 + 控制按钮）
        Item {
            width: parent.width
            height: Math.max(0, parent.height - queueFilterBar.height - parent.spacing)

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
                    showRouteSelector: root.hostPage.showPerTaskRoute
                    onRouteSelected: function(taskId, route) { root.hostPage.setTaskRoute(taskId, route) }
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

    Popup {
        id: clearCompletedDialog
        modal: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        width: Math.min(root.width - PluginTheme.dp(24), PluginTheme.dp(360))
        padding: PluginTheme.dp(14)

        background: Rectangle {
            color: PluginTheme.surface
            border.color: PluginTheme.border
            border.width: PluginTheme.physicalPixel
            radius: PluginTheme.dp(8)
        }

        Column {
            width: parent.width
            spacing: PluginTheme.dp(10)

            Text {
                text: "清除已完成任务？"
                color: PluginTheme.text
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize + 1
                font.bold: true
            }

            Text {
                width: parent.width
                text: "只清除队列记录，不会删除本地已下载文件。"
                color: PluginTheme.mutedText
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize
                wrapMode: Text.WordWrap
            }

            Row {
                anchors.right: parent.right
                spacing: PluginTheme.dp(8)

                AppButton {
                    text: "取消"
                    outlineGhost: true
                    onClicked: clearCompletedDialog.close()
                }

                AppButton {
                    text: "确认清除"
                    primary: true
                    onClicked: {
                        root.hostPage.clearCompletedQueueTasks()
                        clearCompletedDialog.close()
                    }
                }
            }
        }
    }
}
