extends Node3D
## ExpansionBuilder — v0.4.2 true 1800x1800 m world.
##
## World bounds X/Z -900..900 (ground + collision + boundary
## cliffs). The original core kingdom stays where quests/saves
## expect it; a ring of far landmarks is chained by winding
## roads, each hop 250-500 m:
##   Emberford (0,150) -> Westwatch (-320,300) 353 m
##     -> Cursed Graveyard (-620,420) 323 m
##     -> North Ruin (-650,40) 381 m -> Frost Shrine (-420,-260) 376 m
##   Mushroom Outpost (48,88) -> Sunken Tower (360,260) 356 m
##     -> Sky Shrine (640,420) 322 m
##   Dragon Cavern (262,-40) -> Ember Pass (480,-300) 338 m
##     -> Ravine Citadel (620,-620) 349 m
##   Dark Fortress (-30,-118) -> Ashen Chapel (180,-420) 367 m
##     -> Ember Pass (480,-300) 323 m
## Outer scatter is MultiMesh (2 draw calls) with visibility
## ranges; PerfManager sleeps/culls actors and lights by tier.

const WORLD_HALF := 2000.0
const CHUNK := 500.0
const LANDMARKS: Array = [
	["Emberford", Vector3(0, 0, 150)],
	["Westwatch Outpost", Vector3(-900, 0, 700)],
	["Cursed Graveyard", Vector3(-1700, 0, 1300)],
	["North Ruin", Vector3(-1750, 0, -100)],
	["Frost Shrine", Vector3(-900, 0, -950)],
	["Mushroom Outpost", Vector3(48, 0, 88)],
	["Sunken Tower", Vector3(1050, 0, 750)],
	["Sky Shrine", Vector3(1750, 0, 1500)],
	["Dragon Cavern", Vector3(262, 0, -40)],
	["Ember Pass", Vector3(1150, 0, -850)],
	["Ravine Citadel", Vector3(1750, 0, -1700)],
	["Dark Fortress", Vector3(-30, 0, -118)],
	["Ashen Chapel", Vector3(650, 0, -1150)],
]
const ROAD_CHAINS: Array = [
	[Vector3(0, 0, 150), Vector3(-900, 0, 700),
		Vector3(-1700, 0, 1300), Vector3(-1750, 0, -100),
		Vector3(-900, 0, -950)],
	[Vector3(48, 0, 88), Vector3(1050, 0, 750),
		Vector3(1750, 0, 1500)],
	[Vector3(262, 0, -40), Vector3(1150, 0, -850),
		Vector3(1750, 0, -1700)],
	[Vector3(-30, 0, -118), Vector3(650, 0, -1150),
		Vector3(1150, 0, -850)],
]

var art: ArtBuilder
var _main: Node3D
var _rng := RandomNumberGenerator.new()
var _road_segments: Array = [] # [Vector3 a, Vector3 b]
var _waterfall_mat: StandardMaterial3D
var _river_mat: StandardMaterial3D
var _time: float = 0.0
var _grave_spots: Array = []
var _wave_spawned_night: int = -1
var _wave_timer: float = 0.0
var _darkness: float = 0.0
var _chunks: Dictionary = {}
var _chunk_timer: float = 0.0
var loaded_chunks: int = 0
var _witches: Array = []
var _eye_pupil: MeshInstance3D
var _eye_lid: MeshInstance3D
var _moon_faces: Array = []
var _demon_face: Node3D
var _ravens: MultiMesh
var _cauldron_brew: MeshInstance3D
var _bolt_timer: float = 0.0


func _chunk_key(pos: Vector3) -> Vector2i:
	return Vector2i(clampi(int(floor((pos.x + 2000.0) / CHUNK)), 0, 7),
		clampi(int(floor((pos.z + 2000.0) / CHUNK)), 0, 7))


func _chunk_holder(pos: Vector3) -> Node3D:
	var key := _chunk_key(pos)
	if not _chunks.has(key):
		var holder := Node3D.new()
		holder.name = "Chunk_%d_%d" % [key.x, key.y]
		holder.set_meta("chunk_key", key)
		add_child(holder)
		_chunks[key] = holder
	return _chunks[key]


## 500 m chunks, 3x3 loaded around the player; distant chunks
## hidden + process-disabled (streaming/culling, FPS first).
func _update_chunks() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var centre := _chunk_key(player.global_position)
	loaded_chunks = 0
	for key in _chunks:
		var k: Vector2i = key
		var loaded := absi(k.x - centre.x) <= 1 \
			and absi(k.y - centre.y) <= 1
		var holder: Node3D = _chunks[key]
		if holder.visible != loaded:
			holder.visible = loaded
			holder.process_mode = Node.PROCESS_MODE_INHERIT \
				if loaded else Node.PROCESS_MODE_DISABLED
		if loaded:
			loaded_chunks += 1


func setup(main: Node3D, art_builder: ArtBuilder) -> void:
	_main = main
	art = art_builder
	_rng.seed = 20261222
	add_to_group("expansion_world")
	_build_ground_and_bounds()
	_build_roads()
	_build_scatter()
	_build_outposts()
	_build_graveyard()
	_build_ravine_citadel()
	_build_hero_models()
	_build_surreal_beings()
	_build_monster_zones()
	_build_eye_weenie()
	for entry in LANDMARKS:
		var marker := Node3D.new()
		marker.name = "Landmark_" + String(entry[0]).replace(" ", "")
		marker.position = entry[1]
		marker.set_meta("landmark_name", entry[0])
		add_child(marker)
		marker.add_to_group("expansion_landmarks")


# ------------------------------------------------------------------
# Ground + bounds
# ------------------------------------------------------------------

func _build_ground_and_bounds() -> void:
	var root := Node3D.new()
	root.name = "ExpansionGround"
	add_child(root)
	# Visual slab just under the core ground (top -0.02) so the
	# original kingdom never z-fights; collision top at -0.02.
	var ground := MeshInstance3D.new()
	ground.name = "WorldGround1800"
	var mesh := BoxMesh.new()
	mesh.size = Vector3(4000, 0.1, 4000)
	mesh.material = art._mat("grass", Vector3(220, 220, 1),
		Color(0.62, 0.68, 0.58))
	ground.mesh = mesh
	ground.position = Vector3(0, -0.07, 0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ground)
	var body := StaticBody3D.new()
	body.name = "WorldGroundBody"
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000, 1, 4000)
	shape.shape = box
	shape.position = Vector3(0, -0.52, 0)
	body.add_child(shape)
	root.add_child(body)
	# Boundary cliffs at exactly +/-900.
	var rock := art._mat("rock", Vector3(60, 4, 1),
		Color(0.5, 0.52, 0.58))
	for side in [-1.0, 1.0]:
		art._box(root, "WorldBoundary", Vector3(side * 2002, 14, 0),
			Vector3(6, 30, 4012), rock, true, Vector3.ZERO, false)
		art._box(root, "WorldBoundary", Vector3(0, 14, side * 2002),
			Vector3(4012, 30, 6), rock, true, Vector3.ZERO, false)


# ------------------------------------------------------------------
# Winding roads (chunked for culling)
# ------------------------------------------------------------------

func _winding_points(a: Vector3, b: Vector3) -> Array:
	var points: Array = [a]
	var dir := b - a
	var side := Vector3(-dir.z, 0, dir.x).normalized()
	var hops := 4
	for i in range(1, hops):
		var t := float(i) / float(hops)
		var sway := sin(t * PI * 2.0 + a.x * 0.01) * 70.0
		points.append(a.lerp(b, t) + side * sway)
	points.append(b)
	return points


func _build_roads() -> void:
	var root := Node3D.new()
	root.name = "ExpansionRoads"
	add_child(root)
	var road_mat := art._mat("dirt_road", Vector3(2, 10, 1),
		Color(0.78, 0.7, 0.58))
	for chain in ROAD_CHAINS:
		for i in chain.size() - 1:
			var points := _winding_points(chain[i], chain[i + 1])
			for j in points.size() - 1:
				_road_stretch(root, points[j], points[j + 1],
					5.2, road_mat)


func _road_stretch(parent: Node, a: Vector3, b: Vector3,
		width: float, material: Material) -> void:
	var length := a.distance_to(b)
	var chunks := maxi(1, int(ceil(length / 90.0)))
	for i in chunks:
		var p0 := a.lerp(b, float(i) / chunks)
		var p1 := a.lerp(b, float(i + 1) / chunks)
		_road_segments.append([p0, p1])
		var mid := (p0 + p1) * 0.5
		var yaw := atan2(-(p1.x - p0.x), -(p1.z - p0.z))
		var seg := art._box(_chunk_holder(mid), "WindingRoad",
			Vector3(mid.x, 0.015, mid.z),
			Vector3(width, 0.05, p0.distance_to(p1) + 1.2),
			material, false, Vector3(0, yaw, 0), false)
		seg.visibility_range_end = 130.0
		seg.visibility_range_end_margin = 25.0


var _road_grid: Dictionary = {}


func _dist_to_roads(pos: Vector3) -> float:
	if _road_grid.is_empty():
		for seg in _road_segments:
			var mid: Vector3 = (seg[0] + seg[1]) * 0.5
			var key := Vector2i(int(floor(mid.x / 250.0)),
				int(floor(mid.z / 250.0)))
			if not _road_grid.has(key):
				_road_grid[key] = []
			_road_grid[key].append(seg)
	var best := INF
	var centre := Vector2i(int(floor(pos.x / 250.0)),
		int(floor(pos.z / 250.0)))
	var nearby: Array = []
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			nearby.append_array(_road_grid.get(
				centre + Vector2i(dx, dz), []))
	for seg in nearby:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var ab := b - a
		var t := clampf((pos - a).dot(ab) / ab.length_squared(),
			0.0, 1.0)
		best = minf(best, pos.distance_to(a + ab * t))
	return best


# ------------------------------------------------------------------
# Outer scatter (MultiMesh, road-clear)
# ------------------------------------------------------------------

func _build_scatter() -> void:
	var root := Node3D.new()
	root.name = "ExpansionScatter"
	add_child(root)
	var trunk_xforms: Array = []
	var canopy_xforms: Array = []
	var rock_xforms: Array = []
	var tries := 0
	while canopy_xforms.size() < 2600 and tries < 24000:
		tries += 1
		var pos := Vector3(_rng.randf_range(-1950, 1950), 0,
			_rng.randf_range(-1950, 1950))
		# Keep the core kingdom + roads + landmarks clear.
		if absf(pos.x) < 340.0 and pos.z > -220.0 and pos.z < 240.0:
			continue
		if _dist_to_roads(pos) < 13.0:
			continue
		var near_landmark := false
		for entry in LANDMARKS:
			if pos.distance_to(entry[1]) < 42.0:
				near_landmark = true
				break
		if near_landmark:
			continue
		var s := _rng.randf_range(0.85, 1.7)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU)
		trunk_xforms.append(Transform3D(
			basis.scaled(Vector3(s, s, s)),
			pos + Vector3(0, 1.5 * s, 0)))
		canopy_xforms.append(Transform3D(
			basis.scaled(Vector3(s, s, s)),
			pos + Vector3(0, 4.6 * s, 0)))
		if rock_xforms.size() < 900 and _rng.randf() < 0.4:
			var rp: Vector3 = pos + Vector3(_rng.randf_range(-9, 9), 0.3,
				_rng.randf_range(-9, 9))
			if _dist_to_roads(rp) > 8.0:
				rock_xforms.append(Transform3D(
					Basis(Vector3.UP, _rng.randf() * TAU).scaled(
						Vector3.ONE * _rng.randf_range(0.7, 2.0)), rp))
	var trunk_mesh := _cyl_mesh(0.3, 3.0, 0.18,
		art._mat("bark", Vector3(2, 3, 1), Color(0.42, 0.34, 0.28)))
	var canopy_mesh := _cyl_mesh(2.0, 5.4, 0.2,
		art._mat("pine", Vector3(4, 4, 1), Color(0.3, 0.44, 0.34)))
	_multimesh_chunked("ScatterTrunks", trunk_mesh, trunk_xforms)
	_multimesh_chunked("ScatterCanopies", canopy_mesh, canopy_xforms)
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.8
	rock_mesh.height = 1.1
	rock_mesh.radial_segments = 8
	rock_mesh.rings = 5
	rock_mesh.material = art._mat("rock", Vector3(2, 2, 1),
		Color(0.55, 0.56, 0.6))
	_multimesh_chunked("ScatterRocks", rock_mesh, rock_xforms)


func _cyl_mesh(radius: float, height: float, top: float,
		material: Material) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = top
	mesh.height = height
	mesh.radial_segments = 8
	mesh.material = material
	return mesh


func _multimesh_chunked(node_name: String, mesh: Mesh,
		xforms: Array) -> void:
	var by_chunk: Dictionary = {}
	for xf in xforms:
		var key := _chunk_key((xf as Transform3D).origin)
		if not by_chunk.has(key):
			by_chunk[key] = []
		by_chunk[key].append(xf)
	for key in by_chunk:
		var k: Vector2i = key
		var holder := _chunk_holder(Vector3(
			-2000.0 + (k.x + 0.5) * CHUNK, 0,
			-2000.0 + (k.y + 0.5) * CHUNK))
		_multimesh(holder, node_name, mesh, by_chunk[key])


func _multimesh(parent: Node, node_name: String, mesh: Mesh,
		xforms: Array) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 150.0
	mmi.visibility_range_end_margin = 30.0
	mmi.add_to_group("decor_density")
	mmi.set_meta("tier", 0)
	parent.add_child(mmi)


# ------------------------------------------------------------------
# Far outposts / shrines / ruins (simple, solid, labelled)
# ------------------------------------------------------------------

func _build_outposts() -> void:
	_outpost(Vector3(-900, 0, 700), "Westwatch Outpost")
	_outpost(Vector3(1150, 0, -850), "Ember Pass")
	_shrine(Vector3(-900, 0, -950), "Frost Shrine",
		Color(0.65, 0.85, 1.0))
	_shrine(Vector3(1750, 0, 1500), "Sky Shrine",
		Color(1.0, 0.85, 0.5))
	_ruin(Vector3(-1750, 0, -100), "North Ruin")
	_ruin(Vector3(1050, 0, 750), "Sunken Tower")
	_chapel(Vector3(650, 0, -1150))


func _outpost(pos: Vector3, label_text: String) -> void:
	var root := Node3D.new()
	root.name = label_text.replace(" ", "")
	root.position = pos
	_chunk_holder(pos).add_child(root)
	var stone := art._mat("stone_wall", Vector3(4, 3, 1))
	var wood := art._mat("wood_planks", Vector3(3, 2, 1))
	art._cyl(root, "WatchTower", Vector3(0, 5, 0), 3.2, 10, stone,
		2.7, Vector3.ZERO, 10, true)
	art._cyl(root, "TowerRoof", Vector3(0, 11.4, 0), 3.9, 2.8,
		art._mat("roof", Vector3(4, 2, 1), Color(0.4, 0.3, 0.3)),
		0.2, Vector3.ZERO, 10)
	art._box(root, "OutpostHut", Vector3(7, 1.6, 3),
		Vector3(6, 3.2, 5), wood, true)
	art._box(root, "HutRoof", Vector3(7, 3.9, 3),
		Vector3(6.8, 0.35, 5.8),
		art._mat("roof", Vector3(4, 2, 1), Color(0.45, 0.32, 0.28)),
		false, Vector3(0, 0, 0.18))
	art._flame(root, Vector3(-4.5, 0.8, 4), 1.1)
	art._torch_light(root, Vector3(-4.5, 1.4, 4),
		Color(1.0, 0.62, 0.3), 1.2, 14.0, 1)
	art._label(root, label_text, Vector3(0, 14.5, 0),
		Color(1, 0.9, 0.65), 0.012)


func _shrine(pos: Vector3, label_text: String, glow: Color) -> void:
	var root := Node3D.new()
	root.name = label_text.replace(" ", "")
	root.position = pos
	_chunk_holder(pos).add_child(root)
	var stone := art._mat("stone_wall", Vector3(3, 3, 1))
	for i in 6:
		var a := TAU * float(i) / 6.0
		art._box(root, "ShrinePillar",
			Vector3(cos(a) * 5.0, 2.6, sin(a) * 5.0),
			Vector3(0.9, 5.2, 0.9), stone, true,
			Vector3(0, -a, 0))
	art._cyl(root, "ShrineAltar", Vector3(0, 0.7, 0), 1.6, 1.4,
		stone, 1.3, Vector3.ZERO, 10, true)
	var orb := art._sphere(root, "ShrineOrb", Vector3(0, 2.3, 0),
		0.55, art._flat(glow, 2.2), Vector3.ONE, false)
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	art._torch_light(root, Vector3(0, 2.6, 0), glow, 1.4, 16.0, 1)
	art._label(root, label_text, Vector3(0, 7.5, 0), glow, 0.012)


func _ruin(pos: Vector3, label_text: String) -> void:
	var root := Node3D.new()
	root.name = label_text.replace(" ", "")
	root.position = pos
	_chunk_holder(pos).add_child(root)
	var stone := art._mat("mossy_brick", Vector3(5, 4, 1),
		Color(0.8, 0.85, 0.78))
	art._cyl(root, "BrokenTower", Vector3(0, 6, 0), 4.2, 12, stone,
		3.4, Vector3.ZERO, 11, true)
	art._box(root, "BrokenWall", Vector3(8, 2.2, 2),
		Vector3(10, 4.4, 1.2), stone, true, Vector3(0, 0.5, 0))
	art._box(root, "BrokenWall", Vector3(-7, 1.6, -4),
		Vector3(8, 3.2, 1.2), stone, true, Vector3(0, -0.8, 0))
	for i in 7:
		art._sphere(root, "Rubble",
			Vector3(_rng.randf_range(-9, 9), 0.4,
				_rng.randf_range(-9, 9)),
			_rng.randf_range(0.5, 1.2), stone,
			Vector3(1, 0.65, 1), false)
	art._label(root, label_text, Vector3(0, 14.5, 0),
		Color(0.85, 0.9, 0.8), 0.012)


func _chapel(pos: Vector3) -> void:
	var root := Node3D.new()
	root.name = "AshenChapel"
	root.position = pos
	_chunk_holder(pos).add_child(root)
	var stone := art._mat("castle_brick", Vector3(5, 4, 1),
		Color(0.72, 0.7, 0.75))
	art._box(root, "ChapelNave", Vector3(0, 3.5, 0),
		Vector3(10, 7, 16), stone, true)
	art._box(root, "ChapelRoofL", Vector3(-2.6, 8.4, 0),
		Vector3(6.4, 0.4, 17),
		art._mat("roof", Vector3(4, 3, 1), Color(0.3, 0.26, 0.3)),
		false, Vector3(0, 0, 0.62))
	art._box(root, "ChapelRoofR", Vector3(2.6, 8.4, 0),
		Vector3(6.4, 0.4, 17),
		art._mat("roof", Vector3(4, 3, 1), Color(0.3, 0.26, 0.3)),
		false, Vector3(0, 0, -0.62))
	art._cyl(root, "ChapelSpire", Vector3(0, 10, -7), 1.8, 9,
		stone, 0.15, Vector3.ZERO, 8, true)
	art._box(root, "ChapelWindow", Vector3(0, 4.2, -8.06),
		Vector3(2.2, 3.6, 0.1),
		art._mat("stained_glass", Vector3.ONE, Color.WHITE, 1.4),
		false, Vector3.ZERO, false)
	art._label(root, "Ashen Chapel", Vector3(0, 16, 0),
		Color(1, 0.85, 0.6), 0.012)


# ------------------------------------------------------------------
# Cursed Graveyard (-620, 420)
# ------------------------------------------------------------------

func _build_graveyard() -> void:
	var centre := Vector3(-1700, 0, 1300)
	var root := Node3D.new()
	root.name = "CursedGraveyard"
	root.position = centre
	_chunk_holder(centre).add_child(root)
	root.add_to_group("cursed_graveyard")
	var stone := art._mat("stone_wall", Vector3(2, 2, 1),
		Color(0.62, 0.64, 0.68))
	var iron := art._flat(Color(0.12, 0.12, 0.15))
	# Perimeter fence with a south gate gap.
	for side in [-1.0, 1.0]:
		art._box(root, "GraveFence", Vector3(side * 26, 1.1, 0),
			Vector3(0.25, 2.2, 52), iron, true)
		art._box(root, "GraveFence", Vector3(0, 1.1, side * 26),
			Vector3(52, 2.2, 0.25), iron, true)
	# Gate posts + arch sign (south side, road arrives from SE).
	for side in [-1.0, 1.0]:
		art._box(root, "GatePost", Vector3(side * 3.2, 2.2, 26),
			Vector3(0.8, 4.4, 0.8), stone, true)
	art._box(root, "GateArch", Vector3(0, 4.7, 26),
		Vector3(7.4, 0.7, 0.7), stone, true)
	# Tombstones + crosses in rows; remember grave spots.
	for row in 5:
		for col in 7:
			var p := Vector3(-18 + col * 6.0
				+ _rng.randf_range(-0.8, 0.8), 0,
				-16 + row * 7.0 + _rng.randf_range(-0.8, 0.8))
			_grave_spots.append(centre + p)
			art._box(root, "GraveMound", p + Vector3(0, 0.18, 0.8),
				Vector3(1.3, 0.36, 2.6),
				art._mat("dirt_road", Vector3(1, 2, 1),
					Color(0.5, 0.42, 0.34)), false)
			if (row + col) % 3 == 0:
				art._box(root, "GraveCross", p + Vector3(0, 0.9, -0.6),
					Vector3(0.22, 1.8, 0.22), stone, true)
				art._box(root, "GraveCrossBar",
					p + Vector3(0, 1.25, -0.6),
					Vector3(0.95, 0.22, 0.22), stone, false)
			else:
				art._box(root, "Tombstone", p + Vector3(0, 0.75, -0.6),
					Vector3(1.0, 1.5, 0.24), stone, true,
					Vector3(_rng.randf_range(-0.09, 0.09),
						_rng.randf_range(-0.15, 0.15), 0))
	# Dead trees + lanterns + fog wisps.
	for p in [Vector3(-21, 0, -20), Vector3(20, 0, -14),
			Vector3(-14, 0, 19), Vector3(17, 0, 16)]:
		_dead_tree(root, p)
	for p in [Vector3(-3.2, 0, 24), Vector3(3.2, 0, 24),
			Vector3(0, 0, 0), Vector3(-12, 0, -12)]:
		art._cyl(root, "GraveLanternPost", p + Vector3(0, 1.3, 0),
			0.09, 2.6, iron, -1.0, Vector3.ZERO, 7, true)
		art._box(root, "GraveLantern", p + Vector3(0, 2.85, 0),
			Vector3(0.3, 0.4, 0.3),
			art._flat(Color(0.65, 0.95, 0.8), 2.0),
			false, Vector3.ZERO, false)
		art._torch_light(root, p + Vector3(0, 2.9, 0),
			Color(0.55, 0.95, 0.75), 1.1, 13.0, 1)
	_fog_wisps(root, 10, 24.0)
	art._label(root, "Cursed Graveyard", Vector3(0, 8.5, 26),
		Color(0.7, 1.0, 0.85), 0.012)


func _dead_tree(parent: Node, pos: Vector3) -> void:
	var bark := art._mat("bark", Vector3(2, 4, 1),
		Color(0.3, 0.26, 0.24))
	art._cyl(parent, "DeadTrunk", pos + Vector3(0, 2.6, 0),
		0.42, 5.2, bark, 0.16, Vector3(0.06, 0, 0.1), 8, true)
	for i in 4:
		var a := TAU * float(i) / 4.0 + pos.x
		art._cyl(parent, "DeadBranch",
			pos + Vector3(cos(a) * 1.3, 5.2 + i * 0.35, sin(a) * 1.3),
			0.13, 3.0, bark, 0.03,
			Vector3(sin(a) * 0.9, 0, cos(a) * 0.9), 6)


func _fog_wisps(parent: Node, count: int, radius: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.75, 0.85, 0.9, 0.13)
	mat.disable_fog = true
	for i in count:
		var wisp := MeshInstance3D.new()
		wisp.name = "FogWisp"
		var mesh := SphereMesh.new()
		mesh.radius = _rng.randf_range(3.0, 6.0)
		mesh.height = mesh.radius * 0.55
		mesh.radial_segments = 10
		mesh.rings = 5
		mesh.material = mat
		wisp.mesh = mesh
		wisp.position = Vector3(
			_rng.randf_range(-radius, radius), 0.8,
			_rng.randf_range(-radius, radius))
		wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wisp.visibility_range_end = 90.0
		parent.add_child(wisp)


# ------------------------------------------------------------------
# Ravine Citadel (620, -620): narrow wet cobble causeway,
# river+waterfall LEFT (NE), green hellfire fissures RIGHT (SW)
# when riding SE toward the gate. Solid parapets both sides.
# ------------------------------------------------------------------

func _cliff_path_point(t: float) -> Vector3:
	var a := Vector3(1548, 0, -1498)
	var g := Vector3(1674, 26, -1624)
	var dir := (Vector3(g.x, 0, g.z) - Vector3(a.x, 0, a.z)).normalized()
	var side := Vector3(-dir.z, 0, dir.x)
	var p := a.lerp(g, t)
	p += side * sin(t * PI * 2.3) * 8.0 * (1.0 - t * 0.55)
	p.y = 26.0 * t * t * (3.0 - 2.0 * t)
	return p


func _build_ravine_citadel() -> void:
	# v0.4.3 reference rebuild: narrow wet irregular stone-slab
	# path winding UP a sheer rocky cliff face to massive gothic
	# spires perched on the cliff top in grey fog. River LEFT and
	# green hellfire RIGHT far below. No neon edge strips.
	var gate := Vector3(1674, 26, -1624)
	var citadel := Vector3(1750, 26, -1700)
	var approach_from := Vector3(1548, 0, -1498)
	var root := Node3D.new()
	root.name = "RavineCitadel"
	_chunk_holder(citadel).add_child(root)
	root.add_to_group("ravine_citadel")
	var dir := (Vector3(gate.x, 0, gate.z)
		- Vector3(approach_from.x, 0, approach_from.z)).normalized()
	var side := Vector3(-dir.z, 0, dir.x)
	var yaw := atan2(-dir.x, -dir.z)
	var wet := art._mat("cobble", Vector3(1.6, 2.2, 1),
		Color(0.62, 0.65, 0.7)) as StandardMaterial3D
	wet = wet.duplicate() as StandardMaterial3D
	wet.roughness = 0.18
	wet.metallic = 0.1
	var rock := art._mat("rock_face", Vector3(14, 8, 1),
		Color(0.55, 0.57, 0.62))
	var rock_dark := art._mat("rock_face", Vector3(10, 10, 1),
		Color(0.44, 0.46, 0.52))
	var moss := art._flat(Color(0.16, 0.26, 0.14))
	var parapet_mat := art._mat("castle_brick", Vector3(3, 1, 1),
		Color(0.45, 0.46, 0.5))
	# Winding ascending slab path: solid ramp segments + irregular
	# wet slabs + moss edges + segmented stone parapet (right,
	# taller, as in reference; left low edge stones).
	var segs := 30
	for i in segs:
		var t0 := float(i) / segs
		var t1 := float(i + 1) / segs
		var p0 := _cliff_path_point(t0)
		var p1 := _cliff_path_point(t1)
		var midp := (p0 + p1) * 0.5
		var d := p1 - p0
		var seg_len := d.length() + 0.7
		var seg_yaw := atan2(-d.x, -d.z)
		var pitch := asin(clampf(d.y / maxf(d.length(), 0.01), -1, 1))
		var rot := Vector3(pitch, seg_yaw, 0)
		var seg_side := Vector3(-d.z, 0, d.x).normalized()
		var deck := art._box(root, "CliffSlabPath",
			midp + Vector3(0, -0.28, 0), Vector3(3.1, 0.55, seg_len),
			wet, true, rot, false)
		deck.visibility_range_end = 260.0
		# Irregular wet slabs on top (visual only, cheap).
		for j in 3:
			var st := t0 + (t1 - t0) * (0.2 + 0.3 * j)
			var sp: Vector3 = _cliff_path_point(st)
			sp += seg_side * _rng.randf_range(-1.1, 1.1)
			var slab := art._box(root, "WetSlab",
				sp + Vector3(0, 0.03, 0),
				Vector3(_rng.randf_range(1.2, 1.9), 0.07,
					_rng.randf_range(1.4, 2.2)),
				wet, false,
				Vector3(pitch, seg_yaw + _rng.randf_range(-0.09, 0.09), 0),
				false)
			slab.visibility_range_end = 150.0
		# Moss/grass edges.
		for s in [-1.0, 1.0]:
			var mp: Vector3 = midp + seg_side * s * 1.45
			var m := art._box(root, "MossEdge",
				mp + Vector3(0, 0.02, 0),
				Vector3(0.55, 0.12, seg_len), moss, false, rot, false)
			m.visibility_range_end = 150.0
		# Right parapet: irregular stacked stone, solid.
		if i % 3 != 2:
			var rp: Vector3 = midp - seg_side * 1.8
			var rail := art._box(root, "BrokenParapet",
				rp + Vector3(0, 0.3, 0),
				Vector3(0.5, 0.6 + _rng.randf_range(-0.2, 0.2), seg_len * 0.8),
				parapet_mat, true, rot, false)
			rail.visibility_range_end = 220.0
		# Left low edge stones, solid (cannot fall to river).
		if i % 4 == 0:
			var lp2: Vector3 = midp + seg_side * 1.8
			var edge := art._box(root, "EdgeStones",
				lp2 + Vector3(0, 0.16, 0), Vector3(0.5, 0.34, seg_len * 0.6),
				rock_dark, true, rot, false)
			edge.visibility_range_end = 220.0
		# Sheer cliff face below path every other segment.
		if i % 2 == 0:
			var cp: Vector3 = midp + seg_side * _rng.randf_range(-3.0, 3.0)
			var cliff_seg := art._box(root, "SheerCliffFace",
				Vector3(cp.x, midp.y - 21.0, cp.z),
				Vector3(_rng.randf_range(9.0, 14.0), 30.0, seg_len * 2.1),
				rock if i % 4 == 0 else rock_dark, false,
				Vector3(0, seg_yaw + _rng.randf_range(-0.12, 0.12),
					_rng.randf_range(-0.06, 0.06)), false)
			cliff_seg.visibility_range_end = 300.0
	# Warm dim lanterns along path (no neon).
	for i in 6:
		var t := 0.1 + float(i) * 0.16
		var base: Vector3 = _cliff_path_point(t)
		var lp: Vector3 = base + side * (2.9 if i % 2 == 0 else -2.9)
		art._cyl(root, "CliffLanternPost", lp + Vector3(0, 1.4, 0),
			0.08, 2.8, art._flat(Color(0.1, 0.1, 0.12)),
			-1.0, Vector3.ZERO, 7, true)
		art._box(root, "CliffLantern", lp + Vector3(0, 3.0, 0),
			Vector3(0.3, 0.4, 0.3),
			art._flat(Color(1.0, 0.72, 0.38), 1.6),
			false, Vector3.ZERO, false)
		art._torch_light(root, lp + Vector3(0, 3.1, 0),
			Color(1.0, 0.7, 0.4), 1.1, 14.0, 1)
	# Cliff plateau under gate + citadel: massive sheer rock.
	for k in 5:
		var pp: Vector3 = gate.lerp(citadel, float(k) / 4.0)
		var plateau := art._cyl(root, "CitadelCliff",
			Vector3(pp.x, 8.0, pp.z), 30.0 - k * 2.0, 38.0,
			rock if k % 2 == 0 else rock_dark, 24.0 - k * 2.0,
			Vector3(0, float(k) * 0.7, 0), 9, false)
		plateau.visibility_range_end = 340.0
	var top := art._box(root, "CitadelPlateauTop",
		Vector3(1712, 25.7, -1662), Vector3(95, 0.7, 95),
		art._mat("cobble", Vector3(16, 16, 1), Color(0.42, 0.44, 0.48)),
		true, Vector3(0, yaw, 0), false)
	top.visibility_range_end = 300.0
	# LEFT far below: dark river + waterfall into ravine.
	_river_mat = StandardMaterial3D.new()
	_river_mat.albedo_color = Color(0.1, 0.28, 0.55, 0.9)
	_river_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_river_mat.roughness = 0.12
	_river_mat.metallic = 0.15
	_river_mat.emission_enabled = true
	_river_mat.emission = Color(0.08, 0.22, 0.55)
	_river_mat.emission_energy_multiplier = 0.4
	var mid := (approach_from + gate) * 0.5
	var length := approach_from.distance_to(gate)
	var river_mid: Vector3 = mid + side * 20.0
	var river := art._box(root, "RavineRiver",
		Vector3(river_mid.x, -6.0, river_mid.z),
		Vector3(11.0, 0.3, length + 60.0), _river_mat,
		false, Vector3(0, yaw, 0), false)
	river.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_waterfall_mat = StandardMaterial3D.new()
	_waterfall_mat.albedo_color = Color(0.55, 0.75, 0.95, 0.55)
	_waterfall_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_waterfall_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_waterfall_mat.emission_enabled = true
	_waterfall_mat.emission = Color(0.35, 0.55, 0.85)
	_waterfall_mat.emission_energy_multiplier = 0.7
	_waterfall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fall_pos: Vector3 = _cliff_path_point(0.62) + side * 15.0
	var fall := MeshInstance3D.new()
	fall.name = "BlueWaterfall"
	var fall_mesh := QuadMesh.new()
	fall_mesh.size = Vector2(8.0, 30.0)
	fall_mesh.material = _waterfall_mat
	fall.mesh = fall_mesh
	fall.position = Vector3(fall_pos.x, 2.0, fall_pos.z)
	fall.rotation.y = yaw + PI * 0.5
	fall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fall.visibility_range_end = 280.0
	root.add_child(fall)
	_fog_wisps_at(root, fall_pos + Vector3(0, -9, 0), 6, 7.0)
	# RIGHT far below: green hellfire fissures in the abyss.
	var fissure_mat := art._flat(Color(0.15, 0.9, 0.32), 2.2)
	for i in 7:
		var t := 0.12 + float(i) * 0.13
		var base: Vector3 = _cliff_path_point(t) - side * 17.0
		base.y = -5.0
		art._box(root, "HellfireFissure",
			base + Vector3(0, 0.1, 0),
			Vector3(_rng.randf_range(3.0, 5.5), 0.2,
				_rng.randf_range(0.6, 1.2)),
			fissure_mat, false,
			Vector3(0, _rng.randf() * TAU, 0), false)
		art._flame(root, base + Vector3(0, 1.2, 0),
			_rng.randf_range(3.2, 4.4), Color(0.2, 0.95, 0.35))
		if i % 2 == 0:
			art._torch_light(root, base + Vector3(0, 2.0, 0),
				Color(0.3, 0.95, 0.45), 1.4, 18.0, 1)
	# Grey fog layers along path + around spires.
	for i in 5:
		_fog_wisps_at(root, _cliff_path_point(0.25 + i * 0.17)
			+ Vector3(0, 3.0, 0), 5, 13.0)
	# Citadel on cliff top: gatehouse + massive keep/spires.
	var stone := art._mat("castle_brick", Vector3(8, 6, 1),
		Color(0.66, 0.68, 0.74))
	var roof := art._mat("roof", Vector3(4, 3, 1),
		Color(0.18, 0.2, 0.28))
	var gate_root := Node3D.new()
	gate_root.name = "CitadelGate"
	gate_root.position = gate
	gate_root.rotation.y = yaw
	root.add_child(gate_root)
	for s in [-1.0, 1.0]:
		art._cyl(gate_root, "GateTower", Vector3(s * 5.6, 8, 0),
			2.9, 16, stone, 2.4, Vector3.ZERO, 10, true)
		art._cyl(gate_root, "GateSpire", Vector3(s * 5.6, 18.8, 0),
			3.4, 6.0, roof, 0.15, Vector3.ZERO, 10)
		art._box(gate_root, "CitadelWall", Vector3(s * 14, 5, 0),
			Vector3(12, 10, 2.4), stone, true)
	art._box(gate_root, "GateArchTop", Vector3(0, 9.6, 0),
		Vector3(9.2, 3.6, 2.6), stone, true)
	var keep := Node3D.new()
	keep.name = "CitadelKeep"
	keep.position = citadel
	keep.rotation.y = yaw
	root.add_child(keep)
	art._box(keep, "KeepBody", Vector3(0, 18, 0),
		Vector3(24, 36, 21), stone, true)
	for corner in [Vector3(-12, 0, -10), Vector3(12, 0, -10),
			Vector3(-12, 0, 10), Vector3(12, 0, 10),
			Vector3(0, 0, -12), Vector3(-7, 0, 12)]:
		art._cyl(keep, "KeepTower", corner + Vector3(0, 16, 0),
			3.4, 32, stone, 2.8, Vector3.ZERO, 10, true)
		art._cyl(keep, "KeepSpire", corner + Vector3(0, 36.5, 0),
			4.0, 9.0, roof, 0.12, Vector3.ZERO, 10)
	art._cyl(keep, "CentralSpire", Vector3(0, 38, 0),
		5.0, 24, stone, 0.4, Vector3.ZERO, 10, true)
	art._cyl(keep, "CentralSpireRoof", Vector3(0, 53, 0),
		3.2, 8.0, roof, 0.1, Vector3.ZERO, 10)
	for i in 7:
		art._box(keep, "CitadelWindow",
			Vector3(-9.0 + i * 3.0, 16.0, -10.56),
			Vector3(1.2, 3.0, 0.12),
			art._mat("stained_glass", Vector3.ONE,
				Color(0.85, 0.7, 0.45), 1.2),
			false, Vector3.ZERO, false)
	_fog_wisps_at(root, citadel + Vector3(0, 30, 0), 9, 30.0)
	_fog_wisps_at(root, gate + Vector3(0, 10, 0), 6, 18.0)
	art._label(root, "Ravine Citadel",
		gate + Vector3(0, 15.5, 0), Color(0.8, 0.85, 0.9), 0.014)


func _fog_wisps_at(parent: Node, centre: Vector3, count: int,
		radius: float) -> void:
	var holder := Node3D.new()
	holder.position = centre
	parent.add_child(holder)
	_fog_wisps(holder, count, radius)


# ------------------------------------------------------------------
# Hero GLB pack (CC0, res://assets/models/hero_glb/)
# Models are normalized ~1.9 m tall, centred origin.
# ------------------------------------------------------------------

const HERO_DIR := "res://assets/models/hero_glb/"


func _hero(parent: Node, file: String, pos: Vector3,
		target_h: float, yaw: float = 0.0) -> Node3D:
	var scene := load(HERO_DIR + file) as PackedScene
	if scene == null:
		return null
	var inst := scene.instantiate() as Node3D
	inst.name = "Hero_" + file.get_basename()
	var k := target_h / 1.9
	inst.scale = Vector3.ONE * k
	inst.position = pos + Vector3(0, target_h * 0.5, 0)
	inst.rotation.y = yaw
	parent.add_child(inst)
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			(n as MeshInstance3D).visibility_range_end = 240.0
			(n as MeshInstance3D).visibility_range_end_margin = 40.0
	return inst


func _build_hero_models() -> void:
	# Citadel: castle + gargoyles at gate, dragon skull, chest.
	var cit := _chunk_holder(Vector3(1750, 0, -1700))
	_hero(cit, "castle_medieval__medieval-stone-castle.glb",
		Vector3(1792, 26, -1752), 52.0, 2.35)
	_hero(cit, "gargoyle__stone-gargoyle-statue.glb",
		Vector3(1664, 26, -1614), 5.5, 2.35)
	_hero(cit, "gargoyle__stone-gargoyle-statue.glb",
		Vector3(1684, 26, -1634), 5.5, 2.35)
	_hero(cit, "dragon_skull__fantasy-dragon-skull.glb",
		Vector3(1700, 26, -1646), 4.5, 2.35)
	_hero(cit, "treasure_chest__closed-wooden-treasure-chest.glb",
		Vector3(1668, 26, -1608), 1.4, 0.8)
	_hero(cit, "gothic_cathedral__gothic-stone-cathedral.glb",
		Vector3(1718, 26, -1738), 46.0, 2.35)
	# Cathedral at Ashen Chapel; ruins at North Ruin/Sunken Tower.
	_hero(_chunk_holder(Vector3(650, 0, -1150)),
		"gothic_cathedral__gothic-stone-cathedral.glb",
		Vector3(672, 0, -1172), 38.0, 0.6)
	_hero(_chunk_holder(Vector3(-1750, 0, -100)),
		"castle_ruins__castle-ruins.glb",
		Vector3(-1728, 0, -122), 30.0, 1.2)
	_hero(_chunk_holder(Vector3(1050, 0, 750)),
		"castle_ruins__castle-ruins.glb",
		Vector3(1074, 0, 728), 26.0, -0.7)
	# Graveyard hero tombstone/cross + lantern + chest.
	var grave := _chunk_holder(Vector3(-1700, 0, 1300))
	_hero(grave, "tombstone__stone-tombstone.glb",
		Vector3(-1692, 0, 1292), 3.2, 0.3)
	_hero(grave, "gravestone__stone-cross-gravestone.glb",
		Vector3(-1708, 0, 1294), 3.4, -0.2)
	_hero(grave, "lantern_medieval__iron-lantern.glb",
		Vector3(-1696, 0, 1324), 2.6, 0.0)
	_hero(grave, "treasure_chest__closed-wooden-treasure-chest.glb",
		Vector3(-1714, 0, 1318), 1.3, 1.1)
	# Knight-on-horseback statue + hero campfire at Westwatch.
	var west := _chunk_holder(Vector3(-900, 0, 700))
	_hero(west, "horse_realistic__knight-on-horseback.glb",
		Vector3(-888, 0, 688), 4.6, 2.2)
	_hero(west, "campfire__burning-campfire.glb",
		Vector3(-906, 0, 706), 1.6, 0.0)
	_hero(_chunk_holder(Vector3(1150, 0, -850)),
		"campfire__burning-campfire.glb",
		Vector3(1142, 0, -842), 1.6, 0.0)
	_hero(_chunk_holder(Vector3(262, 0, -40)),
		"dragon_skull__fantasy-dragon-skull.glb",
		Vector3(246, 0, -28), 6.0, -1.57)


# ------------------------------------------------------------------
# Surreal beings (original procedural): colossal eye mountain,
# moon-face beings, blue veined demon face, flying witches,
# purple nebula + crescent moon. Animated in _process; Mission
# eerie (eyes track, grin widens), Chill calm.
# ------------------------------------------------------------------

func _build_surreal_beings() -> void:
	var root := Node3D.new()
	root.name = "SurrealBeings"
	add_child(root)
	# Colossal eye mountain west of the Dark Fortress.
	var eye_mtn := Node3D.new()
	eye_mtn.name = "EyeMountain"
	eye_mtn.position = Vector3(-150, 0, -210)
	root.add_child(eye_mtn)
	art._cyl(eye_mtn, "EyeMountainPeak", Vector3(0, 34, 0),
		46.0, 68.0, art._mat("rock_face", Vector3(10, 8, 1),
			Color(0.42, 0.44, 0.52)), 6.0, Vector3.ZERO, 9, true)
	var eye_white := art._sphere(eye_mtn, "GiantEye",
		Vector3(20, 44, 26), 11.0,
		art._flat(Color(0.92, 0.95, 0.9), 0.35), Vector3(1, 0.72, 0.45), false)
	eye_white.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	art._sphere(eye_mtn, "GiantIris", Vector3(24.5, 44, 30.5), 5.2,
		art._flat(Color(0.15, 0.95, 0.4), 1.4), Vector3(1, 1, 0.4), false)
	_eye_pupil = art._sphere(eye_mtn, "GiantPupil",
		Vector3(26.5, 44, 32.5), 2.3,
		art._flat(Color(0.02, 0.05, 0.03), 0.2), Vector3(1, 1, 0.4), false)
	_eye_lid = art._sphere(eye_mtn, "GiantEyelid",
		Vector3(20, 52, 26), 11.4,
		art._mat("rock_face", Vector3(6, 4, 1), Color(0.4, 0.42, 0.5)),
		Vector3(1, 0.25, 0.5), false)
	# Moon-face beings: fortress (pale) + citadel (green).
	_moon_faces.append(_moon_face(root, Vector3(90, 78, -260),
		17.0, Color(0.9, 0.88, 0.78)))
	_moon_faces.append(_moon_face(root, Vector3(1785, 92, -1785),
		20.0, Color(0.55, 0.95, 0.6)))
	# Giant blue veined demon face in the citadel sky.
	_demon_face = Node3D.new()
	_demon_face.name = "BlueDemonFace"
	_demon_face.position = Vector3(1870, 102, -1540)
	root.add_child(_demon_face)
	art._sphere(_demon_face, "DemonHead", Vector3.ZERO, 24.0,
		art._flat(Color(0.25, 0.45, 0.95), 0.5), Vector3(1, 1.15, 0.55), false)
	for side in [-1.0, 1.0]:
		art._sphere(_demon_face, "DemonEye",
			Vector3(side * 8.5, 5, 12.5), 3.0,
			art._flat(Color(1.0, 0.85, 0.3), 1.8), Vector3(1, 0.6, 0.4), false)
		art._cyl(_demon_face, "DemonHorn",
			Vector3(side * 17, 22, 0), 3.2, 17.0,
			art._flat(Color(0.16, 0.2, 0.45), 0.3), 0.4,
			Vector3(0, 0, side * -0.55), 8)
		for v in 4:
			art._box(_demon_face, "DemonVein",
				Vector3(side * (4.0 + v * 3.4), 13.0 - v * 5.0, 12.8),
				Vector3(0.55, 7.0, 0.4),
				art._flat(Color(0.1, 0.2, 0.75), 1.1), false,
				Vector3(0, 0, side * 0.5), false)
	art._box(_demon_face, "DemonMouth", Vector3(0, -11, 12.6),
		Vector3(15, 1.6, 0.5), art._flat(Color(0.05, 0.08, 0.3), 0.6),
		false, Vector3.ZERO, false)
	for i in 6:
		art._cyl(_demon_face, "DemonFang",
			Vector3(-6.2 + i * 2.5, -13.2, 12.6), 0.55, 3.4,
			art._flat(Color(0.95, 0.95, 0.9), 0.4), 0.05,
			Vector3(PI, 0, 0), 6)
	# Purple nebula wisps + crescent moon over the citadel.
	var nebula_mat := StandardMaterial3D.new()
	nebula_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	nebula_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	nebula_mat.albedo_color = Color(0.55, 0.25, 0.95, 0.16)
	nebula_mat.disable_fog = true
	for i in 9:
		var wisp := MeshInstance3D.new()
		wisp.name = "NebulaWisp"
		var sm := SphereMesh.new()
		sm.radius = _rng.randf_range(38.0, 75.0)
		sm.height = sm.radius * 0.5
		sm.radial_segments = 12
		sm.rings = 6
		sm.material = nebula_mat
		wisp.mesh = sm
		wisp.position = Vector3(1750 + _rng.randf_range(-260, 260),
			_rng.randf_range(95, 150), -1700 + _rng.randf_range(-260, 260))
		wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(wisp)
	var crescent := MeshInstance3D.new()
	crescent.name = "CrescentMoon"
	var torus := TorusMesh.new()
	torus.inner_radius = 13.0
	torus.outer_radius = 16.5
	torus.rings = 32
	torus.ring_segments = 8
	var cm := StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.albedo_color = Color(0.95, 0.92, 0.75)
	cm.emission_enabled = true
	cm.emission = Color(0.9, 0.85, 0.6)
	cm.emission_energy_multiplier = 1.6
	cm.disable_fog = true
	torus.material = cm
	crescent.mesh = torus
	crescent.position = Vector3(1560, 118, -1820)
	crescent.rotation = Vector3(0.3, 0.5, 0.9)
	crescent.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(crescent)
	_build_witch_coven(root)

const COVEN_DIR := "res://assets/models/witch_citadel/"


func _coven(parent: Node, file: String, pos: Vector3,
		target_h: float, yaw: float = 0.0) -> Node3D:
	var path := COVEN_DIR + file
	if not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var inst := scene.instantiate() as Node3D
	inst.name = "Coven_" + file.get_basename()
	var k := target_h / 1.9
	inst.scale = Vector3.ONE * k
	inst.position = pos + Vector3(0, target_h * 0.5, 0)
	inst.rotation.y = yaw + PI # pack faces +Z, game faces -Z
	parent.add_child(inst)
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			(n as MeshInstance3D).visibility_range_end = 260.0
			(n as MeshInstance3D).visibility_range_end_margin = 40.0
			(n as MeshInstance3D).cast_shadow = \
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return inst


## Witch coven (v0.4.4): NO flying knights anywhere — broom
## witches/warlocks hover, lich/reaper/dark-angel circle the
## spires, plague doctor + skeleton mage hold the courtyard.
func _build_witch_coven(root: Node3D) -> void:
	var flyers := [
		["witch__medieval-witch-character.glb", Color(0.65, 0.35, 1.0)],
		["witch__female-sorceress.glb", Color(0.35, 1.0, 0.55)],
		["warlock__hooded-necromancer-character.glb",
			Color(0.45, 0.3, 0.95)],
	]
	for i in flyers.size():
		var witch := Node3D.new()
		witch.name = "FlyingWitch"
		root.add_child(witch)
		_coven(witch, flyers[i][0], Vector3(0, 0.35, 0), 2.5, 0.0)
		var broom := _coven(witch, "prop__witch-broom.glb",
			Vector3(0, -0.55, 0.4), 2.6, 0.0)
		if broom != null:
			broom.rotation.x = deg_to_rad(82.0)
		# Mist trail.
		var mist := GPUParticles3D.new()
		mist.name = "MistTrail"
		mist.amount = 14
		mist.lifetime = 1.1
		mist.local_coords = false
		mist.visibility_aabb = AABB(Vector3(-6, -6, -6),
			Vector3(12, 12, 12))
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, -0.4, 1)
		pm.spread = 35.0
		pm.initial_velocity_min = 1.2
		pm.initial_velocity_max = 2.6
		pm.gravity = Vector3.ZERO
		pm.scale_min = 0.7
		pm.scale_max = 1.6
		var c: Color = flyers[i][1]
		pm.color = Color(c.r, c.g, c.b, 0.4)
		mist.process_material = pm
		var quad := QuadMesh.new()
		quad.size = Vector2(0.55, 0.55)
		var qm := StandardMaterial3D.new()
		qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		qm.albedo_color = Color(c.r, c.g, c.b, 0.35)
		quad.material = qm
		mist.draw_pass_1 = quad
		mist.position = Vector3(0, 0.2, 1.4)
		witch.add_child(mist)
		_witches.append({"node": witch,
			"phase": TAU * float(i) / 3.0,
			"radius": 30.0 + i * 6.0, "height": 56.0 + i * 3.0,
			"elite": false, "bolt": flyers[i][1]})
	var elites := [
		["warlock__lich-undead-sorcerer.glb", Color(0.4, 0.9, 1.0)],
		["citadel__grim-reaper-character.glb", Color(0.7, 0.7, 0.85)],
		["guardian__dark-angel-with-black-wings.glb",
			Color(0.85, 0.3, 0.9)],
	]
	for i in elites.size():
		var elite := Node3D.new()
		elite.name = "SpireElite"
		root.add_child(elite)
		_coven(elite, elites[i][0], Vector3.ZERO, 3.4, 0.0)
		_witches.append({"node": elite,
			"phase": TAU * float(i) / 3.0 + 1.1,
			"radius": 46.0 + i * 7.0, "height": 74.0 + i * 4.0,
			"elite": true, "bolt": elites[i][1]})
	# Courtyard (grounded, plateau y=26): plague doctor,
	# skeleton mage, bubbling cauldron, spell book, staff, hat.
	var court := _chunk_holder(Vector3(1750, 0, -1700))
	_coven(court, "cultist__plague-doctor-character.glb",
		Vector3(1688, 26, -1622), 1.85, 2.4)
	_coven(court, "warlock__skeleton-mage-character.glb",
		Vector3(1696, 26, -1630), 1.9, 2.1)
	_coven(court, "prop__witch-cauldron.glb",
		Vector3(1692, 26, -1626), 1.15, 0.4)
	_coven(court, "prop__witch-spell-book.glb",
		Vector3(1690.4, 26.55, -1624.2), 0.55, 0.8)
	_coven(court, "prop__wizard-staff.glb",
		Vector3(1697.2, 26, -1629), 1.9, 0.0)
	_coven(court, "prop__pointed-witch-hat.glb",
		Vector3(1686.8, 26.7, -1620.6), 0.6, 0.5)
	_cauldron_brew = art._sphere(court, "CauldronBrew",
		Vector3(1692, 27.02, -1626), 0.42,
		art._flat(Color(0.3, 1.0, 0.4), 1.6),
		Vector3(1, 0.35, 1), false)
	art._flame(court, Vector3(1692, 26.75, -1626), 0.8,
		Color(0.35, 1.0, 0.45))
	# Ravens: one MultiMesh, transforms animated in _animate.
	var raven_path := COVEN_DIR + "ambient__common-raven.glb"
	if ResourceLoader.exists(raven_path):
		var raven_scene := load(raven_path) as PackedScene
		var probe := raven_scene.instantiate()
		var mesh: Mesh = null
		var stack: Array = [probe]
		while not stack.is_empty() and mesh == null:
			var n: Node = stack.pop_back()
			if n is MeshInstance3D:
				mesh = (n as MeshInstance3D).mesh
			for c in n.get_children():
				stack.append(c)
		probe.free()
		if mesh != null:
			_ravens = MultiMesh.new()
			_ravens.transform_format = MultiMesh.TRANSFORM_3D
			_ravens.mesh = mesh
			_ravens.instance_count = 24
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Ravens"
			mmi.multimesh = _ravens
			mmi.custom_aabb = AABB(Vector3(1600, 20, -1850),
				Vector3(320, 130, 320))
			mmi.visibility_range_end = 280.0
			mmi.cast_shadow = \
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mmi)


func _moon_face(parent: Node, pos: Vector3, radius: float,
		tint: Color) -> Node3D:
	var face := Node3D.new()
	face.name = "MoonFaceBeing"
	face.position = pos
	parent.add_child(face)
	art._sphere(face, "MoonHead", Vector3.ZERO, radius,
		art._flat(tint, 0.55), Vector3(1, 1, 0.42), false)
	for side in [-1.0, 1.0]:
		var eye := art._sphere(face, "MoonEye",
			Vector3(side * radius * 0.36, radius * 0.22, radius * 0.4),
			radius * 0.13, art._flat(Color(0.08, 0.1, 0.08), 0.8),
			Vector3(1, 0.55, 0.4), false)
		eye.name = "MoonEyeL" if side < 0.0 else "MoonEyeR"
	var grin := MeshInstance3D.new()
	grin.name = "MoonGrin"
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.42
	torus.outer_radius = radius * 0.5
	torus.rings = 28
	torus.ring_segments = 6
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = Color(0.1, 0.12, 0.1)
	torus.material = gm
	grin.mesh = torus
	grin.position = Vector3(0, -radius * 0.08, radius * 0.4)
	grin.rotation.x = deg_to_rad(18.0)
	grin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	face.add_child(grin)
	face.set_meta("grin", grin)
	return face


func _cast_coven_bolt(player: Node3D) -> void:
	if _witches.is_empty():
		return
	var entry: Dictionary = _witches[
		int(_time * 7.0) % _witches.size()]
	var witch: Node3D = entry["node"]
	var color: Color = entry["bolt"]
	var bolt := MeshInstance3D.new()
	bolt.name = "CovenBolt"
	var sm := SphereMesh.new()
	sm.radius = 0.32
	sm.height = 0.64
	sm.radial_segments = 10
	sm.rings = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 3.5
	sm.material = mat
	bolt.mesh = sm
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bolt)
	bolt.global_position = witch.global_position
	var target := player.global_position + Vector3(0, 1.2, 0)
	var tw := create_tween()
	tw.tween_property(bolt, "global_position", target, 1.15)
	tw.tween_callback(func() -> void:
		if is_instance_valid(player) \
				and bolt.global_position.distance_to(
					player.global_position) < 2.6:
			var combat := player.get_node_or_null("Combat")
			if combat != null and combat.has_method("take_damage"):
				combat.call("take_damage", 9.0)
		bolt.queue_free())


func _animate_surreal() -> void:
	var chill := GameState.is_chill()
	var speed := 0.45 if chill else 1.0
	var t := _time * speed
	# Coven circles the spires. Chill: passive. Mission + player
	# near citadel: swoop lower and cast bolts at the player.
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var aggro := not chill and player != null \
		and player.global_position.distance_to(
			Vector3(1750, 26, -1700)) < 170.0
	for entry in _witches:
		var witch: Node3D = entry["node"]
		var a: float = t * (0.42 if aggro else 0.3) \
			+ float(entry["phase"])
		var r: float = entry["radius"]
		var h: float = entry["height"]
		if aggro and not bool(entry["elite"]):
			var swoop := 0.5 + 0.5 * sin(t * 0.9
				+ float(entry["phase"]) * 2.0)
			r = lerpf(r, 15.0, swoop * 0.75)
			h = lerpf(h, player.global_position.y + 7.0,
				swoop * 0.8)
		witch.position = Vector3(1750 + cos(a) * r,
			h + sin(t * 1.7 + float(entry["phase"])) * 2.0,
			-1700 + sin(a) * r)
		witch.rotation = Vector3(0.22, -a - PI * 0.5, 0.3)
	if aggro:
		_bolt_timer -= 0.016
		if _bolt_timer <= 0.0:
			_bolt_timer = 2.6
			_cast_coven_bolt(player)
	# Ravens wheel over the citadel (one MultiMesh).
	if _ravens != null:
		for i in _ravens.instance_count:
			var ra := t * 0.5 + TAU * float(i) / 24.0
			var rr := 38.0 + fmod(float(i) * 7.3, 30.0)
			var pos := Vector3(1750 + cos(ra) * rr,
				66.0 + sin(t * 1.3 + i) * 4.0
				+ fmod(float(i) * 3.1, 14.0),
				-1700 + sin(ra) * rr)
			var basis := Basis(Vector3.UP, -ra - PI * 0.5) \
				.scaled(Vector3.ONE * 0.55)
			_ravens.set_instance_transform(i,
				Transform3D(basis, pos))
	# Cauldron brew bubbles.
	if _cauldron_brew != null:
		var bub := 1.0 + sin(_time * 3.4) * 0.14
		_cauldron_brew.scale = Vector3(bub, 0.35
			+ sin(_time * 4.7) * 0.1, bub)
	# Eye mountain blinks; pupil tracks the player in Mission.
	if _eye_lid != null:
		var blink := pow(maxf(0.0, sin(_time * 0.55)), 24.0)
		_eye_lid.position.y = 52.0 - blink * 9.0
	if _eye_pupil != null:
		if player != null and not chill:
			var rel := player.global_position - Vector3(-150, 44, -210)
			_eye_pupil.position = Vector3(
				26.5 + clampf(rel.x * 0.012, -2.4, 2.4),
				44.0 + clampf(rel.y * 0.01, -1.6, 1.6), 32.5)
	# Moon faces bob, eyes blink, grin widens in Mission.
	for i in _moon_faces.size():
		var face: Node3D = _moon_faces[i]
		face.position.y += sin(t * 0.7 + i * 2.1) * 0.012
		face.rotation.z = sin(t * 0.4 + i) * 0.06
		var grin := face.get_meta("grin") as Node3D
		if grin != null:
			var w := 1.0 + (0.0 if chill else 0.16 * (0.5 + 0.5 * sin(t * 0.9)))
			grin.scale = Vector3(w, 0.62, 1.0)
		for eye_name in ["MoonEyeL", "MoonEyeR"]:
			var eye := face.find_child(eye_name, false, false) as Node3D
			if eye != null:
				var open := 0.25 if chill else 1.0 - pow(maxf(0.0, sin(t * 0.8 + i)), 18.0) * 0.85
				eye.scale.y = open
	if _demon_face != null:
		_demon_face.position.y = 102.0 + sin(t * 0.5) * 3.0
		_demon_face.rotation.y = sin(t * 0.23) * 0.14


const MONSTER_DIR := "res://assets/models/monsters/"
const SETTLEMENTS: Array = [
	Vector3(0, 0, 150), Vector3(-27, 0, 82), Vector3(48, 0, 88),
	Vector3(-58, 0, 18), Vector3(-8, 0, 4), Vector3(30, 0, 40),
	Vector3(-900, 0, 700), Vector3(1150, 0, -850)]


## Pooled zone monsters (fixed set, PerfManager sleeps far
## actors). Grounded GLB visuals, never within 80 m of a village.
func _zone_monster(pos: Vector3, file: String, display: String,
		hp: float, dmg: float, height: float) -> void:
	for c in SETTLEMENTS:
		if Vector2(pos.x - c.x, pos.z - c.z).length() < 80.0:
			push_warning("monster too close to village " + str(pos))
			return
	var scene := load("res://scenes/characters/enemy.tscn") \
		as PackedScene
	if scene == null:
		return
	var enemy := scene.instantiate() as CharacterBody3D
	enemy.name = display.replace(" ", "")
	enemy.position = pos
	enemy.set("max_hp", hp)
	enemy.set("attack_damage", dmg)
	enemy.set("move_speed", 3.4)
	enemy.set("aggro_range", 16.0)
	enemy.set("enemy_type", "zone_monster")
	enemy.set("display_name", display)
	enemy.set_meta("zone_monster", file)
	add_child(enemy)
	enemy.add_to_group("zone_monsters")
	CharacterVisuals.strip_old_visuals(enemy)
	var holder := Node3D.new()
	holder.name = "Visuals"
	holder.set_meta("hero_glb", file)
	enemy.add_child(holder)
	var path := MONSTER_DIR + file
	if ResourceLoader.exists(path):
		var glb := (load(path) as PackedScene).instantiate() as Node3D
		glb.name = "MonsterGLB"
		var k := height / 1.9
		glb.scale = Vector3.ONE * k
		glb.position = Vector3(0, height * 0.5, 0)
		glb.rotation.y = PI
		holder.add_child(glb)
		var stack: Array = [glb]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
			if n is MeshInstance3D:
				(n as MeshInstance3D).visibility_range_end = 90.0
				(n as MeshInstance3D).cast_shadow = \
					GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_monster_zones() -> void:
	# Hellfire + throne (citadel plateau y=26).
	_zone_monster(Vector3(1706, 26, -1660),
		"demon__horned-red-demon.glb", "Horned Demon", 260, 24, 2.5)
	_zone_monster(Vector3(1714, 26, -1652),
		"demon__imp-creature.glb", "Hell Imp", 110, 15, 1.3)
	_zone_monster(Vector3(1698, 26, -1668),
		"hellfire__hellhound-creature.glb", "Hellhound", 170, 20, 1.5)
	_zone_monster(Vector3(1762, 26, -1722),
		"demon__armored-demon-lord.glb", "Demon Lord", 650, 34, 3.1)
	# Citadel courtyard cult.
	_zone_monster(Vector3(1682, 26, -1616),
		"citadel__stone-gargoyle-creature.glb", "Stone Gargoyle",
		220, 21, 2.2)
	_zone_monster(Vector3(1700, 26, -1638),
		"cultist__medieval-monk-in-brown-robe.glb", "Dark Monk",
		130, 14, 1.8)
	_zone_monster(Vector3(1676, 26, -1632),
		"cultist__priest-in-black-cassock.glb", "Black Priest",
		150, 17, 1.85)
	# Haunted forest east: goblin / shaman / mushroom.
	_zone_monster(Vector3(196, 0, -30),
		"goblin__fantasy-goblin.glb", "Forest Goblin", 85, 13, 1.35)
	_zone_monster(Vector3(188, 0, -48),
		"goblin__goblin-shaman.glb", "Goblin Shaman", 120, 17, 1.5)
	_zone_monster(Vector3(206, 0, -62),
		"forest__walking-mushroom-creature.glb",
		"Walking Mushroom", 140, 15, 1.6)
	# Scarecrows on far roads.
	_zone_monster(Vector3(-420, 0, 430),
		"scarecrow__scarecrow-character.glb", "Road Scarecrow",
		160, 18, 2.1)
	_zone_monster(Vector3(620, 0, 420),
		"scarecrow__scarecrow-character.glb", "Road Scarecrow",
		160, 18, 2.1)
	# Graveyard undead.
	_zone_monster(Vector3(-1688, 0, 1288),
		"undead__skeleton-warrior.glb", "Skeleton Warrior",
		150, 18, 1.85)
	_zone_monster(Vector3(-1712, 0, 1312),
		"undead__skeleton-archer.glb", "Skeleton Archer",
		120, 16, 1.8)
	_zone_monster(Vector3(-1696, 0, 1320),
		"undead__crawling-zombie.glb", "Crawling Zombie",
		180, 19, 1.2)


## Eye-mountain weenie behind the citadel + blinking sun/moon.
func _build_eye_weenie() -> void:
	var eye := EyeMountainWeenie.new()
	eye.name = "EyeMountainWeenie"
	eye.position = Vector3(1905, 0, -1905)
	eye.mountain_height = 170.0
	eye.base_radius = 85.0
	eye.iris_color = Color(0.15, 0.95, 0.45)
	add_child(eye)
	var faces := BlinkingCelestialFaces.new()
	faces.name = "BlinkingSunMoon"
	faces.sun_position = Vector3(1520, 150, -1900)
	faces.moon_position = Vector3(1980, 135, -1560)
	faces.face_scale = 26.0
	add_child(faces)


# ------------------------------------------------------------------
# Night graveyard wave (Mission only; Chill stays peaceful)
# ------------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	_animate_surreal()
	if _waterfall_mat != null:
		_waterfall_mat.uv1_offset.y = fmod(_time * 0.85, 1.0)
	if _river_mat != null:
		_river_mat.uv1_offset.y = fmod(_time * 0.12, 1.0)
	# Cliff fall = death/respawn at path foot (vertigo drop).
	var _fp := get_tree().get_first_node_in_group("player") as Node3D
	if _fp != null and _fp.global_position.x > 1450.0 \
			and _fp.global_position.z < -1400.0 \
			and _fp.global_position.y < -6.0:
		_fp.global_position = Vector3(1548, 1.2, -1498)
		if _fp is CharacterBody3D:
			(_fp as CharacterBody3D).velocity = Vector3.ZERO
		var _fh := get_tree().get_first_node_in_group("horse") as Node3D
		if _fh != null and _fh.global_position.y < -6.0:
			_fh.global_position = Vector3(1544, 0.4, -1494)
	_chunk_timer -= delta
	if _chunk_timer <= 0.0:
		_chunk_timer = 0.5
		_update_chunks()
	_wave_timer -= delta
	if _wave_timer > 0.0:
		return
	_wave_timer = 2.0
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle != null and cycle.has_method("darkness_factor"):
		_darkness = float(cycle.darkness_factor())
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var near_graveyard := player.global_position.distance_to(
		Vector3(-1700, 0, 1300)) < 90.0
	if not near_graveyard or _darkness < 0.55:
		return
	if GameState.is_chill():
		return # Chill: ghosts rest, no wave, ever.
	var night_id := int(_time / 240.0)
	if _wave_spawned_night == night_id:
		return
	_wave_spawned_night = night_id
	_spawn_grave_wave()


func _spawn_grave_wave() -> void:
	var scene := load("res://scenes/characters/enemy.tscn") as PackedScene
	if scene == null:
		return
	var kinds := [["skeleton", "Grave Ghost"], ["skeleton", "Zombie"],
		["imp", "Grave Wisp"], ["skeleton", "Zombie"],
		["skeleton", "Grave Ghost"], ["imp", "Grave Wisp"]]
	for i in kinds.size():
		var spot: Vector3 = _grave_spots[
			(i * 5 + 3) % _grave_spots.size()]
		var enemy := scene.instantiate() as CharacterBody3D
		enemy.name = String(kinds[i][1]).replace(" ", "") + str(i)
		enemy.position = spot + Vector3(0, -1.15, 0) # rise up
		enemy.set("max_hp", 95.0)
		enemy.set("attack_damage", 13.0)
		enemy.set("move_speed", 3.1)
		enemy.set("aggro_range", 22.0)
		enemy.set("enemy_type", kinds[i][0])
		enemy.set("display_name", kinds[i][1])
		enemy.set_meta("enemy_type", kinds[i][0])
		add_child(enemy)
		enemy.add_to_group("graveyard_wave")
		CharacterVisuals.strip_old_visuals(enemy)
		CharacterVisuals.build_enemy_type(enemy, kinds[i][0])
		var label := enemy.get_node_or_null("NameLabel") as Label3D
		if label != null:
			label.text = kinds[i][1]
		# Rise from the grave over ~2.2 s, then EnemyAI takes over.
		var tween := create_tween()
		tween.tween_property(enemy, "position:y",
			spot.y + 0.05, 2.2).set_trans(Tween.TRANS_SINE)
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast("The Cursed Graveyard stirs...")
