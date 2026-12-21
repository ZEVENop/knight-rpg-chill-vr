extends Node3D
## ModelWorld — v0.4.0 imported-model placement (external
## controller, one hook in main.gd; no builder files edited).
##
##  * Existing enemies get imported visuals by type, procedural
##    Visuals hidden only after the model spawns (fallback stays
##    if a load fails): goblin->Orc, imp->BlueDemon,
##    spore_brute->MushroomKing, cursed_tree->Cactoro,
##    skeleton->Orc_Skull (fortress + dungeon guards included —
##    the PSX skeleton .blend could not be converted on this box,
##    see ModelLibrary), Ghorza the ogre->Yeti, Vexalith the
##    winged demon->Flying_Demon. Unknown types (dragon, guild
##    and other parallel systems) are never touched.
##  * New actors: 3 Shadow Wolves (wolf mutant FBX, dark tint)
##    in the east woods, a Bone Golem elite on the dungeon road,
##    2 Undead (Ghost_Skull / Orc_Skull) at the dungeon approach.
##    All use EnemyAI (Chill-passive, safe-zone aware) with their
##    own loot wiring, like MonsterVisuals' spawns.
##  * Decor: imported mushrooms scattered through the mushroom
##    forest, Lamoot swords on the blacksmith rack, and the
##    castle/manor FBX as a stone-tinted manor west of Emberford
##    (grounded by downward raycast, box collision, no shadows,
##    90 m visibility range — 134 meshes stay cheap).
##
## Perf: every model shadowless + visibility-ranged via
## ModelLibrary; animation speed follows enemy velocity on a
## 0.25 s tick so idle monsters do not walk on the spot.

const ENEMY_MODELS: Dictionary = {
	"goblin": ["orc", 1.85],
	"imp": ["blue_demon", 1.55],
	"spore_brute": ["mushroom_king", 2.9],
	"cursed_tree": ["cactoro", 3.1],
	"skeleton": ["orc_skull", 1.95],
}
const WOLF_POSITIONS: Array = [
	Vector3(30, 0.2, 118), Vector3(36, 0.2, 112), Vector3(27, 0.2, 108),
]
const GOLEM_POS := Vector3(17, 0.2, -66)
const MANOR_POS := Vector3(-48, 0, 160)

var art: Node # ArtBuilder helpers (labels/collision), may be null
var _animated: Array = [] # [enemy, AnimationPlayer, base_speed]
var _tick: float = 0.0
var _golem_holder: Node3D
var _time: float = 0.0
var replaced_count: int = 0


func setup(main: Node3D, art_builder: Node) -> void:
	art = art_builder
	add_to_group("model_world")
	# After every builder (fortress/monsters/landmarks) has
	# spawned its enemies; main adds us last.
	_augment_enemies.call_deferred()
	_spawn_new_actors.call_deferred()
	_scatter_mushrooms()
	_blacksmith_swords()
	_build_manor.call_deferred()


func _process(delta: float) -> void:
	_time += delta
	if _golem_holder != null and is_instance_valid(_golem_holder):
		# Bone golem OBJ has no skeleton: heavy idle sway/bob.
		_golem_holder.position.y = absf(sin(_time * 1.6)) * 0.05
		_golem_holder.rotation.z = sin(_time * 1.6) * 0.03
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.25
	for entry in _animated:
		if not is_instance_valid(entry[0]) or not is_instance_valid(entry[1]):
			continue
		var enemy: Node = entry[0]
		var player: AnimationPlayer = entry[1]
		var speed := 0.0
		if enemy is CharacterBody3D:
			var vel: Vector3 = (enemy as CharacterBody3D).velocity
			speed = Vector2(vel.x, vel.z).length()
		# Walk clip idles slowly, speeds up with movement.
		player.speed_scale = float(entry[2]) * clampf(
			0.25 + speed * 0.32, 0.25, 1.6)


# ------------------------------------------------------------------
# Enemy visual replacement
# ------------------------------------------------------------------

func _augment_enemies() -> void:
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy.has_meta("model_visual"):
			continue
		var display := String(enemy.get("display_name"))
		var type := String(enemy.get("enemy_type"))
		var spec: Array = []
		if display.begins_with("Ghorza"):
			spec = ["yeti", 3.2]
		elif display.begins_with("Vexalith"):
			spec = ["flying_demon", 2.3]
		elif ENEMY_MODELS.has(type):
			spec = ENEMY_MODELS[type]
		if spec.is_empty():
			continue # dragon/guild/parallel actors: untouched
		_replace_visual(enemy, String(spec[0]), float(spec[1]))


## Hide procedural visuals only once the model is in. Returns
## the holder or null (procedural fallback kept).
func _replace_visual(enemy: Node, model_id: String,
		height: float, tint: Color = Color(0, 0, 0, 0)) -> Node3D:
	var holder := ModelLibrary.spawn(enemy, model_id, Vector3.ZERO,
		height, PI, {"tint": tint, "vis_range": 70.0,
			"anim": ["Walk", "Flying_Idle", "Idle", "mixamo_com"]})
	if holder == null:
		return null
	for child_name in ["Visuals", "Body", "Head", "EyeL", "EyeR",
			"Club", "Crown", "Horn", "Greatsword"]:
		var child := enemy.get_node_or_null(child_name) as Node3D
		if child != null:
			child.visible = false
	enemy.set_meta("model_visual", model_id)
	replaced_count += 1
	var player := _find_animation_player(holder)
	if player != null:
		_animated.append([enemy, player, 1.0])
	return holder


func _find_animation_player(root: Node) -> AnimationPlayer:
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		if node is AnimationPlayer:
			return node
	return null


# ------------------------------------------------------------------
# New actors: shadow wolves, bone golem, undead
# ------------------------------------------------------------------

func _spawn_new_actors() -> void:
	for i in WOLF_POSITIONS.size():
		var wolf := _spawn_enemy(WOLF_POSITIONS[i], "shadow_wolf",
			95.0, 15.0, 4.4, "Shadow Wolf", 12.0, 2.0)
		if wolf != null:
			wolf.add_to_group("shadow_wolves")
			_replace_visual(wolf, "wolf", 1.15,
				Color(0.16, 0.15, 0.22))
	var golem := _spawn_enemy(GOLEM_POS, "bone_golem", 420.0, 26.0,
		2.2, "Bone Golem", 15.0, 2.8)
	if golem != null:
		golem.add_to_group("bone_golem")
		_golem_holder = _replace_visual(golem, "bone_golem", 3.4)
		var plate := golem.get_node_or_null("NameLabel") as Label3D
		if plate != null:
			plate.position.y = 3.9
	var undead_specs := [
		[Vector3(24, 0.2, -78), "ghost_skull", 2.2, "Undead Revenant"],
		[Vector3(31, 0.2, -74), "orc_skull", 2.0, "Undead Brute"],
	]
	for spec in undead_specs:
		var undead := _spawn_enemy(spec[0], "undead", 150.0, 19.0,
			3.0, String(spec[3]), 14.0, 2.2)
		if undead != null:
			undead.add_to_group("undead")
			_replace_visual(undead, String(spec[1]), float(spec[2]))


func _spawn_enemy(pos: Vector3, type: String, hp: float,
		dmg: float, speed: float, display: String,
		aggro: float, attack_range: float) -> CharacterBody3D:
	if ProgressManager.is_safe_position(pos):
		return null
	var scene := load("res://scenes/characters/enemy.tscn") as PackedScene
	if scene == null:
		return null
	var enemy := scene.instantiate() as CharacterBody3D
	enemy.name = display.replace(" ", "")
	enemy.position = pos
	enemy.set("enemy_type", type)
	enemy.set("max_hp", hp)
	enemy.set("attack_damage", dmg)
	enemy.set("move_speed", speed)
	enemy.set("display_name", display)
	enemy.set("aggro_range", aggro)
	enemy.set("attack_range", attack_range)
	add_child(enemy)
	CharacterVisuals.strip_old_visuals(enemy)
	CharacterVisuals.build_enemy_type(enemy, "goblin") # fallback
	enemy.died.connect(_on_new_actor_died)
	return enemy


func _on_new_actor_died(enemy: Node) -> void:
	var type := String(enemy.get("enemy_type"))
	var pos: Vector3 = (enemy as Node3D).global_position
	var world := get_parent()
	match type:
		"shadow_wolf":
			ProgressManager.add_xp(35)
			LootDrop.spawn(world, pos, "silver", randi_range(8, 16),
				"", "Silver Coins")
			if randf() < 0.5:
				LootDrop.spawn(world, pos, "potion", 1,
					"stamina_potion", "Stamina Potion")
		"bone_golem":
			ProgressManager.add_xp(160)
			for i in 3:
				LootDrop.spawn(world, pos, "item", 1, "gold_bar",
					"Gold Bar")
			LootDrop.spawn(world, pos, "weapon",
				mini(ProgressManager.weapon_tier + 1, 4), "",
				"Weapon Drop")
			_toast("💀 The Bone Golem crumbles!")
		"undead":
			ProgressManager.add_xp(60)
			LootDrop.spawn(world, pos, "gold_coin", randi_range(2, 5),
				"", "Gold Coins")
			if randf() < 0.4:
				LootDrop.spawn(world, pos, "potion", 1,
					"mana_potion", "Mana Potion")


func _toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(text)


# ------------------------------------------------------------------
# Decor: mushrooms, blacksmith swords, castle manor
# ------------------------------------------------------------------

func _scatter_mushrooms() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261222
	var holder := Node3D.new()
	holder.name = "ImportedMushrooms"
	add_child(holder)
	var placed := 0
	for i in 30:
		# Mushroom forest around the outpost (48,88), clear of the
		# plaza/path centre so nothing blocks walking.
		var angle := rng.randf() * TAU
		var radius := rng.randf_range(9.0, 30.0)
		var pos := Vector3(48.0 + cos(angle) * radius, 0.0,
			88.0 + sin(angle) * radius * 0.8)
		var model_id := "mushroom_%02d" % rng.randi_range(1, 9)
		var height := rng.randf_range(0.5, 1.9)
		if ModelLibrary.spawn(holder, model_id, pos, height,
				rng.randf() * TAU, {"vis_range": 48.0}) != null:
			placed += 1
	for pos in [Vector3(-7, 0, 161), Vector3(9, 0, 133),
			Vector3(-18, 0, 145)]:
		if ModelLibrary.spawn(holder, "mushroom_08", pos, 0.8,
				rng.randf() * TAU, {"vis_range": 42.0}) != null:
			placed += 1
	holder.set_meta("placed", placed)


func _blacksmith_swords() -> void:
	# Lamoot swords leaning on the Emberford forge rack, beside
	# the procedural display swords (12.6, 150.2..151.9).
	var specs := [["sword_06", 149.3], ["sword_11", 152.6],
		["sword_10", 153.4]]
	for spec in specs:
		var holder := ModelLibrary.spawn(self, String(spec[0]),
			Vector3(12.6, 0.55, float(spec[1])), 1.25, 0.0,
			{"scale_mode": "length", "vis_range": 42.0})
		if holder != null:
			# Blade runs along +X in the OBJ: stand it up, lean it.
			holder.rotation = Vector3(0, deg_to_rad(90),
				deg_to_rad(72))


func _build_manor() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	# Ground by raycast so the manor never sinks/floats on the
	# west slope; foundation skirt hides any residual gap.
	var ground_y := 0.0
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		MANOR_POS + Vector3(0, 30, 0), MANOR_POS + Vector3(0, -10, 0), 1)
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		ground_y = (hit["position"] as Vector3).y
	var pos := Vector3(MANOR_POS.x, ground_y, MANOR_POS.z)
	# Raw FBX is a 90x17x90 m castle compound: scale by footprint
	# (22 m) so it reads as a manor, not a second village.
	var holder := ModelLibrary.spawn(self, "castle", pos, 22.0,
		deg_to_rad(90), {"vis_range": 95.0, "scale_mode": "length",
			"tint": Color(0.62, 0.58, 0.55)})
	if holder == null:
		return
	holder.name = "OldManor"
	holder.add_to_group("castle_manor")
	var size: Vector3 = holder.get_meta("model_aabb_size",
		Vector3(10, 13, 6))
	if art != null:
		art._box(self, "ManorFoundation",
			pos + Vector3(0, -0.55, 0),
			Vector3(size.z + 1.2, 1.3, size.x + 1.2),
			art._mat("castle_stone", Vector3(3, 1, 1),
				Color(0.7, 0.66, 0.6)), true)
		art._box_collision(self, "ManorBody",
			pos + Vector3(0, size.y * 0.32, 0),
			Vector3(size.z * 0.82, size.y * 0.64, size.x * 0.82))
		art._label(self, "Old Manor", pos + Vector3(12.5, 4.6, 0),
			Color(1, 0.92, 0.7), 0.007)
