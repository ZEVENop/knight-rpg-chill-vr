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
var _pitch_target: float = 0.0
var _yaw_target: float = 0.0
var _cam_yaw: float = 0.0
var _cam_yaw_target: float = 0.0
var _cam_pitch: float = 0.32
var _cam_pitch_target: float = 0.32
var _cam_pos_smooth: Vector3 = Vector3.ZERO
var _step_distance: float = 0.0
var _was_on_floor: bool = true
var _fall_speed: float = 0.0
var _cam_dist_current: float = 4.4
var _model_yaw: float = 0.0
var _snap_cooldown: float = 0.0
var _bob_time: float = 0.0
var _anim_time: float = 0.0
var _knight_model: Node3D
var selected_power: String = "power_slash"
var _power_cooldowns: Dictionary = {}
var _dash_timer: float = 0.0
var _dash_direction: Vector3 = Vector3.ZERO
var _spin_timer: float = 0.0
var _shake_timer: float = 0.0
var _shake_strength: float = 0.0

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
	_cam_yaw_target = rotation.y
	_yaw_target = rotation.y
	_model_yaw = rotation.y
	camera.far = 700.0
	camera.near = 0.08
	input_provider.register_controllers(left_controller, right_controller)
	interactor.setup(self)
	combat.died.connect(_on_died)
	combat.damaged.connect(func(amount: float, blocked: bool) -> void:
		_shake_timer = 0.28
		_shake_strength = 0.012 if blocked else clampf(amount * 0.0016, 0.015, 0.05))
	# Visible knight for TPP; hidden in FPP where hands are shown.
	_knight_model = CharacterVisuals.build_knight(self, {
		"cape": true, "weapon_tier": ProgressManager.weapon_tier,
		"armor_tier": ProgressManager.armor_tier})
	_knight_model.name = "KnightModel"
	_knight_model.visible = false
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
		"cape": true, "weapon_tier": ProgressManager.weapon_tier,
		"armor_tier": ProgressManager.armor_tier})
	_knight_model.name = "KnightModel"
	_knight_model.visible = was_visible
	var sword_pivot := combat.get_node_or_null("SwordPivot")
	if sword_pivot != null:
		var old_sword := sword_pivot.get_node_or_null("Sword")
		if old_sword != null:
			sword_pivot.remove_child(old_sword)
			old_sword.queue_free()
		var sword := CharacterVisuals.build_sword_tier(
			sword_pivot, Vector3.ZERO, Vector3.ZERO,
			ProgressManager.weapon_tier)
		sword.scale = Vector3.ONE * 0.92
		# Keep the gauntlet hand above the new sword in draw order.
		var hand := sword_pivot.get_node_or_null("Hand")
		if hand != null:
			sword_pivot.move_child(hand, sword_pivot.get_child_count() - 1)


func is_tpp() -> bool:
	return camera_mode == CameraMode.TPP and not vr_active


func get_camera_mode_name() -> String:
	return "tpp" if camera_mode == CameraMode.TPP else "fpp"


func set_camera_mode(mode: int) -> void:
	camera_mode = mode
	if mode == CameraMode.TPP:
		_cam_yaw = rotation.y
		_cam_yaw_target = rotation.y
		_cam_pitch = clampf(0.32 - _pitch, -0.5, 1.1)
		_cam_pitch_target = _cam_pitch
		_model_yaw = rotation.y
		_cam_pos_smooth = Vector3.ZERO
	else:
		# Hand the orbit yaw back to the body so FPP faces the same way.
		rotation.y = _cam_yaw
		_yaw_target = _cam_yaw
		_pitch = clampf(0.32 - _cam_pitch, -1.45, 1.45)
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
		_cam_pitch_target = clampf(_cam_pitch_target + delta.y, -0.55, 1.15)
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


func _physics_process(delta: float) -> void:
	if GameState.controls_locked:
		velocity = Vector3.ZERO
		return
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
		_fall_speed = -velocity.y
	elif Input.is_action_just_pressed("jump") and not combat.is_dead:
		velocity.y = jump_velocity
		AudioManager.play_sfx("jump", -10.0)
	if is_on_floor() and not _was_on_floor and _fall_speed > 3.5:
		AudioManager.play_sfx("land", -7.0)
	_was_on_floor = is_on_floor()

	if _dash_timer > 0.0:
		_dash_timer -= delta
		velocity.x = _dash_direction.x * 17.0
		velocity.z = _dash_direction.z * 17.0
		move_and_slide()
		_update_footsteps(delta)
		return
	# Smooth acceleration/deceleration instead of instant velocity
	# snaps: responsive on ground, floatier in air.
	var accel := 16.0 if is_on_floor() else 4.5
	var target_velocity := direction * speed
	velocity.x = move_toward(velocity.x, target_velocity.x, accel * delta * speed * 0.55)
	velocity.z = move_toward(velocity.z, target_velocity.z, accel * delta * speed * 0.55)
	move_and_slide()
	_update_footsteps(delta)
	_update_head_bob(delta, direction.length() > 0.1, speed)
	if is_tpp() and direction.length() > 0.1:
		_model_yaw = lerp_angle(_model_yaw,
			atan2(-direction.x, -direction.z), delta * 10.0)


func _process(delta: float) -> void:
	if _shake_timer > 0.0 and not vr_active:
		_shake_timer -= delta
		var shake := _shake_strength * clampf(_shake_timer / 0.28, 0.0, 1.0)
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
		var blend := 1.0 - exp(-18.0 * delta)
		_cam_yaw = lerp_angle(_cam_yaw, _cam_yaw_target, blend)
		_cam_pitch = lerpf(_cam_pitch, _cam_pitch_target, blend)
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
	if _cam_pos_smooth == Vector3.ZERO:
		_cam_pos_smooth = cam_pos
	_cam_pos_smooth = _cam_pos_smooth.lerp(cam_pos,
		1.0 - exp(-14.0 * delta))
	# Never dip under the knight or into the ground (CAM bug fix).
	_cam_pos_smooth.y = maxf(_cam_pos_smooth.y,
		global_position.y + 0.55)
	camera.global_position = _cam_pos_smooth
	var forward := -back
	camera.look_at(camera.global_position + forward, Vector3.UP)


## Procedural knight animation with eased blending: every limb
## eases toward its target pose (walk/run swing, idle breathing,
## jump, forward sword slash per combo+grip, block raise, riding).
func _animate_knight(delta: float) -> void:
	if _knight_model == null:
		return
	_knight_model.rotation.y = _model_yaw - rotation.y
	if _spin_timer > 0.0:
		_spin_timer -= delta
		_knight_model.rotation.y += (0.45 - _spin_timer) / 0.45 * TAU
	var leg_l := _knight_model.get_node("LegL") as Node3D
	var leg_r := _knight_model.get_node("LegR") as Node3D
	var arm_l := _knight_model.get_node("ArmL") as Node3D
	var arm_r := _knight_model.get_node("ArmR") as Node3D
	var ground_speed := Vector2(velocity.x, velocity.z).length()
	# Targets: [leg_l_x, leg_r_x, arm_l_x, arm_r_x, arm_r_z, model_y]
	var targets := [0.0, 0.0, 0.0, 0.0, deg_to_rad(6), 0.0]
	var leg_spread := 0.0
	if mounted_horse != null:
		if mounted_horse is CharacterBody3D:
			ground_speed = Vector2(mounted_horse.velocity.x,
				mounted_horse.velocity.z).length()
		_anim_time += delta * (2.0 + ground_speed * 1.1)
		var bounce := absf(sin(_anim_time)) * 0.045 \
			* clampf(ground_speed / 5.0, 0.0, 1.0)
		targets = [1.22, 1.22, 0.55, 0.55, deg_to_rad(6), -0.52 + bounce]
		leg_spread = 0.3
	elif not is_on_floor():
		targets = [0.55, -0.35, 0.7, 0.7, deg_to_rad(6), 0.0]
	elif ground_speed > 0.3:
		_anim_time += delta * ground_speed * 2.05
		var swing := sin(_anim_time) \
			* clampf(ground_speed / sprint_speed, 0.35, 1.0) * 0.72
		targets = [swing, -swing, -swing * 0.75, swing * 0.75,
			deg_to_rad(6), absf(cos(_anim_time)) * 0.05]
	else:
		_anim_time += delta * 1.6
		var breathe := sin(_anim_time) * 0.045
		targets = [0.0, 0.0, breathe, -breathe, deg_to_rad(6), breathe * 0.35]
	if combat.is_blocking:
		targets[2] = 1.3
		_model_yaw = lerp_angle(_model_yaw, _cam_yaw, delta * 10.0)
	if combat.is_swinging():
		# Forward slash: arm sweeps from raised-back to low-front,
		# across the body per combo direction. Never backward.
		var progress := combat.swing_progress()
		var slash := Combat._ease_in_out(
			clampf((progress - 0.28) / 0.34, 0.0, 1.0))
		var windup := Combat._ease_out(clampf(progress / 0.28, 0.0, 1.0))
		var recover := Combat._ease_out(
			clampf((progress - 0.62) / 0.38, 0.0, 1.0))
		var arm_x := lerpf(0.4, 2.35, windup)
		arm_x = lerpf(arm_x, -0.55, slash)
		arm_x = lerpf(arm_x, targets[3], recover)
		targets[3] = arm_x
		var cross: float = [0.85, -0.85, 0.0][combat.combo_index % 3]
		var arm_z: float = deg_to_rad(6) + cross * sin(slash * PI) \
			- cross * 0.4 * windup * (1.0 - slash)
		targets[4] = lerpf(arm_z, deg_to_rad(6), recover)
		if Settings.grip_style == "two_hand":
			targets[2] = targets[3] * 0.92
		_model_yaw = lerp_angle(_model_yaw, _cam_yaw, delta * 14.0)
	# Ease every joint toward its target: no snapping between poses.
	var blend := 1.0 - exp(-16.0 * delta)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, targets[0], blend)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, targets[1], blend)
	leg_l.rotation.z = lerpf(leg_l.rotation.z, leg_spread, blend)
	leg_r.rotation.z = lerpf(leg_r.rotation.z, -leg_spread, blend)
	arm_l.rotation.x = lerpf(arm_l.rotation.x, targets[2], blend)
	arm_r.rotation.x = lerpf(arm_r.rotation.x, targets[3], blend)
	arm_r.rotation.z = lerpf(arm_r.rotation.z, targets[4], blend)
	_knight_model.position.y = lerpf(_knight_model.position.y, targets[5], blend)
	# Grip style also flips the TPP sword in the hand.
	var sword := arm_r.get_node_or_null("Sword") as Node3D
	if sword != null:
		var target_rot := Vector3(deg_to_rad(-12), 0, 0)
		if Settings.grip_style == "reverse":
			target_rot = Vector3(deg_to_rad(168), 0, 0)
		elif Settings.grip_style == "two_hand":
			target_rot = Vector3(deg_to_rad(-30), 0, 0)
		sword.rotation = sword.rotation.lerp(target_rot, blend)


## Footsteps by distance travelled, surface picked by zone.
func _update_footsteps(delta: float) -> void:
	if mounted_horse != null or not is_on_floor():
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed < 0.6:
		return
	_step_distance += speed * delta
	var stride := 2.3 if speed > 5.5 else 1.85
	if _step_distance >= stride:
		_step_distance = 0.0
		AudioManager.play_sfx("step_" + _surface_at(global_position),
			-13.0 if speed <= 5.5 else -10.0)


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
			combat.heal(55.0)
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
