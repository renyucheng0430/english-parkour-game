class_name AdBanner
extends Control

## 平台跳跃场景顶部广告横幅。
## 进入「平台跳跃」地图时出现，横幅右上角有一个「×」按钮，点击即关闭。
## 纯代码构建，不依赖任何贴图 / 字体资源；关闭时不影响任何游戏逻辑（不暂停、不改分数）。
##
## 交互约定：
## - 只有右上角「×」能关闭横幅；点击横幅本体不跳转、不触发任何游戏逻辑。
## - 横幅本体与文案全部 MOUSE_FILTER_IGNORE，不吞掉场景里其它 UI 的点击
##   （Godot 官方文档：父控件设为 IGNORE 时子控件仍可接收鼠标输入，故「×」仍可点）。
## - 不做任何自动隐藏（不计时消失），横幅只能由「×」关闭。

## 广告文案（逐字照抄需求原文）。
const TITLE_TEXT := "《蛋仔派对》风格平台跳跃地图制作完成"
const BODY_TEXT := "快去体验吧！点击即可进入，右上角有个叉，点击可关闭。"

## 横幅宽度 / 高度（像素）与距离屏幕顶部的偏移（像素）。
const BANNER_WIDTH := 860.0
const BANNER_HEIGHT := 96.0
const TOP_OFFSET := 20.0
## 窄窗口下左右两侧需要让出的宽度（像素）：
## 左侧避开 HUD 分数 / 生命 / 血条一列（文字最宽到 x≈265），右侧避开背包 / 商城按钮栏（x=vp_w-240 起）。
## 视口 ≥1388 宽时按规格 860 宽显示；工程默认 1152×648 时收窄到 624，两侧控件都不被遮挡。
## 若需严格固定 860，把这两个常量都改成 0 即可。
const RESERVE_LEFT := 280.0
const RESERVE_RIGHT := 248.0
## 横幅最小宽度（像素）：标题 19 个全角字 * 24px ≈ 456 + 描边 6 + 内边距 82 → 约 544，576 留余量。
const MIN_WIDTH := 576.0
## 极窄窗口下的最小屏幕边距（像素），保证横幅不溢出屏幕。
const SCREEN_MARGIN := 48.0

## 右上角关闭按钮。
var _close_btn: Button
## 防止重复关闭（按钮双击时 guard）。
var _dismissed := false
## 当前已应用的顶部安全区（标签栏高度）：窗口缩放时按新值重新摆放。
var _safe_top: float = 0.0

func _ready() -> void:
	_safe_top = TabService.safe_top()
	# 横幅不抢键盘焦点，避免玩家按键被吞掉。
	focus_mode = Control.FOCUS_NONE
	# 横幅本体不接收鼠标事件（只有叉按钮可点），不阻挡场景里其它 UI。
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_apply_layout()
	_build_plate()
	_build_close_button()

	# 窗口尺寸变化时重新摆放（始终顶部居中，窄窗口自动收窄）。
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_apply_layout):
		vp.size_changed.connect(_apply_layout)

## 摆放横幅：左右锚点都锁 0.5，用 offset 左右各展开半个宽度实现水平居中。
## 注意：不要改用 set_anchors_and_offsets_preset(PRESET_CENTER) 再设最小尺寸，
## 那样容易出现底板偏右、文字被裁切的历史 bug。
func _apply_layout() -> void:
	# 父区域宽度就是横幅锚点参照的宽度，用它算可用宽度，保证不溢出屏幕。
	# 注意：只能用 get_parent_area_size()，get_parent_anchorable_rect() 未暴露给脚本。
	var parent_w := get_parent_area_size().x
	# 规格宽度 860；窗口不够宽时收窄，避免压住左上角 HUD 分数与右上角背包 / 商城按钮。
	var width := clampf(parent_w - RESERVE_LEFT - RESERVE_RIGHT, MIN_WIDTH, BANNER_WIDTH)
	width = minf(width, maxf(240.0, parent_w - SCREEN_MARGIN))

	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.0
	anchor_bottom = 0.0
	var top := TOP_OFFSET + _safe_top
	offset_left = -width * 0.5
	offset_right = width * 0.5
	offset_top = top
	offset_bottom = top + BANNER_HEIGHT
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_END

## 标签栏高度变化（窗口缩放）：记录新的安全区并重新摆放横幅。
func apply_safe_top(bar_h: float) -> void:
	_safe_top = bar_h
	_apply_layout()

## 底板：深色半透明圆角面板 + 白色描边，内含标题与正文两行文字。
func _build_plate() -> void:
	var plate := PanelContainer.new()
	# 显式写死四边锚点铺满横幅（不用 PRESET_CENTER，避免底板偏移 / 文字裁切的历史 bug）。
	plate.anchor_left = 0.0
	plate.anchor_top = 0.0
	plate.anchor_right = 1.0
	plate.anchor_bottom = 1.0
	plate.offset_left = 0.0
	plate.offset_top = 0.0
	plate.offset_right = 0.0
	plate.offset_bottom = 0.0
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.08, 0.16, 0.86)
	style.set_corner_radius_all(12)
	style.set_border_width_all(2)
	style.border_color = Color(1.0, 1.0, 1.0, 0.72)
	# 右侧留白给「×」按钮，文字不会压到按钮下面。
	# 用属性赋值而不是 set_content_margin(SIDE_LEFT, ...)，避免依赖全局 Side 枚举常量。
	style.content_margin_left = 24.0
	style.content_margin_top = 10.0
	style.content_margin_right = 58.0
	style.content_margin_bottom = 10.0
	plate.add_theme_stylebox_override("panel", style)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var title := Label.new()
	title.text = TITLE_TEXT
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", PartyTheme.STRAWBERRY)
	title.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.55))
	title.add_theme_constant_override("outline_size", 3)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(title)

	var body := Label.new()
	body.text = BODY_TEXT
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_theme_font_size_override("font_size", 17)
	body.add_theme_color_override("font_color", Color(0.94, 0.94, 1.0, 1.0))
	body.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.45))
	body.add_theme_constant_override("outline_size", 3)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(body)

	plate.add_child(box)
	add_child(plate)

## 右上角「×」关闭按钮：半透明深底 + 白字，hover 略亮。
func _build_close_button() -> void:
	_close_btn = Button.new()
	_close_btn.text = "×"
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.custom_minimum_size = Vector2(32, 32)
	_close_btn.add_theme_font_size_override("font_size", 16)
	_close_btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
	_close_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	_close_btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.9, 0.95, 1.0))

	_close_btn.add_theme_stylebox_override("normal", _make_close_box(Color(0.20, 0.16, 0.28, 0.55)))
	_close_btn.add_theme_stylebox_override("hover", _make_close_box(Color(0.38, 0.28, 0.48, 0.80)))
	_close_btn.add_theme_stylebox_override("pressed", _make_close_box(Color(0.55, 0.30, 0.42, 0.90)))

	# 贴在横幅右上角（相对横幅自身右上角内缩 10px / 8px）。
	_close_btn.anchor_left = 1.0
	_close_btn.anchor_right = 1.0
	_close_btn.anchor_top = 0.0
	_close_btn.anchor_bottom = 0.0
	_close_btn.offset_left = -42.0
	_close_btn.offset_right = -10.0
	_close_btn.offset_top = 8.0
	_close_btn.offset_bottom = 40.0
	_close_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_close_btn.grow_vertical = Control.GROW_DIRECTION_END

	_close_btn.pressed.connect(dismiss)
	add_child(_close_btn)

## 关闭按钮的底板样式：半透明深底 + 白描边 + 圆角。
func _make_close_box(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(1)
	sb.border_color = Color(1.0, 1.0, 1.0, 0.60)
	return sb

## 关闭广告横幅（右上角叉按钮调用）。
## 只隐藏自身，不触发任何游戏逻辑（不暂停、不改分数）。
func dismiss() -> void:
	if _dismissed:
		return
	_dismissed = true
	visible = false
	queue_free()
