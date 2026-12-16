class_name ParkStoryDecor
extends Node3D

## 平台跳跃「三段叙事」装饰层（纯视觉，无任何碰撞 / 触发区）。
## 由 main/PlatformGame.gd 创建并 setup(平台中心数组, player)。
##
## 叙事分组：
##   第 1 段（平台 0-15）  云海乐园 / 蓝天彩虹 / 过山车 / 摩天轮 / 金色光斑
##   第 2 段（平台 16-31） 霓虹心跳 / 长坡烟花 / 星光 / 少年炽热目光
##   第 3 段（平台 32-47） 孤单星球 + 星河尘埃 / 并肩看辽阔世界 / 未来新页
##
## 设计红线：不新增 CollisionShape3D / Area3D；不改变平台中心 / 尺寸 / 闸门距离 /
## 坠落复活 / 进度计分；全部用 MultiMesh 与共享材质合批；动画只在 _process 中做，
## _headless 下不触碰音频 / 显示服务，绝不报错。

var _time: float = 0.0
var _player: Node3D = null
var _centers: Array[Vector3] = []

var _ferris: Node3D = null
var _stardust_pivot: Node3D = null
var _planet: Node3D = null
var _planet_base_y: float = 0.0
var _future_page: Node3D = null
var _future_mat: StandardMaterial3D = null
## 5 个闸门霓虹环的专属发光材质（按时间脉动）。
var _heart_mats: Array[StandardMaterial3D] = []
## 烟花组：{"node": Node3D, "phase": float}
var _fireworks: Array[Dictionary] = []

## 白底顶点色 MultiMesh 材质（全装饰共享 1 份，instance_color 直接上色）。
static var _mm_mat: StandardMaterial3D = null


func setup(centers: Array[Vector3], player: Node3D) -> void:
	_centers = centers.duplicate()
	_player = player
	if _centers.is_empty():
		return
	_build_cloud_sea()
	_build_coaster()
	_build_ferris_wheel()
	_build_heart_rings()
	_build_fireworks()
	_build_planet_galaxy()
	_build_future_page()


# ---- 工具 ----

func _stage_col(i: int) -> Color:
	return PartyTheme.platform_stage_color(i)


## 按 0→1 的路线比例取平台中心之间的插值点，避免装饰只贴在整数平台上。
func _center_at_t(t: float) -> Vector3:
	if _centers.size() == 1:
		return _centers[0]
	var f: float = clampf(t, 0.0, 1.0) * float(_centers.size() - 1)
	var i0: int = int(f)
	var i1: int = mini(i0 + 1, _centers.size() - 1)
	return _centers[i0].lerp(_centers[i1], f - float(i0))


static func _multi_mat() -> StandardMaterial3D:
	if _mm_mat == null:
		var m := PartyTheme.candy(Color.WHITE, 0.10).duplicate() as StandardMaterial3D
		m.vertex_color_use_as_albedo = true
		_mm_mat = m
	return _mm_mat


static func _color_mm(mesh: Mesh, xforms: Array[Transform3D], cols: Array[Color]) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _multi_mat()
	return mmi


# ---- 1) 云海：平台下方多层奶白 / 粉色低模云团（纯视觉，不妨碍坠落反馈） ----

func _build_cloud_sea() -> void:
	var puff := SphereMesh.new()
	puff.radius = 1.0
	puff.height = 1.0
	puff.radial_segments = 6
	puff.rings = 3
	var xforms: Array[Transform3D] = []
	var cols: Array[Color] = []
	var n: int = 150
	for k in range(n):
		var t: float = float(k) / float(n - 1)
		var c: Vector3 = _center_at_t(t)
		var layer: int = k % 3
		var ang: float = float(k) * 2.39996323  # 黄金角，分布更均匀
		var rad: float = 14.0 + float(layer) * 10.0 + sin(float(k) * 0.7) * 4.0
		var p := Vector3(
			c.x + cos(ang) * rad,
			c.y - 7.0 - float(layer) * 3.0 + sin(float(k) * 0.5) * 1.5,
			c.z + sin(ang) * rad * 0.85)
		var s: float = 2.4 + float(k % 5) * 0.7
		xforms.append(Transform3D(Basis.IDENTITY, p).scaled(Vector3(s, s * 0.55, s)))
		var base: Color = PartyTheme.CREAM if layer == 0 else PartyTheme.STRAWBERRY.lerp(PartyTheme.WHITE, 0.62)
		var stage_i: int = int(t * float(_centers.size() - 1))
		cols.append(base.lerp(_stage_col(stage_i), 0.22))
	var mmi := _color_mm(puff, xforms, cols)
	mmi.name = "CloudSea"
	add_child(mmi)


# ---- 2) 过山车轨道：路线两侧上方的双轨 + 支撑柱（MultiMesh 圆柱段，无碰撞） ----

func _build_coaster() -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 6
	var rail_x: Array[Transform3D] = []
	var rail_c: Array[Color] = []
	var post_x: Array[Transform3D] = []
	var post_c: Array[Color] = []
	var steps: int = 44
	for side in [-1.0, 1.0]:
		var prev: Vector3 = Vector3.ZERO
		for k in range(steps + 1):
			var t: float = float(k) / float(steps)
			var c: Vector3 = _center_at_t(t)
			var p := Vector3(c.x + side * 13.0, c.y + 9.0 + sin(t * 18.0) * 1.6, c.z)
			var stage_i: int = int(t * float(_centers.size() - 1))
			if k > 0:
				var d: Vector3 = p - prev
				var len: float = d.length()
				if len > 0.001:
					var q := Quaternion(Vector3.UP, d / len)
					rail_x.append(Transform3D(Basis(q), (p + prev) * 0.5).scaled(Vector3(0.13, len, 0.13)))
					rail_c.append(_stage_col(stage_i).lerp(PartyTheme.STARLIGHT, 0.25))
				if k % 4 == 0:
					var base_y: float = c.y + 0.6
					var hgt: float = p.y - base_y
					if hgt > 0.1:
						post_x.append(Transform3D(Basis.IDENTITY, Vector3(p.x, base_y + hgt * 0.5, p.z)).scaled(Vector3(0.20, hgt, 0.20)))
						post_c.append(PartyTheme.CREAM.lerp(_stage_col(stage_i), 0.30))
			prev = p
	var rails := _color_mm(cyl, rail_x, rail_c)
	rails.name = "CoasterRails"
	add_child(rails)
	if not post_x.is_empty():
		var posts := _color_mm(cyl, post_x, post_c)
		posts.name = "CoasterPosts"
		add_child(posts)


# ---- 3) 摩天轮：起点附近的大型柔和金色摩天轮（轮圈 / 辐条 / 座舱，缓慢旋转） ----

func _build_ferris_wheel() -> void:
	_ferris = Node3D.new()
	_ferris.position = _centers[0] + Vector3(-24.0, 13.0, -12.0)
	add_child(_ferris)

	# 轮圈：XY 平面上的小方块环。
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var rim_x: Array[Transform3D] = []
	var rim_c: Array[Color] = []
	var segs: int = 28
	for k in range(segs):
		var a: float = TAU * float(k) / float(segs)
		var p := Vector3(cos(a) * 7.0, sin(a) * 7.0, 0.0)
		rim_x.append(Transform3D(Basis.IDENTITY, p).rotated(Vector3.FORWARD, a).scaled(Vector3(0.55, 0.55, 0.55)))
		rim_c.append(PartyTheme.STARLIGHT.lerp(PartyTheme.LEMON, 0.3))
	_ferris.add_child(_color_mm(box, rim_x, rim_c))

	# 辐条：从轴心指向轮圈的圆柱段。
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 6
	var spoke_x: Array[Transform3D] = []
	var spoke_c: Array[Color] = []
	for k in range(12):
		var a: float = TAU * float(k) / 12.0
		var d := Vector3(cos(a), sin(a), 0.0)
		spoke_x.append(Transform3D(Basis(Quaternion(Vector3.UP, d)), d * 3.5).scaled(Vector3(0.09, 7.0, 0.09)))
		spoke_c.append(PartyTheme.CREAM.lerp(PartyTheme.STARLIGHT, 0.5))
	_ferris.add_child(_color_mm(cyl, spoke_x, spoke_c))

	# 座舱：轮圈上的彩色糖珠。
	var sph := SphereMesh.new()
	sph.radius = 0.55
	sph.height = 1.1
	sph.radial_segments = 8
	sph.rings = 5
	var cabin_x: Array[Transform3D] = []
	var cabin_c: Array[Color] = []
	for k in range(12):
		var a: float = TAU * float(k) / 12.0
		var p := Vector3(cos(a) * 7.0, sin(a) * 7.0 - 0.7, 0.0)
		cabin_x.append(Transform3D(Basis.IDENTITY, p).scaled(Vector3.ONE * 0.6))
		cabin_c.append(PartyTheme.CANDY[k % PartyTheme.CANDY.size()])
	_ferris.add_child(_color_mm(sph, cabin_x, cabin_c))


# ---- 4) 霓虹心跳环：5 座答题闸门附近的发光圆环，按阶段取色、脉动 ----

func _build_heart_rings() -> void:
	for idx in [8, 16, 24, 32, 40]:
		if idx >= _centers.size():
			continue
		var c: Vector3 = _centers[idx]
		var torus := TorusMesh.new()
		torus.inner_radius = 1.3
		torus.outer_radius = 1.7
		torus.ring_segments = 24
		torus.rings = 6
		var mi := MeshInstance3D.new()
		mi.mesh = torus
		mi.position = c + Vector3(0.0, 4.2, 0.0)
		mi.rotation.x = PI * 0.5   # 立起来面向沿 -z 前进的玩家
		var col: Color = _stage_col(idx).lerp(PartyTheme.STARLIGHT, 0.35)
		var m := PartyTheme.glossy(col).duplicate() as StandardMaterial3D
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.emission = col
		m.emission_energy = 0.7
		mi.material_override = m
		add_child(mi)
		_heart_mats.append(m)


# ---- 5) 烟花星爆：中段若干组发光小球星爆，错峰出现 / 缩放；高空糖果云朵与彩虹由 PlatformGame 保留 ----

func _build_fireworks() -> void:
	var sph := SphereMesh.new()
	sph.radius = 0.35
	sph.height = 0.7
	sph.radial_segments = 6
	sph.rings = 4
	var idxs: Array[int] = [18, 22, 26, 30]
	for g in range(idxs.size()):
		var idx: int = idxs[g]
		if idx >= _centers.size():
			continue
		var c: Vector3 = _centers[idx]
		var group := Node3D.new()
		var sx: float = -1.0 if g % 2 == 0 else 1.0
		group.position = c + Vector3(sx * 10.0, 14.0 + float(g % 2) * 3.0, 0.0)
		add_child(group)
		var xforms: Array[Transform3D] = []
		var cols: Array[Color] = []
		var n: int = 12
		for k in range(n):
			var a: float = TAU * float(k) / float(n)
			var r: float = 2.6 + float(k % 3) * 0.5
			var p := Vector3(cos(a) * r, sin(a) * r, sin(a * 2.0) * 0.4)
			var s: float = 0.7 + float(k % 3) * 0.15
			xforms.append(Transform3D(Basis.IDENTITY, p).scaled(Vector3.ONE * s))
			cols.append(_stage_col(idx).lerp(PartyTheme.STARLIGHT, 0.4))
		group.add_child(_color_mm(sph, xforms, cols))
		_fireworks.append({"node": group, "phase": float(g) * 1.7})


# ---- 6) 孤单星球 + 星河尘埃：后段带光环小星球 + 沿路线盘旋的星尘带 ----

func _build_planet_galaxy() -> void:
	var idx: int = mini(40, _centers.size() - 1)
	var c: Vector3 = _centers[idx]

	_planet = Node3D.new()
	_planet.position = c + Vector3(-16.0, 16.0, -6.0)
	_planet_base_y = _planet.position.y
	add_child(_planet)
	var sph := SphereMesh.new()
	sph.radius = 2.2
	sph.height = 4.4
	sph.radial_segments = 16
	sph.rings = 10
	var body := MeshInstance3D.new()
	body.mesh = sph
	body.material_override = PartyTheme.glossy(PartyTheme.GALAXY.lerp(PartyTheme.STARLIGHT, 0.35))
	_planet.add_child(body)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 3.0
	ring_mesh.outer_radius = 3.8
	ring_mesh.ring_segments = 28
	ring_mesh.rings = 6
	var ring := MeshInstance3D.new()
	ring.mesh = ring_mesh
	ring.rotation.x = deg_to_rad(22.0)
	ring.material_override = PartyTheme.glossy(PartyTheme.STARLIGHT)
	_planet.add_child(ring)

	# 星尘带：沿整条路线盘旋，尘埃汇成星河。绕路线中轴缓慢旋转。
	_stardust_pivot = Node3D.new()
	var mid: Vector3 = (_centers[0] + _centers[_centers.size() - 1]) * 0.5
	_stardust_pivot.position = Vector3(0.0, c.y + 6.0, mid.z)
	add_child(_stardust_pivot)
	var dust := SphereMesh.new()
	dust.radius = 0.16
	dust.height = 0.32
	dust.radial_segments = 4
	dust.rings = 2
	var xforms: Array[Transform3D] = []
	var cols: Array[Color] = []
	var total: float = maxf(1.0, absf(_centers[_centers.size() - 1].z - _centers[0].z))
	var n: int = 160
	for k in range(n):
		var t: float = float(k) / float(n - 1)
		var a: float = float(k) * 0.55
		var rad: float = 4.0 + 5.0 * t + sin(float(k) * 0.3) * 1.5
		var z: float = total * 0.5 - t * total
		var p := Vector3(cos(a) * rad, sin(a) * rad * 0.6, z)
		xforms.append(Transform3D(Basis.IDENTITY, p).scaled(Vector3.ONE * (0.6 + float(k % 4) * 0.2)))
		cols.append(PartyTheme.STARLIGHT.lerp(PartyTheme.LAVENDER, 0.3 + 0.4 * t))
	_stardust_pivot.add_child(_color_mm(dust, xforms, cols))


# ---- 7) 未来新页：终点平台附近的发光书页 / 星门 ----

func _build_future_page() -> void:
	var c: Vector3 = _centers[_centers.size() - 1]
	_future_page = Node3D.new()
	# 终点线 + 传送门扩建在最后一座平台之后，这里把「未来新页」后移并抬升，
	# 让它成为传送门后方的远景星门，而不是横在终点走廊上挡住视线。
	_future_page.position = c + Vector3(0.0, 7.0, -26.0)
	add_child(_future_page)

	var page := BoxMesh.new()
	page.size = Vector3(2.4, 3.0, 0.12)
	for sx in [-1.0, 1.0]:
		var mi := MeshInstance3D.new()
		mi.mesh = page
		mi.position = Vector3(sx * 1.25, 0.0, 0.0)
		mi.rotation.y = sx * 0.45
		mi.material_override = PartyTheme.glossy(PartyTheme.CREAM.lerp(PartyTheme.STARLIGHT, 0.35))
		_future_page.add_child(mi)

	var gate_mesh := TorusMesh.new()
	gate_mesh.inner_radius = 3.0
	gate_mesh.outer_radius = 3.5
	gate_mesh.ring_segments = 24
	gate_mesh.rings = 6
	var gate := MeshInstance3D.new()
	gate.mesh = gate_mesh
	gate.rotation.x = PI * 0.5
	var col: Color = PartyTheme.STARLIGHT
	_future_mat = PartyTheme.glossy(col).duplicate() as StandardMaterial3D
	_future_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_future_mat.emission = col
	_future_mat.emission_energy = 0.6
	gate.material_override = _future_mat
	_future_page.add_child(gate)


# ---- 动画：只在 _process 中做，headless 下也只改节点属性，无副作用 ----

func _process(delta: float) -> void:
	_time += delta

	if _ferris != null and is_instance_valid(_ferris):
		_ferris.rotation.z += delta * 0.12

	var k: float = 0.0
	for m in _heart_mats:
		if m != null and is_instance_valid(m):
			m.emission_energy = 0.55 + 0.35 * sin(_time * 2.4 + k)
		k += 1.0

	for fw in _fireworks:
		var node: Node3D = fw.get("node") as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var ph: float = fw.get("phase", 0.0)
		var pulse: float = 0.5 + 0.5 * sin(_time * 1.6 + ph)
		node.scale = Vector3.ONE * (0.35 + 0.85 * pulse)

	if _stardust_pivot != null and is_instance_valid(_stardust_pivot):
		_stardust_pivot.rotation.z += delta * 0.08

	if _planet != null and is_instance_valid(_planet):
		_planet.rotation.y += delta * 0.15
		_planet.position.y = _planet_base_y + sin(_time * 0.8) * 0.4

	if _future_page != null and is_instance_valid(_future_page):
		_future_page.rotation.y = sin(_time * 0.5) * 0.12
	if _future_mat != null and is_instance_valid(_future_mat):
		_future_mat.emission_energy = 0.5 + 0.3 * sin(_time * 1.8)
