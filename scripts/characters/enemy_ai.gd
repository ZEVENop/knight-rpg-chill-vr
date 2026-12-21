class_name EnemyAI
extends CharacterBody3D
## EnemyAI — simple wander/chase/attack with mode-aware aggro.
##
## Mission Mode: aggros on sight. Chill Mode: passive unless damaged
## (provoked). Toggling to Chill de-aggros and sends it home.

signal died(enemy: EnemyAI)

enum State { IDLE, WANDER, CHASE, ATTACK, RETURN_HOME, DEAD }

@export var max_hp: float = 60.0
@export var move_speed: float = 3.4
@export var aggro_range: float = 13.0
@export var attack_range: float = 2.1
@export var attack_damage: float = 12.0
@export var attack_cooldown: float = 1.3

var hp: float
var state: int = State.IDLE
var provoked: bool = false

var _home: Vector3
var _wander_target: Vector3
var _state_timer: float = 0.0
var _attack_timer: float = 0.0
var _player: Node3D


func _ready() -> void:
	hp = max_hp
	_home = global_position
	_wander_target = _home
	add_to_group("enemies")
	GameState.mode_changed.connect(_on_mode_changed)


func _on_mode_changed(new_mode: int) -> void:
	if new_mode == GameState.PlayMode.CHILL and not provoked:
		state = State.RETURN_HOME


func take_damage(amount: float) -> void:
	if state == State.DEAD:
		return
	hp -= amount
	provoked = true
	if hp <= 0.0:
		state = State.DEAD
		died.emit(self)
		queue_free()
	else:
		state = State.CHASE


func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
	_attack_timer = maxf(0.0, _attack_timer - delta)
	_state_timer -= delta

	var to_player := Vector3.INF
	var player_distance := INF
	if _player != null:
		to_player = _player.global_position - global_position
		to_player.y = 0.0
		player_distance = to_player.length()

	match state:
		State.IDLE:
			velocity.x = 0.0
			velocity.z = 0.0
			if _should_aggro(player_distance):
				state = State.CHASE
			elif _state_timer <= 0.0:
				_pick_wander_target()
				state = State.WANDER
				_state_timer = randf_range(2.5, 5.0)
		State.WANDER:
			_move_toward(_wander_target, move_speed * 0.4, delta)
			if _should_aggro(player_distance):
				state = State.CHASE
			elif _state_timer <= 0.0 or global_position.distance_to(_wander_target) < 1.0:
				state = State.IDLE
				_state_timer = randf_range(1.5, 4.0)
		State.CHASE:
			if not provoked and GameState.is_chill():
				state = State.RETURN_HOME
			elif player_distance <= attack_range:
				state = State.ATTACK
			elif player_distance > aggro_range * 2.2 and not provoked:
				state = State.RETURN_HOME
			elif _player != null:
				_move_toward(_player.global_position, move_speed, delta)
		State.ATTACK:
			velocity.x = 0.0
			velocity.z = 0.0
			if _player != null:
				_face_toward(_player.global_position, delta)
			if player_distance > attack_range * 1.25:
				state = State.CHASE
			elif _attack_timer <= 0.0:
				_attack_timer = attack_cooldown
				if _player != null and _player.has_method("get_hp"):
					var combat: Node = _player.get_node_or_null("XROrigin3D/XRCamera3D/Combat")
					if combat != null and combat.has_method("take_damage"):
						combat.take_damage(attack_damage)
		State.RETURN_HOME:
			provoked = false
			_move_toward(_home, move_speed * 0.7, delta)
			if global_position.distance_to(_home) < 1.0:
				state = State.IDLE
				_state_timer = 2.0

	if not is_on_floor():
		velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity") * delta
	else:
		velocity.y = -0.5
	move_and_slide()


func _should_aggro(player_distance: float) -> bool:
	if player_distance > aggro_range:
		return false
	# The Chill Mode promise: passive unless provoked.
	return provoked or not GameState.is_chill()


func _pick_wander_target() -> void:
	var offset := Vector3(randf_range(-7.0, 7.0), 0.0, randf_range(-7.0, 7.0))
	_wander_target = _home + offset


func _move_toward(target: Vector3, speed: float, delta: float) -> void:
	var direction := target - global_position
	direction.y = 0.0
	if direction.length() < 0.2:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	direction = direction.normalized()
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	_face_toward(target, delta)


func _face_toward(target: Vector3, delta: float) -> void:
	var direction := target - global_position
	if direction.length() < 0.1:
		return
	var target_yaw := atan2(-direction.x, -direction.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, delta * 6.0)
