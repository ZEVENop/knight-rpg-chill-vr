extends Node
## DiscoveryManager — SECRET/BONUS world state (v0.3.1).
##
## Owns the persistent state for the hidden waterfall cave, the
## cliffside beacon towers, viewpoint unlocks and the ancient
## waystone shrines built by scripts/world/secrets_builder.gd.
## Created by SecretsBuilder (one node hook in main.gd); registers
## in group "discovery_manager" so other systems can query it
## (e.g. shop_menu can ask blacksmith_price() for the Dwarf
## Blacksmith Blueprint discount — see has_blueprint()).
##
## Persistence: own JSON at user://discovery.json, written on every
## change, AND mirrored into GameState.flags ("disc_*") so the
## normal SaveSystem save also carries it. export_state() /
## import_state() are provided for a future SaveSystem block.
## Call reset_all() from a New Game flow to wipe discoveries.

signal beacon_lit(beacon_id: String)
signal waystone_discovered(waystone_id: String)
signal viewpoint_discovered(viewpoint_id: String)
signal cave_looted

## Beacon towers: id -> name, world pos (tower base), main quest
## whose completion ignites it.
const BEACONS: Dictionary = {
	"emberford": {"name": "Emberford Beacon",
		"pos": Vector3(-40, 3, 132), "quest": "talk_to_elder"},
	"willowmere": {"name": "Willowmere Beacon",
		"pos": Vector3(-47, 3, 104), "quest": "journey_willowmere"},
	"mushroom": {"name": "Mushroom Beacon",
		"pos": Vector3(73, 3, 127), "quest": "mushroom_forest"},
	"capital": {"name": "Capital Beacon",
		"pos": Vector3(43, 3, 41), "quest": "journey_capital"},
	"stonepeak": {"name": "Stonepeak Beacon",
		"pos": Vector3(-68, 3, -20), "quest": "royal_audience"},
}

## Waystone shrines near the 5 settlements. "arrival" is where
## fast travel drops the player (clear of the stone itself).
const WAYSTONES: Dictionary = {
	"emberford": {"name": "Emberford Waystone",
		"pos": Vector3(8.5, 0, 135), "arrival": Vector3(5.5, 1.2, 135)},
	"willowmere": {"name": "Willowmere Waystone",
		"pos": Vector3(-15, 0, 87), "arrival": Vector3(-17.5, 1.2, 87)},
	"mushroom": {"name": "Mushroom Waystone",
		"pos": Vector3(43, 0, 80.5), "arrival": Vector3(43, 1.2, 83.5)},
	"stonepeak": {"name": "Stonepeak Waystone",
		"pos": Vector3(-47.5, 0, 13.5),
		"arrival": Vector3(-45, 1.2, 13.5)},
	"capital": {"name": "Capital Waystone",
		"pos": Vector3(12.5, 0, 15), "arrival": Vector3(9.5, 1.2, 15)},
	# v0.4.2 outer-ring waystones (4 km world fast travel).
	"westwatch": {"name": "Westwatch Waystone",
		"pos": Vector3(-892, 0, 692), "arrival": Vector3(-895, 1.2, 692)},
	"graveyard": {"name": "Graveyard Waystone",
		"pos": Vector3(-1700, 0, 1334), "arrival": Vector3(-1700, 1.2, 1338)},
	"ember_pass": {"name": "Ember Pass Waystone",
		"pos": Vector3(1158, 0, -842), "arrival": Vector3(1155, 1.2, -842)},
	"citadel": {"name": "Ravine Citadel Waystone",
		"pos": Vector3(1628, 0, -1570), "arrival": Vector3(1631, 1.2, -1573)},
	"sky_shrine": {"name": "Sky Shrine Waystone",
		"pos": Vector3(1758, 0, 1492), "arrival": Vector3(1755, 1.2, 1492)},
}

## Viewpoints: standing in the radius discovers it, reveals the
## linked ProgressManager location on the world map, and plays a
## wind gust + music swell.
const VIEWPOINTS: Dictionary = {
	"ember_overlook": {"name": "Ember Overlook",
		"pos": Vector3(56, 2.8, 112), "reveal": "mushroom_outpost"},
	"waterfall_pond": {"name": "Waterfall Pond Vista",
		"pos": Vector3(23, 0, -42), "reveal": "fortress_gate"},
	"stonepeak_vista": {"name": "Stonepeak Vista",
		"pos": Vector3(-75, 2.2, 18), "reveal": "capital"},
	"gorge_bridge": {"name": "Gorge Bridge Vista",
		"pos": Vector3(0, 4.4, 194), "reveal": "dungeon"},
}

const WAYSTONE_RADIUS := 7.0
const VIEWPOINT_RADIUS := 5.5
const BLUEPRINT_DISCOUNT := 0.25

## Tests can point this at a temp file.
var save_path: String = "user://discovery.json"

var _state: Dictionary = _fresh_state()
var _check_timer: float = 0.0
var _menu_layer: CanvasLayer
var _menu_box: VBoxContainer
var _menu_open_for: String = ""
var _music_base_db: float = 0.0
var _swell_tween: Tween


static func _fresh_state() -> Dictionary:
	return {
		"beacons": {}, "waystones": {}, "viewpoints": {},
		"cave_found": false, "cave_looted": false,
		"blueprint": false,
	}


func _ready() -> void:
	add_to_group("discovery_manager")
	_load_persisted()
	QuestManager.quest_completed.connect(_on_quest_completed)
	_build_menu()
	set_process(true)


# ------------------------------------------------------------------
# Queries
# ------------------------------------------------------------------

func is_beacon_lit(beacon_id: String) -> bool:
	return bool(_state["beacons"].get(beacon_id, false))


func is_waystone_discovered(waystone_id: String) -> bool:
	return bool(_state["waystones"].get(waystone_id, false))


func is_viewpoint_discovered(viewpoint_id: String) -> bool:
	return bool(_state["viewpoints"].get(viewpoint_id, false))


func is_cave_found() -> bool:
	return bool(_state["cave_found"])


func is_cave_looted() -> bool:
	return bool(_state["cave_looted"])


func has_blueprint() -> bool:
	return bool(_state["blueprint"]) \
		or GameState.get_flag("dwarf_blueprint")


## Dwarf Blacksmith Blueprint: 25% off blacksmith prices. Shop UI
## hook — wrap any blacksmith price through this when available:
##   var dm = get_tree().get_first_node_in_group("discovery_manager")
##   if dm: price = dm.blacksmith_price(price)
func blacksmith_price(price: int) -> int:
	if has_blueprint():
		return maxi(1, int(round(price * (1.0 - BLUEPRINT_DISCOUNT))))
	return price


func discovered_waystone_ids() -> Array:
	var ids: Array = []
	for waystone_id in WAYSTONES:
		if is_waystone_discovered(waystone_id):
			ids.append(waystone_id)
	return ids


func lit_beacon_count() -> int:
	var count := 0
	for beacon_id in BEACONS:
		if is_beacon_lit(beacon_id):
			count += 1
	return count


# ------------------------------------------------------------------
# Beacons
# ------------------------------------------------------------------

func _on_quest_completed(quest_id: String) -> void:
	for beacon_id in BEACONS:
		if String(BEACONS[beacon_id]["quest"]) == quest_id:
			ignite_beacon(beacon_id, true)


## Light a beacon (idempotent). announce=false for silent restore.
func ignite_beacon(beacon_id: String, announce: bool = true) -> bool:
	if not BEACONS.has(beacon_id) or is_beacon_lit(beacon_id):
		return false
	_state["beacons"][beacon_id] = true
	_persist()
	_apply_beacon_visual(beacon_id)
	if announce:
		AudioManager.play_sfx("fire_blade", -6.0)
		toast("🔥 %s ignites — its light joins the valley chain (%d/%d)"
			% [BEACONS[beacon_id]["name"], lit_beacon_count(),
			BEACONS.size()])
	beacon_lit.emit(beacon_id)
	return true


## Manual lighting from the tower base: allowed once the linked
## main mission is complete (covers saves made before beacons
## existed, where no quest_completed signal will fire again).
func try_light_beacon(beacon_id: String) -> String:
	if is_beacon_lit(beacon_id):
		return "The %s burns bright." % BEACONS[beacon_id]["name"]
	var quest_id := String(BEACONS[beacon_id]["quest"])
	if not QuestManager.is_completed(quest_id):
		return "Cold and dark. The beacon answers to deeds — finish \"%s\" first." \
			% QuestManager.get_title(quest_id)
	ignite_beacon(beacon_id, true)
	return ""


func beacon_prompt(beacon_id: String) -> String:
	if is_beacon_lit(beacon_id):
		return String(BEACONS[beacon_id]["name"]) + " (lit)"
	var quest_id := String(BEACONS[beacon_id]["quest"])
	if QuestManager.is_completed(quest_id):
		return "Ignite the " + String(BEACONS[beacon_id]["name"])
	return String(BEACONS[beacon_id]["name"]) + " (unlit)"


## Push lit/unlit state into the built tower nodes. Builder tags
## each tower root with group "secret_beacons" + meta "beacon_id"
## and children named FlameGroup / BeaconLight / GlowQuad.
func refresh_beacon_visuals() -> void:
	for beacon_id in BEACONS:
		_apply_beacon_visual(beacon_id)


func _apply_beacon_visual(beacon_id: String) -> void:
	var lit := is_beacon_lit(beacon_id)
	for tower in get_tree().get_nodes_in_group("secret_beacons"):
		if String(tower.get_meta("beacon_id", "")) != beacon_id:
			continue
		for child_name in ["FlameGroup", "BeaconLight", "GlowQuad",
				"EmberParticles"]:
			var child := tower.get_node_or_null(child_name)
			if child != null:
				child.visible = lit
				if child is GPUParticles3D:
					(child as GPUParticles3D).emitting = lit


# ------------------------------------------------------------------
# Cave
# ------------------------------------------------------------------

func mark_cave_found() -> void:
	if is_cave_found():
		return
	_state["cave_found"] = true
	_persist()
	AudioManager.play_sfx("discover", -5.0)
	toast("🕳 Secret discovered: Hidden Waterfall Cave")


## Chest loot, once only: Gold Bars, an enchanted scroll and the
## Dwarf Blacksmith Blueprint. Returns false if already looted.
func loot_cave() -> bool:
	if is_cave_looted():
		return false
	_state["cave_looted"] = true
	_state["blueprint"] = true
	_persist()
	ProgressManager.add_item("gold_bar", 3)
	ProgressManager.add_item("scroll_fire", 1)
	# Not in ProgressManager.ITEMS (concurrent file); inventory is a
	# plain dict so the item still shows in the bag this session,
	# and the flag + discovery.json make the unlock permanent.
	ProgressManager.add_item("dwarf_blueprint", 1)
	GameState.set_flag("dwarf_blueprint", true)
	ProgressManager.add_xp(40)
	AudioManager.play_sfx("loot_pickup", -4.0)
	AudioManager.play_sfx("level_up", -7.0)
	toast("💰 Cave treasure: 3× Gold Bar, Enchanted Scroll (Fire Blade), "
		+ "Dwarf Blacksmith Blueprint — blacksmith prices −25%!")
	cave_looted.emit()
	return true


# ------------------------------------------------------------------
# Waystones / viewpoints (proximity, throttled)
# ------------------------------------------------------------------

func _process(delta: float) -> void:
	_check_timer -= delta
	if _check_timer > 0.0 or GameState.controls_locked:
		return
	_check_timer = 0.45
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	check_proximity(player.global_position)


## Public for tests: run one proximity sweep at a position.
func check_proximity(world_pos: Vector3) -> void:
	for waystone_id in WAYSTONES:
		if is_waystone_discovered(waystone_id):
			continue
		var pos: Vector3 = WAYSTONES[waystone_id]["pos"]
		if Vector2(world_pos.x - pos.x, world_pos.z - pos.z).length() \
				<= WAYSTONE_RADIUS:
			discover_waystone(waystone_id)
	for viewpoint_id in VIEWPOINTS:
		if is_viewpoint_discovered(viewpoint_id):
			continue
		var pos: Vector3 = VIEWPOINTS[viewpoint_id]["pos"]
		if absf(world_pos.y - pos.y) > 4.5:
			continue
		if Vector2(world_pos.x - pos.x, world_pos.z - pos.z).length() \
				<= VIEWPOINT_RADIUS:
			discover_viewpoint(viewpoint_id)


func discover_waystone(waystone_id: String) -> bool:
	if not WAYSTONES.has(waystone_id) \
			or is_waystone_discovered(waystone_id):
		return false
	_state["waystones"][waystone_id] = true
	_persist()
	AudioManager.play_sfx("discover", -6.0)
	toast("🪨 Waystone discovered: %s — USE it to heal, save & fast travel"
		% WAYSTONES[waystone_id]["name"])
	waystone_discovered.emit(waystone_id)
	return true


func discover_viewpoint(viewpoint_id: String) -> bool:
	if not VIEWPOINTS.has(viewpoint_id) \
			or is_viewpoint_discovered(viewpoint_id):
		return false
	_state["viewpoints"][viewpoint_id] = true
	_persist()
	# Reveal the region on the world map (map draws discovered
	# ProgressManager locations; discover() also toasts + saves
	# through the normal progress block).
	var reveal := String(VIEWPOINTS[viewpoint_id]["reveal"])
	if reveal != "":
		ProgressManager.discover(reveal)
	AudioManager.play_sfx("discover", -4.0)
	toast("🏔 Viewpoint discovered: %s" % VIEWPOINTS[viewpoint_id]["name"])
	_wind_gust_and_swell(VIEWPOINTS[viewpoint_id]["pos"])
	viewpoint_discovered.emit(viewpoint_id)
	return true


func _wind_gust_and_swell(at_pos: Vector3) -> void:
	AudioManager.play_sfx("whirlwind", -13.0)
	var weather := get_tree().get_first_node_in_group("weather_system_v2")
	if weather != null and weather.has_method("gust_at"):
		weather.gust_at(at_pos)
	# Music swell: +4 dB on the Music bus, easing back over ~3 s.
	var bus := AudioServer.get_bus_index("Music")
	if bus < 0:
		return
	if _swell_tween != null and _swell_tween.is_valid():
		_swell_tween.kill()
	else:
		_music_base_db = AudioServer.get_bus_volume_db(bus)
	_swell_tween = create_tween()
	_swell_tween.tween_method(
		func(db: float) -> void: AudioServer.set_bus_volume_db(bus, db),
		AudioServer.get_bus_volume_db(bus), _music_base_db + 4.0, 0.7)
	_swell_tween.tween_interval(1.1)
	_swell_tween.tween_method(
		func(db: float) -> void: AudioServer.set_bus_volume_db(bus, db),
		_music_base_db + 4.0, _music_base_db, 1.6)


# ------------------------------------------------------------------
# Waystone actions + menu
# ------------------------------------------------------------------

func heal_at_waystone() -> bool:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return false
	var combat: Node = player.get_node_or_null(
		"XROrigin3D/XRCamera3D/Combat")
	if combat != null and combat.has_method("heal"):
		combat.heal(9999.0)
	elif player.has_method("set_hp"):
		player.set_hp(9999.0)
	else:
		return false
	AudioManager.play_sfx("heal_light", -5.0)
	toast("✨ The waystone's runes mend your wounds.")
	return true


func save_at_waystone() -> bool:
	_persist()
	return SaveSystem.save_game()


## Fast travel to a discovered waystone (fade via RestController
## when present, horse comes along if mounted).
func travel_to_waystone(waystone_id: String) -> bool:
	if not is_waystone_discovered(waystone_id):
		return false
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return false
	var target: Vector3 = WAYSTONES[waystone_id]["arrival"]
	var horse := get_tree().get_first_node_in_group("horse")
	var mounted: bool = horse != null \
		and player.get("mounted_horse") == horse
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest != null and rest.has_method("fade_teleport"):
		rest.fade_teleport(player, target, player.rotation.y)
	else:
		player.global_position = target
		player.velocity = Vector3.ZERO
	if mounted:
		# Horse follows after the fade midpoint; a short delay is
		# enough and avoids it standing in the old spot visibly.
		get_tree().create_timer(0.45).timeout.connect(func() -> void:
			if is_instance_valid(horse):
				horse.global_position = target + Vector3(1.8, 0, 0)
				horse.velocity = Vector3.ZERO)
	AudioManager.play_sfx("intro_whoosh", -7.0)
	toast("🪨 " + String(WAYSTONES[waystone_id]["name"]))
	return true


func open_waystone_menu(waystone_id: String) -> void:
	discover_waystone(waystone_id)
	_menu_open_for = waystone_id
	_rebuild_menu()
	_menu_layer.visible = true
	get_tree().paused = true
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.play_sfx("board_open", -8.0)


func close_waystone_menu() -> void:
	_menu_layer.visible = false
	_menu_open_for = ""
	get_tree().paused = false
	if not TouchControls.is_touch_platform() \
			and GameState.session_started:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_menu_open() -> bool:
	return _menu_layer != null and _menu_layer.visible


func _build_menu() -> void:
	_menu_layer = CanvasLayer.new()
	_menu_layer.name = "WaystoneMenu"
	_menu_layer.layer = 36
	_menu_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_menu_layer.visible = false
	add_child(_menu_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.06, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	center.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(460, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 10)
	_menu_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_menu_box)


func _rebuild_menu() -> void:
	for child in _menu_box.get_children():
		child.queue_free()
	var title := MenuStyle.make_title_label(
		String(WAYSTONES[_menu_open_for]["name"]), 34)
	_menu_box.add_child(title)
	var heal_button := MenuStyle.make_button("✨ Heal (full HP)", 24, 54)
	heal_button.pressed.connect(func() -> void:
		heal_at_waystone()
		close_waystone_menu())
	_menu_box.add_child(heal_button)
	var save_button := MenuStyle.make_button("💾 Save Game", 24, 54)
	save_button.pressed.connect(func() -> void:
		save_at_waystone()
		close_waystone_menu())
	_menu_box.add_child(save_button)
	var travel_label := MenuStyle.make_label("Fast travel:", 22)
	_menu_box.add_child(travel_label)
	for waystone_id in WAYSTONES:
		if waystone_id == _menu_open_for:
			continue
		var discovered := is_waystone_discovered(waystone_id)
		var button := MenuStyle.make_button(
			("🪨 " + String(WAYSTONES[waystone_id]["name"]))
			if discovered else "🪨 ??? (undiscovered)", 22, 50)
		button.disabled = not discovered
		var target_id := String(waystone_id)
		button.pressed.connect(func() -> void:
			close_waystone_menu()
			travel_to_waystone(target_id))
		_menu_box.add_child(button)
	var close_button := MenuStyle.make_button("Close", 24, 54)
	close_button.pressed.connect(close_waystone_menu)
	_menu_box.add_child(close_button)


# ------------------------------------------------------------------
# Toast + persistence
# ------------------------------------------------------------------

func toast(text: String) -> void:
	# HUD listens to ProgressManager.toast_requested.
	ProgressManager.toast_requested.emit(text)


func export_state() -> Dictionary:
	return _state.duplicate(true)


func import_state(data: Dictionary) -> void:
	_state = _fresh_state()
	for key in _state:
		if data.has(key):
			_state[key] = data[key]
	_persist()
	refresh_beacon_visuals()


func reset_all() -> void:
	_state = _fresh_state()
	_persist()
	refresh_beacon_visuals()


func _persist() -> void:
	# Mirror into GameState.flags so SaveSystem carries it too.
	for beacon_id in BEACONS:
		GameState.set_flag("disc_beacon_" + beacon_id,
			is_beacon_lit(beacon_id))
	for waystone_id in WAYSTONES:
		GameState.set_flag("disc_waystone_" + waystone_id,
			is_waystone_discovered(waystone_id))
	for viewpoint_id in VIEWPOINTS:
		GameState.set_flag("disc_viewpoint_" + viewpoint_id,
			is_viewpoint_discovered(viewpoint_id))
	GameState.set_flag("disc_cave_found", is_cave_found())
	GameState.set_flag("disc_cave_looted", is_cave_looted())
	if has_blueprint():
		GameState.set_flag("dwarf_blueprint", true)
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_state, "\t"))
		file.close()


func _load_persisted() -> void:
	if FileAccess.file_exists(save_path):
		var file := FileAccess.open(save_path, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			file.close()
			if typeof(parsed) == TYPE_DICTIONARY:
				for key in _state:
					if parsed.has(key):
						_state[key] = parsed[key]
	# Flags from a loaded save win over the sidecar file (they are
	# what the player actually saved in that slot).
	for beacon_id in BEACONS:
		if GameState.get_flag("disc_beacon_" + beacon_id):
			_state["beacons"][beacon_id] = true
	for waystone_id in WAYSTONES:
		if GameState.get_flag("disc_waystone_" + waystone_id):
			_state["waystones"][waystone_id] = true
	for viewpoint_id in VIEWPOINTS:
		if GameState.get_flag("disc_viewpoint_" + viewpoint_id):
			_state["viewpoints"][viewpoint_id] = true
	if GameState.get_flag("disc_cave_found"):
		_state["cave_found"] = true
	if GameState.get_flag("disc_cave_looted"):
		_state["cave_looted"] = true
	if GameState.get_flag("dwarf_blueprint"):
		_state["blueprint"] = true
