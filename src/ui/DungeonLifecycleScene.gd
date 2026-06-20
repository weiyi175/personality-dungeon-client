# res://src/ui/DungeonLifecycleScene.gd
# 地牢生命週期根場景：整合三個子畫面 + DungeonLifecycleController。
# 負責信號串接、畫面切換、GameScreen 佈局建構。
extends Control

# ── 子節點引用（在 tscn 中宣告，_ready 中取得）────────────────────────────
@onready var _controller: Node = $DungeonLifecycleController
@onready var _will_screen: Control = $WillScreen
@onready var _game_screen: Control = $GameScreen
@onready var _collapse_screen: Control = $CollapseScreen

var _prev_state: int = -1  # 追蹤上一個狀態，防止 INFERRING→WRITING_WILL 時清空預覽

# 實驗資料記錄由 DungeonLifecycleController 驅動 PlayerTestSessionClient（autoload）；
# 本場景只訂閱其信號以在崩壞畫面顯示上傳狀態。

# ── GameScreen 子元件（動態建構）────────────────────────────────────────────
var _left_panel: VBoxContainer
var _cycle_label: Label
var _round_label: Label
var _proximity_label: Label
var _failure_label: Label
var _proximity_meter: Control
var _event_log: Control
var _radar_chart: Control
var _survey_panel: Control

# ── 雷達圖基準（讓遊戲中雷達反映遺言個性，而非固定的 sub-critical 基線）────────
# 原始 SBERT 向量（遺言分析後由 infer_preview_ready 儲存）
var _raw_sbert_vector: Array = []
# Session 開始時的初始 mean_personality（用於計算 drift）
var _initial_mean_personality: Array = []

func _ready() -> void:
	_build_game_screen()
	_build_survey_panel()
	_wire_signals()
	# 訂閱實驗記錄協調器的信號（上傳狀態顯示）
	if has_node("/root/PlayerTestSessionClient"):
		PlayerTestSessionClient.session_ended.connect(_on_test_session_ended)
		PlayerTestSessionClient.test_error.connect(_on_test_error)
	_controller.start()

func _build_survey_panel() -> void:
	var survey_script = load("res://src/ui/SurveyPanel.gd")
	_survey_panel = survey_script.new()
	_survey_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_survey_panel.visible = false
	# 加到根場景，覆蓋所有子畫面，與 state 無關
	add_child(_survey_panel)
	_survey_panel.survey_completed.connect(_on_survey_completed)

# ── GameScreen 佈局建構 ───────────────────────────────────────────────────────

func _build_game_screen() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.08)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_screen.add_child(bg)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", 0)
	_game_screen.add_child(hbox)

	# ── 左欄：狀態面板 ────────────────────────────────────────────────────
	_left_panel = VBoxContainer.new()
	_left_panel.custom_minimum_size = Vector2(200, 0)
	_left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_panel.add_theme_constant_override("separation", 10)
	var left_bg := PanelContainer.new()
	left_bg.custom_minimum_size = Vector2(200, 0)
	left_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_child(left_bg)
	left_bg.add_child(_left_panel)

	_cycle_label = _make_label("週期 1 / 3", 14, Color(0.8, 0.7, 1.0))
	_round_label = _make_label("回合 0", 13, Color(0.7, 0.75, 0.85))
	_proximity_label = _make_label("接近度 —", 13, Color(0.4, 1.0, 0.5))
	_failure_label = _make_label("失敗 0 / 3", 13, Color(0.9, 0.65, 0.3))
	_left_panel.add_child(_cycle_label)
	_left_panel.add_child(_round_label)
	_left_panel.add_child(HSeparator.new())

	# ProximityMeter
	var pm_script = load("res://src/ui/ProximityMeter.gd")
	_proximity_meter = pm_script.new()
	_left_panel.add_child(_proximity_meter)
	_left_panel.add_child(_proximity_label)
	_left_panel.add_child(_failure_label)

	# ── 中欄：事件日誌 ────────────────────────────────────────────────────
	var mid_container := PanelContainer.new()
	mid_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_child(mid_container)

	var mid_vbox := VBoxContainer.new()
	mid_vbox.add_theme_constant_override("separation", 4)
	mid_container.add_child(mid_vbox)

	var log_title := _make_label("事件紀錄", 13, Color(0.6, 0.6, 0.8))
	mid_vbox.add_child(log_title)

	var log_script = load("res://src/ui/EventLogPanel.gd")
	_event_log = log_script.new()
	_event_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_vbox.add_child(_event_log)

	# ── 右欄：雷達 + 世界狀態 ─────────────────────────────────────────────
	# 右欄加寬 20（240→260），從中欄事件框「借」20px：右欄整體左移 20，
	# 連帶雷達左移 20。標題以 margin_left 補回 20 維持原 x（族群人格不動），
	# 雷達以 margin_top 下移 10。
	var right_container := PanelContainer.new()
	right_container.custom_minimum_size = Vector2(260, 0)
	right_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_child(right_container)

	var right_vbox := VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 8)
	right_container.add_child(right_vbox)

	# 標題：左 margin 20 抵銷右欄左移，維持「族群人格」原位置
	var title_margin := MarginContainer.new()
	title_margin.add_theme_constant_override("margin_left", 20)
	right_vbox.add_child(title_margin)
	var radar_title := _make_label("族群人格", 13, Color(0.6, 0.6, 0.8))
	title_margin.add_child(radar_title)

	# 雷達：上 margin 10 下移，不影響標題
	var radar_margin := MarginContainer.new()
	radar_margin.add_theme_constant_override("margin_top", 10)
	right_vbox.add_child(radar_margin)
	var radar_script = load("res://src/ui/RadarChart.gd")
	_radar_chart = radar_script.new()
	_radar_chart.custom_minimum_size = Vector2(220, 220)
	radar_margin.add_child(_radar_chart)

	# 問卷面板移到根場景 _ready 建立，不在 _build_game_screen 裡

# ── 信號串接 ──────────────────────────────────────────────────────────────────

func _wire_signals() -> void:
	# Controller → 狀態切換
	_controller.state_changed.connect(_on_state_changed)
	_controller.snapshot_updated.connect(_on_snapshot_updated)
	_controller.apply_event_logged.connect(_on_apply_event_logged)
	_controller.passive_event_logged.connect(_on_passive_event_logged)
	_controller.collapse_triggered.connect(_on_collapse_triggered)
	_controller.cycle_started.connect(_on_cycle_started)
	_controller.survey_requested.connect(_on_survey_requested)

	# WillInputPanel → Controller
	var will_panel: Node = _will_screen.get_node_or_null("WillInputPanel")
	if will_panel == null:
		will_panel = _will_screen
	if will_panel:
		if will_panel.has_signal("will_submitted"):
			will_panel.will_submitted.connect(_on_will_submitted)
		if will_panel.has_signal("will_confirmed"):
			will_panel.will_confirmed.connect(func(): _controller.confirm_will())

	# Controller → WillScreen 預覽（SBERT 完成後）
	_controller.infer_preview_ready.connect(_on_infer_for_preview)
	_controller.will_dynamics_ready.connect(_on_will_dynamics_ready)

	# CollapseScreen 按鈕 → Controller
	_collapse_screen.next_cycle_pressed.connect(_controller.start_next_cycle)
	_collapse_screen.survey_pressed.connect(_on_survey_requested)

# ── Controller 信號處理 ───────────────────────────────────────────────────────

func _on_state_changed(new_state: int) -> void:
	const S = DungeonLifecycleController.State
	_will_screen.visible = (new_state == S.WRITING_WILL or new_state == S.INFERRING)
	_game_screen.visible = (new_state == S.RUNNING or new_state == S.SURVEY)
	_collapse_screen.visible = (new_state == S.COLLAPSED)

	if new_state == S.WRITING_WILL:
		# 只在新週期開始（非 SBERT 分析返回）時重置遺言面板
		if _prev_state != S.INFERRING:
			var wp = _get_will_panel()
			if wp and wp.has_method("reset"):
				wp.reset()
	_prev_state = new_state

func _on_snapshot_updated(snapshot: Dictionary) -> void:
	var round_num: int = int(snapshot.get("round", 0))
	var prox := float(snapshot.get("bifurcation_proximity", 0.0))
	var failures: int = _controller._passive_failure_count

	_round_label.text = "回合 %d" % round_num
	_proximity_label.text = "接近度 %.1f%%" % (prox * 100.0)
	_failure_label.text = "失敗 %d / %d" % [failures, _controller.failure_threshold]

	# ProximityMeter（它有自己的 update_proximity 方法）
	if _proximity_meter and _proximity_meter.has_method("update_proximity"):
		_proximity_meter.update_proximity(prox, prox >= 0.8)

	# RadarChart：以原始 SBERT 向量為基準，疊加 mean_personality 的 drift。
	# 這樣不同遺言在遊戲中呈現不同形狀，且隨事件有可見變化。
	if _radar_chart and snapshot.has("mean_personality"):
		var mp: Array = snapshot["mean_personality"]
		const KEYS = ["impulsiveness","assertiveness","optimism","risk_aversion",
			"suspicion","endurance","randomness","stability_seeking","curiosity"]
		# 首個 snapshot（round==0）：記錄初始 mean_personality 作為 drift 基準
		if round_num == 0 and _initial_mean_personality.is_empty():
			_initial_mean_personality = mp.duplicate()
		var pv := {}
		for i in range(min(mp.size(), KEYS.size())):
			if not _raw_sbert_vector.is_empty() and not _initial_mean_personality.is_empty() \
					and i < _raw_sbert_vector.size() and i < _initial_mean_personality.size():
				# drift = 本回的 mean_personality 相對初始值的變化量
				var drift: float = float(mp[i]) - float(_initial_mean_personality[i])
				pv[KEYS[i]] = clamp(float(_raw_sbert_vector[i]) + drift, -1.0, 1.0)
			else:
				pv[KEYS[i]] = float(mp[i])
		_radar_chart.current_values = pv
		_radar_chart.queue_redraw()

	# 崩壞警告
	if prox >= 0.8 and _controller._passive_failure_count < _controller.failure_threshold:
		if _event_log.has_method("add_collapse_warning"):
			_event_log.add_collapse_warning()

func _on_apply_event_logged(round_num: int, prox_before: float, prox_after: float) -> void:
	if _event_log and _event_log.has_method("add_apply_event"):
		_event_log.add_apply_event(round_num, prox_before, prox_after)

func _on_passive_event_logged(result: Dictionary) -> void:
	if _event_log and _event_log.has_method("add_passive_event"):
		_event_log.add_passive_event(result)

func _on_cycle_started(cycle_num: int, max_cycles: int) -> void:
	_cycle_label.text = "週期 %d / %d" % [cycle_num + 1, max_cycles]
	if _event_log:
		_event_log.clear()
		_event_log.add_system("── 生命週期 %d 開始 ──" % (cycle_num + 1))

func _on_collapse_triggered(stats: Dictionary) -> void:
	var extended_stats := stats.duplicate()
	extended_stats["max_cycles"] = _controller.max_cycles
	var is_last: bool = (int(stats.get("cycle", 0)) + 1) >= _controller.max_cycles
	_collapse_screen.show_collapse(extended_stats, is_last)
	# DLC 已在崩壞時呼叫 PlayerTestSessionClient.end_session()；這裡只顯示上傳進度。
	_collapse_screen.show_upload_status("上傳資料中…", true)

# PlayerTestSessionClient.session_ended → /player-test/end 完成（後端已持久化）
func _on_test_session_ended(summary: Dictionary) -> void:
	var n_steps: int = int(summary.get("n_steps", 0))
	var max_prox: float = float(summary.get("max_proximity", 0.0))
	_collapse_screen.show_upload_status(
		"✓ 資料已儲存（%d 步，峰值接近度 %.0f%%）" % [n_steps, max_prox * 100.0]
	)

func _on_test_error(message: String) -> void:
	_collapse_screen.show_upload_status("⚠ 記錄失敗：%s" % message, false)

func _on_survey_requested() -> void:
	_collapse_screen.visible = false
	_game_screen.visible = false
	_will_screen.visible = false
	_survey_panel.visible = true
	if _survey_panel.has_method("show_survey"):
		_survey_panel.show_survey()

func _on_survey_completed() -> void:
	print("[DungeonLifecycleScene] 問卷完成，感謝參與！")
	# 可在此跳轉到結束畫面或關閉

# ── 遺言提交 ──────────────────────────────────────────────────────────────────

func _on_will_submitted(text: String) -> void:
	# 玩家按「分析」→ 觸發 SBERT，結果由 _controller.infer_preview_ready 回傳
	var ctrl_state: int = _controller.get_state()
	const S = DungeonLifecycleController.State
	if ctrl_state == S.WRITING_WILL:
		if not _controller._infer_client.infer_failed.is_connected(_on_infer_preview_failed):
			_controller._infer_client.infer_failed.connect(_on_infer_preview_failed, CONNECT_ONE_SHOT)
		_controller.submit_will(text)

func _on_infer_for_preview(raw_vector: Array) -> void:
	# 儲存原始 SBERT 向量，供遊戲雷達圖以此為基準顯示遺言個性
	_raw_sbert_vector = raw_vector.duplicate()
	# 新遺言意味著新週期，重置 drift 基準
	_initial_mean_personality = []
	var wp = _get_will_panel()
	if wp and wp.has_method("show_analysis"):
		wp.show_analysis(raw_vector, 0.0)

func _on_infer_preview_failed(error: String) -> void:
	var wp = _get_will_panel()
	if wp and wp.has_method("show_error"):
		wp.show_error(error)

func _on_will_dynamics_ready(recklessness: float, intensity: float, cadence: int) -> void:
	var wp = _get_will_panel()
	if wp and wp.has_method("show_dynamics"):
		wp.show_dynamics(recklessness, intensity, cadence)

func _scale_sub_critical(vector: Array) -> Array:
	const BASELINE := [0.772, 0.724, 0.611, -0.923, -0.432, 0.289, 0.697, -0.471, 0.811]
	const EPSILON_C_APP := 0.11
	const HEADROOM := 0.5
	var n: int = min(vector.size(), BASELINE.size())
	var offset: Array = []
	var norm_sq: float = 0.0
	for i in range(n):
		var d: float = float(vector[i]) - BASELINE[i]
		offset.append(d)
		norm_sq += d * d
	var norm: float = sqrt(norm_sq)
	if norm < 1e-6:
		return Array(BASELINE)
	var scale: float = EPSILON_C_APP * HEADROOM / norm
	var result: Array = []
	for i in range(n):
		result.append(BASELINE[i] + offset[i] * scale)
	return result

func _estimate_proximity(vector: Array) -> float:
	# 縮放後 L2 距離 = EPSILON_C_APP × HEADROOM → 接近度 ≈ HEADROOM
	const BASELINE := [0.772, 0.724, 0.611, -0.923, -0.432, 0.289, 0.697, -0.471, 0.811]
	const EPSILON_C_APP := 0.11
	if vector.size() < 9:
		return 0.0
	var dist_sq := 0.0
	for i in range(9):
		var d: float = float(vector[i]) - BASELINE[i]
		dist_sq += d * d
	return clampf(sqrt(dist_sq) / EPSILON_C_APP, 0.0, 1.0)

func _get_will_panel() -> Node:
	var wp = _will_screen.get_node_or_null("WillInputPanel")
	return wp if wp != null else _will_screen

# ── 工具 ──────────────────────────────────────────────────────────────────────

func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl
