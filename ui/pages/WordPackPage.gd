extends Control

## 单词包标签页：卡片列表 → 页内道具详情（页面栈，不占新标签、不再用全屏弹层）。
## 选中卡片即写入 GameManager.selected_wordpack（与首页「单词包」入口文案共享同一状态），
## 本局宝箱掉落与商城道具都限定在所选的包内。
## 页面栈只有两层：[列表, 详情]；点另一张卡替换栈顶，返回/Esc 弹栈。

const UiStyle = preload("res://ui/UiStyle.gd")
## 公共部件：页头 / 胶囊 / 卡片悬停，与首页、报告页共用同一套。
const UiParts = preload("res://ui/UiParts.gd")
## 与 Menu.gd 一致：用 preload 而不是全局类名，避免新克隆首次运行时类缓存尚未扫描到 MenuFX。
const MenuFXScript = preload("res://ui/MenuFX.gd")

## 词包页强调色：金色（与首页「单词包」入口按钮呼应）。
const ACCENT := Color(1.0, 0.85, 0.30)

var _root: MarginContainer
var _list_view: VBoxContainer
var _detail_view: VBoxContainer
var _grid: GridContainer
## 卡片：{"id": String, "panel": PanelContainer, "tag": Label, "accent": Color}
var _cards: Array = []

var _detail_title: Label
var _detail_meta: Label
var _detail_list: VBoxContainer
var _detail_scroll: ScrollContainer
## 页头右侧的「当前词包」状态胶囊。
var _status_chip: PanelContainer

func _ready() -> void:
	_build_background()
	_build_ui()
	_sync_selection()

func _build_background() -> void:
	var fx := MenuFXScript.new()
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(fx)

func _build_ui() -> void:
	_root = MarginContainer.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_theme_constant_override("margin_left", 52)
	_root.add_theme_constant_override("margin_right", 52)
	_root.add_theme_constant_override("margin_bottom", 18)
	_root.add_theme_constant_override("margin_top", int(TabService.safe_top()) + 12)
	add_child(_root)

	var vb := VBoxContainer.new()
	# 宽屏（1920 / 2560）下内容列封顶 1176px 并居中，避免卡片被拉到屏幕两端、右侧留大块空档。
	vb.custom_minimum_size = Vector2(1176, 0)
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 14)
	var center := HBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	_root.add_child(center)
	center.add_child(vb)

	# 页头：眉标 + 主标题 + 副标题 + 右侧状态胶囊 + 流光滑条（其它标签页同构）。
	_status_chip = UiParts.chip("当前词包：—", ACCENT, 12)
	vb.add_child(UiParts.page_header(
		"W O R D   P A C K   ·   词包与道具",
		"单词包",
		"点击卡片查看该包的道具构成，并把它设为当前词包（宝箱掉落与商城都限定在该包内）",
		ACCENT, _status_chip))

	_list_view = VBoxContainer.new()
	_list_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_view.add_theme_constant_override("separation", 10)
	vb.add_child(_list_view)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_view.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 16)
	_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	scroll.add_child(_grid)

	for pack in WordPack.packs():
		_grid.add_child(_make_card(pack))

	_build_detail(vb)
	_show_list()
	UiParts.fade_in(vb, 0.2)

func _build_detail(parent: VBoxContainer) -> void:
	_detail_view = VBoxContainer.new()
	_detail_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_view.add_theme_constant_override("separation", 10)
	_detail_view.visible = false
	parent.add_child(_detail_view)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_detail_view.add_child(head)

	var back := Button.new()
	back.text = "← 返回列表"
	back.custom_minimum_size = Vector2(150, 44)
	back.focus_mode = Control.FOCUS_NONE
	back.add_theme_font_size_override("font_size", 18)
	UiStyle.style_button(back, "ghost", UiStyle.R_MD)
	back.pressed.connect(_show_list)
	head.add_child(back)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)

	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel",
		UiStyle.glass(ACCENT, UiStyle.R_LG, 20, 1, 0.38))
	_detail_view.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	_detail_title = UiStyle.title_label("", 28, ACCENT)
	_detail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_detail_title)

	_detail_meta = UiStyle.text_label("", 16, UiStyle.TEXT_SUB)
	_detail_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_detail_meta)

	vb.add_child(UiParts.hairline(ACCENT, 0.22))

	_detail_scroll = ScrollContainer.new()
	_detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_detail_scroll)

	_detail_list = VBoxContainer.new()
	_detail_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_list.add_theme_constant_override("separation", 8)
	_detail_scroll.add_child(_detail_list)

## ── 卡片列表 ──────────────────────────────────────────────────────

func _make_card(pack: Dictionary) -> PanelContainer:
	var accent: Color = pack["color"]
	var pack_id: String = str(pack["id"])
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(440, 168)
	p.add_theme_stylebox_override("panel", UiStyle.glass(accent, UiStyle.R_LG, 16, 0, 0.34))

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	p.add_child(hb)

	# 词包徽标：主题色玻璃瓦片 + 字形（替代原来一整块不透明色块）。
	var swatch := PanelContainer.new()
	swatch.custom_minimum_size = Vector2(56, 56)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ssb := UiStyle.panel_style(
		Color(accent.r, accent.g, accent.b, 0.22), Color(accent.r, accent.g, accent.b, 0.85), 1, UiStyle.R_LG)
	ssb.shadow_color = Color(accent.r, accent.g, accent.b, 0.30)
	ssb.shadow_size = 10
	swatch.add_theme_stylebox_override("panel", ssb)
	hb.add_child(swatch)

	var swatch_label := Label.new()
	swatch_label.text = str(pack["glyph"])
	swatch_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swatch_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swatch_label.add_theme_font_size_override("font_size", 24)
	swatch_label.add_theme_color_override("font_color", UiStyle.text_color(accent))
	swatch_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.add_child(swatch_label)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 5)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top)

	var nm := Label.new()
	nm.text = str(pack["name"])
	nm.add_theme_font_size_override("font_size", 26)
	nm.add_theme_color_override("font_color", UiStyle.TEXT_MAIN)
	nm.add_theme_color_override("font_shadow_color", Color(accent.r, accent.g, accent.b, 0.40))
	nm.add_theme_constant_override("shadow_offset_x", 0)
	nm.add_theme_constant_override("shadow_offset_y", 0)
	nm.add_theme_constant_override("shadow_outline_size", 8)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(nm)

	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(top_spacer)

	# 选中标记：文字 + 颜色双重信号，不只靠边框。
	var tag := Label.new()
	tag.name = "CurrentTag"
	tag.text = ""
	tag.add_theme_font_size_override("font_size", 12)
	tag.add_theme_color_override("font_color", UiStyle.text_color(accent))
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(tag)

	var desc := Label.new()
	desc.text = str(pack["desc"])
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", UiStyle.TEXT_SUB)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(desc)

	var meta := Label.new()
	meta.text = "道具 %d 种 · 共 %d 件" % [
		WordPack.pack_item_kind_count(pack_id), WordPack.pack_item_total(pack_id)]
	meta.add_theme_font_size_override("font_size", 14)
	meta.add_theme_color_override("font_color", UiStyle.text_color(accent))
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(meta)

	p.gui_input.connect(_on_card_gui_input.bind(pack, p))
	_cards.append({"id": pack_id, "panel": p, "tag": tag, "accent": accent})
	# 悬停：提亮描边 + 0.12s 微提亮；「当前词包」由 _sync_selection 单独刷成 active 态。
	UiParts.hoverable_card(p, accent, 0, func() -> bool:
		return GameManager.selected_wordpack == pack_id)
	return p

func _on_card_gui_input(event: InputEvent, pack: Dictionary, panel: PanelContainer) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_choose_pack(pack)
		_open_detail(pack)
		# 手动刷新选中描边：卡片在本页内重建机会很少，这里直接同步一次即可。
		_sync_selection(panel)

func _choose_pack(pack: Dictionary) -> void:
	GameManager.selected_wordpack = str(pack["id"])
	_sync_selection()

## 刷新卡片高亮（强调色描边 + 外发光 + 右上角「当前词包」标记）。
func _sync_selection(selected: PanelContainer = null) -> void:
	var current: String = GameManager.selected_wordpack
	for c in _cards:
		var p: PanelContainer = c["panel"]
		if p == null or not is_instance_valid(p):
			continue
		var sb := p.get_theme_stylebox("panel") as StyleBoxFlat
		if sb == null:
			continue
		var on := str(c["id"]) == current
		UiStyle.paint_glass(sb, c["accent"], "active" if on else "idle", 0)
		var tag := c.get("tag") as Label
		if tag != null:
			tag.text = "◆ 当前词包" if on else ""
		if on:
			selected = p
	if _status_chip != null:
		var pack := WordPack.pack_by_id(current)
		UiParts.set_chip(_status_chip, "当前词包：%s" % str(pack.get("name", "未选择")), ACCENT)
	if selected != null:
		selected.queue_redraw()

## ── 详情（页面栈第二层）────────────────────────────────────────────

func _open_detail(pack: Dictionary) -> void:
	var pack_id: String = str(pack["id"])
	_detail_title.text = "「%s」道具详情" % str(pack["name"])
	_detail_meta.text = "包含 %d 种道具 · 合计 %d 件" % [
		WordPack.pack_item_kind_count(pack_id), WordPack.pack_item_total(pack_id)]
	for c in _detail_list.get_children():
		_detail_list.remove_child(c)
		c.queue_free()
	for row in WordPack.pack_item_rows(pack_id):
		_detail_list.add_child(_make_detail_row(row))
	_list_view.visible = false
	_detail_view.visible = true
	if _detail_scroll != null:
		_detail_scroll.scroll_vertical = 0

func _make_detail_row(row: Dictionary) -> Control:
	var accent: Color = row["color"]
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)

	var swatch := PanelContainer.new()
	swatch.custom_minimum_size = Vector2(40, 40)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.add_theme_stylebox_override("panel", UiStyle.panel_style(
		Color(accent.r, accent.g, accent.b, 0.20), Color(accent.r, accent.g, accent.b, 0.80), 1, 10))
	hb.add_child(swatch)

	var glyph := Label.new()
	glyph.text = str(row["glyph"])
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.add_theme_font_size_override("font_size", 18)
	glyph.add_theme_color_override("font_color", UiStyle.text_color(accent))
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.add_child(glyph)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nm := Label.new()
	nm.text = str(row["name"])
	nm.add_theme_font_size_override("font_size", 19)
	nm.add_theme_color_override("font_color", UiStyle.TEXT_MAIN)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(nm)
	var desc := Label.new()
	desc.text = str(row["desc"])
	desc.add_theme_font_size_override("font_size", 13)
	desc.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(desc)
	hb.add_child(vb)

	var count := Label.new()
	count.text = "×%d" % int(row["count"])
	count.custom_minimum_size = Vector2(56, 0)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.add_theme_font_size_override("font_size", 20)
	count.add_theme_color_override("font_color", UiStyle.text_color(ACCENT))
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(count)
	return hb

func _show_list() -> void:
	_list_view.visible = true
	_detail_view.visible = false

## ── 壳层回调 ──────────────────────────────────────────────────────

func on_page_activate() -> void:
	# 首页或其他标签可能改过当前词包：激活时重新读一次，保证高亮与入口文案一致。
	_sync_selection()

## 返回：详情页回列表（吃掉 Esc）；列表页交回壳层（由壳层决定关标签）。
func on_page_back() -> bool:
	if _detail_view != null and _detail_view.visible:
		_show_list()
		return true
	return false

func on_metrics_changed(bar_h: float) -> void:
	if _root != null:
		_root.add_theme_constant_override("margin_top", int(bar_h) + 16)
