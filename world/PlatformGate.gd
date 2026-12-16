class_name PlatformGate
extends QuizGate

## 平台跳跃地图专用答题闸门：复用 QuizGate 的能量帘 / clear_gate / gate_cleared 流程，
## 但固定走《蛋仔派对》糖果风格（彩虹拱门 + 糖果立柱），并按平台宽度（arch_width）收窄，
## 同时记录还原点索引。
## 触发由 PlatformLevel._check_gates 用距离检测完成，不做物理阻挡。
## 不重写 clear_gate()，继承实现会 emit gate_cleared 并收起能量帘。

var checkpoint_index: int = -1
var arch_width: float = 8.0


func setup_for_platform(pos: Vector3, width: float, accent: Color, idx: int) -> void:
	arch_width = width
	checkpoint_index = idx
	# 平台模式固定糖果风格：必须先置位，再调 setup()，否则会构建经典能量墙。
	candy_style = true
	# 基类 setup 动态分派到下面两个重写方法；能量帘随后按平台宽度收窄。
	setup(pos, Vector3(0.0, 0.0, -1.0), accent)
	# 基类能量帘用 TrackConfig.TRACK_WIDTH = 20，对 9m 平台过宽，必须改 x 尺寸。
	if _wall != null and _wall.mesh is BoxMesh:
		var bm: BoxMesh = _wall.mesh as BoxMesh
		bm.size = Vector3(width, bm.size.y, bm.size.z)
	# 闸门星灯：按所在叙事段取色，纯视觉；不改 triggered / clear_gate 流程。
	_build_star_lights(PartyTheme.platform_stage_color(idx))


## 彩虹闸门上沿的一圈发光糖珠（星灯），单个 MultiMesh，无碰撞 / 无触发区。
func _build_star_lights(col: Color) -> void:
	var sph := SphereMesh.new()
	sph.radius = 0.22
	sph.height = 0.44
	sph.radial_segments = 8
	sph.rings = 4
	var n: int = 9
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = sph
	data.instance_count = n
	var half: float = arch_width * 0.5
	for k in range(n):
		var a: float = PI * (float(k) + 0.5) / float(n)
		var p := Vector3(-half * cos(a) * 0.92, 3.0 + half * sin(a) * 0.62 + 0.6, 0.0)
		data.set_instance_transform(k, Transform3D(Basis.IDENTITY, p).scaled(Vector3.ONE * 0.9))
		data.set_instance_color(k, col.lerp(PartyTheme.STARLIGHT, 0.35 + 0.2 * float(k % 2)))
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = data
	mm.material_override = QuizGate._multi_mat()
	add_child(mm)


## 多层彩色方块弧带彩虹拱门：用 arch_width 代替 TrackConfig.TRACK_WIDTH，MultiMesh 合批。
func _build_rainbow_arch() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var layers: int = 3
	var per_layer: int = 12
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = box
	data.instance_count = layers * per_layer
	var candy: Array = PartyTheme.CANDY
	var half: float = arch_width * 0.5
	var idx: int = 0
	for l in layers:
		var rad: float = half + 0.3 - float(l) * 0.45
		for k in per_layer:
			var a: float = PI * (float(k) + 0.5) / float(per_layer)
			var px: float = -rad * cos(a)
			var py: float = 3.0 + rad * sin(a) * 0.55
			var t := Transform3D(Basis.IDENTITY, Vector3(px, py, 0.0))
			t = t.rotated(Vector3.FORWARD, -a)
			t = t.scaled(Vector3(0.7, 0.45, 0.45))
			data.set_instance_transform(idx, t)
			data.set_instance_color(idx, candy[(l * per_layer + k) % candy.size()])
			idx += 1
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = data
	mm.material_override = QuizGate._multi_mat()
	add_child(mm)


## 两侧糖果立柱：堆叠彩色糖珠，按 arch_width 收窄，MultiMesh 合批。
func _build_candy_posts() -> void:
	var sph := SphereMesh.new()
	sph.radius = 0.45
	sph.height = 1.0
	sph.radial_segments = 10
	sph.rings = 6
	var per_post: int = 4
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = sph
	data.instance_count = per_post * 2
	var candy: Array = PartyTheme.CANDY
	var half: float = arch_width * 0.5
	var idx: int = 0
	for sx: float in [-1.0, 1.0]:
		var px: float = sx * (half + 0.25)
		for b in per_post:
			data.set_instance_transform(idx, Transform3D(Basis.IDENTITY, Vector3(px, 0.4 + float(b) * 1.5, 0.0)).scaled(Vector3(0.65, 0.65, 0.65)))
			data.set_instance_color(idx, candy[(b + (0 if sx < 0.0 else 3)) % candy.size()])
			idx += 1
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = data
	mm.material_override = QuizGate._multi_mat()
	add_child(mm)
