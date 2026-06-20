# res://src/ui/EventLogPanel.gd
# 滾動事件日誌：顯示人格事件、被動事件、狀態警告。
# 自動向下捲動至最新條目。
extends Control

const MAX_ENTRIES: int = 200   # 超出後捨棄最舊的

var _scroll: ScrollContainer
var _vbox: VBoxContainer
var _entry_count: int = 0

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	_scroll = ScrollContainer.new()
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)

	_vbox = VBoxContainer.new()
	_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vbox.add_theme_constant_override("separation", 4)
	_scroll.add_child(_vbox)

# ── 公開 API ──────────────────────────────────────────────────────────────────

# 人格推進事件
func add_apply_event(round_num: int, prox_before: float, prox_after: float) -> void:
	var delta := prox_after - prox_before
	var delta_sign := "+" if delta >= 0 else ""
	var color := Color(0.5, 0.9, 1.0)
	_add_entry(
		"[回合 %d] ⚡ 人格推進  接近度 %.1f%% %s%.1f%%" % [
			round_num, prox_after * 100.0, delta_sign, delta * 100.0
		],
		color
	)

# 被動事件（/event/choose 回傳）
func add_passive_event(result: Dictionary) -> void:
	var etype: String = result.get("event_type_zh", result.get("event_type", "事件"))
	var desc: String = result.get("description_zh", result.get("description", ""))
	var chosen: String = result.get("chosen_action_zh", result.get("chosen_action", ""))
	var outcome: Dictionary = result.get("outcome", {})
	var success: bool = outcome.get("success", true)
	var risk_delta: float = outcome.get("payload", {}).get("risk_delta", 0.0)
	var prob: float = outcome.get("success_prob", 0.0)

	var outcome_text: String
	var entry_color: Color
	if success:
		outcome_text = "✓ 成功"
		entry_color = Color(0.4, 1.0, 0.5)
	else:
		outcome_text = "✗ 失敗"
		entry_color = Color(1.0, 0.45, 0.35)

	var risk_text := ""
	if abs(risk_delta) > 0.001:
		risk_text = "  風險 %s%.2f" % ["+" if risk_delta > 0 else "", risk_delta]

	var header_label := Label.new()
	header_label.text = "🎭 %s" % etype
	header_label.add_theme_font_size_override("font_size", 12)
	header_label.add_theme_color_override("font_color", Color(0.9, 0.8, 0.5))

	var desc_label := Label.new()
	desc_label.text = "   %s" % desc.left(80)
	desc_label.add_theme_font_size_override("font_size", 11)
	desc_label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.85))
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD

	var choice_label := Label.new()
	choice_label.text = "   → 選擇「%s」%s%s  (成功率 %.0f%%)" % [
		chosen, outcome_text, risk_text, prob * 100.0
	]
	choice_label.add_theme_font_size_override("font_size", 12)
	choice_label.add_theme_color_override("font_color", entry_color)

	var container := VBoxContainer.new()
	container.add_theme_constant_override("separation", 2)
	container.add_child(header_label)
	container.add_child(desc_label)
	container.add_child(choice_label)

	_append_node(container)

# 警告訊息（接近度過高等）
func add_warning(text: String) -> void:
	_add_entry("⚠️  " + text, Color(1.0, 0.8, 0.2))

# 崩壞訊號
func add_collapse_warning() -> void:
	_add_entry("💥 接近度超過臨界值！世界即將崩壞…", Color(1.0, 0.3, 0.3))

# 系統訊息
func add_system(text: String) -> void:
	_add_entry(text, Color(0.5, 0.5, 0.6))

func clear() -> void:
	for child in _vbox.get_children():
		child.queue_free()
	_entry_count = 0

# ── 內部 ──────────────────────────────────────────────────────────────────────

func _add_entry(text: String, color: Color) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", color)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	_append_node(lbl)

func _append_node(node: Control) -> void:
	_trim_if_needed()
	_vbox.add_child(node)
	_entry_count += 1
	# 捲動到底部（延一幀讓佈局更新完成）
	call_deferred("_scroll_to_bottom")

func _trim_if_needed() -> void:
	while _vbox.get_child_count() >= MAX_ENTRIES:
		var oldest = _vbox.get_child(0)
		_vbox.remove_child(oldest)
		oldest.queue_free()
		_entry_count = max(0, _entry_count - 1)

func _scroll_to_bottom() -> void:
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
