class_name Campfire
extends StaticBody3D
## Campfire — sit-and-rest interaction for Chill and Mission Mode.
##
## Interact to sit on a log by the fire: the RestController poses
## the knight, orbits a cinematic 360° camera, heals, and lets
## time drift by (Demon Moon included) until USE/JUMP/move stands
## you up. Without a RestController (unit scenes) it falls back to
## the original instant rest-until-morning/nightfall.

signal rested(hours_slept: float)

var _flame: MeshInstance3D
var _light: OmniLight3D
var _flicker_time: float = randf() * 10.0
var _flames: Array = []
var _near: bool = true
var _near_timer: float = 0.0


func _ready() -> void:
	add_to_group("campfires")
	_flame = get_node_or_null("Flame") as MeshInstance3D
	_light = get_node_or_null("FireLight") as OmniLight3D
	if _light != null:
		_light.add_to_group("quality_lights")
		_light.set_meta("tier", 1)
	_add_embers()
	_shrink_labels()
	_build_flame_layers()


func get_interact_prompt() -> String:
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest != null and bool(rest.get("is_sitting")):
		return "Stand up"
	return "Sit by the fire 🔥"


func interact(player: Node3D) -> void:
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest != null and bool(rest.get("is_sitting")):
		rest.stand_up()
		return
	if rest != null and rest.sit_at_campfire(self, player):
		_heal(player)
		AudioManager.play_sfx("rest_chime", -6.0)
		rested.emit(0.0)
		QuestManager.add_progress("campfire_rest", 1)
		return
	# Fallback: instant rest (by day until nightfall to watch the
	# Demon Moon rise; by night until morning).
	var cycle := get_tree().get_first_node_in_group("day_night")
	var slept := 0.0
	# By day, rest until nightfall to watch the Demon Moon rise;
	# by night, rest until morning.
	if cycle != null and cycle.has_method("rest_toggle"):
		slept = cycle.rest_toggle()
	elif cycle != null and cycle.has_method("rest_until_morning"):
		slept = cycle.rest_until_morning()
	_heal(player)
	AudioManager.play_sfx("rest_chime", -6.0)
	rested.emit(slept)
	QuestManager.add_progress("campfire_rest", 1)


func _process(delta: float) -> void:
	_near_timer -= delta
	if _near_timer <= 0.0:
		_near_timer = 0.3
		var player := get_tree().get_first_node_in_group("player")
		_near = player == null or global_position.distance_squared_to(
			(player as Node3D).global_position) < 45.0 * 45.0
	if not _near:
		return
	_flicker_time += delta
	var t := _flicker_time
	for i in _flames.size():
		var flame := _flames[i] as MeshInstance3D
		var phase := t * (7.0 + i * 2.3) + i * 1.7
		var sway := sin(phase) * 0.16 + sin(phase * 2.7) * 0.07
		flame.scale = Vector3(1.0 + sin(phase * 1.3) * 0.18,
			1.0 + sin(phase) * 0.28, 1.0 + cos(phase * 1.1) * 0.18)
		flame.rotation = Vector3(sway * 0.6, t * (0.9 + i * 0.7), sway)
		flame.position.x = sin(phase * 0.9) * 0.045
		flame.position.z = cos(phase * 0.8) * 0.045
	if _light != null:
		_light.light_energy = 1.45 + sin(t * 9.0) * 0.22 \
			+ sin(t * 23.0) * 0.12


## Three nested flame cones (outer orange, mid amber, core pale)
## animated independently so the fire visibly dances.
func _build_flame_layers() -> void:
	if _flame == null:
		_flame = MeshInstance3D.new()
		_flame.name = "Flame"
		_flame.position = Vector3(0, 0.62, 0)
		add_child(_flame)
	_flames = [_flame]
	var specs := [
		[0.34, 0.95, Color(1.0, 0.42, 0.08), 2.0],
		[0.22, 0.78, Color(1.0, 0.62, 0.14), 2.6],
		[0.12, 0.55, Color(1.0, 0.85, 0.38), 3.2],
	]
	for i in specs.size():
		var spec: Array = specs[i]
		var mi: MeshInstance3D = _flame if i == 0 else MeshInstance3D.new()
		if i > 0:
			mi.name = "FlameLayer%d" % i
			mi.position = Vector3(0, 0.55, 0)
			add_child(mi)
			_flames.append(mi)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.015
		cone.bottom_radius = float(spec[0])
		cone.height = float(spec[1])
		cone.radial_segments = 8
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var col: Color = spec[2]
		col.a = 0.88
		mat.albedo_color = col
		mat.emission_enabled = true
		mat.emission = spec[2]
		mat.emission_energy_multiplier = float(spec[3])
		cone.material = mat
		mi.mesh = cone
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _heal(player: Node3D) -> void:
	if player == null:
		return
	var combat: Node = player.get_node_or_null(
		"XROrigin3D/XRCamera3D/Combat")
	if combat != null and combat.has_method("heal"):
		combat.heal(1000.0)
		combat.stamina = combat.max_stamina
		combat.stamina_changed.emit(combat.stamina, combat.max_stamina)
	var cm := get_tree().get_first_node_in_group("class_manager")
	if cm != null:
		cm.mana = cm.max_mana()
		cm.mana_changed.emit(cm.mana, cm.max_mana())


## Rising ember particles over the flame.
func _add_embers() -> void:
	if get_node_or_null("Embers") != null:
		return
	var particles := GPUParticles3D.new()
	particles.name = "Embers"
	particles.amount = 10
	particles.lifetime = 1.9
	particles.position = Vector3(0, 0.55, 0)
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 1, 0)
	process.spread = 24.0
	process.initial_velocity_min = 0.55
	process.initial_velocity_max = 1.15
	process.gravity = Vector3(0.12, 0.35, 0)
	process.scale_min = 0.5
	process.scale_max = 1.0
	process.color = Color(1.0, 0.62, 0.2, 0.9)
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(0.055, 0.055)
	var quad_mat := StandardMaterial3D.new()
	quad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad_mat.albedo_color = Color(1.0, 0.6, 0.18)
	quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = quad_mat
	particles.draw_pass_1 = quad
	add_child(particles)

## Campfire name labels were huge on phone; keep them small,
## soft and proximity-only like NPC nameplates.
func _shrink_labels() -> void:
	for child in get_children():
		if child is Label3D:
			var label := child as Label3D
			label.font_size = 28
			label.pixel_size = 0.004
			label.modulate = Color(1, 0.92, 0.8, 0.75)
			label.outline_size = 6
			label.visibility_range_end = 16.0
			label.visibility_range_end_margin = 3.0
