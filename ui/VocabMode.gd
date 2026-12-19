class_name VocabMode
extends VBoxContainer

## 背单词模式面板：与刷题模式在同一个菜单场景里内联切换（不弹窗、不新开窗口）。
## 交互与 hh-online 的「背单词模式」保持一致：
##   设置（单元 / 顺序 / 数量）→ 卡片速记（点卡片翻面，判断「记住了 / 还没记住」）
##   → 本轮完成（复习没记住的词 / 换一组）。快捷键：空格翻卡 · ← 没记住 · → 记住了。
## 词表来自 data/VocabBank.gd（人教版新版六年级上册，与网页版 g6a.js 同源）。

signal quiz_mode_requested
## 「用单词题进入地图」：把选中的地图 id 交给菜单，由菜单切场景。
signal play_map_requested(map_id: String)

enum Phase { SETUP, STUDYING, DONE }

const ACCENT := Color(1.0, 0.85, 0.2)
const TEXT_MAIN := Color(0.95, 0.97, 1.0)
const TEXT_SUB := Color(0.75, 0.82, 0.92)
const PANEL_BG := Color(0.045, 0.060, 0.110, 0.90)
const PANEL_BORDER := Color(0.32, 0.80, 1.0, 0.45)

## 词表访问层：用 preload 而不是全局类名，避免新脚本尚未进入类缓存时解析失败。
const Bank = preload("res://data/VocabBank.gd")

var _phase: int = Phase.SETUP
## 设置项：单元号（0 = 全部）、顺序（seq/random）、本轮数量（<= 0 = 全部）。
var _unit: int = 0
var _order: String = "seq"
var _limit: int = 20

var _deck: Array[Dictionary] = []
var _index: int = 0
var _flipped: bool = false
var _known: int = 0
var _unknown: Array[Dictionary] = []

var _meta: Label
var _body: VBoxContainer
var _unit_opt: OptionButton
var _order_opt: OptionButton
var _limit_opt: OptionButton
## 地图入口：可选地图列表（由菜单注入，只含 {id, name}）与当前选中的地图 id。
var _maps: Array[Dictionary] = []
var _map_id: String = ""
var _map_opt: OptionButton

func _ready() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 8)
	_build()
	_rebuild()

## 固定骨架：标题 + 教材信息 + 随阶段重建的内容区。
func _build() -> void:
	var title := Label.new()
	title.text = "背单词"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", ACCENT)
	add_child(title)

	_meta = Label.new()
	_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_meta.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_meta.add_theme_font_size_override("font_size", 16)
	_meta.add_theme_color_override("font_color", TEXT_SUB)
	add_child(_meta)
	var info: Dictionary = Bank.metadata()
	_meta.text = "%s · %d 个单词 · 卡片速记 + 错词复习" % [
		str(info.get("textbook", "")), int(info.get("total", 0))]

	_body = VBoxContainer.new()
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.add_theme_constant_override("separation", 10)
	add_child(_body)

## 按当前阶段重建内容区（设置 / 速记 / 完成）。
func _rebuild() -> void:
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	match _phase:
		Phase.STUDYING:
			_build_studying()
		Phase.DONE:
			_build_done()
		_:
			_build_setup()

## ── 设置阶段 ──────────────────────────────────────────────────────

func _build_setup() -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(880, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel",
		_style(PANEL_BG, PANEL_BORDER, 2, 14, 20))
	_body.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	panel.add_child(vb)

	var lead := Label.new()
	lead.text = "选择要背的单元与数量，然后开始卡片速记"
	lead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lead.add_theme_font_size_override("font_size", 18)
	lead.add_theme_color_override("font_color", TEXT_SUB)
	vb.add_child(lead)

	var filters := HBoxContainer.new()
	filters.alignment = BoxContainer.ALIGNMENT_CENTER
	filters.add_theme_constant_override("separation", 18)
	vb.add_child(filters)
	_unit_opt = _make_unit_option()
	_order_opt = _make_order_option()
	_limit_opt = _make_limit_option()
	filters.add_child(_filter_column("单元", _unit_opt, 400))
	filters.add_child(_filter_column("顺序", _order_opt, 210))
	filters.add_child(_filter_column("数量", _limit_opt, 170))

	# 地图入口：背单词模式也能直接进地图跑酷，题目由当前所选单元的词表现场生成。
	var map_row := HBoxContainer.new()
	map_row.alignment = BoxContainer.ALIGNMENT_CENTER
	map_row.add_theme_constant_override("separation", 14)
	vb.add_child(map_row)

	var map_label := Label.new()
	map_label.text = "地图"
	map_label.add_theme_font_size_override("font_size", 14)
	map_label.add_theme_color_override("font_color", TEXT_SUB)
	map_row.add_child(map_label)

	_map_opt = OptionButton.new()
	_map_opt.custom_minimum_size = Vector2(360, 44)
	_map_opt.add_theme_font_size_override("font_size", 17)
	_map_opt.item_selected.connect(_on_map_selected)
	map_row.add_child(_map_opt)
	_fill_map_options()

	var play_btn := _button("用单词题进入地图", 240, 20,
		Color(0.14, 0.34, 0.22), Color(0.40, 0.92, 0.58), Color(1.0, 1.0, 1.0))
	play_btn.pressed.connect(_on_play_map)
	map_row.add_child(play_btn)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 16)
	vb.add_child(actions)

	var start_btn := _button("开始背单词", 220, 22,
		Color(0.15, 0.40, 0.25), Color(0.35, 0.85, 0.50), Color(1.0, 1.0, 1.0))
	start_btn.pressed.connect(_start)
	actions.add_child(start_btn)

	var back_btn := _button("去刷题", 150, 20,
		Color(0.14, 0.18, 0.24), PANEL_BORDER, Color(0.85, 0.90, 0.98))
	back_btn.pressed.connect(func() -> void: quiz_mode_requested.emit())
	actions.add_child(back_btn)

	var hint := Label.new()
	hint.text = "看英文想中文，翻开卡片核对答案；没记住的词本轮结束可以再复习一遍。\n" \
		+ "本次地图内题目来自所选单元的词表（填单词要求拼写完全正确）。"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", Color(0.68, 0.74, 0.85))
	vb.add_child(hint)

## 一列「标题 + 下拉框」，宽度固定，保证三个筛选项对齐。
func _filter_column(text: String, ctrl: Control, width: float) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(width, 0)
	col.add_theme_constant_override("separation", 4)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", TEXT_SUB)
	col.add_child(label)
	ctrl.custom_minimum_size = Vector2(width, 44)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(ctrl)
	return col

func _make_unit_option() -> OptionButton:
	var opt := OptionButton.new()
	opt.add_theme_font_size_override("font_size", 17)
	opt.add_item("全部单元")
	opt.set_item_id(0, 0)
	var i: int = 1
	for row in Bank.metadata()["units"]:
		opt.add_item("单元 %d · %s (%d)" % [
			int(row["unit"]), str(row["cn"]), int(row["count"])])
		opt.set_item_id(i, int(row["unit"]))
		i += 1
	_select_item(opt, _unit)
	opt.item_selected.connect(_on_unit_selected)
	return opt

func _make_order_option() -> OptionButton:
	var opt := OptionButton.new()
	opt.add_theme_font_size_override("font_size", 17)
	opt.add_item("按课文顺序")
	opt.set_item_id(0, 0)
	opt.add_item("随机顺序")
	opt.set_item_id(1, 1)
	_select_item(opt, 0 if _order == "seq" else 1)
	opt.item_selected.connect(_on_order_selected)
	return opt

func _make_limit_option() -> OptionButton:
	var opt := OptionButton.new()
	opt.add_theme_font_size_override("font_size", 17)
	var limits: Array[int] = [10, 20, 30, 0]
	for i in range(limits.size()):
		opt.add_item("全部" if limits[i] == 0 else "%d 个" % limits[i])
		opt.set_item_id(i, limits[i])
	_select_item(opt, _limit)
	opt.item_selected.connect(_on_limit_selected)
	return opt

## 按 item id 回显下拉框选中项（找不到时保持默认第一项）。
func _select_item(opt: OptionButton, item_id: int) -> void:
	for i in range(opt.item_count):
		if opt.get_item_id(i) == item_id:
			opt.select(i)
			return

func _on_unit_selected(index: int) -> void:
	if _unit_opt != null and index >= 0 and index < _unit_opt.item_count:
		_unit = _unit_opt.get_item_id(index)

func _on_order_selected(index: int) -> void:
	if _order_opt != null and index >= 0 and index < _order_opt.item_count:
		_order = "random" if _order_opt.get_item_id(index) == 1 else "seq"

func _on_limit_selected(index: int) -> void:
	if _limit_opt != null and index >= 0 and index < _limit_opt.item_count:
		_limit = _limit_opt.get_item_id(index)

## ── 地图入口（背单词模式直接进地图）────────────────────────────────

## 由菜单注入可选地图；每行只读 id / name 两项，避免本面板依赖 MapConfig 细节。
func set_maps(rows: Array[Dictionary]) -> void:
	_maps.clear()
	for row in rows:
		_maps.append({"id": str(row.get("id", "")), "name": str(row.get("name", ""))})
	_fill_map_options()

## 当前单词题范围（0 = 全部单元），供菜单写入 GameManager.vocab_unit。
func selected_unit() -> int:
	return _unit

## 重建地图下拉框：尽量保留上次的选择，没选过时默认第一张。
func _fill_map_options() -> void:
	if _map_opt == null:
		return
	_map_opt.clear()
	for row in _maps:
		var idx: int = _map_opt.item_count
		_map_opt.add_item(str(row.get("name", "")))
		_map_opt.set_item_metadata(idx, str(row.get("id", "")))
	var keep: String = _map_id
	_map_id = ""
	for i in range(_map_opt.item_count):
		if str(_map_opt.get_item_metadata(i)) == keep:
			_map_id = keep
			_map_opt.select(i)
			break
	if _map_id == "" and _map_opt.item_count > 0:
		_map_id = str(_map_opt.get_item_metadata(0))
		_map_opt.select(0)

func _on_map_selected(index: int) -> void:
	if _map_opt == null or index < 0 or index >= _map_opt.item_count:
		return
	_map_id = str(_map_opt.get_item_metadata(index))

## 点「用单词题进入地图」：把选中地图 id 交给菜单（切场景与写题目来源都由菜单负责）。
func _on_play_map() -> void:
	var map_id: String = _map_id
	if map_id == "" and _maps.size() > 0:
		map_id = str(_maps[0].get("id", ""))
	if map_id == "":
		return
	play_map_requested.emit(map_id)

## 开始本轮：按设置构建牌组并进入速记阶段。
func _start() -> void:
	_deck = Bank.build_deck(_unit, _order, _limit)
	if _deck.is_empty():
		return
	_index = 0
	_flipped = false
	_known = 0
	_unknown.clear()
	_phase = Phase.STUDYING
	_rebuild()

## ── 速记阶段 ──────────────────────────────────────────────────────

func _build_studying() -> void:
	if _deck.is_empty() or _index >= _deck.size():
		_phase = Phase.SETUP
		_build_setup()
		return
	var word: Dictionary = _deck[_index]
	var total: int = _deck.size()

	var top := HBoxContainer.new()
	top.custom_minimum_size = Vector2(880, 0)
	top.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_theme_constant_override("separation", 12)
	_body.add_child(top)

	var idx_label := Label.new()
	idx_label.text = "第 %d / %d 个" % [_index + 1, total]
	idx_label.add_theme_font_size_override("font_size", 20)
	idx_label.add_theme_color_override("font_color", TEXT_MAIN)
	top.add_child(idx_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)

	var stat := Label.new()
	stat.text = "认识 %d · 待复习 %d" % [_known, _unknown.size()]
	stat.add_theme_font_size_override("font_size", 17)
	stat.add_theme_color_override("font_color", TEXT_SUB)
	top.add_child(stat)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(880, 10)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bar.min_value = 0
	bar.max_value = maxi(1, total)
	bar.value = _index
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background",
		_style(Color(0.10, 0.13, 0.19), Color(0.28, 0.34, 0.44), 1, 5))
	bar.add_theme_stylebox_override("fill", _style(ACCENT, ACCENT, 0, 5))
	_body.add_child(bar)

	# 闪卡：整张卡片可点击翻面（positive/negative 按钮在翻面后才可用）。
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(880, 270)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override("panel",
		_style(Color(0.10, 0.14, 0.21), Color(0.36, 0.80, 0.92), 2, 18, 16))
	card.gui_input.connect(_on_card_input)
	_body.add_child(card)

	var cv := VBoxContainer.new()
	cv.alignment = BoxContainer.ALIGNMENT_CENTER
	cv.add_theme_constant_override("separation", 12)
	card.add_child(cv)

	var unit_label := Label.new()
	unit_label.text = "单元 %d · %s" % [int(word.get("unit", 0)), str(word.get("unit_cn", ""))]
	unit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	unit_label.add_theme_font_size_override("font_size", 16)
	unit_label.add_theme_color_override("font_color", TEXT_SUB)
	cv.add_child(unit_label)

	var en := Label.new()
	en.text = str(word.get("en", ""))
	en.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	en.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	en.add_theme_font_size_override("font_size", 46)
	en.add_theme_color_override("font_color", TEXT_MAIN)
	en.add_theme_color_override("font_outline_color", TEXT_MAIN)
	en.add_theme_constant_override("outline_size", 2)
	cv.add_child(en)

	if _flipped:
		var zh := Label.new()
		zh.text = str(word.get("zh", ""))
		zh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		zh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		zh.add_theme_font_size_override("font_size", 30)
		zh.add_theme_color_override("font_color", ACCENT)
		cv.add_child(zh)
	else:
		var hint := Label.new()
		hint.text = "先想一想中文意思，点击卡片查看释义"
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.add_theme_font_size_override("font_size", 17)
		hint.add_theme_color_override("font_color", Color(0.62, 0.68, 0.80))
		cv.add_child(hint)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 18)
	_body.add_child(actions)

	var unknown_btn := _button("还没记住", 200, 22,
		Color(0.32, 0.14, 0.18), Color(0.90, 0.35, 0.40), Color(1.0, 0.88, 0.90))
	unknown_btn.disabled = not _flipped
	unknown_btn.pressed.connect(_on_mark.bind(false))
	actions.add_child(unknown_btn)

	var known_btn := _button("记住了", 200, 22,
		Color(0.14, 0.34, 0.22), Color(0.35, 0.85, 0.50), Color(0.92, 1.0, 0.94))
	known_btn.disabled = not _flipped
	known_btn.pressed.connect(_on_mark.bind(true))
	actions.add_child(known_btn)

	var keys := Label.new()
	keys.text = "空格翻卡 · ← 还没记住 · → 记住了"
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	keys.add_theme_font_size_override("font_size", 14)
	keys.add_theme_color_override("font_color", Color(0.62, 0.68, 0.80))
	_body.add_child(keys)

	var exit_row := HBoxContainer.new()
	exit_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.add_child(exit_row)
	var exit_btn := _button("退出背单词", 160, 18,
		Color(0.14, 0.18, 0.24), PANEL_BORDER, Color(0.85, 0.90, 0.98))
	exit_btn.pressed.connect(_quit_study)
	exit_row.add_child(exit_btn)

## ── 本轮完成 ──────────────────────────────────────────────────────

func _build_done() -> void:
	var total: int = _deck.size()
	var unknown: int = _unknown.size()

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(680, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel",
		_style(PANEL_BG, Color(0.36, 0.80, 0.92) if unknown == 0 else ACCENT, 2, 16, 24))
	_body.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "本轮完成"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", ACCENT)
	vb.add_child(title)

	var score := Label.new()
	score.text = "%d / %d" % [_known, total]
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score.add_theme_font_size_override("font_size", 46)
	score.add_theme_color_override("font_color", TEXT_MAIN)
	vb.add_child(score)

	var detail := Label.new()
	detail.text = "记住 %d 个 · 待复习 %d 个" % [_known, unknown]
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.add_theme_font_size_override("font_size", 18)
	detail.add_theme_color_override("font_color", TEXT_SUB)
	vb.add_child(detail)

	var note := Label.new()
	note.text = "再复习一轮，把没记住的单词拿下" if unknown > 0 else "全部记住，可以换一组新单词了"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 17)
	note.add_theme_color_override("font_color",
		Color(1.0, 0.78, 0.35) if unknown > 0 else Color(0.55, 0.92, 0.65))
	vb.add_child(note)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 14)
	vb.add_child(actions)

	if unknown > 0:
		var review_btn := _button("复习 %d 个" % unknown, 190, 20,
			Color(0.15, 0.40, 0.25), Color(0.35, 0.85, 0.50), Color(1.0, 1.0, 1.0))
		review_btn.pressed.connect(_review_unknown)
		actions.add_child(review_btn)

	var restart_btn := _button("换一组", 150, 20,
		Color(0.14, 0.18, 0.24), PANEL_BORDER, Color(0.85, 0.90, 0.98))
	restart_btn.pressed.connect(_restart)
	actions.add_child(restart_btn)

	var quiz_btn := _button("去刷题", 150, 20,
		Color(0.14, 0.18, 0.24), PANEL_BORDER, Color(0.85, 0.90, 0.98))
	quiz_btn.pressed.connect(func() -> void: quiz_mode_requested.emit())
	actions.add_child(quiz_btn)

## ── 交互 ─────────────────────────────────────────────────────────

## 点击卡片翻面。
func _on_card_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_flip()

func _flip() -> void:
	if _phase != Phase.STUDYING:
		return
	_flipped = not _flipped
	SoundFX.play_power()
	_rebuild()

## 标记当前词：记住了累计认识数，没记住加入本轮待复习列表；随后前进一个。
func _on_mark(known: bool) -> void:
	if _phase != Phase.STUDYING or not _flipped:
		return
	if _index < 0 or _index >= _deck.size():
		return
	if known:
		_known += 1
		SoundFX.play_ding()
	else:
		_unknown.append(_deck[_index])
		SoundFX.play_buzz()
	_index += 1
	_flipped = false
	if _index >= _deck.size():
		_phase = Phase.DONE
		SoundFX.play_power()
	_rebuild()

## 只复习本轮没记住的词（牌组替换为待复习列表）。
func _review_unknown() -> void:
	if _unknown.is_empty():
		return
	_deck = _unknown.duplicate()
	_unknown.clear()
	_index = 0
	_flipped = false
	_known = 0
	_phase = Phase.STUDYING
	_rebuild()

## 换一组：回到设置页，保留上次筛选条件。
func _restart() -> void:
	_phase = Phase.SETUP
	_rebuild()

## 退出背单词：回到设置页（与网页版 quitVocab 一致）。
func _quit_study() -> void:
	_phase = Phase.SETUP
	_rebuild()

## 键盘快捷键：空格翻卡、← 没记住、→ 记住了（仅速记阶段生效）。
func _unhandled_input(event: InputEvent) -> void:
	if not visible or _phase != Phase.STUDYING:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			_flip()
			get_viewport().set_input_as_handled()
		KEY_LEFT:
			if _flipped:
				_on_mark(false)
				get_viewport().set_input_as_handled()
		KEY_RIGHT:
			if _flipped:
				_on_mark(true)
				get_viewport().set_input_as_handled()

## ── 视觉工具 ─────────────────────────────────────────────────────

func _style(bg: Color, border: Color, border_width: int, radius: int,
		margin: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	if margin > 0:
		sb.set_content_margin_all(margin)
	return sb

## 统一按钮样式：圆角深色底 + 彩色描边，禁用态自动变灰（翻面前的两个判定按钮）。
func _button(text: String, width: float, font_size: int,
		bg: Color, border: Color, font_color: Color) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(width, 50)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", font_color)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.92, 0.92, 0.92))
	btn.add_theme_color_override("font_disabled_color", Color(0.52, 0.56, 0.64))
	btn.add_theme_stylebox_override("normal", _style(bg, border, 2, 12))
	btn.add_theme_stylebox_override("hover", _style(bg.lightened(0.12), border.lightened(0.25), 3, 12))
	btn.add_theme_stylebox_override("pressed", _style(bg.darkened(0.15), border, 2, 12))
	btn.add_theme_stylebox_override("focus", _style(bg, border, 3, 12))
	btn.add_theme_stylebox_override("disabled",
		_style(Color(0.14, 0.16, 0.21), Color(0.28, 0.32, 0.40), 2, 12))
	return btn
