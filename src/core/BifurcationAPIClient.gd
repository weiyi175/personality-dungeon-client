# res://src/core/BifurcationAPIClient.gd
# 封裝對 /bifurcation/* 五個端點的 HTTP 呼叫。
#
# 用法：
#   var client = BifurcationAPIClient.new()
#   add_child(client)
#   client.detect_completed.connect(_on_detect_done)
#   client.detect(PlayerManager.personality)   # Dict → Array 自動轉換
extends Node

# ── 信號 ────────────────────────────────────────────────────────────────────
signal detect_completed(result: Dictionary)       # /bifurcation/b/detect (Space-B 入口)
signal event_completed(event: Dictionary)         # /bifurcation/b/event
signal sequence_completed(sequence: Dictionary)   # /bifurcation/b/sequence
signal zone_check_completed(zone: Dictionary)     # /bifurcation/b/zone-check
signal rollback_completed(rollback: Dictionary)   # /bifurcation/b/rollback
signal request_failed(endpoint: String, error: String)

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
var _pending_endpoint: String = ""

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http = HTTPRequest.new()
	_http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)

# ── 公開 API ──────────────────────────────────────────────────────────────────

# 計算分岔接近度與敏感方向
# personality: Dictionary {"impulsiveness": 0.77, ...} 或 Array[float] (9元素)
func detect(personality) -> void:
	_send("detect", {"personality_vector": _to_array(personality)})

# 設計單一分岔事件
func get_event(personality, target: String = "personality_shift",
		intensity_scale: float = 1.0) -> void:
	_send("event", {
		"personality_vector": _to_array(personality),
		"target": target,
		"intensity_scale": intensity_scale,
	})

# 規劃多步事件序列
func get_sequence(personality, n_steps: int = 3,
		target: String = "personality_shift", group: String = "experiment",
		intensity_scale: float = 1.0) -> void:
	_send("sequence", {
		"personality_vector": _to_array(personality),
		"n_steps": clampi(n_steps, 1, 20),
		"target": target,
		"group": group,
		"intensity_scale": intensity_scale,
	})

# 確認是否在有效事件區域（proximity >= 0.3）
func zone_check(personality) -> void:
	_send("zone-check", {"personality_vector": _to_array(personality)})

# 估算回滾所需回合數
func rollback_check(personality) -> void:
	_send("rollback", {"personality_vector": _to_array(personality)})

# ── 內部 ──────────────────────────────────────────────────────────────────────

func _to_array(personality) -> Array:
	if personality is Array:
		return personality
	# Dictionary → 依 TRAIT_KEYS 順序轉 Array
	var arr: Array = []
	for key in TRAIT_KEYS:
		arr.append(float(personality.get(key, 0.0)))
	return arr

func _send(endpoint: String, payload: Dictionary) -> void:
	if _busy:
		request_failed.emit(endpoint, "上一筆請求尚未完成")
		return
	_pending_endpoint = endpoint
	# Space-B 入口路由：後端先 b_to_a() 把顯示用 [-1,1] avatar 映回 Space A，
	# 在驗證過的尺度（ε_c_app、v1-v2 面）算接近度／設計事件，避免 raw Space-B 飽和。
	# 事件位移回傳時已映回 Space B。詳見 simulation/personality_space.py。
	var url := api_base_url + "/bifurcation/b/" + endpoint
	var body := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		request_failed.emit(endpoint, "HTTPRequest 啟動失敗，code: %d" % err)
		return
	_busy = true

func _on_request_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	var ep := _pending_endpoint

	if result != HTTPRequest.RESULT_SUCCESS:
		request_failed.emit(ep, "網路錯誤，result: %d" % result)
		return
	if response_code != 200:
		request_failed.emit(ep, "HTTP %d" % response_code)
		return

	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		request_failed.emit(ep, "JSON 解析失敗")
		return
	var data: Variant = json.data
	if not (data is Dictionary):
		request_failed.emit(ep, "回應格式錯誤")
		return

	match ep:
		"detect":      detect_completed.emit(data)
		"event":       event_completed.emit(data)
		"sequence":    sequence_completed.emit(data)
		"zone-check":  zone_check_completed.emit(data)
		"rollback":    rollback_completed.emit(data)
		_:             request_failed.emit(ep, "未知端點")
