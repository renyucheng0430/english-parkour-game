class_name QuizUI
extends CanvasLayer

## 答题面板：监听 EventBus.quiz_opened（宝箱）与 gate_quiz_opened（闸门）弹出，
## 支持选择题与填空题，提交后短暂展示对错，再回调 GameManager 结算。
##
## 视觉为低多边形游戏风：切角八边形深蓝紫外框 + 米白羊皮纸内衬 + 红色切角标题牌
## （QUIZ 答题 + 黄色五角星）+ 深蓝紫圆角选项条（浅青蓝描边）+ 答对黄色高亮与白色对勾。
## 所有视觉均由代码绘制，不引入任何外部贴图 / 字体资源。

## 面板外框尺寸。
const PANEL_SIZE := Vector2(720, 620)
## 内容区顶部预留（给骑在外框上的标题牌）。
const CONTENT_TOP_PAD: float = 58.0
## 内容区底部预留（给右下角金色宝箱装饰图标）。
const CONTENT_BOTTOM_PAD: float = 44.0
## 面板高度下限（内容最少时也不会太扁）。
const MIN_PANEL_HEIGHT: float = 420.0
## 面板高度上限（选项最多 + 长题干时也不至于超出屏幕）。
const MAX_PANEL_HEIGHT: float = 700.0

## 题干深蓝紫。
const TEXT_MAIN := Color(0.169, 0.176, 0.369)
## 副标题灰紫。
const TEXT_SUB := Color(0.44, 0.43, 0.58)
## 选项底色（深蓝紫）。
const OPTION_BG := Color(0.20, 0.21, 0.42, 0.98)
## 选项悬停底色。
const OPTION_HOVER_BG := Color(0.26, 0.28, 0.53, 1.0)
## 选项按下底色。
const OPTION_PRESSED_BG := Color(0.14, 0.15, 0.32, 1.0)
## 选项禁用底色（结算等待期）。
const OPTION_DISABLED_BG := Color(0.17, 0.18, 0.36, 1.0)
## 选项描边（浅青蓝）。
const OPTION_BORDER := Color(0.36, 0.80, 0.92)
## 选项悬停描边（更亮的青蓝）。
const OPTION_HOVER_BORDER := Color(0.55, 0.93, 1.0)
## 答对高亮底色（亮黄）。
const CORRECT_BG := Color(1.0, 0.84, 0.28)
## 答对高亮描边。
const CORRECT_BORDER := Color(1.0, 0.95, 0.65)
## 答对时的文字深蓝紫。
const CORRECT_TEXT := Color(0.15, 0.16, 0.33)
## 反馈正确色（绿）。
const FEEDBACK_OK := Color(0.13, 0.60, 0.24)
## 反馈错误色（红）。
const FEEDBACK_ERR := Color(0.80, 0.16, 0.16)
## 空输入提示色（琥珀）。
const FEEDBACK_WARN := Color(0.80, 0.53, 0.08)
## 词包速查表底色（深蓝紫半透明，与选项条同一色系但略深）。
const WORDPACK_BG := Color(0.15, 0.16, 0.34, 0.92)
## 词包速查表描边（浅青蓝，与选项描边一致）。
const WORDPACK_BORDER := Color(0.36, 0.80, 0.92)
## 词包速查表标题色（金黄醒目）。
const WORDPACK_TITLE := Color(1.0, 0.86, 0.30)
## 词包速查表要点文字色（浅白）。
const WORDPACK_TEXT := Color(0.93, 0.95, 1.0)

var _current_question: QuestionData = null
var _current_chest: Chest = null
var _current_gate: QuizGate = null
## 当前题目是否为「I to fly」技能题（决定结算走 resolve_fly_quiz）。
var _fly_mode: bool = false

## 词包速查表容器（答题时显示在题干下方）。
var _wordpack_box: VBoxContainer
## 当前展示的词包 id（空字符串 = 未展示）。
var _wordpack_id: String = ""

## 结算中标志：为 true 时忽略任何新的提交请求。
## 提交后有 1.3 秒的反馈等待，期间若被再次触发提交会重复调用
## resolve_quiz / resolve_gate，导致重复加分，故用此标志拦截。
var _submitting: bool = false

## 结算中的题目引用：用于识别「反馈等待期间是否已切换到新题」，
## 避免旧题的收尾流程误关闭/清空新题的状态。
var _settling_question: QuestionData = null

## 结算挂起：本页被标签切走时置 true，等待期结束后不立刻结算，改为存到 _pending_settle，
## 由游戏页切回来时（set_settle_deferred(false)）继续投递。
## 原因：SceneTreeTimer 不受 process_mode 影响，切走 1.3 秒后仍会触发；
## 若直接结算，玩家会在别的标签里被悄悄扣血/加分。
var _settle_deferred: bool = false
var _pending_settle: Callable = Callable()
var _pending_question: QuestionData = null

## 全屏半透明暗色遮罩，让面板从 3D 场景中凸显出来。
var _mask: ColorRect
## 面板外框（切角八边形 + 羊皮纸内衬）。
var _panel: QuizPanelFrame
## 顶部红色切角标题牌。
var _title: QuizTitleBar
## 内衬区内容容器（题干 / 副标题 / 选项 / 输入框 / 反馈 / 提交）。
var _content: VBoxContainer
var _prompt: Label
var _subtitle: Label
var _options: VBoxContainer
var _input: LineEdit
var _feedback: Label
var _submit: Button
## 选项文本 → 选项按钮；用于答对时把对应按钮改成黄色高亮。
var _option_buttons: Dictionary = {}
## 面板高度自适应协程是否正在运行（防重入）。
var _fit_pending: bool = false
## 是否有待测量的新内容。
var _fit_needed: bool = false
## 当前已应用的顶部安全区（标签栏高度）：面板垂直居中时整体下移其一半。
var _safe_top: float = 0.0

func _ready() -> void:
	_safe_top = TabService.safe_top()
	_build()
	EventBus.quiz_opened.connect(_on_opened)
	EventBus.gate_quiz_opened.connect(_on_gate_opened)
	EventBus.fly_quiz_opened.connect(_on_fly_opened)
	EventBus.quiz_closed.connect(_on_closed)
	# 词包速查表：道具激活时展示语法要点，答题结算消耗后清除。
	EventBus.wordpack_activated.connect(_on_wordpack_activated)
	EventBus.wordpack_consumed.connect(_on_wordpack_consumed)
	hide()

func _build() -> void:
	# 背景遮罩：全屏半透明暗蓝紫，让答题面板从 3D 场景中凸显。
	# alpha 0.62 —— 足够压暗背景，避免场景里的 HUD 文字与面板内容互相干扰。
	_mask = ColorRect.new()
	_mask.color = Color(0.07, 0.07, 0.16, 0.62)
	_mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 纯装饰，不吞掉点击（避免影响场景里其它 UI 的输入）。
	_mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mask)

	_panel = QuizPanelFrame.new()
	# 先定尺寸再设锚点：set_anchors_and_offsets_preset 按当前最小尺寸计算偏移，
	# 先设锚点会让面板以 0 尺寸定位，之后再撑大就会偏出屏幕中央。
	# 720x620 可容纳「5 个选项 + 题干 + 输入框 + 3 行反馈（含解析）」的最坏情况。
	_panel.custom_minimum_size = PANEL_SIZE
	_panel.anchor_left = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -PANEL_SIZE.x * 0.5
	_panel.offset_top = -PANEL_SIZE.y * 0.5 + _safe_half()
	_panel.offset_right = PANEL_SIZE.x * 0.5
	_panel.offset_bottom = PANEL_SIZE.y * 0.5 + _safe_half()
	_panel.resized.connect(_relayout)
	add_child(_panel)

	# 顶部标题牌：骑在外框上沿（切角横幅 + 右侧黄色五角星）。
	_title = QuizTitleBar.new()
	_panel.add_child(_title)

	# 内容区：内衬左右各留 40px 边距，顶部让给标题牌。
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 8)
	_panel.add_child(_content)

	_prompt = Label.new()
	_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_faux_bold(_prompt, TEXT_MAIN, 24)
	_content.add_child(_prompt)

	_subtitle = Label.new()
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_faux_bold(_subtitle, TEXT_SUB, 13)
	_content.add_child(_subtitle)

	# 词包速查表：答题时展示当前生效词包的语法要点（默认隐藏）。
	# 位置在题干之后、选项之前 —— 速查表出现在题干正下方、选项正上方。
	_wordpack_box = VBoxContainer.new()
	_wordpack_box.add_theme_constant_override("separation", 2)
	_wordpack_box.visible = false
	_content.add_child(_wordpack_box)

	_options = VBoxContainer.new()
	_options.add_theme_constant_override("separation", 8)
	_content.add_child(_options)

	_input = LineEdit.new()
	_input.placeholder_text = "请输入英文答案（不区分大小写）…"
	_input.add_theme_font_size_override("font_size", 20)
	_input.add_theme_color_override("font_color", TEXT_MAIN)
	_input.add_theme_color_override("font_placeholder_color", Color(0.55, 0.54, 0.68))
	_input.add_theme_color_override("caret_color", TEXT_MAIN)
	_input.add_theme_stylebox_override("normal", _input_style(Color(0.99, 0.98, 0.94), Color(0.42, 0.40, 0.62)))
	_input.add_theme_stylebox_override("focus", _input_style(Color(1.0, 1.0, 0.98), OPTION_HOVER_BORDER))
	_content.add_child(_input)

	_feedback = Label.new()
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 反馈区高度随内容变化：答题前为空（高度 0，不占位），有反馈时展开到能容纳
	# 「错误提示 + 正确答案 + 解析」三行（解析可能再折行）。
	_feedback.custom_minimum_size = Vector2(0, 0)
	_feedback.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_feedback.add_theme_font_size_override("font_size", 17)
	_feedback.add_theme_color_override("font_color", FEEDBACK_ERR)
	_content.add_child(_feedback)

	_submit = Button.new()
	_submit.text = "提交答案"
	_submit.custom_minimum_size = Vector2(0, 46)
	_submit.add_theme_font_size_override("font_size", 20)
	_submit.add_theme_color_override("font_color", Color(1.0, 0.97, 0.90))
	_submit.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	_submit.add_theme_color_override("font_pressed_color", Color(0.92, 0.88, 0.80))
	_submit.add_theme_color_override("font_disabled_color", Color(0.70, 0.70, 0.78))
	_submit.add_theme_color_override("font_outline_color", Color(1.0, 0.97, 0.90))
	_submit.add_theme_constant_override("outline_size", 2)
	_submit.add_theme_stylebox_override("normal", _submit_style(OPTION_BG, Color(0.96, 0.77, 0.26)))
	_submit.add_theme_stylebox_override("hover", _submit_style(OPTION_HOVER_BG, Color(1.0, 0.88, 0.45)))
	_submit.add_theme_stylebox_override("pressed", _submit_style(OPTION_PRESSED_BG, Color(0.80, 0.62, 0.20)))
	_submit.add_theme_stylebox_override("focus", _submit_style(OPTION_HOVER_BG, Color(1.0, 0.88, 0.45)))
	_submit.add_theme_stylebox_override("disabled", _submit_style(OPTION_DISABLED_BG, Color(0.45, 0.40, 0.30)))
	_submit.pressed.connect(_on_submit)
	_content.add_child(_submit)

	_relayout()

## 按外框内衬区域（inner_rect）摆放标题牌与内容区。
## 左右各留 40px 边距；右侧额外留 40px 给右下角的金色宝箱装饰图标。
func _relayout() -> void:
	if _panel == null or _content == null:
		return
	var pw: float = _panel.size.x
	var ph: float = _panel.size.y
	if pw < 100.0 or ph < 100.0:
		return
	var inner: Rect2 = _panel.inner_rect()
	# 标题牌：横向居中，骑在外框上沿。
	var title_w: float = 400.0
	_title.position = Vector2(inner.position.x + (inner.size.x - title_w) * 0.5, -10.0)
	_title.size = Vector2(title_w, 54)
	# 内容区：内衬内缩 40px；顶部让出标题牌高度，底部再让出宝箱装饰位。
	var left: float = inner.position.x + 40.0
	var right: float = inner.end.x - 80.0
	var top: float = inner.position.y + 58.0
	var bottom: float = inner.end.y - 44.0
	# 内容容器锚满面板，再用偏移量裁出内衬区。
	_content.anchor_left = 0.0
	_content.anchor_top = 0.0
	_content.anchor_right = 1.0
	_content.anchor_bottom = 1.0
	_content.offset_left = left
	_content.offset_right = right - pw
	_content.offset_top = top
	_content.offset_bottom = bottom - ph

## 依据内容实际高度调整面板尺寸，消除底部大片空白。
## 选项数量在题库中为 2~5 个，若面板高度固定，选项少时底部会空出一大块。
##
## 本函数含 await（协程）。为避免中断调用方（await 会让出控制权，
## 导致 _prepare 后续的可见性设置被跳过），对外只暴露 _request_fit()，
## 由本函数在最后统一执行。
func _request_fit() -> void:
	_fit_needed = true
	if _fit_pending:
		return
	_fit_pending = true
	# 等待一帧让容器完成布局测量。
	await get_tree().process_frame
	if not is_instance_valid(_panel) or not is_instance_valid(_content):
		_fit_pending = false
		return
	# 只在有新内容时测量，避免多余的重排。
	if _fit_needed:
		_fit_needed = false
		var content_h: float = _content.get_combined_minimum_size().y
		# 内衬上下留白 + 标题牌占位 + 底部宝箱装饰位。
		var needed: float = content_h + CONTENT_TOP_PAD + CONTENT_BOTTOM_PAD
		# 限制在合理区间，避免极端题目把面板撑得过高。
		needed = clampf(needed, MIN_PANEL_HEIGHT, MAX_PANEL_HEIGHT)
		var ph: float = _panel.size.y
		if absf(ph - needed) >= 1.0:
			_panel.custom_minimum_size = Vector2(PANEL_SIZE.x, needed)
			_panel.size = Vector2(PANEL_SIZE.x, needed)
			# 保持居中：锚点在中心，改高度后需同步偏移（并让出顶部标签栏的一半高度）。
			_panel.offset_top = -needed * 0.5 + _safe_half()
			_panel.offset_bottom = needed * 0.5 + _safe_half()
			_relayout()
	_fit_pending = false
	# 若期间又有新内容进来，再跑一轮。
	if _fit_needed:
		_request_fit()

## 生成选项按钮的圆角描边样式：深蓝紫底 + 浅青蓝描边，大圆角游戏风。
## [param border] 为描边色；左右对称的 content_margin 让文字仍然居中，
## 同时在右侧留出一条对勾槽位（白色对勾不会压住文字）。
func _option_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 56.0
	sb.content_margin_right = 56.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	return sb

## 答对时的选项样式：亮黄底 + 浅黄描边。
func _correct_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = CORRECT_BG
	sb.border_color = CORRECT_BORDER
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 56.0
	sb.content_margin_right = 56.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	return sb

## 输入框样式：羊皮纸底 + 深紫描边。
func _input_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb

## 提交按钮样式：深蓝紫底 + 金色描边。
func _submit_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb

## 伪粗体：同色描边让字形更厚实，无需引入任何外部字体资源。
func _style_faux_bold(ctrl: Control, color: Color, font_size: int) -> void:
	ctrl.add_theme_font_size_override("font_size", font_size)
	ctrl.add_theme_color_override("font_color", color)
	ctrl.add_theme_color_override("font_outline_color", color)
	ctrl.add_theme_constant_override("outline_size", 2)

## 宝箱等级名转中文，用于副标题显示。
func _rarity_cn(rarity: String) -> String:
	match rarity.strip_edges().to_lower():
		"rare":
			return "稀有"
		"epic":
			return "史诗"
		_:
			return "普通"

## 宝箱答题：标题带宝箱等级。
func _on_opened(question: QuestionData, chest: Chest) -> void:
	_current_question = question
	_current_chest = chest
	_current_gate = null
	_prompt.text = question.prompt
	_subtitle.text = "宝箱等级：%s" % _rarity_cn(chest.get_rarity_name())
	_prepare(question)

## 闸门答题：标题标明“答题闸门”。
func _on_gate_opened(question: QuestionData, gate: QuizGate) -> void:
	_current_question = question
	_current_gate = gate
	_current_chest = null
	_prompt.text = question.prompt
	_subtitle.text = "答题闸门"
	_prepare(question)

## 「I to fly」技能答题：与宝箱/闸门同源，但 chest / gate 置空、副标题提示起飞。
## 注意顺序：先 _prepare()（其开头会把 _fly_mode 重置为 false），再置 _fly_mode = true。
func _on_fly_opened(question: QuestionData) -> void:
	_current_question = question
	_current_chest = null
	_current_gate = null
	_prompt.text = question.prompt
	_subtitle.text = "I to fly · 答对起飞"
	_prepare(question)
	_fly_mode = true
	visible = true

## 根据题型构建选项/输入框。
func _prepare(question: QuestionData) -> void:
	# 准备新题：默认清除技能题标记（技能题在 _on_fly_opened 里于 _prepare 之后重新置回）。
	_fly_mode = false
	# 准备新题：解除结算锁，允许玩家在新题上作答。
	_submitting = false
	_set_feedback("", FEEDBACK_ERR)
	_input.text = ""
	# 立即清除旧选项：queue_free 是延迟销毁（帧末才真正移除），
	# 若不立即移除，旧按钮会与新按钮同时存在于树上，导致选项叠加、题目错乱。
	for c in _options.get_children():
		_options.remove_child(c)
		c.queue_free()
	_option_buttons.clear()
	# 词包速查表兜底：使用词包后立刻遇到下一道题时也能显示，不依赖信号时序。
	# 位置在清除旧选项之后、构建新选项之前 —— 速查表独立于选项容器，
	# 不会随选项一起被清掉。
	# 注意：这里只重建内容，不调用 _request_fit()（其内部含 await，会打断 _prepare
	# 后续的选项/输入框可见性设置）；面板高度由本函数末尾统一的 _request_fit() 负责。
	_refresh_wordpack_sheet()
	if question.type == QuestionData.Type.CHOICE:
		# 选择题：点选项即作答，输入框与提交按钮都隐藏（提交按钮在选择题下是摆设）。
		_input.visible = false
		_submit.visible = false
		for opt in question.options:
			var btn := _make_option_button(opt)
			_options.add_child(btn)
	else:
		# 填空题：需要输入框与提交按钮。
		_input.visible = true
		_submit.visible = true
	_set_enabled(true)
	show()
	# 面板高度随本次内容（题干行数 + 选项数量）自适应，消除底部空白。
	_request_fit()

## 词包速查表样式：深蓝紫半透明底 + 浅青蓝描边 + 大圆角游戏风。
## 与选项条同一色系（OPTION_BG / OPTION_BORDER），但不抢选项的视觉焦点。
func _wordpack_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = WORDPACK_BG
	sb.border_color = WORDPACK_BORDER
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb

## 展示词包速查表内容（标题 + 要点）。
## [param pack_id] 为词包 id，[param sheet] 为 WordPack.sheet() 返回的速查表字典。
func _show_wordpack_sheet(pack_id: String, sheet: Dictionary) -> void:
	_fill_wordpack_sheet(pack_id, sheet)
	# 容器出现后重新测量面板高度（_request_fit 是安全的对外入口，内部含 await）。
	_request_fit()

## 清除词包速查表（答题结算后调用）。
func _clear_wordpack_sheet() -> void:
	var had: bool = (_wordpack_id != "") or (_wordpack_box != null and _wordpack_box.get_child_count() > 0)
	_fill_wordpack_sheet("", {})
	# 容器消失后面板高度也要回落（原本没显示过就无需重排）。
	if had:
		_request_fit()

## 重建速查表容器的内容：先清空旧节点，再按 title / points 构建。
## 传入空的 pack_id 表示清空。调用方负责决定何时触发 _request_fit()。
func _fill_wordpack_sheet(pack_id: String, sheet: Dictionary) -> void:
	if _wordpack_box == null:
		return
	# 先清空旧节点：速查表内容随题目变化，不能残留上一题的要点。
	for c in _wordpack_box.get_children():
		_wordpack_box.remove_child(c)
		c.queue_free()
	_wordpack_id = pack_id
	if pack_id == "" or sheet.is_empty():
		_wordpack_box.visible = false
		return

	var title: String = str(sheet.get("title", ""))
	# WordPack.sheet() 的 points 为 Array[String]，赋给 Array 变量是安全的宽化。
	var points: Array = sheet.get("points", [])

	# 外层 PanelContainer：深色半透明底 + 浅青蓝描边 + 圆角，与面板整体配色协调。
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _wordpack_style())
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)

	if not title.is_empty():
		var title_label := Label.new()
		title_label.text = title
		title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# 标题用醒目金色加粗，与白色要点形成层级。
		_style_faux_bold(title_label, WORDPACK_TITLE, 17)
		box.add_child(title_label)

	for raw in points:
		var text: String = str(raw)
		if text.strip_edges().is_empty():
			continue
		var point_label := Label.new()
		point_label.text = "· " + text
		point_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		point_label.add_theme_font_size_override("font_size", 14)
		point_label.add_theme_color_override("font_color", WORDPACK_TEXT)
		box.add_child(point_label)

	_wordpack_box.add_child(panel)
	_wordpack_box.visible = true

## 词包激活：展示该语法类别的速查表。
func _on_wordpack_activated(pack_id: String, sheet: Dictionary) -> void:
	_show_wordpack_sheet(pack_id, sheet)

## 词包消耗：一次答题结束，清除速查表。
func _on_wordpack_consumed(_pack_id: String) -> void:
	_clear_wordpack_sheet()

## 按 GameManager 当前的生效词包同步速查表内容（_prepare 的兜底入口）。
## 有生效词包则展示其速查表，否则清空，确保面板内容与当前词包状态一致。
## 注意：本函数只重建内容，不调用 _request_fit()——调用方 _prepare 末尾已有统一的
## _request_fit()，避免在 _prepare 的执行流程中间引入 await 打断后续的可见性设置。
func _refresh_wordpack_sheet() -> void:
	var pid: String = GameManager.active_wordpack
	if pid == "":
		_fill_wordpack_sheet("", {})
		return
	var sheet: Dictionary = GameManager.active_wordpack_sheet()
	if sheet.is_empty():
		_fill_wordpack_sheet("", {})
		return
	_fill_wordpack_sheet(pid, sheet)

## 构建一个选项按钮（深蓝紫底 + 浅青蓝描边 + 白色粗体大字 + 右侧对勾标记）。
func _make_option_button(opt: String) -> Button:
	var btn := Button.new()
	btn.text = opt
	btn.custom_minimum_size = Vector2(0, 52)
	btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.add_theme_font_size_override("font_size", 22)
	btn.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.86, 0.90, 1.0))
	btn.add_theme_color_override("font_focus_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_disabled_color", Color(0.72, 0.75, 0.86))
	# 伪粗体：白色同色描边。
	btn.add_theme_color_override("font_outline_color", Color(0.96, 0.98, 1.0))
	btn.add_theme_constant_override("outline_size", 2)
	btn.add_theme_stylebox_override("normal", _option_style(OPTION_BG, OPTION_BORDER))
	btn.add_theme_stylebox_override("hover", _option_style(OPTION_HOVER_BG, OPTION_HOVER_BORDER))
	btn.add_theme_stylebox_override("pressed", _option_style(OPTION_PRESSED_BG, OPTION_HOVER_BORDER))
	btn.add_theme_stylebox_override("focus", _option_style(OPTION_HOVER_BG, OPTION_HOVER_BORDER))
	btn.add_theme_stylebox_override("disabled", _option_style(OPTION_DISABLED_BG, Color(0.40, 0.62, 0.72)))
	btn.pressed.connect(_on_option.bind(opt))
	# 右侧白色对勾：答对时才显示。
	var mark := CheckMark.new()
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.anchor_left = 1.0
	mark.anchor_right = 1.0
	mark.anchor_top = 0.5
	mark.anchor_bottom = 0.5
	mark.offset_left = -44.0
	mark.offset_right = -14.0
	mark.offset_top = -14.0
	mark.offset_bottom = 14.0
	mark.visible = false
	btn.add_child(mark)
	_option_buttons[opt] = btn
	return btn

func _on_option(opt: String) -> void:
	_submit_answer(opt)

func _on_submit() -> void:
	_submit_answer(_input.text.strip_edges())

## 提交答案并结算。[param given] 为玩家给出的答案文本。
func _submit_answer(given: String) -> void:
	if _current_question == null:
		return
	# 结算中：忽略重复提交，避免重复调用 resolve_quiz / resolve_gate 造成重复加分。
	if _submitting:
		return

	# 局快照：等待期间全局状态可能被新题覆盖，用快照保证结算对象正确。
	var question: QuestionData = _current_question
	var chest: Chest = _current_chest
	var gate: QuizGate = _current_gate
	var fly: bool = _fly_mode
	var text: String = given.strip_edges()

	if question.type == QuestionData.Type.FILL:
		# 填空题未输入内容：给出友好提示，不进入判定、不算答错。
		if text.is_empty():
			_set_feedback("⚠️ 请先输入答案再提交。", FEEDBACK_WARN)
			return
	else:
		# 选择题正常由选项按钮直接作答；此处兜底拦截空答案，
		# 避免任何路径下提交空字符串（必然判错）。
		if text.is_empty():
			return

	_submitting = true
	_settling_question = question
	_set_enabled(false)
	# 提交后速查表已无用：立即收起，为对错反馈与解析腾出面板高度。
	# 否则「4 个选项 + 5 条要点 + 3 行反馈解析」的内容高度约 682px，
	# 超出面板上限 700px 减去上下留白（102px）后的 598px，会让解析溢出羊皮纸底部。
	# 词包本身仍由 GameManager 在结算时统一消耗，这里只收起显示。
	_clear_wordpack_sheet()

	# 判定：填空题走归一化 + 词形宽容（大小写/首尾空格/末尾标点/词序/原形变形都容忍），
	# 并支持多答案（accepted_answers 汇总 answer + alt_answers）；
	# 选择题按选项文本精确比对（选项就是原文，不该放宽）。
	# strict_answer（背单词模式的单词题）只保留归一化相等，写错一个字母即判错。
	var is_fill: bool = question.type == QuestionData.Type.FILL
	var correct: bool = AnswerNormalizer.is_correct_any(text,
		AnswerNormalizer.accepted_answers(question), is_fill, question.strict_answer)
	# 学习统计的唯一记录点：覆盖宝箱 / 闸门 / I to fly 三条答题路径。
	# 空答案与重复提交已在上方提前 return，不会被记成一次作答。
	StudyTracker.note_answer(question, text, correct)
	# 视觉反馈：答对时把正确选项改成亮黄高亮并点亮对勾、标题牌星星短暂发光。
	_apply_answer_highlight(question, correct)
	if fly:
		# 技能题：反馈后交给 GameManager 结算（答对即起飞），跳过宝箱/闸门结算。
		if correct:
			_set_feedback("✅ 回答正确，起飞！", FEEDBACK_OK)
		else:
			_set_feedback("❌ 回答错误，未能起飞。\n正确答案：%s" % _accepted_text(question), FEEDBACK_ERR)
		await get_tree().create_timer(1.3).timeout
		_deliver_settle(question, correct, chest, gate, true)
	elif chest != null:
		# 宝箱：答对开箱得分，答错保持锁定
		_set_feedback(_feedback_text(question, correct, false, chest),
			FEEDBACK_OK if correct else FEEDBACK_ERR)
		await get_tree().create_timer(1.3).timeout
		_deliver_settle(question, correct, chest, gate, false)
	elif gate != null:
		# 闸门：答对开启+加分；答错扣 1 生命但仍开启放行
		_set_feedback(_feedback_text(question, correct, true, null),
			FEEDBACK_OK if correct else FEEDBACK_ERR)
		await get_tree().create_timer(1.3).timeout
		_deliver_settle(question, correct, chest, gate, false)
	else:
		# 既无宝箱也无闸门（异常兜底）：仅展示反馈后关闭。
		await get_tree().create_timer(1.3).timeout
		_deliver_settle(question, correct, chest, gate, false)

## 投递结算：正常情况立即结算并收尾；若本页已被标签切走（_settle_deferred），
## 则把结算挂起，等切回游戏标签时再继续（避免在其它标签里悄悄扣血/加分）。
func _deliver_settle(question: QuestionData, correct: bool, chest: Chest, gate: QuizGate,
		fly: bool) -> void:
	if _settle_deferred:
		_pending_settle = func() -> void:
			if fly:
				GameManager.resolve_fly_quiz(correct)
			elif chest != null:
				GameManager.resolve_quiz(correct, chest)
			elif gate != null:
				GameManager.resolve_gate(correct, gate)
		_pending_question = question
		return
	if fly:
		GameManager.resolve_fly_quiz(correct)
	elif chest != null:
		GameManager.resolve_quiz(correct, chest)
	elif gate != null:
		GameManager.resolve_gate(correct, gate)
	_finish_settle(question)

## 结算收尾：等待期间若已准备新题，不关闭新面板、不清空新题状态。
func _finish_settle(question: QuestionData) -> void:
	if _current_question == question:
		hide()
		_current_question = null
		_current_chest = null
		_current_gate = null
	_settling_question = null
	_submitting = false

## 由游戏页在标签切换时调用：true = 切走，结算等待期结束后先挂起；
## false = 切回，若有挂起的结算立刻继续投递（此前的 1.3 秒等待已经走完）。
func set_settle_deferred(deferred: bool) -> void:
	_settle_deferred = deferred
	if deferred:
		return
	if _pending_settle.is_valid():
		var settle: Callable = _pending_settle
		var question: QuestionData = _pending_question
		_pending_settle = Callable()
		_pending_question = null
		settle.call()
		_finish_settle(question)

## 顶部标签栏让出的一半高度（答题面板垂直居中时整体下移半个标签栏）。
func _safe_half() -> float:
	return _safe_top * 0.5

## 标签栏高度变化（窗口缩放）：按新旧安全区的半个差值平移面板，保持居中关系。
func apply_safe_top(bar_h: float) -> void:
	var delta := (bar_h - _safe_top) * 0.5
	if is_zero_approx(delta):
		return
	_safe_top = bar_h
	if _panel != null:
		_panel.offset_top += delta
		_panel.offset_bottom += delta

## 答对高亮：把正确选项换成亮黄样式 + 深色文字，并点亮右侧白色对勾；
## 同时让标题牌星星短暂放大发光。[param question] 当前题目，[param correct] 是否答对。
func _apply_answer_highlight(question: QuestionData, correct: bool) -> void:
	if not correct:
		return
	if question.type == QuestionData.Type.CHOICE:
		var btn: Button = _option_buttons.get(question.answer, null)
		if btn != null and is_instance_valid(btn):
			btn.add_theme_stylebox_override("normal", _correct_style())
			btn.add_theme_stylebox_override("hover", _correct_style())
			btn.add_theme_stylebox_override("pressed", _correct_style())
			btn.add_theme_stylebox_override("focus", _correct_style())
			btn.add_theme_stylebox_override("disabled", _correct_style())
			btn.add_theme_color_override("font_color", CORRECT_TEXT)
			btn.add_theme_color_override("font_hover_color", CORRECT_TEXT)
			btn.add_theme_color_override("font_pressed_color", CORRECT_TEXT)
			btn.add_theme_color_override("font_focus_color", CORRECT_TEXT)
			btn.add_theme_color_override("font_disabled_color", CORRECT_TEXT)
			btn.add_theme_color_override("font_outline_color", CORRECT_TEXT)
			for c in btn.get_children():
				if c is CheckMark:
					(c as CheckMark).visible = true
	if _title != null:
		_title.celebrate()

## 设置反馈文本与颜色，并同步反馈区高度。
## 反馈区高度随内容变化：空文本时高度归 0（不占位），有文本时展开到刚好容纳。
func _set_feedback(text: String, color: Color) -> void:
	if _feedback == null:
		return
	_feedback.text = text
	_feedback.add_theme_color_override("font_color", color)
	if text.is_empty():
		_feedback.custom_minimum_size = Vector2(0, 0)
		return
	# 估算所需行数：按可用宽度折行。
	var avail: float = maxf(_content.size.x - 8.0, 120.0)
	var line_h: float = 24.0
	var lines: int = 0
	for raw in text.split("\n"):
		lines += maxi(1, int(ceil(float(raw.length()) * 9.0 / avail)))
	_feedback.custom_minimum_size = Vector2(0, float(lines) * line_h + 8.0)
	# 反馈展开后面板需增高，避免反馈文字被挤出羊皮纸。
	# 注意：不能在这里直接调用 _fit_panel_to_content()——它含 await，
	# 会中断当前函数（_set_feedback ← _prepare）的执行，导致后续的
	# 选项/输入框可见性设置被跳过。改为置标志，由 _prepare 末尾统一触发。
	_fit_needed = true

## 生成答题反馈文本。
## [param question] 当前题目，[param correct] 是否答对，[param is_gate] 是否为闸门，
## [param chest] 宝箱来源（答对时用于预览奖励得分，闸门/异常路径传 null）。
## 答错时附带正确答案与解析；解析为空字符串时只显示前两行，不出现空的「解析：」行。
## 答对时只显示得分（游戏节奏紧凑，解析留给答错时学习）。
## 同时按对错设置反馈文字颜色（正确为绿，错误为红）。
func _feedback_text(question: QuestionData, correct: bool, is_gate: bool, chest: Chest) -> String:
	if correct:
		_feedback.add_theme_color_override("font_color", FEEDBACK_OK)
		if is_gate:
			return "✅ 回答正确！闸门开启，+80 分"
		# 用预览值（幸运星/得分加倍均已计入）显示，保证与实际结算一致。
		return "✅ 回答正确！获得 %d 分" % GameManager.preview_chest_reward(chest)

	_feedback.add_theme_color_override("font_color", FEEDBACK_ERR)
	var lines: PackedStringArray = []
	if is_gate:
		lines.append("❌ 回答错误，扣除 1 生命，闸门仍开启。")
	else:
		lines.append("❌ 回答错误，宝箱未能开启。")
	lines.append("正确答案：%s" % _accepted_text(question))
	var explanation: String = question.explanation.strip_edges()
	if not explanation.is_empty():
		lines.append("解析：%s" % explanation)
	return "\n".join(lines)

## 汇总一道题全部可接受答案的展示文本（answer + alt_answers，最多 4 个，用 " / " 连接）。
func _accepted_text(question: QuestionData) -> String:
	var accepted: Array[String] = AnswerNormalizer.accepted_answers(question)
	var parts: PackedStringArray = PackedStringArray()
	for i in range(mini(accepted.size(), 4)):
		parts.append(accepted[i])
	return " / ".join(parts)

func _set_enabled(enabled: bool) -> void:
	_submit.disabled = not enabled
	_input.editable = enabled
	for c in _options.get_children():
		if c is Button:
			(c as Button).disabled = not enabled

func _on_closed() -> void:
	# 结算期间若已准备新题（题目引用已变化），不隐藏新面板。
	if _settling_question != null and _current_question != _settling_question:
		return
	_fly_mode = false
	hide()
