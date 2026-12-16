class_name StorySubtitle
extends CanvasLayer

## 途中旁白字幕：屏幕底部居中的一条字幕条，监听 EventBus.story_subtitle 入队播放。
## 同屏只显示一条（避免刷屏）；答题面板弹出时自动隐藏并暂停计时，关闭后恢复。
## 层级 0：位于 HUD/答题面板（默认 layer=1）之下，不遮挡分数与答题界面。

## 单条字幕的淡入淡出时长（秒）。
const FADE_TIME: float = 0.25
## 默认显示时长下限（秒）与按字数延长的系数。
## 剧情改写成对白后单条更长、也更口语，所以每字成本从 0.16 降到 0.12，
## 避免字幕队列追不上跑速、把终点结局盖在后面。
const BASE_DURATION: float = 2.2
const CHAR_DURATION: float = 0.11
const MAX_DURATION: float = 9.0

var _panel: PanelContainer
var _label: Label
var _queue: Array = []
var _playing: bool = false
var _paused: bool = false
var _timer: float = 0.0
var _alpha: float = 0.0
var _target_alpha: float = 0.0

func _ready() -> void:
	layer = 0
	_build_ui()
	EventBus.story_subtitle.connect(_on_story_subtitle)
	# 三种答题入口都隐藏字幕；关闭时恢复。
	EventBus.quiz_opened.connect(_on_quiz_opened)
	EventBus.gate_quiz_opened.connect(_on_quiz_opened)
	EventBus.fly_quiz_opened.connect(_on_quiz_opened)
	EventBus.quiz_closed.connect(_on_quiz_closed)

func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.15
	_panel.anchor_right = 0.85
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_top = -132.0
	_panel.offset_bottom = -40.0
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.08, 0.72)
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.corner_radius_bottom_left = 12
	sb.corner_radius_bottom_right = 12
	sb.content_margin_left = 20.0
	sb.content_margin_right = 20.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 24)
	_label.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0))
	_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_label.add_theme_constant_override("outline_size", 6)
	_panel.add_child(_label)

func _on_story_subtitle(text: String, duration: float) -> void:
	if text.strip_edges() == "":
		return
	_queue.append({"text": text, "duration": duration})

func _on_quiz_opened(_a = null, _b = null) -> void:
	# 答题时隐藏字幕并暂停计时（关闭后恢复剩余时长）。
	_paused = true
	_target_alpha = 0.0
	_alpha = 0.0
	_panel.visible = false

func _on_quiz_closed() -> void:
	_paused = false
	if _playing:
		_target_alpha = 1.0

func _start_next() -> void:
	var item: Dictionary = _queue.pop_front()
	var text := str(item.get("text", ""))
	var dur := float(item.get("duration", 0.0))
	if dur <= 0.0:
		dur = clampf(BASE_DURATION + float(text.length()) * CHAR_DURATION, BASE_DURATION, MAX_DURATION)
	_label.text = text
	_timer = dur
	_playing = true
	_target_alpha = 1.0

func _process(delta: float) -> void:
	# 透明度平滑（淡入/淡出）。
	_alpha = move_toward(_alpha, _target_alpha, delta / FADE_TIME)
	_panel.modulate = Color(1.0, 1.0, 1.0, _alpha)
	_panel.visible = _alpha > 0.01
	if _paused:
		return
	if _playing:
		_timer -= delta
		if _timer <= 0.0:
			_playing = false
			_target_alpha = 0.0
		return
	# 空闲且已淡出：若队列还有字幕则继续播放。
	if _alpha < 0.02 and not _queue.is_empty():
		_start_next()
