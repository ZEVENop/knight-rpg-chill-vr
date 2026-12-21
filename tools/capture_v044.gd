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
	_dir = ProjectSettings.globalize_path("res://") + "../shots044"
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
		await _seq(18)
		manager.try_class_ability()
		await _seq(22)
	# Hold-to-aim elf + mage (crosshair + ground ring).
	for cls_id in ["elf", "mage"]:
		manager.apply_class(cls_id, true)
		manager.reset_cooldowns()
		_place(Vector3(0, 1.2, 164), 0.0, 0.05, false)
		await _seq(8)
		var press := InputEventAction.new()
		press.action = "attack"
		press.pressed = true
		manager._input(press)
		await _seq(16)
		var release := InputEventAction.new()
		release.action = "attack"
		release.pressed = false
		manager._input(release)
		await _seq(12)
	# Witch coven: citadel courtyard + spire flyers.
	manager.apply_class("knight", true)
	_cycle.set_time_hours(17.8)
	_place(Vector3(1668, 27.2, -1602), -0.785, 0.28, true)
	await _seq(30)
	_place(Vector3(1692, 27.2, -1614), -0.6, 0.1, true)
	await _seq(24)
	print("CAPTURE044_DONE frames=", _frame)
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
