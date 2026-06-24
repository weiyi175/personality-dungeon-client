# res://src/ui/MainMenuScene.gd
# 初始主選單：兩個入口——「勇闖地牢」(DungeonLifecycleSceneV2) 與「刺激戰鬥」(PvpScene)。
# 兩個子場景各自有「← 回主頁」鍵切回本場景（見各場景 _add_home_button）。
# 場景切換用 get_tree().change_scene_to_file（專案原本無切換機制，這是第一個 hub）。
extends Control

const DUNGEON_SCENE := "res://src/ui/DungeonLifecycleSceneV2.tscn"
const PVP_SCENE := "res://src/ui/PvpScene.tscn"

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	# 深色背景（與 PvpScene 一致的調性）。
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.09)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 22)
	center.add_child(vbox)

	var title := Label.new()
	title.text = "人格地牢"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 52)
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "選擇你的試煉"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 18)
	subtitle.add_theme_color_override("font_color", Color(0.70, 0.70, 0.78))
	vbox.add_child(subtitle)

	vbox.add_child(_spacer(12))
	vbox.add_child(_make_button("⚔   勇闖地牢", DUNGEON_SCENE))
	vbox.add_child(_make_button("🏆   刺激戰鬥", PVP_SCENE))

func _spacer(h: int) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, h)
	return s

func _make_button(text: String, scene_path: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(300, 66)
	btn.add_theme_font_size_override("font_size", 26)
	btn.pressed.connect(func() -> void: _go(scene_path))
	return btn

func _go(scene_path: String) -> void:
	var err := get_tree().change_scene_to_file(scene_path)
	if err != OK:
		push_error("切換場景失敗 %s code=%d" % [scene_path, err])
