class_name Player
extends CharacterBody3D
## Player — shared FPP + VR rig for the knight.
##
## One CharacterBody3D, one XROrigin3D, one XRCamera3D. With a headset
## OpenXR drives the camera and thumbsticks move the body. Without one
## the same camera is mouse-look FPP. Movement code never forks.

signal vr_mode_changed(active: bool)
signal comfort_vignette(amount: float)

@export var walk_speed: float = 4.2
@export var sprint_speed: float = 7.0
@export var jump_velocity: float = 6.5
@export var mouse_sensitivity: float = 0.0022
@export var snap_turn_degrees: float = 30.0
@export var use_snap_turn: bool = true
@export var smooth_turn_speed: float = 1.8
@export var respawn_point: Vector3 = Vector3(0, 1.2, 14)

var vr_active: bool = false
var mounted_horse: Node3D = null
var spawn_position: Vector3

var _pitch: float = 0.0
var _snap_cooldown: float = 0.0
var _bob_time: float = 0.0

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
	input_provider.register_controllers(left_controller, right_controller)
	interactor.setup(self)
	combat.died.connect(_on_died)
	# Try VR first; fall back to FPP silently when no headset exists.
	if not _try_enable_vr():
		_set_fpp_mode()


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


## Look input from the touch drag area, in radians (x = yaw, y = pitch).
func apply_look_delta(delta: Vector2) -> void:
	if vr_active:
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
			rotate_y(-motion.relative.x * mouse_sensitivity)
			_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, -1.45, 1.45)
			camera.rotation.x = _pitch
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
		return
	xr_origin.rotation.z = lerpf(xr_origin.rotation.z, 0.0, delta * 6.0)

	if vr_active:
		_handle_vr_turn(delta)

	var move := input_provider.get_move_vector()
	var speed := walk_speed
	if input_provider.is_sprinting() and move.y < -0.1 and combat.drain_sprint_stamina(delta):
		speed = sprint_speed
	# Move relative to where the player faces (body yaw in FPP,
	# headset yaw folded into body yaw by snap/smooth turning in VR).
	var direction := (transform.basis * Vector3(move.x, 0, move.y))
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
	if vr_active:
		return # Head bob in VR causes sickness; the headset owns the head.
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
