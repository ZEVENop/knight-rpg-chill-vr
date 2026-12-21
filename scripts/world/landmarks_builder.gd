class_name LandmarksBuilder
extends Node3D
## LandmarksBuilder — v0.3.1 graphic landmarks pass (external builder,
## one hook node from main.gd; no other system files touched).
##
## Builds, from the user's reference frames:
##  * Giant glowing-blue SKULL GATE over the Stone Dungeon approach
##    (28,-79.5): bone cranium, red gem eyes, jaw/teeth doorway.
##  * Swirling purple PORTAL in dead-tree woods west of the fortress
##    road (-18,-62): rotating rings + particles + hum; USE teleports
##    to the fortress approach viewpoint (0,-72).
##  * Jagged DARK CASTLE vista dressing behind the fortress
##    (z -122..-140, tall spires, crimson windows) framed under the
##    Demon Moon, with a cobblestone pine path up the fortress road.
##  * Dark medieval PINE/OAK trees (cone foliage, falling
##    leaves) in Emberford + Willowmere.
##  * Dense tall PINES along the forest road (quality-scaled count).
## Also hosts WeatherSystem, MonsterVisuals spawns and the FPP hands
## overlay as children so main.gd needs exactly one added node.
##
## Perf: shared materials/meshes where practical, visibility ranges on
## everything, lights registered in "quality_lights", extra decor in
## "decor_density", petal/portal particles quality-scaled + culled by
## distance checks throttled to 2x/sec, no per-frame allocations
## (ring rotation + eye pulse only, and only when near).

const WeatherScript := preload("res://scripts/world/weather_system.gd")
const MonsterScript := preload("res://scripts/characters/monster_visuals.gd")
const HandsScript := preload("res://scripts/ui/fpp_hands_overlay.gd")

const SKULL_POS := Vector3(28, 0, -79.5)
const PORTAL_POS := Vector3(-18, 0, -62)
const PORTAL_DEST := Vector3(0, 0.4, -72)

var _rng := RandomNumberGenerator.new()
var _mats: Dictionary = {}
var _portal_rings: Array = []       # [Node3D, speed]
var _portal_particles: GPUParticles3D
var _portal_label: Label3D
var _portal_hum: AudioStreamPlayer3D
var _eye_lights: Array = []
var _petal_emitters: Array = []
var _time: float = 0.0
var _check_timer: float = 0.0
var _near_portal: bool = false
var _teleport_cooldown: float = 0.0
var _pine_instances: Array = []  # [pos, scale, yaw, decor]


func _ready() -> void:
	_rng.seed = 20261222
	add_to_group("landmarks")
	_build_skull_gate()
	_build_portal()
	_build_castle_vista()
	_build_dark_trees()
	_build_pine_road()
	_flush_pines()
	# Sibling systems hosted here (single main.gd hook).
	var weather := Node3D.new()
	weather.name = "WeatherSystem"
	weather.set_script(WeatherScript)
	add_child(weather)
	var monsters := Node3D.new()
	monsters.name = "MonsterVisuals"
	monsters.set_script(MonsterScript)
	add_child(monsters)
	var hands := CanvasLayer.new()
	hands.name = "FppHandsOverlay"
	hands.set_script(HandsScript)
	add_child(hands)
	Settings.settings_changed.connect(func(_k: String) -> void:
		_apply_quality())
	_apply_quality()
	_clear_road_stones()
	# Atmosphere: mushroom spores + fortress ash wisps (cheap,
	# tier-scaled inside CombatVFX, perf-culled by distance).
	CombatVFX.spores(self, Vector3(53, 1.0, 96), 30, 14.0)
	CombatVFX.spores(self, Vector3(46, 1.0, 112), 22, 10.0)
	CombatVFX.wisps(self, Vector3(0, 1.4, -96), Color(0.62, 0.6, 0.7, 0.45), 26, 16.0)
	CombatVFX.wisps(self, Vector3(0, 2.0, -112), Color(0.55, 0.5, 0.65, 0.4), 22, 13.0)


## Existing road-edge stones read as giant white spheres ON the
## cobble path; push any near the fortress road centreline aside.
func _clear_road_stones() -> void:
	var world := get_parent()
	if world == null:
		return
	var stack: Array = [world]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		var is_road_rock: bool = node is MeshInstance3D \
			and node.get_parent() != null \
			and node.get_parent().name == "ForestMeadow" \
			and (node as MeshInstance3D).mesh is SphereMesh
		if node is Node3D and (node.name.begins_with("RoadStone")
				or is_road_rock):
			var stone := node as Node3D
			if absf(stone.global_position.x) < 5.4 \
					and stone.global_position.z < -24.0:
				stone.global_position.x = signf(
					stone.global_position.x + 0.01) * 5.6
				stone.scale *= 0.55


func _process(delta: float) -> void:
	_time += delta
	_teleport_cooldown = maxf(0.0, _teleport_cooldown - delta)
	# Portal rings always spin (2 nodes, trivial); eye pulse cheap.
	for entry in _portal_rings:
		(entry[0] as Node3D).rotation.z += delta * float(entry[1])
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = 0.5
		_distance_checks()
	if _near_portal and _teleport_cooldown <= 0.0 \
			and Input.is_action_just_pressed("interact") \
			and GameState.session_started \
			and not GameState.controls_locked:
		_teleport_player()


func _distance_checks() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var p := player.global_position
	_near_portal = p.distance_to(PORTAL_POS) < 3.4
	if _portal_label != null:
		_portal_label.visible = _near_portal
	if _portal_particles != null:
		_portal_particles.emitting = p.distance_to(PORTAL_POS) < 55.0
	if _portal_hum != null:
		_portal_hum.stream_paused = p.distance_to(PORTAL_POS) > 40.0
	# Skull eye glow only pulses when the gate is in view range.
	var eye_on := p.distance_to(SKULL_POS) < 70.0
	for light in _eye_lights:
		(light as OmniLight3D).visible = eye_on
	# Falling leaves only near their village.
	for emitter in _petal_emitters:
		var e := emitter as GPUParticles3D
		e.emitting = p.distance_to(e.global_position) < 30.0


func _teleport_player() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	_teleport_cooldown = 2.0
	player.global_position = PORTAL_DEST
	if "velocity" in player:
		player.set("velocity", Vector3.ZERO)
	AudioManager.play_sfx("discover", -4.0)
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast("🌀 The portal spits you out before the Dark Fortress…")


func _apply_quality() -> void:
	var tier := Settings.effective_tier()
	if _portal_particles != null:
		_portal_particles.amount = [12, 24, 40, 64][tier]
	for emitter in _petal_emitters:
		(emitter as GPUParticles3D).amount = [6, 10, 16, 24][tier]


# ------------------------------------------------------------------
# Shared primitive helpers (organic shapes only: spheres/capsules/
# cylinders/tori — boxes only for architecture slabs/windows).
# ------------------------------------------------------------------

func _mat(key: String, color: Color, emission: float = 0.0) -> Material:
	if not _mats.has(key):
		_mats[key] = PixelMaterials.flat(color, emission)
	return _mats[key]


func _named_mat(tex: String, uv: Vector3, tint: Color) -> Material:
	var key := tex + str(uv) + str(tint)
	if not _mats.has(key):
		_mats[key] = PixelMaterials.named(tex, uv, tint)
	return _mats[key]


func _mi(parent: Node, node_name: String, mesh: Mesh, pos: Vector3,
		rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE,
		vis_end: float = 85.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	mi.visibility_range_end = vis_end
	mi.visibility_range_end_margin = 10.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _sphere(parent: Node, node_name: String, pos: Vector3, radius: float,
		mat: Material, scl: Vector3 = Vector3.ONE,
		vis_end: float = 85.0) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 8
	mesh.material = mat
	return _mi(parent, node_name, mesh, pos, Vector3.ZERO, scl, vis_end)


func _capsule(parent: Node, node_name: String, pos: Vector3, radius: float,
		height: float, mat: Material, rot: Vector3 = Vector3.ZERO,
		vis_end: float = 85.0) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 5
	mesh.material = mat
	return _mi(parent, node_name, mesh, pos, rot, Vector3.ONE, vis_end)


func _cyl(parent: Node, node_name: String, pos: Vector3, top_r: float,
		bottom_r: float, height: float, mat: Material,
		rot: Vector3 = Vector3.ZERO, segments: int = 10,
		vis_end: float = 85.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_r
	mesh.bottom_radius = bottom_r
	mesh.height = height
	mesh.radial_segments = segments
	mesh.material = mat
	return _mi(parent, node_name, mesh, pos, rot, Vector3.ONE, vis_end)


func _box(parent: Node, node_name: String, pos: Vector3, size: Vector3,
		mat: Material, rot: Vector3 = Vector3.ZERO,
		vis_end: float = 110.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	return _mi(parent, node_name, mesh, pos, rot, Vector3.ONE, vis_end)


func _torus(parent: Node, node_name: String, pos: Vector3, inner: float,
		outer: float, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 36
	mesh.ring_segments = 10
	mesh.material = mat
	return _mi(parent, node_name, mesh, pos, rot, Vector3.ONE, 120.0)


func _light(parent: Node, pos: Vector3, color: Color, energy: float,
		range_m: float, tier: int = 1) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = range_m
	light.shadow_enabled = false
	light.set_meta("tier", tier)
	light.add_to_group("quality_lights")
	parent.add_child(light)
	return light


func _collide(parent: Node, pos: Vector3, size: Vector3,
		rot: Vector3 = Vector3.ZERO) -> void:
	var body := StaticBody3D.new()
	body.name = "LandmarkCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = pos
	shape.rotation = rot
	body.add_child(shape)
	parent.add_child(body)


func _label(parent: Node, text: String, pos: Vector3, color: Color,
		pixel: float = 0.0045) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = pos
	label.font_size = 72
	label.pixel_size = pixel
	label.modulate = color
	label.outline_size = 10
	label.outline_modulate = Color(0.05, 0.03, 0.08, 0.9)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.visibility_range_end = 60.0
	parent.add_child(label)
	return label


# ------------------------------------------------------------------
# 1. Skull Gate — giant glowing blue skull over the dungeon approach.
#    Faces +Z (south, toward the approaching player). Jaw = doorway.
# ------------------------------------------------------------------

func _build_skull_gate() -> void:
	var gate := Node3D.new()
	gate.name = "SkullGate"
	gate.position = SKULL_POS
	gate.scale = Vector3.ONE * 1.22
	add_child(gate)
	var bone := _mat("skull_bone", Color(0.72, 0.82, 1.0), 0.38)
	var bone_dark := _mat("bone_dark", Color(0.42, 0.52, 0.78), 0.18)
	var socket := _mat("socket", Color(0.02, 0.03, 0.10))
	var gem := _mat("gem_red", Color(1.0, 0.10, 0.16), 3.2)
	var glow_blue := _mat("skull_glow", Color(0.30, 0.62, 1.0), 2.0)
	# Cranium: big rounded dome + brow + cheek masses.
	_sphere(gate, "Cranium", Vector3(0, 7.6, 0), 4.3, bone,
		Vector3(1.12, 1.02, 0.92))
	_sphere(gate, "Brow", Vector3(0, 6.9, 2.6), 2.5, bone,
		Vector3(1.55, 0.62, 0.8))
	for side in [-1.0, 1.0]:
		_sphere(gate, "Cheek", Vector3(side * 3.1, 4.9, 1.9), 1.85, bone,
			Vector3(0.95, 1.25, 0.95))
		# Eye socket (dark pit) + red gem eye + blue rim glow ring.
		_sphere(gate, "EyeSocket", Vector3(side * 1.95, 6.55, 3.35), 1.18,
			socket, Vector3(1.0, 1.15, 0.55))
		_sphere(gate, "GemEye", Vector3(side * 1.95, 6.55, 3.85), 0.62,
			gem, Vector3(1, 1, 0.7))
		_torus(gate, "EyeGlowRing", Vector3(side * 1.95, 6.55, 3.55),
			1.02, 1.24, glow_blue, Vector3(deg_to_rad(90), 0, 0))
		var eye_light := _light(gate, Vector3(side * 1.95, 6.4, 4.6),
			Color(1.0, 0.22, 0.28), 1.6, 13.0, 1)
		_eye_lights.append(eye_light)
		# Horn-like bone spikes sweeping from the temples.
		_cyl(gate, "TempleHorn", Vector3(side * 4.6, 8.6, 0.4), 0.03, 0.42,
			3.4, bone_dark, Vector3(0, 0, side * deg_to_rad(58)), 10)
		_cyl(gate, "CheekSpike", Vector3(side * 4.4, 5.2, 1.2), 0.02, 0.3,
			2.2, bone_dark, Vector3(0, 0, side * deg_to_rad(96)), 9)
	# Nose cavity (inverted heart pit) + nasal glow slit.
	_sphere(gate, "NosePit", Vector3(0, 5.15, 3.45), 0.72, socket,
		Vector3(0.85, 1.25, 0.5))
	_capsule(gate, "NoseGlow", Vector3(0, 5.0, 3.8), 0.13, 0.85, glow_blue)
	# Upper teeth row hanging over the jaw doorway.
	for i in 7:
		var tx := -2.4 + i * 0.8
		var fang := i == 0 or i == 6
		_cyl(gate, "UpperTooth", Vector3(tx, 3.55 if fang else 3.8, 2.55),
			0.30, 0.03, 1.7 if fang else 1.15, bone, Vector3.ZERO, 9)
	# Jaw: two side pillars + chin bar sunk into the path; the open
	# mouth between them is the walk-through doorway (~4.6 m wide).
	for side in [-1.0, 1.0]:
		_capsule(gate, "JawPillar", Vector3(side * 3.35, 2.1, 1.6), 0.95,
			4.6, bone, Vector3(deg_to_rad(6), 0, side * deg_to_rad(7)))
		_sphere(gate, "JawKnuckle", Vector3(side * 3.6, 0.55, 2.3), 1.05,
			bone_dark, Vector3(1.1, 0.75, 1.15))
		for i in 3:  # lower teeth on each jaw side
			_cyl(gate, "LowerTooth",
				Vector3(side * (2.55 - i * 0.72), 0.75, 2.75),
				0.03, 0.26, 1.15 - i * 0.18, bone, Vector3.ZERO, 9)
		_collide(gate, Vector3(side * 3.5, 2.2, 1.4), Vector3(2.0, 4.6, 3.4))
	# Cracked crown stones + blue braziers flanking the mouth.
	for i in 5:
		var a := -0.9 + i * 0.45
		_cyl(gate, "CrownShard",
			Vector3(sin(a) * 3.4, 11.3 + cos(a) * 0.7, -0.4),
			0.02, 0.34, 2.0 + (i % 2) * 0.7, bone_dark,
			Vector3(deg_to_rad(-8), 0, -a * 0.7), 8)
	for side in [-1.0, 1.0]:
		_cyl(gate, "SkullBrazier", Vector3(side * 4.9, 0.8, 3.4), 0.62, 0.34,
			1.6, bone_dark, Vector3.ZERO, 10)
		_collide(gate, Vector3(side * 4.9, 0.8, 3.4), Vector3(1.3, 1.6, 1.3))
		_sphere(gate, "BlueFlame", Vector3(side * 4.9, 1.95, 3.4), 0.5,
			glow_blue, Vector3(0.85, 1.35, 0.85), 90.0)
		_light(gate, Vector3(side * 4.9, 2.3, 3.4),
			Color(0.35, 0.62, 1.0), 1.5, 12.0, 1)
	# Cold blue wash over the whole gate face.
	_light(gate, Vector3(0, 6.5, 7.5), Color(0.38, 0.60, 1.0), 2.1, 24.0, 0)
	_label(gate, "☠ Skull Gate — Stone Dungeon", Vector3(0, 12.6, 1.5),
		Color(0.72, 0.85, 1.0), 0.010)


# ------------------------------------------------------------------
# 2. Purple portal in dead-tree woods.
# ------------------------------------------------------------------

func _build_portal() -> void:
	var portal := Node3D.new()
	portal.name = "DemonPortal"
	portal.position = PORTAL_POS
	portal.rotation.y = deg_to_rad(24)
	add_child(portal)
	var dead := _mat("dead_wood", Color(0.16, 0.13, 0.18))
	var stone := _named_mat("rock", Vector3(2, 2, 1), Color(0.55, 0.52, 0.66))
	# Ring of dead trees + standing stones around the clearing.
	for i in 9:
		var a := TAU * float(i) / 9.0 + 0.3
		var pos := Vector3(cos(a) * 8.5, 0, sin(a) * 8.5)
		_dead_tree(portal, pos, _rng.randf_range(0.85, 1.35), dead)
		_collide(portal, pos + Vector3(0, 2.0, 0), Vector3(0.8, 4.0, 0.8))
	for i in 6:
		var a := TAU * float(i) / 6.0
		var pos := Vector3(cos(a) * 4.6, 0, sin(a) * 4.6)
		_capsule(portal, "PortalStone", pos + Vector3(0, 1.15, 0), 0.42,
			2.7, stone, Vector3(_rng.randf_range(-0.14, 0.14), a,
				_rng.randf_range(-0.14, 0.14)), 90.0)
		_collide(portal, pos + Vector3(0, 1.15, 0), Vector3(0.85, 2.7, 0.85))
	# Swirling disc: layered translucent violet discs + rotating rings.
	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = Color(0.62, 0.25, 1.0, 0.55)
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc_mat.emission_enabled = true
	disc_mat.emission = Color(0.62, 0.25, 1.0)
	disc_mat.emission_energy_multiplier = 1.6
	disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var disc := _cyl(portal, "PortalDisc", Vector3(0, 2.9, 0), 2.15, 2.15,
		0.08, disc_mat, Vector3(deg_to_rad(90), 0, 0), 36, 120.0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var core_mat := disc_mat.duplicate() as StandardMaterial3D
	core_mat.albedo_color = Color(0.85, 0.62, 1.0, 0.55)
	core_mat.emission_energy_multiplier = 1.7
	_cyl(portal, "PortalCore", Vector3(0, 2.9, 0.06), 1.15, 1.15, 0.06,
		core_mat, Vector3(deg_to_rad(90), 0, 0), 28, 120.0)
	var ring_mat := _mat("portal_ring", Color(0.78, 0.38, 1.0), 2.6)
	var ring2_mat := _mat("portal_ring2", Color(0.45, 0.16, 0.95), 2.0)
	var ring_a := Node3D.new()
	ring_a.position = Vector3(0, 2.9, 0)
	portal.add_child(ring_a)
	_torus(ring_a, "RingA", Vector3.ZERO, 2.25, 2.48, ring_mat)
	for i in 8:  # rune orbs riding the outer ring
		var a := TAU * float(i) / 8.0
		_sphere(ring_a, "RuneOrb",
			Vector3(cos(a) * 2.36, sin(a) * 2.36, 0), 0.17, ring_mat,
			Vector3.ONE, 100.0)
	var ring_b := Node3D.new()
	ring_b.position = Vector3(0, 2.9, -0.12)
	portal.add_child(ring_b)
	_torus(ring_b, "RingB", Vector3.ZERO, 1.62, 1.78, ring2_mat)
	_portal_rings = [[ring_a, 0.55], [ring_b, -0.9]]
	# Rising violet motes.
	_portal_particles = _make_particles(portal, Vector3(0, 0.4, 0),
		Color(0.78, 0.45, 1.0, 0.85), 48, 3.4, Vector3(0, 1.5, 0), 0.14,
		2.6, 55.0)
	_light(portal, Vector3(0, 3.0, 1.6), Color(0.66, 0.34, 1.0), 1.9, 16.0, 0)
	_portal_label = _label(portal,
		"🌀 Demon Portal — press USE to step through",
		Vector3(0, 6.1, 0), Color(0.88, 0.74, 1.0), 0.009)
	_portal_label.visible = false
	# Low synth hum (generated loop, distance-paused).
	_portal_hum = AudioStreamPlayer3D.new()
	_portal_hum.name = "PortalHum"
	_portal_hum.position = Vector3(0, 2.9, 0)
	_portal_hum.stream = _hum_stream()
	_portal_hum.volume_db = -16.0
	_portal_hum.max_distance = 34.0
	portal.add_child(_portal_hum)
	_portal_hum.play()


func _dead_tree(parent: Node, pos: Vector3, s: float, mat: Material) -> void:
	var tree := Node3D.new()
	tree.name = "DeadTree"
	tree.position = pos
	tree.rotation.y = _rng.randf_range(0.0, TAU)
	parent.add_child(tree)
	_cyl(tree, "Trunk", Vector3(0, 2.1 * s, 0), 0.13 * s, 0.34 * s, 4.2 * s,
		mat, Vector3(_rng.randf_range(-0.1, 0.1), 0,
			_rng.randf_range(-0.1, 0.1)), 8, 110.0)
	for i in 5:
		var a := _rng.randf_range(0.0, TAU)
		var branch := _cyl(tree, "Branch",
			Vector3(cos(a) * 0.8 * s, (3.1 + i * 0.42) * s, sin(a) * 0.8 * s),
			0.015, 0.085 * s, 2.1 * s, mat, Vector3.ZERO, 6, 100.0)
		branch.rotation = Vector3(sin(a) * 0.95, 0, -cos(a) * 0.95)


func _hum_stream() -> AudioStreamWAV:
	var rate := 22050
	var frames := rate * 2
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		var t := float(i) / rate
		var env := 0.75 + 0.25 * sin(TAU * 0.5 * t)
		var v := (sin(TAU * 73.0 * t) * 0.55 + sin(TAU * 146.5 * t) * 0.28
			+ sin(TAU * 219.0 * t + sin(TAU * 0.5 * t) * 1.6) * 0.17) * env
		var s16 := int(clampf(v, -1.0, 1.0) * 9000.0)
		data.encode_s16(i * 2, s16)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = frames
	return stream


# ------------------------------------------------------------------
# 3. Dark Castle vista + cobblestone pine path to the fortress.
# ------------------------------------------------------------------

func _build_castle_vista() -> void:
	var vista := Node3D.new()
	vista.name = "DarkCastleVista"
	add_child(vista)
	var dark := _named_mat("castle_stone", Vector3(4, 6, 1),
		Color(0.30, 0.30, 0.44))
	var roof := _mat("vista_roof", Color(0.10, 0.09, 0.18))
	var window := _mat("crimson_window", Color(1.0, 0.16, 0.22), 2.4)
	# Jagged keep + spires looming behind the fortress. Playable
	# since v0.3.4: every mass has a matching layer-1 body and a
	# cliff road (below) reaches a lit arrival terrace + gatehouse
	# on the west shoulder — no longer a walk-through backdrop.
	_box(vista, "Keep", Vector3(0, 16, -122), Vector3(30, 32, 14), dark,
		Vector3.ZERO, 320.0)
	_collide(vista, Vector3(0, 16, -122), Vector3(30, 32, 14))
	_box(vista, "KeepShoulderL", Vector3(-17, 9, -118), Vector3(12, 18, 12),
		dark, Vector3.ZERO, 320.0)
	_collide(vista, Vector3(-17, 9, -118), Vector3(12, 18, 12))
	_box(vista, "KeepShoulderR", Vector3(17, 10, -119), Vector3(12, 20, 12),
		dark, Vector3.ZERO, 320.0)
	_collide(vista, Vector3(17, 10, -119), Vector3(12, 20, 12))
	var spires := [[-22.0, -120.0, 46.0], [-12.0, -126.0, 60.0],
		[0.0, -128.0, 72.0], [12.0, -126.0, 58.0], [22.0, -120.0, 48.0],
		[-6.5, -116.0, 40.0], [7.5, -115.0, 44.0]]
	for data in spires:
		var sx: float = data[0]
		var sz: float = data[1]
		var h: float = data[2]
		_cyl(vista, "SpireTower", Vector3(sx, h * 0.32, sz), 2.6, 3.6,
			h * 0.64, dark, Vector3.ZERO, 10, 340.0)
		_collide(vista, Vector3(sx, h * 0.32, sz),
			Vector3(7.2, h * 0.64, 7.2))
		_cyl(vista, "SpireRoof", Vector3(sx, h * 0.64 + h * 0.19, sz),
			0.05, 3.3, h * 0.38, roof, Vector3.ZERO, 10, 340.0)
		_sphere(vista, "SpireOrb", Vector3(sx, h + 0.5, sz), 0.55,
			window, Vector3.ONE, 340.0)
	# Crimson slit windows scattered over the keep face.
	for i in 26:
		var wx := _rng.randf_range(-15.0, 15.0)
		var wy := _rng.randf_range(6.0, 30.0)
		_box(vista, "CrimsonWindow", Vector3(wx, wy, -114.8),
			Vector3(0.85, 2.2, 0.18), window, Vector3.ZERO, 320.0)
	# Cobblestone path up the fortress road + flanking tall pines,
	# so the castle/moon vista is framed like the reference frame.
	var cobble := _named_mat("cobble", Vector3(3, 26, 1),
		Color(0.66, 0.62, 0.55))
	_box(vista, "CastlePath", Vector3(0, 0.015, -58), Vector3(5.2, 0.05, 52),
		cobble, Vector3.ZERO, 170.0)
	_build_castle_approach(vista, dark, window)
	for i in 11:
		var z := -36.0 - i * 4.6
		for side in [-1.0, 1.0]:
			_pine(vista, Vector3(side * _rng.randf_range(6.4, 8.6), 0,
				z + _rng.randf_range(-1.2, 1.2)),
				_rng.randf_range(1.15, 1.55), i % 3 == 2)


## Cliff road from the fortress road to the Dark Castle: branch
## west at (0,-70), skirt the portal woods, run north along the
## fortress west wall (x=-31, 9 m clear of the wall at x=-22) to
## a lit arrival terrace + gatehouse on the keep's west shoulder.
## 5 m wide, flat Y=0, horse-safe; reuses vista materials, two
## tier-1 lights, ~30 low-poly meshes with visibility ranges.
func _build_castle_approach(vista: Node3D, dark: Material,
		window: Material) -> void:
	var approach := Node3D.new()
	approach.name = "DarkCastleApproach"
	vista.add_child(approach)
	var cobble := _named_mat("cobble", Vector3(3, 10, 1),
		Color(0.62, 0.59, 0.52))
	var rock := _named_mat("rock", Vector3(4, 3, 1),
		Color(0.45, 0.47, 0.58))
	var route := [Vector3(-3, 0, -70), Vector3(-16, 0, -74),
		Vector3(-28, 0, -80), Vector3(-31, 0, -94),
		Vector3(-31, 0, -108), Vector3(-30, 0, -116)]
	for i in route.size() - 1:
		var from_pos: Vector3 = route[i]
		var to_pos: Vector3 = route[i + 1]
		var mid := (from_pos + to_pos) * 0.5
		var length := from_pos.distance_to(to_pos)
		var yaw := atan2(-(to_pos.x - from_pos.x),
			-(to_pos.z - from_pos.z))
		_box(approach, "CliffRoad", Vector3(mid.x, 0.015, mid.z),
			Vector3(5.0, 0.05, length + 2.5), cobble,
			Vector3(0, yaw, 0), 120.0)
	# Low parapet + cliff rocks along the west edge of the
	# north run so a galloping horse reads the cliff line.
	for i in 6:
		var z := -86.0 - i * 5.2
		_box(approach, "CliffParapet", Vector3(-34.2, 0.45, z),
			Vector3(0.5, 0.9, 4.6), rock, Vector3.ZERO, 90.0)
		_collide(approach, Vector3(-34.2, 0.45, z),
			Vector3(0.5, 0.9, 4.6))
		_sphere(approach, "CliffRock", Vector3(-36.5, 0.8, z - 2.4),
			1.7, rock, Vector3(1.15, 0.85, 1.0), 90.0)
		_collide(approach, Vector3(-36.5, 0.8, z - 2.4),
			Vector3(3.4, 2.6, 3.2))
	# Signposts: branch + arrival.
	_castle_signpost(approach, Vector3(-4.6, 0, -68.6),
		"← Dark Castle · cliff road")
	_castle_signpost(approach, Vector3(-27.5, 0, -81.5),
		"Dark Castle ↑")
	# --- Vista reveal: torchlit stair + archway opening onto a
	# raised causeway terrace (top y=1.2) before the gatehouse,
	# framing keep, spires and the Demon Moon to the north.
	# Stairs z=-105.4..-110.8 (6 steps, rise 0.2), one flush ramp
	# collider (12.5 degrees, horse-safe) over the step run.
	for i in 6:
		_box(approach, "CastleStair",
			Vector3(-30.5, 0.02 + i * 0.2, -105.85 - i * 0.9),
			Vector3(5.2, 0.2 + i * 0.4, 0.95), rock, Vector3.ZERO, 100.0)
	_collide(approach, Vector3(-30.5, 0.48, -108.1),
		Vector3(5.0, 0.25, 5.9), Vector3(atan2(1.2, 5.4), 0, 0))
	for side in [-1.0, 1.0]:
		_box(approach, "StairRail",
			Vector3(-30.5 + side * 2.75, 0.85, -108.1),
			Vector3(0.4, 0.5, 6.2), rock,
			Vector3(atan2(1.2, 5.4), 0, 0), 100.0)
		_collide(approach, Vector3(-30.5 + side * 2.75, 0.85, -108.1),
			Vector3(0.4, 0.9, 6.2), Vector3(atan2(1.2, 5.4), 0, 0))
	# Archway at the stair head (-30.5,-111.5): 4.6 m opening,
	# torch pillars, lintel; the castle/moon vista frames through it.
	for side in [-1.0, 1.0]:
		var pillar := Vector3(-30.5 + side * 2.85, 0, -111.5)
		_box(approach, "VistaArchPillar", pillar + Vector3(0, 3.1, 0),
			Vector3(1.1, 6.2, 1.1), dark, Vector3.ZERO, 160.0)
		_collide(approach, pillar + Vector3(0, 3.1, 0),
			Vector3(1.1, 6.2, 1.1))
		_cyl(approach, "ArchTorch", pillar + Vector3(-side * 0.75, 3.4, 0.4),
			0.07, 0.1, 1.1, rock, Vector3(deg_to_rad(14), 0, 0), 7, 90.0)
		_sphere(approach, "ArchFlame", pillar + Vector3(-side * 0.75, 4.15, 0.55),
			0.34, _mat("castle_flame", Color(1.0, 0.45, 0.16), 2.8),
			Vector3(0.85, 1.35, 0.85), 110.0)
	_box(approach, "VistaArchLintel", Vector3(-30.5, 6.55, -111.5),
		Vector3(6.9, 0.9, 1.3), dark, Vector3.ZERO, 170.0)
	_collide(approach, Vector3(-30.5, 6.55, -111.5),
		Vector3(6.9, 0.9, 1.3))
	_box(approach, "VistaArchKeystone", Vector3(-30.5, 5.95, -111.5),
		Vector3(0.9, 0.7, 1.45), rock, Vector3.ZERO, 150.0)
	_light(approach, Vector3(-30.5, 4.4, -111.5),
		Color(1.0, 0.55, 0.26), 1.6, 15.0, 1)
	# Rising embers through the arch (distance-culled with the
	# leaf emitters, quality-scaled amount).
	var embers := _make_particles(approach, Vector3(-30.5, 1.7, -112.5),
		Color(1.0, 0.55, 0.2, 0.9), 16, 3.0, Vector3(0.25, 0.95, 0.1),
		0.09, 3.4, 55.0)
	_petal_emitters.append(embers)
	# Raised causeway terrace (bridge deck) before the gatehouse.
	_box(approach, "CastleTerrace", Vector3(-30, 0.6, -118),
		Vector3(13, 1.2, 13), cobble, Vector3.ZERO, 130.0)
	_collide(approach, Vector3(-30, 0.6, -118), Vector3(13, 1.2, 13))
	_box(approach, "TerraceParapet", Vector3(-36.3, 1.65, -118),
		Vector3(0.45, 0.9, 12.6), rock, Vector3.ZERO, 110.0)
	_collide(approach, Vector3(-36.3, 1.65, -118),
		Vector3(0.45, 0.9, 12.6))
	# Tiny lit city silhouettes west of the castle (vista depth).
	for house_data in [[-45.0, -127.0, 0.4], [-49.0, -118.0, -0.3],
			[-43.0, -135.0, 0.9]]:
		var hx: float = house_data[0]
		var hz: float = house_data[1]
		_box(approach, "CastleCityPlinth", Vector3(hx, 0.12, hz),
			Vector3(6.1, 0.85, 5.6), rock,
			Vector3(0, float(house_data[2]), 0), 220.0)
		_box(approach, "CastleCityHouse", Vector3(hx, 2.2, hz),
			Vector3(5.5, 4.4, 5.0), dark,
			Vector3(0, float(house_data[2]), 0), 220.0)
		_collide(approach, Vector3(hx, 2.2, hz), Vector3(5.5, 4.4, 5.0),
			Vector3(0, float(house_data[2]), 0))
		_cyl(approach, "CastleCityRoof", Vector3(hx, 5.6, hz),
			0.1, 3.6, 2.6, _mat("vista_roof", Color(0.10, 0.09, 0.18)),
			Vector3.ZERO, 4, 220.0)
		for wy in [1.6, 3.2]:
			_box(approach, "CastleCityWindow",
				Vector3(hx + 2.2, wy, hz + 1.2), Vector3(0.16, 0.8, 0.55),
				window, Vector3.ZERO, 220.0)
	# Gatehouse protruding west from KeepShoulderL (face x=-23).
	_box(approach, "GatehousePlinth", Vector3(-25.5, 0.55, -118),
		Vector3(5.7, 1.9, 8.7), rock, Vector3.ZERO, 200.0)
	_box(approach, "CastleGatehouse", Vector3(-25.5, 3.0, -118),
		Vector3(5.0, 6.0, 8.0), dark, Vector3.ZERO, 200.0)
	_collide(approach, Vector3(-25.5, 3.0, -118),
		Vector3(5.0, 6.0, 8.0))
	_box(approach, "GatehouseRoof", Vector3(-25.5, 6.35, -118),
		Vector3(5.8, 0.7, 8.8), rock, Vector3.ZERO, 200.0)
	_collide(approach, Vector3(-25.5, 6.35, -118),
		Vector3(5.8, 0.7, 8.8))
	var door_mat := _named_mat("door", Vector3.ONE, Color.WHITE)
	_box(approach, "CastleDoor", Vector3(-28.06, 3.1, -118),
		Vector3(0.14, 3.8, 2.4), door_mat, Vector3.ZERO, 120.0)
	_box(approach, "CastleDoorArch", Vector3(-28.1, 5.35, -118),
		Vector3(0.3, 0.7, 3.4), rock, Vector3.ZERO, 120.0)
	for side in [-1.0, 1.0]:
		_box(approach, "GatehouseWindow",
			Vector3(-28.06, 5.6, -118 + side * 2.4),
			Vector3(0.14, 1.5, 0.8), window, Vector3.ZERO, 160.0)
		# Lit braziers flanking the door (emissive flame + light).
		var brazier := Vector3(-28.8, 1.2, -118 + side * 3.4)
		_cyl(approach, "CastleBrazier", brazier + Vector3(0, 0.7, 0),
			0.32, 0.5, 1.4, rock, Vector3.ZERO, 9, 90.0)
		_collide(approach, brazier + Vector3(0, 0.7, 0),
			Vector3(1.0, 1.4, 1.0))
		_sphere(approach, "CastleFlame", brazier + Vector3(0, 1.75, 0),
			0.42, _mat("castle_flame", Color(1.0, 0.45, 0.16), 2.8),
			Vector3(0.85, 1.35, 0.85), 110.0)
		_light(approach, brazier + Vector3(0, 2.1, 0),
			Color(1.0, 0.52, 0.24), 1.5, 14.0, 1)
	_label(approach, "Dark Castle", Vector3(-29.5, 9.2, -118),
		Color(1.0, 0.72, 0.62), 0.004)


func _castle_signpost(parent: Node, pos: Vector3, text: String) -> void:
	var post := Node3D.new()
	post.name = "CastleSignpost"
	post.position = pos
	parent.add_child(post)
	_cyl(post, "Post", Vector3(0, 1.25, 0), 0.09, 0.11, 2.5,
		_named_mat("bark", Vector3(1, 2, 1), Color.WHITE),
		Vector3.ZERO, 8, 70.0)
	_collide(post, Vector3(0, 1.25, 0), Vector3(0.24, 2.5, 0.24))
	_box(post, "SignArm", Vector3(0, 2.25, 0), Vector3(2.6, 0.44, 0.09),
		_named_mat("wood_planks", Vector3(2, 1, 1), Color.WHITE),
		Vector3(0, deg_to_rad(-12), 0), 70.0)
	_label(post, text, Vector3(0, 2.25, -0.14),
		Color(1, 0.9, 0.72), 0.0055)


# ------------------------------------------------------------------
# 4. Dark pine/oak trees in Emberford + Willowmere (FIXPASS 6:
# the pink sphere "balloon" canopies are gone).
# ------------------------------------------------------------------

func _build_dark_trees() -> void:
	var spots := [
		Vector3(-7.5, 0, 143), Vector3(8, 0, 157), Vector3(-9, 0, 158.5),
		Vector3(7, 0, 142),                       # Emberford plaza
		Vector3(-33, 0, 76), Vector3(-21, 0, 88), # Willowmere
	]
	for i in spots.size():
		_dark_tree(spots[i], i % 2 == 0)


func _dark_tree(pos: Vector3, pine: bool) -> void:
	var tree := Node3D.new()
	tree.name = "DarkPineTree" if pine else "DarkOakTree"
	tree.position = pos
	tree.rotation.y = _rng.randf_range(0.0, TAU)
	add_child(tree)
	var bark := _named_mat("bark", Vector3(2, 3, 1),
		Color(0.40, 0.32, 0.26))
	var needles := _named_mat("pine", Vector3(4, 4, 1),
		Color(0.32, 0.48, 0.37))
	var needles_dark := _named_mat("pine", Vector3(4, 4, 1),
		Color(0.24, 0.39, 0.30))
	_cyl(tree, "Trunk", Vector3(0, 1.9, 0), 0.26, 0.48, 3.8, bark,
		Vector3(deg_to_rad(2), 0, deg_to_rad(-3)), 9, 85.0)
	if pine:
		# Layered needle cones, widest at the bottom.
		_cyl(tree, "Canopy", Vector3(0, 4.3, 0), 0.35, 2.15, 3.4,
			needles_dark, Vector3.ZERO, 10, 85.0)
		_cyl(tree, "CanopyMid", Vector3(0, 6.1, 0), 0.22, 1.65, 3.0,
			needles, Vector3.ZERO, 10, 85.0)
		_cyl(tree, "CanopyTop", Vector3(0, 7.8, 0), 0.05, 1.05, 2.5,
			needles_dark, Vector3.ZERO, 9, 85.0)
	else:
		for i in 4:
			var a := TAU * float(i) / 4.0 + 0.5
			var branch := _cyl(tree, "Branch",
				Vector3(cos(a) * 1.05, 4.0, sin(a) * 1.05), 0.05, 0.16,
				2.6, bark, Vector3.ZERO, 7, 80.0)
			branch.rotation = Vector3(sin(a) * 0.8, 0, -cos(a) * 0.8)
		_cyl(tree, "Canopy", Vector3(0, 5.6, 0), 0.95, 2.4, 2.8,
			needles_dark, Vector3.ZERO, 10, 85.0)
		_cyl(tree, "CanopySide", Vector3(1.5, 4.7, 0.4), 0.6, 1.5, 2.1,
			needles, Vector3.ZERO, 9, 80.0)
		_cyl(tree, "CanopySide", Vector3(-1.45, 4.85, -0.4), 0.55, 1.4,
			2.0, needles_dark, Vector3.ZERO, 9, 80.0)
		_cyl(tree, "CanopyTop", Vector3(0, 7.0, 0), 0.4, 1.45, 2.1,
			needles, Vector3.ZERO, 9, 85.0)
	# Falling leaves (light, distance-culled, quality-scaled).
	var leaves := _make_particles(tree, Vector3(0, 5.6, 0),
		Color(0.35, 0.5, 0.3, 0.85), 10, 5.5, Vector3(0.35, -0.55, 0.1),
		0.11, 2.6, 36.0)
	_petal_emitters.append(leaves)
	_collide(tree, Vector3(0, 1.6, 0), Vector3(0.9, 3.2, 0.9))


# ------------------------------------------------------------------
# 5. Dense tall pines along the forest road.
# ------------------------------------------------------------------

func _pine(parent: Node, pos: Vector3, s: float, decor: bool) -> void:
	# Instanced: transforms collected, flushed as MultiMeshes (4 draw
	# calls for every pine in the world instead of ~10 meshes each).
	_pine_instances.append([pos, s, _rng.randf_range(0.0, TAU), decor])


func _flush_pines() -> void:
	var bark := _named_mat("bark", Vector3(2, 4, 1), Color(0.62, 0.55, 0.50))
	var needles := _mat("pine_needles", Color(0.10, 0.26, 0.18))
	var needles2 := _mat("pine_needles2", Color(0.13, 0.32, 0.21))
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.42
	trunk_mesh.height = 5.2
	trunk_mesh.radial_segments = 8
	trunk_mesh.material = bark
	var tier_mesh := CylinderMesh.new()
	tier_mesh.top_radius = 0.22
	tier_mesh.bottom_radius = 1.0
	tier_mesh.height = 2.6
	tier_mesh.radial_segments = 11
	# [mesh, material, y_offset, radius] per instanced part.
	var parts := [
		[trunk_mesh, bark, 2.6, 1.0],
		[tier_mesh, needles, 4.3, 2.0],
		[tier_mesh, needles2, 6.3, 1.65],
		[tier_mesh, needles, 8.1, 1.3],
		[tier_mesh, needles2, 9.7, 0.92],
		[tier_mesh, needles, 11.1, 0.45],
	]
	# All pine trunk collision in ONE StaticBody (was a holder +
	# body node per pine).
	var pine_body := StaticBody3D.new()
	pine_body.name = "PineCollisions"
	add_child(pine_body)
	for entry in _pine_instances:
		var ppos: Vector3 = entry[0]
		var ps: float = entry[1]
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.8, 4.0 * ps, 0.8)
		shape.shape = box
		shape.position = ppos + Vector3(0, 2.0 * ps, 0)
		pine_body.add_child(shape)
	for decor_pass in [false, true]:
		var instances: Array = []
		for entry in _pine_instances:
			if bool(entry[3]) == decor_pass:
				instances.append(entry)
		if instances.is_empty():
			continue
		for part in parts:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = part[0]
			mm.instance_count = instances.size()
			for i in instances.size():
				var pos: Vector3 = instances[i][0]
				var s: float = instances[i][1]
				var yaw: float = instances[i][2]
				var r: float = float(part[3]) * s
				var basis := Basis(Vector3.UP, yaw).scaled(
					Vector3(r, s, r))
				mm.set_instance_transform(i, Transform3D(basis,
					pos + Vector3(0, float(part[2]) * s, 0)))
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "PineInstances"
			mmi.multimesh = mm
			mmi.material_override = part[1]
			mmi.custom_aabb = AABB(Vector3(-90, -2, -160),
				Vector3(180, 30, 340))
			mmi.visibility_range_end = 85.0
			mmi.visibility_range_end_margin = 20.0
			if decor_pass:
				mmi.set_meta("tier", 1)
				mmi.add_to_group("decor_density")
			add_child(mmi)
	_pine_instances.clear()


func _build_pine_road() -> void:
	var road := Node3D.new()
	road.name = "PineRoad"
	add_child(road)
	# North road Emberford -> capital -> fortress (skip river bridge
	# z 52..64, village interiors, mushroom branch, capital plaza).
	var z := 126.0
	var i := 0
	while z > -34.0:
		if z < 50.0 or z > 66.0:
			if z > 34.0 or z < 18.0:  # keep capital gates clear
				for side in [-1.0, 1.0]:
					var x: float = side * _rng.randf_range(7.6, 12.5)
					# Keep the Willowmere / mushroom branches open.
					if absf(z - 82.0) < 4.0 and side < 0.0:
						continue
					if absf(z - 92.0) < 4.0 and side > 0.0:
						continue
					_pine(road, Vector3(x, 0, z + _rng.randf_range(-1.6, 1.6)),
						_rng.randf_range(0.95, 1.45), i % 2 == 1)
		z -= 6.2
		i += 1
	# Extra dead-tree cluster framing the portal woods approach.
	var dead := _mat("dead_wood", Color(0.16, 0.13, 0.18))
	for pos in [Vector3(-11, 0, -54), Vector3(-24, 0, -56),
			Vector3(-13, 0, -70), Vector3(-25, 0, -69),
			Vector3(14, 0, -70), Vector3(20, 0, -64)]:
		_dead_tree(road, pos, _rng.randf_range(0.9, 1.3), dead)


# ------------------------------------------------------------------
# Particles helper
# ------------------------------------------------------------------

func _make_particles(parent: Node, pos: Vector3, color: Color, amount: int,
		lifetime: float, velocity: Vector3, quad_size: float,
		spread_radius: float, vis_end: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.position = pos
	particles.amount = amount
	particles.lifetime = lifetime
	particles.visibility_aabb = AABB(Vector3(-spread_radius - 2, -6,
		-spread_radius - 2), Vector3((spread_radius + 2) * 2, 14,
		(spread_radius + 2) * 2))
	var pm := ParticleProcessMaterial.new()
	pm.direction = velocity.normalized()
	pm.spread = 32.0
	pm.initial_velocity_min = velocity.length() * 0.6
	pm.initial_velocity_max = velocity.length() * 1.25
	pm.gravity = Vector3(0, -0.35, 0) if velocity.y < 0.0 else Vector3.ZERO
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = spread_radius
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	particles.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(quad_size, quad_size)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = color
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qmat.no_depth_test = false
	quad.material = qmat
	particles.draw_pass_1 = quad
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(particles)
	return particles
