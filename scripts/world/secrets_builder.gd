extends Node3D
## SecretsBuilder — SECRET/BONUS world features (v0.3.1).
##
## Built at runtime from one hook node in main.gd; creates the
## DiscoveryManager (state/save/menu) and Weather as children.
## Nothing here edits the existing builders: the waterfall cave
## hides behind the existing waterfall cliff (43,-52), beacons /
## waystones / viewpoints sit clear of settlements and roads, and
## the gorge + stone bridge + outpost are a new scenic route south
## of Emberford (z 176..224) that touches no quest geometry.
## Dark Citadel spires are silhouette dressing behind the existing
## fortress (z -114..-122).
##
## Performance: shared PixelMaterials, shadows off for decor,
## visibility ranges on everything small, 5 beacon lights +
## 2 cave lights (quality-tiered), waystone lights tier 2,
## culled particles only. Interactables are plain StaticBody3D
## with interact()/get_interact_prompt() for the existing raycast.

const DiscoveryManagerScript := preload(
	"res://scripts/systems/discovery_manager.gd")
const WeatherScript := preload("res://scripts/world/weather.gd")

var manager: Node  # DiscoveryManager
var weather: Node3D

var _rng := RandomNumberGenerator.new()
var _chest_lid: MeshInstance3D


## USE target with a callback; prompt can be dynamic.
class SecretInteractable:
	extends StaticBody3D
	var prompt: String = "Interact"
	var prompt_callable: Callable
	var callback: Callable

	func get_interact_prompt() -> String:
		if prompt_callable.is_valid():
			return String(prompt_callable.call())
		return prompt

	func interact(player: Node3D) -> void:
		if callback.is_valid():
			callback.call(player)


func _ready() -> void:
	_rng.seed = 20261221
	manager = Node.new()
	manager.name = "DiscoveryManager"
	manager.set_script(DiscoveryManagerScript)
	add_child(manager)
	weather = Node3D.new()
	weather.name = "Weather"
	weather.set_script(WeatherScript)
	add_child(weather)
	_build_waterfall_cave()
	_build_beacons()
	_build_waystones()
	_build_viewpoints()
	_build_gorge()
	_build_citadel_spires()
	manager.refresh_beacon_visuals()
	if manager.is_cave_looted():
		_open_chest_visual()


# ------------------------------------------------------------------
# Geometry helpers (shared materials, perf ranges, no decor shadows)
# ------------------------------------------------------------------

func _mat(tex: String, uv: Vector3 = Vector3.ONE,
		tint: Color = Color.WHITE, emission: float = 0.0) -> Material:
	return PixelMaterials.named(tex, uv, tint, emission)


func _flat(color: Color, emission: float = 0.0) -> Material:
	return PixelMaterials.flat(color, emission)


func _perf(mi: MeshInstance3D, max_dim: float, shadow: bool) -> void:
	# No real-time shadow casters from secrets decor, ever.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if max_dim < 1.6:
		mi.visibility_range_end = 42.0
		mi.visibility_range_end_margin = 6.0
	elif max_dim < 5.0:
		mi.visibility_range_end = 70.0
		mi.visibility_range_end_margin = 9.0
	elif max_dim < 12.0:
		mi.visibility_range_end = 90.0
		mi.visibility_range_end_margin = 10.0


func _box(parent: Node, node_name: String, pos: Vector3, size: Vector3,
		material: Material, solid: bool = false,
		rot: Vector3 = Vector3.ZERO,
		shadow: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	_perf(mi, maxf(size.x, maxf(size.y, size.z)), shadow)
	parent.add_child(mi)
	if solid:
		_add_collision(parent, pos, size, rot)
	return mi


func _cyl(parent: Node, node_name: String, pos: Vector3, radius: float,
		height: float, material: Material, top_radius: float = -1.0,
		rot: Vector3 = Vector3.ZERO, segments: int = 12,
		solid: bool = false, shadow: bool = false) -> MeshInstance3D:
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
	_perf(mi, maxf(height, radius * 2.0), shadow)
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


func _sphere(parent: Node, node_name: String, pos: Vector3,
		radius: float, material: Material,
		scale_vec: Vector3 = Vector3.ONE) -> MeshInstance3D:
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
	_perf(mi, radius * 2.0 * maxf(scale_vec.x,
		maxf(scale_vec.y, scale_vec.z)), false)
	parent.add_child(mi)
	return mi


func _add_collision(parent: Node, pos: Vector3, size: Vector3,
		rot: Vector3 = Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Collision"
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


func _label(parent: Node, text: String, pos: Vector3, color: Color,
		pixel_size: float = 0.006) -> Label3D:
	var label := Label3D.new()
	label.name = "Label"
	label.text = text
	label.position = pos
	label.font_size = 52
	label.pixel_size = pixel_size
	label.modulate = Color(color.r, color.g, color.b, 0.94)
	label.outline_size = 8
	label.outline_modulate = Color(0.04, 0.03, 0.02, 0.8)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.visibility_range_end = 55.0
	label.visibility_range_end_margin = 8.0
	parent.add_child(label)
	return label


func _light(parent: Node, node_name: String, pos: Vector3, color: Color,
		energy: float, range_m: float, tier: int = 1) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = node_name
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = range_m
	light.shadow_enabled = false
	light.add_to_group("quality_lights")
	light.set_meta("tier", tier)
	parent.add_child(light)
	return light


## Additive billboard glow quad (beacon flames, waystone runes).
func _glow_quad(parent: Node, node_name: String, pos: Vector3,
		size: float, color: Color, alpha: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var material := StandardMaterial3D.new()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(color.r, color.g, color.b, alpha))
	gradient.set_color(1, Color(color.r, color.g, color.b, 0.0))
	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.fill = GradientTexture2D.FILL_RADIAL
	gradient_texture.fill_from = Vector2(0.5, 0.5)
	gradient_texture.fill_to = Vector2(1.0, 0.5)
	gradient_texture.width = 128
	gradient_texture.height = 128
	material.albedo_texture = gradient_texture
	material.albedo_color = Color.WHITE
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.no_depth_test = false
	quad.material = material
	mi.mesh = quad
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _interactable(parent: Node, node_name: String, pos: Vector3,
		size: Vector3, prompt: String, callback: Callable,
		prompt_callable: Callable = Callable()) -> StaticBody3D:
	var body := SecretInteractable.new()
	body.name = node_name
	body.position = pos
	body.prompt = prompt
	body.callback = callback
	body.prompt_callable = prompt_callable
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)
	return body


## Fade-teleport through RestController when present (it owns the
## fade rect); direct move as fallback. Horse only follows for
## waystone travel, never into the cave.
func _teleport(player: Node3D, destination: Vector3, yaw: float) -> void:
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest != null and rest.has_method("fade_teleport"):
		rest.fade_teleport(player, destination, yaw)
	else:
		player.global_position = destination
		player.rotation.y = yaw
		player.velocity = Vector3.ZERO


func _flame_cones(parent: Node, pos: Vector3, scale_factor: float) -> void:
	_cyl(parent, "FlameOuter", pos, 0.55 * scale_factor,
		1.9 * scale_factor, _flat(Color(1.0, 0.5, 0.14), 3.2),
		0.03, Vector3.ZERO, 8)
	_cyl(parent, "FlameInner", pos + Vector3(0, -0.15, 0),
		0.32 * scale_factor, 1.3 * scale_factor,
		_flat(Color(1.0, 0.82, 0.38), 3.8), 0.02, Vector3.ZERO, 8)


# ------------------------------------------------------------------
# 1. Hidden Waterfall Cave (behind the falls at 38.4,-50; room
#    enclosed at 54,-52 east of the cliff; shortcut exit mouth
#    near the dungeon road at 20,-72)
# ------------------------------------------------------------------

func _build_waterfall_cave() -> void:
	var cave := Node3D.new()
	cave.name = "WaterfallCave"
	add_child(cave)
	var rock := _mat("rock", Vector3(4, 4, 1), Color(0.62, 0.64, 0.72))
	var dark_stone := _mat("stone_brick", Vector3(6, 3, 1),
		Color(0.42, 0.44, 0.55))
	# Entrance dressing: dark mouth peeking at the south edge of
	# the falls + stepping stones across the pond + crystal glint.
	_box(cave, "CaveMouth", Vector3(38.1, 1.7, -46.4),
		Vector3(0.4, 3.4, 2.6), _flat(Color(0.015, 0.015, 0.04)))
	_box(cave, "MouthArchL", Vector3(37.9, 2.2, -47.9),
		Vector3(0.8, 4.4, 0.9), rock, false, Vector3(0, 0, 0.16))
	_box(cave, "MouthArchR", Vector3(37.9, 2.2, -44.9),
		Vector3(0.8, 4.4, 0.9), rock, false, Vector3(0, 0, -0.16))
	_box(cave, "MouthLintel", Vector3(37.9, 4.3, -46.4),
		Vector3(0.9, 0.9, 4.2), rock, false, Vector3(0.06, 0, 0))
	for i in 4:
		_cyl(cave, "SteppingStone",
			Vector3(33.5 + i * 1.25, 0.22, -45.2 + (i % 2) * 0.7),
			0.55, 0.45, rock, -1.0, Vector3.ZERO, 9, true)
	_sphere(cave, "GlintCrystal", Vector3(37.7, 0.7, -44.6), 0.28,
		_flat(Color(0.55, 0.85, 1.0), 2.2), Vector3(0.6, 1.7, 0.6))
	_interactable(cave, "CaveEntrance", Vector3(37.8, 1.4, -46.4),
		Vector3(1.2, 3.0, 2.8), "Slip behind the waterfall",
		func(player: Node3D) -> void:
			manager.mark_cave_found()
			AudioManager.play_sfx("door_creak", -8.0)
			_teleport(player, Vector3(48.6, 1.2, -52), -PI / 2.0))
	# Enclosed chamber: floor/walls/ceiling, all solid.
	var room := Node3D.new()
	room.name = "CaveRoom"
	cave.add_child(room)
	_box(room, "CaveFloor", Vector3(54, -0.12, -52),
		Vector3(17, 0.5, 15), dark_stone, true)
	_box(room, "CaveCeiling", Vector3(54, 6.2, -52),
		Vector3(17, 0.8, 15), dark_stone, true)
	_box(room, "CaveWallWest", Vector3(46.2, 3, -52),
		Vector3(1.2, 6.4, 15), dark_stone, true)
	_box(room, "CaveWallEast", Vector3(61.8, 3, -52),
		Vector3(1.2, 6.4, 15), dark_stone, true)
	_box(room, "CaveWallNorth", Vector3(54, 3, -59.2),
		Vector3(17, 6.4, 1.2), dark_stone, true)
	_box(room, "CaveWallSouth", Vector3(54, 3, -44.8),
		Vector3(17, 6.4, 1.2), dark_stone, true)
	# Rock pillars + stalactites/stalagmites.
	for pillar_pos in [Vector3(50, 0, -57), Vector3(58, 0, -57),
			Vector3(50, 0, -47), Vector3(58, 0, -47)]:
		_cyl(room, "CavePillar", pillar_pos + Vector3(0, 3, 0),
			0.85, 6.0, rock, 0.6, Vector3.ZERO, 9, true)
	for i in 9:
		var sx := 48.5 + _rng.randf() * 11.0
		var sz := -58.0 + _rng.randf() * 12.0
		_cyl(room, "Stalactite", Vector3(sx, 5.2, sz), 0.05,
			_rng.randf_range(1.2, 2.2), rock, 0.42, Vector3.ZERO, 7)
		_cyl(room, "Stalagmite",
			Vector3(sx + 0.8, 0.6, sz + 0.6), 0.45,
			_rng.randf_range(0.9, 1.6), rock, 0.05, Vector3.ZERO, 7,
			true)
	# Glowing crystal clusters (emissive only, one shared light).
	var crystal_colors := [Color(0.55, 0.85, 1.0),
		Color(0.72, 0.45, 1.0), Color(0.4, 1.0, 0.85)]
	for cluster in [Vector3(48, 0, -58.2), Vector3(60, 0, -45.8),
			Vector3(60.2, 0, -58), Vector3(47.8, 0, -45.9),
			Vector3(55.6, 0, -56.8), Vector3(55.6, 0, -47.2)]:
		for i in 4:
			var offset := Vector3(_rng.randf_range(-0.7, 0.7),
				0.55, _rng.randf_range(-0.7, 0.7))
			_sphere(room, "CaveCrystal", cluster + offset,
				_rng.randf_range(0.22, 0.4),
				_flat(crystal_colors[i % 3], 2.0),
				Vector3(0.55, 1.8, 0.55))
	_light(room, "CaveCrystalLight", Vector3(54, 3.4, -52),
		Color(0.55, 0.8, 1.0), 1.5, 17.0, 1)
	# Treasure: chest on a dais, gold piles, blueprint pedestal.
	_cyl(room, "TreasureDais", Vector3(58.5, 0.3, -52), 3.4, 0.6,
		_mat("castle_stone", Vector3(5, 1, 1)), 3.0, Vector3.ZERO,
		16, true)
	var chest := Node3D.new()
	chest.name = "CaveChest"
	chest.position = Vector3(59.2, 0.6, -52)
	chest.rotation.y = PI / 2.0  # lid faces the room (west)
	room.add_child(chest)
	var chest_wood := _mat("wood_planks", Vector3(2, 1, 1),
		Color(0.85, 0.7, 0.55))
	_box(chest, "ChestBase", Vector3(0, 0.45, 0),
		Vector3(1.7, 0.9, 1.1), chest_wood, true)
	_chest_lid = _box(chest, "ChestLid", Vector3(0, 1.05, 0),
		Vector3(1.78, 0.34, 1.16), chest_wood)
	_box(chest, "ChestBand", Vector3(0, 0.75, -0.57),
		Vector3(0.3, 1.15, 0.06), _mat("gold"))
	_box(chest, "ChestLock", Vector3(0, 0.95, -0.62),
		Vector3(0.34, 0.4, 0.08), _flat(Color(1.0, 0.8, 0.25), 0.8))
	_light(room, "ChestGlow", Vector3(58.2, 2.0, -52),
		Color(1.0, 0.75, 0.4), 1.1, 9.0, 1)
	for pile_pos in [Vector3(56.8, 0.75, -49.6),
			Vector3(56.8, 0.75, -54.4), Vector3(60.4, 0.7, -49.8)]:
		_sphere(room, "GoldPile", pile_pos, 0.75,
			_flat(Color(1.0, 0.78, 0.22), 0.55), Vector3(1, 0.62, 1))
	# Blueprint scroll on a pedestal beside the chest (visual;
	# the chest grants everything in one loot action).
	_cyl(room, "BlueprintPedestal", Vector3(58.6, 0.95, -55.6),
		0.42, 0.75, dark_stone, 0.34, Vector3.ZERO, 10, true)
	_cyl(room, "BlueprintScroll", Vector3(58.6, 1.5, -55.6), 0.16,
		0.95, _flat(Color(0.92, 0.85, 0.66), 0.35), -1.0,
		Vector3(PI / 2.0, 0, 0.5), 9)
	_label(room, "Dwarf Blacksmith Blueprint", Vector3(58.6, 2.4, -55.6),
		Color(1, 0.9, 0.65), 0.005)
	_interactable(room, "CaveChestInteract", Vector3(58.4, 1.4, -52),
		Vector3(2.2, 2.2, 2.2), "Open the treasure chest",
		func(_player: Node3D) -> void:
			if manager.loot_cave():
				_open_chest_visual()
			else:
				manager.toast("The chest is empty — its treasure is yours already."),
		func() -> String:
			return "Treasure chest (empty)" if manager.is_cave_looted() \
				else "Open the treasure chest")
	# Exit back to the falls (west wall) + shortcut tunnel (east
	# wall) to the dungeon road. Dark door slabs + arch dressing.
	_box(room, "CaveExitDoor", Vector3(46.9, 1.8, -52),
		Vector3(0.35, 3.6, 2.4), _flat(Color(0.02, 0.02, 0.05)))
	_label(room, "← Waterfall", Vector3(47.6, 4.1, -52),
		Color(0.8, 0.9, 1), 0.005)
	_interactable(room, "CaveExit", Vector3(47.4, 1.6, -52),
		Vector3(1.4, 3.2, 2.6), "Leave through the waterfall",
		func(player: Node3D) -> void:
			_teleport(player, Vector3(35.8, 1.2, -46.4), PI / 2.0))
	_box(room, "ShortcutDoor", Vector3(61.1, 1.8, -48.5),
		Vector3(0.35, 3.6, 2.4), _flat(Color(0.02, 0.02, 0.05)))
	_label(room, "Shortcut → Dungeon Road", Vector3(60.2, 4.1, -48.5),
		Color(1, 0.85, 0.6), 0.005)
	_interactable(room, "ShortcutTunnel", Vector3(60.6, 1.6, -48.5),
		Vector3(1.4, 3.2, 2.6), "Take the shortcut tunnel",
		func(player: Node3D) -> void:
			AudioManager.play_sfx("door_creak", -8.0)
			_teleport(player, Vector3(20, 1.2, -70.5), 0.0))
	# Shortcut mouth exterior near the dungeon road (20,-72).
	var mouth := Node3D.new()
	mouth.name = "ShortcutMouth"
	mouth.position = Vector3(20, 0, -73.5)
	cave.add_child(mouth)
	_sphere(mouth, "MouthRock", Vector3(0, 2.4, -1.2), 3.6, rock,
		Vector3(1.25, 0.95, 0.8))
	_add_collision(mouth, Vector3(0, 2.4, -1.6), Vector3(7.5, 5.5, 4.5))
	_box(mouth, "MouthDark", Vector3(0, 1.6, 0.9),
		Vector3(2.2, 3.2, 0.4), _flat(Color(0.015, 0.015, 0.04)))
	_sphere(mouth, "MouthCrystal", Vector3(1.7, 0.6, 1.2), 0.24,
		_flat(Color(0.55, 0.85, 1.0), 2.0), Vector3(0.6, 1.7, 0.6))
	_interactable(mouth, "ShortcutReturn", Vector3(0, 1.5, 1.2),
		Vector3(2.4, 3.0, 1.2), "Enter the hidden tunnel",
		func(player: Node3D) -> void:
			manager.mark_cave_found()
			_teleport(player, Vector3(59.4, 1.2, -48.5), PI / 2.0))


func _open_chest_visual() -> void:
	if _chest_lid != null and is_instance_valid(_chest_lid):
		_chest_lid.rotation.x = -1.85
		_chest_lid.position = Vector3(0, 1.25, 0.62)


# ------------------------------------------------------------------
# 2. Cliffside Beacon Towers (5; ignite on main-mission complete,
#    or USE at the base once that mission is done)
# ------------------------------------------------------------------

## Convex ellipsoid hull (scaled SphereShape3D collides as its
## largest axis in GodotPhysics — an invisible wall).
func _ellipsoid_collision(parent: Node, pos: Vector3,
		radii: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "EllipsoidCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var convex := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for ring in 10:
		var phi := deg_to_rad(-81.0 + ring * 18.0)
		if ring == 9:
			points.append(Vector3(0, radii.y, 0))
			continue
		for seg in 12:
			var a := TAU * float(seg) / 12.0
			points.append(Vector3(cos(a) * cos(phi) * radii.x,
				sin(phi) * radii.y, sin(a) * cos(phi) * radii.z))
	convex.points = points
	shape.shape = convex
	body.add_child(shape)
	body.position = pos
	parent.add_child(body)
	return body


func _build_beacons() -> void:
	var root := Node3D.new()
	root.name = "BeaconTowers"
	add_child(root)
	for beacon_id in DiscoveryManagerScript.BEACONS:
		_build_beacon(root, beacon_id)


func _build_beacon(parent: Node, beacon_id: String) -> void:
	var data: Dictionary = DiscoveryManagerScript.BEACONS[beacon_id]
	var base: Vector3 = data["pos"]  # y = knoll top (3)
	var tower := Node3D.new()
	tower.name = "Beacon_" + beacon_id
	tower.position = Vector3(base.x, 0, base.z)
	tower.add_to_group("secret_beacons")
	tower.set_meta("beacon_id", beacon_id)
	parent.add_child(tower)
	var stone := _mat("castle_stone", Vector3(5, 6, 1),
		Color(0.88, 0.88, 0.92))
	var rock := _mat("rock", Vector3(5, 3, 1), Color(0.7, 0.72, 0.8))
	# Rocky knoll so every beacon stands high over the valley.
	# Ellipsoid hull collider matching the taper (a vertical
	# cylinder shape at the base radius blocked the ramp).
	_cyl(tower, "BeaconKnoll", Vector3(0, 1.5, 0), 6.5, 3.0, rock,
		4.6, Vector3.ZERO, 14, false, true)
	_ellipsoid_collision(tower, Vector3(0, 1.2, 0),
		Vector3(6.3, 1.95, 6.3))
	_cyl(tower, "KnollGrass", Vector3(0, 3.05, 0), 4.7, 0.18,
		_mat("grass", Vector3(6, 6, 1), Color(0.75, 0.82, 0.7)),
		-1.0, Vector3.ZERO, 14, true)
	# Stone steps up the south face of the knoll.
	for i in 3:
		var knoll_top: float = [1.05, 2.1, 3.05][i]
		_box(tower, "KnollStep",
			Vector3(0, knoll_top * 0.5 - 0.05, 6.4 - i * 1.15),
			Vector3(2.6, knoll_top, 1.3), stone)
	# Flush ramp: toe Y=0 at z=9.8, top 3.14 (knoll grass) at
	# z=3.6, 27 degrees. The old 38-degree ramp ended at y=2.87,
	# a 0.27 m lip under the grass top.
	_add_collision(tower, Vector3(0, 1.43, 6.7), Vector3(2.6, 0.25, 6.95),
		Vector3(atan2(3.14, 6.2), 0, 0))
	# Tower body, platform, brazier.
	_cyl(tower, "BeaconPlinth", Vector3(0, 3.25, 0), 2.7, 0.9, stone,
		2.5, Vector3.ZERO, 14, true, true)
	_cyl(tower, "BeaconTower", Vector3(0, 7.5, 0), 2.3, 9.0, stone,
		1.95, Vector3.ZERO, 14, true, true)
	_cyl(tower, "BeaconPlatform", Vector3(0, 12.25, 0), 3.1, 0.55,
		_mat("wood_planks", Vector3(4, 4, 1)), 3.1, Vector3.ZERO, 14,
		true, true)
	for i in 8:
		var angle := TAU * float(i) / 8.0
		_cyl(tower, "PlatformPost",
			Vector3(cos(angle) * 2.95, 13.0, sin(angle) * 2.95),
			0.07, 1.0, _flat(Color(0.3, 0.2, 0.12)), -1.0,
			Vector3.ZERO, 6)
	_cyl(tower, "BrazierBowl", Vector3(0, 13.0, 0), 1.35, 0.85,
		_flat(Color(0.18, 0.17, 0.2)), 1.65, Vector3.ZERO, 12, true)
	for i in 5:
		var angle := TAU * float(i) / 5.0
		_cyl(tower, "BrazierLog",
			Vector3(cos(angle) * 0.55, 13.55, sin(angle) * 0.55),
			0.14, 1.7, _mat("bark", Vector3(1, 2, 1)), -1.0,
			Vector3(PI / 2.4, angle, 0), 7)
	# Door + banner + label at the base.
	_box(tower, "BeaconDoor", Vector3(0, 4.15, 2.28),
		Vector3(1.1, 2.3, 0.16), _mat("door"))
	_box(tower, "BeaconBanner", Vector3(1.35, 9.6, 1.95),
		Vector3(0.95, 2.4, 0.06), _mat("banner"), false,
		Vector3(0, 0.6, 0))
	_label(tower, String(data["name"]), Vector3(0, 15.6, 0),
		Color(1, 0.85, 0.6), 0.007)
	# Flame group (hidden until lit): big cones + embers + light
	# + additive glow readable across the valley at night.
	var flame := Node3D.new()
	flame.name = "FlameGroup"
	flame.position = Vector3(0, 14.6, 0)
	tower.add_child(flame)
	_flame_cones(flame, Vector3.ZERO, 2.5)
	_flame_cones(flame, Vector3(0.7, -0.6, 0.35), 1.5)
	_flame_cones(flame, Vector3(-0.7, -0.6, -0.35), 1.5)
	for cone in flame.get_children():
		(cone as MeshInstance3D).visibility_range_end = 0.0
	var glow := _glow_quad(tower, "GlowQuad", Vector3(0, 14.8, 0),
		13.0, Color(1.0, 0.55, 0.2), 0.34)
	glow.visibility_range_end = 0.0
	var light := _light(tower, "BeaconLight", Vector3(0, 15.2, 0),
		Color(1.0, 0.58, 0.25), 2.4, 58.0, 1)
	light.visible = false
	flame.visible = false
	glow.visible = false
	var embers := GPUParticles3D.new()
	embers.name = "EmberParticles"
	embers.position = Vector3(0, 14.2, 0)
	embers.amount = 16
	embers.lifetime = 2.4
	embers.emitting = false
	embers.visible = false
	embers.visibility_aabb = AABB(Vector3(-8, -4, -8), Vector3(16, 18, 16))
	var ember_material := ParticleProcessMaterial.new()
	ember_material.emission_shape = \
		ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	ember_material.emission_sphere_radius = 1.1
	ember_material.direction = Vector3(0.25, 1, 0.1)
	ember_material.spread = 16.0
	ember_material.initial_velocity_min = 2.2
	ember_material.initial_velocity_max = 4.2
	ember_material.gravity = Vector3(0, 0.6, 0)
	embers.process_material = ember_material
	var ember_quad := QuadMesh.new()
	ember_quad.size = Vector2(0.16, 0.16)
	var ember_quad_material := StandardMaterial3D.new()
	ember_quad_material.albedo_color = Color(1.0, 0.62, 0.2, 0.9)
	ember_quad_material.transparency = \
		BaseMaterial3D.TRANSPARENCY_ALPHA
	ember_quad_material.shading_mode = \
		BaseMaterial3D.SHADING_MODE_UNSHADED
	ember_quad_material.billboard_mode = \
		BaseMaterial3D.BILLBOARD_ENABLED
	ember_quad_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ember_quad.material = ember_quad_material
	embers.draw_pass_1 = ember_quad
	tower.add_child(embers)
	# Manual ignition at the door.
	var captured_id := beacon_id
	_interactable(tower, "BeaconInteract", Vector3(0, 4.2, 2.6),
		Vector3(2.2, 2.6, 1.4), "Beacon",
		func(_player: Node3D) -> void:
			var message: String = manager.try_light_beacon(captured_id)
			if message != "":
				manager.toast(message),
		func() -> String:
			return manager.beacon_prompt(captured_id))


# ------------------------------------------------------------------
# 3+4. Waystone shrines + viewpoint markers
# ------------------------------------------------------------------

func _build_waystones() -> void:
	var root := Node3D.new()
	root.name = "WaystoneShrines"
	add_child(root)
	for waystone_id in DiscoveryManagerScript.WAYSTONES:
		_build_waystone(root, waystone_id)


func _build_waystone(parent: Node, waystone_id: String) -> void:
	var data: Dictionary = DiscoveryManagerScript.WAYSTONES[waystone_id]
	var pos: Vector3 = data["pos"]
	var shrine := Node3D.new()
	shrine.name = "Waystone_" + waystone_id
	shrine.position = pos
	parent.add_child(shrine)
	var stone := _mat("castle_stone", Vector3(2, 4, 1),
		Color(0.8, 0.82, 0.9))
	_cyl(shrine, "WaystoneBase", Vector3(0, 0.22, 0), 2.1, 0.45,
		_mat("cobble", Vector3(4, 4, 1)), 1.85, Vector3.ZERO, 14, true)
	# Tapered monolith (4-sided cylinder reads as a rune stone).
	var monolith := _cyl(shrine, "WaystoneMonolith",
		Vector3(0, 2.1, 0), 0.85, 3.9, stone, 0.5,
		Vector3(0, PI / 4.0, 0.03), 4, true, true)
	monolith.scale = Vector3(1.0, 1.0, 0.62)
	# Glowing runes down the front face + floating crystal.
	var rune_material := _flat(Color(0.45, 0.9, 1.0), 2.4)
	for i in 4:
		_box(shrine, "WaystoneRune",
			Vector3(0, 3.3 - i * 0.72, -0.52 + i * 0.045),
			Vector3(0.34, 0.16, 0.07), rune_material, false,
			Vector3(0, 0, 0.5 if i % 2 == 0 else -0.5))
		_box(shrine, "WaystoneRuneBar",
			Vector3(0, 3.3 - i * 0.72, -0.52 + i * 0.045),
			Vector3(0.1, 0.5, 0.07), rune_material)
	_sphere(shrine, "WaystoneCrystal", Vector3(0, 4.65, 0), 0.34,
		_flat(Color(0.5, 0.9, 1.0), 2.6), Vector3(0.65, 1.6, 0.65))
	_glow_quad(shrine, "WaystoneGlow", Vector3(0, 2.6, 0), 4.6,
		Color(0.4, 0.8, 1.0), 0.20)
	_light(shrine, "WaystoneLight", Vector3(0, 3.2, 0),
		Color(0.5, 0.82, 1.0), 0.85, 10.0, 2)
	# Standing stones around the ring.
	for i in 5:
		var angle := TAU * float(i) / 5.0 + 0.4
		_box(shrine, "RingStone",
			Vector3(cos(angle) * 2.7, 0.65, sin(angle) * 2.7),
			Vector3(0.55, 1.3, 0.4), stone, true,
			Vector3(_rng.randf_range(-0.08, 0.08), -angle,
				_rng.randf_range(-0.08, 0.08)))
	_label(shrine, String(data["name"]), Vector3(0, 5.7, 0),
		Color(0.75, 0.92, 1), 0.006)
	var captured_id := waystone_id
	_interactable(shrine, "WaystoneInteract", Vector3(0, 1.8, 0),
		Vector3(2.4, 3.6, 2.4), "Use the waystone",
		func(_player: Node3D) -> void:
			manager.open_waystone_menu(captured_id),
		func() -> String:
			return "Use the " + String(data["name"]) \
				+ " (heal · save · travel)")


func _build_viewpoints() -> void:
	var root := Node3D.new()
	root.name = "Viewpoints"
	add_child(root)
	for viewpoint_id in DiscoveryManagerScript.VIEWPOINTS:
		var data: Dictionary = \
			DiscoveryManagerScript.VIEWPOINTS[viewpoint_id]
		var pos: Vector3 = data["pos"]
		var marker := Node3D.new()
		marker.name = "Viewpoint_" + viewpoint_id
		marker.position = pos
		root.add_child(marker)
		# Stone cairn + banner pole; the gorge viewpoint sits on
		# the bridge deck, so its cairn is offset to the rail.
		var cairn_offset := Vector3(2.1, 0, 0) \
			if viewpoint_id == "gorge_bridge" else Vector3.ZERO
		var rock := _mat("rock", Vector3(2, 2, 1),
			Color(0.74, 0.76, 0.84))
		for i in 3:
			_sphere(marker, "CairnStone",
				cairn_offset + Vector3(0, 0.32 + i * 0.5, 0),
				0.62 - i * 0.15, rock, Vector3(1, 0.72, 1))
		_cyl(marker, "ViewpointPole",
			cairn_offset + Vector3(0, 1.9, 0), 0.06, 2.6,
			_flat(Color(0.32, 0.22, 0.13)), -1.0, Vector3.ZERO, 7)
		_box(marker, "ViewpointBanner",
			cairn_offset + Vector3(0.55, 2.75, 0),
			Vector3(1.05, 0.62, 0.04), _mat("banner_blue"))
		_label(marker, "🏔 " + String(data["name"]),
			cairn_offset + Vector3(0, 3.7, 0), Color(1, 0.92, 0.72),
			0.006)


# ------------------------------------------------------------------
# 5. Vertical cliffside gorge south of Emberford: raised rims,
#    misty chasm, wide stone arch bridge (horse-safe: 5.5 m deck,
#    solid rails), cliffside trail with edge rails, Outpost tower
#    on the south rim facing the Dark Citadel spires far north.
# ------------------------------------------------------------------

func _build_gorge() -> void:
	var gorge := Node3D.new()
	gorge.name = "Gorge"
	add_child(gorge)
	var cliff := _mat("rock", Vector3(10, 3, 1), Color(0.66, 0.68, 0.78))
	var grass := _mat("grass", Vector3(14, 4, 1), Color(0.72, 0.8, 0.68))
	var path := _mat("dirt_road", Vector3(16, 2, 1),
		Color(1.05, 0.95, 0.8))
	var stone := _mat("castle_stone", Vector3(6, 3, 1),
		Color(0.88, 0.88, 0.92))
	# Rims: north z176..188, south z200..224, tops at y4.
	_box(gorge, "NorthRim", Vector3(0, 2, 182), Vector3(104, 4, 12),
		cliff, true, Vector3.ZERO, true)
	_box(gorge, "NorthRimGrass", Vector3(0, 4.06, 182),
		Vector3(104, 0.14, 12), grass, true)
	_box(gorge, "SouthRim", Vector3(0, 2, 212), Vector3(104, 4, 24),
		cliff, true, Vector3.ZERO, true)
	_box(gorge, "SouthRimGrass", Vector3(0, 4.06, 212),
		Vector3(104, 0.14, 24), grass, true)
	# Chasm floor far below (dark, mist-covered by Weather fog).
	_box(gorge, "ChasmFloor", Vector3(0, 0.06, 194),
		Vector3(104, 0.12, 12),
		_mat("rock", Vector3(16, 3, 1), Color(0.3, 0.32, 0.4)))
	# Jagged rocks in the chasm + cliff teeth on both faces.
	for i in 14:
		var rx := -48.0 + i * 7.4 + _rng.randf_range(-1.5, 1.5)
		if absf(rx) < 5.0:
			continue
		_cyl(gorge, "ChasmSpike", Vector3(rx, 1.1, 194
			+ _rng.randf_range(-3.5, 3.5)), 1.5,
			_rng.randf_range(2.2, 4.4), cliff, 0.12, Vector3.ZERO, 7)
	for side_z in [188.4, 199.6]:
		for i in 12:
			var rx := -50.0 + i * 9.2
			if absf(rx) < 6.0:
				continue
			_box(gorge, "CliffTooth",
				Vector3(rx, 2.0, side_z), Vector3(4.6, 4.4, 1.6),
				cliff, false, Vector3(0.1 if side_z < 194 else -0.1,
					_rng.randf_range(-0.15, 0.15), 0))
	# Ramp from the village road up to the north rim (horse-safe
	# ~22 degrees), then the cliffside trail along the rim.
	var ramp_angle := atan2(4.0, 10.0)
	# rotX negative: ramp rises toward +Z (the north rim).
	_box(gorge, "GorgeRamp", Vector3(0, 1.85, 171),
		Vector3(6.4, 0.5, 11.4), path, true,
		Vector3(-ramp_angle, 0, 0), true)
	_box(gorge, "CliffTrail", Vector3(0, 4.16, 182.5),
		Vector3(96, 0.1, 4.2), path)
	_box(gorge, "SouthTrail", Vector3(0, 4.16, 203.5),
		Vector3(96, 0.1, 4.2), path)
	# Edge rails along both chasm lips (gap at the bridge), solid
	# so a horse cannot slip off the trail.
	var rail_wood := _mat("wood_planks", Vector3(8, 1, 1))
	for lip_z in [187.3, 200.7]:
		for segment in [[-50.0, -4.2], [4.2, 50.0]]:
			var x0: float = segment[0]
			var x1: float = segment[1]
			var length := x1 - x0
			_box(gorge, "TrailRail",
				Vector3((x0 + x1) * 0.5, 5.05, lip_z),
				Vector3(length, 0.16, 0.16), rail_wood, true)
			_box(gorge, "TrailRailLow",
				Vector3((x0 + x1) * 0.5, 4.55, lip_z),
				Vector3(length, 0.12, 0.12), rail_wood)
			var posts := int(length / 4.6) + 1
			for i in posts:
				_cyl(gorge, "TrailRailPost",
					Vector3(x0 + length * float(i) / float(posts - 1),
						4.6, lip_z), 0.09, 1.15, rail_wood, -1.0,
					Vector3.ZERO, 7)
	# --- Stone arch bridge: deck z184..204, width 5.5. Deck
	# lowered 0.35 in v0.3.4: end tops 4.18 sit flush on the rim
	# grass (4.13) / trail (4.21); they used to step up 0.39 m.
	var bridge := Node3D.new()
	bridge.name = "GorgeBridge"
	gorge.add_child(bridge)
	for i in 11:
		var t := float(i) / 10.0
		var z := 184.6 + t * 18.8
		var y := 3.97 + sin(t * PI) * 0.55
		_box(bridge, "BridgeDeck", Vector3(0, y, z),
			Vector3(5.5, 0.42, 2.05), stone, false,
			Vector3(-cos(t * PI) * 0.16, 0, 0), true)
	# One smooth ramp per half (deck top 4.18 -> 4.73 crown).
	var deck_angle := atan2(0.55, 9.4)
	_add_collision(bridge, Vector3(0, 4.33, 189.3),
		Vector3(5.1, 0.25, 9.8), Vector3(-deck_angle, 0, 0))
	_add_collision(bridge, Vector3(0, 4.33, 198.7),
		Vector3(5.1, 0.25, 9.8), Vector3(deck_angle, 0, 0))
	# Arch ribs under the deck + piers into the chasm.
	for side in [-1.0, 1.0]:
		for i in 7:
			var t := float(i) / 6.0
			var angle := lerpf(-1.15, 1.15, t)
			_box(bridge, "BridgeArch",
				Vector3(side * 2.45, 4.15 - cos(angle) * 2.9 + 2.9
					- sin(t * PI) * 0.0, 194 + sin(angle) * 6.4),
				Vector3(0.7, 1.15, 2.5), stone, false,
				Vector3(angle * 0.82, 0, 0))
		_box(bridge, "BridgePier", Vector3(side * 2.45, 1.6, 189.5),
			Vector3(0.9, 3.4, 1.6), stone, false)
		_box(bridge, "BridgePier", Vector3(side * 2.45, 1.6, 198.5),
			Vector3(0.9, 3.4, 1.6), stone, false)
	# Solid parapets + posts + torches at both ends.
	for side in [-1.0, 1.0]:
		for i in 9:
			var t := float(i) / 8.0
			var z := 185.2 + t * 17.6
			var y := 4.20 + sin(t * PI) * 0.55
			_box(bridge, "BridgeParapet", Vector3(side * 2.62, y + 0.62, z),
				Vector3(0.42, 1.05, 2.35), stone, false,
				Vector3(-cos(t * PI) * 0.16, 0, 0))
			_cyl(bridge, "BridgePost", Vector3(side * 2.62, y + 1.35, z),
				0.17, 0.5, stone, 0.1, Vector3.ZERO, 8)
	# Smooth sloped parapet walls (segment boxes snagged horses).
	for side in [-1.0, 1.0]:
		_add_collision(bridge, Vector3(side * 2.62, 5.0, 189.3),
			Vector3(0.42, 1.15, 9.8), Vector3(-deck_angle, 0, 0))
		_add_collision(bridge, Vector3(side * 2.62, 5.0, 198.7),
			Vector3(0.42, 1.15, 9.8), Vector3(deck_angle, 0, 0))
	for end_z in [185.0, 203.0]:
		for side in [-1.0, 1.0]:
			_cyl(bridge, "BridgeTorchPost",
				Vector3(side * 3.3, 5.2, end_z), 0.1, 2.2,
				rail_wood, -1.0, Vector3.ZERO, 8, true)
			_flame_cones(bridge, Vector3(side * 3.3, 6.75, end_z), 0.85)
	_light(bridge, "BridgeTorchLight", Vector3(0, 6.4, 194),
		Color(1.0, 0.62, 0.3), 1.2, 16.0, 2)
	_label(bridge, "Gorge Bridge", Vector3(0, 8.6, 194),
		Color(1, 0.9, 0.7), 0.007)
	# --- Outpost tower on the south rim (twin-castle vista) ---
	var outpost := Node3D.new()
	outpost.name = "GorgeOutpost"
	outpost.position = Vector3(16, 4.1, 211)
	gorge.add_child(outpost)
	_cyl(outpost, "OutpostPlinth", Vector3(0, 0.15, 0), 3.85, 0.9,
		stone, 3.65, Vector3.ZERO, 16, true, true)
	_cyl(outpost, "OutpostTower", Vector3(0, 5.5, 0), 3.4, 11.0,
		stone, 2.9, Vector3.ZERO, 16, true, true)
	_cyl(outpost, "OutpostTop", Vector3(0, 11.3, 0), 3.9, 0.7,
		stone, 3.9, Vector3.ZERO, 16, true, true)
	for i in 10:
		var angle := TAU * float(i) / 10.0
		_box(outpost, "OutpostCrenel",
			Vector3(cos(angle) * 3.55, 12.1, sin(angle) * 3.55),
			Vector3(0.85, 0.95, 0.5), stone, false,
			Vector3(0, -angle, 0))
	_cyl(outpost, "OutpostRoof", Vector3(0, 14.6, 0), 3.3, 4.6,
		_mat("shingles", Vector3(6, 3, 1), Color(0.72, 0.5, 0.42)),
		0.15, Vector3.ZERO, 14, false, true)
	_box(outpost, "OutpostDoor", Vector3(0, 1.35, -3.32),
		Vector3(1.25, 2.7, 0.18), _mat("door"))
	for window_y in [4.6, 7.8]:
		_box(outpost, "OutpostWindow", Vector3(0, window_y, -3.18),
			Vector3(0.8, 1.3, 0.14),
			_mat("window_glow", Vector3.ONE, Color.WHITE, 1.6))
	_box(outpost, "OutpostBanner", Vector3(2.2, 8.6, -2.75),
		Vector3(1.15, 3.0, 0.06), _mat("banner"), false,
		Vector3(0, 0.65, 0))
	_cyl(outpost, "OutpostFlagPole", Vector3(0, 17.6, 0), 0.06, 2.4,
		_flat(Color(0.3, 0.2, 0.12)), -1.0, Vector3.ZERO, 7)
	_box(outpost, "OutpostFlag", Vector3(0.68, 18.35, 0),
		Vector3(1.35, 0.66, 0.04), _flat(Color(0.72, 0.16, 0.18)))
	_label(outpost, "Gorge Outpost", Vector3(0, 13.4, 0),
		Color(1, 0.9, 0.7), 0.007)
	# A couple of pines + rocks dressing the south rim.
	for pine_pos in [Vector3(-18, 4.1, 208), Vector3(-30, 4.1, 214),
			Vector3(30, 4.1, 206), Vector3(42, 4.1, 212)]:
		_cyl(gorge, "GorgePineTrunk", pine_pos + Vector3(0, 1.2, 0),
			0.28, 2.4, _mat("bark", Vector3(1, 2, 1)), -1.0,
			Vector3.ZERO, 8, true)
		_cyl(gorge, "GorgePine", pine_pos + Vector3(0, 4.6, 0),
			2.1, 5.6, _mat("pine", Vector3(4, 4, 1),
			Color(0.32, 0.48, 0.37)), 0.12, Vector3.ZERO, 10)


# ------------------------------------------------------------------
# Dark Citadel silhouette spires behind the existing fortress:
# jagged dark towers, crimson windows, solid bases, long range.
# ------------------------------------------------------------------

func _build_citadel_spires() -> void:
	var root := Node3D.new()
	root.name = "CitadelSpires"
	add_child(root)
	var dark := _flat(Color(0.13, 0.11, 0.19))
	var crimson := _flat(Color(0.95, 0.16, 0.2), 2.6)
	for data in [[-19, -116, 30], [0, -123, 38], [19, -116, 27],
			[-9, -120, 22], [10, -121, 24]]:
		var x: float = data[0]
		var z: float = data[1]
		var height: float = data[2]
		var spire := _cyl(root, "CitadelSpire",
			Vector3(x, height * 0.5, z), 4.6, height, dark, 0.35,
			Vector3(0, _rng.randf() * TAU, 0), 7)
		spire.visibility_range_end = 0.0
		_cyl(root, "CitadelSpireBase", Vector3(x, 3.5, z), 6.2, 7.0,
			dark, 4.8, Vector3.ZERO, 8).visibility_range_end = 0.0
		# Solid base: the castle is reachable now (cliff road),
		# so its masses must block like any building.
		_add_collision(root, Vector3(x, 3.5, z), Vector3(10.5, 7.0, 10.5))
		for i in 5:
			var wy := 6.0 + i * (height - 10.0) / 5.0
			var window := _box(root, "CitadelWindow",
				Vector3(x + _rng.randf_range(-1.2, 1.2), wy,
					z + 3.4 - wy / height * 2.2),
				Vector3(0.55, 1.05, 0.18), crimson)
			window.visibility_range_end = 0.0
