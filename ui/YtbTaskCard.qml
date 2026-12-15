pragma ComponentBehavior: Bound

import QtQuick 2.15
import SP.Plugin 1.0

Item {
    id: root
    objectName: "ytbTaskCard"

    property string taskId: ""
    property string routeValue: "second"
    property var routeOptions: []
    property var info: ({})
    property var qualityRows: []
    property int qualityIndex: 0
    property var subtitleRows: []
    property int subtitleIndex: 0
    property string coverSource: ""
    property bool coverLoadFailed: false
    property string statusText: "等待解析"
    property real progressValue: 0
    property bool resolving: false
    property bool fetchingDownloadAddress: false
    property bool resolveStarted: false
    property bool viewportActive: true
    property bool operationLocked: false
    property bool showRouteSelector: false
    property bool showTaskActions: false
    property string actionText: "开始"
    property bool actionEnabled: false
    property bool selectionVisible: false
    property bool selectedForDownload: false
    readonly property string subtitleEmptyOptionText: root.resolving && !root.fetchingDownloadAddress
                                                       ? "正在解析"
                                                       : "无可用字幕"
    readonly property var safeQualityRows: root.qualityRows || []
    readonly property var safeSubtitleRows: root.subtitleRows || []

    signal routeSelected(string taskId, string route)
    signal qualitySelected(string taskId, int index)
    signal subtitleSelected(string taskId, int index)
    signal coverFailed(string taskId)
    signal actionRequested(string taskId)
    signal removeRequested(string taskId)
    signal selectionChangedByUser(bool selected)

    readonly property int titleHeight: PluginTheme.dp(19)
    readonly property int coverHeight: PluginTheme.dp(78)
    readonly property int summaryHeight: coverHeight
    readonly property int coverInset: PluginTheme.dp(2)
    readonly property int coverWidth: Math.round(
                                          (coverHeight - coverInset * 2)
                                          * 16 / 9) + coverInset * 2
    readonly property int optionsHeight: PluginTheme.controlHeight
    readonly property int cardPadding: PluginTheme.dp(4)
    implicitHeight: summaryHeight + optionsHeight + PluginTheme.dp(4)
                    + cardPadding * 2

    function routeIndex(value) {
        const target = String(value || "second")
        for (let index = 0; index < root.routeOptions.length; ++index) {
            if (String(root.routeOptions[index].value || "") === target)
                return index
        }
        return 0
    }

    Rectangle {
        objectName: "ytbTaskCardSurface"
        anchors.fill: parent
        color: PluginTheme.surface
        border.color: PluginTheme.border
        border.width: PluginTheme.physicalPixel
        radius: PluginTheme.dp(4)
        Behavior on color {
            ColorAnimation {
                duration: PluginTheme.animatedColorTransitionMs
                easing.type: Easing.InOutCubic
            }
        }
        Behavior on border.color {
            ColorAnimation {
                duration: PluginTheme.animatedColorTransitionMs
                easing.type: Easing.InOutCubic
            }
        }
    }

    Column {
        anchors.fill: parent
        anchors.margins: root.cardPadding
        spacing: PluginTheme.dp(4)

        Row {
            width: parent.width
            height: root.summaryHeight
            spacing: PluginTheme.dp(4)

            AppCheckBox {
                id: selectionCheck
                objectName: "ytbTaskSelection"
                visible: root.selectionVisible
                width: PluginTheme.controlHeight
                height: PluginTheme.controlHeight
                indicatorOnly: true
                checked: root.selectedForDownload
                Accessible.name: "选择下载此视频"
                onToggled: root.selectionChangedByUser(checked)
            }

            Rectangle {
                id: coverSurface
                objectName: "ytbCoverSurface"
                width: root.coverWidth
                height: root.coverHeight
                color: PluginTheme.field
                border.color: PluginTheme.border
                border.width: PluginTheme.physicalPixel
                radius: PluginTheme.dp(4)
                Behavior on color {
                    ColorAnimation {
                        duration: PluginTheme.animatedColorTransitionMs
                        easing.type: Easing.InOutCubic
                    }
                }
                Behavior on border.color {
                    ColorAnimation {
                        duration: PluginTheme.animatedColorTransitionMs
                        easing.type: Easing.InOutCubic
                    }
                }

                Loader {
                    objectName: "ytbCoverSweepLoader"
                    anchors.fill: parent
                    anchors.margins: PluginTheme.physicalPixel
                    z: 2
                    active: root.resolving && root.resolveStarted
                            && root.viewportActive && root.visible
                    sourceComponent: AppActivitySweep {
                        objectName: "ytbCoverSweep"
                        running: true
                        radius: coverSurface.radius
                        carrierColor: coverSurface.color
                    }
                }

                Image {
                    id: coverImage
                    objectName: "ytbCoverImage"
                    anchors.fill: parent
                    anchors.margins: root.coverInset
                    source: root.coverSource
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    onStatusChanged: {
                        if (status === Image.Error && root.coverSource.length > 0)
                            root.coverFailed(root.taskId)
                    }
                }

                Loader {
                    anchors.fill: parent
                    active: coverImage.status !== Image.Ready

                    sourceComponent: Component {
                        Item {
                            Text {
                                objectName: "ytbCoverPlaceholder"
                                anchors.centerIn: parent
                                text: root.coverLoadFailed
                                      ? "缩略图加载失败" : "暂无缩略图"
                                color: PluginTheme.mutedText
                                font.family: PluginTheme.fontFamily
                                font.pixelSize: PluginTheme.smallFontSize
                                Behavior on color {
                                    ColorAnimation {
                                        duration: PluginTheme.animatedColorTransitionMs
                                        easing.type: Easing.InOutCubic
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Column {
                width: Math.max(0, parent.width - root.coverWidth - parent.spacing
                                - (selectionCheck.visible ? selectionCheck.width + parent.spacing : 0))
                height: parent.height
                spacing: PluginTheme.dp(1)

                Item {
                    width: parent.width
                    height: root.titleHeight

                    Text {
                        objectName: "ytbTaskTitle"
                        anchors.left: parent.left
                        anchors.top: parent.top
                        width: Math.max(0, parent.width - taskRouteLoader.width
                                        - (taskRouteLoader.active
                                           ? PluginTheme.dp(4) : 0))
                        height: parent.height
                        text: String(root.info.title || "等待解析视频")
                        color: PluginTheme.text
                        font.family: PluginTheme.fontFamily
                        font.pixelSize: PluginTheme.dp(14)
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.NoWrap
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        Behavior on color {
                            ColorAnimation {
                                duration: PluginTheme.animatedColorTransitionMs
                                easing.type: Easing.InOutCubic
                            }
                        }
                    }

                    Loader {
                        id: taskRouteLoader
                        objectName: "ytbTaskRouteLoader"
                        anchors.right: parent.right
                        anchors.top: parent.top
                        width: active ? PluginTheme.dp(108) : 0
                        height: active ? PluginTheme.controlHeight : 0
                        active: root.showRouteSelector
                        z: 2

                        sourceComponent: Component {
                            AppSelect {
                                objectName: "ytbTaskRouteSelect"
                                model: root.routeOptions
                                textRole: "label"
                                controlled: true
                                currentIndex: root.routeIndex(root.routeValue)
                                enabled: !root.operationLocked
                                onActivated: function(index) {
                                    root.routeSelected(
                                                root.taskId,
                                                String(root.routeOptions[index].value
                                                       || "second"))
                                }
                            }
                        }
                    }
                }
                Text {
                    width: parent.width
                    height: PluginTheme.dp(14)
                    text: String(root.info.upload_date || "")
                    color: PluginTheme.mutedText
                    font.family: PluginTheme.fontFamily
                    font.pixelSize: PluginTheme.smallFontSize
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    Behavior on color {
                        ColorAnimation {
                            duration: PluginTheme.animatedColorTransitionMs
                            easing.type: Easing.InOutCubic
                        }
                    }
                }
                AppProgressBar {
                    objectName: "ytbInlineProgress"
                    requestedWidth: parent.width
                    minimumWidth: 0
                    maximumWidth: parent.width
                    value: root.progressValue
                    showPercentage: true
                }
                Text {
                    width: parent.width
                    height: PluginTheme.dp(16)
                    objectName: "ytbResolveStatus"
                    text: root.resolving && root.resolveStarted && !root.fetchingDownloadAddress
                          ? "解析中 · " + root.statusText : root.statusText
                    color: root.statusText.indexOf("失败") >= 0
                           || root.statusText.indexOf("错误") >= 0
                           ? PluginTheme.danger : PluginTheme.mutedText
                    font.family: PluginTheme.fontFamily
                    font.pixelSize: PluginTheme.smallFontSize
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    Behavior on color {
                        ColorAnimation {
                            duration: PluginTheme.animatedColorTransitionMs
                            easing.type: Easing.InOutCubic
                        }
                    }
                }
            }
        }

        Row {
            id: optionsRow
            objectName: "ytbDownloadOptionsRow"
            x: coverSurface.x
            width: Math.max(0, parent.width - x)
            height: root.optionsHeight
            spacing: PluginTheme.dp(4)
            readonly property int subtitleWidth: Math.min(
                                                     PluginTheme.dp(190),
                                                     Math.floor(width * 0.40))

            AppFormRow {
                width: Math.max(0, parent.width - parent.subtitleWidth - parent.spacing
                                - (root.showTaskActions ? taskActions.width + parent.spacing : 0))
                height: parent.height
                label: "画质"
                autoLabelWidth: true

                AppSelect {
                    objectName: "ytbQualitySelect"
                    anchors.fill: parent
                    model: root.safeQualityRows
                    textRole: "label"
                    emptyOptionText: "未解析"
                    controlled: true
                    currentIndex: root.qualityIndex
                    enabled: root.safeQualityRows.length > 0 && !root.resolving
                             && !root.operationLocked
                    onActivated: function(index) {
                        root.qualitySelected(root.taskId, index)
                    }
                }
            }

            AppFormRow {
                width: parent.subtitleWidth
                height: parent.height
                label: "字幕"
                autoLabelWidth: true

                AppSelect {
                    objectName: "ytbSubtitleSelect"
                    anchors.fill: parent
                    model: root.safeSubtitleRows
                    textRole: "label"
                    emptyOptionText: root.subtitleEmptyOptionText
                    controlled: true
                    currentIndex: root.subtitleIndex
                    enabled: root.safeSubtitleRows.length > 1 && !root.resolving
                             && !root.operationLocked
                    onActivated: function(index) {
                        root.subtitleSelected(root.taskId, index)
                    }
                }
            }

            Row {
                id: taskActions
                objectName: "ytbTaskActions"
                height: optionsRow.height
                spacing: optionsRow.spacing
                visible: root.showTaskActions
                IconButton {
                    objectName: "ytbTaskToggleDownload"
                    outlineGhost: true
                    width: optionsRow.height
                    height: optionsRow.height
                    iconName: root.actionText === "重新解析" ? "update"
                              : root.actionText === "暂停" ? "pause" : "play"
                    sourceOverride: iconName === "update" ? "" : Qt.resolvedUrl("icons/" + PluginTheme.mode
                                                   + "/" + iconName + ".png")
                    tooltip: root.actionText
                    enabled: root.actionEnabled
                    onClicked: root.actionRequested(root.taskId)
                }
                IconButton {
                    objectName: "ytbTaskRemove"
                    outlineGhost: true
                    width: optionsRow.height
                    height: optionsRow.height
                    iconName: "close"
                    tooltip: "删除"
                    onClicked: root.removeRequested(root.taskId)
                }
            }
        }
    }
}
