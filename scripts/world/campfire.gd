class_name Campfire
extends StaticBody3D
## Campfire — rest interaction for Chill Mode (and Mission Mode).
##
## Interact to rest until morning: time advances, HP refills, and the
## relax hook fires so a sit camera or fade can be layered on later.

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


func get_interact_prompt() -> String:
	return "Rest at campfire"


func interact(player: Node3D) -> void:
	var cycle := get_tree().get_first_node_in_group("day_night")
	var slept := 0.0
	if cycle != null and cycle.has_method("rest_until_morning"):
		slept = cycle.rest_until_morning()
	if player != null:
		var combat: Node = player.get_node_or_null("XROrigin3D/XRCamera3D/Combat")
		if combat != null and combat.has_method("heal"):
			combat.heal(1000.0)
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
