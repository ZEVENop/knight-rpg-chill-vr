extends Node3D
## Weather — ambient valley fog, cliff wind, rain/dust and night
## howls (v0.3.1 secrets pass). Created by SecretsBuilder;
## registers in group "weather_system".
##
## Performance rules: no lights at all; fog is ~14 transparent
## flattened spheres with visibility ranges; ONE rain/dust emitter
## follows the player and only emits in matching zones/weather;
## wind streaks are 2 small emitters that only run near the
## player; every check is throttled to 0.5 s; particle counts and
## fog density scale with Settings quality tier.

const FOG_SPOTS: Array = [
	# River valley + lake (low ground fog).
	[Vector3(-30, 1.6, 58), 16.0], [Vector3(6, 1.4, 58), 18.0],
	[Vector3(38, 1.6, 60), 15.0], [Vector3(-52, 1.5, 58), 15.0],
	# Mushroom forest spores/fog.
	[Vector3(53, 1.8, 96), 17.0], [Vector3(64, 1.6, 106), 13.0],
	# Meadow + waterfall pond mist.
	[Vector3(-14, 1.5, -30), 16.0], [Vector3(31, 1.7, -47), 12.0],
	[Vector3(14, 1.5, -66), 15.0],
	# Gorge chasm mist (south) — denser, sits in the trench.
	[Vector3(-30, 1.6, 194), 20.0], [Vector3(0, 2.0, 194), 20.0],
	[Vector3(30, 1.6, 194), 20.0],
	# Capital / fortress approach.
	[Vector3(0, 1.8, -76), 16.0], [Vector3(-58, 2.6, 18), 13.0],
]

const WIND_SPOTS: Array = [
	Vector3(0, 6.0, 194),    # gorge bridge
	Vector3(56, 5.0, 112),   # Ember Overlook
	Vector3(-75, 4.5, 18),   # Stonepeak Vista
]

var _fog_patches: Array = []  # [MeshInstance3D, base_pos, phase]
var _precip: GPUParticles3D
var _precip_material: ParticleProcessMaterial
var _precip_quad_material: StandardMaterial3D
var _precip_mode: String = ""  # "", "rain", "dust"
var _wind_emitters: Array = []
var _gust_emitter: GPUParticles3D
var _check_timer: float = 0.0
var _howl_timer: float = 28.0
var _time: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("weather_system")
	_rng.seed = 20261221
	_build_fog()
	_build_precip()
	_build_wind()
	_apply_quality()
	Settings.settings_changed.connect(func(_key: String) -> void:
		_apply_quality())


# ------------------------------------------------------------------
# Fog patches
# ------------------------------------------------------------------

func _build_fog() -> void:
	for i in FOG_SPOTS.size():
		var spot: Array = FOG_SPOTS[i]
		var pos: Vector3 = spot[0]
		var radius: float = spot[1]
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.82, 0.86, 0.92, 0.16)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.no_depth_test = false
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0
		mesh.radial_segments = 14
		mesh.rings = 6
		mesh.material = material
		var patch := MeshInstance3D.new()
		patch.name = "FogPatch"
		patch.mesh = mesh
		patch.position = pos
		patch.scale = Vector3(1.25, 0.16, 0.8)
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		patch.visibility_range_end = 130.0
		patch.visibility_range_end_margin = 20.0
		# Alternate patches are quality decor (hidden on Low).
		if i % 2 == 1:
			patch.add_to_group("quality_decor")
			patch.set_meta("tier", 1)
		add_child(patch)
		_fog_patches.append([patch, pos, _rng.randf() * TAU])


# ------------------------------------------------------------------
# Rain / dust (one emitter following the player)
# ------------------------------------------------------------------

func _build_precip() -> void:
	_precip = GPUParticles3D.new()
	_precip.name = "Precipitation"
	_precip.amount = 240
	_precip.lifetime = 1.1
	_precip.emitting = false
	_precip.visibility_aabb = AABB(Vector3(-26, -16, -26), Vector3(52, 32, 52))
	_precip_material = ParticleProcessMaterial.new()
	_precip_material.emission_shape = \
		ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_precip_material.emission_box_extents = Vector3(16, 1, 16)
	_precip_material.direction = Vector3(0.12, -1, 0)
	_precip_material.spread = 4.0
	_precip_material.initial_velocity_min = 13.0
	_precip_material.initial_velocity_max = 17.0
	_precip_material.gravity = Vector3.ZERO
	_precip_material.scale_min = 0.7
	_precip_material.scale_max = 1.3
	_precip.process_material = _precip_material
	var quad := QuadMesh.new()
	quad.size = Vector2(0.035, 0.55)
	_precip_quad_material = StandardMaterial3D.new()
	_precip_quad_material.albedo_color = Color(0.75, 0.85, 1.0, 0.45)
	_precip_quad_material.transparency = \
		BaseMaterial3D.TRANSPARENCY_ALPHA
	_precip_quad_material.shading_mode = \
		BaseMaterial3D.SHADING_MODE_UNSHADED
	_precip_quad_material.billboard_mode = \
		BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = _precip_quad_material
	_precip.draw_pass_1 = quad
	add_child(_precip)


func _set_precip_mode(mode: String) -> void:
	if mode == _precip_mode:
		return
	_precip_mode = mode
	match mode:
		"rain":
			_precip_material.direction = Vector3(0.12, -1, 0)
			_precip_material.initial_velocity_min = 13.0
			_precip_material.initial_velocity_max = 17.0
			_precip_material.emission_box_extents = Vector3(16, 1, 16)
			_precip.lifetime = 1.1
			_precip_quad_material.albedo_color = \
				Color(0.75, 0.85, 1.0, 0.45)
			_precip.emitting = true
		"dust":
			_precip_material.direction = Vector3(1, -0.08, 0.25)
			_precip_material.initial_velocity_min = 1.6
			_precip_material.initial_velocity_max = 3.2
			_precip_material.emission_box_extents = Vector3(14, 2.5, 14)
			_precip.lifetime = 3.2
			_precip_quad_material.albedo_color = \
				Color(0.85, 0.75, 0.55, 0.28)
			_precip.emitting = true
		_:
			_precip.emitting = false


## Zone/time weather policy: rain showers drift through on a
## ~7-minute cycle and favour wet zones (river, lake, mushroom
## forest); dry meadow/capital days get drifting dust instead.
func _weather_mode_for(pos: Vector3) -> String:
	var wet_zone := absf(pos.z - 58.0) < 16.0 \
		or pos.distance_to(Vector3(-52, 0, 58)) < 22.0 \
		or (pos.x > 30.0 and pos.z > 70.0 and pos.z < 122.0) \
		or pos.distance_to(Vector3(31, 0, -47)) < 18.0
	var cycle := fmod(Time.get_ticks_msec() / 1000.0, 420.0)
	var shower := cycle < 100.0
	if shower and wet_zone:
		return "rain"
	if shower and cycle < 45.0:
		return "rain"  # brief shower core passes everywhere
	var cycle_node := get_tree().get_first_node_in_group("day_night")
	var darkness := 0.0
	if cycle_node != null and cycle_node.has_method("darkness_factor"):
		darkness = cycle_node.darkness_factor()
	var dry_zone := (pos.z < 30.0 and pos.z > -84.0) \
		or pos.z > 176.0  # meadow/capital/gorge south
	if dry_zone and darkness < 0.35 and not wet_zone:
		return "dust"
	return ""


# ------------------------------------------------------------------
# Cliff wind streaks + viewpoint gust
# ------------------------------------------------------------------

func _make_streak_emitter(emitter_name: String, pos: Vector3,
		amount: int) -> GPUParticles3D:
	var emitter := GPUParticles3D.new()
	emitter.name = emitter_name
	emitter.position = pos
	emitter.amount = amount
	emitter.lifetime = 1.6
	emitter.emitting = false
	emitter.visibility_aabb = AABB(Vector3(-24, -10, -24), Vector3(48, 20, 48))
	var material := ParticleProcessMaterial.new()
	material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	material.emission_box_extents = Vector3(10, 2.2, 10)
	material.direction = Vector3(1, 0.05, 0.3)
	material.spread = 7.0
	material.initial_velocity_min = 7.0
	material.initial_velocity_max = 12.0
	material.gravity = Vector3.ZERO
	emitter.process_material = material
	var quad := QuadMesh.new()
	quad.size = Vector2(1.5, 0.045)
	var quad_material := StandardMaterial3D.new()
	quad_material.albedo_color = Color(0.92, 0.95, 1.0, 0.30)
	quad_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = quad_material
	emitter.draw_pass_1 = quad
	add_child(emitter)
	return emitter


func _build_wind() -> void:
	for i in WIND_SPOTS.size():
		_wind_emitters.append(_make_streak_emitter(
			"CliffWind%d" % i, WIND_SPOTS[i], 42))
	_gust_emitter = _make_streak_emitter(
		"ViewpointGust", Vector3.ZERO, 70)
	_gust_emitter.one_shot = true
	_gust_emitter.explosiveness = 0.85


## Viewpoint unlock gust: one burst of wind streaks at the spot.
func gust_at(pos: Vector3) -> void:
	_gust_emitter.global_position = pos + Vector3(0, 1.6, 0)
	_gust_emitter.restart()


# ------------------------------------------------------------------
# Quality scaling + throttled updates
# ------------------------------------------------------------------

func _apply_quality() -> void:
	var tier := Settings.effective_tier()
	var scale_factor: float = [0.35, 0.6, 1.0, 1.3][tier]
	_precip.amount = int(240.0 * scale_factor)
	for emitter in _wind_emitters:
		emitter.amount = int(42.0 * scale_factor)
	_gust_emitter.amount = int(70.0 * scale_factor)


func _process(delta: float) -> void:
	_time += delta
	# Fog drift is cheap (14 nodes) but skip when far from player.
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		for entry in _fog_patches:
			var patch: MeshInstance3D = entry[0]
			if not patch.visible:
				continue
			var base: Vector3 = entry[1]
			if player.global_position.distance_squared_to(base) \
					> 150.0 * 150.0:
				continue
			patch.position.x = base.x + sin(_time * 0.05 + entry[2]) * 3.0
			patch.position.z = base.z + cos(_time * 0.04 + entry[2]) * 2.0
	_check_timer -= delta
	if _check_timer > 0.0:
		return
	_check_timer = 0.5
	if player == null or GameState.controls_locked:
		_set_precip_mode("")
		return
	var pos: Vector3 = player.global_position
	_precip.global_position = pos + Vector3(0, 13, 0)
	_set_precip_mode(_weather_mode_for(pos))
	# Wind streaks only where the player can see them; positional
	# wind loop volume rises at altitude / on the gorge bridge.
	var near_wind := false
	for i in _wind_emitters.size():
		var emitter: GPUParticles3D = _wind_emitters[i]
		var near: bool = pos.distance_to(WIND_SPOTS[i]) < 48.0
		emitter.emitting = near
		near_wind = near_wind or near
	if near_wind or pos.y > 5.0:
		AudioManager.add_positional_loop("cliff_wind", "wind_loop",
			pos + Vector3(6, 2, 0), -13.0, 30.0)
	_maybe_howl(delta, pos)


## Distant creature howls on Mission nights, never in safe zones
## or Chill Mode. Uses existing synth growl/owl voices at low
## volume from a random direction — no new audio assets.
func _maybe_howl(delta: float, player_pos: Vector3) -> void:
	_howl_timer -= 0.5  # called on the 0.5 s throttle
	if _howl_timer > 0.0:
		return
	_howl_timer = _rng.randf_range(35.0, 75.0)
	if GameState.is_chill() or not GameState.session_started:
		return
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle == null or not cycle.has_method("darkness_factor"):
		return
	if cycle.darkness_factor() < 0.45:
		return
	if ProgressManager.is_safe_position(player_pos):
		return
	var angle := _rng.randf() * TAU
	var at := player_pos + Vector3(cos(angle) * 30.0, 1.5,
		sin(angle) * 30.0)
	var sound := "brute_growl" if _rng.randf() < 0.6 else "owl"
	AudioManager.play_sfx_3d(sound, at, -17.0, 0.16)
