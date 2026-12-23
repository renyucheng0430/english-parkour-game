class_name InventoryUI
extends CanvasLayer

## 背包与商城 UI：右上角两个按钮分别打开背包面板与商城面板，
## 顶部居中 Toast 提示获得道具。全部用代码构建，不依赖任何贴图资源。

var _bar: HBoxContainer
var _inv_btn: Button
var _shop_btn: Button

var _inv_panel: Panel
var _inv_list: VBoxContainer

var _shop_panel: Panel
var _shop_list: VBoxContainer
## 商城顶部说明：显示当前单词包与可购道具种数（随开局选包变化）。
var _shop_tip: Label

var _toast: Label
var _toast_timer: Timer
## 当前已应用的顶部安全区（标签栏高度）：窗口缩放时按差值整体下移/上移。
var _safe_top: float = 0.0

func _ready() -> void:
	layer = 5
	_safe_top = TabService.safe_top()

	_build_bar()
	_build_inv_panel()
	_build_shop_panel()
	_build_toast()

	EventBus.inventory_changed.connect(_on_inventory_changed)
	EventBus.score_changed.connect(_on_score_changed)
	EventBus.item_obtained.connect(_on_item_obtained)
	EventBus.game_over.connect(_on_game_over)
	# 答题面板弹出时隐藏背包/商城按钮，避免压在羊皮纸面板上。
	EventBus.quiz_opened.connect(_on_quiz_opened)
	EventBus.gate_quiz_opened.connect(_on_quiz_opened)
	EventBus.quiz_closed.connect(_on_quiz_closed)

	_refresh_inv_count()
	_refresh_shop()

## 答题面板打开：隐藏顶栏按钮。
func _on_quiz_opened(_a: Variant = null, _b: Variant = null) -> void:
	if _bar != null:
		_bar.visible = false
## 答题面板关闭：恢复顶栏按钮。
func _on_quiz_closed() -> void:
	if _bar != null:
		_bar.visible = true

## 标签栏高度变化（窗口缩放）：按新旧安全区差值平移顶栏、背包/商城面板与 Toast。
func apply_safe_top(bar_h: float) -> void:
	var delta := bar_h - _safe_top
	if is_zero_approx(delta):
		return
	_safe_top = bar_h
	if _bar != null:
		_bar.offset_top += delta
		_bar.offset_bottom += delta
	for p in [_inv_panel, _shop_panel]:
		if p != null:
			(p as Panel).offset_top += delta
			(p as Panel).offset_bottom += delta
	if _toast != null:
		_toast.offset_top += delta
		_toast.offset_bottom += delta

func _build_bar() -> void:
	_bar = HBoxContainer.new()
	_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	# 顶部让出标签栏高度，按钮不钻到页签下面。
	var pad := _safe_top
	_bar.offset_top = 16 + pad
	_bar.offset_right = -16
	_bar.offset_left = -240
	_bar.offset_bottom = 60 + pad
	_bar.add_theme_constant_override("separation", 8)
	add_child(_bar)

	_inv_btn = Button.new()
	_inv_btn.text = "背包 (0)"
	_inv_btn.add_theme_font_size_override("font_size", 18)
	_inv_btn.pressed.connect(_on_inv_toggle)
	_bar.add_child(_inv_btn)

	_shop_btn = Button.new()
	_shop_btn.text = "商城"
	_shop_btn.add_theme_font_size_override("font_size", 18)
	_shop_btn.pressed.connect(_on_shop_toggle)
	_bar.add_child(_shop_btn)

## 构建右上角浮层面板外壳（深色半透明 + 16px 内边距容器 + 顶部「关闭」按钮），
## 返回内容容器 VBoxContainer 供调用方追加列表；[param on_close] 绑定关闭按钮。
func _build_panel_shell(panel: Panel, on_close: Callable) -> VBoxContainer:
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	var pad := _safe_top
	panel.offset_top = 64 + pad
	panel.offset_right = -16
	panel.offset_left = -376
	panel.offset_bottom = 504 + pad
	panel.custom_minimum_size = Vector2(360, 440)
	_apply_panel_style(panel)
	panel.visible = false
	add_child(panel)

	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 16
	content.offset_top = 16
	content.offset_right = -16
	content.offset_bottom = -16
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)

	var top := HBoxContainer.new()
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.text = "关闭"
	close.add_theme_font_size_override("font_size", 16)
	close.pressed.connect(on_close)
	top.add_child(spacer)
	top.add_child(close)
	content.add_child(top)
	return content

func _build_inv_panel() -> void:
	_inv_panel = Panel.new()
	var content := _build_panel_shell(_inv_panel, _on_inv_toggle)

	_inv_list = VBoxContainer.new()
	_inv_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inv_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inv_list.add_theme_constant_override("separation", 10)
	# 背包条目放进 ScrollContainer：道具变多后可滚动查看，不会溢出面板。
	var inv_scroll := ScrollContainer.new()
	inv_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inv_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inv_scroll.add_child(_inv_list)
	content.add_child(inv_scroll)

func _build_shop_panel() -> void:
	_shop_panel = Panel.new()
	var content := _build_panel_shell(_shop_panel, _on_shop_toggle)

	# 商城顶部说明：当前单词包 + 道具总数一览（条目本体在下方 ScrollContainer 中滚动）。
	var tip := Label.new()
	tip.text = "共 %d 种道具，点击购买后可在背包使用" % ItemData.CATALOG.size()
	tip.add_theme_font_size_override("font_size", 15)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(tip)
	_shop_tip = tip

	_shop_list = VBoxContainer.new()
	_shop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shop_list.add_theme_constant_override("separation", 10)
	# 商城条目放进 ScrollContainer：10 种道具也能完整滚动查看。
	var shop_scroll := ScrollContainer.new()
	shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shop_scroll.add_child(_shop_list)
	content.add_child(shop_scroll)

func _build_toast() -> void:
	_toast = Label.new()
	_toast.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var pad := _safe_top
	_toast.offset_top = 16 + pad
	_toast.offset_bottom = 56 + pad
	_toast.add_theme_font_size_override("font_size", 24)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.1, 0.15, 0.85)
	_toast.add_theme_stylebox_override("normal", sb)
	_toast.visible = false
	add_child(_toast)

	_toast_timer = Timer.new()
	_toast_timer.one_shot = true
	_toast_timer.timeout.connect(_on_toast_timeout)
	add_child(_toast_timer)

func _apply_panel_style(panel: Panel) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.14, 0.2, 0.85)
	panel.add_theme_stylebox_override("panel", sb)

## 构建一行道具（背包用）：彩色方块 + 名称/数量 + 描述 + 使用按钮。
func _make_item_row(info: Dictionary, count: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var swatch := Label.new()
	swatch.text = info["glyph"]
	swatch.custom_minimum_size = Vector2(36, 36)
	swatch.add_theme_font_size_override("font_size", 22)
	swatch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swatch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swatch.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = info["color"]
	swatch.add_theme_stylebox_override("normal", sb)
	row.add_child(swatch)

	var info_vb := VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_line := Label.new()
	name_line.text = "%s  x%d" % [info["name"], count]
	name_line.add_theme_font_size_override("font_size", 18)
	var desc := Label.new()
	desc.text = info["desc"]
	desc.add_theme_font_size_override("font_size", 14)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_vb.add_child(name_line)
	info_vb.add_child(desc)
	row.add_child(info_vb)

	var use_btn := Button.new()
	use_btn.text = "使用"
	use_btn.add_theme_font_size_override("font_size", 16)
	var id: String = info["id"]
	use_btn.pressed.connect(_on_use.bind(id))
	if GameManager.game_over:
		use_btn.disabled = true
	row.add_child(use_btn)
	return row

## 构建一行道具（商城用）：彩色方块 + 名称/价格 + 描述 + 购买按钮。
func _make_shop_row(info: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var swatch := Label.new()
	swatch.text = info["glyph"]
	swatch.custom_minimum_size = Vector2(36, 36)
	swatch.add_theme_font_size_override("font_size", 22)
	swatch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swatch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swatch.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = info["color"]
	swatch.add_theme_stylebox_override("normal", sb)
	row.add_child(swatch)

	var info_vb := VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_line := Label.new()
	name_line.text = "%s  价格 %d" % [info["name"], info["price"]]
	name_line.add_theme_font_size_override("font_size", 18)
	var desc := Label.new()
	desc.text = info["desc"]
	desc.add_theme_font_size_override("font_size", 14)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_vb.add_child(name_line)
	info_vb.add_child(desc)
	row.add_child(info_vb)

	var buy_btn := Button.new()
	buy_btn.text = "购买"
	buy_btn.add_theme_font_size_override("font_size", 16)
	var id: String = info["id"]
	buy_btn.pressed.connect(_on_buy.bind(id))
	if GameManager.game_over or GameManager.score < info["price"]:
		buy_btn.disabled = true
	row.add_child(buy_btn)
	return row

func _refresh_inv() -> void:
	for c in _inv_list.get_children():
		c.queue_free()
	if GameManager.inventory.is_empty():
		var empty := Label.new()
		empty.text = "背包空空如也，去开宝箱或逛商城吧！"
		empty.add_theme_font_size_override("font_size", 18)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inv_list.add_child(empty)
	else:
		for id in GameManager.inventory.keys():
			var info := ItemData.by_id(id)
			var count: int = GameManager.get_item_count(id)
			_inv_list.add_child(_make_item_row(info, count))
	_refresh_inv_count()

func _refresh_inv_count() -> void:
	var total: int = 0
	for c in GameManager.inventory.values():
		total += c
	_inv_btn.text = "背包 (%d)" % total

func _refresh_shop() -> void:
	for c in _shop_list.get_children():
		c.queue_free()
	# 商城只展示当前单词包内的道具（归属来自数据层 WordPack.PACKS），
	# 保证买到的道具一定属于本局所选包，不会出现跨包串道具。
	var pack := WordPack.pack_by_id(GameManager.selected_wordpack)
	var ids: Array[String] = WordPack.pack_item_ids(GameManager.selected_wordpack)
	if ids.is_empty():
		ids = ItemData.ids()
	if _shop_tip != null:
		if pack.is_empty():
			_shop_tip.text = "共 %d 种道具，点击购买后可在背包使用" % ids.size()
		else:
			_shop_tip.text = "当前单词包：%s · 含 %d 种道具（共 %d 件）" % [
				str(pack["name"]), ids.size(), WordPack.pack_item_total(str(pack["id"]))]
	for id in ids:
		var info := ItemData.by_id(id)
		_shop_list.add_child(_make_shop_row(info))

func _on_inv_toggle() -> void:
	var show_p := not _inv_panel.visible
	_inv_panel.visible = show_p
	if show_p:
		_shop_panel.visible = false
		_refresh_inv()

func _on_shop_toggle() -> void:
	var show_p := not _shop_panel.visible
	_shop_panel.visible = show_p
	if show_p:
		_inv_panel.visible = false
		_refresh_shop()

func _on_use(id: String) -> void:
	GameManager.use_item(id)
	_refresh_inv()

func _on_buy(id: String) -> void:
	GameManager.buy_item(id)
	_refresh_shop()

func _on_inventory_changed(_inv: Dictionary) -> void:
	_refresh_inv()

func _on_score_changed(_s: int) -> void:
	_refresh_shop()

func _on_item_obtained(id: String) -> void:
	var info := ItemData.by_id(id)
	_toast.text = "获得道具：%s x1" % info["name"]
	_toast.visible = true
	_toast_timer.stop()
	_toast_timer.start(1.6)

func _on_toast_timeout() -> void:
	_toast.visible = false

func _on_game_over() -> void:
	_refresh_shop()
	_refresh_inv()
