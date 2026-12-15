pragma ComponentBehavior: Bound

import QtQuick 2.15
import QtQuick.Controls 2.15
import SP.Plugin 1.0
import "CoverDownload.js" as CoverDownload

Item {
    id: root
    objectName: "ytbResolvePanel"

    required property var hostPage
    required property ListModel taskModel
    property alias urlText: urlInput.text

    readonly property int sectionSpacing: hostPage ? hostPage.sectionSpacing : PluginTheme.dp(8)

    Column {
        anchors.fill: parent
        spacing: root.sectionSpacing

        // 顶部输入栏：输入框 + 收藏 + 解析 + 解析整个列表
        Row {
            id: resolveToolbar
            width: parent.width
            height: PluginTheme.controlHeight
            spacing: root.sectionSpacing

            AppTextArea {
                id: urlInput
                objectName: "ytbUrlField"
                width: Math.max(0, parent.width - favoriteBtn.width - parseButton.width
                                - (playlistButton.showAction ? playlistButton.width + parent.spacing : 0)
                                - parent.spacing * 2)
                height: parent.height
                placeholderText: "YouTube 视频链接、视频 ID、播放清单或频道链接（支持多行批量）"
                contentVerticalAlignment: Qt.AlignVCenter
                wrapMode: TextEdit.NoWrap
                scrollable: true
            }

            AppButton {
                id: favoriteBtn
                objectName: "ytbFavoriteButton"
                height: parent.height
                text: "收藏"
                minWidth: 0
                horizontalPadding: PluginTheme.dp(10)
                outlineGhost: true
                onClicked: root.hostPage.favoriteCurrentInput()
            }

            AppButton {
                id: parseButton
                objectName: "ytbParseButton"
                width: Math.max(PluginTheme.dp(68), root.hostPage.channelParsing ? implicitWidth : 0)
                height: parent.height
                text: root.hostPage.channelParsing ? "停止解析" : "解析"
                primary: true
                enabled: true
                onClicked: root.hostPage.parseVideo()
            }

            AppButton {
                id: playlistButton
                objectName: "ytbPlaylistButton"
                readonly property bool showAction: root.hostPage.playlistParsing
                                                   || root.hostPage.playlistInput().length > 0
                visible: showAction
                width: implicitWidth
                horizontalPadding: PluginTheme.dp(8)
                height: parent.height
                text: root.hostPage.playlistParsing ? "停止解析" : "解析整个列表"
                primary: parseButton.primary
                onClicked: root.hostPage.togglePlaylist()
            }
        }

        // 中间解析结果列表
        Item {
            width: parent.width
            height: Math.max(0, parent.height - resolveToolbar.height - resolveFooter.height - root.sectionSpacing * 2)

            AppCheckBox {
                id: taskSelectAll
                objectName: "ytbTaskSelectAll"
                visible: root.taskModel.count > 0
                height: visible ? PluginTheme.controlHeight : 0
                width: PluginTheme.controlHeight
                x: PluginTheme.dp(4)
                indicatorOnly: true
                Accessible.name: "全选或取消全选视频"
                checkState: root.hostPage.selectedTaskCount === 0 ? Qt.Unchecked
                            : root.hostPage.selectedTaskCount === root.taskModel.count ? Qt.Checked : Qt.PartiallyChecked
                nextCheckState: function() { return checkState }
                onClicked: root.hostPage.setTaskSelection(-1, root.hostPage.selectedTaskCount !== root.taskModel.count)
            }

            ListView {
                id: taskList
                objectName: "ytbTaskList"
                anchors { top: taskSelectAll.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                model: root.taskModel
                spacing: root.hostPage.taskSpacing
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true

                ScrollBar.vertical: AppScrollBar {
                    objectName: "ytbTaskScrollBar"
                    policy: root.taskModel.count > 4 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    alwaysVisible: root.taskModel.count > 4
                }

                delegate: YtbTaskCard {
                    id: taskCard
                    required property var model
                    required property int index
                    property bool pooled: false
                    ListView.onPooled: pooled = true
                    ListView.onReused: pooled = false
                    viewportActive: !pooled && taskList.visible
                                    && y + height > taskList.contentY
                                    && y < taskList.contentY + taskList.height
                    readonly property bool cachedCoverVisible: viewportActive && model.cachedResolution === true
                    onCachedCoverVisibleChanged: if (cachedCoverVisible)
                        CoverDownload.ensure(root.hostPage, taskCard.taskId)
                    Component.onCompleted: if (cachedCoverVisible)
                        CoverDownload.ensure(root.hostPage, taskCard.taskId)

                    width: Math.max(0, taskList.width - (root.taskModel.count > 4 ? PluginTheme.dp(10) : 0))
                    height: root.hostPage.taskCardHeight
                    taskId: String(model.taskUid || "")
                    routeValue: String(model.routeValue || "second")
                    routeOptions: root.hostPage.routeOptions
                    info: model.info || ({})
                    qualityRows: model.qualityRows || []
                    qualityIndex: Number(model.qualityIndex || 0)
                    subtitleRows: model.subtitleRows || []
                    subtitleIndex: Number(model.subtitleIndex || 0)
                    coverSource: String(model.coverSource || "")
                    coverLoadFailed: model.coverLoadFailed === true
                    statusText: String(model.statusText || "")
                    progressValue: Number(model.progressValue || 0)
                    resolving: model.resolving === true
                    fetchingDownloadAddress: root.hostPage.fetchingCachedAddress(model)
                    resolveStarted: model.resolveStarted === true
                    actionText: root.hostPage.taskActionText(model)
                    selectionVisible: true
                    selectedForDownload: model.downloadSelected === true
                    onSelectionChangedByUser: function(selected) { root.hostPage.setTaskSelection(index, selected) }
                    actionEnabled: !model.resolving && (model.preparing
                                    || model.channelPreview
                                    || actionText === "重新解析"
                                    || root.hostPage.taskDownloadPausable(model.videoTaskStatus)
                                    || root.hostPage.taskDownloadPausable(model.subtitleTaskStatus)
                                    || model.videoTaskStatus === "paused"
                                    || model.subtitleTaskStatus === "paused"
                                    || root.hostPage.shouldStartVideo(model) || root.hostPage.shouldStartSubtitle(model))
                    showTaskActions: true
                    onActionRequested: function(taskId) { root.hostPage.handleTaskActionAndJump(taskId) }
                    onRemoveRequested: function(taskId) { root.hostPage.removeTask(taskId) }
                    operationLocked: model.resolving === true
                                     || model.preparing === true
                                     || root.hostPage.taskDownloadActive(model.videoTaskStatus)
                                     || root.hostPage.taskDownloadActive(model.subtitleTaskStatus)
                                     || String(model.videoTaskStatus || "") === "paused"
                                     || String(model.subtitleTaskStatus || "") === "paused"
                    showRouteSelector: root.hostPage.showPerTaskRoute
                    onRouteSelected: function(taskId, route) { root.hostPage.setTaskRoute(taskId, route) }
                    onQualitySelected: function(taskId, idx) { root.hostPage.setTaskQuality(taskId, idx) }
                    onSubtitleSelected: function(taskId, idx) { root.hostPage.setTaskSubtitle(taskId, idx) }
                    onCoverFailed: function(taskId) {
                        root.hostPage.patchTask(taskId, {
                            "coverLoadFailed": true,
                            "statusText": "缩略图文件无法显示"
                        })
                    }
                }
            }

            Loader {
                id: placeholderCardLoader
                objectName: "ytbPlaceholderCardLoader"
                anchors.left: parent.left
                anchors.right: parent.right
                height: root.hostPage.taskCardHeight
                active: root.taskModel.count <= 0

                sourceComponent: Component {
                    YtbTaskCard {
                        taskId: "placeholder"
                        routeValue: root.hostPage.routeValue
                        routeOptions: root.hostPage.routeOptions
                        subtitleRows: [{"label": "不下载字幕", "key": ""}]
                        statusText: "等待解析"
                        showRouteSelector: false
                    }
                }
            }
        }

        // 底部操作栏：计数 + 统一画质 + 开始下载（加入队列并跳转）
        Row {
            id: resolveFooter
            width: parent.width
            height: PluginTheme.controlHeight
            spacing: root.sectionSpacing

            Text {
                objectName: "ytbBatchCount"
                width: Math.max(0, parent.width - (unifiedQualityLoader.active ? unifiedQualityLoader.width + parent.spacing : 0)
                                - downloadButton.width - parent.spacing)
                height: parent.height
                text: root.taskModel.count > 0 ? root.hostPage.batchCountText() : ""
                color: PluginTheme.mutedText
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }

            Loader {
                id: unifiedQualityLoader
                objectName: "ytbUnifiedQualityLoader"
                width: active ? PluginTheme.dp(110) : 0
                height: parent.height
                active: root.hostPage.batchMode
                sourceComponent: Component {
                    AppSelect {
                        objectName: "ytbUnifiedQualitySelect"
                        model: root.hostPage.unifiedQualityOptions
                        textRole: "label"
                        controlled: true
                        currentIndex: root.hostPage.unifiedQualityOptions.findIndex(function(row) {
                            return row.height === root.hostPage.unifiedQualityHeight
                        })
                        onActivated: function(index) {
                            root.hostPage.setUnifiedQuality(root.hostPage.unifiedQualityOptions[index].height)
                        }
                    }
                }
            }

            AppButton {
                id: downloadButton
                objectName: "ytbVideoDownloadButton"
                height: parent.height
                text: root.hostPage.batchActionText()
                primary: parseButton.primary
                enabled: (root.hostPage.resolvingCount <= 0 || root.hostPage.preparingCount > 0
                             || root.hostPage.activeDownloadCount > 0
                             || root.hostPage.pausedDownloadCount > 0)
                         && (root.hostPage.selectedDownloadableCount > 0
                             || root.hostPage.preparingCount > 0
                             || root.hostPage.activeDownloadCount > 0
                             || root.hostPage.pausedDownloadCount > 0)
                activityRunning: root.hostPage.preparingCount > 0
                onClicked: root.hostPage.handleBatchActionAndJump()
            }
        }
    }
}
