class_name QuizTitleBar
extends Control

## 答题面板顶部标题牌：红色切角横幅 + 右侧黄色五角星，叠加 "QUIZ 答题" 文本。
## 横幅与星星全部由 _draw() 以多边形绘制，不引入任何贴图 / 字体资源。

## 横幅主色（橙红）。
var banner_color: Color = Color(0.753, 0.224, 0.169)
## 横幅描边色（更深的红）。
var banner_edge_color: Color = Color(0.549, 0.145, 0.110)
## 五角星金色。
var star_color: Color = Color(0.961, 0.769, 0.259)
## 五角星深色描边。
var star_edge_color: Color = Color(0.263, 0.184, 0.055)
## 横幅四角切角尺寸。
var cut: float = 18.0

var _star_scale: float = 1.0
var _glow: float = 0.0
var _tween: Tween

func _ready() -> void:
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 右侧留出星星的位置。
	row.offset_right = -66.0
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	add_child(row)

	var lbl_quiz := Label.new()
	lbl_quiz.text = "QUIZ"
	lbl_quiz.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_quiz.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl_quiz.add_theme_font_size_override("font_size", 30)
	lbl_quiz.add_theme_color_override("font_color", Color(0.961, 0.769, 0.259))
	# 伪粗体：同色描边让字形更厚实，无需引入外部字体资源。
	lbl_quiz.add_theme_color_override("font_outline_color", Color(0.961, 0.769, 0.259))
	lbl_quiz.add_theme_constant_override("outline_size", 2)
	row.add_child(lbl_quiz)

	var lbl_cn := Label.new()
	lbl_cn.text = "答题"
	lbl_cn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_cn.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl_cn.add_theme_font_size_override("font_size", 26)
	lbl_cn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	lbl_cn.add_theme_color_override("font_outline_color", Color(0.30, 0.10, 0.08))
	lbl_cn.add_theme_constant_override("outline_size", 2)
	row.add_child(lbl_cn)

func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 1.0 or h <= 1.0:
		return
	# 切角横幅：两端斜切 + 上下两角也做小切角。
	var c: float = minf(cut, h * 0.45)
	var banner: PackedVector2Array = PackedVector2Array([
		Vector2(c, 0.0),
		Vector2(w - c, 0.0),
		Vector2(w, c),
		Vector2(w, h - c),
		Vector2(w - c, h),
		Vector2(c, h),
		Vector2(0.0, h - c),
		Vector2(0.0, c),
	])
	draw_colored_polygon(banner, banner_color)
	var outline: PackedVector2Array = banner.duplicate()
	outline.append(banner[0])
	draw_polyline(outline, banner_edge_color, 2.0, true)
	_draw_star(Vector2(w - 40.0, h * 0.5))

## 画一颗五角星：外顶点 5 个 + 内顶点 5 个交替，内半径取外半径的 0.382（经典比例）。
func _draw_star(center: Vector2) -> void:
	var r: float = 21.0 * _star_scale
	var inner: float = r * 0.382
	var pts: PackedVector2Array = PackedVector2Array()
	for i in range(10):
		var ang: float = -PI * 0.5 + float(i) * PI / 5.0
		var rad: float = r if i % 2 == 0 else inner
		pts.append(center + Vector2(cos(ang), sin(ang)) * rad)
	# 发光时先画一层放大的半透明星。
	if _glow > 0.001:
		var halo: PackedVector2Array = PackedVector2Array()
		for i in range(10):
			var ang2: float = -PI * 0.5 + float(i) * PI / 5.0
			var rad2: float = (r + 9.0) if i % 2 == 0 else (inner + 5.0)
			halo.append(center + Vector2(cos(ang2), sin(ang2)) * rad2)
		draw_colored_polygon(halo, Color(1.0, 0.85, 0.35, 0.45 * _glow))
	draw_colored_polygon(pts, star_color)
	var edge: PackedVector2Array = pts.duplicate()
	edge.append(pts[0])
	draw_polyline(edge, star_edge_color, 2.0, true)

## 答对时短暂放大并发光星星。
func celebrate() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_glow = 1.0
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_method(_set_star_scale, 1.7, 1.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_glow, 1.0, 0.0, 0.45)
	queue_redraw()

func _set_star_scale(v: float) -> void:
	_star_scale = v
	queue_redraw()

func _set_glow(v: float) -> void:
	_glow = v
	queue_redraw()
