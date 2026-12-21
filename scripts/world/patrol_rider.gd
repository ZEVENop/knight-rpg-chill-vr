extends Node3D
## PatrolRider — a mounted knight riding the north road between
## Emberford and the capital gates, turning at each end.
##
## v0.3.1: horse legs and the rider use the shared Locomotion
## animator (trot gait with knee/fetlock bend; seated pose with
## bounce synced to the horse's gait phase) instead of a single
## sine swing with straight rider legs.

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")

var patrol_from: Vector3 = Vector3(2, 0, 138)
var patrol_to: Vector3 = Vector3(2, 0, 44)
var speed: float = 3.4
var _t: float = 0.0
var _direction: float = 1.0
var _speed_current: float = 0.0
var _pause_timer: float = 0.0
var _lod_timer: float = 0.0
var _player_dist: float = 0.0
var _horse_loco
var _knight_loco


func _ready() -> void:
	if has_meta("patrol_from"):
		patrol_from = get_meta("patrol_from")
	if has_meta("patrol_to"):
		patrol_to = get_meta("patrol_to")
	global_position = patrol_from
	var heading := patrol_to - patrol_from
	rotation.y = atan2(-heading.x, -heading.z)


func _ensure_locomotion() -> void:
	if _horse_loco == null:
		var body := get_node_or_null("Body") as Node3D
		if body != null and body.get_node_or_null("LegFL") != null:
			_horse_loco = LocomotionScript.new()
			_horse_loco.setup(body, {"style": "horse"})
	if _knight_loco == null:
		var visuals := get_node_or_null("RiderKnight/Visuals") as Node3D
		if visuals != null:
			_knight_loco = LocomotionScript.new()
			_knight_loco.setup(visuals, {
				"arm_l_factor": 0.22, "arm_r_factor": 0.12})


func _process(delta: float) -> void:
	var length := patrol_from.distance_to(patrol_to)
	if length < 1.0:
		return
	_lod_timer -= delta
	if _lod_timer <= 0.0:
		_lod_timer = 0.5
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			_player_dist = global_position.distance_to(player.global_position)
	# Halt at each end: rider scans the road (head turns via
	# Locomotion idle), horse stands, then turns and rides back.
	if _pause_timer > 0.0:
		_pause_timer -= delta
		_speed_current = move_toward(_speed_current, 0.0, 3.0 * delta)
		_ensure_locomotion()
		if _player_dist < 70.0:
			if _horse_loco != null:
				_horse_loco.update(delta, 0.0, true)
			if _knight_loco != null:
				_knight_loco.update(delta, 0.0, true, 0.0, {
					"seated": 1.0,
					"bounce_phase": _horse_loco.phase if _horse_loco != null else 0.0,
				})
		return
	# Ease speed near the turn-around ends, turn smoothly.
	var end_distance := minf(_t, 1.0 - _t) * length
	var target_speed := speed * clampf(end_distance / 6.0, 0.25, 1.0)
	_speed_current = move_toward(_speed_current, target_speed, 2.2 * delta)
	_t += _direction * _speed_current * delta / length
	if _t >= 1.0:
		_t = 1.0
		_direction = -1.0
		_pause_timer = 4.5
	elif _t <= 0.0:
		_t = 0.0
		_direction = 1.0
		_pause_timer = 4.5
	# Slight lateral arc so the turn reads as a ridden curve and
	# the rider does not pass through the road centre props.
	var side := (patrol_to - patrol_from).cross(Vector3.UP).normalized()
	global_position = patrol_from.lerp(patrol_to, _t) \
		+ side * sin(_t * PI) * 0.8
	var heading := (patrol_to - patrol_from) * _direction
	rotation.y = lerp_angle(rotation.y,
		atan2(-heading.x, -heading.z), delta * 2.5)
	_ensure_locomotion()
	if _player_dist > 70.0:
		return # far LOD: keep riding, skip pose work
	if _horse_loco != null:
		_horse_loco.update(delta, _speed_current, true)
	if _knight_loco != null:
		_knight_loco.update(delta, _speed_current, true, 0.0, {
			"seated": 1.0,
			"bounce_phase": _horse_loco.phase if _horse_loco != null else 0.0,
		})
