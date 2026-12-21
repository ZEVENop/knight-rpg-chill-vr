extends SceneTree
## QA captures for character classes (v0.3.1):
##   godot --path . --script res://tools/capture_classes.gd -- charselect
##   godot --path . --script res://tools/capture_classes.gd -- lineup
## Saves PNGs into ~/workspace/game/knight-rpg/shots/.

const SHOT_DIR := "/home/hatch/workspace/game/knight-rpg/shots"
const LocomotionScript := preload("res://scripts/characters/locomotion.gd")
# Preload (not global class names): --script main loops compile
# before autoload identifiers exist, and ClassManager references
# ProgressManager. ClassVisuals has no autoload references.
const ClassVisualsScript := preload("res://scripts/characters/class_visuals.gd")


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[0] if args.size() > 0 else "charselect"
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	if mode == "lineup":
		await _lineup()
	elif mode == "flow":
		await _flow()
	else:
		await _charselect()
	print("capture_classes done: ", mode)
	quit()


func _charselect() -> void:
	root.get_node("Settings").set_value("quality", 0)
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.session_started = false
	main_scene.show_title_for_capture()
	var title: Node = main_scene.get_node("TitleScreen")
	title.set_name_text("Kael")
	title._begin_journey()
	var select: Node = title.character_select()
	select.select_class("mage")
	# Freeze the preview at a flattering three-quarter angle.
	select.set("_dragging", true)
	select.set("_yaw", PI + deg_to_rad(24.0))
	await _save("v031_charselect")


func _lineup() -> void:
	var world := Node3D.new()
	world.name = "ClassLineup"
	root.add_child(world)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.45, 0.62, 0.85)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.85, 0.88, 0.95)
	environment.ambient_light_energy = 0.8
	env.environment = environment
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	world.add_child(sun)
	# Grass disc + stone pedestals.
	var ground := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 7.0
	disc.bottom_radius = 7.0
	disc.height = 0.1
	disc.radial_segments = 40
	disc.material = PixelMaterials.flat(Color(0.38, 0.62, 0.32))
	ground.mesh = disc
	ground.position = Vector3(0, -0.05, 0)
	world.add_child(ground)
	var classes := ["knight", "mage", "elf", "dwarf"]
	for i in classes.size():
		var class_id: String = classes[i]
		var x := -3.3 + i * 2.2
		var pedestal := MeshInstance3D.new()
		var stone := CylinderMesh.new()
		stone.top_radius = 0.85
		stone.bottom_radius = 1.0
		stone.height = 0.18
		stone.radial_segments = 24
		stone.material = PixelMaterials.named("stone_brick",
			Vector3.ONE, Color(0.9, 0.9, 0.95))
		pedestal.mesh = stone
		pedestal.position = Vector3(x, 0.09, 0)
		world.add_child(pedestal)
		var holder := Node3D.new()
		holder.position = Vector3(x, 0.18, 0)
		holder.rotation.y = PI - deg_to_rad(14.0)
		world.add_child(holder)
		var model := ClassVisualsScript.build_class_model(class_id, holder, {
			"weapon_tier": 1,
			"armor_tier": 3 if class_id == "knight" else 1,
		})
		# Prove the shared locomotion rig drives every class:
		# set up pivots and pose mid-stride.
		var loco: RefCounted = LocomotionScript.new()
		loco.setup(model, {})
		loco.set_phase(0.18 + i * 0.13)
		for step in 6:
			loco.update(1.0 / 60.0, 3.2, true, 0.0, {})
		var label := Label3D.new()
		label.text = class_id.capitalize()
		label.font_size = 96
		label.pixel_size = 0.004
		label.modulate = Color(1, 0.95, 0.85)
		label.outline_size = 12
		label.position = Vector3(x, 3.05, 0)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		world.add_child(label)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 1.75, 8.2)
	camera.fov = 40.0
	world.add_child(camera)
	camera.look_at(Vector3(0, 1.25, 0), Vector3.UP)
	await _save("v031_classes")


## End-to-end: title -> name -> class confirm -> intro -> TPP elf,
## then mage FPP view-model.
func _flow() -> void:
	root.get_node("Settings").set_value("quality", 0)
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.session_started = false
	main_scene.show_title_for_capture()
	var title: Node = main_scene.get_node("TitleScreen")
	title.set_name_text("Kael")
	title._begin_journey()
	var select: Node = title.character_select()
	select.select_class("elf")
	select._confirm()
	await process_frame
	var intro: Node = main_scene.get_node("IntroSequence")
	if intro.is_playing():
		intro.skip_intro()
	gs.controls_locked = false
	gs.session_started = true
	var player: Node = get_first_node_in_group("player")
	var cycle: Node = get_first_node_in_group("day_night")
	cycle.set_time_hours(10.0)
	player.global_position = Vector3(0, 1.2, 158)
	player.rotation.y = 0.0
	player.set_camera_mode(1)
	player.apply_look_delta(Vector2(0, 0.3))
	for i in 24:
		await process_frame
	await _save("v031_elf_tpp")
	var manager: Node = main_scene.get_node("ClassManager")
	manager.apply_class("mage", true)
	player.set_camera_mode(0)
	for i in 10:
		await process_frame
	await _save("v031_mage_fpp")


func _save(shot_name: String) -> void:
	for i in 14:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := "%s/%s.png" % [SHOT_DIR, shot_name]
	image.save_png(path)
	print("capture: ", path, " ", image.get_size())
