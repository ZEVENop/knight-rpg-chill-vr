class_name ArtBuilder
extends Node3D
## ArtBuilder — the v0.2 visual overhaul, built at runtime.
##
## The user asked for graphics like their references: a pixel-art
## throne hall with stained glass, banners and a red carpet; a
## castle with red-roofed towers; mountains, waterfall and clouds;
## armoured characters instead of capsules. Everything here is
## placeholder geometry + PixelMaterials runtime textures, so the
## repo stays text-only and the APK needs no binary assets.
## Gameplay nodes (quests, horse, combat) are untouched; this only
## retextures, decorates and adds the throne hall + mission props.

const NameplateScript := preload("res://scripts/world/nameplate.gd")

var _flicker_lights: Array = [] # [OmniLight3D, base_energy, phase]
var _flags: Array = []
var _clouds: Array = []
var _shards: Array = []
var _water_material: StandardMaterial3D
var _waterfall_material: StandardMaterial3D
var _ring: MeshInstance3D
var _time: float = 0.0
var _glow_materials: Array = [] # [material, base_emission]
var _night_glow: float = -1.0


static func build(main: Node3D) -> ArtBuilder:
	var builder := ArtBuilder.new()
	builder.name = "ArtBuilder"
	builder.add_to_group("art_builder")
	main.add_child(builder)
	builder._build_all(main)
	return builder


func _build_all(main: Node3D) -> void:
	_retexture_existing(main)
	_upgrade_environment(main)
	_build_throne_hall(main)
	_build_exterior(main)
	OpenWorldBuilder.build(self, main)
	_build_mission_props(main)
	_upgrade_characters(main)
	_upgrade_player_viewmodel(main)


func _process(delta: float) -> void:
	_time += delta
	for entry in _flicker_lights:
		var light: OmniLight3D = entry[0]
		if is_instance_valid(light):
			light.light_energy = entry[1] * (0.9 + sin(_time * 9.0 + entry[2]) * 0.08
				+ sin(_time * 23.0 + entry[2] * 2.0) * 0.05)
	for i in _flags.size():
		var flag: Node3D = _flags[i]
		if is_instance_valid(flag):
			flag.rotation.y = sin(_time * 2.2 + float(i) * 1.7) * 0.28
	for cloud in _clouds:
		if is_instance_valid(cloud):
			cloud.position.x += delta * 0.55
			if cloud.position.x > 130.0:
				cloud.position.x = -130.0
	for i in _shards.size():
		var shard: Node3D = _shards[i]
		if is_instance_valid(shard) and shard.visible:
			shard.rotation.y += delta * 1.8
			shard.position.y = shard.get_meta("base_y") + sin(_time * 2.4 + i) * 0.16
	if _water_material != null:
		_water_material.uv1_offset.x += delta * 0.015
	if _waterfall_material != null:
		_waterfall_material.uv1_offset.y -= delta * 0.85
	if _ring != null and is_instance_valid(_ring):
		var pulse := 1.0 + sin(_time * 3.0) * 0.05
		_ring.scale = Vector3(pulse, pulse, 1.0)


# ------------------------------------------------------------------
# Small geometry helpers (shared materials, shadows off for decor)
# ------------------------------------------------------------------

func _mat(tex: String, uv: Vector3 = Vector3.ONE, tint: Color = Color.WHITE,
		emission: float = 0.0) -> Material:
	var material := PixelMaterials.named(tex, uv, tint, emission)
	if emission > 0.0 and tex in ["window_glow", "stained_glass"]:
		var known := false
		for entry in _glow_materials:
			if entry[0] == material:
				known = true
		if not known:
			_glow_materials.append([material, emission])
	return material


## Windows/lamps/stained glass glow harder at night (day/night cycle
## calls this with darkness 0..1). Flicker lights also brighten.
func set_night_glow(darkness: float) -> void:
	if absf(darkness - _night_glow) < 0.02:
		return
	_night_glow = darkness
	for entry in _glow_materials:
		var material := entry[0] as StandardMaterial3D
		material.emission_enabled = true
		material.emission_energy_multiplier = float(entry[1]) \
			* (0.55 + darkness * 2.1)


func _flat(color: Color, emission: float = 0.0) -> Material:
	return PixelMaterials.flat(color, emission)


func _box(parent: Node, node_name: String, pos: Vector3, size: Vector3,
		material: Material, solid: bool = false,
		rot: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	_apply_perf(mi, maxf(size.x, maxf(size.y, size.z)), shadow)
	parent.add_child(mi)
	if solid:
		var body := StaticBody3D.new()
		body.name = node_name + "Body"
		body.collision_layer = 1
		body.collision_mask = 1
		var shape := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		box_shape.size = size
		shape.shape = box_shape
		body.add_child(shape)
		body.position = pos
		body.rotation = rot
		parent.add_child(body)
		mi.set_meta("collision_body", body)
	return mi


func _cyl(parent: Node, node_name: String, pos: Vector3, radius: float,
		height: float, material: Material, top_radius: float = -1.0,
		rot: Vector3 = Vector3.ZERO, segments: int = 12,
		solid: bool = false, shadow: bool = true) -> MeshInstance3D:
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
	_apply_perf(mi, maxf(height, radius * 2.0), shadow)
	parent.add_child(mi)
	if solid:
		var body := StaticBody3D.new()
		body.name = node_name + "Body"
		body.collision_layer = 1
		body.collision_mask = 1
		var shape := CollisionShape3D.new()
		var cylinder := CylinderShape3D.new()
		cylinder.radius = radius
		cylinder.height = height
		shape.shape = cylinder
		body.add_child(shape)
		body.position = pos
		body.rotation = rot
		parent.add_child(body)
		mi.set_meta("collision_body", body)
	return mi


## Invisible single smooth ramp collider for bridges/stairs.
## Plank/step-by-step collision snags the capsule; one sloped
## box does not. NOTE Godot rotX positive LOWERS the +Z end, so
## a ramp rising toward +Z needs a NEGATIVE rotation.x (the old
## bridge planks had this backwards — a sawtooth).
func _ramp_collision(parent: Node, node_name: String, pos: Vector3,
		size: Vector3, rot: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = pos
	body.rotation = rot
	parent.add_child(body)
	return body


## Solid ellipsoid for hills/cliffs/boulders (visual spheres had
## no collision: player/horse walked inside hills).
## NOT a scaled SphereShape3D: GodotPhysics capsule-vs-scaled-
## sphere uses the largest scale axis, so a hill with radii
## (17.5, 5, 14) collided as a 17.5 m sphere — an invisible
## near-vertical wall ~2.5 m before the visual slope, which is
## why the user could not climb a low hill. A convex lathe hull
## (12 segments x 8 rings, inflated 2% for chord sagitta) matches
## the visual ellipsoid slope instead.
func _sphere_collision(parent: Node, node_name: String, pos: Vector3,
		radius: float, scale_vec: Vector3 = Vector3.ONE) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var convex := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	var radii := Vector3(radius * scale_vec.x, radius * scale_vec.y,
		radius * scale_vec.z) * 1.02
	for ring in 14:
		var phi := deg_to_rad(-81.0 + ring * 13.5) # -81..94.5 deg
		var ring_r := cos(phi)
		var y := sin(phi) * radii.y
		if ring == 13:
			points.append(Vector3(0, radii.y, 0))
			continue
		for seg in 12:
			var a := TAU * float(seg) / 12.0
			points.append(Vector3(cos(a) * ring_r * radii.x, y,
				sin(a) * ring_r * radii.z))
	convex.points = points
	shape.shape = convex
	body.add_child(shape)
	body.position = pos
	parent.add_child(body)
	return body


func _cylinder_collision(parent: Node, node_name: String, pos: Vector3,
		radius: float, height: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	shape.shape = cylinder
	body.add_child(shape)
	body.position = pos
	parent.add_child(body)
	return body


## Invisible StaticBody3D + BoxShape3D (layer 1) matching a
## visual that has no _box/_cyl of its own (boat hulls, scene
## towers). Every building visual must block the player.
func _box_collision(parent: Node, node_name: String, pos: Vector3,
		size: Vector3, rot: Vector3 = Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = pos
	body.rotation = rot
	parent.add_child(body)
	return body


func _sphere(parent: Node, node_name: String, pos: Vector3, radius: float,
		material: Material, scale_vec: Vector3 = Vector3.ONE,
		shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 10
	mesh.rings = 7
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scale_vec
	_apply_perf(mi, radius * 2.0 * maxf(scale_vec.x,
		maxf(scale_vec.y, scale_vec.z)), shadow)
	parent.add_child(mi)
	return mi


## Phone performance: small decor stops drawing beyond a range and
## never casts shadows; only buildings/characters pay shadow cost.
func _apply_perf(mi: MeshInstance3D, max_dim: float, shadow: bool) -> void:
	if not shadow or max_dim < 2.2:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if max_dim < 1.4:
		mi.visibility_range_end = 38.0
		mi.visibility_range_end_margin = 5.0
	elif max_dim < 4.0:
		mi.visibility_range_end = 62.0
		mi.visibility_range_end_margin = 8.0
	elif max_dim < 9.0:
		mi.visibility_range_end = 82.0
		mi.visibility_range_end_margin = 10.0


## One draw call for many scattered instances (grass, flowers...).
## tier feeds Settings quality: 1 = medium+, 2 = high only.
func _scatter(parent: Node, node_name: String, mesh: Mesh,
		transforms: Array, tier: int, colors: Array = []) -> void:
	if transforms.is_empty():
		return
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	if not colors.is_empty():
		multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		if not colors.is_empty():
			multimesh.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = 48.0
	instance.visibility_range_end_margin = 8.0
	instance.add_to_group("decor_density")
	instance.set_meta("tier", tier)
	parent.add_child(instance)


func _label(parent: Node, text: String, pos: Vector3, color: Color,
		pixel_size: float = 0.007) -> Label3D:
	var label := Label3D.new()
	label.name = "Label"
	label.text = text
	label.position = pos
	label.font_size = 52
	label.pixel_size = pixel_size * 0.62 # v0.3.6 signs not HUD-sized
	label.modulate = Color(color.r, color.g, color.b,
		minf(color.a, 0.94))
	label.outline_size = 8
	label.outline_modulate = Color(0.04, 0.03, 0.02, 0.8)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(label)
	if parent is CharacterBody3D:
		# A character's floating name: small soft plate, hidden
		# until the owner (npc.gd / tavern_patron.gd) shows it
		# when the player is close. Alpha stays full here so
		# owners that only toggle `visible` still work; npc.gd
		# additionally fades alpha by distance.
		NameplateScript.style(label, color, 1.0, false)
		label.visible = false
	return label


func _torch_light(parent: Node, pos: Vector3, color: Color, energy: float,
		range_m: float, tier: int = 1) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = "FlickerLight"
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = range_m
	light.shadow_enabled = false
	light.add_to_group("quality_lights")
	light.set_meta("tier", tier)
	parent.add_child(light)
	_flicker_lights.append([light, energy, randf() * TAU])
	return light


var _flame_count: int = 0


## Swaying billboard flame (v0.4.0, replaces the old cones):
## two shader quads (outer tint + hot core) that always face
## the camera, plus tier-scaled embers on the first 28 fires.
## Lights stay with _torch_light (quality_lights, flickering),
## so the light cap / tier behaviour is unchanged.
func _flame(parent: Node, pos: Vector3, scale_factor: float = 1.0,
		color: Color = Color(1.0, 0.55, 0.15)) -> void:
	var holder := Node3D.new()
	holder.name = "Flame"
	holder.position = pos
	parent.add_child(holder)
	_flame_count += 1
	var phase := float(_flame_count) * 1.37
	var specs := [
		[0.72, 1.05, color, 1.9],
		[0.42, 0.78, Color(1.2, 1.05, 0.8), 2.6],
	]
	for i in specs.size():
		var spec: Array = specs[i]
		var mi := MeshInstance3D.new()
		mi.name = "FlameLayer%d" % i
		var quad := QuadMesh.new()
		quad.size = Vector2(float(spec[0]) * scale_factor,
			float(spec[1]) * scale_factor)
		quad.material = Campfire.flame_material(spec[2],
			float(spec[3]), phase + float(i) * 1.7)
		mi.mesh = quad
		mi.position.y = -0.12 * scale_factor if i == 1 else 0.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 65.0
		mi.visibility_range_end_margin = 12.0
		holder.add_child(mi)
	if _flame_count <= 28:
		CombatVFX.embers(holder, Vector3(0, 0.25 * scale_factor, 0),
			color, 10)


func _banner(parent: Node, pos: Vector3, rot_y: float, blue: bool = false,
		scale_factor: float = 1.0) -> void:
	var holder := Node3D.new()
	holder.name = "Banner"
	holder.position = pos
	holder.rotation.y = rot_y
	parent.add_child(holder)
	_cyl(holder, "BannerRod", Vector3(0, 0.05, 0), 0.045, 1.7 * scale_factor,
		_flat(Color(0.35, 0.22, 0.12)), -1.0, Vector3(0, 0, deg_to_rad(90)), 8)
	_sphere(holder, "RodEndL", Vector3(-0.88 * scale_factor, 0.05, 0), 0.08,
		_mat("gold"))
	_sphere(holder, "RodEndR", Vector3(0.88 * scale_factor, 0.05, 0), 0.08,
		_mat("gold"))
	var cloth := _box(holder, "BannerCloth",
		Vector3(0, -1.35 * scale_factor, 0),
		Vector3(1.35 * scale_factor, 2.6 * scale_factor, 0.04),
		_mat("banner_blue" if blue else "banner"), false, Vector3.ZERO, false)
	_flags.append(cloth)


func _flag(parent: Node, pos: Vector3, color: Color) -> void:
	_cyl(parent, "FlagPole", pos + Vector3(0, 1.1, 0), 0.045, 2.2,
		_flat(Color(0.3, 0.2, 0.12)), -1.0, Vector3.ZERO, 8)
	_sphere(parent, "FlagFinial", pos + Vector3(0, 2.28, 0), 0.09, _mat("gold"))
	var flag := _box(parent, "Flag", pos + Vector3(0.62, 1.95, 0),
		Vector3(1.25, 0.62, 0.03), _flat(color), false, Vector3.ZERO, false)
	_box(flag, "FlagStripe", Vector3(0, 0, 0.025), Vector3(1.25, 0.16, 0.01),
		_mat("gold"), false, Vector3.ZERO, false)
	_flags.append(flag)


# ------------------------------------------------------------------
# Retexture the existing blockout + environment
# ------------------------------------------------------------------

func _retexture_existing(main: Node3D) -> void:
	# Road/plaza visuals topped out at y=0.07/0.08 over a Y=0
	# collider, so feet read sunk ankle-deep on the street.
	# Lower them flush (tops 0.03/0.04).
	var road := main.get_node_or_null("Road") as Node3D
	if road != null:
		road.position.y = -0.032 # top 0.008, below plaza (no z-fight)
	var plaza := main.get_node_or_null("HubPlaza") as Node3D
	if plaza != null:
		plaza.position.y = -0.02 # top 0.02, above road (no z-fight)
	# Capital well + torch poles had visuals but no collision.
	var hub0 := main.get_node_or_null("KingdomHub")
	if hub0 != null:
		_cylinder_collision(hub0, "WellBody", Vector3(-4, 0.55, 4), 1.05, 1.1)
		for torch_pos in [Vector3(-3, 1.1, -10), Vector3(3, 1.1, -10),
				Vector3(-3, 1.1, 14), Vector3(3, 1.1, 14)]:
			_cylinder_collision(hub0, "TorchPoleBody", torch_pos, 0.14, 2.2)
	# v0.3.6: hub houses/stall sit ON stone foundations, walls
	# fully above ground (were flush/buried-looking).
	var hub_f := main.get_node_or_null("KingdomHub")
	if hub_f != null:
		for child in hub_f.get_children():
			if child is Node3D and child.get_node_or_null("Walls") != null:
				child.position.y = 0.55
				child.set_meta("building_base_y", 0.0)
				child.set_meta("building_width", 5.4)
				child.set_meta("building_depth", 4.6)
				_box(child, "Foundation", Vector3(0, -0.85, 0),
					Vector3(5.95, 1.7, 5.15),
					_mat("castle_stone", Vector3(3, 1, 1),
						Color(0.72, 0.68, 0.6)), true)
			elif child.name in ["StallA", "StallARoof"]:
				(child as Node3D).position.y += 0.4
		var stall_a := hub_f.get_node_or_null("StallA") as Node3D
		if stall_a != null:
			_box(hub_f, "StallFoundation",
				Vector3(stall_a.position.x, 0.2, stall_a.position.z),
				Vector3(3.7, 0.4, 2.5),
				_mat("castle_stone", Vector3(2, 1, 1),
					Color(0.7, 0.66, 0.58)), true)
	# Move the two west houses clear of the throne-hall entrance.
	var hub := main.get_node_or_null("KingdomHub")
	if hub != null:
		for child in hub.get_children():
			if child is Node3D and child.get_node_or_null("Walls") != null and child.position.x < -9.0:
				if child.position.z < 5.0:
					child.position = Vector3(-14, 0.55, -18)
					child.rotation.y = deg_to_rad(24)
				else:
					child.position = Vector3(-15, 0.55, 18)
					child.rotation.y = deg_to_rad(96)
	_retexture_walk(main)


func _retexture_walk(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var original := Color.WHITE
		if mi.mesh != null and mi.mesh.material is StandardMaterial3D:
			original = (mi.mesh.material as StandardMaterial3D).albedo_color
		match mi.name:
			"Ground":
				mi.set_surface_override_material(0, _mat("grass", Vector3(70, 100, 1), Color(0.52, 0.72, 0.48)))
			"Road":
				mi.set_surface_override_material(0, _mat("dirt_road", Vector3(2, 80, 1)))
			"HubPlaza":
				mi.set_surface_override_material(0, _mat("cobble", Vector3(20, 20, 1), Color(0.78, 0.68, 0.54)))
			"Walls":
				mi.set_surface_override_material(0, _mat("plaster_timber", Vector3(2, 1.5, 1)))
			"Roof":
				var tint := Color(minf(original.r * 1.7, 1.2),
					minf(original.g * 1.7, 1.2), minf(original.b * 1.7, 1.2))
				mi.set_surface_override_material(0, _mat("shingles", Vector3(7, 3, 1), tint))
				# Roofs were walk-through (inside-roof bug): solid box.
				if mi.get_parent() != null and mi.get_parent() \
						.get_node_or_null("RoofBody") == null \
						and mi.mesh != null:
					var body := StaticBody3D.new()
					body.name = "RoofBody"
					body.transform = mi.transform
					var shape := CollisionShape3D.new()
					var box := BoxShape3D.new()
					box.size = mi.mesh.get_aabb().size
					shape.shape = box
					shape.position = mi.mesh.get_aabb().get_center()
					body.add_child(shape)
					mi.get_parent().add_child(body)
			"Door":
				mi.set_surface_override_material(0, _mat("door"))
			"WindowL", "WindowR":
				mi.set_surface_override_material(0, _mat("window_glow", Vector3.ONE,
					Color.WHITE, 0.85))
			"Trunk":
				mi.set_surface_override_material(0, _mat("bark", Vector3(2, 2, 1)))
			"Canopy":
				mi.set_surface_override_material(0, _mat("pine", Vector3(4, 4, 1)))
			"Rock":
				mi.set_surface_override_material(0, _mat("rock", Vector3(2, 2, 1)))
			"Well":
				mi.set_surface_override_material(0, _mat("castle_stone", Vector3(4, 1, 1)))
			"StallA":
				mi.set_surface_override_material(0, _mat("wood_planks", Vector3(2, 1, 1)))
			"StallARoof":
				mi.set_surface_override_material(0, _mat("awning", Vector3(3, 2, 1)))
			"WallFrontL", "WallFrontR", "WallBack", "WallLeft", "WallRight", "Keep":
				mi.set_surface_override_material(0, _mat("castle_stone",
					Vector3(7, 3, 1), Color(0.48, 0.47, 0.58)))
			"GateTop":
				mi.set_surface_override_material(0, _mat("castle_stone",
					Vector3(3, 1, 1), Color(0.48, 0.47, 0.58)))
			"Tower":
				mi.set_surface_override_material(0, _mat("castle_stone",
					Vector3(6, 5, 1), Color(0.48, 0.47, 0.58)))
			"TowerRoof":
				mi.set_surface_override_material(0, _mat("shingles",
					Vector3(6, 3, 1), Color(0.38, 0.42, 0.72)))
	if node is Label3D and node.text in ["Kingdom Hub", "Whispering Meadow",
			"Dark Fortress", "Horse"]:
		node.visible = false
	for child in node.get_children():
		_retexture_walk(child)


func _upgrade_environment(main: Node3D) -> void:
	# v0.3.6: DayNightCycle owns sky/ambient/fog outright. This
	# used to swap in a fixed blue ProceduralSky + sky ambient +
	# saturation 1.12 after the cycle's _ready, so title/intro
	# rendered a different (pink-washed) environment and the
	# cycle had to reclaim it every _apply. Tonemap only now.
	var env_node := main.get_node_or_null(
		"DayNightCycle/WorldEnvironment") as WorldEnvironment
	if env_node == null or env_node.environment == null:
		return
	env_node.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC


# ------------------------------------------------------------------
# Throne hall + castle facade (the reference hero shot)
# Interior: x -48..-20, z -13..13, entrance east facing the plaza.
# ------------------------------------------------------------------

func _build_throne_hall(main: Node3D) -> void:
	var hall := Node3D.new()
	hall.name = "ThroneHall"
	main.add_child(hall)
	var stone := _mat("stone_brick", Vector3(8, 3.4, 1))
	var stone_side := _mat("stone_brick", Vector3(11, 3.4, 1))
	var castle := _mat("castle_stone", Vector3(6, 4, 1))
	var gold := _mat("gold")
	var wood_dark := _mat("wood_planks", Vector3(6, 2, 1), Color(0.62, 0.5, 0.42))

	# Floor: checkered marble + long red carpet to the throne.
	_box(hall, "HallFloor", Vector3(-34, 0.03, 0), Vector3(29, 0.1, 27),
		_mat("marble_checker", Vector3(15, 14, 1)), true)
	var carpet := _box(hall, "RedCarpet", Vector3(-33.5, 0.095, 0),
		Vector3(4.6, 0.03, 28), _mat("carpet", Vector3(1, 14, 1)),
		false, Vector3(0, deg_to_rad(90), 0), false)
	carpet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Carpet path from the plaza to the doors.
	_box(hall, "CarpetPath", Vector3(-12.5, 0.015, 0), Vector3(4.2, 0.03, 14),
		_mat("carpet", Vector3(1, 7, 1)), false,
		Vector3(0, deg_to_rad(90), 0), false)

	# Walls (solid). Facade has a 6 m wide, 6 m tall door opening.
	_box(hall, "FacadeL", Vector3(-20, 5, -8), Vector3(1.6, 10, 10), stone, true)
	_box(hall, "FacadeR", Vector3(-20, 5, 8), Vector3(1.6, 10, 10), stone, true)
	_box(hall, "FacadeTop", Vector3(-20, 8, 0), Vector3(1.6, 4, 6.4), stone, true)
	_box(hall, "WallNorth", Vector3(-34, 4.5, -13), Vector3(29, 9, 1.4), stone_side, true)
	_box(hall, "WallSouth", Vector3(-34, 4.5, 13), Vector3(29, 9, 1.4), stone_side, true)
	_box(hall, "WallWest", Vector3(-48, 4.5, 0), Vector3(1.4, 9, 27.4), stone, true)
	# Stone skirting course: walls sit ON a plinth, never flush.
	for skirt in [[Vector3(-19.55, 0.12, -8), Vector3(2.3, 0.85, 10.6)],
			[Vector3(-19.55, 0.12, 8), Vector3(2.3, 0.85, 10.6)],
			[Vector3(-34, 0.12, -13.45), Vector3(29.6, 0.85, 2.1)],
			[Vector3(-34, 0.12, 13.45), Vector3(29.6, 0.85, 2.1)],
			[Vector3(-48.45, 0.12, 0), Vector3(2.1, 0.85, 28)]]:
		_box(hall, "HallSkirting", skirt[0], skirt[1], castle, true)
	# Gold trim + battlements on the facade.
	_box(hall, "FacadeTrim", Vector3(-19.1, 6.15, 0), Vector3(0.25, 0.35, 7.4), gold,
		false, Vector3.ZERO, false)
	for i in 9:
		_box(hall, "Merlon", Vector3(-20, 10.45, -12 + i * 3),
			Vector3(1.7, 0.9, 1.5), castle)
	_label(hall, "Throne Hall", Vector3(-18.6, 7.4, 0), Color(1, 0.9, 0.6), 0.011)

	# Big double doors, swung open inward (reference 2).
	for side in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.name = "DoorHinge"
		hinge.position = Vector3(-20, 0, side * 3.0)
		hinge.rotation.y = side * deg_to_rad(112)
		hall.add_child(hinge)
		_box(hinge, "CastleDoor", Vector3(0, 3, -side * 1.5),
			Vector3(0.22, 6, 3), _mat("door"), true)
	# Door frame columns + arch stones.
	for side in [-1.0, 1.0]:
		_cyl(hall, "DoorColumn", Vector3(-19.2, 3, side * 3.7), 0.42, 6,
			_mat("marble_white", Vector3(2, 4, 1)), -1.0, Vector3.ZERO, 12, true)
		_box(hall, "DoorCapital", Vector3(-19.2, 6.2, side * 3.7),
			Vector3(1.1, 0.45, 1.1), gold)
	for i in 7:
		var angle := PI * float(i) / 6.0
		_box(hall, "ArchStone",
			Vector3(-19.4, 6.1 + sin(angle) * 1.5, cos(angle) * 3.4),
			Vector3(0.5, 0.75, 0.95), castle, false,
			Vector3(angle - PI / 2.0, 0, 0), false)
	# Entrance steps.
	for i in 3:
		_box(hall, "EntranceStep", Vector3(-18.6 + i * 0.55, 0.09 + (2 - i) * 0.0, 0),
			Vector3(1.1, 0.18, 8.4), _mat("marble_white", Vector3(4, 1, 1)), true)

	# Corner towers with red cone roofs + flags (exterior castle).
	for tower_pos in [Vector3(-20, 0, -14.5), Vector3(-20, 0, 14.5),
			Vector3(-48, 0, -14.5), Vector3(-48, 0, 14.5)]:
		_cyl(hall, "CastleTowerPlinth", tower_pos + Vector3(0, 0.05, 0),
			3.55, 0.9, castle, -1.0, Vector3.ZERO, 14, true)
		_cyl(hall, "CastleTower", tower_pos + Vector3(0, 7, 0), 3.1, 14,
			castle, -1.0, Vector3.ZERO, 14, true)
		_cyl(hall, "TowerCollar", tower_pos + Vector3(0, 14.1, 0), 3.5, 0.7,
			gold, -1.0, Vector3.ZERO, 14)
		_cyl(hall, "TowerRoof", tower_pos + Vector3(0, 16.4, 0), 3.9, 4.2,
			_mat("shingles", Vector3(8, 3, 1)), 0.05, Vector3.ZERO, 14)
		_flag(hall, tower_pos + Vector3(0, 18.4, 0), Color(0.72, 0.14, 0.18))
		for wy in [5.0, 9.5]:
			_box(hall, "TowerWindow",
				tower_pos + Vector3(2.2, wy, 2.2 if tower_pos.z > 0 else -2.2),
				Vector3(0.7, 1.2, 0.7), _mat("window_glow", Vector3.ONE,
					Color.WHITE, 0.9), false, Vector3.ZERO, false)
	# Hall roof: two shingled slabs meeting at a ridge.
	for side in [-1.0, 1.0]:
		_box(hall, "HallRoof", Vector3(-34, 11.6, side * 6.6),
			Vector3(30, 0.35, 15.5), _mat("shingles", Vector3(12, 5, 1)),
			true, Vector3(side * deg_to_rad(24), 0, 0))
	_box(hall, "RidgeBeam", Vector3(-34, 14.6, 0), Vector3(30, 0.4, 0.7), gold)
	_flag(hall, Vector3(-20, 14.6, 0), Color(0.72, 0.14, 0.18))
	_flag(hall, Vector3(-48, 14.6, 0), Color(0.16, 0.3, 0.75))

	# Ceiling + beams (interior).
	_box(hall, "Ceiling", Vector3(-34, 9.3, 0), Vector3(29, 0.4, 27),
		wood_dark, true)
	for bx in [-44.0, -37.0, -30.0, -23.0]:
		_box(hall, "CeilingBeam", Vector3(bx, 8.85, 0), Vector3(0.55, 0.55, 26),
			_mat("wood_planks", Vector3(1, 6, 1), Color(0.55, 0.42, 0.34)))

	# Stained-glass windows: three per side wall + huge one behind
	# the throne. Emissive so they glow day and night.
	var glass := _mat("stained_glass", Vector3.ONE, Color.WHITE, 0.35)
	for wx in [-27.0, -34.0, -41.0]:
		for side in [-1.0, 1.0]:
			_box(hall, "StainedGlass", Vector3(wx, 5.1, side * 12.25),
				Vector3(3.1, 6.4, 0.12), glass, false, Vector3.ZERO, false)
			_box(hall, "WindowSill", Vector3(wx, 1.75, side * 12.2),
				Vector3(3.6, 0.35, 0.4), _mat("marble_white", Vector3(2, 1, 1)),
				false, Vector3.ZERO, false)
	_box(hall, "ThroneGlass", Vector3(-47.2, 5.3, 0), Vector3(0.12, 7.6, 5.6),
		_mat("stained_glass", Vector3(2, 1, 1), Color.WHITE, 0.35),
		false, Vector3.ZERO, false)

	# Pillars with marble shafts and gold capitals.
	for px in [-26.0, -33.0, -40.0]:
		for side in [-1.0, 1.0]:
			_box(hall, "PillarBase", Vector3(px, 0.35, side * 7.5),
				Vector3(1.9, 0.7, 1.9), _mat("castle_stone", Vector3(2, 1, 1)), true)
			_cyl(hall, "Pillar", Vector3(px, 4.6, side * 7.5), 0.82, 7.8,
				_mat("stone_brick", Vector3(3, 5, 1)), -1.0, Vector3.ZERO, 12, true)
			_box(hall, "PillarCapital", Vector3(px, 8.7, side * 7.5),
				Vector3(2.0, 0.55, 2.0), gold)
			_banner(hall, Vector3(px, 7.6, side * 12.1),
				0.0 if side < 0 else PI, side > 0, 1.15)
	# Facade banners flanking the door.
	_banner(hall, Vector3(-19.0, 9.2, -6.5), deg_to_rad(90), false, 1.25)
	_banner(hall, Vector3(-19.0, 9.2, 6.5), deg_to_rad(90), true, 1.25)

	# Braziers with flickering lights down the carpet.
	for bx in [-28.0, -38.0]:
		for side in [-1.0, 1.0]:
			var pos := Vector3(bx, 0, side * 4.6)
			_cyl(hall, "BrazierStand", pos + Vector3(0, 0.65, 0), 0.14, 1.3,
				_flat(Color(0.2, 0.18, 0.22)), -1.0, Vector3.ZERO, 8, true)
			_cyl(hall, "BrazierBowl", pos + Vector3(0, 1.42, 0), 0.62, 0.42,
				_mat("gold"), 0.3, Vector3.ZERO, 12)
			_flame(hall, pos + Vector3(0, 1.95, 0), 1.15)
			_torch_light(hall, pos + Vector3(0, 2.3, 0),
				Color(1.0, 0.62, 0.3), 1.5, 11.0)
	# Soft interior fill so the hall reads at night.
	var fill := OmniLight3D.new()
	fill.name = "HallFillLight"
	fill.position = Vector3(-34, 7.6, 0)
	fill.light_color = Color(1.0, 0.85, 0.65)
	fill.light_energy = 0.85
	fill.omni_range = 34.0
	fill.add_to_group("quality_lights")
	fill.set_meta("tier", 0)
	hall.add_child(fill)

	# Throne platform, steps, throne, king and guards.
	_box(hall, "ThronePlatform", Vector3(-45.6, 0.45, 0), Vector3(5.2, 0.9, 11),
		_mat("marble_checker", Vector3(3, 6, 1)), true)
	for i in 3:
		var throne_top := 0.68 - i * 0.225
		_box(hall, "ThroneStep",
			Vector3(-42.6 + i * 0.62, throne_top * 0.5, 0),
			Vector3(0.7, throne_top, 6.4),
			_mat("marble_white", Vector3(1, 3, 1)))
	_ramp_collision(hall, "ThroneStepRamp", Vector3(-42.1, 0.40, 0),
		Vector3(3.9, 0.25, 6.4), Vector3(0, 0, -atan2(0.9, 2.6)))
	_box(hall, "PlatformTrim", Vector3(-43.05, 0.92, 0), Vector3(0.18, 0.12, 11), gold,
		false, Vector3.ZERO, false)
	_build_throne(hall, Vector3(-46.2, 0.9, 0))
	_make_npc(hall, "KingAldric", Vector3(-46.0, 0.95, 0), deg_to_rad(-90),
		"King Aldric",
		["Welcome to my hall, {name}. The stained glass has watched over this kingdom for three hundred years.",
			"My daughter Elia is held in the dark fortress. Rescue her, and this kingdom is in your debt.",
			"Or rest a while. Even kings take a quiet day now and then."],
		"king")
	for side in [-1.0, 1.0]:
		_make_npc(hall, "ThroneGuard", Vector3(-42.2, 0.1, side * 3.4),
			deg_to_rad(-90), "Royal Guard",
			["The King is expecting you, {name}.", "Mind the carpet. It is older than both of us."],
			"guard")
	# Candelabra near the throne.
	for side in [-1.0, 1.0]:
		var pos := Vector3(-44.6, 0.9, side * 4.6)
		_cyl(hall, "Candelabra", pos + Vector3(0, 0.9, 0), 0.09, 1.8,
			_mat("gold"), -1.0, Vector3.ZERO, 8, true)
		for cx in [-0.35, 0.0, 0.35]:
			_cyl(hall, "Candle", pos + Vector3(0, 1.95, cx), 0.05, 0.34,
				_flat(Color(0.95, 0.92, 0.85)), -1.0, Vector3.ZERO, 6, false, false)
			_flame(hall, pos + Vector3(0, 2.28, cx), 0.32)
		_torch_light(hall, pos + Vector3(0, 2.5, 0), Color(1.0, 0.72, 0.4), 1.1, 9.0, 2)


func _build_throne(hall: Node3D, base: Vector3) -> void:
	var gold := _mat("gold")
	var red_velvet := _flat(Color(0.58, 0.07, 0.14))
	_box(hall, "ThroneSeat", base + Vector3(0, 0.55, 0), Vector3(1.5, 0.35, 1.7),
		red_velvet, true)
	_box(hall, "ThroneBase", base + Vector3(0, 0.22, 0), Vector3(1.7, 0.45, 1.9), gold, true)
	_box(hall, "ThroneBack", base + Vector3(-0.72, 1.9, 0), Vector3(0.32, 3.4, 1.9),
		red_velvet, true)
	_box(hall, "ThroneBackFrame", base + Vector3(-0.9, 1.95, 0),
		Vector3(0.18, 3.7, 2.15), gold)
	_box(hall, "ThroneCrest", base + Vector3(-0.85, 4.05, 0),
		Vector3(0.2, 0.7, 0.7), gold, false, Vector3(0, 0, deg_to_rad(45)), false)
	_sphere(hall, "ThroneGem", base + Vector3(-0.68, 4.05, 0), 0.17,
		_flat(Color(0.85, 0.15, 0.25), 1.2), Vector3.ONE, false)
	for side in [-1.0, 1.0]:
		_box(hall, "ThroneArm", base + Vector3(0, 1.0, side * 0.92),
			Vector3(1.5, 0.18, 0.24), gold)
		_cyl(hall, "ThronePost", base + Vector3(0.62, 0.55, side * 0.92), 0.11, 1.1,
			gold, -1.0, Vector3.ZERO, 8)
		_sphere(hall, "ThroneOrb", base + Vector3(0.62, 1.22, side * 0.92), 0.15,
			_flat(Color(0.25, 0.55, 0.95), 0.8), Vector3.ONE, false)
		_cyl(hall, "ThroneSpire", base + Vector3(-0.85, 4.0, side * 1.0), 0.09, 0.9,
			gold, 0.01, Vector3.ZERO, 8)


## Runtime NPC with dialogue (king, guards).
func _make_npc(parent: Node, node_name: String, pos: Vector3, yaw: float,
		npc_name: String, lines: Array, kind: String) -> CharacterBody3D:
	var npc := CharacterBody3D.new()
	npc.name = node_name
	npc.position = pos
	npc.rotation.y = yaw
	npc.set_script(load("res://scripts/characters/npc.gd"))
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.8
	shape.shape = capsule
	# Capsule bottom exactly at the node origin: the visual shoe
	# sole sits at y=-0.014, so resting origin == surface height
	# and feet read flush. (At 0.95 the bottom was +0.05 and
	# every character settled 5 cm sunk into the ground.)
	shape.position = Vector3(0, 0.90, 0)
	npc.add_child(shape)
	parent.add_child(npc)
	npc.set("npc_name", npc_name)
	var typed_lines: Array[String] = []
	for line in lines:
		typed_lines.append(String(line))
	npc.set("lines", typed_lines)
	# v0.3.5 outfit identity: guards wear settlement livery,
	# everyone else gets a name-varied outfit (no clones).
	var outfit := CharacterVisuals.villager_outfit(npc_name)
	match kind:
		"king":
			CharacterVisuals.build_king(npc)
		"guard":
			CharacterVisuals.build_knight(npc,
				CharacterVisuals.guard_outfit(npc_name, node_name))
		"blacksmith":
			outfit.merge({"tunic": Color(0.32, 0.3, 0.34),
				"apron": true, "beard": true}, true)
			CharacterVisuals.build_villager(npc, outfit)
		"alchemist":
			outfit.merge({"tunic": Color(0.42, 0.3, 0.68),
				"hair": Color(0.75, 0.4, 0.85),
				"robe": true, "staff": true}, true)
			CharacterVisuals.build_villager(npc, outfit)
		"innkeeper":
			outfit.merge({"apron": true}, true)
			CharacterVisuals.build_villager(npc, outfit)
		"farmer":
			outfit.merge({"hat": true, "basket": true}, true)
			CharacterVisuals.build_villager(npc, outfit)
		"fisher":
			outfit.merge({"tunic": Color(0.25, 0.45, 0.62),
				"hat": true}, true)
			CharacterVisuals.build_villager(npc, outfit)
		_:
			CharacterVisuals.build_villager(npc, outfit)
	_label(npc, npc_name, Vector3(0, 2.55 if kind == "king" else 2.45, 0),
		Color(1, 0.92, 0.7))
	return npc


# ------------------------------------------------------------------
# Exterior beauty pass: mountains, clouds, waterfall, pond, bridge,
# lamps, fences, trees, fortress dressing.
# ------------------------------------------------------------------

## One mountain as a ridge cluster: a wide blunt main peak
## (stretched + rotated so the silhouette is irregular), two
## lower shoulder peaks, a dark foothill skirt, and a small soft
## snow cap only near the summit. Deterministic from position so
## builder RNG sequences (trees, clouds) never shift.
func _mountain(parent: Node, pos: Vector3, radius: float,
		height: float) -> void:
	var rock_mat := _mat("rock", Vector3(10, 8, 1),
		Color(0.54, 0.6, 0.76))
	var rock_dark := _mat("rock", Vector3(8, 6, 1),
		Color(0.42, 0.48, 0.62))
	var snow_mat := _flat(Color(0.87, 0.89, 0.93))
	var seed_v := sin(pos.x * 12.9898 + pos.z * 78.233) * 43758.5453
	var frac := seed_v - floorf(seed_v)
	var yaw := frac * TAU
	# Foothill skirt: broad, low, dark — grounds the peak.
	# v0.3.8 ROOT CAUSE: skirt was radius*1.45 scaled 1.3x and the
	# peak radius*1.12 scaled 1.35x, so one "mountain" spanned
	# ~170 m and its grey slope covered Emberford/Willowmere/
	# Stonepeak houses while the player walked on flat Y=0 under
	# it (chest-deep sinking). Footprint now <= ~1.1*radius and
	# every ring position sits outside playable ground (audit
	# test). Exact trimesh collision matches the visual slope.
	var skirt := _cyl(parent, "MountainSkirt",
		pos + Vector3(0, height * 0.09 - 2.0, 0), radius * 0.95,
		height * 0.22, rock_dark, radius * 0.55,
		Vector3(0, yaw, 0), 8, false, false)
	skirt.scale = Vector3(1.15, 1.0, 0.8)
	# Unique names: duplicate siblings get @-renamed by Godot,
	# which makes ridge parts unfindable for tests/QA.
	var tag := "_%d_%d" % [int(pos.x), int(pos.z)]
	skirt.name = "MountainSkirt" + tag
	# Shoulder peaks around the main summit.
	var solid_parts: Array = [skirt]
	for side in [-1.0, 1.0]:
		var off := Vector3(cos(yaw) * side * radius * 0.45, 0,
			sin(yaw) * side * radius * 0.45)
		var shoulder_h := height * (0.58 + 0.14 * frac) \
			if side < 0.0 else height * (0.72 - 0.14 * frac)
		var shoulder := _cyl(parent, "MountainShoulder",
			pos + off + Vector3(0, shoulder_h * 0.5 - 2.0, 0),
			radius * 0.45, shoulder_h, rock_dark, radius * 0.07,
			Vector3(0, yaw + side * 0.7, 0), 7, false, false)
		shoulder.scale = Vector3(1.25, 1.0, 0.8)
		shoulder.name = "MountainShoulder" + tag + str(int(side))
		solid_parts.append(shoulder)
	# Main peak: wider and blunter than the old pyramid cone.
	var peak_h := height * 0.94
	var peak := _cyl(parent, "Mountain",
		pos + Vector3(0, peak_h * 0.5 - 2.0, 0), radius * 0.62,
		peak_h, rock_mat, radius * 0.08, Vector3(0, yaw + 0.4, 0),
		7, false, false)
	peak.scale = Vector3(1.2, 1.0, 0.85)
	peak.name = "Mountain" + tag
	# Snow only on the top ~16%, following the peak's stretch.
	var cap_h := peak_h * 0.17
	var cap := _cyl(parent, "SnowCap",
		pos + Vector3(0, peak_h - cap_h * 0.5 - 1.9, 0),
		radius * 0.2, cap_h, snow_mat, radius * 0.08,
		Vector3(0, yaw + 0.4, 0), 7, false, false)
	cap.scale = Vector3(1.2, 1.0, 0.85)
	cap.name = "SnowCap" + tag
	# Exact trimesh collision on EVERY solid part — skirt, both
	# shoulders and peak (shoulders were walk-through before).
	# Generated StaticBody3D on layer 1, mask 1 (player mask
	# includes layer 1).
	solid_parts.append(peak)
	for part in solid_parts:
		part.create_trimesh_collision()
		var body := part.get_child(part.get_child_count() - 1) as StaticBody3D
		if body != null:
			body.collision_layer = 1
			body.collision_mask = 1


func _build_exterior(main: Node3D) -> void:
	var world := Node3D.new()
	world.name = "ExteriorArt"
	main.add_child(world)
	var rng := RandomNumberGenerator.new()
	rng.seed = 777

	# Mountain ring: wide irregular ridges with soft snow caps,
	# blue-grey so fog blends them into the horizon (v0.3.1 —
	# the old single cones read as sharp cartoon pyramids).
	for data in [[-140, -80, 40, 50], [-112, -182, 44, 60], [-20, -190, 50, 68],
			[55, -180, 44, 56], [120, -140, 42, 52], [145, -45, 38, 46],
			[140, 45, 38, 44], [-145, 35, 40, 48], [-120, -165, 38, 48]]:
		_mountain(world, Vector3(data[0], 0, data[1]),
			float(data[2]), float(data[3]))

	# Drifting blobby clouds.
	var cloud_mat := _flat(Color(0.9, 0.92, 0.95), 0.1)
	for i in 10:
		var cloud := Node3D.new()
		cloud.name = "Cloud"
		cloud.position = Vector3(rng.randf_range(-115, 115),
			rng.randf_range(40, 56), rng.randf_range(-130, 45))
		world.add_child(cloud)
		for puff in 4:
			var puff_mi := _sphere(cloud, "CloudPuff",
				Vector3(puff * 3.4 - 5.0, rng.randf_range(-0.6, 0.9),
					rng.randf_range(-1.6, 1.6)),
				rng.randf_range(2.6, 4.4), cloud_mat, Vector3(1.35, 0.55, 1), false)
			puff_mi.visibility_range_end = 170.0
		_clouds.append(cloud)

	# Stream across the road + arched plank bridge.
	_water_material = PixelMaterials.named("water", Vector3(16, 2, 1),
		Color(0.5, 0.64, 0.84), 0.0).duplicate()
	_box(world, "Stream", Vector3(0, 0.06, -34), Vector3(86, 0.1, 4.6),
		_water_material, false, Vector3.ZERO, false)
	var bridge_wood := _mat("wood_planks", Vector3(1, 2, 1))
	for i in 9:
		var t := float(i) / 8.0
		var z := -38.2 + t * 8.4
		var y := 0.32 + sin(t * PI) * 0.55
		_box(world, "BridgePlank", Vector3(0, y, z), Vector3(5.4, 0.16, 1.05),
			bridge_wood, false, Vector3(-cos(t * PI) * 0.30, 0, 0))
	# ONE smooth ramp per half, toes extended flush to the road
	# (Y=0 at z=-41.2 / -26.8, crown top 0.96 at z=-34); the old
	# half-ramps ended at y=0.39, a step for foot and horse.
	var bridge_angle := atan2(0.96, 7.2)
	_ramp_collision(world, "BridgeRampS", Vector3(0, 0.355, -37.6),
		Vector3(5.0, 0.25, 7.3), Vector3(-bridge_angle, 0, 0))
	_ramp_collision(world, "BridgeRampN", Vector3(0, 0.355, -30.4),
		Vector3(5.0, 0.25, 7.3), Vector3(bridge_angle, 0, 0))
	for side in [-1.0, 1.0]:
		for i in 5:
			var t := float(i) / 4.0
			_cyl(world, "BridgePost",
				Vector3(side * 2.55, 0.85 + sin(t * PI) * 0.55, -38.2 + t * 8.4),
				0.09, 1.1, bridge_wood, -1.0, Vector3.ZERO, 8)
		_box(world, "BridgeRail", Vector3(side * 2.55, 1.55, -34),
			Vector3(0.14, 0.14, 8.8), bridge_wood)
		# Sloped invisible rail walls so nobody slips off the side.
		_ramp_collision(world, "BridgeRailWallS",
			Vector3(side * 2.62, 0.86, -37.6), Vector3(0.18, 1.0, 7.3),
			Vector3(-bridge_angle, 0, 0))
		_ramp_collision(world, "BridgeRailWallN",
			Vector3(side * 2.62, 0.86, -30.4), Vector3(0.18, 1.0, 7.3),
			Vector3(bridge_angle, 0, 0))

	# Pond + waterfall cliff east of the meadow.
	_cyl(world, "Pond", Vector3(31, 0.05, -47), 9.5, 0.12,
		_water_material, -1.0, Vector3.ZERO, 24, false, false)
	_cyl(world, "PondSand", Vector3(31, 0.02, -47), 10.6, 0.08,
		_mat("dirt_road", Vector3(6, 6, 1), Color(0.9, 0.84, 0.68)),
		-1.0, Vector3.ZERO, 24, false, false)
	var cliff_mat := _mat("rock", Vector3(4, 4, 1), Color(0.76, 0.79, 0.86))
	_box(world, "WaterfallCliff", Vector3(43, 5.5, -52), Vector3(9, 11, 12),
		cliff_mat, true)
	_box(world, "CliffTop", Vector3(44, 11.4, -52), Vector3(11, 1.2, 14),
		_mat("grass", Vector3(5, 6, 1)), true)
	_cyl(world, "CliffPine", Vector3(46, 14.6, -57), 2.2, 5.5,
		_mat("pine", Vector3(4, 4, 1)), 0.05, Vector3.ZERO, 10)
	_waterfall_material = PixelMaterials.named("waterfall", Vector3(1, 2.2, 1),
		Color.WHITE, 0.25).duplicate()
	_box(world, "Waterfall", Vector3(38.4, 5.4, -50), Vector3(0.25, 10.8, 6.2),
		_waterfall_material, false, Vector3(0, 0, deg_to_rad(4)), false)
	for i in 7:
		_sphere(world, "Foam", Vector3(37.6 + rng.randf_range(-0.7, 0.7), 0.35,
			-52 + rng.randf_range(-2.4, 2.4)), rng.randf_range(0.5, 1.0),
			_flat(Color(0.94, 0.98, 1.0), 0.3), Vector3(1, 0.55, 1), false)
	for i in 8:
		var rock_pos := Vector3(31 + cos(TAU * i / 8.0) * 10.2, 0.4,
			-47 + sin(TAU * i / 8.0) * 10.2)
		var rock_r := rng.randf_range(0.7, 1.3)
		_sphere(world, "PondRock", rock_pos, rock_r, cliff_mat)
		_sphere_collision(world, "PondRockBody", rock_pos, rock_r)

	# Round trees, bushes, grass tufts, extra flowers.
	for i in 16:
		var pos := Vector3(rng.randf_range(-46, 46), 0, rng.randf_range(-80, 22))
		if absf(pos.x) < 7.0 or (pos.x < -16 and absf(pos.z) < 18) \
				or pos.distance_to(Vector3(31, 0, -47)) < 13.0:
			continue
		_round_tree(world, pos, rng.randf_range(0.85, 1.35))
	# Bushes / grass tufts / flowers as MultiMesh scatter: a handful
	# of draw calls instead of ~190 individual meshes (phone perf).
	var bush_transforms: Array = []
	for i in 26:
		var pos := Vector3(rng.randf_range(-44, 44), 0.45, rng.randf_range(-78, 24))
		if absf(pos.x) < 5.5 or (pos.x < -17 and absf(pos.z) < 16):
			continue
		var bush_scale := rng.randf_range(0.55, 1.0)
		bush_transforms.append(Transform3D(
			Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(
				Vector3(1.15, 0.75, 1.15) * bush_scale), pos))
	var bush_mesh := CylinderMesh.new()
	bush_mesh.top_radius = 0.18
	bush_mesh.bottom_radius = 1.0
	bush_mesh.height = 1.5
	bush_mesh.radial_segments = 9
	bush_mesh.material = _mat("pine", Vector3(3, 3, 1),
		Color(0.42, 0.58, 0.44))
	_scatter(world, "Bushes", bush_mesh, bush_transforms, 1)
	var tuft_colors := [Color(0.24, 0.42, 0.2), Color(0.32, 0.5, 0.24),
		Color(0.18, 0.36, 0.18)]
	var tuft_transforms: Array = []
	var tuft_instance_colors: Array = []
	for i in 110:
		var pos := Vector3(rng.randf_range(-48, 48), 0.3, rng.randf_range(-84, 26))
		if absf(pos.x) < 4.0 or (pos.x < -17 and absf(pos.z) < 16):
			continue
		tuft_transforms.append(Transform3D(
			Basis.from_euler(Vector3(rng.randf_range(-0.14, 0.14),
				rng.randf_range(0, TAU), rng.randf_range(-0.14, 0.14)))
				.scaled(Vector3.ONE * rng.randf_range(0.8, 1.35)), pos))
		tuft_instance_colors.append(tuft_colors[i % 3])
	var tuft_mesh := CylinderMesh.new()
	tuft_mesh.top_radius = 0.03
	tuft_mesh.bottom_radius = 0.3
	tuft_mesh.height = 0.62
	tuft_mesh.radial_segments = 6
	var tuft_material := StandardMaterial3D.new()
	tuft_material.vertex_color_use_as_albedo = true
	tuft_material.roughness = 0.95
	tuft_mesh.material = tuft_material
	_scatter(world, "GrassTufts", tuft_mesh, tuft_transforms, 2,
		tuft_instance_colors)
	var flower_colors := [Color(0.82, 0.5, 0.58), Color(0.85, 0.72, 0.34),
		Color(0.62, 0.55, 0.78), Color(0.82, 0.42, 0.32)]
	var flower_transforms: Array = []
	var flower_instance_colors: Array = []
	var stem_transforms: Array = []
	for i in 80:
		var pos := Vector3(rng.randf_range(-42, 42), 0.24, rng.randf_range(-80, 24))
		if absf(pos.x) < 4.0 or (pos.x < -17 and absf(pos.z) < 16):
			continue
		flower_transforms.append(Transform3D(Basis(), pos))
		flower_instance_colors.append(flower_colors[i % 4])
		stem_transforms.append(Transform3D(Basis(), pos + Vector3(0, -0.14, 0)))
	var flower_mesh := SphereMesh.new()
	flower_mesh.radius = 0.14
	flower_mesh.height = 0.28
	flower_mesh.radial_segments = 8
	flower_mesh.rings = 5
	var flower_material := StandardMaterial3D.new()
	flower_material.vertex_color_use_as_albedo = true
	flower_material.roughness = 0.9
	flower_mesh.material = flower_material
	_scatter(world, "Flowers", flower_mesh, flower_transforms, 2,
		flower_instance_colors)
	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.025
	stem_mesh.bottom_radius = 0.025
	stem_mesh.height = 0.3
	stem_mesh.radial_segments = 5
	stem_mesh.material = _flat(tuft_colors[0])
	_scatter(world, "FlowerStems", stem_mesh, stem_transforms, 2)

	# Fences along the road.
	for side in [-1.0, 1.0]:
		for segment in [[-19.0, -30.0], [-40.0, -50.0]]:
			var z0: float = segment[0]
			var z1: float = segment[1]
			var posts := int(absf(z1 - z0) / 2.75) + 1
			for i in posts:
				_box(world, "FencePost",
					Vector3(side * 4.4, 0.55, lerpf(z0, z1, float(i) / (posts - 1))),
					Vector3(0.16, 1.1, 0.16), bridge_wood)
			for rail_y in [0.42, 0.88]:
				_box(world, "FenceRail",
					Vector3(side * 4.4, rail_y, (z0 + z1) * 0.5),
					Vector3(0.14, 0.16, absf(z1 - z0)), bridge_wood, true)

	# Lamp posts around the plaza and carpet path (2 real lights).
	var lamp_positions := [Vector3(-5, 0, 14), Vector3(5, 0, 14),
		Vector3(-5, 0, -6), Vector3(5, 0, -6),
		Vector3(-15, 0, -4.5), Vector3(-15, 0, 4.5)]
	for i in lamp_positions.size():
		var pos: Vector3 = lamp_positions[i]
		_cyl(world, "LampPost", pos + Vector3(0, 1.5, 0), 0.09, 3.0,
			_flat(Color(0.18, 0.17, 0.2)), -1.0, Vector3.ZERO, 8, true)
		_box(world, "LampGlass", pos + Vector3(0, 3.25, 0), Vector3(0.38, 0.5, 0.38),
			_mat("window_glow", Vector3.ONE, Color.WHITE, 0.45), false,
			Vector3.ZERO, false)
		_cyl(world, "LampCap", pos + Vector3(0, 3.72, 0), 0.48, 0.42,
			_flat(Color(0.18, 0.17, 0.2)), 0.05, Vector3.ZERO, 4)
		if i < 2:
			_torch_light(world, pos + Vector3(0, 3.3, 0),
				Color(1.0, 0.75, 0.45), 1.0, 12.0)

	# Second market stall, crates, barrels, well roof.
	_box(world, "StallBFoundation", Vector3(-8.5, -0.28, 8),
		Vector3(3.7, 1.0, 2.5),
		_mat("castle_stone", Vector3(2, 1, 1), Color(0.7, 0.66, 0.58)), true)
	_box(world, "StallB", Vector3(-8.5, 1.22, 8), Vector3(3.2, 2.0, 2.0),
		_mat("wood_planks", Vector3(2, 1, 1)), true)
	_box(world, "StallBRoof", Vector3(-8.5, 2.62, 8), Vector3(3.8, 0.16, 2.6),
		_mat("awning", Vector3(3, 2, 1), Color(0.52, 0.66, 1.05)), false,
		Vector3(deg_to_rad(7), 0, 0))
	for i in 6:
		_sphere(world, "MarketFruit",
			Vector3(-9.7 + (i % 3) * 1.1, 2.37, 7.5 + (i / 3) * 0.9), 0.3,
			_flat([Color(0.9, 0.3, 0.2), Color(0.98, 0.7, 0.2),
				Color(0.55, 0.85, 0.3)][i % 3]), Vector3.ONE, false)
	for crate_pos in [Vector3(9.5, 0.45, 2.5), Vector3(10.4, 0.45, 3.4),
			Vector3(9.9, 1.3, 3.0), Vector3(-6.5, 0.45, -11.5)]:
		_box(world, "Crate", crate_pos, Vector3(0.9, 0.9, 0.9),
			_mat("wood_planks", Vector3(1, 1, 1)), true,
			Vector3(0, rng.randf_range(0, 0.8), 0))
	for barrel_pos in [Vector3(8.6, 0.55, 8.5), Vector3(9.5, 0.55, 9.3),
			Vector3(-11.5, 0.55, -1.5)]:
		_cyl(world, "Barrel", barrel_pos, 0.46, 1.1,
			_mat("wood_planks", Vector3(3, 1, 1)), 0.4, Vector3.ZERO, 12, true)
		_cyl(world, "BarrelBand", barrel_pos + Vector3(0, 0.3, 0), 0.48, 0.09,
			_flat(Color(0.2, 0.2, 0.24)), -1.0, Vector3.ZERO, 12, false, false)
	# Well roof on posts.
	for side in [-1.0, 1.0]:
		_cyl(world, "WellPost", Vector3(-4 + side * 1.15, 1.5, 4), 0.09, 3.0,
			bridge_wood, -1.0, Vector3.ZERO, 8, true)
	_cyl(world, "WellRoof", Vector3(-4, 3.45, 4), 1.9, 1.1,
		_mat("shingles", Vector3(5, 2, 1)), 0.05, Vector3.ZERO, 4)
	_cyl(world, "WellBucket", Vector3(-4, 1.65, 4), 0.3, 0.42,
		bridge_wood, 0.24, Vector3.ZERO, 10)

	var flower_mats := [_flat(Color(0.82, 0.5, 0.58)), _flat(Color(0.85, 0.72, 0.34)),
		_flat(Color(0.62, 0.55, 0.78)), _flat(Color(0.82, 0.42, 0.32))]
	# House chimneys + flower boxes.
	var hub := main.get_node_or_null("KingdomHub")
	if hub != null:
		for child in hub.get_children():
			if child is Node3D and child.get_node_or_null("Walls") != null:
				_box(child, "Chimney", Vector3(1.7, 5.6, 0.8),
					Vector3(0.8, 1.9, 0.8), _mat("stone_brick", Vector3(1, 2, 1)))
				_box(child, "FlowerBox", Vector3(0, 1.55, -2.55),
					Vector3(3.6, 0.35, 0.4), bridge_wood, false, Vector3.ZERO, false)
				for i in 6:
					_sphere(child, "WindowFlower",
						Vector3(-1.5 + i * 0.6, 1.85, -2.55), 0.17,
						flower_mats[i % 4], Vector3.ONE, false)

	# Dark fortress dressing: banners, purple braziers, dead trees.
	var fortress := main.get_node_or_null("DarkFortress")
	if fortress != null:
		# Scene towers (r=3.2, h=12) shipped without bodies:
		# the player walked straight through the corner towers.
		for tower_pos in [Vector3(-22, 6, -88), Vector3(22, 6, -88),
				Vector3(-22, 6, -116), Vector3(22, 6, -116)]:
			_cylinder_collision(fortress, "FortressTowerBody",
				tower_pos, 3.2, 12.0)
			_cyl(fortress, "FortressTowerPlinth",
				Vector3(tower_pos.x, 0.05, tower_pos.z), 3.65, 0.9,
				_mat("castle_stone", Vector3(5, 1, 1), Color(0.5, 0.48, 0.56)),
				-1.0, Vector3.ZERO, 14, true)
		for skirt in [[Vector3(-13, 0.12, -88), Vector3(18.6, 0.85, 2.7)],
				[Vector3(13, 0.12, -88), Vector3(18.6, 0.85, 2.7)],
				# Split around the v0.3.9 keep (was one 44.6 course
				# at z=-116 slicing through the keep interior).
				[Vector3(-19.3, 0.12, -116), Vector3(5.4, 0.85, 2.7)],
				[Vector3(19.3, 0.12, -116), Vector3(5.4, 0.85, 2.7)],
				[Vector3(-22, 0.12, -102), Vector3(2.7, 0.85, 30.6)],
				[Vector3(22, 0.12, -102), Vector3(2.7, 0.85, 30.6)],
				# v0.3.9 enterable keep (FortressBuilder): skirting
				# split around the 6.4 m doorway (x[-3.2,3.2] at
				# z=-108.9 stays clear) + side/back plinth courses.
				# Flush with the inner wall faces: plinth reads
				# outside, never a ledge snagging the hall/stairs.
				[Vector3(-8.6, 0.12, -108.75), Vector3(10.8, 0.85, 1.7)],
				[Vector3(8.6, 0.12, -108.75), Vector3(10.8, 0.85, 1.7)],
				[Vector3(-13.45, 0.12, -119.1), Vector3(1.7, 0.85, 21.8)],
				[Vector3(13.45, 0.12, -119.1), Vector3(1.7, 0.85, 21.8)],
				[Vector3(0, 0.12, -129.45), Vector3(28.6, 0.85, 1.7)]]:
			_box(fortress, "FortressSkirting", skirt[0], skirt[1],
				_mat("castle_stone", Vector3(8, 1, 1), Color(0.5, 0.48, 0.56)),
				true)
		_banner(fortress, Vector3(-8, 8.6, -86.7), 0.0, true, 1.5)
		_banner(fortress, Vector3(8, 8.6, -86.7), 0.0, true, 1.5)
		# Above the new keep doorway arch (was on the old Keep face).
		_banner(fortress, Vector3(0, 14.4, -107.95), 0.0, true, 1.7)
		for side in [-1.0, 1.0]:
			var pos := Vector3(side * 5.6, 0, -85.5)
			_cyl(fortress, "DarkBrazier", pos + Vector3(0, 0.8, 0), 0.55, 1.6,
				_flat(Color(0.16, 0.14, 0.22)), 0.35, Vector3.ZERO, 10, true)
			_flame(fortress, pos + Vector3(0, 2.0, 0), 1.25,
				Color(0.62, 0.3, 1.0))
			_torch_light(fortress, pos + Vector3(0, 2.5, 0),
				Color(0.65, 0.4, 1.0), 1.4, 12.0)
			_box(fortress, "FortressWindow", Vector3(side * 13, 5.6, -86.8),
				Vector3(0.8, 1.7, 0.15),
				_flat(Color(0.75, 0.4, 1.0), 1.6), false, Vector3.ZERO, false)
		for i in 5:
			var pos := Vector3(-18 + i * 9, 0, -82.5 - (i % 2) * 2.0)
			_cyl(fortress, "DeadTrunk", pos + Vector3(0, 1.7, 0), 0.24, 3.4,
				_flat(Color(0.16, 0.13, 0.16)), 0.1,
				Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12)), 7)
			for branch in 3:
				var b := _cyl(fortress, "DeadBranch",
					pos + Vector3(0, 3.1 + branch * 0.4, 0), 0.07, 1.7,
					_flat(Color(0.16, 0.13, 0.16)), 0.02, Vector3.ZERO, 6)
				b.rotation.z = deg_to_rad(48 + branch * 26) * (1 if branch % 2 == 0 else -1)
	# Campfire log seats.
	for campfire in main.get_tree().get_nodes_in_group("campfires"):
		for i in 3:
			var angle := TAU * float(i) / 3.0 + 0.5
			var log_seat := _cyl(campfire, "LogSeat",
				Vector3(cos(angle) * 1.9, 0.32, sin(angle) * 1.9), 0.3, 1.9,
				_mat("bark", Vector3(2, 1, 1)), -1.0, Vector3.ZERO, 10, true)
			log_seat.rotation = Vector3(deg_to_rad(90), 0, -angle)
			var seat_body := log_seat.get_meta("collision_body") as Node3D
			if seat_body != null:
				seat_body.rotation = log_seat.rotation


func _round_tree(parent: Node, pos: Vector3, scale_factor: float) -> void:
	# Dark medieval oak/pine (FIXPASS 6): dark bark trunk +
	# branches, layered dark-green CONE foliage clusters.
	# The old glossy sphere canopies read as pink/purple balloons.
	var tree := Node3D.new()
	tree.name = "DarkOakTree"
	tree.position = pos
	# Deterministic variety from position (no RNG sequence shift).
	var variant := int(absf(pos.x * 3.1 + pos.z * 7.7)) % 2
	tree.rotation.y = fmod(absf(pos.x + pos.z) * 0.37, TAU)
	parent.add_child(tree)
	var bark := _mat("bark", Vector3(2, 3, 1), Color(0.42, 0.34, 0.28))
	var foliage := _mat("pine", Vector3(4, 4, 1), Color(0.36, 0.52, 0.40))
	var foliage_dark := _mat("pine", Vector3(4, 4, 1),
		Color(0.27, 0.42, 0.33))
	_cyl(tree, "Trunk", Vector3(0, 1.5 * scale_factor, 0),
		0.34 * scale_factor, 3.0 * scale_factor, bark,
		0.20 * scale_factor, Vector3.ZERO, 9, true)
	if variant == 0:
		# Pine: three stacked needle cones.
		_cyl(tree, "Canopy", Vector3(0, 3.6 * scale_factor, 0),
			1.95 * scale_factor, 3.4 * scale_factor, foliage_dark,
			0.25 * scale_factor, Vector3.ZERO, 10)
		_cyl(tree, "CanopyMid", Vector3(0, 5.3 * scale_factor, 0),
			1.45 * scale_factor, 2.9 * scale_factor, foliage,
			0.16 * scale_factor, Vector3.ZERO, 10)
		_cyl(tree, "CanopyTop", Vector3(0, 6.9 * scale_factor, 0),
			0.92 * scale_factor, 2.4 * scale_factor, foliage_dark,
			0.05, Vector3.ZERO, 9)
	else:
		# Oak: gnarled branches + flattened cone clusters.
		for i in 3:
			var a := TAU * float(i) / 3.0 + 0.6
			var branch := _cyl(tree, "Branch",
				Vector3(cos(a) * 0.85 * scale_factor,
					3.3 * scale_factor, sin(a) * 0.85 * scale_factor),
				0.16 * scale_factor, 2.2 * scale_factor, bark,
				0.06 * scale_factor, Vector3.ZERO, 7)
			branch.rotation = Vector3(sin(a) * 0.75, 0, -cos(a) * 0.75)
		_cyl(tree, "Canopy", Vector3(0, 4.9 * scale_factor, 0),
			2.15 * scale_factor, 2.5 * scale_factor, foliage_dark,
			0.85 * scale_factor, Vector3.ZERO, 10)
		_cyl(tree, "CanopySide",
			Vector3(1.35 * scale_factor, 4.1 * scale_factor, 0.4),
			1.35 * scale_factor, 1.9 * scale_factor, foliage,
			0.55 * scale_factor, Vector3.ZERO, 9)
		_cyl(tree, "CanopySide",
			Vector3(-1.3 * scale_factor, 4.25 * scale_factor, -0.4),
			1.25 * scale_factor, 1.8 * scale_factor, foliage_dark,
			0.5 * scale_factor, Vector3.ZERO, 9)
		_cyl(tree, "CanopyTop", Vector3(0, 6.1 * scale_factor, 0),
			1.3 * scale_factor, 1.9 * scale_factor, foliage,
			0.35 * scale_factor, Vector3.ZERO, 9)


# ------------------------------------------------------------------
# Mission props: board, checkpoint ring, star shards
# ------------------------------------------------------------------

func _build_mission_props(main: Node3D) -> void:
	var props := Node3D.new()
	props.name = "MissionProps"
	main.add_child(props)
	# Mission board near spawn, facing the player.
	var board := StaticBody3D.new()
	board.name = "MissionBoard"
	board.position = Vector3(5.2, 0, 143.5)
	board.rotation.y = deg_to_rad(195)
	board.set_script(load("res://scripts/world/mission_board.gd"))
	props.add_child(board)
	for side in [-1.0, 1.0]:
		_cyl(board, "BoardPost", Vector3(side * 1.05, 1.0, 0), 0.1, 2.0,
			_mat("wood_planks"), -1.0, Vector3.ZERO, 8, true)
	_box(board, "BoardPanel", Vector3(0, 1.85, 0), Vector3(2.7, 1.8, 0.14),
		_mat("wood_planks", Vector3(2, 1, 1)), true)
	_box(board, "BoardRoof", Vector3(0, 2.95, 0), Vector3(3.1, 0.14, 0.85),
		_mat("shingles", Vector3(4, 1, 1)), false, Vector3(deg_to_rad(10), 0, 0))
	for i in 6:
		var px := -0.85 + (i % 3) * 0.85
		var py := 2.25 - (i / 3) * 0.85
		_box(board, "Parchment", Vector3(px, py, -0.1), Vector3(0.68, 0.72, 0.03),
			_flat(Color(0.95, 0.89, 0.72)), false,
			Vector3(0, 0, deg_to_rad(-4 + i * 2)), false)
		_sphere(board, "Pin", Vector3(px, py + 0.32, -0.13), 0.045,
			_flat(Color(0.85, 0.15, 0.2)), Vector3.ONE, false)
		for line in 3:
			_box(board, "ParchmentLine",
				Vector3(px, py + 0.14 - line * 0.16, -0.12),
				Vector3(0.5, 0.045, 0.01), _flat(Color(0.4, 0.32, 0.22)),
				false, Vector3.ZERO, false)
	_label(board, "Missions", Vector3(0, 3.45, 0), Color(1, 0.9, 0.6), 0.009)

	# Golden checkpoint ring on the meadow road (ride mission).
	var ring_area := Area3D.new()
	ring_area.name = "CheckpointRing"
	ring_area.position = Vector3(0, 2.5, -52)
	ring_area.set_script(load("res://scripts/world/checkpoint_ring.gd"))
	props.add_child(ring_area)
	var ring_shape := CollisionShape3D.new()
	var ring_box := BoxShape3D.new()
	ring_box.size = Vector3(5.4, 5.4, 1.6)
	ring_shape.shape = ring_box
	ring_area.add_child(ring_shape)
	_ring = MeshInstance3D.new()
	_ring.name = "RingMesh"
	var torus := TorusMesh.new()
	torus.inner_radius = 2.15
	torus.outer_radius = 2.45
	torus.rings = 28
	torus.ring_segments = 10
	torus.material = _flat(Color(1.0, 0.78, 0.25), 1.5)
	_ring.mesh = torus
	_ring.rotation.x = deg_to_rad(90)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_area.add_child(_ring)
	for side in [-1.0, 1.0]:
		_cyl(props, "RingPost", Vector3(side * 2.5, 1.1, -52), 0.11, 2.2,
			_mat("wood_planks"), -1.0, Vector3.ZERO, 8, true)
		_flag(props, Vector3(side * 2.5, 2.1, -52), Color(0.16, 0.55, 0.35))

	# Star shards (collect mission). Only collectible while the
	# mission is active, so exploring early never breaks it.
	var shard_positions := [Vector3(-38, 1.8, 118), Vector3(14, 2.2, 104),
		Vector3(34, 2.0, 66), Vector3(-34, 1.7, 9.5), Vector3(0, 2.0, -83)]
	for i in shard_positions.size():
		var shard := Area3D.new()
		shard.name = "StarShard%d" % (i + 1)
		shard.position = shard_positions[i]
		shard.set_meta("base_y", shard_positions[i].y)
		shard.set_script(load("res://scripts/world/star_shard.gd"))
		props.add_child(shard)
		shard.set("shard_id", "shard_%d" % (i + 1))
		var shard_shape := CollisionShape3D.new()
		var sphere_shape := SphereShape3D.new()
		sphere_shape.radius = 1.7
		shard_shape.shape = sphere_shape
		shard.add_child(shard_shape)
		var crystal_mat := _flat(Color(0.45, 0.9, 1.0), 1.9)
		_cyl(shard, "CrystalTop", Vector3(0, 0.32, 0), 0.3, 0.72, crystal_mat,
			0.02, Vector3.ZERO, 6, false, false)
		_cyl(shard, "CrystalBottom", Vector3(0, -0.32, 0), 0.02, 0.72,
			crystal_mat, 0.3, Vector3.ZERO, 6, false, false)
		_sphere(shard, "CrystalCore", Vector3.ZERO, 0.17,
			_flat(Color(1.0, 0.9, 0.45), 2.2), Vector3.ONE, false)
		_shards.append(shard)
	refresh_shards()


## Hide shards already collected (after load / on build).
func refresh_shards() -> void:
	for i in _shards.size():
		var shard: Node3D = _shards[i]
		if is_instance_valid(shard):
			shard.visible = not GameState.get_flag("shard_%d" % (i + 1))


# ------------------------------------------------------------------
# Character + view-model upgrades
# ------------------------------------------------------------------

func _upgrade_characters(main: Node3D) -> void:
	for npc_node in [main.get_node_or_null("ElderRowan"),
			main.get_node_or_null("VillagerMira")]:
		if npc_node != null:
			var name_label := npc_node.get_node_or_null("NameLabel") as Label3D
			if name_label != null:
				name_label.text = String(npc_node.get("npc_name"))
				NameplateScript.style(name_label)
				name_label.position.y = 2.42
	var elder := main.get_node_or_null("ElderRowan")
	if elder != null:
		elder.set("lines", [
			"Ah, {name}! The kingdom has waited for a knight like you.",
			"Princess Elia is held in the dark fortress, far north beyond the capital. Follow the road through Willowmere, {name}.",
			"Gear up at Borin's forge and Sella's stall first. Or take your time — Chill Mode is always there."] as Array[String])
		CharacterVisuals.strip_old_visuals(elder)
		CharacterVisuals.build_villager(elder, {
			"tunic": Color(0.32, 0.42, 0.62), "hair": Color(0.88, 0.88, 0.9),
			"robe": true, "beard": true, "staff": true})
	# Scene NPCs share the +0.05 capsule-bottom offset (feet sunk
	# 5 cm at rest); drop their shapes so origin == surface.
	for scene_npc in [main.get_node_or_null("ElderRowan"),
			main.get_node_or_null("VillagerMira")]:
		if scene_npc != null:
			var npc_shape := scene_npc.get_node_or_null(
				"CollisionShape3D") as CollisionShape3D
			if npc_shape != null:
				npc_shape.position.y = 0.90
			(scene_npc as Node3D).position.y = 0.02
	# Player capsule has the same offset; feet/camera sit 5 cm
	# low and the TPP model reads knee-sunk on plaza visuals.
	var player_node := get_tree().get_first_node_in_group("player")
	if player_node != null:
		var player_shape := player_node.get_node_or_null(
			"CollisionShape3D") as CollisionShape3D
		if player_shape != null:
			player_shape.position.y = 0.90
	var mira := main.get_node_or_null("VillagerMira")
	if mira != null:
		# Mira spawned at (-8,141) inside the parked wagon at
		# (-8.5,141.5) and depenetrated up onto its crates.
		# Start her on the open street west of the plaza instead.
		mira.position = Vector3(-6.5, 0.02, 145.0)
		mira.set("lines", [
			"Fresh bread, {name}! Still warm from the oven.",
			"If you are heading to the fortress, take a loaf for the road. And mind the goblins, dear."] as Array[String])
		CharacterVisuals.strip_old_visuals(mira)
		var mira_outfit := CharacterVisuals.villager_outfit("Mira the Baker")
		mira_outfit.merge({"tunic": Color(0.72, 0.42, 0.3),
			"apron": true, "basket": true, "hair_long": true}, true)
		CharacterVisuals.build_villager(mira, mira_outfit)
	for enemy in get_tree().get_nodes_in_group("enemies"):
		var enemy_shape := enemy.get_node_or_null(
			"CollisionShape3D") as CollisionShape3D
		if enemy_shape != null and absf(enemy_shape.position.y - 0.95) < 0.01:
			enemy_shape.position.y = 0.90
		CharacterVisuals.strip_old_visuals(enemy)
		var enemy_type := String(enemy.get("enemy_type"))
		if enemy_type == "":
			enemy_type = String(enemy.get_meta("enemy_type", "goblin"))
			enemy.set("enemy_type", enemy_type)
		CharacterVisuals.build_enemy_type(enemy, enemy_type)
		var enemy_label := enemy.get_node_or_null("NameLabel") as Label3D
		if enemy_label != null:
			enemy_label.text = String(enemy.get("display_name"))
			NameplateScript.style(enemy_label,
				NameplateScript.ENEMY_COLOR)
			enemy_label.position.y = 3.78 if enemy_type in \
				["spore_brute", "cursed_tree"] else 2.62
	# Magic shop in Emberford (scrolls, mana/power potions).
	var mage := _make_npc(main, "MageLyra", Vector3(-12.5, 0.2, 153),
		deg_to_rad(-70), "Lyra the Mage",
		["Mana, scrolls and starlight, {name}. Healing Glow and Fire Blade, bottled as parchment.",
			"The Demon Moon makes monsters bold at night — but Emberford's walls keep you safe."],
		"alchemist")
	mage.set("shop_type", "magic")
	var fortress := main.get_node_or_null("DarkFortress")
	if fortress != null:
		var princess := fortress.get_node_or_null("Princess")
		if princess != null:
			princess.set("lines", [
				"{name}! You came for me — I knew the kingdom would send someone brave.",
				"The Demon King keeps his throne just beyond. Please, be careful, {name}."] as Array[String])
			princess.rotation.y = PI
			CharacterVisuals.strip_old_visuals(princess)
			CharacterVisuals.build_princess(princess)
			var princess_label := princess.get_node_or_null(
				"NameLabel") as Label3D
			if princess_label != null:
				NameplateScript.style(princess_label,
					Color(0.97, 0.86, 0.88))
				princess_label.position.y = 2.42
		var boss := fortress.get_node_or_null("DemonKing")
		if boss != null:
			boss.rotation.y = PI
			CharacterVisuals.strip_old_visuals(boss)
			CharacterVisuals.build_demon_king(boss)
			var boss_label := boss.get_node_or_null("NameLabel") as Label3D
			if boss_label != null:
				# Set-piece: no distance updater, PerfManager culls
				# it when far; still much smaller than before.
				NameplateScript.style(boss_label,
					Color(0.98, 0.62, 0.55), 1.5, false)
				boss_label.position.y = 4.6
	# Horse: replace the boxy blockout with the ONE clean
	# animated Horse.fbx (v0.4.1, no procedural duplicate).
	var horse := get_tree().get_first_node_in_group("horse")
	if horse != null:
		var old_body := horse.get_node_or_null("Body")
		if old_body != null:
			horse.remove_child(old_body)
			old_body.queue_free()
		var new_body := HorseModel.build(horse, 1.95, true)
		horse.set("body_mesh", new_body)
		var horse_label := horse.get_node_or_null("NameLabel") as Label3D
		if horse_label != null:
			horse_label.visible = false

func _upgrade_player_viewmodel(main: Node3D) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var combat := player.get_node_or_null("XROrigin3D/XRCamera3D/Combat")
	if combat == null:
		return
	var sword_pivot := combat.get_node_or_null("SwordPivot")
	if sword_pivot != null:
		var old_sword := sword_pivot.get_node_or_null("Sword")
		if old_sword != null:
			sword_pivot.remove_child(old_sword)
			old_sword.queue_free()
		var sword := CharacterVisuals.build_sword_tier(
			sword_pivot, Vector3.ZERO, Vector3.ZERO,
			ProgressManager.weapon_tier)
		# v0.3.1 view-model sizing: sword/hand/shield scaled and
		# placed like a proper FPS (see combat.gd rest poses) —
		# the old 1.05 sword + close blue sleeve filled the screen.
		sword.scale = Vector3.ONE * 1.0 # full longsword in hand
		var sword_hand := CharacterVisuals.build_hand(sword_pivot, 1.0)
		sword_hand.scale = Vector3.ONE * 0.75
	var shield_pivot := combat.get_node_or_null("ShieldPivot")
	if shield_pivot != null:
		var old_shield := shield_pivot.get_node_or_null("Shield")
		if old_shield != null:
			shield_pivot.remove_child(old_shield)
			old_shield.queue_free()
		var shield := CharacterVisuals.build_shield(
			shield_pivot, Vector3.ZERO, Vector3.ZERO)
		shield.scale = Vector3.ONE * 0.78 # heater shield, low-left partial
		# Board built facing -Z (for TPP arms); flip it in the
		# view-model so the emblem face reads in FPP, hand behind.
		shield.rotation.y = PI
		var hand := CharacterVisuals.build_hand(shield_pivot, -1.0)
		hand.scale = Vector3.ONE * 0.7
		hand.position = Vector3(0.03, -0.05, -0.08)
