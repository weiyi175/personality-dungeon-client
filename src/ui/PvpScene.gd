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
# Increment 3：你自有的地牢（部署 + 防禦 sink + 迎戰來犯）
var _deploy_btns: Dictionary = {}    # faction -> Button
var _your_dungeon_label: Label
var _defense_btn: Button
var _player_dungeon_id: String = ""
var _defense_level: int = 0

func _ready() -> void:
	_build_ui()
	var pvp_script = load("res://src/core/PvpClient.gd")
	_pvp = pvp_script.new()
	add_child(_pvp)
	_pvp.dungeons_received.connect(_on_dungeons)
	_pvp.challenge_result.connect(_on_result)
	_pvp.insufficient_funds.connect(_on_insufficient)
	_pvp.deployed.connect(_on_deployed)
	_pvp.defense_upgraded.connect(_on_defense_upgraded)
	_pvp.raid_result.connect(_on_raid_result)
	_pvp.pvp_error.connect(_on_error)

	var wallet_script = load("res://src/core/WalletClient.gd")
	_wallet = wallet_script.new()
	add_child(_wallet)
	_wallet.wallet_received.connect(_on_wallet)
	_wallet.wallet_error.connect(_on_error)

	_pvp.fetch_dungeons()
	_wallet.fetch_wallet()

	_add_home_button()

# 「← 回主頁」鍵：切回 MainMenuScene。頂層、高 z。
func _add_home_button() -> void:
	var btn := Button.new()
	btn.text = "← 回主頁"
	btn.add_theme_font_size_override("font_size", 16)
	btn.position = Vector2(12, 12)
	btn.z_index = 100
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://src/ui/MainMenuScene.tscn"))
	add_child(btn)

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

	# ── 你的地牢（Increment 3：部署 + 防禦 sink）──
	var deploy_row := HBoxContainer.new()
	deploy_row.add_theme_constant_override("separation", 8)
	deploy_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(deploy_row)
	var deploy_label := Label.new()
	deploy_label.text = "你的地牢部署："
	deploy_label.add_theme_font_size_override("font_size", 14)
	deploy_row.add_child(deploy_label)
	for f in FACTIONS:
		var b := Button.new()
		b.text = "  %s  " % FACTION_ZH[f]
		b.add_theme_font_size_override("font_size", 14)
		b.pressed.connect(_on_deploy_pick.bind(f))
		deploy_row.add_child(b)
		_deploy_btns[f] = b
	_defense_btn = Button.new()
	_defense_btn.text = "🛡升級防禦"
	_defense_btn.add_theme_font_size_override("font_size", 14)
	_defense_btn.disabled = true
	_defense_btn.pressed.connect(_on_defense_pressed)
	deploy_row.add_child(_defense_btn)

	_your_dungeon_label = Label.new()
	_your_dungeon_label.text = "（尚未部署你的地牢——部署後可被來犯、可升級防禦）"
	_your_dungeon_label.add_theme_font_size_override("font_size", 12)
	_your_dungeon_label.add_theme_color_override("font_color", Color(0.7, 0.9, 0.8))
	_your_dungeon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_your_dungeon_label)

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
		var on: bool = (f == _selected_faction)
		b.add_theme_color_override("font_color",
			Color(0.3, 1.0, 0.6) if on else Color(0.7, 0.7, 0.7))
		b.text = ("▶ %s ◀" % FACTION_ZH[f]) if on else "  %s  " % FACTION_ZH[f]

func _on_dungeons(data: Dictionary) -> void:
	_rank_label.text = "你的段位：%d" % int(data.get("your_rank", 0))
	_player_dungeon_id = str(data.get("player_dungeon_id", ""))
	for c in _list_box.get_children():
		c.queue_free()
	for d in data.get("dungeons", []):
		if bool(d.get("is_player", false)):
			_defense_level = int(d.get("defense_level", 0))
			_refresh_your_dungeon(str(d.get("deployed_zh", "?")))
		_list_box.add_child(_make_dungeon_row(d))
	_defense_btn.disabled = _player_dungeon_id.is_empty()

func _make_dungeon_row(d: Dictionary) -> Control:
	var panel := PanelContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	var did := str(d.get("id", ""))
	var is_player: bool = bool(d.get("is_player", false))

	var info := Label.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_font_size_override("font_size", 13)
	if is_player:
		info.text = "🛡 你的地牢　部署：%s　防禦 Lv%d　段位 %d" % [
			str(d.get("deployed_zh", "?")), int(d.get("defense_level", 0)), int(d.get("rank", 0)),
		]
		info.add_theme_color_override("font_color", Color(0.6, 0.9, 0.8))
		row.add_child(info)
		return panel        # 自己的地牢不放挑戰/迎戰鈕

	info.text = "🏰 %s　部署：%s　（帶「%s」來剋它）　段位 %d" % [
		str(d.get("owner", "?")), str(d.get("deployed_zh", "?")),
		str(d.get("counter_zh", "?")), int(d.get("rank", 0)),
	]
	row.add_child(info)

	var btn := Button.new()
	btn.text = "  挑戰  "
	btn.add_theme_font_size_override("font_size", 13)
	btn.pressed.connect(_on_challenge.bind(did))
	row.add_child(btn)

	# 迎戰來犯：讓這座 NPC 地牢來攻你（你當防守方，需先部署）。
	var raid_btn := Button.new()
	raid_btn.text = " 迎戰來犯 "
	raid_btn.add_theme_font_size_override("font_size", 13)
	raid_btn.disabled = _player_dungeon_id.is_empty()
	raid_btn.pressed.connect(_on_raid_pressed.bind(did))
	row.add_child(raid_btn)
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
	_result_label.text = "金幣不足：%s" % message
	_result_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))

# ── Increment 3 互動：部署 / 防禦 / 迎戰 ───────────────────────────────────────
func _on_deploy_pick(f: String) -> void:
	_pvp.deploy(f)

func _on_defense_pressed() -> void:
	if _player_dungeon_id.is_empty():
		_result_label.text = "先部署你的地牢，才能升級防禦。"
		return
	_pvp.upgrade_defense()

func _on_raid_pressed(raider_id: String) -> void:
	if _player_dungeon_id.is_empty():
		_result_label.text = "先部署你的地牢，才能迎戰來犯。"
		return
	_result_label.text = "迎戰中…"
	_pvp.raid(raider_id)

func _on_deployed(data: Dictionary) -> void:
	_player_dungeon_id = str(data.get("dungeon_id", ""))
	_defense_level = int(data.get("defense_level", 0))
	_refresh_your_dungeon(FACTION_ZH.get(str(data.get("deployed_faction", "")), "?"))
	_defense_btn.disabled = false
	_pvp.fetch_dungeons()

func _on_defense_upgraded(data: Dictionary) -> void:
	_defense_level = int(data.get("defense_level", 0))
	_result_label.text = "🛡防禦升到 Lv%d（扣 %d 金，餘 %d）" % [
		_defense_level, int(data.get("coin_charged", 0)), int(data.get("balance", 0)),
	]
	_result_label.add_theme_color_override("font_color", Color(0.5, 0.9, 1.0))
	_pvp.fetch_dungeons()
	_wallet.fetch_wallet()

func _on_raid_result(data: Dictionary) -> void:
	var held: bool = bool(data.get("held", false))
	var delta: int = int(data.get("rank_delta", 0))
	var sign := "+" if delta >= 0 else ""
	_result_label.text = "%s\n段位 %s%d → %d" % [
		str(data.get("explain", "")), sign, delta, int(data.get("your_rank", 0)),
	]
	_result_label.add_theme_color_override("font_color",
		Color(0.4, 1.0, 0.6) if held else Color(1.0, 0.5, 0.45))
	_rank_label.text = "你的段位：%d" % int(data.get("your_rank", 0))
	_pvp.fetch_dungeons()

func _refresh_your_dungeon(deployed_zh: String) -> void:
	_your_dungeon_label.text = "你的地牢：部署「%s」　防禦 Lv%d　（可被來犯；升級防禦減少失守損失）" % [
		deployed_zh, _defense_level,
	]

func _on_error(message: String) -> void:
	_result_label.text = "錯誤：%s" % message
	_result_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.4))
