class_name NPC
extends CharacterBody3D
## NPC — dialogue/quest/shop actor with a living daily routine.
##
## Fix pass (frozen mannequins): EVERY npc moves and idles alive.
##  * Guards/soldiers patrol real routes (plaza corners, gate road,
##    palisade) and scan with head turns at each post.
##  * Shopkeepers work at their stall, then walk errands to the
##    well / market / inn door and return.
##  * Villagers/farmers/fishers loop houses -> well -> market ->
##    tavern door, pause to talk in pairs (face + gesture), and
##    slip inside doors for a while (hidden, collision off).
##  * Night: villagers go home and indoors; innkeepers stay at
##    their post; guards keep patrolling.
##  * Idle is never frozen: breathing, head look-arounds and
##    weapon sway come from Locomotion; work/talk/wave arm
##    gestures are layered here as overrides.
## Cheap: waypoint steering only, neighbour/night/player checks
## staggered at ~0.5-2 Hz, animation LOD beyond 45 m, no
## per-frame allocations (routes built once, on first frame so
## builder-set patrol_points/shop_type are already in place).

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")
const NameplateScript := preload("res://scripts/world/nameplate.gd")

enum Pause { NONE, TALK, WORK, DOOR, POST }

@export var npc_name: String = "Villager"
@export var lines: Array[String] = ["A fine day in the kingdom, knight."]
@export var quest_to_start: String = ""
@export var quest_to_complete: String = ""
@export var face_player: bool = true
@export var shop_type: String = ""
@export var patrol_points: PackedVector3Array = []
@export var patrol_speed: float = 1.35
@export var routine_enabled: bool = true

var _talked: bool = false
var _home: Vector3
var _home_yaw: float = 0.0
var _role: String = "villager" # guard|keeper|villager|stationary
var _route: Array = [] # Array[Vector3]
var _route_pause: Array = [] # Array[int] Pause per waypoint
var _route_index: int = 0
var _wait: float = 0.0
var _wait_kind: int = Pause.NONE
var _hidden_inside: bool = false
var _talk_pause: float = 0.0
var _night: bool = false
var _rng := RandomNumberGenerator.new()
var _label_timer: float = randf() * 0.25
var _slow_timer: float = randf() * 0.5
var _player_dist: float = 0.0
var _anim_accum: float = 0.0
var _anim_frame: int = 0
var _gesture_time: float = randf() * TAU
var _face_target: Vector3 = Vector3.INF
var _stuck_timer: float = 0.0
var _last_pos: Vector3
var _separation: Vector3 = Vector3.ZERO
var _routine_ready: bool = false
var _loco
var _loco_visuals: Node


func get_interact_prompt() -> String:
	return ("Shop: " if shop_type != "" else "Talk to ") + npc_name


func interact(player: Node3D) -> void:
	# Stay put and face the player while talking/shopping.
	_talk_pause = 25.0
	if _hidden_inside:
		_set_inside(false)
	if face_player and player != null:
		_face_target = player.global_position
		var direction := player.global_position - global_position
		if direction.length() > 0.1:
			rotation.y = atan2(-direction.x, -direction.z)
	if DialogueManager.is_active:
		return
	DialogueManager.dialogue_ended.connect(_on_dialogue_ended, CONNECT_ONE_SHOT)
	DialogueManager.start_dialogue(npc_name, lines)


func _on_dialogue_ended() -> void:
	if quest_to_complete != "" and QuestManager.is_active(quest_to_complete):
		QuestManager.complete_quest(quest_to_complete)
	elif quest_to_start != "" and not _talked:
		QuestManager.start_quest(quest_to_start)
	_talked = true
	QuestManager.npc_talked(npc_name)
	if shop_type != "":
		var shop := get_tree().get_first_node_in_group("shop_menu")
		if shop != null and shop.has_method("open"):
			shop.open(shop_type, npc_name)


func _ready() -> void:
	add_to_group("npcs")
	CombatVFX.contact_shadow(self, 0.5, 0.5)
	_home = global_position
	_last_pos = global_position
	_home_yaw = rotation.y
	_rng.seed = hash(npc_name + name) + 20261221
	var label := _nameplate()
	if label != null:
		NameplateScript.style(label)
		label.position.y = 2.08 # just above a 1.8 m head


func _nameplate() -> Label3D:
	var label := get_node_or_null("NameLabel") as Label3D
	if label == null:
		label = get_node_or_null("Label") as Label3D
	return label


# ------------------------------------------------------------------
# Routine construction
# ------------------------------------------------------------------

func _ensure_routine() -> void:
	if _routine_ready:
		return
	_routine_ready = true
	_home = global_position
	var lower := (npc_name + " " + name).to_lower()
	if "king" in lower or "queen" in lower or "princess" in lower:
		_role = "stationary"
	elif "guard" in lower or "soldier" in lower or "sentry" in lower \
			or "watch" in lower:
		_role = "guard"
	elif shop_type != "" or "innkeeper" in lower or "blacksmith" in lower \
			or "alchemist" in lower or "smith" in lower:
		_role = "keeper"
	else:
		_role = "villager"
	if "child" in lower or "kid" in lower:
		patrol_speed = maxf(patrol_speed, 2.0)
	if not routine_enabled or _role == "stationary":
		_route = [_home]
		_route_pause = [Pause.POST]
		_wait = 99999.0
		_wait_kind = Pause.POST
		return
	if patrol_points.size() >= 2:
		for point in patrol_points:
			_route.append(point)
			_route_pause.append(Pause.POST if _role == "guard" else Pause.TALK)
		_start_at_nearest()
		return
	_build_village_route()
	# Keepers/villagers start at their post working, then set off;
	# guards start patrolling almost immediately (staggered).
	_wait = _rng.randf_range(1.0, 4.0) if _role == "guard" \
		else _rng.randf_range(18.0, 45.0) if _role == "keeper" \
		else _rng.randf_range(4.0, 14.0)
	_wait_kind = Pause.POST if _role == "guard" else Pause.WORK


func _add(point: Vector3, pause: int) -> void:
	point.y = _home.y
	_route.append(point)
	_route_pause.append(pause)


func _start_at_nearest() -> void:
	var best := 0
	var best_dist := INF
	for i in _route.size():
		var d := global_position.distance_squared_to(_route[i])
		if d < best_dist:
			best_dist = d
			best = i
	_route_index = (best + 1) % _route.size()
	_wait = _rng.randf_range(0.5, 3.0)
	_wait_kind = Pause.POST if _role == "guard" else Pause.TALK


## Known open ground per settlement (plazas/roads/door fronts from
## the world builders) so routes never cut through houses.
func _build_village_route() -> void:
	var h := _home
	# Throne guards: pace the dais front, long posts.
	if _role == "guard" and h.x < -38.0 and absf(h.z) < 9.0:
		_add(h, Pause.POST)
		_add(Vector3(h.x + 1.2, h.y, signf(h.z) * 1.2), Pause.POST)
		_add(Vector3(h.x + 2.4, h.y, h.z), Pause.POST)
		return
	# Emberford gate guards pace the road through the gate.
	if _role == "guard" and absf(h.x) < 7.0 and h.z > 118.0 and h.z < 136.0:
		_add(h, Pause.POST)
		_add(Vector3(h.x, h.y, 137.0), Pause.POST)
		_add(Vector3(-h.x, h.y, 133.0), Pause.POST)
		_add(Vector3(h.x, h.y, 123.0), Pause.POST)
		return
	# Capital gate guards.
	if _role == "guard" and absf(h.x) < 8.0 and h.z > 16.0 and h.z < 36.0:
		_add(h, Pause.POST)
		_add(Vector3(0, h.y, 20.0), Pause.POST)
		_add(Vector3(-h.x, h.y, 26.5), Pause.POST)
		_add(Vector3(0, h.y, 33.0), Pause.POST)
		return
	if h.distance_to(Vector3(0, h.y, 150)) < 34.0:
		_emberford_route()
	elif h.distance_to(Vector3(-27, h.y, 82)) < 30.0:
		_willowmere_route()
	elif h.distance_to(Vector3(-58, h.y, 18)) < 30.0:
		_add(_home, Pause.WORK if _role == "keeper" else Pause.TALK)
		_add(Vector3(-58, h.y, 14), Pause.TALK)
		_add(Vector3(-52, h.y, 18), Pause.POST if _role == "guard" else Pause.TALK)
		_add(Vector3(-64, h.y, 20), Pause.DOOR if _role == "villager" else Pause.TALK)
		_add(Vector3(-58, h.y, 23), Pause.TALK)
	elif h.distance_to(Vector3(0, h.y, 8)) < 34.0:
		# Capital streets.
		_add(_home, Pause.POST if _role == "guard" else Pause.TALK)
		_add(Vector3(4, h.y, 14), Pause.TALK)
		_add(Vector3(-4, h.y, 2), Pause.DOOR if _role == "villager" else Pause.TALK)
		_add(Vector3(0, h.y, -6), Pause.POST if _role == "guard" else Pause.TALK)
	else:
		# Anywhere else: small local loop around home.
		_add(_home, Pause.WORK if _role == "keeper" else Pause.TALK)
		for i in 3:
			var angle := _rng.randf_range(0.0, TAU)
			_add(_home + Vector3(cos(angle) * 3.2, 0, sin(angle) * 3.2),
				Pause.TALK)
	_route_index = 0 if _role == "guard" else 1 % _route.size()


func _emberford_route() -> void:
	var y := _home.y
	var well := Vector3(-5.8, y, 152)
	var bakery := Vector3(8.5, y, 142.5)
	var stall := Vector3(-8.0, y, 149.5)
	var inn_door := Vector3(-10.6, y, 156)
	var forge := Vector3(11.0, y, 151.5)
	match _role:
		"guard":
			_add(Vector3(-6, y, 144), Pause.POST)
			_add(Vector3(6, y, 144), Pause.POST)
			_add(Vector3(2, y, 136.5), Pause.POST)
			_add(Vector3(6, y, 158), Pause.POST)
			_add(Vector3(-6, y, 158), Pause.POST)
			_add(well, Pause.POST)
		"keeper":
			_add(_home, Pause.WORK)
			_add(well, Pause.TALK)
			_add(bakery if _home.x < 0.0 else stall, Pause.TALK)
			_add(inn_door, Pause.TALK)
		_:
			# Rotate the loop per villager so they cross paths,
			# meet at the well/market and form talk pairs.
			var stops := [[_home, Pause.WORK], [well, Pause.TALK],
				[bakery, Pause.TALK], [inn_door, Pause.DOOR],
				[forge, Pause.TALK], [stall, Pause.TALK],
				[Vector3(9, y, 161), Pause.DOOR]]
			var offset := _rng.randi_range(0, stops.size() - 1)
			for i in stops.size():
				var stop: Array = stops[(i + offset) % stops.size()]
				_add(stop[0], int(stop[1]))


func _willowmere_route() -> void:
	var y := _home.y
	var plaza := Vector3(-27, y, 84)
	var stall := Vector3(-27, y, 79.5)
	var inn_door := Vector3(-32.0, y, 78)
	var dock := Vector3(-27, y, 70.5)
	match _role:
		"guard":
			_add(Vector3(-33, y, 78), Pause.POST)
			_add(Vector3(-21, y, 78), Pause.POST)
			_add(Vector3(-16, y, 82), Pause.POST)
			_add(Vector3(-21, y, 87), Pause.POST)
			_add(Vector3(-33, y, 87), Pause.POST)
		"keeper":
			_add(_home, Pause.WORK)
			_add(plaza, Pause.TALK)
			_add(stall, Pause.TALK)
			_add(inn_door, Pause.TALK)
		_:
			var stops := [[_home, Pause.WORK], [dock, Pause.WORK],
				[stall, Pause.TALK], [inn_door, Pause.DOOR],
				[plaza, Pause.TALK], [Vector3(-22, y, 86), Pause.DOOR]]
			var offset := _rng.randi_range(0, stops.size() - 1)
			for i in stops.size():
				var stop: Array = stops[(i + offset) % stops.size()]
				_add(stop[0], int(stop[1]))


# ------------------------------------------------------------------
# Animation
# ------------------------------------------------------------------

func _ensure_locomotion() -> void:
	var visuals := get_node_or_null("Visuals")
	if visuals == null or visuals == _loco_visuals:
		return
	_loco_visuals = visuals
	_loco = LocomotionScript.new()
	_loco.setup(visuals, {"amplitude_scale": 0.92})


func _animate(delta: float) -> void:
	_ensure_locomotion()
	if _loco == null:
		return
	# Distance LOD: full rate near, 1-in-3 frames mid, frozen far
	# (perf manager also sleeps far actors outright).
	_anim_accum += delta
	_anim_frame += 1
	if _player_dist > 70.0:
		return
	if _player_dist > 45.0 and _anim_frame % 3 != 0:
		return
	var step := _anim_accum
	_anim_accum = 0.0
	var speed := Vector2(velocity.x, velocity.z).length()
	var overrides := {}
	if speed < 0.15 and not _hidden_inside:
		_gesture_time += step
		var t := _gesture_time
		match _wait_kind:
			Pause.WORK:
				# Hammering / stirring / sweeping rhythm.
				var swing := sin(t * 3.4) * 0.45
				overrides["arm_r"] = Vector3(0.75 + swing, 0.08, 0.7 - swing * 0.5)
				overrides["arm_r_weight"] = 0.9
				overrides["arm_l"] = Vector3(0.45, -0.08, 0.55)
				overrides["arm_l_weight"] = 0.7
			Pause.TALK:
				var talk := sin(t * 2.2) * maxf(0.0, sin(t * 0.41))
				overrides["arm_r"] = Vector3(0.55 + talk * 0.4, 0.12, 0.85 + talk * 0.35)
				overrides["arm_r_weight"] = 0.9
				overrides["arm_l"] = Vector3(0.4 - talk * 0.25, -0.12, 0.7)
				overrides["arm_l_weight"] = 0.8
			Pause.POST:
				if _role == "guard":
					# Spear planted, free hand on hip, slight sway;
					# head scanning is in Locomotion's idle life.
					overrides["arm_l"] = Vector3(0.12, -0.38, 0.95)
					overrides["arm_l_weight"] = 0.75
				else:
					var wave := maxf(0.0, sin(t * 0.23)) ** 6
					if wave > 0.05 and _player_dist < 9.0:
						overrides["arm_r"] = Vector3(2.4, 0.3,
							0.4 + sin(t * 7.0) * 0.35)
						overrides["arm_r_weight"] = wave
	_loco.update(step, speed, is_on_floor(), velocity.y, overrides)


func _set_inside(inside: bool) -> void:
	_hidden_inside = inside
	visible = not inside
	var shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape != null:
		shape.disabled = inside
	velocity = Vector3.ZERO


# ------------------------------------------------------------------
# Per-frame routine
# ------------------------------------------------------------------

var _ai_accum: float = 0.0


func _physics_process(delta: float) -> void:
	# v0.4.6: AI throttle — beyond 35 m tick at 5 Hz.
	var _p := get_tree().get_first_node_in_group("player")
	if _p != null and global_position.distance_squared_to(_p.global_position) > 1225.0:
		_ai_accum += delta
		if _ai_accum < 0.2:
			return
		delta = _ai_accum
		_ai_accum = 0.0
	_ensure_routine()
	# Staggered slow checks: nameplate, player distance, night,
	# neighbour separation. Nothing here runs every frame.
	_label_timer -= delta
	_slow_timer -= delta
	if _slow_timer <= 0.0:
		_slow_timer = 0.5
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			_player_dist = global_position.distance_to(player.global_position)
		var cycle := get_tree().get_first_node_in_group("day_night")
		if cycle != null and cycle.has_method("get_time_hours"):
			var hour := float(cycle.get_time_hours())
			_night = hour >= 19.5 or hour < 5.5
		_update_separation()
	if _label_timer <= 0.0:
		_label_timer = 0.25
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			NameplateScript.update(_nameplate(), player.global_position)

	_talk_pause = maxf(0.0, _talk_pause - delta)
	if DialogueManager.is_active or _talk_pause > 0.0:
		_stop(delta)
		_face_toward(_face_target, delta)
		_animate(delta)
		return

	# Night: villagers/keepers go home and indoors (innkeepers
	# stay visible at their post); guards keep patrolling.
	if _night and _role in ["villager", "keeper"]:
		var innkeeper := "innkeeper" in (npc_name + name).to_lower()
		if global_position.distance_to(_home) > 1.2:
			if _hidden_inside:
				_set_inside(false)
			_walk_toward(_home, delta)
			_animate(delta)
			return
		if not innkeeper and not _hidden_inside:
			_set_inside(true)
		_stop(delta)
		_animate(delta)
		return
	if _hidden_inside and _wait <= 0.0:
		_set_inside(false)

	if _wait > 0.0:
		_wait -= delta
		_stop(delta)
		if _wait_kind == Pause.TALK:
			_face_toward(_face_target, delta)
		elif _wait_kind == Pause.WORK:
			rotation.y = lerp_angle(rotation.y, _home_yaw, delta * 2.0)
		_animate(delta)
		return

	if _route.is_empty():
		_stop(delta)
		_animate(delta)
		return
	var target: Vector3 = _route[_route_index]
	var to_target := target - global_position
	to_target.y = 0.0
	if to_target.length() < 0.65:
		_arrive()
		_stop(delta)
		_animate(delta)
		return
	_walk_toward(target, delta)
	_animate(delta)


func _arrive() -> void:
	_wait_kind = int(_route_pause[_route_index])
	_route_index = (_route_index + 1) % _route.size()
	match _wait_kind:
		Pause.DOOR:
			# Slip inside the house/tavern for a while.
			_wait = _rng.randf_range(8.0, 18.0)
			_set_inside(true)
		Pause.WORK:
			_wait = _rng.randf_range(14.0, 30.0) if _role == "keeper" \
				else _rng.randf_range(6.0, 14.0)
		Pause.TALK:
			_wait = _rng.randf_range(4.0, 9.0)
			_face_target = _nearest_npc_pos()
		Pause.POST:
			_wait = _rng.randf_range(3.0, 7.0) if _role == "guard" \
				else _rng.randf_range(3.0, 6.0)
			_face_target = global_position \
				+ Basis(Vector3.UP, _home_yaw) * Vector3(0, 0, -6)
		_:
			_wait = _rng.randf_range(2.0, 5.0)


func _nearest_npc_pos() -> Vector3:
	var best := Vector3.INF
	var best_dist := 49.0
	for node in get_tree().get_nodes_in_group("npcs"):
		if node == self or not (node is Node3D):
			continue
		var other := node as Node3D
		if not other.visible:
			continue
		var d := global_position.distance_squared_to(other.global_position)
		if d < best_dist:
			best_dist = d
			best = other.global_position
	if best == Vector3.INF:
		# Nobody to chat with: look at the well/plaza heart.
		best = global_position + Basis(Vector3.UP, rotation.y) * Vector3(0, 0, -5)
	return best


func _update_separation() -> void:
	_separation = Vector3.ZERO
	for node in get_tree().get_nodes_in_group("npcs"):
		if node == self or not (node is Node3D):
			continue
		var other := node as Node3D
		if not other.visible:
			continue
		var away := global_position - other.global_position
		away.y = 0.0
		var d := away.length()
		if d > 0.01 and d < 1.6:
			_separation += away.normalized() * (1.6 - d)


func _walk_toward(target: Vector3, delta: float) -> void:
	var to_target := target - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist < 0.05:
		_stop(delta)
		return
	var direction := (to_target.normalized() + _separation * 0.55).normalized()
	# Ease in near the waypoint so gait/stride settle, no snapping.
	var speed := patrol_speed * clampf(dist / 2.2, 0.45, 1.0)
	velocity.x = move_toward(velocity.x, direction.x * speed, 7.0 * delta)
	velocity.z = move_toward(velocity.z, direction.z * speed, 7.0 * delta)
	velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta
	rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z),
		minf(1.0, delta * 5.0))
	move_and_slide()
	# Stuck against a prop/door frame: skip this waypoint rather
	# than grinding forever (routes are open ground, belt+braces).
	_stuck_timer += delta
	if _stuck_timer > 2.5:
		if global_position.distance_to(_last_pos) < 0.25 and dist > 1.2:
			_route_index = (_route_index + 1) % maxi(_route.size(), 1)
			_wait = 0.4
			_wait_kind = Pause.TALK
		_stuck_timer = 0.0
		_last_pos = global_position


func _stop(delta: float) -> void:
	if _hidden_inside:
		velocity = Vector3.ZERO # shape disabled indoors: no gravity sink
		return
	velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
	velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta
	move_and_slide()


func _face_toward(point: Vector3, delta: float) -> void:
	if point == Vector3.INF:
		return
	var direction := point - global_position
	direction.y = 0.0
	if direction.length() < 0.1:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z),
		minf(1.0, delta * 4.0))
