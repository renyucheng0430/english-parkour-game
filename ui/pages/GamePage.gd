extends Node

## 游戏页容器：在标签内承载一局跑酷（main/Game.tscn）或平台跳跃（main/PlatformGame.tscn）。
##
## 为什么要这一层：3D 场景的「隐藏」分三处 —— Node3D.visible 只管 3D 节点，
## 管不到兄弟 CanvasLayer；process_mode 只停逻辑，不停渲染。所以切走标签时必须
## 同时做三件事：快照并强制 GameManager.frozen、隐藏 3D 根与全部 CanvasLayer、挂起答题结算。
## 切回时按快照逆序恢复，保证玩家不会在后台继续前进、答题分数也不会悄悄结算。

var _game: Node = null
## 切走前的冻结状态：切回时原样还原（答题中切走再回来仍应保持冻结）。
var _frozen_snapshot: bool = false
## 是否曾经被切走过：首次激活不能写 GameManager.frozen ——
## 开场剧情（StoryIntro）在 _ready 里已经置 frozen=true，这里若用默认快照(false)覆盖，
## 剧情期间就能按 W/A/D/空格偷跑，里程计分只看 frozen，会白涨分。
var _has_deactivated: bool = false
## 各 CanvasLayer 切走前的可见性（QuizUI 弹层靠自身 visible 控制，不能一律置 true）。
var _layer_vis: Dictionary = {}

## 实例化游戏场景并挂到本页（由壳层在加入场景树后调用一次）。
func setup(scene_path: String) -> void:
	var packed: Resource = load(scene_path)
	if packed == null or not (packed is PackedScene):
		push_error("GamePage：无法加载游戏场景 %s" % scene_path)
		return
	_game = (packed as PackedScene).instantiate()
	add_child(_game)

func game_root() -> Node:
	return _game

func on_page_activate() -> void:
	_restore_layers()
	if _game is Node3D:
		(_game as Node3D).visible = true
	# 只有「从失活恢复」才还原冻结快照；首次激活保留场景自己的冻结状态（开场剧情等）。
	if _has_deactivated:
		_has_deactivated = false
		# 先还原冻结快照，再放行挂起的结算：结算本身会按规则再改写 frozen。
		GameManager.frozen = _frozen_snapshot
		var quiz := _find_quiz()
		if quiz != null:
			quiz.call("set_settle_deferred", false)
	if _game != null and _game.has_method("on_page_activate"):
		_game.call("on_page_activate")

## 冻结本页：快照当前 frozen、强制冻结、挂起答题结算，并让场景停止 process/physics。
## keep_visible = true 用于关闭确认弹窗期间：只冻结不隐藏画面，遮罩后仍能看到定格的赛场。
func on_page_deactivate(keep_visible: bool = false) -> void:
	_frozen_snapshot = GameManager.frozen
	_has_deactivated = true
	GameManager.frozen = true
	var quiz := _find_quiz()
	if quiz != null:
		quiz.call("set_settle_deferred", true)
	if not keep_visible:
		if _game is Node3D:
			(_game as Node3D).visible = false
		_stash_layers()
	if _game != null and _game.has_method("on_page_deactivate"):
		_game.call("on_page_deactivate")

## 页面内 Esc：游戏语义（剧情跳过 / 结局返回）由场景自己处理，这里不接管。
func on_page_back() -> bool:
	return false

## 标签栏高度变化（窗口缩放）：把新的顶部安全区转发给页内 HUD / 背包 / 广告横幅 / 答题面板，
## 否则它们只在 _ready 读一次 safe_top，放大窗口后会被更高的标签栏压住。
func on_metrics_changed(bar_h: float) -> void:
	if _game == null:
		return
	_push_safe_top(_game, bar_h)

func _push_safe_top(node: Node, bar_h: float) -> void:
	for c in node.get_children():
		if c.has_method("apply_safe_top"):
			c.call("apply_safe_top", bar_h)
		_push_safe_top(c, bar_h)

## 收集游戏场景里的全部 CanvasLayer（HUD / 答题 / 触屏 / 背包 / 字幕 / 剧情 / 广告）。
func _collect_layers() -> Array:
	if _game == null:
		return []
	return _game.find_children("*", "CanvasLayer", true, false)

func _stash_layers() -> void:
	_layer_vis.clear()
	for l in _collect_layers():
		var layer := l as CanvasLayer
		_layer_vis[layer] = layer.visible
		layer.visible = false

func _restore_layers() -> void:
	for l in _collect_layers():
		var layer := l as CanvasLayer
		if _layer_vis.has(layer):
			layer.visible = bool(_layer_vis[layer])
	_layer_vis.clear()

## 找到本局的答题面板（QuizUI）：结算等待期间切走标签时用于挂起结算。
func _find_quiz() -> Node:
	if _game == null:
		return null
	var direct: Variant = _game.get("_quiz")
	if direct != null and direct is Node and is_instance_valid(direct) \
			and (direct as Node).has_method("set_settle_deferred"):
		return direct as Node
	for l in _collect_layers():
		if l.has_method("set_settle_deferred"):
			return l
	return null
