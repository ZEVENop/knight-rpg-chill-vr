class_name TouchControls
extends Control
## TouchControls — phone/tablet controls drawn over the HUD.
##
## Left thumb: virtual joystick (push to the rim to sprint).
## Right thumb: drag anywhere that is not a button to look around.
## Buttons feed the same Input actions as keyboard/mouse, so the
## player, horse and combat code paths are shared, never duplicated.
## Only shown on touch devices; force with the --touch-controls
## user argument for desktop testing.

const JOYSTICK_RADIUS := 110.0
const JOYSTICK_DEADZONE := 0.14
const SPRINT_THRESHOLD := 0.92
const LOOK_SENSITIVITY := 0.0042

var force_visible: bool = false

var _player: Node = null
var _joy_touch: int = -1
var _joy_origin: Vector2 = Vector2.ZERO
var _joy_knob: Vector2 = Vector2.ZERO
var _joy_vector: Vector2 = Vector2.ZERO
var _look_touch: int = -1
var _button_touches: Dictionary = {} # touch index -> button id
var _pressed_buttons: Dictionary = {} # button id -> true


static func is_touch_platform() -> bool:
	return DisplayServer.is_touchscreen_available() \
		or OS.has_feature("mobile") or OS.has_feature("web_android") \
		or OS.has_feature("web_ios")


## Pure joystick math, unit-tested headless: offset from the joystick
## origin becomes a move vector (x = strafe, y = forward/back with
## forward negative, matching Input.get_vector conventions).
static func compute_joystick_vector(offset: Vector2, radius: float) -> Vector2:
	if radius <= 0.0:
		return Vector2.ZERO
	var vector := offset / radius
	if vector.length() > 1.0:
		vector = vector.normalized()
	if vector.length() < JOYSTICK_DEADZONE:
		return Vector2.ZERO
	return vector


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if "--touch-controls" in OS.get_cmdline_user_args():
		force_visible = true
	visible = force_visible or is_touch_platform()
	call_deferred("_find_player")


func set_force_visible(value: bool) -> void:
	force_visible = value
	visible = value or is_touch_platform()
	queue_redraw()


func get_joystick_vector() -> Vector2:
	return _joy_vector


func _find_player() -> void:
	_player = get_tree().get_first_node_in_group("player")


# Button layout in viewport fractions so it scales with stretch:
# id -> [center_x, center_y, radius_px_at_720p, label]
func _buttons() -> Dictionary:
	var s := size
	var unit := minf(s.x / 1280.0, s.y / 720.0)
	return {
		"attack": [Vector2(s.x - 150.0 * unit, s.y - 150.0 * unit), 74.0 * unit, "ATK"],
		"block": [Vector2(s.x - 300.0 * unit, s.y - 105.0 * unit), 56.0 * unit, "BLK"],
		"jump": [Vector2(s.x - 120.0 * unit, s.y - 320.0 * unit), 56.0 * unit, "JUMP"],
		"use": [Vector2(s.x - 285.0 * unit, s.y - 270.0 * unit), 52.0 * unit, "USE"],
		"chill": [Vector2(s.x - 80.0 * unit, 76.0 * unit), 50.0 * unit, "CHILL"],
		"pause": [Vector2(s.x - 205.0 * unit, 76.0 * unit), 44.0 * unit, "II"],
		"mount": [Vector2(300.0 * unit, s.y - 105.0 * unit), 50.0 * unit, "HORSE"],
		"whistle": [Vector2(300.0 * unit, s.y - 235.0 * unit), 44.0 * unit, "CALL"],
	}


func _button_at(point: Vector2) -> String:
	for id in _buttons():
		var entry: Array = _buttons()[id]
		if point.distance_to(entry[0]) <= float(entry[1]) * 1.15:
			return id
	return ""


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_on_touch_pressed(touch.index, touch.position)
		else:
			_on_touch_released(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _joy_touch:
			_update_joystick(drag.position)
		elif drag.index == _look_touch and _player != null \
				and _player.has_method("apply_look_delta"):
			_player.apply_look_delta(drag.relative * LOOK_SENSITIVITY)


func _on_touch_pressed(index: int, point: Vector2) -> void:
	var button := _button_at(point)
	if button != "":
		_button_touches[index] = button
		_pressed_buttons[button] = true
		_press_button(button)
		queue_redraw()
	elif point.x < size.x * 0.45 and point.y > size.y * 0.35 \
			and _joy_touch == -1:
		_joy_touch = index
		_joy_origin = point
		_update_joystick(point)
	elif _look_touch == -1:
		_look_touch = index


func _on_touch_released(index: int) -> void:
	if index == _joy_touch:
		_joy_touch = -1
		_joy_vector = Vector2.ZERO
		_apply_move_actions(Vector2.ZERO)
		queue_redraw()
	elif index == _look_touch:
		_look_touch = -1
	elif _button_touches.has(index):
		var button: String = _button_touches[index]
		_button_touches.erase(index)
		if button not in _button_touches.values():
			_pressed_buttons.erase(button)
			_release_button(button)
		queue_redraw()


func _update_joystick(point: Vector2) -> void:
	var offset := point - _joy_origin
	if offset.length() > JOYSTICK_RADIUS:
		offset = offset.normalized() * JOYSTICK_RADIUS
	_joy_knob = _joy_origin + offset
	_joy_vector = compute_joystick_vector(offset, JOYSTICK_RADIUS)
	_apply_move_actions(_joy_vector)
	queue_redraw()


## Feed the joystick through the shared move/sprint Input actions so
## the player controller and the horse steering both just work.
func _apply_move_actions(vector: Vector2) -> void:
	_set_action("move_right", maxf(vector.x, 0.0))
	_set_action("move_left", maxf(-vector.x, 0.0))
	_set_action("move_back", maxf(vector.y, 0.0))
	_set_action("move_forward", maxf(-vector.y, 0.0))
	_set_action("sprint", 1.0 if vector.length() >= SPRINT_THRESHOLD else 0.0)


func _set_action(action: String, strength: float) -> void:
	if strength > 0.01:
		Input.action_press(action, strength)
	elif Input.is_action_pressed(action):
		Input.action_release(action)


## Event-driven actions need a real input event, not just action
## state, because player/HUD listen in _unhandled_input.
func _send_action_event(action: String, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)


func _press_button(button: String) -> void:
	match button:
		"attack":
			_send_action_event("attack", true)
		"block":
			Input.action_press("block")
		"jump":
			_send_action_event("jump", true)
		"use":
			# USE talks/interacts and also advances dialogue.
			_send_action_event("dialogue_next", true)
			_send_action_event("interact", true)
		"chill":
			_send_action_event("toggle_mode", true)
		"pause":
			_send_action_event("pause", true)
		"mount":
			_send_action_event("mount", true)
		"whistle":
			_send_action_event("whistle", true)


func _release_button(button: String) -> void:
	match button:
		"attack":
			_send_action_event("attack", false)
		"block":
			Input.action_release("block")
		"jump":
			_send_action_event("jump", false)
		"use":
			_send_action_event("dialogue_next", false)
			_send_action_event("interact", false)
		"chill":
			_send_action_event("toggle_mode", false)
		"pause":
			_send_action_event("pause", false)
		"mount":
			_send_action_event("mount", false)
		"whistle":
			_send_action_event("whistle", false)


func _draw() -> void:
	if not visible:
		return
	var unit := minf(size.x / 1280.0, size.y / 720.0)
	# Joystick: fixed home position when idle, follows the thumb.
	var home := Vector2(170.0 * unit, size.y - 170.0 * unit)
	var base := _joy_origin if _joy_touch != -1 else home
	var knob := _joy_knob if _joy_touch != -1 else home
	draw_circle(base, JOYSTICK_RADIUS * unit, Color(1, 1, 1, 0.10))
	draw_arc(base, JOYSTICK_RADIUS * unit, 0, TAU, 48, Color(1, 1, 1, 0.35), 2.0)
	draw_circle(knob, 46.0 * unit, Color(1, 1, 1, 0.28))
	var font := get_theme_default_font()
	for id in _buttons():
		var entry: Array = _buttons()[id]
		var center: Vector2 = entry[0]
		var radius: float = entry[1]
		var active := _pressed_buttons.has(id)
		draw_circle(center, radius,
			Color(1, 0.85, 0.4, 0.45) if active else Color(0, 0, 0, 0.30))
		draw_arc(center, radius, 0, TAU, 48, Color(1, 1, 1, 0.45), 2.0)
		var label: String = entry[2]
		var font_size := int(24.0 * unit)
		var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		draw_string(font, center - Vector2(text_size.x, -text_size.y * 0.35) * 0.5,
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1, 1, 1, 0.9))
