# res://src/ui/EventChoicePanel.gd
# 事件選擇沉浸式彈窗（蒙版 + 卷軸 + 4 塊固定石板）
extends Control

# =============================================================================
# ★ 調整區：改這裡即可，不需要動下面的邏輯
# =============================================================================

# ── 卷軸 ──────────────────────────────────────────────────────────────────────
# 左上角位置：x = (螢幕寬 - 卷軸寬) / 2 置中，y 從頂部留空
# 視窗設計解析度為 1920×1080（project.godot，canvas_items+keep），座標皆以此為基準。
const SCROLL_X := 510.0   # ← 左右移動（1920-900）/2 = 510 水平置中
const SCROLL_Y := -40.0   # ← 上下移動
const SCROLL_W := 900.0   # ← 寬度（縮放）
const SCROLL_H := 630.0   # ← 高度（最小 340，否則卷頭重疊）

# 卷軸文字區域 offset（相對於卷軸左上角）
# offset_top = 卷頭高度 + 5，offset_bottom = -(底部卷頭高度 + 5)
const SCROLL_TEXT_LEFT   := 300.0   # ← 可以固定文字開頭位置
const SCROLL_TEXT_RIGHT  := -235.0
const SCROLL_TEXT_TOP    := 185.0   # ← 文字上緣（太高→往上增大，太低→往下減小）
const SCROLL_TEXT_BOTTOM := -165.0  # ← 文字下緣（負值，太擠→往下減小絕對值）

# ── 卷軸內文字體大小 ──────────────────────────────────────────────────────────
const TITLE_FONT_SIZE := 30   # ← 事件標題（神秘寶箱）字體
const DESC_FONT_SIZE  := 22   # ← 事件描述內文字體

# ── 石板共用尺寸 ──────────────────────────────────────────────────────────────
const TAB_W := 350.0   # ← 四塊統一寬度（縮放）
const TAB_H := 100.0    # ← 高度（卷軸下緣 570，螢幕底 648，只剩 78px）
const TAB_Y := 515.0   # ← 石板上緣 y（= 卷軸下緣 570 + 4px 間距）

# ── 四塊石板 X 位置（左上角 x）─────────────────────────────────────────────
# 間距 250，整排寬 = 750 + TAB_W(350) = 1100；左緣 = (1920-1100)/2 = 410 水平置中。
# 整排左移：四個都減；右移：四個都加。
const TAB1_X := 410.0   # decide1.png
const TAB2_X := 660.0   # decide2.png
const TAB3_X := 910.0   # decide3.png
const TAB4_X := 1160.0   # decide4.png

# ── 石板內文字體大小 ──────────────────────────────────────────────────────────
const TAB_FONT_SIZE := 20   # ← 石板上選項名稱 + 百分比字體（立刻打開 55%）
const TAB_TEXT_Y_OFFSET := -16.0   # ← 石板文字垂直位移：負值往上、正值往下

# ── 結算文字 & 關閉按鈕（暫時推到螢幕外，等石板位置確定後再調回來）────────
const OUTCOME_X := 226.0
const OUTCOME_Y := 700.0   # ← 暫時移出畫面
const OUTCOME_W := 700.0

const CLOSE_X := 496.0
const CLOSE_Y := 700.0    # ← 暫時移出畫面
const CLOSE_W := 160.0
const CLOSE_H := 34.0

# =============================================================================
# 素材路徑（缺檔時自動用佔位色塊）
# =============================================================================
const SCROLL_PATH := "res://assets/art/ui/Task.png"

# decide1~4.png：複製 decide.png 重命名即可；若不存在自動 fallback 到 decide.png
const TABLET_PATHS := [
	"res://assets/art/ui/decide1.png",
	"res://assets/art/ui/decide2.png",
	"res://assets/art/ui/decide3.png",
	"res://assets/art/ui/decide4.png",
]
const TABLET_FALLBACK := "res://assets/art/ui/decide.png"

# =============================================================================
const ACTION_LABELS := {
	"attack": "攻擊", "observe": "觀察", "retreat": "撤退",
	"open_now": "立刻打開", "inspect": "檢查", "ignore": "忽略", "break_it": "破壞",
	"touch": "觸碰", "study": "研究", "leave": "離開",
	"safe_route": "安全路線", "deep_route": "深入路線", "rest_here": "原地休息",
	"push_forward": "向前衝", "steady_breathing": "穩定呼吸", "flee_randomly": "亂竄逃跑",
	"fight": "戰鬥", "hide": "躲藏", "run": "逃跑",
	"dig_it_out": "挖出來", "careful_extract": "小心取出", "mark_and_leave": "標記離開",
	"activate": "啟動", "meditate": "冥想", "destroy": "摧毀",
	"sprint_across": "衝刺通過", "test_and_cross": "試探通過", "find_detour": "繞道",
	"channel_resolve": "凝聚決心", "focus_outward": "向外專注", "suppress_surge": "壓抑衝動",
}

@export var auto_preview: bool = false
# standalone=true：自帶「面對事件」觸發按鈕 + 自己的 EventChoiceClient（TestEventChoicePanel 測試用）。
# standalone=false：純被動呈現層，由外部（DungeonLifecycleSceneV2）以 present_event() 餵入
#   passive_event_logged 結果；不建觸發按鈕、不建 client，避免重複呼叫 /event/choose。
@export var standalone: bool = true

signal modal_closed()  # 蒙版關閉時發出（讓 V2 把角色切回走路）

var _client: Node = null
var _modal_root: Control
var _trigger_btn: Button
var _event_title: Label
var _desc_label: Label
var _outcome_label: Label

# 四塊石板的動態元件（index 0-3 對應選項 A-D）
var _tab_roots    : Array = []   # Control × 4（石板根，供點選縮放動畫）
var _tab_textures : Array = []   # TextureRect × 4
var _tab_labels   : Array = []   # Label × 4（選項名稱 + %）
var _tab_arrows   : Array = []   # Label × 4（▼ 指示）

# =============================================================================
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if standalone:
		_build_trigger_button()
	_build_modal()
	if auto_preview:
		_preview_mock()

	# 非 standalone 時不建自己的 client：資料由外部 present_event() 餵入，避免重複請求。
	if standalone:
		var client_script = load("res://src/core/EventChoiceClient.gd")
		if client_script:
			_client = client_script.new()
			add_child(_client)
			_client.choice_resolved.connect(_on_choice_resolved)
			_client.request_failed.connect(_on_request_failed)

# ── 觸發按鈕（右下角）────────────────────────────────────────────────────────
func _build_trigger_button() -> void:
	_trigger_btn = Button.new()
	_trigger_btn.text = "面對事件"
	_trigger_btn.custom_minimum_size = Vector2(120, 40)
	_trigger_btn.anchor_left   = 1.0
	_trigger_btn.anchor_right  = 1.0
	_trigger_btn.anchor_top    = 1.0
	_trigger_btn.anchor_bottom = 1.0
	_trigger_btn.offset_left   = -140.0
	_trigger_btn.offset_right  = -20.0
	_trigger_btn.offset_top    = -60.0
	_trigger_btn.offset_bottom = -20.0
	_trigger_btn.pressed.connect(_on_draw_pressed)
	add_child(_trigger_btn)

# ── 蒙版彈窗（絕對定位）──────────────────────────────────────────────────────
func _build_modal() -> void:
	_modal_root = Control.new()
	_modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_root.visible = false
	add_child(_modal_root)

	# 蒙版
	var overlay := ColorRect.new()
	overlay.color = Color(0.0, 0.0, 0.0, 0.65)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_root.add_child(overlay)

	# 卷軸
	_build_scroll()

	# 四塊石板（複製貼上區）
	# ── 石板1 ── x=TAB1_X，改 TAB1_X 移動，改 TAB_W/TAB_H 縮放
	_build_tablet_at(0, Vector2(TAB1_X, TAB_Y), Vector2(TAB_W, TAB_H), TABLET_PATHS[0])
	# ── 石板2 ── x=TAB2_X
	_build_tablet_at(1, Vector2(TAB2_X, TAB_Y), Vector2(TAB_W, TAB_H), TABLET_PATHS[1])
	# ── 石板3 ── x=TAB3_X
	_build_tablet_at(2, Vector2(TAB3_X, TAB_Y), Vector2(TAB_W, TAB_H), TABLET_PATHS[2])
	# ── 石板4 ── x=TAB4_X
	_build_tablet_at(3, Vector2(TAB4_X, TAB_Y), Vector2(TAB_W, TAB_H), TABLET_PATHS[3])

	# 結算文字
	_outcome_label = Label.new()
	_outcome_label.position = Vector2(OUTCOME_X, OUTCOME_Y)
	_outcome_label.size = Vector2(OUTCOME_W, 40)
	_outcome_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_outcome_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outcome_label.add_theme_font_size_override("font_size", 14)
	_modal_root.add_child(_outcome_label)

	# 關閉按鈕
	var close_btn := Button.new()
	close_btn.text = "繼續冒險"
	close_btn.position = Vector2(CLOSE_X, CLOSE_Y)
	close_btn.size = Vector2(CLOSE_W, CLOSE_H)
	close_btn.pressed.connect(_close_modal)
	_modal_root.add_child(close_btn)

# ── 卷軸（絕對定位）──────────────────────────────────────────────────────────
func _build_scroll() -> void:
	var scroll_root := Control.new()
	scroll_root.position = Vector2(SCROLL_X, SCROLL_Y)
	scroll_root.size     = Vector2(SCROLL_W, SCROLL_H)
	_modal_root.add_child(scroll_root)  # 先進樹

	var scroll_tex := _try_load_texture(SCROLL_PATH)
	if scroll_tex:
		var nine := NinePatchRect.new()
		nine.texture = scroll_tex
		nine.patch_margin_top    = 180
		nine.patch_margin_bottom = 160
		nine.patch_margin_left   = 110
		nine.patch_margin_right  = 110
		nine.position = Vector2.ZERO
		nine.size = Vector2(SCROLL_W, SCROLL_H)
		scroll_root.add_child(nine)
	else:
		var fb := ColorRect.new()
		fb.color = Color(0.88, 0.80, 0.62, 0.96)
		fb.position = Vector2.ZERO
		fb.size = Vector2(SCROLL_W, SCROLL_H)
		scroll_root.add_child(fb)

	var text_area := VBoxContainer.new()
	text_area.add_theme_constant_override("separation", 10)
	text_area.position = Vector2(SCROLL_TEXT_LEFT, SCROLL_TEXT_TOP)
	text_area.size = Vector2(
		SCROLL_W - SCROLL_TEXT_LEFT + SCROLL_TEXT_RIGHT,
		SCROLL_H - SCROLL_TEXT_TOP + SCROLL_TEXT_BOTTOM
	)
	scroll_root.add_child(text_area)

	_event_title = Label.new()
	_event_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_event_title.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	_event_title.add_theme_color_override("font_color", Color(0.22, 0.10, 0.04))
	text_area.add_child(_event_title)

	_desc_label = Label.new()
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.add_theme_font_size_override("font_size", DESC_FONT_SIZE)
	_desc_label.add_theme_color_override("font_color", Color(0.20, 0.10, 0.04))
	text_area.add_child(_desc_label)

# ── 石板建立（絕對定位）─────────────────────────────────────────────────────
# idx: 0-3，pos: 左上角位置，sz: 寬高，path: 素材路徑
func _build_tablet_at(idx: int, pos: Vector2, sz: Vector2, path: String) -> void:
	var root := Control.new()
	root.position = pos
	root.size     = sz
	root.pivot_offset = sz * 0.5   # 以石板中心縮放（agent 點選動畫）
	# 先加進場景樹，子節點的 size 才能正確套用
	_modal_root.add_child(root)
	_tab_roots.append(root)

	# 嘗試載入指定石板，失敗則用共用 decide.png，再失敗用色塊
	var tex := _try_load_texture(path)
	if not tex:
		tex = _try_load_texture(TABLET_FALLBACK)

	var tex_rect := TextureRect.new()
	if tex:
		tex_rect.texture = tex
		# 必須 IGNORE_SIZE，否則 TextureRect 會強制用貼圖原尺寸 1254×1254，無視 size
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	else:
		var fb := ColorRect.new()
		fb.color = Color(0.72, 0.65, 0.50)
		fb.position = Vector2.ZERO
		fb.size = sz
		root.add_child(fb)
	# 明確指定 position + size，不依賴 anchor 計算時序
	tex_rect.position = Vector2.ZERO
	tex_rect.size = sz
	root.add_child(tex_rect)
	_tab_textures.append(tex_rect)

	# ▼ 箭頭（選中時才顯示）
	var arrow := Label.new()
	arrow.text = "▼"
	arrow.position = Vector2(sz.x / 2.0 - 12.0, -22.0)
	arrow.size = Vector2(24.0, 20.0)
	arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	arrow.add_theme_font_size_override("font_size", 14)
	arrow.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	arrow.visible = false
	root.add_child(arrow)
	_tab_arrows.append(arrow)

	# 選項文字（TAB_TEXT_Y_OFFSET 負值整體往上移）
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	lbl.position = Vector2(0.0, TAB_TEXT_Y_OFFSET)
	lbl.size = sz
	lbl.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", TAB_FONT_SIZE)
	lbl.add_theme_color_override("font_color", Color(0.20, 0.12, 0.05))
	root.add_child(lbl)
	_tab_labels.append(lbl)

# ── 更新四塊石板內容（每次事件回傳後呼叫）────────────────────────────────────
func _update_tablets(options: Array) -> void:
	for i in range(4):
		var opt     : Dictionary = options[i] if i < options.size() else {}
		var name    := str(opt.get("name", ""))
		# 後端 02_event_templates_v1.json 已提供 name_zh；優先用之，缺則退回 ACTION_LABELS。
		var name_zh := str(opt.get("name_zh", ""))
		var text    : String
		if name_zh != "":
			text = name_zh
		elif name != "":
			text = ACTION_LABELS.get(name, name)
		else:
			text = "—"
		var lean    := float(opt.get("lean_prob", 0.0))
		var chosen  : bool = bool(opt.get("chosen", false))

		_tab_labels[i].text = "%s\n%d%%" % [text, int(round(lean * 100.0))]
		_tab_labels[i].add_theme_color_override(
			"font_color",
			Color(1.0, 0.92, 0.55) if chosen else Color(0.20, 0.12, 0.05)
		)
		_tab_arrows[i].visible = chosen
		_tab_textures[i].modulate = Color(1.15, 1.05, 0.75) if chosen else Color(1, 1, 1)

# ── 邏輯 ─────────────────────────────────────────────────────────────────────
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	if event.keycode == KEY_F2 and standalone:
		_preview_mock()
	elif event.keycode == KEY_ESCAPE and _modal_root.visible:
		_close_modal()

func _preview_mock() -> void:
	if _trigger_btn:
		_trigger_btn.disabled = true
	_modal_root.visible   = true
	_event_title.text = "神秘寶箱"
	_desc_label.text  = "你的分身在地下城深處發現一個散發微光的古老寶箱，上面刻著不明符文。"
	_outcome_label.text = "你的分身選擇了「立刻打開」→ 成功（critical_success，成功率 55%）"
	_outcome_label.add_theme_color_override("font_color", Color(0.15, 0.55, 0.20))
	_update_tablets([
		{"name": "open_now", "lean_prob": 0.55, "chosen": true},
		{"name": "inspect",  "lean_prob": 0.30, "chosen": false},
		{"name": "ignore",   "lean_prob": 0.10, "chosen": false},
		{"name": "break_it", "lean_prob": 0.05, "chosen": false},
	])
	if _trigger_btn:
		_trigger_btn.disabled = false

func _on_draw_pressed() -> void:
	if not has_node("/root/PlayerManager"):
		return
	_trigger_btn.disabled = true
	_modal_root.visible   = true
	_event_title.text  = ""
	_desc_label.text   = "分身思考中…"
	_outcome_label.text = ""
	_update_tablets([])
	_client.request_choice(PlayerManager.personality)

func _on_choice_resolved(result: Dictionary) -> void:
	if _trigger_btn:
		_trigger_btn.disabled = false
	_event_title.text = _title_zh(result)
	_desc_label.text  = _desc_zh(result)
	_update_tablets(result.get("options", []))
	_render_outcome(result)

# 卷軸標題/描述優先用後端的中文欄位（event_type_zh / description_zh），缺則退回英文。
func _title_zh(result: Dictionary) -> String:
	var zh := str(result.get("event_type_zh", ""))
	return zh if zh != "" else str(result.get("event_type", ""))

func _desc_zh(result: Dictionary) -> String:
	var zh := str(result.get("description_zh", ""))
	return zh if zh != "" else str(result.get("description", ""))

# 結算文字渲染（standalone 與 present_event 共用）
func _render_outcome(result: Dictionary) -> void:
	var outcome     : Dictionary = result.get("outcome", {})
	var success     : bool = bool(outcome.get("success", false))
	var result_kind := str(outcome.get("result_kind", ""))
	var prob        := float(outcome.get("success_prob", 0.0))
	var chosen_name := str(result.get("chosen_action", ""))
	var chosen_label: String = str(result.get("chosen_action_zh", ""))
	if chosen_label == "":
		chosen_label = ACTION_LABELS.get(chosen_name, chosen_name)
	_outcome_label.text = "你的分身選擇了「%s」→ %s（%s，成功率 %d%%）" % [
		chosen_label, "成功" if success else "失敗", result_kind, int(round(prob * 100.0)),
	]
	_outcome_label.add_theme_color_override(
		"font_color",
		Color(0.15, 0.55, 0.20) if success else Color(0.75, 0.20, 0.15)
	)

# ── 被動呈現入口（V2 餵入 passive_event_logged 結果）─────────────────────────
# 分階段：先顯示題目＋選項（未揭曉）→ read_delay 後揭曉 agent 選擇＋點選動畫＋結算
# → dwell 後自動關閉蒙版（發出 modal_closed）。
func present_event(result: Dictionary, read_delay: float = 0.3, dwell: float = 2.5) -> void:
	_modal_root.visible = true
	_event_title.text   = _title_zh(result)
	_desc_label.text    = _desc_zh(result)
	_outcome_label.text = ""

	# 階段一：顯示選項但尚未揭曉 agent 選擇（chosen 全清除）
	var opts: Array = result.get("options", [])
	var opts_plain: Array = []
	for o in opts:
		var d: Dictionary = (o as Dictionary).duplicate()
		d["chosen"] = false
		opts_plain.append(d)
	_update_tablets(opts_plain)

	await get_tree().create_timer(read_delay).timeout
	if not _modal_root.visible:
		return  # 期間被關閉

	# 階段二：揭曉 agent 選擇 + 點選動畫 + 結算
	_update_tablets(opts)
	_play_chosen_anim(opts)
	_render_outcome(result)

	# 階段三：dwell 後自動關閉
	await get_tree().create_timer(dwell).timeout
	if _modal_root.visible:
		_close_modal()

# agent 選中的石板做 scale 1.0→1.08→1.0 的彈跳動畫
func _play_chosen_anim(opts: Array) -> void:
	for i in range(min(opts.size(), _tab_roots.size())):
		if bool((opts[i] as Dictionary).get("chosen", false)):
			var root: Control = _tab_roots[i]
			var tw := create_tween()
			tw.tween_property(root, "scale", Vector2(1.08, 1.08), 0.12)
			tw.tween_property(root, "scale", Vector2(1.0, 1.0), 0.12)
			break

func _on_request_failed(error: String) -> void:
	if _trigger_btn:
		_trigger_btn.disabled = false
	_desc_label.text    = "請求失敗：%s" % error
	_outcome_label.text = ""

func _close_modal() -> void:
	_modal_root.visible = false
	modal_closed.emit()

func _try_load_texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path)
	return null
