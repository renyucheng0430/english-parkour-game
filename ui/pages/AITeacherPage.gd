extends Control

## AI 英语老师标签页：在标签壳层内独立打开，复用顶部标签容器（不是弹窗 / 全屏覆盖）。
## - 页面只隐藏不销毁：切到别的标签再切回来，历史会话与输入框内容都保留。
## - 网络全部走 autoload EnglishTeacherClient（鉴权 / 40s 超时 / 503 预热 / 串行队列 / 504 降参重试）。
## - 未配置 API Key 时自动降级：禁用输入并给出配置路径，点「重新读取配置」可热加载。

const UiStyle = preload("res://ui/UiStyle.gd")
const MenuFXScript = preload("res://ui/MenuFX.gd")

const ACCENT := Color(0.72, 0.56, 1.0)
const TEACHER_BG := Color(0.055, 0.082, 0.135, 0.96)
const USER_BG := Color(0.040, 0.215, 0.300, 0.95)
const WELCOME := "你好！我是小英老师，可以问我单词、语法，也可以让我点评你的学习～"

var _margin: MarginContainer
var _scroll: ScrollContainer
var _chat_box: VBoxContainer
var _input: LineEdit
var _send: Button
var _status: Label
var _service: Label
var _reload_btn: Button
var _new_chat_btn: Button

## 当前提问的任务 id；只处理与它匹配的信号（串行队列里可能还有别的调用方）。
var _job_id: int = -1
var _busy: bool = false
var _config_notice_shown: bool = false
## 页面正在销毁（_exit_tree 起）：回调一律不再碰界面。
var _closing: bool = false

func _ready() -> void:
	_build_background()
	_build_ui()
	EnglishTeacherClient.reply_ready.connect(_on_reply_ready)
	EnglishTeacherClient.request_failed.connect(_on_request_failed)
	EnglishTeacherClient.status_changed.connect(_on_status_changed)
	EnglishTeacherClient.health_updated.connect(_on_health_updated)
	EnglishTeacherClient.config_changed.connect(_on_config_changed)
	_append_notice(WELCOME)
	_refresh_config_state()
	if EnglishTeacherClient.is_configured():
		EnglishTeacherClient.probe_health()

## ── 界面构建 ──────────────────────────────────────────────────────

func _build_background() -> void:
	var fx := MenuFXScript.new()
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(fx)

func _build_ui() -> void:
	_margin = MarginContainer.new()
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_margin.add_theme_constant_override("margin_left", 60)
	_margin.add_theme_constant_override("margin_right", 60)
	_margin.add_theme_constant_override("margin_bottom", 20)
	_margin.add_theme_constant_override("margin_top", int(TabService.safe_top()) + 14)
	add_child(_margin)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(
		Color(0.055, 0.070, 0.115, 0.94), Color(0.48, 0.38, 0.82, 0.75), 2, 18, 18))
	_margin.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	root.add_child(_build_header())
	root.add_child(_build_rule())

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(_scroll)

	_chat_box = VBoxContainer.new()
	_chat_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_box.add_theme_constant_override("separation", 10)
	_scroll.add_child(_chat_box)

	root.add_child(_build_quick_actions())
	root.add_child(_build_input_row())

	_status = Label.new()
	_status.text = ""
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 0)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.add_theme_font_size_override("font_size", 14)
	_status.add_theme_color_override("font_color", Color(0.66, 0.76, 0.92))
	root.add_child(_status)

func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(44, 44)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Color(0.20, 0.13, 0.40, 0.98)
	badge_style.border_color = Color(0.72, 0.56, 1.0, 0.95)
	badge_style.set_border_width_all(2)
	badge_style.set_corner_radius_all(22)
	badge_style.shadow_color = Color(0.55, 0.40, 1.0, 0.55)
	badge_style.shadow_size = 12
	badge.add_theme_stylebox_override("panel", badge_style)
	row.add_child(badge)

	var badge_text := Label.new()
	badge_text.text = "AI"
	badge_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge_text.add_theme_font_size_override("font_size", 17)
	badge_text.add_theme_color_override("font_color", Color(0.94, 0.90, 1.0))
	badge.add_child(badge_text)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 1)
	title_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title_box)

	var title := Label.new()
	title.text = "AI 英语老师"
	title.add_theme_font_size_override("font_size", 25)
	title.add_theme_color_override("font_color", Color(0.93, 0.88, 1.0))
	title_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "english-teacher · 云端小英老师"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.66, 0.72, 0.90))
	title_box.add_child(subtitle)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	_service = Label.new()
	_service.text = "连接中…"
	_service.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_service.add_theme_font_size_override("font_size", 13)
	_service.add_theme_color_override("font_color", Color(0.72, 0.86, 0.96))
	row.add_child(_service)

	_reload_btn = Button.new()
	_reload_btn.text = "重新读取配置"
	_reload_btn.custom_minimum_size = Vector2(128, 34)
	_reload_btn.focus_mode = Control.FOCUS_NONE
	_reload_btn.visible = false
	_reload_btn.add_theme_font_size_override("font_size", 14)
	_reload_btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.62))
	_reload_btn.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.18, 0.13, 0.06, 0.92), Color(1.0, 0.82, 0.32, 0.72), Color(1.0, 0.70, 0.18, 0.22), 1, 9))
	_reload_btn.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.26, 0.19, 0.08, 0.98), Color(1.0, 0.90, 0.52, 0.95), Color(1.0, 0.78, 0.28, 0.40), 2, 9))
	_reload_btn.pressed.connect(_on_reload_config)
	row.add_child(_reload_btn)

	_new_chat_btn = Button.new()
	_new_chat_btn.text = "新对话"
	_new_chat_btn.custom_minimum_size = Vector2(92, 34)
	_new_chat_btn.focus_mode = Control.FOCUS_NONE
	_new_chat_btn.add_theme_font_size_override("font_size", 14)
	_new_chat_btn.add_theme_color_override("font_color", Color(0.86, 0.82, 1.0))
	_new_chat_btn.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.07, 0.09, 0.15, 0.90), Color(0.55, 0.45, 0.88, 0.60), Color(0.45, 0.32, 0.90, 0.18), 1, 9))
	_new_chat_btn.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.12, 0.10, 0.22, 0.96), Color(0.72, 0.60, 1.0, 0.95), Color(0.55, 0.40, 1.0, 0.38), 2, 9))
	_new_chat_btn.pressed.connect(_on_new_chat)
	row.add_child(_new_chat_btn)
	return row

func _build_rule() -> Control:
	var rule := TextureRect.new()
	rule.texture = UiStyle.gradient_texture([
		Color(0.45, 0.32, 0.90, 0.10), Color(0.55, 0.42, 1.0, 0.90),
		Color(0.36, 0.86, 1.0, 0.90), Color(0.36, 0.86, 1.0, 0.08)])
	rule.custom_minimum_size = Vector2(0, 2)
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rule

func _build_quick_actions() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_quick_button("点评我的学习", _on_comment_study))
	row.add_child(_quick_button("复习单词", _on_quick_words))
	row.add_child(_quick_button("检查英文句子", _on_focus_grammar))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	return row

func _quick_button(text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 32)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color(0.82, 0.80, 1.0))
	btn.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.07, 0.08, 0.14, 0.88), Color(0.48, 0.40, 0.80, 0.50), Color(0.40, 0.30, 0.85, 0.12), 1, 8))
	btn.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.11, 0.11, 0.20, 0.96), Color(0.68, 0.56, 1.0, 0.90), Color(0.50, 0.36, 1.0, 0.32), 2, 8))
	btn.pressed.connect(callback)
	return btn

func _build_input_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	_input = LineEdit.new()
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.custom_minimum_size = Vector2(0, 46)
	_input.placeholder_text = "输入你想问英语老师的内容…"
	_input.add_theme_font_size_override("font_size", 17)
	_input.add_theme_color_override("font_color", Color(0.94, 0.99, 1.0))
	_input.add_theme_color_override("caret_color", Color(0.70, 0.62, 1.0))
	_input.add_theme_stylebox_override("normal", UiStyle.panel_style(
		Color(0.020, 0.030, 0.060, 0.92), Color(0.38, 0.34, 0.66, 0.55), 1, 9, 9))
	_input.add_theme_stylebox_override("focus", UiStyle.neon_button_style(
		Color(0.030, 0.045, 0.085, 0.98), Color(0.68, 0.56, 1.0, 0.90), Color(0.50, 0.36, 1.0, 0.28), 1, 9))
	_input.text_submitted.connect(_on_submit)
	row.add_child(_input)

	_send = Button.new()
	_send.text = "发送"
	_send.custom_minimum_size = Vector2(110, 46)
	_send.focus_mode = Control.FOCUS_NONE
	_send.add_theme_font_size_override("font_size", 18)
	_send.add_theme_color_override("font_color", Color(0.94, 0.90, 1.0))
	_send.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.20, 0.13, 0.42, 0.96), Color(0.68, 0.55, 1.0, 0.85), Color(0.50, 0.35, 1.0, 0.42), 1, 9))
	_send.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.28, 0.19, 0.56, 1.0), Color(0.82, 0.72, 1.0, 1.0), Color(0.60, 0.44, 1.0, 0.60), 2, 9))
	_send.add_theme_stylebox_override("pressed", UiStyle.neon_button_style(
		Color(0.16, 0.10, 0.34, 1.0), Color(0.72, 0.60, 1.0, 1.0), Color(0.50, 0.35, 1.0, 0.40), 2, 9))
	_send.pressed.connect(func() -> void: _on_submit(""))
	row.add_child(_send)
	return row

## ── 发送与信号回调 ────────────────────────────────────────────────

func _on_submit(_entered: String = "") -> void:
	if _busy:
		_set_status("老师正在回答，请稍等一下…")
		return
	if not EnglishTeacherClient.is_configured():
		_refresh_config_state()
		return
	var text := _input.text.strip_edges()
	if text.is_empty():
		return
	_input.text = ""
	_send_question(text)

func _send_question(text: String) -> void:
	_append_bubble("user", text)
	_busy = true
	_send.disabled = true
	_input.editable = false
	_set_status("老师正在思考…")
	_job_id = EnglishTeacherClient.ask(text)

func _on_reply_ready(job_id: int, text: String, meta: Dictionary) -> void:
	if _closing or job_id != _job_id:
		return
	_busy = false
	_send.disabled = false
	_input.editable = true
	_set_status("")
	var note := ""
	if bool(meta.get("truncated", false)):
		note = "（回答被截断，可以继续追问）"
	_append_bubble("teacher", text, note)
	_input.grab_focus()

func _on_request_failed(job_id: int, message: String, _meta: Dictionary) -> void:
	if _closing or job_id != _job_id:
		return
	_busy = false
	_send.disabled = false
	_input.editable = true
	_set_status("")
	_append_bubble("teacher", message, "", true)
	if EnglishTeacherClient.is_configured():
		_input.grab_focus()

func _on_status_changed(job_id: int, text: String, _progress: Dictionary) -> void:
	if job_id != _job_id:
		return
	_set_status(text)

## 是否已经拿到过一次真实健康结果（用于区分「检测中」与「老师在线」）。
var _health_known: bool = false

func _on_health_updated(health: Dictionary) -> void:
	if health.is_empty():
		_health_known = false
		_service.text = "服务状态未知"
		_service.add_theme_color_override("font_color", Color(0.76, 0.68, 0.56))
		return
	var loaded := bool(health.get("loaded", false))
	_health_known = loaded
	if loaded:
		_service.text = "● 老师在线"
		_service.add_theme_color_override("font_color", Color(0.52, 0.96, 0.72))
		return
	var model: Dictionary = {}
	if typeof(health.get("model")) == TYPE_DICTIONARY:
		model = health["model"]
	var received := int(model.get("received_bytes", 0))
	var total := int(model.get("total_bytes", 0))
	var pct := -1
	if total > 0:
		pct = clampi(int(round(float(received) * 100.0 / float(total))), 0, 100)
	_service.text = "● 老师正在准备中…" if pct < 0 else "● 老师正在准备中… %d%%" % pct
	_service.add_theme_color_override("font_color", Color(1.0, 0.82, 0.42))

func _on_config_changed(configured: bool) -> void:
	_refresh_config_state()
	if configured:
		_append_notice("已读取 AI 老师密钥，可以开始提问了～")
		EnglishTeacherClient.probe_health()

func _on_reload_config() -> void:
	if EnglishTeacherClient.reload_config():
		_set_status("配置已更新")
	else:
		_set_status("仍未找到密钥，请检查环境变量或配置文件")

## ── 配置降级 ──────────────────────────────────────────────────────

func _refresh_config_state() -> void:
	var configured := EnglishTeacherClient.is_configured()
	_input.editable = configured and not _busy
	_send.disabled = not configured or _busy
	_reload_btn.visible = not configured
	if configured:
		# 配好 key 不等于在线：等 health_updated 回来再显示「老师在线」。
		if _health_known:
			_service.text = "● 老师在线"
			_service.add_theme_color_override("font_color", Color(0.52, 0.96, 0.72))
		else:
			_service.text = "● 检测中…"
			_service.add_theme_color_override("font_color", Color(0.72, 0.86, 0.96))
		if _status.text.begins_with("未配置"):
			_set_status("")
		return
	_service.text = "● 未配置密钥"
	_service.add_theme_color_override("font_color", Color(1.0, 0.66, 0.42))
	_set_status("缺少 API Key：设置环境变量 CHAT_API_KEY，或写入 user://ai_teacher.cfg 后点「重新读取配置」")
	if not _config_notice_shown:
		_config_notice_shown = true
		_append_notice(EnglishTeacherClient.missing_key_hint())

## ── 快捷动作 ──────────────────────────────────────────────────────

## 「老师点评」：把学习数据拼成一条提示词，真正走一次 AI 调用。
func _on_comment_study() -> void:
	if _busy:
		return
	var life: Dictionary = StudyTracker.lifetime_summary()
	var answered := int(life.get("answered", 0))
	var pct := int(round(float(life.get("accuracy", 0.0)) * 100.0))
	var wrong := int(life.get("distinct_wrong", 0))
	var weak: Array[Dictionary] = StudyTracker.weak_topics(3)
	var weak_text := "暂无"
	if not weak.is_empty():
		var names: Array[String] = []
		for row in weak:
			names.append(str(row.get("topic", "")))
		weak_text = "、".join(names)
	var prompt := "请用 2-3 句简单英语点评我的学习情况，并附一句中文鼓励。" + \
		"我的数据：累计作答 %d 题，正确率 %d%%，错题 %d 道，最薄弱的知识点：%s。" % [
			answered, pct, wrong, weak_text]
	_send_question(prompt)

func _on_quick_words() -> void:
	if _busy:
		return
	# 只问 2 个词：服务端 max_tokens 上限 160，问 5 个词必然被截断。
	_send_question("请用简单英语教我 2 个六年级常用单词，每个词给一个例句。")

func _on_focus_grammar() -> void:
	if _busy:
		return
	_input.placeholder_text = "把你想检查的英文句子发给我…"
	_input.grab_focus()

func _on_new_chat() -> void:
	# 先把 _job_id 清掉再 cancel：cancel 会同步触发 request_failed，
	# 否则会先冒出一条「已取消这次提问」气泡再被清空（可见闪烁）。
	var id := _job_id
	_job_id = -1
	if id >= 0:
		EnglishTeacherClient.cancel(id)
	_busy = false
	_send.disabled = not EnglishTeacherClient.is_configured()
	_input.editable = EnglishTeacherClient.is_configured()
	_input.text = ""
	_set_status("")
	for child in _chat_box.get_children():
		_chat_box.remove_child(child)
		child.queue_free()
	_append_notice(WELCOME)
	_refresh_config_state()

## ── 气泡渲染 ──────────────────────────────────────────────────────

func _append_notice(text: String) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(minf(_max_bubble_width() + 60.0, 820.0), 0)
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.74, 0.78, 0.92))
	row.add_child(label)
	_chat_box.add_child(row)
	_scroll_to(row)

func _append_bubble(role: String, text: String, note: String = "",
		is_error: bool = false) -> void:
	var is_user := role == "user"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	if not is_user:
		row.add_child(_avatar("AI", ACCENT))
	else:
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(spacer)

	var bubble := PanelContainer.new()
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_END if is_user else Control.SIZE_SHRINK_BEGIN
	var bg := USER_BG if is_user else TEACHER_BG
	var border := Color(0.45, 0.95, 1.0, 0.55) if is_user else Color(0.66, 0.54, 1.0, 0.50)
	if is_error:
		border = Color(1.0, 0.70, 0.38, 0.85)
	bubble.add_theme_stylebox_override("panel", UiStyle.panel_style(bg, border, 1, 12, 12))
	row.add_child(bubble)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	bubble.add_child(box)

	var name_label := Label.new()
	name_label.text = "我" if is_user else "小英老师"
	name_label.add_theme_font_size_override("font_size", 11)
	name_label.add_theme_color_override("font_color",
		Color(0.62, 0.90, 1.0) if is_user else Color(0.80, 0.72, 1.0))
	box.add_child(name_label)

	var body := Label.new()
	body.text = text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(_measure_width(text), 0)
	body.add_theme_font_size_override("font_size", 17)
	body.add_theme_color_override("font_color",
		Color(1.0, 0.92, 0.88) if is_error else Color(0.92, 0.96, 1.0))
	box.add_child(body)

	if not note.is_empty():
		var note_label := Label.new()
		note_label.text = note
		note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note_label.custom_minimum_size = Vector2(_measure_width(note), 0)
		note_label.add_theme_font_size_override("font_size", 12)
		note_label.add_theme_color_override("font_color", Color(0.72, 0.66, 0.88))
		box.add_child(note_label)

	if is_user:
		row.add_child(_avatar("我", Color(0.30, 0.82, 1.0)))
	else:
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(spacer)

	_chat_box.add_child(row)
	_scroll_to(row)

func _avatar(text: String, accent: Color) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(32, 32)
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(accent.r * 0.30, accent.g * 0.30, accent.b * 0.30, 0.98)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.90)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.96, 0.96, 1.0))
	panel.add_child(label)
	return panel

## 按最长一行估算气泡宽度：短句收窄，长句封顶后自动换行。
func _measure_width(text: String) -> float:
	var max_line := 0.0
	for line in text.split("\n"):
		var size := ThemeDB.fallback_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 17)
		max_line = maxf(max_line, size.x)
	return clampf(max_line + 18.0, 210.0, _max_bubble_width())

func _max_bubble_width() -> float:
	var width := 760.0
	if is_inside_tree():
		width = get_viewport_rect().size.x * 0.58
	return clampf(width, 320.0, 760.0)

func _scroll_to(control: Control) -> void:
	call_deferred("_ensure_visible", control)

func _ensure_visible(control: Control) -> void:
	if _scroll == null or not is_instance_valid(control):
		return
	_scroll.ensure_control_visible(control)

func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text

## ── 壳层回调 ──────────────────────────────────────────────────────

## 标签页被关闭时取消还在排队的提问，避免占用服务的串行队列。
## 先断信号再取消，避免 cancel() 触发的回调打到正在销毁的界面。
func _exit_tree() -> void:
	_closing = true
	if EnglishTeacherClient.reply_ready.is_connected(_on_reply_ready):
		EnglishTeacherClient.reply_ready.disconnect(_on_reply_ready)
	if EnglishTeacherClient.request_failed.is_connected(_on_request_failed):
		EnglishTeacherClient.request_failed.disconnect(_on_request_failed)
	if EnglishTeacherClient.status_changed.is_connected(_on_status_changed):
		EnglishTeacherClient.status_changed.disconnect(_on_status_changed)
	if EnglishTeacherClient.health_updated.is_connected(_on_health_updated):
		EnglishTeacherClient.health_updated.disconnect(_on_health_updated)
	if EnglishTeacherClient.config_changed.is_connected(_on_config_changed):
		EnglishTeacherClient.config_changed.disconnect(_on_config_changed)
	var id := _job_id
	_job_id = -1
	if id >= 0:
		EnglishTeacherClient.cancel(id)

func on_page_activate() -> void:
	_refresh_config_state()
	if EnglishTeacherClient.is_configured():
		EnglishTeacherClient.probe_health()
		if not _busy:
			_input.grab_focus()

func on_page_deactivate() -> void:
	if _input != null:
		_input.release_focus()

## Esc 交回壳层关闭标签（不拦截）。
func on_page_back() -> bool:
	return false

func on_metrics_changed(bar_h: float) -> void:
	if _margin != null:
		_margin.add_theme_constant_override("margin_top", int(bar_h) + 14)
