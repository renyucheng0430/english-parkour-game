extends Control

## 单词包标签页：卡片列表 → 页内道具详情（页面栈，不占新标签、不再用全屏弹层）。
## 选中卡片即写入 GameManager.selected_wordpack（与首页「单词包」入口文案共享同一状态），
## 本局宝箱掉落与商城道具都限定在所选的包内。
## 页面栈只有两层：[列表, 详情]；点另一张卡替换栈顶，返回/Esc 弹栈。

const UiStyle = preload("res://ui/UiStyle.gd")
## 与 Menu.gd 一致：用 preload 而不是全局类名，避免新克隆首次运行时类缓存尚未扫描到 MenuFX。
const MenuFXScript = preload("res://ui/MenuFX.gd")

var _root: MarginContainer
var _list_view: VBoxContainer
var _detail_view: VBoxContainer
var _grid: GridContainer
## 卡片：{"id": String, "panel": PanelContainer}
var _cards: Array = []

var _detail_title: Label
var _detail_meta: Label
var _detail_list: VBoxContainer
var _detail_scroll: ScrollContainer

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
	_root.add_theme_constant_override("margin_left", 40)
	_root.add_theme_constant_override("margin_right", 40)
	_root.add_theme_constant_override("margin_bottom", 24)
	_root.add_theme_constant_override("margin_top", int(TabService.safe_top()) + 16)
	add_child(_root)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	_root.add_child(vb)

	var title := Label.new()
	title.text = "单词包"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	vb.add_child(title)

	var sub := Label.new()
	sub.text = "点击卡片查看该包的道具构成，并把它设为当前词包（宝箱掉落与商城都限定在该包内）"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 17)
	sub.add_theme_color_override("font_color", Color(0.80, 0.85, 0.95))
	vb.add_child(sub)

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
	back.add_theme_color_override("font_color", Color(0.86, 0.93, 1.0))
	back.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.06, 0.09, 0.15, 0.88), Color(0.35, 0.82, 1.0, 0.55), Color(0.30, 0.80, 1.0, 0.18), 1, 10))
	back.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.08, 0.16, 0.24, 0.95), Color(0.55, 0.92, 1.0, 0.95), Color(0.35, 0.85, 1.0, 0.35), 2, 10))
	back.pressed.connect(_show_list)
	head.add_child(back)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)

	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(
		Color(0.10, 0.13, 0.19, 0.96), Color(1.0, 0.85, 0.2, 0.85), 2, 14, 20))
	_detail_view.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	_detail_title = Label.new()
	_detail_title.add_theme_font_size_override("font_size", 30)
	_detail_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	_detail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_detail_title)

	_detail_meta = Label.new()
	_detail_meta.add_theme_font_size_override("font_size", 19)
	_detail_meta.add_theme_color_override("font_color", Color(0.85, 0.88, 0.95))
	_detail_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_detail_meta)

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
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(440, 190)
	p.add_theme_stylebox_override("panel", UiStyle.panel_style(
		Color(0.12, 0.16, 0.22), Color(0.30, 0.40, 0.50), 2, 12))

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	p.add_child(hb)

	var swatch := Label.new()
	swatch.text = str(pack["glyph"])
	swatch.custom_minimum_size = Vector2(64, 64)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swatch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swatch.add_theme_font_size_override("font_size", 26)
	swatch.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	swatch.add_theme_stylebox_override("normal", UiStyle.panel_style(pack["color"], pack["color"], 0, 12))
	hb.add_child(swatch)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	hb.add_child(vb)

	var nm := Label.new()
	nm.text = str(pack["name"])
	nm.add_theme_font_size_override("font_size", 28)
	nm.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	vb.add_child(nm)

	var desc := Label.new()
	desc.text = str(pack["desc"])
	desc.add_theme_font_size_override("font_size", 16)
	desc.add_theme_color_override("font_color", Color(0.82, 0.86, 0.94))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)

	var meta := Label.new()
	var pack_id: String = str(pack["id"])
	meta.text = "道具 %d 种 · 共 %d 件" % [
		WordPack.pack_item_kind_count(pack_id), WordPack.pack_item_total(pack_id)]
	meta.add_theme_font_size_override("font_size", 20)
	meta.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	vb.add_child(meta)

	p.gui_input.connect(_on_card_gui_input.bind(pack, p))
	_cards.append({"id": pack_id, "panel": p})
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

## 刷新卡片高亮（金框 = 当前词包）。
func _sync_selection(selected: PanelContainer = null) -> void:
	var current: String = GameManager.selected_wordpack
	for c in _cards:
		var p: PanelContainer = c["panel"]
		if p == null or not is_instance_valid(p):
			continue
		var sb := p.get_theme_stylebox("panel") as StyleBoxFlat
		if sb == null:
			continue
		if str(c["id"]) == current:
			sb.border_color = Color(1.0, 0.85, 0.2)
			sb.set_border_width_all(4)
		else:
			sb.border_color = Color(0.30, 0.40, 0.50)
			sb.set_border_width_all(2)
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
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)

	var swatch := Label.new()
	swatch.text = str(row["glyph"])
	swatch.custom_minimum_size = Vector2(40, 40)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swatch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swatch.add_theme_font_size_override("font_size", 20)
	swatch.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	swatch.add_theme_stylebox_override("normal", UiStyle.panel_style(row["color"], row["color"], 0, 8))
	hb.add_child(swatch)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2)
	var nm := Label.new()
	nm.text = str(row["name"])
	nm.add_theme_font_size_override("font_size", 21)
	nm.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	vb.add_child(nm)
	var desc := Label.new()
	desc.text = str(row["desc"])
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", Color(0.75, 0.80, 0.90))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)
	hb.add_child(vb)

	var count := Label.new()
	count.text = "×%d" % int(row["count"])
	count.custom_minimum_size = Vector2(56, 0)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.add_theme_font_size_override("font_size", 24)
	count.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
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
