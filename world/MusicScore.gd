class_name MusicScore
extends RefCounted

## 平台跳跃 BGM《bgm_platform_park.mp3》的「乐谱层」。
##
## 曲目实测（离线分析，见交付说明）：时长 200.45s、约 172.3 BPM、4/4 拍、144 小节，
## 结构为「前奏 8 小节 → 主歌 16 → 预副歌 8 → 副歌 16」×3 段 + 尾声 16，
## 正好 18 个 8 小节乐段；第 48 小节（66.9s）完全抽空、第 96 小节（133.8s）桥段降能量，
## 两个落点把全曲均分成三段。
##
## 赛道换算：48 座平台对应 144 小节 → 每座平台 3 小节（约 4.18 秒）；
## 每 8 座平台（答题闸门所在）= 24 小节 = 3 个乐段，
## 于是 8/16/24/32/40 号闸门天然落在「乐章之门」上，赛道与乐曲同构。
##
## 本类只提供纯数据与纯静态函数：不依赖场景、音频服务或 UI，headless 下可直接调用与自测。

## BGM 文件与实测参数（数值来源：ffprobe + 谱通量自相关 + 8 小节分块 RMS）。
const BGM_PATH: String = "res://assets/audio/bgm_platform_park.mp3"
const BPM: float = 172.3
const BEATS_PER_BAR: int = 4
const BEAT_SEC: float = 60.0 / BPM                    # 0.3483s
const BAR_SEC: float = BEAT_SEC * float(BEATS_PER_BAR) # 1.3933s
const DURATION_SEC: float = 200.45
const TOTAL_BARS: int = 144
const BARS_PER_SECTION: int = 8
const BARS_PER_PLATFORM: float = 3.0
const PLATFORM_COUNT: int = 48

## 18 个乐段的「音乐语言 → 赛道语言」映射表。
## energy：该 8 小节块的归一化响度（0..1，来自实测 RMS，1.0 = 全曲最响的副歌）。
## density：平台装饰疏密（0..1，由 energy 压缩映射：0.30 + 0.70 × (energy-0.5)/0.5）。
## glow：发光强度（0..1），副歌最亮、间奏最暗。
## role：乐段角色，决定平台造型倾向（见 PlatformLevel._platform_shape）。
const SECTIONS: Array = [
	{"name": "前奏·云层醒来", "role": "intro",  "energy": 0.565, "density": 0.39, "glow": 0.35},
	{"name": "主歌 A·跳格",  "role": "verse",  "energy": 0.692, "density": 0.57, "glow": 0.45},
	{"name": "主歌 A'·回声", "role": "verse",  "energy": 0.660, "density": 0.52, "glow": 0.45},
	{"name": "预副歌·蓄力",  "role": "build",  "energy": 0.821, "density": 0.75, "glow": 0.60},
	{"name": "副歌 1·起飞",  "role": "chorus", "energy": 0.963, "density": 0.95, "glow": 0.95},
	{"name": "副歌 1'·盘旋", "role": "chorus", "energy": 0.892, "density": 0.85, "glow": 0.85},
	{"name": "间奏·抽空",    "role": "break",  "energy": 0.485, "density": 0.30, "glow": 0.20},
	{"name": "主歌 B·糖果街", "role": "verse", "energy": 0.714, "density": 0.60, "glow": 0.45},
	{"name": "主歌 B'·星尘", "role": "verse",  "energy": 0.681, "density": 0.55, "glow": 0.50},
	{"name": "预副歌 2·加速", "role": "build", "energy": 0.823, "density": 0.75, "glow": 0.65},
	{"name": "副歌 2·烟花",  "role": "chorus", "energy": 0.985, "density": 0.98, "glow": 1.00},
	{"name": "副歌 2'·心跳", "role": "chorus", "energy": 1.000, "density": 1.00, "glow": 1.00},
	{"name": "桥段·悬停",    "role": "bridge", "energy": 0.654, "density": 0.52, "glow": 0.35},
	{"name": "最终蓄力·上升", "role": "build", "energy": 0.897, "density": 0.86, "glow": 0.70},
	{"name": "副歌 3·星河",  "role": "chorus", "energy": 0.959, "density": 0.94, "glow": 0.90},
	{"name": "副歌 3'·盛放", "role": "chorus", "energy": 0.996, "density": 0.99, "glow": 1.00},
	{"name": "尾声·余音",    "role": "outro",  "energy": 0.777, "density": 0.69, "glow": 0.60},
	{"name": "尾声·收束",    "role": "outro",  "energy": 0.703, "density": 0.58, "glow": 0.45},
]


# ---- 小节 / 乐段查询 ----

static func section_count() -> int:
	return SECTIONS.size()


## 小节 → 乐段下标（0..17，越界自动夹紧）。
static func section_index_at_bar(bar: int) -> int:
	return int(floor(float(clampi(bar, 0, TOTAL_BARS - 1)) / float(BARS_PER_SECTION)))


static func section_index_at_platform(i: int) -> int:
	return section_index_at_bar(platform_bar(i))


static func section_at_bar(bar: int) -> Dictionary:
	return SECTIONS[section_index_at_bar(bar)]


## 平台 i 对应的 BGM 小节（每平台 3 小节）。
static func platform_bar(i: int) -> int:
	var idx: int = clampi(i, 0, PLATFORM_COUNT - 1)
	return int(round(float(idx) * BARS_PER_PLATFORM))


## 平台 i 对应的 BGM 时间（秒），用于说明 / 调试。
static func platform_time(i: int) -> float:
	return clampf(float(platform_bar(i)) * BAR_SEC, 0.0, DURATION_SEC)


static func section_at_platform(i: int) -> Dictionary:
	return section_at_bar(platform_bar(i))


static func role_at_platform(i: int) -> String:
	return String(section_at_platform(i)["role"])


## 该平台是否正好处在「乐章之门」：8 的倍数平台 = 每 24 小节 = 3 个乐段的分界。
static func is_phrase_gate_platform(i: int) -> bool:
	return i > 0 and i % 8 == 0


## 每个乐段起点最接近的平台下标（用于摆放乐句拱门 / 段落光柱）。
static func section_anchor_platforms() -> Array[int]:
	var out: Array[int] = []
	for s in SECTIONS.size():
		var i: int = int(round(float(s * BARS_PER_SECTION) / BARS_PER_PLATFORM))
		out.append(clampi(i, 0, PLATFORM_COUNT - 1))
	return out


# ---- 连续插值（氛围用，避免乐段边界处硬切） ----

static func _blend(key: String, i: int) -> float:
	var f: float = float(platform_bar(i)) / float(BARS_PER_SECTION)
	var i0: int = clampi(int(floor(f)), 0, SECTIONS.size() - 1)
	var i1: int = mini(i0 + 1, SECTIONS.size() - 1)
	var local: float = f - float(i0)
	# 只在本乐段最后 30% 平滑过渡到下一段，中段保持本段性格。
	var w: float = smoothstep(0.70, 1.0, local)
	return lerpf(float(SECTIONS[i0][key]), float(SECTIONS[i1][key]), w)


static func energy_at_platform(i: int) -> float:
	return _blend("energy", i)


static func density_at_platform(i: int) -> float:
	return _blend("density", i)


static func glow_at_platform(i: int) -> float:
	return _blend("glow", i)


## 由玩家沿 -z 的 0..1 进度取乐段能量 / 疏密（音乐导演每帧用）。
static func energy_at_progress(u: float) -> float:
	return energy_at_platform(int(round(clampf(u, 0.0, 1.0) * float(PLATFORM_COUNT - 1))))


static func density_at_progress(u: float) -> float:
	return density_at_platform(int(round(clampf(u, 0.0, 1.0) * float(PLATFORM_COUNT - 1))))


static func section_at_progress(u: float) -> Dictionary:
	var bar: int = int(clampf(u, 0.0, 1.0) * float(TOTAL_BARS - 1))
	return section_at_bar(bar)


# ---- 节拍 ----

## 0..1 的拍内相位（0 = 正拍）。
static func beat_phase(time: float) -> float:
	return fposmod(time, BEAT_SEC) / BEAT_SEC


## 鼓点包络：正拍最强、拍尾归零（0..1），用于所有「跟着音乐呼吸」的视觉脉动。
static func beat_pulse(time: float) -> float:
	var p: float = beat_phase(time)
	return pow(1.0 - p, 2.6)


## 小节下标（按循环后的时间取）。
static func bar_index(time: float) -> int:
	return int(fposmod(time, DURATION_SEC) / BAR_SEC)


## 二分音符相位（0..1）：让装饰能按半拍错峰，避免所有东西整齐同时闪。
static func half_beat_phase(time: float) -> float:
	return fposmod(time, BEAT_SEC * 0.5) / (BEAT_SEC * 0.5)
