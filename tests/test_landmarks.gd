extends SceneTree
## v0.3.1 landmarks/weather/monsters/hands checks.
## Run: godot --headless --path . --script res://tests/test_landmarks.gd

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
	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame
	var landmarks := main_scene.get_node_or_null("LandmarksBuilder")
	_check("landmarks builder hooked", landmarks != null)
	_check("skull gate built",
		landmarks.get_node_or_null("SkullGate") != null)
	_check("portal built",
		landmarks.get_node_or_null("DemonPortal") != null)
	_check("castle vista built",
		landmarks.get_node_or_null("DarkCastleVista") != null)
	_check("weather system hosted",
		landmarks.get_node_or_null("WeatherSystem") != null)
	_check("monster visuals hosted",
		landmarks.get_node_or_null("MonsterVisuals") != null)
	_check("fpp hands hosted",
		landmarks.get_node_or_null("FppHandsOverlay") != null)
	var weather := landmarks.get_node("WeatherSystem")
	_check("rain zone mushroom forest",
		weather._in_rain_zone(Vector3(53, 0, 96)))
	_check("no rain in Emberford",
		not weather._in_rain_zone(Vector3(0, 0, 150)))
	var ogres := get_nodes_in_group("enemy_ogre")
	_check("ogre spawned", ogres.size() == 1)
	if ogres.size() == 1:
		_check("ogre outside safe zone",
			not root.get_node("ProgressManager").is_safe_position(
				ogres[0].global_position))
		_check("ogre has visuals",
			ogres[0].get_node_or_null("Visuals") != null)
	var demons := get_nodes_in_group("enemy_demon")
	_check("demon spawned", demons.size() == 1)
	if demons.size() == 1:
		var hp_before: float = demons[0].get("hp")
		demons[0].take_damage(25.0)
		_check("demon takes damage",
			float(demons[0].get("hp")) < hp_before)
		_check("demon provoked by damage",
			bool(demons[0].get("provoked")))
	var hands := landmarks.get_node("FppHandsOverlay")
	hands.set_hand_state(2)  # GOBLET
	_check("goblet state texture", hands.get_node("FppHand").texture != null)
	hands.set_hand_state(0)  # EMPTY
	_check("empty state hides hand",
		not hands.get_node("FppHand").visible)
	print("landmarks tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
