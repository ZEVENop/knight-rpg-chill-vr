extends SceneTree
## Secret/bonus world logic tests (v0.3.1). Run with:
##   godot --headless --path . --script res://tests/test_secrets.gd
## Kept separate from run_tests.gd so concurrent work there is
## untouched. Exits non-zero on any failure.

var _passed: int = 0
var _failed: int = 0


func _check(test_name: String, condition: bool) -> void:
	if condition:
		_passed += 1
		print("PASS: ", test_name)
	else:
		_failed += 1
		printerr("FAIL: ", test_name)


func _initialize() -> void:
	await process_frame
	var gs: Node = root.get_node("GameState")
	var qm: Node = root.get_node("QuestManager")
	var pm: Node = root.get_node("ProgressManager")
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await physics_frame
	await process_frame
	gs.session_started = true
	gs.controls_locked = false
	var manager: Node = get_first_node_in_group("discovery_manager")
	_check("discovery manager exists", manager != null)
	_check("weather system exists",
		get_first_node_in_group("weather_system_v2") != null)
	_check("5 beacon towers built",
		get_nodes_in_group("secret_beacons").size() == 5)
	if manager == null:
		quit(1)
		return
	manager.save_path = "user://test_discovery.json"
	manager.reset_all()

	# Cave loot: once only, blueprint discount applies.
	var gold_before: int = pm.item_count("gold_bar")
	_check("cave loot grants treasure", manager.loot_cave())
	_check("gold bars +3", pm.item_count("gold_bar") == gold_before + 3)
	_check("enchanted scroll granted", pm.item_count("scroll_fire") >= 1)
	_check("blueprint owned", manager.has_blueprint())
	_check("blacksmith discount 25%", manager.blacksmith_price(200) == 150)
	_check("cave loot only once", not manager.loot_cave())

	# Beacon: manual light blocked before mission, auto-ignites
	# when the linked main quest completes, state persists.
	_check("beacon starts unlit", not manager.is_beacon_lit("emberford"))
	_check("manual light blocked pre-mission",
		manager.try_light_beacon("emberford") != ""
		and not manager.is_beacon_lit("emberford"))
	if not qm.is_completed("talk_to_elder"):
		qm.start_quest("talk_to_elder")
		qm.complete_quest("talk_to_elder")
	_check("beacon ignites on mission complete",
		manager.is_beacon_lit("emberford"))
	var saved := FileAccess.get_file_as_string("user://test_discovery.json")
	var parsed: Variant = JSON.parse_string(saved)
	_check("beacon state saved to JSON",
		typeof(parsed) == TYPE_DICTIONARY
		and bool(parsed["beacons"].get("emberford", false)))
	_check("ignite idempotent", not manager.ignite_beacon("emberford"))

	# Viewpoint discovery by proximity + map reveal.
	manager.check_proximity(Vector3(56, 3.4, 112))
	_check("viewpoint discovered",
		manager.is_viewpoint_discovered("ember_overlook"))
	_check("viewpoint reveals region on map",
		bool(pm.discovered.get("mushroom_outpost", false)))

	# Waystone discovery, heal, fast travel.
	manager.check_proximity(Vector3(8.5, 1.2, 135))
	manager.check_proximity(Vector3(-15, 1.2, 87))
	_check("waystones discovered",
		manager.is_waystone_discovered("emberford")
		and manager.is_waystone_discovered("willowmere"))
	var player: Node = get_first_node_in_group("player")
	var combat: Node = player.get_node("XROrigin3D/XRCamera3D/Combat")
	combat.set_hp(25.0)
	_check("waystone heal restores HP",
		manager.heal_at_waystone() and combat.hp >= combat.max_hp - 0.01)
	player.global_position = Vector3(8.5, 1.2, 132)
	_check("waystone travel accepted",
		manager.travel_to_waystone("willowmere"))
	await create_timer(1.0).timeout
	_check("player arrived at willowmere waystone",
		player.global_position.distance_to(Vector3(-17.5, 1.2, 87)) < 2.5)
	_check("travel to undiscovered waystone refused",
		not manager.travel_to_waystone("capital"))

	print("test_secrets: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
