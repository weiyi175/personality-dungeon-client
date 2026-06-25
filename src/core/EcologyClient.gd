# res://src/core/EcologyClient.gd
# 人格生態評分 client：冒險結束時把玩家遺言人格上傳到伺服器生態層，
# 取回本場分數與「目前哪個人格類型吃香」。後端 POST /ecology/submit。
# 設計見 repo 根 人格生態評分_規劃_v1.md。
extends Node

signal scored(result: Dictionary)        # 上傳成功，result 含 score/archetype/advantage/db_proportions
signal submit_failed(error: String)
signal snapshot_received(snapshot: Dictionary)   # GET /ecology/snapshot 成功（開局顯示稀缺型用）

@export var api_base_url: String = ""

var _http: HTTPRequest
var _http_snap: HTTPRequest   # 獨立 request：避免與 submit 的 _on_completed 糾纏

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http = HTTPRequest.new()
	_http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http)
	_http.request_completed.connect(_on_completed)
	_http_snap = HTTPRequest.new()
	_http_snap.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_snap)
	_http_snap.request_completed.connect(_on_snap_completed)

# personality_9d: 原始 9D 人格（FEATURE_NAMES 順序，建議玩家遺言 SBERT 向量）。
# seen_scarcity: author 前**實際顯示給玩家**的生態佔比快照 [aggressive, defensive, balanced]
#   （乙 β-instrument 用；純記錄、不入評分）。未顯示稀缺則傳空陣列＝後端視同省略、退回 q_before 代理。
func submit(personality_9d: Array, run_id: String = "",
		session_id: String = "", outcome: Dictionary = {},
		seen_scarcity: Array = []) -> void:
	if personality_9d.size() != 9:
		submit_failed.emit("personality_9d 長度需為 9（=%d）" % personality_9d.size())
		return
	var payload := {
		"personality_9d": personality_9d,
		"run_id": run_id,
		"session_id": session_id,
		"outcome": outcome,
		"seen_scarcity": seen_scarcity,
	}
	var body := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http.request(api_base_url + "/ecology/submit", headers,
		HTTPClient.METHOD_POST, body)
	if err != OK:
		submit_failed.emit("/ecology/submit 請求啟動失敗 code=%d" % err)

func _on_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		submit_failed.emit("/ecology/submit HTTP %d" % code)
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not (json.data is Dictionary):
		submit_failed.emit("/ecology/submit 回應非 JSON")
		return
	scored.emit(json.data)

# GET /ecology/snapshot（開局拉當前生態，無 session、無副作用）。
func fetch_snapshot() -> void:
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_snap.request(api_base_url + "/ecology/snapshot", headers,
		HTTPClient.METHOD_GET)
	if err != OK:
		push_warning("/ecology/snapshot 請求啟動失敗 code=%d" % err)

func _on_snap_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return   # 靜默：開局裝飾，失敗就不顯示
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not (json.data is Dictionary):
		return
	snapshot_received.emit(json.data)
