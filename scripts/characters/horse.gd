class_name Horse
extends CharacterBody3D
## Horse — mountable, whistle-recallable, calm by default.
##
## Interact (E / F) mounts or dismounts. While mounted the player
## input drives the horse through walk/trot/gallop speeds and the
## player rig follows the Saddle marker with horizon locking.
## Whistling (H) calls the horse to walk to the player.

signal mounted(rider: Node3D)
signal dismounted

@export var walk_speed: float = 2.2
@export var trot_speed: float = 5.5
@export var gallop_speed: float = 10.0
@export var turn_speed: float = 1.6
@export var recall_stop_distance: float = 2.6

var rider: Node3D = null
var _recall_target: Vector3 = Vector3.INF
var _bob_time: float = 0.0

@onready var saddle: Marker3D = $Saddle
@onready var body_mesh: Node3D = $Body


func _ready() -> void:
	add_to_group("horse")


func get_interact_prompt() -> String:
	return "Dismount horse" if rider != null else "Mount horse"


func interact(player: Node3D) -> void:
	if rider == null:
		mount(player)
	elif rider == player:
		force_dismount()


func mount(player: Node3D) -> void:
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
	velocity.x = desired.x
	velocity.z = desired.z
	move_and_slide()

	# Gentle body bob and roll; the player's horizon lock cancels the
	# roll in VR so the horizon stays level while riding.
	var ground_speed := Vector2(velocity.x, velocity.z).length()
	if ground_speed > 0.2:
		_bob_time += delta * ground_speed * 1.4
		body_mesh.position.y = absf(sin(_bob_time)) * 0.07
		rotation.z = sin(_bob_time) * 0.025
	else:
		body_mesh.position.y = lerpf(body_mesh.position.y, 0.0, delta * 6.0)
		rotation.z = lerpf(rotation.z, 0.0, delta * 6.0)
