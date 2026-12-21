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
##  * BIRDS circling Emberford street + the Dark Castle keep by
##    day, BATS flapping across the Demon Moon disc at night.
##    Two MultiMesh silhouettes total (18 birds / 14 bats, one
##    draw call each, wing flap in the vertex shader, no
##    per-bird nodes). The old per-bird MeshInstances were
##    culled on phone tiers: PerfManager caps MeshInstance
##    visibility range by mesh size (~16 m for a 1 m wing) while
##    the flock circled 30-50 m out, so nobody ever saw them.
##    MultiMeshInstances are exempt from that cap.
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
var _birds: MultiMeshInstance3D      # day flock (village + castle)
var _bats: MultiMeshInstance3D       # night flock (Demon Moon disc)
var _bird_data: Array = []  # [center, radius, angle0, speed, scale, phase]
var _bat_data: Array = []   # [radius, height, angle0, speed, scale, phase]
var _bird_mat: ShaderMaterial
var _bat_mat: ShaderMaterial
var _bat_center := Vector3.ZERO      # lerped anchor on the moon axis
var _bat_center_init: bool = false
var _flock_time: float = 0.0
var _check_timer: float = 0.0
var _time: float = 0.0
var _rng := RandomNumberGenerator.new()
var force_rain: bool = false         # capture/QA hook
var force_lightning: bool = false    # capture/QA hook (hold flash)
var force_birds: bool = false        # capture/QA hook
var force_bats: bool = false         # capture/QA hook
var freeze_flock_time: float = -1.0  # >=0: deterministic flock clock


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


## Viewpoint gust: ash/leaf wisps swirl at the viewpoint
## (replaces legacy weather.gd gust; discovery_manager calls this).
func gust_at(at_pos: Vector3) -> void:
	CombatVFX.wisps(self, to_local(at_pos) + Vector3(0, 1.2, 0),
		Color(0.75, 0.78, 0.85, 0.5), 26, 5.0)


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
	_rain.amount = 50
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
		mesh.radial_segments = 10
		mesh.rings = 4
		mesh.material = mat
		var patch := MeshInstance3D.new()
		patch.name = "MistPlane"
		patch.mesh = mesh
		patch.position = spots[i]
		patch.scale = Vector3(1.25, 0.16, 1.0)
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		patch.visibility_range_end = 65.0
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
# Birds by day / bats by night (2 MultiMesh silhouettes)
# ------------------------------------------------------------------
# One flat top-view silhouette mesh per species (~30 tris), wing
# flap + flap-glide in the vertex shader (per-instance phase via
# INSTANCE_CUSTOM), CPU only writes <=18 instance transforms for
# whichever flock is visible. Sizes are deliberately stylised
# large (2.6-3.8 m wingspans) and the paths sit inside a level
# street view: birds sweep 11-17 m over the Emberford rooftops
# and around the Dark Castle keep; bats circle on the Demon
# Moon axis ~56 m out so they cross the crimson disc as black
# silhouettes. Fog-exempt + unshaded for contrast at any tier.

const BIRD_COUNT := 18   # 12 Emberford + 6 Dark Castle, interleaved
const BAT_COUNT := 14
const BIRD_VISIBLE := [12, 15, 18, 18]  # per quality tier (Low..Ultra)
const BAT_VISIBLE := [9, 11, 14, 14]
# Moon sits at player + (-30, ~78, -165); this is the same axis
# at ~56 m, so the bat circle stays centred on the moon disc
# wherever the player stands (the moon follows the player too).
const BAT_ANCHOR_OFFSET := Vector3(-7.8, 19.2, -55.5) # moon axis at ~56m; +8.4*elevation in _update_flock

const FLOCK_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform float flock_time = 0.0;
uniform float flap_speed = 9.0;
uniform float flap_amp = 0.55;
uniform float half_span = 1.5;
uniform float glide_amount = 1.0;

void vertex() {
	float phase = INSTANCE_CUSTOM.x * 6.28318;
	float span_t = clamp(abs(VERTEX.x) / half_span, 0.0, 1.0);
	// Birds flap in bursts then glide on flat wings; bats
	// (glide_amount 0) flap constantly.
	float glide = mix(1.0, 0.25 + 0.75 * smoothstep(-0.25, 0.75,
		sin(flock_time * 0.42 + phase * 2.7)), glide_amount);
	float flap = sin(flock_time * flap_speed + phase)
		* flap_amp * glide;
	VERTEX.y += flap * pow(span_t, 1.35);
	VERTEX.y -= sin(flock_time * flap_speed + phase) * 0.045
		* (1.0 - span_t) * glide;
	VERTEX.z -= flap * 0.16 * span_t;
}

void fragment() {
	ALBEDO = COLOR.rgb;
}
"""


## Deterministic preview/QA hook: force one flock visible with
## the flock clock frozen at t seconds (positions + wing pose),
## e.g. set_flock_preview("birds", 3.0) / ("bats", 1.5).
func set_flock_preview(mode: String, t: float) -> void:
	force_birds = mode == "birds" or mode == "both"
	force_bats = mode == "bats" or mode == "both"
	freeze_flock_time = t
	_flock_time = t
	_bat_center_init = false  # snap anchor: no lerp history
	_apply_flock_visibility()
	_update_flock(0.0)


func clear_flock_preview() -> void:
	force_birds = false
	force_bats = false
	freeze_flock_time = -1.0
	_apply_flock_visibility()


func _flock_material(flap_speed: float, flap_amp: float,
		half_span: float, glide_amount: float) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = FLOCK_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("flap_speed", flap_speed)
	mat.set_shader_parameter("flap_amp", flap_amp)
	mat.set_shader_parameter("half_span", half_span)
	mat.set_shader_parameter("glide_amount", glide_amount)
	return mat


## Flat silhouette from a half-outline (head centre -> right
## side -> tail centre, [Vector2(x, z), Color] entries, head at
## -z), mirrored and fan-triangulated. Vertex colours carry the
## two-tone read: dark body/tips, paler inner wing.
func _silhouette_mesh(half_outline: Array) -> ArrayMesh:
	var outline: Array = half_outline.duplicate()
	for i in range(half_outline.size() - 1, -1, -1):
		var p: Vector2 = half_outline[i][0]
		if p.x > 0.001:
			outline.append([Vector2(-p.x, p.y), half_outline[i][1]])
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var centre := Vector3(0, 0, 0.02)
	for i in outline.size():
		var a: Array = outline[i]
		var b: Array = outline[(i + 1) % outline.size()]
		verts.append(centre)
		verts.append(Vector3(a[0].x, 0, a[0].y))
		verts.append(Vector3(b[0].x, 0, b[0].y))
		colors.append(a[1])
		colors.append(a[1])
		colors.append(b[1])
		for k in 3:
			normals.append(Vector3.UP)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _bird_mesh() -> ArrayMesh:
	# Raven/gull: 3.0 m span, swept wings, fan tail.
	var body := Color(0.07, 0.07, 0.10)
	var inner := Color(0.40, 0.34, 0.27)
	var mid := Color(0.17, 0.15, 0.17)
	var tip := Color(0.04, 0.04, 0.06)
	return _silhouette_mesh([
		[Vector2(0.0, -0.58), body],    # beak
		[Vector2(0.10, -0.44), body],   # head
		[Vector2(0.14, -0.24), inner],  # shoulder
		[Vector2(0.56, -0.40), inner],  # inner leading edge
		[Vector2(1.06, -0.31), mid],    # outer leading edge
		[Vector2(1.50, -0.04), tip],    # wingtip
		[Vector2(1.13, 0.10), mid],     # trailing notch
		[Vector2(0.73, 0.15), inner],
		[Vector2(0.38, 0.22), inner],
		[Vector2(0.16, 0.38), body],
		[Vector2(0.23, 0.63), body],    # tail fan corner
		[Vector2(0.0, 0.52), body],     # tail centre
	])


func _bat_mesh() -> ArrayMesh:
	# Bat: 2.6 m span, ear spikes, scalloped trailing edge.
	var body := Color(0.025, 0.02, 0.035)
	var inner := Color(0.13, 0.09, 0.13)
	var tip := Color(0.015, 0.012, 0.025)
	return _silhouette_mesh([
		[Vector2(0.0, -0.36), body],    # nose
		[Vector2(0.08, -0.54), body],   # ear spike
		[Vector2(0.15, -0.30), body],   # head side
		[Vector2(0.21, -0.20), inner],  # shoulder
		[Vector2(0.56, -0.46), inner],  # leading edge
		[Vector2(0.96, -0.38), inner],
		[Vector2(1.30, 0.02), tip],     # wingtip
		[Vector2(1.03, 0.14), tip],     # scallop in
		[Vector2(0.89, 0.50), inner],   # finger point
		[Vector2(0.67, 0.24), inner],   # scallop in
		[Vector2(0.53, 0.60), inner],   # finger point
		[Vector2(0.33, 0.30), inner],   # scallop in
		[Vector2(0.21, 0.54), body],
		[Vector2(0.08, 0.74), body],    # tail membrane
		[Vector2(0.0, 0.62), body],
	])


func _make_flock_mmi(flock_name: String, mesh: ArrayMesh,
		mat: ShaderMaterial, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true  # .x = flap phase
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.name = flock_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Instances live far from this node's origin (village, castle,
	# moon axis): one generous AABB, never frustum/range culled.
	# 18 instances x ~30 tris is not worth culling.
	mmi.custom_aabb = AABB(Vector3(-60, -10, -180),
		Vector3(120, 80, 380))
	add_child(mmi)
	return mmi


func _build_flock() -> void:
	_bird_mat = _flock_material(8.5, 0.48, 1.5, 1.0)
	_bat_mat = _flock_material(13.0, 0.42, 1.3, 0.0)
	_birds = _make_flock_mmi("DayBirds", _bird_mesh(), _bird_mat,
		BIRD_COUNT)
	_bats = _make_flock_mmi("MoonBats", _bat_mesh(), _bat_mat,
		BAT_COUNT)
	# Interleaved village/castle (V V C ...) so the Low-tier
	# visible subset still covers both flocks. Phases spread
	# evenly around each circle: some birds are always on the
	# far side, inside a level street view.
	var village_i := 0
	var castle_i := 0
	for i in BIRD_COUNT:
		var castle := i % 3 == 2
		var centre: Vector3
		var radius: float
		var speed: float
		var scale_factor: float
		if castle:
			centre = Vector3(0, 26.0 + _rng.randf_range(-3.5, 4.5),
				-97)
			radius = _rng.randf_range(14.0, 24.0)
			speed = _rng.randf_range(0.30, 0.44)
			scale_factor = _rng.randf_range(1.2, 1.6)
			castle_i += 1
		else:
			centre = Vector3(_rng.randf_range(-3.0, 3.0),
				13.5 + _rng.randf_range(-2.0, 3.5), 138)
			radius = _rng.randf_range(11.0, 20.0)
			speed = _rng.randf_range(0.36, 0.54)
			scale_factor = _rng.randf_range(0.95, 1.3)
			village_i += 1
		if i % 4 == 3:
			speed = -speed  # a few circle the other way
		var slot := float(castle_i if castle else village_i)
		var angle0 := slot * TAU / (6.0 if castle else 12.0) \
			+ _rng.randf_range(-0.25, 0.25)
		_bird_data.append([centre, radius, angle0, speed,
			scale_factor, _rng.randf()])
		_birds.multimesh.set_instance_custom_data(i,
			Color(_bird_data[i][5], 0, 0, 0))
	for i in BAT_COUNT:
		var speed := _rng.randf_range(0.65, 1.15)
		if i % 3 == 2:
			speed = -speed  # bats cross each other, not a parade
		_bat_data.append([_rng.randf_range(3.0, 10.0),
			_rng.randf_range(-3.5, 3.5),
			float(i) * TAU / float(BAT_COUNT)
				+ _rng.randf_range(-0.3, 0.3),
			speed, _rng.randf_range(1.6, 2.1), _rng.randf()])
		_bats.multimesh.set_instance_custom_data(i,
			Color(_bat_data[i][5], 0, 0, 0))
	_apply_flock_visibility()
	_update_flock(0.0)


## Birds by day, bats by night, both through dusk/dawn.
func _apply_flock_visibility() -> void:
	if _birds == null:
		return
	var darkness := _darkness()
	_birds.visible = force_birds or darkness < 0.55
	_bats.visible = force_bats or darkness > 0.35


func _zone_check() -> void:
	_apply_flock_visibility()


## Tangent-heading transform for one circling instance.
func _circle_transform(centre: Vector3, radius: float,
		angle: float, speed: float, scale_factor: float,
		bank: float, pitch: float = 0.0) -> Transform3D:
	var pos := centre + Vector3(cos(angle) * radius, 0,
		sin(angle) * radius)
	var dir_sign := 1.0 if speed >= 0.0 else -1.0
	var vel := Vector3(-sin(angle), 0, cos(angle)) * dir_sign
	var yaw := atan2(-vel.x, -vel.z)
	var basis := Basis.from_euler(Vector3(pitch, yaw, bank * dir_sign)) \
		.scaled(Vector3.ONE * scale_factor)
	return Transform3D(basis, pos)


func _update_flock(delta: float) -> void:
	if freeze_flock_time >= 0.0:
		_flock_time = freeze_flock_time
	else:
		_flock_time += delta
	var t := _flock_time
	if _birds != null and _birds.visible:
		_bird_mat.set_shader_parameter("flock_time", t)
		var mm := _birds.multimesh
		for i in BIRD_COUNT:
			var d: Array = _bird_data[i]
			var centre: Vector3 = d[0]
			centre.y += sin(t * 0.8 + float(d[5]) * TAU) * 1.0
			mm.set_instance_transform(i, _circle_transform(centre,
				float(d[1]), float(d[2]) + t * float(d[3]),
				float(d[3]), float(d[4]), 0.30))
	if _bats != null and _bats.visible:
		_bat_mat.set_shader_parameter("flock_time", t)
		var player := get_tree().get_first_node_in_group("player") \
			as Node3D
		if player != null:
			var elev := 0.0
			var cycle := get_tree().get_first_node_in_group("day_night")
			if cycle != null and cycle.has_method("get_moon_elevation"):
				elev = float(cycle.get_moon_elevation())
			var target := player.global_position + BAT_ANCHOR_OFFSET \
				+ Vector3(0, 8.4 * elev, 0)
			if not _bat_center_init \
					or _bat_center.distance_to(target) > 40.0:
				_bat_center = target
				_bat_center_init = true
			elif delta > 0.0:
				# Gentle lag so bats do not feel glued to the
				# player; the moon axis is forgiving at 56 m.
				_bat_center = _bat_center.lerp(target,
					1.0 - exp(-delta * 1.6))
		var mm := _bats.multimesh
		for i in BAT_COUNT:
			var d: Array = _bat_data[i]
			var phase := float(d[5]) * TAU
			# Erratic: radius + height wobble on top of the circle.
			var radius := float(d[0]) \
				+ sin(t * 0.9 + phase) * 1.8
			var centre := _bat_center + Vector3(0,
				float(d[1]) + sin(t * 2.2 + phase) * 1.1, 0)
			mm.set_instance_transform(i, _circle_transform(centre,
				radius, float(d[2]) + t * float(d[3]),
				float(d[3]), float(d[4]), 0.45, 0.45))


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
	_rain.amount = [30, 55, 90, 140][tier]
	if _birds != null:
		_birds.multimesh.visible_instance_count = BIRD_VISIBLE[tier]
		_bats.multimesh.visible_instance_count = BAT_VISIBLE[tier]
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
