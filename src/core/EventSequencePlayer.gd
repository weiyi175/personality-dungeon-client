# res://src/core/EventSequencePlayer.gd
# 事件序列播放器：接收 BifurcationController.sequence_ready，
# 依序將每個 event 的 feature_deltas 注入 PlayerManager，
# 並記錄軌跡（供 A/B 測試分析）。
#
# 用法：
#   BifurcationController.sequence_ready.connect(EventSequencePlayer.play_sequence)
extends Node

# ── 信號 ─────────────────────────────────────────────────────────────────────
signal sequence_started(n_steps: int, target: String)
signal step_applied(step_index: int, feature_deltas: Dictionary, new_proximity: float)
signal sequence_finished(trajectory: Array)  # Array[Dictionary] 每步的人格快照
signal sequence_aborted(reason: String)

# ── 設定 ─────────────────────────────────────────────────────────────────────
# 每步之間的等待時間（秒）；0 = 立即連發
@export var step_interval_sec: float = 0.5
# 超出此 proximity 後自動停止（防止過度推進）
@export var max_proximity_guard: float = 1.0

# ── 狀態 ─────────────────────────────────────────────────────────────────────
var _playing: bool = false
var _current_sequence: Dictionary = {}
var _step_index: int = 0
var _trajectory: Array = []  # 每步的 {personality, proximity}
var _timer: float = 0.0
var _pending_step: bool = false

func _ready() -> void:
	# 自動連接 BifurcationController（若為 Autoload）
	if has_node("/root/BifurcationController"):
		BifurcationController.sequence_ready.connect(play_sequence)
		print("[EventSequencePlayer] 已連接 BifurcationController")

func _process(delta: float) -> void:
	if not _pending_step:
		return
	_timer -= delta
	if _timer <= 0.0:
		_pending_step = false
		_apply_next_step()

# ── 公開 API ──────────────────────────────────────────────────────────────────

func play_sequence(sequence: Dictionary) -> void:
	if _playing:
		sequence_aborted.emit("上一個序列尚未完成，跳過新序列")
		return
	if not sequence.has("events") or sequence["events"].is_empty():
		sequence_aborted.emit("序列為空")
		return

	_current_sequence = sequence
	_step_index = 0
	_trajectory = []
	_playing = true

	var n: int = sequence.get("n_steps", sequence["events"].size())
	var target: String = sequence.get("target", "personality_shift")
	sequence_started.emit(n, target)

	# 開始第一步（若 step_interval > 0 則延遲）
	_schedule_step()

func stop() -> void:
	if _playing:
		_playing = false
		_pending_step = false
		sequence_aborted.emit("手動停止")

# ── 內部 ──────────────────────────────────────────────────────────────────────

func _schedule_step() -> void:
	if step_interval_sec <= 0.0:
		_apply_next_step()
	else:
		_timer = step_interval_sec
		_pending_step = true

func _apply_next_step() -> void:
	if not _playing:
		return

	var events: Array = _current_sequence.get("events", [])
	if _step_index >= events.size():
		_finish_sequence()
		return

	var event: Dictionary = events[_step_index]
	var deltas: Dictionary = event.get("feature_deltas", {})
	var proximity: float = event.get("proximity", 0.0)

	# Proximity 防護
	if proximity > max_proximity_guard:
		_finish_sequence()
		return

	# 將 delta 累積進 PlayerManager 的事件位移層（不會被下一個 RL 回合覆寫）
	if has_node("/root/PlayerManager"):
		PlayerManager.apply_event_delta(deltas)

		# 記錄本步軌跡
		_trajectory.append({
			"step": _step_index,
			"proximity": proximity,
			"personality": PlayerManager.personality.duplicate(),
			"feature_deltas": deltas.duplicate(),
		})
	else:
		push_warning("[EventSequencePlayer] PlayerManager 未找到，跳過此步")

	step_applied.emit(_step_index, deltas, proximity)
	_step_index += 1

	if _step_index < events.size():
		_schedule_step()
	else:
		_finish_sequence()

func _finish_sequence() -> void:
	_playing = false
	_pending_step = false
	sequence_finished.emit(_trajectory.duplicate())
