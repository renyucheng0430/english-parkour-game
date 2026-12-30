# 更新日志

## 未发布（Unreleased，基于 1.0.1）

### 新增

- **画质档位（低 / 中 / 高）**：新增自动加载 `Quality`（`autoloads/Quality.gd`），档位持久化到
  `user://settings.cfg`，菜单右上角一键切换（默认「高」，与改动前一致）。档位只影响装饰密度、
  远景层数、粒子数量与障碍扫掠条数，**不改任何玩法数值**；换算集中在
  `world/DecorConfig.gd` 的按档位访问器（`density()` / `bg_quality()` / `particle_count()` /
  `bg_radial_segments()` 等），`TrackDecorator`、`BackgroundBuilder`、`Player` 改为按档位读取。
- **题库校验工具** `tools/validate_questions.py`：校验选择题答案是否在选项内、题干+答案稳定键
  是否重复、`alt_answers` / `rarity` / `type` / `level` 是否合法；`--strict` 追加 topic、解析与
  题干长度检查。当前 252 题全部通过。

### 修复

- **蛋形角色受击闪红串色**：`PartyTheme.candy()` / `PartyTheme.glossy()` 返回的是全局静态缓存
  的共享材质，`Player._mat_egg()` 与蛋身直接登记共享材质后，受击时改写 `albedo_color` 会把
  同色装饰（闸门立柱、宝箱、还原点）一起染红，且闪红补间未跑完切场景时红色会残留在缓存里。
  修复：改为 `duplicate()`，与 `QuizGate` 已有的同处理保持一致。
- **高速撞障碍偶尔不掉血**：障碍扫掠射线 `intersect_ray()` 只返回最近碰撞体，先命中回血道具 /
  宝箱等非障碍 Area3D 时就会漏判身后的 Hazard。新增 `_swept_hazard()`：命中非障碍即为射线起点
  推进后续扫（最多 4 跳）。

### 性能 / 精简（不改变玩法与画面）

- `TrackGenerator`：护栏、廊柱与顶灯、断桥警示、终点门格纹、台阶/平台/高栏/低栏/旋转臂/安全区
  踏板的网格与材质改为共享缓存（新增 `_get_box()` / `_get_struct_mat()` / `_get_orb_mesh()` /
  `_get_hurdle_post_mesh()`）。单段新建资源对象约 30 → 8，终点门 72 → 2。
- `TrackDecorator`：沿路旗帜的旗杆 / 旗面材质改为全局共享（原先每面旗 new 两份）。

### 美术 / 建模

- 四张跑酷图的**赛道本体**新增专属细节（`TrackGenerator._add_map_detail()`，MultiMesh 合批、
  无碰撞体、材质共享）：草原木板拼缝 + 草簇 + 野花、冰雪雪堤 + 冰晶 + 薄雪带、
  熔岩发光裂缝 + 黑曜石碎块、星际能量格 + 悬浮晶片。
- 路边模型增强：草原树（双层树冠 + 树根裙摆）与灌木（双球）、冰雪松树（三层锥 + 雪顶）与
  冰晶簇、熔岩岩块（发光裂纹）与黑曜石（锥形尖顶）、星际晶簇（主晶 + 副晶）。
- 每条地图新增 1 个体量大的中景地标：草原**大橡树**、冰雪**冰拱门**、熔岩**熔岩瀑布**、
  星际**星门**。

### 文档

- 新增 `docs/OPTIMIZATION-AND-FEATURE-PLAN.md`：本次审查结论、已修问题根因、
  后续优化方向（低端设备专项 / 结构调整 / 体验细节）与功能建议清单。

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
