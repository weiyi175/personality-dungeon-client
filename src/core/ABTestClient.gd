# res://src/core/ABTestClient.gd
# A/B 測試客戶端：在遊戲啟動時分配組別，並記錄每個事件步驟。
#
# 用法：
#   ABTestClient.assign_group(my_session_id)
#   EventSequencePlayer.step_applied.connect(ABTestClient.on_event_step)
extends Node

# ── 信號 ─────────────────────────────────────────────────────────────────────
signal group_assigned(session_id: String, group: String)
signal record_confirmed(session_id: String)
signal ab_error(message: String)

# ── 設定 ─────────────────────────────────────────────────────────────────────
@export var api_base_url: String = ""

# ── 狀態 ─────────────────────────────────────────────────────────────────────
var session_id: String = ""
var group: String = ""  # "control" | "experiment" | ""
var _last_personality_before: Array = []

var _http_assign: HTTPRequest
var _http_record: HTTPRequest

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http_assign = HTTPRequest.new()
	_http_assign.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_assign)
	_http_assign.request_completed.connect(_on_assign_completed)

	_http_record = HTTPRequest.new()
	_http_record.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_record)
	_http_record.request_completed.connect(_on_record_completed)

	# 自動連接
	if has_node("/root/EventSequencePlayer"):
		EventSequencePlayer.step_applied.connect(_on_step_applied)
	if has_node("/root/PlayerManager"):
		PlayerManager.personality_changed.connect(_cache_personality)

# ── 公開 API ──────────────────────────────────────────────────────────────────

func assign_group(sid: String) -> void:
	session_id = sid
	var body := JSON.stringify({"session_id": sid})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_assign.request(
		api_base_url + "/bifurcation/ab-test/assign",
		headers, HTTPClient.METHOD_POST, body
	)
	if err != OK:
		ab_error.emit("assign 請求失敗，code: %d" % err)

# 由 EventSequencePlayer.step_applied 信號驅動
func _on_step_applied(step_index: int, feature_deltas: Dictionary, proximity: float) -> void:
	if session_id.is_empty():
		return
	var after: Array = []
	if has_node("/root/PlayerManager"):
		for key in PlayerManager.TRAIT_KEYS:
			after.append(float(PlayerManager.personality.get(key, 0.0)))

	var body := JSON.stringify({
		"session_id": session_id,
		"personality_before": _last_personality_before,
		"personality_after": after,
		"proximity": proximity,
		"step_index": step_index,
	})
	var headers := PackedStringArray(["Content-Type: application/json"])
	_http_record.request(
		api_base_url + "/bifurcation/ab-test/record-step",
		headers, HTTPClient.METHOD_POST, body
	)

# ── 內部 ──────────────────────────────────────────────────────────────────────

func _cache_personality(personality: Dictionary) -> void:
	_last_personality_before = []
	if has_node("/root/PlayerManager"):
		for key in PlayerManager.TRAIT_KEYS:
			_last_personality_before.append(float(personality.get(key, 0.0)))

func _on_assign_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		ab_error.emit("assign HTTP %d" % response_code)
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		ab_error.emit("assign JSON 解析失敗")
		return
	var data: Dictionary = json.data
	group = data.get("group", "")
	group_assigned.emit(session_id, group)

func _on_record_completed(result: int, response_code: int,
		_headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		record_confirmed.emit(session_id)
	else:
		ab_error.emit("record-step HTTP %d" % response_code)
