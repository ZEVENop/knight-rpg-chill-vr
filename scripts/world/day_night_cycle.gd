class_name DayNightCycle
extends Node3D
## DayNightCycle — guaranteed day -> sunset -> night -> dawn.
##
## A full cycle defaults to 7 real minutes (Settings day_speed
## scales it: slow/normal/fast), starting at 15:00, so sunset and
## the Demon Moon arrive within about a minute of play. The sun
## sets through orange dusk, then a huge textured crimson Demon
## Moon looms in the northern sky over the village/castle, stars
## fade in over a deep indigo night, windows/lamps/torches glow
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
	vec3 day_top = vec3(0.28, 0.38, 0.52);
	vec3 day_hor = vec3(0.60, 0.61, 0.56);
	// Grounded night: deep indigo zenith, blue-grey horizon.
	// (The old purple horizon + magenta nebula washed the whole
	// kingdom neon pink on the phone playtest.)
	vec3 night_top = vec3(0.012, 0.020, 0.045);
	vec3 night_hor = vec3(0.045, 0.062, 0.098);
	vec3 top = mix(night_top, day_top, daylight);
	vec3 hor = mix(night_hor, day_hor, daylight);
	hor = mix(hor, vec3(0.82, 0.44, 0.26), dusk * 0.62);
	top = mix(top, vec3(0.17, 0.15, 0.27), dusk * 0.45);
	float t = pow(clamp(1.0 - max(h, 0.0), 0.0, 1.0), 1.6);
	vec3 col = mix(top, hor, t);
	col = mix(col, hor * 0.45, smoothstep(0.0, -0.25, h));
	// Faint indigo high cloud band after dark (barely there;
	// the night must stay grounded, not cosmic-magenta).
	float swirl = sin(dir.x * 6.0 + TIME * 0.05
			+ sin(dir.y * 9.0 + dir.z * 5.0) * 1.8)
		* sin(dir.z * 7.0 - TIME * 0.04 + sin(dir.x * 8.0) * 1.5);
	float neb = smoothstep(0.1, 0.95, swirl * 0.5 + 0.5)
		* smoothstep(-0.05, 0.45, h);
	col += (vec3(0.10, 0.13, 0.30) * neb * 0.045
		+ vec3(0.30, 0.10, 0.10) * pow(neb, 3.0) * 0.04) * darkness;
	// Crimson glow in the north where the Demon Moon looms.
	vec2 flat_dir = normalize(dir.xz + vec2(0.0001));
	float north = pow(clamp(dot(flat_dir, vec2(-0.18, -0.98)),
		0.0, 1.0), 3.0);
	float moon_glow = north * smoothstep(-0.1, 0.3, h)
		* (1.0 - smoothstep(0.3, 0.95, h));
	col += vec3(0.52, 0.10, 0.10) * moon_glow * darkness * 0.10;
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
	float glow = pow(clamp(1.0 - d, 0.0, 1.0), 2.6);
	ALBEDO = mix(vec3(0.30, 0.03, 0.04), vec3(0.72, 0.10, 0.08),
		pow(clamp(1.0 - d, 0.0, 1.0), 1.5));
	ALPHA = glow * 0.26 * intensity;
}
"""


## Demon Moon surface: painted in-shader from the local normal so
## the face is always centred on the player-facing disc (no UV
## seam/offset guessing). Mottled crimson maria, crater rings,
## limb darkening, and a menacing face BLENDED into the texture:
## dark slanted eye sockets with faint ember cores, brow shadow,
## and a wide dark grin arc. No flat smiley, no teeth, no rays.
const MOON_SHADER := """
shader_type spatial;
render_mode unshaded, fog_disabled, cull_back;

varying vec3 local_normal;

void vertex() {
	local_normal = NORMAL;
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)),
			hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(p);
		p = p * 2.13 + vec2(17.3, 9.1);
		amp *= 0.5;
	}
	return v;
}

float crater(vec2 p, vec2 c, float r) {
	float d = length(p - c) / r;
	float bowl = (1.0 - smoothstep(0.25, 1.0, d)) * 0.55;
	float rim = smoothstep(0.72, 0.95, d)
		* (1.0 - smoothstep(0.95, 1.25, d));
	return rim * 0.8 - bowl;
}

float ellipse(vec2 p, vec2 c, vec2 r, float rot) {
	vec2 q = p - c;
	float cs = cos(rot);
	float sn = sin(rot);
	q = vec2(q.x * cs - q.y * sn, q.x * sn + q.y * cs) / r;
	return 1.0 - smoothstep(0.55, 1.0, length(q));
}

void fragment() {
	vec3 n = normalize(local_normal);
	// Disc-space coords: visible face is local -Z, so p spans
	// roughly -1..1 across the disc the player sees.
	vec2 p = n.xy;
	float r = length(p);
	float maria = fbm(p * 2.6 + vec2(3.7, 1.2));
	float grain = fbm(p * 9.0 - vec2(1.5, 4.2));
	vec3 deep = vec3(0.30, 0.035, 0.045);
	vec3 blood = vec3(0.58, 0.085, 0.075);
	vec3 pale = vec3(0.78, 0.30, 0.20);
	vec3 col = mix(deep, blood, smoothstep(0.25, 0.75, maria));
	col = mix(col, pale, smoothstep(0.62, 0.92, grain) * 0.45);
	// Craters: dark bowls, faint lit rims.
	float cr = 0.0;
	cr += crater(p, vec2(-0.62, 0.52), 0.17);
	cr += crater(p, vec2(0.66, 0.44), 0.13);
	cr += crater(p, vec2(-0.72, -0.28), 0.12);
	cr += crater(p, vec2(0.60, -0.58), 0.15);
	cr += crater(p, vec2(0.08, 0.74), 0.11);
	cr += crater(p, vec2(-0.30, -0.72), 0.10);
	cr += crater(p, vec2(0.82, -0.05), 0.09);
	cr += crater(p, vec2(-0.12, 0.30), 0.07);
	col *= 1.0 + cr * 0.38;
	// --- Face, blended in like lunar maria, never sticker-flat.
	vec3 shadow = vec3(0.10, 0.012, 0.02);
	// Heavy brow shadow slanting down toward the centre.
	float brow = ellipse(p, vec2(-0.34, 0.34), vec2(0.30, 0.10), -0.42)
		+ ellipse(p, vec2(0.34, 0.34), vec2(0.30, 0.10), 0.42);
	col = mix(col, shadow, clamp(brow, 0.0, 1.0) * 0.55);
	// Slanted eye sockets with a faint ember core.
	float socket = ellipse(p, vec2(-0.33, 0.16), vec2(0.21, 0.105), -0.38)
		+ ellipse(p, vec2(0.33, 0.16), vec2(0.21, 0.105), 0.38);
	col = mix(col, shadow, clamp(socket, 0.0, 1.0) * 0.82);
	float ember = ellipse(p, vec2(-0.30, 0.15), vec2(0.075, 0.045), -0.38)
		+ ellipse(p, vec2(0.30, 0.15), vec2(0.075, 0.045), 0.38);
	col += vec3(0.85, 0.30, 0.08) * clamp(ember, 0.0, 1.0) * 0.55;
	// Nose shadow: two small dark pits.
	float nose = ellipse(p, vec2(-0.07, -0.06), vec2(0.045, 0.06), 0.0)
		+ ellipse(p, vec2(0.07, -0.06), vec2(0.045, 0.06), 0.0);
	col = mix(col, shadow, clamp(nose, 0.0, 1.0) * 0.6);
	// Wide grin: dark arc following a parabola, ends curling up,
	// ragged edge from the grain noise, faint ember under-glow.
	float curve = -0.40 + 0.62 * p.x * p.x;
	float mouth_dist = abs(p.y - curve + (grain - 0.5) * 0.05);
	float mouth = (1.0 - smoothstep(0.03, 0.085, mouth_dist))
		* (1.0 - smoothstep(0.52, 0.68, abs(p.x)));
	col = mix(col, shadow, mouth * 0.85);
	float under = (1.0 - smoothstep(0.09, 0.16,
			abs(p.y - curve + 0.10)))
		* (1.0 - smoothstep(0.45, 0.62, abs(p.x)));
	col += vec3(0.55, 0.12, 0.04) * under * 0.28;
	// Spherical shading: brighter upper-left, dark limb all round.
	float shade = 0.72 + 0.38 * clamp(dot(n,
		normalize(vec3(-0.45, 0.55, -0.72))), 0.0, 1.0);
	col *= shade;
	col *= 1.0 - smoothstep(0.78, 1.0, r) * 0.55;
	// Thin dark-red rim so the disc reads against the halo.
	col = mix(col, vec3(0.42, 0.05, 0.05),
		smoothstep(0.94, 1.0, r) * 0.6);
	ALBEDO = col;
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
	# Colour ambient, NOT sky ambient: ArtBuilder swaps in
	# AMBIENT_SOURCE_SKY at 0.85 with saturation 1.12, which
	# amplified the old purple sky into a magenta wash over
	# every surface. The cycle owns night ambience outright.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	env.fog_sky_affect = 0.12
	env.fog_sun_scatter = 0.08
	env.adjustment_enabled = true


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
	_moon_light.light_color = Color(0.66, 0.72, 0.88)
	_moon_light.light_energy = 0.0
	_moon_light.shadow_enabled = false
	add_child(_moon_light)

	_moon_mesh = MeshInstance3D.new()
	_moon_mesh.name = "DemonMoon"
	var moon_sphere := SphereMesh.new()
	moon_sphere.radius = 23.0
	moon_sphere.height = 46.0
	moon_sphere.radial_segments = 40
	moon_sphere.rings = 26
	var moon_material := ShaderMaterial.new()
	var moon_shader := Shader.new()
	moon_shader.code = MOON_SHADER
	moon_material.shader = moon_shader
	moon_sphere.material = moon_material
	_moon_mesh.mesh = moon_sphere
	_moon_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_moon_mesh.custom_aabb = AABB(Vector3(-90, -90, -90), Vector3(180, 180, 180))
	add_child(_moon_mesh)
	_build_halo()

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
		_sun.light_color = Color(0.95, 0.55, 0.36).lerp(
			Color(1.0, 0.88, 0.72), clampf(daylight * 1.8, 0.0, 1.0))
		_sun.visible = sun_height > -0.06
	# Subtle cool moonlight from the northern sky. Amber pools
	# come only from lantern/campfire omni lights, never from a
	# global red wash.
	var moon_angle := sun_angle + PI
	if _moon_light != null:
		_moon_light.rotation = Vector3(-moon_angle, deg_to_rad(28.0), 0.0)
		_moon_light.light_energy = 0.24 * _darkness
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
				or env.sky.sky_material != _sky_material \
				or env.ambient_light_source \
					!= Environment.AMBIENT_SOURCE_COLOR:
			_setup_environment()
			env = _environment.environment
		# Night fog/ambient: deep indigo + blue-grey only. The
		# old purple ambient (0.30,0.20,0.50) x pink moonlight
		# is what turned the ground neon red/magenta.
		var sky := Color(0.045, 0.062, 0.098).lerp(
			Color(0.52, 0.57, 0.55), daylight)
		sky = sky.lerp(Color(0.80, 0.46, 0.30), dusk * 0.45)
		env.background_color = sky
		env.ambient_light_color = Color(0.22, 0.27, 0.40).lerp(
			Color(0.70, 0.72, 0.69), daylight).lerp(
			Color(0.85, 0.58, 0.44), dusk * 0.30)
		env.ambient_light_energy = lerpf(0.38, 0.70, daylight)
		env.fog_light_color = sky
		# Desaturate at night so earthy ground stays earthy and
		# lantern amber is the only warm saturated colour.
		env.adjustment_saturation = lerpf(0.78, 1.0, daylight)
		env.adjustment_brightness = lerpf(0.97, 1.02, daylight)
		env.adjustment_contrast = lerpf(1.06, 1.04, daylight)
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
