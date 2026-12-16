class_name WordPack
extends RefCounted

## 词包教学提示内容库：每类词包对应一张速查表，答题时展示给玩家复习。
## 纯静态数据，不依赖任何游戏状态。
##
## 与 ItemData 的关系：
##   ItemData.CATALOG 定义有哪些道具（id / 名称 / 图标 / 价格 / 效果枚举）；
##   本文件的 PACKS 定义「单词包 → 包含哪些类型的道具、各多少件」（数据层归属）；
##   SHEETS 定义每个道具「答题时展开什么内容」（标题 + 要点列表）。
##   运行时（GameManager.use_item）按 info["effect"] 分派效果，并按
##   info["id"] 调用 sheet(info["id"]) 取速查表内容。
##
## 要点编写原则：3~5 条，每条一行，中英混排，结论先行 + 英文例证，
## 只写最容易在选择题里失分的地方；宁可少写一条，也不要写错一条。

## ── 单词包目录 ───────────────────────────────────────────────────────
## 「单词包」是道具的上层归属：每个单词包按英语学习主题收拢若干种**不同类型**
## 的道具（道具本体见 ItemData.CATALOG），并给出该类型的数量。
## 归属关系只写在这里（数据层），UI 通过下面的查询方法读取，禁止在界面里硬编码。
##
## "items" 的 key = ItemData.CATALOG 的 id，value = 该类型在包内的数量（件）。
## 约束：所有 ItemData 道具至少归属一个单词包，避免出现「详情里有、背包拿不到」；
## 各包的 items 组合与数量刻意保持差异，详情页数字不会千篇一律。
const PACKS: Array[Dictionary] = [
	{
		"id": "word_basics",
		"name": "基础词法包",
		"glyph": "Aa",
		"color": Color(0.45, 0.72, 1.0),
		"desc": "打底必备：介词、冠词、代词与名词的基础用法速查",
		"items": {"prep_pack": 2, "det_pack": 2, "pron_pack": 1, "noun_pack": 1},
	},
	{
		"id": "word_action",
		"name": "动作时态包",
		"glyph": "Vt",
		"color": Color(0.95, 0.55, 0.25),
		"desc": "动词与时间轴：动词形式、时态构成与副词位置",
		"items": {"verb_pack": 2, "tense_pack": 2, "adv_pack": 1},
	},
	{
		"id": "word_describe",
		"name": "修饰描述包",
		"glyph": "adj",
		"color": Color(0.85, 0.45, 0.85),
		"desc": "把话说具体：形容词比较、名词可数性与连词衔接",
		"items": {"adj_pack": 2, "adv_pack": 2, "noun_pack": 2, "conj_pack": 1},
	},
	{
		"id": "word_build",
		"name": "构词进阶包",
		"glyph": "√",
		"color": Color(0.55, 0.90, 0.70),
		"desc": "拆词认义：以词根词缀为主，混搭高频语法速查",
		"items": {"root_pack": 2, "prep_pack": 2, "verb_pack": 2, "tense_pack": 1, "conj_pack": 1},
	},
]

## 全部单词包（顺序即界面展示顺序）。
static func packs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in PACKS:
		out.append(p)
	return out

## 按 id 取单词包定义；找不到返回空字典。
static func pack_by_id(pack_id: String) -> Dictionary:
	for p in PACKS:
		if str(p["id"]) == pack_id:
			return p
	return {}

## 某单词包包含的道具 id 列表。顺序以 ItemData.CATALOG 为准（与商城一致），
## 且只返回确实存在于道具目录里的 id —— 数据写错时不会把幽灵道具带到 UI。
static func pack_item_ids(pack_id: String) -> Array[String]:
	var pack := pack_by_id(pack_id)
	var out: Array[String] = []
	if pack.is_empty():
		return out
	var items: Dictionary = pack.get("items", {})
	for item_id in ItemData.ids():
		if items.has(item_id):
			out.append(item_id)
	return out

## 某单词包的道具构成（供详情弹窗逐行展示）：
## [{"id", "name", "glyph", "color", "desc", "count"}]，顺序同 pack_item_ids。
static func pack_item_rows(pack_id: String) -> Array[Dictionary]:
	var pack := pack_by_id(pack_id)
	var rows: Array[Dictionary] = []
	if pack.is_empty():
		return rows
	var items: Dictionary = pack.get("items", {})
	for item_id in pack_item_ids(pack_id):
		var info := ItemData.by_id(item_id)
		rows.append({
			"id": item_id,
			"name": str(info.get("name", item_id)),
			"glyph": str(info.get("glyph", "?")),
			"color": info.get("color", Color.WHITE),
			"desc": str(info.get("desc", "")),
			"count": int(items[item_id]),
		})
	return rows

## 某单词包的道具总件数（详情页「合计 N 件」）。
static func pack_item_total(pack_id: String) -> int:
	var total: int = 0
	for row in pack_item_rows(pack_id):
		total += int(row["count"])
	return total

## 某单词包的道具种类数（详情页「包含 N 种道具」）。
static func pack_item_kind_count(pack_id: String) -> int:
	return pack_item_rows(pack_id).size()

## 从某单词包里按数量权重抽一件道具 id；包无效时回退到全目录随机。
## 数量即权重：件数多的类型更容易掉落，与详情页展示的构成一致。
static func roll_item(pack_id: String) -> String:
	var pool: Array[String] = []
	for row in pack_item_rows(pack_id):
		var n: int = maxi(1, int(row["count"]))
		for _i in n:
			pool.append(str(row["id"]))
	if pool.is_empty():
		return ItemData.random_id()
	return pool[randi() % pool.size()]

## 全部速查表内容。key = 词包 id（与 ItemData.CATALOG 的 id 完全一致）。
const SHEETS: Dictionary = {
	"prep_pack": {
		"title": "介词用法速查",
		"points": [
			"in 表范围内部/时间区间，on 表表面接触或具体日期，at 表精确时间点/具体地点：in the box、on the wall、at 7 o'clock",
			"常见搭配：look at 看、listen to 听、wait for 等——这里的 to / for 是介词，后面接名词或代词",
			"方位介词：under 在…下面、behind 在…后面、between…and…在两者之间、next to 在…旁边、in front of 在…前面",
			"时间介词：in + 年/月/季节，on + 具体某天，at + 钟点；since + 起点，for + 时间段",
			"易混搭配：arrive in 大地方、arrive at 小地方；live in 城市、live at 具体地址",
		],
	},
	"verb_pack": {
		"title": "动词时态与搭配速查",
		"points": [
			"第三人称单数一般现在时动词加 -s：go→goes、have→has；以 s/x/ch/sh/o 结尾加 -es：watch→watches",
			"过去式规则加 -ed：辅音字母 + y 结尾变 y 为 i 再加 -ed（study→studied）；以 e 结尾只加 d（live→lived）",
			"不规则动词表：go→went、eat→ate、see→saw、take→took、buy→bought、write→wrote",
			"常见搭配：make friends 交朋友、do homework 做作业、take a bus 乘公交、have breakfast 吃早饭、ride a bike 骑自行车",
			"have/has + 过去分词构成完成时（have seen、has gone）；情态动词后接动词原形（can swim、must do）",
		],
	},
	"noun_pack": {
		"title": "名词单复数与可数性速查",
		"points": [
			"可数名词复数一般加 -s；以 s/x/ch/sh 结尾加 -es：box→boxes；辅音字母 + y 结尾变 y 为 i 加 -es：city→cities",
			"不规则复数：child→children、foot→feet、tooth→teeth、mouse→mice、person→people、man→men",
			"不可数名词没有复数形式：information、advice、furniture、homework、equipment、luggage",
			"不可数名词用 much 不用 many；可数名词复数用 many 不用 much",
			"计量不可数名词要借助量词：a piece of advice 一条建议、two pieces of information 两条信息",
		],
	},
	"adj_pack": {
		"title": "形容词比较级速查",
		"points": [
			"单音节词直接加 -er/-est：tall→taller→tallest；重读闭音节双写末尾辅音：big→bigger→biggest",
			"双音节以 y 结尾变 y 为 i 加 -er：easy→easier；多音节用 more/most：beautiful→more beautiful→most beautiful",
			"不规则比较级：good/well→better→best、bad→worse→worst、many/much→more→most、little→less→least",
			"as + 形容词原级 + as 表「和…一样」；than 用于两者比较：as tall as、taller than",
			"最高级前加 the，比较级前不加 the：the tallest boy in our class",
		],
	},
	"pron_pack": {
		"title": "人称与物主代词对照",
		"points": [
			"主格（作主语）：I, you, he, she, it, we, they；宾格（作宾语）：me, you, him, her, it, us, them",
			"物主形容词后面必须跟名词：my, your, his, her, its, our, their（my book）",
			"物主代词后面不跟名词（相当于「名词 + mine」）：mine, yours, his, hers, ours, theirs（the book is mine）",
			"it 用于无生命事物，he/she 用于有生命的人：The book is new. It is on the desk.",
			"易错点：its 是物主形容词，it's 是 it is；your 是物主形容词，you're 是 you are",
		],
	},
	"adv_pack": {
		"title": "副词构成与位置速查",
		"points": [
			"多数形容词加 -ly 变副词：quick→quickly、careful→carefully；但 true→truly 要去 e、happy→happily 要变 y 为 i，good 的副词是 well",
			"副词修饰动词（He runs quickly.）、修饰形容词时放在形容词之前（very good）、修饰整句（Luckily, we won.）",
			"频度副词顺序：always > usually > often > sometimes > never；位于实义动词之前、be 动词之后：He often reads. / He is often late.",
			"修饰形容词用副词（very beautiful），修饰名词用形容词（a beautiful girl）",
			"易混词：hard 努力地 / hardly 几乎不；late 迟的、晚的 / lately 最近",
		],
	},
	"tense_pack": {
		"title": "常用时态构成速查",
		"points": [
			"一般现在时：主语 + 动词原形（第三人称单数加 -s）；标志词 always, usually, every day",
			"一般过去时：动词过去式（-ed 或不规则形式）；标志词 yesterday, last week, ... ago",
			"一般将来时：will + 动词原形 或 be going to + 动词原形；标志词 tomorrow, next week",
			"现在进行时：am/is/are + 动词-ing；标志词 now, Look!, Listen!",
			"现在完成时：have/has + 过去分词；常见搭配 for + 时间段（for three years）、since + 起点（since 2020）",
		],
	},
	"conj_pack": {
		"title": "连词分类与用法速查",
		"points": [
			"并列连词：and（和）、but（但是）、or（或者）；both…and…、either…or… 必须成对使用",
			"因果：because 引出原因、so 引出结果，一句话里不能 because 和 so 同时用",
			"转折：although/though（虽然）、but；although 已经引导从句，就不能再用 but",
			"条件：if（如果）、unless（= if not）；目的用 so that（以便）",
			"so…that 表结果（太…以至于），because 表原因：He was so tired that he slept at once.",
		],
	},
	"det_pack": {
		"title": "冠词 a / an / the 用法速查",
		"points": [
			"a 用在辅音音素前、an 用在元音音素前——看读音不看字母：an hour（h 不发音）、a university（读 /juː/）",
			"the 用于特指、再次提及和独一无二的事物：the book I bought、the sun、the first",
			"零冠词（不加 a/an/the）：复数泛指（students）、不可数泛指（water）、三餐（breakfast）、球类运动（play football）、by bus / go home / in bed",
			"序数词、最高级前加 the：the first day、the best player；乐器前加 the（play the piano），学科不加（study math）",
		],
	},
	"root_pack": {
		"title": "词根词缀构词速查",
		"points": [
			"否定前缀：un-（unhappy 不开心的）、in-/im-（incorrect 不正确的、impossible 不可能的）",
			"dis- 表分离/相反（disagree 不同意、disappear 消失）、re- 表重复（rewrite 重写、review 复习）、pre- 表预先（predict 预测、preview 预览）",
			"表示人的后缀 -er/-or/-ist/-man：teacher 教师、doctor 医生、artist 艺术家、policeman 警察",
			"名词后缀 -tion/-ment/-ness/-ity：action 行动、movement 运动、happiness 幸福、ability 能力",
			"形容词后缀 -ful/-less/-ous：careful 仔细的、careless 粗心的、dangerous 危险的",
		],
	},
}

## 某个词包 id 对应的速查表内容（标题 + 要点列表）。找不到时返回空字典。
## 返回 {"title": String, "points": Array[String]}；points 为新建副本，调用方可安全修改。
static func sheet(pack_id: String) -> Dictionary:
	var entry: Dictionary = SHEETS.get(pack_id, {})
	if entry.is_empty():
		return {}
	var points: Array[String] = []
	for p in entry.get("points", []):
		points.append(str(p))
	return {"title": str(entry.get("title", "")), "points": points}
