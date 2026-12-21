class_name Combat
extends Node3D
## Combat — sword swing, shield block, HP and stamina for the player.
##
## The swing enables a hit Area3D in front of the player for a short
## window; anything with a take_damage(amount) method gets hit once
## per swing. Blocking reduces incoming damage and costs stamina.

signal hp_changed(current: float, maximum: float)
signal stamina_changed(current: float, maximum: float)
signal died
signal respawned

@export var max_hp: float = 100.0
@export var max_stamina: float = 100.0
@export var sword_damage: float = 25.0
@export var attack_stamina_cost: float = 18.0
@export var block_stamina_cost: float = 12.0
@export var sprint_stamina_per_second: float = 14.0
@export var stamina_regen_per_second: float = 22.0
@export var swing_duration: float = 0.38
@export var block_damage_multiplier: float = 0.15

var hp: float
var stamina: float
var is_blocking: bool = false
var is_dead: bool = false

var _swing_timer: float = 0.0
var _hit_this_swing: Array = []
var _regen_delay: float = 0.0

@onready var hit_area: Area3D = $SwordHitArea
@onready var sword_pivot: Node3D = $SwordPivot
@onready var shield_pivot: Node3D = $ShieldPivot


func _ready() -> void:
	hp = max_hp
	stamina = max_stamina
	hit_area.monitoring = false
	hit_area.body_entered.connect(_on_hit_area_body_entered)
	hp_changed.emit(hp, max_hp)
	stamina_changed.emit(stamina, max_stamina)


func _process(delta: float) -> void:
	if _swing_timer > 0.0:
		_swing_timer -= delta
		var progress := 1.0 - clampf(_swing_timer / swing_duration, 0.0, 1.0)
		# Simple diagonal slash arc for the placeholder sword.
		sword_pivot.rotation.z = lerpf(0.9, -1.1, progress)
		sword_pivot.rotation.x = lerpf(-0.4, 0.5, progress)
		if _swing_timer <= 0.0:
			hit_area.monitoring = false
			sword_pivot.rotation = Vector3.ZERO
	# Idle: shield rests low in the left corner, clear of the touch
	# joystick. Blocking: raised toward centre screen. (It used to
	# sit 0.35 m from the camera and filled a quarter of the phone
	# screen — first playtest screenshot.)
	shield_pivot.position = Vector3(-0.35, -0.3, -0.7) if is_blocking \
		else Vector3(-0.5, -0.52, -0.92)
	shield_pivot.rotation.y = 0.0 if is_blocking else 0.5
	_regen_delay = maxf(0.0, _regen_delay - delta)
	if _regen_delay <= 0.0 and stamina < max_stamina and not is_dead:
		_set_stamina(stamina + stamina_regen_per_second * delta)


func try_attack() -> bool:
	if is_dead or _swing_timer > 0.0 or is_blocking:
		return false
	if not _spend_stamina(attack_stamina_cost):
		return false
	_swing_timer = swing_duration
	_hit_this_swing.clear()
	hit_area.monitoring = true
	# Bodies already inside the arc when the swing starts.
	for body in hit_area.get_overlapping_bodies():
		_hit_body(body)
	return true


func is_swinging() -> bool:
	return _swing_timer > 0.0


func swing_progress() -> float:
	if _swing_timer <= 0.0:
		return 0.0
	return 1.0 - clampf(_swing_timer / swing_duration, 0.0, 1.0)


func set_blocking(value: bool) -> void:
	is_blocking = value and not is_dead


func drain_sprint_stamina(delta: float) -> bool:
	if stamina <= 0.0:
		return false
	_set_stamina(stamina - sprint_stamina_per_second * delta)
	_regen_delay = 0.6
	return stamina > 0.0


func take_damage(amount: float) -> void:
	if is_dead:
		return
	var final_amount := amount
	if is_blocking:
		final_amount = amount * block_damage_multiplier
		_spend_stamina(block_stamina_cost)
	hp = clampf(hp - final_amount, 0.0, max_hp)
	hp_changed.emit(hp, max_hp)
	if hp <= 0.0:
		is_dead = true
		died.emit()


func heal(amount: float) -> void:
	if is_dead:
		return
	hp = clampf(hp + amount, 0.0, max_hp)
	hp_changed.emit(hp, max_hp)


func set_hp(value: float) -> void:
	hp = clampf(value, 0.0, max_hp)
	is_dead = hp <= 0.0
	hp_changed.emit(hp, max_hp)


func respawn() -> void:
	hp = max_hp
	stamina = max_stamina
	is_dead = false
	hp_changed.emit(hp, max_hp)
	stamina_changed.emit(stamina, max_stamina)
	respawned.emit()


func _spend_stamina(amount: float) -> bool:
	if stamina < amount:
		return false
	_set_stamina(stamina - amount)
	_regen_delay = 0.8
	return true


func _set_stamina(value: float) -> void:
	stamina = clampf(value, 0.0, max_stamina)
	stamina_changed.emit(stamina, max_stamina)


func _on_hit_area_body_entered(body: Node3D) -> void:
	_hit_body(body)


func _hit_body(body: Node3D) -> void:
	if body in _hit_this_swing:
		return
	if body.has_method("take_damage") and not body.is_in_group("player"):
		_hit_this_swing.append(body)
		body.take_damage(sword_damage)
