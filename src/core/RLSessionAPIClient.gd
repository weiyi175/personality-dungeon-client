# res://src/core/RLSessionAPIClient.gd
# 封裝對 /rl_sessions/* 的 HTTP 呼叫。
# 用法：
#   var client = RLSessionAPIClient.new()
#   add_child(client)
#   client.initialize_completed.connect(_on_init_done)
#   client.step_completed.connect(_on_step_done)
#   client.session_failed.connect(_on_session_error)
#   client.initialize_session({"n_players": 4, "n_rounds": 200, "burn_in": 50, "seed": 42})
extends Node

signal initialize_completed(session_id: String, initial_snapshot: Dictionary)
signal step_completed(session_id: String, snapshot: Dictionary)
signal snapshot_completed(session_id: String, snapshot: Dictionary)
signal apply_event_completed(session_id: String, result: Dictionary)
signal session_failed(error_message: String)

@export var api_base_url: String = ""
@export var initialize_path: String = "/rl_sessions/initialize"
# Backoff before retrying a failed metrics POST, so a temporarily unreachable
# server doesn't spin the flush loop every frame.
@export var metrics_retry_delay: float = 1.0
# Cap the queue so a long outage can't grow memory unbounded; oldest is dropped.
@export var metrics_max_queue: int = 200

var _http: HTTPRequest
var _metrics_http: HTTPRequest
var _apply_event_http: HTTPRequest
var _busy: bool = false
var _metrics_busy: bool = false
var _apply_event_busy: bool = false
var _apply_event_session_id: String = ""
var _metrics_queue: Array = []
# The batch currently in flight, kept so it can be re-queued if the request fails.
var _metrics_inflight: Variant = null
var _pending_mode: String = ""
var _pending_session_id: String = ""
var _pending_url: String = ""

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http = HTTPRequest.new()
	_http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)

	# separate HTTPRequest for metrics to avoid colliding with session requests
	_metrics_http = HTTPRequest.new()
	_metrics_http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_metrics_http)
	_metrics_http.request_completed.connect(_on_metrics_request_completed)

	# dedicated HTTPRequest for apply-event so it never touches _pending_mode
	_apply_event_http = HTTPRequest.new()
	_apply_event_http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_apply_event_http)
	_apply_event_http.request_completed.connect(_on_apply_event_request_completed)

func initialize_session(payload: Dictionary) -> void:
	if _busy:
		session_failed.emit("上一筆請求尚未完成，請稍候")
		return
	if not payload.has("n_players") or not payload.has("n_rounds") or not payload.has("burn_in"):
		session_failed.emit("initialize payload 缺少必要欄位")
		return

	_pending_mode = "initialize"
	_pending_session_id = ""
	_send_json_request(api_base_url + initialize_path, payload)

func step_session(session_id: String) -> void:
	if _busy:
		session_failed.emit("上一筆請求尚未完成，請稍候")
		return
	if session_id.strip_edges().is_empty():
		session_failed.emit("session_id 不可為空")
		return

	_pending_mode = "step"
	_pending_session_id = session_id
	_send_json_request(api_base_url + "/rl_sessions/%s/step" % session_id, {})

func snapshot_session(session_id: String) -> void:
	if _busy:
		session_failed.emit("上一筆請求尚未完成，請稍候")
		return
	if session_id.strip_edges().is_empty():
		session_failed.emit("session_id 不可為空")
		return

	_pending_mode = "snapshot"
	_pending_session_id = session_id
	_send_json_request(api_base_url + "/rl_sessions/%s/snapshot" % session_id, {}, HTTPClient.METHOD_GET)

func apply_event(session_id: String, group: String = "experiment", intensity_scale: float = 1.0) -> void:
	if _apply_event_busy:
		session_failed.emit("apply-event 請求尚未完成，請稍候")
		return
	if session_id.strip_edges().is_empty():
		session_failed.emit("session_id 不可為空")
		return

	_apply_event_session_id = session_id
	var url := api_base_url + "/rl_sessions/%s/apply-event" % session_id
	var body := JSON.stringify({"group": group, "intensity_scale": intensity_scale})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _apply_event_http.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		session_failed.emit("apply-event HTTPRequest 啟動失敗，code: %d" % err)
		return
	_apply_event_busy = true

func _send_json_request(url: String, payload: Dictionary, method: int = HTTPClient.METHOD_POST) -> void:
	var headers := PackedStringArray(["Content-Type: application/json"])
	var body := JSON.stringify(payload)
	_pending_url = url
	var err := _http.request(url, headers, method, body)
	if err != OK:
		session_failed.emit("HTTPRequest 啟動失敗，error code: %d" % err)
		return
	_busy = true


func send_metric_events(events: Array) -> void:
	# POST metrics as JSON array to /metrics/events
	if events.is_empty():
		return
	_metrics_queue.append(events.duplicate(true))
	# Bound the queue: under a sustained outage, drop the oldest batches rather
	# than grow without limit.
	while _metrics_queue.size() > metrics_max_queue:
		_metrics_queue.pop_front()
	_flush_metrics_queue()


func _flush_metrics_queue() -> void:
	if _metrics_busy or _metrics_queue.is_empty():
		return

	var url := api_base_url + "/metrics/events"
	var headers := PackedStringArray(["Content-Type: application/json"])
	# Hold onto the batch until the response confirms success, so a failure can
	# re-queue it instead of silently dropping the metrics.
	_metrics_inflight = _metrics_queue.pop_front()
	var err := _metrics_http.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(_metrics_inflight))
	if err != OK:
		push_error("Metrics POST failed to start, err=%d" % err)
		_requeue_inflight_and_retry()
		return
	_metrics_busy = true


func _on_apply_event_request_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	_apply_event_busy = false
	if result != HTTPRequest.RESULT_SUCCESS:
		session_failed.emit("apply-event 網路錯誤，result: %d" % result)
		return
	if response_code != 200:
		session_failed.emit("apply-event HTTP %d: %s" % [response_code, body.get_string_from_utf8()])
		return

	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		session_failed.emit("apply-event JSON 解析失敗")
		return
	var data: Variant = json.data
	var snapshot: Dictionary = {}
	if data is Dictionary:
		snapshot = data.get("snapshot", data)
	apply_event_completed.emit(_apply_event_session_id, snapshot)
	_apply_event_session_id = ""


func _on_metrics_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_metrics_busy = false
	if result != HTTPRequest.RESULT_SUCCESS:
		push_warning("Metrics request network error: %d (will retry)" % result)
		_requeue_inflight_and_retry()
		return
	if response_code != 200:
		push_error("Metrics endpoint HTTP %d: %s" % [response_code, body.get_string_from_utf8()])
		_requeue_inflight_and_retry()
		return
	# Success: drop the in-flight batch and flush the next one promptly.
	_metrics_inflight = null
	call_deferred("_flush_metrics_queue")


func _requeue_inflight_and_retry() -> void:
	# Put the failed batch back at the front and retry after a short delay so we
	# don't busy-loop while the server is unreachable.
	if _metrics_inflight != null:
		_metrics_queue.push_front(_metrics_inflight)
		_metrics_inflight = null
	get_tree().create_timer(metrics_retry_delay).timeout.connect(_flush_metrics_queue, CONNECT_ONE_SHOT)

func _on_request_completed(
		result: int,
		response_code: int,
		_headers: PackedStringArray,
		body: PackedByteArray) -> void:
	_busy = false
	var body_text := body.get_string_from_utf8().strip_edges()

	if result != HTTPRequest.RESULT_SUCCESS:
		session_failed.emit("網路錯誤，result code: %d (url=%s)" % [result, _pending_url])
		return
	if response_code == 404:
		match _pending_mode:
			"initialize":
				session_failed.emit("API 404：找不到 initialize 路由 (url=%s)。請確認 API 服務與 api_base_url。body=%s" % [_pending_url, body_text])
			"step":
				session_failed.emit("API 404：step 找不到 session 或路由 (url=%s, session_id=%s)。body=%s" % [_pending_url, _pending_session_id, body_text])
			"snapshot":
				session_failed.emit("API 404：snapshot 找不到 session 或路由 (url=%s, session_id=%s)。body=%s" % [_pending_url, _pending_session_id, body_text])
			_:
				session_failed.emit("API 404：未知請求模式 (url=%s)。body=%s" % [_pending_url, body_text])
		return
	if response_code == 400:
		session_failed.emit("API 400：請求參數或 session 狀態不合法 (url=%s)。body=%s" % [_pending_url, body_text])
		return
	if response_code != 200:
		session_failed.emit("API HTTP %d (url=%s)。body=%s" % [response_code, _pending_url, body_text])
		return

	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		session_failed.emit("JSON 解析失敗：%s" % json.get_error_message())
		return

	var data: Variant = json.data
	if not (data is Dictionary):
		session_failed.emit("回應格式錯誤：預期 JSON 物件")
		return

	var session_id: String = data.get("session_id", _pending_session_id)
	var snapshot: Dictionary = {}
	if data.has("initial_snapshot") and data["initial_snapshot"] is Dictionary:
		snapshot = data["initial_snapshot"]
	elif data.has("snapshot") and data["snapshot"] is Dictionary:
		snapshot = data["snapshot"]
	else:
		snapshot = data

	match _pending_mode:
		"initialize":
			initialize_completed.emit(session_id, snapshot)
		"step":
			step_completed.emit(session_id, snapshot)
		"snapshot":
			snapshot_completed.emit(session_id, snapshot)
		_:
			session_failed.emit("未知的 session 請求模式")

	_pending_mode = ""
	_pending_session_id = ""
	_pending_url = ""
