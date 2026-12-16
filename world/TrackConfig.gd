class_name TrackConfig
extends RefCounted

## 跑道几何与车道数量的唯一数据源（Player 与 TrackGenerator 共用）。
## 想改跑道宽度/条数，只需改这里的常量，无需动其它脚本。
## 增加 LANE_COUNT 即可获得更多跑道；所有车道 x 坐标、跑道总宽、分道线、护栏都会自动推导。

const LANE_COUNT: int = 5          # 跑道条数（原 3 条，现改为 5 条）
const LANE_SPACING: float = 4.0    # 相邻两条跑道中心线间距
const SEG_LEN: float = 20.0        # 单段跑道长度
const TRACK_WIDTH: float = LANE_COUNT * LANE_SPACING   # 跑道总宽（含两侧护栏）
const AHEAD: float = 160.0         # 玩家前方预生成距离
const BEHIND: float = 40.0         # 玩家身后回收距离
## 跑道顶面基准高度（米）：平地地面顶面 y=0.5，玩家胶囊半高 0.7 → 站立原点 y=1.2。
const FLOOR_SURFACE_Y: float = 0.5
## 出生安全区半径（米）：世界坐标 |z| < SAFE_ZONE 的范围内不生成任何障碍/宝箱/闸门。
## 玩家出生于 z=0，先留一段空跑道让玩家熟悉操作，避免「一出生就卡在护栏上」。
##
## 取值 45 的原因：段心位于 z = 0, -20, -40, -60 …（SEG_LEN=20 的整数倍），
## 45 能覆盖前 3 段（z=0/-20/-40），使首个障碍稳定出现在 z=-60；
## 同时留出足够余量 —— 旋转横扫障碍的臂长为 TRACK_WIDTH/2-0.5=9.5 米，
## 若安全区只取 30，z=-40 段的旋转臂会扫到 z=-30.49，仅比边界小 0.49 米，存在侵入风险。
const SAFE_ZONE: float = 45.0

## 断裂地形（断桥）的缺口宽度（米）：玩家必须跳过去，掉下去即游戏结束。
## 上限受跳跃能力约束：最慢地图速度 16 m/s，跳跃时长约 0.77s，最大跳距约 12.3m，
## 这里取 6.0m 留出充足反应余量。
const GAP_WIDTH: float = 6.0
## 掉落到此高度以下判定为坠落身亡（跑道顶面 y=0.5，玩家原点站立时约 y=1.2）。
const FALL_DEATH_Y: float = -12.0

## 台阶（可站立的平台）尺寸：宽度略小于车道间距（4.0），玩家仍需换道配合；
## 深度 2.0 米（与障碍物深度相当），高度 0.8~1.2 米。
## 高度上限受跳跃能力约束：玩家最大跳跃高度 = JUMP_VELOCITY²/(2*GRAVITY)
## = 10²/(2*26) ≈ 1.92 米，因此台阶必须 < 1.6 米（留 0.3 米以上余量）。
const STEP_WIDTH: float = 3.2
const STEP_DEPTH: float = 2.0
const STEP_HEIGHT_MIN: float = 0.8
const STEP_HEIGHT_MAX: float = 1.2

## ============================================================
## 弯道参数（地形多变 · 水平曲率）
## ============================================================
## 每段跑道最大转向角（弧度）。实际单段转向角 = MAX_TURN_PER_SEG × curve_intensity。
## 0.12 rad ≈ 6.9°，连续多段形成平缓弧线而非硬折角。
## 半径下限：R_min = SEG_LEN / (2 × sin(turn/2)) ≈ 20 / 0.12 ≈ 167 米，
## 弯道内仍能看清并躲开障碍（远大于跑道宽 20 米）。
const MAX_TURN_PER_SEG: float = 0.12
## 一次拐弯最少 / 最多持续段数：保证弧线连贯，不出现「扭一下就回正」的抖动。
const CURVE_MIN_SEGS: int = 3
const CURVE_MAX_SEGS: int = 8
## 两次拐弯之间的最短直线段数：给玩家反应时间，也避免连续 S 弯眩晕。
const STRAIGHT_MIN_SEGS: int = 4
const STRAIGHT_MAX_SEGS: int = 9

## ============================================================
## 垂直分层参数（地形多变 · 高度变化）
## ============================================================
## 跳跃能力（Player.gd 三段式曲线，60fps 实测）：
##   JUMP_VELOCITY=12.6 / 上升重力 35 / 下落重力 52 / 顶点滞空区(<1.6m/s 时重力×0.5)，
##   实测 apex ≈ 2.45m（玩家原点抬升量 = 胶囊底面抬升量），滞空 0.77s、跳距 ≈12.3m。
## 因此所有「需要跳上去」的地形顶面必须 < 2.45m：
##   · 大平台        1.20m → 余量 1.25m
##   · 楼梯最高一级  1.80m → 余量 0.65m
##   · 红色高栏      3.00m → 跳不过去（差 0.55m，只能换道）
## 抬升段高度（米）：整段跑道抬高后两端用斜坡连接，靠斜坡跑上去而非跳跃。
const ELEVATE_HEIGHT: float = 3.0
## 斜坡坡度角 = atan(ELEVATE_HEIGHT / SEG_LEN) ≈ 8.5°，远低于 floor_max_angle(45°)，
## 配合 floor_snap_length=1.0 与台阶辅助（接缝唇部≤0.6m 自动跨上）可自然跑上。
## 台阶踏步：每级高 0.30m（≤台阶辅助上限 0.6m，可直接跑上去）、深 2.0m，
## STAIR_COUNT 级总高 = 6 × 0.30 = 1.80m，低于跳跃顶点 2.30m，也可跳上。
const STAIR_TREAD: float = 2.0
const STAIR_RISE: float = 0.30
const STAIR_COUNT: int = 6
## 大平台（可跳上去站立的大方块）高度：顶面 = 地面 + 1.2m，
## 跳跃底面顶点 2.30m，余量 1.10m，可轻松跳上。
const PLATFORM_WIDTH: float = 5.0
const PLATFORM_DEPTH: float = 6.0
const PLATFORM_HEIGHT: float = 1.2
## 下层跑道落差（米）：从上层掉落到下层跑道的高度差，2.5m 为安全掉落（不致死、不卡缝）。
const DROP_HEIGHT: float = 2.5
## 抬升 / 台阶 / 大平台 / 下降段的基础出现概率（乘 height_intensity 后生效）。
const ELEVATE_CHANCE: float = 0.10
const STAIR_CHANCE: float = 0.10
const PLATFORM_CHANCE: float = 0.12
const DROP_CHANCE: float = 0.08

## 中间跑道索引（偶数条时取靠中间偏右；5 条→2，3 条→1）。
static func mid_lane() -> int:
	return LANE_COUNT / 2

## 第 index 条跑道（0=最左）中心线的 x 坐标。
static func lane_x(index: int) -> float:
	return (index - (LANE_COUNT - 1) / 2.0) * LANE_SPACING
