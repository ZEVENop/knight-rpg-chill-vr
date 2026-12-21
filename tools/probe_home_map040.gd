extends SceneTree
## v0.4.0 probe: imported models + Player Home + live map/minimap.
## Run: godot --headless --path . --script res://tools/probe_home_map040.gd

var _passed := 0
var _failed := 0


func _check(check_name: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("PASS: ", check_name, " ", detail)
	else:
		_failed += 1
		printerr("FAIL: ", check_name, " ", detail)


func _initialize() -> void:
	_run()


func _run() -> void:
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	for i in 16:
		await physics_frame
	var gs: Node = root.get_node("GameState")
	gs.session_started = true
	gs.controls_locked = false
	for i in 6:
		await physics_frame
	await process_frame

	# --- Models loaded + enemy visuals replaced, fallback intact.
	var model_world := main_scene.get_node_or_null("ModelWorld")
	_check("ModelWorld present", model_world != null)
	_check("models loaded >= 10", ModelLibrary.loaded_count() >= 10,
		"loaded=%d failed=%s spawns=%d" % [ModelLibrary.loaded_count(),
			str(ModelLibrary.failed_ids.keys()),
			ModelLibrary.spawn_count])
	_check("enemy visuals replaced >= 10",
		model_world != null and int(model_world.get("replaced_count")) >= 10,
		"replaced=%s" % str(model_world.get("replaced_count")
			if model_world != null else -1))
	var wolves := get_nodes_in_group("shadow_wolves")
	_check("3 shadow wolves", wolves.size() == 3, "n=%d" % wolves.size())
	_check("bone golem present",
		get_nodes_in_group("bone_golem").size() == 1)
	_check("2 undead present", get_nodes_in_group("undead").size() == 2)
	_check("castle manor present",
		get_nodes_in_group("castle_manor").size() == 1)
	var manor := get_first_node_in_group("castle_manor") as Node3D
	if manor != null:
		print("MANOR pos=", manor.global_position,
			" aabb_size=", manor.get_meta("model_aabb_size"))
	var mushrooms := main_scene.get_node_or_null(
		"ModelWorld/ImportedMushrooms")
	_check("mushrooms placed >= 25", mushrooms != null
		and int(mushrooms.get_meta("placed", 0)) >= 25,
		"placed=%s" % str(mushrooms.get_meta("placed", 0)
			if mushrooms != null else -1))
	# Grounding: every replaced enemy model holder at local y=0 and
	# its AABB min-Y (scaled) flush with the holder origin.
	var grounded := 0
	var checked := 0
	for enemy in get_nodes_in_group("enemies"):
		if not enemy.has_meta("model_visual"):
			continue
		for child in enemy.get_children():
			if String(child.name).begins_with("Model_"):
				checked += 1
				var aabb := ModelLibrary.local_aabb(child)
				if absf(aabb.position.y) < 0.06:
					grounded += 1
	_check("model feet grounded", checked > 0 and grounded == checked,
		"%d/%d" % [grounded, checked])

	# --- Player Home: structure, chest, rack, sleep+autosave.
	var home := get_first_node_in_group("player_home")
	_check("player_home present", home != null)
	_check("home exterior+interior", home != null
		and home.get_node_or_null("PlayerHomeHouse") != null
		and home.get_node_or_null("PlayerHomeInterior") != null)
	home.call("import_state", {"gold": 0, "items": {}})
	var qm: Node = root.get_node("QuestManager")
	var pm: Node = root.get_node("ProgressManager")
	qm.add_gold(500)
	var gold_before: int = qm.gold
	var deposited: int = home.call("deposit_gold", 200)
	_check("chest deposit gold", deposited == 200
		and int(home.call("stored_gold")) == 200
		and qm.gold == gold_before - 200)
	var withdrawn: int = home.call("withdraw_gold", 50)
	_check("chest withdraw gold", withdrawn == 50
		and int(home.call("stored_gold")) == 150
		and qm.gold == gold_before - 150)
	pm.add_item("health_potion", 3)
	var potions_before: int = pm.item_count("health_potion")
	home.call("deposit_item", "health_potion", 2)
	home.call("withdraw_item", "health_potion", 1)
	_check("chest potions round-trip",
		pm.item_count("health_potion") == potions_before - 1
		and int(home.call("stored_item", "health_potion")) == 1)
	home.call("open_chest")
	_check("chest menu opens+pauses", bool(home.call("is_chest_open"))
		and paused)
	home.call("close_chest")
	_check("chest menu closes+unpauses",
		not bool(home.call("is_chest_open")) and not paused)
	# Weapon rack displays owned tiers.
	pm.weapon_tier = 2
	pm.equipment_changed.emit()
	await process_frame
	var rack := home.get_node_or_null(
		"PlayerHomeInterior/WeaponRack/RackSwords")
	_check("rack shows 3 tiers", rack != null
		and rack.get_child_count() >= 3,
		"children=%d" % (rack.get_child_count() if rack != null else -1))
	# Sleep: heal + time advance + autosave file written.
	var player := get_first_node_in_group("player") as Node3D
	var combat: Node = player.get_node_or_null(
		"XROrigin3D/XRCamera3D/Combat")
	if combat != null and combat.has_method("take_damage"):
		combat.call("take_damage", 40.0)
	var hp_before := float(player.call("get_hp")) \
		if player.has_method("get_hp") else -1.0
	var cycle := get_first_node_in_group("day_night")
	if cycle != null and cycle.has_method("set_time_hours"):
		cycle.call("set_time_hours", 23.0)
	var save_system: Node = root.get_node("SaveSystem")
	var old_save_path: String = save_system.get("save_path")
	save_system.set("save_path", "user://probe_home_save.json")
	if FileAccess.file_exists("user://probe_home_save.json"):
		DirAccess.remove_absolute(
			ProjectSettings.globalize_path("user://probe_home_save.json"))
	var rest := get_first_node_in_group("rest_controller")
	var error := String(rest.call("sleep_now", player, "home_bed", 0))
	await process_frame
	var hp_after := float(player.call("get_hp")) \
		if player.has_method("get_hp") else -1.0
	var time_after := float(cycle.call("get_time_hours")) \
		if cycle != null else -1.0
	_check("home sleep heals", error == "" and hp_after > hp_before,
		"hp %.0f->%.0f" % [hp_before, hp_after])
	_check("home sleep advances to morning",
		time_after >= 5.0 and time_after <= 10.0,
		"time=%.2f" % time_after)
	_check("home sleep autosaves",
		FileAccess.file_exists("user://probe_home_save.json"))
	save_system.set("save_path", old_save_path)

	# --- Map icons: kinds, merchant live, travel HOME/waystone.
	var icons := MapIcons.collect(self)
	var kinds: Dictionary = {}
	for icon in icons:
		kinds[String(icon["kind"])] = int(kinds.get(icon["kind"], 0)) + 1
	print("ICON_KINDS ", kinds)
	_check("map icons home/villages/guild/dungeon/dragon/fortress",
		int(kinds.get("home", 0)) == 1
		and int(kinds.get("village", 0)) == 5
		and int(kinds.get("guild", 0)) == 1
		and int(kinds.get("dungeon", 0)) == 1
		and int(kinds.get("dragon", 0)) == 1
		and int(kinds.get("fortress", 0)) == 1)
	_check("map icons waystones >= 5",
		int(kinds.get("waystone", 0)) >= 5)
	# Fake a caravan to prove merchant icons are live.
	var caravan := Node3D.new()
	caravan.name = "ProbeCaravan"
	caravan.position = Vector3(4, 0, 100)
	caravan.add_to_group("merchant_caravans")
	main_scene.add_child(caravan)
	var icons2 := MapIcons.collect(self)
	var merchant_pos := Vector3.ZERO
	for icon in icons2:
		if String(icon["kind"]) == "merchant":
			merchant_pos = icon["pos"]
	_check("merchant icon live", merchant_pos == Vector3(4, 0, 100),
		str(merchant_pos))
	caravan.position = Vector3(9, 0, 90)
	for icon in MapIcons.collect(self):
		if String(icon["kind"]) == "merchant":
			merchant_pos = icon["pos"]
	_check("merchant icon moves", merchant_pos == Vector3(9, 0, 90))
	caravan.queue_free()
	# Travel HOME.
	player.global_position = Vector3(0, 1.2, 100)
	var home_icon: Dictionary = {}
	for icon in MapIcons.collect(self):
		if String(icon["kind"]) == "home":
			home_icon = icon
	_check("tap HOME travels", MapIcons.travel(self, home_icon)
		and player.global_position.distance_to(
			Vector3(14.35, 1.15, 161)) < 2.0,
		str(player.global_position))
	# Travel discovered waystone; undiscovered must refuse.
	var dm := get_first_node_in_group("discovery_manager")
	if dm != null and dm.has_method("reset_all"):
		dm.call("reset_all")
	var waystone_icon: Dictionary = {}
	for icon in MapIcons.collect(self):
		if String(icon["id"]) == "waystone_capital":
			waystone_icon = icon
	_check("undiscovered waystone refuses travel",
		not MapIcons.travel(self, waystone_icon))
	if dm != null:
		dm.call("discover_waystone", "capital")
	for icon in MapIcons.collect(self):
		if String(icon["id"]) == "waystone_capital":
			waystone_icon = icon
	_check("discovered waystone travels",
		MapIcons.travel(self, waystone_icon))
	for i in 50: # fade teleport tween
		await process_frame
	_check("waystone arrival near capital",
		player.global_position.distance_to(Vector3(9.5, 1.2, 15)) < 3.0,
		str(player.global_position))

	# --- World map opens with live icons; minimap toggles.
	var world_map := get_first_node_in_group("world_map")
	world_map.call("open")
	await process_frame
	_check("world map open + live icons",
		bool(world_map.call("is_open"))
		and (world_map.call("live_icons") as Array).size() >= 8,
		"live=%d" % (world_map.call("live_icons") as Array).size())
	world_map.call("close")
	var minimap := get_first_node_in_group("minimap")
	_check("minimap present with icons", minimap != null
		and int(minimap.call("icon_count")) >= 10,
		"icons=%s" % str(minimap.call("icon_count")
			if minimap != null else -1))
	minimap.call("set_hidden", true)
	_check("minimap hides", bool(minimap.call("is_minimap_hidden")))
	minimap.call("toggle")
	_check("minimap toggles back",
		not bool(minimap.call("is_minimap_hidden")))

	# --- Credits text carries CC-BY attributions.
	var hud := get_first_node_in_group("hud")
	var credits := ""
	if hud != null and hud.get_script() != null:
		credits = String(hud.get_script().call("credits_text"))
	_check("credits CC-BY attributions",
		credits.contains("CC-BY") and credits.contains("Quaternius")
		and credits.contains("LonesomeDucky")
		and credits.contains("Clint Bellanger"))

	print("PROBE_HOME_MAP040: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
