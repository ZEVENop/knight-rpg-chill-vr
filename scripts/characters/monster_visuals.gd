class_name MonsterVisuals
extends Node3D
## MonsterVisuals — v0.3.1 monster pass (hosted by LandmarksBuilder).
##
## Builders (organic rounded proportions — spheres/capsules/tori,
## no cubes) + spawn hooks:
##  * ORC/OGRE mini-boss "Ghorza the Emberfist" on the fortress road
##    (11,-52): muscular green ogre, horned, fire-wreathed fist,
##    EnemyAI combat (Chill-passive, safe-zone aware) + external
##    telegraphed SLAM AoE, big HP bar, rich loot.
##  * Winged floating DEMON "Vexalith" near the portal (-13,-58):
##    flapping membrane wings, hover/strafe AI, fireball casts with
##    telegraph, own HP bar; Chill-passive unless provoked.
##  * Improved GOBLIN / SKELETON variants (war paint, plume, rusted
##    pauldron / cracked helm + glowing rune) spawned on the road.
##
## Perf: 5 extra actors total, 1 small light (ogre fist, tier 2),
## fireballs capped at 4 with no lights, all AI throttled by timers,
## visibility ranges on every mesh.

const OGRE_POS := Vector3(11, 0.2, -52)
const DEMON_HOME := Vector3(-13, 3.6, -58)

var _ogre: CharacterBody3D
var _ogre_fist_flames: Array = []
var _slam_cooldown: float = 3.0
var _slam_timer: float = -1.0
var _slam_ring: MeshInstance3D
var _demon: DemonBody
var _demon_wings: Array = []
var _demon_cast_timer: float = 2.5
var _demon_telegraph: float = -1.0
var _demon_orb: MeshInstance3D
var _fireballs: Array = []  # [node, velocity, life]
var _time: float = 0.0
var _rng := RandomNumberGenerator.new()


## Demon physics body with the same damage contract as EnemyAI
## (take_damage + died/damaged signals) so player combat just works.
class DemonBody:
	extends CharacterBody3D
	signal died(enemy: Node)
	signal damaged(enemy: Node, amount: float, crit: bool)
	var hp: float = 340.0
	var max_hp: float = 340.0
	var provoked: bool = false
	var dead: bool = false
	var enemy_type: String = "demon"
	var display_name: String = "Vexalith, Winged Demon"
	var _hp_bar: Node3D

	func setup_bar() -> void:
		_hp_bar = HealthBar3D.new()
		_hp_bar.position = Vector3(0, 2.15, 0)
		_hp_bar.scale = Vector3(1.6, 1.35, 1)
		add_child(_hp_bar)
		_hp_bar.set_fraction(1.0)
		_hp_bar.set_visible_bar(false)

	func take_damage(amount: float, _stun: float = 0.0,
			crit: bool = false) -> void:
		if dead:
			return
		hp -= amount
		provoked = true
		damaged.emit(self, amount, crit)
		if _hp_bar != null:
			_hp_bar.set_fraction(clampf(hp / max_hp, 0.0, 1.0))
			_hp_bar.set_visible_bar(hp > 0.0)
		CombatVFX.burst(self, Vector3(0, 0.4, 0),
			Color(1.0, 0.6, 0.25) if crit else Color(0.72, 0.3, 1.0),
			20 if crit else 12)
		if hp <= 0.0:
			dead = true
			AudioManager.play_sfx_3d("demon_roar", global_position, -2.0)
			CombatVFX.burst(self, Vector3.ZERO, Color(0.6, 0.25, 1.0), 40, 3.4)
			died.emit(self)
			queue_free()
		else:
			AudioManager.play_sfx_3d("imp_hurt", global_position, -6.0)


func _ready() -> void:
	_rng.seed = 20261224
	add_to_group("monster_visuals")
	_spawn_ogre()
	_spawn_demon()
	_spawn_variants()
	_build_slam_ring()


func _process(delta: float) -> void:
	_time += delta
	_update_ogre(delta)
	_update_demon(delta)
	_update_fireballs(delta)


# ------------------------------------------------------------------
# Spawning
# ------------------------------------------------------------------

func _spawn_enemy(pos: Vector3, type: String, hp: float, dmg: float,
		speed: float, display: String, aggro: float = 13.0,
		attack_range: float = 2.1) -> CharacterBody3D:
	var scene := load("res://scenes/characters/enemy.tscn") as PackedScene
	var enemy := scene.instantiate() as CharacterBody3D
	enemy.name = display.replace(" ", "").replace(",", "")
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
	enemy.died.connect(_on_monster_died)
	enemy.damaged.connect(_on_monster_damaged)
	return enemy


func _spawn_ogre() -> void:
	_ogre = _spawn_enemy(OGRE_POS, "ogre", 620.0, 24.0, 2.7,
		"Ghorza the Emberfist", 17.0, 3.3)
	build_ogre(_ogre)
	# Scale collision + bars for the 3.4 m frame.
	var shape := _ogre.get_node_or_null("CollisionShape3D") as Node3D
	if shape != null:
		shape.scale = Vector3(2.1, 1.95, 2.1)
		shape.position.y = 1.85
	var bar := _ogre.get_node_or_null("HealthBar3D") as Node3D
	if bar != null:
		bar.position.y = 4.05
		bar.scale = Vector3(1.9, 1.5, 1)
	var plate := _ogre.get_node_or_null("NameLabel") as Label3D
	if plate != null:
		plate.position.y = 4.5
		plate.text = "Ghorza the Emberfist"
	_ogre_fist_flames = _find_all_named(_ogre, "FistFlame")


func _spawn_demon() -> void:
	_demon = DemonBody.new()
	_demon.name = "VexalithWingedDemon"
	_demon.position = DEMON_HOME
	_demon.add_to_group("enemies")
	_demon.add_to_group("enemy_demon")
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.55
	capsule.height = 2.2
	shape.shape = capsule
	shape.position.y = 0.2
	_demon.add_child(shape)
	var plate := Label3D.new()
	plate.name = "NameLabel"
	plate.text = "Vexalith, Winged Demon"
	plate.position.y = 2.55
	plate.font_size = 64
	plate.pixel_size = 0.006
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_demon.add_child(plate)
	Nameplate.style(plate, Nameplate.ENEMY_COLOR)
	add_child(_demon)
	build_demon(_demon)
	_demon.setup_bar()
	_demon.died.connect(_on_monster_died)
	_demon.damaged.connect(_on_monster_damaged)
	_demon_wings = [_demon.get_node_or_null("Visuals/WingL"),
		_demon.get_node_or_null("Visuals/WingR")]
	_demon_orb = _demon.get_node_or_null("Visuals/CastOrb") as MeshInstance3D


func _spawn_variants() -> void:
	var goblin := _spawn_enemy(Vector3(9, 0.2, 44), "goblin", 95.0, 14.0,
		3.7, "Warpaint Goblin")
	build_goblin_variant(goblin)
	var goblin2 := _spawn_enemy(Vector3(-10, 0.2, -38), "goblin", 110.0,
		15.0, 3.8, "Warpaint Goblin")
	build_goblin_variant(goblin2)
	var skeleton := _spawn_enemy(Vector3(23.5, 0.2, -73), "skeleton",
		150.0, 19.0, 3.3, "Rune Skeleton")
	build_skeleton_variant(skeleton)


func _on_monster_damaged(enemy: Node, amount: float, crit: bool) -> void:
	var numbers := get_parent().get_node_or_null("DamageNumbers")
	if numbers == null:
		numbers = get_tree().current_scene.get_node_or_null("DamageNumbers") \
			if get_tree().current_scene != null else null
	if numbers != null and numbers.has_method("spawn_number"):
		numbers.spawn_number(enemy.global_position + Vector3(0, 3.2, 0),
			int(round(amount)), crit)


func _on_monster_died(enemy: Node) -> void:
	var type := String(enemy.get("enemy_type"))
	var pos: Vector3 = enemy.global_position
	pos.y = maxf(pos.y, 0.4)
	var world := get_parent()
	match type:
		"ogre":
			ProgressManager.add_xp(220)
			QuestManager.add_progress("meadow_guard", 1)
			for i in 3:
				LootDrop.spawn(world, pos, "gold_coin", randi_range(6, 12),
					"", "Gold Coins")
			LootDrop.spawn(world, pos, "potion", 1, "power_potion",
				"Power Potion")
			LootDrop.spawn(world, pos, "weapon",
				mini(ProgressManager.weapon_tier + 1, 4), "", "Ogre Cleaver")
			_toast("🏆 Ghorza the Emberfist has fallen!")
		"demon":
			ProgressManager.add_xp(260)
			LootDrop.spawn(world, pos, "item", 1, "glowing_mushroom",
				"Ember Heart")
			LootDrop.spawn(world, pos, "gold_coin", randi_range(10, 18),
				"", "Gold Coins")
			LootDrop.spawn(world, pos, "potion", 1, "mana_potion",
				"Mana Potion")
			_toast("🏆 Vexalith is banished to the Demon Moon!")
		"skeleton":
			ProgressManager.add_xp(60)
			LootDrop.spawn(world, pos, "gold_coin", randi_range(3, 7),
				"", "Gold Coins")
		_:
			ProgressManager.add_xp(28)
			LootDrop.spawn(world, pos, "copper", randi_range(10, 24),
				"", "Copper Coins")
			LootDrop.spawn(world, pos, "item", 1, "goblin_tooth",
				"Goblin Tooth")


func _toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(text)


# ------------------------------------------------------------------
# Ogre slam + fire fist
# ------------------------------------------------------------------

func _build_slam_ring() -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 3.7
	mesh.outer_radius = 4.2
	mesh.rings = 40
	mesh.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.42, 0.14, 0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	_slam_ring = MeshInstance3D.new()
	_slam_ring.name = "SlamTelegraph"
	_slam_ring.mesh = mesh
	_slam_ring.rotation_degrees = Vector3(90, 0, 0)
	_slam_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_slam_ring.visible = false
	add_child(_slam_ring)


func _update_ogre(delta: float) -> void:
	# Fire fist flicker (scale pulse on 3 flame spheres).
	var flicker := 1.0 + sin(_time * 11.0) * 0.16 + sin(_time * 23.0) * 0.08
	for flame in _ogre_fist_flames:
		if is_instance_valid(flame):
			(flame as Node3D).scale = Vector3.ONE * flicker
	if _ogre == null or not is_instance_valid(_ogre):
		_slam_ring.visible = false
		return
	_slam_cooldown = maxf(0.0, _slam_cooldown - delta)
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	if _slam_timer >= 0.0:
		_slam_timer -= delta
		var progress := 1.0 - clampf(_slam_timer / 0.75, 0.0, 1.0)
		_slam_ring.global_position = _ogre.global_position + Vector3(0, 0.14, 0)
		_slam_ring.scale = Vector3.ONE * (0.35 + 0.65 * progress)
		if _slam_timer < 0.0:
			_slam_ring.visible = false
			_slam_cooldown = 5.5
			AudioManager.play_sfx_3d("shield_bash", _ogre.global_position, -1.0)
			CombatVFX.burst(_ogre, Vector3(0, 0.35, 0),
				Color(1.0, 0.5, 0.18), 36, 3.6)
			var dist := player.global_position.distance_to(
				_ogre.global_position)
			if dist <= 4.3 and not ProgressManager.is_safe_position(
					player.global_position):
				var combat: Node = player.get_node_or_null(
					"XROrigin3D/XRCamera3D/Combat")
				if combat != null and combat.has_method("take_damage"):
					combat.take_damage(22.0)
		return
	# Trigger: aggroed (CHASE=2 / ATTACK=3), close, not Chill-passive.
	var state := int(_ogre.get("state"))
	var provoked := bool(_ogre.get("provoked"))
	if _slam_cooldown <= 0.0 and state in [2, 3] \
			and (provoked or not GameState.is_chill()) \
			and player.global_position.distance_to(_ogre.global_position) < 4.8 \
			and not ProgressManager.is_safe_position(player.global_position):
		_slam_timer = 0.75
		_slam_ring.visible = true
		AudioManager.play_sfx_3d("brute_growl", _ogre.global_position, -3.0)


# ------------------------------------------------------------------
# Demon hover / strafe / fireball AI
# ------------------------------------------------------------------

func _update_demon(delta: float) -> void:
	if _demon == null or not is_instance_valid(_demon) or _demon.dead:
		return
	# Wing flap + hover bob always (silhouette against the moon).
	var flap := sin(_time * 6.2) * 0.62
	if _demon_wings.size() == 2 and _demon_wings[0] != null:
		(_demon_wings[0] as Node3D).rotation.z = -flap - 0.12
		(_demon_wings[1] as Node3D).rotation.z = flap + 0.12
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var to_player := player.global_position - _demon.global_position
	var dist := to_player.length()
	var aggro := dist < 26.0 and (_demon.provoked or not GameState.is_chill()) \
		and not ProgressManager.is_safe_position(player.global_position) \
		and GameState.session_started
	var target := DEMON_HOME + Vector3(sin(_time * 0.4) * 2.5,
		sin(_time * 1.6) * 0.45, cos(_time * 0.33) * 2.5)
	if aggro:
		# Strafe-orbit the player at casting range, hovering high.
		var orbit := _time * 0.45
		target = player.global_position + Vector3(cos(orbit) * 11.0,
			4.6 + sin(_time * 1.9) * 0.7, sin(orbit) * 11.0)
		_demon_cast_timer -= delta
		if _demon_telegraph < 0.0 and _demon_cast_timer <= 0.0:
			_demon_telegraph = 0.65
			AudioManager.play_sfx_3d("imp_growl", _demon.global_position, -7.0)
		if _demon_telegraph >= 0.0:
			_demon_telegraph -= delta
			if _demon_orb != null:
				var s := 1.0 + (0.65 - _demon_telegraph) * 2.4
				_demon_orb.scale = Vector3.ONE * s
			if _demon_telegraph < 0.0:
				_cast_fireball(player)
				_demon_cast_timer = _rng.randf_range(2.8, 3.8)
				if _demon_orb != null:
					_demon_orb.scale = Vector3.ONE
	else:
		_demon_telegraph = -1.0
		if _demon_orb != null:
			_demon_orb.scale = Vector3.ONE
	# Smooth hover movement (no gravity, no floor stick).
	_demon.global_position = _demon.global_position.lerp(target,
		clampf(delta * 1.15, 0.0, 1.0))
	var look := player.global_position if aggro else DEMON_HOME + Vector3(6, 0, 10)
	var dir := look - _demon.global_position
	if dir.length() > 0.5:
		_demon.rotation.y = lerp_angle(_demon.rotation.y,
			atan2(-dir.x, -dir.z), delta * 3.5)
	# Nameplate fade like other enemies.
	var plate := _demon.get_node_or_null("NameLabel") as Label3D
	if plate != null:
		Nameplate.update(plate, player.global_position,
			_demon.hp < _demon.max_hp)


func _cast_fireball(player: Node3D) -> void:
	if _fireballs.size() >= 4:
		return
	var ball := Node3D.new()
	ball.name = "DemonFireball"
	add_child(ball)
	ball.global_position = _demon.global_position + Vector3(0, 0.55, 0)
	var core := _sphere(ball, "Core", Vector3.ZERO, 0.34,
		_flat(Color(1.0, 0.52, 0.14), 3.0), Vector3.ONE, 90.0)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sphere(ball, "Heart", Vector3.ZERO, 0.19,
		_flat(Color(1.0, 0.88, 0.45), 3.4), Vector3.ONE, 90.0)
	var aim := (player.global_position + Vector3(0, 1.25, 0)
		- ball.global_position).normalized()
	_fireballs.append([ball, aim * 13.5, 4.0])
	AudioManager.play_sfx_3d("fire_blade", ball.global_position, -6.0)


func _update_fireballs(delta: float) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	for i in range(_fireballs.size() - 1, -1, -1):
		var entry: Array = _fireballs[i]
		var ball := entry[0] as Node3D
		if not is_instance_valid(ball):
			_fireballs.remove_at(i)
			continue
		ball.global_position += (entry[1] as Vector3) * delta
		ball.scale = Vector3.ONE * (1.0 + sin(_time * 18.0 + i) * 0.14)
		entry[2] = float(entry[2]) - delta
		var hit := false
		if player != null and ball.global_position.distance_to(
				player.global_position + Vector3(0, 1.2, 0)) < 1.15:
			hit = true
			if not ProgressManager.is_safe_position(player.global_position):
				var combat: Node = player.get_node_or_null(
					"XROrigin3D/XRCamera3D/Combat")
				if combat != null and combat.has_method("take_damage"):
					combat.take_damage(16.0)
		if hit or float(entry[2]) <= 0.0 or ball.global_position.y < 0.15:
			CombatVFX.burst(ball, Vector3.ZERO, Color(1.0, 0.55, 0.18), 16, 1.8)
			ball.queue_free()
			_fireballs.remove_at(i)


# ------------------------------------------------------------------
# Builders — organic proportions, locomotion-friendly pivot names
# (LegL/LegR/ArmL/ArmR/TorsoPivot/Head) so EnemyAI gait animates.
# ------------------------------------------------------------------

static func _flat(color: Color, emission: float = 0.0) -> Material:
	# Desaturate/darken like the character palette: organic matte
	# hide/bone, never glossy saturated plastic. Glow stays glow.
	if emission <= 0.0:
		var grey := (color.r + color.g + color.b) / 3.0
		color = Color(lerpf(color.r, grey, 0.3), lerpf(color.g, grey, 0.3),
			lerpf(color.b, grey, 0.3)) * 0.88
		color.a = 1.0
	return PixelMaterials.flat(color, emission)


static func _sphere(parent: Node, node_name: String, pos: Vector3,
		radius: float, mat: Material, scl: Vector3 = Vector3.ONE,
		vis_end: float = 110.0) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 8
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scl
	mi.visibility_range_end = vis_end
	mi.visibility_range_end_margin = 10.0
	parent.add_child(mi)
	return mi


static func _capsule(parent: Node, node_name: String, pos: Vector3,
		radius: float, height: float, mat: Material,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 5
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.visibility_range_end = 110.0
	mi.visibility_range_end_margin = 10.0
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node, node_name: String, pos: Vector3,
		top_r: float, bottom_r: float, height: float, mat: Material,
		rot: Vector3 = Vector3.ZERO, segments: int = 12) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_r
	mesh.bottom_radius = bottom_r
	mesh.height = height
	mesh.radial_segments = segments
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.visibility_range_end = 110.0
	mi.visibility_range_end_margin = 10.0
	parent.add_child(mi)
	return mi


static func _torus(parent: Node, node_name: String, pos: Vector3,
		inner: float, outer: float, mat: Material,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 16
	mesh.ring_segments = 8
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.visibility_range_end = 110.0
	parent.add_child(mi)
	return mi


static func _pivot(parent: Node, node_name: String, pos: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = pos
	parent.add_child(pivot)
	return pivot


## Muscular horned green ogre, ~3.4 m, fire-wreathed right fist.
static func build_ogre(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var skin := _flat(Color(0.34, 0.46, 0.28))
	var skin_dark := _flat(Color(0.26, 0.42, 0.19))
	var belly := _flat(Color(0.55, 0.58, 0.4))
	var leather := _flat(Color(0.34, 0.22, 0.13))
	var iron := _flat(Color(0.30, 0.31, 0.36))
	var bone := _flat(Color(0.88, 0.84, 0.70))
	# Legs: massive thighs, calves, broad feet (hip pivots y=1.42).
	for side in [-1.0, 1.0]:
		var leg := _pivot(root, "LegL" if side < 0 else "LegR",
			Vector3(side * 0.42, 1.42, 0))
		_capsule(leg, "Thigh", Vector3(0, -0.42, 0), 0.34, 1.05, skin)
		_capsule(leg, "Shin", Vector3(0, -1.02, 0.03), 0.26, 0.85, skin_dark)
		_sphere(leg, "Foot", Vector3(0, -1.36, -0.16), 0.30, skin_dark,
			Vector3(1.0, 0.45, 1.55))
		for toe in 3:
			_sphere(leg, "Toe", Vector3(-0.17 + toe * 0.17, -1.40, -0.55),
				0.085, bone, Vector3(1, 0.7, 1.3))
		_torus(leg, "AnkleWrap", Vector3(0, -1.22, 0), 0.24, 0.32, leather,
			Vector3(deg_to_rad(90), 0, 0))
	var torso := _pivot(root, "TorsoPivot", Vector3(0, 1.42, 0))
	# Loincloth skirt + belt with skull buckle.
	_cyl(torso, "Loincloth", Vector3(0, 0.02, 0), 0.72, 0.92, 0.72, leather,
		Vector3.ZERO, 16)
	_torus(torso, "Belt", Vector3(0, 0.34, 0), 0.70, 0.84, _flat(
		Color(0.22, 0.14, 0.08)), Vector3(deg_to_rad(90), 0, 0))
	_sphere(torso, "BeltSkull", Vector3(0, 0.34, -0.82), 0.20, bone,
		Vector3(0.9, 1.05, 0.7))
	# Belly + huge chest/pecs + traps.
	_sphere(torso, "Belly", Vector3(0, 0.62, -0.10), 0.74, belly,
		Vector3(1.05, 0.95, 0.92))
	_sphere(torso, "Chest", Vector3(0, 1.22, -0.04), 0.86, skin,
		Vector3(1.28, 0.92, 0.88))
	for side in [-1.0, 1.0]:
		_sphere(torso, "Pec", Vector3(side * 0.48, 1.30, -0.62), 0.42, skin,
			Vector3(1.05, 0.85, 0.62))
		_sphere(torso, "Trap", Vector3(side * 0.62, 1.62, 0.18), 0.46,
			skin_dark, Vector3(1.1, 0.7, 0.9))
	# Iron pauldron (left) + chest strap.
	_sphere(torso, "Pauldron", Vector3(-1.08, 1.62, 0), 0.55, iron,
		Vector3(1.05, 0.72, 1.05))
	for i in 4:
		_cyl(torso, "PauldronSpike",
			Vector3(-1.08 + sin(i * 1.7) * 0.36, 1.98, cos(i * 1.7) * 0.36),
			0.01, 0.07, 0.34, bone, Vector3.ZERO, 7)
	var strap := _torus(torso, "ChestStrap", Vector3(0, 1.05, 0), 0.86, 0.97,
		leather, Vector3(deg_to_rad(90), 0, deg_to_rad(24)))
	strap.scale = Vector3(1.12, 1.0, 0.9)
	# Arms: delts, biceps, forearms, fists (shoulder pivots).
	for side in [-1.0, 1.0]:
		var arm := _pivot(torso, "ArmL" if side < 0 else "ArmR",
			Vector3(side * 1.12, 1.48, 0))
		arm.rotation.z = side * deg_to_rad(13)
		_sphere(arm, "Delt", Vector3(side * 0.10, -0.12, 0), 0.47, skin,
			Vector3(1, 1.12, 1))
		_capsule(arm, "Bicep", Vector3(side * 0.16, -0.62, -0.05), 0.36,
			0.95, skin)
		_capsule(arm, "Forearm", Vector3(side * 0.20, -1.28, -0.10), 0.31,
			0.90, skin_dark)
		_torus(arm, "WristWrap", Vector3(side * 0.21, -1.62, -0.12), 0.27,
			0.35, leather, Vector3(deg_to_rad(90), 0, 0))
		_sphere(arm, "Fist", Vector3(side * 0.22, -1.92, -0.14), 0.37,
			skin_dark, Vector3(1.0, 0.92, 1.08))
		for finger in 4:
			_sphere(arm, "Knuckle",
				Vector3(side * 0.22 - 0.20 + finger * 0.135, -2.08, -0.38),
				0.095, skin)
		if side > 0:
			# FIRE HAND: layered flame spheres + light + embers.
			var flame_mat := _flat(Color(1.0, 0.50, 0.13), 2.8)
			var flame_core := _flat(Color(1.0, 0.85, 0.40), 3.2)
			_sphere(arm, "FistFlame", Vector3(0.22, -1.95, -0.16), 0.52,
				flame_mat, Vector3(1, 1.25, 1))
			_sphere(arm, "FistFlame", Vector3(0.22, -2.25, -0.16), 0.34,
				flame_core, Vector3(1, 1.4, 1))
			_sphere(arm, "FistFlame", Vector3(0.10, -1.70, -0.30), 0.26,
				flame_mat, Vector3(1, 1.5, 1))
			var light := OmniLight3D.new()
			light.position = Vector3(0.22, -2.0, -0.2)
			light.light_color = Color(1.0, 0.55, 0.20)
			light.light_energy = 1.7
			light.omni_range = 9.0
			light.shadow_enabled = false
			light.set_meta("tier", 2)
			light.add_to_group("quality_lights")
			arm.add_child(light)
	# Head: heavy jaw, brow, tusks, horns, glowing amber eyes.
	var head := _pivot(torso, "HeadPivot", Vector3(0, 1.78, -0.05))
	_sphere(head, "Head", Vector3(0, 0.34, 0), 0.46, skin,
		Vector3(0.98, 1.02, 0.95))
	_sphere(head, "Jaw", Vector3(0, 0.02, -0.20), 0.36, skin_dark,
		Vector3(1.02, 0.72, 0.95))
	_sphere(head, "Brow", Vector3(0, 0.52, -0.34), 0.30, skin_dark,
		Vector3(1.35, 0.5, 0.7))
	_sphere(head, "Nose", Vector3(0, 0.30, -0.46), 0.14, skin_dark,
		Vector3(1.1, 0.85, 0.8))
	for side in [-1.0, 1.0]:
		_sphere(head, "EyeL" if side < 0 else "EyeR",
			Vector3(side * 0.19, 0.42, -0.42), 0.075,
			_flat(Color(1.0, 0.62, 0.10), 3.0))
		_cyl(head, "Tusk", Vector3(side * 0.24, 0.10, -0.44), 0.015, 0.065,
			0.42, bone, Vector3(deg_to_rad(-10), 0, side * deg_to_rad(-8)), 8)
		_cyl(head, "Horn", Vector3(side * 0.52, 0.72, 0.10), 0.02, 0.13,
			0.95, bone, Vector3(deg_to_rad(18), 0, side * deg_to_rad(52)), 9)
		_cyl(head, "Ear", Vector3(side * 0.50, 0.36, 0.02), 0.01, 0.10,
			0.5, skin_dark, Vector3(0, 0, side * deg_to_rad(105)), 8)
	# Mohawk ridge.
	for i in 5:
		_cyl(head, "Mohawk", Vector3(0, 0.78 - absf(i - 2) * 0.05,
			-0.28 + i * 0.17), 0.01, 0.09, 0.42 - absf(i - 2) * 0.06,
			_flat(Color(0.55, 0.16, 0.10)), Vector3(deg_to_rad(-14), 0, 0), 7)
	return root


## Winged floating demon: lean muscular torso, membrane wings,
## horns, tail, cast orb in the raised right hand.
static func build_demon(parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "Visuals"
	parent.add_child(root)
	var skin := _flat(Color(0.46, 0.24, 0.24))
	var skin_dark := _flat(Color(0.36, 0.13, 0.20))
	var membrane := StandardMaterial3D.new()
	membrane.albedo_color = Color(0.24, 0.14, 0.26, 0.92)
	membrane.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	membrane.cull_mode = BaseMaterial3D.CULL_DISABLED
	membrane.emission_enabled = true
	membrane.emission = Color(0.45, 0.14, 0.62)
	membrane.emission_energy_multiplier = 0.55
	var bone := _flat(Color(0.86, 0.80, 0.66))
	# Torso tapering to a hovering tail instead of legs.
	_sphere(root, "Chest", Vector3(0, 0.62, 0), 0.52, skin,
		Vector3(1.22, 1.0, 0.82))
	_sphere(root, "Abs", Vector3(0, 0.08, -0.05), 0.38, skin_dark,
		Vector3(0.95, 1.1, 0.78))
	_capsule(root, "TailBase", Vector3(0, -0.55, 0.16), 0.24, 0.95, skin_dark,
		Vector3(deg_to_rad(24), 0, 0))
	_capsule(root, "TailTip", Vector3(0, -1.15, 0.55), 0.13, 0.95, skin_dark,
		Vector3(deg_to_rad(52), 0, 0))
	_cyl(root, "TailSpade", Vector3(0, -1.42, 0.95), 0.02, 0.20, 0.5,
		_flat(Color(0.72, 0.25, 0.95), 1.4), Vector3(deg_to_rad(120), 0, 0), 4)
	for side in [-1.0, 1.0]:
		_sphere(root, "Pec", Vector3(side * 0.28, 0.72, -0.36), 0.27, skin,
			Vector3(1.05, 0.85, 0.6))
	# Arms: left clawed down, right raised holding the cast orb.
	for side in [-1.0, 1.0]:
		var arm := _pivot(root, "ArmL" if side < 0 else "ArmR",
			Vector3(side * 0.62, 0.88, 0))
		if side > 0:
			arm.rotation = Vector3(deg_to_rad(-128), 0, deg_to_rad(-24))
		else:
			arm.rotation.z = side * deg_to_rad(18)
		_capsule(arm, "UpperArm", Vector3(side * 0.08, -0.34, 0), 0.19, 0.72,
			skin)
		_capsule(arm, "Forearm", Vector3(side * 0.12, -0.82, -0.04), 0.16,
			0.68, skin_dark)
		_sphere(arm, "Hand", Vector3(side * 0.14, -1.22, -0.06), 0.19, skin_dark)
		for claw in 3:
			_cyl(arm, "Claw",
				Vector3(side * 0.14 - 0.11 + claw * 0.11, -1.44, -0.10),
				0.005, 0.035, 0.30, bone, Vector3(deg_to_rad(-16), 0, 0), 6)
	# Cast orb above the raised hand (telegraph grows this).
	var orb := _sphere(root, "CastOrb", Vector3(1.05, 1.78, -0.55), 0.21,
		_flat(Color(1.0, 0.55, 0.16), 3.0))
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Head: horns, glowing eyes, fanged grin.
	_sphere(root, "Head", Vector3(0, 1.32, -0.02), 0.34, skin,
		Vector3(0.92, 1.08, 0.95))
	_sphere(root, "Jaw", Vector3(0, 1.08, -0.14), 0.24, skin_dark,
		Vector3(0.95, 0.7, 0.9))
	for side in [-1.0, 1.0]:
		_sphere(root, "EyeL" if side < 0 else "EyeR",
			Vector3(side * 0.13, 1.40, -0.31), 0.06,
			_flat(Color(1.0, 0.30, 0.12), 3.2))
		_cyl(root, "Horn", Vector3(side * 0.34, 1.72, 0.08), 0.01, 0.09,
			0.85, bone, Vector3(deg_to_rad(30), 0, side * deg_to_rad(38)), 8)
		_cyl(root, "Fang", Vector3(side * 0.12, 1.12, -0.34), 0.04, 0.005,
			0.20, bone, Vector3.ZERO, 6)
		_cyl(root, "Ear", Vector3(side * 0.36, 1.34, 0.02), 0.005, 0.07,
			0.42, skin_dark, Vector3(0, 0, side * deg_to_rad(100)), 7)
	# Wings: finger bones + scalloped membrane (triangle fan mesh).
	for side in [-1.0, 1.0]:
		var wing := _pivot(root, "WingL" if side < 0 else "WingR",
			Vector3(side * 0.38, 0.92, 0.28))
		wing.rotation.y = side * deg_to_rad(-16)
		var joints := [Vector3.ZERO, Vector3(side * 1.15, 0.72, 0.18),
			Vector3(side * 2.25, 0.95, 0.42), Vector3(side * 3.05, 0.55, 0.72)]
		for i in joints.size() - 1:
			var a: Vector3 = joints[i]
			var b: Vector3 = joints[i + 1]
			var bone_seg := _capsule(wing, "WingBone", (a + b) * 0.5, 0.07,
				a.distance_to(b) + 0.1, skin_dark)
			bone_seg.look_at_from_position((a + b) * 0.5, b, Vector3.UP)
			bone_seg.rotate_object_local(Vector3.RIGHT, deg_to_rad(90))
		_cyl(wing, "WingClaw", joints[1] + Vector3(0, 0.16, 0), 0.01, 0.05,
			0.36, bone, Vector3(0, 0, side * deg_to_rad(-24)), 7)
		# Membrane fan from shoulder through scalloped trailing edge.
		var verts := PackedVector3Array()
		var edge := [Vector3(side * 3.05, 0.55, 0.72),
			Vector3(side * 2.55, -0.28, 0.78), Vector3(side * 1.95, 0.02, 0.72),
			Vector3(side * 1.35, -0.52, 0.62), Vector3(side * 0.75, -0.18, 0.5),
			Vector3(side * 0.22, -0.72, 0.34)]
		var anchor := Vector3(side * 0.55, 0.34, 0.10)
		for i in edge.size() - 1:
			verts.append(anchor)
			verts.append(edge[i])
			verts.append(edge[i + 1])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		var normals := PackedVector3Array()
		for i in verts.size():
			normals.append(Vector3(0, 0, -1))
		arrays[Mesh.ARRAY_NORMAL] = normals
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, membrane)
		var mi := MeshInstance3D.new()
		mi.name = "WingMembrane"
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 130.0
		wing.add_child(mi)
	return root


## Goblin variant: base goblin + red war paint, plume, pauldron.
static func build_goblin_variant(parent: Node) -> Node3D:
	var root := CharacterVisuals.build_enemy_type(parent, "goblin")
	var paint := _flat(Color(0.52, 0.2, 0.15))
	var head := _find_named(root, "Head")
	if head != null:
		var hp := (head as Node3D).position
		_sphere(root, "WarPaint", hp + Vector3(0, 0.10, -0.20), 0.20, paint,
			Vector3(1.25, 0.38, 0.55))
		for i in 3:
			_cyl(root, "Plume", hp + Vector3(0, 0.34, -0.10 + i * 0.13),
				0.01, 0.055, 0.42, paint, Vector3(deg_to_rad(-22), 0, 0), 7)
	var torso := root.get_node_or_null("TorsoPivot")
	if torso != null:
		_sphere(torso, "RustedPauldron", Vector3(-0.42, 0.62, 0), 0.26,
			_flat(Color(0.48, 0.32, 0.20)), Vector3(1.05, 0.7, 1.05))
	return root


## Skeleton variant: base skeleton + cracked helm, glowing chest rune.
static func build_skeleton_variant(parent: Node) -> Node3D:
	var root := CharacterVisuals.build_enemy_type(parent, "skeleton")
	var head := _find_named(root, "Head")
	if head == null:
		head = _find_named(root, "Skull")
	if head != null:
		var hp := (head as Node3D).position
		_sphere(root, "CrackedHelm", hp + Vector3(0.05, 0.13, 0.03), 0.30,
			_flat(Color(0.34, 0.35, 0.40)), Vector3(1.0, 0.78, 1.0))
		_cyl(root, "HelmHorn", hp + Vector3(-0.34, 0.22, 0), 0.01, 0.05,
			0.4, _flat(Color(0.86, 0.80, 0.66)),
			Vector3(0, 0, deg_to_rad(72)), 7)
	var torso := root.get_node_or_null("TorsoPivot")
	if torso != null:
		var rune := _torus(torso, "ChestRune", Vector3(0, 0.42, -0.30),
			0.13, 0.19, _flat(Color(0.45, 0.85, 1.0), 2.4))
		rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root


static func _find_named(node: Node, target: String) -> Node:
	if node.name == target:
		return node
	for child in node.get_children():
		var found := _find_named(child, target)
		if found != null:
			return found
	return null


static func _find_all_named(node: Node, target: String) -> Array:
	var found: Array = []
	if node.name == target:
		found.append(node)
	for child in node.get_children():
		found.append_array(_find_all_named(child, target))
	return found
