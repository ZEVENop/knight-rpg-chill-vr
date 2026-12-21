class_name Combat
extends Node3D
## Combat — forward sword slashes, shield block, HP and stamina.
##
## v0.3 swing rewrite (playtest: "the sword swings backward"):
## every attack is a three-phase animation — small wind-up, a fast
## FORWARD slash across the view, then an eased recover — cycling
## a 3-hit combo (diagonal right-to-left, diagonal left-to-right,
## overhead chop). The hit window opens only during the slash
## phase, synced with the whoosh. Grip styles (Settings) change
## the hold pose and swing: one-hand, two-hand (shield lowered,
## heavier chop), reverse grip (blade held point-down).
##
## Poses are keyframed in camera space: +x right, +y up, -z forward.
## get_swing_pose() is a pure function so tests can prove the blade
## travels forward/down across the screen, never backward.
##
## v0.3.4 unified melee hitbox: ONE Area3D ("MeleeHitArea")
## parented to the player CharacterBody3D (never the camera or
## sword), a box in front of the body: centre (0, 1.0, -1.4),
## size 1.8 wide x 2.2 tall x 2.8 deep, so it reaches 2.8 m
## along body -Z at chest height and nothing behind the body.
## Identical in FPP/TPP/VR — the old camera-parented box sat
## ~2 m BEHIND the knight in TPP, so TPP swings whiffed. The
## player keeps body yaw synced to the model/camera facing, so
## body -Z is always the attack direction. is_in_melee_box() is
## the pure, testable containment check; perform_melee_hit()
## runs the shared overlap query at the hit window.
##
## The FPP drawn sword lives only under a "RightHand" node inside
## SwordPivot (grip at its origin, Combat poses animate the
## pivot); _ensure_right_hand() adopts swords/hands that other
## systems rebuild directly into the pivot.

signal hp_changed(current: float, maximum: float)
signal stamina_changed(current: float, maximum: float)
signal died
signal respawned
signal swing_started(combo_index: int)
signal damaged(amount: float, blocked: bool)

@export var max_hp: float = 140.0
@export var max_stamina: float = 100.0
@export var sword_damage: float = 25.0
@export var attack_stamina_cost: float = 0.0 # basic swings are free
@export var block_stamina_cost: float = 6.0
@export var sprint_stamina_per_second: float = 6.0
@export var stamina_regen_per_second: float = 38.0
@export var swing_duration: float = 0.46
@export var block_damage_multiplier: float = 0.15

var hp: float
var stamina: float
var is_blocking: bool = false
var is_dead: bool = false
var combo_index: int = 0

var _swing_timer: float = 0.0
var _swing_total: float = 0.46
var _whoosh_played: bool = false
var _hit_this_swing: Array = []
var _regen_delay: float = 0.0
var _shield_blend: float = 0.0
var next_swing_multiplier: float = 1.0
var tonic_timer: float = 0.0
var fire_blade_timer: float = 0.0
var _shield_recoil: float = 0.0
var _view_bob: Vector3 = Vector3.ZERO
var _view_roll: float = 0.0
const CRIT_CHANCE: float = 0.15
const CRIT_MULTIPLIER: float = 1.8
## Unified melee box, body space: chest height, 2.8 m reach.
const MELEE_BOX_CENTER := Vector3(0.0, 1.0, -1.4)
const MELEE_BOX_SIZE := Vector3(1.8, 2.2, 2.8)
const MELEE_RANGE: float = 2.8
const MELEE_WIDTH: float = 1.8

var _body: CharacterBody3D
var _right_hand: Node3D
var _melee_shape: BoxShape3D

@onready var hit_area: Area3D = $SwordHitArea
@onready var sword_pivot: Node3D = $SwordPivot
@onready var shield_pivot: Node3D = $ShieldPivot


func _ready() -> void:
	hp = max_hp
	stamina = max_stamina
	_setup_melee_hit_area()
	_ensure_right_hand()
	hit_area.body_entered.connect(_on_hit_area_body_entered)
	_apply_pose(get_rest_pose(Settings.grip_style))
	Settings.settings_changed.connect(func(key: String) -> void:
		if key == "grip_style" and not is_swinging():
			_apply_pose(get_rest_pose(Settings.grip_style)))
	ProgressManager.level_changed.connect(func(_l: int, _x: int, _n: int) -> void:
		apply_progress_stats(true))
	apply_progress_stats(false)
	hp_changed.emit(hp, max_hp)
	stamina_changed.emit(stamina, max_stamina)


# ------------------------------------------------------------------
# Unified melee hitbox (body space, all cameras)
# ------------------------------------------------------------------

## Pure: melee box transform in CharacterBody3D local space.
static func melee_box_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, MELEE_BOX_CENTER)


## Pure: melee box size (width, height, depth/reach).
static func melee_box_size() -> Vector3:
	return MELEE_BOX_SIZE


## Pure: is a world-space chest point inside the melee box of a
## body with the given global transform? Behind the body
## (local z > 0), beyond 2.8 m reach, or outside the 1.8 m
## width all miss, in every camera mode.
static func is_in_melee_box(body_transform: Transform3D,
		target_chest_global: Vector3) -> bool:
	var local := body_transform.affine_inverse() * target_chest_global
	return absf(local.x) <= MELEE_BOX_SIZE.x * 0.5 \
		and absf(local.y - MELEE_BOX_CENTER.y) <= MELEE_BOX_SIZE.y * 0.5 \
		and local.z <= 0.0 and local.z >= -MELEE_RANGE


func melee_hit_area() -> Area3D:
	return hit_area


func right_hand() -> Node3D:
	return _right_hand


## Move the scene's hit area off the camera and onto the player
## body with the unified box. Runtime reparent (scene file is
## shared); after this the area follows body -Z only.
func _setup_melee_hit_area() -> void:
	var node: Node = get_parent()
	while node != null and not (node is CharacterBody3D):
		node = node.get_parent()
	_body = node as CharacterBody3D
	_melee_shape = BoxShape3D.new()
	_melee_shape.size = MELEE_BOX_SIZE
	if _body != null:
		# Fresh area on the body, added deferred: _ready runs
		# while the player scene is still setting up children,
		# so a direct reparent/add_child here fails. The scene's
		# camera-parented SwordHitArea is discarded.
		var old_area := hit_area
		hit_area = Area3D.new()
		_body.add_child.call_deferred(hit_area)
		if old_area != null:
			old_area.queue_free()
	hit_area.name = "MeleeHitArea"
	hit_area.transform = Transform3D.IDENTITY
	hit_area.collision_layer = 0
	hit_area.collision_mask = 1
	hit_area.monitorable = false
	hit_area.monitoring = false
	var shape_node := hit_area.get_node_or_null("MeleeShape") \
		as CollisionShape3D
	if shape_node == null:
		for child in hit_area.get_children():
			if child is CollisionShape3D:
				shape_node = child
				break
	if shape_node == null:
		shape_node = CollisionShape3D.new()
		hit_area.add_child(shape_node)
	shape_node.name = "MeleeShape"
	shape_node.shape = _melee_shape
	shape_node.transform = melee_box_transform()


## The drawn FPP sword (and its gauntlet hand) live only under
## RightHand inside SwordPivot. Other systems rebuild the sword
## directly into the pivot on equipment/class changes; adopt
## those strays here, replacing the previous sword/hand.
func _ensure_right_hand() -> void:
	if _right_hand == null or not is_instance_valid(_right_hand):
		_right_hand = sword_pivot.get_node_or_null("RightHand") as Node3D
	if _right_hand == null:
		_right_hand = Node3D.new()
		_right_hand.name = "RightHand"
		sword_pivot.add_child(_right_hand)
	for stray_name in ["Sword", "Hand"]:
		var stray := sword_pivot.get_node_or_null(stray_name) as Node3D
		if stray == null:
			continue
		var old := _right_hand.get_node_or_null(stray_name) as Node3D
		if old != null:
			_right_hand.remove_child(old)
			old.queue_free()
		sword_pivot.remove_child(stray)
		_right_hand.add_child(stray)


## Run the shared melee overlap once (hit-window open). Returns
## the bodies actually damaged. Shape query against the same
## box the Area3D carries, validated by is_in_melee_box() on
## each target's chest point so capsule-edge grazes behind or
## beyond reach still miss. Safe to call from tests directly.
func perform_melee_hit() -> Array:
	var hits: Array = []
	if _body == null or not is_instance_valid(_body):
		return hits
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _melee_shape
	query.transform = _body.global_transform * melee_box_transform()
	query.collision_mask = 1
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [_body.get_rid()]
	var space := _body.get_world_3d().direct_space_state
	for result in space.intersect_shape(query, 16):
		var body := result.get("collider") as Node3D
		if body != null and _hit_body(body):
			hits.append(body)
	return hits


# ------------------------------------------------------------------
# Swing poses (pure, unit-tested)
# ------------------------------------------------------------------

## Build a pose from grip origin + blade direction (blade = +Y).
## Keyframing by direction guarantees the tip travels forward
## across the view; Euler guesses were what swung backward.
static func _pose(origin: Vector3, blade_dir: Vector3) -> Transform3D:
	var y_axis := blade_dir.normalized()
	var z_axis := Vector3.RIGHT.cross(y_axis)
	if z_axis.length() < 0.05:
		z_axis = Vector3.BACK
	z_axis = z_axis.normalized()
	var x_axis := y_axis.cross(z_axis).normalized()
	return Transform3D(Basis(x_axis, y_axis, z_axis), origin)


## Rest/hold pose of the sword pivot per grip style.
static func get_rest_pose(grip: String) -> Transform3D:
	match grip:
		"two_hand":
			# Both hands centre-low, blade up-forward, ready to chop.
			return _pose(Vector3(0.18, -0.46, -0.74), Vector3(0, 0.74, -0.67))
		"reverse":
			# Blade point-down along the forearm, edge forward.
			return _pose(Vector3(0.52, -0.36, -0.74), Vector3(0.12, -0.8, -0.59))
		_:
			# One-hand: relaxed guard low-right, blade up-forward.
			# v0.3.1: pushed further out (z -0.86) so the gauntlet
			# and forearm sit in the bottom-right corner instead of
			# looming in the middle of the screen.
			return _pose(Vector3(0.52, -0.55, -0.9), Vector3(0.05, 0.86, -0.38))


## Keyframed swing pose at progress 0..1 for a combo step + grip.
## Phases: 0-0.28 wind-up, 0.28-0.62 fast forward slash,
## 0.62-1 eased recover to rest.
static func get_swing_pose(progress: float, combo: int, grip: String) -> Transform3D:
	var rest := get_rest_pose(grip)
	var windup: Transform3D
	var slash_end: Transform3D
	match combo % 3:
		0:
			# Diagonal: raise high-right, slash down across to low-left.
			windup = _pose(Vector3(0.5, -0.14, -0.66), Vector3(0.42, 0.72, -0.55))
			slash_end = _pose(Vector3(-0.34, -0.54, -0.9), Vector3(-0.34, -0.5, -0.79))
		1:
			# Backhand diagonal: low-left to high-right, still forward.
			windup = _pose(Vector3(-0.36, -0.56, -0.7), Vector3(-0.42, -0.32, -0.74))
			slash_end = _pose(Vector3(0.5, -0.18, -0.95), Vector3(0.4, 0.58, -0.74))
		_:
			# Overhead chop: high centre, straight down in front.
			windup = _pose(Vector3(0.22, -0.04, -0.62), Vector3(0.04, 0.84, -0.54))
			slash_end = _pose(Vector3(0.12, -0.6, -0.92), Vector3(0, -0.42, -0.91))
	if grip == "two_hand":
		# Centred, heavier arcs.
		windup.origin = windup.origin.lerp(Vector3(0.2, windup.origin.y, -0.66), 0.55)
		slash_end.origin = slash_end.origin.lerp(
			Vector3(0.1, slash_end.origin.y - 0.06, -0.95), 0.5)
	elif grip == "reverse":
		# Point-down grip: blade stays angled down through the slash.
		windup = _pose(windup.origin + Vector3(0, 0.16, -0.04),
			Vector3(windup.basis.y.x, -0.62, -0.72))
		slash_end = _pose(slash_end.origin + Vector3(0, 0.22, -0.04),
			Vector3(slash_end.basis.y.x, -0.78, -0.58))
	if progress < 0.28:
		var t := _ease_out(progress / 0.28)
		return rest.interpolate_with(windup, t)
	if progress < 0.62:
		var t := _ease_in_out((progress - 0.28) / 0.34)
		return windup.interpolate_with(slash_end, t)
	var t := _ease_out((progress - 0.62) / 0.38)
	return slash_end.interpolate_with(rest, t)


static func _ease_out(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)


static func _ease_in_out(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Blade tip position in camera space for a pose (grip at origin,
## blade along +y of the pivot, ~0.85 m at view-model scale).
static func blade_tip(pose: Transform3D) -> Vector3:
	return pose.origin + pose.basis.y * 0.85


## Shield transform in camera space: blend 0 = rest (low-left,
## edge-on, only part of the board in frame), 1 = block (raised
## toward centre). v0.3.1: smaller/further/angled so it reads as
## a heater shield in the corner, not a round ball.
static func get_shield_pose(blend: float, grip: String) -> Transform3D:
	var t := _ease_in_out(clampf(blend, 0.0, 1.0))
	var rest_pos := Vector3(-0.58, -0.62, -1.0)
	if grip == "two_hand":
		rest_pos = Vector3(-0.6, -0.68, -0.86)
	var pos := rest_pos.lerp(Vector3(-0.36, -0.34, -0.85), t)
	var rot := Vector3(0.18, -0.55, -0.06).lerp(Vector3(-0.02, -0.1, -0.02), t)
	return Transform3D(Basis.from_euler(rot), pos)


## View-model bob synced to the locomotion gait (set by player).
func set_view_bob(offset: Vector3, roll: float) -> void:
	_view_bob = offset
	_view_roll = roll


func _apply_pose(pose: Transform3D) -> void:
	# Bob is damped while swinging so the slash stays clean.
	var bob_scale := 0.25 if is_swinging() else 1.0
	sword_pivot.transform = Transform3D(
		Basis(Vector3(0, 0, 1), _view_roll * bob_scale) * pose.basis,
		pose.origin + _view_bob * bob_scale)


# ------------------------------------------------------------------
# Combat flow
# ------------------------------------------------------------------

## Level scaling: +12 max HP / +6 stamina per level.
func apply_progress_stats(heal_difference: bool) -> void:
	var new_max_hp := 140.0 + float(ProgressManager.level - 1) * 14.0
	var new_max_stamina := 100.0 + float(ProgressManager.level - 1) * 6.0
	if heal_difference and new_max_hp > max_hp:
		hp += new_max_hp - max_hp
	max_hp = new_max_hp
	max_stamina = new_max_stamina
	hp = clampf(hp, 0.0, max_hp)
	stamina = clampf(stamina, 0.0, max_stamina)
	hp_changed.emit(hp, max_hp)
	stamina_changed.emit(stamina, max_stamina)


func damage_multiplier() -> float:
	var multiplier := 1.0
	if tonic_timer > 0.0:
		multiplier *= 1.4
	if fire_blade_timer > 0.0:
		multiplier *= 1.6
	return multiplier


func _process(delta: float) -> void:
	_ensure_right_hand()
	tonic_timer = maxf(0.0, tonic_timer - delta)
	fire_blade_timer = maxf(0.0, fire_blade_timer - delta)
	if _swing_timer > 0.0:
		_swing_timer -= delta
		var progress := swing_progress()
		_apply_pose(get_swing_pose(progress, combo_index, Settings.grip_style))
		# Whoosh + hit window only during the forward slash phase.
		if progress >= 0.3 and not _whoosh_played:
			_whoosh_played = true
			AudioManager.play_sfx("swing_%d" % (combo_index % 3 + 1), -5.0)
			_spawn_slash_arc()
			hit_area.monitoring = true
			perform_melee_hit()
		if progress > 0.68 and hit_area.monitoring:
			hit_area.monitoring = false
		if _swing_timer <= 0.0:
			hit_area.monitoring = false
			_apply_pose(get_rest_pose(Settings.grip_style))
			combo_index = (combo_index + 1) % 3
			next_swing_multiplier = 1.0
	if not is_swinging():
		_apply_pose(get_rest_pose(Settings.grip_style))
	# Shield eases between rest (low-left, clear of the joystick)
	# and block (raised centre). Two-hand grip lowers it further.
	var target_blend := 1.0 if is_blocking else 0.0
	_shield_blend = move_toward(_shield_blend, target_blend, delta * 7.0)
	_shield_recoil = maxf(0.0, _shield_recoil - delta * 6.0)
	var shield_pose := get_shield_pose(_shield_blend, Settings.grip_style)
	shield_pivot.transform = Transform3D(
		Basis(Vector3(0, 0, 1), _view_roll * 0.7) * shield_pose.basis,
		shield_pose.origin + _view_bob * 0.7
		+ Vector3(0, _shield_recoil * 0.05, _shield_recoil * 0.09))
	_regen_delay = maxf(0.0, _regen_delay - delta)
	if _regen_delay <= 0.0 and stamina < max_stamina and not is_dead:
		_set_stamina(stamina + stamina_regen_per_second * delta)


## Bright slash trail synced to the forward slash phase. FPP/VR:
## camera-space arc in front of the view; TPP: body-space arc so
## it wraps the knight, not the orbit camera.
func _spawn_slash_arc() -> void:
	var color := Color(1.0, 0.55, 0.18) if fire_blade_timer > 0.0 \
		else Color(0.75, 0.88, 1.0)
	if _body != null and _body.has_method("get_camera_mode_name") \
			and String(_body.get_camera_mode_name()) == "tpp":
		CombatVFX.slash_arc(_body, combo_index, color, 1.5,
			Vector3(0, 1.15, -0.55))
	else:
		CombatVFX.slash_arc(self, combo_index, color, 0.8,
			Vector3(0, -0.05, -1.05))


func try_attack() -> bool:
	if is_dead or _swing_timer > 0.0 or is_blocking:
		return false
	if GameState.controls_locked:
		return false
	# Basic attacks never lock the player out of combat.
	if attack_stamina_cost > 0.0:
		_set_stamina(stamina - attack_stamina_cost)
	_swing_total = swing_duration * (1.18 if Settings.grip_style == "two_hand"
		else 0.92 if Settings.grip_style == "reverse" else 1.0)
	_swing_timer = _swing_total
	_whoosh_played = false
	_hit_this_swing.clear()
	swing_started.emit(combo_index)
	return true


func is_swinging() -> bool:
	return _swing_timer > 0.0


func swing_progress() -> float:
	if _swing_timer <= 0.0:
		return 0.0
	return 1.0 - clampf(_swing_timer / _swing_total, 0.0, 1.0)


func set_blocking(value: bool) -> void:
	is_blocking = value and not is_dead and not GameState.controls_locked


func drain_sprint_stamina(delta: float) -> bool:
	if stamina <= 0.0:
		return false
	_set_stamina(stamina - sprint_stamina_per_second * delta)
	_regen_delay = 0.35
	return stamina > 0.0


func take_damage(amount: float) -> void:
	if is_dead:
		return
	var final_amount := amount * (1.0 - ProgressManager.armor_defense())
	if is_blocking:
		final_amount = amount * block_damage_multiplier
		_spend_stamina(block_stamina_cost)
		AudioManager.play_sfx("block_clang", -3.0)
		_shield_recoil = 1.0
		CombatVFX.burst(shield_pivot, Vector3(0, 0, -0.25),
			Color(1.0, 0.85, 0.4), 18, 2.4)
	else:
		AudioManager.play_sfx("player_hurt", -4.0)
	damaged.emit(final_amount, is_blocking)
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
	ProgressManager.level_changed.connect(func(_l: int, _x: int, _n: int) -> void:
		apply_progress_stats(true))
	apply_progress_stats(false)
	hp_changed.emit(hp, max_hp)
	stamina_changed.emit(stamina, max_stamina)
	respawned.emit()


func _spend_stamina(amount: float) -> bool:
	if stamina < amount:
		return false
	_set_stamina(stamina - amount)
	_regen_delay = 0.35
	return true


func _set_stamina(value: float) -> void:
	stamina = clampf(value, 0.0, max_stamina)
	stamina_changed.emit(stamina, max_stamina)


func _on_hit_area_body_entered(body: Node3D) -> void:
	_hit_body(body)


func _hit_body(body: Node3D) -> bool:
	if body in _hit_this_swing:
		return false
	if body.has_method("take_damage") and not body.is_in_group("player"):
		# Unified box gate: chest point must be in front of the
		# body within reach/width — identical FPP/TPP/VR.
		if _body != null and not is_in_melee_box(_body.global_transform,
				body.global_position + Vector3(0, 1.0, 0)):
			return false
		_hit_this_swing.append(body)
		# Armoured targets clang; flesh thuds.
		if body.is_in_group("boss"):
			AudioManager.play_sfx("hit_armor", -2.0)
		else:
			AudioManager.play_sfx("hit_flesh", -3.0)
		var damage := ProgressManager.weapon_damage() \
			* damage_multiplier() * next_swing_multiplier
		if Settings.grip_style == "two_hand":
			damage *= 1.35
		elif Settings.grip_style == "reverse":
			damage *= 0.9
		var crit := randf() < CRIT_CHANCE
		if crit:
			damage *= CRIT_MULTIPLIER
			AudioManager.play_sfx("crit_hit", -4.0)
		body.take_damage(damage, 0.0, crit)
		# Juice: spark/ember impact on every connect (enemy/boss
		# take_damage adds its own coloured burst), tiny shake,
		# and a 0.04 s hit-stop on heavy connects only (crit,
		# boss, two-hand chop, empowered swing) so normal combo
		# flow never stutters.
		var spark_color := Color(1.0, 0.62, 0.2) \
			if fire_blade_timer > 0.0 or crit else Color(1.0, 0.9, 0.65)
		CombatVFX.burst(body, Vector3(0, 1.25, 0), spark_color,
			16 if crit else 8, 3.0 if crit else 2.2)
		var heavy := crit or body.is_in_group("boss") \
			or Settings.grip_style == "two_hand" \
			or next_swing_multiplier > 1.2
		CombatVFX.shake(self, 0.02 if heavy else 0.007,
			0.22 if heavy else 0.12)
		if heavy:
			CombatVFX.hit_stop(self, 0.04)
		return true
	return false
