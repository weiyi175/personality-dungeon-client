# res://src/core/PlayerTestSessionClient.gd
# P7-H 實驗協調器（autoload）：管理一位玩家的完整測試會話生命週期。
#
# 生命週期：
#   start_session(sid)
#     → POST /bifurcation/ab-test/assign  取得 group (control|experiment)
#     → POST /player-test/start
#   遊戲進行中：
#     EventSequencePlayer.step_applied / PlayerManager.personality_changed
#     → POST /player-test/step  (記錄 before/after + proximity + 回應時間)
#   end_session()
#     → POST /player-test/end → emit survey_requested
#   submit_survey(q1,q2,q3,...)
#     → POST /survey/submit
#
# 註冊為 Autoload（在 PlayerManager / BifurcationController / EventSequencePlayer 之後）。
extends Node

# ── 信號 ─────────────────────────────────────────────────────────────────────
signal session_started(session_id: String, group: String)
signal step_recorded(step_index: int)
signal session_ended(summary: Dictionary)
signal survey_requested(session_id: String, group: String)
signal survey_submitted(session_id: String)
signal test_error(message: String)

# ── 設定 ─────────────────────────────────────────────────────────────────────
@export var api_base_url: String = ""

# ── 狀態 ─────────────────────────────────────────────────────────────────────
var session_id: String = ""
var group: String = ""
var active: bool = false

# ── 受試者連結欄位 ───────────────────────────────────────────────────────────
# run_id：整個 3 週期 run（由 DLC 生成，供後端連結）；cycle_index：本週期 0/1/2。
# 人格迭代 A/B（iterated/reset）已於 2026-06-18 棄用——生命已解耦，不再有跨輪累積。
var run_id: String = ""
var cycle_index: int = 0
# naive vs 實驗者權威判別子：naive 受試者填分配代碼（P01…），實驗者試玩保留 "dev"。
# 由 DLC 在 start_session 帶入；analyzer 只納入 pilot allowlist 的 participant_id。
var participant_id: String = "dev"

var _last_before: Array = []
var _last_proximity: float = 0.0
var _step_index: int = 0
var _last_action_text: String = ""
var _last_action_time_ms: float = 0.0

var _http_life: HTTPRequest   # assign / start / end / survey（序列）
var _life_mode: String = ""   # 追蹤 life http 當前用途

# 遺言診斷欄位（由 DungeonLifecycleController 在 start_session 前呼叫 set_will_metadata 設定）
var _will_text: String = ""
var _will_sbert_vector: Array = []
var _will_personality_vector: Array = []
var _will_recklessness: float = -1.0
var _will_intensity: float = -1.0
var _will_cadence: int = -1
var _collapse_reason: String = ""

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	_http_life = HTTPRequest.new()
	_http_life.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http_life)
	_http_life.request_completed.connect(_on_life_completed)

	# 自動掛接（autoload 依賴在前）
	if has_node("/root/PlayerManager"):
		PlayerManager.personality_changed.connect(_cache_before)
	if has_node("/root/BifurcationController"):
		BifurcationController.proximity_updated.connect(_cache_proximity)
	if has_node("/root/EventSequencePlayer"):
		EventSequencePlayer.step_applied.connect(_on_event_step)
		print("[PlayerTestSessionClient] 已連接 EventSequencePlayer")

# ── 公開 API ──────────────────────────────────────────────────────────────────

func set_will_metadata(
		will_text: String,
		sbert_vector: Array,
		personality_vector: Array,
		recklessness: float,
		intensity: float,
		cadence: int) -> void:
	_will_text = will_text
	_will_sbert_vector = sbert_vector.duplicate()
	_will_personality_vector = personality_vector.duplicate()
	_will_recklessness = recklessness
	_will_intensity = intensity
	_will_cadence = cadence

func start_session(sid: String, run_id_param: String = "", cycle_index_param: int = 0, participant_id_param: String = "dev") -> void:
	if active:
		test_error.emit("已有進行中的會話")
		return
	session_id = sid
	run_id = run_id_param
	cycle_index = cycle_index_param
	participant_id = participant_id_param if participant_id_param.strip_edges() != "" else "dev"
	_step_index = 0
	_collapse_reason = ""
	_last_action_time_ms = Time.get_ticks_msec()
	# 先分組（assign），回呼後再 start。帶 run_id 供後端連結三週期。
	# 帶 participant_id → 後端配臂平衡只數 pilot-eligible（dev 試玩不污染 naive 配臂）。
	_life_mode = "assign"
	_post(_http_life, "/bifurcation/ab-test/assign",
		{"session_id": sid, "run_id": run_id, "participant_id": participant_id})

# 記錄玩家的決策文字（供 step 的 action_text 與回應時間使用）
func note_action(text: String) -> void:
	_last_action_text = text.left(100)
	_last_action_time_ms = Time.get_ticks_msec()

func end_session(emit_survey: bool = true, collapse_reason: String = "") -> void:
	if not active:
		return
	if not collapse_reason.is_empty():
		_collapse_reason = collapse_reason
	_life_mode = "end" if emit_survey else "end_silent"
	_post(_http_life, "/player-test/end", {
		"session_id": session_id,
		"collapse_reason": _collapse_reason,
	})

# proximity_before/after 分開傳，事件回合標記真實 event_type，
# 讓後端 tracker 的 max_proximity / n_critical_crossings / n_bifurcation_events 都正確。
func record_rl_step(pv_before: Array, pv_after: Array,
		prox_before: float, prox_after: float, round_n: int,
		event_type: String = "none", response_time_ms: float = 0.0) -> void:
	if not active or session_id.is_empty():
		return
	_post_step("/player-test/step", {
		"session_id": session_id,
		"action_text": "rl_step_%d" % round_n,
		"personality_before": pv_before,
		"personality_after": pv_after,
		"proximity_before": prox_before,
		"proximity_after": prox_after,
		"event_type": event_type,
		"response_time_ms": response_time_ms,
	})

func submit_survey(q1: int, q2: int, q3: int, q4: int = 0,
		q1_comment: String = "", q2_comment: String = "",
		q3_comment: String = "", overall: String = "",
		manipulation_awareness: String = "") -> void:
	_life_mode = "survey"
	_post(_http_life, "/survey/submit", {
		"session_id": session_id,
		"group": group,
		"q1_naturalness": q1,
		"q2_fun": q2,
		"q3_replay": q3,
		"q4_continuity": q4,   # 人格迭代研究的 secondary DV（角色延續感）
		"manipulation_awareness": manipulation_awareness,  # 開放 debrief（操弄察覺稽核）
		"q1_comment": q1_comment,
		"q2_comment": q2_comment,
		"q3_comment": q3_comment,
		"overall_comments": overall,
	})

# ── 內部：快取 ────────────────────────────────────────────────────────────────

func _cache_before(personality: Dictionary) -> void:
	_last_before = _vec(personality)

func _cache_proximity(proximity: float, _is_critical: bool) -> void:
	_last_proximity = proximity

func _vec(personality: Dictionary) -> Array:
	var arr: Array = []
	if has_node("/root/PlayerManager"):
		for key in PlayerManager.TRAIT_KEYS:
			arr.append(float(personality.get(key, 0.0)))
	return arr

# ── 內部：事件步驟 → /player-test/step ────────────────────────────────────────

func _on_event_step(_evt_index: int, _feature_deltas: Dictionary, proximity: float) -> void:
	if not active or session_id.is_empty():
		return
	var after: Array = []
	if has_node("/root/PlayerManager"):
		after = _vec(PlayerManager.personality)
	var now := Time.get_ticks_msec()
	var rt := float(now - _last_action_time_ms)
	_last_action_time_ms = now

	_post_step("/player-test/step", {
		"session_id": session_id,
		"action_text": _last_action_text,
		"personality_before": _last_before if not _last_before.is_empty() else after,
		"personality_after": after,
		"proximity_before": _last_proximity,
		"proximity_after": proximity,
		"event_type": "personality_shift" if group == "experiment" else "random_event",
		"response_time_ms": rt,
	})

# ── 內部：HTTP ────────────────────────────────────────────────────────────────

func _post(http: HTTPRequest, path: String, payload: Dictionary) -> void:
	var body := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := http.request(api_base_url + path, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		test_error.emit("%s 請求啟動失敗 code=%d" % [path, err])

# 每次建新的 HTTPRequest，完成後自動釋放，避免並發 ERR_BUSY。
func _post_step(path: String, payload: Dictionary) -> void:
	var http := HTTPRequest.new()
	http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(http)
	var full_path := path
	http.request_completed.connect(
		func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
			if result == HTTPRequest.RESULT_SUCCESS and code == 200:
				var data := _parse(body)
				_step_index = int(data.get("step_index", _step_index))
				step_recorded.emit(_step_index)
			else:
				test_error.emit("%s HTTP %d" % [full_path, code])
			http.queue_free()
	)
	var body_str := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := http.request(api_base_url + path, headers, HTTPClient.METHOD_POST, body_str)
	if err != OK:
		test_error.emit("%s 請求啟動失敗 code=%d" % [path, err])
		http.queue_free()

func _on_life_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		test_error.emit("%s HTTP %d" % [_life_mode, response_code])
		return
	var data := _parse(body)

	match _life_mode:
		"assign":
			group = data.get("group", "")
			# 把組別告知 BifurcationController，使事件序列依組別正確產生
			# （experiment=v1 對齊 / control=隨機方向）。這是 A/B 操作變項生效的關鍵。
			if has_node("/root/BifurcationController"):
				BifurcationController.ab_group = group
			# 分組完成 → 正式 start（附帶遺言診斷 + 人格迭代欄位）
			_life_mode = "start"
			_post(_http_life, "/player-test/start", {
				"session_id": session_id,
				"group": group,
				"player_alias": "player",
				"is_human": true,
				"will_text": _will_text,
				"will_sbert_vector": _will_sbert_vector,
				"will_personality_vector": _will_personality_vector,
				"will_recklessness": _will_recklessness,
				"will_intensity": _will_intensity,
				"will_cadence": _will_cadence,
				# 連結同一受試者三週期（人格迭代已棄用；生命解耦、無跨輪累積）
				"run_id": run_id,
				"cycle_index": cycle_index,
				# naive vs 實驗者權威判別子（預設 dev）
				"participant_id": participant_id,
			})
		"start":
			active = true
			# 新會話開始：清空上一會話殘留的事件累積位移。
			if has_node("/root/PlayerManager") and PlayerManager.has_method("reset_event_offset"):
				PlayerManager.reset_event_offset()
			session_started.emit(session_id, group)
		"end":
			active = false
			session_ended.emit(data)
			survey_requested.emit(session_id, group)
		"end_silent":
			active = false
			session_ended.emit(data)
			# survey_requested 不發出（DLC 的資料上傳路徑，不需要問卷）
		"survey":
			survey_submitted.emit(session_id)

func _parse(body: PackedByteArray) -> Dictionary:
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return {}
	var d: Variant = json.data
	return d if d is Dictionary else {}
