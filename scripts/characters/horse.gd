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
var _recall_target: Vector3 = Vector3.INF
var _loco
var _loco_body: Node

@onready var saddle: Marker3D = $Saddle
@onready var body_mesh: Node3D = $Body


func _ready() -> void:
	add_to_group("horse")
	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.7
	floor_block_on_wall = true
	safe_margin = 0.04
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
		velocity.y = -0.5
	# Ease between gaits instead of snapping velocity: the leg
	# cycle blends walk -> trot -> gallop with the speed.
	var accel := 5.5 if desired.length() > Vector2(velocity.x, velocity.z).length() else 7.5
	velocity.x = move_toward(velocity.x, desired.x, accel * delta)
	velocity.z = move_toward(velocity.z, desired.z, accel * delta)
	move_and_slide()
	_animate_gait(delta)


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
