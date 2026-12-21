extends SceneTree
## Dev-only screenshot capture under xvfb:
##   xvfb-run godot --path . --resolution 1280x720 --script res://tools/capture.gd
## Saves PNGs to user://shots/ (printed at the end).

var _main: Node
var _player: Node


func _initialize() -> void:
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await process_frame
	await physics_frame
	_player = get_first_node_in_group("player")
	DirAccess.make_dir_recursive_absolute("user://shots")
	await _shot("01_spawn_fpp", Vector3(0, 1.2, 18), 0.0, 0.0, false)
	await _shot("02_castle_facade", Vector3(-6, 1.2, 6), deg_to_rad(72), 0.12, false)
	await _shot("03_throne_hall", Vector3(-22.5, 1.2, 0), deg_to_rad(90), 0.05, false)
	await _shot("04_throne_close", Vector3(-38, 1.2, 0), deg_to_rad(90), 0.02, false)
	await _shot("05_tpp_knight", Vector3(0, 1.2, 14), deg_to_rad(20), 0.0, true)
	await _shot("06_meadow_bridge", Vector3(0, 1.2, -26), 0.0, 0.0, false)
	await _shot("07_waterfall", Vector3(22, 1.2, -40), deg_to_rad(-55), 0.08, false)
	await _shot("08_fortress", Vector3(0, 1.2, -76), 0.0, 0.05, false)
	await _shot("09_demon_king", Vector3(8, 1.2, -97), 0.0, 0.05, false)
	await _shot("10_hub_tpp_horse", Vector3(10, 1.2, 16), deg_to_rad(160), 0.0, true)
	print("capture: saved to ", ProjectSettings.globalize_path("user://shots"))
	quit()


func _shot(shot_name: String, pos: Vector3, yaw: float, pitch: float,
		tpp: bool) -> void:
	_player.set_camera_mode(1 if tpp else 0)
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation.y = yaw
	_player._cam_yaw = yaw
	if tpp:
		_player._cam_yaw = yaw + deg_to_rad(165)
		_player._cam_pitch = 0.3
	else:
		_player._pitch = pitch
		_player.camera.rotation.x = pitch
	for i in 6:
		await process_frame
		await physics_frame
	var image := root.get_texture().get_image()
	image.save_png("user://shots/%s.png" % shot_name)
	print("capture: ", shot_name)
