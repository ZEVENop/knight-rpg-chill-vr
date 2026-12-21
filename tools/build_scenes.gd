extends SceneTree
## build_scenes.gd — generates every .tscn in the project.
##
## Run once (or after changing layout code) with:
##   godot --headless --path . --script res://tools/build_scenes.gd
## Scenes are ordinary Godot scenes afterwards: open and edit them in
## the editor freely. Placeholder geometry uses flat colours plus
## pixel metadata that main.gd swaps for runtime pixel-art textures.

const PLAYER_SCRIPT := "res://scripts/player/player.gd"
const INPUT_SCRIPT := "res://scripts/player/input_provider.gd"
const COMBAT_SCRIPT := "res://scripts/player/combat.gd"
const INTERACTOR_SCRIPT := "res://scripts/player/interactor.gd"
const HORSE_SCRIPT := "res://scripts/characters/horse.gd"
const ENEMY_SCRIPT := "res://scripts/characters/enemy_ai.gd"
const NPC_SCRIPT := "res://scripts/characters/npc.gd"
const BOSS_SCRIPT := "res://scripts/characters/boss_demon_king.gd"
const CAMPFIRE_SCRIPT := "res://scripts/world/campfire.gd"
const DAY_NIGHT_SCRIPT := "res://scripts/world/day_night_cycle.gd"
const MAIN_SCRIPT := "res://scripts/world/main.gd"
const HUD_SCRIPT := "res://scripts/ui/hud.gd"


func _initialize() -> void:
	_save_scene(_build_sword(), "res://scenes/player/sword.tscn")
	_save_scene(_build_shield(), "res://scenes/player/shield.tscn")
	_save_scene(_build_player(), "res://scenes/player/player.tscn")
	_save_scene(_build_horse(), "res://scenes/characters/horse.tscn")
	_save_scene(_build_enemy(), "res://scenes/characters/enemy.tscn")
	_save_scene(_build_npc(), "res://scenes/characters/npc.tscn")
	_save_scene(_build_princess(), "res://scenes/characters/princess.tscn")
	_save_scene(_build_demon_king(), "res://scenes/characters/demon_king.tscn")
	_save_scene(_build_campfire(), "res://scenes/world/campfire.tscn")
	_save_scene(_build_hud(), "res://scenes/ui/hud.tscn")
	_save_scene(_build_quest_tracker(), "res://scenes/ui/quest_tracker.tscn")
	_save_scene(_build_ui_placeholder("DialogueBox",
		"Dialogue UI is built by hud.gd; see DialogueManager signals."),
		"res://scenes/ui/dialogue_box.tscn")
	_save_scene(_build_ui_placeholder("PauseMenu",
		"Pause overlay is built by hud.gd; Esc toggles it."),
		"res://scenes/ui/pause_menu.tscn")
	_save_scene(_build_kingdom_hub(), "res://scenes/world/kingdom_hub.tscn")
	_save_scene(_build_forest_meadow(), "res://scenes/world/forest_meadow.tscn")
	_save_scene(_build_dark_fortress(), "res://scenes/world/dark_fortress.tscn")
	_save_scene(_build_main(), "res://scenes/main.tscn")
	print("build_scenes: all scenes written")
	quit()


func _save_scene(root: Node, path: String) -> void:
	_set_owners(root, root)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err != OK:
		push_error("build_scenes: pack failed for %s (%d)" % [path, err])
		return
	err = ResourceSaver.save(packed, path)
	if err != OK:
		push_error("build_scenes: save failed for %s (%d)" % [path, err])
	root.free()


func _set_owners(node: Node, owner: Node) -> void:
	for child in node.get_children():
		# Instanced sub-scenes keep their own internal ownership.
		if child.scene_file_path == "":
			child.owner = owner
			_set_owners(child, owner)
		else:
			child.owner = owner


func _mat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	return material


func _tag_pixel(mesh: MeshInstance3D, base: Color, accent: Color, pattern: String) -> void:
	mesh.set_meta("pixel_base", base)
	mesh.set_meta("pixel_accent", accent)
	mesh.set_meta("pixel_pattern", pattern)


func _box(parent: Node, node_name: String, pos: Vector3, size: Vector3,
		color: Color, solid: bool = false, pattern: String = "") -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var box := BoxMesh.new()
	box.size = size
	box.material = _mat(color)
	mesh_instance.mesh = box
	mesh_instance.position = pos
	if pattern != "":
		_tag_pixel(mesh_instance, color, color.darkened(0.28), pattern)
	parent.add_child(mesh_instance)
	if solid:
		var body := StaticBody3D.new()
		body.name = node_name + "Body"
		var shape := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		box_shape.size = size
		shape.shape = box_shape
		body.add_child(shape)
		body.position = pos
		parent.add_child(body)
	return mesh_instance


func _cylinder(parent: Node, node_name: String, pos: Vector3, radius: float,
		height: float, color: Color, top_radius: float = -1.0) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius if top_radius < 0.0 else top_radius
	cylinder.bottom_radius = radius
	cylinder.height = height
	cylinder.radial_segments = 10
	cylinder.material = _mat(color)
	mesh_instance.mesh = cylinder
	mesh_instance.position = pos
	parent.add_child(mesh_instance)
	return mesh_instance


func _sphere(parent: Node, node_name: String, pos: Vector3, radius: float,
		color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 12
	sphere.rings = 8
	sphere.material = _mat(color)
	mesh_instance.mesh = sphere
	mesh_instance.position = pos
	parent.add_child(mesh_instance)
	return mesh_instance


func _capsule_collision(parent: Node, radius: float, height: float, y: float) -> void:
	var shape := CollisionShape3D.new()
	shape.name = "CollisionShape3D"
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = height
	shape.shape = capsule
	shape.position = Vector3(0, y, 0)
	parent.add_child(shape)


func _label(parent: Node, text: String, pos: Vector3, color: Color = Color.WHITE) -> void:
	var label := Label3D.new()
	label.name = "NameLabel"
	label.text = text
	label.position = pos
	label.font_size = 64
	label.pixel_size = 0.006
	label.modulate = color
	label.outline_size = 12
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(label)


## Simple placeholder person: capsule body, sphere head, colour-coded.
func _person(parent: Node, body_color: Color, head_color: Color = Color(0.96, 0.8, 0.64),
		scale_factor: float = 1.0) -> void:
	var body := MeshInstance3D.new()
	body.name = "Body"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.34 * scale_factor
	capsule.height = 1.25 * scale_factor
	capsule.radial_segments = 10
	capsule.material = _mat(body_color)
	body.mesh = capsule
	body.position = Vector3(0, 0.85 * scale_factor, 0)
	parent.add_child(body)
	_sphere(parent, "Head", Vector3(0, 1.72 * scale_factor, 0), 0.27 * scale_factor, head_color)
	# Eyes so facing direction reads in FPP and VR.
	_sphere(parent, "EyeL", Vector3(-0.1, 1.78 * scale_factor, -0.24 * scale_factor), 0.035, Color(0.05, 0.05, 0.08))
	_sphere(parent, "EyeR", Vector3(0.1, 1.78 * scale_factor, -0.24 * scale_factor), 0.035, Color(0.05, 0.05, 0.08))


func _build_sword() -> Node:
	var root := Node3D.new()
	root.name = "Sword"
	_box(root, "Blade", Vector3(0, 0.42, 0), Vector3(0.035, 0.78, 0.09), Color(0.82, 0.86, 0.9))
	_box(root, "Guard", Vector3(0, 0.02, 0), Vector3(0.2, 0.04, 0.06), Color(0.85, 0.65, 0.25))
	_cylinder(root, "Grip", Vector3(0, -0.11, 0), 0.028, 0.2, Color(0.35, 0.2, 0.12))
	return root


func _build_shield() -> Node:
	var root := Node3D.new()
	root.name = "Shield"
	_box(root, "Board", Vector3.ZERO, Vector3(0.52, 0.68, 0.05), Color(0.25, 0.4, 0.75), false, "checker")
	_box(root, "Boss", Vector3(0, 0, -0.05), Vector3(0.16, 0.16, 0.06), Color(0.85, 0.65, 0.25))
	return root


func _build_player() -> Node:
	var root := CharacterBody3D.new()
	root.name = "Player"
	root.set_script(load(PLAYER_SCRIPT))
	_capsule_collision(root, 0.38, 1.8, 0.95)

	var input_provider := Node.new()
	input_provider.name = "InputProvider"
	input_provider.set_script(load(INPUT_SCRIPT))
	root.add_child(input_provider)

	var origin := XROrigin3D.new()
	origin.name = "XROrigin3D"
	root.add_child(origin)

	var camera := XRCamera3D.new()
	camera.name = "XRCamera3D"
	camera.position = Vector3(0, 1.62, 0)
	camera.fov = 75.0
	origin.add_child(camera)

	for side in ["Left", "Right"]:
		var controller := XRController3D.new()
		controller.name = side + "Controller"
		controller.tracker = side.to_lower() + "_hand"
		origin.add_child(controller)

	var combat := Node3D.new()
	combat.name = "Combat"
	combat.set_script(load(COMBAT_SCRIPT))
	camera.add_child(combat)

	var sword_pivot := Node3D.new()
	sword_pivot.name = "SwordPivot"
	sword_pivot.position = Vector3(0.42, -0.38, -0.65)
	sword_pivot.rotation = Vector3(deg_to_rad(-18), 0, deg_to_rad(-12))
	combat.add_child(sword_pivot)
	var sword := (load("res://scenes/player/sword.tscn") as PackedScene).instantiate()
	sword_pivot.add_child(sword)

	var shield_pivot := Node3D.new()
	shield_pivot.name = "ShieldPivot"
	shield_pivot.position = Vector3(-0.45, -0.32, -0.35)
	shield_pivot.rotation.y = 0.5
	combat.add_child(shield_pivot)
	var shield := (load("res://scenes/player/shield.tscn") as PackedScene).instantiate()
	shield_pivot.add_child(shield)

	var hit_area := Area3D.new()
	hit_area.name = "SwordHitArea"
	hit_area.collision_layer = 0
	hit_area.collision_mask = 1
	combat.add_child(hit_area)
	var hit_shape := CollisionShape3D.new()
	var hit_box := BoxShape3D.new()
	hit_box.size = Vector3(1.7, 1.4, 1.9)
	hit_shape.shape = hit_box
	hit_shape.position = Vector3(0, -0.2, -1.15)
	hit_area.add_child(hit_shape)

	var interactor := RayCast3D.new()
	interactor.name = "Interactor"
	interactor.set_script(load(INTERACTOR_SCRIPT))
	interactor.target_position = Vector3(0, 0, -3.2)
	camera.add_child(interactor)
	return root


func _build_horse() -> Node:
	var root := CharacterBody3D.new()
	root.name = "Horse"
	root.set_script(load(HORSE_SCRIPT))
	_capsule_collision(root, 0.55, 2.2, 1.05)
	# Rotate the capsule to lie along the body.
	root.get_node("CollisionShape3D").rotation.x = deg_to_rad(90)

	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	var coat := Color(0.45, 0.3, 0.18)
	_box(body, "Torso", Vector3(0, 1.35, 0), Vector3(0.72, 0.78, 1.9), coat)
	var neck := _box(body, "Neck", Vector3(0, 1.78, -1.05), Vector3(0.42, 0.95, 0.5), coat)
	neck.rotation.x = deg_to_rad(38)
	var head := _box(body, "Head", Vector3(0, 2.12, -1.5), Vector3(0.36, 0.42, 0.85), coat)
	head.rotation.x = deg_to_rad(18)
	_box(body, "Mane", Vector3(0, 1.95, -0.82), Vector3(0.14, 0.95, 0.3), Color(0.16, 0.1, 0.06))
	_box(body, "Tail", Vector3(0, 1.35, 1.08), Vector3(0.16, 0.85, 0.16), Color(0.16, 0.1, 0.06))
	_box(body, "SaddleBlanket", Vector3(0, 1.78, 0.05), Vector3(0.86, 0.1, 0.95),
		Color(0.65, 0.2, 0.25), false, "checker")
	for x in [-0.26, 0.26]:
		for z in [-0.72, 0.72]:
			_cylinder(body, "Leg", Vector3(x, 0.5, z), 0.11, 1.0, coat)
	_label(root, "Horse", Vector3(0, 2.75, 0))
	var saddle := Marker3D.new()
	saddle.name = "Saddle"
	saddle.position = Vector3(0, 1.55, 0.05)
	root.add_child(saddle)
	return root


func _build_enemy() -> Node:
	var root := CharacterBody3D.new()
	root.name = "Enemy"
	root.set_script(load(ENEMY_SCRIPT))
	_capsule_collision(root, 0.38, 1.8, 0.95)
	_person(root, Color(0.32, 0.42, 0.28), Color(0.55, 0.72, 0.45))
	_box(root, "Club", Vector3(0.48, 1.0, -0.15), Vector3(0.1, 0.7, 0.1), Color(0.4, 0.26, 0.14))
	_label(root, "Goblin", Vector3(0, 2.3, 0), Color(1, 0.75, 0.7))
	return root


func _build_npc() -> Node:
	var root := CharacterBody3D.new()
	root.name = "NPC"
	root.set_script(load(NPC_SCRIPT))
	_capsule_collision(root, 0.38, 1.8, 0.95)
	_person(root, Color(0.55, 0.42, 0.7))
	_label(root, "Villager", Vector3(0, 2.3, 0))
	return root


func _build_princess() -> Node:
	var root := CharacterBody3D.new()
	root.name = "Princess"
	root.set_script(load(NPC_SCRIPT))
	root.set("npc_name", "Princess Elia")
	root.set("lines", ["You came for me, brave knight!",
		"The Demon King waits beyond this hall. Please, end his reign."])
	root.set("quest_to_complete", "rescue_princess")
	_capsule_collision(root, 0.38, 1.8, 0.95)
	_person(root, Color(0.92, 0.55, 0.72))
	_cylinder(root, "Crown", Vector3(0, 2.02, 0), 0.2, 0.16, Color(0.95, 0.8, 0.25))
	_label(root, "Princess Elia", Vector3(0, 2.45, 0), Color(1, 0.85, 0.9))
	return root


func _build_demon_king() -> Node:
	var root := CharacterBody3D.new()
	root.name = "DemonKing"
	root.set_script(load(BOSS_SCRIPT))
	_capsule_collision(root, 0.62, 2.9, 1.5)
	_person(root, Color(0.16, 0.12, 0.2), Color(0.72, 0.3, 0.28), 1.55)
	for side in [-1.0, 1.0]:
		var horn := _cylinder(root, "Horn", Vector3(side * 0.42, 2.95, 0),
			0.09, 0.65, Color(0.9, 0.85, 0.75), 0.01)
		horn.rotation.z = side * deg_to_rad(-28)
	_box(root, "Greatsword", Vector3(0.85, 1.5, -0.2), Vector3(0.09, 1.9, 0.16),
		Color(0.35, 0.35, 0.42))
	_label(root, "DEMON KING", Vector3(0, 3.6, 0), Color(1, 0.45, 0.45))
	return root


func _build_campfire() -> Node:
	var root := StaticBody3D.new()
	root.name = "Campfire"
	root.set_script(load(CAMPFIRE_SCRIPT))
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.85
	cylinder.height = 0.8
	shape.shape = cylinder
	shape.position = Vector3(0, 0.4, 0)
	root.add_child(shape)
	for i in 6:
		var angle := TAU * float(i) / 6.0
		_sphere(root, "Stone", Vector3(cos(angle) * 0.72, 0.14, sin(angle) * 0.72),
			0.2, Color(0.5, 0.5, 0.54))
	for i in 3:
		var log_mesh := _cylinder(root, "Log", Vector3(0, 0.18, 0), 0.09, 1.0,
			Color(0.36, 0.22, 0.12))
		log_mesh.rotation = Vector3(deg_to_rad(90), 0, TAU * float(i) / 3.0)
	var flame := _cylinder(root, "Flame", Vector3(0, 0.62, 0), 0.34, 0.95,
		Color(1.0, 0.55, 0.15), 0.02)
	var flame_material := flame.mesh.material as StandardMaterial3D
	flame_material.emission_enabled = true
	flame_material.emission = Color(1.0, 0.45, 0.1)
	flame_material.emission_energy_multiplier = 2.2
	var light := OmniLight3D.new()
	light.name = "FireLight"
	light.position = Vector3(0, 1.0, 0)
	light.light_color = Color(1.0, 0.62, 0.3)
	light.light_energy = 1.6
	light.omni_range = 9.0
	root.add_child(light)
	_label(root, "Campfire", Vector3(0, 1.7, 0), Color(1, 0.9, 0.75))
	return root


func _build_hud() -> Node:
	var root := CanvasLayer.new()
	root.name = "HUD"
	root.process_mode = Node.PROCESS_MODE_ALWAYS
	root.set_script(load(HUD_SCRIPT))
	return root


func _house(parent: Node, pos: Vector3, wall: Color, roof: Color, yaw: float = 0.0) -> void:
	var house := Node3D.new()
	house.name = "House"
	pos.y += 0.36 # walls sit ON the stone foundation
	house.position = pos
	house.rotation.y = yaw
	parent.add_child(house)
	_box(house, "Foundation", Vector3(0, -0.7, 0), Vector3(5.95, 1.4, 5.15),
		Color(0.55, 0.52, 0.46), true, "brick")
	_box(house, "Walls", Vector3(0, 1.9, 0), Vector3(5.4, 3.8, 4.6), wall, true, "brick")
	var roof_mesh := _cylinder(house, "Roof", Vector3(0, 4.7, 0), 3.6, 1.9, roof, 0.01)
	roof_mesh.rotation.y = deg_to_rad(45)
	roof_mesh.scale = Vector3(1.0, 1.0, 0.82)
	_box(house, "Door", Vector3(0, 1.05, -2.34), Vector3(1.0, 2.1, 0.1), Color(0.4, 0.26, 0.14))
	_box(house, "WindowL", Vector3(-1.6, 2.2, -2.34), Vector3(0.9, 0.9, 0.1), Color(1.0, 0.85, 0.45))
	_box(house, "WindowR", Vector3(1.6, 2.2, -2.34), Vector3(0.9, 0.9, 0.1), Color(1.0, 0.85, 0.45))


func _tree(parent: Node, pos: Vector3, scale_factor: float = 1.0) -> void:
	var tree := Node3D.new()
	tree.name = "Tree"
	tree.position = pos
	parent.add_child(tree)
	_cylinder(tree, "Trunk", Vector3(0, 1.1 * scale_factor, 0),
		0.28 * scale_factor, 2.2 * scale_factor, Color(0.4, 0.27, 0.16))
	_cylinder(tree, "Canopy", Vector3(0, 3.6 * scale_factor, 0),
		1.7 * scale_factor, 3.4 * scale_factor, Color(0.2, 0.48, 0.24), 0.05)
	var body := StaticBody3D.new()
	body.name = "TrunkBody"
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.34 * scale_factor
	cylinder.height = 2.4 * scale_factor
	shape.shape = cylinder
	shape.position = Vector3(0, 1.2 * scale_factor, 0)
	body.add_child(shape)
	tree.add_child(body)


func _build_kingdom_hub() -> Node:
	var root := Node3D.new()
	root.name = "KingdomHub"
	_house(root, Vector3(-11, 0, -4), Color(0.92, 0.85, 0.72), Color(0.62, 0.3, 0.24), deg_to_rad(12))
	_house(root, Vector3(12, 0, -2), Color(0.88, 0.8, 0.68), Color(0.3, 0.42, 0.62), deg_to_rad(-14))
	_house(root, Vector3(-13, 0, 10), Color(0.9, 0.82, 0.7), Color(0.35, 0.55, 0.35), deg_to_rad(80))
	_house(root, Vector3(14, 0, 11), Color(0.94, 0.86, 0.74), Color(0.62, 0.3, 0.24), deg_to_rad(-80))
	# Well and market stalls.
	_cylinder(root, "Well", Vector3(-4, 0.55, 4), 1.05, 1.1, Color(0.55, 0.55, 0.58))
	_box(root, "StallAFoundation", Vector3(7, -0.28, 5), Vector3(3.7, 1.0, 2.5), Color(0.55, 0.52, 0.46), true, "brick")
	_box(root, "StallA", Vector3(7, 1.22, 5), Vector3(3.2, 2.0, 2.0), Color(0.6, 0.42, 0.26), true, "planks")
	_box(root, "StallARoof", Vector3(7, 2.57, 5), Vector3(3.7, 0.18, 2.5), Color(0.75, 0.3, 0.3), false, "checker")
	# Torches: emissive tips on poles.
	for pos in [Vector3(-3, 0, -10), Vector3(3, 0, -10), Vector3(-3, 0, 14), Vector3(3, 0, 14)]:
		_cylinder(root, "TorchPole", pos + Vector3(0, 1.1, 0), 0.07, 2.2, Color(0.35, 0.22, 0.12))
		var tip := _sphere(root, "TorchFlame", pos + Vector3(0, 2.35, 0), 0.17, Color(1, 0.6, 0.2))
		var tip_material := tip.mesh.material as StandardMaterial3D
		tip_material.emission_enabled = true
		tip_material.emission = Color(1, 0.5, 0.12)
		tip_material.emission_energy_multiplier = 2.0
	_label(root, "Kingdom Hub", Vector3(0, 6.5, -6), Color(1, 0.95, 0.8))
	return root


func _build_forest_meadow() -> Node:
	var root := Node3D.new()
	root.name = "ForestMeadow"
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for i in 46:
		var x := rng.randf_range(-42.0, 42.0)
		var z := rng.randf_range(-78.0, -26.0)
		if absf(x) < 5.0:
			continue # keep the road clear
		_tree(root, Vector3(x, 0, z), rng.randf_range(0.85, 1.5))
	for i in 16:
		var rock_pos := Vector3(rng.randf_range(-40, 40), 0.35, rng.randf_range(-76, -28))
		_sphere(root, "Rock", rock_pos, rng.randf_range(0.5, 1.2), Color(0.52, 0.52, 0.56))
	# Meadow flowers as tiny coloured boxes.
	for i in 60:
		var flower_pos := Vector3(rng.randf_range(-34, 34), 0.16, rng.randf_range(-72, -28))
		var colours := [Color(0.95, 0.5, 0.6), Color(0.98, 0.85, 0.3), Color(0.75, 0.6, 0.95)]
		_box(root, "Flower", flower_pos, Vector3(0.16, 0.32, 0.16), colours[i % 3])
	_label(root, "Whispering Meadow", Vector3(0, 7, -40), Color(0.85, 1, 0.85))
	return root


func _build_dark_fortress() -> Node:
	var root := Node3D.new()
	root.name = "DarkFortress"
	var stone := Color(0.3, 0.3, 0.36)
	# Outer walls with a gate gap in the middle of the front wall.
	_box(root, "WallFrontL", Vector3(-13, 4, -88), Vector3(18, 8, 2), stone, true, "brick")
	_box(root, "WallFrontR", Vector3(13, 4, -88), Vector3(18, 8, 2), stone, true, "brick")
	_box(root, "GateTop", Vector3(0, 7.2, -88), Vector3(8.4, 1.8, 2), stone, true, "brick")
	_box(root, "WallBack", Vector3(0, 4, -116), Vector3(44, 8, 2), stone, true, "brick")
	_box(root, "WallLeft", Vector3(-22, 4, -102), Vector3(2, 8, 30), stone, true, "brick")
	_box(root, "WallRight", Vector3(22, 4, -102), Vector3(2, 8, 30), stone, true, "brick")
	for tower_pos in [Vector3(-22, 0, -88), Vector3(22, 0, -88),
			Vector3(-22, 0, -116), Vector3(22, 0, -116)]:
		_cylinder(root, "Tower", tower_pos + Vector3(0, 6, 0), 3.2, 12, stone)
		_cylinder(root, "TowerRoof", tower_pos + Vector3(0, 13.6, 0), 3.9, 3.4,
			Color(0.22, 0.16, 0.3), 0.05)
	_box(root, "Keep", Vector3(0, 5, -112), Vector3(16, 10, 7), Color(0.26, 0.26, 0.32), true, "brick")
	_label(root, "Dark Fortress", Vector3(0, 11, -88), Color(1, 0.6, 0.6))

	var princess := (load("res://scenes/characters/princess.tscn") as PackedScene).instantiate()
	princess.position = Vector3(-6, 0.2, -98)
	root.add_child(princess)

	var boss := (load("res://scenes/characters/demon_king.tscn") as PackedScene).instantiate()
	boss.position = Vector3(8, 0.2, -104)
	root.add_child(boss)

	var arena := Area3D.new()
	arena.name = "BossArenaTrigger"
	arena.position = Vector3(4, 2, -100)
	var arena_shape := CollisionShape3D.new()
	var arena_box := BoxShape3D.new()
	arena_box.size = Vector3(30, 6, 22)
	arena_shape.shape = arena_box
	arena.add_child(arena_shape)
	root.add_child(arena)
	return root


func _build_main() -> Node:
	var root := Node3D.new()
	root.name = "Main"
	root.set_script(load(MAIN_SCRIPT))

	# Ground and road.
	_box(root, "Ground", Vector3(0, -0.5, 25), Vector3(260, 1, 400),
		Color(0.36, 0.62, 0.32), true, "noise")
	_box(root, "Road", Vector3(0, 0.03, 28), Vector3(6, 0.08, 300),
		Color(0.72, 0.6, 0.44), false, "noise")
	_box(root, "HubPlaza", Vector3(0, 0.04, 6), Vector3(34, 0.08, 34), # matches main.tscn
		Color(0.68, 0.64, 0.58), false, "checker")

	var hub := (load("res://scenes/world/kingdom_hub.tscn") as PackedScene).instantiate()
	root.add_child(hub)
	var forest := (load("res://scenes/world/forest_meadow.tscn") as PackedScene).instantiate()
	root.add_child(forest)
	var fortress := (load("res://scenes/world/dark_fortress.tscn") as PackedScene).instantiate()
	root.add_child(fortress)

	# Day/night rig.
	var cycle := Node3D.new()
	cycle.name = "DayNightCycle"
	cycle.set_script(load(DAY_NIGHT_SCRIPT))
	root.add_child(cycle)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	cycle.add_child(sun)
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.68, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.78, 0.9)
	env.ambient_light_energy = 0.7
	env.fog_enabled = true
	env.fog_light_color = Color(0.45, 0.68, 0.88)
	env.fog_density = 0.004
	world_env.environment = env
	cycle.add_child(world_env)

	# Characters.
	var elder := (load("res://scenes/characters/npc.tscn") as PackedScene).instantiate()
	elder.name = "ElderRowan"
	elder.position = Vector3(6, 0.2, -8)
	elder.rotation.y = deg_to_rad(160)
	elder.set("npc_name", "Elder Rowan")
	elder.set("lines", [
		"Ah, our knight returns. The Demon King has taken Princess Elia to the dark fortress, north past the meadow.",
		"Take your horse, or walk the road in Chill Mode and enjoy the day. There is no timer on courage.",
		"When you are ready, the fortress gate stands open. Bring her home."])
	elder.set("quest_to_complete", "talk_to_elder")
	root.add_child(elder)

	var villager := (load("res://scenes/characters/npc.tscn") as PackedScene).instantiate()
	villager.name = "VillagerMira"
	villager.position = Vector3(-7, 0.2, 2)
	villager.rotation.y = deg_to_rad(-70)
	villager.set("npc_name", "Mira the Baker")
	villager.set("lines", [
		"Fresh bread at dawn, knight. The meadow flowers are lovely this season.",
		"Press C any time to slip into Chill Mode. Even heroes need a quiet ride."])
	root.add_child(villager)

	var campfire := (load("res://scenes/world/campfire.tscn") as PackedScene).instantiate()
	campfire.position = Vector3(4, 0.05, 8)
	root.add_child(campfire)

	var horse := (load("res://scenes/characters/horse.tscn") as PackedScene).instantiate()
	horse.position = Vector3(10, 0.2, 12)
	horse.rotation.y = deg_to_rad(-30)
	root.add_child(horse)

	for enemy_data in [[Vector3(-12, 0.2, -45), "GoblinA"], [Vector3(14, 0.2, -58), "GoblinB"]]:
		var enemy := (load("res://scenes/characters/enemy.tscn") as PackedScene).instantiate()
		enemy.name = enemy_data[1]
		enemy.position = enemy_data[0]
		root.add_child(enemy)

	var player := (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	player.position = Vector3(0, 1.2, 18)
	root.add_child(player)

	var hud := (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
	root.add_child(hud)
	return root


func _build_quest_tracker() -> Node:
	var root := PanelContainer.new()
	root.name = "QuestTracker"
	root.set_script(load("res://scripts/ui/quest_tracker.gd"))
	return root


func _build_ui_placeholder(node_name: String, note: String) -> Node:
	var root := Control.new()
	root.name = node_name
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.name = "Note"
	label.text = note
	label.position = Vector2(24, 24)
	root.add_child(label)
	return root
