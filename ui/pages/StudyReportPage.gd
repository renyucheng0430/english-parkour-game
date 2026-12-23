extends Control

## 学习报告标签页：累计数据 / 薄弱知识点 / 错题本，并提供「清空错题」与「开始错题复习」。
## 数据源为 autoload StudyTracker：每次激活都重新拉取，保证与最新作答一致；
## 清空按钮仍是二次确认（第一次只改文案，第二次才真正清空），每次激活都会复位。

const UiStyle = preload("res://ui/UiStyle.gd")
## 与 Menu.gd 一致：用 preload 而不是全局类名，避免新克隆首次运行时类缓存尚未扫描到 MenuFX。
const MenuFXScript = preload("res://ui/MenuFX.gd")

var _root: MarginContainer
var _meta: Label
var _weak: VBoxContainer
var _wrong: VBoxContainer
var _clear_btn: Button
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
	_root.add_theme_constant_override("margin_left", 60)
	_root.add_theme_constant_override("margin_right", 60)
	_root.add_theme_constant_override("margin_bottom", 24)
	_root.add_theme_constant_override("margin_top", int(TabService.safe_top()) + 16)
	add_child(_root)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(
		Color(0.10, 0.13, 0.19, 0.94), Color(0.30, 0.40, 0.50), 2, 16, 24))
	_root.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "学习报告"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	_meta = Label.new()
	_meta.add_theme_font_size_override("font_size", 19)
	_meta.add_theme_color_override("font_color", Color(0.85, 0.90, 0.98))
	_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_meta)

	vb.add_child(_section_title("薄弱知识点 TOP 5"))
	_weak = VBoxContainer.new()
	_weak.add_theme_constant_override("separation", 4)
	vb.add_child(_weak)

	vb.add_child(_section_title("错题本（最近 8 道）"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_wrong = VBoxContainer.new()
	_wrong.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wrong.add_theme_constant_override("separation", 6)
	scroll.add_child(_wrong)
	vb.add_child(scroll)

	var footer := HBoxContainer.new()
	_clear_btn = Button.new()
	_clear_btn.text = "清空错题"
	_clear_btn.custom_minimum_size = Vector2(150, 44)
	_clear_btn.focus_mode = Control.FOCUS_NONE
	_clear_btn.add_theme_font_size_override("font_size", 18)
	_clear_btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.88))
	_clear_btn.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.28, 0.10, 0.13, 0.88), Color(0.90, 0.42, 0.42, 0.70), Color(0.85, 0.30, 0.30, 0.20), 1, 10))
	_clear_btn.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.40, 0.14, 0.18, 0.95), Color(1.0, 0.58, 0.58, 0.95), Color(0.95, 0.35, 0.35, 0.40), 2, 10))
	_clear_btn.pressed.connect(_on_clear)
	footer.add_child(_clear_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)

	var review := Button.new()
	review.text = "开始错题复习"
	review.custom_minimum_size = Vector2(190, 44)
	review.focus_mode = Control.FOCUS_NONE
	review.add_theme_font_size_override("font_size", 18)
	review.add_theme_color_override("font_color", Color(0.94, 1.0, 1.0))
	review.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.03, 0.30, 0.46, 0.95), Color(0.50, 0.98, 1.0, 0.80), Color(0.24, 0.86, 1.0, 0.42), 1, 9))
	review.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.04, 0.42, 0.62, 1.0), Color(0.70, 1.0, 1.0, 1.0), Color(0.32, 0.92, 1.0, 0.60), 2, 9))
	review.pressed.connect(_on_review_start)
	footer.add_child(review)
	vb.add_child(footer)

func _section_title(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	return l

func _plain(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(0.88, 0.91, 0.96))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

func _refresh() -> void:
	var life: Dictionary = StudyTracker.lifetime_summary()
	var pct: int = int(round(float(life.get("accuracy", 0.0)) * 100.0))
	_meta.text = "累计作答 %d · 正确 %d · 正确率 %d%% · 累计错误 %d 次 · 错题 %d 道" % [
		int(life.get("answered", 0)), int(life.get("correct", 0)), pct,
		int(life.get("wrong_total", 0)), int(life.get("distinct_wrong", 0))]

	_clear_children(_weak)
	var weak: Array[Dictionary] = StudyTracker.weak_topics(5)
	if weak.is_empty():
		_weak.add_child(_plain("暂无薄弱知识点数据"))
	else:
		for i in range(weak.size()):
			var row: Dictionary = weak[i]
			var acc: int = int(round(float(row.get("accuracy", 0.0)) * 100.0))
			_weak.add_child(_plain("%d. %s — 错 %d 次 / 作答 %d 次 · 正确率 %d%%" % [
				i + 1, str(row.get("topic", "")), int(row.get("wrong", 0)),
				int(row.get("answered", 0)), acc]))

	_clear_children(_wrong)
	var wrong: Array[Dictionary] = StudyTracker.wrong_questions(8)
	if wrong.is_empty():
		_wrong.add_child(_plain("暂无错题，继续保持！"))
	else:
		for row in wrong:
			var prompt: String = str(row.get("prompt", ""))
			if prompt.length() > 60:
				prompt = prompt.substr(0, 60) + "…"
			_wrong.add_child(_plain(
				"· %s\n   答案：%s · 错 %d 次 / 作答 %d 次 · 知识点：%s" % [
					prompt, str(row.get("answer", "")), int(row.get("wrong", 0)),
					int(row.get("seen", 0)), str(row.get("topic", ""))]))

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
		_root.add_theme_constant_override("margin_top", int(bar_h) + 16)
