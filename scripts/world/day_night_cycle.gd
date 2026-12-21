class_name DayNightCycle
extends Node3D
## DayNightCycle — guaranteed day -> sunset -> night -> dawn.
##
## A full cycle defaults to 8 real minutes (Settings day_speed
## scales it: slow/normal/fast), starting at 09:00, so night always
## arrives in a normal session. The sun sets through orange dusk,
## the moon and stars fade in, windows/lamps/torches glow stronger
## (via ArtBuilder.set_night_glow), and dawn returns. Runs in both
## Mission and Chill Mode; campfire rest and save/load drive it
## through set_time_hours().

signal time_changed(hours: float)

@export var day_length_seconds: float = 480.0
@export var start_hour: float = 9.0
@export var sun_path: NodePath = NodePath("Sun")
@export var environment_path: NodePath = NodePath("WorldEnvironment")

var time_hours: float = 9.0

var _sun: DirectionalLight3D
var _moon_light: DirectionalLight3D
var _moon_mesh: MeshInstance3D
var _stars: MultiMeshInstance3D
var _star_material: StandardMaterial3D
var _environment: WorldEnvironment
var _applied_hour: float = -1.0
var _darkness: float = 0.0


func _ready() -> void:
	add_to_group("day_night")
	_sun = get_node_or_null(sun_path) as DirectionalLight3D
	_environment = get_node_or_null(environment_path) as WorldEnvironment
	_build_moon_and_stars()
	time_hours = start_hour
	_apply(true)


func _build_moon_and_stars() -> void:
	_moon_light = DirectionalLight3D.new()
	_moon_light.name = "MoonLight"
	_moon_light.light_color = Color(0.95, 0.42, 0.5)
	_moon_light.light_energy = 0.0
	_moon_light.shadow_enabled = false
	add_child(_moon_light)
	_moon_mesh = MeshInstance3D.new()
	_moon_mesh.name = "Moon"
	var moon_sphere := SphereMesh.new()
	moon_sphere.radius = 23.0
	moon_sphere.height = 46.0
	moon_sphere.radial_segments = 20
	moon_sphere.rings = 12
	var moon_material := StandardMaterial3D.new()
	moon_material.albedo_color = Color(0.88, 0.16, 0.14)
	moon_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	moon_material.emission_enabled = true
	moon_material.emission = Color(0.95, 0.2, 0.16)
	moon_material.emission_energy_multiplier = 1.35
	moon_sphere.material = moon_material
	_moon_mesh.mesh = moon_sphere
	_moon_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_moon_mesh)
	_build_demon_moon_face()
	# Star dome: one MultiMesh draw call, alpha driven by darkness.
	_star_material = StandardMaterial3D.new()
	_star_material.albedo_color = Color(1, 1, 1, 0)
	_star_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_star_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_star_material.emission_enabled = true
	_star_material.emission = Color.WHITE
	_star_material.emission_energy_multiplier = 1.6
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 0.55
	star_mesh.height = 1.1
	star_mesh.radial_segments = 6
	star_mesh.rings = 4
	star_mesh.material = _star_material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = star_mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	multimesh.instance_count = 420
	for i in 420:
		var azimuth := rng.randf_range(0.0, TAU)
		var elevation := asin(rng.randf_range(0.06, 1.0))
		var radius := 315.0
		var pos := Vector3(
			cos(elevation) * cos(azimuth) * radius,
			sin(elevation) * radius,
			cos(elevation) * sin(azimuth) * radius - 45.0)
		var scale_factor := rng.randf_range(0.6, 1.9)
		multimesh.set_instance_transform(i, Transform3D(
			Basis().scaled(Vector3.ONE * scale_factor), pos))
	_stars = MultiMeshInstance3D.new()
	_stars.name = "Stars"
	_stars.multimesh = multimesh
	_stars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_stars)


## Sculpted grinning face + fiery rays on the Demon Blood Moon.
func _build_demon_moon_face() -> void:
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = Color(0.16, 0.02, 0.05)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.72, 0.25)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.55, 0.15)
	glow.emission_energy_multiplier = 2.2
	# Face features sit on the -Z face of the moon sphere; the moon
	# look_at()s the world centre so the grin looms over the kingdom.
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var eye_mesh := SphereMesh.new()
		eye_mesh.radius = 2.6
		eye_mesh.height = 5.2
		eye_mesh.material = glow
		eye.mesh = eye_mesh
		eye.position = Vector3(side * 7.5, 4.5, -20.5)
		eye.scale = Vector3(1.25, 0.62, 0.4)
		eye.rotation.z = side * deg_to_rad(-18)
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_moon_mesh.add_child(eye)
		var brow := MeshInstance3D.new()
		var brow_mesh := CapsuleMesh.new()
		brow_mesh.radius = 1.1
		brow_mesh.height = 8.0
		brow_mesh.material = dark
		brow.mesh = brow_mesh
		brow.position = Vector3(side * 7.5, 8.6, -20.8)
		brow.rotation.z = deg_to_rad(90) + side * deg_to_rad(24)
		brow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_moon_mesh.add_child(brow)
	# Wide grinning mouth: dark capsule arc + fang cones.
	var mouth := MeshInstance3D.new()
	var mouth_mesh := TorusMesh.new()
	mouth_mesh.inner_radius = 8.6
	mouth_mesh.outer_radius = 10.4
	mouth_mesh.rings = 24
	mouth_mesh.ring_segments = 8
	mouth_mesh.material = dark
	mouth.mesh = mouth_mesh
	mouth.position = Vector3(0, -1.5, -20.2)
	mouth.scale = Vector3(1.15, 0.72, 0.35)
	mouth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_moon_mesh.add_child(mouth)
	for i in 7:
		var fang := MeshInstance3D.new()
		var fang_mesh := CylinderMesh.new()
		fang_mesh.top_radius = 0.05
		fang_mesh.bottom_radius = 0.85
		fang_mesh.height = 3.4
		fang_mesh.radial_segments = 6
		fang_mesh.material = glow
		fang.mesh = fang_mesh
		var fx := -8.4 + i * 2.8
		fang.position = Vector3(fx, -7.6 + absf(fx) * 0.16, -20.6)
		fang.rotation.x = PI
		fang.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_moon_mesh.add_child(fang)
	# Fiery rays around the rim.
	for i in 12:
		var ray := MeshInstance3D.new()
		var ray_mesh := CylinderMesh.new()
		ray_mesh.top_radius = 0.1
		ray_mesh.bottom_radius = 1.7
		ray_mesh.height = 11.0
		ray_mesh.radial_segments = 6
		ray_mesh.material = glow
		ray.mesh = ray_mesh
		var angle := TAU * float(i) / 12.0
		ray.position = Vector3(cos(angle) * 27.0, sin(angle) * 27.0, 2.0)
		ray.rotation.z = angle - PI / 2.0
		ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_moon_mesh.add_child(ray)


func _process(delta: float) -> void:
	if day_length_seconds <= 0.0 or GameState.controls_locked:
		return
	var speed := Settings.day_speed if Settings != null else 1.0
	set_time_hours(time_hours + delta * 24.0 / day_length_seconds * speed)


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
	var target := 7.0
	var slept := fposmod(target - time_hours, 24.0)
	if slept < 1.0:
		slept += 24.0
	set_time_hours(target)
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
	var daylight := clampf(sin(sun_angle), 0.0, 1.0)
	# Smooth darkness: ramps through dusk/dawn, full at deep night.
	_darkness = clampf(1.0 - daylight * 1.3, 0.0, 1.0)
	_darkness = _darkness * _darkness * (3.0 - 2.0 * _darkness)
	var dusk := clampf(1.0 - absf(sin(sun_angle)), 0.0, 1.0) \
		* clampf(daylight * 3.0, 0.0, 1.0)
	if _sun != null:
		_sun.rotation = Vector3(-sun_angle, deg_to_rad(-35.0), 0.0)
		_sun.light_energy = lerpf(0.0, 1.18, daylight)
		_sun.light_color = Color(1.0, 0.55, 0.34).lerp(
			Color(1.0, 0.96, 0.88), clampf(daylight * 1.6, 0.0, 1.0))
		_sun.visible = daylight > 0.015
	# Moon opposite the sun, up all night.
	var moon_angle := sun_angle + PI
	if _moon_light != null:
		_moon_light.rotation = Vector3(-moon_angle, deg_to_rad(28.0), 0.0)
		_moon_light.light_energy = 0.52 * _darkness
	if _moon_mesh != null:
		# Demon Moon looms in the northern sky over the road/castle,
		# rising through the evening and sinking before dawn.
		var moon_height := clampf(sin(moon_angle), 0.12, 1.0)
		_moon_mesh.scale = Vector3.ONE * 1.85
		_moon_mesh.position = Vector3(-70.0, 55.0 + moon_height * 95.0,
			-300.0)
		_moon_mesh.visible = _darkness > 0.04
		if _moon_mesh.visible:
			_moon_mesh.look_at(Vector3(0, 10, 60), Vector3.UP)
	if _stars != null:
		_stars.visible = _darkness > 0.04
		_star_material.albedo_color.a = _darkness
	if _environment != null and _environment.environment != null:
		var env := _environment.environment
		var sky := Color(0.09, 0.03, 0.16).lerp(Color(0.45, 0.68, 0.88), daylight)
		sky = sky.lerp(Color(0.96, 0.52, 0.3), dusk * 0.5)
		env.background_color = sky
		if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
			sky_mat.sky_top_color = Color(0.05, 0.015, 0.13).lerp(
				Color(0.16, 0.42, 0.85), daylight).lerp(
				Color(0.8, 0.38, 0.28), dusk * 0.55)
			sky_mat.sky_horizon_color = Color(0.16, 0.05, 0.2).lerp(
				Color(0.72, 0.85, 0.98), daylight).lerp(
				Color(0.99, 0.58, 0.34), dusk * 0.7)
			sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
			sky_mat.energy_multiplier = lerpf(0.32, 1.0, daylight)
		env.ambient_light_color = sky.lerp(Color.WHITE, 0.32)
		env.ambient_light_energy = lerpf(0.34, 0.85, daylight)
		env.fog_light_color = sky
		env.fog_density = lerpf(0.0042, 0.0026, daylight)
	# Windows/lamps/torches glow harder as it gets dark.
	var art := get_tree().get_first_node_in_group("art_builder")
	if art != null and art.has_method("set_night_glow"):
		art.set_night_glow(_darkness)
	# Monster eyes burn brighter under the Demon Moon in Mission Mode.
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy.has_method("set_eye_glow"):
			enemy.set_eye_glow(_darkness, not GameState.is_chill())
