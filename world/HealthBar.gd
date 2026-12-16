class_name HealthBar
extends Node3D

## 角色头顶 3D 血条：一个始终朝向相机的进度条精灵 + 一行「当前/上限」数字。
## 全部由代码生成（Image → ImageTexture），不依赖任何外部贴图资源。
##
## 血量比例通过重绘整张 64x16 的贴图实现（底槽 + 边框 + 左对齐的血量填充），
## 改完贴图后调用 texture.update() 让渲染服务器重新上传。

## 血条贴图分辨率（宽 x 高，像素）。
const TEX_W: int = 64
const TEX_H: int = 16
## 边框厚度（像素）。
const BORDER: int = 2
## 每个像素对应的世界尺寸（决定血条在世界中的大小）。
const PIXEL_SIZE: float = 0.014
## 数字文字的字号与像素尺寸。
const TEXT_FONT_SIZE: int = 48
const TEXT_PIXEL_SIZE: float = 0.004

var _sprite: Sprite3D
var _label: Label3D
var _img: Image
var _tex: ImageTexture
var _flash_tween: Tween

func _ready() -> void:
	_img = Image.create(TEX_W, TEX_H, false, Image.FORMAT_RGBA8)
	_tex = ImageTexture.create_from_image(_img)

	_sprite = Sprite3D.new()
	_sprite.texture = _tex
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.pixel_size = PIXEL_SIZE
	_sprite.shaded = false
	_sprite.no_depth_test = true
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.render_priority = 4
	add_child(_sprite)

	_label = Label3D.new()
	_label.text = ""
	_label.font_size = TEXT_FONT_SIZE
	_label.pixel_size = TEXT_PIXEL_SIZE
	_label.outline_size = 8
	_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.shaded = false
	_label.position = Vector3(0.0, 0.17, 0.0)
	_label.render_priority = 5
	add_child(_label)

	EventBus.health_changed.connect(_on_health_changed)
	_refresh(GameManager.health, GameManager.max_health)

## 生命值变化：重绘血条并更新数字。
func _on_health_changed(new_health: int) -> void:
	_refresh(new_health, GameManager.max_health)

## 按当前/上限比例重绘整张血条贴图（底槽 + 边框 + 左对齐填充）。
func _refresh(current: int, maximum: int) -> void:
	if _img == null or _tex == null:
		return
	var ratio := 0.0
	if maximum > 0:
		ratio = clampf(float(current) / float(maximum), 0.0, 1.0)

	# 外框（近黑半透明）
	_img.fill(Color(0.04, 0.04, 0.06, 0.85))
	# 槽底（深灰）
	_img.fill_rect(Rect2i(BORDER, BORDER, TEX_W - BORDER * 2, TEX_H - BORDER * 2), Color(0.16, 0.16, 0.2, 0.85))
	# 血量填充（从左边缘向右生长）
	var inner_w: int = TEX_W - BORDER * 2
	var fill_w: int = int(round(float(inner_w) * ratio))
	if fill_w > 0:
		_img.fill_rect(Rect2i(BORDER, BORDER, fill_w, TEX_H - BORDER * 2), color_for_ratio(ratio))
	_tex.update(_img)

	if _label != null:
		_label.text = "%d/%d" % [current, maximum]

## 血量比例对应的填充色：绿 → 黄 → 红（HUD 生命条复用同一套配色）。
static func color_for_ratio(ratio: float) -> Color:
	if ratio > 0.6:
		return Color(0.25, 0.85, 0.3)
	if ratio > 0.3:
		return Color(0.95, 0.8, 0.15)
	return Color(0.9, 0.2, 0.18)

## 受击反馈：整条血条闪红 0.25 秒。
func flash() -> void:
	if _sprite == null or _label == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	var hot := Color(1.8, 0.3, 0.25)
	_flash_tween = create_tween()
	_flash_tween.set_parallel(true)
	_flash_tween.tween_property(_sprite, "modulate", hot, 0.06).set_delay(0.0)
	_flash_tween.tween_property(_sprite, "modulate", Color(1.0, 1.0, 1.0, 0.95), 0.19).set_delay(0.06)
	_flash_tween.tween_property(_label, "modulate", hot, 0.06).set_delay(0.0)
	_flash_tween.tween_property(_label, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.19).set_delay(0.06)
