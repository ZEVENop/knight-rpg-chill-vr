extends Node3D
## ModelDressingBuilder — v0.4.0 imported-model dressing pass.
##
## Places the curated subset of the two model bundles
## (assets/models/world/ + assets/models/ruins/, 7.9 MB total;
## duplicates, .blend-only packs and modern firearms pruned —
## see CREDITS_AND_LICENSES.txt) safely off roads/streets with
## visibility-range culling and shadows off on small props:
## farm animals in pens, Kenney modular town houses outside the
## playable streets, weapon-rack knives + shields, camping
## tents/fires at road camps, tavern food on the interior
## tables, pine/dead-tree nature in the haunted forests, ruins
## landmarks, distant castles, dungeon/fortress exterior
## dressing, an Elemental Golem mini-boss (EnemyAI: Mission
## aggro, Chill passive) and swinging-blade traps (Fortress
## gallery + Stone Dungeon, telegraphed, never blocking stairs).
##
## Hooked from main.gd right after LivingWorldBuilder, i.e.
## before enemy signal wiring and PerfManager/Settings quality,
## so the golem and lights register like every other builder's.
##
## Unused (documented, not extracted): RPG animations pack
## (B_* humanoid skeleton; player/enemies are procedural
## box rigs with no Skeleton3D, so clips cannot retarget),
## Ultimate Modular Ruins + pine-tree (Blender .blend only,
## no Blender in the build env), most of Ultimate Nature
## (150 FBX; 14 used), modern weapon-pack guns, most food.

const W := "res://assets/models/world/"
const R := "res://assets/models/ruins/"
const TAVERN := Vector3(-15, -45, 156) # interior_builder.gd

var art: ArtBuilder
var _main: Node3D
var _rng := RandomNumberGenerator.new()
var _cache: Dictionary = {}


## Wandering farm animal: idle/walk between pen points, plays
## the FBX walk clip when the import carries one, else bobs.
class Animal:
	extends Node3D
	var home: Vector3
	var radius: float = 2.6
	var speed: float = 0.55
	var _target: Vector3
	var _wait: float = 0.0
	var _anim: AnimationPlayer
	var _walk_anim: String = ""
	var _idle_anim: String = ""
	var _bob: float = 0.0
	var _visual: Node3D

	func setup(visual: Node3D) -> void:
		_visual = visual
		home = global_position
		_target = home
		_anim = _find_anim(visual)
		if _anim != null:
			for anim_name in _anim.get_animation_list():
				var low := anim_name.to_lower()
				if "walk" in low or "trot" in low:
					_walk_anim = anim_name
				elif "idle" in low:
					_idle_anim = anim_name
			if _idle_anim != "":
				_anim.play(_idle_anim)

	func _find_anim(node: Node) -> AnimationPlayer:
		if node is AnimationPlayer:
			return node
		for child in node.get_children():
			var found := _find_anim(child)
			if found != null:
				return found
		return null

	func _process(delta: float) -> void:
		var player := get_tree().get_first_node_in_group("player")
		if player != null and global_position.distance_squared_to(
				(player as Node3D).global_position) > 70.0 * 70.0:
			return # asleep far away; visibility range hides us too
		if _wait > 0.0:
			_wait -= delta
			return
		var to := _target - global_position
		to.y = 0.0
		if to.length() < 0.25:
			_wait = randf_range(1.5, 4.5)
			var angle := randf() * TAU
			_target = home + Vector3(cos(angle), 0,
				sin(angle)) * randf_range(0.4, radius)
			if _anim != null and _idle_anim != "":
				_anim.play(_idle_anim)
			return
		var dir := to.normalized()
		global_position += dir * speed * delta
		var target_yaw := atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw,
			clampf(delta * 2.2, 0.0, 1.0))
		if _anim != null and _walk_anim != "":
			if _anim.current_animation != _walk_anim:
				_anim.play(_walk_anim)
		elif _visual != null:
			# Pig/sheep FBX ship Idle/Jump only: bob instead of
			# sliding around in the idle pose.
			if _anim != null and _anim.is_playing():
				_anim.stop()
			_bob += delta * 7.0
			_visual.position.y = absf(sin(_bob)) * 0.05


## Swinging-blade trap: pendulum blade, slow at the extremes
## (dodge window), red floor stripe telegraph, contact damage
## with a per-player cooldown. Never placed on stairs/doors.
class BladeTrap:
	extends Node3D
	var swing: Node3D
	var blade_tip_y: float = -2.35
	var period: float = 2.7
	var max_angle: float = 0.95
	var damage: float = 16.0
	var _time: float = 0.0
	var _cooldown: float = 0.0
	var _whooshed: bool = false

	func _process(delta: float) -> void:
		_time += delta
		_cooldown = maxf(0.0, _cooldown - delta)
		var phase := _time * TAU / period
		swing.rotation.x = sin(phase) * max_angle
		var speed_factor := absf(cos(phase)) # 1 at bottom
		var player := get_tree().get_first_node_in_group("player") \
			as Node3D
		if player == null:
			return
		var tip := swing.global_transform * Vector3(0, blade_tip_y, 0)
		var dist := tip.distance_to(
			player.global_position + Vector3(0, 1.0, 0))
		if dist > 14.0:
			return
		if speed_factor > 0.92 and not _whooshed:
			_whooshed = true
			AudioManager.play_sfx_3d("enemy_attack",
				global_position, -10.0)
		elif speed_factor < 0.5:
			_whooshed = false
		if _cooldown <= 0.0 and dist < 1.15 \
				and speed_factor > 0.35:
			_cooldown = 1.1
			var combat: Node = player.get_node_or_null(
				"XROrigin3D/XRCamera3D/Combat")
			if combat != null and combat.has_method("take_damage"):
				combat.take_damage(damage)


func setup(main: Node3D, art_builder: ArtBuilder) -> void:
	art = art_builder
	_main = main
	_rng.seed = 20261222
	_build_animals()
	_build_town_houses()
	_build_weapon_racks()
	_build_road_camps()
	_build_tavern_food()
	_build_haunted_forests()
	_build_ruins_landmarks()
	_build_dungeon_fortress_dressing()
	_build_golem()
	_build_blade_traps()


# ------------------------------------------------------------------
# Model loading / fitting helpers
# ------------------------------------------------------------------

func _load_model(path: String) -> Node3D:
	if not _cache.has(path):
		_cache[path] = load(path)
	var res: Resource = _cache[path]
	if res == null:
		push_warning("ModelDressing: failed to load " + path)
		return null
	if res is PackedScene:
		return (res as PackedScene).instantiate() as Node3D
	if res is Mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = res as Mesh
		return mi
	push_warning("ModelDressing: unsupported resource " + path)
	return null


## Place a model fitted to target_h metres tall, centred on XZ,
## feet exactly on pos.y. Visibility range + shadow-off culling.
func _place(parent: Node, path: String, pos: Vector3, yaw: float,
		target_h: float, vis_range: float = 70.0,
		material: Material = null) -> Node3D:
	var model := _load_model(path)
	if model == null:
		return null
	var holder := Node3D.new()
	holder.name = path.get_file().get_basename()
	holder.position = pos
	holder.rotation.y = yaw
	parent.add_child(holder)
	holder.add_child(model)
	var aabb := _local_aabb(holder, model)
	if aabb.size.y > 0.001:
		var s := target_h / aabb.size.y
		model.scale = Vector3.ONE * s
		var centre := aabb.get_center()
		model.position = Vector3(-centre.x * s,
			-aabb.position.y * s, -centre.z * s)
	_apply_culling(model, vis_range, material)
	return holder


func _local_aabb(holder: Node3D, node: Node) -> AABB:
	var result := AABB()
	var first := true
	var stack: Array = [node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is MeshInstance3D:
			var mi := current as MeshInstance3D
			var rel := holder.global_transform.affine_inverse() \
				* mi.global_transform
			var box := mi.get_aabb()
			for i in 8:
				var corner := box.position + Vector3(
					box.size.x if i & 1 else 0.0,
					box.size.y if i & 2 else 0.0,
					box.size.z if i & 4 else 0.0)
				var p := rel * corner
				if first:
					result = AABB(p, Vector3.ZERO)
					first = false
				else:
					result = result.expand(p)
		for child in current.get_children():
			stack.append(child)
	return result


func _apply_culling(node: Node, vis_range: float,
		material: Material = null) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = vis_range
		mi.visibility_range_end_margin = vis_range * 0.15
		if material != null:
			mi.material_override = material
	for child in node.get_children():
		_apply_culling(child, vis_range, material)


func _ground(pos: Vector3) -> Vector3:
	pos.y = OpenWorldBuilder.get_terrain_height(pos.x, pos.z)
	return pos


func _pen(parent: Node, centre: Vector3, radius: float) -> void:
	var wood := art._mat("wood_planks", Vector3(1, 1, 1))
	var posts := 10
	for i in posts:
		var a := TAU * float(i) / float(posts)
		var b := TAU * float(i + 1) / float(posts)
		var p1 := centre + Vector3(cos(a) * radius, 0, sin(a) * radius)
		var p2 := centre + Vector3(cos(b) * radius, 0, sin(b) * radius)
		art._box(parent, "PenPost", p1 + Vector3(0, 0.45, 0),
			Vector3(0.14, 0.9, 0.14), wood, false,
			Vector3.ZERO, false)
		var mid := (p1 + p2) * 0.5
		var length := p1.distance_to(p2)
		var yaw := atan2(-(p2.x - p1.x), -(p2.z - p1.z))
		art._box(parent, "PenRail", mid + Vector3(0, 0.62, 0),
			Vector3(0.08, 0.12, length), wood, false,
			Vector3(0, yaw, 0), false)


# ------------------------------------------------------------------
# Farm animals in village pens (off streets, inside/near villages)
# ------------------------------------------------------------------

func _build_animals() -> void:
	var root := Node3D.new()
	root.name = "FarmAnimals"
	add_child(root)
	# [model, pen centre, height, count]
	var pens := [
		["Cow", Vector3(31, 0, 166), 1.45, 2],      # Emberford farm
		["Pig", Vector3(31, 0, 158), 0.55, 2],
		["Sheep", Vector3(-41, 0, 93), 1.25, 3],    # Willowmere edge
		["Sheep", Vector3(58, 0, 97), 1.25, 2],     # Mushroom outpost
		["Cow", Vector3(15, 0, 15), 1.45, 1],       # Capital east field
		["Sheep", Vector3(-45, 0, 7), 1.25, 2],     # Stonepeak foot
		["Pig", Vector3(45, 0, 33), 0.55, 2],        # Guild yard
		["Horse", Vector3(37, 0, 175), 1.9, 1],     # Emberford paddock
	]
	for pen in pens:
		var centre := _ground(pen[1])
		_pen(root, centre, 4.2)
		for i in int(pen[3]):
			var offset := Vector3(_rng.randf_range(-2.2, 2.2), 0,
				_rng.randf_range(-2.2, 2.2))
			var animal := Animal.new()
			animal.name = String(pen[0]) + str(i)
			animal.position = centre + offset
			animal.rotation.y = _rng.randf() * TAU
			root.add_child(animal)
			var visual := _place(animal,
				W + "animals/" + String(pen[0]) + ".fbx",
				Vector3.ZERO, PI, float(pen[2]), 70.0)
			animal.setup(visual)


# ------------------------------------------------------------------
# Kenney modular town houses: extra dressing OUTSIDE the playable
# streets (beyond palisades / village edges), on foundations.
# ------------------------------------------------------------------

func _town_house(parent: Node, pos: Vector3, yaw: float,
		roof: String) -> void:
	var house := Node3D.new()
	house.name = "TownHouse"
	house.position = _ground(pos)
	house.rotation.y = yaw
	parent.add_child(house)
	# Raised foundation: full walls/door visible above ground,
	# never sunk (v0.3.7 lesson).
	art._box(house, "Foundation", Vector3(0, -0.45, 0),
		Vector3(6.9, 1.3, 6.9),
		art._mat("castle_stone", Vector3(3, 1, 1),
			Color(0.72, 0.68, 0.6)), true)
	var wall_h := 3.0
	var base_y := 0.2
	# Front/back: window walls; sides: plain walls. Piece is
	# 3 m long, fitted to wall_h tall.
	for side in [-1.0, 1.0]:
		for offset in [-1.5, 1.5]:
			_place(house, W + "town/Wood_Window_Square_01.obj",
				Vector3(offset, base_y, side * 3.0),
				PI / 2.0 if side < 0.0 else -PI / 2.0,
				wall_h, 110.0)
			_place(house, W + "town/Wood_Wall_01.obj",
				Vector3(side * 3.0, base_y, offset),
				0.0 if side < 0.0 else PI, wall_h, 110.0)
	_place(house, W + "town/Wood_Door_01.obj",
		Vector3(0, base_y, -3.32), PI, 2.3, 110.0)
	# Roof: two slanted pieces per slope + ridge beam.
	# Shingle material override: the Kenney panel underside is
	# plain grey, which read as a white half-roof in captures.
	var roof_mat := art._mat("shingles", Vector3(4, 2, 1),
		Color(0.45, 0.85, 0.5) if "Green" in roof
		else Color(1.1, 0.5, 0.42))
	for side in [-1.0, 1.0]:
		for offset in [-1.55, 1.55]:
			_place(house, W + "town/" + roof,
				Vector3(side * 1.55, base_y + wall_h - 0.15, offset),
				0.0 if side < 0.0 else PI, 2.3, 110.0, roof_mat)
	art._box(house, "Ridge", Vector3(0, base_y + wall_h + 2.05, 0),
		Vector3(0.35, 0.25, 6.6), art._mat("wood_planks"), false,
		Vector3.ZERO, false)
	_place(house, W + "town/Banner_01.obj",
		Vector3(-2.2, base_y + 0.4, -3.45), PI, 2.4, 80.0)
	_place(house, W + "town/Shield_Red_01.obj",
		Vector3(2.2, base_y + 1.5, -3.42), PI, 0.85, 60.0)
	_place(house, W + "town/Lightpost_01.obj",
		Vector3(4.2, 0, -3.6), 0.0, 3.6, 80.0)
	art._box_collision(house, "TownHouseBody",
		Vector3(0, 1.6, 0), Vector3(6.3, 3.2, 6.3))


func _build_town_houses() -> void:
	var root := Node3D.new()
	root.name = "TownHouses"
	add_child(root)
	# All outside palisades/streets, clear of the x=0 road,
	# river (z 54-62) and settlement plazas.
	_town_house(root, Vector3(38, 0, 162), -PI / 2.0,
		"Roof_Slant_Red_01.obj")   # Emberford farm, east
	_town_house(root, Vector3(-34, 0, 164), PI / 2.0,
		"Roof_Slant_Green_01.obj") # Emberford, west
	_town_house(root, Vector3(-50, 0, 74), PI / 2.0,
		"Roof_Slant_Red_01.obj")   # Willowmere, west outside
	_town_house(root, Vector3(19, 0, -7), -PI / 2.0,
		"Roof_Slant_Green_01.obj") # Capital, east field
	_town_house(root, Vector3(63, 0, 79), -PI / 2.0,
		"Roof_Slant_Red_01.obj")   # Mushroom outpost, east


# ------------------------------------------------------------------
# Weapon racks: guild yard + Emberford blacksmith. The pack is
# mostly modern firearms (unused, off-theme); its knives and
# the town shields dress the racks.
# ------------------------------------------------------------------

func _weapon_rack(parent: Node, pos: Vector3, yaw: float) -> void:
	var rack := Node3D.new()
	rack.name = "WeaponRack"
	rack.position = _ground(pos)
	rack.rotation.y = yaw
	parent.add_child(rack)
	var wood := art._mat("wood_planks", Vector3(2, 1, 1))
	art._box(rack, "RackBack", Vector3(0, 1.05, 0.18),
		Vector3(2.6, 2.1, 0.12), wood, true)
	for side in [-1.0, 1.0]:
		art._box(rack, "RackPost", Vector3(side * 1.25, 1.0, 0),
			Vector3(0.14, 2.0, 0.14), wood, false,
			Vector3.ZERO, false)
	art._box(rack, "RackShelf", Vector3(0, 0.55, -0.12),
		Vector3(2.6, 0.1, 0.55), wood, false, Vector3.ZERO, false)
	for i in 4:
		var knife := _place(rack,
			W + "weapons/knife_sharp.obj" if i % 2 == 0
				else W + "weapons/knifeRound_sharp.obj",
			Vector3(-0.9 + i * 0.6, 1.15, -0.02),
			0.0, 0.85, 45.0)
		if knife != null:
			knife.rotation.z = deg_to_rad(180.0) # point down
	_place(rack, W + "town/Shield_Green_01.obj",
		Vector3(-0.75, 0.62, -0.3), PI, 0.8, 45.0)
	_place(rack, W + "town/Shield_Red_01.obj",
		Vector3(0.75, 0.62, -0.3), PI, 0.8, 45.0)


func _build_weapon_racks() -> void:
	_weapon_rack(self, Vector3(43.5, 0, 40), -PI / 2.0) # guild yard
	_weapon_rack(self, Vector3(11.2, 0, 152.5), PI / 2.0) # forge


# ------------------------------------------------------------------
# Road camps: camping tent/fire/chair/backpack/sign + swaying
# billboard flame (art._flame), embers and a tier-2 light.
# ------------------------------------------------------------------

func _road_camp(parent: Node, pos: Vector3, yaw: float) -> void:
	var camp := Node3D.new()
	camp.name = "RoadCamp"
	camp.position = _ground(pos)
	camp.rotation.y = yaw
	parent.add_child(camp)
	var tent := _place(camp, W + "camping/tent.obj",
		Vector3(-2.4, 0, 0.6), 0.5, 2.1, 80.0)
	_mute_tent_canvas(tent)
	_place(camp, W + "camping/camp_fire.obj", Vector3(0, 0, 0),
		0.0, 0.75, 60.0)
	_place(camp, W + "camping/chair.obj", Vector3(1.5, 0, 0.9),
		-2.2, 0.95, 50.0)
	_place(camp, W + "camping/backpack.obj",
		Vector3(1.1, 0, -1.2), 0.8, 0.75, 45.0)
	_place(camp, W + "camping/Cauldron.obj",
		Vector3(0.85, 0, 0.35), 0.0, 0.8, 50.0)
	_place(camp, W + "camping/sign.obj", Vector3(2.6, 0, -2.2),
		-0.4, 1.9, 60.0)
	art._flame(camp, Vector3(0, 0.72, 0), 0.95,
		Color(1.0, 0.58, 0.22))
	art._torch_light(camp, Vector3(0, 1.25, 0),
		Color(1.0, 0.62, 0.3), 1.1, 11.0, 2)


## v0.4.1: the camping tent ships neon-orange/yellow canvas
## (laranja/amarelo MTL) — recolour saturated warm surfaces to
## weathered dark canvas / muted brown for the gritty palette.
func _mute_tent_canvas(node: Node) -> void:
	if node == null:
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mesh := mi.mesh
		if mesh != null:
			for i in mesh.get_surface_count():
				var mat := mi.get_surface_override_material(i)
				if mat == null:
					mat = mesh.surface_get_material(i)
				if mat is StandardMaterial3D:
					var c := (mat as StandardMaterial3D).albedo_color
					if c.r > 0.55 and c.r > c.b * 1.8:
						var muted := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
						muted.albedo_color = Color(
							0.36 + c.g * 0.12, 0.29 + c.g * 0.08,
							0.21, c.a)
						muted.roughness = 0.96
						mi.set_surface_override_material(i, muted)
	for child in node.get_children():
		_mute_tent_canvas(child)


func _build_road_camps() -> void:
	var root := Node3D.new()
	root.name = "RoadCamps"
	add_child(root)
	# Beside (never on) the north road / branch paths.
	_road_camp(root, Vector3(10.5, 0, 116), -0.6)
	_road_camp(root, Vector3(-11.5, 0, 96), 0.7)
	_road_camp(root, Vector3(-12.5, 0, 44), 0.5)
	_road_camp(root, Vector3(13, 0, 68), -0.8) # south of bridge


# ------------------------------------------------------------------
# Tavern interior food on the existing round tables + counter.
# Table tops sit at TAVERN.y + 0.83 (interior_builder).
# ------------------------------------------------------------------

func _build_tavern_food() -> void:
	var root := Node3D.new()
	root.name = "TavernFood"
	add_child(root)
	var tables := [Vector3(-1.6, 0, -2.5), Vector3(-1.4, 0, 2.6),
		Vector3(2.6, 0, -0.4)]
	# Food GLBs are already real-world scale; fit heights are
	# their native heights so plates stay ~0.3 m across.
	var dishes := [
		["meat_haunch", 0.11], ["plate", 0.022], ["bowl", 0.09],
		["drumstick", 0.072], ["apple", 0.107], ["steak", 0.026],
		["dish", 0.042], ["mushroom", 0.05], ["carrot", 0.028],
	]
	for t in tables.size():
		for i in 3:
			var dish: Array = dishes[t * 3 + i]
			var angle := TAU * float(i) / 3.0 + float(t)
			_place(root, W + "food/" + String(dish[0]) + ".glb",
				TAVERN + tables[t] + Vector3(cos(angle) * 0.42,
					0.83, sin(angle) * 0.42),
				angle, float(dish[1]), 30.0)
	# Counter feast: haunch + bowls beside the mugs.
	_place(root, W + "food/meat_haunch.glb",
		TAVERN + Vector3(-4.9, 1.19, 1.8), 0.4, 0.13, 30.0)
	_place(root, W + "food/bowl.glb",
		TAVERN + Vector3(-4.9, 1.19, -1.6), 0.0, 0.09, 30.0)
	_place(root, W + "food/potato.glb",
		TAVERN + Vector3(-4.85, 1.19, 2.6), 1.0, 0.071, 30.0)
	_place(root, W + "food/egg_cooked.glb",
		TAVERN + Vector3(-4.85, 1.19, -2.4), 0.0, 0.013, 30.0)


# ------------------------------------------------------------------
# Haunted forests: nature-pack pines/dead trees/rocks + mini
# forest trees, ring-scattered clear of the dragon trail.
# ------------------------------------------------------------------

func _build_haunted_forests() -> void:
	var root := Node3D.new()
	root.name = "HauntedForestModels"
	add_child(root)
	var trees := [
		R + "nature/PineTree_1.fbx", R + "nature/PineTree_2.fbx",
		R + "nature/PineTree_3.fbx",
		R + "nature/CommonTree_Dead_1.fbx",
		R + "nature/CommonTree_Dead_2.fbx",
		R + "nature/BirchTree_Dead_1.fbx",
		R + "nature/Willow_Dead_1.fbx",
		W + "forest/tree-high.glb", W + "forest/tree.glb",
	]
	# [centre, radius, count, trail-clear test centre/radius]
	var zones := [
		[Vector3(185, 0, -38), 42.0, 20],  # east haunted forest
		[Vector3(-92, 0, 58), 27.0, 14],   # west haunted forest
	]
	for zone in zones:
		var centre: Vector3 = zone[0]
		for i in int(zone[2]):
			var angle := _rng.randf() * TAU
			var dist := _rng.randf_range(9.0, float(zone[1]))
			var pos := centre + Vector3(cos(angle) * dist, 0,
				sin(angle) * dist)
			# Keep the east dragon trail (z ~ -2..-36 diagonal)
			# and cavern mouth clear.
			if centre.x > 0.0 and pos.x > 150.0 \
					and absf(pos.z - (-0.18 * (pos.x - 150.0))) < 7.0:
				continue
			if pos.distance_to(Vector3(248, 0, -40)) < 16.0:
				continue
			_place(root, trees[_rng.randi() % trees.size()],
				_ground(pos), _rng.randf() * TAU,
				_rng.randf_range(6.5, 10.5), 95.0)
		for i in 7:
			var angle2 := _rng.randf() * TAU
			var pos2 := centre + Vector3(
				cos(angle2) * _rng.randf_range(6.0, float(zone[1])),
				0, sin(angle2) * _rng.randf_range(6.0,
					float(zone[1])))
			var prop: String = [
				R + "nature/Rock_Moss_1.fbx",
				R + "nature/Rock_Moss_2.fbx",
				R + "nature/Rock_Moss_3.fbx",
				R + "nature/Bush_1.fbx",
				R + "nature/TreeStump_Moss.fbx",
				R + "nature/WoodLog_Moss.fbx",
				W + "forest/rocks-high.glb",
				W + "forest/plant.glb",
			][_rng.randi() % 8]
			_place(root, prop, _ground(pos2), _rng.randf() * TAU,
				_rng.randf_range(0.8, 2.2), 60.0)


# ------------------------------------------------------------------
# Ruins landmarks off-road + distant castles. (Ultimate Modular
# Ruins is .blend-only and unusable here; destroyed-walls,
# dungeon cracked walls and town broken walls stand in.)
# ------------------------------------------------------------------

func _ruin_cluster(parent: Node, pos: Vector3, yaw: float) -> void:
	var ruin := Node3D.new()
	ruin.name = "RuinCluster"
	ruin.position = _ground(pos)
	ruin.rotation.y = yaw
	parent.add_child(ruin)
	_place(ruin, W + "town/Grey_Broken_Wall_01.obj",
		Vector3(-2.6, 0, 0), PI / 2.0, 3.4, 100.0)
	_place(ruin, W + "town/Grey_Broken_Wall_01.obj",
		Vector3(0.4, 0, 0), PI / 2.0, 2.6, 100.0)
	_place(ruin, W + "town/Grey_Arch_01.obj",
		Vector3(3.2, 0, 0.4), PI / 2.0, 3.6, 100.0)
	_place(ruin, W + "town/Wood_Broken_Wall_01.obj",
		Vector3(-1.2, 0, 2.8), 0.3, 2.4, 90.0)
	_place(ruin, R + "dungeon/struct_wall_cracked_1.obj",
		Vector3(1.8, 0, 2.6), 0.0, 3.0, 90.0)
	_place(ruin, R + "dungeon/struct_wall_cracked_2.obj",
		Vector3(2.8, 0, 2.6), 0.0, 2.2, 90.0)
	_place(ruin, R + "nature/Rock_Moss_1.fbx",
		Vector3(-3.6, 0, 2.4), 1.0, 1.6, 70.0)
	art._box_collision(ruin, "RuinWallBody",
		Vector3(-1.1, 1.4, 0), Vector3(6.4, 2.8, 0.8))


func _build_ruins_landmarks() -> void:
	var root := Node3D.new()
	root.name = "RuinsLandmarks"
	add_child(root)
	_ruin_cluster(root, Vector3(-47, 0, 112), 0.5)  # by Old Ruins
	_ruin_cluster(root, Vector3(26, 0, 132), -0.4)  # east woods
	_ruin_cluster(root, Vector3(-25, 0, 36), 0.9)   # west capital rd
	_ruin_cluster(root, Vector3(44, 0, 58), 0.2)    # near watchtower
	# Destroyed-walls scene mesh, scaled to a 16 m landmark.
	var stone := art._mat("stone_brick", Vector3(6, 3, 1),
		Color(0.78, 0.76, 0.72))
	_place(root, R + "destroyed_walls/destroyedWalls_UV1.obj",
		_ground(Vector3(-62, 0, 138)), 0.7, 1.7, 130.0, stone)
	_place(root, R + "destroyed_walls/destroyedWalls_UV1.obj",
		_ground(Vector3(76, 0, 104)), -0.5, 1.7, 130.0, stone)
	# Distant castles as vista landmarks (long visibility).
	var germanic_tex := load(
		R + "castles/germanic_castle_texture.png") as Texture2D
	var germanic_mat := StandardMaterial3D.new()
	germanic_mat.albedo_texture = germanic_tex
	germanic_mat.roughness = 0.95
	_place(root, R + "castles/germanic_castle.obj",
		_ground(Vector3(96, 0, -64)), -0.6, 17.0, 240.0,
		germanic_mat)
	# Desert tower FBX is a 296 m scene with textures missing
	# from the pack: not placed (documented unused).
	# Watchtower dressing: castle wall stub + banner.
	_place(root, W + "town/Castle_Wall_01.obj",
		_ground(Vector3(29.5, 0, 64)), 0.4, 1.7, 90.0)
	_place(root, W + "town/Banner_01.obj",
		Vector3(34, 6.4, 67.4), PI, 2.6, 110.0)


# ------------------------------------------------------------------
# Stone Dungeon / Fortress exterior dressing (braziers with
# swaying flames, chains, torches, cracked walls, spikes).
# Entrance (x 26-30, z -85) and fortress gate stay clear.
# ------------------------------------------------------------------

func _build_dungeon_fortress_dressing() -> void:
	var root := Node3D.new()
	root.name = "DungeonFortressDressing"
	add_child(root)
	for bx in [33.0, 47.0]:
		_place(root, R + "dungeon/prop_floor_brazier.obj",
			Vector3(bx, 0, -82.6), 0.0, 1.15, 70.0)
		art._flame(root, Vector3(bx, 1.5, -82.6), 1.0,
			Color(1.0, 0.55, 0.18))
		art._torch_light(root, Vector3(bx, 1.9, -82.6),
			Color(1.0, 0.6, 0.3), 1.1, 11.0, 2)
	_place(root, R + "dungeon/prop_wall_chains.obj",
		Vector3(38, 1.6, -84.35), PI, 1.6, 55.0)
	_place(root, R + "dungeon/prop_wall_chains.obj",
		Vector3(44, 1.6, -84.35), PI, 1.6, 55.0)
	_place(root, R + "dungeon/prop_wall_torch.obj",
		Vector3(35.5, 2.4, -84.4), PI, 0.8, 50.0)
	_place(root, R + "dungeon/prop_floor_barrel.obj",
		Vector3(50.5, 0, -82.8), 0.3, 1.05, 55.0)
	_place(root, R + "dungeon/prop_floor_crate.obj",
		Vector3(49.2, 0, -82.6), 0.7, 1.0, 55.0)
	_place(root, R + "dungeon/struct_wall_cracked_1.obj",
		Vector3(55.5, 0, -88), PI / 2.0, 3.2, 80.0)
	_place(root, R + "dungeon/trap_floor_spikes.obj",
		Vector3(51, 0.45, -95), 0.0, 0.9, 50.0) # decor, off path
	# Fortress exterior flanks (gate at x0/z-84.5 stays clear).
	for side in [-1.0, 1.0]:
		_place(root, R + "dungeon/prop_floor_brazier.obj",
			Vector3(side * 14.5, 0, -81.5), 0.0, 1.3, 80.0)
		art._flame(root, Vector3(side * 14.5, 1.7, -81.5), 1.15,
			Color(0.85, 0.45, 1.0)) # violet demon fire
		art._torch_light(root, Vector3(side * 14.5, 2.1, -81.5),
			Color(0.75, 0.5, 1.0), 1.1, 12.0, 2)
		_place(root, W + "town/Banner_01.obj",
			Vector3(side * 11.5, 2.2, -83.2), PI, 3.0, 100.0)
		_place(root, W + "town/Shield_Red_01.obj",
			Vector3(side * 16.5, 1.8, -83.2), PI, 1.1, 70.0)


# ------------------------------------------------------------------
# Elemental Golem mini-boss guarding the Old Ruins approach.
# EnemyAI gives Mission aggro / Chill passive-until-provoked;
# bonus loot is connected here (main adds its default drop).
# ------------------------------------------------------------------

func _build_golem() -> void:
	var scene := load("res://scenes/characters/enemy.tscn") \
		as PackedScene
	if scene == null:
		return
	var golem := scene.instantiate() as CharacterBody3D
	golem.name = "ElementalGolem"
	golem.position = _ground(Vector3(-47, 0, 124)) \
		+ Vector3(0, 0.1, 0)
	golem.set("enemy_type", "elemental_golem")
	golem.set("display_name", "Elemental Golem")
	golem.set("max_hp", 680.0)
	golem.set("attack_damage", 26.0)
	golem.set("move_speed", 2.15)
	golem.set("aggro_range", 17.0)
	golem.set("attack_range", 3.3)
	golem.set("attack_cooldown", 1.9)
	# Bigger capsule to match the 3.6 m model.
	for child in golem.get_children():
		if child is CollisionShape3D:
			var capsule := CapsuleShape3D.new()
			capsule.radius = 0.95
			capsule.height = 3.5
			(child as CollisionShape3D).shape = capsule
			(child as CollisionShape3D).position.y = 1.75
	add_child(golem)
	CharacterVisuals.strip_old_visuals(golem)
	var visuals := Node3D.new()
	visuals.name = "Visuals"
	golem.add_child(visuals)
	var stone := art._mat("rock", Vector3(3, 3, 1),
		Color(1.05, 1.12, 1.3))
	_place(visuals, R + "golem/golem.obj", Vector3.ZERO,
		0.0, 3.6, 110.0, stone)
	# Glowing core + eyes (front is -Z for enemies).
	var core := art._sphere(visuals, "GolemCore",
		Vector3(0, 2.15, -0.72), 0.3,
		art._flat(Color(0.45, 0.85, 1.0), 2.6),
		Vector3.ONE, false)
	core.visibility_range_end = 110.0
	for side in [-1.0, 1.0]:
		var eye := art._sphere(visuals, "EyeL" if side < 0 else "EyeR",
			Vector3(side * 0.22, 3.18, -0.62), 0.09,
			art._flat(Color(0.55, 0.9, 1.0), 3.0),
			Vector3.ONE, false)
		eye.visibility_range_end = 110.0
	# Nameplate + raised HP bar.
	var plate := Label3D.new()
	plate.name = "NameLabel"
	plate.text = "Elemental Golem"
	plate.position.y = 4.35
	plate.font_size = 64
	plate.pixel_size = 0.006
	plate.modulate = Color(0.75, 0.9, 1.0)
	plate.outline_size = 8
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	plate.visibility_range_end = 60.0
	golem.add_child(plate)
	for child in golem.get_children():
		if child.has_method("set_fraction"):
			(child as Node3D).position.y = 3.95
	golem.died.connect(_on_golem_died)


func _on_golem_died(enemy: Node) -> void:
	var pos := (enemy as Node3D).global_position
	ProgressManager.add_xp(260)
	LootDrop.spawn(_main, pos, "gold_coin", 9, "", "Gold Coins")
	LootDrop.spawn(_main, pos, "item", 1, "gold_bar", "Gold Bar")
	LootDrop.spawn(_main, pos, "potion", 1, "power_potion",
		"Power Potion")
	LootDrop.spawn(_main, pos, "weapon",
		mini(ProgressManager.weapon_tier + 1, 4), "",
		"Golem-forged Weapon")


# ------------------------------------------------------------------
# Swinging-blade traps: Fortress floor-2 gallery (slab top Y5,
# z -128.6..-121.5; stairs at both ends stay clear) and the
# Stone Dungeon carpet (x36, clear of pillars/braziers/cell).
# ------------------------------------------------------------------

func _blade_trap(parent: Node, pivot_pos: Vector3,
		floor_y: float, trap_name: String) -> BladeTrap:
	var trap := BladeTrap.new()
	trap.name = trap_name
	trap.position = pivot_pos
	parent.add_child(trap)
	# Ceiling mount + chain.
	art._box(trap, "TrapMount", Vector3(0, 0.18, 0),
		Vector3(1.1, 0.36, 0.7),
		art._mat("castle_stone", Vector3(1, 1, 1)), false,
		Vector3.ZERO, false)
	var swing := Node3D.new()
	swing.name = "Swing"
	trap.add_child(swing)
	trap.swing = swing
	art._cyl(swing, "TrapChain", Vector3(0, -0.85, 0), 0.045, 1.7,
		art._flat(Color(0.25, 0.25, 0.3)), -1.0, Vector3.ZERO, 6,
		false, false)
	_place(swing, R + "trap/swinging_trap.gltf",
		Vector3(0, -3.05, 0), 0.0, 1.5, 60.0)
	# Glowing cutting edge so the arc reads at a glance.
	art._box(swing, "BladeEdge", Vector3(0, -2.42, 0),
		Vector3(1.7, 0.1, 0.06),
		art._flat(Color(1.0, 0.35, 0.25), 1.8), false,
		Vector3.ZERO, false)
	# Telegraph: red stripe on the floor under the swing arc.
	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.9, 0.2, 0.15, 0.4)
	stripe_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	stripe_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var stripe := MeshInstance3D.new()
	stripe.name = "TrapTelegraph"
	var stripe_mesh := BoxMesh.new()
	stripe_mesh.size = Vector3(2.2, 0.03, 4.6)
	stripe_mesh.material = stripe_mat
	stripe.mesh = stripe_mesh
	stripe.position = Vector3(pivot_pos.x, floor_y + 0.06,
		pivot_pos.z)
	stripe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stripe.visibility_range_end = 55.0
	parent.add_child(stripe)
	var warn := Label3D.new()
	warn.text = "⚠"
	warn.position = Vector3(pivot_pos.x, floor_y + 3.4,
		pivot_pos.z + 2.6)
	warn.font_size = 96
	warn.pixel_size = 0.008
	warn.modulate = Color(1.0, 0.45, 0.3, 0.9)
	warn.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	warn.visibility_range_end = 40.0
	parent.add_child(warn)
	return trap


func _build_blade_traps() -> void:
	var root := Node3D.new()
	root.name = "BladeTraps"
	add_child(root)
	# Gallery centre; stair openings are at the east/west ends.
	_blade_trap(root, Vector3(0, 8.6, -125.05), 5.0,
		"SwingingBladeTrapFortress")
	# Dungeon carpet mid stretch, west of the princess cell.
	_blade_trap(root, Vector3(36, 4.9, -92), 0.2,
		"SwingingBladeTrapDungeon")
