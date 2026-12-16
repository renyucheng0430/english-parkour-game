class_name ItemData
extends RefCounted

## 词包目录：定义全部可购买/可获取的「英语词包」道具及其效果。
## 纯数据，无状态，供商城、背包与 GameManager 共用。
##
## 设计理念：整套道具已从「通用游戏增益道具」改造为「英语学习向词包体系」。
## 每个词包对应一个英语语法/词汇类别，使用后为**下一次答题**展开该类别的
## 速查表（内容见 WordPack.sheet），让玩家在跑酷闯关过程中反复复习英语知识，
## 而不是单纯堆数值增益。
##
## 目录顺序即商城展示顺序；ids() 由 CATALOG 自动派生，避免两处维护不同步。
## 价格梯度按「考点覆盖广度 × 出现频率」划分：
##   便宜档 220~240  det_pack / pron_pack / adv_pack / conj_pack（知识面较窄，易掌握）
##   中档   260~300  prep_pack / noun_pack / adj_pack / verb_pack（核心词法高频考点）
##   贵档   340~360  tense_pack / root_pack（时态与构词是最高频失分点）

## 道具效果类型。新增类型必须同时在 CATALOG 中登记并在 GameManager.use_item 中实现。
enum Effect {
	PREP,        ## 介词包：答题时显示介词用法速查表
	VERB,        ## 动词包：显示动词时态与搭配速查表
	NOUN,        ## 名词包：显示名词单复数与可数性速查表
	ADJ,         ## 形容词包：显示比较级与常见搭配速查表
	PRON,        ## 代词包：显示人称与物主代词对照表
	ADV,         ## 副词包：显示副词构成与位置速查表
	TENSE,       ## 时态包：显示常用时态构成表
	CONJ,        ## 连词包：显示连词分类与用法表
	DET,         ## 冠词包：显示 a/an/the 用法对照
	ROOT,        ## 词根包：显示常用词根词缀表
}

const CATALOG: Array[Dictionary] = [
	{
		"id": "prep_pack",
		"name": "介词包",
		"glyph": "in",
		"color": Color(0.45, 0.72, 1.0),
		"desc": "答题时展开介词用法速查表：in/on/at/under 等常用介词的选择要点",
		"price": 260,
		"effect": Effect.PREP,
	},
	{
		"id": "verb_pack",
		"name": "动词包",
		"glyph": "V",
		"color": Color(0.95, 0.55, 0.25),
		"desc": "答题时展开动词速查表：常用时态构成与高频动词搭配",
		"price": 300,
		"effect": Effect.VERB,
	},
	{
		"id": "noun_pack",
		"name": "名词包",
		"glyph": "N",
		"color": Color(0.45, 0.85, 0.55),
		"desc": "答题时展开名词速查表：可数不可数与常见不规则复数",
		"price": 280,
		"effect": Effect.NOUN,
	},
	{
		"id": "adj_pack",
		"name": "形容词包",
		"glyph": "adj",
		"color": Color(0.85, 0.45, 0.85),
		"desc": "答题时展开形容词速查表：比较级最高级与常见搭配",
		"price": 280,
		"effect": Effect.ADJ,
	},
	{
		"id": "pron_pack",
		"name": "代词包",
		"glyph": "pr",
		"color": Color(0.35, 0.85, 0.90),
		"desc": "答题时展开代词速查表：主格宾格物主代词对照",
		"price": 240,
		"effect": Effect.PRON,
	},
	{
		"id": "adv_pack",
		"name": "副词包",
		"glyph": "adv",
		"color": Color(0.95, 0.80, 0.35),
		"desc": "答题时展开副词速查表：-ly 构成与常见频度副词",
		"price": 240,
		"effect": Effect.ADV,
	},
	{
		"id": "tense_pack",
		"name": "时态包",
		"glyph": "T",
		"color": Color(0.55, 0.75, 0.95),
		"desc": "答题时展开时态速查表：一般现在/过去/将来/进行/完成构成",
		"price": 340,
		"effect": Effect.TENSE,
	},
	{
		"id": "conj_pack",
		"name": "连词包",
		"glyph": "c",
		"color": Color(0.70, 0.60, 0.95),
		"desc": "答题时展开连词速查表：并列/转折/因果/条件连词分类",
		"price": 240,
		"effect": Effect.CONJ,
	},
	{
		"id": "det_pack",
		"name": "冠词包",
		"glyph": "the",
		"color": Color(0.95, 0.60, 0.75),
		"desc": "答题时展开冠词速查表：a / an / the 的选用规则",
		"price": 220,
		"effect": Effect.DET,
	},
	{
		"id": "root_pack",
		"name": "词根包",
		"glyph": "√",
		"color": Color(0.55, 0.90, 0.70),
		"desc": "答题时展开词根词缀速查表：常见前缀与后缀构词规律",
		"price": 360,
		"effect": Effect.ROOT,
	},
]

## 按 id 取道具定义；找不到返回空字典。
static func by_id(id: String) -> Dictionary:
	for item in CATALOG:
		if item["id"] == id:
			return item
	return {}

## 返回全部道具 id 列表，顺序与 CATALOG 完全一致（自动派生，杜绝两处不同步）。
static func ids() -> Array[String]:
	var out: Array[String] = []
	for item in CATALOG:
		out.append(str(item["id"]))
	return out

## 从目录中随机取一个道具 id。
static func random_id() -> String:
	var idx: int = randi() % CATALOG.size()
	return str(CATALOG[idx]["id"])
