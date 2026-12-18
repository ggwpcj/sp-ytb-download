import QtQuick 2.15
import "ChannelPresetData.js" as ChannelInput

QtObject {
    id: root
    required property var entries
    required property var commit

    readonly property var rows: {
        const result = []
        for (const entry of root.entries) {
            if (entry.parent)
                continue
            result.push(root.row(entry, 0))
            if (entry.kind === "group" && entry.expanded)
                for (const child of root.entries)
                    if (child.parent === entry.id)
                        result.push(root.row(child, 1))
        }
        return result
    }

    readonly property var groups: {
        const result = []
        for (const entry of root.entries) {
            if (entry.kind === "group") {
                const count = root.entries.filter(item => item.parent === entry.id).length
                result.push(Object.assign({}, entry, {childCount: count}))
            }
        }
        return result
    }

    function row(entry, depth) {
        const base = Object.assign({id: entry.url, kind: "link", parent: ""}, entry, {depth: depth})
        if (base.kind === "group")
            base.childCount = root.entries.filter(item => item.parent === base.id).length
        return base
    }

    function add(url, alias, parentGroup) {
        if (!url || root.entries.length >= 2048 || root.entries.some(entry => entry.url === url))
            return false
        const entry = {url: url, alias: String(alias || "").trim(), rows: []}
        if (parentGroup && root.entries.some(item => item.id === parentGroup && item.kind === "group"))
            entry.parent = parentGroup
        return root.commit(root.entries.concat([entry]))
    }

    function addFromText(text, parentGroup, alias) {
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
        return root.commit([{id: "group-" + serial, kind: "group", name: trimmed, expanded: false}]
                           .concat(root.entries))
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
        return !!group && root.update(id, {expanded: !group.expanded})
    }

    function expandAll(expanded) {
        let changed = false
        const next = root.entries.map(entry => {
            if (entry.kind === "group" && entry.expanded !== expanded) {
                changed = true
                return Object.assign({}, entry, {expanded: expanded})
            }
            return entry
        })
        return !changed || root.commit(next)
    }

    function remove(id) {
        return root.commit(root.entries.filter(entry => (entry.id || entry.url) !== id)
            .map(entry => entry.parent === id ? Object.assign({}, entry, {parent: ""}) : entry))
    }

    function move(id, group, before) {
        if (id === before)
            return true
        const next = root.entries.slice()
        const index = next.findIndex(entry => entry.url === id)
        if (index < 0 || (group && !next.some(entry => entry.id === group && entry.kind === "group")))
            return false
        const item = Object.assign({}, next.splice(index, 1)[0], {parent: group})
        const target = before ? next.findIndex(entry => entry.url === before) : -1
        next.splice(target < 0 ? next.length : target, 0, item)
        return root.commit(next)
    }

    function moveToGroup(id, groupId) {
        const next = root.entries.slice()
        const index = next.findIndex(entry => entry.url === id)
        if (index < 0)
            return false
        if (groupId && !next.some(entry => entry.id === groupId && entry.kind === "group"))
            return false
        next[index] = Object.assign({}, next[index], {parent: groupId || ""})
        if (groupId) {
            for (let i = 0; i < next.length; ++i) {
                if (next[i].id === groupId) {
                    next[i] = Object.assign({}, next[i], {expanded: true})
                    break
                }
            }
        }
        return root.commit(next)
    }

    function moveManyToGroup(ids, groupId) {
        const selected = new Set(Array.from(ids || []).map(id => String(id || "")))
        if (!selected.size || (groupId && !root.entries.some(item =>
                item.id === groupId && item.kind === "group")))
            return false
        let moved = 0
        const next = root.entries.map(entry => {
            if (entry.kind === "group" || !selected.has(String(entry.url || "")))
                return entry
            ++moved
            return Object.assign({}, entry, {parent: groupId || ""})
        })
        if (!moved)
            return false
        if (groupId) {
            const groupIndex = next.findIndex(entry => entry.id === groupId)
            next[groupIndex] = Object.assign({}, next[groupIndex], {expanded: true})
        }
        return root.commit(next)
    }

    function removeMany(ids) {
        const selected = new Set(Array.from(ids || []).map(id => String(id || "")))
        const next = root.entries.filter(entry =>
            entry.kind === "group" || !selected.has(String(entry.url || "")))
        return next.length !== root.entries.length && root.commit(next)
    }

    function mergeImported(importedEntries) {
        const result = {success: false, groupsAdded: 0, linksAdded: 0, duplicates: 0, invalid: 0, limited: 0}
        if (!Array.isArray(importedEntries))
            return result

        const next = root.entries.slice()
        const groupsByName = new Map()
        const knownUrls = new Set()
        const importedGroupIds = new Map()
        for (const entry of next) {
            if (entry.kind === "group") {
                const nameKey = String(entry.name || "").trim().toLowerCase()
                if (nameKey && !groupsByName.has(nameKey))
                    groupsByName.set(nameKey, String(entry.id || ""))
            } else if (entry.url) {
                knownUrls.add(String(entry.url))
            }
        }

        let serial = Date.now()
        const uniqueGroupId = function() {
            let id = "group-" + serial++
            while (next.some(entry => entry.id === id))
                id = "group-" + serial++
            return id
        }

        for (const source of importedEntries) {
            if (!source || typeof source !== "object" || source.kind !== "group")
                continue
            const name = String(source.name || "").trim()
            const sourceId = String(source.id || "")
            if (!name) {
                ++result.invalid
                continue
            }
            const nameKey = name.toLowerCase()
            let groupId = groupsByName.get(nameKey) || ""
            if (!groupId && next.filter(entry => entry.kind === "group").length < 64
                    && next.length < 2048) {
                groupId = uniqueGroupId()
                next.push({id: groupId, kind: "group", name: name, expanded: false})
                groupsByName.set(nameKey, groupId)
                ++result.groupsAdded
            } else if (!groupId) {
                ++result.limited
            }
            if (sourceId && groupId)
                importedGroupIds.set(sourceId, groupId)
        }

        for (const source of importedEntries) {
            if (!source || typeof source !== "object" || source.kind === "group")
                continue
            const rawUrl = String(source.url || "").trim()
            const url = ChannelInput.favoriteUrl([rawUrl])
            if (!url) {
                ++result.invalid
                continue
            }
            if (knownUrls.has(url)) {
                ++result.duplicates
                continue
            }
            if (next.length >= 2048) {
                ++result.limited
                continue
            }
            const entry = Object.assign({}, source, {
                url: url,
                alias: String(source.alias || "").trim(),
                rows: Array.isArray(source.rows) ? source.rows : []
            })
            delete entry.id
            delete entry.kind
            const sourceParent = String(source.parent || "")
            const parent = importedGroupIds.get(sourceParent)
                    || (next.some(item => item.id === sourceParent && item.kind === "group")
                        ? sourceParent : "")
            if (parent)
                entry.parent = parent
            else
                delete entry.parent
            knownUrls.add(url)
            next.push(entry)
            ++result.linksAdded
        }

        const added = result.groupsAdded + result.linksAdded
        result.success = added === 0 || root.commit(next)
        return result
    }

    function moveStep(id, direction) {
        const next = root.entries.slice()
        const index = next.findIndex(entry => (entry.id || entry.url) === id)
        if (index < 0)
            return false
        const current = next[index]
        const sameParent = function(item) {
            return (item.kind === "group") === (current.kind === "group")
                    && String(item.parent || "") === String(current.parent || "")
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
}
