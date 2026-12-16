class_name PlatformCamera
extends Camera3D

## 平台跳跃模式第三人称可转视角相机：绕玩家环绕，支持右键拖动、Q/E 持续旋转、滚轮缩放。
## 天穹/云/彩虹等装饰子节点由 main/PlatformGame.gd 挂到本相机下，这里不负责视觉装饰。

## 跟随目标（由 main/PlatformGame.gd 注入，通常是 PlatformPlayer）。
var target: Node3D
## 水平偏航：0 = 相机在玩家 +z 后方，看向 -z（与关卡沿 -z 延伸一致）。
var yaw: float = 0.0
## 俯视弧度。
var pitch: float = 0.38
## 相机与目标的直线距离。
var distance: float = 12.0

var _initialized: bool = false

func _ready() -> void:
	far = 2000.0
	fov = 70.0

## Q/E 持续旋转（按住即转）。
func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_Q):
		yaw += delta * 1.4
	if Input.is_key_pressed(KEY_E):
		yaw -= delta * 1.4

func _physics_process(delta: float) -> void:
	if target == null:
		return
	var off := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	var desired := target.global_position + off + Vector3.UP * 1.2
	if not _initialized:
		# 首次进入直接就位，避免从世界原点飞过来。
		global_position = desired
		_initialized = true
	else:
		global_position = global_position.lerp(desired, 1.0 - exp(-9.0 * delta))
	look_at(target.global_position + Vector3.UP * 1.2, Vector3.UP)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		# 鼠标右键按住拖动旋转视角。
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw -= event.relative.x * 0.005
			pitch = clampf(pitch - event.relative.y * 0.004, 0.12, 1.05)
	elif event is InputEventMouseButton:
		# 滚轮缩放：向上滚拉近、向下滚推远。
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = clampf(distance - 1.2, 6.0, 22.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = clampf(distance + 1.2, 6.0, 22.0)
