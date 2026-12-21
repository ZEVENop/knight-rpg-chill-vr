class_name DemonKing
extends CharacterBody3D
## DemonKing — simple two-phase boss for the fortress arena.
##
## v0.3.9: he waits on the floor-3 throne dais. The arena trigger
## (floor 3 only, gated in main.gd) calls start_boss() in Mission
## Mode; Chill Mode stays peaceful on entry and is never forced
## into Mission Mode — only attacking him on floor 3 provokes the
## fight. Shows the boss bar via signals the HUD listens to.
## Defeat sets the world flag and completes the final quest.

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")

signal boss_started
signal boss_hp_changed(current: float, maximum: float)
signal boss_defeated
signal damaged(amount: float, crit: bool)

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
var _loco
var _loco_visuals: Node
var _roared_phase_two: bool = false
var _hp_bar: Node3D
var _telegraph_timer: float = 0.0
var _slam_cooldown: float = 5.0
var _combo_left: int = 0
var _flash_timer: float = 0.0


func _ready() -> void:
	hp = max_hp
	add_to_group("boss")
	_hp_bar = HealthBar3D.new()
	_hp_bar.position = Vector3(0, 4.3, 0)
	_hp_bar.scale = Vector3(1.8, 1.4, 1.0)
	add_child(_hp_bar)
	_hp_bar.set_fraction(1.0)
	_hp_bar.set_visible_bar(false)
	if GameState.get_flag("demon_king_defeated"):
		is_defeated = true
		visible = false
		set_physics_process(false)


func start_boss() -> void:
	if is_active or is_defeated:
		return
	is_active = true
	AudioManager.play_sfx_3d("demon_roar", global_position, 0.0, 0.02)
	AudioManager.set_music_mode(AudioManager.MusicMode.BOSS)
	GameState.boss_active = true
	# Chill promise: a provoked fight in Chill never forces
	# Mission Mode (main.gd also keeps the arena trigger from
	# starting the fight at all while chilling).
	if not GameState.is_chill():
		GameState.force_mission_mode()
	boss_started.emit()
	boss_hp_changed.emit(hp, max_hp)


func take_damage(amount: float, _stun_seconds: float = 0.0,
		crit: bool = false) -> void:
	if is_defeated:
		return
	# Aggro + boss bar only when the player is on floor 3 with
	# him; damage from the hall/gallery below never wakes him.
	if not is_active and _player_on_throne_floor():
		start_boss()
	hp = clampf(hp - amount, 0.0, max_hp)
	boss_hp_changed.emit(hp, max_hp)
	damaged.emit(amount, crit)
	if _hp_bar != null:
		_hp_bar.set_fraction(clampf(hp / max_hp, 0.0, 1.0))
		_hp_bar.set_visible_bar(hp > 0.0)
	_flash_timer = 0.09
	var visuals := get_node_or_null("Visuals")
	if visuals != null:
		var flash_mat := StandardMaterial3D.new()
		flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flash_mat.albedo_color = Color(1.0, 0.9, 0.88)
		_apply_flash(visuals, flash_mat)
	CombatVFX.burst(self, Vector3(0, 2.0, 0),
		Color(1.0, 0.8, 0.35) if crit else Color(0.65, 0.3, 1.0),
		26 if crit else 16, 3.0)
	if hp < max_hp * 0.5 and hp > 0.0 and not _roared_phase_two:
		_roared_phase_two = true
		AudioManager.play_sfx_3d("demon_laugh", global_position, -2.0, 0.02)
	if hp <= 0.0:
		_defeat()


## True when the player is up on the throne floor (Y10) inside
## the keep footprint. No player node (unit tests) counts as
## present so direct take_damage calls still behave.
func _player_on_throne_floor() -> bool:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return true
	var p := player.global_position
	return p.y >= 8.5 and absf(p.x) <= 14.5 \
		and p.z >= -130.5 and p.z <= -107.5


func _defeat() -> void:
	is_defeated = true
	is_active = false
	AudioManager.play_sfx_3d("demon_roar", global_position, -2.0, 0.05)
	AudioManager.start_gameplay_music()
	GameState.boss_active = false
	GameState.set_flag("demon_king_defeated", true)
	if QuestManager.is_active("defeat_demon_king"):
		QuestManager.complete_quest("defeat_demon_king")
	boss_defeated.emit()
	ProgressManager.add_xp(150)
	if _hp_bar != null:
		_hp_bar.set_visible_bar(false)
	# Placeholder death: sink and fade by hiding after a beat.
	var tween := create_tween()
	tween.tween_property(self, "position:y", position.y - 2.5, 1.4)
	tween.tween_callback(queue_free)


func _physics_process(delta: float) -> void:
	if is_defeated:
		return
	if not is_active:
		_animate(delta) # Idle breathing on the throne approach.
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
		if _player == null:
			return
	_attack_timer = maxf(0.0, _attack_timer - delta)
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			var visuals := get_node_or_null("Visuals")
			if visuals != null:
				_clear_flash(visuals)
	_slam_cooldown -= delta
	if _telegraph_timer > 0.0:
		_telegraph_timer -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		if _telegraph_timer <= 0.0:
			_slam()
		move_and_slide()
		_animate(delta)
		return
	# Phase two below half HP: faster and hits harder.
	var enraged := hp < max_hp * 0.5
	var speed := move_speed * (1.45 if enraged else 1.0)
	var to_player := _player.global_position - global_position
	to_player.y = 0.0
	var distance := to_player.length()
	if _slam_cooldown <= 0.0 and distance < 7.5:
		# Roaring telegraph before the slam: dodge window.
		_telegraph_timer = 0.85
		_slam_cooldown = 6.5 if hp >= max_hp * 0.5 else 4.8
		AudioManager.play_sfx_3d("boss_telegraph", global_position, -1.0, 0.02)
		CombatVFX.burst(self, Vector3(0, 2.6, 0), Color(1.0, 0.3, 0.25), 30, 2.2)
		return
	if distance > attack_range:
		var direction := to_player.normalized()
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = 0.0
		velocity.z = 0.0
		if _attack_timer <= 0.0:
			# Multi-hit combo: three faster swipes.
			_combo_left = 2 if _combo_left <= 0 else _combo_left - 1
			_attack_timer = (attack_cooldown * (0.7 if enraged else 1.0)) \
				* (0.45 if _combo_left > 0 else 1.15)
			AudioManager.play_sfx_3d("enemy_attack", global_position, -4.0)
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
	_animate(delta)


func _ensure_locomotion() -> void:
	var visuals := get_node_or_null("Visuals")
	if visuals == null or visuals == _loco_visuals:
		return
	_loco_visuals = visuals
	_loco = LocomotionScript.new()
	# Huge body: shorter relative stride, slower cadence.
	_loco.setup(visuals, {"amplitude_scale": 0.78})


func _animate(delta: float) -> void:
	_ensure_locomotion()
	if _loco == null:
		return
	var speed := Vector2(velocity.x, velocity.z).length() if is_active else 0.0
	var overrides := {}
	if _telegraph_timer > 0.0:
		# Roaring slam telegraph: both arms raised overhead.
		overrides["arm_l"] = Vector3(2.5, 0.4, 0.7)
		overrides["arm_l_weight"] = 1.0
		overrides["arm_r"] = Vector3(2.5, 0.4, 0.7)
		overrides["arm_r_weight"] = 1.0
	elif is_active and _attack_timer > attack_cooldown * 0.55:
		var swing_t := clampf(1.0 - _attack_timer / attack_cooldown, 0.0, 1.0)
		var raise := sin(swing_t * PI)
		overrides["arm_r"] = Vector3(0.5 + 1.9 * raise, 0.2,
			0.4 + 0.7 * raise)
		overrides["arm_r_weight"] = 1.0
	_loco.update(delta, speed, is_on_floor(), velocity.y, overrides)


func _slam() -> void:
	AudioManager.play_sfx_3d("boss_slam", global_position, 0.0, 0.02)
	CombatVFX.burst(self, Vector3(0, 0.5, 0), Color(0.85, 0.35, 0.9), 46, 4.2)
	CombatVFX.ring(self, Vector3(0, 0.25, 0), Color(1.0, 0.4, 0.3), 5.2)
	CombatVFX.shake(self, 0.06, 0.35) # boss slam camera shake
	if _player != null:
		var distance := global_position.distance_to(_player.global_position)
		if distance <= 5.4:
			var combat: Node = _player.get_node_or_null(
				"XROrigin3D/XRCamera3D/Combat")
			if combat != null:
				combat.take_damage(30.0 if hp >= max_hp * 0.5 else 40.0)


func _apply_flash(node: Node, material: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = material
	for child in node.get_children():
		_apply_flash(child, material)


func _clear_flash(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = null
	for child in node.get_children():
		_clear_flash(child)
