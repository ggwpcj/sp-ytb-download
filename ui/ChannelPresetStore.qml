import QtQuick 2.15
import "ChannelPresetData.js" as ChannelInput

QtObject {
    id: root
    required property var entries
    required property var commit

    // Session-only expansion state: every plugin launch starts with all groups collapsed.
    property var expandedMap: ({})

    readonly property var rows: {
        const result = []
        const exp = root.expandedMap || ({})
        for (const entry of root.entries) {
            if (entry.parent)
                continue
            const isExpanded = entry.kind === "group" && exp[entry.id] === true
            result.push(root.row(entry, 0, isExpanded))
            if (isExpanded)
                for (const child of root.entries)
                    if (child.parent === entry.id)
                        result.push(root.row(child, 1, false))
        }
        return result
    }

    readonly property var groups: {
        const result = []
        const exp = root.expandedMap || ({})
        for (const entry of root.entries) {
            if (entry.kind === "group") {
                const count = root.entries.filter(item => item.parent === entry.id).length
                result.push(Object.assign({}, entry, {
                    childCount: count,
                    expanded: exp[entry.id] === true
                }))
            }
        }
        return result
    }

    function row(entry, depth, isExpanded) {
        const base = Object.assign({id: entry.url, kind: "link", parent: "", route: ""}, entry, {
            depth: depth,
            expanded: isExpanded === true,
            marked: entry.marked === true,
            bookmark: entry.bookmark === true
        })
        if (base.kind === "group")
            base.childCount = root.entries.filter(item => item.parent === base.id).length
        return base
    }

    function add(url, alias, parentGroup, route) {
        if (!url || root.entries.length >= 2048 || root.entries.some(entry => entry.url === url))
            return false
        const entry = {url: url, alias: String(alias || "").trim(), rows: []}
        if (route === "front" || route === "second")
            entry.route = route
        if (parentGroup && root.entries.some(item => item.id === parentGroup && item.kind === "group"))
            entry.parent = parentGroup
        return root.commit(root.entries.concat([entry]))
    }

    function addFromText(text, parentGroup, alias, route) {
        const entries = root.entries.slice()
        const known = new Set(entries.map(entry => entry.url))
        const validParent = parentGroup && entries.some(item => item.id === parentGroup && item.kind === "group")
                ? parentGroup : ""
        const result = {success: true, added: 0, duplicates: 0, invalid: 0, limited: 0}
        const tokens = String(text || "").slice(0, 1048576).match(/https?:\/\/[^\s<>"']+/gi) || []
        const singleAlias = tokens.length === 1 ? String(alias || "").trim() : ""
        for (const input of tokens) {
            const url = ChannelInput.favoriteUrl([input])
            if (!url) ++result.invalid
            else if (known.has(url)) ++result.duplicates
            else if (entries.length >= 2048) ++result.limited
            else {
                known.add(url)
                const item = {url: url, alias: singleAlias, rows: []}
                if (route === "front" || route === "second")
                    item.route = route
                if (validParent)
                    item.parent = validParent
                entries.push(item)
                ++result.added
            }
        }
        result.success = !result.added || root.commit(entries)
        return result
    }

    function addGroup(name) {
        const trimmed = String(name || "").trim()
        if (!trimmed || root.entries.length >= 2048
                || root.entries.filter(entry => entry.kind === "group").length >= 64)
            return false
        let serial = Date.now()
        while (root.entries.some(entry => entry.id === "group-" + serial))
            ++serial
        const newGroup = {id: "group-" + serial, kind: "group", name: trimmed}
        // Insert new group at the top of the list.
        return root.commit([newGroup].concat(root.entries))
    }

    function update(id, patch) {
        const index = root.entries.findIndex(entry => (entry.id || entry.url) === id)
        if (index < 0)
            return false
        const next = root.entries.slice()
        next[index] = Object.assign({}, next[index], patch)
        return root.commit(next)
    }

    function renameGroup(id, name) {
        const trimmed = String(name || "").trim()
        return trimmed.length > 0 && root.update(id, {name: trimmed})
    }

    function setAlias(id, alias) {
        return root.update(id, {alias: String(alias || "").trim()})
    }

    function setRoute(id, route) {
        const normalized = (route === "front" || route === "second") ? route : ""
        return root.update(id, {route: normalized})
    }

    function effectiveRoute(url) {
        const entry = root.entries.find(item => item.url === url)
        if (!entry)
            return ""
        if (entry.route === "front" || entry.route === "second")
            return entry.route
        if (entry.parent) {
            const group = root.entries.find(item => item.id === entry.parent && item.kind === "group")
            if (group && (group.route === "front" || group.route === "second"))
                return group.route
        }
        return ""
    }

    function editLink(oldUrl, newUrl, alias) {
        const normalized = ChannelInput.favoriteUrl([String(newUrl || "").trim()])
        if (!normalized)
            return false
        if (normalized !== oldUrl && root.entries.some(entry => entry.url === normalized))
            return false
        const patch = {url: normalized}
        if (alias !== undefined)
            patch.alias = String(alias || "").trim()
        return root.update(oldUrl, patch)
    }

    function toggle(id) {
        const group = root.entries.find(entry => entry.id === id && entry.kind === "group")
        if (!group)
            return false
        const next = Object.assign({}, root.expandedMap || ({}))
        next[id] = next[id] !== true
        root.expandedMap = next
        return true
    }

    function setGroupExpanded(id, expanded) {
        const next = Object.assign({}, root.expandedMap || ({}))
        next[id] = expanded === true
        root.expandedMap = next
    }

    function remove(id) {
        return root.commit(root.entries.filter(entry => (entry.id || entry.url) !== id)
            .map(entry => entry.parent === id ? Object.assign({}, entry, {parent: ""}) : entry))
    }

    function removeMany(urls) {
        const set = new Set(urls || [])
        if (set.size === 0)
            return false
        return root.commit(root.entries.filter(entry => entry.kind === "group" || !set.has(entry.url)))
    }

    function setMarkedMany(urls, marked) {
        const set = new Set(urls || [])
        if (set.size === 0)
            return false
        const targetState = marked === true
        let changed = false
        const next = root.entries.map(entry => {
            if (entry.kind !== "group" && set.has(entry.url) && (entry.marked === true) !== targetState) {
                changed = true
                return Object.assign({}, entry, {marked: targetState})
            }
            return entry
        })
        return !changed || root.commit(next)
    }

    function toggleBookmark(url) {
        const target = String(url || "")
        if (!target)
            return false
        const current = root.entries.find(entry => entry.kind !== "group" && entry.url === target)
        if (!current)
            return false
        const enable = current.bookmark !== true
        const next = root.entries.map(entry => {
            if (entry.kind === "group")
                return entry
            if (entry.url === target)
                return Object.assign({}, entry, {bookmark: enable})
            if (entry.bookmark === true)
                return Object.assign({}, entry, {bookmark: false})
            return entry
        })
        return root.commit(next)
    }

    function clearMarks(groupId) {
        const hasGroup = arguments.length > 0 && groupId !== undefined
        const gid = hasGroup ? String(groupId || "") : ""
        let changed = false
        const next = root.entries.map(entry => {
            if (entry.kind === "group")
                return entry
            if (hasGroup && String(entry.parent || "") !== gid)
                return entry
            if (entry.marked === true || (!hasGroup && entry.bookmark === true)) {
                changed = true
                return Object.assign({}, entry, {
                    marked: false,
                    bookmark: hasGroup ? (entry.bookmark === true) : false
                })
            }
            return entry
        })
        return !changed || root.commit(next)
    }

    function moveToGroup(id, groupId) {
        return root.moveManyToGroup([id], groupId)
    }

    function moveManyToGroup(urls, groupId) {
        const set = new Set(urls || [])
        if (set.size === 0)
            return false
        if (groupId && !root.entries.some(item => item.id === groupId && item.kind === "group"))
            return false
        let changed = false
        const next = root.entries.map(entry => {
            if (entry.kind !== "group" && set.has(entry.url) && String(entry.parent || "") !== String(groupId || "")) {
                changed = true
                return Object.assign({}, entry, {parent: groupId || ""})
            }
            return entry
        })
        if (!changed)
            return true
        if (groupId)
            root.setGroupExpanded(groupId, true)
        return root.commit(next)
    }

    function moveStep(id, direction) {
        const next = root.entries.slice()
        const index = next.findIndex(entry => (entry.id || entry.url) === id)
        if (index < 0)
            return false
        const current = next[index]
        const sameParent = function(item) {
            return String(item.parent || "") === String(current.parent || "")
        }
        let target = -1
        if (direction < 0) {
            for (let i = index - 1; i >= 0; --i) {
                if (sameParent(next[i])) { target = i; break }
            }
        } else {
            for (let i = index + 1; i < next.length; ++i) {
                if (sameParent(next[i])) { target = i; break }
            }
        }
        if (target < 0)
            return false
        const swapped = next[target]
        next[target] = current
        next[index] = swapped
        return root.commit(next)
    }

    function moveToTop(id) {
        const next = root.entries.slice()
        const index = next.findIndex(entry => (entry.id || entry.url) === id)
        if (index <= 0)
            return false
        const item = next.splice(index, 1)[0]
        next.unshift(item)
        return root.commit(next)
    }

    function mergeImported(importedEntries) {
        const incoming = Array.isArray(importedEntries) ? importedEntries : []
        const next = root.entries.slice()
        const existingUrls = new Set(next.filter(e => e.kind !== "group").map(e => e.url))
        const groupIdByName = Object.create(null)
        for (const entry of next) {
            if (entry.kind === "group" && entry.name)
                groupIdByName[String(entry.name)] = String(entry.id)
        }
        const importedIdMap = Object.create(null)
        let addedGroups = 0
        let addedLinks = 0
        let skipped = 0
        let serial = Date.now()
        for (const item of incoming) {
            if (!item || item.kind !== "group")
                continue
            const name = String(item.name || "").trim()
            if (!name)
                continue
            const oldId = String(item.id || "")
            if (groupIdByName[name]) {
                if (oldId)
                    importedIdMap[oldId] = groupIdByName[name]
                continue
            }
            if (next.length >= 2048 || next.filter(e => e.kind === "group").length >= 64)
                continue
            while (next.some(e => e.id === "group-" + serial))
                ++serial
            const newId = "group-" + serial
            ++serial
            const grp = {id: newId, kind: "group", name: name}
            if (item.route === "front" || item.route === "second")
                grp.route = item.route
            next.unshift(grp)
            groupIdByName[name] = newId
            if (oldId)
                importedIdMap[oldId] = newId
            ++addedGroups
        }
        for (const item of incoming) {
            if (!item || item.kind === "group")
                continue
            const url = ChannelInput.favoriteUrl([String(item.url || "").trim()]) || String(item.url || "").trim()
            if (!url)
                continue
            if (existingUrls.has(url)) {
                ++skipped
                continue
            }
            if (next.length >= 2048)
                break
            existingUrls.add(url)
            const link = {
                url: url,
                alias: String(item.alias || "").trim(),
                rows: Array.isArray(item.rows) ? item.rows : []
            }
            if (item.route === "front" || item.route === "second")
                link.route = item.route
            if (item.marked === true)
                link.marked = true
            if (item.bookmark === true && !next.some(e => e.bookmark === true))
                link.bookmark = true
            const oldParent = String(item.parent || "")
            if (oldParent && importedIdMap[oldParent])
                link.parent = importedIdMap[oldParent]
            next.push(link)
            ++addedLinks
        }
        const ok = (!addedGroups && !addedLinks) || root.commit(next)
        return {ok: ok, addedGroups: addedGroups, addedLinks: addedLinks, skipped: skipped}
    }
}
