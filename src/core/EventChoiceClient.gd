# res://src/core/EventChoiceClient.gd
# 封裝對 /event/choose 端點的 HTTP 呼叫（被動版人格選擇）。
#
# 給定目前人格向量 → 後端讓「分身」依 weights·personality 自動選擇選項並結算，
# 回傳選中的選項、各選項傾向機率、以及成敗結果，供「你的分身做了選擇 X，結果…」展示。
#
# 用法：
#   var client = EventChoiceClient.new()
#   add_child(client)
#   client.choice_resolved.connect(_on_resolved)
#   client.request_choice(PlayerManager.personality)   # 隨機事件
extends Node

# ── 信號 ─────────────────────────────────────────────────────────────────────
signal choice_resolved(result: Dictionary)
signal request_failed(error: String)

# ── 設定 ─────────────────────────────────────────────────────────────────────
@export var api_base_url: String = ""

# trait 順序必須與 PlayerManager.TRAIT_KEYS 完全一致
const TRAIT_KEYS: Array[String] = [
	"impulsiveness", "assertiveness", "optimism",
	"risk_aversion", "suspicion", "endurance",
	"randomness", "stability_seeking", "curiosity",
]

var _http: HTTPRequest
var _busy: bool = false

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http = HTTPRequest.new()
	_http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)

# ── 公開 API ──────────────────────────────────────────────────────────────────

# personality: Dictionary {"impulsiveness": 0.77, ...} 或 Array[float]（9 元素）
# event_id: 空字串 = 後端隨機抽；否則指定事件
# seed: < 0 = 不指定（每次隨機）；>= 0 = 固定種子供重現
func request_choice(personality, event_id: String = "", seed: int = -1) -> void:
	if _busy:
		request_failed.emit("上一筆請求尚未完成")
		return
	var payload: Dictionary = {
		"personality_vector": _to_array(personality),
	}
	if not event_id.is_empty():
		payload["event_id"] = event_id
	if seed >= 0:
		payload["seed"] = seed

	var url := api_base_url + "/event/choose"
	var body := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		request_failed.emit("HTTPRequest 啟動失敗，code: %d" % err)
		return
	_busy = true

# ── 內部 ──────────────────────────────────────────────────────────────────────

func _to_array(personality) -> Array:
	if personality is Array:
		return personality
	var arr: Array = []
	for key in TRAIT_KEYS:
		arr.append(float(personality.get(key, 0.0)))
	return arr

func _on_request_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false

	if result != HTTPRequest.RESULT_SUCCESS:
		request_failed.emit("網路錯誤，result: %d" % result)
		return
	if response_code != 200:
		request_failed.emit("HTTP %d" % response_code)
		return

	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		request_failed.emit("JSON 解析失敗")
		return
	var data: Variant = json.data
	if not (data is Dictionary):
		request_failed.emit("回應格式錯誤")
		return

	choice_resolved.emit(data)
