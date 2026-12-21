extends Node3D
## VillageBuilder — v0.4.2 dense towns from the CC0 village GLB
## pack (res://assets/models/village_glb/).
##
## Capital +84 buildings, outer villages +50-56 each, plus
## Westwatch/Ember Pass hamlets. Buildings are MultiMesh per
## model type per village (few draw calls), visibility-ranged
## (LOD culling), village holders hidden beyond 420 m (chunk
## culling), and box collision shapes are only enabled when the
## player is within 75 m (near-only collision) — Low stays 30+.

const DIR := "res://assets/models/village_glb/"
const TYPES: Array = [
	["house__low-poly-medieval-house.glb", 7.5],
	["house__medieval-house.glb", 8.5],
	["house__medieval-timber-frame-house.glb", 8.0],
	["tavern__medieval-timber-tavern.glb", 9.5],
	["blacksmith__medieval-blacksmith-forge.glb", 7.0],
	["market__wooden-market-stall.glb", 4.2],
	["well__old-stone-wishing-well.glb", 3.2],
	["watchtower__low-poly-wooden-watchtower.glb", 11.0],
	["windmill__medieval-windmill.glb", 13.0],
]
# name, centre, added buildings, ring radius, seed
const TOWNS: Array = [
	["Capital", Vector3(-8, 0, 4), 92, 66.0, 11],
	["Emberford", Vector3(0, 0, 150), 62, 56.0, 22],
	["Willowmere", Vector3(-27, 0, 82), 58, 50.0, 33],
	["Stonepeak", Vector3(-58, 0, 18), 58, 50.0, 44],
	["Mushroom Outpost", Vector3(48, 0, 88), 56, 48.0, 55],
	["Westwatch", Vector3(-900, 0, 700), 42, 40.0, 66],
	["Ember Pass", Vector3(1150, 0, -850), 42, 40.0, 77],
]

var art: ArtBuilder
var building_counts: Dictionary = {}
var _holders: Array = [] # {root, centre}
var _colliders: Array = [] # {shape, pos}
var _timer: float = 0.0
var _meshes: Dictionary = {}


func setup(main: Node3D, art_builder: ArtBuilder) -> void:
	art = art_builder
	add_to_group("village_builder")
	for town in TOWNS:
		_build_town(town[0], town[1], town[2], town[3], town[4])
	print("VillageBuilder building counts: ", building_counts)


func _mesh_for(file: String) -> Mesh:
	if _meshes.has(file):
		return _meshes[file]
	var scene := load(DIR + file) as PackedScene
	if scene == null:
		return null
	var inst := scene.instantiate()
	var found: Mesh = null
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and found == null:
			found = (n as MeshInstance3D).mesh
	inst.free()
	_meshes[file] = found
	return found


func _build_town(town_name: String, centre: Vector3, count: int,
		radius: float, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919
	var holder := Node3D.new()
	holder.name = "Town_" + town_name.replace(" ", "")
	add_child(holder)
	_holders.append({"root": holder, "centre": centre})
	var by_type: Dictionary = {}
	var placed := 0
	var tries := 0
	while placed < count and tries < count * 120:
		tries += 1
		# Streets: concentric rings + radial lanes; buildings sit
		# in blocks between streets, facing the nearest street.
		var ring := rng.randi_range(1, 4)
		var r := radius * (0.34 + 0.2 * ring) \
			+ rng.randf_range(-3.0, 3.0)
		var angle := rng.randf() * TAU
		# Keep radial street lanes (every 45 deg) clear.
		var lane := fposmod(angle, PI / 4.0)
		if lane < 0.09 or lane > PI / 4.0 - 0.09:
			continue
		var pos := centre + Vector3(cos(angle) * r, 0, sin(angle) * r)
		# Keep the main north-south road + core clear.
		if absf(pos.x) < 7.0 and pos.z > -90.0 and pos.z < 190.0:
			continue
		if pos.distance_to(centre) < radius * 0.3:
			continue
		var type_idx := rng.randi() % 6
		if placed % 17 == 16:
			type_idx = 6 # well
		elif placed % 23 == 22:
			type_idx = 7 # watchtower
		elif placed == count - 1:
			type_idx = 8 # windmill on the edge
		var file: String = TYPES[type_idx][0]
		var target_h: float = TYPES[type_idx][1]
		var k := target_h / 1.9 * rng.randf_range(0.9, 1.12)
		var yaw := -angle + PI * 0.5 + rng.randf_range(-0.15, 0.15)
		var xf := Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3.ONE * k),
			pos - centre + Vector3(0, target_h * 0.5, 0))
		if not by_type.has(file):
			by_type[file] = []
		by_type[file].append(xf)
		_add_collider(holder, pos, target_h)
		placed += 1
	# v0.4.6: quadrant-split MultiMeshes (19k-tri GLB houses):
	# frustum + visibility culling drops off-screen quadrants
	# instead of drawing the whole town every frame.
	for file in by_type:
		var mesh := _mesh_for(file)
		if mesh == null:
			continue
		var quadrants: Dictionary = {}
		for xf in by_type[file]:
			var o: Vector3 = (xf as Transform3D).origin
			var q := Vector2i(1 if o.x >= 0.0 else 0,
				1 if o.z >= 0.0 else 0)
			if not quadrants.has(q):
				quadrants[q] = []
			quadrants[q].append(xf)
		for q in quadrants:
			var xforms: Array = quadrants[q]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = xforms.size()
			for i in xforms.size():
				mm.set_instance_transform(i, xforms[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Buildings_" + file.get_basename()
			mmi.multimesh = mm
			mmi.cast_shadow = \
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.lod_bias = 0.35
			var qpos := centre + Vector3(
				(radius * 0.5) if q.x == 1 else (-radius * 0.5), 0,
				(radius * 0.5) if q.y == 1 else (-radius * 0.5))
			mmi.position = qpos
			# Instances are centre-relative; shift into quadrant.
			for i in xforms.size():
				var xf: Transform3D = xforms[i]
				xf.origin -= qpos - centre
				mm.set_instance_transform(i, xf)
			mmi.custom_aabb = AABB(
				Vector3(-radius * 0.62, -2, -radius * 0.62),
				Vector3(radius * 1.24, 30, radius * 1.24))
			mmi.visibility_range_end = 62.0
			mmi.add_to_group("town_buildings")
			mmi.visibility_range_end_margin = 18.0
			holder.add_child(mmi)
	# Market square + farm fields + perimeter wall segments.
	for i in 8:
		var a := TAU * float(i) / 8.0 + 0.4
		var stall_pos := centre + Vector3(cos(a), 0, sin(a)) \
			* radius * 0.24
		var mesh := _mesh_for(TYPES[5][0])
		if mesh != null:
			var mmi := MeshInstance3D.new()
			mmi.name = "MarketStall"
			mmi.mesh = mesh
			mmi.scale = Vector3.ONE * (4.2 / 1.9)
			mmi.position = stall_pos + Vector3(0, 2.1, 0)
			mmi.rotation.y = -a
			mmi.visibility_range_end = 45.0
			mmi.add_to_group("town_stalls")
			holder.add_child(mmi)
			placed += 1
	for i in 6:
		var a := TAU * float(i) / 6.0 + 0.2
		var field_pos := centre + Vector3(cos(a), 0, sin(a)) \
			* (radius + 16.0)
		art._box(holder, "FarmField",
			field_pos + Vector3(0, 0.06, 0),
			Vector3(18, 0.12, 12),
			art._mat("grass", Vector3(8, 6, 1),
				Color(0.85, 0.75, 0.4) if i % 2 == 0
				else Color(0.45, 0.62, 0.3)),
			false, Vector3(0, a, 0), false)
	for i in 20:
		var a := TAU * float(i) / 20.0
		if i % 5 == 0:
			continue # gate gaps on the radial streets
		var wall_pos := centre + Vector3(cos(a), 0, sin(a)) \
			* (radius + 6.0)
		art._box(holder, "TownWall",
			wall_pos + Vector3(0, 1.6, 0),
			Vector3(radius * 0.3, 3.2, 0.8),
			art._mat("stone_wall", Vector3(radius * 0.15, 1.6, 1)),
			true, Vector3(0, -a + PI * 0.5, 0), false)
	building_counts[town_name] = placed


func _add_collider(holder: Node3D, pos: Vector3,
		target_h: float) -> void:
	var body := StaticBody3D.new()
	body.name = "BuildingCollider"
	body.collision_layer = 1
	body.collision_mask = 1
	body.position = pos
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var w := target_h * 0.62
	box.size = Vector3(w, target_h, w)
	shape.shape = box
	shape.position = Vector3(0, target_h * 0.5, 0)
	shape.disabled = true # near-only: enabled within 75 m
	body.add_child(shape)
	holder.add_child(body)
	_colliders.append({"shape": shape, "pos": pos})


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.8
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var p := player.global_position
	for entry in _holders:
		var near: bool = p.distance_to(entry["centre"]) < [95.0, 115.0, 140.0, 160.0][Settings.effective_tier()]
		(entry["root"] as Node3D).visible = near
	for entry in _colliders:
		var shape := entry["shape"] as CollisionShape3D
		if shape == null or not is_instance_valid(shape):
			continue
		var should_enable: bool = p.distance_to(entry["pos"]) < 45.0
		if shape.disabled == should_enable:
			shape.disabled = not should_enable
