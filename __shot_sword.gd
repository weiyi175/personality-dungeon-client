extends Node2D
func _ready() -> void:
	var demo = preload("res://src/ui/SkeletonCutoutDemo.tscn").instantiate()
	demo.anim_mode = 2  # AnimMode.SWORD
	demo.stride_hz = 0.55  # slower swing for clear frames
	add_child(demo)
	for _w in 4:
		await get_tree().process_frame
	var vp := get_viewport_rect().size
	var cw := 280
	var cx := int(vp.x * 0.5) - cw / 2
	var cy := int(vp.y * 0.04)
	var ch := int(vp.y) - cy - 4
	var crop := Rect2i(cx, cy, cw, ch)
	var shots: Array[Image] = []
	for i in 6:
		for j in 12:
			await get_tree().process_frame
		shots.append(get_viewport().get_texture().get_image().get_region(crop))
	var comp := Image.create(cw * 6, ch, false, shots[0].get_format())
	for i in shots.size():
		comp.blit_rect(shots[i], Rect2i(0, 0, cw, ch), Vector2i(i * cw, 0))
	comp.save_png("res://_shot_sword.png")
	get_tree().quit()
