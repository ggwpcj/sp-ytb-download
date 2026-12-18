# sp-YTB下载 开发操作手册（DevOps Handbook）

> **用途（必读）**：本手册是**修改插件源代码（`D:\sp-YTB下载`）时的权威操作步骤**。
> **每次动代码前必须先读本手册**，按「三、完整开发步骤」逐步执行；严禁凭记忆/猜测修改，以免破坏既有功能。
> 部署（打包/上传/发版）见《上传部署手册 Deploy-Handbook-上传部署手册.md》；失败教训与铁律见《铁律手册 Iron-Rules-铁律手册.md》。

**版本基线**：当前发布版本 `1.40`（插件 ID：`sp-ytb-download-v1`，最低 SP 版本：`3.1`，插件 API 版本：`24`）。

---

## 〇、目录结构与守则

| 文件 | 作用 |
| --- | --- |
| `METADATA.yaml` | 插件元数据（插件ID `sp-ytb-download-v1` / 名称 `sp-YTB下载` / 版本 `1.40` / API版本 `24` / `bin/` 执行程序清单） |
| `README.md` | 插件功能说明与行为契约 |
| `.sp-package-ignore` | 打包忽略规则（排除 `bin`，首次使用时按需下载） |
| `ui/main.qml` | 主界面、任务队列管理、批量解析队列、代理线路与统一画质控制 |
| `ui/DownloadQueuePanel.qml` | 下载队列筛选、全局队列操作和下载任务列表 |
| `ui/PresetManagerPanel.qml` | 预设列表、选择/拖拽、分组管理与导入导出操作 |
| `ui/SideNavRail.qml` | 主界面侧栏导航与当前页面高亮 |
| `ui/YtbTaskCard.qml` | 单条下载任务卡片（勾选、画质/字幕/语言选择、进度与状态展示、原地重解析） |
| `ui/LocalResolverController.qml` | 本地解析控制器（按需检查/下载 `yt-dlp`、`qjs`、`ffmpeg`，驱动本地进程解析与频道/清单解析） |
| `ui/LocalMediaDownload.qml` | 分离音视频下载与本地 FFmpeg 混流控制器 |
| `ui/ChannelPresetStore.qml` | 频道与播放清单预设持久化存储 |
| `ui/AudioTrackSelection.js` | 前端音轨匹配与选择辅助逻辑 |
| `ui/ChannelPresetData.js` | 频道 / 播放清单 URL 规范化与预设解析辅助逻辑 |
| `ui/CoverDownload.js` | 缩略图封面下载、去重与重试控制 |
| `worker/main.py` | 后端入口，导出所有供 QML 调用的请求构造与响应规范化函数 |
| `worker/service.py` | 在线解析服务适配（`https://ytbdl.undo.it`，固定 SHA-256 证书校验）与下载请求构造 |
| `worker/local_resolver.py` | 本地 `yt-dlp` + `QuickJS` 解析、频道/播放清单提取、FFmpeg 混流请求与固定组件 SHA-256 清单 |
| `worker/audio_tracks.py` | 音轨元数据描述（`describe_audio`）与语言偏好排序（`audio_rank`、`audio_choices`） |

**守则**：
1. 业务源码、元数据及手册均在 `D:\sp-YTB下载` 维护；`.sp-package-ignore`（排除 `bin`）与 `.gitignore` 不得误删。
2. 临时测试脚本、凭据和构建产物统一放到 `C:\SPytb-buildw\`，严禁留在 `D:\sp-YTB下载` 内。
3. 每次改完必须跑「四、本地验收清单」全部通过才算“可发布”。

---

## 一、SP 插件工作方式与核心架构

1. **宿主托管架构（无直连外网 / 无裸起进程）**
   - 前端（QML）与后端（Python Worker）不直接发起网络请求或启动子进程，所有 HTTP 请求、进程执行（`yt-dlp`、`qjs`、`ffmpeg`）和断点下载均由 **SP 公共网络总管 / 公共下载器** 统一托管执行。
   - Worker 的职责是：**构造指令**（`*_request`）和**规范化返回**（`normalize_*`）。

2. **双引擎解析机制**
   - **在线解析优先**（[worker/service.py](file:///d:/sp-YTB下载/worker/service.py)）：请求 `https://ytbdl.undo.it`（使用 `DIRECT_SERVICE_CERTIFICATE_SHA256` 固定证书校验，单域名直链异常证书交由 SP 公共下载器按插件与域隔离记忆）。
   - **本地备用解析**（[worker/local_resolver.py](file:///d:/sp-YTB下载/worker/local_resolver.py)）：在线解析失败时回退至本地 `yt-dlp` + `QuickJS (qjs)`；支持单个视频（11 位 ID）、带 `list=` 的播放清单以及频道（首页 / `/videos` / `/shorts` / `/streams`）。
   - **按需组件准备**：元数据解析、完整音视频及字幕下载仅需 `yt-dlp` + `qjs`；仅当用户选择**分离音视频流**画质时，才在下载前按需准备 `ffmpeg`。组件版本与 SHA-256 锁定在 `local_resolver.py` 中。

3. **音轨与画质策略**
   - 画质选项按 H.264、AV1 等编码区分，同分辨率优先排列 H.264。
   - 语音优先中文（`zh`/`cmn`/`yue`），没有中文时使用原声；不从字幕推断音轨语言（[worker/audio_tracks.py](file:///d:/sp-YTB下载/worker/audio_tracks.py)）。
   - 在线解析未标明音轨时，下载前通过本地解析核对，并严格沿用当前所选代理（二级代理 `second` / 一级代理 `front`），不自动切换线路。

---

## 二、SP 在线更新机制（校验契约，部署时用）

```text
SP 校验：线上 lists.yaml 的 sha256 == 实际下载的 pkg 文件哈希
（包内自带的 lists.yaml 不参与 SP 校验）
```

关键顺序（部署手册有完整命令）：
1. 先打包 → 得到 `.pkg` 与真实 `sha256`。
2. 上传 `.pkg` 到 GitHub Release（Tag 建议 `ytb-vX.Y`）。
3. 远程下载 `.pkg` 验证 `远程哈希 == 本地打包哈希 == 期望`。
4. 把该**已验证哈希**写进线上 `lists.yaml` 的 `sha256`（小写），再提交推送。
5. **写完哈希后禁止再重打包**（哈希变，SP 校验失败）。

---

## 三、完整开发步骤（每次修改按此执行）

### 步骤 1：定位修改文件
按需求定位到 `ui/*.qml` / `ui/*.js` / `worker/*.py` / `METADATA.yaml` / `README.md` 之一。

### 步骤 2：修改代码
- Python 遵循仓库风格：`from __future__ import annotations`、类型注解、保持注释简洁。
- 严格遵守 `SP` API 契约（当前 `插件API版本: 24`、`最低SP版本: '3.1'`），不引入未登记的 `spPlugin.*` 或 QML 组件。
- 如需升级版本号，须经用户确认后同步更新 `METADATA.yaml`（以及发版时的 `lists.yaml`）。

### 步骤 3：本地校验
```powershell
python -m py_compile "D:\sp-YTB下载\worker\main.py" `
  "D:\sp-YTB下载\worker\service.py" `
  "D:\sp-YTB下载\worker\local_resolver.py" `
  "D:\sp-YTB下载\worker\audio_tracks.py"

python "C:\SPytb-buildw\qmlcheck2.py" "D:\sp-YTB下载\ui\main.qml"
```
- `py_compile` 通过 = Python 语法无误。
- `qmlcheck2.py` 检查所有 `.qml` 文件括号配对及关键结构。

### 步骤 4：逻辑单元测试（后端改动必跑）
在 `C:\SPytb-buildw\` 编写或运行临时测试脚本（**不要放进 `D:\sp-YTB下载` 源码目录**），覆盖：
- `service.py`：`_video_id`（watch / shorts / youtu.be / 11 位 ID）、`resolve_request`、`normalize_resolve`、`prepare_request`、`progress_request`、`video_download`、`subtitle_download`。
- `local_resolver.py`：`local_components`（`resolve` / `merge` / `all` 各平台清单）、`local_resolve_request`、`playlist_request`、`channel_request`、`local_merge_request`。
- `audio_tracks.py`：`describe_audio`、`audio_rank`、`audio_choices`。

### 步骤 5：Git 提交（源码目录内）
```powershell
git -C "D:\sp-YTB下载" status
git -C "D:\sp-YTB下载" add .
git -C "D:\sp-YTB下载" commit -m "<功能说明>"
```
提交前确认 `git status` **没有杂散文件**（临时脚本、`__pycache__` 和 `bin/` 不应被提交），并确认 `.sp-package-ignore` 存在且包含 `bin`。

### 步骤 6：同步更新手册
- 在「六、修改记录」追加本轮完成的最终步骤（含验收说明）。
- 若架构或契约变更，同步更新「一、SP 插件工作方式与核心架构」。
- 若踩坑新增教训，追加到《铁律手册 Iron-Rules-铁律手册.md》。

### 步骤 7：部署发布
改动验收合格后，转《上传部署手册 Deploy-Handbook-上传部署手册.md》执行打包、上传 Release、远程校验与清单更新。

---

## 四、本地验收清单（每项必须过）

- [ ] `python -m py_compile` 全部 4 个 `worker/*.py` 通过
- [ ] QML 语法校验（括号配对、无未登记宿主能力调用）通过
- [ ] 后端单元测试全部 PASS（在线解析、本地解析、音轨偏好、频道/清单规范化）
- [ ] `git status` 无杂散文件（无 `bin/`、无 `__pycache__`、无临时脚本）
- [ ] 若升级版本：`METADATA.yaml` 与 `lists.yaml` 版本号一致
- [ ] 状态提示均渲染到可见界面位置，不破坏 `statusText` 绑定（见铁律 R-25 / R-26）

---

## 五、各文件职责与常见改动入口

| 需求 | 改哪里 |
| --- | --- |
| 主界面布局 / 队列 / 批量控制 / 代理与画质总控 | `ui/main.qml` |
| 单任务卡片 UI / 画质字幕下拉 / 原地刷新按钮 | `ui/YtbTaskCard.qml` |
| 本地组件下载校验 / `yt-dlp` 进程调度 | `ui/LocalResolverController.qml` |
| 分离音视频下载与 FFmpeg 混流合并 | `ui/LocalMediaDownload.qml` |
| 频道预设保存与恢复 | `ui/ChannelPresetStore.qml`、`ui/ChannelPresetData.js` |
| 封面缩略图下载与重试 | `ui/CoverDownload.js` |
| 音轨选择与中文/原声偏好 | `ui/AudioTrackSelection.js`、`worker/audio_tracks.py` |
| 在线解析接口（`ytbdl.undo.it`）与证书校验 | `worker/service.py` |
| 本地 `yt-dlp` / `qjs` / `ffmpeg` 版本、SHA-256 与参数 | `worker/local_resolver.py` |
| 插件 ID / 名称 / 版本 / API 版本 / 窗口尺寸 | `METADATA.yaml` |

---

## 六、修改记录（每完成一轮，把最终验收合格的步骤追加在此）

### v1.24（基线）—— 专属手册初始化
- 内容：将原有开发、部署、上传与铁律手册统一迁移并定制为 `sp-YTB下载`（`sp-ytb-download-v1`）专属手册，源码路径统一为 `D:\sp-YTB下载`，构建产物目录统一为 `C:\SPytb-buildw`。

### v1.39（已发布）—— 预设管理与队列工具栏精简
- 内容：预设支持单选/多选、拖拽分组、分组排序和 JSON 合并导入/导出；下载队列改为单排筛选与批量操作；侧栏当前页改用整块颜色高亮。
- 验收：Python 编译、QML 解析、插件 API 契约、归档往返及文件哈希校验通过；Release `487878042` / asset `901059270` 远端哈希匹配。SP 内交互仍需安装后实测。

### v1.40（已发布）—— 恢复已保存预设的加载
- 内容：不再用 `Array.isArray` 判断 SP 持久化返回的 `QVariantList`，按 `length` 和索引复制列表，避免已有预设被当作空列表。
- 验收：打包器 manifest、插件 API、Python 语法、归档往返及文件哈希校验通过；远端包与本地包、报告 SHA-256 匹配。SP 宿主运行验证仍待安装测试。

---

## 七、验收后交付

发布动作由《上传部署手册 Deploy-Handbook-上传部署手册.md》负责，本手册只管到“验收合格”。验收通过、代码提交后，转部署手册。
