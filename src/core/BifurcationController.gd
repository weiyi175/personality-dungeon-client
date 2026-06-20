# res://src/core/BifurcationController.gd
# 高階分岔控制器：監聽 PlayerManager，自動偵測邊界狀態並驅動事件序列。
#
# 工作流程：
#   PlayerManager.personality_changed
#     → zone_check → （若 in_zone）detect → 更新 proximity_updated
#     → （若 is_critical）sequence_ready 通知 EventSequencePlayer
#
# 加為 Autoload（Project → Autoload → BifurcationController）或
# 手動 add_child 到場景。
extends Node

# ── 信號 ─────────────────────────────────────────────────────────────────────
# 每次 detect 完成後的接近度更新
signal proximity_updated(proximity: float, is_critical: bool)
# 當接近度超過 CRITICAL_THRESHOLD 時，提供備妥的事件序列
signal sequence_ready(sequence: Dictionary)
# 進入/離開有效事件區域
signal zone_entered()
signal zone_exited()
# 內部錯誤（降級至 warning，不中斷遊戲流程）
signal bifurcation_warning(message: String)

# ── 參數 ─────────────────────────────────────────────────────────────────────
@export var api_base_url: String = ""
# 偵測節流：每隔幾次人格更新才發一次 API 請求（避免 spam）
@export var detect_every_n_updates: int = 1
# 建議的序列步數（對應 Phase II 最佳值）
@export var recommended_n_steps: int = 3
@export var recommended_intensity_scale: float = 2.0
# 偵測到 is_critical 時是否立即自動要求序列
@export var auto_request_sequence: bool = true

# ── 狀態 ─────────────────────────────────────────────────────────────────────
# A/B 組別（由 PlayerTestSessionClient 在分組完成後設定）。
# "experiment" → v1 對齊事件；"control" → 隨機方向事件。預設 experiment 以維持向後相容。
var ab_group: String = "experiment"
var current_proximity: float = 0.0
var is_in_zone: bool = false
var is_critical: bool = false
var last_detect_result: Dictionary = {}
var _update_counter: int = 0
var _seq_cooldown: float = 0.0          # seconds remaining before next get_sequence allowed
@export var seq_cooldown_sec: float = 6.0  # 1 sequence every 6 s max

var _client: Node = null

func _process(delta: float) -> void:
	if _seq_cooldown > 0.0:
		_seq_cooldown -= delta

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	var script = load("res://src/core/BifurcationAPIClient.gd")
	if not script:
		push_error("[BifurcationController] 無法載入 BifurcationAPIClient.gd")
		return
	_client = script.new()
	_client.api_base_url = api_base_url
	add_child(_client)

	_client.detect_completed.connect(_on_detect_completed)
	_client.sequence_completed.connect(_on_sequence_completed)
	_client.zone_check_completed.connect(_on_zone_check_completed)
	_client.request_failed.connect(_on_request_failed)

	# 掛接 PlayerManager（若已為 Autoload）
	if has_node("/root/PlayerManager"):
		PlayerManager.personality_changed.connect(_on_personality_changed)
		print("[BifurcationController] 已連接 PlayerManager")
	else:
		push_warning("[BifurcationController] PlayerManager autoload 未找到，請手動呼叫 on_personality_changed()")

# ── 公開 API ──────────────────────────────────────────────────────────────────

# 可由外部直接呼叫（當 PlayerManager 未為 Autoload 時）
func on_personality_changed(personality: Dictionary) -> void:
	_on_personality_changed(personality)

# 強制觸發序列請求（不等待 is_critical 判斷）
func request_sequence_now(personality: Dictionary) -> void:
	_client.get_sequence(personality, recommended_n_steps, "personality_shift", ab_group, recommended_intensity_scale)

# ── 內部 ──────────────────────────────────────────────────────────────────────

func _on_personality_changed(personality: Dictionary) -> void:
	_update_counter += 1
	if _update_counter % detect_every_n_updates != 0:
		return
	# 先做輕量 zone_check；若 in_zone 才發完整 detect
	_client.zone_check(personality)

func _on_zone_check_completed(zone: Dictionary) -> void:
	var was_in_zone := is_in_zone
	is_in_zone = zone.get("in_zone", false)
	current_proximity = zone.get("proximity", 0.0)

	if is_in_zone and not was_in_zone:
		zone_entered.emit()
	elif not is_in_zone and was_in_zone:
		zone_exited.emit()

	if is_in_zone and has_node("/root/PlayerManager"):
		_client.detect(PlayerManager.personality)

func _on_detect_completed(result: Dictionary) -> void:
	last_detect_result = result
	var bif: Dictionary = result.get("bifurcation", {})
	current_proximity = bif.get("bifurcation_proximity", 0.0)
	is_critical = bif.get("is_critical", false)

	proximity_updated.emit(current_proximity, is_critical)

	var esp_playing := has_node("/root/EventSequencePlayer") and EventSequencePlayer._playing
	if is_critical and auto_request_sequence and not esp_playing and _seq_cooldown <= 0.0 and has_node("/root/PlayerManager"):
		_seq_cooldown = seq_cooldown_sec
		_client.get_sequence(
			PlayerManager.personality,
			recommended_n_steps,
			"personality_shift",
			ab_group,
			recommended_intensity_scale
		)

func _on_sequence_completed(sequence: Dictionary) -> void:
	sequence_ready.emit(sequence)

func _on_request_failed(endpoint: String, error: String) -> void:
	bifurcation_warning.emit("[%s] %s" % [endpoint, error])
