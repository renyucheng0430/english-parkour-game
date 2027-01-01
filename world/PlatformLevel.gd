class_name PlatformLevel
extends Node3D

## 平台跳跃地图：沿世界 -z 排布 48 座悬浮糖果平台，玩家自由 3D 跳跃前进。
## 每 4 座平台一个独立还原点、每 8 座平台一道答题闸门（闸门平台兼作还原点）。
## 掉出平台只通过最近还原点复活，不结束游戏、不扣血、不改动 GameManager.game_over。
## 玩家 / 相机 / 主场景由接入层注入，本类只依赖冻结契约中的 API。

# ---- 冻结常量 ----
const VOID_Y: float = -10.0                # 低于此高度触发复活（不结束游戏，约 0.95 秒反馈）
const PLATFORM_COUNT: int = 48             # 平台总数
const CHECKPOINT_EVERY: int = 4            # 每 4 个平台一个独立还原点
const GATE_EVERY: int = 8                  # 每 8 个平台一个答题闸门（闸门平台也是还原点）

# ---- 冻结公开成员 ----
var spawn_point: Vector3 = Vector3.ZERO    # 玩家出生点（世界坐标）
var player: Node3D = null                  # 由 PlatformGame 注入
var palette: Dictionary = {}               # setup() 传入的调色板

# ---- 内部状态 ----
var _platform_centers: Array[Vector3] = []    # 每个平台中心（世界坐标，按索引）
var _gates: Array[PlatformGate] = []           # 本关所有答题闸门
var _checkpoints: Dictionary = {}              # index -> Checkpoint
var _checkpoint_index: int = 0                 # 当前还原点（初始为出生平台 0）
var _checkpoint_pos: Vector3 = Vector3.ZERO    # 当前还原点世界坐标
var _max_index_reached: int = 0                # 进度计分：已到达的最大平台索引
var _respawn_cooldown: float = 0.0
var _built: bool = false

# ---- 闸门触发容差（立方体判定，代替原先的 4m 球形半径）----
# 闸门所在的平台是 9×9 大平台（i % 4 == 0），半对角线约 6.3m，而闸门不做物理阻挡；
# 用 4m 球形半径时，玩家贴着平台边缘走过（仍有 4.5m 视野内的拱门）就能整道题被跳过。
# 改为覆盖整个平台截面 + 跳跃弧高的容差后，只要玩家经过闸门所在平台就一定触发。
const GATE_TRIGGER_HALF_X: float = 7.0     # x 容差：平台半宽 4.5 + 贴边余量
const GATE_TRIGGER_DEPTH: float = 5.5      # z 容差：平台半深 4.5 + 一帧步进余量
const GATE_TRIGGER_HEIGHT: float = 4.5     # y 容差：站立约 0.9 ~ 跳跃最高约 2.8 + 余量

# ---- 音乐化造型（纯视觉）----
# 红线：碰撞体尺寸永远取 _platform_size 的原始值，平台中心 / 跳跃间隙 / 闸门判定 / 坠落复活全部不变。
# 造型差异只落在「顶面板以下」的底座上，且底座永远不超出碰撞轮廓，
# 因此不会出现「看得见却踩不到」的假边缘，公平性与既有难度曲线都不受影响。
enum Shape { BLOCK, DRUM, VINYL, CLOUD, TIER, STAR }

# 白底多色材质（顶面糖砖 / 装饰 / 彩旗共用，全关卡仅 1 份）
static var _tile_mat: StandardMaterial3D = null
# 顶面「拍点带」材质：音乐导演每帧按鼓点调 emission_energy，让整条赛道跟着节拍呼吸。
static var _beat_mat: StandardMaterial3D = null


func setup(pal: Dictionary, seed_value: int) -> void:
	palette = pal
	seed(seed_value)
	set_process(true)   # 显式启用，确保坠落复活 / 闸门距离检测一定运行
	_build_chain()
	_build_shared_decor()
	_checkpoint_index = 0
	_checkpoint_pos = spawn_point
	_max_index_reached = 0
	_built = true
	# 闸门答完题由 clear_gate -> gate_cleared 推进还原点。自包含连接，
	# 即使主场景不转发也能生效；重复调用由 set_checkpoint 的 idx 单调递增保护。
	if not EventBus.gate_cleared.is_connected(on_gate_cleared):
		EventBus.gate_cleared.connect(on_gate_cleared)


func _process(delta: float) -> void:
	if not _built:
		return
	if _respawn_cooldown > 0.0:
		_respawn_cooldown = maxf(0.0, _respawn_cooldown - delta)
	if GameManager.game_over or player == null:
		return
	# 坠落复活：不受答题冻结影响（冻结时仍可能失足下落，必须救回）。
	if _respawn_cooldown <= 0.0 and player.global_position.y < VOID_Y:
		respawn()
	# 闸门触发与进度计分：冻结期间跳过。
	if GameManager.frozen:
		return
	_check_gates()
	_update_progress()


func on_gate_cleared(gate: QuizGate) -> void:
	var pg: PlatformGate = gate as PlatformGate
	if pg == null:
		return
	if pg.checkpoint_index < 0 or pg.checkpoint_index >= PLATFORM_COUNT:
		return
	set_checkpoint(pg.checkpoint_index, _stand_pos(pg.checkpoint_index))


func respawn_point() -> Vector3:
	return _checkpoint_pos


func checkpoint_index() -> int:
	return _checkpoint_index


func platform_count() -> int:
	return PLATFORM_COUNT


## 某平台的世界尺寸（供主场景在最后一座平台之后扩建终点甲板时对齐高度 / 深度）。
func platform_size(i: int) -> Vector3:
	if i < 0 or i >= _platform_centers.size():
		return Vector3.ZERO
	return _platform_size(i)


func debug_platform_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for c in _platform_centers:
		out.append(c)
	return out


## 平台叙事段主色（仅视觉取色，不参与任何碰撞 / 计分判定）。
func stage_color(i: int) -> Color:
	return PartyTheme.platform_stage_color(i)


func set_checkpoint(idx: int, pos: Vector3) -> void:
	if idx <= _checkpoint_index:
		return
	_checkpoint_index = idx
	_checkpoint_pos = pos
	EventBus.platform_checkpoint.emit(idx, pos)
	# 若该索引是独立 Checkpoint，点亮它（activate 内部有一次触发保护，避免递归）。
	if _checkpoints.has(idx):
		var cp: Checkpoint = _checkpoints[idx]
		if is_instance_valid(cp):
			cp.activate()


func respawn() -> void:
	if player == null:
		return
	_respawn_cooldown = 0.4
	var p: Vector3 = respawn_point()
	# PlatformPlayer 契约方法 teleport_to；用 has_method + call 兼容并行开发中间态，
	# 并提供直接设 global_position 的降级兜底（始终能复活，不结束游戏、不扣血）。
	if player.has_method("teleport_to"):
		player.call("teleport_to", p)
	else:
		player.global_position = p
	EventBus.platform_respawn.emit(_checkpoint_index)
	DamagePopup.spawn(self, p + Vector3.UP * 2.0, "回到还原点", PartyTheme.LEMON)


# ---- 平台链生成 ----

## 可跳性依据：z 步长 8.4~9.6 减去相邻平台半深之和，普通→普通净间隙 2.8~4.0m，
## 大→普通 1.1~2.3m；最大水平跳距约 6.9m（升高 1.2m 时仍约 5.5m），高差 ≤1.2m，
## 最坏合成水平需求约 4.3m，可完成跳跃；相邻 x 差 ≤4.5 由平台宽度吸收。
func _build_chain() -> void:
	_platform_centers.clear()
	var x: float = 0.0
	var y: float = 0.0
	var z: float = 0.0
	for i in range(PLATFORM_COUNT):
		if i != 0:
			z -= randf_range(8.4, 9.6)                             # -z 方向步长
			x = clampf(x + randf_range(-4.5, 4.5), -10.0, 10.0)     # 相邻 x 差 ≤ 4.5
			y = clampf(y + randf_range(-1.2, 1.2), 0.0, 4.5)        # 相邻高差 ≤ 1.2
		var center := Vector3(x, y, z)
		_platform_centers.append(center)
		_build_platform(i, center, _platform_size(i))
		# 闸门（8 的倍数）：8,16,24,32,40
		if i != 0 and i % GATE_EVERY == 0:
			_place_gate(i)
		# 独立还原点（4 的倍数且非 8 的倍数）：4,12,20,28,36,44
		elif i != 0 and i % CHECKPOINT_EVERY == 0:
			_place_checkpoint(i)
		# 宝箱：6,18,30,42（避开闸门 / 还原点平台）
		if i % 6 == 0 and i % CHECKPOINT_EVERY != 0:
			_place_chest(i)
	# 出生点：平台 0 顶面 + 1.2，z 前移 1.5，保证出生即站在平台上。
	var s0: Vector3 = _platform_size(0)
	var c0: Vector3 = _platform_centers[0]
	spawn_point = Vector3(c0.x, c0.y + s0.y * 0.5 + 1.2, c0.z + 1.5)


## 普通平台半深 2.8、大平台半深 4.5；配合 z 步长 8.4~9.6，
## 普通→普通净间隙 2.8~4.0m（必须起跳），大→普通 1.1~2.3m（安全余量），
## 最大水平跳距约 6.9m、相邻高差 ≤1.2m，最坏合成需求约 4.3m < 5.5m 可用跳距。
func _platform_size(i: int) -> Vector3:
	if i == 0 or i % CHECKPOINT_EVERY == 0:
		return Vector3(9.0, 1.2, 9.0)
	return Vector3(5.6, 1.0, 5.6)


## 平台上方安全站立点（平台中心，顶面 + 1.2），用作还原点 / 复活点。
func _stand_pos(i: int) -> Vector3:
	var c: Vector3 = _platform_centers[i]
	var s: Vector3 = _platform_size(i)
	return Vector3(c.x, c.y + s.y * 0.5 + 1.2, c.z)


## 平台造型：由 BGM 乐段角色 + 特殊平台（闸门 / 还原点 / 出生台）共同决定。
## 闸门与还原点平台保持最干净的顶面（答题 / 复活时不希望造型干扰视线），一律用 BLOCK。
func _platform_shape(i: int) -> int:
	if i == 0 or i % CHECKPOINT_EVERY == 0:
		return Shape.BLOCK
	match MusicScore.role_at_platform(i):
		"intro":
			return Shape.CLOUD
		"break":
			return Shape.VINYL if i % 2 == 0 else Shape.CLOUD
		"bridge":
			return Shape.VINYL if i % 2 == 0 else Shape.STAR
		"build":
			return Shape.TIER
		"verse":
			return Shape.VINYL if i % 3 == 0 else Shape.BLOCK
		"chorus":
			return Shape.DRUM if i % 2 == 0 else Shape.STAR
		"outro":
			return Shape.STAR if i % 2 == 0 else Shape.CLOUD
		_:
			# 未识别的 role 一律退回最朴素的积木台，保证顶面清晰、不产生意外造型。
			return Shape.BLOCK


func _build_platform(i: int, center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "Platform_%02d" % i
	body.position = center
	body.set_meta("platform_index", i)
	add_child(body)

	# 唯一可站立碰撞体：尺寸恒为 _platform_size(i)，与音乐化造型无关。
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	body.add_child(col)

	var shape: int = _platform_shape(i)
	var energy: float = MusicScore.energy_at_platform(i)
	var body_col: Color = stage_color(i).lerp(PartyTheme.wheel(i), 0.22)
	# 乐段能量 → 明度与冷暖：副歌更亮更暖、间奏/桥段更接近奶白（呼应“抽空”的听感），
	# 但位移幅度控制得很小，保证平台仍是《蛋仔派对》的高饱和糖色，不会被洗白。
	body_col = body_col.lerp(PartyTheme.CREAM, 0.05 + 0.10 * (1.0 - energy))
	body_col = body_col.lerp(PartyTheme.STARLIGHT, 0.12 * energy)
	# 颜色量化：连续插值会让 PartyTheme 材质缓存几乎全 miss（每平台多份唯一材质），
	# 量化到 1/24 后同色平台共享同一份材质，显著减少 draw call 与常驻资源。
	body_col = _quantize(body_col)

	# 顶面板：厚度随能量 0.26~0.42 变化（副歌更厚更“实”），顶面高度恒等于碰撞顶面。
	var slab_h: float = snappedf(clampf(0.26 + 0.16 * energy, 0.26, 0.42), 0.02)
	_build_slab(body, size, slab_h, body_col)
	_build_pedestal(body, size, slab_h, shape, i, body_col, energy)
	_build_top_tiles(body, size, i, shape, energy)


## 顶面板：覆盖整个碰撞截面的薄糖果板，是所有造型共同的“可行走面”。
func _build_slab(body: StaticBody3D, size: Vector3, slab_h: float, col: Color) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = PartyTheme.bevel_box(Vector3(size.x, slab_h, size.z), minf(0.18, slab_h * 0.45))
	mesh.position = Vector3(0.0, size.y * 0.5 - slab_h * 0.5, 0.0)
	mesh.material_override = PartyTheme.candy(col, 0.06)
	body.add_child(mesh)


## 底座：平台薄板以下的造型主体，决定平台剪影。
## 所有部件都控制在碰撞轮廓以内（或明显低于顶面），保证不会诱导玩家踩空。
func _build_pedestal(body: StaticBody3D, size: Vector3, slab_h: float,
		shape: int, i: int, col: Color, energy: float) -> void:
	var top: float = size.y * 0.5 - slab_h
	var bot: float = -size.y * 0.5
	var h: float = maxf(0.12, top - bot)
	var w: float = minf(size.x, size.z)
	var base_col: Color = col.lerp(PartyTheme.CREAM, 0.16)
	var trim: Color = stage_color(i).lerp(PartyTheme.STARLIGHT, 0.35 + 0.35 * energy)

	match shape:
		Shape.DRUM:
			# 鼓台：圆柱鼓身 + 底口喇叭（低音炮）+ 鼓圈 + 三只糖果脚。
			var r: float = w * 0.5 - 0.45
			_add_cylinder(body, r, r * 0.88, h * 0.76,
				Vector3(0.0, bot + h * 0.38, 0.0), base_col, 24)
			_add_cylinder(body, r * 0.95, r * 1.22, h * 0.24,
				Vector3(0.0, bot + h * 0.12, 0.0), base_col.lerp(PartyTheme.CREAM, 0.30), 24)
			_add_torus(body, r * 0.96, 0.10, Vector3(0.0, top - 0.10, 0.0), trim)
			for k in 3:
				var a: float = TAU * float(k) / 3.0 + 0.4
				_add_sphere(body, 0.16, Vector3(cos(a) * r * 0.62, bot + 0.10, sin(a) * r * 0.62), trim)
		Shape.VINYL:
			# 唱片台：厚圆盘 + 下方三圈发光纹环 + 中心轴，像悬浮的唱片机。
			var r2: float = w * 0.5 - 0.30
			_add_cylinder(body, r2, r2, h * 0.55, Vector3(0.0, top - h * 0.275, 0.0), base_col, 32)
			_add_cylinder(body, 0.10, 0.10, h * 0.70, Vector3(0.0, bot + h * 0.42, 0.0), trim, 10)
			for g in 3:
				var gr: float = r2 * (0.82 - 0.22 * float(g))
				_add_torus(body, gr, 0.045, Vector3(0.0, bot + 0.16 + 0.20 * float(g), 0.0), trim)
		Shape.CLOUD:
			# 云台：底部一团团奶白/奶粉云球，把平台“托”在云海上；云球半径逐层递减。
			for p in _cloud_puffs(w):
				var rad: float = float(p.z)
				_add_sphere(body, rad, Vector3(float(p.x), bot + h * float(p.y), 0.0),
					PartyTheme.CREAM if float(p.z) > 0.0 else PartyTheme.STRAWBERRY.lerp(PartyTheme.WHITE, 0.55))
		Shape.TIER:
			# 阶梯台：三层自上而下收窄的糖砖，呼应“蓄势”段一层层往上爬的听感。
			var heights: Array[float] = [0.46, 0.32, 0.22]
			var insets: Array[float] = [0.55, 1.30, 2.05]
			var y: float = top
			for t in 3:
				var th: float = h * heights[t]
				var tw: float = maxf(0.85, w - insets[t])
				_add_box(body, Vector3(tw, th, tw), 0.12,
					Vector3(0.0, y - th * 0.5, 0.0),
					base_col.lerp(PartyTheme.CREAM, 0.08 * float(t)))
				y -= th
		Shape.STAR:
			# 星片台：四棱倒锥（棱台）+ 底部发光星环，后段“星河未来”的标志造型。
			var circ: float = w * 0.67
			var cone := CylinderMesh.new()
			cone.top_radius = circ
			cone.bottom_radius = w * 0.20
			cone.height = h
			cone.radial_segments = 4
			var mi := _add_mesh(body, cone, Vector3(0.0, bot + h * 0.5, 0.0), base_col)
			mi.rotation.y = PI * 0.25
			_add_torus(body, w * 0.20, 0.06, Vector3(0.0, bot + 0.12, 0.0), trim)
		_:
			# 积木台（默认）：内收的厚糖砖 + 底部一圈浅色糖线，避免大块底座显得笨重。
			_add_box(body, Vector3(size.x - 0.55, h, size.z - 0.55), 0.22,
				Vector3(0.0, bot + h * 0.5, 0.0), base_col)
			_add_box(body, Vector3(w - 0.35, 0.14, w - 0.35), 0.06,
				Vector3(0.0, bot + 0.10, 0.0), trim)


## 云台云球参数表：x 横向偏移（按宽度比例）、y 高度比例、z 半径（负值表示粉色云）。
## 半径均 < 平台半宽，云球只在碰撞轮廓正下方，不会被误认为可站立边缘。
func _cloud_puffs(w: float) -> Array[Vector3]:
	var s: float = w * 0.5
	return [
		Vector3(0.0, 0.42, s * 0.34),
		Vector3(-s * 0.42, 0.30, s * 0.24),
		Vector3(s * 0.40, 0.26, s * 0.21),
		Vector3(-s * 0.18, 0.12, -s * 0.18),
		Vector3(s * 0.22, 0.08, -s * 0.15),
	]


## 颜色量化到 1/24，让相同色值的平台复用同一份 PartyTheme 材质缓存。
static func _quantize(c: Color) -> Color:
	var steps: float = 24.0
	return Color(roundf(c.r * steps) / steps, roundf(c.g * steps) / steps,
		roundf(c.b * steps) / steps, 1.0)


# ---- 底座部件小工具（共享 candy 材质缓存，避免每件新建材质）----

func _add_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = PartyTheme.candy(col, 0.05)
	parent.add_child(mi)
	return mi


func _add_box(parent: Node3D, dim: Vector3, bevel: float, pos: Vector3, col: Color) -> MeshInstance3D:
	return _add_mesh(parent, PartyTheme.bevel_box(dim, bevel), pos, col)


func _add_cylinder(parent: Node3D, top_r: float, bottom_r: float, height: float,
		pos: Vector3, col: Color, segs: int = 20) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bottom_r
	cm.height = height
	cm.radial_segments = segs
	return _add_mesh(parent, cm, pos, col)


func _add_torus(parent: Node3D, radius: float, tube: float, pos: Vector3, col: Color) -> MeshInstance3D:
	var tm := TorusMesh.new()
	tm.inner_radius = maxf(0.05, radius - tube)
	tm.outer_radius = radius + tube
	tm.ring_segments = 32
	tm.rings = 8
	return _add_mesh(parent, tm, pos, col)


func _add_sphere(parent: Node3D, radius: float, pos: Vector3, col: Color) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	return _add_mesh(parent, sm, pos, col)


## 顶面糖砖：形态随造型与乐段能量变化（网格 2×2~4×4 / 唱片纹 / 鼓面辐射纹）。
## 全部贴片都平铺在碰撞顶面以内，不改变站立高度。
func _build_top_tiles(body: StaticBody3D, size: Vector3, i: int, shape: int, energy: float) -> void:
	var inner: float = minf(size.x, size.z)
	var top_y: float = size.y * 0.5 + 0.03
	var base: Color = stage_color(i)
	var xforms: Array[Transform3D] = []
	var cols: Array[Color] = []
	var grid_tile: float = 0.0

	# 有专属纹样的平台先铺一层整面糖色底片，避免纹样之间露出奶白面板、
	# 俯视时只剩一块白板（底片在碰撞顶面以内，不改变站立高度）。
	if shape == Shape.VINYL or shape == Shape.DRUM or shape == Shape.STAR or shape == Shape.TIER:
		_add_tile_rect(xforms, cols, Vector2(inner * 0.92, inner * 0.92), 0.0,
			Vector3(0.0, top_y, 0.0), base.lerp(PartyTheme.CREAM, 0.30), i)

	match shape:
		Shape.VINYL:
			# 唱片纹：中心标签 + 两圈环状刻度，读取的是“转盘”的视觉。
			_add_tile_disc(xforms, cols, Vector3.ZERO, inner * 0.26, top_y,
				base.lerp(PartyTheme.LAVENDER, 0.55), i)
			for g in 10:
				var a: float = TAU * float(g) / 10.0
				var p := Vector3(cos(a) * inner * 0.31, top_y, sin(a) * inner * 0.31)
				_add_tile_disc(xforms, cols, p, inner * 0.10, top_y,
					base.lerp(PartyTheme.GRAPE, 0.48), i + g)
			for g in 16:
				var a2: float = TAU * float(g) / 16.0 + 0.19
				var p2 := Vector3(cos(a2) * inner * 0.42, top_y, sin(a2) * inner * 0.42)
				_add_tile_disc(xforms, cols, p2, inner * 0.075, top_y,
					base.lerp(PartyTheme.SKY, 0.50), i + g)
		Shape.DRUM:
			# 鼓面：中心鼓皮 + 一圈辐射状拍点，踩上去像踩在鼓面上。
			_add_tile_disc(xforms, cols, Vector3.ZERO, inner * 0.34, top_y,
				base.lerp(PartyTheme.LEMON, 0.55), i)
			for g in 12:
				var a: float = TAU * float(g) / 12.0
				var p := Vector3(cos(a) * inner * 0.40, top_y, sin(a) * inner * 0.40)
				_add_tile_disc(xforms, cols, p, inner * 0.085, top_y,
					base.lerp(PartyTheme.wheel(i + g), 0.70), i + g)
		Shape.STAR:
			# 星片：中心圆盘 + 四向斜纹 + 四角星点，俯视时最易辨认的类型。
			_add_tile_disc(xforms, cols, Vector3.ZERO, inner * 0.24, top_y,
				base.lerp(PartyTheme.STARLIGHT, 0.55), i)
			for d in 4:
				var ang: float = TAU * float(d) / 4.0 + PI * 0.25
				_add_tile_rect(xforms, cols, Vector2(inner * 0.11, inner * 0.34), ang,
					Vector3(0.0, top_y, 0.0), base.lerp(PartyTheme.SKY, 0.45), i + d)
			for q in 4:
				var sx: float = -1.0 if q % 2 == 0 else 1.0
				var sz: float = -1.0 if q < 2 else 1.0
				_add_tile_disc(xforms, cols,
					Vector3(sx * inner * 0.34, top_y, sz * inner * 0.34), inner * 0.12, top_y,
					base.lerp(PartyTheme.LEMON, 0.55), i + q)
		Shape.TIER:
			# 阶梯：三条横向糖带，呼应“一层层往上爬”的蓄势段。
			for b in 3:
				_add_tile_rect(xforms, cols, Vector2(inner * 0.84, inner * 0.14), 0.0,
					Vector3(0.0, top_y, (float(b) - 1.0) * inner * 0.21),
					base.lerp(PartyTheme.wheel(i + b), 0.62), i + b)
		_:
			# 常规网格：疏密由乐段能量决定（2×2 最疏 → 4×4 最密），棋盘格提亮强拍块。
			var grid: int = 2 + int(round(energy * 2.0))
			var tile: float = (inner - 0.8) / float(grid)
			var step: float = tile + 0.06
			var k: int = 0
			for gx in range(grid):
				for gz in range(grid):
					var px: float = (float(gx) - float(grid - 1) * 0.5) * step
					var pz: float = (float(gz) - float(grid - 1) * 0.5) * step
					xforms.append(Transform3D(Basis.IDENTITY, Vector3(px, top_y, pz)))
					var c: Color = base.lerp(PartyTheme.wheel(i + k), 0.58)
					if (gx + gz) % 2 == 0:
						c = c.lerp(PartyTheme.CREAM, 0.08 + 0.10 * energy)
					cols.append(c)
					k += 1
			grid_tile = tile

	if xforms.is_empty():
		return
	if grid_tile <= 0.0:
		# 非网格造型：统一用 1×1 的高倒角薄片，再由实例缩放 / 旋转成圆片、斜纹、糖带。
		# 真圆盘：用 18 边薄圆柱（bevel_box 在 0.06 薄片上无法做出圆角，会退化成方片）。
		var disc := CylinderMesh.new()
		disc.top_radius = 0.5
		disc.bottom_radius = 0.5
		disc.height = 0.06
		disc.radial_segments = 18
		disc.rings = 1
		body.add_child(_color_mm(disc, xforms, cols, _tile_material()))
	else:
		var grid_mesh: ArrayMesh = PartyTheme.bevel_box(Vector3(grid_tile, 0.06, grid_tile), 0.03)
		body.add_child(_color_mm(grid_mesh, xforms, cols, _tile_material()))


## 圆形糖片：用一个「1×1 薄片 + 实例缩放」近似圆片，避免为每片生成独立圆柱网格。
func _add_tile_disc(xforms: Array[Transform3D], cols: Array[Color], pos: Vector3,
		diameter: float, top_y: float, col: Color, wheel_i: int) -> void:
	var basis := Basis.IDENTITY.scaled(Vector3(diameter, 1.0, diameter))
	xforms.append(Transform3D(basis, Vector3(pos.x, top_y, pos.z)))
	cols.append(col.lerp(PartyTheme.wheel(wheel_i), 0.12))


## 矩形糖片（可绕 Y 旋转）：用于星片斜纹 / 阶梯横带。
func _add_tile_rect(xforms: Array[Transform3D], cols: Array[Color], size_xz: Vector2,
		rot_y: float, pos: Vector3, col: Color, wheel_i: int) -> void:
	var basis := Basis.IDENTITY.rotated(Vector3.UP, rot_y).scaled(Vector3(size_xz.x, 1.0, size_xz.y))
	xforms.append(Transform3D(basis, Vector3(pos.x, pos.y, pos.z)))
	cols.append(col.lerp(PartyTheme.wheel(wheel_i), 0.12))


## 全关卡共享装饰：四角糖球（大平台）+ 每 8 平台一排彩旗。各用 1 个 MultiMesh，无碰撞。
func _build_shared_decor() -> void:
	var shift: int = randi_range(0, PartyTheme.CANDY.size() - 1)

	# 四角糖球：仅大平台，约 48 个实例
	var ball_xforms: Array[Transform3D] = []
	var ball_cols: Array[Color] = []
	for i in range(0, PLATFORM_COUNT, CHECKPOINT_EVERY):
		var c: Vector3 = _platform_centers[i]
		var s: Vector3 = _platform_size(i)
		var k: int = 0
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var p := Vector3(
					c.x + sx * (s.x * 0.5 - 0.35),
					c.y + s.y * 0.5 + 0.32,
					c.z + sz * (s.z * 0.5 - 0.35))
				ball_xforms.append(Transform3D(Basis.IDENTITY, p).scaled(Vector3.ONE * 0.42))
				ball_cols.append(stage_color(i).lerp(PartyTheme.wheel(i + k + shift), 0.5))
				k += 1
	var ball_mesh := SphereMesh.new()
	ball_mesh.radius = 0.5
	ball_mesh.height = 1.0
	ball_mesh.radial_segments = 8
	ball_mesh.rings = 4
	var balls := _color_mm(ball_mesh, ball_xforms, ball_cols, _tile_material())
	balls.name = "CornerCandies"
	add_child(balls)

	# 彩旗：每 8 平台一排小方旗挂在平台上方 6m，约 42 个实例，不遮挡视线
	var flag_xforms: Array[Transform3D] = []
	var flag_cols: Array[Color] = []
	var flag_mesh := BoxMesh.new()
	flag_mesh.size = Vector3(0.55, 0.7, 0.06)
	for i in range(0, PLATFORM_COUNT, GATE_EVERY):
		var c: Vector3 = _platform_centers[i]
		var s: Vector3 = _platform_size(i)
		var n: int = 7
		for f in range(n):
			var fx: float = (float(f) / float(n - 1) - 0.5) * s.x
			var p := Vector3(c.x + fx, c.y + s.y * 0.5 + 6.0, c.z)
			flag_xforms.append(Transform3D(Basis.IDENTITY, p))
			flag_cols.append(stage_color(i).lerp(PartyTheme.wheel(i + f), 0.5))
	var flags := _color_mm(flag_mesh, flag_xforms, flag_cols, _tile_material())
	flags.name = "BuntingFlags"
	add_child(flags)

	_build_beat_strips()
	_build_under_halos()


## 顶面「拍点带」：每座平台近 / 远边各一条细发光糖条，音乐导演按鼓点统一调亮度，
## 让整条赛道随节拍呼吸（单个 MultiMesh，96 个实例，仅 1 个 draw call）。
func _build_beat_strips() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var xforms: Array[Transform3D] = []
	var cols: Array[Color] = []
	for i in range(PLATFORM_COUNT):
		var c: Vector3 = _platform_centers[i]
		var s: Vector3 = _platform_size(i)
		var top_y: float = c.y + s.y * 0.5 + 0.045
		var width: float = maxf(1.2, s.x * 0.74)
		for sz: float in [-1.0, 1.0]:
			var p := Vector3(c.x, top_y, c.z + sz * (s.z * 0.5 - 0.85))
			xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(width, 0.05, 0.14)), p))
			cols.append(stage_color(i).lerp(PartyTheme.CREAM, 0.25))
	var mmi := _color_mm(box, xforms, cols, beat_material())
	mmi.name = "BeatStrips"
	add_child(mmi)


## 平台底部光环：每座平台下方一圈细发光环，像唱片机的悬浮环，
## 让平台在云海/星河里有“被音乐托起”的层次（1 个 MultiMesh）。
func _build_under_halos() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.46
	torus.outer_radius = 0.50
	torus.ring_segments = 32
	torus.rings = 6
	var xforms: Array[Transform3D] = []
	var cols: Array[Color] = []
	for i in range(PLATFORM_COUNT):
		var c: Vector3 = _platform_centers[i]
		var s: Vector3 = _platform_size(i)
		var scale: float = minf(s.x, s.z) * 0.92
		var p := Vector3(c.x, c.y - s.y * 0.5 - 0.55, c.z)
		xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale), p))
		cols.append(stage_color(i).lerp(PartyTheme.STARLIGHT, 0.30 + 0.35 * MusicScore.energy_at_platform(i)))
	var mmi := _color_mm(torus, xforms, cols, beat_material())
	mmi.name = "UnderHalos"
	add_child(mmi)


func _place_gate(i: int) -> void:
	var c: Vector3 = _platform_centers[i]
	var s: Vector3 = _platform_size(i)
	var gate := PlatformGate.new()
	gate.name = "Gate_%02d" % i
	add_child(gate)
	# QuizGate.setup() 不会移动节点自身，需由关卡显式放到平台世界坐标。
	gate.global_position = Vector3(c.x, c.y + s.y * 0.5, c.z)
	# 闸门配色跟随所在叙事段（星灯也据此取色），不改变 setup_for_platform 签名与答题流程。
	var accent: Color = stage_color(i)
	gate.setup_for_platform(gate.global_position, s.x, accent, i)
	_gates.append(gate)


func _place_checkpoint(i: int) -> void:
	var c: Vector3 = _platform_centers[i]
	var s: Vector3 = _platform_size(i)
	var cp := Checkpoint.new()
	cp.name = "Checkpoint_%02d" % i
	add_child(cp)
	cp.global_position = Vector3(c.x, c.y + s.y * 0.5, c.z)
	cp.setup(i, _stand_pos(i), stage_color(i).lerp(PartyTheme.wheel(int(i / CHECKPOINT_EVERY)), 0.35))
	cp.activated.connect(func(c2: Checkpoint) -> void: set_checkpoint(c2.index, c2.spawn_pos))
	_checkpoints[i] = cp


func _place_chest(i: int) -> void:
	var c: Vector3 = _platform_centers[i]
	var s: Vector3 = _platform_size(i)
	var rarities: Array = [Chest.Rarity.COMMON, Chest.Rarity.RARE, Chest.Rarity.EPIC]
	var chest := Chest.new()
	chest.name = "Chest_%02d" % i
	add_child(chest)
	chest.global_position = c + Vector3(0.0, s.y * 0.5 + 0.7, 0.0)
	chest.candy_style = true   # 平台模式保持《蛋仔派对》糖果礼物盒外观
	chest.setup(rarities[int(i / 6) % 3])   # 6/18/30/42 -> RARE/COMMON/EPIC/RARE，三档变化
	chest.open_requested.connect(func(ch: Chest) -> void: GameManager.open_chest(ch))


func _check_gates() -> void:
	if player == null:
		return
	var p: Vector3 = player.global_position
	for gate in _gates:
		if gate == null or not is_instance_valid(gate) or gate.triggered:
			continue
		var g: Vector3 = gate.global_position
		# 立方形容差判定：闸门平台 9×9 且无物理阻挡，原先 distance_to < 4.0 的球形半径
		# 会让贴边 / 贴角通过的玩家直接绕过闸门（测试中平台图可 0 次触发）。
		if absf(p.x - g.x) <= GATE_TRIGGER_HALF_X \
				and absf(p.z - g.z) <= GATE_TRIGGER_DEPTH \
				and absf(p.y - g.y) <= GATE_TRIGGER_HEIGHT:
			GameManager.open_gate(gate)
			gate.triggered = true   # 立刻防重复（答错也放行）
			return                 # 一帧最多开一道闸门


func _update_progress() -> void:
	if player == null:
		return
	var pz: float = player.global_position.z
	for i in range(_max_index_reached + 1, PLATFORM_COUNT):
		# 平台沿 -z 排列，玩家 z 小于某平台中心 z + 3.0 即算到达。
		if pz < _platform_centers[i].z + 3.0:
			_max_index_reached = i
			GameManager.add_score(10)
		else:
			break


# ---- 白底多色材质 / MultiMesh 合批工具 ----

static func _tile_material() -> StandardMaterial3D:
	if _tile_mat == null:
		var dup := PartyTheme.candy(Color.WHITE, 0.04).duplicate() as StandardMaterial3D
		dup.vertex_color_use_as_albedo = true
		# 顶面糖片走无光照：本作是高亮糖果世界（环境光 0.48 + 主光 0.9），
		# 受光材质会把马卡龙色整体推到 1.0 后过曝成白色，平台类型就分不出来了。
		# 无光照直接输出顶点色，既保住糖色辨识度，也避免顶面比周围更亮。
		dup.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dup.disable_receive_shadows = true
		_tile_mat = dup
	return _tile_mat


## 拍点带 / 底部光环共用材质：白底 + 顶点色，自发光强度由音乐导演按鼓点实时驱动。
## 全关卡只有 1 份，director 改一次就整条赛道一起呼吸。
static func beat_material() -> StandardMaterial3D:
	if _beat_mat == null:
		var dup := PartyTheme.candy(Color.WHITE, 0.10).duplicate() as StandardMaterial3D
		dup.vertex_color_use_as_albedo = true
		# 同样走无光照：拍点带 / 底部光环需要在高亮场景里保持糖色可见，
		# 亮度由音乐导演改 albedo_color 统一驱动（1 份材质 ＝ 全关卡一起呼吸）。
		dup.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dup.disable_receive_shadows = true
		dup.albedo_color = Color(0.90, 0.90, 0.90)
		_beat_mat = dup
	return _beat_mat


static func _color_mm(mesh: Mesh, xforms: Array[Transform3D], cols: Array[Color], mat: StandardMaterial3D) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	return mmi
