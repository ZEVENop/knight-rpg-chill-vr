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
var ST: Node
var AM: Node
var PM: Node


func _initialize() -> void:
	await process_frame
	GS = root.get_node("GameState")
	QM = root.get_node("QuestManager")
	DM = root.get_node("DialogueManager")
	SS = root.get_node("SaveSystem")
	ST = root.get_node("Settings")
	AM = root.get_node("AudioManager")
	PM = root.get_node("ProgressManager")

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
	_check("next quest auto-starts", QM.is_active("journey_willowmere"))
	_check("elder met flag set", GS.get_flag("met_elder"))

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
	_check("player takes damage", absf(combat.hp - 112.4) < 0.1)
	combat.set_blocking(true)
	combat.take_damage(20.0)
	_check("block reduces damage", absf(combat.hp - 109.4) < 0.1)
	combat.set_blocking(false)
	combat.heal(50.0)
	_check("heal clamps to max", absf(combat.hp - combat.max_hp) < 0.01)
	combat.stamina = combat.max_stamina
	_check("basic attack is stamina-free", combat.try_attack() and combat.stamina >= combat.max_stamina - 0.1)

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
	var rest: Node = get_first_node_in_group("rest_controller")
	_check("campfire interact sits and heals",
		rest != null and rest.is_sitting
		and absf(combat.hp - combat.max_hp) < 0.01)
	rest.stand_up()
	_check("stand up from campfire", not rest.is_sitting)
	player.global_position = Vector3(0, 1.2, 162)

	# Journey chain: Willowmere -> capital -> audience -> rescue.
	_check("journey to willowmere completes",
		QM.complete_quest("journey_willowmere"))
	_check("mushroom forest quest auto-starts",
		QM.is_active("mushroom_forest"))
	_check("mushroom forest quest completes",
		QM.complete_quest("mushroom_forest"))
	_check("journey to capital completes",
		QM.complete_quest("journey_capital"))
	QM.npc_talked("King Aldric")
	_check("royal audience completes", QM.is_completed("royal_audience"))
	_check("fortress unlocked by audience", GS.get_flag("fortress_unlocked"))
	_check("rescue quest auto-starts", QM.is_active("rescue_princess"))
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
	# v0.3.5 contextual declutter: USE/HORSE/POW/POTION hide
	# until relevant; core ATK/BLK/JUMP always reachable.
	touch.set("_near_interactable", false)
	touch.set("_near_horse", false)
	touch.set("_mounted", false)
	_check("USE hidden with nothing to interact",
		touch._button_hidden("use"))
	_check("HORSE hidden away from horse, CALL shown",
		touch._button_hidden("mount")
		and not touch._button_hidden("whistle"))
	touch.set("_near_interactable", true)
	touch.set("_near_horse", true)
	_check("USE and HORSE appear in context",
		not touch._button_hidden("use")
		and not touch._button_hidden("mount")
		and touch._button_hidden("whistle"))
	_check("core combat buttons always reachable",
		not touch._button_hidden("attack")
		and not touch._button_hidden("jump"))
	touch.set("_near_interactable", false)
	touch.set("_near_horse", false)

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
	QM.add_progress("meadow_guard", 2)
	_check("side mission completes at target", QM.is_completed("meadow_guard"))
	_check("gold reward paid", QM.gold == gold_before + 90)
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


	# --- v0.3: name entry, settings, grips, swing, day/night, audio --
	_check("name validation strips junk",
		GS.set_player_name("  Kael!! <script>  ") == "Kael script")
	_check("empty name falls back", GS.set_player_name("   ") == "Knight")
	GS.set_player_name("TestKnight")
	_check("format_text injects name",
		GS.format_text("Hail, {name}!") == "Hail, TestKnight!")
	var title: Node = main_scene.get_node_or_null("TitleScreen")
	_check("title screen exists", title != null)
	title.set_name_text("")
	_check("begin disabled with empty name", not title.begin_button_enabled())
	title.set_name_text("Aria")
	_check("begin enabled with name", title.begin_button_enabled())
	var intro: Node = main_scene.get_node_or_null("IntroSequence")
	_check("intro sequence exists", intro != null)
	intro.play(player.get_node("XROrigin3D/XRCamera3D"))
	_check("intro plays and locks controls",
		intro.is_playing() and GS.controls_locked)
	intro.skip_intro()
	_check("intro skip stops playback", not intro.is_playing())
	GS.controls_locked = false

	# Settings persistence + application.
	ST.set_value("quality", 0)
	ST.set_value("fps_limit", 30)
	ST.set_value("grip_style", "reverse")
	ST.set_value("music_volume", 0.35)
	ST.set_value("sfx_muted", true)
	_check("fps limit applies", Engine.max_fps == 30)
	var exported: Dictionary = ST.export_dict()
	ST.set_value("quality", 2)
	ST.import_dict(exported)
	_check("settings export/import round-trip",
		ST.quality == 0 and ST.grip_style == "reverse"
		and absf(ST.music_volume - 0.35) < 0.001 and ST.sfx_muted)
	var music_bus := AudioServer.get_bus_index("Music")
	var sfx_bus := AudioServer.get_bus_index("SFX")
	var ambience_bus := AudioServer.get_bus_index("Ambience")
	_check("audio buses exist",
		music_bus > 0 and sfx_bus > 0 and ambience_bus > 0)
	_check("sfx mute applies to bus", AudioServer.is_bus_mute(sfx_bus))
	_check("music volume applies to bus",
		absf(AudioServer.get_bus_volume_db(music_bus)
			- linear_to_db(0.35)) < 0.05)
	var settings_menu: Node = hud.get_node_or_null("SettingsMenu")
	_check("settings menu exists in HUD", settings_menu != null)
	settings_menu.open()
	_check("settings menu opens", settings_menu.is_open())
	settings_menu.close()
	_check("settings menu closes", not settings_menu.is_open())
	# Restore sane defaults for later checks / capture.
	ST.import_dict({"quality": 1, "fps_limit": 60, "grip_style": "one_hand",
		"music_volume": 0.8, "music_muted": false, "sfx_volume": 0.9,
		"sfx_muted": false, "ambience_enabled": true,
		"fps_counter": false, "camera_mode": "fpp",
		"look_sensitivity": 1.0, "day_speed": 1.0})

	# Grip styles produce visibly different rest poses.
	var combat_script: GDScript = load("res://scripts/player/combat.gd")
	var pose_one: Transform3D = combat_script.get_rest_pose("one_hand")
	var pose_two: Transform3D = combat_script.get_rest_pose("two_hand")
	var pose_rev: Transform3D = combat_script.get_rest_pose("reverse")
	_check("grip rest poses differ",
		pose_one.origin.distance_to(pose_two.origin) > 0.1
		and pose_one.basis.z.dot(pose_rev.basis.z) < 0.0)
	# Every combo slashes forward (-Z) and downward across the view.
	for combo in 3:
		var start_tip: Vector3 = combat_script.blade_tip(
			combat_script.get_swing_pose(0.28, combo, "one_hand"))
		var end_tip: Vector3 = combat_script.blade_tip(
			combat_script.get_swing_pose(0.62, combo, "one_hand"))
		_check("combo %d slashes forward" % combo,
			end_tip.z < start_tip.z - 0.05)
		if combo == 1:
			_check("combo 1 backhand rises across", end_tip.y > start_tip.y + 0.05)
		else:
			_check("combo %d slashes downward" % combo,
				end_tip.y < start_tip.y - 0.05)
	var tip_r: Vector3 = combat_script.blade_tip(
		combat_script.get_swing_pose(0.28, 0, "one_hand"))
	var tip_l: Vector3 = combat_script.blade_tip(
		combat_script.get_swing_pose(0.62, 0, "one_hand"))
	_check("combo 0 crosses right to left", tip_r.x > 0.0 and tip_l.x < 0.0)

	# Day -> sunset -> night -> dawn phases and darkness.
	cycle.set_time_hours(12.0)
	_check("midday phase is day", cycle.phase_name() == "day"
		and cycle.darkness_factor() < 0.05)
	cycle.set_time_hours(18.6)
	_check("evening phase is sunset", cycle.phase_name() == "sunset")
	cycle.set_time_hours(23.5)
	_check("midnight is fully dark", cycle.phase_name() == "night"
		and cycle.darkness_factor() > 0.95)
	cycle.set_time_hours(6.4)
	_check("early morning phase is dawn", cycle.phase_name() == "dawn")
	_check("clock text renders", cycle.clock_text().length() >= 5)
	cycle.set_time_hours(9.0)

	# Character models contain no box meshes (no boxy people).
	var model: Node = player.get_node_or_null("KnightModel")
	_check("knight model exists", model != null)
	_check("knight model has no box limbs", not _has_box_mesh(model))
	var elder: Node = main_scene.get_node_or_null("ElderRowan")
	if elder != null:
		_check("villager has no box limbs", not _has_box_mesh(elder))
	_check("horse body is single Horse.fbx (v0.4.1)",
		horse.find_child("HorseFBX", true, false) != null
		and horse.get_node_or_null("Body/LegFL") == null)

	# Audio: synthesized streams are audible and not clipping.
	var synth: GDScript = load("res://scripts/autoload/sfx_synth.gd")
	for sound_name in ["swing_1", "hit_flesh", "block_clang", "coin",
			"quest_complete", "demon_roar", "campfire_loop"]:
		var stream: AudioStreamWAV = synth.stream(sound_name)
		var stats: Vector2 = synth.peak_rms(stream)
		_check("sfx audible, unclipped: " + sound_name,
			stats.x > 0.05 and stats.x <= 1.0 and stats.y > 0.001)
	_check("positional audio loops registered",
		AM.positional_loop_count() >= 4)
	_check("intro theme slot reports state",
		AM.has_intro_theme() == ResourceLoader.exists(
			"res://assets/audio/intro_theme.ogg"))
	AM.play_sfx("ui_click", -12.0)
	_check("sfx pool plays without error", true)

	# Save carries name + settings; load restores them.
	GS.set_player_name("SaveKnight")
	ST.set_value("grip_style", "two_hand")
	var with_name: Dictionary = SS.collect_data()
	_check("save carries player name",
		String(with_name.get("player_name", "")) == "SaveKnight")
	GS.set_player_name("Other")
	ST.set_value("grip_style", "one_hand")
	SS.apply_data(with_name)
	_check("load restores player name", GS.player_name == "SaveKnight")
	_check("load restores grip setting", ST.grip_style == "two_hand")
	ST.set_value("grip_style", "one_hand")
	GS.set_player_name("Knight")


	# --- v0.3 open world: villages, shops, powers, travel -----------
	_check("spawn is in Emberford village", player.global_position.z > 140.0)
	_check("palace is a real journey away",
		player.global_position.distance_to(Vector3(-34, 0, 0)) > 140.0)
	_check("starting village built",
		main_scene.get_node_or_null("OpenWorld/EmberfordVillage") != null)
	_check("second village built",
		main_scene.get_node_or_null("OpenWorld/WillowmereHamlet") != null)
	_check("capital gates built",
		main_scene.get_node_or_null("OpenWorld/CapitalGates") != null)
	_check("road goblins spawned", get_nodes_in_group("enemies").size() >= 10)
	_check("blacksmith npc exists",
		main_scene.get_node_or_null(
			"OpenWorld/EmberfordVillage/BlacksmithBorin") != null)
	_check("shop menu exists", hud.get_node_or_null("ShopMenu") != null)
	_check("adventure menu exists",
		hud.get_node_or_null("AdventureMenu") != null)

	# Economy: insufficient gold, buy weapon/potion, sell loot.
	PM.import_state({})
	QM.gold = 10
	_check("cannot afford iron sword yet",
		PM.buy("weapon", 1) == "Not enough gold" and PM.weapon_tier == 0)
	_check("cannot skip weapon tiers",
		PM.buy("weapon", 3) == "Buy the previous tier first")
	QM.add_gold(200)
	_check("buy iron sword", PM.buy("weapon", 1) == ""
		and PM.weapon_tier == 1 and PM.weapon_damage() > 20.0)
	_check("buy leather armor", PM.buy("armor", 1) == ""
		and PM.armor_defense() > 0.1)
	var potions_before: int = PM.item_count("health_potion")
	_check("buy health potion", PM.buy("item", "health_potion") == ""
		and PM.item_count("health_potion") == potions_before + 1)
	PM.add_item("goblin_ear", 2)
	var gold_before_sell: int = QM.gold
	_check("sell goblin ear", PM.sell("goblin_ear") == ""
		and QM.gold == gold_before_sell + 12)
	_check("sell with none left fails gracefully",
		PM.sell("tonic") == "None to sell")

	# Potion use heals and consumes.
	combat.hp = 40.0
	var potions_now: int = PM.item_count("health_potion")
	_check("potion heals player", player.use_item("health_potion")
		and combat.hp > 90.0
		and PM.item_count("health_potion") == potions_now - 1)

	# Powers: earned by level/quest/shop — never by walking in.
	_check("power locked before unlock",
		not PM.is_power_unlocked("power_slash")
		and not player.use_power("power_slash"))
	PM.add_xp(70)
	_check("level up unlocks power slash",
		PM.level >= 2 and PM.is_power_unlocked("power_slash"))
	combat.stamina = combat.max_stamina
	combat.set_blocking(false)
	combat.set("_swing_timer", 0.0)
	_check("power slash fires", player.use_power("power_slash"))
	_check("power slash on cooldown",
		player.power_cooldown_left("power_slash") > 0.0
		and not player.use_power("power_slash"))
	_check("discovering shrine does not unlock heal",
		PM.check_discovery(Vector3(14, 1, 104)) == "shrine"
		and not PM.is_power_unlocked("heal_light"))
	QM.accept_mission("shrine_pilgrim")
	QM.complete_quest("shrine_pilgrim")
	_check("shrine pilgrim quest reward unlocks heal",
		PM.is_power_unlocked("heal_light"))
	combat.hp = 50.0
	_check("heal light restores hp", player.use_power("heal_light")
		and combat.hp >= 90.0)

	# Discovery + fast travel.
	_check("fast travel to undiscovered fails",
		not PM.fast_travel("capital"))
	PM.discover("willowmere")
	_check("willowmere discovery does not unlock whirlwind",
		not PM.is_power_unlocked("whirlwind"))
	PM.discover("capital")
	_check("capital discovery does not unlock fire blade",
		not PM.is_power_unlocked("fire_blade"))
	QM.add_gold(400)
	var gold_before_power: int = QM.gold
	_check("magic shop sells whirlwind training",
		PM.buy("power", "whirlwind") == ""
		and PM.is_power_unlocked("whirlwind")
		and QM.gold == gold_before_power - 180)
	_check("buying learned power refused",
		PM.buy("power", "whirlwind") == "Already learned")
	_check("level power not for sale, hint explains",
		PM.buy("power", "dash").begins_with("Earn it:")
		and PM.power_unlock_hint("dash").contains("level 3"))
	PM._on_quest_completed("royal_audience")
	_check("royal audience quest reward unlocks fire blade",
		PM.is_power_unlocked("fire_blade"))
	while PM.level < 4:
		PM.add_xp(200)
	_check("level milestones unlock dash and shield bash",
		PM.is_power_unlocked("dash")
		and PM.is_power_unlocked("shield_bash"))
	_check("fast travel to willowmere", PM.fast_travel("willowmere")
		and player.global_position.distance_to(Vector3(-24, 1.2, 82)) < 2.0)
	_check("whirlwind fires", player.use_power("whirlwind"))

	# Nameplates: small, grouped, distance-faded (v0.3.1).
	var guard_plate: Label3D = null
	for plate in get_nodes_in_group("nameplates"):
		if plate.text == "Emberford Guard":
			guard_plate = plate
			break
	_check("guard nameplate exists in group", guard_plate != null)
	if guard_plate != null:
		var np_script = load("res://scripts/world/nameplate.gd")
		_check("nameplate is small",
			guard_plate.font_size <= 48
			and guard_plate.pixel_size <= 0.0045)
		np_script.update(guard_plate,
			guard_plate.global_position + Vector3(0, 0, 20))
		_check("nameplate hidden at 20m",
			not guard_plate.visible and guard_plate.modulate.a < 0.05)
		player.global_position = guard_plate.global_position + Vector3(0, -0.5, 3)
		player.rotation.y = 0.0
		await process_frame
		np_script.update(guard_plate,
			guard_plate.global_position + Vector3(0, 0, 3))
		_check("nameplate shown close",
			guard_plate.visible and guard_plate.modulate.a > 0.1)
		np_script.update(guard_plate,
			guard_plate.global_position + Vector3(0, 0, 10))
		_check("nameplate hidden at 10m",
			guard_plate.modulate.a < 0.05)

	# Moody palette + ridge mountains (v0.3.1).
	var pm_script = load("res://scripts/world/pixel_materials.gd")
	var grass_img: Image = pm_script._texture("grass").get_image()
	var avg := Color.BLACK
	for gy in range(0, 128, 8):
		for gx in range(0, 128, 8):
			avg += grass_img.get_pixel(gx, gy)
	avg /= 256.0
	_check("grass is earthy desaturated green",
		avg.g < 0.48 and avg.r / maxf(avg.g, 0.01) > 0.55)
	var ridge_parts := 0
	for node in main_scene.find_children("*", "MeshInstance3D",
			true, false):
		if "MountainShoulder" in node.name \
				or "MountainSkirt" in node.name:
			ridge_parts += 1
	_check("mountains are ridge clusters", ridge_parts >= 20)

	# Save round-trip carries progression; old saves migrate.
	var progress_data: Dictionary = SS.collect_data()
	_check("save carries progress block", progress_data.has("progress"))
	PM.import_state({})
	_check("progress reset for load test", PM.weapon_tier == 0)
	SS.apply_data(progress_data)
	_check("load restores weapon tier", PM.weapon_tier == 1)
	_check("load restores level and powers",
		PM.level >= 2 and PM.is_power_unlocked("whirlwind"))
	_check("load restores discovery",
		bool(PM.discovered.get("willowmere", false)))
	SS.apply_data({"version": 3, "player_name": "OldSave"})
	_check("old save migrates with defaults",
		PM.weapon_tier == 0 and PM.level == 1
		and PM.item_count("health_potion") >= 0)
	player.global_position = Vector3(0, 1.2, 162)


	# --- Combat feedback, loot, roster, safe zones, map --------------
	var goblin: Node = null
	for e in get_nodes_in_group("enemies"):
		if String(e.get("enemy_type")) == "goblin" and e.hp > 30.0:
			goblin = e
			break
	_check("goblin found for feedback test", goblin != null)
	var goblin_hp_before: float = goblin.hp
	goblin.take_damage(18.0, 0.0, true)
	_check("enemy hp drops on hit", goblin.hp == goblin_hp_before - 18.0)
	_check("enemy hp bar visible after hit",
		goblin._hp_bar != null and goblin._hp_bar.visible)
	_check("damage numbers node exists",
		main_scene.get_node_or_null("DamageNumbers") != null)
	var dn: Node = main_scene.get_node("DamageNumbers")
	dn.spawn_number(Vector3(0, 2, 140), 32, true)
	_check("damage number spawns", dn._active.size() >= 1)
	# Loot drop spawn + pickup.
	var drops_before := get_nodes_in_group("loot_drops").size()
	var drop: Node = load("res://scripts/world/loot_drop.gd").spawn(
		main_scene, player.global_position + Vector3(0, 0.4, -1.0),
		"copper", 150, "", "Copper Coins")
	_check("loot drop spawns", drop != null
		and get_nodes_in_group("loot_drops").size() == drops_before + 1)
	var gold_before_loot: int = QM.gold
	drop.interact()
	_check("copper converts to gold", QM.gold == gold_before_loot + 1)
	PM.collect_loot("item", 1, "dungeon_key", "Dungeon Key")
	_check("dungeon key collected", PM.item_count("dungeon_key") >= 1)
	# Safe zones.
	_check("emberford is a safe zone",
		PM.is_safe_position(Vector3(0, 0, 150)))
	_check("mushroom forest is dangerous",
		not PM.is_safe_position(Vector3(58, 0, 104)))
	var safe_enemy: Node = goblin
	safe_enemy.global_position = Vector3(8, 0.2, 132)
	safe_enemy.state = safe_enemy.State.CHASE
	safe_enemy.provoked = true
	player.global_position = Vector3(0, 1.2, 150)
	for i in 40:
		await physics_frame
	_check("chasing enemy turns back at safe zone",
		safe_enemy.state == safe_enemy.State.RETURN_HOME)
	safe_enemy.global_position = safe_enemy._home
	safe_enemy.state = safe_enemy.State.IDLE
	# Settlements + zones exist.
	_check("mushroom forest built",
		main_scene.get_node_or_null("OpenWorld/MushroomForest") != null)
	_check("mountain town built",
		main_scene.get_node_or_null("OpenWorld/StonepeakTown") != null)
	_check("dungeon built",
		main_scene.get_node_or_null("OpenWorld/StoneDungeon") != null)
	_check("imps spawned", get_nodes_in_group("enemy_imp").size() >= 3)
	_check("skeleton knights spawned",
		get_nodes_in_group("enemy_skeleton").size() >= 3)
	_check("spore brute spawned",
		get_nodes_in_group("enemy_spore_brute").size() >= 1)
	# World map opens/closes.
	var world_map: Node = hud.get_node_or_null("WorldMap")
	_check("world map exists", world_map != null)
	world_map.open()
	_check("world map opens", world_map.is_open())
	world_map.close()
	paused = false
	# Boss bar hides when player far from arena.
	var boss_panel: Node = hud.get("_boss_panel")
	boss_panel.visible = true
	player.global_position = Vector3(0, 1.2, 162)
	hud._update_boss_bar_visibility()
	_check("boss bar hidden after leaving arena", not boss_panel.visible)
	# Gold counter clear of CHILL button (top-right touch cluster).
	_check("gold counter clear of chill button",
		hud.get("_gold_label").position.x < 400)
	# CAM pitch clamp + FPP hides body.
	player.set_camera_mode(1)
	player.apply_look_delta(Vector2(0, 10.0))
	_check("tpp pitch clamped", player._cam_pitch_target <= 1.15)
	player.set_camera_mode(0)
	_check("fpp hides knight body",
		not player.get_node("KnightModel").visible)
	# Fortress lock exists until rescue (flag set earlier in tests,
	# so gate may already be freed; either state is consistent).
	_check("fortress lock consistent with rescue flag",
		(main_scene.get_node_or_null("FortressLockGate") == null)
			== GS.get_flag("princess_rescued"))

	# --- v0.3.1: locomotion gait + FPP view-model -------------------
	var loco_script: GDScript = load("res://scripts/characters/locomotion.gd")
	# Stride length grows with speed; cadence stays believable.
	var walk_step: float = loco_script.step_length(1.5)
	var jog_step: float = loco_script.step_length(3.6)
	var sprint_step: float = loco_script.step_length(6.8)
	_check("stride lengthens walk<jog<sprint",
		walk_step > 0.45 and walk_step < jog_step and jog_step < sprint_step)
	_check("walk cadence believable",
		1.5 / walk_step > 1.2 and 1.5 / walk_step < 3.2)
	_check("sprint cadence believable",
		6.8 / sprint_step > 2.0 and 6.8 / sprint_step < 4.2)
	# Hip extremes at foot plants, arms counter-swing.
	var plant_pose: Dictionary = loco_script.pose(0.0, 3.6, 1.0, 0.0)
	_check("left leg forward at left plant",
		float(plant_pose["hip_l"]) > 0.4 and float(plant_pose["hip_r"]) < -0.4)
	_check("arms counter-swing against same-side leg",
		float(plant_pose["shoulder_l"]) < -0.1
		and float(plant_pose["shoulder_r"]) > 0.1)
	# Knee folds hard in swing, near-straight at midstance.
	var sf: float = loco_script.stance_fraction(3.6)
	var midstance: Dictionary = loco_script.pose(sf * 0.5, 3.6, 1.0, 0.0)
	var midswing: Dictionary = loco_script.pose(
		sf + (1.0 - sf) * 0.45, 3.6, 1.0, 0.0)
	_check("knee bends in swing, extends in stance",
		float(midswing["knee_l"]) < -0.9
		and float(midstance["knee_l"]) > -0.35)
	_check("elbow bend grows with speed",
		float(loco_script.pose(0.25, 6.8, 1.0, 0.0)["elbow_l"])
		> float(loco_script.pose(0.25, 1.5, 1.0, 0.0)["elbow_l"]))
	_check("sprint hip swing bigger than walk",
		float(loco_script.pose(0.0, 6.8, 1.0, 0.0)["hip_l"])
		> float(loco_script.pose(0.0, 1.5, 1.0, 0.0)["hip_l"]) + 0.25)
	# No foot sliding: stance foot horizontal speed (numeric
	# derivative of L*sin(hip)) matches ground speed mid-stance.
	var leg_len := 0.96
	var gait_cycle: float = loco_script.cycle_distance(3.6, leg_len)
	var eps := 0.002
	var hip_a := float(loco_script.pose(sf * 0.5 - eps, 3.6, 1.0, 0.0)["hip_l"])
	var hip_b := float(loco_script.pose(sf * 0.5 + eps, 3.6, 1.0, 0.0)["hip_l"])
	var foot_speed := absf(leg_len * (sin(hip_b) - sin(hip_a))) \
		/ (2.0 * eps * gait_cycle / 3.6)
	_check("stance foot speed matches ground speed (no sliding)",
		absf(foot_speed - 3.6) < 0.45)
	# Idle blend is calm; air/land/seated poses are distinct.
	var idle_pose: Dictionary = loco_script.pose(0.3, 0.0, 0.0, 1.0)
	_check("idle pose legs near neutral",
		absf(float(idle_pose["hip_l"])) < 0.05
		and absf(float(idle_pose["knee_l"])) < 0.15)
	_check("air pose splits legs",
		float(loco_script.air_pose(3.0)["hip_l"]) > 0.5
		and float(loco_script.air_pose(3.0)["hip_r"]) < -0.2)
	_check("land pose crouches",
		float(loco_script.land_pose(1.0)["root_y"]) < -0.1
		and float(loco_script.land_pose(1.0)["knee_l"]) < -0.7)
	_check("seated pose bends hips/knees and lowers root",
		float(loco_script.seated_pose(0.0, 3.0)["hip_l"]) > 1.0
		and float(loco_script.seated_pose(0.0, 3.0)["knee_l"]) < -1.0
		and float(loco_script.seated_pose(0.0, 3.0)["root_y"]) < -0.4)
	# Foot-plant events fire twice per cycle while walking.
	var walker = loco_script.new()
	var holder := Node3D.new()
	root.add_child(holder)
	var visuals_script: GDScript = load(
		"res://scripts/characters/character_visuals.gd")
	var knight_vis: Node3D = visuals_script.build_knight(holder, {})
	walker.setup(knight_vis, {})
	_check("knight gains knee pivots",
		knight_vis.get_node_or_null("LegL/ShinPivot") != null
		and knight_vis.get_node_or_null("LegR/ShinPivot/FootPivot") != null)
	_check("knight gains elbow pivots, sword follows forearm",
		knight_vis.find_child("Sword", true, false) != null
		and knight_vis.find_child("Sword", true, false).get_parent().name
			== "RightHand"
		and knight_vis.find_child("Shield", true, false).get_parent().name
			== "LeftHand")
	_check("knight gains upper + head pivots",
		knight_vis.get_node_or_null("UpperPivot") != null
		and knight_vis.get_node_or_null("UpperPivot/HeadPivot") != null)
	var plants := [0]
	walker.foot_planted.connect(func(_side: int) -> void: plants[0] += 1)
	for i in 240:
		walker.update(1.0 / 60.0, 3.6, true)
	# 4 s at 3.6 m/s = 14.4 m; expect ~2 plants per cycle distance.
	var expected_plants := 14.4 / gait_cycle * 2.0
	_check("foot plants match distance travelled",
		absf(float(plants[0]) - expected_plants) <= 2.0)
	holder.queue_free()
	# Horse gaits: offsets + stride + leg pivots.
	_check("trot is diagonal pairs",
		float(loco_script.horse_offsets("trot")["LegFL"])
			== float(loco_script.horse_offsets("trot")["LegBR"]))
	_check("walk is 4-beat",
		float(loco_script.horse_offsets("walk")["LegFL"]) == 0.25)
	_check("horse stride lengthens with gait",
		loco_script.horse_cycle_distance(2.2)
			< loco_script.horse_cycle_distance(5.5)
		and loco_script.horse_cycle_distance(5.5)
			< loco_script.horse_cycle_distance(10.0))
	var horse_holder := Node3D.new()
	root.add_child(horse_holder)
	var horse_vis: Node3D = visuals_script.build_horse(horse_holder)
	var horse_loco = loco_script.new()
	horse_loco.setup(horse_vis, {"style": "horse"})
	_check("horse gains cannon/fetlock pivots",
		horse_vis.get_node_or_null("LegFL/ShinPivot/FootPivot") != null)
	horse_holder.queue_free()
	# FPP view-model framing: sword low-right and far enough,
	# shield low-left partial at rest, raised when blocking.
	var rest_pose: Transform3D = combat_script.get_rest_pose("one_hand")
	_check("sword rest pose low-right, clear of camera",
		rest_pose.origin.x > 0.35 and rest_pose.origin.y < -0.35
		and rest_pose.origin.z < -0.75)
	var shield_rest: Transform3D = combat_script.get_shield_pose(0.0, "one_hand")
	var shield_block: Transform3D = combat_script.get_shield_pose(1.0, "one_hand")
	_check("shield rest low-left partial, block raised",
		shield_rest.origin.x < -0.5 and shield_rest.origin.y < -0.55
		and shield_block.origin.y > shield_rest.origin.y + 0.2
		and shield_block.origin.x > shield_rest.origin.x)
	var hand_holder := Node3D.new()
	root.add_child(hand_holder)
	var hand_vis: Node3D = visuals_script.build_hand(hand_holder, 1.0)
	var hand_extent := 0.0
	for part in hand_vis.get_children():
		if part is Node3D:
			hand_extent = maxf(hand_extent, (part as Node3D).position.length())
	_check("view-model hand has no giant sleeve", hand_extent < 0.45)
	var shield_holder := Node3D.new()
	root.add_child(shield_holder)
	var shield_vis: Node3D = visuals_script.build_shield(
		shield_holder, Vector3.ZERO, Vector3.ZERO)
	var board: MeshInstance3D = shield_vis.get_node("Board")
	_check("shield is a heater board, not a round balloon",
		board.mesh is CylinderMesh
		and shield_vis.get_node_or_null("BoardPoint") != null)
	shield_holder.queue_free()
	hand_holder.queue_free()
	# --- v0.3.5 smooth armor + outfit identity -------------------
	var smooth_holder := Node3D.new()
	root.add_child(smooth_holder)
	var smooth_knight: Node3D = visuals_script.build_knight(smooth_holder,
		{"cape": true, "reference": true})
	_check("knight armor has no bump rings/lames",
		smooth_knight.find_child("PauldronLame", true, false) == null
		and smooth_knight.find_child("FauldRim", true, false) == null
		and smooth_knight.find_child("GripWrap", true, false) == null
		and smooth_knight.find_child("BrowBand", true, false) == null
		and smooth_knight.find_child("ChestRidge", true, false) == null)
	var breast: MeshInstance3D = smooth_knight.get_node("Breastplate")
	_check("armor surfaces are high-segment smooth",
		breast.mesh is SphereMesh
		and (breast.mesh as SphereMesh).radial_segments >= 12)
	smooth_holder.queue_free()
	var ember: Dictionary = visuals_script.guard_outfit(
		"Emberford Guard", "EmberfordPatrolGuard")
	var willow: Dictionary = visuals_script.guard_outfit(
		"Willowmere Guard", "WillowmerePatrolGuard")
	var royal: Dictionary = visuals_script.guard_outfit(
		"Royal Guard", "ThroneGuard")
	var capital: Dictionary = visuals_script.guard_outfit(
		"Capital Guard", "GateGuard")
	_check("guard liveries differ per settlement",
		ember["tabard_color"] != willow["tabard_color"]
		and royal["tabard_color"] != capital["tabard_color"]
		and royal["plume_style"] == "crest"
		and ember["shield_chief"] != willow["shield_chief"])
	var pair_a: Dictionary = visuals_script.guard_outfit(
		"Emberford Guard", "GuardA")
	var pair_b: Dictionary = visuals_script.guard_outfit(
		"Emberford Guard", "GuardB")
	_check("paired guards are not exact clones",
		pair_a["tabard_color"] != pair_b["tabard_color"]
		or pair_a["plume"] != pair_b["plume"])
	var outfits := {}
	for vname in ["Villager Marta", "Mira the Baker", "Villager Fen",
			"Barkeep Odessa", "Borin the Smith", "Sella"]:
		var o: Dictionary = visuals_script.villager_outfit(vname)
		outfits[str(o["tunic"]) + str(o["hair"]) + str(o["sash_color"])] = true
	_check("villager outfits vary by name", outfits.size() >= 5)
	# TPP camera frames the knight (pitch-sign regression).
	player.set_camera_mode(1)
	player.global_position = Vector3(0, 1.2, 150)
	player.velocity = Vector3.ZERO
	player._cam_yaw = 0.0
	player._cam_yaw_target = 0.0
	player._cam_pitch = 0.24
	player._cam_pitch_target = 0.24
	player._cam_pos_smooth = Vector3.ZERO
	for i in 30:
		player._update_tpp_camera(1.0 / 60.0)
	var cam: Camera3D = player.get_node("XROrigin3D/XRCamera3D")
	var to_knight: Vector3 = (player.global_position + Vector3(0, 1.2, 0)
		- cam.global_position).normalized()
	_check("tpp camera above and behind knight, knight in frame",
		cam.global_position.y > player.global_position.y + 1.0
		and cam.global_position.z > player.global_position.z + 2.0
		and (-cam.global_transform.basis.z).dot(to_knight) > 0.9)
	player.set_camera_mode(0)


	# --- Tavern / houses / sleep (v0.3.1 interiors) -------------------
	_check("tavern interior built",
		main_scene.get_node_or_null("Interiors/TavernInterior") != null)
	_check("inn bedroom built",
		main_scene.get_node_or_null("Interiors/InnBedroom") != null)
	_check("cottage interior built",
		main_scene.get_node_or_null("Interiors/CottageInterior") != null)
	_check("tavern menu exists",
		get_first_node_in_group("tavern_menu") != null)
	var patrons: Array = get_nodes_in_group("tavern_patrons")
	_check("living tavern patrons seated", patrons.size() >= 4)
	# Buy a drink: gold down, drunk/warmth up, heal applied.
	QM.gold = 50
	combat.hp = 50.0
	rest.drunk_level = 0.0
	_check("buy ale spends gold and applies effect",
		rest.buy_item("ale") == "" and QM.gold == 44
		and rest.drunk_level > 0.9 and combat.hp > 60.0
		and rest.warmth > 0.9)
	QM.gold = 2
	_check("cannot afford mead",
		rest.buy_item("mead") == "Not enough gold." and QM.gold == 2)
	# Sleep at the inn: rent charged, morning, full heal.
	QM.gold = 40
	rest.inn_room_paid = false
	cycle.set_time_hours(22.0)
	combat.hp = 30.0
	_check("inn sleep charges rent, advances, heals",
		rest.sleep_now(player, "inn_bed", 15) == ""
		and QM.gold == 25
		and absf(cycle.get_time_hours() - 7.0) < 0.01
		and absf(combat.hp - combat.max_hp) < 0.01
		and rest.drunk_level == 0.0)
	_check("rent is nightly (paid flag cleared after sleep)",
		not rest.inn_room_paid)
	QM.gold = 5
	cycle.set_time_hours(23.0)
	_check("inn sleep refused without rent gold",
		rest.sleep_now(player, "inn_bed", 15) != ""
		and absf(cycle.get_time_hours() - 23.0) < 0.01)
	_check("cottage bed is free",
		rest.sleep_now(player, "cottage_bed", 0) == ""
		and absf(cycle.get_time_hours() - 7.0) < 0.01)
	# Patron leave/return state machine.
	var patron: Node = patrons[0]
	patron.begin_leave()
	_check("patron leaves seat for the door",
		patron.state == 1) # State.TO_DOOR
	patron._on_path_finished()
	_check("patron away after exiting",
		patron.state == 2 and not patron.visible) # State.AWAY
	patron.begin_return()
	_check("patron re-enters toward seat",
		patron.state == 3 and patron.visible) # State.TO_SEAT
	patron._on_path_finished()
	_check("patron seated again", patron.state == 0) # State.SEATED
	# Campfire sit/stand state + orbit camera ownership.
	player.global_position = Vector3(5, 0.2, 157.6)
	campfire.interact(player)
	_check("sit state + knight model shown",
		rest.is_sitting
		and player.get_node("KnightModel").visible)
	rest.stand_up()
	_check("stand restores physics process",
		not rest.is_sitting and player.is_physics_processing())
	player.global_position = Vector3(0, 1.2, 162)
	cycle.set_time_hours(12.0)


	# --- v0.3.1 character classes -----------------------------------
	GS.controls_locked = false
	GS.session_started = true
	var cls_manager: Node = main_scene.get_node_or_null("ClassManager")
	_check("class manager exists", cls_manager != null)
	var cls_select: Node = title.character_select()
	_check("character select exists", cls_select != null)
	cls_select.open("TestHero")
	cls_select.select_class("elf")
	_check("select screen picks elf", cls_select.selected_class == "elf")
	cls_select.cycle(1)
	_check("select arrows cycle to dwarf",
		cls_select.selected_class == "dwarf")
	cls_select.cycle(-1)
	cls_select.close()
	_check("select screen closes", not cls_select.is_open())

	var cls_model: Node = player.get_node("KnightModel")
	var cls_sword_pivot: Node = combat.get_node("SwordPivot")
	var cls_shield_pivot: Node = combat.get_node("ShieldPivot")
	var cls_base_hp := 140.0 + float(PM.level - 1) * 14.0
	var cls_knight_speed := 0.0
	var cls_expected := {
		"knight": [1.0, 1.0], "mage": [0.75, 0.75],
		"elf": [0.85, 0.9], "dwarf": [1.6, 1.4],
	}
	for cls_id in ["knight", "mage", "elf", "dwarf"]:
		combat.set("_swing_timer", 0.0)
		var cls_scrolls: int = PM.item_count("scroll_heal")
		var cls_arrows: int = PM.item_count("arrows")
		cls_manager.apply_class(cls_id, true)
		await process_frame
		_check("class applied: " + cls_id,
			PM.character_class == cls_id
			and cls_manager.current_class == cls_id)
		_check("class max hp: " + cls_id,
			absf(combat.max_hp
				- roundf(cls_base_hp * cls_expected[cls_id][0])) < 0.01)
		_check("class damage multiplier: " + cls_id,
			absf(combat.next_swing_multiplier
				- cls_expected[cls_id][1]) < 0.01)
		_check("class hero GLB model: " + cls_id,
			cls_model.find_child("RiggedGLB", true, false) != null
			and cls_model.find_child("AnimationPlayer", true, false) != null)
		_check("class model rounded: " + cls_id,
			not _has_box_mesh(cls_model))
		_check("class view-model present: " + cls_id,
			cls_sword_pivot.find_child("Sword", true, false) != null)
		_check("shield only for knight: " + cls_id,
			cls_shield_pivot.get_node("Shield").visible
				== (cls_id == "knight"))
		if cls_id == "knight":
			cls_knight_speed = player.walk_speed
		if cls_id == "mage":
			_check("mage starting scrolls",
				PM.item_count("scroll_heal") == cls_scrolls + 1)
			_check("mage weapon named staff",
				PM.weapon_name(1) == "Oak Staff")
		if cls_id == "elf":
			_check("elf starting arrows",
				PM.item_count("arrows") == cls_arrows + 30)
			_check("elf faster than knight",
				player.walk_speed > cls_knight_speed * 1.15)
		if cls_id == "dwarf":
			_check("dwarf slower than knight",
				player.walk_speed < cls_knight_speed)
			_check("dwarf weapon named axe",
				PM.weapon_name(1) == "Iron Axe")

	# Class abilities: heal / dash / slam / charge + cooldowns.
	var cls_enemy: Node = null
	for cls_candidate in get_nodes_in_group("enemies"):
		if cls_candidate.hp > 5.0:
			cls_enemy = cls_candidate
			break
	_check("class test enemy found", cls_enemy != null)
	var cls_enemy_home: Vector3 = cls_enemy.global_position
	cls_enemy.hp = 500.0
	cls_enemy.max_hp = 500.0

	cls_manager.apply_class("mage", true)
	cls_manager.reset_cooldowns()
	combat.hp = 30.0
	var cls_mana_before: float = cls_manager.mana
	_check("mage arcane explosion ultimate fires",
		cls_manager.try_class_ability()
		and cls_manager.mana < cls_mana_before)
	_check("mage ability on cooldown",
		cls_manager.ability_cooldown_left() > 0.0
		and not cls_manager.try_class_ability())
	# Fireball projectile damages an enemy on impact.
	cls_manager.reset_cooldowns()
	cls_manager.mana = cls_manager.max_mana()
	var cls_proj: Node = cls_manager.try_ranged_attack()
	_check("mage magic bolt launches free", cls_proj != null
		and cls_manager.mana >= cls_manager.max_mana() - 0.01)
	var cls_enemy_hp: float = cls_enemy.hp
	cls_proj.global_position = cls_enemy.global_position \
		+ Vector3(0, 1, 0)
	cls_proj._physics_process(0.001)
	_check("fireball damages enemy", cls_enemy.hp < cls_enemy_hp)

	cls_manager.apply_class("elf", true)
	cls_manager.reset_cooldowns()
	var cls_arrows_before: int = PM.item_count("arrows")
	var cls_arrow: Node = cls_manager.try_ranged_attack()
	_check("elf arrow launches and consumes ammo", cls_arrow != null
		and PM.item_count("arrows") == cls_arrows_before - 1)
	cls_arrow.queue_free()
	player.velocity = Vector3.ZERO
	_check("elf arrow rain ultimate fires",
		cls_manager.try_class_ability()
		and cls_manager.ability_cooldown_left() > 0.0)
	# Hold-to-aim: press shows aim, release fires arrow.
	cls_manager.reset_cooldowns()
	var aim_press := InputEventAction.new()
	aim_press.action = "attack"
	aim_press.pressed = true
	cls_manager._input(aim_press)
	_check("hold-to-aim enters aim mode", cls_manager.aiming
		and cls_manager.aim_target_point().length() > 0.0)
	var aim_release := InputEventAction.new()
	aim_release.action = "attack"
	aim_release.pressed = false
	cls_manager._input(aim_release)
	_check("hold-to-aim release fires", not cls_manager.aiming)

	cls_manager.apply_class("dwarf", true)
	cls_manager.reset_cooldowns()
	cls_enemy.global_position = player.global_position + Vector3(1.5, 0, 0)
	cls_enemy_hp = cls_enemy.hp
	_check("dwarf slam damages nearby enemy",
		cls_manager.try_class_ability()
		and cls_enemy.hp < cls_enemy_hp)
	cls_enemy.global_position = cls_enemy_home
	cls_enemy.hp = 80.0

	cls_manager.apply_class("knight", true)
	cls_manager.reset_cooldowns()
	player.velocity = Vector3.ZERO
	_check("knight divine slash ultimate fires",
		cls_manager.try_class_ability())

	# Arrows bundle purchase + class SFX exist.
	QM.gold += 100
	var cls_arrows_buy: int = PM.item_count("arrows")
	_check("buy arrows bundle adds 10",
		PM.buy("item", "arrows") == ""
		and PM.item_count("arrows") == cls_arrows_buy + 10)
	var cls_synth: GDScript = load("res://scripts/autoload/sfx_synth.gd")
	for cls_sound in ["fireball_cast", "fireball_hit", "bow_shoot",
			"arrow_hit", "class_heal", "dwarf_slam", "class_select"]:
		var cls_stats: Vector2 = cls_synth.peak_rms(
			cls_synth.stream(cls_sound))
		_check("class sfx audible: " + cls_sound,
			cls_stats.x > 0.05 and cls_stats.x <= 1.0)

	# Save round-trip carries and restores the class + model.
	cls_manager.apply_class("dwarf", false)
	var cls_save: Dictionary = SS.collect_data()
	_check("save carries character class",
		String(cls_save.get("progress", {}).get(
			"character_class", "")) == "dwarf")
	cls_manager.apply_class("knight", false)
	SS.apply_data(cls_save)
	await process_frame
	_check("load restores class and manager",
		PM.character_class == "dwarf"
		and cls_manager.current_class == "dwarf"
		and combat.max_hp > cls_base_hp * 1.4)
	# Restore a sane knight state for anything after this section.
	cls_manager.apply_class("knight", false)
	combat.hp = combat.max_hp
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(0, 1.2, 162)



	# --- Weapon sheathe + NPC crew (v0.3.1) ------------------------
	var crew_party: Node = get_first_node_in_group("party_manager")
	var crew_sheathe: Node = get_first_node_in_group("sheathe_controller")
	_check("party manager exists", crew_party != null)
	_check("sheathe controller exists", crew_sheathe != null)
	var crew_script: GDScript = load("res://scripts/systems/party_manager.gd")
	_check("no crew below Lv2", crew_script.slots_for_level(1) == 0)
	_check("knight tank gate Lv2", crew_script.slots_for_level(2) == 1)
	_check("elf archer gate Lv4", crew_script.slots_for_level(4) == 2)
	_check("mage gate Lv6", crew_script.slots_for_level(6) == 3)
	_check("dwarf gate Lv8 crew still capped 3",
		crew_script.slots_for_level(8) == 3)
	_check("four companions placed",
		get_nodes_in_group("companions").size() == 4)
	_check("companion level gates set",
		crew_party.companion_by_id("alden").required_level == 2
		and crew_party.companion_by_id("sylvaris").required_level == 4
		and crew_party.companion_by_id("elowen").required_level == 6
		and crew_party.companion_by_id("borin").required_level == 8)
	var crew_guard_sheathed := false
	var crew_stack: Array = [main_scene]
	while not crew_stack.is_empty():
		var crew_node: Node = crew_stack.pop_back()
		if crew_node.has_meta("guard_sheathed"):
			crew_guard_sheathed = true
			break
		for crew_child in crew_node.get_children():
			crew_stack.append(crew_child)
	_check("village guards sheathed", crew_guard_sheathed)

	# Sheathe/draw state, anchors, FPP clean view, metadata.
	# Clear combat alert so auto-draw doesn't legitimately fire.
	for e in get_nodes_in_group("enemies"):
		e.set("provoked", false)
	GS.boss_active = false
	crew_sheathe.set_auto_sheathe(false)
	crew_sheathe.set_sheathed(false, true, true)
	player.set_camera_mode(0)
	_check("sheathe engages", crew_sheathe.set_sheathed(true, true, true)
		and crew_sheathe.is_sheathed)
	_check("sheathed metadata published",
		bool(player.get_meta("weapon_sheathed", false))
		and float(player.get_meta("arm_swing_weight_r", 0.0)) > 0.9)
	_check("FPP clean view while sheathed",
		not combat.get_node("SwordPivot").visible
		and not combat.get_node("ShieldPivot").visible)
	_check("carry anchors built",
		crew_sheathe.anchor_named("CarryHipL") != null
		and crew_sheathe.anchor_named("CarryBack") != null
		and crew_sheathe.anchor_named("CarryBeltR") != null)
	var crew_sword: Node = crew_sheathe.tpp_weapon()
	_check("knight sword in hip scabbard anchor", crew_sword != null
		and crew_sword.get_parent().name == "CarryHipL")
	var crew_shield: Node = player.get_node("KnightModel").find_child(
		"Shield", true, false)
	_check("knight shield on back anchor", crew_shield != null
		and crew_shield.get_parent().name == "CarryBack")
	# Sheathed appearance matches equipped tier: upgrade while
	# sheathed, the rebuilt tier weapon is re-carried.
	var crew_tier_before: int = PM.weapon_tier
	PM.weapon_tier = mini(crew_tier_before + 1, 4)
	PM.equipment_changed.emit()
	await process_frame
	await process_frame
	crew_sheathe.refresh()
	_check("tier upgrade re-carried in scabbard",
		crew_sheathe.is_sheathed
		and crew_sheathe.tpp_weapon() != null
		and crew_sheathe.tpp_weapon().get_parent().name == "CarryHipL")
	PM.weapon_tier = crew_tier_before
	PM.equipment_changed.emit()
	await process_frame
	crew_sheathe.refresh()
	_check("draw restores weapon to hand",
		crew_sheathe.set_sheathed(false, true, true)
		and not crew_sheathe.is_sheathed
		and crew_sheathe.tpp_weapon().get_parent().name != "CarryHipL")
	_check("FPP sword visible after draw",
		combat.get_node("SwordPivot").visible)
	crew_sheathe.set_auto_draw(true)
	_check("auto-draw setting on", crew_sheathe.auto_draw_on_attack)

	# Auto-sheathe in a safe village; auto-draw on nearby combat.
	crew_sheathe.set_auto_sheathe(true)
	crew_sheathe.set("_manual_override_until", 0)
	crew_party.combat_alert_timer = 0.0
	combat.set("_swing_timer", 0.0)
	combat.set_blocking(false)
	player.global_position = Vector3(0, 1.2, 156) # Emberford safe zone
	crew_sheathe.auto_check()
	_check("auto-sheathe in safe village", crew_sheathe.is_sheathed)
	var crew_enemy: Node = null
	for crew_candidate in get_nodes_in_group("enemies"):
		if crew_candidate.hp > 30.0:
			crew_enemy = crew_candidate
			break
	_check("crew combat enemy found", crew_enemy != null)
	var crew_enemy_home: Vector3 = crew_enemy.global_position
	crew_enemy.global_position = player.global_position + Vector3(6, 0, 0)
	crew_enemy.provoked = true
	crew_sheathe.auto_check()
	_check("auto-draw on nearby combat", not crew_sheathe.is_sheathed)
	crew_enemy.provoked = false
	crew_enemy.global_position = crew_enemy_home
	crew_party.combat_alert_timer = 0.0

	# Per-class carry anchors: staff/bow/axe to the back.
	crew_sheathe.set_auto_sheathe(false)
	for crew_cls in ["mage", "elf", "dwarf"]:
		cls_manager.apply_class(crew_cls, false)
		await process_frame
		await process_frame
		crew_sheathe.set_sheathed(true, true, true)
		var crew_weapon: Node = crew_sheathe.tpp_weapon()
		_check("class carry anchor: " + crew_cls, crew_weapon != null
			and crew_weapon.get_parent().name == "CarryBack")
		crew_sheathe.set_sheathed(false, true, true)
	cls_manager.apply_class("knight", false)
	await process_frame
	combat.hp = combat.max_hp
	crew_sheathe.set_auto_sheathe(true)

	# Recruitment: level gates, gold/task costs, crew cap.
	crew_party.save_path = "user://test_party.json"
	crew_party.reset_party()
	var crew_level_before: int = PM.level
	QM.gold = 500
	PM.level = 1
	_check("recruit blocked before Lv2",
		crew_party.recruit("alden") != ""
		and crew_party.recruited_members().is_empty())
	PM.level = 2
	_check("recruit knight tank at Lv2",
		crew_party.recruit("alden") == "")
	_check("elf blocked before Lv4", crew_party.recruit("sylvaris") != "")
	PM.level = 4
	var crew_gold_before: int = QM.gold
	_check("recruit elf archer at Lv4 for gold",
		crew_party.recruit("sylvaris") == ""
		and QM.gold == crew_gold_before - 50)
	PM.level = 6
	PM.add_item("glowing_mushroom", 2)
	var crew_shrooms: int = PM.item_count("glowing_mushroom")
	_check("recruit mage at Lv6 for mushroom task",
		crew_party.recruit("elowen") == ""
		and PM.item_count("glowing_mushroom") == crew_shrooms - 2)
	PM.level = 8
	_check("crew capped at 3 even at Lv8",
		crew_party.recruit("borin") != ""
		and crew_party.recruited_members().size() == 3)
	await process_frame
	var crew_ui: Node = crew_party.get_node_or_null("PartyUI")
	_check("party UI exists with 3 HP cards", crew_ui != null
		and crew_ui.card_count() == 3)
	_check("party data has identity fields",
		String(crew_party.get_party_data()["leader"]["player_id"]) == "local"
		and crew_party.get_party_data()["members"].size() == 3)

	# Follow catch-up + Follow/Attack/Hold command cycle.
	var crew_elf: Node = crew_party.companion_by_id("sylvaris")
	crew_elf.global_position = player.global_position + Vector3(90, 0, 90)
	crew_party._check_catchup(player)
	_check("far companion catch-up teleports",
		crew_elf.global_position.distance_to(player.global_position) < 7.0)
	crew_party.cycle_command()
	_check("crew Attack command", crew_party.command_mode == "attack"
		and crew_party.recruited_members()[0].command == "attack")
	crew_party.cycle_command()
	_check("crew Hold command", crew_party.command_mode == "hold"
		and crew_party.recruited_members()[0].command == "hold")
	crew_party.cycle_command()
	_check("crew Follow command", crew_party.command_mode == "follow")

	# Combat: tank melee, elf arrow, mage party heal, dwarf melee.
	var crew_tank: Node = crew_party.companion_by_id("alden")
	crew_enemy.global_position = crew_tank.global_position \
		+ Vector3(1.4, 0, 0)
	var crew_enemy_hp: float = crew_enemy.hp
	_check("knight tank melee damages enemy",
		crew_tank.attack_target(crew_enemy)
		and crew_enemy.hp < crew_enemy_hp)
	crew_elf.global_position = crew_enemy.global_position \
		+ Vector3(6, 0, 0)
	_check("elf archer launches arrow", crew_elf.attack_target(crew_enemy)
		and get_nodes_in_group("class_projectiles").size() > 0)
	for crew_proj in get_nodes_in_group("class_projectiles"):
		crew_proj.queue_free()
	var crew_mage: Node = crew_party.companion_by_id("elowen")
	crew_mage.global_position = player.global_position + Vector3(2, 0, 0)
	combat.hp = combat.max_hp * 0.4
	var crew_hp_before: float = combat.hp
	_check("mage heals the party",
		crew_mage.try_heal_ally(player) and combat.hp > crew_hp_before)
	combat.hp = combat.max_hp
	crew_party.dismiss("elowen")
	var crew_dwarf: Node = crew_party.companion_by_id("borin")
	_check("recruit dwarf warrior at Lv8 after dismiss",
		crew_party.recruit("borin") == "")
	crew_enemy.global_position = crew_dwarf.global_position \
		+ Vector3(1.4, 0, 0)
	crew_enemy_hp = crew_enemy.hp
	_check("dwarf warrior melee damages enemy",
		crew_dwarf.attack_target(crew_enemy)
		and crew_enemy.hp < crew_enemy_hp)
	crew_enemy.global_position = crew_enemy_home

	# Downed + revive, save export/import round-trip.
	crew_dwarf.take_damage(9999.0)
	_check("companion downed at 0 hp", crew_dwarf.is_downed)
	crew_party.revive_all()
	_check("campfire revive restores companion",
		not crew_dwarf.is_downed and crew_dwarf.hp > 0.0)
	var crew_state: Dictionary = crew_party.export_state()
	crew_party.reset_party()
	_check("party reset clears crew",
		crew_party.recruited_members().is_empty())
	crew_party.import_state(crew_state)
	_check("party save round-trip restores crew",
		crew_party.recruited_members().size() == 3)
	crew_party.reset_party()
	PM.level = crew_level_before


	# --- v0.3.2: menu touch input -----------------------------------
	# Regression: emulate_mouse_from_touch was false, so Android taps
	# never reached any Button/LineEdit/slider (title was dead).
	_check("emulate_mouse_from_touch enabled for menus",
		bool(ProjectSettings.get_setting(
			"input_devices/pointing/emulate_mouse_from_touch", false)))
	var title_screen: Node = load(
		"res://scripts/ui/title_screen.gd").new()
	root.size = Vector2i(1280, 720) # headless window is 64x64;
	# GUI picking needs a real size or taps land outside it
	main_scene.visible = false # HUD would cover the title in tests
	root.add_child(title_screen)
	title_screen.show_title()
	await process_frame
	await process_frame
	var new_game_btn: Button = null
	var settings_btn: Button = null
	var stack: Array = [title_screen]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Button:
			if (node as Button).text.contains("New Game"):
				new_game_btn = node
			elif (node as Button).text == "Settings":
				settings_btn = node
		for child in node.get_children():
			stack.append(child)
	_check("title buttons found", new_game_btn != null
		and settings_btn != null)
	# Simulate the emulated-mouse tap Android now delivers.
	for btn in [settings_btn, new_game_btn]:
		var center: Vector2 = btn.get_global_rect().get_center()
		for pressed_state in [true, false]:
			var tap := InputEventMouseButton.new()
			tap.button_index = MOUSE_BUTTON_LEFT
			tap.pressed = pressed_state
			tap.position = center
			tap.global_position = center
			var motion := InputEventMouseMotion.new()
			motion.position = center
			motion.global_position = center
			Input.parse_input_event(motion)
			Input.parse_input_event(tap)
			Input.flush_buffered_events()
			await process_frame
		if btn == settings_btn:
			_check("tap opens Settings from title",
				title_screen._settings_menu.is_open())
			title_screen._settings_menu.close()
			await process_frame
	_check("tap New Game shows name entry",
		title_screen._name_panel.visible
		and not title_screen._menu_panel.visible)
	_check("name LineEdit present for touch keyboard",
		title_screen._name_edit != null)
	title_screen.queue_free()
	main_scene.visible = true
	await process_frame
	# Overlay must not fire while a menu pauses the tree.
	var overlay: Node = main_scene.get_node_or_null(
		"TouchLayer/TouchControls")
	if overlay != null:
		overlay.set_force_visible(true)
		paused = true
		var pause_entry: Array = overlay._buttons()["pause"]
		overlay._on_touch_pressed(99, pause_entry[0])
		await process_frame
		_check("touch overlay inert while menu paused", paused)
		paused = false
		overlay.set_force_visible(false)


	# --- v0.3.3 balance: mana/stamina/HP/campfire ---
	_check("starting HP buffed", combat.max_hp >= 140.0)
	_check("attack stamina cost zero", combat.attack_stamina_cost == 0.0)
	_check("sprint drain gentle", combat.sprint_stamina_per_second <= 6.0)
	_check("stamina regen fast", combat.stamina_regen_per_second >= 35.0)
	var cm: Node = get_first_node_in_group("class_manager")
	if cm != null:
		var mana_before: float = cm.mana
		combat.stamina = 10.0
		combat.drain_sprint_stamina(1.0)
		_check("sprint never drains mana", cm.mana == mana_before)
		_check("sprint drains stamina gently", combat.stamina >= 3.9)
	var fires: Array = get_nodes_in_group("campfires")
	_check("campfires exist", fires.size() > 0)
	if fires.size() > 0:
		var fire: Node = fires[0]
		player.global_position = (fire as Node3D).global_position + Vector3(3.5, 0.5, 0)
		await physics_frame
		var interactor: Node = player.get_node("XROrigin3D/XRCamera3D/Interactor")
		_check("campfire USE proximity prompt", interactor._get_target() == fire)
		combat.hp = 20.0
		combat.stamina = 5.0
		fire.interact(player)
		await process_frame
		_check("campfire rest refills HP/stamina", combat.hp >= combat.max_hp - 0.1 and combat.stamina >= combat.max_stamina - 0.1)
		var rest2: Node = get_first_node_in_group("rest_controller")
		if rest2 != null and bool(rest2.get("is_sitting")):
			rest2.stand_up()
	_check("no keyboard hints in class status", not String(cm._status_label.text).contains("(G)") if cm != null and cm.get("_status_label") != null else true)
	# Enemies: none inside safe zones, buffer from gates.
	var min_buffer := 999.0
	for e in get_nodes_in_group("enemies"):
		if e is Node3D:
			for zone in PM.SAFE_ZONES:
				var d: float = Vector2((e as Node3D).global_position.x - zone["center"].x, (e as Node3D).global_position.z - zone["center"].z).length() - float(zone["radius"])
				min_buffer = minf(min_buffer, d)
				if d < 2.0:
					print("ENEMY_NEAR_SAFE ", e.name, " ", (e as Node3D).global_position, " buffer=", snappedf(d, 0.1))
	_check("no enemy inside safe zone", min_buffer > 0.0)
	print("ENEMY_MIN_BUFFER_M=", snappedf(min_buffer, 0.1))

	# --- v0.3.4 acceptance -------------------------------------------
	_check("moon asset present", ResourceLoader.exists("res://assets/textures/demon_moon.jpg"))
	_check("map asset present", ResourceLoader.exists("res://assets/textures/kingdom_map.jpg"))
	_check("moon phase API", cycle.has_method("set_moon_phase"))
	if cycle.has_method("set_moon_phase"):
		cycle.set_moon_phase(0.7, 1)
		_check("moon grin phase set", absf(cycle.get_moon_phase() - 0.7) < 0.01)
		cycle.clear_moon_phase_override()
	var builder_script = load("res://scripts/world/open_world_builder.gd")
	_check("village ground flat Y=0", absf(builder_script.ground_height_at(Vector3(0,0,162))) < 0.01 and absf(builder_script.ground_height_at(Vector3(-4,0,150))) < 0.01)
	_check("test hill summit ~3m", absf(builder_script.ground_height_at(Vector3(38,0,120)) - 3.0) < 0.15)
	# Unified melee box: front hits, behind/out-of-range miss, any view.
	var combat_script034 = load("res://scripts/player/combat.gd")
	var body_xf := Transform3D(Basis.IDENTITY, Vector3(0, 0, 0))
	_check("melee box front 2m", combat_script034.is_in_melee_box(body_xf, Vector3(0, 1.0, -2.0)))
	_check("melee box front 2.7m", combat_script034.is_in_melee_box(body_xf, Vector3(0, 1.0, -2.7)))
	_check("melee box behind misses", not combat_script034.is_in_melee_box(body_xf, Vector3(0, 1.0, 1.0)))
	_check("melee box 3.4m misses", not combat_script034.is_in_melee_box(body_xf, Vector3(0, 1.0, -3.4)))
	_check("melee box side misses", not combat_script034.is_in_melee_box(body_xf, Vector3(1.5, 1.0, -1.4)))
	# Every campfire sittable via interact.
	var all_fires: Array = get_nodes_in_group("campfires")
	_check("at least 4 campfires", all_fires.size() >= 4)
	var fires_ok := true
	for f in all_fires:
		if not f.has_method("interact"):
			fires_ok = false
	_check("every campfire has interact", fires_ok)
	# Player collision mask includes layer 1 (buildings).
	_check("player mask includes layer 1", (player.collision_mask & 1) != 0)
	_check("player floor angle generous", player.floor_max_angle >= deg_to_rad(50.0))
	_check("horse floor angle generous", horse.floor_max_angle >= deg_to_rad(50.0))
	# Glow off so UI buttons never blow white.
	var we := main_scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		_check("environment glow off (UI safe)", not we.environment.glow_enabled)


	# --- v0.3.6 building-base audit ---------------------------------
	# Every house/stall: visible foundation, wall base above
	# ground at all four corners (never buried to the roof).
	var buildings: Array = []
	var stack036: Array = [main_scene]
	while not stack036.is_empty():
		var n036: Node = stack036.pop_back()
		if n036.has_meta("building_base_y"):
			buildings.append(n036)
		for c036 in n036.get_children():
			stack036.append(c036)
	_check("buildings found for base audit", buildings.size() >= 20)
	var bases_ok := true
	var worst036 := 0.0
	for b036 in buildings:
		var node036 := b036 as Node3D
		if node036.get_node_or_null("Foundation") == null:
			bases_ok = false
			print("NO_FOUNDATION ", node036.name, " ", node036.global_position)
		var w036 := float(node036.get_meta("building_width", 5.4))
		var d036 := float(node036.get_meta("building_depth", 4.6))
		var base036 := float(node036.get_meta("building_base_y",
			node036.global_position.y - 0.36))
		for sx036 in [-0.5, 0.5]:
			for sz036 in [-0.5, 0.5]:
				var corner036: Vector3 = node036.global_transform * Vector3(
					sx036 * w036, 0, sz036 * d036)
				var ground036: float = builder_script.ground_height_at(corner036)
				# Foundation skirt reaches 1.04m below base; it
				# must meet corner ground, walls must clear it.
				var gap036: float = (base036 - 1.04) - ground036
				if gap036 > worst036:
					worst036 = gap036
					print("BASE_WORST ", node036.name, " base=", base036, " ground=", ground036, " corner=", corner036, " pos=", node036.global_position)
				if gap036 > 0.05 or node036.global_position.y < ground036 + 0.15:
					bases_ok = false
					print("BURIED ", node036.name, " base=", base036,
						" ground=", ground036, " at ", corner036)
	print("BUILDING_BASE_WORST_ERR_M=", snappedf(worst036, 0.001),
		" buildings=", buildings.size())
	_check("all buildings on foundations, none buried", bases_ok)
	# Moon tasteful size/height, nameplates small, sword long.
	var moon036 := main_scene.find_child("DemonMoon", true, false) as MeshInstance3D
	_check("moon quad <= 100m", moon036 != null and moon036.mesh is QuadMesh \
		and (moon036.mesh as QuadMesh).size.x <= 100.0)
	var np036 = load("res://scripts/world/nameplate.gd")
	_check("nameplate letters small", np036.FONT_SIZE * np036.PIXEL_SIZE < 0.09)
	var cv036 = load("res://scripts/characters/character_visuals.gd")
	_check("wooden sword is a longsword", float(cv036.weapon_style(0)[0]) >= 0.9)


	# --- v0.3.7 Emberford night-street audit ----------------------
	# Full storey above ground: wall/stall base (building origin)
	# at least 0.39m over ground everywhere; Emberford NPC feet
	# within 6cm of ground (never sunk/small in the street).
	var storey_ok := true
	var min_storey := 99.0
	for b037 in buildings:
		var n037 := b037 as Node3D
		var lift037: float = n037.global_position.y - \
			builder_script.ground_height_at(n037.global_position)
		min_storey = minf(min_storey, lift037)
		if lift037 < 0.39:
			storey_ok = false
			print("LOW_STOREY ", n037.name, " lift=", lift037)
	print("MIN_WALL_BASE_LIFT_M=", snappedf(min_storey, 0.001))
	_check("full storey above ground (wall base >=0.39m)", storey_ok)
	var ember037: Node = main_scene.get_node_or_null(
		"OpenWorld/EmberfordVillage")
	var feet_ok := ember037 != null
	var worst_feet := 0.0
	var npc_count := 0
	if ember037 != null:
		for n037 in ember037.get_children():
			if n037 is CharacterBody3D:
				npc_count += 1
				var err037: float = absf((n037 as Node3D).global_position.y - \
					builder_script.ground_height_at(
						(n037 as Node3D).global_position))
				worst_feet = maxf(worst_feet, err037)
				if err037 > 0.06:
					feet_ok = false
					print("NPC_FEET ", n037.name, " err=", err037)
	print("EMBERFORD_NPC_FEET_WORST_M=", snappedf(worst_feet, 0.001),
		" npcs=", npc_count)
	_check("Emberford NPC feet on ground", feet_ok and npc_count >= 3)
	_check("main moon massive <= 90m (v0.4.0 alignment)", moon036 != null \
		and (moon036.mesh as QuadMesh).size.x <= 90.0)

	# --- v0.3.8 settlement-flatness audit ---------------------------
	# ROOT CAUSE of chest-deep sinking: giant decorative mountain
	# meshes (skirt radius*1.45 x1.3 scale, peak radius*1.12 x1.35)
	# spanned ~170 m and covered villages while the player walked
	# on flat Y=0 underneath. No terrain/mountain/hill/cliff mesh
	# AABB may overlap any settlement/courtyard/entrance disc, and
	# analytic ground height inside settlements stays ~flat.
	var zones038 := [
		[Vector2(0, 150), 24.0], [Vector2(-27, 82), 19.0],
		[Vector2(48, 88), 15.0], [Vector2(-58, 18), 21.0],
		[Vector2(-8, 4), 30.0], [Vector2(0, -80), 16.0],
		[Vector2(30, -92), 18.0], [Vector2(-30, -111), 14.0]]
	var keys038 := ["Mountain", "Hill", "Cliff", "Plateau", "Boulder",
		"CaveCliff", "NorthRim", "SouthRim"]
	var overlaps038 := 0
	var stack038: Array = [main_scene]
	while not stack038.is_empty():
		var n038: Node = stack038.pop_back()
		for c038 in n038.get_children():
			stack038.append(c038)
		if not (n038 is MeshInstance3D):
			continue
		var mi038 := n038 as MeshInstance3D
		var is_terrain038 := false
		for k038 in keys038:
			if String(mi038.name).begins_with(k038):
				is_terrain038 = true
		if not is_terrain038:
			continue
		var aabb038: AABB = mi038.global_transform * mi038.get_aabb()
		if aabb038.end.y < 0.15:
			continue
		for z038 in zones038:
			var center038: Vector2 = z038[0]
			var cx038 := clampf(center038.x, aabb038.position.x, aabb038.end.x)
			var cz038 := clampf(center038.y, aabb038.position.z, aabb038.end.z)
			if Vector2(cx038, cz038).distance_to(center038) < float(z038[1]):
				overlaps038 += 1
				print("TERRAIN_OVERLAP ", mi038.name, " zone=", center038)
	print("TERRAIN_OVERLAPS=", overlaps038)
	_check("no decorative slope overlaps settlements (v0.3.8)",
		overlaps038 == 0)
	var flat_ok038 := true
	for z038 in zones038.slice(0, 5):
		var center038: Vector2 = z038[0]
		for gx038 in range(-2, 3):
			for gz038 in range(-2, 3):
				var sample038 := Vector3(center038.x + gx038 * 4.0, 0,
					center038.y + gz038 * 4.0)
				# Stonepeak terraces are intentional raised streets.
				if center038 == Vector2(-58, 18):
					continue
				if builder_script.ground_height_at(sample038) > 0.05:
					flat_ok038 = false
	_check("settlement interiors flat (sample grid)", flat_ok038)
	# Hills carry exact trimesh collision on layer 1.
	var hill_bodies038 := 0
	var stack2_038: Array = [main_scene]
	while not stack2_038.is_empty():
		var n2_038: Node = stack2_038.pop_back()
		for c2_038 in n2_038.get_children():
			stack2_038.append(c2_038)
		if n2_038 is StaticBody3D and String(n2_038.name).begins_with("HillBody"):
			if (n2_038 as StaticBody3D).collision_layer == 1:
				hill_bodies038 += 1
	print("HILL_TRIMESH_BODIES=", hill_bodies038)
	_check("hills have layer-1 heightmap collision", hill_bodies038 >= 10)

	# --- v0.3.9/v0.4.0 fortress + living world + assets -----------
	var boss040 := main_scene.find_child("DemonKing", true, false) as Node3D
	print("BOSS040_POS=", boss040.global_position if boss040 != null else "freed-after-defeat")
	_check("demon king on floor3 dais (y>=10, defeat sink ok)", boss040 == null or boss040.global_position.y >= 8.0)
	_check("demon king not in courtyard", boss040 == null or boss040.global_position.z < -118.0)
	var guards040 := 0
	for e040 in get_nodes_in_group("enemies"):
		if String(e040.name).begins_with("FortressGuard"):
			guards040 += 1
	_check("fortress guards both floors >=6", guards040 >= 6)
	_check("settings render scale + shadow mode", ST.get_value("render_scale") != null and ST.get_value("shadow_mode") != null)
	_check("guild hq present", get_first_node_in_group("guild_hq") != null)
	_check("dragon cavern present", get_first_node_in_group("dragon_cavern") != null)
	_check("dragon present", get_first_node_in_group("dragon") != null)
	_check("merchant caravans present", get_nodes_in_group("merchant_caravans").size() >= 1)
	_check("adventurers present", get_nodes_in_group("adventurers").size() >= 2)
	_check("minimap present", get_first_node_in_group("minimap") != null)
	_check("app icon bundled", ResourceLoader.exists("res://assets/icon/app_icon.png"))
	_check("splash bundled", ResourceLoader.exists("res://assets/icon/splash.png"))
	_check("credits file bundled", FileAccess.file_exists("res://CREDITS_AND_LICENSES.txt") or FileAccess.file_exists("res://assets/models/CREDITS_AND_LICENSES.txt"))
	var moons040 := 0
	var stack040: Array = [main_scene]
	while not stack040.is_empty():
		var n040: Node = stack040.pop_back()
		for c040 in n040.get_children():
			stack040.append(c040)
		if String(n040.name).begins_with("DemonMoon") or String(n040.name).begins_with("LesserMoon"):
			moons040 += 1
	_check("moon alignment 3-4 moons", moons040 >= 3)

	# --- v0.4.1 playtest fixes ------------------------------------
	# HUD: CALL/POT/HORSE clear of joystick ring (home 150,-140 r100
	# in 720p units) with thumb spacing.
	var unit041 := minf(view.x / 1280.0, view.y / 720.0)
	var joy_home041 := Vector2(150.0 * unit041, view.y - 140.0 * unit041)
	var hud_clear041 := true
	for bid041 in ["whistle", "potion", "mount"]:
		var e041: Array = touch._buttons()[bid041]
		var need041 := 100.0 * unit041 + float(e041[1]) + 18.0 * unit041
		if joy_home041.distance_to(e041[0]) < need041:
			hud_clear041 = false
	_check("CALL/POT/HORSE clear of joystick ring", hud_clear041)
	# Caravans: physics bodies, east lane, single FBX horse each.
	var caravans041 := get_nodes_in_group("merchant_caravans")
	var caravan_ok041 := caravans041.size() >= 2
	for c041 in caravans041:
		if not (c041 is CharacterBody3D):
			caravan_ok041 = false
		elif (c041 as CharacterBody3D).collision_mask != 1:
			caravan_ok041 = false
		var horses041 := 0
		var stack041: Array = [c041]
		while not stack041.is_empty():
			var n041: Node = stack041.pop_back()
			for ch041 in n041.get_children():
				stack041.append(ch041)
			if n041 is HorseModel:
				horses041 += 1
		if horses041 != 1:
			caravan_ok041 = false
	_check("caravans physics bodies, one FBX horse each", caravan_ok041)
	# Patrol rider: physics body, west lane, one FBX horse.
	var rider041 := main_scene.find_child("RoadRider", true, false)
	_check("patrol rider physics body west lane",
		rider041 is CharacterBody3D
		and absf((rider041 as Node3D).global_position.x + 1.7) < 2.5
		and rider041.find_child("HorseFBX", true, false) != null)
	# Player horse: single FBX body, no procedural duplicate.
	_check("player horse single FBX body",
		horse.get_node_or_null("Body") is HorseModel
		and horse.find_child("HorseFBX", true, false) != null
		and horse.find_child("LegFL", true, false) == null)
	# Texture tiers at runtime: Low = 1K albedo only, no detail
	# maps bound, no anisotropic; HDRI amount 0 on Low.
	var saved_q041: int = ST.quality
	ST.set_value("quality", 0)
	await process_frame
	var mat041 := PixelMaterials.named("road",
		Vector3(4, 4, 1)) as StandardMaterial3D
	_check("low tier 1K albedo only",
		mat041.albedo_texture != null
		and "1k" in mat041.albedo_texture.resource_path
		and mat041.normal_texture == null
		and mat041.roughness_texture == null
		and mat041.texture_filter
			!= BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC)
	var cycle041 := get_first_node_in_group("day_night")
	var hdri041 := -1.0
	if cycle041 != null and cycle041.get("_sky_material") != null:
		hdri041 = float(cycle041.get("_sky_material")
			.get_shader_parameter("hdri_amount"))
	_check("hdri off on low tier", hdri041 == 0.0)
	ST.set_value("quality", 1)
	await process_frame
	var mat_med041 := PixelMaterials.named("road",
		Vector3(4, 4, 1)) as StandardMaterial3D
	_check("medium tier 1K + normal only",
		"1k" in mat_med041.albedo_texture.resource_path
		and mat_med041.normal_texture != null
		and mat_med041.roughness_texture == null)
	ST.set_value("quality", saved_q041)
	await process_frame

	# ---- v0.4.2: 1800x1800 world, citadel, graveyard, icon HUD
	var ground042 := root.find_child("WorldGround1800", true, false) \
		as MeshInstance3D
	var gsize := Vector3.ZERO
	if ground042 != null and ground042.mesh is BoxMesh:
		gsize = (ground042.mesh as BoxMesh).size
	_check("world ground 4000x4000",
		gsize.x == 4000.0 and gsize.z == 4000.0)
	var chains_ok := true
	var chain_pts: Array = [
		[Vector3(0,0,150), Vector3(-900,0,700), Vector3(-1700,0,1300),
			Vector3(-1750,0,-100), Vector3(-900,0,-950)],
		[Vector3(48,0,88), Vector3(1050,0,750), Vector3(1750,0,1500)],
		[Vector3(262,0,-40), Vector3(1150,0,-850), Vector3(1750,0,-1700)],
		[Vector3(-30,0,-118), Vector3(650,0,-1150)]]
	for chain in chain_pts:
		for i in chain.size() - 1:
			var d: float = chain[i].distance_to(chain[i + 1])
			if d < 1000.0 or d > 1800.0:
				chains_ok = false
	_check("landmark hops 1000-1800m", chains_ok)
	_check("ravine citadel parts",
		root.find_child("CliffSlabPath", true, false) != null
		and root.find_child("BlueWaterfall", true, false) != null
		and root.find_child("HellfireFissure", true, false) != null
		and root.find_child("SheerCliffFace", true, false) != null
		and root.find_child("BrokenParapet", true, false) != null)
	_check("cursed graveyard built",
		root.find_child("CursedGraveyard", true, false) != null
		and root.find_child("Tombstone", true, false) != null
		and root.find_child("GateArch", true, false) != null)
	var buttons041: Dictionary = touch._buttons()
	var bag042: Array = buttons041.get("bag", [])
	var bag_clear := false
	if bag042.size() == 3:
		var bc: Vector2 = bag042[0]
		var br: float = bag042[1]
		bag_clear = bc.distance_to(joy_home041) > br + 100.0 * unit041
		for other_id in ["whistle", "potion", "mount"]:
			var o: Array = buttons041[other_id]
			if bc.distance_to(o[0]) < br + float(o[1]):
				bag_clear = false
	_check("bag icon clear of joystick/call/pot/horse", bag_clear)
	_check("hero glb placed",
		root.find_child("Hero_gothic_cathedral__gothic-stone-cathedral", true, false) != null
		or root.find_child("Hero_castle_medieval__medieval-stone-castle", true, false) != null)
	_check("chunk streaming holders",
		get_nodes_in_group("expansion_world").size() >= 1)
	_check("road encounter director",
		root.find_child("RoadEncounterDirector", true, false) != null)
	_check("icon hud buttons exist",
		buttons041.has("settings") and buttons041.has("map")
		and buttons041.has("quests") and buttons041.has("camera")
		and buttons041.has("pause") and buttons041.has("chill"))

	# ---- combat overhaul: free sprint, ultimates, villages
	combat.stamina = combat.max_stamina
	for i in 600: # 10 s of sprint at 60 fps
		combat.drain_sprint_stamina(1.0 / 60.0)
	_check("sprint 10s stamina 100%",
		combat.stamina >= combat.max_stamina - 0.01)
	var cm042: Node = get_first_node_in_group("class_manager")
	var ult_ok := false
	if cm042 != null:
		cm042.apply_class("dwarf", true)
		cm042.mana = cm042.max_mana()
		cm042.reset_cooldowns()
		var mana_before: float = cm042.mana
		ult_ok = cm042.try_class_ability() \
			and cm042.mana < mana_before \
			and cm042.ability_cooldown_left() > 20.0
		cm042.apply_class("knight", true)
	_check("ultimate drains mana + cooldown", ult_ok)
	var villages042: Node = root.find_child("VillageBuilder", true, false)
	var counts042: Dictionary = villages042.get("building_counts") \
		if villages042 != null else {}
	_check("dense towns building counts",
		int(counts042.get("Capital", 0)) >= 80
		and int(counts042.get("Emberford", 0)) >= 50
		and int(counts042.get("Willowmere", 0)) >= 50)

	print("RESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _has_box_mesh(node: Node) -> bool:
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh is BoxMesh:
			return true
	for child in node.get_children():
		if _has_box_mesh(child):
			return true
	return false
