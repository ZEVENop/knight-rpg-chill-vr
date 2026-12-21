extends Node
## Settings — player-facing options, persisted to user://settings.cfg.
##
## Graphics quality, FPS limit, camera, sword grip, look sensitivity,
## day/night speed and audio volumes. Every change applies live and
## saves immediately. Other systems read values from here and listen
## to [signal settings_changed]; nothing caches its own copy.

signal settings_changed(key: String)

const CONFIG_PATH: String = "user://settings.cfg"
const GRIPS: Array[String] = ["one_hand", "two_hand", "reverse"]
const QUALITY_NAMES: Array[String] = ["Low", "Medium", "High", "Ultra"]
## Resolution scale per effective tier (Low/Medium/High/Ultra).
const QUALITY_SCALE: Array[float] = [0.5, 0.62, 0.8, 1.0]

## -1 = Auto (FPS governor in PerfManager), 0 = Low, 1 = Medium,
## 2 = High, 3 = Ultra. Old saves (0/1/2) keep their meaning;
## Auto is the default for new players so weak phones stay smooth.
var quality: int = -1
## Tier the Auto governor currently picked; PerfManager writes it.
## Start at Low: a weak phone must be smooth from the first
## frame; PerfManager's governor only steps UP on proven FPS.
var auto_tier: int = 0
var emergency_scale: float = 1.0 # governor rescue, <1 when FPS collapses
## 0 = unlimited, otherwise 30 / 60 / 120.
var fps_limit: int = 60
## "fpp" or "tpp" — preferred camera, applied on spawn/load.
var camera_mode: String = "fpp"
## "one_hand", "two_hand" or "reverse".
var grip_style: String = "one_hand"
## Multiplier on the base look sensitivity (0.4 .. 2.0).
var look_sensitivity: float = 1.0
## Multiplier on the day/night cycle speed (0.5 slow, 1 normal, 2.5 fast).
var day_speed: float = 1.0
var music_volume: float = 0.8
var music_muted: bool = false
var sfx_volume: float = 0.9
var sfx_muted: bool = false
var ambience_enabled: bool = true
var fps_counter: bool = false

var _loading: bool = false


func _ready() -> void:
	ensure_audio_buses()
	load_settings()
	apply_all()


## Audio buses are created in code so no binary bus layout is needed.
static func ensure_audio_buses() -> void:
	for bus_name in ["Music", "SFX", "Ambience"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var index := AudioServer.bus_count
			AudioServer.add_bus(index)
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, "Master")


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		return
	_loading = true
	quality = clampi(int(config.get_value("settings", "quality", quality)), -1, 3)
	fps_limit = int(config.get_value("settings", "fps_limit", fps_limit))
	camera_mode = String(config.get_value("settings", "camera_mode", camera_mode))
	grip_style = String(config.get_value("settings", "grip_style", grip_style))
	if grip_style not in GRIPS:
		grip_style = "one_hand"
	look_sensitivity = clampf(float(config.get_value(
		"settings", "look_sensitivity", look_sensitivity)), 0.4, 2.0)
	day_speed = clampf(float(config.get_value(
		"settings", "day_speed", day_speed)), 0.25, 4.0)
	music_volume = clampf(float(config.get_value(
		"settings", "music_volume", music_volume)), 0.0, 1.0)
	music_muted = bool(config.get_value("settings", "music_muted", music_muted))
	sfx_volume = clampf(float(config.get_value(
		"settings", "sfx_volume", sfx_volume)), 0.0, 1.0)
	sfx_muted = bool(config.get_value("settings", "sfx_muted", sfx_muted))
	ambience_enabled = bool(config.get_value(
		"settings", "ambience_enabled", ambience_enabled))
	fps_counter = bool(config.get_value("settings", "fps_counter", fps_counter))
	_loading = false


func save_settings() -> void:
	if _loading:
		return
	var config := ConfigFile.new()
	config.set_value("settings", "quality", quality)
	config.set_value("settings", "fps_limit", fps_limit)
	config.set_value("settings", "camera_mode", camera_mode)
	config.set_value("settings", "grip_style", grip_style)
	config.set_value("settings", "look_sensitivity", look_sensitivity)
	config.set_value("settings", "day_speed", day_speed)
	config.set_value("settings", "music_volume", music_volume)
	config.set_value("settings", "music_muted", music_muted)
	config.set_value("settings", "sfx_volume", sfx_volume)
	config.set_value("settings", "sfx_muted", sfx_muted)
	config.set_value("settings", "ambience_enabled", ambience_enabled)
	config.set_value("settings", "fps_counter", fps_counter)
	config.save(CONFIG_PATH)


## Single entry point used by the settings menu: set, apply, persist.
func set_value(key: String, value: Variant) -> void:
	match key:
		"quality":
			quality = clampi(int(value), -1, 3)
			apply_quality()
		"fps_limit":
			fps_limit = int(value)
			apply_fps_limit()
		"camera_mode":
			camera_mode = "tpp" if String(value) == "tpp" else "fpp"
		"grip_style":
			grip_style = String(value) if String(value) in GRIPS else "one_hand"
		"look_sensitivity":
			look_sensitivity = clampf(float(value), 0.4, 2.0)
		"day_speed":
			day_speed = clampf(float(value), 0.25, 4.0)
		"music_volume":
			music_volume = clampf(float(value), 0.0, 1.0)
			apply_audio()
		"music_muted":
			music_muted = bool(value)
			apply_audio()
		"sfx_volume":
			sfx_volume = clampf(float(value), 0.0, 1.0)
			apply_audio()
		"sfx_muted":
			sfx_muted = bool(value)
			apply_audio()
		"ambience_enabled":
			ambience_enabled = bool(value)
			apply_audio()
		"fps_counter":
			fps_counter = bool(value)
		_:
			return
	save_settings()
	settings_changed.emit(key)


func get_value(key: String) -> Variant:
	match key:
		"quality": return quality
		"fps_limit": return fps_limit
		"camera_mode": return camera_mode
		"grip_style": return grip_style
		"look_sensitivity": return look_sensitivity
		"day_speed": return day_speed
		"music_volume": return music_volume
		"music_muted": return music_muted
		"sfx_volume": return sfx_volume
		"sfx_muted": return sfx_muted
		"ambience_enabled": return ambience_enabled
		"fps_counter": return fps_counter
	return null


func export_dict() -> Dictionary:
	return {
		"quality": quality, "fps_limit": fps_limit,
		"camera_mode": camera_mode, "grip_style": grip_style,
		"look_sensitivity": look_sensitivity, "day_speed": day_speed,
		"music_volume": music_volume, "music_muted": music_muted,
		"sfx_volume": sfx_volume, "sfx_muted": sfx_muted,
		"ambience_enabled": ambience_enabled, "fps_counter": fps_counter,
	}


func import_dict(data: Dictionary) -> void:
	for key in data:
		set_value(key, data[key])


func apply_all() -> void:
	apply_fps_limit()
	apply_audio()
	apply_quality()


func apply_fps_limit() -> void:
	Engine.max_fps = fps_limit
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if fps_limit != 0
		else DisplayServer.VSYNC_DISABLED)


func apply_audio() -> void:
	ensure_audio_buses()
	_set_bus("Music", music_volume, music_muted)
	_set_bus("SFX", sfx_volume, sfx_muted)
	_set_bus("Ambience", 0.9 if ambience_enabled else 0.0, not ambience_enabled)


func _set_bus(bus_name: String, volume: float, muted: bool) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, muted or volume <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.001)))


## Tier actually in force (Auto resolves through the governor).
func effective_tier() -> int:
	if quality < 0:
		return clampi(auto_tier, 0, 3)
	return clampi(quality, 0, 3)


func quality_name() -> String:
	if quality < 0:
		return "Auto (%s)" % QUALITY_NAMES[effective_tier()]
	return QUALITY_NAMES[effective_tier()]


## Resolution scale + MSAA + shadows + light/decor tiers. The scene
## registers lights in group "quality_lights" (meta "tier": 0 always,
## 1 medium+, 2 high only) and small decor in "decor_density"
## (same tier meaning), so quality changes are a visibility sweep.
## PerfManager additionally caps lights by distance and culls far
## meshes/actors; when it is present it owns light visibility, so
## here we only force-hide lights above the tier.
func apply_quality() -> void:
	var tier := effective_tier()
	var viewport := get_viewport()
	if viewport != null:
		viewport.scaling_3d_scale = QUALITY_SCALE[tier] * emergency_scale
		# MSAA is a phone killer in Compatibility; only the manual
		# Ultra (desktop) tier pays for it.
		viewport.msaa_3d = Viewport.MSAA_2X if tier >= 3 \
			else Viewport.MSAA_DISABLED
	# Directional shadow atlas: the single biggest fixed GPU cost
	# after resolution. Low keeps a small atlas but no sun shadow.
	RenderingServer.directional_shadow_atlas_set_size(
		[512, 512, 1024, 2048][tier], true)
	if not is_inside_tree():
		return
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle != null:
		var sun := cycle.get_node_or_null("Sun") as DirectionalLight3D
		if sun != null:
			# Real-time sun shadows OFF on every mobile tier
			# (blob shadows ground the actors); Ultra only.
			sun.shadow_enabled = tier >= 3 and not get_tree().paused
			sun.directional_shadow_max_distance = \
				[0.0, 0.0, 0.0, 90.0][tier]
	var perf_owns_lights := get_tree().get_first_node_in_group(
		"perf_manager") != null
	for light in get_tree().get_nodes_in_group("quality_lights"):
		if light is Light3D:
			(light as Light3D).shadow_enabled = false
		var light_tier := int(light.get_meta("tier", 0))
		if light_tier > tier:
			(light as Node3D).visible = false
		elif not perf_owns_lights:
			(light as Node3D).visible = true
	for decor in get_tree().get_nodes_in_group("decor_density"):
		var decor_tier := int(decor.get_meta("tier", 0))
		(decor as Node3D).visible = tier >= decor_tier
