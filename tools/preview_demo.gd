extends SceneTree
## Scripted v0.3 preview tour for Godot Movie Maker:
##   xvfb-run godot --path . --resolution 1280x720 --fixed-fps 30 \
##     --write-movie preview.avi --script res://tools/preview_demo.gd
## ~48 seconds: title, name entry, intro, Emberford spawn/walk,
## TPP knight, FPP forward swings vs a road goblin, Willowmere,
## river bridge, capital gates, throne hall, night moon.

var _main: Node
var _player: Node
var _cycle: Node
var _hud: Node
var _frame: int = 0
const FPS: float = 15.0


func _initialize() -> void:
	# Software rendering for the preview: low quality keeps it feasible.
	root.get_node("Settings").set_value("quality", 0)
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await process_frame
	await physics_frame
	_player = get_first_node_in_group("player")
	_cycle = get_first_node_in_group("day_night")
	_hud = _main.get_node("HUD")
	var gs: Node = root.get_node("GameState")
	gs.set_player_name("Kael")
	_cycle.set_time_hours(10.0)
	_main._touch_layer.visible = false

	# 0-4s title, 4-7s name entry.
	_place(Vector3(0, 1.2, 166), 0.0, 0.04, false)
	_main.show_title_for_capture()
	await _wait(3.0)
	var title: Node = _main.get_node("TitleScreen")
	title._show_name_entry()
	title.set_name_text("Kael")
	await _wait(2.0)
	title.hide_title()

	# 7-12s intro cinematic.
	var intro: Node = _main.get_node("IntroSequence")
	intro.play(_player.get_node("XROrigin3D/XRCamera3D"))
	await _wait(4.0)
	intro.skip_intro()
	gs.controls_locked = false
	_hud.visible = true
	_main._touch_layer.visible = false

	# 12-20s FPP walk into Emberford plaza.
	await _walk(Vector3(0, 1.2, 165), Vector3(1.5, 1.2, 149), 0.0, 6.0)
	# 20-25s TPP knight stroll + swing.
	_place(Vector3(0, 1.2, 156), 0.0, 0.0, true)
	await _walk(Vector3(0, 1.2, 156), Vector3(0, 1.2, 147), 0.0, 2.6, true)
	_attack()
	await _wait(1.4)
	# 25-31s FPP forward combo vs road goblin camp.
	_place(Vector3(13.2, 1.2, 124.5), deg_to_rad(-38), 0.0, false)
	await _wait(0.5)
	for i in 3:
		_attack()
		await _wait(0.95)
	await _wait(0.8)
	# 31-35s Willowmere + bridge.
	await _walk(Vector3(-14, 1.2, 84), Vector3(-23, 1.2, 82),
		deg_to_rad(82), 1.8)
	await _walk(Vector3(0, 1.2, 68), Vector3(0, 1.6, 57), 0.0, 1.8)
	# 35-40s capital gates + throne hall.
	await _walk(Vector3(0, 1.2, 42), Vector3(0, 1.2, 30), 0.0, 2.0)
	_place(Vector3(-21.5, 1.2, 0), deg_to_rad(90), 0.04, false)
	await _walk(Vector3(-21.5, 1.2, 0), Vector3(-34, 1.2, 0),
		deg_to_rad(90), 2.2)
	# 40-46s night in Emberford, moon over the village.
	_cycle.set_time_hours(22.4)
	_place(Vector3(5, 1.2, 162), deg_to_rad(18), 0.42, false)
	await _wait(4.0)
	# 46-48s dawn village closer.
	_cycle.set_time_hours(8.5)
	_place(Vector3(0, 1.2, 164), 0.0, 0.03, true)
	await _wait(1.5)
	print("preview demo done, frames=", _frame)
	quit()


func _wait(seconds: float) -> void:
	var frames := int(seconds * FPS)
	for i in frames:
		_frame += 1
		await process_frame


func _walk(from_pos: Vector3, to_pos: Vector3, yaw: float,
		seconds: float, tpp: bool = false) -> void:
	_place(from_pos, yaw, 0.02, tpp)
	var frames := int(seconds * FPS)
	for i in frames:
		var t := float(i) / float(maxi(frames - 1, 1))
		var eased := t * t * (3.0 - 2.0 * t)
		_player.global_position = from_pos.lerp(to_pos, eased)
		_player.velocity = (to_pos - from_pos) / seconds
		_frame += 1
		await process_frame
	_player.velocity = Vector3.ZERO


func _attack() -> void:
	var combat: Node = _player.get_node("XROrigin3D/XRCamera3D/Combat")
	combat.stamina = combat.max_stamina
	combat.set_blocking(false)
	combat.try_attack()


func _place(pos: Vector3, yaw: float, pitch: float, tpp: bool) -> void:
	_player.set_camera_mode(1 if tpp else 0)
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation.y = yaw
	_player._yaw_target = yaw
	_player._pitch = pitch
	_player._pitch_target = pitch
	_player.camera.rotation.x = pitch
	if tpp:
		_player._cam_yaw = yaw + deg_to_rad(168)
		_player._cam_yaw_target = _player._cam_yaw
		_player._cam_pitch = 0.3
		_player._cam_pitch_target = 0.3
		_player._model_yaw = yaw
		_player._cam_pos_smooth = Vector3.ZERO
