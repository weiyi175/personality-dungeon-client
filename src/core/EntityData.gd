# res://src/core/EntityData.gd
class_name EntityData
extends Resource

# 基礎識別
var id: String
var source_hash: String

# 權重數據 (Weights)
var weights: Vector3 # x:exp, y:con, z:ext

# 物理指標與視覺正規化 (Physics & Norms)
var raw_physics: Dictionary # 存放 re_peak, slr 等原始數據
var norms: Dictionary       # 存放 energy, stability, drift 等 0~1 的值

# 標籤系統
var tags: Array[String]

# 靜態工廠方法：將 JSON 字典轉換為強型別 Resource
static func from_dict(d: Dictionary) -> EntityData:
	var res = EntityData.new()
	res.id = d.get("entity_id", "unknown")
	res.source_hash = d.get("source_hash", "")
	
	# 映射權重
	res.weights = Vector3(
		d.get("w_exp", 0.0),
		d.get("w_con", 0.0),
		d.get("w_ext", 0.0)
	)
	
	# 映射物理與正規化指標
	res.raw_physics = {
		"re_peak": d.get("re_peak", 0.0),
		"slr": d.get("slr", 0.0)
	}
	res.norms = {
		"energy": d.get("n_energy", 0.0),
		"stability": d.get("n_stability", 0.0),
		"drift": d.get("n_drift", 0.0)
	}
	
	# 映射標籤 (當數值為 1 時加入標籤陣列)
	if d.get("tag_alpha", 0) == 1: res.tags.append("Alpha")
	if d.get("tag_survivor", 0) == 1: res.tags.append("Survivor")
	if d.get("tag_pulsar", 0) == 1: res.tags.append("Pulsar")
	
	return res
