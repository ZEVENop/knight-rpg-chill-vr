extends SceneTree
## QA captures for secret/bonus world features (v0.3.1):
##   xvfb-run godot --path . --resolution 1280x720 \
##     --script res://tools/capture_secrets.gd
## Saves v031_*.png into ~/workspace/game/knight-rpg/shots/.

var _player: Node
var _cycle: Node
var _out_dir: String


func _initialize() -> void:
	_run()


func _run() -> void:
	root.get_node("Settings").set_value("quality", 1)
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.player_name = "Kael"
	gs.session_started = true
	gs.controls_locked = false
	_player = get_first_node_in_group("player")
	_cycle = get_first_node_in_group("day_night")
	_out_dir = OS.get_environment("HOME") \
		+ "/workspace/game/knight-rpg/shots"
	DirAccess.make_dir_recursive_absolute(_out_dir)
	# Isolate discovery state so captures never touch the real save.
	var manager: Node = get_first_node_in_group("discovery_manager")
	if manager != null:
		manager.save_path = "user://capture_discovery.json"
		manager.reset_all()
	_player.set_camera_mode(0)
	# 1. Waterfall cave entrance (pond shore looking at the falls).
	_cycle.set_time_hours(10.5)
	_place(Vector3(31.5, 1.2, -41.0), Vector3(38.2, 2.4, -46.6))
	await _save("v031_cave_entrance")
	# 2. Cave interior: crystals, chest, blueprint pedestal.
	_place(Vector3(52.2, 1.2, -52), Vector3(59.2, 1.7, -52))
	await _save("v031_cave")
	# 3. Lit Emberford beacon at night, seen from the road.
	if manager != null:
		manager.ignite_beacon("emberford", false)
	_cycle.set_time_hours(22.5)
	_place(Vector3(-25, 1.2, 109), Vector3(-40, 11.5, 132))
	await _save("v031_beacon")
	# 4. Emberford waystone shrine by day.
	_cycle.set_time_hours(10.5)
	_place(Vector3(8.5, 1.2, 128.6), Vector3(8.5, 2.6, 135))
	await _save("v031_waystone")
	# 5. Gorge bridge + outpost from the north rim trail.
	_place(Vector3(-15, 5.6, 209), Vector3(7, 5.5, 190))
	await _save("v031_bridge")
	print("capture_secrets done")
	quit()


func _place(pos: Vector3, look_target: Vector3) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	var dir := look_target - (pos + Vector3(0, 1.6, 0))
	var yaw := atan2(-dir.x, -dir.z)
	_player.rotation.y = yaw
	_player.set("_yaw_target", yaw)
	_player.set("_model_yaw", yaw)
	_player.set("_cam_yaw", yaw)
	_player.set("_cam_yaw_target", yaw)
	var pitch := atan2(dir.y, Vector2(dir.x, dir.z).length())
	_player.apply_look_delta(Vector2(0, -pitch))


func _save(shot_name: String) -> void:
	for i in 7:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := _out_dir + "/" + shot_name + ".png"
	var error := image.save_png(path)
	print("capture: ", path, " ", image.get_size(), " err=", error)
