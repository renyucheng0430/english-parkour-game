class_name StoryBeatCard
extends CanvasLayer

## 剧情里程碑插画浮层：监听 EventBus.story_beat_image，全屏淡入淡出展示一张插画。
## 不冻结游戏、不拦截输入，与底部字幕同时显示；图片缺失时静默跳过。

const FADE_IN := 0.45
const HOLD_SEC := 1.8
const FADE_OUT := 0.6

var _rect: TextureRect
var _tween: Tween

func _ready() -> void:
	layer = 18
	_rect = TextureRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.modulate = Color(1.0, 1.0, 1.0, 0.0)
	add_child(_rect)
	EventBus.story_beat_image.connect(_on_beat_image)

func _on_beat_image(image_key: String) -> void:
	var tex := DecorConfig.get_texture_any("res://assets/images/story/" + image_key)
	if tex == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_rect.texture = tex
	_rect.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_tween = create_tween()
	_tween.tween_property(_rect, "modulate:a", 1.0, FADE_IN)
	_tween.tween_interval(HOLD_SEC)
	_tween.tween_property(_rect, "modulate:a", 0.0, FADE_OUT)
