class_name Menu
extends Control

## 开局界面：先选择地图与单词包，再点击「开始游戏」进入游戏。
## 地图选择结果写入 GameManager.selected_map，然后切换到所选地图对应的主场景
## （跑酷图 → res://main/Game.tscn，平台跳跃 → res://main/PlatformGame.tscn）。
## 单词包入口打开卡片列表：点击卡片即选中该包并弹出详情（按类型列出道具数量与总数），
## 关闭详情不影响选包；本局宝箱掉落与商城道具都限定在所选包内。
## 另在开始行右侧提供两个联机玩法入口，点击后调用系统浏览器打开已部署的网页游戏。

## 网页版「蛋仔竞速联机」（3D 竞速，5 人快速匹配）。
const WEB_RACING_URL := "https://37l9f22wcz31n28yn2w.traesite.cn"
## 网页版「单词 PK」（答题对战，房间码联机）。
const WEB_PK_URL := "https://37kwfrcucalb0ofc4rd.traesite.cn"

## 是否在首页底部显示「AI 英语老师」对话面板（依赖本地 Ollama）。
## 设为 false 时整块面板不构建、内容区也不再为它留白，得到「无 AI 版」界面；
## 其余玩法、地图、背单词模式完全一致。
const AI_TEACHER_ENABLED := false

var _selected: MapConfig
var _cards: Array = []   # 元素: {"map": MapConfig, "panel": PanelContainer, "wide": bool}

## 当前模式："quiz" 刷题模式（选图跑酷） / "vocab" 背单词模式。
## 两种模式在同一菜单场景内内联切换：只切换内容区的显示，不弹窗、不新开窗口。
var _mode: String = "quiz"
var _title_label: Label
## 标题整块（眉标 + 主标题 + 分隔线），背单词模式下整块隐藏。
var _title_box: VBoxContainer
## 主内容容器（底部为 AI 面板留白）。
var _root_box: VBoxContainer
## 标题背后的呼吸柔光。
var _halo: TextureRect
## 右上角状态条上的指示灯。
var _hud_dot: Label
## 右上角画质档位切换按钮（低端设备一键降档）。
var _quality_btn: Button
## 刷题模式内容区（副标题 / 地图卡片 / 单词包 / 开始 / 提示）。
var _quiz_section: VBoxContainer
## 背单词模式内容区（卡片速记面板）。
var _vocab_section: Control
var _quiz_tab: Button
var _vocab_tab: Button
## AI 英语老师面板（页面底部固定）：背单词模式时隐藏，避免遮挡速记卡片。
var _ai_panel: Control

## 当前选中的单词包 id（与 GameManager.selected_wordpack 同步）。
var _selected_pack: String = ""
## 单词包卡片：元素 {"id": String, "panel": PanelContainer}。
var _pack_cards: Array = []
## 开始栏里的「单词包」入口按钮（文案随选中包变化）。
var _pack_btn: Button
## 单词包列表弹层（卡片网格）与道具详情弹层（二者独立，关闭详情不影响选包）。
var _pack_browser: Control
var _pack_detail: Control
var _detail_title: Label
var _detail_meta: Label
var _detail_list: VBoxContainer

## 学习报告弹层：显示累计数据 / 薄弱知识点 / 错题列表，并提供复习与清空入口。
var _report_layer: Control
var _report_meta: Label
var _report_weak: VBoxContainer
var _report_wrong: VBoxContainer
var _report_clear_btn: Button
## 清空按钮的二次确认状态：第一次点击只改文案，第二次才真正清空。
var _report_confirming: bool = false

## ── AI 英语老师对话（本地 phi4-mini） ──────────────────────────────
## 本地 Ollama 推理地址（离线包内启动器会拉起 11434 服务）。
const AI_OLLAMA_URL := "http://127.0.0.1:11434/api/chat"
## 使用的本地模型名（与离线包内模型一致）。
const AI_MODEL := "phi4-mini:latest"
## AI 老师的系统身份设定（结合本游戏背景：六年级英语刷题跑酷）。
const AI_SYSTEM_PROMPT := "你是一位耐心、亲切、善于鼓励的 AI 英语老师，正在辅导一名六年级小学生玩这款" + \
	"「英语刷题跑酷」学习游戏。游戏里学生通过跑酷躲避障碍，在宝箱和答题闸门处完成英语选择题、" + \
	"填空题来得分，题库为人教版 PEP 六年级上册（Unit 1–6）。" + \
	"请用简单清楚、口语化的英语讲解，必要时附简短中文说明；耐心纠正学生的语法和用词错误，" + \
	"多表扬、多鼓励，语气像亲切的课外辅导老师；每次回答简短，符合六年级英语水平；" + \
	"若学生问到游戏里的单词或题目，请结合六年级难度帮他讲懂。"

var _ai_http: HTTPRequest
var _ai_reply: RichTextLabel
var _ai_input: LineEdit
var _ai_send: Button
var _ai_status: Label
## 多轮对话历史（含 system 消息），发送时整体带上。
var _ai_history: Array = []
## 是否正在等待模型回复，避免重复发送。
var _ai_busy: bool = false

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

	# 右上角科技感状态条（本地 AI 引擎在线 / 呼吸指示灯）。
	_build_hud()

	# 整体垂直居中容器：底部留出 AI 面板的 168px，避免按钮被面板盖住。
	# 无 AI 版没有底部面板，内容区直接用满高。
	var root := VBoxContainer.new()
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_bottom = -168.0 if AI_TEACHER_ENABLED else 0.0
	root.add_theme_constant_override("separation", 4)
	add_child(root)
	_root_box = root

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

	# 学习报告入口：与选包 / 开始同一行，不额外占用纵向空间。
	var report_btn := Button.new()
	report_btn.text = "学习报告"
	report_btn.custom_minimum_size = Vector2(126, 58)
	report_btn.add_theme_font_size_override("font_size", 19)
	report_btn.add_theme_color_override("font_color", Color(0.82, 0.94, 1.0))
	report_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	report_btn.add_theme_stylebox_override("normal", _neon_button_style(
		Color(0.06, 0.09, 0.15, 0.88), Color(0.35, 0.82, 1.0, 0.55), Color(0.30, 0.80, 1.0, 0.18), 1, 10))
	report_btn.add_theme_stylebox_override("hover", _neon_button_style(
		Color(0.08, 0.16, 0.24, 0.95), Color(0.55, 0.92, 1.0, 0.95), Color(0.35, 0.85, 1.0, 0.35), 2, 10))
	report_btn.add_theme_stylebox_override("pressed", _neon_button_style(
		Color(0.06, 0.18, 0.26, 0.98), Color(0.62, 0.96, 1.0, 1.0), Color(0.35, 0.85, 1.0, 0.30), 2, 10))
	report_btn.pressed.connect(_on_report_toggle)
	action_row.add_child(report_btn)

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

	# 首页最下方：AI 英语老师对话面板（固定底部，叠加在菜单内容之上）。
	# 无 AI 版直接跳过构建，也不创建 HTTPRequest 节点。
	if AI_TEACHER_ENABLED:
		_build_ai_panel()

	# 模式切换条：叠在页面左上角，两种模式都可见。
	_build_mode_switch()

	# 两个弹层最后添加，保证绘制/输入都在菜单内容之上；默认隐藏，不影响选图与开始。
	_build_pack_browser()
	_build_pack_detail()
	_build_study_report()

## ── 模式切换：刷题模式 / 背单词模式（内联，不弹窗）──────────────────

## 左上角模式切换条：两个页签，当前模式高亮；点击另一页签只切换内容区显示。
func _build_mode_switch() -> void:
	var bar := HBoxContainer.new()
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 16.0
	bar.offset_top = 16.0
	bar.offset_right = 340.0
	bar.offset_bottom = 58.0
	bar.add_theme_constant_override("separation", 10)
	add_child(bar)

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

## 切换模式：只切换内容区与 AI 面板的可见性，保留各自界面状态（牌组/进度不丢）。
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
	if _ai_panel != null:
		_ai_panel.visible = _mode == "quiz"
	# 背单词模式没有底部 AI 面板，内容区可用满高，避免速记卡片被压。
	if _root_box != null:
		var need_panel := AI_TEACHER_ENABLED and _mode == "quiz"
		_root_box.offset_bottom = -168.0 if need_panel else 0.0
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

## ── AI 英语老师：底部对话面板 ──────────────────────────────────────

func _build_ai_panel() -> void:
	# 底部固定底板（Control 而非 PanelContainer，避免被子内容撑高遮挡菜单）。
	var panel := Control.new()
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = 12.0
	panel.offset_right = -12.0
	panel.offset_top = -168.0
	panel.offset_bottom = 0.0
	add_child(panel)
	_ai_panel = panel

	# 底板背景与描边（玻璃暗底 + 顶部霓虹分隔线）
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.052, 0.092, 0.93)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)

	var top_rule := TextureRect.new()
	top_rule.texture = _gradient_texture([
		Color(0.36, 0.92, 1.0, 0.10), Color(0.36, 0.92, 1.0, 0.95),
		Color(0.90, 0.45, 1.0, 0.95), Color(1.0, 0.40, 0.80, 0.10)])
	top_rule.anchor_right = 1.0
	top_rule.offset_bottom = 2.0
	top_rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	top_rule.stretch_mode = TextureRect.STRETCH_SCALE
	top_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(top_rule)

	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vb.add_theme_constant_override("separation", 6)
	vb.offset_left = 12.0
	vb.offset_right = -12.0
	vb.offset_top = 8.0
	vb.offset_bottom = -8.0
	panel.add_child(vb)

	var title := Label.new()
	title.text = "◈  AI 英语老师  ·  phi4-mini 在线"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.62, 0.96, 1.0))
	title.add_theme_color_override("font_shadow_color", Color(0.30, 0.85, 1.0, 0.45))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 0)
	title.add_theme_constant_override("shadow_outline_size", 8)
	vb.add_child(title)

	# 回复区（RichTextLabel 自带滚动，固定高度，不参与撑高面板）
	_ai_reply = RichTextLabel.new()
	_ai_reply.custom_minimum_size = Vector2(0, 62)
	_ai_reply.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ai_reply.scroll_following = true
	_ai_reply.bbcode_enabled = false
	_ai_reply.add_theme_font_size_override("normal_font_size", 16)
	_ai_reply.add_theme_color_override("default_color", Color(0.90, 0.96, 1.0))
	_ai_reply.text = "老师：你好！我是你的 AI 英语老师，用英语或中文问我问题吧～"
	vb.add_child(_ai_reply)

	# 输入行：输入框 + 发送按钮
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vb.add_child(row)

	_ai_input = LineEdit.new()
	_ai_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_input.custom_minimum_size = Vector2(0, 44)
	_ai_input.placeholder_text = "输入你想问英语老师的内容…"
	_ai_input.add_theme_font_size_override("font_size", 18)
	_ai_input.add_theme_color_override("font_color", Color(0.94, 0.99, 1.0))
	_ai_input.add_theme_color_override("caret_color", Color(0.55, 0.95, 1.0))
	_ai_input.add_theme_stylebox_override("normal", _panel_style(
		Color(0.020, 0.035, 0.070, 0.90), Color(0.30, 0.78, 1.0, 0.45), 1, 8, 8))
	_ai_input.add_theme_stylebox_override("focus", _neon_button_style(
		Color(0.020, 0.050, 0.090, 0.95), Color(0.50, 0.95, 1.0, 0.90), Color(0.28, 0.85, 1.0, 0.28), 1, 8))
	_ai_input.text_submitted.connect(_on_ai_send)
	row.add_child(_ai_input)

	_ai_send = Button.new()
	_ai_send.text = "发送"
	_ai_send.custom_minimum_size = Vector2(110, 44)
	_ai_send.add_theme_font_size_override("font_size", 19)
	_ai_send.add_theme_color_override("font_color", Color(0.92, 1.0, 1.0))
	_ai_send.add_theme_stylebox_override("normal", _neon_button_style(
		Color(0.03, 0.30, 0.46, 0.95), Color(0.50, 0.98, 1.0, 0.80), Color(0.24, 0.86, 1.0, 0.42), 1, 9))
	_ai_send.add_theme_stylebox_override("hover", _neon_button_style(
		Color(0.04, 0.42, 0.62, 1.0), Color(0.70, 1.0, 1.0, 1.0), Color(0.32, 0.92, 1.0, 0.60), 2, 9))
	_ai_send.add_theme_stylebox_override("pressed", _neon_button_style(
		Color(0.02, 0.24, 0.38, 1.0), Color(0.55, 0.96, 1.0, 1.0), Color(0.24, 0.86, 1.0, 0.40), 2, 9))
	_ai_send.pressed.connect(_on_ai_send)
	row.add_child(_ai_send)

	_ai_status = Label.new()
	_ai_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ai_status.add_theme_font_size_override("font_size", 14)
	_ai_status.add_theme_color_override("font_color", Color(0.62, 0.78, 0.92))
	vb.add_child(_ai_status)

	# 初始化对话历史：首条为 AI 老师身份设定。
	_ai_history = [{"role": "system", "content": AI_SYSTEM_PROMPT}]

	# HTTP 请求节点（调用本地 Ollama）。
	_ai_http = HTTPRequest.new()
	_ai_http.timeout = 300.0
	_ai_http.request_completed.connect(_on_ai_request_completed)
	add_child(_ai_http)

## 发送一条消息给本地 phi4-mini 模型。
func _on_ai_send(_entered: String = "") -> void:
	if _ai_busy:
		return
	var question := _ai_input.text.strip_edges()
	if question.is_empty():
		return
	_ai_input.text = ""
	_ai_busy = true
	_ai_send.disabled = true
	_set_ai_status("老师正在思考…")

	_ai_history.append({"role": "user", "content": question})
	_trim_ai_history()
	_append_ai_bubble("我", question)

	var payload := {
		"model": AI_MODEL,
		"messages": _ai_history,
		"stream": false,
	}
	var body := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _ai_http.request(AI_OLLAMA_URL, headers, HTTPClient.METHOD_POST, body)
	print("[AI老师] 发送请求 -> ", AI_OLLAMA_URL, " model=", AI_MODEL, " err=", err)
	if err != OK:
		_on_ai_request_failed("请求发送失败（错误码 %d）" % err)

## 接收 Ollama 返回结果并解析老师回复。
func _on_ai_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_ai_busy = false
	_ai_send.disabled = false
	print("[AI老师] 完成 result=", result, " code=", response_code, " bytes=", body.size())
	if result != HTTPRequest.RESULT_SUCCESS:
		_on_ai_request_failed("无法连接本地 Ollama 服务（代码 %d）。请确认 Ollama 已启动。" % result)
		return
	if response_code != 200:
		_on_ai_request_failed("模型返回错误（HTTP %d）" % response_code)
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY or not data.has("message"):
		_on_ai_request_failed("返回内容无法解析")
		return
	var msg: Dictionary = data["message"]
	var reply := str(msg.get("content", "")).strip_edges()
	if reply.is_empty():
		reply = "（老师没有给出回复）"
	print("[AI老师] 回复: ", reply)
	_ai_history.append({"role": "assistant", "content": reply})
	_trim_ai_history()
	_append_ai_bubble("老师", reply)
	_set_ai_status("")

## 请求失败：提示原因，并回滚未得到回答的用户消息。
func _on_ai_request_failed(reason: String) -> void:
	print("[AI老师] 失败: ", reason)
	_set_ai_status(reason)
	if _ai_history.size() > 1 and str(_ai_history[-1].get("role", "")) == "user":
		_ai_history.pop_back()

## 始终保留 system 首条，其余最多保留 20 条，避免上下文过长。
func _trim_ai_history() -> void:
	while _ai_history.size() > 21:
		_ai_history.remove_at(1)

## 在回复区追加一条对话气泡。
func _append_ai_bubble(role: String, text: String) -> void:
	_ai_reply.append_text("【%s】 %s\n" % [role, text])

## 更新底部状态提示文字。
func _set_ai_status(text: String) -> void:
	if _ai_status != null:
		_ai_status.text = text

## ── 单词包：弹层、卡片与详情 ─────────────────────────────────────────

## 统一深色面板样式（与菜单卡片、商城面板同一色系）。
func _panel_style(bg: Color, border: Color, border_width: int, radius: int, margin: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	if margin > 0:
		sb.set_content_margin_all(margin)
	return sb

## 霓虹按钮样式：在 _panel_style 之上加外发光（shadow）与内边距，
## 用于开始按钮、页签、输入框等所有需要「发光」的控件。
func _neon_button_style(bg: Color, border: Color, glow: Color, width: int, radius: int) -> StyleBoxFlat:
	var sb := _panel_style(bg, border, width, radius, 0)
	sb.shadow_color = glow
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 2)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb

## 水平渐变贴图（用于标题分隔线、卡片霓虹顶条、AI 面板顶边）。
func _gradient_texture(colors: Array) -> GradientTexture2D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	var last := maxi(1, colors.size() - 1)
	for i in colors.size():
		offs.append(float(i) / float(last))
		cols.append(colors[i])
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 8
	t.fill_from = Vector2(0.0, 0.0)
	t.fill_to = Vector2(1.0, 0.0)
	return t

## 径向柔光贴图（标题背后的呼吸光晕）。
func _radial_texture(inner: Color, outer: Color) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([inner,
		Color(inner.r, inner.g, inner.b, inner.a * 0.35), outer])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t

## 右上角 HUD：呼吸指示灯 + 引擎状态文字，纯装饰、不接收鼠标。
func _build_hud() -> void:
	var hud := HBoxContainer.new()
	hud.anchor_left = 1.0
	hud.anchor_right = 1.0
	hud.offset_left = -640.0
	hud.offset_right = -22.0
	hud.offset_top = 18.0
	hud.offset_bottom = 44.0
	hud.alignment = BoxContainer.ALIGNMENT_END
	hud.add_theme_constant_override("separation", 8)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)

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
		hud_text = "SYSTEM ONLINE   ·   LOCAL AI · phi4-mini   ·   1280 × 720"
	txt.text = hud_text
	txt.add_theme_font_size_override("font_size", 14)
	txt.add_theme_color_override("font_color", Color(0.42, 0.88, 1.0, 0.72))
	hud.add_child(txt)

	# 画质档位切换：点击在「高 → 中 → 低 → 高」之间循环，立即写入 user://settings.cfg。
	# 只影响装饰密度/远景层数/粒子数量/物理扫掠条数，不改任何玩法数值；
	# 已经生成的跑道段不会重建装饰，换局（或重新进图）按新档位生成。
	_quality_btn = Button.new()
	_quality_btn.text = "画质：%s" % Quality.tier_name()
	_quality_btn.flat = true
	_quality_btn.focus_mode = Control.FOCUS_NONE
	_quality_btn.add_theme_font_size_override("font_size", 14)
	_quality_btn.add_theme_color_override("font_color", Color(0.42, 0.88, 1.0, 0.85))
	_quality_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 0.95))
	_quality_btn.tooltip_text = Quality.tier_hint() + "\n点击切换（低端设备建议「低」）"
	_quality_btn.pressed.connect(_on_quality_pressed)
	hud.add_child(_quality_btn)

## 切换画质档位：立即持久化，并刷新按钮文案与悬停提示。
func _on_quality_pressed() -> void:
	Quality.cycle_tier()
	if _quality_btn != null:
		_quality_btn.text = "画质：%s" % Quality.tier_name()
		_quality_btn.tooltip_text = Quality.tier_hint() + "\n点击切换（低端设备建议「低」）"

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

## 单词包列表弹层：卡片网格 + 关闭按钮。
func _build_pack_browser() -> void:
	_pack_browser = Control.new()
	_pack_browser.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pack_browser.visible = false
	add_child(_pack_browser)

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.07, 0.80)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_pack_browser.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pack_browser.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(960, 600)
	panel.add_theme_stylebox_override("panel",
		_panel_style(Color(0.10, 0.13, 0.19, 0.98), Color(0.30, 0.40, 0.50), 2, 16, 24))
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "选择单词包"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	var sub := Label.new()
	sub.text = "点击卡片查看该包的道具构成；选中后关闭本面板，点「开始游戏」带着该包进入"
	sub.add_theme_font_size_override("font_size", 17)
	sub.add_theme_color_override("font_color", Color(0.8, 0.85, 0.95))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(grid)

	for pack in WordPack.packs():
		grid.add_child(_make_pack_card(pack))

	var footer := HBoxContainer.new()
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.text = "关闭"
	close.custom_minimum_size = Vector2(140, 44)
	close.add_theme_font_size_override("font_size", 20)
	close.pressed.connect(_on_pack_toggle)
	footer.add_child(spacer)
	footer.add_child(close)
	vb.add_child(footer)

## 单张单词包卡片：彩色图标 + 名称 + 说明 + 「道具 N 种 · 共 M 件」。
## 点击卡片 = 选中该包（供开始游戏使用）并弹出详情；二者互不冲突。
func _make_pack_card(pack: Dictionary) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(440, 190)
	p.add_theme_stylebox_override("panel",
		_panel_style(Color(0.12, 0.16, 0.22), Color(0.30, 0.40, 0.50), 2, 12))

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	p.add_child(hb)

	var swatch := Label.new()
	swatch.text = str(pack["glyph"])
	swatch.custom_minimum_size = Vector2(64, 64)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swatch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swatch.add_theme_font_size_override("font_size", 26)
	swatch.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	swatch.add_theme_stylebox_override("normal", _panel_style(pack["color"], pack["color"], 0, 12))
	hb.add_child(swatch)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	hb.add_child(vb)

	var nm := Label.new()
	nm.text = str(pack["name"])
	nm.add_theme_font_size_override("font_size", 28)
	nm.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	vb.add_child(nm)

	var desc := Label.new()
	desc.text = str(pack["desc"])
	desc.add_theme_font_size_override("font_size", 16)
	desc.add_theme_color_override("font_color", Color(0.82, 0.86, 0.94))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)

	var meta := Label.new()
	var pack_id: String = str(pack["id"])
	meta.text = "道具 %d 种 · 共 %d 件" % [
		WordPack.pack_item_kind_count(pack_id), WordPack.pack_item_total(pack_id)]
	meta.add_theme_font_size_override("font_size", 20)
	meta.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	vb.add_child(meta)

	p.gui_input.connect(_on_pack_card_gui_input.bind(pack, p))
	_pack_cards.append({"id": pack_id, "panel": p})
	return p

## 单词包卡片点击：先选中（写入 GameManager），再弹出详情。
func _on_pack_card_gui_input(event: InputEvent, pack: Dictionary, panel: PanelContainer) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_choose_pack(pack, panel)
		_open_pack_detail(pack)

## 选中单词包：同步到 GameManager、刷新入口按钮与卡片高亮。
func _choose_pack(pack: Dictionary, _panel: PanelContainer) -> void:
	_selected_pack = str(pack["id"])
	GameManager.selected_wordpack = _selected_pack
	_sync_pack_selection()

## 刷新入口按钮文案与全部卡片的高亮状态。
func _sync_pack_selection() -> void:
	var pack := WordPack.pack_by_id(_selected_pack)
	if _pack_btn != null:
		_pack_btn.text = "单词包：%s" % str(pack.get("name", "未选择"))
	for c in _pack_cards:
		var sb := c["panel"].get_theme_stylebox("panel") as StyleBoxFlat
		if sb == null:
			continue
		if str(c["id"]) == _selected_pack:
			sb.border_color = Color(1.0, 0.85, 0.2)
			sb.set_border_width_all(4)
		else:
			sb.border_color = Color(0.30, 0.40, 0.50)
			sb.set_border_width_all(2)

## 道具详情弹层：标题 + 种类/总数摘要 + 逐类型数量列表 + 关闭按钮。
func _build_pack_detail() -> void:
	_pack_detail = Control.new()
	_pack_detail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pack_detail.visible = false
	add_child(_pack_detail)

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.07, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_pack_detail.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pack_detail.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(720, 540)
	panel.add_theme_stylebox_override("panel",
		_panel_style(Color(0.10, 0.13, 0.19, 0.98), Color(1.0, 0.85, 0.2), 2, 16, 24))
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	_detail_title = Label.new()
	_detail_title.add_theme_font_size_override("font_size", 30)
	_detail_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	_detail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_detail_title)

	_detail_meta = Label.new()
	_detail_meta.add_theme_font_size_override("font_size", 19)
	_detail_meta.add_theme_color_override("font_color", Color(0.85, 0.88, 0.95))
	_detail_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_detail_meta)

	_detail_list = VBoxContainer.new()
	_detail_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_list.add_theme_constant_override("separation", 8)
	# 道具多的包可能超过面板高度，放进 ScrollContainer 保证任何包都能完整查看。
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(_detail_list)
	vb.add_child(scroll)

	var footer := HBoxContainer.new()
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.text = "关闭"
	close.custom_minimum_size = Vector2(140, 44)
	close.add_theme_font_size_override("font_size", 20)
	close.pressed.connect(_on_pack_detail_close)
	footer.add_child(spacer)
	footer.add_child(close)
	vb.add_child(footer)

## 打开详情：数据全部来自 WordPack 的查询方法（数量与列表同源，不会两处对不上）。
func _open_pack_detail(pack: Dictionary) -> void:
	var pack_id: String = str(pack["id"])
	_detail_title.text = "「%s」道具详情" % str(pack["name"])
	_detail_meta.text = "包含 %d 种道具 · 合计 %d 件" % [
		WordPack.pack_item_kind_count(pack_id), WordPack.pack_item_total(pack_id)]
	for c in _detail_list.get_children():
		_detail_list.remove_child(c)
		c.queue_free()
	for row in WordPack.pack_item_rows(pack_id):
		_detail_list.add_child(_make_detail_row(row))
	_pack_detail.visible = true

## 详情里的一行：彩色图标 + 道具名/说明 + 数量。
func _make_detail_row(row: Dictionary) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)

	var swatch := Label.new()
	swatch.text = str(row["glyph"])
	swatch.custom_minimum_size = Vector2(40, 40)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swatch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swatch.add_theme_font_size_override("font_size", 20)
	swatch.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	swatch.add_theme_stylebox_override("normal", _panel_style(row["color"], row["color"], 0, 8))
	hb.add_child(swatch)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2)
	var nm := Label.new()
	nm.text = str(row["name"])
	nm.add_theme_font_size_override("font_size", 21)
	nm.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	vb.add_child(nm)
	var desc := Label.new()
	desc.text = str(row["desc"])
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", Color(0.75, 0.80, 0.90))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)
	hb.add_child(vb)

	var count := Label.new()
	count.text = "×%d" % int(row["count"])
	count.custom_minimum_size = Vector2(56, 0)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.add_theme_font_size_override("font_size", 24)
	count.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	hb.add_child(count)
	return hb

## 单词包入口按钮：打开/关闭卡片列表。
func _on_pack_toggle() -> void:
	if _pack_browser == null:
		return
	_pack_browser.visible = not _pack_browser.visible
	if _pack_browser.visible:
		_sync_pack_selection()

## 关闭详情弹层：只收起详情，卡片选择与列表状态保持不变。
func _on_pack_detail_close() -> void:
	if _pack_detail != null:
		_pack_detail.visible = false

## ── 学习报告：全屏弹层 ─────────────────────────────────────────

func _build_study_report() -> void:
	_report_layer = Control.new()
	_report_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_report_layer.visible = false
	add_child(_report_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.07, 0.80)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_report_layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_report_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(960, 640)
	panel.add_theme_stylebox_override("panel",
		_panel_style(Color(0.10, 0.13, 0.19, 0.98), Color(0.30, 0.40, 0.50), 2, 16, 24))
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "学习报告"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	_report_meta = Label.new()
	_report_meta.add_theme_font_size_override("font_size", 19)
	_report_meta.add_theme_color_override("font_color", Color(0.85, 0.90, 0.98))
	_report_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_report_meta)

	vb.add_child(_report_section_title("薄弱知识点 TOP 5"))
	_report_weak = VBoxContainer.new()
	_report_weak.add_theme_constant_override("separation", 4)
	vb.add_child(_report_weak)

	vb.add_child(_report_section_title("错题本（最近 8 道）"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_report_wrong = VBoxContainer.new()
	_report_wrong.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_report_wrong.add_theme_constant_override("separation", 6)
	scroll.add_child(_report_wrong)
	vb.add_child(scroll)

	var footer := HBoxContainer.new()
	_report_clear_btn = Button.new()
	_report_clear_btn.text = "清空错题"
	_report_clear_btn.custom_minimum_size = Vector2(150, 44)
	_report_clear_btn.add_theme_font_size_override("font_size", 18)
	_report_clear_btn.pressed.connect(_on_report_clear)
	footer.add_child(_report_clear_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)

	var review := Button.new()
	review.text = "开始错题复习"
	review.custom_minimum_size = Vector2(190, 44)
	review.add_theme_font_size_override("font_size", 18)
	review.pressed.connect(_on_review_start)
	footer.add_child(review)

	var close := Button.new()
	close.text = "关闭"
	close.custom_minimum_size = Vector2(110, 44)
	close.add_theme_font_size_override("font_size", 18)
	close.pressed.connect(_on_report_toggle)
	footer.add_child(close)
	vb.add_child(footer)

func _report_section_title(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	return l

func _on_report_toggle() -> void:
	if _report_layer == null:
		return
	_report_layer.visible = not _report_layer.visible
	if _report_layer.visible:
		_reset_clear_confirm()
		_refresh_report()

func _reset_clear_confirm() -> void:
	_report_confirming = false
	if _report_clear_btn != null:
		_report_clear_btn.text = "清空错题"

func _clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

func _refresh_report() -> void:
	var life: Dictionary = StudyTracker.lifetime_summary()
	var pct: int = int(round(float(life.get("accuracy", 0.0)) * 100.0))
	_report_meta.text = "累计作答 %d · 正确 %d · 正确率 %d%% · 累计错误 %d 次 · 错题 %d 道" % [
		int(life.get("answered", 0)), int(life.get("correct", 0)), pct,
		int(life.get("wrong_total", 0)), int(life.get("distinct_wrong", 0))]

	_clear_children(_report_weak)
	var weak: Array[Dictionary] = StudyTracker.weak_topics(5)
	if weak.is_empty():
		_report_weak.add_child(_report_plain("暂无薄弱知识点数据"))
	else:
		for i in range(weak.size()):
			var row: Dictionary = weak[i]
			var acc: int = int(round(float(row.get("accuracy", 0.0)) * 100.0))
			_report_weak.add_child(_report_plain("%d. %s — 错 %d 次 / 作答 %d 次 · 正确率 %d%%" % [
				i + 1, str(row.get("topic", "")), int(row.get("wrong", 0)),
				int(row.get("answered", 0)), acc]))

	_clear_children(_report_wrong)
	var wrong: Array[Dictionary] = StudyTracker.wrong_questions(8)
	if wrong.is_empty():
		_report_wrong.add_child(_report_plain("暂无错题，继续保持！"))
	else:
		for row in wrong:
			var prompt: String = str(row.get("prompt", ""))
			if prompt.length() > 60:
				prompt = prompt.substr(0, 60) + "…"
			_report_wrong.add_child(_report_plain(
				"· %s\n   答案：%s · 错 %d 次 / 作答 %d 次 · 知识点：%s" % [
					prompt, str(row.get("answer", "")), int(row.get("wrong", 0)),
					int(row.get("seen", 0)), str(row.get("topic", ""))]))

func _report_plain(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(0.88, 0.91, 0.96))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

## 清空错题：第一次只把按钮变成「确认清空？」，第二次才真正清空。
func _on_report_clear() -> void:
	if not _report_confirming:
		_report_confirming = true
		_report_clear_btn.text = "确认清空？"
		return
	_reset_clear_confirm()
	StudyTracker.clear_all()
	_refresh_report()

## 报告弹层里的复习入口：即使没有错题也允许进入，抽不到错题会回退普通题。
func _on_review_start() -> void:
	StudyTracker.set_review_mode(true)
	_enter_selected_map("bank")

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
func _select(m: MapConfig, panel: PanelContainer) -> void:
	_selected = m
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
## 背单词模式下同时写入所选单元；返菜单后再点「开始游戏」会显式写回 "bank"，两种模式不会串。
func _enter_selected_map(source: String = "bank") -> void:
	GameManager.review_mode = StudyTracker.is_review_mode()
	GameManager.selected_map = _selected
	GameManager.quiz_source = "vocab" if source == "vocab" else "bank"
	GameManager.vocab_unit = 0
	if GameManager.quiz_source == "vocab" and _vocab_section != null:
		GameManager.vocab_unit = int(_vocab_section.call("selected_unit"))
	get_tree().change_scene_to_file(_selected.scene_path)
