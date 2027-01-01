class_name PlatformMusicDirector
extends Node3D

## 平台跳跃「音乐导演」：把 BGM 的节拍与乐段翻译成赛道上的氛围语言。
##
## 设计要点：
## - 只做视觉，绝不新增 CollisionShape3D / Area3D，不碰 GameManager、平台中心、计分与坠落复活。
## - 乐段（8 小节）决定「这一段赛道长什么样」：拱门 / 光柱 / 浮空音符的疏密与颜色；
##   鼓点（172.3 BPM）决定「什么时候呼吸」：所有发光体按同一拍点脉动。
## - 节拍时间优先取真实音频播放位置（SoundFX.map_bgm_position），
##   取不到（headless / 无音频设备）时退回本地时钟，保证任何环境都不报错。
## - 所有重复元素都用 MultiMesh 合批，动画只改材质亮度 / 单节点缩放，避免 draw call 爆炸。

## 乐句拱门离平台顶面的高度（玩家跳跃最高约 2.9m，拱门 ≥3.9m，不会挡路）。
const ARCH_LIFT: float = 3.85
const ARCH_ARC: float = 0.95
## 段落光柱高度与半径。
const BEAM_HEIGHT: float = 17.0
const BEAM_RADIUS: float = 0.22
## 浮空音符数量（分为音符头 / 符干两个 MultiMesh）。
const NOTE_COUNT: int = 34

var _pal: Dictionary = {}
var _level: PlatformLevel = null
var _player: Node3D = null
var _sky_mat: ShaderMaterial = null
var _env: Environment = null
var _key_light: DirectionalLight3D = null
var _fill_light: DirectionalLight3D = null

var _centers: Array[Vector3] = []
var _depth: float = 1.0
var _base_fog: Color = Color.WHITE
var _base_light: Color = Color.WHITE

var _time: float = 0.0
var _clock: float = 0.0
var _beat: float = 0.0
var _energy: float = 0.6
var _density: float = 0.6
var _section: int = -1
var _flash: float = 0.0

## 乐句拱门（1 个 MultiMesh，按乐段取色）。
var _arch_mat: StandardMaterial3D = null
## 浮空音符（头 / 干两个 MultiMesh，按时值上下浮动）。
var _note_mat: StandardMaterial3D = null
var _note_heads: MultiMeshInstance3D = null
var _note_stems: MultiMeshInstance3D = null
var _note_base: Array[Transform3D] = []
var _note_phase: Array[float] = []
var _note_stem_off: Array[float] = []
## 段落光柱（每个乐段一根，独立材质以便换段闪烁）。
var _beam_mats: Array[StandardMaterial3D] = []
var _beam_alpha: Array[float] = []
## 节拍光环（每 4 座平台一圈，按鼓点缩放 / 提亮）。
var _rings: Array[MeshInstance3D] = []
var _ring_mats: Array[StandardMaterial3D] = []
var _ring_radius: Array[float] = []
var _ring_base: Array[Color] = []


func setup(pal: Dictionary, level: PlatformLevel, player: Node3D,
		sky_mat: ShaderMaterial, env: Environment,
		key_light: DirectionalLight3D, fill_light: DirectionalLight3D) -> void:
	set_process(false)
	_pal = pal
	_level = level
	_player = player
	_sky_mat = sky_mat
	_env = env
	_key_light = key_light
	_fill_light = fill_light
	_base_fog = pal.get("fog", Color.WHITE)
	_base_light = pal.get("light", Color.WHITE)

	if _level != null:
		_centers = _level.debug_platform_positions()
	if _centers.size() > 1:
		_depth = maxf(1.0, absf(_centers[_centers.size() - 1].z - _centers[0].z))
	if _centers.is_empty():
		return

	_build_phrase_arches()
	_build_section_beams()
	_build_beat_rings()
	_build_note_motifs()
	set_process(true)


# ---- 查询工具 ----

func _platform_top(i: int) -> Vector3:
	var c: Vector3 = _centers[clampi(i, 0, _centers.size() - 1)]
	if _level == null:
		return c
	var s: Vector3 = _level.platform_size(i)
	return c + Vector3(0.0, s.y * 0.5, 0.0)


func _platform_half(i: int) -> float:
	if _level == null:
		return 2.8
	return maxf(1.0, _level.platform_size(i).x * 0.5)


func _stage_col(i: int) -> Color:
	return PartyTheme.platform_stage_color(i)


## 按 0→1 的路线比例取平台中心之间的插值点。
func _center_at(t: float) -> Vector3:
	if _centers.size() == 1:
		return _centers[0]
	var f: float = clampf(t, 0.0, 1.0) * float(_centers.size() - 1)
	var i0: int = int(f)
	var i1: int = mini(i0 + 1, _centers.size() - 1)
	return _centers[i0].lerp(_centers[i1], f - float(i0))


func _progress() -> float:
	if _player == null:
		return 0.0
	return clampf(-_player.global_position.z / _depth, 0.0, 1.0)


# ---- 乐句拱门：每个 8 小节乐段起点一道，跨在赛道上方（闸门平台自带彩虹门，跳过） ----

func _build_phrase_arches() -> void:
	_arch_mat = StandardMaterial3D.new()
	_arch_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arch_mat.vertex_color_use_as_albedo = true
	_arch_mat.albedo_color = Color.WHITE
	_arch_mat.disable_receive_shadows = true

	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var xforms: Array[Transform3D] = []
	var cols: Array[Color] = []
	var anchors: Array[int] = MusicScore.section_anchor_platforms()
	for s in anchors.size():
		var idx: int = anchors[s]
		if idx <= 0 or idx >= _centers.size():
			continue
		# 闸门平台（8/16/24/32/40）本身已有彩虹门，不再叠一道拱门。
		if MusicScore.is_phrase_gate_platform(idx):
			continue
		var top: Vector3 = _platform_top(idx)
		var half: float = _platform_half(idx)
		var radius: float = maxf(3.2, half * 1.30)
		var sec: Dictionary = MusicScore.SECTIONS[s]
		var glow: float = float(sec["glow"])
		var col: Color = _stage_col(idx).lerp(PartyTheme.STARLIGHT, 0.10 + 0.35 * glow)
		var segs: int = 12
		for k in segs:
			var a: float = PI * (float(k) + 0.5) / float(segs)
			var p := Vector3(
				top.x - radius * cos(a),
				top.y + ARCH_LIFT + ARCH_ARC * sin(a),
				top.z)
			var tr := Transform3D(Basis.IDENTITY.rotated(Vector3.BACK, -a), p)
			xforms.append(tr.scaled(Vector3(0.60, 0.32, 0.32)))
			cols.append(col)
	if xforms.is_empty():
		return
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = box
	data.instance_count = xforms.size()
	for i in range(xforms.size()):
		data.set_instance_transform(i, xforms[i])
		data.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "PhraseArches"
	mmi.multimesh = data
	mmi.material_override = _arch_mat
	add_child(mmi)


# ---- 段落光柱：只在「乐章之门」（8/16/24/32/40 号闸门平台）旁侧各立一道冲天光柱 ----

func _build_section_beams() -> void:
	var anchors: Array[int] = MusicScore.section_anchor_platforms()
	for s in anchors.size():
		var idx: int = anchors[s]
		if idx <= 0 or idx >= _centers.size():
			continue
		# 只在「乐章之门」（闸门平台）旁立光柱，其余乐段交给拱门标记。
		if not MusicScore.is_phrase_gate_platform(idx):
			continue
		var top: Vector3 = _platform_top(idx)
		var half: float = _platform_half(idx)
		var side: float = -1.0 if posmod(int(floor(float(s) / 3.0)), 2) == 0 else 1.0
		var sec: Dictionary = MusicScore.SECTIONS[s]
		var glow: float = float(sec["glow"])
		var col: Color = _stage_col(idx).lerp(PartyTheme.STARLIGHT, 0.30 + 0.40 * glow)

		var cm := CylinderMesh.new()
		cm.top_radius = BEAM_RADIUS * 0.55
		cm.bottom_radius = BEAM_RADIUS
		cm.height = BEAM_HEIGHT
		cm.radial_segments = 12
		var mi := MeshInstance3D.new()
		mi.name = "SectionBeam_%02d" % s
		mi.mesh = cm
		mi.position = top + Vector3(side * (half + 2.2), BEAM_HEIGHT * 0.5, 0.0)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(col.r, col.g, col.b, 0.16)
		mi.material_override = m
		add_child(mi)
		_beam_mats.append(m)
		_beam_alpha.append(0.10 + 0.14 * glow)


# ---- 节拍光环：每 4 座平台一圈，按鼓点缩放 + 提亮 ----

func _build_beat_rings() -> void:
	for i in range(_centers.size()):
		if i % 4 != 2 or i == 0:
			continue
		var top: Vector3 = _platform_top(i)
		var half: float = _platform_half(i)
		var tm := TorusMesh.new()
		tm.inner_radius = 0.80
		tm.outer_radius = 0.90
		tm.ring_segments = 32
		tm.rings = 6
		var mi := MeshInstance3D.new()
		mi.name = "BeatRing_%02d" % i
		mi.mesh = tm
		mi.position = top + Vector3(0.0, 0.10, 0.0)
		mi.scale = Vector3.ONE * half * 0.46
		var col: Color = _stage_col(i).lerp(PartyTheme.STARLIGHT, 0.35)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = col
		mi.material_override = m
		add_child(mi)
		_rings.append(mi)
		_ring_mats.append(m)
		_ring_radius.append(half * 0.46)
		_ring_base.append(col)


# ---- 浮空音符：旋律的具象化，沿路线两侧高低错落 ----

func _build_note_motifs() -> void:
	_note_mat = StandardMaterial3D.new()
	_note_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_note_mat.vertex_color_use_as_albedo = true
	_note_mat.albedo_color = Color.WHITE

	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.26
	head_mesh.height = 0.44
	head_mesh.radial_segments = 8
	head_mesh.rings = 4
	var stem_mesh := BoxMesh.new()
	stem_mesh.size = Vector3(0.08, 1.05, 0.08)

	var head_data := MultiMesh.new()
	head_data.transform_format = MultiMesh.TRANSFORM_3D
	head_data.use_colors = true
	head_data.mesh = head_mesh
	head_data.instance_count = NOTE_COUNT
	var stem_data := MultiMesh.new()
	stem_data.transform_format = MultiMesh.TRANSFORM_3D
	stem_data.use_colors = true
	stem_data.mesh = stem_mesh
	stem_data.instance_count = NOTE_COUNT

	for k in NOTE_COUNT:
		var t: float = float(k) / float(NOTE_COUNT - 1)
		var c: Vector3 = _center_at(t)
		var side: float = -1.0 if k % 2 == 0 else 1.0
		var lateral: float = 4.2 + 3.6 * absf(sin(float(k) * 1.37))
		var lift: float = 5.6 + 2.4 * absf(sin(float(k) * 0.83))
		var p := Vector3(c.x + side * lateral, c.y + lift, c.z - 1.2)
		var scale: float = 0.78 + 0.34 * absf(sin(float(k) * 0.51))
		var tr := Transform3D(Basis.IDENTITY, p).scaled(Vector3.ONE * scale)
		_note_base.append(tr)
		_note_phase.append(float(k) * 0.77)
		var col: Color = _stage_col(int(t * float(_centers.size() - 1))).lerp(PartyTheme.CREAM, 0.15)
		head_data.set_instance_transform(k, tr)
		head_data.set_instance_color(k, col)
		# 符干相对音符头的固定高度偏移先算好，避免每帧做矩阵分解。
		_note_stem_off.append(0.62 * scale)
		stem_data.set_instance_transform(k, Transform3D(Basis.IDENTITY, p + Vector3(0.0, 0.62 * scale, 0.0)).scaled(Vector3.ONE * scale))
		stem_data.set_instance_color(k, col.lerp(PartyTheme.CREAM, 0.25))

	_note_heads = MultiMeshInstance3D.new()
	_note_heads.name = "FloatingNoteHeads"
	_note_heads.multimesh = head_data
	_note_heads.material_override = _note_mat
	add_child(_note_heads)
	_note_stems = MultiMeshInstance3D.new()
	_note_stems.name = "FloatingNoteStems"
	_note_stems.multimesh = stem_data
	_note_stems.material_override = _note_mat
	add_child(_note_stems)


# ---- 每帧：进度 → 乐段氛围；音频位置 → 鼓点脉动 ----

func _process(delta: float) -> void:
	_time += delta
	# 只取一次节拍时间：_music_time 会推进本地兜底时钟，不能当纯 getter 反复调用。
	var music_time: float = _music_time(delta)
	_beat = MusicScore.beat_pulse(music_time)

	var u: float = _progress()
	var target_energy: float = MusicScore.energy_at_progress(u)
	var target_density: float = MusicScore.density_at_progress(u)
	# 氛围做一阶平滑，避免乐段边界处颜色 / 亮度硬切。
	var k: float = 1.0 - exp(-2.4 * delta)
	_energy = lerpf(_energy, target_energy, k)
	_density = lerpf(_density, target_density, k)

	var sec_idx: int = MusicScore.section_index_at_bar(MusicScore.bar_index(music_time))
	if sec_idx != _section:
		_section = sec_idx
		_flash = 1.0
	_flash = maxf(0.0, _flash - delta * 1.5)

	_apply_atmosphere(u)
	_apply_beat_glow(delta)
	_float_notes()


## 节拍时间：优先真实音频播放位置（扣除输出延迟），取不到时用本地时钟兜底。
func _music_time(delta: float) -> float:
	var pos: float = -1.0
	if SoundFX != null and SoundFX.has_method("map_bgm_position"):
		pos = SoundFX.map_bgm_position()
	if pos >= 0.0:
		_clock = pos
	else:
		_clock = fposmod(_clock + maxf(0.0, delta), MusicScore.DURATION_SEC)
	return _clock


func _section_tint(u: float) -> Color:
	var idx: int = clampi(int(round(u * float(_centers.size() - 1))), 0, _centers.size() - 1)
	return _stage_col(idx).lerp(PartyTheme.STARLIGHT, 0.20 + 0.35 * _energy)


func _apply_atmosphere(u: float) -> void:
	var tint: Color = _section_tint(u)
	if _sky_mat != null:
		_sky_mat.set_shader_parameter("time", _time)
		_sky_mat.set_shader_parameter("night_mix", u)
		_sky_mat.set_shader_parameter("music_energy", _energy)
		_sky_mat.set_shader_parameter("beat_pulse", _beat)
		_sky_mat.set_shader_parameter("section_tint", tint)
	if _env != null:
		# 响度越大 → 环境光略亮、雾更薄：副歌“开阔发亮”，间奏“安静收拢”。
		# 基准值贴近 PlatformGame 原有 0.48 环境光 / 0.0014 雾，只在 ±10% 内呼吸，避免过曝。
		_env.ambient_light_energy = 0.40 + 0.10 * _energy + 0.04 * _beat + 0.05 * _flash
		_env.fog_density = lerpf(0.0011, 0.0019, _density)
		_env.fog_light_color = _base_fog.lerp(tint, 0.10 + 0.12 * _flash)
	if _key_light != null:
		_key_light.light_energy = 0.78 + 0.16 * _energy + 0.06 * _beat
		_key_light.light_color = _base_light.lerp(PartyTheme.STARLIGHT, 0.18 * _energy)
	if _fill_light != null:
		_fill_light.light_energy = 0.07 + 0.05 * _energy


func _apply_beat_glow(delta: float) -> void:
	var b: float = _beat
	var flash: float = _flash
	# 顶面拍点带 + 底部光环：全关卡共用一个材质，一起随鼓点呼吸。
	var strip := PlatformLevel.beat_material()
	if strip != null:
		var sv: float = 0.55 + 0.45 * b + 0.35 * flash
		strip.albedo_color = Color(sv, sv, sv)
	if _arch_mat != null:
		var v: float = 0.72 + 0.32 * b + 0.28 * flash
		_arch_mat.albedo_color = Color(v, v, v)
	if _note_mat != null:
		var nv: float = 0.58 + 0.30 * b + 0.20 * flash
		_note_mat.albedo_color = Color(nv, nv, nv)
	var ring_k: float = 1.0 - exp(-14.0 * delta)
	for i in _rings.size():
		var mi: MeshInstance3D = _rings[i]
		if mi == null or not is_instance_valid(mi):
			continue
		var target: float = _ring_radius[i] * (1.0 + 0.05 * b)
		mi.scale = mi.scale.lerp(Vector3.ONE * target, ring_k)
		var m: StandardMaterial3D = _ring_mats[i]
		if m != null:
			# 保留各段糖果色，只做亮度呼吸；不能直接覆盖成灰白（会丢色并触碰配色红线）。
			var rv: float = 0.55 + 0.45 * b + 0.25 * flash
			var base: Color = _ring_base[i]
			m.albedo_color = Color(base.r * rv, base.g * rv, base.b * rv, 1.0)
	for i in _beam_mats.size():
		var bm: StandardMaterial3D = _beam_mats[i]
		if bm == null:
			continue
		var base_alpha: float = _beam_alpha[i]
		var col: Color = bm.albedo_color
		col.a = clampf(base_alpha * (0.55 + 0.85 * b) + 0.10 * flash, 0.0, 0.45)
		bm.albedo_color = col


## 浮空音符上下浮动：像五线谱上的音符被节拍轻轻托起。
func _float_notes() -> void:
	if _note_heads == null or _note_stems == null:
		return
	var hm: MultiMesh = _note_heads.multimesh
	var sm: MultiMesh = _note_stems.multimesh
	if hm == null or sm == null:
		return
	for k in _note_base.size():
		var bob: float = sin(_time * 1.15 + _note_phase[k]) * 0.24
		var tr: Transform3D = _note_base[k]
		tr.origin.y += bob
		hm.set_instance_transform(k, tr)
		var st: Transform3D = tr
		st.origin.y += _note_stem_off[k]
		sm.set_instance_transform(k, st)
