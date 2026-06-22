# res://src/core/WalletClient.gd
# 玩家錢包 client（Increment 2 經濟，(ii) 單一幣）：取餘額、credit 存活幣。
# 後端 GET /wallet、POST /wallet/credit。生態 coins 為後端權威 credit（不走此路）。
# 設計見 repo 根 地牢經濟_R3C隔離_規劃_v1.md。
extends Node

signal wallet_received(state: Dictionary)   # GET /wallet：{balance, ticket_cost, ledger}
signal credited(data: Dictionary)           # POST /wallet/credit：{entry, balance}
signal wallet_error(message: String)

@export var api_base_url: String = ""

var _http_get: HTTPRequest        # GET /wallet
var _http_credit: HTTPRequest     # POST /wallet/credit（獨立 request）

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http_get = HTTPRequest.new()
	add_child(_http_get)
	_http_get.request_completed.connect(_on_get_completed)
	_http_credit = HTTPRequest.new()
	add_child(_http_credit)
	_http_credit.request_completed.connect(_on_credit_completed)

func fetch_wallet() -> void:
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_get.request(api_base_url + "/wallet", headers, HTTPClient.METHOD_GET)
	if err != OK:
		wallet_error.emit("/wallet 請求啟動失敗 code=%d" % err)

# 存活幣（archetype-agnostic source）由前端 credit；amount 為本場存活換算的 coins。
func credit_survival(amount: int, note: String = "") -> void:
	var payload := {"source": "survival", "amount": amount, "note": note}
	var body := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_credit.request(api_base_url + "/wallet/credit", headers,
		HTTPClient.METHOD_POST, body)
	if err != OK:
		wallet_error.emit("/wallet/credit 請求啟動失敗 code=%d" % err)

func _on_get_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		wallet_error.emit("/wallet HTTP %d" % code)
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not (json.data is Dictionary):
		wallet_error.emit("/wallet 回應非 JSON")
		return
	wallet_received.emit(json.data)

func _on_credit_completed(result: int, code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		wallet_error.emit("/wallet/credit HTTP %d" % code)
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not (json.data is Dictionary):
		wallet_error.emit("/wallet/credit 回應非 JSON")
		return
	credited.emit(json.data)
