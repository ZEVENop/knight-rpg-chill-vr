extends Node
## GameState — single source of truth for play mode and world flags.
##
## Mission Mode and Chill Mode are policies over one shared world, never
## separate scenes. Systems subscribe to [signal mode_changed] and ask
## [method is_chill] instead of tracking their own mode copies.

signal mode_changed(new_mode: int)
signal flag_changed(flag_name: String, value: bool)
signal player_name_changed(new_name: String)

enum PlayMode { MISSION, CHILL }

var play_mode: int = PlayMode.MISSION

## The knight's chosen name (name entry on New Game). Used in the
## intro narration, NPC dialogue ({name}), quest text and the HUD.
var player_name: String = "Knight"

## True while the title screen / intro cinematic owns the game:
## player input is locked and gameplay HUD/touch controls hide.
var controls_locked: bool = false
## Set once the player leaves the title screen this session, so
## scene reloads (respawn etc.) never bounce back to the title.
var session_started: bool = false

## World progression flags. Saved by SaveSystem.
var flags: Dictionary = {
	"princess_rescued": false,
	"demon_king_defeated": false,
	"fortress_unlocked": false,
	"met_elder": false,
}

## Toggle blockers. Dialogue and the boss fight lock the mode so the
## player cannot chill their way out of a scripted moment.
var dialogue_active: bool = false
var boss_active: bool = false


func is_chill() -> bool:
	return play_mode == PlayMode.CHILL


func can_toggle_mode() -> bool:
	return not dialogue_active and not boss_active


## Returns true when the toggle happened.
func toggle_mode() -> bool:
	if not can_toggle_mode():
		return false
	set_mode(PlayMode.CHILL if play_mode == PlayMode.MISSION else PlayMode.MISSION)
	return true


func set_mode(new_mode: int) -> void:
	if new_mode == play_mode:
		return
	play_mode = new_mode
	mode_changed.emit(play_mode)


## Boss arenas and cutscenes call this; it ignores toggle blockers.
func force_mission_mode() -> void:
	set_mode(PlayMode.MISSION)


func set_flag(flag_name: String, value: bool) -> void:
	if flags.get(flag_name, false) == value:
		return
	flags[flag_name] = value
	flag_changed.emit(flag_name, value)


func get_flag(flag_name: String) -> bool:
	return bool(flags.get(flag_name, false))


func mode_name() -> String:
	return "Chill Mode" if is_chill() else "Mission Mode"


## Validate + store the chosen knight name. Returns the stored name.
func set_player_name(raw_name: String) -> String:
	var cleaned := raw_name.strip_edges()
	# Keep letters, digits, spaces, hyphens and apostrophes only.
	var kept := ""
	for i in cleaned.length():
		var ch := cleaned[i]
		if ch.is_valid_identifier() or ch in [" ", "-", "'", "0", "1", "2",
				"3", "4", "5", "6", "7", "8", "9"]:
			kept += ch
	cleaned = kept.strip_edges()
	if cleaned.length() > 16:
		cleaned = cleaned.substr(0, 16).strip_edges()
	if cleaned == "":
		cleaned = "Knight"
	player_name = cleaned
	player_name_changed.emit(player_name)
	return player_name


## Substitute {name} placeholders in dialogue / quest / intro text.
func format_text(text: String) -> String:
	return text.replace("{name}", player_name)
