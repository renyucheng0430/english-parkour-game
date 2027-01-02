extends RefCounted

## 全局 UI 设计令牌与样式工厂（v2「神经玻璃 / Neural Glass」）。
##
## 一套视觉语言，四个层级：
##   L0 背景层：深空渐变 + 极光 + 透视网格 + 光点 + 扫描带（ui/MenuFX.gd，所有页面共用同一份）；
##   L1 氛围层：标题柔光、极淡的投影，用来把内容「托」起来；
##   L2 玻璃层：半透明面板 / 卡片（低透明度底 + 1px 冷色描边 + 柔和外发光），靠亮度而非色块区分层级；
##   L3 强调层：青 → 紫 → 品红三色霓虹，只给主行动点、当前标签与选中态，避免大面积高饱和。
##
## 动效原则：流光 / 悬停提亮 / 淡入，单次 ≤ 200ms，只改颜色与透明度、不改布局，绝不阻塞输入。
##
## 注意：不声明 class_name，调用方一律 preload 引用，避免新脚本未进类缓存时解析失败。

## ── 设计令牌 ──────────────────────────────────────────────────────

## 深色科技底（MenuFX 的天幕已覆盖整屏，这里给页面内的实体块打底）。
const BG_DEEP := Color(0.012, 0.018, 0.042)
## 玻璃三档：卡片 / 面板 / 浮层（越往上越亮、越不透明）。
const GLASS_CARD := Color(0.043, 0.062, 0.110, 0.80)
const GLASS_PANEL := Color(0.051, 0.072, 0.126, 0.88)
const GLASS_FLOAT := Color(0.070, 0.098, 0.166, 0.96)
## 1px 细描边（未选中时的「发丝线」）。
const HAIRLINE := Color(0.44, 0.72, 0.94, 0.22)

## 霓虹三主色 + 语义色。
const ACCENT := Color(0.36, 0.94, 1.0)
const ACCENT_2 := Color(0.66, 0.53, 1.0)
const ACCENT_3 := Color(1.0, 0.42, 0.84)
const GOLD := Color(1.0, 0.85, 0.30)
const OK := Color(0.34, 0.96, 0.63)
const WARN := Color(1.0, 0.76, 0.34)
const DANGER := Color(1.0, 0.44, 0.52)

## 文字四档：主 / 次 / 弱 / 禁用。均按深色底做过对比度校验（弱文字 ≥ 6:1）。
const TEXT_MAIN := Color(0.93, 0.97, 1.0)
const TEXT_SUB := Color(0.68, 0.80, 0.92)
const TEXT_MUTED := Color(0.51, 0.62, 0.75)
const TEXT_DISABLED := Color(0.40, 0.47, 0.56)

## 圆角四档：小控件 / 输入与按钮 / 卡片 / 浮层与胶囊。
const R_SM := 8
const R_MD := 12
const R_LG := 16
const R_XL := 22

## ── 基础样式 ──────────────────────────────────────────────────────

## 统一深色面板样式（保留原有签名：老代码仍在用）。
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

## 玻璃面板：level 0 = 卡片 / 1 = 面板 / 2 = 浮层。
## 描边用强调色的低透明度版本，外发光很淡——层级主要靠底色亮度拉开，不靠粗描边。
static func glass(accent: Color = ACCENT, radius: int = R_LG, margin: int = 0,
		level: int = 0, border_alpha: float = 0.34) -> StyleBoxFlat:
	var bg := GLASS_CARD
	var glow_a := 0.10
	var glow_size := 8
	if level == 1:
		bg = GLASS_PANEL
		glow_a = 0.14
		glow_size = 12
	elif level >= 2:
		bg = GLASS_FLOAT
		glow_a = 0.20
		glow_size = 20
	var sb := panel_style(bg, Color(accent.r, accent.g, accent.b, border_alpha), 1, radius, margin)
	sb.shadow_color = Color(accent.r, accent.g, accent.b, glow_a)
	sb.shadow_size = glow_size
	sb.shadow_offset = Vector2(0, 3)
	return sb

## 强调色的低透明度变体（描边 / 底纹 / 光晕统一用它，避免各处手写 alpha）。
static func alpha_of(accent: Color, a: float) -> Color:
	return Color(accent.r, accent.g, accent.b, a)

## 把一张玻璃样式刷成三态之一：idle / hover / active。
## state="active" 时描边加粗到 2px 并强化外发光，作为「已选中 / 当前」的唯一视觉信号。
static func paint_glass(sb: StyleBoxFlat, accent: Color, state: String, level: int = 0) -> void:
	if sb == null:
		return
	var base := GLASS_CARD
	if level == 1:
		base = GLASS_PANEL
	elif level >= 2:
		base = GLASS_FLOAT
	match state:
		"active":
			sb.bg_color = base.lightened(0.07)
			sb.border_color = Color(0.78, 1.0, 1.0, 1.0)
			sb.set_border_width_all(2)
			sb.shadow_color = Color(0.34, 0.92, 1.0, 0.42)
			sb.shadow_size = 18
		"hover":
			sb.bg_color = base.lightened(0.05)
			sb.border_color = Color(accent.r, accent.g, accent.b, 0.90)
			sb.set_border_width_all(2)
			sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.34)
			sb.shadow_size = 14
		_:
			sb.bg_color = base
			sb.border_color = Color(accent.r, accent.g, accent.b, 0.34)
			sb.set_border_width_all(1)
			sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.12)
			sb.shadow_size = 8

## ── 按钮：六种变体，统一圆角 / 描边 / 辉光 / 禁用态 ─────────────────
##
## primary 主行动（青）/ accent 次行动（紫）/ gold 词包（金）/ success 正向（绿）
## ghost 普通（玻璃）/ danger 破坏性（红）。所有变体都补齐 disabled 与 focus，
## 保证键盘 Tab 聚焦看得见、禁用态可辨认（不再依赖引擎默认主题）。

static func style_button(btn: Button, variant: String = "ghost", radius: int = R_MD,
		accent_override: Color = Color(0, 0, 0, 0)) -> void:
	if btn == null:
		return
	var bg := GLASS_CARD
	var border := HAIRLINE
	var glow := Color(0, 0, 0, 0)
	var text := TEXT_MAIN
	var hover_bg := GLASS_PANEL.lightened(0.06)
	var hover_border := alpha_of(ACCENT, 0.85)
	var hover_glow := alpha_of(ACCENT, 0.26)
	var press_bg := GLASS_PANEL
	var press_border := ACCENT
	match variant:
		"primary":
			bg = Color(0.02, 0.32, 0.52, 0.96)
			border = Color(0.55, 1.0, 1.0, 0.85)
			glow = Color(0.22, 0.86, 1.0, 0.45)
			text = Color(1.0, 1.0, 1.0)
			hover_bg = Color(0.03, 0.46, 0.70, 1.0)
			hover_border = Color(0.80, 1.0, 1.0, 1.0)
			hover_glow = Color(0.35, 0.95, 1.0, 0.62)
			press_bg = Color(0.02, 0.25, 0.41, 1.0)
			press_border = Color(0.60, 1.0, 1.0, 1.0)
		"accent":
			bg = Color(0.16, 0.11, 0.34, 0.95)
			border = Color(0.72, 0.58, 1.0, 0.78)
			glow = Color(0.52, 0.38, 1.0, 0.32)
			text = Color(0.96, 0.93, 1.0)
			hover_bg = Color(0.24, 0.17, 0.48, 1.0)
			hover_border = Color(0.84, 0.74, 1.0, 1.0)
			hover_glow = Color(0.60, 0.44, 1.0, 0.52)
			press_bg = Color(0.12, 0.08, 0.26, 1.0)
			press_border = Color(0.78, 0.64, 1.0, 1.0)
		"gold":
			bg = Color(0.16, 0.12, 0.04, 0.92)
			border = Color(1.0, 0.85, 0.30, 0.64)
			glow = Color(1.0, 0.72, 0.20, 0.22)
			text = Color(1.0, 0.93, 0.72)
			hover_bg = Color(0.24, 0.18, 0.06, 0.98)
			hover_border = Color(1.0, 0.92, 0.56, 1.0)
			hover_glow = Color(1.0, 0.78, 0.28, 0.40)
			press_bg = Color(0.13, 0.10, 0.03, 1.0)
			press_border = Color(1.0, 0.86, 0.42, 1.0)
		"success":
			bg = Color(0.03, 0.24, 0.16, 0.92)
			border = Color(0.34, 0.96, 0.63, 0.62)
			glow = Color(0.24, 0.90, 0.55, 0.22)
			text = Color(0.90, 1.0, 0.95)
			hover_bg = Color(0.05, 0.36, 0.24, 0.98)
			hover_border = Color(0.56, 1.0, 0.76, 1.0)
			hover_glow = Color(0.34, 0.96, 0.62, 0.42)
			press_bg = Color(0.02, 0.18, 0.12, 1.0)
			press_border = Color(0.44, 1.0, 0.68, 1.0)
		"danger":
			bg = Color(0.26, 0.08, 0.12, 0.92)
			border = Color(1.0, 0.44, 0.52, 0.72)
			glow = Color(0.95, 0.28, 0.34, 0.22)
			text = Color(1.0, 0.90, 0.92)
			hover_bg = Color(0.38, 0.12, 0.17, 0.98)
			hover_border = Color(1.0, 0.62, 0.66, 1.0)
			hover_glow = Color(1.0, 0.38, 0.44, 0.44)
			press_bg = Color(0.20, 0.06, 0.09, 1.0)
			press_border = Color(1.0, 0.52, 0.56, 1.0)
		_:
			# 普通玻璃按钮：可传入本页强调色（联机玩法的糖果色、游戏标签的地图色等）。
			if accent_override.a > 0.0:
				border = alpha_of(accent_override, 0.45)
				glow = alpha_of(accent_override, 0.14)
				hover_border = accent_override.lightened(0.25)
				hover_glow = alpha_of(accent_override, 0.32)
				press_border = accent_override
	btn.add_theme_stylebox_override("normal", neon_button_style(bg, border, glow, 1, radius))
	btn.add_theme_stylebox_override("hover", neon_button_style(hover_bg, hover_border, hover_glow, 2, radius))
	btn.add_theme_stylebox_override("pressed", neon_button_style(press_bg, press_border, glow, 2, radius))
	btn.add_theme_stylebox_override("focus", neon_button_style(
		bg, alpha_of(ACCENT, 0.95), alpha_of(ACCENT, 0.45), 2, radius))
	btn.add_theme_stylebox_override("disabled", neon_button_style(
		Color(0.055, 0.070, 0.100, 0.72), Color(0.38, 0.46, 0.56, 0.30),
		Color(0, 0, 0, 0), 1, radius))
	btn.add_theme_color_override("font_color", text)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.86, 0.96, 1.0))
	btn.add_theme_color_override("font_focus_color", text)
	btn.add_theme_color_override("font_disabled_color", TEXT_DISABLED)

## 输入框 / 下拉框：未聚焦是玻璃底 + 发丝线，聚焦时描边与辉光切到强调色（键盘操作可见）。
static func style_input(ctrl: Control, accent: Color = ACCENT, radius: int = R_MD) -> void:
	if ctrl == null:
		return
	ctrl.add_theme_stylebox_override("normal", panel_style(
		Color(0.020, 0.030, 0.058, 0.92), alpha_of(accent, 0.30), 1, radius, 12))
	ctrl.add_theme_stylebox_override("focus", neon_button_style(
		Color(0.028, 0.044, 0.082, 0.98), alpha_of(accent, 0.90), alpha_of(accent, 0.30), 2, radius))
	ctrl.add_theme_stylebox_override("read_only", panel_style(
		Color(0.030, 0.038, 0.056, 0.72), Color(0.38, 0.46, 0.56, 0.24), 1, radius, 12))
	ctrl.add_theme_color_override("font_color", TEXT_MAIN)
	ctrl.add_theme_color_override("font_placeholder_color", alpha_of(TEXT_MUTED, 0.85))
	ctrl.add_theme_color_override("caret_color", accent)
	ctrl.add_theme_color_override("selection_color", alpha_of(accent, 0.28))
	ctrl.add_theme_color_override("font_readonly_color", TEXT_MUTED)
	if ctrl is OptionButton:
		var ob := ctrl as OptionButton
		ob.add_theme_stylebox_override("hover", neon_button_style(
			Color(0.040, 0.058, 0.098, 0.98), alpha_of(accent, 0.60), alpha_of(accent, 0.18), 2, radius))
		ob.add_theme_stylebox_override("pressed", neon_button_style(
			Color(0.030, 0.046, 0.082, 1.0), alpha_of(accent, 0.80), alpha_of(accent, 0.24), 2, radius))

## ── 字体层级：一套字号，各处复用（避免每个页面各写一个数字）──────────

## 眉标（mono 大写 + 字距）：AI · LEARNING ENGINE 这类装饰性上行文字。
static func kicker_label(text: String, accent: Color = ACCENT, size: int = 12) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", alpha_of(accent, 0.80))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## 页面主标题（带冷色辉光描边，与首页标题同一套发光方式）。
static func title_label(text: String, size: int = 34, accent: Color = ACCENT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", TEXT_MAIN)
	l.add_theme_color_override("font_shadow_color", alpha_of(accent, 0.55))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 0)
	l.add_theme_constant_override("shadow_outline_size", 12)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## 正文 / 副标题 / 弱提示。
static func text_label(text: String, size: int = 17, color: Color = TEXT_SUB) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## 小节标题：左侧一根强调色竖条 + 文字，替代原来「整段金色粗体」的做法。
static func section_label(text: String, accent: Color = ACCENT) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bar := ColorRect.new()
	bar.color = accent
	bar.custom_minimum_size = Vector2(3, 18)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)

	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 19)
	l.add_theme_color_override("font_color", text_color(accent))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	return row

## 强调色文字的可读版本：把饱和强调色混白，保证在深底上仍然清晰。
static func text_color(accent: Color) -> Color:
	return accent.lerp(Color(0.96, 0.99, 1.0), 0.45)

## ── 贴图 ──────────────────────────────────────────────────────────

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

## 三色霓虹渐变（青 → 紫 → 品红），标签栏光带与页面分隔线共用。
static func neon_ramp() -> Array:
	return [Color(0.36, 0.94, 1.0), Color(0.66, 0.53, 1.0), Color(1.0, 0.42, 0.84)]
