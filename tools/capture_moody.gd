extends SceneTree
## v0.3.1 QA shots: moody daytime palette, small distance-faded
## nameplates (close vs far), ridge mountains.
## Run: xvfb-run godot --path . --resolution 960x540 \
##   --script res://tools/capture_moody.gd
## Saves to user://shots/ (copy out to shots/ afterwards).
## Note: player yaw is driven by apply_look_delta, not rotation.y.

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
	cycle.set_time_hours(10.5)
	player.set_camera_mode(0)

	# 1. Emberford plaza, Elder Rowan ~6 m ahead-right: small
	#    nameplate, houses, lamps, earthy grass/dirt.
	player.global_position = Vector3(3, 1.2, 153)
	player.apply_look_delta(Vector2(0.25, 0.05))
	await _settle()
	_report_plates(player, "close")
	await _save("v031_moody_day")

	# 2. Same village from ~15 m south: plates must be gone.
	player.global_position = Vector3(3, 1.2, 163)
	player.apply_look_delta(Vector2(-0.25, 0.0))
	await _settle()
	_report_plates(player, "far")
	await _save("v031_nameplate_far")

	# 3. Capital gates: two guards ~7 m, ridge mountains beyond.
	player.global_position = Vector3(0, 1.2, 33.5)
	await _settle()
	_report_plates(player, "capital")
	await _save("v031_capital_guards")

	# 4. Looking south from Emberford: village roofs + southern
	#    ridge mountains in fog.
	player.global_position = Vector3(0, 1.2, 140)
	player.apply_look_delta(Vector2(-PI, -0.08))
	await _settle()
	await _save("v031_mountains_south")
	print("capture_moody done")
	quit()


func _settle() -> void:
	# Let physics + the 4x/sec nameplate throttle run.
	for i in 25:
		await process_frame


func _report_plates(player: Node, tag: String) -> void:
	for label in get_nodes_in_group("nameplates"):
		var dist: float = label.global_position.distance_to(
			player.global_position)
		if dist < 30.0:
			print("plate[%s] '%s' dist=%.1f visible=%s alpha=%.2f "
				% [tag, label.text, dist, label.visible,
				label.modulate.a],
				"font=%d pixel=%.4f" % [label.font_size,
				label.pixel_size])


func _save(shot_name: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("user://shots/%s.png" % shot_name)
	print("capture: ", shot_name)
