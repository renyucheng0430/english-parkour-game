class_name JumpButton
extends Control

## 右下角跳跃按钮：按下即请求跳跃（兼容触屏与桌面鼠标）。按下时有视觉反馈。

const SIZE := 150

var _pressed_visual: bool = false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_right = -48
	offset_bottom = -48
	offset_left = -48 - SIZE
	offset_top = -48 - SIZE
	mouse_filter = MOUSE_FILTER_STOP
	var label := Label.new()
	label.text = "跳"
	label.add_theme_font_size_override("font_size", 52)
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(label)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_pressed_visual = true
			EventBus.ui_jump.emit()
		else:
			_pressed_visual = false
		queue_redraw()
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed_visual = true
			EventBus.ui_jump.emit()
		else:
			_pressed_visual = false
		queue_redraw()
		accept_event()

func _draw() -> void:
	var c := Vector2(SIZE / 2.0, SIZE / 2.0)
	var r := SIZE / 2.0 - 6.0
	# 半透明：降低不透明度，避免遮挡视野
	var col := Color(0.2, 0.85, 0.4, 0.42) if not _pressed_visual else Color(0.1, 0.6, 0.3, 0.6)
	draw_circle(c, r, col)
	draw_arc(c, r, 0.0, TAU, 48, Color(0.6, 1.0, 0.7, 0.5), 5.0)
