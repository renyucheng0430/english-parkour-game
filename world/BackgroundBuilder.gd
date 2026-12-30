class_name BackgroundBuilder
extends RefCounted

## 背景生成器：把 BackgroundTheme 的环带数据变成「环绕玩家的圆柱背景层」。
##
## 为什么用圆柱环带，而不是旧版的一堆远景剪影节点：
##   * 360° 覆盖：21:9 / 32:9 / 竖屏都不会在左右边缘露出空白；
##   * 无缝循环：贴图沿 uv.x 整数重复，绕一整圈接缝对齐，没有「一圈跑完突然跳一张图」的跳变；
##   * 稳定开销：每层 1 个 MeshInstance3D（64 段），整张地图的远景 draw call 固定，
##     与跑酷距离无关；低配可用 DecorConfig.bg_quality() 直接砍层（画质档位见 world/DecorConfig.gd）。
##
## 纯视觉约束：只生成 MeshInstance3D，无任何 CollisionShape3D，不参与玩法与碰撞。

## 环带：{ node, spin, angle }。
var _bands: Array[Dictionary] = []
## 星球等球体背景：{ node, dist, angle, height }。
var _orbiters: Array[Dictionary] = []
var _map_id: String = "grass"
var _fog: Color = Color(0.8, 0.9, 0.82)
var _sky_bottom: Color = Color(0.82, 0.95, 0.82)
## 上一帧玩家水平位置：用位移增量驱动环带自旋（视差）。
var _last_pos: Vector3 = Vector3.ZERO
var _has_last: bool = false

func _init(p_map_id: String, p_fog: Color, p_sky_bottom: Color) -> void:
	_map_id = p_map_id
	_fog = p_fog
	_sky_bottom = p_sky_bottom

## 一次性构建全部背景层，挂在跑道根节点下（不随段回收）。
func setup(world_root: Node3D) -> void:
	if not DecorConfig.BG_ENABLED:
		return
	var quality: float = clampf(DecorConfig.bg_quality(), 0.3, 1.0)
	for band in BackgroundTheme.bands(_map_id, _fog, _sky_bottom):
		# 低配：先裁 optional 层；再降到 0.6 以下时裁掉最内侧那层（半径最小的山脊）
		if bool(band.get("optional", false)) and quality < 0.85:
			continue
		if quality < 0.6 and float(band["radius"]) < 200.0:
			continue
		var node := _make_band(band)
		if node == null:
			continue
		world_root.add_child(node)
		_bands.append({
			"node": node,
			"spin": float(band["spin"]),
			"angle": randf() * TAU,
		})
	# 天空元素（云带 / 极光 / 星云 / 岩浆辉光）：一圈朝相机的软边贴片，无上下硬边
	for quad in BackgroundTheme.sky_quads(_map_id):
		if bool(quad.get("optional", false)) and quality < 0.85:
			continue
		var group := _make_quad_ring(quad)
		if group == null:
			continue
		world_root.add_child(group)
		_bands.append({
			"node": group,
			"spin": float(quad["spin"]),
			"angle": randf() * TAU,
		})
	for orb in BackgroundTheme.orbiters(_map_id):
		var node := _make_orbiter(orb)
		if node == null:
			continue
		world_root.add_child(node)
		_orbiters.append({
			"node": node,
			"dist": float(orb["dist"]),
			"angle": deg_to_rad(float(orb["angle"])),
			"height": float(orb["height"]),
		})

## 每帧跟随：环带水平吸在玩家脚下并缓慢自旋做视差，星球按赛道切线固定方位摆放。
func update(player_pos: Vector3, tangent: Vector3) -> void:
	var t: Vector3 = tangent
	if t.length() < 0.001:
		t = Vector3(0.0, 0.0, -1.0)
	else:
		t = t.normalized()
	var base := Vector3(player_pos.x, 0.0, player_pos.z)
	var moved := 0.0
	if _has_last:
		moved = Vector2(player_pos.x - _last_pos.x, player_pos.z - _last_pos.z).length()
	_last_pos = player_pos
	_has_last = true
	for b in _bands:
		var node: Node3D = b["node"]
		if not is_instance_valid(node):
			continue
		node.position = Vector3(base.x, node.position.y, base.z)
		# 环带绕玩家缓慢自旋 = 远景视差：走 100 米，远山只挪一点，近山挪得多一些
		b["angle"] = float(b["angle"]) + float(b["spin"]) * moved
		node.rotation.y = float(b["angle"])
	for o in _orbiters:
		var node: Node3D = o["node"]
		if not is_instance_valid(node):
			continue
		var dir := t.rotated(Vector3.UP, float(o["angle"]))
		node.position = base + dir * float(o["dist"]) + Vector3.UP * float(o["height"])

## 单个环带：开口圆柱 + unshaded 材质（关雾、双面、贴图横向整数重复）。
func _make_band(band: Dictionary) -> MeshInstance3D:
	# 贴图路径带扩展名，直接按张取；缺失则该层静默跳过，不阻塞其余背景
	var tex := DecorConfig.get_texture(str(band["tex"]))
	if tex == null:
		return null
	var radius := float(band["radius"])
	var height := float(band["height"])
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = DecorConfig.bg_radial_segments()
	mesh.rings = 1
	mesh.cap_top = false
	mesh.cap_bottom = false
	var mi := MeshInstance3D.new()
	mi.name = "bg_band"
	mi.mesh = mesh
	mi.position = Vector3(0.0, float(band["bottom"]) + height * 0.5, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = band["tint"]
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.texture_repeat = true
	mat.uv1_scale = Vector3(float(maxi(1, int(band["repeat"]))), 1.0, 1.0)
	# 横向随机偏移：同一贴图多层叠用时打散「同一图案」的观感
	mat.uv1_offset = Vector3(randf(), 0.0, 0.0)
	mat.roughness = 1.0
	if bool(band["additive"]):
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.disable_receive_shadows = true
	mi.material_override = mat
	return mi

## 天空元素环：把同一张软边贴图摆成一圈，相邻重叠，形成连续的云带/极光带。
## 用 MultiMesh 合批（整层 1 个 draw call），贴片一律朝相机（BILLBOARD_FIXED_Y），
## 因此既没有圆柱上下缘的硬边，也不会因为贴片数量多而抬高 draw call。
func _make_quad_ring(quad: Dictionary) -> Node3D:
	var tex := DecorConfig.get_texture(str(quad["tex"]))
	if tex == null:
		return null
	var count := maxi(3, int(quad["quads"]))
	var radius := float(quad["radius"])
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = quad["tint"]
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.disable_receive_shadows = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	if bool(quad["additive"]):
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var mesh := QuadMesh.new()
	mesh.size = Vector2(float(quad["w"]), float(quad["h"]))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	for i in count:
		# 均匀摆一圈并做随机错位，避免贴片连成一条直线
		var ang := TAU * float(i) / float(count) + randf_range(-0.12, 0.12)
		var rr := radius * randf_range(0.92, 1.10)
		var pos := Vector3(cos(ang) * rr,
				float(quad["height"]) + randf_range(-8.0, 8.0),
				sin(ang) * rr)
		var s := randf_range(0.82, 1.18)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(s, s, s)), pos))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "bg_sky_layer"
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi

## 远处星球（仅星际）：球体 + 可选光环，纯色 unshaded，关雾保证在星云里可见。
func _make_orbiter(orb: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "bg_planet"
	var radius := float(orb["radius"])
	var col: Color = orb["color"]
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	var mi := MeshInstance3D.new()
	mi.mesh = sphere
	mi.material_override = _orbiter_mat(col)
	root.add_child(mi)
	if bool(orb.get("ring", false)):
		var torus := TorusMesh.new()
		torus.inner_radius = radius * 1.35
		torus.outer_radius = radius * 1.85
		var ring := MeshInstance3D.new()
		ring.mesh = torus
		ring.rotation = Vector3(deg_to_rad(74.0), 0.0, deg_to_rad(18.0))
		ring.material_override = _orbiter_mat(Color(col.r * 1.2, col.g * 1.1, col.b * 1.3, 0.55), true)
		root.add_child(ring)
	return root

func _orbiter_mat(col: Color, transparent: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.disable_fog = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if transparent:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat
