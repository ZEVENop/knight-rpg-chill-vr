extends SceneTree
## v0.3.7 QA shots: street-level every settlement (foundations),
## FPP longsword/shield, companion/nameplate, mushroom, moon.
##   xvfb-run godot --path . --resolution 1280x720 \
##     --script res://tools/capture_v038.gd

var _shots_dir: String
var _player: Node
var _main: Node
var _cycle: Node


func _initialize() -> void:
	_run()


func _run() -> void:
	root.get_node("Settings").set_value("quality", 1)
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.player_name = "Kael"
	gs.session_started = true
	gs.controls_locked = false
	var pm: Node = root.get_node("ProgressManager")
	pm.level = 8
	_player = get_first_node_in_group("player")
	_cycle = get_first_node_in_group("day_night")
	_shots_dir = ProjectSettings.globalize_path("res://") + "../shots040"
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	_main._touch_layer.visible = true
	var tc: Node = _main.get_node_or_null("TouchLayer/TouchControls")
	if tc != null and tc.has_method("set_force_visible"):
		tc.set_force_visible(true)
	var party: Node = get_first_node_in_group("party_manager")
	party.save_path = "user://capture_party040.json"
	party.reset_party()
	var sheathe: Node = get_first_node_in_group("sheathe_controller")
	sheathe.set_auto_sheathe(false)
	sheathe.set_sheathed(false, false, true)

	_main.show_title_for_capture()
	await _save("kb040_title")
	var title: Node = _main.get_node_or_null("TitleScreen")
	if title != null and title.has_method("hide_title"):
		title.hide_title()
	_main._begin_gameplay() # unhide world frozen behind title
	_main._touch_layer.visible = true
	if tc != null and tc.has_method("set_force_visible"):
		tc.set_force_visible(true)
	paused = false

	_cycle.set_time_hours(22.6)
	await _shot("kb040_emberford_night_street_tpp", Vector3(0, 1.2, 161), 0.0, true)
	await _shot("kb040_emberford_night_street_fpp", Vector3(2, 1.2, 156), 0.0, false)
	await _shot("kb040_emberford_stalls_night", Vector3(-4, 1.2, 154), -0.5, true)
	_cycle.set_time_hours(10.5)
	await _shot("kb040_emberford_street", Vector3(0, 1.2, 166), 0.0, true)
	await _shot("kb040_emberford_shops", Vector3(-5, 1.2, 155), -0.45, true)
	await _shot("kb040_willowmere", Vector3(-27, 1.2, 95), 0.0, true)
	await _shot("kb040_outpost", Vector3(48, 1.2, 99), 0.0, true)
	await _shot("kb040_stonepeak", Vector3(-45, 1.2, 18), PI * 0.5, true)
	await _shot("kb040_capital_hub", Vector3(0, 1.2, 21), 0.0, true)
	await _shot("kb040_throne_facade", Vector3(-7, 1.2, 0), PI * 0.5, true)
	await _shot("kb040_capital_gates", Vector3(0, 1.2, 35), 0.0, true)
	await _shot("kb040_fortress", Vector3(0, 1.2, -77), 0.0, true)
	await _shot("kb040_dungeon", Vector3(28, 1.2, -80), 0.0, true)

	# FPP longsword + shield, clear of touch buttons.
	var horse0: Node = get_first_node_in_group("horse")
	if horse0 != null:
		horse0.global_position = Vector3(20, 0.4, 170) # park horse out of FPP frame
	_cycle.set_time_hours(10.5)
	_place(Vector3(0, 1.2, 152), 0.0, 0.0, false)
	await _save("kb040_fpp_sword_shield")
	var combat: Node = _player.get_node("XROrigin3D/XRCamera3D/Combat")
	combat.stamina = combat.max_stamina
	combat.try_attack()
	for i in 6:
		await process_frame
	await _save("kb040_fpp_swing")
	for i in 30:
		await process_frame
	combat.set_blocking(true)
	await _save("kb040_fpp_block")
	combat.set_blocking(false)

	# Companion formation + nameplate at conversational distance.
	party.recruit("alden")
	_place(Vector3(0, 1.2, 158), 0.0, 0.0, true)
	for member in party.recruited_members():
		member.global_position = Vector3(-2.6, 0.2, 161.4)
		member.rotation.y = 0.0
	await _save("kb040_companion_formation")
	_place(Vector3(0, 1.2, 158), 0.0, 0.0, false)
	for member in party.recruited_members():
		member.global_position = Vector3(0.8, 0.2, 154.5)
		member.rotation.y = PI
	await _save("kb040_nameplate_close")
	party.reset_party()

	# Mushroom forest dusk + night (muted caps, no pink wash).
	_cycle.set_time_hours(17.6)
	await _shot("kb040_mushroom_dusk", Vector3(42, 1.2, 104), deg_to_rad(-55), true)
	_cycle.set_time_hours(22.4)
	await _shot("kb040_mushroom_night", Vector3(42, 1.2, 104), deg_to_rad(-55), true)

	# Campfire sit.
	var rest: Node = get_first_node_in_group("rest_controller")
	var fire: Node = null
	var best := 1e9
	for f in get_nodes_in_group("campfires"):
		var d: float = (f as Node3D).global_position.distance_to(Vector3(5, 0, 154))
		if d < best:
			best = d
			fire = f
	if fire != null and rest != null:
		_place(Vector3(5, 0.2, 157.6), 0.0, 0.0, true)
		rest.sit_at_campfire(fire, _player)
		await _save("kb040_campfire_sit")
		rest.stand_up()

	# Animated moon above rooftops, three face states.
	_cycle.set_time_hours(22.6)
	_place(Vector3(2, 1.2, 164), deg_to_rad(6), 0.3, false)
	if _cycle.has_method("set_moon_phase"):
		_cycle.set_moon_phase(0.15, 1)
		await _save("kb040_moon_closed")
		_cycle.set_moon_phase(0.5, 1)
		await _save("kb040_moon_open")
		_cycle.set_moon_phase(0.7, 1)
		await _save("kb040_moon_grin")
		_cycle.clear_moon_phase_override()
	# Night road north (FPS 2 screenshot spot).
	await _shot("kb040_night_road", Vector3(0, 1.2, 140), 0.0, false)

	# v0.4.0: fortress interior floors + throne + guild + dragon.
	gs.set_flag("princess_rescued", true)
	_cycle.set_time_hours(22.6)
	await _shot("kb040_fortress_moons", Vector3(0, 1.2, -72), 0.0, false)
	await _shot("kb040_fortress_floor1", Vector3(0, 1.2, -104), 0.0, false)
	await _shot("kb040_fortress_floor2", Vector3(6, 6.2, -121), 0.6, false)
	await _shot("kb040_fortress_throne", Vector3(0, 11.2, -116), 0.0, false)
	_cycle.set_time_hours(10.5)
	await _shot("kb040_guild", Vector3(30, 1.2, 52), 0.0, true)
	await _shot("kb040_dragon_cavern", Vector3(244, 1.2, -40), -PI / 2, false)
	await _shot("kb040_home", Vector3(6, 1.2, 161), -PI / 2, true)
	var wm040 := get_first_node_in_group("world_map")
	if wm040 != null:
		wm040.call("open")
		await _save("kb040_world_map")
		wm040.call("close")
	print("capture_v040 done")
	quit()


func _place(pos: Vector3, yaw: float, pitch: float, tpp: bool) -> void:
	_player.set_camera_mode(1 if tpp else 0)
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation.y = yaw
	_player._yaw_target = yaw
	_player._pitch = pitch
	_player.set("_cam_yaw", yaw)
	_player.set("_cam_yaw_target", yaw)
	_player.set("_cam_pos_smooth", Vector3.ZERO)


func _shot(shot_name: String, pos: Vector3, yaw: float, tpp: bool) -> void:
	_place(pos, yaw, 0.04, tpp)
	await _save(shot_name)


func _save(shot_name: String) -> void:
	for i in 24:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(_shots_dir + "/" + shot_name + ".png")
	print("capture: ", shot_name)
