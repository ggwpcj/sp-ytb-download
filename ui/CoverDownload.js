.pragma library

// Only task intent lives here. The existing host downloader owns transfer,
// retries, routes, files and cancellation; never poll or fetch from Image.
function ensure(page, taskId) {
    const index = page.taskIndex(taskId)
    if (index < 0) return
    const task = page.taskSnapshot(index)
    const plan = task.coverDownloadPlan || ({})
    if (!plan.url || task.coverPending === true
            || (String(task.coverSource || "").length && !task.coverLoadFailed)) return
    const route = String(task.routeValue || "second")
    page.patchTask(taskId, {coverPending: true, coverLoadFailed: false, coverSource: ""})
    if (task.coverTaskId && task.coverDownloadRoute === route) {
        page.requestDownloadControl(taskId, "cover", "retry", task.coverTaskId)
    } else {
        const values = Object.assign({}, plan, {route: route})
        values.taskKey = String(plan.taskKey || "cover") + "-" + route
        page.patchTask(taskId, {coverDownloadRoute: route})
        page.startDownload(taskId, "cover", values)
    }
}

function failed(page, taskId, message) {
    page.patchTask(taskId, {coverPending: false, coverLoadFailed: true})
    page.spPlugin.log("YTB 缩略图下载失败: " + String(message || "未知错误"))
}

function apply(page, taskId, row) {
    const status = String(row.status || "")
    const nativeId = String(row.task_id || "")
    const terminal = ["completed", "error", "canceled", "removed"].indexOf(status) >= 0
    page.patchTask(taskId, {coverPending: !terminal, coverTaskId: nativeId})
    if (!terminal && nativeId.length) {
        const owners = Object.assign({}, page.downloadTaskOwners)
        owners[nativeId] = {taskId: taskId, kind: "cover"}
        page.downloadTaskOwners = owners
    }
    if (status === "completed")
        page.patchTask(taskId, {coverLoadFailed: false, coverSource: page.fileUrl(row.path)})
    else if (status === "error" || status === "canceled" || status === "removed")
        failed(page, taskId, row.error)
}
