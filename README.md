# 英语刷题跑酷（English Parkour）

Godot 4 平台跳跃 + 英语单词答题游戏，含多地图、剧情、词包与音效。

## 运行

1. 用 Godot 4.x 打开 project.godot
2. F5 运行主场景 ui/TabHost.tscn（标签页壳层，首页 / 单词包 / 学习报告 / AI 老师 / 游戏都在标签内）

## 目录

- main/ 场景与主流程
- characters/ 角色控制（跑酷 / 平台）
- world/ 地形生成、地图配置、剧情导演
- ui/ HUD、答题面板、背包、摇杆；ui/pages/ 标签页（首页以外的词包 / 报告 / AI 老师）
- data/ 题库、词包、答题归一化
- assets/ 音频与贴图
- launcher/ 独立启动器工程（自动更新）
- site/ 静态更新页与 version.json 清单示例

## AI 英语老师（云端 HTTP 服务）

- 服务基址 `https://englishaiteacher.traesite.cn`，模型 `english-teacher`，OpenAI chat.completion 兼容；服务端自带「小英老师」人设，只取最后一条 `role=user`。
- 游戏内入口：首页右上角「AI 英语老师」胶囊按钮（1280×720 与 1440p 都不遮挡地图卡片），点击在现有标签容器内新开「AI 老师」标签页（快捷键 Ctrl+4），不是弹窗 / 全屏覆盖。切走再切回，会话保持（关闭该标签页则会话结束）。
- 网络封装：[EnglishTeacherClient.gd](autoloads/EnglishTeacherClient.gd)（autoload 单例）。已处理：
  - `POST /v1/chat/completions` 仅此处需要 `Authorization: Bearer <KEY>`；`GET /health` / `GET /v1/models` 不需要鉴权；
  - 客户端 40 秒超时（HTTPRequest.timeout + 单调时钟兜底，网关约 30 秒超时）；
  - 503 `model_warming`：显示「老师正在准备中…」及下载进度，轮询 `GET /health`，模型 `loaded=true` 后自动续发；按 `retry_after_seconds` 重试，最多 30 次（非 `model_warming` 的 503 直接给提示，不会拖进轮询）；
  - 504 `request_timeout`：`max_tokens` 160 → 96 重试一次，仍失败返回「老师想得有点久，请再说一次～」；
  - 串行队列：服务单序列推理，客户端同一时刻只发一个对话请求，其余排队；
  - `content` 统一 `strip_edges()`；空回复先补一句 `。Answer in one short sentence.` 并用 96 tokens 重试一次（实测部分中文短句会让模型跑飞返回空），仍为空 / `finish_reason=length` 截断再给兜底文案；
  - 可选代理：若系统设置了 `HTTPS_PROXY` / `HTTP_PROXY` 会自动走代理，`127.0.0.1` / `localhost` 始终直连。

### API Key 配置（不要提交到仓库）

按优先级读取：

1. 环境变量 `CHAT_API_KEY`（推荐自测 / 启动器注入）；
2. `user://ai_teacher.cfg`（Windows 默认在 `%APPDATA%\Godot\app_userdata\英语刷题跑酷\ai_teacher.cfg`）；
3. 游戏可执行文件同目录的 `ai_teacher.cfg`（安装目录 / 启动器注入；macOS 会向上找两层，兼容 `.app/Contents/MacOS/`）。

配置文件格式：

```ini
[auth]
api_key="<你的 key>"

[server]
base_url="https://englishaiteacher.traesite.cn"
```

`ai_teacher.cfg` 已加入 `.gitignore`。缺 key 时首页入口照常显示，但 AI 标签页内输入禁用，并展示配置路径与「重新读取配置」按钮；其它玩法不受影响。

自测时可用环境变量 `CHAT_API_URL=http://127.0.0.1:<端口>` 把客户端指向本地 mock 服务（同样不需要改代码）。

### 最小调用示例

```gdscript
func _ask_teacher() -> void:
    var res: Dictionary = await EnglishTeacherClient.ask_async("What's the past tense of go?")
    if res.get("ok", false):
        print(res["text"])   # 已 trim 的回复
    else:
        print(res["error"])  # 可直接展示的中文提示
```

界面也可以不等待，改用信号并按 `job_id` 过滤（AI 标签页就是这种用法）：

```gdscript
var job_id := EnglishTeacherClient.ask("Please check: I go to school yesterday.")
EnglishTeacherClient.reply_ready.connect(func(id, text, meta):
    if id == job_id:
        print(text)
)
```

`status_changed(job_id, text, progress)` 用于显示「老师正在准备中… 49%」等进度；`cancel(job_id)` 可取消未完成请求；`probe_health()` 主动探测服务状态。

## 自动更新架构

```
启动器 Launcher.exe ──GET HTTPS──> version.json（静态站，no-store）
        │                              │
        │ 语义化版本比较                │ version 更高
        ▼                              ▼
  current.json（本地状态）        下载 game-<version>.pck 到 <安装目录>/.update/
        │                              │ SHA-256 + 大小校验
        ▼                              ▼
  game.exe（自动加载同目录 game.pck）  packs/<version>.pck + 原子更新 current.json
```

- 主工程版本号：project.godot 的 `application/config/version`（当前 `1.0.1`）。
- 启动器是独立工程（`launcher/`），只依赖 Godot 4.7.x + GDScript，不引用主工程资源，可单独导出一个启动器 exe（默认模板下约 109 MB，见“已知限制”）。
- 安装目录布局（Windows，以启动器所在目录为根）：

  ```
  Launcher.exe          启动器
  game.exe              游戏本体（「可更新版」预设导出）
  game.pck              内置资源包（首个版本，同时作为回滚底线）
  current.json          本地当前版本状态（启动器维护）
  current.json.bak      上一份状态（原子写入的备份）
  packs/1.1.0.pck       下载并校验通过的历史版本包
  .update/              下载临时目录（*.pck.part）
  ```

- 存档不受影响：游戏存档在 `user://best_score.cfg`、`user://study_progress.cfg`，与 pck 版本无关，换包不会清档。

### macOS 包（自动更新版）

- 导出预设：主工程 `macOS (Updatable)`（`binary_format/architecture="universal"`、`binary_format/embed_pck=false`，输出 `build/macos/game.app`）；
  启动器 `macOS`（输出 `build/macos/Launcher.app`）。
- universal / arm64 导出要求启用 `rendering/textures/vram_compression/import_etc2_astc=true`（已在 `project.godot` 打开），
  否则会报「禁用 ETC2 ASTC 纹理格式时无法为 universal 和 arm64 进行导出」；开启后需重新 `--import` 生成纹理变体。
- 安装目录布局（macOS，以 `.app` 所在目录为根）：

  ```
  Launcher.app          启动器（自身资源内嵌在 Contents/Resources/*.pck）
  game.app              游戏本体（可执行文件在 Contents/MacOS/，不含 pck）
  game.pck              游戏资源包（与 .app 分离，可单独替换）
  current.json          本地当前版本状态
  packs/<version>.pck   下载并校验通过的历史版本包
  .update/              下载临时目录
  ```

- macOS 下 Godot 把 pck 放在 `Contents/Resources/<项目名>.pck`（即使 `embed_pck=false` 也不追加到二进制），
  因此导出后需把该文件移动到安装目录根并命名为 `game.pck`；启动器通过 `updater/game_bundle`（默认 `game.app`）
  定位 `Contents/MacOS/` 下的可执行文件并直接启动（资源包由游戏自动从 app 包内加载）。
- 未做签名与公证，首次打开需右键「打开」或在系统设置里放行；分发前需 Apple Developer ID + notarytool。

### 已部署的站点（官网 + 更新清单，双模式）

- 官网：https://yingyupaoku.traesite.cn/ —— `site/index.html`（游戏介绍、特色、实机截图、版本信息、Windows/macOS 下载、安装说明、已知限制）
- 更新说明：https://yingyupaoku.traesite.cn/update/ —— `site/update/index.html`（更新机制、清单字段、下载地址、回滚）
- 版本清单：https://yingyupaoku.traesite.cn/version.json —— `site/version.json`，启动器读取的就是它
- Windows 整包：https://yingyupaoku.traesite.cn/download/english-parkour-game-windows-auto-update.zip（192.5 MB，`201,842,825` 字节，支持 Range 断点续传）
- macOS 整包：https://yingyupaoku.traesite.cn/download/english-parkour-game-macos-auto-update.zip
  （233.8 MB，`245,179,326` 字节，universal arm64 + x86_64；解压后右键打开 `Launcher.app`，未签名未公证，
  `game.pck` 在 `game.app` 之外，必须从 `Launcher.app` 启动）
- 启动器默认 `feed_url` 已指向该清单；换托管地址时改 `launcher/project.godot` 的 `updater/feed_url` 后重新导出启动器。
- 部署方式：站内发布超过静态页阈值（>50 MiB），站点以 Node.js 静态适配层发布，`/assets/`、`/download/`、`/screenshots/`
  作为静态目录由网关直出，`/`、`/update/`、`/version.json` 由运行时返回（HTML 与清单均为 `no-store` / `no-cache`）。
  `download/` 与 `screenshots/` 不在仓库里，发布时把 `english-parkour-game-windows-auto-update.zip`、
  `english-parkour-game-macos-auto-update.zip` 与仓库 `screenshots/` 复制进部署目录。
- 启动器仍会在清单 URL 后追加 `?t=<unix 时间戳>` 强制回源；生产环境仍建议在 CDN / 对象存储上显式配置 `Cache-Control: no-store`。
- 资源包已随站点托管，清单值均为真实构建：
  - Windows：`game-1.0.1.pck`（126,725,908 字节，`b3a3c426…629d80d0`）
  - macOS：`game-1.0.1-macos.pck`（126,793,468 字节，`b8ea3636…79e9f01922`）
  - 清单用 `pck_url_macos` / `pck_sha256_macos` / `pck_size_macos` 做平台区分，顶层字段为 Windows 取值。
- 启动器检查更新有 5 秒硬超时、下载 10 秒无进度中断，失败提示「重试 / 使用当前版本」并自动回退；
  清单与下载请求均为非线程模式，避免线程模式下 `cancel_request()` 卡住主线程（旧包卡在 0% 的原因）。

### 启动器行为

| 场景 | 行为 |
|-|-|
| 版本清单更高 | 下载 pck（显示进度），校验 SHA-256 与字节数，写 `packs/<version>.pck`，原子更新 `current.json`，再启动 |
| 版本相同 / 本地更新 | 直接启动，不下载 |
| 断网、超时（2.5 秒）、HTTP 非 200、清单格式错误 | 直接用当前版本启动，不阻塞 |
| 下载失败 / 大小不符 / SHA-256 不符 | 删除临时文件，保留旧版本；显示「重试 / 使用当前版本」，5 秒后自动用当前版本启动 |
| `mandatory=true` 且本地版本 < `min_supported` | 阻止进入游戏，必须更新完成；失败时只提供重试与手动下载 |
| 下载长时间无进度（10 秒） | 中断下载并按失败处理 |

启动器会忽略 `version.json` 中的未知字段；任何必需字段（`version`、`pck_url`、`pck_sha256`）缺失或非法，都按“无更新信息”处理并正常启动游戏。
`mandatory=true` 但 `min_supported` 缺失/非法时，按“必须更新”处理（保守策略）。

### version.json 字段

| 字段 | 必填 | 说明 |
|-|-|-|
| `version` | 是 | 语义化版本号；启动器按 major/minor/patch 数值比较，支持 `-beta.1` 预发布排序，**不做字符串比较** |
| `pck_url` | 是 | 资源包 HTTPS 地址 |
| `pck_sha256` | 是 | 64 位小写十六进制 SHA-256 |
| `pck_size` | 否 | 字节数；`>0` 时同时校验大小，`0` 或缺失则只校验 SHA-256 |
| `mandatory` | 否 | 是否强制更新，默认 `false` |
| `min_supported` | 否 | 仍受支持的最低版本 |
| `notes` | 否 | 更新说明 |
| `published_at` | 否 | 发布时间（ISO 8601） |
| `exe_url` / `exe_sha256` | 否 | 预留：启动器本体更新，见下文 |

示例见 [site/version.json](site/version.json)。

### 安全基线

- 清单与资源包只允许 HTTPS（`https://`）；仅为本地联调放行 `http://127.0.0.1`、`http://localhost`。
- 资源包必须通过 SHA-256 与可选字节数校验，失败即丢弃，不会启用半成品。
- `version.json` 需以 `Cache-Control: no-store` 返回，避免 CDN 缓存旧版本号。
- 后续增强（当前未实现）：在清单中增加 `signature` 字段，用 Ed25519/RSA 对 `version + pck_sha256 + pck_size` 签名，启动器内置公钥验签，防止静态站被篡改后下发恶意 pck。密钥只放在发布侧，公钥随启动器编译。

## 构建与导出

前置：Godot 4.7.2 stable + 对应版本的导出模板（Editor → Manage Export Templates 安装），Windows 目标平台。

1. **游戏本体（可更新版）**
   - 导出预设选 `Windows Desktop (Updatable)`（`export_presets.cfg` 中的 preset.2）。
   - `embed_pck=false`，输出到工程内 `build/windows/game.exe` + `build/windows/game.pck`。
   - 导出前先创建目录（Godot 不会自动建导出目录）：`mkdir -p build/windows`。
   - 命令行为例：

     ```
     godot --headless --path . --export-release "Windows Desktop (Updatable)" build/windows/game.exe
     ```

   - 原有的 `Windows Desktop`（preset.0，`embed_pck=true`、导出到工程外）保持不动，仍用于单文件绿色版。

2. **启动器**

   ```
   godot --headless --path launcher --export-release "Windows Desktop" ../build/windows/Launcher.exe
   ```

   - 启动器自带 Windows 导出预设（`launcher/export_presets.cfg`，`embed_pck=true`），输出到仓库 `build/windows/Launcher.exe`。
   - `launcher/project.godot` 的 `[updater]` 段：
     - `feed_url`：清单地址，发布前改成自己的静态站地址；
     - `manifest_timeout_sec`：拉清单超时（默认 2.5 秒）；
     - `game_exe` / `default_pack`：游戏本体与内置包文件名。
   - 调试参数（可选，均可用在 exe 上）：
     `--feed=<url>` 覆盖清单地址、`--dir=<path>` 覆盖安装目录、`--check-only` 只检查不启动、`--skip-update` 跳过检查、`--rollback` 回滚到上一版本。

3. **打包分发**：把 `Launcher.exe`、`game.exe`、`game.pck` 放在同一目录压缩分发；首次运行后会自动生成 `current.json`。

## 发布新版本

1. 改版本号：`project.godot` 的 `application/config/version`，以及 `export_presets.cfg` 中 preset.2 的 `application/file_version` / `application/product_version`（仅影响 Windows 文件属性，建议同步）。
2. 用 `Windows Desktop (Updatable)` 导出，得到新的 `game.pck`（发布更新一般只需这一个文件；`game.exe` 仅在引擎/导出模板变化时才需要重新分发）。
3. 计算校验值（Windows PowerShell）：

   ```powershell
   $f = "build\windows\game.pck"
   (Get-FileHash $f -Algorithm SHA256).Hash.ToLower()
   (Get-Item $f).Length
   ```

   Linux/macOS：`sha256sum build/windows/game.pck && stat -c %s build/windows/game.pck`
4. 把 pck 上传到 GitHub Releases 或对象存储，文件名带版本号（如 `game-1.1.0.pck`）。
5. 更新 `site/version.json`：`version`、`pck_url`、`pck_sha256`、`pck_size`、`mandatory`、`min_supported`、`notes`、`published_at`。
6. 上传静态页与清单（本仓库用部署插件发布 `site/`，`site/index.html` 与 `site/version.json` 必须一起上线）。
7. 自检：启动器首次运行应显示下载进度并更新成功；再次运行应提示“已是最新版本”。

### 回滚

- **玩家侧**：运行 `Launcher.exe --rollback`，启动器把 `current.json` 的 `previous`（上一版本 + 包路径）切为当前，随即启动。旧 pck 一直保留在 `packs/` 下，不会被删除。
- **手工回滚**：把 `current.json` 删除（下次启动回到内置 `game.pck`），或把 `current.json.bak` 改名为 `current.json`。
- **发布侧**：把 `site/version.json` 的 `version` 改回上一个版本号，并指向旧 pck（`pck_sha256` 用旧的），会被本地版本判定为“已最新/本地更新”，从而不再升级。
- 每次更新都会把上一版本记录到 `current.json` 的 `previous` 字段；只保留一份历史，`packs/` 不会被自动清理，按需手工删除。

## exe 自身更新（预留，未自动执行）

清单中的 `exe_url` / `exe_sha256` 目前只被解析和展示，启动器不会自动替换自身。需要更新启动器（引擎升级、更新逻辑变更）时，推荐流程：

1. 发布新 `Launcher.exe`，在 `version.json` 里填 `exe_url` 与 `exe_sha256`（HTTPS + SHA-256 同 pck）。
2. 启动器下载新 exe 到 `.update/Launcher.new.exe`，校验 SHA-256。
3. 启动器退出前写一个一次性替换脚本（`.bat`），或在下次启动时检测 `Launcher.new.exe`：
   - 先把当前 `Launcher.exe` 改名为 `Launcher.exe.bak`；
   - 再把新 exe 改名为 `Launcher.exe`；
   - 重新启动启动器，删除临时文件与 `.bak`。
4. 若替换失败或新 exe 无法启动，用 `Launcher.exe.bak` 覆盖回滚。

在实现之前，请通过重新分发安装包的方式更新启动器，并保持 `game.exe` 与 pck 的兼容。

## 已知限制

- 未安装导出模板时无法在本机完成真实导出；`build/windows/` 下的 exe/pck 均被 .gitignore 忽略，不随仓库提交。
- 默认导出模板下 `Launcher.exe` 约 109 MB（模板自带整个引擎运行时）；如需更小体积，可编译去掉不需要模块的自定义导出模板。
- 更新只替换 pck，不处理引擎版本变化；跨大版本引擎升级必须同时更新 `game.exe`（走上面的 exe 更新流程）。
- 清单没有签名，静态站被篡改时只能依赖 HTTPS；需要更强保证时按“安全基线”一节增加清单签名。
- 清单 URL 会追加 `?t=` 时间戳；如改用签名 URL 或必须固定查询参数的托管，需要同步调整启动器的拼参逻辑。
