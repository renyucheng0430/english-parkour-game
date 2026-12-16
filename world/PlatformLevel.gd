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

# 白底多色材质（顶面糖砖 / 装饰 / 彩旗共用，全关卡仅 1 份）
static var _tile_mat: StandardMaterial3D = null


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


func _build_platform(i: int, center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "Platform_%02d" % i
	body.position = center
	body.set_meta("platform_index", i)
	add_child(body)

	# 唯一可站立碰撞体
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	body.add_child(col)

	# 平台主体视觉：圆角糖果积木 + 叙事段糖色（低 emission，不过曝）。
	# 段主色占主导、糖轮色少量点缀，既体现三段叙事又保留《蛋仔派对》的糖色变化。
	var body_col: Color = stage_color(i).lerp(PartyTheme.wheel(i), 0.22)
	var mesh := MeshInstance3D.new()
	mesh.mesh = PartyTheme.bevel_box(size, 0.22)
	mesh.material_override = PartyTheme.candy(body_col, 0.05)
	body.add_child(mesh)

	_build_top_tiles(body, size, i)


## 顶面糖砖：每个平台仅 1 个 MultiMesh（2×2 或 3×3 浅色薄片）。
func _build_top_tiles(body: StaticBody3D, size: Vector3, i: int) -> void:
	var grid: int = 2 + (i % 2)
	var tile: float = (minf(size.x, size.z) - 0.8) / float(grid)
	var tile_mesh: ArrayMesh = PartyTheme.bevel_box(Vector3(tile, 0.06, tile), 0.03)
	var top_y: float = size.y * 0.5 + 0.03
	var step: float = tile + 0.06
	var xforms: Array[Transform3D] = []
	var cols: Array[Color] = []
	var k: int = 0
	for gx in range(grid):
		for gz in range(grid):
			var px: float = (float(gx) - float(grid - 1) * 0.5) * step
			var pz: float = (float(gz) - float(grid - 1) * 0.5) * step
			xforms.append(Transform3D(Basis.IDENTITY, Vector3(px, top_y, pz)))
			cols.append(stage_color(i).lerp(PartyTheme.wheel(i + k), 0.45))
			k += 1
	body.add_child(_color_mm(tile_mesh, xforms, cols, _tile_material()))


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
		_tile_mat = dup
	return _tile_mat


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
