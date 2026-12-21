extends SceneTree
## Scripted KNIGHTBOUND preview tour for Godot Movie Maker:
##   xvfb-run godot --path . --resolution 1280x720 --fixed-fps 15 \
##     --write-movie preview.avi --script res://tools/preview_v040.gd
## ~55s: title, character select, TPP walk/run, FPP swing,
## sheathe/draw, horse ride, mushroom forest, goblin combat+loot,
## tavern, campfire sit 360, crew, sunset -> Demon Moon night.

var _main: Node
var _player: Node
var _cycle: Node
var _hud: Node
var _frame: int = 0
const FPS: float = 15.0


func _initialize() -> void:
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
	_main._touch_layer.visible = true
	var tc: Node = _main.get_node_or_null("TouchLayer/TouchControls")
	if tc != null and tc.has_method("set_force_visible"):
		tc.set_force_visible(true)
	# Clean slate: no crew until the crew segment recruits them.
	var party0: Node = get_first_node_in_group("party_manager")
	if party0 != null:
		for id in ["alden", "sylvaris", "elowen", "borin"]:
			party0.dismiss(id)
	_place(Vector3(0, 1.2, 166), 0.0, 0.04, false)

	# 0-3s title (light backdrop, responsive).
	_main.show_title_for_capture()
	await _wait(3.0)
	# 3-6s character select, cycle classes.
	var title: Node = _main.get_node("TitleScreen")
	title._show_name_entry()
	title.set_name_text("Kael")
	title._begin_journey()
	await _wait(1.2)
	var cs: Node = title.character_select()
	cs.cycle(1)
	await _wait(1.0)
	cs.cycle(1)
	await _wait(1.0)
	cs.select_class("knight")
	title._on_class_confirmed("knight")
	await _wait(2.5) # intro cinematic glimpse
	var intro: Node = _main.get_node("IntroSequence")
	intro.skip_intro()
	_main._begin_gameplay()
	_main._touch_layer.visible = true
	_cycle.set_time_hours(10.0)

	# 6-12s TPP walk then run through Emberford (real velocity).
	_place(Vector3(0, 1.2, 164), 0.0, 0.0, true)
	await _drive(Vector3(0, 0, -1), 4.2, 3.0)
	await _drive(Vector3(0.25, 0, -1).normalized(), 7.0, 3.0)
	_stop()
	# 12-16s FPP walk + sword swings.
	var horse0: Node = get_first_node_in_group("horse")
	if horse0 != null:
		horse0.global_position = Vector3(20, 0.4, 170) # park horse out of FPP frame
	_place(Vector3(0, 1.2, 150), 0.0, 0.02, false)
	await _drive(Vector3(0, 0, -1), 4.2, 1.6)
	_stop()
	_attack()
	await _wait(1.0)
	_attack()
	await _wait(1.2)
	# 16-20s sheathe (TPP, hands free) then draw with shing.
	var sheathe: Node = get_first_node_in_group("sheathe_controller")
	_place(Vector3(0, 1.2, 152), 0.0, 0.0, true)
	if sheathe != null:
		sheathe.set_auto_sheathe(false)
		sheathe.set_sheathed(true)
	await _drive(Vector3(0, 0, -1), 4.2, 2.2)
	_stop()
	if sheathe != null:
		sheathe.set_sheathed(false)
	await _wait(1.2)
	# 20-25s horseback ride out of the gate.
	var horse: Node = get_first_node_in_group("horse")
	if horse != null:
		_place(Vector3(4, 1.2, 146), 0.0, 0.0, true)
		horse.global_position = Vector3(4, 0.4, 144)
		horse.mount(_player)
		await _wait(0.6)
		await _drive(Vector3(0, 0, -1), 8.0, 2.2)
		_stop()
		horse.force_dismount()
		await _wait(0.6)
	# 25-29s glowing mushroom forest outside the safe gate.
	_cycle.set_time_hours(17.6) # muted dusk, no pink wash
	_place(Vector3(46, 1.2, 112), deg_to_rad(-55), 0.05, true)
	await _drive(Vector3(0.8, 0, -0.6).normalized(), 4.2, 2.6)
	_stop()
	await _wait(0.8)
	# 29-35s forest goblin combat: HP drop, hit flash, loot.
	_cycle.set_time_hours(20.2)
	var goblin: Node = null
	for e in get_nodes_in_group("enemies"):
		if String(e.get("enemy_type")) == "goblin" and e.hp > 30.0:
			goblin = e
			break
	if goblin != null:
		goblin.global_position = Vector3(16, 0.3, 122)
		goblin.provoked = true
		_place(Vector3(16, 1.2, 126.5), 0.0, 0.0, false)
		await _wait(0.8)
		for i in 4:
			_attack()
			await _wait(1.05)
		await _wait(1.0)
	# 35-38s tavern interior with patrons.
	_cycle.set_time_hours(21.0)
	_place(Vector3(-10.1, -44.85, 159.3), 1.12, -0.07, false)
	await _wait(2.6)
	# 38-43s campfire sit + 360 orbit under the moon.
	_cycle.set_time_hours(22.3)
	var rest: Node = get_first_node_in_group("rest_controller")
	var fire: Node = null
	var best := 1e9
	for f in get_nodes_in_group("campfires"):
		var d: float = (f as Node3D).global_position.distance_to(
			Vector3(5, 0, 154))
		if d < best:
			best = d
			fire = f
	if fire != null:
		var fp: Vector3 = (fire as Node3D).global_position
		_place(Vector3(5, 0.2, 157.6), 0.0, 0.0, true)
		if rest != null:
			rest.sit_at_campfire(fire, _player)
	await _wait(4.2)
	if rest != null:
		rest.stand_up()
	await _wait(0.6)
	# 43-47s crew following in the village.
	_cycle.set_time_hours(10.5)
	var party: Node = get_first_node_in_group("party_manager")
	var pm: Node = root.get_node("ProgressManager")
	pm.level = 8
	if party != null:
		for id in ["alden", "sylvaris", "elowen"]:
			party.recruit(id)
	_place(Vector3(0, 1.2, 158), 0.0, 0.0, true)
	await _drive(Vector3(0, 0, -1), 4.2, 3.2)
	_stop()
	await _wait(0.6)
	# Hill climb on foot (low hill east of Emberford), no jump.
	_cycle.set_time_hours(10.0)
	_place(Vector3(38, 1.2, 140), 0.0, 0.0, true)
	await _drive(Vector3(0, 0, -1), 4.2, 4.5)
	_stop()
	await _wait(0.8)
	# Settlement street-level pass: foundations visible, no slabs.
	_cycle.set_time_hours(10.5)
	_place(Vector3(-27, 1.2, 95), 0.0, 0.04, true)
	await _drive(Vector3(0, 0, -1), 4.2, 2.4)
	_stop()
	_place(Vector3(-45, 1.2, 18), PI * 0.5, 0.04, true)
	await _wait(1.8)
	_place(Vector3(0, 1.2, 21), 0.0, 0.04, true)
	await _drive(Vector3(0, 0, -1), 4.2, 2.4)
	_stop()
	# Castle approach: cliff road -> stairs -> torchlit arch -> vista.
	_cycle.set_time_hours(20.3)
	_place(Vector3(-28, 1.2, -80), deg_to_rad(18), 0.02, false)
	await _drive(Vector3(-0.2, 0, -1).normalized(), 5.5, 2.6)
	_place(Vector3(-30.5, 1.2, -98), 0.0, 0.05, false)
	await _drive(Vector3(0, 0, -1), 3.6, 2.0)
	_stop()
	await _wait(1.6)
	# Kingdom map (supplied parchment) + fast-travel pins.
	var wm: Node = _hud.get_node_or_null("WorldMap")
	if wm != null:
		wm.open()
		await _wait(2.6)
		wm.close()
		await _wait(0.5)
	# Night road north, then night village street: animated Demon Moon eyes->grin->close, bats.
	_cycle.set_time_hours(22.6)
	_place(Vector3(0, 1.2, 161), 0.0, 0.10, true)
	await _drive(Vector3(0, 0, -1), 3.4, 3.0)
	_stop()
	await _wait(0.8)
	# FPP/VR-style walk looking up at the Demon Full Moon framed
	# over Emberford rooftops: eyes open -> grin/laugh -> close,
	# while walking north through the street.
	_place(Vector3(1.5, 1.2, 162), deg_to_rad(4), 0.42, false)
	if _cycle.has_method("set_moon_phase"):
		_cycle.set_moon_phase(0.15, 1)
		await _drive(Vector3(0, 0, -1), 2.6, 1.8)
		_cycle.set_moon_phase(0.50, 1)
		await _drive(Vector3(0, 0, -1), 2.6, 1.8)
		_cycle.set_moon_phase(0.70, 1)
		await _drive(Vector3(0, 0, -1), 2.6, 2.0)
		_cycle.set_moon_phase(0.15, 1)
		await _drive(Vector3(0, 0, -1), 2.6, 1.6)
		_stop()
		_cycle.clear_moon_phase_override()
	else:
		await _drive(Vector3(0, 0, -1), 2.6, 3.0)
		_stop()

	# v0.4.0 finale: fortress interior, guild, dragon, settings.
	root.get_node("GameState").set_flag("princess_rescued", true)
	_cycle.set_time_hours(22.6)
	_place(Vector3(0, 1.2, -100), 0.0, 0.02, false)
	await _drive(Vector3(0, 0, -1), 3.6, 2.2)
	_stop()
	await _wait(1.0)
	_place(Vector3(0, 11.2, -115), 0.0, 0.0, false)
	await _drive(Vector3(0, 0, -1), 2.6, 2.0)
	_stop()
	await _wait(1.2)
	_cycle.set_time_hours(10.5)
	_place(Vector3(30, 1.2, 54), 0.0, 0.02, true)
	await _drive(Vector3(0, 0, -1), 3.6, 2.0)
	_stop()
	_place(Vector3(242, 1.2, -40), -PI / 2, 0.02, false)
	await _drive(Vector3(1, 0, 0), 3.6, 2.2)
	_stop()
	await _wait(1.2)
	print("preview v040 done, frames=", _frame)
	quit()


func _wait(seconds: float) -> void:
	var frames := int(seconds * FPS)
	for i in frames:
		_frame += 1
		await process_frame


## Drive with real velocity so locomotion phase/stride is genuine.
func _drive(dir: Vector3, speed: float, seconds: float) -> void:
	var frames := int(seconds * FPS * 2.0) # 30tps physics at 15fps movie
	for i in frames:
		_player.velocity = dir * speed + Vector3(0, -0.5, 0)
		_player.rotation.y = lerp_angle(_player.rotation.y,
			atan2(-dir.x, -dir.z), 0.25)
		_frame += 1
		await physics_frame


func _stop() -> void:
	_player.velocity = Vector3.ZERO


func _attack() -> void:
	var sheathe: Node = get_first_node_in_group("sheathe_controller")
	if sheathe != null and sheathe.is_sheathed:
		sheathe.set_sheathed(false, true)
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
