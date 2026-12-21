class_name CharacterVisuals
extends RefCounted
## CharacterVisuals — dark-fantasy characters (v0.3.4).
##
## Ground-up knight matched to the reference sheet: 1.80 m,
## 7.5 heads (helm ~0.24 m), human shoulder width (~0.62 m over
## the pauldrons, not robot-broad), waist narrower than chest,
## matte weathered dark steel (roughness ~0.8, low metallic, no
## glossy toy plastic, no neon), closed visor helm with sight
## slit + breath slits and a dark-red feather plume sweeping
## back, layered pauldrons, gauntlets, tassets over a mail
## skirt, brown belt + diagonal strap, sabatons, long tattered
## crimson cape (shoulder pivots, swayed by Locomotion, hem
## below the knees), ~0.65 m heater shield, slim longsword in
## the RightHand anchor (blade forward -Z in guard) and a
## leather hip scabbard when sheathed. opts["reference"] turns
## on the player-knight extras (feather plume, long cape, no
## tabard, cuirass fluting); NPC knights keep tabard/comb so
## guards stay identifiable and cheap.
##
## .glb replacement: build_knight returns a "Visuals" root whose
## children are the procedural parts. To swap in a modelled
## knight later, instance the .glb under the empty "GLBAnchor"
## node, hide the procedural children, and keep the named
## anchors (RightHand / LeftHand / CapeL / CapeR / ArmL / ArmR /
## LegL / LegR) so locomotion, sheathe carry and combat poses
## keep working unchanged.
## Villagers/monsters use the same muted matte palette and
## smaller heads so nobody reads as a bobble-head mannequin.
## No BoxMesh anywhere in this file (a headless test enforces it).

const SKIN := Color(0.78, 0.58, 0.44)
const STEEL := Color(0.36, 0.38, 0.42)
const GOLD := Color(0.52, 0.42, 0.24) # aged brass
const RED := Color(0.38, 0.12, 0.13) # muted crimson
const LEATHER := Color(0.30, 0.20, 0.12)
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
	mi.visibility_range_end = 80.0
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
	mi.visibility_range_end = 80.0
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


## Matte, desaturated material. Saturated inputs (old callers pass
## bright tunic/plume colours) are pulled toward grey and darkened
## so cloth/skin never reads as glossy plastic. Emission only for
## genuinely glowing parts (eyes, gems).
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
	m.metallic = 0.0
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	_mat_cache[key] = m
	return m


## Weathered dark steel: matte (rough 0.72), only mildly metallic,
## tint compressed into a dark grey range whatever tier/dark flag
## the caller asked for. Edge wear is geometry (pale rim strips),
## grime is dark flattened patches — no bright banded texture.
static func _armor(tint: Color = Color.WHITE) -> Material:
	var lum := clampf((tint.r + tint.g + tint.b) / 3.0, 0.25, 1.05)
	var base := Color(0.365, 0.385, 0.425) * lerpf(0.72, 1.28, lum)
	# Keep a whisper of the caller's hue (bronze tiers, dark steel).
	base = base.lerp(Color(tint.r, tint.g, tint.b) * 0.34, 0.22)
	base.a = 1.0
	var key := "steel|%s" % base.to_html()
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = base
	# Matte dark steel like the reference: mostly diffuse with a
	# soft sheen, never mirror-glossy (gloss read as toy robot).
	m.metallic = 0.38
	m.roughness = 0.68
	_mat_cache[key] = m
	return m


## Pale worn edge / aged brass trim.
static func _edge() -> Material:
	return _flat(Color(0.47, 0.45, 0.41))


static func _brass() -> Material:
	var key := "brass"
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = GOLD
	m.metallic = 0.45
	m.roughness = 0.62
	_mat_cache[key] = m
	return m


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
		0: return [0.95, Color(0.42, 0.44, 0.47), 0.0]
		1: return [1.0, Color(0.50, 0.52, 0.55), 0.0]
		2: return [1.05, Color(0.58, 0.60, 0.62), 0.0]
		3: return [1.1, Color(0.62, 0.56, 0.42), 0.25]
		_: return [1.15, Color(0.72, 0.42, 0.26), 1.1]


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
	steel.metallic = 0.55
	steel.roughness = 0.5
	steel.emission_enabled = true
	steel.emission = blade_tint
	steel.emission_energy_multiplier = glow
	# Diamond cross-section blade (4-sided tapered cylinder, flattened).
	# Slim longsword blade (~55 mm wide, diamond section): the old
	# 0.1-radius blade read as a chunky toy paddle.
	var blade := _cyl(sword, "Blade", Vector3(0, blade_len * 0.5 + 0.07, 0),
		0.052, blade_len, steel, 0.034, Vector3(0, deg_to_rad(45), 0), 4)
	blade.scale = Vector3(1.0, 1.0, 0.42)
	var tip := _cyl(sword, "Tip", Vector3(0, blade_len + 0.16, 0),
		0.034, 0.19, steel, 0.002, Vector3(0, deg_to_rad(45), 0), 4)
	tip.scale = Vector3(1.0, 1.0, 0.42)
	# Fuller groove line down the blade.
	_capsule(sword, "Fuller", Vector3(0, blade_len * 0.48 + 0.07, -0.018),
		0.008, blade_len * 0.82, _flat(blade_tint.darkened(0.45)))
	# Straight crossguard with ball ends (reference: plain steel/
	# brass bar, ~0.24 m).
	var guard := _cyl(sword, "Guard", Vector3(0, 0.045, 0), 0.02, 0.24,
		_brass(), 0.02, Vector3(0, 0, deg_to_rad(90)), 10)
	guard.scale = Vector3(1.0, 1.0, 0.75)
	# Two-hand leather grip with wrap rings + pommel. Grip centre
	# is the node origin: parents pivot the sword at the fist.
	_cyl(sword, "Grip", Vector3(0, -0.08, 0), 0.023, 0.18, _flat(LEATHER),
		0.021, Vector3.ZERO, 12)
	_sphere(sword, "Pommel", Vector3(0, -0.19, 0), 0.028,
		_brass(), Vector3(1, 0.85, 1))
	return sword


static func build_shield(parent: Node, pos: Vector3, rot: Vector3,
		face: String = "shield_face",
		chief_color: Color = Color(0.42, 0.13, 0.14),
		emblem_color: Color = Color(0.42, 0.13, 0.14)) -> Node3D:
	# Heater shield ~0.65 m tall, ~0.52 m wide: weathered wood
	# boards, muted crimson chief + cross, dark iron rim and boss.
	# No neon blue, no gold toy trim.
	var shield := Node3D.new()
	shield.name = "Shield"
	shield.position = pos
	shield.rotation = rot
	parent.add_child(shield)
	var wood := PixelMaterials.named("wood_planks", Vector3.ONE,
		Color(0.52, 0.44, 0.36))
	var iron := _armor(Color(0.42, 0.44, 0.48))
	var crimson := _flat(chief_color)
	var emblem := _flat(emblem_color)
	# Iron rim plate behind, slightly larger heater outline.
	var rim_top := _cyl(shield, "RimTop", Vector3(0, 0.14, 0.012), 0.27,
		0.28, iron, 0.27, Vector3.ZERO, 18)
	rim_top.scale = Vector3(0.98, 1.0, 0.14)
	var rim_point := _cyl(shield, "RimPoint", Vector3(0, -0.17, 0.012),
		0.018, 0.36, iron, 0.27, Vector3.ZERO, 18)
	rim_point.scale = Vector3(0.98, 1.0, 0.14)
	# Wood board.
	var board_top := _cyl(shield, "Board", Vector3(0, 0.14, -0.012), 0.25,
		0.28, wood, 0.25, Vector3.ZERO, 18)
	board_top.scale = Vector3(0.98, 1.0, 0.15)
	var board_point := _cyl(shield, "BoardPoint", Vector3(0, -0.17, -0.012),
		0.014, 0.36, wood, 0.25, Vector3.ZERO, 18)
	board_point.scale = Vector3(0.98, 1.0, 0.15)
	# Crimson chief band across the top + worn cross on the face (-Z).
	var chief := _cyl(shield, "Chief", Vector3(0, 0.225, -0.028), 0.245,
		0.11, crimson, 0.245, Vector3.ZERO, 18)
	chief.scale = Vector3(0.98, 1.0, 0.16)
	_capsule(shield, "EmblemV", Vector3(0, -0.04, -0.052), 0.028, 0.4,
		emblem, Vector3.ZERO, Vector3(1, 1, 0.45))
	_capsule(shield, "EmblemH", Vector3(0, 0.05, -0.052), 0.028, 0.3,
		emblem, Vector3(0, 0, deg_to_rad(90)), Vector3(1, 1, 0.45))
	# Iron boss + rivets + grime scuffs.
	_sphere(shield, "Boss", Vector3(0, 0.05, -0.06), 0.055,
		iron, Vector3(1, 1, 0.55))
	# Leather arm strap on the back.
	_torus(shield, "Strap", Vector3(0, 0.0, 0.07), 0.07, 0.105,
		_flat(LEATHER), Vector3(0, deg_to_rad(90), 0), Vector3(1, 1, 0.6))
	return shield


# ------------------------------------------------------------------
# Heads
# ------------------------------------------------------------------

static func _helmet(parent: Node, y: float, plume: Color,
		dark: bool = false, plume_style: String = "comb") -> void:
	# Closed visor helm, ~0.22 m wide, ~0.30 m tall: rounded skull
	# sweeping to a tail at the back, pointed visor plate, narrow
	# sight slit, vertical breath slits, bevor over the gorget.
	# Reference knight (feathers=true): dark-red feather plume
	# fanning up and sweeping back from the crown. NPC knights
	# keep the low comb so guards stay cheap/identifiable.
	var steel := _armor(Color(0.34, 0.36, 0.42) if dark else Color(0.62, 0.64, 0.68))
	_sphere(parent, "HelmetDome", Vector3(0, y + 0.045, 0.012), 0.118, steel,
		Vector3(0.9, 1.22, 1.1))
	# Sallet tail sweeping back over the neck.
	_sphere(parent, "HelmetSkirt", Vector3(0, y - 0.075, 0.075), 0.115, steel,
		Vector3(0.92, 0.72, 1.05), Vector3(deg_to_rad(18), 0, 0))
	# Visor / face plate, slightly pointed (hounskull hint).
	_sphere(parent, "FacePlate", Vector3(0, y - 0.045, -0.055), 0.108, steel,
		Vector3(0.86, 1.02, 0.92))
	_cyl(parent, "VisorPoint", Vector3(0, y - 0.08, -0.15), 0.058, 0.13,
		steel, 0.012, Vector3(deg_to_rad(96), 0, 0), 12)
	# Sight slit + vertical breath slits (dark, recessed look;
	# reference has three slits low on each side of the visor).
	_capsule(parent, "Visor", Vector3(0, y + 0.028, -0.13), 0.011, 0.14,
		_flat(DARK), Vector3(0, 0, deg_to_rad(90)), Vector3(1, 1, 0.55))
	for side in [-1.0, 1.0]:
		for i in 3:
			_capsule(parent, "Breath",
				Vector3(side * (0.028 + i * 0.026), y - 0.095, -0.142),
				0.007, 0.045, _flat(DARK), Vector3.ZERO,
				Vector3(1, 1, 0.5))
	if plume_style == "feather":
		# Dark-red feather plume: flattened tapered feathers in a
		# sagittal fan, tallest at the crown, sweeping back-down
		# like the reference sheet. One "Plume" node so Locomotion's
		# HeadPivot carries the whole fan.
		var plume_node := Node3D.new()
		plume_node.name = "Plume"
		plume_node.position = Vector3(0, y + 0.14, 0.01)
		parent.add_child(plume_node)
		var feather_mat := _flat(plume)
		var feather_dark := _flat(plume.darkened(0.35))
		# [z offset, height, backward tilt deg, radius]
		for f in [[-0.05, 0.2, 16.0, 0.034], [-0.018, 0.27, 32.0, 0.042],
				[0.02, 0.3, 50.0, 0.044], [0.06, 0.26, 68.0, 0.04],
				[0.09, 0.2, 84.0, 0.032]]:
			var tilt := deg_to_rad(float(f[2]))
			var len_f := float(f[1])
			# Centre sits half a feather along its tilted axis.
			var centre := Vector3(0, cos(tilt) * len_f * 0.42,
				float(f[0]) + sin(tilt) * len_f * 0.42)
			_capsule(plume_node, "PlumeFeather", centre, float(f[3]),
				len_f, feather_mat if int(f[2]) % 2 == 0 else feather_dark,
				Vector3(tilt, 0, 0), Vector3(0.38, 1, 1))
	elif plume_style == "crest":
		# Tall smooth crest fin (royal / capital guards).
		_capsule(parent, "Plume", Vector3(0, y + 0.2, 0.02), 0.045, 0.34,
			_flat(plume), Vector3(deg_to_rad(72), 0, 0), Vector3(0.32, 1, 1))
	elif plume_style == "none":
		pass
	else:
		# Low comb where a plume would sit, cloth colour kept
		# recognisable so villages read by plume colour.
		var comb := plume.lerp(Color(0.16, 0.13, 0.14), 0.38)
		_capsule(parent, "Plume", Vector3(0, y + 0.165, 0.03), 0.028, 0.2,
			_flat(comb), Vector3(deg_to_rad(78), 0, 0), Vector3(0.45, 1, 1))
	# Bevor: plate wrapping jaw/throat into the gorget.
	_cyl(parent, "Bevor", Vector3(0, y - 0.155, -0.01), 0.125, 0.13, steel,
		0.108, Vector3.ZERO, 16, Vector3(1, 1, 0.94))


static func _head(parent: Node, y: float, skin: Color, hair: Color,
		beard: bool = false, hair_long: bool = false) -> void:
	# Adult head ~0.24 m tall (7.5-head figure at 1.8 m).
	_sphere(parent, "Head", Vector3(0, y, 0), 0.118, _flat(skin),
		Vector3(0.9, 1.1, 0.97))
	_sphere(parent, "Jaw", Vector3(0, y - 0.082, -0.026), 0.084, _flat(skin),
		Vector3(0.84, 0.78, 0.9))
	_sphere(parent, "Hair", Vector3(0, y + 0.045, 0.03), 0.124, _flat(hair),
		Vector3(0.95, 0.92, 1.0))
	_capsule(parent, "HairBack", Vector3(0, y - (0.28 if hair_long else 0.13), 0.095),
		0.1, 0.58 if hair_long else 0.3, _flat(hair),
		Vector3(deg_to_rad(6), 0, 0), Vector3(1.05, 1, 0.55))
	for side in [-1.0, 1.0]:
		_sphere(parent, "Eye", Vector3(side * 0.042, y + 0.01, -0.106), 0.013,
			_flat(DARK))
		_sphere(parent, "Ear", Vector3(side * 0.108, y - 0.01, 0), 0.026,
			_flat(skin), Vector3(0.5, 1, 0.8))
		_capsule(parent, "Brow", Vector3(side * 0.042, y + 0.042, -0.104),
			0.009, 0.045, _flat(hair.darkened(0.2)),
			Vector3(0, 0, deg_to_rad(90)))
	_sphere(parent, "Nose", Vector3(0, y - 0.03, -0.118), 0.023,
		_flat(skin.darkened(0.07)), Vector3(0.8, 1.15, 0.9))
	_capsule(parent, "Mouth", Vector3(0, y - 0.078, -0.102), 0.008, 0.042,
		_flat(Color(0.5, 0.3, 0.27)), Vector3(0, 0, deg_to_rad(90)))
	if beard:
		_cyl(parent, "Beard", Vector3(0, y - 0.25, -0.062), 0.04, 0.38,
			_flat(Color(0.62, 0.60, 0.58)), 0.105,
			Vector3(deg_to_rad(-7), 0, 0), 12, Vector3(1.05, 1, 0.75))
		_sphere(parent, "Moustache", Vector3(0, y - 0.095, -0.102), 0.045,
			_flat(Color(0.62, 0.60, 0.58)), Vector3(1.5, 0.55, 0.7))


static func _crown(parent: Node, y: float, radius: float = 0.155) -> void:
	_cyl(parent, "CrownBand", Vector3(0, y, 0), radius, 0.085,
		_brass(), radius * 0.94, Vector3.ZERO, 16)
	for i in 6:
		var angle := TAU * float(i) / 6.0
		var pos := Vector3(cos(angle) * radius * 0.94, y + 0.09,
			sin(angle) * radius * 0.94)
		_cyl(parent, "CrownSpike", pos, 0.03, 0.14,
			_brass(), 0.004, Vector3.ZERO, 8)
		_sphere(parent, "CrownGem", pos + Vector3(0, 0.085, 0), 0.024,
			_flat(Color(0.5, 0.14, 0.16) if i % 2 == 0
				else Color(0.2, 0.3, 0.42), 0.35))


# ------------------------------------------------------------------
# Limbs
# ------------------------------------------------------------------

## Armoured arm on a shoulder pivot: pauldron is added by the caller.
## Returns the pivot; hand ends near (0, -0.8, 0).
static func _armored_arm(parent: Node, side_name: String, side: float,
		steel: Material) -> Node3D:
	var arm := Node3D.new()
	arm.name = side_name
	arm.position = Vector3(side * 0.235, 1.46, 0)
	arm.rotation.z = side * deg_to_rad(5)
	parent.add_child(arm)
	# Rerebrace with mail showing at the armpit, couter at elbow,
	# tapered vambrace, flared cuff, gauntlet. Hand near y -0.72.
	_sphere(arm, "Mail", Vector3(-side * 0.02, -0.05, 0), 0.075,
		_flat(Color(0.22, 0.22, 0.24)))
	_capsule(arm, "UpperArm", Vector3(0, -0.17, 0), 0.092, 0.36, steel)
	_sphere(arm, "Elbow", Vector3(0, -0.36, 0.012), 0.07, steel)
	_cyl(arm, "Vambrace", Vector3(0, -0.52, 0), 0.068, 0.3, steel, 0.086,
		Vector3.ZERO, 12)
	_gauntlet(arm, Vector3(0, -0.74, 0), steel)
	return arm


static func _gauntlet(parent: Node, pos: Vector3, steel: Material) -> void:
	_sphere(parent, "Gauntlet", pos, 0.07, steel, Vector3(0.88, 1.12, 0.95))
	for i in 4:
		_capsule(parent, "Finger",
			pos + Vector3(-0.045 + i * 0.03, -0.085, -0.028), 0.019, 0.085,
			steel, Vector3(deg_to_rad(58), 0, 0))
	_capsule(parent, "Thumb", pos + Vector3(0.07, -0.03, -0.04), 0.021, 0.08,
		steel, Vector3(deg_to_rad(35), 0, deg_to_rad(-42)))


static func _cloth_arm(parent: Node, side_name: String, side: float,
		sleeve: Color, skin: Color = SKIN, shoulder_y: float = 1.40,
		shoulder_x: float = 0.27) -> Node3D:
	var arm := Node3D.new()
	arm.name = side_name
	arm.position = Vector3(side * shoulder_x, shoulder_y, 0)
	arm.rotation.z = side * deg_to_rad(8)
	parent.add_child(arm)
	_capsule(arm, "Sleeve", Vector3(0, -0.17, 0), 0.078, 0.38, _flat(sleeve))
	_sphere(arm, "Elbow", Vector3(0, -0.35, 0), 0.06, _flat(sleeve))
	_capsule(arm, "Forearm", Vector3(0, -0.5, 0), 0.054, 0.33, _flat(skin))
	_sphere(arm, "Hand", Vector3(0, -0.69, 0), 0.058, _flat(skin),
		Vector3(0.85, 1.15, 0.9))
	for i in 4:
		_capsule(arm, "Finger",
			Vector3(-0.032 + i * 0.021, -0.765, -0.01), 0.012, 0.06,
			_flat(skin), Vector3(deg_to_rad(24), 0, 0))
	return arm


static func _armored_leg(parent: Node, side_name: String, side: float,
		steel: Material) -> Node3D:
	var leg := Node3D.new()
	leg.name = side_name
	leg.position = Vector3(side * 0.115, 0.94, 0)
	parent.add_child(leg)
	# Cuisse over a sturdy thigh (r 0.115), poleyn knee, greave
	# swelling over the calf then narrowing to the ankle, sabaton.
	_capsule(leg, "Thigh", Vector3(0, -0.2, 0), 0.128, 0.44, steel)
	_sphere(leg, "Cuisse", Vector3(0, -0.16, -0.035), 0.128, steel,
		Vector3(0.92, 1.25, 0.82))
	_sphere(leg, "Knee", Vector3(0, -0.44, -0.04), 0.082, steel)
	_sphere(leg, "Calf", Vector3(0, -0.58, 0.035), 0.098, steel,
		Vector3(0.9, 1.3, 0.95))
	_cyl(leg, "Greave", Vector3(0, -0.67, 0), 0.064, 0.4, steel, 0.096,
		Vector3.ZERO, 12)
	_sphere(leg, "Boot", Vector3(0, -0.895, -0.035), 0.075,
		_flat(LEATHER.darkened(0.15)), Vector3(0.92, 0.66, 1.55))
	var toe := _cyl(leg, "BootToe", Vector3(0, -0.91, -0.175), 0.01, 0.16,
		steel, 0.055, Vector3(deg_to_rad(-96), 0, 0), 10)
	toe.scale = Vector3(1.1, 1, 0.6)
	return leg


static func _cloth_leg(parent: Node, side: float, trousers: Color) -> void:
	var leg := Node3D.new()
	leg.name = "LegL" if side < 0 else "LegR"
	leg.position = Vector3(side * 0.115, 0.92, 0)
	parent.add_child(leg)
	_capsule(leg, "Thigh", Vector3(0, -0.21, 0), 0.105, 0.44, _flat(trousers))
	_sphere(leg, "Knee", Vector3(0, -0.44, -0.02), 0.075, _flat(trousers))
	_capsule(leg, "Shin", Vector3(0, -0.65, 0.01), 0.072, 0.4, _flat(trousers))
	_sphere(leg, "Calf", Vector3(0, -0.56, 0.035), 0.078, _flat(trousers), Vector3(0.9, 1.25, 0.9))
	_sphere(leg, "Shoe", Vector3(0, -0.885, -0.045), 0.072,
		_flat(LEATHER.darkened(0.25)), Vector3(0.95, 0.68, 1.55))


# ------------------------------------------------------------------
# Characters
# ------------------------------------------------------------------

## Leather hip scabbard with the sword hilt showing (sheathed
## carry). Hung on the left hip, angled back so it clears the leg.
static func build_scabbard(parent: Node, pos: Vector3) -> Node3D:
	var sc := Node3D.new()
	sc.name = "HipScabbard"
	sc.position = pos
	sc.rotation = Vector3(deg_to_rad(14), 0, deg_to_rad(10))
	parent.add_child(sc)
	var leather := _flat(Color(0.26, 0.17, 0.10))
	_cyl(sc, "ScabbardBody", Vector3(0, -0.34, 0), 0.032, 0.72, leather,
		0.048, Vector3.ZERO, 10, Vector3(1.25, 1, 0.62))
	_cyl(sc, "ScabbardThroat", Vector3(0, 0.03, 0), 0.05, 0.07, _brass(),
		0.052, Vector3.ZERO, 10, Vector3(1.25, 1, 0.62))
	_cyl(sc, "ScabbardTip", Vector3(0, -0.72, 0), 0.012, 0.09, _armor(),
		0.034, Vector3.ZERO, 10, Vector3(1.2, 1, 0.6))
	# Hilt above the throat: grip, guard, pommel.
	_cyl(sc, "Grip", Vector3(0, 0.15, 0), 0.026, 0.17, _flat(LEATHER),
		0.024, Vector3.ZERO, 10)
	_cyl(sc, "Guard", Vector3(0, 0.075, 0), 0.02, 0.24, _brass(), 0.02,
		Vector3(0, 0, deg_to_rad(90)), 10)
	_sphere(sc, "Pommel", Vector3(0, 0.26, 0), 0.04, _brass(),
		Vector3(1, 0.85, 1))
	return sc



# ------------------------------------------------------------------
# Outfit identity (v0.3.5): deterministic per-character palettes
# so no two adjacent NPCs wear the same outfit. Guards wear
# settlement livery; villagers/shops vary by name hash.
# ------------------------------------------------------------------

static func _pick(seed_text: String, count: int) -> int:
	return absi(hash(seed_text)) % count


## Guard livery by settlement (from the NPC name), with a small
## per-guard shade variation from the node name.
static func guard_outfit(npc_name: String, node_name: String = "") -> Dictionary:
	var n := npc_name.to_lower()
	var base: Dictionary
	if n.contains("royal"):
		base = {"plume": Color(0.62, 0.48, 0.18), "plume_style": "crest",
			"tabard_color": Color(0.18, 0.24, 0.48),
			"cape_color": Color(0.16, 0.2, 0.42),
			"shield_chief": Color(0.62, 0.48, 0.18),
			"shield_emblem": Color(0.18, 0.24, 0.48),
			"trim_color": Color(0.72, 0.58, 0.3),
			"armor_tint": Color(0.78, 0.76, 0.7)}
	elif n.contains("capital"):
		base = {"plume": Color(0.2, 0.3, 0.62), "plume_style": "crest",
			"tabard_color": Color(0.22, 0.3, 0.55),
			"cape_color": Color(0.18, 0.24, 0.46),
			"shield_chief": Color(0.22, 0.3, 0.55),
			"shield_emblem": Color(0.7, 0.66, 0.55),
			"trim_color": Color(0.7, 0.66, 0.55),
			"armor_tint": Color(0.7, 0.72, 0.76)}
	elif n.contains("willowmere") or n.contains("river"):
		base = {"plume": Color(0.16, 0.45, 0.42), "plume_style": "comb",
			"tabard_color": Color(0.16, 0.4, 0.38),
			"cape_color": Color(0.13, 0.32, 0.3),
			"shield_chief": Color(0.16, 0.4, 0.38),
			"shield_emblem": Color(0.75, 0.72, 0.6),
			"trim_color": Color(0.75, 0.72, 0.6),
			"armor_tint": Color(0.6, 0.66, 0.66)}
	elif n.contains("forest") or n.contains("mushroom"):
		base = {"plume": Color(0.42, 0.3, 0.55), "plume_style": "comb",
			"tabard_color": Color(0.34, 0.26, 0.46),
			"cape_color": Color(0.26, 0.2, 0.38),
			"shield_chief": Color(0.34, 0.26, 0.46),
			"shield_emblem": Color(0.62, 0.8, 0.6),
			"trim_color": Color(0.62, 0.8, 0.6),
			"armor_tint": Color(0.55, 0.52, 0.62)}
	elif n.contains("stonepeak") or n.contains("mountain"):
		base = {"plume": Color(0.62, 0.36, 0.16), "plume_style": "comb",
			"tabard_color": Color(0.45, 0.3, 0.2),
			"cape_color": Color(0.34, 0.24, 0.18),
			"shield_chief": Color(0.45, 0.3, 0.2),
			"shield_emblem": Color(0.72, 0.6, 0.42),
			"trim_color": Color(0.72, 0.6, 0.42),
			"armor_tint": Color(0.66, 0.6, 0.54)}
	else: # Emberford and any other village guard: ember crimson
		base = {"plume": Color(0.55, 0.2, 0.14), "plume_style": "comb",
			"tabard_color": Color(0.48, 0.2, 0.15),
			"cape_color": Color(0.36, 0.15, 0.12),
			"shield_chief": Color(0.48, 0.2, 0.15),
			"shield_emblem": Color(0.78, 0.62, 0.34),
			"trim_color": Color(0.78, 0.62, 0.34),
			"armor_tint": Color(0.66, 0.62, 0.58)}
	# Per-guard shade shift so paired guards are not clones.
	var shade := 0.92 + 0.05 * float(_pick(node_name + npc_name, 4))
	for key in ["tabard_color", "cape_color", "plume"]:
		base[key] = (base[key] as Color) * shade
	base["spear"] = true
	base["cape"] = true
	return base


## Villager/shopkeeper outfit varied by name: tunic, trousers,
## hair, skin, hat, apron and sash colours all rotate.
static func villager_outfit(npc_name: String) -> Dictionary:
	var tunics := [Color(0.5, 0.34, 0.22), Color(0.3, 0.44, 0.34),
		Color(0.34, 0.36, 0.55), Color(0.58, 0.44, 0.26),
		Color(0.48, 0.28, 0.34), Color(0.4, 0.5, 0.52),
		Color(0.62, 0.52, 0.36), Color(0.36, 0.3, 0.44)]
	var trousers := [Color(0.38, 0.3, 0.22), Color(0.3, 0.32, 0.36),
		Color(0.44, 0.36, 0.26), Color(0.34, 0.28, 0.24)]
	var hairs := [Color(0.35, 0.22, 0.12), Color(0.16, 0.12, 0.1),
		Color(0.55, 0.42, 0.2), Color(0.66, 0.65, 0.63),
		Color(0.45, 0.26, 0.12), Color(0.25, 0.2, 0.16)]
	var skins := [Color(0.78, 0.58, 0.44), Color(0.68, 0.48, 0.36),
		Color(0.84, 0.66, 0.5), Color(0.6, 0.42, 0.3)]
	var hats := [Color(0.58, 0.48, 0.3), Color(0.42, 0.34, 0.24),
		Color(0.5, 0.4, 0.28), Color(0.36, 0.4, 0.34)]
	var aprons := [Color(0.72, 0.68, 0.58), Color(0.62, 0.58, 0.5),
		Color(0.78, 0.72, 0.62), Color(0.55, 0.5, 0.44)]
	var sashes := [Color(0.55, 0.2, 0.16), Color(0.2, 0.42, 0.4),
		Color(0.62, 0.48, 0.2), Color(0.36, 0.3, 0.52)]
	return {
		"tunic": tunics[_pick(npc_name + "t", tunics.size())],
		"trousers": trousers[_pick(npc_name + "p", trousers.size())],
		"hair": hairs[_pick(npc_name + "h", hairs.size())],
		"skin": skins[_pick(npc_name + "s", skins.size())],
		"hat_color": hats[_pick(npc_name + "hat", hats.size())],
		"apron_color": aprons[_pick(npc_name + "a", aprons.size())],
		"sash_color": sashes[_pick(npc_name + "sash", sashes.size())],
		"hair_long": _pick(npc_name + "long", 3) == 0,
	}


## Full plate knight, 1.80 m, 7.5 heads. Animation pivots:
## LegL/LegR (hip y 0.94), ArmL/ArmR (shoulder y 1.46), CapeL/R
## shoulder pivots, RightHand/LeftHand weapon anchors at the
## fists (drawn sword lives ONLY under RightHand, grip at its
## origin, wrist rotation puts the blade forward -Z in guard).
## opts: plume, tabard, spear, dark, cape, sword_in_hand,
## shield, scabbard, scale, armor_tier, weapon_tier, reference
## (player knight: feather plume, long tattered crimson cape,
## no tabard, cuirass fluting, diagonal belt strap).
static func build_knight(parent: Node, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * float(opts.get("scale", 1.0))
	parent.add_child(root)
	var dark: bool = opts.get("dark", false)
	var reference: bool = opts.get("reference", false)
	var plume: Color = opts.get("plume", RED)
	var armor_tier := int(opts.get("armor_tier", 3))
	# Tier reads as finish, not colour: rusty iron -> dark steel ->
	# cleaner steel -> faintly warm parade steel. All matte/dark.
	var armor_tints := [Color(0.52, 0.44, 0.36), Color(0.5, 0.5, 0.54),
		Color(0.62, 0.65, 0.7), Color(0.72, 0.7, 0.66)]
	var steel := _armor(opts.get("armor_tint",
		Color(0.3, 0.32, 0.4) if dark
		else armor_tints[clampi(armor_tier, 0, 3)]))
	var mail := _flat(Color(0.2, 0.2, 0.22))
	# Outfit identity (v0.3.5): every knight carries its own
	# tabard / cape / plume / shield heraldry colours so no two
	# adjacent knights read as clones.
	var cloth := _flat(opts.get("tabard_color",
		Color(0.36, 0.13, 0.14) if not dark
		else Color(0.16, 0.14, 0.18)))
	var trim := _flat(opts.get("trim_color", Color(0.62, 0.58, 0.48)))
	# Empty anchor for a future modelled (.glb) knight: instance
	# it here, hide procedural children, keep named pivots.
	var glb_anchor := Node3D.new()
	glb_anchor.name = "GLBAnchor"
	root.add_child(glb_anchor)

	_armored_leg(root, "LegL", -1.0, steel)
	_armored_leg(root, "LegR", 1.0, steel)
	# Smooth fauld skirt: one continuous curved plate flaring
	# over the hips (v0.3.5: no stacked lame rings / bumps).
	_cyl(root, "Faulds", Vector3(0, 0.94, 0), 0.24, 0.26, steel, 0.19,
		Vector3.ZERO, 22, Vector3(1, 1, 0.78))
	for side in [-1.0, 1.0]:
		_sphere(root, "Tasset", Vector3(side * 0.14, 0.79, -0.12), 0.108,
			steel, Vector3(0.95, 1.3, 0.5), Vector3(deg_to_rad(10), 0, 0))
	if opts.get("tabard", not reference):
		# Narrow worn cloth strip down the front, between the legs —
		# not a bright red bib covering the cuirass.
		_capsule(root, "TabardFront", Vector3(0, 0.72, -0.17), 0.085, 0.5,
			cloth, Vector3(deg_to_rad(5), 0, 0), Vector3(1.15, 1, 0.28))
	# Cuirass: narrow waist (0.36 m) swelling to chest/shoulders
	# (0.52 m), plackart below, globose breast above, back plate.
	_cyl(root, "Plackart", Vector3(0, 1.12, 0), 0.165, 0.26, steel, 0.21,
		Vector3.ZERO, 18, Vector3(1, 1, 0.76))
	_sphere(root, "Breastplate", Vector3(0, 1.34, -0.01), 0.235, steel,
		Vector3(1.0, 1.06, 0.78))
	_capsule(root, "CuirassRidge", Vector3(0, 1.3, -0.185), 0.016, 0.42,
		_edge(), Vector3(deg_to_rad(6), 0, 0), Vector3(1, 1, 0.5))
	_sphere(root, "Backplate", Vector3(0, 1.33, 0.07), 0.21, steel,
		Vector3(0.92, 1.0, 0.68))
	if reference:
		# Reference cuirass: paired fluting ridges sweeping from
		# the centre ridge down to the waist, plain dark plate
		# (no tabard bib), mail skirt showing between tassets.
		_capsule(root, "MailSkirt", Vector3(0, 0.74, -0.1), 0.09, 0.34,
			mail, Vector3(deg_to_rad(4), 0, 0), Vector3(1.15, 1, 0.4))
	if opts.get("tabard", not reference):
		_capsule(root, "TabardChest", Vector3(0, 1.3, -0.175), 0.075, 0.44,
			cloth, Vector3.ZERO, Vector3(1.2, 1, 0.3))
		_capsule(root, "TabardCrossV", Vector3(0, 1.32, -0.205), 0.02, 0.3,
			trim, Vector3.ZERO, Vector3(1, 1, 0.4))
		_capsule(root, "TabardCrossH", Vector3(0, 1.4, -0.205), 0.02, 0.17,
			trim,
			Vector3(0, 0, deg_to_rad(90)), Vector3(1, 1, 0.4))
	# Belt with aged-brass buckle, pouch and dagger on the right.
	_torus(root, "Belt", Vector3(0, 1.04, 0), 0.175, 0.225, _flat(LEATHER),
		Vector3(deg_to_rad(90), 0, 0), Vector3(1.04, 0.78, 0.6))
	_sphere(root, "Buckle", Vector3(0, 1.04, -0.185), 0.042, _brass(),
		Vector3(1.25, 0.9, 0.45))
	_sphere(root, "Pouch", Vector3(0.21, 0.96, -0.06), 0.065,
		_flat(LEATHER), Vector3(1, 1.15, 0.85))
	if reference:
		# Diagonal sword-belt strap across the faulds (reference).
		_capsule(root, "BeltStrap", Vector3(0.02, 0.99, -0.175), 0.028,
			0.42, _flat(LEATHER.darkened(0.1)),
			Vector3(0, 0, deg_to_rad(58)), Vector3(1, 1, 0.35))
	# Mail standard + gorget at the throat.
	_cyl(root, "Neck", Vector3(0, 1.54, 0), 0.07, 0.14, mail,
		-1.0, Vector3.ZERO, 12)
	_torus(root, "Gorget", Vector3(0, 1.52, 0), 0.105, 0.155, steel,
		Vector3(deg_to_rad(90), 0, 0), Vector3(1, 0.88, 0.6))
	if opts.get("cape", false):
		var cape_mat := _flat(opts.get("cape_color",
			Color(0.27, 0.085, 0.095) if reference
			else Color(0.3, 0.11, 0.12) if not dark
			else Color(0.13, 0.12, 0.15)))
		_sphere(root, "CapeMantle", Vector3(0, 1.52, 0.11), 0.17,
			cape_mat, Vector3(1.3, 0.42, 0.65))
		for side in [-1.0, 1.0]:
			# Split panels on shoulder pivots (Locomotion sways
			# them), offset behind the legs. Reference cape is
			# long: hem ~y 0.38, below the knees, tattered points
			# to ~0.28 — the back view is mostly crimson cloth.
			# NPC cape keeps the shorter above-knee hem.
			var pivot := Node3D.new()
			pivot.name = "CapeL" if side < 0.0 else "CapeR"
			pivot.position = Vector3(side * (0.115 if reference else 0.13),
				1.52, 0.17)
			pivot.rotation = Vector3(deg_to_rad(-7), 0, side * deg_to_rad(4))
			root.add_child(pivot)
			if reference:
				_capsule(pivot, "Cape", Vector3(0, -0.59, 0.04), 0.118,
					1.12, cape_mat, Vector3.ZERO, Vector3(0.92, 1, 0.15))
			else:
				_capsule(pivot, "Cape", Vector3(0, -0.44, 0.03), 0.13, 0.82,
					cape_mat, Vector3.ZERO, Vector3(0.95, 1, 0.16))
			# Tattered points along the hem (uneven lengths).
			var hem_y := -1.13 if reference else -0.9
			for t in 3:
				_cyl(pivot, "CapeTatter",
					Vector3(-0.09 + t * 0.09,
						hem_y - float((t * 2) % 3) * 0.04,
						0.055 if reference else 0.03),
					0.01, 0.15, cape_mat, 0.042,
					Vector3(deg_to_rad(180), 0, 0), 8)
			_sphere(root, "CapeClasp", Vector3(side * 0.15, 1.5, -0.15),
				0.032, _brass())
	# Layered pauldrons: main shell + two lames + worn rim.
	for side in [-1.0, 1.0]:
		_sphere(root, "Pauldron", Vector3(side * 0.25, 1.51, 0), 0.128, steel,
			Vector3(1.12, 0.92, 1.12))
		_sphere(root, "PauldronShellLower", Vector3(side * 0.265, 1.405, 0), 0.105,
			steel, Vector3(1.05, 0.78, 1.05))
	var arm_l := _armored_arm(root, "ArmL", -1.0, steel)
	var arm_r := _armored_arm(root, "ArmR", 1.0, steel)
	if opts.get("spear", false):
		_cyl(arm_r, "SpearShaft", Vector3(0, -0.3, -0.05), 0.024, 2.5,
			PixelMaterials.named("wood_planks", Vector3.ONE,
				Color(0.55, 0.46, 0.36)), -1.0, Vector3.ZERO, 10)
		_cyl(arm_r, "SpearTip", Vector3(0, 1.12, -0.05), 0.045, 0.38, steel,
			0.004, Vector3.ZERO, 10)
		_capsule(arm_r, "SpearPennant", Vector3(0.12, 0.86, -0.05), 0.055, 0.28,
			cloth, Vector3(0, 0, deg_to_rad(90)), Vector3(1, 1, 0.18))
	elif opts.get("sword_in_hand", true):
		# RightHand anchor at the fist; the drawn sword lives ONLY
		# under it, grip at the origin. Wrist rotation -118 deg
		# puts the blade (+Y in sword space) forward-down (-Z) in
		# guard — the old direct-to-arm sword pointed +Y up past
		# the helm like a horn. Player swing code animates this
		# wrist; sheathe carry reparents Sword out and back here.
		var right_hand := Node3D.new()
		right_hand.name = "RightHand"
		right_hand.position = Vector3(0, -0.76, -0.03)
		right_hand.rotation = Vector3(deg_to_rad(-118), 0, 0)
		arm_r.add_child(right_hand)
		build_sword_tier(right_hand, Vector3.ZERO, Vector3.ZERO,
			int(opts.get("weapon_tier", 1)))
	if opts.get("shield", true):
		var left_hand := Node3D.new()
		left_hand.name = "LeftHand"
		left_hand.position = Vector3(-0.13, -0.58, -0.11)
		left_hand.rotation = Vector3(0, deg_to_rad(14), 0)
		arm_l.add_child(left_hand)
		build_shield(left_hand, Vector3.ZERO, Vector3.ZERO, "shield_face",
			opts.get("shield_chief", Color(0.42, 0.13, 0.14)),
			opts.get("shield_emblem", Color(0.42, 0.13, 0.14)))
	# Hip scabbard whenever the sword is not drawn in hand (or on
	# request); the player's sheathe controller adds its own, so
	# the drawn player model does not get a duplicate.
	if opts.get("scabbard", opts.get("spear", false) or not opts.get("sword_in_hand", true)):
		build_scabbard(root, Vector3(-0.24, 1.02, 0.02))
	_helmet(root, 1.64, plume, dark,
		String(opts.get("plume_style",
			"feather" if reference else "comb")))
	return root


## Villager / elder with tunic or robe, hair, optional beard+staff.
static func build_villager(parent: Node, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var tunic: Color = opts.get("tunic", Color(0.42, 0.36, 0.30))
	var hair: Color = opts.get("hair", Color(0.35, 0.22, 0.12))
	var trousers: Color = opts.get("trousers", Color(0.38, 0.3, 0.22))
	var skin: Color = opts.get("skin", SKIN)
	var robe: bool = opts.get("robe", false)
	if robe:
		_cyl(root, "Robe", Vector3(0, 0.55, 0), 0.36, 1.1, _flat(tunic), 0.2,
			Vector3.ZERO, 18, Vector3(1, 1, 0.86))
		_torus(root, "RobeHem", Vector3(0, 0.06, 0), 0.31, 0.37,
			_flat(tunic.darkened(0.2)), Vector3(deg_to_rad(90), 0, 0),
			Vector3(1, 0.86, 0.45))
	else:
		_cloth_leg(root, -1.0, trousers)
		_cloth_leg(root, 1.0, trousers)
		_cyl(root, "TunicSkirt", Vector3(0, 0.86, 0), 0.29, 0.38, _flat(tunic),
			0.21, Vector3.ZERO, 18, Vector3(1, 1, 0.82))
	# Rounded torso + shoulders + belt + collar.
	_sphere(root, "Torso", Vector3(0, 1.24, 0), 0.23, _flat(tunic),
		Vector3(1.0, 1.16, 0.74))
	_sphere(root, "Shoulders", Vector3(0, 1.42, 0), 0.21, _flat(tunic),
		Vector3(1.28, 0.6, 0.8))
	_torus(root, "Belt", Vector3(0, 1.02, 0), 0.18, 0.235, _flat(LEATHER),
		Vector3(deg_to_rad(90), 0, 0), Vector3(1.04, 0.8, 0.6))
	_sphere(root, "Buckle", Vector3(0, 1.02, -0.19), 0.04,
		_brass(), Vector3(1.25, 0.9, 0.45))
	_torus(root, "Collar", Vector3(0, 1.49, 0), 0.09, 0.14,
		_flat(tunic.lightened(0.25)), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1, 0.9, 0.6))
	if opts.get("apron", false):
		_capsule(root, "Apron", Vector3(0, 0.98, -0.17), 0.115, 0.78,
			_flat(opts.get("apron_color", Color(0.72, 0.68, 0.58))), Vector3(deg_to_rad(4), 0, 0),
			Vector3(1.65, 1, 0.3))
	if opts.has("sash_color"):
		_capsule(root, "Sash", Vector3(0, 1.26, -0.165), 0.045, 0.52,
			_flat(opts["sash_color"]),
			Vector3(0, 0, deg_to_rad(52)), Vector3(1, 1, 0.3))
	var arm_l := _cloth_arm(root, "ArmL", -1.0, tunic, skin)
	var arm_r := _cloth_arm(root, "ArmR", 1.0, tunic, skin)
	if opts.get("staff", false):
		_cyl(arm_r, "Staff", Vector3(0.04, -0.55, -0.07), 0.027, 1.95,
			PixelMaterials.named("wood_planks"), 0.02, Vector3.ZERO, 10)
		_sphere(arm_r, "StaffGem", Vector3(0.04, 0.48, -0.07), 0.07,
			_flat(Color(0.35, 0.55, 0.62), 0.9))
		_torus(arm_r, "StaffRing", Vector3(0.04, 0.38, -0.07), 0.045, 0.07,
			_brass())
	if opts.get("basket", false):
		_cyl(arm_l, "Basket", Vector3(-0.1, -0.92, -0.09), 0.17, 0.3,
			PixelMaterials.named("wood_planks"), 0.23, Vector3.ZERO, 14)
		_torus(arm_l, "BasketHandle", Vector3(-0.1, -0.72, -0.09), 0.14, 0.175,
			_flat(LEATHER), Vector3.ZERO, Vector3(1, 1, 0.5))
		for i in 3:
			_sphere(arm_l, "Bread", Vector3(-0.19 + i * 0.11, -0.76, -0.09),
				0.075, _flat(Color(0.66, 0.5, 0.32)), Vector3(1.35, 0.8, 0.9))
	_head(root, 1.66, skin, hair, opts.get("beard", false),
		opts.get("hair_long", false))
	if opts.get("hat", false):
		var hat_color: Color = opts.get("hat_color", Color(0.58, 0.48, 0.3))
		_cyl(root, "HatBrim", Vector3(0, 1.76, 0), 0.26, 0.03,
			_flat(hat_color), -1.0, Vector3.ZERO, 18)
		_sphere(root, "HatTop", Vector3(0, 1.79, 0), 0.14,
			_flat(hat_color), Vector3(1, 0.78, 1))
	return root


static func build_princess(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	root.scale = Vector3.ONE * 0.92
	var dress := Color(0.52, 0.3, 0.36)
	# Layered gown: stacked tapered skirts with gold trim.
	_cyl(root, "Dress", Vector3(0, 0.52, 0), 0.52, 1.04, _flat(dress), 0.21,
		Vector3.ZERO, 20, Vector3(1, 1, 0.92))
	_cyl(root, "DressLayer", Vector3(0, 0.78, 0), 0.4, 0.55,
		_flat(dress.lightened(0.14)), 0.23, Vector3.ZERO, 20,
		Vector3(1, 1, 0.92))
	_torus(root, "DressTrim", Vector3(0, 0.07, 0), 0.46, 0.54,
		_brass(), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1, 0.92, 0.4))
	_sphere(root, "Bodice", Vector3(0, 1.3, 0), 0.24,
		_flat(dress.darkened(0.12)), Vector3(0.94, 1.14, 0.72))
	_torus(root, "Sash", Vector3(0, 1.12, 0), 0.19, 0.25,
		_brass(), Vector3(deg_to_rad(90), 0, 0),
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
		_flat(Color(0.3, 0.45, 0.55), 0.7))
	return root


## Goblin raider: hunched, long arms, green skin, glowing eyes, club.
static func build_enemy(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	root.scale = Vector3.ONE * 0.92
	parent.add_child(root)
	var skin := Color(0.34, 0.44, 0.27)  # moss-green goblin skin
	var dark_steel := _armor(Color(0.4, 0.38, 0.36))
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
	torso.rotation.x = deg_to_rad(-18)
	root.add_child(torso)
	_sphere(torso, "Breastplate", Vector3(0, 0.3, 0), 0.28, dark_steel,
		Vector3(1.05, 1.12, 0.76))
	_sphere(torso, "Belly", Vector3(0, 0.05, -0.08), 0.22, _flat(skin),
		Vector3(0.95, 0.9, 0.8))
	_sphere(torso, "ChestMark", Vector3(0, 0.34, -0.21), 0.11,
		_flat(Color(0.48, 0.2, 0.14)), Vector3(1, 1, 0.3),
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
			var rigged := HeroModels.build("skeleton", parent, {})
			return rigged if rigged != null else _build_skeleton(parent)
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
	var skin := Color(0.55, 0.26, 0.2)
	var skin_dark := skin.darkened(0.28)
	var belly := Color(0.72, 0.52, 0.38)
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
			0.3, _flat(Color(0.3, 0.16, 0.22)), Vector3(1.35, 0.85, 0.1))
		_sphere(wing, "WingMembraneLow", Vector3(side * 0.2, -0.34, 0.03),
			0.22, _flat(Color(0.26, 0.13, 0.19)), Vector3(1.15, 0.8, 0.1))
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
	var skin := Color(0.46, 0.52, 0.38)
	var skin_dark := skin.darkened(0.3)
	var belly := Color(0.78, 0.76, 0.55)
	var cap_color := Color(0.45, 0.3, 0.34)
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
	var dark_steel := _armor(Color(0.38, 0.4, 0.44))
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
		_flat(Color(0.16, 0.15, 0.17)), Vector3(deg_to_rad(-6), 0, 0),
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
		_brass(), Vector3(deg_to_rad(90), 0, 0),
		Vector3(0.96, 1.0, 0.55))
	_capsule(torso, "NasalGuard", Vector3(0, head_y - 0.02, -0.17), 0.022,
		0.2, dark_steel)
	for i in 6:
		var t := float(i) / 5.0
		_sphere(torso, "Plume",
			Vector3(0, head_y + 0.3 + sin(t * PI) * 0.07, lerpf(-0.12, 0.22, t)),
			0.08, _flat(Color(0.3, 0.16, 0.18) if i % 2 == 0
				else Color(0.2, 0.13, 0.15)),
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
	var skin := Color(0.48, 0.26, 0.26)
	var dark_steel := _armor(Color(0.32, 0.31, 0.36))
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
		_brass(), Vector3(deg_to_rad(78), 0, 0),
		Vector3(1.1, 0.75, 0.5))
	_capsule(root, "Cape", Vector3(0, 1.05, 0.34), 0.36, 1.6,
		_flat(Color(0.2, 0.1, 0.14)), Vector3(deg_to_rad(-7), 0, 0),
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
	var robe := Color(0.38, 0.12, 0.18)
	_cyl(root, "RobeSkirt", Vector3(0, 0.34, -0.14), 0.46, 0.72, _flat(robe),
		0.3, Vector3.ZERO, 18, Vector3(1, 1, 0.95))
	_sphere(root, "Torso", Vector3(0, 0.94, 0), 0.3, _flat(robe),
		Vector3(1.05, 1.12, 0.78))
	_capsule(root, "ChestPanel", Vector3(0, 0.96, -0.2), 0.14, 0.56,
		_flat(Color(0.36, 0.13, 0.14)), Vector3.ZERO, Vector3(1.6, 1, 0.32))
	_torus(root, "Belt", Vector3(0, 0.66, 0), 0.25, 0.32,
		_brass(), Vector3(deg_to_rad(90), 0, 0),
		Vector3(1.05, 0.82, 0.6))
	_capsule(root, "Cape", Vector3(0, 0.8, 0.3), 0.34, 1.35,
		_flat(Color(0.34, 0.12, 0.14)), Vector3(deg_to_rad(-6), 0, 0),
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
## Horse, real proportions (v0.3.4 redesign — was a barrel
## "lump of meat"): withers ~1.8 m (war horse, saddle top ~1.95
## to match the rider seat), body length ~1.7 m, barrel width
## ~0.68 m, tapered crested neck on NeckPivot, long wedge head
## on HeadPivot (jaw, muzzle, nostrils, ears, forelock), mane
## falling to one side, flowing tail on TailPivot, slender
## jointed legs (forearm/knee/cannon/fetlock/hoof front;
## thigh/gaskin/hock/cannon hind), bay coat with dark points
## and belly shading, saddle + blanket + girth + stirrups,
## bridle with bit rings and reins running back to the pommel
## where the seated rider's hands rest. Locomotion horse gait
## swings LegFL/FR/BL/BR (Knee -> ShinPivot, Hoof -> FootPivot)
## and bobs Neck/Head pivots + sways TailPivot.
static func build_horse(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Body"
	parent.add_child(root)
	var coat := _flat(Color(0.485, 0.335, 0.215)) # bay
	var coat_dark := _flat(Color(0.32, 0.2, 0.125))
	var points := _flat(Color(0.2, 0.14, 0.09)) # mane/tail/lower leg
	var leather := _flat(Color(0.34, 0.21, 0.12))
	# Barrel: narrower and less deep than the old sphere lump,
	# with chest, rump, shoulder and hip muscle masses.
	_sphere(root, "Torso", Vector3(0, 1.38, 0.05), 0.55, coat,
		Vector3(0.62, 0.72, 1.55))
	_sphere(root, "Chest", Vector3(0, 1.32, -0.72), 0.4, coat,
		Vector3(0.72, 0.95, 0.85))
	_sphere(root, "Rump", Vector3(0, 1.42, 0.72), 0.42, coat,
		Vector3(0.78, 0.95, 0.95))
	_sphere(root, "Belly", Vector3(0, 1.14, 0.05), 0.48, coat_dark,
		Vector3(0.6, 0.55, 1.4))
	_sphere(root, "Withers", Vector3(0, 1.7, -0.52), 0.3, coat,
		Vector3(0.68, 0.55, 1.1))
	for side in [-1.0, 1.0]:
		_sphere(root, "Shoulder", Vector3(side * 0.25, 1.24, -0.66),
			0.24, coat, Vector3(0.52, 1.15, 0.8))
		_sphere(root, "Hip", Vector3(side * 0.26, 1.3, 0.72),
			0.26, coat, Vector3(0.52, 1.2, 0.9))
	# Neck on a pivot at the withers so gait head-bob is real.
	var neck_pivot := Node3D.new()
	neck_pivot.name = "NeckPivot"
	neck_pivot.position = Vector3(0, 1.6, -0.76)
	root.add_child(neck_pivot)
	_capsule(neck_pivot, "Neck", Vector3(0, 0.3, -0.2), 0.19, 0.88,
		coat, Vector3(deg_to_rad(38), 0, 0), Vector3(0.76, 1, 1.02))
	# Crest along the top of the neck.
	_capsule(neck_pivot, "Crest", Vector3(0, 0.42, -0.02), 0.12, 0.8,
		coat, Vector3(deg_to_rad(38), 0, 0), Vector3(0.55, 1, 1))
	# Mane: flattened locks along the crest, falling to the
	# right side, longest mid-neck.
	for i in 5:
		var t := float(i) / 4.0
		_capsule(neck_pivot, "Mane",
			Vector3(0.07, lerpf(0.72, 0.16, t), lerpf(-0.42, 0.14, t)),
			0.082, lerpf(0.32, 0.44, sin(t * PI)), points,
			Vector3(deg_to_rad(30), 0, deg_to_rad(-14)),
			Vector3(0.45, 1, 0.78))
	# Head on a pivot at the poll: long wedge face, jaw, muzzle.
	var head_pivot := Node3D.new()
	head_pivot.name = "HeadPivot"
	head_pivot.position = Vector3(0, 0.66, -0.46)
	neck_pivot.add_child(head_pivot)
	_sphere(head_pivot, "Head", Vector3(0, 0.02, -0.06), 0.19, coat,
		Vector3(0.72, 0.95, 1.15), Vector3(deg_to_rad(20), 0, 0))
	_cyl(head_pivot, "Face", Vector3(0, -0.13, -0.33), 0.085, 0.56,
		coat, 0.155, Vector3(deg_to_rad(62), 0, 0), 14,
		Vector3(0.8, 1, 1))
	_sphere(head_pivot, "Jaw", Vector3(0, -0.15, -0.1), 0.15, coat_dark,
		Vector3(0.85, 0.72, 1.1))
	_sphere(head_pivot, "Muzzle", Vector3(0, -0.29, -0.53), 0.105,
		points, Vector3(0.92, 0.82, 1.1))
	for side in [-1.0, 1.0]:
		_sphere(head_pivot, "Nostril", Vector3(side * 0.052, -0.3, -0.61),
			0.028, _flat(Color(0.06, 0.045, 0.04)))
		_sphere(head_pivot, "HorseEye", Vector3(side * 0.125, 0.09, -0.15),
			0.032, _flat(Color(0.05, 0.035, 0.03)))
		_cyl(head_pivot, "HorseEar", Vector3(side * 0.09, 0.27, 0.03),
			0.045, 0.23, coat, 0.008,
			Vector3(deg_to_rad(-8), 0, side * deg_to_rad(-13)), 10)
	# Forelock between the ears, down the forehead.
	_capsule(head_pivot, "Forelock", Vector3(0, 0.16, -0.1), 0.06, 0.3,
		points, Vector3(deg_to_rad(24), 0, 0), Vector3(0.55, 1, 0.8))
	# Bridle: noseband, browband, cheekpieces, bit rings.
	_torus(head_pivot, "Noseband", Vector3(0, -0.24, -0.46), 0.085, 0.115,
		leather, Vector3(deg_to_rad(28), 0, 0), Vector3(0.92, 1, 0.6))
	_torus(head_pivot, "Browband", Vector3(0, 0.1, -0.14), 0.12, 0.15,
		leather, Vector3(deg_to_rad(20), 0, 0), Vector3(0.95, 1, 0.55))
	for side in [-1.0, 1.0]:
		_capsule(head_pivot, "Cheekpiece",
			Vector3(side * 0.125, -0.06, -0.3), 0.02, 0.42, leather,
			Vector3(deg_to_rad(58), 0, 0), Vector3(0.5, 1, 1))
		_torus(head_pivot, "BitRing", Vector3(side * 0.13, -0.27, -0.5),
			0.032, 0.05, _armor(), Vector3(0, deg_to_rad(90), 0))
	# Tail on a pivot at the dock: tapered flowing hair.
	var tail_pivot := Node3D.new()
	tail_pivot.name = "TailPivot"
	tail_pivot.position = Vector3(0, 1.66, 1.0)
	root.add_child(tail_pivot)
	_capsule(tail_pivot, "TailDock", Vector3(0, -0.08, 0.08), 0.07, 0.34,
		coat_dark, Vector3(deg_to_rad(38), 0, 0))
	for i in 2:
		var t := float(i)
		_capsule(tail_pivot, "Tail",
			Vector3(0, lerpf(-0.3, -0.8, t), lerpf(0.15, 0.22, t)),
			lerpf(0.092, 0.06, t), 0.72, points,
			Vector3(deg_to_rad(10 + t * 8), 0, 0), Vector3(0.72, 1, 0.72))
	# Legs: slender, jointed. Front = forearm/knee/cannon;
	# hind = thigh/gaskin/hock (named Knee for the gait rig).
	var leg_data := [
		["LegFL", -0.24, -0.7, false], ["LegFR", 0.24, -0.7, false],
		["LegBL", -0.26, 0.72, true], ["LegBR", 0.26, 0.72, true],
	]
	for data in leg_data:
		var leg := Node3D.new()
		leg.name = data[0]
		leg.position = Vector3(data[1], 1.26, data[2])
		root.add_child(leg)
		if data[3]:
			_capsule(leg, "Thigh", Vector3(0, -0.24, 0.04), 0.14, 0.62,
				coat, Vector3(deg_to_rad(-16), 0, 0), Vector3(0.82, 1, 1.1))
			_capsule(leg, "Gaskin", Vector3(0, -0.5, 0.0), 0.088, 0.44,
				coat, Vector3(deg_to_rad(20), 0, 0))
		else:
			_capsule(leg, "Forearm", Vector3(0, -0.27, 0), 0.095, 0.58,
				coat, Vector3.ZERO, Vector3(0.9, 1, 1.12))
		_sphere(leg, "Knee", Vector3(0, -0.58, 0.05 if data[3] else -0.01),
			0.075, coat_dark)
		_capsule(leg, "Cannon", Vector3(0, -0.84, 0.04 if data[3] else 0),
			0.052, 0.5, points)
		_sphere(leg, "Fetlock", Vector3(0, -1.07, 0.04 if data[3] else 0),
			0.06, points)
		_cyl(leg, "Hoof", Vector3(0, -1.2, 0.03 if data[3] else -0.01),
			0.075, 0.12, _flat(Color(0.16, 0.14, 0.13)), 0.068,
			Vector3.ZERO, 12, Vector3(1, 1, 1.25))
	# Saddle: blanket with side flaps, seat, pommel, cantle,
	# girth, stirrups. Seat top ~1.98 matches the rider pose.
	_sphere(root, "SaddleBlanket", Vector3(0, 1.79, 0.02), 0.42,
		_flat(Color(0.4, 0.14, 0.15)), Vector3(1.02, 0.36, 1.12))
	for side in [-1.0, 1.0]:
		_sphere(root, "BlanketFlap", Vector3(side * 0.34, 1.62, 0.02),
			0.27, _flat(Color(0.34, 0.12, 0.13)), Vector3(0.28, 0.72, 1.05))
		_capsule(root, "StirrupStrap", Vector3(side * 0.42, 1.52, 0.04),
			0.032, 0.6, leather, Vector3.ZERO, Vector3(0.5, 1, 1.3))
		_torus(root, "Stirrup", Vector3(side * 0.44, 1.18, 0.04),
			0.065, 0.1, _armor(), Vector3(0, deg_to_rad(90), 0),
			Vector3(1, 1.25, 0.6))
	_sphere(root, "Saddle", Vector3(0, 1.91, 0.04), 0.32, leather,
		Vector3(0.85, 0.38, 1.15))
	_sphere(root, "Pommel", Vector3(0, 2.0, -0.3), 0.085, leather,
		Vector3(1, 0.85, 1))
	_sphere(root, "Cantle", Vector3(0, 2.01, 0.36), 0.1, leather,
		Vector3(1.15, 0.85, 0.6))
	_torus(root, "Girth", Vector3(0, 1.38, -0.06), 0.4, 0.47,
		_flat(LEATHER.darkened(0.15)), Vector3.ZERO, Vector3(0.82, 1.05, 0.5))
	# Reins: bit rings back to the rider's hands above the
	# pommel, with a gentle sag (two segments per side).
	for side in [-1.0, 1.0]:
		_capsule(root, "Rein", Vector3(side * 0.15, 1.97, -1.05), 0.016,
			1.42, _flat(LEATHER.darkened(0.2)),
			Vector3(deg_to_rad(91), 0, 0))
	# Chest strap + medallion.
	_capsule(root, "ChestStrap", Vector3(0, 1.32, -1.0), 0.2, 0.46,
		_flat(Color(0.4, 0.16, 0.16)), Vector3.ZERO, Vector3(1.1, 1, 0.18))
	_sphere(root, "ChestMedallion", Vector3(0, 1.28, -1.08), 0.06,
		_brass(), Vector3(1, 1, 0.5))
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
