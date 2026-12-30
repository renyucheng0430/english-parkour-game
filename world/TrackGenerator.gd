class_name TrackGenerator
extends Node3D

## 程序化跑道生成器：在玩家前方持续生成跑道段（含地面碰撞与发光分道线/护栏），
## 高密度布置障碍（高栏需换道、低栏需跳跃）与分级宝箱，并在身后回收，实现无限延伸。
## 车道数量/间距/宽度等几何参数统一取自 world/TrackConfig.gd。
##
## 本轮（地形多变）新增：
##   * 弯道：每段跑道按累计朝向（heading）沿切线放置并旋转，形成平缓弧线；
##     玩家前进 / 换道 / 障碍 / 宝箱 / 闸门 / 装饰全部基于段的局部坐标系（切线+法线），
##     不再假设世界 Z 轴为前进方向。
##   * 垂直分层：抬升段（斜坡→高台→斜坡下）、台阶、大平台、下降段（安全落到下层跑道）。
##   * 弯道 / 垂直参数集中在 TrackConfig.gd，每张地图通过 MapConfig.curve_intensity /
##     height_intensity 差异化。
##
## 三条「互不重叠」铁律（避免 unfair 的双重惩罚）：
##   1. 答题闸门独占一段；
##   2. 宝箱固定在中间道；
##   3. 断裂地形（断桥）独占一段；
##   外加：出生安全区、闸门前后、跳台/上下层过渡区强制直线+平地。

@export var player: Node3D

## 回血道具脚本：用 preload 而不是全局类名，避免新脚本尚未进入类缓存时解析失败。
const HealthPickupScript = preload("res://world/HealthPickup.gd")

## 宝箱出现的段间隔：每 CHEST_EVERY 段生成一个宝箱。
const CHEST_EVERY: int = 4
## 宝箱相对段中心的 z 偏移（米，负值 = 向前/-z 方向）。
const CHEST_Z_OFFSET: float = -3.0
## 断桥的基础出现间隔（段数）。
const GAP_BASE_EVERY: float = 7.0
## 断桥缺口的最小/最大宽度（米）。
const GAP_WIDTH_MIN: float = 5.0
const GAP_WIDTH_MAX: float = 7.0

## 绿色加号回血道具：每段生成概率与两次生成之间的最小段间隔。
## 段间隔用于避免连着好几段都有回血道具（那样血量就失去意义了）。
const HEAL_CHANCE: float = 0.16
const HEAL_MIN_GAP_SEGS: int = 5

## 垂直事件状态机：NONE 平地 / RAMP_UP 上坡 / ELEVATED 高台 / RAMP_DOWN 下坡 /
## DROP 下降到下层 / RECOVER 从下层爬回。
const HEV_NONE: int = 0
const HEV_RAMP_UP: int = 1
const HEV_ELEVATED: int = 2
const HEV_RAMP_DOWN: int = 3
const HEV_DROP: int = 4
const HEV_RECOVER: int = 5

## 跑道顶面基准高度（平地时地面顶面 y=0.5，玩家站立原点 y≈1.2）。
const FLOOR_SURFACE_Y: float = 0.5
## 红色高栏露出地面的高度（米）：必须显著高于跳跃 apex（实测≈2.45m），保证「只能换道」。
const BARRIER_HEIGHT: float = 3.0
## 高栏盒体埋入地面的深度（米），避免悬空/漏底。
const BARRIER_SINK: float = 0.5

## 地图主题字段（由 Game 在启动时按所选地图赋值）。
var track_color: Color = Color(0.26, 0.28, 0.34)
var accent: Color = Color(0.1, 0.8, 0.9)
var density_mult: float = 1.0
## 动态道具密度倍率（随地图难度提升，控制出现概率）。
var moving_density: float = 1.0
## 答题闸门间隔（米），由 Game 按所选地图赋值（四张跑酷图依次为 140 / 120 / 100 / 80 米）。
## 实际闸门节奏是每 8 / 7 / 6 / 5 段一道（160 / 140 / 120 / 100 米）：
## 计数器从 N = gate_interval / SEG_LEN 开始，首道闸门落在第 N+1 段，之后同样按 N+1 段循环。
var gate_interval: float = 90.0
## 断裂地形倍率（由地图难度决定）。
var gap_mult: float = 1.0
## 地图 id（grass/snow/volcano/space）。
var map_id: String = "grass"
## 雾色 / 光色（供装饰系统推导远景剪影与粒子配色）。
var fog_color: Color = Color(0.8, 0.9, 0.82)
var light_color: Color = Color(1.0, 1.0, 0.92)
## 天空底色（仅背景层用：让地平线雾带贴近天空色，远景过渡不出现硬边）。
var sky_bottom: Color = Color(0.82, 0.95, 0.82)
## 环境装饰密度倍率（纯装饰，不影响玩法）。
var decor_density: float = 1.0
## 弯道强度（0.0 直线 ~ 1.0 最弯）。
var curve_intensity: float = 0.0
## 垂直分层强度（0.0 平地 ~ 1.0 最丰富）。
var height_intensity: float = 0.0
## 纯环境装饰生成器（无碰撞体、不参与玩法）。
var _decorator: TrackDecorator

## 跑道表面视觉：分道线共享材质（全段复用，统一呼吸脉动、减少 draw call）、
## 边缘装饰材质与导向箭标材质（每种缓存一次）。
var _lane_mat: StandardMaterial3D
var _edge_mat: StandardMaterial3D
var _chev_mat: StandardMaterial3D
var _edge_cluster_mat: StandardMaterial3D

## 玩法物料的共享材质。跑道地面 / 高栏 / 警示条 / 台阶（楼梯与平台）/ 台阶发光边的参数
## 在整张地图里完全一致，原本每个段、每个障碍都 new 一份：低端设备上每份材质都是额外的
## 内存占用与渲染状态切换，大量同材质合并后 draw call 更容易被合批。
## 这些材质创建后从不被改写（受击闪红只发生在角色身上），共享不会串色。
var _floor_mat: StandardMaterial3D
var _barrier_mat: StandardMaterial3D
var _stripe_mat: StandardMaterial3D
var _stair_body_mat: StandardMaterial3D
var _platform_body_mat: StandardMaterial3D
var _block_edge_mat: StandardMaterial3D
## _mat(col) 的按色缓存（同一颜色只建一次）。
var _mat_cache: Dictionary = {}
## 盒体网格按尺寸缓存：同尺寸盒体（地面之上的护栏 / 廊柱 / 台阶踏步 / 高栏 / 终点门格纹…）
## 在整局里反复出现，原先每段每个物件都 new 一份 BoxMesh —— 尺寸相同的那些完全可以共用，
## 低端设备上省掉的是大量重复的资源对象与内存。网格只被读取，从不改写，共享安全。
var _box_cache: Dictionary = {}
## 结构件材质（护栏 / 廊柱 / 廊柱顶灯 / 断桥警示）的按用途缓存：同一种外观全图只建一次。
var _struct_mat_cache: Dictionary = {}
## 廊柱顶灯球与低栏立柱的共享网格（尺寸固定）。
var _orb_mesh: SphereMesh
var _hurdle_post_mesh: CylinderMesh
## 地图细节用的单位网格（MultiMesh 按实例缩放，全图共用一份）。
var _unit_sphere_mesh: SphereMesh
var _unit_cone_mesh: CylinderMesh
var _vis_time: float = 0.0
## 边缘小簇网格缓存（按地图，跨段共享）。
static var _edge_mesh_cache: Dictionary = {}

var _next_z: float = 0.0
var _segment_index: int = 0
var _gate_every: int = 6
## 闸门倒计时（段）：到 0 且跑道处于「平地基准面」时才落闸门，否则顺延到下一段。
## 这样做是为了避免在抬升/下降事件中途强行把地形拍平 —— 那会在段接缝处留下 3 米高的墙，
## 玩家跳不上去会把跑道彻底堵死（原「上下分层跳不上去」根因）。
var _gate_counter: int = 6
var _segments: Array[Node3D] = []
var _gates: Array[QuizGate] = []
## 宝箱顺延标记。
var _chest_pending: bool = false
## 距上次生成回血道具还剩几段（0 表示本段允许生成）。
var _heal_gap: int = 0
## 断桥节奏。
var _gap_every: int = 7
var _gap_timer: int = 7
## 本局实际使用的缺口宽度（米）。
var _gap_width: float = TrackConfig.GAP_WIDTH

## 终点距离（米，0 = 无尽跑）。由 Game 在启动时按所选地图写入；
## 必须是 TrackConfig.SEG_LEN 的整数倍，保证终点正好落在段边界上。
var finish_distance: float = 0.0
## 终点门是否已生成（同一终点只建一次门）。
var _finish_built: bool = false

## ---- 弯道状态 ----
var _heading: float = 0.0                        # 当前累计朝向（弧度，rotation.y）
var _last_seg_pos: Vector3 = Vector3.ZERO        # 上一段中心世界坐标
var _turn_state: int = 0                         # 0 直线 / +1 右弯 / -1 左弯
var _turn_remaining: int = 0                     # 当前状态剩余段数
var _straight_lock: int = 0                      # 强制直线段数（闸门/断桥/过渡区）
## 已生成跑道的最前端前向距离（米）：用于判断是否需要继续生成，
## 不能用玩家前向距离（玩家不动时会陷入死循环）。
var _head_fwd: float = 0.0

## ---- 垂直状态 ----
var _track_y: float = FLOOR_SURFACE_Y            # 当前跑道顶面高度
var _hev_state: int = HEV_NONE
var _hev_timer: int = 0
var _flat_lock: int = 0                          # 强制平地段数

func _ready() -> void:
	_gate_every = maxi(3, roundi(gate_interval / TrackConfig.SEG_LEN))
	_gate_counter = _gate_every
	_gap_every = clampi(roundi(GAP_BASE_EVERY / maxf(gap_mult, 0.1)), 6, 10)
	_gap_width = clampf(TrackConfig.GAP_WIDTH * gap_mult, GAP_WIDTH_MIN, GAP_WIDTH_MAX)
	_gap_timer = _gap_every
	# 环境装饰（纯视觉，无碰撞体）。
	_decorator = TrackDecorator.new(map_id, track_color, accent, fog_color, light_color, density_mult, decor_density)
	_decorator.setup_global(self, player, sky_bottom)
	for i in range(12):
		_spawn_segment()

## 跑道表面动效：分道线发光强度缓慢「呼吸」，让跑道不再是死板的纯色块。
func _process(delta: float) -> void:
	_vis_time += delta
	if _lane_mat != null:
		_lane_mat.emission_energy = 0.42 + 0.18 * sin(_vis_time * 1.6)

## 每帧调用：保证前方有足够跑道，并回收身后段落。
func update() -> void:
	if player == null:
		return
	# 用「已生成最前端距离」与「玩家前向距离」判断是否需要继续生成。
	# 注意：不能用玩家前向距离作为循环条件 —— 玩家不动时它不变，会死循环。
	var player_fwd: float = _forward_distance_to(player.global_position)
	# 有终点时不再无限延伸：最多生成到「终点 + 2 段」，够放下终点门与其后的收尾地面即可。
	var spawn_limit: float = player_fwd + TrackConfig.AHEAD
	if finish_distance > 0.0:
		spawn_limit = minf(spawn_limit, finish_distance + TrackConfig.SEG_LEN * 2.0)
	while _head_fwd < spawn_limit:
		_spawn_segment()
	# 回收身后段落：段的前向距离落后玩家超过 BEHIND 米则回收。
	var to_remove: Array[Node3D] = []
	for seg in _segments:
		var seg_fwd: float = float(seg.get_meta("fwd", 0.0))
		if seg_fwd < player_fwd - TrackConfig.BEHIND:
			to_remove.append(seg)
	for seg in to_remove:
		_recycle(seg)
	_check_gates()
	if _decorator != null:
		_decorator.update(player.global_position, _tangent_at(player.global_position))

## ---- 曲线 / 前向距离工具 ----

## 每物理帧共享一次「最近段」扫描结果：同一帧里 Player（前进/换道）、Game（相机 /
## 计分 / 终点判定）与 TrackDecorator（装饰朝向）会针对同一个玩家坐标各查一次，
## 原实现每次都要遍历一遍段列表（含弯道上的若干次点积），低端机上属于重复计算。
## 这里合并成一遍，结果与原实现逐项一致，只是不再重复扫。
var _query_frame: int = -1
var _query_pos: Vector3 = Vector3.ZERO
var _query_seg: Node3D = null
var _query_lz: float = 0.0

## 保证本帧对 [world_pos] 的「最近段」扫描结果已就绪（同帧同位置直接复用）。
func _ensure_query(world_pos: Vector3) -> void:
	var frame_id: int = Engine.get_physics_frames()
	if _query_frame == frame_id and _query_pos.distance_squared_to(world_pos) < 0.0001:
		return
	_query_frame = frame_id
	_query_pos = world_pos
	_query_seg = null
	_query_lz = 0.0
	var best_score: float = INF
	for seg in _segments:
		var basis_z: Vector3 = seg.global_transform.basis.z
		var lz: float = (world_pos - seg.global_position).dot(basis_z)
		if absf(lz) <= TrackConfig.SEG_LEN / 2.0 + 2.0:
			var score: float = absf(lz)
			if score < best_score:
				best_score = score
				_query_seg = seg
				_query_lz = lz

## 段列表发生变化（生成/回收）时作废本帧缓存，避免用到过期的最近段。
func _invalidate_query() -> void:
	_query_frame = -1
	_query_seg = null

## 返回 [world_pos] 沿当前跑道方向距离起点的累计长度（近似，用最近段插值）。
## 旧实现返回「遍历到的第一个命中段」，在弯道上会命中身后/侧向的段导致距离回跳；
## 这里改成与 get_track_frame 一致的「最近段」判定。
func _forward_distance_to(world_pos: Vector3) -> float:
	if _segments.is_empty():
		return 0.0
	_ensure_query(world_pos)
	if _query_seg == null:
		# 不在任何段内：返回最前端段的 fwd（极端兜底）。
		return float(_segments[_segments.size() - 1].get_meta("fwd", 0.0))
	# lz 是段局部 z（+z 向后），前向距离增量 = -lz（前向是 -z）。
	return float(_query_seg.get_meta("fwd", 0.0)) + (-_query_lz)

## 对外只读接口：玩家沿跑道累计前进距离（米）。弯道连续递增，供计分使用。
func forward_distance(world_pos: Vector3) -> float:
	return _forward_distance_to(world_pos)

## 返回 [world_pos] 处跑道的水平切线方向（单位向量，指向前进方向）。
func _tangent_at(world_pos: Vector3) -> Vector3:
	var f: Dictionary = get_track_frame(world_pos)
	return f.get("tangent_h", Vector3(0.0, 0.0, -1.0))

## 查询 [world_pos] 处的跑道局部坐标系：切线 / 水平切线 / 水平法线 / 中线点。
## 供 Player（前进+换道）、Game（相机）、TrackDecorator（远景）使用。
func get_track_frame(world_pos: Vector3) -> Dictionary:
	_ensure_query(world_pos)
	var best_seg: Node3D = _query_seg
	var best_lz: float = _query_lz
	if best_seg == null:
		if _segments.is_empty():
			return {"tangent": Vector3(0.0, 0.0, -1.0), "tangent_h": Vector3(0.0, 0.0, -1.0),
					"normal_h": Vector3.RIGHT, "center": world_pos}
		best_seg = _segments[_segments.size() - 1]
		best_lz = 0.0
	var b: Basis = best_seg.global_transform.basis
	var tangent: Vector3 = -b.z
	var normal: Vector3 = b.x
	var tangent_h: Vector3 = tangent
	tangent_h.y = 0.0
	if tangent_h.length() > 0.001:
		tangent_h = tangent_h.normalized()
	else:
		tangent_h = Vector3(0.0, 0.0, -1.0)
	var normal_h: Vector3 = normal
	normal_h.y = 0.0
	if normal_h.length() > 0.001:
		normal_h = normal_h.normalized()
	else:
		normal_h = Vector3.RIGHT
	var center: Vector3 = best_seg.global_position + b.z * best_lz
	return {"tangent": tangent, "tangent_h": tangent_h, "normal_h": normal_h, "center": center}

## ---- 段生成 ----

## 生成一段跑道。
func _spawn_segment() -> void:
	_segment_index += 1
	# 段列表即将变化：本帧缓存的「最近段」查询结果不再可信。
	_invalidate_query()
	# 出生安全区：前 3 段（约 60 米）不生成任何可交互物，给玩家熟悉操作的时间。
	var is_start_safe: bool = _segment_index <= 3
	# 终点区的三级缓冲：
	#   near_finish（终点前 5 段 / 100 米起）—— 强制直线 + 平地、不落闸门 / 断桥。
	#     之所以留 100 米而不是 40 米：垂直事件（抬升 → 高台 → 下坡 / 下降 → 爬升）
	#     最长要 4 段才能回到基准平面，缓冲短了会出现「终点门立在斜坡上」的歪斜。
	#   clean_finish（终点前 2 段 / 40 米起）—— 连障碍 / 宝箱都不放：冲线是一条干净的直道，
	#     不该在最后几步被红箱拦一下。
	#   at_finish（终点段及其后的收尾段）—— 建终点门。
	var at_finish: bool = finish_distance > 0.0 and _head_fwd >= finish_distance - 0.01
	var near_finish: bool = finish_distance > 0.0 \
		and _head_fwd >= finish_distance - float(TrackConfig.SEG_LEN) * 5.0
	var clean_finish: bool = finish_distance > 0.0 \
		and _head_fwd >= finish_distance - float(TrackConfig.SEG_LEN) * 2.0
	# is_safe 只用于「不落闸门 / 不落断桥 / 强制直线平地」，出生区的装饰仍按 is_start_safe 单独判断。
	var is_safe: bool = is_start_safe or near_finish
	# 闸门段：倒计时到点 + 跑道必须处在平地基准面（垂直事件进行中则顺延到下一段）。
	# 不能像旧实现那样「在事件中途强行拍平」—— 那会把上一段的下层地面（y=-2）与
	# 收尾斜坡的后缘（y≈3.5）拼在一起，接缝出现 5.5 米高墙，玩家上不去会永久卡死。
	var at_base: bool = _hev_state == HEV_NONE
	var is_gate: bool = (not is_safe) and at_base and _gate_counter <= 0
	if is_gate:
		_gate_counter = _gate_every
	else:
		_gate_counter -= 1
	var is_gap: bool = _decide_gap(is_safe, is_gate)
	# 特殊段前后强制直线 + 平地，避免难度不公平。
	if is_safe or is_gate or is_gap:
		_straight_lock = maxi(_straight_lock, 2)
		_flat_lock = maxi(_flat_lock, 2)

	# 更新朝向（弯道）。
	_update_heading(is_safe or is_gate or is_gap)
	var tangent: Vector3 = Vector3(-sin(_heading), 0.0, -cos(_heading))
	var pos: Vector3
	if _segment_index == 1:
		pos = Vector3.ZERO
	else:
		pos = _last_seg_pos + tangent * TrackConfig.SEG_LEN
	_last_seg_pos = pos
	_next_z = pos.z

	# 更新垂直事件。
	var hev: int = _update_height(is_safe or is_gate or is_gap)
	var surface_y: float = _track_y
	var pitch: float = 0.0
	match hev:
		HEV_RAMP_UP:
			surface_y = FLOOR_SURFACE_Y + TrackConfig.ELEVATE_HEIGHT / 2.0
			# 正 pitch：前低后高 → 前高后低？旋转.x 正向使 -z(前)端下沉、+z(后)端上抬。
			# 要让玩家从后往前跑上坡（前高后低），需 pitch > 0。
			pitch = atan(TrackConfig.ELEVATE_HEIGHT / TrackConfig.SEG_LEN)
		HEV_ELEVATED:
			surface_y = FLOOR_SURFACE_Y + TrackConfig.ELEVATE_HEIGHT
		HEV_RAMP_DOWN:
			surface_y = FLOOR_SURFACE_Y + TrackConfig.ELEVATE_HEIGHT / 2.0
			# 下坡（前低后高）：pitch < 0。
			pitch = -atan(TrackConfig.ELEVATE_HEIGHT / TrackConfig.SEG_LEN)
		HEV_DROP:
			surface_y = FLOOR_SURFACE_Y  # 本段有上层(后半)与下层(整段)两层地面，单独构建
		HEV_RECOVER:
			surface_y = FLOOR_SURFACE_Y - TrackConfig.DROP_HEIGHT / 2.0
			# RECOVER 是从下层爬回基准面的上坡：pitch > 0。
			pitch = atan(TrackConfig.DROP_HEIGHT / TrackConfig.SEG_LEN)

	var seg := Node3D.new()
	add_child(seg)
	seg.position = pos
	seg.rotation = Vector3(pitch, _heading, 0.0)
	seg.set_meta("gate", is_gate)
	seg.set_meta("gap", is_gap)
	seg.set_meta("seg_index", _segment_index)
	seg.set_meta("hev", hev)
	# 本段中心的前向距离（米）：用于生成/回收判断。
	seg.set_meta("fwd", _head_fwd)
	_head_fwd += TrackConfig.SEG_LEN
	# y_off：段内所有相对地面的物件需额外抬高的量（地面顶面从 0.5 变到 surface_y）。
	var y_off: float = surface_y - FLOOR_SURFACE_Y
	seg.set_meta("y_off", y_off)
	if is_gap:
		seg.set_meta("gap_center_z", seg.global_position.z)
		seg.set_meta("gap_width", _gap_width)

	# 地面。
	if hev == HEV_DROP:
		_build_drop_floors(seg)
	else:
		for span in _ground_spans(is_gap):
			_build_floor(seg, span.x, span.y, surface_y, pitch)

	_add_track_visuals(seg, is_gap, surface_y)
	if is_gap:
		_add_gap_warnings(seg, y_off)
	if is_start_safe:
		_add_safe_zone_decor(seg, y_off)
	if _decorator != null:
		_decorator.decorate_segment(seg, is_start_safe, is_gate, is_gap)
	# 终点前 40 米起不再布置障碍 / 宝箱：冲线区必须是一条干净的直道。
	if not clean_finish:
		_populate(seg, is_gap, hev)
	_segments.append(seg)
	# 终点门建在「段中心恰好等于终点距离」的那一段上（finish_distance 为 SEG_LEN 整数倍）。
	if at_finish and not _finish_built:
		_finish_built = true
		_build_finish_gate(seg, surface_y, y_off)

## 在终点段建一道终点门：两根发光立柱 + 横梁 + 格纹横幅 + 地面格纹带 + 悬浮文字 + 信标光柱。
## 门体挂在跑道根节点上（不随段回收、不加碰撞体），朝向只跟随 yaw，始终垂直于赛道。
## [param surface_y] 为该段地面顶面高度（世界 y），门体基座就落在它上面。
func _build_finish_gate(seg: Node3D, surface_y: float, _y_off: float) -> void:
	var gate := Node3D.new()
	gate.name = "FinishGate"
	gate.set_meta("fwd", float(seg.get_meta("fwd", 0.0)))
	add_child(gate)
	# 段的 y 恒为 0（pos 只取 x/z），地面顶面在 surface_y；用 yaw 摆正，避免跟着坡度倾斜。
	gate.global_position = seg.global_position + Vector3(0.0, surface_y, 0.0)
	gate.rotation = Vector3(0.0, _heading, 0.0)

	var half_w: float = TrackConfig.TRACK_WIDTH / 2.0
	var post_h: float = 9.0
	for side in [-1.0, 1.0]:
		# 立柱：下粗上细的糖柱
		var post := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.18
		pm.bottom_radius = 0.30
		pm.height = post_h
		pm.radial_segments = 12
		post.mesh = pm
		post.position = Vector3(side * (half_w + 0.5), post_h * 0.5, 0.0)
		post.material_override = _finish_glow_mat(accent, 0.35)
		gate.add_child(post)

		# 柱顶灯球
		var lamp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.45
		sm.height = 0.9
		lamp.mesh = sm
		lamp.position = Vector3(side * (half_w + 0.5), post_h + 0.35, 0.0)
		lamp.material_override = _finish_mat(Color(1.0, 0.98, 0.85), 2.2)
		gate.add_child(lamp)

		# 远距离信标光柱：不受光照的半透明光柱，隔着雾也能看见终点
		var beam := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.5
		bm.bottom_radius = 0.5
		bm.height = 26.0
		bm.radial_segments = 10
		beam.mesh = bm
		beam.position = Vector3(side * (half_w + 0.5), post_h + 13.0, 0.0)
		beam.material_override = _finish_beam_mat()
		gate.add_child(beam)

	# 横梁
	var bar := MeshInstance3D.new()
	bar.mesh = _get_box(Vector3(TrackConfig.TRACK_WIDTH + 2.6, 0.42, 0.5))
	bar.position = Vector3(0.0, post_h - 0.3, 0.0)
	bar.material_override = _finish_mat(accent.darkened(0.05), 1.6)
	gate.add_child(bar)

	# 格纹横幅：横梁下方两排黑白方格（传统终点旗），跨整条跑道
	var banner_w: float = TrackConfig.TRACK_WIDTH + 1.6
	var cols: int = 16
	var tile_w: float = banner_w / cols
	var light_mat := _finish_mat(Color(0.97, 0.97, 0.95), 0.35)
	var dark_mat := _finish_mat(Color(0.06, 0.06, 0.08), 0.05)
	for row in range(2):
		for c in range(cols):
			var tile := MeshInstance3D.new()
			tile.mesh = _get_box(Vector3(tile_w, 0.42, 0.12))
			tile.position = Vector3(
				-banner_w / 2.0 + tile_w * (c + 0.5), post_h - 0.95 - 0.44 * row, 0.0)
			tile.material_override = light_mat if ((c + row) % 2) == 0 else dark_mat
			gate.add_child(tile)

	# 地面格纹带（终点线本身）：两排方格，铺满跑道宽度。
	# 深色格用主题色（而不是纯黑）：跑道地面本身就很深，纯黑格会彻底看不见，
	# 只剩白格排成虚线；用主题色后「绿白相间」的格子在任何地图上都读得出来。
	var gcols: int = 20
	var tile_d: float = TrackConfig.TRACK_WIDTH / gcols
	var accent_mat := _finish_glow_mat(accent, 0.4)
	for row in range(2):
		for c in range(gcols):
			var tile := MeshInstance3D.new()
			tile.mesh = _get_box(Vector3(tile_d, 0.06, 0.9))
			tile.position = Vector3(
				-TrackConfig.TRACK_WIDTH / 2.0 + tile_d * (c + 0.5),
				0.03,
				-0.45 + 0.9 * row)
			tile.material_override = light_mat if ((c + row) % 2) == 0 else accent_mat
			gate.add_child(tile)

	# 悬浮文字（始终面向相机，远处也能读到）
	var lbl := Label3D.new()
	lbl.text = "终点 · FINISH"
	lbl.font_size = 96
	# 18 米外仍要清晰可读：pixel_size 直接决定世界尺寸（0.010 × 96 ≈ 1 米字高），
	# 再小就会在雾里糊成一条白线（0.006 时实测不可读）。
	lbl.pixel_size = 0.012
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = Color(1.0, 1.0, 1.0, 1.0)
	lbl.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
	lbl.outline_size = 10
	lbl.position = Vector3(0.0, post_h + 2.4, 0.0)
	gate.add_child(lbl)

## 终点门的自发光材质（受光照，带一点金属感）。
func _finish_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = 0.35
	m.roughness = 0.38
	m.emission_enabled = true
	m.emission = col
	m.emission_energy = energy
	return m

## 终点门的「霓虹」材质：不受光照（unshaded），逆光角度下也保持主题色亮度。
## 立柱 / 地面格纹用它 —— 受光照的自发光材质在这个场景里正对相机时是背光面，
## 实测会暗成一截「木桩」，读不出是终点门。
func _finish_glow_mat(col: Color, energy: float = 0.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy = energy
	return m

## 终点信标光柱材质：不受光照的半透明光柱，隔雾可见。
func _finish_beam_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(accent.r, accent.g, accent.b, 0.16)
	m.emission_enabled = true
	m.emission = accent
	m.emission_energy = 1.2
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## 更新弯道朝向。[force_straight] 为 true 时本段保持直线并推进锁定。
func _update_heading(force_straight: bool) -> void:
	if force_straight:
		if _straight_lock <= 0:
			_straight_lock = 2
		_turn_state = 0
		_turn_remaining = 0
		_straight_lock -= 1
		return
	if _straight_lock > 0:
		_straight_lock -= 1
		_turn_state = 0
		return
	# 正常状态机：直线 <-> 拐弯。
	if _turn_remaining <= 0:
		if _turn_state == 0:
			# 直线结束，按弯道强度决定是否开拐。
			if randf() < curve_intensity:
				_turn_state = -1 if randf() < 0.5 else 1
				_turn_remaining = randi_range(TrackConfig.CURVE_MIN_SEGS, TrackConfig.CURVE_MAX_SEGS)
			else:
				_turn_state = 0
				_turn_remaining = randi_range(TrackConfig.STRAIGHT_MIN_SEGS, TrackConfig.STRAIGHT_MAX_SEGS)
		else:
			# 拐弯结束，回到直线。
			_turn_state = 0
			_turn_remaining = randi_range(TrackConfig.STRAIGHT_MIN_SEGS, TrackConfig.STRAIGHT_MAX_SEGS)
	else:
		_turn_remaining -= 1
	if _turn_state != 0:
		_heading += float(_turn_state) * TrackConfig.MAX_TURN_PER_SEG * curve_intensity

## 更新垂直事件状态机。[force_flat] 为 true 时本段保持平地。
## 调用前提：闸门段 / 断桥段只会在 _hev_state == HEV_NONE 时生成（见 _spawn_segment），
## 所以这里不需要、也绝不能「在事件中途强行收尾」—— 那会造成接缝处高度不连续。
func _update_height(force_flat: bool) -> int:
	# 强制平地：下一次遇到垂直事件时锁定 2 段平地，让玩家有缓冲。
	# 注意 _flat_lock 只能在下面统一递减一次，否则 2 段会被扣成 1 段。
	if force_flat and _flat_lock <= 0:
		_flat_lock = 2
	if _flat_lock > 0 and _hev_state == HEV_NONE:
		_flat_lock -= 1
		return HEV_NONE
	# 推进事件计时。
	if _hev_timer > 0:
		_hev_timer -= 1
	match _hev_state:
		HEV_NONE:
			# 按强度随机触发抬升或下降事件。
			var r: float = randf()
			if r < TrackConfig.ELEVATE_CHANCE * height_intensity:
				_hev_state = HEV_RAMP_UP
				_hev_timer = 1  # RAMP_UP 1 段后接 ELEVATED
				return HEV_RAMP_UP
			elif r < (TrackConfig.ELEVATE_CHANCE + TrackConfig.DROP_CHANCE) * height_intensity:
				_hev_state = HEV_DROP
				_hev_timer = 1
				return HEV_DROP
			return HEV_NONE
		HEV_RAMP_UP:
			_hev_state = HEV_ELEVATED
			_hev_timer = randi_range(1, 2)
			_track_y = FLOOR_SURFACE_Y + TrackConfig.ELEVATE_HEIGHT
			return HEV_ELEVATED
		HEV_ELEVATED:
			if _hev_timer <= 0:
				_hev_state = HEV_RAMP_DOWN
				_hev_timer = 1
				return HEV_RAMP_DOWN
			return HEV_ELEVATED
		HEV_RAMP_DOWN:
			_hev_state = HEV_NONE
			_hev_timer = 0
			_track_y = FLOOR_SURFACE_Y
			_flat_lock = maxi(_flat_lock, 2)
			return HEV_RAMP_DOWN
		HEV_DROP:
			_hev_state = HEV_RECOVER
			_hev_timer = 1
			_track_y = FLOOR_SURFACE_Y - TrackConfig.DROP_HEIGHT
			return HEV_DROP
		HEV_RECOVER:
			_hev_state = HEV_NONE
			_hev_timer = 0
			_track_y = FLOOR_SURFACE_Y
			_flat_lock = maxi(_flat_lock, 2)
			return HEV_RECOVER
	return HEV_NONE

## 本段地面在「段内局部 z」上的分布（普通段一整块；断桥段前后两块）。
func _ground_spans(is_gap: bool) -> Array[Vector2]:
	var spans: Array[Vector2] = []
	if is_gap:
		var half: float = (TrackConfig.SEG_LEN - _gap_width) / 2.0
		spans.append(Vector2(TrackConfig.SEG_LEN / 2.0 - half / 2.0, half))
		spans.append(Vector2(-(TrackConfig.SEG_LEN / 2.0 - half / 2.0), half))
	else:
		spans.append(Vector2(0.0, TrackConfig.SEG_LEN))
	return spans

## 生成一块地面：可见 BoxMesh + 静态碰撞盒。
## [param surface_y] 为段中心处的地面顶面高度；[param pitch] 为绕 X 轴的坡度角（弧度）。
func _build_floor(seg: Node3D, center_z: float, length: float, surface_y: float, pitch: float) -> void:
	# 盒子中心 y：平地时 surface_y - 0.5（盒子高 1，顶面在 surface_y）；
	# 斜坡时需抵消段的 pitch 旋转，使顶面中线仍在 surface_y：
	# 顶面中心旋转后 y = (box_y+0.5)*cos(pitch) = surface_y → box_y = surface_y/cos(pitch) - 0.5。
	var box_y: float
	if absf(pitch) > 0.001:
		box_y = surface_y / cos(pitch) - 0.5
	else:
		box_y = surface_y - 0.5
	# 跑道外观
	var track := MeshInstance3D.new()
	track.mesh = _get_box(Vector3(TrackConfig.TRACK_WIDTH, 1.0, length))
	track.material_override = _get_floor_mat()
	track.position = Vector3(0.0, box_y, center_z)
	# 注意：段本身已带 rotation.x=pitch，此处不再重复旋转，否则世界坡度=2×pitch。
	seg.add_child(track)

	# 地面碰撞体（供角色站立）—— 尺寸 / 位置 / 旋转一律不动。
	var floor_body := StaticBody3D.new()
	var floor_col := CollisionShape3D.new()
	var fshape := BoxShape3D.new()
	fshape.size = Vector3(TrackConfig.TRACK_WIDTH, 1.0, length)
	floor_col.shape = fshape
	floor_body.add_child(floor_col)
	floor_body.position = Vector3(0.0, box_y, center_z)
	# 段本身已带 rotation.x=pitch，碰撞体不再重复旋转。
	seg.add_child(floor_body)

## 下降段（DROP）地面：后半段上层地面（y=FLOOR_SURFACE_Y）+ 整段下层地面
## （y=FLOOR_SURFACE_Y - DROP_HEIGHT）。玩家从上层边缘掉下会安全落到下层跑道。
func _build_drop_floors(seg: Node3D) -> void:
	# 下层整段地面（安全落点）。
	_build_floor(seg, 0.0, TrackConfig.SEG_LEN, FLOOR_SURFACE_Y - TrackConfig.DROP_HEIGHT, 0.0)
	# 上层后半段地面（玩家从后方进入时先跑在上面）。
	var upper_cz: float = TrackConfig.SEG_LEN / 4.0
	var upper_len: float = TrackConfig.SEG_LEN / 2.0
	_build_floor(seg, upper_cz, upper_len, FLOOR_SURFACE_Y, 0.0)

## 判断本段是否开洞（断桥）。
## 只在「平地基准面」上开洞：垂直事件（抬升/下降/爬回）进行中一律顺延，
## 否则把地形强行拍平会在段接缝处留下跳不上去的高墙（会堵死跑道）。
func _decide_gap(is_safe: bool, is_gate: bool) -> bool:
	_gap_timer -= 1
	if _gap_timer > 0:
		return false
	if is_safe or is_gate or _hev_state != HEV_NONE:
		return false
	_gap_timer = _gap_every
	return true

## 添加发光分道线 + 两侧护栏 + 廊柱。[param surface_y] 为地面顶面高度。
func _add_track_visuals(seg: Node3D, is_gap: bool, surface_y: float) -> void:
	for span in _ground_spans(is_gap):
		_add_lane_lines(seg, span.x, span.y, surface_y)
		_add_side_rails(seg, span.x, span.y, surface_y)
		_add_chevrons(seg, span.x, span.y, surface_y)
		_add_edge_decor(seg, span.x, span.y, surface_y)
		_add_map_detail(seg, span.x, span.y, surface_y)
	_add_pillars(seg, surface_y)
	_maybe_add_milestone(seg, surface_y)

## 一段地面上的发光分道线。
func _add_lane_lines(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	for i in range(TrackConfig.LANE_COUNT - 1):
		var x := TrackConfig.lane_x(i) + TrackConfig.LANE_SPACING / 2.0
		var line := MeshInstance3D.new()
		line.mesh = _get_box(Vector3(0.12, 0.02, maxf(length - 0.4, 0.2)))
		line.position = Vector3(x, surface_y + 0.01, center_z)
		line.material_override = _get_lane_mat()
		seg.add_child(line)

## 分道线共享材质（全段复用；发光强度由 _process 统一呼吸）。
func _get_lane_mat() -> StandardMaterial3D:
	if _lane_mat != null:
		return _lane_mat
	_lane_mat = StandardMaterial3D.new()
	_lane_mat.albedo_color = Color(0.9, 0.9, 1.0)
	_lane_mat.emission = Color(0.6, 0.7, 1.0)
	_lane_mat.emission_energy = 0.5
	return _lane_mat

## 前进导向箭标：每车道每隔约 4 米一个「^」形箭头，指向 -z（前进方向）。
## 用单段一个 MultiMesh 合批，draw call 只 +1；半透明发光，强化跑道纵深感。
func _add_chevrons(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	if length < 3.0:
		return
	var transforms: Array[Transform3D] = []
	var step := 4.0
	var z := center_z - length / 2.0 + 2.0
	while z <= center_z + length / 2.0 - 1.0:
		for i in TrackConfig.LANE_COUNT:
			var x := TrackConfig.lane_x(i)
			for s: float in [-1.0, 1.0]:
				var rot := Basis(Vector3.UP, s * 0.62)
				var pos := Vector3(x + s * 0.26, surface_y + 0.015, z)
				transforms.append(Transform3D(rot, pos).scaled(Vector3(0.55, 0.02, 0.12)))
		z += step
	if transforms.is_empty():
		return
	var mm := MultiMeshInstance3D.new()
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.mesh = _get_box(Vector3.ONE)
	data.instance_count = transforms.size()
	for i in transforms.size():
		data.set_instance_transform(i, transforms[i])
	mm.multimesh = data
	mm.material_override = _get_chev_mat()
	seg.add_child(mm)

## 导向箭标材质（半透明发光）。
func _get_chev_mat() -> StandardMaterial3D:
	if _chev_mat != null:
		return _chev_mat
	_chev_mat = StandardMaterial3D.new()
	var c := accent
	c.a = 0.5
	_chev_mat.albedo_color = c
	_chev_mat.emission = accent
	_chev_mat.emission_energy = 0.7
	_chev_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_chev_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return _chev_mat

## 跑道边缘装饰：内侧一条主题色发光边条 + 边缘小簇（草叶/雪堆/余烬/科技块）。
func _add_edge_decor(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	var x_edge := TrackConfig.TRACK_WIDTH / 2.0 - 0.5
	for sx: float in [-1.0, 1.0]:
		var strip := MeshInstance3D.new()
		strip.mesh = _get_box(Vector3(0.32, 0.03, maxf(length - 0.4, 0.2)))
		strip.position = Vector3(sx * x_edge, surface_y + 0.02, center_z)
		strip.material_override = _get_edge_mat()
		seg.add_child(strip)
	# 边缘小簇（单段一个 MultiMesh）。
	var transforms: Array[Transform3D] = []
	var count := 4
	for i in count:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var x: float = side * (TrackConfig.TRACK_WIDTH / 2.0 + randf_range(0.4, 1.6))
		var z: float = randf_range(center_z - length / 2.0 + 1.0, center_z + length / 2.0 - 1.0)
		transforms.append(Transform3D(Basis.IDENTITY, Vector3(x, surface_y, z)).scaled(_edge_cluster_scale()))
	if transforms.is_empty():
		return
	var mm := MultiMeshInstance3D.new()
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.mesh = _edge_cluster_mesh()
	data.instance_count = transforms.size()
	for i in transforms.size():
		data.set_instance_transform(i, transforms[i])
	mm.multimesh = data
	mm.material_override = _get_edge_cluster_mat()
	seg.add_child(mm)

## ------------------------------------------------------------------
## 地图专属的赛道细节（纯视觉，无碰撞体）：四张图的「跑道本身」也能一眼认出是哪张图。
##   · 草原：木纹横带 + 路肩草簇 + 白色小野花
##   · 冰雪：路肩雪堤 + 冰晶簇 + 边缘薄雪
##   · 熔岩：发光熔岩裂缝 + 黑曜石碎块
##   · 星际：能量格贴片 + 护栏顶悬浮晶片
##
## 三条硬性约束（与 TrackDecorator 一致）：
##   * 全部为 MeshInstance3D / MultiMeshInstance3D，无任何碰撞体、不参与玩法；
##   * 高度 ≤ 0.1 米的贴片贴在地面上，其余物件一律贴在两侧护栏/外缘，
##     绝不横跨车道、不遮挡前方障碍物视线；
##   * 每段每类细节合并成 1 个 MultiMesh（单段 draw call 增量 ≤ 2），材质与网格全局共享。
## 断桥段按 span 生成：细节只出现在残留的两截地面上，不会掉进缺口。
## 贴地片统一抬到地面 + 0.05 米（厚 0.02）：分道线在 +0.01、护栏边条在 +0.02，
## 共面会让这些贴片与分道线互相闪烁（z-fighting），抬高 5 厘米在游戏尺度下看不出来。
func _add_map_detail(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	match map_id:
		"snow":
			_add_snow_detail(seg, center_z, length, surface_y)
		"volcano":
			_add_lava_detail(seg, center_z, length, surface_y)
		"space":
			_add_space_detail(seg, center_z, length, surface_y)
		_:
			_add_grass_detail(seg, center_z, length, surface_y)

## 草原绿洲：木纹横带（每隔约 7 米一道，读作木板拼缝）+ 路肩草簇 + 白色小野花。
func _add_grass_detail(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	var half: float = length / 2.0
	var planks: Array[Transform3D] = []
	var z: float = center_z - half + 3.5
	while z <= center_z + half - 2.0:
		planks.append(Transform3D(Basis.IDENTITY, Vector3(0.0, surface_y + 0.05, z))
			.scaled(Vector3(TrackConfig.TRACK_WIDTH - 1.2, 0.02, 0.16)))
		z += 7.0
	_add_multimesh(seg, _get_box(Vector3.ONE), _get_struct_mat("grass_plank"), planks)

	var tufts: Array[Transform3D] = []
	var flowers: Array[Transform3D] = []
	for i in 8:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var x: float = side * randf_range(TrackConfig.TRACK_WIDTH / 2.0 - 0.75,
			TrackConfig.TRACK_WIDTH / 2.0 - 0.3)
		var tz: float = randf_range(center_z - half + 0.8, center_z + half - 0.8)
		var s: float = randf_range(0.22, 0.42)
		tufts.append(Transform3D(Basis.IDENTITY, Vector3(x, surface_y + s * 0.5, tz))
			.scaled(Vector3(s * 0.5, s, s * 0.5)))
		if i % 3 == 0:
			flowers.append(Transform3D(Basis.IDENTITY, Vector3(x + side * 0.35, surface_y + 0.06, tz + 0.6))
				.scaled(Vector3(0.07, 0.05, 0.07)))
	_add_multimesh(seg, _get_unit_cone(), _get_struct_mat("grass_tuft"), tufts)
	_add_multimesh(seg, _get_unit_sphere(), _get_struct_mat("grass_flower"), flowers)

## 冰雪世界：两侧护栏内侧的雪堤（压扁的椭球）+ 贴地冰晶簇 + 路肩薄雪带。
func _add_snow_detail(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	var half: float = length / 2.0
	var banks: Array[Transform3D] = []
	var crystals: Array[Transform3D] = []
	var z: float = center_z - half + 1.5
	while z <= center_z + half - 1.0:
		for side: float in [-1.0, 1.0]:
			var bx: float = side * (TrackConfig.TRACK_WIDTH / 2.0 - 0.6)
			banks.append(Transform3D(Basis.IDENTITY, Vector3(bx, surface_y - 0.02, z))
				.scaled(Vector3(1.5, 0.55, 1.9)))
			if randf() < 0.5:
				crystals.append(Transform3D(Basis(Vector3.UP, randf() * TAU),
					Vector3(bx - side * 0.55, surface_y + 0.22, z + 0.7))
					.scaled(Vector3(0.22, 0.45, 0.22)))
		z += 4.0
	_add_multimesh(seg, _get_unit_sphere(), _get_struct_mat("snow_bank"), banks)
	_add_multimesh(seg, _get_unit_cone(), _get_struct_mat("ice_crystal"), crystals)

	var sheen: Array[Transform3D] = []
	for side: float in [-1.0, 1.0]:
		sheen.append(Transform3D(Basis.IDENTITY,
			Vector3(side * (TrackConfig.TRACK_WIDTH / 2.0 - 0.9), surface_y + 0.05, center_z))
			.scaled(Vector3(1.6, 0.02, maxf(length - 1.0, 1.0))))
	_add_multimesh(seg, _get_box(Vector3.ONE), _get_struct_mat("snow_sheen"), sheen)

## 熔岩险境：地面发光熔岩裂缝（细长扁盒，随机角度）+ 外缘黑曜石碎块。
func _add_lava_detail(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	var half: float = length / 2.0
	var cracks: Array[Transform3D] = []
	for i in 4:
		var cx: float = randf_range(-TrackConfig.TRACK_WIDTH / 2.0 + 1.0,
			TrackConfig.TRACK_WIDTH / 2.0 - 1.0)
		var cz: float = randf_range(center_z - half + 1.0, center_z + half - 1.0)
		var w: float = randf_range(1.2, 3.0)
		var rot := Basis(Vector3.UP, randf_range(-0.7, 0.7))
		cracks.append(Transform3D(rot, Vector3(cx, surface_y + 0.05, cz))
			.scaled(Vector3(w, 0.02, 0.16)))
	_add_multimesh(seg, _get_box(Vector3.ONE), _get_struct_mat("lava_crack"), cracks)

	var rocks: Array[Transform3D] = []
	for i in 4:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var rx: float = side * (TrackConfig.TRACK_WIDTH / 2.0 - randf_range(0.15, 0.55))
		var rz: float = randf_range(center_z - half + 1.0, center_z + half - 1.0)
		var s: float = randf_range(0.25, 0.5)
		rocks.append(Transform3D(Basis(Vector3.UP, randf() * TAU).rotated(Vector3.RIGHT, 0.5),
			Vector3(rx, surface_y + s * 0.3, rz)).scaled(Vector3(s, s * 0.8, s)))
	_add_multimesh(seg, _get_box(Vector3.ONE), _get_struct_mat("obsidian"), rocks)

## 星际轨道：地面能量格贴片（发光方片，强化科技感）+ 护栏顶的悬浮晶片。
func _add_space_detail(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	var half: float = length / 2.0
	var pads: Array[Transform3D] = []
	var z: float = center_z - half + 2.0
	while z <= center_z + half - 1.0:
		for side: float in [-1.0, 1.0]:
			pads.append(Transform3D(Basis.IDENTITY,
				Vector3(side * (TrackConfig.TRACK_WIDTH / 2.0 - 1.05), surface_y + 0.05, z))
				.scaled(Vector3(1.0, 0.02, 1.0)))
		z += 5.0
	_add_multimesh(seg, _get_box(Vector3.ONE), _get_struct_mat("tech_pad"), pads)

	var shards: Array[Transform3D] = []
	for i in 4:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var sz: float = center_z - half + 2.0 + float(i / 2) * (length - 3.0)
		var lift: float = randf_range(0.55, 1.1)
		shards.append(Transform3D(Basis(Vector3.UP, randf() * TAU).rotated(Vector3.RIGHT, 0.35),
			Vector3(side * (TrackConfig.TRACK_WIDTH / 2.0 + 0.1), surface_y + lift, sz))
			.scaled(Vector3(0.22, 0.55, 0.22)))
	_add_multimesh(seg, _get_unit_cone(), _get_struct_mat("crystal_shard"), shards)

## 把一组变换合批成一个 MultiMeshInstance3D（单 draw call）挂到段上。
## 与 TrackDecorator._build_multimesh 同一套做法：同类物件共享网格 + 材质。
func _add_multimesh(seg: Node3D, mesh: Mesh, mat: Material, transforms: Array[Transform3D]) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMeshInstance3D.new()
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.mesh = mesh
	data.instance_count = transforms.size()
	for i in transforms.size():
		data.set_instance_transform(i, transforms[i])
	mm.multimesh = data
	mm.material_override = mat
	seg.add_child(mm)

## 单位球（半径 0.5 / 高 1）：供 MultiMesh 按实例缩放成雪堤、花朵等。
func _get_unit_sphere() -> SphereMesh:
	if _unit_sphere_mesh != null:
		return _unit_sphere_mesh
	_unit_sphere_mesh = SphereMesh.new()
	_unit_sphere_mesh.radius = 0.5
	_unit_sphere_mesh.height = 1.0
	_unit_sphere_mesh.radial_segments = 10
	_unit_sphere_mesh.rings = 5
	return _unit_sphere_mesh

## 单位圆锥（底半径 0.5 / 高 1）：草簇、冰晶、晶片共用。
func _get_unit_cone() -> CylinderMesh:
	if _unit_cone_mesh != null:
		return _unit_cone_mesh
	_unit_cone_mesh = CylinderMesh.new()
	_unit_cone_mesh.top_radius = 0.0
	_unit_cone_mesh.bottom_radius = 0.5
	_unit_cone_mesh.height = 1.0
	_unit_cone_mesh.radial_segments = 10
	return _unit_cone_mesh

func _get_edge_mat() -> StandardMaterial3D:
	if _edge_mat != null:
		return _edge_mat
	_edge_mat = StandardMaterial3D.new()
	_edge_mat.albedo_color = accent
	_edge_mat.emission = accent
	_edge_mat.emission_energy = 0.8
	_edge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _edge_mat

func _edge_cluster_mesh() -> Mesh:
	if _edge_mesh_cache.has(map_id):
		return _edge_mesh_cache[map_id]
	var m: Mesh
	match map_id:
		"snow":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 0.4
			m = s
		"volcano":
			var s2 := SphereMesh.new()
			s2.radius = 0.35
			s2.height = 0.4
			m = s2
		"space":
			var b := BoxMesh.new()
			b.size = Vector3(0.6, 0.5, 0.6)
			m = b
		_:
			var k := CylinderMesh.new()
			k.top_radius = 0.0
			k.bottom_radius = 0.32
			k.height = 0.8
			m = k
	_edge_mesh_cache[map_id] = m
	return m

func _edge_cluster_scale() -> Vector3:
	match map_id:
		"snow":
			return Vector3(1.4, 0.5, 1.4)
		"volcano":
			return Vector3(1.0, 1.0, 1.0)
		"space":
			return Vector3(0.8, 0.8, 0.8)
	return Vector3(0.55, 1.0, 0.55)

func _get_edge_cluster_mat() -> StandardMaterial3D:
	if _edge_cluster_mat != null:
		return _edge_cluster_mat
	var m := StandardMaterial3D.new()
	match map_id:
		"snow":
			m.albedo_color = Color(0.92, 0.96, 1.0)
			m.roughness = 0.9
		"volcano":
			m.albedo_color = Color(0.9, 0.35, 0.1)
			m.emission = Color(1.0, 0.45, 0.1)
			m.emission_energy = 0.9
		"space":
			m.albedo_color = accent
			m.emission = accent
			m.emission_energy = 1.1
		_:
			m.albedo_color = Color(0.30, 0.55, 0.24)
			m.roughness = 0.9
	_edge_cluster_mat = m
	return m

## 里程碑标牌：每 10 段（200 米）在护栏外立一块「N m」标牌（无碰撞）。
func _maybe_add_milestone(seg: Node3D, surface_y: float) -> void:
	var idx := int(seg.get_meta("seg_index", 0))
	if idx <= 0 or idx % 10 != 0:
		return
	var meters := idx * int(TrackConfig.SEG_LEN)
	var side := -1.0 if (idx / 10) % 2 == 0 else 1.0
	var px := side * (TrackConfig.TRACK_WIDTH / 2.0 + 2.2)
	var post := MeshInstance3D.new()
	post.mesh = _get_box(Vector3(0.18, 2.6, 0.18))
	post.position = Vector3(px, surface_y + 1.3, 0.0)
	post.material_override = _get_edge_mat()
	seg.add_child(post)
	var lbl := Label3D.new()
	lbl.text = "%d m" % meters
	lbl.font_size = 96
	lbl.pixel_size = 0.005
	lbl.modulate = accent
	lbl.outline_size = 12
	lbl.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.shaded = false
	lbl.position = Vector3(px, surface_y + 2.9, 0.0)
	seg.add_child(lbl)

## 一段地面上的两侧护栏。
func _add_side_rails(seg: Node3D, center_z: float, length: float, surface_y: float) -> void:
	for x: float in [-TrackConfig.TRACK_WIDTH / 2.0, TrackConfig.TRACK_WIDTH / 2.0]:
		var rail := MeshInstance3D.new()
		rail.mesh = _get_box(Vector3(0.3, 0.7, length))
		rail.position = Vector3(x, surface_y - 0.15, center_z)
		rail.material_override = _get_struct_mat("rail")
		seg.add_child(rail)

## 两侧发光廊柱 + 顶灯。
func _add_pillars(seg: Node3D, surface_y: float) -> void:
	for sx: float in [-1.0, 1.0]:
		var px := sx * (TrackConfig.TRACK_WIDTH / 2.0 + 2.5)
		var pillar := MeshInstance3D.new()
		pillar.mesh = _get_box(Vector3(0.6, 4.0, 0.6))
		pillar.position = Vector3(px, surface_y + 2.0, 0.0)
		pillar.material_override = _get_struct_mat("pillar")
		seg.add_child(pillar)
		var orb := MeshInstance3D.new()
		orb.mesh = _get_orb_mesh()
		orb.position = Vector3(px, surface_y + 4.3, 0.0)
		orb.material_override = _get_struct_mat("orb")
		seg.add_child(orb)

## 断桥两端警示。
func _add_gap_warnings(seg: Node3D, y_off: float) -> void:
	var half: float = (TrackConfig.SEG_LEN - _gap_width) / 2.0
	var warn_mat := _get_struct_mat("gap_warn")
	for edge: float in [half, -half]:
		var strip := MeshInstance3D.new()
		strip.mesh = _get_box(Vector3(TrackConfig.TRACK_WIDTH, 0.07, 0.4))
		strip.position = Vector3(0.0, y_off + 0.54, edge)
		strip.material_override = warn_mat
		seg.add_child(strip)
		for sx: float in [-1.0, 1.0]:
			var px: float = sx * (TrackConfig.TRACK_WIDTH / 2.0 - 0.7)
			var post := MeshInstance3D.new()
			post.mesh = _get_box(Vector3(0.3, 2.4, 0.3))
			post.position = Vector3(px, y_off + 1.2, edge)
			post.material_override = warn_mat
			seg.add_child(post)
	var lbl := Label3D.new()
	lbl.text = "断桥 · 跳跃"
	lbl.font_size = 96
	lbl.pixel_size = 0.004
	lbl.modulate = Color(1.0, 0.35, 0.2)
	lbl.outline_size = 14
	lbl.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.shaded = false
	lbl.position = Vector3(0.0, y_off + 2.8, 0.0)
	seg.add_child(lbl)


## 出生安全区判定：前 3 段不生成任何可交互物。
func _is_safe_zone(world_z: float) -> bool:
	return absf(world_z) < TrackConfig.SAFE_ZONE

## 出生安全区内的纯装饰。
func _add_safe_zone_decor(seg: Node3D, y_off: float) -> void:
	# 这里要改写材质的自发光，不能借用 _mat() 的按色缓存（共享材质会被其它使用者读到），
	# 单独 new 两份，与改动前的行为一致。
	var plate_mat := StandardMaterial3D.new()
	plate_mat.albedo_color = accent
	plate_mat.roughness = 0.6
	plate_mat.emission = accent
	plate_mat.emission_energy = 0.5
	var arrow_mat := StandardMaterial3D.new()
	arrow_mat.albedo_color = Color(1.0, 0.92, 0.55)
	arrow_mat.roughness = 0.6
	arrow_mat.emission = Color(1.0, 0.85, 0.3)
	arrow_mat.emission_energy = 0.8
	for i in TrackConfig.LANE_COUNT:
		var x := TrackConfig.lane_x(i)
		for lz: float in [-8.0, -4.0, 0.0]:
			var plate := MeshInstance3D.new()
			plate.mesh = _get_box(Vector3(1.4, 0.02, 0.7))
			plate.position = Vector3(x, y_off + 0.51, lz)
			plate.material_override = plate_mat
			seg.add_child(plate)
	for az: float in [-7.0, -2.0]:
		for side: float in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			wing.mesh = _get_box(Vector3(1.8, 0.02, 0.5))
			wing.position = Vector3(side * 0.8, y_off + 0.52, az + 0.6)
			wing.rotation.y = -side * 0.6435
			wing.material_override = arrow_mat
			seg.add_child(wing)

## 高密度布置障碍/宝箱/台阶/动态道具。
## [param hev] 为垂直事件类型；斜坡/下降段不放静态障碍（避免难度不公平）。
func _populate(seg: Node3D, is_gap: bool = false, hev: int = HEV_NONE) -> void:
	if _segment_index <= 3:
		return
	if bool(seg.get_meta("gate", false)):
		if _segment_index % CHEST_EVERY == 0:
			_chest_pending = true
		_spawn_gate(seg)
		return
	if is_gap:
		if _segment_index % CHEST_EVERY == 0 or _chest_pending:
			_chest_pending = true
		return
	# 斜坡 / 下降 / 爬回段：不放静态障碍，也不放宝箱（宝箱会跟着段倾斜、悬空或埋在落差里），
	# 顺延到下一个平地段（高台段是平的，可以正常放）。
	if hev != HEV_NONE and hev != HEV_ELEVATED:
		if _segment_index % CHEST_EVERY == 0 or _chest_pending:
			_chest_pending = true
		return
	var has_chest: bool = (_segment_index % CHEST_EVERY == 0) or _chest_pending
	_chest_pending = false
	# 宝箱随机落在任意一条道上（每条道都可能刷出），并预留该道避免被障碍占用。
	var chest_lane: int = randi_range(0, TrackConfig.LANE_COUNT - 1) if has_chest else -1
	var reserved_lane: int = chest_lane
	# 斜坡 / 下降 / 回收段不放静态障碍，只允许高台段与平地段布置。
	var allow_static: bool = hev == HEV_NONE or hev == HEV_ELEVATED
	# 选择可站立物（单级台阶 / 多级楼梯 / 大平台）的车道与类型。
	var step_lane: int = -1
	var vert_kind: String = "none"
	if allow_static:
		var pick: Array = _pick_standable_lane(reserved_lane)
		step_lane = int(pick[0])
		vert_kind = String(pick[1])
	var usable: Array[int] = []
	for i in TrackConfig.LANE_COUNT:
		if i == reserved_lane:
			continue
		if i == step_lane:
			continue
		usable.append(i)
	usable.shuffle()
	var max_static_lanes: int = maxi(usable.size() - 1, 0)
	var occupied: Array[int] = []
	if allow_static:
		var max_tall: int = TrackConfig.LANE_COUNT - 2
		var tall_max: int = clampi(int(round(max_tall * density_mult)), 1, max_tall)
		var tall_count: int = randi_range(1, tall_max)
		tall_count = mini(tall_count, max_static_lanes)
		for i in mini(tall_count, usable.size()):
			var t_lane: int = usable[i]
			_spawn_barrier(seg, t_lane)
			occupied.append(t_lane)
		for i in range(tall_count, usable.size()):
			if occupied.size() >= max_static_lanes:
				break
			if randf() < min(0.85, 0.6 * density_mult):
				_spawn_hurdle(seg, usable[i])
				occupied.append(usable[i])
	if step_lane >= 0:
		match vert_kind:
			"stairs":
				_spawn_stairs(seg, step_lane)
			"platform":
				_spawn_platform(seg, step_lane)
			_:
				_spawn_step(seg, step_lane)
		occupied.append(step_lane)
	if has_chest:
		_spawn_chest(seg, chest_lane)
	# 回血道具：静态障碍与台阶之后、动态障碍之前 —— 只挑一条尚未被占用的车道。
	_maybe_spawn_heal(seg, occupied, reserved_lane)
	if allow_static:
		_maybe_spawn_moving(seg, occupied, reserved_lane)

## 绿色加号回血道具：按概率生成在一条空闲车道上。
## 调用点已排除闸门段 / 断桥段 / 斜坡段 / 出生 3 段 / 终点前 40 米（那些在上游 return），
## 这里只需保证车道不与宝箱、静态台阶、动态障碍抢同一格。
## 满血时仍会生成（拾取后由 GameManager.heal 返回 0，道具自己飘「生命已满」），
## 这样回血点对玩家来说是稳定可见的地形，而不是「满血就时有时无」。
func _maybe_spawn_heal(seg: Node3D, occupied: Array[int], reserved_lane: int) -> void:
	if _heal_gap > 0:
		_heal_gap -= 1
		return
	if randf() > HEAL_CHANCE:
		return
	var free_lanes: Array[int] = []
	for i in TrackConfig.LANE_COUNT:
		if i == reserved_lane or occupied.has(i):
			continue
		free_lanes.append(i)
	if free_lanes.is_empty():
		return
	var lane: int = free_lanes.pick_random()
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	var pickup := HealthPickupScript.new()
	seg.add_child(pickup)
	# z 与宝箱一致（CHEST_Z_OFFSET，约 -3 米）：避开滑块 / 旋转臂在段中心 z≈0 的横扫面。
	pickup.position = Vector3(TrackConfig.lane_x(lane), y_off + 0.9, CHEST_Z_OFFSET)
	occupied.append(lane)
	_heal_gap = HEAL_MIN_GAP_SEGS

## 选择可站立物（台阶 / 楼梯 / 大平台）的车道与类型。
## 返回 [lane:int, kind:String]；kind 为 "step" / "stairs" / "platform" / "none"。
func _pick_standable_lane(reserved_lane: int) -> Array:
	var r: float = randf()
	var stair_p: float = clampf(TrackConfig.STAIR_CHANCE * height_intensity, 0.0, 0.5)
	var plat_p: float = clampf(TrackConfig.PLATFORM_CHANCE * height_intensity, 0.0, 0.5)
	var step_p: float = clampf(0.30 * density_mult, 0.05, 0.6)
	var kind: String = "none"
	if r < stair_p:
		kind = "stairs"
	elif r < stair_p + plat_p:
		kind = "platform"
	elif r < stair_p + plat_p + step_p:
		kind = "step"
	else:
		return [-1, "none"]
	var candidates: Array[int] = []
	for i in TrackConfig.LANE_COUNT:
		if i == reserved_lane:
			continue
		candidates.append(i)
	if candidates.is_empty():
		return [-1, "none"]
	return [candidates.pick_random(), kind]

## 生成可站立的台阶（平台）。
func _spawn_step(seg: Node3D, lane: int) -> void:
	var step := StepProp.new()
	step.height = randf_range(TrackConfig.STEP_HEIGHT_MIN, TrackConfig.STEP_HEIGHT_MAX)
	step.accent = accent
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	step.position = Vector3(TrackConfig.lane_x(lane), y_off, 0.0)
	seg.add_child(step)
	seg.set_meta("step", true)
	seg.set_meta("step_lane", lane)

## 生成多级楼梯：STAIR_COUNT 级台阶逐级升高，总高 = STAIR_COUNT × STAIR_RISE。
## 玩家可从后侧逐级跑上，到达顶部后可跳下回到跑道面。
func _spawn_stairs(seg: Node3D, lane: int) -> void:
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	var surface_y: float = FLOOR_SURFACE_Y + y_off
	var step_w: float = TrackConfig.STEP_WIDTH
	var tread: float = TrackConfig.STAIR_TREAD
	var rise: float = TrackConfig.STAIR_RISE
	var count: int = TrackConfig.STAIR_COUNT
	# 台阶中心 z：从后往前（+z → -z）排列，每级升高 rise。
	# 最后一级顶部高度 = count × rise = 3.0m，与 ELEVATE_HEIGHT 对齐。
	for i in count:
		var top_h: float = (i + 1) * rise
		var box_h: float = top_h + StepProp.BASE_SINK
		var center_y: float = surface_y + top_h - box_h / 2.0
		var cz: float = 8.0 - float(i) * tread
		var step := StaticBody3D.new()
		var col := CollisionShape3D.new()
		var shp := BoxShape3D.new()
		shp.size = Vector3(step_w, box_h, tread)
		col.shape = shp
		col.position = Vector3(TrackConfig.lane_x(lane), center_y, cz)
		step.add_child(col)
		var body := MeshInstance3D.new()
		body.mesh = _get_box(Vector3(step_w, box_h, tread))
		body.position = Vector3(TrackConfig.lane_x(lane), center_y, cz)
		body.material_override = _get_stair_body_mat()
		step.add_child(body)
		var edge := MeshInstance3D.new()
		edge.mesh = _get_box(Vector3(step_w + 0.14, 0.09, tread + 0.1))
		edge.position = Vector3(TrackConfig.lane_x(lane), surface_y + top_h + 0.03, cz)
		edge.material_override = _get_block_edge_mat()
		step.add_child(edge)
		seg.add_child(step)
	seg.set_meta("stairs", true)
	seg.set_meta("stairs_lane", lane)

## 生成可跳上去站立的大平台（大方块）。
func _spawn_platform(seg: Node3D, lane: int) -> void:
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	var surface_y: float = FLOOR_SURFACE_Y + y_off
	var pw: float = TrackConfig.PLATFORM_WIDTH
	var pd: float = TrackConfig.PLATFORM_DEPTH
	var ph: float = TrackConfig.PLATFORM_HEIGHT
	var box_h: float = ph + StepProp.BASE_SINK
	var center_y: float = surface_y + ph - box_h / 2.0
	var plat := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shp := BoxShape3D.new()
	shp.size = Vector3(pw, box_h, pd)
	col.shape = shp
	col.position = Vector3(TrackConfig.lane_x(lane), center_y, 0.0)
	plat.add_child(col)
	var body := MeshInstance3D.new()
	body.mesh = _get_box(Vector3(pw, box_h, pd))
	body.position = Vector3(TrackConfig.lane_x(lane), center_y, 0.0)
	body.material_override = _get_platform_body_mat()
	plat.add_child(body)
	var edge := MeshInstance3D.new()
	edge.mesh = _get_box(Vector3(pw + 0.2, 0.1, pd + 0.2))
	edge.position = Vector3(TrackConfig.lane_x(lane), surface_y + ph + 0.04, 0.0)
	edge.material_override = _get_block_edge_mat()
	plat.add_child(edge)
	seg.add_child(plat)
	seg.set_meta("platform", true)
	seg.set_meta("platform_lane", lane)

## 高栏：较高，必须换道避开。
## 高度是玩法参数：BARRIER_HEIGHT 露出地面、BARRIER_SINK 埋入地面，
## 保证跳跃 apex（实测≈2.45m）越不过去，只能换道。
func _spawn_barrier(seg: Node3D, lane: int) -> void:
	var area := Hazard.make(Hazard.Kind.BARRIER)
	seg.add_child(area)
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	# 盒体底面埋入地面 BARRIER_SINK 米，顶面 = 地面 + BARRIER_HEIGHT 米。
	var h: float = BARRIER_HEIGHT + BARRIER_SINK
	area.position = Vector3(TrackConfig.lane_x(lane), y_off + FLOOR_SURFACE_Y + BARRIER_HEIGHT - h / 2.0, 0.0)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.7, h, 1.7)
	col.shape = shape
	area.add_child(col)
	var vis := MeshInstance3D.new()
	vis.mesh = _get_box(Vector3(1.7, h, 1.7))
	vis.material_override = _get_barrier_mat()
	area.add_child(vis)
	var stripe := MeshInstance3D.new()
	stripe.mesh = _get_box(Vector3(1.72, 0.25, 1.72))
	# 黄色警示条：与基线一致，横贯高栏上部（距顶面 0.3 米），提示「这是墙，跳不过去」。
	stripe.position = Vector3(0.0, h / 2.0 - 0.3, 0.0)
	stripe.material_override = _get_stripe_mat()
	area.add_child(stripe)
	area.body_entered.connect(_on_obstacle_hit.bind(area))

## 低栏：较矮，可跳跃越过。
func _spawn_hurdle(seg: Node3D, lane: int) -> void:
	var area := Hazard.make(Hazard.Kind.HURDLE)
	seg.add_child(area)
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	area.position = Vector3(TrackConfig.lane_x(lane), y_off + 0.3, 0.0)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.6, 0.6, 1.6)
	col.shape = shape
	area.add_child(col)
	var bar := MeshInstance3D.new()
	bar.mesh = _get_box(Vector3(1.7, 0.18, 0.18))
	bar.position = Vector3(0.0, 0.3, 0.0)
	bar.material_override = _mat(Color(1.0, 0.8, 0.1))
	area.add_child(bar)
	for sx: float in [-0.7, 0.7]:
		var post := MeshInstance3D.new()
		post.mesh = _get_hurdle_post_mesh()
		post.position = Vector3(sx, 0.0, 0.0)
		post.material_override = _mat(Color(0.2, 0.2, 0.2))
		area.add_child(post)
	area.body_entered.connect(_on_obstacle_hit.bind(area))

func _mat(col: Color) -> StandardMaterial3D:
	var cached: StandardMaterial3D = _mat_cache.get(col, null)
	if cached != null:
		return cached
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.6
	_mat_cache[col] = m
	return m

## 取一份共享盒体网格（按尺寸缓存）。调用方只读，不得改写返回的网格。
func _get_box(size: Vector3) -> BoxMesh:
	var cached: BoxMesh = _box_cache.get(size, null)
	if cached != null:
		return cached
	var b := BoxMesh.new()
	b.size = size
	_box_cache[size] = b
	return b

## 廊柱顶灯球（半径 0.35 / 高 0.7）：全图共用一份网格。
func _get_orb_mesh() -> SphereMesh:
	if _orb_mesh != null:
		return _orb_mesh
	_orb_mesh = SphereMesh.new()
	_orb_mesh.radius = 0.35
	_orb_mesh.height = 0.7
	return _orb_mesh

## 低栏立柱（半径 0.08 / 高 0.6）：全图共用一份网格。
func _get_hurdle_post_mesh() -> CylinderMesh:
	if _hurdle_post_mesh != null:
		return _hurdle_post_mesh
	_hurdle_post_mesh = CylinderMesh.new()
	_hurdle_post_mesh.top_radius = 0.08
	_hurdle_post_mesh.bottom_radius = 0.08
	_hurdle_post_mesh.height = 0.6
	return _hurdle_post_mesh

## 结构件共享材质（按用途缓存，颜色一律取地图主题色 accent）。
## 这些材质创建后从不被改写（受击闪红只发生在角色身上），共享不会串色。
func _get_struct_mat(key: String) -> StandardMaterial3D:
	var cached: StandardMaterial3D = _struct_mat_cache.get(key, null)
	if cached != null:
		return cached
	var m := StandardMaterial3D.new()
	match key:
		"rail":
			m.albedo_color = accent
			m.emission = accent
			m.emission_energy = 0.6
		"pillar":
			m.albedo_color = Color(0.1, 0.25, 0.35)
			m.emission = accent
			m.emission_energy = 0.5
		"orb":
			m.albedo_color = accent
			m.emission = accent
			m.emission_energy = 0.8
		"gap_warn":
			m.albedo_color = Color(1.0, 0.25, 0.15)
			m.emission = Color(1.0, 0.15, 0.05)
			m.emission_energy = 1.4
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		# ---- 地图专属赛道细节（草原 / 冰雪 / 熔岩 / 星际各四类）----
		"grass_plank":
			m.albedo_color = Color(0.34, 0.24, 0.13)
			m.roughness = 0.95
		"grass_tuft":
			m.albedo_color = Color(0.30, 0.62, 0.24)
			m.roughness = 0.9
		"grass_flower":
			m.albedo_color = Color(0.98, 0.97, 0.88)
			m.emission = Color(0.9, 0.9, 0.8)
			m.emission_energy = 0.25
		"snow_bank":
			m.albedo_color = Color(0.93, 0.97, 1.0)
			m.roughness = 0.95
		"snow_sheen":
			m.albedo_color = Color(0.86, 0.93, 1.0)
			m.roughness = 1.0
			m.emission = Color(0.55, 0.75, 1.0)
			m.emission_energy = 0.08
		"ice_crystal":
			m.albedo_color = Color(0.62, 0.86, 1.0)
			m.emission = Color(0.45, 0.78, 1.0)
			m.emission_energy = 0.45
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"lava_crack":
			m.albedo_color = Color(1.0, 0.48, 0.12)
			m.emission = Color(1.0, 0.32, 0.04)
			m.emission_energy = 1.6
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"obsidian":
			m.albedo_color = Color(0.08, 0.07, 0.10)
			m.roughness = 0.35
			m.metallic = 0.45
		"tech_pad":
			m.albedo_color = accent
			m.emission = accent
			m.emission_energy = 0.7
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"crystal_shard":
			m.albedo_color = accent.lightened(0.25)
			m.emission = accent
			m.emission_energy = 1.2
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_:
			m.albedo_color = accent
	_struct_mat_cache[key] = m
	return m

## 跑道表面材质（每张地图一份）：颜色与贴图都由地图决定，全段完全一致。
func _get_floor_mat() -> StandardMaterial3D:
	if _floor_mat != null:
		return _floor_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = track_color
	mat.roughness = 0.9
	# 主题表面纹理：让跑道不再是单一纯色块（贴图按地图生成一次并缓存）。
	mat.albedo_texture = DecorConfig.track_texture(map_id)
	# 高清外部贴图重复更密（细节更丰富）；无图退化时程序化噪点重复少一些也无妨。
	mat.uv1_scale = Vector3(6.0, 1.0, 12.0)
	_floor_mat = mat
	return _floor_mat

## 高栏主体材质（红色发光）：全地图所有高栏共用。
func _get_barrier_mat() -> StandardMaterial3D:
	if _barrier_mat != null:
		return _barrier_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.2, 0.18)
	mat.emission = Color(0.5, 0.05, 0.05)
	mat.emission_energy = 0.3
	_barrier_mat = mat
	return _barrier_mat

## 高栏黄色警示条材质：全地图共用。
func _get_stripe_mat() -> StandardMaterial3D:
	if _stripe_mat != null:
		return _stripe_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.1)
	mat.emission = Color(0.6, 0.5, 0.0)
	mat.emission_energy = 0.3
	_stripe_mat = mat
	return _stripe_mat

## 台阶 / 平台的灰色主体材质（两种颜色不同，各缓存一份）。
func _get_stair_body_mat() -> StandardMaterial3D:
	if _stair_body_mat != null:
		return _stair_body_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.44, 0.46, 0.55)
	mat.roughness = 0.85
	_stair_body_mat = mat
	return _stair_body_mat

func _get_platform_body_mat() -> StandardMaterial3D:
	if _platform_body_mat != null:
		return _platform_body_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.38, 0.4, 0.5)
	mat.roughness = 0.8
	_platform_body_mat = mat
	return _platform_body_mat

## 台阶 / 平台顶面的发光描边（地图主题色）：全地图共用。
func _get_block_edge_mat() -> StandardMaterial3D:
	if _block_edge_mat != null:
		return _block_edge_mat
	var mat := StandardMaterial3D.new()
	mat.albedo_color = accent
	mat.emission = accent
	mat.emission_energy = 1.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_block_edge_mat = mat
	return _block_edge_mat

func _spawn_chest(seg: Node3D, lane: int) -> void:
	var chest := Chest.new()
	seg.add_child(chest)
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	chest.position = Vector3(TrackConfig.lane_x(lane), y_off + 0.6, CHEST_Z_OFFSET)
	chest.setup(_random_rarity())
	chest.open_requested.connect(_on_chest_open_requested)

## 撞到障碍：按障碍种类扣除对应生命值，同一障碍只结算一次。
func _on_obstacle_hit(body: Node3D, area: Area3D) -> void:
	if not (body is Player):
		return
	if area.get_meta("used", false):
		return
	area.set_meta("used", true)
	var dmg := 1
	var lbl := "障碍"
	if area is Hazard:
		dmg = area.damage
		lbl = area.label
	EventBus.player_hit.emit(lbl, dmg)
	GameManager.damage(dmg)

func _on_chest_open_requested(chest: Chest) -> void:
	GameManager.open_chest(chest)

func _random_rarity() -> Chest.Rarity:
	var r := randf()
	if r < 0.6:
		return Chest.Rarity.COMMON
	if r < 0.9:
		return Chest.Rarity.RARE
	return Chest.Rarity.EPIC

## 答题闸门：横跨整条跑道。
func _spawn_gate(seg: Node3D) -> void:
	var gate := QuizGate.new()
	gate.seg = seg
	seg.add_child(gate)
	# 闸门位置取段中心世界坐标；切线取段的前向（水平）。
	var gate_pos: Vector3 = seg.global_position
	var gate_tangent: Vector3 = -seg.global_transform.basis.z
	gate_tangent.y = 0.0
	if gate_tangent.length() > 0.001:
		gate_tangent = gate_tangent.normalized()
	else:
		gate_tangent = Vector3(0.0, 0.0, -1.0)
	gate.setup(gate_pos, gate_tangent, accent)
	_gates.append(gate)

## 检测玩家是否抵达未开启的闸门：沿切线方向判断是否越过闸门平面。
## fwd = (player - gate_pos) · tangent；fwd<0 表示玩家在闸门后方，fwd>=0 表示已抵达/越过。
func _check_gates() -> void:
	if player == null:
		return
	for gate in _gates:
		if not gate.triggered:
			var fwd: float = (player.global_position - gate.gate_pos).dot(gate.gate_tangent)
			if fwd >= -0.9:
				# 已有闸门在答题 / 游戏结束时 open_gate 会拒绝开启。
				# 此时不能置 triggered，否则这道门会被永久跳过、却仍挡住玩家。
				if GameManager.frozen or GameManager.game_over:
					continue
				player.set_block(gate.gate_pos, gate.gate_tangent)
				gate.triggered = true
				GameManager.open_gate(gate)

## 按密度概率生成动态道具。
func _maybe_spawn_moving(seg: Node3D, occupied: Array[int], reserved_lane: int) -> void:
	if randf() > 0.32 * moving_density:
		return
	var kind := randi_range(0, 2)
	match kind:
		0:
			if reserved_lane < 0:
				_spawn_sliding(seg)
		1:
			_spawn_bobbing(seg, occupied, reserved_lane)
		2:
			if reserved_lane < 0:
				_spawn_rotor(seg)

func _spawn_sliding(seg: Node3D) -> void:
	var obs := MovingObstacle.new()
	obs.mode = MovingObstacle.Mode.SLIDE_X
	obs.amplitude = TrackConfig.TRACK_WIDTH / 2.0 - 1.0
	obs.speed = 1.6 * density_mult
	_build_obstacle_visual(obs, Color(0.95, 0.45, 0.1), 1.7, 1.6, 1.7, Hazard.Kind.SLIDER)
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	obs.position = Vector3(0.0, y_off + 0.9, 0.0)
	seg.add_child(obs)

func _spawn_bobbing(seg: Node3D, occupied: Array[int], reserved_lane: int) -> void:
	var free_lanes: Array[int] = []
	for i in TrackConfig.LANE_COUNT:
		if i == reserved_lane:
			continue
		if not occupied.has(i):
			free_lanes.append(i)
	if free_lanes.is_empty():
		return
	if TrackConfig.LANE_COUNT - occupied.size() < 2:
		return
	var lane: int = free_lanes.pick_random()
	var obs := MovingObstacle.new()
	obs.mode = MovingObstacle.Mode.BOB_Y
	obs.amplitude = 0.6
	obs.speed = 2.4 * density_mult
	_build_obstacle_visual(obs, Color(1.0, 0.85, 0.1), 1.6, 1.2, 1.6, Hazard.Kind.BOUNCER)
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	obs.position = Vector3(TrackConfig.lane_x(lane), y_off + 1.0, 0.0)
	seg.add_child(obs)

func _spawn_rotor(seg: Node3D) -> void:
	var obs := MovingObstacle.new()
	obs.mode = MovingObstacle.Mode.ROTATE
	obs.speed = 1.5 * density_mult
	var arm := Node3D.new()
	arm.name = "arm"
	var len := TrackConfig.TRACK_WIDTH / 2.0 - 0.5
	var beam := MeshInstance3D.new()
	beam.mesh = _get_box(Vector3(len, 0.6, 0.6))
	beam.position = Vector3(len / 2.0, 0.0, 0.0)
	beam.material_override = _mat(Color(0.9, 0.3, 0.4))
	arm.add_child(beam)
	var area := Hazard.make(Hazard.Kind.ROTOR)
	var col := CollisionShape3D.new()
	var shp := BoxShape3D.new()
	shp.size = Vector3(len, 0.8, 0.8)
	col.shape = shp
	area.add_child(col)
	area.position = Vector3(len / 2.0, 0.0, 0.0)
	area.body_entered.connect(_on_obstacle_hit.bind(area))
	arm.add_child(area)
	obs.add_child(arm)
	var y_off: float = float(seg.get_meta("y_off", 0.0))
	obs.position = Vector3(0.0, y_off + 1.3, 0.0)
	seg.add_child(obs)

func _build_obstacle_visual(obs: Node3D, col: Color, w: float, h: float, d: float, kind: int) -> void:
	var area := Hazard.make(kind)
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = Vector3(w, h, d)
	c.shape = s
	area.add_child(c)
	obs.add_child(area)
	var vis := MeshInstance3D.new()
	vis.mesh = _get_box(Vector3(w, h, d))
	vis.material_override = _mat(col)
	obs.add_child(vis)
	area.body_entered.connect(_on_obstacle_hit.bind(area))

func _recycle(seg: Node3D) -> void:
	_invalidate_query()
	_segments.erase(seg)
	_gates = _gates.filter(func(g: QuizGate) -> bool: return g.seg != seg)
	seg.queue_free()
