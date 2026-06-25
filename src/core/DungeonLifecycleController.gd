# res://src/core/DungeonLifecycleController.gd
# 地牢生命週期主狀態機。
class_name DungeonLifecycleController
#
# 生命週期：WRITING_WILL → INFERRING → RUNNING → COLLAPSED
#           → 重複至 max_cycles 次 → SURVEY
#
# 自動步進：每 step_interval 秒推進一回合（RUNNING 狀態）。
# 被動事件：每 PASSIVE_EVENT_EVERY 回合自動呼叫 /event/choose。
# 崩壞條件：bifurcation_proximity > COLLAPSE_PROXIMITY 且 失敗次數 >= failure_threshold。
# 人格事件：每 APPLY_EVENT_EVERY 回合呼叫 /rl_sessions/{id}/apply-event。
extends Node

# ── 信號 ─────────────────────────────────────────────────────────────────────
signal state_changed(new_state: int)
signal snapshot_updated(snapshot: Dictionary)
signal apply_event_logged(round_num: int, prox_before: float, prox_after: float)
signal passive_event_logged(result: Dictionary)
signal collapse_triggered(stats: Dictionary)
signal cycle_started(cycle_num: int, max_cycles: int)
signal survey_requested()
signal infer_preview_ready(raw_vector: Array)  # SBERT 完成後發出原始向量，讓 WillScreen 顯示預覽（雷達圖）
signal will_dynamics_ready(recklessness: float, intensity: float, cadence: int)  # 遺言魯莽度→事件參數

# ── 狀態 ─────────────────────────────────────────────────────────────────────
enum State { IDLE, WRITING_WILL, INFERRING, RUNNING, COLLAPSED, SURVEY }

# ── 常數 ─────────────────────────────────────────────────────────────────────
const COLLAPSE_PROXIMITY: float = 0.8
const APPLY_EVENT_EVERY_DEFAULT: int = 10  # 後備值；實際每週期由遺言魯莽度決定
const PASSIVE_EVENT_EVERY: int = 20
# 遺言魯莽度 → 事件強度/節奏 的映射範圍
const INTENSITY_MIN: float = 0.6
const INTENSITY_MAX: float = 1.8
const CADENCE_CALM: int = 14    # R=0（最沉穩）→ 每 14 回合一次事件
const CADENCE_RECKLESS: int = 6 # R=1（最魯莽）→ 每 6 回合一次事件
const FEATURE_NAMES: Array[String] = [
	"impulsiveness", "assertiveness", "optimism",
	"risk_aversion", "suspicion", "endurance",
	"randomness", "stability_seeking", "curiosity",
]
# Space-A 基準吸引子（FEATURE_NAMES 順序），與 bifurcation_detector.py 一致。
const BASELINE_ATTRACTOR: Array[float] = [
	0.772, 0.724, 0.611, -0.923, -0.432, 0.289, 0.697, -0.471, 0.811
]
# bifurcation_detector 的臨界距離（Space-A 半徑）
const EPSILON_C_APP: float = 0.11
# 初始接近度目標分數（0=基準, 1=臨界點）。
# 轉換方式：正規化 SBERT 方向後縮放至 WILL_HEADROOM × EPSILON_C_APP。
# 0.5 → 初始接近度 ~40-50%，與驗證過的 H1 制度一致。
const WILL_HEADROOM: float = 0.5

# ── 設定（可在 Inspector 或 init 時覆蓋）────────────────────────────────────
@export var max_cycles: int = 3
@export var failure_threshold: int = 3
@export var step_interval: float = 0.15  # 純呈現節奏（auto-play 觀看時長）；不影響任何 DV
# （response_time_ms 記 0、proximity/位移/遺言皆不依賴它）。0.75→0.15 讓真人 pilot run
# 從 ~3–4 分縮到 ~1 分。n_rounds 不可動（會改軌跡長度→影響 E2/proximity）。見 plan §9 決策2。
@export var n_players: int = 4
@export var n_rounds: int = 200
@export var burn_in: int = 50
@export var api_base_url: String = ""

# ── 狀態變數 ──────────────────────────────────────────────────────────────────
var _state: int = State.IDLE
var _cycle_count: int = 0             # 已完成的週期數（0-based）
var _session_id: String = ""
var _round_count: int = 0
var _will_personality: Array = []     # 9D Space-A from SBERT（已縮放）
var _will_recklessness: float = 0.5   # 遺言魯莽度 R  in  [0,1]（衝動/隨機/好奇 vs 求穩/趨避/耐力）
var _will_intensity: float = 1.0      # 事件強度（intensity_scale），由 R 映射
var _will_cadence: int = APPLY_EVENT_EVERY_DEFAULT  # 事件節奏（每 N 回合），由 R 映射
var _last_proximity: float = 0.0
var _max_proximity: float = 0.0
var _passive_failure_count: int = 0
var _passive_success_count: int = 0
var _step_timer: float = 0.0
var _waiting_for_response: bool = false
var _prev_mean_personality: Array = []   # 上一回合族群平均人格（供 record_rl_step 的 before）
var _step_start_ms: float = 0.0          # step_session() 發出時的 ticks（計算實際步驟時長）
var _test_recording: bool = false        # 本週期是否已成功 start_session（避免崩壞時誤 end）
var _will_text: String = ""              # 玩家輸入的原始遺言文字
var _will_sbert_vector: Array = []       # SBERT 推論原始 9D 向量（未縮放，本週期單條遺言）

# ── 受試者連結（run_id / participant_id）──────────────────────────────────────
# run_id：一位受試者的整個 3 週期 run（進場時生成一次，三週期共用，供後端連結）。
var _run_id: String = ""
# participant_id：naive vs 實驗者的權威判別子（alias/is_human 都 hardcoded 分不開）。
# 實驗者試玩永遠用保留值 "dev"；naive 受試者由 start screen 文字欄填入分配代碼（P01…）。
# run-level：整個 3 週期共用；只在新 run（start()）重置為當前欄位值。
var _participant_id: String = "dev"
# 解耦（2026-06-18）：移除跨週期人格累積。每條生命的起始人格只由「本週期這條遺言」
# 決定，上下輪互不相關。原 iterated/reset A/B 已棄用，reset 語意現為唯一路徑。

# ── 子節點（在 _ready 建立）─────────────────────────────────────────────────
var _rl_client: Node = null
var _infer_client: Node = null
var _event_choice_client: Node = null

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL

	var rl_script = load("res://src/core/RLSessionAPIClient.gd")
	_rl_client = rl_script.new()
	_rl_client.api_base_url = api_base_url
	add_child(_rl_client)
	_rl_client.initialize_completed.connect(_on_session_initialized)
	_rl_client.step_completed.connect(_on_step_completed)
	_rl_client.apply_event_completed.connect(_on_apply_event_completed)
	_rl_client.session_failed.connect(_on_session_failed)

	var infer_script = load("res://src/core/PersonalityInferClient.gd")
	_infer_client = infer_script.new()
	_infer_client.api_base_url = api_base_url
	add_child(_infer_client)
	_infer_client.infer_completed.connect(_on_infer_completed)
	_infer_client.infer_failed.connect(_on_infer_failed)

	var ec_script = load("res://src/core/EventChoiceClient.gd")
	_event_choice_client = ec_script.new()
	_event_choice_client.api_base_url = api_base_url
	add_child(_event_choice_client)
	_event_choice_client.choice_resolved.connect(_on_passive_event_resolved)
	_event_choice_client.request_failed.connect(_on_passive_event_failed)

# ── 公開 API ──────────────────────────────────────────────────────────────────

func get_state() -> int:
	return _state

func get_cycle_count() -> int:
	return _cycle_count

func get_last_proximity() -> float:
	return _last_proximity

func get_session_id() -> String:
	return _session_id

# 設定受試者代碼（naive 用 P01…，實驗者試玩留 "dev"）。由 start screen 文字欄即時餵入。
# 空字串回退 "dev"，確保 naive pilot 必須明確標記（正向標記，不靠 timestamp）。
func set_participant_id(pid: String) -> void:
	var clean := pid.strip_edges()
	_participant_id = clean if clean != "" else "dev"

func get_participant_id() -> String:
	return _participant_id

# 從 IDLE 啟動：進入第一個遺言輸入
func start() -> void:
	if _state != State.IDLE:
		return
	_cycle_count = 0
	_run_id = _gen_run_id()       # 新受試者 run
	_set_state(State.WRITING_WILL)

# WillInputPanel 呼叫：送出遺言文字 → 觸發 SBERT 推論
func submit_will(text: String) -> void:
	if _state != State.WRITING_WILL:
		return
	_will_text = text
	_set_state(State.INFERRING)
	_infer_client.infer(text)

# CollapseScreen 呼叫：開始下一個生命週期
func start_next_cycle() -> void:
	if _state != State.COLLAPSED:
		return
	_cycle_count += 1
	_will_personality = []  # 清除舊的遺言人格，強制玩家重新分析
	if _cycle_count >= max_cycles:
		_set_state(State.SURVEY)
		survey_requested.emit()
	else:
		_set_state(State.WRITING_WILL)

# ── 狀態機內部 ────────────────────────────────────────────────────────────────

func _set_state(new_state: int) -> void:
	_state = new_state
	state_changed.emit(_state)

func _reset_cycle_stats() -> void:
	_round_count = 0
	_last_proximity = 0.0
	_max_proximity = 0.0
	_passive_failure_count = 0
	_passive_success_count = 0
	_step_timer = step_interval
	_waiting_for_response = false
	_session_id = ""

# ── 推論回呼 ──────────────────────────────────────────────────────────────────

func _apply_sub_critical(vector: Array, headroom: float) -> Array:
	# 1. 計算 SBERT 相對 BASELINE 的方向向量
	# 2. 正規化後縮放到 headroom × EPSILON_C_APP 的固定 L2 距離
	# 這樣初始接近度 ~ headroom，不受 SBERT 值域影響
	var n: int = min(vector.size(), BASELINE_ATTRACTOR.size())
	var offset: Array = []
	var norm_sq: float = 0.0
	for i in range(n):
		var d: float = float(vector[i]) - BASELINE_ATTRACTOR[i]
		offset.append(d)
		norm_sq += d * d
	var norm: float = sqrt(norm_sq)
	if norm < 1e-6:
		return BASELINE_ATTRACTOR.duplicate()
	var scale: float = EPSILON_C_APP * headroom / norm
	var result: Array = []
	for i in range(n):
		result.append(BASELINE_ATTRACTOR[i] + offset[i] * scale)
	return result

# 由 SBERT 人格算出「魯莽度」R in [0,1]：衝動+隨機+好奇 vs 風險趨避+求穩+耐力。
# 注意：起始接近度（距 baseline 距離）對所有遺言幾乎相同（SBERT 值域所限），
# 故「命運差異」改由事件強度/節奏承載，而非起始 proximity。
func _compute_recklessness(vector: Array) -> float:
	if vector.size() < 9:
		return 0.5
	# FEATURE_NAMES 索引：impulsiveness0, risk_aversion3, endurance5,
	# randomness6, stability_seeking7, curiosity8
	var raw: float = (
		float(vector[0]) + float(vector[6]) + float(vector[8])
		- float(vector[3]) - float(vector[7]) - float(vector[5])
	) / 6.0
	# sigmoid 銳化到 [0,1]（與後端校準腳本一致：k=3）
	return 1.0 / (1.0 + exp(-3.0 * raw))

# 一位受試者整個 3 週期 run 的唯一 id（時間戳 + 隨機，足夠唯一）。
func _gen_run_id() -> String:
	var ts: String = str(int(Time.get_unix_time_from_system() * 1000.0))
	var rnd: String = "%08x%08x" % [randi(), randi()]
	return "run_%s_%s" % [ts, rnd]

func _on_infer_completed(vector: Array) -> void:
	_will_sbert_vector = vector.duplicate()   # 本週期單條遺言原始向量（雷達/生態用）

	# 解耦：起始人格只由本週期這條遺言決定，不跨週期累積；上下輪互不相關。
	# 正規化方向後縮放到 WILL_HEADROOM × EPSILON_C_APP（起始 proximity 固定 ~44%）。
	_will_personality = _apply_sub_critical(vector, WILL_HEADROOM)
	# 魯莽度 → 事件強度/節奏，由本條遺言算出。
	_will_recklessness = _compute_recklessness(vector)
	_will_intensity = lerpf(INTENSITY_MIN, INTENSITY_MAX, _will_recklessness)
	_will_cadence = int(round(lerpf(float(CADENCE_CALM), float(CADENCE_RECKLESS), _will_recklessness)))
	_will_cadence = clampi(_will_cadence, CADENCE_RECKLESS, CADENCE_CALM)
	# 回到遺言輸入狀態，等待玩家按「確認，開始新的一生」
	_set_state(State.WRITING_WILL)
	infer_preview_ready.emit(vector)  # 原始 SBERT 向量供雷達圖顯示；_will_personality 是縮放版供遊戲使用
	will_dynamics_ready.emit(_will_recklessness, _will_intensity, _will_cadence)

# 玩家在 WillInputPanel 按「確認」後呼叫此函數，真正初始化 session
func confirm_will() -> void:
	if _state != State.WRITING_WILL or _will_personality.is_empty():
		return
	_reset_cycle_stats()
	var payload := {
		"n_players": n_players,
		"n_rounds": n_rounds,
		"burn_in": burn_in,
		"seed": int(randf() * 100000),
		"fixed_personality_vector": _will_personality,
		"space_a_events_enabled": true,
	}
	print("[DLC] 初始化 session，遺言人格（sub-critical 縮放後）長度=%d" % _will_personality.size())
	_set_state(State.INFERRING)
	_rl_client.initialize_session(payload)

func _on_infer_failed(error: String) -> void:
	push_error("[DLC] SBERT 推論失敗：%s" % error)
	_set_state(State.WRITING_WILL)

func _on_session_initialized(sid: String, initial_snapshot: Dictionary) -> void:
	_session_id = sid
	var prox = float(initial_snapshot.get("bifurcation_proximity", 0.0))
	_last_proximity = prox
	_max_proximity = prox
	_prev_mean_personality = initial_snapshot.get("mean_personality", [])
	print("[DLC] Session 初始化 sid=%s  初始接近度=%.3f" % [sid.left(8), prox])
	# 開始實驗資料記錄：先寫入遺言診斷，再 ab-test 分組 → /player-test/start。
	if has_node("/root/PlayerTestSessionClient"):
		PlayerTestSessionClient.set_will_metadata(
			_will_text,
			_will_sbert_vector,
			_will_personality,
			_will_recklessness,
			_will_intensity,
			_will_cadence,
		)
		PlayerTestSessionClient.start_session(sid, _run_id, _cycle_count, _participant_id)
		_test_recording = true
	cycle_started.emit(_cycle_count, max_cycles)
	snapshot_updated.emit(initial_snapshot)
	_set_state(State.RUNNING)
	_step_timer = step_interval

func _on_session_failed(error: String) -> void:
	push_error("[DLC] Session 失敗：%s" % error)
	if _state == State.INFERRING or _state == State.RUNNING:
		_set_state(State.WRITING_WILL)

# ── 自動步進 ──────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if _state != State.RUNNING or _waiting_for_response:
		return
	_step_timer -= delta
	if _step_timer <= 0.0:
		_waiting_for_response = true
		_step_start_ms = Time.get_ticks_msec()
		_rl_client.step_session(_session_id)

func _on_step_completed(_sid: String, snapshot: Dictionary) -> void:
	_round_count += 1
	var prox_before := _last_proximity
	var prox := float(snapshot.get("bifurcation_proximity", 0.0))
	_last_proximity = prox
	_max_proximity = maxf(_max_proximity, prox)
	snapshot_updated.emit(snapshot)

	var is_event_round: bool = _will_cadence > 0 and _round_count % _will_cadence == 0

	# 記錄本回合到實驗 trajectory（族群平均人格位移 + proximity；事件回合標記 personality_shift）
	if _test_recording and has_node("/root/PlayerTestSessionClient"):
		var mean_now: Array = snapshot.get("mean_personality", [])
		if mean_now.size() == 9:
			var before: Array = _prev_mean_personality if _prev_mean_personality.size() == 9 else mean_now
			# 自動遊玩設計：人類輸入只在「寫遺言」一步，逐回合無真人反應時間。
			# 不可把 RL 自動步進的機器往返時間（~83ms）當成 response_time_ms，
			# 否則分析腳本的 bot 過濾器（<500ms）會把合法 session 誤判剔除。記 0 讓過濾跳過。
			PlayerTestSessionClient.record_rl_step(
				before, mean_now, prox_before, prox, _round_count,
				"personality_shift" if is_event_round else "none",
				0.0
			)
			_prev_mean_personality = mean_now

	# 人格事件（節奏 _will_cadence、強度 _will_intensity 皆由遺言魯莽度決定）
	# A/B 分組：experiment=定向事件 / control=隨機方向事件（透過 PlayerTestSessionClient.group 讀取）
	if is_event_round:
		var ab_group := "experiment"
		if has_node("/root/PlayerTestSessionClient") and not PlayerTestSessionClient.group.is_empty():
			ab_group = PlayerTestSessionClient.group
		_rl_client.apply_event(_session_id, ab_group, _will_intensity)
		# _waiting_for_response 保持 true，等 apply-event 回來
	else:
		_waiting_for_response = false
		_step_timer = step_interval

	# 被動事件（apply-event 完成後也可能觸發，但 EventChoiceClient 用獨立 http）
	if PASSIVE_EVENT_EVERY > 0 and _round_count % PASSIVE_EVENT_EVERY == 0:
		var mean_pv: Array = snapshot.get("mean_personality", [])
		if mean_pv.size() == 9:
			_event_choice_client.request_choice(mean_pv)

	# 崩壞檢查
	if prox >= COLLAPSE_PROXIMITY and _passive_failure_count >= failure_threshold:
		_trigger_collapse(prox_before, "proximity+passive_failure")
		return

	# 回合上限
	var phase: String = snapshot.get("phase", "")
	if phase == "ended":
		_trigger_collapse(prox_before, "phase_ended")
	elif _round_count >= n_rounds:
		_trigger_collapse(prox_before, "max_rounds")

func _on_apply_event_completed(_sid: String, result: Dictionary) -> void:
	var prox_after := float(result.get("bifurcation_proximity",
		result.get("proximity", _last_proximity)))
	_last_proximity = prox_after
	_max_proximity = maxf(_max_proximity, prox_after)
	apply_event_logged.emit(_round_count, _last_proximity, prox_after)
	_waiting_for_response = false
	_step_timer = step_interval

# ── 被動事件 ──────────────────────────────────────────────────────────────────

func _on_passive_event_resolved(result: Dictionary) -> void:
	var success: bool = result.get("outcome", {}).get("success", true)
	if success:
		_passive_success_count += 1
	else:
		_passive_failure_count += 1
	passive_event_logged.emit(result)

func _on_passive_event_failed(_error: String) -> void:
	pass  # 靜默失敗，不中斷遊戲流程

# ── 崩壞 ──────────────────────────────────────────────────────────────────────

func _trigger_collapse(_prox_before: float = 0.0, reason: String = "") -> void:
	if _state != State.RUNNING:
		return
	var stats := {
		"cycle": _cycle_count,
		"rounds_survived": _round_count,
		"max_proximity": _max_proximity,
		"final_proximity": _last_proximity,
		"passive_success": _passive_success_count,
		"passive_failure": _passive_failure_count,
		"collapse_reason": reason,
		# 生態評分用「玩家遺言人格」（玩家主動選的），非裝置驅動的終態漂移，
		# 才能讓「為了分數改選吃香人格」的誘因閉環成立。原始 SBERT 9D。
		"will_personality_9d": _will_sbert_vector.duplicate(),
	}
	print("[DLC] 世界崩壞！週期=%d  存活=%d回合  最高接近度=%.3f  失敗=%d  原因=%s" % [
		_cycle_count, _round_count, _max_proximity, _passive_failure_count, reason
	])
	# 結束本週期的實驗記錄 → /player-test/end（後端 _p7h_save 持久化此 session）
	if _test_recording and has_node("/root/PlayerTestSessionClient"):
		PlayerTestSessionClient.end_session(false, reason)  # 靜默結束：存資料但不觸發問卷
		_test_recording = false
	_set_state(State.COLLAPSED)
	collapse_triggered.emit(stats)
