# res://src/core/PlayerManager.gd
extends Node

# --- 信號定義 ---
# 當人格向量更新時通知 UI；當遺言池更新時通知文字清單
signal personality_changed(new_values: Dictionary)
signal quotes_updated(current_quotes: Array)

# --- API trait 鍵名（與 POST /personality/infer_sbert 回傳 vector 完全一致）---
const TRAIT_KEYS: Array[String] = [
	"impulsiveness",
	"assertiveness",
	"optimism",
	"risk_aversion",
	"suspicion",
	"endurance",
	"randomness",
	"stability_seeking",
	"curiosity",
]

# --- 核心數據 ---
# 9 維人格向量，值域 [-1.0, 1.0]，直接對應 API 回傳值，不做轉換
var personality: Dictionary = {}

# 事件累積位移：分岔事件對人格的累積擾動。RL 每回合只覆寫「基底」（set_personality_base），
# 事件位移獨立累積後疊加上去，避免事件被 RL snapshot 沖掉（P7-H 事件持久化修正）。
var event_offset: Dictionary = {}

# 20 句文字記憶池 (FIFO 隊列)
var quotes: Array[String] = []

func _ready() -> void:
	for key in TRAIT_KEYS:
		personality[key] = 0.0
		event_offset[key] = 0.0

# --- 主接口：由 API 回傳的 vector 直接覆寫人格向量 ---
# vector: API 回傳的 dict，如 {"impulsiveness": 0.77, "curiosity": 0.78, ...}
func set_personality_from_api(vector: Dictionary) -> void:
	for key in TRAIT_KEYS:
		if vector.has(key):
			personality[key] = clamp(float(vector[key]), -1.0, 1.0)
	personality_changed.emit(personality)
	_print_debug_info()

# --- 測試接口：直接覆寫整個向量（手動 override，供 DebugPanel 使用）---
# override_values: 字典格式，如 {"impulsiveness": 0.5, "curiosity": -0.3}
func set_personality_manual(override_values: Dictionary) -> void:
	for key in TRAIT_KEYS:
		if override_values.has(key):
			personality[key] = clamp(float(override_values[key]), -1.0, 1.0)
	personality_changed.emit(personality)
	_print_debug_info()

# --- RL 基底覆寫：人格 = clamp(RL 基底 + 事件累積位移) ---
# 供 PlayableLoopController 每回合用 RL snapshot 設定基底，同時保留事件位移。
func set_personality_base(base_values: Dictionary) -> void:
	for key in TRAIT_KEYS:
		if base_values.has(key):
			personality[key] = clamp(
				float(base_values[key]) + float(event_offset.get(key, 0.0)),
				-1.0, 1.0
			)
	personality_changed.emit(personality)
	_print_debug_info()

# --- 套用分岔事件位移：累積進 event_offset，並立即反映到 personality ---
func apply_event_delta(deltas: Dictionary) -> void:
	for key in TRAIT_KEYS:
		if deltas.has(key):
			event_offset[key] = float(event_offset.get(key, 0.0)) + float(deltas[key])
			personality[key] = clamp(
				personality[key] + float(deltas[key]), -1.0, 1.0
			)
	personality_changed.emit(personality)
	_print_debug_info()

# --- 清空事件累積位移（每個測試會話開始時呼叫）---
func reset_event_offset() -> void:
	for key in TRAIT_KEYS:
		event_offset[key] = 0.0

# --- 追加文字記憶（不影響人格向量，僅供記錄）---
func push_quote(text: String) -> void:
	var safe_text := text.left(20)
	if safe_text.is_empty():
		return
	quotes.push_back(safe_text)
	if quotes.size() > 20:
		quotes.pop_front()
	quotes_updated.emit(quotes)

# --- 查詢 ---
func get_trait(trait_name: String) -> float:
	return personality.get(trait_name, 0.0)

# --- 重置（歸零，對應 API 語義的中性值）---
func reset_player_data() -> void:
	for key in TRAIT_KEYS:
		personality[key] = 0.0
		event_offset[key] = 0.0
	quotes.clear()
	personality_changed.emit(personality)
	quotes_updated.emit(quotes)

func _print_debug_info() -> void:
	print("--- PlayerManager ---")
	for key in TRAIT_KEYS:
		print("  %s: %.3f" % [key, personality[key]])
	print("---------------------")
