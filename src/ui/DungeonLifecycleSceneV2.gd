# res://src/ui/DungeonLifecycleSceneV2.gd
# 沉浸式地下城生命週期場景（V2）。
#
# 與現役 DungeonLifecycleScene 共用同一支 DungeonLifecycleController、WillInputPanel、
# CollapseScreen，純呈現層 —— 只訂閱 controller 既有信號，不反向改資料（規格鐵律見
# plans/DungeonLifecycleSceneV2_實作規格.md §0.3）。
#
# 三個畫面：
#   1. 遺言介面 WillScreen   —— WillInputPanel（撰寫遺言 / 分析人格 / 雷達 / 後端呼叫）
#   2. 遊戲介面 GameScreen   —— 中央走路角色（SkeletonCutoutDemo 三模式）+ 背景；
#                              左上 HUD（接近度 / 失敗 X/3 / 回合 / LV / 職業）；右上人格雷達。
#   3. 事件觸發              —— apply_event → 右側飄字（角色續走）；
#                              passive_event → 中央蒙版彈窗 ABCD（角色停步、agent 自動點選後關閉）。
extends Control

# ── 子節點引用（tscn 宣告）──────────────────────────────────────────────────
@onready var _controller: Node = $DungeonLifecycleController
@onready var _will_screen: Control = $WillScreen
@onready var _game_screen: Control = $GameScreen
@onready var _collapse_screen: Control = $CollapseScreen

# ── SkeletonCutoutDemo 動作模式（該腳本無 class_name，用整數對應 enum）──────────
const ANIM_WALK: int = 0
const ANIM_IDLE: int = 1
const ANIM_SWORD: int = 2

# 9D 特徵順序（與 controller FEATURE_NAMES 一致）
const KEYS := ["impulsiveness","assertiveness","optimism","risk_aversion",
	"suspicion","endurance","randomness","stability_seeking","curiosity"]
# 主導維度 → 中文職業（規格 §7 衍生規則）
const CLASS_BY_DIM := {
	"impulsiveness": "狂戰士", "assertiveness": "號令者", "optimism": "樂天者",
	"risk_aversion": "謹慎者", "suspicion": "哨兵", "endurance": "苦行者",
	"randomness": "浪人", "stability_seeking": "守衛", "curiosity": "探者",
}

var _prev_state: int = -1
var _ecology_client: Node = null
var _last_rounds_survived: int = 0
var _total_coins: int = 0   # 本局（整個受試者 run）累計金幣
# 乙 β-instrument：author 前**實際顯示**給玩家的生態佔比 [agg, def, bal]（提示有顯示才填，否則空）。
# 死亡 submit 時帶上 → 後端用人真正看到的稀缺重建 advantage（升級 β 為絕對 g*(β) 刻度，R6）。
var _seen_scarcity: Array = []
# 存活回合 → 金幣（獨立來源，不折進生態 score／brackets）。2026-06-20 修：原本存活只加進
# 顯示分數、對金幣零貢獻；改真金幣 k=0.3（200 回合 +60，刻意次要於生態多樣性誘因）。
const SURVIVAL_COIN_RATE := 0.3

# ── GameScreen 動態元件 ───────────────────────────────────────────────────────
var _character: Node2D          # SkeletonCutoutDemo（含背景 + 三模式角色）
var _hud_root: Control          # HUD 根（z_index 拉高，蓋在角色之上）
var _round_label: Label
var _proximity_label: Label
var _failure_label: Label
var _lv_label: Label
var _class_label: Label
var _proximity_meter: Control
var _radar_chart: Control
var _task_label: Label          # 下方任務卷軸旁白
var _toast_box: VBoxContainer   # 右側 apply_event 飄字容器
var _choice_modal: Control      # passive_event 蒙版（EventChoicePanel，standalone=false）
var _survey_panel: Control
var _participant_box: Control      # 受試者代碼輸入欄（僅第 1 週期 will screen 顯示）

# ── 雷達圖基準（沿用現役 scene 的 drift 疊加邏輯）────────────────────────────
var _raw_sbert_vector: Array = []
var _initial_mean_personality: Array = []
var _latest_mean_personality: Array = []
# 被動事件（/event/choose）JSON trait_deltas 的累積：分身每次面對事件做出選擇後，
# 該選項/結果的 9D 微調量累加於此，與族群漂移一同驅動雷達圖與 Δ人格位移。
var _choice_drift: Dictionary = {}

func _ready() -> void:
	_build_game_screen()
	_build_survey_panel()
	_build_participant_field()
	_wire_signals()
	if has_node("/root/PlayerTestSessionClient"):
		PlayerTestSessionClient.session_ended.connect(_on_test_session_ended)
		PlayerTestSessionClient.test_error.connect(_on_test_error)

	# 生態評分 client（每場冒險結束上傳玩家遺言人格、取回本場分數）。
	var eco_script = load("res://src/core/EcologyClient.gd")
	_ecology_client = eco_script.new()
	add_child(_ecology_client)
	_ecology_client.scored.connect(_on_ecology_scored)
	_ecology_client.submit_failed.connect(_on_ecology_failed)
	_ecology_client.snapshot_received.connect(_on_ecology_snapshot)

	_add_home_button()
	_controller.start()

# 「← 回主頁」鍵：切回 MainMenuScene。頂層、高 z、永遠可見（不被 HUD 蓋）。
func _add_home_button() -> void:
	var btn := Button.new()
	btn.text = "← 回主頁"
	btn.add_theme_font_size_override("font_size", 16)
	btn.position = Vector2(12, 12)
	btn.z_index = 100
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://src/ui/MainMenuScene.tscn"))
	add_child(btn)

# 受試者代碼欄（naive vs 實驗者的權威判別子）。預設 "dev"；實驗者試玩永遠留 dev，naive 受試者
# 由實驗者在交出前填入分配代碼（P01…）。僅第 1 週期 will screen 顯示（run-level，不可中途改）。
# 即時同步給 controller._participant_id → 隨 /player-test/start 上傳。
func _build_participant_field() -> void:
	_participant_box = PanelContainer.new()
	_participant_box.anchor_left = 0.0 ; _participant_box.anchor_top = 0.0
	_participant_box.offset_left = 16.0 ; _participant_box.offset_top = 16.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.10, 0.85)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	_participant_box.add_theme_stylebox_override("panel", sb)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	_participant_box.add_child(hb)

	var lbl := Label.new()
	lbl.text = "受試者代碼"
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.8, 0.78, 0.92))
	hb.add_child(lbl)

	var field := LineEdit.new()
	field.text = "dev"
	field.placeholder_text = "dev / P01…"
	field.custom_minimum_size = Vector2(120, 0)
	field.text_changed.connect(func(t: String): _controller.set_participant_id(t))
	hb.add_child(field)

	_will_screen.add_child(_participant_box)
	_participant_box.visible = false   # 由 _on_state_changed 在第 1 週期 will screen 才顯示
	# 初始同步（預設 dev）
	_controller.set_participant_id(field.text)

func _build_survey_panel() -> void:
	var survey_script = load("res://src/ui/SurveyPanel.gd")
	_survey_panel = survey_script.new()
	_survey_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_survey_panel.visible = false
	add_child(_survey_panel)
	_survey_panel.survey_completed.connect(_on_survey_completed)

# ── 沉浸式 GameScreen 佈局 ────────────────────────────────────────────────────
func _build_game_screen() -> void:
	# ── 中央角色 + 背景（SkeletonCutoutDemo：背景 z=-100、角色 z 0..7）──────────
	var demo_script = load("res://src/ui/SkeletonCutoutDemo.gd")
	_character = demo_script.new()
	_character.anim_mode = ANIM_WALK   # 初始循環走路
	_game_screen.add_child(_character)
	# 隱藏 demo 自帶的除錯資訊 Label（左上角，會與 HUD 重疊）
	for child in _character.get_children():
		if child is Label:
			child.visible = false

	# ── HUD 根：z_index 拉高蓋在 Node2D 角色（z 最高 7）之上 ────────────────────
	_hud_root = Control.new()
	_hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.z_index = 20
	_game_screen.add_child(_hud_root)

	_build_status_bar()      # 左上：接近度 / 失敗 / 回合 / LV / 職業
	_build_radar_corner()    # 右上：人格雷達
	_build_task_scroll()     # 下中：旁白卷軸
	_build_toast_layer()     # 右側：apply_event 飄字
	_build_choice_modal()    # 中央：passive_event 蒙版彈窗

# 左上狀態列
func _build_status_bar() -> void:
	var panel := PanelContainer.new()
	panel.anchor_left = 0.0 ; panel.anchor_top = 0.0
	panel.offset_left = 16.0 ; panel.offset_top = 16.0
	panel.custom_minimum_size = Vector2(220, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.10, 0.82)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	_hud_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	_lv_label = _make_label("LV 1 · 週期 1 / 3", 14, Color(0.85, 0.78, 1.0))
	_class_label = _make_label("職業：—", 13, Color(0.75, 0.85, 0.95))
	vbox.add_child(_lv_label)
	vbox.add_child(_class_label)
	vbox.add_child(HSeparator.new())

	# 接近度大條（ProximityMeter）
	var pm_script = load("res://src/ui/ProximityMeter.gd")
	_proximity_meter = pm_script.new()
	_proximity_meter.bar_width = 196.0
	vbox.add_child(_proximity_meter)

	_proximity_label = _make_label("接近度 —", 13, Color(0.4, 1.0, 0.5))
	_failure_label = _make_label("失敗 0 / 3", 14, Color(0.95, 0.6, 0.3))
	_round_label = _make_label("回合 0", 13, Color(0.7, 0.75, 0.85))
	vbox.add_child(_proximity_label)
	vbox.add_child(_failure_label)
	vbox.add_child(_round_label)

# 右上人格雷達
func _build_radar_corner() -> void:
	var panel := PanelContainer.new()
	panel.anchor_left = 1.0 ; panel.anchor_right = 1.0 ; panel.anchor_top = 0.0
	panel.offset_left = -276.0 ; panel.offset_top = 16.0 ; panel.offset_right = -16.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.10, 0.78)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", sb)
	_hud_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)
	vbox.add_child(_make_label("人格雷達", 13, Color(0.65, 0.65, 0.85)))

	var radar_script = load("res://src/ui/RadarChart.gd")
	_radar_chart = radar_script.new()
	_radar_chart.custom_minimum_size = Vector2(240, 240)
	vbox.add_child(_radar_chart)

# 下方任務旁白卷軸
func _build_task_scroll() -> void:
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5 ; panel.anchor_right = 0.5
	panel.anchor_top = 1.0 ; panel.anchor_bottom = 1.0
	panel.offset_left = -340.0 ; panel.offset_right = 340.0
	panel.offset_top = -84.0 ; panel.offset_bottom = -20.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.08, 0.05, 0.85)
	sb.border_color = Color(0.45, 0.34, 0.18, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	_hud_root.add_child(panel)

	_task_label = Label.new()
	_task_label.text = "地下城的入口在你面前敞開……"
	_task_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_task_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_task_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_task_label.add_theme_font_size_override("font_size", 15)
	_task_label.add_theme_color_override("font_color", Color(0.92, 0.86, 0.70))
	panel.add_child(_task_label)

# 右側 apply_event 飄字容器
func _build_toast_layer() -> void:
	_toast_box = VBoxContainer.new()
	_toast_box.anchor_left = 1.0 ; _toast_box.anchor_right = 1.0
	_toast_box.anchor_top = 0.0 ; _toast_box.anchor_bottom = 1.0
	_toast_box.offset_left = -300.0 ; _toast_box.offset_right = -16.0
	_toast_box.offset_top = 320.0 ; _toast_box.offset_bottom = -70.0
	_toast_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toast_box.add_theme_constant_override("separation", 8)
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_toast_box)

# 中央 passive_event 蒙版（EventChoicePanel，被動模式）
func _build_choice_modal() -> void:
	var panel_script = load("res://src/ui/EventChoicePanel.gd")
	_choice_modal = panel_script.new()
	_choice_modal.standalone = false   # 不建觸發按鈕/不自建 client；由本場景餵資料
	_choice_modal.auto_preview = false
	_choice_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice_modal.z_index = 100        # 蓋在 HUD（20）與角色（≤7）之上
	# 加到 GameScreen（非 HUD），確保蒙版覆蓋整個遊戲畫面
	_game_screen.add_child(_choice_modal)
	_choice_modal.modal_closed.connect(_on_modal_closed)

# ── 信號串接 ──────────────────────────────────────────────────────────────────
func _wire_signals() -> void:
	_controller.state_changed.connect(_on_state_changed)
	_controller.snapshot_updated.connect(_on_snapshot_updated)
	_controller.apply_event_logged.connect(_on_apply_event_logged)
	_controller.passive_event_logged.connect(_on_passive_event_logged)
	_controller.collapse_triggered.connect(_on_collapse_triggered)
	_controller.cycle_started.connect(_on_cycle_started)
	_controller.survey_requested.connect(_on_survey_requested)

	var will_panel: Node = _will_screen.get_node_or_null("WillInputPanel")
	if will_panel == null:
		will_panel = _will_screen
	if will_panel:
		if will_panel.has_signal("will_submitted"):
			will_panel.will_submitted.connect(_on_will_submitted)
		if will_panel.has_signal("will_confirmed"):
			will_panel.will_confirmed.connect(func(): _controller.confirm_will())

	_controller.infer_preview_ready.connect(_on_infer_for_preview)
	_controller.will_dynamics_ready.connect(_on_will_dynamics_ready)

	_collapse_screen.next_cycle_pressed.connect(_controller.start_next_cycle)
	_collapse_screen.survey_pressed.connect(_on_survey_requested)

# ── Controller 信號處理 ───────────────────────────────────────────────────────
func _on_state_changed(new_state: int) -> void:
	const S = DungeonLifecycleController.State
	_will_screen.visible = (new_state == S.WRITING_WILL or new_state == S.INFERRING)
	_game_screen.visible = (new_state == S.RUNNING or new_state == S.SURVEY)
	_collapse_screen.visible = (new_state == S.COLLAPSED)
	# 受試者代碼欄只在第 1 週期的 will/infer 畫面顯示（run-level，避免中途被改）。
	if is_instance_valid(_participant_box):
		_participant_box.visible = _will_screen.visible and _controller.get_cycle_count() == 0

	if new_state == S.RUNNING:
		_set_character_mode(ANIM_WALK)

	if new_state == S.WRITING_WILL:
		# 只在「真正的新週期進入」（非 SBERT 分析 INFERRING→WRITING_WILL 返回）時重置 +
		# 設定過場敘事 priming，避免分析返回時清掉玩家輸入或抹掉 priming。
		if _prev_state != S.INFERRING:
			var wp = _get_will_panel()
			if wp and wp.has_method("reset"):
				wp.reset()
			if wp and wp.has_method("set_priming"):
				wp.set_priming(_priming_text_for_cycle())
			# 開局拉生態稀缺型 → snapshot 回來時 _on_ecology_snapshot 填提示（誘因閉環）。
			# 先清 seen_scarcity：snapshot 失敗/未顯示時不殘留上一輪的快照（β 記錄要誠實）。
			_seen_scarcity = []
			if _ecology_client:
				_ecology_client.fetch_snapshot()
	_prev_state = new_state

# 過場敘事 priming：生命已解耦（2026-06-18），每段人生都是全新開始，不延續上一輪人格。
# 原 iterated/reset 兩臂與「執念回響」延續暗示已移除；所有週期皆給同一句「新的人生開始」。
const _PRIMING_FRESH := "新的人生開始了……"

func _priming_text_for_cycle() -> String:
	return _PRIMING_FRESH

# 生態稀缺型提示：snapshot 回來後挑 argmax(weight)（＝被獎勵的型，與結算一致；
# neg-freq 下≈最稀缺）→ 開局顯示「寫成它更高分」+ flavor 導向。生態未成形（n<10）則隱藏。
func _on_ecology_snapshot(snap: Dictionary) -> void:
	var wp = _get_will_panel()
	if wp == null or not wp.has_method("set_scarcity"):
		return
	var n := int(snap.get("n_submissions", 0))
	var weights: Dictionary = snap.get("weights", {})
	if n < 10 or weights.is_empty():
		wp.set_scarcity("")
		return
	# 乙：記下玩家**實際看到**的生態佔比（提示顯示時才填；ARCHETYPES 序 [agg,def,bal]，
	# 與後端 β-instrument 對齊）。死亡 submit 帶上 → 升級 β 為絕對 g*(β) 刻度。
	var props: Dictionary = snap.get("proportions", {})
	if props.has("aggressive") and props.has("defensive") and props.has("balanced"):
		_seen_scarcity = [
			float(props["aggressive"]),
			float(props["defensive"]),
			float(props["balanced"]),
		]
	var scarce := ""
	var best := -1.0e30
	for k in weights:
		var w := float(weights[k])
		if w > best:
			best = w
			scarce = String(k)
	wp.set_scarcity(_scarcity_copy(scarce))

func _scarcity_copy(arch: String) -> String:
	match arch:
		"aggressive":
			return "⟡ 本週期稀缺：攻擊型人格 — 選它，分數與金幣更高\n　想成為它：寫下衝動而果敢的遺言"
		"defensive":
			return "⟡ 本週期稀缺：防守型人格 — 選它，分數與金幣更高\n　想成為它：寫下謹慎而堅忍的遺言"
		"balanced":
			return "⟡ 本週期稀缺：平衡型人格 — 選它，分數與金幣更高\n　想成為它：寫下嚮往與好奇的遺言 — 樂觀探索，而非平淡折衷"
		_:
			return ""

func _on_snapshot_updated(snapshot: Dictionary) -> void:
	var round_num: int = int(snapshot.get("round", 0))
	var prox := float(snapshot.get("bifurcation_proximity", 0.0))
	var failures: int = _controller._passive_failure_count

	_round_label.text = "回合 %d" % round_num
	_proximity_label.text = "接近度 %.1f%%" % (prox * 100.0)
	_failure_label.text = "失敗 %d / %d" % [failures, _controller.failure_threshold]
	# LV 由回合衍生（規格 §7：floor(round/25)），週期由 cycle_started 維護
	_lv_label.text = "LV %d · 週期 %d / %d" % [
		_controller.get_cycle_count() + 1 + int(round_num / 25.0),
		_controller.get_cycle_count() + 1, _controller.max_cycles,
	]

	if _proximity_meter and _proximity_meter.has_method("update_proximity"):
		_proximity_meter.update_proximity(prox, prox >= 0.8)

	# 雷達 + Δ人格：原始 SBERT 為基準，疊加 mean_personality 族群漂移 + 被動事件選擇累積。
	if snapshot.has("mean_personality"):
		var mp: Array = snapshot["mean_personality"]
		if mp.size() == KEYS.size():
			if _initial_mean_personality.is_empty():
				_initial_mean_personality = mp.duplicate()
			_latest_mean_personality = mp.duplicate()
			_refresh_personality_display()

func _on_apply_event_logged(round_num: int, prox_before: float, prox_after: float) -> void:
	# 人格事件：右側飄字，角色不停步（維持流動感）
	_spawn_toast("⚡ 人格波動 · 回合 %d\n接近度 %.0f%% → %.0f%%" % [
		round_num, prox_before * 100.0, prox_after * 100.0
	])
	if is_instance_valid(_task_label):
		_task_label.text = "一股無形的力量擾動了世界的靈魂……"

func _on_passive_event_logged(result: Dictionary) -> void:
	# 分身決策：中央彈窗、角色停步、agent 自動點選後關閉
	_set_character_mode(ANIM_IDLE)
	if is_instance_valid(_task_label):
		var desc_zh := str(result.get("description_zh", ""))
		_task_label.text = desc_zh if desc_zh != "" else str(result.get("description", "你的分身面臨一個抉擇……"))
	if _choice_modal and _choice_modal.has_method("present_event"):
		_choice_modal.present_event(result)

	# 分身選擇的 9D 人格微調（JSON trait_deltas）：累積進顯示人格 → 驅動雷達 + Δ人格，
	# 並在左上 ProximityMeter 閃示各維度增減（沿用早期 EventSequencePlayer.step_applied 的 show_delta）。
	var outcome: Dictionary = result.get("outcome", {})
	var payload: Dictionary = outcome.get("payload", {})
	var deltas: Dictionary = payload.get("trait_deltas", {})
	if not deltas.is_empty():
		for k in deltas:
			_choice_drift[k] = float(_choice_drift.get(k, 0.0)) + float(deltas[k])
		if _proximity_meter and _proximity_meter.has_method("show_delta"):
			_proximity_meter.show_delta(deltas)
		_refresh_personality_display()

func _on_modal_closed() -> void:
	# 彈窗關閉 → 角色回到走路（僅視覺；底層 controller 全程未停，規格決策 1）
	if _controller.get_state() == DungeonLifecycleController.State.RUNNING:
		_set_character_mode(ANIM_WALK)
	if is_instance_valid(_task_label):
		_task_label.text = "你的分身繼續深入地下城……"

func _on_cycle_started(cycle_num: int, max_cycles: int) -> void:
	_lv_label.text = "LV %d · 週期 %d / %d" % [cycle_num + 1, cycle_num + 1, max_cycles]
	if is_instance_valid(_task_label):
		_task_label.text = "── 生命週期 %d 開始 ──" % (cycle_num + 1)

func _on_collapse_triggered(stats: Dictionary) -> void:
	# 角色播崩壞動作（用 SWORD 模式作倒地/掙扎佔位），短暫停頓後切 CollapseScreen
	_set_character_mode(ANIM_SWORD)
	var extended_stats := stats.duplicate()
	extended_stats["max_cycles"] = _controller.max_cycles
	var is_last: bool = (int(stats.get("cycle", 0)) + 1) >= _controller.max_cycles
	_collapse_screen.show_collapse(extended_stats, is_last)
	_collapse_screen.show_upload_status("上傳資料中…", true)

	# 生態評分：上傳玩家遺言人格 → 取回本場分數與「目前吃香的人格類型」。
	_last_rounds_survived = int(stats.get("rounds_survived", 0))
	var will_9d: Array = stats.get("will_personality_9d", [])
	if _ecology_client and will_9d.size() == 9:
		_ecology_client.submit(will_9d, _controller.get_session_id(),
			_controller.get_session_id(), {
				"max_proximity": float(stats.get("max_proximity", 0.0)),
				"rounds_survived": _last_rounds_survived,
				"cycle": int(stats.get("cycle", 0)),
			}, _seen_scarcity)

func _on_ecology_scored(result: Dictionary) -> void:
	var eco_coins: int = int(result.get("coins", 0))
	var survival_coins: int = int(round(float(_last_rounds_survived) * SURVIVAL_COIN_RATE))
	_total_coins += eco_coins + survival_coins
	_collapse_screen.show_ecology_score(result, _last_rounds_survived, _total_coins, survival_coins)

func _on_ecology_failed(message: String) -> void:
	# 生態評分失敗不阻斷流程（資料記錄走 PlayerTestSessionClient 那條）。
	print("[DungeonLifecycleSceneV2] 生態評分上傳失敗：", message)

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
	print("[DungeonLifecycleSceneV2] 問卷完成，感謝參與！")

# ── 遺言提交 ──────────────────────────────────────────────────────────────────
func _on_will_submitted(text: String) -> void:
	var ctrl_state: int = _controller.get_state()
	const S = DungeonLifecycleController.State
	if ctrl_state == S.WRITING_WILL:
		if not _controller._infer_client.infer_failed.is_connected(_on_infer_preview_failed):
			_controller._infer_client.infer_failed.connect(_on_infer_preview_failed, CONNECT_ONE_SHOT)
		_controller.submit_will(text)

func _on_infer_for_preview(raw_vector: Array) -> void:
	_raw_sbert_vector = raw_vector.duplicate()
	_initial_mean_personality = []
	_latest_mean_personality = []
	_choice_drift.clear()
	# 由主導維度衍生職業（規格 §7）
	_update_class_from_vector(raw_vector)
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

# ── 工具 ──────────────────────────────────────────────────────────────────────
# 顯示人格 = 原始 SBERT 向量 + 族群漂移(apply-event) + 被動事件選擇累積(JSON trait_deltas)。
# 同時更新右上雷達圖與左上 Δ人格位移（兩者一致，皆相對「起始 SBERT 身分」量測）。
func _refresh_personality_display() -> void:
	if _raw_sbert_vector.is_empty():
		return
	var pv := {}
	var sq := 0.0
	for i in range(min(_raw_sbert_vector.size(), KEYS.size())):
		var base: float = float(_raw_sbert_vector[i])
		var pop_drift := 0.0
		if not _initial_mean_personality.is_empty() and not _latest_mean_personality.is_empty() \
				and i < _initial_mean_personality.size() and i < _latest_mean_personality.size():
			pop_drift = float(_latest_mean_personality[i]) - float(_initial_mean_personality[i])
		var choice: float = float(_choice_drift.get(KEYS[i], 0.0))
		var total_delta: float = pop_drift + choice
		pv[KEYS[i]] = clamp(base + total_delta, -1.0, 1.0)
		sq += total_delta * total_delta
	if _radar_chart:
		_radar_chart.current_values = pv
		_radar_chart.queue_redraw()
	if _proximity_meter and _proximity_meter.has_method("set_displacement"):
		_proximity_meter.set_displacement(sqrt(sq))

func _set_character_mode(mode: int) -> void:
	if is_instance_valid(_character):
		_character.anim_mode = mode

func _update_class_from_vector(vector: Array) -> void:
	if vector.is_empty() or not is_instance_valid(_class_label):
		return
	var best_i := 0
	var best_v := -INF
	for i in range(min(vector.size(), KEYS.size())):
		var a: float = abs(float(vector[i]))
		if a > best_v:
			best_v = a ; best_i = i
	var dim: String = KEYS[best_i]
	_class_label.text = "職業：%s" % CLASS_BY_DIM.get(dim, "冒險者")

# 右側滑入飄字：~2.5s 後淡出移除
func _spawn_toast(text: String) -> void:
	if not is_instance_valid(_toast_box):
		return
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.18, 0.10, 0.04, 0.92)
	sb.border_color = Color(1.0, 0.6, 0.2, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	card.add_theme_stylebox_override("panel", sb)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.7))
	card.add_child(lbl)
	_toast_box.add_child(card)

	card.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.2)
	tw.tween_interval(2.1)
	tw.tween_property(card, "modulate:a", 0.0, 0.4)
	tw.tween_callback(card.queue_free)

func _get_will_panel() -> Node:
	var wp = _will_screen.get_node_or_null("WillInputPanel")
	return wp if wp != null else _will_screen

func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl
