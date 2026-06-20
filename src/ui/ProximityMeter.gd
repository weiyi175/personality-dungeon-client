# res://src/ui/ProximityMeter.gd
# 分岔接近度儀表板 UI 元件。
#
# 顯示：
#   - 0–100% 的接近度量條
#   - 顏色：綠 → 黃 → 紅（依接近度漸變）
#   - "CRITICAL" 標籤（proximity > 0.8）
#   - 人格 9D 各維度的 delta 動態顯示（事件觸發時）
#
# 用法（在場景中加入 ProximityMeter 節點）：
#   BifurcationController.proximity_updated.connect(ProximityMeter.update_proximity)
#   EventSequencePlayer.step_applied.connect(ProximityMeter.show_delta)
extends Control

# ── 信號 ─────────────────────────────────────────────────────────────────────
signal critical_entered()   # proximity 首次超過 CRITICAL_THRESHOLD
signal critical_exited()

# ── 外觀設定 ──────────────────────────────────────────────────────────────────
@export var bar_height: float = 24.0
@export var bar_width: float = 300.0
@export var critical_threshold: float = 0.8
@export var label_font_size: int = 14
@export var delta_display_duration: float = 2.0   # 秒：delta 顯示時間

# 顏色表：依接近度插值
const COLOR_LOW    := Color(0.2, 0.8, 0.2)   # 綠
const COLOR_MID    := Color(0.9, 0.8, 0.1)   # 黃
const COLOR_HIGH   := Color(0.95, 0.2, 0.1)  # 紅

# ── 狀態 ─────────────────────────────────────────────────────────────────────
var _proximity: float = 0.0
var _is_critical: bool = false
var _delta_labels: Array[Label] = []
var _delta_timer: float = 0.0
var _showing_delta: bool = false

# ── 子節點引用（在 _ready 中自動建立）─────────────────────────────────────────
var _bar_bg: ColorRect
var _bar_fill: ColorRect
var _percent_label: Label
var _critical_label: Label
var _delta_container: VBoxContainer
var _disp_label: Label

var _pv_init: Array = []   # initial personality vector for displacement calc
var _displacement: float = 0.0

func _ready() -> void:
	_build_ui()
	_update_display()
	# 自動連接
	if has_node("/root/BifurcationController"):
		BifurcationController.proximity_updated.connect(update_proximity)
	if has_node("/root/EventSequencePlayer"):
		EventSequencePlayer.step_applied.connect(
			func(_step, deltas, _prox): show_delta(deltas)
		)
	if has_node("/root/PlayerManager"):
		PlayerManager.personality_changed.connect(_on_personality_for_disp)

func _process(delta: float) -> void:
	if _showing_delta:
		_delta_timer -= delta
		if _delta_timer <= 0.0:
			_showing_delta = false
			_delta_container.visible = false

# ── 公開 API ──────────────────────────────────────────────────────────────────

func update_proximity(proximity: float, is_critical: bool) -> void:
	var was_critical := _is_critical
	_proximity = clampf(proximity, 0.0, 1.0)
	_is_critical = is_critical
	_update_display()

	if is_critical and not was_critical:
		critical_entered.emit()
	elif not is_critical and was_critical:
		critical_exited.emit()

# V2 主線直接餵入人格位移（不經 dormant PlayerManager autoload）。
# value = 顯示用人格向量相對初始向量的歐氏距離（族群漂移 + 被動事件選擇累積）。
func set_displacement(value: float) -> void:
	_displacement = maxf(0.0, value)
	if _disp_label:
		_disp_label.text = "Δ人格 %.3f" % _displacement

func _on_personality_for_disp(pv: Dictionary) -> void:
	if not has_node("/root/PlayerManager"):
		return
	var keys = PlayerManager.TRAIT_KEYS
	var arr: Array = keys.map(func(k): return float(pv.get(k, 0.0)))
	if _pv_init.is_empty():
		_pv_init = arr
		_displacement = 0.0
	else:
		var sq := 0.0
		for i in range(min(arr.size(), _pv_init.size())):
			var d: float = float(arr[i]) - float(_pv_init[i])
			sq += d * d
		_displacement = sqrt(sq)
	if _disp_label:
		_disp_label.text = "Δ人格 %.3f" % _displacement

# feature_deltas: {"impulsiveness": 0.002, "curiosity": -0.001, ...}
func show_delta(feature_deltas: Dictionary) -> void:
	# 清除舊標籤
	for child in _delta_container.get_children():
		child.queue_free()
	_delta_labels.clear()

	for trait_key in feature_deltas:
		var val: float = float(feature_deltas[trait_key])
		if abs(val) < 1e-6:
			continue
		const ABBREV := {
			"impulsiveness": "IMP", "assertiveness": "AST", "optimism": "OPT",
			"risk_aversion": "RSK", "suspicion": "SUS", "endurance": "END",
			"randomness": "RND", "stability_seeking": "STB", "curiosity": "CUR",
		}
		var lbl := Label.new()
		lbl.text = "%s %s%.4f" % [
			ABBREV.get(trait_key, trait_key.left(3).to_upper()),
			"+" if val >= 0 else "",
			val,
		]
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override(
			"font_color",
			Color(0.4, 1.0, 0.4) if val >= 0 else Color(1.0, 0.5, 0.4)
		)
		_delta_container.add_child(lbl)
		_delta_labels.append(lbl)

	_delta_container.visible = true
	_delta_timer = delta_display_duration
	_showing_delta = true

# ── UI 建構 ───────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	custom_minimum_size = Vector2(bar_width + 20, 120)

	# 標題
	var title := Label.new()
	title.text = "分岔接近度"
	title.add_theme_font_size_override("font_size", label_font_size)
	title.position = Vector2(0, 0)
	add_child(title)

	# 量條背景
	_bar_bg = ColorRect.new()
	_bar_bg.size = Vector2(bar_width, bar_height)
	_bar_bg.position = Vector2(0, 22)
	_bar_bg.color = Color(0.15, 0.15, 0.15)
	add_child(_bar_bg)

	# 量條填充（寬度由接近度決定）
	_bar_fill = ColorRect.new()
	_bar_fill.size = Vector2(0, bar_height)
	_bar_fill.position = Vector2(0, 22)
	_bar_fill.color = COLOR_LOW
	add_child(_bar_fill)

	# 百分比標籤
	_percent_label = Label.new()
	_percent_label.add_theme_font_size_override("font_size", label_font_size)
	_percent_label.position = Vector2(bar_width + 8, 22)
	add_child(_percent_label)

	# CRITICAL 標籤（隱藏直到 is_critical）
	_critical_label = Label.new()
	_critical_label.text = "⚡ CRITICAL"
	_critical_label.add_theme_font_size_override("font_size", label_font_size)
	_critical_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	_critical_label.position = Vector2(160, 50)
	_critical_label.visible = false
	add_child(_critical_label)

	# 人格位移標籤（離初始向量的歐氏距離，比接近度更有意義）
	_disp_label = Label.new()
	_disp_label.text = "Δ人格 0.000"
	_disp_label.add_theme_font_size_override("font_size", label_font_size)
	_disp_label.add_theme_color_override("font_color", Color(0.5, 0.9, 1.0))
	_disp_label.position = Vector2(0, 50)
	add_child(_disp_label)

	# Delta 顯示區
	_delta_container = VBoxContainer.new()
	_delta_container.position = Vector2(0, 72)
	_delta_container.visible = false
	add_child(_delta_container)

func _update_display() -> void:
	if not is_node_ready():
		return

	# 量條寬度
	_bar_fill.size.x = bar_width * _proximity

	# 顏色插值
	var color: Color
	if _proximity < 0.5:
		color = COLOR_LOW.lerp(COLOR_MID, _proximity * 2.0)
	else:
		color = COLOR_MID.lerp(COLOR_HIGH, (_proximity - 0.5) * 2.0)
	_bar_fill.color = color

	# 百分比文字
	_percent_label.text = "%d%%" % int(_proximity * 100)

	# CRITICAL 標籤
	_critical_label.visible = _is_critical
