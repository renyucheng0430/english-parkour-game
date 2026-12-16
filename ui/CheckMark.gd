class_name CheckMark
extends Control

## 选项按钮右侧的白色对勾标记：用两段折线勾出 ✓ 形，纯代码绘制。
## 作为选项按钮的子节点，通过 visible 控制显隐。

## 勾线颜色。
var mark_color: Color = Color(1.0, 1.0, 1.0)
## 勾线宽度。
var line_width: float = 4.0
## 深色描边宽度（0 表示不描边）。
var edge_width: float = 7.0
## 描边颜色。
var edge_color: Color = Color(0.35, 0.28, 0.05, 0.85)

func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 1.0 or h <= 1.0:
		return
	# 三点折线：左中 → 下 → 右上，构成对勾。
	var pts: PackedVector2Array = PackedVector2Array([
		Vector2(w * 0.10, h * 0.52),
		Vector2(w * 0.38, h * 0.80),
		Vector2(w * 0.92, h * 0.16),
	])
	if edge_width > 0.0:
		draw_polyline(pts, edge_color, edge_width, true)
	draw_polyline(pts, mark_color, line_width, true)
