class_name DayNightCycle
extends Node3D
## DayNightCycle — guaranteed day -> sunset -> night -> dawn.
##
## A full cycle defaults to 7 real minutes (Settings day_speed
## scales it: slow/normal/fast), starting at 15:00, so sunset and
## the Demon Moon arrive within about a minute of play. The sun
## sets through orange dusk, then a huge crimson grinning Demon
## Moon looms in the northern sky over the village/castle, stars
## and a purple cosmic nebula fade in, windows/lamps/torches glow
## stronger (via ArtBuilder.set_night_glow), and dawn returns.
## Runs in both Mission and Chill Mode; campfire rest and
## save/load drive it through set_time_hours().
##
## The moon/stars/sky are fog-exempt and the moon follows the
## player's x/z at a fixed northern offset, so it can never be
## fogged out or left behind (the old fixed moon sat ~460 m from
## spawn under exponential fog and was ~86% invisible).

signal time_changed(hours: float)

@export var day_length_seconds: float = 420.0
@export var start_hour: float = 15.0
@export var sun_path: NodePath = NodePath("Sun")
@export var environment_path: NodePath = NodePath("WorldEnvironment")

var time_hours: float = 15.0

var _sun: DirectionalLight3D
var _moon_light: DirectionalLight3D
var _moon_mesh: MeshInstance3D
var _halo_material: ShaderMaterial
var _stars: MultiMeshInstance3D
var _star_material: StandardMaterial3D
var _environment: WorldEnvironment
var _sky_material: ShaderMaterial
var _applied_hour: float = -1.0
var _darkness: float = 0.0
var _moon_elevation: float = 0.0
var _glow_applied_darkness: float = -1.0
var _player: Node3D

const SKY_SHADER := """
shader_type sky;

uniform float daylight : hint_range(0.0, 1.0) = 1.0;
uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform float dusk : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);

float hash13(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

void sky() {
	vec3 dir = EYEDIR;
	float h = clamp(dir.y, -1.0, 1.0);
	vec3 day_top = vec3(0.30, 0.40, 0.54);
	vec3 day_hor = vec3(0.63, 0.64, 0.59);
	vec3 night_top = vec3(0.028, 0.010, 0.10);
	vec3 night_hor = vec3(0.13, 0.04, 0.23);
	vec3 top = mix(night_top, day_top, daylight);
	vec3 hor = mix(night_hor, day_hor, daylight);
	hor = mix(hor, vec3(0.99, 0.50, 0.26), dusk * 0.78);
	top = mix(top, vec3(0.44, 0.20, 0.56), dusk * 0.5);
	float t = pow(clamp(1.0 - max(h, 0.0), 0.0, 1.0), 1.6);
	vec3 col = mix(top, hor, t);
	col = mix(col, hor * 0.45, smoothstep(0.0, -0.25, h));
	// Swirling purple/indigo nebula, only after dark.
	float swirl = sin(dir.x * 6.0 + TIME * 0.05
			+ sin(dir.y * 9.0 + dir.z * 5.0) * 1.8)
		* sin(dir.z * 7.0 - TIME * 0.04 + sin(dir.x * 8.0) * 1.5);
	float neb = smoothstep(0.1, 0.95, swirl * 0.5 + 0.5)
		* smoothstep(-0.05, 0.45, h);
	col += (vec3(0.28, 0.08, 0.54) * neb * 0.12
		+ vec3(0.72, 0.12, 0.30) * pow(neb, 3.0) * 0.18) * darkness;
	// Crimson glow in the north where the Demon Moon looms.
	vec2 flat_dir = normalize(dir.xz + vec2(0.0001));
	float north = pow(clamp(dot(flat_dir, vec2(-0.18, -0.98)),
		0.0, 1.0), 3.0);
	float moon_glow = north * smoothstep(-0.1, 0.3, h)
		* (1.0 - smoothstep(0.3, 0.95, h));
	col += vec3(0.88, 0.13, 0.20) * moon_glow * darkness * 0.19;
	// Sun disc + warm halo (strongest at sunset/sunrise).
	float s = clamp(dot(dir, normalize(sun_dir)), 0.0, 1.0);
	col += vec3(1.0, 0.55, 0.25) * pow(s, 16.0) * (0.2 + dusk * 0.95);
	col += vec3(1.0, 0.85, 0.55) * pow(s, 320.0) * 2.2
		* clamp(daylight + dusk, 0.0, 1.0);
	// Twinkling shader stars on top of the MultiMesh star dome.
	vec3 cell = floor(dir * 240.0);
	float star = step(0.9986, hash13(cell)) * darkness
		* smoothstep(0.02, 0.3, h);
	col += vec3(star) * (0.75 + 0.25 * sin(TIME * 3.0
		+ hash13(cell + 1.0) * 40.0));
	COLOR = col;
}
"""

const HALO_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled,
	fog_disabled;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float glow = pow(clamp(1.0 - d, 0.0, 1.0), 2.4);
	ALBEDO = mix(vec3(0.55, 0.05, 0.35), vec3(1.0, 0.16, 0.14),
		pow(clamp(1.0 - d, 0.0, 1.0), 1.5));
	ALPHA = glow * 0.34 * intensity;
}
"""


func _ready() -> void:
	add_to_group("day_night")
	_sun = get_node_or_null(sun_path) as DirectionalLight3D
	_environment = get_node_or_null(environment_path) as WorldEnvironment
	_setup_environment()
	_build_moon_and_stars()
	time_hours = start_hour
	_apply(true)
	_update_moon_transform()


## The scene Environment used background_mode=Color, so the sky
## material never displayed. Force sky background + our shader.
func _setup_environment() -> void:
	if _environment == null:
		return
	if _environment.environment == null:
		_environment.environment = Environment.new()
	var env := _environment.environment
	env.background_mode = Environment.BG_SKY
	if env.sky == null:
		env.sky = Sky.new()
	_sky_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = SKY_SHADER
	_sky_material.shader = shader
	env.sky.sky_material = _sky_material
	env.sky.process_mode = Sky.PROCESS_MODE_AUTOMATIC
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	# Sky contribution to reflections/ambient stays cheap and the
	# fog no longer swallows the whole kingdom at night.
	env.fog_sun_scatter = 0.25


func _fogless(color: Color, emission: Color = Color.BLACK,
		energy: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.disable_fog = true
	if energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = energy
	return mat


func _build_moon_and_stars() -> void:
	_moon_light = DirectionalLight3D.new()
	_moon_light.name = "MoonLight"
	_moon_light.light_color = Color(0.95, 0.46, 0.54)
	_moon_light.light_energy = 0.0
	_moon_light.shadow_enabled = false
	add_child(_moon_light)

	_moon_mesh = MeshInstance3D.new()
	_moon_mesh.name = "DemonMoon"
	var moon_sphere := SphereMesh.new()
	moon_sphere.radius = 23.0
	moon_sphere.height = 46.0
	moon_sphere.radial_segments = 28
	moon_sphere.rings = 18
	moon_sphere.material = _fogless(Color(0.92, 0.17, 0.15),
		Color(0.98, 0.22, 0.17), 1.5)
	_moon_mesh.mesh = moon_sphere
	_moon_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_moon_mesh.custom_aabb = AABB(Vector3(-90, -90, -90), Vector3(180, 180, 180))
	add_child(_moon_mesh)
	_build_halo()
	_build_demon_moon_face()

	# Star dome: one MultiMesh draw call, alpha driven by darkness.
	# Follows the player like the moon; fog-exempt so stars show.
	_star_material = _fogless(Color(1, 1, 1, 0), Color.WHITE, 1.8)
	_star_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 0.6
	star_mesh.height = 1.2
	star_mesh.radial_segments = 6
	star_mesh.rings = 4
	star_mesh.material = _star_material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = star_mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	multimesh.instance_count = 650
	for i in 650:
		var azimuth := rng.randf_range(0.0, TAU)
		var elevation := asin(rng.randf_range(0.05, 1.0))
		var radius := 330.0
		var pos := Vector3(
			cos(elevation) * cos(azimuth) * radius,
			sin(elevation) * radius,
			cos(elevation) * sin(azimuth) * radius)
		var scale_factor := rng.randf_range(0.5, 1.5)
		multimesh.set_instance_transform(i, Transform3D(
			Basis().scaled(Vector3.ONE * scale_factor), pos))
	_stars = MultiMeshInstance3D.new()
	_stars.name = "Stars"
	_stars.multimesh = multimesh
	_stars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stars.custom_aabb = AABB(Vector3(-360, -40, -360), Vector3(720, 420, 720))
	add_child(_stars)


## Crimson/purple glow halo billboard behind the moon disc.
func _build_halo() -> void:
	var halo := MeshInstance3D.new()
	halo.name = "MoonHalo"
	var quad := QuadMesh.new()
	quad.size = Vector2(185, 185)
	_halo_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = HALO_SHADER
	_halo_material.shader = shader
	_halo_material.render_priority = -1
	quad.material = _halo_material
	halo.mesh = quad
	halo.position = Vector3(0, 0, 8)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.custom_aabb = AABB(Vector3(-100, -100, -10), Vector3(200, 200, 20))
	_moon_mesh.add_child(halo)


func _face_part(parent: Node3D, mesh: Mesh, pos: Vector3,
		scale: Vector3 = Vector3.ONE,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = pos
	part.scale = scale
	part.rotation = rot
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.custom_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))
	parent.add_child(part)
	return part


## Sculpted grinning face + fiery rays on the Demon Blood Moon.
## Face features sit on the -Z face of the moon sphere; the moon
## is oriented so -Z always points at the player.
func _build_demon_moon_face() -> void:
	var dark := _fogless(Color(0.14, 0.015, 0.045))
	var glow := _fogless(Color(1.0, 0.74, 0.26),
		Color(1.0, 0.56, 0.15), 2.4)
	var tooth := _fogless(Color(1.0, 0.92, 0.72),
		Color(1.0, 0.85, 0.5), 0.7)
	var flame := _fogless(Color(1.0, 0.42, 0.10),
		Color(1.0, 0.32, 0.06), 2.0)
	var crater := _fogless(Color(0.62, 0.08, 0.10),
		Color(0.7, 0.1, 0.1), 0.8)
	# Craters for texture, kept clear of the face.
	for spec in [[-15.0, 12.0, 3.6], [16.0, 10.0, 2.8],
			[-17.0, -6.0, 2.6], [15.0, -13.0, 3.2],
			[3.0, 17.0, 2.4]]:
		var cx: float = spec[0]
		var cy: float = spec[1]
		var cz := -sqrt(maxf(23.0 * 23.0 - cx * cx - cy * cy, 1.0))
		var crater_mesh := SphereMesh.new()
		crater_mesh.radius = spec[2]
		crater_mesh.height = spec[2] * 2.0
		crater_mesh.material = crater
		_face_part(_moon_mesh, crater_mesh, Vector3(cx, cy, cz + 0.6),
			Vector3(1, 1, 0.35))
	for side in [-1.0, 1.0]:
		# Angry slanted glowing eyes with dark pupils.
		var eye_mesh := SphereMesh.new()
		eye_mesh.radius = 3.3
		eye_mesh.height = 6.6
		eye_mesh.material = glow
		_face_part(_moon_mesh, eye_mesh, Vector3(side * 8.0, 5.0, -20.6),
			Vector3(1.45, 0.72, 0.4),
			Vector3(0, 0, side * deg_to_rad(-20)))
		var pupil_mesh := SphereMesh.new()
		pupil_mesh.radius = 1.15
		pupil_mesh.height = 2.3
		pupil_mesh.material = dark
		_face_part(_moon_mesh, pupil_mesh,
			Vector3(side * 6.9, 4.7, -22.2), Vector3(0.75, 1.25, 0.4))
		# Heavy angled brows.
		var brow_mesh := CapsuleMesh.new()
		brow_mesh.radius = 1.45
		brow_mesh.height = 10.5
		brow_mesh.material = dark
		_face_part(_moon_mesh, brow_mesh, Vector3(side * 8.4, 9.8, -20.4),
			Vector3.ONE,
			Vector3(0, 0, deg_to_rad(90) + side * deg_to_rad(27)))
		# Nostrils.
		var nose_mesh := SphereMesh.new()
		nose_mesh.radius = 0.95
		nose_mesh.height = 1.9
		nose_mesh.material = dark
		_face_part(_moon_mesh, nose_mesh, Vector3(side * 1.9, 0.4, -22.6),
			Vector3(1, 0.8, 0.4))
	# Wide grinning mouth: dark arc segments following a grin curve,
	# pale teeth hanging from the top edge, long fangs at the ends.
	for i in 11:
		var fx := -13.0 + i * 2.6
		var fy := -7.4 + pow(absf(fx) / 13.0, 2.0) * 5.2
		var fz := -sqrt(maxf(23.0 * 23.0 - fx * fx - fy * fy, 1.0))
		var slope := atan2(2.0 * 5.2 * fx / 169.0, 1.0)
		var mouth_mesh := BoxMesh.new()
		mouth_mesh.size = Vector3(3.3, 3.1, 1.2)
		mouth_mesh.material = dark
		_face_part(_moon_mesh, mouth_mesh, Vector3(fx, fy, fz + 0.4),
			Vector3.ONE, Vector3(0, 0, slope))
		if i > 0 and i < 10:
			var tooth_mesh := BoxMesh.new()
			tooth_mesh.size = Vector3(1.8, 2.7, 0.9)
			tooth_mesh.material = tooth
			_face_part(_moon_mesh, tooth_mesh,
				Vector3(fx, fy - 0.5, fz - 0.2),
				Vector3.ONE, Vector3(0, 0, slope))
	for side in [-1.0, 1.0]:
		var fang_mesh := CylinderMesh.new()
		fang_mesh.top_radius = 0.06
		fang_mesh.bottom_radius = 1.05
		fang_mesh.height = 5.2
		fang_mesh.radial_segments = 6
		fang_mesh.material = tooth
		_face_part(_moon_mesh, fang_mesh,
			Vector3(side * 11.6, -5.4, -18.9),
			Vector3.ONE, Vector3(PI, 0, side * deg_to_rad(-10)))
	# Burning rim ring facing the player.
	var rim_mesh := TorusMesh.new()
	rim_mesh.inner_radius = 22.4
	rim_mesh.outer_radius = 24.3
	rim_mesh.rings = 40
	rim_mesh.ring_segments = 8
	rim_mesh.material = flame
	_face_part(_moon_mesh, rim_mesh, Vector3(0, 0, 1.5),
		Vector3.ONE, Vector3(PI / 2.0, 0, 0))
	# Fiery rays around the rim, alternating lengths.
	for i in 16:
		var long_ray := i % 2 == 0
		var ray_mesh := CylinderMesh.new()
		ray_mesh.top_radius = 0.1
		ray_mesh.bottom_radius = 1.9 if long_ray else 1.3
		ray_mesh.height = 15.0 if long_ray else 9.5
		ray_mesh.radial_segments = 6
		ray_mesh.material = flame
		var angle := TAU * float(i) / 16.0
		var dist := 29.5 if long_ray else 27.5
		_face_part(_moon_mesh, ray_mesh,
			Vector3(cos(angle) * dist, sin(angle) * dist, 3.0),
			Vector3.ONE, Vector3(0, 0, angle - PI / 2.0))


func _process(delta: float) -> void:
	_update_moon_transform()
	if day_length_seconds <= 0.0 or GameState.controls_locked:
		return
	var speed := Settings.day_speed if Settings != null else 1.0
	set_time_hours(time_hours + delta * 24.0 / day_length_seconds * speed)


## Moon + stars follow the player so the Demon Moon always looms
## low in the northern sky over the village/castle, wherever the
## player stands. ~168 m away, ~74 m across: unmissable.
func _update_moon_transform() -> void:
	if _moon_mesh == null:
		return
	# PerfManager caps big-mesh visibility ranges by quality tier
	# (110 m on Low); the moon sits ~168 m out, so its face parts
	# were culled leaving a plain disc. The sky is exempt.
	if _moon_mesh.visibility_range_end != 0.0:
		_moon_mesh.visibility_range_end = 0.0
		for child in _moon_mesh.get_children():
			if child is GeometryInstance3D:
				(child as GeometryInstance3D).visibility_range_end = 0.0
	if _stars != null and _stars.visibility_range_end != 0.0:
		_stars.visibility_range_end = 0.0
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D
	var anchor := Vector3(0, 1.2, 162)
	if _player != null:
		anchor = _player.global_position
	var moon_pos := anchor + Vector3(-30.0,
		40.0 + _moon_elevation * 38.0, -165.0)
	var to_player := (anchor + Vector3(0, 2.0, 0) - moon_pos).normalized()
	var basis := Basis.looking_at(to_player, Vector3.UP) \
		.scaled(Vector3.ONE * 1.62)
	_moon_mesh.global_transform = Transform3D(basis, moon_pos)
	if _stars != null:
		_stars.global_position = Vector3(anchor.x, 0.0, anchor.z)


func get_time_hours() -> float:
	return time_hours


func set_time_hours(hours: float) -> void:
	time_hours = fposmod(hours, 24.0)
	# Throttle the expensive sky/material updates: at most ~4x/sec
	# of game time, plenty for a smooth-looking sky.
	if absf(time_hours - _applied_hour) > 0.004 or _applied_hour < 0.0:
		_apply()
	time_changed.emit(time_hours)


## Resting advances to the next morning (07:00) and returns hours slept.
func rest_until_morning() -> float:
	return _rest_until(7.0)


## Resting by day advances to nightfall (20:30) so the player can
## watch the Demon Moon rise; returns hours rested.
func rest_until_nightfall() -> float:
	return _rest_until(20.5)


## Campfire toggle: by day rest until nightfall, by night until
## morning. Returns hours rested.
func rest_toggle() -> float:
	if is_night() or _darkness > 0.55:
		return rest_until_morning()
	return rest_until_nightfall()


func _rest_until(target: float) -> float:
	var slept := fposmod(target - time_hours, 24.0)
	if slept < 1.0:
		slept += 24.0
	set_time_hours(target)
	_apply(true)
	_update_moon_transform()
	return slept


func is_night() -> bool:
	return time_hours < 5.8 or time_hours > 19.2


## 0 = full day, 1 = full night. Drives stars, moon, window glow
## and the day/night ambience crossfade.
func darkness_factor() -> float:
	return _darkness


func phase_name() -> String:
	if time_hours >= 5.2 and time_hours < 7.2:
		return "dawn"
	if time_hours >= 7.2 and time_hours < 17.4:
		return "day"
	if time_hours >= 17.4 and time_hours < 19.6:
		return "sunset"
	return "night"


func clock_text() -> String:
	var hour := int(time_hours) % 24
	var minute := int(fposmod(time_hours, 1.0) * 60.0)
	var icon := "☀" if _darkness < 0.45 else "☾"
	return "%s %02d:%02d" % [icon, hour, minute]


func _apply(force: bool = false) -> void:
	_applied_hour = time_hours
	# Sun angle: 06:00 sunrise, 12:00 noon, 18:00 sunset.
	var sun_angle := (time_hours - 6.0) / 12.0 * PI
	var sun_height := sin(sun_angle)
	var daylight := clampf(sun_height, 0.0, 1.0)
	# Darkness follows sun height through twilight: still dusk at
	# 18:00 (height 0), full night by ~19:00, dawn mirrors it.
	_darkness = clampf((0.12 - sun_height) / 0.30, 0.0, 1.0)
	_darkness = _darkness * _darkness * (3.0 - 2.0 * _darkness)
	var dusk := clampf(1.0 - absf(sun_height) / 0.38, 0.0, 1.0)
	dusk = dusk * dusk * (3.0 - 2.0 * dusk)
	_moon_elevation = clampf(-sun_height, 0.0, 1.0)
	if _sun != null:
		_sun.rotation = Vector3(-sun_angle, deg_to_rad(-35.0), 0.0)
		_sun.light_energy = lerpf(0.0, 1.0, pow(daylight, 0.6))
		_sun.light_color = Color(1.0, 0.5, 0.3).lerp(
			Color(1.0, 0.88, 0.72), clampf(daylight * 1.8, 0.0, 1.0))
		_sun.visible = sun_height > -0.06
	# Red/purple Demon Moon light from the northern sky.
	var moon_angle := sun_angle + PI
	if _moon_light != null:
		_moon_light.rotation = Vector3(-moon_angle, deg_to_rad(28.0), 0.0)
		_moon_light.light_energy = 0.38 * _darkness
	if _moon_mesh != null:
		_moon_mesh.visible = _darkness > 0.02
	if _halo_material != null:
		_halo_material.set_shader_parameter("intensity", _darkness)
	if _stars != null:
		_stars.visible = _darkness > 0.03
		_star_material.albedo_color.a = _darkness
	if _sky_material != null:
		_sky_material.set_shader_parameter("daylight",
			clampf(daylight * 1.35, 0.0, 1.0))
		_sky_material.set_shader_parameter("darkness", _darkness)
		_sky_material.set_shader_parameter("dusk", dusk)
		var sun_dir := Vector3(
			cos(sun_angle) * 0.57, sun_height, -cos(sun_angle) * 0.82)
		_sky_material.set_shader_parameter("sun_dir", sun_dir)
	if _environment != null and _environment.environment != null:
		var env := _environment.environment
		# ArtBuilder._upgrade_environment() runs after our _ready
		# and swaps in a fixed daytime ProceduralSky; the cycle
		# owns the sky, so reclaim it (keeping its tonemap etc.).
		if env.background_mode != Environment.BG_SKY or env.sky == null \
				or env.sky.sky_material != _sky_material:
			_setup_environment()
			env = _environment.environment
		var sky := Color(0.13, 0.05, 0.23).lerp(
			Color(0.54, 0.59, 0.57), daylight)
		sky = sky.lerp(Color(0.96, 0.52, 0.3), dusk * 0.55)
		env.background_color = sky
		env.ambient_light_color = Color(0.30, 0.20, 0.50).lerp(
			Color(0.72, 0.74, 0.71), daylight).lerp(
			Color(1.0, 0.62, 0.42), dusk * 0.4)
		env.ambient_light_energy = lerpf(0.35, 0.72, daylight)
		env.fog_light_color = sky
		# Gentle atmosphere only; the old 0.0042 night fog hid the
		# moon and most of the kingdom.
		env.fog_density = lerpf(0.0014, 0.0016, daylight)
	# Windows/lamps/torches + monster eyes, throttled to real
	# darkness changes (set_eye_glow allocates materials).
	if force or absf(_darkness - _glow_applied_darkness) > 0.03:
		_glow_applied_darkness = _darkness
		var art := get_tree().get_first_node_in_group("art_builder")
		if art != null and art.has_method("set_night_glow"):
			art.set_night_glow(_darkness)
		# Monster eyes burn brighter under the Demon Moon in
		# Mission Mode; Chill Mode stays peaceful/dim.
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if enemy.has_method("set_eye_glow"):
				enemy.set_eye_glow(_darkness, not GameState.is_chill())
