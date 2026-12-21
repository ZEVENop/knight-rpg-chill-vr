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
var _moon_material: ShaderMaterial
# v0.4.0 moon alignment: 3 smaller crimson moons arcing around
# the main Demon Moon behind the Dark Fortress. Same texture +
# shader (shared resources, zero extra texture memory), own
# materials only for per-moon intensity/pulse phase.
var _flank_moons: Array[MeshInstance3D] = []
var _flank_materials: Array[ShaderMaterial] = []
var _fortress_proximity: float = 0.0
const FORTRESS_POS := Vector3(0.0, 0.0, -100.0)
# [offset from main moon centre, quad size, pulse phase]
const FLANK_MOONS: Array = [
	[Vector3(-62.0, -19.0, -14.0), 37.0, 0.0],
	[Vector3(58.0, -25.0, -20.0), 30.0, 2.1],
	[Vector3(-102.0, 9.0, -30.0), 22.0, 4.2],
]
var _stars: MultiMeshInstance3D
var _star_material: StandardMaterial3D
var _environment: WorldEnvironment
var _sky_material: ShaderMaterial
# CC0 HDRI sky (High/Ultra): loaded lazily, released when the
# tier drops so Low/Medium never pay the GPU memory.
var _hdri_textures: Dictionary = {}
var _hdri_applied_tier: int = -1
var _hdri_placeholder: ImageTexture

const HDRI_PATHS: Dictionary = {
	"day": "res://assets/hdris/overcast_soil_puresky_2k.hdr",
	"dusk": "res://assets/hdris/kloppenheim_02_puresky_2k.hdr",
	"night": "res://assets/hdris/moonless_golf_2k.hdr",
	"deep": "res://assets/hdris/dikhololo_night_2k.hdr",
}
var _applied_hour: float = -1.0
var _darkness: float = 0.0
var _moon_elevation: float = 0.0
var _glow_applied_darkness: float = -1.0
var _player: Node3D
# Demon Moon face animation state (see MOON_SHADER). Phase is
# the 0..1 position in the open -> grin -> close loop; the
# override freezes it for screenshots/previews.
var _moon_phase: float = 0.0
var _moon_time: float = 0.0
var _moon_eerie: float = 1.0
var _moon_phase_override: bool = false
var _moon_eerie_override: float = -1.0
var _moon_uniform_timer: float = 0.0

const SKY_SHADER := """
shader_type sky;

uniform float daylight : hint_range(0.0, 1.0) = 1.0;
uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform float dusk : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
// CC0 HDRI panoramas (High/Ultra only; hdri_amount 0 on
// Low/Medium keeps the pure procedural sky and skips the
// fetches). Blended under the procedural sun disc / stars /
// moon glow so those keep working exactly as before.
uniform sampler2D day_pano : source_color, filter_linear_mipmap;
uniform sampler2D dusk_pano : source_color, filter_linear_mipmap;
uniform sampler2D night_pano : source_color, filter_linear_mipmap;
uniform sampler2D deep_pano : source_color, filter_linear_mipmap;
uniform float hdri_amount : hint_range(0.0, 1.0) = 0.0;
uniform float hdri_energy : hint_range(0.0, 2.0) = 0.66;

vec3 pano(sampler2D tex, vec3 dir) {
	vec2 uv = vec2(atan(dir.z, dir.x) / 6.2831853 + 0.5,
		acos(clamp(dir.y, -1.0, 1.0)) / 3.14159265);
	return texture(tex, uv).rgb;
}

float hash13(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

void sky() {
	vec3 dir = EYEDIR;
	float h = clamp(dir.y, -1.0, 1.0);
	// Overcast slate day (v0.3.9): grey-blue, no cartoon azure.
	vec3 day_top = vec3(0.20, 0.26, 0.34);
	vec3 day_hor = vec3(0.42, 0.45, 0.45);
	// Grounded night: deep indigo zenith, blue-grey horizon.
	// (The old purple horizon + magenta nebula washed the whole
	// kingdom neon pink on the phone playtest.)
	// Midnight indigo night.
	vec3 night_top = vec3(0.008, 0.012, 0.038);
	vec3 night_hor = vec3(0.030, 0.040, 0.095);
	vec3 top = mix(night_top, day_top, daylight);
	vec3 hor = mix(night_hor, day_hor, daylight);
	hor = mix(hor, vec3(0.52, 0.30, 0.20), dusk * 0.34);
	top = mix(top, vec3(0.17, 0.15, 0.27), dusk * 0.30);
	float t = pow(clamp(1.0 - max(h, 0.0), 0.0, 1.0), 1.6);
	vec3 col = mix(top, hor, t);
	col = mix(col, hor * 0.45, smoothstep(0.0, -0.25, h));
	// HDRI base (High/Ultra): overcast day, clear-sky dusk
	// tint, moonless early night deepening into the starry
	// dikhololo night. Desaturated + energy-scaled so the
	// panoramas sit in the moody grade instead of washing
	// pink/blue over it; faded out below the horizon so the
	// fog/ground blend is unchanged.
	if (hdri_amount > 0.001) {
		vec3 hdri_day = mix(pano(day_pano, dir),
			pano(dusk_pano, dir), dusk * 0.55);
		vec3 hdri_night = mix(pano(night_pano, dir),
			pano(deep_pano, dir), darkness);
		vec3 hdri = mix(hdri_day, hdri_night, darkness);
		float lum = dot(hdri, vec3(0.299, 0.587, 0.114));
		hdri = mix(hdri, vec3(lum), 0.38) * hdri_energy
			* mix(1.0, 0.55, darkness);
		hdri = min(hdri, vec3(1.6));
		// Night panoramas carry a warm horizon + tree line;
		// fade them out low so the indigo procedural horizon
		// (and fog) owns the skyline, stars stay overhead.
		float horizon_fade = mix(1.0,
			smoothstep(0.02, 0.22, h), darkness);
		float hw = hdri_amount * smoothstep(-0.18, 0.03, h)
			* horizon_fade;
		col = mix(col, hdri, hw);
	}
	// Faint indigo high cloud band after dark (barely there;
	// the night must stay grounded, not cosmic-magenta).
	float swirl = sin(dir.x * 6.0 + TIME * 0.05
			+ sin(dir.y * 9.0 + dir.z * 5.0) * 1.8)
		* sin(dir.z * 7.0 - TIME * 0.04 + sin(dir.x * 8.0) * 1.5);
	float neb = smoothstep(0.1, 0.95, swirl * 0.5 + 0.5)
		* smoothstep(-0.05, 0.45, h);
	col += (vec3(0.10, 0.13, 0.30) * neb * 0.045
		+ vec3(0.30, 0.10, 0.10) * pow(neb, 3.0) * 0.04) * darkness
		* (1.0 - hdri_amount * 0.7);
	// Crimson glow in the north where the Demon Moon looms.
	vec2 flat_dir = normalize(dir.xz + vec2(0.0001));
	float north = pow(clamp(dot(flat_dir, vec2(-0.18, -0.98)),
		0.0, 1.0), 3.0);
	float moon_glow = north * smoothstep(-0.1, 0.3, h)
		* (1.0 - smoothstep(0.3, 0.95, h));
	col += vec3(0.45, 0.09, 0.12) * moon_glow * darkness * 0.055;
	// Sun disc + warm halo (strongest at sunset/sunrise).
	float s = clamp(dot(dir, normalize(sun_dir)), 0.0, 1.0);
	col += vec3(1.0, 0.55, 0.25) * pow(s, 28.0) * (0.08 + dusk * 0.45);
	col += vec3(1.0, 0.85, 0.55) * pow(s, 320.0) * 2.2
		* clamp(daylight + dusk, 0.0, 1.0);
	// Twinkling shader stars on top of the MultiMesh star dome.
	vec3 cell = floor(dir * 240.0);
	// HDRI night already carries real stars; keep a whisper
	// of shader twinkle on top instead of doubling density.
	float star = step(0.9986, hash13(cell)) * darkness
		* smoothstep(0.02, 0.3, h) * (1.0 - hdri_amount * 0.75);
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
	ALPHA = glow * 0.16 * intensity;
}
"""


## Demon Moon (v0.3.4): the user-supplied painted moon
## (assets/textures/demon_moon.jpg, 1024px) on one additive
## billboard quad. Additive blending makes the image's black
## background disappear into the night sky.
##
## Animated face (same quad, same draw call): on a slow loop
## the closed eyes open as ember slits widening into glowing
## almond eyes, the mouth seam curves up into a grinning ember
## crack with a soft laugh pulse, then everything closes again.
## Additive blending cannot darken, so "opening" is ember glow
## plus a small UV warp that lifts the sculpted lids / mouth
## corners themselves, so the stone face moves instead of a
## sticker glowing on top of it. Breathing scale + flame-ray
## flicker run underneath. Feature UVs measured off the asset
## (grid overlay): eye slits (0.365, 0.468) / (0.628, 0.460),
## mouth seam y 0.618, lips x 0.41-0.60, face disc centre
## (0.498, 0.502) r 0.285, rays beyond r 0.29.
## Chill Mode caps the animation (sleepy half-open eyes, gentle
## smile, no laugh, slower loop); Mission gets the full grin.
## If the binary asset is missing (text-only snapshot clone),
## a plain crimson disc is drawn instead so the game still runs.
const MOON_TEXTURE_PATH := "res://assets/textures/demon_moon.jpg"
const MOON_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled,
	fog_disabled;

uniform sampler2D moon_tex : source_color, filter_linear_mipmap;
uniform float has_tex : hint_range(0.0, 1.0) = 0.0;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float eye_open : hint_range(0.0, 1.0) = 0.0;
uniform float grin : hint_range(0.0, 1.0) = 0.0;
uniform float laugh : hint_range(0.0, 1.0) = 0.0;
uniform float eerie : hint_range(0.0, 1.0) = 1.0;
uniform float moon_time = 0.0;

float gauss(vec2 uv, vec2 centre, vec2 radius) {
	vec2 p = (uv - centre) / radius;
	return exp(-dot(p, p) * 2.2);
}

// One ember eye: a slit that widens into an almond as it opens,
// hottest at the iris. tilt follows the painted lid line (inner
// corner higher). Additive-only, so no dark pupil: the bright
// iris disc inside a dimmer almond reads as the eye.
vec3 ember_eye(vec2 uv, vec2 centre, float tilt, float open_amt) {
	vec2 p = uv - centre;
	float c = cos(tilt);
	float s = sin(tilt);
	p = vec2(p.x * c - p.y * s, p.x * s + p.y * c);
	float almond_h = mix(0.0035, 0.037, open_amt);
	float d = length(p / vec2(0.078, almond_h));
	float mask = smoothstep(1.0, 0.45, d);
	float core = smoothstep(0.62, 0.0, d);
	float iris = smoothstep(1.0, 0.55, length(p) / 0.020)
		* smoothstep(0.25, 0.75, open_amt);
	vec3 ember = vec3(0.95, 0.30, 0.04);
	vec3 hot = vec3(1.0, 0.72, 0.22);
	vec3 glow = ember * mask * 0.62 + hot * core * 0.60
		+ vec3(1.0, 0.85, 0.45) * iris * 0.85;
	// Warm spill onto the lid/cheek stone so it sits in the face.
	glow += ember * gauss(uv, centre, vec2(0.11, 0.07)) * 0.16;
	return glow * open_amt;
}

void fragment() {
	vec3 col = vec3(0.0);
	if (has_tex < 0.5) {
		float d = length(UV - vec2(0.5)) * 2.0;
		float disc = 1.0 - smoothstep(0.52, 0.58, d);
		col = mix(vec3(0.0), vec3(0.55, 0.07, 0.06), disc);
	} else {
	vec2 centre = vec2(0.498, 0.502);
	// Breathing, plus a slight loom as the grin grows.
	float breathe = sin(moon_time * 0.45) * 0.0035 + grin * 0.006;
	vec2 uv = centre + (UV - centre) * (1.0 - breathe);
	// UV warp: sampling lower moves the painted feature up, so
	// the sculpted lids rise as the eyes open and the mouth
	// corners / cheeks lift into the grin.
	float lift = 0.0;
	lift += gauss(uv, vec2(0.365, 0.415), vec2(0.085, 0.055))
		* eye_open * 0.011;
	lift += gauss(uv, vec2(0.628, 0.408), vec2(0.085, 0.055))
		* eye_open * 0.011;
	lift += (gauss(uv, vec2(0.415, 0.618), vec2(0.045, 0.035))
		+ gauss(uv, vec2(0.598, 0.618), vec2(0.045, 0.035)))
		* grin * 0.016;
	lift += gauss(uv, vec2(0.505, 0.580), vec2(0.11, 0.045))
		* grin * 0.006;
	col = texture(moon_tex, uv + vec2(0.0, lift)).rgb;
	// Flame-ray flicker (rays live outside the face disc) and a
	// warm pulse through the whole face while it laughs.
	vec2 rp = uv - centre;
	float r = length(rp);
	float ang = atan(rp.y, rp.x);
	float ray = smoothstep(0.285, 0.34, r)
		* (1.0 - smoothstep(0.46, 0.52, r));
	float flick = sin(ang * 18.0 + moon_time * 2.3) * 0.5
		+ sin(ang * 7.0 - moon_time * 1.7) * 0.5;
	col *= 1.0 + ray * (0.07 * flick + 0.10 * grin)
		+ laugh * 0.05;
	float ember_gain = 0.72 + 0.48 * eerie;
	col += ember_eye(uv, vec2(0.365, 0.468), -0.10, eye_open)
		* ember_gain;
	col += ember_eye(uv, vec2(0.628, 0.460), 0.10, eye_open)
		* ember_gain;
	// Grin: the lip seam becomes an ember crack whose corners
	// rise and stretch past the lips onto the cheeks; the centre
	// thickens (mouth parting) and pulses with the laugh.
	if (grin > 0.001) {
		float mx = (uv.x - 0.505) / mix(0.088, 0.128, grin);
		float curve_y = 0.619 - grin * 0.030 * mx * mx
			+ grin * 0.006 * (1.0 - mx * mx);
		float md = abs(uv.y - curve_y);
		float thick = mix(0.0028, 0.0145, grin)
			* (1.0 - 0.55 * mx * mx)
			+ laugh * 0.0035 * max(1.0 - mx * mx, 0.0);
		float seam = smoothstep(thick, thick * 0.35, md)
			* smoothstep(1.0, 0.82, abs(mx));
		vec3 ember = vec3(0.95, 0.30, 0.04);
		vec3 hot = vec3(1.0, 0.55, 0.12);
		col += (ember * seam * 0.55 + hot * seam * seam * 0.55)
			* grin * ember_gain;
		col += ember * gauss(uv, vec2(0.505, 0.622),
			vec2(0.13, 0.045)) * 0.10 * grin * ember_gain;
	}
	}
	// Slight lift so the face reads against deep blue/purple.
	ALBEDO = col * intensity * 1.12;
	ALPHA = 1.0;
}
"""

## Demon Moon face loop (seconds): Mission eerie / Chill gentle.
const MOON_PERIOD_MISSION := 26.0
const MOON_PERIOD_CHILL := 42.0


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
	_hdri_applied_tier = -1 # new material: rebind HDRI params
	env.sky.process_mode = Sky.PROCESS_MODE_AUTOMATIC
	# Colour ambient, NOT sky ambient: ArtBuilder swaps in
	# AMBIENT_SOURCE_SKY at 0.85 with saturation 1.12, which
	# amplified the old purple sky into a magenta wash over
	# every surface. The cycle owns night ambience outright.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Reflections (armor/metal) come from the sky — procedural
	# on Low/Medium, HDRI-blended on High/Ultra. Ambient stays
	# colour-driven above, so no sky-colour wash on surfaces.
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_enabled = true
	env.fog_sky_affect = 0.12
	env.fog_sun_scatter = 0.08
	# v0.4.6 FPS rescue: cheap linear fog + purple/blue grade,
	# no SSAO/SSIL/SDFGI/volumetric (Compatibility + mobile).
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.sdfgi_enabled = false
	env.volumetric_fog_enabled = false
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.adjustment_saturation = 1.08
	env.adjustment_contrast = 1.04
	env.adjustment_enabled = true
	# ACES tonemap (v0.3.9): richer highlight rolloff for fire /
	# moon against the blue night than Filmic, same exposure.
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 1.0
	refresh_glow()


## Glow/bloom by quality tier: off Low/Medium, subtle High, full
## Ultra. UI safety (the old BAG/QUEST blowout): the HDR threshold
## sits ABOVE 1.0, so flat white UI (luminance 1.0) can never
## bloom even though it shares the viewport; only emissive fire /
## windows / moon-eyes above the threshold glow. Called by
## Settings.apply_quality() and re-asserted in _apply() because
## ArtBuilder rewrites the tonemap after our _ready.
func refresh_glow() -> void:
	if _environment == null or _environment.environment == null:
		return
	var env := _environment.environment
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var tier := Settings.effective_tier() if Settings != null else 0
	# HDRI sky follows the same tier gate as glow (Settings
	# calls refresh_glow on every quality change, Auto too).
	_refresh_hdri_sky(tier)
	env.glow_enabled = tier >= 2
	if not env.glow_enabled:
		return
	var ultra := tier >= 3
	env.glow_hdr_threshold = 1.05 if ultra else 1.18
	env.glow_bloom = 0.0
	env.glow_intensity = 0.55 if ultra else 0.32
	env.glow_strength = 0.9 if ultra else 0.65
	env.glow_mix = 0.05 if ultra else 0.03
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_scale = 2.0
	env.glow_hdr_luminance_cap = 8.0


## CC0 HDRI panoramas blended into the sky shader on
## High/Ultra (reflections included via REFLECTION_SOURCE_SKY
## + sky radiance); Low/Medium stay on the procedural sky.
## High loads day/night/deep (dusk aliases day); Ultra adds
## the kloppenheim dusk panorama. Dropping tier unbinds and
## releases the textures. Missing files degrade gracefully
## to the procedural sky (amount stays 0).
func _refresh_hdri_sky(tier: int) -> void:
	if _sky_material == null or tier == _hdri_applied_tier:
		return
	_hdri_applied_tier = tier
	var env := _environment.environment \
		if _environment != null else null
	if tier < 2:
		_sky_material.set_shader_parameter("hdri_amount", 0.0)
		if not _hdri_textures.is_empty():
			if _hdri_placeholder == null:
				var img := Image.create(1, 1, false,
					Image.FORMAT_RGB8)
				img.set_pixel(0, 0, Color.BLACK)
				_hdri_placeholder = ImageTexture.create_from_image(img)
			for key in HDRI_PATHS:
				_sky_material.set_shader_parameter(
					key + "_pano", _hdri_placeholder)
			_hdri_textures.clear()
		if env != null and env.sky != null:
			# Low: tiny radiance + no sky reflections (FPS);
			# Medium keeps cheap procedural reflections.
			env.sky.radiance_size = Sky.RADIANCE_SIZE_64 \
				if tier == 0 else Sky.RADIANCE_SIZE_128
			env.reflected_light_source = \
				Environment.REFLECTION_SOURCE_DISABLED \
				if tier == 0 else Environment.REFLECTION_SOURCE_SKY
		return
	var wanted: Array[String] = ["day", "night", "deep"]
	if tier >= 3:
		wanted.append("dusk")
	for key in wanted:
		if not _hdri_textures.has(key) \
				and ResourceLoader.exists(HDRI_PATHS[key]):
			_hdri_textures[key] = load(HDRI_PATHS[key])
	if not _hdri_textures.has("day") \
			or not _hdri_textures.has("night"):
		_sky_material.set_shader_parameter("hdri_amount", 0.0)
		return
	_sky_material.set_shader_parameter("day_pano",
		_hdri_textures["day"])
	_sky_material.set_shader_parameter("dusk_pano",
		_hdri_textures.get("dusk", _hdri_textures["day"]))
	_sky_material.set_shader_parameter("night_pano",
		_hdri_textures["night"])
	_sky_material.set_shader_parameter("deep_pano",
		_hdri_textures.get("deep", _hdri_textures["night"]))
	_sky_material.set_shader_parameter("hdri_energy", 0.66)
	_sky_material.set_shader_parameter("hdri_amount",
		0.94 if tier >= 3 else 0.88)
	if env != null and env.sky != null:
		env.sky.radiance_size = Sky.RADIANCE_SIZE_512 \
			if tier >= 3 else Sky.RADIANCE_SIZE_256
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY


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

	# One additive billboard quad with the painted moon texture:
	# black in the image adds nothing, so only the fiery disc +
	# spikes show. 96 m across at ~168 m = looming, 1 draw call
	# (cheaper than the old 40x26-segment shader sphere).
	_moon_mesh = MeshInstance3D.new()
	_moon_mesh.name = "DemonMoon"
	var moon_quad := QuadMesh.new()
	moon_quad.size = Vector2(86, 86)
	_moon_material = ShaderMaterial.new()
	var moon_shader := Shader.new()
	moon_shader.code = MOON_SHADER
	_moon_material.shader = moon_shader
	_moon_material.render_priority = 1
	if ResourceLoader.exists(MOON_TEXTURE_PATH):
		_moon_material.set_shader_parameter("moon_tex",
			load(MOON_TEXTURE_PATH))
		_moon_material.set_shader_parameter("has_tex", 1.0)
	moon_quad.material = _moon_material
	_moon_mesh.mesh = moon_quad
	_moon_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_moon_mesh.custom_aabb = AABB(Vector3(-90, -90, -90), Vector3(180, 180, 180))
	add_child(_moon_mesh)
	_build_halo()
	_build_flank_moons()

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



## Lesser moons of the alignment: same additive demon_moon.jpg
## shader (eyes/grin stay closed — only the main moon wakes),
## descending diagonally either side of it like a crimson crown
## over the fortress. 3 extra quad draw calls, no new textures.
func _build_flank_moons() -> void:
	for i in FLANK_MOONS.size():
		var spec: Array = FLANK_MOONS[i]
		var flank := MeshInstance3D.new()
		flank.name = "DemonMoonFlank%d" % (i + 1)
		var quad := QuadMesh.new()
		var quad_size := float(spec[1])
		quad.size = Vector2(quad_size, quad_size)
		var mat := _moon_material.duplicate() as ShaderMaterial
		mat.render_priority = 1
		mat.set_shader_parameter("eye_open", 0.0)
		mat.set_shader_parameter("grin", 0.0)
		mat.set_shader_parameter("laugh", 0.0)
		quad.material = mat
		flank.mesh = quad
		flank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flank.custom_aabb = AABB(Vector3(-60, -60, -60),
			Vector3(120, 120, 120))
		flank.visibility_range_end = 0.0
		add_child(flank)
		_flank_moons.append(flank)
		_flank_materials.append(mat)


## Total moons in the alignment (main + flanks), for probes.
func moon_count() -> int:
	return 1 + _flank_moons.size()


## 0 far from the Dark Fortress, 1 at its gate (night glow).
func get_fortress_proximity() -> float:
	return _fortress_proximity

## Crimson/purple glow halo billboard behind the moon disc.
func _build_halo() -> void:
	var halo := MeshInstance3D.new()
	halo.name = "MoonHalo"
	var quad := QuadMesh.new()
	quad.size = Vector2(116, 116)
	_halo_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = HALO_SHADER
	_halo_material.shader = shader
	_halo_material.render_priority = -1
	quad.material = _halo_material
	halo.mesh = quad
	halo.position = Vector3(0, 0, 6)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.custom_aabb = AABB(Vector3(-100, -100, -10), Vector3(200, 200, 20))
	_moon_mesh.add_child(halo)


func _process(delta: float) -> void:
	_update_moon_transform()
	_update_moon_face(delta)
	if day_length_seconds <= 0.0 or GameState.controls_locked:
		return
	var speed := Settings.day_speed if Settings != null else 1.0
	set_time_hours(time_hours + delta * 24.0 / day_length_seconds * speed)


## Moon + stars follow the player so the Demon Moon always looms
## low in the northern sky over the village/castle, wherever the
## player stands. ~168 m away, 96 m quad: unmissable.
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
	for flank in _flank_moons:
		if flank.visibility_range_end != 0.0:
			flank.visibility_range_end = 0.0
	if _stars != null and _stars.visibility_range_end != 0.0:
		_stars.visibility_range_end = 0.0
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D
	var anchor := Vector3(0, 1.2, 162)
	if _player != null:
		anchor = _player.global_position
	# v0.4.0 alignment: main moon massive, near-centred on the
	# fortress axis (x -8, so the keep spire silhouettes against
	# the disc on the north road) and higher than v0.3.6, flanked
	# by the lesser moons. 86 m quad at 185 m, centre ~78-102 m
	# up: looming, but the disc stays inside the frame when the
	# player looks up the road (132 m at y=40 cropped badly).
	var moon_pos := anchor + Vector3(-8.0,
		78.0 + _moon_elevation * 24.0, -185.0)
	var to_player := (anchor + Vector3(0, 2.0, 0) - moon_pos).normalized()
	var basis := Basis.looking_at(to_player, Vector3.UP)
	# Mission: slow breathe; Chill: barely-there calm drift.
	var breathe := 1.0 + sin(_moon_time * 0.45) \
		* lerpf(0.004, 0.016, _moon_eerie)
	_moon_mesh.global_transform = Transform3D(
		basis.scaled(Vector3.ONE * breathe), moon_pos)
	# Crimson glow intensifies as the player nears the fortress.
	var fortress_dist := Vector2(anchor.x - FORTRESS_POS.x,
		anchor.z - FORTRESS_POS.z).length()
	_fortress_proximity = clampf((150.0 - fortress_dist) / 110.0,
		0.0, 1.0)
	_fortress_proximity = _fortress_proximity \
		* _fortress_proximity * (3.0 - 2.0 * _fortress_proximity)
	# Flanks hold their arc offsets with a slow independent
	# drift/pulse (calmer + slower in Chill Mode).
	var drift_amp := lerpf(0.8, 2.4, _moon_eerie)
	var drift_speed := lerpf(0.05, 0.11, _moon_eerie)
	for i in _flank_moons.size():
		var spec: Array = FLANK_MOONS[i]
		var phase := float(spec[2])
		var drift := Vector3(
			sin(_moon_time * drift_speed + phase) * drift_amp,
			cos(_moon_time * drift_speed * 0.8 + phase * 1.7)
				* drift_amp * 0.6, 0.0)
		var flank_pos: Vector3 = moon_pos + spec[0] + drift
		var flank_basis := Basis.looking_at(
			(anchor + Vector3(0, 2.0, 0) - flank_pos).normalized(),
			Vector3.UP)
		var pulse := 1.0 + sin(_moon_time * 0.6 + phase) \
			* lerpf(0.006, 0.02, _moon_eerie)
		_flank_moons[i].global_transform = Transform3D(
			flank_basis.scaled(Vector3.ONE * pulse), flank_pos)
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


## --- Demon Moon face animation ---------------------------------
## Loop timeline (phase 0..1, Mission period 26 s / Chill 42 s):
##   0.00-0.30  eyes closed, breathing + ray flicker only
##   0.30-0.46  eyes slowly open (ember slits -> almond eyes)
##   0.46-0.54  open-eyed stare, no grin yet
##   0.54-0.68  grin grows, laugh pulse joins at 0.60
##   0.68-0.78  full grin / laugh, then easing off
##   0.78-0.92  eyes and grin close again
##   0.92-1.00  closed
## The loop only advances while it is dark, so dusk does not
## burn through it and dawn freezes it wherever it was.

## Freeze the face at a deterministic loop position for
## screenshots/previews (0.15 closed, 0.50 eyes open,
## 0.70 full grin/laugh). eerie_override: -1 = follow game mode,
## 0 = Chill caps, 1 = full Mission. Pair with set_time_hours(23)
## so the moon is up. clear_moon_phase_override() resumes live.
func set_moon_phase(t01: float, eerie_override: float = -1.0) -> void:
	_moon_phase_override = true
	_moon_eerie_override = eerie_override
	_moon_phase = fposmod(t01, 1.0)
	_refresh_moon_eerie()
	_moon_time = _moon_phase * _moon_period()
	_push_moon_face_uniforms()


func clear_moon_phase_override() -> void:
	_moon_phase_override = false
	_moon_eerie_override = -1.0
	_refresh_moon_eerie()


func get_moon_elevation() -> float:
	return _moon_elevation


func get_moon_phase() -> float:
	return _moon_phase


func _moon_period() -> float:
	return lerpf(MOON_PERIOD_CHILL, MOON_PERIOD_MISSION, _moon_eerie)


func _refresh_moon_eerie() -> void:
	if _moon_eerie_override >= 0.0:
		_moon_eerie = clampf(_moon_eerie_override, 0.0, 1.0)
	else:
		_moon_eerie = 0.0 if GameState.is_chill() else 1.0


func _update_moon_face(delta: float) -> void:
	if _moon_material == null or _moon_phase_override:
		return
	var night := smoothstep(0.03, 0.35, _darkness)
	if night <= 0.0:
		return
	_refresh_moon_eerie()
	_moon_time += delta * night
	_moon_phase = fposmod(_moon_phase + delta * night / _moon_period(), 1.0)
	# ~20 Hz uniform pushes: plenty for a slow face (and the
	# ~2 Hz laugh pulse), near-zero CPU. Fragment cost is a few
	# dozen ALU on the one existing moon quad; no new draw calls.
	_moon_uniform_timer -= delta
	if _moon_uniform_timer <= 0.0:
		_moon_uniform_timer = 0.05
		_push_moon_face_uniforms()


func _push_moon_face_uniforms() -> void:
	if _moon_material == null:
		return
	var p := _moon_phase
	var eye := smoothstep(0.30, 0.46, p) \
		* (1.0 - smoothstep(0.78, 0.92, p))
	var grin := smoothstep(0.54, 0.68, p) \
		* (1.0 - smoothstep(0.76, 0.90, p))
	# Soft chuckle: ~2 Hz pulses inside the grin window.
	var laugh_env := smoothstep(0.60, 0.68, p) \
		* (1.0 - smoothstep(0.72, 0.80, p))
	var laugh := laugh_env \
		* pow(0.5 + 0.5 * sin(_moon_time * 13.0), 2.0)
	# Chill caps: sleepy half-open eyes, gentle smile, no laugh.
	eye *= lerpf(0.45, 1.0, _moon_eerie)
	grin *= lerpf(0.35, 1.0, _moon_eerie)
	laugh *= _moon_eerie
	_moon_material.set_shader_parameter("eye_open", eye)
	_moon_material.set_shader_parameter("grin", grin)
	_moon_material.set_shader_parameter("laugh", laugh)
	_moon_material.set_shader_parameter("eerie", _moon_eerie)
	_moon_material.set_shader_parameter("moon_time", _moon_time)
	_push_moon_glow(grin)


## Alignment glow: base night intensity, intensified by fortress
## proximity (halved in Chill) plus a Mission glint while the
## main moon grins. Flanks pulse gently out of phase, dimmer
## than the main moon so the hierarchy reads at a glance.
func _push_moon_glow(grin: float = 0.0) -> void:
	var night := smoothstep(0.02, 0.55, _darkness)
	var approach := _fortress_proximity * night \
		* lerpf(0.18, 0.42, _moon_eerie)
	if _moon_material != null:
		_moon_material.set_shader_parameter("intensity",
			night * (1.0 + approach + grin * 0.14 * _moon_eerie))
	if _halo_material != null:
		_halo_material.set_shader_parameter("intensity",
			_darkness * (1.0 + approach * 1.6))
	for i in _flank_materials.size():
		var phase := float(FLANK_MOONS[i][2])
		var pulse := 0.82 + 0.18 * sin(_moon_time * 0.6 + phase)
		_flank_materials[i].set_shader_parameter("intensity",
			night * lerpf(0.42, 0.58, _moon_eerie) * pulse
			* (1.0 + approach * 0.8))
		_flank_materials[i].set_shader_parameter("moon_time",
			_moon_time + phase * 7.0)
		_flank_materials[i].set_shader_parameter("eerie",
			_moon_eerie)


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
	var dusk := clampf(1.0 - absf(sun_height) / 0.26, 0.0, 1.0)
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
		_moon_light.light_energy = 0.42 * _darkness # carries the street; lanterns add warm pools
		# Near the fortress at night the moonlight itself turns
		# crimson (Mission stronger; Chill stays a calm wash).
		var crimson := _fortress_proximity * _darkness \
			* lerpf(0.35, 0.8, _moon_eerie)
		_moon_light.light_color = Color(0.66, 0.72, 0.88).lerp(
			Color(0.92, 0.38, 0.34), crimson)
		_moon_light.light_energy += 0.16 * crimson
	if _moon_mesh != null:
		_moon_mesh.visible = _darkness > 0.02
	for flank in _flank_moons:
		flank.visible = _darkness > 0.02
	if _moon_material != null:
		_refresh_moon_eerie()
		_push_moon_face_uniforms()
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
		var sky := Color(0.05, 0.06, 0.12).lerp(
			Color(0.40, 0.44, 0.47), daylight)
		sky = sky.lerp(Color(0.62, 0.44, 0.36), dusk * 0.25)
		env.background_color = sky
		env.ambient_light_color = Color(0.30, 0.33, 0.52).lerp(
			Color(0.56, 0.59, 0.61), daylight).lerp(
			Color(0.72, 0.58, 0.5), dusk * 0.18)
		env.ambient_light_energy = lerpf(0.55, 0.70, daylight) # readable ground, not solid dark blue
		# Blue-purple night fog vs warm firelight: shift the fog
		# hue indigo after dark (muted, never the old magenta
		# wash) so lantern/campfire pools read warm against it.
		env.fog_light_color = Color(0.11, 0.12, 0.24).lerp(sky, daylight)
		# Desaturate at night so earthy ground stays earthy and
		# lantern amber is the only warm saturated colour.
		env.adjustment_saturation = lerpf(0.82, 0.92, daylight) # desaturated moody grade
		env.adjustment_brightness = lerpf(1.0, 1.02, daylight)
		env.adjustment_contrast = lerpf(1.06, 1.04, daylight)
		# Gentle atmosphere only; the old 0.0042 night fog hid the
		# moon and most of the kingdom. High/Ultra get a touch
		# more depth fog; the moon/stars are fog-exempt anyway.
		var tier := Settings.effective_tier() if Settings != null else 0
		var fog_scale: float = [0.85, 1.0, 1.18, 1.3][tier]
		env.fog_density = lerpf(0.0015, 0.0016, daylight) * fog_scale
		# Re-assert ACES + tier glow (ArtBuilder sets Filmic once
		# during build; Settings owns the tier from then on).
		if env.tonemap_mode != Environment.TONE_MAPPER_ACES \
				or env.glow_enabled != (tier >= 2):
			refresh_glow()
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
