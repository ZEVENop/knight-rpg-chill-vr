extends Node
## AudioManager — synthesized SFX, ambience and generative music.
##
## All sound is generated in code (SfxSynth): sword whooshes, clangs,
## footsteps, hoofbeats, UI blips, fire/water/wind loops, birds and
## crickets, plus a Karplus-Strong lute sequencer for Chill / Mission
## / Boss music. Buses: Master / Music / SFX / Ambience, volumes and
## mutes come from Settings.
##
## INTRO THEME SLOT: the title/intro theme is the user's own music,
## not synthesized. Drop the file at one of INTRO_THEME_PATHS and it
## loops on the title + intro with fade in/out under the Music bus.
## Until the file exists the title plays ambience only (silence where
## the theme will go) — no substitute theme is composed.

const INTRO_THEME_PATHS: Array[String] = [
	"res://assets/audio/intro_theme.ogg",
	"res://assets/audio/intro_theme.mp3",
	"res://assets/audio/intro_theme.wav",
	"user://intro_theme.ogg",
	"user://intro_theme.mp3",
	"user://intro_theme.wav",
]

enum MusicMode { NONE, TITLE, CHILL, MISSION, BOSS }

var music_mode: int = MusicMode.NONE

var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_pool_index: int = 0
var _sfx_3d_pool: Array[AudioStreamPlayer3D] = []
var _sfx_3d_index: int = 0
var _positional_loops: Dictionary = {}
var _wind_player: AudioStreamPlayer
var _crickets_player: AudioStreamPlayer
var _theme_player: AudioStreamPlayer
var _theme_available: bool = false
var _theme_gain: float = 0.0

var _beat_timer: float = 0.0
var _beat_index: int = 0
var _music_gain: float = 0.0
var _rng := RandomNumberGenerator.new()

var _ambience_timer: float = 0.0
var _bird_timer: float = 2.0
var _owl_timer: float = 14.0
var _darkness: float = 0.0

# Am - F - C - G. Roots for bass/pad, pentatonic melody pool (Hz).
const CHORD_ROOTS: Array[float] = [110.0, 87.31, 130.81, 98.0]
const CHORD_PADS: Array = [
	[220.0, 261.63, 329.63], [174.61, 220.0, 261.63],
	[261.63, 329.63, 392.0], [196.0, 246.94, 293.66],
]
const MELODY: Array = [
	[440.0, 523.25, 659.25, 783.99, 659.25, 523.25],
	[349.23, 440.0, 523.25, 698.46, 523.25, 440.0],
	[392.0, 523.25, 659.25, 783.99, 659.25, 587.33],
	[392.0, 493.88, 587.33, 783.99, 587.33, 493.88],
]
const MELODY_PATTERN: Array[int] = [
	0, -1, 2, 1, 3, -1, 2, 1, 0, -1, 2, 4, 3, 2, 1, -1,
	0, -1, 1, 2, 5, -1, 3, 2, 1, -1, 0, -1, -1, -1, 2, 1,
]


func _ready() -> void:
	Settings.ensure_audio_buses()
	_rng.seed = 20261221
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 16:
		var player := AudioStreamPlayer.new()
		player.name = "SfxPlayer%d" % i
		player.bus = "SFX"
		add_child(player)
		_sfx_pool.append(player)
	for i in 12:
		var player3d := AudioStreamPlayer3D.new()
		player3d.name = "Sfx3DPlayer%d" % i
		player3d.bus = "SFX"
		player3d.unit_size = 3.0
		player3d.max_distance = 42.0
		player3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(player3d)
		_sfx_3d_pool.append(player3d)
	_wind_player = _make_loop_player("WindAmbience", "wind_loop", -21.0)
	_crickets_player = _make_loop_player("CricketsAmbience", "crickets_loop", -60.0)
	_theme_player = AudioStreamPlayer.new()
	_theme_player.name = "IntroThemePlayer"
	_theme_player.bus = "Music"
	_theme_player.volume_db = -60.0
	add_child(_theme_player)
	_load_intro_theme()
	GameState.mode_changed.connect(_on_mode_changed)
	QuestManager.quest_started.connect(func(_id: String) -> void:
		play_sfx("quest_accept", -6.0))
	QuestManager.quest_completed.connect(func(_id: String) -> void:
		play_sfx("quest_complete", -4.0))
	QuestManager.gold_changed.connect(func(_gold: int) -> void:
		play_sfx("coin", -9.0))
	Settings.apply_audio()


func _make_loop_player(player_name: String, stream_name: String,
		volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = player_name
	player.bus = "Ambience"
	player.stream = SfxSynth.stream(stream_name)
	player.volume_db = volume_db
	add_child(player)
	player.play()
	return player


# ------------------------------------------------------------------
# Intro theme slot (user-provided file; silence until it arrives)
# ------------------------------------------------------------------

func _load_intro_theme() -> void:
	for path in INTRO_THEME_PATHS:
		if ResourceLoader.exists(path) or FileAccess.file_exists(path):
			var stream: AudioStream = null
			if path.begins_with("res://"):
				stream = load(path) as AudioStream
			elif path.ends_with(".wav"):
				stream = _load_wav_file(path)
			elif path.ends_with(".mp3"):
				var mp3 := AudioStreamMP3.new()
				mp3.data = FileAccess.get_file_as_bytes(path)
				stream = mp3
			elif path.ends_with(".ogg"):
				stream = AudioStreamOggVorbis.load_from_file(path)
			if stream != null:
				if stream is AudioStreamWAV:
					(stream as AudioStreamWAV).loop_mode = \
						AudioStreamWAV.LOOP_FORWARD
				elif stream is AudioStreamMP3:
					(stream as AudioStreamMP3).loop = true
				elif stream is AudioStreamOggVorbis:
					(stream as AudioStreamOggVorbis).loop = true
				_theme_player.stream = stream
				_theme_available = true
				return
	_theme_available = false


func has_intro_theme() -> bool:
	return _theme_available


# ------------------------------------------------------------------
# SFX playback
# ------------------------------------------------------------------

## Play a synthesized sound with slight pitch/volume variation so
## repeats never sound identical.
func play_sfx(sound_name: String, volume_db: float = 0.0,
		pitch_variation: float = 0.07) -> void:
	var player := _sfx_pool[_sfx_pool_index]
	_sfx_pool_index = (_sfx_pool_index + 1) % _sfx_pool.size()
	player.bus = "SFX"
	player.stream = SfxSynth.stream(sound_name)
	player.volume_db = volume_db + _rng.randf_range(-1.2, 1.2)
	player.pitch_scale = 1.0 + _rng.randf_range(-pitch_variation, pitch_variation)
	player.play()


func play_sfx_3d(sound_name: String, world_position: Vector3,
		volume_db: float = 0.0, pitch_variation: float = 0.07) -> void:
	var player := _sfx_3d_pool[_sfx_3d_index]
	_sfx_3d_index = (_sfx_3d_index + 1) % _sfx_3d_pool.size()
	player.stream = SfxSynth.stream(sound_name)
	player.global_position = world_position
	player.volume_db = volume_db + _rng.randf_range(-1.2, 1.2)
	player.pitch_scale = 1.0 + _rng.randf_range(-pitch_variation, pitch_variation)
	player.play()


## Looping positional ambience (campfire, waterfall, braziers...).
func add_positional_loop(loop_id: String, stream_name: String,
		world_position: Vector3, volume_db: float = -8.0,
		max_distance: float = 26.0) -> void:
	if _positional_loops.has(loop_id):
		return
	var player := AudioStreamPlayer3D.new()
	player.name = "Loop_" + loop_id
	player.bus = "Ambience"
	player.stream = SfxSynth.stream(stream_name)
	player.global_position = world_position
	player.volume_db = volume_db
	player.unit_size = 2.4
	player.max_distance = max_distance
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(player)
	player.play()
	_positional_loops[loop_id] = player


func positional_loop_count() -> int:
	return _positional_loops.size()


# ------------------------------------------------------------------
# Music modes + sequencer
# ------------------------------------------------------------------

func set_music_mode(mode: int) -> void:
	if music_mode == mode:
		return
	music_mode = mode
	_beat_timer = 0.0
	if mode == MusicMode.TITLE and _theme_available \
			and not _theme_player.playing:
		_theme_player.play()


func _on_mode_changed(new_mode: int) -> void:
	if music_mode == MusicMode.CHILL or music_mode == MusicMode.MISSION:
		set_music_mode(MusicMode.CHILL if new_mode == GameState.PlayMode.CHILL
			else MusicMode.MISSION)


func start_gameplay_music() -> void:
	set_music_mode(MusicMode.CHILL if GameState.is_chill() else MusicMode.MISSION)


func _process(delta: float) -> void:
	_update_theme_fade(delta)
	_update_music(delta)
	_update_ambience(delta)


func _update_theme_fade(delta: float) -> void:
	if not _theme_available:
		return
	var target := 1.0 if music_mode == MusicMode.TITLE else 0.0
	_theme_gain = move_toward(_theme_gain, target, delta / 1.6)
	_theme_player.volume_db = linear_to_db(maxf(_theme_gain, 0.0001)) - 7.0
	if _theme_gain <= 0.001 and music_mode != MusicMode.TITLE \
			and _theme_player.playing:
		_theme_player.stop()


func _beat_seconds() -> float:
	match music_mode:
		MusicMode.CHILL:
			return 0.62
		MusicMode.MISSION:
			return 0.46
		MusicMode.BOSS:
			return 0.42
	return 0.55


func _update_music(delta: float) -> void:
	var target_gain := 1.0 if music_mode in [
		MusicMode.CHILL, MusicMode.MISSION, MusicMode.BOSS] else 0.0
	_music_gain = move_toward(_music_gain, target_gain, delta / 1.8)
	if _music_gain <= 0.001:
		return
	_beat_timer -= delta
	if _beat_timer > 0.0:
		return
	_beat_timer += _beat_seconds()
	_play_beat(_beat_index)
	_beat_index += 1


func _play_note(stream: AudioStream, volume_db: float) -> void:
	var player := _sfx_pool[_sfx_pool_index]
	_sfx_pool_index = (_sfx_pool_index + 1) % _sfx_pool.size()
	player.stream = stream
	player.bus = "Music"
	player.volume_db = volume_db + linear_to_db(maxf(_music_gain, 0.0001))
	player.pitch_scale = 1.0
	player.play()


func _play_beat(beat: int) -> void:
	if music_mode == MusicMode.BOSS:
		if beat % 2 == 0:
			_play_note(SfxSynth.stream("drum"), -7.0)
		if beat % 8 == 0:
			_play_note(SfxSynth.pad(73.42, 3.4), -13.0)
			_play_note(SfxSynth.pad(110.0, 3.4), -15.0)
		if beat % 4 == 2:
			var boss_notes := [293.66, 311.13, 220.0, 196.0]
			_play_note(SfxSynth.pluck(boss_notes[(beat / 4) % 4], 0.994), -11.0)
		return
	var chord := (beat / 8) % 4
	var beat_in_chord := beat % 8
	if beat_in_chord == 0:
		_play_note(SfxSynth.pluck(CHORD_ROOTS[chord], 0.997), -9.0)
		for pad_freq in CHORD_PADS[chord]:
			_play_note(SfxSynth.pad(float(pad_freq)), -19.0)
	if music_mode == MusicMode.MISSION:
		if beat_in_chord % 4 == 0:
			_play_note(SfxSynth.stream("drum"), -16.0)
		if beat_in_chord == 4:
			_play_note(SfxSynth.pluck(CHORD_ROOTS[chord] * 1.5, 0.996), -13.0)
	var pattern_index := MELODY_PATTERN[beat % MELODY_PATTERN.size()]
	if pattern_index >= 0:
		if music_mode == MusicMode.CHILL and beat % 2 == 1 and beat_in_chord > 4:
			return
		var melody: Array = MELODY[chord]
		var freq := float(melody[pattern_index % melody.size()])
		_play_note(SfxSynth.pluck(freq), -10.5)


# ------------------------------------------------------------------
# Ambience: wind always, birds by day, crickets + owl by night
# ------------------------------------------------------------------

func _update_ambience(delta: float) -> void:
	_ambience_timer -= delta
	if _ambience_timer <= 0.0:
		_ambience_timer = 0.5
		var cycle := get_tree().get_first_node_in_group("day_night")
		if cycle != null and cycle.has_method("darkness_factor"):
			_darkness = cycle.darkness_factor()
	var enabled := Settings.ambience_enabled
	_wind_player.volume_db = -21.0 if enabled else -60.0
	_crickets_player.volume_db = lerpf(-60.0, -17.0, _darkness) \
		if enabled else -60.0
	if not enabled:
		return
	_bird_timer -= delta
	if _bird_timer <= 0.0:
		_bird_timer = _rng.randf_range(2.5, 7.0)
		if _darkness < 0.45:
			_play_ambience_one_shot(
				"bird_chirp" if _rng.randf() < 0.5 else "bird_chirp_2",
				lerpf(-13.0, -30.0, _darkness))
	_owl_timer -= delta
	if _owl_timer <= 0.0:
		_owl_timer = _rng.randf_range(16.0, 34.0)
		if _darkness > 0.6:
			_play_ambience_one_shot("owl", -15.0)


func _play_ambience_one_shot(sound_name: String, volume_db: float) -> void:
	var player := _sfx_pool[_sfx_pool_index]
	_sfx_pool_index = (_sfx_pool_index + 1) % _sfx_pool.size()
	player.stream = SfxSynth.stream(sound_name)
	player.bus = "Ambience"
	player.volume_db = volume_db
	player.pitch_scale = _rng.randf_range(0.92, 1.1)
	player.play()


## Minimal 16-bit PCM WAV loader for a user-supplied theme file
## (res:// themes go through the normal import/load path instead).
func _load_wav_file(path: String) -> AudioStreamWAV:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 44:
		return null
	var channels := bytes.decode_u16(22)
	var sample_rate := bytes.decode_u32(24)
	var bits := bytes.decode_u16(34)
	if bits != 16 or channels < 1 or channels > 2:
		return null
	# Find the data chunk (fmt may carry extra bytes).
	var offset := 12
	var data_start := -1
	var data_size := 0
	while offset + 8 <= bytes.size():
		var chunk_id := bytes.slice(offset, offset + 4).get_string_from_ascii()
		var chunk_size := bytes.decode_u32(offset + 4)
		if chunk_id == "data":
			data_start = offset + 8
			data_size = mini(chunk_size, bytes.size() - data_start)
			break
		offset += 8 + chunk_size + (chunk_size % 2)
	if data_start < 0:
		return null
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = channels == 2
	stream.data = bytes.slice(data_start, data_start + data_size)
	return stream
