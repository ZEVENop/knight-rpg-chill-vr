class_name Interactor
extends RayCast3D
## Interactor — centre-screen ray plus a generous proximity fallback
## for campfires, so tapping USE on a phone reliably sits by the
## fire without pixel-perfect aiming. HUD prompt text is formatted
## by hud.gd ("Tap USE" on touch, "[E]" only on desktop).

signal prompt_changed(prompt: String)

const CAMPFIRE_RADIUS := 5.0

var _current_prompt: String = ""
var _player: Node3D
var _tick: float = 0.0


func _ready() -> void:
	enabled = true
	collision_mask = 1
	target_position = Vector3(0, 0, -3.6)


func setup(player: Node3D) -> void:
	_player = player
	if player is CollisionObject3D:
		add_exception(player as CollisionObject3D)


func _process(delta: float) -> void:
	_tick += delta
	if _tick < 0.1:
		return
	_tick = 0.0
	var prompt := ""
	var target := _get_target()
	if target != null:
		if target.has_method("get_interact_prompt"):
			prompt = String(target.get_interact_prompt())
		else:
			prompt = "Interact"
	if prompt != _current_prompt:
		_current_prompt = prompt
		prompt_changed.emit(prompt)


func try_interact() -> bool:
	var target := _get_target()
	if target == null:
		return false
	target.interact(_player)
	return true


func _get_target() -> Node:
	if is_colliding():
		var collider := get_collider() as Node
		if collider != null:
			if collider.has_method("interact"):
				return collider
			var parent := collider.get_parent()
			if parent != null and parent.has_method("interact"):
				return parent
	# Proximity fallback: nearest campfire within generous radius.
	if _player != null:
		var best: Node = null
		var best_d := CAMPFIRE_RADIUS
		for fire in get_tree().get_nodes_in_group("campfires"):
			if fire is Node3D:
				var d := _player.global_position.distance_to(
					(fire as Node3D).global_position)
				if d < best_d:
					best_d = d
					best = fire
		if best != null:
			return best
	return null
