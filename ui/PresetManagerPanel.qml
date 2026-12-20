pragma ComponentBehavior: Bound

import QtQuick 2.15
import QtQuick.Controls 2.15
import SP.Plugin 1.0
import "ChannelPresetData.js" as ChannelInput

Item {
    id: root
    objectName: "ytbPresetManagerPanel"

    required property var presetStore
    property var clipboardTextProvider: function() { return "" }
    property var copyTextProvider: function(text) { return false }

    property string searchQuery: ""
    property var selectedUrls: []
    property string lastSelectedUrl: ""
    property string selectedGroupId: ""
    property var contextRow: ({})

    // Drag-and-drop state for moving links into groups
    property bool dragActive: false
    property var dragUrls: []
    property string dropTargetGroupId: ""
    property real dragOverlayX: 0
    property real dragOverlayY: 0

    signal parsePresetRequested(string url)
    signal statusMessage(string message)
    signal exportPresetsRequested()
    signal importPresetsRequested()

    function linkKindLabel(url) {
        const text = String(url || "")
        if (/[?&]list=/.test(text))
            return "清单"
        if (ChannelInput.canonicalUrl([text]).length > 0)
            return "频道"
        return "视频"
    }

    function routeBadgeText(route) {
        if (route === "front")
            return "一级"
        if (route === "second")
            return "二级"
        return ""
    }

    function isUrlSelected(url) {
        return root.selectedUrls.indexOf(String(url || "")) >= 0
    }

    function selectSingleUrl(url) {
        const key = String(url || "")
        root.selectedGroupId = ""
        root.selectedUrls = key ? [key] : []
        root.lastSelectedUrl = key
    }

    function toggleUrlSelection(url) {
        const key = String(url || "")
        if (!key)
            return
        root.selectedGroupId = ""
        const next = root.selectedUrls.slice()
        const idx = next.indexOf(key)
        if (idx >= 0)
            next.splice(idx, 1)
        else
            next.push(key)
        root.selectedUrls = next
        root.lastSelectedUrl = key
    }

    function selectUrlRange(targetUrl) {
        const target = String(targetUrl || "")
        const anchor = String(root.lastSelectedUrl || "")
        const links = root.displayRows.filter(r => String(r.kind || "link") !== "group").map(r => String(r.url || ""))
        const startIdx = links.indexOf(anchor)
        const endIdx = links.indexOf(target)
        if (startIdx < 0 || endIdx < 0) {
            root.selectSingleUrl(target)
            return
        }
        const lo = Math.min(startIdx, endIdx)
        const hi = Math.max(startIdx, endIdx)
        root.selectedGroupId = ""
        root.selectedUrls = links.slice(lo, hi + 1)
    }

    function findDropGroupAtListPoint(listX, listY) {
        if (listX < 0 || listX > presetListView.width || listY < 0 || listY > presetListView.height)
            return ""
        const item = presetListView.itemAt(listX, listY + presetListView.contentY)
        if (!item || !item.isGroup)
            return ""
        return String(item.modelData.id || "")
    }

    readonly property var displayRows: {
        const q = String(root.searchQuery || "").trim().toLowerCase()
        if (!q)
            return root.presetStore ? root.presetStore.rows : []
        const entries = root.presetStore ? (root.presetStore.entries || []) : []
        const result = []
        for (const entry of entries) {
            if (entry.kind === "group") {
                const groupName = String(entry.name || "").toLowerCase()
                const children = entries.filter(item => item.parent === entry.id)
                const matchedChildren = children.filter(item =>
                    String(item.alias || "").toLowerCase().indexOf(q) >= 0
                    || String(item.url || "").toLowerCase().indexOf(q) >= 0
                )
                if (groupName.indexOf(q) >= 0 || matchedChildren.length > 0) {
                    result.push(root.presetStore.row(entry, 0, true))
                    const list = groupName.indexOf(q) >= 0 ? children : matchedChildren
                    for (const child of list)
                        result.push(root.presetStore.row(child, 1, false))
                }
            } else if (!entry.parent) {
                const alias = String(entry.alias || "").toLowerCase()
                const url = String(entry.url || "").toLowerCase()
                if (alias.indexOf(q) >= 0 || url.indexOf(q) >= 0)
                    result.push(root.presetStore.row(entry, 0, false))
            }
        }
        return result
    }

    function buildRouteSubmenu(currentRoute) {
        return [
            {"text": "跟随全局设置", "action": "set_route:", "available": String(currentRoute || "").length > 0},
            {"text": "一级代理", "action": "set_route:front", "available": currentRoute !== "front"},
            {"text": "二级代理", "action": "set_route:second", "available": currentRoute !== "second"}
        ]
    }

    function buildLinkMenuActions(row) {
        const url = String(row.url || "")
        const multiCount = root.isUrlSelected(url) && root.selectedUrls.length > 1 ? root.selectedUrls.length : 0
        const currentParent = String(row.parent || "")
        const currentRoute = String(row.route || "")
        const groups = root.presetStore ? (root.presetStore.groups || []) : []
        const moveChildren = [
            {"text": "移出分组（放到顶层）", "action": "move_group:", "available": multiCount > 1 || currentParent.length > 0}
        ]
        for (let i = 0; i < groups.length; ++i) {
            const g = groups[i]
            const gid = String(g.id || "")
            moveChildren.push({
                "text": String(g.name || "未命名分组"),
                "action": "move_group:" + gid,
                "available": multiCount > 1 || currentParent !== gid
            })
        }
        const actions = []
        const isMarked = row.marked === true
        const isBookmarked = row.bookmark === true
        if (multiCount > 1) {
            actions.push({"text": "标记所选 " + multiCount + " 项为已下载 (✓)", "action": "mark_selected", "available": true})
            actions.push({"text": "取消所选 " + multiCount + " 项标记", "action": "unmark_selected", "available": true})
            actions.push({"text": "将所选 " + multiCount + " 项移动到分组", "children": moveChildren})
            actions.push({"text": "删除所选 " + multiCount + " 项", "action": "delete_selected", "available": true})
            actions.push({"separator": true})
        }
        actions.push({"text": "立即解析", "action": "parse", "available": true})
        if (multiCount <= 1) {
            actions.push({"text": isMarked ? "取消已下载标记 (✓)" : "标记为已下载 (✓)", "action": isMarked ? "unmark_link" : "mark_link", "available": true})
            actions.push({"text": isBookmarked ? "取消「上次停这」书签 (⚑)" : "设为「上次停这」书签 (⚑)", "action": "toggle_bookmark", "available": true})
        }
        actions.push({"text": "重命名 / 设置别名", "action": "rename_link", "available": true})
        actions.push({"text": "修改 / 编辑链接", "action": "edit_link", "available": true})
        actions.push({"text": "代理线路", "children": root.buildRouteSubmenu(currentRoute)})
        if (multiCount <= 1) {
            actions.push({"separator": true})
            actions.push({"text": "移动到分组", "children": moveChildren})
            actions.push({"text": "排序操作", "children": [
                {"text": "置顶", "action": "move_top", "available": true},
                {"text": "上移一位", "action": "move_up", "available": true},
                {"text": "下移一位", "action": "move_down", "available": true}
            ]})
        }
        actions.push({"separator": true})
        actions.push({"text": "复制链接", "action": "copy_link", "available": true})
        actions.push({"text": "删除", "action": "delete_link", "available": true})
        return actions
    }

    function buildGroupMenuActions(row) {
        return [
            {"text": "向此分组添加链接", "action": "add_to_group", "available": true},
            {"text": "重命名分组", "action": "rename_group", "available": true},
            {"text": row.expanded ? "折叠分组" : "展开分组", "action": "toggle_group", "available": true},
            {"text": "代理线路", "children": root.buildRouteSubmenu(String(row.route || ""))},
            {"text": "分组排序", "children": [
                {"text": "置顶分组", "action": "move_top", "available": true},
                {"text": "上移分组", "action": "move_up", "available": true},
                {"text": "下移分组", "action": "move_down", "available": true}
            ]},
            {"separator": true},
            {"text": "清除本组已下载标记", "action": "clear_group_marks", "available": true},
            {"text": "清除全部标记与书签", "action": "clear_all_marks", "available": true},
            {"separator": true},
            {"text": "删除分组（保留组内链接）", "action": "delete_group", "available": true}
        ]
    }

    function handleContextAction(actionObj) {
        const action = typeof actionObj === "string"
                ? actionObj : String((actionObj && actionObj.action) || "")
        const row = root.contextRow || ({})
        const id = String(row.id || row.url || "")
        const url = String(row.url || "")
        if (!action.length)
            return
        if (action === "parse") {
            root.parsePresetRequested(url)
        } else if (action === "rename_link") {
            root.openRenameLinkDialog(row)
        } else if (action === "edit_link") {
            root.openEditLinkDialog(row)
        } else if (action.indexOf("set_route:") === 0) {
            const targetRoute = action.slice("set_route:".length)
            root.presetStore.setRoute(id, targetRoute)
            root.statusMessage(targetRoute === "front" ? "已将该条目线路设为一级代理"
                               : targetRoute === "second" ? "已将该条目线路设为二级代理"
                               : "已恢复跟随全局代理设置")
        } else if (action.indexOf("move_group:") === 0) {
            const targetGroup = action.slice("move_group:".length)
            const urls = root.isUrlSelected(url) && root.selectedUrls.length > 1
                    ? root.selectedUrls : [url]
            root.presetStore.moveManyToGroup(urls, targetGroup)
            root.statusMessage("已移动 " + urls.length + " 条链接")
        } else if (action === "mark_link") {
            root.presetStore.setMarkedMany([url], true)
            root.statusMessage("已标记为已下载 (✓)")
        } else if (action === "unmark_link") {
            root.presetStore.setMarkedMany([url], false)
            root.statusMessage("已取消已下载标记")
        } else if (action === "mark_selected") {
            if (root.presetStore.setMarkedMany(root.selectedUrls, true))
                root.statusMessage("已标记所选 " + root.selectedUrls.length + " 项为已下载 (✓)")
        } else if (action === "unmark_selected") {
            if (root.presetStore.setMarkedMany(root.selectedUrls, false))
                root.statusMessage("已取消所选 " + root.selectedUrls.length + " 项标记")
        } else if (action === "toggle_bookmark") {
            root.presetStore.toggleBookmark(url)
            root.statusMessage(row.bookmark === true ? "已取消进度书签" : "已设为「上次停这」进度书签 (⚑)")
        } else if (action === "clear_group_marks") {
            root.presetStore.clearMarks(id)
            root.statusMessage("已清除本组已下载标记")
        } else if (action === "clear_all_marks") {
            root.presetStore.clearMarks()
            root.statusMessage("已清除全部标记与书签")
        } else if (action === "delete_selected") {
            const count = root.selectedUrls.length
            if (root.presetStore.removeMany(root.selectedUrls)) {
                root.selectedUrls = []
                root.statusMessage("已删除所选 " + count + " 条预设")
            }
        } else if (action === "move_top") {
            root.presetStore.moveToTop(id)
        } else if (action === "move_up") {
            root.presetStore.moveStep(id, -1)
        } else if (action === "move_down") {
            root.presetStore.moveStep(id, 1)
        } else if (action === "copy_link") {
            root.copyTextProvider(url)
            root.statusMessage("已复制预设链接")
        } else if (action === "delete_link") {
            root.presetStore.remove(url)
            root.selectedUrls = root.selectedUrls.filter(u => u !== url)
            root.statusMessage("已删除预设链接")
        } else if (action === "add_to_group") {
            root.openAddLinkDialog(id)
        } else if (action === "rename_group") {
            root.openRenameGroupDialog(row)
        } else if (action === "toggle_group") {
            root.presetStore.toggle(id)
        } else if (action === "delete_group") {
            root.presetStore.remove(id)
            if (root.selectedGroupId === id)
                root.selectedGroupId = ""
            root.statusMessage("已删除分组，组内链接已保留到顶层")
        }
    }

    function openAddLinkDialog(targetGroupId) {
        addLinkDialog.targetGroupId = String(targetGroupId || "")
        addLinkUrlField.text = ""
        addLinkAliasField.text = ""
        addLinkDialog.open()
    }

    function openRenameLinkDialog(row) {
        renameLinkDialog.targetUrl = String(row.url || "")
        renameLinkField.text = String(row.alias || "")
        renameLinkDialog.open()
    }

    function openEditLinkDialog(row) {
        editLinkDialog.oldUrl = String(row.url || "")
        editLinkUrlField.text = String(row.url || "")
        editLinkAliasField.text = String(row.alias || "")
        editLinkDialog.open()
    }

    function openRenameGroupDialog(row) {
        renameGroupDialog.targetGroupId = String(row.id || "")
        renameGroupField.text = String(row.name || "")
        renameGroupDialog.open()
    }

    Column {
        anchors.fill: parent
        spacing: PluginTheme.dp(8)

        // 顶部操作栏：搜索 + 添加链接 + 新建分组 + 导出 + 导入
        Row {
            id: presetToolbar
            width: parent.width
            height: PluginTheme.controlHeight
            spacing: PluginTheme.dp(6)

            AppTextField {
                id: searchField
                objectName: "ytbPresetSearchField"
                width: Math.max(0, parent.width - addLinkBtn.width - addGroupBtn.width
                                - exportBtn.width - importBtn.width - parent.spacing * 4)
                height: parent.height
                placeholderText: "搜索预设名称、分组或链接..."
                floatingPlaceholder: false
                onTextChanged: root.searchQuery = text
            }

            AppButton {
                id: addLinkBtn
                objectName: "ytbPresetAddLinkBtn"
                height: parent.height
                text: "+ 添加链接"
                primary: true
                horizontalPadding: PluginTheme.dp(8)
                onClicked: root.openAddLinkDialog("")
            }

            AppButton {
                id: addGroupBtn
                objectName: "ytbPresetAddGroupBtn"
                height: parent.height
                text: "+ 新建分组"
                outlineGhost: true
                horizontalPadding: PluginTheme.dp(8)
                onClicked: {
                    newGroupField.text = ""
                    newGroupDialog.open()
                }
            }

            AppButton {
                id: exportBtn
                objectName: "ytbPresetExportBtn"
                height: parent.height
                text: "导出"
                outlineGhost: true
                horizontalPadding: PluginTheme.dp(8)
                onClicked: root.exportPresetsRequested()
            }

            AppButton {
                id: importBtn
                objectName: "ytbPresetImportBtn"
                height: parent.height
                text: "导入"
                outlineGhost: true
                horizontalPadding: PluginTheme.dp(8)
                onClicked: root.importPresetsRequested()
            }
        }

        // 列表容器
        Rectangle {
            width: parent.width
            height: Math.max(0, parent.height - presetToolbar.height - parent.spacing)
            color: PluginTheme.surface
            border.color: PluginTheme.border
            border.width: PluginTheme.physicalPixel
            radius: PluginTheme.dp(4)

            ListView {
                id: presetListView
                objectName: "ytbPresetListView"
                anchors.fill: parent
                anchors.margins: PluginTheme.dp(4)
                model: root.displayRows
                spacing: PluginTheme.dp(4)
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: AppScrollBar {
                    policy: presetListView.contentHeight > presetListView.height
                            ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                }

                delegate: Rectangle {
                    id: presetRowCard
                    required property var modelData
                    readonly property bool isGroup: String(modelData.kind || "link") === "group"
                    readonly property int depth: Number(modelData.depth || 0)
                    readonly property string rowId: String(modelData.id || modelData.url || "")
                    readonly property bool selected: isGroup
                            ? root.selectedGroupId === rowId
                            : root.isUrlSelected(String(modelData.url || ""))
                    readonly property bool dropHighlighted: root.dragActive && isGroup
                            && root.dropTargetGroupId === rowId
                    readonly property string routeTag: root.routeBadgeText(String(modelData.route || ""))

                    width: Math.max(0, presetListView.width - PluginTheme.dp(8))
                    height: isGroup ? PluginTheme.controlHeight + PluginTheme.dp(4)
                                    : PluginTheme.dp(46)
                    radius: PluginTheme.dp(4)
                    // Highlighted fill color when selected (or drop target during drag)
                    color: dropHighlighted ? Qt.rgba(0.22, 0.65, 0.42, 0.32)
                           : selected ? Qt.rgba(0.22, 0.48, 0.85, 0.28)
                           : (rowMouse.containsMouse ? PluginTheme.field : PluginTheme.surface)
                    border.color: dropHighlighted ? PluginTheme.text
                                  : (isGroup && !selected ? PluginTheme.border : "transparent")
                    border.width: PluginTheme.physicalPixel

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        property real pressY: 0
                        property real pressX: 0
                        property bool draggingCandidate: false

                        onPressed: function(mouse) {
                            if (mouse.button === Qt.LeftButton && !presetRowCard.isGroup) {
                                pressX = mouse.x
                                pressY = mouse.y
                                draggingCandidate = true
                            } else {
                                draggingCandidate = false
                            }
                        }

                        onPositionChanged: function(mouse) {
                            if (!draggingCandidate || !(mouse.buttons & Qt.LeftButton))
                                return
                            if (!root.dragActive) {
                                if (Math.abs(mouse.y - pressY) < 8 && Math.abs(mouse.x - pressX) < 8)
                                    return
                                const url = String(presetRowCard.modelData.url || "")
                                root.dragUrls = root.isUrlSelected(url) && root.selectedUrls.length > 0
                                        ? root.selectedUrls.slice() : [url]
                                root.dragActive = true
                            }
                            const listPt = rowMouse.mapToItem(presetListView, mouse.x, mouse.y)
                            const rootPt = rowMouse.mapToItem(root, mouse.x, mouse.y)
                            root.dragOverlayX = rootPt.x + PluginTheme.dp(12)
                            root.dragOverlayY = rootPt.y + PluginTheme.dp(12)
                            root.dropTargetGroupId = root.findDropGroupAtListPoint(listPt.x, listPt.y)
                        }

                        onReleased: function(mouse) {
                            if (root.dragActive) {
                                const targetGroup = root.dropTargetGroupId
                                const urls = root.dragUrls.slice()
                                root.dragActive = false
                                root.dragUrls = []
                                root.dropTargetGroupId = ""
                                draggingCandidate = false
                                if (targetGroup.length > 0 && urls.length > 0) {
                                    root.presetStore.moveManyToGroup(urls, targetGroup)
                                    root.statusMessage("已将 " + urls.length + " 条链接拖入分组")
                                }
                                return
                            }
                            draggingCandidate = false
                        }

                        onCanceled: {
                            draggingCandidate = false
                            root.dragActive = false
                            root.dragUrls = []
                            root.dropTargetGroupId = ""
                        }

                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                if (presetRowCard.isGroup) {
                                    root.selectedGroupId = presetRowCard.rowId
                                } else {
                                    const url = String(presetRowCard.modelData.url || "")
                                    if (!root.isUrlSelected(url))
                                        root.selectSingleUrl(url)
                                }
                                root.contextRow = presetRowCard.modelData
                                const actions = presetRowCard.isGroup
                                        ? root.buildGroupMenuActions(presetRowCard.modelData)
                                        : root.buildLinkMenuActions(presetRowCard.modelData)
                                contextMenu.openForActionsAtItem(actions, rowMouse, mouse.x, mouse.y)
                                return
                            }
                            if (presetRowCard.isGroup) {
                                root.selectedGroupId = presetRowCard.rowId
                                root.presetStore.toggle(String(presetRowCard.modelData.id || ""))
                            } else {
                                const url = String(presetRowCard.modelData.url || "")
                                if (mouse.modifiers & Qt.ControlModifier)
                                    root.toggleUrlSelection(url)
                                else if (mouse.modifiers & Qt.ShiftModifier)
                                    root.selectUrlRange(url)
                                else
                                    root.selectSingleUrl(url)
                            }
                        }

                        onDoubleClicked: function(mouse) {
                            if (mouse.button === Qt.LeftButton && !presetRowCard.isGroup) {
                                root.parsePresetRequested(String(presetRowCard.modelData.url || ""))
                            }
                        }
                    }

                    // 分组行内容
                    Row {
                        visible: presetRowCard.isGroup
                        anchors.fill: parent
                        anchors.leftMargin: PluginTheme.dp(8)
                        anchors.rightMargin: PluginTheme.dp(8)
                        spacing: PluginTheme.dp(8)

                        Text {
                            id: groupArrowText
                            height: parent.height
                            text: presetRowCard.modelData.expanded ? "▼" : "▶"
                            color: PluginTheme.mutedText
                            font.pixelSize: Math.max(10, PluginTheme.controlFontSize - 2)
                            verticalAlignment: Text.AlignVCenter
                        }

                        // Windows 风格文件夹图标
                        Item {
                            id: groupFolderIcon
                            width: PluginTheme.dp(18)
                            height: PluginTheme.dp(15)
                            anchors.verticalCenter: parent.verticalCenter

                            // 文件夹顶部标签
                            Rectangle {
                                x: 0
                                y: 0
                                width: PluginTheme.dp(8)
                                height: PluginTheme.dp(4)
                                radius: PluginTheme.dp(1.5)
                                color: "#D6A11E"
                            }

                            // 文件夹背板
                            Rectangle {
                                x: 0
                                y: PluginTheme.dp(2)
                                width: parent.width
                                height: PluginTheme.dp(12)
                                radius: PluginTheme.dp(2)
                                color: "#E2AE28"
                            }

                            // 文件夹前盖（展开时略微下移/提亮）
                            Rectangle {
                                x: 0
                                y: presetRowCard.modelData.expanded ? PluginTheme.dp(5) : PluginTheme.dp(4)
                                width: parent.width
                                height: presetRowCard.modelData.expanded ? PluginTheme.dp(9) : PluginTheme.dp(10)
                                radius: PluginTheme.dp(2)
                                color: presetRowCard.modelData.expanded ? "#F7D154" : "#F2C438"
                                border.color: "#C89314"
                                border.width: PluginTheme.physicalPixel
                            }
                        }

                        Text {
                            width: Math.max(0, parent.width - groupArrowText.width - groupFolderIcon.width
                                              - groupRouteTag.width - groupCountText.width - PluginTheme.dp(36))
                            height: parent.height
                            text: String(presetRowCard.modelData.name || "未命名分组")
                            color: PluginTheme.text
                            font.family: PluginTheme.fontFamily
                            font.pixelSize: PluginTheme.controlFontSize
                            font.bold: true
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            id: groupRouteTag
                            visible: presetRowCard.routeTag.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: visible ? PluginTheme.dp(34) : 0
                            height: PluginTheme.dp(18)
                            radius: PluginTheme.dp(3)
                            color: PluginTheme.field
                            border.color: PluginTheme.border
                            border.width: PluginTheme.physicalPixel

                            Text {
                                anchors.centerIn: parent
                                text: presetRowCard.routeTag
                                color: PluginTheme.text
                                font.family: PluginTheme.fontFamily
                                font.pixelSize: Math.max(10, PluginTheme.controlFontSize - 2)
                            }
                        }

                        Text {
                            id: groupCountText
                            height: parent.height
                            text: "(" + Number(presetRowCard.modelData.childCount || 0) + ")"
                            color: PluginTheme.mutedText
                            font.family: PluginTheme.fontFamily
                            font.pixelSize: Math.max(11, PluginTheme.controlFontSize - 1)
                            verticalAlignment: Text.AlignVCenter
                        }
                    }

                    // 链接行内容
                    Row {
                        visible: !presetRowCard.isGroup
                        anchors.fill: parent
                        anchors.leftMargin: PluginTheme.dp(presetRowCard.depth > 0 ? 24 : 8)
                        anchors.rightMargin: PluginTheme.dp(8)
                        spacing: PluginTheme.dp(8)

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: PluginTheme.dp(34)
                            height: PluginTheme.dp(20)
                            radius: PluginTheme.dp(3)
                            color: PluginTheme.field
                            border.color: PluginTheme.border
                            border.width: PluginTheme.physicalPixel

                            Text {
                                anchors.centerIn: parent
                                text: root.linkKindLabel(presetRowCard.modelData.url)
                                color: PluginTheme.mutedText
                                font.family: PluginTheme.fontFamily
                                font.pixelSize: Math.max(10, PluginTheme.controlFontSize - 2)
                            }
                        }

                        Rectangle {
                            id: linkMarkBadge
                            visible: presetRowCard.modelData.marked === true
                            anchors.verticalCenter: parent.verticalCenter
                            width: visible ? PluginTheme.dp(20) : 0
                            height: PluginTheme.dp(20)
                            radius: PluginTheme.dp(4)
                            color: "#1F7A45"
                            border.color: "#43C978"
                            border.width: PluginTheme.physicalPixel

                            Text {
                                anchors.centerIn: parent
                                text: "✓"
                                color: "#FFFFFF"
                                font.family: PluginTheme.fontFamily
                                font.pixelSize: Math.max(11, PluginTheme.controlFontSize - 1)
                                font.bold: true
                            }
                        }

                        Column {
                            width: Math.max(0, parent.width - linkMarkBadge.width - linkBookmarkBadge.width
                                            - linkRouteTag.width - parseNowBtn.width
                                            - (linkMarkBadge.visible ? PluginTheme.dp(8) : 0)
                                            - (linkBookmarkBadge.visible ? PluginTheme.dp(8) : 0)
                                            - (linkRouteTag.visible ? PluginTheme.dp(62) : PluginTheme.dp(50)))
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: PluginTheme.dp(2)

                            Text {
                                width: parent.width
                                text: String(presetRowCard.modelData.alias || presetRowCard.modelData.url || "")
                                color: presetRowCard.modelData.marked === true && presetRowCard.modelData.bookmark !== true
                                       ? PluginTheme.mutedText : PluginTheme.text
                                font.family: PluginTheme.fontFamily
                                font.pixelSize: PluginTheme.controlFontSize
                                font.bold: String(presetRowCard.modelData.alias || "").length > 0
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: String(presetRowCard.modelData.alias || "").length > 0
                                width: parent.width
                                text: String(presetRowCard.modelData.url || "")
                                color: PluginTheme.mutedText
                                font.family: PluginTheme.fontFamily
                                font.pixelSize: Math.max(10, PluginTheme.controlFontSize - 2)
                                elide: Text.ElideMiddle
                            }
                        }

                        Rectangle {
                            id: linkBookmarkBadge
                            visible: presetRowCard.modelData.bookmark === true
                            anchors.verticalCenter: parent.verticalCenter
                            width: visible ? PluginTheme.dp(68) : 0
                            height: PluginTheme.dp(18)
                            radius: PluginTheme.dp(3)
                            color: "#7A4512"
                            border.color: "#F2A23A"
                            border.width: PluginTheme.physicalPixel

                            Text {
                                anchors.centerIn: parent
                                text: "⚑ 上次停这"
                                color: "#FFE3B3"
                                font.family: PluginTheme.fontFamily
                                font.pixelSize: Math.max(10, PluginTheme.controlFontSize - 2)
                                font.bold: true
                            }
                        }

                        Rectangle {
                            id: linkRouteTag
                            visible: presetRowCard.routeTag.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: visible ? PluginTheme.dp(34) : 0
                            height: PluginTheme.dp(18)
                            radius: PluginTheme.dp(3)
                            color: PluginTheme.field
                            border.color: PluginTheme.border
                            border.width: PluginTheme.physicalPixel

                            Text {
                                anchors.centerIn: parent
                                text: presetRowCard.routeTag
                                color: PluginTheme.text
                                font.family: PluginTheme.fontFamily
                                font.pixelSize: Math.max(10, PluginTheme.controlFontSize - 2)
                            }
                        }

                        AppButton {
                            id: parseNowBtn
                            anchors.verticalCenter: parent.verticalCenter
                            height: PluginTheme.controlHeight - PluginTheme.dp(4)
                            text: "解析"
                            outlineGhost: true
                            horizontalPadding: PluginTheme.dp(8)
                            onClicked: root.parsePresetRequested(String(presetRowCard.modelData.url || ""))
                        }
                    }
                }
            }

            // 空状态提示
            Text {
                visible: presetListView.count === 0
                anchors.centerIn: parent
                text: root.searchQuery.length > 0
                      ? "没有匹配的预设条目"
                      : "暂无预设链接\n可在「频道列表」点击“收藏”，或点击上方“+ 添加链接”"
                horizontalAlignment: Text.AlignHCenter
                color: PluginTheme.mutedText
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize
            }
        }
    }

    // 拖拽提示浮标
    Rectangle {
        visible: root.dragActive
        x: Math.min(root.width - width - PluginTheme.dp(8), Math.max(PluginTheme.dp(8), root.dragOverlayX))
        y: Math.min(root.height - height - PluginTheme.dp(8), Math.max(PluginTheme.dp(8), root.dragOverlayY))
        width: dragLabel.implicitWidth + PluginTheme.dp(16)
        height: PluginTheme.dp(26)
        radius: PluginTheme.dp(4)
        color: PluginTheme.surface
        border.color: PluginTheme.border
        border.width: PluginTheme.physicalPixel
        z: 100

        Text {
            id: dragLabel
            anchors.centerIn: parent
            text: root.dropTargetGroupId.length > 0
                  ? "松手移入分组（" + root.dragUrls.length + " 项）"
                  : "拖动 " + root.dragUrls.length + " 项到目标分组"
            color: PluginTheme.text
            font.family: PluginTheme.fontFamily
            font.pixelSize: Math.max(11, PluginTheme.controlFontSize - 1)
        }
    }

    // SP 公共圆角右键菜单（含二级子菜单）
    AppContextMenu {
        id: contextMenu
        onActionTriggered: function(action) {
            root.handleContextAction(action)
        }
    }

    // 弹窗：添加链接
    Popup {
        id: addLinkDialog
        property string targetGroupId: ""
        modal: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        x: parent ? Math.round((parent.width - width) / 2) : 0
        y: parent ? Math.round((parent.height - height) / 2) : 0
        width: Math.min(parent.width - PluginTheme.dp(24), PluginTheme.dp(420))
        padding: PluginTheme.dp(14)

        background: Rectangle {
            color: PluginTheme.surface
            border.color: PluginTheme.border
            border.width: PluginTheme.physicalPixel
            radius: PluginTheme.dp(8)
        }

        function submit() {
            const raw = String(addLinkUrlField.text || "").trim()
            const alias = String(addLinkAliasField.text || "").trim()
            const groupIdx = addLinkGroupSelect.currentIndex
            const groups = root.presetStore ? root.presetStore.groups : []
            const groupId = groupIdx > 0 && groups[groupIdx - 1] ? String(groups[groupIdx - 1].id || "") : ""
            const single = ChannelInput.favoriteUrl([raw])
            if (single) {
                if (root.presetStore.add(single, alias, groupId))
                    root.statusMessage("已添加预设并持久化保存")
                else
                    root.statusMessage("该链接已存在或超出预设上限")
            } else {
                const res = root.presetStore.addFromText(raw, groupId, alias)
                if (res.added > 0)
                    root.statusMessage("已添加 " + res.added + " 条预设链接")
                else
                    root.statusMessage("未识别到有效 YouTube 链接或链接已存在")
            }
            addLinkDialog.close()
        }

        Column {
            width: parent.width
            spacing: PluginTheme.dp(10)

            Text {
                text: "添加预设链接"
                color: PluginTheme.text
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize + 1
                font.bold: true
            }

            Row {
                width: parent.width
                spacing: PluginTheme.dp(6)

                AppTextField {
                    id: addLinkUrlField
                    width: Math.max(0, parent.width - pasteClipBtn.width - parent.spacing)
                    placeholderText: "输入频道、播放清单或视频链接（支持多条）"
                    floatingPlaceholder: false
                }

                AppButton {
                    id: pasteClipBtn
                    text: "粘贴"
                    outlineGhost: true
                    onClicked: {
                        const clip = String(root.clipboardTextProvider() || "").trim()
                        if (clip)
                            addLinkUrlField.text = clip
                    }
                }
            }

            AppTextField {
                id: addLinkAliasField
                width: parent.width
                placeholderText: "别名/名称（可选，留空则显示链接）"
                floatingPlaceholder: false
            }

            AppFormRow {
                width: parent.width
                height: PluginTheme.controlHeight
                label: "所属分组"
                labelWidth: PluginTheme.dp(68)

                AppSelect {
                    id: addLinkGroupSelect
                    anchors.fill: parent
                    textRole: "label"
                    model: {
                        const opts = [{"label": "顶层（不分组）", "id": ""}]
                        const groups = root.presetStore ? root.presetStore.groups : []
                        for (const g of groups)
                            opts.push({"label": String(g.name || "未命名分组"), "id": String(g.id || "")})
                        return opts
                    }
                    currentIndex: {
                        if (!addLinkDialog.targetGroupId)
                            return 0
                        const groups = root.presetStore ? root.presetStore.groups : []
                        const idx = groups.findIndex(g => String(g.id || "") === addLinkDialog.targetGroupId)
                        return idx >= 0 ? idx + 1 : 0
                    }
                }
            }

            Row {
                anchors.right: parent.right
                spacing: PluginTheme.dp(8)

                AppButton {
                    text: "取消"
                    outlineGhost: true
                    onClicked: addLinkDialog.close()
                }
                AppButton {
                    text: "确定"
                    primary: true
                    onClicked: addLinkDialog.submit()
                }
            }
        }
    }

    // 弹窗：新建分组
    Popup {
        id: newGroupDialog
        modal: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        x: parent ? Math.round((parent.width - width) / 2) : 0
        y: parent ? Math.round((parent.height - height) / 2) : 0
        width: Math.min(parent.width - PluginTheme.dp(24), PluginTheme.dp(340))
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
                text: "新建分组"
                color: PluginTheme.text
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize + 1
                font.bold: true
            }

            AppTextField {
                id: newGroupField
                width: parent.width
                placeholderText: "请输入分组名称"
                floatingPlaceholder: false
            }

            Row {
                anchors.right: parent.right
                spacing: PluginTheme.dp(8)

                AppButton {
                    text: "取消"
                    outlineGhost: true
                    onClicked: newGroupDialog.close()
                }
                AppButton {
                    text: "确定"
                    primary: true
                    onClicked: {
                        if (root.presetStore.addGroup(newGroupField.text))
                            root.statusMessage("已创建分组（已置顶）")
                        else
                            root.statusMessage("分组名称无效或已达上限")
                        newGroupDialog.close()
                    }
                }
            }
        }
    }

    // 弹窗：重命名分组
    Popup {
        id: renameGroupDialog
        property string targetGroupId: ""
        modal: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        x: parent ? Math.round((parent.width - width) / 2) : 0
        y: parent ? Math.round((parent.height - height) / 2) : 0
        width: Math.min(parent.width - PluginTheme.dp(24), PluginTheme.dp(340))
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
                text: "重命名分组"
                color: PluginTheme.text
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize + 1
                font.bold: true
            }

            AppTextField {
                id: renameGroupField
                width: parent.width
                placeholderText: "请输入新的分组名称"
                floatingPlaceholder: false
            }

            Row {
                anchors.right: parent.right
                spacing: PluginTheme.dp(8)

                AppButton {
                    text: "取消"
                    outlineGhost: true
                    onClicked: renameGroupDialog.close()
                }
                AppButton {
                    text: "确定"
                    primary: true
                    onClicked: {
                        if (root.presetStore.renameGroup(renameGroupDialog.targetGroupId, renameGroupField.text))
                            root.statusMessage("分组已重命名")
                        renameGroupDialog.close()
                    }
                }
            }
        }
    }

    // 弹窗：重命名链接别名
    Popup {
        id: renameLinkDialog
        property string targetUrl: ""
        modal: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        x: parent ? Math.round((parent.width - width) / 2) : 0
        y: parent ? Math.round((parent.height - height) / 2) : 0
        width: Math.min(parent.width - PluginTheme.dp(24), PluginTheme.dp(360))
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
                text: "重命名 / 设置别名"
                color: PluginTheme.text
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize + 1
                font.bold: true
            }

            AppTextField {
                id: renameLinkField
                width: parent.width
                placeholderText: "请输入别名（留空则显示原链接）"
                floatingPlaceholder: false
            }

            Row {
                anchors.right: parent.right
                spacing: PluginTheme.dp(8)

                AppButton {
                    text: "取消"
                    outlineGhost: true
                    onClicked: renameLinkDialog.close()
                }
                AppButton {
                    text: "确定"
                    primary: true
                    onClicked: {
                        if (root.presetStore.setAlias(renameLinkDialog.targetUrl, renameLinkField.text))
                            root.statusMessage("已更新预设名称")
                        renameLinkDialog.close()
                    }
                }
            }
        }
    }

    // 弹窗：编辑链接
    Popup {
        id: editLinkDialog
        property string oldUrl: ""
        modal: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        x: parent ? Math.round((parent.width - width) / 2) : 0
        y: parent ? Math.round((parent.height - height) / 2) : 0
        width: Math.min(parent.width - PluginTheme.dp(24), PluginTheme.dp(400))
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
                text: "修改 / 编辑链接"
                color: PluginTheme.text
                font.family: PluginTheme.fontFamily
                font.pixelSize: PluginTheme.controlFontSize + 1
                font.bold: true
            }

            AppTextField {
                id: editLinkUrlField
                width: parent.width
                placeholderText: "YouTube 频道、播放清单或视频链接"
                floatingPlaceholder: false
            }

            AppTextField {
                id: editLinkAliasField
                width: parent.width
                placeholderText: "别名/名称（可选）"
                floatingPlaceholder: false
            }

            Row {
                anchors.right: parent.right
                spacing: PluginTheme.dp(8)

                AppButton {
                    text: "取消"
                    outlineGhost: true
                    onClicked: editLinkDialog.close()
                }
                AppButton {
                    text: "确定"
                    primary: true
                    onClicked: {
                        if (root.presetStore.editLink(editLinkDialog.oldUrl, editLinkUrlField.text, editLinkAliasField.text))
                            root.statusMessage("已更新预设链接")
                        else
                            root.statusMessage("链接格式无效或与已有预设重复")
                        editLinkDialog.close()
                    }
                }
            }
        }
    }
}
