extends Node

@export var api_base_url: String = "http://172.31.143.82:8000"
@export var event_count: int = 5

var _http: HTTPRequest

func _ready() -> void:
	_http = HTTPRequest.new()
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)
	await get_tree().process_frame
	_send_smoke_events()

func _send_smoke_events() -> void:
	var events: Array = []
	for i in range(event_count):
		events.append({
			"event_type": "godot_smoke_metric",
			"session_id": "godot_smoke",
			"value": i,
			"phase": "smoke"
		})
	print("[godot_metrics_smoke] sending %d events to %s" % [events.size(), api_base_url])
	var headers := PackedStringArray(["Content-Type: application/json"])
	var body := JSON.stringify(events)
	var err := _http.request(api_base_url + "/metrics/events", headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		push_error("[godot_metrics_smoke] request start failed: %d" % err)
		get_tree().quit(1)

func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	print("[godot_metrics_smoke] result=%d http=%d body=%s" % [result, response_code, body.get_string_from_utf8()])
	get_tree().quit(0 if result == HTTPRequest.RESULT_SUCCESS and response_code == 200 else 1)
