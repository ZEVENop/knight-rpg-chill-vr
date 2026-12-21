class_name Interactor
extends RayCast3D
## Interactor — centre-screen / headset-forward interaction ray.
##
## Any collider (or its parent) with an interact(player) method and an
## optional get_interact_prompt() -> String can be used. The HUD reads
## the prompt through the prompt_changed signal.

signal prompt_changed(prompt: String)

var _current_prompt: String = ""
var _player: Node3D


func _ready() -> void:
	enabled = true
	collision_mask = 1
	target_position = Vector3(0, 0, -3.2)


func setup(player: Node3D) -> void:
	_player = player
	# TPP camera sits behind the knight; never target our own body.
	if player is CollisionObject3D:
		add_exception(player as CollisionObject3D)


func _process(_delta: float) -> void:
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
	if not is_colliding():
		return null
	var collider := get_collider() as Node
	if collider == null:
		return null
	if collider.has_method("interact"):
		return collider
	var parent := collider.get_parent()
	if parent != null and parent.has_method("interact"):
		return parent
	return null
