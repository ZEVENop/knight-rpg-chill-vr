extends SceneTree
## Probe v0.4.0 model dressing: curated models load with sane
## AABBs, main scene builds, golem/traps/groups exist, blade
## swings, free-camera screenshots to user://shots/dressing_*.
## --models-only skips the world build. Prints MODEL_DRESSING_OK.

const PATHS: Array = [
	"res://assets/models/world/animals/Cow.fbx",
	"res://assets/models/world/animals/Pig.fbx",
	"res://assets/models/world/animals/Sheep.fbx",
	"res://assets/models/world/animals/Horse.fbx",
	"res://assets/models/world/town/Wood_Wall_01.obj",
	"res://assets/models/world/town/Roof_Slant_Red_01.obj",
	"res://assets/models/world/camping/tent.obj",
	"res://assets/models/world/camping/camp_fire.obj",
	"res://assets/models/world/weapons/knife_sharp.obj",
	"res://assets/models/world/food/meat_haunch.glb",
	"res://assets/models/world/food/bowl.glb",
	"res://assets/models/world/forest/tree-high.glb",
	"res://assets/models/ruins/nature/PineTree_1.fbx",
	"res://assets/models/ruins/nature/CommonTree_Dead_1.fbx",
	"res://assets/models/ruins/dungeon/prop_floor_brazier.obj",
	"res://assets/models/ruins/golem/golem.obj",
	"res://assets/models/ruins/trap/swinging_trap.gltf",
	"res://assets/models/ruins/castles/germanic_castle.obj",
	"res://assets/models/ruins/destroyed_walls/destroyedWalls_UV1.obj",
]


func _initialize() -> void:
	_run()


func _aabb(node: Node) -> AABB:
	var result := AABB()
	var first := true
	var stack: Array = [node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is MeshInstance3D:
			var mi := current as MeshInstance3D
			var box := mi.global_transform * mi.get_aabb()
			result = box if first else result.merge(box)
			first = false
		for child in current.get_children():
			stack.append(child)
	return result


func _anims(node: Node) -> Array:
	var out: Array = []
	var stack: Array = [node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is AnimationPlayer:
			out.append_array(
				(current as AnimationPlayer).get_animation_list())
		for child in current.get_children():
			stack.append(child)
	return out


func _run() -> void:
	var fails := 0
	for path in PATHS:
		var res: Resource = load(path)
		if res == null:
			print("MODEL_FAIL ", path)
			fails += 1
			continue
		var node: Node = null
		if res is PackedScene:
			node = (res as PackedScene).instantiate()
		elif res is Mesh:
			var mi := MeshInstance3D.new()
			mi.mesh = res as Mesh
			node = mi
		root.add_child(node)
		await process_frame
		var box := _aabb(node)
		print("MODEL_OK ", path.get_file(), " size=", box.size,
			" anims=", _anims(node))
		if box.size.y <= 0.0:
			fails += 1
		node.queue_free()
		await process_frame
	if "--models-only" in OS.get_cmdline_user_args():
		print("MODEL_DRESSING_",
			"OK" if fails == 0 else "FAIL %d" % fails)
		quit(1 if fails > 0 else 0)
		return
	var main_scene: Node = load(
		"res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	for i in 6:
		await process_frame
	var dressing := main_scene.get_node_or_null(
		"ModelDressingBuilder")
	print("DRESSING_NODE ", dressing != null)
	if dressing == null:
		fails += 1
	else:
		for group_name in ["FarmAnimals", "TownHouses",
				"RoadCamps", "TavernFood",
				"HauntedForestModels", "RuinsLandmarks",
				"DungeonFortressDressing", "BladeTraps"]:
			var found := dressing.get_node_or_null(group_name)
			print("GROUP ", group_name, " children=",
				found.get_child_count() if found != null else -1)
			if found == null or found.get_child_count() == 0:
				fails += 1
	var golem := main_scene.get_node_or_null(
		"ModelDressingBuilder/ElementalGolem")
	if golem == null:
		print("GOLEM_MISSING")
		fails += 1
	else:
		print("GOLEM hp=", golem.get("hp"), " type=",
			golem.get("enemy_type"), " pos=",
			golem.global_position, " in_enemies=",
			golem.is_in_group("enemies"))
		if float(golem.get("hp")) < 600.0:
			fails += 1
	var traps: Array = []
	var stack: Array = [main_scene]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current.name.begins_with("SwingingBladeTrap"):
			traps.append(current)
		for child in current.get_children():
			stack.append(child)
	print("TRAPS ", traps.size())
	if traps.size() != 2:
		fails += 1
	elif traps.size() > 0:
		var swing: Node3D = traps[0].get("swing")
		var before := swing.rotation.x
		for i in 30:
			await process_frame
		print("TRAP_SWING ", before, " -> ", swing.rotation.x)
		if absf(swing.rotation.x - before) < 0.01:
			fails += 1
	var gs: Node = root.get_node("GameState")
	gs.session_started = true
	gs.controls_locked = false
	var cycle: Node = get_first_node_in_group("day_night")
	if cycle != null and cycle.has_method("set_time_hours"):
		cycle.set_time_hours(10.0)
	DirAccess.make_dir_recursive_absolute("user://shots")
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.current = true
	var hud: Node = main_scene.get_node_or_null("HUD")
	if hud != null:
		hud.visible = false
	var shots := [
		["dressing_farm", Vector3(23, 4.5, 147),
			Vector3(35, 1.2, 163)],
		["dressing_golem", Vector3(-38, 4.0, 115),
			Vector3(-47, 1.8, 124)],
		["dressing_camp", Vector3(4.5, 3.0, 108),
			Vector3(10.5, 1.0, 116)],
		["dressing_tavern", Vector3(-10.5, -42.6, 151),
			Vector3(-16, -44.3, 156.5)],
		["dressing_trap", Vector3(30, 2.6, -92),
			Vector3(36, 2.0, -92)],
		["dressing_house", Vector3(29, 3.2, 153),
			Vector3(38, 2.4, 162)],
	]
	for shot in shots:
		cam.global_position = shot[1]
		cam.look_at(shot[2], Vector3.UP)
		for i in 10:
			await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		image.save_png("user://shots/%s.png" % shot[0])
		print("SHOT ", shot[0])
	print("MODEL_DRESSING_",
		"OK" if fails == 0 else "FAIL %d" % fails)
	quit(1 if fails > 0 else 0)
