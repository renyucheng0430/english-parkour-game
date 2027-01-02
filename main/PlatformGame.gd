extends Node3D

## 平台跳跃主场景：完全独立于跑酷 Game.gd 的组装逻辑。
## 组装自由 3D 平台关卡（PlatformLevel）、平台玩家（PlatformPlayer）、跟随相机（PlatformCamera）
## 与复用 UI（HUD / QuizUI / TouchUI / InventoryUI），并挂上天穹 / 云朵 / 远景彩虹。
## 掉下平台由还原点复活、不结束游戏；不引用/加载任何贴图资源。

var _player: PlatformPlayer
var _camera: PlatformCamera
var _level: PlatformLevel
var _hud: HUD
var _quiz: QuizUI
## 进入平台时展示的顶部广告横幅（右上角叉可关闭）。
var _ad: AdBanner
## 天穹着色器材质：随玩家 -z 进度把晴朗蓝天渐变为明亮星河夜空。
var _sky_mat: ShaderMaterial = null
var _elapsed: float = 0.0

## 集中承载三段叙事装饰的纯视觉节点。
var _story_decor: ParkStoryDecor = null
## 音乐导演：把 BGM 的节拍 / 乐段翻译成赛道氛围（纯视觉，无碰撞）。
var _music: PlatformMusicDirector = null

# ---- 终点线 + 传送门（扩建在最后一座平台之后） ----
## 终点甲板：无缝接在最后一座平台远边，沿 -z 再延伸的长度 / 宽度。
const FINISH_DECK_LENGTH: float = 18.2
const FINISH_DECK_WIDTH: float = 11.0
## 终点线 / 传送门相对甲板近边的纵深位置。
const FINISH_LINE_OFFSET: float = 7.0
const PORTAL_OFFSET: float = 13.0
## 传送门进入判定的水平半径（米）。
const PORTAL_TRIGGER_RADIUS: float = 1.6

var _portal_root: Node3D = null
var _portal_ring: MeshInstance3D = null
var _portal_disc: MeshInstance3D = null
var _portal_beam: MeshInstance3D = null
var _portal_light: OmniLight3D = null
var _portal_label: Label3D = null
var _portal_ring_mat: StandardMaterial3D = null
var _portal_disc_mat: StandardMaterial3D = null
var _portal_beam_mat: StandardMaterial3D = null
## 传送门中心（世界坐标，进入判定的球心）。
var _portal_center: Vector3 = Vector3.ZERO
## 终点线世界坐标（玩家越过它即视为完成该局，传送门才开启）。
var _finish_line_pos: Vector3 = Vector3.ZERO
## 终点甲板顶面高度，用于过滤「从平台下方坠落时误触发终点」。
var _finish_top_y: float = 0.0
var _finished: bool = false
var _returning_to_menu: bool = false

func _ready() -> void:
	# 读取开局选中的地图；非平台图（含 null）时回退到平台跳跃地图。
	var map: MapConfig = GameManager.selected_map
	if map == null or not map.is_platform():
		map = Maps.platform()

	# 进入平台跳跃：切专属 BGM；离开场景（_exit_tree）时恢复默认 BGM。
	SoundFX.set_map_bgm("platform")

	# 平台图使用专属「云海乐园 → 星河未来」糖果叙事配色，与前四张跑酷图调色板互不干扰。
	var pal: Dictionary = PartyTheme.palette("platform")

	# ---- 环境与光照（复制 Game.gd 并降亮：环境光 0.48 / 主光 0.9 带阴影 / 补光 0.10）----
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = pal["fog"]
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = PartyTheme.CREAM
	env.ambient_light_energy = 0.48
	env.fog_enabled = true
	env.fog_light_color = pal["fog"]
	# 指数雾：密度一定要小（正常量级 0.001~0.005），否则会把近处整个画面糊成雾色。
	env.fog_density = 0.0014
	env.fog_depth_begin = 45.0
	env.fog_depth_end = 320.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 0, 0)
	light.position = Vector3(0.0, 30.0, 10.0)
	light.light_color = pal["light"]
	# 主光略降 + 开阴影：在平台侧面/底面产生真实暗部，增强积木立体感。
	light.light_energy = 0.9
	light.shadow_enabled = true
	# 限制阴影相机范围，避免远景性能问题。
	light.directional_shadow_max_distance = 120.0
	add_child(light)

	# 反向低强度补光：让阴影不黑，保持柔和环境光（严禁过曝）。
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-55, 180, 0)
	fill.position = Vector3(0.0, 30.0, -10.0)
	fill.light_color = PartyTheme.CREAM
	fill.light_energy = 0.10
	fill.shadow_enabled = false
	add_child(fill)

	# ---- 关卡 ----
	_level = PlatformLevel.new()
	add_child(_level)
	_level.setup(pal, 20261114)

	# ---- 玩家 ----
	_player = PlatformPlayer.new()
	_player.position = _level.spawn_point
	add_child(_player)
	GameManager.player = _player

	# ---- 第三人称跟随相机 ----
	_camera = PlatformCamera.new()
	_camera.target = _player
	_camera.far = 2000.0
	add_child(_camera)
	_player.camera = _camera

	# ---- 天穹 / 云朵 / 彩虹：挂到相机下随镜头跟随 ----
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = _make_sky_shader()
	_sky_mat.set_shader_parameter("top_color", pal["sky_top"])
	_sky_mat.set_shader_parameter("bottom_color", pal["sky_bottom"])
	_sky_mat.set_shader_parameter("night_top_color", pal.get("sky_night_top", pal["sky_top"]))
	_sky_mat.set_shader_parameter("night_bottom_color", pal.get("sky_night_bottom", pal["sky_bottom"]))
	_sky_mat.set_shader_parameter("night_mix", 0.0)
	_sky_mat.set_shader_parameter("time", 0.0)
	_sky_mat.set_shader_parameter("music_energy", 0.0)
	_sky_mat.set_shader_parameter("beat_pulse", 0.0)
	_sky_mat.set_shader_parameter("section_tint", pal.get("accent", PartyTheme.STARLIGHT))
	var sky_mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 500.0
	sphere.height = 1000.0
	sky_mesh.mesh = sphere
	sky_mesh.material_override = _sky_mat
	_camera.add_child(sky_mesh)

	# 高空保留少量糖果云朵与彩虹（挂相机下随镜头跟随），构成第 1 段「云海乐园」远景。
	_add_candy_clouds(_camera, pal)
	_add_rainbow(_camera)

	# 关卡需要查询玩家位置以驱动闸门/还原点。
	_level.player = _player

	# 取平台中心（音乐导演与叙事装饰共用）。
	var centers: Array[Vector3] = _level.debug_platform_positions()

	# 三段叙事装饰（云海 / 过山车 / 摩天轮 / 霓虹心跳 / 烟花 / 孤单星球星河 / 未来新页）。
	# 全部纯视觉、无碰撞，不改变平台中心 / 尺寸 / 计分 / 坠落复活逻辑。
	_story_decor = ParkStoryDecor.new()
	add_child(_story_decor)
	_story_decor.setup(centers, _player)

	# 音乐导演：把 BGM《bgm_platform_park》的乐段（18×8 小节）与鼓点（172.3 BPM）
	# 翻译成乐句拱门、段落光柱、节拍光环、浮空音符与天色/雾/光照的呼吸。
	# 纯视觉：不加碰撞、不改平台中心与计分；节拍时间取真实音频播放位置，取不到时本地时钟兜底。
	_music = PlatformMusicDirector.new()
	add_child(_music)
	_music.setup(pal, _level, _player, _sky_mat, env, light, fill)

	# 终点线 + 传送门：沿 -z 扩建在最后一座平台之后（不改变 48 座平台与计分）。
	var last_index: int = centers.size() - 1
	_build_finish_area(centers[last_index], _level.platform_size(last_index))

	# 平台模式没有跑酷跑道：清空 track，避免爆裂符误用旧跑道引用。
	GameManager.track = null

	# 重置本局状态，再把生命上限调宽（仅平台模式，不影响跑酷）。
	GameManager.reset()
	GameManager.max_health = 5
	GameManager.health = 5
	EventBus.health_max_changed.emit(5)
	EventBus.health_changed.emit(5)

	# ---- UI 层 ----
	_hud = HUD.new()
	add_child(_hud)
	# 平台专用文字主题：深色字 + 白色细描边，在浅蓝天空/奶白云上也清晰。
	_hud.apply_platform_theme()
	_hud.set_hint_text("云海乐园 → 星光烟花 → 星河未来：沿 -z 一路向前，天色会随旅程改变\n"
		+ "WASD / 方向键 全向移动 · 空格跳跃 · 鼠标右键拖动或 Q/E 转视角 · 滚轮缩放\n"
		+ "掉下平台会自动回到最近的还原点；彩虹闸门答完题即成为新还原点\n"
		+ "越过终点线后走进传送门即可返回地图选择")
	_quiz = QuizUI.new()
	add_child(_quiz)
	var touch := TouchUI.new()
	add_child(touch)
	var inv := InventoryUI.new()
	add_child(inv)

	# 进入平台时展示广告横幅（右上角叉可关闭）。
	# 用 CanvasLayer 承载，保证盖在 HUD 之上且不被 3D 场景遮挡。
	var ad_layer := CanvasLayer.new()
	ad_layer.layer = 10
	add_child(ad_layer)
	_ad = AdBanner.new()
	ad_layer.add_child(_ad)
	# 玩家点「×」后横幅会自行释放，这里同步清空引用，避免留下悬空对象。
	_ad.tree_exited.connect(func() -> void: _ad = null)

	# 闸门开启后：推进关卡还原点并释放对玩家的阻挡。
	EventBus.gate_cleared.connect(_on_gate_cleared)

## 离开平台场景（返回菜单 / 切图 / 退出）时撤销专属 BGM，恢复默认 BGM。
func _exit_tree() -> void:
	SoundFX.set_map_bgm("")
	# 场景即将释放：清掉对玩家节点的全局引用，避免菜单 / 下一局持有悬空对象。
	if GameManager.player == _player:
		GameManager.player = null

## 标签切走：本局逻辑由壳层统一冻结/隐藏，这里只让地图专属 BGM 让位给默认 BGM。
func on_page_deactivate() -> void:
	SoundFX.suspend_map_bgm()

## 标签切回：恢复平台专属 BGM（默认 BGM 继续挂起，不会双播）。
func on_page_activate() -> void:
	SoundFX.resume_map_bgm()

## 闸门已开启：通知关卡（登记新还原点等）并释放对玩家的阻挡。
func _on_gate_cleared(gate: QuizGate) -> void:
	_level.on_gate_cleared(gate)
	_player.clear_block()

## 相机自行跟随、关卡自行驱动还原点：这里不做距离计分 / 跑道更新 / 相机跟随。
func _physics_process(_delta: float) -> void:
	pass

## 随玩家沿 -z 的进度，把天穹从晴朗蓝天渐变为明亮星河夜空（0→1），并驱动星点闪烁。
## 进度 / 乐段氛围由 PlatformMusicDirector 统一写入天穹材质；这里只推进时间与终点门。
func _process(delta: float) -> void:
	_elapsed += delta
	# 天穹的时间 / 进度 / 乐段参数统一由 PlatformMusicDirector 每帧写入，这里只推进终点门。
	_update_portal(delta)

## 生成叙事天穹着色器：晴朗蓝天 →（night_mix 0→1）→ 明亮星河夜空，含程序化闪烁星点。
## 纯 GLSL 程序化，无贴图；所有函数在使用前声明，兼容 Godot 4.7 spatial shader。
func _make_sky_shader() -> Shader:
	var s := Shader.new()
	s.code = "shader_type spatial;\n" \
		+ "render_mode unshaded, cull_front;\n" \
		+ "uniform vec3 top_color;\n" \
		+ "uniform vec3 bottom_color;\n" \
		+ "uniform vec3 night_top_color;\n" \
		+ "uniform vec3 night_bottom_color;\n" \
		+ "uniform float night_mix;\n" \
		+ "uniform float time;\n" \
		+ "uniform vec3 section_tint;\n" \
		+ "uniform float music_energy;\n" \
		+ "uniform float beat_pulse;\n" \
		+ "float star_hash(vec2 p) {\n" \
		+ "\tvec2 q = fract(p * vec2(123.34, 456.21));\n" \
		+ "\tq += dot(q, q + 45.32);\n" \
		+ "\treturn fract(q.x * q.y);\n" \
		+ "}\n" \
		+ "void fragment() {\n" \
		+ "\tvec3 dir = normalize(VERTEX);\n" \
		+ "\tfloat h = clamp(dir.y * 0.5 + 0.5, 0.0, 1.0);\n" \
		+ "\tfloat grad = pow(h, 0.8);\n" \
		+ "\tvec3 day_col = mix(bottom_color, top_color, grad);\n" \
		+ "\tvec3 night_col = mix(night_bottom_color, night_top_color, grad);\n" \
		+ "\tvec3 sky = mix(day_col, night_col, clamp(night_mix, 0.0, 1.0));\n" \
		+ "\tvec2 uv = vec2(atan(dir.x, dir.z) / 6.2831853 + 0.5, dir.y * 0.5 + 0.5);\n" \
		+ "\tfloat band_a = sin(uv.x * 21.0 + time * 0.55 + uv.y * 7.0);\n" \
		+ "\tfloat band_b = sin(uv.x * 13.0 - time * 0.37 + uv.y * 4.0 + 1.7);\n" \
		+ "\tfloat aurora = smoothstep(0.35, 1.0, band_a * 0.5 + band_b * 0.5 + 0.5);\n" \
		+ "\tfloat aurora_amt = (0.05 + 0.22 * music_energy) * (0.35 + 0.65 * clamp(night_mix, 0.0, 1.0));\n" \
		+ "\tsky += section_tint * aurora * aurora_amt;\n" \
		+ "\tsky += vec3(0.05, 0.045, 0.04) * beat_pulse * (0.35 + 0.65 * music_energy);\n" \
		+ "\tvec2 g = uv * vec2(260.0, 130.0);\n" \
		+ "\tvec2 id = floor(g);\n" \
		+ "\tvec2 f = fract(g) - 0.5;\n" \
		+ "\tfloat rnd = star_hash(id);\n" \
		+ "\tfloat star = (1.0 - smoothstep(0.0, 0.045, length(f))) * step(0.972, rnd);\n" \
		+ "\tfloat twinkle = 0.65 + 0.35 * sin(time * 2.2 + rnd * 40.0) * (1.0 + 0.5 * beat_pulse);\n" \
		+ "\tsky += vec3(1.0, 0.97, 0.86) * star * twinkle * night_mix;\n" \
		+ "\tALBEDO = sky * 0.92;\n" \
		+ "}\n"
	return s

## 派对卡通云朵：8 组 × 4 球 = 32 个 MeshInstance3D，纯奶白哑光、零自发光（避免过曝）。
func _add_candy_clouds(cam: Camera3D, _pal: Dictionary) -> void:
	# 纯奶白哑光、零自发光：避免云朵在高环境光下发光过曝。
	var cloud_mat := PartyTheme.candy(PartyTheme.CREAM, 0.0)
	# 团簇中心：y 在 28~55，且 |x|≥25 或 z≤-90
	var centers := [
		Vector3(-38.0, 34.0, -60.0), Vector3(42.0, 40.0, -30.0),
		Vector3(-55.0, 46.0, -120.0), Vector3(58.0, 38.0, -100.0),
		Vector3(-30.0, 30.0, -150.0), Vector3(34.0, 50.0, -160.0),
		Vector3(-70.0, 42.0, -40.0), Vector3(66.0, 32.0, -80.0),
	]
	# 每组 4 个球（半径 3~7）拼成一朵蓬松云
	var puffs := [
		Vector3(0.0, 0.0, 0.0), Vector3(-4.5, -0.8, 0.5),
		Vector3(4.2, -0.5, -0.4), Vector3(0.5, 1.8, 0.6),
	]
	var radii := [6.5, 4.2, 4.8, 3.6]
	for c in centers:
		var cluster := Node3D.new()
		cluster.position = c
		cam.add_child(cluster)
		for i in puffs.size():
			var mi := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = radii[i]
			sm.height = radii[i] * 2.0
			mi.mesh = sm
			mi.position = puffs[i]
			mi.material_override = cloud_mat
			cluster.add_child(mi)

## 远景彩虹：同心半环彩色弧带，root 位于 (0, 20, -85)、半径 30、色带 3.0。
## 修正背面剔除：反转每个三角形的顶点绕序，并给材质设 CULL_DISABLED，
## 确保第三人称视角下弧带可见（原 Game.gd 版本因背面剔除会从这一侧看不见）。
func _add_rainbow(cam: Camera3D) -> void:
	var root := Node3D.new()
	root.position = Vector3(0.0, 20.0, -85.0)
	cam.add_child(root)
	var n: int = PartyTheme.CANDY.size()
	var segs: int = 28
	var r_out: float = 30.0
	var band: float = 3.0
	for i in n:
		var outer: float = r_out - band * float(i)
		var inner: float = outer - band
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3(0.0, 0.0, 1.0))
		for s in segs:
			var a0: float = PI * float(s) / float(segs)
			var a1: float = PI * float(s + 1) / float(segs)
			var i0 := Vector3(inner * cos(a0), inner * sin(a0), 0.0)
			var o0 := Vector3(outer * cos(a0), outer * sin(a0), 0.0)
			var i1 := Vector3(inner * cos(a1), inner * sin(a1), 0.0)
			var o1 := Vector3(outer * cos(a1), outer * sin(a1), 0.0)
			# 反转绕序：原版 i0,o0,o1 / i0,o1,i1 → i0,o1,o0 / i0,i1,o1。
			st.add_vertex(i0)
			st.add_vertex(o1)
			st.add_vertex(o0)
			st.add_vertex(i0)
			st.add_vertex(i1)
			st.add_vertex(o1)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		var col: Color = PartyTheme.CANDY[i]
		var rmat := PartyTheme.candy(col, 0.3)
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = rmat
		root.add_child(mi)


# ---- 终点线 + 传送门 ----

## 在最后一座平台之后无缝扩建一块终点甲板，并在甲板上摆出终点线与传送门。
## 只新增视觉与「进入传送门」判定，不改 48 座平台、计分与坠落复活逻辑。
func _build_finish_area(last_center: Vector3, last_size: Vector3) -> void:
	var top_y: float = last_center.y + last_size.y * 0.5
	_finish_top_y = top_y
	# 甲板近边与最后一座平台的远边重合，玩家走 / 跳过平台边界即可踏上终点。
	var deck_near_z: float = last_center.z - last_size.z * 0.5
	var deck_len: float = FINISH_DECK_LENGTH

	var body := StaticBody3D.new()
	body.name = "FinishDeck"
	body.position = Vector3(last_center.x, top_y - 0.6, deck_near_z - deck_len * 0.5)
	add_child(body)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(FINISH_DECK_WIDTH, 1.2, deck_len + 0.02)
	col.shape = box
	body.add_child(col)
	# 与末段「星河未来」同色系的糖果积木甲板，顶面铺一层奶白终点垫。
	var mesh := MeshInstance3D.new()
	mesh.mesh = PartyTheme.bevel_box(box.size, 0.25)
	var deck_col: Color = _level.stage_color(_level.platform_count() - 1)
	mesh.material_override = PartyTheme.candy(deck_col.lerp(PartyTheme.wheel(47), 0.22), 0.05)
	body.add_child(mesh)
	var pad := MeshInstance3D.new()
	pad.mesh = PartyTheme.bevel_box(Vector3(8.4, 0.06, 6.4), 0.03)
	pad.position = Vector3(0.0, 0.63, -3.6)
	pad.material_override = PartyTheme.candy(PartyTheme.CREAM, 0.04)
	body.add_child(pad)

	# ---- 终点线：两根糖柱 + 交替糖色格纹横幅 + 悬浮标题（无碰撞，不会挡路） ----
	var finish_z: float = deck_near_z - FINISH_LINE_OFFSET
	_finish_line_pos = Vector3(last_center.x, top_y, finish_z)
	var line_root := Node3D.new()
	line_root.name = "FinishLine"
	line_root.position = _finish_line_pos
	add_child(line_root)
	for sx: float in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.14
		pm.bottom_radius = 0.18
		pm.height = 3.6
		pm.radial_segments = 12
		post.mesh = pm
		post.position = Vector3(sx * 3.6, 1.8, 0.0)
		post.material_override = PartyTheme.glossy(PartyTheme.STRAWBERRY)
		line_root.add_child(post)
	# 顶部只留一根细横杆：既像终点拱门，又不会挡住后方传送门。
	var bar := MeshInstance3D.new()
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(7.2, 0.16, 0.14)
	bar.mesh = bar_mesh
	bar.position = Vector3(0.0, 3.6, 0.0)
	bar.material_override = PartyTheme.glossy(PartyTheme.CREAM)
	line_root.add_child(bar)
	# 地面格纹终点带：俯视角下比横幅更容易识别，且完全不遮挡视线。
	for row in 2:
		for i in 12:
			var tile := MeshInstance3D.new()
			var tm := BoxMesh.new()
			tm.size = Vector3(0.56, 0.05, 0.56)
			tile.mesh = tm
			tile.position = Vector3((float(i) - 5.5) * 0.6, 0.03, (float(row) - 0.5) * 0.6)
			tile.material_override = PartyTheme.glossy(
				PartyTheme.STRAWBERRY if (i + row) % 2 == 0 else PartyTheme.CREAM)
			line_root.add_child(tile)
	var line_lbl := Label3D.new()
	line_lbl.text = "终点 · FINISH"
	line_lbl.font_size = 96
	line_lbl.pixel_size = 0.005
	line_lbl.outline_size = 12
	line_lbl.outline_modulate = Color(0.25, 0.18, 0.3, 0.9)
	line_lbl.modulate = PartyTheme.CREAM
	line_lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	line_lbl.shaded = false
	line_lbl.no_depth_test = false
	# 平铺在终点带后方的甲板上，像地贴一样，不遮挡传送门。
	line_lbl.rotation.x = -PI * 0.5
	line_lbl.position = Vector3(0.0, 0.08, -1.7)
	line_root.add_child(line_lbl)

	# ---- 传送门：门环 + 能量门面 + 光柱 + 指示灯，全部无碰撞 ----
	var portal_z: float = deck_near_z - PORTAL_OFFSET
	_portal_root = Node3D.new()
	_portal_root.name = "ReturnPortal"
	_portal_root.position = Vector3(last_center.x, top_y, portal_z)
	add_child(_portal_root)
	_portal_center = Vector3(last_center.x, top_y + 2.0, portal_z)

	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 1.75
	base_mesh.bottom_radius = 1.9
	base_mesh.height = 0.16
	base_mesh.radial_segments = 24
	base.mesh = base_mesh
	base.position = Vector3(0.0, 0.08, 0.0)
	base.material_override = PartyTheme.glossy(PartyTheme.LAVENDER)
	_portal_root.add_child(base)

	# 门环材质复制一份，避免改到 PartyTheme 的共享缓存。
	_portal_ring_mat = PartyTheme.glossy(PartyTheme.LAVENDER).duplicate() as StandardMaterial3D
	_portal_ring_mat.emission_enabled = true
	_portal_ring_mat.emission = PartyTheme.LAVENDER
	_portal_ring_mat.emission_energy_multiplier = 0.1
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.55
	ring_mesh.outer_radius = 2.0
	ring_mesh.rings = 16
	ring_mesh.ring_segments = 64
	_portal_ring = MeshInstance3D.new()
	_portal_ring.mesh = ring_mesh
	_portal_ring.rotation.x = PI * 0.5
	_portal_ring.position = Vector3(0.0, 2.2, 0.0)
	_portal_ring.material_override = _portal_ring_mat
	_portal_root.add_child(_portal_ring)

	# 能量门面：半透明无光照薄片，冻结时为极淡的雾面，通关后变亮并呼吸。
	_portal_disc_mat = StandardMaterial3D.new()
	_portal_disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_portal_disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_portal_disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_portal_disc_mat.albedo_color = Color(0.80, 0.72, 1.0, 0.10)
	var disc_mesh := CylinderMesh.new()
	disc_mesh.top_radius = 1.55
	disc_mesh.bottom_radius = 1.55
	disc_mesh.height = 0.06
	disc_mesh.radial_segments = 32
	disc_mesh.rings = 1
	_portal_disc = MeshInstance3D.new()
	_portal_disc.mesh = disc_mesh
	_portal_disc.rotation.x = PI * 0.5
	_portal_disc.position = Vector3(0.0, 2.2, 0.0)
	_portal_disc.material_override = _portal_disc_mat
	_portal_root.add_child(_portal_disc)

	# 光柱：通关后提亮，远处也能看到终点处有一道光。
	_portal_beam_mat = StandardMaterial3D.new()
	_portal_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_portal_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_portal_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_portal_beam_mat.albedo_color = Color(1.0, 0.96, 0.72, 0.05)
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.5
	beam_mesh.bottom_radius = 0.5
	beam_mesh.height = 9.0
	beam_mesh.radial_segments = 16
	_portal_beam = MeshInstance3D.new()
	_portal_beam.mesh = beam_mesh
	_portal_beam.position = Vector3(0.0, 6.0, 0.0)
	_portal_beam.material_override = _portal_beam_mat
	_portal_root.add_child(_portal_beam)

	_portal_light = OmniLight3D.new()
	_portal_light.position = Vector3(0.0, 2.4, 0.0)
	_portal_light.light_color = PartyTheme.LAVENDER
	_portal_light.light_energy = 0.25
	_portal_light.omni_range = 9.0
	_portal_light.shadow_enabled = false
	_portal_root.add_child(_portal_light)

	_portal_label = Label3D.new()
	_portal_label.font_size = 76
	_portal_label.pixel_size = 0.005
	_portal_label.outline_size = 12
	_portal_label.outline_modulate = Color(0.22, 0.16, 0.3, 0.9)
	_portal_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_portal_label.shaded = false
	# 放在门环上方，与终点线横幅（y≈3.15）拉开距离。
	_portal_label.position = Vector3(0.0, 6.2, 0.0)
	_portal_root.add_child(_portal_label)

	_refresh_portal_visuals()


## 刷新传送门的「未通关 / 已通关」外观与提示文案。
func _refresh_portal_visuals() -> void:
	if _portal_ring_mat == null:
		return
	var col: Color = PartyTheme.SKY if _finished else PartyTheme.LAVENDER
	_portal_ring_mat.albedo_color = col
	_portal_ring_mat.emission = col
	if _portal_disc_mat != null:
		var disc_col: Color = _portal_disc_mat.albedo_color
		# 未通关是灰蒙蒙的雾面，通关后换成更饱和的天空蓝。
		disc_col.r = 0.42 if _finished else 0.80
		disc_col.g = 0.74 if _finished else 0.72
		disc_col.b = 1.0
		_portal_disc_mat.albedo_color = disc_col
	if _portal_beam_mat != null:
		_portal_beam_mat.albedo_color = Color(col.r, col.g, col.b, 0.22 if _finished else 0.05)
	if _portal_light != null:
		_portal_light.light_color = col
		_portal_light.light_energy = 1.1 if _finished else 0.25
	if _portal_label != null:
		_portal_label.modulate = col
		_portal_label.text = "传送门\n走进这里返回地图选择" if _finished else "传送门\n抵达终点后开启"


## 每帧：传送门呼吸动画 + 终点 / 进入判定。所有判定都在玩家真实抵达后才会生效。
func _update_portal(_delta: float) -> void:
	if _portal_root == null or _player == null:
		return
	var pulse: float = 0.5 + 0.5 * sin(_elapsed * 2.4)
	if _portal_ring != null:
		_portal_ring.scale = Vector3.ONE * (1.0 + 0.035 * pulse)
	if _portal_label != null:
		_portal_label.position.y = 6.2 + 0.12 * sin(_elapsed * 1.6)
	if _portal_ring_mat != null:
		_portal_ring_mat.emission_energy_multiplier = (0.35 + 0.45 * pulse) if _finished else 0.10
	if _portal_disc_mat != null:
		var disc_col: Color = _portal_disc_mat.albedo_color
		disc_col.a = (0.34 + 0.20 * pulse) if _finished else 0.10
		_portal_disc_mat.albedo_color = disc_col
	if not _finished:
		_check_finish()
	elif not _returning_to_menu:
		_check_portal_entry()


## 越过终点线即完成该局：点亮传送门，并在 HUD 上提示可进入。
func _check_finish() -> void:
	if _finished or _player == null:
		return
	var p: Vector3 = _player.global_position
	# 同时校验高度：从平台下方坠落到终点线所在 z 时不算抵达。
	if p.z <= _finish_line_pos.z and p.y >= _finish_top_y - 1.5:
		_finished = true
		_refresh_portal_visuals()
		if _hud != null:
			_hud.set_hint_text("已抵达终点！走进前方传送门返回地图选择")
		SoundFX.play_ding()


## 已通关且玩家走进传送门：切回地图选择（Menu 场景）并清理本局状态。
func _check_portal_entry() -> void:
	if _returning_to_menu or _player == null:
		return
	var p: Vector3 = _player.global_position
	var flat := Vector2(p.x - _portal_center.x, p.z - _portal_center.z)
	if flat.length() <= PORTAL_TRIGGER_RADIUS and absf(p.y - _portal_center.y) <= 3.0:
		_return_to_menu()


## 复用工程现有的标签页流程回到地图选择页面：关闭游戏标签（不弹「放弃本局」确认，
## 因为玩家已经走进传送门主动结束本局）。先解除本局的冻结 / 结束标志并清空玩家引用，
## 确保再次进入时由 PlatformGame._ready 里的 GameManager.reset() 干净地开始新一局。
func _return_to_menu() -> void:
	_returning_to_menu = true
	SoundFX.play_power()
	GameManager.frozen = false
	GameManager.game_over = false
	GameManager.player = null
	GameManager.track = null
	TabService.close_game_now()


## 验证用：是否已越过终点线（传送门是否已开启）。
func is_finish_reached() -> bool:
	return _finished


## 验证用：终点线世界坐标。
func finish_line_position() -> Vector3:
	return _finish_line_pos


## 验证用：传送门中心世界坐标。
func portal_world_position() -> Vector3:
	return _portal_center
