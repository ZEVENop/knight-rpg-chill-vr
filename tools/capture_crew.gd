extends SceneTree
## QA shots for weapon sheathe + NPC crew (v0.3.1):
##   v031_sheathed.png — TPP knight walking, sword in hip
##     scabbard, shield on back, crew following behind
##   v031_crew.png — crew flanking the drawn knight, party UI
##   v031_draw.png — mid-draw arc moment
##   v031_campfire.png — crew seated around the campfire
## Run under xvfb with a real renderer, e.g.:
##   xvfb-run godot --path . --script res://tools/capture_crew.gd
## Saves into ../shots/ next to the project folder.

var _shots_dir: String


func _initialize() -> void:
	_run()


func _run() -> void:
	root.get_node("Settings").set_value("quality", 0)
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.player_name = "Kael"
	gs.session_started = true
	gs.controls_locked = false
	var pm: Node = root.get_node("ProgressManager")
	var qm: Node = root.get_node("QuestManager")
	pm.level = 10
	qm.gold = 500
	pm.add_item("glowing_mushroom", 4)
	var player: Node = get_first_node_in_group("player")
	var cycle: Node = get_first_node_in_group("day_night")
	cycle.set_time_hours(10.5)
	_shots_dir = ProjectSettings.globalize_path("res://") + "../shots"
	DirAccess.make_dir_recursive_absolute(_shots_dir)

	var party: Node = get_first_node_in_group("party_manager")
	var sheathe: Node = get_first_node_in_group("sheathe_controller")
	party.save_path = "user://capture_party.json"
	party.reset_party()
	party.recruit("alden")
	party.recruit("sylvaris")
	party.recruit("elowen")

	# --- Sheathed TPP walk down Emberford street, crew behind ---
	player.global_position = Vector3(0, 1.2, 163)
	player.rotation.y = 0.0
	player.set_camera_mode(1) # TPP
	sheathe.set_sheathed(true, true, true)
	_place_crew(player)
	player.set("_cam_yaw", 0.62)
	player.set("_cam_yaw_target", 0.62)
	player.set("_cam_pos_smooth", Vector3.ZERO)
	Input.action_press("move_forward")
	for i in 38:
		await physics_frame
	print("DEBUG sheathed=", sheathe.is_sheathed,
		" alert=", party.combat_alert_timer,
		" danger=", sheathe._danger_nearby(),
		" weapon_parent=", sheathe.tpp_weapon().get_parent().name)
	await _save("v031_sheathed")
	Input.action_release("move_forward")

	# --- Draw moment: catch the arc mid-transition ---
	for member in party.recruited_members():
		member.set_command("hold")
		member.global_position = player.global_position \
			+ Vector3(4.5, 0.2, -2.0)
	sheathe.set_sheathed(true, true, true)
	for i in 4:
		await process_frame
	sheathe.set_sheathed(false, false, true)
	for i in 5:
		await process_frame
	await _save("v031_draw")
	for i in 25:
		await process_frame

	# --- Crew flanking the drawn knight, party UI visible ---
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(0, 1.2, 154)
	player.rotation.y = 0.0
	var members: Array = party.recruited_members()
	var spots := [Vector3(-2.2, 0.2, -1.2), Vector3(2.2, 0.2, -1.2),
		Vector3(0.0, 0.2, 3.2)]
	for i in members.size():
		members[i].global_position = player.global_position + spots[i]
		members[i].rotation.y = 0.0
		members[i].set_command("hold")
	player.set("_cam_yaw", 0.35)
	player.set("_cam_yaw_target", 0.35)
	player.set("_cam_pos_smooth", Vector3.ZERO)
	for i in 18:
		await process_frame
	await _save("v031_crew")

	# --- Campfire: crew seated around the fire with the player ---
	party.set_command_mode("follow")
	var rest: Node = get_first_node_in_group("rest_controller")
	var fire: Node = null
	for candidate in get_nodes_in_group("campfires"):
		if candidate.global_position.distance_to(Vector3(5, 0, 154)) < 4.0:
			fire = candidate
	player.global_position = fire.global_position + Vector3(0, 0.6, 2.4)
	rest.sit_at_campfire(fire, player)
	for i in 40:
		await process_frame
	await _save("v031_campfire")
	rest.stand_up()
	party.reset_party()
	print("capture_crew done")
	quit()


func _place_crew(player: Node) -> void:
	var party: Node = get_first_node_in_group("party_manager")
	var spots := [Vector3(-2.7, 0.3, 3.2), Vector3(2.7, 0.3, 3.2),
		Vector3(0.0, 0.3, 4.6)]
	var members: Array = party.recruited_members()
	for i in members.size():
		members[i].global_position = player.global_position + spots[i]
		members[i].rotation.y = 0.0


func _save(shot_name: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(_shots_dir + "/" + shot_name + ".png")
	print("capture: ", shot_name)
