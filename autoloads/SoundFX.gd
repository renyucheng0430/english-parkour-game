extends Node

## 纯代码合成音效：用 PCM 数据生成 AudioStreamWAV，运行时经 AudioStreamPlayer 播放。
## 不依赖任何外部音频文件。
## ---
## BGM 为原创程序化合成的糖果派对风「器乐」曲（明亮欢快，无人声演唱）。
## 替换方法：把 bgm.wav / bgm.ogg / bgm.mp3 任一文件放入 res://assets/audio/
##           即会被自动优先加载，无需改动任何代码；程序化曲自动退为兜底。
## 人声演唱版由用户提供音频后放入上述路径即可，本工程不合成人声。

var _player: AudioStreamPlayer
var _ding: AudioStreamWAV
var _buzz: AudioStreamWAV
var _power: AudioStreamWAV
var _bgm_player: AudioStreamPlayer
var _bgm_stream: AudioStream = null
var _using_external_bgm: bool = false
## 地图专属 BGM（「星际轨道」与「平台跳跃」各一首）：独立播放器，与默认 BGM 互斥。
var _map_bgm_player: AudioStreamPlayer = null
## 按 map_id 缓存已加载的专属曲，避免来回切图反复解析音频；key 为 map_id。
var _map_bgm_cache: Dictionary = {}
var _map_bgm_id: String = ""
## 无头运行（无音频设备）标记。
var _headless: bool = false

## 音名→频率表（C 大调，主旋律用）。
const NOTE: Dictionary = {
	"C4": 261.63, "D4": 293.66, "E4": 329.63, "F4": 349.23,
	"G4": 392.00, "A4": 440.00, "B4": 493.88, "C5": 523.25,
	"D5": 587.33, "E5": 659.25,
}

## 自创 48 音主旋律（每音 0.25 秒 / 共 12 秒；按 C-Am-F-G 两轮编排，每和弦 6 音）。
const MELODY: Array = [
	"C4", "E4", "G4", "E4", "C5", "G4",   # C
	"A4", "C5", "E5", "C5", "A4", "C5",   # Am
	"F4", "A4", "C5", "A4", "F4", "A4",   # F
	"G4", "B4", "D5", "B4", "G4", "B4",   # G
	"E4", "G4", "C5", "G4", "E4", "G4",   # C
	"C5", "E5", "A4", "E5", "C5", "E5",   # Am
	"A4", "C5", "F4", "A4", "C5", "A4",   # F
	"D5", "B4", "G4", "B4", "D5", "G4",   # G -> 循环回 C
]

## 和弦垫频率（低八度：根音 + 三度 + 五度）：C / Am / F / G。
const CHORDS: Array = [
	[130.81, 164.81, 196.00],
	[220.00, 261.63, 329.63],
	[174.61, 220.00, 261.63],
	[196.00, 246.94, 293.66],
]

func _ready() -> void:
	# 无头（--headless）运行没有音频设备：跳过 BGM 播放器的创建与播放。
	# 否则「正在播放的 AudioStreamPlaybackWAV」会在引擎退出时被报成 2 个 ObjectDB 泄漏
	# （引擎音频子系统在 ObjectDB 检查之后才释放 playback 的时序问题），污染 CI 退出日志。
	_headless = DisplayServer.get_name() == "headless"
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_ding = _tone(880.0, 0.18, 0.5, 0)
	_buzz = _tone(150.0, 0.22, 0.42, 1)
	_power = _tone(660.0, 0.14, 0.5, 0)
	if not _headless:
		_init_bgm()

## 生成单频 PCM（16bit 单声道）。type=0 正弦(清脆)，type=1 方波(低沉)。
func _tone(freq: float, dur: float, vol: float, type: int) -> AudioStreamWAV:
	var mix_rate := 44100
	var frames := int(dur * float(mix_rate))
	var data := PackedByteArray()
	for i in frames:
		var t := float(i) / float(mix_rate)
		var env := vol * (1.0 - t / dur)
		var s: float
		if type == 0:
			s = sin(2.0 * PI * freq * t)
		else:
			s = 1.0 if (sin(2.0 * PI * freq * t) >= 0.0) else -1.0
		var v := int(clampf(s * env, -1.0, 1.0) * 32767.0)
		data.append(v & 0xFF)
		data.append((v >> 8) & 0xFF)
	var wav := AudioStreamWAV.new()
	wav.data = data
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	return wav

func play_ding() -> void:
	_play(_ding)

func play_buzz() -> void:
	_play(_buzz)

func play_power() -> void:
	_play(_power)

func _play(stream: AudioStreamWAV) -> void:
	if _headless or _player == null or stream == null:
		return
	_player.stream = stream
	_player.play()

## ===== BGM：外部歌曲优先，程序化原创器乐曲兜底 =====

## 初始化 BGM：按优先级尝试加载外部音频，失败则合成程序化曲；最后自动播放。
func _init_bgm() -> void:
	var paths := [
		"res://assets/audio/bgm.ogg",
		"res://assets/audio/bgm.wav",
		"res://assets/audio/bgm.mp3",
	]
	for path in paths:
		if ResourceLoader.exists(path):
			var loaded := load(path)
			if loaded is AudioStream:
				_bgm_stream = loaded as AudioStream
				_using_external_bgm = true
				break
	# 三者都不存在 → 合成程序化原创曲（内部已设好无缝循环）。
	if _bgm_stream == null:
		_bgm_stream = _make_bgm()
		_using_external_bgm = false
	# 外部 OGG/WAV 若自带 loop 设置，此处不改动 stream，天然尊重其导入配置。
	# 生成失败或既无外部文件也无可用合成结果：静默跳过，绝不影响游戏启动。
	if _bgm_stream == null:
		return
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.stream = _bgm_stream
	_bgm_player.volume_db = -16.0
	add_child(_bgm_player)
	play_bgm()

## 程序化生成 12 秒原创器乐 BGM（C 大调 / 120 BPM / 三层叠加 / 无缝循环）。
## 22050Hz、16bit 单声道。任何一步异常返回 null，绝不 push_error 刷屏。
func _make_bgm() -> AudioStreamWAV:
	var mix_rate := 22050
	var frames := 12 * mix_rate  # 264600
	if frames <= 0:
		return null
	var data := PackedByteArray()

	var tau := 2.0 * PI
	var chord_len := 1.5      # 每和弦 1.5 秒，8 块 = C-Am-F-G 两轮，正好 12 秒
	var note_dur := 0.25      # 八分音符（120 BPM 每拍 0.5 秒）
	var fade_frames := int(0.05 * float(mix_rate))

	for i in frames:
		var t := float(i) / float(mix_rate)

		# --- 层 1：和弦垫（根音 + 三度 + 五度正弦叠加，加缓慢呼吸起伏）---
		var ci: int = int(t / chord_len) % CHORDS.size()
		var pad := 0.0
		for f in CHORDS[ci]:
			pad += sin(tau * float(f) * t)
		var breath := 0.85 + 0.15 * sin(tau * 0.5 * t)
		pad = (pad / 3.0) * 0.16 * breath

		# --- 层 2：主旋律（48 音 + 0.3 倍二次谐波 + attack/release 包络）---
		var mi: int = int(t / note_dur) % MELODY.size()
		var freq: float = float(NOTE[MELODY[mi]])
		var lt := fmod(t, note_dur)  # 当前音内时间
		var env := 1.0
		if lt < 0.02:                       # 0.02s attack
			env = lt / 0.02
		elif lt > note_dur - 0.06:          # 0.06s release
			env = (note_dur - lt) / 0.06
		var lead := (sin(tau * freq * lt) + 0.3 * sin(tau * (2.0 * freq) * lt)) * 0.22 * env

		# --- 层 3：轻打击（每 0.5s 踢鼓 / 每 0.25s 沙锤）---
		var kick := 0.0
		var beat_t := fmod(t, 0.5)
		if beat_t < 0.08:
			kick = sin(tau * 90.0 * beat_t) * exp(-beat_t / 0.02) * 0.10
		var shaker := 0.0
		var sh_t := fmod(t, 0.25)
		if sh_t < 0.03:
			# 确定性伪随机噪声：仅依赖帧索引 i（非 randf），保证每次生成完全一致。
			var hx := sin(float(i) * 12.9898) * 43758.5453
			var hnoise: float = (hx - floor(hx)) * 2.0 - 1.0
			shaker = hnoise * 0.025 * (1.0 - sh_t / 0.03)

		# --- 首尾各 0.05s 线性淡入/淡出（循环点有极短静音，可接受）---
		var fade := 1.0
		if i < fade_frames:
			fade = float(i) / float(fade_frames)
		elif i > frames - fade_frames:
			fade = float(frames - i) / float(fade_frames)

		var s := (pad + lead + kick + shaker) * fade
		s = clampf(s, -1.0, 1.0) * 0.55
		var v := int(s * 32767.0)
		data.append(v & 0xFF)
		data.append((v >> 8) & 0xFF)

	# 兜底：数据长度异常则返回 null，_init_bgm() 判空后静默跳过。
	if data.size() != frames * 2:
		return null
	var wav := AudioStreamWAV.new()
	wav.data = data
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	# LOOP_FORWARD 即枚举值 1；loop_begin/loop_end 单位为采样帧。
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = frames
	return wav

## ===== 地图专属 BGM：星际轨道 / 平台跳跃各一首外部歌曲，其它地图沿用默认 BGM =====

## 星际轨道的专属 BGM（导入时已开启 forward 循环，见同名 .import）。
const MAP_BGM_SPACE_ID: String = "space"
const MAP_BGM_SPACE_PATH: String = "res://assets/audio/bgm_space_orbit.wav"
## 平台跳跃的专属 BGM（mp3，循环在代码里显式开启，见 _load_map_bgm）。
const MAP_BGM_PLATFORM_ID: String = "platform"
const MAP_BGM_PLATFORM_PATH: String = "res://assets/audio/bgm_platform_park.mp3"
## 两张专属地图的 id -> 路径（唯一数据源，便于扩展且保证互斥）。
const MAP_BGM_PATHS: Dictionary = {
	MAP_BGM_SPACE_ID: MAP_BGM_SPACE_PATH,
	MAP_BGM_PLATFORM_ID: MAP_BGM_PLATFORM_PATH,
}
## 与默认 BGM 同一音量基准，避免盖过提示音。
const MAP_BGM_VOLUME_DB: float = -16.0

## 进入地图时调用：星际轨道 / 平台跳跃切各自专属曲，其它地图恢复默认曲。
## 两首专属曲共用一个播放器，互斥播放；切图先停掉旧曲再挂新曲。
## 默认曲用「暂停」而不是「停止」让位，切图回来可原地续播，且两首绝不会同时出声。
## 离开地图传 ""：停掉专属曲并恢复默认 BGM。
func set_map_bgm(map_id: String) -> void:
	if _headless or map_id == _map_bgm_id:
		return
	_map_bgm_id = map_id
	_stop_map_bgm()
	if MAP_BGM_PATHS.has(map_id):
		_start_map_bgm(map_id)
	# 专属曲存在时挂起默认 BGM，否则恢复默认 BGM。
	if _bgm_player != null:
		_bgm_player.stream_paused = _map_bgm_player != null

func _start_map_bgm(map_id: String) -> void:
	var stream: AudioStream = _map_bgm_cache.get(map_id) as AudioStream
	if stream == null:
		stream = _load_map_bgm(MAP_BGM_PATHS[map_id])
		if stream != null:
			_map_bgm_cache[map_id] = stream
	if stream == null:
		return
	_map_bgm_player = AudioStreamPlayer.new()
	_map_bgm_player.stream = stream
	_map_bgm_player.volume_db = MAP_BGM_VOLUME_DB
	add_child(_map_bgm_player)
	_map_bgm_player.play()

func _stop_map_bgm() -> void:
	if _map_bgm_player == null:
		return
	_map_bgm_player.stop()
	_map_bgm_player.stream = null
	_map_bgm_player.queue_free()
	_map_bgm_player = null

## 标签切走时调用：地图专属 BGM 挂起（保留播放位置），默认 BGM 接上。
## 用 stream_paused 而不是销毁播放器，切回来时能原地续播，也不会出现两首同时出声。
func suspend_map_bgm() -> void:
	if _headless:
		return
	if _map_bgm_player != null:
		_map_bgm_player.stream_paused = true
	if _bgm_player != null:
		_bgm_player.stream_paused = false

## 标签切回时调用：恢复地图专属 BGM，默认 BGM 重新挂起。
func resume_map_bgm() -> void:
	if _headless:
		return
	if _map_bgm_player != null:
		_map_bgm_player.stream_paused = false
	if _bgm_player != null:
		_bgm_player.stream_paused = _map_bgm_player != null

## 当前地图专属 BGM 的播放位置（秒），供平台关卡的「音乐导演」做节拍对齐。
## 无专属曲 / 未播放 / headless（无音频设备）时返回 -1，调用方自行退回本地时钟。
func map_bgm_position() -> float:
	if _headless or _map_bgm_player == null or not _map_bgm_player.playing:
		return -1.0
	# get_playback_position 以「上次混音」为准，补上混音后经过的时间、再扣掉输出延迟，
	# 视觉节拍才与听感对齐（官方推荐写法）。
	var pos: float = _map_bgm_player.get_playback_position()
	if not _map_bgm_player.stream_paused:
		pos += AudioServer.get_time_since_last_mix()
		pos -= AudioServer.get_output_latency()
	return maxf(0.0, pos)

## 加载专属 BGM 并保证循环：
## - WAV：导入设置已带循环则原样使用；若重新导入后丢了循环标记，按整首长度（采样帧）补前向循环。
## - MP3：显式开启 loop（引擎暴露 AudioStreamMP3.loop 时），API 不可用时原样使用。
func _load_map_bgm(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		return null
	var loaded := load(path)
	if loaded is AudioStreamWAV:
		var wav := loaded as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
	elif loaded is AudioStreamMP3:
		# 引擎 API 可用才设置，避免旧版本未暴露 loop 时报错。
		(loaded as AudioStreamMP3).set("loop", true)
	if loaded is AudioStream:
		return loaded as AudioStream
	return null

## 退出时主动停掉并释放音频流：正在播放的 AudioStreamPlaybackWAV 若跨过引擎退出，
## 会被报为 2 个 ObjectDB 泄漏（只影响退出日志，但会让「0 warning」验收失败）。
func _exit_tree() -> void:
	if _player != null:
		_player.stop()
		_player.stream = null
	if _bgm_player != null:
		_bgm_player.stop()
		_bgm_player.stream = null
	if _map_bgm_player != null:
		_map_bgm_player.stop()
		_map_bgm_player.stream = null
	_ding = null
	_buzz = null
	_power = null
	_bgm_stream = null
	_map_bgm_cache.clear()

## ===== 公开 API（QA 验证用，其它工程师不调用）=====

func play_bgm() -> void:
	if _bgm_player == null or _bgm_stream == null:
		return
	if not _bgm_player.playing:
		_bgm_player.play()

func stop_bgm() -> void:
	if _bgm_player != null:
		_bgm_player.stop()

func set_bgm_volume(db: float) -> void:
	if _bgm_player != null:
		_bgm_player.volume_db = clampf(db, -40.0, 0.0)

func is_bgm_playing() -> bool:
	return _bgm_player != null and _bgm_player.playing

func using_external_bgm() -> bool:
	return _using_external_bgm

## 当前是否在播放地图专属 BGM（用于验证星际轨道的背景音乐）。
func is_map_bgm_playing() -> bool:
	return _map_bgm_player != null and _map_bgm_player.playing
