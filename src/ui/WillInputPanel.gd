# res://src/ui/WillInputPanel.gd
# 遺言輸入畫面：自由文字 → SBERT → 人格雷達預覽 + 接近度提示。
# 完整填滿父節點（CanvasLayer / Control）。
extends Control

signal will_submitted(text: String)    # 玩家按「分析」時發出
signal will_confirmed()               # 玩家按「確認，開始新的一生」時發出
signal will_analysed(vector: Array, proximity: float)  # SBERT 回傳後發出（已廢棄，保留相容）

# ── 子節點引用 ────────────────────────────────────────────────────────────────
var _text_edit: TextEdit
var _analyse_btn: Button
var _confirm_btn: Button
var _status_label: Label
var _proximity_label: Label
var _recklessness_label: Label
var _char_count_label: Label
var _radar_chart: Control
var _priming_label: Label   # 過場敘事 priming（決策 C）
var _scarcity_label: Label  # 開局生態稀缺型提示（誘因閉環）

var _analysed_vector: Array = []

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	# 背景
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.04, 0.10)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# CenterContainer 讓整個內容欄垂直水平置中
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(520, 0)
	vbox.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_theme_constant_override("separation", 14)
	center.add_child(vbox)

	# 過場敘事 priming（人格迭代研究決策 C）：第 2/3 段人生開場的氛圍暗示。
	# 預設隱藏，由場景透過 set_priming() 設定過場文案。在標題之上。
	_priming_label = Label.new()
	_priming_label.text = ""
	_priming_label.visible = false
	_priming_label.add_theme_font_size_override("font_size", 32)
	_priming_label.add_theme_color_override("font_color", Color(0.72, 0.62, 0.85))
	_priming_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_priming_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(_priming_label)

	# 開局生態稀缺型提示（誘因閉環）：寫遺言前告知本週期稀缺人格 + 如何寫到它。
	# 預設隱藏，由場景 set_scarcity() 設定（生態未成形＝空字串＝隱藏）。標題之上、琥珀色。
	_scarcity_label = Label.new()
	_scarcity_label.text = ""
	_scarcity_label.visible = false
	_scarcity_label.add_theme_font_size_override("font_size", 30)
	_scarcity_label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35))
	_scarcity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_scarcity_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(_scarcity_label)

	# 標題
	var title := Label.new()
	title.text = "在這個世界消失之前，你想留下什麼？"
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color(0.85, 0.75, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "寫下你的遺言——你的話語將塑造這個世界的靈魂"
	subtitle.add_theme_font_size_override("font_size", 29)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.55, 0.7))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	# 文字輸入框
	_text_edit = TextEdit.new()
	_text_edit.placeholder_text = "在這世界消失前，你想說什麼？（最多 20 字）"
	_text_edit.custom_minimum_size = Vector2(0, 80)
	_text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	vbox.add_child(_text_edit)
	_text_edit.text_changed.connect(_on_text_changed)

	# 字數計數
	_char_count_label = Label.new()
	_char_count_label.text = "0 / 20"
	_char_count_label.add_theme_font_size_override("font_size", 27)
	_char_count_label.add_theme_color_override("font_color", Color(0.55, 0.55, 0.65))
	_char_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vbox.add_child(_char_count_label)

	# 按鈕列
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	_analyse_btn = Button.new()
	_analyse_btn.text = "  分析遺言中的人格  "
	_analyse_btn.add_theme_font_size_override("font_size", 30)
	_analyse_btn.pressed.connect(_on_analyse_pressed)
	btn_row.add_child(_analyse_btn)

	_confirm_btn = Button.new()
	_confirm_btn.text = "  確認，開始新的一生  "
	_confirm_btn.add_theme_font_size_override("font_size", 30)
	_confirm_btn.add_theme_color_override("font_color", Color(0.3, 1.0, 0.6))
	_confirm_btn.disabled = true
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	btn_row.add_child(_confirm_btn)

	# 狀態標籤
	_status_label = Label.new()
	_status_label.text = ""
	_status_label.add_theme_font_size_override("font_size", 28)
	_status_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.5))
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_status_label)

	# 預覽區（雷達左、文字右並排）
	var preview_row := HBoxContainer.new()
	preview_row.add_theme_constant_override("separation", 0)
	preview_row.alignment = BoxContainer.ALIGNMENT_CENTER
	preview_row.visible = false
	vbox.add_child(preview_row)

	# 雷達圖
	var radar_script = load("res://src/ui/RadarChart.gd")
	_radar_chart = radar_script.new()
	_radar_chart.custom_minimum_size = Vector2(200, 260)
	preview_row.add_child(_radar_chart)

	# spacer 推開文字欄（避開雷達軸標籤）
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(80, 0)
	preview_row.add_child(spacer)

	var prox_vbox := VBoxContainer.new()
	prox_vbox.add_theme_constant_override("separation", 8)
	prox_vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	preview_row.add_child(prox_vbox)

	_proximity_label = Label.new()
	_proximity_label.text = "命運傾向：—"
	_proximity_label.add_theme_font_size_override("font_size", 33)
	_proximity_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.5))
	prox_vbox.add_child(_proximity_label)

	var prox_hint := Label.new()
	prox_hint.text = "遺言性格決定世界命運走向"
	prox_hint.add_theme_font_size_override("font_size", 26)
	prox_hint.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	prox_vbox.add_child(prox_hint)

	_recklessness_label = Label.new()
	_recklessness_label.text = "—"
	_recklessness_label.add_theme_font_size_override("font_size", 29)
	_recklessness_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
	_recklessness_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_recklessness_label.custom_minimum_size = Vector2(200, 0)
	prox_vbox.add_child(_recklessness_label)

	# 儲存 preview_row 引用以便顯示/隱藏
	_text_edit.set_meta("preview_row", preview_row)

# ── 事件 ──────────────────────────────────────────────────────────────────────

const MAX_CHARS: int = 20

func _on_text_changed() -> void:
	var t := _text_edit.text
	if t.length() > MAX_CHARS:
		# 截斷並把游標移到末尾
		_text_edit.text = t.left(MAX_CHARS)
		_text_edit.set_caret_column(MAX_CHARS)
	var n: int = _text_edit.text.length()
	if is_instance_valid(_char_count_label):
		_char_count_label.text = "%d / %d" % [n, MAX_CHARS]
		var c := Color(0.55, 0.55, 0.65) if n < MAX_CHARS else Color(1.0, 0.5, 0.3)
		_char_count_label.add_theme_color_override("font_color", c)

func _on_analyse_pressed() -> void:
	var text := _text_edit.text.strip_edges()
	if text.is_empty():
		_status_label.text = "請先輸入遺言文字"
		return
	_status_label.text = "分析中…"
	_analyse_btn.disabled = true
	_confirm_btn.disabled = true
	will_submitted.emit(text)   # 通知 DungeonLifecycleController

func _on_confirm_pressed() -> void:
	if _analysed_vector.is_empty():
		return
	will_confirmed.emit()

# ── 外部呼叫 ──────────────────────────────────────────────────────────────────

# DungeonLifecycleController 在 infer_completed 後呼叫此函數更新預覽
func show_analysis(vector: Array, proximity: float) -> void:
	_analysed_vector = vector
	_status_label.text = ""
	_analyse_btn.disabled = false
	_confirm_btn.disabled = false

	# 更新雷達圖
	if is_instance_valid(_radar_chart):
		var pv_dict := {}
		const KEYS = ["impulsiveness","assertiveness","optimism","risk_aversion",
			"suspicion","endurance","randomness","stability_seeking","curiosity"]
		for i in range(min(vector.size(), KEYS.size())):
			pv_dict[KEYS[i]] = float(vector[i])
		_radar_chart.current_values = pv_dict
		_radar_chart.queue_redraw()

	# 接近度固定由 sub-critical scaling 決定（~50%），改由 show_dynamics 填入命運傾向
	_proximity_label.text = "命運傾向：分析中…"
	_proximity_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))

	# 顯示預覽區
	var preview_row = _text_edit.get_meta("preview_row", null)
	if preview_row:
		preview_row.visible = true

	will_analysed.emit(vector, proximity)

# 顯示遺言魯莽度 → 事件強度/節奏（命運差異的真正來源）
func show_dynamics(recklessness: float, intensity: float, cadence: int) -> void:
	if not is_instance_valid(_recklessness_label):
		return
	var tier: String
	var color: Color
	if recklessness < 0.3:
		tier = "沉穩"
		color = Color(0.4, 0.9, 0.6)
	elif recklessness < 0.55:
		tier = "平衡"
		color = Color(0.95, 0.85, 0.4)
	else:
		tier = "魯莽"
		color = Color(1.0, 0.45, 0.35)
	# 主標籤顯示命運傾向（有變化）
	if is_instance_valid(_proximity_label):
		_proximity_label.text = "命運傾向：%s（%.0f%%）" % [tier, recklessness * 100.0]
		_proximity_label.add_theme_color_override("font_color", color)
	_recklessness_label.text = "事件強度 ×%.2f｜每 %d 回合一次\n→ 越魯莽，世界崩壞越快" % [
		intensity, cadence
	]
	_recklessness_label.add_theme_color_override("font_color", color)

# 設定過場敘事 priming（空字串＝隱藏）。生命已解耦，每段人生皆為全新開始。
func set_priming(text: String) -> void:
	if not is_instance_valid(_priming_label):
		return
	_priming_label.text = text
	_priming_label.visible = not text.is_empty()

# 設定開局稀缺型提示（空字串＝隱藏；生態未成形時用）。
func set_scarcity(text: String) -> void:
	if not is_instance_valid(_scarcity_label):
		return
	_scarcity_label.text = text
	_scarcity_label.visible = not text.is_empty()

func show_error(error: String) -> void:
	_status_label.text = "錯誤：%s" % error
	_analyse_btn.disabled = false

func reset() -> void:
	_text_edit.text = ""
	_analysed_vector = []
	_confirm_btn.disabled = true
	_status_label.text = ""
	if is_instance_valid(_char_count_label):
		_char_count_label.text = "0 / %d" % MAX_CHARS
	var preview_row = _text_edit.get_meta("preview_row", null)
	if preview_row:
		preview_row.visible = false
	set_priming("")   # 清掉過場文案；隨後由場景重設
	set_scarcity("")  # 清掉稀缺提示；隨後由場景 fetch_snapshot 重設
