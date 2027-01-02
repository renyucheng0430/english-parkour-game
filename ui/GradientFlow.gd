extends Control

## 流光滑条：一条会缓慢「流动」的霓虹渐变细线（标签栏底边、页面标题分隔线共用）。
##
## 实现：把宽度切成 SEGMENTS 段，每段按相位取样渐变颜色逐帧重画。
## 成本极低（每次 _draw 只画 ~48 个小矩形，高度 2~3px），不用 shader、不依赖贴图，
## headless / 软渲染下同样稳定；页面被切走时壳层会把该页 process_mode 置 DISABLED，
## 本控件随之停帧，不会在后台空转。

## 分段数：48 段在 1280~2560 宽下都看不出台阶，且绘制量可忽略。
const SEGMENTS := 48

## 渐变颜色（首尾会自动接回，形成循环）。
var colors: PackedColorArray = PackedColorArray()
## 流动速度：每秒相位推进量（0.16 ≈ 6 秒走完一轮，足够克制）。
var speed: float = 0.16
## 两端 alpha 渐隐（默认关闭：颜色表首尾同色时本身就是无缝循环）。
var edge_fade: bool = false
## 整体亮度。
var intensity: float = 1.0

var _t: float = 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if colors.is_empty():
		# 首尾同为青色 → 循环无缝；中间紫 / 品红，与标题、卡片顶条同一套霓虹三色。
		colors = PackedColorArray([
			Color(0.36, 0.94, 1.0), Color(0.66, 0.53, 1.0),
			Color(1.0, 0.42, 0.84), Color(0.36, 0.94, 1.0)])
	queue_redraw()

func _process(delta: float) -> void:
	_t = fposmod(_t + delta * speed, 1.0)
	queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 4.0 or h <= 0.0 or colors.is_empty():
		return
	var seg_w := w / float(SEGMENTS)
	for i in SEGMENTS:
		var f := fposmod(float(i) / float(SEGMENTS) + _t, 1.0)
		var c := _sample(f)
		c.a *= intensity
		if edge_fade:
			c.a *= sin(f * PI)
		draw_rect(Rect2(float(i) * seg_w, 0.0, seg_w + 1.0, h), c)

## 循环取样：把 f∈[0,1) 映射到「首尾相接」的颜色环上，避免循环处出现色带跳变。
func _sample(f: float) -> Color:
	var n := colors.size()
	if n == 1:
		return colors[0]
	var x := f * float(n)
	var i := int(floor(x)) % n
	var j := (i + 1) % n
	return colors[i].lerp(colors[j], x - floor(x))
