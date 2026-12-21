extends Node3D
# No class_name: main.gd loads this by path (fortress_builder
# pattern) so a stale global class cache can never break boot.
## LivingWorldBuilder — v0.4.0 living world systems.
##
## Geography added (all Y=0 flat, foundations sunk below grade):
##   Adventurers' Guild HQ  centre (30, 0, 40), footprint
##     x[22,38] z[34,46], door in the WEST wall facing the
##     capital road (gate wall ends x=23, z=24; watchtower
##     (34,70); goblin camp (58,38) is 20 m east of the hall).
##   Dragon's Cavern        centre (262, 0, -40), mouth opens
##     west at x~248. East of the mountain ring ([145,-45] and
##     [140,45], footprint ~42 m): the trail threads the pass
##     at (142,0), >=45 m from both mountain centres, then runs
##     (170,-2) -> (205,-14) -> (235,-30) -> cavern mouth.
##     New eastern ground slab x[120,310] z[-135,55] top Y=0
##     (scene ground only spans x[-130,130]); boundary cliffs
##     close the slab edges so nobody falls off the world.
##   Haunted forests        east (185,-38) r45 around the trail,
##     west (-92,58) r30. Dense pines (MultiMesh scatter),
##     dead oaks, boulders, ruins, glowing mushrooms, drifting
##     fog wisps (local only; environment fog stays day/night's).
##   Spawns                 shadow wolves / skeleton raiders /
##     goblin nests, every one >=50 m from every settlement
##     centre (asserted in _spawn_enemy). EnemyAI is already
##     mode-aware (verified: passive in Chill unless provoked,
##     de-aggros on toggle, never chases into safe zones), so
##     Chill stays peaceful with no extra code.
##   Caravans               2, group "merchant_caravans":
##     Emberford -> Willowmere -> capital gate road, and
##     capital -> meadow -> fortress gate road. Night: park at
##     the nearest campfire waypoint, lantern lit.
##   Adventurers            4 roaming AI (group "adventurers")
##     who fight monsters in Mission Mode, retreat to a
##     campfire at night / low HP, wave in Chill.
##   Guild                  registration Rank F, parchment ID
##     card (pause + BAG buttons injected at runtime, guild
##     desk), bounty contracts, rank F..S. Kills/bosses/
##     bounties auto-tracked from enemy "died" signals (incl.
##     late night spawns via node_added). Persisted to
##     user://guild.json on SaveSystem save/load + every change;
##     bool flags (guild_registered / dragon_defeated) also go
##     through GameState so the normal save carries them.
##
## Hooked from main.gd right after FortressBuilder, i.e. BEFORE
## main connects enemy died/damaged signals and before
## PerfManager/Settings quality passes, so new enemies get
## mission/loot/damage-number wiring and new lights register in
## "quality_lights" (tier 1/2) like every other builder's.
## Culling: scatter/decor visibility ranges set explicitly;
## dragon/guild/cavern meshes get long ranges, wisps short.

const GUILD_POS := Vector3(30, 0, 40)
const CAVERN_POS := Vector3(262, 0, -40)
const DRAGON_POS := Vector3(268, 0, -40)
const SETTLEMENTS: Array = [
	Vector3(0, 0, 150), Vector3(-27, 0, 82), Vector3(48, 0, 88),
	Vector3(-58, 0, 18), Vector3(-8, 0, 4),
]
const RANKS: Array = ["F", "E", "D", "C", "B", "A", "S"]
const RANK_XP: Array = [0, 40, 100, 200, 350, 550, 800]
const BOUNTIES: Array = [
	{"id": "goblins", "type": "goblin", "name": "Goblin Menace",
		"count": 5, "gold": 100, "rank_xp": 35},
	{"id": "wolves", "type": "shadow_wolf", "name": "Shadow Wolves",
		"count": 3, "gold": 130, "rank_xp": 45},
	{"id": "raiders", "type": "skeleton", "name": "Skeleton Raiders",
		"count": 4, "gold": 160, "rank_xp": 55},
	{"id": "dragon", "type": "dragon", "name": "The Cavern Dragon",
		"count": 1, "gold": 1000, "rank_xp": 300},
]
const CAMPFIRE_SPOTS: Array = [
	Vector3(5, 0, 154), Vector3(-24, 0, 86), Vector3(9, 0, 11),
	Vector3(4, 0, -20), Vector3(34, 0, 37), # last = guild tavern
]
const GUILD_SAVE_PATH := "user://guild.json"


## USE target that forwards to the builder (desk, board, cart).
class Proxy:
	extends StaticBody3D
	var prompt: String = "Interact"
	var action_id: String = ""
	var owner_ref: Node = null

	func get_interact_prompt() -> String:
		return prompt

	func interact(_player: Node3D) -> void:
		if owner_ref != null and owner_ref.has_method("_on_proxy"):
			owner_ref.call("_on_proxy", action_id)


## Dragon body: melee/projectiles find take_damage on the body;
## all logic lives in the builder (single-file system).
class DragonBody:
	extends CharacterBody3D
	signal died(enemy: Node)
	signal damaged(enemy: Node, amount: float, crit: bool)
	var enemy_type: String = "dragon"
	var display_name: String = "Vexalor, the Cavern Dragon"
	var max_hp: float = 1600.0
	var hp: float = 1600.0
	var provoked: bool = false
	var owner_ref: Node = null

	func take_damage(amount: float, _stun: float = 0.0,
			crit: bool = false) -> void:
		if owner_ref != null:
			owner_ref.call("_dragon_take_damage", amount, crit)


var art: ArtBuilder
var _main: Node3D
var _rng := RandomNumberGenerator.new()
var _time: float = 0.0
var _darkness: float = 0.0
var _dark_timer: float = 0.0

# Dragon state.
var _dragon: DragonBody
var _dragon_visuals: Node3D
var _dragon_head: Node3D
var _dragon_wing_l: Node3D
var _dragon_wing_r: Node3D
var _dragon_eyes: Array = []
var _dragon_bar: HealthBar3D
var _dragon_state: String = "sleep" # sleep|idle|telegraph|breath|dead
var _dragon_timer: float = 0.0
var _dragon_breath_tick: float = 0.0
var _telegraph: MeshInstance3D
var _breath_particles: GPUParticles3D
var _breath_light: OmniLight3D
var _flyer: Node3D
var _flyer_wing_l: Node3D
var _flyer_wing_r: Node3D

var _wisps: Array = [] # [node, base_pos, phase]
var _wolves: Array = [] # enemy nodes, for gait bob
var _caravans: Array = [] # dicts, see _build_caravans
var _adventurers: Array = [] # dicts, see _build_adventurers

# Guild state (persisted, see _save_guild).
var guild: Dictionary = {
	"registered": false, "rank_xp": 0, "kills": 0, "bosses": 0,
	"bounties_done": 0, "active_bounty": "", "bounty_progress": 0,
	"dragon_defeated": false,
}

# UI (one CanvasLayer, panels rebuilt per mode like shop_menu).
var _ui: CanvasLayer
var _panel: PanelContainer
var _rows: VBoxContainer
var _title_label: Label
var _gold_label: Label
var _message_label: Label
var _ui_mode: String = ""
var _merchant_name: String = ""


func _ready() -> void:
	add_to_group("living_world")
	# Track kills from enemies spawned later (night waves).
	get_tree().node_added.connect(_on_node_added)


func setup(main: Node3D, art_builder: ArtBuilder) -> void:
	art = art_builder
	_main = main
	_rng.seed = 20261222
	_load_guild()
	_clear_trees(Rect2(19, 31, 22, 18)) # guild plot + west path
	_build_east_ground_and_trail()
	_build_haunted_forest(Vector3(185, 0, -38), 45.0, 64, "East")
	_build_haunted_forest(Vector3(-92, 0, 58), 30.0, 42, "West")
	_build_cavern()
	_build_dragon()
	_build_flyer()
	_spawn_wildlife()
	_build_guild_hall()
	_build_caravans()
	_build_adventurers()
	_build_ui()
	_track_existing_enemies()
	SaveSystem.game_saved.connect(_save_guild)
	SaveSystem.game_loaded.connect(_load_guild)
	_inject_menu_buttons.call_deferred()


# ------------------------------------------------------------------
# Small helpers
# ------------------------------------------------------------------

func _toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(text)


func _player() -> Node3D:
	return get_tree().get_first_node_in_group("player") as Node3D


## Walkable Y: analytic terrain + the north bridge arc, so road
## actors (caravans/adventurers) ride the bridge instead of
## clipping through it. East slab / guild / cavern are flat Y=0.
func _ground_y(pos: Vector3) -> float:
	var y := OpenWorldBuilder.ground_height_at(pos)
	if absf(pos.x) < 3.2 and pos.z > 51.0 and pos.z < 65.0:
		y = maxf(y, 0.95 * sin(PI * (pos.z - 51.0) / 14.0))
	return y


func _far_from_settlements(pos: Vector3, min_dist: float = 50.0) -> bool:
	for center in SETTLEMENTS:
		var c: Vector3 = center
		if Vector2(pos.x - c.x, pos.z - c.z).length() < min_dist:
			return false
	return true


## Remove scattered trees that landed on a building plot (the
## open-world scatter ran before us and knows no guild).
func _clear_trees(rect: Rect2) -> void:
	var doomed: Array = []
	_collect_trees(_main, rect, doomed)
	for node in doomed:
		if is_instance_valid(node) and node.get_parent() != null:
			node.get_parent().remove_child(node)
			node.queue_free()


func _collect_trees(node: Node, rect: Rect2, out: Array) -> void:
	for child in node.get_children():
		if child is Node3D and child.name in ["DarkOakTree",
				"PineTrunk", "PineCanopy", "PineCanopyTop",
				"PineTrunkBody"]:
			var p: Vector3 = (child as Node3D).global_position
			if rect.has_point(Vector2(p.x, p.z)):
				out.append(child)
				continue
		_collect_trees(child, rect, out)


func _proxy(parent: Node, node_name: String, pos: Vector3,
		size: Vector3, prompt: String, action_id: String) -> Proxy:
	var body := Proxy.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	body.prompt = prompt
	body.action_id = action_id
	body.owner_ref = self
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)
	return body


func _on_proxy(action_id: String) -> void:
	if action_id.begins_with("merchant:"):
		open_merchant(action_id.trim_prefix("merchant:"))
	elif action_id == "guild_desk" or action_id == "bounty_board":
		open_guild()
	elif action_id == "id_card":
		open_id_card()


func _darkness_now() -> float:
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle != null and cycle.has_method("darkness_factor"):
		return float(cycle.darkness_factor())
	return 0.0


# ------------------------------------------------------------------
# Expanded outer world: eastern ground, trail, cavern
# ------------------------------------------------------------------

func _build_east_ground_and_trail() -> void:
	var world := Node3D.new()
	world.name = "EastWilds"
	add_child(world)
	# Ground slab top exactly Y=0, overlapping the scene ground
	# (x<=130) so there is no seam or step at the join.
	var ground := art._box(world, "EastGround", Vector3(215, -0.5, -40),
		Vector3(190, 1, 190),
		art._mat("grass", Vector3(60, 60, 1), Color(0.52, 0.62, 0.48)),
		true, Vector3.ZERO, false)
	ground.visibility_range_end = 300.0
	# Boundary cliffs on the slab edges (east/north/south) plus
	# backdrop peaks; the west edge meets the old world.
	var rock := art._mat("rock", Vector3(10, 6, 1), Color(0.46, 0.5, 0.62))
	for data in [[306, -40, 8, 190], [215, -131, 190, 8],
			[215, 51, 190, 8]]:
		var cliff := art._box(world, "BoundaryCliff",
			Vector3(data[0], 7.0, data[1]),
			Vector3(data[2], 16, data[3]), rock, true)
		cliff.visibility_range_end = 300.0
	art._mountain(world, Vector3(292, 0, -112), 34, 46)
	art._mountain(world, Vector3(294, 0, 34), 32, 42)
	art._mountain(world, Vector3(226, 0, -124), 36, 48)
	# Trail: capital-woods camp -> mountain pass -> cavern mouth.
	var trail := [Vector3(56, 0, 38), Vector3(78, 0, 28),
		Vector3(100, 0, 16), Vector3(120, 0, 6), Vector3(142, 0, 0),
		Vector3(168, 0, -2), Vector3(196, 0, -12),
		Vector3(222, 0, -24), Vector3(244, 0, -36),
		Vector3(252, 0, -40)]
	var road_mat := art._mat("dirt_road", Vector3(2, 8, 1),
		Color(0.8, 0.72, 0.58))
	for i in trail.size() - 1:
		var a: Vector3 = trail[i]
		var b: Vector3 = trail[i + 1]
		var mid := (a + b) * 0.5
		var seg := art._box(world, "DragonTrail",
			Vector3(mid.x, 0.03, mid.z),
			Vector3(3.4, 0.06, a.distance_to(b) + 1.5), road_mat,
			false, Vector3(0, atan2(-(b.x - a.x), -(b.z - a.z)), 0),
			false)
		seg.visibility_range_end = 130.0
	# Pass signpost where the trail leaves the capital woods.
	art._cyl(world, "TrailSignPost", Vector3(58, 1.25, 34), 0.1, 2.5,
		art._mat("bark", Vector3(1, 2, 1)), -1.0, Vector3.ZERO, 8, true)
	art._box(world, "TrailSignArm", Vector3(58.6, 2.1, 34),
		Vector3(2.6, 0.45, 0.09), art._mat("wood_planks", Vector3(2, 1, 1)))
	art._label(world, "Dragon's Cavern →", Vector3(58.6, 2.1, 33.9),
		Color(1, 0.85, 0.6), 0.007)


func _build_cavern() -> void:
	var cavern := Node3D.new()
	cavern.name = "DragonsCavern"
	cavern.position = CAVERN_POS
	cavern.add_to_group("dragon_cavern")
	add_child(cavern)
	var rock := art._mat("rock", Vector3(8, 6, 1), Color(0.4, 0.42, 0.52))
	var rock_dark := art._mat("rock", Vector3(6, 5, 1),
		Color(0.3, 0.31, 0.4))
	# Cliff shell: back (east) + north + south walls and a roof
	# slab; the west side is the open mouth. Foundations sunk
	# 2 m so nothing floats or reads buried-to-the-roof.
	art._box(cavern, "CavernBack", Vector3(17, 6, 0),
		Vector3(8, 16, 44), rock, true)
	art._box(cavern, "CavernNorth", Vector3(4, 6, -19),
		Vector3(34, 16, 8), rock, true)
	art._box(cavern, "CavernSouth", Vector3(4, 6, 19),
		Vector3(34, 16, 8), rock, true)
	var roof := art._box(cavern, "CavernRoof", Vector3(6, 14.5, 0),
		Vector3(36, 5, 44), rock_dark, true)
	roof.visibility_range_end = 260.0
	# Mouth pillars + lintel framing the entrance (x=-13 local).
	for side in [-1.0, 1.0]:
		art._cyl(cavern, "MouthPillar", Vector3(-13, 5, side * 9.5),
			3.2, 14.0, rock, 2.2, Vector3.ZERO, 9, true)
		art._sphere(cavern, "MouthBoulder",
			Vector3(-16, 1.2, side * 13.5), 2.6, rock_dark,
			Vector3(1.2, 0.8, 1.0))
		art._sphere_collision(cavern, "MouthBoulderBody",
			Vector3(-16, 1.2, side * 13.5), 2.6, Vector3(1.2, 0.8, 1.0))
	art._box(cavern, "MouthLintel", Vector3(-13, 12.6, 0),
		Vector3(6, 4.5, 25), rock, true)
	# Stalactites + interior pillars.
	for i in 9:
		var sx := -6.0 + float(i % 3) * 8.0 + _rng.randf_range(-2, 2)
		var sz := -10.0 + float(i / 3) * 10.0 + _rng.randf_range(-2, 2)
		art._cyl(cavern, "Stalactite", Vector3(sx, 10.4, sz), 0.15,
			_rng.randf_range(2.6, 4.2), rock_dark, 0.85,
			Vector3.ZERO, 7, false, false)
	for px in [-4.0, 8.0]:
		for pz in [-12.0, 12.0]:
			art._cyl(cavern, "CavernPillar", Vector3(px, 6, pz), 1.7,
				12.0, rock_dark, 1.35, Vector3.ZERO, 9, true)
	# Arena floor disc + hoard: gold mound, coins, chest, bones.
	art._cyl(cavern, "ArenaFloor", Vector3(2, 0.04, 0), 15.0, 0.08,
		art._mat("cobble", Vector3(16, 16, 1), Color(0.42, 0.4, 0.46)),
		-1.0, Vector3.ZERO, 24, false, false)
	art._sphere(cavern, "GoldMound", Vector3(11, -0.7, -7), 3.4,
		art._mat("gold", Vector3(6, 3, 1)), Vector3(1.25, 0.55, 1.0),
		false)
	art._sphere(cavern, "GoldMoundSmall", Vector3(9, -0.5, 8), 2.2,
		art._mat("gold", Vector3(5, 3, 1)), Vector3(1.2, 0.5, 1.0),
		false)
	for i in 14:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(4.0, 12.0)
		art._cyl(cavern, "HoardCoin",
			Vector3(4 + cos(a) * r, 0.16, sin(a) * r), 0.32, 0.1,
			art._mat("gold"), -1.0, Vector3.ZERO, 10, false, false)
	art._box(cavern, "HoardChest", Vector3(12.5, 0.55, 3),
		Vector3(1.7, 1.1, 1.1), art._mat("wood_planks", Vector3(2, 1, 1)),
		true)
	art._box(cavern, "HoardChestLid", Vector3(12.5, 1.25, 3),
		Vector3(1.8, 0.35, 1.2), art._mat("gold"))
	for i in 6: # bleached bones of earlier heroes
		var bp := Vector3(_rng.randf_range(-9, 6), 0.14,
			_rng.randf_range(-11, 11))
		art._cyl(cavern, "Bone", bp, 0.09, _rng.randf_range(0.8, 1.5),
			art._flat(Color(0.88, 0.85, 0.76)), -1.0,
			Vector3(deg_to_rad(90), _rng.randf() * TAU, 0), 7,
			false, false)
	# Violet crystals + braziers (tier-1 lights, flicker via art).
	for cp in [Vector3(-10, 0, -13), Vector3(-10, 0, 13),
			Vector3(12, 0, -13)]:
		for j in 3:
			art._cyl(cavern, "CavernCrystal",
				cp + Vector3(j * 0.55 - 0.5, 0.8 + j * 0.35, j * 0.3),
				0.3, 1.7 + j * 0.7, art._flat(Color(0.6, 0.4, 1.0), 1.5),
				0.04, Vector3(deg_to_rad(8 * (j - 1)), 0, 0), 6,
				false, false)
	for side in [-1.0, 1.0]:
		art._cyl(cavern, "Brazier", Vector3(-11, 0.8, side * 6.5), 0.55,
			1.6, art._flat(Color(0.22, 0.2, 0.26)), 0.8,
			Vector3.ZERO, 10, true)
		art._flame(cavern, Vector3(-11, 2.1, side * 6.5), 1.15,
			Color(1.0, 0.5, 0.16))
		art._torch_light(cavern, Vector3(-11, 2.5, side * 6.5),
			Color(1.0, 0.58, 0.28), 1.5, 19.0, 1)
	art._label(cavern, "🐉 Dragon's Cavern", Vector3(-14.5, 9.6, 0),
		Color(1, 0.72, 0.5), 0.011)


# ------------------------------------------------------------------
# Dragon (procedural; assets/models has no dragon model)
# ------------------------------------------------------------------

func _build_dragon() -> void:
	_dragon = DragonBody.new()
	_dragon.name = "CavernDragon"
	_dragon.position = DRAGON_POS
	_dragon.rotation.y = PI * 0.5 # face west, toward the mouth
	_dragon.owner_ref = self
	_dragon.collision_layer = 1
	_dragon.collision_mask = 1
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 1.55
	capsule.height = 4.6
	shape.shape = capsule
	shape.position = Vector3(0, 2.3, 0.4)
	_dragon.add_child(shape)
	add_child(_dragon)
	_dragon.add_to_group("enemies")
	_dragon.add_to_group("dragon")
	_dragon.add_to_group("living_enemies")
	if bool(guild.get("dragon_defeated", false)) \
			or GameState.get_flag("dragon_defeated"):
		_dragon.hp = 0.0
		_dragon_state = "dead"
	_build_dragon_visuals()
	_dragon_bar = HealthBar3D.new()
	_dragon_bar.position = Vector3(0, 7.6, 0)
	_dragon_bar.scale = Vector3(3.4, 2.2, 1)
	_dragon.add_child(_dragon_bar)
	_dragon_bar.set_fraction(maxf(_dragon.hp, 0.0) / _dragon.max_hp)
	_dragon_bar.set_visible_bar(false)
	# Fire-breath telegraph: translucent cone on the ground.
	_telegraph = MeshInstance3D.new()
	_telegraph.name = "BreathTelegraph"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.4
	cone.bottom_radius = 4.6
	cone.height = 17.0
	cone.radial_segments = 14
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(1.0, 0.25, 0.1, 0.3)
	tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone.material = tmat
	_telegraph.mesh = cone
	_telegraph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph.visible = false
	add_child(_telegraph)
	# Breath particles + light, aimed by the AI each tick.
	_breath_particles = GPUParticles3D.new()
	_breath_particles.name = "DragonBreath"
	_breath_particles.amount = 90
	_breath_particles.lifetime = 0.75
	_breath_particles.emitting = false
	_breath_particles.visibility_aabb = AABB(Vector3(-22, -8, -22), Vector3(44, 16, 44))
	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0, -0.12, -1)
	pmat.spread = 13.0
	pmat.initial_velocity_min = 15.0
	pmat.initial_velocity_max = 21.0
	pmat.gravity = Vector3(0, 1.2, 0)
	pmat.scale_min = 0.55
	pmat.scale_max = 1.25
	pmat.color = Color(1.0, 0.45, 0.12, 0.85)
	_breath_particles.process_material = pmat
	var quad := QuadMesh.new()
	quad.size = Vector2(0.85, 0.85)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(1.0, 0.5, 0.15, 0.8)
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	quad.material = qmat
	_breath_particles.draw_pass_1 = quad
	add_child(_breath_particles)
	_breath_light = OmniLight3D.new()
	_breath_light.name = "BreathLight"
	_breath_light.light_color = Color(1.0, 0.45, 0.15)
	_breath_light.light_energy = 0.0
	_breath_light.omni_range = 22.0
	_breath_light.shadow_enabled = false
	_breath_light.add_to_group("quality_lights")
	_breath_light.set_meta("tier", 1)
	add_child(_breath_light)
	if _dragon_state == "dead":
		_dragon_visuals.rotation.z = deg_to_rad(68)
		_dragon_visuals.position.y = -0.6


func _build_dragon_visuals() -> void:
	var root := Node3D.new()
	root.name = "Visuals"
	_dragon.add_child(root)
	_dragon_visuals = root
	var scale_mat := art._mat("rock", Vector3(5, 4, 1),
		Color(0.34, 0.16, 0.3)) # deep violet-black scales
	var belly_mat := art._flat(Color(0.72, 0.6, 0.44))
	var armor_mat := art._mat("castle_stone", Vector3(2, 2, 1),
		Color(0.55, 0.56, 0.62))
	var horn_mat := art._flat(Color(0.85, 0.8, 0.68))
	var membrane := art._flat(Color(0.42, 0.14, 0.3))
	# Body: barrel chest + hips (head toward -Z local).
	art._sphere(root, "DragonBody", Vector3(0, 2.9, 0.6), 2.05,
		scale_mat, Vector3(1.02, 0.95, 1.55))
	art._sphere(root, "DragonChest", Vector3(0, 3.1, -1.7), 1.8,
		scale_mat, Vector3(1.0, 1.0, 1.05))
	art._sphere(root, "DragonBelly", Vector3(0, 2.15, -0.4), 1.7,
		belly_mat, Vector3(0.82, 0.72, 1.5), false)
	for i in 5: # belly plates
		art._box(root, "BellyPlate", Vector3(0, 1.55, -2.2 + i * 1.05),
			Vector3(1.9 - i * 0.12, 0.34, 0.8), armor_mat,
			false, Vector3(deg_to_rad(-8), 0, 0), false)
	# Neck + head on a pivot (sleep lowers it, breath rears it).
	_dragon_head = Node3D.new()
	_dragon_head.name = "DragonHeadPivot"
	_dragon_head.position = Vector3(0, 3.9, -2.9)
	root.add_child(_dragon_head)
	for i in 3:
		art._sphere(_dragon_head, "NeckSeg",
			Vector3(0, 0.35 + i * 0.62, -0.35 - i * 0.62),
			1.05 - i * 0.16, scale_mat, Vector3(0.92, 0.95, 1.05))
	var head := Node3D.new()
	head.name = "DragonHead"
	head.position = Vector3(0, 2.35, -2.35)
	_dragon_head.add_child(head)
	art._sphere(head, "Skull", Vector3(0, 0, 0), 0.92, scale_mat,
		Vector3(0.92, 0.88, 1.2))
	art._box(head, "Snout", Vector3(0, -0.22, -1.25),
		Vector3(1.05, 0.72, 1.5), scale_mat, false,
		Vector3(deg_to_rad(4), 0, 0))
	art._box(head, "Jaw", Vector3(0, -0.72, -1.1),
		Vector3(0.9, 0.34, 1.45), belly_mat, false,
		Vector3(deg_to_rad(-7), 0, 0), false)
	art._box(head, "HeadArmor", Vector3(0, 0.62, 0.15),
		Vector3(1.5, 0.34, 1.7), armor_mat, false,
		Vector3(deg_to_rad(-6), 0, 0))
	for side in [-1.0, 1.0]:
		art._cyl(head, "Horn", Vector3(side * 0.62, 0.75, 0.75), 0.2,
			1.9, horn_mat, 0.03, Vector3(deg_to_rad(58), 0,
			deg_to_rad(side * -14)), 8)
		art._cyl(head, "CheekSpike", Vector3(side * 0.95, -0.1, 0.35),
			0.13, 1.0, horn_mat, 0.02,
			Vector3(0, 0, deg_to_rad(side * 72)), 7, false, false)
		var eye := art._sphere(head, "DragonEye",
			Vector3(side * 0.58, 0.28, -0.72), 0.17,
			art._flat(Color(1.0, 0.55, 0.1), 3.2), Vector3.ONE, false)
		_dragon_eyes.append(eye)
		for t in 4: # fangs
			art._cyl(head, "Fang",
				Vector3(side * (0.28 + t * 0.14), -0.62,
				-0.75 - t * 0.34), 0.07, 0.42, horn_mat, 0.01,
				Vector3(deg_to_rad(180), 0, 0), 6, false, false)
	# Wings on shoulder pivots: arm + two membrane panels.
	for side in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.name = "WingL" if side < 0 else "WingR"
		wing.position = Vector3(side * 1.5, 4.5, -0.7)
		root.add_child(wing)
		if side < 0:
			_dragon_wing_l = wing
		else:
			_dragon_wing_r = wing
		art._cyl(wing, "WingArm", Vector3(side * 2.6, 0.9, 0), 0.3,
			5.6, scale_mat, 0.14, Vector3(0, 0, deg_to_rad(side * 74)),
			8)
		art._cyl(wing, "WingClaw", Vector3(side * 5.3, 1.9, -0.2), 0.13,
			1.1, horn_mat, 0.02, Vector3(deg_to_rad(-40), 0,
			deg_to_rad(side * 30)), 7, false, false)
		var mem1 := art._box(wing, "WingMembrane",
			Vector3(side * 3.4, -0.7, 1.15), Vector3(5.6, 0.09, 3.1),
			membrane, false, Vector3(deg_to_rad(7), 0,
			deg_to_rad(side * -13)), false)
		mem1.visibility_range_end = 200.0
		art._box(wing, "WingMembraneLow",
			Vector3(side * 2.2, -1.9, 1.9), Vector3(3.8, 0.09, 2.5),
			membrane, false, Vector3(deg_to_rad(10), 0,
			deg_to_rad(side * -20)), false)
	# Legs with armored thighs + claws.
	for lx in [-1.45, 1.45]:
		for lz in [-1.9, 2.2]:
			art._sphere(root, "DragonThigh", Vector3(lx, 2.2, lz), 0.95,
				scale_mat, Vector3(0.85, 1.15, 0.95))
			art._cyl(root, "DragonLeg", Vector3(lx, 0.95, lz), 0.52,
				1.9, scale_mat, 0.42, Vector3.ZERO, 10)
			art._box(root, "DragonFoot", Vector3(lx, 0.22, lz - 0.35),
				Vector3(1.05, 0.44, 1.5), scale_mat)
			for c in 3:
				art._cyl(root, "DragonClaw",
					Vector3(lx + (c - 1) * 0.34, 0.18, lz - 1.25),
					0.11, 0.62, horn_mat, 0.02,
					Vector3(deg_to_rad(96), 0, 0), 6, false, false)
	# Back spikes + armored shoulder plates.
	for i in 7:
		art._cyl(root, "BackSpike",
			Vector3(0, 4.85 - i * 0.22, -2.3 + i * 0.95), 0.3,
			1.15 - i * 0.07, horn_mat, 0.03,
			Vector3(deg_to_rad(18), 0, 0), 7, false, false)
	for side in [-1.0, 1.0]:
		art._sphere(root, "ShoulderArmor",
			Vector3(side * 1.75, 4.05, -1.8), 0.95, armor_mat,
			Vector3(0.55, 0.95, 1.1))
	# Tail: tapering segments curling east, spade tip.
	for i in 6:
		var t := float(i) / 5.0
		art._sphere(root, "TailSeg",
			Vector3(sin(t * 1.5) * 1.7, 2.5 - t * 1.7, 3.4 + t * 4.6),
			1.05 - t * 0.68, scale_mat, Vector3(0.95, 0.9, 1.25))
	art._box(root, "TailSpade", Vector3(1.75, 0.85, 8.6),
		Vector3(0.16, 1.5, 1.1), membrane, false,
		Vector3(deg_to_rad(-24), 0, 0), false)
	for child in root.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).visibility_range_end = 220.0


func is_dragon_sleeping() -> bool:
	return _dragon_state == "sleep"


func _dragon_take_damage(amount: float, crit: bool) -> void:
	if _dragon_state == "dead" or _dragon == null:
		return
	_dragon.hp -= amount
	_dragon.provoked = true
	_dragon.damaged.emit(_dragon, amount, crit)
	_dragon_bar.set_fraction(maxf(_dragon.hp, 0.0) / _dragon.max_hp)
	_dragon_bar.set_visible_bar(_dragon.hp > 0.0)
	CombatVFX.burst(_dragon, Vector3(0, 3.2, 0),
		Color(1.0, 0.6, 0.2) if crit else Color(0.65, 0.35, 0.9), 20)
	if _dragon.hp <= 0.0:
		_kill_dragon()
	elif _dragon_state in ["sleep", "idle"]:
		_wake_dragon()


func _wake_dragon() -> void:
	if _dragon_state == "dead":
		return
	_dragon_state = "idle"
	_dragon_timer = 1.4
	AudioManager.play_sfx_3d("demon_roar", _dragon.global_position,
		0.0, 0.02)
	_toast("🐉 Vexalor wakes — dodge the fire breath!")


func _kill_dragon() -> void:
	_dragon_state = "dead"
	_telegraph.visible = false
	_breath_particles.emitting = false
	_breath_light.light_energy = 0.0
	_dragon_bar.set_visible_bar(false)
	guild["dragon_defeated"] = true
	GameState.set_flag("dragon_defeated", true)
	_save_guild()
	AudioManager.play_sfx_3d("demon_roar", _dragon.global_position,
		0.0, 0.02)
	CombatVFX.burst(_dragon, Vector3(0, 3.5, 0),
		Color(1.0, 0.75, 0.3), 60, 4.5)
	var pos := _dragon.global_position + Vector3(-4, 1, 0)
	for i in 8:
		LootDrop.spawn(_main, pos, "item", 1, "gold_bar", "Gold Bar")
	LootDrop.spawn(_main, pos, "gold_coin", 40, "", "Dragon Gold")
	LootDrop.spawn(_main, pos, "weapon", 5, "", "Legendary Weapon")
	LootDrop.spawn(_main, pos, "item", 3, "star_crystal",
		"Star Crystal")
	QuestManager.add_gold(500)
	ProgressManager.add_xp(300)
	_toast("🐉 Vexalor has fallen! The hoard is yours.")
	_dragon.died.emit(_dragon)


func _update_dragon(delta: float) -> void:
	if _dragon == null:
		return
	var player := _player()
	var dist := 999.0
	if player != null:
		dist = player.global_position.distance_to(
			_dragon.global_position)
	# Chill: sleeping, eyes closed, no aggro (unless attacked).
	var want_sleep := _dragon_state != "dead" and not _dragon.provoked \
		and (GameState.is_chill() or dist > 34.0)
	if want_sleep and _dragon_state in ["idle", "telegraph", "breath"]:
		_dragon_state = "sleep"
		_telegraph.visible = false
		_breath_particles.emitting = false
		_breath_light.light_energy = 0.0
	if _dragon_state == "sleep":
		_dragon_head.rotation.x = lerpf(_dragon_head.rotation.x,
			0.52, delta * 2.0) # head lowered onto the hoard
		var breathe := 1.0 + sin(_time * 1.1) * 0.02
		_dragon_visuals.scale = Vector3(1, breathe, 1)
		for eye in _dragon_eyes:
			(eye as Node3D).scale = Vector3(1, 0.12, 1) # closed
		_flap_wings(delta, 0.06, 0.5)
		if not GameState.is_chill() and dist <= 34.0 \
				and GameState.session_started:
			_wake_dragon()
		return
	for eye in _dragon_eyes:
		(eye as Node3D).scale = Vector3.ONE
	_dragon_visuals.scale = Vector3.ONE
	if _dragon_state == "dead":
		_dragon_visuals.rotation.z = lerpf(
			_dragon_visuals.rotation.z, deg_to_rad(68), delta * 1.6)
		_dragon_visuals.position.y = lerpf(
			_dragon_visuals.position.y, -0.6, delta * 1.6)
		return
	# Combat: slow turn toward the player, breath cycle.
	if player != null and dist < 60.0:
		var to_p := player.global_position - _dragon.global_position
		var target_yaw := atan2(-to_p.x, -to_p.z)
		_dragon.rotation.y = lerp_angle(_dragon.rotation.y,
			target_yaw, delta * 0.55)
	_dragon_timer -= delta
	match _dragon_state:
		"idle":
			_dragon_head.rotation.x = lerpf(
				_dragon_head.rotation.x, -0.06, delta * 3.0)
			_flap_wings(delta, 0.35, 1.6)
			if _dragon_timer <= 0.0 and player != null and dist < 42.0:
				_dragon_state = "telegraph"
				_dragon_timer = 1.15
				AudioManager.play_sfx_3d("boss_telegraph",
					_dragon.global_position, -2.0, 0.02)
		"telegraph":
			_dragon_head.rotation.x = lerpf(
				_dragon_head.rotation.x, -0.42, delta * 4.0)
			_flap_wings(delta, 0.7, 2.6)
			_aim_telegraph(player)
			if _dragon_timer <= 0.0:
				_dragon_state = "breath"
				_dragon_timer = 1.7
				_dragon_breath_tick = 0.0
				_telegraph.visible = false
				_breath_particles.emitting = true
				AudioManager.play_sfx_3d("fireball_cast",
					_dragon.global_position, -1.0, 0.02)
		"breath":
			_dragon_head.rotation.x = lerpf(
				_dragon_head.rotation.x, 0.3, delta * 5.0)
			_flap_wings(delta, 0.9, 3.4)
			_aim_breath(player)
			_dragon_breath_tick -= delta
			if _dragon_breath_tick <= 0.0:
				_dragon_breath_tick = 0.4
				_breath_damage(player)
			if _dragon_timer <= 0.0:
				_dragon_state = "idle"
				_dragon_timer = randf_range(2.6, 4.2)
				_breath_particles.emitting = false
				_breath_light.light_energy = 0.0


func _flap_wings(delta: float, amount: float, speed: float) -> void:
	var flap := sin(_time * speed) * 0.38 * amount
	_dragon_wing_l.rotation.z = lerpf(_dragon_wing_l.rotation.z,
		-0.25 - flap, delta * 6.0)
	_dragon_wing_r.rotation.z = lerpf(_dragon_wing_r.rotation.z,
		0.25 + flap, delta * 6.0)


func _dragon_mouth() -> Vector3:
	return _dragon.global_position \
		+ Vector3(0, 5.6, 0) \
		- _dragon.global_transform.basis.z * 5.4


func _aim_telegraph(player: Node3D) -> void:
	if player == null:
		return
	var mouth := _dragon_mouth()
	var target := player.global_position + Vector3(0, 0.4, 0)
	_telegraph.visible = true
	_telegraph.global_position = (mouth + target) * 0.5 \
		+ Vector3(0, -1.6, 0)
	_telegraph.look_at(Vector3(target.x, _telegraph.global_position.y,
		target.z), Vector3.UP)
	_telegraph.rotate_object_local(Vector3.RIGHT, deg_to_rad(90))


func _aim_breath(player: Node3D) -> void:
	var mouth := _dragon_mouth()
	_breath_particles.global_position = mouth
	if player != null:
		_breath_particles.look_at(
			player.global_position + Vector3(0, 1.0, 0), Vector3.UP)
	_breath_light.global_position = mouth \
		- _breath_particles.global_transform.basis.z * 6.0
	_breath_light.light_energy = 2.6 + sin(_time * 31.0) * 0.5


## Cone check: in front, within 19 m, inside ~24 degrees.
## Leaving the cone dodges; blocking cuts damage in Combat.
func _breath_damage(player: Node3D) -> void:
	if player == null or GameState.is_chill() \
			and not _dragon.provoked:
		return
	var mouth := _dragon_mouth()
	var to_p := player.global_position + Vector3(0, 1.0, 0) - mouth
	if to_p.length() > 19.0:
		return
	var facing := -_breath_particles.global_transform.basis.z
	if facing.angle_to(to_p.normalized()) > deg_to_rad(25.0):
		return
	var combat: Node = player.get_node_or_null(
		"XROrigin3D/XRCamera3D/Combat")
	if combat != null and combat.has_method("take_damage"):
		combat.take_damage(16.0)


## Distant flying dragon silhouette crossing the Demon Moon.
func _build_flyer() -> void:
	_flyer = Node3D.new()
	_flyer.name = "MoonDragon"
	add_child(_flyer)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.04, 0.09)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.disable_fog = true
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 1.1
	capsule.height = 9.0
	capsule.material = mat
	body.mesh = capsule
	body.rotation.x = deg_to_rad(90)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flyer.add_child(body)
	for side in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.position = Vector3(side * 0.8, 0.5, 0)
		_flyer.add_child(wing)
		if side < 0:
			_flyer_wing_l = wing
		else:
			_flyer_wing_r = wing
		var mem := MeshInstance3D.new()
		var quad := BoxMesh.new()
		quad.size = Vector3(11, 0.12, 3.6)
		quad.material = mat
		mem.mesh = quad
		mem.position = Vector3(side * 5.6, 0, 0.8)
		mem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wing.add_child(mem)
	_flyer.visible = false


func _update_flyer(_delta: float) -> void:
	var night := _darkness > 0.4
	_flyer.visible = night
	if not night:
		return
	var a := _time * 0.045
	_flyer.global_position = Vector3(cos(a) * 150.0,
		88.0 + sin(_time * 0.3) * 5.0, -70.0 + sin(a) * 130.0)
	_flyer.rotation.y = -a - PI * 0.5
	var flap := sin(_time * 2.1) * 0.42
	_flyer_wing_l.rotation.z = -flap
	_flyer_wing_r.rotation.z = flap


# ------------------------------------------------------------------
# Haunted forests + wildlife spawns
# ------------------------------------------------------------------

func _build_haunted_forest(center: Vector3, radius: float,
		tree_count: int, tag: String) -> void:
	var forest := Node3D.new()
	forest.name = "HauntedForest" + tag
	add_child(forest)
	# Dark ground tint disc so the zone reads haunted on entry.
	art._cyl(forest, "HauntedGround", center + Vector3(0, 0.02, 0),
		radius, 0.05,
		art._mat("grass", Vector3(30, 30, 1), Color(0.3, 0.38, 0.34)),
		-1.0, Vector3.ZERO, 28, false, false)
	# Pines via MultiMesh scatter (trunks + two canopy tiers):
	# ~3 draw calls for the whole forest, tier-1 density.
	var trunk_t: Array = []
	var canopy_t: Array = []
	var canopy_top_t: Array = []
	var mushroom_t: Array = []
	var placed := 0
	var guard := 0
	while placed < tree_count and guard < tree_count * 8:
		guard += 1
		var a := _rng.randf() * TAU
		var r := radius * sqrt(_rng.randf()) * 0.96
		var pos := center + Vector3(cos(a) * r, 0, sin(a) * r)
		# Keep the dragon trail + cavern mouth walkable.
		if tag == "East" and _near_trail(pos):
			continue
		pos.y = _ground_y(pos)
		var s := _rng.randf_range(0.95, 1.55)
		var basis := Basis.from_euler(Vector3(0, _rng.randf() * TAU, 0)) \
			.scaled(Vector3.ONE * s)
		trunk_t.append(Transform3D(basis, pos + Vector3(0, 1.3 * s, 0)))
		canopy_t.append(Transform3D(basis, pos + Vector3(0, 4.6 * s, 0)))
		canopy_top_t.append(Transform3D(basis,
			pos + Vector3(0, 6.8 * s, 0)))
		if placed % 3 == 0: # some trunks are solid
			art._cylinder_collision(forest, "PineTrunkBody",
				pos + Vector3(0, 1.3 * s, 0), 0.3 * s, 2.6 * s)
		if placed % 2 == 0:
			mushroom_t.append(Transform3D(
				Basis.from_euler(Vector3(0, _rng.randf() * TAU, 0))
					.scaled(Vector3.ONE * _rng.randf_range(0.8, 1.7)),
				pos + Vector3(_rng.randf_range(-1.4, 1.4), 0.22,
					_rng.randf_range(-1.4, 1.4))))
		placed += 1
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.17
	trunk_mesh.bottom_radius = 0.28
	trunk_mesh.height = 2.6
	trunk_mesh.radial_segments = 7
	trunk_mesh.material = art._mat("bark", Vector3(2, 2, 1),
		Color(0.36, 0.3, 0.26))
	art._scatter(forest, "HauntedTrunks" + tag, trunk_mesh, trunk_t, 1)
	var canopy_mesh := CylinderMesh.new()
	canopy_mesh.top_radius = 0.1
	canopy_mesh.bottom_radius = 2.0
	canopy_mesh.height = 5.4
	canopy_mesh.radial_segments = 9
	canopy_mesh.material = art._mat("pine", Vector3(4, 4, 1),
		Color(0.2, 0.32, 0.3))
	art._scatter(forest, "HauntedCanopy" + tag, canopy_mesh, canopy_t, 1)
	var top_mesh := CylinderMesh.new()
	top_mesh.top_radius = 0.05
	top_mesh.bottom_radius = 1.25
	top_mesh.height = 3.6
	top_mesh.radial_segments = 8
	top_mesh.material = art._mat("pine", Vector3(3, 3, 1),
		Color(0.16, 0.27, 0.26))
	art._scatter(forest, "HauntedCanopyTop" + tag, top_mesh,
		canopy_top_t, 1)
	var shroom_mesh := SphereMesh.new()
	shroom_mesh.radius = 0.34
	shroom_mesh.height = 0.68
	shroom_mesh.radial_segments = 9
	shroom_mesh.rings = 5
	shroom_mesh.material = art._flat(Color(0.55, 0.85, 0.9), 1.35)
	art._scatter(forest, "HauntedMushrooms" + tag, shroom_mesh,
		mushroom_t, 1)
	for scatter_name in ["HauntedTrunks", "HauntedCanopy",
			"HauntedCanopyTop", "HauntedMushrooms"]:
		var node := forest.get_node_or_null(scatter_name + tag) \
			as MultiMeshInstance3D
		if node != null:
			node.visibility_range_end = 105.0
			node.visibility_range_end_margin = 14.0
	# Dead oaks: gnarled trunk + bare branches, individual.
	var dead_bark := art._mat("bark", Vector3(2, 3, 1),
		Color(0.3, 0.27, 0.25))
	for i in 11:
		var a := _rng.randf() * TAU
		var r := radius * _rng.randf_range(0.25, 0.92)
		var pos := center + Vector3(cos(a) * r, 0, sin(a) * r)
		if tag == "East" and _near_trail(pos):
			continue
		pos.y = _ground_y(pos)
		var s := _rng.randf_range(0.9, 1.4)
		art._cyl(forest, "DeadOakTrunk", pos + Vector3(0, 1.9 * s, 0),
			0.42 * s, 3.8 * s, dead_bark, 0.2 * s,
			Vector3(deg_to_rad(_rng.randf_range(-5, 5)), 0, 0), 8, true)
		for b in 4:
			var ba := TAU * float(b) / 4.0 + _rng.randf()
			var branch := art._cyl(forest, "DeadOakBranch",
				pos + Vector3(cos(ba) * 1.15 * s, 4.1 * s,
					sin(ba) * 1.15 * s), 0.13 * s, 2.7 * s, dead_bark,
				0.04, Vector3.ZERO, 6, false, false)
			branch.rotation = Vector3(sin(ba) * 0.95, 0,
				-cos(ba) * 0.95)
	# Boulders with matching collision.
	var rock := art._mat("rock", Vector3(3, 2, 1), Color(0.42, 0.44, 0.52))
	for i in 13:
		var a := _rng.randf() * TAU
		var r := radius * _rng.randf_range(0.15, 0.95)
		var pos := center + Vector3(cos(a) * r, 0, sin(a) * r)
		if tag == "East" and _near_trail(pos):
			continue
		var s := _rng.randf_range(0.7, 1.9)
		pos.y = _ground_y(pos) + s * 0.35
		var scale_vec := Vector3(1.15, 0.8, 1.0)
		art._sphere(forest, "HauntedBoulder", pos, s, rock, scale_vec)
		art._sphere_collision(forest, "HauntedBoulderBody", pos, s,
			scale_vec)
	# Ruin: broken ring of pillars + fallen arch.
	var ruin_at := center + Vector3(radius * 0.42, 0, -radius * 0.3)
	ruin_at.y = _ground_y(ruin_at)
	var ruin_stone := art._mat("stone_brick", Vector3(2, 3, 1),
		Color(0.52, 0.52, 0.56))
	for i in 6:
		var a := TAU * float(i) / 6.0
		var h: float = [3.6, 1.4, 3.1, 0.9, 3.4, 2.0][i]
		var pp := ruin_at + Vector3(cos(a) * 4.4, h * 0.5, sin(a) * 4.4)
		art._cyl(forest, "RuinPillar", pp, 0.42, h, ruin_stone, 0.38,
			Vector3.ZERO, 9, true)
	art._box(forest, "RuinArch", ruin_at + Vector3(0, 3.85, -4.4),
		Vector3(5.6, 0.7, 1.0), ruin_stone, false,
		Vector3(0, 0, deg_to_rad(3)))
	art._sphere(forest, "RuinCrystal", ruin_at + Vector3(0, 0.9, 0),
		0.42, art._flat(Color(0.55, 0.85, 1.0), 1.7),
		Vector3(0.7, 1.6, 0.7), false)
	art._torch_light(forest, ruin_at + Vector3(0, 1.6, 0),
		Color(0.55, 0.8, 1.0), 1.1, 15.0, 2)
	# Fog wisps: translucent drifting orbs (local fog feel).
	var wisp_mat := StandardMaterial3D.new()
	wisp_mat.albedo_color = Color(0.75, 0.85, 0.95, 0.16)
	wisp_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wisp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 14:
		var a := _rng.randf() * TAU
		var r := radius * _rng.randf_range(0.1, 0.95)
		var pos := center + Vector3(cos(a) * r,
			_rng.randf_range(0.7, 2.2), sin(a) * r)
		var wisp := MeshInstance3D.new()
		wisp.name = "FogWisp"
		var sphere := SphereMesh.new()
		sphere.radius = _rng.randf_range(2.2, 4.2)
		sphere.height = sphere.radius * 2.0
		sphere.radial_segments = 10
		sphere.rings = 6
		sphere.material = wisp_mat
		wisp.mesh = sphere
		wisp.position = pos
		wisp.scale = Vector3(1.4, 0.42, 1.4)
		wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wisp.visibility_range_end = 78.0
		wisp.visibility_range_end_margin = 12.0
		forest.add_child(wisp)
		_wisps.append([wisp, pos, _rng.randf() * TAU])


func _near_trail(pos: Vector3) -> bool:
	# Trail polyline east of the pass; keep a 5 m clear corridor.
	var pts := [Vector3(142, 0, 0), Vector3(168, 0, -2),
		Vector3(196, 0, -12), Vector3(222, 0, -24),
		Vector3(244, 0, -36), Vector3(252, 0, -40)]
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var t := clampf(Vector2(pos.x - a.x, pos.z - a.z).dot(ab) \
			/ ab.length_squared(), 0.0, 1.0)
		var closest := a + (b - a) * t
		if Vector2(pos.x - closest.x, pos.z - closest.z).length() < 5.5:
			return true
	return false


func _spawn_wildlife() -> void:
	# Shadow wolves (fast, pack hunters of the haunted forests).
	for pos in [Vector3(172, 0, -58), Vector3(198, 0, -20),
			Vector3(212, 0, -52), Vector3(-88, 0, 44),
			Vector3(-102, 0, 68), Vector3(-80, 0, 72)]:
		_wolves.append(_spawn_enemy(pos, "shadow_wolf",
			"Shadow Wolf", 85.0, 15.0, 4.6, 1.0))
	# Skeleton raiders on the east trail + west forest edge.
	for pos in [Vector3(186, 0, -6), Vector3(224, 0, -14),
			Vector3(238, 0, -52), Vector3(-98, 0, 40),
			Vector3(160, 0, 14)]:
		_spawn_enemy(pos, "skeleton", "Skeleton Raider",
			130.0, 19.0, 3.6, 1.06)
	# Goblin nests (tents + fire + 3 goblins each).
	_goblin_nest(Vector3(204, 0, 6))
	_goblin_nest(Vector3(-104, 0, 84))


func _goblin_nest(center: Vector3) -> void:
	var nest := Node3D.new()
	nest.name = "GoblinNest"
	nest.position = center
	add_child(nest)
	for i in 3:
		var a := TAU * float(i) / 3.0 + 0.4
		var tent_pos := Vector3(cos(a) * 3.6, 0, sin(a) * 3.6)
		var tent := art._cyl(nest, "NestTent",
			tent_pos + Vector3(0, 1.05, 0), 1.7, 2.1,
			art._mat("awning", Vector3(3, 2, 1), Color(0.55, 0.42, 0.3)),
			0.15, Vector3.ZERO, 8, true)
		tent.visibility_range_end = 90.0
	art._cyl(nest, "NestFirePit", Vector3(0, 0.22, 0), 0.85, 0.44,
		art._mat("rock", Vector3(2, 1, 1)), 0.7, Vector3.ZERO, 10, true)
	art._flame(nest, Vector3(0, 0.85, 0), 0.9, Color(1.0, 0.58, 0.22))
	art._torch_light(nest, Vector3(0, 1.4, 0), Color(1.0, 0.62, 0.3),
		1.2, 14.0, 2)
	art._label(nest, "Goblin Nest", Vector3(0, 3.6, 0),
		Color(1, 0.8, 0.6), 0.007)
	for i in 3:
		var a := TAU * float(i) / 3.0 + 1.2
		_spawn_enemy(center + Vector3(cos(a) * 5.2, 0, sin(a) * 5.2),
			"goblin", "Nest Goblin", 75.0, 13.0, 3.6, 1.0)


## Spawn one EnemyAI with the fortress_guard recipe. Hard rule:
## never within 50 m of a settlement centre.
func _spawn_enemy(pos: Vector3, enemy_type: String,
		display_name: String, hp: float, damage: float,
		speed: float, scale_factor: float) -> CharacterBody3D:
	if not _far_from_settlements(pos):
		push_warning("LivingWorld: spawn too close to settlement " \
			+ str(pos))
		return null
	var enemy_scene := load("res://scenes/characters/enemy.tscn") \
		as PackedScene
	if enemy_scene == null:
		return null
	var enemy := enemy_scene.instantiate() as CharacterBody3D
	enemy.name = display_name.replace(" ", "")
	pos.y = _ground_y(pos) + 0.05
	enemy.position = pos
	enemy.rotation.y = _rng.randf() * TAU
	enemy.scale = Vector3.ONE * scale_factor
	enemy.set("max_hp", hp)
	enemy.set("attack_damage", damage)
	enemy.set("move_speed", speed)
	enemy.set("aggro_range", 15.0)
	enemy.set("enemy_type", enemy_type)
	enemy.set("display_name", display_name)
	enemy.set_meta("enemy_type", enemy_type)
	add_child(enemy)
	enemy.add_to_group("living_enemies")
	var shape := enemy.get_node_or_null("CollisionShape3D") \
		as CollisionShape3D
	if shape != null:
		shape.position.y = 0.90
	CharacterVisuals.strip_old_visuals(enemy)
	if enemy_type == "shadow_wolf":
		_build_wolf_visuals(enemy)
	else:
		CharacterVisuals.build_enemy_type(enemy, enemy_type)
	var label := enemy.get_node_or_null("NameLabel") as Label3D
	if label != null:
		label.text = display_name
	return enemy


func _build_wolf_visuals(enemy: CharacterBody3D) -> void:
	var root := Node3D.new()
	root.name = "Visuals"
	enemy.add_child(root)
	var fur := art._flat(Color(0.16, 0.15, 0.22))
	var fur_dark := art._flat(Color(0.1, 0.09, 0.14))
	# Quadruped facing -Z: barrel, chest, head, ears, tail, legs.
	art._sphere(root, "WolfBody", Vector3(0, 0.88, 0.1), 0.52, fur,
		Vector3(0.72, 0.78, 1.6))
	art._sphere(root, "WolfChest", Vector3(0, 0.92, -0.62), 0.44, fur,
		Vector3(0.78, 0.9, 0.9))
	art._sphere(root, "WolfHead", Vector3(0, 1.18, -1.12), 0.34, fur,
		Vector3(0.82, 0.85, 1.1))
	art._box(root, "WolfSnout", Vector3(0, 1.05, -1.52),
		Vector3(0.34, 0.3, 0.5), fur_dark, false, Vector3.ZERO, false)
	for side in [-1.0, 1.0]:
		art._cyl(root, "WolfEar", Vector3(side * 0.2, 1.55, -1.05),
			0.11, 0.34, fur_dark, 0.02,
			Vector3(deg_to_rad(-8), 0, deg_to_rad(side * -12)), 6,
			false, false)
		art._sphere(root, "EyeL" if side < 0 else "EyeR",
			Vector3(side * 0.17, 1.26, -1.38), 0.055,
			art._flat(Color(0.65, 0.9, 1.0), 2.8), Vector3.ONE, false)
		for lz in [-0.62, 0.68]:
			art._cyl(root, "WolfLeg", Vector3(side * 0.3, 0.42, lz),
				0.11, 0.84, fur_dark, 0.09, Vector3.ZERO, 7,
				false, false)
			art._box(root, "WolfPaw", Vector3(side * 0.3, 0.06, lz - 0.08),
				Vector3(0.2, 0.12, 0.34), fur_dark, false,
				Vector3.ZERO, false)
	var tail := art._cyl(root, "WolfTail", Vector3(0, 1.05, 1.05), 0.13,
		0.95, fur_dark, 0.05, Vector3.ZERO, 7, false, false)
	tail.rotation.x = deg_to_rad(52)
	# Shadow wisps trailing off the back.
	art._sphere(root, "WolfShadow", Vector3(0, 1.32, 0.25), 0.4,
		art._flat(Color(0.35, 0.25, 0.6), 0.7), Vector3(0.8, 0.4, 1.8),
		false)


# ------------------------------------------------------------------
# Adventurers' Guild HQ (enterable hall at GUILD_POS)
# ------------------------------------------------------------------

func _build_guild_hall() -> void:
	var hall := Node3D.new()
	hall.name = "GuildHQ"
	hall.position = GUILD_POS
	hall.add_to_group("guild_hq")
	add_child(hall)
	var stone := art._mat("castle_stone", Vector3(6, 3, 1),
		Color(0.66, 0.62, 0.58))
	var plaster := art._mat("plaster_timber", Vector3(4, 2, 1),
		Color(0.92, 0.85, 0.72))
	var wood := art._mat("wood_planks", Vector3(4, 2, 1))
	# Foundation sunk 1.7 m, top at Y=0.05: walls sit ON it,
	# never buried. Footprint x[-8,8] z[-6,6] local.
	art._box(hall, "GuildFoundation", Vector3(0, -0.8, 0),
		Vector3(17.2, 1.7, 13.2), stone, true)
	art._box(hall, "GuildFloor", Vector3(0, 0.06, 0),
		Vector3(15.6, 0.12, 11.6),
		art._mat("marble_checker", Vector3(10, 8, 1),
			Color(0.62, 0.58, 0.54)), false, Vector3.ZERO, false)
	art._box(hall, "GuildCarpet", Vector3(-2, 0.14, 0),
		Vector3(11, 0.05, 3.2), art._flat(Color(0.45, 0.12, 0.16)),
		false, Vector3.ZERO, false)
	# Walls h=5.6. West wall split around a 2.6 x 3.2 doorway.
	var wall_h := 5.6
	for side in [-1.0, 1.0]:
		art._box(hall, "GuildWestWall",
			Vector3(-8, wall_h * 0.5, side * 3.65),
			Vector3(0.7, wall_h, 4.7), plaster, true)
		art._box(hall, "GuildSideWall",
			Vector3(0, wall_h * 0.5, side * 6),
			Vector3(16.7, wall_h, 0.7), plaster, true)
	art._box(hall, "GuildWestLintel", Vector3(-8, 4.4, 0),
		Vector3(0.7, 2.4, 2.6), plaster, true)
	art._box(hall, "GuildEastWall", Vector3(8, wall_h * 0.5, 0),
		Vector3(0.7, wall_h, 12.7), plaster, true)
	# Timber corner posts + door frame + step + path to the road.
	for px in [-8.0, 8.0]:
		for pz in [-6.0, 6.0]:
			art._box(hall, "GuildPost", Vector3(px, 2.8, pz),
				Vector3(0.85, 5.6, 0.85), wood, true)
	for side in [-1.0, 1.0]:
		art._box(hall, "DoorFrame", Vector3(-8.1, 1.6, side * 1.45),
			Vector3(0.5, 3.2, 0.4), wood, true)
	art._box(hall, "GuildStep", Vector3(-8.9, 0.12, 0),
		Vector3(1.6, 0.24, 3.4),
		art._mat("cobble", Vector3(2, 2, 1)), true)
	art._box(hall, "GuildPath", Vector3(-14, 0.03, 0),
		Vector3(11, 0.06, 3.2),
		art._mat("dirt_road", Vector3(6, 2, 1), Color(0.85, 0.78, 0.64)),
		false, Vector3.ZERO, false)
	# Pitched roof (ridge along x) + gable ends + sign + banners.
	var roof_mat := art._mat("shingles", Vector3(9, 5, 1),
		Color(0.5, 0.42, 0.72))
	for side in [-1.0, 1.0]:
		art._box(hall, "GuildRoof", Vector3(0, 7.15, side * 3.1),
			Vector3(17.8, 0.22, 7.6), roof_mat, true,
			Vector3(side * deg_to_rad(24), 0, 0))
		art._box(hall, "GuildGable", Vector3(side * 8, 6.6, 0),
			Vector3(0.6, 2.6, 8.6), plaster, true)
	art._box(hall, "GuildRidge", Vector3(0, 8.55, 0),
		Vector3(17.9, 0.3, 0.5), wood)
	art._box(hall, "GuildSignBoard", Vector3(-8.65, 4.15, 0),
		Vector3(0.18, 1.0, 5.6), wood)
	art._label(hall, "⚔ Adventurers' Guild", Vector3(-8.85, 4.15, 0),
		Color(1, 0.88, 0.55), 0.009)
	art._banner(hall, Vector3(-8.5, 5.4, -3.4), deg_to_rad(90), true, 1.1)
	art._banner(hall, Vector3(-8.5, 5.4, 3.4), deg_to_rad(90), false, 1.1)
	# Windows (glow) on side walls.
	for side in [-1.0, 1.0]:
		for wx in [-4.5, 0.0, 4.5]:
			art._box(hall, "GuildWindow",
				Vector3(wx, 3.3, side * 6.38), Vector3(1.3, 1.9, 0.12),
				art._mat("window_glow", Vector3.ONE, Color.WHITE, 0.9),
				false, Vector3.ZERO, false)
	# Interior pillars + hanging lanterns (tier-1 lights x2).
	for px in [-4.0, 3.0]:
		for pz in [-4.2, 4.2]:
			art._cyl(hall, "GuildPillar", Vector3(px, 2.8, pz), 0.34,
				5.6, wood, -1.0, Vector3.ZERO, 10, true)
	for lx in [-3.5, 3.5]:
		art._cyl(hall, "LanternChain", Vector3(lx, 5.1, 0), 0.04, 1.0,
			art._flat(Color(0.2, 0.18, 0.2)), -1.0, Vector3.ZERO, 6,
			false, false)
		art._box(hall, "GuildLantern", Vector3(lx, 4.45, 0),
			Vector3(0.42, 0.55, 0.42),
			art._flat(Color(1.0, 0.72, 0.35), 2.2), false,
			Vector3.ZERO, false)
		art._torch_light(hall, Vector3(lx, 4.4, 0),
			Color(1.0, 0.72, 0.42), 1.35, 15.0, 1)
	# Reception desk (east end) + receptionist + proxies.
	art._box(hall, "ReceptionDesk", Vector3(5.6, 0.62, -2.6),
		Vector3(1.1, 1.24, 4.6), wood, true)
	art._box(hall, "ReceptionCounter", Vector3(5.6, 1.3, -2.6),
		Vector3(1.35, 0.14, 4.9),
		art._mat("wood_planks", Vector3(2, 4, 1)))
	art._box(hall, "DeskLedger", Vector3(5.5, 1.45, -3.6),
		Vector3(0.7, 0.12, 0.95), art._flat(Color(0.9, 0.84, 0.68)),
		false, Vector3(0, deg_to_rad(12), 0), false)
	art._sphere(hall, "DeskBell", Vector3(5.5, 1.48, -1.7), 0.14,
		art._mat("gold"), Vector3(1, 0.75, 1), false)
	var receptionist := art._make_npc(hall, "GuildReceptionist",
		Vector3(6.9, 0.12, -2.6), deg_to_rad(-90), "Receptionist Mira",
		["Welcome to the Adventurers' Guild, {name}!",
			"Use the desk to register, check your ID card, "
			+ "or take a bounty from the board.",
			"Rank F to S — every kill is recorded on your card."],
		"innkeeper")
	receptionist.set("routine_enabled", false)
	_proxy(hall, "GuildDeskProxy", Vector3(4.9, 1.2, -2.6),
		Vector3(1.2, 2.2, 4.4), "Guild Desk — Register / ID / Bounties",
		"guild_desk")
	# Bounty board on the north wall.
	art._box(hall, "BountyBoard", Vector3(-1, 2.5, -5.55),
		Vector3(4.6, 2.6, 0.18), wood, true)
	for i in 6:
		art._box(hall, "BountyParchment",
			Vector3(-2.6 + (i % 3) * 1.55, 2.95 - (i / 3) * 1.05, -5.42),
			Vector3(1.25, 0.85, 0.04),
			art._flat(Color(0.95, 0.89, 0.72)), false,
			Vector3(0, 0, deg_to_rad(_rng.randf_range(-4, 4))), false)
	art._label(hall, "Bounty Board", Vector3(-1, 4.15, -5.4),
		Color(1, 0.9, 0.6), 0.008)
	_proxy(hall, "BountyBoardProxy", Vector3(-1, 2.2, -5.1),
		Vector3(4.4, 3.2, 0.9), "Bounty Board — Contracts",
		"bounty_board")
	# Trophy wall: dragon skull silhouette + crossed swords.
	art._sphere(hall, "TrophySkull", Vector3(7.55, 4.3, 2.8), 0.55,
		art._flat(Color(0.88, 0.85, 0.76)), Vector3(0.5, 0.9, 1.15),
		false)
	CharacterVisuals.build_sword_tier(hall, Vector3(7.5, 3.2, 1.6),
		Vector3(0, deg_to_rad(-90), deg_to_rad(38)), 3)
	CharacterVisuals.build_sword_tier(hall, Vector3(7.5, 3.2, 4.0),
		Vector3(0, deg_to_rad(-90), deg_to_rad(-38)), 3)
	# Tavern corner (south-east): fireplace, tables, patrons.
	art._box(hall, "GuildFireplace", Vector3(7.3, 1.5, 4.6),
		Vector3(1.2, 3.0, 2.6),
		art._mat("stone_brick", Vector3(2, 3, 1)), true)
	art._box(hall, "GuildFirebox", Vector3(6.65, 0.85, 4.6),
		Vector3(0.3, 1.3, 1.7), art._flat(Color(0.08, 0.05, 0.04)),
		false, Vector3.ZERO, false)
	art._flame(hall, Vector3(6.6, 0.95, 4.6), 1.05,
		Color(1.0, 0.55, 0.18))
	art._torch_light(hall, Vector3(6.2, 1.5, 4.6),
		Color(1.0, 0.6, 0.3), 1.3, 13.0, 1)
	for table_pos in [Vector3(3.2, 0, 3.6), Vector3(0.2, 0, 4.3),
			Vector3(4.6, 0, 1.2)]:
		art._cyl(hall, "TavernTable", table_pos + Vector3(0, 0.78, 0),
			0.85, 0.12, wood, -1.0, Vector3.ZERO, 12, true)
		art._cyl(hall, "TavernTableLeg", table_pos + Vector3(0, 0.39, 0),
			0.14, 0.78, wood, -1.0, Vector3.ZERO, 8, true)
		for s in 3:
			var sa: float = TAU * float(s) / 3.0 + table_pos.x
			art._cyl(hall, "TavernStool",
				table_pos + Vector3(cos(sa) * 1.25, 0.3, sin(sa) * 1.25),
				0.3, 0.6, wood, -1.0, Vector3.ZERO, 9, true)
		art._cyl(hall, "TavernMug", table_pos + Vector3(0.3, 0.95, 0.15),
			0.09, 0.2, art._flat(Color(0.75, 0.6, 0.3)), -1.0,
			Vector3.ZERO, 8, false, false)
	for barrel_pos in [Vector3(-6.8, 0, 4.9), Vector3(-5.8, 0, 5.1),
			Vector3(6.9, 0, -5.0)]:
		art._cyl(hall, "GuildBarrel", barrel_pos + Vector3(0, 0.55, 0),
			0.48, 1.1, art._mat("wood_planks", Vector3(3, 2, 1)), 0.42,
			Vector3.ZERO, 11, true)
	var patron := art._make_npc(hall, "GuildPatron",
		Vector3(2.1, 0.12, 3.4), deg_to_rad(70), "Old Bram",
		["Thirty years a Rank B, me. The dragon? Rank S work, that.",
			"Check the board, {name}. Wolves pay well this season."],
		"farmer")
	patron.set("routine_enabled", false)


# ------------------------------------------------------------------
# Guild logic: registration, ranks, bounties, ID card, tracking
# ------------------------------------------------------------------

func rank_index() -> int:
	var idx := 0
	for i in RANK_XP.size():
		if int(guild["rank_xp"]) >= int(RANK_XP[i]):
			idx = i
	return idx


func rank_letter() -> String:
	return String(RANKS[rank_index()])


func register_guild() -> bool:
	if bool(guild["registered"]):
		return false
	guild["registered"] = true
	GameState.set_flag("guild_registered", true)
	_save_guild()
	AudioManager.play_sfx("level_up", -6.0)
	_toast("⚔ Registered! Adventurer Rank F — your ID card is live.")
	return true


func bounty_def(bounty_id: String) -> Dictionary:
	for entry in BOUNTIES:
		if String(entry["id"]) == bounty_id:
			return entry
	return {}


func accept_bounty(bounty_id: String) -> bool:
	if not bool(guild["registered"]):
		_toast("Register at the guild desk first!")
		return false
	if bounty_def(bounty_id).is_empty():
		return false
	guild["active_bounty"] = bounty_id
	guild["bounty_progress"] = 0
	_save_guild()
	_toast("📜 Bounty accepted: " + String(bounty_def(bounty_id)["name"]))
	return true


func id_card_data() -> Dictionary:
	var class_id := ProgressManager.character_class
	var accent: Color = ClassManager.class_def(class_id).get(
		"accent", Color(0.85, 0.3, 0.3))
	return {
		"name": GameState.player_name,
		"class": ClassManager.display_name(class_id),
		"class_id": class_id,
		"class_color": accent,
		"registered": bool(guild["registered"]),
		"rank": rank_letter(),
		"rank_xp": int(guild["rank_xp"]),
		"level": ProgressManager.level,
		"xp": ProgressManager.xp,
		"xp_next": ProgressManager.xp_for_next_level(),
		"kills": int(guild["kills"]),
		"bosses": int(guild["bosses"]),
		"bounties": int(guild["bounties_done"]),
		"active_bounty": String(guild["active_bounty"]),
		"bounty_progress": int(guild["bounty_progress"]),
	}


func _track_existing_enemies() -> void:
	for enemy in get_tree().get_nodes_in_group("enemies"):
		_track_enemy(enemy)
	var boss := get_tree().get_first_node_in_group("boss")
	if boss != null:
		_track_enemy(boss)


func _on_node_added(node: Node) -> void:
	if node.has_signal("died") and node.has_method("take_damage") \
			and "enemy_type" in node:
		_track_enemy(node)


func _track_enemy(enemy: Node) -> void:
	if enemy == null or bool(enemy.get_meta("lw_tracked", false)):
		return
	if not enemy.has_signal("died"):
		return
	enemy.set_meta("lw_tracked", true)
	enemy.died.connect(_on_tracked_enemy_died)


func _on_tracked_enemy_died(enemy: Node) -> void:
	var enemy_type := String(enemy.get("enemy_type")) \
		if "enemy_type" in enemy else ""
	guild["kills"] = int(guild["kills"]) + 1
	if enemy_type == "dragon" or enemy.is_in_group("boss"):
		guild["bosses"] = int(guild["bosses"]) + 1
	var active := String(guild["active_bounty"])
	if active != "":
		var def := bounty_def(active)
		if not def.is_empty() and String(def["type"]) == enemy_type:
			guild["bounty_progress"] = int(guild["bounty_progress"]) + 1
			if int(guild["bounty_progress"]) >= int(def["count"]):
				_complete_bounty(def)
			else:
				_toast("📜 %s: %d/%d" % [def["name"],
					int(guild["bounty_progress"]), int(def["count"])])
	_save_guild()


func _complete_bounty(def: Dictionary) -> void:
	var old_rank := rank_letter()
	guild["active_bounty"] = ""
	guild["bounty_progress"] = 0
	guild["bounties_done"] = int(guild["bounties_done"]) + 1
	guild["rank_xp"] = int(guild["rank_xp"]) + int(def["rank_xp"])
	QuestManager.add_gold(int(def["gold"]))
	AudioManager.play_sfx("coin", -5.0)
	if rank_letter() != old_rank:
		AudioManager.play_sfx("level_up", -5.0)
		_toast("🏆 Bounty complete! +%d gold · RANK UP: %s → %s" % [
			int(def["gold"]), old_rank, rank_letter()])
	else:
		_toast("🏆 Bounty complete: %s! +%d gold · +%d rank XP" % [
			def["name"], int(def["gold"]), int(def["rank_xp"])])


func _save_guild() -> void:
	var file := FileAccess.open(GUILD_SAVE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(guild))
		file.close()


func _load_guild() -> void:
	if FileAccess.file_exists(GUILD_SAVE_PATH):
		var file := FileAccess.open(GUILD_SAVE_PATH, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			file.close()
			if typeof(parsed) == TYPE_DICTIONARY:
				for key in guild:
					if parsed.has(key):
						guild[key] = parsed[key]
	if GameState.get_flag("guild_registered"):
		guild["registered"] = true
	if GameState.get_flag("dragon_defeated"):
		guild["dragon_defeated"] = true


# ------------------------------------------------------------------
# Traveling merchant caravans
# ------------------------------------------------------------------

func _build_caravans() -> void:
	# v0.4.1: strict road-centreline lanes. Caravans keep the
	# EAST lane (x=+1.3) so they never meet the patrol rider
	# (west lane x=-1.7) head-on / overlapping (two-headed
	# horse screenshot). Willowmere detour follows the branch
	# path (z=82) out AND back on offset lanes instead of
	# cutting diagonally through houses/trees; the bridge
	# segment centres on x=0.55 so cart + guards stay inside
	# the rails (never in the river).
	var route_a := [Vector3(1.3, 0, 140), Vector3(1.3, 0, 118),
		Vector3(1.3, 0, 96), Vector3(1.0, 0, 86),
		Vector3(-6, 0, 83.2), Vector3(-14, 0, 83.2),
		Vector3(-20, 0, 83.2), Vector3(-20, 0, 80.8),
		Vector3(-14, 0, 80.8), Vector3(-6, 0, 80.8),
		Vector3(0.8, 0, 76), Vector3(0.55, 0, 66),
		Vector3(0.55, 0, 58), Vector3(0.55, 0, 50),
		Vector3(1.3, 0, 40), Vector3(1.3, 0, 29),
		Vector3(4, 0, 20), Vector3(8, 0, 15)]
	var route_b := [Vector3(1.3, 0, 14), Vector3(1.3, 0, -6),
		Vector3(1.3, 0, -18), Vector3(1.3, 0, -38),
		Vector3(1.3, 0, -60), Vector3(0.8, 0, -74)]
	_make_caravan("Merchant Toma", route_a, 0, Color(0.72, 0.3, 0.22))
	_make_caravan("Merchant Sella", route_b, 3, Color(0.25, 0.45, 0.7))


func _make_caravan(merchant_name: String, route: Array,
		start_index: int, canopy_color: Color) -> void:
	# CharacterBody3D + move_and_slide (layer 1): the cart
	# physically cannot clip trees/houses/bridge rails.
	var root := CharacterBody3D.new()
	root.name = "Caravan_" + merchant_name.replace(" ", "")
	root.collision_layer = 1
	root.collision_mask = 1
	root.floor_max_angle = deg_to_rad(55.0)
	root.floor_snap_length = 0.9
	root.floor_block_on_wall = false
	root.safe_margin = 0.04
	var body_shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.85
	capsule.height = 6.2
	body_shape.shape = capsule
	body_shape.position = Vector3(0, 0.85, -1.1)
	body_shape.rotation.x = deg_to_rad(90.0)
	root.add_child(body_shape)
	root.add_to_group("merchant_caravans")
	var start: Vector3 = route[start_index]
	root.position = Vector3(start.x, _ground_y(start), start.z)
	add_child(root)
	var wood := art._mat("wood_planks", Vector3(3, 2, 1))
	# Cart bed + side rails + canopy + cargo (faces -Z).
	art._box(root, "CartBed", Vector3(0, 1.02, 0.4),
		Vector3(2.0, 0.24, 3.6), wood, false, Vector3.ZERO, false)
	for side in [-1.0, 1.0]:
		art._box(root, "CartRail", Vector3(side * 0.98, 1.5, 0.4),
			Vector3(0.12, 0.8, 3.6), wood, false, Vector3.ZERO, false)
	art._box(root, "CartBack", Vector3(0, 1.5, 2.18),
		Vector3(2.0, 0.8, 0.12), wood, false, Vector3.ZERO, false)
	for px in [-0.9, 0.9]:
		for pz in [-0.9, 1.9]:
			art._cyl(root, "CanopyPost", Vector3(px, 2.2, pz), 0.07, 1.7,
				wood, -1.0, Vector3.ZERO, 7, false, false)
	var canopy := art._cyl(root, "CartCanopy", Vector3(0, 3.0, 0.5),
		1.25, 3.1, art._mat("awning", Vector3(3, 3, 1), canopy_color),
		-1.0, Vector3(deg_to_rad(90), 0, 0), 12, false, false)
	canopy.scale = Vector3(1, 1, 0.55)
	art._box(root, "CargoCrate", Vector3(-0.45, 1.55, 1.2),
		Vector3(0.85, 0.85, 0.85), wood, false,
		Vector3(0, deg_to_rad(9), 0), false)
	art._cyl(root, "CargoBarrel", Vector3(0.5, 1.6, 1.35), 0.42, 0.95,
		art._mat("wood_planks", Vector3(3, 2, 1)), 0.37,
		Vector3.ZERO, 10, false, false)
	art._sphere(root, "CargoSack", Vector3(0.35, 1.5, 0.1), 0.45,
		art._flat(Color(0.62, 0.52, 0.38)), Vector3(1, 0.85, 1), false)
	# Wheels (spin in _update_caravans) + shafts.
	var wheels: Array = []
	for side in [-1.0, 1.0]:
		var wheel := art._cyl(root, "CartWheel",
			Vector3(side * 1.08, 0.72, 0.9), 0.72, 0.14, wood, -1.0,
			Vector3(0, 0, deg_to_rad(90)), 12, false, false)
		wheels.append(wheel)
		art._cyl(root, "CartShaft", Vector3(side * 0.55, 0.95, -2.2),
			0.06, 2.6, wood, -1.0, Vector3(deg_to_rad(84), 0, 0), 7,
			false, false)
	# ONE clean animated Horse.fbx (v0.4.1: no procedural
	# duplicate overlapping it) + merchant on the bench.
	var horse_holder := Node3D.new()
	horse_holder.name = "CaravanHorse"
	horse_holder.position = Vector3(0, 0, -3.9)
	root.add_child(horse_holder)
	var horse_model := HorseModel.build(horse_holder, 1.9)
	var merchant_holder := Node3D.new()
	merchant_holder.name = "Merchant"
	merchant_holder.position = Vector3(0.35, 1.18, -1.15)
	root.add_child(merchant_holder)
	CharacterVisuals.build_villager(merchant_holder,
		CharacterVisuals.villager_outfit(merchant_name))
	var label := art._label(root, merchant_name + " · Merchant",
		Vector3(0, 4.15, 0), Color(1, 0.9, 0.62), 0.007)
	label.visible = true
	var proxy := _proxy(root, "MerchantProxy", Vector3(0, 1.7, -0.6),
		Vector3(2.4, 2.6, 3.2), "Trade with " + merchant_name,
		"merchant:" + merchant_name)
	# Cart must not collide with its own interact proxy.
	root.add_collision_exception_with(proxy)
	# Lantern (lit at night rest) + tier-2 light.
	art._box(root, "CaravanLantern", Vector3(-1.05, 2.5, -1.2),
		Vector3(0.3, 0.42, 0.3), art._flat(Color(1.0, 0.72, 0.35), 1.8),
		false, Vector3.ZERO, false)
	var lantern := art._torch_light(root, Vector3(-1.05, 2.5, -1.2),
		Color(1.0, 0.68, 0.36), 0.0, 12.0, 2)
	# Two guards walking beside the cart.
	var guards: Array = []
	for side in [-1.0, 1.0]:
		var guard := Node3D.new()
		guard.name = "CaravanGuard"
		guard.position = Vector3(side * 1.45, 0, 0.6)
		root.add_child(guard)
		var visuals := CharacterVisuals.build_knight(guard, {
			"plume": canopy_color, "tabard_color": canopy_color,
			"armor_tier": 2, "weapon_tier": 2})
		var loco := Locomotion.new()
		loco.setup(visuals, {"amplitude_scale": 0.95})
		guards.append(loco)
	_caravans.append({
		"root": root, "route": route, "index": start_index,
		"dir": 1, "speed": 1.65, "wheels": wheels,
		"horse_model": horse_model, "guards": guards,
		"lantern": lantern, "resting": false, "name": merchant_name,
		"pause": 0.0, "proxy": proxy,
	})


func _update_caravans(delta: float) -> void:
	var night := _darkness > 0.55
	for caravan in _caravans:
		var root := caravan["root"] as CharacterBody3D
		var route: Array = caravan["route"]
		var lantern := caravan["lantern"] as OmniLight3D
		# Night rest: park at the nearest route waypoint that is
		# beside a campfire, lantern lit, until dawn. The cart
		# DRIVES there along the route (no teleporting through
		# houses): resting only holds it once it arrives.
		if night and not bool(caravan["resting"]):
			var best := 0
			var best_d := INF
			for i in route.size():
				for fire in CAMPFIRE_SPOTS:
					var d := (route[i] as Vector3).distance_to(fire)
					if d < best_d:
						best_d = d
						best = i
			caravan["rest_index"] = best
			caravan["resting"] = true
		elif not night:
			caravan["resting"] = false
		lantern.light_energy = 1.5 if night else 0.0
		var target: Vector3 = route[int(caravan["index"])]
		var to_target := target - root.global_position
		to_target.y = 0
		var dist := to_target.length()
		var moving := 0.0
		var desired := Vector3.ZERO
		if float(caravan["pause"]) > 0.0:
			caravan["pause"] = float(caravan["pause"]) - delta
		elif dist < 0.9:
			var arrived_rest := bool(caravan["resting"]) and \
				int(caravan["index"]) == int(caravan.get("rest_index", -1))
			if not arrived_rest:
				var step_dir := int(caravan["dir"])
				if bool(caravan["resting"]):
					# Head toward the rest waypoint along the route.
					step_dir = 1 if int(caravan["rest_index"]) \
						> int(caravan["index"]) else -1
				var next := int(caravan["index"]) + step_dir
				if next < 0 or next >= route.size():
					caravan["dir"] = -int(caravan["dir"])
					next = int(caravan["index"]) + int(caravan["dir"])
					caravan["pause"] = 6.0 # trade stop at route ends
				caravan["index"] = clampi(next, 0, route.size() - 1)
		else:
			var dir := to_target.normalized()
			# Obstacle avoidance: whisker raycasts ahead/left/right;
			# steer around trees, houses, rails, the patrol rider
			# and the player horse instead of clipping through.
			var steer := _avoidance_steer(root, dir, caravan)
			dir = (dir + steer).normalized()
			var speed := float(caravan["speed"])
			if steer.length() > 0.35:
				speed *= 0.55 # slow while squeezing past
			desired = dir * speed
			moving = speed
			var yaw_target := atan2(-dir.x, -dir.z)
			root.rotation.y = lerp_angle(root.rotation.y,
				yaw_target, clampf(delta * 2.2, 0.0, 1.0))
			for wheel in caravan["wheels"]:
				(wheel as Node3D).rotate_object_local(
					Vector3.RIGHT, speed * delta / 0.72)
		# Real physics: gravity + move_and_slide on layer 1, so
		# the bridge ramp carries the cart and walls/trees/rails
		# block it. Ground Y is never teleported.
		if root.is_on_floor():
			root.velocity.y = -1.0
		else:
			root.velocity.y -= 22.0 * delta
		root.velocity.x = move_toward(root.velocity.x, desired.x,
			4.0 * delta)
		root.velocity.z = move_toward(root.velocity.z, desired.z,
			4.0 * delta)
		root.move_and_slide()
		var actual_speed := Vector2(root.velocity.x,
			root.velocity.z).length()
		(caravan["horse_model"] as HorseModel).set_speed(
			actual_speed if moving > 0.0 else 0.0)
		for loco in caravan["guards"]:
			(loco as Locomotion).update(delta,
				actual_speed if moving > 0.0 else 0.0, true)


## Whisker-ray obstacle avoidance for road actors. Returns a
## lateral steering offset (0 when the road ahead is clear).
## Excludes the actor's own body + interact proxy.
func _avoidance_steer(body: CharacterBody3D, dir: Vector3,
		extra: Dictionary = {}) -> Vector3:
	var space := body.get_world_3d().direct_space_state
	if space == null:
		return Vector3.ZERO
	var exclude: Array[RID] = [body.get_rid()]
	var proxy: Variant = extra.get("proxy")
	if proxy is CollisionObject3D:
		exclude.append((proxy as CollisionObject3D).get_rid())
	var origin := body.global_position + Vector3(0, 1.0, 0) \
		+ dir * 1.6
	var side := Vector3(-dir.z, 0, dir.x)
	var steer := Vector3.ZERO
	for probe in [[dir, 4.2, 1.0], [dir + side * 0.55, 3.2, 0.7],
			[dir - side * 0.55, 3.2, 0.7]]:
		var probe_dir: Vector3 = (probe[0] as Vector3).normalized()
		var length := float(probe[1])
		var query := PhysicsRayQueryParameters3D.create(
			origin, origin + probe_dir * length, 1, exclude)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		# Only steer for things at cart height (ignore ground
		# ramps / bridge deck hits below the whiskers).
		var hit_pos: Vector3 = hit["position"]
		if hit_pos.y < body.global_position.y + 0.35:
			continue
		var closeness := 1.0 - clampf(
			origin.distance_to(hit_pos) / length, 0.0, 1.0)
		var away := origin - hit_pos
		away.y = 0
		if away.length() > 0.01:
			steer += away.normalized() * closeness \
				* float(probe[2]) * 1.6
	return steer.limit_length(1.4)


# ------------------------------------------------------------------
# Roaming AI adventurers
# ------------------------------------------------------------------

func _build_adventurers() -> void:
	var defs := [
		["Bram", Color(0.85, 0.3, 0.3), Vector3(14, 0, 96)],
		["Sera", Color(0.62, 0.45, 1.0), Vector3(-16, 0, 66)],
		["Flint", Color(0.95, 0.6, 0.25), Vector3(20, 0, 30)],
		["Yuna", Color(0.4, 0.85, 0.45), Vector3(-12, 0, -14)],
	]
	var waypoints := [Vector3(3, 0, 132), Vector3(3, 0, 108),
		Vector3(-14, 0, 84), Vector3(3, 0, 70), Vector3(3, 0, 44),
		Vector3(16, 0, 40), Vector3(3, 0, 16), Vector3(3, 0, -16),
		Vector3(3, 0, -48), Vector3(34, 0, 66), Vector3(52, 0, 96),
		Vector3(-38, 0, 112), Vector3(-52, 0, 60), Vector3(44, 0, 60)]
	for i in defs.size():
		var adv_name := String(defs[i][0])
		var color: Color = defs[i][1]
		var body := CharacterBody3D.new()
		body.name = "Adventurer" + adv_name
		body.collision_layer = 1
		body.collision_mask = 0
		var start: Vector3 = defs[i][2]
		body.position = Vector3(start.x, _ground_y(start), start.z)
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.38
		capsule.height = 1.8
		shape.shape = capsule
		shape.position = Vector3(0, 0.9, 0)
		body.add_child(shape)
		add_child(body)
		body.add_to_group("adventurers")
		var visuals := CharacterVisuals.build_knight(body, {
			"plume": color, "tabard_color": color, "cape": true,
			"cape_color": color.darkened(0.25), "armor_tier": 2,
			"weapon_tier": 2 + (i % 2)})
		var loco := Locomotion.new()
		loco.setup(visuals, {"amplitude_scale": 1.0})
		var label := art._label(body, adv_name + " · Adventurer",
			Vector3(0, 2.45, 0), Color(0.85, 0.95, 1.0), 0.006)
		label.visible = true
		_adventurers.append({
			"body": body, "loco": loco, "name": adv_name,
			"hp": 130.0, "max_hp": 130.0, "target": null,
			"waypoints": waypoints, "wp_index": i * 3 % waypoints.size(),
			"swing": 0.0, "scan": randf() * 0.4, "state": "wander",
			"speed_now": 0.0,
		})


func _update_adventurers(delta: float) -> void:
	var player := _player()
	var night := _darkness > 0.55
	for adv in _adventurers:
		if not is_instance_valid(adv["body"]):
			continue
		var body := adv["body"] as CharacterBody3D
		adv["scan"] = float(adv["scan"]) - delta
		var target: Node3D = null
		if is_instance_valid(adv["target"]):
			target = adv["target"] as Node3D
		else:
			adv["target"] = null
		# Retreat at night / low HP to the nearest campfire.
		var retreating := night or float(adv["hp"]) < 42.0
		if adv["scan"] <= 0.0:
			adv["scan"] = 0.4
			if not GameState.is_chill() and not retreating:
				target = _nearest_enemy(body.global_position, 30.0)
				adv["target"] = target
			elif GameState.is_chill():
				adv["target"] = null
				target = null
		var goal := Vector3.ZERO
		var speed := 0.0
		var overrides := {}
		if retreating:
			adv["state"] = "rest"
			goal = _nearest_campfire(body.global_position)
			if body.global_position.distance_to(goal) > 3.2:
				speed = 3.1
			else:
				adv["hp"] = minf(float(adv["max_hp"]),
					float(adv["hp"]) + delta * 9.0) # heal by the fire
		elif target != null:
			adv["state"] = "fight"
			goal = target.global_position
			var dist := body.global_position.distance_to(goal)
			if dist > 2.0:
				speed = 3.5
			else:
				# Visible swing + real damage on the monster.
				adv["swing"] = float(adv["swing"]) - delta
				var swing_t := clampf(1.0 - float(adv["swing"]) / 1.1,
					0.0, 1.0)
				var raise := sin(swing_t * PI)
				overrides["arm_r"] = Vector3(0.55 + 1.8 * raise, 0.15,
					0.35 + 0.75 * raise)
				overrides["arm_r_weight"] = 1.0
				_face(body, goal, delta)
				if float(adv["swing"]) <= 0.0:
					adv["swing"] = 1.1
					if target.has_method("take_damage"):
						target.take_damage(randf_range(15.0, 22.0),
							0.0, randf() < 0.15)
					# Monster hits back (simulated): adventurers
					# can be driven off, never killed outright.
					adv["hp"] = maxf(24.0, float(adv["hp"]) \
						- randf_range(2.0, 5.0))
		else:
			adv["state"] = "wander"
			var waypoints: Array = adv["waypoints"]
			goal = waypoints[int(adv["wp_index"])]
			if body.global_position.distance_to(goal) < 2.2:
				adv["wp_index"] = (int(adv["wp_index"]) + 1) \
					% waypoints.size()
			else:
				speed = 2.3
			# Friendly wave when the player is near (Chill promise:
			# adventurers never fight the player, ever).
			if player != null and body.global_position.distance_to(
					player.global_position) < 6.5:
				speed = 0.0
				_face(body, player.global_position, delta)
				overrides["arm_r"] = Vector3(2.6, 0.0,
					0.5 + sin(_time * 7.0) * 0.45)
				overrides["arm_r_weight"] = 1.0
		if speed > 0.0:
			var dir := goal - body.global_position
			dir.y = 0
			if dir.length() > 0.15:
				dir = dir.normalized()
				body.global_position += dir * speed * delta
				body.global_position.y = _ground_y(body.global_position)
				_face(body, body.global_position + dir, delta)
		adv["speed_now"] = speed
		(adv["loco"] as Locomotion).update(delta, speed, true, 0.0,
			overrides)


func _face(body: Node3D, target: Vector3, delta: float) -> void:
	var dir := target - body.global_position
	dir.y = 0
	if dir.length() < 0.1:
		return
	body.rotation.y = lerp_angle(body.rotation.y,
		atan2(-dir.x, -dir.z), delta * 6.0)


func _nearest_enemy(pos: Vector3, max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_d := max_dist
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy) or enemy == _dragon:
			continue
		var e := enemy as Node3D
		if e == null or ProgressManager.is_safe_position(
				e.global_position):
			continue
		var d := pos.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


func _nearest_campfire(pos: Vector3) -> Vector3:
	var best: Vector3 = CAMPFIRE_SPOTS[0]
	var best_d := INF
	for fire in CAMPFIRE_SPOTS:
		var d := pos.distance_to(fire)
		if d < best_d:
			best_d = d
			best = fire
	return best


# ------------------------------------------------------------------
# UI: merchant trade, guild desk/board, parchment ID card
# (shop_menu patterns: dim + panel + rows, pauses the world)
# ------------------------------------------------------------------

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "LivingWorldUI"
	_ui.layer = 37
	_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	_ui.visible = false
	add_child(_ui)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.06, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(dim)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.position = Vector2(-470, -340)
	_panel.size = Vector2(940, 680)
	_ui.add_child(_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)
	_title_label = MenuStyle.make_title_label("Guild", 42)
	vbox.add_child(_title_label)
	_gold_label = MenuStyle.make_label("", 26, MenuStyle.GOLD)
	_gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_gold_label)
	_message_label = MenuStyle.make_label("", 22, Color(1, 0.75, 0.6))
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_message_label)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 430)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)
	var close_button := MenuStyle.make_button("Close", 26, 60)
	close_button.pressed.connect(close_ui)
	vbox.add_child(close_button)


func _open_ui(mode: String) -> void:
	_ui_mode = mode
	_ui.visible = true
	get_tree().paused = true
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.play_sfx("board_open", -7.0)
	_refresh_ui()


func close_ui() -> void:
	_ui.visible = false
	_ui_mode = ""
	get_tree().paused = false
	if not TouchControls.is_touch_platform() \
			and GameState.session_started:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_ui_open() -> bool:
	return _ui != null and _ui.visible


func open_merchant(merchant_name: String) -> void:
	_merchant_name = merchant_name
	_message_label.text = "Fine wares, fair prices, %s!" \
		% GameState.player_name
	_open_ui("merchant")


func open_guild() -> void:
	_message_label.text = "Receptionist Mira smiles. " \
		+ "\"Welcome, %s.\"" % GameState.player_name
	_open_ui("guild")


func open_id_card() -> void:
	_message_label.text = ""
	_open_ui("idcard")


## Buy/sell go through ProgressManager so gold/inventory/save
## agree with every other shop. Returns "" or a failure reason.
func buy_item(item_id: String) -> String:
	var error := ProgressManager.buy("item", item_id)
	_message_label.text = error if error != "" else "Thank you!"
	if error != "":
		AudioManager.play_sfx("shop_error", -6.0)
	_refresh_ui()
	return error


func sell_item(item_id: String) -> String:
	var error := ProgressManager.sell(item_id)
	_message_label.text = error if error != "" else "Sold!"
	if error != "":
		AudioManager.play_sfx("shop_error", -6.0)
	_refresh_ui()
	return error


func _refresh_ui() -> void:
	if _rows == null:
		return
	for child in _rows.get_children():
		child.queue_free()
	_gold_label.text = "Gold: %d" % QuestManager.gold
	match _ui_mode:
		"merchant":
			_title_label.text = "🧺 " + _merchant_name
			_add_header("Buy")
			for item_id in ["health_potion", "stamina_potion",
					"mana_potion", "bread", "tonic", "arrows"]:
				var item: Dictionary = ProgressManager.ITEMS[item_id]
				var id_copy: String = item_id
				_add_row("%s %s (have %d)" % [item["icon"],
						item["name"],
						ProgressManager.item_count(item_id)],
					String(item["desc"]),
					"Buy · %d gold" % int(item["price"]), true,
					func() -> void: buy_item(id_copy))
			_add_header("Sell loot")
			for item_id in ["goblin_tooth", "goblin_ear",
					"glowing_mushroom", "star_crystal", "gold_bar",
					"demon_crown", "health_potion", "bread"]:
				var count := ProgressManager.item_count(item_id)
				if count <= 0:
					continue
				var item: Dictionary = ProgressManager.ITEMS[item_id]
				var id_copy: String = item_id
				_add_row("%s %s ×%d" % [item["icon"], item["name"],
						count], String(item["desc"]),
					"Sell · %d gold" % int(item["sell"]), true,
					func() -> void: sell_item(id_copy))
		"guild":
			_title_label.text = "⚔ Adventurers' Guild"
			if not bool(guild["registered"]):
				_add_row("Register as an adventurer",
					"Rank F to start. Your ID card records every "
					+ "kill, boss and bounty automatically.",
					"Register · Rank F", true,
					func() -> void:
						register_guild()
						_refresh_ui())
			else:
				_add_row("Guild ID Card",
					"%s · %s · Rank %s" % [GameState.player_name,
						ClassManager.display_name(
							ProgressManager.character_class),
						rank_letter()],
					"View Card", true,
					func() -> void: open_id_card())
			_add_header("Bounty contracts")
			for entry in BOUNTIES:
				var def: Dictionary = entry
				var active := String(guild["active_bounty"]) \
					== String(def["id"])
				var bounty_id := String(def["id"])
				_add_row("📜 %s — slay %d %s" % [def["name"],
						int(def["count"]), String(def["type"])],
					"Reward: %d gold · %d rank XP%s" % [
						int(def["gold"]), int(def["rank_xp"]),
						" · ACTIVE %d/%d" % [
							int(guild["bounty_progress"]),
							int(def["count"])] if active else ""],
					"Active" if active else "Accept",
					not active and bool(guild["registered"]),
					func() -> void:
						accept_bounty(bounty_id)
						_refresh_ui())
		"idcard":
			_title_label.text = "🪪 Adventurer ID Card"
			_add_id_card_rows()


func _add_id_card_rows() -> void:
	var card := id_card_data()
	var accent: Color = card["class_color"]
	# Parchment card: class-colour portrait block + live fields.
	var card_panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.93, 0.86, 0.68)
	style.border_color = accent
	style.set_border_width_all(6)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(22)
	card_panel.add_theme_stylebox_override("panel", style)
	_rows.add_child(card_panel)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 22)
	card_panel.add_child(hbox)
	var portrait := ColorRect.new()
	portrait.color = accent
	portrait.custom_minimum_size = Vector2(150, 190)
	hbox.add_child(portrait)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 6)
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(fields)
	var ink := Color(0.2, 0.14, 0.08)
	var lines := [
		"ADVENTURERS' GUILD — OFFICIAL ID",
		"Name:  %s" % card["name"],
		"Class:  %s" % card["class"],
		"Rank:  %s   (rank XP %d)" % [card["rank"], card["rank_xp"]] \
			if bool(card["registered"]) \
			else "Rank:  — register at the guild desk —",
		"Level:  %d   (XP %d/%d)" % [card["level"], card["xp"],
			card["xp_next"]],
		"Monsters slain:  %d" % card["kills"],
		"Bosses felled:  %d" % card["bosses"],
		"Bounties completed:  %d" % card["bounties"],
	]
	if String(card["active_bounty"]) != "":
		var def := bounty_def(String(card["active_bounty"]))
		lines.append("Active bounty:  %s (%d/%d)" % [def["name"],
			card["bounty_progress"], int(def["count"])])
	for i in lines.size():
		fields.add_child(MenuStyle.make_label(String(lines[i]),
			30 if i == 0 else 26, ink))


func _add_header(text: String) -> void:
	_rows.add_child(MenuStyle.make_label(text, 26, MenuStyle.GOLD))


func _add_row(title: String, desc: String, button_text: String,
		enabled: bool, action: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_rows.add_child(row)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(texts)
	texts.add_child(MenuStyle.make_label(title, 24))
	texts.add_child(MenuStyle.make_label(desc, 19,
		Color(1, 1, 1, 0.7)))
	var button := MenuStyle.make_button(button_text, 22, 56)
	button.custom_minimum_size = Vector2(220, 56)
	button.disabled = not enabled
	button.pressed.connect(action)
	row.add_child(button)


## Inject "Guild ID Card" buttons into the pause panel and the
## BAG (adventure) menu at runtime — no edits to hud.gd /
## adventure_menu.gd needed, and parallel work there is safe.
func _inject_menu_buttons() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	for child in hud.get_children():
		if child is PanelContainer:
			var vbox := child.get_child(0) as VBoxContainer
			if vbox != null and vbox.get_child_count() > 3:
				var button := MenuStyle.make_button(
					"Guild ID Card", 26, 62)
				button.pressed.connect(func() -> void:
					hud.set_pause_visible(false)
					open_id_card())
				vbox.add_child(button)
				vbox.move_child(button, vbox.get_child_count() - 2)
				break # pause panel only, not the mission board
	var bag := get_tree().get_first_node_in_group("adventure_menu")
	if bag != null:
		for child in bag.get_children():
			if child is PanelContainer:
				var vbox := child.get_child(0) as VBoxContainer
				if vbox != null and vbox.get_child_count() > 2:
					var button := MenuStyle.make_button(
						"🪪 Guild ID Card", 24, 56)
					button.pressed.connect(func() -> void:
						bag.visible = false
						open_id_card())
					vbox.add_child(button)
					vbox.move_child(button,
						vbox.get_child_count() - 2)
					break


# ------------------------------------------------------------------
# Per-frame drivers (cheap: 2 caravans, 4 adventurers, dragon)
# ------------------------------------------------------------------

## Caravans are CharacterBody3D: drive them on physics ticks.
func _physics_process(delta: float) -> void:
	_update_caravans(delta)


func _process(delta: float) -> void:
	_time += delta
	_dark_timer -= delta
	if _dark_timer <= 0.0:
		_dark_timer = 0.5
		_darkness = _darkness_now()
	_update_dragon(delta)
	_update_flyer(delta)
	_update_adventurers(delta)
	for entry in _wisps:
		var wisp := entry[0] as Node3D
		if not is_instance_valid(wisp):
			continue
		var base: Vector3 = entry[1]
		var phase: float = entry[2]
		wisp.position = base + Vector3(
			sin(_time * 0.16 + phase) * 3.2,
			sin(_time * 0.4 + phase * 2.0) * 0.35,
			cos(_time * 0.13 + phase) * 3.2)
	# Wolf gait bob (EnemyAI locomotion is biped-shaped; the
	# quadruped body bobs/pitches with speed instead).
	for wolf in _wolves:
		if not is_instance_valid(wolf):
			continue
		var body := wolf as CharacterBody3D
		var visuals := body.get_node_or_null("Visuals") as Node3D
		if visuals == null:
			continue
		var speed := Vector2(body.velocity.x, body.velocity.z).length()
		visuals.position.y = absf(sin(_time * 9.0)) * 0.09 \
			* clampf(speed / 4.0, 0.0, 1.0)
		visuals.rotation.x = sin(_time * 9.0) * 0.05 \
			* clampf(speed / 4.0, 0.0, 1.0)
