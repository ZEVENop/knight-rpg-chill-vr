extends Node
## AudioManager — file SFX (v0.4.0 bundle), synth fallback,
## ambience and generative music.
##
## One-shot SFX come from the MIT-licensed fantasy pack in
## res://assets/audio/sfx/ (see FILE_SFX; credits in
## CREDITS_AND_LICENSES.txt). Any name without a file — or whose
## file is missing in a text-only snapshot — falls back to the
## synthesized SfxSynth stream, so nothing ever goes silent.
## Ambience loops, birds/owl, horse and the lute sequencer stay
## synthesized: sword whooshes, clangs,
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

# v0.4.0 file SFX: play_sfx name -> [path under assets/audio/sfx/,
# pitch multiplier, gain dB]. Pitch/gain let one recording serve
# several voices (imp vs brute vs boss). Missing file -> SfxSynth.
const SFX_DIR := "res://assets/audio/sfx/"
const FILE_SFX: Dictionary = {
	# Melee / combat
	"swing_1": ["melee/sh_fantasy_light-cut_short-sword.ogg", 1.0, 0.0],
	"swing_2": ["melee/sh_fantasy_twin-blade-combo_quick-riposte.ogg", 1.0, 0.0],
	"swing_3": ["melee/sh_fantasy_heavy-cleave_longsword.ogg", 1.0, 0.0],
	"enemy_attack": ["projectiles/sh_fantasy_throwing-knife_close-pass.ogg", 0.9, 0.0],
	"power_slash": ["melee/sh_fantasy_heavy-cleave_longsword.ogg", 0.88, 1.0],
	"whirlwind": ["melee/sh_fantasy_twin-blade-combo_quick-riposte.ogg", 0.92, 1.0],
	"draw_blade": ["melee/sh_fantasy_draw-blade_long-draw.ogg", 1.0, 0.0],
	"sheathe_blade": ["melee/sh_fantasy_sheathe-blade_metal-mouth.ogg", 1.0, 0.0],
	"hit_flesh": ["hits/sh_fantasy_blunt-hit_leather.ogg", 1.0, 0.0],
	"hit_armor": ["hits/sh_fantasy_blade-hit_heavy-hit.ogg", 1.0, 0.0],
	"crit_hit": ["hits/sh_fantasy_critical-hit_steel-burst.ogg", 1.0, 0.0],
	"block_clang": ["melee/sh_fantasy_steel-parry_thin-blade.ogg", 1.0, 0.0],
	"shield_bash": ["hits/sh_fantasy_armor-ricochet_brass.ogg", 0.85, 1.0],
	"boss_slam": ["hits/sh_fantasy_knockdown_stone.ogg", 0.8, 2.0],
	"dwarf_slam": ["hits/sh_fantasy_knockdown_stone.ogg", 0.95, 1.0],
	"stagger": ["hits/sh_fantasy_stagger_armor-stumble.ogg", 1.0, 0.0],
	"arrow_hit": ["projectiles/sh_fantasy_arrow-impact_wooden-shield.ogg", 1.0, 0.0],
	"bow_shoot": ["projectiles/sh_fantasy_arrow-release_heavy-shaft.ogg", 1.0, 0.0],
	"bow_draw": ["projectiles/sh_fantasy_bow-draw_yew-longbow.ogg", 1.0, 0.0],
	"bolt_deflect": ["projectiles/sh_fantasy_bolt-deflect_plate.ogg", 1.0, 0.0],
	"sling_stone": ["projectiles/sh_fantasy_sling-stone_low-orbit.ogg", 1.0, 0.0],
	# Creatures / voices
	"demon_roar": ["creatures/sh_fantasy_boss-roar_frost-wyrm.ogg", 1.0, 1.0],
	"boss_telegraph": ["creatures/sh_fantasy_boss-roar_frost-wyrm.ogg", 0.72, 0.0],
	"brute_growl": ["creatures/sh_fantasy_boss-roar_frost-wyrm.ogg", 0.62, -2.0],
	"goblin_growl": ["creatures/sh_fantasy_goblin-hurt_short-grunt.ogg", 0.78, 0.0],
	"imp_growl": ["creatures/sh_fantasy_goblin-hurt_short-grunt.ogg", 1.35, 0.0],
	"player_hurt": ["creatures/sh_fantasy_goblin-hurt_short-grunt.ogg", 0.92, 0.0],
	"enemy_hurt": ["creatures/sh_fantasy_goblin-hurt_short-grunt.ogg", 1.05, 0.0],
	"imp_hurt": ["creatures/sh_fantasy_slime-bounce_fresh.ogg", 1.2, 0.0],
	"enemy_death": ["creatures/sh_fantasy_creature-fall_husk.ogg", 1.0, 0.0],
	"imp_death": ["creatures/sh_fantasy_slime-burst_caustic-burst.ogg", 1.1, 0.0],
	"skeleton_rattle": ["creatures/sh_fantasy_skeleton-break_fingers.ogg", 1.15, -2.0],
	"skeleton_death": ["creatures/sh_fantasy_skeleton-break_fingers.ogg", 0.9, 1.0],
	"slime_bounce": ["creatures/sh_fantasy_slime-bounce_fresh.ogg", 1.0, 0.0],
	# Movement
	"step_grass": ["movement/sh_fantasy_grass-step_tall-grass.ogg", 1.0, -2.0],
	"step_stone": ["movement/sh_fantasy_stone-step_rock-shelf.ogg", 1.0, -2.0],
	"step_wood": ["movement/sh_fantasy_wood-step_bridge.ogg", 1.0, -2.0],
	"step_snow": ["movement/sh_fantasy_snow-step_wet-snow.ogg", 1.0, -2.0],
	"step_water": ["movement/sh_fantasy_puddle-step_shallow.ogg", 1.0, -2.0],
	"jump": ["movement/sh_fantasy_move-or-land_sidestep.ogg", 1.15, -3.0],
	"land": ["movement/sh_fantasy_move-or-land_sidestep.ogg", 0.85, 0.0],
	"dash": ["movement/sh_fantasy_move-or-land_sidestep.ogg", 1.3, -1.0],
	# Spells / wards
	"fire_blade": ["elements/sh_fantasy_fire-charge_torch.ogg", 1.0, 0.0],
	"fireball_cast": ["elements/sh_fantasy_fire-charge_torch.ogg", 0.9, 0.0],
	"fireball_hit": ["elements/sh_fantasy_fireball-burst_molten-core.ogg", 1.0, 1.0],
	"arcane_pulse": ["elements/sh_fantasy_arcane-pulse_wisp.ogg", 1.0, 0.0],
	"ice_cast": ["elements/sh_fantasy_ice-gather_glacier.ogg", 1.0, 0.0],
	"ice_hit": ["elements/sh_fantasy_ice-fracture_chips.ogg", 1.0, 0.0],
	"lightning": ["elements/sh_fantasy_lightning-strike_storm-rod.ogg", 1.0, 1.0],
	"heal_light": ["wards/sh_fantasy_heal_herbal-glow.ogg", 1.0, 0.0],
	"class_heal": ["wards/sh_fantasy_revive_spirit-call.ogg", 1.0, 0.0],
	"rest_chime": ["wards/sh_fantasy_blessing_agility.ogg", 0.95, 0.0],
	"blessing": ["wards/sh_fantasy_blessing_agility.ogg", 1.0, 0.0],
	"curse": ["wards/sh_fantasy_curse_hex.ogg", 1.0, 0.0],
	"shield_raise": ["wards/sh_fantasy_shield-raise_sanctuary.ogg", 1.0, 0.0],
	"shield_shatter": ["wards/sh_fantasy_shield-shatter_bronze-dome.ogg", 1.0, 0.0],
	# UI / quests / loot
	"ui_click": ["dungeon/sh_fantasy_iron-latch_barred-lid.ogg", 1.25, -7.0],
	"ui_hover": ["dungeon/sh_fantasy_key-turn_iron-key.ogg", 1.3, -9.0],
	"dialogue_blip": ["loot/sh_fantasy_item-drop_wooden-item.ogg", 1.45, -7.0],
	"settings_tick": ["dungeon/sh_fantasy_iron-latch_barred-lid.ogg", 1.5, -9.0],
	"board_open": ["dungeon/sh_fantasy_wood-chest_pine.ogg", 1.0, -2.0],
	"shop_error": ["wards/sh_fantasy_curse_hex.ogg", 1.1, -6.0],
	"quest_accept": ["loot/sh_fantasy_discover-area_quiet-glade.ogg", 1.0, 0.0],
	"quest_complete": ["loot/sh_fantasy_secret-revealed_puzzle-solved.ogg", 1.0, 0.0],
	"level_up": ["loot/sh_fantasy_legendary-reward_ancient-crown.ogg", 1.0, 0.0],
	"discover": ["loot/sh_fantasy_discover-area_quiet-glade.ogg", 1.08, 0.0],
	"secret_revealed": ["loot/sh_fantasy_secret-revealed_puzzle-solved.ogg", 1.0, 0.0],
	"name_confirm": ["loot/sh_fantasy_rare-reward_emerald-arc.ogg", 1.0, 0.0],
	"class_select": ["wards/sh_fantasy_blessing_agility.ogg", 1.05, 0.0],
	"intro_whoosh": ["loot/sh_fantasy_portal-open_crystal-arch.ogg", 1.0, 0.0],
	"portal_open": ["loot/sh_fantasy_portal-open_crystal-arch.ogg", 1.0, 0.0],
	"coin": ["loot/sh_fantasy_item-drop_wooden-item.ogg", 1.3, -3.0],
	"coin_pickup": ["loot/sh_fantasy_rare-reward_emerald-arc.ogg", 1.15, -3.0],
	"buy": ["loot/sh_fantasy_item-drop_wooden-item.ogg", 1.1, -2.0],
	"sell": ["loot/sh_fantasy_item-drop_wooden-item.ogg", 0.95, -2.0],
	"loot": ["loot/sh_fantasy_item-drop_wooden-item.ogg", 1.15, -2.0],
	"loot_pickup": ["dungeon/sh_fantasy_wood-chest_pine.ogg", 1.1, -2.0],
	"chest_open": ["dungeon/sh_fantasy_wood-chest_pine.ogg", 1.0, 0.0],
	# World / dungeon / gathering
	"door_creak": ["dungeon/sh_fantasy_iron-gate_opening.ogg", 1.0, -1.0],
	"cell_unlock": ["dungeon/sh_fantasy_key-turn_iron-key.ogg", 1.0, 0.0],
	"trap_trigger": ["dungeon/sh_fantasy_trap-trigger_spring-blade.ogg", 1.0, 0.0],
	"pressure_plate": ["dungeon/sh_fantasy_pressure-plate_chain-release.ogg", 1.0, 0.0],
	"campfire_flare": ["gathering/sh_fantasy_campfire_bark-flare.ogg", 1.0, 0.0],
	"chop_tree": ["gathering/sh_fantasy_chop-tree_ancient-trunk.ogg", 1.0, 0.0],
	"mine_ore": ["gathering/sh_fantasy_mine-ore_slate.ogg", 1.0, 0.0],
	"smith_hit": ["gathering/sh_fantasy_smith-work_anvil-hit.ogg", 1.0, 0.0],
	"cast_line": ["gathering/sh_fantasy_cast-line_reed-bank.ogg", 1.0, 0.0],
	"hook_fish": ["gathering/sh_fantasy_hook-fish_minnow.ogg", 1.0, 0.0],
	"potion_gulp": ["wards/sh_fantasy_heal_herbal-glow.ogg", 1.1, -2.0],
	"drink_gulp": ["wards/sh_fantasy_heal_herbal-glow.ogg", 0.9, -3.0],
	"mug_clink": ["hits/sh_fantasy_armor-ricochet_brass.ogg", 1.55, -7.0],
}
# Positional loops that use a file (looped); the rest stay synth.
const FILE_LOOPS: Dictionary = {
	"campfire_loop": "gathering/sh_fantasy_campfire_bark-flare.ogg",
	"fire_loop": "gathering/sh_fantasy_campfire_bark-flare.ogg",
}
var _file_stream_cache: Dictionary = {}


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


## Stream for a play_sfx name: bundled file when mapped + present,
## otherwise the SfxSynth fallback. Returns [stream, pitch, gain_db].
func _stream_for(sound_name: String) -> Array:
	if FILE_SFX.has(sound_name):
		var spec: Array = FILE_SFX[sound_name]
		var path: String = SFX_DIR + String(spec[0])
		if not _file_stream_cache.has(path):
			_file_stream_cache[path] = load(path) \
				if ResourceLoader.exists(path) else null
		var stream: AudioStream = _file_stream_cache[path]
		if stream != null:
			return [stream, float(spec[1]), float(spec[2])]
	return [SfxSynth.stream(sound_name), 1.0, 0.0]


## Probe helpers (tests / credits): is this name file-backed, and
## where does it live? Empty path = synth fallback.
func file_sfx_path(sound_name: String) -> String:
	if FILE_SFX.has(sound_name):
		return SFX_DIR + String(FILE_SFX[sound_name][0])
	return ""


func file_sfx_names() -> Array:
	return FILE_SFX.keys()

## Play a sound (file or synth) with slight pitch/volume variation so
## repeats never sound identical.
func play_sfx(sound_name: String, volume_db: float = 0.0,
		pitch_variation: float = 0.07) -> void:
	var player := _sfx_pool[_sfx_pool_index]
	_sfx_pool_index = (_sfx_pool_index + 1) % _sfx_pool.size()
	player.bus = "SFX"
	var spec := _stream_for(sound_name)
	player.stream = spec[0]
	player.volume_db = volume_db + float(spec[2]) \
		+ _rng.randf_range(-1.2, 1.2)
	player.pitch_scale = float(spec[1]) \
		* (1.0 + _rng.randf_range(-pitch_variation, pitch_variation))
	player.play()


func play_sfx_3d(sound_name: String, world_position: Vector3,
		volume_db: float = 0.0, pitch_variation: float = 0.07) -> void:
	var player := _sfx_3d_pool[_sfx_3d_index]
	_sfx_3d_index = (_sfx_3d_index + 1) % _sfx_3d_pool.size()
	var spec := _stream_for(sound_name)
	player.stream = spec[0]
	player.position = world_position
	player.volume_db = volume_db + float(spec[2]) \
		+ _rng.randf_range(-1.2, 1.2)
	player.pitch_scale = float(spec[1]) \
		* (1.0 + _rng.randf_range(-pitch_variation, pitch_variation))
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
	player.stream = _loop_stream_for(stream_name)
	player.position = world_position
	player.volume_db = volume_db
	player.unit_size = 2.4
	player.max_distance = max_distance
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(player)
	player.play()
	_positional_loops[loop_id] = player



## Looping stream: campfire/fire use the bundled recording looped
## (duplicated so the one-shot cache stays unlooped); water, wind
## and tavern murmur keep their seamless synth loops.
func _loop_stream_for(stream_name: String) -> AudioStream:
	if FILE_LOOPS.has(stream_name):
		var path: String = SFX_DIR + String(FILE_LOOPS[stream_name])
		var key := path + "#loop"
		if not _file_stream_cache.has(key):
			var base: AudioStream = load(path) \
				if ResourceLoader.exists(path) else null
			if base is AudioStreamOggVorbis:
				var looped := (base as AudioStreamOggVorbis).duplicate() \
					as AudioStreamOggVorbis
				looped.loop = true
				_file_stream_cache[key] = looped
			else:
				_file_stream_cache[key] = base
		if _file_stream_cache[key] != null:
			return _file_stream_cache[key]
	return SfxSynth.stream(stream_name)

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
