pragma ComponentBehavior: Bound

import QtQuick 2.15
import QtQuick.Controls 2.15
import SP.Plugin 1.0

Item {
    id: root
    objectName: "ytbSettingsPanel"

    property string routeValue: "second"
    property var routeOptions: []
    property bool unifiedProxy: true
    property string saveDirectoryPath: ""
    property int maxConcurrentDownloads: 3
    property int unifiedQualityHeight: 720
    property var unifiedQualityOptions: []
    property int channelMaxVideos: 30
    property int channelRecentDays: 0
    property int downloadedRecordCount: 0
    property bool routeSwitchLocked: false

    readonly property var channelLimitOptions: [
        {"label": "最新 10 个", "value": 10},
        {"label": "最新 20 个", "value": 20},
        {"label": "最新 30 个（默认，省流量）", "value": 30},
        {"label": "最新 50 个", "value": 50},
        {"label": "最新 100 个", "value": 100},
        {"label": "最新 200 个", "value": 200},
        {"label": "全部（不限制）", "value": 0}
    ]

    readonly property var channelDaysOptions: [
        {"label": "不限制（显示全部）", "value": 0},
        {"label": "最近 1 天内未下载", "value": 1},
        {"label": "最近 3 天内未下载", "value": 3},
        {"label": "最近 7 天内未下载", "value": 7},
        {"label": "最近 14 天内未下载", "value": 14},
        {"label": "最近 30 天内未下载", "value": 30}
    ]

    readonly property var concurrencyOptions: [
        {"label": "1 个并发", "value": 1},
        {"label": "2 个并发", "value": 2},
        {"label": "3 个并发（推荐）", "value": 3},
        {"label": "4 个并发", "value": 4},
        {"label": "5 个并发", "value": 5},
        {"label": "6 个并发", "value": 6},
        {"label": "8 个并发", "value": 8}
    ]

    signal routeChanged(string route)
    signal unifiedProxyToggled(bool enabled)
    signal chooseDirectoryRequested()
    signal copyDirectoryRequested()
    signal concurrencyChanged(int count)
    signal defaultQualityChanged(int height)
    signal channelMaxVideosSelected(int limit)
    signal channelRecentDaysSelected(int days)
    signal clearDownloadedHistoryRequested()

    function optionIndexByValue(options, val, fallbackIndex) {
        const target = Number(val)
        for (let i = 0; i < options.length; ++i) {
            if (Number(options[i].value) === target)
                return i
        }
        return fallbackIndex
    }

    function routeIndex(value) {
        const target = String(value || "second")
        for (let i = 0; i < root.routeOptions.length; ++i) {
            if (String(root.routeOptions[i].value || "") === target)
                return i
        }
        return 0
    }

    function concurrencyIndex(count) {
        const target = Number(count || 3)
        for (let i = 0; i < root.concurrencyOptions.length; ++i) {
            if (Number(root.concurrencyOptions[i].value || 0) === target)
                return i
        }
        return 2
    }

    function qualityIndex(height) {
        const target = Number(height || 0)
        for (let i = 0; i < root.unifiedQualityOptions.length; ++i) {
            if (Number(root.unifiedQualityOptions[i].height || 0) === target)
                return i
        }
        return 0
    }

    Flickable {
        id: settingsFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: settingsCol.implicitHeight + PluginTheme.dp(12)
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: AppScrollBar {
            policy: settingsFlick.contentHeight > settingsFlick.height
                    ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        }

        Column {
            id: settingsCol
            width: Math.max(0, settingsFlick.width - PluginTheme.dp(10))
            spacing: PluginTheme.dp(10)

            // 1. 网络与代理设置
            Rectangle {
                width: parent.width
                height: networkCol.implicitHeight + PluginTheme.dp(20)
                color: PluginTheme.surface
                border.color: PluginTheme.border
                border.width: PluginTheme.physicalPixel
                radius: PluginTheme.dp(4)

                Column {
                    id: networkCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: PluginTheme.dp(10) }
                    spacing: PluginTheme.dp(8)

                    Text {
                        text: "网络与代理设置"
                        color: PluginTheme.text
                        font.family: PluginTheme.fontFamily
                        font.pixelSize: PluginTheme.controlFontSize + 1
                        font.bold: true
                    }

                    AppFormRow {
                        width: parent.width
                        height: PluginTheme.controlHeight
                        label: "默认代理线路"
                        labelWidth: PluginTheme.dp(96)

                        AppSelect {
                            id: settingsRouteSelect
                            objectName: "ytbSettingsRouteSelect"
                            anchors.fill: parent
                            model: root.routeOptions
                            textRole: "label"
                            controlled: true
                            currentIndex: root.routeIndex(root.routeValue)
                            enabled: !root.routeSwitchLocked
                            onActivated: function(index) {
                                root.routeChanged(String(root.routeOptions[index].value || "second"))
                            }
                        }
                    }

                    AppCheckBox {
                        id: settingsUnifiedProxy
                        objectName: "ytbSettingsUnifiedProxy"
                        height: PluginTheme.controlHeight
                        checked: root.unifiedProxy
                        text: "批量任务统一使用以上代理线路（取消勾选可为单条视频单独选线）"
                        onToggled: root.unifiedProxyToggled(checked)
                    }
                }
            }

            // 2. 存储与目录设置
            Rectangle {
                width: parent.width
                height: storageCol.implicitHeight + PluginTheme.dp(20)
                color: PluginTheme.surface
                border.color: PluginTheme.border
                border.width: PluginTheme.physicalPixel
                radius: PluginTheme.dp(4)

                Column {
                    id: storageCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: PluginTheme.dp(10) }
                    spacing: PluginTheme.dp(8)

                    Text {
                        text: "存储路径设置"
                        color: PluginTheme.text
                        font.family: PluginTheme.fontFamily
                        font.pixelSize: PluginTheme.controlFontSize + 1
                        font.bold: true
                    }

                    AppFormRow {
                        width: parent.width
                        height: PluginTheme.controlHeight
                        label: "视频保存目录"
                        labelWidth: PluginTheme.dp(96)

                        Row {
                            anchors.fill: parent
                            spacing: PluginTheme.dp(6)

                            AppTextField {
                                id: settingsSaveDirField
                                objectName: "ytbSettingsSaveDirectory"
                                width: Math.max(0, parent.width - chooseBtn.width - copyBtn.width - parent.spacing * 2)
                                height: parent.height
                                readOnly: true
                                text: root.saveDirectoryPath
                                placeholderText: "未选择（默认由 SP 宿主决定）"
                                floatingPlaceholder: false
                            }

                            AppButton {
                                id: copyBtn
                                width: PluginTheme.dp(56)
                                height: parent.height
                                text: "复制"
                                outlineGhost: true
                                enabled: root.saveDirectoryPath.length > 0
                                onClicked: root.copyDirectoryRequested()
                            }

                            AppButton {
                                id: chooseBtn
                                width: PluginTheme.dp(64)
                                height: parent.height
                                text: "选择"
                                primary: true
                                onClicked: root.chooseDirectoryRequested()
                            }
                        }
                    }
                }
            }

            // 3. 下载器与画质设置
            Rectangle {
                width: parent.width
                height: dlCol.implicitHeight + PluginTheme.dp(20)
                color: PluginTheme.surface
                border.color: PluginTheme.border
                border.width: PluginTheme.physicalPixel
                radius: PluginTheme.dp(4)

                Column {
                    id: dlCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: PluginTheme.dp(10) }
                    spacing: PluginTheme.dp(8)

                    Text {
                        text: "下载器与画质偏好"
                        color: PluginTheme.text
                        font.family: PluginTheme.fontFamily
                        font.pixelSize: PluginTheme.controlFontSize + 1
                        font.bold: true
                    }

                    AppFormRow {
                        width: parent.width
                        height: PluginTheme.controlHeight
                        label: "同时下载并发"
                        labelWidth: PluginTheme.dp(96)

                        AppSelect {
                            id: concurrencySelect
                            objectName: "ytbSettingsConcurrency"
                            anchors.fill: parent
                            model: root.concurrencyOptions
                            textRole: "label"
                            controlled: true
                            currentIndex: root.concurrencyIndex(root.maxConcurrentDownloads)
                            onActivated: function(index) {
                                root.concurrencyChanged(Number(root.concurrencyOptions[index].value || 3))
                            }
                        }
                    }

                    AppFormRow {
                        width: parent.width
                        height: PluginTheme.controlHeight
                        label: "默认统一画质"
                        labelWidth: PluginTheme.dp(96)

                        AppSelect {
                            id: defaultQualitySelect
                            objectName: "ytbSettingsDefaultQuality"
                            anchors.fill: parent
                            model: root.unifiedQualityOptions
                            textRole: "label"
                            controlled: true
                            currentIndex: root.qualityIndex(root.unifiedQualityHeight)
                            onActivated: function(index) {
                                root.defaultQualityChanged(Number(root.unifiedQualityOptions[index].height || 0))
                            }
                        }
                    }
                }
            }

            // 3.5 频道获取与未下载筛选设置
            Rectangle {
                width: parent.width
                height: channelCtrlCol.implicitHeight + PluginTheme.dp(20)
                color: PluginTheme.surface
                border.color: PluginTheme.border
                border.width: PluginTheme.physicalPixel
                radius: PluginTheme.dp(4)

                Column {
                    id: channelCtrlCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: PluginTheme.dp(10) }
                    spacing: PluginTheme.dp(8)

                    Text {
                        text: "频道获取与未下载筛选"
                        color: PluginTheme.text
                        font.family: PluginTheme.fontFamily
                        font.pixelSize: PluginTheme.controlFontSize + 1
                        font.bold: true
                    }

                    AppFormRow {
                        width: parent.width
                        height: PluginTheme.controlHeight
                        label: "单次获取上限"
                        labelWidth: PluginTheme.dp(96)

                        AppSelect {
                            id: channelLimitSelect
                            objectName: "ytbSettingsChannelLimit"
                            anchors.fill: parent
                            model: root.channelLimitOptions
                            textRole: "label"
                            controlled: true
                            currentIndex: root.optionIndexByValue(root.channelLimitOptions, root.channelMaxVideos, 2)
                            onActivated: function(index) {
                                root.channelMaxVideosSelected(Number(root.channelLimitOptions[index].value))
                            }
                        }
                    }

                    AppFormRow {
                        width: parent.width
                        height: PluginTheme.controlHeight
                        label: "未下载天数"
                        labelWidth: PluginTheme.dp(96)

                        Row {
                            anchors.fill: parent
                            spacing: PluginTheme.dp(6)

                            AppSelect {
                                id: channelDaysSelect
                                objectName: "ytbSettingsChannelDays"
                                width: Math.max(0, parent.width - clearHistoryBtn.width - parent.spacing)
                                height: parent.height
                                model: root.channelDaysOptions
                                textRole: "label"
                                controlled: true
                                currentIndex: root.optionIndexByValue(root.channelDaysOptions, root.channelRecentDays, 0)
                                onActivated: function(index) {
                                    root.channelRecentDaysSelected(Number(root.channelDaysOptions[index].value))
                                }
                            }

                            AppButton {
                                id: clearHistoryBtn
                                height: parent.height
                                text: "清空已下载(" + root.downloadedRecordCount + ")"
                                outlineGhost: true
                                enabled: root.downloadedRecordCount > 0
                                horizontalPadding: PluginTheme.dp(8)
                                onClicked: root.clearDownloadedHistoryRequested()
                            }
                        }
                    }
                }
            }

            // 4. 插件与本地组件说明
            Rectangle {
                width: parent.width
                height: infoCol.implicitHeight + PluginTheme.dp(20)
                color: PluginTheme.surface
                border.color: PluginTheme.border
                border.width: PluginTheme.physicalPixel
                radius: PluginTheme.dp(4)

                Column {
                    id: infoCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: PluginTheme.dp(10) }
                    spacing: PluginTheme.dp(4)

                    Text {
                        text: "组件与版本说明"
                        color: PluginTheme.text
                        font.family: PluginTheme.fontFamily
                        font.pixelSize: PluginTheme.controlFontSize + 1
                        font.bold: true
                    }

                    Text {
                        width: parent.width
                        text: "插件版本：v1.42（sp-ytb-download-v1）\n解析策略：优先在线解析，失败时自动回退本地 yt-dlp + QuickJS。\n混流策略：仅分离音视频画质在下载前按需准备 FFmpeg，全部网络请求与断点下载由 SP 宿主托管。"
                        color: PluginTheme.mutedText
                        font.family: PluginTheme.fontFamily
                        font.pixelSize: Math.max(11, PluginTheme.controlFontSize - 1)
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }
    }
}
