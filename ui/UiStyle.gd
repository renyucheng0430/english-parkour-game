extends RefCounted

## 全局 UI 样式工具：把原先分散在 Menu.gd 里的面板 / 霓虹按钮 / 渐变贴图函数集中到这里，
## 供页面壳层、标签栏与各页面共用（逐像素保持原菜单的视觉参数）。
## 注意：不声明 class_name，调用方一律用 preload 引用，避免新脚本未进类缓存时解析失败。

## 统一深色面板样式（与菜单卡片、商城面板同一色系）。
static func panel_style(bg: Color, border: Color, border_width: int, radius: int,
		margin: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	if margin > 0:
		sb.set_content_margin_all(margin)
	return sb

## 霓虹按钮样式：在 panel_style 之上加外发光（shadow）与内边距，
## 用于开始按钮、页签、输入框等所有需要「发光」的控件。
static func neon_button_style(bg: Color, border: Color, glow: Color, width: int,
		radius: int) -> StyleBoxFlat:
	var sb := panel_style(bg, border, width, radius, 0)
	sb.shadow_color = glow
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 2)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb

## 水平渐变贴图（用于标题分隔线、卡片霓虹顶条、标签栏底部光带）。
static func gradient_texture(colors: Array) -> GradientTexture2D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	var last := maxi(1, colors.size() - 1)
	for i in colors.size():
		offs.append(float(i) / float(last))
		cols.append(colors[i])
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 8
	t.fill_from = Vector2(0.0, 0.0)
	t.fill_to = Vector2(1.0, 0.0)
	return t

## 径向柔光贴图（标题背后的呼吸光晕）。
static func radial_texture(inner: Color, outer: Color) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([inner,
		Color(inner.r, inner.g, inner.b, inner.a * 0.35), outer])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t
