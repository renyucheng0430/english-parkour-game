class_name PlatformPlayer
extends Player

## 平台跳跃模式角色：继承跑酷玩家的蛋形外观、血条、阴影、材质与受击反馈，
## 但改为自由 3D 全向移动（WASD / 摇杆 + 空格跳跃），不再换道、不设闸门、不做坠落判定。
## 掉下平台由 world/PlatformLevel.gd 负责回到最近还原点，本控制器绝不触发游戏结束。

const MOVE_SPEED: float = 9.0
## 平台跳跃模式独立保留原有跳跃手感（apex≈1.92m）：
## 跑酷模式把小跳改成三段式曲线后，JUMP_VELOCITY / GRAVITY 已不再等值，
## 直接继承会让平台关卡的跳跃高度和滞空时间整体变化，故此处固化。
const P_JUMP_VELOCITY: float = 10.0
const P_GRAVITY: float = 26.0

## 第三人称相机（由 main/PlatformGame.gd 注入），用于把输入转换为相机相对方向。
var camera: Camera3D

## 摇杆横向输入（接入层通过 EventBus.ui_move_x 注入）。
var _move_x: float = 0.0

## 飞行基准高度（脚下最近平台顶面）。飞越平台间隙时沿用上一次命中值，
## 避免目标高度在「有平台 / 无平台」之间忽升忽降。
var _fly_base: float = 0.0
var _fly_base_valid: bool = false

func _ready() -> void:
	# 平台跳跃地图保留《蛋仔派对》风格：圆润蛋形角色。
	# 必须在 super._ready() 之前设置：基类的 _ready() 会调用 _build()，_build() 依赖 body_style 决定建模分支。
	body_style = Player.STYLE_EGG
	# 复用基类的碰撞体/蛋形视觉/四肢/阴影/血条/材质，以及 ui_forward、ui_jump、ui_move_left/right 连接。
	super._ready()
	EventBus.ui_move_x.connect(_on_ui_move_x)

func _on_ui_move_x(value: float) -> void:
	_move_x = value

## 不调用 super：避免 A/D 触发基类换道。相机旋转由 PlatformCamera 自行处理。
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			try_jump()

## 完全替换基类版本：保留土狼时间/跳跃缓冲/重力/动画/阴影，去掉换道、台阶辅助、闸门与坠落判定。
func _physics_process(delta: float) -> void:
	var frozen := GameManager.frozen or GameManager.game_over
	var flying := GameManager.fly_time > 0.0

	# 父类 _ready() 把 floor_snap_length 设成 1.0；本类不走父类 _physics_process，
	# 若不在这里关掉贴地吸附，move_and_slide 每帧都会把 0.1m 的抬升吸回平台顶面，
	# 平台模式的「I to fly」就完全升不起来（实测 y 恒定在站立高度）。
	floor_snap_length = 0.0 if flying else 1.0

	if not flying:
		velocity.y -= P_GRAVITY * delta
		if is_on_floor() and velocity.y < 0.0:
			velocity.y = 0.0
	else:
		velocity.y = 0.0

	# 土狼时间：着地时刷新，离地后递减。
	_coyote_timer -= delta
	if is_on_floor():
		_coyote_timer = COYOTE_TIME
	# 跳跃缓冲：在着地或土狼窗口内消费跳跃意图。
	_jump_buffer_timer -= delta
	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0 and not frozen:
		velocity.y = P_JUMP_VELOCITY
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0

	# 全向输入：键盘纵向 W/↑=+1、S/↓=-1；横向 A/←=-1、D/→=+1。
	var iy := 0.0
	var ix := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		iy += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		iy -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		ix += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		ix -= 1.0
	# 叠加摇杆纵向(_joy_fwd，由基类 ui_forward 写入)与横向(_move_x)。
	iy = clampf(iy + _joy_fwd, -1.0, 1.0)
	ix = clampf(ix + _move_x, -1.0, 1.0)

	# 相机相对水平方向；无相机时退化为世界 FORWARD(0,0,-1) / RIGHT(1,0,0)。
	var fwd := Vector3.FORWARD
	var right := Vector3.RIGHT
	if camera != null:
		var b := camera.global_transform.basis
		fwd = Vector3(-b.z.x, 0.0, -b.z.z).normalized()
		right = Vector3(b.x.x, 0.0, b.x.z).normalized()

	var wish := fwd * iy + right * ix
	if wish.length() > 1.0:
		wish = wish.normalized()
	var speed := MOVE_SPEED * GameManager.speed_factor
	if flying:
		speed *= GameManager.FLY_SPEED_MULT
	if frozen:
		wish = Vector3.ZERO

	velocity.x = wish.x * speed
	velocity.z = wish.z * speed
	move_and_slide()

	# 飞行抬升：目标 = 脚下平台顶面 + FLY_HEIGHT（与跑酷模式同为「地面相对高度」）。
	# 不能直接用绝对世界高度 FLY_HEIGHT：平台 y 最高 4.5、顶面 5.1，
	# 玩家原点停在 4.3 会让胶囊底面（3.6）插进平台里，被碰撞体顶住甚至卡死。
	if flying:
		var target_y: float = _fly_base_y() + FLY_HEIGHT
		global_position.y = move_toward(global_position.y, target_y, 6.0 * delta)

	# 跑步动画（按实际水平移动速度摆腿，停止时归位）；引用均由 super._ready()->_build() 创建。
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if not frozen:
		_run_phase += delta * (4.0 + horiz_speed * 0.4)
	var swing := sin(_run_phase) * 0.7
	_leg_l.rotation.x = swing
	_leg_r.rotation.x = -swing
	_arm_l.rotation.x = -swing
	_arm_r.rotation.x = swing
	_torso.position.y = abs(sin(_run_phase)) * 0.06

	# 飞行翅膀显隐与扇动（复用基类 _update_wings，含 _torso 前倾）。
	_update_wings(flying)

	# 阴影贴在自身脚下：胶囊底面在原点下方 FOOT_OFFSET(0.7) 处，+0.02 避免与地面 z-fighting。
	if _shadow != null:
		_shadow.position.y = -FOOT_OFFSET + 0.02

## 还原点复活：由 world/PlatformLevel.gd 在检测到坠落后调用。
func teleport_to(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_fall_reported = false
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	# 复活后脚下地面变了，飞行基准重新探测。
	_fly_base_valid = false

## 探测脚下平台顶面高度；无命中时沿用上次命中值（首次飞行则用当前高度反推）。
func _fly_base_y() -> float:
	var from: Vector3 = global_position + Vector3.UP * 2.0
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 16.0, collision_mask)
	q.exclude = [get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		_fly_base = float(hit["position"].y)
		_fly_base_valid = true
	elif not _fly_base_valid:
		_fly_base = global_position.y - FLY_HEIGHT
		_fly_base_valid = true
	return _fly_base
