extends SceneTree
## Visual check for CC0 PBR + HDRI: material wall + sky at
## High tier, day and night. xvfb-run godot --path . \
##   --resolution 960x540 --script res://tools/capture_pbr_cc0.gd

func _initialize() -> void:
	_run()


func _box(parent: Node3D, pos: Vector3, size: Vector3,
		mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)


func _run() -> void:
	await process_frame
	var settings: Node = root.get_node("Settings")
	settings.quality = 2 # High: 2K PBR + AO + HDRI sky

	var world := Node3D.new()
	root.add_child(world)
	var cycle: Node = load(
		"res://scripts/world/day_night_cycle.gd").new()
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	cycle.add_child(sun)
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	cycle.add_child(world_env)
	world.add_child(cycle)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 2.2, 9)
	cam.rotation_degrees = Vector3(-6, 0, 0)
	world.add_child(cam)
	cam.current = true

	# Ground + material wall.
	_box(world, Vector3(0, -0.5, -6), Vector3(40, 1, 30),
		PixelMaterials.named("grass", Vector3(10, 8, 1),
			Color(0.6, 0.7, 0.58)))
	_box(world, Vector3(0, 0.02, 2), Vector3(4, 0.1, 12),
		PixelMaterials.named("cobble", Vector3(2, 6, 1)))
	var names := ["castle_stone", "stone_brick", "wood_planks",
		"shingles", "rock", "bark", "armor", "dungeon"]
	for i in names.size():
		_box(world, Vector3(-7.0 + i * 2.0, 1.6, -4),
			Vector3(1.9, 3.2, 0.6),
			PixelMaterials.named(names[i], Vector3(1.5, 2, 1)))
	settings.apply_quality()
	cycle.refresh_glow()

	var dir := ProjectSettings.globalize_path("res://") + "../shots_pbr"
	DirAccess.make_dir_recursive_absolute(dir)
	for spec in [[12.0, "pbr_day"], [18.4, "pbr_dusk"],
			[23.0, "pbr_night"]]:
		cycle.set_time_hours(spec[0])
		for i in 12:
			await process_frame
		var img := root.get_texture().get_image()
		img.save_png(dir + "/" + spec[1] + ".png")
		print("saved ", spec[1])
	quit(0)
