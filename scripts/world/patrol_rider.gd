extends CharacterBody3D
## PatrolRider — a mounted knight riding the north road between
## Emberford and the capital gates, turning at each end.
##
## v0.4.1: real physics (CharacterBody3D + move_and_slide,
## layer 1) in the WEST lane (x=-1.7) so the patrol never meets
## a caravan (east lane) head-on or overlaps its horse — the
## two-headed-horse screenshot. Whisker-ray avoidance steers
## around trees/signposts/player; the bridge rails physically
## keep horse + rider out of the river. Visual is the single
## animated Horse.fbx (HorseModel); rider uses Locomotion
## seated pose with bounce synced to the gait phase.

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")

var patrol_from: Vector3 = Vector3(-1.7, 0, 138)
var patrol_to: Vector3 = Vector3(-1.7, 0, 44)
var speed: float = 3.4
var _target: Vector3
var _going_to: bool = true
var _speed_current: float = 0.0
var _pause_timer: float = 0.0
var _lod_timer: float = 0.0
var _player_dist: float = 0.0
var _horse_model: HorseModel
var _knight_loco


func _ready() -> void:
	if has_meta("patrol_from"):
		patrol_from = get_meta("patrol_from")
	if has_meta("patrol_to"):
		patrol_to = get_meta("patrol_to")
	# West lane regardless of legacy meta (x was +2, caravan lane).
	patrol_from.x = -1.7
	patrol_to.x = -1.7
	global_position = patrol_from
	_target = patrol_to
	var heading := patrol_to - patrol_from
	rotation.y = atan2(-heading.x, -heading.z)
	collision_layer = 1
	collision_mask = 1
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.9
	floor_block_on_wall = false
	safe_margin = 0.04
	_horse_model = get_node_or_null("Body") as HorseModel


func _ensure_locomotion() -> void:
	if _horse_model == null:
		_horse_model = get_node_or_null("Body") as HorseModel
	if _knight_loco == null:
		var visuals := get_node_or_null("RiderKnight/Visuals") as Node3D
		if visuals != null:
			_knight_loco = LocomotionScript.new()
			_knight_loco.setup(visuals, {
				"arm_l_factor": 0.22, "arm_r_factor": 0.12})


func _physics_process(delta: float) -> void:
	_lod_timer -= delta
	if _lod_timer <= 0.0:
		_lod_timer = 0.5
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			_player_dist = global_position.distance_to(
				player.global_position)
	var desired := Vector3.ZERO
	if _pause_timer > 0.0:
		# Halt at each end: rider scans the road, horse stands.
		_pause_timer -= delta
		_speed_current = move_toward(_speed_current, 0.0, 3.0 * delta)
	else:
		var to_target := _target - global_position
		to_target.y = 0
		var dist := to_target.length()
		if dist < 1.2:
			_going_to = not _going_to
			_target = patrol_to if _going_to else patrol_from
			_pause_timer = 4.5
		else:
			var dir := to_target.normalized()
			# Ease speed near the turn-around ends.
			var target_speed := speed * clampf(dist / 7.0, 0.3, 1.0)
			_speed_current = move_toward(_speed_current,
				target_speed, 2.2 * delta)
			dir = (dir + _avoidance_steer(dir)).normalized()
			desired = dir * _speed_current
			rotation.y = lerp_angle(rotation.y,
				atan2(-dir.x, -dir.z), clampf(delta * 2.4, 0, 1))
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= 22.0 * delta
	velocity.x = move_toward(velocity.x, desired.x, 5.0 * delta)
	velocity.z = move_toward(velocity.z, desired.z, 5.0 * delta)
	move_and_slide()
	_ensure_locomotion()
	var actual := Vector2(velocity.x, velocity.z).length()
	if _horse_model != null:
		_horse_model.set_speed(actual if _pause_timer <= 0.0 else 0.0)
	if _player_dist > 70.0:
		return # far LOD: keep riding, skip pose work
	if _knight_loco != null:
		_knight_loco.update(delta, actual, true, 0.0, {
			"seated": 1.0,
			"bounce_phase": _horse_model.gait_phase \
				if _horse_model != null else 0.0,
		})


## Whisker-ray avoidance (same scheme as the caravans).
func _avoidance_steer(dir: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	if space == null:
		return Vector3.ZERO
	var exclude: Array[RID] = [get_rid()]
	var origin := global_position + Vector3(0, 1.1, 0) + dir * 1.2
	var side := Vector3(-dir.z, 0, dir.x)
	var steer := Vector3.ZERO
	for probe in [[dir, 3.6, 1.0], [dir + side * 0.55, 2.8, 0.7],
			[dir - side * 0.55, 2.8, 0.7]]:
		var probe_dir: Vector3 = (probe[0] as Vector3).normalized()
		var length := float(probe[1])
		var query := PhysicsRayQueryParameters3D.create(
			origin, origin + probe_dir * length, 1, exclude)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var hit_pos: Vector3 = hit["position"]
		if hit_pos.y < global_position.y + 0.35:
			continue
		var closeness := 1.0 - clampf(
			origin.distance_to(hit_pos) / length, 0.0, 1.0)
		var away := origin - hit_pos
		away.y = 0
		if away.length() > 0.01:
			steer += away.normalized() * closeness \
				* float(probe[2]) * 1.5
	return steer.limit_length(1.3)
