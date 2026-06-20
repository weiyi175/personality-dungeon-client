# res://src/core/PersonalityManager.gd
# 薄包裝層：委派給 PlayerManager，保持向下相容
extends Node

func get_personality() -> Dictionary:
	if has_node("/root/PlayerManager"):
		return PlayerManager.personality.duplicate()
	return {}

func get_trait(trait_name: String) -> float:
	if has_node("/root/PlayerManager"):
		return PlayerManager.get_trait(trait_name)
	return 0.0
