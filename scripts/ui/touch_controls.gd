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


## Pure platform check, unit-tested headless. Android/iOS must always
## get touch controls: on the first phone playtest the overlay never
## appeared, so do not rely on touchscreen detection alone — the OS
## name and feature tags are checked first and unconditionally.
static func platform_wants_touch(os_name: String, features: Array) -> bool:
	if os_name == "Android" or os_name == "iOS":
		return true
	for feature in ["android", "ios", "mobile", "web_android", "web_ios"]:
		if feature in features:
			return true
	return false


## With emulate_mouse_from_touch ON (required so menu Buttons,
## LineEdits and sliders receive taps), every screen touch ALSO
## arrives as an InputEventMouseButton/Motion. Gameplay code must
## ignore those: attack/block/dialogue are bound to mouse buttons,
## so an unguarded tap anywhere would swing the sword. Real touch
## gameplay input arrives as InputEventScreenTouch/Drag and as
## InputEventAction from the overlay buttons, never as mouse.
static func is_emulated_mouse_event(event: InputEvent) -> bool:
	return is_touch_platform() and (event is InputEventMouseButton
		or event is InputEventMouseMotion)


static func is_touch_platform() -> bool:
	var features: Array = []
	for feature in ["android", "ios", "mobile", "web_android", "web_ios"]:
		if OS.has_feature(feature):
			features.append(feature)
	return "--touch-controls" in OS.get_cmdline_user_args() \
		or platform_wants_touch(OS.get_name(), features) \
		or DisplayServer.is_touchscreen_available()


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
	# The overlay is created during Main._ready, before the viewport
	# has its final size on a phone. Redraw once layout settles, and
	# on every resize, or the first _draw can happen at size zero and
	# the controls stay invisible (first playtest bug).
	queue_redraw()
	call_deferred("queue_redraw")


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


## Viewport size with a fallback: `size` can still be zero on the
## first frames after being added under a CanvasLayer.
func _view_size() -> Vector2:
	if size.x > 1.0 and size.y > 1.0:
		return size
	return get_viewport_rect().size


func set_force_visible(value: bool) -> void:
	force_visible = value
	visible = value or is_touch_platform()
	queue_redraw()


func get_joystick_vector() -> Vector2:
	return _joy_vector


func _find_player() -> void:
	_player = get_tree().get_first_node_in_group("player")


# Button layout (FIXPASS 9): one clean top row of small circles
# at the top-right — MAP BAG QUEST CAM II CHILL, with the CREW
# circle (PartyUI) continuing the row at x-638 — so nothing sits
# over the HP bars / Mission / Gold text at the top-left.
# DRAW/SHEATHE sits with the right-hand action cluster.
# id -> [center, radius_px_at_720p, label]
func _buttons() -> Dictionary:
	var s := _view_size()
	var unit := minf(s.x / 1280.0, s.y / 720.0)
	var top_y := 64.0 * unit
	return {
		"attack": [Vector2(s.x - 140.0 * unit, s.y - 140.0 * unit), 76.0 * unit, "ATK"],
		"block": [Vector2(s.x - 300.0 * unit, s.y - 100.0 * unit), 58.0 * unit, "BLK"],
		"jump": [Vector2(s.x - 115.0 * unit, s.y - 315.0 * unit), 56.0 * unit, "JUMP"],
		"use": [Vector2(s.x - 285.0 * unit, s.y - 265.0 * unit), 54.0 * unit, "USE"],
		"draw": [Vector2(s.x - 445.0 * unit, s.y - 235.0 * unit), 54.0 * unit, "DRAW"],
		"power": [Vector2(s.x - 460.0 * unit, s.y - 100.0 * unit), 54.0 * unit, "POW"],
		"mount": [Vector2(330.0 * unit, s.y - 100.0 * unit), 52.0 * unit, "HORSE"],
		"whistle": [Vector2(330.0 * unit, s.y - 235.0 * unit), 46.0 * unit, "CALL"],
		"potion": [Vector2(465.0 * unit, s.y - 100.0 * unit), 50.0 * unit, "POTION"],
		"chill": [Vector2(s.x - 62.0 * unit, top_y), 42.0 * unit, "CHILL"],
		"pause": [Vector2(s.x - 158.0 * unit, top_y), 42.0 * unit, "II"],
		"camera": [Vector2(s.x - 254.0 * unit, top_y), 42.0 * unit, "CAM"],
		"quests": [Vector2(s.x - 350.0 * unit, top_y), 42.0 * unit, "QUEST"],
		"bag": [Vector2(s.x - 446.0 * unit, top_y), 42.0 * unit, "BAG"],
		"map": [Vector2(s.x - 542.0 * unit, top_y), 42.0 * unit, "MAP"],
	}


var _buttons_cache: Dictionary = {}
var _buttons_cache_size: Vector2 = Vector2.ZERO


func _cached_buttons() -> Dictionary:
	var s := _view_size()
	if s != _buttons_cache_size:
		_buttons_cache_size = s
		_buttons_cache = _buttons()
	return _buttons_cache


## BLK/POW hide in Chill Mode and while calmly riding: no
## combat buttons cluttering a peaceful ride (v0.3.4 declutter).
func _button_hidden(id: String) -> bool:
	if id != "block" and id != "power":
		return false
	if GameState.is_chill():
		return true
	return _player != null and is_instance_valid(_player) \
		and _player.get("mounted_horse") != null


func _button_at(point: Vector2) -> String:
	for id in _cached_buttons():
		if _button_hidden(id):
			continue
		var entry: Array = _cached_buttons()[id]
		if point.distance_to(entry[0]) <= float(entry[1]) * 1.15:
			return id
	return ""


func _input(event: InputEvent) -> void:
	if not visible or GameState.controls_locked:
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
			_player.apply_look_delta(drag.relative * LOOK_SENSITIVITY * Settings.look_sensitivity)


func _on_touch_pressed(index: int, point: Vector2) -> void:
	var button := _button_at(point)
	# While paused a menu owns the screen; its Buttons receive the
	# tap as emulated mouse. Overlay buttons must not also fire
	# (e.g. tapping a shop row near II must not unpause the game).
	if get_tree().paused:
		return
	if button != "":
		_button_touches[index] = button
		_pressed_buttons[button] = true
		_press_button(button)
		queue_redraw()
	elif point.x < _view_size().x * 0.45 and point.y > _view_size().y * 0.35 \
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
		"camera":
			_send_action_event("toggle_camera", true)
		"quests":
			_send_action_event("toggle_missions", true)
		"potion":
			_send_action_event("use_potion", true)
		"power":
			_send_action_event("use_power", true)
		"bag":
			_send_action_event("open_bag", true)
		"map":
			_send_action_event("open_map", true)
		"draw":
			var sheathe := get_tree().get_first_node_in_group(
				"sheathe_controller")
			if sheathe != null and sheathe.has_method("toggle_sheathe"):
				sheathe.toggle_sheathe()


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
		"camera":
			_send_action_event("toggle_camera", false)
		"quests":
			_send_action_event("toggle_missions", false)
		"potion":
			_send_action_event("use_potion", false)
		"power":
			_send_action_event("use_power", false)
		"bag":
			_send_action_event("open_bag", false)
		"map":
			_send_action_event("open_map", false)
		"draw":
			pass # toggle fires on press only


var _redraw_timer: float = 0.0


func _process(delta: float) -> void:
	# Hide under menus (title layer is hidden by main.gd; shops,
	# board, map and pause all pause the tree).
	var should_show := (force_visible or is_touch_platform()) \
		and not get_tree().paused
	if visible != should_show:
		visible = should_show
		if not should_show:
			_joy_touch = -1
			_look_touch = -1
			_joy_vector = Vector2.ZERO
			_apply_move_actions(Vector2.ZERO)
	if _player == null or not is_instance_valid(_player):
		_find_player()
	for id in ["block", "power"]:
		if _button_hidden(id) and _pressed_buttons.has(id):
			_pressed_buttons.erase(id)
			_release_button(id)
	_redraw_timer -= delta
	if visible and _redraw_timer <= 0.0:
		_redraw_timer = 0.25
		queue_redraw()


func _draw() -> void:
	if not visible:
		return
	var s := _view_size()
	var unit := minf(s.x / 1280.0, s.y / 720.0)
	var font := get_theme_default_font()
	# Joystick: fixed home position when idle so the player can see
	# where to put their thumb; follows the thumb while held.
	var home := Vector2(175.0 * unit, s.y - 175.0 * unit)
	var base := _joy_origin if _joy_touch != -1 else home
	var knob := _joy_knob if _joy_touch != -1 else home
	draw_circle(base, JOYSTICK_RADIUS * unit, Color(0, 0, 0, 0.35))
	draw_arc(base, JOYSTICK_RADIUS * unit, 0, TAU, 48, Color(1, 1, 1, 0.85), 3.0)
	draw_circle(knob, 48.0 * unit, Color(1, 1, 1, 0.55))
	draw_arc(knob, 48.0 * unit, 0, TAU, 48, Color(1, 1, 1, 0.85), 2.0)
	if _joy_touch == -1:
		var move_size := font.get_string_size("MOVE", HORIZONTAL_ALIGNMENT_LEFT, -1, int(26.0 * unit))
		draw_string(font, home - Vector2(move_size.x * 0.5, -move_size.y * 0.35),
			"MOVE", HORIZONTAL_ALIGNMENT_LEFT, -1, int(26.0 * unit), Color(0, 0, 0, 0.85))
	for id in _cached_buttons():
		if _button_hidden(id):
			continue
		var entry: Array = _cached_buttons()[id]
		var center: Vector2 = entry[0]
		var radius: float = entry[1]
		var active := _pressed_buttons.has(id)
		# Flat 0.85-alpha UI, never pure blown white: dark fill,
		# 0.85 ring/text, dark text shadow (bloom is off in the
		# environment too, so BAG/QUEST cannot glow).
		draw_circle(center, radius,
			Color(1, 0.85, 0.4, 0.85) if active else Color(0, 0, 0, 0.62))
		draw_arc(center, radius, 0, TAU, 48, Color(1, 1, 1, 0.85), 3.0)
		var label: String = entry[2]
		if id == "potion":
			label = "Potion %d" % ProgressManager.item_count("health_potion")
		elif id == "draw":
			var sheathed := true
			if _player != null and _player.has_meta("weapon_sheathed"):
				sheathed = bool(_player.get_meta("weapon_sheathed"))
			label = "DRAW" if sheathed else "SHEATHE"
		elif id == "power" and _player != null:
			var power_id := String(_player.get("selected_power"))
			var cooldown: float = _player.power_cooldown_left(power_id) \
				if _player.has_method("power_cooldown_left") else 0.0
			label = "POW" if cooldown <= 0.0 else "%ds" % int(ceil(cooldown))
			if cooldown > 0.0:
				var total := float(ProgressManager.POWERS[power_id]["cooldown"])
				draw_arc(center, radius * 0.82, -PI / 2.0,
					-PI / 2.0 + TAU * (1.0 - cooldown / total), 40,
					Color(1, 0.85, 0.4, 0.95), 6.0)
		# Fit the label inside its circle: long words (SHEATHE,
		# QUEST, POTION) shrink instead of spilling over neighbours.
		var font_size := int(26.0 * unit)
		var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		while text_size.x > radius * 1.72 and font_size > 11:
			font_size -= 2
			text_size = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var text_pos := center \
			- Vector2(text_size.x, -text_size.y * 0.35) * 0.5
		draw_string(font, text_pos + Vector2(1.5, 1.5), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, 0.7))
		draw_string(font, text_pos, label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
			Color(1, 1, 1, 0.85))
