class_name DamagePopup
extends Node3D

## 受击飘字：在角色头顶附近生成「-2」「格挡」等文字，向上飘起并逐渐淡出后自动销毁。
## 全部由代码构建（Label3D 使用引擎内置字体），不依赖任何外部字体资源。

## 飘升高度与动画时长（秒）。
const RISE: float = 1.2
const DURATION: float = 0.8
## 文字字号与像素尺寸。
const FONT_SIZE: int = 64
const PIXEL_SIZE: float = 0.0035

## 在 [param parent] 下生成一个飘字。[param pos] 为世界坐标，[param text] 为文字，[param color] 为颜色。
static func spawn(parent: Node, pos: Vector3, text: String, color: Color) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var popup := DamagePopup.new()
	parent.add_child(popup)
	popup.global_position = pos
	popup.show_text(text, color)

## 设置文字内容并播放「上飘 + 淡出」动画，结束后自我销毁。
func show_text(text: String, color: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = FONT_SIZE
	lbl.pixel_size = PIXEL_SIZE
	lbl.outline_size = 8
	lbl.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	lbl.modulate = color
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.shaded = false
	lbl.render_priority = 6
	add_child(lbl)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "position", position + Vector3(0.0, RISE, 0.0), DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, DURATION)
	tw.chain().tween_callback(queue_free)
