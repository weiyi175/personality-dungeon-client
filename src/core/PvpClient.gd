# res://src/core/PvpClient.gd
# PVP / 地牢挑戰 client（最小 combat loop）：取可挑戰地牢清單、送出挑戰，取回
# authored 剋制表 M 的勝負 + Rank 變化。後端 GET /pvp/dungeons、POST /pvp/challenge。
# 設計見 repo 根 地牢counter-policy_L0L1介面_規劃_v1.md。
extends Node

signal dungeons_received(data: Dictionary)     # GET /pvp/dungeons：{dungeons:[...], your_rank}
signal challenge_result(result: Dictionary)    # POST /pvp/challenge：{win, explain, rank_delta, ticket_charged, balance, ...}
signal insufficient_funds(message: String)     # 402：coin 不足以付門票（Increment 2）
signal pvp_error(message: String)

@export var api_base_url: String = ""

var _http_list: HTTPRequest        # GET /pvp/dungeons
var _http_challenge: HTTPRequest   # POST /pvp/challenge（獨立 request，避免糾纏）

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http_list = HTTPRequest.new()
	add_child(_http_list)
	_http_list.request_completed.connect(_on_list_completed)
	_http_challenge = HTTPRequest.new()
	add_child(_http_challenge)
	_http_challenge.request_completed.connect(_on_challenge_completed)

func fetch_dungeons() -> void:
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_list.request(api_base_url + "/pvp/dungeons", headers,
		HTTPClient.METHOD_GET)
	if err != OK:
		pvp_error.emit("/pvp/dungeons 請求啟動失敗 code=%d" % err)

func challenge(challenger_faction: String, dungeon_id: String) -> void:
	var payload := {
		"challenger_faction": challenger_faction,
		"dungeon_id": dungeon_id,
	}
	var body := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_challenge.request(api_base_url + "/pvp/challenge", headers,
		HTTPClient.METHOD_POST, body)
	if err != OK:
		pvp_error.emit("/pvp/challenge 請求啟動失敗 code=%d" % err)

func _on_list_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		pvp_error.emit("/pvp/dungeons HTTP %d" % code)
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not (json.data is Dictionary):
		pvp_error.emit("/pvp/dungeons 回應非 JSON")
		return
	dungeons_received.emit(json.data)

func _on_challenge_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 402:
		# 餘額不足以付門票：把後端 detail 帶給 UI（門票未扣 / 已退）。
		var ej := JSON.new()
		var msg := "coin 不足以付門票"
		if ej.parse(body.get_string_from_utf8()) == OK and ej.data is Dictionary:
			msg = str(ej.data.get("detail", msg))
		insufficient_funds.emit(msg)
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		pvp_error.emit("/pvp/challenge HTTP %d" % code)
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not (json.data is Dictionary):
		pvp_error.emit("/pvp/challenge 回應非 JSON")
		return
	challenge_result.emit(json.data)
