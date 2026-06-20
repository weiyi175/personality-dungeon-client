# res://src/ui/CollapseScreen.gd
# 崩壞結算畫面：顯示本週期統計，按鈕開始下一週期或進入問卷。
extends Control

signal next_cycle_pressed()
signal survey_pressed()

# 整體文字區塊的手動位置偏移（相對置中）。可在 Inspector 拖、或程式呼叫
# set_content_offset(Vector2(x, y))；x 右為正、y 下為正。
# inline setter（self-assign 是 Godot 4 官方安全寫法，不會遞迴）。
@export var content_offset: Vector2 = Vector2(-170, -150):
	set(value):
		content_offset = value
		_apply_content_offset()

var _content: VBoxContainer        # 全部文字/按鈕所在的容器（移它＝移整體）
var _title_label: Label
var _score_label: Label
var _stats_label: Label
var _cycle_label: Label
var _next_btn: Button
var _survey_btn: Button
var _upload_label: Label

# 生態評分組成：生態對比＝金幣大來源（brackets）；存活＝獨立金幣來源（rate 在
# DungeonLifecycleSceneV2.SURVIVAL_COIN_RATE）。2026-06-20 修：原本存活只加進顯示分數、
# 對金幣零貢獻；現改真金幣並在此誠實顯示拆解（生態 + 存活）。
const ARCHETYPE_ZH := {
	"aggressive": "攻擊型", "defensive": "防守型", "balanced": "平衡型",
}

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.02, 0.04, 0.96)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	vbox.custom_minimum_size = Vector2(500, 0)
	vbox.add_theme_constant_override("separation", 20)
	add_child(vbox)
	_content = vbox

	_title_label = Label.new()
	_title_label.text = "💀  世界已崩壞"
	_title_label.add_theme_font_size_override("font_size", 36)
	_title_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.2))
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title_label)

	_cycle_label = Label.new()
	_cycle_label.text = "第 1 / 3 生命週期"
	_cycle_label.add_theme_font_size_override("font_size", 16)
	_cycle_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.8))
	_cycle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_cycle_label)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	# 本場評分（生態對比為大權重），上傳成功後填入。
	_score_label = Label.new()
	_score_label.text = ""
	_score_label.add_theme_font_size_override("font_size", 17)
	_score_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_label.visible = false
	vbox.add_child(_score_label)

	_stats_label = Label.new()
	_stats_label.text = ""
	_stats_label.add_theme_font_size_override("font_size", 15)
	_stats_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_stats_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	vbox.add_child(btn_row)

	_next_btn = Button.new()
	_next_btn.text = "✍  寫下新的遺言"
	_next_btn.add_theme_font_size_override("font_size", 15)
	_next_btn.pressed.connect(func(): next_cycle_pressed.emit())
	btn_row.add_child(_next_btn)

	_survey_btn = Button.new()
	_survey_btn.text = "📝  填寫問卷"
	_survey_btn.add_theme_font_size_override("font_size", 15)
	_survey_btn.add_theme_color_override("font_color", Color(0.4, 1.0, 0.6))
	_survey_btn.visible = false
	_survey_btn.pressed.connect(func(): survey_pressed.emit())
	btn_row.add_child(_survey_btn)

	_upload_label = Label.new()
	_upload_label.text = ""
	_upload_label.add_theme_font_size_override("font_size", 14)
	_upload_label.add_theme_color_override("font_color", Color(0.5, 0.9, 1.0))
	_upload_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_upload_label.visible = false
	vbox.add_child(_upload_label)

	# 容器排版完成後套用偏移（首幀才有正確 size，故 deferred）。
	_apply_content_offset.call_deferred()

# ── 位置調整 API ──────────────────────────────────────────────────────────────

# 手動調整整體文字區塊位置。x 右為正、y 下為正（相對螢幕置中）。
# 用法：collapse_screen.set_content_offset(Vector2(0, -120))  # 往上移 120
# （賦值即觸發上面的 inline setter → 自動套用，無遞迴。）
func set_content_offset(offset: Vector2) -> void:
	content_offset = offset

# 在現有偏移上再推一段（方便微調試位）。
func nudge_content(delta: Vector2) -> void:
	content_offset = content_offset + delta

func _apply_content_offset() -> void:
	if not is_instance_valid(_content):
		return
	# 先回到置中基準再加偏移（idempotent，不會累加）。
	_content.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_content.offset_left += content_offset.x
	_content.offset_right += content_offset.x
	_content.offset_top += content_offset.y
	_content.offset_bottom += content_offset.y

# ── 公開 API ──────────────────────────────────────────────────────────────────

func show_collapse(stats: Dictionary, is_last_cycle: bool) -> void:
	var cycle: int = int(stats.get("cycle", 0)) + 1      # 1-based 顯示
	var max_cycles: int = stats.get("max_cycles", 3)
	var rounds: int = int(stats.get("rounds_survived", 0))
	var max_prox: float = float(stats.get("max_proximity", 0.0))
	var final_prox: float = float(stats.get("final_proximity", 0.0))
	var success: int = int(stats.get("passive_success", 0))
	var failure: int = int(stats.get("passive_failure", 0))

	_cycle_label.text = "第 %d / %d 生命週期" % [cycle, max_cycles]
	if is_instance_valid(_score_label):
		_score_label.visible = false  # 等生態上傳回來才顯示

	_stats_label.text = (
		"存活回合：%d\n" +
		"分岔接近度：最高 %.1f%%  |  最終 %.1f%%\n" +
		"事件：%d 成功  %d 失敗"
	) % [rounds, max_prox * 100.0, final_prox * 100.0, success, failure]

	_next_btn.visible = not is_last_cycle
	# 資料仍自動上傳；但最後一個週期要露出問卷按鈕，否則 q4/debrief 永遠收不到。
	_survey_btn.visible = is_last_cycle
	if is_last_cycle:
		_upload_label.text = "上傳資料中…"
		_upload_label.add_theme_color_override("font_color", Color(0.5, 0.9, 1.0))
		_upload_label.visible = true
	else:
		_upload_label.visible = false

	visible = true

# 生態評分結算：生態對比（哪個人格類型吃香）是大權重 + 小額存活加成。
# result 來自 POST /ecology/submit（score/archetype/advantage/db_proportions）。
func show_ecology_score(result: Dictionary, rounds_survived: int, total_coins: int = -1,
		survival_coins: int = 0) -> void:
	if not is_instance_valid(_score_label):
		return
	var eco_score: int = int(round(float(result.get("score", 0.0))))

	var your_type: String = str(result.get("archetype", ""))
	var your_zh: String = ARCHETYPE_ZH.get(your_type, your_type)

	# 找出目前最吃香的人格類型（advantage 最大者）。
	var adv: Dictionary = result.get("advantage", {})
	var favored: String = ""
	var best := -INF
	for k in adv.keys():
		if float(adv[k]) > best:
			best = float(adv[k]) ; favored = k
	var favored_zh: String = ARCHETYPE_ZH.get(favored, favored)

	var adv_line := "攻擊 %.2f ｜ 平衡 %.2f ｜ 防守 %.2f" % [
		float(adv.get("aggressive", 0.0)),
		float(adv.get("balanced", 0.0)),
		float(adv.get("defensive", 0.0)),
	]
	var hot := "  ★ 你正搭上熱潮！" if your_type == favored else ""

	# 本場金幣 ＝ 生態 coins（後端 brackets）＋ 存活 coins（獨立來源）。誠實拆解顯示。
	var eco_coins: int = int(result.get("coins", 0))
	var round_coins: int = eco_coins + survival_coins
	var coin_line := "💰 本場 %d 金幣 ＝ 生態 %d ＋ 存活 %d（%d 回合）" % [
		round_coins, eco_coins, survival_coins, rounds_survived
	]
	if total_coins >= 0:
		coin_line += "\n　本局累計 %d" % total_coins

	_score_label.text = (
		"🏆 生態評分　%d　你是「%s」\n" +
		"　目前最吃香：%s%s\n" +
		"　（%s）\n" +
		"%s"
	) % [eco_score, your_zh, favored_zh, hot, adv_line, coin_line]
	_score_label.visible = true

func show_upload_status(msg: String, success: bool = true) -> void:
	if not is_instance_valid(_upload_label):
		return
	_upload_label.text = msg
	var color := Color(0.3, 1.0, 0.5) if success else Color(1.0, 0.5, 0.3)
	_upload_label.add_theme_color_override("font_color", color)
	_upload_label.visible = true
