class_name PartyTheme
extends RefCounted

## 《蛋仔派对》风格派对糖果主题层：马卡龙色常量、调色板、材质与倒角积木，全程序化生成。
## 所有颜色明亮通透（各分量 ≥0.45），禁止灰黑 / 暗紫 / 土褐 / 暗红。

# ---- 基础色（每个单独声明 const） ----
const CREAM      := Color(1.00, 0.97, 0.88)  # 纯白描边
const STRAWBERRY := Color(1.00, 0.63, 0.75)  # 草莓粉
const PEACH      := Color(1.00, 0.78, 0.58)  # 蜜桃橙
const LEMON      := Color(1.00, 0.94, 0.58)  # 柠檬黄
const MINT       := Color(0.62, 0.94, 0.80)  # 薄荷绿
const SKY        := Color(0.58, 0.84, 1.00)  # 天空蓝
const LAVENDER   := Color(0.80, 0.72, 1.00)  # 薰衣草紫
const GRAPE      := Color(0.72, 0.60, 0.96)  # 葡萄紫（偏亮）
const CHOCO      := Color(0.66, 0.52, 0.48)  # 偏浅的可可奶棕（非深褐）
const WHITE      := Color(1.00, 1.00, 1.00)  # 纯白
# 平台叙事专用新色（全部明亮通透，禁止灰黑 / 脏暗）：星金 / 霓虹粉 / 明亮暮蓝 / 星河亮紫。
const STARLIGHT  := Color(1.00, 0.96, 0.72)  # 星金（暖亮）
const NEON_PINK  := Color(1.00, 0.55, 0.86)  # 霓虹粉
const TWILIGHT   := Color(0.72, 0.78, 1.00)  # 明亮暮蓝（夜色但通透）
const GALAXY     := Color(0.82, 0.70, 1.00)  # 星河薰衣草（亮紫）

## 固定顺序的马卡龙糖色轮，供 wheel() / 气球 / 彩虹拱门取色。
const CANDY: Array[Color] = [
	STRAWBERRY, PEACH, LEMON, MINT, SKY, LAVENDER, GRAPE,
]

# ---- 静态缓存（避免重复 new） ----
static var _candy_cache: Dictionary = {}
static var _glossy_cache: Dictionary = {}
static var _bevel_cache: Dictionary = {}


## 循环取糖色，负索引安全（posmod）。
static func wheel(i: int) -> Color:
	var idx: int = posmod(i, CANDY.size())
	return CANDY[idx]


## 平台三段叙事分段：0-15 云海乐园 / 16-31 星光烟花 / 32-47 星河未来。
static func platform_stage(i: int) -> int:
	if i < 16:
		return 0
	if i < 32:
		return 1
	return 2


## 平台叙事分段主色：草莓柠檬 → 蜜桃金 / 霓虹粉 → 薰衣草紫 / 天空蓝 / 星金。
## 全部为明亮糖果色，无灰黑脏暗。
static func platform_stage_color(i: int) -> Color:
	match platform_stage(i):
		0:
			return STRAWBERRY.lerp(LEMON, 0.35)
		1:
			return NEON_PINK.lerp(STARLIGHT, 0.30)
		_:
			return GALAXY.lerp(SKY, 0.35)


## 四套明亮子主题；未知 id 一律回退 grass「糖果乐园」。
static func palette(map_id: String) -> Dictionary:
	var p: Dictionary = {
		"balloon": CANDY.slice(0, 6),
	}
	match map_id:
		"snow":  # 「薄荷冰堡」
			p["deck"]       = SKY.lerp(WHITE, 0.10)        # 天空蓝（饱和）
			p["deck_alt"]   = MINT
			p["trim"]       = WHITE                         # 纯白描边
			p["rail"]       = LAVENDER
			p["rail_alt"]   = SKY
			p["sky_top"]    = SKY.lerp(WHITE, 0.15)        # 亮天蓝
			p["sky_bottom"] = WHITE.lerp(CREAM, 0.15)      # 近白
			p["fog"]        = SKY.lerp(WHITE, 0.55)        # 淡冰蓝
			p["light"]      = Color(0.94, 0.98, 1.00)      # 冷白
			p["accent"]     = MINT
		"volcano":  # 「蜜桃火山」：无暗红 / 黑 / 熔岩褐
			p["deck"]       = PEACH
			p["deck_alt"]   = LEMON.lerp(CREAM, 0.35)      # 奶油黄
			p["trim"]       = WHITE
			p["rail"]       = STRAWBERRY
			p["rail_alt"]   = LEMON
			p["sky_top"]    = PEACH.lerp(STRAWBERRY, 0.5)  # 蜜桃粉
			p["sky_bottom"] = LEMON.lerp(CREAM, 0.4)       # 奶油黄
			p["fog"]        = PEACH.lerp(WHITE, 0.45)      # 淡桃色
			p["light"]      = CREAM                         # 暖白
			p["accent"]     = STRAWBERRY
		"space":  # 「星糖梦境」：无深黑紫
			p["deck"]       = LAVENDER.lerp(GRAPE, 0.15)
			p["deck_alt"]   = GRAPE.lerp(LAVENDER, 0.15)      # 亮葡萄紫
			p["trim"]       = WHITE
			p["rail"]       = SKY
			p["rail_alt"]   = STRAWBERRY
			p["sky_top"]    = LAVENDER.lerp(WHITE, 0.4)    # 淡薰衣草
			p["sky_bottom"] = CREAM                         # 奶白
			p["fog"]        = LAVENDER.lerp(WHITE, 0.5)    # 淡紫
			p["light"]      = CREAM                         # 暖白
			p["accent"]     = GRAPE
		"platform":  # 「跳跳糖乐园」三段叙事：云海乐园 → 星光烟花 → 星河未来
			p["deck"]       = STRAWBERRY.lerp(WHITE, 0.10) # 草莓柠檬糖砖
			p["deck_alt"]   = LEMON
			p["trim"]       = WHITE
			p["rail"]       = MINT
			p["rail_alt"]   = NEON_PINK
			p["sky_top"]    = SKY.lerp(WHITE, 0.10)        # 晴朗蓝天（第 1 段）
			p["sky_bottom"] = CREAM
			p["fog"]        = SKY.lerp(CREAM, 0.55)
			p["light"]      = CREAM
			p["accent"]     = NEON_PINK
			# 天穹着色器用：随进度从晴朗蓝天渐变到明亮星河夜空（仍保持糖果明亮，无灰黑）。
			p["sky_night_top"]    = TWILIGHT.lerp(GALAXY, 0.45)
			p["sky_night_bottom"] = LAVENDER.lerp(WHITE, 0.45)
		_:  # "grass"「糖果乐园」及任何未知 id 的回退
			p["deck"]       = STRAWBERRY.lerp(WHITE, 0.08) # 草莓粉（饱和）
			p["deck_alt"]   = LEMON
			p["trim"]       = WHITE
			p["rail"]       = MINT
			p["rail_alt"]   = STRAWBERRY
			p["sky_top"]    = SKY
			p["sky_bottom"] = CREAM                         # 奶白
			p["fog"]        = SKY.lerp(CREAM, 0.55)        # 淡奶蓝
			p["light"]      = CREAM                         # 暖白
			p["accent"]     = STRAWBERRY
	return p


## 糖果哑光材质。albedo 恒等于 col —— candy(Color.WHITE, ...) 必为纯白 (1,1,1)，
## MultiMesh 实例色（vertex_color_use_as_albedo）才不会串色。emission 很弱。
static func candy(col: Color, emission: float = 0.12) -> StandardMaterial3D:
	var key: String = col.to_html() + "|" + str(emission)
	if _candy_cache.has(key):
		return _candy_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission = col
	m.emission_energy = emission * 0.5
	m.roughness = 0.5
	m.metallic = 0.0
	_candy_cache[key] = m
	return m


## 果冻 / 糖霜高光材质：更光滑、轻微自发光。
static func glossy(col: Color) -> StandardMaterial3D:
	var key: String = col.to_html()
	if _glossy_cache.has(key):
		return _glossy_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission = col
	m.emission_energy = 0.08
	m.roughness = 0.25
	m.metallic = 0.0
	_glossy_cache[key] = m
	return m


## 圆润倒角积木：对细分 BoxMesh 顶点做「box SDF 圆角化」映射，返回带法线、正面朝外的 ArrayMesh。
## 面内点保持原位且法线朝外，边/角点被拉到圆角球面；相邻面同位置顶点结果一致，无裂缝。
static func bevel_box(size: Vector3, bevel: float) -> ArrayMesh:
	# 量化 key，消除浮点抖动导致的缓存失效。
	var qs: Vector3 = size.snapped(Vector3.ONE * 0.001)
	var qb: float = roundf(bevel * 1000.0) * 0.001
	var key: String = str(qs) + "|" + str(qb)
	if _bevel_cache.has(key):
		return _bevel_cache[key]

	var h: Vector3 = size * 0.5
	var minh: float = minf(h.x, minf(h.y, h.z))
	var b: float = clampf(bevel, 0.001, minh * 0.999)
	var inner: Vector3 = h - Vector3.ONE * b

	var box := BoxMesh.new()
	box.size = size
	box.subdivide_width = 6
	box.subdivide_height = 6
	box.subdivide_depth = 6
	var arrays: Array = box.surface_get_arrays(0)

	var out := ArrayMesh.new()
	var verts: PackedVector3Array
	if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
		verts = arrays[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		# 降级：取不到有效顶点数据，直接用原始 box arrays 生成等价 ArrayMesh（无倒角）。
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_bevel_cache[key] = out
		return out

	var count: int = verts.size()
	var raw_n = arrays[Mesh.ARRAY_NORMAL] if arrays.size() > Mesh.ARRAY_NORMAL else null
	var normals: PackedVector3Array
	if raw_n is PackedVector3Array and raw_n.size() == count:
		normals = raw_n
	else:
		normals = PackedVector3Array()
		normals.resize(count)

	for i in range(count):
		var v: Vector3 = verts[i]
		var c := Vector3(
			clampf(v.x, -inner.x, inner.x),
			clampf(v.y, -inner.y, inner.y),
			clampf(v.z, -inner.z, inner.z))
		var d: Vector3 = v - c
		var n: Vector3 = d.normalized() if d.length_squared() > 1e-12 else Vector3.UP
		verts[i] = c + n * b
		normals[i] = n

	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_bevel_cache[key] = out
	return out
