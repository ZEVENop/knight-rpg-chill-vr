extends Node
## AudioManager — mode-based music/ambience hooks.
##
## The scaffold ships without audio files, so every call no-ops cleanly
## when a stream is missing. Drop .ogg files into assets/audio/ and set
## the exported paths in code or from the editor to enable sound.

@export var mission_music_path: String = "res://assets/audio/music/adventure.ogg"
@export var chill_music_path: String = "res://assets/audio/music/chill_acoustic.ogg"
@export var ambience_path: String = "res://assets/audio/ambience/nature.ogg"
@export var crossfade_seconds: float = 2.0

var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _ambience: AudioStreamPlayer
var _active_is_a: bool = true


func _ready() -> void:
	_music_a = _make_player("MusicA")
	_music_b = _make_player("MusicB")
	_ambience = _make_player("Ambience")
	GameState.mode_changed.connect(_on_mode_changed)
	_play_for_mode(GameState.play_mode)
	_play_stream(_ambience, ambience_path, -18.0)


func _make_player(player_name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = player_name
	add_child(player)
	return player


func _load_stream(path: String) -> AudioStream:
	if path == "" or not ResourceLoader.exists(path):
		return null
	return load(path) as AudioStream


func _play_stream(player: AudioStreamPlayer, path: String, volume_db: float) -> void:
	var stream := _load_stream(path)
	if stream == null:
		return
	player.stream = stream
	player.volume_db = volume_db
	player.play()


func _on_mode_changed(new_mode: int) -> void:
	_play_for_mode(new_mode)


func _play_for_mode(mode: int) -> void:
	var path := chill_music_path if mode == GameState.PlayMode.CHILL else mission_music_path
	var stream := _load_stream(path)
	if stream == null:
		return # No music files yet: stay silent rather than error.
	var incoming := _music_b if _active_is_a else _music_a
	var outgoing := _music_a if _active_is_a else _music_b
	_active_is_a = not _active_is_a
	incoming.stream = stream
	incoming.volume_db = -40.0
	incoming.play()
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(incoming, "volume_db", -12.0, crossfade_seconds)
	if outgoing.playing:
		tween.tween_property(outgoing, "volume_db", -40.0, crossfade_seconds)
		tween.chain().tween_callback(outgoing.stop)
