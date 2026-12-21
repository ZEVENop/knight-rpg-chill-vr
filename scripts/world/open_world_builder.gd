class_name OpenWorldBuilder
extends RefCounted
## OpenWorldBuilder — the v0.3 open-world expansion.
##
## Story geography, south to north: Emberford Village (start) ->
## north road (shrine, goblin camps, ruins) -> Willowmere Hamlet ->
## river bridge -> capital gates -> throne hall -> meadow ->
## dark fortress. The palace is a real journey from spawn, and
## every village has shops/NPCs. Chill Mode can roam anywhere;
## nothing here walls the player into story order.

var art: ArtBuilder
var main: Node3D
var rng := RandomNumberGenerator.new()

## Rolling hills: [x, z, radius, height]. The ellipsoid centre sits
## at y=-0.4*height with vertical radius=height, so the summit is
## 0.6*height and the slope where the hill meets the flat ground
## (y=0) is atan(2.29*height/(1.25*radius)) <= ~36 degrees for
## every entry: climbable on foot and horseback (floor_max_angle
## 52 deg), never an invisible wall. Footprints (1.25*radius x
## radius) clear every settlement, road and POI disc.
## v0.3.3 bug: the old formula used vertical radius
## height/radius*1.7*radius = 1.7*height with centre -0.45*height,
## so the [0,196,44,11] hill surface stood at y=6.9 over the player
## spawn (0,162), y=8.4 over the south Emberford houses and
## y=11.2 at the south gate; characters inside the (backface-
## culled, invisible) ellipsoid were depenetrated downward and
## read as sunk waist-deep into the ground.
const HILLS := [
	[38.0, 120.0, 14.0, 5.0],    # low test hill E of Emberford
	[-72.0, 168.0, 20.0, 8.0], [78.0, 168.0, 22.0, 9.0],
	[-84.0, 104.0, 20.0, 8.0], [96.0, 128.0, 24.0, 10.0],
	[-100.0, 16.0, 20.0, 9.0], [84.0, 40.0, 22.0, 9.0],
	[-72.0, 214.0, 24.0, 10.0], [76.0, 216.0, 24.0, 10.0],
	[-88.0, 132.0, 20.0, 8.0], [92.0, 72.0, 20.0, 8.0],
	[-84.0, -44.0, 22.0, 9.0], [86.0, -30.0, 22.0, 9.0],
	[-96.0, 64.0, 20.0, 8.0],
]


## Walkable surface height at a world XZ: flat Y=0 everywhere in
## the villages (plaza/path visuals top out at <=0.04), the
## Stonepeak terrace tops, the Ember Overlook platform, and the
## hill ellipsoid surfaces. Spawn/patrol placement snaps to this
## so feet land exactly on the surface.
## Flatten zones: [x, z, radius] — villages, castle courtyard,
## dungeon/fortress entrances. Terrain height is exactly the flat
## settlement level inside; hills blend out across a 6 m ring so
## no decorative slope ever rises over playable flat ground.
const FLAT_ZONES := [
	[0.0, 150.0, 26.0], [-27.0, 82.0, 21.0], [48.0, 88.0, 17.0],
	[-58.0, 18.0, 23.0], [-8.0, 4.0, 32.0], [0.0, -80.0, 18.0],
	[30.0, -92.0, 20.0], [-30.0, -111.0, 16.0],
]


## SINGLE SOURCE OF TRUTH for terrain height: visual hill meshes,
## HeightMapShape3D collision, and player/NPC/building Y all derive
## from this one function, so they can never disagree (the
## chest-deep sinking bug). Flatten zones force settlement level.
static func get_terrain_height(x: float, z: float) -> float:
	return ground_height_at(Vector3(x, 0, z))


static func _flat_zone_blend(pos: Vector3) -> float:
	# 0 inside a flatten zone, 1 fully outside (6 m smooth ring).
	var blend := 1.0
	for zone in FLAT_ZONES:
		var dist := Vector2(pos.x - float(zone[0]),
			pos.z - float(zone[1])).length()
		var r := float(zone[2])
		if dist <= r:
			return 0.0
		if dist < r + 6.0:
			blend = minf(blend, (dist - r) / 6.0)
	return blend


static func ground_height_at(pos: Vector3) -> float:
	var height := 0.0
	# Stonepeak terraces (nested, highest containing top wins).
	if pos.x >= -78.0 and pos.x <= -50.0 and absf(pos.z - 18.0) <= 12.0:
		height = maxf(height, 0.6)
	if pos.x >= -77.0 and pos.x <= -57.0 and absf(pos.z - 18.0) <= 10.5:
		height = maxf(height, 1.4)
	if pos.x >= -78.0 and pos.x <= -64.0 and absf(pos.z - 18.0) <= 8.0:
		height = maxf(height, 2.2)
	# Ember Overlook platform disc.
	if Vector2(pos.x - 56.0, pos.z - 112.0).length() <= 7.0:
		height = maxf(height, 2.8)
	var hill_height := 0.0
	for data in HILLS:
		var dx := (pos.x - float(data[0])) / (float(data[2]) * 1.25)
		var dz := (pos.z - float(data[1])) / float(data[2])
		var q := 1.0 - dx * dx - dz * dz
		if q > 0.0:
			hill_height = maxf(hill_height,
				float(data[3]) * (sqrt(q) - 0.4))
	# Flatten zones: hills contribute exactly 0 in settlements.
	height = maxf(height, hill_height * _flat_zone_blend(pos))
	return height


## One rolling hill: visual ellipsoid + matching sphere collision
## (same centre/radii, so the collider slope is the visual slope).
func _hill(parent: Node, data: Array) -> void:
	var radius := float(data[2])
	var height := float(data[3])
	var center := Vector3(float(data[0]), -0.4 * height, float(data[1]))
	var scale_vec := Vector3(1.25, height / radius, 1.0)
	art._sphere(parent, "Hill", center, radius,
		art._mat("grass", Vector3(14, 8, 1), Color(0.6, 0.7, 0.58)),
		scale_vec, false)
	# HeightMapShape3D collision sampled from get_terrain_height —
	# the same function that places player/NPC/buildings, and far
	# lighter than trimesh on Android. Layer 1 (player mask incl. 1).
	var body := StaticBody3D.new()
	body.name = "HillBody_%d_%d" % [int(data[0]), int(data[1])]
	body.collision_layer = 1
	body.collision_mask = 1
	var grid := 17
	var extent_x := radius * 1.25
	var extent_z := radius
	var heights := PackedFloat32Array()
	heights.resize(grid * grid)
	for gz in grid:
		for gx in grid:
			var wx := float(data[0]) - extent_x \
				+ 2.0 * extent_x * float(gx) / float(grid - 1)
			var wz := float(data[1]) - extent_z \
				+ 2.0 * extent_z * float(gz) / float(grid - 1)
			heights[gz * grid + gx] = get_terrain_height(wx, wz)
	var heightmap := HeightMapShape3D.new()
	heightmap.map_width = grid
	heightmap.map_depth = grid
	heightmap.map_data = heights
	var shape_node := CollisionShape3D.new()
	shape_node.shape = heightmap
	# HeightMap grid spacing is 1 m; scale to the hill footprint.
	shape_node.scale = Vector3(2.0 * extent_x / float(grid - 1), 1.0,
		2.0 * extent_z / float(grid - 1))
	shape_node.position = Vector3(float(data[0]), 0, float(data[1]))
	body.add_child(shape_node)
	parent.add_child(body)


static func build(art_builder: ArtBuilder, main_node: Node3D) -> void:
	var builder := OpenWorldBuilder.new()
	builder.art = art_builder
	builder.main = main_node
	builder.rng.seed = 20261221
	builder._build_all()


func _build_all() -> void:
	var world := Node3D.new()
	world.name = "OpenWorld"
	main.add_child(world)
	_build_emberford(world)
	_build_willowmere(world)
	_build_road(world)
	_build_river_and_bridge(world)
	_build_capital_gates(world)
	_build_pois(world)
	_build_forests_and_hills(world)
	_spawn_road_enemies(world)
	_build_campfires_and_boards(world)
	_build_mushroom_forest(world)
	_build_mountain_town(world)
	_build_palisades(world)
	_build_dungeon(world)
	_build_wagons_and_patrols(world)
	_build_terrain_features(world)


# ------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------

func _house(parent: Node, pos: Vector3, yaw: float, width: float,
		depth: float, wall_tint: Color, roof_tint: Color,
		sign: String = "") -> Node3D:
	var house := Node3D.new()
	house.name = "VillageHouse"
	# v0.3.6: walls sit ON a visible stone foundation (top at
	# ground+0.36), never buried flush into the dirt where the
	# wall base vanished and houses read sunk to the roof.
	pos.y = ground_height_at(pos) + 0.55
	house.position = pos
	house.rotation.y = yaw
	house.set_meta("building_base_y", pos.y - 0.55)
	house.set_meta("building_width", width)
	house.set_meta("building_depth", depth)
	parent.add_child(house)
	art._box(house, "Foundation", Vector3(0, -0.85, 0),
		Vector3(width + 0.55, 1.7, depth + 0.55),
		art._mat("castle_stone", Vector3(3, 1, 1), Color(0.72, 0.68, 0.6)),
		true)
	var wall := art._mat("plaster_timber", Vector3(2.4, 1.6, 1), wall_tint)
	art._box(house, "Walls", Vector3(0, 1.8, 0), Vector3(width, 3.6, depth),
		wall, true)
	# Pitched roof: two sloped slabs + ridge beam + gable triangles
	# approximated by rotated boxes.
	var roof := art._mat("shingles", Vector3(6, 3, 1), roof_tint)
	var slope := atan2(1.7, depth * 0.5)
	var slab_len := sqrt(pow(depth * 0.5 + 0.45, 2) + 1.7 * 1.7)
	for side in [-1.0, 1.0]:
		art._box(house, "RoofSlab",
			Vector3(0, 3.6 + 0.82, side * depth * 0.25),
			Vector3(width + 0.9, 0.16, slab_len), roof, true,
			Vector3(side * slope, 0, 0))
	art._box(house, "Ridge", Vector3(0, 5.38, 0), Vector3(width + 0.95, 0.2, 0.3),
		art._mat("wood_planks", Vector3(4, 1, 1)))
	art._box(house, "Door", Vector3(0, 1.1, -depth * 0.5 - 0.06),
		Vector3(1.05, 2.2, 0.12), art._mat("door"))
	art._sphere(house, "DoorKnob", Vector3(0.36, 1.1, -depth * 0.5 - 0.16),
		0.055, art._mat("gold"), Vector3.ONE, false)
	for side in [-1.0, 1.0]:
		art._box(house, "WindowGlow",
			Vector3(side * width * 0.3, 2.15, -depth * 0.5 - 0.05),
			Vector3(0.85, 1.0, 0.1),
			art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.85),
			false, Vector3.ZERO, false)
		art._box(house, "WindowFrame",
			Vector3(side * width * 0.3, 2.15, -depth * 0.5 - 0.09),
			Vector3(0.08, 1.0, 0.05), art._flat(Color(0.3, 0.2, 0.12)),
			false, Vector3.ZERO, false)
		art._box(house, "FlowerBox",
			Vector3(side * width * 0.3, 1.56, -depth * 0.5 - 0.22),
			Vector3(1.0, 0.24, 0.3), art._mat("wood_planks"),
			false, Vector3.ZERO, false)
	art._box(house, "Chimney", Vector3(width * 0.3, 5.5, 0.4),
		Vector3(0.75, 1.8, 0.75), art._mat("stone_brick", Vector3(1, 2, 1)),
		true)
	art._box(house, "Step", Vector3(0, -0.3, -depth * 0.5 - 0.62),
		Vector3(1.7, 0.5, 1.0), art._mat("cobble", Vector3(2, 1, 1)), true)
	if sign != "":
		art._box(house, "SignBoard", Vector3(0, 3.1, -depth * 0.5 - 0.28),
			Vector3(2.6, 0.62, 0.1), art._mat("wood_planks", Vector3(2, 1, 1)))
		art._label(house, sign, Vector3(0, 3.1, -depth * 0.5 - 0.38),
			Color(1, 0.92, 0.7), 0.006)
	return house


func _stall(parent: Node, pos: Vector3, yaw: float, awning_tint: Color,
		sign: String) -> Node3D:
	var stall := Node3D.new()
	stall.name = "MarketStall"
	pos.y = ground_height_at(pos) + 0.4
	stall.position = pos
	stall.rotation.y = yaw
	stall.set_meta("building_base_y", pos.y - 0.4)
	stall.set_meta("building_width", 3.8)
	stall.set_meta("building_depth", 2.4)
	parent.add_child(stall)
	art._box(stall, "Foundation", Vector3(0, -0.7, 0),
		Vector3(4.1, 1.4, 2.7),
		art._mat("castle_stone", Vector3(2, 1, 1), Color(0.7, 0.66, 0.58)),
		true)
	art._box(stall, "Counter", Vector3(0, 1.05, 0), Vector3(3.4, 2.1, 1.9),
		art._mat("wood_planks", Vector3(2, 1, 1)), true)
	# Side + back panels: the booth is a closed solid, so the
	# player/camera can never clip into the counter interior.
	for side in [-1.0, 1.0]:
		art._box(stall, "StallSide", Vector3(side * 1.76, 1.45, 0),
			Vector3(0.12, 2.9, 1.9), art._mat("wood_planks", Vector3(1, 2, 1)),
			true)
	art._box(stall, "StallBack", Vector3(0, 1.45, 0.98),
		Vector3(3.64, 2.9, 0.12), art._mat("wood_planks", Vector3(2, 2, 1)),
		true)
	art._box(stall, "Awning", Vector3(0, 3.0, -0.2), Vector3(4.0, 0.14, 2.8),
		art._mat("awning", Vector3(3, 2, 1), awning_tint), true,
		Vector3(deg_to_rad(9), 0, 0))
	for side in [-1.0, 1.0]:
		art._cyl(stall, "StallPost", Vector3(side * 1.8, 1.5, -1.05),
			0.08, 3.0, art._mat("bark"), -1.0, Vector3.ZERO, 8, true)
	art._label(stall, sign, Vector3(0, 3.6, -0.4), Color(1, 0.92, 0.7), 0.007)
	return stall


func _lamp(parent: Node, pos: Vector3, with_light: bool = false) -> void:
	art._cyl(parent, "VillageLampPost", pos + Vector3(0, 1.5, 0), 0.09, 3.0,
		art._flat(Color(0.18, 0.17, 0.2)), -1.0, Vector3.ZERO, 8, true)
	art._box(parent, "VillageLampGlass", pos + Vector3(0, 3.25, 0),
		Vector3(0.38, 0.5, 0.38),
		art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.55),
		false, Vector3.ZERO, false)
	art._cyl(parent, "VillageLampCap", pos + Vector3(0, 3.72, 0), 0.48, 0.42,
		art._flat(Color(0.18, 0.17, 0.2)), 0.05, Vector3.ZERO, 4)
	if with_light:
		art._torch_light(parent, pos + Vector3(0, 3.3, 0),
			Color(1.0, 0.75, 0.45), 1.0, 13.0, 1)


func _signpost(parent: Node, pos: Vector3, lines: Array) -> void:
	var post := Node3D.new()
	post.name = "Signpost"
	post.position = pos
	parent.add_child(post)
	art._cyl(post, "Post", Vector3(0, 1.25, 0), 0.1, 2.5,
		art._mat("bark", Vector3(1, 2, 1)), -1.0, Vector3.ZERO, 8, true)
	for i in lines.size():
		var y := 2.25 - i * 0.52
		art._box(post, "SignArm", Vector3(0, y, 0), Vector3(2.3, 0.42, 0.09),
			art._mat("wood_planks", Vector3(2, 1, 1)), false,
			Vector3(0, deg_to_rad(-8 + i * 14), 0))
		art._label(post, String(lines[i]), Vector3(0, y, -0.12),
			Color(1, 0.94, 0.78), 0.0055)


func _fence_run(parent: Node, from_pos: Vector3, to_pos: Vector3) -> void:
	var length := from_pos.distance_to(to_pos)
	var posts := maxi(2, int(length / 2.4) + 1)
	var wood := art._mat("wood_planks", Vector3(1, 1, 1))
	for i in posts:
		var pos := from_pos.lerp(to_pos, float(i) / float(posts - 1))
		art._box(parent, "VillageFencePost", pos + Vector3(0, 0.55, 0),
			Vector3(0.16, 1.1, 0.16), wood)
	var mid := (from_pos + to_pos) * 0.5
	var yaw := atan2(-(to_pos.x - from_pos.x), -(to_pos.z - from_pos.z))
	for rail_y in [0.42, 0.88]:
		art._box(parent, "VillageFenceRail", mid + Vector3(0, rail_y, 0),
			Vector3(0.14, 0.16, length), wood, true, Vector3(0, yaw, 0))


func _npc(parent: Node, node_name: String, pos: Vector3, yaw: float,
		npc_name: String, lines: Array, kind: String,
		shop_type: String = "") -> CharacterBody3D:
	# Feet exactly on the walkable surface (village Y=0, terrace
	# tops in Stonepeak); the old blanket y=0.2 spawn dropped
	# every NPC and, with the capsule bottom at +0.05, settled
	# them sunk into the plaza visuals.
	pos.y = ground_height_at(pos) + 0.02
	var npc := art._make_npc(parent, node_name, pos, yaw, npc_name, lines, kind)
	if shop_type != "":
		npc.set("shop_type", shop_type)
	return npc


# ------------------------------------------------------------------
# Emberford — starting village (spawn, elder, shops, inn, fields)
# ------------------------------------------------------------------

func _build_emberford(world: Node3D) -> void:
	var village := Node3D.new()
	village.name = "EmberfordVillage"
	world.add_child(village)
	# Dirt plaza + paths.
	art._cyl(village, "EmberfordPlaza", Vector3(0, 0.0, 150), 13.0, 0.04,
		art._mat("dirt_road", Vector3(10, 10, 1), Color(0.9, 0.84, 0.72)),
		-1.0, Vector3.ZERO, 28, false, false)
	# Well at the plaza heart.
	art._cyl(village, "VillageWell", Vector3(-3, 0.55, 152), 1.15, 1.1,
		art._mat("castle_stone", Vector3(4, 1, 1)), 1.0, Vector3.ZERO, 14, true)
	art._cyl(village, "WellWater", Vector3(-3, 1.02, 152), 0.92, 0.08,
		art._mat("water", Vector3(2, 2, 1), Color(0.6, 0.8, 1.1)),
		-1.0, Vector3.ZERO, 14, false, false)
	for side in [-1.0, 1.0]:
		art._cyl(village, "WellPost", Vector3(-3 + side * 1.25, 1.6, 152),
			0.09, 3.2, art._mat("bark"), -1.0, Vector3.ZERO, 8, true)
	art._cyl(village, "WellRoof", Vector3(-3, 3.65, 152), 2.0, 1.15,
		art._mat("shingles", Vector3(5, 2, 1), Color(1.15, 0.55, 0.4)),
		0.05, Vector3.ZERO, 4)
	# Houses around the plaza.
	_house(village, Vector3(-13, 0, 141), deg_to_rad(35), 6.5, 5.5,
		Color(1.05, 0.98, 0.88), Color(1.02, 0.52, 0.4))
	_house(village, Vector3(13.5, 0, 142), deg_to_rad(-32), 6.0, 5.2,
		Color(0.98, 0.92, 0.82), Color(0.52, 0.64, 0.92))
	_house(village, Vector3(-15, 0, 156), deg_to_rad(88), 6.8, 5.6,
		Color(1.02, 0.9, 0.78), Color(1.15, 0.62, 0.35), "Emberford Inn")
	_house(village, Vector3(15, 0, 157), deg_to_rad(-88), 6.4, 5.4,
		Color(0.95, 0.95, 0.9), Color(0.5, 0.72, 0.52))
	_house(village, Vector3(-9, 0, 166), deg_to_rad(160), 5.8, 5.0,
		Color(1.0, 0.94, 0.84), Color(1.1, 0.55, 0.42))
	_house(village, Vector3(10, 0, 167), deg_to_rad(-165), 6.2, 5.2,
		Color(0.97, 0.9, 0.8), Color(0.56, 0.64, 0.94))
	# Blacksmith forge (east) with anvil, weapon rack, glowing forge.
	var forge := _house(village, Vector3(17, 0, 148), deg_to_rad(-90),
		7.0, 5.8, Color(0.9, 0.86, 0.8), Color(0.45, 0.42, 0.48),
		"Blacksmith")
	art._box(village, "Forge", Vector3(13.2, 0.8, 144.6), Vector3(1.8, 1.6, 1.4),
		art._mat("stone_brick", Vector3(2, 2, 1)), true)
	art._box(village, "ForgeFire", Vector3(13.2, 1.15, 143.85),
		Vector3(1.15, 0.75, 0.12), art._flat(Color(1.0, 0.45, 0.12), 2.2),
		false, Vector3.ZERO, false)
	art._flame(village, Vector3(13.2, 1.75, 144.6), 0.9, Color(1.0, 0.55, 0.18))
	art._torch_light(village, Vector3(13.2, 2.0, 144.2),
		Color(1.0, 0.6, 0.3), 1.25, 11.0, 1)
	art._box(village, "Anvil", Vector3(12.2, 0.62, 147.5), Vector3(1.15, 0.42, 0.5),
		art._flat(Color(0.22, 0.23, 0.28)), true)
	art._cyl(village, "AnvilStump", Vector3(12.2, 0.28, 147.5), 0.42, 0.56,
		art._mat("bark", Vector3(2, 1, 1)), -1.0, Vector3.ZERO, 10, true)
	for i in 3:
		CharacterVisuals.build_sword(village,
			Vector3(12.6, 1.05, 150.2 + i * 0.85),
			Vector3(deg_to_rad(-18), deg_to_rad(90), 0), 0.78)
	# Alchemist / general store stall (west).
	_stall(village, Vector3(-11.5, 0, 147), deg_to_rad(72),
		Color(0.65, 0.45, 1.15), "Potions & Goods")
	for i in 5:
		art._sphere(village, "PotionBottle",
			Vector3(-11.9 + (i % 3) * 0.55, 2.68, 145.9 + (i / 3) * 0.8),
			0.17, art._flat([Color(0.95, 0.25, 0.35), Color(0.3, 0.75, 1.0),
				Color(0.45, 0.95, 0.45)][i % 3], 0.9), Vector3(0.85, 1.25, 0.85),
			false)
	_stall(village, Vector3(8.5, 0, 139), deg_to_rad(-18),
		Color(1.15, 0.75, 0.4), "Bakery")
	# Lamps, signpost, fences, fields.
	# All four plaza lamps carry a real light (tier 1, nearest-N
	# capped by PerfManager): warm pools so the village street
	# and its walkers stay readable at night.
	_lamp(village, Vector3(-6, 0, 144), true)
	_lamp(village, Vector3(6, 0, 144), true)
	_lamp(village, Vector3(-6, 0, 158), true)
	_lamp(village, Vector3(6, 0, 158), true)
	_signpost(village, Vector3(3.6, 0, 136),
		["↑ Willowmere · Capital", "Emberford Village"])
	_fence_run(village, Vector3(-20, 0, 138), Vector3(-20, 0, 164))
	_fence_run(village, Vector3(21, 0, 138), Vector3(21, 0, 164))
	# Wheat fields east + west (MultiMesh cones, one draw call each).
	for field_center in [Vector3(-30, 0, 152), Vector3(31, 0, 154)]:
		art._box(village, "FieldSoil", field_center + Vector3(0, -0.002, 0),
			Vector3(17, 0.04, 21),
			art._mat("dirt_road", Vector3(6, 8, 1), Color(0.72, 0.55, 0.38)),
			false, Vector3.ZERO, false)
		var transforms: Array = []
		var colors: Array = []
		for i in 130:
			var pos: Vector3 = field_center + Vector3(
				rng.randf_range(-7.6, 7.6), 0.55, rng.randf_range(-9.6, 9.6))
			transforms.append(Transform3D(Basis.from_euler(Vector3(
				rng.randf_range(-0.1, 0.1), rng.randf_range(0, TAU), 0))
				.scaled(Vector3.ONE * rng.randf_range(0.85, 1.3)), pos))
			colors.append(Color(0.92, 0.76, 0.35).lerp(
				Color(0.78, 0.6, 0.22), rng.randf()))
		var wheat := CylinderMesh.new()
		wheat.top_radius = 0.02
		wheat.bottom_radius = 0.17
		wheat.height = 1.1
		wheat.radial_segments = 6
		var wheat_mat := StandardMaterial3D.new()
		wheat_mat.vertex_color_use_as_albedo = true
		wheat_mat.roughness = 0.95
		wheat.material = wheat_mat
		art._scatter(village, "Wheat", wheat, transforms, 1, colors)
		for i in 3:
			var bale := art._cyl(village, "HayBale",
				field_center + Vector3(-5 + i * 5, 0.75, 7.5), 0.78, 1.3,
				art._flat(Color(0.88, 0.72, 0.34)), -1.0, Vector3.ZERO, 12, true)
			bale.rotation.z = deg_to_rad(90)
			var bale_body := bale.get_meta("collision_body") as Node3D
			if bale_body != null:
				bale_body.rotation = bale.rotation
	# Villagers: blacksmith, alchemist, innkeeper, farmer.
	_npc(village, "BlacksmithBorin", Vector3(11.2, 0.2, 148.6), deg_to_rad(90),
		"Borin the Blacksmith",
		["Hail, {name}! Fine steel saves lives on the north road.",
			"Wooden swords are for practice. Let me show you real blades — and armor, too."],
		"blacksmith", "blacksmith")
	_npc(village, "AlchemistSella", Vector3(-9.6, 0.2, 147), deg_to_rad(-72),
		"Sella the Alchemist",
		["Potions, tonics, fresh bread, {name} — everything a journey needs.",
			"I also buy goblin ears and star crystals, if your travels turn up any."],
		"alchemist", "general")
	_npc(village, "InnkeeperTomas", Vector3(-10.8, 0.2, 156), deg_to_rad(-90),
		"Innkeeper Tomas",
		["Welcome to Emberford, {name}. The capital is a fair ride north — rest here whenever you like.",
			"Willowmere hamlet is halfway. Goblin camps hide deep in the east and west woods — stay on the road."],
		"innkeeper")
	_npc(village, "FarmerWren", Vector3(-24, 0.2, 146), deg_to_rad(40),
		"Farmer Wren",
		["Wheat's looking golden this year, {name}.",
			"If you're chilling, the campfire by the inn is the best seat in the village."],
		"farmer")


# ------------------------------------------------------------------
# Willowmere — riverside hamlet halfway to the capital
# ------------------------------------------------------------------

func _build_willowmere(world: Node3D) -> void:
	var village := Node3D.new()
	village.name = "WillowmereHamlet"
	world.add_child(village)
	art._cyl(village, "WillowmerePlaza", Vector3(-27, 0.0, 82), 10.5, 0.04,
		art._mat("dirt_road", Vector3(8, 8, 1), Color(0.86, 0.8, 0.68)),
		-1.0, Vector3.ZERO, 26, false, false)
	_house(village, Vector3(-36, 0, 74), deg_to_rad(55), 6.0, 5.2,
		Color(0.92, 0.96, 1.0), Color(0.45, 0.68, 1.15), "Willowmere Inn")
	_house(village, Vector3(-19, 0, 73), deg_to_rad(-40), 5.8, 5.0,
		Color(1.0, 0.95, 0.86), Color(0.5, 0.7, 0.54))
	_house(village, Vector3(-37, 0, 90), deg_to_rad(115), 6.4, 5.4,
		Color(0.96, 0.92, 0.84), Color(0.98, 0.58, 0.44))
	_house(village, Vector3(-18, 0, 91), deg_to_rad(-115), 5.6, 4.8,
		Color(0.9, 0.94, 0.98), Color(0.52, 0.58, 0.9))
	_stall(village, Vector3(-27, 0, 76.5), deg_to_rad(180),
		Color(0.48, 0.66, 0.92), "River Goods")
	# Dock + boats on the river bank south of the hamlet.
	for i in 6:
		art._box(village, "DockPlank", Vector3(-27, 0.42, 66.5 - i * 1.15),
			Vector3(3.2, 0.16, 1.1), art._mat("wood_planks", Vector3(2, 1, 1)),
			true)
	# Flush approach ramp: ground Y=0 -> dock top 0.5 (was a
	# 0.5 m step at the first plank).
	art._ramp_collision(village, "DockRamp", Vector3(-27, 0.13, 68.4),
		Vector3(3.0, 0.25, 3.9), Vector3(atan2(0.5, 3.6), 0, 0))
	for boat_x in [-31.5, -22.5]:
		var boat := Node3D.new()
		boat.name = "FishingBoat"
		boat.position = Vector3(boat_x, 0.22, 61.5)
		boat.rotation.y = deg_to_rad(12 if boat_x < -27 else -18)
		village.add_child(boat)
		art._sphere(boat, "Hull", Vector3.ZERO, 1.0,
			art._mat("wood_planks", Vector3(3, 1, 1)), Vector3(1.0, 0.42, 2.3))
		art._box_collision(boat, "HullBody", Vector3(0, 0.1, 0),
			Vector3(1.9, 0.9, 4.4))
		art._box(boat, "BoatSeat", Vector3(0, 0.32, 0), Vector3(1.5, 0.12, 0.5),
			art._mat("wood_planks"))
		art._cyl(boat, "Mast", Vector3(0, 1.5, -0.4), 0.06, 2.6,
			art._mat("bark"), -1.0, Vector3.ZERO, 8)
	_lamp(village, Vector3(-31, 0, 80), true)
	_lamp(village, Vector3(-23, 0, 85), true)
	_signpost(village, Vector3(-13.5, 0, 82),
		["↑ Capital", "← Willowmere", "↓ Emberford"])
	_fence_run(village, Vector3(-40, 0, 70), Vector3(-40, 0, 95))
	_npc(village, "InnkeeperRosa", Vector3(-32.5, 0.2, 77.5), deg_to_rad(-55),
		"Innkeeper Rosa",
		["You made it to Willowmere, {name}! Halfway to the capital.",
			"Rest, trade, then cross the river bridge north. The palace towers will guide you."],
		"innkeeper", "general")
	_npc(village, "FisherBram", Vector3(-27, 0.2, 68.5), deg_to_rad(180),
		"Fisher Bram",
		["River's generous today, {name}. Tell Rosa the supper fish are coming.",
			"Goblins nest deep in the east woods past the bridge. Bounty hunters track them by their totems."],
		"fisher")
	_npc(village, "SmithApprentice", Vector3(-21.5, 0.2, 80), deg_to_rad(-100),
		"Pip the Smith's Apprentice",
		["Borin taught me everything, {name}. I can sell you blades and armor here too!"],
		"blacksmith", "blacksmith")


# ------------------------------------------------------------------
# North road, river bridge, capital gates
# ------------------------------------------------------------------

func _build_road(world: Node3D) -> void:
	var road := Node3D.new()
	road.name = "NorthRoad"
	world.add_child(road)
	# Branch path into Willowmere.
	art._box(road, "WillowmerePath", Vector3(-13.5, 0.015, 82),
		Vector3(27, 0.05, 4.6), art._mat("dirt_road", Vector3(12, 2, 1)),
		false, Vector3.ZERO, false)
	# Edge stones + lamps + signposts along the journey.
	for z in range(132, 24, -12):
		for side in [-1.0, 1.0]:
			art._sphere(road, "RoadStone", Vector3(side * 3.7, 0.22, z),
				rng.randf_range(0.28, 0.45),
				art._mat("rock", Vector3(1, 1, 1), Color(0.85, 0.86, 0.9)),
				Vector3(1, 0.65, 1), false)
	for lamp_pos in [Vector3(4.6, 0, 124), Vector3(-4.6, 0, 100),
			Vector3(4.6, 0, 72), Vector3(-4.6, 0, 44), Vector3(4.6, 0, 30)]:
		_lamp(road, lamp_pos, lamp_pos.z == 100)
	_signpost(road, Vector3(4.2, 0, 118), ["↑ Willowmere", "Shrine →"])
	_signpost(road, Vector3(4.2, 0, 64), ["↑ Capital Bridge", "↓ Willowmere"])
	_signpost(road, Vector3(-4.2, 0, 38), ["↑ Capital", "Watchtower →"])


func _build_river_and_bridge(world: Node3D) -> void:
	var river := Node3D.new()
	river.name = "NorthRiver"
	world.add_child(river)
	var water := PixelMaterials.named("water", Vector3(28, 2, 1),
		Color(0.5, 0.72, 1.0), 0.0).duplicate()
	art._box(river, "River", Vector3(0, 0.07, 58), Vector3(190, 0.12, 7.5),
		water, false, Vector3.ZERO, false)
	for bank_z in [53.6, 62.4]:
		art._box(river, "RiverBank", Vector3(0, 0.1, bank_z),
			Vector3(190, 0.2, 1.4),
			art._mat("dirt_road", Vector3(30, 1, 1), Color(0.94, 0.88, 0.72)),
			false, Vector3.ZERO, false)
	# Arched plank bridge carrying the road over the river.
	var bridge_wood := art._mat("wood_planks", Vector3(1, 2, 1))
	for i in 11:
		var t := float(i) / 10.0
		var z := 52.6 + t * 10.8
		var y := 0.35 + sin(t * PI) * 0.75
		art._box(river, "NorthBridgePlank", Vector3(0, y, z),
			Vector3(6.2, 0.18, 1.12), bridge_wood, false,
			Vector3(-cos(t * PI) * 0.32, 0, 0))
	# Single smooth ramp per half, extended past the deck ends so
	# the toes land flush on the road (Y=0 at z=49.5 / 66.5, crown
	# top 1.19 at z=58); the old half-ramps ended at y=0.41 over
	# the banks, a step/snag for walk, run and horse alike.
	var bridge_angle := atan2(1.19, 8.5)
	art._ramp_collision(river, "NorthBridgeRampS", Vector3(0, 0.47, 53.75),
		Vector3(5.6, 0.25, 8.6), Vector3(-bridge_angle, 0, 0))
	art._ramp_collision(river, "NorthBridgeRampN", Vector3(0, 0.47, 62.25),
		Vector3(5.6, 0.25, 8.6), Vector3(bridge_angle, 0, 0))
	for side in [-1.0, 1.0]:
		for i in 6:
			var t := float(i) / 5.0
			art._cyl(river, "NorthBridgePost",
				Vector3(side * 2.95, 0.95 + sin(t * PI) * 0.75, 52.6 + t * 10.8),
				0.1, 1.2, bridge_wood, -1.0, Vector3.ZERO, 8)
		art._box(river, "NorthBridgeRail", Vector3(side * 2.95, 1.72, 58),
			Vector3(0.15, 0.15, 11.2), bridge_wood)
		art._ramp_collision(river, "NorthBridgeRailWallS",
			Vector3(side * 3.02, 1.04, 53.75), Vector3(0.18, 1.1, 8.6),
			Vector3(-bridge_angle, 0, 0))
		art._ramp_collision(river, "NorthBridgeRailWallN",
			Vector3(side * 3.02, 1.04, 62.25), Vector3(0.18, 1.1, 8.6),
			Vector3(bridge_angle, 0, 0))
		art._cyl(river, "BridgeTorch", Vector3(side * 3.4, 1.1, 52.8),
			0.09, 2.2, art._mat("bark"), -1.0, Vector3.ZERO, 8, true)
		art._flame(river, Vector3(side * 3.4, 2.45, 52.8), 0.8,
			Color(1.0, 0.62, 0.25))


func _build_capital_gates(world: Node3D) -> void:
	var gates := Node3D.new()
	gates.name = "CapitalGates"
	world.add_child(gates)
	var stone := art._mat("castle_stone", Vector3(8, 3, 1))
	for side in [-1.0, 1.0]:
		art._box(gates, "GateWallPlinth", Vector3(side * 13.5, 0.1, 24),
			Vector3(19.5, 0.9, 2.8), stone, true)
		art._box(gates, "GateWall", Vector3(side * 13.5, 3.2, 24),
			Vector3(19, 6.4, 2.2), stone, true)
		art._box(gates, "GateWallTop", Vector3(side * 13.5, 6.75, 24),
			Vector3(19.4, 0.7, 2.7), stone, true)
		for i in 7:
			art._box(gates, "Battlement",
				Vector3(side * (6.2 + i * 2.6), 7.55, 24),
				Vector3(1.3, 0.95, 2.4), stone)
		art._cyl(gates, "GateTowerPlinth", Vector3(side * 5.2, 0.05, 24),
			2.7, 0.9, stone, 2.55, Vector3.ZERO, 14, true)
		art._cyl(gates, "GateTower", Vector3(side * 5.2, 5.0, 24), 2.3, 10.0,
			art._mat("castle_stone", Vector3(5, 5, 1)), 2.05,
			Vector3.ZERO, 14, true)
		art._cyl(gates, "GateTowerRoof", Vector3(side * 5.2, 11.6, 24), 2.9, 3.4,
			art._mat("shingles", Vector3(6, 3, 1), Color(1.15, 0.45, 0.38)),
			0.08, Vector3.ZERO, 12)
		art._box(gates, "GateWindow", Vector3(side * 5.2, 7.6, 26.25),
			Vector3(0.7, 1.25, 0.14),
			art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.8),
			false, Vector3.ZERO, false)
		art._banner(gates, Vector3(side * 5.2, 8.6, 26.45), 0.0, false, 1.15)
		art._flag(gates, Vector3(side * 5.2, 13.35, 24), Color(0.72, 0.14, 0.18))
	art._box(gates, "GateArch", Vector3(0, 7.1, 24), Vector3(8.6, 2.2, 2.4),
		stone, true)
	art._label(gates, "Capital of the Chill Kingdom", Vector3(0, 7.15, 25.35),
		Color(1, 0.92, 0.7), 0.008)
	for side in [-1.0, 1.0]:
		_npc(gates, "GateGuard", Vector3(side * 3.4, 0.2, 26.5),
			deg_to_rad(180), "Capital Guard",
			["Welcome to the capital, {name}. The throne hall stands west of the plaza.",
				"King Aldric awaits word of Princess Elia."],
			"guard")


# ------------------------------------------------------------------
# POIs: shrine, ruins, watchtower, cave, camps
# ------------------------------------------------------------------

func _build_pois(world: Node3D) -> void:
	var pois := Node3D.new()
	pois.name = "PointsOfInterest"
	world.add_child(pois)
	# Roadside shrine (Heal Light is a shrine-pilgrim quest reward
	# / Magic Shop power now — walking here unlocks nothing).
	var shrine := Node3D.new()
	shrine.name = "RoadsideShrine"
	shrine.position = Vector3(14, 0, 104)
	pois.add_child(shrine)
	art._cyl(shrine, "ShrineBase", Vector3(0, 0.25, 0), 2.6, 0.5,
		art._mat("marble_white", Vector3(4, 1, 1)), 2.3, Vector3.ZERO, 16, true)
	for i in 4:
		var angle := TAU * float(i) / 4.0 + PI / 4.0
		art._cyl(shrine, "ShrinePillar",
			Vector3(cos(angle) * 1.85, 1.85, sin(angle) * 1.85), 0.22, 3.2,
			art._mat("marble_white", Vector3(1, 3, 1)), 0.18,
			Vector3.ZERO, 10, true)
	art._cyl(shrine, "ShrineRoof", Vector3(0, 4.15, 0), 3.0, 1.5,
		art._mat("shingles", Vector3(6, 2, 1), Color(0.56, 0.64, 0.94)),
		0.1, Vector3.ZERO, 8)
	art._sphere(shrine, "ShrineOrb", Vector3(0, 1.55, 0), 0.42,
		art._flat(Color(1.0, 0.88, 0.45), 1.9), Vector3.ONE, false)
	art._torch_light(shrine, Vector3(0, 2.0, 0), Color(1.0, 0.85, 0.55),
		1.1, 10.0, 1)
	art._label(shrine, "Roadside Shrine", Vector3(0, 5.35, 0),
		Color(1, 0.94, 0.75), 0.007)
	# Broken ruins west of the road.
	var ruins := Node3D.new()
	ruins.name = "OldRuins"
	ruins.position = Vector3(-38, 0, 118)
	pois.add_child(ruins)
	var ruin_stone := art._mat("stone_brick", Vector3(3, 2, 1),
		Color(0.82, 0.84, 0.8))
	for i in 6:
		var angle := TAU * float(i) / 6.0
		var height: float = [3.6, 1.8, 2.7, 1.2, 3.1, 2.0][i]
		art._cyl(ruins, "RuinedPillar",
			Vector3(cos(angle) * 4.6, height * 0.5, sin(angle) * 4.6),
			0.42, height, ruin_stone, 0.38, Vector3.ZERO, 10, true)
	art._box(ruins, "RuinedArch", Vector3(0, 3.95, -4.6), Vector3(5.4, 0.7, 1.0),
		ruin_stone, false, Vector3(0, 0, deg_to_rad(4)))
	art._sphere(ruins, "RuinsCrystal", Vector3(0, 1.0, 0), 0.4,
		art._flat(Color(0.55, 0.85, 1.0), 1.6), Vector3(0.7, 1.5, 0.7), false)
	art._label(ruins, "Old Ruins", Vector3(0, 5.2, 0), Color(0.9, 0.94, 1), 0.007)
	# Watchtower east, overlooking the bridge road.
	var tower := Node3D.new()
	tower.name = "Watchtower"
	tower.position = Vector3(34, 0, 70)
	pois.add_child(tower)
	art._cyl(tower, "TowerPlinth", Vector3(0, 0.05, 0), 2.9, 0.9,
		art._mat("castle_stone", Vector3(4, 1, 1), Color(0.72, 0.68, 0.6)),
		2.7, Vector3.ZERO, 14, true)
	art._cyl(tower, "TowerBody", Vector3(0, 4.5, 0), 2.5, 9.0,
		art._mat("castle_stone", Vector3(5, 5, 1)), 2.15, Vector3.ZERO, 14, true)
	art._cyl(tower, "TowerTop", Vector3(0, 9.45, 0), 3.0, 0.9,
		art._mat("wood_planks", Vector3(5, 1, 1)), 3.0, Vector3.ZERO, 14, true)
	art._cyl(tower, "TowerRoof", Vector3(0, 11.4, 0), 3.5, 3.0,
		art._mat("shingles", Vector3(6, 3, 1), Color(0.5, 0.68, 1.1)),
		0.1, Vector3.ZERO, 10)
	art._box(tower, "TowerDoor", Vector3(0, 1.05, -2.42), Vector3(1.05, 2.1, 0.14),
		art._mat("door"))
	art._flag(tower, Vector3(0, 13.0, 0), Color(0.16, 0.4, 0.85))
	art._label(tower, "Watchtower", Vector3(0, 10.35, -3.1),
		Color(1, 0.94, 0.78), 0.007)
	# Cave entrance in a cliff west of the capital road.
	var cave := Node3D.new()
	cave.name = "CaveEntrance"
	cave.position = Vector3(-52, 0, 49)
	pois.add_child(cave)
	art._sphere(cave, "CaveCliff", Vector3(0, 3.2, 0), 7.5,
		art._mat("rock", Vector3(6, 4, 1), Color(0.72, 0.74, 0.82)),
		Vector3(1.25, 0.78, 0.9))
	art._sphere_collision(cave, "CaveCliffBody", Vector3(0, 3.2, 0), 7.5,
		Vector3(1.25, 0.78, 0.9))
	art._sphere(cave, "CaveMouth", Vector3(6.4, 1.9, 0), 2.15,
		art._flat(Color(0.02, 0.02, 0.05)), Vector3(0.45, 1.05, 0.95), false)
	for i in 5:
		art._sphere(cave, "CaveCrystal",
			Vector3(7.6, 0.55, -2.6 + i * 1.3), 0.3,
			art._flat(Color(0.6, 0.4, 1.0), 1.5), Vector3(0.6, 1.6, 0.6), false)
	art._label(cave, "Crystal Cave", Vector3(7.2, 5.1, 0),
		Color(0.85, 0.78, 1), 0.007)
	# Goblin camps DEEP in the woods (FIXPASS 7): every camp is
	# 50-80 m from the nearest village gate (Emberford N gate
	# (0,126), Willowmere E (-8,82)/N (-27,63), Capital (0,24)).
	# East woods camp: 53 m from Emberford north gate.
	_camp(pois, Vector3(52, 0, 138))
	# West woods camp: 64 m Emberford / 57 m Willowmere gates.
	_camp(pois, Vector3(-58, 0, 104))
	# East capital woods camp: 60 m from the capital gate.
	_camp(pois, Vector3(58, 0, 38))
	# Bounty sign + side trail so hunters can track the east camp.
	_signpost(pois, Vector3(5.6, 0, 127.5),
		["⚠ Goblin camp — east woods →", "Bounty: see mission board"])
	_path_segments(pois, [Vector3(6, 0, 129), Vector3(24, 0, 134),
		Vector3(40, 0, 140), Vector3(50, 0, 138)], 2.2,
		art._mat("dirt_road", Vector3(2, 6, 1), Color(0.8, 0.72, 0.58)),
		"GoblinCampTrail")


func _camp(parent: Node, pos: Vector3) -> void:
	var camp := Node3D.new()
	camp.name = "GoblinCamp"
	camp.position = pos
	parent.add_child(camp)
	for i in 3:
		var angle := TAU * float(i) / 3.0 + 0.6
		var tent_pos := Vector3(cos(angle) * 3.4, 0, sin(angle) * 3.4)
		var tent := art._cyl(camp, "Tent", tent_pos + Vector3(0, 1.05, 0),
			1.65, 2.1, art._flat(Color(0.42, 0.34, 0.24)), 0.12,
			Vector3.ZERO, 4, true)
		tent.rotation.y = -angle
	art._cyl(camp, "CampfirePit", Vector3(0, 0.22, 0), 0.85, 0.44,
		art._mat("rock", Vector3(2, 1, 1)), 0.7, Vector3.ZERO, 10, true)
	art._flame(camp, Vector3(0, 0.85, 0), 0.85, Color(1.0, 0.58, 0.22))
	art._torch_light(camp, Vector3(0, 1.3, 0), Color(1.0, 0.62, 0.3),
		1.05, 10.0, 2)
	for i in 4:
		art._cyl(camp, "CampBarrel",
			Vector3(rng.randf_range(-4.5, 4.5), 0.55, rng.randf_range(-4.5, 4.5)),
			0.46, 1.1, art._mat("wood_planks", Vector3(3, 1, 1)), 0.4,
			Vector3.ZERO, 10, true)
	# Nest dressing: skull totems, loot crates, rag banner.
	var dark_wood := art._mat("bark", Vector3(1, 3, 1),
		Color(0.38, 0.30, 0.24))
	for totem_pos in [Vector3(-4.6, 0, -3.2), Vector3(4.8, 0, 2.6)]:
		art._cyl(camp, "TotemPole", totem_pos + Vector3(0, 1.7, 0),
			0.16, 3.4, dark_wood, 0.11, Vector3.ZERO, 8, true)
		art._sphere(camp, "TotemSkull", totem_pos + Vector3(0, 3.65, 0),
			0.34, art._flat(Color(0.82, 0.78, 0.68)),
			Vector3(0.9, 1.05, 0.95), false)
		art._box(camp, "TotemCrossbar", totem_pos + Vector3(0, 2.9, 0),
			Vector3(1.15, 0.12, 0.12), dark_wood, false,
			Vector3(0, rng.randf_range(0, TAU), 0), false)
	for crate_pos in [Vector3(2.6, 0.45, -2.8), Vector3(3.5, 0.45, -2.1),
			Vector3(-3.0, 0.45, 3.1)]:
		art._box(camp, "LootCrate", crate_pos, Vector3(0.9, 0.9, 0.9),
			art._mat("wood_planks", Vector3(1, 1, 1)), true,
			Vector3(0, rng.randf_range(0, 0.8), 0))
	art._cyl(camp, "CampBannerPole", Vector3(-2.2, 1.9, -4.4), 0.07, 3.8,
		dark_wood, -1.0, Vector3.ZERO, 7, true)
	art._box(camp, "CampBanner", Vector3(-1.65, 3.15, -4.4),
		Vector3(1.05, 1.25, 0.05), art._flat(Color(0.42, 0.16, 0.14)),
		false, Vector3.ZERO, false)


# ------------------------------------------------------------------
# Forests, hills, scattered nature for the bigger map
# ------------------------------------------------------------------

func _build_forests_and_hills(world: Node3D) -> void:
	var nature := Node3D.new()
	nature.name = "OpenWorldNature"
	world.add_child(nature)
	# Rolling hills framing the journey (see HILLS: footprints
	# clear settlements/roads, ground slope <= ~36 degrees).
	for data in HILLS:
		_hill(nature, data)
	# Forest clusters flanking the road and villages.
	var tree_spots: Array = []
	for i in 46:
		var pos := Vector3(rng.randf_range(-78, 78), 0, rng.randf_range(28, 186))
		if absf(pos.x) < 9.0:
			continue
		if pos.distance_to(Vector3(0, 0, 150)) < 27.0:
			continue
		if pos.distance_to(Vector3(-27, 0, 82)) < 21.0:
			continue
		if absf(pos.z - 58.0) < 7.0:
			continue
		# v0.4.1: never on branch paths / trails caravans use.
		if absf(pos.z - 82.0) < 6.0 and pos.x > -32.0 and pos.x < 5.0:
			continue # Willowmere branch path
		if absf(pos.z - 19.0) < 5.0 and pos.x > -24.0 and pos.x < -2.0:
			continue # Stonepeak path
		if absf(pos.z + 76.0) < 5.0 and pos.x > 0.0 and pos.x < 20.0:
			continue # dungeon path
		if pos.x > 32.0 and pos.x < 74.0 and pos.z > 74.0 and pos.z < 118.0:
			continue
		if pos.x > -82.0 and pos.x < -42.0 and pos.z > 0.0 and pos.z < 36.0:
			continue
		if pos.distance_to(Vector3(-52, 0, 58)) < 16.0:
			continue
		if ground_height_at(pos) > 0.15:
			continue # no trunks buried in hill slopes
		tree_spots.append(pos)
	for pos in tree_spots:
		art._round_tree(nature, pos, rng.randf_range(0.85, 1.5))
	# Pine forest east of Willowmere.
	for i in 16:
		var pos := Vector3(rng.randf_range(24, 66), 0, rng.randf_range(84, 128))
		if pos.distance_to(Vector3(48, 0, 88)) < 13.0:
			continue
		if pos.distance_to(Vector3(56, 0, 112)) < 16.0:
			continue
		if ground_height_at(pos) > 0.15:
			continue
		art._cyl(nature, "PineTrunk", pos + Vector3(0, 1.2, 0), 0.26, 2.4,
			art._mat("bark", Vector3(2, 2, 1)), 0.18, Vector3.ZERO, 8, true)
		art._cyl(nature, "PineCanopy", pos + Vector3(0, 4.4, 0), 1.9, 5.2,
			art._mat("pine", Vector3(4, 4, 1), Color(0.34, 0.5, 0.38)),
			0.08, Vector3.ZERO, 10)
	# Extra grass/flowers across the new land (MultiMesh).
	var tuft_transforms: Array = []
	var tuft_colors: Array = []
	for i in 170:
		var pos := Vector3(rng.randf_range(-82, 82), 0.3, rng.randf_range(24, 190))
		if absf(pos.x) < 4.2 or absf(pos.z - 58.0) < 4.5:
			continue
		tuft_transforms.append(Transform3D(Basis.from_euler(Vector3(
			rng.randf_range(-0.14, 0.14), rng.randf_range(0, TAU), 0))
			.scaled(Vector3.ONE * rng.randf_range(0.8, 1.4)), pos))
		tuft_colors.append([Color(0.24, 0.42, 0.2), Color(0.32, 0.5, 0.24),
			Color(0.18, 0.36, 0.18)][i % 3])
	var tuft_mesh := CylinderMesh.new()
	tuft_mesh.top_radius = 0.03
	tuft_mesh.bottom_radius = 0.3
	tuft_mesh.height = 0.62
	tuft_mesh.radial_segments = 6
	var tuft_mat := StandardMaterial3D.new()
	tuft_mat.vertex_color_use_as_albedo = true
	tuft_mat.roughness = 0.95
	tuft_mesh.material = tuft_mat
	art._scatter(nature, "NorthGrassTufts", tuft_mesh, tuft_transforms, 2,
		tuft_colors)
	# Distant mountains closing the southern horizon behind spawn:
	# same wide irregular ridges as the northern ring (v0.3.1).
	for data in [[-120, 235, 40, 50], [-35, 255, 46, 62], [45, 250, 44, 58],
			[125, 225, 40, 48], [-145, 120, 38, 48], [145, 105, 38, 46]]:
		art._mountain(nature, Vector3(data[0], 0, data[1]),
			float(data[2]), float(data[3]))


func _spawn_road_enemies(world: Node3D) -> void:
	var enemy_scene := load("res://scenes/characters/enemy.tscn") as PackedScene
	if enemy_scene == null:
		return
	# [position, hp, damage, speed] — tougher nearer the capital.
	# FIXPASS 7: no monsters within 50 m of any gate (Emberford
	# (0,126)/(0,174), Willowmere (-8,82)/(-27,63), Capital
	# (0,24)). Goblins live at the deep-woods camps / forest.
	var spawns := [
		[Vector3(50, 0.2, 134), 55.0, 7.0, 3.3],   # east camp
		[Vector3(55, 0.2, 142), 55.0, 7.0, 3.3],   # east camp
		[Vector3(-62, 0.2, 102), 65.0, 9.0, 3.5],  # west camp
		[Vector3(-61, 0.2, 108), 65.0, 9.0, 3.5],  # west camp
		[Vector3(44, 0.2, 66), 70.0, 13.0, 3.6],    # east river woods
		[Vector3(62, 0.2, 124), 75.0, 14.0, 3.6],   # deep east forest
		[Vector3(-70, 0.2, 92), 80.0, 15.0, 3.7],   # deep west forest
		[Vector3(66, 0.2, 52), 80.0, 15.0, 3.7],    # hill-foot nest
		[Vector3(55, 0.2, 35), 90.0, 16.0, 3.8],    # capital woods camp
		[Vector3(61, 0.2, 42), 90.0, 16.0, 3.8],    # capital woods camp
	]
	for i in spawns.size():
		var data: Array = spawns[i]
		var enemy := enemy_scene.instantiate() as CharacterBody3D
		enemy.name = "RoadGoblin%d" % i
		enemy.position = data[0]
		enemy.set("max_hp", data[1])
		enemy.set("attack_damage", data[2])
		enemy.set("move_speed", data[3])
		world.add_child(enemy)


func _build_campfires_and_boards(world: Node3D) -> void:
	var campfire_scene := load("res://scenes/world/campfire.tscn") as PackedScene
	if campfire_scene != null:
		# campfire.tscn root carries NO script (main.tscn sets it
		# on its instance), so builder fires were inert: no
		# "campfires" group, no interact(), not sittable. Attach
		# the script before entering the tree so _ready registers
		# the group; the Interactor proximity fallback (5 m) then
		# covers every fire.
		var fire_data := [
			["CampfireWillowmere", Vector3(-24, 0, 86)],
			["CampfireCapital", Vector3(9, 0, 11)],
			["CampfireMeadow", Vector3(4, 0, -20)],
		]
		for data in fire_data:
			var fire := campfire_scene.instantiate()
			fire.name = String(data[0])
			var fire_pos: Vector3 = data[1]
			fire_pos.y = ground_height_at(fire_pos) + 0.02
			fire.position = fire_pos
			fire.set_script(load("res://scripts/world/campfire.gd"))
			world.add_child(fire)
			fire.add_to_group("campfires")
			for i in 3:
				var angle := TAU * float(i) / 3.0 + 0.5
				var log_seat := art._cyl(fire, "LogSeat",
					Vector3(cos(angle) * 1.9, 0.32, sin(angle) * 1.9),
					0.3, 1.9, art._mat("bark", Vector3(2, 1, 1)),
					-1.0, Vector3.ZERO, 10, true)
				log_seat.rotation = Vector3(deg_to_rad(90), 0, -angle)
				var seat_body := log_seat.get_meta(
					"collision_body") as Node3D
				if seat_body != null:
					seat_body.rotation = log_seat.rotation
	# Extra mission boards in Willowmere and the capital.
	for data in [[Vector3(-23.5, 0, 78), 160.0], [Vector3(-6, 0, 13), 195.0]]:
		var board := StaticBody3D.new()
		board.name = "MissionBoard"
		board.position = data[0]
		board.rotation.y = deg_to_rad(float(data[1]))
		board.set_script(load("res://scripts/world/mission_board.gd"))
		world.add_child(board)
		for side in [-1.0, 1.0]:
			art._cyl(board, "BoardPost", Vector3(side * 1.05, 1.0, 0), 0.1, 2.0,
				art._mat("wood_planks"), -1.0, Vector3.ZERO, 8, true)
		art._box(board, "BoardPanel", Vector3(0, 1.85, 0), Vector3(2.7, 1.8, 0.14),
			art._mat("wood_planks", Vector3(2, 1, 1)), true)
		art._box(board, "BoardRoof", Vector3(0, 2.95, 0), Vector3(3.1, 0.14, 0.85),
			art._mat("shingles", Vector3(4, 1, 1)), false,
			Vector3(deg_to_rad(10), 0, 0))
		for i in 6:
			art._box(board, "Parchment",
				Vector3(-0.85 + (i % 3) * 0.85, 2.25 - (i / 3) * 0.85, -0.1),
				Vector3(0.68, 0.72, 0.03), art._flat(Color(0.95, 0.89, 0.72)),
				false, Vector3.ZERO, false)
		art._label(board, "Missions", Vector3(0, 3.45, 0),
			Color(1, 0.9, 0.6), 0.009)


# ------------------------------------------------------------------
# v0.4 expansion: mushroom forest, mountain town, palisades,
# dungeon, wagons/patrols, terrain features
# ------------------------------------------------------------------

func _spawn_enemy(parent: Node, node_name: String, pos: Vector3,
		enemy_type: String, hp: float, damage: float, speed: float,
		scale_factor: float = 1.0) -> CharacterBody3D:
	var enemy_scene := load("res://scenes/characters/enemy.tscn") as PackedScene
	if enemy_scene == null:
		return null
	var enemy := enemy_scene.instantiate() as CharacterBody3D
	enemy.name = node_name
	enemy.position = pos
	enemy.scale = Vector3.ONE * scale_factor
	enemy.set("max_hp", hp)
	enemy.set("attack_damage", damage)
	enemy.set("move_speed", speed)
	if "enemy_type" in enemy:
		enemy.set("enemy_type", enemy_type)
	enemy.set_meta("enemy_type", enemy_type)
	parent.add_child(enemy)
	return enemy


func _set_patrol(npc: CharacterBody3D, points: Array) -> void:
	var packed := PackedVector3Array()
	for point in points:
		var snapped: Vector3 = point
		snapped.y = ground_height_at(snapped) + 0.02
		packed.append(snapped)
	npc.set("patrol_points", packed)
	npc.set_meta("patrol_points", packed)
	npc.set_meta("patrol", true)


func _pine(parent: Node, pos: Vector3, scale_factor: float = 1.0) -> void:
	art._cyl(parent, "PineTrunk", pos + Vector3(0, 1.2 * scale_factor, 0),
		0.26 * scale_factor, 2.4 * scale_factor,
		art._mat("bark", Vector3(2, 2, 1)), 0.18 * scale_factor,
		Vector3.ZERO, 8, true)
	art._cyl(parent, "PineCanopy", pos + Vector3(0, 4.4 * scale_factor, 0),
		1.9 * scale_factor, 5.2 * scale_factor,
		art._mat("pine", Vector3(4, 4, 1), Color(0.34, 0.5, 0.38)),
		0.08, Vector3.ZERO, 10)
	art._cyl(parent, "PineCanopyTop", pos + Vector3(0, 6.4 * scale_factor, 0),
		1.15 * scale_factor, 3.4 * scale_factor,
		art._mat("pine", Vector3(3, 3, 1), Color(0.28, 0.44, 0.34)),
		0.05, Vector3.ZERO, 10)


func _path_segments(parent: Node, points: Array, width: float,
		material: Material, node_name: String = "PathSegment") -> void:
	for i in points.size() - 1:
		var from_pos: Vector3 = points[i]
		var to_pos: Vector3 = points[i + 1]
		var mid := (from_pos + to_pos) * 0.5
		var length := from_pos.distance_to(to_pos)
		var yaw := atan2(-(to_pos.x - from_pos.x), -(to_pos.z - from_pos.z))
		art._box(parent, node_name, Vector3(mid.x, 0.015, mid.z),
			Vector3(width, 0.05, length + width * 0.5), material,
			false, Vector3(0, yaw, 0), false)


# ------------------------------------------------------------------
# Glowing Mushroom Forest — east of the road, x 34..72, z 76..116
# ------------------------------------------------------------------

func _giant_mushroom(parent: Node, pos: Vector3, scale_factor: float,
		cap_color: Color) -> void:
	var shroom := Node3D.new()
	shroom.name = "GiantMushroom"
	shroom.position = pos
	shroom.rotation.y = rng.randf_range(0, TAU)
	parent.add_child(shroom)
	var s := scale_factor
	art._cyl(shroom, "MushroomStem", Vector3(0, 2.3 * s, 0), 0.95 * s,
		4.6 * s, art._flat(Color(0.78, 0.72, 0.62), 0.05), 0.62 * s,
		Vector3.ZERO, 12, true)
	art._sphere(shroom, "MushroomCap", Vector3(0, 4.75 * s, 0), 2.7 * s,
		art._flat(cap_color, 0.28), Vector3(1, 0.46, 1))
	art._cyl(shroom, "MushroomGills", Vector3(0, 4.35 * s, 0), 2.15 * s,
		0.35 * s, art._flat(Color(0.66, 0.58, 0.7), 0.18), 1.5 * s,
		Vector3.ZERO, 14, false, false)
	for i in 7:
		var angle := rng.randf_range(0, TAU)
		var frac := rng.randf_range(0.15, 0.85)
		var spot_y := 4.75 * s + 1.24 * s * sqrt(maxf(0.0, 1.0 - frac * frac))
		art._sphere(shroom, "CapSpot",
			Vector3(cos(angle) * 2.7 * s * frac, spot_y,
				sin(angle) * 2.7 * s * frac),
			rng.randf_range(0.28, 0.5) * s,
			art._flat(Color(0.92, 0.9, 0.86), 0.15), Vector3(1, 0.4, 1), false)


func _face_tree(parent: Node, pos: Vector3, yaw: float) -> void:
	var tree := Node3D.new()
	tree.name = "AncientFaceTree"
	tree.position = pos
	tree.rotation.y = yaw
	parent.add_child(tree)
	art._cyl(tree, "FaceTrunk", Vector3(0, 2.6, 0), 0.78, 5.2,
		art._mat("bark", Vector3(3, 4, 1), Color(0.4, 0.33, 0.27)),
		0.5, Vector3.ZERO, 10, true)
	for root_i in 4:
		var angle := TAU * float(root_i) / 4.0 + 0.4
		art._sphere(tree, "TreeRoot",
			Vector3(cos(angle) * 0.85, 0.28, sin(angle) * 0.85), 0.42,
			art._mat("bark", Vector3(2, 1, 1)), Vector3(1.3, 0.55, 0.8))
	var canopy := art._mat("pine", Vector3(4, 4, 1),
		Color(0.3, 0.46, 0.35))
	art._cyl(tree, "FaceCanopy", Vector3(0, 6.6, 0), 2.6, 3.6, canopy,
		0.7, Vector3.ZERO, 10)
	art._cyl(tree, "FaceCanopySide", Vector3(1.6, 5.6, 0.4), 1.6, 2.4,
		canopy, 0.5, Vector3.ZERO, 9)
	art._cyl(tree, "FaceCanopySide", Vector3(-1.55, 5.7, -0.3), 1.5, 2.3,
		canopy, 0.45, Vector3.ZERO, 9)
	art._cyl(tree, "FaceCanopyTop", Vector3(0, 8.4, 0), 1.5, 2.6, canopy,
		0.12, Vector3.ZERO, 9)
	# Face on the local -Z side: glowing eyes, brows, knothole mouth.
	for side in [-1.0, 1.0]:
		art._sphere(tree, "TreeEye", Vector3(side * 0.34, 3.7, -0.68), 0.21,
			art._flat(Color(1, 0.95, 0.8), 1.4), Vector3.ONE, false)
		art._sphere(tree, "TreePupil", Vector3(side * 0.34, 3.7, -0.86), 0.1,
			art._flat(Color(0.08, 0.05, 0.12)), Vector3.ONE, false)
		art._box(tree, "TreeBrow", Vector3(side * 0.36, 4.12, -0.66),
			Vector3(0.55, 0.13, 0.14), art._flat(Color(0.24, 0.16, 0.1)),
			false, Vector3(0, 0, side * deg_to_rad(-16)), false)
	art._sphere(tree, "TreeMouth", Vector3(0, 2.75, -0.7), 0.34,
		art._flat(Color(0.1, 0.06, 0.14), 0.4), Vector3(0.75, 1.15, 0.4), false)
	art._sphere(tree, "TreeNose", Vector3(0, 3.2, -0.82), 0.17,
		art._mat("bark", Vector3(1, 1, 1)), Vector3(0.8, 1.3, 0.8), false)


func _build_mushroom_forest(world: Node3D) -> void:
	var forest := Node3D.new()
	forest.name = "MushroomForest"
	world.add_child(forest)
	# Violet-tinted forest floor.
	art._cyl(forest, "MushroomForestFloor", Vector3(53, -0.01, 96), 23.0, 0.04,
		art._mat("grass", Vector3(16, 16, 1), Color(0.55, 0.58, 0.72)),
		-1.0, Vector3.ZERO, 30, false, false)
	# Orange-lit winding path from the north road into the forest.
	var path_points := [Vector3(4, 0, 96), Vector3(12, 0, 93),
		Vector3(20, 0, 98), Vector3(28, 0, 93), Vector3(36, 0, 97),
		Vector3(43, 0, 91), Vector3(48, 0, 88)]
	_path_segments(forest, path_points, 3.2,
		art._mat("dirt_road", Vector3(3, 8, 1), Color(0.96, 0.78, 0.58)),
		"MushroomPath")
	for i in path_points.size() - 1:
		var from_pos: Vector3 = path_points[i]
		var to_pos: Vector3 = path_points[i + 1]
		for step in 3:
			var t := (float(step) + 0.5) / 3.0
			var pos := from_pos.lerp(to_pos, t)
			var side := Vector3(-(to_pos.z - from_pos.z), 0,
				to_pos.x - from_pos.x).normalized()
			for sign_value in [-1.0, 1.0]:
				art._sphere(forest, "PathGlowStone",
					pos + side * sign_value * 1.85 + Vector3(0, 0.22, 0),
					0.24, art._flat(Color(1.0, 0.55, 0.16), 1.6),
					Vector3(1, 0.7, 1), false)
	_signpost(forest, Vector3(5.2, 0, 92.4),
		["Glowing Mushroom Forest →", "↑ Willowmere"])
	# Giant glowing spotted mushrooms (kept clear of the outpost,
	# the path and the eastern overlook plateau).
	var cap_colors := [Color(0.42, 0.3, 0.62), Color(0.5, 0.3, 0.48),
		Color(0.36, 0.34, 0.6), Color(0.46, 0.32, 0.58)]
	var giants := [[38, 106, 1.25], [68, 96, 1.45], [38, 84, 1.1],
		[64, 82, 1.3], [70, 112, 1.2], [36, 98, 0.95], [60, 90, 1.0],
		[44, 114, 1.05], [54, 102, 0.85]]
	for i in giants.size():
		var data: Array = giants[i]
		_giant_mushroom(forest, Vector3(data[0], 0, data[1]),
			float(data[2]), cap_colors[i % cap_colors.size()])
	# Ancient face trees watching the path.
	_face_tree(forest, Vector3(33, 0, 90), deg_to_rad(-70))
	_face_tree(forest, Vector3(46, 0, 101), deg_to_rad(160))
	_face_tree(forest, Vector3(63, 0, 107), deg_to_rad(-110))
	_face_tree(forest, Vector3(57, 0, 79), deg_to_rad(35))
	# Small glowing mushrooms + blue glowing flowers (MultiMesh).
	var stem_transforms: Array = []
	var cap_transforms: Array = []
	var cap_colors_small: Array = []
	var flower_transforms: Array = []
	var flower_colors: Array = []
	for i in 110:
		var pos := Vector3(rng.randf_range(34, 72), 0, rng.randf_range(76, 116))
		if pos.distance_to(Vector3(48, 0, 88)) < 8.5:
			continue
		var s := rng.randf_range(0.7, 1.7)
		var basis := Basis.from_euler(Vector3(0, rng.randf_range(0, TAU), 0))
		stem_transforms.append(Transform3D(
			basis.scaled(Vector3(s, s, s)), pos + Vector3(0, 0.35 * s, 0)))
		cap_transforms.append(Transform3D(
			basis.scaled(Vector3(s, s * 0.55, s)), pos + Vector3(0, 0.78 * s, 0)))
		cap_colors_small.append([Color(0.38, 0.3, 0.56), Color(0.3, 0.38, 0.56),
			Color(0.44, 0.32, 0.5), Color(0.3, 0.48, 0.47)][i % 4])
	for i in 130:
		var pos := Vector3(rng.randf_range(34, 72), 0.32, rng.randf_range(76, 116))
		if pos.distance_to(Vector3(48, 0, 88)) < 7.5:
			continue
		flower_transforms.append(Transform3D(Basis.from_euler(
			Vector3(0, rng.randf_range(0, TAU), 0)).scaled(
			Vector3.ONE * rng.randf_range(0.8, 1.5)), pos))
		flower_colors.append([Color(0.3, 0.48, 0.78), Color(0.36, 0.68, 0.78),
			Color(0.5, 0.4, 0.78)][i % 3])
	var glow_mat := StandardMaterial3D.new()
	glow_mat.vertex_color_use_as_albedo = true
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.09
	stem_mesh.bottom_radius = 0.14
	stem_mesh.height = 0.7
	stem_mesh.radial_segments = 7
	var stem_mat := StandardMaterial3D.new()
	stem_mat.albedo_color = Color(0.94, 0.88, 0.76)
	stem_mesh.material = stem_mat
	art._scatter(forest, "SmallMushroomStems", stem_mesh, stem_transforms, 2)
	var cap_mesh := SphereMesh.new()
	cap_mesh.radius = 0.38
	cap_mesh.height = 0.76
	cap_mesh.radial_segments = 10
	cap_mesh.rings = 6
	cap_mesh.material = glow_mat
	art._scatter(forest, "SmallMushroomCaps", cap_mesh, cap_transforms, 2,
		cap_colors_small)
	var flower_mesh := SphereMesh.new()
	flower_mesh.radius = 0.17
	flower_mesh.height = 0.34
	flower_mesh.radial_segments = 8
	flower_mesh.rings = 5
	flower_mesh.material = glow_mat
	art._scatter(forest, "GlowFlowers", flower_mesh, flower_transforms, 2,
		flower_colors)
	# Purple/blue ambience (tier 2, three lights max).
	art._torch_light(forest, Vector3(48, 4.5, 102),
		Color(0.55, 0.42, 0.85), 0.65, 15.0, 2)
	art._torch_light(forest, Vector3(62, 4.5, 90),
		Color(0.38, 0.52, 0.85), 0.6, 14.0, 2)
	art._torch_light(forest, Vector3(39, 4.0, 91),
		Color(0.62, 0.45, 0.85), 0.55, 13.0, 2)
	# Monster camp in the east of the forest.
	_camp(forest, Vector3(70, 0, 108))
	art._label(forest, "Glowing Mushroom Forest", Vector3(53, 9.5, 98),
		Color(0.85, 0.72, 1), 0.009)
	# --- Outpost hamlet at (48, 88): purple roofs, sage, guard ---
	var outpost := Node3D.new()
	outpost.name = "MushroomOutpost"
	forest.add_child(outpost)
	art._cyl(outpost, "OutpostPlaza", Vector3(48, 0.01, 88), 8.5, 0.04,
		art._mat("dirt_road", Vector3(7, 7, 1), Color(0.88, 0.78, 0.66)),
		-1.0, Vector3.ZERO, 24, false, false)
	_house(outpost, Vector3(40.5, 0, 91), deg_to_rad(-90), 5.2, 4.6,
		Color(0.96, 0.92, 1.0), Color(0.45, 0.32, 0.62), "Spore Cottage")
	_house(outpost, Vector3(55.5, 0, 91), deg_to_rad(90), 5.2, 4.6,
		Color(0.9, 0.87, 0.92), Color(0.52, 0.36, 0.66))
	_house(outpost, Vector3(48, 0, 79.5), deg_to_rad(180), 5.6, 4.8,
		Color(0.97, 0.93, 0.9), Color(0.42, 0.38, 0.64), "Sage's Hut")
	# Fire pit at the plaza heart.
	art._cyl(outpost, "OutpostFirePit", Vector3(48, 0.24, 88), 0.95, 0.48,
		art._mat("rock", Vector3(3, 1, 1)), 0.78, Vector3.ZERO, 12, true)
	art._flame(outpost, Vector3(48, 0.95, 88), 1.0, Color(1.0, 0.6, 0.25))
	art._torch_light(outpost, Vector3(48, 1.6, 88),
		Color(1.0, 0.62, 0.32), 1.1, 11.0, 2)
	for i in 3:
		var angle := TAU * float(i) / 3.0 + 0.4
		var log_seat := art._cyl(outpost, "LogSeat",
			Vector3(48 + cos(angle) * 2.0, 0.32, 88 + sin(angle) * 2.0),
			0.3, 1.9, art._mat("bark", Vector3(2, 1, 1)),
			-1.0, Vector3.ZERO, 10, true)
		log_seat.rotation = Vector3(deg_to_rad(90), 0, -angle)
		var seat_body := log_seat.get_meta("collision_body") as Node3D
		if seat_body != null:
			seat_body.rotation = log_seat.rotation
	_stall(outpost, Vector3(52.8, 0, 84.2), deg_to_rad(-140),
		Color(0.5, 0.38, 0.72), "Spore & Magic")
	for i in 4:
		art._sphere(outpost, "GlowPotion",
			Vector3(52.2 + (i % 2) * 0.7, 2.05, 83.6 + (i / 2) * 0.7),
			0.17, art._flat([Color(0.7, 0.4, 1.0), Color(0.35, 0.75, 1.0)][i % 2],
				1.2), Vector3(0.85, 1.25, 0.85), false)
	_signpost(outpost, Vector3(45.2, 0, 84.6),
		["Mushroom Outpost", "← North Road"])
	_npc(outpost, "MushroomSage", Vector3(50.6, 0.2, 85.6), deg_to_rad(-140),
		"Mushroom Sage",
		["The caps hum tonight, {name}. Spores for potions, crystals for coin — magic for the brave.",
			"Imps nest by the big caps and a cursed tree walks the east edge. Take a tonic before you wander."],
		"alchemist", "magic")
	_npc(outpost, "ForestGuard", Vector3(45.4, 0.2, 91.8), deg_to_rad(90),
		"Forest Guard",
		["Stay on the orange-lit path after dark, {name}. The forest glows, but it bites.",
			"The Sage's hut is south of the fire. I'll keep the imps from the plaza."],
		"guard")
	# Forest monsters.
	var imps := [Vector3(72, 0.2, 80), Vector3(70, 0.2, 98),
		Vector3(70, 0.2, 104), Vector3(64, 0.2, 114)]
	for i in imps.size():
		_spawn_enemy(forest, "ForestImp%d" % i, imps[i], "imp",
			45.0, 11.0, 4.6, 0.82)
	_spawn_enemy(forest, "SporeBrute0", Vector3(68, 0.2, 106),
		"spore_brute", 170.0, 20.0, 2.4, 1.38)
	_spawn_enemy(forest, "SporeBrute1", Vector3(70, 0.2, 104),
		"spore_brute", 170.0, 20.0, 2.4, 1.38)
	_spawn_enemy(forest, "CursedTree", Vector3(70, 0.2, 84),
		"cursed_tree", 220.0, 18.0, 1.8, 1.62)



# ------------------------------------------------------------------
# Stonepeak — terraced mountain town west-northwest, (-58, 18)
# (terraces stop at x=-50 so they clear the throne hall, x>=-48.7)
# ------------------------------------------------------------------

func _build_mountain_town(world: Node3D) -> void:
	var town := Node3D.new()
	town.name = "StonepeakTown"
	world.add_child(town)
	# Path west from the capital road, north of the throne hall.
	_path_segments(town, [Vector3(-6, 0, 19), Vector3(-20, 0, 19.5),
		Vector3(-34, 0, 18.5), Vector3(-49, 0, 18)], 3.8,
		art._mat("cobble", Vector3(10, 2, 1), Color(0.82, 0.76, 0.66)),
		"StonepeakPath")
	_signpost(town, Vector3(-46, 0, 21.6),
		["← Stonepeak Town", "Capital →"])
	# Three stone terraces rising to the west.
	var terrace_stone := art._mat("castle_stone", Vector3(12, 2, 1),
		Color(0.74, 0.7, 0.64))
	art._box(town, "TerraceLow", Vector3(-64, 0.3, 18), Vector3(28, 0.6, 24),
		terrace_stone, true)
	art._box(town, "TerraceMid", Vector3(-67, 0.7, 18), Vector3(20, 1.4, 21),
		terrace_stone, true)
	art._box(town, "TerraceHigh", Vector3(-71, 1.1, 18), Vector3(14, 2.2, 16),
		terrace_stone, true)
	# Steps up each terrace edge (east side, on the path line z=18).
	# Step visuals only (tops follow the ramps); the ramp
	# colliders below are the walkable surface. Solid steps
	# poked through the ramps and blocked the climb.
	art._box(town, "TerraceStep", Vector3(-49.2, 0.05, 18), Vector3(1.6, 0.1, 5),
		terrace_stone)
	art._box(town, "TerraceStep", Vector3(-56.4, 0.35, 18), Vector3(1.4, 0.7, 4.6),
		terrace_stone)
	art._box(town, "TerraceStep", Vector3(-63.4, 0.75, 18), Vector3(1.4, 1.5, 4.6),
		terrace_stone)
	# Smooth ramps over each terrace lip (rising toward -X).
	# Each ramp surface reaches the terrace top BEFORE the
	# terrace east face (x=-50/-57/-64): the old short ramps
	# were still 0.18 m below the top at the face, so the
	# capsule hit the vertical terrace wall mid-ramp and stuck.
	art._ramp_collision(town, "TerraceRampLow", Vector3(-48.4, 0.21, 18),
		Vector3(4.1, 0.25, 4.6), Vector3(0, 0, -atan2(0.67, 4.0)))
	art._ramp_collision(town, "TerraceRampMid", Vector3(-55.4, 0.93, 18),
		Vector3(4.1, 0.25, 4.6), Vector3(0, 0, -atan2(0.89, 4.0)))
	art._ramp_collision(town, "TerraceRampHigh", Vector3(-62.4, 1.73, 18),
		Vector3(4.1, 0.25, 4.6), Vector3(0, 0, -atan2(0.89, 4.0)))
	# Stone houses, grey walls, blue/grey roofs.
	var stone_wall := Color(0.78, 0.8, 0.86)
	var blue_roof := Color(0.36, 0.46, 0.66)
	var grey_roof := Color(0.5, 0.54, 0.62)
	_house(town, Vector3(-71, 2.2, 13.3), deg_to_rad(-90), 6.2, 5.4,
		stone_wall, blue_roof, "Stonepeak Inn")
	_house(town, Vector3(-71, 2.2, 22.7), deg_to_rad(-90), 5.8, 5.0,
		Color(0.82, 0.84, 0.88), grey_roof)
	_house(town, Vector3(-60, 1.4, 10.5), deg_to_rad(180), 5.8, 5.0,
		stone_wall, blue_roof)
	_house(town, Vector3(-60, 1.4, 25.5), 0.0, 5.8, 5.0,
		Color(0.8, 0.82, 0.9), grey_roof, "Stonepeak Stores")
	_house(town, Vector3(-53.5, 0.6, 10.5), deg_to_rad(180), 5.4, 4.8,
		Color(0.84, 0.85, 0.88), blue_roof)
	_house(town, Vector3(-53.5, 0.6, 25.5), 0.0, 5.4, 4.8,
		stone_wall, grey_roof)
	# Blacksmith stall + forge on the low terrace.
	# Stall south of the ramp corridor (z=18 must stay clear
	# from the low ramp through to the high terrace).
	_stall(town, Vector3(-52.5, 0.6, 23), deg_to_rad(-90),
		Color(0.42, 0.5, 0.72), "Stonepeak Smithy")
	art._box(town, "StonepeakForge", Vector3(-55.2, 1.35, 15.2),
		Vector3(1.6, 1.5, 1.3), art._mat("stone_brick", Vector3(2, 2, 1)), true)
	art._box(town, "StonepeakForgeFire", Vector3(-55.2, 1.7, 14.5),
		Vector3(1.0, 0.65, 0.12), art._flat(Color(1.0, 0.45, 0.12), 2.2),
		false, Vector3.ZERO, false)
	art._flame(town, Vector3(-55.2, 2.35, 15.2), 0.85, Color(1.0, 0.55, 0.18))
	art._box(town, "StonepeakAnvil", Vector3(-54.6, 1.2, 20.8),
		Vector3(1.1, 0.42, 0.5), art._flat(Color(0.22, 0.23, 0.28)), true)
	_lamp(town, Vector3(-51, 0.6, 14.5))
	_lamp(town, Vector3(-58.5, 1.4, 15), true)
	_lamp(town, Vector3(-66, 2.2, 15))
	_lamp(town, Vector3(-51, 0.6, 21.5))
	art._label(town, "Stonepeak Town", Vector3(-62, 10.5, 18),
		Color(0.85, 0.9, 1), 0.009)
	# Pines around the terraces + a cliff backdrop to the west.
	for pine_pos in [Vector3(-80, 0, 8), Vector3(-80, 0, 28),
			Vector3(-66, 0, 2), Vector3(-58, 0, 33), Vector3(-52, 0, 2.5),
			Vector3(-74, 0, 32), Vector3(-46, 0, 28), Vector3(-44, 0, 14.5),
			Vector3(-82, 0, 18), Vector3(-60, 0, 34.5)]:
		_pine(town, pine_pos, rng.randf_range(0.95, 1.45))
	art._sphere(town, "StonepeakCliff", Vector3(-86, 3.5, 18), 11.0,
		art._mat("rock", Vector3(8, 6, 1), Color(0.62, 0.68, 0.85)),
		Vector3(0.75, 1.05, 1.5), false)
	art._sphere_collision(town, "StonepeakCliffBody", Vector3(-86, 3.5, 18),
		11.0, Vector3(0.75, 1.05, 1.5))
	art._sphere(town, "StonepeakCliffSnow", Vector3(-86, 13.2, 18), 5.2,
		art._flat(Color(0.95, 0.96, 1.0)), Vector3(0.8, 0.42, 1.5), false)
	# People: innkeeper (general shop), blacksmith, two guards.
	_npc(town, "StonepeakInnkeeper", Vector3(-67.2, 2.4, 15.2),
		deg_to_rad(-90), "Innkeeper Greta",
		["Stonepeak welcomes you, {name}. Thin air, thick stew, warm beds.",
			"I sell travelling goods too — the capital road is long from up here."],
		"innkeeper", "general")
	_npc(town, "StonepeakSmith", Vector3(-50.8, 0.8, 23), deg_to_rad(90),
		"Smith Haldor",
		["Mountain iron, {name}. It holds an edge through goblin, imp and worse.",
			"Blades and armor, forged right here on the terrace."],
		"blacksmith", "blacksmith")
	_npc(town, "StonepeakGuard0", Vector3(-50.8, 0.8, 15.4), deg_to_rad(-90),
		"Stonepeak Guard",
		["Road's clear to the capital, {name}. Mind the steps on your way up."],
		"guard")
	_npc(town, "StonepeakGuard1", Vector3(-50.8, 0.8, 20.6), deg_to_rad(-90),
		"Stonepeak Guard",
		["We watch the east path. Nothing climbs to Stonepeak uninvited."],
		"guard")


# ------------------------------------------------------------------
# Palisades — Emberford (r24) and Willowmere (r19)
# ------------------------------------------------------------------

func _palisade_ring(parent: Node, center: Vector3, radius: float,
		spacing: float, gaps: Array) -> Array:
	# gaps: Array of [angle_center, half_width_m] openings in the ring.
	var wood := art._mat("wood_planks", Vector3(1, 3, 1), Color(0.82, 0.68, 0.5))
	var count := int(TAU * radius / spacing)
	var placed: Array = []
	var post_transforms: Array = []
	for i in count:
		var angle := TAU * float(i) / float(count)
		var in_gap := false
		for gap in gaps:
			var diff := absf(wrapf(angle - float(gap[0]), -PI, PI))
			if diff * radius < float(gap[1]):
				in_gap = true
		if in_gap:
			continue
		var pos := center + Vector3(cos(angle) * radius, 0, sin(angle) * radius)
		var height := 3.1 + 0.35 * sin(float(i) * 2.7)
		post_transforms.append(Transform3D(
			Basis(Vector3.UP, -angle).scaled(Vector3(1, height, 1)),
			pos + Vector3(0, height * 0.5, 0)))
		placed.append([i, pos])
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.07
	post_mesh.bottom_radius = 0.27
	post_mesh.height = 1.0
	post_mesh.radial_segments = 8
	post_mesh.material = wood
	var post_mm := MultiMesh.new()
	post_mm.transform_format = MultiMesh.TRANSFORM_3D
	post_mm.mesh = post_mesh
	post_mm.instance_count = post_transforms.size()
	for i in post_transforms.size():
		post_mm.set_instance_transform(i, post_transforms[i])
	var post_mmi := MultiMeshInstance3D.new()
	post_mmi.name = "PalisadePosts"
	post_mmi.multimesh = post_mm
	post_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	post_mmi.custom_aabb = AABB(center + Vector3(-radius - 2, -1,
		-radius - 2), Vector3(radius * 2 + 4, 6, radius * 2 + 4))
	post_mmi.visibility_range_end = 85.0
	post_mmi.visibility_range_end_margin = 10.0
	parent.add_child(post_mmi)
	# Two horizontal rails, chord segments every 3 posts (skip gaps).
	for rail_y in [1.05, 2.25]:
		for k in placed.size():
			var here: Array = placed[k]
			var next: Array = placed[(k + 3) % placed.size()]
			if int(next[0]) - int(here[0]) != 3 and not (
					k + 3 >= placed.size() and int(next[0]) + count
					- int(here[0]) == 3):
				continue
			var from_pos: Vector3 = here[1]
			var to_pos: Vector3 = next[1]
			var mid := (from_pos + to_pos) * 0.5
			var length := from_pos.distance_to(to_pos)
			var yaw := atan2(-(to_pos.x - from_pos.x), -(to_pos.z - from_pos.z))
			# Solid: this chord wall is what actually seals the
			# ring between posts; gate gaps skip segments above.
			art._box(parent, "PalisadeRail", mid + Vector3(0, rail_y, 0),
				Vector3(0.22, 0.55, length), wood, true, Vector3(0, yaw, 0))
	return placed


func _gate_towers(parent: Node, left: Vector3, right: Vector3,
		sign_text: String, sign_pos: Vector3) -> void:
	var wood := art._mat("wood_planks", Vector3(3, 4, 1), Color(0.78, 0.62, 0.45))
	for tower_pos in [left, right]:
		art._cyl(parent, "GateTowerPlinth", tower_pos + Vector3(0, 0.0, 0),
			1.9, 0.8, art._mat("castle_stone", Vector3(3, 1, 1),
			Color(0.72, 0.68, 0.6)), 1.75, Vector3.ZERO, 12, true)
		art._cyl(parent, "GateTower", tower_pos + Vector3(0, 2.75, 0), 1.55, 5.5,
			wood, 1.35, Vector3.ZERO, 12, true)
		art._cyl(parent, "GateTowerRoof", tower_pos + Vector3(0, 6.4, 0),
			2.05, 1.9, art._mat("shingles", Vector3(5, 2, 1),
				Color(0.55, 0.42, 0.35)), 0.08, Vector3.ZERO, 10)
		art._box(parent, "GateTowerWindow", tower_pos + Vector3(0, 4.3, 0),
			Vector3(0.55, 0.8, 3.2),
			art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.7),
			false, Vector3.ZERO, false)
	var mid := (left + right) * 0.5
	var span := left.distance_to(right)
	var yaw := atan2(-(right.x - left.x), -(right.z - left.z))
	art._box(parent, "GateArch", mid + Vector3(0, 5.35, 0),
		Vector3(0.55, 0.65, span + 1.6), wood, true, Vector3(0, yaw, 0))
	art._label(parent, sign_text, sign_pos, Color(1, 0.92, 0.7), 0.0085)


func _build_palisades(world: Node3D) -> void:
	# Emberford: north gate (z=126) + south gate (z=174), x -3..3.
	var ember := Node3D.new()
	ember.name = "EmberfordPalisade"
	world.add_child(ember)
	_palisade_ring(ember, Vector3(0, 0, 150), 24.0, 2.2,
		[[-PI / 2.0, 3.6], [PI / 2.0, 3.6]])
	_gate_towers(ember, Vector3(-4.4, 0, 126), Vector3(4.4, 0, 126),
		"Emberford — Safe Zone", Vector3(0, 6.6, 126))
	_gate_towers(ember, Vector3(-4.4, 0, 174), Vector3(4.4, 0, 174),
		"Emberford", Vector3(0, 6.6, 174))
	art._torch_light(ember, Vector3(0, 4.6, 126),
		Color(1.0, 0.72, 0.42), 1.05, 12.0, 1)
	_npc(ember, "EmberfordGateGuard0", Vector3(-2.9, 0.2, 128.6), 0.0,
		"Emberford Guard",
		["Safe inside the palisade, {name}. The nearest goblin camp is deep in the east woods, far from our gate."],
		"guard")
	_npc(ember, "EmberfordGateGuard1", Vector3(2.9, 0.2, 128.6), 0.0,
		"Emberford Guard",
		["North road leads to Willowmere and the capital. Travel well, {name}."],
		"guard")
	# Willowmere: east gate onto the branch path + a small north
	# opening so the fishing dock stays reachable.
	var willow := Node3D.new()
	willow.name = "WillowmerePalisade"
	world.add_child(willow)
	_palisade_ring(willow, Vector3(-27, 0, 82), 19.0, 2.4,
		[[0.0, 3.4], [-PI / 2.0, 2.8]])
	_gate_towers(willow, Vector3(-8, 0, 77.8), Vector3(-8, 0, 86.2),
		"Willowmere", Vector3(-8, 6.6, 82))
	_npc(willow, "WillowmereGateGuard", Vector3(-10.5, 0.2, 82),
		deg_to_rad(90), "Willowmere Guard",
		["Welcome to Willowmere, {name}. Dock's through the north gap."],
		"guard")



# ------------------------------------------------------------------
# Torchlit Stone Dungeon east of the fortress, center (38, -92).
# Entrance is in the south wall (x 26..30): the fortress east wall
# (x=22) blocks a west entrance. Princess Elia's cell is the east end.
# ------------------------------------------------------------------

func _build_dungeon(world: Node3D) -> void:
	var dungeon := Node3D.new()
	dungeon.name = "StoneDungeon"
	world.add_child(dungeon)
	var stone := art._mat("stone_brick", Vector3(10, 3, 1),
		Color(0.72, 0.74, 0.85))
	var dark_stone := art._mat("castle_stone", Vector3(10, 2, 1),
		Color(0.6, 0.62, 0.75))
	# Path from the fortress road, around the south side.
	_path_segments(dungeon, [Vector3(4, 0, -76), Vector3(16, 0, -76),
		Vector3(28, 0, -76), Vector3(28, 0, -84)], 3.6,
		art._mat("cobble", Vector3(8, 2, 1), Color(0.75, 0.76, 0.85)),
		"DungeonPath")
	_signpost(dungeon, Vector3(6, 0, -73.4),
		["Stone Dungeon →", "Dark Fortress ↑"])
	# Floor + red carpet runner.
	art._box(dungeon, "DungeonFloor", Vector3(38, 0.1, -92),
		Vector3(30, 0.2, 14), dark_stone, true)
	art._box(dungeon, "DungeonCarpet", Vector3(35, 0.215, -92),
		Vector3(22, 0.03, 3.0), art._mat("carpet", Vector3(10, 1, 1)),
		false, Vector3.ZERO, false)
	# Walls (solid): north, east, west full; south with entrance gap.
	art._box(dungeon, "DungeonWallNorth", Vector3(38, 2.5, -99),
		Vector3(30, 5, 1), stone, true)
	art._box(dungeon, "DungeonWallEast", Vector3(53, 2.5, -92),
		Vector3(1, 5, 15), stone, true)
	art._box(dungeon, "DungeonWallWest", Vector3(23, 2.5, -92),
		Vector3(1, 5, 15), stone, true)
	art._box(dungeon, "DungeonWallSouthW", Vector3(24.5, 2.5, -85),
		Vector3(3, 5, 1), stone, true)
	art._box(dungeon, "DungeonWallSouthE", Vector3(41.5, 2.5, -85),
		Vector3(23, 5, 1), stone, true)
	for skirt in [[Vector3(38, 0.12, -99.35), Vector3(30.6, 0.85, 0.7)],
			[Vector3(53.35, 0.12, -92), Vector3(0.7, 0.85, 15.6)],
			[Vector3(22.65, 0.12, -92), Vector3(0.7, 0.85, 15.6)],
			[Vector3(24.5, 0.12, -84.65), Vector3(3.4, 0.85, 0.7)],
			[Vector3(41.5, 0.12, -84.65), Vector3(23.4, 0.85, 0.7)]]:
		art._box(dungeon, "DungeonSkirting", skirt[0], skirt[1],
			dark_stone, true)
	art._box(dungeon, "DungeonEntranceLintel", Vector3(28, 4.4, -85),
		Vector3(4.4, 1.2, 1.1), stone, true)
	# Partial roof slabs + beams (centre strip open for light/camera).
	for side in [-1.0, 1.0]:
		art._box(dungeon, "DungeonRoofSlab",
			Vector3(38, 5.3, -92 + side * 5.2), Vector3(30, 0.4, 3.8),
			dark_stone, true)
	for beam_x in [26, 32, 38, 44, 50]:
		art._box(dungeon, "DungeonBeam", Vector3(beam_x, 5.15, -92),
			Vector3(0.55, 0.5, 14),
			art._mat("wood_planks", Vector3(1, 6, 1), Color(0.6, 0.48, 0.36)),
			true)
	# Entrance arch + torches outside the south door.
	for side in [-1.0, 1.0]:
		art._cyl(dungeon, "EntrancePillar", Vector3(28 + side * 2.6, 2.4, -83.6),
			0.55, 4.8, dark_stone, 0.45, Vector3.ZERO, 12, true)
		art._cyl(dungeon, "EntranceTorch", Vector3(28 + side * 2.6, 3.6, -82.8),
			0.07, 1.0, art._mat("bark"), -1.0,
			Vector3(deg_to_rad(18), 0, 0), 8)
		art._flame(dungeon, Vector3(28 + side * 2.6, 4.35, -82.6), 0.9,
			Color(1.0, 0.6, 0.24))
	art._box(dungeon, "EntranceArch", Vector3(28, 5.15, -83.6),
		Vector3(6.6, 0.7, 1.1), dark_stone, true)
	art._label(dungeon, "Stone Dungeon", Vector3(28, 6.3, -83.6),
		Color(1, 0.82, 0.6), 0.009)
	# Pillars, braziers, banners, wall torches.
	for pillar_x in [28, 34, 40]:
		for side in [-1.0, 1.0]:
			art._cyl(dungeon, "DungeonPillar",
				Vector3(pillar_x, 2.5, -92 + side * 4.6), 0.55, 5.0,
				dark_stone, 0.48, Vector3.ZERO, 12, true)
			art._box(dungeon, "PillarCapital",
				Vector3(pillar_x, 4.85, -92 + side * 4.6),
				Vector3(1.35, 0.4, 1.35), stone)
	for brazier_pos in [Vector3(31, 0, -88.2), Vector3(31, 0, -95.8),
			Vector3(41, 0, -88.2), Vector3(41, 0, -95.8)]:
		art._cyl(dungeon, "BrazierStand", brazier_pos + Vector3(0, 0.55, 0),
			0.16, 1.1, art._flat(Color(0.2, 0.2, 0.24)), -1.0,
			Vector3.ZERO, 8, true)
		art._cyl(dungeon, "BrazierBowl", brazier_pos + Vector3(0, 1.25, 0),
			0.62, 0.45, art._flat(Color(0.28, 0.24, 0.22)), 0.3,
			Vector3.ZERO, 12, true)
		art._flame(dungeon, brazier_pos + Vector3(0, 1.85, 0), 1.15,
			Color(1.0, 0.58, 0.22))
	art._torch_light(dungeon, Vector3(32, 3.2, -92),
		Color(1.0, 0.62, 0.3), 1.35, 15.0, 1)
	art._torch_light(dungeon, Vector3(45, 3.2, -92),
		Color(1.0, 0.58, 0.28), 1.25, 14.0, 1)
	art._banner(dungeon, Vector3(34, 4.1, -98.35), 0.0, false, 1.1)
	art._banner(dungeon, Vector3(40, 4.1, -85.65), PI, false, 1.1)
	for torch_x in [26, 37]:
		art._cyl(dungeon, "WallTorch", Vector3(torch_x, 3.1, -98.3), 0.07, 1.0,
			art._mat("bark"), -1.0, Vector3(deg_to_rad(-20), 0, 0), 8)
		art._flame(dungeon, Vector3(torch_x, 3.85, -98.05), 0.85,
			Color(1.0, 0.62, 0.25))
	# Crates, barrels, a weapon rack for dungeon dressing.
	for crate_pos in [Vector3(25.5, 0.7, -96.5), Vector3(26.8, 0.7, -96.8),
			Vector3(26.1, 2.05, -96.6)]:
		art._box(dungeon, "DungeonCrate", crate_pos, Vector3(1.3, 1.3, 1.3),
			art._mat("wood_planks", Vector3(2, 2, 1)), true,
			Vector3(0, rng.randf_range(-0.3, 0.3), 0))
	for barrel_pos in [Vector3(36.5, 0.75, -97.2), Vector3(37.8, 0.75, -97.4)]:
		art._cyl(dungeon, "DungeonBarrel", barrel_pos, 0.52, 1.5,
			art._mat("wood_planks", Vector3(3, 2, 1)), 0.45,
			Vector3.ZERO, 12, true)
	# --- Princess Elia's cell (east end, bars at x=44) ---
	var iron := art._flat(Color(0.16, 0.16, 0.2))
	var bar_z := -97.6
	while bar_z <= -86.4:
		if bar_z < -93.6 or bar_z > -90.4:
			art._cyl(dungeon, "CellBar", Vector3(44, 1.9, bar_z), 0.07, 3.8,
				iron, -1.0, Vector3.ZERO, 7, true)
		bar_z += 0.55
	for rail_y in [0.25, 3.75]:
		art._box(dungeon, "CellBarRail", Vector3(44, rail_y, -92),
			Vector3(0.16, 0.22, 11.6), iron, true)
	art._box(dungeon, "CellWallAbove", Vector3(44, 4.45, -92),
		Vector3(0.7, 1.1, 12.4), stone, true)
	# Cell door: scripted if cell_door.gd exists, else tagged body.
	var door := StaticBody3D.new()
	door.name = "CellDoor"
	door.position = Vector3(44, 0, -92)
	door.set_meta("cell_door", true)
	var door_shape := CollisionShape3D.new()
	var door_box := BoxShape3D.new()
	door_box.size = Vector3(0.3, 3.8, 3.1)
	door_shape.shape = door_box
	door_shape.position = Vector3(0, 1.9, 0)
	door.add_child(door_shape)
	var door_bar_z := -1.35
	while door_bar_z <= 1.36:
		art._cyl(door, "CellDoorBar", Vector3(0, 1.9, door_bar_z), 0.07, 3.8,
			iron, -1.0, Vector3.ZERO, 7)
		door_bar_z += 0.45
	for rail_y in [0.35, 1.9, 3.45]:
		art._box(door, "CellDoorRail", Vector3(0, rail_y, 0),
			Vector3(0.14, 0.24, 3.1), iron)
	art._sphere(door, "CellDoorLock", Vector3(-0.22, 1.9, 1.15), 0.2,
		art._mat("gold"), Vector3(0.6, 1, 1), false)
	if ResourceLoader.exists("res://scripts/world/cell_door.gd"):
		door.set_script(load("res://scripts/world/cell_door.gd"))
	dungeon.add_child(door)
	art._label(dungeon, "Princess Elia's Cell", Vector3(43.4, 4.45, -92),
		Color(1, 0.85, 0.75), 0.0075)
	# Cell furnishing: bench bed, straw, bucket, barred window glow.
	art._box(dungeon, "CellBench", Vector3(50.5, 0.55, -96.5),
		Vector3(3.6, 0.35, 1.4), art._mat("wood_planks", Vector3(3, 1, 1)), true)
	art._box(dungeon, "CellStraw", Vector3(50.5, 0.82, -96.5),
		Vector3(3.4, 0.22, 1.25), art._flat(Color(0.85, 0.72, 0.38)),
		false, Vector3.ZERO, false)
	art._cyl(dungeon, "CellBucket", Vector3(46.2, 0.4, -88), 0.34, 0.8,
		art._mat("wood_planks", Vector3(2, 1, 1)), 0.27,
		Vector3.ZERO, 10, true)
	art._box(dungeon, "CellWindow", Vector3(52.45, 3.6, -92),
		Vector3(0.12, 1.3, 1.1),
		art._mat("window_glow", Vector3.ONE, Color(0.75, 0.85, 1.1), 0.9),
		false, Vector3.ZERO, false)
	for i in 3:
		art._cyl(dungeon, "CellWindowBar", Vector3(52.35, 3.6, -92.4 + i * 0.4),
			0.045, 1.3, iron, -1.0, Vector3.ZERO, 6)
	# Move Princess Elia into the cell.
	var princess := main.get_node_or_null("DarkFortress/Princess") as Node3D
	if princess != null:
		princess.global_position = Vector3(46, 0.2, -92)
		princess.rotation.y = PI / 2.0
	# Skeleton guards at the entrance and in the hall.
	_spawn_enemy(dungeon, "DungeonSkeleton0", Vector3(28, 0.2, -82.5),
		"skeleton", 130.0, 18.0, 3.2, 1.05)
	_spawn_enemy(dungeon, "DungeonSkeleton1", Vector3(34, 0.2, -95),
		"skeleton", 130.0, 18.0, 3.2, 1.05)
	_spawn_enemy(dungeon, "DungeonSkeleton2", Vector3(40.5, 0.2, -89),
		"skeleton", 130.0, 18.0, 3.2, 1.05)


# ------------------------------------------------------------------
# Wagons, patrolling guards/villagers, mounted road rider
# ------------------------------------------------------------------

func _wagon(parent: Node, pos: Vector3, yaw: float, hay_load: bool) -> void:
	var wagon := Node3D.new()
	wagon.name = "Wagon"
	wagon.position = pos
	wagon.rotation.y = yaw
	parent.add_child(wagon)
	var wood := art._mat("wood_planks", Vector3(3, 1, 1))
	art._box(wagon, "WagonBed", Vector3(0, 0.95, 0), Vector3(1.7, 0.22, 3.0),
		wood, true)
	for side in [-1.0, 1.0]:
		art._box(wagon, "WagonSide", Vector3(side * 0.8, 1.3, 0),
			Vector3(0.12, 0.55, 3.0), wood)
		art._box(wagon, "WagonEnd", Vector3(0, 1.3, side * 1.45),
			Vector3(1.7, 0.55, 0.12), wood)
	# Wheels: big rear, small front, hubs.
	for wheel_data in [[-0.92, -1.05, 0.42], [0.92, -1.05, 0.42],
			[-0.92, 1.05, 0.58], [0.92, 1.05, 0.58]]:
		var wheel := art._cyl(wagon, "WagonWheel",
			Vector3(wheel_data[0], float(wheel_data[2]), wheel_data[1]),
			float(wheel_data[2]), 0.14, art._mat("bark", Vector3(2, 1, 1)),
			-1.0, Vector3.ZERO, 14, true)
		wheel.rotation.z = deg_to_rad(90)
		var wheel_body := wheel.get_meta("collision_body") as Node3D
		if wheel_body != null:
			wheel_body.rotation = wheel.rotation
		art._sphere(wagon, "WheelHub",
			Vector3(float(wheel_data[0]) * 1.06, float(wheel_data[2]),
				wheel_data[1]), 0.13, art._flat(Color(0.3, 0.22, 0.14)),
			Vector3.ONE, false)
	# Pull handles at the front (-Z).
	for side in [-1.0, 1.0]:
		art._cyl(wagon, "WagonHandle", Vector3(side * 0.55, 0.72, -2.05),
			0.06, 1.7, wood, -1.0, Vector3(deg_to_rad(72), 0, 0), 8)
	if hay_load:
		art._sphere(wagon, "HayLoad", Vector3(0, 1.55, 0.15), 1.05,
			art._flat(Color(0.9, 0.75, 0.36)), Vector3(0.78, 0.55, 1.35))
		art._sphere(wagon, "HayLoadTop", Vector3(0, 1.95, -0.2), 0.8,
			art._flat(Color(0.94, 0.8, 0.42)), Vector3(0.7, 0.5, 1.1))
	else:
		art._box(wagon, "WagonCrate", Vector3(-0.38, 1.5, -0.7),
			Vector3(0.85, 0.85, 0.85), wood, true, Vector3(0, 0.2, 0))
		art._box(wagon, "WagonCrate", Vector3(0.4, 1.5, 0.35),
			Vector3(0.85, 0.85, 0.85), wood, true, Vector3(0, -0.15, 0))
		art._cyl(wagon, "WagonBarrel", Vector3(-0.35, 1.55, 1.0), 0.36, 0.95,
			wood, 0.3, Vector3.ZERO, 12, true)
		art._sphere(wagon, "WagonSack", Vector3(0.42, 1.42, -1.05), 0.42,
			art._flat(Color(0.72, 0.6, 0.42)), Vector3(1, 0.85, 1))


func _build_wagons_and_patrols(world: Node3D) -> void:
	var props := Node3D.new()
	props.name = "WagonsAndPatrols"
	world.add_child(props)
	_wagon(props, Vector3(7.5, 0, 154.5), deg_to_rad(35), true)
	_wagon(props, Vector3(-8.5, 0, 141.5), deg_to_rad(-55), false)
	_wagon(props, Vector3(-23.5, 0, 88.5), deg_to_rad(120), false)
	_wagon(props, Vector3(-31, 0, 75.5), deg_to_rad(-20), true)
	# Patrolling guards (patrol_points consumed by npc.gd support).
	var ember_guard := _npc(props, "EmberfordPatrolGuard",
		Vector3(-5, 0, 145), deg_to_rad(-90), "Emberford Guard",
		["All quiet in Emberford, {name}. I walk the plaza till dusk."],
		"guard")
	# Route inset from the corner lamps and east of the campfire
	# (5,154) so the guard never grinds on a post/log seat.
	_set_patrol(ember_guard, [Vector3(-5, 0, 145), Vector3(5, 0, 145),
		Vector3(3.2, 0, 152), Vector3(3.2, 0, 158), Vector3(-5, 0, 157)])
	var willow_guard := _npc(props, "WillowmerePatrolGuard",
		Vector3(-33, 0.2, 78), deg_to_rad(-90), "Willowmere Guard",
		["Palisade's sound and the river's calm, {name}."],
		"guard")
	_set_patrol(willow_guard, [Vector3(-33, 0.2, 78), Vector3(-21, 0.2, 78),
		Vector3(-21, 0.2, 87), Vector3(-33, 0.2, 87)])
	# Walking villagers on daily rounds.
	var walker := _npc(props, "VillagerMarta", Vector3(-4, 0.2, 150),
		deg_to_rad(-90), "Villager Marta",
		["Morning rounds, {name}: well, bakery, then the inn fire."],
		"farmer")
	# Marta's street loop: well -> east street -> south plaza,
	# clear of the campfire (5,154), lamps and plaza trees.
	_set_patrol(walker, [Vector3(-4, 0, 150), Vector3(3.2, 0, 148),
		Vector3(3.2, 0, 158), Vector3(-5, 0, 159)])
	var dock_walker := _npc(props, "VillagerFen", Vector3(-27, 0.2, 74),
		deg_to_rad(180), "Villager Fen",
		["Fish for Rosa, then back to the plaza. Same as every day, {name}."],
		"fisher")
	_set_patrol(dock_walker, [Vector3(-27, 0.2, 70), Vector3(-27, 0.2, 79),
		Vector3(-22, 0.2, 84), Vector3(-32, 0.2, 84)])
	# Mounted rider patrolling the north road (scripted if present,
	# otherwise a tagged static rider for patrol_rider.gd to adopt).
	# v0.4.1: physics body in the WEST lane + single Horse.fbx.
	var rider := CharacterBody3D.new()
	rider.name = "RoadRider"
	rider.position = Vector3(-1.7, 0, 138)
	rider.collision_layer = 1
	rider.collision_mask = 1
	var rider_shape := CollisionShape3D.new()
	var rider_capsule := CapsuleShape3D.new()
	rider_capsule.radius = 0.55
	rider_capsule.height = 2.6
	rider_shape.shape = rider_capsule
	rider_shape.position = Vector3(0, 0.55, 0)
	rider_shape.rotation.x = deg_to_rad(90.0)
	rider.add_child(rider_shape)
	HorseModel.build(rider, 1.95, true)
	var knight_holder := Node3D.new()
	knight_holder.name = "RiderKnight"
	knight_holder.position = Vector3(0, 1.58, 0.08)
	knight_holder.rotation.x = deg_to_rad(-4)
	rider.add_child(knight_holder)
	CharacterVisuals.build_knight(knight_holder,
		{"spear": true, "cape": true, "plume": Color(0.16, 0.3, 0.75),
		"scale": 0.95})
	var rider_points := PackedVector3Array(
		[Vector3(-1.7, 0, 138), Vector3(-1.7, 0, 44)])
	rider.set_meta("patrol_points", rider_points)
	rider.set_meta("patrol_from", Vector3(-1.7, 0, 138))
	rider.set_meta("patrol_to", Vector3(-1.7, 0, 44))
	if ResourceLoader.exists("res://scripts/world/patrol_rider.gd"):
		rider.set_script(load("res://scripts/world/patrol_rider.gd"))
		rider.set("patrol_points", rider_points)
	props.add_child(rider)


# ------------------------------------------------------------------
# Terrain: overlook plateau, lake, cliffs, extra hills
# ------------------------------------------------------------------

func _build_terrain_features(world: Node3D) -> void:
	var terrain := Node3D.new()
	terrain.name = "TerrainFeatures"
	world.add_child(terrain)
	# Raised overlook plateau east of the road at (56, 112), on the
	# mushroom forest's north-east shoulder.
	var plateau := art._sphere(terrain, "OverlookPlateau",
		Vector3(56, -1.4, 112), 16.0,
		art._mat("grass", Vector3(14, 8, 1), Color(0.7, 0.82, 0.78)),
		Vector3(1.15, 0.26, 1.0), false)
	# Playable slope: exact trimesh collision from the visual mesh.
	plateau.create_trimesh_collision()
	var plateau_body := plateau.get_child(
		plateau.get_child_count() - 1) as StaticBody3D
	if plateau_body != null:
		plateau_body.collision_layer = 1
		plateau_body.collision_mask = 1
	art._cyl(terrain, "OverlookPlatform", Vector3(56, 2.55, 112), 7.0, 0.5,
		art._mat("cobble", Vector3(8, 8, 1), Color(0.88, 0.88, 0.92)),
		-1.0, Vector3.ZERO, 24, true)
	# Solid core under the platform (plateau sphere was walk-through).
	art._cylinder_collision(terrain, "OverlookCore",
		Vector3(56, 1.25, 112), 6.8, 2.5)
	# Stone steps climbing the west slope.
	var step_stone := art._mat("castle_stone", Vector3(4, 1, 1))
	for i in 4:
		var step_top := 0.7 * float(i + 1)
		art._box(terrain, "OverlookStep",
			Vector3(41.5 + i * 2.1, step_top * 0.5 - 0.06, 112),
			Vector3(2.3, step_top, 4.6), step_stone)
	# One smooth ramp up the step run (rising toward +X).
	art._ramp_collision(terrain, "OverlookRamp", Vector3(44.9, 1.30, 112),
		Vector3(9.9, 0.25, 4.6), Vector3(0, 0, atan2(2.8, 8.6)))
	_signpost(terrain, Vector3(39.5, 0, 108.5),
		["Ember Overlook ↑", "Mushroom Forest →"])
	_lamp(terrain, Vector3(52, 2.8, 108.5), true)
	_fence_run(terrain, Vector3(50.5, 2.8, 116.5), Vector3(61.5, 2.8, 116.5))
	art._box(terrain, "OverlookBench", Vector3(56, 3.15, 114.8),
		Vector3(2.4, 0.18, 0.6), art._mat("wood_planks", Vector3(2, 1, 1)), true)
	art._label(terrain, "Ember Overlook", Vector3(56, 6.2, 112),
		Color(1, 0.9, 0.68), 0.008)
	_pine(terrain, Vector3(62, 2.2, 108), 1.15)
	_pine(terrain, Vector3(50.5, 2.2, 115), 0.95)
	# Cliffs ringing the plateau base + scattered boulders.
	var cliff_mat := art._mat("rock", Vector3(6, 5, 1), Color(0.66, 0.7, 0.84))
	for cliff_data in [[70, 120, 7], [44, 122, 6], [72, 104, 5.5],
			[-84, 96, 9], [-78, -6, 8], [76, 30, 8], [70, -52, 9]]:
		art._sphere(terrain, "Cliff",
			Vector3(cliff_data[0], 1.2, cliff_data[1]), float(cliff_data[2]),
			cliff_mat, Vector3(1.1, 0.85, 0.9), false)
		art._sphere_collision(terrain, "CliffBody",
			Vector3(cliff_data[0], 1.2, cliff_data[1]),
			float(cliff_data[2]), Vector3(1.1, 0.85, 0.9))
	for i in 12:
		var pos := Vector3(rng.randf_range(-80, 80), 0.35,
			rng.randf_range(-70, 180))
		if absf(pos.x) < 8.0 or pos.distance_to(Vector3(0, 0, 150)) < 27.0:
			continue
		if ground_height_at(pos) > 0.3:
			continue
		var boulder_r := rng.randf_range(0.6, 1.5)
		art._sphere(terrain, "Boulder", pos, boulder_r,
			cliff_mat, Vector3(1, 0.72, 0.9))
		art._sphere_collision(terrain, "BoulderBody", pos, boulder_r,
			Vector3(1, 0.72, 0.9))
	# Mirror Lake west at (-52, 58), widening the river.
	art._cyl(terrain, "LakeSand", Vector3(-52, 0.01, 58), 13.5, 0.04,
		art._mat("dirt_road", Vector3(12, 12, 1), Color(0.94, 0.88, 0.72)),
		-1.0, Vector3.ZERO, 30, false, false)
	art._cyl(terrain, "MirrorLake", Vector3(-52, 0.13, 58), 11.5, 0.12,
		art._mat("water", Vector3(10, 10, 1), Color(0.45, 0.7, 1.1)),
		-1.0, Vector3.ZERO, 30, false, false)
	art._label(terrain, "Mirror Lake", Vector3(-52, 4.6, 58),
		Color(0.75, 0.88, 1), 0.008)
	for i in 14:
		var angle := TAU * float(i) / 14.0 + rng.randf_range(-0.1, 0.1)
		var reed_pos := Vector3(-52 + cos(angle) * 11.8, 0,
			58 + sin(angle) * 11.8)
		art._cyl(terrain, "LakeReed", reed_pos + Vector3(0, 0.75, 0),
			0.16, 1.5, art._flat(Color(0.3, 0.62, 0.34)), 0.03,
			Vector3(rng.randf_range(-0.12, 0.12), 0,
				rng.randf_range(-0.12, 0.12)), 6, false, false)
	for i in 5:
		var angle := rng.randf_range(0, TAU)
		var lake_rock_pos := Vector3(-52 + cos(angle) * 12.6, 0.4,
			58 + sin(angle) * 12.6)
		var lake_rock_r := rng.randf_range(0.55, 1.0)
		art._sphere(terrain, "LakeRock", lake_rock_pos,
			lake_rock_r, cliff_mat, Vector3(1, 0.7, 0.9))
		art._sphere_collision(terrain, "LakeRockBody", lake_rock_pos,
			lake_rock_r, Vector3(1, 0.7, 0.9))
	for i in 4:
		art._box(terrain, "LakeDockPlank", Vector3(-41.5 + i * 1.15, 0.42, 58),
			Vector3(1.1, 0.16, 2.6), art._mat("wood_planks", Vector3(1, 2, 1)),
			true)
	art._ramp_collision(terrain, "LakeDockRamp", Vector3(-43.4, 0.13, 58),
		Vector3(3.9, 0.25, 2.4), Vector3(0, 0, atan2(0.5, 3.6)))
	# (Hills all live in HILLS / _build_forests_and_hills now.)
