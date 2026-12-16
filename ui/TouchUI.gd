class_name TouchUI
extends CanvasLayer

## 触屏控制层：组合左下角虚拟摇杆（左右换道）与右下角跳跃按钮。
## 全部以代码构建，无需贴图资源；仅在触屏/鼠标位置响应，不拦截游戏其余输入。
##
## 答题面板弹出时，操作控件会压在羊皮纸面板上（半透明摇杆圆盘与跳跃按钮都很显眼），
## 因此这里监听答题信号：答题期间隐藏整个触屏层，答题结束后恢复。

var _joy: Joystick
var _jump: JumpButton

func _ready() -> void:
	_joy = Joystick.new()
	add_child(_joy)
	_jump = JumpButton.new()
	add_child(_jump)
	# 答题期间隐藏操作控件，避免压住答题面板。
	EventBus.quiz_opened.connect(_on_quiz_opened)
	EventBus.gate_quiz_opened.connect(_on_quiz_opened)
	EventBus.quiz_closed.connect(_on_quiz_closed)

## 答题面板打开：隐藏触屏控件。两个信号各带不同参数，用默认值兼容。
func _on_quiz_opened(_a: Variant = null, _b: Variant = null) -> void:
	_set_hidden(true)

## 答题面板关闭：恢复触屏控件。
func _on_quiz_closed() -> void:
	_set_hidden(false)

func _set_hidden(hidden: bool) -> void:
	if _joy != null:
		_joy.visible = not hidden
	if _jump != null:
		_jump.visible = not hidden
