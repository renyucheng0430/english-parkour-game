extends Node

## 全局游戏状态与服务：得分、生命、答题冻结标志、背包与词包状态。
## 所有状态变更都通过 EventBus 对外广播，UI 与逻辑解耦。

## 生命基准上限（重开一局恢复为该值）。
const BASE_MAX_HEALTH: int = 3
## 默认死亡原因（生命耗尽）。坠落身亡等其它结束路径会覆盖它。
const DEFAULT_DEATH_REASON: String = "生命耗尽"

## 背单词词表出题器（背单词模式进地图时使用）。
## 用 preload 而不是全局类名，避免新脚本尚未进入类缓存时解析失败。
const VocabQuizScript = preload("res://data/VocabQuiz.gd")

var score: int = 0
var health: int = BASE_MAX_HEALTH
var max_health: int = BASE_MAX_HEALTH
var frozen: bool = false
var game_over: bool = false
## 本局是否已抵达终点（成功结束）。与 game_over 互斥：两者任一为 true 时本局不再接受输入与伤害。
var run_finished: bool = false
## 本局的结束原因（显示在游戏结束遮罩上）：默认「生命耗尽」，坠落身亡时为「坠落深渊」。
var death_reason: String = DEFAULT_DEATH_REASON

# 背包与词包状态
var inventory: Dictionary = {}        # id(String) -> count(int)

## 当前生效的词包 id（空字符串 = 无提示）。
var active_wordpack: String = ""
## 已激活过的词包数量（本局统计，用于 HUD 展示）。
var wordpack_uses: int = 0

## 玩家前进速度系数（词包体系不提供减速道具，恒为 1.0）。
## 保留该成员是因为 characters/Player.gd 与 characters/PlatformPlayer.gd 会引用它。
var speed_factor: float = 1.0

## 受击冷却剩余时间（秒）：一次撞击只扣一次血，冷却期间再次受击不扣血。
var hit_cooldown: float = 0.0
## 受击冷却时长（秒）。
const HIT_COOLDOWN: float = 0.6

## ── 复活与「I to fly」飞行技能 ──
const REVIVE_COST: int = 5000          ## 复活所需分数
const FLY_DURATION: float = 4.0        ## 单次飞行持续秒数
const FLY_SPEED_MULT: float = 1.5      ## 飞行时水平速度倍率
var answered_count: int = 0            ## 本局已答题总数（驱动难度梯度）
var fly_charges: int = 0               ## 累计成功答对技能题次数（用于 HUD 显示）
var fly_time: float = 0.0              ## 剩余飞行秒数；>0 表示飞行中
var _fly_broadcast_accum: float = 0.0  ## 飞行状态广播节流累加器（秒）

## 当前选中的地图（由开局选图界面写入，Game 场景启动时读取）。
var selected_map: MapConfig = null

## 当前选中的单词包 id（由开局选包界面写入；空字符串 = 未限定，按全目录掉落）。
## 道具归属见 WordPack.PACKS：宝箱掉落与商城只在该包道具内流转，保证背包不串包。
## 注意：reset() 不清理此字段 —— 选包发生在进入场景之前，清掉会让本局失去归属。
var selected_wordpack: String = ""

## 错题复习模式（由菜单在开局前设置，reset() 不清理，与 selected_wordpack 同理）。
## 开启后本局抽题优先来自 StudyTracker 错题本；抽不到错题时回退普通抽题。
var review_mode: bool = false

## 本局题目来源："bank" 题库（刷题模式）/ "vocab" 背单词词表（背单词模式进地图）。
## 与 review_mode 同理由菜单在进场景前写入，reset() 不清理 ——
## Game._ready / PlatformGame._ready 都是进场景后才调 reset()，清掉会丢本局模式。
var quiz_source: String = "bank"
## 背单词模式的出题范围（单元号，0 = 全部单元），仅 quiz_source == "vocab" 时生效。
var vocab_unit: int = 0

## 当前玩家节点引用（由 Game 场景在 _ready 中写入），供宝箱定位玩家。
var player: Node3D = null

## 当前跑道根节点引用（由 Game 场景在 _ready 中写入），供宝箱沿跑道切线判断方向。
var track: Node3D = null

## 最高分持久化路径与缓存值（user:// 跨会话保存）。
const SAVE_PATH := "user://best_score.cfg"
var best_score: int = 0

## 当前活动闸门（未答题前有效，答题结算后清空）。
var _active_gate: QuizGate = null

## 重置一局游戏的状态并广播初始值。
func reset() -> void:
	# 本局学习统计重新开始；全局累计与错题明细不受影响。
	StudyTracker.reset_session()
	# 背单词出题器一并复位（牌组 / 最近出题记录 / 错词队列）。
	VocabQuizScript.reset_session()
	score = 0
	max_health = BASE_MAX_HEALTH
	health = max_health
	frozen = false
	game_over = false
	run_finished = false
	death_reason = DEFAULT_DEATH_REASON
	inventory = {}
	active_wordpack = ""
	wordpack_uses = 0
	# 速度系数走统一入口刷新（词包体系下恒为 1.0）。
	_refresh_speed_factor()
	hit_cooldown = 0.0
	answered_count = 0
	fly_charges = 0
	fly_time = 0.0
	_fly_broadcast_accum = 0.0
	EventBus.score_changed.emit(score)
	EventBus.health_changed.emit(health)
	EventBus.health_max_changed.emit(max_health)
	EventBus.fly_state_changed.emit(false, 0.0)
	EventBus.fly_charge_changed.emit(0)

func _ready() -> void:
	load_best()

## 从 user:// 读取历史最高分。
func load_best() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best_score = int(cfg.get_value("score", "best", 0))

## 若本局刷新纪录则写入 user://（失败静默忽略）。
func save_best() -> void:
	if score <= best_score:
		return
	best_score = score
	var cfg := ConfigFile.new()
	cfg.set_value("score", "best", best_score)
	if cfg.save(SAVE_PATH) == OK:
		EventBus.best_changed.emit(best_score)

## 增加得分。
func add_score(amount: int) -> void:
	score += amount
	EventBus.score_changed.emit(score)

## 添加道具到背包并广播变化。
func add_item(id: String, n: int = 1) -> void:
	inventory[id] = inventory.get(id, 0) + n
	EventBus.inventory_changed.emit(inventory)

## 查询某道具当前持有数量。
func get_item_count(id: String) -> int:
	return inventory.get(id, 0)

## 购买道具：分数不足返回 false 且不扣分。
func buy_item(id: String) -> bool:
	var info := ItemData.by_id(id)
	if score < info["price"]:
		return false
	add_score(-info["price"])
	SoundFX.play_power()
	add_item(id, 1)
	return true

## 使用道具：词包体系下全部道具都是「语法词包」，
## 使用后为下一次答题提供对应语法类别的速查表（介词/动词/名词/形容词/代词/
## 副词/时态/连词/限定词/词根），并扣减背包数量、广播背包变化。
func use_item(id: String) -> bool:
	if get_item_count(id) <= 0:
		EventBus.item_used.emit(id, false)
		return false
	var info := ItemData.by_id(id)
	# 词包激活：10 类语法效果全部命中，激活的提示在下一次答题结算时被消耗。
	# 用 get 读取：by_id 对未知 id 返回空字典，直接下标访问会抛运行时错误。
	var pack_id: String = ""
	if _is_wordpack_effect(int(info.get("effect", -1))):
		pack_id = str(info.get("id", id))
		active_wordpack = pack_id
		wordpack_uses += 1
	# 先扣减背包数量并广播，再广播词包激活：
	# 这样 UI 收到 wordpack_activated 时，背包与提示状态已经是自洽的。
	inventory[id] = get_item_count(id) - 1
	if inventory[id] <= 0:
		inventory.erase(id)
	EventBus.inventory_changed.emit(inventory)
	SoundFX.play_power()
	EventBus.item_used.emit(id, true)
	if pack_id != "":
		EventBus.wordpack_activated.emit(pack_id, WordPack.sheet(pack_id))
	return true

## 判断道具效果是否属于词包效果（10 类语法速查表全部命中）。
## 采用集合成员判定而非 match 多值分支：新增词包类别时只需补一处，
## 且不会因漏写某个枚举值导致该类别道具「点了没反应」。
func _is_wordpack_effect(effect: int) -> bool:
	return effect in [
		ItemData.Effect.PREP, ItemData.Effect.VERB, ItemData.Effect.NOUN,
		ItemData.Effect.ADJ, ItemData.Effect.PRON, ItemData.Effect.ADV,
		ItemData.Effect.TENSE, ItemData.Effect.CONJ, ItemData.Effect.DET,
		ItemData.Effect.ROOT,
	]

## 消耗当前生效的词包（一次答题结束后清除提示）。
func _consume_wordpack() -> void:
	if active_wordpack == "":
		return
	var pid: String = active_wordpack
	active_wordpack = ""
	EventBus.wordpack_consumed.emit(pid)

## 当前生效词包的速查表（无词包时返回空字典）。
func active_wordpack_sheet() -> Dictionary:
	if active_wordpack == "":
		return {}
	return WordPack.sheet(active_wordpack)

## 随机掉落一件道具到背包并广播获得事件。
## 已选单词包时只从该包的道具里抽（按包内件数加权），避免背包出现跨包道具；
## 未选包（为空或数据失效）时回退到全目录随机。
func grant_random_item() -> void:
	var id := WordPack.roll_item(selected_wordpack)
	add_item(id, 1)
	EventBus.item_obtained.emit(id)

## 预览宝箱最终奖励（不消耗任何状态、不修改宝箱）。
## 供答题界面显示「回答正确！获得 N 分」，保证提示数字与实际结算完全一致。
## 词包体系已移除幸运星 / 得分加倍等加成道具，这里只返回宝箱自身奖励。
func preview_chest_reward(chest: Chest) -> int:
	if chest == null or not is_instance_valid(chest):
		return 0
	return chest.get_reward()

## 刷新玩家前进速度系数。
## 词包体系不提供减速道具，本函数恒定返回 1.0；保留该函数与 speed_factor 成员，
## 是因为 characters/Player.gd 与 characters/PlatformPlayer.gd 都引用了 GameManager.speed_factor。
func _refresh_speed_factor() -> void:
	speed_factor = 1.0

## 受到伤害；返回实际扣除的血量（处于受击冷却时返回 0）。生命归零触发游戏结束。
## [param ignore_cooldown] 为 true 时无视受击冷却（用于答题扣血等独立惩罚）。
## 词包体系已移除护盾 / 无敌道具，故这里不再有「抵挡伤害」的分支。
func damage(amount: int, ignore_cooldown: bool = false) -> int:
	if game_over or run_finished:
		return 0
	# 飞行期间完全免伤：不扣血、不触发受击反馈。
	if fly_time > 0.0:
		return 0
	# 受击冷却：避免连续接触障碍时瞬间掉光血量
	if hit_cooldown > 0.0 and not ignore_cooldown:
		return 0
	# 实际扣血量按剩余生命封顶，避免血量不足时提示的数字大于真实扣血。
	var real_damage: int = mini(amount, health)
	health = max(0, health - amount)
	hit_cooldown = HIT_COOLDOWN
	SoundFX.play_buzz()
	EventBus.health_changed.emit(health)
	EventBus.player_damaged.emit(real_damage)
	if health == 0:
		trigger_game_over()
	return real_damage

## 回复生命；返回实际回复量（满血 / 已结束 / 已通关时返回 0）。
## 上限读 max_health：跑酷地图为 BASE_MAX_HEALTH（3），平台跳跃地图由场景改成 5，
## 这里不写死数值，两种模式共用同一套回血逻辑。
func heal(amount: int) -> int:
	if game_over or run_finished:
		return 0
	# 实际回复量按剩余上限封顶，避免满血时提示「+2」却一点没加。
	var real: int = mini(amount, max_health - health)
	if real <= 0:
		return 0
	health += real
	EventBus.health_changed.emit(health)
	EventBus.player_healed.emit(real)
	return real

## 触发游戏结束：「生命耗尽」与「坠落深渊」两条路径共用的收尾逻辑。
## [param reason] 为结束原因文案（显示在结束遮罩上）；传空字符串则保留当前原因。
## 幂等：已经结束时直接返回，避免重复发信号 / 重复写档。
func trigger_game_over(reason: String = "") -> void:
	if game_over:
		return
	# 已抵达终点（成功通关）后不再可能死亡：闸门答错等迟到结算直接忽略。
	if run_finished:
		return
	if reason != "":
		death_reason = reason
	game_over = true
	frozen = true
	save_best()
	EventBus.game_over.emit()

## 抵达终点：本局成功结束。冻结画面、结算最高分并广播 EventBus.run_finished。
## 幂等：已结束 / 已通关的局直接返回，避免重复写档与重复弹结局。
func trigger_finish() -> void:
	if run_finished or game_over:
		return
	run_finished = true
	frozen = true
	save_best()
	SoundFX.play_power()
	EventBus.run_finished.emit()

## 是否满足 5000 分复活条件（仅游戏结束且分数足够）。
func can_revive() -> bool:
	return game_over and score >= REVIVE_COST

## 花费 5000 分复活：继续本局，只扣分并恢复生命，不清空背包、不重置分数、不写最高分。
func revive() -> bool:
	if not can_revive():
		return false
	add_score(-REVIVE_COST)
	game_over = false
	frozen = false
	death_reason = DEFAULT_DEATH_REASON
	health = maxi(1, max_health / 2)
	if health > max_health:
		health = max_health
	hit_cooldown = HIT_COOLDOWN
	EventBus.health_changed.emit(health)
	EventBus.game_revived.emit()
	SoundFX.play_power()
	return true

## 本局答题进度对应的难度档（0 最易 → 4 最难）：每 2 道题升 1 档，极限图额外 +1。
func quiz_stage() -> int:
	var s := int(answered_count / 2)
	if selected_map != null and (selected_map.difficulty == "极限"):
		s += 1
	return clampi(s, 0, 4)

## 统一抽题入口：背单词模式走词表，复习模式优先错题本，其余按进度从题库抽。
## 只改变题目来源，不影响冻结 / 奖励 / 闸门 / 宝箱行为。
func _pick_question(prefer_rarity: String) -> QuestionData:
	# 复习模式优先；背单词局只从错题本反查词表题，反查不到就正常出单词题 ——
	# 绝不回落到题库，保证背单词局里不会突然冒出一道题库题。
	if review_mode:
		if quiz_source == "vocab":
			var vocab_q: QuestionData = _vocab_review_question()
			if vocab_q != null:
				return vocab_q
			return VocabQuizScript.next_question(vocab_unit)
		var review_q: QuestionData = QuizBank.get_review_question()
		if review_q != null:
			return review_q
	# 背单词模式：题目全部来自所选单元的词表（unit 0 = 全部单元）。
	if quiz_source == "vocab":
		return VocabQuizScript.next_question(vocab_unit)
	return QuizBank.get_question_by_progress(quiz_stage(), prefer_rarity)

## 背单词局的复习抽题：取错题本里「错误次数最高」的一批 key，随机挑一道能反查到词条的重做。
## 同分候选必须打乱 —— 否则永远拿 rows[0]，一局里会反复出同一个词。
## 全部反查不到（题库题）时返回 null，由调用方回落到正常词表出题。
## 注：quiz_source 与 review_mode 同时为真属于防御性混合态 —— 正常入口（菜单「用单词题进入地图」）
## 已经清掉复习标记，这里的分支只为兜住手工改状态 / 将来新增入口的情况。
func _vocab_review_question() -> QuestionData:
	var rows: Array[Dictionary] = StudyTracker.wrong_questions()
	if rows.is_empty():
		return null
	var top_wrong: int = int(rows[0].get("wrong", 0))
	var keys: Array[String] = []
	for row in rows:
		if int(row.get("wrong", 0)) != top_wrong:
			break
		keys.append(str(row.get("key", "")))
	keys.shuffle()
	for k in keys:
		var q: QuestionData = VocabQuizScript.review_question_from_key(k)
		if q != null:
			return q
	return null

## 请求「I to fly」：飞行中 / 冻结中 / 已结束直接忽略，否则抽一道题并冻结，弹出技能答题。
func request_fly() -> void:
	if fly_time > 0.0 or frozen or game_over:
		return
	var q := _pick_question("")
	frozen = true
	EventBus.fly_quiz_opened.emit(q)

## 结算技能答题：答对累计次数并立即起飞，答错给提示；两种情况都恢复 frozen 并关闭答题面板。
func resolve_fly_quiz(correct: bool) -> void:
	_consume_wordpack()
	frozen = false
	answered_count += 1
	if correct:
		fly_charges += 1
		EventBus.fly_charge_changed.emit(fly_charges)
		activate_fly()
	else:
		SoundFX.play_buzz()
		EventBus.fly_quiz_result.emit(false)
	EventBus.quiz_closed.emit()

## 激活飞行：设置剩余时长并广播状态与结果。
func activate_fly() -> void:
	fly_time = FLY_DURATION
	EventBus.fly_state_changed.emit(true, fly_time)
	EventBus.fly_quiz_result.emit(true)
	SoundFX.play_power()

## 打开宝箱：按宝箱等级偏好抽取题目并冻结玩家，弹出答题界面。
func open_chest(chest: Chest) -> void:
	if chest == null or not is_instance_valid(chest):
		return
	if frozen or game_over:
		# 请求被拒：回滚「已请求」标记，否则宝箱会变成既不开、也不再触发的死箱。
		chest.cancel_request()
		return
	# 宝箱等级即期望难度：史诗宝箱优先出 epic 题，普通宝箱基本只出 common 题。
	var q := _pick_question(chest.get_rarity_name())
	frozen = true
	EventBus.quiz_opened.emit(q, chest)

## 结算答题结果：正确则给奖励并开启宝箱，错误则保持锁定。
## 宝箱可能在结算延迟期间随场景一起被释放（例如答题时退回菜单），需先校验有效性。
func resolve_quiz(correct: bool, chest: Chest) -> void:
	_consume_wordpack()
	answered_count += 1
	var chest_valid: bool = chest != null and is_instance_valid(chest)
	if correct and chest_valid:
		var reward := chest.get_reward()
		add_score(reward)
		SoundFX.play_ding()
		var rarity_name := chest.get_rarity_name()
		chest.open()
		EventBus.chest_opened.emit(rarity_name, reward)
		grant_random_item()
	elif correct:
		# 宝箱已销毁：不再发奖励，只补一个成功音效并正常关闭面板。
		SoundFX.play_ding()
	else:
		SoundFX.play_buzz()
	frozen = false
	EventBus.quiz_closed.emit()

## 打开闸门：随机抽取题目并冻结玩家，弹出答题界面。
## 闸门不限定难度（空难度偏好 = 全题库等概率）。
func open_gate(gate: QuizGate) -> void:
	if frozen or game_over:
		return
	var q := _pick_question("")
	frozen = true
	_active_gate = gate
	EventBus.gate_quiz_opened.emit(q, gate)

## 结算闸门答题：正确开启并加分；错误扣 1 生命但仍开启放行（保证进度）。
func resolve_gate(correct: bool, gate: QuizGate) -> void:
	_consume_wordpack()
	answered_count += 1
	if correct:
		add_score(80)
		SoundFX.play_ding()
	else:
		# 答题扣血与撞击扣血相互独立，不受受击冷却影响（ignore_cooldown=true），
		# 否则刚撞过障碍后立刻答错闸门会被冷却吞掉，玩家不会掉血。
		damage(1, true)
	if gate != null and is_instance_valid(gate):
		gate.clear_gate()   # 内部触发 gate_cleared，由主场景释放对玩家的阻挡
	_active_gate = null
	# 答错扣完最后 1 点血时，damage() 会触发 game_over 并冻结游戏；
	# 这里不能无条件解冻，否则游戏结束后的冻结状态会被破坏。
	if not game_over:
		frozen = false
	EventBus.quiz_closed.emit()

## 每帧倒计时受击冷却与飞行剩余时间（仅在 > 0 时递减）。
## 词包体系已移除磁吸 / 无敌 / 缓速道具，不再有对应的持续时间倒计时。
func _process(delta: float) -> void:
	if hit_cooldown > 0.0:
		hit_cooldown = max(0.0, hit_cooldown - delta)
	# 飞行倒计时：飞行期间每 0.1 秒节流广播剩余秒数，归零时广播结束。
	# 冻结（答题中）与游戏结束时暂停倒计时：否则 4 秒飞行会在 10 秒的答题面板后凭空耗尽，
	# 玩家答完题刚恢复控制就开始下坠。
	if fly_time > 0.0 and not frozen and not game_over:
		fly_time = max(0.0, fly_time - delta)
		if fly_time <= 0.0:
			_fly_broadcast_accum = 0.0
			EventBus.fly_state_changed.emit(false, 0.0)
		else:
			_fly_broadcast_accum += delta
			if _fly_broadcast_accum >= 0.1:
				_fly_broadcast_accum = 0.0
				EventBus.fly_state_changed.emit(true, fly_time)
