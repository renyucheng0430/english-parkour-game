class_name BackgroundTheme
extends RefCounted

## 跑酷地图背景的单一数据源：环境（雾/曝光/环境光）与背景层（远/中/近山脊、地平线雾带、
## 云带、极光、星云、星球）的全部美术参数。**纯视觉，不参与任何玩法/碰撞判定。**
##
## 结构
##   * bands()      —— 圆柱环带：山脊 + 地平线雾带。360° 环绕玩家，贴图沿 uv.x 整数重复，
##                     左右天然无缝；任何宽高比（16:9 / 21:9 / 平板竖屏）都不会露边。
##   * sky_quads()  —— 天空元素：云带 / 极光 / 星云 / 岩浆辉光。用一圈朝向相机的软边贴片，
##                     没有圆柱上下缘的硬边，云层看起来是一朵朵云而不是一圈"墙"。
##   * orbiters()   —— 远处星球（仅星际）。
##   * env()        —— 每张地图的雾浓度、雾对天空的影响、曝光/饱和度、环境光与主光强度。
##
## 颜色约定：一律从 MapConfig 调色板（fog_color / sky_bottom）推导，保证背景与跑道、
## 两侧装饰同色系；四张图的冷暖关系不串味。远景贴图本身是灰度，运行时按层染色（tint）。
## 所有背景材质 unshaded + disable_fog：远景自带"大气透视色"，不会被场景雾二次洗白。

const BG_DIR := "res://assets/images/background/"

## 地平线雾带颜色（赛道下方与远景之间的过渡色，避免「跑道浮在虚空」）。
static func _ground_haze(map_id: String) -> Color:
	match map_id:
		"snow":
			return Color(0.82, 0.89, 0.98)
		"volcano":
			return Color(0.42, 0.15, 0.09)
		"space":
			return Color(0.26, 0.18, 0.48)
		_:
			return Color(0.60, 0.74, 0.56)

## 环境参数（雾、曝光、环境光、主光、天空旋转）。
## 旧版四张图共用同一套雾/环境光，且 fog_sky_affect 默认为 1.0，把全景天空盒整片洗成雾色；
## 这里按地图分别给雾对天空的影响权重，保留天空盒里的云层 / 星云 / 极光。
static func env(map: MapConfig) -> Dictionary:
	var base := {
		"fog_density": 0.0035,
		"fog_sky_affect": 0.15,
		"fog_sun_scatter": 0.0,
		"ambient_color": Color(0.55, 0.60, 0.72),
		"ambient_energy": 0.55,
		"light_energy": 1.0,
		"sky_rotation": 0.0,
		"tonemap_exposure": 1.0,
		"saturation": 1.0,
		"contrast": 1.0,
	}
	if map == null:
		return base
	match map.id:
		"grass":
			base["fog_density"] = 0.0021
			base["fog_sky_affect"] = 0.10
			base["fog_sun_scatter"] = 0.15
			base["ambient_color"] = Color(0.62, 0.70, 0.62)
			base["ambient_energy"] = 0.55
			base["light_energy"] = 1.05
			base["sky_rotation"] = 0.0
			base["saturation"] = 1.06
		"snow":
			base["fog_density"] = 0.0027
			base["fog_sky_affect"] = 0.16
			base["fog_sun_scatter"] = 0.05
			base["ambient_color"] = Color(0.68, 0.76, 0.88)
			base["ambient_energy"] = 0.62
			base["light_energy"] = 1.0
			base["sky_rotation"] = 0.6
			base["tonemap_exposure"] = 1.02
			base["saturation"] = 1.02
		"volcano":
			base["fog_density"] = 0.0030
			base["fog_sky_affect"] = 0.32
			base["fog_sun_scatter"] = 0.55
			base["ambient_color"] = Color(0.58, 0.34, 0.28)
			base["ambient_energy"] = 0.50
			base["light_energy"] = 1.0
			base["sky_rotation"] = -0.4
			base["tonemap_exposure"] = 0.96
			base["saturation"] = 1.10
			base["contrast"] = 1.04
		"space":
			base["fog_density"] = 0.0009
			base["fog_sky_affect"] = 0.0
			base["fog_sun_scatter"] = 0.0
			base["ambient_color"] = Color(0.48, 0.42, 0.72)
			base["ambient_energy"] = 0.44
			base["light_energy"] = 0.85
			base["sky_rotation"] = 1.1
			base["saturation"] = 1.08
	return base

## 圆柱环带（山脊 + 地平线雾带）。每项字段：
##   tex      贴图路径（缺失则跳过该层）
##   radius   环带半径（米）
##   bottom   环带底边的世界 y
##   height   环带高度
##   repeat   贴图沿圆周重复次数（整数，保证无缝）
##   tint     albedo 染色（含 alpha，控制整体浓度）
##   spin     每前进 1 米环带绕玩家旋转的弧度（远景视差）
##   additive 是否加色混合
##   optional 低配画质下是否可裁掉
static func bands(map_id: String, fog_color: Color, sky_bottom: Color) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var haze: Color = fog_color
	var ground: Color = _ground_haze(map_id).lerp(sky_bottom, 0.22)
	var is_space: bool = map_id == "space"

	# ---- 地平线雾带：从画面下方一直铺到地平线，收掉「跑道悬空」的空洞 ----
	# 星际没有地面，用低浓度星尘雾代替，避免出现一条"假地面"。
	out.append(_band(BG_DIR + "horizon_gradient.png", 430.0, -300.0, 306.0, 1,
			Color(ground.r, ground.g, ground.b, 0.55 if is_space else 0.95),
			0.0, false, false))

	match map_id:
		"space":
			# 星际没有「地面山脊」：纵深交给 sky_quads() 的星云/碎岩 + orbiters() 的星球
			pass
		"volcano":
			# 三层火山脊：越近越黑，越远越被橙红雾吞掉
			out.append(_band(BG_DIR + "ridge_volcano_b.png", 360.0, -24.0, 112.0, 4,
					haze.lerp(Color(0.55, 0.22, 0.16), 0.45), 0.00005, false, false))
			out.append(_band(BG_DIR + "ridge_volcano_a.png", 250.0, -18.0, 90.0, 5,
					Color(0.36, 0.14, 0.10, 0.98), 0.00012, false, false))
			out.append(_band(BG_DIR + "ridge_volcano_b.png", 160.0, -12.0, 44.0, 6,
					Color(0.19, 0.08, 0.06, 1.0), 0.00024, false, false))
		"snow":
			out.append(_band(BG_DIR + "ridge_snow_b.png", 370.0, -24.0, 92.0, 4,
					Color(0.82, 0.90, 1.0, 0.85), 0.00005, false, false))
			out.append(_band(BG_DIR + "ridge_snow_a.png", 255.0, -18.0, 64.0, 5,
					Color(0.66, 0.78, 0.96, 0.94), 0.00012, false, false))
			out.append(_band(BG_DIR + "ridge_snow_a.png", 165.0, -12.0, 40.0, 6,
					Color(0.50, 0.62, 0.84, 1.0), 0.00024, false, false))
		_:
			# 草原绿洲（默认）：远处偏雾绿、近处深绿，形成三段纵深
			out.append(_band(BG_DIR + "ridge_grass_b.png", 370.0, -24.0, 112.0, 4,
					Color(0.52, 0.68, 0.62, 0.90), 0.00005, false, false))
			out.append(_band(BG_DIR + "ridge_grass_a.png", 255.0, -18.0, 88.0, 5,
					Color(0.38, 0.58, 0.44, 0.96), 0.00012, false, false))
			out.append(_band(BG_DIR + "ridge_grass_b.png", 165.0, -12.0, 46.0, 6,
					Color(0.24, 0.40, 0.28, 1.0), 0.00024, false, false))
	return out

## 天空元素（朝向相机的软边贴片，绕玩家摆一圈）。每项字段：
##   tex      贴图路径
##   radius   摆放半径（米）
##   height   贴片中心的世界 y
##   quads    一圈摆几片（相邻有重叠，形成连续的云/极光带）
##   w / h    单片尺寸（米）
##   tint     染色（含 alpha）
##   spin     每前进 1 米绕玩家旋转的弧度
##   additive 是否加色混合
##   optional 低配画质下是否可裁掉
static func sky_quads(map_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match map_id:
		"space":
			out.append(_quad(BG_DIR + "nebula_band.png", 380.0, 105.0, 7, 460.0, 190.0,
					Color(0.66, 0.42, 1.0, 0.55), 0.00003, true, false))
			out.append(_quad(BG_DIR + "nebula_band.png", 320.0, 70.0, 6, 400.0, 165.0,
					Color(0.34, 0.62, 1.0, 0.35), 0.00006, true, true))
			# 悬浮碎岩（远景小体量，不做成环带，避免变成挡在天空里的巨岩）
			out.append(_quad(BG_DIR + "ridge_space_a.png", 370.0, 118.0, 5, 190.0, 64.0,
					Color(0.34, 0.28, 0.50, 0.55), 0.00008, false, false))
			out.append(_quad(BG_DIR + "ridge_space_b.png", 290.0, 88.0, 4, 150.0, 50.0,
					Color(0.26, 0.21, 0.40, 0.45), 0.00014, false, true))
		"volcano":
			# 火山灰云：低空厚云，压暗天空上缘，衬托地平线的岩浆辉光
			out.append(_quad(BG_DIR + "cloud_b.png", 300.0, 95.0, 10, 230.0, 105.0,
					Color(0.26, 0.12, 0.10, 0.62), 0.00005, false, false))
			out.append(_quad(BG_DIR + "cloud_a.png", 230.0, 40.0, 7, 210.0, 90.0,
					Color(1.0, 0.45, 0.16, 0.40), 0.00009, true, true))
		"snow":
			# 极光：青绿主帘 + 紫色副帘，加色叠在雪山上方
			out.append(_quad(BG_DIR + "aurora_band.png", 320.0, 120.0, 6, 430.0, 170.0,
					Color(0.45, 1.0, 0.88, 0.55), 0.00005, true, false))
			out.append(_quad(BG_DIR + "aurora_band.png", 300.0, 95.0, 5, 390.0, 145.0,
					Color(0.62, 0.55, 1.0, 0.32), -0.00004, true, true))
			out.append(_quad(BG_DIR + "cloud_a.png", 270.0, 62.0, 8, 220.0, 90.0,
					Color(0.95, 0.98, 1.0, 0.45), 0.00007, false, true))
		_:
			# 草原：两层白云（高空大朵 + 低空小朵），拉开天空纵深
			out.append(_quad(BG_DIR + "cloud_a.png", 330.0, 92.0, 12, 190.0, 88.0,
					Color(1.0, 1.0, 1.0, 0.55), 0.00004, false, false))
			out.append(_quad(BG_DIR + "cloud_b.png", 260.0, 66.0, 10, 150.0, 70.0,
					Color(0.98, 0.99, 0.94, 0.35), 0.00008, false, true))
	return out

## 远处的星球 / 巨行星（仅星际使用）。
## 字段：radius, dist, angle（相对赛道切线，度）, height, color, ring。
static func orbiters(map_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if map_id != "space":
		return out
	out.append({"radius": 30.0, "dist": 380.0, "angle": -34.0, "height": 96.0,
			"color": Color(0.36, 0.28, 0.62), "ring": true})
	out.append({"radius": 14.0, "dist": 350.0, "angle": 26.0, "height": 58.0,
			"color": Color(0.24, 0.42, 0.62), "ring": false})
	out.append({"radius": 8.0, "dist": 300.0, "angle": 68.0, "height": 122.0,
			"color": Color(0.58, 0.32, 0.46), "ring": false})
	return out

static func _band(tex: String, radius: float, bottom: float, height: float, repeat: int,
		tint: Color, spin: float, additive: bool, optional: bool) -> Dictionary:
	return {
		"tex": tex, "radius": radius, "bottom": bottom, "height": height,
		"repeat": repeat, "tint": tint, "spin": spin,
		"additive": additive, "optional": optional,
	}

static func _quad(tex: String, radius: float, height: float, quads: int, w: float, h: float,
		tint: Color, spin: float, additive: bool, optional: bool) -> Dictionary:
	return {
		"tex": tex, "radius": radius, "height": height, "quads": quads,
		"w": w, "h": h, "tint": tint, "spin": spin,
		"additive": additive, "optional": optional,
	}
