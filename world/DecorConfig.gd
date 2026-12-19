class_name DecorConfig
extends RefCounted

## 环境装饰的可调参数集中地（纯装饰：无碰撞体、不扣血、不影响换道/难度）。
## 想调整密度/开关/远景强度/粒子数量，只需改这里的常量，无需翻各生成脚本。
## 所有装饰物共享同一份程序化生成的贴图与网格/材质，避免每物件新建资源。

## 总开关：false 时完全不生成任何装饰（零 draw call 增量）。
const ENABLED: bool = true
## 装饰物全局密度倍率（最终密度 = 此值 × 地图 decor_density × 地图 density_mult）。
const DENSITY: float = 1.0
## 背景层总开关（远/中/近山脊、云带、极光、星云、地平线雾带）。
const BG_ENABLED: bool = true
## 背景画质档（1.0 全量 / 0.85 去掉可选层 / 0.6 再砍最内侧山脊）。
## 低配设备（集成显卡、移动端）建议 0.6~0.85：背景层固定 3~5 个 draw call，降档后更省。
const BG_QUALITY: float = 1.0
## 背景圆柱环带的圆周分段数：64 段在 1280~4K 下轮廓足够顺滑，降到 32 可再省一半顶点。
const BG_RADIAL_SEGMENTS: int = 64
## 环境粒子开关（落叶/雪花/火星/星尘）。
const PARTICLES_ENABLED: bool = true
## 沿跑道旗帜装饰开关。
const FLAGS_ENABLED: bool = true
## 每段跑道两侧装饰物的基础数量（两侧合计，乘密度后取整，上限 16）。
const SIDE_PROPS_PER_SEG: int = 6
## 环境粒子数量（GPUParticles3D，单 draw call）。
const PARTICLE_COUNT: int = 120
## 旗帜出现的段间隔（每 N 段在一侧立一面旗）。
const FLAG_EVERY: int = 2
## 装饰离跑道边缘的最小水平间距（米）：保证不贴脸、不遮挡前方障碍物视线。
const CLEARANCE: float = 2.5
## 装饰物向外延伸的最大距离（米）：控制装饰带宽度，避免过散。
const SPREAD: float = 14.0
## 中景大地标出现间隔（每 N 段错峰放置一个）：体量大、远处可见，营造主题地标。
const LANDMARK_MID_EVERY: int = 7
## 近景小品每段出现的基础概率（0~1）：跑道外侧 12~30m 处的小型点缀。
const LANDMARK_NEAR_CHANCE: float = 0.5
## 每段近景小品的数量上限（避免拥挤）。
const LANDMARK_MAX_NEAR_PER_SEG: int = 2
## 精灵贴片草丛开关（Sprite3D，透明贴片，始终朝向相机）。
const SPRITES_ENABLED: bool = true
## 精灵贴片每段出现的基础概率（0~1）。
const SPRITE_CHANCE: float = 0.55
## 精灵贴片每段数量上限。
const SPRITE_MAX_PER_SEG: int = 3

## 程序化生成的贴图缓存（运行时一次生成，全部装饰共享）。
static var _noise_tex: ImageTexture
static var _assets_ready: bool = false
## 跑道主题表面贴图缓存（按 map_id）。
static var _track_tex_cache: Dictionary = {}
## 通用外部贴图缓存（按路径；缺失缓存 null，避免重复 IO）。
static var _tex_cache: Dictionary = {}
## 黑底精灵贴图缓存（已抠出透明通道，按路径）。
static var _sprite_cache: Dictionary = {}

## 按路径加载一张外部贴图；缺失返回 null（调用方需自行退化）。
static func get_texture(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			t = res
	_tex_cache[path] = t
	return t

## 依次尝试 png/jpg/jpeg/webp，返回第一个命中的贴图；全缺失返回 null。
static func get_texture_any(base: String) -> Texture2D:
	for ext in [".png", ".jpg", ".jpeg", ".webp"]:
		var t := get_texture(base + ext)
		if t != null:
			return t
	return null

## 加载「黑底」精灵图并键出透明通道（AI 生图多为黑底 jpg）。
## 用亮度做软过渡，避免硬边锯齿；默认缩到 256px 以内，逐像素处理不至于卡顿。
static func sprite_texture(base: String, max_side: int = 256) -> Texture2D:
	var path := ""
	for ext in [".png", ".jpg", ".jpeg", ".webp"]:
		if ResourceLoader.exists(base + ext):
			path = base + ext
			break
	if path == "":
		return null
	if _sprite_cache.has(path):
		return _sprite_cache[path]
	var tex := get_texture(path)
	if tex == null:
		_sprite_cache[path] = null
		return null
	var img := tex.get_image()
	if img == null:
		# 无 CPU 图像可读（极少见）：直接返回原图，退化为不透明贴片。
		_sprite_cache[path] = tex
		return tex
	img = img.duplicate()
	var w := img.get_width()
	var h := img.get_height()
	var longest: int = maxi(w, h)
	if longest > max_side:
		var s := float(max_side) / float(longest)
		img.resize(maxi(1, int(float(w) * s)), maxi(1, int(float(h) * s)), Image.INTERPOLATE_BILINEAR)
		w = img.get_width()
		h = img.get_height()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var lum: float = maxf(c.r, maxf(c.g, c.b))
			# 黑底键出：亮度低于 0.04 全透明，0.04~0.22 之间软过渡。
			var a: float = clampf((lum - 0.04) / 0.18, 0.0, 1.0)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	var out := ImageTexture.create_from_image(img)
	_sprite_cache[path] = out
	return out

static func ensure_assets() -> void:
	if _assets_ready:
		return
	_assets_ready = true
	_noise_tex = _make_noise_texture()

static func noise_texture() -> ImageTexture:
	ensure_assets()
	return _noise_tex

## 按地图主题返回一张可平铺的跑道表面贴图（运行时生成一次并缓存）。
static func track_texture(map_id: String) -> Texture2D:
	if _track_tex_cache.has(map_id):
		return _track_tex_cache[map_id]
	# 优先用外部高清可平铺贴图；缺失时退化到程序化生成。
	var ext := get_texture_any("res://assets/images/textures/track_" + map_id)
	if ext != null:
		_track_tex_cache[map_id] = ext
		return ext
	var tex := _make_track_texture(map_id)
	_track_tex_cache[map_id] = tex
	return tex

## 生成 128x128 可平铺的主题跑道贴图。
## 用噪点做基础质感，再叠加主题特征（火山裂纹 / 星际网格 / 冰雪裂纹 / 草地泥点）。
static func _make_track_texture(map_id: String) -> ImageTexture:
	var size := 128
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.06
	var base: Color
	match map_id:
		"snow":
			base = Color(0.86, 0.90, 0.97)
		"volcano":
			base = Color(0.17, 0.12, 0.11)
		"space":
			base = Color(0.15, 0.13, 0.22)
		_:
			base = Color(0.40, 0.33, 0.23)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var c := base
			match map_id:
				"snow":
					c = base.lightened((n - 0.5) * 0.14)
				"volcano":
					c = base.lightened((n - 0.5) * 0.18)
				"space":
					c = base.lightened((n - 0.5) * 0.20)
				_:
					# 草地：噪点带一点绿意，模拟泥径上的苔痕。
					c = base.lerp(Color(0.30, 0.42, 0.24), n * 0.35)
			img.set_pixel(x, y, c)
	# 主题特征叠加。
	match map_id:
		"volcano":
			# 发光裂纹：几条斜向的橙红折线。
			for i in 7:
				var x0 := (i * 41) % size
				var y0 := (i * 67) % size
				for t in size:
					var xx := (x0 + t) % size
					var yy := (y0 + int(t * 1.4)) % size
					img.set_pixel(xx, yy, Color(1.0, 0.45, 0.12))
		"space":
			# 科技网格：每隔 16 像素一条冷蓝细线。
			var grid := Color(0.28, 0.52, 0.78)
			for gx in range(0, size, 16):
				for y in size:
					img.set_pixel(gx, y, grid)
			for gy in range(0, size, 16):
				for x in size:
					img.set_pixel(x, gy, grid)
		"snow":
			# 冰裂纹：几条淡蓝折线。
			for i in 5:
				var x0 := (i * 31) % size
				for t in size:
					var xx := (x0 + t) % size
					var yy := int(t * 0.7) % size
					img.set_pixel(xx, yy, Color(0.62, 0.78, 0.92))
		_:
			# 草地：撒一些深色泥点。
			for i in 120:
				var px := (i * 53 + 7) % size
				var py := (i * 29 + 11) % size
				img.set_pixel(px, py, Color(0.26, 0.20, 0.13))
	return ImageTexture.create_from_image(img)

## 生成一张 64x64 可平铺灰度噪点贴图，用作叶面/岩石/冰晶的表面细节。
## 通过材质 albedo_color 染色，实现「一张贴图 + 多主题色」的复用。
static func _make_noise_texture() -> ImageTexture:
	var size := 64
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 5.5
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var v := int(clamp(n * 255.0, 0.0, 255.0))
			img.set_pixel(x, y, Color(v / 255.0, v / 255.0, v / 255.0, 1.0))
	return ImageTexture.create_from_image(img)
