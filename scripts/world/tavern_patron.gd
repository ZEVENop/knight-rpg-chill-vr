extends CharacterBody3D
## TavernPatron — living-tavern actor: seated patrons who drink,
## chat and periodically leave/re-enter, the barkeep, the lute
## musician, and outdoor villagers who walk to house doors.
##
## Movement is waypoint following (no pathfinding needed indoors);
## walking/idle uses the shared Locomotion animator, seated and
## gesture poses are layered on top each frame. Roles:
##   "patron"   sit -> drink/talk -> walk out -> away -> return
##   "barkeep"  behind the counter; USE opens the tavern menu
##   "musician" seated lute strumming in the corner
##   "walker"   outdoor loop: plaza <-> door, despawn at the door

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")

enum State { SEATED, TO_DOOR, AWAY, TO_SEAT, IDLE, WALKING, HIDDEN }

var role: String = "patron"
var display_name: String = "Patron"
var line: String = "Fine evening, knight."
var seat_pos: Vector3 = Vector3.ZERO
var seat_yaw: float = 0.0
var path_out: Array = [] # Array[Vector3] seat -> ... -> door
var walk_points: Array = [] # walker loop points (door is last)
var walk_speed: float = 1.35
var state: int = State.SEATED

var _loco: RefCounted
var _visuals: Node3D
var _head: Node3D
var _timer: float = 0.0
var _anim_time: float = 0.0
var _drink_timer: float = 0.0
var _drink_cycle: float = 7.0
var _talk_phase: float = 0.0
var _path: Array = []
var _path_index: int = 0
var _speed_now: float = 0.0
var _lute_timer: float = 4.0
var _walker_to_door: bool = true
var _label: Label3D
var _label_timer: float = 0.0
var _player_dist: float = 0.0
var _anim_accum: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = hash(display_name) + 20261221
	_visuals = get_node_or_null("Visuals") as Node3D
	if _visuals != null:
		_loco = LocomotionScript.new()
		_loco.setup(_visuals, {"arm_r_factor": 0.4})
		_head = _visuals.find_child("HeadPivot", true, false) as Node3D
		if role in ["patron", "barkeep"]:
			_attach_mug()
		if role == "musician":
			_attach_lute()
	_talk_phase = _rng.randf_range(0.0, TAU)
	_drink_cycle = _rng.randf_range(5.0, 10.0)
	match role:
		"patron":
			state = State.SEATED
			global_position = seat_pos
			rotation.y = seat_yaw
			_timer = _rng.randf_range(35.0, 80.0)
		"musician":
			state = State.SEATED
			global_position = seat_pos
			rotation.y = seat_yaw
		"walker":
			state = State.WALKING
			_path = walk_points.duplicate()
			_path_index = 0
			if not _path.is_empty():
				global_position = _path[0]
				_path_index = 1
		_:
			state = State.IDLE


func get_interact_prompt() -> String:
	if role == "barkeep":
		return "Order from " + display_name
	return "Talk to " + display_name


func interact(_player: Node3D) -> void:
	if role == "barkeep":
		var menu := get_tree().get_first_node_in_group("tavern_menu")
		if menu != null and menu.has_method("open"):
			menu.open(display_name)
		return
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast("%s: “%s”" % [display_name, line])
	AudioManager.play_sfx("dialogue_blip", -9.0)
	_drink_timer = 1.4 # raise a mug to the knight


# ------------------------------------------------------------------
# State changes (also the test surface)
# ------------------------------------------------------------------

func begin_leave() -> void:
	if role != "patron" or state != State.SEATED:
		return
	state = State.TO_DOOR
	_path = path_out.duplicate()
	_path_index = 0


func begin_return() -> void:
	if role != "patron" or state != State.AWAY:
		return
	visible = true
	_set_collision(true)
	state = State.TO_SEAT
	_path = path_out.duplicate()
	_path.reverse()
	_path_index = 0
	if not _path.is_empty():
		global_position = _path[0]
		_path_index = 1
	AudioManager.play_sfx_3d("door_creak", global_position, -10.0)


func _on_path_finished() -> void:
	match state:
		State.TO_DOOR:
			state = State.AWAY
			visible = false
			_set_collision(false)
			_timer = _rng.randf_range(25.0, 55.0)
			AudioManager.play_sfx_3d("door_creak",
				global_position, -10.0)
		State.TO_SEAT:
			state = State.SEATED
			global_position = seat_pos
			rotation.y = seat_yaw
			_timer = _rng.randf_range(40.0, 90.0)
		State.WALKING:
			if _walker_to_door:
				# Reached the door: slip inside for a while, then
				# walk back out along the reversed loop.
				state = State.HIDDEN
				visible = false
				_set_collision(false)
				_timer = _rng.randf_range(18.0, 40.0)
				AudioManager.play_sfx_3d("door_creak",
					global_position, -12.0)
			else:
				# Back at the plaza: linger, then visit again.
				state = State.IDLE
				_timer = _rng.randf_range(8.0, 18.0)


func _set_collision(enabled: bool) -> void:
	var shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape != null:
		shape.disabled = not enabled


# ------------------------------------------------------------------
# Per-frame behaviour + animation
# ------------------------------------------------------------------

func _process(delta: float) -> void:
	_anim_time += delta
	# Name labels: hide when far, and when so close they'd fill
	# the screen (seated patrons beside the player).
	_label_timer -= delta
	if _label_timer <= 0.0:
		_label_timer = 0.4
		if _label == null:
			_label = get_node_or_null("Label") as Label3D
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			_player_dist = global_position.distance_to(
				player.global_position)
		if _label != null:
			_label.visible = visible and _player_dist > 2.3 \
				and _player_dist < 26.0
	_speed_now = 0.0
	match state:
		State.IDLE:
			if role == "walker":
				_timer -= delta
				if _timer <= 0.0:
					_walker_to_door = true
					state = State.WALKING
					_path = walk_points.duplicate()
					_path_index = 1
		State.SEATED:
			if role == "patron":
				_timer -= delta
				if _timer <= 0.0:
					begin_leave()
		State.AWAY, State.HIDDEN:
			_timer -= delta
			if _timer <= 0.0:
				if role == "patron":
					begin_return()
				else:
					# Walker re-emerges and heads back along the loop.
					_walker_to_door = false
					visible = true
					_set_collision(true)
					state = State.WALKING
					_path = walk_points.duplicate()
					_path.reverse()
					_path_index = 1
					global_position = _path[0]
					AudioManager.play_sfx_3d("door_creak",
						global_position, -12.0)
		State.TO_DOOR, State.TO_SEAT, State.WALKING:
			_follow_path(delta)
	_animate(delta)


func _follow_path(delta: float) -> void:
	if _path_index >= _path.size():
		_on_path_finished()
		return
	var target: Vector3 = _path[_path_index]
	var to_target := target - global_position
	to_target.y = 0.0
	if to_target.length() < 0.35:
		_path_index += 1
		if _path_index >= _path.size():
			_on_path_finished()
		return
	var direction := to_target.normalized()
	global_position += direction * walk_speed * delta
	global_position.y = lerpf(global_position.y, target.y,
		clampf(delta * 8.0, 0.0, 1.0))
	rotation.y = lerp_angle(rotation.y,
		atan2(-direction.x, -direction.z), clampf(delta * 7.0, 0.0, 1.0))
	_speed_now = walk_speed


func _animate(delta: float) -> void:
	if _loco == null or _visuals == null:
		return
	# Distance LOD: state/timers keep running cheaply, but the
	# skeletal pose is skipped when nobody can see it (perf).
	_anim_accum += delta
	if _player_dist > 65.0:
		return
	delta = _anim_accum
	_anim_accum = 0.0
	var seated := 1.0 if state == State.SEATED else 0.0
	var overrides := {"seated": seated}
	# Drinking: periodic mug raise (patrons + barkeep toast).
	_drink_cycle -= delta
	if _drink_cycle <= 0.0:
		_drink_cycle = _rng.randf_range(6.0, 12.0)
		if state == State.SEATED or role == "barkeep":
			_drink_timer = 1.6
			if _player_near(13.0) and _rng.randf() < 0.5:
				AudioManager.play_sfx_3d("mug_clink",
					global_position + Vector3(0, 1.2, 0), -14.0)
	var raise := 0.0
	if _drink_timer > 0.0:
		_drink_timer -= delta
		raise = sin(clampf(1.0 - _drink_timer / 1.6, 0.0, 1.0) * PI)
	match role:
		"musician":
			var strum := sin(_anim_time * 7.0) * 0.22
			overrides["arm_r"] = Vector3(0.72 + strum, 0.15, 1.05)
			overrides["arm_r_weight"] = 1.0
			overrides["arm_l"] = Vector3(0.95, -0.2, 0.55)
			overrides["arm_l_weight"] = 1.0
			_lute_timer -= delta
			if _lute_timer <= 0.0:
				_lute_timer = _rng.randf_range(7.0, 11.0)
				if _player_near(16.0):
					AudioManager.play_sfx_3d("lute_tune",
						global_position + Vector3(0, 1.3, 0), -13.0)
		"barkeep":
			# Serving gestures: wipe, reach, raise a mug.
			var serve := sin(_anim_time * 0.9 + _talk_phase)
			overrides["arm_r"] = Vector3(
				lerpf(0.45 + serve * 0.18, 0.55, raise),
				0.1, lerpf(0.7, 2.1, raise))
			overrides["arm_r_weight"] = 1.0
			overrides["arm_l"] = Vector3(0.4 - serve * 0.15, -0.1, 0.6)
			overrides["arm_l_weight"] = 0.8
		"walker":
			if state == State.IDLE:
				# Plaza chat while lingering between house visits.
				var chat := sin(_anim_time * 2.2 + _talk_phase) \
					* maxf(0.0, sin(_anim_time * 0.4 + _talk_phase))
				overrides["arm_r"] = Vector3(0.55 + chat * 0.4, 0.12,
					0.85 + chat * 0.35)
				overrides["arm_r_weight"] = 0.9
				overrides["arm_l"] = Vector3(0.4 - chat * 0.25, -0.12, 0.7)
				overrides["arm_l_weight"] = 0.8
		"patron":
			if state == State.SEATED:
				# Talk gestures with the free hand.
				var talk := sin(_anim_time * 2.3 + _talk_phase) \
					* maxf(0.0, sin(_anim_time * 0.37 + _talk_phase))
				overrides["arm_l"] = Vector3(0.55 + talk * 0.35,
					-0.15, 0.8 + talk * 0.4)
				overrides["arm_l_weight"] = 0.9
				overrides["arm_r"] = Vector3(
					lerpf(0.62, 0.55, raise), 0.1,
					lerpf(0.75, 2.15, raise))
				overrides["arm_r_weight"] = 1.0
	_loco.update(delta, _speed_now, true, 0.0, overrides)
	if state == State.SEATED:
		# Stool height: seated pose root_y is for a horse; a tavern
		# stool wants the hips a touch higher than the log seat.
		_visuals.position.y = -0.40 + sin(_anim_time * 1.7
			+ _talk_phase) * 0.008
		if _head != null:
			# Head bob / look at tablemates while chatting.
			_head.rotation.x += sin(_anim_time * 2.1
				+ _talk_phase) * 0.05
			_head.rotation.y += sin(_anim_time * 0.5
				+ _talk_phase) * 0.28
	elif role == "musician":
		pass
	else:
		_visuals.position.y = float(
			_loco.current_pose.get("bob_y", 0.0))


func _player_near(distance: float) -> bool:
	var player := get_tree().get_first_node_in_group("player")
	return player != null and global_position.distance_to(
		player.global_position) < distance


func _attach_mug() -> void:
	var arm := _visuals.find_child("ArmR", true, false) as Node3D
	if arm == null:
		return
	var host: Node3D = arm.get_node_or_null("ForearmPivot") as Node3D
	if host == null:
		host = arm
	var mug := Node3D.new()
	mug.name = "Mug"
	mug.position = Vector3(0, -0.42, -0.05) if host != arm \
		else Vector3(0, -0.82, -0.05)
	host.add_child(mug)
	var body := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.06
	mesh.bottom_radius = 0.05
	mesh.height = 0.14
	mesh.radial_segments = 10
	mesh.material = PixelMaterials.named("wood_planks")
	body.mesh = mesh
	mug.add_child(body)
	var foam := MeshInstance3D.new()
	var foam_mesh := CylinderMesh.new()
	foam_mesh.top_radius = 0.055
	foam_mesh.bottom_radius = 0.055
	foam_mesh.height = 0.03
	foam_mesh.radial_segments = 10
	foam_mesh.material = PixelMaterials.flat(Color(0.8, 0.7, 0.5), 0.1)
	foam.mesh = foam_mesh
	foam.position.y = 0.08
	mug.add_child(foam)


func _attach_lute() -> void:
	var arm := _visuals.find_child("ArmL", true, false) as Node3D
	if arm == null:
		return
	var lute := Node3D.new()
	lute.name = "Lute"
	lute.position = Vector3(0.1, -0.55, -0.28)
	lute.rotation = Vector3(deg_to_rad(-18), deg_to_rad(24),
		deg_to_rad(38))
	arm.add_child(lute)
	var body := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.21
	sphere.height = 0.42
	sphere.radial_segments = 14
	sphere.rings = 10
	sphere.material = PixelMaterials.named("wood_planks",
		Vector3.ONE, Color(0.95, 0.72, 0.5))
	body.mesh = sphere
	body.scale = Vector3(1.0, 1.25, 0.45)
	lute.add_child(body)
	var hole := MeshInstance3D.new()
	var hole_mesh := CylinderMesh.new()
	hole_mesh.top_radius = 0.06
	hole_mesh.bottom_radius = 0.06
	hole_mesh.height = 0.02
	hole_mesh.radial_segments = 12
	hole_mesh.material = PixelMaterials.flat(Color(0.12, 0.07, 0.04))
	hole.mesh = hole_mesh
	hole.rotation.x = deg_to_rad(90)
	hole.position = Vector3(0, 0.05, -0.1)
	lute.add_child(hole)
	var neck := MeshInstance3D.new()
	var neck_mesh := CylinderMesh.new()
	neck_mesh.top_radius = 0.025
	neck_mesh.bottom_radius = 0.035
	neck_mesh.height = 0.55
	neck_mesh.radial_segments = 8
	neck_mesh.material = PixelMaterials.named("bark")
	neck.mesh = neck_mesh
	neck.position = Vector3(0, 0.48, -0.03)
	lute.add_child(neck)
