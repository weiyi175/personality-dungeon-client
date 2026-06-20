extends PanelContainer

# 與 PlayerManager.TRAIT_KEYS 保持一致
const TRAIT_KEYS: Array[String] = [
	"impulsiveness",
	"assertiveness",
	"optimism",
	"risk_aversion",
	"suspicion",
	"endurance",
	"randomness",
	"stability_seeking",
	"curiosity",
]

@onready var btn_apply: Button = $VBoxContainer/BtnApply
@onready var status_label: Label = $VBoxContainer/StatusLabel
@onready var quote_input: LineEdit = $VBoxContainer/QuoteInput

var _api_client: Node = null

func _ready() -> void:
	# 建立 API 客戶端
	var client_script = load("res://src/core/PersonalityAPIClient.gd")
	if client_script:
		_api_client = client_script.new()
		add_child(_api_client)
		_api_client.infer_completed.connect(_on_api_infer_completed)
		_api_client.infer_failed.connect(_on_api_infer_failed)
	else:
		push_error("DebugPanel: 無法載入 PersonalityAPIClient.gd")

	if btn_apply:
		btn_apply.pressed.connect(_on_btn_apply_pressed)
	else:
		push_error("DebugPanel: BtnApply 節點未找到")

	if has_node("/root/PlayerManager"):
		PlayerManager.personality_changed.connect(_update_status_display)
		_update_status_display(PlayerManager.personality)
	else:
		push_warning("DebugPanel: PlayerManager 未載入")

# 按下按鈕：將 QuoteInput 文字送至 API 推斷
func _on_btn_apply_pressed() -> void:
	var text := quote_input.text.strip_edges()
	if text.is_empty():
		status_label.text = "⚠ 請輸入文字再按送出"
		return
	if _api_client == null:
		status_label.text = "❌ PersonalityAPIClient 未載入"
		return
	status_label.text = "▶ 呼叫 API 中...\n\"%s\"" % text.left(40)
	_api_client.infer_from_text(text)
	PlayerManager.push_quote(text)
	quote_input.text = ""

# API 成功回呼（PlayerManager 已由 PersonalityAPIClient 自動更新）
func _on_api_infer_completed(vector: Dictionary, request_id: String, model: String) -> void:
	var lines := "✅ [%s] req:%s\n" % [model, request_id.left(8)]
	for key in TRAIT_KEYS:
		var val: float = vector.get(key, 0.0)
		lines += "%-18s %s%.3f\n" % [key + ":", "+" if val >= 0.0 else "", val]
	status_label.text = lines

func _on_api_infer_failed(error_message: String) -> void:
	status_label.text = "❌ %s" % error_message

# 接收 PlayerManager 信號，保持狀態列即時同步
func _update_status_display(new_values: Dictionary) -> void:
	var lines := "--- 9D 人格向量 [-1, 1] ---\n"
	for key in TRAIT_KEYS:
		var val: float = new_values.get(key, 0.0)
		lines += "%-18s %s%.3f\n" % [key + ":", "+" if val >= 0.0 else "", val]
	status_label.text = lines
