class_name MapConfig
extends RefCounted

## 一张地图的配置：主题配色与难度参数。
## 新增地图只需在 world/Maps.gd 的 all() 里追加一条 MapConfig.new(...)。

var id: String
var name: String
var difficulty: String
var track_color: Color
var sky_top: Color
var sky_bottom: Color
var fog_color: Color
var light_color: Color
var accent: Color
var speed_mult: float
var density_mult: float
## 答题闸门间隔（米）：越小越频繁，难度越高。
## 取值必须是 TrackConfig.SEG_LEN（20 米）的整数倍，例如 140 / 120 / 100 / 80 米；
## 计数器从 N = gate_interval / SEG_LEN 起算、首道闸门落在第 N+1 段，
## 因此实际节奏是每 8 / 7 / 6 / 5 段一道（160 / 140 / 120 / 100 米）。
var gate_interval: float
## 断裂地形倍率：同时影响缺口宽度与出现频率。
## 1.0 = 标准（缺口 6.0 米、每 7 段一次）；越大缺口越宽、来得越频繁。
var gap_mult: float
## 环境装饰密度倍率（纯装饰，不影响玩法）：最终密度 = 此值 × DecorConfig.density() × density_mult。
## 末尾追加、带默认值，不破坏既有调用点。
var decor_density: float
## 弯道强度（0.0 = 全程直线，1.0 = 最弯）：同时影响拐弯出现概率与单段转向角。
## 末尾追加、带默认值 0.0（关闭），不破坏既有调用点。
var curve_intensity: float
## 垂直分层强度（0.0 = 全程平地，1.0 = 抬升/台阶/大平台/下降最频繁）。
## 末尾追加、带默认值 0.0（关闭），不破坏既有调用点。
var height_intensity: float
## 模式："runner" 无尽跑酷 / "platform" 自由 3D 平台跳跃。末尾追加、带默认值，不破坏既有调用点。
var mode: String = "runner"
## 该地图对应的主场景路径。末尾追加、带默认值，不破坏既有调用点。
var scene_path: String = "res://main/Game.tscn"
## 终点距离（米）。0 = 无尽（不设终点）；> 0 时 TrackGenerator 在该距离处生成终点门，
## 玩家越过终点线即本局成功结束并播放结局剧情。
## 必须取 TrackConfig.SEG_LEN 的整数倍，保证终点正好落在段边界上。
var finish_distance: float = 0.0

func _init(p_id: String, p_name: String, p_diff: String,
		p_track: Color, p_sky_top: Color, p_sky_bottom: Color,
		p_fog: Color, p_light: Color, p_accent: Color,
		p_speed: float, p_density: float, p_gate_interval: float = 90.0,
		p_gap_mult: float = 1.0, p_decor_density: float = 1.0,
		p_curve_intensity: float = 0.0, p_height_intensity: float = 0.0,
		p_mode: String = "runner", p_scene_path: String = "res://main/Game.tscn",
		p_finish_distance: float = 0.0) -> void:
	id = p_id
	name = p_name
	difficulty = p_diff
	track_color = p_track
	sky_top = p_sky_top
	sky_bottom = p_sky_bottom
	fog_color = p_fog
	light_color = p_light
	accent = p_accent
	speed_mult = p_speed
	density_mult = p_density
	gate_interval = p_gate_interval
	gap_mult = p_gap_mult
	decor_density = p_decor_density
	curve_intensity = p_curve_intensity
	height_intensity = p_height_intensity
	mode = p_mode
	scene_path = p_scene_path
	finish_distance = p_finish_distance

## 是否为平台跳跃模式（自由 3D 平台跳跃，与无尽跑酷相对）。
func is_platform() -> bool:
	return mode == "platform"
