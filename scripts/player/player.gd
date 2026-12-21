class_name Player
extends CharacterBody3D
## Player — shared FPP + TPP + VR rig for the knight.
##
## One CharacterBody3D, one XROrigin3D, one XRCamera3D. With a headset
## OpenXR drives the camera (always first-person). Without one the
## same camera is mouse/touch-look FPP, or a third-person orbit
## camera behind the visible knight model (T key / CAM button).
## Movement, combat, interaction and the horse never fork per camera.

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")

signal vr_mode_changed(active: bool)
signal camera_mode_changed(third_person: bool)
signal comfort_vignette(amount: float)

enum CameraMode { FPP, TPP }

# v0.3.1: 4.2 m/s "walk" forced a jogging stride at walking
# cadence; 3.6/6.8 match the locomotion stride lengths.
@export var walk_speed: float = 3.6
@export var sprint_speed: float = 6.8
@export var jump_velocity: float = 6.5
@export var mouse_sensitivity: float = 0.0022
@export var snap_turn_degrees: float = 30.0
@export var use_snap_turn: bool = true
@export var smooth_turn_speed: float = 1.8
@export var respawn_point: Vector3 = Vector3(0, 1.2, 14)
@export var tpp_distance: float = 3.1
@export var tpp_mounted_distance: float = 6.4

var vr_active: bool = false
var camera_mode: int = CameraMode.FPP
var mounted_horse: Node3D = null
var spawn_position: Vector3

var _pitch: float = 0.0
var _pitch_target: float = 0.0
var _yaw_target: float = 0.0
var _cam_yaw: float = 0.0
var _cam_yaw_target: float = 0.0
var _cam_pitch: float = 0.16
var _cam_pitch_target: float = 0.16
var _cam_pos_smooth: Vector3 = Vector3.ZERO
var _cam_aim_smooth: Vector3 = Vector3.ZERO
var _cam_sphere: SphereShape3D
var _was_on_floor: bool = true
var _fall_speed: float = 0.0
var _cam_dist_current: float = 3.1
var _model_yaw: float = 0.0
var _snap_cooldown: float = 0.0
var _knight_model: Node3D
var _loco
var _prev_on_floor: bool = true
var selected_power: String = "power_slash"
var _power_cooldowns: Dictionary = {}
var _right_hand: Node3D
# Manual physics interpolation (Godot 4.3 has no 3D physics
# interpolation — that arrived in 4.4): physics runs at 30 tps
# while the phone renders 50-64 fps, so the body stepped at
# 30 Hz and the camera juddered. We keep the last two physics
# positions and offset the camera/model by the interpolated
# delta each render frame. Zero extra physics cost.
var _phys_prev_pos: Vector3 = Vector3.ZERO
var _phys_curr_pos: Vector3 = Vector3.ZERO
var _phys_interp_ready: bool = false
var _model_offset_y_applied: float = 0.0
var _dash_timer: float = 0.0
var _dash_direction: Vector3 = Vector3.ZERO
var _spin_timer: float = 0.0
var _shake_timer: float = 0.0
var _shake_strength: float = 0.0
var _shake_duration: float = 0.28

@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController
@onready var input_provider: InputProvider = $InputProvider
@onready var combat: Combat = $XROrigin3D/XRCamera3D/Combat
@onready var interactor: Interactor = $XROrigin3D/XRCamera3D/Interactor


func _ready() -> void:
	add_to_group("player")
	# Terrain climbing (v0.3.4 "cannot climb low hill"): 55 deg
	# floor angle + long snap for slopes/bridge/stairs, and
	# floor_block_on_wall OFF so the body slides up steep faces
	# instead of snagging. Genuine cliffs (>55 deg) are still
	# walls — collision blocks them, not the angle alone.
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.7
	floor_block_on_wall = false
	safe_margin = 0.04
	_add_blob_shadow(0.55)
	spawn_position = global_position
	_phys_prev_pos = global_position
	_phys_curr_pos = global_position
	_phys_interp_ready = true
	_cam_yaw = rotation.y
	_cam_yaw_target = rotation.y
	_yaw_target = rotation.y
	_model_yaw = rotation.y
	camera.far = 420.0
	camera.near = 0.08
	input_provider.register_controllers(left_controller, right_controller)
	interactor.setup(self)
	combat.died.connect(_on_died)
	combat.damaged.connect(func(amount: float, blocked: bool) -> void:
		add_camera_shake(0.012 if blocked
			else clampf(amount * 0.0016, 0.015, 0.05), 0.28))
	# Visible knight for TPP; hidden in FPP where hands are shown.
	_knight_model = CharacterVisuals.build_knight(self, {
		"cape": true, "reference": true,
		"plume": Color(0.42, 0.12, 0.13),
		"weapon_tier": ProgressManager.weapon_tier,
		"armor_tier": ProgressManager.armor_tier})
	_knight_model.name = "KnightModel"
	_knight_model.visible = false
	_setup_locomotion()
	# Try VR first; fall back to FPP silently when no headset exists.
	if not _try_enable_vr():
		_set_fpp_mode()
	_apply_camera_mode()
	ProgressManager.equipment_changed.connect(_on_equipment_changed)
	ProgressManager.powers_changed.connect(func() -> void:
		if not ProgressManager.is_power_unlocked(selected_power):
			for power_id in ProgressManager.POWERS:
				if ProgressManager.is_power_unlocked(power_id):
					selected_power = power_id
					break)


func _on_equipment_changed() -> void:
	# Visible model change: rebuild TPP knight + FPP sword per tier.
	var was_visible := _knight_model.visible
	remove_child(_knight_model)
	_knight_model.queue_free()
	_knight_model = CharacterVisuals.build_knight(self, {
		"cape": true, "reference": true,
		"plume": Color(0.42, 0.12, 0.13),
		"weapon_tier": ProgressManager.weapon_tier,
		"armor_tier": ProgressManager.armor_tier})
	_knight_model.name = "KnightModel"
	_knight_model.visible = was_visible
	_setup_locomotion()
	var sword_pivot := combat.get_node_or_null("SwordPivot")
	if sword_pivot != null:
		# Drawn sword lives only under RightHand (Combat creates
		# it and adopts strays rebuilt by other systems).
		var right_hand := sword_pivot.get_node_or_null("RightHand")
		var sword_parent: Node = right_hand if right_hand != null \
			else sword_pivot
		var old_sword := sword_parent.get_node_or_null("Sword")
		if old_sword != null:
			sword_parent.remove_child(old_sword)
			old_sword.queue_free()
		var sword := CharacterVisuals.build_sword_tier(
			sword_parent, Vector3.ZERO, Vector3.ZERO,
			ProgressManager.weapon_tier)
		sword.scale = Vector3.ONE * 0.9
		# Keep the gauntlet hand above the new sword in draw order.
		var hand := sword_parent.get_node_or_null("Hand")
		if hand != null:
			sword_parent.move_child(hand, sword_parent.get_child_count() - 1)


## (Re)attach the shared locomotion animator to the knight model:
## adds knee/elbow/ankle/head pivots and wires footstep audio to
## actual foot plants instead of a distance timer.
func _setup_locomotion() -> void:
	_loco = LocomotionScript.new()
	_loco.setup(_knight_model, {"arm_l_factor": 0.22, "arm_r_factor": 0.32})
	_loco.foot_planted.connect(_on_foot_planted)
	_right_hand = _knight_model.find_child("RightHand", true, false) \
		as Node3D


func _on_foot_planted(_side: int) -> void:
	if mounted_horse != null or not is_on_floor():
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed < 0.6:
		return
	AudioManager.play_sfx("step_" + _surface_at(global_position),
		-13.0 if speed <= 5.0 else -10.0)


func is_tpp() -> bool:
	return camera_mode == CameraMode.TPP and not vr_active


func get_camera_mode_name() -> String:
	return "tpp" if camera_mode == CameraMode.TPP else "fpp"


func set_camera_mode(mode: int) -> void:
	camera_mode = mode
	if mode == CameraMode.TPP:
		_cam_yaw = rotation.y
		_cam_yaw_target = rotation.y
		_cam_pitch = clampf(0.16 - _pitch, -0.38, 1.0)
		_cam_pitch_target = _cam_pitch
		_model_yaw = rotation.y
		_cam_pos_smooth = Vector3.ZERO
		_cam_aim_smooth = Vector3.ZERO
	else:
		# Hand the orbit yaw back to the body so FPP faces the same way.
		rotation.y = _cam_yaw
		_yaw_target = _cam_yaw
		_pitch = clampf(0.16 - _cam_pitch, -1.45, 1.45)
		_pitch_target = _pitch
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
	if vr_active or GameState.controls_locked:
		return
	# Accumulate targets; _process eases the real angles toward them
	# so look motion is smooth instead of snapping per input event.
	if is_tpp():
		_cam_yaw_target -= delta.x
		_cam_pitch_target = clampf(_cam_pitch_target + delta.y, -0.38, 1.0)
		return
	_yaw_target -= delta.x
	_pitch_target = clampf(_pitch_target - delta.y, -1.45, 1.45)


## Toggle between VR and FPP at runtime (V key). Turning VR on only
## works when a headset runtime is actually available.
func toggle_vr() -> void:
	if vr_active:
		_set_fpp_mode()
	elif not _try_enable_vr():
		push_warning("Player: no OpenXR headset available, staying in FPP")


func _unhandled_input(event: InputEvent) -> void:
	if TouchControls.is_emulated_mouse_event(event):
		return # menu tap, not a sword swing (see TouchControls)
	if GameState.controls_locked:
		return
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
		_face_attack_direction()
		combat.try_attack()
	if event.is_action_pressed("use_potion"):
		use_item("health_potion")
	for i in 6:
		if event.is_action_pressed("power_%d" % (i + 1)):
			use_power(ProgressManager.POWERS.keys()[i])
	if event.is_action_pressed("use_power"):
		use_power(selected_power)
	if event.is_action_pressed("open_bag"):
		var menu := get_tree().get_first_node_in_group("adventure_menu")
		if menu != null and menu.has_method("open"):
			menu.open()
	if event.is_action_pressed("whistle"):
		_whistle_for_horse()
	if not vr_active:
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var motion := event as InputEventMouseMotion
			apply_look_delta(motion.relative * mouse_sensitivity * Settings.look_sensitivity)
		if event is InputEventMouseButton and event.pressed \
				and not TouchControls.is_touch_platform() \
				and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Body -Z is the melee direction in every camera (unified
## hitbox). Snap body/model facing to the look direction at
## swing start so a fast turn never swings the box sideways.
func _face_attack_direction() -> void:
	if is_tpp():
		_model_yaw = _cam_yaw
		rotation.y = _cam_yaw
	elif not vr_active:
		rotation.y = _yaw_target


## Render-frame position interpolated between the last two
## physics positions (30 tps physics, 50-64 fps render).
func _interpolated_position() -> Vector3:
	if vr_active or not _phys_interp_ready:
		return global_position
	# Teleport safety: curr tracks global_position every physics
	# tick, so a gap means an external teleport/respawn between
	# ticks — resync instead of lagging behind the body.
	if global_position.distance_squared_to(_phys_curr_pos) > 0.56:
		_phys_prev_pos = global_position
		_phys_curr_pos = global_position
		return global_position
	return _phys_prev_pos.lerp(_phys_curr_pos,
		Engine.get_physics_interpolation_fraction())


## move_and_slide + step-up assist (v0.3.4 hill/stair snag):
## a capsule body cannot mount a 0.25 m step or a ledge lip on
## a slope — contact normal is horizontal, so it walls. When
## grounded horizontal movement is blocked, try lifting by
## STEP_HEIGHT, moving forward, and settling back down; only
## keep it if we land on a floor within floor_max_angle, so
## cliffs/walls still block. Runs the extra test_moves only on
## blocked frames, so normal movement cost is unchanged.
const STEP_HEIGHT: float = 0.38

func _move_and_slide_step(delta: float) -> void:
	var start := global_position
	var desired := Vector3(velocity.x, 0, velocity.z) * delta
	var was_grounded := is_on_floor()
	move_and_slide()
	if not was_grounded or desired.length() < 0.005:
		return
	var actual := global_position - start
	actual.y = 0.0
	if actual.length() > desired.length() * 0.6:
		return # moved fine, no step needed
	var post_slide := global_position
	var up := Vector3(0, STEP_HEIGHT, 0)
	if test_move(global_transform, up):
		return
	var stepped := global_transform.translated(up)
	if test_move(stepped, desired):
		return
	global_position = stepped.origin + desired
	var landing := move_and_collide(Vector3(0, -STEP_HEIGHT - 0.15, 0))
	if landing == null or landing.get_normal().angle_to(Vector3.UP) \
			> floor_max_angle:
		global_position = post_slide
		return
	velocity.y = -1.0


func _physics_process(delta: float) -> void:
	# Gamepad right stick look (v0.4.6): L stick moves (input
	# actions), R stick aims, RT atk / LT block / Y pow / A jump
	# / X use are InputMap joypad bindings.
	if not vr_active and not GameState.controls_locked:
		var look := Vector2(
			Input.get_joy_axis(0, JOY_AXIS_RIGHT_X),
			Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
		if look.length() > 0.18:
			apply_look_delta(look * delta * 620.0
				* Settings.look_sensitivity)
	_physics_step(delta)
	# Record for render interpolation; big jumps are teleports.
	if global_position.distance_squared_to(_phys_curr_pos) > 4.0:
		_phys_prev_pos = global_position
	else:
		_phys_prev_pos = _phys_curr_pos
	_phys_curr_pos = global_position
	_phys_interp_ready = true


func _physics_step(delta: float) -> void:
	if GameState.controls_locked:
		velocity = Vector3.ZERO
		_update_locomotion(delta)
		return
	combat.set_blocking(input_provider.is_blocking())
	if mounted_horse != null:
		# The horse drives; the player rides at the saddle marker.
		var saddle: Node3D = mounted_horse.get_node_or_null("Saddle")
		if saddle != null:
			global_position = saddle.global_position
		velocity = Vector3.ZERO
		_apply_horizon_lock(delta)
		_model_yaw = mounted_horse.rotation.y
		if is_tpp():
			# Gently trail the camera behind the horse while riding.
			var horse_speed := Vector2(mounted_horse.velocity.x,
				mounted_horse.velocity.z).length() \
				if mounted_horse is CharacterBody3D else 0.0
			if horse_speed > 1.0:
				_cam_yaw = lerp_angle(_cam_yaw, mounted_horse.rotation.y, delta * 1.2)
		_update_locomotion(delta)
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
		_fall_speed = -velocity.y
	elif Input.is_action_just_pressed("jump") and not combat.is_dead:
		velocity.y = jump_velocity
		AudioManager.play_sfx("jump", -10.0)
	else:
		# Ground stick: keeps slope/stair contact so uphill
		# move_and_slide slides along the face instead of
		# snagging or bouncing off crests.
		velocity.y = -1.0
	if is_on_floor() and not _was_on_floor and _fall_speed > 3.5:
		AudioManager.play_sfx("land", -7.0)
	_was_on_floor = is_on_floor()

	if _dash_timer > 0.0:
		_dash_timer -= delta
		velocity.x = _dash_direction.x * 17.0
		velocity.z = _dash_direction.z * 17.0
		_move_and_slide_step(delta)
		_update_locomotion(delta)
		return
	# Weighty acceleration/deceleration (v0.3.4 smooth feel):
	# exponential damping toward the target velocity — fast
	# initial response, soft settle, no linear snap or skating
	# stop. Ground accel ~9/s, decel ~11/s, air control weak.
	# Locomotion phase is distance-driven from actual speed, so
	# feet stay planted through the ramp (no foot sliding).
	var target_velocity := direction * speed
	var rate := 2.2
	if is_on_floor():
		rate = 9.0 if direction.length() > 0.1 else 11.0
	var blend := 1.0 - exp(-rate * delta)
	velocity.x = lerpf(velocity.x, target_velocity.x, blend)
	velocity.z = lerpf(velocity.z, target_velocity.z, blend)
	_move_and_slide_step(delta)
	if is_tpp() and direction.length() > 0.1:
		# Turn smoothing: exponential, frame-rate independent.
		_model_yaw = lerp_angle(_model_yaw,
			atan2(-direction.x, -direction.z),
			1.0 - exp(-9.0 * delta))
	elif not is_tpp():
		_model_yaw = rotation.y
	_update_locomotion(delta)
	_update_head_bob(delta)


func _process(delta: float) -> void:
	if has_meta("seated") and bool(get_meta("seated")):
		return # RestController owns pose + orbit camera; no shake
	_apply_physics_interpolation()
	if _shake_timer > 0.0 and not vr_active:
		_shake_timer -= delta
		var shake := _shake_strength * clampf(
			_shake_timer / maxf(_shake_duration, 0.01), 0.0, 1.0)
		camera.h_offset = randf_range(-shake, shake)
		camera.v_offset = randf_range(-shake, shake)
		if _shake_timer <= 0.0:
			camera.h_offset = 0.0
			camera.v_offset = 0.0
	if not vr_active and not is_tpp():
		# Ease body yaw + camera pitch toward look targets.
		var blend := 1.0 - exp(-22.0 * delta)
		rotation.y = lerp_angle(rotation.y, _yaw_target, blend)
		_pitch = lerpf(_pitch, _pitch_target, blend)
		camera.rotation.x = _pitch
	if is_tpp():
		# Gentle camera lag: orbit eases behind look input.
		var blend := 1.0 - exp(-14.0 * delta)
		_cam_yaw = lerp_angle(_cam_yaw, _cam_yaw_target, blend)
		_cam_pitch = lerpf(_cam_pitch, _cam_pitch_target, blend)
		_update_tpp_camera(delta)


## Offset camera rig (FPP) / knight model (TPP) by the
## interpolated-minus-physics delta so render frames between
## 30 Hz physics ticks move smoothly instead of stepping.
## VR is left to headset tracking.
func _apply_physics_interpolation() -> void:
	if vr_active:
		xr_origin.position = Vector3.ZERO
		return
	var offset := _interpolated_position() - global_position
	if offset.length_squared() > 1.0:
		offset = Vector3.ZERO
	var local := Basis(Vector3.UP, -rotation.y) * offset
	if is_tpp():
		xr_origin.position = Vector3.ZERO
		if _knight_model != null:
			_knight_model.position.x = local.x
			_knight_model.position.z = local.z
			_knight_model.position.y = _knight_model.position.y \
				- _model_offset_y_applied + offset.y
			_model_offset_y_applied = offset.y
	else:
		xr_origin.position = local
		if _knight_model != null:
			_knight_model.position.x = 0.0
			_knight_model.position.z = 0.0
			_knight_model.position.y -= _model_offset_y_applied
			_model_offset_y_applied = 0.0


## Spring-arm style TPP camera: orbit behind/above the knight,
## pulled in by a physics ray so walls/terrain never clip through.
## v0.3.1 fix: the pitch sign was inverted (Basis RIGHT, +pitch
## put the camera BELOW the knight looking up at the sky, which
## is why the TPP shot showed no knight). cam_pitch > 0 now means
## camera raised, looking down at the knight, who is framed
## slightly left of centre by the shoulder offset.
func _update_tpp_camera(delta: float) -> void:
	# Chest from the interpolated render position, not the
	# stepped physics position (that was the TPP jitter).
	var base_pos := _interpolated_position()
	var chest := base_pos + Vector3(0, 1.24, 0)
	if mounted_horse != null:
		chest = base_pos + Vector3(0, 0.95, 0)
	var back := Basis(Vector3.UP, _cam_yaw) * Basis(Vector3.RIGHT, -_cam_pitch) \
		* Vector3(0, 0, 1)
	var right := Basis(Vector3.UP, _cam_yaw) * Vector3(1, 0, 0)
	var wanted := tpp_mounted_distance if mounted_horse != null else tpp_distance
	var shoulder := 0.42 if mounted_horse == null else 0.35
	var desired := chest + back * wanted + right * shoulder
	var target_pos := desired
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(chest, desired)
	query.exclude = [get_rid()]
	if mounted_horse is CollisionObject3D:
		query.exclude.append((mounted_horse as CollisionObject3D).get_rid())
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		var offset := desired - chest
		var allowed := maxf(0.7, chest.distance_to(hit.position) - 0.25)
		target_pos = chest + offset.normalized() * allowed
	# Sphere check at the camera spot so archway/stairwell side
	# walls don't clip the near plane (single ray only guards
	# the centre line). One shape query, TPP only.
	if _cam_sphere == null:
		_cam_sphere = SphereShape3D.new()
		_cam_sphere.radius = 0.22
	var sphere_query := PhysicsShapeQueryParameters3D.new()
	sphere_query.shape = _cam_sphere
	sphere_query.transform = Transform3D(Basis.IDENTITY, target_pos)
	sphere_query.collision_mask = 1
	sphere_query.exclude = query.exclude
	if not space.intersect_shape(sphere_query, 1).is_empty():
		var offset := target_pos - chest
		var allowed := maxf(0.7, offset.length() - 0.45)
		target_pos = chest + offset.normalized() * allowed
	_cam_dist_current = chest.distance_to(target_pos)
	if _cam_pos_smooth == Vector3.ZERO:
		_cam_pos_smooth = target_pos
	# Pull in fast when obstructed, ease back out slowly.
	var pull_rate := 20.0 if target_pos.distance_to(chest) \
		< _cam_pos_smooth.distance_to(chest) else 7.0
	_cam_pos_smooth = _cam_pos_smooth.lerp(target_pos,
		1.0 - exp(-pull_rate * delta))
	# Never dip into the ground under the knight.
	_cam_pos_smooth.y = maxf(_cam_pos_smooth.y,
		base_pos.y + 0.45)
	camera.global_position = _cam_pos_smooth
	# Aim at the chest, nudged right so the knight sits left of
	# centre (over-the-shoulder framing, crosshair stays clear).
	# Aim point is damped too — no rotational jitter on stairs.
	var aim := chest + right * 0.22
	if _cam_aim_smooth == Vector3.ZERO \
			or _cam_aim_smooth.distance_squared_to(aim) > 9.0:
		_cam_aim_smooth = aim
	_cam_aim_smooth = _cam_aim_smooth.lerp(aim,
		1.0 - exp(-16.0 * delta))
	if camera.global_position.distance_squared_to(_cam_aim_smooth) > 0.01:
		camera.look_at(_cam_aim_smooth, Vector3.UP)


## Drive the knight model from the shared locomotion animator.
## Runs in every camera mode (the model is hidden in FPP, but the
## gait phase drives footsteps, head bob and view-model bob).
## Attack/block are arm overrides over the gait, so combat works
## while moving; mounted is a seated override with horse-synced
## bounce; jump/fall/land come from grounded + vertical speed.
func _update_locomotion(delta: float) -> void:
	if _knight_model == null or _loco == null:
		return
	# Body yaw = model facing in TPP so the unified melee box
	# (body -Z) points where the knight/model/camera face.
	if is_tpp():
		rotation.y = _model_yaw
	# Hard guarantee: no knight arms/torso/cape in FPP/VR, even if
	# another system rebuilt or re-showed the model.
	if _knight_model.visible != is_tpp():
		_knight_model.visible = is_tpp()
	_knight_model.rotation.y = _model_yaw - rotation.y
	if _spin_timer > 0.0:
		_spin_timer -= delta
		_knight_model.rotation.y += (0.45 - _spin_timer) / 0.45 * TAU
	var overrides := {}
	var ground_speed := Vector2(velocity.x, velocity.z).length()
	var forward_speed := ground_speed
	if mounted_horse != null:
		if mounted_horse is CharacterBody3D:
			ground_speed = Vector2(mounted_horse.velocity.x,
				mounted_horse.velocity.z).length()
		forward_speed = ground_speed
		overrides["seated"] = 1.0
		# Hands forward-down holding the reins (combat swing/
		# block overrides below replace these when fighting).
		overrides["arm_l"] = Vector3(0.55, -0.08, 0.78)
		overrides["arm_l_weight"] = 0.9
		overrides["arm_r"] = Vector3(0.55, 0.08, 0.78)
		overrides["arm_r_weight"] = 0.9
		if mounted_horse.has_method("get_gait_phase"):
			overrides["bounce_phase"] = mounted_horse.get_gait_phase()
	else:
		# Signed speed along the model's facing (backpedal < 0).
		var facing := Basis(Vector3.UP, _model_yaw) * Vector3(0, 0, -1)
		var along := Vector3(velocity.x, 0, velocity.z).dot(facing)
		forward_speed = along if along < -0.2 else ground_speed
	if bool(get_meta("aiming", false)):
		overrides["aiming"] = true
	if combat.is_blocking:
		overrides["blocking"] = true
		overrides["arm_l"] = Vector3(1.25, 0.05, 0.35)
		overrides["arm_l_weight"] = 1.0
		if is_tpp():
			_model_yaw = lerp_angle(_model_yaw, _cam_yaw, delta * 10.0)
	if combat.is_swinging():
		# Forward slash: arm sweeps from raised to low-front,
		# across the body per combo direction. Never backward.
		# Elbow cocks in the wind-up and extends through the cut.
		var progress := combat.swing_progress()
		var slash := Combat._ease_in_out(
			clampf((progress - 0.28) / 0.34, 0.0, 1.0))
		var windup := Combat._ease_out(clampf(progress / 0.28, 0.0, 1.0))
		var recover := Combat._ease_out(
			clampf((progress - 0.62) / 0.38, 0.0, 1.0))
		# v0.3.4: slash ENDS forward (shoulder +0.45, hand in
		# front of the chest) — the old -0.55 end swung the hand
		# behind the hip, reading as a backward ATK.
		var arm_x := lerpf(0.35, 1.85, windup)
		arm_x = lerpf(arm_x, 0.45, slash)
		var elbow := lerpf(0.35, 0.95, windup)
		elbow = lerpf(elbow, 0.18, slash)
		var cross: float = [0.85, -0.85, 0.0][combat.combo_index % 3]
		var arm_out: float = cross * sin(slash * PI) \
			- cross * 0.4 * windup * (1.0 - slash)
		overrides["arm_r"] = Vector3(arm_x, arm_out, elbow)
		overrides["arm_r_weight"] = 1.0 - recover * 0.85
		if Settings.grip_style == "two_hand":
			overrides["arm_l"] = Vector3(arm_x * 0.92, -0.05, elbow)
			overrides["arm_l_weight"] = 1.0 - recover * 0.85
		if is_tpp():
			_model_yaw = lerp_angle(_model_yaw, _cam_yaw, delta * 14.0)
	# Landing: pass the impact speed on the touchdown frame so
	# the animator plays the crouch absorb.
	var vy := velocity.y
	var grounded := is_on_floor() or mounted_horse != null
	if grounded and not _prev_on_floor and _fall_speed > 2.0:
		vy = -_fall_speed
	_prev_on_floor = grounded
	_loco.update(delta, forward_speed, grounded, vy, overrides)
	# Locomotion just rewrote model.position.y absolutely; the
	# render interpolation offset re-applies from zero.
	_model_offset_y_applied = 0.0
	# View-model bob synced to foot plants (phase), plus a small
	# idle breathing sway. Combat damps it during swings.
	var w: float = _loco.weight
	var bob := Vector3(
		sin(TAU * _loco.phase) * 0.02 * w,
		float(_loco.current_pose.get("bob_y", 0.0)) * 0.55
			+ sin(Time.get_ticks_msec() * 0.0017) * 0.004 * (1.0 - w),
		0.0)
	combat.set_view_bob(bob, sin(TAU * _loco.phase) * 0.022 * w)
	# Wrist: the drawn sword lives only under RightHand (grip at
	# origin); rotating the WRIST aims the blade. Guard = blade
	# forward-down (-Z dominant), wind-up cocks it up-back,
	# slash snaps it forward through the arc, recover returns
	# to guard. Reverse grip holds the blade point-down.
	if _right_hand == null or not is_instance_valid(_right_hand):
		_right_hand = _knight_model.find_child("RightHand", true, false) \
			as Node3D
	if _right_hand != null:
		var wrist := deg_to_rad(-118.0)
		if Settings.grip_style == "reverse":
			wrist = deg_to_rad(160.0)
		elif Settings.grip_style == "two_hand":
			wrist = deg_to_rad(-110.0)
		if combat.is_swinging() and Settings.grip_style != "reverse":
			var progress := combat.swing_progress()
			var windup := Combat._ease_out(clampf(progress / 0.28, 0.0, 1.0))
			var slash := Combat._ease_in_out(
				clampf((progress - 0.28) / 0.34, 0.0, 1.0))
			var recover := Combat._ease_out(
				clampf((progress - 0.62) / 0.38, 0.0, 1.0))
			wrist = lerpf(wrist, deg_to_rad(-100.0), windup)
			wrist = lerpf(wrist, deg_to_rad(-135.0), slash)
			wrist = lerpf(wrist, deg_to_rad(-118.0), recover)
		var blend := 1.0 - exp(-18.0 * delta)
		_right_hand.rotation.x = lerp_angle(
			_right_hand.rotation.x, wrist, blend)
		_right_hand.rotation.y = lerp_angle(
			_right_hand.rotation.y, 0.0, blend)
		_right_hand.rotation.z = lerp_angle(
			_right_hand.rotation.z, 0.0, blend)


func _surface_at(pos: Vector3) -> String:
	if pos.x < -18.5 and absf(pos.z) < 14.0:
		return "stone" # throne hall marble
	if absf(pos.x) < 3.4 and ((pos.z < -29.5 and pos.z > -39.0)
			or (pos.z > 51.5 and pos.z < 64.5)):
		return "wood" # bridge planks
	if absf(pos.x) < 17.5 and pos.z > -11.5 and pos.z < 23.5:
		return "stone" # hub plaza cobble
	if absf(pos.x) < 3.4:
		return "stone" # north road
	return "grass"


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


## FPP head bob from the gait itself: body dip after each foot
## plant plus a lateral sway, both scaled by gait weight so they
## fade in/out with acceleration. No bob in VR (sickness) or TPP.
func _update_head_bob(delta: float) -> void:
	if vr_active or is_tpp() or _loco == null:
		return
	var w: float = _loco.weight
	var target_y: float = 1.62 + float(_loco.current_pose.get("bob_y", 0.0)) * 0.6 * w
	var target_x: float = sin(TAU * _loco.phase) * 0.016 * w
	camera.position.y = lerpf(camera.position.y, target_y,
		1.0 - exp(-18.0 * delta))
	camera.position.x = lerpf(camera.position.x, target_x,
		1.0 - exp(-18.0 * delta))


## While riding, counter the horse's body roll so the VR horizon stays
## level. In FPP this is a gentle stabilisation of the same rig.
func _apply_horizon_lock(delta: float) -> void:
	if mounted_horse == null:
		return
	var horse_body: Node3D = mounted_horse.get_node_or_null("Body")
	var horse_roll: float = horse_body.rotation.z if horse_body != null else 0.0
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
	_phys_prev_pos = global_position
	_phys_curr_pos = global_position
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
	_phys_prev_pos = global_position
	_phys_curr_pos = global_position
	_cam_pos_smooth = Vector3.ZERO
	velocity = Vector3.ZERO
	combat.respawn()


# ------------------------------------------------------------------
# Items + powers
# ------------------------------------------------------------------

func use_item(item_id: String) -> bool:
	if combat.is_dead or ProgressManager.item_count(item_id) <= 0:
		if item_id == "health_potion":
			AudioManager.play_sfx("shop_error", -8.0)
		return false
	match item_id:
		"health_potion":
			if combat.hp >= combat.max_hp:
				return false
			combat.heal(70.0)
		"stamina_potion":
			combat.stamina = combat.max_stamina
			combat.stamina_changed.emit(combat.stamina, combat.max_stamina)
		"tonic":
			combat.tonic_timer = 45.0
		"bread":
			if combat.hp >= combat.max_hp:
				return false
			combat.heal(18.0)
		"mana_potion":
			_power_cooldowns.clear()
		"power_potion":
			combat.tonic_timer = maxf(combat.tonic_timer, 30.0)
			combat.fire_blade_timer = maxf(combat.fire_blade_timer, 8.0)
		"scroll_heal":
			combat.heal(70.0)
		"scroll_fire":
			combat.fire_blade_timer = 14.0
			AudioManager.play_sfx("fire_blade", -5.0)
		_:
			return false
	ProgressManager.add_item(item_id, -1)
	AudioManager.play_sfx("potion_gulp", -6.0)
	_spawn_vfx(Color(0.45, 0.95, 0.55), 18, 1.4)
	return true


func power_cooldown_left(power_id: String) -> float:
	return maxf(0.0, float(_power_cooldowns.get(power_id, 0.0))
		- Time.get_ticks_msec() / 1000.0)


func use_power(power_id: String) -> bool:
	if combat.is_dead or GameState.controls_locked:
		return false
	if not ProgressManager.is_power_unlocked(power_id):
		AudioManager.play_sfx("shop_error", -9.0)
		return false
	if power_cooldown_left(power_id) > 0.0:
		return false
	var forward := -global_transform.basis.z
	if is_tpp():
		forward = Basis(Vector3.UP, _cam_yaw) * Vector3(0, 0, -1)
	forward.y = 0.0
	forward = forward.normalized()
	if power_id in ["power_slash", "shield_bash"]:
		_face_attack_direction()
	match power_id:
		"power_slash":
			combat.next_swing_multiplier = 3.0
			if not combat.try_attack():
				combat.next_swing_multiplier = 1.0
				return false
			AudioManager.play_sfx("power_slash", -3.0)
			_spawn_vfx(Color(1.0, 0.8, 0.35), 26, 2.2)
		"whirlwind":
			_spin_timer = 0.45
			AudioManager.play_sfx("whirlwind", -4.0)
			_spawn_vfx(Color(0.75, 0.9, 1.0), 42, 3.4)
			for enemy in get_tree().get_nodes_in_group("enemies") \
					+ get_tree().get_nodes_in_group("boss"):
				if enemy.global_position.distance_to(global_position) <= 4.4:
					enemy.take_damage(ProgressManager.weapon_damage()
						* 1.8 * combat.damage_multiplier())
		"dash":
			_dash_direction = forward
			_dash_timer = 0.24
			AudioManager.play_sfx("dash", -5.0)
			_spawn_vfx(Color(0.9, 0.95, 1.0), 20, 1.6)
		"heal_light":
			combat.heal(40.0)
			AudioManager.play_sfx("heal_light", -5.0)
			_spawn_vfx(Color(1.0, 0.92, 0.5), 36, 1.8)
		"fire_blade":
			combat.fire_blade_timer = 12.0
			AudioManager.play_sfx("fire_blade", -4.0)
			_spawn_vfx(Color(1.0, 0.5, 0.18), 34, 2.0)
		"shield_bash":
			AudioManager.play_sfx("shield_bash", -3.0)
			_spawn_vfx(Color(1.0, 0.85, 0.4), 24, 2.4)
			for enemy in get_tree().get_nodes_in_group("enemies"):
				var to_enemy: Vector3 = enemy.global_position - global_position
				to_enemy.y = 0.0
				if to_enemy.length() <= 3.4 \
						and forward.dot(to_enemy.normalized()) > 0.35:
					enemy.take_damage(ProgressManager.weapon_damage() * 0.8,
						2.2)
					enemy.global_position += to_enemy.normalized() * 1.4
		_:
			return false
	_power_cooldowns[power_id] = Time.get_ticks_msec() / 1000.0 \
		+ float(ProgressManager.POWERS[power_id]["cooldown"])
	selected_power = power_id
	return true


## One-shot particle burst + expanding ring (powers, potions).
func _spawn_vfx(color: Color, amount: int, ring_radius: float) -> void:
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = 0.65
	particles.one_shot = true
	particles.explosiveness = 0.92
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 1, 0)
	process.spread = 55.0
	process.initial_velocity_min = 1.6
	process.initial_velocity_max = 3.4
	process.gravity = Vector3(0, -2.2, 0)
	process.scale_min = 0.05
	process.scale_max = 0.11
	process.color = color
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(0.14, 0.14)
	var quad_mat := StandardMaterial3D.new()
	quad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad_mat.albedo_color = color
	quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = quad_mat
	particles.draw_pass_1 = quad
	particles.position = Vector3(0, 1.15, 0)
	add_child(particles)
	particles.emitting = true
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.92
	torus.outer_radius = 1.0
	torus.rings = 32
	torus.ring_segments = 8
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(color.r, color.g, color.b, 0.75)
	torus.material = ring_mat
	ring.mesh = torus
	ring.rotation.x = deg_to_rad(90)
	ring.position = Vector3(0, 0.35, 0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(ring, "scale",
		Vector3(ring_radius, ring_radius, 1.0), 0.45)
	tween.tween_property(ring_mat, "albedo_color:a", 0.0, 0.45)
	tween.chain().tween_callback(func() -> void:
		ring.queue_free()
		particles.queue_free())

## Cheap soft contact shadow (real-time shadows are High/Ultra
## Dynamic only; the disc grounds the actor on every tier and
## hides when Settings Shadows = Off).
func _add_blob_shadow(radius: float) -> void:
	CombatVFX.contact_shadow(self, radius, radius)


## Tiny decaying camera shake (combat hits, boss slam via
## CombatVFX.shake). Stronger/longer shakes win; VR is exempt
## in _process so the headset view never judders.
func add_camera_shake(strength: float, duration: float = 0.25) -> void:
	if strength >= _shake_strength or _shake_timer <= 0.0:
		_shake_strength = strength
	_shake_duration = maxf(duration, 0.05)
	_shake_timer = maxf(_shake_timer, _shake_duration)
