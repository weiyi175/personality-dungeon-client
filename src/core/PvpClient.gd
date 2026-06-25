# res://src/core/PvpClient.gd
# PVP / 地牢挑戰 client（最小 combat loop）：取可挑戰地牢清單、送出挑戰，取回
# authored 剋制表 M 的勝負 + Rank 變化。後端 GET /pvp/dungeons、POST /pvp/challenge。
# 設計見 repo 根 地牢counter-policy_L0L1介面_規劃_v1.md。
extends Node

signal dungeons_received(data: Dictionary)     # GET /pvp/dungeons：{dungeons:[...], your_rank, player_dungeon_id}
signal challenge_result(result: Dictionary)    # POST /pvp/challenge：{win, explain, rank_delta, ticket_charged, balance, ...}
signal insufficient_funds(message: String)     # 402：coin 不足以付門票/防禦（Increment 2/3）
signal deployed(data: Dictionary)              # POST /pvp/deploy：{dungeon_id, deployed_faction, defense_level}（Increment 3）
signal defense_upgraded(data: Dictionary)      # POST /pvp/defense/upgrade：{defense_level, coin_charged, balance}
signal raid_result(data: Dictionary)           # POST /pvp/raid：{held, raider, rank_delta, your_rank, explain}
signal pvp_error(message: String)

@export var api_base_url: String = ""

var _http_list: HTTPRequest        # GET /pvp/dungeons
var _http_challenge: HTTPRequest   # POST /pvp/challenge（獨立 request，避免糾纏）
var _http_deploy: HTTPRequest      # POST /pvp/deploy（Increment 3）
var _http_defense: HTTPRequest     # POST /pvp/defense/upgrade
var _http_raid: HTTPRequest        # POST /pvp/raid

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http_list = HTTPRequest.new()
	_http_list.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_list)
	_http_list.request_completed.connect(_on_list_completed)
	_http_challenge = HTTPRequest.new()
	_http_challenge.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_challenge)
	_http_challenge.request_completed.connect(_on_challenge_completed)
	_http_deploy = HTTPRequest.new()
	_http_deploy.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_deploy)
	_http_deploy.request_completed.connect(_on_deploy_completed)
	_http_defense = HTTPRequest.new()
	_http_defense.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_defense)
	_http_defense.request_completed.connect(_on_defense_completed)
	_http_raid = HTTPRequest.new()
	_http_raid.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_raid)
	_http_raid.request_completed.connect(_on_raid_completed)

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

# ── Increment 3：部署自有地牢 / 升級防禦 / 迎戰來犯 ──────────────────────────────
func deploy(faction: String) -> void:
	var body := JSON.stringify({"faction": faction})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_deploy.request(api_base_url + "/pvp/deploy", headers,
		HTTPClient.METHOD_POST, body)
	if err != OK:
		pvp_error.emit("/pvp/deploy 請求啟動失敗 code=%d" % err)

func upgrade_defense() -> void:
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_defense.request(api_base_url + "/pvp/defense/upgrade", headers,
		HTTPClient.METHOD_POST, "{}")
	if err != OK:
		pvp_error.emit("/pvp/defense/upgrade 請求啟動失敗 code=%d" % err)

func raid(raider_dungeon_id: String) -> void:
	var body := JSON.stringify({"raider_dungeon_id": raider_dungeon_id})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_raid.request(api_base_url + "/pvp/raid", headers,
		HTTPClient.METHOD_POST, body)
	if err != OK:
		pvp_error.emit("/pvp/raid 請求啟動失敗 code=%d" % err)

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

func _parse_ok(result: int, code: int, body: PackedByteArray, label: String) -> Variant:
	# 共用：成功且 200 → 回 Dictionary；否則 emit 錯誤回 null。
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		pvp_error.emit("%s HTTP %d" % [label, code])
		return null
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not (json.data is Dictionary):
		pvp_error.emit("%s 回應非 JSON" % label)
		return null
	return json.data

func _on_deploy_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	var data = _parse_ok(result, code, body, "/pvp/deploy")
	if data != null:
		deployed.emit(data)

func _on_defense_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 402:
		var ej := JSON.new()
		var msg := "coin 不足以升級防禦"
		if ej.parse(body.get_string_from_utf8()) == OK and ej.data is Dictionary:
			msg = str(ej.data.get("detail", msg))
		insufficient_funds.emit(msg)
		return
	var data = _parse_ok(result, code, body, "/pvp/defense/upgrade")
	if data != null:
		defense_upgraded.emit(data)

func _on_raid_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	var data = _parse_ok(result, code, body, "/pvp/raid")
	if data != null:
		raid_result.emit(data)
