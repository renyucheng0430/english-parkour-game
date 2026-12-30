extends Control
## 自动更新启动器主逻辑。
##
## 流程：读取本地 current.json → 拉取远程 version.json（2.5 秒超时）→ 语义化版本比较
##      → 有新版本则下载 pck 到临时目录（显示进度）→ 校验 SHA-256 与文件大小
##      → 临时文件 + 重命名更新 current.json（旧包保留用于回滚）→ 启动游戏本体
##      （Windows：game.exe，macOS：game.app/Contents/MacOS/*）--main-pack <pck>。
## 原则：网络、下载、校验任何一步失败都不阻塞启动，直接使用本地版本；
##      只有 mandatory=true 且本地版本低于 min_supported 时才阻止进入游戏。
##
## 命令行参数（可选，用于自测/灰度）：
##   --feed=<url>   覆盖清单地址
##   --dir=<path>   覆盖安装目录（默认 Windows 为 Launcher.exe 所在目录，macOS 为 .app 的上一级目录）
##   --check-only   完成检查/更新后不启动游戏，只退出（自测用）
##   --skip-update  跳过更新检查，直接启动
##   --rollback     回滚到上一个版本后启动

const SemVerLib := preload("res://scripts/SemVer.gd")

const DEFAULT_VERSION := "1.0.0"
const CURRENT_FILE := "current.json"
const PACKS_DIR := "packs"
const TEMP_DIR := ".update"
const MAX_MANIFEST_BYTES := 256 * 1024
const REQUIRED_FIELDS := ["version", "pck_url", "pck_sha256"]
const DOWNLOAD_STALL_SECONDS := 10.0
const DOWNLOAD_MAX_SECONDS := 1800.0
const MANIFEST_HARD_TIMEOUT := 5.0
const MANUAL_URL_DEFAULT := "https://yingyupaoku.traesite.cn/"
const AUTO_CONTINUE_SECONDS := 5.0

# —— 配置 ——
var _install_dir := ""
var _manifest_url := ""
var _game_exe := "game.exe"
var _default_pack := "game.pck"
var _manifest_timeout := 2.5
var _dir_override := ""
## 诊断日志路径（安装目录下 launcher.log，无法创建时为空）
var _log_path := ""

# —— 运行参数 ——
var _check_only := false
var _skip_update := false
var _rollback := false

# —— 状态 ——
var _local: Dictionary = {}
var _remote: Dictionary = {}
var _blocking := false
var _http: HTTPRequest
var _dl: HTTPRequest
var _dl_tmp_path := ""
var _downloading := false
var _auto_continue := -1.0
# 看门狗用单调时钟计时，避免依赖下载字节数的抖动
var _manifest_pending := false
var _manifest_started_ms := 0
var _dl_started_ms := 0
var _dl_last_growth_ms := 0
var _dl_max_bytes := 0
var _site_url := MANUAL_URL_DEFAULT

# —— UI ——
var _status: Label
var _detail: Label
var _bar: ProgressBar
var _retry_btn: Button
var _skip_btn: Button
var _manual_btn: Button
var _close_btn: Button
var _footer: Label


func _ready() -> void:
	_manifest_url = ProjectSettings.get_setting("updater/feed_url", "")
	if _is_macos():
		# macOS 下游戏是应用包，路径在包内，不能沿用 game.exe
		_game_exe = ProjectSettings.get_setting("updater/game_bundle", "game.app")
	else:
		_game_exe = ProjectSettings.get_setting("updater/game_exe", "game.exe")
	_default_pack = ProjectSettings.get_setting("updater/default_pack", "game.pck")
	_manifest_timeout = float(ProjectSettings.get_setting("updater/manifest_timeout_sec", 2.5))
	_site_url = str(ProjectSettings.get_setting("updater/site_url", MANUAL_URL_DEFAULT))

	_build_ui()
	_parse_cmdline()
	_install_dir = _resolve_install_dir()
	DirAccess.make_dir_recursive_absolute(_install_dir)
	_local = _load_local_state()
	_init_log()
	_update_footer()
	print("[launcher] 安装目录：%s" % _install_dir)
	print("[launcher] 本地版本：%s，包路径：%s" % [_local["version"], _local["pack"]])
	_log("启动器 %s，安装目录 %s，本地版本 %s，包 %s" % [
		ProjectSettings.get_setting("application/config/version", ""),
		_install_dir, _local["version"], _local["pack"]])
	_start()


func _process(delta: float) -> void:
	_poll_manifest_watchdog()
	_poll_download(delta)
	_poll_auto_continue(delta)


## 清单请求的硬超时：HTTPRequest 自身的 timeout 在个别网络/线程组合下可能不触发，
## 这里用单调时钟兜底，避免界面停在“正在检查更新”或 0% 不动。
func _poll_manifest_watchdog() -> void:
	if not _manifest_pending:
		return
	if Time.get_ticks_msec() - _manifest_started_ms < int(MANIFEST_HARD_TIMEOUT * 1000.0):
		return
	_manifest_pending = false
	if _http != null:
		_http.cancel_request()
	_cleanup_http()
	_fallback("更新检查超时（%d 秒无响应），使用当前版本启动…" % int(MANIFEST_HARD_TIMEOUT))


# ————————————————————————————— 启动流程 —————————————————————————————


func _start() -> void:
	if _rollback:
		_perform_rollback()
		return
	if _skip_update:
		_set_status("已跳过更新检查，正在启动本地版本 %s…" % _local["version"])
		_launch_current_delayed(0.4)
		return
	_request_manifest()


func _request_manifest() -> void:
	if not _is_allowed_url(_manifest_url):
		_fallback("更新地址不可用（需 HTTPS），使用当前版本启动…")
		return
	_set_status("正在检查更新…")
	_detail.text = ""
	# 静态托管/对象存储未必能配置 no-store，加时间戳确保每次回源取最新清单
	var url := _manifest_url
	url += ("&" if url.contains("?") else "?") + "t=" + str(int(Time.get_unix_time_from_system()))
	_http = HTTPRequest.new()
	_http.timeout = _manifest_timeout
	# 非线程模式：线程模式下服务端只建连不响应时主线程会被卡住，5 秒硬超时看门狗
	# 根本没机会执行（实测会一直挂到对端断开）。与下载请求保持一致，改用非线程模式。
	_http.use_threads = false
	_http.request_completed.connect(_on_manifest_completed)
	add_child(_http)
	_manifest_pending = true
	_manifest_started_ms = Time.get_ticks_msec()
	var err := _http.request(url)
	if err != OK:
		_manifest_pending = false
		_cleanup_http()
		_fallback("无法发起更新检查（错误码 %d），使用当前版本启动…" % err)


func _on_manifest_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_manifest_pending = false
	_cleanup_http()
	if result != HTTPRequest.RESULT_SUCCESS:
		_fallback("检查更新失败（%s），使用当前版本启动…" % _http_result_text(result))
		return
	if response_code != 200:
		var hint := ""
		if response_code == 404:
			hint = "，清单地址可能已迁移，请到 %s 手动下载" % _site_url
		_fallback("更新服务返回 HTTP %d%s，使用当前版本启动…" % [response_code, hint])
		return

	var manifest := _parse_manifest(body)
	if manifest.is_empty():
		_fallback("更新清单格式不正确，使用当前版本启动…")
		return

	_remote = manifest
	var remote_version: String = _remote["version"]
	var local_version: String = _local["version"]
	print("[launcher] 远程版本：%s" % remote_version)

	if not SemVerLib.is_newer(remote_version, local_version):
		_set_status("已是最新版本 %s" % local_version)
		_launch_current_delayed(0.5)
		return

	_blocking = _is_blocking_update()
	var notes: String = _remote.get("notes", "")
	var size_text := ""
	var pck_size: int = int(_remote.get("pck_size", 0))
	if pck_size > 0:
		size_text = "，约 %.1f MB" % (pck_size / 1048576.0)

	if _blocking:
		_set_status("发现必须安装的更新 %s（当前 %s）" % [remote_version, local_version])
		_set_detail("此版本已不再受支持，更新完成前无法进入游戏。%s" % ("" if notes.is_empty() else "\n" + notes))
	else:
		_set_status("发现新版本 %s（当前 %s%s）" % [remote_version, local_version, size_text])
		_set_detail(notes)
	_start_download()


## 是否必须更新：mandatory=true 且本地版本 < min_supported（缺失 min_supported 时按必须更新处理）。
func _is_blocking_update() -> bool:
	if not bool(_remote.get("mandatory", false)):
		return false
	var min_supported: String = _remote.get("min_supported", "")
	if min_supported.is_empty() or not SemVerLib.is_valid(min_supported):
		return true
	return SemVerLib.compare(_local["version"], min_supported) < 0


# ————————————————————————————— 下载与校验 —————————————————————————————


func _start_download() -> void:
	_cancel_auto_continue()
	var url: String = _remote["pck_url"]
	if not _is_allowed_url(url):
		_download_failed("下载地址需使用 HTTPS")
		return

	var version: String = _remote["version"]
	var temp_dir := _install_dir.path_join(TEMP_DIR)
	if DirAccess.make_dir_recursive_absolute(temp_dir) != OK:
		_download_failed("无法创建临时目录")
		return

	_dl_tmp_path = temp_dir.path_join(version + ".pck.part")
	if FileAccess.file_exists(_dl_tmp_path):
		DirAccess.remove_absolute(_dl_tmp_path)

	_dl = HTTPRequest.new()
	_dl.timeout = 0  # 大文件不设整体超时，改用“无进度看门狗”
	# 下载走主线程轮询：线程模式下 cancel_request()/queue_free() 会等待下载线程退出，
	# 遇到 CDN 假死会把界面一起卡住；非线程模式取消是即时的，看门狗才能真正生效。
	_dl.use_threads = false
	_dl.download_file = _dl_tmp_path
	_dl.body_size_limit = -1
	_dl.request_completed.connect(_on_download_completed)
	add_child(_dl)

	var err := _dl.request(url)
	if err != OK:
		_cleanup_download()
		_download_failed("无法发起下载（错误码 %d）" % err)
		return

	_downloading = true
	var now_ms := Time.get_ticks_msec()
	_dl_started_ms = now_ms
	_dl_last_growth_ms = now_ms
	_dl_max_bytes = 0
	_bar.value = 0
	_set_status("正在下载新版本 %s…" % version)
	_hide_buttons()


func _poll_download(_delta: float) -> void:
	if not _downloading or _dl == null:
		return
	var now_ms := Time.get_ticks_msec()
	var downloaded := maxi(0, _dl.get_downloaded_bytes())
	var total := _dl.get_body_size()
	if total <= 0:
		total = int(_remote.get("pck_size", 0))
	if total > 0:
		_bar.value = clampf(float(downloaded) / float(total) * 100.0, 0.0, 100.0)
		_detail.text = "%.1f / %.1f MB" % [downloaded / 1048576.0, total / 1048576.0]
	else:
		_bar.value = 0
		_detail.text = "已下载 %.1f MB" % (downloaded / 1048576.0)

	# 只有字节数确实增长才算“有进度”，避免读数抖动把看门狗不停重置
	if downloaded > _dl_max_bytes:
		_dl_max_bytes = downloaded
		_dl_last_growth_ms = now_ms

	var stalled_ms := now_ms - _dl_last_growth_ms
	var elapsed_ms := now_ms - _dl_started_ms
	if stalled_ms >= int(DOWNLOAD_STALL_SECONDS * 1000.0) or elapsed_ms >= int(DOWNLOAD_MAX_SECONDS * 1000.0):
		var reason := "下载超时（%d 秒没有进度，已下载 %.1f MB）" % [
			int(stalled_ms / 1000), _dl_max_bytes / 1048576.0]
		if stalled_ms < int(DOWNLOAD_STALL_SECONDS * 1000.0):
			reason = "下载超时（超过 %d 分钟未完成）" % int(DOWNLOAD_MAX_SECONDS / 60.0)
		var stalled := _dl
		_dl = null
		_downloading = false
		stalled.cancel_request()
		stalled.queue_free()
		_download_failed(reason)


func _on_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	var finished := _dl
	if finished == null:
		return
	_dl = null
	_downloading = false
	finished.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS:
		_remove_tmp()
		_download_failed("下载失败（%s）" % _http_result_text(result))
		return
	if response_code != 200:
		_remove_tmp()
		_download_failed("下载失败（HTTP %d）" % response_code)
		return
	await _verify_and_install()


func _verify_and_install() -> void:
	if not FileAccess.file_exists(_dl_tmp_path):
		_download_failed("下载文件缺失")
		return

	var actual_size := _file_size(_dl_tmp_path)
	var expected_size: int = int(_remote.get("pck_size", 0))
	if expected_size > 0 and actual_size != expected_size:
		_remove_tmp()
		_download_failed("文件大小不匹配（期望 %d 字节，实际 %d 字节）" % [expected_size, actual_size])
		return

	_set_status("正在校验文件…")
	_bar.value = 0
	_detail.text = "SHA-256 校验中"
	await get_tree().process_frame

	var digest := _sha256_file(_dl_tmp_path)
	if digest.is_empty():
		_remove_tmp()
		_download_failed("无法读取下载文件")
		return
	if digest != _remote["pck_sha256"]:
		_remove_tmp()
		_download_failed("SHA-256 校验失败（文件可能不完整或被篡改）")
		return
	_install_pack()


func _install_pack() -> void:
	var version: String = _remote["version"]
	var packs_dir := _install_dir.path_join(PACKS_DIR)
	if DirAccess.make_dir_recursive_absolute(packs_dir) != OK:
		_remove_tmp()
		_download_failed("无法创建版本目录")
		return

	var final_path := packs_dir.path_join(version + ".pck")
	if FileAccess.file_exists(final_path):
		DirAccess.remove_absolute(final_path)
	if DirAccess.rename_absolute(_dl_tmp_path, final_path) != OK:
		_remove_tmp()
		_download_failed("无法保存新版本文件")
		return

	# 新包随后会覆盖游戏自动加载的 game.pck（macOS 为 app 包内的 pck），
	# 若上一版本正好存放在该位置，先把它归档到 packs/，否则回滚会指向已被覆盖的文件。
	var old_version := str(_local["version"])
	var old_pack_rel := str(_local["pack"])
	var prev_pack_rel := old_pack_rel
	var active := _active_pack_path()
	if _resolve_pack_abs(old_pack_rel) == active and FileAccess.file_exists(active):
		var archived_rel := PACKS_DIR + "/" + old_version + ".pck"
		if DirAccess.copy_absolute(active, _install_dir.path_join(archived_rel)) == OK:
			prev_pack_rel = archived_rel
			_log("已归档旧版本资源包：%s" % archived_rel)
		else:
			_log("归档旧版本资源包失败，回滚可能不可用")

	var state := {
		"version": version,
		"pack": PACKS_DIR + "/" + version + ".pck",
		"pck_sha256": _remote["pck_sha256"],
		"installed_at": Time.get_datetime_string_from_system(true),
		"previous": {"version": old_version, "pack": prev_pack_rel},
	}
	if not _write_current(state):
		# 写 state 失败时删掉新包，保证下次仍能用旧版本启动
		DirAccess.remove_absolute(final_path)
		_download_failed("无法写入 %s" % CURRENT_FILE)
		return

	_local = state
	_log("更新完成：%s → %s，包 %s" % [old_version, version, final_path])
	_update_footer()
	print("[launcher] 更新完成：%s → %s" % [state["previous"]["version"], version])
	_bar.value = 100
	_set_status("已更新到 %s" % version)
	_launch_current_delayed(0.4)


func _download_failed(reason: String) -> void:
	_downloading = false
	_remove_tmp()
	_bar.value = 0
	_manifest_pending = false
	print("[launcher] 更新失败：%s" % reason)
	if _blocking:
		_set_status("更新失败：%s" % reason)
		_set_detail("当前版本已不再受支持，必须完成更新才能进入游戏。请检查网络后重试，或到 %s 手动下载完整包。" % _site_url)
		_show_buttons(true, false, true, false)
		return
	_set_status("更新失败：%s" % reason)
	_set_detail("将使用当前版本 %s 启动；也可到 %s 手动下载最新完整包。" % [_local["version"], _site_url])
	_show_buttons(true, true, true, false)
	_arm_auto_continue(AUTO_CONTINUE_SECONDS, "将使用当前版本 %s 自动启动" % _local["version"])


## 检查/下载失败但可继续：提示后自动用本地版本启动，不阻塞。
func _fallback(message: String) -> void:
	print("[launcher] %s" % message)
	_set_status(message)
	if _blocking:
		_show_buttons(true, false, false, false)
		return
	_set_detail("将使用当前版本 %s 启动。" % _local["version"])
	_show_buttons(false, true, false, false)
	_arm_auto_continue(2.0, "")


# ————————————————————————————— 启动与回滚 —————————————————————————————


func _launch_current_delayed(delay: float) -> void:
	if _check_only:
		# 自测模式：不启动游戏，打印结果后退出
		print("[launcher] --check-only：跳过启动，本地版本 %s" % _local["version"])
		await get_tree().create_timer(delay).timeout
		get_tree().quit(0)
		return
	await get_tree().create_timer(delay).timeout
	_launch_current()


func _launch_current() -> void:
	if _check_only:
		print("[launcher] --check-only：跳过启动，本地版本 %s" % _local["version"])
		get_tree().quit(0)
		return

	var exe_path := _resolve_game_executable()
	var pack_abs := _active_pack_path()
	_log("准备启动：exe=%s pack=%s" % [exe_path, pack_abs])
	if not FileAccess.file_exists(exe_path):
		_show_fatal("找不到游戏本体：%s" % exe_path)
		return
	if not _ensure_active_pack():
		_show_fatal("找不到游戏资源包：%s" % pack_abs)
		return

	# 首次运行（无 current.json）时，把内置包记为当前版本，便于后续比较与回滚
	if not FileAccess.file_exists(_install_dir.path_join(CURRENT_FILE)):
		_write_current({
			"version": _local["version"],
			"pack": _local["pack"],
			"installed_at": Time.get_datetime_string_from_system(true),
			"previous": {},
		})

	# 不能再传 --main-pack：官方导出模板关闭了路径覆盖，传了会立刻 abort。
	# 游戏会自动加载与可执行文件同目录（macOS 为 app 包内）的资源包。
	var pid := OS.create_process(exe_path, [])
	if pid <= 0:
		_log("创建进程失败：%s" % exe_path)
		_show_fatal("无法启动游戏进程：%s" % exe_path)
		return
	_log("已创建进程 pid=%d：%s" % [pid, exe_path])
	print("[launcher] 已启动：%s（资源包 %s）" % [exe_path, pack_abs])

	# 启动后确认子进程没有立刻退出：导出模板参数不兼容、缺资源包等问题
	# 过去都是在这里静默失败（启动器已关闭、玩家看不到任何信息）。
	await get_tree().create_timer(2.0).timeout
	if not OS.is_process_running(pid):
		_log("游戏进程已退出：pid=%d" % pid)
		_show_fatal("游戏启动后立即退出（pid %d）。详情见安装目录下 launcher.log" % pid)
		return
	get_tree().quit(0)


func _perform_rollback() -> void:
	var state := _read_current_file()
	var previous: Dictionary = state.get("previous", {})
	var previous_version: String = str(previous.get("version", ""))
	if previous_version.is_empty():
		_show_fatal("没有可回滚的历史版本")
		return
	var previous_pack: String = str(previous.get("pack", ""))
	if previous_pack.is_empty():
		previous_pack = _default_pack
	if not FileAccess.file_exists(_resolve_pack_abs(previous_pack)):
		_show_fatal("回滚目标不存在：%s" % previous_pack)
		return

	var next_state := {
		"version": previous_version,
		"pack": previous_pack,
		"installed_at": Time.get_datetime_string_from_system(true),
		"previous": {"version": _local["version"], "pack": _local["pack"]},
	}
	if not _write_current(next_state):
		_show_fatal("无法写入 %s" % CURRENT_FILE)
		return
	_local = next_state
	_update_footer()
	print("[launcher] 已回滚到 %s" % previous_version)
	_set_status("已回滚到 %s" % previous_version)
	_launch_current_delayed(0.3)


# ————————————————————————————— 本地状态读写 —————————————————————————————


func _load_local_state() -> Dictionary:
	var state := _read_current_file()
	var version := str(state.get("version", "")).strip_edges()
	if version.is_empty() or not SemVerLib.is_valid(version):
		version = DEFAULT_VERSION
	var pack := str(state.get("pack", "")).strip_edges()
	if pack.is_empty():
		pack = _default_pack
	return {"version": version, "pack": pack, "previous": state.get("previous", {})}


func _read_current_file() -> Dictionary:
	var path := _install_dir.path_join(CURRENT_FILE)
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		print("[launcher] %s 内容无效，按全新安装处理" % CURRENT_FILE)
		return {}
	return data


## 先写临时文件，再重命名覆盖 current.json；原文件保留为 current.json.bak。
func _write_current(state: Dictionary) -> bool:
	var path := _install_dir.path_join(CURRENT_FILE)
	var tmp_path := path + ".tmp"
	var backup_path := path + ".bak"

	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(state, "\t"))
	file.close()

	if FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(backup_path)
	if FileAccess.file_exists(path):
		if DirAccess.rename_absolute(path, backup_path) != OK:
			DirAccess.remove_absolute(tmp_path)
			return false
	if DirAccess.rename_absolute(tmp_path, path) != OK:
		if FileAccess.file_exists(backup_path):
			DirAccess.rename_absolute(backup_path, path)
		return false
	return true


## 游戏本体真正会自动加载的资源包位置。
## 官方导出模板在编译时关闭了命令行路径覆盖，`--main-pack` 会直接 abort
## （"compiled without support for path overrides"），因此只能用游戏自带的
## 「加载可执行文件旁的 pck」这一条路径：
##   Windows：<安装目录>/game.pck（与 game.exe 同级）
##   macOS  ：game.app/Contents/Resources/<可执行文件>.pck（包内导出时的原始位置）
func _active_pack_path() -> String:
	if _is_macos() and _game_exe.ends_with(".app"):
		var res_dir := _install_dir.path_join(_game_exe).path_join("Contents/Resources")
		var preferred := res_dir.path_join(_game_exe.get_basename() + ".pck")
		if FileAccess.file_exists(preferred):
			return preferred
		var names := DirAccess.get_files_at(res_dir)
		for name in names:
			if name.ends_with(".pck"):
				return res_dir.path_join(name)
		return preferred
	return _install_dir.path_join(_default_pack)


## 把 current.json 的 pack 字段解析成真实绝对路径。
## 该字段有两种形态：
##   · 相对路径（packs/1.0.1.pck，初次安装后的状态）；
##   · 仅文件名（game.pck，_ensure_active_pack 归一化后的状态）。
## macOS 下「游戏会自动加载的位置」在 app 包内，单靠拼安装目录会指向不存在的文件，
## 导致「归档旧包」与「回滚」都判定为文件缺失（回滚直接失效）。
func _resolve_pack_abs(pack_rel: String) -> String:
	var direct := _install_dir.path_join(pack_rel)
	if FileAccess.file_exists(direct):
		return direct
	var active := _active_pack_path()
	if pack_rel.get_file() == active.get_file():
		return active
	return direct

## 把 current.json 里选中的包同步到游戏会自动加载的位置，成功后把状态改写成该位置，
## 之后每次启动都走短路分支，不再复制。
func _ensure_active_pack() -> bool:
	var active := _active_pack_path()
	var pack_rel := str(_local.get("pack", "")).strip_edges()
	if pack_rel.is_empty():
		return FileAccess.file_exists(active)
	var selected := _resolve_pack_abs(pack_rel)
	if selected == active:
		return FileAccess.file_exists(active)
	if not FileAccess.file_exists(selected):
		# 选择的包丢失时退回当前已生效的包，至少能进游戏
		return FileAccess.file_exists(active)
	var err := DirAccess.copy_absolute(selected, active)
	if err != OK:
		_log("复制资源包失败（错误码 %d）：%s → %s" % [err, selected, active])
		return false
	_log("已切换资源包：%s（来自 %s）" % [active, selected])
	var state := {
		"version": _local["version"],
		"pack": active.get_file(),
		"installed_at": Time.get_datetime_string_from_system(true),
		"previous": _local.get("previous", {}),
	}
	if _write_current(state):
		_local = state
	return true


# ————————————————————————————— 清单解析 —————————————————————————————


## 解析并校验 version.json；任何必需字段缺失或非法都返回空字典（视为无更新信息）。
func _parse_manifest(body: PackedByteArray) -> Dictionary:
	if body.is_empty() or body.size() > MAX_MANIFEST_BYTES:
		return {}
	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	var raw: Dictionary = data

	for field in REQUIRED_FIELDS:
		if not raw.has(field) or typeof(raw[field]) != TYPE_STRING:
			return {}
		if str(raw[field]).strip_edges().is_empty():
			return {}

	var version := str(raw["version"]).strip_edges()
	if not SemVerLib.is_valid(version):
		return {}
	var pck_sha := str(raw["pck_sha256"]).strip_edges().to_lower()
	if not _is_sha256_hex(pck_sha):
		return {}

	var pck_size := 0
	if raw.has("pck_size"):
		if typeof(raw["pck_size"]) != TYPE_FLOAT and typeof(raw["pck_size"]) != TYPE_INT:
			return {}
		pck_size = int(raw["pck_size"])
		if pck_size < 0:
			return {}

	var manifest := {
		"version": version,
		"pck_url": str(raw["pck_url"]).strip_edges(),
		"pck_sha256": pck_sha,
		"pck_size": pck_size,
		"mandatory": bool(raw.get("mandatory", false)),
		"min_supported": str(raw.get("min_supported", "")).strip_edges(),
		"notes": str(raw.get("notes", "")),
		"published_at": str(raw.get("published_at", "")),
		# 预留：启动器（exe）自身更新，当前版本只做展示与校验，不自动替换
		"exe_url": str(raw.get("exe_url", "")).strip_edges(),
		"exe_sha256": str(raw.get("exe_sha256", "")).strip_edges().to_lower(),
	}
	if not manifest["exe_sha256"].is_empty() and not _is_sha256_hex(manifest["exe_sha256"]):
		manifest["exe_sha256"] = ""

	# 两个平台导出的 pck 纹理压缩不同（Windows 走 S3TC/BPTC，macOS 走 ETC2/ASTC），
	# 清单可用 pck_url_macos / pck_sha256_macos / pck_size_macos 单独覆盖；
	# 顶层的 pck_url/pck_sha256/pck_size 始终保留为 Windows（默认）取值。
	var suffix := "_macos" if _is_macos() else "_windows"
	var url_key := "pck_url" + suffix
	if raw.has(url_key) and typeof(raw[url_key]) == TYPE_STRING and not str(raw[url_key]).strip_edges().is_empty():
		manifest["pck_url"] = str(raw[url_key]).strip_edges()
	var sha_key := "pck_sha256" + suffix
	if raw.has(sha_key) and typeof(raw[sha_key]) == TYPE_STRING:
		var platform_sha := str(raw[sha_key]).strip_edges().to_lower()
		if _is_sha256_hex(platform_sha):
			manifest["pck_sha256"] = platform_sha
	var size_key := "pck_size" + suffix
	if raw.has(size_key) and (typeof(raw[size_key]) == TYPE_FLOAT or typeof(raw[size_key]) == TYPE_INT):
		var platform_size := int(raw[size_key])
		if platform_size >= 0:
			manifest["pck_size"] = platform_size
	return manifest


# ————————————————————————————— 工具函数 —————————————————————————————


## 安全基线：只允许 HTTPS；仅为本地联调放行 localhost。
static func _is_allowed_url(url: String) -> bool:
	if url.begins_with("https://"):
		return true
	return url.begins_with("http://127.0.0.1") or url.begins_with("http://localhost")


static func _is_sha256_hex(text: String) -> bool:
	if text.length() != 64:
		return false
	for i in text.length():
		var code := text.unicode_at(i)
		if not ((code >= 48 and code <= 57) or (code >= 97 and code <= 102)):
			return false
	return true


static func _file_size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return -1
	var size := file.get_length()
	file.close()
	return size


## 分块计算 SHA-256，避免把整个 pck 读进内存。
static func _sha256_file(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	const CHUNK := 1 << 20
	while not file.eof_reached():
		var chunk := file.get_buffer(CHUNK)
		if chunk.is_empty():
			break
		context.update(chunk)
	file.close()
	return context.finish().hex_encode()


static func _http_result_text(result: int) -> String:
	match result:
		HTTPRequest.RESULT_SUCCESS:
			return "成功"
		HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH:
			return "分块长度不一致"
		HTTPRequest.RESULT_CANT_CONNECT:
			return "无法连接"
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "无法解析域名"
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "连接错误"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS 握手失败"
		HTTPRequest.RESULT_NO_RESPONSE:
			return "服务器无响应"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "响应体过大"
		HTTPRequest.RESULT_REQUEST_FAILED:
			return "请求失败"
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN:
			return "无法写入下载文件"
		HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "下载写入失败"
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "重定向次数过多"
		HTTPRequest.RESULT_TIMEOUT:
			return "请求超时"
	return "错误码 %d" % result


func _resolve_install_dir() -> String:
	if not _dir_override.is_empty():
		return _dir_override.simplify_path()
	if OS.has_feature("editor"):
		# 编辑器内运行时落到 user://，避免污染工程目录
		return ProjectSettings.globalize_path("user://dev_install")
	var exe := OS.get_executable_path()
	# macOS：可执行文件位于 Xxx.app/Contents/MacOS/ 内，安装目录是 .app 的上一级
	if _is_macos() and exe.find(".app/Contents/MacOS/") != -1:
		return exe.get_base_dir().get_base_dir().get_base_dir().get_base_dir()
	return exe.get_base_dir()


func _is_macos() -> bool:
	return OS.get_name() == "macOS"


# ————————————————————————————— 诊断日志 —————————————————————————————


## 启动失败时玩家只有启动器界面，过去没有任何可回传的信息。
## 这里把关键步骤写到安装目录的 launcher.log（每次启动覆盖，最多 64 KB）。
func _init_log() -> void:
	_log_path = _install_dir.path_join("launcher.log")
	var file := FileAccess.open(_log_path, FileAccess.WRITE)
	if file == null:
		_log_path = ""
		return
	file.store_line("=== 英语刷题跑酷 启动器日志 %s ===" % Time.get_datetime_string_from_system(true))
	file.close()


func _log(text: String) -> void:
	if _log_path.is_empty():
		return
	if FileAccess.get_file_as_bytes(_log_path).size() > 64 * 1024:
		return
	var file := FileAccess.open(_log_path, FileAccess.READ_WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line("[%s] %s" % [Time.get_datetime_string_from_system(true), text])
	file.close()


## 游戏本体可执行文件：Windows 为 game.exe，macOS 为 game.app/Contents/MacOS/<可执行文件>。
func _resolve_game_executable() -> String:
	var target := _install_dir.path_join(_game_exe)
	if not _game_exe.ends_with(".app"):
		return target
	var macos_dir := target.path_join("Contents/MacOS")
	var preferred := macos_dir.path_join(_game_exe.get_basename())
	if FileAccess.file_exists(preferred):
		return preferred
	for name in DirAccess.get_files_at(macos_dir):
		if name.begins_with(".") or name.ends_with(".dylib"):
			continue
		return macos_dir.path_join(name)
	return preferred


func _parse_cmdline() -> void:
	var args: Array = []
	args.append_array(OS.get_cmdline_args())
	args.append_array(OS.get_cmdline_user_args())
	for arg in args:
		var text := str(arg)
		if text.begins_with("--feed="):
			_manifest_url = text.substr(7).strip_edges()
		elif text.begins_with("--dir="):
			_dir_override = text.substr(6).strip_edges()
		elif text == "--check-only":
			_check_only = true
		elif text == "--skip-update":
			_skip_update = true
		elif text == "--rollback":
			_rollback = true


func _cleanup_http() -> void:
	if _http != null:
		_http.queue_free()
		_http = null


func _cleanup_download() -> void:
	if _dl != null:
		_dl.queue_free()
		_dl = null


func _remove_tmp() -> void:
	if not _dl_tmp_path.is_empty() and FileAccess.file_exists(_dl_tmp_path):
		DirAccess.remove_absolute(_dl_tmp_path)


# ————————————————————————————— 自动继续倒计时 —————————————————————————————


func _arm_auto_continue(seconds: float, message: String) -> void:
	if _check_only:
		_launch_current()
		return
	_auto_continue = seconds
	if not message.is_empty():
		_detail.text = "%s（%d 秒）" % [message, int(seconds)]


func _cancel_auto_continue() -> void:
	_auto_continue = -1.0


func _poll_auto_continue(delta: float) -> void:
	if _auto_continue < 0.0:
		return
	_auto_continue -= delta
	if _auto_continue <= 0.0:
		_auto_continue = -1.0
		_launch_current()


# ————————————————————————————— UI —————————————————————————————


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var window := get_window()
	if window != null:
		window.title = "英语刷题跑酷 · 启动器"

	var background := ColorRect.new()
	background.color = Color(0.06, 0.08, 0.13, 1.0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)

	var title := Label.new()
	title.text = "英语刷题跑酷"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.96, 0.78, 0.36))
	box.add_child(title)

	_status = Label.new()
	_status.text = "准备中…"
	_status.add_theme_font_size_override("font_size", 17)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)

	_detail = Label.new()
	_detail.text = ""
	_detail.add_theme_font_size_override("font_size", 13)
	_detail.add_theme_color_override("font_color", Color(0.62, 0.68, 0.8))
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.custom_minimum_size = Vector2(0, 46)
	box.add_child(_detail)

	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 100.0
	_bar.value = 0.0
	_bar.show_percentage = true
	_bar.custom_minimum_size = Vector2(0, 22)
	box.add_child(_bar)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	_footer = Label.new()
	_footer.add_theme_font_size_override("font_size", 12)
	_footer.add_theme_color_override("font_color", Color(0.5, 0.56, 0.68))
	box.add_child(_footer)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)

	_retry_btn = _make_button("重试")
	_retry_btn.pressed.connect(_on_retry_pressed)
	row.add_child(_retry_btn)

	_manual_btn = _make_button("手动下载")
	_manual_btn.pressed.connect(_on_manual_pressed)
	row.add_child(_manual_btn)

	_skip_btn = _make_button("使用当前版本")
	_skip_btn.pressed.connect(_on_skip_pressed)
	row.add_child(_skip_btn)

	_close_btn = _make_button("退出")
	_close_btn.pressed.connect(func() -> void: get_tree().quit(0))
	row.add_child(_close_btn)

	_hide_buttons()


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(118, 34)
	return button


func _hide_buttons() -> void:
	_retry_btn.visible = false
	_skip_btn.visible = false
	_manual_btn.visible = false
	_close_btn.visible = false


func _show_buttons(retry: bool, skip: bool, manual: bool, close: bool) -> void:
	_retry_btn.visible = retry
	_skip_btn.visible = skip
	_manual_btn.visible = manual
	_close_btn.visible = close


func _set_status(text: String) -> void:
	_status.text = text


func _set_detail(text: String) -> void:
	_detail.text = text


func _update_footer() -> void:
	_footer.text = "当前版本 %s · 安装目录 %s" % [_local.get("version", DEFAULT_VERSION), _install_dir]


func _show_fatal(message: String) -> void:
	_log("致命错误：%s" % message)
	print("[launcher] %s" % message)
	_set_status(message)
	_set_detail("请确认启动器与游戏文件在同一目录，或联系发行方。")
	_hide_buttons()
	_close_btn.visible = true


func _on_retry_pressed() -> void:
	_cancel_auto_continue()
	_hide_buttons()
	_bar.value = 0
	if _remote.is_empty():
		_request_manifest()
	else:
		_start_download()


func _on_skip_pressed() -> void:
	_cancel_auto_continue()
	_hide_buttons()
	_set_status("使用当前版本 %s 启动…" % _local["version"])
	_launch_current_delayed(0.2)


func _on_manual_pressed() -> void:
	var url: String = str(_remote.get("pck_url", ""))
	if url.is_empty():
		return
	OS.shell_open(url)
