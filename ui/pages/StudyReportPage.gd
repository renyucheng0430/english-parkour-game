extends Control

## 学习报告标签页：累计数据 / 薄弱知识点 / 错题本，并提供「清空错题」与「开始错题复习」。
## 数据源为 autoload StudyTracker：每次激活都重新拉取，保证与最新作答一致；
## 清空按钮仍是二次确认（第一次只改文案，第二次才真正清空），每次激活都会复位。
##
## 视觉（v2「神经玻璃」）：页头 + 四枚数据小卡 + 一块玻璃看板；
## 薄弱知识点用「条形进度」表达正确率，错题用玻璃行块，信息层级比原来的整段文字更清楚。

const UiStyle = preload("res://ui/UiStyle.gd")
const UiParts = preload("res://ui/UiParts.gd")
## 与 Menu.gd 一致：用 preload 而不是全局类名，避免新克隆首次运行时类缓存尚未扫描到 MenuFX。
const MenuFXScript = preload("res://ui/MenuFX.gd")

## 报告页强调色：冷蓝（与「学习报告」标签页、入口按钮呼应）。
const ACCENT := Color(0.46, 0.84, 1.0)

var _root: MarginContainer
var _body: VBoxContainer
var _weak: VBoxContainer
var _wrong: VBoxContainer
var _clear_btn: Button
## 顶部四枚指标卡（值在 _refresh 里刷新）。
var _tiles: Dictionary = {}
## 清空按钮的二次确认状态。
var _confirming: bool = false

func _ready() -> void:
	_build_background()
	_build_ui()
	_reset_clear_confirm()
	_refresh()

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
	_root.add_theme_constant_override("margin_bottom", 20)
	_root.add_theme_constant_override("margin_top", int(TabService.safe_top()) + 12)
	add_child(_root)

	_body = VBoxContainer.new()
	# 宽屏下内容列封顶 1176px 并居中，窄屏按视口收缩（指标卡与看板不会被拉散 / 裁切）。
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	var center := HBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	_root.add_child(center)
	center.add_child(_body)
	UiParts.bind_content_width(self, _body, 52.0)

	_body.add_child(UiParts.page_header(
		"L E A R N I N G   D A S H B O A R D   ·   学习数据看板",
		"学习报告",
		"累计作答、正确率与错题本都出自本机存档；错题可直接开一局复习",
		ACCENT))

	# 四枚指标卡：把关键数字提到最上面，一眼能读完。
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 12)
	_body.add_child(stats)
	_tiles["answered"] = UiParts.stat_tile("累计作答", "0", ACCENT)
	_tiles["accuracy"] = UiParts.stat_tile("正确率", "0%", UiStyle.OK)
	_tiles["wrong"] = UiParts.stat_tile("错题本", "0 道", UiStyle.WARN)
	_tiles["weak"] = UiParts.stat_tile("薄弱知识点", "0 个", UiStyle.ACCENT_3)
	for key in ["answered", "accuracy", "wrong", "weak"]:
		stats.add_child(_tiles[key])

	# 主看板：一块玻璃面板装下两个区块与底部操作。
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiStyle.glass(ACCENT, UiStyle.R_LG, 18, 1, 0.34))
	_body.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	vb.add_child(UiStyle.section_label("薄弱知识点 TOP 5", UiStyle.ACCENT_3))
	_weak = VBoxContainer.new()
	_weak.add_theme_constant_override("separation", 4)
	vb.add_child(_weak)

	vb.add_child(UiParts.hairline(ACCENT, 0.20))
	vb.add_child(UiStyle.section_label("错题本（最近 8 道）", UiStyle.WARN))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_wrong = VBoxContainer.new()
	_wrong.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wrong.add_theme_constant_override("separation", 6)
	scroll.add_child(_wrong)
	vb.add_child(scroll)

	vb.add_child(UiParts.hairline(ACCENT, 0.20))
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	_clear_btn = Button.new()
	_clear_btn.text = "清空错题"
	_clear_btn.custom_minimum_size = Vector2(150, 44)
	_clear_btn.focus_mode = Control.FOCUS_NONE
	_clear_btn.add_theme_font_size_override("font_size", 18)
	UiStyle.style_button(_clear_btn, "danger", UiStyle.R_MD)
	_clear_btn.pressed.connect(_on_clear)
	footer.add_child(_clear_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(spacer)

	var review := Button.new()
	review.text = "开始错题复习  ▶"
	review.custom_minimum_size = Vector2(190, 44)
	review.focus_mode = Control.FOCUS_NONE
	review.add_theme_font_size_override("font_size", 18)
	UiStyle.style_button(review, "primary", UiStyle.R_MD)
	review.pressed.connect(_on_review_start)
	footer.add_child(review)
	vb.add_child(footer)
	UiParts.fade_in(_body, 0.2)

func _plain(text: String) -> Label:
	return UiStyle.text_label(text, 15, UiStyle.TEXT_SUB)

func _clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

## 更新单枚指标卡的数值（不动布局，只改文字）。
func _set_tile(key: String, text: String) -> void:
	var tile: PanelContainer = _tiles.get(key)
	if tile == null:
		return
	var v := tile.find_child("Value", true, false) as Label
	if v != null:
		v.text = text

func _refresh() -> void:
	var life: Dictionary = StudyTracker.lifetime_summary()
	var pct: int = int(round(float(life.get("accuracy", 0.0)) * 100.0))
	var answered := int(life.get("answered", 0))
	var wrong_kinds := int(life.get("distinct_wrong", 0))
	var weak: Array[Dictionary] = StudyTracker.weak_topics(5)
	_set_tile("answered", str(answered))
	_set_tile("accuracy", "%d%%" % pct)
	_set_tile("wrong", "%d 道" % wrong_kinds)
	_set_tile("weak", "%d 个" % weak.size())

	_clear_children(_weak)
	if weak.is_empty():
		_weak.add_child(_plain("暂无薄弱知识点数据"))
	else:
		for i in range(weak.size()):
			_weak.add_child(_weak_row(i + 1, weak[i]))

	_clear_children(_wrong)
	var wrong: Array[Dictionary] = StudyTracker.wrong_questions(8)
	if wrong.is_empty():
		_wrong.add_child(_plain("暂无错题，继续保持！"))
	else:
		for row in wrong:
			_wrong.add_child(_wrong_row(row))

## 一条薄弱知识点：序号 + 名称 + 正确率条 + 数值，比长句更容易扫读。
func _weak_row(index: int, row: Dictionary) -> Control:
	var acc := float(row.get("accuracy", 0.0))
	var pct := int(round(acc * 100.0))
	var color := UiStyle.DANGER
	if acc >= 0.8:
		color = UiStyle.OK
	elif acc >= 0.5:
		color = UiStyle.WARN

	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UiStyle.glass(color, UiStyle.R_SM, 0, 0, 0.26))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	box.add_child(hb)

	var idx := Label.new()
	idx.text = "%02d" % index
	idx.custom_minimum_size = Vector2(28, 0)
	idx.add_theme_font_size_override("font_size", 13)
	idx.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	idx.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	idx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(idx)

	var name_label := Label.new()
	name_label.text = str(row.get("topic", ""))
	name_label.custom_minimum_size = Vector2(200, 0)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", UiStyle.TEXT_MAIN)
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(name_label)

	var bar := ProgressBar.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.custom_minimum_size = Vector2(0, 8)
	bar.min_value = 0
	bar.max_value = 100
	bar.value = pct
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background",
		UiStyle.panel_style(Color(0.105, 0.130, 0.180, 0.95), Color(0.44, 0.72, 0.94, 0.30), 1, 4))
	bar.add_theme_stylebox_override("fill", UiStyle.panel_style(color, color.lightened(0.25), 0, 4))
	hb.add_child(bar)

	var detail := Label.new()
	detail.text = "%d%%  ·  错 %d / 答 %d" % [pct, int(row.get("wrong", 0)), int(row.get("answered", 0))]
	detail.custom_minimum_size = Vector2(180, 0)
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	detail.add_theme_font_size_override("font_size", 13)
	detail.add_theme_color_override("font_color", UiStyle.text_color(color))
	detail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(detail)
	return box

## 一条错题：题干 + 答案 / 错误统计，装进玻璃行块，便于逐条核对。
func _wrong_row(row: Dictionary) -> Control:
	var prompt: String = str(row.get("prompt", ""))
	if prompt.length() > 60:
		prompt = prompt.substr(0, 60) + "…"
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UiStyle.glass(UiStyle.WARN, UiStyle.R_SM, 0, 0, 0.22))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	box.add_child(vb)

	var q := Label.new()
	q.text = prompt
	q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	q.add_theme_font_size_override("font_size", 16)
	q.add_theme_color_override("font_color", UiStyle.TEXT_MAIN)
	q.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(q)

	var meta := Label.new()
	meta.text = "答案：%s   ·   错 %d 次 / 作答 %d 次   ·   知识点：%s" % [
		str(row.get("answer", "")), int(row.get("wrong", 0)),
		int(row.get("seen", 0)), str(row.get("topic", ""))]
	meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meta.add_theme_font_size_override("font_size", 13)
	meta.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(meta)
	return box

func _reset_clear_confirm() -> void:
	_confirming = false
	if _clear_btn != null:
		_clear_btn.text = "清空错题"

## 清空错题：第一次只把按钮变成「确认清空？」，第二次才真正清空。
func _on_clear() -> void:
	if not _confirming:
		_confirming = true
		_clear_btn.text = "确认清空？"
		return
	_reset_clear_confirm()
	StudyTracker.clear_all()
	_refresh()

## 错题复习：打开新的游戏标签（复习模式），题目优先来自错题本。
## 所选地图沿用首页当前选中的地图（GameManager.selected_map），没有则退回第一张。
func _on_review_start() -> void:
	StudyTracker.set_review_mode(true)
	GameManager.review_mode = true
	GameManager.quiz_source = "bank"
	GameManager.vocab_unit = 0
	var map: MapConfig = GameManager.selected_map
	if map == null:
		map = Maps.all()[0]
	GameManager.selected_map = map
	var title: String = map.name
	if map.is_platform():
		title += "·平台"
	title += "·复习"
	TabService.launch_game(map.scene_path, title, map.accent)

## ── 壳层回调 ──────────────────────────────────────────────────────

func on_page_activate() -> void:
	_reset_clear_confirm()
	_refresh()

## 报告没有页面栈：Esc 交回壳层，由壳层关闭本标签。
func on_page_back() -> bool:
	return false

func on_metrics_changed(bar_h: float) -> void:
	if _root != null:
		_root.add_theme_constant_override("margin_top", int(bar_h) + 12)
