pragma ComponentBehavior: Bound

import QtQuick 2.15
import SP.Plugin 1.0

Rectangle {
    id: root
    objectName: "ytbSideNavRail"

    property int currentIndex: 0
    property int queueBadgeCount: 0
    property int presetBadgeCount: 0

    readonly property var navItems: [
        {"title": "频道列表", "index": 0},
        {"title": "预设管理", "index": 1},
        {"title": "下载队列", "index": 2},
        {"title": "设置", "index": 3}
    ]

    signal tabSelected(int index)

    implicitWidth: PluginTheme.dp(112)
    color: PluginTheme.surface
    border.color: PluginTheme.border
    border.width: PluginTheme.physicalPixel
    radius: PluginTheme.dp(4)

    Column {
        anchors.fill: parent
        anchors.margins: PluginTheme.dp(6)
        spacing: PluginTheme.dp(6)

        Repeater {
            model: root.navItems

            delegate: Rectangle {
                id: navItem
                required property var modelData
                readonly property int itemIndex: Number(modelData.index || 0)
                readonly property bool active: root.currentIndex === itemIndex
                readonly property int badgeCount: itemIndex === 2 ? root.queueBadgeCount
                                                : itemIndex === 1 ? root.presetBadgeCount : 0

                width: parent.width
                height: PluginTheme.controlHeight + PluginTheme.dp(4)
                radius: PluginTheme.dp(4)
                color: active ? PluginTheme.field
                              : (navMouse.containsMouse ? Qt.rgba(PluginTheme.text.r, PluginTheme.text.g, PluginTheme.text.b, 0.06) : "transparent")
                border.color: active ? PluginTheme.border : "transparent"
                border.width: PluginTheme.physicalPixel

                Rectangle {
                    visible: navItem.active
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: PluginTheme.dp(4) }
                    width: PluginTheme.dp(3)
                    radius: width / 2
                    color: PluginTheme.accent
                }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: PluginTheme.dp(12)
                    anchors.rightMargin: PluginTheme.dp(8)
                    spacing: PluginTheme.dp(6)

                    Text {
                        width: Math.max(0, parent.width - (badgeRect.visible ? badgeRect.width + parent.spacing : 0))
                        height: parent.height
                        text: String(navItem.modelData.title || "")
                        color: PluginTheme.text
                        font.family: PluginTheme.fontFamily
                        font.pixelSize: PluginTheme.controlFontSize
                        font.bold: navItem.active
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        id: badgeRect
                        visible: navItem.badgeCount > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(PluginTheme.dp(18), badgeText.implicitWidth + PluginTheme.dp(8))
                        height: PluginTheme.dp(18)
                        radius: height / 2
                        color: PluginTheme.surface
                        border.color: PluginTheme.border
                        border.width: PluginTheme.physicalPixel

                        Text {
                            id: badgeText
                            anchors.centerIn: parent
                            text: navItem.badgeCount > 99 ? "99+" : String(navItem.badgeCount)
                            color: PluginTheme.mutedText
                            font.family: PluginTheme.fontFamily
                            font.pixelSize: Math.max(10, PluginTheme.controlFontSize - 2)
                        }
                    }
                }

                MouseArea {
                    id: navMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.tabSelected(navItem.itemIndex)
                }
            }
        }
    }
}
