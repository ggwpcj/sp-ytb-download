# sp-YTB下载 铁律手册（Iron Rules）

> **用途（每次执行前必读）**：本手册收录 **sp-YTB下载（`sp-ytb-download-v1`）** 开发与发布过程中不可违反的铁律与踩坑教训。开发前、发布前第一件事就是读本手册。

---

## 铁律总表

| 编号 | 铁律 | 说明/后果 |
| --- | --- | --- |
| R-1 | **写完 `lists.yaml` 的 `sha256` 后禁止重打包** | SP 校验线上 `lists.yaml` 的 `sha256` == 实际下载的 `.pkg` 哈希；重打包会导致哈希变化 → SP 校验失败。 |
| R-2 | **版本号不许擅自递增** | 当前版本 `1.39`（`最低SP版本: '3.1'`、`插件API版本: 24`）。改版本需用户同意；`METADATA.yaml` 与 `lists.yaml` 版本必须一致。已安装过的版本不要同版本号覆盖重发（SP 可能判定“无需更新”）。 |
| R-3 | **`sha256` 一律小写** | `lists.yaml` 写大写哈希可能导致 SP 校验不匹配。 |
| R-4 | **严禁把 `bin/` 二进制文件打入 `.pkg` 或提交 Git** | `yt-dlp.exe`、`qjs.exe`、`ffmpeg.exe` 体积大且由 SP 在运行时按 `local_resolver.py` 清单按需下载并校验 SHA-256。必须保留 `.sp-package-ignore` 中的 `bin`。 |
| R-5 | **本地组件版本与 SHA-256 必须锁定** | `worker/local_resolver.py` 中的 `YTDLP_VERSION`、`QUICKJS_VERSION`、`FFMPEG_REVISION` 及 `ASSETS`/`FFMPEG_ASSETS` 摘要不得使用未校验的动态远程脚本或运行时自更新。 |
| R-6 | **严禁关闭全局 TLS 校验** | 在线解析服务 `ytbdl.undo.it` 使用固定 `DIRECT_SERVICE_CERTIFICATE_SHA256` 校验；媒体直链异常证书交由 SP 公共下载器按插件与域名隔离确认并记忆。 |
| R-7 | **`git remote` 带 token 推送后立即还原** | token 泄入 `origin` 是严重安全事故。推完立即执行 `git remote set-url origin "https://github.com/ggwpcj/sp-ytb-download.git"`。 |
| R-8 | **token 绝不写入仓库/提交/包/聊天** | 仅存放在本机隔离路径 `D:\gugechajian-0905\GITHUB_TOKEN.txt` 临时读取。 |
| R-9 | **临时/杂散文件禁止留源码目录** | 测试脚本、`__pycache__`、`.pyc`、`.pkg` 等不得留在 `D:\sp-YTB下载`。构建产物与临时脚本统一放 `C:\SPytb-buildw\`。 |
| R-10 | **打包 `--output` 必须用全新不存在的目录** | 打包器拒绝覆盖已存在目录（报 `FileExistsError`）。 |
| R-11 | **改动必须先在本地验收（`py_compile`/QML校验/单测）再提交** | 跳过验收的发布等于无效发布或破坏既有功能。 |
| R-12 | **改完同步更新手册** | 流程变更补进《开发操作手册》/《上传部署手册》；新教训追加进本手册。 |
| R-13 | **发布后必须远程下载验证哈希（`HASH_MATCH`）** | 上传 Release 后必须实际下载验证 `远程哈希 == 本地哈希 == 报告哈希`。 |
| R-14 | **不要直接修改上游 `spworker2026/plugins` 仓库** | 无写权限，官方目录更新只能通过个人 fork（`ggwpcj/plugins`）提 PR。 |
| R-15 | **PowerShell 内联 `python -c` 写正则易报语法/转义错误** | 复杂校验逻辑写成独立 `.py` 文件放在 `C:\SPytb-buildw\` 再执行。 |
| R-16 | **按需准备 FFmpeg，不强制前置下载** | 仅解析、下载完整音视频或字幕时，只准备 `yt-dlp` 与 `qjs`；只有下载分离音视频流需要混流时才准备 `ffmpeg`。组件失败须明确报组件名，不能与视频解析错误混淆。 |
| R-17 | **音轨语言绝不从字幕推断** | 遵循 `worker/audio_tracks.py` 原则：优先中文（`zh`/`cmn`/`yue`），其次原声；在线解析未标明音轨时，下载前通过本地解析核对。 |
| R-18 | **严格沿用用户所选代理线路，不自动跳线** | 默认 `second`（二级代理），可切 `front`（一级代理）。线路未连接时由 SP 统一提示，插件不得私自切换线路。 |
| R-19 | **不完整播放清单/频道超时不充当完整结果** | 获取播放清单或频道列表超时、被取消或超过宿主输出上限时，明确提示失败；频道刷新失败时保留已有缓存，不覆写丢失。 |
| R-20 | **改代码前先读手册** | 动代码前先过一遍《开发操作手册》和本手册，防止凭记忆破坏源码契约。 |
| R-21 | **清除已完成记录不得删除本地文件** | 底部“清除已完成”只清理列表状态记录，绝不删除磁盘上已下载的视频/字幕/封面文件，也不清除下载中/暂停/失败的任务。 |
| R-22 | **打包器契约校验不可绕过** | `METADATA.yaml` 必须含 `最低SP版本`（`'3.1'`）与 `插件API版本`（`24`）；所有 `spPlugin.*` 与 QML 组件必须在对应 API 合约内；在线 `lists.yaml` 须与包内版本/API 字段一致。 |
| R-25 | **状态必须有出口：计数要渲染、映射丢失要兜底、终态要幂等** | 任何下载完成/失败/取消状态都必须渲染到用户可见处；任务映射表未命中时须兜底重建而非静默 `return`；同一终态只计一次数。 |
| R-26 | **业务提示不得直接覆盖绑定好的宿主 `statusText`** | 若 `statusText` 已写成 QML 绑定表达式，直接 `root.statusText = "..."` 会破坏绑定。应通过独立的临时状态通道或统一函数更新状态栏。 |
| R-27 | **提功能前先查 SP API 权威能力表，不假设宿主能力** | `openExternalUrl()` 仅接受 `https://`（拒绝 `file:///`）；`startProcess()` 只能运行 `METADATA.yaml` 的 `执行程序` 中声明的自带程序，不能传入系统命令或任意路径（如 `explorer.exe`）。做不到的能力用合规替代方案（如显示路径 + 复制）。 |

---

## 一、SP 平台通用踩坑要点速查

1. **SP 在线更新校验失败**：几乎都是因为先写了 `lists.yaml` 的 `sha256` 又重打包，或者填了大写哈希、或者 Release asset 传错文件。严格按「打包 → 上传 → 远程下载核对哈希 → 写小写哈希到 `lists.yaml` → 不再重打包」执行。
2. **Git Push 输出在 stderr**：在 PowerShell 中 `git push` 的进度信息会输出到 `stderr`，不要把正常进度红字误判为失败；以 `$LASTEXITCODE -eq 0` 和远端 commit SHA 为准。
3. **独立仓库规范**：`sp-YTB下载` 使用独立仓库 `ggwpcj/sp-ytb-download`，Release Tag 直接用 `vX.Y`，包名为 `sp-sp-ytb-download-v1-vX.Y.pkg`。

---

## 二、发布前 3 分钟自检清单

1. ☐ 通读本手册（铁律 R-1 ~ R-27）
2. ☐ 确认《开发操作手册》本地验收全过
3. ☐ `git status` 干净，无 `bin/`、`__pycache__`、临时脚本、token
4. ☐ `METADATA.yaml` 与 `lists.yaml` 版本、API 版本、最低 SP 版本一致
5. ☐ 打包 `--output` 使用全新目录，且 `package-report.json` 中不含 `bin/`
6. ☐ 上传 Release 后已执行远程下载哈希校验（`HASH_MATCH=True`）
7. ☐ `lists.yaml` 写入**小写** `sha256` 并推送，且此后未重打包
8. ☐ 三本手册已同步更新并回填真实发布数字

---

## 三、新增铁律记录区（后续新教训追加于此）

- （暂无，后续追加）
