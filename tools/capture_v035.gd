extends SceneTree
## v0.3.5 QA shots: smooth knight front/side/back, crew lineup,
## guard livery lineup, varied villagers in Emberford street.
##   xvfb-run godot --path . --resolution 1280x720 \
##     --script res://tools/capture_v035.gd

var _shots_dir: String
var _player: Node
var _main: Node


func _initialize() -> void:
	_run()


func _run() -> void:
	root.get_node("Settings").set_value("quality", 2)
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.player_name = "Kael"
	gs.session_started = true
	gs.controls_locked = false
	var pm: Node = root.get_node("ProgressManager")
	pm.level = 10
	root.get_node("QuestManager").gold = 500
	pm.add_item("glowing_mushroom", 4)
	_player = get_first_node_in_group("player")
	get_first_node_in_group("day_night").set_time_hours(10.5)
	_shots_dir = ProjectSettings.globalize_path("res://") + "../shots035"
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	_main._touch_layer.visible = true
	var tc: Node = _main.get_node_or_null("TouchLayer/TouchControls")
	if tc != null and tc.has_method("set_force_visible"):
		tc.set_force_visible(true)
	var party: Node = get_first_node_in_group("party_manager")
	party.save_path = "user://capture_party035.json"
	party.reset_party()
	for id in ["alden", "sylvaris", "elowen", "borin"]:
		party.recruit(id)
	_player.global_position = Vector3(0, 1.2, 158)
	_player.rotation.y = 0.0
	_player.set_camera_mode(1)
	var sheathe: Node = get_first_node_in_group("sheathe_controller")
	sheathe.set_auto_sheathe(false)
	sheathe.set_sheathed(false, false, true)

	# Player front / side / back (camera orbit around TPP knight).
	for shot in [["kb035_knight_front", PI], ["kb035_knight_side", PI * 0.5],
			["kb035_knight_back", 0.0]]:
		_park_crew_far()
		_player.set("_model_yaw", 0.0)
		_cam(float(shot[1]))
		await _save(String(shot[0]))

	# Crew lineup: build each crew model directly (deterministic
	# QA framing) beside the player, all facing camera.
	_park_crew_far()
	var crew_defs := [
		["alden", Vector3(-3.6, 0.2, 155.8)],
		["sylvaris", Vector3(-1.8, 0.2, 155.8)],
		["elowen", Vector3(1.8, 0.2, 155.8)],
		["borin", Vector3(3.6, 0.2, 155.8)],
	]
	var holders: Array = []
	for def in crew_defs:
		var holder := Node3D.new()
		holders.append(holder)
		holder.position = def[1]
		holder.rotation.y = PI
		_main.add_child(holder)
		match String(def[0]):
			"alden":
				CharacterVisuals.build_knight(holder, {
					"cape": true, "weapon_tier": 1, "armor_tier": 2,
					"plume": Color(0.75, 0.72, 0.62),
					"plume_style": "feather",
					"tabard_color": Color(0.2, 0.3, 0.55),
					"cape_color": Color(0.16, 0.24, 0.46),
					"shield_chief": Color(0.2, 0.3, 0.55),
					"shield_emblem": Color(0.78, 0.66, 0.34),
					"armor_tint": Color(0.72, 0.74, 0.78)})
			"sylvaris":
				ClassVisuals.build_class_model("elf", holder, {
					"tunic_color": Color(0.16, 0.42, 0.4),
					"cloak_color": Color(0.12, 0.32, 0.34),
					"hair_color": Color(0.82, 0.84, 0.86)})
			"elowen":
				ClassVisuals.build_class_model("mage", holder, {
					"robe_color": Color(0.36, 0.22, 0.5),
					"trim_color": Color(0.3, 0.65, 0.62),
					"hair_color": Color(0.2, 0.14, 0.24)})
			"borin":
				ClassVisuals.build_class_model("dwarf", holder, {
					"tunic_color": Color(0.5, 0.24, 0.16),
					"beard_color": Color(0.72, 0.34, 0.14)})
	_cam(0.0)
	await _save("kb035_crew_lineup")
	for h in holders:
		h.queue_free()
	holders.clear()
	await process_frame

	# Guard livery lineup: Emberford / Willowmere / Forest /
	# Stonepeak / Capital / Royal.
	var guards := ["Emberford Guard", "Willowmere Guard", "Forest Guard",
		"Stonepeak Guard", "Capital Guard", "Royal Guard"]
	for i in guards.size():
		var holder := Node3D.new()
		holders.append(holder)
		holder.position = Vector3(
			_player.global_position.x - 4.2 + i * 1.7,
			0.2, _player.global_position.z - 2.2)
		holder.rotation.y = PI
		_main.add_child(holder)
		CharacterVisuals.build_knight(holder,
			CharacterVisuals.guard_outfit(guards[i], "Guard" + str(i)))
	_cam(0.0)
	await _save("kb035_guard_lineup")
	for h in holders:
		h.queue_free()
	holders.clear()
	await process_frame

	# Varied villagers row.
	var names := ["Villager Marta", "Mira the Baker", "Villager Fen",
		"Barkeep Odessa", "Sella", "Old Bram"]
	for i in names.size():
		var holder := Node3D.new()
		holder.position = Vector3(
			_player.global_position.x - 4.2 + i * 1.7,
			0.2, _player.global_position.z - 2.2)
		holder.rotation.y = PI
		_main.add_child(holder)
		var outfit := CharacterVisuals.villager_outfit(names[i])
		if i % 2 == 0:
			outfit["hat"] = true
		if i % 3 == 0:
			outfit["apron"] = true
		CharacterVisuals.build_villager(holder, outfit)
	_cam(0.0)
	await _save("kb035_villagers")
	party.reset_party()
	print("capture_v035 done")
	quit()


func _park_crew_far() -> void:
	var party: Node = get_first_node_in_group("party_manager")
	for member in party.recruited_members():
		member.set_command("hold")
		member.global_position = Vector3(6, 0.2, 168)


func _cam(yaw: float) -> void:
	_player.set("_cam_yaw", yaw)
	_player.set("_cam_yaw_target", yaw)
	_player.set("_cam_pitch", 0.18)
	_player.set("_cam_pitch_target", 0.18)
	_player.set("_cam_pos_smooth", Vector3.ZERO)


func _save(shot_name: String) -> void:
	for i in 24:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(_shots_dir + "/" + shot_name + ".png")
	print("capture: ", shot_name)
