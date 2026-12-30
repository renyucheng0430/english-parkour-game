class_name Player
extends CharacterBody3D

## 跑酷角色：低多边形人形（分色衣着/头发/眼睛/背包），自动向前奔跑并随距离加速；
## 通过换道（左右/摇杆）与跳跃（空格/按钮）躲避障碍。跑步时四肢摆动、身体起伏。

const BASE_SPEED: float = 16.0

## ============================================================
## 角色外观形态（双形态）
## ============================================================
## 经典方块人：派对改造之前的写实低多边形人（4 张无尽跑酷地图默认外观）。
const STYLE_CLASSIC := "classic"
## 蛋仔派对蛋形人：圆润蛋身 + 糖果配色（独立「平台跳跃」地图外观）。
const STYLE_EGG := "egg"

## ============================================================
## 跳跃曲线（三段式：起跳重力小 → 顶点短暂滞空 → 下落重力大）
## ============================================================
## 起跳初速度（m/s）。配合下面的重力，实测 apex ≈ 2.30m，容差见 TrackConfig 垂直分层注释。
const JUMP_VELOCITY: float = 12.6
## 上升段重力（m/s²）：偏大 → 起跳干脆、不拖泥带水。
const GRAVITY_RISE: float = 35.0
## 下落段重力（m/s²）：明显大于上升 → 下落比上升快，消除「均匀抛物线发飘」。
const GRAVITY_FALL: float = 52.0
## 顶点滞空：|竖直速度| 小于该值时重力乘 APEX_HANG_SCALE，制造约 0.18s 的顶点悬停。
const APEX_HANG_SPEED: float = 1.6
const APEX_HANG_SCALE: float = 0.5
## 兼容常量：平台跳跃模式（PlatformPlayer）以此作为基础重力。
const GRAVITY: float = 35.0

## 台阶辅助：≤此高度的台阶可直接跑上去，无需精确起跳（米）。
const STEP_ASSIST_MAX: float = 0.6
## 胶囊底面相对原点的高度（半径 0.4 + 圆柱半高 0.3 = 0.7）。
const FOOT_OFFSET: float = 0.7
## 土狼时间：离开地面后仍可跳跃的宽容窗口（秒）。
const COYOTE_TIME: float = 0.12
## 跳跃缓冲：落地前提前按跳跃也能起跳的宽容窗口（秒）。
const JUMP_BUFFER_TIME: float = 0.15
## 换道横向速度上限（m/s）：极限图下 (target-current)*14 会瞬时冲到 30+，钳制以抑制过冲穿墙。
const MAX_LATERAL_SPEED: float = 20.0
## 空中横向操控系数（相对地面换道力度）：能微调变道，但不会瞬间横移。
const AIR_CONTROL: float = 0.8
## 空中前进惯性加速度（m/s²）：空中松手不会瞬间失速，仍可加速/刹车微调。
const AIR_ACCEL: float = 40.0
## 障碍扫掠射线的最大跳数：穿透非障碍 Area3D 时继续向前扫的上限。
const SWEEP_MAX_HOPS: int = 4

## ============================================================
## 飞行（I to fly）
## ============================================================
## 飞行时玩家原点相对「脚下地面」的高度（米）：脚下是斜坡/抬升段/落层都能自动贴合，
## 不会像固定世界高度那样钻进抬升段地面。胶囊底面 = 此高度 - FOOT_OFFSET ≈ 3.6m，
## 高于所有地面障碍（红色高栏顶面 3.0m），飞行期间不会撞到障碍。
const FLY_HEIGHT: float = 4.3
## 飞行高度跟随地面的收敛速度（越大越紧跟起伏，越小越平滑）。
const FLY_FOLLOW: float = 5.0
## 飞行前视探测距离（米）：提前抬起高度，避免高台/台阶边缘擦身而过。
const FLY_LOOKAHEAD: float = 4.0
## 飞行结束后的滑翔重力系数（<1 让落地过渡柔和，不硬砸地面）。
const GLIDE_GRAVITY_SCALE: float = 0.55

## 当前所在跑道索引（0=最左，TrackConfig.mid_lane()=中间道）。
## 车道数量与位置统一由 world/TrackConfig.gd 管理。
@export var lane_index: int = 2

## 跑道生成器引用（由 Game 注入），用于查询玩家所在位置的切线/法线局部坐标系。
@export var track: TrackGenerator = null

var _run_phase: float = 0.0
var current_speed: float = 0.0

## 角色外观形态："classic" = 派对改造前的低多边形方块人（跑酷地图用）；
## "egg" = 《蛋仔派对》风的圆润蛋形小人（平台跳跃地图用）。
## 必须在 _build() 之前设定好（_build() 依据它决定建模分支）。
var body_style: String = "classic"

## 速度倍率（由地图难度决定）；摇杆/键盘纵向输入决定的前进量。
var speed_mult: float = 1.0
var _joy_fwd: float = 0.0

## 闸门阻挡：未答题前不能越过闸门平面。用闸门世界坐标 + 该处切线判定（弯道适配）。
var block_pos: Vector3 = Vector3.ZERO
var block_tangent: Vector3 = Vector3.ZERO
var block_active: bool = false

## 是否已经播报过「坠落！」提示：避免掉落后每帧重复生成飘字。
var _fall_reported: bool = false

## 土狼时间计时器（离开地面后仍可跳跃）。
var _coyote_timer: float = 0.0
## 跳跃缓冲计时器（提前按跳跃也能在落地时起跳）。
var _jump_buffer_timer: float = 0.0
## 空中前进惯性速度：起跳瞬间锁定速度，空中只做有限加减速（松手不瞬间失速）。
var _air_fwd_speed: float = 0.0
## 飞行结束后的柔和滑翔状态（落地即结束）。
var _gliding: bool = false
## 上一帧是否在飞行：用于检测「刚好落地/刚结束飞行」的过渡帧。
var _was_flying: bool = false
## 最近一次探测到的脚下地面高度（断桥缺口处沿用上一次，避免飞行高度突降）。
var _last_ground_y: float = 0.5

## 复用的物理射线查询参数。跑酷每帧要做 5~6 次射线（障碍扫掠 3 条 + 地面 + 台阶辅助
## + 台阶头部空间），每次 PhysicsRayQueryParameters3D.create() 都会新分配一个对象，
## 低端机上属于纯分配开销。两种互不重叠的查询各留一份复用对象，每次只改 from/to：
## intersect_ray 会即时拷贝参数，同一帧内复用不会串场。
var _ray_body: PhysicsRayQueryParameters3D
var _ray_area: PhysicsRayQueryParameters3D
## 障碍扫掠的横向偏移（左/中/右）。低画质档位只扫左右两条（少三分之一的射线查询），
## 中/高档保持三条；判定阈值不变，只影响「高速单帧跨过薄碰撞盒」的补偿精度。
var _sweep_sides: Array[float] = []

var _leg_l: Node3D
var _leg_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _torso: Node3D
var _shadow: MeshInstance3D

## 头顶 3D 血条（由 _build 创建，始终朝向相机）。
var _hp_bar: HealthBar
## 飞行翅膀容器（由 _build 创建并挂到 _torso，默认隐藏，飞行时可见并扇动）。
var _wings: Node3D
## 人体各部件的材质与其原始颜色，受击闪红时临时改写再恢复。
var _body_mats: Array[StandardMaterial3D] = []
var _body_base_colors: Array[Color] = []
## 受击闪红的补间动画。
var _flash_tween: Tween

func _ready() -> void:
	lane_index = TrackConfig.mid_lane()
	# 斜坡贴地：保证玩家跑上斜坡时不飞离地面。
	floor_snap_length = 1.0
	# 高速贴墙安全边距（默认 0.001）：加大后换道/前进高速下不易嵌入障碍碰撞盒。
	safe_margin = 0.06
	_init_ray_queries()
	_build()
	# 接收触屏/虚拟摇杆控制信号
	EventBus.ui_move_left.connect(_on_ui_left)
	EventBus.ui_move_right.connect(_on_ui_right)
	EventBus.ui_jump.connect(_on_ui_jump)
	EventBus.ui_forward.connect(_on_ui_forward)
	# 受击反馈（血条闪红 / 飘字 / 身体闪红）
	EventBus.player_damaged.connect(_on_damaged)
	EventBus.player_blocked.connect(_on_blocked)
	EventBus.player_hit.connect(_on_hit)
	# 复活后把玩家从深渊/断桥缺口拉回安全位置
	EventBus.game_revived.connect(_on_revived)

## 初始化两份复用的射线查询参数（地面/台阶查实体，障碍扫掠查 Area）。
func _init_ray_queries() -> void:
	_ray_body = PhysicsRayQueryParameters3D.new()
	_ray_body.collide_with_bodies = true
	_ray_body.collide_with_areas = false
	_ray_body.exclude = [get_rid()]

	_ray_area = PhysicsRayQueryParameters3D.new()
	_ray_area.collide_with_bodies = false
	_ray_area.collide_with_areas = true
	_ray_area.collision_mask = 0xFFFFFFFF

	# 画质档位决定扫掠条数（3 = 左/中/右，2 = 左/右）。
	# 逐个 append 而不是整体赋字面量数组：Array[float] 的赋值转换在不同引擎小版本上
	# 表现不完全一致，这里取最稳的写法。
	_sweep_sides.clear()
	_sweep_sides.append(-0.30)
	if Quality.sweep_ray_sides() >= 3:
		_sweep_sides.append(0.0)
	_sweep_sides.append(0.30)

## 运行时构建碰撞体与角色外观，避免手写 .tscn。
## 按 body_style 分派两种外观：
##   - STYLE_CLASSIC：派对改造之前的低多边形方块人（4 张无尽跑酷地图默认）。
##   - STYLE_EGG：《蛋仔派对》圆润蛋形人（独立「平台跳跃」地图）。
## 碰撞胶囊与 _torso 根节点两种形态共用，视觉细节各自构建。
func _build() -> void:
	# 碰撞胶囊（半径 0.4，总高 1.4 → 底部在原点下方 0.7 处，见 FOOT_OFFSET）
	var coll := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.4
	coll.shape = cap
	add_child(coll)

	_torso = Node3D.new()
	add_child(_torso)

	if body_style == STYLE_EGG:
		_build_egg()
	else:
		_build_classic()

## 经典形态：派对改造之前的低多边形方块人（严格对齐 Git 基线 HEAD 的建模）。
## 蓝上衣 BoxMesh 躯干 + 深蓝裤子 + 橙色背包 + 肤色 SphereMesh 头 + 棕色头发半球 + 黑眼睛。
func _build_classic() -> void:
	# 躯干（蓝色上衣）
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.7, 0.85, 0.4)
	body.mesh = bm
	body.position = Vector3(0.0, 0.15, 0.0)
	body.material_override = _mat(Color(0.18, 0.45, 0.95))
	_torso.add_child(body)

	# 裤子（深蓝）
	var pants := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.66, 0.35, 0.38)
	pants.mesh = pm
	pants.position = Vector3(0.0, -0.3, 0.0)
	pants.material_override = _mat(Color(0.12, 0.2, 0.4))
	_torso.add_child(pants)

	# 背包（橙色，增加辨识度）
	var pack := MeshInstance3D.new()
	var km := BoxMesh.new()
	km.size = Vector3(0.45, 0.5, 0.25)
	pack.mesh = km
	pack.position = Vector3(0.0, 0.1, 0.32)
	pack.material_override = _mat(Color(0.95, 0.5, 0.15))
	_torso.add_child(pack)

	# 头（肤色）
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.28
	hm.height = 0.56
	head.mesh = hm
	head.position = Vector3(0.0, 0.8, 0.0)
	head.material_override = _mat(Color(0.95, 0.8, 0.65))
	_torso.add_child(head)

	# 头发（棕色半球）
	var hair := MeshInstance3D.new()
	var am := SphereMesh.new()
	am.radius = 0.3
	am.height = 0.3
	hair.mesh = am
	hair.position = Vector3(0.0, 0.95, -0.02)
	hair.material_override = _mat(Color(0.35, 0.22, 0.12))
	hair.scale = Vector3(1.0, 0.6, 1.0)
	_torso.add_child(hair)

	# 眼睛（朝前 -z）
	for ex in [-0.11, 0.11]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.05
		em.height = 0.1
		eye.mesh = em
		eye.position = Vector3(ex, 0.82, -0.25)
		eye.material_override = _mat(Color(0.1, 0.1, 0.1))
		_torso.add_child(eye)

	# 四肢（带枢轴，便于摆腿摆臂）
	_leg_l = _make_limb(Vector3(-0.18, -0.35, 0.0), Color(0.12, 0.2, 0.4), 0.75)
	_leg_r = _make_limb(Vector3(0.18, -0.35, 0.0), Color(0.12, 0.2, 0.4), 0.75)
	_arm_l = _make_limb(Vector3(-0.45, 0.5, 0.0), Color(0.18, 0.45, 0.95), 0.7)
	_arm_r = _make_limb(Vector3(0.45, 0.5, 0.0), Color(0.18, 0.45, 0.95), 0.7)
	add_child(_leg_l)
	add_child(_leg_r)
	add_child(_arm_l)
	add_child(_arm_r)

	_build_ground_shadow()
	_build_hp_bar()

	# 飞行翅膀：经典风低饱和浅蓝灰（跑酷模式同样支持 I 键飞行，不能只给蛋形配翅膀）。
	_build_wings(Color(0.72, 0.78, 0.88), true)

## 蛋形形态：《蛋仔派对》风的圆润蛋形小人（头身合一的竖向椭球 + 大眼睛 + 腮红 + 人物细节）。
func _build_egg() -> void:
	# 视觉放大：只缩放蛋身/五官所在的视觉根节点，碰撞胶囊与玩法逻辑不受影响。
	_torso.scale = Vector3.ONE * 1.25

	# 蛋形身体：头身合一的一整颗竖向椭球（奶白 glossy 质感）
	var body := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.5
	bm.height = 1.0
	body.mesh = bm
	body.scale = Vector3(0.9, 1.2, 0.9)
	body.position = Vector3(0.0, 0.15, 0.0)
	# 同样要 duplicate：glossy(CREAM) 是共享缓存的蛋身/装饰通用材质，闪红会串色。
	var body_mat := PartyTheme.glossy(PartyTheme.CREAM).duplicate() as StandardMaterial3D
	_body_mats.append(body_mat)
	_body_base_colors.append(PartyTheme.CREAM)
	body.material_override = body_mat
	_torso.add_child(body)

	# 成对部件共享材质（避免循环 new）
	var eye_white_mat := _mat(PartyTheme.WHITE)
	var pupil_mat := _mat(PartyTheme.CHOCO)
	var blush_mat := _mat(PartyTheme.STRAWBERRY)

	# 大眼睛：奶白眼白 + 巧克力色瞳孔（朝前 -z）
	for ex in [-0.2, 0.2]:
		var white := MeshInstance3D.new()
		var wm := SphereMesh.new()
		wm.radius = 0.13
		wm.height = 0.26
		white.mesh = wm
		white.position = Vector3(ex, 0.38, -0.40)
		white.material_override = eye_white_mat
		_torso.add_child(white)

		var pupil := MeshInstance3D.new()
		var pm := SphereMesh.new()
		pm.radius = 0.072
		pm.height = 0.144
		pupil.mesh = pm
		pupil.position = Vector3(ex, 0.38, -0.50)
		pupil.material_override = pupil_mat
		_torso.add_child(pupil)

	# 粉色腮红（小扁球，贴在眼睛下方两侧）
	for bx in [-0.3, 0.3]:
		var blush := MeshInstance3D.new()
		var bsm := SphereMesh.new()
		bsm.radius = 0.1
		bsm.height = 0.2
		blush.mesh = bsm
		blush.scale = Vector3(1.0, 0.6, 0.4)
		blush.position = Vector3(bx, 0.24, -0.36)
		blush.material_override = blush_mat
		_torso.add_child(blush)

	# 糖果挂件（替代背包）：蛋背后一颗葡萄紫小糖球
	var charm := MeshInstance3D.new()
	var cm := SphereMesh.new()
	cm.radius = 0.18
	cm.height = 0.36
	charm.mesh = cm
	charm.position = Vector3(0.0, 0.1, 0.42)
	charm.material_override = _mat(PartyTheme.GRAPE)
	_torso.add_child(charm)

	# 小手小脚（短胶囊枢轴，随跑步摆动；变量名与节点类型保持不变）
	_leg_l = _make_limb(Vector3(-0.22, -0.4, 0.0), PartyTheme.SKY, 0.34)
	_leg_r = _make_limb(Vector3(0.22, -0.4, 0.0), PartyTheme.SKY, 0.34)
	_arm_l = _make_limb(Vector3(-0.5, 0.05, 0.0), PartyTheme.MINT, 0.32)
	_arm_r = _make_limb(Vector3(0.5, 0.05, 0.0), PartyTheme.MINT, 0.32)
	add_child(_leg_l)
	add_child(_leg_r)
	add_child(_arm_l)
	add_child(_arm_r)

	_build_ground_shadow()
	_build_hp_bar()

	# ===== 人物形象精修（程序化追加，共享材质 / 通过 _mat 登记以自动参与受击闪红） =====
	# 眉毛：两条巧克力色细扁球，位于眼睛上方微微倾斜，让表情有神（复用瞳孔材质）。
	for d_bx in [-0.2, 0.2]:
		var d_brow := MeshInstance3D.new()
		var d_brow_mesh := SphereMesh.new()
		d_brow_mesh.radius = 0.11
		d_brow_mesh.height = 0.05
		d_brow.mesh = d_brow_mesh
		d_brow.scale = Vector3(1.0, 1.0, 0.55)
		d_brow.position = Vector3(d_bx, 0.56, -0.42)
		d_brow.rotation.z = -0.20 if d_bx < 0.0 else 0.20
		d_brow.material_override = pupil_mat
		_torso.add_child(d_brow)

	# 嘴巴：两眼下方中间一颗深粉小扁球（复用腮红材质）。
	var d_mouth := MeshInstance3D.new()
	var d_mouth_mesh := SphereMesh.new()
	d_mouth_mesh.radius = 0.09
	d_mouth_mesh.height = 0.10
	d_mouth.mesh = d_mouth_mesh
	d_mouth.scale = Vector3(1.2, 0.6, 0.45)
	d_mouth.position = Vector3(0.0, 0.14, -0.45)
	d_mouth.material_override = blush_mat
	_torso.add_child(d_mouth)

	# 耳朵/侧鳍：两侧小扁球，比身体奶白略深，增加轮廓（共享一份新材质）。
	var d_ear_mat := _mat(Color(0.90, 0.85, 0.76))
	for d_ex in [-0.46, 0.46]:
		var d_ear := MeshInstance3D.new()
		var d_ear_mesh := SphereMesh.new()
		d_ear_mesh.radius = 0.14
		d_ear_mesh.height = 0.22
		d_ear.mesh = d_ear_mesh
		d_ear.scale = Vector3(0.55, 1.0, 0.9)
		d_ear.position = Vector3(d_ex, 0.30, 0.02)
		d_ear.material_override = d_ear_mat
		_torso.add_child(d_ear)

	# 头顶糖果发饰：一根柠檬黄细糖棍 + 一颗草莓粉糖球。
	var d_stick_mat := _mat(PartyTheme.LEMON)
	var d_stick := MeshInstance3D.new()
	var d_stick_mesh := CylinderMesh.new()
	d_stick_mesh.top_radius = 0.035
	d_stick_mesh.bottom_radius = 0.035
	d_stick_mesh.height = 0.30
	d_stick.mesh = d_stick_mesh
	d_stick.position = Vector3(0.0, 0.92, 0.0)
	d_stick.rotation.z = 0.22
	d_stick.material_override = d_stick_mat
	_torso.add_child(d_stick)

	var d_top := MeshInstance3D.new()
	var d_top_mesh := SphereMesh.new()
	d_top_mesh.radius = 0.13
	d_top_mesh.height = 0.26
	d_top.mesh = d_top_mesh
	d_top.position = Vector3(0.06, 1.07, 0.0)
	d_top.material_override = blush_mat
	_torso.add_child(d_top)

	# 领结/围巾：脖子一圈薄荷绿细环 + 前方一个小方结。
	var d_scarf_mat := _mat(PartyTheme.MINT)
	var d_ring := MeshInstance3D.new()
	var d_ring_mesh := TorusMesh.new()
	d_ring_mesh.inner_radius = 0.30
	d_ring_mesh.outer_radius = 0.38
	d_ring.mesh = d_ring_mesh
	d_ring.rotation.x = -PI / 2.0
	d_ring.position = Vector3(0.0, -0.40, 0.0)
	d_ring.material_override = d_scarf_mat
	_torso.add_child(d_ring)

	var d_knot := MeshInstance3D.new()
	var d_knot_mesh := BoxMesh.new()
	d_knot_mesh.size = Vector3(0.14, 0.14, 0.08)
	d_knot.mesh = d_knot_mesh
	d_knot.position = Vector3(0.0, -0.40, -0.44)
	d_knot.material_override = d_scarf_mat
	_torso.add_child(d_knot)

	# 手脚末端小糖球：给四肢枢轴各加一颗同色系糖球，随摆动更生动。
	var d_sky_mat := _mat(PartyTheme.SKY)
	var d_pivots: Array[Node3D] = [_leg_l, _leg_r, _arm_l, _arm_r]
	var d_y := [-0.34, -0.34, -0.32, -0.32]
	var d_mats: Array[StandardMaterial3D] = [d_sky_mat, d_sky_mat, d_scarf_mat, d_scarf_mat]
	for d_i in d_pivots.size():
		var d_ball := MeshInstance3D.new()
		var d_ball_mesh := SphereMesh.new()
		d_ball_mesh.radius = 0.10
		d_ball_mesh.height = 0.20
		d_ball.mesh = d_ball_mesh
		d_ball.position = Vector3(0.0, float(d_y[d_i]), 0.0)
		d_ball.material_override = d_mats[d_i]
		d_pivots[d_i].add_child(d_ball)

	# 飞行翅膀：两片扁平糖果椭球，挂在 _torso 背后，默认隐藏，飞行时由 _update_wings 显隐并扇动。
	_build_wings(PartyTheme.LAVENDER, false)

	# 脚下光环：薄的奶白半透明圆环，挂在根节点（不随 _torso 缩放/摆动），作落点标识。
	# 独立 unshaded 材质（与 _shadow 一致，不登记 _body_mats，避免闪红破坏半透明观感）。
	var d_halo := MeshInstance3D.new()
	var d_halo_mesh := TorusMesh.new()
	d_halo_mesh.inner_radius = 0.48
	d_halo_mesh.outer_radius = 0.55
	d_halo.mesh = d_halo_mesh
	d_halo.rotation.x = -PI / 2.0
	var d_hcol := PartyTheme.CREAM
	d_hcol.a = 0.55
	var d_hmat := StandardMaterial3D.new()
	d_hmat.albedo_color = d_hcol
	d_hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	d_hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	d_halo.material_override = d_hmat
	d_halo.position.y = -0.66
	add_child(d_halo)

## 地面阴影：贴地的黑色半透明圆盘，跳跃时保持在地面（两种形态共用）。
func _build_ground_shadow() -> void:
	_shadow = MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.55
	sm.bottom_radius = 0.55
	sm.height = 0.02
	_shadow.mesh = sm
	_shadow.rotation.x = -PI / 2.0
	var shmat := StandardMaterial3D.new()
	shmat.albedo_color = Color(0.0, 0.0, 0.0)
	shmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shmat.albedo_color.a = 0.35
	shmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow.material_override = shmat
	_shadow.position.y = -1.08
	add_child(_shadow)

## 头顶血条：始终朝向相机，显示当前/上限生命值（两种形态共用）。
func _build_hp_bar() -> void:
	_hp_bar = HealthBar.new()
	_hp_bar.position = Vector3(0.0, 1.55, 0.0)
	add_child(_hp_bar)

## 飞行翅膀：两片扁平椭球挂在 _torso 背后，默认隐藏，飞行时由 _update_wings 显隐并扇动。
## [param color] 翅膀颜色；[param glow] 为 true 时额外叠加自发光（经典形态用）。
func _build_wings(color: Color, glow: bool) -> void:
	_wings = Node3D.new()
	_wings.visible = false
	var wing_mat := _mat(color)
	if glow:
		wing_mat.emission_enabled = true
		wing_mat.emission = color
		wing_mat.emission_energy_multiplier = 0.25
	for sx in [-1.0, 1.0]:
		var wing := MeshInstance3D.new()
		var wm := SphereMesh.new()
		wm.radius = 0.34
		wm.height = 0.50
		wing.mesh = wm
		wing.scale = Vector3(1.0, 1.0, 0.18)
		wing.position = Vector3(sx * 0.44, 0.30, 0.34)
		wing.material_override = wing_mat
		_wings.add_child(wing)
	_torso.add_child(_wings)

## 创建人体部件材质，并登记到列表以便受击闪红。
## 按 body_style 分派：经典形态用基线的朴素 StandardMaterial3D，蛋形形态用派对糖果材质。
func _mat(col: Color) -> StandardMaterial3D:
	if body_style == STYLE_EGG:
		return _mat_egg(col)
	return _mat_classic(col)

## 经典形态材质：基线实现（每次 new 一个独立材质，便于单独改写自发光等参数）。
func _mat_classic(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.7
	_body_mats.append(m)
	_body_base_colors.append(col)
	return m

## 蛋形形态材质：《蛋仔派对》糖果质感。
## 注意必须是 duplicate()：PartyTheme.candy() 返回的是**全局静态缓存**的共享材质，
## 而本类会把材质登记进 _body_mats，受击时直接改写 albedo_color 做闪红。
## 不复制的话闪红会连带把场景里同色的糖果装饰（闸门立柱、宝箱、还原点等）一起染红，
## 而且闪红补间没跑完就切场景时，红色会残留在这份静态缓存里、带进下一局。
func _mat_egg(col: Color) -> StandardMaterial3D:
	var m := PartyTheme.candy(col, 0.08).duplicate() as StandardMaterial3D
	_body_mats.append(m)
	_body_base_colors.append(col)
	return m

## 创建带枢轴的四肢部件（挂到根节点，便于摆腿摆臂）。
## 经典形态沿用基线的方块四肢，蛋形形态用圆润胶囊四肢。
func _make_limb(pivot_pos: Vector3, col: Color, len: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = pivot_pos
	var limb := MeshInstance3D.new()
	if body_style == STYLE_EGG:
		var lm := CapsuleMesh.new()
		lm.radius = 0.14
		lm.height = maxf(len, 0.3)
		limb.mesh = lm
	else:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.2, len, 0.2)
		limb.mesh = bm
	limb.position = Vector3(0.0, -len / 2.0, 0.0)
	limb.material_override = _mat(col)
	pivot.add_child(limb)
	return pivot

## 是否处于可操作状态（未被答题冻结且未结束）。
func _can_control() -> bool:
	return not (GameManager.frozen or GameManager.game_over)

func try_move_left() -> void:
	if not _can_control():
		return
	lane_index = max(0, lane_index - 1)

func try_move_right() -> void:
	if not _can_control():
		return
	lane_index = min(TrackConfig.LANE_COUNT - 1, lane_index + 1)

func try_jump() -> void:
	if not _can_control():
		return
	# 跳跃缓冲：记录跳跃意图，由 _physics_process 在着地/土狼窗口内消费。
	_jump_buffer_timer = JUMP_BUFFER_TIME

func _on_ui_left() -> void:
	try_move_left()

func _on_ui_right() -> void:
	try_move_right()

func _on_ui_jump() -> void:
	try_jump()

## 摇杆纵向输入：value 范围 -1(后退) ~ 1(全速前进)，0 表示松手。
func _on_ui_forward(value: float) -> void:
	_joy_fwd = value

func _unhandled_input(event: InputEvent) -> void:
	if GameManager.frozen or GameManager.game_over:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_A, KEY_LEFT:
				try_move_left()
			KEY_D, KEY_RIGHT:
				try_move_right()
			KEY_SPACE:
				try_jump()

func _physics_process(delta: float) -> void:
	var frozen := GameManager.frozen or GameManager.game_over
	var flying := GameManager.fly_time > 0.0
	# 飞行时必须关掉贴地吸附（floor_snap_length=1.0）：否则每帧 move_and_slide 都会把
	# 抬升中的玩家拉回地面，飞行高度被永久锁死在「地面 + 1.5m」的保底高度上。
	floor_snap_length = 0.0 if flying else 1.0
	# 记录本帧起始位置：供障碍扫掠补偿（Area3D 高速漏检）使用。
	var from_pos := global_position
	var on_floor := is_on_floor()

	# 完全手动前进：摇杆向上 / 键盘 W·↑ 前进，松手即停；S·↓ 可缓慢后退。
	var fwd := _joy_fwd
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		fwd = maxf(fwd, 1.0)
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		fwd = -0.55
	fwd = clampf(fwd, -0.55, 1.0)

	# 前进速度额外乘 GameManager.speed_factor：时间缓速道具生效时减半（只影响前进，不影响 UI 动画）。
	current_speed = BASE_SPEED * speed_mult * GameManager.speed_factor * maxf(fwd, 0.0)
	# 飞行水平加速：current_speed 提升后，前进分量 fwd_speed 一并受益。
	if flying:
		current_speed *= GameManager.FLY_SPEED_MULT

	# 弯道适配：从跑道生成器取得玩家所在位置的水平切线与法线，
	# 前进沿切线、换道沿法线，不再假设世界 Z/X 轴。
	var tangent_h: Vector3 = Vector3(0.0, 0.0, -1.0)
	var normal_h: Vector3 = Vector3.RIGHT
	var center: Vector3 = global_position
	if track != null:
		var frame: Dictionary = track.get_track_frame(global_position)
		tangent_h = frame.get("tangent_h", tangent_h)
		normal_h = frame.get("normal_h", normal_h)
		center = frame.get("center", center)
	# 目标横向位置（沿法线）= 当前车道中心线偏移。
	var target_lateral: float = TrackConfig.lane_x(lane_index)
	var current_lateral: float = (global_position - center).dot(normal_h)
	# 空中横向力度打折：仍能微调变道，但不会像地面那样瞬间横移。
	var lateral_gain: float = 14.0 if on_floor else 14.0 * AIR_CONTROL
	var lateral_vel: float = (target_lateral - current_lateral) * lateral_gain
	# 换道横向速度钳制：抑制极限图瞬时过冲（单帧横向位移随速度线性增长）。
	lateral_vel = clampf(lateral_vel, -MAX_LATERAL_SPEED, MAX_LATERAL_SPEED)

	# 土狼时间：着地时刷新，离地后递减。
	_coyote_timer -= delta
	if on_floor:
		_coyote_timer = COYOTE_TIME
		_fall_reported = false
		_gliding = false
	# 跳跃缓冲：在着地或土狼窗口内消费跳跃意图。
	_jump_buffer_timer -= delta
	var jumped: bool = false
	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0 and not frozen and not flying:
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		jumped = true

	# 垂直速度：三段式跳跃曲线（上升重力小 / 顶点短暂滞空 / 下落重力大）。
	if flying:
		velocity.y = 0.0
	elif jumped:
		velocity.y = JUMP_VELOCITY
		_gliding = false
	elif on_floor and velocity.y <= 0.0:
		velocity.y = 0.0
	else:
		var g: float = GRAVITY_RISE if velocity.y > 0.0 else GRAVITY_FALL
		if _gliding:
			g *= GLIDE_GRAVITY_SCALE
		elif absf(velocity.y) < APEX_HANG_SPEED:
			# 顶点滞空：竖直速度接近 0 时减轻重力，制造短暂悬停而不是匀速抛物线。
			g *= APEX_HANG_SCALE
		velocity.y -= g * delta

	# 前进分量：地面直接跟随输入；空中/飞行保留惯性并有限加减速（不会瞬间变速、松手也不会急停）。
	var target_fwd: float = current_speed
	if fwd < 0.0:
		target_fwd = BASE_SPEED * speed_mult * fwd * 0.6
	if (not on_floor or flying) and not frozen:
		_air_fwd_speed = move_toward(_air_fwd_speed, target_fwd, AIR_ACCEL * delta)
	else:
		_air_fwd_speed = target_fwd
	var fwd_speed: float = _air_fwd_speed

	# 合速度 = 前进切线分量 + 换道法线分量；后退沿切线反向。
	var horiz: Vector3 = tangent_h * fwd_speed + normal_h * lateral_vel
	if frozen:
		horiz = Vector3.ZERO
	velocity.x = horiz.x
	velocity.z = horiz.z
	# 本帧「期望移动方向」：move_and_slide 之后 velocity 会被碰撞滑移改写，
	# 台阶辅助必须用这个意图方向，否则被台阶挡住时速度归零 → 永远跨不上台阶（原地卡死）。
	var move_dir: Vector3 = Vector3(horiz.x, 0.0, horiz.z)
	if move_dir.length() > 0.01:
		move_dir = move_dir.normalized()
	else:
		move_dir = Vector3.ZERO

	move_and_slide()

	# (a) 换道过冲钳制：护栏是纯视觉、无碰撞体，必须把横向偏移限制在跑道可通行范围内。
	var lat_after: float = (global_position - center).dot(normal_h)
	var lo: float = TrackConfig.lane_x(0) - 0.6
	var hi: float = TrackConfig.lane_x(TrackConfig.LANE_COUNT - 1) + 0.6
	if lat_after < lo or lat_after > hi:
		global_position -= normal_h * (lat_after - clampf(lat_after, lo, hi))

	# (b) 障碍扫掠补偿：Hazard 是 Area3D，只做「当前帧重叠」检测，高速单帧跨过薄碰撞盒会完全漏检。
	# 用物理射线沿本帧位移扫掠三条（左/中/右），命中 Hazard 即补发受击，避免视觉穿墙。
	if Vector2(global_position.x - from_pos.x, global_position.z - from_pos.z).length() > 0.12:
		if get_world_3d() != null:
			var state := get_world_3d().direct_space_state
			for side in _sweep_sides:
				var sweep_from: Vector3 = from_pos + Vector3.UP * 0.25 + normal_h * side
				var sweep_to: Vector3 = global_position + Vector3.UP * 0.25 + normal_h * side
				var hz: Hazard = _swept_hazard(state, sweep_from, sweep_to)
				if hz != null:
					EventBus.player_hit.emit(hz.label, hz.damage)
					GameManager.damage(hz.damage)
					break

	# (c) 探测脚下地面：飞行高度、阴影、坠落提示共用同一次射线，避免重复查询。
	var ground_hit: Dictionary = _surface_hit(FLY_HEIGHT + 12.0)
	var has_ground: bool = not ground_hit.is_empty()
	if has_ground:
		_last_ground_y = float(ground_hit["position"].y)

	# 飞行抬升：目标高度 = 脚下地面 + FLY_HEIGHT，抬升段/斜坡/落层都能自动贴合，
	# 不会像固定世界高度那样钻进抬升段地面或悬在半空。
	if flying:
		# 前视探测：取「脚下」与「前方 4 米」两处的较高地面作为基准，遇到台阶/平台的
		# 陡然升高时能提前爬升，避免贴着高台边缘擦过去（飞行轨迹不怕凸起，只怕贴脸）。
		var base_gy: float = _last_ground_y
		var ahead_hit: Dictionary = _surface_hit_at(global_position + tangent_h * FLY_LOOKAHEAD, FLY_HEIGHT + 12.0)
		if not ahead_hit.is_empty():
			base_gy = maxf(base_gy, float(ahead_hit["position"].y))
		var fly_target: float = base_gy + FLY_HEIGHT
		# 上升比跟随地形更快（2.5 倍收敛速度）：约 0.2 秒即可爬升到位，
		# 起跳飞行的瞬间就有明显腾空感，不至于贴着地面慢慢飘起来。
		var follow: float = FLY_FOLLOW * (2.5 if global_position.y < fly_target else 1.0)
		var k: float = 1.0 - exp(-follow * delta)
		var fly_y: float = lerpf(global_position.y, fly_target, k)
		# 绝不沉进地面：至少保持在脚底以上的安全高度。
		fly_y = maxf(fly_y, _last_ground_y + FOOT_OFFSET + 0.8)
		global_position.y = fly_y
		velocity.y = 0.0
	elif _was_flying:
		# 飞行刚结束：进入柔和滑翔（低重力），避免从高空硬砸地面。
		_gliding = true
		velocity.y = minf(velocity.y, 0.0)
	_was_flying = flying

	# 台阶辅助：着地且前进时，自动跨上 ≤STEP_ASSIST_MAX 的小台阶
	# （楼梯踏步、段间接缝、斜坡起点唇部），无需精确起跳。
	_apply_step_assist(move_dir)

	# 闸门阻挡：未答题前不能越过闸门平面（沿切线方向判断，适配弯道）。
	# fwd_dist = (player - block_pos) · block_tangent；>0 表示已越过闸门平面，需回推。
	if block_active:
		var fwd_dist: float = (global_position - block_pos).dot(block_tangent)
		if fwd_dist > 0.0:
			global_position -= block_tangent * fwd_dist
			var vf: float = velocity.dot(block_tangent)
			velocity -= block_tangent * vf

	# 坠落检测：断桥掉下去没有第二次机会 —— 掉到深渊高度以下直接结束游戏。
	# 注意重力在冻结判定之外生效（冻结只停掉前进速度），坠落时继续下坠以营造坠落感。
	# 判定要求「脚下确实没有地面」：落层段的下层跑道（y=-2）是合法地面，不能误报坠落。
	if not flying and global_position.y < TrackConfig.FALL_DEATH_Y:
		_trigger_fall_death()
	elif not flying and not has_ground and not _fall_reported and global_position.y < _last_ground_y - 1.5:
		# 刚掉出跑道面：先给一次「坠落！」飘字，此时玩家还在画面内。
		_fall_reported = true
		DamagePopup.spawn(get_parent(), global_position + Vector3(0.0, 1.4, 0.0), "坠落！", Color(1.0, 0.45, 0.2))

	# 跑步动画（按实际水平移动速度摆腿，停止时归位）
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if not frozen:
		_run_phase += delta * (4.0 + horiz_speed * 0.4)
	var swing := sin(_run_phase) * 0.7
	_leg_l.rotation.x = swing
	_leg_r.rotation.x = -swing
	_arm_l.rotation.x = -swing
	_arm_r.rotation.x = swing
	_torso.position.y = abs(sin(_run_phase)) * 0.06

	# 飞行翅膀显隐 + 扇动 + 身体前倾（非飞行时归零并隐藏）。
	_update_wings(flying)

	# 阴影：贴着脚下地面（跳跃时留在地面，抬升段/落层也能正确贴地）。
	_update_shadow(ground_hit)

## 沿本帧位移扫掠，找出第一个 Hazard。
## intersect_ray 只返回最近的碰撞体，而这条扫掠路径上可能先穿过非障碍的 Area3D
## （回血道具 / 宝箱触发区都在车道中央），一次命中就放弃会让后面的障碍漏判，
## 玩家看起来像「高速穿过障碍却没掉血」。这里遇到非 Hazard 就把射线起点推到命中点之后继续扫，
## 最多跳 SWEEP_MAX_HOPS 次（正常情况 0~1 次，跳数上限只为防死循环）。
func _swept_hazard(space: PhysicsDirectSpaceState3D, from_pos: Vector3, to_pos: Vector3) -> Hazard:
	var origin: Vector3 = from_pos
	var dir: Vector3 = to_pos - from_pos
	for _hop in SWEEP_MAX_HOPS:
		_ray_area.from = origin
		_ray_area.to = to_pos
		var hit: Dictionary = space.intersect_ray(_ray_area)
		if hit.is_empty():
			return null
		if hit["collider"] is Hazard:
			return hit["collider"]
		# 起点推到命中点之后一点点，避免原地反复命中同一个面。
		var hit_pos: Vector3 = hit["position"]
		origin = hit_pos + dir.normalized() * 0.02
	return null

## 向下探测脚下的实体地面（不含 Area3D 触发器），返回 intersect_ray 结果；
## 探测不到（断桥缺口/深渊）时返回空字典，由调用方决定回退策略。
func _surface_hit(max_dist: float) -> Dictionary:
	return _surface_hit_at(global_position, max_dist)

## 在指定世界坐标向下探测实体地面（供飞行前视探测使用）。
func _surface_hit_at(world_pos: Vector3, max_dist: float) -> Dictionary:
	if get_world_3d() == null or _ray_body == null:
		return {}
	_ray_body.from = world_pos + Vector3.UP * 0.5
	_ray_body.to = _ray_body.from + Vector3.DOWN * max_dist
	return get_world_3d().direct_space_state.intersect_ray(_ray_body)

## 阴影贴地：按脚下方地面的实际高度摆放，并按离地高度缩放（越高越小越淡）。
func _update_shadow(ground_hit: Dictionary) -> void:
	if _shadow == null:
		return
	if ground_hit.is_empty():
		_shadow.visible = false
		return
	_shadow.visible = true
	var gy: float = float(ground_hit["position"].y)
	var alt: float = maxf(global_position.y - gy - FOOT_OFFSET, 0.0)
	_shadow.position.y = gy - global_position.y + 0.02
	var s: float = clampf(1.0 - alt * 0.12, 0.45, 1.0)
	_shadow.scale = Vector3(s, 1.0, s)

## 台阶辅助：着地且有移动意图时，从玩家前方一点向下射线探测更高的地面；
## 若高度差 ≤ STEP_ASSIST_MAX，则把玩家抬升到该地面，避免卡在小台阶/接缝/斜坡唇部。
## [param move_dir] 为本帧期望移动方向（单位向量），不能用 velocity —— 被台阶挡住时
## move_and_slide 会把前进速度滑移掉，用 velocity 会得到「速度 0 → 不辅助 → 永远挡住」的死循环。
## 注意：脚底 = 原点 - FOOT_OFFSET(0.7)，不是 1.1 —— 用错会把玩家永久顶高 0.4m（悬空跑动）。
func _apply_step_assist(move_dir: Vector3) -> void:
	if not is_on_floor():
		return
	if GameManager.fly_time > 0.0:
		return
	if move_dir.length() < 0.01:
		return
	if get_world_3d() == null or _ray_body == null:
		return
	var fwd_n: Vector3 = move_dir
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var foot_y: float = global_position.y - FOOT_OFFSET
	# 从脚上方一点向前下方射线，覆盖「前方出现的台阶」。
	_ray_body.from = global_position + fwd_n * 0.55 + Vector3.UP * (STEP_ASSIST_MAX + 0.2)
	_ray_body.to = _ray_body.from + Vector3.DOWN * (STEP_ASSIST_MAX + 1.0)
	var result: Dictionary = space.intersect_ray(_ray_body)
	if result.is_empty():
		return
	var hit_y: float = float(result["position"].y)
	var diff: float = hit_y - foot_y
	if diff > 0.06 and diff <= STEP_ASSIST_MAX:
		# 二次检查：上方是否有足够头部空间（避免把玩家塞进天花板）。
		_ray_body.from = global_position + fwd_n * 0.3 + Vector3.UP * 1.2
		_ray_body.to = _ray_body.from + Vector3.UP * (diff + 0.1)
		var hresult: Dictionary = space.intersect_ray(_ray_body)
		if hresult.is_empty():
			global_position.y += diff
			velocity.y = 0.0

## 设置闸门阻挡平面：[pos] 闸门世界坐标，[tangent] 该处跑道水平切线。
func set_block(pos: Vector3, tangent: Vector3) -> void:
	block_pos = pos
	block_tangent = tangent
	block_active = true

## 释放闸门阻挡（答题完成后调用）。
func clear_block() -> void:
	block_active = false

## 供相机跟随使用：返回当前速度。
func get_speed() -> float:
	return current_speed

## 坠落身亡：直接结束游戏（不扣血、没有缓冲，掉下断桥即死）。
## 与「血量归零」共用 GameManager.trigger_game_over() 的收尾逻辑。
func _trigger_fall_death() -> void:
	if GameManager.game_over:
		return
	GameManager.trigger_game_over("坠落深渊")

## 实际受到伤害：血条闪红 + 头顶飘字 + 身体闪红。
## [param amount] 为真实扣血量（已按剩余生命封顶），非障碍的请求伤害值。
func _on_damaged(amount: int) -> void:
	if amount <= 0:
		return
	if _hp_bar != null:
		_hp_bar.flash()
	DamagePopup.spawn(get_parent(), global_position + Vector3(0.0, 1.4, 0.0), "-%d" % amount, Color(1.0, 0.25, 0.2))
	_flash_body()

## 护盾抵挡：只弹金色「格挡」飘字，不扣血。
func _on_blocked() -> void:
	DamagePopup.spawn(get_parent(), global_position + Vector3(0.0, 1.4, 0.0), "格挡", Color(1.0, 0.85, 0.2))

## 撞到障碍（label 为障碍名，dmg 为其伤害值）：此处只做占位，具体表现由血条与飘字承担。
func _on_hit(_label: String, _dmg: int) -> void:
	pass

## 复活后回位：把玩家从深渊/断桥缺口拉回跑道面安全位置。
func _on_revived() -> void:
	velocity = Vector3.ZERO
	_fall_reported = false
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_torso.rotation.x = 0.0
	if _wings != null:
		_wings.visible = false
	# 从深渊拉回跑道面；若此前是断桥坠落，沿跑道切线往回退 6 米确保脚下有地面
	# （不能直接 global_position.z += 6：弯道里世界 +z 并不是「后退」方向，会把人推出跑道）。
	var back: Vector3 = Vector3(0.0, 0.0, 1.0)
	if track != null:
		var frame: Dictionary = track.get_track_frame(global_position)
		back = -(frame.get("tangent_h", Vector3(0.0, 0.0, -1.0)) as Vector3)
	global_position += back * 6.0
	# 贴回地面：向下探测不到（仍在缺口上）就按跑道基准面放回。
	var hit: Dictionary = _surface_hit(20.0)
	if hit.is_empty():
		global_position.y = TrackConfig.FLOOR_SURFACE_Y + 1.2
	else:
		global_position.y = float(hit["position"].y) + FOOT_OFFSET + 0.05
	_last_ground_y = global_position.y - FOOT_OFFSET - 0.05
	_gliding = false
	_was_flying = false
	_air_fwd_speed = 0.0
	block_active = false

## 飞行翅膀显隐/扇动与身体前倾（跑酷模式与平台跳跃模式共用）。
func _update_wings(flying: bool) -> void:
	if _wings != null:
		_wings.visible = flying
		if flying and _wings.get_child_count() >= 2:
			var flap: float = sin(_run_phase * 3.0) * 0.25
			(_wings.get_child(0) as Node3D).rotation.z = flap
			(_wings.get_child(1) as Node3D).rotation.z = -flap
	_torso.rotation.x = -0.15 if flying else 0.0

## 身体闪红：把人体各部件材质染红，再在 0.25 秒内恢复原色。
func _flash_body() -> void:
	if _body_mats.is_empty():
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	var hurt := Color(1.0, 0.15, 0.1)
	for m in _body_mats:
		m.albedo_color = hurt
	_flash_tween = create_tween()
	_flash_tween.set_parallel(true)
	for i in _body_mats.size():
		var m: StandardMaterial3D = _body_mats[i]
		var base: Color = _body_base_colors[i]
		_flash_tween.tween_property(m, "albedo_color", base, 0.25)
