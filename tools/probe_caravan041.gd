extends SceneTree
## v0.4.1 probe: caravan crosses bridge inside rails, patrol
## stays west lane, caravan drives Willowmere branch without
## leaving the path corridor. Prints PASS/FAIL + numbers.

func _initialize() -> void:
	var main_scene := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main_scene)
	await physics_frame
	await physics_frame
	await process_frame
	Engine.time_scale = 3.0
	paused = false
	var living := get_first_node_in_group("living_world")
	var caravans: Array = living.get("_caravans")
	var caravan: Dictionary = caravans[0]
	var body := caravan["root"] as CharacterBody3D
	var route: Array = caravan["route"]
	# --- Bridge crossing: start south of bridge, target north.
	var bridge_idx := -1
	for i in route.size():
		if absf((route[i] as Vector3).z - 58.0) < 0.1:
			bridge_idx = i
	body.global_position = Vector3(0.55, 0.3, 70)
	body.velocity = Vector3.ZERO
	caravan["index"] = bridge_idx
	caravan["dir"] = 1
	caravan["pause"] = 0.0
	caravan["resting"] = false
	var max_abs_x := 0.0
	var min_y := 99.0
	var frames := 0
	while frames < 1400 and body.global_position.z > 46.0:
		await physics_frame
		frames += 1
		var p := body.global_position
		if p.z > 50.0 and p.z < 66.0:
			max_abs_x = maxf(max_abs_x, absf(p.x))
			min_y = minf(min_y, p.y)
	print("BRIDGE frames=", frames, " end=", body.global_position,
		" max_abs_x_on_bridge=", max_abs_x, " min_y=", min_y)
	print("PASS bridge inside rails" if max_abs_x < 2.1
		and body.global_position.z <= 46.0 else "FAIL bridge")
	# --- Willowmere branch: drive out along z=83.2 lane.
	body.global_position = Vector3(1.0, 0.3, 86)
	body.velocity = Vector3.ZERO
	caravan["index"] = 4 # (-6, 83.2)
	caravan["dir"] = 1
	caravan["pause"] = 0.0
	caravan["resting"] = false
	var max_z_dev := 0.0
	frames = 0
	while frames < 1600 and body.global_position.x > -19.0:
		await physics_frame
		frames += 1
		var p := body.global_position
		if p.x < 0.0:
			max_z_dev = maxf(max_z_dev, absf(p.z - 83.2))
	print("BRANCH frames=", frames, " end=", body.global_position,
		" max_z_dev=", max_z_dev)
	print("PASS branch corridor" if max_z_dev < 2.2
		and body.global_position.x <= -19.0 else "FAIL branch")
	# --- Patrol lane.
	var rider := main_scene.find_child("RoadRider", true, false) as Node3D
	print("PATROL pos=", rider.global_position)
	print("PASS patrol west lane" if rider.global_position.x < -0.5
		else "FAIL patrol")
	quit(0)
