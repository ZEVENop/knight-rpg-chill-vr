class_name SfxSynth
extends RefCounted
## SfxSynth — every sound in the game, synthesized in code.
##
## No external or paid audio assets: whooshes, clangs, footsteps,
## hoofbeats, UI blips, fire/water/wind loops, birds, crickets and
## Karplus-Strong lute plucks for the music sequencer are all
## generated as 16-bit mono AudioStreamWAV at 22050 Hz and cached.
## The repo stays text-only and the APK is self-contained.
##
## The intro/title theme is NOT synthesized here: the user is
## providing their own theme file (see AudioManager.INTRO_THEME_PATHS).

const SAMPLE_RATE: int = 22050

static var _cache: Dictionary = {}


# ------------------------------------------------------------------
# Public API
# ------------------------------------------------------------------

## Named one-shot / loop stream, generated once and cached.
static func stream(sound_name: String) -> AudioStreamWAV:
	if _cache.has(sound_name):
		return _cache[sound_name]
	var generated: AudioStreamWAV
	match sound_name:
		"swing_1": generated = _whoosh(0)
		"swing_2": generated = _whoosh(1)
		"swing_3": generated = _whoosh(2)
		"hit_flesh": generated = _hit_flesh()
		"hit_armor": generated = _clang(0.8, 0.32)
		"block_clang": generated = _clang(1.15, 0.42)
		"player_hurt": generated = _grunt(190.0, 120.0, 0.28)
		"enemy_hurt": generated = _grunt(620.0, 320.0, 0.2)
		"enemy_death": generated = _death_cry()
		"goblin_growl": generated = _growl()
		"demon_roar": generated = _roar()
		"demon_laugh": generated = _laugh()
		"step_grass": generated = _footstep(0)
		"step_stone": generated = _footstep(1)
		"step_wood": generated = _footstep(2)
		"jump": generated = _jump()
		"land": generated = _land()
		"hoof": generated = _hoof()
		"neigh": generated = _neigh()
		"saddle": generated = _creak(0.35, 300.0)
		"ui_click": generated = _blip(920.0, 0.07, 0.5)
		"ui_hover": generated = _blip(640.0, 0.05, 0.28)
		"dialogue_blip": generated = _blip(520.0, 0.06, 0.32)
		"quest_accept": generated = _arpeggio([659.3, 880.0], 0.14, 0.5)
		"quest_complete": generated = _arpeggio(
			[523.3, 659.3, 784.0, 1046.5], 0.16, 0.62)
		"coin": generated = _coin()
		"board_open": generated = _board_open()
		"settings_tick": generated = _blip(1250.0, 0.04, 0.3)
		"intro_whoosh": generated = _intro_whoosh()
		"name_confirm": generated = _arpeggio([587.3, 739.99, 880.0], 0.15, 0.5)
		"door_creak": generated = _creak(1.1, 140.0)
		"campfire_loop": generated = _fire_loop(1.0)
		"fire_loop": generated = _fire_loop(0.65)
		"water_loop": generated = _water_loop()
		"wind_loop": generated = _wind_loop()
		"crickets_loop": generated = _crickets_loop()
		"bird_chirp": generated = _bird_chirp(0)
		"bird_chirp_2": generated = _bird_chirp(1)
		"owl": generated = _owl()
		"drum": generated = _drum()
		"rest_chime": generated = _arpeggio([392.0, 523.3, 659.3], 0.22, 0.42)
		"potion_drink": generated = _arpeggio([330.0, 415.3, 554.4], 0.11, 0.45)
		"power_slash": generated = _whoosh(2)
		"whirlwind": generated = _intro_whoosh()
		"dash": generated = _whoosh(1)
		"heal_light": generated = _arpeggio([523.3, 659.3, 784.0, 1046.5], 0.18, 0.45)
		"fire_blade": generated = _arpeggio([196.0, 293.7, 392.0], 0.16, 0.55)
		"shield_bash": generated = _clang(0.7, 0.5)
		"level_up": generated = _arpeggio([392.0, 523.3, 659.3, 784.0, 1046.5], 0.14, 0.6)
		"discover": generated = _arpeggio([587.3, 880.0], 0.2, 0.5)
		"buy": generated = _coin()
		"sell": generated = _coin()
		"shop_error": generated = _blip(180.0, 0.16, 0.45)
		"loot": generated = _blip(1320.0, 0.09, 0.4)
		"enemy_attack": generated = _whoosh(0)
		"imp_growl": generated = _grunt(760.0, 430.0, 0.5)
		"imp_hurt": generated = _grunt(1020.0, 640.0, 0.16)
		"imp_death": generated = _death_cry(880.0, 140.0, 0.6)
		"brute_growl": generated = _growl(58.0, 1.15)
		"skeleton_rattle": generated = _clang(1.9, 0.28)
		"skeleton_death": generated = _clang(0.55, 0.7)
		"coin_pickup": generated = _coin(1.18)
		"loot_pickup": generated = _arpeggio([880.0, 1174.7, 1568.0], 0.07, 0.5)
		"potion_gulp": generated = _arpeggio([392.0, 329.6, 261.6], 0.09, 0.5)
		"boss_telegraph": generated = _growl(48.0, 0.95)
		"boss_slam": generated = _drum(0.6, 0.85)
		"crit_hit": generated = _clang(1.45, 0.38)
		"cell_unlock": generated = _creak(0.65, 240.0)
		"tavern_murmur_loop": generated = _tavern_murmur_loop()
		"mug_clink": generated = _clang(2.6, 0.22)
		"drink_gulp": generated = _drink_gulp()
		"lute_tune": generated = _lute_tune()
		"fireball_cast": generated = _whoosh(2)
		"fireball_hit": generated = _drum(0.75, 0.6)
		"bow_shoot": generated = _whoosh(0)
		"arrow_hit": generated = _hit_flesh()
		"class_heal": generated = _arpeggio(
			[659.3, 784.0, 1046.5, 1318.5], 0.15, 0.45)
		"dwarf_slam": generated = _drum(0.5, 0.9)
		"class_select": generated = _arpeggio(
			[392.0, 523.3, 659.3, 784.0], 0.13, 0.55)
		_:
			generated = _blip(440.0, 0.1, 0.3)
	_cache[sound_name] = generated
	return generated


## Karplus-Strong plucked string (lute/harp) for the music sequencer.
static func pluck(freq: float, decay: float = 0.996) -> AudioStreamWAV:
	var key := "pluck_%d_%.3f" % [int(freq * 10.0), decay]
	if _cache.has(key):
		return _cache[key]
	var seconds := 1.6
	var count := int(seconds * SAMPLE_RATE)
	var period := maxi(2, int(SAMPLE_RATE / freq))
	var ring := PackedFloat32Array()
	ring.resize(period)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq * 100.0)
	for i in period:
		ring[i] = rng.randf_range(-1.0, 1.0)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var index := 0
	for i in count:
		var current := ring[index]
		var next := ring[(index + 1) % period]
		ring[index] = (current + next) * 0.5 * decay
		samples[i] = current
		index = (index + 1) % period
	var generated := _make_stream(samples, 0.85)
	_cache[key] = generated
	return generated


## Soft sine pad note for chord beds under the plucked melody.
static func pad(freq: float, seconds: float = 2.4) -> AudioStreamWAV:
	var key := "pad_%d" % int(freq * 10.0)
	if _cache.has(key):
		return _cache[key]
	var count := int(seconds * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in count:
		var t := float(i) / SAMPLE_RATE
		var env := sin(PI * clampf(t / seconds, 0.0, 1.0))
		samples[i] = (sin(TAU * freq * t) * 0.7
			+ sin(TAU * freq * 2.0 * t) * 0.2
			+ sin(TAU * freq * 0.5 * t) * 0.35) * env
	var generated := _make_stream(samples, 0.5)
	_cache[key] = generated
	return generated


## Peak/RMS of a generated stream, for headless verification that
## nothing is silent or clipping.
static func peak_rms(audio: AudioStreamWAV) -> Vector2:
	var data := audio.data
	var frames := data.size() / 2
	if frames == 0:
		return Vector2.ZERO
	var peak := 0.0
	var sum_sq := 0.0
	for i in frames:
		var value := float(data.decode_s16(i * 2)) / 32768.0
		peak = maxf(peak, absf(value))
		sum_sq += value * value
	return Vector2(peak, sqrt(sum_sq / frames))


# ------------------------------------------------------------------
# Synthesis helpers
# ------------------------------------------------------------------

static func _make_stream(samples: PackedFloat32Array, gain: float = 0.9,
		loop: bool = false) -> AudioStreamWAV:
	var peak := 0.0
	for value in samples:
		peak = maxf(peak, absf(value))
	var scale := gain / peak if peak > 0.001 else 1.0
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var clamped := clampf(samples[i] * scale, -1.0, 1.0)
		data.encode_s16(i * 2, int(clamped * 32767.0))
	var audio := AudioStreamWAV.new()
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.mix_rate = SAMPLE_RATE
	audio.stereo = false
	audio.data = data
	if loop:
		audio.loop_mode = AudioStreamWAV.LOOP_FORWARD
		audio.loop_begin = 0
		audio.loop_end = samples.size()
	return audio


static func _blank(seconds: float) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(int(seconds * SAMPLE_RATE))
	return samples


static func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


## One-pole lowpass over a sample buffer, in place.
static func _lowpass(samples: PackedFloat32Array, coeff: float) -> void:
	var state := 0.0
	for i in samples.size():
		state += coeff * (samples[i] - state)
		samples[i] = state


## Crossfade loop ends so loops don't click.
static func _loop_seam(samples: PackedFloat32Array, fade_seconds: float = 0.25) -> void:
	var fade := mini(int(fade_seconds * SAMPLE_RATE), samples.size() / 2)
	for i in fade:
		var t := float(i) / float(fade)
		var tail_index := samples.size() - fade + i
		samples[tail_index] = samples[tail_index] * (1.0 - t) + samples[i] * t


# ------------------------------------------------------------------
# Combat sounds
# ------------------------------------------------------------------

static func _whoosh(variant: int) -> AudioStreamWAV:
	# Filtered noise whose brightness sweeps up then down: the blade
	# cutting air. Variant changes length/pitch per combo direction.
	var seconds: float = [0.32, 0.3, 0.42][variant]
	var samples := _blank(seconds)
	var rng := _rng(1000 + variant * 77)
	var state := 0.0
	var base_coeff: float = [0.32, 0.38, 0.24][variant]
	for i in samples.size():
		var t := float(i) / samples.size()
		var env := sin(PI * pow(t, 0.8))
		var coeff := base_coeff * (0.35 + 1.5 * sin(PI * t))
		state += clampf(coeff, 0.02, 0.95) * (rng.randf_range(-1.0, 1.0) - state)
		samples[i] = state * env * 2.4
	return _make_stream(samples, 0.75)


static func _clang(pitch_scale: float, seconds: float) -> AudioStreamWAV:
	var samples := _blank(seconds)
	var partials := [1244.0, 1875.0, 2630.0, 3520.0, 4690.0]
	var decays := [9.0, 12.0, 16.0, 22.0, 30.0]
	var rng := _rng(4242)
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var value := 0.0
		for p in partials.size():
			value += sin(TAU * partials[p] * pitch_scale * t) \
				* exp(-decays[p] * t) / (p + 1.5)
		if i < 900:
			value += rng.randf_range(-1.0, 1.0) * exp(-float(i) / 220.0) * 0.7
		samples[i] = value
	return _make_stream(samples, 0.8)


static func _hit_flesh() -> AudioStreamWAV:
	var samples := _blank(0.3)
	var rng := _rng(777)
	var state := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var freq := lerpf(150.0, 58.0, clampf(t / 0.22, 0.0, 1.0))
		var thump := sin(TAU * freq * t) * exp(-11.0 * t)
		state += 0.16 * (rng.randf_range(-1.0, 1.0) - state)
		samples[i] = thump * 1.1 + state * exp(-16.0 * t) * 1.6
	return _make_stream(samples, 0.9)


static func _grunt(from_freq: float, to_freq: float, seconds: float) -> AudioStreamWAV:
	var samples := _blank(seconds)
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / samples.size()
		var freq := lerpf(from_freq, to_freq, t)
		phase += TAU * freq / SAMPLE_RATE
		var env := sin(PI * clampf(t * 1.15, 0.0, 1.0))
		samples[i] = (sin(phase) * 0.75 + sin(phase * 2.0) * 0.3
			+ sin(phase * 3.0) * 0.14) * env
	return _make_stream(samples, 0.72)


static func _death_cry(from_freq: float = 540.0, to_freq: float = 70.0,
		seconds: float = 0.75) -> AudioStreamWAV:
	var samples := _blank(seconds)
	var phase := 0.0
	var rng := _rng(31337)
	for i in samples.size():
		var t := float(i) / samples.size()
		var freq := lerpf(from_freq, to_freq, pow(t, 1.4))
		phase += TAU * freq / SAMPLE_RATE
		var env := (1.0 - t) * clampf(t * 14.0, 0.0, 1.0)
		samples[i] = (sin(phase) + sin(phase * 2.0) * 0.4) * env \
			+ rng.randf_range(-1.0, 1.0) * 0.12 * env
	return _make_stream(samples, 0.8)


static func _growl(base_freq: float = 92.0,
		seconds: float = 0.8) -> AudioStreamWAV:
	var samples := _blank(seconds)
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var freq := base_freq + sin(t * 22.0) * base_freq * 0.15
		phase += TAU * freq / SAMPLE_RATE
		var am := 0.65 + 0.35 * sin(TAU * 13.0 * t)
		var env := sin(PI * clampf(t / seconds, 0.0, 1.0))
		var saw := fmod(phase / TAU, 1.0) * 2.0 - 1.0
		samples[i] = (saw * 0.55 + sin(phase) * 0.6) * am * env
	return _make_stream(samples, 0.85)


static func _roar() -> AudioStreamWAV:
	var samples := _blank(1.7)
	var phase := 0.0
	var rng := _rng(666)
	var state := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var glide := clampf(t / 0.35, 0.0, 1.0)
		var freq := lerpf(48.0, 74.0, glide) + sin(t * 17.0) * 6.0
		phase += TAU * freq / SAMPLE_RATE
		var env := clampf(t * 5.0, 0.0, 1.0) * clampf((1.7 - t) / 0.55, 0.0, 1.0)
		var saw := fmod(phase / TAU, 1.0) * 2.0 - 1.0
		state += 0.3 * (rng.randf_range(-1.0, 1.0) - state)
		var raw := saw * 0.8 + sin(phase * 1.5) * 0.55 + state * 0.8
		samples[i] = tanh(raw * 1.7) * env
	return _make_stream(samples, 0.95)


static func _laugh() -> AudioStreamWAV:
	var samples := _blank(1.25)
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var pulse := fmod(t, 0.24)
		var gate := clampf(1.0 - pulse / 0.17, 0.0, 1.0)
		var freq := 138.0 - fmod(t, 0.24) * 130.0
		phase += TAU * freq / SAMPLE_RATE
		var env := clampf((1.25 - t) / 0.3, 0.0, 1.0)
		samples[i] = (sin(phase) * 0.8 + sin(phase * 2.0) * 0.35) * gate * env
	return _make_stream(samples, 0.8)


# ------------------------------------------------------------------
# Movement / horse sounds
# ------------------------------------------------------------------

static func _footstep(surface: int) -> AudioStreamWAV:
	# 0 grass (soft rustle), 1 stone (click + knock), 2 wood (hollow).
	var samples := _blank(0.22)
	var rng := _rng(500 + surface * 131)
	var coeff: float = [0.1, 0.55, 0.3][surface]
	var state := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		state += coeff * (rng.randf_range(-1.0, 1.0) - state)
		var knock_freq: float = [70.0, 190.0, 130.0][surface]
		var knock: float = sin(TAU * knock_freq * t) * exp(-26.0 * t) \
			* [0.35, 0.8, 0.9][surface]
		samples[i] = state * exp(-15.0 * t) * 1.8 + knock
	return _make_stream(samples, 0.62)


static func _jump() -> AudioStreamWAV:
	var samples := _blank(0.24)
	var rng := _rng(909)
	var state := 0.0
	for i in samples.size():
		var t := float(i) / samples.size()
		state += (0.08 + t * 0.3) * (rng.randf_range(-1.0, 1.0) - state)
		samples[i] = state * sin(PI * t) * 1.7
	return _make_stream(samples, 0.5)


static func _land() -> AudioStreamWAV:
	var samples := _blank(0.3)
	var rng := _rng(111)
	var state := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		state += 0.14 * (rng.randf_range(-1.0, 1.0) - state)
		samples[i] = sin(TAU * 66.0 * t) * exp(-13.0 * t) \
			+ state * exp(-11.0 * t) * 1.5
	return _make_stream(samples, 0.85)


static func _hoof() -> AudioStreamWAV:
	# Two-beat knock: clip-clop.
	var samples := _blank(0.3)
	var rng := _rng(2024)
	for beat in 2:
		var start := int(beat * 0.13 * SAMPLE_RATE)
		var state := 0.0
		for i in range(start, samples.size()):
			var t := float(i - start) / SAMPLE_RATE
			state += 0.5 * (rng.randf_range(-1.0, 1.0) - state)
			samples[i] += (sin(TAU * 210.0 * t) * 0.9
				+ state * 1.3) * exp(-30.0 * t)
	return _make_stream(samples, 0.7)


static func _neigh() -> AudioStreamWAV:
	var samples := _blank(1.0)
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var glide := sin(PI * clampf(t / 1.0, 0.0, 1.0))
		var freq := 620.0 + glide * 520.0 + sin(t * 55.0) * 38.0
		phase += TAU * freq / SAMPLE_RATE
		var env := clampf(t * 9.0, 0.0, 1.0) * clampf((1.0 - t) / 0.28, 0.0, 1.0)
		var am := 0.78 + 0.22 * sin(TAU * 27.0 * t)
		samples[i] = (sin(phase) * 0.65 + sin(phase * 2.0) * 0.35
			+ sin(phase * 3.0) * 0.18) * env * am
	return _make_stream(samples, 0.66)


static func _creak(seconds: float, base_freq: float) -> AudioStreamWAV:
	var samples := _blank(seconds)
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var wobble := sin(t * 9.0) * 0.24 + sin(t * 23.0) * 0.1
		var freq := base_freq * (1.0 + wobble) \
			* lerpf(0.8, 1.25, clampf(t / seconds, 0.0, 1.0))
		phase += TAU * freq / SAMPLE_RATE
		var env := sin(PI * clampf(t / seconds, 0.0, 1.0))
		var gate := 0.55 + 0.45 * sin(TAU * 7.0 * t + sin(t * 31.0))
		samples[i] = (sin(phase) + sin(phase * 2.7) * 0.4) * env * gate * 0.6
	return _make_stream(samples, 0.55)


# ------------------------------------------------------------------
# UI sounds
# ------------------------------------------------------------------

static func _blip(freq: float, seconds: float, gain: float) -> AudioStreamWAV:
	var samples := _blank(seconds)
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t / (seconds * 0.4))
		samples[i] = (sin(TAU * freq * t) + sin(TAU * freq * 2.0 * t) * 0.25) * env
	return _make_stream(samples, gain)


static func _arpeggio(freqs: Array, step: float, gain: float) -> AudioStreamWAV:
	var seconds := step * freqs.size() + 0.9
	var samples := _blank(seconds)
	for n in freqs.size():
		var note := pluck(float(freqs[n]), 0.997)
		var data := note.data
		var start := int(n * step * SAMPLE_RATE)
		var frames := mini(data.size() / 2, samples.size() - start)
		for i in frames:
			samples[start + i] += float(data.decode_s16(i * 2)) / 32768.0
	return _make_stream(samples, gain)


static func _coin(pitch_scale: float = 1.0) -> AudioStreamWAV:
	var samples := _blank(0.55)
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var first := sin(TAU * 1568.0 * pitch_scale * t) * exp(-18.0 * t)
		var second := 0.0
		if t > 0.09:
			second = sin(TAU * 2093.0 * pitch_scale * (t - 0.09)) \
				* exp(-9.0 * (t - 0.09))
		samples[i] = first * 0.7 + second
	return _make_stream(samples, 0.6)


static func _board_open() -> AudioStreamWAV:
	var samples := _blank(0.4)
	var rng := _rng(606)
	var state := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		state += 0.24 * (rng.randf_range(-1.0, 1.0) - state)
		var knock: float = sin(TAU * 150.0 * t) * exp(-20.0 * t)
		var paper := state * sin(PI * clampf(t / 0.4, 0.0, 1.0)) * 0.9
		samples[i] = knock + paper
	return _make_stream(samples, 0.7)


static func _intro_whoosh() -> AudioStreamWAV:
	var samples := _blank(1.4)
	var rng := _rng(8080)
	var state := 0.0
	for i in samples.size():
		var t := float(i) / samples.size()
		var coeff := 0.03 + 0.3 * sin(PI * t)
		state += coeff * (rng.randf_range(-1.0, 1.0) - state)
		samples[i] = state * sin(PI * t) * 2.2
	return _make_stream(samples, 0.65)


static func _drum(pitch_scale: float = 1.0,
		seconds: float = 0.55) -> AudioStreamWAV:
	var samples := _blank(seconds)
	var rng := _rng(1212)
	var state := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var freq := lerpf(120.0, 52.0, clampf(t / 0.3, 0.0, 1.0)) * pitch_scale
		state += 0.4 * (rng.randf_range(-1.0, 1.0) - state)
		samples[i] = sin(TAU * freq * t) * exp(-7.5 * t) * 1.25 \
			+ state * exp(-26.0 * t) * 0.8
	return _make_stream(samples, 0.92)


# ------------------------------------------------------------------
# Ambience loops
# ------------------------------------------------------------------

static func _fire_loop(intensity: float) -> AudioStreamWAV:
	var seconds := 4.0
	var samples := _blank(seconds)
	var rng := _rng(1717)
	var brown := 0.0
	for i in samples.size():
		brown = clampf(brown + rng.randf_range(-0.035, 0.035), -0.7, 0.7)
		samples[i] = brown * 0.55 * intensity
	# Random crackle pops.
	for pop in int(90.0 * intensity):
		var start := rng.randi_range(0, samples.size() - 2400)
		var amp := rng.randf_range(0.25, 1.0) * intensity
		var length := rng.randi_range(120, 900)
		for i in length:
			var t := float(i) / SAMPLE_RATE
			samples[start + i] += rng.randf_range(-1.0, 1.0) \
				* exp(-t * 90.0) * amp
	_loop_seam(samples)
	return _make_stream(samples, 0.8, true)


static func _water_loop() -> AudioStreamWAV:
	var samples := _blank(5.0)
	var rng := _rng(2323)
	var state := 0.0
	var slow := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		state += 0.22 * (rng.randf_range(-1.0, 1.0) - state)
		slow += 0.02 * (rng.randf_range(-1.0, 1.0) - slow)
		var lfo := 0.8 + 0.2 * sin(TAU * 0.23 * t)
		samples[i] = (state * 1.15 + slow * 0.9) * lfo
	_loop_seam(samples, 0.5)
	return _make_stream(samples, 0.62, true)


static func _wind_loop() -> AudioStreamWAV:
	var samples := _blank(6.0)
	var rng := _rng(3434)
	var brown := 0.0
	var state := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		brown = clampf(brown + rng.randf_range(-0.028, 0.028), -0.8, 0.8)
		state += 0.05 * (rng.randf_range(-1.0, 1.0) - state)
		var gust := 0.55 + 0.45 * sin(TAU * 0.11 * t + sin(TAU * 0.043 * t) * 2.0)
		samples[i] = (brown * 0.8 + state * 0.7) * gust
	_loop_seam(samples, 0.7)
	return _make_stream(samples, 0.55, true)


static func _crickets_loop() -> AudioStreamWAV:
	var samples := _blank(4.0)
	var rng := _rng(4545)
	for voice in 3:
		var base_freq := 4200.0 + voice * 650.0
		var offset := rng.randf_range(0.0, 0.5)
		for i in samples.size():
			var t := float(i) / SAMPLE_RATE
			var chirp_phase := fmod(t + offset, 0.62)
			var gate := 1.0 if chirp_phase < 0.3 else 0.0
			var pulse := 0.5 + 0.5 * sin(TAU * 38.0 * t)
			samples[i] += sin(TAU * base_freq * t) * gate * pulse * 0.16
	_loop_seam(samples, 0.3)
	return _make_stream(samples, 0.5, true)


static func _bird_chirp(variant: int) -> AudioStreamWAV:
	var samples := _blank(0.85)
	var rng := _rng(5656 + variant * 99)
	var chirps := 3 + variant
	var phase := 0.0
	for c in chirps:
		var start := int((0.06 + c * 0.21) * SAMPLE_RATE)
		var base := rng.randf_range(2600.0, 3600.0)
		var length := int(0.13 * SAMPLE_RATE)
		for i in length:
			var index := start + i
			if index >= samples.size():
				break
			var t := float(i) / length
			var freq := base * (1.0 + 0.35 * sin(PI * t) - 0.18 * t)
			phase += TAU * freq / SAMPLE_RATE
			samples[index] += sin(phase) * sin(PI * t) * 0.8
	return _make_stream(samples, 0.42)


static func _owl() -> AudioStreamWAV:
	var samples := _blank(1.15)
	for hoot in 2:
		var start := int((0.08 + hoot * 0.48) * SAMPLE_RATE)
		var length := int(0.34 * SAMPLE_RATE)
		for i in length:
			var index := start + i
			if index >= samples.size():
				break
			var t := float(i) / SAMPLE_RATE
			var freq := 372.0 - t * 46.0
			var env := sin(PI * clampf(float(i) / length, 0.0, 1.0))
			samples[index] += (sin(TAU * freq * t)
				+ sin(TAU * freq * 2.0 * t) * 0.18) * env
	return _make_stream(samples, 0.5)


## Tavern crowd murmur: layered lowpassed babble voices (formant-ish
## sine clusters with slow random pitch drift) over soft room noise.
static func _tavern_murmur_loop() -> AudioStreamWAV:
	var seconds := 6.0
	var samples := _blank(seconds)
	var rng := _rng(7777)
	var voices: Array = []
	for v in 7:
		voices.append({
			"freq": rng.randf_range(95.0, 210.0),
			"phase": rng.randf_range(0.0, TAU),
			"drift": rng.randf_range(0.4, 1.1),
			"amp": rng.randf_range(0.10, 0.2),
		})
	var room := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var total := 0.0
		for voice in voices:
			var freq: float = voice["freq"] * (1.0 + 0.22
				* sin(TAU * float(voice["drift"]) * t
					+ float(voice["phase"])))
			voice["phase"] = float(voice["phase"]) \
				+ TAU * freq / SAMPLE_RATE
			var gate := 0.55 + 0.45 * sin(TAU * 0.31 * t
				+ float(voice["drift"]) * 9.0)
			total += (sin(float(voice["phase"]))
				+ sin(float(voice["phase"]) * 2.7) * 0.35) \
				* float(voice["amp"]) * gate
		room += 0.03 * (rng.randf_range(-1.0, 1.0) - room)
		samples[i] = total + room * 0.5
	_lowpass(samples, 0.22)
	_loop_seam(samples, 0.6)
	return _make_stream(samples, 0.62, true)


## Three descending gulps.
static func _drink_gulp() -> AudioStreamWAV:
	var samples := _blank(0.75)
	var phase := 0.0
	for gulp in 3:
		var start := int(gulp * 0.22 * SAMPLE_RATE)
		var length := int(0.16 * SAMPLE_RATE)
		for i in length:
			var index := start + i
			if index >= samples.size():
				break
			var t := float(i) / length
			var freq := lerpf(420.0, 190.0, t)
			phase += TAU * freq / SAMPLE_RATE
			samples[index] += sin(phase) * sin(PI * t) * 0.8 \
				+ sin(phase * 2.0) * sin(PI * t) * 0.25
	_lowpass(samples, 0.5)
	return _make_stream(samples, 0.55)


## Short lute phrase (Karplus-style decaying harmonics) for the
## tavern musician corner.
static func _lute_tune() -> AudioStreamWAV:
	var notes := [293.7, 369.9, 440.0, 369.9, 329.6, 293.7, 246.9, 293.7]
	var samples := _blank(2.6)
	for n in notes.size():
		var start := int(n * 0.3 * SAMPLE_RATE)
		var freq: float = notes[n]
		var length := int(0.85 * SAMPLE_RATE)
		for i in length:
			var index := start + i
			if index >= samples.size():
				break
			var t := float(i) / SAMPLE_RATE
			var env := exp(-t * 5.5)
			samples[index] += (sin(TAU * freq * t)
				+ sin(TAU * freq * 2.0 * t) * 0.45
				+ sin(TAU * freq * 3.0 * t) * 0.18) * env * 0.5
	return _make_stream(samples, 0.6)
