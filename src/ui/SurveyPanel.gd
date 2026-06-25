# res://src/ui/SurveyPanel.gd
# P7-H 問卷面板：3 題 1–10 分量表 + 送出。
#
# 連接：
#   PlayerTestSessionClient.survey_requested → SurveyPanel.show_survey
#   送出 → PlayerTestSessionClient.submit_survey
#
# 題目由 GET /survey/questions 動態載入（失敗則用內建預設）。
extends Control

signal survey_completed()

@export var api_base_url: String = ""

# 內建預設題目（API 不可用時的後備）。q1_naturalness / q2_fun 已移除（P7-H 舊題、與迭代研究
# 2026-06-18：q4_continuity / manipulation_awareness 隨人格迭代研究棄用一起移除；只剩 q3_replay。
const _DEFAULT_QUESTIONS := [
	# q4_continuity / manipulation_awareness 隨人格迭代研究一起移除（2026-06-18）。
	{"id": "q3_replay", "text": "是否願意繼續遊玩？", "scale": "1 不會 — 10 非常想", "type": "scale"},
]

var _sliders: Array[HSlider] = []
var _value_labels: Array[Label] = []
var _scale_sliders: Dictionary = {}   # question id -> HSlider（送出時依 id 取值，不靠位置）
var _text_edits: Dictionary = {}   # question id -> TextEdit（type=="text" 的開放題）
var _http: HTTPRequest
var _vbox: VBoxContainer
var _submit_btn: Button = null
var _status_label: Label = null
var _submitting: bool = false   # 送出中（等後端回應）→ 防重複送、擋掉「假完成」

func _ready() -> void:
	if api_base_url.is_empty():
		api_base_url = AppConfig.API_BASE_URL
	visible = false
	_http = HTTPRequest.new()
	_http.accept_gzip = false  # Cloudflare gzip 透過 tunnel 會讓 Godot web HTTPRequest 200 卻 result!=SUCCESS
	add_child(_http)
	_http.request_completed.connect(_on_questions_loaded)

	_build_ui(_DEFAULT_QUESTIONS)

	# 自動連接協調器
	if has_node("/root/PlayerTestSessionClient"):
		PlayerTestSessionClient.survey_requested.connect(_on_survey_requested)
		# 等後端確認再算完成：成功→關閉並 emit；失敗→留在問卷、顯示錯誤、可重送。
		# （submit_survey 是 fire-and-forget；不等回應會在 422/斷線時誤報「問卷完成」而靜默丟資料。）
		PlayerTestSessionClient.survey_submitted.connect(_on_submit_ok)
		PlayerTestSessionClient.test_error.connect(_on_submit_failed)

	# 嘗試從 API 拉取最新題目
	_http.request(api_base_url + "/survey/questions")

# ── 公開 API ──────────────────────────────────────────────────────────────────

func show_survey() -> void:
	visible = true
	_submitting = false
	if is_instance_valid(_submit_btn):
		_submit_btn.disabled = false
	_set_status("", Color.WHITE)
	for s in _sliders:
		s.value = 5
	for e in _text_edits.values():
		e.text = ""

func _on_survey_requested(_sid: String, _group: String) -> void:
	show_survey()

# ── UI 建構 ───────────────────────────────────────────────────────────────────

var _root_container: Control = null

func _build_ui(questions: Array) -> void:
	# 清掉舊的整個容器（bg + scroll + vbox）
	if _root_container and is_instance_valid(_root_container):
		_root_container.queue_free()
	_sliders.clear()
	_value_labels.clear()
	_scale_sliders.clear()
	_text_edits.clear()

	# 單一根容器，覆蓋全螢幕
	_root_container = Control.new()
	_root_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root_container)

	# 半透明背景覆蓋
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.03, 0.08, 0.92)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_container.add_child(bg)

	# 滾動容器（問卷超出視窗時可捲動）。父層是純 Control 不做佈局，故用 anchor 自行
	# 撐出實際高度：水平置中 ~600 寬、垂直上下各留 48px，否則高度為 0 會把內容全部裁掉。
	var scroll := ScrollContainer.new()
	scroll.anchor_left = 0.5 ; scroll.anchor_right = 0.5
	scroll.anchor_top = 0.0 ; scroll.anchor_bottom = 1.0
	scroll.offset_left = -300.0 ; scroll.offset_right = 300.0
	scroll.offset_top = 48.0 ; scroll.offset_bottom = -48.0
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_root_container.add_child(scroll)

	_vbox = VBoxContainer.new()
	_vbox.custom_minimum_size = Vector2(540, 0)
	_vbox.add_theme_constant_override("separation", 14)
	scroll.add_child(_vbox)

	var title := Label.new()
	title.text = "遊戲體驗問卷"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.85, 0.78, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vbox.add_child(title)

	_vbox.add_child(HSeparator.new())

	for q in questions:
		var is_text: bool = str(q.get("type", "scale")) == "text"
		var qlabel := Label.new()
		qlabel.text = q.get("text", "") if is_text else "%s\n(%s)" % [q.get("text", ""), q.get("scale", "")]
		qlabel.add_theme_font_size_override("font_size", 14)
		qlabel.add_theme_color_override("font_color", Color(0.88, 0.85, 0.95))
		qlabel.autowrap_mode = TextServer.AUTOWRAP_WORD
		_vbox.add_child(qlabel)

		# 開放題（manipulation-awareness debrief）：多行文字框，不進 _sliders
		if is_text:
			var edit := TextEdit.new()
			edit.custom_minimum_size = Vector2(0, 72)
			edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			edit.placeholder_text = "（可留空）"
			_vbox.add_child(edit)
			_text_edits[str(q.get("id", ""))] = edit
			continue

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 12)
		_vbox.add_child(hbox)

		var slider := HSlider.new()
		slider.min_value = 1
		slider.max_value = 10
		slider.step = 1
		slider.value = 5
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(slider)

		var vlabel := Label.new()
		vlabel.text = "5"
		vlabel.custom_minimum_size = Vector2(28, 0)
		vlabel.add_theme_font_size_override("font_size", 16)
		vlabel.add_theme_color_override("font_color", Color(0.4, 1.0, 0.6))
		hbox.add_child(vlabel)
		slider.value_changed.connect(func(v): vlabel.text = "%d" % int(v))

		_sliders.append(slider)
		_value_labels.append(vlabel)
		_scale_sliders[str(q.get("id", ""))] = slider   # 送出時依 id 取值

	_vbox.add_child(HSeparator.new())

	_submit_btn = Button.new()
	_submit_btn.text = "  送出問卷  "
	_submit_btn.add_theme_font_size_override("font_size", 15)
	_submit_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_submit_btn.pressed.connect(_on_submit)
	_vbox.add_child(_submit_btn)

	# 送出狀態（送出中／失敗重試提示）；預設空白。
	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
	_vbox.add_child(_status_label)

func _on_submit() -> void:
	if _submitting:
		return  # 已在送出中，等後端回應
	if _scale_sliders.is_empty() and _text_edits.is_empty():
		return  # UI 尚未建好
	# 依 question id 取值（不靠位置）：移除 q1/q2 後位置會錯位，缺題回傳 0（向後相容）。
	var q3 := _scale_value("q3_replay")
	if not has_node("/root/PlayerTestSessionClient"):
		# 無協調器（獨立預覽）→ 維持舊行為直接關閉。
		visible = false
		survey_completed.emit()
		return
	# 送出中：鎖按鈕、顯示狀態，等 survey_submitted（成功）或 test_error（失敗）。
	_submitting = true
	if is_instance_valid(_submit_btn):
		_submit_btn.disabled = true
	_set_status("送出中…", Color(0.7, 0.85, 1.0))
	# q1/q2/q4/debrief 已棄用，送 0/"" 保持向後相容舊資料格式。
	PlayerTestSessionClient.submit_survey(0, 0, q3, 0, "", "", "", "", "")

# 後端確認落地 → 真正完成。
func _on_submit_ok(_sid: String) -> void:
	if not _submitting:
		return
	_submitting = false
	_set_status("", Color.WHITE)
	visible = false
	survey_completed.emit()

# 送出失敗（422/斷線等）→ 留在問卷，解鎖按鈕，提示重送。資料不會被靜默丟失。
func _on_submit_failed(message: String) -> void:
	if not _submitting:
		return  # 非問卷送出階段的其他 life-http 錯誤，忽略
	_submitting = false
	if is_instance_valid(_submit_btn):
		_submit_btn.disabled = false
	_set_status("送出失敗（%s），請再按一次送出。" % message, Color(1.0, 0.5, 0.4))

func _set_status(text: String, color: Color) -> void:
	if is_instance_valid(_status_label):
		_status_label.text = text
		_status_label.add_theme_color_override("font_color", color)

# 依 question id 取 slider 整數值；題庫不含該題時回 0（移除/向後相容皆安全）。
func _scale_value(id: String) -> int:
	if _scale_sliders.has(id) and is_instance_valid(_scale_sliders[id]):
		return int(_scale_sliders[id].value)
	return 0

func _on_questions_loaded(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return  # 保留預設題目
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return
	var data: Variant = json.data
	if data is Dictionary and data.has("questions"):
		_build_ui(data["questions"])
