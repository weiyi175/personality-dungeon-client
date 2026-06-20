# res://src/ui/RadarChart.gd
extends Control

# 設定外觀
@export var radius: float = 120.0        # 雷達圖半徑
@export var line_color: Color = Color(0.2, 0.6, 1.0, 0.8) # 邊框顏色
@export var fill_color: Color = Color(0.2, 0.6, 1.0, 0.3) # 填充顏色
@export var axis_color: Color = Color(0.5, 0.5, 0.5, 0.5) # 軸線顏色
@export var neutral_color: Color = Color(0.8, 0.8, 0.2, 0.4) # 中性圈（值=0）顏色
@export var label_color: Color = Color.WHITE # 標籤顏色
@export var label_font_size: int = 11 # 標籤字體大小

# 常數
const OFFSET_RADIUS = 28 # 標籤距離頂點的偏移距離

# 與 PlayerManager.TRAIT_KEYS 保持一致（API 語義鍵名）
var traits: Array[String] = [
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

# 顯示用中文標籤（對應 traits 順序）
var trait_labels: Array[String] = [
	"衝動", "果斷", "樂觀",
	"避險", "多疑", "堅韌",
	"隨機", "求穩", "好奇",
]

var current_values: Dictionary = {}

func _is_valid_polygon(points: PackedVector2Array) -> bool:
	if points.size() < 3:
		return false
	return not Geometry2D.triangulate_polygon(points).is_empty()

func _ready():
	# 初始值：全 0.0（API 語義的中性）
	for t in traits:
		current_values[t] = 0.0

	if has_node("/root/PlayerManager"):
		PlayerManager.personality_changed.connect(_on_personality_updated)
		current_values = PlayerManager.personality.duplicate()
	else:
		push_warning("RadarChart: PlayerManager 未找到")

	queue_redraw()

func _on_personality_updated(new_values: Dictionary) -> void:
	current_values = new_values.duplicate()
	queue_redraw()

# 將 API 值域 [-1, 1] 映射到雷達圖半徑比例 [0, 1]
func _to_display(val: float) -> float:
	return (clamp(val, -1.0, 1.0) + 1.0) * 0.5

func _draw():
	if traits.size() < 3 or radius <= 0.0:
		return
	if size.x <= 0.0 or size.y <= 0.0:
		return

	var center = size / 2
	var angle_step = (PI * 2) / traits.size()

	# 1. 繪製背景蜘蛛網
	_draw_background_web(center, angle_step)

	# 2. 繪製中性圈（對應 val=0，即 display=0.5）
	_draw_neutral_ring(center, angle_step)

	# 3. 計算 9 個頂點（值域轉換後再乘半徑）
	var points = PackedVector2Array()
	for i in range(traits.size()):
		var val = current_values.get(traits[i], 0.0)
		var display_val = _to_display(val)
		var angle = angle_step * i - PI / 2
		var point = center + Vector2(cos(angle), sin(angle)) * radius * display_val
		points.append(point)

	# 4. 填充多邊形
	if _is_valid_polygon(points):
		draw_colored_polygon(points, fill_color)
		var outline_points = points.duplicate()
		outline_points.append(points[0])
		draw_polyline(outline_points, line_color, 2.0, true)

	# 5. 繪製標籤（含數值）
	_draw_labels(center, angle_step)

func _draw_background_web(center: Vector2, angle_step: float):
	# 放射軸線
	for i in range(traits.size()):
		var angle = angle_step * i - PI / 2
		var end_point = center + Vector2(cos(angle), sin(angle)) * radius
		draw_line(center, end_point, axis_color, 1.0)

	# 外圈（最大值 1.0 邊界）
	var outer = PackedVector2Array()
	for i in range(traits.size()):
		var angle = angle_step * i - PI / 2
		outer.append(center + Vector2(cos(angle), sin(angle)) * radius)
	draw_polyline(outer, axis_color, 1.0)

func _draw_neutral_ring(center: Vector2, angle_step: float) -> void:
	# API 值 val=0 會映射到 display=0.5，對應半徑中圈。
	var neutral_radius := radius * 0.5
	var ring = PackedVector2Array()
	for i in range(traits.size()):
		var angle = angle_step * i - PI / 2
		ring.append(center + Vector2(cos(angle), sin(angle)) * neutral_radius)
	if _is_valid_polygon(ring):
		draw_colored_polygon(ring, neutral_color)
		var outline = ring.duplicate()
		outline.append(ring[0])
		draw_polyline(outline, neutral_color, 1.0, true)

func _draw_labels(center: Vector2, angle_step: float):
	# 獲取系統預設字型
	var font = get_theme_default_font()
	if font == null:
		return # 字型不可用，跳過繪製
	
	# 遍歷每個性格維度並繪製標籤（縮寫 + 當前數值，方便 debug 變化）
	for i in range(traits.size()):
		var val = current_values.get(traits[i], 0.0)
		var label_text = "%s %.2f" % [trait_labels[i], val]

		# 計算旋轉角度
		var angle = angle_step * i - PI/2

		# 計算標籤位置 (半徑增加 OFFSET_RADIUS 偏移量)
		var label_radius = radius + OFFSET_RADIUS
		var label_pos = center + Vector2(cos(angle), sin(angle)) * label_radius

		# 計算文字寬度以進行水平居中
		var text_size = font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_font_size)

		# 調整位置使文字中心對齊
		var adjusted_pos = label_pos - Vector2(text_size.x / 2.0, 0)

		# 繪製文字標籤
		draw_string(font, adjusted_pos, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_font_size, label_color)

# Phase 2: 從 FrameSnapshot 更新圖表
# 映射 snapshot 中的策略比例到前 3 個 traits
func update_from_snapshot(snapshot: Dictionary) -> void:
	# 提取策略比例（如果存在）
	var p_agg = snapshot.get("p_aggressive", 0.0)
	var p_def = snapshot.get("p_defensive", 0.0)
	var p_bal = snapshot.get("p_balanced", 0.0)
	
	# 更新前 3 個 traits（映射到策略維度）
	# 這些值通常在 [0, 1] 範圍內，需要轉換到 [-1, 1]
	current_values["impulsiveness"] = (p_agg * 2.0) - 1.0  # agg → imp
	current_values["assertiveness"] = (p_def * 2.0) - 1.0  # def → ast
	current_values["optimism"] = (p_bal * 2.0) - 1.0       # bal → opt
	
	# 其他欄位（policy probabilities）
	if snapshot.has("pi_aggressive"):
		current_values["risk_aversion"] = (snapshot["pi_aggressive"] * 2.0) - 1.0
	if snapshot.has("pi_defensive"):
		current_values["suspicion"] = (snapshot["pi_defensive"] * 2.0) - 1.0
	if snapshot.has("pi_balanced"):
		current_values["endurance"] = (snapshot["pi_balanced"] * 2.0) - 1.0
	
	# Q-value means
	if snapshot.has("q_mean_aggressive"):
		current_values["randomness"] = clamp((snapshot["q_mean_aggressive"] - 0.5) * 2.0, -1.0, 1.0)
	if snapshot.has("q_mean_defensive"):
		current_values["stability_seeking"] = clamp((snapshot["q_mean_defensive"] - 0.5) * 2.0, -1.0, 1.0)
	if snapshot.has("q_mean_balanced"):
		current_values["curiosity"] = clamp((snapshot["q_mean_balanced"] - 0.5) * 2.0, -1.0, 1.0)
	
	queue_redraw()
