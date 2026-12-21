extends SceneTree
## v0.3.3 QA shots WITH touch HUD visible (phone view).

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
	main_scene._touch_layer.visible = true
	var overlay: Node = main_scene.get_node_or_null("TouchLayer/TouchControls")
	if overlay != null and overlay.has_method("set_force_visible"):
		overlay.set_force_visible(true)
	DirAccess.make_dir_recursive_absolute("user://shots033")
	var party0: Node = get_first_node_in_group("party_manager")
	if party0 != null:
		for id in ["alden", "sylvaris", "elowen", "borin"]:
			party0.dismiss(id)
	# Let villagers start walking.
	cycle.set_time_hours(10.0)
	for i in 90:
		await physics_frame
	# 1 village street TPP, villagers walking, touch HUD.
	_place(player, Vector3(0, 1.2, 160), 0.0, 0.12, true)
	for i in 30:
		await physics_frame
	await _save("v033_01_village_touch")
	# 2 knight side profile.
	_place(player, Vector3(0, 1.2, 156), deg_to_rad(90), 0.05, true)
	await _save("v033_02_knight_side")
	# 3 campfire close, flame layers.
	var fire: Node = null
	var best := 1e9
	for f in get_nodes_in_group("campfires"):
		var d: float = (f as Node3D).global_position.distance_to(Vector3(5, 0, 154))
		if d < best:
			best = d
			fire = f
	if fire != null:
		var fp: Vector3 = (fire as Node3D).global_position
		_place(player, fp + Vector3(-3.4, 1.0, 0), deg_to_rad(-90), 0.22, false)
		await _save("v033_03_campfire")
		await _save("v033_03b_campfire2")
	# 4 night blood moon over village rooftops.
	cycle.set_time_hours(22.5)
	_place(player, Vector3(0, 1.2, 162), 0.0, 0.42, false)
	for i in 20:
		await process_frame
	await _save("v033_04_blood_moon")
	# 5 parchment map.
	cycle.set_time_hours(10.0)
	var hud: Node = main_scene.get_node("HUD")
	if hud != null and hud.has_method("toggle_map"):
		hud.toggle_map()
	elif hud != null:
		var wm: Node = hud.get_node_or_null("WorldMap")
		if wm != null:
			wm.visible = true
	await _save("v033_05_map")
	var wm2: Node = hud.get_node_or_null("WorldMap") if hud != null else null
	if wm2 != null:
		wm2.visible = false
	# 6 goblin camp east woods.
	_place(player, Vector3(46, 1.2, 130), deg_to_rad(-70), 0.05, false)
	await _save("v033_06_goblin_camp")
	# 7 horseback vista toward capital/castles.
	var horse: Node = get_first_node_in_group("horse")
	if horse != null:
		_place(player, Vector3(0, 1.2, 120), 0.0, 0.08, true)
		horse.global_position = Vector3(0, 0.4, 118)
		horse.mount(player)
		for i in 20:
			await physics_frame
		await _save("v033_07_horse_castle_vista")
		horse.force_dismount()
	print("capture_v033 done")
	quit()

func _place(player: Node, pos: Vector3, yaw: float, pitch: float, tpp: bool) -> void:
	player.set_camera_mode(1 if tpp else 0)
	player.global_position = pos
	player.velocity = Vector3.ZERO
	player.rotation.y = yaw
	player._yaw_target = yaw
	player._pitch = pitch
	player._pitch_target = pitch

func _save(shot_name: String) -> void:
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("user://shots033/%s.png" % shot_name)
	print("capture: ", shot_name)
