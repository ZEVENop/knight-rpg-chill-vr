class_name DemonKing
extends CharacterBody3D
## DemonKing — simple two-phase boss for the fortress arena.
##
## Entering the arena trigger calls start_boss(), which forces Mission
## Mode (Chill Mode cannot skip the finale) and shows the boss bar via
## signals the HUD listens to. Defeat sets the world flag and completes
## the final quest.

signal boss_started
signal boss_hp_changed(current: float, maximum: float)
signal boss_defeated

@export var max_hp: float = 320.0
@export var move_speed: float = 3.0
@export var attack_damage: float = 22.0
@export var attack_range: float = 3.0
@export var attack_cooldown: float = 1.8

var hp: float
var is_active: bool = false
var is_defeated: bool = false

var _attack_timer: float = 0.0
var _player: Node3D


func _ready() -> void:
	hp = max_hp
	add_to_group("boss")
	if GameState.get_flag("demon_king_defeated"):
		is_defeated = true
		visible = false
		set_physics_process(false)


func start_boss() -> void:
	if is_active or is_defeated:
		return
	is_active = true
	GameState.boss_active = true
	GameState.force_mission_mode()
	boss_started.emit()
	boss_hp_changed.emit(hp, max_hp)


func take_damage(amount: float) -> void:
	if is_defeated:
		return
	if not is_active:
		start_boss()
	hp = clampf(hp - amount, 0.0, max_hp)
	boss_hp_changed.emit(hp, max_hp)
	if hp <= 0.0:
		_defeat()


func _defeat() -> void:
	is_defeated = true
	is_active = false
	GameState.boss_active = false
	GameState.set_flag("demon_king_defeated", true)
	if QuestManager.is_active("defeat_demon_king"):
		QuestManager.complete_quest("defeat_demon_king")
	boss_defeated.emit()
	# Placeholder death: sink and fade by hiding after a beat.
	var tween := create_tween()
	tween.tween_property(self, "position:y", position.y - 2.5, 1.4)
	tween.tween_callback(queue_free)


func _physics_process(delta: float) -> void:
	if not is_active or is_defeated:
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
		if _player == null:
			return
	_attack_timer = maxf(0.0, _attack_timer - delta)
	# Phase two below half HP: faster and hits harder.
	var enraged := hp < max_hp * 0.5
	var speed := move_speed * (1.45 if enraged else 1.0)
	var to_player := _player.global_position - global_position
	to_player.y = 0.0
	var distance := to_player.length()
	if distance > attack_range:
		var direction := to_player.normalized()
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = 0.0
		velocity.z = 0.0
		if _attack_timer <= 0.0:
			_attack_timer = attack_cooldown * (0.7 if enraged else 1.0)
			var combat: Node = _player.get_node_or_null("XROrigin3D/XRCamera3D/Combat")
			if combat != null and combat.has_method("take_damage"):
				combat.take_damage(attack_damage * (1.35 if enraged else 1.0))
	if distance > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-to_player.x, -to_player.z), delta * 4.0)
	if not is_on_floor():
		velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity") * delta
	else:
		velocity.y = -0.5
	move_and_slide()
