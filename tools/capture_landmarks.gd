extends SceneTree
## v0.3.1 QA shots: skull gate, portal, ogre, rain+lightning castle
## vista, FPP hands (sword/goblet/fire stitch).
## Run: xvfb-run godot --path . --resolution 1280x720 \
##   --script res://tools/capture_landmarks.gd

var _player: Node
var _cycle: Node
var _weather: Node
var _hands: Node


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
	gs.set_mode(1)  # Chill: monsters passive for framing
	print("chill=", gs.is_chill())
	_player = get_first_node_in_group("player")
	_cycle = get_first_node_in_group("day_night")
	_weather = main_scene.get_node_or_null("LandmarksBuilder/WeatherSystem")
	_hands = main_scene.get_node_or_null("LandmarksBuilder/FppHandsOverlay")
	print("weather=", _weather, " hands=", _hands,
		" landmarks=", main_scene.get_node_or_null("LandmarksBuilder"))
	DirAccess.make_dir_recursive_absolute("user://shots")
	_player.set_camera_mode(0)
	_hands.set("force_state", 0)  # EMPTY for world shots
	# Keep crew/horse out of the proof framing.
	for node in get_nodes_in_group("companions") \
			+ get_nodes_in_group("horse"):
		(node as Node3D).visible = false
		node.process_mode = Node.PROCESS_MODE_DISABLED

	var only_hands := "hands" in OS.get_cmdline_user_args()
	# 1. Skull Gate at night, dungeon approach.
	_cycle.set_time_hours(22.5)
	_player.global_position = Vector3(26, 1.2, -66)
	_player.apply_look_delta(Vector2(0.15, -0.07))
	await _settle(18)
	if not only_hands:
		await _save("v031_skullgate")

	# 2. Purple portal + dead-tree woods (demon hovers nearby).
	_player.global_position = Vector3(-16.5, 1.2, -51.5)
	_player.apply_look_delta(Vector2(-0.15, 0.04))
	await _settle(18)
	if not only_hands:
		await _save("v031_portal")

	# 3. Ogre mini-boss at dusk on the fortress road.
	_cycle.set_time_hours(10.5)
	_player.global_position = Vector3(0, 1.2, -39.5)
	_player.apply_look_delta(Vector2(0, 0.03))
	var ogre := get_first_node_in_group("enemy_ogre")
	if ogre != null:
		ogre.global_position = Vector3(0, 0.2, -46.5)
		ogre.set("move_speed", 0.0)
		ogre.process_mode = Node.PROCESS_MODE_DISABLED
		ogre.rotation.y = PI
	await _settle(18)
	if not only_hands:
		await _save("v031_ogre")

	# 4. Rain + lightning over the pine path / Dark Castle vista.
	_cycle.set_time_hours(22.5)
	_weather.set("force_rain", true)
	_weather.set("force_lightning", true)
	_player.global_position = Vector3(0, 1.2, -29)
	_player.apply_look_delta(Vector2(0, -0.10))
	await _settle(40)
	if not only_hands:
		await _save("v031_rain_castle")
	_weather.set("force_rain", false)
	_weather.set("force_lightning", false)

	# 5. FPP hands: sword / goblet / fire palm in Emberford by day.
	_cycle.set_time_hours(10.5)
	_player.global_position = Vector3(0, 1.2, 146)
	var panels: Array = []
	for state in [1, 2, 3]:
		_hands.set("force_state", state)
		await _settle(16)
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.resize(640, 360)
		panels.append(img)
	var stitch := Image.create(1920, 360, false, Image.FORMAT_RGBA8)
	for i in panels.size():
		stitch.blit_rect(panels[i], Rect2i(0, 0, 640, 360),
			Vector2i(i * 640, 0))
	stitch.save_png("user://shots/v031_fpp_hands.png")
	print("capture: v031_fpp_hands")
	print("capture_landmarks done")
	quit()


func _settle(frames: int) -> void:
	for i in frames:
		await process_frame


func _save(shot_name: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("user://shots/%s.png" % shot_name)
	print("capture: ", shot_name)
