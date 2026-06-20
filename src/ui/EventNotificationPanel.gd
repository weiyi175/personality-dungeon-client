# res://src/ui/EventNotificationPanel.gd
# 分岔事件視覺回饋面板。
#
# 當 EventSequencePlayer 觸發事件序列時，於畫面右上角顯示一個醒目的覆蓋面板，
# 告知玩家「人格事件發生了」，並逐步顯示各維度 delta 與最終位移總結。
#
# 用法（全程式碼建構，不需 .tscn）：
#   var panel = load("res://src/ui/EventNotificationPanel.gd").new()
#   add_child(panel)
extends Control

# 縮寫表（與 ProximityMeter.gd 一致）
const ABBREV := {
	"impulsiveness": "IMP", "assertiveness": "AST", "optimism": "OPT",
	"risk_aversion": "RSK", "suspicion": "SUS", "endurance": "END",
	"randomness": "RND", "stability_seeking": "STB", "curiosity": "CUR",
}

const FADE_DURATION := 3.0   # 序列完成後淡出秒數
const POS_OFFSET_X := 260.0  # 距右邊緣的偏移
const POS_OFFSET_Y := 20.0

# ── 子節點引用（_ready 中建構）────────────────────────────────────────────────
var _panel: PanelContainer
var _title_label: Label
var _type_label: Label
var _delta_container: VBoxContainer
var _summary_label: Label

var _fade_tween: Tween = null

func _ready() -> void:
	_build_ui()
	visible = false

	# 連接 EventSequencePlayer autoload 信號
	if has_node("/root/EventSequencePlayer"):
		EventSequencePlayer.sequence_started.connect(_on_sequence_started)
		EventSequencePlayer.step_applied.connect(_on_step_applied)
		EventSequencePlayer.sequence_finished.connect(_on_sequence_finished)
		EventSequencePlayer.sequence_aborted.connect(_on_sequence_aborted)
	else:
		push_warning("[EventNotificationPanel] EventSequencePlayer autoload 未找到")

# ── 信號處理 ──────────────────────────────────────────────────────────────────

func _on_sequence_started(n_steps: int, target: String) -> void:
	# 取消任何進行中的淡出，回復完全不透明
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
		_fade_tween = null
	modulate.a = 1.0

	_title_label.text = "⚡ 人格事件觸發"

	# 從 BifurcationController 讀取組別，轉為人類可讀的方向說明
	var direction := "—"
	if has_node("/root/BifurcationController"):
		direction = "v1 敏感方向" if BifurcationController.ab_group == "experiment" else "隨機方向"
	_type_label.text = "%s · %s · %d 步" % [target, direction, n_steps]

	_clear_deltas()
	_summary_label.visible = false
	visible = true

func _on_step_applied(step_index: int, feature_deltas: Dictionary, _new_proximity: float) -> void:
	_clear_deltas()
	for trait_key in feature_deltas:
		var val: float = float(feature_deltas[trait_key])
		if abs(val) <= 1e-4:
			continue
		var lbl := Label.new()
		lbl.text = "%s %s%.4f" % [
			ABBREV.get(trait_key, trait_key.left(3).to_upper()),
			"+" if val >= 0 else "",
			val,
		]
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override(
			"font_color",
			Color(0.4, 1.0, 0.4) if val >= 0 else Color(1.0, 0.5, 0.4)
		)
		_delta_container.add_child(lbl)

func _on_sequence_finished(trajectory: Array) -> void:
	var disp := _compute_displacement(trajectory)
	_summary_label.text = "位移 Δ=%.4f" % disp
	_summary_label.visible = true

	# 啟動淡出
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "modulate:a", 0.0, FADE_DURATION)
	_fade_tween.tween_callback(_on_fade_done)

func _on_sequence_aborted(_reason: String) -> void:
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
		_fade_tween = null
	hide()

func _on_fade_done() -> void:
	hide()
	modulate.a = 1.0   # 回復，供下次顯示
	_fade_tween = null

# ── 工具 ──────────────────────────────────────────────────────────────────────

# 計算 trajectory 首尾人格快照的歐氏距離
func _compute_displacement(trajectory: Array) -> float:
	if trajectory.size() < 2:
		return 0.0
	var first: Dictionary = trajectory[0].get("personality", {})
	var last: Dictionary = trajectory[trajectory.size() - 1].get("personality", {})
	var sq := 0.0
	for key in ABBREV.keys():
		var d: float = float(last.get(key, 0.0)) - float(first.get(key, 0.0))
		sq += d * d
	return sqrt(sq)

func _clear_deltas() -> void:
	for child in _delta_container.get_children():
		child.queue_free()

# ── UI 建構 ───────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# 固定在右上角
	position = Vector2(get_viewport_rect().size.x - POS_OFFSET_X, POS_OFFSET_Y)

	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12, 0.85)
	style.border_color = Color(1.0, 0.7, 0.2, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.text = "⚡ 人格事件觸發"
	_title_label.add_theme_font_size_override("font_size", 18)
	_title_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	vbox.add_child(_title_label)

	_type_label = Label.new()
	_type_label.add_theme_font_size_override("font_size", 12)
	_type_label.add_theme_color_override("font_color", Color(0.8, 0.85, 1.0))
	vbox.add_child(_type_label)

	_delta_container = VBoxContainer.new()
	_delta_container.add_theme_constant_override("separation", 1)
	vbox.add_child(_delta_container)

	_summary_label = Label.new()
	_summary_label.add_theme_font_size_override("font_size", 14)
	_summary_label.add_theme_color_override("font_color", Color(0.5, 0.9, 1.0))
	_summary_label.visible = false
	vbox.add_child(_summary_label)
