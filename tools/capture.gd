extends SceneTree
## Dev-only screenshot capture under xvfb:
##   xvfb-run godot --path . --resolution 1280x720 --script res://tools/capture.gd
## Saves PNGs to user://shots/ (printed at the end).

var _main: Node
var _player: Node
var _cycle: Node
var _hud: Node


func _initialize() -> void:
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await process_frame
	await physics_frame
	_player = get_first_node_in_group("player")
	_cycle = get_first_node_in_group("day_night")
	_hud = _main.get_node("HUD")
	DirAccess.make_dir_recursive_absolute("user://shots")
	var gs: Node = root.get_node("GameState")
	gs.set_player_name("Kael")
	_cycle.set_time_hours(10.0)

	_place(Vector3(0, 1.2, 166), 0.0, 0.04, false)
	_main.show_title_for_capture()
	await _save("01_title")
	var title: Node = _main.get_node("TitleScreen")
	title._show_name_entry()
	title.set_name_text("Kael")
	await _save("02_name_entry")
	title.hide_title()
	var intro: Node = _main.get_node("IntroSequence")
	intro.play(_player.get_node("XROrigin3D/XRCamera3D"))
	for i in 20:
		await process_frame
	await _save("03_intro")
	intro.skip_intro()
	gs.controls_locked = false
	_hud.visible = true
	_main._touch_layer.visible = false

	await _shot("04_emberford_spawn", Vector3(0, 1.2, 164), 0.0, 0.03, false)
	await _shot("05_emberford_plaza", Vector3(7, 1.2, 158), deg_to_rad(28), 0.02, false)
	await _shot("06_tpp_knight", Vector3(0, 1.2, 156), deg_to_rad(15), 0.0, true)
	_place(Vector3(0, 1.2, 150), 0.0, 0.0, false)
	var combat: Node = _player.get_node("XROrigin3D/XRCamera3D/Combat")
	combat.combo_index = 0
	for i in 8:
		combat._swing_total = 10.0
		combat._swing_timer = 5.5
		await process_frame
	await _save("07_fpp_mid_slash")
	combat._swing_timer = 0.0
	await _shot("08_north_road", Vector3(0, 1.2, 126), 0.0, 0.03, false)
	await _shot("09_willowmere", Vector3(-14, 1.2, 84), deg_to_rad(78), 0.03, false)
	await _shot("10_river_bridge", Vector3(0, 1.2, 68), 0.0, 0.02, false)
	await _shot("11_capital_gates", Vector3(0, 1.2, 40), 0.0, 0.06, false)
	await _shot("12_throne_hall", Vector3(-22.5, 1.2, 0), deg_to_rad(90), 0.05, false)
	await _shot("13_fortress", Vector3(0, 1.2, -76), 0.0, 0.05, false)

	_place(Vector3(0, 1.2, 156), 0.0, 0.0, false)
	var settings_menu: Node = _hud.get_node("SettingsMenu")
	settings_menu.open()
	await _save("14_settings")
	settings_menu.close()
	var shop_menu: Node = _hud.get_node("ShopMenu")
	root.get_node("QuestManager").gold = 420
	shop_menu.open("blacksmith", "Borin the Blacksmith")
	await _save("15_blacksmith_shop")
	shop_menu.close()
	var adventure_menu: Node = _hud.get_node("AdventureMenu")
	adventure_menu.open()
	await _save("16_bag_powers_travel")
	adventure_menu.close()
	paused = false

	# Open-world zones.
	await _shot("17_mushroom_forest", Vector3(38, 1.2, 96), deg_to_rad(-72), 0.04, false)
	await _shot("18_stonepeak", Vector3(-44, 1.2, 20), deg_to_rad(84), 0.04, false)
	await _shot("19_dungeon", Vector3(29, 1.2, -92), deg_to_rad(-88), 0.02, false)
	await _shot("20_village_gate", Vector3(0, 1.2, 118), 0.0, 0.04, false)
	var world_map: Node = _hud.get_node("WorldMap")
	world_map.open()
	await _save("21_world_map")
	world_map.close()
	paused = false
	# Combat feedback: goblin hit with HP bar + damage number + loot.
	_place(Vector3(13.5, 1.2, 124), deg_to_rad(-40), 0.0, false)
	var goblin: Node = null
	for e in get_nodes_in_group("enemies"):
		if String(e.get("enemy_type")) == "goblin":
			goblin = e
			break
	if goblin != null:
		goblin.global_position = Vector3(16, 0.2, 121)
		goblin.take_damage(18.0, 0.0, true)
		load("res://scripts/world/loot_drop.gd").spawn(_main,
			Vector3(15, 0.4, 122.5), "copper", 18, "", "Copper Coins")
	await _save("22_combat_loot")
	for entry in [["23_day", 11.0], ["24_sunset", 18.7], ["25_night_demon_moon", 22.5]]:
		_cycle.set_time_hours(entry[1])
		await _shot(entry[0], Vector3(6, 1.2, 160), deg_to_rad(24), 0.04, false)
	_cycle.set_time_hours(10.0)
	print("capture: saved to ", ProjectSettings.globalize_path("user://shots"))
	quit()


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


func _shot(shot_name: String, pos: Vector3, yaw: float, pitch: float,
		tpp: bool) -> void:
	_place(pos, yaw, pitch, tpp)
	await _save(shot_name)


func _save(shot_name: String) -> void:
	for i in 8:
		await process_frame
		await physics_frame
	var image := root.get_texture().get_image()
	image.save_png("user://shots/%s.png" % shot_name)
	print("capture: ", shot_name)
