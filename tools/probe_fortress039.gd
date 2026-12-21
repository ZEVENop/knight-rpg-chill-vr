extends SceneTree
## v0.3.9 probe: Dark Fortress 3-level castle walk-through.
## Instantiates main, then drives the player capsule with
## velocity + move_and_slide (sprint speed) through
## doorway -> Stairs1 -> gallery -> Stairs2 -> throne hall,
## first in Chill (boss must stay peaceful), then in Mission
## (boss must aggro only on floor 3). Asserts floor Y levels,
## boss dais position, guard counts per floor, old Keep removal,
## trigger volume and backdrop relocation.
## Run: godot --headless --path . --script res://tools/probe_fortress039.gd

var _passed := 0
var _failed := 0
var _player: CharacterBody3D
var _vy := 0.0


func _check(check_name: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("PASS: ", check_name, " ", detail)
	else:
		_failed += 1
		printerr("FAIL: ", check_name, " ", detail)


func _initialize() -> void:
	_run()


func _run() -> void:
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	for i in 12:
		await physics_frame
	var gs: Node = root.get_node("GameState")
	gs.session_started = true
	gs.controls_locked = false
	gs.set_flag("princess_rescued", true)
	gs.set_flag("fortress_unlocked", true)
	for i in 4:
		await physics_frame

	var fortress: Node = main_scene.get_node_or_null("DarkFortress")
	_check("old Keep removed", fortress.get_node_or_null("Keep") == null
		and fortress.get_node_or_null("KeepBody") == null)
	_check("DarkKeep built", fortress.get_node_or_null("DarkKeep") != null)
	var boss := get_first_node_in_group("boss") as CharacterBody3D
	_check("boss on dais", boss != null
		and absf(boss.global_position.x) < 0.1
		and boss.global_position.y > 10.45
		and boss.global_position.y < 10.7
		and absf(boss.global_position.z + 125.7) < 0.1,
		str(boss.global_position if boss != null else Vector3.ZERO))
	_check("boss not active at start", not bool(boss.get("is_active")))
	var trigger := fortress.get_node_or_null("BossArenaTrigger") as Area3D
	var tshape := trigger.get_child(0) as CollisionShape3D
	var tsize: Vector3 = (tshape.shape as BoxShape3D).size
	_check("trigger floor3 only", trigger.position.y - tsize.y * 0.5 > 9.0,
		"pos=%s size=%s" % [trigger.position, tsize])
	# Backdrop masses relocated behind the keep.
	var vista_keep: Node3D = main_scene.find_child("Keep", true, false)
	_check("vista keep behind playable keep",
		vista_keep != null and vista_keep.global_position.z < -135.0,
		str(vista_keep.global_position if vista_keep != null else Vector3.ZERO))
	var citadel: Node3D = main_scene.find_child("CitadelSpires", true, false)
	_check("citadel spires shifted north",
		citadel != null and citadel.position.z <= -18.0,
		str(citadel.position if citadel != null else Vector3.ZERO))
	# Guards per floor.
	var f1 := 0
	var f2 := 0
	for enemy in get_nodes_in_group("enemies"):
		if enemy.has_meta("fortress_floor"):
			if int(enemy.get_meta("fortress_floor")) == 1:
				f1 += 1
				_check("floor1 guard Y0", enemy.global_position.y < 0.6,
					"%s %s" % [enemy.name, enemy.global_position])
			else:
				f2 += 1
				_check("gallery guard Y5",
					enemy.global_position.y > 4.6
					and enemy.global_position.y < 5.6,
					"%s %s" % [enemy.name, enemy.global_position])
			# Park guards for the walk test (counted + placed above;
			# combat blocking is gameplay, not geometry).
			enemy.set_physics_process(false)
			enemy.collision_layer = 0
	_check("guards floor1=3 gallery=3", f1 == 3 and f2 == 3,
		"f1=%d f2=%d" % [f1, f2])

	_player = get_first_node_in_group("player") as CharacterBody3D
	_player.set_physics_process(false)

	# --- Chill run: full route, boss must stay peaceful. ---
	gs.set_mode(1) # CHILL
	await _walk_route("chill")
	_check("chill: boss peaceful on floor3",
		not bool(boss.get("is_active")) and gs.is_chill())
	# Dais walk-up beside the boss.
	await _walk_to(Vector3(2.6, 0, -126.6), 4.0)
	_check("dais top Y10.55", absf(_player.global_position.y - 10.55) < 0.35,
		str(_player.global_position))

	# --- Mission run: re-enter floor 3, boss must aggro there. ---
	_teleport(Vector3(-9.6, 5.1, -124.0)) # back on the gallery
	for i in 3:
		await physics_frame
	boss.take_damage(1.0)
	_check("damage from gallery does not wake boss",
		not bool(boss.get("is_active")))
	boss.set("hp", boss.get("max_hp"))
	gs.set_mode(0) # MISSION
	await _walk_to(Vector3(-9.6, 0, -111.2), 5.5) # Stairs2 up
	await _walk_to(Vector3(0, 0, -111.2), 5.5)
	for i in 6:
		await physics_frame
	print("DEBUG connections=", trigger.body_entered.get_connections().size(),
		" player_in_overlap=", _player in trigger.get_overlapping_bodies())
	print("DEBUG chill=", gs.is_chill(),
		" unlocked=", gs.get_flag("fortress_unlocked"),
		" rescued=", gs.get_flag("princess_rescued"),
		" overlap=", trigger.get_overlapping_bodies().size(),
		" player_layer=", _player.collision_layer,
		" trigger_mask=", trigger.collision_mask,
		" monitoring=", trigger.monitoring)
	_check("mission: boss aggros on floor3", bool(boss.get("is_active")),
		"player=%s" % _player.global_position)
	# Boss chases south across the throne hall once aggroed;
	# assert he stays on floor 3 (never falls to gallery/hall).
	_check("boss chasing on floor3 (not fallen)",
		boss.global_position.y > 9.5,
		str(boss.global_position))

	print("PROBE RESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _teleport(pos: Vector3) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_vy = 0.0


## Full route from the courtyard. Asserts Y at each floor.
func _walk_route(tag: String) -> void:
	_teleport(Vector3(0, 0.1, -103.5)) # courtyard
	for i in 3:
		await physics_frame
	await _walk_to(Vector3(0, 0, -110.6), 6.8) # sprint through doorway
	_check(tag + ": doorway -> entry hall Y0",
		absf(_player.global_position.y) < 0.45
		and _player.global_position.z < -110.0,
		str(_player.global_position))
	await _walk_to(Vector3(9.6, 0, -111.1), 6.8) # east corridor
	await _walk_to(Vector3(9.6, 0, -122.4), 6.8) # Stairs1 up (sprint)
	_check(tag + ": stairs1 -> gallery Y5",
		absf(_player.global_position.y - 5.0) < 0.45,
		str(_player.global_position))
	var boss := get_first_node_in_group("boss")
	_check(tag + ": boss inactive on gallery",
		not bool(boss.get("is_active")))
	await _walk_to(Vector3(-9.6, 0, -123.4), 5.5) # gallery west
	_check(tag + ": gallery west end Y5",
		absf(_player.global_position.y - 5.0) < 0.45,
		str(_player.global_position))
	await _walk_to(Vector3(-9.6, 0, -111.2), 6.8) # Stairs2 up (sprint)
	_check(tag + ": stairs2 -> floor3 Y10",
		absf(_player.global_position.y - 10.0) < 0.45,
		str(_player.global_position))
	await _walk_to(Vector3(0, 0, -111.2), 5.5)
	await _walk_to(Vector3(0, 0, -122.6), 5.5) # throne hall north
	_check(tag + ": throne hall Y10",
		absf(_player.global_position.y - 10.0) < 0.45,
		str(_player.global_position))


## Drive the capsule toward target (XZ) at speed until close.
func _walk_to(target: Vector3, speed: float) -> void:
	var frames := 0
	var max_frames := 420
	while frames < max_frames:
		await physics_frame
		frames += 1
		var pos := _player.global_position
		var to := Vector3(target.x - pos.x, 0, target.z - pos.z)
		if to.length() < 0.35:
			break
		if _player.is_on_floor():
			_vy = -1.0
		else:
			_vy -= 18.0 / 60.0
		_player.velocity = to.normalized() * speed + Vector3(0, _vy, 0)
		_player.move_and_slide()
	_player.velocity = Vector3.ZERO
	if frames >= max_frames:
		_check("walk_to %s" % target, false,
			"stuck at %s" % _player.global_position)
