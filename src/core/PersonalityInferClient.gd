# res://src/core/PersonalityInferClient.gd
# HTTP wrapper for POST /personality/infer_sbert.
# Converts free text to a 9D Space-A personality array (FEATURE_NAMES order).
extends Node

signal infer_completed(vector: Array)   # Array[float], 9 elements
signal infer_failed(error: String)

@export var api_base_url: String = ""

const FEATURE_NAMES: Array[String] = [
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
	_http.request_completed.connect(_on_completed)

func infer(text: String) -> void:
	if _busy:
		infer_failed.emit("上一筆推論尚未完成")
		return
	if text.strip_edges().is_empty():
		infer_failed.emit("文字不可為空")
		return
	var body := JSON.stringify({"text": text})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http.request(
		api_base_url + "/personality/infer_sbert",
		headers, HTTPClient.METHOD_POST, body
	)
	if err != OK:
		infer_failed.emit("HTTPRequest 啟動失敗：%d" % err)
		return
	_busy = true

func _on_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	if result != HTTPRequest.RESULT_SUCCESS:
		infer_failed.emit("網路錯誤：%d" % result)
		return
	if response_code != 200:
		infer_failed.emit("SBERT HTTP %d: %s" % [response_code, body.get_string_from_utf8()])
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		infer_failed.emit("JSON 解析失敗")
		return
	var data: Variant = json.data
	if not (data is Dictionary) or not data.has("vector"):
		infer_failed.emit("回應缺少 vector 欄位")
		return
	var vec_dict: Dictionary = data["vector"]
	var arr: Array = []
	for key in FEATURE_NAMES:
		arr.append(float(vec_dict.get(key, 0.0)))
	infer_completed.emit(arr)
