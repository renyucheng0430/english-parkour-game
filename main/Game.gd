extends Node3D

## 主场景：组装玩家、跟随相机、跑道生成器与 UI，并驱动游戏循环。
## 所有子系统的构建都在此处用代码完成，避免手写 .tscn 解析风险。
## 主题（天空/光照/雾/跑道配色/速度/密度）来自开局选中的地图。

var _player: Player
var _camera: Camera3D
var _track: TrackGenerator
var _hud: HUD
var _quiz: QuizUI
var _distance_int: int = 0
## 相机注视点（单独平滑，避免跳跃/落地时视角每帧抖动）。
var _look_at: Vector3 = Vector3(0.0, 2.0, 0.0)
## 相机高度基准：以更慢的速率跟随玩家 y，跳跃时只抬升一部分（轻微跟随、不晕）。
var _cam_y: float = 0.0
## 注视点高度基准：比相机基准确认得快一点，保证玩家始终在画面中。
var _look_y: float = 0.0
## 结局剧情是否已弹出（终点只成功结算一次，避免重复叠加遮罩）。
var _ending_spawned: bool = false

func _ready() -> void:
	# 读取开局选中的地图（未选则取第一张默认）
	var map: MapConfig = GameManager.selected_map
	if map == null:
		map = Maps.all()[0]

	# 地图专属 BGM：星际轨道 / 平台跳跃各有专属歌曲，其它地图继续播默认 BGM。
	# 平台跳跃走独立场景 PlatformGame，那里自行调用 set_map_bgm("platform")。
	SoundFX.set_map_bgm(map.id)

	# 环境与光照（天空盒/着色器天穹 + 环境补光 + 雾效增强纵深）
	# 各项数值来自 BackgroundTheme.env()：每张地图的雾浓度、雾对天空的影响、曝光与
	# 环境光冷暖都不同，既保留全景天空盒的云层/星云，也让四张图的氛围区分更明显。
	var env_preset: Dictionary = BackgroundTheme.env(map)
	var env := Environment.new()
	# 优先使用外部全景天空盒；缺失时退化到纯色背景 + 渐变天穹。
	var sky_tex := DecorConfig.get_texture_any("res://assets/images/sky/sky_" + map.id)
	var use_sky_pano: bool = sky_tex != null
	if use_sky_pano:
		var pano_mat := PanoramaSkyMaterial.new()
		pano_mat.panorama = sky_tex
		var sky := Sky.new()
		sky.sky_material = pano_mat
		env.sky = sky
		# 天空绕 Y 轴转到各图最有辨识度的构图（星际的星云带 / 火山的熔岩云 / 雪地的极光）
		env.sky_rotation = Vector3(0.0, float(env_preset["sky_rotation"]), 0.0)
		env.background_mode = Environment.BG_SKY
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = map.fog_color
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = env_preset["ambient_color"]
	env.ambient_light_energy = float(env_preset["ambient_energy"])
	env.fog_enabled = true
	env.fog_light_color = map.fog_color
	# 指数雾：密度一定要小（正常量级 0.001~0.005），否则会把近处整个画面糊成雾色。
	env.fog_density = float(env_preset["fog_density"])
	env.fog_depth_begin = 35.0
	env.fog_depth_end = 200.0
	# 关键：雾对天空的影响权重。旧版默认 1.0，等于把全景天空盒整片刷成雾色，
	# 天空、云层、星云、极光全被洗平；这里按地图给 0~0.32，天空重新可见。
	env.fog_sky_affect = float(env_preset["fog_sky_affect"])
	env.fog_sun_scatter = float(env_preset["fog_sun_scatter"])
	# 色彩风格：轻微加饱和 + 曝光微调，让草地更清透、火山更炽热、星际更通透。
	env.adjustment_enabled = true
	env.adjustment_saturation = float(env_preset["saturation"])
	env.adjustment_contrast = float(env_preset["contrast"])
	env.tonemap_exposure = float(env_preset["tonemap_exposure"])
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 0, 0)
	light.position = Vector3(0.0, 30.0, 10.0)
	light.light_color = map.light_color
	light.light_energy = float(env_preset["light_energy"])
	add_child(light)

	# 玩家（完全手动前进：推摇杆向上 / 按住 W·↑ 才前进，松手即停）
	_player = Player.new()
	_player.speed_mult = map.speed_mult
	# 站立高度 = 地面 0.5 + 胶囊半高 0.7 = 1.2；略微抬高 0.1 让首帧自然落地，不穿地。
	_player.position = Vector3(0.0, 1.3, 0.0)
	add_child(_player)
	GameManager.player = _player

	# 第三人称跟随相机
	_camera = Camera3D.new()
	_camera.position = _player.position + Vector3(0.0, 7.0, 12.0)
	_camera.far = 2000.0
	add_child(_camera)
	_look_at = _player.global_position + Vector3.UP * 1.2
	_cam_y = _player.global_position.y
	_look_y = _player.global_position.y

	# 着色器天穹（渐变天空），作为相机子节点始终跟随，避免依赖缺失的天空资源类。
	# 内侧渲染由着色器 render_mode cull_front 实现（ShaderMaterial 无 cull_mode 属性）。
	# 已使用全景天空盒时不再叠加渐变天穹，否则会遮挡天空盒。
	if not use_sky_pano:
		var sky_mat := ShaderMaterial.new()
		sky_mat.shader = _make_sky_shader()
		sky_mat.set_shader_parameter("top_color", map.sky_top)
		sky_mat.set_shader_parameter("bottom_color", map.sky_bottom)
		var sky_mesh := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 500.0
		sphere.height = 1000.0
		sky_mesh.mesh = sphere
		sky_mesh.material_override = sky_mat
		_camera.add_child(sky_mesh)

	# 跑道与障碍/宝箱程序化生成（按地图主题与难度配置）
	_track = TrackGenerator.new()
	_track.player = _player
	_track.track_color = map.track_color
	_track.accent = map.accent
	_track.density_mult = map.density_mult
	_track.moving_density = map.density_mult
	_track.gate_interval = map.gate_interval
	_track.gap_mult = map.gap_mult
	# 环境装饰所需的地图数据（纯视觉，不影响玩法）
	_track.map_id = map.id
	_track.fog_color = map.fog_color
	_track.light_color = map.light_color
	_track.sky_bottom = map.sky_bottom
	_track.decor_density = map.decor_density
	# 地形多变参数：弯道强度与垂直分层强度（每张地图不同，集中在 MapConfig）。
	_track.curve_intensity = map.curve_intensity
	_track.height_intensity = map.height_intensity
	# 终点距离（米，0 = 无尽）：> 0 时跑道不再无限延伸，而是在该处收口并生成终点门。
	_track.finish_distance = map.finish_distance
	add_child(_track)
	# 把跑道根节点交给 GameManager，供爆裂符查找并炸毁前方障碍。
	GameManager.track = _track
	# 玩家需要查询跑道局部坐标系（切线/法线）以实现弯道下的前进与换道。
	_player.track = _track

	# 闸门开启后释放对玩家的阻挡
	EventBus.gate_cleared.connect(_on_gate_cleared)

	# UI 层
	_hud = HUD.new()
	add_child(_hud)
	_quiz = QuizUI.new()
	add_child(_quiz)
	# 触屏控制（左下虚拟摇杆 + 右下跳跃按钮）
	var touch := TouchUI.new()
	add_child(touch)

	# 背包与商城 UI（覆盖在 HUD/答题界面之上）
	var inv := InventoryUI.new()
	add_child(inv)

	GameManager.reset()

	# 剧情系统：途中字幕 → 剧情导演 → 开场剧情（顺序保证信号连接先于开场触发）。
	var subtitle := StorySubtitle.new()
	add_child(subtitle)
	var beat_card := StoryBeatCard.new()
	add_child(beat_card)
	var director := StoryDirector.new()
	add_child(director)
	# 开场剧情内部 _ready 即冻结输入并开始播放，播完/跳过后自动解冻。
	var intro := StoryIntro.new()
	add_child(intro)

## 离开地图场景（返回菜单 / 切图 / 退出）时撤销专属 BGM，恢复默认 BGM。
func _exit_tree() -> void:
	SoundFX.set_map_bgm("")

## 标签切走：本局逻辑由壳层统一冻结/隐藏，这里只让地图专属 BGM 让位给默认 BGM。
func on_page_deactivate() -> void:
	SoundFX.suspend_map_bgm()

## 标签切回：恢复本图专属 BGM（默认 BGM 继续挂起，不会双播）。
func on_page_activate() -> void:
	SoundFX.resume_map_bgm()

func _physics_process(delta: float) -> void:
	# 游戏结束（含坠落身亡）后直接返回：相机彻底冻结在最后一帧的位置，
	# 不会跟着坠落的玩家一起沉到地下造成穿帮。
	# 抵达终点后同理：画面定格在终点门那一刻，由 StoryEnding 接管。
	if GameManager.game_over or GameManager.run_finished:
		return

	# 相机随速度后拉，保持合适的跟随距离
	var sp := _player.get_speed()
	var back := 10.0 + sp * 0.28
	# 弯道适配：相机位于玩家「身后」沿跑道切线反向，朝向沿切线向前，
	# 用切线水平分量保证相机不随斜坡俯仰（避免眩晕）。
	var tangent_h: Vector3 = Vector3(0.0, 0.0, -1.0)
	if _track != null:
		var frame: Dictionary = _track.get_track_frame(_player.global_position)
		tangent_h = frame.get("tangent_h", tangent_h)
	# 玩家掉到跑道面以下（断桥坠落）时，相机不再继续下沉，只跟水平位置 —— 营造「掉进深渊」的观感。
	# 注意：global_position 已包含 y，不能再叠加一次 follow_y，否则相机在跳跃/抬升段会以 2 倍幅度升降。
	var follow_y: float = maxf(_player.global_position.y, 0.0)
	# 高度只做「轻微跟随」：相机基准以 4.5 的速率慢慢贴近玩家 y，跳跃时相机只抬升一部分，
	# 落地后自然回落，不会拉着整个世界上下弹（防晕）；地形抬升/落层仍能被跟上。
	_cam_y = lerpf(_cam_y, follow_y, 1.0 - exp(-4.5 * delta))
	_look_y = lerpf(_look_y, follow_y, 1.0 - exp(-7.0 * delta))
	var target := _player.global_position - tangent_h * back
	target.y = _cam_y + 6.0
	_camera.global_position = _camera.global_position.lerp(target, 1.0 - exp(-8.0 * delta))
	# 注视点单独做低速平滑：跳跃时视角轻微跟随，但不跟着每帧上下抖动（防晕）。
	var look_target := _player.global_position + tangent_h * (back * 0.5)
	look_target.y = _look_y + 1.2
	_look_at = _look_at.lerp(look_target, 1.0 - exp(-10.0 * delta))
	_camera.look_at(_look_at, Vector3.UP)

	# 距离计分：每前进 1 米 +1；必须同时满足「存活 + 未坠落 + 非异常瞬移」。
	# 用跑道累计前向距离而不是世界 -z：弯道（朝向超过 90°）下世界 z 会停滞甚至倒退，旧写法会让分数完全不涨。
	if not GameManager.game_over and not GameManager.frozen and _player.global_position.y > TrackConfig.FALL_DEATH_Y + 3.0 and _track != null:
		var d := int(_track.forward_distance(_player.global_position))
		var gained := d - _distance_int
		# 单帧超过 40 米视为坠落/回推/瞬移造成的异常，不计分也不推进纪录
		if gained > 0 and gained <= 40:
			_distance_int = d
			GameManager.add_score(gained)
		# 倒退（gained < 0）时不回退 _distance_int 也不加分，避免来回走重复刷分

	# 冲过终点线：本局成功结束。放在计分之后，保证终点那一米也算进得分。
	if _track != null and _player != null and _track.finish_distance > 0.0 \
			and _track.forward_distance(_player.global_position) >= _track.finish_distance - 0.4:
		GameManager.trigger_finish()
		_spawn_ending()
		return

	# 跑道延伸与回收（有终点时只生成到终点为止）
	_track.update()

## 弹出结局剧情遮罩（只弹一次）。
## 用 load() 取脚本而不是全局类名：新增脚本在未经过编辑器扫描的机器上
## 可能还没进 global_script_class_cache，直接写类名会解析失败。
func _spawn_ending() -> void:
	if _ending_spawned:
		return
	_ending_spawned = true
	var script: Script = load("res://ui/StoryEnding.gd")
	if script == null:
		push_error("Game：结局剧情脚本缺失 res://ui/StoryEnding.gd")
		return
	var node: Node = script.new()
	add_child(node)

## 闸门已开启：释放对玩家的切线方向阻挡，使其能继续前进。
func _on_gate_cleared(_gate: QuizGate) -> void:
	if _player != null:
		_player.clear_block()

## 生成渐变天空着色器（上/下两色由地图提供），作为天穹使用，无需任何贴图资源。
func _make_sky_shader() -> Shader:
	var s := Shader.new()
	s.code = "shader_type spatial;\n" \
		+ "render_mode unshaded, cull_front;\n" \
		+ "uniform vec3 top_color;\n" \
		+ "uniform vec3 bottom_color;\n" \
		+ "void fragment() {\n" \
		+ "\tvec3 dir = normalize(VERTEX);\n" \
		+ "\tfloat h = clamp(dir.y * 0.5 + 0.5, 0.0, 1.0);\n" \
		+ "\tALBEDO = mix(bottom_color, top_color, pow(h, 0.8));\n" \
		+ "}\n"
	return s
