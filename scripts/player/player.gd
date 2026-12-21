class_name Player
extends CharacterBody3D
## Player — shared FPP + TPP + VR rig for the knight.
##
## One CharacterBody3D, one XROrigin3D, one XRCamera3D. With a headset
## OpenXR drives the camera (always first-person). Without one the
## same camera is mouse/touch-look FPP, or a third-person orbit
## camera behind the visible knight model (T key / CAM button).
## Movement, combat, interaction and the horse never fork per camera.

signal vr_mode_changed(active: bool)
signal camera_mode_changed(third_person: bool)
signal comfort_vignette(amount: float)

enum CameraMode { FPP, TPP }

@export var walk_speed: float = 4.2
@export var sprint_speed: float = 7.0
@export var jump_velocity: float = 6.5
@export var mouse_sensitivity: float = 0.0022
@export var snap_turn_degrees: float = 30.0
@export var use_snap_turn: bool = true
@export var smooth_turn_speed: float = 1.8
@export var respawn_point: Vector3 = Vector3(0, 1.2, 14)
@export var tpp_distance: float = 4.4
@export var tpp_mounted_distance: float = 6.8

var vr_active: bool = false
var camera_mode: int = CameraMode.FPP
var mounted_horse: Node3D = null
var spawn_position: Vector3

var _pitch: float = 0.0
var _cam_yaw: float = 0.0
var _cam_pitch: float = 0.32
var _cam_dist_current: float = 4.4
var _model_yaw: float = 0.0
var _snap_cooldown: float = 0.0
var _bob_time: float = 0.0
var _anim_time: float = 0.0
var _knight_model: Node3D

@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController
@onready var input_provider: InputProvider = $InputProvider
@onready var combat: Combat = $XROrigin3D/XRCamera3D/Combat
@onready var interactor: Interactor = $XROrigin3D/XRCamera3D/Interactor


func _ready() -> void:
	add_to_group("player")
	spawn_position = global_position
	_cam_yaw = rotation.y
	_model_yaw = rotation.y
	input_provider.register_controllers(left_controller, right_controller)
	interactor.setup(self)
	combat.died.connect(_on_died)
	# Visible knight for TPP; hidden in FPP where hands are shown.
	_knight_model = CharacterVisuals.build_knight(self, {"cape": true})
	_knight_model.name = "KnightModel"
	_knight_model.visible = false
	# Try VR first; fall back to FPP silently when no headset exists.
	if not _try_enable_vr():
		_set_fpp_mode()
	_apply_camera_mode()


func is_tpp() -> bool:
	return camera_mode == CameraMode.TPP and not vr_active


func get_camera_mode_name() -> String:
	return "tpp" if camera_mode == CameraMode.TPP else "fpp"


func set_camera_mode(mode: int) -> void:
	camera_mode = mode
	if mode == CameraMode.TPP:
		_cam_yaw = rotation.y
		_cam_pitch = clampf(0.32 - _pitch, -0.5, 1.1)
		_model_yaw = rotation.y
	else:
		# Hand the orbit yaw back to the body so FPP faces the same way.
		rotation.y = _cam_yaw
		_pitch = clampf(0.32 - _cam_pitch, -1.45, 1.45)
	_apply_camera_mode()
	camera_mode_changed.emit(is_tpp())


func set_camera_mode_by_name(mode_name: String) -> void:
	set_camera_mode(CameraMode.TPP if mode_name == "tpp" else CameraMode.FPP)


## FPP <-> TPP toggle (T key / CAM touch button). VR stays FPP.
func toggle_camera() -> void:
	if vr_active:
		return
	set_camera_mode(CameraMode.FPP if camera_mode == CameraMode.TPP
		else CameraMode.TPP)


func _apply_camera_mode() -> void:
	var tpp := is_tpp()
	if _knight_model != null:
		_knight_model.visible = tpp
	# Hands/sword/shield view-model only in FPP; the hit area and
	# interactor keep working in both cameras.
	var sword_pivot := combat.get_node_or_null("SwordPivot") as Node3D
	var shield_pivot := combat.get_node_or_null("ShieldPivot") as Node3D
	if sword_pivot != null:
		sword_pivot.visible = not tpp
	if shield_pivot != null:
		shield_pivot.visible = not tpp
	interactor.target_position = Vector3(0, 0,
		-(tpp_distance + 3.4) if tpp else -3.2)
	if not tpp and not vr_active:
		camera.position = Vector3(0, 1.62, 0)
		camera.rotation = Vector3(_pitch, 0, 0)


func _try_enable_vr() -> bool:
	var xr_interface := XRServer.find_interface("OpenXR")
	if xr_interface == null:
		return false
	if not xr_interface.is_initialized():
		if not xr_interface.initialize():
			return false
	get_viewport().use_xr = true
	vr_active = true
	input_provider.xr_active = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	vr_mode_changed.emit(true)
	_apply_camera_mode()
	return true


func _set_fpp_mode() -> void:
	get_viewport().use_xr = false
	vr_active = false
	input_provider.xr_active = false
	camera.position = Vector3(0, 1.62, 0)
	camera.rotation = Vector3(_pitch, 0, 0)
	# Touch devices have no mouse to capture; the on-screen controls
	# (scripts/ui/touch_controls.gd) drive look and movement instead.
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	vr_mode_changed.emit(false)
	_apply_camera_mode()


## Look input from the touch drag area, in radians (x = yaw, y = pitch).
func apply_look_delta(delta: Vector2) -> void:
	if vr_active:
		return
	if is_tpp():
		_cam_yaw -= delta.x
		_cam_pitch = clampf(_cam_pitch + delta.y, -0.55, 1.15)
		return
	rotate_y(-delta.x)
	_pitch = clampf(_pitch - delta.y, -1.45, 1.45)
	camera.rotation.x = _pitch


## Toggle between VR and FPP at runtime (V key). Turning VR on only
## works when a headset runtime is actually available.
func toggle_vr() -> void:
	if vr_active:
		_set_fpp_mode()
	elif not _try_enable_vr():
		push_warning("Player: no OpenXR headset available, staying in FPP")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_vr"):
		toggle_vr()
		return
	if event.is_action_pressed("toggle_camera"):
		toggle_camera()
		return
	if event.is_action_pressed("toggle_mode"):
		GameState.toggle_mode()
		return
	if DialogueManager.is_active:
		if event.is_action_pressed("dialogue_next"):
			DialogueManager.advance()
		return
	if event.is_action_pressed("interact") or event.is_action_pressed("mount"):
		interactor.try_interact()
	if event.is_action_pressed("attack"):
		combat.try_attack()
	if event.is_action_pressed("whistle"):
		_whistle_for_horse()
	if not vr_active:
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var motion := event as InputEventMouseMotion
			apply_look_delta(motion.relative * mouse_sensitivity)
		if event is InputEventMouseButton and event.pressed \
				and not TouchControls.is_touch_platform() \
				and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	combat.set_blocking(input_provider.is_blocking())
	if mounted_horse != null:
		# The horse drives; the player rides at the saddle marker.
		var saddle: Node3D = mounted_horse.get_node_or_null("Saddle")
		if saddle != null:
			global_position = saddle.global_position
		velocity = Vector3.ZERO
		_apply_horizon_lock(delta)
		if is_tpp():
			# Gently trail the camera behind the horse while riding.
			var horse_speed := Vector2(mounted_horse.velocity.x,
				mounted_horse.velocity.z).length() \
				if mounted_horse is CharacterBody3D else 0.0
			if horse_speed > 1.0:
				_cam_yaw = lerp_angle(_cam_yaw, mounted_horse.rotation.y, delta * 1.2)
			_model_yaw = mounted_horse.rotation.y
		return
	xr_origin.rotation.z = lerpf(xr_origin.rotation.z, 0.0, delta * 6.0)

	if vr_active:
		_handle_vr_turn(delta)

	var move := input_provider.get_move_vector()
	var speed := walk_speed
	if input_provider.is_sprinting() and move.y < -0.1 and combat.drain_sprint_stamina(delta):
		speed = sprint_speed
	# Move relative to facing: body yaw in FPP/VR, camera orbit yaw
	# in TPP so W always runs away from the camera.
	var facing_basis := Basis(Vector3.UP, _cam_yaw) if is_tpp() else transform.basis
	var direction := facing_basis * Vector3(move.x, 0, move.y)
	direction.y = 0.0
	direction = direction.normalized() if direction.length() > 0.01 else Vector3.ZERO

	if not is_on_floor():
		velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity") * delta
	elif Input.is_action_just_pressed("jump") and not combat.is_dead:
		velocity.y = jump_velocity

	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	move_and_slide()
	_update_head_bob(delta, direction.length() > 0.1, speed)
	if is_tpp() and direction.length() > 0.1:
		_model_yaw = lerp_angle(_model_yaw,
			atan2(-direction.x, -direction.z), delta * 10.0)


func _process(delta: float) -> void:
	if is_tpp():
		_update_tpp_camera(delta)
		_animate_knight(delta)


## Spring-arm style TPP camera: orbit behind/above the knight,
## pulled in by a physics ray so walls never clip through.
func _update_tpp_camera(delta: float) -> void:
	var head := global_position + Vector3(0, 1.72, 0)
	if mounted_horse != null:
		head = global_position + Vector3(0, 1.15, 0)
	var back := Basis(Vector3.UP, _cam_yaw) * Basis(Vector3.RIGHT, _cam_pitch) \
		* Vector3(0, 0, 1)
	var right := Basis(Vector3.UP, _cam_yaw) * Vector3(1, 0, 0)
	var wanted := tpp_mounted_distance if mounted_horse != null else tpp_distance
	var desired := head + back * wanted + right * 0.55
	var allowed := wanted
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(head, desired)
	query.exclude = [get_rid()]
	if mounted_horse is CollisionObject3D:
		query.exclude.append((mounted_horse as CollisionObject3D).get_rid())
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		allowed = maxf(0.6, head.distance_to(hit.position) - 0.25)
	# Pull in fast, ease back out slowly.
	var rate := 18.0 if allowed < _cam_dist_current else 4.0
	_cam_dist_current = lerpf(_cam_dist_current, allowed, clampf(delta * rate, 0.0, 1.0))
	var cam_pos := head + back * _cam_dist_current + right * 0.55
	camera.global_position = cam_pos
	var forward := -back
	camera.look_at(cam_pos + forward, Vector3.UP)


## Procedural knight animation: walk/run swing, idle breathing,
## jump pose, attack chop, block raise, seated riding pose.
func _animate_knight(delta: float) -> void:
	if _knight_model == null:
		return
	_knight_model.rotation.y = _model_yaw - rotation.y
	var leg_l := _knight_model.get_node("LegL") as Node3D
	var leg_r := _knight_model.get_node("LegR") as Node3D
	var arm_l := _knight_model.get_node("ArmL") as Node3D
	var arm_r := _knight_model.get_node("ArmR") as Node3D
	var ground_speed := Vector2(velocity.x, velocity.z).length()
	if mounted_horse != null:
		_knight_model.position.y = -0.52
		if mounted_horse is CharacterBody3D:
			ground_speed = Vector2(mounted_horse.velocity.x,
				mounted_horse.velocity.z).length()
		_anim_time += delta * (2.0 + ground_speed * 1.1)
		var bounce := absf(sin(_anim_time)) * 0.045 * clampf(ground_speed / 5.0, 0.0, 1.0)
		_knight_model.position.y += bounce
		leg_l.rotation.x = 1.25
		leg_r.rotation.x = 1.25
		leg_l.rotation.z = 0.32
		leg_r.rotation.z = -0.32
		arm_l.rotation.x = 0.55
		arm_r.rotation.x = 0.55
		if combat.is_blocking:
			arm_l.rotation.x = 1.35
		if combat.is_swinging():
			arm_r.rotation.x = 0.5 + 2.1 * sin(combat.swing_progress() * PI)
		return
	_knight_model.position.y = 0.0
	leg_l.rotation.z = 0.0
	leg_r.rotation.z = 0.0
	if not is_on_floor():
		leg_l.rotation.x = 0.55
		leg_r.rotation.x = -0.35
		arm_l.rotation.x = 0.7
		arm_r.rotation.x = 0.7
	elif ground_speed > 0.3:
		_anim_time += delta * ground_speed * 2.05
		var swing := sin(_anim_time) * clampf(ground_speed / sprint_speed, 0.35, 1.0) * 0.72
		leg_l.rotation.x = swing
		leg_r.rotation.x = -swing
		arm_l.rotation.x = -swing * 0.75
		arm_r.rotation.x = swing * 0.75
		_knight_model.position.y = absf(cos(_anim_time)) * 0.05
	else:
		_anim_time += delta * 1.6
		var breathe := sin(_anim_time) * 0.045
		leg_l.rotation.x = lerpf(leg_l.rotation.x, 0.0, delta * 8.0)
		leg_r.rotation.x = lerpf(leg_r.rotation.x, 0.0, delta * 8.0)
		arm_l.rotation.x = breathe
		arm_r.rotation.x = -breathe
		_knight_model.position.y = breathe * 0.35
	if combat.is_blocking:
		arm_l.rotation.x = 1.35
		_model_yaw = lerp_angle(_model_yaw, _cam_yaw, delta * 10.0)
	if combat.is_swinging():
		arm_r.rotation.x = 0.5 + 2.2 * sin(combat.swing_progress() * PI)
		_model_yaw = lerp_angle(_model_yaw, _cam_yaw, delta * 14.0)


func _handle_vr_turn(delta: float) -> void:
	var axis := input_provider.get_turn_axis()
	_snap_cooldown = maxf(0.0, _snap_cooldown - delta)
	if use_snap_turn:
		if absf(axis) > 0.7 and _snap_cooldown <= 0.0:
			rotate_y(-signf(axis) * deg_to_rad(snap_turn_degrees))
			_snap_cooldown = 0.28
			comfort_vignette.emit(0.6)
	else:
		rotate_y(-axis * smooth_turn_speed * delta)
		comfort_vignette.emit(clampf(absf(axis), 0.0, 1.0) * 0.5)


func _update_head_bob(delta: float, moving: bool, speed: float) -> void:
	if vr_active or is_tpp():
		return # Head bob in VR causes sickness; TPP camera is steady.
	if moving and is_on_floor():
		_bob_time += delta * speed * 1.6
		camera.position.y = 1.62 + sin(_bob_time) * 0.035
	else:
		camera.position.y = lerpf(camera.position.y, 1.62, delta * 8.0)


## While riding, counter the horse's body roll so the VR horizon stays
## level. In FPP this is a gentle stabilisation of the same rig.
func _apply_horizon_lock(delta: float) -> void:
	if mounted_horse == null:
		return
	var horse_roll: float = mounted_horse.rotation.z
	xr_origin.rotation.z = lerpf(xr_origin.rotation.z, -horse_roll, delta * 8.0)
	if vr_active:
		_handle_vr_turn(delta)


func _whistle_for_horse() -> void:
	var horse := get_tree().get_first_node_in_group("horse")
	if horse != null and horse.has_method("recall_to"):
		horse.recall_to(global_position)


func mount_horse(horse: Node3D) -> void:
	mounted_horse = horse


func dismount_horse() -> void:
	if mounted_horse != null:
		global_position = mounted_horse.global_position + mounted_horse.transform.basis.x * 1.6 + Vector3.UP * 0.4
	mounted_horse = null
	velocity = Vector3.ZERO


func get_hp() -> float:
	return combat.hp


func set_hp(value: float) -> void:
	combat.set_hp(value)


func _on_died() -> void:
	# Gentle MVP respawn: back to the hub, full HP, mode unchanged.
	await get_tree().create_timer(1.2).timeout
	if mounted_horse != null and mounted_horse.has_method("force_dismount"):
		mounted_horse.force_dismount()
	global_position = respawn_point
	velocity = Vector3.ZERO
	combat.respawn()
