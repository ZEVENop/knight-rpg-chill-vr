class_name ClassVisuals
extends RefCounted
## ClassVisuals — rounded-primitive models for the four playable
## classes (Knight / Mage / Elf / Dwarf), their TPP hand weapons and
## FPP view-models. No BoxMesh anywhere (same rule as
## CharacterVisuals, enforced by tests).
##
## Animation pivot contract (shared with the locomotion pass):
##   Visuals/LegL, Visuals/LegR          hip pivots
##   LegL/ShinPivot (+ KneeL marker)     knee pivot
##   Visuals/ArmL, Visuals/ArmR          shoulder pivots
##   ArmL/ForearmPivot (+ ElbowL marker) elbow pivot
## ShinPivot/ForearmPivot are the names the shared Locomotion
## animator reuses when present, so class models get knee/elbow
## bend, ankle and head stabilisation for free. Hand weapons hang
## under the forearm pivot so they follow elbow bends. The Knight delegates to CharacterVisuals.build_knight and
## then has the same knee/elbow pivots injected by reparenting, so
## every class animates through one generic rig.

const SKIN := Color(0.78, 0.58, 0.44)
const ELF_SKIN := Color(0.82, 0.68, 0.55)
const LEATHER := Color(0.30, 0.20, 0.12)
const DARK := Color(0.05, 0.05, 0.08)
const GOLD := Color(0.52, 0.42, 0.24) # aged brass


# ------------------------------------------------------------------
# Rounded primitive helpers (own copies: CharacterVisuals' are
# private; these mirror its proportions/materials)
# ------------------------------------------------------------------

static func _sphere(parent: Node, node_name: String, pos: Vector3,
		radius: float, material: Material,
		scale_vec: Vector3 = Vector3.ONE,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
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
	mi.rotation = rot
	mi.visibility_range_end = 80.0
	parent.add_child(mi)
	return mi


static func _capsule(parent: Node, node_name: String, pos: Vector3,
		radius: float, height: float, material: Material,
		rot: Vector3 = Vector3.ZERO,
		scale_vec: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = maxf(height, radius * 2.0)
	mesh.radial_segments = 10
	mesh.rings = 5
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.scale = scale_vec
	mi.visibility_range_end = 80.0
	parent.add_child(mi)
	return mi


## Tapered cylinder: radius is the BOTTOM radius, top_radius the top.
static func _cyl(parent: Node, node_name: String, pos: Vector3,
		radius: float, height: float, material: Material,
		top_radius: float = -1.0, rot: Vector3 = Vector3.ZERO,
		segments: int = 14,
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
	mi.visibility_range_end = 80.0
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
	mesh.rings = 16
	mesh.ring_segments = 8
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.scale = scale_vec
	mi.visibility_range_end = 80.0
	parent.add_child(mi)
	return mi


static var _mat_cache: Dictionary = {}


## Matte desaturated cloth/skin (see CharacterVisuals._flat):
## no glossy purple/red/blue plastic on any class.
static func _flat(color: Color, emission: float = 0.0) -> Material:
	var c := color
	if emission <= 0.0:
		var grey := (c.r + c.g + c.b) / 3.0
		c = Color(lerpf(c.r, grey, 0.34), lerpf(c.g, grey, 0.34),
			lerpf(c.b, grey, 0.34)) * 0.86
		c.a = 1.0
	var key := "flat|%s|%.2f" % [c.to_html(), emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	_mat_cache[key] = m
	return m


## Weathered dark steel, matte — same finish as the knight.
static func _armor(tint: Color = Color.WHITE) -> Material:
	var lum := clampf((tint.r + tint.g + tint.b) / 3.0, 0.25, 1.05)
	var base := Color(0.30, 0.32, 0.36) * lerpf(0.72, 1.28, lum)
	base = base.lerp(Color(tint.r, tint.g, tint.b) * 0.34, 0.22)
	base.a = 1.0
	var key := "steel|%s" % base.to_html()
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = base
	m.metallic = 0.42
	m.roughness = 0.72
	_mat_cache[key] = m
	return m


static func _brass() -> Material:
	if _mat_cache.has("brass"):
		return _mat_cache["brass"]
	var m := StandardMaterial3D.new()
	m.albedo_color = GOLD
	m.metallic = 0.45
	m.roughness = 0.62
	_mat_cache["brass"] = m
	return m


# ------------------------------------------------------------------
# Rigged limbs (hip/shoulder pivot -> knee/elbow pivot)
# ------------------------------------------------------------------

## Leg on a hip pivot. opts: hip_y, hip_x, thigh_r, shin_r,
## leg_len (hip to boot centre), trousers, boot, armored.
static func _leg(parent: Node, side_name: String, side: float,
		opts: Dictionary) -> Node3D:
	var leg := Node3D.new()
	leg.name = side_name
	var hip_y := float(opts.get("hip_y", 0.95))
	var leg_len := float(opts.get("leg_len", 0.91))
	leg.position = Vector3(side * float(opts.get("hip_x", 0.15)), hip_y, 0)
	parent.add_child(leg)
	var trousers: Material = opts["trousers"]
	var thigh_r := float(opts.get("thigh_r", 0.1))
	var shin_r := float(opts.get("shin_r", 0.075))
	var knee_y := -leg_len * 0.5
	_capsule(leg, "Thigh", Vector3(0, knee_y * 0.52, 0), thigh_r,
		leg_len * 0.52, trousers)
	var knee := Node3D.new()
	knee.name = "ShinPivot"
	knee.position = Vector3(0, knee_y, -0.02)
	leg.add_child(knee)
	var knee_marker := Node3D.new()
	knee_marker.name = "KneeL" if side < 0.0 else "KneeR"
	knee.add_child(knee_marker)
	_sphere(knee, "KneeCap", Vector3.ZERO, shin_r * 1.18, trousers)
	_capsule(knee, "Shin", Vector3(0, -leg_len * 0.24, 0.01), shin_r,
		leg_len * 0.5, trousers)
	var boot_mat: Material = opts.get("boot", _flat(LEATHER.darkened(0.2)))
	_sphere(knee, "Boot", Vector3(0, -leg_len * 0.5 + 0.045, -0.045),
		shin_r * 1.15, boot_mat, Vector3(0.95, 0.68, 1.6))
	var toe := _cyl(knee, "BootToe",
		Vector3(0, -leg_len * 0.5 + 0.035, -0.045 - shin_r * 1.9),
		0.012, shin_r * 2.0, boot_mat, shin_r * 0.72,
		Vector3(deg_to_rad(-96), 0, 0), 10)
	toe.scale = Vector3(1.15, 1, 0.62)
	return leg


## Arm on a shoulder pivot, hand near (0, -arm_len, 0) of the pivot.
## opts: shoulder_y, shoulder_x, upper_r, fore_r, arm_len, sleeve,
## skin, wide_sleeve (mage robe cuff cone).
static func _arm(parent: Node, side_name: String, side: float,
		opts: Dictionary) -> Node3D:
	var arm := Node3D.new()
	arm.name = side_name
	var arm_len := float(opts.get("arm_len", 0.78))
	arm.position = Vector3(side * float(opts.get("shoulder_x", 0.36)),
		float(opts.get("shoulder_y", 1.5)), 0)
	arm.rotation.z = side * deg_to_rad(float(opts.get("splay", 7.0)))
	parent.add_child(arm)
	var sleeve: Material = opts["sleeve"]
	var skin: Material = opts.get("skin", _flat(SKIN))
	var upper_r := float(opts.get("upper_r", 0.09))
	var fore_r := float(opts.get("fore_r", 0.065))
	var elbow_y := -arm_len * 0.52
	_capsule(arm, "UpperArm", Vector3(0, elbow_y * 0.52, 0), upper_r,
		arm_len * 0.54, sleeve)
	if opts.get("wide_sleeve", false):
		# Flared robe sleeve hanging past the elbow.
		_cyl(arm, "SleeveFlare", Vector3(0, elbow_y - 0.1, 0.01),
			upper_r * 1.9, arm_len * 0.42, sleeve, upper_r * 0.95,
			Vector3.ZERO, 14)
	var elbow := Node3D.new()
	elbow.name = "ForearmPivot"
	elbow.position = Vector3(0, elbow_y, 0.01)
	arm.add_child(elbow)
	var elbow_marker := Node3D.new()
	elbow_marker.name = "ElbowL" if side < 0.0 else "ElbowR"
	elbow.add_child(elbow_marker)
	_sphere(elbow, "ElbowBall", Vector3.ZERO, fore_r * 1.15, sleeve)
	_capsule(elbow, "Forearm", Vector3(0, -arm_len * 0.22, 0), fore_r,
		arm_len * 0.46, skin if not opts.get("sleeved_fore", false)
		else sleeve)
	var hand_y := -arm_len * 0.48
	_sphere(elbow, "Hand", Vector3(0, hand_y, 0), fore_r * 1.08, skin,
		Vector3(0.85, 1.15, 0.9))
	for i in 4:
		_capsule(elbow, "Finger",
			Vector3(-0.038 + i * 0.025, hand_y - 0.07, -0.014),
			0.014, 0.07, skin, Vector3(deg_to_rad(24), 0, 0))
	return arm


## Head with eyes/nose/brows/ears. Returns head centre y used.
static func _head(parent: Node, y: float, skin: Color, hair: Color,
		radius: float = 0.118, pointed_ears: bool = false) -> void:
	_sphere(parent, "Head", Vector3(0, y, 0), radius, _flat(skin),
		Vector3(0.92, 1.08, 0.98))
	_sphere(parent, "Jaw", Vector3(0, y - radius * 0.68, -0.03),
		radius * 0.72, _flat(skin), Vector3(0.85, 0.8, 0.9))
	for side in [-1.0, 1.0]:
		_sphere(parent, "Eye",
			Vector3(side * radius * 0.36, y + 0.012, -radius * 0.9),
			0.017, _flat(DARK))
		_capsule(parent, "Brow",
			Vector3(side * radius * 0.36, y + radius * 0.36,
				-radius * 0.88),
			0.011, 0.055, _flat(hair.darkened(0.2)),
			Vector3(0, 0, deg_to_rad(90)))
		if pointed_ears:
			# Long tapered ear sweeping up and out.
			_cyl(parent, "Ear",
				Vector3(side * (radius + 0.07), y + 0.06, 0.01),
				0.034, 0.24, _flat(skin), 0.004,
				Vector3(0, 0, side * deg_to_rad(-58)), 10)
		else:
			_sphere(parent, "Ear",
				Vector3(side * radius * 0.92, y - 0.01, 0), 0.032,
				_flat(skin), Vector3(0.5, 1, 0.8))
	_sphere(parent, "Nose", Vector3(0, y - radius * 0.24, -radius * 0.98),
		0.028, _flat(skin.darkened(0.07)), Vector3(0.8, 1.15, 0.9))
	_capsule(parent, "Mouth", Vector3(0, y - radius * 0.64, -radius * 0.85),
		0.01, 0.05, _flat(Color(0.62, 0.34, 0.3)),
		Vector3(0, 0, deg_to_rad(90)))


## Long beard: tapered cone + cheek masses + moustache.
static func _beard(parent: Node, y: float, color: Color,
		length: float = 0.52, width: float = 0.14,
		braids: bool = false, z: float = -0.16) -> void:
	var mat := _flat(color)
	_cyl(parent, "Beard", Vector3(0, y - length * 0.42, z), 0.035,
		length, mat, width, Vector3(deg_to_rad(-6), 0, 0), 14,
		Vector3(1.05, 1, 0.72))
	for side in [-1.0, 1.0]:
		_sphere(parent, "BeardCheek",
			Vector3(side * width * 0.72, y - 0.1, z + 0.04), width * 0.55,
			mat, Vector3(0.8, 1.35, 0.8))
	_sphere(parent, "Moustache", Vector3(0, y - 0.1, z + 0.005), 0.055, mat,
		Vector3(1.6, 0.55, 0.7))
	if braids:
		for side in [-1.0, 1.0]:
			var braid := _capsule(parent, "BeardBraid",
				Vector3(side * width * 0.85, y - length * 0.55, z - 0.01),
				0.038, length * 0.8, _flat(color.darkened(0.12)),
				Vector3(deg_to_rad(-4), 0, side * deg_to_rad(5)))
			braid.scale = Vector3(1, 1, 0.8)
			for i in 3:
				_torus(parent, "BraidRing",
					Vector3(side * width * 0.85,
						y - length * (0.32 + i * 0.24), z - 0.025),
					0.03, 0.045, _brass())


# ------------------------------------------------------------------
# Class weapons (grip at origin, weapon extends +Y like the sword)
# ------------------------------------------------------------------

## Wizard staff: twisted shaft, gold claw prongs, glowing orb.
## Tier raises orb size/glow and shifts its colour.
static func build_staff(parent: Node, pos: Vector3, rot: Vector3,
		tier: int = 0) -> Node3D:
	var staff := Node3D.new()
	staff.name = "Staff"
	staff.position = pos
	staff.rotation = rot
	parent.add_child(staff)
	var style := CharacterVisuals.weapon_style(tier)
	var orb_colors := [Color(1.0, 0.55, 0.2), Color(1.0, 0.45, 0.15),
		Color(0.45, 0.8, 1.0), Color(0.75, 0.5, 1.0),
		Color(1.25, 0.7, 0.3)]
	var orb_color: Color = orb_colors[clampi(tier, 0, 4)]
	var wood := PixelMaterials.named("wood_planks", Vector3.ONE,
		Color(0.85, 0.72, 0.6))
	_cyl(staff, "Shaft", Vector3(0, 0.28, 0), 0.032, 1.72, wood, 0.024,
		Vector3.ZERO, 12)
	for i in 5:
		_torus(staff, "ShaftWrap", Vector3(0, -0.32 + i * 0.3, 0),
			0.026, 0.04, _flat(LEATHER.darkened(0.15)))
	_sphere(staff, "PommelGem", Vector3(0, -0.62, 0), 0.045,
		_flat(orb_color, 0.8))
	# Gold collar + three claw prongs cradling the orb.
	_torus(staff, "Collar", Vector3(0, 1.08, 0), 0.04, 0.075,
		_brass())
	for i in 3:
		var angle := TAU * float(i) / 3.0
		var claw_pos := Vector3(cos(angle) * 0.085, 1.24, sin(angle) * 0.085)
		_cyl(staff, "Claw", claw_pos, 0.02, 0.3,
			_brass(), 0.004,
			Vector3(sin(angle) * deg_to_rad(24), 0,
				-cos(angle) * deg_to_rad(24)), 8)
	var orb_r := 0.105 + float(clampi(tier, 0, 4)) * 0.012
	_sphere(staff, "Orb", Vector3(0, 1.3, 0), orb_r,
		_flat(orb_color, 1.6 + float(style[2])))
	_sphere(staff, "OrbCore", Vector3(0, 1.3, 0), orb_r * 0.55,
		_flat(Color(1.3, 1.15, 0.85), 2.2))
	return staff


## Rotation.x aligning a capsule's +Y axis with a YZ-plane
## direction (capsules are symmetric, so sign of Y is folded).
static func _yz_angle(direction: Vector3) -> float:
	var d := direction.normalized()
	if d.y < 0.0:
		d = -d
	return atan2(d.z, d.y)


## Elf longbow: segmented curved limbs, string, nocked arrow.
## Grip at origin, limbs along +-Y curving toward -Z (target side),
## string on the +Z (archer) side, arrow pointing -Z.
static func build_bow(parent: Node, pos: Vector3, rot: Vector3,
		tier: int = 0, with_arrow: bool = true) -> Node3D:
	var bow := Node3D.new()
	bow.name = "Bow"
	bow.position = pos
	bow.rotation = rot
	parent.add_child(bow)
	var style := CharacterVisuals.weapon_style(tier)
	var wood := PixelMaterials.named("wood_planks", Vector3.ONE,
		Color(0.72, 0.58, 0.42) if tier < 3 else Color(0.9, 0.8, 0.6))
	# Grip wrap at centre.
	_capsule(bow, "Grip", Vector3.ZERO, 0.032, 0.24, _flat(LEATHER))
	var half := 0.72
	var segments := 6
	var tips: Array = []
	for dir in [-1.0, 1.0]:
		var prev := Vector3(0, dir * 0.08, 0)
		for i in range(1, segments + 1):
			var t := float(i) / float(segments)
			var point := Vector3(0, dir * half * t,
				-0.3 * sin(t * PI * 0.62))
			var mid := (prev + point) * 0.5
			var length := prev.distance_to(point)
			var limb := _capsule(bow, "Limb", mid,
				lerpf(0.04, 0.02, t), length + 0.05, wood)
			limb.rotation.x = _yz_angle(point - prev)
			prev = point
		tips.append(prev)
		_sphere(bow, "LimbTip", prev, 0.028,
			_brass() if tier >= 2
			else _flat(LEATHER.darkened(0.2)))
		if tier >= 3:
			_sphere(bow, "LimbGem", Vector3(0, dir * half * 0.55, -0.24),
				0.03, _flat(Color(0.4, 1.0, 0.55), 1.2))
	# String: two thin segments from tips to the nock point.
	var nock := Vector3(0, 0, 0.16)
	for tip in tips:
		var tip_pos: Vector3 = tip
		var mid := (tip_pos + nock) * 0.5
		var string_seg := _capsule(bow, "String", mid, 0.006,
			tip_pos.distance_to(nock), _flat(Color(0.92, 0.9, 0.82)))
		string_seg.rotation.x = _yz_angle(nock - tip_pos)
	if with_arrow:
		var arrow := build_arrow(bow, Vector3(0, 0, -0.28),
			Vector3(deg_to_rad(-90), 0, 0))
		arrow.scale = Vector3.ONE * 0.95
	if float(style[2]) > 0.0:
		_sphere(bow, "GripGlow", Vector3(0, 0, -0.04), 0.045,
			_flat(Color(0.5, 1.1, 0.6), float(style[2])))
	return bow


## Single arrow: shaft +Y, steel head at top, feather fletching.
static func build_arrow(parent: Node, pos: Vector3, rot: Vector3) -> Node3D:
	var arrow := Node3D.new()
	arrow.name = "Arrow"
	arrow.position = pos
	arrow.rotation = rot
	parent.add_child(arrow)
	_cyl(arrow, "Shaft", Vector3.ZERO, 0.011, 0.78,
		PixelMaterials.named("wood_planks"), 0.009, Vector3.ZERO, 8)
	_cyl(arrow, "Head", Vector3(0, 0.45, 0), 0.03, 0.14,
		_armor(Color(0.95, 0.97, 1.0)), 0.003, Vector3.ZERO, 8)
	for i in 3:
		var angle := TAU * float(i) / 3.0
		var feather := _capsule(arrow, "Fletching",
			Vector3(cos(angle) * 0.035, -0.32, sin(angle) * 0.035),
			0.028, 0.16, _flat(Color(0.35, 0.65, 0.3)
			if i % 2 == 0 else Color(0.9, 0.88, 0.8)),
			Vector3(sin(angle) * deg_to_rad(18), 0,
				-cos(angle) * deg_to_rad(18)))
		feather.scale = Vector3(1, 1, 0.3)
	return arrow


## Dwarf battle axe: haft +Y, crescent blade at the top facing -Z.
static func build_axe(parent: Node, pos: Vector3, rot: Vector3,
		tier: int = 0) -> Node3D:
	var axe := Node3D.new()
	axe.name = "Axe"
	axe.position = pos
	axe.rotation = rot
	parent.add_child(axe)
	var style := CharacterVisuals.weapon_style(tier)
	var steel := _armor(style[1])
	if float(style[2]) > 0.0:
		steel = _flat(style[1], float(style[2]))
	_cyl(axe, "Haft", Vector3(0, 0.22, 0), 0.034, 1.05,
		PixelMaterials.named("wood_planks", Vector3.ONE,
			Color(0.8, 0.66, 0.5)), 0.03, Vector3.ZERO, 12)
	for i in 4:
		_torus(axe, "HaftWrap", Vector3(0, -0.18 + i * 0.11, 0),
			0.028, 0.043, _flat(LEATHER.darkened(0.2)))
	_sphere(axe, "Pommel", Vector3(0, -0.34, 0), 0.05, steel,
		Vector3(1, 0.85, 1))
	# Head block + crescent blade (flattened ellipsoid) + edge + spike.
	_sphere(axe, "HeadBlock", Vector3(0, 0.72, 0), 0.09, steel,
		Vector3(0.85, 1.15, 1.0))
	var blade := _sphere(axe, "Blade", Vector3(0, 0.72, -0.17), 0.24,
		steel, Vector3(0.16, 1.25, 0.95))
	blade.rotation.x = deg_to_rad(-8)
	var edge := _sphere(axe, "Edge", Vector3(0, 0.72, -0.36), 0.2,
		_armor(Color(1.05, 1.08, 1.12)), Vector3(0.07, 1.3, 0.55))
	edge.rotation.x = deg_to_rad(-8)
	# Back spike + top spike + rune gem.
	_cyl(axe, "BackSpike", Vector3(0, 0.72, 0.17), 0.035, 0.24, steel,
		0.004, Vector3(deg_to_rad(90), 0, 0), 10)
	_cyl(axe, "TopSpike", Vector3(0, 0.95, 0), 0.03, 0.22, steel, 0.004,
		Vector3.ZERO, 10)
	_sphere(axe, "RuneGem", Vector3(0.055, 0.72, -0.05), 0.04,
		_flat(Color(0.3, 0.75, 1.0), 1.1))
	_sphere(axe, "RuneGem", Vector3(-0.055, 0.72, -0.05), 0.04,
		_flat(Color(0.3, 0.75, 1.0), 1.1))
	return axe


## Fireball projectile visual: emissive core + flame shell + light.
static func build_fireball(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "FireballVisual"
	parent.add_child(root)
	_sphere(root, "Core", Vector3.ZERO, 0.13,
		_flat(Color(1.35, 0.95, 0.45), 2.4))
	_sphere(root, "Flame", Vector3(0, 0, 0.1), 0.19,
		_flat(Color(1.2, 0.5, 0.15), 1.8), Vector3(0.9, 0.9, 1.5))
	_sphere(root, "Tail", Vector3(0, 0, 0.34), 0.12,
		_flat(Color(0.95, 0.32, 0.1), 1.4), Vector3(0.7, 0.7, 1.6))
	var light := OmniLight3D.new()
	light.name = "FireLight"
	light.light_color = Color(1.0, 0.55, 0.25)
	light.light_energy = 1.6
	light.omni_range = 5.0
	root.add_child(light)
	return root


## FPP view-model for a class, grip at origin extending +Y so the
## existing Combat swing poses animate it like the sword.
static func build_viewmodel(class_id: String, parent: Node,
		tier: int) -> Node3D:
	var weapon: Node3D
	match class_id:
		"mage":
			weapon = build_staff(parent, Vector3.ZERO, Vector3.ZERO, tier)
			weapon.scale = Vector3.ONE * 0.78
		"elf":
			weapon = build_bow(parent, Vector3(0, 0.18, -0.1),
				Vector3(deg_to_rad(-6), deg_to_rad(8), 0), tier)
			weapon.scale = Vector3.ONE * 0.92
		"dwarf":
			weapon = build_axe(parent, Vector3.ZERO, Vector3.ZERO, tier)
			weapon.scale = Vector3.ONE * 0.95
		_:
			weapon = CharacterVisuals.build_sword_tier(parent,
				Vector3.ZERO, Vector3.ZERO, tier)
			weapon.scale = Vector3.ONE * 0.92
	# Player._on_equipment_changed looks for "Sword" in the pivot.
	weapon.name = "Sword"
	return weapon


# ------------------------------------------------------------------
# Knight pivot injection (delegate model -> shared rig)
# ------------------------------------------------------------------

## Give a CharacterVisuals knight the Knee/Elbow pivots the other
## classes are built with, by reparenting everything below the
## thigh/upper-arm into a new joint pivot. No-op when the model
## already has them (locomotion pass may add them natively).
static func ensure_joint_pivots(model: Node3D) -> void:
	_inject_joint(model, "LegL", "ShinPivot", "KneeL",
		Vector3(0, -0.44, -0.02))
	_inject_joint(model, "LegR", "ShinPivot", "KneeR",
		Vector3(0, -0.44, -0.02))
	_inject_joint(model, "ArmL", "ForearmPivot", "ElbowL",
		Vector3(0, -0.36, 0.01))
	_inject_joint(model, "ArmR", "ForearmPivot", "ElbowR",
		Vector3(0, -0.36, 0.01))


static func _inject_joint(model: Node3D, limb_name: String,
		joint_name: String, marker_name: String,
		joint_pos: Vector3) -> void:
	var limb := model.get_node_or_null(limb_name) as Node3D
	if limb == null or limb.get_node_or_null(joint_name) != null:
		return
	var joint := Node3D.new()
	joint.name = joint_name
	joint.position = joint_pos
	limb.add_child(joint)
	var marker := Node3D.new()
	marker.name = marker_name
	joint.add_child(marker)
	# Everything except the first mesh (thigh / upper arm) moves
	# under the joint, keeping its world offset within the limb.
	var children := limb.get_children()
	for i in range(1, children.size()):
		var child := children[i] as Node3D
		if child == null or child == joint:
			continue
		limb.remove_child(child)
		child.position -= joint_pos
		joint.add_child(child)


# ------------------------------------------------------------------
# Class models. opts: weapon_tier, armor_tier, scale
# ------------------------------------------------------------------

static func build_class_model(class_id: String, parent: Node,
		opts: Dictionary = {}) -> Node3D:
	# v0.4.4: real CC0 GLB heroes replace the primitive models;
	# procedural builders remain as the missing-asset fallback.
	var hero := HeroModels.build(class_id, parent, opts)
	if hero != null:
		return hero
	match class_id:
		"mage":
			return build_mage(parent, opts)
		"elf":
			return build_elf(parent, opts)
		"dwarf":
			return build_dwarf(parent, opts)
		_:
			# Player knight = reference sheet look (feather plume,
			# long tattered crimson cape, no tabard, RightHand
			# longsword blade-forward in guard).
			var knight := CharacterVisuals.build_knight(parent, {
				"cape": true,
				"reference": true,
				"plume": Color(0.42, 0.12, 0.13),
				"weapon_tier": int(opts.get("weapon_tier", 0)),
				"armor_tier": int(opts.get("armor_tier", 0)),
				"scale": float(opts.get("scale", 1.0)),
			})
			ensure_joint_pivots(knight)
			return knight


static func build_mage(parent: Node, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * float(opts.get("scale", 1.0))
	parent.add_child(root)
	var robe: Color = opts.get("robe_color", Color(0.24, 0.22, 0.36))
	var robe_dark := robe.darkened(0.28)
	var trim: Color = opts.get("trim_color", Color(0.58, 0.48, 0.3))
	var armor_tier := int(opts.get("armor_tier", 0))
	if armor_tier >= 2:
		robe = robe.lightened(0.12)
	if armor_tier >= 3:
		trim = trim.lightened(0.1)
	# Legs mostly hidden under the robe; boots peek out when walking.
	var leg_opts := {"hip_y": 0.95, "hip_x": 0.14, "leg_len": 0.91,
		"thigh_r": 0.09, "shin_r": 0.068,
		"trousers": _flat(robe_dark),
		"boot": _flat(Color(0.3, 0.2, 0.12))}
	_leg(root, "LegL", -1.0, leg_opts)
	_leg(root, "LegR", 1.0, leg_opts)
	# Flowing robe cone + hem + front panel with gold stars.
	_cyl(root, "Robe", Vector3(0, 0.68, 0), 0.38, 1.04, _flat(robe), 0.21,
		Vector3.ZERO, 20, Vector3(1, 1, 0.86))
	_torus(root, "RobeHem", Vector3(0, 0.18, 0), 0.32, 0.39,
		_flat(robe_dark), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1, 0.86, 0.45))
	_capsule(root, "RobePanel", Vector3(0, 0.72, -0.3), 0.13, 0.95,
		_flat(robe_dark), Vector3(deg_to_rad(9), 0, 0),
		Vector3(1.5, 1, 0.32))
	for i in 5:
		_sphere(root, "RobeStar",
			Vector3(sin(float(i) * 2.4) * 0.16, 0.35 + i * 0.24,
				-0.36 + absf(sin(float(i) * 2.4)) * 0.05),
			0.032, _flat(trim, 0.55), Vector3(1, 1, 0.4))
	# Torso, shoulders, rope belt, collar, amulet.
	_sphere(root, "Torso", Vector3(0, 1.26, 0), 0.235, _flat(robe),
		Vector3(1.0, 1.14, 0.74))
	_sphere(root, "Shoulders", Vector3(0, 1.44, 0), 0.21, _flat(robe),
		Vector3(1.3, 0.6, 0.8))
	_torus(root, "Belt", Vector3(0, 1.1, 0), 0.22, 0.285,
		_flat(Color(0.72, 0.58, 0.34)), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1.04, 0.8, 0.6))
	_capsule(root, "BeltKnot", Vector3(0.1, 0.98, -0.24), 0.035, 0.24,
		_flat(Color(0.72, 0.58, 0.34)), Vector3(deg_to_rad(10), 0, 0))
	_torus(root, "Collar", Vector3(0, 1.5, 0), 0.1, 0.15,
		_flat(trim), Vector3(deg_to_rad(90), 0, 0), Vector3(1, 0.9, 0.6))
	_sphere(root, "Amulet", Vector3(0, 1.38, -0.19), 0.042,
		_flat(Color(0.35, 0.55, 0.62), 0.9), Vector3(0.85, 1.1, 0.5))
	# Potion pouch on the belt.
	_sphere(root, "Pouch", Vector3(-0.26, 1.02, -0.08), 0.09,
		_flat(LEATHER), Vector3(1, 1.1, 0.85))
	_cyl(root, "PouchFlask", Vector3(-0.26, 1.14, -0.08), 0.035, 0.1,
		_flat(Color(0.4, 0.9, 0.5), 0.7), 0.02, Vector3.ZERO, 10)
	var arm_opts := {"shoulder_y": 1.42, "shoulder_x": 0.29,
		"arm_len": 0.78, "upper_r": 0.1, "fore_r": 0.06,
		"sleeve": _flat(robe), "wide_sleeve": true}
	var arm_l := _arm(root, "ArmL", -1.0, arm_opts)
	var arm_r := _arm(root, "ArmR", 1.0, arm_opts)
	# Spellbook tucked under the left arm (rounded cover + pages).
	var elbow_l := arm_l.get_node("ForearmPivot") as Node3D
	_capsule(elbow_l, "Spellbook", Vector3(-0.13, -0.3, -0.02), 0.11,
		0.34, _flat(Color(0.45, 0.16, 0.2)), Vector3.ZERO,
		Vector3(1.25, 1, 0.42))
	_capsule(elbow_l, "SpellbookPages", Vector3(-0.13, -0.3, -0.05),
		0.085, 0.28, _flat(Color(0.94, 0.9, 0.78)), Vector3.ZERO,
		Vector3(1.15, 1, 0.26))
	_sphere(elbow_l, "SpellbookGem", Vector3(-0.13, -0.3, -0.09), 0.035,
		_flat(Color(0.45, 0.85, 1.0), 1.0), Vector3(1, 1, 0.5))
	# Staff in the right hand, butt near the ground.
	var elbow_r := arm_r.get_node("ForearmPivot") as Node3D
	var staff := build_staff(elbow_r, Vector3(0.05, -0.28, -0.06),
		Vector3(deg_to_rad(-4), 0, deg_to_rad(-7)),
		int(opts.get("weapon_tier", 0)))
	staff.scale = Vector3.ONE * 0.92
	# Head, long white beard, bushy brows, pointed hat.
	_head(root, 1.66, SKIN, opts.get("hair_color", Color(0.66, 0.65, 0.63)))
	_beard(root, 1.6, opts.get("hair_color", Color(0.66, 0.65, 0.63)), 0.55, 0.12)
	for side in [-1.0, 1.0]:
		_capsule(root, "Brow", Vector3(side * 0.045, 1.71, -0.11),
			0.02, 0.09, _flat(Color(0.68, 0.67, 0.65)),
			Vector3(0, 0, deg_to_rad(90)))
		_capsule(root, "HairBack", Vector3(side * 0.115, 1.52, 0.03),
			0.055, 0.42, _flat(Color(0.66, 0.65, 0.63)))
	_cyl(root, "HatBrim", Vector3(0, 1.79, 0), 0.29, 0.035, _flat(robe),
		0.33, Vector3(deg_to_rad(3), 0, deg_to_rad(-2)), 22)
	_cyl(root, "HatTop", Vector3(0.02, 1.97, 0.01), 0.17, 0.42,
		_flat(robe), 0.02, Vector3(deg_to_rad(5), 0, deg_to_rad(-7)), 18)
	# Bent hat tip flopping to one side.
	_cyl(root, "Plume", Vector3(0.11, 2.15, 0.03), 0.04, 0.2,
		_flat(robe_dark), 0.008, Vector3(0, 0, deg_to_rad(-52)), 12)
	_torus(root, "BrowBand", Vector3(0.005, 1.85, 0.005), 0.145, 0.19,
		_flat(trim), Vector3(deg_to_rad(90), 0, 0), Vector3(1, 1, 0.55))
	_sphere(root, "CrownGem", Vector3(0, 1.85, -0.18), 0.038,
		_brass(), Vector3(1.2, 0.9, 0.45))
	for i in 4:
		var angle := float(i) * 1.7 + 0.5
		_sphere(root, "CrownGem",
			Vector3(cos(angle) * 0.13, 1.95 + i * 0.08, sin(angle) * 0.13),
			0.028, _flat(trim, 0.6), Vector3(1, 1, 0.5))
	return root


static func build_elf(parent: Node, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * float(opts.get("scale", 1.0))
	parent.add_child(root)
	var tunic: Color = opts.get("tunic_color", Color(0.26, 0.38, 0.27))
	var cloak: Color = opts.get("cloak_color", Color(0.18, 0.3, 0.21))
	var hair: Color = opts.get("hair_color", Color(0.72, 0.62, 0.42))
	var armor_tier := int(opts.get("armor_tier", 0))
	if armor_tier >= 2:
		tunic = Color(0.3, 0.44, 0.3)
	# Slender long legs, soft boots.
	var leg_opts := {"hip_y": 0.98, "hip_x": 0.12, "leg_len": 0.94,
		"thigh_r": 0.082, "shin_r": 0.06,
		"trousers": _flat(Color(0.32, 0.3, 0.24)),
		"boot": _flat(Color(0.36, 0.26, 0.16))}
	_leg(root, "LegL", -1.0, leg_opts)
	_leg(root, "LegR", 1.0, leg_opts)
	# Leaf-cut tunic skirt, slim torso, chest strap, belt.
	_cyl(root, "TunicSkirt", Vector3(0, 0.94, 0), 0.3, 0.42,
		_flat(tunic), 0.21, Vector3.ZERO, 18, Vector3(1, 1, 0.8))
	for i in 6:
		var angle := TAU * float(i) / 6.0
		_cyl(root, "TunicLeaf",
			Vector3(cos(angle) * 0.27, 0.72, sin(angle) * 0.22), 0.012,
			0.2, _flat(cloak), 0.07, Vector3(deg_to_rad(180), 0, 0), 8)
	_sphere(root, "Torso", Vector3(0, 1.3, 0), 0.215, _flat(tunic),
		Vector3(0.92, 1.18, 0.68))
	_sphere(root, "Shoulders", Vector3(0, 1.47, 0), 0.19, _flat(tunic),
		Vector3(1.25, 0.58, 0.75))
	_capsule(root, "ChestStrap", Vector3(0, 1.36, -0.155), 0.045, 0.52,
		_flat(LEATHER), Vector3(0, 0, deg_to_rad(38)),
		Vector3(1, 1, 0.45))
	_torus(root, "Belt", Vector3(0, 1.13, 0), 0.185, 0.245,
		_flat(LEATHER), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1.02, 0.78, 0.6))
	_sphere(root, "Buckle", Vector3(0, 1.13, -0.2), 0.045,
		_brass(), Vector3(1.25, 0.9, 0.45))
	_sphere(root, "LeafPendant", Vector3(0, 1.5, -0.17), 0.04,
		_flat(Color(0.38, 0.6, 0.4), 0.7), Vector3(0.7, 1.2, 0.4))
	# Flowing cloak + hood resting behind the head.
	_capsule(root, "Cloak", Vector3(0, 1.05, 0.22), 0.24, 1.15,
		_flat(cloak), Vector3(deg_to_rad(-7), 0, 0),
		Vector3(1.08, 1, 0.18))
	for side in [-1.0, 1.0]:
		_sphere(root, "CloakClasp", Vector3(side * 0.15, 1.58, -0.15),
			0.035, _brass())
	_sphere(root, "HatTop", Vector3(0, 1.68, 0.09), 0.16, _flat(cloak),
		Vector3(1.0, 1.05, 0.95))
	_cyl(root, "Plume", Vector3(0, 1.55, 0.23), 0.018, 0.3,
		_flat(cloak.darkened(0.15)), 0.1,
		Vector3(deg_to_rad(38), 0, 0), 12)
	# Quiver on the back with spare arrows.
	_cyl(root, "Quiver", Vector3(0.16, 1.34, 0.24), 0.085, 0.52,
		_flat(LEATHER.darkened(0.1)), 0.1,
		Vector3(deg_to_rad(14), 0, deg_to_rad(-16)), 14)
	for i in 3:
		var spare := build_arrow(root,
			Vector3(0.1 + i * 0.06, 1.66, 0.3),
			Vector3(deg_to_rad(14), 0, deg_to_rad(-16)))
		spare.scale = Vector3.ONE * 0.62
	var arm_opts := {"shoulder_y": 1.45, "shoulder_x": 0.26,
		"arm_len": 0.8, "upper_r": 0.072, "fore_r": 0.052,
		"sleeve": _flat(tunic), "skin": _flat(ELF_SKIN)}
	var arm_l := _arm(root, "ArmL", -1.0, arm_opts)
	var arm_r := _arm(root, "ArmR", 1.0, arm_opts)
	# Leather bracers.
	for arm in [arm_l, arm_r]:
		var elbow := arm.get_node("ForearmPivot") as Node3D
		_cyl(elbow, "Bracer", Vector3(0, -0.2, 0), 0.062, 0.24,
			_flat(LEATHER), 0.07, Vector3.ZERO, 12)
	# Bow in the left hand, dagger at the right hip.
	var elbow_l := arm_l.get_node("ForearmPivot") as Node3D
	var bow := build_bow(elbow_l, Vector3(0, -0.4, -0.06),
		Vector3(deg_to_rad(-4), 0, deg_to_rad(4)),
		int(opts.get("weapon_tier", 0)))
	bow.scale = Vector3.ONE * 1.12
	var dagger := CharacterVisuals.build_sword(root,
		Vector3(0.24, 1.06, -0.05),
		Vector3(deg_to_rad(168), 0, deg_to_rad(-14)), 0.34,
		Color(0.55, 0.57, 0.6))
	dagger.scale = Vector3.ONE * 0.8
	# Head: pointed ears, long hair, gold circlet with gem.
	_head(root, 1.7, ELF_SKIN, hair, 0.115, true)
	_sphere(root, "Hair", Vector3(0, 1.75, 0.035), 0.122, _flat(hair),
		Vector3(0.95, 0.9, 1.0))
	_capsule(root, "HairBack", Vector3(0, 1.42, 0.11), 0.1, 0.58,
		_flat(hair), Vector3(deg_to_rad(5), 0, 0), Vector3(1.05, 1, 0.5))
	for side in [-1.0, 1.0]:
		_capsule(root, "HairBack", Vector3(side * 0.11, 1.52, -0.04),
			0.04, 0.44, _flat(hair))
	_torus(root, "CrownBand", Vector3(0, 1.79, 0), 0.105, 0.132,
		_brass(), Vector3(deg_to_rad(90), 0, 0),
		Vector3(0.95, 1.0, 0.5))
	_sphere(root, "CrownGem", Vector3(0, 1.77, -0.12), 0.028,
		_flat(Color(0.35, 0.6, 0.4), 0.8), Vector3(0.8, 1.1, 0.5))
	return root


static func build_dwarf(parent: Node, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * float(opts.get("scale", 1.0))
	parent.add_child(root)
	root.scale = Vector3.ONE * (float(opts.get("scale", 1.0)) * 0.88)
	var beard_color: Color = opts.get("beard_color", Color(0.55, 0.32, 0.18))
	var armor_tier := int(opts.get("armor_tier", 0))
	var steel := _armor(Color(0.55, 0.52, 0.48) if armor_tier < 2
		else Color(0.68, 0.65, 0.58))
	var tunic: Color = opts.get("tunic_color", Color(0.42, 0.26, 0.19))
	# Short, thick legs in armoured greaves, heavy boots.
	var leg_opts := {"hip_y": 0.64, "hip_x": 0.17, "leg_len": 0.6,
		"thigh_r": 0.13, "shin_r": 0.105,
		"trousers": steel,
		"boot": _flat(Color(0.28, 0.18, 0.1))}
	_leg(root, "LegL", -1.0, leg_opts)
	_leg(root, "LegR", 1.0, leg_opts)
	# Fauld skirt + huge barrel torso + belly plate.
	_cyl(root, "Faulds", Vector3(0, 0.68, 0), 0.36, 0.26, steel, 0.3,
		Vector3.ZERO, 18, Vector3(1, 1, 0.82))
	_sphere(root, "Breastplate", Vector3(0, 1.02, 0), 0.34, steel,
		Vector3(1.12, 1.05, 0.82))
	_sphere(root, "Belly", Vector3(0, 0.86, -0.14), 0.24, steel,
		Vector3(1.05, 0.95, 0.75))
	_capsule(root, "ChestRune", Vector3(0, 1.12, -0.29), 0.04, 0.3,
		_flat(Color(0.35, 0.55, 0.62), 0.8), Vector3.ZERO,
		Vector3(1, 1, 0.4))
	# Wide belt, giant buckle, ale mug + pouch hanging off it.
	_torus(root, "Belt", Vector3(0, 0.78, 0), 0.29, 0.37,
		_flat(LEATHER.darkened(0.15)), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1.08, 0.82, 0.62))
	_sphere(root, "Buckle", Vector3(0, 0.78, -0.31), 0.085,
		_brass(), Vector3(1.3, 0.95, 0.45))
	_cyl(root, "AleMug", Vector3(-0.34, 0.66, -0.06), 0.07, 0.15,
		PixelMaterials.named("wood_planks"), 0.08, Vector3.ZERO, 12)
	_torus(root, "MugHandle", Vector3(-0.42, 0.66, -0.06), 0.035, 0.06,
		_flat(LEATHER), Vector3(0, deg_to_rad(90), 0))
	_sphere(root, "Pouch", Vector3(0.33, 0.64, -0.04), 0.1,
		_flat(LEATHER), Vector3(1, 1.1, 0.85))
	# Massive pauldrons with gold trim.
	for side in [-1.0, 1.0]:
		_sphere(root, "Pauldron", Vector3(side * 0.44, 1.24, 0), 0.19,
			steel, Vector3(1.05, 0.9, 1.05))
		_torus(root, "PauldronLame", Vector3(side * 0.46, 1.12, 0),
			0.13, 0.185, steel, Vector3(deg_to_rad(90), 0, 0),
			Vector3(1, 1, 0.55))
		_sphere(root, "PauldronTrim", Vector3(side * 0.44, 1.36, 0), 0.11,
			_brass(), Vector3(1.25, 0.4, 1.25))
	# Thick arms, armoured vambraces, big hands.
	var arm_opts := {"shoulder_y": 1.18, "shoulder_x": 0.44,
		"arm_len": 0.66, "upper_r": 0.125, "fore_r": 0.1,
		"sleeve": _flat(tunic), "sleeved_fore": true, "splay": 10.0}
	var arm_l := _arm(root, "ArmL", -1.0, arm_opts)
	var arm_r := _arm(root, "ArmR", 1.0, arm_opts)
	for arm in [arm_l, arm_r]:
		var elbow := arm.get_node("ForearmPivot") as Node3D
		_cyl(elbow, "Vambrace", Vector3(0, -0.16, 0), 0.105, 0.26,
			steel, 0.12, Vector3.ZERO, 14)
		_torus(elbow, "Cuff", Vector3(0, -0.3, 0), 0.09, 0.125, steel)
	# Battle axe in the right hand; small shield strapped on back.
	var elbow_r := arm_r.get_node("ForearmPivot") as Node3D
	var axe := build_axe(elbow_r, Vector3(0.03, -0.32, -0.06),
		Vector3(deg_to_rad(-18), 0, deg_to_rad(-6)),
		int(opts.get("weapon_tier", 0)))
	axe.scale = Vector3.ONE * 1.12
	var back_shield := CharacterVisuals.build_shield(root,
		Vector3(0, 1.02, 0.3), Vector3(deg_to_rad(6), deg_to_rad(180), 0))
	back_shield.scale = Vector3.ONE * 0.85
	# Big head, huge braided beard over the chest.
	_head(root, 1.44, SKIN, beard_color, 0.14)
	_sphere(root, "Nose", Vector3(0, 1.4, -0.165), 0.045,
		_flat(SKIN.darkened(0.1)), Vector3(0.9, 1.1, 0.9))
	_beard(root, 1.38, beard_color, 0.66, 0.185, true, -0.27)
	for side in [-1.0, 1.0]:
		_capsule(root, "Brow", Vector3(side * 0.062, 1.51, -0.15),
			0.024, 0.1, _flat(beard_color.darkened(0.15)),
			Vector3(0, 0, deg_to_rad(90)))
		_capsule(root, "HairBack", Vector3(side * 0.16, 1.3, 0.04),
			0.065, 0.4, _flat(beard_color))
	# Horned helmet: dome, brow band, nasal, curved horns.
	_sphere(root, "HelmetDome", Vector3(0, 1.54, 0.01), 0.17, steel,
		Vector3(0.98, 0.92, 1.0))
	_torus(root, "BrowBand", Vector3(0, 1.5, 0), 0.145, 0.18,
		_brass(), Vector3(deg_to_rad(90), 0, 0),
		Vector3(0.98, 1.0, 0.55))
	_capsule(root, "Nasal", Vector3(0, 1.42, -0.185), 0.028, 0.16, steel)
	_cyl(root, "Plume", Vector3(0, 1.78, 0.01), 0.035, 0.16, steel,
		0.004, Vector3.ZERO, 10)
	for side in [-1.0, 1.0]:
		# Two-segment curved horn sweeping out and up.
		_cyl(root, "Horn", Vector3(side * 0.26, 1.58, 0.01), 0.055, 0.3,
			_flat(Color(0.7, 0.65, 0.54)), 0.04,
			Vector3(0, 0, side * deg_to_rad(-72)), 12)
		_cyl(root, "HornTip", Vector3(side * 0.42, 1.72, 0.01), 0.04, 0.3,
			_flat(Color(0.72, 0.67, 0.56)), 0.006,
			Vector3(0, 0, side * deg_to_rad(-28)), 12)
		_torus(root, "Horn", Vector3(side * 0.19, 1.55, 0.01),
			0.045, 0.07, _brass(),
			Vector3(0, 0, side * deg_to_rad(-72)))
	return root
