class_name QuizGate
extends Node3D

## 答题闸门：横亘跑道的一道闸门。玩家走到此处会被阻挡，必须答完一道题才能继续前进。
## 答对：开启闸门并放行；答错：扣 1 生命但仍开启（保证进度，详见 GameManager.resolve_gate）。
## 闸门开启通过 EventBus.gate_cleared 通知主场景释放对玩家的阻挡。
##
## 双风格（同一份类供两种模式共用）：
##   · 经典（默认，candy_style = false）：基线写实原版外观 —— 半透明能量墙 + 两侧立柱。
##   · 糖果（candy_style = true）：《蛋仔派对》风 —— 彩虹拱门 + 糖果立柱 + 柔和能量帘。
## 跑酷地图（TrackGenerator）走经典；平台跳跃地图（PlatformGate）走糖果。
##
## 弯道适配：闸门不再假设世界 Z 轴为前进方向，而是记录自身所在的世界坐标与该处跑道切线，
## 阻挡判定沿切线方向进行（见 TrackGenerator._check_gates）。

## 闸门所在的世界坐标。
var gate_pos: Vector3 = Vector3.ZERO
## 闸门处跑道的水平切线方向（单位向量，指向前进方向），用于阻挡判定。
var gate_tangent: Vector3 = Vector3(0.0, 0.0, -1.0)
## 是否已触发答题（防止重复触发）。
var triggered: bool = false
## 所属跑道段（回收时用于从列表移除）。
var seg: Node3D = null

## 糖果风格开关：true 时用《蛋仔派对》风的彩虹拱门 + 糖果立柱；false 时用经典能量墙 + 立柱。
## 必须在本节点 setup() 之前设置好，setup() 内部据此决定构建哪一种外观。
var candy_style: bool = false

var _wall: MeshInstance3D

## 多色实例基础材质（所有闸门共享一份，避免反复 new）。
static var _color_base: StandardMaterial3D

## 在给定世界坐标处建立闸门外观。
## [param pos] 闸门世界坐标；[param tangent] 该处跑道水平切线；[param accent] 为地图主题色。
## 外观由 candy_style 决定：经典能量墙 + 立柱，或糖果彩虹拱门 + 糖果立柱。
func setup(pos: Vector3, tangent: Vector3, accent: Color) -> void:
	gate_pos = pos
	gate_tangent = tangent
	if candy_style:
		# 糖果外观：柔和能量帘 + 彩虹拱门 + 糖果立柱。
		_build_candy_wall(accent)
		_build_rainbow_arch()
		_build_candy_posts()
	else:
		# 经典外观：半透明能量墙 + 两侧立柱。
		_build_classic_wall(accent)
		_build_classic_posts(accent)

## 经典外观：半透明能量墙（横跨整条跑道），accent 半透明 0.35 + 自发光 0.5 + 无光照。
## 保留 _wall，clear_gate 依赖它做收起动画。
func _build_classic_wall(accent: Color) -> void:
	_wall = MeshInstance3D.new()
	var wm := BoxMesh.new()
	wm.size = Vector3(TrackConfig.TRACK_WIDTH, 6.0, 0.4)
	_wall.mesh = wm
	_wall.position = Vector3(0.0, 3.0, 0.0)
	var m := StandardMaterial3D.new()
	m.albedo_color = accent
	m.albedo_color.a = 0.35
	m.emission = accent
	m.emission_energy = 0.5
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wall.material_override = m
	add_child(_wall)

## 经典外观：两侧立柱（0.6 × 6.5 × 0.6），位于跑道两侧外缘，用 accent 发光材质。
func _build_classic_posts(accent: Color) -> void:
	for sx: float in [-1.0, 1.0]:
		var px: float = sx * (TrackConfig.TRACK_WIDTH / 2.0 + 0.3)
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.6, 6.5, 0.6)
		post.mesh = pm
		post.position = Vector3(px, 3.25, 0.0)
		post.material_override = _mat(accent)
		add_child(post)

## 糖果外观：柔和半透明能量帘（横跨整条跑道）；保留 _wall，clear_gate 依赖它做收起动画。
func _build_candy_wall(accent: Color) -> void:
	_wall = MeshInstance3D.new()
	var wm := BoxMesh.new()
	wm.size = Vector3(TrackConfig.TRACK_WIDTH, 6.0, 0.4)
	_wall.mesh = wm
	_wall.position = Vector3(0.0, 3.0, 0.0)
	var base_col: Color = accent.lerp(PartyTheme.SKY, 0.5)
	# duplicate：PartyTheme.candy() 返回的是共享缓存材质，直接改 alpha 会污染其它同色调用方。
	var m := PartyTheme.candy(base_col, 0.05).duplicate() as StandardMaterial3D
	m.albedo_color.a = 0.18
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wall.material_override = m
	add_child(_wall)

## 多层彩色方块弧带组成的彩虹拱门。
func _build_rainbow_arch() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var layers: int = 3
	var per_layer: int = 14
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = box
	data.instance_count = layers * per_layer
	var candy: Array = PartyTheme.CANDY
	var idx: int = 0
	for l in layers:
		var rad: float = TrackConfig.TRACK_WIDTH / 2.0 + 0.4 - float(l) * 0.55
		for k in per_layer:
			var a: float = PI * (float(k) + 0.5) / float(per_layer)
			var px: float = -rad * cos(a)
			var py: float = 3.0 + rad * sin(a) * 0.55
			var t := Transform3D(Basis.IDENTITY, Vector3(px, py, 0.0))
			t = t.rotated(Vector3.FORWARD, -a)
			t = t.scaled(Vector3(0.9, 0.5, 0.5))
			data.set_instance_transform(idx, t)
			data.set_instance_color(idx, candy[(l * per_layer + k) % candy.size()])
			idx += 1
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = data
	mm.material_override = _multi_mat()
	add_child(mm)

## 两侧糖果立柱：堆叠的彩色糖珠球。
func _build_candy_posts() -> void:
	var sph := SphereMesh.new()
	sph.radius = 0.5
	sph.height = 1.0
	sph.radial_segments = 12
	sph.rings = 6
	var per_post: int = 4
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = sph
	data.instance_count = per_post * 2
	var candy: Array = PartyTheme.CANDY
	var idx: int = 0
	for sx: float in [-1.0, 1.0]:
		var px: float = sx * (TrackConfig.TRACK_WIDTH / 2.0 + 0.3)
		for b in per_post:
			data.set_instance_transform(idx, Transform3D(Basis.IDENTITY, Vector3(px, 0.4 + float(b) * 1.5, 0.0)).scaled(Vector3(0.7, 0.7, 0.7)))
			data.set_instance_color(idx, candy[(b + (0 if sx < 0.0 else 2)) % candy.size()])
			idx += 1
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = data
	mm.material_override = _multi_mat()
	add_child(mm)

## 多色实例基础材质：白 albedo + vertex_color_use_as_albedo，让 instance_color 直接上色。
static func _multi_mat() -> StandardMaterial3D:
	if _color_base == null:
		_color_base = PartyTheme.candy(Color.WHITE, 0.06)
		_color_base.vertex_color_use_as_albedo = true
	return _color_base

## 立柱材质：经典风格用 accent 发光写实材质；糖果风格用明亮糖果材质。
func _mat(col: Color) -> StandardMaterial3D:
	if candy_style:
		return PartyTheme.candy(col, 0.12)
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission = col
	m.emission_energy = 0.4
	return m

## 开启闸门：立即放行玩家（逻辑优先于动画），能量帘随后向上收起淡出。
func clear_gate() -> void:
	triggered = true
	EventBus.gate_cleared.emit(self)
	if _wall != null:
		var t := create_tween()
		t.tween_property(_wall, "position:y", 9.0, 0.4)
		t.parallel().tween_property(_wall, "scale", Vector3(1.0, 0.01, 1.0), 0.4)
		t.tween_callback(_wall.queue_free)
