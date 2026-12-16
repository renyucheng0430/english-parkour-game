class_name VocabQuiz
extends RefCounted

## 背单词模式下进地图时的出题器（纯静态，风格对齐 QuizBank）。
##
## 题目全部由 data/VocabBank.gd 的词表现场生成，不引入任何外部 JSON：
##   * zh2en_fill     看汉语写单词（FILL，答案为英文）
##   * scramble_fill  字母拼词（FILL，题面给出打乱后的字母）
##   * en2zh_choice   看英文选中文（CHOICE，答案为中文）
##   * zh2en_choice   看中文选英文（CHOICE，答案为英文）
##
## 抽题策略：先把词表洗成一轮牌组顺序抽，抽完再重建；最近 RECENT_MEMORY 题涉及的
## 单词不重复出现，避免同一局里连续撞到同一个词。
## 复习路径由 review_question_from_key() 提供：错题本 key 为「题干 + 换行 + 答案」，
## 用末行答案反查词表即可复原一道单词题；反查不到（比如错题本是题库题）时返回 null，
## 由 GameManager 回落到正常词表出题（背单词局不会因此冒出题库题）。

## 词表访问层：用 preload 而不是全局类名，避免新脚本尚未进入类缓存时解析失败。
const Bank = preload("res://data/VocabBank.gd")

## 最近抽中的单词数量（按英文去重，4 类题型共用同一套记录）。
const RECENT_MEMORY: int = 5
## 字母拼词的最大重试次数：同字母重复的词（如 see）容易打乱回原样。
const SCRAMBLE_RETRIES: int = 8
## 字母拼词只处理单个英文单词，长度落在这个区间才有练习价值且题干放得下。
const SCRAMBLE_MIN_LEN: int = 3
const SCRAMBLE_MAX_LEN: int = 12
## 选择题干扰项数量（加上正确答案共 4 个选项）。
const DISTRACTOR_COUNT: int = 3

## 不规则词条兜底表：键为小写英文。
##   alt —— 额外可接受的答案（缩写展开、词组去掉连字符 / 空格的常见写法）。
## 多义项（中文含「；」）与括号补充说明由 _primary_zh() 统一裁剪，不必逐条登记。
const OVERRIDES: Dictionary = {
	"doesn't": {"alt": ["does not"]},
	"hard-working": {"zh": "工作努力的", "alt": ["hardworking"]},
	"science museum": {"alt": ["sciencemuseum"]},
	"post office": {"alt": ["postoffice"]},
	"on foot": {"alt": ["onfoot"]},
	"traffic light": {"alt": ["trafficlight"]},
}

## 当前牌组（词条字典）与下一张的下标。
static var _deck: Array[Dictionary] = []
static var _deck_index: int = 0
## 牌组对应的单元号（-1 = 尚未构建），单元切换时强制重建。
static var _deck_unit: int = -1
## 最近抽中的单词（英文），用于「最近 N 题不重复」。
static var _recent_words: Array[String] = []
## 错词队列：错题本反查到的词条先排队，下一次重建牌组时优先出，形成最简单的间隔复习。
static var _wrong_queue: Array[Dictionary] = []

## 清空一局的开局状态（切图 / 重开 / reset 时调用）。
static func reset_session() -> void:
	_deck.clear()
	_deck_index = 0
	_deck_unit = -1
	_recent_words.clear()
	_wrong_queue.clear()

## 抽下一道单词题。[param unit_no] 为 0 表示全部单元。
## 牌组抽空后自动重建；最近 RECENT_MEMORY 题涉及过的词优先跳过。
static func next_question(unit_no: int) -> QuestionData:
	var pool: Array[Dictionary] = Bank.words_of_unit(unit_no)
	if pool.is_empty():
		# 单元号非法时退回全部单元，保证任何入口都不会抽不到题。
		pool = Bank.words_of_unit(0)
	if pool.is_empty():
		return _fallback_question()
	if unit_no != _deck_unit or _deck.is_empty() or _deck_index >= _deck.size():
		_build_deck(pool, unit_no)
	var entry: Dictionary = _draw_entry()
	return _make_question(entry, _pick_type(entry))

## 从错题本 key（题干 + 换行 + 答案）复原一道单词题。
## 末行答案按英文反查词表；反查不到返回 null，由 GameManager 回落正常词表出题
## （不回落题库，保证背单词局全是词表题）。
static func review_question_from_key(key: String) -> QuestionData:
	var lines: PackedStringArray = key.split("\n")
	if lines.is_empty():
		return null
	var answer: String = str(lines[lines.size() - 1]).strip_edges()
	if answer.is_empty():
		return null
	var entry: Dictionary = _find_entry_by_en(answer)
	if entry.is_empty():
		return null
	# 反查命中的词条同时进入错词队列：下一轮牌组重建时优先再问一次。
	if not _has_queued_word(str(entry.get("en", ""))):
		_wrong_queue.append(entry)
	# 复习统一回到「看汉语写单词」：错词最需要练的是从中文主动回忆英文拼写。
	return _make_question(entry, "zh2en_fill")

## ── 牌组 ─────────────────────────────────────────────────────────

## 重建牌组：错词队列里的词条排在前面，其余洗牌。
static func _build_deck(pool: Array[Dictionary], unit_no: int) -> void:
	_deck_unit = unit_no
	_deck_index = 0
	var front: Array[Dictionary] = []
	for e in _wrong_queue:
		var en: String = str(e.get("en", ""))
		if _contains_word(pool, en) and not _contains_word(front, en):
			front.append(e)
	_wrong_queue.clear()
	var rest: Array[Dictionary] = pool.duplicate()
	rest.shuffle()
	_deck.clear()
	_deck.append_array(front)
	_deck.append_array(rest)

## 错词队列里是否已有该单词（避免同一个错词被反复排队、挤占牌组前段）。
static func _has_queued_word(en: String) -> bool:
	for e in _wrong_queue:
		if str(e.get("en", "")) == en:
			return true
	return false

## 取下一张词条：跳过最近出过的词，整副牌都在最近记录里时直接取当前位置的词。
static func _draw_entry() -> Dictionary:
	var count: int = _deck.size()
	# 牌组词数不足 RECENT_MEMORY 时，「最近 N 题不重复」会把所有词都算成最近出过，
	# 每次都要走完整圈才落在一处：直接清空记录，保证小牌组也能正常轮转。
	if count <= RECENT_MEMORY:
		_recent_words.clear()
	var start: int = _deck_index % count
	var picked: Dictionary = _deck[start]
	var picked_index: int = start
	for offset in range(count):
		var idx: int = (_deck_index + offset) % count
		var candidate: Dictionary = _deck[idx]
		picked = candidate
		picked_index = idx
		if not _recent_words.has(str(candidate.get("en", ""))):
			break
	_deck_index = picked_index + 1
	_remember_recent(str(picked.get("en", "")))
	return picked

## 记录最近出过的单词，只保留最近 RECENT_MEMORY 个。
static func _remember_recent(en: String) -> void:
	_recent_words.append(en)
	while _recent_words.size() > RECENT_MEMORY:
		_recent_words.remove_at(0)

## 列表中是否存在该英文词条。
static func _contains_word(list: Array, en: String) -> bool:
	for e in list:
		if str((e as Dictionary).get("en", "")) == en:
			return true
	return false

## 按英文反查词条（忽略大小写与首尾空白）；找不到返回空字典。
static func _find_entry_by_en(en: String) -> Dictionary:
	var target: String = en.strip_edges().to_lower()
	for e in Bank.words_of_unit(0):
		if str(e.get("en", "")).strip_edges().to_lower() == target:
			return e
	return {}

## ── 出题 ─────────────────────────────────────────────────────────

## 随机题型：字母拼词只对单个英文单词开放，其余词条在另外三类里等概率抽。
static func _pick_type(entry: Dictionary) -> String:
	var types: Array[String] = ["zh2en_fill", "en2zh_choice", "zh2en_choice"]
	if _can_scramble(str(entry.get("en", ""))):
		types.append("scramble_fill")
	return types[randi() % types.size()]

## 组装一道 QuestionData：统一写入 rarity / topic / unit / strict_answer / explanation。
static func _make_question(entry: Dictionary, type: String) -> QuestionData:
	var en: String = str(entry.get("en", ""))
	var zh_full: String = str(entry.get("zh", ""))
	var zh: String = _primary_zh(zh_full)
	var unit: int = int(entry.get("unit", 0))

	var q := QuestionData.new()
	q.rarity = "common"
	q.topic = "单词"
	q.unit = unit
	q.strict_answer = true
	q.explanation = "%s = %s（Unit %d）" % [en, zh_full, unit]
	q.alt_answers = _alt_answers(en)

	if type == "scramble_fill":
		var letters: String = _scramble(en)
		if not letters.is_empty():
			q.type = QuestionData.Type.FILL
			q.prompt = "【字母拼词】Unit %d · 请把字母拼成单词（汉语：%s）\n乱序字母：%s" % [
				unit, zh, letters]
			q.answer = en
			return q
		# 打乱失败（重试次数内始终等于原词）时回退成「看汉语写单词」。

	match type:
		"en2zh_choice":
			q.type = QuestionData.Type.CHOICE
			q.prompt = "【看英文选中文】Unit %d · %s" % [unit, en]
			q.answer = zh
			q.options = _choice_options(unit, "zh", zh)
		"zh2en_choice":
			q.type = QuestionData.Type.CHOICE
			q.prompt = "【看中文选英文】Unit %d · %s" % [unit, zh]
			q.answer = en
			q.options = _choice_options(unit, "en", en)
		_:
			q.type = QuestionData.Type.FILL
			q.prompt = "【看汉语写单词】Unit %d · %s" % [unit, zh]
			q.answer = en
	return q

## 中文释义裁剪：多义项只取第一个（用于题干与选项），并去掉括号补充说明。
static func _primary_zh(zh: String) -> String:
	var s: String = zh
	var cut: int = s.find("；")
	if cut >= 0:
		s = s.substr(0, cut)
	var paren: int = s.find("（")
	if paren >= 0:
		s = s.substr(0, paren)
	return s.strip_edges()

## 额外可接受答案：来自 OVERRIDES 的 alt 列表（无登记时返回空数组）。
static func _alt_answers(en: String) -> Array[String]:
	var out: Array[String] = []
	var ov: Dictionary = OVERRIDES.get(en.strip_edges().to_lower(), {})
	for a in (ov.get("alt", []) as Array):
		out.append(str(a))
	return out

## 字母拼词：只接受单个纯字母英文单词，长度 3–12。
static func _can_scramble(en: String) -> bool:
	if en.length() < SCRAMBLE_MIN_LEN or en.length() > SCRAMBLE_MAX_LEN:
		return false
	for i in en.length():
		var c: String = en[i]
		if not ((c >= "a" and c <= "z") or (c >= "A" and c <= "Z")):
			return false
	return true

## 打乱字母；统一按小写打乱，避免 Italian 变成 ilatIan 这种大小写混杂的题面。
## 重试 SCRAMBLE_RETRIES 次仍与原词相同则返回空字符串（由调用方回退题型）。
static func _scramble(word: String) -> String:
	var lower: String = word.to_lower()
	for _attempt in SCRAMBLE_RETRIES:
		var letters: Array[String] = []
		for i in lower.length():
			letters.append(lower[i])
		letters.shuffle()
		var out: String = ""
		for c in letters:
			out += c
		if out != lower:
			return out
	return ""

## 组装选择题选项：正确答案 + DISTRACTOR_COUNT 个干扰项，顺序随机。
## 干扰项优先取同单元、长度接近的其它释义；不足时跨单元补齐。
static func _choice_options(unit: int, field: String, answer: String) -> Array[String]:
	var picks: Array[String] = []
	_collect_distractors(Bank.words_of_unit(unit), field, answer, picks)
	if picks.size() < DISTRACTOR_COUNT:
		_collect_distractors(Bank.words_of_unit(0), field, answer, picks)
	var options: Array[String] = picks.duplicate()
	options.append(answer)
	options.shuffle()
	return options

## 收集干扰项：[param field] 为 "zh"（取裁剪后的中文）或 "en"（取英文）。
## 相同文本去重；按与正确答案的长度差升序（长度接近更像同一个层级），同长度随机。
static func _collect_distractors(entries: Array[Dictionary], field: String,
		answer: String, out: Array[String]) -> void:
	var candidates: Array[Dictionary] = []
	for e in entries:
		var text: String = _field_text(e, field)
		if text.is_empty() or text == answer or out.has(text):
			continue
		candidates.append({"text": text, "gap": absi(text.length() - answer.length())})
	candidates.shuffle()
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["gap"]) < int(b["gap"]))
	for c in candidates:
		if out.size() >= DISTRACTOR_COUNT:
			return
		var text: String = str(c["text"])
		if out.has(text):
			continue
		out.append(text)

## 词条在指定字段上的展示文本。
static func _field_text(entry: Dictionary, field: String) -> String:
	if field == "zh":
		return _primary_zh(str(entry.get("zh", "")))
	return str(entry.get("en", ""))

## 内置兜底题：词表意外为空时返回，保证游戏不崩溃。
static func _fallback_question() -> QuestionData:
	var q := QuestionData.new()
	q.prompt = "【看汉语写单词】Unit 1 · 邮局"
	q.type = QuestionData.Type.FILL
	q.answer = "post office"
	q.rarity = "common"
	q.topic = "单词"
	q.unit = 1
	q.strict_answer = true
	q.explanation = "post office = 邮局（Unit 1）"
	return q
