class_name Maps
extends RefCounted

## 全部可选地图的单一数据源。新增/删除/调整地图只需改这里的列表。
## 前四张是写实原风格的无尽跑酷地图（草原绿洲 / 冰雪世界 / 熔岩险境 / 星际轨道），
## 每张地图通过配色与难度倍率（速度、障碍密度）区分体验，关卡逻辑（跑道/障碍/宝箱）共用同一套代码。
## 平台跳跃地图是独立条目（platform()），走独立场景 res://main/PlatformGame.tscn，
## 它保留《蛋仔派对》糖果配色，与前四张写实风格互不影响。
##
## 答题闸门间隔（gate_interval）统一取 TrackConfig.SEG_LEN（20 米）的整数倍：
## 140 / 120 / 100 / 80 米。TrackGenerator 的计数器从 N = gate_interval / SEG_LEN 起算，
## 首道闸门落在第 N+1 段，所以实际节奏是每 8 / 7 / 6 / 5 段一道（160 / 140 / 120 / 100 米）。

static func all() -> Array[MapConfig]:
	var list: Array[MapConfig] = []
	# 草原绿洲：明亮、简单。断桥最稀疏、缺口最窄（0.85 → 缺口 5.1 米、每 8 段一次）。
	# 装饰密度 0.9（树木/岩石/灌木，较疏朗，保证简单地图视野开阔）。
	# 弯道平缓（0.35）、垂直变化少（0.25）—— 新手友好。
	list.append(MapConfig.new(
		"grass", "草原绿洲", "简单",
		Color(0.30, 0.50, 0.32), Color(0.20, 0.45, 0.85), Color(0.82, 0.95, 0.82),
		Color(0.80, 0.90, 0.82), Color(1.0, 1.0, 0.92), Color(0.25, 0.90, 0.45),
		1.0, 0.8, 140.0, 0.85, 0.9, 0.35, 0.25,
		"runner", "res://main/Game.tscn", 900.0))
	# 冰雪世界：清冷、普通。断桥标准难度（1.0 → 缺口 6.0 米、每 7 段一次）。
	# 装饰密度 1.0（松树/冰晶/雪丘，中等密度）。
	# 弯道中等（0.55）、垂直中等（0.5）—— 有起伏但不极端。
	list.append(MapConfig.new(
		"snow", "冰雪世界", "普通",
		Color(0.80, 0.88, 0.95), Color(0.40, 0.62, 0.92), Color(0.95, 0.98, 1.0),
		Color(0.90, 0.95, 1.0), Color(0.85, 0.92, 1.0), Color(0.45, 0.85, 1.0),
		1.1, 1.0, 120.0, 1.0, 1.0, 0.55, 0.5,
		"runner", "res://main/Game.tscn", 980.0))
	# 熔岩险境：炽热、困难。断桥更宽更密（1.15 → 缺口 6.9 米、每 6 段一次）。
	# 装饰密度 1.1（熔岩岩/黑曜石柱/熔岩柱，较密，炽热氛围）。
	# 弯道较急（0.7）、垂直较密（0.7）—— 地形复杂。
	list.append(MapConfig.new(
		"volcano", "熔岩险境", "困难",
		Color(0.36, 0.16, 0.13), Color(0.18, 0.06, 0.10), Color(0.65, 0.28, 0.12),
		Color(0.42, 0.13, 0.09), Color(1.0, 0.72, 0.50), Color(1.0, 0.42, 0.10),
		1.25, 1.2, 100.0, 1.15, 1.1, 0.7, 0.7,
		"runner", "res://main/Game.tscn", 1060.0))
	# 星际轨道：暗紫、极限。断桥频率与宽度都拉满（1.3 → 缺口 7.0 米、每 6 段一次）。
	# 该图速度 22.4 m/s，跳跃距离约 17 米，7 米缺口依然有充足余量。
	# 装饰密度 1.2（晶簇/外星植物/小行星，最密，科幻氛围）。
	# 弯道最急（0.9）、垂直最密（0.9）—— 地形多变到极致。
	list.append(MapConfig.new(
		"space", "星际轨道", "极限",
		Color(0.16, 0.11, 0.32), Color(0.05, 0.02, 0.22), Color(0.32, 0.16, 0.55),
		Color(0.20, 0.11, 0.36), Color(0.80, 0.72, 1.0), Color(0.62, 0.32, 1.0),
		1.4, 1.4, 80.0, 1.3, 1.2, 0.9, 0.9,
		"runner", "res://main/Game.tscn", 1140.0))
	return list

## 按 id 取地图，未命中则返回第一张（默认）。
static func by_id(id: String) -> MapConfig:
	for m in all():
		if m.id == id:
			return m
	return all()[0]

## 平台跳跃模式专用地图（自由 3D 平台跳跃），独立于 all() 的四张跑酷图。
## 该模式使用 platform 专属叙事配色（PartyTheme.palette("platform")），与草地/雪/火山/星际
## 四套跑酷调色板互不干扰；数值参数沿用简单档（与 all() 第一张一致），
## 最后两个参数指定模式与独立场景路径。
static func platform() -> MapConfig:
	var pal := PartyTheme.palette("platform")
	return MapConfig.new(
		"platform", "跳跳糖乐园", "平台跳跃",
		pal["deck"], pal["sky_top"], pal["sky_bottom"],
		pal["fog"], pal["light"], pal["accent"],
		1.0, 0.8, 110.0, 0.85, 0.9, 0.35, 0.25,
		"platform", "res://main/PlatformGame.tscn", 0.0)
