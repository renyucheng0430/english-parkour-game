class_name Hazard
extends Area3D

## 障碍伤害类型统一管理：把「高栏 / 低栏 / 横向滑动 / 上下浮动 / 旋转横扫」等障碍的
## 伤害值与中文名收敛到一处，避免在生成器与命中判定里散落魔法数字。
##
## Hazard 本身仍然只是一个 Area3D（承载碰撞体与外观），额外携带 kind/damage/label 三个属性：
## 生成器用 Hazard.make(kind) 创建它，命中时由 TrackGenerator._on_obstacle_hit 读取伤害值。

## 障碍种类：BARRIER 高栏 / HURDLE 低栏 / SLIDER 横向滑动 / BOUNCER 上下浮动 / ROTOR 旋转横扫。
enum Kind { BARRIER, HURDLE, SLIDER, BOUNCER, ROTOR }

## 各障碍类型的默认伤害值（高栏与旋转障碍较重，其余为 1）。
const DAMAGE: Dictionary = {
	Kind.BARRIER: 2,
	Kind.HURDLE: 1,
	Kind.SLIDER: 1,
	Kind.BOUNCER: 1,
	Kind.ROTOR: 2,
}

## 各障碍类型的中文名称（用于 HUD 提示与受击飘字）。
const LABEL: Dictionary = {
	Kind.BARRIER: "高栏",
	Kind.HURDLE: "低栏",
	Kind.SLIDER: "滑动障碍",
	Kind.BOUNCER: "浮动障碍",
	Kind.ROTOR: "旋转障碍",
}

## 查不到种类时的兜底伤害与兜底名称。
const DEFAULT_DAMAGE: int = 1
const DEFAULT_LABEL: String = "障碍"

## 障碍种类（Inspector 下拉选择）。
@export var kind: Kind = Kind.BARRIER
## 撞上该障碍扣除的生命值。
@export var damage: int = DEFAULT_DAMAGE
## 障碍的中文名称（用于提示文案）。
@export var label: String = DEFAULT_LABEL

## 查询某类障碍的伤害值；未知种类返回默认值 1。
static func damage_of(k: int) -> int:
	return int(DAMAGE.get(k, DEFAULT_DAMAGE))

## 查询某类障碍的中文名；未知种类返回默认名「障碍」。
static func label_of(k: int) -> String:
	return str(LABEL.get(k, DEFAULT_LABEL))

## 把整数种类转换为枚举值；未知种类回退为高栏。
static func kind_of(k: int) -> Kind:
	match k:
		Kind.BARRIER:
			return Kind.BARRIER
		Kind.HURDLE:
			return Kind.HURDLE
		Kind.SLIDER:
			return Kind.SLIDER
		Kind.BOUNCER:
			return Kind.BOUNCER
		Kind.ROTOR:
			return Kind.ROTOR
		_:
			return Kind.BARRIER

## 创建一个已配置好种类/伤害/名称的障碍节点。
## 调用方负责 add_child 以及添加碰撞体与外观。
static func make(k: int) -> Hazard:
	var h := Hazard.new()
	h.kind = kind_of(k)
	h.damage = damage_of(k)
	h.label = label_of(k)
	return h
