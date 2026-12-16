class_name Joystick
extends Control

## 左下角虚拟摇杆：拖动控制左右换道。当摇杆偏向某一侧超过阈值即切换一条跑道，
## 采用回滞（hysteresis），每次推动只触发一次，松手归位。兼容触屏与桌面鼠标（便于测试）。

const SIZE := 240
const RADIUS := 82.0

var _knob: Vector2 = Vector2.ZERO
var _pointer: int = -2      # -2 空闲；-1 鼠标；>=0 触屏指针 id
var _dir: int = 0           # -1 左，0 无，1 右
var _last_fwd: float = 0.0  # 上次广播的纵向前进值，用于去抖
var _last_x: float = 0.0    # 上次广播的横向连续值，用于去抖（平台跳跃全向移动）

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = 48
	offset_top = -48 - SIZE
	offset_right = 48 + SIZE
	offset_bottom = -48
	mouse_filter = MOUSE_FILTER_STOP
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _pointer == -2:
			_pointer = event.index
			_update(event.position)
			accept_event()
		elif not event.pressed and event.index == _pointer:
			_release()
			accept_event()
	elif event is InputEventScreenDrag and event.index == _pointer:
		_update(event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and _pointer == -2:
			_pointer = -1
			_update(event.position)
			accept_event()
		elif not event.pressed and _pointer == -1:
			_release()
			accept_event()
	elif event is InputEventMouseMotion and _pointer == -1:
		_update(event.position)

func _update(local_pos: Vector2) -> void:
	var center := Vector2(SIZE / 2.0, SIZE / 2.0)
	var d := local_pos - center
	if d.length() > RADIUS:
		d = d.normalized() * RADIUS
	_knob = d
	queue_redraw()
	var nx := d.x / RADIUS
	# 横向连续输入：供平台跳跃模式全向移动使用，仅在变化明显时广播，避免刷屏。
	if abs(nx - _last_x) >= 0.04:
		EventBus.ui_move_x.emit(nx)
		_last_x = nx
	var desired := 0
	if nx > 0.5:
		desired = 1
	elif nx < -0.5:
		desired = -1
	if desired != _dir:
		if desired == 1:
			EventBus.ui_move_right.emit()
		elif desired == -1:
			EventBus.ui_move_left.emit()
		_dir = desired

	# 纵向：前进（上为 +，下为 -）；仅在变化明显时广播，避免刷屏
	var ny := -d.y / RADIUS
	if abs(ny - _last_fwd) >= 0.04:
		EventBus.ui_forward.emit(ny)
		_last_fwd = ny

func _release() -> void:
	_pointer = -2
	_knob = Vector2.ZERO
	_dir = 0
	_last_fwd = 0.0
	_last_x = 0.0
	EventBus.ui_forward.emit(0.0)
	EventBus.ui_move_x.emit(0.0)
	queue_redraw()

func _draw() -> void:
	var c := Vector2(SIZE / 2.0, SIZE / 2.0)
	# 半透明：底盘与主环降低不透明度，避免遮挡视野
	draw_circle(c, RADIUS, Color(0.15, 0.2, 0.3, 0.20))
	draw_arc(c, RADIUS, 0.0, TAU, 48, Color(0.5, 0.8, 1.0, 0.32), 4.0)
	_draw_arrow(c, -1)
	_draw_arrow(c, 1)
	var kc := c + _knob
	draw_circle(kc, 36.0, Color(0.3, 0.6, 1.0, 0.55))

func _draw_arrow(center: Vector2, side: int) -> void:
	var tip := center + Vector2(side * (RADIUS - 20.0), 0.0)
	var base := tip - Vector2(side * 22.0, 0.0)
	var p1 := tip
	var p2 := base + Vector2(0.0, -14.0)
	var p3 := base + Vector2(0.0, 14.0)
	draw_polygon([p1, p2, p3], [Color(0.55, 0.85, 1.0, 0.32), Color(0.55, 0.85, 1.0, 0.32), Color(0.55, 0.85, 1.0, 0.32)])
