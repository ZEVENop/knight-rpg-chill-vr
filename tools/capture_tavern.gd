extends SceneTree
## QA shots: tavern interior with patrons, inn bedroom, campfire
## sit orbit (two angles). Run under xvfb (not --headless):
##   xvfb-run godot --path . --script res://tools/capture_tavern.gd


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
	gs.set_mode(1) # Chill: clean HUD, no night-spawn toast
	var player: Node = get_first_node_in_group("player")
	var cycle: Node = get_first_node_in_group("day_night")
	var rest: Node = get_first_node_in_group("rest_controller")
	print("rest_controller: ", rest != null,
		" patrons: ", get_nodes_in_group("tavern_patrons").size(),
		" interiors: ", main_scene.get_node_or_null("Interiors") != null)
	player.set_camera_mode(0)
	var only := ""
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		only = args[0]

	# Tavern interior at night, looking across tables to counter.
	if only in ["", "tavern"]:
		cycle.set_time_hours(21.3)
		_place(player, Vector3(-10.1, -44.85, 159.3), 1.12, -0.07)
		await _wait(10)
		await _save("v031_tavern")

	# Inn bedroom upstairs.
	if only in ["", "bedroom"]:
		cycle.set_time_hours(22.1)
		_place(player, Vector3(-11.4, -38.05, 158.9), 0.95, -0.10)
		await _wait(14)
		await _save("v031_bedroom")

	# Campfire sit at night: orbit angle A (behind knight, fire +
	# Demon Moon north), then angle B from the other side.
	if only not in ["", "campfire"]:
		print("capture_tavern done")
		quit()
		return
	cycle.set_time_hours(22.4)
	_place(player, Vector3(5, 0.2, 157.6), 0.0, 0.0)
	await _wait(6)
	var campfire: Node = null
	for fire in get_nodes_in_group("campfires"):
		if fire.global_position.distance_to(Vector3(5, 0, 154)) < 2.0:
			campfire = fire
	campfire.interact(player)
	print("sitting: ", rest.is_sitting, " player at ",
		player.global_position)
	await _wait(14)
	await _save("v031_campfire_sit")
	rest.orbit_yaw += 2.45
	rest.set("_drag_idle", 0.0)
	await _wait(10)
	await _save("v031_campfire_sit2")
	rest.stand_up()
	print("stood up: ", not rest.is_sitting)
	print("capture_tavern done")
	quit()


func _place(player: Node, pos: Vector3, yaw: float, pitch: float) -> void:
	player.global_position = pos
	player.rotation.y = yaw
	player.set("_yaw_target", yaw)
	player.set("_model_yaw", yaw)
	player.set("_pitch", pitch)
	player.set("_pitch_target", pitch)
	player.set("velocity", Vector3.ZERO)


func _wait(frames: int) -> void:
	for i in frames:
		await process_frame


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := OS.get_environment("HOME") \
		+ "/workspace/game/knight-rpg/shots"
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir + "/" + shot_name + ".png"
	var error := image.save_png(path)
	print("capture: ", path, " ", image.get_size(), " err=", error)
