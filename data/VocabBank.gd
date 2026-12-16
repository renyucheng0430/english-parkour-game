class_name VocabBank
extends RefCounted

## 背单词模式词表：人教版（新版）小学英语 六年级上册。
## 与 hh-online/apps/pk/src/vocab/g6a.js 保持完全一致（单元划分、词条顺序、中英释义），
## 便于网页版与 Godot 版的背单词模式使用同一套词表。
##
## 数据结构：UNITS 按课文单元分组，每单元 words 为 [英文, 中文] 二元组（词组一并收录）。
## 本文件只提供只读查询与牌组构建，不涉及计分与持久化。

const TEXTBOOK := "人教版（新版）英语 六年级上册"
const GRADE := 6
const TERM := "上册"

const UNITS: Array[Dictionary] = [
	{
		"unit": 1,
		"title": "How can I get there?",
		"cn": "问路与场所",
		"words": [
			["science museum", "科学博物馆"],
			["post office", "邮局"],
			["bookstore", "书店"],
			["cinema", "电影院"],
			["hospital", "医院"],
			["crossing", "十字路口"],
			["turn", "转弯"],
			["left", "左；向左"],
			["right", "右；向右"],
			["straight", "笔直地"],
			["street", "街道"],
			["restaurant", "餐馆"],
			["pizza", "比萨饼"],
			["Italian", "意大利的"],
			["interesting", "有趣的"],
			["ask", "问"],
			["sir", "先生"],
			["get", "到达"],
			["follow", "跟随"],
			["near", "在……附近"],
			["far", "远的"],
			["north", "北"],
		],
	},
	{
		"unit": 2,
		"title": "Ways to go to school",
		"cn": "交通方式与规则",
		"words": [
			["on foot", "步行"],
			["by", "乘；坐（交通工具）"],
			["bus", "公共汽车"],
			["plane", "飞机"],
			["taxi", "出租车"],
			["ship", "轮船"],
			["subway", "地铁"],
			["train", "火车"],
			["bike", "自行车"],
			["slow down", "慢下来"],
			["stop", "停"],
			["wait", "等待"],
			["must", "必须"],
			["know", "知道"],
			["mean", "意思是"],
			["driver", "司机"],
			["fast", "快的"],
			["traffic", "交通"],
			["traffic light", "交通灯"],
			["traffic rule", "交通规则"],
			["sled", "雪橇"],
			["ferry", "渡船"],
		],
	},
	{
		"unit": 3,
		"title": "My weekend plan",
		"cn": "周末计划",
		"words": [
			["visit", "拜访；参观"],
			["film", "电影"],
			["see a film", "看电影"],
			["trip", "旅行"],
			["take a trip", "去旅行"],
			["supermarket", "超市"],
			["evening", "晚上"],
			["tonight", "今晚"],
			["tomorrow", "明天"],
			["next week", "下周"],
			["dictionary", "词典"],
			["comic book", "漫画书"],
			["post card", "明信片"],
			["word book", "单词书"],
			["lesson", "课"],
			["space travel", "太空旅行"],
			["half price", "半价"],
			["together", "一起"],
			["need", "需要"],
			["plan", "计划"],
			["buy", "买"],
			["shopping", "购物"],
		],
	},
	{
		"unit": 4,
		"title": "I have a pen pal",
		"cn": "爱好与笔友",
		"words": [
			["hobby", "爱好"],
			["pen pal", "笔友"],
			["ride a bike", "骑自行车"],
			["dive", "跳水；潜水"],
			["play the violin", "拉小提琴"],
			["make kites", "做风筝"],
			["collect stamps", "集邮"],
			["live", "居住"],
			["teach", "教"],
			["study", "学习"],
			["dancing", "跳舞"],
			["singing", "唱歌"],
			["reading stories", "读故事"],
			["playing football", "踢足球"],
			["doing kung fu", "练功夫"],
			["swimming", "游泳"],
			["climb mountains", "爬山"],
			["jigsaw puzzle", "拼图"],
			["club", "俱乐部"],
			["story", "故事"],
			["drawing", "画画"],
			["doesn't", "不做（does not 的缩写）"],
		],
	},
	{
		"unit": 5,
		"title": "What does he do?",
		"cn": "职业",
		"words": [
			["factory", "工厂"],
			["factory worker", "工厂工人"],
			["postman", "邮递员"],
			["businessman", "商人"],
			["police officer", "警察"],
			["fisherman", "渔民"],
			["scientist", "科学家"],
			["pilot", "飞行员"],
			["coach", "教练"],
			["head teacher", "校长"],
			["university", "大学"],
			["country", "国家"],
			["work", "工作"],
			["hard-working", "工作努力的"],
			["sea", "大海"],
			["stay", "停留"],
			["healthy", "健康的"],
			["use", "使用"],
			["type", "打字"],
			["quickly", "快速地"],
			["secretary", "秘书"],
			["dream", "梦想"],
			["job", "工作；职业"],
		],
	},
	{
		"unit": 6,
		"title": "How do you feel?",
		"cn": "情绪与建议",
		"words": [
			["angry", "生气的"],
			["afraid", "害怕的"],
			["sad", "难过的"],
			["worried", "担心的"],
			["happy", "高兴的"],
			["wear", "穿"],
			["see a doctor", "看医生"],
			["take a deep breath", "深呼吸"],
			["count to ten", "数到十"],
			["chase", "追逐"],
			["mouse", "老鼠"],
			["hurt", "受伤；疼痛"],
			["ill", "生病的"],
			["deep", "深的"],
			["breath", "呼吸"],
			["again", "再一次"],
			["feel", "感觉"],
			["should", "应该"],
			["wrong", "错误的"],
			["tired", "疲劳的"],
			["excited", "兴奋的"],
			["pass", "传递"],
			["goal", "球门；进球"],
			["team", "队"],
		],
	},
]

## 全部单元原始数据（只读；顺序即课文顺序）。
static func units() -> Array[Dictionary]:
	return UNITS

## 词表元信息：教材名 + 总词数 + 各单元词数（供设置页筛选与统计）。
static func metadata() -> Dictionary:
	var rows: Array[Dictionary] = []
	for u in UNITS:
		rows.append({
			"unit": int(u["unit"]),
			"title": str(u["title"]),
			"cn": str(u["cn"]),
			"count": (u["words"] as Array).size(),
		})
	return {
		"textbook": TEXTBOOK,
		"grade": GRADE,
		"term": TERM,
		"total": total(),
		"units": rows,
	}

## 词表总词数。
static func total() -> int:
	var n: int = 0
	for u in UNITS:
		n += (u["words"] as Array).size()
	return n

## 取出某单元（unit_no 为 0 表示全部单元）的全部词条。
## 词条字段：en 英文、zh 中文、unit 单元号、unit_title 英文单元名、unit_cn 中文单元名。
static func words_of_unit(unit_no: int = 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for u in UNITS:
		if unit_no != 0 and int(u["unit"]) != unit_no:
			continue
		for pair in (u["words"] as Array):
			var p: Array = pair
			out.append({
				"en": str(p[0]),
				"zh": str(p[1]),
				"unit": int(u["unit"]),
				"unit_title": str(u["title"]),
				"unit_cn": str(u["cn"]),
			})
	return out

## 构建一轮牌组。
## [param unit_no] 单元号，0 = 全部单元；[param order] "seq" 按课文顺序 / "random" 随机；
## [param limit] 本轮词数，<= 0 表示该单元全部。
static func build_deck(unit_no: int, order: String, limit: int) -> Array[Dictionary]:
	var deck: Array[Dictionary] = words_of_unit(unit_no)
	if order == "random":
		deck.shuffle()
	if limit > 0 and limit < deck.size():
		deck.resize(limit)
	return deck
