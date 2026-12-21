extends Node3D
## RoadEncounterDirector — v0.4.2 living roads.
##
## Spawns encounters 80-140 m ahead of the player near a road,
## despawns them >220 m behind (or >340 m away). Never ambushes
## within 80 m of a village gate / settlement. Mission Mode:
## goblin/wolf/skeleton ambushes, roaming adventurers fighting
## monsters (help them for guild XP + loot), pilgrims, a lone
## knight, roadside campfires, a broken-cart escort. Chill Mode:
## peaceful travellers, wildlife and campfires only — no ambush.

const SETTLEMENTS: Array = [
	Vector3(0, 0, 150), Vector3(-27, 0, 82), Vector3(48, 0, 88),
	Vector3(-58, 0, 18), Vector3(-8, 0, 4), Vector3(30, 0, 40),
	Vector3(-900, 0, 700), Vector3(1150, 0, -850),
]
const CORE_ROADS: Array = [
	[Vector3(0, 0, 178), Vector3(0, 0, -80)],
	[Vector3(0, 0, 82), Vector3(-27, 0, 82)],
	[Vector3(0, 0, 96), Vector3(48, 0, 88)],
	[Vector3(-6, 0, 19), Vector3(-58, 0, 18)],
]

var art: ArtBuilder
var _rng := RandomNumberGenerator.new()
var _timer: float = 8.0
var _encounters: Array = [] # {root, kind, rewarded}
var _cycle: int = 0
var spawned_count: int = 0


func setup(main: Node3D, art_builder: ArtBuilder) -> void:
	art = art_builder
	_rng.seed = 777
	add_to_group("road_encounters")


func _process(delta: float) -> void:
	_timer -= delta
	_despawn_far()
	if _timer > 0.0:
		return
	_timer = 14.0
	if _encounters.size() >= 2:
		return
	_try_spawn()


func _player() -> Node3D:
	return get_tree().get_first_node_in_group("player") as Node3D


func _despawn_far() -> void:
	var player := _player()
	if player == null:
		return
	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	for i in range(_encounters.size() - 1, -1, -1):
		var root := _encounters[i]["root"] as Node3D
		if root == null or not is_instance_valid(root):
			_encounters.remove_at(i)
			continue
		var offset := root.global_position - player.global_position
		offset.y = 0.0
		var dist := offset.length()
		var behind := dist > 1.0 and offset.normalized().dot(forward) < -0.25
		if (behind and dist > 220.0) or dist > 340.0:
			root.queue_free()
			_encounters.remove_at(i)


func _road_point_near(pos: Vector3) -> Vector3:
	# Snap to the nearest known road segment if within 70 m.
	var best := pos
	var best_d := 70.0
	var segments: Array = []
	for seg in CORE_ROADS:
		segments.append(seg)
	var expansion := get_tree().get_first_node_in_group("expansion_world")
	if expansion != null and expansion.get("_road_segments") != null:
		for seg in expansion.get("_road_segments"):
			segments.append(seg)
	for seg in segments:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var ab := b - a
		if ab.length_squared() < 0.01:
			continue
		var t := clampf((pos - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var point := a + ab * t
		var d := pos.distance_to(point)
		if d < best_d:
			best_d = d
			best = point
	return best


func _try_spawn() -> void:
	var player := _player()
	if player == null or player.global_position.y > 8.0:
		return
	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	if forward.length() < 0.1:
		return
	forward = forward.normalized()
	var dist := _rng.randf_range(80.0, 140.0)
	var ahead := player.global_position + forward * dist \
		+ Vector3(-forward.z, 0, forward.x) * _rng.randf_range(-18, 18)
	ahead.y = 0.0
	var spot := _road_point_near(ahead)
	# Never ambush near a village gate / settlement.
	for centre in SETTLEMENTS:
		if spot.distance_to(centre) < 80.0:
			return
	_cycle += 1
	spawned_count += 1
	if GameState.is_chill():
		match _cycle % 3:
			0: _spawn_travellers(spot, "Pilgrim")
			1: _spawn_wildlife(spot)
			_: _spawn_campfire(spot, true)
		return
	match _cycle % 5:
		0: _spawn_ambush(spot)
		1: _spawn_adventurers_fighting(spot)
		2: _spawn_travellers(spot, "Pilgrim")
		3: _spawn_broken_cart(spot)
		_: _spawn_campfire(spot, false)


func _register(root: Node3D, kind: String) -> void:
	add_child(root)
	_encounters.append({"root": root, "kind": kind,
		"rewarded": false})


func _spawn_enemy(parent: Node, pos: Vector3, enemy_type: String,
		display_name: String, hp: float) -> CharacterBody3D:
	var scene := load("res://scenes/characters/enemy.tscn") as PackedScene
	if scene == null:
		return null
	var enemy := scene.instantiate() as CharacterBody3D
	enemy.name = display_name.replace(" ", "")
	enemy.position = pos + Vector3(0, 0.05, 0)
	enemy.set("max_hp", hp)
	enemy.set("attack_damage", 11.0)
	enemy.set("move_speed", 3.4)
	enemy.set("aggro_range", 17.0)
	enemy.set("enemy_type", enemy_type)
	enemy.set("display_name", display_name)
	enemy.set_meta("enemy_type", enemy_type)
	parent.add_child(enemy)
	enemy.add_to_group("road_encounter_enemies")
	CharacterVisuals.strip_old_visuals(enemy)
	CharacterVisuals.build_enemy_type(enemy, enemy_type)
	var label := enemy.get_node_or_null("NameLabel") as Label3D
	if label != null:
		label.text = display_name
	return enemy


func _spawn_ambush(spot: Vector3) -> void:
	var root := Node3D.new()
	root.name = "RoadAmbush"
	root.position = spot
	_register(root, "ambush")
	var kinds := [["goblin", "Road Goblin"], ["skeleton", "Road Skeleton"],
		["shadow_wolf", "Shadow Wolf"]]
	var pick: Array = kinds[_rng.randi() % kinds.size()]
	for i in 3:
		_spawn_enemy(root, Vector3(_rng.randf_range(-4, 4), 0,
			_rng.randf_range(-4, 4)), pick[0], pick[1], 80.0)
	_toast_when_near("Something moves on the road ahead...")


func _spawn_adventurers_fighting(spot: Vector3) -> void:
	var root := Node3D.new()
	root.name = "AdventurersFighting"
	root.position = spot
	_register(root, "adventurers")
	# Two adventurers (knight visuals) holding off three goblins.
	for i in 2:
		var adv := Node3D.new()
		adv.name = "RoadAdventurer"
		adv.position = Vector3(-2.5 + i * 5.0, 0, 1.5)
		adv.rotation.y = PI
		root.add_child(adv)
		CharacterVisuals.build_knight(adv, {"tint": Color(0.4, 0.55, 0.85)
			if i == 0 else Color(0.75, 0.45, 0.3)})
		adv.add_to_group("road_adventurers")
	var record: Dictionary = _encounters[_encounters.size() - 1]
	for i in 3:
		var goblin := _spawn_enemy(root,
			Vector3(-4 + i * 4.0, 0, -4.5), "goblin",
			"Road Goblin", 70.0)
		if goblin != null and goblin.has_signal("died"):
			goblin.died.connect(func(_e: Node) -> void:
				if not bool(record["rewarded"]):
					record["rewarded"] = true
					ProgressManager.add_xp(45)
					ProgressManager.add_item("silver", 25)
					_toast_when_near(
						"Adventurers saved! +45 Guild XP, +25 gold"))


func _spawn_travellers(spot: Vector3, who: String) -> void:
	var root := Node3D.new()
	root.name = "RoadTravellers"
	root.position = spot
	_register(root, "travellers")
	for i in 2:
		var traveller := Node3D.new()
		traveller.name = who
		traveller.position = Vector3(i * 1.6 - 0.8, 0, i * 0.8)
		root.add_child(traveller)
		if who == "Lone Knight":
			CharacterVisuals.build_knight(traveller, {})
		else:
			CharacterVisuals.build_villager(traveller, {})
		traveller.add_to_group("road_travellers")
	if _cycle % 4 == 2:
		var knight := Node3D.new()
		knight.name = "LoneKnight"
		knight.position = Vector3(3.2, 0, -1.0)
		root.add_child(knight)
		CharacterVisuals.build_knight(knight, {})


func _spawn_wildlife(spot: Vector3) -> void:
	var root := Node3D.new()
	root.name = "RoadWildlife"
	root.position = spot + Vector3(6, 0, 0)
	_register(root, "wildlife")
	for i in 3:
		var deer := Node3D.new()
		deer.name = "Deer"
		deer.position = Vector3(i * 3.0, 0, _rng.randf_range(-3, 3))
		root.add_child(deer)
		var hide := art._flat(Color(0.55, 0.42, 0.3))
		art._box(deer, "DeerBody", Vector3(0, 1.05, 0),
			Vector3(0.55, 0.65, 1.25), hide)
		art._box(deer, "DeerNeck", Vector3(0, 1.55, -0.7),
			Vector3(0.3, 0.7, 0.3), hide, false, Vector3(0.5, 0, 0))
		art._box(deer, "DeerHead", Vector3(0, 1.9, -1.0),
			Vector3(0.32, 0.34, 0.55), hide)
		for leg in [Vector3(-0.2, 0.4, -0.45), Vector3(0.2, 0.4, -0.45),
				Vector3(-0.2, 0.4, 0.45), Vector3(0.2, 0.4, 0.45)]:
			art._cyl(deer, "DeerLeg", leg, 0.07, 0.85, hide,
				-1.0, Vector3.ZERO, 6)
		deer.add_to_group("road_wildlife")


func _spawn_campfire(spot: Vector3, peaceful: bool) -> void:
	var root := Node3D.new()
	root.name = "RoadCampfire"
	root.position = spot + Vector3(4.5, 0, 0)
	_register(root, "campfire")
	art._cyl(root, "FireLogs", Vector3(0, 0.18, 0), 0.55, 0.36,
		art._mat("bark", Vector3(2, 1, 1)), -1.0, Vector3.ZERO, 8)
	art._flame(root, Vector3(0, 0.75, 0), 1.15)
	art._torch_light(root, Vector3(0, 1.2, 0),
		Color(1.0, 0.62, 0.3), 1.25, 14.0, 1)
	if peaceful:
		_spawn_travellers_at(root)


func _spawn_travellers_at(root: Node3D) -> void:
	var traveller := Node3D.new()
	traveller.name = "RestingPilgrim"
	traveller.position = Vector3(1.6, 0, 0.4)
	root.add_child(traveller)
	CharacterVisuals.build_villager(traveller, {})


func _spawn_broken_cart(spot: Vector3) -> void:
	var root := Node3D.new()
	root.name = "BrokenCartEscort"
	root.position = spot
	_register(root, "escort")
	var wood := art._mat("wood_planks", Vector3(3, 2, 1))
	art._box(root, "CartBed", Vector3(0, 0.85, 0),
		Vector3(1.9, 0.25, 3.0), wood, true, Vector3(0, 0.4, 0.09))
	art._box(root, "CartCrate", Vector3(0.2, 1.45, -0.5),
		Vector3(1.1, 1.0, 1.1), wood, true, Vector3(0, 0.7, 0))
	art._cyl(root, "CartWheel", Vector3(-1.05, 0.55, 0.8),
		0.55, 0.14, wood, -1.0, Vector3(0, 0, deg_to_rad(90)), 10)
	art._cyl(root, "BrokenWheel", Vector3(1.6, 0.14, 1.6),
		0.55, 0.14, wood, -1.0, Vector3(deg_to_rad(90), 0, 0), 10)
	var merchant := Node3D.new()
	merchant.name = "StrandedMerchant"
	merchant.position = Vector3(2.2, 0, -0.6)
	root.add_child(merchant)
	CharacterVisuals.build_villager(merchant, {})
	merchant.add_to_group("road_travellers")
	_toast_when_near("A broken cart blocks the road...")


func _toast_when_near(text: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(text)
