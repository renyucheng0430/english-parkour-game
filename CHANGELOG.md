# 更新日志

## v1.1.0-beta.2（2027-01-02）测试版 Beta

### 新增

- **Chrome 式标签页**：主场景改为常驻标签容器（`ui/TabHost.tscn`）＋顶部标签栏，首页 / 单词包 /
  学习报告 / AI 老师 / 游戏都在标签内打开，可中键或热区关闭、拖动排序、溢出总览，
  快捷键 Ctrl+1…4 切页、Ctrl+W 关页；旧的全部 `change_scene_to_file` / `reload_current_scene` 调用
  改由 `TabService` 路由。局中关闭标签或退出程序先弹「放弃本局？」确认。
- **AI 英语老师（自建服务）**：移除首页底部基于本机 Ollama（127.0.0.1:11434 / phi4-mini）的对话栏，
  改为接入自建服务 `https://englishaiteacher.traesite.cn`（OpenAI chat.completion 兼容）。
  新增 autoload `EnglishTeacherClient`（鉴权 / 40s 超时 / 503 模型预热轮询 / 串行队列 /
  504 降 max_tokens 重试 / 空内容重试 / 可选代理）；AI 老师改为独立标签页（Ctrl+4），入口在首页右上角，
  `AI_TEACHER_ENABLED` 保持开启；学习报告页新增「让老师点评」。
  API Key 走环境变量 `CHAT_API_KEY` 或 `ai_teacher.cfg`（安装目录优先，兼容 `[auth] api_key=…`
  段落写法与扁平 `api_key=…` 两行写法），配置文件不入库、日志不打印 key。
- **平台跳跃地图音乐化**：新增 `world/MusicScore.gd`（BGM 实测 200.45s / 172.3 BPM / 144 小节 /
  18 个 8 小节乐段）与 `world/PlatformMusicDirector.gd`（乐句拱门、段落光柱、节拍光环、浮空音符），
  48 座平台与 8/16/24/32/40 号闸门对齐乐章；平台换成 6 种造型与随乐段疏密变化的顶面纹样，
  碰撞、计分、坠落复活逻辑不变；`SoundFX.map_bgm_position()` 提供节拍对齐用的播放位置。

### 变更

- **界面统一为 AI 未来感「神经玻璃」视觉语言**：新增 `ui/UiStyle.gd` 设计令牌与按钮/输入框变体工厂、
  `ui/UiParts.gd` 页头与状态胶囊、`ui/GradientFlow.gd` 低成本流光条；标签栏改玻璃底＋顶部发丝线＋
  底边流光，首页 / 单词包 / 学习报告 / AI 老师 / 弹窗 / Toast 统一玻璃与语义色；
  宽屏内容列封顶 1176px 居中。首页右下角新增版本水印 `v1.1.0-beta.2 · 测试版 Beta`。
- 版本号 1.1.0-beta.2（`project.godot`、启动器工程、导出预设的文件/产品版本 1.1.0.0 与
  macOS short_version/version 1.1.0）；Windows 可更新预设 `embed_pck=false`（`game.exe` + `game.pck`）。
- 测试版安装包内附 `ai_teacher.cfg`（放在启动器 / 安装目录，与客户端读取逻辑一致）。

### 修复（两处 P2）

- **对比度与内容列宽度（审查 P2）**：次要/禁用文字提亮、玻璃按钮空闲描边加粗、页头文字加淡投影；
  首页 AI 入口副标 11px→12px；内容列宽度按视口计算并随窗口重算，1280 下不再零余量、窄窗口不横向裁切；
  学习报告数值列加宽、知识点名省略号截断、0% 进度条轨道提亮；Toast 按长度限宽换行；清理无引用常量。
- **关闭确认期间的游戏页状态（审查 P2）**：确认框显示期间冻结当前活动游戏页（保留画面），取消时还原；
  局中再次开局先走「放弃本局？」确认，并快照/回滚本局的地图、词包、抽题来源等全局配置，
  不再串改原局进度。

### 已知限制

- 1440p 及以上窗口下，页面内容区不随标签栏高度缩放（内容列仍按宽度封顶居中，垂直留白偏大）。
- 平台跳跃地图随乐段加密了网格与装饰物件，集显（核显）机器在 1080p 高画质档可能出现帧率下降。
- macOS 安装包未签名、未公证，首次打开需在「系统设置 → 隐私与安全性」里手动允许。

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
