class_name DayNightCycle
extends Node3D
## DayNightCycle — sun rotation, sky and light colour by time of day.
##
## Runs in both Mission and Chill Mode. Campfire rest and save/load
## drive it through set_time_hours(). A full day defaults to
## 10 real minutes; set day_length_seconds to 0 to freeze time.

signal time_changed(hours: float)

@export var day_length_seconds: float = 600.0
@export var start_hour: float = 9.0
@export var sun_path: NodePath = NodePath("Sun")
@export var environment_path: NodePath = NodePath("WorldEnvironment")

var time_hours: float = 9.0

var _sun: DirectionalLight3D
var _environment: WorldEnvironment


func _ready() -> void:
	add_to_group("day_night")
	_sun = get_node_or_null(sun_path) as DirectionalLight3D
	_environment = get_node_or_null(environment_path) as WorldEnvironment
	time_hours = start_hour
	_apply()


func _process(delta: float) -> void:
	if day_length_seconds <= 0.0:
		return
	set_time_hours(time_hours + delta * 24.0 / day_length_seconds)


func get_time_hours() -> float:
	return time_hours


func set_time_hours(hours: float) -> void:
	time_hours = fposmod(hours, 24.0)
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
	return time_hours < 6.0 or time_hours > 19.0


func _apply() -> void:
	# Sun angle: 06:00 sunrise, 12:00 noon, 18:00 sunset.
	var sun_angle := (time_hours - 6.0) / 12.0 * PI
	if _sun != null:
		_sun.rotation = Vector3(-sun_angle, deg_to_rad(-35.0), 0.0)
		var daylight := clampf(sin(sun_angle), 0.0, 1.0)
		_sun.light_energy = lerpf(0.12, 1.15, daylight)
		_sun.light_color = Color(1.0, 0.62, 0.42).lerp(Color(1.0, 0.96, 0.88), daylight)
		_sun.visible = time_hours > 5.0 and time_hours < 19.5
	if _environment != null and _environment.environment != null:
		var env := _environment.environment
		var daylight := clampf(sin(sun_angle), 0.0, 1.0)
		var dusk := clampf(1.0 - absf(sin(sun_angle)), 0.0, 1.0) * daylight
		var sky := Color(0.03, 0.05, 0.12).lerp(Color(0.45, 0.68, 0.88), daylight)
		sky = sky.lerp(Color(0.95, 0.55, 0.35), dusk * 0.45)
		env.background_color = sky
		if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
			sky_mat.sky_top_color = Color(0.02, 0.04, 0.14).lerp(
				Color(0.16, 0.42, 0.85), daylight).lerp(
				Color(0.85, 0.42, 0.3), dusk * 0.5)
			sky_mat.sky_horizon_color = Color(0.05, 0.07, 0.18).lerp(
				Color(0.72, 0.85, 0.98), daylight).lerp(
				Color(0.98, 0.6, 0.38), dusk * 0.65)
			sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
		env.ambient_light_color = sky.lerp(Color.WHITE, 0.35)
		env.ambient_light_energy = lerpf(0.25, 0.75, daylight)
		env.fog_light_color = sky
