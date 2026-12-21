extends SceneTree
## QA shots: ambient birds by day / bats by night (v0.3.4).
## Low quality tier (phone worst case) + deterministic flock
## clock via WeatherSystem.set_flock_preview, so the same birds
## are in the same place on every run.
##   godot --path . --script tools/capture_birds.gd   (under xvfb)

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
	var weather: Node = main_scene.get_node_or_null(
		"LandmarksBuilder/WeatherSystem")
	DirAccess.make_dir_recursive_absolute("user://shots")
	player.set_camera_mode(0)
	# Day: Emberford street looking north, level then tilted up.
	cycle.set_time_hours(10.0)
	player.global_position = Vector3(0, 1.2, 158)
	player.rotation.y = 0.0
	weather.set_flock_preview("birds", 9.0)
	await _save("birds_day_street_level")
	player.apply_look_delta(Vector2(0, -0.16))
	await _save("birds_day_street_up")
	# Day: fortress road looking north at the Dark Castle keep.
	player.global_position = Vector3(0, 1.2, -64)
	player.rotation.y = 0.0
	weather.set_flock_preview("birds", 8.0)
	await _save("birds_day_castle")
	# Night: Emberford street, Demon Moon + bats across the disc.
	cycle.set_time_hours(22.5)
	cycle.set_moon_phase(0.5, 1.0)
	player.global_position = Vector3(0, 1.2, 150)
	player.rotation.y = 0.0
	player.apply_look_delta(Vector2(0, -0.30))
	weather.set_flock_preview("bats", 2.0)
	await _save("bats_night_moon")
	weather.clear_flock_preview()
	print("capture_birds done")
	quit()


func _save(shot_name: String) -> void:
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("user://shots/%s.png" % shot_name)
	print("capture: ", shot_name, " ", image.get_size())
