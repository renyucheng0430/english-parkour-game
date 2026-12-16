class_name MovingObstacle
extends Node3D

## 动态地形道具：会自己运动的障碍，用程序化动画增加地形复杂度与躲避挑战。
## 三种运动模式：SLIDE_X 横向滑动、BOB_Y 上下浮动、ROTATE 旋转横扫。
## 碰撞体为子 Area3D，玩家撞到即扣血（由 TrackGenerator._on_obstacle_hit 统一处理）。

enum Mode { SLIDE_X, BOB_Y, ROTATE }

@export var mode: Mode = Mode.SLIDE_X
@export var amplitude: float = 5.0
@export var speed: float = 1.8

var _t: float = 0.0
var _base_x: float = 0.0
var _base_y: float = 0.0
var _arm: Node3D

func _ready() -> void:
	_base_x = position.x
	_base_y = position.y
	_arm = get_node_or_null("arm")

func _process(delta: float) -> void:
	_t += delta
	match mode:
		Mode.SLIDE_X:
			position.x = _base_x + sin(_t * speed) * amplitude
		Mode.BOB_Y:
			position.y = _base_y + abs(sin(_t * speed)) * amplitude
		Mode.ROTATE:
			if _arm != null:
				_arm.rotation.y = _t * speed
