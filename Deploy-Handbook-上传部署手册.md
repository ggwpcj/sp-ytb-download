# sp-YTB下载 上传部署手册（Deploy Handbook）

> **用途（必读）**：本手册是 **sp-YTB下载（`sp-ytb-download-v1`）** 发布/部署（打包、上传 GitHub Release、更新在线清单、接入 SP / 提交 PR）的权威步骤。
> 每次发布前必须先读：《铁律手册 Iron-Rules-铁律手册.md》（先看禁忌）+ 本手册（再按步骤执行）。
> 代码修改本身由《开发操作手册 DevOps-Handbook-开发操作手册.md》负责，发布部署由本手册负责。

---

## 〇、本次发布前快照（每轮复制一份填写）

```text
发布轮次  : v1.30 紧急修复（移除无效 Overlay.modal、独立 PresetDialog.qml 恢复界面加载） ✅ 2026-12 已完成
插件名称  : sp-YTB下载（sp-ytb-download-v1）
版本      : 1.30（最低SP版本 3.1 / 插件API版本 24）
包名      : sp-sp-ytb-download-v1-v1.30.pkg
sha256    : 5fb3b3ab4b2a42cc1f62025c75717330ca33456fa559316f4309c6b3b3820fff ✅
打包输出  : C:\SPytb-buildw\pkg-v1.30-r1（API 24 打包器，5项校验全过）
ReleaseTag: v1.30
Release ID: 483388136
asset ID  : 885591716 ✅ HASH_MATCH=True
独立仓库  : https://github.com/ggwpcj/sp-ytb-download
```

---

## 一、SP 在线更新机制与校验契约（部署铁律）

```text
SP 校验：线上 lists.yaml 的 sha256 == 实际下载的 pkg 文件哈希
（包内自带的 lists.yaml 不参与 SP 校验）
```

**必须遵守的顺序：**
1. 先打包 → 得 `.pkg` + 真实 `sha256`。
2. 上传 `.pkg`（新版本=创建 Release；沿用版本=删旧 asset → 重传同名）。
3. 远程下载 `.pkg` → 验证 `远程哈希 == 本地打包哈希 == 期望`（三处一致）。
4. 把该**已验证哈希**写进线上 `lists.yaml` 的 `sha256`（**小写**），提交推送。
5. **写完哈希后禁止重打包**（哈希会变 → SP 校验失败）。

---

## 二、前置条件

1. Python 3.10+，`python` 可用。
2. 7-Zip：`C:\Program Files\7-Zip\7z.exe`。
3. 打包器：`D:\sp-YTB下载\sp-plugin-packager\package_plugin.py`（支持 API 24；已在 `.sp-package-ignore` 与 `.gitignore` 中排除）。
4. Token：`D:\gugechajian-0905\GITHUB_TOKEN.txt`（敏感，仅临时 remote / API 用，推后立即还原；绝不写入任何文件/提交/包/聊天）。
5. 源码目录：`D:\sp-YTB下载`。
6. 发布仓库：`https://github.com/ggwpcj/sp-ytb-download.git`（独立仓库，与 `ggwpcj/sp-plugin-library` 网盘插件完全隔离）。
7. 商城 PR fork（如需提交官方目录）：`C:\SPytb-buildw\pluginfork`（origin 指向 fork `ggwpcj/plugins`，勿指向上游 `spworker2026/plugins`，见铁律 R-14）。

---

## 三、完整部署步骤（按顺序执行，禁止跳步）

### 步骤 1：确认开发阶段已验收
回到《开发操作手册 DevOps-Handbook-开发操作手册.md》勾完「四、本地验收清单」全项；源码已 commit。**未验收不发版。**

### 步骤 2：生成/核对源码校验（若代码改动）
```powershell
python -m py_compile "D:\sp-YTB下载\worker\main.py" `
  "D:\sp-YTB下载\worker\service.py" `
  "D:\sp-YTB下载\worker\local_resolver.py" `
  "D:\sp-YTB下载\worker\audio_tracks.py"

python "C:\SPytb-buildw\qmlcheck2.py" "D:\sp-YTB下载\ui\main.qml"
```
- **打包排除确认**：确认 `D:\sp-YTB下载\.sp-package-ignore` 包含 `bin`（本地二进制 `yt-dlp.exe`、`qjs.exe`、`ffmpeg.exe` 由 SP 在运行时按需下载并做 SHA-256 校验，**不得**打入 `.pkg`）。
- 确保源码目录内无 `__pycache__`、临时测试脚本、凭据文件或下载产物。

### 步骤 3：确认 `lists.yaml` 为待发布版本内容
若使用独立清单或在 `lists.yaml` 中登记，确保字段与 `METADATA.yaml` 一致：
```yaml
- name: sp-YTB下载
  id: sp-ytb-download-v1
  version: '1.24'
  api_version: 24
  minimum_sp_version: '3.1'
  package: https://github.com/ggwpcj/sp-plugin-library/releases/download/ytb-v1.24/sp-ytb-download-v1.24.pkg
  sha256: <占位，步骤 8 再填真实哈希>
  author: ggwpcj
  introduction: <本次功能介绍>
```
> `version`、`api_version`、`minimum_sp_version` 必须与 `D:\sp-YTB下载\METADATA.yaml` 中的 `插件版本`、`插件API版本`、`最低SP版本` 一致。

### 步骤 4：打包（`sp-plugin-packager`）
```powershell
python "C:\SPytb-buildw\sp-plugin-packager\package_plugin.py" `
  --source "D:\sp-YTB下载" `
  --output "C:\SPytb-buildw\pkg-vX.Y-rN" `
  --release-url "https://github.com/ggwpcj/sp-plugin-library/releases/download/ytb-vX.Y" `
  --author "ggwpcj" `
  --introduction "<本次功能介绍>" `
  --seven-zip "C:\Program Files\7-Zip\7z.exe"
```
- `--output` 每次用**全新不存在的目录**（已存在会报 `FileExistsError`）。
- 记录输出 `package-report.json` 中的 `file`、`sha256`、`bytes`、`source_files`。
- 逐项核对 `source_files`：应包含 `METADATA.yaml`、`README.md`、`.sp-package-ignore`、`ui/*`、`worker/*` 等源码文件，**绝不能包含 `bin/`、`__pycache__/`、token 或临时脚本**。
- verification 应包含 `manifest, plugin-api-capabilities, python-syntax, archive-round-trip, all-file-hashes`。
- `--release-url` 必须是固定版本 HTTPS 目录、不带 `latest`/凭据/查询参数。

### 步骤 5：上传/替换 GitHub Release asset
```powershell
$token = (Get-Content -LiteralPath "C:\SPytb-buildw\GITHUB_TOKEN.txt" -Raw).Trim()
$headers = @{ Authorization = "token $token"; Accept = "application/vnd.github+json" }

# 1. 新版本首次发布：创建 Release（tag_name = name = ytb-vX.Y）
$releaseBody = @{
    tag_name = "ytb-vX.Y"
    name = "sp-YTB下载 vX.Y"
    body = "<本次更新说明>"
    draft = $false
    prerelease = $false
} | ConvertTo-Json
$rel = Invoke-RestMethod -Method Post -Uri "https://api.github.com/repos/ggwpcj/sp-plugin-library/releases" -Headers $headers -ContentType "application/json; charset=utf-8" -Body $releaseBody
# 记录 $rel.id 作为 <RELEASE_ID>

# 若同版本覆盖：先删旧 asset
# Invoke-RestMethod -Method Delete -Uri "https://api.github.com/repos/ggwpcj/sp-plugin-library/releases/assets/<旧ASSET_ID>" -Headers $headers

# 2. 上传新包
$pkgPath = "C:\SPytb-buildw\pkg-vX.Y-rN\sp-ytb-download-vX.Y.pkg"
$uploadUrl = "https://uploads.github.com/repos/ggwpcj/sp-plugin-library/releases/$($rel.id)/assets?name=sp-ytb-download-vX.Y.pkg"
$data = [System.IO.File]::ReadAllBytes($pkgPath)
$resp = Invoke-RestMethod -Method Post -Uri $uploadUrl -Headers $headers -ContentType "application/octet-stream" -Body $data
# 记录 $resp.id（新 asset id）与 $resp.browser_download_url（即接入 SP 的直链）
```

### 步骤 6：远程下载验证哈希（必做，HASH_MATCH）
```powershell
$downloadUrl = "https://github.com/ggwpcj/sp-plugin-library/releases/download/ytb-vX.Y/sp-ytb-download-vX.Y.pkg"
Invoke-WebRequest -Uri $downloadUrl -OutFile "C:\SPytb-buildw\remote-ytb-vX.Y.pkg"
$remote = (Get-FileHash -LiteralPath "C:\SPytb-buildw\remote-ytb-vX.Y.pkg" -Algorithm SHA256).Hash.ToLowerInvariant()
$local  = (Get-FileHash -LiteralPath "C:\SPytb-buildw\pkg-vX.Y-rN\sp-ytb-download-vX.Y.pkg" -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Output "LOCAL=$local"
Write-Output "REMOTE=$remote"
Write-Output "HASH_MATCH=$($remote -eq $local)"
```

### 步骤 7：提交并推送源码
```powershell
git -C "D:\sp-YTB下载" add .
git -C "D:\sp-YTB下载" commit -m "<说明>"

$token = (Get-Content -LiteralPath "C:\SPytb-buildw\GITHUB_TOKEN.txt" -Raw).Trim()
git -C "D:\sp-YTB下载" remote set-url origin "https://x-access-token:$token@github.com/ggwpcj/sp-plugin-library.git"
git -C "D:\sp-YTB下载" push origin main
git -C "D:\sp-YTB下载" remote set-url origin "https://github.com/ggwpcj/sp-plugin-library.git"
Write-Output "REMOTE_RESTORED"
```

### 步骤 8：把已验证哈希写入 `lists.yaml` 并推送（关键）
编辑 `lists.yaml` 的 `sha256:` 为步骤 6 的**小写** 64 位哈希，提交推送后抓 raw 验证：
```powershell
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/ggwpcj/sp-plugin-library/main/lists.yaml" -OutFile "C:\SPytb-buildw\my-lists.yaml"
# 确认 raw 内容：name=sp-YTB下载、version=X.Y 且 sha256=新哈希
```
> 顺序注意：先步骤 4 打包 → 上传 → 验证 → **最后**填哈希。填完哈希后**不再重打包**（铁律 R-1）。

### 步骤 9：回填手册真实发布数字（必做）
在拿到 Release / asset / commit SHA 的**当下**立即更新三本手册，把 `<部署后回填>` 替换为真实值：
1. 本手册「〇、本次发布前快照」+「五、版本历史」
2. 《开发操作手册》「六、修改记录」
3. 《铁律手册》R-2 当前版本号

### 步骤 10：SP 端接入与验证
- **方式 A（清单源接入）**：SP 自定义清单源指向 `https://raw.githubusercontent.com/ggwpcj/sp-plugin-library/main/lists.yaml`，刷新/检查更新 → 检测到 `sp-YTB下载` 新版并安装。
- **方式 B（直链安装）**：直接使用步骤 5/6 验证过的 `.pkg` Release 下载链接导入 SP：
  `https://github.com/ggwpcj/sp-plugin-library/releases/download/ytb-vX.Y/sp-ytb-download-vX.Y.pkg`
- 安装后实测：在线解析、本地 `yt-dlp + qjs` 备用解析、按需拉取 `ffmpeg`、代理线路切换（二级/一级）、频道预设与下载队列均正常。

---

## 四、部署验收清单（每次全过）

- [ ] `py_compile` 与 `qmlcheck2.py` 全过
- [ ] `.pkg` 已打包：逐项核对 `source_files` 不含 `bin/`、`__pycache__/` 等运行/二进制数据，5 项 verification 全过
- [ ] Release / asset 上传或替换完成（记录 Release ID 与新 asset ID）
- [ ] 远程下载哈希 == 本地 == `package-report.json`（HASH_MATCH）
- [ ] 源码已 push；token remote 已还原
- [ ] `lists.yaml` sha256（小写）已写入并 push；raw 已确认
- [ ] SP 自测通过（在线/本地解析、下载、预设、代理路由）
- [ ] 手册已同步更新并回填真实发布数字（非占位符）
- [ ] 发布前已建备份分支/tag（如 `backup/ytb-vX.Y-<日期>`）

---

## 五、版本历史

- **v1.24（2026-12 基线）**：新版 SP 原生 QML + Python 视频下载插件（`sp-ytb-download-v1`，最低 SP 版本 `3.1`，API 版本 `24`），支持在线解析优先 + 本地 `yt-dlp`/`qjs` 兜底、按需下载 `ffmpeg` 混流、音轨优先中文/原声、频道预设与播放清单批量解析、SP 公共下载器断点续传与单域名证书隔离信任。
