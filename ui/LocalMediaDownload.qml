pragma ComponentBehavior: Bound

import QtQuick 2.15

// Groups two SP download receipts and a local-only, host-owned merge process.
// No private downloader, process launcher, polling loop or filesystem access.
Item {
    id: root
    objectName: "ytbLocalMediaDownload"
    property var spPlugin: null
    property var formatBytes: null
    property var jobs: ({})
    property var requests: ({})
    property var tracks: ({})
    property var mergeQueue: []
    property string activeTask: ""
    property string backendId: ""
    property string processId: ""
    signal taskUpdated(string taskId, var patch)
    signal downloadSourceExpired(string taskId, string reason)

    function owns(taskId) { return !!root.jobs[taskId] }

    function displayBytes(value) {
        return typeof root.formatBytes === "function"
                ? root.formatBytes(value) : String(Math.max(0, Number(value || 0))) + " B"
    }

    function progressSnapshot(job) {
        let completed = 0
        let total = 0
        let speed = 0
        for (let i = 0; i < job.rows.length; ++i) {
            const value = job.rows[i] || ({})
            completed += Math.max(0, Number(value.completed_bytes || 0))
            total += Math.max(0, Number(value.total_bytes || 0))
            speed += Math.max(0, Number(value.speed_bytes_per_second || 0))
        }
        return {completed: completed, total: total, speed: speed,
                progress: total > 0 ? Math.min(95, completed * 95 / total) : 0}
    }

    function downloadDetail(snapshot) {
        const total = snapshot.total > 0 ? root.displayBytes(snapshot.total) : "未知"
        let estimate = ""
        if (snapshot.speed > 0 && snapshot.total > snapshot.completed) {
            const remainingMinutes = Math.max(
                        1, Math.ceil((snapshot.total - snapshot.completed)
                                     / snapshot.speed / 60))
            estimate = " | 预计还需 " + remainingMinutes + " 分钟"
        }
        return root.displayBytes(snapshot.speed) + "/s | "
                + root.displayBytes(snapshot.completed) + "/" + total + estimate
    }

    function sourceExpired(row) {
        const message = String((row || ({})).error || "").toLowerCase()
        return message.indexOf("http 403") >= 0
                || message.indexOf("http 410") >= 0
                || message.indexOf("server replied: forbidden") >= 0
                || message.indexOf("server replied: gone") >= 0
    }

    function discard(taskId) {
        const job = root.jobs[taskId]
        if (!job)
            return
        const jobs = Object.assign({}, root.jobs)
        delete jobs[taskId]
        root.jobs = jobs
        root.mergeQueue = root.mergeQueue.filter(function(id) { return id !== taskId })
        const processOwnsFiles = root.activeTask === taskId && root.processId.length > 0
        if (root.activeTask === taskId) {
            const process = root.processId
            const backend = root.backendId
            root.activeTask = ""
            root.processId = ""
            root.backendId = ""
            if (process.length)
                root.spPlugin.stopProcess(process)
            if (backend.length)
                root.spPlugin.cancel(backend)
        }
        // Pending creation receipts keep their owner until they arrive. The
        // receipt handler then removes the newly created native task because
        // this logical job no longer exists.
        for (let index = 0; index < job.rows.length; ++index) {
            const row = job.rows[index]
            if (!row)
                continue
            delete root.tracks[row.task_id]
            // Completed tracks are intermediates, not the user's final video.
            // Once FFmpeg accepts cleanupDownloads, its host releases them
            // after the process stops; never unlink files still being read.
            if (!processOwnsFiles)
                root.spPlugin.controlDownload("remove", row.task_id, true)
        }
        root.pumpMerge()
    }

    function begin(taskId, plan) {
        if (root.owns(taskId))
            return
        if (!plan.tracks || plan.tracks.length !== 2) {
            root.taskUpdated(taskId, {videoTaskStatus: "error", statusText: "音视频下载计划无效"})
            return
        }
        const job = {output: plan.output, container: plan.container, rows: [null, null],
                     paused: false, queued: false}
        const jobs = Object.assign({}, root.jobs)
        jobs[taskId] = job
        root.jobs = jobs
        root.taskUpdated(taskId, {videoTaskId: "local-" + taskId, videoTaskStatus: "submitting",
                                 statusText: "正在提交音视频轨道下载", progressValue: 0})
        for (let i = 0; i < 2; ++i) {
            const id = String(root.spPlugin.download(Object.assign({}, plan.tracks[i], {
                "showProgressToast": false
            })) || "")
            if (!id.length) {
                root.finish(taskId, "无法提交音视频轨道下载", "")
                return
            }
            const requests = Object.assign({}, root.requests)
            requests[id] = {taskId: taskId, index: i}
            root.requests = requests
        }
    }

    function applyTrack(owner, row) {
        const job = root.jobs[owner.taskId]
        if (!job)
            return
        job.rows[owner.index] = row
        if (row.status === "error" || row.status === "removed" || row.status === "canceled") {
            if (root.sourceExpired(row)) {
                root.downloadSourceExpired(owner.taskId, String(row.error || ""))
                return
            }
            const snapshot = root.progressSnapshot(job)
            const message = "视频下载连接反复中断，已保留下载进度；请重试，仍失败请更换节点后重新解析"
            root.taskUpdated(owner.taskId, {
                videoTaskStatus: "error",
                statusText: message + "  " + root.downloadDetail(snapshot),
                progressValue: snapshot.progress
            })
            root.spPlugin.log("YTB 本地下载暂停等待重试: "
                              + String(row.error || "音视频轨道下载已取消"))
            return
        }
        if (job.paused && row.status !== "paused" && row.status !== "completed")
            root.spPlugin.controlDownload("pause", row.task_id, false)
        const ready = job.rows.every(function(value) { return value && value.status === "completed" })
        if (ready) {
            if (!job.queued) {
                job.queued = true
                root.mergeQueue = root.mergeQueue.concat([owner.taskId])
            }
            root.pumpMerge()
            return
        }
        const snapshot = root.progressSnapshot(job)
        root.taskUpdated(owner.taskId, {
            videoTaskStatus: job.paused ? "paused" : "downloading",
            statusText: (job.paused ? "音视频下载已暂停  " : "正在下载音视频轨道  ")
                        + root.downloadDetail(snapshot),
            progressValue: snapshot.progress
        })
    }

    function pumpMerge() {
        if (root.activeTask.length)
            return
        const queue = root.mergeQueue.slice()
        for (let i = 0; i < queue.length; ++i) {
            const taskId = queue[i]
            const job = root.jobs[taskId]
            if (!job || job.paused)
                continue
            queue.splice(i, 1)
            root.mergeQueue = queue
            root.activeTask = taskId
            root.taskUpdated(taskId, {videoTaskStatus: "downloading",
                                     statusText: "音视频下载完成，正在本地合并", progressValue: 95})
            const info = root.spPlugin.programInfo("") || ({})
            root.backendId = String(root.spPlugin.call("local_merge_request", {
                paths: job.rows.map(function(row) { return row.path }),
                taskIds: job.rows.map(function(row) { return row.task_id }),
                output: job.output, container: job.container, platform: info.platform
            }, 30000) || "")
            if (!root.backendId.length)
                root.finish(taskId, "无法准备本地合并", "")
            return
        }
    }

    function control(taskId, action) {
        const job = root.jobs[taskId]
        if (!job)
            return
        if (action === "retry") {
            for (let index = 0; index < job.rows.length; ++index) {
                if (root.sourceExpired(job.rows[index])) {
                    root.downloadSourceExpired(
                                taskId, String(job.rows[index].error || ""))
                    return
                }
            }
        }
        if (root.activeTask === taskId) {
            root.taskUpdated(taskId, {statusText: "轨道已下载完成，正在本地合并，无需暂停下载"})
            return
        }
        job.paused = action === "pause"
        let controlled = false
        for (let i = 0; i < job.rows.length; ++i) {
            const row = job.rows[i]
            if (!row || row.status === "completed")
                continue
            if (action === "retry" && row.status !== "error"
                    && row.status !== "canceled" && row.status !== "removed")
                continue
            controlled = true
            if (row)
                root.spPlugin.controlDownload(action, row.task_id, false)
        }
        if (action === "retry" && !controlled)
            return
        const snapshot = root.progressSnapshot(job)
        root.taskUpdated(taskId, {videoTaskStatus: job.paused ? "paused" : "downloading",
                                 statusText: (job.paused ? "音视频下载已暂停  "
                                                        : "正在继续音视频下载  ")
                                             + root.downloadDetail(snapshot),
                                 progressValue: snapshot.progress})
        if (!job.paused)
            root.pumpMerge()
    }

    function finish(taskId, error, path) {
        const job = root.jobs[taskId]
        if (!job)
            return
        const jobs = Object.assign({}, root.jobs)
        delete jobs[taskId]
        root.jobs = jobs
        root.mergeQueue = root.mergeQueue.filter(function(id) { return id !== taskId })
        // Keep pending creation receipts until they arrive so a failed sibling
        // cannot leave an orphan track downloading in the background.
        for (let i = 0; i < job.rows.length; ++i) {
            const row = job.rows[i]
            if (row) {
                delete root.tracks[row.task_id]
                root.spPlugin.controlDownload("remove", row.task_id, true)
            }
        }
        if (root.activeTask === taskId) {
            root.activeTask = ""
            root.backendId = ""
            root.processId = ""
        }
        root.taskUpdated(taskId, {videoTaskStatus: error ? "error" : "completed",
            progressValue: error ? 0 : 100,
            statusText: error ? error : "视频下载完成: " + path})
        if (error)
            root.spPlugin.log("YTB 本地下载失败: " + error)
        root.pumpMerge()
    }

    function cancel() {
        const process = root.processId
        const active = root.activeTask
        const backend = root.backendId
        const jobs = root.jobs
        root.jobs = ({})
        root.tracks = ({})
        root.mergeQueue = []
        root.activeTask = ""
        root.backendId = ""
        root.processId = ""
        if (process.length)
            root.spPlugin.stopProcess(process)
        if (backend.length)
            root.spPlugin.cancel(backend)
        for (const id in jobs) {
            // A running process has accepted cleanupDownloads; its host must
            // release these files after stopping, never while FFmpeg reads them.
            if (id === active && process.length)
                continue
            for (const row of jobs[id].rows) {
                if (row)
                    root.spPlugin.controlDownload("remove", row.task_id, true)
            }
        }
    }

    Connections {
        target: root.spPlugin
        function onDownloadStarted(id, response) {
            const owner = root.requests[id]
            if (!owner)
                return
            delete root.requests[id]
            const rows = response && response.result ? response.result.rows || [] : []
            if (!response || !response.ok || !rows.length || !rows[0].task_id) {
                root.finish(owner.taskId, String((response && response.error) || "轨道下载未返回任务"), "")
                return
            }
            if (!root.jobs[owner.taskId]) {
                root.spPlugin.controlDownload("remove", rows[0].task_id, true)
                return
            }
            root.tracks[rows[0].task_id] = owner
            root.applyTrack(owner, rows[0])
        }
        function onDownloadProgress(row) {
            const owner = root.tracks[row.task_id]
            if (owner)
                root.applyTrack(owner, row)
        }
        function onBackendFinished(id, method, response) {
            if (!root.activeTask.length || id !== root.backendId)
                return
            root.backendId = ""
            if (!response || !response.ok) {
                root.finish(root.activeTask, String((response && response.error) || "无法准备本地合并"), "")
                return
            }
            root.processId = String(root.spPlugin.startProcess(response.result.process) || "")
            if (!root.processId.length)
                root.finish(root.activeTask, "无法启动本地合并", "")
        }
        function onProcessFinished(id, response) {
            if (!root.activeTask.length || id !== root.processId)
                return
            const value = response || ({})
            const path = String(value.path || "")
            const error = value.ok && !value.stopped && path.length ? ""
                : String(value.error || value.stderr || "本地合并未生成文件").slice(-1000)
            root.finish(root.activeTask, error, path)
        }
    }
    Component.onDestruction: root.cancel()
}
