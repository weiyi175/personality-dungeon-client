# res://src/core/DungeonSim.gd
# 地牢演進引擎：使用遠程 RL API 替代本地模擬
# Phase 1-MK-02: Godot 使用 /rl_sessions/* API 進行初始化與演進
extends Node2D

@export var api_base_url: String = ""
@export var n_players: int = 4
@export var n_rounds: int = 200
@export var burn_in: int = 50

var _rl_client: Node = null
var _session_id: String = ""
var _round_count: int = 0

signal session_initialized(session_id: String, snapshot: Dictionary)
signal step_completed(round: int, snapshot: Dictionary)
signal session_failed(error_msg: String)

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	# 載入 RLSessionAPIClient
	var client_script = load("res://src/core/RLSessionAPIClient.gd")
	if client_script:
		_rl_client = client_script.new()
		add_child(_rl_client)
		_rl_client.initialize_completed.connect(_on_session_initialized)
		_rl_client.step_completed.connect(_on_step_completed)
		_rl_client.session_failed.connect(_on_session_failed)
		print("[DungeonSim] RLSessionAPIClient 已載入")
	else:
		push_error("[DungeonSim] 無法載入 RLSessionAPIClient.gd")

func start_simulation():
	# 使用 RLSessionAPIClient 初始化遠程 RL 會話
	if _rl_client == null:
		push_error("[DungeonSim] RLSessionAPIClient 未初始化")
		return
	
	var payload = {
		"n_players": n_players,
		"n_rounds": n_rounds,
		"burn_in": burn_in,
		"seed": int(randf() * 10000),
		# sub_critical_headroom seeds the population near the baseline attractor so
		# the DV is not saturated from round 1 (validated H1 regime). Backend
		# overrides personality_mode to "static" when headroom is set.
		"sub_critical_headroom": 0.5,
		"space_a_events_enabled": true,
	}

	print("[DungeonSim] 啟動遠程會話：", payload)
	_rl_client.initialize_session(payload)

func step_simulation():
	# 執行下一回合
	if _session_id.is_empty():
		push_error("[DungeonSim] 會話未初始化")
		return
	
	if _rl_client:
		_rl_client.step_session(_session_id)

func _on_session_initialized(session_id: String, initial_snapshot: Dictionary) -> void:
	_session_id = session_id
	_round_count = 0
	print("[DungeonSim] 會話初始化完成：%s (phase=%s, warm=%s)" % [
		session_id.left(8), 
		initial_snapshot.get("phase", "N/A"),
		initial_snapshot.get("warm", false)
	])
	session_initialized.emit(session_id, initial_snapshot)

func _on_step_completed(session_id: String, snapshot: Dictionary) -> void:
	_round_count += 1
	var phase = snapshot.get("phase", "N/A")
	var risk = snapshot.get("risk_mean", 0.0)
	print("[DungeonSim] 回合 %d 完成 (phase=%s, risk_mean=%.4f)" % [
		_round_count, phase, risk
	])
	step_completed.emit(_round_count, snapshot)

func _on_session_failed(error_msg: String) -> void:
	print("[DungeonSim] 會話失敗：%s" % error_msg)
	session_failed.emit(error_msg)
