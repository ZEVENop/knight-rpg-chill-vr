extends SceneTree
## v0.4.3 QA capture: icon HUD, caravan/patrol lanes, muted tent,
## graveyard, ravine citadel + mounted ride frame sequence.
##   xvfb-run godot --path . --resolution 1280x720 \
##     --script res://tools/capture_v042.gd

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
	_player = get_first_node_in_group("player")
	_cycle = get_first_node_in_group("day_night")
	_shots_dir = ProjectSettings.globalize_path("res://") + "../shots043"
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	_main._touch_layer.visible = true
	var tc: Node = _main.get_node_or_null("TouchLayer/TouchControls")
	if tc != null and tc.has_method("set_force_visible"):
		tc.set_force_visible(true)
	_main.show_title_for_capture()
	await _save("kb043_title")
	var title: Node = _main.get_node_or_null("TitleScreen")
	if title != null and title.has_method("hide_title"):
		title.hide_title()
	_main._begin_gameplay()
	_main._touch_layer.visible = true
	if tc != null and tc.has_method("set_force_visible"):
		tc.set_force_visible(true)
	paused = false

	var ride_only := "ride" in OS.get_cmdline_user_args()
	if not ride_only:
		await _shots()
	_cycle.set_time_hours(9.2)
	if "surreal" in OS.get_cmdline_user_args():
		for i in 24:
			_place(Vector3(1618, 10.5, -1568), -0.785, 0.34, false)
			for j in 14:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(
				_shots_dir + "/surreal_%03d.png" % i)
		for i in 12:
			_place(Vector3(6, 1.2, -64), 0.62, 0.3, false)
			for j in 14:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(
				_shots_dir + "/eye_%03d.png" % i)
		print("SURREAL_DONE")
		quit(0)
		return
	# --- Mounted ride up the causeway to the citadel gate.
	var horse: Node = get_first_node_in_group("horse")
	horse.global_position = Vector3(1552, 0.3, -1502)
	horse.rotation.y = -0.785
	var fpp := "fpp" in OS.get_cmdline_user_args()
	_place(Vector3(1552, 1.2, -1500), -0.785, 0.02, not fpp)
	for i in 20:
		await physics_frame
	horse.mount(_player)
	for i in 10:
		await physics_frame
	Input.action_press("move_forward", 1.0)
	Input.action_press("sprint", 1.0)
	var frame := 0
	var start := Vector3(1552, 0, -1502)
	var gate := Vector3(1674, 26, -1624)
	while frame < 320:
		# Steer along winding cliff path waypoints.
		var hp0: Vector3 = horse.global_position
		var best_t := 0.0
		var best_d := 1e9
		for wi in 41:
			var wt := float(wi) / 40.0
			var wp := _path_point(wt)
			var dd := Vector2(hp0.x - wp.x, hp0.z - wp.z).length()
			if dd < best_d:
				best_d = dd
				best_t = wt
		var target := _path_point(minf(best_t + 0.045, 1.0))
		var to_t := target - hp0
		horse.rotation.y = atan2(-to_t.x, -to_t.z)
		_player.rotation.y = horse.rotation.y
		_player._yaw_target = horse.rotation.y
		for i in 6:
			await physics_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		image.save_png(_shots_dir + ("/ridefpp_%03d.png" if fpp else "/ride_%03d.png") % frame)
		frame += 1
		var hp: Vector3 = horse.global_position
		if hp.distance_to(gate) < 9.0:
			break
		if frame % 20 == 0:
			print("ride frame ", frame, " horse ", hp,
				" dist_to_gate ", snappedf(hp.distance_to(gate), 0.1))
	Input.action_release("move_forward")
	Input.action_release("sprint")
	print("RIDE_DONE frames=", frame, " horse=", horse.global_position,
		" gate=", gate, " travelled=",
		snappedf(horse.global_position.distance_to(start), 0.1))
	await _save("kb043_citadel_gate_arrival")
	quit(0)


func _path_point(t: float) -> Vector3:
	var a := Vector3(1548, 0, -1498)
	var g := Vector3(1674, 26, -1624)
	var dir := (Vector3(g.x, 0, g.z) - Vector3(a.x, 0, a.z)).normalized()
	var side := Vector3(-dir.z, 0, dir.x)
	var p := a.lerp(g, t)
	p += side * sin(t * PI * 2.3) * 8.0 * (1.0 - t * 0.55)
	p.y = 26.0 * t * t * (3.0 - 2.0 * t)
	return p


func _shots() -> void:
	_cycle.set_time_hours(10.5)
	await _shot("kb043_icon_hud_emberford", Vector3(0, 1.2, 166), 0.0, true)
	# Caravan + patrol opposite lanes on the main road.
	await _shot("kb043_road_lanes", Vector3(6, 1.2, 108), 0.35, true)
	# Bridge crossing view.
	await _shot("kb043_bridge", Vector3(7, 1.2, 66), -0.5, true)
	# Road camp with muted tent.
	await _shot("kb043_road_camp_tent", Vector3(6, 1.2, 112), 2.6, true)
	# Cursed Graveyard dusk.
	_cycle.set_time_hours(14.6)
	await _shot("kb043_graveyard", Vector3(-1700, 1.2, 1336), 0.0, true)
	# Westwatch hero statue + campfire.
	_cycle.set_time_hours(14.6)
	await _shot("kb043_westwatch_hero", Vector3(-880, 1.2, 696), 2.2, true)
	# Ashen cathedral.
	await _shot("kb043_cathedral", Vector3(646, 1.2, -1126), 2.5, true)
	# Ravine causeway start: river left, hellfire right, gate ahead.
	_cycle.set_time_hours(9.2)
	await _shot("kb043_ravine_start", Vector3(1548, 1.2, -1498),
		-0.785, true)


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
	_player.set("_pitch_target", pitch)
	_player.set("_cam_pitch", 0.16 - pitch)
	_player.set("_cam_pitch_target", 0.16 - pitch)


func _shot(shot_name: String, pos: Vector3, yaw: float, tpp: bool) -> void:
	_place(pos, yaw, 0.04, tpp)
	await _save(shot_name)


func _save(shot_name: String) -> void:
	for i in 90:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(_shots_dir + "/" + shot_name + ".png")
	print("capture: ", shot_name)
