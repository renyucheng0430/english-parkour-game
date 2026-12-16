class_name StoryIntro
extends CanvasLayer

## 开场剧情：进入地图后覆盖全屏的可跳过剧情，分页 + 逐行打字机浮现。
## 播放期间冻结玩家输入（GameManager.frozen = true）且暂停计分；
## 播放完毕或点击「跳过」后解冻并广播 EventBus.story_intro_done，再自毁。
## 层级 20：盖在所有 HUD / 背包之上，保证开场时不被遮挡。
##
## 为什么要分页：文案现在是十几个短句（含对白），一屏塞不下；
## 每页 6 行、页内打完自动淡出换页，读起来像一幕幕推进，而不是一屏糊死。
## 对白 / 段落标记的解析统一交给 data/StoryData.gd，这里只负责「打到第几个字」。

## 每页最多显示几行。
const PAGE_SIZE: int = 6
## 打字机、换行、翻页节奏（秒）。
const CHAR_INTERVAL: float = 0.03
const LINE_HOLD: float = 0.8
const PAGE_FADE: float = 0.2
const FADE_OUT: float = 0.4

var _root_ui: Control
var _bg: TextureRect
var _dim: ColorRect
var _text: RichTextLabel
var _hint: Label

## 分页后的行数组：_pages[页][行] = 原始带标记的文本。
var _pages: Array = []
var _page: int = 0
var _li: int = 0
var _ci: int = 0
var _acc: float = 0.0
var _hold: float = 0.0
## 翻页淡出/淡入中：暂停打字推进，避免与新页第一行抢状态。
var _page_fading: bool = false
var _done: bool = false

func _ready() -> void:
	layer = 20
	GameManager.frozen = true
	var map: MapConfig = GameManager.selected_map
	var map_id := map.id if map != null else "grass"
	var story := StoryData.story(map_id)
	_build_pages(story.get("intro", []))
	_build_ui(story, map)
	set_process(true)

## 把整段开场切成每页 PAGE_SIZE 行。
func _build_pages(lines: Array) -> void:
	_pages.clear()
	var page: Array = []
	for line in lines:
		page.append(str(line))
		if page.size() >= PAGE_SIZE:
			_pages.append(page)
			page = []
	if not page.is_empty():
		_pages.append(page)

func _build_ui(story: Dictionary, map: MapConfig) -> void:
	_root_ui = Control.new()
	_root_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 剧情播放期间必须吃掉鼠标：IGNORE 会让点击穿透到下层 HUD（背包 / 商店 / 飞行按钮），
	# 导致剧情遮罩下仍能打开面板。STOP 只拦截空白处点击，子节点（「跳过」按钮）照常可点。
	_root_ui.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root_ui)

	# 背景：优先加载地图剧情插画，缺失时退化为主题色竖直渐变（保证无图也不崩）。
	_bg = TextureRect.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := _load_intro_texture(map.id if map != null else "grass")
	if tex != null:
		_bg.texture = tex
	else:
		var top := map.sky_top if map != null else Color(0.3, 0.5, 0.35)
		var bottom := map.sky_bottom if map != null else Color(0.1, 0.2, 0.15)
		_bg.texture = _make_gradient(top, bottom)
	_root_ui.add_child(_bg)

	_dim = ColorRect.new()
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0.02, 0.03, 0.06, 0.62)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_ui.add_child(_dim)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 132.0
	root.offset_right = -132.0
	root.offset_top = 64.0
	root.offset_bottom = -48.0
	root.add_theme_constant_override("separation", 8)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_ui.add_child(root)

	var genre := Label.new()
	genre.text = "【 %s 】" % str(story.get("genre", ""))
	genre.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	genre.add_theme_font_size_override("font_size", 24)
	genre.add_theme_color_override("font_color", Color(0.95, 0.82, 0.55))
	genre.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	genre.add_theme_constant_override("outline_size", 6)
	root.add_child(genre)

	var title := Label.new()
	title.text = str(story.get("title", ""))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 54)
	title.add_theme_color_override("font_color", Color(1.0, 0.98, 0.92))
	title.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	title.add_theme_constant_override("outline_size", 10)
	root.add_child(title)

	var subtitle := Label.new()
	subtitle.text = str(story.get("subtitle", ""))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 24)
	subtitle.add_theme_color_override("font_color", Color(0.82, 0.88, 1.0))
	subtitle.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	subtitle.add_theme_constant_override("outline_size", 5)
	root.add_child(subtitle)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, 22.0)
	root.add_child(gap)

	# 正文：RichTextLabel 才支持行内着色（对白名字金、台词蓝、段落标题灰）。
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.scroll_active = false
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.add_theme_font_size_override("normal_font_size", 24)
	_text.add_theme_font_size_override("bold_font_size", 24)
	_text.add_theme_color_override("default_color", Color(0.96, 0.97, 1.0))
	_text.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.92))
	_text.add_theme_constant_override("outline_size", 6)
	_text.add_theme_constant_override("line_separation", 8)
	root.add_child(_text)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	_hint = Label.new()
	_hint.text = "空格 / 回车 跳过"
	_hint.add_theme_font_size_override("font_size", 20)
	_hint.add_theme_color_override("font_color", Color(0.75, 0.8, 0.9, 0.85))
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_hint)
	var skip := Button.new()
	skip.text = "跳过 ▶"
	skip.add_theme_font_size_override("font_size", 22)
	skip.pressed.connect(_finish)
	row.add_child(skip)
	root.add_child(row)

func _load_intro_texture(map_id: String) -> Texture2D:
	for ext in [".png", ".jpg", ".jpeg", ".webp"]:
		var path := "res://assets/images/story/%s_intro%s" % [map_id, ext]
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
	if _done:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE or kc == KEY_SPACE or kc == KEY_ENTER or kc == KEY_KP_ENTER:
			# _finish() 会同步把 frozen 置回 false；同一个按键事件随后还会传到
			# Player._unhandled_input，若不吃掉该事件，玩家会在剧情结束时白跳一下。
			get_viewport().set_input_as_handled()
			_finish()

func _process(delta: float) -> void:
	if _done or _page_fading:
		return
	if _pages.is_empty():
		_finish()
		return
	var page: Array = _pages[_page]
	if _li >= page.size():
		_next_page()
		return
	if _hold > 0.0:
		_hold -= delta
		if _hold <= 0.0:
			_li += 1
			_ci = 0
			_acc = 0.0
			if _li >= page.size():
				_next_page()
			else:
				_render()
		return
	_acc += delta
	# 打字按「纯文本字数」推进：对白行的 @角色| 标记不算字数，否则会先空转几个字符。
	var need: int = StoryData.to_plain(str(page[_li])).length()
	while _acc >= CHAR_INTERVAL and _ci < need:
		_acc -= CHAR_INTERVAL
		_ci += 1
	_render()
	if _ci >= need:
		_hold = LINE_HOLD
		_acc = 0.0

## 重绘整页：已完成的行整行、当前行按字数截断（对白分两段着色）。
func _render() -> void:
	if _done:
		return
	var page: Array = _pages[_page]
	_text.text = StoryData.typed_bbcode(page, _li, _ci)

## 翻页：淡出旧页 → 换内容 → 淡入新页；最后一页结束后收场。
func _next_page() -> void:
	if _page + 1 >= _pages.size():
		_finish()
		return
	_page_fading = true
	var tw := create_tween()
	tw.tween_property(_text, "modulate:a", 0.0, PAGE_FADE)
	tw.tween_callback(func() -> void:
		_page += 1
		_li = 0
		_ci = 0
		_acc = 0.0
		_hold = 0.0
		_text.text = "")
	tw.tween_property(_text, "modulate:a", 1.0, PAGE_FADE)
	tw.tween_callback(func() -> void: _page_fading = false)

## 结束开场剧情：解冻输入、广播完成信号、淡出并销毁。
func _finish() -> void:
	if _done:
		return
	_done = true
	set_process(false)
	GameManager.frozen = false
	EventBus.story_intro_done.emit()
	var tw := create_tween()
	tw.tween_property(_root_ui, "modulate", Color(1.0, 1.0, 1.0, 0.0), FADE_OUT)
	tw.tween_callback(queue_free)
