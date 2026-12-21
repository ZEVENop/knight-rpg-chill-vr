class_name CharacterVisuals
extends RefCounted
## CharacterVisuals — parts-built low-poly characters.
##
## Replaces the old capsule people with armoured knights, villagers,
## a princess, goblins and a much bigger Demon King, all assembled
## from boxes/cylinders/spheres with PixelMaterials textures. The
## player knight exposes arm/leg pivots so player.gd can animate
## walk cycles, attacks and blocks procedurally in TPP.

const SKIN := Color(0.92, 0.7, 0.54)
const STEEL := Color(0.78, 0.82, 0.88)
const STEEL_DARK := Color(0.32, 0.34, 0.42)
const GOLD := Color(0.94, 0.74, 0.3)
const RED := Color(0.68, 0.12, 0.16)
const LEATHER := Color(0.42, 0.27, 0.15)


static func _box(parent: Node, node_name: String, pos: Vector3, size: Vector3,
		material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node, node_name: String, pos: Vector3, radius: float,
		height: float, material: Material, top_radius: float = -1.0,
		rot: Vector3 = Vector3.ZERO, segments: int = 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _sphere(parent: Node, node_name: String, pos: Vector3, radius: float,
		material: Material, scale_vec: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 8
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scale_vec
	parent.add_child(mi)
	return mi


static func _flat(color: Color, emission: float = 0.0) -> Material:
	return PixelMaterials.flat(color, emission)


static func _armor(tint: Color = Color.WHITE) -> Material:
	return PixelMaterials.named("armor", Vector3(1, 1, 1), tint)


## Remove the old capsule-person meshes, keep collision + label.
static func strip_old_visuals(body: Node) -> void:
	for child_name in ["Body", "Head", "EyeL", "EyeR", "Club", "Crown",
			"Horn", "Greatsword", "Visuals"]:
		var child := body.get_node_or_null(child_name)
		if child != null:
			body.remove_child(child)
			child.queue_free()


static func _sword(parent: Node, pos: Vector3, rot: Vector3, blade_len: float = 0.85,
		blade_tint: Color = Color.WHITE) -> Node3D:
	var sword := Node3D.new()
	sword.name = "Sword"
	sword.position = pos
	sword.rotation = rot
	parent.add_child(sword)
	_box(sword, "Blade", Vector3(0, blade_len * 0.5 + 0.06, 0),
		Vector3(0.035, blade_len, 0.1), _armor(blade_tint))
	_box(sword, "Tip", Vector3(0, blade_len + 0.13, 0),
		Vector3(0.03, 0.16, 0.08), _armor(blade_tint), Vector3(0, 0, 0))
	_box(sword, "Guard", Vector3(0, 0.03, 0), Vector3(0.24, 0.045, 0.07),
		PixelMaterials.named("gold"))
	_cyl(sword, "Grip", Vector3(0, -0.1, 0), 0.03, 0.2, _flat(LEATHER))
	_sphere(sword, "Pommel", Vector3(0, -0.22, 0), 0.045, PixelMaterials.named("gold"))
	return sword


static func _shield(parent: Node, pos: Vector3, rot: Vector3,
		face: String = "shield_face") -> Node3D:
	var shield := Node3D.new()
	shield.name = "Shield"
	shield.position = pos
	shield.rotation = rot
	parent.add_child(shield)
	_box(shield, "Board", Vector3.ZERO, Vector3(0.54, 0.72, 0.05),
		PixelMaterials.named(face))
	_box(shield, "RimTop", Vector3(0, 0.37, 0), Vector3(0.58, 0.05, 0.07),
		PixelMaterials.named("gold"))
	_box(shield, "Point", Vector3(0, -0.44, 0), Vector3(0.3, 0.18, 0.05),
		PixelMaterials.named(face), Vector3(0, 0, deg_to_rad(45)))
	return shield


static func _helmet(parent: Node, y: float, plume: Color, dark: bool = false) -> void:
	var steel := _armor(Color(0.55, 0.57, 0.66) if dark else Color.WHITE)
	_sphere(parent, "HelmetDome", Vector3(0, y + 0.06, 0), 0.27, steel,
		Vector3(1, 1.12, 1))
	_cyl(parent, "HelmetSkirt", Vector3(0, y - 0.14, 0), 0.28, 0.22, steel, 0.24)
	# Visor slit + breathing holes + nasal guard.
	_box(parent, "Visor", Vector3(0, y + 0.02, -0.245), Vector3(0.34, 0.055, 0.05),
		_flat(Color(0.04, 0.04, 0.06)))
	for i in 3:
		_box(parent, "Breath", Vector3(-0.09 + i * 0.09, y - 0.13, -0.255),
			Vector3(0.035, 0.09, 0.04), _flat(Color(0.04, 0.04, 0.06)))
	_box(parent, "Nasal", Vector3(0, y - 0.06, -0.27), Vector3(0.06, 0.24, 0.04), steel)
	_box(parent, "BrowBand", Vector3(0, y + 0.13, -0.2), Vector3(0.42, 0.06, 0.16),
		PixelMaterials.named("gold"))
	# Plume fin front-to-back.
	_box(parent, "Plume", Vector3(0, y + 0.36, 0.02), Vector3(0.07, 0.22, 0.52),
		_flat(plume))
	_box(parent, "PlumeTip", Vector3(0, y + 0.3, 0.3), Vector3(0.06, 0.3, 0.14),
		_flat(plume.darkened(0.15)), Vector3(deg_to_rad(24), 0, 0))


static func _head(parent: Node, y: float, skin: Color, hair: Color,
		beard: bool = false) -> void:
	_sphere(parent, "Head", Vector3(0, y, 0), 0.26, _flat(skin))
	_sphere(parent, "Hair", Vector3(0, y + 0.09, 0.05), 0.27, _flat(hair),
		Vector3(1, 0.82, 1))
	_box(parent, "HairBack", Vector3(0, y - 0.12, 0.2), Vector3(0.42, 0.42, 0.14),
		_flat(hair))
	for side in [-1.0, 1.0]:
		_sphere(parent, "Eye", Vector3(side * 0.095, y + 0.02, -0.235), 0.032,
			_flat(Color(0.05, 0.05, 0.08)))
	_box(parent, "Nose", Vector3(0, y - 0.05, -0.26), Vector3(0.07, 0.1, 0.06),
		_flat(skin.darkened(0.08)))
	if beard:
		_cyl(parent, "Beard", Vector3(0, y - 0.34, -0.14), 0.2, 0.55,
			_flat(Color(0.88, 0.88, 0.9)), 0.05, Vector3(deg_to_rad(-8), 0, 0))


static func _crown(parent: Node, y: float, radius: float = 0.24) -> void:
	_cyl(parent, "CrownBand", Vector3(0, y, 0), radius, 0.13,
		PixelMaterials.named("gold"), radius * 0.92, Vector3.ZERO, 12)
	for i in 6:
		var angle := TAU * float(i) / 6.0
		var pos := Vector3(cos(angle) * radius * 0.92, y + 0.14, sin(angle) * radius * 0.92)
		_cyl(parent, "CrownSpike", pos, 0.045, 0.2, PixelMaterials.named("gold"), 0.005)
		_sphere(parent, "CrownGem", pos + Vector3(0, 0.12, 0), 0.035,
			_flat(Color(0.85, 0.15, 0.25) if i % 2 == 0 else Color(0.2, 0.5, 0.95), 0.7))


## Full plate knight with animation pivots. Used for the player
## (TPP), throne guards and (dark variant) fortress sentries.
## opts: plume, tabard (bool), spear (bool), dark (bool), scale
static func build_knight(parent: Node, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * float(opts.get("scale", 1.0))
	parent.add_child(root)
	var dark: bool = opts.get("dark", false)
	var plume: Color = opts.get("plume", RED)
	var steel := _armor(Color(0.5, 0.52, 0.62) if dark else Color.WHITE)

	# Legs on hip pivots for the walk cycle.
	for side_name in ["LegL", "LegR"]:
		var side := -1.0 if side_name == "LegL" else 1.0
		var leg := Node3D.new()
		leg.name = side_name
		leg.position = Vector3(side * 0.17, 0.98, 0)
		root.add_child(leg)
		_cyl(leg, "Thigh", Vector3(0, -0.26, 0), 0.14, 0.52, steel)
		_sphere(leg, "Knee", Vector3(0, -0.52, -0.05), 0.13, steel)
		_cyl(leg, "Shin", Vector3(0, -0.74, 0), 0.115, 0.46, steel)
		_box(leg, "Boot", Vector3(0, -0.95, -0.07), Vector3(0.17, 0.11, 0.34),
			_flat(LEATHER.darkened(0.2)))
	# Faulds (skirt of plates) + tabard panels front/back.
	_cyl(root, "Faulds", Vector3(0, 1.02, 0), 0.37, 0.3, steel, 0.31)
	if opts.get("tabard", true):
		_box(root, "TabardFront", Vector3(0, 0.78, -0.3), Vector3(0.42, 0.62, 0.045),
			PixelMaterials.named("tabard"), Vector3(deg_to_rad(6), 0, 0))
		_box(root, "TabardBack", Vector3(0, 0.78, 0.3), Vector3(0.42, 0.62, 0.045),
			PixelMaterials.named("tabard"), Vector3(deg_to_rad(-6), 0, 0))
	# Torso: breastplate, chest tabard, belt, back plate.
	_box(root, "Breastplate", Vector3(0, 1.38, 0), Vector3(0.62, 0.62, 0.42), steel)
	_box(root, "ChestRidge", Vector3(0, 1.4, -0.23), Vector3(0.14, 0.56, 0.06), steel)
	if opts.get("tabard", true):
		_box(root, "TabardChest", Vector3(0, 1.36, -0.245), Vector3(0.44, 0.6, 0.03),
			PixelMaterials.named("tabard"))
	_box(root, "Belt", Vector3(0, 1.1, 0), Vector3(0.64, 0.11, 0.44), _flat(LEATHER))
	_box(root, "Buckle", Vector3(0, 1.1, -0.24), Vector3(0.14, 0.1, 0.03),
		PixelMaterials.named("gold"))
	# Cape for guards / dark knights.
	if opts.get("cape", false):
		_box(root, "Cape", Vector3(0, 1.05, 0.3), Vector3(0.66, 1.25, 0.05),
			_flat(Color(0.45, 0.07, 0.1) if not dark else Color(0.16, 0.1, 0.28)),
			Vector3(deg_to_rad(-7), 0, 0))
	# Arms on shoulder pivots; pauldrons stay with the torso.
	for side_name in ["ArmL", "ArmR"]:
		var side := -1.0 if side_name == "ArmL" else 1.0
		_sphere(root, "Pauldron", Vector3(side * 0.42, 1.62, 0), 0.21, steel,
			Vector3(1, 0.85, 1))
		_box(root, "PauldronTrim", Vector3(side * 0.42, 1.52, 0),
			Vector3(0.4, 0.06, 0.4), PixelMaterials.named("gold"))
		var arm := Node3D.new()
		arm.name = side_name
		arm.position = Vector3(side * 0.44, 1.56, 0)
		arm.rotation.z = side * deg_to_rad(7)
		root.add_child(arm)
		_cyl(arm, "UpperArm", Vector3(0, -0.24, 0), 0.115, 0.48, steel)
		_sphere(arm, "Elbow", Vector3(0, -0.48, 0), 0.105, steel)
		_cyl(arm, "Forearm", Vector3(0, -0.68, 0), 0.1, 0.42, steel)
		_sphere(arm, "Gauntlet", Vector3(0, -0.93, 0), 0.11, steel,
			Vector3(0.9, 1.15, 0.9))
	var arm_r := root.get_node("ArmR")
	var arm_l := root.get_node("ArmL")
	if opts.get("spear", false):
		_cyl(arm_r, "SpearShaft", Vector3(0, -0.2, -0.05), 0.035, 2.6,
			PixelMaterials.named("wood_planks"))
		_cyl(arm_r, "SpearTip", Vector3(0, 1.28, -0.05), 0.07, 0.42, steel, 0.005)
		_box(arm_r, "SpearPennant", Vector3(0.14, 1.02, -0.05),
			Vector3(0.3, 0.16, 0.02), _flat(RED))
	elif opts.get("sword_in_hand", true):
		_sword(arm_r, Vector3(0, -0.95, -0.04), Vector3(deg_to_rad(-14), 0, 0))
	if opts.get("shield", true):
		_shield(arm_l, Vector3(-0.16, -0.72, -0.12), Vector3(0, deg_to_rad(18), 0))
	_helmet(root, 1.86, plume, dark)
	return root


## Villager / elder with tunic or robe, hair, optional beard+staff.
static func build_villager(parent: Node, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var tunic: Color = opts.get("tunic", Color(0.5, 0.38, 0.66))
	var hair: Color = opts.get("hair", Color(0.35, 0.22, 0.12))
	var robe: bool = opts.get("robe", false)
	if robe:
		_cyl(root, "Robe", Vector3(0, 0.62, 0), 0.46, 1.24, _flat(tunic), 0.3)
	else:
		for side in [-1.0, 1.0]:
			_cyl(root, "Leg", Vector3(side * 0.16, 0.42, 0), 0.13, 0.84,
				_flat(Color(0.38, 0.3, 0.22)))
			_box(root, "Shoe", Vector3(side * 0.16, 0.05, -0.06),
				Vector3(0.16, 0.1, 0.3), _flat(LEATHER.darkened(0.25)))
		_cyl(root, "TunicSkirt", Vector3(0, 0.92, 0), 0.4, 0.42, _flat(tunic), 0.32)
	_box(root, "Torso", Vector3(0, 1.32, 0), Vector3(0.56, 0.58, 0.38), _flat(tunic))
	_box(root, "Belt", Vector3(0, 1.08, 0), Vector3(0.58, 0.1, 0.4), _flat(LEATHER))
	_box(root, "Collar", Vector3(0, 1.6, 0), Vector3(0.4, 0.1, 0.3),
		_flat(tunic.lightened(0.25)))
	if opts.get("apron", false):
		_box(root, "Apron", Vector3(0, 1.05, -0.22), Vector3(0.44, 0.85, 0.04),
			_flat(Color(0.94, 0.9, 0.8)))
	for side_name in ["ArmL", "ArmR"]:
		var side := -1.0 if side_name == "ArmL" else 1.0
		var arm := Node3D.new()
		arm.name = side_name
		arm.position = Vector3(side * 0.36, 1.52, 0)
		arm.rotation.z = side * deg_to_rad(10)
		root.add_child(arm)
		_cyl(arm, "Sleeve", Vector3(0, -0.22, 0), 0.11, 0.44, _flat(tunic))
		_cyl(arm, "Forearm", Vector3(0, -0.58, 0), 0.085, 0.36, _flat(SKIN))
		_sphere(arm, "Hand", Vector3(0, -0.82, 0), 0.09, _flat(SKIN))
	if opts.get("staff", false):
		var arm_r := root.get_node("ArmR")
		_cyl(arm_r, "Staff", Vector3(0.05, -0.5, -0.08), 0.035, 1.9,
			PixelMaterials.named("wood_planks"))
		_sphere(arm_r, "StaffGem", Vector3(0.05, 0.5, -0.08), 0.09,
			_flat(Color(0.4, 0.8, 1.0), 1.4))
	if opts.get("basket", false):
		var arm_l := root.get_node("ArmL")
		_cyl(arm_l, "Basket", Vector3(-0.12, -0.95, -0.1), 0.24, 0.3,
			PixelMaterials.named("wood_planks"), 0.3)
		for i in 3:
			_sphere(arm_l, "Bread", Vector3(-0.2 + i * 0.14, -0.78, -0.1), 0.09,
				_flat(Color(0.85, 0.62, 0.34)), Vector3(1.3, 0.8, 0.9))
	_head(root, 1.86, SKIN, hair, opts.get("beard", false))
	if opts.get("hat", false):
		_cyl(root, "HatBrim", Vector3(0, 2.02, 0), 0.4, 0.05, _flat(Color(0.8, 0.66, 0.36)))
		_cyl(root, "HatTop", Vector3(0, 2.18, 0), 0.24, 0.28, _flat(Color(0.8, 0.66, 0.36)), 0.18)
	return root


static func build_princess(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var dress := Color(0.94, 0.5, 0.68)
	_cyl(root, "Dress", Vector3(0, 0.58, 0), 0.58, 1.16, _flat(dress), 0.24, Vector3.ZERO, 14)
	_cyl(root, "DressTrim", Vector3(0, 0.1, 0), 0.6, 0.16,
		PixelMaterials.named("gold"), 0.55, Vector3.ZERO, 14)
	_box(root, "Bodice", Vector3(0, 1.32, 0), Vector3(0.46, 0.5, 0.34),
		_flat(dress.darkened(0.12)))
	_box(root, "Sash", Vector3(0, 1.14, 0), Vector3(0.5, 0.1, 0.38),
		PixelMaterials.named("gold"))
	for side_name in ["ArmL", "ArmR"]:
		var side := -1.0 if side_name == "ArmL" else 1.0
		var arm := Node3D.new()
		arm.name = side_name
		arm.position = Vector3(side * 0.3, 1.5, 0)
		arm.rotation.z = side * deg_to_rad(16)
		root.add_child(arm)
		_sphere(arm, "PuffSleeve", Vector3(0, -0.08, 0), 0.14, _flat(dress.lightened(0.2)))
		_cyl(arm, "Arm", Vector3(0, -0.42, 0), 0.075, 0.55, _flat(SKIN))
		_sphere(arm, "Hand", Vector3(0, -0.74, 0), 0.08, _flat(SKIN))
	_head(root, 1.84, SKIN, Color(0.95, 0.78, 0.35))
	_box(root, "HairLong", Vector3(0, 1.35, 0.24), Vector3(0.44, 0.95, 0.14),
		_flat(Color(0.95, 0.78, 0.35)))
	_crown(root, 2.08, 0.22)
	_sphere(root, "NecklaceGem", Vector3(0, 1.52, -0.2), 0.06,
		_flat(Color(0.3, 0.7, 1.0), 1.0))
	return root


## Goblin raider: green skin, dark armour, glowing eyes, club.
static func build_enemy(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * 0.92
	parent.add_child(root)
	var skin := Color(0.45, 0.66, 0.36)
	var dark_steel := _armor(Color(0.42, 0.44, 0.52))
	for side_name in ["LegL", "LegR"]:
		var side := -1.0 if side_name == "LegL" else 1.0
		var leg := Node3D.new()
		leg.name = side_name
		leg.position = Vector3(side * 0.17, 0.92, 0)
		root.add_child(leg)
		_cyl(leg, "Leg", Vector3(0, -0.42, 0), 0.13, 0.84, _flat(skin.darkened(0.15)))
		_box(leg, "Boot", Vector3(0, -0.87, -0.06), Vector3(0.17, 0.12, 0.32),
			_flat(LEATHER.darkened(0.3)))
	_cyl(root, "Loincloth", Vector3(0, 0.98, 0), 0.38, 0.34, _flat(LEATHER), 0.32)
	_box(root, "Breastplate", Vector3(0, 1.34, 0), Vector3(0.6, 0.58, 0.42), dark_steel)
	_box(root, "ChestMark", Vector3(0, 1.38, -0.23), Vector3(0.3, 0.3, 0.03),
		_flat(Color(0.7, 0.15, 0.12)), Vector3(0, 0, deg_to_rad(45)))
	for side_name in ["ArmL", "ArmR"]:
		var side := -1.0 if side_name == "ArmL" else 1.0
		_sphere(root, "Pauldron", Vector3(side * 0.4, 1.56, 0), 0.19, dark_steel,
			Vector3(1, 0.85, 1))
		_cyl(root, "Spike", Vector3(side * 0.44, 1.78, 0), 0.05, 0.26,
			_flat(Color(0.9, 0.86, 0.76)), 0.005)
		var arm := Node3D.new()
		arm.name = side_name
		arm.position = Vector3(side * 0.42, 1.5, 0)
		arm.rotation.z = side * deg_to_rad(12)
		root.add_child(arm)
		_cyl(arm, "Arm", Vector3(0, -0.36, 0), 0.11, 0.72, _flat(skin))
		_sphere(arm, "Hand", Vector3(0, -0.76, 0), 0.1, _flat(skin))
	var arm_r := root.get_node("ArmR")
	_cyl(arm_r, "Club", Vector3(0, -1.0, -0.05), 0.09, 0.85,
		PixelMaterials.named("wood_planks"), 0.13, Vector3(deg_to_rad(16), 0, 0))
	_sphere(root, "Head", Vector3(0, 1.82, 0), 0.27, _flat(skin))
	for side in [-1.0, 1.0]:
		var ear := _cyl(root, "Ear", Vector3(side * 0.36, 1.9, 0), 0.07, 0.34,
			_flat(skin), 0.005)
		ear.rotation.z = side * deg_to_rad(-72)
		_sphere(root, "GlowEye", Vector3(side * 0.1, 1.86, -0.24), 0.04,
			_flat(Color(1.0, 0.55, 0.1), 2.2))
	_box(root, "Brow", Vector3(0, 1.96, -0.22), Vector3(0.36, 0.08, 0.08),
		_flat(skin.darkened(0.3)))
	_box(root, "Jaw", Vector3(0, 1.62, -0.14), Vector3(0.32, 0.14, 0.24),
		_flat(skin.darkened(0.12)))
	for i in 3:
		_cyl(root, "Tusk", Vector3(-0.1 + i * 0.1, 1.72, -0.26), 0.028, 0.12,
			_flat(Color(0.95, 0.92, 0.82)), 0.004)
	_cyl(root, "Mohawk", Vector3(0, 2.1, 0), 0.16, 0.22, _flat(Color(0.16, 0.12, 0.2)),
		0.05, Vector3.ZERO, 8)
	return root


## The Demon King: much bigger, horned crown, glowing orange eyes,
## spiked dark armour, cape and greatsword (nod to the surreal
## reference, kept stylised low-poly).
static func build_demon_king(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * 1.5
	parent.add_child(root)
	var skin := Color(0.62, 0.24, 0.3)
	var dark_steel := _armor(Color(0.34, 0.3, 0.44))
	for side_name in ["LegL", "LegR"]:
		var side := -1.0 if side_name == "LegL" else 1.0
		var leg := Node3D.new()
		leg.name = side_name
		leg.position = Vector3(side * 0.2, 1.0, 0)
		root.add_child(leg)
		_cyl(leg, "Leg", Vector3(0, -0.44, 0), 0.16, 0.88, dark_steel)
		_box(leg, "Boot", Vector3(0, -0.93, -0.08), Vector3(0.2, 0.13, 0.4),
			_flat(Color(0.14, 0.1, 0.18)))
	_cyl(root, "Faulds", Vector3(0, 1.06, 0), 0.44, 0.34, dark_steel, 0.36)
	_box(root, "Breastplate", Vector3(0, 1.46, 0), Vector3(0.78, 0.72, 0.5), dark_steel)
	_diamond_chest(root)
	_box(root, "Cape", Vector3(0, 1.1, 0.36), Vector3(0.9, 1.7, 0.06),
		_flat(Color(0.3, 0.06, 0.34)), Vector3(deg_to_rad(-8), 0, 0))
	for side_name in ["ArmL", "ArmR"]:
		var side := -1.0 if side_name == "ArmL" else 1.0
		_sphere(root, "Pauldron", Vector3(side * 0.52, 1.74, 0), 0.27, dark_steel,
			Vector3(1, 0.85, 1))
		for spike in 3:
			_cyl(root, "PauldronSpike",
				Vector3(side * (0.42 + spike * 0.13), 1.98, -0.1 + spike * 0.1),
				0.05, 0.34, _flat(Color(0.92, 0.86, 0.72)), 0.005)
		var arm := Node3D.new()
		arm.name = side_name
		arm.position = Vector3(side * 0.54, 1.66, 0)
		arm.rotation.z = side * deg_to_rad(10)
		root.add_child(arm)
		_cyl(arm, "Arm", Vector3(0, -0.42, 0), 0.15, 0.84, _flat(skin))
		_sphere(arm, "ClawHand", Vector3(0, -0.9, 0), 0.14, _flat(skin))
		for claw in 3:
			_cyl(arm, "Claw", Vector3(-0.08 + claw * 0.08, -1.06, -0.04), 0.025,
				0.18, _flat(Color(0.95, 0.9, 0.8)), 0.004)
	var arm_r := root.get_node("ArmR")
	_sword(arm_r, Vector3(0, -0.92, -0.06), Vector3(deg_to_rad(-10), 0, 0), 1.35,
		Color(0.55, 0.5, 0.7))
	# Head: red skin, glowing eyes, fangs, horned crown.
	_sphere(root, "Head", Vector3(0, 2.06, 0), 0.31, _flat(skin))
	_box(root, "Jaw", Vector3(0, 1.84, -0.16), Vector3(0.38, 0.18, 0.3),
		_flat(skin.darkened(0.15)))
	for side in [-1.0, 1.0]:
		_sphere(root, "GlowEye", Vector3(side * 0.12, 2.12, -0.28), 0.055,
			_flat(Color(1.0, 0.6, 0.08), 3.0))
		var brow := _box(root, "Brow", Vector3(side * 0.13, 2.24, -0.26),
			Vector3(0.22, 0.07, 0.07), _flat(Color(0.12, 0.08, 0.16)))
		brow.rotation.z = side * deg_to_rad(24)
		# Curved horn: two cone segments sweeping up/out.
		var horn_base := _cyl(root, "Horn", Vector3(side * 0.34, 2.34, 0), 0.1,
			0.55, _flat(Color(0.92, 0.86, 0.72)), 0.05)
		horn_base.rotation.z = side * deg_to_rad(-38)
		var horn_tip := _cyl(root, "HornTip", Vector3(side * 0.56, 2.66, 0), 0.05,
			0.45, _flat(Color(0.92, 0.86, 0.72)), 0.004)
		horn_tip.rotation.z = side * deg_to_rad(-12)
	for i in 4:
		_cyl(root, "Fang", Vector3(-0.13 + i * 0.09, 1.9, -0.3), 0.03, 0.14,
			_flat(Color(0.97, 0.94, 0.86)), 0.004, Vector3(deg_to_rad(180), 0, 0))
	_crown(root, 2.36, 0.27)
	return root


static func _diamond_chest(root: Node) -> void:
	_box(root, "ChestGem", Vector3(0, 1.52, -0.27), Vector3(0.24, 0.24, 0.05),
		_flat(Color(1.0, 0.45, 0.08), 2.0), Vector3(0, 0, deg_to_rad(45)))
	_box(root, "ChestTrim", Vector3(0, 1.78, -0.26), Vector3(0.7, 0.07, 0.04),
		PixelMaterials.named("gold"))


## Seated king for the throne (legs forward, arms on rests).
static func build_king(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var robe := Color(0.5, 0.08, 0.22)
	_cyl(root, "RobeSkirt", Vector3(0, 0.34, -0.18), 0.52, 0.72, _flat(robe), 0.34,
		Vector3.ZERO, 14)
	_box(root, "Torso", Vector3(0, 0.92, 0), Vector3(0.62, 0.66, 0.44), _flat(robe))
	_box(root, "ChestPanel", Vector3(0, 0.94, -0.24), Vector3(0.4, 0.58, 0.04),
		PixelMaterials.named("tabard"))
	_box(root, "Belt", Vector3(0, 0.64, 0), Vector3(0.64, 0.12, 0.46),
		PixelMaterials.named("gold"))
	_box(root, "Cape", Vector3(0, 0.78, 0.3), Vector3(0.78, 1.35, 0.06),
		_flat(Color(0.62, 0.1, 0.16)), Vector3(deg_to_rad(-6), 0, 0))
	for side in [-1.0, 1.0]:
		# Thigh forward, shin down, shoe.
		_cyl(root, "Thigh", Vector3(side * 0.2, 0.42, -0.42), 0.14, 0.55,
			_flat(robe.darkened(0.1)), -1.0, Vector3(deg_to_rad(90), 0, 0))
		_cyl(root, "Shin", Vector3(side * 0.2, 0.18, -0.66), 0.11, 0.4,
			_flat(Color(0.3, 0.22, 0.16)))
		_box(root, "Shoe", Vector3(side * 0.2, 0.04, -0.76),
			Vector3(0.16, 0.09, 0.32), _flat(LEATHER.darkened(0.2)))
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(side * 0.4, 1.16, 0)
		arm.rotation = Vector3(deg_to_rad(-38), 0, side * deg_to_rad(14))
		root.add_child(arm)
		_cyl(arm, "Sleeve", Vector3(0, -0.24, 0), 0.13, 0.48, _flat(robe))
		_cyl(arm, "Forearm", Vector3(0, -0.58, 0), 0.09, 0.36, _flat(SKIN))
		_sphere(arm, "Hand", Vector3(0, -0.82, 0), 0.095, _flat(SKIN))
	_head(root, 1.5, SKIN, Color(0.85, 0.85, 0.88), true)
	_crown(root, 1.74, 0.26)
	return root


## FPP hand + forearm with sleeve, gripping at the pivot origin.
## side: +1 right (sword), -1 left (shield).
static func build_hand(parent: Node, side: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Hand"
	parent.add_child(root)
	# Forearm angling back toward the camera, sleeve + gauntlet cuff.
	var forearm := _cyl(root, "Forearm", Vector3(side * 0.06, -0.14, 0.24), 0.075,
		0.52, _flat(SKIN))
	forearm.rotation = Vector3(deg_to_rad(72), 0, side * deg_to_rad(-14))
	var sleeve := _cyl(root, "Sleeve", Vector3(side * 0.1, -0.24, 0.42), 0.105,
		0.34, _flat(Color(0.24, 0.3, 0.52)))
	sleeve.rotation = Vector3(deg_to_rad(72), 0, side * deg_to_rad(-14))
	var cuff := _cyl(root, "Cuff", Vector3(side * 0.075, -0.17, 0.33), 0.095,
		0.09, _armor())
	cuff.rotation = Vector3(deg_to_rad(72), 0, side * deg_to_rad(-14))
	# Palm + curled fingers around the grip + thumb.
	_sphere(root, "Palm", Vector3(0, -0.02, 0.02), 0.065, _flat(SKIN.darkened(0.12)),
		Vector3(0.95, 1.1, 0.95))
	for i in 4:
		var finger := _cyl(root, "Finger",
			Vector3(-0.045 + i * 0.03, -0.055 + i * 0.012, -0.045), 0.021, 0.11,
			_flat(SKIN.darkened(0.05)))
		finger.rotation = Vector3(deg_to_rad(96), 0, deg_to_rad(90))
	var thumb := _cyl(root, "Thumb", Vector3(side * 0.07, 0.03, -0.03), 0.024,
		0.11, _flat(SKIN))
	thumb.rotation = Vector3(deg_to_rad(40), 0, side * deg_to_rad(48))
	return root
