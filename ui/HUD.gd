class_name HUD
extends CanvasLayer

## 抬头显示：得分、生命、操作提示与游戏结束遮罩。

var _score: Label
var _health: Label
var _hint: Label
var _msg: Label
var _status: Label
## 左上角生命条：槽底 + 填充条。
var _hp_bar_back: ColorRect
var _hp_fill: ColorRect
## 屏幕中部的受击提示（如「撞上高栏 -2」/「护盾抵挡」）。
var _dmg_msg: Label
## 最近一次撞击的障碍名称（由 EventBus.player_hit 提供）。
var _last_hit_label: String = "障碍"
## 受击提示的淡出补间。
var _dmg_tween: Tween
## 复活按钮（仅游戏结束时显示）与「I to fly」技能按钮。
var _revive_btn: Button
var _fly_btn: Button
## 答题期间隐藏 HUD（避免分数/血条/操作提示压在答题面板上）。
## 记录每个控件答题前的可见性，答题结束后原样恢复。
var _hidden_by_quiz: Dictionary = {}
## 当前已应用的顶部安全区（标签栏高度）：窗口缩放时按差值整体下移/上移。
var _safe_top: float = 0.0

func _ready() -> void:
	# 顶部让出标签栏高度：标签栏盖在所有游戏 UI 之上，HUD 不能钻到它下面。
	_safe_top = TabService.safe_top()
	var pad := _safe_top
	_score = Label.new()
	_score.position = Vector2(24, 20 + pad)
	_score.add_theme_font_size_override("font_size", 30)
	_apply_readable_outline(_score)
	add_child(_score)

	_health = Label.new()
	_health.position = Vector2(24, 60 + pad)
	_health.add_theme_font_size_override("font_size", 30)
	_apply_readable_outline(_health)
	add_child(_health)

	# 生命条（槽底 160x14，填充 156x10，位于「生命」文字正下方）
	_hp_bar_back = ColorRect.new()
	_hp_bar_back.color = Color(0.08, 0.08, 0.1, 0.75)
	_hp_bar_back.position = Vector2(24, 102 + pad)
	_hp_bar_back.size = Vector2(160, 14)
	_hp_bar_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bar_back)

	_hp_fill = ColorRect.new()
	_hp_fill.color = Color(0.25, 0.85, 0.3)
	_hp_fill.position = Vector2(26, 104 + pad)
	_hp_fill.size = Vector2(156, 10)
	_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_fill)

	_hint = Label.new()
	_hint.text = "键盘：A/D 或 ←/→ 换道 · 按住 W/↑ 前进（松手即停）· 空格跳跃\n触屏：左下摇杆—上推前进、左右换道 · 右下按钮跳跃\n遇到能量闸门须答题才能继续；中间道有宝箱；小心滑动/旋转的动态障碍"
	_hint.position = Vector2(24, 200 + pad)
	_apply_readable_outline(_hint)
	add_child(_hint)

	# 状态栏：显示护盾层数 / 无敌 / 缓速 / 吸铁石 / 幸运星等临时道具状态。
	# 字号 20 + 自动换行，避免状态项变多后横向溢出或与下方提示重叠。
	_status = Label.new()
	_status.position = Vector2(24, 124 + pad)
	_status.size = Vector2(900, 64)
	_status.add_theme_font_size_override("font_size", 20)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_apply_readable_outline(_status)
	add_child(_status)

	# 受击提示：屏幕中部一条居中小字，1.2 秒后淡出
	_dmg_msg = Label.new()
	_dmg_msg.anchor_left = 0.0
	_dmg_msg.anchor_right = 1.0
	_dmg_msg.anchor_top = 0.0
	_dmg_msg.anchor_bottom = 0.0
	_dmg_msg.offset_left = 0.0
	_dmg_msg.offset_right = 0.0
	_dmg_msg.offset_top = 300.0 + pad
	_dmg_msg.offset_bottom = 340.0 + pad
	_dmg_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dmg_msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_dmg_msg.add_theme_font_size_override("font_size", 28)
	_dmg_msg.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_dmg_msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dmg_msg)

	_msg = Label.new()
	_msg.anchor_left = 0.5
	_msg.anchor_right = 0.5
	_msg.anchor_top = 0.5
	_msg.anchor_bottom = 0.5
	_msg.offset_left = -360.0
	_msg.offset_right = 360.0
	_msg.offset_top = -120.0
	_msg.offset_bottom = 120.0
	_msg.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_msg.grow_vertical = Control.GROW_DIRECTION_BOTH
	_msg.custom_minimum_size = Vector2(720, 0)
	_msg.add_theme_font_size_override("font_size", 32)
	# 结束遮罩底板：深紫半透明圆角，压暗背景让白字清晰、不与场景操作提示糊在一起。
	var over_box := StyleBoxFlat.new()
	over_box.bg_color = Color(0.12, 0.10, 0.18, 0.82)
	over_box.set_corner_radius_all(16)
	over_box.set_content_margin_all(24)
	_msg.add_theme_stylebox_override("normal", over_box)
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.visible = false
	add_child(_msg)

	# 技能 / 复活按钮：左下角纵向排列（不遮挡左上得分、生命与操作提示）。
	_fly_btn = Button.new()
	_fly_btn.text = "I to fly · 答对一题起飞"
	_fly_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_fly_btn.offset_left = 24.0
	_fly_btn.offset_top = -150.0
	_fly_btn.offset_right = 320.0
	_fly_btn.offset_bottom = -104.0
	_fly_btn.add_theme_font_size_override("font_size", 18)
	_fly_btn.pressed.connect(func(): GameManager.request_fly())
	add_child(_fly_btn)

	_revive_btn = Button.new()
	_revive_btn.text = "花 5000 分复活"
	_revive_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_revive_btn.offset_left = 24.0
	_revive_btn.offset_top = -96.0
	_revive_btn.offset_right = 320.0
	_revive_btn.offset_bottom = -50.0
	_revive_btn.add_theme_font_size_override("font_size", 18)
	_revive_btn.visible = false
	_revive_btn.pressed.connect(func(): GameManager.revive())
	add_child(_revive_btn)

	EventBus.score_changed.connect(_on_score)
	EventBus.health_changed.connect(_on_health)
	EventBus.best_changed.connect(_on_best)
	EventBus.game_over.connect(_on_over)
	EventBus.player_hit.connect(_on_player_hit)
	EventBus.player_damaged.connect(_on_player_damaged)
	EventBus.player_healed.connect(_on_player_healed)
	EventBus.player_blocked.connect(_on_player_blocked)
	EventBus.godmode_blocked.connect(_on_godmode_blocked)
	EventBus.bomb_detonated.connect(_on_bomb_detonated)
	EventBus.lucky_chest.connect(_on_lucky_chest)
	# 状态变化瞬间立即刷新状态栏（倒计时仍由 _process 每帧更新剩余时间）。
	EventBus.godmode_changed.connect(_on_godmode_changed)
	EventBus.slowtime_changed.connect(_on_slowtime_changed)
	EventBus.shield_charges_changed.connect(_on_shield_charges_changed)
	# 答题面板弹出时隐藏 HUD，避免信息压在羊皮纸面板上。
	EventBus.quiz_opened.connect(_on_quiz_opened)
	EventBus.gate_quiz_opened.connect(_on_quiz_opened)
	# 技能答题与其它答题一样隐藏 HUD（含技能按钮），quiz_closed 时统一恢复。
	EventBus.fly_quiz_opened.connect(_on_fly_quiz_opened)
	EventBus.quiz_closed.connect(_on_quiz_closed)
	EventBus.game_revived.connect(_on_revived)
	EventBus.fly_state_changed.connect(_on_fly_state_changed)
	EventBus.fly_charge_changed.connect(_on_fly_charge_changed)
	_on_score(GameManager.score)
	_on_health(GameManager.health)
	_update_status()
	# 注意：跑酷场景（main/Game.gd）沿用基线的默认白色文字，
	# 这里不再默认套用深色字主题 —— 写实风格的天空/跑道底色偏暗，白字才清晰。
	# 平台跳跃场景（明亮派对天空）由 main/PlatformGame.gd 主动调用 apply_platform_theme()。

## 答题面板打开：隐藏所有 HUD 控件（记录原可见性）。
## 注意：连续开题（宝箱后紧接闸门）会多次触发本函数，
## 只有第一次才记录可见性——否则第二次会把「已隐藏」状态记下来，
## 导致答题结束后 HUD 永久消失。
func _on_quiz_opened(_a: Variant = null, _b: Variant = null) -> void:
	if _hidden_by_quiz.size() > 0:
		# 已在隐藏状态中，保留最初的记录即可。
		return
	for c in get_children():
		if c is CanvasItem:
			_hidden_by_quiz[c] = (c as CanvasItem).visible
			(c as CanvasItem).visible = false

## 答题面板关闭：恢复 HUD 控件的原有可见性。
func _on_quiz_closed() -> void:
	for c in get_children():
		if c is CanvasItem and _hidden_by_quiz.has(c):
			(c as CanvasItem).visible = bool(_hidden_by_quiz[c])
	_hidden_by_quiz.clear()

func _on_score(s: int) -> void:
	_score.text = "得分: %d    最高: %d" % [s, GameManager.best_score]

func _on_health(h: int) -> void:
	_health.text = "生命: %d / %d" % [h, GameManager.max_health]
	var ratio := 0.0
	if GameManager.max_health > 0:
		ratio = clampf(float(h) / float(GameManager.max_health), 0.0, 1.0)
	_hp_fill.size = Vector2(156.0 * ratio, 10.0)
	_hp_fill.color = HealthBar.color_for_ratio(ratio)

## 撞到障碍：记录障碍名称，供受击提示组合文案。
func _on_player_hit(label: String, _damage: int) -> void:
	_last_hit_label = label

## 实际扣血：显示受击提示。障碍名称已由同帧先发出的 player_hit 写入。
func _on_player_damaged(amount: int) -> void:
	if amount <= 0:
		return
	_show_dmg_msg("撞上%s -%d" % [_last_hit_label, amount], Color(1.0, 0.45, 0.35))

## 护盾抵挡：显示金色提示。
func _on_player_blocked() -> void:
	_show_dmg_msg("护盾抵挡", Color(1.0, 0.85, 0.25))

## 无敌护罩抵挡：只给提示，不扣血、不闪红。
func _on_godmode_blocked() -> void:
	_show_dmg_msg("无敌护罩", Color(1.0, 0.65, 0.3))

## 爆裂符引爆：显示炸毁数量。
func _on_bomb_detonated(count: int) -> void:
	if count <= 0:
		return
	_show_dmg_msg("爆裂符炸毁 %d 个障碍" % count, Color(1.0, 0.5, 0.2))

## 幸运星生效：提示本次宝箱按史诗级结算。
func _on_lucky_chest() -> void:
	_show_dmg_msg("幸运星生效 · 史诗宝箱", Color(1.0, 0.85, 0.25))

## 无敌护罩开关：立即刷新状态栏。
func _on_godmode_changed(_active: bool) -> void:
	_update_status()

## 时间缓速开关：立即刷新状态栏。
func _on_slowtime_changed(_active: bool) -> void:
	_update_status()

## 护盾层数变化：立即刷新状态栏。
func _on_shield_charges_changed(_charges: int) -> void:
	_update_status()

## 显示受击提示并在其后淡出。
func _show_dmg_msg(txt: String, col: Color) -> void:
	if _dmg_msg == null:
		return
	if _dmg_tween != null and _dmg_tween.is_valid():
		_dmg_tween.kill()
	_dmg_msg.text = txt
	_dmg_msg.modulate = Color(col.r, col.g, col.b, 1.0)
	_dmg_tween = create_tween()
	_dmg_tween.tween_interval(0.9)
	_dmg_tween.tween_property(_dmg_msg, "modulate:a", 0.0, 0.3)

func _on_best(b: int) -> void:
	_score.text = "得分: %d    最高: %d" % [GameManager.score, b]

func _on_over() -> void:
	# 结束文案带上死亡原因（生命耗尽 / 坠落深渊），让玩家知道是怎么挂的。
	_msg.text = "游戏结束 · %s\n本局 %d 分   历史最高 %d 分\n按 R 重新开始 · 按 M 返回选图\n按 V 花 5000 分复活" % [
		GameManager.death_reason, GameManager.score, GameManager.best_score]
	_msg.visible = true
	_revive_btn.visible = true
	if GameManager.can_revive():
		_revive_btn.disabled = false
		_revive_btn.text = "花 5000 分复活"
	else:
		_revive_btn.disabled = true
		_revive_btn.text = "复活需 5000 分（当前 %d 分）" % GameManager.score

## 复活成功：隐藏复活按钮与结束遮罩，恢复技能按钮。
func _on_revived() -> void:
	_revive_btn.visible = false
	_msg.visible = false
	_fly_btn.visible = true

## 飞行状态：飞行中禁用技能按钮并显示剩余秒数，结束后恢复空闲文案。
func _on_fly_state_changed(active: bool, seconds_left: float) -> void:
	if active:
		_fly_btn.disabled = true
		_fly_btn.text = "飞行中 %.1fs" % seconds_left
	else:
		_fly_btn.disabled = false
		_fly_btn.text = _fly_idle_text()

## 累计成功次数变化：仅在非飞行时更新文案，避免覆盖「飞行中」倒计时。
func _on_fly_charge_changed(count: int) -> void:
	if GameManager.fly_time <= 0.0:
		_fly_btn.text = "I to fly · 已成功 %d 次" % count

## 技能按钮空闲文案：有成功记录时展示累计次数。
func _fly_idle_text() -> String:
	if GameManager.fly_charges > 0:
		return "I to fly · 已成功 %d 次" % GameManager.fly_charges
	return "I to fly · 答对一题起飞"

## 技能答题弹出：复用答题期隐藏逻辑（隐藏全部 HUD 含技能按钮），quiz_closed 统一恢复。
func _on_fly_quiz_opened(_question: QuestionData) -> void:
	_on_quiz_opened(_question)

func _process(d: float) -> void:
	# 回血提示倒计时：状态行每帧重建，用剩余时间驱动「显示一会儿再消失」。
	if _heal_note_time > 0.0:
		_heal_note_time = maxf(0.0, _heal_note_time - d)
	_update_status()

## 状态栏缓存：只有文案真的变化时才写 label，避免每帧重建字符串 + 触发 UI 重排。
var _status_cache: String = ""
## 回血提示（绿色加号道具）：状态行短暂显示「生命 +2」。
var _heal_note: String = ""
var _heal_note_time: float = 0.0

## 状态栏：回血提示 + 飞行剩余时间（两者可同时显示）。
func _update_status() -> void:
	var text: String = ""
	if _heal_note_time > 0.0:
		text = _heal_note
	if GameManager.fly_time > 0.0:
		if text != "":
			text += " · "
		text += "[飞行 %.1fs]" % GameManager.fly_time
	if text == _status_cache:
		return
	_status_cache = text
	_status.text = text

## 实际回血：状态行短暂显示「生命 +2」。
func _on_player_healed(amount: int) -> void:
	if amount <= 0:
		return
	_heal_note = "生命 +%d" % amount
	_heal_note_time = 1.6

## 覆盖操作提示文案（供平台跳跃等其它模式复用 HUD）。
func set_hint_text(t: String) -> void:
	if _hint != null:
		_hint.text = t

## 跑酷场景（左上角 HUD 文字）的可读性微调：保留基线的白色字体，
## 只加一层很淡的深色描边，保证白字在明亮天空（草原绿洲近白地平线、冰雪世界浅蓝天）
## 与暗色场景（熔岩 / 星际）上都读得清。平台跳跃场景会调用 apply_platform_theme()
## 覆盖成白描边，不受此影响。
func _apply_readable_outline(label: Label) -> void:
	if label == null:
		return
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.45))
	label.add_theme_constant_override("outline_size", 3)

## 平台跳跃场景专用文字主题（深色字 + 白描边，保证浅色天空上可读）。
## 仅由 main/PlatformGame.gd 调用（该场景是明亮派对天空，深色字更清楚）；
## 跑酷场景 main/Game.gd 不调用，保持基线的默认白色文字。
## 仅覆盖 _score/_health/_hint/_status，不影响 _msg、_dmg_msg 与两个按钮。
func apply_platform_theme() -> void:
	for l in [_score, _health, _hint, _status]:
		if l != null:
			l.add_theme_color_override("font_color", Color(0.20, 0.17, 0.24, 1.0))
			l.add_theme_color_override("font_outline_color", Color(1.0, 1.0, 1.0, 0.80))
			l.add_theme_constant_override("outline_size", 4)

## 标签栏高度变化（窗口缩放）：按新旧安全区差值平移顶部控件，保持既有的 720 基准间距不变。
func apply_safe_top(bar_h: float) -> void:
	var delta := bar_h - _safe_top
	if is_zero_approx(delta):
		return
	_safe_top = bar_h
	for l in [_score, _health, _hint, _status]:
		if l != null:
			(l as Label).position.y += delta
	if _hp_bar_back != null:
		_hp_bar_back.position.y += delta
	if _hp_fill != null:
		_hp_fill.position.y += delta
	if _dmg_msg != null:
		_dmg_msg.offset_top += delta
		_dmg_msg.offset_bottom += delta

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: InputEventKey = event as InputEventKey
	if GameManager.game_over:
		match key.keycode:
			KEY_R:
				# 重开本局 = 关掉当前游戏标签，用同一张地图新开一局（不再 reload 整个场景）。
				TabService.restart_game()
			KEY_M:
				# 返回选图 = 关闭游戏标签回到首页标签（已结束的局不会再弹放弃确认）。
				TabService.close_game()
			KEY_V:
				GameManager.revive()
	else:
		if key.keycode == KEY_F:
			GameManager.request_fly()
