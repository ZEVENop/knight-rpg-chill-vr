class_name Companion
extends CharacterBody3D
## Companion — one recruitable NPC crew member (archer elf, dwarf
## fighter, mage, healer). PartyManager owns recruitment, slots,
## formation assignment, saving and commands; this node owns the
## body: follow movement, throttled combat AI, HP/downed/revive,
## campfire sitting and tavern idle.
##
## Performance: AI decisions tick at ~6 Hz (staggered per member),
## target scans at 4 Hz over the "enemies" group only, locomotion
## animation is culled beyond 45 m from the player, and at most
## 3 companions are ever recruited (PartyManager cap).
##
## Chill Mode contract: companions never start a fight. They only
## engage enemies that are provoked, or while the manager's
## combat-alert window is open (player attacked / was attacked).
## In safe zones they hold fire entirely unless provoked.

signal hp_changed(companion: Companion)
signal downed(companion: Companion)
signal revived(companion: Companion)
signal recruited_changed(companion: Companion)

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")
const ANIM_CULL_DISTANCE: float = 45.0
const AI_TICK: float = 0.16
const SCAN_TICK: float = 0.25

var companion_id: String = ""
var display_name: String = "Companion"
var role: String = "fighter" # tank | archer | mage | fighter
var class_id: String = "knight" # visual rig: elf/dwarf/mage/healer
var portrait: String = "⚔"
var portrait_color: Color = Color(0.4, 0.5, 0.8)
var max_hp: float = 110.0
var hp: float = 110.0
var damage: float = 16.0
var attack_range: float = 2.0
var attack_cooldown_time: float = 1.4
var move_speed: float = 4.0
var recruit_cost: int = 0
var required_level: int = 2
var recruit_task: String = "" # human-readable requirement
var task_item: String = ""
var task_item_count: int = 0
var home_position: Vector3 = Vector3.ZERO
var home_yaw: float = 0.0
var lines_intro: Array = []
var lines_join: Array = []
var lines_banter: Array = []

var recruited: bool = false
var command: String = "follow" # follow | attack | hold
var hold_position: Vector3 = Vector3.ZERO
var formation_slot: int = -1
var is_downed: bool = false
var sitting: bool = false

var _manager: Node # PartyManager
var _loco: Variant
var _model: Node3D
var _label: Label3D
var _hp_bar: Node3D
var _target: Node3D
var _attack_cooldown: float = 0.0
var _ai_timer: float = 0.0
var _scan_timer: float = 0.0
var _label_timer: float = 0.0
var _downed_timer: float = 0.0
var _sit_blend: float = 0.0
var _idle_time: float = 0.0
var _swing_timer: float = 0.0
var _wander_target: Vector3 = Vector3.ZERO
var _wander_wait: float = 0.0
var _rng := RandomNumberGenerator.new()


## Build body + visuals from a PartyManager data dictionary.
func setup(data: Dictionary, manager: Node) -> void:
	_manager = manager
	companion_id = String(data["id"])
	display_name = String(data["name"])
	role = String(data["role"])
	class_id = String(data["class_id"])
	portrait = String(data.get("portrait", "⚔"))
	portrait_color = data.get("color", Color(0.4, 0.5, 0.8))
	max_hp = float(data.get("max_hp", 110.0))
	hp = max_hp
	damage = float(data.get("damage", 16.0))
	attack_range = float(data.get("attack_range", 2.0))
	attack_cooldown_time = float(data.get("attack_cooldown", 1.4))
	move_speed = float(data.get("move_speed", 4.0))
	recruit_cost = int(data.get("cost", 0))
	required_level = int(data.get("required_level", 2))
	recruit_task = String(data.get("task", ""))
	task_item = String(data.get("task_item", ""))
	task_item_count = int(data.get("task_item_count", 0))
	home_position = data["pos"]
	home_yaw = float(data.get("yaw", 0.0))
	lines_intro = data.get("lines_intro", [])
	lines_join = data.get("lines_join", [])
	lines_banter = data.get("lines_banter", [])
	name = "Companion_" + companion_id
	position = home_position
	rotation.y = home_yaw
	_rng.seed = hash(companion_id)
	_ai_timer = _rng.randf_range(0.0, AI_TICK)
	_scan_timer = _rng.randf_range(0.0, SCAN_TICK)
	_wander_target = home_position

	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.75
	shape.shape = capsule
	shape.position = Vector3(0, 0.875, 0)
	add_child(shape)

	# v0.3.5: each crew member has a unique outfit, distinct
	# from the player knight and from each other.
	match companion_id:
		"alden": # GLB knight (v0.4.4)
			_model = ClassVisuals.build_class_model("knight", self, {
				"weapon_tier": 1, "armor_tier": 2})
		"alden_procedural_unused":
			_model = CharacterVisuals.build_knight(self, {
				"cape": true, "weapon_tier": 1, "armor_tier": 2,
				"plume": Color(0.75, 0.72, 0.62),
				"plume_style": "feather",
				"tabard_color": Color(0.2, 0.3, 0.55),
				"cape_color": Color(0.16, 0.24, 0.46),
				"shield_chief": Color(0.2, 0.3, 0.55),
				"shield_emblem": Color(0.78, 0.66, 0.34),
				"trim_color": Color(0.78, 0.66, 0.34),
				"armor_tint": Color(0.72, 0.74, 0.78)})
		"sylvaris": # teal-cloaked elf, silver hair
			_model = ClassVisuals.build_class_model(class_id, self, {
				"weapon_tier": 1, "armor_tier": 1,
				"tunic_color": Color(0.16, 0.42, 0.4),
				"cloak_color": Color(0.12, 0.32, 0.34),
				"hair_color": Color(0.82, 0.84, 0.86)})
		"elowen": # violet-and-teal mage, dark hair
			_model = ClassVisuals.build_class_model(class_id, self, {
				"weapon_tier": 1, "armor_tier": 1,
				"robe_color": Color(0.36, 0.22, 0.5),
				"trim_color": Color(0.3, 0.65, 0.62),
				"hair_color": Color(0.2, 0.14, 0.24)})
		"borin": # rust-red dwarf, fiery beard
			_model = ClassVisuals.build_class_model(class_id, self, {
				"weapon_tier": 1, "armor_tier": 1,
				"tunic_color": Color(0.5, 0.24, 0.16),
				"beard_color": Color(0.72, 0.34, 0.14)})
		_:
			if class_id == "knight":
				_model = CharacterVisuals.build_knight(self, {
					"cape": true, "weapon_tier": 1, "armor_tier": 2,
					"plume": Color(0.36, 0.13, 0.14)})
			elif class_id == "healer":
				_model = ClassVisuals.build_class_model("mage", self, {
					"weapon_tier": 1, "armor_tier": 1,
					"hero_variant": "mage_apprentice"})
			else:
				_model = ClassVisuals.build_class_model(class_id, self, {
					"weapon_tier": 1, "armor_tier": 1})
	_loco = LocomotionScript.new()
	_loco.setup(_model, {"amplitude_scale": 0.95})

	_label = Label3D.new()
	_label.name = "NameLabel"
	_label.text = display_name
	_label.position = Vector3(0, 2.08, 0)
	add_child(_label)
	# v0.3.6: companion plates use the shared small Nameplate
	# style/update (was raw 40pt/0.0034, HUD-sized up close).
	Nameplate.style(_label)

	_hp_bar = HealthBar3D.new()
	_hp_bar.position = Vector3(0, 1.94, 0)
	_hp_bar.scale = Vector3(0.8, 0.9, 1)
	add_child(_hp_bar)
	_hp_bar.set_fraction(1.0)
	_hp_bar.set_visible_bar(false)
	add_to_group("companions")
	add_to_group("companion_" + companion_id)


# ------------------------------------------------------------------
# Interaction (Interactor raycast contract)
# ------------------------------------------------------------------

func get_interact_prompt() -> String:
	if is_downed:
		return display_name + " is down — help them up"
	if not recruited:
		return "Talk to " + display_name + " (" + _role_title() + ")"
	var next_command: String = {"follow": "Attack",
		"attack": "Hold position", "hold": "Follow me"}.get(
			command, "Follow me")
	return display_name + " [" + command.capitalize() + "]: " \
		+ next_command


func interact(player: Node3D) -> void:
	if player != null:
		var direction := player.global_position - global_position
		if direction.length() > 0.1:
			rotation.y = atan2(-direction.x, -direction.z)
	if is_downed:
		revive(0.35)
		return
	if _manager != null and _manager.has_method("on_companion_interact"):
		_manager.on_companion_interact(self)


func _role_title() -> String:
	match role:
		"tank": return "Knight Tank"
		"archer": return "Elf Archer"
		"fighter": return "Dwarf Warrior"
		"mage": return "Mage (bolts + healing)"
		"healer": return "Healer"
	return role.capitalize()


# ------------------------------------------------------------------
# HP / downed / revive (same take_damage contract as enemies)
# ------------------------------------------------------------------

func take_damage(amount: float, _stun_seconds: float = 0.0,
		_crit: bool = false) -> void:
	if is_downed or amount <= 0.0:
		return
	hp = clampf(hp - amount, 0.0, max_hp)
	_refresh_hp_bar()
	hp_changed.emit(self)
	if hp <= 0.0:
		is_downed = true
		_downed_timer = 45.0
		_target = null
		velocity = Vector3.ZERO
		AudioManager.play_sfx_3d("player_hurt", global_position, -6.0)
		downed.emit(self)
		if _manager != null and _manager.has_method("on_companion_downed"):
			_manager.on_companion_downed(self)


func heal(amount: float) -> void:
	if is_downed:
		return
	hp = clampf(hp + amount, 0.0, max_hp)
	_refresh_hp_bar()
	hp_changed.emit(self)


func revive(fraction: float = 0.4) -> void:
	if not is_downed and hp > 0.0:
		hp = maxf(hp, max_hp * fraction)
	else:
		hp = max_hp * clampf(fraction, 0.05, 1.0)
	is_downed = false
	_downed_timer = 0.0
	_refresh_hp_bar()
	hp_changed.emit(self)
	revived.emit(self)


func set_hp(value: float) -> void:
	hp = clampf(value, 0.0, max_hp)
	is_downed = hp <= 0.0 and recruited
	_refresh_hp_bar()
	hp_changed.emit(self)


func _refresh_hp_bar() -> void:
	if _hp_bar != null:
		_hp_bar.set_fraction(hp / max_hp if max_hp > 0.0 else 0.0)
		_hp_bar.set_visible_bar(recruited and hp < max_hp)


## Follow: trail the player, assist in fights. Attack: hunt the
## nearest enemy aggressively. Hold: stay put, defend in place.
func set_command(value: String) -> void:
	command = value if value in ["follow", "attack", "hold"] else "follow"
	if command == "hold":
		hold_position = global_position
		_target = null


func cycle_command() -> String:
	var order := ["follow", "attack", "hold"]
	set_command(order[(order.find(command) + 1) % order.size()])
	return command


func set_recruited(value: bool) -> void:
	recruited = value
	_refresh_hp_bar()
	recruited_changed.emit(self)


# ------------------------------------------------------------------
# Movement + AI (throttled decisions, smooth steering)
# ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_swing_timer = maxf(0.0, _swing_timer - delta)
	_idle_time += delta
	var player := get_tree().get_first_node_in_group("player") as Node3D

	if is_downed:
		_downed_timer -= delta
		if _downed_timer <= 0.0:
			revive(0.3) # crawls back up on their own after 45 s
		_apply_gravity(delta)
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		_animate(delta, player)
		return

	_ai_timer -= delta
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = SCAN_TICK
		_scan_for_target(player)
	if _ai_timer <= 0.0:
		_ai_timer = AI_TICK
		_think(player)

	var desired := Vector3.ZERO
	var speed := 0.0
	if sitting:
		velocity.x = 0.0
		velocity.z = 0.0
	elif _target != null and is_instance_valid(_target) \
			and not (command == "hold"
				and global_position.distance_to(hold_position) > 3.5):
		var to_target := _target.global_position - global_position
		to_target.y = 0.0
		var dist := to_target.length()
		var want_range := attack_range * (0.55 if role == "fighter" else 0.8)
		if dist > want_range:
			desired = to_target.normalized()
			speed = move_speed * 1.25
		elif role != "fighter" and dist < attack_range * 0.35:
			desired = -to_target.normalized() # ranged keeps distance
			speed = move_speed * 0.8
		_face_toward(_target.global_position, delta, 10.0)
		if _attack_cooldown <= 0.0 and dist <= attack_range:
			attack_target(_target)
	elif recruited and command in ["follow", "attack"] and player != null:
		if global_position.distance_to(player.global_position) < 1.9:
			# Separation wins over formation: back out of the
			# player's face/camera instead of crowding it.
			desired = (global_position - player.global_position)
			desired.y = 0.0
			if desired.length() < 0.05:
				desired = Basis(Vector3.UP, player.rotation.y) * Vector3(-1, 0, 1)
			desired = desired.normalized()
			speed = move_speed * 1.3
			_face_toward(global_position + desired, delta, 8.0)
		if desired == Vector3.ZERO:
			var slot_pos := _formation_position(player)
			var to_slot := slot_pos - global_position
			to_slot.y = 0.0
			var dist := to_slot.length()
			if dist > 0.7:
				desired = to_slot.normalized()
				# Match the player's pace, sprint to catch up.
				speed = move_speed if dist < 5.0 else move_speed * 1.9
				_face_toward(global_position + desired, delta, 8.0)
			elif player != null:
				_face_toward(player.global_position
					+ Basis(Vector3.UP, player.rotation.y) * Vector3(0, 0, -6),
					delta, 3.0)
	elif not recruited:
		desired = _idle_wander(delta)
		speed = 1.1
		if desired != Vector3.ZERO:
			_face_toward(global_position + desired, delta, 4.0)
	# Hold / tavern idle: stand (or sit, set by manager).

	velocity.x = move_toward(velocity.x, desired.x * speed, 14.0 * delta)
	velocity.z = move_toward(velocity.z, desired.z * speed, 14.0 * delta)
	_apply_gravity(delta)
	move_and_slide()
	_animate(delta, player)
	# v0.3.6: companion must not fill/block the camera when
	# formation crosses the TPP camera or crowds the player.
	var cam := get_viewport().get_camera_3d()
	if cam != null and _model != null:
		_model.visible = cam.global_position.distance_to(
			global_position + Vector3(0, 1.2, 0)) > 2.2
	_label_timer -= delta
	if _label_timer <= 0.0:
		_label_timer = 0.5
		if _label != null and player != null:
			Nameplate.update(_label, player.global_position)



func _apply_gravity(delta: float) -> void:
	velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta


func _face_toward(point: Vector3, delta: float, rate: float) -> void:
	var direction := point - global_position
	direction.y = 0.0
	if direction.length() < 0.05:
		return
	rotation.y = lerp_angle(rotation.y,
		atan2(-direction.x, -direction.z), minf(1.0, delta * rate))


func _formation_position(player: Node3D) -> Vector3:
	var offsets := [Vector3(-2.6, 0, 3.4), Vector3(2.6, 0, 3.4),
		Vector3(-3.6, 0, 1.0)] # never centre-behind (TPP camera)
	var offset: Vector3 = offsets[clampi(formation_slot, 0, 2)]
	return player.global_position \
		+ Basis(Vector3.UP, player.rotation.y) * offset


## Unrecruited life: small wander around home (tavern dwarf stays
## put — home is indoors and the wander radius is tiny there).
func _idle_wander(delta: float) -> Vector3:
	if sitting:
		return Vector3.ZERO
	_wander_wait -= delta
	var to_target := _wander_target - global_position
	to_target.y = 0.0
	if to_target.length() < 0.5 or _wander_wait < -6.0:
		_wander_wait = _rng.randf_range(2.5, 6.0)
		var radius := 1.2 if home_position.y < -10.0 else 3.0
		_wander_target = home_position + Vector3(
			_rng.randf_range(-radius, radius), 0,
			_rng.randf_range(-radius, radius))
		return Vector3.ZERO
	if _wander_wait > 0.0:
		return Vector3.ZERO
	return to_target.normalized()


# ------------------------------------------------------------------
# Combat decisions
# ------------------------------------------------------------------

func _think(player: Node3D) -> void:
	if role in ["healer", "mage"] and recruited and _attack_cooldown <= 0.0:
		if try_heal_ally(player):
			_attack_cooldown = attack_cooldown_time


func _scan_for_target(player: Node3D) -> void:
	if not recruited or is_downed or sitting or player == null:
		_target = null
		return
	if role == "healer":
		_target = null # healer mends, never shoots
		return
	var alert: bool = _manager != null \
		and float(_manager.get("combat_alert_timer")) > 0.0
	var in_safe := ProgressManager.is_safe_position(global_position)
	var best: Node3D = null
	# Attack command hunts wide; Hold only defends its ground.
	var best_dist := 24.0 if command == "attack" else \
		10.0 if command == "hold" else 19.0
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy) or not enemy is Node3D:
			continue
		var node := enemy as Node3D
		if float(enemy.get("hp")) <= 0.0:
			continue
		var provoked: bool = bool(enemy.get("provoked"))
		# Chill + safe zones: only fight back — unless the player
		# explicitly ordered Attack (never in a safe village).
		if in_safe and not provoked:
			continue
		if GameState.is_chill() and command != "attack" \
				and not provoked and not alert:
			continue
		var dist := global_position.distance_to(node.global_position)
		var player_dist := player.global_position.distance_to(
			node.global_position)
		if dist < best_dist and player_dist < \
				(34.0 if command == "attack" else 26.0):
			best = node
			best_dist = dist
	_target = best


## One attack on a target. Public so tests can drive it directly.
## Returns true if an attack actually launched.
func attack_target(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target) or is_downed:
		return false
	_attack_cooldown = attack_cooldown_time
	_swing_timer = 0.42
	var world := get_parent()
	var muzzle := global_position + Vector3(0, 1.45, 0) \
		+ Basis(Vector3.UP, rotation.y) * Vector3(0.25, 0, -0.4)
	var aim := target.global_position + Vector3(0, 1.1, 0)
	var direction := (aim - muzzle).normalized()
	match role:
		"archer":
			ClassProjectile.launch(world, "arrow", muzzle, direction,
				27.0, damage)
			AudioManager.play_sfx_3d("bow_shoot", global_position, -9.0)
		"mage":
			ClassProjectile.launch(world, "fireball", muzzle, direction,
				19.0, damage)
			AudioManager.play_sfx_3d("fireball_cast", global_position, -9.0)
		"healer":
			return try_heal_ally(
				get_tree().get_first_node_in_group("player") as Node3D)
		_: # dwarf fighter: heavy melee chop
			AudioManager.play_sfx_3d("swing_3", global_position, -8.0)
			if global_position.distance_to(target.global_position) \
					<= attack_range + 0.6 and target.has_method("take_damage"):
				target.take_damage(damage,
					0.6 if role == "tank" else 0.25, false)
				AudioManager.play_sfx_3d("hit_flesh",
					target.global_position, -7.0)
				CombatVFX.burst(target, Vector3(0, 1.2, 0),
					Color(1.0, 0.8, 0.45), 12, 2.0)
	return true


## Healer: mend the player first, then the most hurt companion,
## revive a downed ally in reach. Returns true if she healed.
func try_heal_ally(player: Node3D) -> bool:
	if is_downed:
		return false
	if player != null:
		var combat: Node = player.get_node_or_null(
			"XROrigin3D/XRCamera3D/Combat")
		if combat != null and float(combat.get("hp")) \
				< float(combat.get("max_hp")) * 0.7 \
				and global_position.distance_to(player.global_position) < 18.0:
			combat.heal(20.0)
			_heal_fx(player.global_position)
			return true
	var worst: Companion = null
	var worst_fraction := 0.75
	for node in get_tree().get_nodes_in_group("companions"):
		var ally := node as Companion
		if ally == null or ally == self or not ally.recruited:
			continue
		if ally.is_downed:
			if global_position.distance_to(ally.global_position) < 4.0:
				ally.revive(0.4)
				_heal_fx(ally.global_position)
				return true
			continue
		var fraction := ally.hp / ally.max_hp
		if fraction < worst_fraction:
			worst = ally
			worst_fraction = fraction
	if worst != null:
		worst.heal(24.0)
		_heal_fx(worst.global_position)
		return true
	return false


func _heal_fx(at: Vector3) -> void:
	_swing_timer = 0.42
	AudioManager.play_sfx_3d("class_heal", at, -8.0)
	var holder := Node3D.new()
	holder.position = at
	get_parent().add_child(holder)
	CombatVFX.burst(holder, Vector3(0, 1.2, 0),
		Color(0.45, 1.0, 0.6), 18, 1.6)
	holder.queue_free()


# ------------------------------------------------------------------
# Sitting (campfire / tavern) + animation
# ------------------------------------------------------------------

func set_sitting(value: bool, seat_position: Vector3 = Vector3.ZERO,
		seat_yaw: float = 0.0) -> void:
	sitting = value
	if value:
		global_position = seat_position
		rotation.y = seat_yaw
		velocity = Vector3.ZERO
		_target = null


func _animate(delta: float, player: Node3D) -> void:
	if _model == null or not is_instance_valid(_model):
		return
	# Cull far animation entirely (perf): frozen statue beyond 45 m
	# is invisible in practice; movement still integrates.
	if player != null and global_position.distance_to(
			player.global_position) > ANIM_CULL_DISTANCE:
		return
	_sit_blend = move_toward(_sit_blend, 1.0 if sitting else 0.0,
		delta * 3.0)
	if is_downed:
		# Slumped on the ground until revived.
		_model.rotation.x = lerpf(_model.rotation.x, deg_to_rad(-82.0),
			minf(1.0, delta * 5.0))
		_model.position.y = lerpf(_model.position.y, 0.25, delta * 5.0)
		return
	_model.rotation.x = lerpf(_model.rotation.x, 0.0, delta * 6.0)
	if _sit_blend > 0.01:
		_apply_sit_pose(delta)
		return
	_model.position.y = lerpf(_model.position.y, 0.0, delta * 6.0)
	if _loco == null:
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	var overrides := {}
	if not recruited and speed < 0.15:
		# Waiting crew chat/gesture instead of standing frozen.
		var talk := sin(_idle_time * 2.1 + float(hash(companion_id) % 7)) \
			* maxf(0.0, sin(_idle_time * 0.37))
		overrides["arm_r"] = Vector3(0.55 + talk * 0.35, 0.12, 0.85 + talk * 0.3)
		overrides["arm_r_weight"] = 0.85
		overrides["arm_l"] = Vector3(0.4 - talk * 0.2, -0.12, 0.7)
		overrides["arm_l_weight"] = 0.75
	if _swing_timer > 0.0:
		var t := 1.0 - _swing_timer / 0.42
		var raise := sin(t * PI)
		overrides["arm_r"] = Vector3(lerpf(0.3, 2.1, raise), 0.0,
			lerpf(0.3, 0.9, raise))
		overrides["arm_r_weight"] = raise
	_loco.update(delta, speed, is_on_floor(), velocity.y, overrides)


## Seated pose over the locomotion rig (same approach as the
## player's campfire sit): thighs forward, shins down, hands to
## knees, gentle breathing. Tavern sitters raise a mug arm now
## and then via the idle timer.
func _apply_sit_pose(delta: float) -> void:
	var b := _sit_blend
	_model.position.y = lerpf(_model.position.y, -0.42, b)
	var breathe := sin(_idle_time * 1.6) * 0.03
	for leg_name in ["LegL", "LegR"]:
		var leg := _model.find_child(leg_name, true, false) as Node3D
		if leg != null:
			leg.rotation.x = lerpf(leg.rotation.x, -1.35, b)
		var shin := leg.get_node_or_null("ShinPivot") as Node3D \
			if leg != null else null
		if shin != null:
			shin.rotation.x = lerpf(shin.rotation.x, 1.3, b)
	var sip := 0.0
	if home_position.y < -10.0 or command == "hold":
		# Occasional drink raise while waiting in the tavern.
		sip = maxf(0.0, sin(_idle_time * 0.45)) ** 8
	for arm_name in ["ArmL", "ArmR"]:
		var arm := _model.find_child(arm_name, true, false) as Node3D
		if arm == null:
			continue
		var target_x := -0.55 + breathe
		if arm_name == "ArmR":
			target_x = lerpf(target_x, -2.0, sip)
		arm.rotation.x = lerpf(arm.rotation.x, target_x, b)
		var fore := arm.get_node_or_null("ForearmPivot") as Node3D
		if fore != null:
			fore.rotation.x = lerpf(fore.rotation.x,
				lerpf(-0.5, -1.9, sip) if arm_name == "ArmR" else -0.5, b)
