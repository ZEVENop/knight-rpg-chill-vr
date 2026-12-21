extends SceneTree
## Dev-only locomotion QA capture under xvfb:
##   xvfb-run godot --path . --resolution 1280x720 \
##     --script res://tools/capture_locomotion.gd
## Drives the real player/NPC/horse with input actions and saves
## mid-stride shots to ~/workspace/game/knight-rpg/shots/v031_*.png

const OUT_DIR := "/home/hatch/workspace/game/knight-rpg/shots"

var _main: Node
var _player: Node
var _free_cam: Camera3D


func _initialize() -> void:
	_run()


func _run() -> void:
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await process_frame
	await physics_frame
	_player = get_first_node_in_group("player")
	var gs: Node = root.get_node("GameState")
	gs.player_name = "Kael"
	gs.session_started = true
	gs.controls_locked = false
	var cycle: Node = get_first_node_in_group("day_night")
	cycle.set_time_hours(10.0)
	var title: Node = _main.get_node_or_null("TitleScreen")
	if title != null and title.has_method("hide_title"):
		title.hide_title()
	var intro: Node = _main.get_node_or_null("IntroSequence")
	if intro != null and intro.has_method("skip_intro"):
		intro.skip_intro()
	gs.controls_locked = false
	var hud: Node = _main.get_node_or_null("HUD")
	if hud != null:
		hud.visible = false
	if _main.get("_touch_layer") != null:
		_main._touch_layer.visible = false
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_free_cam = Camera3D.new()
	_free_cam.far = 300.0
	root.add_child(_free_cam)

	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
	if only == "" or only == "tpp":
		await _tpp_walk_run()
	if only == "" or only == "fpp":
		await _fpp_shots()
	if only == "" or only == "npc":
		await _npc_shot()
	if only == "" or only == "enemy":
		await _enemy_shot()
	if only == "" or only == "horse":
		await _horse_shots()
	print("capture_locomotion done")
	quit()


func _place_player(pos: Vector3, yaw: float, tpp: bool) -> void:
	_player.set_camera_mode(1 if tpp else 0)
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation.y = yaw
	_player._yaw_target = yaw
	_player._pitch = 0.0
	_player._pitch_target = 0.0
	_player._cam_yaw = yaw
	_player._cam_yaw_target = yaw
	_player._cam_pitch = 0.16
	_player._cam_pitch_target = 0.16
	_player._model_yaw = yaw
	_player._cam_pos_smooth = Vector3.ZERO


func _tpp_walk_run() -> void:
	_place_player(Vector3(-4, 1.2, 118), 0.0, true)
	# Slight orbit offset so the stride reads in 3/4 view.
	_player._cam_yaw = -0.85
	_player._cam_yaw_target = -0.85
	for i in 20:
		await physics_frame
	Input.action_press("move_forward")
	await _wait_speed(3.2, 240)
	await _wait_phase(_player._loco, 0.5, 0.58, 120)
	await _save("v031_tpp_walk")
	Input.action_press("sprint")
	await _wait_speed(6.2, 300)
	await _wait_phase(_player._loco, 0.5, 0.58, 120)
	await _save("v031_tpp_run")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	for i in 30:
		await physics_frame


func _fpp_shots() -> void:
	_place_player(Vector3(0, 1.2, 126), 0.0, false)
	for i in 20:
		await physics_frame
	await _save("v031_fpp_idle")
	Input.action_press("move_forward")
	await _wait_speed(3.2, 240)
	await _wait_phase(_player._loco, 0.15, 0.3, 120)
	await _save("v031_fpp")
	Input.action_release("move_forward")
	for i in 20:
		await physics_frame
	# Block raise.
	Input.action_press("block")
	for i in 40:
		await physics_frame
	await _save("v031_fpp_block")
	Input.action_release("block")


func _npc_shot() -> void:
	var npc: Node = _main.find_child("VillagerMarta", true, false)
	if npc == null:
		print("capture: VillagerMarta not found")
		return
	npc.global_position = Vector3(2, 0.2, 142)
	npc.velocity = Vector3.ZERO
	npc.patrol_points = PackedVector3Array(
		[Vector3(2, 0.2, 142), Vector3(2, 0.2, 118)])
	npc._patrol_index = 1
	npc._patrol_wait = 0.0
	_place_player(Vector3(14, 1.2, 150), 0.0, false)
	for i in 90:
		await physics_frame
	if npc._loco != null:
		await _wait_phase(npc._loco, 0.1, 0.22, 180)
	_free_cam.global_position = npc.global_position + Vector3(4.4, 1.7, 0.6)
	_free_cam.look_at(npc.global_position + Vector3(0, 1.0, 0), Vector3.UP)
	_free_cam.current = true
	await _save("v031_npc_walk")
	_player.camera.make_current()


func _enemy_shot() -> void:
	var goblin: Node = null
	for e in get_nodes_in_group("enemies"):
		if String(e.get("enemy_type")) == "goblin":
			goblin = e
			break
	if goblin == null:
		return
	goblin.global_position = Vector3(20, 0.2, 116)
	goblin.velocity = Vector3.ZERO
	goblin.state = goblin.State.CHASE
	goblin.provoked = true
	_place_player(Vector3(20, 1.2, 106), PI, false)
	for i in 70:
		await physics_frame
	if goblin._loco != null:
		await _wait_phase(goblin._loco, 0.1, 0.22, 120)
	_free_cam.global_position = goblin.global_position + Vector3(4.6, 1.8, 0.8)
	_free_cam.look_at(goblin.global_position + Vector3(0, 1.0, 0), Vector3.UP)
	_free_cam.current = true
	await _save("v031_enemy_chase")
	_player.camera.make_current()


func _horse_shots() -> void:
	var horse: Node = get_first_node_in_group("horse")
	if horse == null:
		return
	horse.global_position = Vector3(2, 0.2, 146)
	horse.rotation.y = 0.0
	horse.velocity = Vector3.ZERO
	_place_player(Vector3(4, 1.2, 146), 0.0, true)
	for i in 15:
		await physics_frame
	horse.mount(_player)
	_player._cam_yaw = -0.45
	_player._cam_yaw_target = -0.45
	_player._cam_pos_smooth = Vector3.ZERO
	for i in 20:
		await physics_frame
	Input.action_press("move_forward")
	for i in 100:
		await physics_frame
	await _save("v031_horse_trot")
	Input.action_press("sprint")
	for i in 150:
		await physics_frame
	await _save("v031_horse_gallop")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	horse.force_dismount()


func _wait_speed(target: float, max_frames: int) -> void:
	for i in max_frames:
		await physics_frame
		if Vector2(_player.velocity.x, _player.velocity.z).length() >= target:
			return


func _wait_phase(loco: Variant, lo: float, hi: float, max_frames: int) -> void:
	for i in max_frames:
		await physics_frame
		if loco.phase >= lo and loco.phase <= hi:
			return


func _save(shot_name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("%s/%s.png" % [OUT_DIR, shot_name])
	print("capture: ", shot_name)
