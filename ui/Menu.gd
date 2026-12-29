class_name Menu
extends Control

## 开局界面：先选择地图与单词包，再点击「开始游戏」进入游戏。
## 本场景现在是标签页壳层（ui/TabHost.tscn）里的「首页」标签，不再单独作为主场景：
## 开始游戏 / 背单词进地图都改为打开一个游戏标签（TabService.launch_game），
## 单词包与学习报告各自是独立标签页，不再用整窗覆盖的弹层。

## 网页版「蛋仔竞速联机」（3D 竞速，5 人快速匹配）。
const WEB_RACING_URL := "https://37l9f22wcz31n28yn2w.traesite.cn"
## 网页版「单词 PK」（答题对战，房间码联机）。
const WEB_PK_URL := "https://37kwfrcucalb0ofc4rd.traesite.cn"

## 统一 UI 样式（原 Menu 内部私有函数已抽到 UiStyle，供标签栏与各页面共用）。
const UiStyle = preload("res://ui/UiStyle.gd")

## 是否显示「AI 英语老师」入口（云端 HTTP 服务，见 autoloads/EnglishTeacherClient.gd）。
## 入口不再占用底部对话栏：点击后在标签容器里新开「AI 老师」标签页；
## 设为 false 时入口按钮不构建，其余玩法、地图、背单词模式完全一致。
const AI_TEACHER_ENABLED := true

var _selected: MapConfig
var _cards: Array = []   # 元素: {"map": MapConfig, "panel": PanelContainer, "wide": bool}

## 当前模式："quiz" 刷题模式（选图跑酷） / "vocab" 背单词模式。
## 两种模式在同一菜单场景内内联切换：只切换内容区的显示，不弹窗、不新开窗口。
var _mode: String = "quiz"
var _title_label: Label
## 标题整块（眉标 + 主标题 + 分隔线），背单词模式下整块隐藏。
var _title_box: VBoxContainer
## 标题背后的呼吸柔光。
var _halo: TextureRect
## 右上角状态条上的指示灯。
var _hud_dot: Label
## 刷题模式内容区（副标题 / 地图卡片 / 单词包 / 开始 / 提示）。
var _quiz_section: VBoxContainer
## 背单词模式内容区（卡片速记面板）。
var _vocab_section: Control
var _quiz_tab: Button
var _vocab_tab: Button
## AI 英语老师入口按钮（右上角悬浮胶囊）：点击打开「AI 老师」标签页。
var _ai_entry: Control
## 入口按钮副标题（配置了 key / 缺 key 时文案不同）。
var _ai_entry_sub: Label

## 当前选中的单词包 id（与 GameManager.selected_wordpack 同步）。
var _selected_pack: String = ""
## 开始栏里的「单词包」入口按钮（文案随选中包变化；点击打开「单词包」标签页）。
var _pack_btn: Button
## 学习报告入口按钮（点击打开「学习报告」标签页）。
var _report_btn: Button
## 左上角模式切换条 / 右上角状态条：窗口缩放或标签栏高度变化时需要下移，故留引用。
var _mode_bar: HBoxContainer
var _hud_bar: HBoxContainer

func _ready() -> void:
	var maps := Maps.all()
	# 单词包选择跨场景保留在 GameManager 上；没有有效选择时默认第一个包，
	# 保证「宝箱掉落 / 商城」始终有一个明确的道具归属。
	if WordPack.pack_by_id(GameManager.selected_wordpack).is_empty():
		if WordPack.PACKS.size() > 0:
			GameManager.selected_wordpack = str(WordPack.PACKS[0]["id"])
	_selected_pack = GameManager.selected_wordpack
	_build_ui(maps)
	# 默认选中第一张并高亮
	_select(maps[0], _cards[0]["panel"])
	_sync_pack_selection()

func _build_ui(maps: Array[MapConfig]) -> void:
	# 未来感动态背景：深空渐变 + 极光 + 透视数据网格 + 光点 + 扫描带（见 MenuFX.gd）。
	# 加载失败时退回纯色底，保证任何机器上都不会白屏。
	var fx_script: Script = load("res://ui/MenuFX.gd")
	if fx_script != null:
		var fx: Control = fx_script.new()
		fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(fx)
	else:
		var bg := ColorRect.new()
		bg.color = Color(0.04, 0.05, 0.09, 1.0)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(bg)

	# 标题背后的青色柔光，缓慢呼吸（未来感主光源）。
	var halo := TextureRect.new()
	halo.texture = _radial_texture(Color(0.34, 0.86, 1.0, 0.60), Color(0.56, 0.34, 1.0, 0.0))
	halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	halo.stretch_mode = TextureRect.STRETCH_SCALE
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	halo.anchor_left = 0.5
	halo.anchor_right = 0.5
	halo.offset_left = -420.0
	halo.offset_right = 420.0
	halo.offset_top = -80.0
	halo.offset_bottom = 200.0
	halo.modulate = Color(1.0, 1.0, 1.0, 0.55)
	add_child(halo)
	var pulse := create_tween()
	pulse.set_loops()
	pulse.set_trans(Tween.TRANS_SINE)
	pulse.tween_property(halo, "modulate:a", 0.92, 1.9)
	pulse.tween_property(halo, "modulate:a", 0.42, 1.9)

	# 右上角科技感状态条（云端 AI 老师在线 / 呼吸指示灯）。
	_build_hud()

	# 整体垂直居中容器：AI 老师改为独立标签页后，底部不再为对话栏留白。
	var root := VBoxContainer.new()
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 4)
	add_child(root)

	# 标题区：技术感眉标 + 霓虹主标题 + 渐变分隔线。
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 2)
	title_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	root.add_child(title_box)
	_title_box = title_box

	var kicker := Label.new()
	kicker.text = "A I  ·  L E A R N I N G   E N G I N E   V 2 . 0"
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kicker.add_theme_font_size_override("font_size", 13)
	kicker.add_theme_color_override("font_color", Color(0.42, 0.92, 1.0, 0.80))
	kicker.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	title_box.add_child(kicker)

	var title := Label.new()
	title.text = "英语刷题跑酷"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(0.95, 0.99, 1.0))
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.05, 0.12, 0.90))
	title.add_theme_constant_override("outline_size", 6)
	title.add_theme_color_override("font_shadow_color", Color(0.32, 0.86, 1.0, 0.60))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 0)
	title.add_theme_constant_override("shadow_outline_size", 16)
	title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	title_box.add_child(title)
	_title_label = title

	var rule := TextureRect.new()
	rule.texture = _gradient_texture([
		Color(0.0, 0.0, 0.0, 0.0), Color(0.36, 0.92, 1.0, 0.95),
		Color(0.90, 0.45, 1.0, 0.95), Color(0.0, 0.0, 0.0, 0.0)])
	rule.custom_minimum_size = Vector2(470, 3)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	title_box.add_child(rule)

	# 刷题模式内容区：与背单词模式互斥显示，由左上角模式切换条内联切换。
	_quiz_section = VBoxContainer.new()
	_quiz_section.add_theme_constant_override("separation", 5)
	root.add_child(_quiz_section)

	var sub := Label.new()
	sub.text = "选择赛道，点亮你的答题引擎"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 19)
	sub.add_theme_color_override("font_color", Color(0.72, 0.83, 0.96))
	sub.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_quiz_section.add_child(sub)

	# 地图卡片网格（2 列）：四张跑酷地图
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_quiz_section.add_child(grid)

	for m in maps:
		var card := _make_card(m)
		grid.add_child(card)

	# 单独一条：平台跳跃地图，整行宽卡片，与上方 2×2 跑酷网格明显区分。
	# 放进独立 HBoxContainer 并居中，避免与 GridContainer 的列布局冲突。
	var wide_row := HBoxContainer.new()
	wide_row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_quiz_section.add_child(wide_row)
	var platform_card := _make_card(Maps.platform(), true)
	wide_row.add_child(platform_card)

	# 开始行：左侧「单词包」入口（点开卡片列表 → 卡片详情），右侧开始游戏。
	# 用一行横排代替原来的单个按钮，避免新增卡片挤压已排满的纵向菜单。
	var action_row := HBoxContainer.new()
	action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	action_row.add_theme_constant_override("separation", 20)
	_quiz_section.add_child(action_row)

	# 单词包入口：文案显示当前包名，点击打开卡片列表。
	_pack_btn = Button.new()
	_pack_btn.custom_minimum_size = Vector2(330, 58)
	_pack_btn.add_theme_font_size_override("font_size", 20)
	_pack_btn.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
	_pack_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.78))
	_pack_btn.add_theme_stylebox_override("normal", _neon_button_style(
		Color(0.07, 0.09, 0.15, 0.88), Color(1.0, 0.82, 0.32, 0.60), Color(1.0, 0.70, 0.18, 0.20), 1, 10))
	_pack_btn.add_theme_stylebox_override("hover", _neon_button_style(
		Color(0.12, 0.13, 0.18, 0.95), Color(1.0, 0.90, 0.52, 0.95), Color(1.0, 0.78, 0.28, 0.35), 2, 10))
	_pack_btn.add_theme_stylebox_override("pressed", _neon_button_style(
		Color(0.16, 0.13, 0.08, 0.98), Color(1.0, 0.86, 0.42, 1.0), Color(1.0, 0.72, 0.20, 0.30), 2, 10))
	_pack_btn.pressed.connect(_on_pack_toggle)
	action_row.add_child(_pack_btn)

	# 学习报告入口：与选包 / 开始同一行，不额外占用纵向空间（点击打开学习报告标签页）。
	_report_btn = Button.new()
	_report_btn.text = "学习报告"
	_report_btn.custom_minimum_size = Vector2(126, 58)
	_report_btn.add_theme_font_size_override("font_size", 19)
	_report_btn.add_theme_color_override("font_color", Color(0.82, 0.94, 1.0))
	_report_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	_report_btn.add_theme_stylebox_override("normal", _neon_button_style(
		Color(0.06, 0.09, 0.15, 0.88), Color(0.35, 0.82, 1.0, 0.55), Color(0.30, 0.80, 1.0, 0.18), 1, 10))
	_report_btn.add_theme_stylebox_override("hover", _neon_button_style(
		Color(0.08, 0.16, 0.24, 0.95), Color(0.55, 0.92, 1.0, 0.95), Color(0.35, 0.85, 1.0, 0.35), 2, 10))
	_report_btn.add_theme_stylebox_override("pressed", _neon_button_style(
		Color(0.06, 0.18, 0.26, 0.98), Color(0.62, 0.96, 1.0, 1.0), Color(0.35, 0.85, 1.0, 0.30), 2, 10))
	_report_btn.pressed.connect(_on_report_toggle)
	action_row.add_child(_report_btn)

	# 开始按钮：整页最亮的青色霓虹块，作为唯一主行动点。
	var start := Button.new()
	start.text = "开始游戏  ▶"
	start.custom_minimum_size = Vector2(250, 58)
	start.add_theme_font_size_override("font_size", 26)
	start.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	start.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	start.add_theme_color_override("font_pressed_color", Color(0.88, 0.98, 1.0))
	start.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.45))
	start.add_theme_constant_override("shadow_offset_x", 0)
	start.add_theme_constant_override("shadow_offset_y", 2)
	start.add_theme_stylebox_override("normal", _neon_button_style(
		Color(0.02, 0.36, 0.56, 0.96), Color(0.55, 1.0, 1.0, 0.90), Color(0.22, 0.86, 1.0, 0.55), 2, 12))
	start.add_theme_stylebox_override("hover", _neon_button_style(
		Color(0.03, 0.50, 0.74, 1.0), Color(0.75, 1.0, 1.0, 1.0), Color(0.35, 0.95, 1.0, 0.70), 2, 12))
	start.add_theme_stylebox_override("pressed", _neon_button_style(
		Color(0.02, 0.28, 0.44, 1.0), Color(0.55, 1.0, 1.0, 1.0), Color(0.22, 0.86, 1.0, 0.45), 2, 12))
	start.pressed.connect(_on_start)
	action_row.add_child(start)

	# 联机玩法入口：与选图/开始同一行，不额外占用纵向空间。
	# 两个网页游戏均已部署公网，点击后用系统浏览器打开（Web 导出时新开标签页）。
	action_row.add_child(VSeparator.new())
	action_row.add_child(_make_web_button("新联机玩法", WEB_RACING_URL,
		PartyTheme.STRAWBERRY, Color(1.0, 0.80, 0.90), 170))
	action_row.add_child(_make_web_button("单词PK", WEB_PK_URL,
		PartyTheme.SKY, Color(0.74, 0.90, 1.0), 140))

	var tip := Label.new()
	tip.text = "提示：进入游戏后，推摇杆向上 / 按住 W·↑ 前进，松手即停；A/D 或 ←/→ 换道，空格跳跃。\n平台跳跃：WASD / 方向键全向移动 · 空格跳跃 · 掉下平台自动回到最近还原点"
	# 固定最小宽度，防止长提示被容器压成单字竖排；配合 autowrap 自动换行。
	tip.custom_minimum_size = Vector2(900, 0)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.add_theme_font_size_override("font_size", 14)
	tip.add_theme_color_override("font_color", Color(0.56, 0.68, 0.82))
	tip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quiz_section.add_child(tip)

	# 背单词模式内容区：与刷题模式同一个菜单场景内联切换（不弹窗）。
	# 用 load 取脚本而不是全局类名：新增脚本在未经过编辑器扫描的机器上
	# 可能还没进 global_script_class_cache，直接写类名会解析失败。
	var vocab_script: Script = load("res://ui/VocabMode.gd")
	_vocab_section = vocab_script.new()
	_vocab_section.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_vocab_section.visible = false
	_vocab_section.connect("quiz_mode_requested", _on_mode_switch.bind("quiz"))
	root.add_child(_vocab_section)
	# 背单词模式也能进地图：把地图清单交给面板（只传 {id, name}），
	# 玩家在设置页选好地图后点「用单词题进入地图」，题目改为来自所选单元的词表。
	var vocab_maps: Array[Dictionary] = []
	for m in Maps.all():
		vocab_maps.append({"id": m.id, "name": m.name})
	var platform_map: MapConfig = Maps.platform()
	vocab_maps.append({"id": platform_map.id, "name": platform_map.name})
	_vocab_section.call("set_maps", vocab_maps)
	_vocab_section.connect("play_map_requested", _on_vocab_play)

	# AI 英语老师入口：右上角悬浮胶囊，点击在标签容器内新开「AI 老师」标签页。
	if AI_TEACHER_ENABLED:
		_build_ai_entry()

	# 模式切换条：叠在页面左上角，两种模式都可见。
	_build_mode_switch()

## ── 模式切换：刷题模式 / 背单词模式（内联，不弹窗）──────────────────

## 左上角模式切换条：两个页签，当前模式高亮；点击另一页签只切换内容区显示。
## 纵向位置让出顶部标签栏（TabService.safe_top()），避免被页签压住。
func _build_mode_switch() -> void:
	var bar := HBoxContainer.new()
	var top := TabService.safe_top() + 12.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 16.0
	bar.offset_top = top
	bar.offset_right = 340.0
	bar.offset_bottom = top + 42.0
	bar.add_theme_constant_override("separation", 10)
	add_child(bar)
	_mode_bar = bar

	_quiz_tab = _make_mode_tab("刷题模式", "quiz")
	_vocab_tab = _make_mode_tab("背单词模式", "vocab")
	bar.add_child(_quiz_tab)
	bar.add_child(_vocab_tab)
	_sync_mode_tabs()

func _make_mode_tab(text: String, mode: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(152, 42)
	btn.add_theme_font_size_override("font_size", 18)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(_on_mode_switch.bind(mode))
	return btn

## 切换模式：只切换内容区显示，保留各自界面状态（牌组/进度不丢）。
func _on_mode_switch(mode: String) -> void:
	if mode == _mode:
		return
	_mode = mode
	_quiz_section.visible = _mode == "quiz"
	_vocab_section.visible = _mode == "vocab"
	if _title_box != null:
		_title_box.visible = _mode == "quiz"
	if _title_label != null:
		_title_label.visible = _mode == "quiz"
	# 标题背后的柔光只在刷题模式显示，否则背单词模式顶部会剩一团孤立亮斑。
	if _halo != null:
		_halo.visible = _mode == "quiz"
	_sync_mode_tabs()

## 刷新两个页签的高亮：当前模式青色霓虹，另一模式玻璃暗底。
func _sync_mode_tabs() -> void:
	_style_mode_tab(_quiz_tab, _mode == "quiz")
	_style_mode_tab(_vocab_tab, _mode == "vocab")

func _style_mode_tab(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		btn.add_theme_color_override("font_color", Color(0.80, 1.0, 1.0))
		btn.add_theme_stylebox_override("normal", _neon_button_style(
			Color(0.02, 0.22, 0.30, 0.95), Color(0.45, 0.98, 1.0, 0.95), Color(0.25, 0.88, 1.0, 0.40), 2, 10))
		btn.add_theme_stylebox_override("hover", _neon_button_style(
			Color(0.03, 0.30, 0.40, 1.0), Color(0.65, 1.0, 1.0, 1.0), Color(0.30, 0.92, 1.0, 0.55), 2, 10))
	else:
		btn.add_theme_color_override("font_color", Color(0.74, 0.86, 0.96))
		btn.add_theme_stylebox_override("normal", _neon_button_style(
			Color(0.05, 0.07, 0.12, 0.86), Color(0.28, 0.55, 0.72, 0.55), Color(0.0, 0.0, 0.0, 0.0), 1, 10))
		btn.add_theme_stylebox_override("hover", _neon_button_style(
			Color(0.08, 0.14, 0.22, 0.95), Color(0.50, 0.88, 1.0, 0.85), Color(0.30, 0.80, 1.0, 0.22), 2, 10))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.92, 0.98, 1.0))

## ── AI 英语老师：右上角入口按钮 ────────────────────────────────────

## 精致胶囊入口：不再占用底部对话栏，点击后在标签容器里新开「AI 老师」标签页。
## 固定在右上角状态条下方（锚点随窗口缩放），1280×720 与 1440p 都不会压住地图卡片。
func _build_ai_entry() -> void:
	var btn := Button.new()
	btn.name = "AITeacherEntry"
	btn.anchor_left = 1.0
	btn.anchor_right = 1.0
	btn.offset_left = -242.0
	btn.offset_right = -22.0
	btn.offset_top = TabService.safe_top() + 56.0
	btn.offset_bottom = TabService.safe_top() + 112.0
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = "打开 AI 英语老师标签页（Ctrl+4）"
	btn.add_theme_stylebox_override("normal", _neon_button_style(
		Color(0.075, 0.060, 0.145, 0.92), Color(0.62, 0.48, 1.0, 0.62), Color(0.45, 0.30, 1.0, 0.22), 1, 14))
	btn.add_theme_stylebox_override("hover", _neon_button_style(
		Color(0.12, 0.09, 0.24, 0.98), Color(0.78, 0.66, 1.0, 0.98), Color(0.55, 0.38, 1.0, 0.45), 2, 14))
	btn.add_theme_stylebox_override("pressed", _neon_button_style(
		Color(0.16, 0.11, 0.30, 1.0), Color(0.86, 0.76, 1.0, 1.0), Color(0.55, 0.38, 1.0, 0.35), 2, 14))
	btn.pressed.connect(_on_ai_entry_pressed)
	add_child(btn)
	_ai_entry = btn

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12.0
	row.offset_right = -12.0
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(34, 34)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Color(0.20, 0.13, 0.40, 0.98)
	badge_style.border_color = Color(0.72, 0.56, 1.0, 0.95)
	badge_style.set_border_width_all(1)
	badge_style.set_corner_radius_all(17)
	badge_style.shadow_color = Color(0.55, 0.40, 1.0, 0.50)
	badge_style.shadow_size = 8
	badge.add_theme_stylebox_override("panel", badge_style)
	row.add_child(badge)

	var badge_text := Label.new()
	badge_text.text = "AI"
	badge_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge_text.add_theme_font_size_override("font_size", 13)
	badge_text.add_theme_color_override("font_color", Color(0.94, 0.90, 1.0))
	badge.add_child(badge_text)

	var text_box := VBoxContainer.new()
	text_box.add_theme_constant_override("separation", 0)
	text_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text_box)

	var title := Label.new()
	title.text = "AI 英语老师"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(0.93, 0.89, 1.0))
	title.add_theme_color_override("font_shadow_color", Color(0.48, 0.32, 1.0, 0.55))
	title.add_theme_constant_override("shadow_outline_size", 6)
	text_box.add_child(title)

	_ai_entry_sub = Label.new()
	_ai_entry_sub.text = "点击提问 · 老师在线"
	_ai_entry_sub.add_theme_font_size_override("font_size", 11)
	_ai_entry_sub.add_theme_color_override("font_color", Color(0.68, 0.72, 0.92))
	text_box.add_child(_ai_entry_sub)
	_sync_ai_entry()

## 入口按钮副标题随 key 配置状态变化（缺 key 时提示点击查看，不隐藏入口）。
func _sync_ai_entry() -> void:
	if _ai_entry_sub == null:
		return
	if EnglishTeacherClient.is_configured():
		_ai_entry_sub.text = "点击提问 · 老师在线"
		_ai_entry_sub.add_theme_color_override("font_color", Color(0.68, 0.72, 0.92))
	else:
		_ai_entry_sub.text = "缺少 API Key · 点击查看"
		_ai_entry_sub.add_theme_color_override("font_color", Color(1.0, 0.74, 0.46))

func _on_ai_entry_pressed() -> void:
	TabService.open_ai_teacher()

## 入口按钮跟随标签栏高度下移（窗口缩放时避免压住状态条）。
func _layout_ai_entry(bar_h: float) -> void:
	if _ai_entry == null:
		return
	_ai_entry.offset_top = bar_h + 56.0
	_ai_entry.offset_bottom = bar_h + 112.0

## ── 单词包：弹层、卡片与详情 ─────────────────────────────────────────

## 霓虹按钮样式：在 UiStyle.panel_style 之上加外发光（shadow）与内边距，
## 用于开始按钮、页签、入口按钮等所有需要「发光」的控件。
func _neon_button_style(bg: Color, border: Color, glow: Color, width: int, radius: int) -> StyleBoxFlat:
	return UiStyle.neon_button_style(bg, border, glow, width, radius)

## 水平渐变贴图（用于标题分隔线、卡片霓虹顶条、AI 面板顶边）。
func _gradient_texture(colors: Array) -> GradientTexture2D:
	return UiStyle.gradient_texture(colors)

## 径向柔光贴图（标题背后的呼吸光晕）。
func _radial_texture(inner: Color, outer: Color) -> GradientTexture2D:
	return UiStyle.radial_texture(inner, outer)

## 右上角 HUD：呼吸指示灯 + 引擎状态文字，纯装饰、不接收鼠标。
## 纵向位置同样让出顶部标签栏。
func _build_hud() -> void:
	var hud := HBoxContainer.new()
	var top := TabService.safe_top() + 18.0
	hud.anchor_left = 1.0
	hud.anchor_right = 1.0
	hud.offset_left = -478.0
	hud.offset_right = -22.0
	hud.offset_top = top
	hud.offset_bottom = top + 26.0
	hud.alignment = BoxContainer.ALIGNMENT_END
	hud.add_theme_constant_override("separation", 8)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)
	_hud_bar = hud

	var dot := Label.new()
	dot.text = "●"
	dot.add_theme_font_size_override("font_size", 14)
	dot.add_theme_color_override("font_color", Color(0.45, 1.0, 0.68))
	hud.add_child(dot)
	_hud_dot = dot
	var blink := create_tween()
	blink.set_loops()
	blink.tween_property(dot, "modulate:a", 0.18, 0.9)
	blink.tween_property(dot, "modulate:a", 1.0, 0.9)

	var txt := Label.new()
	var hud_text := "SYSTEM ONLINE   ·   纯本地离线版   ·   1280 × 720"
	if AI_TEACHER_ENABLED:
		hud_text = "SYSTEM ONLINE   ·   CLOUD AI TEACHER   ·   1280 × 720"
	txt.text = hud_text
	txt.add_theme_font_size_override("font_size", 14)
	txt.add_theme_color_override("font_color", Color(0.42, 0.88, 1.0, 0.72))
	hud.add_child(txt)

## 联机玩法按钮：玻璃暗底 + 糖果色霓虹描边，与选图/开始按钮同高，hover 时描边与外发光同时变亮。
func _make_web_button(text: String, url: String, accent: Color, font_color: Color,
		width: float) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(width, 58)
	btn.add_theme_font_size_override("font_size", 19)
	btn.add_theme_color_override("font_color", font_color)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.tooltip_text = "在浏览器中打开：%s" % url
	btn.add_theme_stylebox_override("normal", _neon_button_style(
		Color(0.06, 0.08, 0.14, 0.88), Color(accent.r, accent.g, accent.b, 0.60),
		Color(accent.r, accent.g, accent.b, 0.18), 1, 10))
	btn.add_theme_stylebox_override("hover", _neon_button_style(
		Color(0.10, 0.12, 0.19, 0.95), accent.lightened(0.30),
		Color(accent.r, accent.g, accent.b, 0.40), 2, 10))
	btn.add_theme_stylebox_override("pressed", _neon_button_style(
		Color(0.14, 0.10, 0.16, 0.98), accent.lightened(0.15),
		Color(accent.r, accent.g, accent.b, 0.30), 2, 10))
	btn.pressed.connect(_open_web.bind(url))
	return btn

## 打开已部署的网页游戏：桌面端用系统浏览器，Web 导出时新开标签页。
func _open_web(url: String) -> void:
	if OS.has_feature("web"):
		if Engine.has_singleton("JavaScriptBridge"):
			var js := Engine.get_singleton("JavaScriptBridge")
			js.call("eval", "window.open('%s', '_blank')" % url, true)
		return
	var err := OS.shell_open(url)
	if err != OK:
		push_warning("打开浏览器失败（错误码 %d）：%s" % [err, url])

## 刷新入口按钮文案（卡片高亮在「单词包」标签页内维护）。
func _sync_pack_selection() -> void:
	var pack := WordPack.pack_by_id(_selected_pack)
	if _pack_btn != null:
		_pack_btn.text = "单词包：%s" % str(pack.get("name", "未选择"))

## 单词包入口按钮：打开（或切到）「单词包」标签页。
func _on_pack_toggle() -> void:
	TabService.open_wordpack()

## 学习报告入口按钮：打开（或切到）「学习报告」标签页。
func _on_report_toggle() -> void:
	TabService.open_report()

## ── 首页作为标签页时的壳层回调 ──────────────────────────────────

## 切回首页：词包可能在「单词包」标签里被改过，重新同步入口文案。
func on_page_activate() -> void:
	_selected_pack = GameManager.selected_wordpack
	_sync_pack_selection()
	_sync_ai_entry()

## 首页的 Esc 不做任何事（不关标签）。
func on_page_back() -> bool:
	return false

## 标签栏高度变化（窗口缩放）：模式条、右上状态条与 AI 入口同步下移。
func on_metrics_changed(bar_h: float) -> void:
	if _mode_bar != null:
		_mode_bar.offset_top = bar_h + 12.0
		_mode_bar.offset_bottom = bar_h + 54.0
	if _hud_bar != null:
		_hud_bar.offset_top = bar_h + 18.0
		_hud_bar.offset_bottom = bar_h + 44.0
	_layout_ai_entry(bar_h)

## 构建单张地图卡片（PanelContainer + 内部信息 + 点击选择）。
## 视觉：玻璃暗底 + 赛道霓虹描边 + 外发光，顶条是渐变光带（不再是纯色块）。
## wide=true 时为「单独一条」的平台跳跃宽卡片：668×84、左侧发光圆点、模式副标题。
func _make_card(m: MapConfig, wide: bool = false) -> PanelContainer:
	var accent: Color = PartyTheme.STRAWBERRY if wide else m.accent
	var tag_lb: Label = null
	var p := PanelContainer.new()
	if wide:
		p.custom_minimum_size = Vector2(668, 80)
	else:
		p.custom_minimum_size = Vector2(320, 96)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.075, 0.045, 0.125, 0.90) if wide else Color(0.040, 0.058, 0.105, 0.86)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.62)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.18)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 3)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	p.add_theme_stylebox_override("panel", sb)

	if wide:
		# 左：一枚发光糖果圆点；右：名称 + 状态 + 角标。
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 16)
		p.add_child(hb)

		var dot := PanelContainer.new()
		dot.custom_minimum_size = Vector2(44, 44)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dsb := StyleBoxFlat.new()
		dsb.bg_color = accent
		dsb.set_corner_radius_all(22)
		dsb.border_color = Color(1.0, 1.0, 1.0, 0.75)
		dsb.set_border_width_all(2)
		dsb.shadow_color = Color(accent.r, accent.g, accent.b, 0.60)
		dsb.shadow_size = 12
		dot.add_theme_stylebox_override("panel", dsb)
		hb.add_child(dot)

		var wb := VBoxContainer.new()
		wb.add_theme_constant_override("separation", 2)
		wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(wb)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 12)
		wb.add_child(top)

		var wnm := Label.new()
		wnm.text = m.name
		wnm.add_theme_font_size_override("font_size", 30)
		wnm.add_theme_color_override("font_color", Color(0.97, 1.0, 1.0))
		wnm.add_theme_color_override("font_shadow_color", Color(accent.r, accent.g, accent.b, 0.55))
		wnm.add_theme_constant_override("shadow_offset_x", 0)
		wnm.add_theme_constant_override("shadow_offset_y", 0)
		wnm.add_theme_constant_override("shadow_outline_size", 8)
		top.add_child(wnm)

		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(spacer)

		var wbadge := Label.new()
		wbadge.text = "独立模式 · 派对糖果风"
		wbadge.add_theme_font_size_override("font_size", 15)
		wbadge.add_theme_color_override("font_color", Color(accent.r, accent.g, accent.b, 0.95))
		top.add_child(wbadge)

		var wsub := Label.new()
		if m.mode == "platform":
			wsub.text = "自由移动 · 跳平台 · 闸门即还原点  ·  难度 %s" % m.difficulty
		else:
			wsub.text = "难度 %s  ·  场景 %s" % [m.difficulty, m.scene_path]
		wsub.add_theme_font_size_override("font_size", 15)
		wsub.add_theme_color_override("font_color", Color(0.66, 0.78, 0.92))
		wb.add_child(wsub)
	else:
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 4)
		p.add_child(vb)

		# 顶部渐变霓虹光带（赛道主题色 → 提亮色）
		var sw := TextureRect.new()
		sw.texture = _gradient_texture([
			Color(accent.r, accent.g, accent.b, 0.10), accent,
			Color(minf(accent.r + 0.45, 1.0), minf(accent.g + 0.35, 1.0), minf(accent.b + 0.30, 1.0), 0.95)])
		sw.custom_minimum_size = Vector2(0, 4)
		sw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sw.stretch_mode = TextureRect.STRETCH_SCALE
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(sw)

		# 文字块在光带下方垂直居中，卡片不会被顶部对齐拉出大片空白。
		var text_box := VBoxContainer.new()
		text_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		text_box.alignment = BoxContainer.ALIGNMENT_CENTER
		text_box.add_theme_constant_override("separation", 2)
		vb.add_child(text_box)

		var nm := Label.new()
		nm.text = m.name
		nm.add_theme_font_size_override("font_size", 27)
		nm.add_theme_color_override("font_color", Color(0.97, 1.0, 1.0))
		nm.add_theme_color_override("font_shadow_color", Color(accent.r, accent.g, accent.b, 0.50))
		nm.add_theme_constant_override("shadow_offset_x", 0)
		nm.add_theme_constant_override("shadow_offset_y", 0)
		nm.add_theme_constant_override("shadow_outline_size", 8)
		text_box.add_child(nm)

		var dif_row := HBoxContainer.new()
		dif_row.add_theme_constant_override("separation", 8)
		text_box.add_child(dif_row)

		var df := Label.new()
		df.text = "难度 · " + m.difficulty
		df.add_theme_font_size_override("font_size", 16)
		df.add_theme_color_override("font_color", Color(0.60, 0.72, 0.86))
		dif_row.add_child(df)

		var dsp := Control.new()
		dsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dsp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dif_row.add_child(dsp)

		var ready_lb := Label.new()
		ready_lb.text = "READY ▸"
		ready_lb.add_theme_font_size_override("font_size", 13)
		ready_lb.add_theme_color_override("font_color", Color(accent.r, accent.g, accent.b, 0.85))
		dif_row.add_child(ready_lb)
		tag_lb = ready_lb

	p.gui_input.connect(_on_card_gui_input.bind(m, p))
	p.mouse_entered.connect(_on_card_hover.bind(true, m, p))
	p.mouse_exited.connect(_on_card_hover.bind(false, m, p))
	_cards.append({"map": m, "panel": p, "wide": wide, "accent": accent, "tag": tag_lb})
	return p

func _on_card_gui_input(event: InputEvent, m: MapConfig, panel: PanelContainer) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select(m, panel)

## 鼠标悬停：只提亮描边与外发光，不改变选中状态。
func _on_card_hover(entered: bool, m: MapConfig, panel: PanelContainer) -> void:
	for c in _cards:
		if c["panel"] == panel:
			_paint_card(c, c["map"] == m and _selected == m, entered)
			return

## 统一刷新单张卡片的三态视觉：普通 / 悬停 / 选中（选中为青白霓虹 + 强发光）。
func _paint_card(c: Dictionary, selected: bool, hovered: bool) -> void:
	var sb := c["panel"].get_theme_stylebox("panel") as StyleBoxFlat
	if sb == null:
		return
	var accent: Color = c["accent"]
	var wide := bool(c["wide"])
	var base_bg: Color = Color(0.075, 0.045, 0.125, 0.90) if wide else Color(0.040, 0.058, 0.105, 0.86)
	if selected:
		sb.border_color = Color(0.80, 1.0, 1.0, 1.0)
		sb.set_border_width_all(3)
		sb.shadow_color = Color(0.34, 0.92, 1.0, 0.55)
		sb.shadow_size = 18
		sb.bg_color = base_bg.lightened(0.10)
	elif hovered:
		sb.border_color = Color(accent.r, accent.g, accent.b, 1.0)
		sb.set_border_width_all(2)
		sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.42)
		sb.shadow_size = 14
		sb.bg_color = base_bg.lightened(0.05)
	else:
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.62)
		sb.set_border_width_all(2)
		sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.18)
		sb.shadow_size = 8
		sb.bg_color = base_bg
	# 右侧状态字随状态变化，让「当前选中的是哪一张」不只靠边框颜色判断。
	var tag = c.get("tag")
	if tag is Label:
		if selected:
			tag.text = "已选择 ◆"
			tag.add_theme_color_override("font_color", Color(0.80, 1.0, 1.0, 1.0))
		elif hovered:
			tag.text = "进入 ▸"
			tag.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.95))
		else:
			tag.text = "READY ▸"
			tag.add_theme_color_override("font_color", Color(accent.r, accent.g, accent.b, 0.85))

## 高亮选中卡片（青白霓虹边框 + 强发光），其余恢复各自的赛道色描边。
## 同时把选择写回 GameManager.selected_map：学习报告页的「错题复习」等入口
## 不在首页内，需要从全局读到当前选中的地图。
func _select(m: MapConfig, panel: PanelContainer) -> void:
	_selected = m
	GameManager.selected_map = m
	for c in _cards:
		_paint_card(c, c["panel"] == panel, false)

## 普通开局：先关掉复习标记，再带普通模式进入地图。
func _on_start() -> void:
	StudyTracker.set_review_mode(false)
	_enter_selected_map("bank")

## 背单词模式进地图：题目来源切到所选单元的词表（GameManager.quiz_source = "vocab"）。
## 与刷题模式共用同一份选中地图，返回菜单后卡片高亮仍然一致。
## 这里必须像 _on_start 一样清掉复习标记：否则会拿错题本的 key 去反查词表，
## 抽不到时来回回落，既可能串成题库题，也容易反复出同一个词。
func _on_vocab_play(map_id: String) -> void:
	StudyTracker.set_review_mode(false)
	var target: MapConfig = _find_map(map_id)
	if target == null:
		target = Maps.all()[0]
	_selected = target
	for c in _cards:
		var cm: MapConfig = c["map"]
		_paint_card(c, cm.id == target.id, false)
	_enter_selected_map("vocab")

## 按 id 找地图（含平台跳跃图）；找不到返回 null。
func _find_map(map_id: String) -> MapConfig:
	for m in Maps.all():
		if m.id == map_id:
			return m
	var platform_map: MapConfig = Maps.platform()
	if platform_map.id == map_id:
		return platform_map
	return null

## 统一进入地图：把 StudyTracker 的复习开关同步给 GameManager 的抽题开关。
## [param source] 为题目来源："bank" 题库（刷题模式）/ "vocab" 背单词词表。
## 现在改为在当前标签页壳层里新开一个「游戏标签」（不再切场景），
## 首页保持原状，关掉游戏标签即可回到首页（背单词模式回来仍停在背单词视图）。
func _enter_selected_map(source: String = "bank") -> void:
	GameManager.review_mode = StudyTracker.is_review_mode()
	GameManager.selected_map = _selected
	GameManager.quiz_source = "vocab" if source == "vocab" else "bank"
	GameManager.vocab_unit = 0
	if GameManager.quiz_source == "vocab" and _vocab_section != null:
		GameManager.vocab_unit = int(_vocab_section.call("selected_unit"))
	var title: String = _selected.name
	if _selected.is_platform():
		title += "·平台"
	if GameManager.quiz_source == "vocab":
		title += "·单词"
	if GameManager.review_mode:
		title += "·复习"
	TabService.launch_game(_selected.scene_path, title, _selected.accent)
