pragma ComponentBehavior: Bound

import QtQuick 2.15
import QtQuick.Controls 2.15
import SP.Plugin 1.0

Dialog {
    id: root
    modal: true
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    leftPadding: PluginTheme.dp(14)
    rightPadding: PluginTheme.dp(14)
    topPadding: PluginTheme.dp(4)
    bottomPadding: PluginTheme.dp(8)

    background: Rectangle {
        color: PluginTheme.surface
        border.color: PluginTheme.border
        border.width: PluginTheme.physicalPixel
        radius: PluginTheme.dp(8)
    }

    header: Item {
        implicitHeight: PluginTheme.controlHeight + PluginTheme.dp(14)

        Text {
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: PluginTheme.dp(14)
                rightMargin: PluginTheme.dp(14)
            }
            text: root.title
            color: PluginTheme.text
            font.family: PluginTheme.fontFamily
            font.pixelSize: PluginTheme.controlFontSize + 1
            font.bold: true
            elide: Text.ElideRight
        }
    }

    footer: Item {
        implicitHeight: PluginTheme.controlHeight + PluginTheme.dp(16)

        Row {
            anchors {
                right: parent.right
                verticalCenter: parent.verticalCenter
                rightMargin: PluginTheme.dp(14)
            }
            spacing: PluginTheme.dp(8)

            AppButton {
                text: "取消"
                outlineGhost: true
                onClicked: root.reject()
            }

            AppButton {
                text: "确定"
                primary: true
                onClicked: root.accept()
            }
        }
    }
}
