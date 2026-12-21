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
var _flicker_time: float = 0.0


func _ready() -> void:
	add_to_group("campfires")
	_flame = get_node_or_null("Flame") as MeshInstance3D
	_light = get_node_or_null("FireLight") as OmniLight3D
	if _light != null:
		_light.add_to_group("quality_lights")
		_light.set_meta("tier", 1)
	_add_embers()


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
	_flicker_time += delta * 9.0
	var flicker := 0.9 + sin(_flicker_time) * 0.08 + sin(_flicker_time * 2.7) * 0.05
	if _flame != null:
		_flame.scale = Vector3(flicker, 1.0 + sin(_flicker_time * 1.3) * 0.12, flicker)
	if _light != null:
		_light.light_energy = 1.6 * flicker


func _heal(player: Node3D) -> void:
	if player == null:
		return
	var combat: Node = player.get_node_or_null(
		"XROrigin3D/XRCamera3D/Combat")
	if combat != null and combat.has_method("heal"):
		combat.heal(1000.0)


## Rising ember particles over the flame.
func _add_embers() -> void:
	if get_node_or_null("Embers") != null:
		return
	var particles := GPUParticles3D.new()
	particles.name = "Embers"
	particles.amount = 26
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
