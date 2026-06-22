# res://src/ui/PvpScene.gd
# PVP / 地牢挑戰最小場景（Increment 1）：列出可挑戰地牢（顯示 deployed 派系）、
# 選你的派系、挑戰、看 authored 剋制表 M 的勝負 + Rank 變化。可獨立 F6 執行測試。
# 後端 GET /pvp/dungeons、POST /pvp/challenge。設計見 地牢counter-policy_L0L1介面_規劃_v1.md。
extends Control

const FACTIONS := ["aggressive", "defensive", "balanced"]
const FACTION_ZH := {"aggressive": "攻擊", "defensive": "防守", "balanced": "平衡"}

var _pvp: Node                       # PvpClient
var _selected_faction: String = "aggressive"
var _rank_label: Label
var _hint_label: Label
var _result_label: Label
var _list_box: VBoxContainer
var _faction_btns: Dictionary = {}   # faction -> Button
var _wallet: Node                    # WalletClient（Increment 2 經濟）
var _wallet_label: Label
var _ticket_cost: int = 0

func _ready() -> void:
	_build_ui()
	var pvp_script = load("res://src/core/PvpClient.gd")
	_pvp = pvp_script.new()
	add_child(_pvp)
	_pvp.dungeons_received.connect(_on_dungeons)
	_pvp.challenge_result.connect(_on_result)
	_pvp.insufficient_funds.connect(_on_insufficient)
	_pvp.pvp_error.connect(_on_error)

	var wallet_script = load("res://src/core/WalletClient.gd")
	_wallet = wallet_script.new()
	add_child(_wallet)
	_wallet.wallet_received.connect(_on_wallet)
	_wallet.wallet_error.connect(_on_error)

	_pvp.fetch_dungeons()
	_wallet.fetch_wallet()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.09)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(560, 0)
	vbox.add_theme_constant_override("separation", 12)
	center.add_child(vbox)

	var title := Label.new()
	title.text = "⚔ 地牢挑戰"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	_rank_label = Label.new()
	_rank_label.text = "你的段位：—"
	_rank_label.add_theme_font_size_override("font_size", 15)
	_rank_label.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	_rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_rank_label)

	_wallet_label = Label.new()
	_wallet_label.text = "💰 金幣：—"
	_wallet_label.add_theme_font_size_override("font_size", 15)
	_wallet_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_wallet_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_wallet_label)

	# 派系選擇
	var pick_row := HBoxContainer.new()
	pick_row.add_theme_constant_override("separation", 10)
	pick_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(pick_row)
	var pick_label := Label.new()
	pick_label.text = "你的派系："
	pick_label.add_theme_font_size_override("font_size", 14)
	pick_row.add_child(pick_label)
	for f in FACTIONS:
		var b := Button.new()
		b.text = "  %s  " % FACTION_ZH[f]
		b.add_theme_font_size_override("font_size", 14)
		b.pressed.connect(_on_pick_faction.bind(f))
		pick_row.add_child(b)
		_faction_btns[f] = b
	_refresh_faction_buttons()

	_hint_label = Label.new()
	_hint_label.text = "選你的派系 → 挑一座地牢攻打（帶剋制它部署的派系才會贏）"
	_hint_label.add_theme_font_size_override("font_size", 12)
	_hint_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_hint_label)

	# 地牢清單
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 8)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_box)

	_result_label = Label.new()
	_result_label.text = ""
	_result_label.add_theme_font_size_override("font_size", 16)
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_result_label.custom_minimum_size = Vector2(540, 0)
	vbox.add_child(_result_label)

# ── 互動 ─────────────────────────────────────────────────────────────────────
func _on_pick_faction(f: String) -> void:
	_selected_faction = f
	_refresh_faction_buttons()

func _refresh_faction_buttons() -> void:
	for f in _faction_btns:
		var b: Button = _faction_btns[f]
		var on := (f == _selected_faction)
		b.add_theme_color_override("font_color",
			Color(0.3, 1.0, 0.6) if on else Color(0.7, 0.7, 0.7))
		b.text = ("▶ %s ◀" % FACTION_ZH[f]) if on else "  %s  " % FACTION_ZH[f]

func _on_dungeons(data: Dictionary) -> void:
	_rank_label.text = "你的段位：%d" % int(data.get("your_rank", 0))
	for c in _list_box.get_children():
		c.queue_free()
	for d in data.get("dungeons", []):
		_list_box.add_child(_make_dungeon_row(d))

func _make_dungeon_row(d: Dictionary) -> Control:
	var panel := PanelContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)

	var info := Label.new()
	info.text = "🏰 %s　部署：%s　（帶「%s」來剋它）　段位 %d" % [
		str(d.get("owner", "?")), str(d.get("deployed_zh", "?")),
		str(d.get("counter_zh", "?")), int(d.get("rank", 0)),
	]
	info.add_theme_font_size_override("font_size", 13)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var btn := Button.new()
	btn.text = "  挑戰  "
	btn.add_theme_font_size_override("font_size", 13)
	btn.pressed.connect(_on_challenge.bind(str(d.get("id", ""))))
	row.add_child(btn)
	return panel

func _on_challenge(dungeon_id: String) -> void:
	if dungeon_id.is_empty():
		return
	_result_label.text = "挑戰中…"
	_pvp.challenge(_selected_faction, dungeon_id)

func _on_result(result: Dictionary) -> void:
	var win: bool = bool(result.get("win", false))
	var delta: int = int(result.get("rank_delta", 0))
	var explain: String = str(result.get("explain", ""))
	var sign := "+" if delta >= 0 else ""
	var ticket: int = int(result.get("ticket_charged", 0))
	var bal: int = int(result.get("balance", -1))
	var econ := ("　🎫門票 -%d，餘 %d" % [ticket, bal]) if bal >= 0 else ""
	_result_label.text = "%s\n段位 %s%d → %d%s" % [
		explain, sign, delta, int(result.get("your_rank", 0)), econ,
	]
	_result_label.add_theme_color_override("font_color",
		Color(0.4, 1.0, 0.6) if win else Color(1.0, 0.5, 0.45))
	_rank_label.text = "你的段位：%d" % int(result.get("your_rank", 0))
	_pvp.fetch_dungeons()   # 刷新清單/段位
	_wallet.fetch_wallet()  # 刷新餘額（門票已扣）

func _on_wallet(state: Dictionary) -> void:
	_ticket_cost = int(state.get("ticket_cost", 0))
	_wallet_label.text = "💰 金幣：%d　（挑戰門票 %d）" % [int(state.get("balance", 0)), _ticket_cost]

func _on_insufficient(message: String) -> void:
	_result_label.text = "金幣不足，無法挑戰：%s" % message
	_result_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))

func _on_error(message: String) -> void:
	_result_label.text = "錯誤：%s" % message
	_result_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.4))
