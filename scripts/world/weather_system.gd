class_name WeatherSystem
extends Node3D
## WeatherSystem — v0.3.1 weather pass (hosted by LandmarksBuilder).
## Complements the existing secrets Weather (fog patches/wind/dust):
## this layer adds reference-frame weather only —
##  * gentle RAIN streaks in the Mushroom/Dark Forest + fortress road
##    at night (one emitter following the player, zone-gated),
##  * periodic LIGHTNING flash (brief directional-light pulse, no
##    shadow) + synthesized THUNDER on Mission nights,
##  * drifting MIST planes over the forest road / portal woods,
##  * BIRDS circling by day, BATS flapping near the Demon Moon at
##    night (simple two-triangle silhouettes, 7-9 nodes total).
##
## Perf: every check throttled (0.5 s zones, timers for lightning),
## particle counts + flock size quality-scaled, emitters emit only in
## zone, rain sound is one looping player faded by zone, zero lights
## except the lightning directional (energy 0 except ~0.18 s flash),
## no per-frame allocations.

const RAIN_ZONES: Array = [
	# [center, radius] — Mushroom Forest, dark forest road, portal woods
	[Vector3(53, 0, 96), 27.0],
	[Vector3(0, 0, -56), 30.0],
	[Vector3(-18, 0, -62), 20.0],
]

var _rain: GPUParticles3D
var _rain_mat: ParticleProcessMaterial
var _rain_sound: AudioStreamPlayer
var _rain_amount: float = 0.0        # 0..1 fade
var _flash_light: DirectionalLight3D
var _flash_timer: float = -1.0       # >=0 while flashing
var _flash_pattern: Array = []       # [time_offset, energy] strikes
var _lightning_cooldown: float = 14.0
var _thunder: AudioStreamPlayer
var _mist: Array = []                # [MeshInstance3D, base_pos, phase, speed]
var _flock: Array = []               # bird/bat Node3D roots
var _flock_wings: Array = []         # [wing_l, wing_r, phase]
var _flock_center := Vector3(0, 26, 120)
var _is_night: bool = false
var _check_timer: float = 0.0
var _time: float = 0.0
var _rng := RandomNumberGenerator.new()
var force_rain: bool = false         # capture/QA hook
var force_lightning: bool = false    # capture/QA hook (hold flash)


func _ready() -> void:
	_rng.seed = 20261223
	add_to_group("weather_system_v2")
	_build_rain()
	_build_lightning()
	_build_mist()
	_build_flock()
	_apply_quality()
	Settings.settings_changed.connect(func(_k: String) -> void:
		_apply_quality())


func _process(delta: float) -> void:
	_time += delta
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = 0.5
		_zone_check()
	_update_rain(delta)
	_update_lightning(delta)
	_update_mist()
	_update_flock(delta)


# ------------------------------------------------------------------
# Rain
# ------------------------------------------------------------------

func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.name = "ForestRain"
	_rain.amount = 420
	_rain.lifetime = 0.85
	_rain.local_coords = false
	_rain.visibility_aabb = AABB(Vector3(-16, -14, -16), Vector3(32, 30, 32))
	_rain_mat = ParticleProcessMaterial.new()
	_rain_mat.direction = Vector3(0.12, -1, 0.05).normalized()
	_rain_mat.spread = 3.0
	_rain_mat.initial_velocity_min = 13.0
	_rain_mat.initial_velocity_max = 17.0
	_rain_mat.gravity = Vector3.ZERO
	_rain_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_mat.emission_box_extents = Vector3(13, 0.5, 13)
	_rain.process_material = _rain_mat
	# Streak quad: tall thin, pale blue, unshaded.
	var quad := QuadMesh.new()
	quad.size = Vector2(0.035, 0.62)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(0.72, 0.82, 1.0, 0.5)
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = qmat
	_rain.draw_pass_1 = quad
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.emitting = false
	add_child(_rain)
	_rain_sound = AudioStreamPlayer.new()
	_rain_sound.name = "RainSound"
	_rain_sound.stream = _noise_loop(0.32, 900.0)
	_rain_sound.volume_db = -60.0
	add_child(_rain_sound)
	_rain_sound.play()


func _in_rain_zone(pos: Vector3) -> bool:
	for zone in RAIN_ZONES:
		var center: Vector3 = zone[0]
		if Vector2(pos.x - center.x, pos.z - center.z).length() \
				<= float(zone[1]):
			return true
	return false


func _update_rain(delta: float) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	# Rain follows above the player; fades in/out by zone + darkness
	# (gentle daytime drizzle in mushroom forest, heavier at night).
	_rain.global_position = player.global_position + Vector3(0, 11, 0)
	var target := 0.0
	if force_rain or (_in_rain_zone(player.global_position)
			and GameState.session_started):
		target = 0.45 + 0.55 * _darkness()
	_rain_amount = move_toward(_rain_amount, target, delta * 0.35)
	_rain.emitting = _rain_amount > 0.03
	_rain.amount_ratio = clampf(_rain_amount, 0.0, 1.0)
	_rain_sound.volume_db = lerpf(-60.0, -19.0, _rain_amount) \
		if _rain_amount > 0.03 else -60.0


# ------------------------------------------------------------------
# Lightning + thunder (Mission nights; rare + gentle in Chill)
# ------------------------------------------------------------------

func _build_lightning() -> void:
	_flash_light = DirectionalLight3D.new()
	_flash_light.name = "LightningFlash"
	_flash_light.light_color = Color(0.82, 0.88, 1.0)
	_flash_light.light_energy = 0.0
	_flash_light.shadow_enabled = false
	_flash_light.rotation_degrees = Vector3(-58, -24, 0)
	add_child(_flash_light)
	_thunder = AudioStreamPlayer.new()
	_thunder.name = "Thunder"
	_thunder.stream = _thunder_stream()
	_thunder.volume_db = -7.0
	add_child(_thunder)


func strike_lightning() -> void:
	## Public QA/gameplay hook: double-strike flash + delayed thunder.
	_flash_timer = 0.0
	_flash_pattern = [[0.0, 2.6], [0.09, 0.4], [0.17, 3.4], [0.30, 0.0]]
	_thunder.play()


func _update_lightning(delta: float) -> void:
	if force_lightning:
		_flash_light.light_energy = 2.4
		return
	if _flash_timer >= 0.0:
		_flash_timer += delta
		var energy := 0.0
		for strike in _flash_pattern:
			if _flash_timer >= float(strike[0]):
				energy = float(strike[1])
		_flash_light.light_energy = energy
		if _flash_timer > 0.42:
			_flash_timer = -1.0
			_flash_light.light_energy = 0.0
		return
	_lightning_cooldown -= delta
	if _lightning_cooldown > 0.0:
		return
	# Only storm at night; Mission storms often, Chill rarely/softly.
	var darkness := _darkness()
	if darkness < 0.45 or not GameState.session_started:
		_lightning_cooldown = 6.0
		return
	strike_lightning()
	_lightning_cooldown = _rng.randf_range(16.0, 34.0) \
		if not GameState.is_chill() else _rng.randf_range(45.0, 80.0)


# ------------------------------------------------------------------
# Drifting mist planes
# ------------------------------------------------------------------

func _build_mist() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.74, 0.80, 0.94, 0.07)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var spots := [Vector3(0, 1.5, -48), Vector3(-8, 1.8, -64),
		Vector3(10, 1.4, -72), Vector3(44, 1.6, 104), Vector3(60, 1.5, 88),
		Vector3(0, 1.6, 40), Vector3(-18, 1.7, -58), Vector3(24, 1.5, -78)]
	for i in spots.size():
		var mesh := SphereMesh.new()
		mesh.radius = 9.0 + (i % 3) * 2.5
		mesh.height = mesh.radius * 2.0
		mesh.radial_segments = 14
		mesh.rings = 6
		mesh.material = mat
		var patch := MeshInstance3D.new()
		patch.name = "MistPlane"
		patch.mesh = mesh
		patch.position = spots[i]
		patch.scale = Vector3(1.25, 0.16, 1.0)
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		patch.visibility_range_end = 95.0
		patch.visibility_range_end_margin = 15.0
		add_child(patch)
		_mist.append([patch, spots[i], _rng.randf_range(0.0, TAU),
			_rng.randf_range(0.5, 1.0)])


func _update_mist() -> void:
	# Slow drift; mist thickens at night (scale pulse, no allocs).
	var thick := 0.75 + 0.55 * _darkness()
	for entry in _mist:
		var patch := entry[0] as MeshInstance3D
		var base: Vector3 = entry[1]
		var phase: float = entry[2]
		var speed: float = entry[3]
		patch.position = base + Vector3(
			sin(_time * 0.07 * speed + phase) * 4.5, 0,
			cos(_time * 0.05 * speed + phase) * 3.0)
		patch.scale = Vector3(1.25 * thick, 0.16 * thick, thick)


# ------------------------------------------------------------------
# Birds by day / bats by night
# ------------------------------------------------------------------

func _build_flock() -> void:
	var bird_mat := PixelMaterials.flat(Color(0.16, 0.15, 0.20))
	for i in 9:
		var bird := Node3D.new()
		bird.name = "SkyBird"
		add_child(bird)
		# Body capsule + two flapping wing quads (silhouette).
		var body_mesh := CapsuleMesh.new()
		body_mesh.radius = 0.13
		body_mesh.height = 0.72
		body_mesh.radial_segments = 8
		body_mesh.material = bird_mat
		var body := MeshInstance3D.new()
		body.mesh = body_mesh
		body.rotation_degrees = Vector3(90, 0, 0)
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.visibility_range_end = 190.0
		bird.add_child(body)
		var wings: Array = []
		for side in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(side * 0.1, 0.05, 0)
			bird.add_child(pivot)
			var wing_mesh := QuadMesh.new()
			wing_mesh.size = Vector2(1.05, 0.42)
			var wmat := StandardMaterial3D.new()
			wmat.albedo_color = Color(0.13, 0.12, 0.18)
			wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
			wing_mesh.material = wmat
			var wing := MeshInstance3D.new()
			wing.mesh = wing_mesh
			wing.position = Vector3(side * 0.55, 0, 0.05)
			wing.rotation_degrees = Vector3(-90, 0, 0)
			wing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wing.visibility_range_end = 190.0
			pivot.add_child(wing)
			wings.append(pivot)
		_flock.append(bird)
		_flock_wings.append([wings[0], wings[1], _rng.randf_range(0.0, TAU),
			_rng.randf_range(13.0, 30.0), _rng.randf_range(0.0, TAU),
			_rng.randf_range(0.10, 0.17)])


func _zone_check() -> void:
	var darkness := _darkness()
	var night := darkness > 0.45
	if night != _is_night:
		_is_night = night
		# Bats shrink + darken; birds stay pale-dark silhouettes.
		for bird in _flock:
			(bird as Node3D).scale = Vector3.ONE * (0.72 if night else 1.0)
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		# Flock circles ahead/above the player; at night it drifts
		# north toward the Demon Moon so bats cross the moon disc.
		var anchor := player.global_position
		_flock_center = anchor + (Vector3(0, 30, -55) if _is_night
			else Vector3(6, 24, -18))


func _update_flock(delta: float) -> void:
	var flap_speed := 13.0 if _is_night else 8.5
	for i in _flock.size():
		var bird := _flock[i] as Node3D
		var data: Array = _flock_wings[i]
		var phase: float = data[2]
		var radius: float = data[3]
		var angle: float = data[4] + _time * float(data[5]) \
			* (1.35 if _is_night else 1.0)
		var bob := sin(_time * 1.7 + phase) * 1.6
		bird.position = _flock_center + Vector3(cos(angle) * radius,
			bob + float(i % 3) * 1.4, sin(angle) * radius)
		bird.rotation.y = -angle
		var flap := sin(_time * flap_speed + phase) * 0.85
		(data[0] as Node3D).rotation.z = flap
		(data[1] as Node3D).rotation.z = -flap


# ------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------

func _darkness() -> float:
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle != null and cycle.has_method("darkness_factor"):
		return float(cycle.darkness_factor())
	return 0.0


func _apply_quality() -> void:
	var tier := Settings.effective_tier()
	_rain.amount = [140, 260, 420, 560][tier]
	var flock_visible: int = [4, 6, 9, 9][tier]
	for i in _flock.size():
		(_flock[i] as Node3D).visible = i < flock_visible
	for i in _mist.size():
		(_mist[i][0] as MeshInstance3D).visible = tier > 0 or i % 2 == 0


func _noise_loop(lowpass_mix: float, _cutoff: float) -> AudioStreamWAV:
	## Filtered-noise rain loop (2 s, seamless-ish via crossfade ends).
	var rate := 22050
	var frames := rate * 2
	var data := PackedByteArray()
	data.resize(frames * 2)
	var state := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var samples := PackedFloat32Array()
	samples.resize(frames)
	for i in frames:
		var white := rng.randf_range(-1.0, 1.0)
		state = lerpf(state, white, lowpass_mix)
		samples[i] = state * 0.55 + white * 0.10
	var fade := rate / 4
	for i in fade:
		var w := float(i) / float(fade)
		samples[i] = lerpf(samples[frames - fade + i], samples[i], w)
	for i in frames:
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 11000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = frames
	return stream


func _thunder_stream() -> AudioStreamWAV:
	## Deep rolling thunder: brown noise, slow attack, long decay.
	var rate := 22050
	var frames := int(rate * 3.2)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var state := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in frames:
		var t := float(i) / rate
		var white := rng.randf_range(-1.0, 1.0)
		state = lerpf(state, white, 0.045)
		var crack := white * 0.35 * exp(-t * 9.0)
		var env := clampf(t / 0.16, 0.0, 1.0) * exp(-t * 0.85)
		var v := (state * 2.6 + crack) * env
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 15000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream
