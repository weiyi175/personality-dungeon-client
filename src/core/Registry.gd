# res://src/core/Registry.gd
extends Node

# 儲存所有靈魂實體的字典，Key 為 entity_id
var entities: Dictionary = {}
# 儲存來源元數據 (provenance)
var metadata: Dictionary = {}

func _ready() -> void:
	# 建議將路徑定義在常數中方便維護
	var data_path = "res://data/registry.json"
	load_data(data_path)

func load_data(path: String) -> void:
	if not FileAccess.file_exists(path):
		push_error("Registry Error: 找不到數據檔案於 " + path)
		return
		
	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	
	var json_data = JSON.parse_string(content)
	if json_data == null:
		push_error("Registry Error: JSON 解析失敗，請檢查檔案格式。")
		return
		
	# 儲存元數據（如 source_file, version 等）
	if json_data.has("provenance"):
		metadata = json_data["provenance"]
		print("Registry: 載入版本 ", metadata.get("version", "unknown"))

	# 遍歷並轉換實體
	if json_data.has("entities"):
		var count = 0
		for d in json_data["entities"]:
			var ent = EntityData.from_dict(d)
			entities[ent.id] = ent
			count += 1
		print("Registry: 成功載入 ", count, " 個靈魂實體。")
	else:
		push_warning("Registry Warning: JSON 中找不到 'entities' 欄位。")

# 提供一個方便的查詢函式
func get_entity(id: String) -> EntityData:
	return entities.get(id, null)
