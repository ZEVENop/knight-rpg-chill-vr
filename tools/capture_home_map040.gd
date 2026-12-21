extends SceneTree
## v0.4.0 visual QA: home exterior/interior, imported monsters,
## manor, world map + minimap.
## xvfb-run godot --path . --resolution 1280x720 \
##   --script res://tools/capture_home_map040.gd


func _initialize() -> void:
	_run()


func _run() -> void:
	root.get_node("Settings").set_value("quality", 1)
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	for i in 16:
		await physics_frame
	var gs: Node = root.get_node("GameState")
	gs.session_started = true
	gs.controls_locked = false
	var player: Node = get_first_node_in_group("player")
	var cycle: Node = get_first_node_in_group("day_night")
	DirAccess.make_dir_recursive_absolute("user://shots")
	cycle.set_time_hours(10.0)
	player.set_camera_mode(0)
	# Home exterior from plaza.
	await _look(player, Vector3(6, 1.2, 161), Vector3(17.5, 1.5, 161),
		"v040_home_ext")
	# Home interior.
	await _shot(player, Vector3(13.9, -44.85, 161), -PI / 2,
		"v040_home_int")
	# Shadow wolves in east woods (Chill so they pose, not maul).
	gs.set_mode(1)
	await _look(player, Vector3(20, 1.2, 122), Vector3(30, 0.8, 114),
		"v040_wolves")
	# Bone golem on dungeon road.
	await _look(player, Vector3(8, 1.2, -58), Vector3(17, 1.6, -66),
		"v040_bone_golem")
	gs.set_mode(0)
	# Manor west of Emberford.
	await _look(player, Vector3(-28, 1.2, 160), Vector3(-48, 3, 160),
		"v040_manor")
	# Mushroom forest models.
	await _shot(player, Vector3(56, 1.2, 88), -PI / 2, "v040_mushrooms")
	# HUD with minimap at Emberford plaza.
	await _shot(player, Vector3(0, 1.2, 158), 0.0, "v040_minimap")
	# Full world map with live icons.
	var world_map := get_first_node_in_group("world_map")
	world_map.call("open")
	for i in 10:
		await process_frame
	await _save("v040_world_map")
	world_map.call("close")
	print("capture_home_map040 done")
	quit()


func _look(player: Node, pos: Vector3, target: Vector3,
		shot_name: String) -> void:
	var dir := target - pos
	await _shot(player, pos, atan2(-dir.x, -dir.z), shot_name)


func _shot(player: Node, pos: Vector3, yaw: float,
		shot_name: String) -> void:
	player.global_position = pos
	player.rotation.y = yaw
	player.set("_yaw_target", yaw)
	player.set("_model_yaw", yaw)
	player.set("_cam_yaw", yaw)
	player.set("_cam_yaw_target", yaw)
	player.set("velocity", Vector3.ZERO)
	for i in 14:
		await process_frame
	await _save(shot_name)


func _save(shot_name: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("user://shots/%s.png" % shot_name)
	print("capture: ", shot_name)
