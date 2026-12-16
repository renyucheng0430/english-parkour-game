class_name QuizPanelFrame
extends Control

## 答题面板外框：低多边形游戏风的切角八边形深蓝紫粗描边框 + 米白羊皮纸内衬。
##
## 全部视觉由 _draw() 以多边形绘制，不引入任何贴图 / 字体资源。
## 顶点算法（给定矩形 (0,0,w,h) 与切角尺寸 c）：
##   (c,0) (w-c,0) (w,c) (w,h-c) (w-c,h) (c,h) (0,h-c) (0,c)
## 内衬 = 外框沿各边法线向内偏移 border_width 后的同构八边形，
## 此时切角边长变为 c - d * (2 - sqrt(2))（45° 斜边内移 d 的精确结果）。

## 外框深蓝紫（描边层）。
var frame_color: Color = Color(0.169, 0.176, 0.369)
## 外框外缘细线颜色（比描边层更深，压住轮廓）。
var frame_edge_color: Color = Color(0.106, 0.110, 0.243)
## 内衬羊皮纸米白。
var inner_color: Color = Color(0.949, 0.929, 0.878)
## 羊皮纸斜向纹理线颜色（半透明）。
var texture_color: Color = Color(0.831, 0.788, 0.667, 0.30)
## 描边宽度：外轮廓到内衬的距离。
var border_width: float = 16.0
## 四角 45° 切角边长。
var corner_cut: float = 40.0
## 是否绘制柔和投影。
var has_shadow: bool = true
## 投影颜色（含 alpha）。
var shadow_color: Color = Color(0.04, 0.04, 0.10, 0.30)

func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 1.0 or h <= 1.0:
		return
	var outer: PackedVector2Array = _octagon(w, h, corner_cut)
	if has_shadow:
		_draw_shadow(outer)
	# 深蓝紫描边框。
	draw_colored_polygon(outer, frame_color)
	draw_polyline(_closed(outer), frame_edge_color, 2.0, true)
	# 米白羊皮纸内衬。
	var inner: PackedVector2Array = _inner_octagon(w, h, corner_cut, border_width)
	if inner.size() < 3:
		return
	draw_colored_polygon(inner, inner_color)
	_draw_texture(inner)
	_draw_inner_shadow(inner)
	_draw_chest_icon(inner)

## 返回内衬（羊皮纸）区域，供 QuizUI 摆放子控件。
func inner_rect() -> Rect2:
	return Rect2(border_width, border_width, maxf(size.x - border_width * 2.0, 0.0), maxf(size.y - border_width * 2.0, 0.0))

## 切角八边形的八个顶点（顺时针，屏幕坐标系 y 向下）。
func _octagon(w: float, h: float, cut: float) -> PackedVector2Array:
	var c: float = minf(cut, minf(w, h) * 0.5)
	return PackedVector2Array([
		Vector2(c, 0.0),
		Vector2(w - c, 0.0),
		Vector2(w, c),
		Vector2(w, h - c),
		Vector2(w - c, h),
		Vector2(c, h),
		Vector2(0.0, h - c),
		Vector2(0.0, c),
	])

## 外框向内偏移 d 后的八边形（即羊皮纸内衬轮廓）。
func _inner_octagon(w: float, h: float, cut: float, d: float) -> PackedVector2Array:
	var iw: float = maxf(w - d * 2.0, 1.0)
	var ih: float = maxf(h - d * 2.0, 1.0)
	# 45° 斜边内移 d 时，其截距变化为 d*(2-sqrt(2))。
	var ic: float = maxf(cut - d * (2.0 - sqrt(2.0)), 2.0)
	var pts: PackedVector2Array = _octagon(iw, ih, ic)
	for i in pts.size():
		pts[i] = pts[i] + Vector2(d, d)
	return pts

## 多边形首尾相接（用于闭合描线）。
func _closed(poly: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = poly.duplicate()
	if out.size() > 0:
		out.append(out[0])
	return out

## 多边形整体平移。
func _offset_points(poly: PackedVector2Array, off: Vector2) -> PackedVector2Array:
	var out: PackedVector2Array = poly.duplicate()
	for i in out.size():
		out[i] = out[i] + off
	return out

## 多边形包围盒。
func _bounds(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var r: Rect2 = Rect2(poly[0], Vector2.ZERO)
	for i in range(1, poly.size()):
		r = r.expand(poly[i])
	return r

## 多边形有向面积符号（用于判定内外侧）。
func _poly_sign(poly: PackedVector2Array) -> float:
	var s: float = 0.0
	var n: int = poly.size()
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return signf(s)

## 把线段裁剪到凸多边形内部（参数化半平面裁剪）。
## 返回裁剪后的线段顶点数组（0 个或 2 个点）；完全在外则返回空数组。
func _clip_segment(poly: PackedVector2Array, p1: Vector2, p2: Vector2) -> PackedVector2Array:
	var sign_v: float = _poly_sign(poly)
	var d: Vector2 = p2 - p1
	var t_min: float = 0.0
	var t_max: float = 1.0
	var n: int = poly.size()
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var e: Vector2 = b - a
		# 内法线：使 f(P) = m·(P-a) 在多边形内部为正。
		var m: Vector2 = Vector2(-e.y, e.x) * sign_v
		var f0: float = m.dot(p1 - a)
		var fd: float = m.dot(d)
		if absf(fd) < 0.00001:
			if f0 < 0.0:
				return PackedVector2Array()
			continue
		var t: float = -f0 / fd
		if fd > 0.0:
			t_min = maxf(t_min, t)
		else:
			t_max = minf(t_max, t)
		if t_min > t_max:
			return PackedVector2Array()
	return PackedVector2Array([p1 + d * t_min, p1 + d * t_max])

## 柔和投影：多层半透明多边形向下向右偏移叠加。
func _draw_shadow(outer: PackedVector2Array) -> void:
	var layers: int = 5
	for i in range(layers, 0, -1):
		var t: float = float(i) / float(layers)
		var col: Color = shadow_color
		col.a = shadow_color.a * (1.0 - t) * 0.7
		draw_colored_polygon(_offset_points(outer, Vector2(5.0 * t, 8.0 * t)), col)

## 羊皮纸斜向纹理：一组 45° 平行线，裁剪到内衬轮廓内。
func _draw_texture(inner: PackedVector2Array) -> void:
	var step: float = 16.0
	var dir: Vector2 = Vector2(1.0, 1.0).normalized()
	var nrm: Vector2 = Vector2(-dir.y, dir.x)
	var bounds: Rect2 = _bounds(inner)
	# 投影范围：把包围盒四角投影到法线方向，得到需要覆盖的偏移区间。
	var s_min: float = INF
	var s_max: float = -INF
	for i in range(4):
		var corner: Vector2 = bounds.position + Vector2(bounds.size.x * float(i % 2), bounds.size.y * float(i / 2))
		var s: float = corner.dot(nrm)
		s_min = minf(s_min, s)
		s_max = maxf(s_max, s)
	var start: float = floor(s_min / step) * step
	var count: int = int((s_max - start) / step) + 1
	for i in range(count + 1):
		var s: float = start + float(i) * step
		var origin: Vector2 = nrm * s
		var seg: PackedVector2Array = _clip_segment(inner, origin - dir * 4000.0, origin + dir * 4000.0)
		if seg.size() >= 2:
			draw_line(seg[0], seg[1], texture_color, 1.0, true)

## 内衬边缘内阴影：多层逐渐变窄、变深的描线。
func _draw_inner_shadow(inner: PackedVector2Array) -> void:
	var steps: int = 6
	for i in range(steps):
		var t: float = float(i) / float(steps - 1)
		var width: float = 1.0 + (1.0 - t) * 9.0
		var col: Color = Color(0.36, 0.31, 0.22, 0.02 + t * 0.05)
		draw_polyline(_closed(inner), col, width, true)

## 右下角装饰性金色宝箱图标（纯几何绘制）。
## 放在羊皮纸右下角、选项/反馈区右侧留白处，不遮挡内容。
func _draw_chest_icon(inner: PackedVector2Array) -> void:
	var b: Rect2 = _bounds(inner)
	var w: float = 40.0
	var h: float = 34.0
	var x: float = b.end.x - 66.0
	var y: float = b.end.y - 56.0
	var gold: Color = Color(0.851, 0.635, 0.153)
	var gold_light: Color = Color(0.949, 0.788, 0.290)
	var gold_dark: Color = Color(0.545, 0.376, 0.086)
	# 箱体。
	draw_rect(Rect2(x, y + 12.0, w, h - 12.0), gold)
	# 箱盖（上窄下宽的梯形）。
	draw_colored_polygon(PackedVector2Array([
		Vector2(x - 2.0, y + 14.0),
		Vector2(x + 5.0, y),
		Vector2(x + w - 5.0, y),
		Vector2(x + w + 2.0, y + 14.0),
	]), gold_light)
	# 锁扣与金属包边。
	draw_rect(Rect2(x + w * 0.5 - 5.0, y + 14.0, 10.0, 12.0), gold_dark)
	draw_rect(Rect2(x, y + 12.0, w, 3.0), gold_dark)
	draw_rect(Rect2(x, y + 12.0, w, h - 12.0), gold_dark, false, 2.0)
