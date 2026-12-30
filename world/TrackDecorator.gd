class_name TrackDecorator
extends RefCounted

## 纯环境装饰生成器：为每段跑道添加护栏外侧的树木/岩石/冰晶/熔岩柱/外星植物等，
## 以及沿路旗帜、远景山体/星球剪影、环境粒子（落叶/雪花/火星/星尘）。
##
## 硬性约束（绝不可破）：
##   * 全部为 MeshInstance3D / MultiMeshInstance3D / GPUParticles3D，**无任何 CollisionShape3D**；
##   * 不扣血、不触发 EventBus、不参与换道判定与难度平衡；
##   * 装饰物位于跑道外侧（|x| > TRACK_WIDTH/2 + CLEARANCE），绝不贴脸、不横跨跑道上方低空，
##     不遮挡玩家视线前方的障碍物；
##   * 装饰物作为段（seg）的子节点，段回收时一并释放，无内存泄漏；
##   * 同类物件共享同一个网格 + 同一个材质（MultiMesh 合批），draw call 增量可控。

var map_id: String
var track_color: Color
var accent: Color
var fog_color: Color
var light_color: Color
var density_mult: float = 1.0
var decor_density: float = 1.0

## 中景地标节点（挂在跑道根下，不随段回收，沿切线跟随玩家）。
## 每个元素：{ node, side, ahead, height, parallax, drift, range }
var _bg_nodes: Array[Dictionary] = []
## 背景层（远/中/近山脊、云带、极光、星云、地平线雾带）：环形视差，360° 无缝。
var _background: BackgroundBuilder
## 需要缓慢自转的地标子节点：{ node, speed }
var _animated: Array[Dictionary] = []
## 上一帧玩家位置与时间戳（用于计算位移增量驱动视差、估算 dt 驱动自转）。
var _last_player_pos: Vector3 = Vector3.ZERO
var _last_ms: int = 0
## 近景小品/地标共享材质缓存（按颜色 + 是否自发光）。
var _near_mat_cache: Dictionary = {}
## 沿路旗帜的共享材质（旗杆 / 旗面各一份；原先每面旗都 new 两份）。
var _flag_pole_material: StandardMaterial3D
var _flag_cloth_material: StandardMaterial3D
## 环境粒子（挂在玩家节点下，发射盒随玩家移动）。
var _particles: CPUParticles3D

## 共享网格缓存（unit 尺寸，跨地图共享）。
static var _mesh_cache: Dictionary = {}
## 共享材质缓存（按 map_id + 材质键）。
static var _mat_cache: Dictionary = {}

func _init(p_map_id: String, p_track: Color, p_accent: Color, p_fog: Color, p_light: Color,
		p_density: float, p_decor_density: float) -> void:
	map_id = p_map_id
	track_color = p_track
	accent = p_accent
	fog_color = p_fog
	light_color = p_light
	density_mult = p_density
	decor_density = p_decor_density

## 全局装饰（远景背景层 + 中景地标 + 环境粒子），由 TrackGenerator._ready 调用一次。
## [param sky_bottom] 地图天空底色：仅用于把地平线雾带往天空色靠，保证远景过渡自然。
func setup_global(world_root: Node3D, player: Node3D, sky_bottom: Color = Color(0.82, 0.95, 0.82)) -> void:
	if not DecorConfig.ENABLED:
		return
	DecorConfig.ensure_assets()
	_background = BackgroundBuilder.new(map_id, fog_color, sky_bottom)
	_background.setup(world_root)
	_build_mid_landmarks(world_root)
	if DecorConfig.particles_enabled():
		_build_particles(player)

## 每帧跟随：远景/中景/天空装饰沿切线保持在玩家周围，并按视差缓慢漂移；
## 同时驱动风车/轨道环等自转地标。
## [param tangent] 为玩家处跑道水平切线，装饰沿切线方向排布以适配弯道。
func update(player_pos: Vector3, tangent: Vector3) -> void:
	var t: Vector3 = tangent
	if t.length() < 0.001:
		t = Vector3(0.0, 0.0, -1.0)
	else:
		t = t.normalized()
	# 位移增量（水平）：驱动视差漂移；时间戳估算 dt 驱动自转。
	var moved := player_pos - _last_player_pos
	moved.y = 0.0
	var dist := moved.length()
	_last_player_pos = player_pos
	var now := Time.get_ticks_msec()
	var dt := 0.0
	if _last_ms > 0:
		dt = clampf(float(now - _last_ms) / 1000.0, 0.0, 0.1)
	_last_ms = now
	# 水平右向量：把地标摆到跑道两侧（前进为 -z 时右为 +x）。
	var right := Vector3(-t.z, 0.0, t.x)
	var base := Vector3(player_pos.x, 0.0, player_pos.z)
	for item in _bg_nodes:
		var par := float(item["parallax"])
		var drift := float(item["drift"]) - dist * (1.0 - par)
		var range_v := float(item["range"])
		if drift < -range_v:
			drift += range_v
		elif drift > 0.0:
			drift -= range_v
		item["drift"] = drift
		var node: Node3D = item["node"]
		var ahead := float(item["ahead"])
		var side := float(item["side"])
		var h := float(item["height"])
		var p := base + t * (ahead + drift) + right * side
		p.y = h
		node.position = p
	# 背景层：环形视差，跟随玩家水平位置，与弯道无关（360° 环绕，任何朝向都不露空）。
	if _background != null:
		_background.update(player_pos, t)
	# 自转地标（风车叶片 / 轨道环）。
	for a in _animated:
		var n: Node3D = a["node"]
		if is_instance_valid(n):
			n.rotation.y += float(a["speed"]) * dt

## 为单个跑道段添加装饰物（全部无碰撞体）。
## [param is_safe] 出生安全区：大幅降低密度，保持起跑区干净可读。
## [param is_gate] 闸门段：降低密度，避免闸门前后视觉拥挤。
## [param is_gap] 断桥段：降低密度，避免干扰跳跃落点判断。
func decorate_segment(seg: Node3D, is_safe: bool, is_gate: bool, is_gap: bool) -> void:
	if not DecorConfig.ENABLED:
		return
	DecorConfig.ensure_assets()
	# 段的高度偏移（抬升段/斜坡）：装饰需跟随跑道高度，避免浮空或插进跑道。
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	var density: float = decor_density * DecorConfig.density() * density_mult
	if is_safe:
		density *= 0.35
	elif is_gate:
		density *= 0.45
	elif is_gap:
		density *= 0.6
	var count: int = clampi(roundi(float(DecorConfig.side_props_per_seg()) * density), 0, 16)
	if count > 0:
		_add_side_props(seg, count, y_off)
	if DecorConfig.flags_enabled() and not is_safe:
		_add_flags(seg, y_off)
	# 主题近景小品（仅普通段，避免在安全区/闸门/断桥段制造视觉干扰）。
	if not is_safe and not is_gate and not is_gap:
		_add_near_props(seg, y_off)
		_add_sprite_tufts(seg, y_off)

## ------------------------------------------------------------------
## 两侧装饰物：按主题挑选种类，按网格类型合批为 MultiMesh。
## ------------------------------------------------------------------
func _add_side_props(seg: Node3D, count: int, y_off: float) -> void:
	# groups: 材质键 -> { mesh_kind: String, transforms: Array[Transform3D] }
	var groups: Dictionary = {}
	for i in count:
		var side: float = -1.0 if randf() < 0.5 else 1.0
		var x: float = side * (TrackConfig.TRACK_WIDTH / 2.0 + DecorConfig.CLEARANCE + randf() * DecorConfig.SPREAD)
		var z: float = randf_range(-TrackConfig.SEG_LEN / 2.0 + 1.0, TrackConfig.SEG_LEN / 2.0 - 1.0)
		var base := Vector3(x, y_off, z)
		var kind: String = _pick_kind()
		for part in _parts_for_kind(kind):
			var mk: String = part["m"]
			var mat_key: String = part["k"]
			var s: Vector3 = part["s"]
			var p: Vector3 = part["p"]
			var rot_y: float = randf() * TAU
			var t := Transform3D(Basis().rotated(Vector3.UP, rot_y), base + p).scaled(s)
			if not groups.has(mat_key):
				groups[mat_key] = {"m": mk, "ts": []}
			var g: Dictionary = groups[mat_key]
			g["ts"].append(t)
	for mat_key in groups:
		var g: Dictionary = groups[mat_key]
		_build_multimesh(seg, g["m"], mat_key, g["ts"])

func _build_multimesh(seg: Node3D, mesh_kind: String, mat_key: String, transforms: Array) -> void:
	var mm := MultiMeshInstance3D.new()
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.mesh = _unit_mesh(mesh_kind)
	data.instance_count = transforms.size()
	for i in transforms.size():
		data.set_instance_transform(i, transforms[i])
	mm.multimesh = data
	mm.material_override = _get_material(mat_key)
	seg.add_child(mm)

## 按权重随机挑选一个装饰种类。
func _pick_kind() -> String:
	var weights: Array = _kind_weights()
	var total: float = 0.0
	for w in weights:
		total += float(w[1])
	var r: float = randf() * total
	var acc: float = 0.0
	for w in weights:
		acc += float(w[1])
		if r < acc:
			return w[0]
	return weights[0][0]

func _kind_weights() -> Array:
	match map_id:
		"grass":
			return [["tree", 3.0], ["rock", 2.0], ["bush", 1.0]]
		"snow":
			return [["pine", 3.0], ["ice", 2.0], ["snow_mound", 2.0]]
		"volcano":
			return [["lava_rock", 3.0], ["obsidian", 2.0], ["lava_pillar", 1.0]]
		"space":
			return [["crystal", 3.0], ["alien_plant", 2.0], ["asteroid", 2.0]]
	return [["rock", 1.0]]

## 某个种类的「部件」列表：每个部件 = { 网格类型, 材质键, 世界缩放, 相对底座的偏移 }。
## 缩放/高度带随机，让同类物件有大小差异。
func _parts_for_kind(kind: String) -> Array:
	var parts: Array = []
	match map_id:
		"grass":
			match kind:
				"tree":
					# 三层结构：树干 + 下层宽树冠 + 上层小树冠 + 树根裙摆（让远看是「树」而不是一根棒棒糖）。
					var h := randf_range(2.5, 4.5)
					var r := randf_range(0.12, 0.22)
					var cr := randf_range(1.0, 1.8)
					parts.append({"m": "cyl", "k": "trunk", "s": Vector3(r, h, r), "p": Vector3(0, h / 2.0, 0)})
					parts.append({"m": "cone", "k": "trunk", "s": Vector3(r * 4.0, r * 5.0, r * 4.0),
						"p": Vector3(0, r * 2.5, 0)})
					parts.append({"m": "sphere", "k": "foliage", "s": Vector3(cr, cr * 0.85, cr),
						"p": Vector3(0, h + cr * 0.25, 0)})
					parts.append({"m": "sphere", "k": "foliage_light",
						"s": Vector3(cr * 0.62, cr * 0.55, cr * 0.62),
						"p": Vector3(cr * 0.25, h + cr * 1.05, cr * 0.15)})
				"rock":
					var s := randf_range(0.6, 1.3)
					parts.append({"m": "sphere", "k": "rock", "s": Vector3(s * 1.3, s * 0.7, s * 1.1), "p": Vector3(0, s * 0.35, 0)})
				"bush":
					# 双球错位：一大一小，读起来像一丛灌木而不是一颗球。
					var s := randf_range(0.5, 1.0)
					parts.append({"m": "sphere", "k": "bush", "s": Vector3(s, s * 0.8, s), "p": Vector3(0, s * 0.4, 0)})
					parts.append({"m": "sphere", "k": "bush", "s": Vector3(s * 0.6, s * 0.5, s * 0.6),
						"p": Vector3(s * 0.5, s * 0.3, -s * 0.3)})
		"snow":
			match kind:
				"pine":
					# 三层锥形枝叶 + 雪顶：形成冷杉轮廓，比单锥更像一棵树。
					var h := randf_range(2.0, 3.5)
					var r := randf_range(0.12, 0.2)
					var cr := randf_range(0.9, 1.5)
					parts.append({"m": "cyl", "k": "trunk", "s": Vector3(r, h, r), "p": Vector3(0, h / 2.0, 0)})
					parts.append({"m": "cone", "k": "pine_needles", "s": Vector3(cr, cr * 1.1, cr),
						"p": Vector3(0, h + cr * 0.35, 0)})
					parts.append({"m": "cone", "k": "pine_needles",
						"s": Vector3(cr * 0.78, cr * 0.95, cr * 0.78), "p": Vector3(0, h + cr * 0.95, 0)})
					parts.append({"m": "cone", "k": "snow_cap", "s": Vector3(cr * 0.5, cr * 0.7, cr * 0.5),
						"p": Vector3(0, h + cr * 1.6, 0)})
				"ice":
					# 主晶体 + 两片倾斜副晶体，读作「冰晶簇」。
					var h := randf_range(1.2, 2.8)
					var r := randf_range(0.3, 0.6)
					parts.append({"m": "cone", "k": "ice", "s": Vector3(r, h, r), "p": Vector3(0, h / 2.0, 0)})
					parts.append({"m": "cone", "k": "ice", "s": Vector3(r * 0.55, h * 0.55, r * 0.55),
						"p": Vector3(r * 0.9, h * 0.28, r * 0.4)})
					parts.append({"m": "cone", "k": "ice", "s": Vector3(r * 0.45, h * 0.4, r * 0.45),
						"p": Vector3(-r * 0.8, h * 0.2, -r * 0.5)})
				"snow_mound":
					var s := randf_range(0.8, 1.6)
					parts.append({"m": "sphere", "k": "snow_mound", "s": Vector3(s * 1.4, s * 0.6, s * 1.3), "p": Vector3(0, s * 0.3, 0)})
		"volcano":
			match kind:
				"lava_rock":
					# 岩块 + 顶部一道发光熔岩裂纹（扁平盒斜插在岩石顶面）。
					var s := randf_range(0.7, 1.5)
					parts.append({"m": "sphere", "k": "lava_rock", "s": Vector3(s * 1.2, s * 0.9, s * 1.1), "p": Vector3(0, s * 0.45, 0)})
					parts.append({"m": "box", "k": "lava_glow", "s": Vector3(s * 0.9, s * 0.08, s * 0.16),
						"p": Vector3(0, s * 0.85, s * 0.1)})
				"obsidian":
					# 柱身 + 顶部尖锥，像被切开后又重新结晶的黑曜石柱。
					var h := randf_range(1.5, 3.0)
					var r := randf_range(0.2, 0.4)
					parts.append({"m": "cyl", "k": "obsidian", "s": Vector3(r, h, r), "p": Vector3(0, h / 2.0, 0)})
					parts.append({"m": "cone", "k": "obsidian", "s": Vector3(r * 1.15, h * 0.35, r * 1.15),
						"p": Vector3(0, h + h * 0.17, 0)})
				"lava_pillar":
					var h := randf_range(2.5, 4.5)
					var r := randf_range(0.3, 0.5)
					parts.append({"m": "cyl", "k": "lava_pillar", "s": Vector3(r, h, r), "p": Vector3(0, h / 2.0, 0)})
		"space":
			match kind:
				"crystal":
					# 主晶 + 两片矮副晶，形成晶簇；副晶颜色略暗，层次更清楚。
					var h := randf_range(1.5, 3.5)
					var r := randf_range(0.3, 0.6)
					parts.append({"m": "cone", "k": "crystal", "s": Vector3(r, h, r), "p": Vector3(0, h / 2.0, 0)})
					parts.append({"m": "cone", "k": "crystal_dim", "s": Vector3(r * 0.6, h * 0.55, r * 0.6),
						"p": Vector3(r * 0.95, h * 0.27, r * 0.3)})
					parts.append({"m": "cone", "k": "crystal_dim", "s": Vector3(r * 0.5, h * 0.4, r * 0.5),
						"p": Vector3(-r * 0.85, h * 0.2, -r * 0.45)})
				"alien_plant":
					var h := randf_range(1.2, 2.2)
					var r := randf_range(0.08, 0.15)
					var fr := randf_range(0.5, 0.9)
					parts.append({"m": "cyl", "k": "trunk", "s": Vector3(r, h, r), "p": Vector3(0, h / 2.0, 0)})
					parts.append({"m": "sphere", "k": "alien_flower", "s": Vector3(fr, fr, fr), "p": Vector3(0, h + fr * 0.3, 0)})
				"asteroid":
					var s := randf_range(0.6, 1.4)
					parts.append({"m": "sphere", "k": "asteroid", "s": Vector3(s * 1.3, s * 0.9, s * 1.2), "p": Vector3(0, s * 0.45, 0)})
	return parts

## ------------------------------------------------------------------
## 沿路旗帜：每 FLAG_EVERY 段在一侧立一面，布料用地图主题色。
## ------------------------------------------------------------------
## 旗杆材质：整局只有一种颜色，建一次复用（原先每面旗 new 一份）。
func _flag_pole_mat() -> StandardMaterial3D:
	if _flag_pole_material != null:
		return _flag_pole_material
	_flag_pole_material = StandardMaterial3D.new()
	_flag_pole_material.albedo_color = Color(0.25, 0.20, 0.16)
	_flag_pole_material.roughness = 0.8
	return _flag_pole_material

## 旗面材质：颜色取地图主题色 accent，整局只建一次。
func _flag_cloth_mat() -> StandardMaterial3D:
	if _flag_cloth_material != null:
		return _flag_cloth_material
	_flag_cloth_material = StandardMaterial3D.new()
	_flag_cloth_material.albedo_color = accent
	_flag_cloth_material.roughness = 0.7
	return _flag_cloth_material

func _add_flags(seg: Node3D, y_off: float) -> void:
	var idx: int = int(seg.get_meta("seg_index", 0))
	if idx == 0 or idx % DecorConfig.FLAG_EVERY != 0:
		return
	var side: float = -1.0 if (idx / DecorConfig.FLAG_EVERY) % 2 == 0 else 1.0
	var px: float = side * (TrackConfig.TRACK_WIDTH / 2.0 + DecorConfig.CLEARANCE * 0.5)
	var pole_h := 4.0
	# 旗杆
	var pole_data := MultiMesh.new()
	pole_data.transform_format = MultiMesh.TRANSFORM_3D
	pole_data.mesh = _unit_mesh("cyl")
	pole_data.instance_count = 1
	pole_data.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(px, y_off + pole_h / 2.0, 0.0)).scaled(Vector3(0.08, pole_h, 0.08)))
	var pole := MultiMeshInstance3D.new()
	pole.multimesh = pole_data
	pole.material_override = _flag_pole_mat()
	seg.add_child(pole)
	# 旗帜布
	var cloth_w := 1.2
	var cloth_h := 0.8
	var cloth_data := MultiMesh.new()
	cloth_data.transform_format = MultiMesh.TRANSFORM_3D
	cloth_data.mesh = _unit_mesh("box")
	cloth_data.instance_count = 1
	cloth_data.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(px + side * cloth_w / 2.0, y_off + pole_h - cloth_h / 2.0, 0.0)).scaled(Vector3(cloth_w, cloth_h, 0.05)))
	var cloth := MultiMeshInstance3D.new()
	cloth.multimesh = cloth_data
	cloth.material_override = _flag_cloth_mat()
	seg.add_child(cloth)

## ------------------------------------------------------------------
## 中景大地标：每图 2 种体量大、辨识度高的地标，作为中景层跟随玩家。
## ------------------------------------------------------------------
func _build_mid_landmarks(world_root: Node3D) -> void:
	var kinds: Array[String] = []
	match map_id:
		"snow":
			kinds = ["ice_tower", "stele", "ice_arch"]
		"volcano":
			kinds = ["volcano", "monolith", "lava_fall"]
		"space":
			kinds = ["ring_station", "obelisk", "moon_gate"]
		_:
			kinds = ["windmill", "hut", "oak"]
	for k in kinds:
		var node := _make_landmark(k)
		world_root.add_child(node)
		var side: float = -1.0 if randf() < 0.5 else 1.0
		_bg_nodes.append({
			"node": node,
			"side": side * randf_range(40.0, 75.0),
			"ahead": randf_range(110.0, 175.0),
			"height": 0.0,
			"parallax": 0.5,
			"drift": randf_range(0.0, 100.0),
			"range": 240.0,
		})

## 构建一个中景地标（底座位于 y=0）。
func _make_landmark(kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "landmark_" + kind
	match kind:
		"windmill":
			var tower := CylinderMesh.new()
			tower.top_radius = 1.4
			tower.bottom_radius = 2.2
			tower.height = 14.0
			root.add_child(_part(tower, Color(0.62, 0.48, 0.32), Vector3(0.0, 7.0, 0.0)))
			var cap := CylinderMesh.new()
			cap.top_radius = 0.0
			cap.bottom_radius = 2.6
			cap.height = 3.0
			root.add_child(_part(cap, Color(0.45, 0.32, 0.22), Vector3(0.0, 15.5, 0.0)))
			var blades := Node3D.new()
			blades.position = Vector3(0.0, 13.5, -2.4)
			var blade_col := Color(0.88, 0.84, 0.74)
			for b in 4:
				var bar := BoxMesh.new()
				bar.size = Vector3(0.5, 7.0, 0.2)
				var mi := _part(bar, blade_col, Vector3(0.0, 0.0, 0.0))
				mi.rotation.z = float(b) * PI / 2.0
				mi.position = Vector3(cos(float(b) * PI / 2.0) * 3.5, sin(float(b) * PI / 2.0) * 3.5, 0.0)
				blades.add_child(mi)
			root.add_child(blades)
			_animated.append({"node": blades, "speed": 0.6})
		"hut":
			var body := BoxMesh.new()
			body.size = Vector3(9.0, 6.0, 8.0)
			root.add_child(_part(body, Color(0.55, 0.42, 0.28), Vector3(0.0, 3.0, 0.0)))
			var roof := CylinderMesh.new()
			roof.top_radius = 0.0
			roof.bottom_radius = 7.0
			roof.height = 5.0
			root.add_child(_part(roof, Color(0.40, 0.26, 0.18), Vector3(0.0, 8.5, 0.0)))
			var lantern := SphereMesh.new()
			lantern.radius = 0.8
			lantern.height = 1.6
			root.add_child(_part(lantern, Color(1.0, 0.4, 0.2), Vector3(0.0, 5.5, -4.6), true))
		"ice_tower":
			for i in 4:
				var b := BoxMesh.new()
				b.size = Vector3(6.0 - i, 4.0, 6.0 - i)
				root.add_child(_part(b, Color(0.72, 0.87, 1.0), Vector3(0.0, 2.0 + float(i) * 4.0, 0.0), i == 3))
		"stele":
			var b := BoxMesh.new()
			b.size = Vector3(3.5, 12.0, 1.2)
			root.add_child(_part(b, Color(0.55, 0.60, 0.68), Vector3(0.0, 6.0, 0.0)))
			var stripe := BoxMesh.new()
			stripe.size = Vector3(1.6, 9.0, 0.2)
			root.add_child(_part(stripe, Color(0.50, 0.85, 1.0), Vector3(0.0, 6.0, 0.7), true))
		"volcano":
			var c := CylinderMesh.new()
			c.top_radius = 6.0
			c.bottom_radius = 26.0
			c.height = 30.0
			root.add_child(_part(c, Color(0.18, 0.12, 0.10), Vector3(0.0, 15.0, 0.0)))
			var top := CylinderMesh.new()
			top.top_radius = 0.0
			top.bottom_radius = 6.5
			top.height = 1.5
			root.add_child(_part(top, Color(1.0, 0.45, 0.1), Vector3(0.0, 30.5, 0.0), true))
		"monolith":
			var b := BoxMesh.new()
			b.size = Vector3(4.0, 16.0, 3.0)
			root.add_child(_part(b, Color(0.07, 0.06, 0.08), Vector3(0.0, 8.0, 0.0)))
			var s := BoxMesh.new()
			s.size = Vector3(0.4, 14.0, 0.2)
			root.add_child(_part(s, Color(1.0, 0.5, 0.15), Vector3(1.4, 8.0, 1.6), true))
		"ring_station":
			var ring := TorusMesh.new()
			ring.inner_radius = 16.0
			ring.outer_radius = 20.0
			var rmi := _part(ring, Color(0.50, 0.55, 0.65), Vector3(0.0, 22.0, 0.0))
			root.add_child(rmi)
			var hub := SphereMesh.new()
			hub.radius = 5.0
			hub.height = 10.0
			root.add_child(_part(hub, Color(0.35, 0.40, 0.50), Vector3(0.0, 22.0, 0.0)))
			_animated.append({"node": rmi, "speed": 0.3})
		"obelisk":
			var b := BoxMesh.new()
			b.size = Vector3(5.0, 22.0, 5.0)
			root.add_child(_part(b, Color(0.12, 0.12, 0.18), Vector3(0.0, 11.0, 0.0)))
			var s := BoxMesh.new()
			s.size = Vector3(0.5, 20.0, 0.5)
			root.add_child(_part(s, Color(0.40, 0.80, 1.0), Vector3(2.6, 11.0, 2.6), true))
		"oak":
			# 草原地标：一棵三冠大橡树（树干 + 树根裙摆 + 三层树冠），
			# 体量比路边树大一个量级，远处一眼就能认出是「聚落方向」。
			var trunk := CylinderMesh.new()
			trunk.top_radius = 1.2
			trunk.bottom_radius = 2.4
			trunk.height = 12.0
			root.add_child(_part(trunk, Color(0.40, 0.27, 0.16), Vector3(0.0, 6.0, 0.0)))
			var skirt := CylinderMesh.new()
			skirt.top_radius = 2.4
			skirt.bottom_radius = 4.6
			skirt.height = 2.4
			root.add_child(_part(skirt, Color(0.33, 0.22, 0.13), Vector3(0.0, 1.2, 0.0)))
			for i in 3:
				var canopy := SphereMesh.new()
				var cr: float = 7.5 - float(i) * 1.6
				canopy.radius = cr
				canopy.height = cr * 1.7
				root.add_child(_part(canopy,
					Color(0.26, 0.55, 0.24) if i != 1 else Color(0.33, 0.66, 0.28),
					Vector3(float(i - 1) * 2.6, 14.0 + float(i) * 3.2, 0.0)))
		"ice_arch":
			# 冰雪地标：冰拱门（两根厚冰柱 + 半圆拱由 7 段方块拼成）。
			for sx: float in [-1.0, 1.0]:
				var pillar := BoxMesh.new()
				pillar.size = Vector3(4.0, 26.0, 4.0)
				root.add_child(_part(pillar, Color(0.70, 0.86, 1.0), Vector3(sx * 11.0, 13.0, 0.0)))
			for k in 7:
				var a: float = PI * (float(k) + 0.5) / 7.0
				var seg := BoxMesh.new()
				seg.size = Vector3(3.4, 3.4, 4.2)
				root.add_child(_part(seg, Color(0.80, 0.93, 1.0),
					Vector3(-cos(a) * 11.0, 26.0 + sin(a) * 9.0, 0.0), k % 2 == 0))
		"lava_fall":
			# 熔岩地标：黑色崖壁 + 顺崖而下的一道发光熔岩瀑布。
			var wall := BoxMesh.new()
			wall.size = Vector3(18.0, 24.0, 3.0)
			root.add_child(_part(wall, Color(0.09, 0.07, 0.08), Vector3(0.0, 12.0, 0.0)))
			for k in 6:
				var band := BoxMesh.new()
				band.size = Vector3(3.0 + float(k % 2) * 0.8, 3.6, 0.6)
				root.add_child(_part(band, Color(1.0, 0.45, 0.10),
					Vector3(-1.5 + float(k % 3) * 1.4, 22.0 - float(k) * 3.4, 1.9), true))
		"moon_gate":
			# 星际地标：星门（大环 + 内部月亮球 + 四根支撑光柱）。
			var gate_ring := TorusMesh.new()
			gate_ring.inner_radius = 9.0
			gate_ring.outer_radius = 11.5
			root.add_child(_part(gate_ring, Color(0.42, 0.36, 0.62), Vector3(0.0, 16.0, 0.0)))
			var moon := SphereMesh.new()
			moon.radius = 8.6
			moon.height = 17.2
			root.add_child(_part(moon, Color(0.86, 0.88, 1.0), Vector3(0.0, 16.0, 0.0), true))
			for k in 4:
				var a2: float = PI * 0.5 * float(k) + PI * 0.25
				var spoke := BoxMesh.new()
				spoke.size = Vector3(0.7, 6.0, 0.7)
				root.add_child(_part(spoke, Color(0.55, 0.45, 0.95),
					Vector3(cos(a2) * 11.0, 16.0 + sin(a2) * 11.0, 0.0), true))
		_:
			var b := BoxMesh.new()
			b.size = Vector3(3.0, 12.0, 3.0)
			root.add_child(_part(b, Color(0.2, 0.2, 0.2), Vector3(0.0, 6.0, 0.0)))
	return root

## 创建一个网格实例（共享材质缓存，避免每物件新建材质）。
func _part(mesh: Mesh, col: Color, pos: Vector3, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _nm(col, emissive)
	return mi

func _nm(col: Color, emissive: bool) -> StandardMaterial3D:
	var key := "%s_%s" % [col.to_html(), str(emissive)]
	if _near_mat_cache.has(key):
		return _near_mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.85
	if emissive:
		m.emission = col
		m.emission_energy = 0.9
	_near_mat_cache[key] = m
	return m

## ------------------------------------------------------------------
## 环境粒子：落叶/雪花/火星/星尘，单 draw call。
## 使用 CPUParticles3D（CPU 计算），对 headless/无 GPU 环境更友好，
## 且与 GPUParticles3D 视觉效果基本一致，120 颗粒子性能开销可忽略。
## ------------------------------------------------------------------
func _build_particles(parent: Node3D) -> void:
	var ps := CPUParticles3D.new()
	ps.amount = DecorConfig.particle_count()
	ps.lifetime = 4.0
	ps.preprocess = 2.0
	ps.local_coords = false
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	ps.emission_box_extents = Vector3(42.0, 22.0, 42.0)
	ps.direction = Vector3(0, -1, 0)
	ps.spread = 35.0
	ps.gravity = Vector3(0, -2.0, 0)
	ps.initial_velocity_min = 0.4
	ps.initial_velocity_max = 1.6
	var col: Color = _particle_color()
	ps.color = col
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	ps.mesh = sm
	var pmat := StandardMaterial3D.new()
	# 关键：albedo_color 直接用粒子颜色，而不是纯白色乘出来的白块。
	# 同时所有地图都加 alpha 透明（之前只有 snow 加了，导致非雪地图的粒子像实心块）。
	pmat.albedo_color = col
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if map_id == "snow":
		# 雪花更柔、无发光
		pmat.emission = Color.WHITE
		pmat.emission_energy = 0.0
	elif map_id == "volcano":
		# 熔岩地图：粒子改成灰色火山灰，略带橙红边缘发光
		pmat.albedo_color = Color(0.42, 0.38, 0.36, 1.0)
		pmat.emission = Color(1.0, 0.35, 0.1)
		pmat.emission_energy = 0.45
	elif map_id == "space":
		# 星际：星尘/碎片，淡蓝发光
		pmat.albedo_color = Color(0.55, 0.70, 0.95, 1.0)
		pmat.emission = Color(0.4, 0.6, 1.0)
		pmat.emission_energy = 0.8
	else:
		# 草原：花粉/轻尘，淡绿柔和
		pmat.emission = col
		pmat.emission_energy = 0.25
	ps.material_override = pmat
	parent.add_child(ps)
	_particles = ps

func _particle_color() -> Color:
	match map_id:
		"grass":
			return Color(0.62, 0.80, 0.42)
		"snow":
			return Color(0.95, 0.98, 1.0)
		"volcano":
			return Color(1.0, 0.50, 0.20)
		"space":
			return Color(0.72, 0.82, 1.0)
	return Color(1, 1, 1)

## ------------------------------------------------------------------
## 共享资源（网格 + 材质）。
## ------------------------------------------------------------------
static func _unit_mesh(kind: String) -> Mesh:
	if _mesh_cache.has(kind):
		return _mesh_cache[kind]
	var m: Mesh
	match kind:
		"cyl":
			var c := CylinderMesh.new()
			c.height = 1.0
			c.top_radius = 1.0
			c.bottom_radius = 1.0
			m = c
		"sphere":
			var s := SphereMesh.new()
			s.radius = 1.0
			s.height = 2.0
			m = s
		"cone":
			var k := CylinderMesh.new()
			k.height = 1.0
			k.top_radius = 0.0
			k.bottom_radius = 1.0
			m = k
		"box":
			var b := BoxMesh.new()
			b.size = Vector3.ONE
			m = b
		_:
			var fb := BoxMesh.new()
			fb.size = Vector3.ONE
			m = fb
	_mesh_cache[kind] = m
	return m

func _get_material(mat_key: String) -> Material:
	var cache_key: String = map_id + ":" + mat_key
	if _mat_cache.has(cache_key):
		return _mat_cache[cache_key]
	var defs: Dictionary = _mat_defs()
	var m := StandardMaterial3D.new()
	if defs.has(mat_key):
		var def: Array = defs[mat_key]
		var albedo: Color = def[0]
		var emis: Color = def[1]
		var emis_e: float = def[2]
		var transparent: bool = def[3]
		m.albedo_color = albedo
		m.albedo_texture = DecorConfig.noise_texture()
		# 第 5 个元素为外部表面贴图基名（不含扩展名）；命中则替换程序化噪点。
		if def.size() >= 5 and str(def[4]) != "":
			var tex := DecorConfig.get_texture_any("res://assets/images/textures/" + str(def[4]))
			if tex != null:
				m.albedo_texture = tex
				m.uv1_scale = Vector3(2.0, 2.0, 2.0)
		m.roughness = 0.85
		if emis != Color(0, 0, 0):
			m.emission = emis
			m.emission_energy = emis_e
		if transparent:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	else:
		m.albedo_color = Color(0.4, 0.4, 0.4)
		m.roughness = 0.8
	_mat_cache[cache_key] = m
	return m

func _mat_defs() -> Dictionary:
	# 每项：[albedo, emission, emission_energy, transparent, 外部贴图基名(可空)]
	match map_id:
		"grass":
			return {
				"trunk": [Color(0.42, 0.28, 0.16), Color(0, 0, 0), 0.0, false, "bark"],
				"foliage": [Color(0.30, 0.60, 0.26), Color(0, 0, 0), 0.0, false, "grass_clump"],
				"foliage_light": [Color(0.42, 0.72, 0.32), Color(0, 0, 0), 0.0, false, "grass_clump"],
				"rock": [Color(0.42, 0.40, 0.36), Color(0, 0, 0), 0.0, false, "rock"],
				"bush": [Color(0.34, 0.52, 0.28), Color(0, 0, 0), 0.0, false, "grass_clump"],
			}
		"snow":
			return {
				"trunk": [Color(0.32, 0.24, 0.16), Color(0, 0, 0), 0.0, false, "bark"],
				"pine_needles": [Color(0.16, 0.30, 0.20), Color(0, 0, 0), 0.0, false, "grass_clump"],
				"snow_cap": [Color(0.94, 0.98, 1.0), Color(0, 0, 0), 0.0, false, "track_snow"],
				"ice": [Color(0.72, 0.90, 1.0), Color(0.5, 0.8, 1.0), 0.25, true, "ice"],
				"snow_mound": [Color(0.92, 0.96, 1.0), Color(0, 0, 0), 0.0, false, "track_snow"],
			}
		"volcano":
			return {
				"lava_rock": [Color(0.18, 0.10, 0.08), Color(1.0, 0.42, 0.12), 0.55, false, "lava_rock"],
				"lava_glow": [Color(1.0, 0.45, 0.10), Color(1.0, 0.35, 0.05), 1.3, false, ""],
				"obsidian": [Color(0.07, 0.06, 0.08), Color(0, 0, 0), 0.0, false, "obsidian"],
				"lava_pillar": [Color(0.28, 0.11, 0.07), Color(1.0, 0.55, 0.15), 0.9, false, "lava_rock"],
			}
		"space":
			return {
				"trunk": [Color(0.22, 0.18, 0.30), Color(0, 0, 0), 0.0, false, "metal_panel"],
				"crystal": [Color(0.52, 0.28, 0.82), Color(0.65, 0.35, 1.0), 0.75, false, "ice"],
				"crystal_dim": [Color(0.40, 0.22, 0.62), Color(0.45, 0.25, 0.85), 0.45, false, "ice"],
				"alien_flower": [Color(0.28, 0.82, 0.72), Color(0.2, 0.6, 0.5), 0.4, false, ""],
				"asteroid": [Color(0.24, 0.22, 0.30), Color(0, 0, 0), 0.0, false, "rock"],
			}
	return {}

## ------------------------------------------------------------------
## 近景小品：跑道外侧 12~30m 的小体量主题点缀（随段回收）。
## ------------------------------------------------------------------
func _add_near_props(seg: Node3D, y_off: float) -> void:
	if randf() > DecorConfig.landmark_near_chance():
		return
	var n := randi_range(1, DecorConfig.landmark_max_near_per_seg())
	for i in n:
		var kind := _pick_near_kind()
		if kind == "":
			continue
		var side: float = -1.0 if randf() < 0.5 else 1.0
		var x: float = side * (TrackConfig.TRACK_WIDTH / 2.0 + randf_range(4.0, 14.0))
		var z: float = randf_range(-TrackConfig.SEG_LEN / 2.0 + 2.0, TrackConfig.SEG_LEN / 2.0 - 2.0)
		var node := _make_near_prop(kind)
		node.position = Vector3(x, y_off, z)
		node.rotation.y = randf() * TAU
		seg.add_child(node)

func _pick_near_kind() -> String:
	match map_id:
		"grass":
			return ["flower", "old_pine", "stone_circle"][randi_range(0, 2)]
		"snow":
			return ["snow_pine", "ice_arch", "banner"][randi_range(0, 2)]
		"volcano":
			return ["obsidian_cluster", "lava_pool", "dead_tree"][randi_range(0, 2)]
		"space":
			return ["debris", "holo_tower", "asteroid"][randi_range(0, 2)]
	return ""

func _make_near_prop(kind: String) -> Node3D:
	var root := Node3D.new()
	match kind:
		"flower":
			for f in 5:
				var stem := CylinderMesh.new()
				stem.top_radius = 0.05
				stem.bottom_radius = 0.05
				stem.height = 1.0
				var ox := randf_range(-1.0, 1.0)
				var oz := randf_range(-1.0, 1.0)
				root.add_child(_part(stem, Color(0.30, 0.55, 0.24), Vector3(ox, 0.5, oz)))
				var bloom := SphereMesh.new()
				bloom.radius = 0.22
				bloom.height = 0.44
				var cols := [Color(0.95, 0.55, 0.75), Color(1.0, 0.85, 0.35), Color(0.65, 0.80, 1.0)]
				var bc: Color = cols[f % cols.size()]
				root.add_child(_part(bloom, bc, Vector3(ox, 1.05, oz), true))
		"old_pine":
			var trunk := CylinderMesh.new()
			trunk.top_radius = 0.18
			trunk.bottom_radius = 0.28
			trunk.height = 3.0
			root.add_child(_part(trunk, Color(0.33, 0.22, 0.13), Vector3(0.0, 1.5, 0.0)))
			for i in 3:
				var cone := CylinderMesh.new()
				cone.top_radius = 0.0
				cone.bottom_radius = 1.8 - float(i) * 0.4
				cone.height = 1.6
				root.add_child(_part(cone, Color(0.24, 0.48, 0.24), Vector3(0.0, 2.6 + float(i) * 1.1, 0.0)))
		"stone_circle":
			for i in 4:
				var ang := float(i) / 4.0 * TAU
				var rock := SphereMesh.new()
				rock.radius = 0.6
				rock.height = 1.0
				root.add_child(_part(rock, Color(0.52, 0.52, 0.56), Vector3(cos(ang) * 1.6, 0.4, sin(ang) * 1.6)))
			var core := SphereMesh.new()
			core.radius = 0.35
			core.height = 0.7
			root.add_child(_part(core, Color(0.6, 1.0, 0.7), Vector3(0.0, 0.5, 0.0), true))
		"snow_pine":
			var trunk := CylinderMesh.new()
			trunk.top_radius = 0.16
			trunk.bottom_radius = 0.24
			trunk.height = 2.6
			root.add_child(_part(trunk, Color(0.30, 0.24, 0.18), Vector3(0.0, 1.3, 0.0)))
			for i in 3:
				var cone := CylinderMesh.new()
				cone.top_radius = 0.0
				cone.bottom_radius = 1.7 - float(i) * 0.4
				cone.height = 1.5
				root.add_child(_part(cone, Color(0.88, 0.94, 1.0), Vector3(0.0, 2.4 + float(i) * 1.0, 0.0), true))
		"ice_arch":
			for sx: float in [-1.0, 1.0]:
				var post := BoxMesh.new()
				post.size = Vector3(0.5, 4.0, 0.5)
				root.add_child(_part(post, Color(0.70, 0.88, 1.0), Vector3(sx * 1.6, 2.0, 0.0), true))
			var beam := BoxMesh.new()
			beam.size = Vector3(3.8, 0.6, 0.6)
			root.add_child(_part(beam, Color(0.70, 0.88, 1.0), Vector3(0.0, 4.1, 0.0), true))
		"banner":
			var pole := CylinderMesh.new()
			pole.top_radius = 0.06
			pole.bottom_radius = 0.06
			pole.height = 4.5
			root.add_child(_part(pole, Color(0.30, 0.24, 0.18), Vector3(0.0, 2.25, 0.0)))
			var cloth := BoxMesh.new()
			cloth.size = Vector3(1.4, 2.2, 0.06)
			root.add_child(_part(cloth, accent, Vector3(0.75, 3.2, 0.0)))
		"obsidian_cluster":
			for i in 3:
				var spike := CylinderMesh.new()
				spike.top_radius = 0.0
				spike.bottom_radius = 0.5
				spike.height = randf_range(2.0, 3.5)
				root.add_child(_part(spike, Color(0.09, 0.08, 0.10), Vector3(randf_range(-0.8, 0.8), 1.0, randf_range(-0.8, 0.8))))
		"lava_pool":
			var pool := SphereMesh.new()
			pool.radius = 1.6
			pool.height = 0.5
			root.add_child(_part(pool, Color(1.0, 0.45, 0.12), Vector3(0.0, 0.1, 0.0), true))
		"dead_tree":
			var trunk := CylinderMesh.new()
			trunk.top_radius = 0.10
			trunk.bottom_radius = 0.22
			trunk.height = 3.2
			root.add_child(_part(trunk, Color(0.10, 0.09, 0.08), Vector3(0.0, 1.6, 0.0)))
			for i in 3:
				var branch := CylinderMesh.new()
				branch.top_radius = 0.0
				branch.bottom_radius = 0.12
				branch.height = 1.4
				var bi := _part(branch, Color(0.10, 0.09, 0.08), Vector3(0.0, 2.6 + float(i) * 0.4, 0.0))
				bi.rotation.z = 0.7 if i % 2 == 0 else -0.7
				root.add_child(bi)
		"debris":
			for i in 2:
				var b := BoxMesh.new()
				b.size = Vector3(randf_range(1.0, 2.0), randf_range(0.5, 1.0), randf_range(1.0, 2.0))
				var mi := _part(b, Color(0.42, 0.46, 0.54), Vector3(randf_range(-1.0, 1.0), randf_range(0.5, 1.5), randf_range(-1.0, 1.0)))
				mi.rotation = Vector3(randf(), randf(), randf())
				root.add_child(mi)
		"holo_tower":
			var pillar := CylinderMesh.new()
			pillar.top_radius = 0.4
			pillar.bottom_radius = 0.6
			pillar.height = 3.0
			root.add_child(_part(pillar, Color(0.20, 0.22, 0.30), Vector3(0.0, 1.5, 0.0)))
			var ring := TorusMesh.new()
			ring.inner_radius = 0.6
			ring.outer_radius = 1.0
			root.add_child(_part(ring, accent, Vector3(0.0, 3.2, 0.0), true))
		"asteroid":
			var s := SphereMesh.new()
			s.radius = 1.2
			s.height = 1.8
			root.add_child(_part(s, Color(0.26, 0.24, 0.32), Vector3(0.0, 0.9, 0.0)))
	return root

## ------------------------------------------------------------------
## 精灵贴片草丛：Sprite3D（始终朝向相机），用抠图后的透明贴片做精致点缀。
## 贴片缺失的段直接跳过，不影响其它装饰。
## ------------------------------------------------------------------
func _add_sprite_tufts(seg: Node3D, y_off: float) -> void:
	if not DecorConfig.sprites_enabled():
		return
	var names: Array = _sprite_names_for_map()
	if names.is_empty():
		return
	if randf() > DecorConfig.sprite_chance():
		return
	var n := randi_range(1, DecorConfig.sprite_max_per_seg())
	for i in n:
		var base: String = "res://assets/images/sprites/" + str(names[randi() % names.size()])
		var tex := DecorConfig.sprite_texture(base)
		if tex == null:
			return
		var s := Sprite3D.new()
		s.texture = tex
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		var sc := randf_range(0.9, 1.9)
		s.pixel_size = 0.0062 * sc
		var side: float = -1.0 if randf() < 0.5 else 1.0
		var x: float = side * (TrackConfig.TRACK_WIDTH / 2.0 + randf_range(3.0, 15.0))
		var z: float = randf_range(-TrackConfig.SEG_LEN / 2.0 + 1.5, TrackConfig.SEG_LEN / 2.0 - 1.5)
		# 贴片底部贴地：像素高约 max_side，按 pixel_size 估算半高做抬升。
		s.position = Vector3(x, y_off + 0.85 * sc, z)
		s.modulate = Color(1.0, 1.0, 1.0, randf_range(0.88, 1.0))
		seg.add_child(s)

func _sprite_names_for_map() -> Array:
	match map_id:
		"grass":
			return ["grass_tuft", "wildflower_cluster", "mushroom", "fern"]
		"snow":
			return ["snow_grass", "frozen_bush", "ice_crystal_shard"]
		"volcano":
			return ["ash_grass", "glowing_mushroom", "bone_pile"]
		"space":
			return ["alien_fern", "glowing_spore_plant"]
	return []
