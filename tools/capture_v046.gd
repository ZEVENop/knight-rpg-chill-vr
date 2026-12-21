extends SceneTree
## v0.4.4 QA capture: GLB heroes (4 classes TPP), ultimates,
## hold-to-aim, witch coven at citadel. Sequence frames -> video.

var _dir: String
var _player: Node
var _main: Node
var _cycle: Node
var _frame: int = 0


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
	_dir = ProjectSettings.globalize_path("res://") + "../shots046"
	DirAccess.make_dir_recursive_absolute(_dir)
	_main._touch_layer.visible = true
	var tc: Node = _main.get_node_or_null("TouchLayer/TouchControls")
	if tc != null and tc.has_method("set_force_visible"):
		tc.set_force_visible(true)
	var title: Node = _main.get_node_or_null("TitleScreen")
	if title != null and title.has_method("hide_title"):
		title.hide_title()
	_main._begin_gameplay()
	_main._touch_layer.visible = true
	if tc != null and tc.has_method("set_force_visible"):
		tc.set_force_visible(true)
	paused = false
	_cycle.set_time_hours(10.5)
	var manager: Node = _main.get_node("ClassManager")
	# Each hero TPP + ultimate.
	for cls_id in ["knight", "mage", "elf", "dwarf"]:
		manager.apply_class(cls_id, true)
		manager.reset_cooldowns()
		manager.mana = manager.max_mana()
		_place(Vector3(0, 1.2, 164), 0.0, 0.02, true)
		await _seq(10)
		# Walk then run north (rigged gait, feet moving).
		for step in 14:
			_player.global_position.z -= 0.55
			_player.velocity = Vector3(0, 0, -3.4)
			await _seq(1)
		for step in 10:
			_player.global_position.z -= 0.9
			_player.velocity = Vector3(0, 0, -6.4)
			await _seq(1)
		_player.velocity = Vector3.ZERO
		await _seq(6)
		# Melee swing (sword visibly slices) then POW ultimate.
		var combat: Node = _player.get_node_or_null(
			"XROrigin3D/XRCamera3D/Combat")
		if combat != null and combat.has_method("try_attack"):
			combat.try_attack()
		await _seq(16)
		manager.try_class_ability()
		await _seq(26)
	print("CAPTURE046_DONE frames=", _frame)
	quit(0)


func _seq(count: int) -> void:
	for i in count:
		for j in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(
			_dir + "/seq_%04d.png" % _frame)
		_frame += 1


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
