class_name QuizBank
extends RefCounted

## 题库加载器：从 res://data/questions.json 解析题目并缓存。
## 新增/修改题目只需编辑 JSON，无需改动代码，便于后续增删扩展。
##
## 抽题策略：
##   1. 按「难度偏好」抽题：宝箱等级决定期望难度，史诗宝箱优先出 epic 题；
##   2. 难度层之间按权重表随机回退，且回退方向刻意不对称 ——
##      史诗宝箱偶尔出基础题（保底不卡关），普通宝箱几乎不会出史诗题（等级感明确）；
##   3. 层内「不重复优先」：排除最近若干次抽过的题目，避免玩家反复遇到同一道题。
##   4. 按「本局答题进度」抽题（get_question_by_progress）：stage 0→4 由易到难，
##      common 逐步让位给 rare / epic，宝箱等级仍能适度抬高对应层权重。

static var _questions: Array[QuestionData] = []
static var _loaded: bool = false

## 最近抽中题目的键（题干 + 答案），用于「不重复优先」抽取。
static var _recent_keys: Array[String] = []
## 上一次抽中题目在 _questions 中的下标；-1 表示尚未抽过。
static var _last_index: int = -1

## 「不重复优先」的回溯窗口长度：最近 N 次抽过的题目会被优先排除。
const RECENT_MEMORY: int = 5

## 按本局答题进度的难度层权重（索引即 stage 0~4）。
## stage 0 只出 common，stage 4 以 epic 为主，形成由易到难的梯度。
const PROGRESS_WEIGHTS: Array[Dictionary] = [
	{"common": 100, "rare": 0, "epic": 0},
	{"common": 80, "rare": 20, "epic": 0},
	{"common": 30, "rare": 60, "epic": 10},
	{"common": 0, "rare": 55, "epic": 45},
	{"common": 0, "rare": 25, "epic": 75},
]

## 难度层的固定展开顺序，保证抽题过程可复现、可预测。
const RARITY_ORDER := ["common", "rare", "epic"]

## 懒加载题目；多次调用只会解析一次。
static func load_questions() -> void:
	if _loaded:
		return
	_loaded = true

	if not FileAccess.file_exists("res://data/questions.json"):
		push_error("QuizBank: 找不到 res://data/questions.json")
		return

	var file := FileAccess.open("res://data/questions.json", FileAccess.READ)
	if file == null:
		push_error("QuizBank: 无法打开题目文件")
		return
	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary) or not parsed.has("questions"):
		push_error("QuizBank: 题目 JSON 格式错误")
		return

	var list: Array = parsed["questions"]
	for raw in list:
		if not (raw is Dictionary):
			continue
		var q := QuestionData.new()
		q.prompt = str(raw.get("prompt", ""))
		var t := str(raw.get("type", "choice"))
		q.type = QuestionData.Type.CHOICE if t == "choice" else QuestionData.Type.FILL
		var opts_variant: Variant = raw.get("options", [])
		if opts_variant is Array:
			for o in opts_variant:
				q.options.append(str(o))
		q.answer = str(raw.get("answer", ""))
		q.rarity = str(raw.get("rarity", "common"))
		q.explanation = str(raw.get("explanation", ""))
		var alt_variant: Variant = raw.get("alt_answers", [])
		if alt_variant is Array:
			for o in alt_variant:
				q.alt_answers.append(str(o))
		var lvl: int = int(raw.get("level", -1))
		if lvl == -1:
			match q.rarity:
				"rare": q.level = 1
				"epic": q.level = 2
				_: q.level = 0
		else:
			q.level = lvl
		q.topic = str(raw.get("topic", ""))
		q.unit = int(raw.get("unit", 0))
		_questions.append(q)

## 按「本局答题进度」抽取一道题目，stage 0（开局最易）→ 4（后期最难）。
## [param prefer_rarity] 为宝箱等级偏好，与当前 stage 有交集时该层权重适度提高；
## 无交集时以 stage 为准。层内复用「不重复优先」机制。
static func get_question_by_progress(stage: int, prefer_rarity: String) -> QuestionData:
	load_questions()
	if _questions.is_empty():
		return _fallback_question()

	var s: int = clampi(stage, 0, 4)
	var base: Dictionary = PROGRESS_WEIGHTS[s]
	var prefer: String = prefer_rarity.strip_edges().to_lower()
	var weights: Dictionary = _progress_layer_weights(base, prefer)
	var groups: Array[Dictionary] = _build_progress_groups(weights)
	if groups.is_empty():
		# stage 允许的层恰好都无题：回退到有题的最近层（按层序等权）。
		groups = _build_progress_groups({"common": 1, "rare": 1, "epic": 1})
	if groups.is_empty():
		return _fallback_question()

	# 1) 按权重选出难度层。
	var total_weight: int = 0
	for g in groups:
		total_weight += int(g["weight"])
	var roll: int = randi() % total_weight
	var acc: int = 0
	var chosen: Array = []
	for g in groups:
		acc += int(g["weight"])
		if roll < acc:
			chosen = g["indices"]
			break
	if chosen.is_empty():
		chosen = groups[0]["indices"]

	# 2) 层内「不重复优先」（复用既有机制）。
	var candidates: Array = _unseen_candidates(chosen)
	if candidates.is_empty():
		candidates = _excluding_last(chosen)
	if candidates.is_empty():
		candidates = chosen

	var index: int = int(candidates[randi() % candidates.size()])
	_record_draw(index)
	return _questions[index]

## 按稳定键（题干 + 换行 + 答案）精确找题；找不到返回 null，不返回兜底题。
static func get_question_by_key(key: String) -> QuestionData:
	load_questions()
	for q in _questions:
		if StudyTracker.question_key(q) == key:
			return q
	return null

## 复习抽题：从错题本取题，优先抽错误次数最高的题（在并列最高错题中随机，
## 避免永远抽到同一道）；没有错题时返回 null，由调用方回退普通抽题。
static func get_review_question() -> QuestionData:
	var rows: Array[Dictionary] = StudyTracker.wrong_questions()
	if rows.is_empty():
		return null
	load_questions()
	var top_wrong: int = int(rows[0].get("wrong", 0))
	var candidates: Array[QuestionData] = []
	for row in rows:
		if int(row.get("wrong", 0)) != top_wrong:
			break
		var q: QuestionData = get_question_by_key(str(row.get("key", "")))
		if q != null:
			candidates.append(q)
	if candidates.is_empty():
		return null
	var picked: QuestionData = candidates[randi() % candidates.size()]
	var index: int = _questions.find(picked)
	if index >= 0:
		_record_draw(index)
	return picked

## 生成进度抽题的难度层权重。
## 基础权重整体 ×2；若偏好层与 stage 有交集，则该层取 3×原权重，
## 等价于「该层权重 ×1.5 后重新归一化」，且全程保持整数以便用 randi() 复现。
static func _progress_layer_weights(base: Dictionary, prefer: String) -> Dictionary:
	var out: Dictionary = {}
	for rarity in RARITY_ORDER:
		var w: int = int(base.get(rarity, 0))
		if w <= 0:
			continue
		out[rarity] = w * 2
	if not prefer.is_empty() and out.has(prefer):
		out[prefer] = int(base.get(prefer, 0)) * 3
	return out

## 按权重表组装「有题」的难度层分组（无题的层直接跳过，即自动回退）。
static func _build_progress_groups(weights: Dictionary) -> Array[Dictionary]:
	var groups: Array[Dictionary] = []
	for rarity in RARITY_ORDER:
		var w: int = int(weights.get(rarity, 0))
		if w <= 0:
			continue
		var bucket: Array[int] = []
		for i in range(_questions.size()):
			if _questions[i].rarity == rarity:
				bucket.append(i)
		if bucket.is_empty():
			continue
		groups.append({"weight": w, "indices": bucket})
	return groups

## 取候选中「最近若干次未出现过」的题目下标。
static func _unseen_candidates(indices: Array) -> Array[int]:
	var out: Array[int] = []
	for i in indices:
		var index: int = int(i)
		if not _recent_keys.has(_question_key(index)):
			out.append(index)
	return out

## 排除上一次抽中的题目，保证同一难度层内不会连续重复。
static func _excluding_last(indices: Array) -> Array[int]:
	var out: Array[int] = []
	for i in indices:
		var index: int = int(i)
		if index != _last_index:
			out.append(index)
	return out

## 题目唯一键：题干 + 答案（用于判断是否最近抽过）。
static func _question_key(index: int) -> String:
	var q: QuestionData = _questions[index]
	return q.prompt + "\n" + q.answer

## 记录本次抽取：更新最近题目键与上次下标。
static func _record_draw(index: int) -> void:
	_last_index = index
	_recent_keys.append(_question_key(index))
	while _recent_keys.size() > RECENT_MEMORY:
		_recent_keys.remove_at(0)

## 内置兜底题：题库为空时返回，保证游戏不崩溃。
static func _fallback_question() -> QuestionData:
	var fallback := QuestionData.new()
	fallback.prompt = "示例题：What is 2 + 2?"
	fallback.type = QuestionData.Type.CHOICE
	fallback.options = ["3", "4", "5", "6"]
	fallback.answer = "4"
	return fallback

## 统计各难度层题数，供 QA 验证题库分布。
static func count_by_rarity() -> Dictionary:
	load_questions()
	var out: Dictionary = {"common": 0, "rare": 0, "epic": 0}
	for q in _questions:
		if out.has(q.rarity):
			out[q.rarity] = int(out[q.rarity]) + 1
	return out

## 题目总数，供 QA 验证。
static func total_count() -> int:
	load_questions()
	return _questions.size()
