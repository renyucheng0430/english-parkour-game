# 更新日志

## 未发布（feat/chrome-tabs）

### 变更

- **AI 英语老师改为云端 HTTP 服务**：移除首页底部基于本机 Ollama（127.0.0.1:11434 / phi4-mini）
  的对话栏，改为接入自建服务 `https://englishaiteacher.traesite.cn`（OpenAI chat.completion 兼容）。
  新增 autoload `EnglishTeacherClient`（鉴权 / 40s 超时 / 503 模型预热轮询 / 串行队列 /
  504 降 max_tokens 重试 / 空内容重试 / 可选代理），API Key 走环境变量或 `ai_teacher.cfg`，不入库。
- **AI 老师改成独立标签页**：首页右上角新增胶囊入口，点击在标签容器内新开「AI 老师」标签页
  （Ctrl+4），不再占用首页底部空间；`Menu.gd` 的 `AI_TEACHER_ENABLED` 重新打开（仅控制入口按钮）。
- 学习报告页新增「让老师点评」，把累计学习数据交给 AI 老师做短点评。
- 版本号未变更，未导出安装包、未更新站点 version.json。

## v1.0.1（2026-12-20）

### 修复

- **启动器检查完版本号后不启动游戏**。根因：官方导出模板在编译时关闭了命令行路径覆盖，
  启动器传出的 `--main-pack <pck>` 会让游戏进程立刻 abort
  （`--main-pack was specified on the command line, but this Godot binary was compiled
  without support for path overrides`），而启动器此时已经退出，玩家看到的就是「检查完版本、
  什么都没发生」。
  修复：不再传 `--main-pack`，改为把选中版本的资源包同步到游戏会自动加载的位置——Windows
  为安装目录下的 `game.pck`（与 `game.exe` 同级），macOS 为 `game.app/Contents/Resources/*.pck`
  ——然后直接启动游戏本体；启动后 2 秒用 `OS.is_process_running()` 确认子进程存活，失败时
  保留启动器窗口并提示查看日志。
- 更新后先把上一版本的生效包归档到 `packs/<version>.pck`，再覆盖生效位置，回滚不会指向被
  覆盖掉的文件。

### 新增

- 启动器诊断日志 `launcher.log`（安装目录内，每次启动重写，上限 64 KB），记录安装目录、
  本地/远程版本、资源包切换、进程 pid 与失败原因。

### 移除

- **AI 英语老师面板**：`ui/Menu.gd` 的 `AI_TEACHER_ENABLED` 置为 `false`，首页不再显示入口，
  启动不再请求本地 Ollama（`127.0.0.1:11434`），未安装 Ollama 也没有任何提示。其余玩法、
  地图、背单词模式完全一致。

### 变更

- 版本号 1.0.1（`project.godot`、启动器工程、导出预设的文件/产品版本、`current.json`、
  `site/version.json`）。
- 资源包改为 `game-1.0.1.pck`（Windows）与 `game-1.0.1-macos.pck`（macOS）。两个平台导出的
  pck 纹理压缩不同（Windows 走 S3TC/BPTC，macOS 走 ETC2/ASTC），更新清单
  `version.json` 用 `pck_url_macos` / `pck_sha256_macos` / `pck_size_macos` 分平台下发，
  顶层 `pck_url` / `pck_sha256` / `pck_size` 仍为 Windows 取值，旧版启动器可继续工作。

## v1.0.0（2026-12-19）

- 自动更新：独立启动器、`current.json` 版本状态、`packs/` 多版本与回滚、Windows 可更新
  预设（`game.exe` 与 `game.pck` 分离）。
- 玩法补丁：背单词模式直连地图与四类单词题（拼写严格判错）、答题闸门间隔 140/120/100/80 米、
  每 4 段一个宝箱、绿色加号回血道具。
- 地图背景重做：圆柱环带背景 360° 无缝，四张地图独立远景与环境参数。
- 启动器健壮性：清单请求与下载均改为非线程模式，修复服务端只建连不响应时 5 秒硬超时失效、
  主线程被卡住的问题；下载保留 10 秒无进度中断与失败回退。
