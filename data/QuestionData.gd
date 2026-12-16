class_name QuestionData
extends Resource

## 单道题目的结构化数据。由 QuizBank 从 questions.json 解析填充。

enum Type { CHOICE, FILL }

## 题干。
@export var prompt: String = ""

## 题型：CHOICE 选择题 / FILL 填空题。
@export var type: Type = Type.CHOICE

## 选择题选项（FILL 时为空）。
@export var options: Array[String] = []

## 正确答案（选择题为某个选项的文本；填空题为填写内容，大小写不敏感）。
@export var answer: String = ""

## 关联难度/等级标签（common / rare / epic），便于按宝箱等级筛选。
@export var rarity: String = "common"

## 解析说明（可选，答题后可展示）。
@export var explanation: String = ""

## 严格判题：为 true 时填空题只做归一化相等比较（容忍大小写 / 空格 / 连字符 / 末尾标点），
## 不走词序忽略、同义词与词形宽容。默认为 false，现有题库行为保持不变；
## 背单词模式生成的单词题会置为 true —— 写错一个字母就该判错。
@export var strict_answer: bool = false

@export var alt_answers: Array[String] = []   ## 其它可接受的正确答案（填空题多答案）
@export var level: int = 0                    ## CEFR 难度层级 0=A1 / 1=A2 / 2=B1
## 知识点标签（用于错题本薄弱知识点统计；空值归入「未分类」）。
@export var topic: String = ""
## 所属单元编号（用于学习报告按单元拆分）。
@export var unit: int = 0
