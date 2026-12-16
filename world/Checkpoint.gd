class_name Checkpoint
extends Node3D

## 平台还原点：奶白糖果柱 + 顶部彩色星星 + 底部光环，玩家踏入球体区域即激活一次。
## 激活后变亮 / 加速旋转，并 emit activated 交由 PlatformLevel.set_checkpoint 推进进度。

signal activated(cp: Checkpoint)

var index: int = -1
var spawn_pos: Vector3 = Vector3.ZERO

var _activated: bool = false
var _spin: Node3D                       # 顶部星星（旋转部件）
var _glow: StandardMaterial3D           # 光环专属材质（激活时调亮）
var _speed: float = 1.0

# 白底多色星星材质（全 Checkpoint 共享 1 份）
static var _star_mat: StandardMaterial3D = null


func setup(idx: int, pos: Vector3, col: Color) -> void:
	index = idx
	spawn_pos = pos
	_build(col)

	var area := Area3D.new()
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 1.6
	cs.shape = sph
	area.add_child(cs)
	area.position = Vector3(0.0, 1.0, 0.0)
	add_child(area)
	area.body_entered.connect(_on_body_entered)


## 只触发一次：变亮 / 加速旋转，emit activated。
func activate() -> void:
	if _activated:
		return
	_activated = true                   # 先置位，防 emit 回调递归
	_speed = 3.5                        # 加速旋转
	if _glow != null:
		_glow.emission_energy = 0.9     # 光环变亮
	if _spin != null:
		_spin.scale = Vector3.ONE * 1.25
	activated.emit(self)


func _process(delta: float) -> void:
	if _spin != null:
		_spin.rotation.y += delta * _speed


func _build(col: Color) -> void:
	# 奶白糖果柱
	var pillar := MeshInstance3D.new()
	pillar.mesh = PartyTheme.bevel_box(Vector3(0.55, 2.0, 0.55), 0.18)
	pillar.position = Vector3(0.0, 1.0, 0.0)
	pillar.material_override = PartyTheme.candy(PartyTheme.CREAM, 0.08)
	add_child(pillar)

	# 顶部星星：5 个小球围一圈 + 1 个中心球，单个 MultiMesh 合批
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 0.22
	star_mesh.height = 0.44
	star_mesh.radial_segments = 8
	star_mesh.rings = 4
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = star_mesh
	data.instance_count = 6
	for k in range(5):
		var a: float = TAU * float(k) / 5.0
		data.set_instance_transform(k, Transform3D(Basis.IDENTITY, Vector3(cos(a) * 0.45, 0.0, sin(a) * 0.45)))
		data.set_instance_color(k, PartyTheme.wheel(k))
	data.set_instance_transform(5, Transform3D(Basis.IDENTITY, Vector3.ZERO).scaled(Vector3.ONE * 1.3))
	data.set_instance_color(5, PartyTheme.LEMON)
	var star := MultiMeshInstance3D.new()
	star.multimesh = data
	star.material_override = _star_material()
	star.position = Vector3(0.0, 2.2, 0.0)
	_spin = star
	add_child(star)

	# 叙事细光环 + 伴随小星：包在星星外圈，纯视觉；不新增 Area3D / CollisionShape3D，
	# activate() 仍是一次性，spawn_pos 不变。
	var thin := TorusMesh.new()
	thin.inner_radius = 0.62
	thin.outer_radius = 0.72
	thin.ring_segments = 20
	thin.rings = 4
	var ring := MeshInstance3D.new()
	ring.mesh = thin
	ring.position = Vector3(0.0, 2.2, 0.0)
	ring.rotation.x = PI * 0.5
	var ring_col: Color = col.lerp(PartyTheme.STARLIGHT, 0.5)
	var ring_mat := PartyTheme.glossy(ring_col).duplicate() as StandardMaterial3D
	ring_mat.emission = ring_col
	ring_mat.emission_energy = 0.35
	ring.material_override = ring_mat
	add_child(ring)

	var buddy := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.15
	bm.height = 0.3
	bm.radial_segments = 8
	bm.rings = 4
	buddy.mesh = bm
	buddy.position = Vector3(0.85, 0.35, 0.0)
	buddy.material_override = PartyTheme.glossy(PartyTheme.STARLIGHT)
	star.add_child(buddy)

	# 底部光环（专属材质，激活时调亮，不污染 PartyTheme 缓存）
	var halo := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.85
	hm.bottom_radius = 0.85
	hm.height = 0.06
	hm.radial_segments = 16
	halo.mesh = hm
	halo.position = Vector3(0.0, 0.05, 0.0)
	var glow_col: Color = col.lerp(PartyTheme.LEMON, 0.4)
	_glow = PartyTheme.glossy(glow_col).duplicate() as StandardMaterial3D
	_glow.emission = glow_col
	_glow.emission_energy = 0.15
	halo.material_override = _glow
	add_child(halo)


func _on_body_entered(body: Node3D) -> void:
	if _activated:
		return
	if body is Player:
		activate()


static func _star_material() -> StandardMaterial3D:
	if _star_mat == null:
		var dup := PartyTheme.candy(Color.WHITE, 0.06).duplicate() as StandardMaterial3D
		dup.vertex_color_use_as_albedo = true
		_star_mat = dup
	return _star_mat
