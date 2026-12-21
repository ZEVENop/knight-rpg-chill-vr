extends SceneTree
## Quick QA shots: viewmodel, TPP knight, demon moon night street.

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
	# FPP village street day.
	cycle.set_time_hours(10.0)
	player.global_position = Vector3(0, 1.2, 158)
	player.rotation.y = 0.0
	player.set_camera_mode(0)
	await _save("q1_fpp_street")
	# TPP knight.
	player.set_camera_mode(1)
	player.apply_look_delta(Vector2(0, 0.35))
	for i in 20:
		await process_frame
	await _save("q2_tpp_knight")
	# Night demon moon street looking north.
	player.set_camera_mode(0)
	cycle.set_time_hours(22.5)
	player.global_position = Vector3(0, 1.2, 150)
	player.rotation.y = 0.0
	player.apply_look_delta(Vector2(0, -0.42))
	for i in 10:
		await process_frame
	await _save("q3_demon_moon")
	print("capture_quick done")
	quit()


func _save(shot_name: String) -> void:
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("user://shots/%s.png" % shot_name)
	print("capture: ", shot_name)
