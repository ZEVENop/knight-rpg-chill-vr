extends RefCounted
## InteriorBuilder — enterable tavern/inn + village house interiors.
##
## Rooms are built in enclosed spaces beneath their village
## buildings (same x/z, so safe zones, discovery and positional
## audio all agree) and reached through USE doors with a fade
## teleport — robust with the existing Interactor raycast, no
## doorway collision surgery on the exterior houses.
##
##   Emberford Inn (-15,156)  -> tavern (-15,-45,156)
##                               + upstairs bedroom (-15,-38.2,156)
##   Village house (15,157)   -> cottage interior (15,-45,157)

const InteractableScript := preload("res://scripts/world/interactable.gd")
const PatronScript := preload("res://scripts/world/tavern_patron.gd")

const TAVERN := Vector3(-15, -45, 156)
const BEDROOM := Vector3(-15, -38.2, 156)
const COTTAGE := Vector3(15, -45, 157)

var art: Node # ArtBuilder (geometry/material helpers + flicker)
var root: Node3D


static func build(main: Node3D, art_builder: Node) -> Node3D:
	var builder = load("res://scripts/world/interior_builder.gd").new()
	builder.art = art_builder
	builder.root = Node3D.new()
	builder.root.name = "Interiors"
	main.add_child(builder.root)
	builder._build_all(main)
	return builder.root


func _build_all(main: Node3D) -> void:
	_build_exterior_doors()
	_build_tavern()
	_build_bedroom()
	_build_cottage()
	_build_walkers()
	_add_campfire_log_seats(main)
	# Ambience: murmur + hearth crackle, only audible indoors
	# (rooms sit ~45 m below the street, beyond max_distance).
	AudioManager.add_positional_loop("tavern_murmur",
		"tavern_murmur_loop", TAVERN + Vector3(0, 1.6, 0), -9.0, 17.0)
	AudioManager.add_positional_loop("tavern_hearth", "campfire_loop",
		TAVERN + Vector3(0, 1.0, -4.2), -10.0, 15.0)
	AudioManager.add_positional_loop("cottage_hearth", "fire_loop",
		COTTAGE + Vector3(3.6, 1.0, -2.6), -12.0, 13.0)


# ------------------------------------------------------------------
# Exterior doors on the plaza-facing walls
# ------------------------------------------------------------------

func _build_exterior_doors() -> void:
	# Inn east wall (plaza side), house west wall.
	_door_visual(root, Vector3(-12.15, 0, 156), -PI / 2,
		"Emberford Tavern")
	_interact(root, Vector3(-12.1, 1.1, 156), Vector3(0.6, 2.3, 1.4),
		"Enter the Emberford Tavern", "door",
		TAVERN + Vector3(5.4, 0.15, 0), PI / 2)
	_door_visual(root, Vector3(12.3, 0, 157), PI / 2,
		"Village House")
	_interact(root, Vector3(12.35, 1.1, 157), Vector3(0.6, 2.3, 1.4),
		"Enter the village house", "door",
		COTTAGE + Vector3(-3.4, 0.15, 0), -PI / 2)


func _door_visual(parent: Node, pos: Vector3, yaw: float,
		sign: String) -> void:
	var holder := Node3D.new()
	holder.name = "Doorway"
	holder.position = pos
	holder.rotation.y = yaw
	parent.add_child(holder)
	# Local -Z is the outward face.
	art._box(holder, "DoorFrame", Vector3(0, 1.15, -0.05),
		Vector3(1.35, 2.45, 0.18), art._mat("wood_planks"))
	art._box(holder, "DoorLeaf", Vector3(0, 1.08, -0.16),
		Vector3(1.05, 2.15, 0.1), art._mat("door"))
	art._sphere(holder, "DoorKnob", Vector3(0.36, 1.05, -0.26), 0.055,
		art._mat("gold"), Vector3.ONE, false)
	art._box(holder, "DoorStep", Vector3(0, 0.09, -0.55),
		Vector3(1.7, 0.18, 0.9), art._mat("cobble", Vector3(2, 1, 1)),
		true)
	art._box(holder, "SignBoard", Vector3(0, 2.85, -0.3),
		Vector3(2.7, 0.62, 0.1), art._mat("wood_planks", Vector3(2, 1, 1)))
	art._label(holder, sign, Vector3(0, 2.85, -0.45),
		Color(1, 0.92, 0.7), 0.006)
	# Hanging lantern beside the door.
	art._box(holder, "LanternArm", Vector3(0.95, 2.5, -0.35),
		Vector3(0.08, 0.08, 0.7), art._flat(Color(0.2, 0.16, 0.12)))
	art._box(holder, "LanternGlass", Vector3(0.95, 2.18, -0.62),
		Vector3(0.3, 0.42, 0.3),
		art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.9),
		false, Vector3.ZERO, false)
	art._torch_light(holder, Vector3(0.95, 2.2, -0.7),
		Color(1.0, 0.72, 0.42), 1.0, 10.0, 1)


# ------------------------------------------------------------------
# Tavern
# ------------------------------------------------------------------

func _build_tavern() -> void:
	var room := Node3D.new()
	room.name = "TavernInterior"
	root.add_child(room)
	_room(room, TAVERN, Vector3(13, 4.2, 10),
		Color(1.05, 0.92, 0.78))
	# Ceiling beams + hanging lanterns.
	for i in 4:
		art._box(room, "Beam", TAVERN + Vector3(-4.8 + i * 3.2, 4.05, 0),
			Vector3(0.35, 0.35, 10), art._mat("bark", Vector3(1, 4, 1)))
	for lantern_pos in [Vector3(-3.4, 0, -2.4), Vector3(1.8, 0, 2.2),
			Vector3(3.6, 0, -2.6)]:
		_lantern(room, TAVERN + lantern_pos + Vector3(0, 4.2, 0), true)
	art._torch_light(room, TAVERN + Vector3(0.5, 3.1, 0),
		Color(1.0, 0.74, 0.45), 1.5, 16.0, 0)
	# Rug + fake moonlit windows on the east wall.
	art._box(room, "Rug", TAVERN + Vector3(0.6, 0.015, 0),
		Vector3(6.4, 0.03, 4.6), art._mat("carpet", Vector3(4, 3, 1)),
		false, Vector3.ZERO, false)
	for side in [-1.0, 1.0]:
		art._box(room, "WindowGlow",
			TAVERN + Vector3(6.42, 2.3, side * 2.8),
			Vector3(0.1, 1.5, 1.2),
			art._mat("window_glow", Vector3.ONE,
				Color(0.75, 0.85, 1.2), 0.8),
			false, Vector3.ZERO, false)
		art._box(room, "WindowCross",
			TAVERN + Vector3(6.36, 2.3, side * 2.8),
			Vector3(0.06, 1.5, 0.09), art._flat(Color(0.3, 0.2, 0.12)),
			false, Vector3.ZERO, false)
	# Counter along the west wall, shelves of mugs/bottles behind.
	art._box(room, "Counter", TAVERN + Vector3(-4.9, 0.55, 0),
		Vector3(1.1, 1.1, 7.4), art._mat("wood_planks", Vector3(1, 4, 1)),
		true)
	art._box(room, "CounterTop", TAVERN + Vector3(-4.9, 1.14, 0),
		Vector3(1.35, 0.1, 7.7), art._mat("wood_planks", Vector3(1, 5, 1)),
		true)
	for i in 6:
		_mug_prop(room, TAVERN + Vector3(-4.85, 1.26, -3.0 + i * 1.15),
			[Color(0.95, 0.65, 0.2), Color(0.75, 0.3, 0.4),
				Color(0.9, 0.88, 0.8)][i % 3])
	for shelf_y in [1.9, 2.7]:
		art._box(room, "Shelf", TAVERN + Vector3(-6.25, shelf_y, 0),
			Vector3(0.45, 0.09, 7.0), art._mat("wood_planks"))
		for i in 9:
			var z := -3.1 + i * 0.78
			if i % 3 == 2:
				_mug_prop(room, TAVERN + Vector3(-6.25,
					shelf_y + 0.12, z), Color(0.95, 0.7, 0.3))
			else:
				art._cyl(room, "Bottle", TAVERN + Vector3(-6.25,
					shelf_y + 0.28, z), 0.09, 0.42,
					art._flat([Color(0.25, 0.55, 0.3),
						Color(0.55, 0.3, 0.65),
						Color(0.7, 0.45, 0.2)][i % 3], 0.35),
					0.035, Vector3.ZERO, 10, false, false)
	art._label(room, "Ember Ale 6 · Mead 10 · Stew 12 · Room 15",
		TAVERN + Vector3(-4.2, 3.35, 0), Color(1, 0.9, 0.65), 0.006)
	# Barrels in the corners.
	_barrel(room, TAVERN + Vector3(-5.9, 0, -4.2))
	_barrel(room, TAVERN + Vector3(-5.9, 0, 4.2))
	_barrel(room, TAVERN + Vector3(-4.7, 0, 4.35))
	# Fireplace on the north wall.
	_fireplace(room, TAVERN + Vector3(0.4, 0, -4.55), 0.0, 1.15)
	# Tables with stools, mugs and candles.
	var tables := [Vector3(-1.6, 0, -2.5), Vector3(-1.4, 0, 2.6),
		Vector3(2.6, 0, -0.4)]
	for table_pos in tables:
		_round_table(room, TAVERN + table_pos)
	# Staircase visual + upstairs door (south-east corner).
	for i in 6:
		art._box(room, "Stair", TAVERN + Vector3(5.6, 0.13 + i * 0.34,
			4.55 - i * 0.42), Vector3(1.5, 0.16, 0.5),
			art._mat("wood_planks"))
	# Smooth ramp over the stair run (toe Y=0 at z=+4.9, top step
	# 1.96 at z=+2.3) so climbing never snags on step lips.
	art._ramp_collision(room, "StairRamp",
		TAVERN + Vector3(5.6, 0.88, 3.6), Vector3(1.5, 0.2, 3.3),
		Vector3(atan2(1.96, 2.6), 0, 0))
	_door_visual(room, TAVERN + Vector3(5.6, 2.05, 4.9), PI,
		"Upstairs Room")
	_interact(room, TAVERN + Vector3(5.6, 2.6, 4.75),
		Vector3(1.4, 2.4, 0.6), "Go upstairs to the bedroom", "door",
		BEDROOM + Vector3(3.4, 0.15, 2.6), PI / 2)
	# Exit door (east wall).
	_door_visual(room, TAVERN + Vector3(6.45, 0, 0), -PI / 2,
		"Emberford")
	_interact(room, TAVERN + Vector3(6.35, 1.1, 0),
		Vector3(0.6, 2.3, 1.4), "Leave the tavern", "door",
		Vector3(-11.1, 0.15, 156), -PI / 2)
	_interact(room, TAVERN + Vector3(-4.55, 1.35, 0),
		Vector3(0.7, 0.9, 3.4), "Order from Barkeep Odessa", "menu",
		Vector3.ZERO, 0.0)
	# Barkeep behind the counter.
	_actor(room, "BarkeepOdessa", "barkeep", "Barkeep Odessa",
		TAVERN + Vector3(-5.85, 0, 0.4), -PI / 2,
		{"tunic": Color(0.62, 0.3, 0.28), "hair": Color(0.25, 0.14, 0.08),
			"apron": true},
		"What'll it be, knight?")
	# Patrons at the tables + musician in the corner.
	var door := TAVERN + Vector3(5.9, 0, 0)
	_patron(room, "PatronHulda", "Hulda", tables[0],
		Vector3(-0.95, 0, 0.25), -PI / 2, door,
		{"tunic": Color(0.45, 0.55, 0.35), "hair": Color(0.8, 0.65, 0.3)},
		"The Demon Moon makes the ale taste braver.")
	_patron(room, "PatronCorin", "Corin", tables[0],
		Vector3(0.35, 0, -0.95), PI, door,
		{"tunic": Color(0.35, 0.42, 0.65), "hair": Color(0.2, 0.16, 0.12),
			"beard": true},
		"I saw a goblin camp on the north road. Honest!")
	_patron(room, "PatronBerta", "Berta", tables[1],
		Vector3(-0.95, 0, -0.2), -PI / 2, door,
		{"tunic": Color(0.65, 0.42, 0.55), "hair": Color(0.45, 0.25, 0.12)},
		"Odessa's stew could raise the dead. Politely.")
	_patron(room, "PatronNils", "Nils", tables[2],
		Vector3(0.95, 0, 0.3), PI / 2, door,
		{"tunic": Color(0.55, 0.48, 0.3), "hair": Color(0.6, 0.55, 0.5),
			"hat": true},
		"Chill Mode, warm fire, cold ale. Perfect.")
	_actor(room, "MusicianLyra", "musician",
		"Lyra the Lute-player", TAVERN + Vector3(4.6, 0, 3.6),
		deg_to_rad(45),
		{"tunic": Color(0.5, 0.3, 0.62), "hair": Color(0.85, 0.45, 0.2)},
		"This one's called 'The Knight Who Sat Down'.",
		{"seat_pos": TAVERN + Vector3(4.6, 0, 3.6),
			"seat_yaw": deg_to_rad(45)})
	_stool(room, TAVERN + Vector3(4.6, 0, 3.6))


func _patron(room: Node, node_name: String, display_name: String,
		table_pos: Vector3, seat_offset: Vector3, seat_yaw: float,
		door: Vector3, opts: Dictionary, line: String) -> void:
	var seat := TAVERN + table_pos + seat_offset
	_stool(room, seat)
	# Waypoints: step back from the table, aisle, door.
	var back := seat + Vector3(sin(seat_yaw), 0, cos(seat_yaw)) * 0.85
	var aisle_z := TAVERN.z + (3.9 if seat.z > TAVERN.z else -3.9)
	_actor(room, node_name, "patron", display_name, seat,
		seat_yaw, opts, line, {"seat_pos": seat, "seat_yaw": seat_yaw,
			"path_out": [back,
				Vector3(back.x, TAVERN.y, aisle_z),
				Vector3(TAVERN.x + 3.4, TAVERN.y, aisle_z),
				door]})


# ------------------------------------------------------------------
# Inn bedroom (upstairs) + cottage interior
# ------------------------------------------------------------------

func _build_bedroom() -> void:
	var room := Node3D.new()
	room.name = "InnBedroom"
	root.add_child(room)
	_room(room, BEDROOM, Vector3(9, 3.6, 7),
		Color(1.0, 0.9, 0.8))
	art._box(room, "Rug", BEDROOM + Vector3(-0.4, 0.015, 0.4),
		Vector3(4.6, 0.03, 3.4), art._mat("carpet", Vector3(3, 2, 1)),
		false, Vector3.ZERO, false)
	_bed(room, BEDROOM + Vector3(-3.1, 0, -1.6), PI / 2,
		Color(0.55, 0.25, 0.35), "inn_bed", 15,
		"Sleep in the inn bed")
	_fireplace(room, BEDROOM + Vector3(1.8, 0, -3.05), 0.0, 0.85)
	_table_chair(room, BEDROOM + Vector3(2.9, 0, 1.9), -0.6)
	_shelf_books(room, BEDROOM + Vector3(-4.25, 1.7, 1.8), PI / 2)
	art._box(room, "Chest", BEDROOM + Vector3(-3.4, 0.35, 2.7),
		Vector3(1.3, 0.7, 0.8), art._mat("wood_planks"), true)
	art._box(room, "WindowGlow", BEDROOM + Vector3(-1.2, 2.1, -3.42),
		Vector3(1.3, 1.5, 0.1),
		art._mat("window_glow", Vector3.ONE, Color(0.8, 0.88, 1.2), 0.9),
		false, Vector3.ZERO, false)
	art._label(room, "Demon Moon view", BEDROOM + Vector3(-1.2, 3.05, -3.3),
		Color(0.85, 0.9, 1.0), 0.005)
	_lantern(room, BEDROOM + Vector3(0.4, 3.6, 0.6), true)
	art._torch_light(room, BEDROOM + Vector3(0.2, 2.6, 0.4),
		Color(1.0, 0.74, 0.45), 1.25, 13.0, 0)
	_door_visual(room, BEDROOM + Vector3(4.45, 0, 2.6), -PI / 2,
		"Down to the tavern")
	_interact(room, BEDROOM + Vector3(4.35, 1.1, 2.6),
		Vector3(0.6, 2.3, 1.4), "Go downstairs", "door",
		TAVERN + Vector3(4.4, 0.15, 3.4), PI)


func _build_cottage() -> void:
	var room := Node3D.new()
	room.name = "CottageInterior"
	root.add_child(room)
	_room(room, COTTAGE, Vector3(9, 3.6, 7.5),
		Color(1.02, 0.94, 0.84))
	art._box(room, "Rug", COTTAGE + Vector3(0.2, 0.015, 0.6),
		Vector3(4.8, 0.03, 3.6), art._mat("carpet", Vector3(3, 2, 1)),
		false, Vector3.ZERO, false)
	_bed(room, COTTAGE + Vector3(-3.2, 0, 2.2), PI / 2,
		Color(0.3, 0.45, 0.6), "cottage_bed", 0,
		"Sleep in the cottage bed")
	_fireplace(room, COTTAGE + Vector3(3.9, 0, -2.6), -PI / 2, 0.95)
	_table_chair(room, COTTAGE + Vector3(0.6, 0, -1.4), 0.4)
	_shelf_books(room, COTTAGE + Vector3(-1.8, 1.7, -3.55), 0.0)
	_barrel(room, COTTAGE + Vector3(3.9, 0, 3.0))
	art._cyl(room, "Kettle", COTTAGE + Vector3(3.35, 0.55, -2.6),
		0.22, 0.4, art._flat(Color(0.2, 0.2, 0.24)), 0.14,
		Vector3.ZERO, 12, true)
	art._box(room, "WindowGlow", COTTAGE + Vector3(1.6, 2.1, 3.68),
		Vector3(1.3, 1.5, 0.1),
		art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.85),
		false, Vector3.ZERO, false)
	_lantern(room, COTTAGE + Vector3(0, 3.6, 0.4), true)
	art._torch_light(room, COTTAGE + Vector3(0.4, 2.6, 0.2),
		Color(1.0, 0.74, 0.45), 1.25, 13.0, 0)
	_door_visual(room, COTTAGE + Vector3(-4.45, 0, 0), PI / 2,
		"Emberford")
	_interact(room, COTTAGE + Vector3(-4.35, 1.1, 0),
		Vector3(0.6, 2.3, 1.4), "Leave the house", "door",
		Vector3(11.3, 0.15, 157), PI / 2)


# ------------------------------------------------------------------
# Outdoor villagers who visit the doors
# ------------------------------------------------------------------

func _build_walkers() -> void:
	_actor(root, "VillagerSanna", "walker",
		"Villager Sanna", Vector3(-1.8, 0.02, 148.6), 0.0,
		{"tunic": Color(0.6, 0.45, 0.3), "hair": Color(0.3, 0.2, 0.1),
			"basket": true},
		"Off to the tavern for Odessa's stew!",
		{"walk_points": [Vector3(-1.8, 0.02, 148.6),
			Vector3(-8.5, 0.02, 153), Vector3(-11.2, 0.02, 156)]})
	_actor(root, "VillagerPiet", "walker",
		"Villager Piet", Vector3(2, 0.02, 158), 0.0,
		{"tunic": Color(0.4, 0.5, 0.45), "hair": Color(0.15, 0.12, 0.1),
			"hat": true},
		"Home for supper, then the campfire!",
		{"walk_points": [Vector3(2, 0.02, 158),
			Vector3(7, 0.02, 159.5), Vector3(11.4, 0.02, 157)]})


## The main-scene campfire (5,154) has no log seats; builder fires
## do. Add seats wherever missing so sitting always has a log.
func _add_campfire_log_seats(main: Node3D) -> void:
	for fire in main.get_tree().get_nodes_in_group("campfires"):
		if fire.get_node_or_null("LogSeat") != null:
			continue
		for i in 3:
			var angle := TAU * float(i) / 3.0 + 0.5
			var log_seat: MeshInstance3D = art._cyl(fire, "LogSeat",
				Vector3(cos(angle) * 1.9, 0.32, sin(angle) * 1.9),
				0.3, 1.9, art._mat("bark", Vector3(2, 1, 1)),
				-1.0, Vector3.ZERO, 10, true)
			log_seat.rotation = Vector3(deg_to_rad(90), 0, -angle)
			# Sync the body: unrotated it was an invisible
			# vertical pillar through the seat.
			var seat_body := log_seat.get_meta(
				"collision_body") as Node3D
			if seat_body != null:
				seat_body.rotation = log_seat.rotation


# ------------------------------------------------------------------
# Building blocks
# ------------------------------------------------------------------

func _room(parent: Node, center: Vector3, size: Vector3,
		tint: Color) -> void:
	var wall: Material = art._mat("plaster_timber", Vector3(3, 2, 1), tint)
	art._box(parent, "Floor", center + Vector3(0, -0.15, 0),
		Vector3(size.x, 0.3, size.z),
		art._mat("wood_planks", Vector3(size.x * 0.5, size.z * 0.5, 1)),
		true)
	art._box(parent, "Ceiling", center + Vector3(0, size.y + 0.15, 0),
		Vector3(size.x, 0.3, size.z), art._mat("wood_planks"), true)
	art._box(parent, "WallNorth", center + Vector3(0, size.y * 0.5,
		-size.z * 0.5), Vector3(size.x, size.y, 0.3), wall, true)
	art._box(parent, "WallSouth", center + Vector3(0, size.y * 0.5,
		size.z * 0.5), Vector3(size.x, size.y, 0.3), wall, true)
	art._box(parent, "WallWest", center + Vector3(-size.x * 0.5,
		size.y * 0.5, 0), Vector3(0.3, size.y, size.z), wall, true)
	art._box(parent, "WallEast", center + Vector3(size.x * 0.5,
		size.y * 0.5, 0), Vector3(0.3, size.y, size.z), wall, true)
	# Timber corner posts.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			art._box(parent, "Post", center + Vector3(
				sx * (size.x * 0.5 - 0.18), size.y * 0.5,
				sz * (size.z * 0.5 - 0.18)),
				Vector3(0.32, size.y, 0.32),
				art._mat("bark", Vector3(1, 3, 1)))


func _interact(parent: Node, pos: Vector3, size: Vector3,
		prompt: String, action: String, destination: Vector3,
		yaw: float) -> void:
	var body := StaticBody3D.new()
	body.name = "Interactable"
	body.position = pos
	body.set_script(InteractableScript)
	parent.add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.set("prompt", prompt)
	body.set("action", action)
	body.set("destination", destination)
	body.set("destination_yaw", yaw)
	if action == "menu":
		body.set("line", "Barkeep Odessa")


func _actor(parent: Node, node_name: String, role: String,
		display_name: String, pos: Vector3, yaw: float,
		opts: Dictionary, line: String,
		extra: Dictionary = {}) -> CharacterBody3D:
	var actor := CharacterBody3D.new()
	actor.name = node_name
	actor.position = pos
	actor.rotation.y = yaw
	actor.set_script(PatronScript)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.8
	shape.shape = capsule
	shape.position = Vector3(0, 0.90, 0) # bottom at origin: feet flush
	actor.add_child(shape)
	actor.set("role", role)
	actor.set("display_name", display_name)
	actor.set("line", line)
	for key in extra:
		actor.set(key, extra[key])
	var outfit := CharacterVisuals.villager_outfit(display_name)
	outfit.merge(opts, true)
	CharacterVisuals.build_villager(actor, outfit)
	parent.add_child(actor)
	art._label(actor, display_name, Vector3(0, 2.35, 0),
		Color(1, 0.92, 0.7), 0.005)
	if role == "patron":
		actor.add_to_group("tavern_patrons")
	return actor


func _round_table(parent: Node, pos: Vector3) -> void:
	art._cyl(parent, "TableTop", pos + Vector3(0, 0.78, 0), 0.85, 0.09,
		art._mat("wood_planks", Vector3(2, 2, 1)), -1.0, Vector3.ZERO,
		16, true)
	art._cyl(parent, "TableLeg", pos + Vector3(0, 0.38, 0), 0.11, 0.76,
		art._mat("bark"), -1.0, Vector3.ZERO, 10, true)
	_mug_prop(parent, pos + Vector3(0.35, 0.9, 0.2),
		Color(0.95, 0.65, 0.2))
	_mug_prop(parent, pos + Vector3(-0.3, 0.9, -0.35),
		Color(0.8, 0.35, 0.4))
	art._cyl(parent, "Candle", pos + Vector3(0, 0.95, 0), 0.045, 0.22,
		art._flat(Color(0.95, 0.9, 0.8)), -1.0, Vector3.ZERO, 8,
		false, false)
	art._flame(parent, pos + Vector3(0, 1.14, 0), 0.32)
	_stool(parent, pos + Vector3(0.95, 0, -0.3))
	_stool(parent, pos + Vector3(-0.3, 0, 0.95))


func _stool(parent: Node, pos: Vector3) -> void:
	art._cyl(parent, "Stool", pos + Vector3(0, 0.5, 0), 0.34, 0.09,
		art._mat("wood_planks"), -1.0, Vector3.ZERO, 12, true)
	for i in 3:
		var angle := TAU * float(i) / 3.0
		art._cyl(parent, "StoolLeg", pos + Vector3(cos(angle) * 0.24,
			0.24, sin(angle) * 0.24), 0.045, 0.5, art._mat("bark"),
			-1.0, Vector3.ZERO, 8)


func _barrel(parent: Node, pos: Vector3) -> void:
	art._cyl(parent, "Barrel", pos + Vector3(0, 0.55, 0), 0.46, 1.1,
		art._mat("wood_planks", Vector3(3, 1, 1)), 0.4, Vector3.ZERO,
		14, true)
	for band_y in [0.25, 0.85]:
		art._cyl(parent, "BarrelBand", pos + Vector3(0, band_y, 0),
			0.475, 0.07, art._flat(Color(0.25, 0.24, 0.28)), -1.0,
			Vector3.ZERO, 14, false, false)


func _mug_prop(parent: Node, pos: Vector3, drink: Color) -> void:
	art._cyl(parent, "Mug", pos, 0.065, 0.15,
		art._mat("wood_planks"), 0.055, Vector3.ZERO, 10, false, false)
	art._cyl(parent, "MugFoam", pos + Vector3(0, 0.085, 0), 0.058, 0.03,
		art._flat(drink, 0.3), -1.0, Vector3.ZERO, 10, false, false)


func _lantern(parent: Node, ceiling_pos: Vector3,
		with_light: bool) -> void:
	art._cyl(parent, "LanternChain", ceiling_pos + Vector3(0, -0.35, 0),
		0.025, 0.7, art._flat(Color(0.2, 0.18, 0.16)), -1.0,
		Vector3.ZERO, 6, false, false)
	art._box(parent, "LanternGlass", ceiling_pos + Vector3(0, -0.9, 0),
		Vector3(0.34, 0.46, 0.34),
		art._mat("window_glow", Vector3.ONE, Color.WHITE, 1.0),
		false, Vector3.ZERO, false)
	art._cyl(parent, "LanternCap", ceiling_pos + Vector3(0, -0.6, 0),
		0.3, 0.18, art._flat(Color(0.2, 0.18, 0.16)), 0.06,
		Vector3.ZERO, 4, false, false)
	if with_light:
		art._torch_light(parent, ceiling_pos + Vector3(0, -0.95, 0),
			Color(1.0, 0.72, 0.42), 0.85, 11.0, 1)


func _fireplace(parent: Node, pos: Vector3, yaw: float,
		scale_factor: float) -> void:
	var holder := Node3D.new()
	holder.name = "Fireplace"
	holder.position = pos
	holder.rotation.y = yaw
	holder.scale = Vector3.ONE * scale_factor
	parent.add_child(holder)
	# Local +Z faces into the room.
	art._box(holder, "Hearth", Vector3(0, 1.05, 0),
		Vector3(2.2, 2.1, 0.7), art._mat("stone_brick", Vector3(2, 2, 1)),
		true)
	art._box(holder, "Firebox", Vector3(0, 0.62, 0.3),
		Vector3(1.25, 1.15, 0.25), art._flat(Color(0.08, 0.05, 0.04)),
		false, Vector3.ZERO, false)
	art._box(holder, "Mantel", Vector3(0, 2.2, 0.12),
		Vector3(2.5, 0.16, 0.95), art._mat("wood_planks"), true)
	art._box(holder, "Chimney", Vector3(0, 3.1, -0.1),
		Vector3(1.3, 1.9, 0.6), art._mat("stone_brick", Vector3(1, 2, 1)),
		true)
	for i in 3:
		var log_mesh: MeshInstance3D = art._cyl(holder, "FireLog",
			Vector3(-0.3 + i * 0.3, 0.22, 0.42), 0.09, 0.85,
			art._mat("bark"), -1.0, Vector3.ZERO, 8)
		log_mesh.rotation = Vector3(deg_to_rad(90), 0,
			deg_to_rad(-24 + i * 24))
	art._flame(holder, Vector3(0, 0.62, 0.42), 1.0)
	art._flame(holder, Vector3(-0.32, 0.5, 0.42), 0.65,
		Color(1.0, 0.45, 0.12))
	art._flame(holder, Vector3(0.32, 0.5, 0.42), 0.65,
		Color(1.0, 0.45, 0.12))
	art._torch_light(holder, Vector3(0, 1.0, 0.9),
		Color(1.0, 0.58, 0.28), 1.35, 12.0, 0)
	_mug_prop(holder, Vector3(-0.85, 2.36, 0.15), Color(0.95, 0.65, 0.2))
	art._cyl(holder, "MantelCandle", Vector3(0.85, 2.4, 0.15), 0.045,
		0.24, art._flat(Color(0.95, 0.9, 0.8)), -1.0, Vector3.ZERO, 8,
		false, false)


func _bed(parent: Node, pos: Vector3, yaw: float, blanket: Color,
		bed_id: String, rent: int, prompt: String) -> void:
	var holder := Node3D.new()
	holder.name = "Bed"
	holder.position = pos
	holder.rotation.y = yaw
	parent.add_child(holder)
	# Local -Z is the headboard end.
	art._box(holder, "BedFrame", Vector3(0, 0.32, 0),
		Vector3(1.5, 0.4, 2.7), art._mat("wood_planks"), true)
	art._box(holder, "Headboard", Vector3(0, 0.95, -1.35),
		Vector3(1.5, 1.5, 0.14), art._mat("wood_planks"), true)
	art._box(holder, "Footboard", Vector3(0, 0.65, 1.35),
		Vector3(1.5, 0.9, 0.14), art._mat("wood_planks"), true)
	art._box(holder, "Mattress", Vector3(0, 0.6, 0),
		Vector3(1.36, 0.24, 2.55), art._flat(Color(0.93, 0.9, 0.82)),
		true)
	art._box(holder, "Blanket", Vector3(0, 0.68, 0.42),
		Vector3(1.42, 0.16, 1.75), art._flat(blanket), false,
		Vector3.ZERO, false)
	art._sphere(holder, "Pillow", Vector3(0, 0.78, -1.0), 0.34,
		art._flat(Color(0.97, 0.95, 0.9)), Vector3(1.7, 0.45, 1.0),
		false)
	art._label(holder, "Sleep", Vector3(0, 1.95, 0),
		Color(1, 0.92, 0.75), 0.006)
	var body := StaticBody3D.new()
	body.name = "BedInteract"
	body.position = Vector3(0, 0.7, 0)
	body.set_script(InteractableScript)
	holder.add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.7, 1.3, 2.9)
	shape.shape = box
	body.add_child(shape)
	body.set("prompt", prompt)
	body.set("action", "bed")
	body.set("bed_id", bed_id)
	body.set("rent", rent)


func _table_chair(parent: Node, pos: Vector3, yaw: float) -> void:
	var holder := Node3D.new()
	holder.name = "TableChair"
	holder.position = pos
	holder.rotation.y = yaw
	parent.add_child(holder)
	art._box(holder, "TableTop", Vector3(0, 0.78, 0),
		Vector3(1.5, 0.09, 1.0), art._mat("wood_planks"), true)
	for sx in [-0.62, 0.62]:
		for sz in [-0.38, 0.38]:
			art._box(holder, "TableLeg", Vector3(sx, 0.38, sz),
				Vector3(0.1, 0.76, 0.1), art._mat("bark"))
	_mug_prop(holder, Vector3(0.35, 0.9, 0.15), Color(0.9, 0.85, 0.75))
	art._box(holder, "Book", Vector3(-0.3, 0.86, -0.1),
		Vector3(0.42, 0.07, 0.32), art._flat(Color(0.45, 0.2, 0.3)),
		false, Vector3(0, 0.4, 0), false)
	art._box(holder, "ChairSeat", Vector3(0, 0.5, 0.95),
		Vector3(0.55, 0.08, 0.55), art._mat("wood_planks"), true)
	art._box(holder, "ChairBack", Vector3(0, 0.95, 1.2),
		Vector3(0.55, 0.85, 0.08), art._mat("wood_planks"), true)
	for sx in [-0.22, 0.22]:
		for sz in [0.75, 1.15]:
			art._box(holder, "ChairLeg", Vector3(sx, 0.25, sz),
				Vector3(0.07, 0.5, 0.07), art._mat("bark"))


func _shelf_books(parent: Node, pos: Vector3, yaw: float) -> void:
	var holder := Node3D.new()
	holder.name = "Shelf"
	holder.position = pos
	holder.rotation.y = yaw
	parent.add_child(holder)
	for shelf_y in [0.0, 0.75]:
		art._box(holder, "ShelfBoard", Vector3(0, shelf_y, 0),
			Vector3(2.2, 0.08, 0.4), art._mat("wood_planks"), true)
		for i in 7:
			art._box(holder, "Book",
				Vector3(-0.9 + i * 0.27, shelf_y + 0.26, 0),
				Vector3(0.18, 0.44, 0.28),
				art._flat([Color(0.6, 0.25, 0.25),
					Color(0.25, 0.4, 0.65), Color(0.3, 0.55, 0.35),
					Color(0.7, 0.55, 0.25)][i % 4]),
				false, Vector3.ZERO, false)
