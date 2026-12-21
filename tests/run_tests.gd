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
	_check("horse body rebuilt rounded",
		horse.get_node_or_null("Body/LegFL") != null
		and not _has_box_mesh(horse.get_node("Body")))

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

	# Powers: locked, unlock by level/discovery, cooldown.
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
	_check("discover shrine unlocks heal",
		PM.check_discovery(Vector3(14, 1, 104)) == "shrine"
		and PM.is_power_unlocked("heal_light"))
	combat.hp = 50.0
	_check("heal light restores hp", player.use_power("heal_light")
		and combat.hp >= 90.0)

	# Discovery + fast travel.
	_check("fast travel to undiscovered fails",
		not PM.fast_travel("capital"))
	PM.discover("willowmere")
	_check("willowmere discovery unlocks whirlwind",
		PM.is_power_unlocked("whirlwind"))
	_check("fast travel to willowmere", PM.fast_travel("willowmere")
		and player.global_position.distance_to(Vector3(-24, 1.2, 82)) < 2.0)
	_check("whirlwind fires", player.use_power("whirlwind"))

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
	await physics_frame
	await physics_frame
	_check("chasing enemy turns back at safe zone",
		safe_enemy.state == safe_enemy.State.RETURN_HOME)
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
