extends SceneTree
## Headless logic tests. Run with:
##   godot --headless --path . --script res://tests/run_tests.gd
## Prints PASS/FAIL per check and exits non-zero on any failure.

var _passed: int = 0
var _failed: int = 0


func _check(test_name: String, condition: bool) -> void:
	if condition:
		_passed += 1
		print("PASS: ", test_name)
	else:
		_failed += 1
		printerr("FAIL: ", test_name)


# Autoload identifiers are not available when compiling a --script
# main loop, so fetch the autoload nodes dynamically.
var GS: Node
var QM: Node
var DM: Node
var SS: Node


func _initialize() -> void:
	await process_frame
	GS = root.get_node("GameState")
	QM = root.get_node("QuestManager")
	DM = root.get_node("DialogueManager")
	SS = root.get_node("SaveSystem")

	# --- Input actions -------------------------------------------------
	for action in ["move_forward", "move_back", "move_left", "move_right",
			"sprint", "jump", "interact", "attack", "block", "toggle_mode",
			"whistle", "mount", "rest", "save_game", "load_game", "pause",
			"toggle_vr", "dialogue_next", "toggle_camera", "toggle_missions"]:
		_check("input action exists: " + action, InputMap.has_action(action))

	# --- Mode toggle ---------------------------------------------------
	_check("starts in Mission Mode", not GS.is_chill())
	_check("toggle to Chill succeeds", GS.toggle_mode() and GS.is_chill())
	_check("toggle back to Mission succeeds",
		GS.toggle_mode() and not GS.is_chill())
	GS.dialogue_active = true
	_check("toggle blocked during dialogue", not GS.toggle_mode())
	GS.dialogue_active = false

	# --- Dialogue ------------------------------------------------------
	DM.start_dialogue("Tester", ["Line one.", "Line two."])
	_check("dialogue active after start", DM.is_active)
	DM.advance()
	DM.advance()
	_check("dialogue ends after last line", not DM.is_active)
	_check("dialogue unlocks mode toggle", GS.can_toggle_mode())

	# --- Quest chain ---------------------------------------------------
	_check("quest starts", QM.start_quest("talk_to_elder"))
	_check("quest completes", QM.complete_quest("talk_to_elder"))
	_check("next quest auto-starts", QM.is_active("rescue_princess"))
	_check("fortress unlocked flag set", GS.get_flag("fortress_unlocked"))

	# --- Save/load round-trip ------------------------------------------
	SS.save_path = "user://test_save.json"
	var payload := {
		"version": 1, "play_mode": 1,
		"player_position": [3.5, 1.2, -42.0], "player_hp": 55.0,
		"time_hours": 21.25,
		"flags": {"princess_rescued": true},
		"quests": QM.export_state(),
	}
	_check("save_data writes", SS.save_data(payload))
	var loaded: Dictionary = SS.load_data()
	_check("load_data returns object", not loaded.is_empty())
	_check("round-trip play_mode", int(loaded.get("play_mode", -1)) == 1)
	_check("round-trip position",
		absf(float(loaded["player_position"][2]) + 42.0) < 0.001)
	_check("round-trip time", absf(float(loaded.get("time_hours", 0.0)) - 21.25) < 0.001)
	SS.save_path = "user://save.json"

	# --- Main scene integration ----------------------------------------
	var main_scene := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main_scene)
	await physics_frame
	await physics_frame
	await process_frame

	var player: Node = get_first_node_in_group("player")
	_check("player exists in main scene", player != null)
	var horse: Node = get_first_node_in_group("horse")
	_check("horse exists in main scene", horse != null)
	var cycle: Node = get_first_node_in_group("day_night")
	_check("day/night cycle exists", cycle != null)

	# Combat: damage, block reduction, heal, death, respawn.
	var combat: Node = player.get_node("XROrigin3D/XRCamera3D/Combat")
	combat.take_damage(30.0)
	_check("player takes damage", absf(combat.hp - 70.0) < 0.01)
	combat.set_blocking(true)
	combat.take_damage(20.0)
	_check("block reduces damage", absf(combat.hp - 67.0) < 0.01)
	combat.set_blocking(false)
	combat.heal(50.0)
	_check("heal clamps to max", absf(combat.hp - 100.0) < 0.01)
	_check("attack spends stamina", combat.try_attack() and combat.stamina < 100.0)

	# Enemy: provocation and Chill de-aggro.
	var enemies: Array = get_nodes_in_group("enemies")
	_check("enemies exist in main scene", enemies.size() >= 2)
	var enemy: Node = enemies[0]
	enemy.take_damage(10.0)
	_check("enemy provoked by damage", enemy.provoked and enemy.hp < enemy.max_hp)
	var calm_enemy: Node = enemies[1]
	calm_enemy.state = calm_enemy.State.CHASE
	GS.set_mode(GS.PlayMode.CHILL)
	_check("chill mode de-aggros calm enemy",
		calm_enemy.state == calm_enemy.State.RETURN_HOME)
	GS.set_mode(GS.PlayMode.MISSION)

	# Horse mount/dismount and recall.
	horse.mount(player)
	await physics_frame
	_check("player mounted on horse", player.mounted_horse == horse)
	horse.force_dismount()
	await physics_frame
	_check("player dismounted", player.mounted_horse == null)
	horse.recall_to(player.global_position + Vector3(0, 0, 20))
	_check("whistle recall sets target", horse._recall_target != Vector3.INF)

	# Day/night + rest.
	cycle.set_time_hours(23.0)
	_check("night detected", cycle.is_night())
	var slept: float = cycle.rest_until_morning()
	_check("rest advances to morning",
		absf(cycle.get_time_hours() - 7.0) < 0.01 and slept > 0.0)

	# Campfire rest interaction.
	var campfire: Node = get_first_node_in_group("campfires")
	_check("campfire exists", campfire != null)
	cycle.set_time_hours(22.0)
	combat.take_damage(40.0)
	campfire.interact(player)
	_check("campfire rest heals and advances time",
		absf(combat.hp - 100.0) < 0.01 and absf(cycle.get_time_hours() - 7.0) < 0.01)

	# Princess quest completion, then boss defeat (last: mutates flags).
	_check("rescue quest completes", QM.complete_quest("rescue_princess"))
	_check("princess flag set", GS.get_flag("princess_rescued"))
	_check("boss quest auto-starts", QM.is_active("defeat_demon_king"))
	var boss: Node = get_first_node_in_group("boss")
	_check("boss exists", boss != null)
	boss.hp = 10.0
	boss.take_damage(25.0)
	_check("boss defeated flag set", GS.get_flag("demon_king_defeated"))
	_check("boss quest completed", QM.is_completed("defeat_demon_king"))
	_check("boss fight unlocks mode toggle", GS.can_toggle_mode())

	# Save/load applied to the live scene.
	SS.save_path = "user://test_save.json"
	_check("live save succeeds", SS.save_game())
	player.global_position = Vector3(0, 2, 0)
	_check("live load succeeds", SS.load_game())
	SS.save_path = "user://save.json"

	# Touch controls: node present, joystick math, force-show toggle.
	var touch: Node = main_scene.get_node_or_null("TouchLayer/TouchControls")
	_check("touch controls exist in main scene", touch != null)
	var touch_script: GDScript = load("res://scripts/ui/touch_controls.gd")
	var forward: Vector2 = touch_script.compute_joystick_vector(Vector2(0, -110), 110.0)
	_check("joystick up is full forward", absf(forward.y + 1.0) < 0.001)
	var dead: Vector2 = touch_script.compute_joystick_vector(Vector2(5, 5), 110.0)
	_check("joystick deadzone is zero", dead == Vector2.ZERO)
	var clamped: Vector2 = touch_script.compute_joystick_vector(Vector2(300, 0), 110.0)
	_check("joystick clamps to rim", absf(clamped.length() - 1.0) < 0.001)
	touch.set_force_visible(true)
	_check("touch controls force-show works", touch.visible)
	touch.set_force_visible(false)
	# Regression (first phone playtest): no controls on Android.
	_check("touch controls always show on Android",
		touch_script.platform_wants_touch("Android", []))
	_check("touch controls always show on iOS",
		touch_script.platform_wants_touch("iOS", []))
	_check("touch controls show for mobile feature tag",
		touch_script.platform_wants_touch("Web", ["mobile"]))
	_check("touch controls hidden on desktop Linux",
		not touch_script.platform_wants_touch("Linux", []))
	var view: Vector2 = touch._view_size()
	_check("touch view size is non-zero", view.x > 1.0 and view.y > 1.0)
	var buttons_on_screen := true
	for id in touch._buttons():
		var entry: Array = touch._buttons()[id]
		var center: Vector2 = entry[0]
		var radius: float = entry[1]
		if center.x - radius < 0.0 or center.y - radius < 0.0 \
				or center.x + radius > view.x or center.y + radius > view.y:
			buttons_on_screen = false
	_check("all touch buttons fit on screen", buttons_on_screen)

	# --- v0.2: art pass nodes -----------------------------------------
	_check("throne hall built", main_scene.get_node_or_null("ThroneHall") != null)
	_check("king npc in throne hall",
		main_scene.get_node_or_null("ThroneHall/KingAldric") != null)
	_check("mission board built",
		main_scene.get_node_or_null("MissionProps/MissionBoard") != null)
	_check("checkpoint ring built",
		main_scene.get_node_or_null("MissionProps/CheckpointRing") != null)
	_check("five star shards placed",
		get_nodes_in_group("star_shards").size() == 5)
	_check("objective marker exists",
		main_scene.get_node_or_null("ObjectiveMarker") != null)

	# --- v0.2: FPP/TPP camera toggle ----------------------------------
	player.set_camera_mode(1) # TPP
	_check("TPP mode active", player.is_tpp())
	var knight_model: Node = player.get_node_or_null("KnightModel")
	_check("knight model visible in TPP",
		knight_model != null and knight_model.visible)
	var sword_pivot: Node = combat.get_node_or_null("SwordPivot")
	_check("hands view-model hidden in TPP",
		sword_pivot != null and not sword_pivot.visible)
	player.toggle_camera()
	_check("toggle back to FPP", not player.is_tpp())
	_check("knight model hidden in FPP", not knight_model.visible)
	_check("hands view-model visible in FPP", sword_pivot.visible)

	# --- v0.2: side missions (always optional) -------------------------
	var gold_before: int = QM.gold
	_check("accept side mission", QM.accept_mission("meadow_guard"))
	_check("side mission tracked", QM.tracked_quest_id == "meadow_guard")
	QM.add_progress("meadow_guard", 1)
	_check("mission progress counts", QM.get_progress("meadow_guard") == 1)
	QM.add_progress("meadow_guard", 1)
	_check("side mission completes at target", QM.is_completed("meadow_guard"))
	_check("gold reward paid", QM.gold == gold_before + 60)
	_check("accept errand mission", QM.accept_mission("bread_delivery"))
	QM.npc_talked("Mira the Baker")
	_check("errand first step done", QM.get_progress("bread_delivery") == 1)
	QM.npc_talked("Elder Rowan")
	_check("errand completes", QM.is_completed("bread_delivery"))

	# Chill Mode hides the objective marker; progress is preserved.
	_check("accept rest mission", QM.accept_mission("campfire_rest"))
	GS.set_mode(GS.PlayMode.MISSION)
	await process_frame
	await process_frame
	var marker: Node = main_scene.get_node_or_null("ObjectiveMarker")
	_check("marker visible in Mission Mode", marker.visible)
	GS.set_mode(GS.PlayMode.CHILL)
	await process_frame
	await process_frame
	_check("marker hidden in Chill Mode", not marker.visible)
	_check("mission progress preserved in Chill",
		QM.is_active("campfire_rest"))
	GS.set_mode(GS.PlayMode.MISSION)
	QM.add_progress("campfire_rest", 1)
	_check("rest mission completes", QM.is_completed("campfire_rest"))

	# Mission board UI opens/pauses and closes/resumes.
	var hud: Node = main_scene.get_node_or_null("HUD")
	hud.open_mission_board()
	_check("mission board opens and pauses", hud.is_board_open() and paused)
	hud.close_mission_board()
	_check("mission board closes and resumes",
		not hud.is_board_open() and not paused)

	# Save round-trip carries camera mode + mission state.
	_check("accept shard mission", QM.accept_mission("star_shards"))
	QM.add_progress("star_shards", 2)
	player.set_camera_mode(1)
	var collected: Dictionary = SS.collect_data()
	_check("save carries camera mode", String(collected.get("camera_mode", "")) == "tpp")
	player.set_camera_mode(0)
	SS.apply_data(collected)
	_check("load restores TPP camera", player.is_tpp())
	_check("load restores mission progress",
		QM.get_progress("star_shards") == 2 and QM.is_active("star_shards"))
	_check("load restores tracked mission",
		QM.tracked_quest_id == "star_shards")
	player.set_camera_mode(0)

	print("RESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
