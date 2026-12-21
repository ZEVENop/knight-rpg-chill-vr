class_name InputProvider
extends Node
## InputProvider — the only script that knows which device is active.
##
## Movement code reads abstract values from here: keyboard/mouse and
## gamepad come through Input actions defined in project.godot, VR
## thumbsticks come from the XR controllers the player registers.

var left_controller: XRController3D
var right_controller: XRController3D
var xr_active: bool = false


func register_controllers(left: XRController3D, right: XRController3D) -> void:
	left_controller = left
	right_controller = right


## Desired movement in local space: x = strafe, y = forward/back.
## Forward is negative y, matching Input.get_vector conventions.
func get_move_vector() -> Vector2:
	var vector := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if xr_active and left_controller != null and left_controller.get_is_active():
		var stick := left_controller.get_vector2("primary")
		if stick.length() > 0.15:
			vector = Vector2(stick.x, -stick.y)
	return vector.limit_length(1.0)


## Horizontal turn input for VR smooth/snap turning and gamepad look.
func get_turn_axis() -> float:
	if xr_active and right_controller != null and right_controller.get_is_active():
		var stick := right_controller.get_vector2("primary")
		if absf(stick.x) > 0.2:
			return stick.x
	return 0.0


func is_sprinting() -> bool:
	return Input.is_action_pressed("sprint")


func is_blocking() -> bool:
	if Input.is_action_pressed("block"):
		return true
	# VR: holding the left trigger raises the shield.
	if xr_active and left_controller != null and left_controller.get_is_active():
		return left_controller.get_float("trigger") > 0.6
	return false
