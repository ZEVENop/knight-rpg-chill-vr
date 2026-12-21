extends SceneTree
## v0.3.5 ground audit: raycast surface vs ground_height_at vs
## settled player feet across villages/roads/hills/castle/fires.

func _initialize() -> void:
	_run()

func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await physics_frame
	var gs: Node = root.get_node("GameState")
	gs.session_started = true
	gs.controls_locked = false
	var player: Node3D = get_first_node_in_group("player")
	var space := root.get_world_3d().direct_space_state
	var points := {
		"emberford_plaza": Vector3(0, 0, 150),
		"emberford_street": Vector3(0, 0, 158),
		"emberford_gate": Vector3(0, 0, 138),
		"emberford_west": Vector3(-12, 0, 152),
		"road_north": Vector3(0, 0, 110),
		"willowmere": Vector3(-27, 0, 82),
		"capital_plaza": Vector3(0, 0, 0),
		"capital_road": Vector3(0, 0, 30),
		"mushroom": Vector3(48, 0, 88),
		"stonepeak": Vector3(-64, 0, 18),
		"hill_east": Vector3(38, 0, 120),
		"hill_slope": Vector3(28, 0, 120),
		"forest": Vector3(38, 0, 96),
		"castle_approach": Vector3(-30, 0, -100),
	}
	for fire in get_nodes_in_group("campfires"):
		points["fire_" + fire.name] = (fire as Node3D).global_position \
			+ Vector3(1.95, 0, 0)
	var worst := 0.0
	for label in points:
		var p: Vector3 = points[label]
		var query := PhysicsRayQueryParameters3D.create(
			p + Vector3(0, 30, 0), p + Vector3(0, -5, 0))
		query.exclude = [(player as CollisionObject3D).get_rid()]
		var hit := space.intersect_ray(query)
		var hit_y := -999.0
		var hit_name := "none"
		if not hit.is_empty():
			hit_y = (hit.position as Vector3).y
			hit_name = String((hit.collider as Node).name)
		var expect := OpenWorldBuilder.ground_height_at(p)
		# Settle the player there and measure feet (model origin).
		player.global_position = p + Vector3(0, expect + 1.2, 0)
		player.set("velocity", Vector3.ZERO)
		for i in 45:
			await physics_frame
		var feet := player.global_position.y
		var err := feet - hit_y
		worst = maxf(worst, absf(err))
		print("AUDIT ", label, " hit=", snappedf(hit_y, 0.001),
			"(", hit_name, ") expect=", snappedf(expect, 0.001),
			" feet=", snappedf(feet, 0.001),
			" err=", snappedf(err, 0.001))
	print("AUDIT worst_feet_err=", snappedf(worst, 0.001))
	# NPC feet vs raycast surface.
	var npc_worst := 0.0
	var npc_count := 0
	for npc in get_nodes_in_group("npcs"):
		var np := (npc as Node3D).global_position
		var query := PhysicsRayQueryParameters3D.create(
			np + Vector3(0, 30, 0), np + Vector3(0, -5, 0))
		query.exclude = [(npc as CollisionObject3D).get_rid(),
			(player as CollisionObject3D).get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		npc_count += 1
		var err: float = np.y - (hit.position as Vector3).y
		if absf(err) > absf(npc_worst):
			npc_worst = err
			print("AUDIT npc_worst ", npc.name, " y=",
				snappedf(np.y, 0.001), " hit=",
				snappedf((hit.position as Vector3).y, 0.001),
				" err=", snappedf(err, 0.001), " at ", np)
	print("AUDIT npcs=", npc_count, " worst_err=",
		snappedf(npc_worst, 0.001))
	# Seated variance: sit at Emberford fire, sample 3s.
	var rest: Node = get_first_node_in_group("rest_controller")
	var fire: Node3D = null
	for f in get_nodes_in_group("campfires"):
		if f.name == "Campfire":
			fire = f
	player.global_position = fire.global_position + Vector3(2.5, 0.2, 0)
	for i in 20:
		await physics_frame
	rest.sit_at_campfire(fire, player)
	for i in 60:
		await process_frame
	var base: Vector3 = player.global_position
	var model: Node3D = player.get_node("KnightModel")
	var mbase: Vector3 = model.position
	var max_dev := 0.0
	for i in 180:
		await process_frame
		max_dev = maxf(max_dev,
			player.global_position.distance_to(base))
		max_dev = maxf(max_dev, model.position.distance_to(mbase))
	print("AUDIT seated_max_deviation=", snappedf(max_dev, 0.0001),
		" seat_y=", snappedf(base.y, 0.001),
		" model_y=", snappedf(mbase.y, 0.001))
	rest.stand_up()
	quit()
