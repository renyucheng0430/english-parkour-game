extends RefCounted

## 页面公共部件（组合件）：把「眉标 + 标题 + 副标题 + 流光滑条」这套页头、
## 状态胶囊、数据小卡、淡入动效集中实现，保证首页之外的各标签页长得像同一个产品。
##
## 只做组合，不产生业务逻辑；所有颜色 / 圆角 / 字号都取自 ui/UiStyle.gd 的令牌。
## 与 UiStyle 一样不声明 class_name，调用方 preload 使用。

const UiStyle = preload("res://ui/UiStyle.gd")
const FlowBar = preload("res://ui/GradientFlow.gd")

## 流光细线：默认 2px，青 → 紫 → 品红缓慢流动。
static func flow_bar(height: float = 2.0, speed: float = 0.16,
		intensity: float = 0.95) -> Control:
	var bar := FlowBar.new()
	bar.custom_minimum_size = Vector2(0, height)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.speed = speed
	bar.intensity = intensity
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar

## 静态发丝线（不需要动效的分隔处用它，省一次逐帧绘制）。
static func hairline(accent: Color = UiStyle.ACCENT, alpha: float = 0.30,
		height: float = 1.0) -> ColorRect:
	var line := ColorRect.new()
	line.color = Color(accent.r, accent.g, accent.b, alpha)
	line.custom_minimum_size = Vector2(0, height)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line

## 状态胶囊：小圆角玻璃底 + 强调色描边，用于「老师在线 / 当前词包 / 难度」等短状态。
static func chip(text: String, accent: Color = UiStyle.ACCENT, font_size: int = 13) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiStyle.panel_style(
		Color(0.06, 0.09, 0.15, 0.80), Color(accent.r, accent.g, accent.b, 0.55), 1, UiStyle.R_XL, 0)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", UiStyle.text_color(accent))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	p.set_meta("label", l)
	return p

## 改胶囊文案与颜色（状态变化时复用同一个节点，避免频繁增删控件）。
static func set_chip(p: PanelContainer, text: String, accent: Color) -> void:
	if p == null:
		return
	var l: Label = p.get_meta("label", null) as Label
	if l != null:
		l.text = text
		l.add_theme_color_override("font_color", UiStyle.text_color(accent))
	var sb := p.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.55)
		sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.0)

## 页面页头：眉标（大写 + 字距）/ 主标题 / 副标题 / 可选右侧状态槽 / 流光滑条。
## 所有标签页都用它开头，保证「同一个产品」的第一眼观感。
static func page_header(kicker: String, title: String, subtitle: String,
		accent: Color = UiStyle.ACCENT, status: Control = null) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)

	var texts := VBoxContainer.new()
	texts.add_theme_constant_override("separation", 1)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(texts)

	var kick := UiStyle.kicker_label(kicker, accent, 12)
	_soft_shadow(kick, 0.55)
	texts.add_child(kick)

	var t := UiStyle.title_label(title, 34, accent)
	texts.add_child(t)

	if not subtitle.is_empty():
		var sub := UiStyle.text_label(subtitle, 15, UiStyle.TEXT_SUB)
		# 页头没有底板，文字直接叠在动态极光上：加一层极淡的暗影，亮度波动时仍然清楚。
		_soft_shadow(sub, 0.50)
		texts.add_child(sub)

	if status != null:
		status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(status)

	var rule := flow_bar(2.0)
	rule.name = "HeaderRule"
	box.add_child(rule)
	return box

## 内容列宽度：宽屏封顶 1176px（= 1280 − 两侧留白），窄屏按视口收缩，避免横向裁切。
static func content_width(viewport_w: float, side_margin: float) -> float:
	return maxf(640.0, minf(1176.0, viewport_w - side_margin * 2.0))

## 让内容列宽度跟随窗口尺寸：初始设一次，之后随页面 resized 重算（每个页面只绑定一次）。
static func bind_content_width(page: Control, box: Control, side_margin: float) -> void:
	if page == null or box == null:
		return
	box.custom_minimum_size.x = content_width(page.get_viewport_rect().size.x, side_margin)
	page.resized.connect(func() -> void:
		if is_instance_valid(box):
			box.custom_minimum_size.x = content_width(page.get_viewport_rect().size.x, side_margin))

## 给文字加极淡的黑色投影：动态背景亮度波动时仍保持可读（不改字号与布局）。
static func _soft_shadow(l: Label, alpha: float) -> void:
	if l == null:
		return
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, alpha))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 2)

## 数据小卡：一个大数字 + 一行说明，用于学习报告的顶部指标条。
static func stat_tile(caption: String, value: String, accent: Color = UiStyle.ACCENT) -> PanelContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiStyle.glass(accent, UiStyle.R_MD, 0, 0, 0.30)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	p.add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(vb)

	var v := Label.new()
	v.name = "Value"
	v.text = value
	v.add_theme_font_size_override("font_size", 26)
	v.add_theme_color_override("font_color", UiStyle.text_color(accent))
	v.add_theme_color_override("font_shadow_color", Color(accent.r, accent.g, accent.b, 0.45))
	v.add_theme_constant_override("shadow_offset_x", 0)
	v.add_theme_constant_override("shadow_offset_y", 0)
	v.add_theme_constant_override("shadow_outline_size", 8)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(v)

	var c := Label.new()
	c.text = caption
	c.add_theme_font_size_override("font_size", 12)
	c.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(c)
	return p

## 玻璃卡片 + 三态悬停：idle / hover / active（active 由 selected_getter 决定，
## 这样「鼠标悬停」与「已选中」不会互相覆盖）。
static func hoverable_card(panel: PanelContainer, accent: Color, level: int = 0,
		selected_getter: Callable = Callable()) -> void:
	if panel == null:
		return
	panel.mouse_entered.connect(func() -> void:
		_load_card_state(panel, accent, level, "hover", selected_getter))
	panel.mouse_exited.connect(func() -> void:
		var sel := false
		if selected_getter.is_valid():
			sel = bool(selected_getter.call())
		_load_card_state(panel, accent, level, "active" if sel else "idle", selected_getter))

static func _load_card_state(panel: PanelContainer, accent: Color, level: int, state: String,
		_selected_getter: Callable) -> void:
	var sb := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if sb == null:
		return
	UiStyle.paint_glass(sb, accent, state, level)
	# 悬停时轻微提亮（0.12s，只改 modulate，不影响布局与命中区）。
	var tw := panel.create_tween()
	tw.set_trans(Tween.TRANS_SINE)
	tw.tween_property(panel, "modulate", Color(1.06, 1.06, 1.08) if state == "hover" else Color.WHITE, 0.12)

## 页面进入淡入：只动 modulate，不阻塞输入（切标签后可以立刻点击）。
static func fade_in(node: Control, duration: float = 0.18) -> void:
	if node == null:
		return
	node.modulate.a = 0.0
	var tw := node.create_tween()
	tw.set_trans(Tween.TRANS_SINE)
	tw.tween_property(node, "modulate:a", 1.0, duration)
