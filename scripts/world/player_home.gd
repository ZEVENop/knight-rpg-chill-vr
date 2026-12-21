extends Node3D
## PlayerHome — v0.4.0 enterable player house in Emberford
## (external controller, one hook in main.gd).
##
## Exterior at HOME_POS (17.5, 161), SE plaza quadrant inside the
## palisade, door facing west to the plaza. Interior follows the
## InteriorBuilder pattern: enclosed room beneath the house at
## (17.5, -45, 161), reached by USE-door fade teleports, so safe
## zones / discovery / positional audio all agree.
##
## Inside: hanging lantern + warm light, bed (USE: RestController
## sleep = full heal + advance to morning, then autosave),
## storage chest (deposit/withdraw gold + potions, persisted to
## user://home_storage.json), fireplace, and a weapon rack that
## displays Lamoot sword models for every weapon tier owned
## (refreshes on ProgressManager.equipment_changed).
##
## Map contract: group "player_home", HOME_POS / home_position()
## for the golden HOME icon + fast travel (arrival at the door).

signal chest_changed
signal slept_home

const HOME_POS := Vector3(17.5, 0, 161)
const DOOR_POS := Vector3(14.35, 0.15, 161) # west of the house
const INTERIOR := Vector3(17.5, -45, 161)
const InteractableScript := preload("res://scripts/world/interactable.gd")
const CHEST_ITEMS: Array = ["health_potion", "mana_potion",
	"power_potion", "stamina_potion"]
const RACK_SWORDS: Array = ["sword_06", "sword_11", "sword_10",
	"sword_08", "sword_07", "sword_12"]

var art: Node # ArtBuilder helpers
var storage: Dictionary = {"gold": 0, "items": {}}
## Tests can point this at a temp file.
var save_path: String = "user://home_storage.json"

var _rack_holder: Node3D
var _chest_layer: CanvasLayer
var _chest_rows: VBoxContainer
var _chest_open: bool = false


func setup(main: Node3D, art_builder: Node) -> void:
	art = art_builder
	add_to_group("player_home")
	_load_storage()
	_build_exterior()
	_build_interior()
	_build_chest_menu()
	ProgressManager.equipment_changed.connect(_refresh_rack)
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest != null and rest.has_signal("slept"):
		rest.slept.connect(_on_slept)


static func home_position() -> Vector3:
	return HOME_POS


static func home_arrival() -> Vector3:
	return DOOR_POS + Vector3(0, 1.0, 0)


func _on_slept(bed_id: String, _hours: float) -> void:
	if bed_id != "home_bed":
		return
	# Autosave after sleeping at home (heal + time already done
	# by RestController.sleep_now).
	SaveSystem.save_game()
	slept_home.emit()
	_toast("🏠 Rested at home — game saved.")


func _toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(text)


# ------------------------------------------------------------------
# Exterior house (foundation-first, like OpenWorldBuilder._house)
# ------------------------------------------------------------------

func _build_exterior() -> void:
	var house := Node3D.new()
	house.name = "PlayerHomeHouse"
	house.position = HOME_POS + Vector3(0, 0.55, 0)
	house.rotation.y = deg_to_rad(90) # door (-Z local) faces west/plaza
	house.set_meta("building_base_y", 0.0)
	add_child(house)
	var width := 6.4
	var depth := 5.6
	art._box(house, "Foundation", Vector3(0, -0.85, 0),
		Vector3(width + 0.55, 1.7, depth + 0.55),
		art._mat("castle_stone", Vector3(3, 1, 1),
			Color(0.72, 0.68, 0.6)), true)
	art._box(house, "Walls", Vector3(0, 1.8, 0),
		Vector3(width, 3.6, depth),
		art._mat("plaster_timber", Vector3(2.4, 1.6, 1),
			Color(1.05, 0.95, 0.82)), true)
	var roof: Material = art._mat("shingles", Vector3(6, 3, 1),
		Color(0.55, 0.62, 0.95))
	var slope := atan2(1.7, depth * 0.5)
	var slab_len := sqrt(pow(depth * 0.5 + 0.45, 2) + 1.7 * 1.7)
	for side in [-1.0, 1.0]:
		art._box(house, "RoofSlab",
			Vector3(0, 3.6 + 0.82, side * depth * 0.25),
			Vector3(width + 0.9, 0.16, slab_len), roof, true,
			Vector3(side * slope, 0, 0))
	art._box(house, "Ridge", Vector3(0, 5.38, 0),
		Vector3(width + 0.95, 0.2, 0.3), art._mat("wood_planks",
			Vector3(4, 1, 1)))
	art._box(house, "Chimney", Vector3(width * 0.3, 5.5, 0.4),
		Vector3(0.75, 1.8, 0.75),
		art._mat("stone_brick", Vector3(1, 2, 1)), true)
	for side in [-1.0, 1.0]:
		art._box(house, "WindowGlow",
			Vector3(side * width * 0.3, 2.15, -depth * 0.5 - 0.05),
			Vector3(0.85, 1.0, 0.1),
			art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.9),
			false, Vector3.ZERO, false)
	art._box(house, "SignBoard", Vector3(0, 3.15, -depth * 0.5 - 0.28),
		Vector3(2.6, 0.62, 0.1), art._mat("wood_planks", Vector3(2, 1, 1)))
	art._label(house, "🏠 Your Home", Vector3(0, 3.15, -depth * 0.5 - 0.42),
		Color(1, 0.88, 0.55), 0.007)
	# Door visual + USE teleport on the plaza-facing wall.
	_door_visual(self, Vector3(14.62, 0, 161), PI / 2)
	_interact(self, Vector3(14.55, 1.1, 161), Vector3(0.6, 2.3, 1.4),
		"Enter your home", "door",
		INTERIOR + Vector3(-3.6, 0.15, 0), -PI / 2)
	# Garden mushrooms + lantern post by the door.
	ModelLibrary.spawn(self, "mushroom_08", Vector3(14.8, 0, 158.6),
		0.7, 0.6, {"vis_range": 42.0})
	ModelLibrary.spawn(self, "mushroom_03", Vector3(14.9, 0, 163.4),
		0.55, 2.1, {"vis_range": 42.0})


func _door_visual(parent: Node, pos: Vector3, yaw: float) -> void:
	var holder := Node3D.new()
	holder.name = "HomeDoorway"
	holder.position = pos
	holder.rotation.y = yaw
	parent.add_child(holder)
	art._box(holder, "DoorFrame", Vector3(0, 1.15, -0.05),
		Vector3(1.35, 2.45, 0.18), art._mat("wood_planks"))
	art._box(holder, "DoorLeaf", Vector3(0, 1.08, -0.16),
		Vector3(1.05, 2.15, 0.1), art._mat("door"))
	art._sphere(holder, "DoorKnob", Vector3(0.36, 1.05, -0.26), 0.055,
		art._mat("gold"), Vector3.ONE, false)
	art._box(holder, "DoorStep", Vector3(0, 0.09, -0.55),
		Vector3(1.7, 0.18, 0.9), art._mat("cobble", Vector3(2, 1, 1)),
		true)
	art._box(holder, "LanternArm", Vector3(0.95, 2.5, -0.35),
		Vector3(0.08, 0.08, 0.7), art._flat(Color(0.2, 0.16, 0.12)))
	art._box(holder, "LanternGlass", Vector3(0.95, 2.18, -0.62),
		Vector3(0.3, 0.42, 0.3),
		art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.95),
		false, Vector3.ZERO, false)
	art._torch_light(holder, Vector3(0.95, 2.2, -0.7),
		Color(1.0, 0.72, 0.42), 1.0, 10.0, 1)


func _interact(parent: Node, pos: Vector3, size: Vector3,
		prompt: String, action: String, destination: Vector3,
		yaw: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Interactable_" + action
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
	return body


# ------------------------------------------------------------------
# Interior
# ------------------------------------------------------------------

func _build_interior() -> void:
	var room := Node3D.new()
	room.name = "PlayerHomeInterior"
	add_child(room)
	var size := Vector3(10, 3.8, 8)
	var wall: Material = art._mat("plaster_timber", Vector3(3, 2, 1),
		Color(1.05, 0.94, 0.82))
	art._box(room, "Floor", INTERIOR + Vector3(0, -0.15, 0),
		Vector3(size.x, 0.3, size.z),
		art._mat("wood_planks", Vector3(5, 4, 1)), true)
	art._box(room, "Ceiling", INTERIOR + Vector3(0, size.y + 0.15, 0),
		Vector3(size.x, 0.3, size.z), art._mat("wood_planks"), true)
	art._box(room, "WallNorth", INTERIOR + Vector3(0, size.y * 0.5, -4),
		Vector3(size.x, size.y, 0.3), wall, true)
	art._box(room, "WallSouth", INTERIOR + Vector3(0, size.y * 0.5, 4),
		Vector3(size.x, size.y, 0.3), wall, true)
	art._box(room, "WallWest", INTERIOR + Vector3(-5, size.y * 0.5, 0),
		Vector3(0.3, size.y, size.z), wall, true)
	art._box(room, "WallEast", INTERIOR + Vector3(5, size.y * 0.5, 0),
		Vector3(0.3, size.y, size.z), wall, true)
	art._box(room, "Rug", INTERIOR + Vector3(0.2, 0.015, 0.4),
		Vector3(5.2, 0.03, 3.8), art._mat("carpet", Vector3(4, 3, 1)),
		false, Vector3.ZERO, false)
	# Hanging lantern (the room's main warm light, tier 0).
	art._cyl(room, "LanternChain", INTERIOR + Vector3(0, 3.45, 0),
		0.025, 0.7, art._flat(Color(0.2, 0.18, 0.16)), -1.0,
		Vector3.ZERO, 6, false, false)
	art._box(room, "LanternGlass", INTERIOR + Vector3(0, 2.9, 0),
		Vector3(0.36, 0.48, 0.36),
		art._mat("window_glow", Vector3.ONE, Color.WHITE, 1.0),
		false, Vector3.ZERO, false)
	art._cyl(room, "LanternCap", INTERIOR + Vector3(0, 3.2, 0),
		0.32, 0.18, art._flat(Color(0.2, 0.18, 0.16)), 0.06,
		Vector3.ZERO, 4, false, false)
	art._torch_light(room, INTERIOR + Vector3(0, 2.85, 0),
		Color(1.0, 0.72, 0.42), 1.35, 14.0, 0)
	# Window with moonlight on the south wall.
	art._box(room, "WindowGlow", INTERIOR + Vector3(-2.4, 2.2, 3.82),
		Vector3(1.4, 1.5, 0.1),
		art._mat("window_glow", Vector3.ONE, Color(0.8, 0.88, 1.2), 0.85),
		false, Vector3.ZERO, false)
	_build_bed(room)
	_build_fireplace(room)
	_build_chest(room)
	_build_rack(room)
	# Table + chair + bookshelf dressing.
	art._box(room, "TableTop", INTERIOR + Vector3(0.6, 0.78, 2.2),
		Vector3(1.6, 0.09, 1.0), art._mat("wood_planks"), true)
	for sx in [-0.68, 0.68]:
		for sz in [-0.38, 0.38]:
			art._box(room, "TableLeg",
				INTERIOR + Vector3(0.6 + sx, 0.38, 2.2 + sz),
				Vector3(0.1, 0.76, 0.1), art._mat("bark"))
	art._cyl(room, "Candle", INTERIOR + Vector3(0.6, 0.95, 2.2),
		0.045, 0.22, art._flat(Color(0.95, 0.9, 0.8)), -1.0,
		Vector3.ZERO, 8, false, false)
	art._flame(room, INTERIOR + Vector3(0.6, 1.14, 2.2), 0.32)
	# Exit door (west wall, back to Emberford).
	_door_visual(room, INTERIOR + Vector3(-4.82, 0, 0), PI / 2)
	_interact(room, INTERIOR + Vector3(-4.75, 1.1, 0),
		Vector3(0.6, 2.3, 1.4), "Leave your home", "door",
		DOOR_POS, PI / 2)
	AudioManager.add_positional_loop("home_hearth", "fire_loop",
		INTERIOR + Vector3(4.2, 1.0, -2.4), -12.0, 13.0)


func _build_bed(room: Node) -> void:
	var holder := Node3D.new()
	holder.name = "HomeBed"
	holder.position = INTERIOR + Vector3(-3.6, 0, -2.4)
	holder.rotation.y = PI / 2
	room.add_child(holder)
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
		Vector3(1.42, 0.16, 1.75), art._flat(Color(0.35, 0.45, 0.75)),
		false, Vector3.ZERO, false)
	art._sphere(holder, "Pillow", Vector3(0, 0.78, -1.0), 0.34,
		art._flat(Color(0.97, 0.95, 0.9)), Vector3(1.7, 0.45, 1.0),
		false)
	art._label(holder, "Sleep (heal + save)", Vector3(0, 1.95, 0),
		Color(1, 0.92, 0.75), 0.006)
	var body := _interact(holder, Vector3(0, 0.7, 0),
		Vector3(1.7, 1.3, 2.9), "Sleep in your bed", "bed",
		Vector3.ZERO, 0.0)
	body.set("bed_id", "home_bed")
	body.set("rent", 0)


func _build_fireplace(room: Node) -> void:
	var holder := Node3D.new()
	holder.name = "HomeFireplace"
	holder.position = INTERIOR + Vector3(4.55, 0, -2.4)
	holder.rotation.y = -PI / 2 # local +Z faces into the room
	room.add_child(holder)
	art._box(holder, "Hearth", Vector3(0, 1.05, 0),
		Vector3(2.2, 2.1, 0.7),
		art._mat("stone_brick", Vector3(2, 2, 1)), true)
	art._box(holder, "Firebox", Vector3(0, 0.62, 0.3),
		Vector3(1.25, 1.15, 0.25), art._flat(Color(0.08, 0.05, 0.04)),
		false, Vector3.ZERO, false)
	art._box(holder, "Mantel", Vector3(0, 2.2, 0.12),
		Vector3(2.5, 0.16, 0.95), art._mat("wood_planks"), true)
	art._box(holder, "Chimney", Vector3(0, 3.0, -0.1),
		Vector3(1.3, 1.7, 0.6),
		art._mat("stone_brick", Vector3(1, 2, 1)), true)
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
		Color(1.0, 0.58, 0.28), 1.25, 11.0, 0)
	# A displayed sword over the mantel.
	var mantel_sword := ModelLibrary.spawn(holder, "sword_11",
		Vector3(0, 2.62, 0.42), 1.5, 0.0,
		{"scale_mode": "length", "vis_range": 30.0})
	if mantel_sword != null:
		mantel_sword.rotation = Vector3(0, 0, deg_to_rad(8))


func _build_chest(room: Node) -> void:
	var holder := Node3D.new()
	holder.name = "HomeChest"
	holder.position = INTERIOR + Vector3(-3.8, 0, 2.9)
	holder.rotation.y = deg_to_rad(25)
	room.add_child(holder)
	art._box(holder, "ChestBody", Vector3(0, 0.38, 0),
		Vector3(1.5, 0.76, 0.9), art._mat("wood_planks"), true)
	art._box(holder, "ChestLid", Vector3(0, 0.86, 0),
		Vector3(1.56, 0.22, 0.96), art._mat("wood_planks"), true)
	for sx in [-0.55, 0.55]:
		art._box(holder, "ChestBand", Vector3(sx, 0.55, 0),
			Vector3(0.12, 1.0, 0.98), art._flat(Color(0.35, 0.3, 0.2)),
			false, Vector3.ZERO, false)
	art._box(holder, "ChestLock", Vector3(0, 0.72, -0.5),
		Vector3(0.22, 0.3, 0.08), art._mat("gold"),
		false, Vector3.ZERO, false)
	art._label(holder, "Storage Chest", Vector3(0, 1.55, 0),
		Color(1, 0.92, 0.7), 0.006)
	_interact(holder, Vector3(0, 0.7, 0), Vector3(1.8, 1.4, 1.2),
		"Open storage chest", "home_chest", Vector3.ZERO, 0.0)


func _build_rack(room: Node) -> void:
	var holder := Node3D.new()
	holder.name = "WeaponRack"
	holder.position = INTERIOR + Vector3(1.8, 0, -3.62)
	room.add_child(holder)
	art._box(holder, "RackBack", Vector3(0, 1.25, -0.12),
		Vector3(3.4, 2.5, 0.14), art._mat("wood_planks", Vector3(3, 2, 1)),
		true)
	for sx in [-1.55, 1.55]:
		art._box(holder, "RackPost", Vector3(sx, 1.25, 0.08),
			Vector3(0.16, 2.5, 0.3), art._mat("bark"), true)
	art._box(holder, "RackShelf", Vector3(0, 0.28, 0.12),
		Vector3(3.4, 0.12, 0.5), art._mat("wood_planks"), true)
	art._label(holder, "Weapon Rack", Vector3(0, 2.85, 0.1),
		Color(1, 0.92, 0.7), 0.006)
	_rack_holder = Node3D.new()
	_rack_holder.name = "RackSwords"
	holder.add_child(_rack_holder)
	_interact(holder, Vector3(0, 1.2, 0.3), Vector3(3.4, 2.4, 0.8),
		"Inspect weapon rack", "home_rack", Vector3.ZERO, 0.0)
	_refresh_rack()


## Display one imported sword per owned weapon tier (tier 0..N).
func _refresh_rack() -> void:
	if _rack_holder == null:
		return
	for child in _rack_holder.get_children():
		child.queue_free()
	var owned := clampi(ProgressManager.weapon_tier + 1, 1,
		RACK_SWORDS.size())
	for tier in owned:
		var x := -1.35 + float(tier) * 0.54
		var holder := ModelLibrary.spawn(_rack_holder,
			String(RACK_SWORDS[tier]), Vector3(x, 1.32, 0.16), 1.7,
			0.0, {"scale_mode": "length", "vis_range": 30.0})
		if holder != null:
			# OBJ blade along +X: rotate upright, tip up.
			holder.rotation = Vector3(0, 0, deg_to_rad(90))
		if art != null:
			art._label(_rack_holder,
				ProgressManager.weapon_name(tier),
				Vector3(x, 0.52, 0.35), Color(0.95, 0.9, 0.75), 0.004)


func inspect_rack() -> void:
	_toast("⚔ Weapon rack: %s (tier %d) — %d blade(s) displayed." % [
		ProgressManager.weapon_name(ProgressManager.weapon_tier),
		ProgressManager.weapon_tier,
		clampi(ProgressManager.weapon_tier + 1, 1, RACK_SWORDS.size())])
	AudioManager.play_sfx("dialogue_blip", -9.0)


# ------------------------------------------------------------------
# Storage chest: gold + potions, persisted JSON
# ------------------------------------------------------------------

func stored_gold() -> int:
	return int(storage.get("gold", 0))


func stored_item(item_id: String) -> int:
	return int((storage.get("items", {}) as Dictionary).get(item_id, 0))


func deposit_gold(amount: int) -> int:
	var moved := mini(maxi(amount, 0), QuestManager.gold)
	if moved <= 0:
		return 0
	if not QuestManager.spend_gold(moved):
		return 0
	storage["gold"] = stored_gold() + moved
	_save_storage()
	chest_changed.emit()
	return moved


func withdraw_gold(amount: int) -> int:
	var moved := mini(maxi(amount, 0), stored_gold())
	if moved <= 0:
		return 0
	storage["gold"] = stored_gold() - moved
	QuestManager.add_gold(moved)
	_save_storage()
	chest_changed.emit()
	return moved


func deposit_item(item_id: String, amount: int = 1) -> int:
	var moved := mini(maxi(amount, 0), ProgressManager.item_count(item_id))
	if moved <= 0:
		return 0
	ProgressManager.add_item(item_id, -moved)
	var items: Dictionary = storage.get("items", {})
	items[item_id] = stored_item(item_id) + moved
	storage["items"] = items
	_save_storage()
	chest_changed.emit()
	return moved


func withdraw_item(item_id: String, amount: int = 1) -> int:
	var moved := mini(maxi(amount, 0), stored_item(item_id))
	if moved <= 0:
		return 0
	var items: Dictionary = storage.get("items", {})
	items[item_id] = stored_item(item_id) - moved
	storage["items"] = items
	ProgressManager.add_item(item_id, moved)
	_save_storage()
	chest_changed.emit()
	return moved


func _load_storage() -> void:
	storage = {"gold": 0, "items": {}}
	if not FileAccess.file_exists(save_path):
		return
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		storage["gold"] = maxi(0, int(parsed.get("gold", 0)))
		var items: Dictionary = {}
		var saved_items: Dictionary = parsed.get("items", {})
		for item_id in CHEST_ITEMS:
			items[item_id] = maxi(0, int(saved_items.get(item_id, 0)))
		storage["items"] = items


func _save_storage() -> void:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_warning("PlayerHome: cannot write %s" % save_path)
		return
	file.store_string(JSON.stringify(storage, "\t"))
	file.close()


func export_state() -> Dictionary:
	return storage.duplicate(true)


func import_state(data: Dictionary) -> void:
	storage = {"gold": maxi(0, int(data.get("gold", 0))),
		"items": (data.get("items", {}) as Dictionary).duplicate()}
	_save_storage()
	chest_changed.emit()


# ------------------------------------------------------------------
# Chest menu (touch-friendly, pauses like other menus)
# ------------------------------------------------------------------

func _build_chest_menu() -> void:
	_chest_layer = CanvasLayer.new()
	_chest_layer.name = "HomeChestMenu"
	_chest_layer.layer = 36
	_chest_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_chest_layer.visible = false
	add_child(_chest_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.06, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_chest_layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-430, -330)
	panel.size = Vector2(860, 660)
	_chest_layer.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	vbox.add_child(MenuStyle.make_title_label("🏠 Storage Chest", 40))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(800, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_chest_rows = VBoxContainer.new()
	_chest_rows.add_theme_constant_override("separation", 10)
	_chest_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_chest_rows)
	var close_button := MenuStyle.make_button("Close", 26, 58)
	close_button.pressed.connect(close_chest)
	vbox.add_child(close_button)


func open_chest() -> void:
	_chest_open = true
	_refresh_chest_rows()
	_chest_layer.visible = true
	get_tree().paused = true
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.play_sfx("board_open", -8.0)


func close_chest() -> void:
	_chest_open = false
	_chest_layer.visible = false
	get_tree().paused = false
	if not TouchControls.is_touch_platform() and GameState.session_started:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_chest_open() -> bool:
	return _chest_open


func _refresh_chest_rows() -> void:
	for child in _chest_rows.get_children():
		child.queue_free()
	_add_chest_row("🪙 Gold — bag %d · chest %d" % [
		QuestManager.gold, stored_gold()],
		"Deposit 100", func() -> void:
			deposit_gold(100)
			_refresh_chest_rows(),
		"Withdraw 100", func() -> void:
			withdraw_gold(100)
			_refresh_chest_rows(),
		"Deposit All", func() -> void:
			deposit_gold(QuestManager.gold)
			_refresh_chest_rows(),
		"Withdraw All", func() -> void:
			withdraw_gold(stored_gold())
			_refresh_chest_rows())
	for item_id in CHEST_ITEMS:
		var data: Dictionary = ProgressManager.ITEMS.get(item_id, {})
		var captured := String(item_id)
		_add_chest_row("%s — bag %d · chest %d" % [
			String(data.get("name", item_id)),
			ProgressManager.item_count(item_id), stored_item(item_id)],
			"Deposit 1", func() -> void:
				deposit_item(captured, 1)
				_refresh_chest_rows(),
			"Withdraw 1", func() -> void:
				withdraw_item(captured, 1)
				_refresh_chest_rows(),
			"Deposit All", func() -> void:
				deposit_item(captured,
					ProgressManager.item_count(captured))
				_refresh_chest_rows(),
			"Withdraw All", func() -> void:
				withdraw_item(captured, stored_item(captured))
				_refresh_chest_rows())


func _add_chest_row(label_text: String, b1: String, f1: Callable,
		b2: String, f2: Callable, b3: String, f3: Callable,
		b4: String, f4: Callable) -> void:
	var label := MenuStyle.make_label(label_text, 24, MenuStyle.PARCHMENT)
	_chest_rows.add_child(label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_chest_rows.add_child(row)
	for spec in [[b1, f1], [b2, f2], [b3, f3], [b4, f4]]:
		var button := MenuStyle.make_button(String(spec[0]), 20, 52)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(spec[1])
		row.add_child(button)
