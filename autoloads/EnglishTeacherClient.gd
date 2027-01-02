extends Node

## AI 英语老师 HTTP 客户端（autoload 单例：EnglishTeacherClient）。
##
## 对接自建服务 https://englishaiteacher.traesite.cn（OpenAI chat.completion 兼容）：
## - POST /v1/chat/completions 需要 Authorization: Bearer <KEY>；
## - GET /v1/models、GET /health 不需要鉴权；
## - 服务端只取最后一条 role=user，自带「小英老师」人设，所以这里不发送 system 提示词。
##
## 关键约束（详见 README「AI 英语老师」）：
## 1. 服务是单序列推理：本客户端内部用「单飞行 + 队列」保证同一时刻只有一个对话请求。
## 2. 冷启动 503 model_warming：轮询 /health 显示「老师正在准备中…」，并以 retry_after 重试，
##    最多 30 次；模型 ready 后自动续发原问题。
## 3. 网关 504 request_timeout：把 max_tokens 从 160 降到 96 再试一次，仍失败给友好提示。
## 4. 客户端 40 秒超时（HTTPRequest.timeout + 单调时钟兜底）。
## 5. API Key 不写进仓库：读取顺序为 环境变量 CHAT_API_KEY → 安装目录 / user:// 配置。
##
## 两种调用方式（推荐界面用信号，异步流程用 await）：
##   var res: Dictionary = await EnglishTeacherClient.ask_async("What's the past tense of go?")
##   EnglishTeacherClient.ask("...")  # 结果通过 reply_ready / request_failed 信号返回
##
## 注意：不声明 class_name —— Godot 4 禁止 class_name 与 autoload 单例同名。

## 一次提问完成（成功）。meta 含 truncated / finish_reason / usage 等。
signal reply_ready(job_id: int, text: String, meta: Dictionary)
## 一次提问失败；message 已经是可直接展示给学生的中文提示。
signal request_failed(job_id: int, message: String, meta: Dictionary)
## 进度提示（思考中 / 预热进度 / 重试）。text 为空表示可以清除。
signal status_changed(job_id: int, text: String, progress: Dictionary)
## 健康检查结果（probe_health / 预热轮询时发出）。
signal health_updated(health: Dictionary)
## 重新读取配置后发出。
signal config_changed(configured: bool)

## 服务基址。可被环境变量 CHAT_API_URL / 配置文件 [server] base_url / 项目设置覆盖。
const BASE_URL_DEFAULT := "https://englishaiteacher.traesite.cn"
const CHAT_PATH := "/v1/chat/completions"
const HEALTH_PATH := "/health"

## 模型与采样参数：max_tokens 固定 ≤160（服务端硬上限 320），温度 0.6。
const MODEL := "english-teacher"
const DEFAULT_MAX_TOKENS := 160
## 504 超时后降 token 重试一次。
const RETRY_MAX_TOKENS := 96
const TEMPERATURE := 0.6

## 网关约 30 秒超时；客户端留 10 秒余量。
const CLIENT_TIMEOUT := 40.0
## HTTPRequest 的 timeout 在个别平台可能不触发，用单调时钟兜底。
const HARD_TIMEOUT_EXTRA := 2.0
## 预热轮询 / 重试参数。
const WARMUP_RETRY_SEC := 10.0
const WARMUP_MAX_ATTEMPTS := 30
const HEALTH_POLL_SEC := 2.5
const HEALTH_TIMEOUT := 8.0

const ENV_KEY := "CHAT_API_KEY"
const ENV_BASE_URL := "CHAT_API_URL"
const CONFIG_FILE := "user://ai_teacher.cfg"
const EXE_CONFIG_NAME := "ai_teacher.cfg"

const TIMEOUT_HINT := "老师想得有点久，请再说一次～"
const EMPTY_HINT := "老师这次没来得及说完，请再问一次～"

## 单个提问任务。finished 让 ask_async() 可以 await，且天然支持多个并发调用方排队。
class Job:
	signal finished(result: Dictionary)

	var id: int = 0
	var prompt: String = ""
	var context: String = ""
	var max_tokens: int = 160
	var timeout_retried: bool = false
	var warmup_attempts: int = 0
	var warming: bool = false
	var in_flight: bool = false
	var started_msec: int = 0
	var next_retry_msec: int = 0
	## 返回空内容时补一句短指令重试（只重试一次，见 _handle_ok）。
	var empty_retried: bool = false
	var prompt_suffix: String = ""

var _base_url: String = BASE_URL_DEFAULT
var _api_key: String = ""
var _key_source: String = ""

var _queue: Array = []
var _current: Job = null
var _job_seq: int = 0
var _pump_scheduled: bool = false

var _chat_http: HTTPRequest
var _health_http: HTTPRequest
## 每次发请求递增；迟到 / 被取消的响应靠它丢弃。
var _chat_token: int = 0
## 当前挂在 request_completed 上的一次性回调；换请求 / 取消前必须摘掉，避免连接堆积。
var _chat_callback: Callable = Callable()
var _health_pending: bool = false
var _health_last: Dictionary = {}
var _health_accum: float = 0.0

func _ready() -> void:
	_base_url = _resolve_base_url()
	_api_key = _resolve_api_key()
	_build_http()
	_configure_proxy()
	set_process(true)

func _build_http() -> void:
	_chat_http = HTTPRequest.new()
	_chat_http.name = "ChatHTTP"
	_chat_http.timeout = CLIENT_TIMEOUT
	_chat_http.body_size_limit = 256 * 1024
	add_child(_chat_http)

	_health_http = HTTPRequest.new()
	_health_http.name = "HealthHTTP"
	_health_http.timeout = HEALTH_TIMEOUT
	_health_http.body_size_limit = 64 * 1024
	add_child(_health_http)

## ── 公开 API ──────────────────────────────────────────────────────

## 是否已配置 API Key（缺失时界面应降级提示，而不是发请求）。
func is_configured() -> bool:
	return not _api_key.is_empty()

## 当前服务基址（不含末尾斜杠）。
func base_url() -> String:
	return _base_url

## Key 来源说明（不含 key 本身，可安全展示）。
func key_source() -> String:
	if _key_source.is_empty():
		return "未配置"
	if _key_source.begins_with("user://"):
		return "配置文件 %s" % ProjectSettings.globalize_path(_key_source)
	if _key_source.begins_with("/") or _key_source.contains(":\\"):
		return "配置文件 %s" % _key_source
	return _key_source

## 缺 key 时的可操作提示（含 user:// 配置文件的真实路径）。
func missing_key_hint() -> String:
	return "AI 老师还没配置密钥。请设置环境变量 CHAT_API_KEY，或在 %s 写入 [auth] api_key=… 后点击「重新读取配置」。" % \
		ProjectSettings.globalize_path(CONFIG_FILE)

## 重新读取环境变量 / 配置文件（导出后放置 ai_teacher.cfg 或设置环境变量后可热加载）。
func reload_config() -> bool:
	_base_url = _resolve_base_url()
	_api_key = _resolve_api_key()
	_configure_proxy()
	config_changed.emit(not _api_key.is_empty())
	return not _api_key.is_empty()

## 入队一条提问，结果通过 reply_ready / request_failed 信号返回。
## [param context] 会拼在用户输入之前（用于「点评我的学习」这类带数据的提示词）。
## 返回任务 id，可用于 filter 信号或 cancel()。
func ask(prompt: String, context: String = "") -> int:
	var job := _make_job(prompt, context)
	_queue.append(job)
	_pump()
	return job.id

## 入队并等待结果：{ok, text, error, meta, id}。
## 典型用法：var res: Dictionary = await EnglishTeacherClient.ask_async("...")
func ask_async(prompt: String, context: String = "") -> Dictionary:
	var job := _make_job(prompt, context)
	_queue.append(job)
	_pump()
	return await job.finished

## 取消一个尚未完成的任务（关闭 AI 标签页 / 点「新对话」时用）。
func cancel(job_id: int) -> void:
	if _current != null and _current.id == job_id:
		var job := _current
		if job.in_flight:
			# 先让迟到回调失效并摘掉一次性连接，再取消底层请求。
			_chat_token += 1
			_drop_chat_callback()
			_chat_http.cancel_request()
		_fail(job, "已取消这次提问。", {"reason": "canceled"})
		return
	for i in range(_queue.size()):
		if int(_queue[i].id) == job_id:
			# 排队中的任务也要回一个结果，否则 await ask_async() 会永久悬挂。
			var queued: Job = _queue[i]
			_queue.remove_at(i)
			var result := {"ok": false, "id": queued.id, "text": "", "error": "已取消这次提问。",
				"meta": {"reason": "canceled"}}
			queued.finished.emit(result)
			return

## 当前排队 / 进行中的任务数（自测与调试用）。
func queue_size() -> int:
	return _queue.size() + (1 if _current != null else 0)

## 当前任务 id（无任务为 -1）。
func current_job_id() -> int:
	return _current.id if _current != null else -1

## 主动健康检查：结果通过 health_updated 发出（GET /health 不需要鉴权）。
func probe_health() -> void:
	var health: Dictionary = await _health_get()
	health_updated.emit(health)

func last_health() -> Dictionary:
	return _health_last

## ── 队列与请求 ────────────────────────────────────────────────────

func _make_job(prompt: String, context: String) -> Job:
	_job_seq += 1
	var job := Job.new()
	job.id = _job_seq
	job.prompt = prompt.strip_edges()
	job.context = context.strip_edges()
	job.max_tokens = DEFAULT_MAX_TOKENS
	return job

func _pump() -> void:
	if _current != null or _queue.is_empty() or _pump_scheduled:
		return
	# 延迟一帧启动：ask_async() 的 await 先挂上，再发请求，避免同步完成时丢信号。
	_pump_scheduled = true
	call_deferred("_start_next")

func _start_next() -> void:
	_pump_scheduled = false
	if _current != null or _queue.is_empty():
		return
	_current = _queue.pop_front()
	_start_current()

func _start_current() -> void:
	var job := _current
	if job == null:
		return
	if not is_configured():
		_fail(job, missing_key_hint(), {"reason": "no_key"})
		return
	if job.prompt.is_empty():
		_fail(job, "请先输入想对老师说的话。", {"reason": "empty_prompt"})
		return
	job.max_tokens = DEFAULT_MAX_TOKENS
	job.timeout_retried = false
	job.warmup_attempts = 0
	job.warming = false
	job.empty_retried = false
	job.prompt_suffix = ""
	_send_chat(job)

func _send_chat(job: Job) -> void:
	if job != _current:
		return
	var err := _dispatch(job)
	if err == OK:
		_emit_status(job, "老师正在思考…", {"max_tokens": job.max_tokens})
	elif err == ERR_BUSY:
		# 上一次请求刚被取消 / 超时，底层 HTTPRequest 还在收尾：稍后重发。
		_retry_send_soon(job.id)
	else:
		_fail(job, "无法连接 AI 老师服务（错误码 %d），请检查网络后再试。" % err,
			{"reason": "transport", "err": err})

## 这次请求要发的 JSON（空内容重试时 prompt_suffix 会补一句短指令）。
func _payload_for(job: Job) -> Dictionary:
	var content := job.prompt + job.prompt_suffix
	if not job.context.is_empty():
		content = "%s\n\n%s" % [job.context, content]
	return {
		"model": MODEL,
		"messages": [{"role": "user", "content": content}],
		"max_tokens": job.max_tokens,
		"temperature": TEMPERATURE,
	}

## 真正发出一次对话请求：挂一次性回调 → request()。返回 Error（ERR_BUSY 表示底层仍未空闲）。
func _dispatch(job: Job) -> int:
	_chat_token += 1
	var token := _chat_token
	var callback := _on_chat_completed.bind(token, job.id)
	_drop_chat_callback()
	_chat_callback = callback
	_chat_http.request_completed.connect(callback, CONNECT_ONE_SHOT)
	job.in_flight = true
	job.started_msec = Time.get_ticks_msec()
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Authorization: Bearer %s" % _api_key,
	])
	var err := _chat_http.request(_base_url + CHAT_PATH, headers, HTTPClient.METHOD_POST,
		JSON.stringify(_payload_for(job)))
	if err != OK:
		_drop_chat_callback()
		job.in_flight = false
	return err

## 底层 HTTPRequest 被占用时按真实时间重试（headless 下帧率不可靠，不能用帧数计时）：
## 2.5s 仍占用就重建 HTTPRequest 节点（取消 / 超时后旧连接可能卡住），5s 仍失败才报错。
func _retry_send_soon(job_id: int) -> void:
	var started := Time.get_ticks_msec()
	var rebuilt := false
	while true:
		await get_tree().process_frame
		if _current == null or _current.id != job_id or _current.in_flight:
			return
		var elapsed := Time.get_ticks_msec() - started
		if elapsed > 5000:
			_fail(_current, "老师这边有点忙，请稍后再问一次。", {"reason": "busy_local"})
			return
		if elapsed > 2500 and not rebuilt:
			rebuilt = true
			_rebuild_chat_http()
		# 底层还没回到空闲就先不发：直接 request() 会刷一堆 ERR_BUSY 报错。
		if _chat_http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
			continue
		var err := _dispatch(_current)
		if err == OK:
			_emit_status(_current, "老师正在思考…", {"max_tokens": _current.max_tokens})
			return
		if err != ERR_BUSY:
			_fail(_current, "无法连接 AI 老师服务（错误码 %d），请检查网络后再试。" % err,
				{"reason": "transport", "err": err})
			return

## 重建对话用 HTTPRequest：旧节点取消 / 超时后可能长期处于 busy，换新节点最稳。
func _rebuild_chat_http() -> void:
	_drop_chat_callback()
	if _chat_http != null:
		_chat_http.queue_free()
		_chat_http = null
	_chat_http = HTTPRequest.new()
	_chat_http.name = "ChatHTTP"
	_chat_http.timeout = CLIENT_TIMEOUT
	_chat_http.body_size_limit = 256 * 1024
	add_child(_chat_http)
	_configure_proxy()

## 摘掉挂在 request_completed 上的一次性回调（换请求 / 取消 / 发送失败时都要清）。
func _drop_chat_callback() -> void:
	if not _chat_callback.is_valid():
		return
	if _chat_http != null and _chat_http.request_completed.is_connected(_chat_callback):
		_chat_http.request_completed.disconnect(_chat_callback)
	_chat_callback = Callable()

func _on_chat_completed(result: int, response_code: int, _headers: PackedStringArray,
		body: PackedByteArray, token: int, job_id: int) -> void:
	# 迟到 / 被取消的响应直接丢弃。
	if token != _chat_token:
		return
	_chat_callback = Callable()
	if _current == null or _current.id != job_id:
		return
	var job := _current
	job.in_flight = false

	if result != HTTPRequest.RESULT_SUCCESS:
		if result == HTTPRequest.RESULT_TIMEOUT:
			_fail(job, TIMEOUT_HINT, {"reason": "timeout"})
		else:
			_fail(job, "连不上 AI 老师服务，请检查网络后再试。",
				{"reason": "transport", "result": result})
		return

	var data := _parse_json(body)
	match response_code:
		200:
			_handle_ok(job, data)
		503:
			_handle_warming(job, data)
		504:
			_handle_server_timeout(job)
		401, 403:
			_fail(job, "AI 老师服务鉴权失败，请检查 CHAT_API_KEY 配置。",
				{"reason": "auth", "code": response_code})
		429:
			_fail(job, "老师正在回答别的问题，请稍等一下再问。",
				{"reason": "busy", "code": response_code})
		_:
			_fail(job, "老师暂时不在线（HTTP %d），请稍后再试。" % response_code,
				{"reason": "http", "code": response_code})

## 200：取 choices[0].message.content，trim 后返回；空内容 / 截断都容错。
func _handle_ok(job: Job, data: Dictionary) -> void:
	var choices: Array = []
	if typeof(data.get("choices")) == TYPE_ARRAY:
		choices = data["choices"]
	if choices.is_empty():
		_fail(job, EMPTY_HINT, {"reason": "empty", "code": 200})
		return
	var choice: Dictionary = {}
	if typeof(choices[0]) == TYPE_DICTIONARY:
		choice = choices[0]
	var message: Dictionary = {}
	if typeof(choice.get("message")) == TYPE_DICTIONARY:
		message = choice["message"]

	# 服务端回复可能以 "\n\n" 开头，展示前统一 trim。
	var text := str(message.get("content", "")).strip_edges()
	var finish_reason := str(choice.get("finish_reason", ""))
	var truncated := finish_reason == "length" or finish_reason == "max_tokens"
	if text.is_empty():
		# 模型跑飞 / 被截断时服务端可能返回空 content（实测中文短句偶发，completion 顶到上限）。
		# 这里补一句短指令、并把 max_tokens 降到 96 重试一次，仍为空才把提示交回给玩家。
		if not job.empty_retried:
			job.empty_retried = true
			job.prompt_suffix = "。Answer in one short sentence."
			job.max_tokens = RETRY_MAX_TOKENS
			_emit_status(job, "老师刚才没说完，正在再问一次…", {"retry": "empty"})
			_send_chat(job)
			return
		_fail(job, EMPTY_HINT,
			{"reason": "empty", "truncated": truncated, "finish_reason": finish_reason, "code": 200})
		return

	var meta := {"truncated": truncated, "finish_reason": finish_reason}
	if typeof(data.get("usage")) == TYPE_DICTIONARY:
		meta["usage"] = data["usage"]
	_finish_ok(job, text, meta)

## 503：模型冷启动下载 / 加载中，转入预热等待（轮询 /health + 按 retry_after 重试）。
func _handle_warming(job: Job, data: Dictionary) -> void:
	var err: Dictionary = {}
	if typeof(data.get("error")) == TYPE_DICTIONARY:
		err = data["error"]
	var kind := str(err.get("type", ""))
	if kind != "model_warming":
		# 不是「模型预热中」的 503（例如网关 / 维护页）不要拖进 30 次轮询，直接给提示。
		var detail := str(err.get("message", "")).strip_edges()
		if detail.is_empty():
			detail = "HTTP 503"
		_fail(job, "老师暂时不在线（%s），请稍后再试。" % detail,
			{"reason": "unavailable", "code": 503})
		return
	var phase := str(err.get("phase", "downloading"))
	if phase == "error":
		_fail(job, "老师加载模型时出错了，请稍后再试。", {"reason": "model_error", "code": 503})
		return
	var received := int(err.get("received_bytes", 0))
	var total := int(err.get("total_bytes", 0))
	var retry_after := float(err.get("retry_after_seconds", WARMUP_RETRY_SEC))
	_begin_warmup(job, phase, received, total, retry_after)

func _begin_warmup(job: Job, phase: String, received: int, total: int,
		retry_after: float) -> void:
	if job != _current:
		return
	if job.warmup_attempts >= WARMUP_MAX_ATTEMPTS:
		_fail(job, "老师准备得太久了，请稍后再打开 AI 老师试试。",
			{"reason": "warming_timeout", "attempts": job.warmup_attempts})
		return
	job.warming = true
	job.in_flight = false
	job.warmup_attempts += 1
	var interval := clampf(retry_after if retry_after > 0.0 else WARMUP_RETRY_SEC, 3.0, 30.0)
	job.next_retry_msec = Time.get_ticks_msec() + int(interval * 1000.0)
	_health_accum = 0.0
	_emit_warmup_status(job, phase, received, total)
	# 立即探一次健康，之后由 _process 周期性轮询。
	_poll_health(job.id)

## 504：若模型还没 ready 就继续预热；若已 ready 则把 max_tokens 降到 96 重试一次。
func _handle_server_timeout(job: Job) -> void:
	var health: Dictionary = await _health_get()
	if job != _current:
		return
	if not health.is_empty() and not bool(health.get("loaded", false)):
		var model: Dictionary = {}
		if typeof(health.get("model")) == TYPE_DICTIONARY:
			model = health["model"]
		_begin_warmup(job, str(model.get("phase", "downloading")),
			int(model.get("received_bytes", 0)), int(model.get("total_bytes", 0)),
			WARMUP_RETRY_SEC)
		return
	if not job.timeout_retried:
		job.timeout_retried = true
		job.max_tokens = RETRY_MAX_TOKENS
		_emit_status(job, "老师想得有点久，正在再试一次…", {"max_tokens": RETRY_MAX_TOKENS})
		_send_chat(job)
		return
	_fail(job, TIMEOUT_HINT, {"reason": "timeout", "code": 504})

## ── 预热轮询 / 健康检查 ───────────────────────────────────────────

func _process(delta: float) -> void:
	var job := _current
	if job == null:
		return
	# 客户端硬超时兜底（HTTPRequest.timeout 之外的保险）。
	if job.in_flight:
		if Time.get_ticks_msec() - job.started_msec >= int((CLIENT_TIMEOUT + HARD_TIMEOUT_EXTRA) * 1000.0):
			_chat_token += 1
			_drop_chat_callback()
			_chat_http.cancel_request()
			_fail(job, TIMEOUT_HINT, {"reason": "client_timeout"})
		return
	if not job.warming:
		return

	_health_accum += delta
	if _health_accum >= HEALTH_POLL_SEC:
		_health_accum = 0.0
		_poll_health(job.id)

	# 到点重试：若健康检查已发现 ready，会走 _resume_from_warmup()，这里不会重复发。
	# 次数只在 _begin_warmup（真正收到一次 503）里累加，保证上限约 30 个预热周期。
	if job.warming and not job.in_flight and Time.get_ticks_msec() >= job.next_retry_msec:
		if job.warmup_attempts >= WARMUP_MAX_ATTEMPTS:
			_fail(job, "老师准备得太久了，请稍后再打开 AI 老师试试。",
				{"reason": "warming_timeout", "attempts": job.warmup_attempts})
			return
		_send_chat(job)

func _poll_health(job_id: int) -> void:
	var health: Dictionary = await _health_get()
	if _current == null or _current.id != job_id:
		return
	health_updated.emit(health)
	if health.is_empty():
		return
	var job := _current
	var loaded := bool(health.get("loaded", false))
	var model: Dictionary = {}
	if typeof(health.get("model")) == TYPE_DICTIONARY:
		model = health["model"]
	var phase := str(model.get("phase", "downloading"))
	var received := int(model.get("received_bytes", 0))
	var total := int(model.get("total_bytes", 0))
	if loaded:
		if not job.in_flight:
			_resume_from_warmup(job)
	else:
		_emit_warmup_status(job, phase, received, total)

func _resume_from_warmup(job: Job) -> void:
	job.warming = false
	_health_accum = 0.0
	job.max_tokens = DEFAULT_MAX_TOKENS
	_emit_status(job, "老师准备好了，正在回答…", {})
	_send_chat(job)

func _health_get() -> Dictionary:
	if _health_http == null:
		return {}
	if _health_pending:
		# 已有健康请求在飞：短暂等待后返回上次结果，避免并发打爆接口。
		for i in 6:
			await get_tree().create_timer(0.2).timeout
			if not _health_pending:
				break
		return _health_last
	_health_pending = true
	var err := _health_http.request(_base_url + HEALTH_PATH, PackedStringArray(),
		HTTPClient.METHOD_GET)
	if err != OK:
		_health_pending = false
		return {}
	var response: Array = await _health_http.request_completed
	_health_pending = false
	if response.size() < 4:
		return {}
	if int(response[0]) != HTTPRequest.RESULT_SUCCESS or int(response[1]) != 200:
		return {}
	var body: PackedByteArray = response[3]
	var data := _parse_json(body)
	_health_last = data
	return data

## ── 完成 / 失败 / 状态 ────────────────────────────────────────────

func _finish_ok(job: Job, text: String, meta: Dictionary) -> void:
	if job != _current:
		return
	job.warming = false
	_current = null
	var result := {"ok": true, "id": job.id, "text": text, "error": "", "meta": meta}
	reply_ready.emit(job.id, text, meta)
	job.finished.emit(result)
	_pump()

func _fail(job: Job, message: String, meta: Dictionary) -> void:
	if job != _current:
		return
	job.warming = false
	_current = null
	var result := {"ok": false, "id": job.id, "text": "", "error": message, "meta": meta}
	request_failed.emit(job.id, message, meta)
	job.finished.emit(result)
	_pump()

func _emit_status(job: Job, text: String, progress: Dictionary) -> void:
	status_changed.emit(job.id, text, progress)

func _emit_warmup_status(job: Job, phase: String, received: int, total: int) -> void:
	var percent := -1
	if total > 0:
		percent = clampi(int(round(float(received) * 100.0 / float(total))), 0, 100)
	var phase_text := "正在准备"
	match phase:
		"downloading":
			phase_text = "正在下载"
		"loading":
			phase_text = "正在加载"
		"ready":
			phase_text = "马上就好"
	var text := "老师正在准备中… %s" % phase_text
	if percent >= 0:
		text += " %d%%" % percent
	_emit_status(job, text, {
		"phase": phase,
		"received_bytes": received,
		"total_bytes": total,
		"percent": percent,
		"attempt": job.warmup_attempts,
	})

## ── 配置解析（Key 绝不写入日志）───────────────────────────────────

func _resolve_base_url() -> String:
	var env := OS.get_environment(ENV_BASE_URL).strip_edges()
	if not env.is_empty():
		return _normalize_url(env)
	var paths := _config_paths()
	for i in range(paths.size() - 1, -1, -1):
		var value := _config_value(paths[i], "server", "base_url")
		if not value.is_empty():
			return _normalize_url(value)
	var setting := str(ProjectSettings.get_setting("ai_teacher/base_url", "")).strip_edges()
	if not setting.is_empty():
		return _normalize_url(setting)
	return BASE_URL_DEFAULT

func _resolve_api_key() -> String:
	var env := OS.get_environment(ENV_KEY).strip_edges()
	if not env.is_empty():
		_key_source = "环境变量 %s" % ENV_KEY
		return env
	var paths := _config_paths()
	for i in range(paths.size() - 1, -1, -1):
		var key := _config_value(paths[i], "auth", "api_key")
		if not key.is_empty():
			_key_source = paths[i]
			return key
	_key_source = ""
	return ""

## 配置候选路径（优先级从低到高）：安装目录上层 → 安装目录 → user://。
## 上层目录用于 macOS .app（可执行文件在 Contents/MacOS 内）。
func _config_paths() -> Array[String]:
	var paths: Array[String] = []
	var exe_dir := OS.get_executable_path().get_base_dir()
	paths.append(exe_dir.path_join("..").path_join("..").simplify_path().path_join(EXE_CONFIG_NAME))
	paths.append(exe_dir.path_join("..").simplify_path().path_join(EXE_CONFIG_NAME))
	paths.append(exe_dir.path_join(EXE_CONFIG_NAME))
	paths.append(CONFIG_FILE)
	return paths

## 读一个配置项：同时兼容扁平 key=value（随包分发的 ai_teacher.cfg 就是两行）与
## [section] 段落写法（user:// 手写配置）。不用 ConfigFile：它对未加引号的 URL
## （base_url=https://…）会解析失败并往日志里刷一条错误。
func _config_value(path: String, section: String, key: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var text := file.get_as_text()
	file.close()
	var current := ""
	for raw_line in text.split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#") or line.begins_with(";"):
			continue
		if line.begins_with("[") and line.ends_with("]"):
			current = line.substr(1, line.length() - 2).strip_edges()
			continue
		var eq := line.find("=")
		if eq <= 0:
			continue
		# 段落写法下只认对应段落；扁平写法（无段落）则所有行都算。
		if not current.is_empty() and current != section:
			continue
		if line.substr(0, eq).strip_edges() != key:
			continue
		var value := line.substr(eq + 1).strip_edges()
		if value.length() >= 2 and value.begins_with("\"") and value.ends_with("\""):
			value = value.substr(1, value.length() - 2)
		return value
	return ""

func _normalize_url(url: String) -> String:
	var value := url.strip_edges()
	while value.ends_with("/"):
		value = value.substr(0, value.length() - 1)
	return value

## 可选代理支持：企业网络 / 沙箱常通过 HTTPS_PROXY 出网。
## 本地 mock（127.0.0.1 / localhost）与无代理环境都显式清空代理，
## 否则 base_url 热切换（先室外再本地）时旧的代理设置会留在 HTTPRequest 上，把本地请求也送进代理。
func _configure_proxy() -> void:
	if _chat_http == null or _health_http == null:
		return
	var host := ""
	var port := 0
	var local := _base_url.contains("127.0.0.1") or _base_url.contains("localhost")
	if not local:
		var raw := OS.get_environment("HTTPS_PROXY").strip_edges()
		if raw.is_empty():
			raw = OS.get_environment("https_proxy").strip_edges()
		if raw.is_empty():
			raw = OS.get_environment("HTTP_PROXY").strip_edges()
		if raw.is_empty():
			raw = OS.get_environment("http_proxy").strip_edges()
		if not raw.is_empty():
			var value := raw
			if value.contains("://"):
				value = value.split("://", true, 1)[1]
			if value.contains("@"):
				value = value.get_slice("@", 1)
			value = value.trim_suffix("/")
			host = value
			port = 8080
			if value.contains(":"):
				var idx := value.rfind(":")
				host = value.substr(0, idx)
				port = int(value.substr(idx + 1))
			if host.is_empty() or port <= 0:
				host = ""
				port = 0
	_chat_http.set_http_proxy(host, port)
	_chat_http.set_https_proxy(host, port)
	_health_http.set_http_proxy(host, port)
	_health_http.set_https_proxy(host, port)

func _parse_json(body: PackedByteArray) -> Dictionary:
	if body.is_empty():
		return {}
	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) == TYPE_DICTIONARY:
		return data
	return {}
