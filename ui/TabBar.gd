extends Control

## 顶部标签栏（Chrome 风格）：页签 / 关闭按钮 / 溢出总览 / 横向滚动。
## 只负责绘制与输入，标签数据由 ui/TabHost.gd 通过 set_tabs() 下发，
## 交互结果用信号回抛给壳层，避免视图与标签表互相持有状态。
##
## 输入约定（与方案一致）：
## - 左键点击页签 = 切换；页签 hover 时右侧显示「×」，点「×」= 关闭（触摸设备常显）。
## - 中键点页签 = 关闭（首页由壳层拒绝）。
## - 标签栏内横向拖动 = 滚动（位移超过 8px 视为拖动，不再触发切换）。
## - 滚轮在标签栏上 = 横向滚动。
## - 所有页签控件 focus_mode=FOCUS_NONE / mouse_filter=IGNORE，键盘焦点不会被页签抢走。

signal tab_selected(index: int)
signal tab_close_requested(index: int)

const UiStyle = preload("res://ui/UiStyle.gd")
const UiParts = preload("res://ui/UiParts.gd")

## 视角色值：统一取 ui/UiStyle.gd 的「神经玻璃」令牌（深色玻璃底 + 青紫霓虹 + 发丝描边）。
## 当前页签用该页自己的强调色（首页青 / 词包金 / 报告蓝 / AI 紫），一眼能看出在哪一页。
const BAR_BG := Color(0.020, 0.030, 0.058, 0.90)
const ACTIVE_BG := Color(0.035, 0.185, 0.250, 0.92)
const ACTIVE_BORDER := Color(0.62, 0.98, 1.0, 0.95)
const ACTIVE_GLOW := Color(0.25, 0.88, 1.0, 0.38)
const ACTIVE_TEXT := Color(0.88, 1.0, 1.0)
const IDLE_BG := Color(0.045, 0.062, 0.104, 0.72)
const IDLE_BORDER := Color(0.44, 0.72, 0.94, 0.20)
const HOVER_BORDER := Color(0.56, 0.90, 1.0, 0.78)
const IDLE_TEXT := Color(0.68, 0.80, 0.92)
const IDLE_HOVER_TEXT := Color(1.0, 1.0, 1.0)

## 页签宽度基准（1280×720 下）：最小 / 最大 / 页签间距。
const MIN_W := 96.0
const MAX_W := 220.0
const TAB_GAP := 6.0
## 拖动判定阈值（像素）。
const DRAG_THRESHOLD := 8.0

var font_size: int = 17
var bar_height: float = 46.0
var tab_height: float = 32.0

var _bg: ColorRect
var _rule: Control
var _scroll: ScrollContainer
var _box: HBoxContainer
var _overflow_btn: Button
var _fade_l: TextureRect
var _fade_r: TextureRect
var _popup: PanelContainer
var _popup_box: VBoxContainer

var _items: Array[Control] = []
var _metas: Array = []
var _active: int = 0
var _last_active: int = -1
var _hover: int = -1
var _touch_mode: bool = false
var _overflow_visible: bool = false
var _relayout_queued: bool = false

## 拖动 / 点击状态。
var _pressed: bool = false
var _drag_moved: bool = false
var _press_x: float = 0.0
var _press_scroll: int = 0
var _press_kind: String = ""
var _press_index: int = -1

func _ready() -> void:
	_touch_mode = DisplayServer.is_touchscreen_available()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	resized.connect(_queue_relayout)

func _build() -> void:
	_bg = ColorRect.new()
	_bg.color = BAR_BG
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)

	# 顶部 1px 发丝线：让标签栏像一块「浮在内容之上的玻璃」，而不是压在页面上的色块。
	var top := ColorRect.new()
	top.color = Color(0.52, 0.86, 1.0, 0.14)
	top.anchor_right = 1.0
	top.offset_bottom = 1.0
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)

	# 底部 2px 流光光带：青 → 紫 → 品红缓慢流动（唯一持续动效，其余动效都不循环）。
	_rule = UiParts.flow_bar(2.0, 0.10, 0.75)
	_rule.name = "FlowRule"
	_rule.anchor_top = 1.0
	_rule.anchor_right = 1.0
	_rule.anchor_bottom = 1.0
	_rule.offset_top = -2.0
	_rule.offset_bottom = 0.0
	add_child(_rule)

	_scroll = ScrollContainer.new()
	_scroll.anchor_left = 0.0
	_scroll.anchor_top = 0.0
	_scroll.anchor_right = 1.0
	_scroll.anchor_bottom = 1.0
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scroll)

	_box = HBoxContainer.new()
	_box.add_theme_constant_override("separation", int(TAB_GAP))
	_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_scroll.add_child(_box)

	_overflow_btn = Button.new()
	_overflow_btn.text = "▾"
	_overflow_btn.focus_mode = Control.FOCUS_NONE
	_overflow_btn.add_theme_font_size_override("font_size", 16)
	UiStyle.style_button(_overflow_btn, "ghost", UiStyle.R_SM)
	_overflow_btn.visible = false
	_overflow_btn.pressed.connect(_toggle_popup)
	add_child(_overflow_btn)

	var transparent := Color(BAR_BG.r, BAR_BG.g, BAR_BG.b, 0.0)
	_fade_l = TextureRect.new()
	_fade_l.texture = UiStyle.gradient_texture([BAR_BG, transparent])
	_fade_l.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fade_l.stretch_mode = TextureRect.STRETCH_SCALE
	_fade_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_l.visible = false
	add_child(_fade_l)

	_fade_r = TextureRect.new()
	_fade_r.texture = UiStyle.gradient_texture([transparent, BAR_BG])
	_fade_r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fade_r.stretch_mode = TextureRect.STRETCH_SCALE
	_fade_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_r.visible = false
	add_child(_fade_r)

	_build_popup()
	_apply_metrics()

func _build_popup() -> void:
	_popup = PanelContainer.new()
	_popup.add_theme_stylebox_override("panel", UiStyle.glass(
		UiStyle.ACCENT, UiStyle.R_MD, 8, 2, 0.42))
	_popup.visible = false
	_popup.z_index = 5
	add_child(_popup)

	_popup_box = VBoxContainer.new()
	_popup_box.add_theme_constant_override("separation", 4)
	_popup.add_child(_popup_box)

## 由壳层下发度量（随窗口高度缩放）。
func set_metrics(p_bar_h: float, p_tab_h: float, p_font: int) -> void:
	bar_height = p_bar_h
	tab_height = p_tab_h
	font_size = p_font
	_apply_metrics()
	_queue_relayout()

func _apply_metrics() -> void:
	# set_metrics 可能在 _ready 之前被壳层调用（先下发度量再入树），此时控件还没建好。
	if _scroll == null:
		return
	var scale := _scale()
	if _overflow_btn != null:
		_overflow_btn.custom_minimum_size = Vector2(62.0 * scale, tab_height)
		_overflow_btn.size = _overflow_btn.custom_minimum_size
		_overflow_btn.add_theme_font_size_override("font_size", maxi(13, int(round(15.0 * scale))))
	var side := 8.0 * scale
	var ov_w: float = 0.0
	if _overflow_visible and _overflow_btn != null:
		ov_w = _overflow_btn.custom_minimum_size.x + side
	_scroll.offset_left = side
	_scroll.offset_right = -(side + ov_w)
	var pad := maxf(2.0, (bar_height - tab_height) * 0.5 - 2.0)
	_scroll.offset_top = pad
	_scroll.offset_bottom = -pad
	if _overflow_btn != null:
		_overflow_btn.anchor_left = 1.0
		_overflow_btn.anchor_right = 1.0
		_overflow_btn.anchor_top = 0.0
		_overflow_btn.anchor_bottom = 0.0
		_overflow_btn.offset_left = -ov_w
		_overflow_btn.offset_right = -side
		_overflow_btn.offset_top = maxf(4.0, (bar_height - tab_height) * 0.5)
		_overflow_btn.offset_bottom = _overflow_btn.offset_top + tab_height
	if _fade_l != null:
		_fade_l.anchor_top = 0.0
		_fade_l.anchor_bottom = 1.0
		_fade_l.offset_left = _scroll.offset_left
		_fade_l.offset_right = _scroll.offset_left + 16.0 * scale
	if _fade_r != null:
		_fade_r.anchor_top = 0.0
		_fade_r.anchor_bottom = 1.0
		_fade_r.offset_left = _scroll.offset_right - 16.0 * scale
		_fade_r.offset_right = _scroll.offset_right

func _scale() -> float:
	return float(font_size) / 17.0

## 下发标签数据并重建视图（标签数量少，整体重建比增量同步更不容易出错）。
func set_tabs(items: Array, active: int) -> void:
	var changed := active != _last_active
	_metas = items
	_active = active
	_last_active = active
	_rebuild()
	if changed:
		call_deferred("_flash_active")

func _queue_relayout() -> void:
	if _relayout_queued:
		return
	_relayout_queued = true
	call_deferred("_do_relayout")

func _do_relayout() -> void:
	_relayout_queued = false
	_rebuild()

func _rebuild() -> void:
	if _box == null:
		return
	# 重建后保持横向滚动位置，避免关闭/切换标签时页签条突然跳回最左。
	var keep_scroll := _scroll.scroll_horizontal
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_items.clear()
	if _metas.is_empty():
		_overflow_visible = false
		if _overflow_btn != null:
			_overflow_btn.visible = false
		_apply_metrics()
		return

	var scale := _scale()
	var sep := TAB_GAP * scale
	# 先按「不预留溢出按钮」算一次；确实需要滚动时才预留按钮宽度重算，
	# 避免用上一帧的 _overflow_visible 参与本次宽度计算（旧实现会自我影响）。
	var avail_plain := _available_width(false)
	var widths := _compute_widths(avail_plain, scale, sep)
	var total := sep * float(maxi(0, _metas.size() - 1))
	for w in widths:
		total += float(w)
	var scroll_needed: bool = total > avail_plain + 0.5
	if scroll_needed:
		widths = _compute_widths(_available_width(true), scale, sep)
	_overflow_visible = scroll_needed
	if _overflow_btn != null:
		_overflow_btn.visible = scroll_needed
		_overflow_btn.text = "▾ %d" % _metas.size()
	for i in _metas.size():
		var w: float = float(widths[i])
		var tab := _make_tab(i, _metas[i], w)
		_box.add_child(tab)
		_items.append(tab)
	_apply_metrics()
	_scroll.scroll_horizontal = keep_scroll
	_update_fades()
	# 布局完成后再把选中标签滚进可见区（首帧容器尺寸尚未确定，延后一帧最稳）。
	call_deferred("_ensure_active_visible")

func _available_width(reserve_overflow: bool = false) -> float:
	var w := size.x
	if w <= 1.0:
		w = get_viewport_rect().size.x
	var scale := _scale()
	if reserve_overflow and _overflow_btn != null:
		w -= _overflow_btn.custom_minimum_size.x + 16.0 * scale
	return maxf(80.0, w - 16.0 * scale)

## 宽度策略：先按标题给 preferred（96~220），整体放不下就压到均分宽度但不下于最小宽度，
## 均分仍小于最小宽度则全部取最小宽度并开启横向滚动（同时出现「▾ N」总览）。
func _compute_widths(avail: float, scale: float, sep: float) -> Array:
	var n: int = _metas.size()
	var min_w := MIN_W * scale
	var max_w := MAX_W * scale
	var prefs: Array = []
	var sum := sep * float(maxi(0, n - 1))
	for m in _metas:
		var title := str(m.get("title", ""))
		var w: float = 18.0 * scale + float(title.length()) * float(font_size) * 0.95 \
			+ 8.0 * scale + 20.0 * scale + 14.0 * scale
		w = clampf(w, min_w, max_w)
		prefs.append(w)
		sum += w
	if sum <= avail or n == 0:
		return prefs
	var per := (avail - sep * float(maxi(0, n - 1))) / float(n)
	var out: Array = []
	for i in n:
		out.append(clampf(per, min_w, float(prefs[i])))
	return out

func _make_tab(index: int, meta: Dictionary, width: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(width, tab_height)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.focus_mode = Control.FOCUS_NONE
	var title := str(meta.get("title", ""))
	p.tooltip_text = title
	p.set_meta("index", index)
	p.add_theme_stylebox_override("panel", _tab_style(meta, index == _active, false))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(round(6.0 * _scale())))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)

	var accent: Color = meta.get("accent", Color(0.45, 0.98, 1.0))
	var icon := str(meta.get("icon", ""))
	if icon.is_empty():
		# 游戏标签：用 8px 地图主题色圆点区分（配色来自 MapConfig.accent）。
		var dot := PanelContainer.new()
		var dsb := StyleBoxFlat.new()
		dsb.bg_color = accent
		dsb.set_corner_radius_all(4)
		dot.add_theme_stylebox_override("panel", dsb)
		dot.custom_minimum_size = Vector2(8, 8)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(dot)
	else:
		var glyph := Label.new()
		glyph.text = icon
		glyph.add_theme_font_size_override("font_size", maxi(12, font_size - 1))
		glyph.add_theme_color_override("font_color", accent)
		glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(glyph)

	var label := Label.new()
	label.text = title
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color",
		ACTIVE_TEXT if index == _active else IDLE_TEXT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)

	var closable := bool(meta.get("closable", true))
	if closable:
		var close := Label.new()
		close.text = "×"
		close.name = "CloseMark"
		close.add_theme_font_size_override("font_size", maxi(13, font_size))
		close.add_theme_color_override("font_color",
			ACTIVE_TEXT if index == _active else IDLE_TEXT)
		close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		close.mouse_filter = Control.MOUSE_FILTER_IGNORE
		close.visible = _touch_mode
		row.add_child(close)
	return p

func _tab_style(meta: Dictionary, active: bool, hovered: bool) -> StyleBoxFlat:
	var scale := _scale()
	var accent: Color = meta.get("accent", ACTIVE_BORDER)
	var sb: StyleBoxFlat
	if active:
		# 当前页签：本页强调色的深色玻璃底 + 2px 霓虹描边 + 外发光，是全栏唯一高亮块。
		var bg := accent.darkened(0.80).lerp(BAR_BG, 0.30)
		bg.a = 0.94
		sb = UiStyle.neon_button_style(bg, Color(accent.r, accent.g, accent.b, 0.95),
			Color(accent.r, accent.g, accent.b, 0.36), 2, 10)
	else:
		var border := Color(accent.r, accent.g, accent.b, 0.72) if hovered else IDLE_BORDER
		var bg := IDLE_BG.lightened(0.05) if hovered else IDLE_BG
		var glow := Color(accent.r, accent.g, accent.b, 0.20) if hovered else Color(0, 0, 0, 0)
		sb = UiStyle.neon_button_style(bg, border, glow, 1, 10)
	sb.content_margin_left = 10.0 * scale
	sb.content_margin_right = 8.0 * scale
	sb.content_margin_top = 2.0 * scale
	sb.content_margin_bottom = 2.0 * scale
	return sb

func _paint_tab(index: int) -> void:
	if index < 0 or index >= _items.size():
		return
	var meta: Dictionary = _metas[index]
	var active := index == _active
	var hovered := index == _hover
	var p := _items[index]
	p.add_theme_stylebox_override("panel", _tab_style(meta, active, hovered))
	var row := p.get_child(0) as HBoxContainer
	if row == null:
		return
	for c in row.get_children():
		if c is Label:
			var l := c as Label
			if l.name == "CloseMark":
				l.visible = bool(meta.get("closable", true)) and (_touch_mode or hovered)
				l.add_theme_color_override("font_color",
					ACTIVE_TEXT if active else IDLE_TEXT)
			else:
				l.add_theme_color_override("font_color",
					(ACTIVE_TEXT if active else (IDLE_HOVER_TEXT if hovered else IDLE_TEXT)))

## 切页动效：新激活的页签快速亮一下（0.16s，只动 modulate，不影响点击命中）。
func _flash_active() -> void:
	if _active < 0 or _active >= _items.size():
		return
	var p := _items[_active]
	if p == null or not is_instance_valid(p):
		return
	p.modulate = Color(1.35, 1.35, 1.4)
	var tw := p.create_tween()
	tw.set_trans(Tween.TRANS_SINE)
	tw.tween_property(p, "modulate", Color.WHITE, 0.16)

func _ensure_active_visible() -> void:
	if _active < 0 or _active >= _items.size():
		return
	if not is_instance_valid(_items[_active]):
		return
	_scroll.ensure_control_visible(_items[_active])
	_update_fades()

## ── 输入：点击 / 中键 / 拖动 / 滚轮 ────────────────────────────────

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_update_hover((event as InputEventMouseMotion).position)
		if _pressed and (_press_kind == "tab" or _press_kind == "strip"):
			var motion := event as InputEventMouseMotion
			var dx: float = motion.position.x - _press_x
			if not _drag_moved and absf(dx) >= DRAG_THRESHOLD:
				_drag_moved = true
			if _drag_moved:
				_scroll.scroll_horizontal = int(_press_scroll - int(dx))
				_update_fades()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# 点击落在溢出总览面板上时交给面板里的按钮处理，避免按下就关掉面板导致点击丢失。
		if _popup != null and _popup.visible and _popup.get_global_rect().has_point(mb.position):
			return
		# 点在标签栏与总览之外：先把总览收起（否则总览会一直挂在那里）。
		if _popup != null and _popup.visible and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT \
				and not _strip_rect().has_point(mb.position):
			_close_popup()
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN \
				or mb.button_index == MOUSE_BUTTON_WHEEL_LEFT or mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
			if _strip_rect().has_point(mb.position) and _overflow_visible:
				var dir: int = 1 if mb.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_RIGHT] else -1
				_scroll.scroll_horizontal = _scroll.scroll_horizontal + dir * 90
				_update_fades()
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed:
			var mid := _tab_at(mb.position)
			if mid >= 0 and bool(_metas[mid].get("closable", true)):
				tab_close_requested.emit(mid)
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_pressed = true
			_drag_moved = false
			_press_x = mb.position.x
			_press_scroll = _scroll.scroll_horizontal
			_press_index = _tab_at(mb.position)
			if _press_index >= 0:
				_press_kind = "tab"
			elif _strip_rect().has_point(mb.position):
				_press_kind = "strip"
			else:
				_press_kind = ""
			_close_popup()
		else:
			if _pressed and not _drag_moved:
				if _press_kind == "tab" and _press_index >= 0:
					var release_index := _tab_at(mb.position)
					if release_index == _press_index:
						# hover 时右侧「×」区域优先当作关闭点击
						if _hit_close(mb.position) == _press_index:
							tab_close_requested.emit(_press_index)
						else:
							tab_selected.emit(_press_index)
			_pressed = false
			_press_kind = ""
			_press_index = -1
		return

func _update_hover(pos: Vector2) -> void:
	var idx := _tab_at(pos)
	if idx == _hover:
		return
	var old := _hover
	_hover = idx
	if old >= 0:
		_paint_tab(old)
	if _hover >= 0:
		_paint_tab(_hover)

func _strip_rect() -> Rect2:
	var r := Rect2(Vector2.ZERO, Vector2(size.x, bar_height))
	return r

## 页签命中：命中区在页签矩形上下各放宽 6px（触摸点击区 ≥44px 高）。
func _tab_at(pos: Vector2) -> int:
	if not _strip_rect().has_point(pos):
		return -1
	for i in _items.size():
		if not is_instance_valid(_items[i]):
			continue
		var r: Rect2 = _items[i].get_global_rect()
		var padded := Rect2(r.position - Vector2(0, 6), r.size + Vector2(0, 12))
		if padded.has_point(pos):
			return i
	return -1

## 关闭热区：页签右端 22px（仅在该页签显示出「×」时命中）。
func _hit_close(pos: Vector2) -> int:
	for i in _items.size():
		if not is_instance_valid(_items[i]):
			continue
		if not bool(_metas[i].get("closable", true)):
			continue
		if not _touch_mode and _hover != i:
			continue
		var r: Rect2 = _items[i].get_global_rect()
		var close_w: float = 22.0 * _scale()
		if pos.y >= r.position.y - 6.0 and pos.y <= r.end.y + 6.0 \
				and pos.x >= r.end.x - close_w and pos.x <= r.end.x:
			return i
	return -1

func _update_fades() -> void:
	if _fade_l == null or _fade_r == null:
		return
	var need := _overflow_visible and _scroll.get_h_scroll_bar().max_value > _scroll.size.x
	_fade_l.visible = need and _scroll.scroll_horizontal > 0
	_fade_r.visible = need and _scroll.scroll_horizontal + int(_scroll.size.x) \
		< int(_scroll.get_h_scroll_bar().max_value)

## ── 溢出总览（「▾ N」）────────────────────────────────────────────

## 壳层显示关闭确认框时调用：暂停标签栏自身的输入处理。
## 页签是自绘控件（不是 Button），确认框的 GUI 层 STOP 拦不住这里基于 _input 的点击，
## 必须显式停用，否则确认框显示时点页签仍会切换标签。
func set_input_enabled(enabled: bool) -> void:
	set_process_input(enabled)
	mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	if enabled:
		return
	_pressed = false
	_press_kind = ""
	_press_index = -1
	_close_popup()
	if _hover != -1:
		var old := _hover
		_hover = -1
		_paint_tab(old)

func _toggle_popup() -> void:
	if _popup == null:
		return
	if _popup.visible:
		_close_popup()
		return
	_build_popup_rows()
	var scale := _scale()
	var w := 280.0 * scale
	_popup.anchor_left = 1.0
	_popup.anchor_right = 1.0
	_popup.anchor_top = 0.0
	_popup.anchor_bottom = 0.0
	_popup.offset_left = -w - 8.0 * scale
	_popup.offset_right = -8.0 * scale
	_popup.offset_top = bar_height + 2.0
	_popup.offset_bottom = bar_height + 2.0
	_popup.visible = true
	_popup.reset_size()

func _close_popup() -> void:
	if _popup != null:
		_popup.visible = false

func _build_popup_rows() -> void:
	for c in _popup_box.get_children():
		_popup_box.remove_child(c)
		c.queue_free()
	for i in _metas.size():
		var meta: Dictionary = _metas[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var b := Button.new()
		b.text = str(meta.get("title", ""))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", font_size)
		b.add_theme_color_override("font_color", ACTIVE_TEXT if i == _active else IDLE_TEXT)
		b.add_theme_stylebox_override("normal", UiStyle.panel_style(
			ACTIVE_BG if i == _active else Color(0, 0, 0, 0),
			Color(0, 0, 0, 0), 1, 8, 6))
		b.add_theme_stylebox_override("hover", UiStyle.panel_style(
			Color(0.08, 0.16, 0.24, 0.95), HOVER_BORDER, 1, 8, 6))
		b.add_theme_stylebox_override("pressed", UiStyle.panel_style(
			ACTIVE_BG, ACTIVE_BORDER, 1, 8, 6))
		b.pressed.connect(func() -> void:
			_close_popup()
			tab_selected.emit(i))
		row.add_child(b)

		if bool(meta.get("closable", true)):
			var x := Button.new()
			x.text = "×"
			x.focus_mode = Control.FOCUS_NONE
			x.custom_minimum_size = Vector2(30, 0)
			x.add_theme_font_size_override("font_size", maxi(13, font_size - 1))
			x.add_theme_color_override("font_color", IDLE_TEXT)
			x.add_theme_stylebox_override("normal", UiStyle.panel_style(
				Color(0, 0, 0, 0), Color(0, 0, 0, 0), 1, 6, 4))
			x.add_theme_stylebox_override("hover", UiStyle.panel_style(
				Color(0.30, 0.10, 0.14, 0.95), Color(0.95, 0.45, 0.45, 0.9), 1, 6, 4))
			x.add_theme_stylebox_override("pressed", UiStyle.panel_style(
				Color(0.42, 0.12, 0.16, 1.0), Color(1.0, 0.55, 0.55, 1.0), 1, 6, 4))
			x.pressed.connect(func() -> void:
				_close_popup()
				tab_close_requested.emit(i))
			row.add_child(x)

		_popup_box.add_child(row)
