class_name EnemyAI
extends CharacterBody3D
## EnemyAI — simple wander/chase/attack with mode-aware aggro.
##
## Mission Mode: aggros on sight. Chill Mode: passive unless damaged
## (provoked). Toggling to Chill de-aggros and sends it home.

signal died(enemy: EnemyAI)
signal damaged(enemy: EnemyAI, amount: float, crit: bool)

enum State { IDLE, WANDER, CHASE, ATTACK, RETURN_HOME, DEAD }

@export var max_hp: float = 60.0
@export var move_speed: float = 3.4
@export var aggro_range: float = 13.0
@export var attack_range: float = 2.1
@export var attack_damage: float = 12.0
@export var attack_cooldown: float = 1.3
@export var enemy_type: String = "goblin"
@export var display_name: String = "Goblin"

var hp: float
var state: int = State.IDLE
var provoked: bool = false

var _home: Vector3
var _wander_target: Vector3
var _state_timer: float = 0.0
var _attack_timer: float = 0.0
var _player: Node3D
var _anim_time: float = 0.0
var _growled: bool = false
var stun_timer: float = 0.0
var _hp_bar: Node3D
var _flash_timer: float = 0.0
var _knockback: Vector3 = Vector3.ZERO
var _chase_voice_timer: float = 0.0
var _label_timer: float = 0.0


func _ready() -> void:
	hp = max_hp
	_home = global_position
	_wander_target = _home
	add_to_group("enemies")
	add_to_group("enemy_" + enemy_type)
	GameState.mode_changed.connect(_on_mode_changed)
	_hp_bar = HealthBar3D.new()
	_hp_bar.position = Vector3(0, 2.35 if enemy_type != "spore_brute"
		and enemy_type != "cursed_tree" else 3.4, 0)
	add_child(_hp_bar)
	_hp_bar.set_fraction(1.0)
	_hp_bar.set_visible_bar(false)


func _on_mode_changed(new_mode: int) -> void:
	if new_mode == GameState.PlayMode.CHILL and not provoked:
		state = State.RETURN_HOME


func take_damage(amount: float, stun_seconds: float = 0.0,
		crit: bool = false) -> void:
	if state == State.DEAD:
		return
	hp -= amount
	provoked = true
	stun_timer = maxf(stun_timer, stun_seconds)
	damaged.emit(self, amount, crit)
	_flash()
	if _hp_bar != null:
		_hp_bar.set_fraction(clampf(hp / max_hp, 0.0, 1.0))
		_hp_bar.set_visible_bar(hp > 0.0)
	# Knockback away from the player.
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		var away: Vector3 = global_position - player.global_position
		away.y = 0.0
		if away.length() > 0.05:
			_knockback = away.normalized() * (3.2 if crit else 2.0)
	CombatVFX.burst(self, Vector3(0, 1.25, 0),
		Color(1.0, 0.85, 0.4) if crit else Color(0.55, 0.3, 0.85),
		22 if crit else 14)
	if hp <= 0.0:
		state = State.DEAD
		if _hp_bar != null:
			_hp_bar.set_visible_bar(false)
		var label := get_node_or_null("NameLabel") as Label3D
		if label != null:
			label.visible = false
		AudioManager.play_sfx_3d(_voice("death"), global_position, -3.0)
		CombatVFX.burst(self, Vector3(0, 1.0, 0), Color(0.35, 0.2, 0.55), 34, 3.2)
		died.emit(self)
		queue_free()
	else:
		AudioManager.play_sfx_3d(_voice("hurt"), global_position, -5.0)
		state = State.CHASE


func _voice(kind: String) -> String:
	match enemy_type:
		"imp":
			return "imp_" + kind if kind in ["growl", "hurt", "death"] else "enemy_attack"
		"spore_brute", "cursed_tree":
			return "brute_growl" if kind == "growl" else "enemy_" + kind
		"skeleton":
			return "skeleton_rattle" if kind in ["growl", "hurt"] \
				else "skeleton_death" if kind == "death" else "enemy_attack"
		_:
			return "goblin_growl" if kind == "growl" else "enemy_" + kind


func _flash() -> void:
	_flash_timer = 0.09
	var visuals := get_node_or_null("Visuals")
	if visuals == null:
		return
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.albedo_color = Color(1.0, 0.92, 0.9)
	_apply_flash(visuals, flash_mat)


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


## Brighter glowing eyes at night in Mission Mode (Demon Moon).
func set_eye_glow(darkness: float, mission: bool) -> void:
	var visuals := get_node_or_null("Visuals")
	if visuals == null:
		return
	var energy := 1.2 + darkness * (2.6 if mission else 0.7)
	for eye_name in ["EyeL", "EyeR"]:
		var eye := _find_named(visuals, eye_name) as MeshInstance3D
		if eye != null:
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color(1.0, 0.85, 0.25)
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.8, 0.2)
			mat.emission_energy_multiplier = energy
			eye.material_override = mat


func _find_named(node: Node, target: String) -> Node:
	if node.name == target:
		return node
	for child in node.get_children():
		var found := _find_named(child, target)
		if found != null:
			return found
	return null


func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return
	if stun_timer > 0.0:
		stun_timer -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta
		move_and_slide()
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
	_attack_timer = maxf(0.0, _attack_timer - delta)
	_state_timer -= delta
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			var visuals := get_node_or_null("Visuals")
			if visuals != null:
				_clear_flash(visuals)
	_label_timer -= delta
	if _label_timer <= 0.0:
		_label_timer = 0.4
		var label := get_node_or_null("NameLabel") as Label3D
		if label != null and _player != null:
			# Nameplates only when near or damaged: no overlap clutter.
			label.visible = global_position.distance_to(
				_player.global_position) < 17.0 or hp < max_hp
	# SAFE ZONE RULE: never chase into a settlement; turn back home.
	if ProgressManager.is_safe_position(global_position) \
			or (_player != null
				and ProgressManager.is_safe_position(_player.global_position)
				and state in [State.CHASE, State.ATTACK]):
		provoked = false
		_growled = false
		state = State.RETURN_HOME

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
			if not _growled:
				_growled = true
				AudioManager.play_sfx_3d(_voice("growl"), global_position, -5.0)
			_chase_voice_timer -= delta
			if _chase_voice_timer <= 0.0:
				_chase_voice_timer = randf_range(3.5, 6.5)
				AudioManager.play_sfx_3d(_voice("growl"), global_position, -11.0)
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
				AudioManager.play_sfx_3d("enemy_attack", global_position, -7.0)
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

	if _knockback.length() > 0.05:
		velocity.x += _knockback.x
		velocity.z += _knockback.z
		_knockback = _knockback.move_toward(Vector3.ZERO, delta * 14.0)
	if not is_on_floor():
		velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity") * delta
	else:
		velocity.y = -0.5
	move_and_slide()
	_animate(delta)


func _should_aggro(player_distance: float) -> bool:
	if player_distance > aggro_range:
		return false
	if _player != null and ProgressManager.is_safe_position(
			_player.global_position):
		return false
	if ProgressManager.is_safe_position(global_position):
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


## Eased procedural limb swing from actual ground speed.
func _animate(delta: float) -> void:
	var visuals := get_node_or_null("Visuals")
	if visuals == null:
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	_anim_time += delta * (1.5 + speed * 2.4)
	var swing := sin(_anim_time) * clampf(speed / move_speed, 0.0, 1.0) * 0.65
	var blend := 1.0 - exp(-14.0 * delta)
	var torso := visuals.get_node_or_null("TorsoPivot")
	for pair in [["LegL", swing], ["LegR", -swing]]:
		var leg := visuals.get_node_or_null(pair[0]) as Node3D
		if leg != null:
			leg.rotation.x = lerpf(leg.rotation.x, pair[1], blend)
	if torso != null:
		for pair in [["ArmL", -swing * 0.8], ["ArmR", swing * 0.8]]:
			var arm := torso.get_node_or_null(pair[0]) as Node3D
			if arm != null:
				var target: float = pair[1]
				if state == State.ATTACK and pair[0] == "ArmR":
					target = 0.6 + 1.7 * sin(
						clampf(1.0 - _attack_timer / attack_cooldown, 0.0, 1.0) * PI)
				arm.rotation.x = lerpf(arm.rotation.x, target, blend)
	visuals.position.y = absf(cos(_anim_time)) * 0.04 \
		* clampf(speed / move_speed, 0.0, 1.0)
