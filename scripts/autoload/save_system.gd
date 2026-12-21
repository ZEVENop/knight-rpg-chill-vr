extends Node
## SaveSystem — versioned JSON save/load.
##
## Saves player position, play mode, quest state, time of day and world
## flags to user://save.json. The player and day/night cycle register
## themselves in groups so this autoload never hard-codes scene paths.

signal game_saved
signal game_loaded

const SAVE_VERSION: int = 4
const DEFAULT_PATH: String = "user://save.json"

## Tests can point this at a temp file.
var save_path: String = DEFAULT_PATH


func collect_data() -> Dictionary:
	var data: Dictionary = {
		"version": SAVE_VERSION,
		"play_mode": GameState.play_mode,
		"flags": GameState.flags.duplicate(),
		"quests": QuestManager.export_state(),
		"player_position": [0.0, 1.0, 0.0],
		"player_hp": 100.0,
		"camera_mode": "fpp",
		"time_hours": 9.0,
		"player_name": GameState.player_name,
		"settings": Settings.export_dict(),
		"progress": ProgressManager.export_state(),
	}
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		var pos: Vector3 = player.global_position
		data["player_position"] = [pos.x, pos.y, pos.z]
		if player.has_method("get_hp"):
			data["player_hp"] = player.get_hp()
		if player.has_method("get_camera_mode_name"):
			data["camera_mode"] = player.get_camera_mode_name()
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle != null and cycle.has_method("get_time_hours"):
		data["time_hours"] = cycle.get_time_hours()
	return data


func save_game() -> bool:
	return save_data(collect_data())


func save_data(data: Dictionary) -> bool:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_warning("SaveSystem: cannot open %s for writing" % save_path)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	game_saved.emit()
	return true


func load_data() -> Dictionary:
	if not FileAccess.file_exists(save_path):
		return {}
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveSystem: save file is not a JSON object")
		return {}
	return parsed


func has_save() -> bool:
	return FileAccess.file_exists(save_path) and not load_data().is_empty()


func load_game() -> bool:
	var data := load_data()
	if data.is_empty():
		return false
	apply_data(data)
	game_loaded.emit()
	return true


func apply_data(data: Dictionary) -> void:
	GameState.set_mode(int(data.get("play_mode", GameState.PlayMode.MISSION)))
	GameState.set_player_name(String(data.get("player_name", "Knight")))
	if data.has("settings"):
		Settings.import_dict(data["settings"])
	# Old saves have no progress block: defaults migrate gracefully.
	ProgressManager.import_state(data.get("progress", {}))
	var saved_flags: Dictionary = data.get("flags", {})
	for flag_name in saved_flags:
		GameState.set_flag(flag_name, bool(saved_flags[flag_name]))
	QuestManager.import_state(data.get("quests", {}))
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		var pos: Array = data.get("player_position", [0.0, 1.0, 0.0])
		if pos.size() == 3:
			player.global_position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
			player.velocity = Vector3.ZERO
		if player.has_method("set_hp"):
			player.set_hp(float(data.get("player_hp", 100.0)))
		if player.has_method("set_camera_mode_by_name"):
			player.set_camera_mode_by_name(String(data.get("camera_mode", "fpp")))
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle != null and cycle.has_method("set_time_hours"):
		cycle.set_time_hours(float(data.get("time_hours", 9.0)))
