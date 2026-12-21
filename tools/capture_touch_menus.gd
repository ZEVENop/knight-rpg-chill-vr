extends SceneTree
## v0.3.2 proof: scripted taps (emulated mouse, exactly what an
## Android touch delivers now) through title -> settings -> name
## entry -> character select -> intro skip -> gameplay.
## Run under xvfb:
##   xvfb-run godot --path . --resolution 1280x720 \
##     --script res://tools/capture_touch_menus.gd


func _initialize() -> void:
	_run()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	change_scene_to_file("res://scenes/main.tscn")
	for i in 30:
		await process_frame
	await _save("v032_01_title")
	await _tap("Settings")
	await _save("v032_02_settings")
	await _tap("Close")
	await _tap("New Game")
	await _save("v032_03_name_entry")
	await _tap("Kael")
	await _tap("Choose Your Class")
	await _save("v032_04_character_select")
	await _tap("Begin as")
	for i in 20:
		await process_frame
	await _save("v032_05_intro")
	await _tap("Skip")
	for i in 30:
		await process_frame
	await _save("v032_06_gameplay")
	print("capture_touch_menus done")
	quit()


func _find_button(text_part: String) -> Button:
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Button and (node as Button).is_visible_in_tree() \
				and (node as Button).text.contains(text_part):
			return node
		for child in node.get_children():
			stack.append(child)
	return null


func _tap(text_part: String) -> void:
	var btn := _find_button(text_part)
	if btn == null:
		printerr("capture: button not found: ", text_part)
		return
	var center: Vector2 = btn.get_global_rect().get_center()
	print("capture: tap ", btn.text, " at ", center)
	for pressed_state in [true, false]:
		var motion := InputEventMouseMotion.new()
		motion.position = center
		motion.global_position = center
		Input.parse_input_event(motion)
		var tap := InputEventMouseButton.new()
		tap.button_index = MOUSE_BUTTON_LEFT
		tap.pressed = pressed_state
		tap.position = center
		tap.global_position = center
		Input.parse_input_event(tap)
		Input.flush_buffered_events()
		for i in 5:
			await process_frame


func _save(shot_name: String) -> void:
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(
		"res://../shots/" + shot_name + ".png")
	image.save_png(path)
	print("capture: saved ", path)
