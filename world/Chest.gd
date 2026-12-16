class_name Chest
extends Node3D

## 分级宝箱：接触玩家时请求答题，答对由 GameManager 调用 open() 开启。
##
## 双风格（同一份类供两种模式共用）：
##   · 经典（默认，candy_style = false）：基线写实原版外观 —— 木质箱体 + 箱盖 + 金属锁 + 金色描边 + 等级光环。
##   · 糖果（candy_style = true）：《蛋仔派对》风礼物盒 —— 彩色盒体 + 十字缎带 + 顶部蝴蝶结球。
## 跑酷地图（TrackGenerator）走经典；平台跳跃地图（PlatformLevel）走糖果。

signal open_requested(chest: Chest)

enum Rarity { COMMON, RARE, EPIC }

## 稀有度配色（经典写实风）：灰蓝 / 蓝 / 紫。
const COLORS := {
	Rarity.COMMON: Color(0.65, 0.65, 0.7),
	Rarity.RARE: Color(0.2, 0.5, 1.0),
	Rarity.EPIC: Color(0.8, 0.2, 0.9),
}

## 糖果风格下的马卡龙稀有度配色（仅糖果外观使用，不影响经典外观）。
const CANDY_COLORS := {
	Rarity.COMMON: Color(0.45, 0.85, 0.62),
	Rarity.RARE: Color(0.42, 0.75, 0.98),
	Rarity.EPIC: Color(0.98, 0.45, 0.62),
}

const REWARDS := {
	Rarity.COMMON: 100,
	Rarity.RARE: 300,
	Rarity.EPIC: 500,
}

var _rarity: Rarity = Rarity.COMMON
var _used: bool = false
## 是否已发过开箱请求（防止触发区反复 emit）。答题请求被拒时由 cancel_request() 回滚，
## 否则 Frozen / 游戏结束时的那一次拒绝会把宝箱永久锁死（既不开也不再触发）。
var _requested: bool = false
var _visual: Node3D
## 强制奖励（幸运星道具用）：> 0 时无视原等级直接按该分数结算。
## 糖果风格开关：true 时用《蛋仔派对》风的礼物盒外观；false 时用经典木质宝箱外观。
## 必须在本节点 setup() 之前设置好，setup() 内部据此决定构建哪一种外观。
var candy_style: bool = false

## 设置等级并构建宝箱外观与触发区域。
func setup(rarity: Rarity) -> void:
	_rarity = rarity
	_visual = Node3D.new()
	add_child(_visual)

	if candy_style:
		_build_candy_gift()
	else:
		_build_classic_wooden()

	# ↓↓↓ 触发区域：尺寸 / 位置 / 信号一律不动 ↓↓↓
	var area := Area3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.6, 1.2, 1.4)
	col.shape = shape
	area.add_child(col)
	add_child(area)
	area.body_entered.connect(_on_body_entered)

## 经典外观：木质箱体 + 箱盖 + 金属锁 + 金色描边 + 等级光环。
func _build_classic_wooden() -> void:
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.45, 0.28, 0.12)
	var rarity_col: Color = COLORS[_rarity]
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = rarity_col
	glow_mat.emission = rarity_col
	glow_mat.emission_energy = 0.6
	glow_mat.metallic = 0.3

	# 箱体
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.1, 0.6, 0.8)
	base.mesh = bm
	base.position = Vector3(0.0, -0.2, 0.0)
	base.material_override = wood_mat
	_visual.add_child(base)

	# 箱盖
	var lid := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(1.15, 0.35, 0.85)
	lid.mesh = lm
	lid.position = Vector3(0.0, 0.18, 0.0)
	lid.material_override = wood_mat
	_visual.add_child(lid)

	# 金属锁（按等级发光）
	var lock := MeshInstance3D.new()
	var km := BoxMesh.new()
	km.size = Vector3(0.22, 0.28, 0.1)
	lock.mesh = km
	lock.position = Vector3(0.0, 0.0, 0.43)
	lock.material_override = glow_mat
	_visual.add_child(lock)

	# 金色描边（箱体中缝）
	var trim := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(1.2, 0.1, 0.9)
	trim.mesh = tm
	trim.position = Vector3(0.0, 0.03, 0.0)
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(1.0, 0.8, 0.2)
	tmat.metallic = 0.6
	tmat.roughness = 0.3
	tmat.emission = Color(0.5, 0.35, 0.0)
	tmat.emission_energy = 0.25
	trim.material_override = tmat
	_visual.add_child(trim)

	# 等级光环
	var halo := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.9
	hm.bottom_radius = 0.9
	hm.height = 0.05
	halo.mesh = hm
	halo.position = Vector3(0.0, -0.48, 0.0)
	halo.material_override = glow_mat
	_visual.add_child(halo)

## 糖果外观：彩色盒体 + 十字缎带 + 顶部蝴蝶结球 + 等级光环。
func _build_candy_gift() -> void:
	var box_col: Color = PartyTheme.wheel(int(_rarity) * 2 + 1)
	var box_mat := PartyTheme.candy(box_col, 0.08)
	var ribbon_mat := PartyTheme.glossy(PartyTheme.WHITE)
	var glow_col: Color = CANDY_COLORS[_rarity]
	var glow_mat := PartyTheme.candy(glow_col, 0.5)

	# 圆润盒体
	var base := MeshInstance3D.new()
	base.mesh = PartyTheme.bevel_box(Vector3(1.1, 0.7, 0.9), 0.09)
	base.position = Vector3(0.0, -0.15, 0.0)
	base.material_override = box_mat
	_visual.add_child(base)

	# 盒盖
	var lid := MeshInstance3D.new()
	lid.mesh = PartyTheme.bevel_box(Vector3(1.2, 0.24, 1.0), 0.07)
	lid.position = Vector3(0.0, 0.28, 0.0)
	lid.material_override = box_mat
	_visual.add_child(lid)

	# 十字缎带（两条交叉扁带）
	var rx := MeshInstance3D.new()
	rx.mesh = PartyTheme.bevel_box(Vector3(0.22, 0.72, 0.96), 0.04)
	rx.position = Vector3(0.0, -0.05, 0.0)
	rx.material_override = ribbon_mat
	_visual.add_child(rx)
	var rz := MeshInstance3D.new()
	rz.mesh = PartyTheme.bevel_box(Vector3(1.16, 0.72, 0.22), 0.04)
	rz.position = Vector3(0.0, -0.05, 0.0)
	rz.material_override = ribbon_mat
	_visual.add_child(rz)

	# 顶部蝴蝶结（两球 + 中心结球）
	for sx: float in [-1.0, 1.0]:
		var bow := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.22
		sm.height = 0.44
		bow.mesh = sm
		bow.position = Vector3(sx * 0.22, 0.5, 0.0)
		bow.scale = Vector3(1.2, 0.7, 0.8)
		bow.material_override = glow_mat
		_visual.add_child(bow)
	var knot := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radius = 0.13
	km.height = 0.26
	knot.mesh = km
	knot.position = Vector3(0.0, 0.5, 0.0)
	knot.material_override = ribbon_mat
	_visual.add_child(knot)

	# 等级光环（稀有度发光，保留）
	var halo := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.9
	hm.bottom_radius = 0.9
	hm.height = 0.05
	halo.mesh = hm
	halo.position = Vector3(0.0, -0.48, 0.0)
	halo.material_override = glow_mat
	_visual.add_child(halo)

func _process(delta: float) -> void:
	if _visual != null:
		_visual.rotation.y += delta * 1.5
		_visual.position.y = 0.1 + sin(Time.get_ticks_msec() / 350.0) * 0.12

func _on_body_entered(body: Node3D) -> void:
	if _used or _requested:
		return
	if body is Player:
		_requested = true
		open_requested.emit(self)

## 开箱请求被拒（答题面板正忙 / 已结束）：回滚标记，玩家再次靠近时还能触发。
func cancel_request() -> void:
	_requested = false

## 开启宝箱：播放开箱特效与音效，然后移除自身。
func open() -> void:
	_used = true
	_spawn_open_fx()
	SoundFX.play_ding()
	queue_free()

func get_reward() -> int:
	return REWARDS[_rarity]

func get_rarity_name() -> String:
	return Rarity.keys()[_rarity].to_lower()

## 当前风格下的稀有度主色：经典用基线三色，糖果用马卡龙三色。
func _rarity_color() -> Color:
	if candy_style:
		var candy_col: Color = CANDY_COLORS[_rarity]
		return candy_col
	var classic_col: Color = COLORS[_rarity]
	return classic_col

## 在宝箱位置生成碎块四散 + 扩散光环的开箱特效，短暂存在后自动释放。
func _spawn_open_fx() -> void:
	var root := get_parent()
	if root == null:
		return
	var fx := Node3D.new()
	# 先入树再设 global_position：Node3D 未入树时设置全局坐标会触发
	# "Condition !is_inside_tree() is true" 并静默失效，特效会跑到段原点。
	root.add_child(fx)
	fx.global_position = global_position
	var base_col: Color = _rarity_color()
	for i in range(10):
		var cube := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.22, 0.22, 0.22)
		cube.mesh = cm
		var m := StandardMaterial3D.new()
		m.albedo_color = base_col
		m.emission = base_col
		m.emission_energy = 0.9
		cube.material_override = m
		fx.add_child(cube)
		var dir := Vector3(randf_range(-1.0, 1.0), randf_range(0.2, 1.0), randf_range(-1.0, 1.0)).normalized()
		var d := randf_range(0.8, 1.8)
		var t := create_tween()
		t.tween_property(cube, "position", dir * d, 0.55)
		t.parallel().tween_property(cube, "scale", Vector3.ZERO, 0.55)
		t.tween_callback(cube.queue_free)
	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.3
	rm.bottom_radius = 0.3
	rm.height = 0.06
	ring.mesh = rm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = base_col
	rmat.emission = base_col
	rmat.emission_energy = 0.8
	ring.material_override = rmat
	ring.position = Vector3(0.0, 0.12, 0.0)
	fx.add_child(ring)
	var t2 := create_tween()
	t2.tween_property(ring, "scale", Vector3(4.0, 1.0, 4.0), 0.5)
	t2.tween_callback(ring.queue_free)
	# 特效挂到父节点（段），独立于宝箱自身生命周期，用 Timer 自释放，避免协程随宝箱被释放而不执行。
	var cleanup := Timer.new()
	cleanup.wait_time = 0.7
	cleanup.one_shot = true
	cleanup.timeout.connect(fx.queue_free)
	fx.add_child(cleanup)
	cleanup.start()
