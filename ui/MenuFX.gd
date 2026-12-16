class_name MenuFX
extends Control

## 首页未来感背景层（纯绘制，无贴图依赖）。
## 组成：深空渐变天幕 → 极光飘带 → 光晕 → 透视数据网格 → 上行光点 → 扫描光带
##      → 边框角标与刻度（HUD 感）。
## 全部由 _draw() 绘制并逐帧 queue_redraw()，不使用 shader，headless 下也不会报错。

const STRIPS := 44          ## 天幕渐变的横向条数
const AURORA_SEGS := 46     ## 每条极光的分段数
const MOTES := 52           ## 漂浮光点数量
const NODES := 18           ## 神经网络节点数量

const CYAN := Color(0.36, 0.92, 1.0)
const MAGENTA := Color(1.0, 0.36, 0.82)
const VIOLET := Color(0.58, 0.44, 1.0)
const LIME := Color(0.56, 1.0, 0.66)

var _t: float = 0.0
var _motes: Array = []
var _nodes: Array = []
var _seeded_for: Vector2 = Vector2(-1, -1)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_seed_motes()

func _process(delta: float) -> void:
	_t += delta
	if not is_equal_approx(size.x, _seeded_for.x) or not is_equal_approx(size.y, _seeded_for.y):
		_seed_motes()
	queue_redraw()

## 光点用固定随机种子生成，避免窗口尺寸变化时闪烁或跳变。
func _seed_motes() -> void:
	_seeded_for = size
	_motes.clear()
	_nodes.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261216
	var w := maxf(size.x, 1280.0)
	var h := maxf(size.y, 720.0)
	for _i in MOTES:
		_motes.append({
			"x": rng.randf_range(0.0, w),
			"y": rng.randf_range(0.0, h),
			"r": rng.randf_range(0.9, 2.4),
			"v": rng.randf_range(7.0, 26.0),
			"p": rng.randf_range(0.0, TAU),
			"hue": rng.randf(),
		})
	# 神经网络节点：归一化坐标 + 漂移相位，绘制时再按窗口尺寸还原。
	for _i in NODES:
		_nodes.append({
			"x": rng.randf_range(0.03, 0.97),
			"y": rng.randf_range(0.03, 0.60),
			"p": rng.randf_range(0.0, TAU),
			"r": rng.randf_range(1.6, 2.8),
		})

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 8.0:
		w = get_viewport_rect().size.x
		h = get_viewport_rect().size.y
	if w < 8.0 or h < 8.0:
		return
	_draw_sky(w, h)
	_draw_aurora(w, h)
	_draw_ai_mesh(w, h)
	_draw_glows(w, h)
	_draw_grid(w, h)
	_draw_motes(w, h)
	_draw_scan(w, h)
	_draw_frame(w, h)

## 深空底色：顶部近黑蓝 → 中部紫 → 底部深青，另加左右压暗，让中间内容更突出。
func _draw_sky(w: float, h: float) -> void:
	var c_top := Color(0.012, 0.016, 0.050)
	var c_mid := Color(0.045, 0.024, 0.112)
	var c_bot := Color(0.008, 0.052, 0.100)
	var band := h / float(STRIPS)
	for i in STRIPS:
		var f := (float(i) + 0.5) / float(STRIPS)
		var c: Color
		if f < 0.55:
			c = c_top.lerp(c_mid, f / 0.55)
		else:
			c = c_mid.lerp(c_bot, (f - 0.55) / 0.45)
		draw_rect(Rect2(-2.0, band * float(i) - 1.0, w + 4.0, band + 2.0), c,
			true, -1.0, false)
	# 左右压暗（近似晕影）
	var edge := w * 0.16
	for k in 6:
		var a := 0.05 - 0.008 * float(k)
		var ww := edge * (1.0 - float(k) / 6.0)
		draw_rect(Rect2(0.0, 0.0, ww, h), Color(0.0, 0.0, 0.02, a))
		draw_rect(Rect2(w - ww, 0.0, ww, h), Color(0.0, 0.0, 0.02, a))

## 极光飘带：三条正弦叠加的粗线，色相随时间缓慢漂移（青 → 蓝紫 → 品红）。
func _draw_aurora(w: float, h: float) -> void:
	for b in 3:
		var pts := PackedVector2Array()
		var base_y := h * (0.15 + 0.10 * float(b))
		var speed := 0.22 + 0.13 * float(b)
		var amp := h * (0.045 + 0.018 * float(b))
		for i in AURORA_SEGS:
			var x := w * float(i) / float(AURORA_SEGS - 1)
			var y := base_y
			y += sin(float(i) * 0.19 + _t * speed + float(b) * 1.7) * amp
			y += sin(float(i) * 0.058 - _t * speed * 1.5 + float(b)) * amp * 0.7
			pts.append(Vector2(x, y))
		var hue := fposmod(0.52 + 0.13 * float(b) + _t * 0.010, 1.0)
		var wide := Color.from_hsv(hue, 0.78, 1.0, 0.075)
		var thin := Color.from_hsv(hue, 0.58, 1.0, 0.100)
		draw_polyline(pts, wide, 74.0 + 16.0 * float(b), true)
		draw_polyline(pts, thin, 24.0, true)

## 神经网络星图：缓慢漂移的节点 + 近邻连线，给「AI」一个可读的视觉符号。
func _draw_ai_mesh(w: float, h: float) -> void:
	var pts: Array = []
	for n in _nodes:
		var px := (float(n["x"]) + sin(_t * 0.13 + float(n["p"])) * 0.012) * w
		var py := (float(n["y"]) + cos(_t * 0.11 + float(n["p"])) * 0.010) * h
		pts.append(Vector2(px, py))
	var max_d := w * 0.17
	for i in pts.size():
		var a: Vector2 = pts[i]
		for j in range(i + 1, pts.size()):
			var b: Vector2 = pts[j]
			var d := a.distance_to(b)
			if d < max_d:
				var k := 1.0 - d / max_d
				draw_line(a, b, Color(0.38, 0.88, 1.0, 0.10 * k), 1.0, true)
	for i in pts.size():
		var n: Dictionary = _nodes[i]
		var tw := 0.55 + 0.45 * sin(_t * 1.1 + float(n["p"]))
		var pp: Vector2 = pts[i]
		var rr := float(n["r"])
		draw_circle(pp, rr * 3.0, Color(0.42, 0.90, 1.0, 0.10 * tw), true, -1.0, true)
		draw_circle(pp, rr, Color(0.62, 0.96, 1.0, 0.55 * tw), true, -1.0, true)

## 大范围柔光：标题区一枚青色主光，左右各一枚紫 / 品红副光。
func _draw_glows(w: float, h: float) -> void:
	_soft_glow(Vector2(w * 0.5, h * 0.09), h * 0.34, Color(0.34, 0.86, 1.0, 0.16), 18)
	_soft_glow(Vector2(w * 0.13, h * 0.32), h * 0.24, Color(0.55, 0.30, 1.0, 0.11), 14)
	_soft_glow(Vector2(w * 0.89, h * 0.26), h * 0.22, Color(1.0, 0.34, 0.80, 0.10), 14)

## 由多层同心圆堆出的柔光：层数越多过渡越平滑，避免出现明显的「光圈边缘」。
func _soft_glow(center: Vector2, radius: float, col: Color, steps: int) -> void:
	for i in range(steps, 0, -1):
		var f := float(i) / float(steps)
		var a := col.a * pow(1.0 - f, 1.5) * 0.55
		draw_circle(center, radius * f, Color(col.r, col.g, col.b, a), true, -1.0, true)

## 透视数据网格：地平线以下向消失点收拢的纵线 + 向前滚动的横线 + 地平线光带。
func _draw_grid(w: float, h: float) -> void:
	var horizon := h * 0.615
	var vanish := Vector2(w * 0.5, horizon)
	var depth := h - horizon
	for i in range(-10, 11):
		var xb := w * 0.5 + float(i) * (w * 0.148)
		var a := 0.21 * (1.0 - absf(float(i)) / 12.5)
		draw_line(vanish, Vector2(xb, h + 2.0), Color(0.30, 0.90, 1.0, a), 1.0, true)
	var rows := 15
	var scroll := fposmod(_t * 0.26, 1.0)
	for i in rows:
		var f := (float(i) + scroll) / float(rows)
		var y := horizon + pow(f, 2.6) * depth
		var a := 0.055 + 0.17 * pow(f, 1.4)
		draw_line(Vector2(0.0, y), Vector2(w, y), Color(0.36, 0.92, 1.0, a), 1.0, true)
	for k in 3:
		draw_rect(Rect2(0.0, horizon - 2.0 - float(k) * 4.0, w, 2.5),
			Color(0.46, 0.95, 1.0, 0.10 - 0.025 * float(k)))

## 上行光点：缓慢向上飘并呼吸闪烁，色相在青紫区间内随机分布。
func _draw_motes(w: float, h: float) -> void:
	for m in _motes:
		var y := fposmod(float(m["y"]) - _t * float(m["v"]), h + 24.0) - 12.0
		var x := float(m["x"]) + sin(_t * 0.6 + float(m["p"])) * 6.0
		var tw := 0.45 + 0.55 * (0.5 + 0.5 * sin(_t * 1.7 + float(m["p"])))
		var hue := fposmod(0.47 + float(m["hue"]) * 0.30, 1.0)
		var c := Color.from_hsv(hue, 0.55, 1.0, 0.55 * tw)
		var p := Vector2(x, y)
		var r := float(m["r"])
		draw_circle(p, r * 3.4, Color(c.r, c.g, c.b, c.a * 0.16), true, -1.0, true)
		draw_circle(p, r, c, true, -1.0, true)

## 扫描光带 + 极淡的横向扫描线（CRT 质感）。
func _draw_scan(w: float, h: float) -> void:
	var sy := fposmod(_t * 44.0, h + 260.0) - 130.0
	for k in 6:
		var a := 0.030 * (1.0 - float(k) / 6.0)
		draw_rect(Rect2(0.0, sy + float(k) * 9.0, w, 9.0), Color(0.55, 0.95, 1.0, a))
	var y := 0.0
	while y < h:
		draw_rect(Rect2(0.0, y, w, 1.0), Color(0.0, 0.0, 0.0, 0.05))
		y += 5.0

## 边框角标：四角四色（青 / 品红 / 紫 / 柠檬绿），加上边框细线与顶部刻度。
func _draw_frame(w: float, h: float) -> void:
	draw_rect(Rect2(10.0, 10.0, w - 20.0, h - 20.0), Color(0.40, 0.90, 1.0, 0.09), false, 1.0)
	var l := 54.0
	draw_polyline(PackedVector2Array([
		Vector2(10.0, 10.0 + l), Vector2(10.0, 10.0), Vector2(10.0 + l, 10.0)]),
		Color(CYAN.r, CYAN.g, CYAN.b, 0.70), 2.0, true)
	draw_polyline(PackedVector2Array([
		Vector2(w - 10.0 - l, 10.0), Vector2(w - 10.0, 10.0), Vector2(w - 10.0, 10.0 + l)]),
		Color(MAGENTA.r, MAGENTA.g, MAGENTA.b, 0.70), 2.0, true)
	draw_polyline(PackedVector2Array([
		Vector2(w - 10.0, h - 10.0 - l), Vector2(w - 10.0, h - 10.0), Vector2(w - 10.0 - l, h - 10.0)]),
		Color(VIOLET.r, VIOLET.g, VIOLET.b, 0.70), 2.0, true)
	draw_polyline(PackedVector2Array([
		Vector2(10.0 + l, h - 10.0), Vector2(10.0, h - 10.0), Vector2(10.0, h - 10.0 - l)]),
		Color(LIME.r, LIME.g, LIME.b, 0.55), 2.0, true)
	var x := 96.0
	while x < w - 96.0:
		draw_rect(Rect2(x, 10.0, 2.0, 6.0), Color(0.40, 0.90, 1.0, 0.22))
		x += 68.0