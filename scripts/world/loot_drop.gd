class_name LootDrop
extends Node3D
## LootDrop — physical pickup that pops out of a dead enemy / chest.
##
##   LootDrop.spawn(world, enemy.global_position + Vector3(0, 0.8, 0),
##       "gold_coin", 3, "", "Gold Coins")
##   LootDrop.spawn(world, pos, "potion", 1, "health_potion", "Health Potion")
##   LootDrop.spawn(world, pos, "weapon", 2, "steel_sword", "Steel Sword")
##
## Kinds (mesh + colour): copper / silver / gold_coin / coin (coin
## disc), potion (bottle, red health / blue stamina), item / crystal
## (glowing crystal), key (gold key), crown, sword / weapon
## (CharacterVisuals sword, tier from amount), shield. Anything
## else falls back to a crystal.
##
## Behaviour: arcs out with gravity, bounces on the ground
## (y = ground_y, default 0.35), then bobs and spins with sparkles.
## When the player (group "player") comes within 1.6 m it magnets
## into them and collects; interact(player) / get_interact_prompt()
## also work for the USE ray. Collecting calls
## ProgressManager.collect_loot(kind, amount, item_id, label) when
## that method exists (it plays the pickup sound itself), emits
## `collected`, and frees the drop.

signal collected(drop: LootDrop)

const GROUND_Y: float = 0.35
const MAGNET_RADIUS: float = 1.6
const COLLECT_RADIUS: float = 0.6
const GRAVITY: float = 13.0

var kind: String = "gold_coin"
var amount: int = 1
var item_id: String = ""
var label: String = ""
var ground_y: float = GROUND_Y

var _visual: Node3D
var _velocity: Vector3 = Vector3.ZERO
var _settled: bool = false
var _magneting: bool = false
var _magnet_speed: float = 0.0
var _collected: bool = false
var _age: float = 0.0
var _phase: float = 0.0
var _player: Node3D
var _glow_color: Color = Color(1.0, 0.82, 0.3)


## Create a drop under `parent` at `pos` with a random scatter
## offset and pop-out velocity. Returns the drop.
static func spawn(parent: Node, pos: Vector3, p_kind: String,
		p_amount: int, p_item_id: String, p_label: String) -> LootDrop:
	var drop := LootDrop.new()
	parent.add_child(drop)
	var angle := randf() * TAU
	var scatter := Vector3(cos(angle), 0.0, sin(angle)) \
		* randf_range(0.15, 0.65)
	if drop.is_inside_tree():
		drop.global_position = pos + scatter + Vector3(0, 0.15, 0)
	else:
		drop.position = pos + scatter + Vector3(0, 0.15, 0)
	drop.setup(p_kind, p_amount, p_item_id, p_label)
	drop._velocity = scatter.normalized() * randf_range(0.8, 1.6) \
		+ Vector3(0, randf_range(2.6, 3.6), 0)
	drop._settled = false
	return drop


func _init() -> void:
	name = "LootDrop"
	_phase = randf() * TAU


func _ready() -> void:
	add_to_group("loot_drops")
	if _visual == null:
		setup(kind, amount, item_id, label)


## (Re)build the drop for a kind. Safe before or after entering
## the tree; called by spawn().
func setup(p_kind: String, p_amount: int, p_item_id: String,
		p_label: String) -> void:
	kind = p_kind
	amount = p_amount
	item_id = p_item_id
	label = p_label
	add_to_group("loot_drops")
	if _visual != null:
		remove_child(_visual)
		_visual.queue_free()
	for extra_name in ["Sparkles", "LootLabel"]:
		var extra := get_node_or_null(extra_name)
		if extra != null:
			remove_child(extra)
			extra.queue_free()
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_glow_color = _build_visual()
	_add_sparkles(_glow_color)
	_add_interact_area()
	if label != "" and not _is_coin():
		_add_label()


func get_interact_prompt() -> String:
	if _collected:
		return ""
	return "Pick up %s" % _display_name()


func interact(_player_node: Node = null) -> bool:
	if _collected:
		return false
	_collect()
	return true


func _display_name() -> String:
	if label != "":
		return label
	match kind:
		"copper":
			return "%d Copper" % amount
		"silver":
			return "%d Silver" % amount
		"gold_coin", "coin":
			return "%d Gold Coins" % amount
		"potion":
			return "Potion"
		"key":
			return "Key"
		"crown":
			return "Crown"
		"sword", "weapon":
			return "Sword"
		"shield":
			return "Shield"
		_:
			return "Loot"


func _is_coin() -> bool:
	return kind in ["copper", "silver", "gold_coin", "coin"] \
		or kind.contains("coin")


func _process(delta: float) -> void:
	if _collected:
		return
	_age += delta
	if _visual != null:
		_visual.rotation.y += delta * (5.0 if _magneting else 2.3)
	if _magneting:
		_update_magnet(delta)
		return
	if not _settled:
		_velocity.y -= GRAVITY * delta
		position += _velocity * delta
		if position.y <= ground_y:
			position.y = ground_y
			if _velocity.y < -1.4:
				_velocity.y = -_velocity.y * 0.38
				_velocity.x *= 0.55
				_velocity.z *= 0.55
			else:
				_velocity = Vector3.ZERO
				_settled = true
	elif _visual != null:
		_visual.position.y = sin(_age * 2.6 + _phase) * 0.07
	# Magnet once the pop-out has had a moment to read.
	if _age > 0.35:
		var player := _find_player()
		if player != null and global_position.distance_to(
				player.global_position) <= MAGNET_RADIUS:
			_magneting = true
			_magnet_speed = 3.5


func _update_magnet(delta: float) -> void:
	var player := _find_player()
	if player == null:
		_magneting = false
		return
	var target := player.global_position + Vector3(0, 0.25, 0)
	_magnet_speed = minf(_magnet_speed + delta * 22.0, 11.0)
	global_position = global_position.move_toward(
		target, _magnet_speed * delta)
	if global_position.distance_to(target) <= COLLECT_RADIUS:
		_collect()


func _find_player() -> Node3D:
	if _player != null and is_instance_valid(_player):
		return _player
	_player = null
	if is_inside_tree():
		_player = get_tree().get_first_node_in_group("player") as Node3D
	return _player


## Autoload lookup by tree path (not the global identifier) so
## this script also compiles in bare headless test scenes.
func _autoload(autoload_name: String) -> Node:
	if is_inside_tree():
		return get_tree().root.get_node_or_null(autoload_name)
	return null


func _collect() -> void:
	if _collected:
		return
	_collected = true
	collected.emit(self)
	if is_inside_tree():
		CombatVFX.burst(self, Vector3.ZERO, _glow_color, 14, 2.0)
	var progress := _autoload("ProgressManager")
	if progress != null and progress.has_method("collect_loot"):
		progress.call("collect_loot", kind, amount, item_id, label)
	else:
		# No progression hook: still give pickup feedback.
		var audio := _autoload("AudioManager")
		if audio != null and audio.has_method("play_sfx"):
			audio.call("play_sfx", "loot_pickup")
	queue_free()


# ------------------------------------------------------------------
# Visual construction (rounded primitives only, glowing materials)
# ------------------------------------------------------------------

func _build_visual() -> Color:
	var k := kind.to_lower()
	var id := item_id.to_lower()
	if k == "copper" or k.contains("copper"):
		return _build_coin(Color(0.85, 0.48, 0.26))
	if k == "silver" or k.contains("silver"):
		return _build_coin(Color(0.85, 0.88, 0.94))
	if _is_coin() or k == "gold":
		return _build_coin(Color(1.0, 0.78, 0.25))
	if k.contains("potion") or id.contains("potion"):
		var blue := k.contains("stamina") or k.contains("mana") \
			or k.contains("blue") or id.contains("stamina") \
			or id.contains("mana")
		return _build_potion(
			Color(0.25, 0.55, 1.0) if blue else Color(0.95, 0.2, 0.25))
	if k.contains("key") or id.contains("key"):
		return _build_key()
	if k.contains("crown") or id.contains("crown"):
		return _build_crown()
	if k.contains("shield"):
		CharacterVisuals.build_shield(_visual, Vector3(0, 0.05, 0),
			Vector3(0, PI, 0))
		return Color(0.45, 0.65, 1.0)
	if k.contains("sword") or k == "weapon" or id.contains("sword") \
			or id.contains("blade"):
		var tier := clampi(amount, 0, 4)
		if id.contains("flame"):
			tier = 4
		elif id.contains("knight"):
			tier = 3
		elif id.contains("steel"):
			tier = 2
		elif id.contains("iron"):
			tier = 1
		elif id.contains("wooden"):
			tier = 0
		elif k.contains("sword") and amount <= 1:
			tier = 2
		CharacterVisuals.build_sword_tier(_visual, Vector3(0, -0.28, 0),
			Vector3(0, 0, deg_to_rad(-18)), tier)
		return Color(0.9, 0.85, 0.6)
	return _build_crystal()


func _glow(color: Color, emission: float = 0.85) -> Material:
	return PixelMaterials.flat(color, emission)


func _mesh(parent: Node, mesh: Mesh, pos: Vector3,
		rot: Vector3 = Vector3.ZERO,
		scale_vec: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.rotation = rot
	instance.scale = scale_vec
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _sphere(parent: Node, pos: Vector3, radius: float, material: Material,
		scale_vec: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 10
	mesh.material = material
	return _mesh(parent, mesh, pos, Vector3.ZERO, scale_vec)


func _cyl(parent: Node, pos: Vector3, radius: float, height: float,
		material: Material, top_radius: float = -1.0,
		rot: Vector3 = Vector3.ZERO, segments: int = 16) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.material = material
	return _mesh(parent, mesh, pos, rot)


func _torus(parent: Node, pos: Vector3, inner: float, outer: float,
		material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 24
	mesh.ring_segments = 10
	mesh.material = material
	return _mesh(parent, mesh, pos, rot)


func _build_coin(color: Color) -> Color:
	var mat := _glow(color, 0.55)
	var face := Vector3(deg_to_rad(90), 0, 0)
	_cyl(_visual, Vector3.ZERO, 0.23, 0.06, mat, -1.0, face, 24)
	_cyl(_visual, Vector3(0, 0, -0.012), 0.17, 0.07,
		_glow(color.lightened(0.22), 0.7), -1.0, face, 24)
	_torus(_visual, Vector3.ZERO, 0.19, 0.235,
		_glow(color.darkened(0.18), 0.4))
	_sphere(_visual, Vector3(0, 0, -0.05), 0.07,
		_glow(color.lightened(0.35), 0.9), Vector3(1, 1, 0.45))
	return color


func _build_potion(color: Color) -> Color:
	var glass := _glow(color, 0.95)
	_sphere(_visual, Vector3(0, -0.06, 0), 0.21, glass,
		Vector3(1, 1.08, 1))
	_sphere(_visual, Vector3(-0.07, 0.03, -0.15), 0.055,
		_glow(Color.WHITE, 0.7), Vector3(1, 1.5, 0.5))
	_cyl(_visual, Vector3(0, 0.2, 0), 0.075, 0.2, glass, 0.095)
	_torus(_visual, Vector3(0, 0.3, 0), 0.07, 0.105,
		_glow(color.darkened(0.25), 0.5), Vector3(deg_to_rad(90), 0, 0))
	_cyl(_visual, Vector3(0, 0.36, 0), 0.07, 0.12,
		PixelMaterials.flat(Color(0.72, 0.52, 0.3)), 0.058)
	return color


func _build_crystal() -> Color:
	var color := Color(0.45, 0.85, 1.0)
	if item_id.contains("star") or kind.contains("star"):
		color = Color(0.75, 0.55, 1.0)
	var mat := _glow(color, 1.25)
	var top := _cyl(_visual, Vector3(0, 0.14, 0), 0.16, 0.42, mat, 0.01,
		Vector3.ZERO, 6)
	top.scale = Vector3(1, 1, 0.72)
	var bottom := _cyl(_visual, Vector3(0, -0.16, 0), 0.01, 0.3, mat, 0.16,
		Vector3.ZERO, 6)
	bottom.scale = Vector3(1, 1, 0.72)
	for side in [-1.0, 1.0]:
		var shard := _cyl(_visual, Vector3(side * 0.17, -0.08, 0.04),
			0.07, 0.3, _glow(color.lightened(0.2), 1.0), 0.008,
			Vector3(0, 0, side * deg_to_rad(-24)), 6)
		shard.scale = Vector3(1, 1, 0.72)
	return color


func _build_key() -> Color:
	var gold := PixelMaterials.named("gold")
	var glow_gold := _glow(Color(1.0, 0.8, 0.3), 0.6)
	_torus(_visual, Vector3(-0.24, 0.08, 0), 0.11, 0.17, glow_gold)
	_sphere(_visual, Vector3(-0.24, 0.08, 0), 0.045,
		_glow(Color(0.9, 0.25, 0.3), 0.9))
	_cyl(_visual, Vector3(0.08, 0.08, 0), 0.042, 0.52, gold, -1.0,
		Vector3(0, 0, deg_to_rad(90)))
	_torus(_visual, Vector3(-0.02, 0.08, 0), 0.045, 0.075, glow_gold,
		Vector3(0, deg_to_rad(90), 0))
	for i in 2:
		_cyl(_visual, Vector3(0.24 + i * 0.11, -0.02, 0), 0.035,
			0.16 - i * 0.045, gold, 0.03)
	_visual.rotation.z = deg_to_rad(-14)
	return Color(1.0, 0.8, 0.3)


func _build_crown() -> Color:
	var gold := PixelMaterials.named("gold")
	var glow_gold := _glow(Color(1.0, 0.8, 0.3), 0.55)
	_cyl(_visual, Vector3(0, -0.04, 0), 0.27, 0.17, gold, 0.25,
		Vector3.ZERO, 20)
	_torus(_visual, Vector3(0, -0.12, 0), 0.23, 0.29, glow_gold,
		Vector3(deg_to_rad(90), 0, 0))
	for i in 6:
		var angle := TAU * float(i) / 6.0
		var pos := Vector3(cos(angle) * 0.24, 0.14, sin(angle) * 0.24)
		_cyl(_visual, pos, 0.055, 0.26, glow_gold, 0.006, Vector3.ZERO, 8)
		_sphere(_visual, pos + Vector3(0, 0.16, 0), 0.04,
			_glow(Color(0.9, 0.2, 0.3) if i % 2 == 0
				else Color(0.3, 0.6, 1.0), 1.1))
	_sphere(_visual, Vector3(0, -0.02, -0.27), 0.06,
		_glow(Color(0.9, 0.2, 0.3), 1.2), Vector3(1, 1.25, 0.5))
	return Color(1.0, 0.82, 0.3)


func _add_sparkles(color: Color) -> void:
	var particles := GPUParticles3D.new()
	particles.name = "Sparkles"
	particles.amount = 10
	particles.lifetime = 1.15
	particles.local_coords = false
	particles.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.3
	process.direction = Vector3(0, 1, 0)
	process.spread = 35.0
	process.initial_velocity_min = 0.18
	process.initial_velocity_max = 0.42
	process.gravity = Vector3.ZERO
	process.scale_min = 0.5
	process.scale_max = 1.1
	process.color = Color(color.r, color.g, color.b, 0.9)
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(0.055, 0.055)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = material
	particles.draw_pass_1 = quad
	add_child(particles)
	particles.emitting = true


## Invisible sphere so the interact ray can target the drop
## (collider's parent is this node, which has interact()).
func _add_interact_area() -> void:
	if get_node_or_null("InteractArea") != null:
		return
	var area := Area3D.new()
	area.name = "InteractArea"
	area.collision_layer = 1
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.5
	shape.shape = sphere
	area.add_child(shape)
	add_child(area)


func _add_label() -> void:
	var text := Label3D.new()
	text.name = "LootLabel"
	text.text = label
	text.position = Vector3(0, 0.62, 0)
	text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	text.no_depth_test = true
	text.font_size = 48
	text.pixel_size = 0.0032
	text.modulate = Color(1.0, 0.94, 0.78)
	text.outline_size = 10
	text.outline_modulate = Color(0.08, 0.05, 0.02, 0.9)
	text.render_priority = 15
	add_child(text)
