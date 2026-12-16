## 注意：Godot 4.7 禁止 class_name 与 autoload 单例同名（会报
## “Class hides an autoload singleton”），因此本脚本不声明 class_name；
## 公开 API 通过 project.godot 注册的 StudyTracker 单例调用。
extends Node

## 学习进度追踪：全局累计 / 本局 session / 错题明细。
## 数据持久化在 user://study_progress.cfg（ConfigFile），写盘失败静默忽略。
## 复习模式只在进程内有效，不写盘。

const SAVE_PATH := "user://study_progress.cfg"
## 题干未标注 topic 时归入的知识点名称。
const UNCLASSIFIED := "未分类"

var _global_answered: int = 0
var _global_correct: int = 0
var _wrong_total: int = 0

var _session_answered: int = 0
var _session_correct: int = 0
## topic(String) -> {"answered": int, "correct": int}
var _session_by_topic: Dictionary = {}
## unit(int) -> {"answered": int, "correct": int}
var _session_by_unit: Dictionary = {}

## key(题干 + 换行 + 答案) -> 题目明细与错题统计。
var _questions: Dictionary = {}

var _review_mode: bool = false

func _ready() -> void:
	load_progress()

## 安全读取整数：字段缺失或类型不对时回退默认值，兼容旧档 / 损坏档。
func _cfg_int(cfg: ConfigFile, section: String, key: String, default_value: int) -> int:
	var v: Variant = cfg.get_value(section, key, default_value)
	if v is int or v is float:
		return int(v)
	return default_value

func _dict_int(src: Dictionary, key: String, default_value: int = 0) -> int:
	var v: Variant = src.get(key, default_value)
	if v is int or v is float:
		return int(v)
	return default_value

## 从磁盘载入进度；文件不存在或结构异常时保持全 0。
func load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	_global_answered = _cfg_int(cfg, "progress", "answered", 0)
	_global_correct = _cfg_int(cfg, "progress", "correct", 0)
	_wrong_total = _cfg_int(cfg, "progress", "wrong_total", 0)
	_questions.clear()
	var items: Variant = cfg.get_value("questions", "items", [])
	if items is Array:
		for raw in items:
			if not (raw is Dictionary):
				continue
			var rec: Dictionary = raw
			var key: String = str(rec.get("key", ""))
			if key.is_empty():
				continue
			_questions[key] = {
				"prompt": str(rec.get("prompt", "")),
				"answer": str(rec.get("answer", "")),
				"topic": str(rec.get("topic", "")),
				"unit": _dict_int(rec, "unit"),
				"rarity": str(rec.get("rarity", "common")),
				"level": _dict_int(rec, "level"),
				"type": _dict_int(rec, "type"),
				"last_given": str(rec.get("last_given", "")),
				"wrong": _dict_int(rec, "wrong"),
				"seen": _dict_int(rec, "seen"),
				"last_wrong": _dict_int(rec, "last_wrong"),
			}

## 写盘；失败静默忽略（不 push_error，不影响游戏流程）。
func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "answered", _global_answered)
	cfg.set_value("progress", "correct", _global_correct)
	cfg.set_value("progress", "wrong_total", _wrong_total)
	var items: Array = []
	for key in _questions:
		var rec: Dictionary = (_questions[key] as Dictionary).duplicate()
		rec["key"] = str(key)
		items.append(rec)
	cfg.set_value("questions", "items", items)
	cfg.save(SAVE_PATH)

## 题目稳定键：题干 + 换行 + 答案（与 QuizBank._question_key 一致）。
func question_key(q: QuestionData) -> String:
	return q.prompt + "\n" + q.answer

func _topic_of(q: QuestionData) -> String:
	var t: String = q.topic.strip_edges()
	return t if t != "" else UNCLASSIFIED

## 记录一次答题。given_text 为玩家实际输入（判定已由 QuizUI 完成，这里只做统计）。
func note_answer(question: QuestionData, given_text: String, correct: bool) -> void:
	if question == null:
		return
	var key: String = question_key(question)

	_global_answered += 1
	_session_answered += 1
	if correct:
		_global_correct += 1
		_session_correct += 1
	else:
		_wrong_total += 1

	var rec: Dictionary = _questions.get(key, {})
	if rec.is_empty():
		rec = {
			"prompt": question.prompt,
			"answer": question.answer,
			"topic": question.topic,
			"unit": question.unit,
			"rarity": question.rarity,
			"level": question.level,
			"type": int(question.type),
			"wrong": 0,
			"seen": 0,
			"last_wrong": 0,
		}
	# 元数据以最新一次答题为准（题库更新后旧档也能同步）。
	rec["prompt"] = question.prompt
	rec["answer"] = question.answer
	rec["topic"] = question.topic
	rec["unit"] = question.unit
	rec["rarity"] = question.rarity
	rec["level"] = question.level
	rec["type"] = int(question.type)
	# 判定由 QuizUI 完成；这里只留存最近一次提交的原文，便于错题复盘。
	rec["last_given"] = given_text
	rec["seen"] = _dict_int(rec, "seen") + 1
	if not correct:
		rec["wrong"] = _dict_int(rec, "wrong") + 1
		rec["last_wrong"] = int(Time.get_unix_time_from_system())
	_questions[key] = rec

	var topic: String = _topic_of(question)
	var st: Dictionary = _session_by_topic.get(topic, {"answered": 0, "correct": 0})
	st["answered"] = _dict_int(st, "answered") + 1
	if correct:
		st["correct"] = _dict_int(st, "correct") + 1
	_session_by_topic[topic] = st

	var su: Dictionary = _session_by_unit.get(question.unit, {"answered": 0, "correct": 0})
	su["answered"] = _dict_int(su, "answered") + 1
	if correct:
		su["correct"] = _dict_int(su, "correct") + 1
	_session_by_unit[question.unit] = su

	_save()

## 只清零本局计数；全局累计与错题明细保留。
func reset_session() -> void:
	_session_answered = 0
	_session_correct = 0
	_session_by_topic.clear()
	_session_by_unit.clear()

func _copy_counts(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in src:
		var v: Dictionary = src[k]
		out[k] = {"answered": _dict_int(v, "answered"), "correct": _dict_int(v, "correct")}
	return out

## 本局统计：正确率 + 按知识点 / 单元拆分。
func session_summary() -> Dictionary:
	return {
		"answered": _session_answered,
		"correct": _session_correct,
		"accuracy": float(_session_correct) / float(maxi(_session_answered, 1)),
		"by_topic": _copy_counts(_session_by_topic),
		"by_unit": _copy_counts(_session_by_unit),
	}

## 全局累计统计。
func lifetime_summary() -> Dictionary:
	var distinct_wrong: int = 0
	for key in _questions:
		if _dict_int(_questions[key], "wrong") > 0:
			distinct_wrong += 1
	return {
		"answered": _global_answered,
		"correct": _global_correct,
		"accuracy": float(_global_correct) / float(maxi(_global_answered, 1)),
		"wrong_total": _wrong_total,
		"distinct_wrong": distinct_wrong,
	}

## 薄弱知识点：按错误次数降序，空 topic 归入「未分类」。
func weak_topics(limit: int = 5) -> Array[Dictionary]:
	var agg: Dictionary = {}
	for key in _questions:
		var rec: Dictionary = _questions[key]
		var topic: String = str(rec.get("topic", "")).strip_edges()
		if topic.is_empty():
			topic = UNCLASSIFIED
		var e: Dictionary = agg.get(topic, {"wrong": 0, "answered": 0})
		e["wrong"] = _dict_int(e, "wrong") + _dict_int(rec, "wrong")
		e["answered"] = _dict_int(e, "answered") + _dict_int(rec, "seen")
		agg[topic] = e

	var rows: Array[Dictionary] = []
	for topic in agg:
		var e: Dictionary = agg[topic]
		var answered: int = _dict_int(e, "answered")
		rows.append({
			"topic": str(topic),
			"wrong": _dict_int(e, "wrong"),
			"answered": answered,
			"accuracy": float(answered - _dict_int(e, "wrong")) / float(maxi(answered, 1)),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var wa: int = _dict_int(a, "wrong")
		var wb: int = _dict_int(b, "wrong")
		if wa != wb:
			return wa > wb
		return str(a["topic"]) < str(b["topic"]))
	if limit > 0 and rows.size() > limit:
		rows.resize(limit)
	return rows

## 错题本：按错误次数降序、最近错误时间降序；limit<=0 表示全部。
func wrong_questions(limit: int = 0) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for key in _questions:
		var rec: Dictionary = _questions[key]
		if _dict_int(rec, "wrong") <= 0:
			continue
		rows.append({
			"key": str(key),
			"prompt": str(rec.get("prompt", "")),
			"answer": str(rec.get("answer", "")),
			"topic": str(rec.get("topic", "")),
			"unit": _dict_int(rec, "unit"),
			"rarity": str(rec.get("rarity", "common")),
			"wrong": _dict_int(rec, "wrong"),
			"seen": _dict_int(rec, "seen"),
			"_last_wrong": _dict_int(rec, "last_wrong"),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var wa: int = _dict_int(a, "wrong")
		var wb: int = _dict_int(b, "wrong")
		if wa != wb:
			return wa > wb
		return _dict_int(a, "_last_wrong") > _dict_int(b, "_last_wrong"))
	for row in rows:
		row.erase("_last_wrong")
	if limit > 0 and rows.size() > limit:
		rows.resize(limit)
	return rows

## 清空全部统计与错题明细并写盘。
func clear_all() -> void:
	_global_answered = 0
	_global_correct = 0
	_wrong_total = 0
	reset_session()
	_questions.clear()
	_save()

func is_review_mode() -> bool:
	return _review_mode

func set_review_mode(v: bool) -> void:
	_review_mode = v
