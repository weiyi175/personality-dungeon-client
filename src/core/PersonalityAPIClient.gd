# res://src/core/PersonalityAPIClient.gd
# 封裝對 POST /personality/infer_sbert 的 HTTP 呼叫。
# 用法：
#   var client = PersonalityAPIClient.new()
#   add_child(client)
#   client.infer_completed.connect(_on_infer_done)
#   client.infer_failed.connect(_on_infer_error)
#   client.infer_from_text("我喜歡冒險挑戰")
extends Node

# 推斷成功：vector 為 9 個 trait 的 Dict（值域 [-1,1]）
signal infer_completed(vector: Dictionary, request_id: String, model: String)
# 推斷失敗：附帶可讀錯誤訊息
signal infer_failed(error_message: String)

# API 位址（與研發日誌 server 設定一致）
@export var api_url: String = ""

# 是否在推斷成功後自動更新 PlayerManager
@export var auto_update_player_manager: bool = true

var _http: HTTPRequest
var _busy: bool = false

func _ready() -> void:
	if api_url.is_empty():
		api_url = AppConfig.API_BASE_URL + "/personality/infer_sbert"
	_http = HTTPRequest.new()
	_http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)

# 送出自然語言文字，非同步取得 9D 人格向量
# text: 1–20 字元的中英文字串
func infer_from_text(text: String) -> void:
	if _busy:
		infer_failed.emit("上一筆請求尚未完成，請稍候")
		return
	var cleaned := text.strip_edges()
	if cleaned.is_empty():
		infer_failed.emit("text 不可為空")
		return
	if cleaned.length() > 20:
		infer_failed.emit("text 超過 20 字元限制")
		return

	var body := JSON.stringify({"text": cleaned})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http.request(api_url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		infer_failed.emit("HTTPRequest 啟動失敗，error code: %d" % err)
		return
	_busy = true

func _on_request_completed(
		result: int,
		response_code: int,
		_headers: PackedStringArray,
		body: PackedByteArray) -> void:
	_busy = false

	if result != HTTPRequest.RESULT_SUCCESS:
		infer_failed.emit("網路錯誤，result code: %d" % result)
		return
	if response_code == 400:
		infer_failed.emit("API 400：text 為空或超過 20 字元")
		return
	if response_code == 500:
		infer_failed.emit("API 500：SBERT/MLP 模型載入失敗")
		return
	if response_code != 200:
		infer_failed.emit("API HTTP %d" % response_code)
		return

	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		infer_failed.emit("JSON 解析失敗：%s" % json.get_error_message())
		return

	var data: Variant = json.data
	if not (data is Dictionary):
		infer_failed.emit("回應格式錯誤：預期 JSON 物件")
		return
	if not data.has("vector"):
		infer_failed.emit("回應缺少 'vector' 欄位")
		return

	var vector: Dictionary = data["vector"]
	var request_id: String = data.get("request_id", "")
	var model: String = data.get("model", "")

	# 自動更新 PlayerManager（若啟用）
	if auto_update_player_manager and has_node("/root/PlayerManager"):
		PlayerManager.set_personality_from_api(vector)

	infer_completed.emit(vector, request_id, model)
