class_name StoryDirector
extends Node

## 剧情导演：按地图剧情数据（StoryData）在合适的时机广播途中旁白字幕。
## 触发类型：start（开场结束后立即）/ distance（前向距离达到）/ gate（第 N 次闸门通关）。
## 只顺序扫描、每条只触发一次；重开时随场景重建自然归零。

var _beats: Array = []
var _fired: Array = []
var _gate_count: int = 0
var _intro_done: bool = false

func _ready() -> void:
	var map: MapConfig = GameManager.selected_map
	var map_id := map.id if map != null else "grass"
	var story := StoryData.story(map_id)
	_beats = story.get("beats", [])
	_fired.resize(_beats.size())
	for i in _beats.size():
		_fired[i] = false
	EventBus.gate_cleared.connect(_on_gate_cleared)
	EventBus.story_intro_done.connect(_on_intro_done)

func _on_gate_cleared(_gate: QuizGate) -> void:
	_gate_count += 1

func _on_intro_done() -> void:
	_intro_done = true

func _process(_delta: float) -> void:
	if not _intro_done or GameManager.game_over or GameManager.frozen:
		return
	var dist := 0.0
	var track := GameManager.track as TrackGenerator
	if track != null and GameManager.player != null:
		dist = track.forward_distance(GameManager.player.global_position)
	for i in _beats.size():
		if _fired[i]:
			continue
		var b: Dictionary = _beats[i]
		var trig := str(b.get("trigger", ""))
		var ok := false
		match trig:
			StoryData.TRIGGER_START:
				ok = true
			StoryData.TRIGGER_DISTANCE:
				ok = dist >= float(b.get("value", 0))
			StoryData.TRIGGER_GATE:
				ok = _gate_count >= int(b.get("value", 0))
		if ok:
			_fired[i] = true
			# 若该 beat 附带插画，先请求全屏淡入展示（不冻结游戏），再显示字幕。
			var image_key := str(b.get("image", ""))
			if image_key != "":
				EventBus.story_beat_image.emit(image_key)
			# beat 文本可能带 @角色|台词 标记，字幕是普通 Label，这里先转成「角色：台词」。
			EventBus.story_subtitle.emit(StoryData.to_plain(str(b.get("text", ""))), 0.0)
