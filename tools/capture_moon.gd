extends SceneTree
## QA shots: Demon Moon night street + sunset, Emberford looking north.

func _initialize() -> void:
	_run()


func _run() -> void:
	root.get_node("Settings").set_value("quality", 0)
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.player_name = "Kael"
	gs.session_started = true
	gs.controls_locked = false
	var player: Node = get_first_node_in_group("player")
	var cycle: Node = get_first_node_in_group("day_night")
	DirAccess.make_dir_recursive_absolute("user://shots")
	player.set_camera_mode(0)
	player.global_position = Vector3(0, 1.2, 150)
	player.rotation.y = 0.0
	# Sunset: moon rising low over the street.
	cycle.set_time_hours(18.2)
	player.apply_look_delta(Vector2(0, -0.30))
	for i in 10:
		await process_frame
	await _save("v031_sunset")
	# Deep night 22:30, looking north slightly up.
	cycle.set_time_hours(22.5)
	player.apply_look_delta(Vector2(0, -0.08))
	for i in 10:
		await process_frame
	await _save("v031_demon_moon")
	cycle.set_time_hours(10.0)
	for i in 10:
		await process_frame
	await _save("v031_day")
	print("capture_moon done darkness=", cycle.darkness_factor())
	quit()


func _save(shot_name: String) -> void:
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("user://shots/%s.png" % shot_name)
	print("capture: ", shot_name, " ", image.get_size())
