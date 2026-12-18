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
    property var selectedRowIds: []
    property string selectionAnchorId: ""
    property string draggedLinkId: ""
    property var contextRow: ({})

    signal parsePresetRequested(string url)
    signal statusMessage(string message)
    signal exportRequested()
    signal importRequested()

    function buildLinkMenuActions(row) {
        const currentParent = String(row.parent || "")
        const rowUrl = String(row.url || "")
        const selectedIds = root.selectedRowIds.indexOf(rowUrl) >= 0
                ? root.selectedRowIds.slice() : [rowUrl]
        const groups = root.presetStore ? (root.presetStore.groups || []) : []
        const moveChildren = [
            {"text": "移出分组（放到顶层）", "action": "move_group:", "available": currentParent.length > 0}
        ]
        for (let i = 0; i < groups.length; ++i) {
            const g = groups[i]
            const gid = String(g.id || "")
            moveChildren.push({
                "text": String(g.name || "未命名分组"),
                "action": "move_group:" + gid,
                "available": currentParent !== gid
            })
        }
        const actions = [
            {"text": "立即解析", "action": "parse", "available": true},
            {"text": "重命名 / 设置别名", "action": "rename_link", "available": true},
            {"text": "修改 / 编辑链接", "action": "edit_link", "available": true},
            {"separator": true},
            {"text": "移动到分组", "children": moveChildren},
            {"text": "排序操作", "children": [
                {"text": "置顶", "action": "move_top", "available": true},
                {"text": "上移一位", "action": "move_up", "available": true},
                {"text": "下移一位", "action": "move_down", "available": true}
            ]}
        ]
        if (selectedIds.length > 1) {
            const batchMoveChildren = [
                {"text": "移出分组（放到顶层）", "action": "batch_move_group:", "available": true}
            ]
            for (let i = 0; i < groups.length; ++i) {
                const group = groups[i]
                batchMoveChildren.push({
                    "text": String(group.name || "未命名分组"),
                    "action": "batch_move_group:" + String(group.id || ""),
                    "available": true
                })
            }
            actions.push({"text": "批量移动 " + selectedIds.length + " 条链接", "children": batchMoveChildren})
        }
        actions.push(
            {"separator": true},
            {"text": "复制链接", "action": "copy_link", "available": true},
            {"text": selectedIds.length > 1 ? "删除选中的 " + selectedIds.length + " 条链接" : "删除",
             "action": selectedIds.length > 1 ? "delete_selected" : "delete_link", "available": true}
        )
        return actions
    }

    function buildGroupMenuActions(row) {
        return [
            {"text": "向此分组添加链接", "action": "add_to_group", "available": true},
            {"text": "重命名分组", "action": "rename_group", "available": true},
            {"text": row.expanded ? "折叠分组" : "展开分组", "action": "toggle_group", "available": true},
            {"text": "分组排序", "children": [
                {"text": "置顶分组", "action": "move_top", "available": true},
                {"text": "上移分组", "action": "move_up", "available": true},
                {"text": "下移分组", "action": "move_down", "available": true}
            ]},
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
        } else if (action.indexOf("move_group:") === 0) {
            const targetGroup = action.slice("move_group:".length)
            root.presetStore.moveToGroup(url, targetGroup)
        } else if (action.indexOf("batch_move_group:") === 0) {
            const targetGroup = action.slice("batch_move_group:".length)
            const selectedIds = root.selectedRowIds.indexOf(url) >= 0
                    ? root.selectedRowIds.slice() : [url]
            if (root.presetStore.moveManyToGroup(selectedIds, targetGroup)) {
                root.selectedRowIds = []
                root.statusMessage("已批量移动预设链接")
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
            root.selectedRowIds = root.selectedRowIds.filter(item => item !== url)
            root.statusMessage("已删除预设链接")
        } else if (action === "delete_selected") {
            const selectedIds = root.selectedRowIds.indexOf(url) >= 0
                    ? root.selectedRowIds.slice() : [url]
            if (root.presetStore.removeMany(selectedIds)) {
                root.selectedRowIds = []
                root.statusMessage("已删除选中的预设链接")
            }
        } else if (action === "add_to_group") {
            root.openAddLinkDialog(id)
        } else if (action === "rename_group") {
            root.openRenameGroupDialog(row)
        } else if (action === "toggle_group") {
            root.presetStore.toggle(id)
        } else if (action === "delete_group") {
            root.presetStore.remove(id)
            root.statusMessage("已删除分组，组内链接已保留到顶层")
        }
    }

    function selectLinkRow(id, modifiers) {
        const selected = root.selectedRowIds.slice()
        const ctrl = (modifiers & Qt.ControlModifier) !== 0
                || (modifiers & Qt.MetaModifier) !== 0
        const shift = (modifiers & Qt.ShiftModifier) !== 0
        if (shift) {
            const visibleIds = root.displayRows
                    .filter(row => String(row.kind || "link") !== "group")
                    .map(row => String(row.url || ""))
            let anchorIndex = visibleIds.indexOf(root.selectionAnchorId)
            const targetIndex = visibleIds.indexOf(id)
            if (targetIndex >= 0) {
                if (anchorIndex < 0)
                    anchorIndex = targetIndex
                root.selectedRowIds = visibleIds.slice(
                    Math.min(anchorIndex, targetIndex), Math.max(anchorIndex, targetIndex) + 1)
            }
        } else if (ctrl) {
            const index = selected.indexOf(id)
            if (index >= 0)
                selected.splice(index, 1)
            else
                selected.push(id)
            root.selectedRowIds = selected
            root.selectionAnchorId = id
        } else {
            root.selectedRowIds = [id]
            root.selectionAnchorId = id
        }
    }

    function moveDraggedLinks(linkId, groupId) {
        const selectedIds = root.selectedRowIds.indexOf(linkId) >= 0
                ? root.selectedRowIds.slice() : [linkId]
        if (root.presetStore.moveManyToGroup(selectedIds, groupId)) {
            root.selectedRowIds = []
            root.statusMessage("已将 " + selectedIds.length + " 条链接拖入分组")
        }
    }

    function linkKindLabel(url) {
        const text = String(url || "")
        if (/[?&]list=/.test(text))
            return "清单"
        if (ChannelInput.canonicalUrl([text]).length > 0)
            return "频道"
        return "视频"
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
                    result.push(root.presetStore.row(entry, 0))
                    const list = groupName.indexOf(q) >= 0 ? children : matchedChildren
                    for (const child of list)
                        result.push(root.presetStore.row(child, 1))
                }
            } else if (!entry.parent) {
                const alias = String(entry.alias || "").toLowerCase()
                const url = String(entry.url || "").toLowerCase()
                if (alias.indexOf(q) >= 0 || url.indexOf(q) >= 0)
                    result.push(root.presetStore.row(entry, 0))
            }
        }
        return result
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

        // 顶部操作栏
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
                horizontalPadding: PluginTheme.dp(6)
                onClicked: root.exportRequested()
            }

            AppButton {
                id: importBtn
                objectName: "ytbPresetImportBtn"
                height: parent.height
                text: "导入"
                outlineGhost: true
                horizontalPadding: PluginTheme.dp(6)
                onClicked: root.importRequested()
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
                    readonly property string rowUrl: String(modelData.url || "")
                    readonly property bool selected: !isGroup && root.selectedRowIds.indexOf(rowUrl) >= 0
                    width: Math.max(0, presetListView.width - PluginTheme.dp(8))
                    height: isGroup ? PluginTheme.controlHeight + PluginTheme.dp(4)
                                    : PluginTheme.dp(46)
                    radius: PluginTheme.dp(4)
                    color: isGroup && groupDropArea.containsDrag
                           ? Qt.rgba(0.18, 0.48, 0.88, 0.32)
                           : selected ? Qt.rgba(0.18, 0.48, 0.88, 0.24)
                           : rowMouse.containsMouse ? PluginTheme.field : PluginTheme.surface
                    border.color: isGroup ? PluginTheme.border : "transparent"
                    border.width: PluginTheme.physicalPixel

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                if (!presetRowCard.isGroup
                                        && root.selectedRowIds.indexOf(presetRowCard.rowUrl) < 0) {
                                    root.selectedRowIds = [presetRowCard.rowUrl]
                                    root.selectionAnchorId = presetRowCard.rowUrl
                                }
                                root.contextRow = presetRowCard.modelData
                                const actions = presetRowCard.isGroup
                                        ? root.buildGroupMenuActions(presetRowCard.modelData)
                                        : root.buildLinkMenuActions(presetRowCard.modelData)
                                contextMenu.openForActionsAtItem(actions, rowMouse, mouse.x, mouse.y)
                                return
                            }
                            if (presetRowCard.isGroup) {
                                root.presetStore.toggle(String(presetRowCard.modelData.id || ""))
                            } else {
                                root.selectLinkRow(presetRowCard.rowUrl, mouse.modifiers)
                            }
                        }
                        onDoubleClicked: function(mouse) {
                            if (mouse.button === Qt.LeftButton && !presetRowCard.isGroup) {
                                root.parsePresetRequested(String(presetRowCard.modelData.url || ""))
                            }
                        }
                    }

                    DragHandler {
                        id: linkDragHandler
                        enabled: !presetRowCard.isGroup
                        target: null
                        onActiveChanged: root.draggedLinkId =
                                active ? presetRowCard.rowUrl : ""
                    }

                    Drag.active: linkDragHandler.active
                    Drag.keys: ["preset-link"]
                    Drag.supportedActions: Qt.MoveAction

                    DropArea {
                        id: groupDropArea
                        anchors.fill: parent
                        keys: ["preset-link"]
                        enabled: presetRowCard.isGroup
                        onDropped: function(drop) {
                            if (root.draggedLinkId.length)
                                root.moveDraggedLinks(root.draggedLinkId,
                                                      String(presetRowCard.modelData.id || ""))
                            drop.acceptProposedAction()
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
                            height: parent.height
                            text: presetRowCard.modelData.expanded ? "▼" : "▶"
                            color: PluginTheme.mutedText
                            font.pixelSize: Math.max(10, PluginTheme.controlFontSize - 2)
                            verticalAlignment: Text.AlignVCenter
                        }

                        Text {
                            width: Math.max(0, parent.width - groupCountText.width - PluginTheme.dp(32))
                            height: parent.height
                            text: String(presetRowCard.modelData.name || "未命名分组")
                            color: PluginTheme.text
                            font.family: PluginTheme.fontFamily
                            font.pixelSize: PluginTheme.controlFontSize
                            font.bold: true
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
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

                        Column {
                            width: Math.max(0, parent.width - parseNowBtn.width - PluginTheme.dp(50))
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: PluginTheme.dp(2)

                            Text {
                                width: parent.width
                                text: String(presetRowCard.modelData.alias || presetRowCard.modelData.url || "")
                                color: PluginTheme.text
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
                            root.statusMessage("已创建分组")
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
