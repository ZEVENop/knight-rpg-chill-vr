extends SceneTree
## Headless probe: tavern menu, door teleport, async bed sleep.


func _initialize() -> void:
	_run()


func _run() -> void:
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.session_started = true
	gs.controls_locked = false
	var qm: Node = root.get_node("QuestManager")
	var player: Node = get_first_node_in_group("player")
	var cycle: Node = get_first_node_in_group("day_night")
	var rest: Node = get_first_node_in_group("rest_controller")
	var menu: Node = get_first_node_in_group("tavern_menu")
	qm.gold = 60
	menu.open("Barkeep Odessa")
	print("menu open+paused: ", menu.is_open(), " ", paused)
	menu._buy("mead")
	print("after buy mead: open=", menu.is_open(), " paused=", paused,
		" gold=", qm.gold, " drunk=", rest.drunk_level)
	# Exterior tavern door -> interior.
	player.global_position = Vector3(-10.8, 0.2, 156)
	player.rotation.y = PI / 2
	var door: Node = null
	for node in main_scene.get_node("Interiors").get_children():
		if node.name == "Interactable" and node.action == "door" \
				and node.global_position.distance_to(
					Vector3(-12.1, 1.1, 156)) < 1.0:
			door = node
	print("exterior door found: ", door != null,
		" prompt=", door.get_interact_prompt())
	door.interact(player)
	await create_timer(1.2).timeout
	print("teleported into tavern: ", player.global_position)
	# Async sleep in inn bed.
	cycle.set_time_hours(23.0)
	rest.inn_room_paid = false
	var ok: bool = rest.sleep_in_bed(player, "inn_bed", 15)
	await create_timer(3.2).timeout
	print("sleep ok=", ok, " time=", cycle.get_time_hours(),
		" gold=", qm.gold, " physics=", player.is_physics_processing())
	# Patron count + musician/barkeep present.
	print("patrons=", get_nodes_in_group("tavern_patrons").size(),
		" barkeep=", main_scene.get_node_or_null(
			"Interiors/TavernInterior/BarkeepOdessa") != null,
		" musician=", main_scene.get_node_or_null(
			"Interiors/TavernInterior/MusicianLyra") != null)
	quit()
