class_name StoryEnding
extends CanvasLayer

## 结局剧情：冲过终点线后覆盖全屏播放的收尾剧情（逐行打字机）。
## 打字结束或玩家跳过（空格 / 回车 / 点击「跳过」）后展示本局战绩与「返回地图选择」。
## 层级 21：盖在 HUD / 背包 / 答题界面之上；播放期间 GameManager.frozen 保持 true，
## 玩家停在终点门处定格，不会继续跑动或开箱。
## 文案来自 data/StoryData.gd 每张地图的 "ending" 字段。

## 打字机与换行节奏（秒）。
const CHAR_INTERVAL: float = 0.03
const LINE_HOLD: float = 0.85
const FADE_IN: float = 0.5
const MENU_SCENE: String = "res://main/Menu.tscn"

var _root_ui: Control
var _bg: TextureRect
var _dim: ColorRect
var _text: RichTextLabel
var _summary: VBoxContainer
var _teaser: Label
var _skip: Button
var _hint: Label
var _lines: Array = []
var _line_i: int = 0
var _char_i: int = 0
var _acc: float = 0.0
var _hold: float = 0.0
## 打字是否已结束（结束后 _process 不再推进，只等玩家返回）。
var _done: bool = false
## 是否已开始切场景（防止连按两次触发两次 change_scene）。
var _closing: bool = false

func _ready() -> void:
	layer = 21
	# 结局期间保持冻结：本局已结束，不再接受移动 / 跳跃 / 答题 / 开箱输入。
	GameManager.frozen = true
	var map: MapConfig = GameManager.selected_map
	var map_id: String = map.id if map != null else "grass"
	var story := StoryData.story(map_id)
	var ending: Dictionary = story.get("ending", {})
	_lines = ending.get("lines", [])
	_build_ui(ending, story, map, map_id)
	set_process(true)
	# 淡入：遮住「玩家在终点门处定格」的那一帧，让收尾更像转场而不是卡死。
	_root_ui.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var tw := create_tween()
	tw.tween_property(_root_ui, "modulate", Color(1.0, 1.0, 1.0, 1.0), FADE_IN)

func _build_ui(ending: Dictionary, story: Dictionary, map: MapConfig, map_id: String) -> void:
	_root_ui = Control.new()
	_root_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 吃掉鼠标：否则遮罩下的 HUD（背包 / 商店）仍可点击。
	_root_ui.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root_ui)

	# 背景：优先结局图 → 途中第二张插画 → 开场插画 → 主题色渐变（无图也不崩）。
	_bg = TextureRect.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := _load_end_texture(map_id)
	if tex != null:
		_bg.texture = tex
	else:
		var top := map.sky_top if map != null else Color(0.3, 0.5, 0.35)
		var bottom := map.sky_bottom if map != null else Color(0.1, 0.2, 0.15)
		_bg.texture = _make_gradient(top, bottom)
	_root_ui.add_child(_bg)

	_dim = ColorRect.new()
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0.02, 0.02, 0.05, 0.58)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_ui.add_child(_dim)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 140.0
	root.offset_right = -140.0
	root.offset_top = 80.0
	root.offset_bottom = -60.0
	root.add_theme_constant_override("separation", 9)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_ui.add_child(root)

	var tag := Label.new()
	tag.text = "【 %s · 剧终 】" % str(story.get("genre", ""))
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", 26)
	tag.add_theme_color_override("font_color", Color(0.95, 0.82, 0.55))
	tag.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	tag.add_theme_constant_override("outline_size", 6)
	root.add_child(tag)

	var title := Label.new()
	title.text = str(ending.get("title", story.get("title", "")))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 60)
	title.add_theme_color_override("font_color", Color(1.0, 0.98, 0.92))
	title.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	title.add_theme_constant_override("outline_size", 10)
	root.add_child(title)

	var subtitle := Label.new()
	subtitle.text = str(ending.get("subtitle", ""))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 26)
	subtitle.add_theme_color_override("font_color", Color(0.82, 0.88, 1.0))
	subtitle.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	subtitle.add_theme_constant_override("outline_size", 5)
	root.add_child(subtitle)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, 26.0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(gap)

	# 正文：RichTextLabel 才支持行内着色（对白名字金、台词蓝、段落标题灰）。
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.scroll_active = false
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.add_theme_font_size_override("normal_font_size", 24)
	_text.add_theme_font_size_override("bold_font_size", 24)
	_text.add_theme_color_override("default_color", Color(0.96, 0.97, 1.0))
	_text.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.92))
	_text.add_theme_constant_override("outline_size", 6)
	_text.add_theme_constant_override("line_separation", 6)
	root.add_child(_text)

	# 本局战绩（打字结束后才显示）。
	_summary = VBoxContainer.new()
	_summary.visible = false
	_summary.add_theme_constant_override("separation", 4)
	_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_summary)

	_summary.add_child(_make_stat("本局得分   %d" % GameManager.score, Color(1.0, 0.9, 0.55), 32))
	_summary.add_child(_make_stat(
		"历史最高   %d" % maxi(GameManager.best_score, GameManager.score),
		Color(0.78, 0.9, 1.0), 26))
	_summary.add_child(_make_stat(
		"剩余生命   %d / %d" % [GameManager.health, GameManager.max_health],
		Color(0.82, 0.92, 0.82), 26))

	# 本局学习报告：紧跟战绩的三行小字，字体收窄保证 720p 下不顶出画面。
	var sess: Dictionary = StudyTracker.session_summary()
	var accuracy_pct: int = int(round(float(sess.get("accuracy", 0.0)) * 100.0))
	var weak: Array[Dictionary] = StudyTracker.weak_topics(3)
	var weak_names: Array[String] = []
	for row in weak:
		var name: String = str(row.get("topic", ""))
		if name.length() > 8:
			name = name.substr(0, 8) + "…"
		weak_names.append(name)
	var weak_text: String = ""
	for i in range(weak_names.size()):
		if i > 0:
			weak_text += "、"
		weak_text += weak_names[i]
	if weak_text.is_empty():
		weak_text = "暂无"
	# 三行放进同一个 Label：视觉上仍是三行，但只占一个 VBox 槽位，
	# 避免正文淡出后战绩 + 报告 + 预告 + 按钮在 720p 下顶出 root 容器。
	_summary.add_child(_make_stat(
		"本局正确率   %d / %d  （%d%%）\n薄弱知识点：%s\n待复习错题：%d 道" % [
			int(sess.get("correct", 0)), int(sess.get("answered", 0)), accuracy_pct,
			weak_text, StudyTracker.wrong_questions().size()],
		Color(0.78, 0.9, 1.0), 15))

	# 下卷预告：给整条剧情线留个钩子（第四卷是「全系列终」）。没有 teaser 的图自动省略。
	_teaser = Label.new()
	_teaser.text = str(ending.get("teaser", ""))
	_teaser.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_teaser.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_teaser.add_theme_font_size_override("font_size", 22)
	_teaser.add_theme_color_override("font_color", Color(0.95, 0.82, 0.55))
	_teaser.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_teaser.add_theme_constant_override("outline_size", 5)
	if _teaser.text != "":
		var gap_top := Control.new()
		gap_top.custom_minimum_size = Vector2(0.0, 12.0)
		_summary.add_child(gap_top)
		_summary.add_child(_teaser)
		var gap_bottom := Control.new()
		gap_bottom.custom_minimum_size = Vector2(0.0, 4.0)
		_summary.add_child(gap_bottom)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var back := Button.new()
	back.text = "返回地图选择 ▶"
	back.add_theme_font_size_override("font_size", 28)
	back.add_theme_color_override("font_color", Color(1.0, 0.95, 0.85))
	back.custom_minimum_size = Vector2(320.0, 62.0)
	back.add_theme_stylebox_override("normal", _button_style(Color(0.08, 0.10, 0.16, 0.88)))
	back.add_theme_stylebox_override("hover", _button_style(Color(0.16, 0.20, 0.28, 0.92)))
	back.add_theme_stylebox_override("pressed", _button_style(Color(0.05, 0.06, 0.10, 0.95)))
	back.pressed.connect(_go_menu)
	btn_row.add_child(back)

	# 错题复习入口：与「返回地图选择」同一行，不额外占用纵向空间。
	var review := Button.new()
	review.text = "错题复习 ▶"
	review.add_theme_font_size_override("font_size", 26)
	review.add_theme_color_override("font_color", Color(1.0, 0.95, 0.85))
	review.custom_minimum_size = Vector2(240.0, 62.0)
	review.add_theme_stylebox_override("normal", _button_style(Color(0.08, 0.10, 0.16, 0.88)))
	review.add_theme_stylebox_override("hover", _button_style(Color(0.16, 0.20, 0.28, 0.92)))
	review.add_theme_stylebox_override("pressed", _button_style(Color(0.05, 0.06, 0.10, 0.95)))
	review.pressed.connect(_on_review)
	btn_row.add_child(review)
	_summary.add_child(btn_row)

	# 底部操作行：打字中是「跳过」，战绩出来后变成「返回」提示。
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	_hint = Label.new()
	_hint.text = "空格 / 回车 继续"
	_hint.add_theme_font_size_override("font_size", 20)
	_hint.add_theme_color_override("font_color", Color(0.75, 0.8, 0.9, 0.85))
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_hint)
	_skip = Button.new()
	_skip.text = "跳过 ▶"
	_skip.add_theme_font_size_override("font_size", 24)
	_skip.pressed.connect(_finish_typing)
	row.add_child(_skip)
	root.add_child(row)

## 结局按钮的圆角描边样式（默认主题的按钮在这里几乎没有可见底板，读起来像一行纯文字）。
func _button_style(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(1.0, 0.84, 0.45, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 26.0
	sb.content_margin_right = 26.0
	return sb

## 一行居中的战绩文字。
func _make_stat(text: String, color: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	return l

## 按优先级依次尝试结局图 / 途中插画 / 开场插画，全部缺失时返回 null。
func _load_end_texture(map_id: String) -> Texture2D:
	for key in ["end", "ending", "beat_2", "intro"]:
		for ext in [".png", ".jpg", ".jpeg", ".webp"]:
			var path := "res://assets/images/story/%s_%s%s" % [map_id, key, ext]
			if ResourceLoader.exists(path):
				var res := load(path)
				if res is Texture2D:
					return res
	return null

## 用主题上/下两色生成竖直渐变贴图（无插画时的兜底背景）。
func _make_gradient(a: Color, b: Color) -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, a)
	g.set_color(1, b)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2(0.0, 0.0)
	t.fill_to = Vector2(0.0, 1.0)
	t.width = 4
	t.height = 256
	return t

func _input(event: InputEvent) -> void:
	if _closing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_SPACE or kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_ESCAPE:
			# 吃掉按键：避免同一帧的事件继续传到 Player._unhandled_input 造成白跳。
			get_viewport().set_input_as_handled()
			if _done:
				_go_menu()
			else:
				_finish_typing()

func _process(delta: float) -> void:
	if _done:
		return
	if _lines.is_empty():
		_finish_typing()
		return
	if _line_i >= _lines.size():
		_finish_typing()
		return
	if _hold > 0.0:
		_hold -= delta
		if _hold <= 0.0:
			_line_i += 1
			_char_i = 0
			_render()
		return
	_acc += delta
	# 打字按「纯文本字数」推进：对白行的 @角色| 标记不算字数，否则会先空转几个字符。
	var need: int = StoryData.to_plain(str(_lines[_line_i])).length()
	while _acc >= CHAR_INTERVAL and _char_i < need:
		_acc -= CHAR_INTERVAL
		_char_i += 1
	_render()
	if _char_i >= need:
		_hold = LINE_HOLD
		_acc = 0.0

func _render() -> void:
	if _done:
		return
	_text.text = StoryData.typed_bbcode(_lines, _line_i, _char_i)

## 结束打字：立刻补全全文并展示战绩面板。
func _finish_typing() -> void:
	if _done:
		return
	_done = true
	_line_i = _lines.size()
	_char_i = 0
	_text.text = StoryData.typed_bbcode(_lines, _lines.size(), 0)
	_skip.visible = false
	_hint.text = "空格 / 回车 返回菜单"
	_summary.visible = true
	_summary.modulate = Color(1.0, 1.0, 1.0, 0.0)
	# 正文 + 战绩一起堆在竖排容器里会顶出 720p 画面底部，所以先淡出正文、再收起，
	# 让战绩面板自然落到标题下方（视觉上是「正文收、结算起」的转场，而不是硬跳）。
	var tw := create_tween()
	tw.tween_property(_text, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.25)
	tw.tween_callback(func() -> void: _text.visible = false)
	tw.tween_property(_summary, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.25)

## 返回地图选择：解除冻结状态并切场景。
func _go_menu() -> void:
	if _closing:
		return
	_closing = true
	GameManager.frozen = false
	var err := get_tree().change_scene_to_file(MENU_SCENE)
	if err != OK:
		_closing = false
		push_error("StoryEnding：返回菜单失败（错误码 %d）：%s" % [err, MENU_SCENE])

## 错题复习：带复习标记回菜单，由菜单的「开始游戏」带入对应地图。
func _on_review() -> void:
	if _closing:
		return
	_closing = true
	StudyTracker.set_review_mode(true)
	GameManager.frozen = false
	var err := get_tree().change_scene_to_file(MENU_SCENE)
	if err != OK:
		_closing = false
		push_error("StoryEnding：错题复习返回菜单失败（错误码 %d）：%s" % [err, MENU_SCENE])
