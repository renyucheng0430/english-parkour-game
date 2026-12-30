## 注意：Godot 4.7 禁止 class_name 与 autoload 单例同名（会报
## “Class hides an autoload singleton”），因此本脚本不声明 class_name；
## 公开 API 通过 project.godot 注册的 Quality 单例调用。
extends Node

## 画质档位单例：只负责「档位状态 + 持久化 + 下发」。
##
## 为什么单独做一个单例：
##   * 装饰密度 / 远景层数 / 粒子数量 / 物理扫掠精度分散在 DecorConfig、BackgroundBuilder、
##     TrackDecorator 与 Player 里，档位必须是一处状态、多处在读；
##   * 低端设备（集显笔记本、老安卓、低配一体机）只需要一个开关，不应该改代码重新导出。
##
## 数值换算不放在这里：全部集中在 world/DecorConfig.gd 的按档位访问器
## （density() / bg_quality() / particle_count() …），本单例只写 `DecorConfig.render_tier`。
## 这样 DecorConfig 不反向依赖 autoload，单独跑工具脚本也不会出事。
##
## 玩法一致性：**任何档位都不改玩法数值** —— 跑道宽度、车道数、障碍间距、跳跃曲线、
## 闸门节奏、题库抽题全部与档位无关，只有纯视觉密度与物理扫掠条数随档位变化。

## 设置持久化路径（user:// 跨会话保存，与 best_score.cfg / study_progress.cfg 同风格）。
const SAVE_PATH := "user://settings.cfg"
## 存档里的节名与键名。
const SECTION := "video"
const KEY_QUALITY := "quality"
## 档位名称（下标 = 档位号，用于 HUD 显示）。
## 用无类型 Array + String() 转换：字面量数组赋给 Array[String] 在不同引擎小版本上的
## 兼容性不稳，这里刻意做成最保守的写法。
const TIER_NAMES: Array = ["低", "中", "高"]

## 当前档位：默认高档（与改动前完全一致，老玩家升级后不会突然变糊）。
var tier: int = DecorConfig.TIER_HIGH

func _ready() -> void:
	load_settings()
	_apply()

## 从 user:// 读取档位；文件缺失或字段异常时保持默认高档。
func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	var raw: Variant = cfg.get_value(SECTION, KEY_QUALITY, DecorConfig.TIER_HIGH)
	if raw is int or raw is float:
		tier = clampi(int(raw), DecorConfig.TIER_LOW, DecorConfig.TIER_HIGH)

## 写盘；失败静默忽略（不 push_error，不影响游戏流程）。
func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, KEY_QUALITY, tier)
	cfg.save(SAVE_PATH)

## 设置档位：裁剪到合法范围、下发给装饰系统、立即写盘。
func set_tier(value: int) -> void:
	tier = clampi(value, DecorConfig.TIER_LOW, DecorConfig.TIER_HIGH)
	_apply()
	save_settings()

## 在高 → 中 → 低 → 高 之间循环（菜单按钮用），返回切换后的档位。
func cycle_tier() -> int:
	set_tier((tier + 1) % (DecorConfig.TIER_HIGH + 1))
	return tier

## 档位中文名（低 / 中 / 高）。
func tier_name() -> String:
	return String(TIER_NAMES[clampi(tier, 0, TIER_NAMES.size() - 1)])

## 菜单 HUD 上的一行说明：显示当前档位 + 该档位关掉了什么。
func tier_hint() -> String:
	match tier:
		DecorConfig.TIER_LOW:
			return "画质：低 · 关粒子/旗帜/贴片，远景最简"
		DecorConfig.TIER_MID:
			return "画质：中 · 粒子减半，远景去可选层"
		_:
			return "画质：高 · 全部装饰全开"

## 物理扫掠条数：高/中档 3 条（左/中/右），低档 2 条（只查左右两侧）。
## 供 characters/Player.gd 的障碍扫掠补偿使用；不影响任何判定阈值。
func sweep_ray_sides() -> int:
	return 2 if tier == DecorConfig.TIER_LOW else 3

## 把档位下发给 decoration/background 系统（它们只读 DecorConfig.render_tier）。
func _apply() -> void:
	DecorConfig.render_tier = tier
