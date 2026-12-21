class_name Horse
extends CharacterBody3D
## Horse — mountable, whistle-recallable, calm by default.
##
## Interact (E / F) mounts or dismounts. While mounted the player
## input drives the horse through walk/trot/gallop speeds and the
## player rig follows the Saddle marker with horizon locking.
## Whistling (H) calls the horse to walk to the player.

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")

signal mounted(rider: Node3D)
signal dismounted

@export var walk_speed: float = 2.2
@export var trot_speed: float = 5.5
@export var gallop_speed: float = 10.0
@export var turn_speed: float = 1.6
@export var recall_stop_distance: float = 2.6

var rider: Node3D = null
# Render interpolation of the visual body (30 tps physics vs
# 50-64 fps render; Godot 4.3 has no 3D physics interpolation).
var _phys_prev_pos: Vector3 = Vector3.ZERO
var _phys_curr_pos: Vector3 = Vector3.ZERO
var _recall_target: Vector3 = Vector3.INF
var _loco
var _loco_body: Node

@onready var saddle: Marker3D = $Saddle
@onready var body_mesh: Node3D = $Body


func _ready() -> void:
	add_to_group("horse")
	# Hill climbing (v0.3.4): 55 deg floor angle, long snap for
	# slopes/bridge/stairs, no wall-block snagging. Cliffs
	# steeper than 55 deg remain walls blocked by collision.
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.9
	floor_block_on_wall = false
	safe_margin = 0.04
	_phys_prev_pos = global_position
	_phys_curr_pos = global_position
	var mi := MeshInstance3D.new()
	mi.name = "BlobShadow"
	var quad := PlaneMesh.new()
	quad.size = Vector2(1.5, 2.4)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0, 0, 0, 0.32)
	quad.material = mat
	mi.mesh = quad
	mi.position.y = 0.03
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func get_interact_prompt() -> String:
	return "Dismount horse" if rider != null else "Mount horse"


func interact(player: Node3D) -> void:
	if rider == null:
		mount(player)
	elif rider == player:
		force_dismount()


func mount(player: Node3D) -> void:
	AudioManager.play_sfx_3d("neigh", global_position, -6.0)
	AudioManager.play_sfx_3d("saddle", global_position, -9.0)
	rider = player
	_recall_target = Vector3.INF
	if player.has_method("mount_horse"):
		player.mount_horse(self)
	mounted.emit(player)


func force_dismount() -> void:
	if rider != null and rider.has_method("dismount_horse"):
		rider.dismount_horse()
	rider = null
	dismounted.emit()


func recall_to(target: Vector3) -> void:
	if rider == null:
		_recall_target = target
		AudioManager.play_sfx_3d("neigh", global_position, -8.0)


## move_and_slide + step-up assist (see player.gd): grounded
## blocked movement tries a STEP_HEIGHT lift/forward/settle,
## kept only when landing on a floor within floor_max_angle.
const STEP_HEIGHT: float = 0.45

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
		return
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
	var desired := Vector3.ZERO
	var speed := 0.0
	if rider != null:
		var move := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		# Steering: left/right turns the horse, forward/back sets gait.
		rotate_y(-move.x * turn_speed * delta)
		var forward_input := -move.y
		if forward_input > 0.75 and Input.is_action_pressed("sprint"):
			speed = gallop_speed
		elif forward_input > 0.35:
			speed = trot_speed
		elif forward_input > 0.05:
			speed = walk_speed
		elif forward_input < -0.2:
			speed = -walk_speed * 0.6
		desired = -transform.basis.z * speed
	elif _recall_target != Vector3.INF:
		var to_target := _recall_target - global_position
		to_target.y = 0.0
		if to_target.length() <= recall_stop_distance:
			_recall_target = Vector3.INF
		else:
			var target_yaw := atan2(-to_target.x, -to_target.z)
			rotation.y = lerp_angle(rotation.y, target_yaw, delta * 3.0)
			speed = trot_speed if to_target.length() > 12.0 else walk_speed
			desired = -transform.basis.z * speed

	if not is_on_floor():
		velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity") * delta
	else:
		velocity.y = -1.0 # ground stick for slope contact
	# Ease between gaits instead of snapping velocity: the leg
	# cycle blends walk -> trot -> gallop with the speed.
	var accel := 5.5 if desired.length() > Vector2(velocity.x, velocity.z).length() else 7.5
	velocity.x = move_toward(velocity.x, desired.x, accel * delta)
	velocity.z = move_toward(velocity.z, desired.z, accel * delta)
	_move_and_slide_step(delta)
	if global_position.distance_squared_to(_phys_curr_pos) > 4.0:
		_phys_prev_pos = global_position
	else:
		_phys_prev_pos = _phys_curr_pos
	_phys_curr_pos = global_position
	_animate_gait(delta)


func _process(_delta: float) -> void:
	# Offset the visual body by the interpolated delta so the
	# horse (and seated rider framing) doesn't step at 30 Hz.
	if body_mesh == null:
		return
	var interp := _phys_prev_pos.lerp(_phys_curr_pos,
		Engine.get_physics_interpolation_fraction())
	var offset := interp - global_position
	if offset.length_squared() > 1.0:
		offset = Vector3.ZERO
	var local := Basis(Vector3.UP, -rotation.y) * offset
	body_mesh.position.x = local.x
	body_mesh.position.z = local.z


## Shared locomotion gait: 4-beat walk, diagonal trot, gallop
## with suspension, knee/hock + fetlock bend, body bob/pitch/roll.
## The rounded Body is swapped in by the art pass after _ready,
## so attach lazily whenever the body node changes.
func _ensure_locomotion() -> void:
	if body_mesh == null or body_mesh == _loco_body:
		return
	if body_mesh.get_node_or_null("LegFL") == null:
		return
	_loco_body = body_mesh
	_loco = LocomotionScript.new()
	_loco.setup(body_mesh, {"style": "horse"})
	_loco.foot_planted.connect(_on_hoof_planted)


func _on_hoof_planted(_leg: int) -> void:
	var gait_speed := Vector2(velocity.x, velocity.z).length()
	AudioManager.play_sfx_3d("hoof", global_position,
		-12.0 if gait_speed <= 3.5 else -9.0)


func _animate_gait(delta: float) -> void:
	_ensure_locomotion()
	if _loco == null:
		return
	# Signed speed along facing (backing up walks in reverse).
	var forward_speed := Vector3(velocity.x, 0, velocity.z).dot(
		-transform.basis.z)
	_loco.update(delta, forward_speed, is_on_floor(), velocity.y)


## Gait phase for the rider's seated bounce sync.
func get_gait_phase() -> float:
	_ensure_locomotion()
	return _loco.phase if _loco != null else 0.0
