extends Node

## 常驻标签页壳层（Chrome 风格）：本场景是新的主场景，所有页面都在这里以标签形式打开。
##
## 结构：
##   TabHost
##   ├─ Pages（页面容器：首页常驻，词包/报告懒建，游戏最多 1 个）
##   └─ Chrome（CanvasLayer layer=100：标签栏 / 关闭确认 / Toast）
##
## 约定：
## - 页面只隐藏不销毁，禁止用 change_scene_to_file（换场景会连壳层与所有标签一起销毁）。
## - 失活页面 process_mode=DISABLED + 隐藏；3D 游戏页额外隐藏 Node3D 与全部 CanvasLayer。
## - 页面栈（词包列表 → 详情）由页面自己实现，壳层只负责问 on_page_back()。
## - 答题窗口（ui/QuizUI.gd）是游戏页内的覆盖层，不进标签表。

const UiStyle = preload("res://ui/UiStyle.gd")
const TabBarScript = preload("res://ui/TabBar.gd")
const GamePageScript = preload("res://ui/pages/GamePage.gd")

const HOME_SCENE := "res://main/Menu.tscn"
const WORDPACK_SCENE := "res://ui/pages/WordPackPage.tscn"
const REPORT_SCENE := "res://ui/pages/StudyReportPage.tscn"
const AI_TEACHER_SCENE := "res://ui/pages/AITeacherPage.tscn"

## 标签栏几何基准（1280×720）：条形高度 / 页签高度 / 字号；随窗口高度按比例放大。
const BAR_H_BASE := 46.0
const TAB_H_BASE := 32.0
const FONT_BASE := 17
const SCALE_MAX := 1.75

## 首页 / 词包 / 报告的固定配色。
const HOME_ACCENT := Color(0.45, 0.98, 1.0)
const PACK_ACCENT := Color(1.0, 0.85, 0.2)
const REPORT_ACCENT := Color(0.55, 0.88, 1.0)
const AI_ACCENT := Color(0.72, 0.56, 1.0)

var _pages: Node
var _chrome: CanvasLayer
var _chrome_root: Control
var _bar: Control
var _confirm_root: Control
var _confirm_title: Label
var _confirm_body: Label
var _confirm_cancel: Button
var _confirm_ok: Button
var _toast: Label
var _toast_tween: Tween

## 标签表：每项 {kind, title, accent, closable, keep_alive, page, icon}。
var _tabs: Array = []
var _active: int = -1
## 游戏标签下标（-1 = 没有游戏标签）；全局最多 1 个。
var _game_tab: int = -1
## 最近一次启动参数：HUD 按 R 重开本局时复用。
var _last_game: Dictionary = {}

var _bar_height: float = BAR_H_BASE
var _tab_height: float = TAB_H_BASE
var _font_size: int = FONT_BASE

## 关闭确认：action = "close"（放弃本局关标签）/ "quit"（退出程序）。
var _confirm_action: String = ""
var _confirm_index: int = -1

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_update_metrics()
	_build_pages_root()
	_build_chrome()
	TabService.register(self)
	open_home()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	# 最小窗口 1280×720：低于这个尺寸时首页标题区会被顶部标签栏压住（1024×600 实测被压约 17px），
	# 而 1280×720 正是工程的基准分辨率，抬高下限不会改变基准视觉。
	var win := get_window()
	if win != null and DisplayServer.get_name() != "headless":
		win.min_size = Vector2i(1280, 720)

func _build_pages_root() -> void:
	_pages = Node.new()
	_pages.name = "Pages"
	add_child(_pages)

func _build_chrome() -> void:
	_chrome = CanvasLayer.new()
	_chrome.name = "Chrome"
	_chrome.layer = 100
	add_child(_chrome)

	_chrome_root = Control.new()
	_chrome_root.name = "ChromeRoot"
	_chrome_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chrome_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chrome.add_child(_chrome_root)

	_bar = TabBarScript.new()
	_bar.name = "TabBar"
	_bar.anchor_left = 0.0
	_bar.anchor_right = 1.0
	_bar.anchor_top = 0.0
	_bar.anchor_bottom = 0.0
	_bar.offset_left = 0.0
	_bar.offset_right = 0.0
	_bar.offset_top = 0.0
	_bar.offset_bottom = _bar_height
	_bar.connect("tab_selected", Callable(self, "_on_tab_selected"))
	_bar.connect("tab_close_requested", Callable(self, "_on_tab_close"))
	_chrome_root.add_child(_bar)
	_bar.set_metrics(_bar_height, _tab_height, _font_size)

	_build_toast()
	_build_confirm()

func _build_toast() -> void:
	_toast = Label.new()
	_toast.name = "Toast"
	_toast.anchor_left = 0.0
	_toast.anchor_right = 1.0
	_toast.anchor_top = 0.0
	_toast.anchor_bottom = 0.0
	_toast.offset_top = _bar_height + 8.0
	_toast.offset_bottom = _bar_height + 46.0
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", _font_size)
	_toast.add_theme_color_override("font_color", Color(0.92, 1.0, 1.0))
	_toast.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_toast.add_theme_constant_override("outline_size", 4)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.052, 0.092, 0.92)
	sb.border_color = Color(0.45, 0.98, 1.0, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	_toast.add_theme_stylebox_override("normal", sb)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	_chrome_root.add_child(_toast)

func _build_confirm() -> void:
	_confirm_root = Control.new()
	_confirm_root.name = "CloseConfirm"
	_confirm_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_confirm_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_confirm_root.visible = false
	_chrome_root.add_child(_confirm_root)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.06, 0.66)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_confirm_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_confirm_root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(600, 0)
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(
		Color(0.10, 0.13, 0.19, 0.98), Color(0.45, 0.98, 1.0, 0.85), 2, 16, 24))
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	panel.add_child(vb)

	_confirm_title = Label.new()
	_confirm_title.text = "放弃本局？"
	_confirm_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_title.add_theme_font_size_override("font_size", 28)
	_confirm_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	vb.add_child(_confirm_title)

	_confirm_body = Label.new()
	_confirm_body.text = "本局尚未结束，关闭标签将放弃本局（得分不计入最高分）"
	_confirm_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_body.add_theme_font_size_override("font_size", 19)
	_confirm_body.add_theme_color_override("font_color", Color(0.86, 0.91, 0.98))
	vb.add_child(_confirm_body)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	vb.add_child(row)

	_confirm_cancel = Button.new()
	_confirm_cancel.text = "继续游戏"
	_confirm_cancel.custom_minimum_size = Vector2(170, 50)
	_confirm_cancel.focus_mode = Control.FOCUS_NONE
	_confirm_cancel.add_theme_font_size_override("font_size", 20)
	_confirm_cancel.add_theme_color_override("font_color", Color(0.86, 0.93, 1.0))
	_confirm_cancel.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.06, 0.09, 0.15, 0.88), Color(0.35, 0.82, 1.0, 0.55), Color(0.30, 0.80, 1.0, 0.18), 1, 10))
	_confirm_cancel.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.08, 0.16, 0.24, 0.95), Color(0.55, 0.92, 1.0, 0.95), Color(0.35, 0.85, 1.0, 0.35), 2, 10))
	_confirm_cancel.pressed.connect(_on_confirm_cancel)
	row.add_child(_confirm_cancel)

	_confirm_ok = Button.new()
	_confirm_ok.text = "放弃并关闭"
	_confirm_ok.custom_minimum_size = Vector2(170, 50)
	_confirm_ok.focus_mode = Control.FOCUS_NONE
	_confirm_ok.add_theme_font_size_override("font_size", 20)
	_confirm_ok.add_theme_color_override("font_color", Color(1.0, 0.93, 0.92))
	_confirm_ok.add_theme_stylebox_override("normal", UiStyle.neon_button_style(
		Color(0.30, 0.10, 0.14, 0.92), Color(0.95, 0.45, 0.45, 0.80), Color(0.90, 0.30, 0.30, 0.25), 1, 10))
	_confirm_ok.add_theme_stylebox_override("hover", UiStyle.neon_button_style(
		Color(0.44, 0.14, 0.18, 0.98), Color(1.0, 0.60, 0.60, 1.0), Color(0.95, 0.35, 0.35, 0.45), 2, 10))
	_confirm_ok.pressed.connect(_on_confirm_accept)
	row.add_child(_confirm_ok)

## ── 标签打开 ───────────────────────────────────────────────────────

func open_home() -> void:
	var idx := _find_kind("home")
	if idx < 0:
		var packed: Resource = load(HOME_SCENE)
		if packed == null or not (packed is PackedScene):
			push_error("TabHost：无法加载首页 %s" % HOME_SCENE)
			return
		var page: Control = (packed as PackedScene).instantiate()
		page.name = "HomePage"
		_pages.add_child(page)
		_tabs.append({
			"kind": "home", "title": "首页", "accent": HOME_ACCENT,
			"closable": false, "keep_alive": true, "page": page, "icon": "⌂",
		})
		idx = _tabs.size() - 1
	_activate(idx)

func open_wordpack() -> void:
	var idx := _find_kind("wordpack")
	if idx < 0:
		idx = _add_scene_page("wordpack", WORDPACK_SCENE, "单词包", PACK_ACCENT, "▤")
	if idx >= 0:
		_activate(idx)

func open_report() -> void:
	var idx := _find_kind("report")
	if idx < 0:
		idx = _add_scene_page("report", REPORT_SCENE, "学习报告", REPORT_ACCENT, "◫")
	if idx >= 0:
		_activate(idx)

## 打开（或切到）「AI 老师」标签页：与其它页面共用同一个标签容器，不弹窗。
func open_ai_teacher() -> void:
	var idx := _find_kind("ai")
	if idx < 0:
		idx = _add_scene_page("ai", AI_TEACHER_SCENE, "AI 老师", AI_ACCENT, "✦")
	if idx >= 0:
		_activate(idx)

## 打开游戏标签：全局只允许 1 个，已存在则先关掉旧游戏标签（再开新局）。
func open_game(scene_path: String, title: String, accent: Color) -> void:
	if _game_tab >= 0:
		_close_tab(_game_tab)
	var page: Node = GamePageScript.new()
	page.name = "GamePage"
	# 先设为禁用再入树：Game._ready 照常执行（建场景、播开场），但不会先跑一帧逻辑。
	page.process_mode = Node.PROCESS_MODE_DISABLED
	_pages.add_child(page)
	page.call("setup", scene_path)
	_tabs.append({
		"kind": "game", "title": title, "accent": accent,
		"closable": true, "keep_alive": false, "page": page, "icon": "",
	})
	_game_tab = _tabs.size() - 1
	_last_game = {"scene": scene_path, "title": title, "accent": accent}
	_activate(_game_tab)

func _add_scene_page(kind: String, scene_path: String, title: String, accent: Color,
		icon: String) -> int:
	var packed: Resource = load(scene_path)
	if packed == null or not (packed is PackedScene):
		push_error("TabHost：无法加载页面 %s" % scene_path)
		return -1
	var page: Control = (packed as PackedScene).instantiate()
	page.name = "%sPage" % kind.capitalize()
	page.process_mode = Node.PROCESS_MODE_DISABLED
	_pages.add_child(page)
	_tabs.append({
		"kind": kind, "title": title, "accent": accent,
		"closable": true, "keep_alive": false, "page": page, "icon": icon,
	})
	return _tabs.size() - 1

func _find_kind(kind: String) -> int:
	for i in _tabs.size():
		if str(_tabs[i]["kind"]) == kind:
			return i
	return -1

## ── 切换与关闭 ─────────────────────────────────────────────────────

func _activate(index: int) -> void:
	if index < 0 or index >= _tabs.size():
		return
	if index == _active:
		_refresh_bar()
		return
	if _active >= 0 and _active < _tabs.size():
		_deactivate_page(_tabs[_active]["page"])
	_active = index
	_activate_page(_tabs[index]["page"])
	_refresh_bar()

func _activate_page(page: Node) -> void:
	if page == null or not is_instance_valid(page):
		return
	if page is CanvasItem:
		(page as CanvasItem).visible = true
	page.process_mode = Node.PROCESS_MODE_INHERIT
	if page.has_method("on_page_activate"):
		page.call("on_page_activate")

func _deactivate_page(page: Node) -> void:
	if page == null or not is_instance_valid(page):
		return
	if page.has_method("on_page_deactivate"):
		page.call("on_page_deactivate")
	page.process_mode = Node.PROCESS_MODE_DISABLED
	if page is CanvasItem:
		(page as CanvasItem).visible = false

func _on_tab_selected(index: int) -> void:
	_activate(index)

func _on_tab_close(index: int) -> void:
	if index < 0 or index >= _tabs.size():
		return
	var tab: Dictionary = _tabs[index]
	if not bool(tab["closable"]):
		show_toast("首页标签不可关闭")
		return
	if str(tab["kind"]) == "game" and _game_in_progress():
		_show_confirm("close", index)
		return
	_close_tab(index)

func close_game() -> void:
	if _game_tab >= 0:
		_on_tab_close(_game_tab)

func close_game_now() -> void:
	if _game_tab >= 0:
		_close_tab(_game_tab)

func restart_game() -> void:
	if _game_tab < 0 or _last_game.is_empty():
		return
	var scene_path := str(_last_game.get("scene", ""))
	var title := str(_last_game.get("title", ""))
	var accent: Color = _last_game.get("accent", HOME_ACCENT)
	# 重开必须固定回本局的同一张地图：Game._ready 是按 GameManager.selected_map 生成跑道的，
	# 不能依赖首页此刻的选择（后续版本里首页可在标签间切换）。
	var map := _map_for_scene(scene_path)
	if map != null:
		GameManager.selected_map = map
	_close_tab(_game_tab)
	open_game(scene_path, title, accent)

## 按场景路径找回地图配置（跑酷图在 Maps.all() 里，平台图是独立条目）。
func _map_for_scene(scene_path: String) -> MapConfig:
	var platform := Maps.platform()
	if platform != null and platform.scene_path == scene_path:
		return platform
	for m in Maps.all():
		if m.scene_path == scene_path:
			return m
	return null

func has_game() -> bool:
	return _game_tab >= 0

## 关闭一个标签：游戏标签先做本局清理（BGM / 全局玩家与跑道引用 / 冻结），再释放页面。
func _close_tab(index: int) -> void:
	if index < 0 or index >= _tabs.size():
		return
	var tab: Dictionary = _tabs[index]
	var page: Node = tab["page"]
	var was_active := index == _active
	if str(tab["kind"]) == "game":
		_cleanup_game()
	if page != null and is_instance_valid(page):
		if page.get_parent() == _pages:
			_pages.remove_child(page)
		page.queue_free()
	_tabs.remove_at(index)
	if _game_tab == index:
		_game_tab = -1
	elif _game_tab > index:
		_game_tab -= 1
	if was_active:
		_active = -1
		if _tabs.is_empty():
			_refresh_bar()
			return
		# 关闭后优先激活右邻，没有右邻则左邻（下标 clamp 到末尾即可），最后回落到首页。
		var next: int = mini(index, _tabs.size() - 1)
		_activate(maxi(0, next))
	else:
		if index < _active:
			_active -= 1
		_refresh_bar()

## 清理一局游戏留下的全局状态：专属 BGM、冻结标志、玩家 / 跑道 / 当前闸门引用。
func _cleanup_game() -> void:
	SoundFX.set_map_bgm("")
	GameManager.frozen = false
	GameManager.player = null
	GameManager.track = null
	# 关闭标签时闸门节点会随场景一起释放，全局不能再留引用（否则下一局可能指向已释放对象）。
	GameManager._active_gate = null

func _game_in_progress() -> bool:
	return _game_tab >= 0 and GameManager.player != null \
		and not GameManager.game_over and not GameManager.run_finished

func _refresh_bar() -> void:
	var items: Array = []
	for tab in _tabs:
		items.append({
			"title": str(tab["title"]),
			"accent": tab["accent"],
			"closable": bool(tab["closable"]),
			"icon": str(tab.get("icon", "")),
		})
	_bar.call("set_tabs", items, _active)

## ── 关闭确认 / 退出 ────────────────────────────────────────────────

func _show_confirm(action: String, index: int = -1) -> void:
	_confirm_action = action
	_confirm_index = index
	if action == "quit":
		_confirm_title.text = "退出游戏？"
		_confirm_body.text = "本局尚未结束，退出程序将放弃本局（得分不计入最高分）"
		_confirm_ok.text = "放弃并退出"
	else:
		_confirm_title.text = "放弃本局？"
		_confirm_body.text = "本局尚未结束，关闭标签将放弃本局（得分不计入最高分）"
		_confirm_ok.text = "放弃并关闭"
	_confirm_root.visible = true
	# 确认框期间停用标签栏输入：页签走自绘 _input，仅靠 GUI 层遮挡拦不住点击。
	if _bar != null:
		_bar.call("set_input_enabled", false)

func _on_confirm_cancel() -> void:
	_confirm_root.visible = false
	_confirm_action = ""
	_confirm_index = -1
	if _bar != null:
		_bar.call("set_input_enabled", true)

func _on_confirm_accept() -> void:
	var action := _confirm_action
	var index := _confirm_index
	_confirm_root.visible = false
	_confirm_action = ""
	_confirm_index = -1
	if _bar != null:
		_bar.call("set_input_enabled", true)
	if action == "quit":
		get_tree().quit()
	elif action == "close" and index >= 0:
		_close_tab(index)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _game_in_progress():
			_show_confirm("quit")
		else:
			get_tree().quit()

## ── Toast ─────────────────────────────────────────────────────────

func show_toast(text: String) -> void:
	if _toast == null:
		return
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.text = text
	_toast.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_toast.visible = true
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.5)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.35)
	_toast_tween.tween_callback(func() -> void: _toast.visible = false)

## ── 快捷键：Ctrl+Tab / Ctrl+Shift+Tab / Ctrl+W / Ctrl+1..3 ─────────

func _shortcut_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if _confirm_root != null and _confirm_root.visible:
		return
	if event.is_action_pressed("tab_prev", false, true):
		_cycle(-1)
	elif event.is_action_pressed("tab_next", false, true):
		_cycle(1)
	elif event.is_action_pressed("tab_close", false, true):
		_on_tab_close(_active)
	elif event.is_action_pressed("tab_home", false, true):
		_activate(_find_kind("home"))
	elif event.is_action_pressed("tab_wordpack", false, true):
		var wi := _find_kind("wordpack")
		if wi >= 0:
			_activate(wi)
	elif event.is_action_pressed("tab_report", false, true):
		var ri := _find_kind("report")
		if ri >= 0:
			_activate(ri)
	elif event.is_action_pressed("tab_ai", false, true):
		open_ai_teacher()
	else:
		return
	get_viewport().set_input_as_handled()

func _cycle(dir: int) -> void:
	if _tabs.size() <= 1:
		return
	var idx := (_active + dir + _tabs.size()) % _tabs.size()
	_activate(idx)

## ── 页面级返回（Esc）──────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if _confirm_root != null and _confirm_root.visible:
		_on_confirm_cancel()
		get_viewport().set_input_as_handled()
		return
	if _active < 0 or _active >= _tabs.size():
		return
	var tab: Dictionary = _tabs[_active]
	var page: Node = tab["page"]
	if page != null and is_instance_valid(page) and page.has_method("on_page_back"):
		if bool(page.call("on_page_back")):
			get_viewport().set_input_as_handled()
			return
	# 游戏页的 Esc 语义（剧情跳过 / 结局返回）由游戏自己处理，壳层不抢。
	if str(tab["kind"]) == "game" or str(tab["kind"]) == "home":
		return
	_on_tab_close(_active)
	get_viewport().set_input_as_handled()

## ── 度量（随窗口高度缩放）─────────────────────────────────────────

func _update_metrics() -> void:
	var h := 720.0
	var vp := get_viewport()
	if vp != null:
		h = vp.get_visible_rect().size.y
	var s := clampf(h / 720.0, 1.0, SCALE_MAX)
	_bar_height = round(BAR_H_BASE * s)
	_tab_height = round(TAB_H_BASE * s)
	_font_size = int(round(float(FONT_BASE) * s))
	TabService.bar_height = _bar_height

func _on_viewport_resized() -> void:
	_update_metrics()
	if _bar != null:
		_bar.offset_bottom = _bar_height
		_bar.call("set_metrics", _bar_height, _tab_height, _font_size)
	if _toast != null:
		_toast.offset_top = _bar_height + 8.0
		_toast.offset_bottom = _bar_height + 46.0
		_toast.add_theme_font_size_override("font_size", _font_size)
	for tab in _tabs:
		var page: Node = tab["page"]
		if page != null and is_instance_valid(page) and page.has_method("on_metrics_changed"):
			page.call("on_metrics_changed", _bar_height)
