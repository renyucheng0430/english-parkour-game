class_name AnswerNormalizer
extends RefCounted

## 填空题答案归一化与宽容比对工具（纯字符串处理，零外部资源）。
##
## 「多答案 + 缩写 + 同义词 + 词形」四级宽容（仅对填空题 FILL 生效；
## 选择题仍按选项文本精确比对，忽略大小写与首尾空白，不做任何放宽）：
##   1. 多答案：accepted_answers() 汇总 q.answer + q.alt_answers，
##      is_correct_any() 逐个调用 is_correct，任一命中即判正确；
##   2. 缩写：normalize() 按词把 i'm / it's / don't 等展开为完整形式；
##   3. 同义词：SYNONYMS 把答案词的常见同义词加入词形宽容的允许集合；
##   4. 词形：WORD_FORMS 把答案词的原形/变形加入允许集合。
##
## 单次 is_correct 的判定顺序：
##   1. 归一化后完全相等 → 正确；
##   2. 双方都是多词且词集合相同（忽略顺序）→ 正确（应对 "playing are"）；
##   3. 答案作为整词短语出现在玩家输入中 → 正确（应对 "since 2010"）；
##   4. 词形/同义宽容：答案的每个词都能在「玩家输入 ∪ 其词形展开 ∪ 同义词」中找到对应，
##      且输入的每个词也必须在允许集合内（双向校验，避免多词答案只填一个词就判对）。
##
## 刻意不引入模糊匹配 / 编辑距离：儿童英语学习游戏里「差一个字母」就该判错。

## 词形对照表：变形形式 → 原形（或近义原形）。
## 用于「玩家填了原形、答案给了变形」的宽容判定，例如 buy → bought、healthy → health。
## 值始终保持为单个 String（Dictionary 结构不变）。
const WORD_FORMS: Dictionary = {
	# —— 原有 9 组 ——
	"bought": "buy",
	"healthy": "health",
	"playing": "play",
	"rains": "rain",
	"goes": "go",
	"feet": "foot",
	"is": "be",
	"first": "one",
	"since": "for",
	# —— 不规则动词过去式 ——
	"went": "go",
	"ate": "eat",
	"saw": "see",
	"took": "take",
	"found": "find",
	"gave": "give",
	"made": "make",
	"said": "say",
	"told": "tell",
	"ran": "run",
	"wrote": "write",
	"read": "read",
	"did": "do",
	"got": "get",
	"came": "come",
	"knew": "know",
	"thought": "think",
	"brought": "bring",
	"caught": "catch",
	"taught": "teach",
	"slept": "sleep",
	"swam": "swim",
	"drank": "drink",
	"had": "have",
	"was": "be",
	"were": "be",
	"been": "be",
	# —— 名词不规则复数 ——
	"children": "child",
	"teeth": "tooth",
	"mice": "mouse",
	"people": "person",
	"boxes": "box",
	"knives": "knife",
	"men": "man",
	"women": "woman",
	"geese": "goose",
	"leaves": "leaf",
	"babies": "baby",
	"cities": "city",
	"tomatoes": "tomato",
	"potatoes": "potato",
	# —— 形容词 / 副词 / 比较等级 ——
	"happy": "glad",
	"glad": "happy",
	"big": "large",
	"large": "big",
	"small": "little",
	"little": "small",
	"quick": "fast",
	"fast": "quick",
	"beautiful": "pretty",
	"pretty": "beautiful",
	"bigger": "big",
	"biggest": "big",
	"taller": "tall",
	"tallest": "tall",
	"better": "good",
	"best": "good",
	"worse": "bad",
	"worst": "bad",
	"quickly": "quick",
	"slowly": "slow",
	"rainy": "rain",
	"sunny": "sun",
	"windy": "wind",
	"cloudy": "cloud",
	# —— 第三人称单数 ——
	"plays": "play",
	"studies": "study",
	"watches": "watch",
	"does": "do",
	"has": "have",
	"likes": "like",
	"lives": "live",
	"teaches": "teach",
	"flies": "fly",
	"carries": "carry",
	# —— 进行时 / 过去分词 ——
	"running": "run",
	"watching": "watch",
	"going": "go",
	"doing": "do",
	"having": "have",
	"making": "make",
	"taking": "take",
	"writing": "write",
	"reading": "read",
	"sitting": "sit",
	"swimming": "swim",
	"getting": "get",
	"eating": "eat",
	"seeing": "see",
	"gone": "go",
	"done": "do",
	"seen": "see",
	"taken": "take",
	"written": "write",
}

## 缩写展开表：缩写形式 → 完整形式。normalize() 按词查表，绝不做子串替换。
const CONTRACTIONS: Dictionary = {
	"i'm": "i am",
	"it's": "it is",
	"he's": "he is",
	"she's": "she is",
	"we're": "we are",
	"they're": "they are",
	"don't": "do not",
	"doesn't": "does not",
	"didn't": "did not",
	"isn't": "is not",
	"aren't": "are not",
	"can't": "cannot",
	"won't": "will not",
	"i've": "i have",
	"you're": "you are",
}

## 常见同义词表（对称登记，保证答案词在任意一侧都能展开）。
## 只放宽「同义」，不放宽「拼写」：差一个字母仍然判错。
const SYNONYMS: Dictionary = {
	"kids": "children",
	"children": "kids",
	"sofa": "couch",
	"couch": "sofa",
	"autumn": "fall",
	"fall": "autumn",
	"film": "movie",
	"movie": "film",
	"big": "large",
	"large": "big",
	"small": "little",
	"little": "small",
	"glad": "happy",
	"happy": "glad",
	"fast": "quick",
	"quick": "fast",
	"begin": "start",
	"start": "begin",
	"answer": "reply",
	"reply": "answer",
	"ill": "sick",
	"sick": "ill",
	"shop": "store",
	"store": "shop",
	"taxi": "cab",
	"cab": "taxi",
	"gift": "present",
	"present": "gift",
	"smart": "clever",
	"clever": "smart",
}

## 归一化时需要从末尾剥离的标点。
const TRAILING_PUNCTUATION: String = ".!?,;:"

## 归一化文本：缩写展开 → 小写 → 连字符/残留撇号转空格 → 去末尾标点 → 压缩空格。
static func normalize(text: String) -> String:
	var s: String = text.strip_edges().to_lower()

	# 1) 缩写展开：逐词查表，避免子串替换破坏 it's / he's 之类。
	var words: PackedStringArray = s.split(" ", false)
	var expanded: PackedStringArray = PackedStringArray()
	for w in words:
		var mapped: Variant = CONTRACTIONS.get(w, "")
		if mapped is String and not (mapped as String).is_empty():
			expanded.append(mapped as String)
		else:
			expanded.append(w)
	s = " ".join(expanded)

	# 2) 连字符与残留撇号统一成空格（twenty-one → twenty one），不删除有意义的词。
	s = s.replace("-", " ")
	s = s.replace("'", " ")

	# 3) 去末尾标点、压缩空格。
	while not s.is_empty() and TRAILING_PUNCTUATION.contains(s[s.length() - 1]):
		s = s.substr(0, s.length() - 1).strip_edges()
	while s.contains("  "):
		s = s.replace("  ", " ")
	return s.strip_edges()

## 汇总一道题所有可接受的正确答案：[q.answer] + q.alt_answers，去重、去空、保序。
static func accepted_answers(q: QuestionData) -> Array[String]:
	var out: Array[String] = []
	var primary: String = q.answer
	if not primary.strip_edges().is_empty() and not out.has(primary):
		out.append(primary)
	for a in q.alt_answers:
		var s: String = str(a)
		if s.strip_edges().is_empty() or out.has(s):
			continue
		out.append(s)
	return out

## 多答案比对：answers 里任一答案判对即返回 true。
## 选择题（is_fill == false）时每个答案仍走严格选项文本比对。
## [param strict] 为 true 时填空题只做归一化相等比较（见 is_correct）。
static func is_correct_any(given: String, answers: Array, is_fill: bool,
		strict: bool = false) -> bool:
	for a in answers:
		if is_correct(given, str(a), is_fill, strict):
			return true
	return false

## 比对玩家输入与标准答案。
## [param given] 玩家输入，[param answer] 标准答案，
## [param is_fill] 为 true 时启用填空题的归一化与词形宽容；
## 选择题传 false，按选项文本精确比对（忽略大小写与首尾空白），不做任何放宽。
## [param strict] 为 true 时只做 normalize(given) == normalize(answer) 的归一化相等比较
## （仍容忍大小写、空格、连字符、末尾标点），跳过词序 / 同义词 / 词形三级宽容。
## 背单词模式用它保证「差一个字母就判错」。
static func is_correct(given: String, answer: String, is_fill: bool,
		strict: bool = false) -> bool:
	if not is_fill:
		return given.strip_edges().to_lower() == answer.strip_edges().to_lower()

	var a: String = normalize(given)
	var b: String = normalize(answer)
	if a.is_empty() or b.is_empty():
		return false
	if a == b:
		return true
	if strict:
		return false

	var input_words: PackedStringArray = a.split(" ", false)
	var answer_words: PackedStringArray = b.split(" ", false)

	# 规则 2：双方都是多词，词集合相同（忽略顺序）。
	if input_words.size() > 1 and answer_words.size() > 1 and _same_word_set(input_words, answer_words):
		return true
	# 规则 3：答案作为整词短语出现在玩家输入中（如 "since 2010"）。
	# 多词答案：直接按短语包含判定。
	# 单词答案：**仅允许「答案词 + 数字」的组合**（如 since + 2010、at + 5），
	#   否则 "This is it" 会被判对 "is"，宽松到失去判别意义。
	if answer_words.size() > 1:
		if _contains_phrase(a, b):
			return true
	elif input_words.size() > 1 and _is_answer_plus_numbers(input_words, answer_words):
		return true
	# 规则 4：词形 + 同义词宽容。
	return _all_words_match(input_words, answer_words)

## 单词答案的宽松判定：输入 = 答案词 + 若干纯数字词（如 ["since","2010"] 对 ["since"]）。
## 这样玩家把题面里的年份一起填进来也能算对，但填入无关单词仍然判错。
static func _is_answer_plus_numbers(input_words: PackedStringArray, answer_words: PackedStringArray) -> bool:
	if answer_words.size() != 1:
		return false
	if not input_words.has(answer_words[0]):
		return false
	var numeric: int = 0
	for w in input_words:
		if w == answer_words[0]:
			continue
		if w.is_valid_int():
			numeric += 1
		else:
			return false
	return numeric > 0

## 两个词序列的词集合是否相同（忽略顺序）。
static func _same_word_set(a: PackedStringArray, b: PackedStringArray) -> bool:
	if a.size() != b.size():
		return false
	var sa: Array[String] = []
	var sb: Array[String] = []
	for w in a:
		sa.append(w)
	for w in b:
		sb.append(w)
	sa.sort()
	sb.sort()
	return sa == sb

## 判断 [param needle] 是否作为整词短语出现在 [param haystack] 中。
static func _contains_phrase(haystack: String, needle: String) -> bool:
	if needle.is_empty():
		return false
	var hw: PackedStringArray = haystack.split(" ", false)
	var nw: PackedStringArray = needle.split(" ", false)
	if nw.size() > hw.size():
		return false
	for start in range(hw.size() - nw.size() + 1):
		var matched: bool = true
		for k in range(nw.size()):
			if hw[start + k] != nw[k]:
				matched = false
				break
		if matched:
			return true
	return false

## 词形 + 同义词宽容（双向校验）：
##   1. 输入的每个词都必须在「答案词 ∪ 词形展开 ∪ 同义词」内；
##   2. 答案的每个词都必须被输入覆盖（允许用原形/同义词替换）。
## 第 2 条防止「答案 at the moment，只填 the 也判对」。
## 不做编辑距离，拼写差一个字母仍判错。
static func _all_words_match(input_words: PackedStringArray, answer_words: PackedStringArray) -> bool:
	if input_words.is_empty() or answer_words.is_empty():
		return false
	var allowed: Array[String] = []
	for w in answer_words:
		if not allowed.has(w):
			allowed.append(w)
		var base: Variant = WORD_FORMS.get(w, "")
		if base is String and not (base as String).is_empty() and not allowed.has(base as String):
			allowed.append(base as String)
		var syn: Variant = SYNONYMS.get(w, "")
		if syn is String and not (syn as String).is_empty() and not allowed.has(syn as String):
			allowed.append(syn as String)
	for w in input_words:
		if not allowed.has(w):
			return false
	for w in answer_words:
		if not _word_covered(w, input_words):
			return false
	return true

## 答案词 [param w] 是否被输入覆盖：输入中存在原词、词形展开或同义词。
static func _word_covered(w: String, input_words: PackedStringArray) -> bool:
	if input_words.has(w):
		return true
	var base: Variant = WORD_FORMS.get(w, "")
	if base is String and not (base as String).is_empty() and input_words.has(base as String):
		return true
	var syn: Variant = SYNONYMS.get(w, "")
	if syn is String and not (syn as String).is_empty() and input_words.has(syn as String):
		return true
	return false
