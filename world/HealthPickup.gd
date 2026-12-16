class_name HealthPickup
extends Area3D

## 绿色加号回血道具：跑酷途中触碰即回复 HEAL_AMOUNT 点生命。
##
## 外观全部由代码构建（与 Chest 同一套做法）：两个发光扁盒拼成十字 + 中心小球 + 地面光环，
## 自转 + 上下浮动，让人一眼看出「这是能捡的」。
## 触发体刻意比宝箱（1.6 × 1.2 × 1.4）小一圈，避免同一格内抢宝箱的触发。
## 满血时仍然会被消耗（飘字「生命已满」），避免玩家带着残血的错觉继续躲避。

## 单次回复量。
const HEAL_AMOUNT: int = 2
## 主题色（亮绿）。
const COLOR: Color = Color(0.25, 0.95, 0.45)

var _visual: Node3D
## 是否已被拾取（防止同一次接触重复回血）。
var _used: bool = false

func _ready() -> void:
	_build()
	body_entered.connect(_on_body_entered)

## 构建触发体与「绿色加号」外观。
func _build() -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.2, 1.2, 1.2)
	col.shape = shape
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)

	# 发光材质：unshaded + 自发光，逆光角度下也保持亮绿。
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = COLOR
	mat.emission_enabled = true
	mat.emission = COLOR
	mat.emission_energy = 0.9

	# 十字：一横一竖两块扁盒。
	for box_size in [Vector3(0.86, 0.26, 0.26), Vector3(0.26, 0.86, 0.26)]:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = box_size
		bar.mesh = bm
		bar.material_override = mat
		_visual.add_child(bar)

	# 中心小球：让十字中心有个亮核，远看更醒目。
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.15
	sm.height = 0.3
	core.mesh = sm
	core.material_override = mat
	_visual.add_child(core)

	# 地面光环（写法对齐 Chest）：贴在跑道顶面之上，标示落点。
	# 本节点整体挂在 y_off + 0.9，地面盒顶面在 y_off + 0.5，
	# 故本地 -0.38 正好落在 y_off + 0.52（地面上方约 0.02 米），不会被地面盒体包住。
	# 光环单独挂在触发体下（不随十字浮动），否则上下浮动时会有一半时间埋进地面。
	var halo := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.62
	hm.bottom_radius = 0.62
	hm.height = 0.04
	halo.mesh = hm
	halo.position = Vector3(0.0, -0.38, 0.0)
	halo.material_override = mat
	add_child(halo)

## 自转 + 上下浮动（与 Chest 的节奏保持一致）。
func _process(delta: float) -> void:
	if _visual == null:
		return
	_visual.rotation.y += delta * 1.8
	_visual.position.y = sin(Time.get_ticks_msec() / 380.0) * 0.12

## 玩家接触：回血、飘字、音效，然后移除自身。
func _on_body_entered(body: Node3D) -> void:
	if _used:
		return
	if not (body is Player):
		return
	_used = true
	var real: int = GameManager.heal(HEAL_AMOUNT)
	# 飘字挂在段节点上（与宝箱特效同理），避免随道具自身立即释放而看不见。
	var parent: Node = get_parent()
	if parent != null and is_instance_valid(parent):
		if real > 0:
			DamagePopup.spawn(parent, global_position + Vector3.UP * 1.4, "+%d" % real, COLOR)
		else:
			DamagePopup.spawn(parent, global_position + Vector3.UP * 1.4, "生命已满",
				Color(0.78, 0.96, 0.80))
	SoundFX.play_power()
	queue_free()
