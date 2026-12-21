class_name CharacterVisuals
extends RefCounted
## CharacterVisuals — rounded, human-proportioned characters (v0.3).
##
## Playtest feedback was blunt: no boxy/square people, a real knight.
## Every character is now built only from rounded forms — ellipsoids,
## capsules, tapered cylinders, cones and tori — with joint spheres
## at shoulders/elbows/knees, tapered limbs, gauntlets with fingers,
## boots, belts and shaped cloth. There is no BoxMesh anywhere in
## this file (a headless test enforces it). Proportions are roughly
## seven heads tall; the player knight exposes arm/leg pivots so
## player.gd animates walk/attack/block procedurally in TPP.

const SKIN := Color(0.92, 0.7, 0.54)
const STEEL := Color(0.78, 0.82, 0.88)
const GOLD := Color(0.94, 0.74, 0.3)
const RED := Color(0.68, 0.12, 0.16)
const LEATHER := Color(0.42, 0.27, 0.15)
const DARK := Color(0.05, 0.05, 0.08)


# ------------------------------------------------------------------
# Rounded primitive helpers
# ------------------------------------------------------------------

static func _sphere(parent: Node, node_name: String, pos: Vector3, radius: float,
		material: Material, scale_vec: Vector3 = Vector3.ONE,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 10
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scale_vec
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _capsule(parent: Node, node_name: String, pos: Vector3, radius: float,
		height: float, material: Material, rot: Vector3 = Vector3.ZERO,
		scale_vec: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = maxf(height, radius * 2.0)
	mesh.radial_segments = 12
	mesh.rings = 6
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.scale = scale_vec
	parent.add_child(mi)
	return mi


## Tapered cylinder: radius is the BOTTOM radius, top_radius the top.
static func _cyl(parent: Node, node_name: String, pos: Vector3, radius: float,
		height: float, material: Material, top_radius: float = -1.0,
		rot: Vector3 = Vector3.ZERO, segments: int = 14,
		scale_vec: Vector3 = Vector3.ONE) -> MeshInstance3D:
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
	mi.scale = scale_vec
	parent.add_child(mi)
	return mi


static func _torus(parent: Node, node_name: String, pos: Vector3,
		inner_radius: float, outer_radius: float, material: Material,
		rot: Vector3 = Vector3(deg_to_rad(90), 0, 0),
		scale_vec: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner_radius
	mesh.outer_radius = outer_radius
	mesh.rings = 20
	mesh.ring_segments = 10
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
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


# ------------------------------------------------------------------
# Weapons (rounded: diamond-section blade, curved shield)
# ------------------------------------------------------------------

## Visible weapon-tier styling: [blade length, tint, glow].
static func weapon_style(tier: int) -> Array:
	match clampi(tier, 0, 4):
		0: return [0.78, Color(0.68, 0.72, 0.78), 0.0]
		1: return [0.85, Color(0.82, 0.84, 0.88), 0.0]
		2: return [0.92, Color(0.95, 0.98, 1.05), 0.0]
		3: return [0.98, Color(1.05, 0.95, 0.72), 0.35]
		_: return [1.04, Color(1.25, 0.62, 0.3), 1.4]


static func build_sword_tier(parent: Node, pos: Vector3, rot: Vector3,
		tier: int) -> Node3D:
	var style := weapon_style(tier)
	return build_sword(parent, pos, rot, float(style[0]), style[1],
		float(style[2]))


static func build_sword(parent: Node, pos: Vector3, rot: Vector3,
		blade_len: float = 0.85, blade_tint: Color = Color.WHITE,
		glow: float = 0.0) -> Node3D:
	var sword := Node3D.new()
	sword.name = "Sword"
	sword.position = pos
	sword.rotation = rot
	parent.add_child(sword)
	# Solid metallic blade material (not the textured armour
	# material, which read thin/translucent in FPP): high
	# metallic, low roughness, faint self-emission for a crisp
	# silhouette against bright ground.
	var steel := StandardMaterial3D.new()
	steel.albedo_color = blade_tint
	steel.metallic = 0.85
	steel.roughness = 0.28
	steel.emission_enabled = true
	steel.emission = blade_tint
	steel.emission_energy_multiplier = 0.16 + glow
	# Diamond cross-section blade (4-sided tapered cylinder, flattened).
	var blade := _cyl(sword, "Blade", Vector3(0, blade_len * 0.5 + 0.07, 0),
		0.1, blade_len, steel, 0.062, Vector3(0, deg_to_rad(45), 0), 4)
	blade.scale = Vector3(1.0, 1.0, 0.5)
	var tip := _cyl(sword, "Tip", Vector3(0, blade_len + 0.16, 0),
		0.062, 0.19, steel, 0.002, Vector3(0, deg_to_rad(45), 0), 4)
	tip.scale = Vector3(1.0, 1.0, 0.5)
	# Fuller groove line down the blade.
	_capsule(sword, "Fuller", Vector3(0, blade_len * 0.48 + 0.07, -0.032),
		0.012, blade_len * 0.82, _flat(blade_tint.darkened(0.45)))
	# Curved crossguard with ball ends.
	var guard := _cyl(sword, "Guard", Vector3(0, 0.045, 0), 0.026, 0.3,
		PixelMaterials.named("gold"), 0.026, Vector3(0, 0, deg_to_rad(90)), 10)
	guard.scale = Vector3(1.0, 1.0, 0.75)
	for side in [-1.0, 1.0]:
		_sphere(sword, "GuardEnd", Vector3(side * 0.16, 0.045, 0), 0.037,
			PixelMaterials.named("gold"))
	# Leather grip with wrap rings + pommel.
	_cyl(sword, "Grip", Vector3(0, -0.09, 0), 0.031, 0.21, _flat(LEATHER),
		0.028, Vector3.ZERO, 12)
	for i in 4:
		_torus(sword, "GripWrap", Vector3(0, -0.165 + i * 0.05, 0),
			0.026, 0.037, _flat(LEATHER.darkened(0.3)))
	_sphere(sword, "Pommel", Vector3(0, -0.225, 0), 0.048,
		PixelMaterials.named("gold"), Vector3(1, 0.85, 1))
	return sword


static func build_shield(parent: Node, pos: Vector3, rot: Vector3,
		face: String = "shield_face") -> Node3D:
	var shield := Node3D.new()
	shield.name = "Shield"
	shield.position = pos
	shield.rotation = rot
	parent.add_child(shield)
	var board_mat := _flat(Color(0.15, 0.27, 0.6))
	var rim_mat := PixelMaterials.named("gold")
	# Rim plate: same heater outline, slightly larger, behind.
	var rim_top := _cyl(shield, "RimTop", Vector3(0, 0.17, 0.012), 0.325,
		0.36, rim_mat, 0.325, Vector3.ZERO, 20)
	rim_top.scale = Vector3(1.02, 1.0, 0.15)
	var rim_point := _cyl(shield, "RimPoint", Vector3(0, -0.24, 0.012),
		0.02, 0.46, rim_mat, 0.325, Vector3.ZERO, 20)
	rim_point.scale = Vector3(1.02, 1.0, 0.15)
	# Board: straight top section + tapered lower section to a
	# point (classic heater shield silhouette, flat faces).
	var board_top := _cyl(shield, "Board", Vector3(0, 0.17, -0.012), 0.3,
		0.36, board_mat, 0.3, Vector3.ZERO, 20)
	board_top.scale = Vector3(1.02, 1.0, 0.16)
	var board_point := _cyl(shield, "BoardPoint", Vector3(0, -0.24, -0.012),
		0.015, 0.46, board_mat, 0.3, Vector3.ZERO, 20)
	board_point.scale = Vector3(1.02, 1.0, 0.16)
	# Central boss + emblem cross on the face (-Z).
	_sphere(shield, "Boss", Vector3(0, 0.1, -0.07), 0.075,
		rim_mat, Vector3(1, 1, 0.55))
	_capsule(shield, "EmblemV", Vector3(0, 0.02, -0.065), 0.034, 0.52,
		_flat(Color(0.94, 0.78, 0.35)))
	_capsule(shield, "EmblemH", Vector3(0, 0.14, -0.065), 0.034, 0.36,
		_flat(Color(0.94, 0.78, 0.35)), Vector3(0, 0, deg_to_rad(90)))
	# Arm strap on the back.
	_torus(shield, "Strap", Vector3(0, 0.02, 0.09), 0.09, 0.13,
		_flat(LEATHER), Vector3(0, deg_to_rad(90), 0), Vector3(1, 1, 0.6))
	return shield


# ------------------------------------------------------------------
# Heads
# ------------------------------------------------------------------

static func _helmet(parent: Node, y: float, plume: Color, dark: bool = false) -> void:
	var steel := _armor(Color(0.55, 0.57, 0.66) if dark else Color.WHITE)
	# Rounded dome + face plate + flared skirt.
	_sphere(parent, "HelmetDome", Vector3(0, y + 0.03, 0), 0.185, steel,
		Vector3(0.94, 1.1, 1.0))
	_sphere(parent, "FacePlate", Vector3(0, y - 0.1, -0.045), 0.165, steel,
		Vector3(0.88, 1.05, 0.92))
	_cyl(parent, "HelmetSkirt", Vector3(0, y - 0.2, 0), 0.205, 0.2, steel, 0.165,
		Vector3.ZERO, 16, Vector3(1, 1, 0.96))
	# Visor slit, breath holes, nasal guard, brow band.
	_capsule(parent, "Visor", Vector3(0, y + 0.015, -0.168), 0.021, 0.24,
		_flat(DARK), Vector3(0, 0, deg_to_rad(90)), Vector3(1, 1, 0.6))
	for i in 3:
		_sphere(parent, "Breath", Vector3(-0.055 + i * 0.055, y - 0.115, -0.175),
			0.016, _flat(DARK), Vector3(1, 1.4, 0.6))
	_capsule(parent, "Nasal", Vector3(0, y - 0.07, -0.185), 0.024, 0.17, steel)
	_torus(parent, "BrowBand", Vector3(0, y + 0.095, 0), 0.155, 0.185,
		PixelMaterials.named("gold"), Vector3(deg_to_rad(90), 0, 0),
		Vector3(0.95, 1.0, 0.55))
	# Plume: overlapping flattened spheres in a front-to-back crest.
	for i in 6:
		var t := float(i) / 5.0
		var z := lerpf(-0.13, 0.2, t)
		var height := 0.24 + sin(t * PI) * 0.1
		_sphere(parent, "Plume", Vector3(0, y + height, z), 0.085,
			_flat(plume if i % 2 == 0 else plume.darkened(0.18)),
			Vector3(0.32, 1.25, 0.95), Vector3(deg_to_rad(18.0 * t), 0, 0))


static func _head(parent: Node, y: float, skin: Color, hair: Color,
		beard: bool = false, hair_long: bool = false) -> void:
	_sphere(parent, "Head", Vector3(0, y, 0), 0.148, _flat(skin),
		Vector3(0.92, 1.08, 0.98))
	_sphere(parent, "Jaw", Vector3(0, y - 0.1, -0.03), 0.105, _flat(skin),
		Vector3(0.85, 0.8, 0.9))
	# Hair cap swept back + side/back fall.
	_sphere(parent, "Hair", Vector3(0, y + 0.055, 0.035), 0.155, _flat(hair),
		Vector3(0.96, 0.92, 1.0))
	_capsule(parent, "HairBack", Vector3(0, y - (0.34 if hair_long else 0.16), 0.115),
		0.125, 0.72 if hair_long else 0.36, _flat(hair),
		Vector3(deg_to_rad(6), 0, 0), Vector3(1.05, 1, 0.55))
	for side in [-1.0, 1.0]:
		_sphere(parent, "Eye", Vector3(side * 0.052, y + 0.012, -0.132), 0.017,
			_flat(DARK))
		_sphere(parent, "Ear", Vector3(side * 0.135, y - 0.01, 0), 0.032,
			_flat(skin), Vector3(0.5, 1, 0.8))
		_capsule(parent, "Brow", Vector3(side * 0.052, y + 0.052, -0.13),
			0.011, 0.055, _flat(hair.darkened(0.2)),
			Vector3(0, 0, deg_to_rad(90)))
	_sphere(parent, "Nose", Vector3(0, y - 0.035, -0.145), 0.028,
		_flat(skin.darkened(0.07)), Vector3(0.8, 1.15, 0.9))
	_capsule(parent, "Mouth", Vector3(0, y - 0.095, -0.125), 0.01, 0.05,
		_flat(Color(0.62, 0.34, 0.3)), Vector3(0, 0, deg_to_rad(90)))
	if beard:
		_cyl(parent, "Beard", Vector3(0, y - 0.3, -0.075), 0.045, 0.46,
			_flat(Color(0.88, 0.88, 0.9)), 0.13,
			Vector3(deg_to_rad(-7), 0, 0), 12, Vector3(1.05, 1, 0.75))
		_sphere(parent, "Moustache", Vector3(0, y - 0.115, -0.125), 0.055,
			_flat(Color(0.88, 0.88, 0.9)), Vector3(1.5, 0.55, 0.7))


static func _crown(parent: Node, y: float, radius: float = 0.155) -> void:
	_cyl(parent, "CrownBand", Vector3(0, y, 0), radius, 0.085,
		PixelMaterials.named("gold"), radius * 0.94, Vector3.ZERO, 16)
	for i in 6:
		var angle := TAU * float(i) / 6.0
		var pos := Vector3(cos(angle) * radius * 0.94, y + 0.09,
			sin(angle) * radius * 0.94)
		_cyl(parent, "CrownSpike", pos, 0.03, 0.14,
			PixelMaterials.named("gold"), 0.004, Vector3.ZERO, 8)
		_sphere(parent, "CrownGem", pos + Vector3(0, 0.085, 0), 0.024,
			_flat(Color(0.85, 0.15, 0.25) if i % 2 == 0
				else Color(0.2, 0.5, 0.95), 0.7))


# ------------------------------------------------------------------
# Limbs
# ------------------------------------------------------------------

## Armoured arm on a shoulder pivot: pauldron is added by the caller.
## Returns the pivot; hand ends near (0, -0.8, 0).
static func _armored_arm(parent: Node, side_name: String, side: float,
		steel: Material) -> Node3D:
	var arm := Node3D.new()
	arm.name = side_name
	arm.position = Vector3(side * 0.4, 1.52, 0)
	arm.rotation.z = side * deg_to_rad(6)
	parent.add_child(arm)
	_capsule(arm, "UpperArm", Vector3(0, -0.19, 0), 0.092, 0.42, steel)
	_sphere(arm, "Elbow", Vector3(0, -0.4, 0.01), 0.082, steel)
	_cyl(arm, "Vambrace", Vector3(0, -0.58, 0), 0.072, 0.34, steel, 0.088,
		Vector3.ZERO, 14)
	_torus(arm, "Cuff", Vector3(0, -0.74, 0), 0.062, 0.09, steel)
	_gauntlet(arm, Vector3(0, -0.82, 0), steel)
	return arm


static func _gauntlet(parent: Node, pos: Vector3, steel: Material) -> void:
	_sphere(parent, "Gauntlet", pos, 0.082, steel, Vector3(0.88, 1.12, 0.95))
	for i in 4:
		_capsule(parent, "Finger",
			pos + Vector3(-0.045 + i * 0.03, -0.085, -0.028), 0.019, 0.085,
			steel, Vector3(deg_to_rad(58), 0, 0))
	_capsule(parent, "Thumb", pos + Vector3(0.07, -0.03, -0.04), 0.021, 0.08,
		steel, Vector3(deg_to_rad(35), 0, deg_to_rad(-42)))


static func _cloth_arm(parent: Node, side_name: String, side: float,
		sleeve: Color, skin: Color = SKIN, shoulder_y: float = 1.48,
		shoulder_x: float = 0.34) -> Node3D:
	var arm := Node3D.new()
	arm.name = side_name
	arm.position = Vector3(side * shoulder_x, shoulder_y, 0)
	arm.rotation.z = side * deg_to_rad(8)
	parent.add_child(arm)
	_capsule(arm, "Sleeve", Vector3(0, -0.18, 0), 0.088, 0.4, _flat(sleeve))
	_sphere(arm, "Elbow", Vector3(0, -0.38, 0), 0.068, _flat(sleeve))
	_capsule(arm, "Forearm", Vector3(0, -0.55, 0), 0.062, 0.36, _flat(skin))
	_sphere(arm, "Hand", Vector3(0, -0.76, 0), 0.068, _flat(skin),
		Vector3(0.85, 1.15, 0.9))
	for i in 4:
		_capsule(arm, "Finger",
			Vector3(-0.038 + i * 0.025, -0.845, -0.012), 0.014, 0.07,
			_flat(skin), Vector3(deg_to_rad(24), 0, 0))
	return arm


static func _armored_leg(parent: Node, side_name: String, side: float,
		steel: Material) -> Node3D:
	var leg := Node3D.new()
	leg.name = side_name
	leg.position = Vector3(side * 0.155, 0.96, 0)
	parent.add_child(leg)
	_capsule(leg, "Thigh", Vector3(0, -0.21, 0), 0.108, 0.46, steel)
	_sphere(leg, "Knee", Vector3(0, -0.45, -0.035), 0.092, steel)
	_cyl(leg, "Greave", Vector3(0, -0.68, 0), 0.068, 0.42, steel, 0.09,
		Vector3.ZERO, 14)
	# Sabaton boot: heel + long pointed toe.
	_sphere(leg, "Boot", Vector3(0, -0.915, -0.03), 0.085,
		_flat(LEATHER.darkened(0.15)), Vector3(0.95, 0.72, 1.5))
	var toe := _cyl(leg, "BootToe", Vector3(0, -0.93, -0.19), 0.012, 0.17,
		_flat(LEATHER.darkened(0.15)), 0.062,
		Vector3(deg_to_rad(-96), 0, 0), 10)
	toe.scale = Vector3(1.15, 1, 0.62)
	return leg


static func _cloth_leg(parent: Node, side: float, trousers: Color) -> void:
	var leg := Node3D.new()
	leg.name = "LegL" if side < 0 else "LegR"
	leg.position = Vector3(side * 0.14, 0.94, 0)
	parent.add_child(leg)
	_capsule(leg, "Thigh", Vector3(0, -0.22, 0), 0.098, 0.46, _flat(trousers))
	_sphere(leg, "Knee", Vector3(0, -0.46, -0.02), 0.078, _flat(trousers))
	_capsule(leg, "Shin", Vector3(0, -0.68, 0), 0.07, 0.42, _flat(trousers))
	_sphere(leg, "Shoe", Vector3(0, -0.905, -0.045), 0.078,
		_flat(LEATHER.darkened(0.25)), Vector3(0.95, 0.68, 1.55))


# ------------------------------------------------------------------
# Characters
# ------------------------------------------------------------------

## Full plate knight with animation pivots. Used for the player
## (TPP), throne guards and (dark variant) fortress sentries.
## opts: plume, tabard, spear, dark, cape, sword_in_hand, shield, scale
static func build_knight(parent: Node, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * float(opts.get("scale", 1.0))
	parent.add_child(root)
	var dark: bool = opts.get("dark", false)
	var plume: Color = opts.get("plume", RED)
	var armor_tier := int(opts.get("armor_tier", 3))
	var armor_tints := [Color(0.82, 0.7, 0.55), Color(0.74, 0.6, 0.46),
		Color(0.8, 0.83, 0.9), Color(1.02, 1.0, 0.95)]
	var steel := _armor(Color(0.5, 0.52, 0.62) if dark
		else armor_tints[clampi(armor_tier, 0, 3)])
	var tabard_mat := PixelMaterials.named("tabard")

	_armored_leg(root, "LegL", -1.0, steel)
	_armored_leg(root, "LegR", 1.0, steel)
	# Faulds: flared skirt of plates over the hips.
	_cyl(root, "Faulds", Vector3(0, 1.0, 0), 0.305, 0.28, steel, 0.245,
		Vector3.ZERO, 18, Vector3(1, 1, 0.8))
	_torus(root, "FauldRim", Vector3(0, 0.885, 0), 0.26, 0.315, steel,
		Vector3(deg_to_rad(90), 0, 0), Vector3(1, 0.8, 0.5))
	if opts.get("tabard", true):
		# Shaped cloth panels front/back, hanging between the legs.
		_capsule(root, "TabardFront", Vector3(0, 0.78, -0.205), 0.115, 0.62,
			tabard_mat, Vector3(deg_to_rad(5), 0, 0), Vector3(1.75, 1, 0.3))
		_capsule(root, "TabardBack", Vector3(0, 0.88, 0.21), 0.1, 0.46,
			tabard_mat, Vector3(deg_to_rad(-5), 0, 0), Vector3(1.25, 1, 0.3))
	# Breastplate: rounded ellipsoid torso, chest ridge, gorget.
	_sphere(root, "Breastplate", Vector3(0, 1.34, 0), 0.3, steel,
		Vector3(1.06, 1.16, 0.74))
	_capsule(root, "ChestRidge", Vector3(0, 1.36, -0.2), 0.045, 0.5, steel,
		Vector3.ZERO, Vector3(1, 1, 0.55))
	if opts.get("tabard", true):
		_capsule(root, "TabardChest", Vector3(0, 1.33, -0.185), 0.13, 0.58,
			tabard_mat, Vector3.ZERO, Vector3(1.7, 1, 0.34))
	_torus(root, "Belt", Vector3(0, 1.1, 0), 0.235, 0.3, _flat(LEATHER),
		Vector3(deg_to_rad(90), 0, 0), Vector3(1.06, 0.8, 0.62))
	_sphere(root, "Buckle", Vector3(0, 1.1, -0.245), 0.055,
		PixelMaterials.named("gold"), Vector3(1.25, 0.9, 0.45))
	_cyl(root, "Neck", Vector3(0, 1.62, 0), 0.085, 0.16, _flat(SKIN),
		-1.0, Vector3.ZERO, 12)
	_torus(root, "Gorget", Vector3(0, 1.585, 0), 0.13, 0.19, steel,
		Vector3(deg_to_rad(90), 0, 0), Vector3(1, 0.88, 0.6))
	if opts.get("cape", false):
		var cape_mat := _flat(Color(0.5, 0.09, 0.12) if not dark
			else Color(0.18, 0.12, 0.32))
		# Shoulder mantle the panels hang from.
		_sphere(root, "CapeMantle", Vector3(0, 1.56, 0.14), 0.23,
			cape_mat, Vector3(1.3, 0.52, 0.72))
		for side in [-1.0, 1.0]:
			# Split tapered panels ending above the knees
			# (hem ~y 0.78, knees at y 0.51) and offset back,
			# so thighs/shins/boots stay visible mid-stride.
			_capsule(root, "Cape", Vector3(side * 0.135, 1.16, 0.3),
				0.155, 0.76, cape_mat,
				Vector3(deg_to_rad(-9), 0, side * deg_to_rad(5)),
				Vector3(0.82, 1, 0.15))
			_sphere(root, "CapeClasp", Vector3(side * 0.17, 1.56, -0.17), 0.04,
				PixelMaterials.named("gold"))
	# Pauldrons: layered rounded shoulder plates.
	for side in [-1.0, 1.0]:
		_sphere(root, "Pauldron", Vector3(side * 0.39, 1.56, 0), 0.165, steel,
			Vector3(1.05, 0.88, 1.05))
		_torus(root, "PauldronLame", Vector3(side * 0.41, 1.455, 0),
			0.115, 0.16, steel, Vector3(deg_to_rad(90), 0, 0),
			Vector3(1, 1, 0.55))
		_sphere(root, "PauldronTrim", Vector3(side * 0.39, 1.66, 0), 0.1,
			PixelMaterials.named("gold"), Vector3(1.25, 0.4, 1.25))
	var arm_l := _armored_arm(root, "ArmL", -1.0, steel)
	var arm_r := _armored_arm(root, "ArmR", 1.0, steel)
	if opts.get("spear", false):
		_cyl(arm_r, "SpearShaft", Vector3(0, -0.35, -0.06), 0.028, 2.7,
			PixelMaterials.named("wood_planks"), -1.0, Vector3.ZERO, 10)
		_cyl(arm_r, "SpearTip", Vector3(0, 1.22, -0.06), 0.055, 0.44, steel,
			0.004, Vector3.ZERO, 10)
		_capsule(arm_r, "SpearPennant", Vector3(0.15, 0.92, -0.06), 0.07, 0.34,
			_flat(RED), Vector3(0, 0, deg_to_rad(90)), Vector3(1, 1, 0.18))
	elif opts.get("sword_in_hand", true):
		build_sword_tier(arm_r, Vector3(0, -0.84, -0.03),
			Vector3(deg_to_rad(-12), 0, 0), int(opts.get("weapon_tier", 1)))
	if opts.get("shield", true):
		build_shield(arm_l, Vector3(-0.15, -0.66, -0.13),
			Vector3(0, deg_to_rad(16), 0))
	_helmet(root, 1.78, plume, dark)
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
		_cyl(root, "Robe", Vector3(0, 0.58, 0), 0.42, 1.16, _flat(tunic), 0.235,
			Vector3.ZERO, 18, Vector3(1, 1, 0.86))
		_torus(root, "RobeHem", Vector3(0, 0.06, 0), 0.36, 0.43,
			_flat(tunic.darkened(0.2)), Vector3(deg_to_rad(90), 0, 0),
			Vector3(1, 0.86, 0.45))
	else:
		_cloth_leg(root, -1.0, Color(0.38, 0.3, 0.22))
		_cloth_leg(root, 1.0, Color(0.38, 0.3, 0.22))
		_cyl(root, "TunicSkirt", Vector3(0, 0.9, 0), 0.34, 0.4, _flat(tunic),
			0.26, Vector3.ZERO, 18, Vector3(1, 1, 0.82))
	# Rounded torso + shoulders + belt + collar.
	_sphere(root, "Torso", Vector3(0, 1.3, 0), 0.27, _flat(tunic),
		Vector3(1.02, 1.14, 0.74))
	_sphere(root, "Shoulders", Vector3(0, 1.5, 0), 0.24, _flat(tunic),
		Vector3(1.28, 0.62, 0.8))
	_torus(root, "Belt", Vector3(0, 1.08, 0), 0.21, 0.275, _flat(LEATHER),
		Vector3(deg_to_rad(90), 0, 0), Vector3(1.04, 0.8, 0.6))
	_sphere(root, "Buckle", Vector3(0, 1.08, -0.22), 0.045,
		PixelMaterials.named("gold"), Vector3(1.25, 0.9, 0.45))
	_torus(root, "Collar", Vector3(0, 1.57, 0), 0.1, 0.16,
		_flat(tunic.lightened(0.25)), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1, 0.9, 0.6))
	if opts.get("apron", false):
		_capsule(root, "Apron", Vector3(0, 1.02, -0.19), 0.13, 0.82,
			_flat(Color(0.94, 0.9, 0.8)), Vector3(deg_to_rad(4), 0, 0),
			Vector3(1.65, 1, 0.3))
	var arm_l := _cloth_arm(root, "ArmL", -1.0, tunic)
	var arm_r := _cloth_arm(root, "ArmR", 1.0, tunic)
	if opts.get("staff", false):
		_cyl(arm_r, "Staff", Vector3(0.04, -0.55, -0.07), 0.027, 1.95,
			PixelMaterials.named("wood_planks"), 0.02, Vector3.ZERO, 10)
		_sphere(arm_r, "StaffGem", Vector3(0.04, 0.48, -0.07), 0.07,
			_flat(Color(0.4, 0.8, 1.0), 1.4))
		_torus(arm_r, "StaffRing", Vector3(0.04, 0.38, -0.07), 0.045, 0.07,
			PixelMaterials.named("gold"))
	if opts.get("basket", false):
		_cyl(arm_l, "Basket", Vector3(-0.1, -0.92, -0.09), 0.17, 0.3,
			PixelMaterials.named("wood_planks"), 0.23, Vector3.ZERO, 14)
		_torus(arm_l, "BasketHandle", Vector3(-0.1, -0.72, -0.09), 0.14, 0.175,
			_flat(LEATHER), Vector3.ZERO, Vector3(1, 1, 0.5))
		for i in 3:
			_sphere(arm_l, "Bread", Vector3(-0.19 + i * 0.11, -0.76, -0.09),
				0.075, _flat(Color(0.85, 0.62, 0.34)), Vector3(1.35, 0.8, 0.9))
	_head(root, 1.78, SKIN, hair, opts.get("beard", false))
	if opts.get("hat", false):
		_cyl(root, "HatBrim", Vector3(0, 1.9, 0), 0.31, 0.035,
			_flat(Color(0.8, 0.66, 0.36)), -1.0, Vector3.ZERO, 18)
		_sphere(root, "HatTop", Vector3(0, 1.94, 0), 0.17,
			_flat(Color(0.8, 0.66, 0.36)), Vector3(1, 0.78, 1))
	return root


static func build_princess(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var dress := Color(0.94, 0.5, 0.68)
	# Layered gown: stacked tapered skirts with gold trim.
	_cyl(root, "Dress", Vector3(0, 0.52, 0), 0.52, 1.04, _flat(dress), 0.21,
		Vector3.ZERO, 20, Vector3(1, 1, 0.92))
	_cyl(root, "DressLayer", Vector3(0, 0.78, 0), 0.4, 0.55,
		_flat(dress.lightened(0.14)), 0.23, Vector3.ZERO, 20,
		Vector3(1, 1, 0.92))
	_torus(root, "DressTrim", Vector3(0, 0.07, 0), 0.46, 0.54,
		PixelMaterials.named("gold"), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1, 0.92, 0.4))
	_sphere(root, "Bodice", Vector3(0, 1.3, 0), 0.24,
		_flat(dress.darkened(0.12)), Vector3(0.94, 1.14, 0.72))
	_torus(root, "Sash", Vector3(0, 1.12, 0), 0.19, 0.25,
		PixelMaterials.named("gold"), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1, 0.82, 0.55))
	for side in [-1.0, 1.0]:
		_sphere(root, "PuffSleeve", Vector3(side * 0.27, 1.48, 0), 0.115,
			_flat(dress.lightened(0.22)))
	var arm_l := _cloth_arm(root, "ArmL", -1.0, dress.lightened(0.15),
		SKIN, 1.46, 0.27)
	var arm_r := _cloth_arm(root, "ArmR", 1.0, dress.lightened(0.15),
		SKIN, 1.46, 0.27)
	arm_l.rotation.z = deg_to_rad(-14)
	arm_r.rotation.z = deg_to_rad(14)
	_head(root, 1.76, SKIN, Color(0.95, 0.78, 0.35), false, true)
	_crown(root, 1.93, 0.135)
	_sphere(root, "NecklaceGem", Vector3(0, 1.5, -0.17), 0.045,
		_flat(Color(0.3, 0.7, 1.0), 1.0))
	return root


## Goblin raider: hunched, long arms, green skin, glowing eyes, club.
static func build_enemy(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * 0.92
	parent.add_child(root)
	var skin := Color(0.22, 0.38, 0.62)  # blue-dark goblin skin
	var dark_steel := _armor(Color(0.42, 0.44, 0.52))
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0 else "LegR"
		leg.position = Vector3(side * 0.15, 0.9, 0)
		root.add_child(leg)
		_capsule(leg, "Thigh", Vector3(0, -0.2, 0), 0.1, 0.44, _flat(skin.darkened(0.12)))
		_sphere(leg, "Knee", Vector3(0, -0.43, -0.03), 0.082, _flat(skin))
		_capsule(leg, "Shin", Vector3(0, -0.65, 0), 0.072, 0.4, _flat(skin))
		_sphere(leg, "Boot", Vector3(0, -0.875, -0.04), 0.08,
			_flat(LEATHER.darkened(0.3)), Vector3(0.95, 0.7, 1.5))
	_cyl(root, "Loincloth", Vector3(0, 0.96, 0), 0.32, 0.34, _flat(LEATHER),
		0.26, Vector3.ZERO, 16, Vector3(1, 1, 0.82))
	# Hunched torso leaning forward.
	var torso := Node3D.new()
	torso.name = "TorsoPivot"
	torso.position = Vector3(0, 1.02, 0)
	torso.rotation.x = deg_to_rad(-13)
	root.add_child(torso)
	_sphere(torso, "Breastplate", Vector3(0, 0.3, 0), 0.28, dark_steel,
		Vector3(1.05, 1.12, 0.76))
	_sphere(torso, "Belly", Vector3(0, 0.05, -0.08), 0.22, _flat(skin),
		Vector3(0.95, 0.9, 0.8))
	_sphere(torso, "ChestMark", Vector3(0, 0.34, -0.21), 0.11,
		_flat(Color(0.7, 0.15, 0.12)), Vector3(1, 1, 0.3),
		Vector3(0, 0, deg_to_rad(45)))
	for side in [-1.0, 1.0]:
		_sphere(torso, "Pauldron", Vector3(side * 0.36, 0.52, 0), 0.15,
			dark_steel, Vector3(1.05, 0.85, 1.05))
		_cyl(torso, "Spike", Vector3(side * 0.4, 0.72, 0), 0.04, 0.26,
			_flat(Color(0.9, 0.86, 0.76)), 0.004,
			Vector3(0, 0, side * deg_to_rad(-16)), 8)
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(side * 0.38, 0.46, 0)
		arm.rotation.z = side * deg_to_rad(11)
		torso.add_child(arm)
		_capsule(arm, "UpperArm", Vector3(0, -0.22, 0), 0.09, 0.48, _flat(skin))
		_sphere(arm, "Elbow", Vector3(0, -0.46, 0), 0.075, _flat(skin))
		_capsule(arm, "Forearm", Vector3(0, -0.66, 0), 0.078, 0.44, _flat(skin))
		_sphere(arm, "Hand", Vector3(0, -0.92, 0), 0.085, _flat(skin),
			Vector3(0.9, 1.15, 0.95))
		for i in 3:
			_cyl(arm, "Claw", Vector3(-0.04 + i * 0.04, -1.04, -0.02), 0.016,
				0.1, _flat(Color(0.92, 0.88, 0.76)), 0.003,
				Vector3(deg_to_rad(28), 0, 0), 7)
	var arm_r := torso.get_node("ArmR")
	_cyl(arm_r, "Club", Vector3(0, -1.12, -0.05), 0.105, 0.85,
		PixelMaterials.named("wood_planks"), 0.045,
		Vector3(deg_to_rad(14), 0, 0), 12)
	_sphere(arm_r, "ClubHead", Vector3(0, -1.5, -0.16), 0.13,
		PixelMaterials.named("wood_planks"), Vector3(1, 1.25, 1))
	# Head on the hunched torso.
	var head_y := 0.78
	_sphere(torso, "Head", Vector3(0, head_y, -0.04), 0.17, _flat(skin),
		Vector3(0.95, 1.02, 1.0))
	_sphere(torso, "Jaw", Vector3(0, head_y - 0.13, -0.1), 0.12,
		_flat(skin.darkened(0.12)), Vector3(0.9, 0.75, 0.95))
	for side in [-1.0, 1.0]:
		var ear := _cyl(torso, "Ear", Vector3(side * 0.24, head_y + 0.06, 0),
			0.05, 0.34, _flat(skin), 0.004, Vector3.ZERO, 10)
		ear.rotation.z = side * deg_to_rad(-74)
		_sphere(torso, "EyeL" if side < 0.0 else "EyeR",
			Vector3(side * 0.065, head_y + 0.03, -0.19),
			0.028, _flat(Color(1.0, 0.55, 0.1), 2.2))
		_capsule(torso, "Brow", Vector3(side * 0.07, head_y + 0.1, -0.175),
			0.026, 0.11, _flat(skin.darkened(0.32)),
			Vector3(0, 0, deg_to_rad(90 + side * 22)))
	_sphere(torso, "Nose", Vector3(0, head_y - 0.04, -0.21), 0.04,
		_flat(skin.darkened(0.08)), Vector3(0.85, 1.1, 0.9))
	for i in 3:
		_cyl(torso, "Tusk", Vector3(-0.07 + i * 0.07, head_y - 0.14, -0.2),
			0.02, 0.1, _flat(Color(0.95, 0.92, 0.82)), 0.003, Vector3.ZERO, 8)
	for i in 5:
		_sphere(torso, "Mohawk", Vector3(0, head_y + 0.2, -0.1 + i * 0.06),
			0.07, _flat(Color(0.16, 0.12, 0.2)), Vector3(0.3, 1.3, 0.8))
	return root


## Dispatch by enemy_type string. Every type returns a root named
## "Visuals" with LegL/LegR on the root, TorsoPivot holding
## ArmL/ArmR, and glowing EyeL/EyeR, so enemy_ai's procedural
## walk/attack animation and night eye-glow work for all of them.
static func build_enemy_type(parent: Node, enemy_type: String) -> Node3D:
	match enemy_type.to_lower():
		"imp":
			return _build_imp(parent)
		"spore_brute", "brute":
			return _build_spore_brute(parent)
		"skeleton":
			return _build_skeleton(parent)
		"cursed_tree", "tree":
			return _build_cursed_tree(parent)
		_:
			# Goblin (default / unknown types).
			return build_enemy(parent)


static func _glow_eye(parent: Node, side: float, pos: Vector3,
		radius: float, color: Color) -> void:
	_sphere(parent, "EyeL" if side < 0.0 else "EyeR", pos, radius,
		_flat(color, 2.6))


## Imp: small red demon, horns, bat wings, glowing yellow eyes,
## long clawed arms, spaded tail. About 1.5 m tall.
static func _build_imp(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * 0.68
	parent.add_child(root)
	var skin := Color(0.78, 0.22, 0.18)
	var skin_dark := skin.darkened(0.28)
	var belly := Color(0.95, 0.62, 0.42)
	var bone := Color(0.93, 0.87, 0.72)
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0.0 else "LegR"
		leg.position = Vector3(side * 0.16, 0.92, 0)
		root.add_child(leg)
		_capsule(leg, "Thigh", Vector3(0, -0.22, -0.03), 0.105, 0.46,
			_flat(skin_dark), Vector3(deg_to_rad(14), 0, 0))
		_sphere(leg, "Knee", Vector3(0, -0.46, -0.09), 0.085, _flat(skin))
		_capsule(leg, "Shin", Vector3(0, -0.68, 0.02), 0.07, 0.42,
			_flat(skin), Vector3(deg_to_rad(-16), 0, 0))
		_sphere(leg, "Foot", Vector3(0, -0.9, -0.08), 0.085,
			_flat(skin_dark), Vector3(1.0, 0.62, 1.55))
		for toe in 3:
			_cyl(leg, "ToeClaw", Vector3(-0.055 + toe * 0.055, -0.92, -0.24),
				0.02, 0.13, _flat(bone), 0.003,
				Vector3(deg_to_rad(-96), 0, 0), 7)
	_cyl(root, "Loincloth", Vector3(0, 0.98, 0), 0.3, 0.32, _flat(LEATHER),
		0.24, Vector3.ZERO, 16, Vector3(1, 1, 0.82))
	var torso := Node3D.new()
	torso.name = "TorsoPivot"
	torso.position = Vector3(0, 1.0, 0)
	torso.rotation.x = deg_to_rad(-9)
	root.add_child(torso)
	_sphere(torso, "Chest", Vector3(0, 0.34, 0), 0.27, _flat(skin),
		Vector3(1.02, 1.1, 0.76))
	_sphere(torso, "Belly", Vector3(0, 0.08, -0.1), 0.21, _flat(belly),
		Vector3(0.92, 1.0, 0.72))
	for i in 3:
		_capsule(torso, "BellyLine", Vector3(0, -0.02 + i * 0.11, -0.245),
			0.014, 0.2, _flat(belly.darkened(0.3)),
			Vector3(0, 0, deg_to_rad(90)))
	# Bat wings: bone arm + two flattened membrane lobes per side.
	for side in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.name = "WingL" if side < 0.0 else "WingR"
		wing.position = Vector3(side * 0.2, 0.52, 0.18)
		wing.rotation = Vector3(deg_to_rad(-12), side * deg_to_rad(24),
			side * deg_to_rad(38))
		torso.add_child(wing)
		_capsule(wing, "WingBone", Vector3(side * 0.3, 0.08, 0), 0.035, 0.68,
			_flat(skin_dark), Vector3(0, 0, deg_to_rad(90)))
		_sphere(wing, "WingMembrane", Vector3(side * 0.34, -0.14, 0.02),
			0.3, _flat(Color(0.42, 0.14, 0.3)), Vector3(1.35, 0.85, 0.1))
		_sphere(wing, "WingMembraneLow", Vector3(side * 0.2, -0.34, 0.03),
			0.22, _flat(Color(0.36, 0.11, 0.26)), Vector3(1.15, 0.8, 0.1))
		_cyl(wing, "WingClaw", Vector3(side * 0.62, 0.16, 0), 0.028, 0.16,
			_flat(bone), 0.003, Vector3(0, 0, side * deg_to_rad(-55)), 8)
	# Spaded tail curling up behind.
	var tail_points := [Vector3(0, 0.02, 0.24), Vector3(0, -0.12, 0.44),
		Vector3(0, 0.08, 0.58), Vector3(0, 0.34, 0.56)]
	for i in tail_points.size():
		_sphere(torso, "Tail", tail_points[i], 0.055 - i * 0.006,
			_flat(skin_dark))
	var spade := _cyl(torso, "TailSpade", Vector3(0, 0.52, 0.54), 0.02, 0.2,
		_flat(skin_dark), 0.09, Vector3(deg_to_rad(180), 0, 0), 10)
	spade.scale = Vector3(1.3, 1, 0.35)
	for side in [-1.0, 1.0]:
		_sphere(torso, "Shoulder", Vector3(side * 0.3, 0.52, 0), 0.13,
			_flat(skin))
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0.0 else "ArmR"
		arm.position = Vector3(side * 0.34, 0.5, 0)
		arm.rotation.z = side * deg_to_rad(14)
		torso.add_child(arm)
		_capsule(arm, "UpperArm", Vector3(0, -0.2, 0), 0.078, 0.44,
			_flat(skin))
		_sphere(arm, "Elbow", Vector3(0, -0.43, 0), 0.068, _flat(skin_dark))
		_capsule(arm, "Forearm", Vector3(0, -0.63, 0), 0.07, 0.42,
			_flat(skin))
		_sphere(arm, "Hand", Vector3(0, -0.88, 0), 0.082, _flat(skin_dark),
			Vector3(0.92, 1.15, 0.95))
		for claw in 3:
			_cyl(arm, "Claw", Vector3(-0.05 + claw * 0.05, -1.03, -0.03),
				0.018, 0.17, _flat(bone), 0.003,
				Vector3(deg_to_rad(26), 0, 0), 7)
	# Big head: horns, pointed ears, glowing yellow eyes, fangs.
	var head_y := 0.86
	_sphere(torso, "Head", Vector3(0, head_y, -0.02), 0.2, _flat(skin),
		Vector3(0.96, 1.02, 0.98))
	_sphere(torso, "Jaw", Vector3(0, head_y - 0.14, -0.09), 0.13,
		_flat(skin_dark), Vector3(0.92, 0.72, 0.95))
	_sphere(torso, "Snout", Vector3(0, head_y - 0.07, -0.17), 0.09,
		_flat(skin), Vector3(1.05, 0.72, 0.9))
	for side in [-1.0, 1.0]:
		_glow_eye(torso, side, Vector3(side * 0.075, head_y + 0.04, -0.185),
			0.034, Color(1.0, 0.85, 0.15))
		_capsule(torso, "Brow", Vector3(side * 0.08, head_y + 0.12, -0.17),
			0.028, 0.12, _flat(skin_dark),
			Vector3(0, 0, deg_to_rad(90 + side * 28)))
		var ear := _cyl(torso, "Ear", Vector3(side * 0.27, head_y + 0.08, 0),
			0.055, 0.36, _flat(skin), 0.004, Vector3.ZERO, 10)
		ear.rotation.z = side * deg_to_rad(-78)
		var horn := _cyl(torso, "Horn", Vector3(side * 0.15, head_y + 0.24, 0.02),
			0.05, 0.34, _flat(bone), 0.03, Vector3.ZERO, 10)
		horn.rotation.z = side * deg_to_rad(-30)
		var horn_tip := _cyl(torso, "HornTip",
			Vector3(side * 0.27, head_y + 0.42, 0.02), 0.03, 0.3,
			_flat(bone), 0.003, Vector3.ZERO, 9)
		horn_tip.rotation.z = side * deg_to_rad(-58)
		_cyl(torso, "Fang", Vector3(side * 0.07, head_y - 0.16, -0.2),
			0.02, 0.13, _flat(bone), 0.003, Vector3.ZERO, 8)
		_cyl(torso, "FangDown", Vector3(side * 0.035, head_y - 0.13, -0.21),
			0.016, 0.09, _flat(bone), 0.003,
			Vector3(deg_to_rad(180), 0, 0), 8)
	_sphere(torso, "Nose", Vector3(0, head_y - 0.02, -0.22), 0.038,
		_flat(skin_dark), Vector3(1.15, 0.8, 0.8))
	for i in 3:
		_cyl(torso, "HeadSpike", Vector3(0, head_y + 0.22, -0.06 + i * 0.08),
			0.032, 0.16, _flat(bone), 0.003,
			Vector3(deg_to_rad(-14 + i * 12), 0, 0), 8)
	return root


## Spore brute: huge bulky mushroom ogre, spotted cap, glowing
## spore sacs, fists like boulders. About 2.9 m tall.
static func _build_spore_brute(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var skin := Color(0.55, 0.62, 0.42)
	var skin_dark := skin.darkened(0.3)
	var belly := Color(0.78, 0.76, 0.55)
	var cap_color := Color(0.62, 0.3, 0.52)
	var spore := Color(0.65, 1.0, 0.45)
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0.0 else "LegR"
		leg.position = Vector3(side * 0.3, 1.02, 0)
		root.add_child(leg)
		_capsule(leg, "Thigh", Vector3(0, -0.26, 0), 0.21, 0.56,
			_flat(skin_dark))
		_sphere(leg, "Knee", Vector3(0, -0.55, -0.06), 0.17, _flat(skin))
		_capsule(leg, "Shin", Vector3(0, -0.78, 0), 0.16, 0.48, _flat(skin))
		_sphere(leg, "Foot", Vector3(0, -1.0, -0.1), 0.17,
			_flat(skin_dark), Vector3(1.05, 0.55, 1.6))
		for toe in 3:
			_sphere(leg, "Toe", Vector3(-0.11 + toe * 0.11, -1.02, -0.3),
				0.06, _flat(skin_dark), Vector3(1, 0.7, 1.2))
	_cyl(root, "Loincloth", Vector3(0, 1.06, 0), 0.56, 0.42,
		PixelMaterials.named("bark"), 0.46, Vector3.ZERO, 18,
		Vector3(1, 1, 0.84))
	var torso := Node3D.new()
	torso.name = "TorsoPivot"
	torso.position = Vector3(0, 1.12, 0)
	torso.rotation.x = deg_to_rad(-7)
	root.add_child(torso)
	_sphere(torso, "Belly", Vector3(0, 0.32, -0.06), 0.52, _flat(belly),
		Vector3(1.02, 1.05, 0.86))
	_sphere(torso, "Chest", Vector3(0, 0.78, 0.02), 0.5, _flat(skin),
		Vector3(1.18, 0.92, 0.84))
	_sphere(torso, "BellyButton", Vector3(0, 0.3, -0.5), 0.05,
		_flat(belly.darkened(0.35)), Vector3(1, 1, 0.4))
	_torus(torso, "Belt", Vector3(0, 0.02, 0), 0.42, 0.54,
		PixelMaterials.named("bark"), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1, 0.84, 0.55))
	# Moss patches + glowing spore sacs across back and shoulders.
	var moss := Color(0.3, 0.52, 0.26)
	for patch in [[-0.34, 0.92, -0.3], [0.4, 0.66, -0.34], [-0.46, 0.5, 0.18],
			[0.3, 1.0, 0.3], [0.0, 0.72, 0.44]]:
		_sphere(torso, "Moss", Vector3(patch[0], patch[1], patch[2]), 0.17,
			_flat(moss), Vector3(1.25, 0.55, 1.0))
	for sac in [[-0.42, 1.02, 0.22], [0.46, 0.94, 0.26], [-0.2, 0.58, 0.46],
			[0.24, 0.48, 0.44], [0.52, 0.42, -0.2]]:
		_sphere(torso, "SporeSac", Vector3(sac[0], sac[1], sac[2]), 0.085,
			_flat(spore, 1.6))
	for side in [-1.0, 1.0]:
		_sphere(torso, "Shoulder", Vector3(side * 0.58, 0.92, 0), 0.27,
			_flat(skin))
		# Mini mushroom growing from each shoulder.
		_cyl(torso, "ShroomStem", Vector3(side * 0.62, 1.22, 0.08), 0.05,
			0.18, _flat(belly), 0.065, Vector3.ZERO, 10)
		_sphere(torso, "ShroomCap", Vector3(side * 0.62, 1.34, 0.08), 0.15,
			_flat(cap_color), Vector3(1.25, 0.55, 1.25))
		_sphere(torso, "ShroomSpot", Vector3(side * 0.56, 1.42, 0.02), 0.04,
			_flat(Color(0.95, 0.92, 0.8)), Vector3(1, 0.45, 1))
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0.0 else "ArmR"
		arm.position = Vector3(side * 0.66, 0.88, 0)
		arm.rotation.z = side * deg_to_rad(10)
		torso.add_child(arm)
		_capsule(arm, "UpperArm", Vector3(0, -0.3, 0), 0.2, 0.66, _flat(skin))
		_sphere(arm, "Elbow", Vector3(0, -0.64, 0), 0.17, _flat(skin_dark))
		_capsule(arm, "Forearm", Vector3(0, -0.94, 0), 0.23, 0.66,
			_flat(skin))
		_sphere(arm, "Fist", Vector3(0, -1.34, -0.03), 0.27,
			_flat(skin_dark), Vector3(1.0, 1.12, 1.05))
		for knuckle in 4:
			_sphere(arm, "Knuckle",
				Vector3(-0.15 + knuckle * 0.1, -1.52, -0.14), 0.075,
				_flat(skin_dark))
		_sphere(arm, "SporeSac", Vector3(side * 0.18, -0.8, 0.14), 0.07,
			_flat(spore, 1.5))
	# Head tucked under a huge spotted mushroom cap.
	var head_y := 1.28
	_cyl(torso, "Neck", Vector3(0, head_y - 0.24, 0), 0.2, 0.3, _flat(belly),
		0.24, Vector3.ZERO, 14)
	_sphere(torso, "Head", Vector3(0, head_y, -0.04), 0.3, _flat(skin),
		Vector3(1.02, 0.95, 0.96))
	_sphere(torso, "Jaw", Vector3(0, head_y - 0.22, -0.14), 0.21,
		_flat(skin_dark), Vector3(1.0, 0.72, 0.92))
	_sphere(torso, "Nose", Vector3(0, head_y - 0.06, -0.32), 0.085,
		_flat(skin.darkened(0.12)), Vector3(1.15, 0.9, 0.9))
	for side in [-1.0, 1.0]:
		_sphere(torso, "EyeSocket", Vector3(side * 0.12, head_y + 0.08, -0.27),
			0.065, _flat(Color(0.1, 0.14, 0.08)), Vector3(1, 1, 0.55))
		_glow_eye(torso, side, Vector3(side * 0.12, head_y + 0.08, -0.315),
			0.04, spore)
		_capsule(torso, "Brow", Vector3(side * 0.13, head_y + 0.19, -0.26),
			0.045, 0.2, _flat(moss), Vector3(0, 0, deg_to_rad(90 + side * 18)))
		_cyl(torso, "Tusk", Vector3(side * 0.13, head_y - 0.26, -0.3),
			0.035, 0.18, _flat(Color(0.93, 0.88, 0.74)), 0.004, Vector3.ZERO, 8)
		_sphere(torso, "Ear", Vector3(side * 0.31, head_y, 0), 0.08,
			_flat(skin_dark), Vector3(0.5, 1, 0.85))
	_capsule(torso, "Mouth", Vector3(0, head_y - 0.2, -0.31), 0.028, 0.3,
		_flat(Color(0.16, 0.12, 0.08)), Vector3(0, 0, deg_to_rad(90)))
	# Cap: flattened dome + gill ring + cream spots + glow spores.
	_sphere(torso, "Cap", Vector3(0, head_y + 0.34, 0.02), 0.62,
		_flat(cap_color), Vector3(1.22, 0.52, 1.22))
	_torus(torso, "CapGills", Vector3(0, head_y + 0.24, 0.02), 0.42, 0.66,
		_flat(belly.darkened(0.15)), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1.08, 1.08, 0.4))
	var spots := [[0.0, 0.62, 0.0], [-0.38, 0.52, -0.28], [0.42, 0.5, -0.2],
		[-0.52, 0.44, 0.3], [0.55, 0.46, 0.34], [0.12, 0.56, 0.48],
		[-0.15, 0.58, -0.45]]
	for spot in spots:
		_sphere(torso, "CapSpot",
			Vector3(spot[0], head_y + spot[1], spot[2]), 0.11,
			_flat(Color(0.96, 0.93, 0.82)), Vector3(1.25, 0.4, 1.25))
	for i in 7:
		var angle := TAU * float(i) / 7.0
		_sphere(torso, "CapSpore",
			Vector3(cos(angle) * 0.68, head_y + 0.3, sin(angle) * 0.68),
			0.045, _flat(spore, 1.8))
	return root


## Skeleton knight: bone-white skull and ribs in dark armour,
## helmet with plume, sword and shield, cyan glowing eyes.
static func _build_skeleton(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * 0.92
	parent.add_child(root)
	var bone := Color(0.92, 0.89, 0.8)
	var bone_dark := bone.darkened(0.22)
	var dark_steel := _armor(Color(0.4, 0.42, 0.54))
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0.0 else "LegR"
		leg.position = Vector3(side * 0.16, 0.98, 0)
		root.add_child(leg)
		_capsule(leg, "ThighBone", Vector3(0, -0.24, 0), 0.062, 0.5,
			_flat(bone))
		_sphere(leg, "Knee", Vector3(0, -0.5, -0.02), 0.085, _flat(bone_dark))
		for offset in [-0.04, 0.04]:
			_capsule(leg, "ShinBone", Vector3(offset, -0.74, 0), 0.038, 0.46,
				_flat(bone))
		_sphere(leg, "Boot", Vector3(0, -0.95, -0.05), 0.09, dark_steel,
			Vector3(0.95, 0.68, 1.55))
		var toe := _cyl(leg, "BootToe", Vector3(0, -0.96, -0.2), 0.012, 0.17,
			dark_steel, 0.06, Vector3(deg_to_rad(-96), 0, 0), 10)
		toe.scale = Vector3(1.15, 1, 0.62)
	_cyl(root, "Faulds", Vector3(0, 1.04, 0), 0.31, 0.28, dark_steel, 0.25,
		Vector3.ZERO, 18, Vector3(1, 1, 0.82))
	_torus(root, "FauldRim", Vector3(0, 0.91, 0), 0.26, 0.325, dark_steel,
		Vector3(deg_to_rad(90), 0, 0), Vector3(1, 0.82, 0.5))
	var torso := Node3D.new()
	torso.name = "TorsoPivot"
	torso.position = Vector3(0, 1.08, 0)
	root.add_child(torso)
	# Spine + ribcage showing beside a partial breastplate.
	_capsule(torso, "Spine", Vector3(0, 0.34, 0.05), 0.055, 0.72,
		_flat(bone_dark))
	for i in 4:
		var rib_y := 0.18 + i * 0.15
		_torus(torso, "Rib", Vector3(0, rib_y, 0), 0.17 + i * 0.018,
			0.215 + i * 0.018, _flat(bone), Vector3(deg_to_rad(90), 0, 0),
			Vector3(1.12, 0.82, 0.5))
	_sphere(torso, "Breastplate", Vector3(0, 0.46, -0.13), 0.27, dark_steel,
		Vector3(1.02, 1.08, 0.55))
	_sphere(torso, "ChestGem", Vector3(0, 0.52, -0.29), 0.055,
		_flat(Color(0.35, 0.9, 1.0), 1.8), Vector3(1, 1.3, 0.45))
	_capsule(torso, "Cape", Vector3(0, 0.12, 0.26), 0.3, 1.15,
		_flat(Color(0.2, 0.14, 0.34)), Vector3(deg_to_rad(-6), 0, 0),
		Vector3(1.1, 1, 0.16))
	for side in [-1.0, 1.0]:
		_sphere(torso, "Pauldron", Vector3(side * 0.36, 0.66, 0), 0.16,
			dark_steel, Vector3(1.05, 0.88, 1.05))
		_cyl(torso, "PauldronSpike", Vector3(side * 0.42, 0.86, 0), 0.035,
			0.24, _flat(bone), 0.003, Vector3(0, 0, side * deg_to_rad(-18)), 8)
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0.0 else "ArmR"
		arm.position = Vector3(side * 0.38, 0.62, 0)
		arm.rotation.z = side * deg_to_rad(8)
		torso.add_child(arm)
		_capsule(arm, "UpperArmBone", Vector3(0, -0.2, 0), 0.052, 0.44,
			_flat(bone))
		_sphere(arm, "Elbow", Vector3(0, -0.43, 0), 0.07, _flat(bone_dark))
		for offset in [-0.035, 0.035]:
			_capsule(arm, "ForearmBone", Vector3(offset, -0.62, 0), 0.034,
				0.4, _flat(bone))
		_torus(arm, "Cuff", Vector3(0, -0.8, 0), 0.055, 0.085, dark_steel)
		_sphere(arm, "Hand", Vector3(0, -0.88, 0), 0.07, _flat(bone),
			Vector3(0.9, 1.15, 0.95))
		for finger in 4:
			_capsule(arm, "FingerBone",
				Vector3(-0.045 + finger * 0.03, -0.98, -0.025), 0.015, 0.1,
				_flat(bone), Vector3(deg_to_rad(48), 0, 0))
	build_sword_tier(torso.get_node("ArmR"), Vector3(0, -0.9, -0.03),
		Vector3(deg_to_rad(-12), 0, 0), 1)
	build_shield(torso.get_node("ArmL"), Vector3(-0.14, -0.72, -0.12),
		Vector3(0, deg_to_rad(16), 0))
	# Skull in an open helmet: dome, brow band, cheek guards, plume.
	var head_y := 0.98
	_capsule(torso, "NeckBone", Vector3(0, head_y - 0.2, 0), 0.045, 0.24,
		_flat(bone_dark))
	_sphere(torso, "Skull", Vector3(0, head_y, 0), 0.165, _flat(bone),
		Vector3(0.92, 1.08, 0.98))
	_sphere(torso, "Jaw", Vector3(0, head_y - 0.16, -0.04), 0.11,
		_flat(bone_dark), Vector3(0.88, 0.68, 0.92))
	for side in [-1.0, 1.0]:
		_sphere(torso, "EyeSocket", Vector3(side * 0.058, head_y + 0.02, -0.135),
			0.048, _flat(Color(0.04, 0.05, 0.08)), Vector3(1, 1.15, 0.55))
		_glow_eye(torso, side, Vector3(side * 0.058, head_y + 0.02, -0.16),
			0.026, Color(0.4, 0.95, 1.0))
		_sphere(torso, "CheekGuard", Vector3(side * 0.14, head_y - 0.05, -0.04),
			0.09, dark_steel, Vector3(0.42, 1.15, 0.95))
	_sphere(torso, "NasalCavity", Vector3(0, head_y - 0.06, -0.15), 0.03,
		_flat(Color(0.04, 0.05, 0.08)), Vector3(0.8, 1.3, 0.5))
	for i in 5:
		_capsule(torso, "Tooth", Vector3(-0.056 + i * 0.028, head_y - 0.14, -0.135),
			0.011, 0.055, _flat(bone))
		_capsule(torso, "ToothLow",
			Vector3(-0.042 + i * 0.028, head_y - 0.2, -0.125), 0.01, 0.045,
			_flat(bone_dark))
	_sphere(torso, "HelmetDome", Vector3(0, head_y + 0.1, 0.02), 0.185,
		dark_steel, Vector3(0.96, 0.92, 1.02))
	_torus(torso, "BrowBand", Vector3(0, head_y + 0.1, 0), 0.15, 0.185,
		PixelMaterials.named("gold"), Vector3(deg_to_rad(90), 0, 0),
		Vector3(0.96, 1.0, 0.55))
	_capsule(torso, "NasalGuard", Vector3(0, head_y - 0.02, -0.17), 0.022,
		0.2, dark_steel)
	for i in 6:
		var t := float(i) / 5.0
		_sphere(torso, "Plume",
			Vector3(0, head_y + 0.3 + sin(t * PI) * 0.07, lerpf(-0.12, 0.22, t)),
			0.08, _flat(Color(0.32, 0.18, 0.52) if i % 2 == 0
				else Color(0.24, 0.12, 0.42)),
			Vector3(0.3, 1.2, 0.95), Vector3(deg_to_rad(20.0 * t), 0, 0))
	return root


## Cursed tree: walking trunk with a face in the bark, branch
## arms with twig claws, dark canopy, glowing purple fruit.
## About 3.2 m tall.
static func _build_cursed_tree(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var bark := PixelMaterials.named("bark")
	var bark_dark := _flat(Color(0.3, 0.19, 0.11))
	var leaf := Color(0.18, 0.36, 0.2)
	var leaf_dark := Color(0.12, 0.26, 0.18)
	var glow := Color(1.0, 0.62, 0.15)
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0.0 else "LegR"
		leg.position = Vector3(side * 0.26, 1.05, 0)
		root.add_child(leg)
		_cyl(leg, "TrunkLeg", Vector3(0, -0.42, 0), 0.17, 0.9, bark, 0.23,
			Vector3.ZERO, 12)
		_sphere(leg, "KneeKnot", Vector3(0, -0.52, -0.14), 0.13, bark_dark,
			Vector3(1, 1, 0.7))
		for toe in 4:
			var angle := deg_to_rad(-50.0 + toe * 34.0)
			var root_toe := _cyl(leg, "RootToe",
				Vector3(sin(angle) * 0.3, -0.98, -cos(angle) * 0.3),
				0.075, 0.52, bark, 0.018, Vector3.ZERO, 9)
			root_toe.rotation = Vector3(deg_to_rad(82), angle, 0)
	var torso := Node3D.new()
	torso.name = "TorsoPivot"
	torso.position = Vector3(0, 1.05, 0)
	torso.rotation.x = deg_to_rad(-4)
	root.add_child(torso)
	_cyl(torso, "Trunk", Vector3(0, 0.72, 0), 0.5, 1.55, bark, 0.34,
		Vector3.ZERO, 16, Vector3(1, 1, 0.88))
	_sphere(torso, "BellyKnot", Vector3(0, 0.34, -0.4), 0.17, bark_dark,
		Vector3(1.15, 1.3, 0.5))
	_torus(torso, "KnotRing", Vector3(0, 0.34, -0.44), 0.1, 0.16, bark_dark,
		Vector3.ZERO, Vector3(1, 1.25, 0.5))
	for i in 4:
		_capsule(torso, "BarkCrack",
			Vector3(-0.3 + i * 0.19, 0.62, -0.42 + absf(i - 1.5) * 0.05),
			0.022, 0.62, _flat(Color(0.16, 0.1, 0.06)),
			Vector3(0, 0, deg_to_rad(-8 + i * 5)))
	# Face carved in the trunk: heavy brow, glowing amber eyes,
	# hollow mouth with root teeth, branch nose.
	var face_y := 1.18
	_capsule(torso, "Brow", Vector3(0, face_y + 0.22, -0.36), 0.075, 0.62,
		bark, Vector3(0, 0, deg_to_rad(90)), Vector3(1, 1, 0.8))
	for side in [-1.0, 1.0]:
		_sphere(torso, "EyeSocket", Vector3(side * 0.15, face_y + 0.06, -0.37),
			0.085, _flat(Color(0.08, 0.05, 0.03)), Vector3(1.15, 0.9, 0.5))
		_glow_eye(torso, side, Vector3(side * 0.15, face_y + 0.06, -0.42),
			0.042, glow)
		var brow_branch := _cyl(torso, "BrowBranch",
			Vector3(side * 0.3, face_y + 0.34, -0.3), 0.045, 0.42, bark,
			0.015, Vector3.ZERO, 9)
		brow_branch.rotation.z = side * deg_to_rad(-52)
	_cyl(torso, "NoseBranch", Vector3(0, face_y - 0.12, -0.46), 0.055, 0.34,
		bark, 0.02, Vector3(deg_to_rad(72), 0, 0), 9)
	_sphere(torso, "Mouth", Vector3(0, face_y - 0.38, -0.38), 0.16,
		_flat(Color(0.07, 0.04, 0.03)), Vector3(1.35, 0.85, 0.45))
	for i in 5:
		_cyl(torso, "RootTooth", Vector3(-0.14 + i * 0.07, face_y - 0.3, -0.44),
			0.022, 0.13, _flat(Color(0.85, 0.78, 0.62)), 0.004,
			Vector3(deg_to_rad(180), 0, 0), 7)
		_cyl(torso, "RootToothLow",
			Vector3(-0.1 + i * 0.055, face_y - 0.47, -0.43), 0.018, 0.1,
			_flat(Color(0.85, 0.78, 0.62)), 0.003, Vector3.ZERO, 7)
	# Branch arms raised like claws, twig fingers, leaf tufts.
	for side in [-1.0, 1.0]:
		_sphere(torso, "ShoulderKnot", Vector3(side * 0.42, 1.28, 0), 0.2,
			bark_dark)
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0.0 else "ArmR"
		arm.position = Vector3(side * 0.46, 1.3, 0)
		arm.rotation.z = side * deg_to_rad(52)
		torso.add_child(arm)
		_cyl(arm, "UpperBranch", Vector3(0, -0.36, 0), 0.13, 0.78, bark,
			0.09, Vector3.ZERO, 11)
		_sphere(arm, "ElbowKnot", Vector3(0, -0.76, 0), 0.12, bark_dark)
		_cyl(arm, "ForeBranch", Vector3(0, -1.08, 0), 0.09, 0.68, bark,
			0.055, Vector3.ZERO, 10)
		for finger in 4:
			var spread := deg_to_rad(-42.0 + finger * 28.0)
			var twig := _cyl(arm, "TwigFinger",
				Vector3(sin(spread) * 0.2, -1.56, -0.03), 0.042, 0.46,
				bark, 0.008, Vector3.ZERO, 8)
			twig.rotation.z = -spread
		_sphere(arm, "LeafTuft", Vector3(side * 0.12, -0.62, 0.1), 0.24,
			_flat(leaf_dark), Vector3(1.25, 0.8, 1.1))
		_sphere(arm, "LeafTuft", Vector3(-side * 0.08, -1.18, 0.12), 0.19,
			_flat(leaf), Vector3(1.2, 0.75, 1.05))
		_sphere(arm, "GlowFruit", Vector3(side * 0.2, -0.86, -0.12), 0.055,
			_flat(Color(0.8, 0.45, 1.0), 1.7))
	# Canopy: crown branches, dark leaf clusters, hanging moss,
	# glowing purple fruit and a few shelf mushrooms on the trunk.
	for i in 5:
		var angle := TAU * float(i) / 5.0 + 0.4
		var branch := _cyl(torso, "CrownBranch",
			Vector3(cos(angle) * 0.34, 1.78, sin(angle) * 0.34), 0.09, 0.85,
			bark, 0.03, Vector3.ZERO, 10)
		branch.rotation = Vector3(sin(angle) * deg_to_rad(42), 0,
			-cos(angle) * deg_to_rad(42))
	var canopy := [[0.0, 2.0, 0.0, 0.52], [-0.55, 1.84, 0.18, 0.42],
		[0.58, 1.88, -0.12, 0.44], [-0.3, 1.92, -0.42, 0.4],
		[0.34, 1.8, 0.44, 0.4], [0.0, 1.76, -0.58, 0.36]]
	for i in canopy.size():
		var blob: Array = canopy[i]
		_sphere(torso, "Canopy", Vector3(blob[0], blob[1], blob[2]),
			float(blob[3]), _flat(leaf if i % 2 == 0 else leaf_dark),
			Vector3(1.2, 0.82, 1.15))
	for i in 8:
		var angle := TAU * float(i) / 8.0 + 0.25
		_sphere(torso, "GlowFruit",
			Vector3(cos(angle) * 0.72, 1.82 + sin(i * 2.3) * 0.14,
				sin(angle) * 0.72), 0.06,
			_flat(Color(0.8, 0.45, 1.0), 1.8))
		_capsule(torso, "HangingMoss",
			Vector3(cos(angle + 0.4) * 0.62, 1.62, sin(angle + 0.4) * 0.62),
			0.035, 0.42, _flat(leaf_dark))
	for i in 3:
		var shelf_y := 0.55 + i * 0.34
		_sphere(torso, "ShelfMushroom",
			Vector3(0.44 - i * 0.06, shelf_y, -0.18 + i * 0.16), 0.13,
			_flat(Color(0.72, 0.5, 0.3)), Vector3(1.2, 0.42, 1.0))
	_torus(torso, "Vine", Vector3(0, 0.88, 0), 0.4, 0.47, _flat(leaf_dark),
		Vector3(deg_to_rad(96), 0, deg_to_rad(14)), Vector3(1, 0.88, 0.5))
	return root


## The Demon King: much bigger, horned crown, glowing orange eyes,
## spiked dark armour, cape and greatsword.
static func build_demon_king(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * 1.45
	parent.add_child(root)
	var skin := Color(0.62, 0.24, 0.3)
	var dark_steel := _armor(Color(0.34, 0.3, 0.44))
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0 else "LegR"
		leg.position = Vector3(side * 0.19, 0.98, 0)
		root.add_child(leg)
		_capsule(leg, "Thigh", Vector3(0, -0.22, 0), 0.13, 0.48, dark_steel)
		_sphere(leg, "Knee", Vector3(0, -0.47, -0.04), 0.11, dark_steel)
		_cyl(leg, "Greave", Vector3(0, -0.7, 0), 0.082, 0.44, dark_steel, 0.108,
			Vector3.ZERO, 14)
		_sphere(leg, "Boot", Vector3(0, -0.935, -0.05), 0.1,
			_flat(Color(0.14, 0.1, 0.18)), Vector3(0.95, 0.7, 1.55))
	_cyl(root, "Faulds", Vector3(0, 1.04, 0), 0.38, 0.32, dark_steel, 0.3,
		Vector3.ZERO, 18, Vector3(1, 1, 0.82))
	_sphere(root, "Breastplate", Vector3(0, 1.4, 0), 0.36, dark_steel,
		Vector3(1.08, 1.14, 0.78))
	_sphere(root, "ChestGem", Vector3(0, 1.48, -0.27), 0.11,
		_flat(Color(1.0, 0.45, 0.08), 2.0), Vector3(1, 1.35, 0.4))
	_torus(root, "ChestTrim", Vector3(0, 1.68, -0.12), 0.24, 0.31,
		PixelMaterials.named("gold"), Vector3(deg_to_rad(78), 0, 0),
		Vector3(1.1, 0.75, 0.5))
	_capsule(root, "Cape", Vector3(0, 1.05, 0.34), 0.36, 1.6,
		_flat(Color(0.3, 0.06, 0.34)), Vector3(deg_to_rad(-7), 0, 0),
		Vector3(1.15, 1, 0.15))
	for side in [-1.0, 1.0]:
		_sphere(root, "Pauldron", Vector3(side * 0.47, 1.66, 0), 0.21,
			dark_steel, Vector3(1.05, 0.88, 1.05))
		for spike in 3:
			_cyl(root, "PauldronSpike",
				Vector3(side * (0.36 + spike * 0.13), 1.88, -0.08 + spike * 0.08),
				0.04, 0.36, _flat(Color(0.92, 0.86, 0.72)), 0.004,
				Vector3(0, 0, side * deg_to_rad(-14)), 8)
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(side * 0.49, 1.6, 0)
		arm.rotation.z = side * deg_to_rad(9)
		root.add_child(arm)
		_capsule(arm, "UpperArm", Vector3(0, -0.22, 0), 0.115, 0.48, _flat(skin))
		_sphere(arm, "Elbow", Vector3(0, -0.47, 0), 0.1, _flat(skin))
		_capsule(arm, "Forearm", Vector3(0, -0.68, 0), 0.1, 0.46, _flat(skin))
		_sphere(arm, "ClawHand", Vector3(0, -0.96, 0), 0.105, _flat(skin),
			Vector3(0.9, 1.15, 0.95))
		for claw in 3:
			_cyl(arm, "Claw", Vector3(-0.06 + claw * 0.06, -1.12, -0.03),
				0.02, 0.17, _flat(Color(0.95, 0.9, 0.8)), 0.003,
				Vector3(deg_to_rad(24), 0, 0), 7)
	var arm_r := root.get_node("ArmR")
	build_sword(arm_r, Vector3(0, -0.98, -0.05), Vector3(deg_to_rad(-10), 0, 0),
		1.3, Color(0.55, 0.5, 0.7))
	# Head: red skin, glowing eyes, fangs, curved horns, crown.
	_cyl(root, "Neck", Vector3(0, 1.82, 0), 0.11, 0.2, _flat(skin),
		-1.0, Vector3.ZERO, 12)
	_sphere(root, "Head", Vector3(0, 2.02, 0), 0.2, _flat(skin),
		Vector3(0.94, 1.06, 1.0))
	_sphere(root, "Jaw", Vector3(0, 1.86, -0.07), 0.145,
		_flat(skin.darkened(0.15)), Vector3(0.92, 0.8, 0.95))
	for side in [-1.0, 1.0]:
		_sphere(root, "GlowEye", Vector3(side * 0.075, 2.07, -0.175), 0.036,
			_flat(Color(1.0, 0.6, 0.08), 3.0))
		_capsule(root, "Brow", Vector3(side * 0.08, 2.15, -0.165), 0.03, 0.13,
			_flat(Color(0.12, 0.08, 0.16)),
			Vector3(0, 0, deg_to_rad(90 + side * 26)))
		var horn_base := _cyl(root, "Horn", Vector3(side * 0.24, 2.24, 0),
			0.07, 0.5, _flat(Color(0.92, 0.86, 0.72)), 0.04, Vector3.ZERO, 12)
		horn_base.rotation.z = side * deg_to_rad(-42)
		var horn_mid := _cyl(root, "HornMid", Vector3(side * 0.42, 2.46, 0),
			0.04, 0.42, _flat(Color(0.92, 0.86, 0.72)), 0.022, Vector3.ZERO, 12)
		horn_mid.rotation.z = side * deg_to_rad(-20)
		var horn_tip := _cyl(root, "HornTip", Vector3(side * 0.52, 2.72, 0),
			0.022, 0.36, _flat(Color(0.92, 0.86, 0.72)), 0.003, Vector3.ZERO, 10)
		horn_tip.rotation.z = side * deg_to_rad(-4)
	for i in 4:
		_cyl(root, "Fang", Vector3(-0.09 + i * 0.06, 1.9, -0.19), 0.02, 0.12,
			_flat(Color(0.97, 0.94, 0.86)), 0.003,
			Vector3(deg_to_rad(180), 0, 0), 8)
	_crown(root, 2.24, 0.17)
	return root


## Seated king for the throne (legs forward, arms on rests).
static func build_king(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var robe := Color(0.5, 0.08, 0.22)
	_cyl(root, "RobeSkirt", Vector3(0, 0.34, -0.14), 0.46, 0.72, _flat(robe),
		0.3, Vector3.ZERO, 18, Vector3(1, 1, 0.95))
	_sphere(root, "Torso", Vector3(0, 0.94, 0), 0.3, _flat(robe),
		Vector3(1.05, 1.12, 0.78))
	_capsule(root, "ChestPanel", Vector3(0, 0.96, -0.2), 0.14, 0.56,
		PixelMaterials.named("tabard"), Vector3.ZERO, Vector3(1.6, 1, 0.32))
	_torus(root, "Belt", Vector3(0, 0.66, 0), 0.25, 0.32,
		PixelMaterials.named("gold"), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1.05, 0.82, 0.6))
	_capsule(root, "Cape", Vector3(0, 0.8, 0.3), 0.34, 1.35,
		_flat(Color(0.62, 0.1, 0.16)), Vector3(deg_to_rad(-6), 0, 0),
		Vector3(1.12, 1, 0.15))
	for side in [-1.0, 1.0]:
		_sphere(root, "Shoulder", Vector3(side * 0.36, 1.18, 0), 0.15,
			_flat(robe), Vector3(1, 0.85, 1))
		# Thigh forward, shin down, shoe.
		_capsule(root, "Thigh", Vector3(side * 0.18, 0.44, -0.38), 0.115, 0.52,
			_flat(robe.darkened(0.1)), Vector3(deg_to_rad(88), 0, 0))
		_capsule(root, "Shin", Vector3(side * 0.18, 0.2, -0.62), 0.085, 0.42,
			_flat(Color(0.3, 0.22, 0.16)))
		_sphere(root, "Shoe", Vector3(side * 0.18, 0.045, -0.72), 0.08,
			_flat(LEATHER.darkened(0.2)), Vector3(0.95, 0.65, 1.6))
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(side * 0.38, 1.16, 0)
		arm.rotation = Vector3(deg_to_rad(-34), 0, side * deg_to_rad(13))
		root.add_child(arm)
		_capsule(arm, "Sleeve", Vector3(0, -0.2, 0), 0.105, 0.44, _flat(robe))
		_sphere(arm, "Elbow", Vector3(0, -0.42, 0), 0.08, _flat(robe))
		_capsule(arm, "Forearm", Vector3(0, -0.58, 0), 0.07, 0.36, _flat(SKIN))
		_sphere(arm, "Hand", Vector3(0, -0.8, 0), 0.075, _flat(SKIN),
			Vector3(0.88, 1.12, 0.92))
	_head(root, 1.52, SKIN, Color(0.85, 0.85, 0.88), true)
	_crown(root, 1.7, 0.16)
	return root


## Rounded horse with saddle/bridle; legs named for gait animation.
static func build_horse(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Body"
	parent.add_child(root)
	var coat := _flat(Color(0.52, 0.34, 0.2))
	var coat_dark := _flat(Color(0.4, 0.25, 0.14))
	var mane_mat := _flat(Color(0.16, 0.1, 0.06))
	# Barrel body with chest and rump rounding.
	_sphere(root, "Torso", Vector3(0, 1.42, 0), 0.62, coat,
		Vector3(0.72, 0.82, 1.62))
	_sphere(root, "Chest", Vector3(0, 1.4, -0.78), 0.46, coat,
		Vector3(0.78, 0.92, 0.9))
	_sphere(root, "Rump", Vector3(0, 1.48, 0.8), 0.48, coat,
		Vector3(0.8, 0.9, 0.92))
	_sphere(root, "Belly", Vector3(0, 1.18, 0.05), 0.52, coat_dark,
		Vector3(0.7, 0.72, 1.45))
	# Neck rising at an angle + head with muzzle, ears, eyes, mane.
	var neck := _capsule(root, "Neck", Vector3(0, 1.86, -1.05), 0.27, 1.05,
		coat, Vector3(deg_to_rad(38), 0, 0), Vector3(0.82, 1, 1))
	neck.name = "Neck"
	_sphere(root, "Head", Vector3(0, 2.24, -1.5), 0.3, coat,
		Vector3(0.68, 0.86, 1.25), Vector3(deg_to_rad(18), 0, 0))
	_cyl(root, "Muzzle", Vector3(0, 2.08, -1.92), 0.13, 0.52, coat_dark, 0.19,
		Vector3(deg_to_rad(102), 0, 0), 14, Vector3(0.92, 1, 1))
	for side in [-1.0, 1.0]:
		_sphere(root, "Nostril", Vector3(side * 0.075, 2.0, -2.16), 0.038,
			_flat(Color(0.1, 0.07, 0.06)))
		_sphere(root, "HorseEye", Vector3(side * 0.17, 2.34, -1.62), 0.042,
			_flat(Color(0.05, 0.04, 0.04)))
		_cyl(root, "HorseEar", Vector3(side * 0.13, 2.58, -1.34), 0.055, 0.28,
			coat, 0.012, Vector3(deg_to_rad(-10), 0, side * deg_to_rad(-13)), 10)
	for i in 7:
		var t := float(i) / 6.0
		_sphere(root, "Mane", Vector3(0, lerpf(2.52, 1.72, t),
			lerpf(-1.28, -0.68, t)), 0.17, mane_mat,
			Vector3(0.32, 1.05, 0.85), Vector3(deg_to_rad(34), 0, 0))
	# Tail: curved segments.
	for i in 4:
		var t := float(i) / 3.0
		_capsule(root, "Tail", Vector3(0, lerpf(1.66, 0.72, t),
			lerpf(1.22, 1.42, t)), lerpf(0.09, 0.13, t), 0.42, mane_mat,
			Vector3(deg_to_rad(16 + t * 14), 0, 0), Vector3(0.8, 1, 0.8))
	# Legs with joints; pivots at the shoulder/hip for gait swing.
	var leg_data := [
		["LegFL", -0.27, -0.72], ["LegFR", 0.27, -0.72],
		["LegBL", -0.29, 0.76], ["LegBR", 0.29, 0.76],
	]
	for data in leg_data:
		var leg := Node3D.new()
		leg.name = data[0]
		leg.position = Vector3(data[1], 1.24, data[2])
		root.add_child(leg)
		_capsule(leg, "UpperLeg", Vector3(0, -0.3, 0), 0.125, 0.66, coat)
		_sphere(leg, "Knee", Vector3(0, -0.62, -0.02), 0.095, coat)
		_capsule(leg, "Cannon", Vector3(0, -0.92, 0), 0.072, 0.56, coat_dark)
		_sphere(leg, "Fetlock", Vector3(0, -1.16, 0), 0.075, mane_mat)
		_cyl(leg, "Hoof", Vector3(0, -1.24, -0.02), 0.095, 0.13,
			_flat(Color(0.14, 0.12, 0.12)), 0.085, Vector3.ZERO, 12,
			Vector3(1, 1, 1.18))
	# Saddle, blanket, girth, stirrups, bridle, chest strap.
	_capsule(root, "SaddleBlanket", Vector3(0, 1.82, 0.02), 0.42, 0.95,
		PixelMaterials.named("tabard"), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1.18, 1, 0.34))
	_sphere(root, "Saddle", Vector3(0, 1.94, 0.02), 0.34,
		_flat(Color(0.4, 0.24, 0.13)), Vector3(0.92, 0.42, 1.18))
	_sphere(root, "Pommel", Vector3(0, 2.06, -0.34), 0.09,
		_flat(Color(0.4, 0.24, 0.13)), Vector3(1, 0.8, 1))
	_torus(root, "Girth", Vector3(0, 1.4, -0.08), 0.44, 0.52,
		_flat(LEATHER.darkened(0.15)), Vector3.ZERO, Vector3(0.86, 1.08, 0.5))
	for side in [-1.0, 1.0]:
		_capsule(root, "StirrupStrap", Vector3(side * 0.47, 1.52, 0.02),
			0.035, 0.62, _flat(LEATHER), Vector3.ZERO, Vector3(0.5, 1, 1.4))
		_torus(root, "Stirrup", Vector3(side * 0.49, 1.16, 0.02), 0.07, 0.105,
			_armor(), Vector3(0, deg_to_rad(90), 0), Vector3(1, 1.25, 0.6))
	_torus(root, "Bridle", Vector3(0, 2.14, -1.86), 0.15, 0.2,
		_flat(Color(0.72, 0.14, 0.18)), Vector3(deg_to_rad(14), 0, 0),
		Vector3(0.92, 1, 0.55))
	_capsule(root, "ChestStrap", Vector3(0, 1.34, -1.08), 0.3, 0.62,
		_flat(Color(0.72, 0.14, 0.18)), Vector3.ZERO, Vector3(1.25, 1, 0.22))
	_sphere(root, "ChestMedallion", Vector3(0, 1.3, -1.18), 0.1,
		PixelMaterials.named("gold"), Vector3(1, 1, 0.5))
	return root


## FPP armoured arm + gauntlet hand gripping at the pivot origin.
## side: +1 right (sword), -1 left (shield).
## v0.3.1: the old saturated-blue sleeve capsule sat ~0.4 m from
## the camera and filled a third of the screen. The forearm is now
## a short steel vambrace angled down-and-out so it leaves the
## frame at the bottom corner like a proper FPS view-model; there
## is no cloth sleeve blob at all.
static func build_hand(parent: Node, side: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Hand"
	parent.add_child(root)
	var steel := _armor()
	# Short vambrace running from the wrist down/back/out of frame.
	var forearm := _cyl(root, "Vambrace", Vector3(side * 0.11, -0.23, 0.13),
		0.052, 0.3, steel, 0.062, Vector3.ZERO, 14)
	forearm.rotation = Vector3(deg_to_rad(42), 0, side * deg_to_rad(-30))
	# Leather cuff where the vambrace exits the frame.
	var cuff := _torus(root, "Cuff", Vector3(side * 0.17, -0.34, 0.19),
		0.048, 0.076, _flat(LEATHER.darkened(0.1)))
	cuff.rotation = Vector3(deg_to_rad(48), 0, side * deg_to_rad(-30))
	# Gauntlet palm + fingers wrapped around the grip + thumb.
	_sphere(root, "Palm", Vector3(0, -0.012, 0.012), 0.06, steel,
		Vector3(0.92, 1.12, 0.98))
	for i in 4:
		var finger := _capsule(root, "Finger",
			Vector3(-0.038 + i * 0.025, -0.055 + i * 0.012, -0.034),
			0.018, 0.09, steel)
		finger.rotation = Vector3(deg_to_rad(102), 0, deg_to_rad(88))
		_sphere(root, "Knuckle", Vector3(-0.038 + i * 0.025,
			0.024 + i * 0.009, -0.04), 0.021, steel)
	var thumb := _capsule(root, "Thumb", Vector3(side * 0.055, 0.02, -0.026),
		0.02, 0.09, steel)
	thumb.rotation = Vector3(deg_to_rad(42), 0, side * deg_to_rad(46))
	return root
