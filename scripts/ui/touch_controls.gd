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

const JOYSTICK_RADIUS := 100.0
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
# Contextual visibility (v0.3.5 declutter): USE only near an
# interactable, HORSE near/mounted, CALL when the horse is away,
# POW only with an unlocked power, POTION only when carried.
var _near_interactable: bool = false
var _near_horse: bool = false
var _mounted: bool = false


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


static var _force_touch: bool = false


static func is_touch_platform() -> bool:
	if _force_touch:
		return true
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
	_force_touch = value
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
	var top_y := 40.0 * unit
	return {
		"attack": [Vector2(s.x - 122.0 * unit, s.y - 122.0 * unit), 66.0 * unit, "ATK"],
		"block": [Vector2(s.x - 248.0 * unit, s.y - 92.0 * unit), 44.0 * unit, "BLK"],
		"jump": [Vector2(s.x - 96.0 * unit, s.y - 248.0 * unit), 44.0 * unit, "JUMP"],
		"use": [Vector2(s.x - 232.0 * unit, s.y - 218.0 * unit), 46.0 * unit, "USE"],
		"draw": [Vector2(s.x - 380.0 * unit, s.y - 110.0 * unit), 34.0 * unit, "DRAW"],
		"power": [Vector2(s.x - 356.0 * unit, s.y - 196.0 * unit), 40.0 * unit, "POW"],
		# v0.4.1: CALL/POT/HORSE sit well clear of the joystick
		# ring (home 150,-140 r100) with generous thumb spacing.
		"mount": [Vector2(338.0 * unit, s.y - 88.0 * unit), 40.0 * unit, "HORSE"],
		"whistle": [Vector2(338.0 * unit, s.y - 212.0 * unit), 34.0 * unit, "CALL"],
		"potion": [Vector2(452.0 * unit, s.y - 88.0 * unit), 36.0 * unit, "POTION"],
		"chill": [Vector2(s.x - 40.0 * unit, top_y), 27.0 * unit, "CHILL"],
		"pause": [Vector2(s.x - 98.0 * unit, top_y), 27.0 * unit, "II"],
		"camera": [Vector2(s.x - 156.0 * unit, top_y), 27.0 * unit, "CAM"],
		"quests": [Vector2(s.x - 214.0 * unit, top_y), 27.0 * unit, "QUEST"],
		# v0.4.2 PUBG HUD: BAG icon beside the left joystick
		# cluster, clear of joystick/CALL/POT/HORSE.
		"bag": [Vector2(452.0 * unit, s.y - 212.0 * unit), 36.0 * unit, "BAG"],
		"settings": [Vector2(s.x - 272.0 * unit, top_y), 27.0 * unit, "SET"],
		"map": [Vector2(s.x - 330.0 * unit, top_y), 27.0 * unit, "MAP"],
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
	# Dialogue panel owns the bottom of the screen; combat
	# buttons would draw over it. USE stays for advancing.
	if GameState.dialogue_active and id in ["attack", "block",
			"jump", "draw", "power", "potion", "mount", "whistle"]:
		return true
	match id:
		"block", "power":
			if GameState.is_chill() or _mounted:
				return true
			if id == "power":
				return _player == null or not is_instance_valid(_player) \
					or String(_player.get("selected_power")) == "" \
					or not ProgressManager.is_power_unlocked(
						String(_player.get("selected_power")))
			return false
		"use":
			return not _near_interactable
		"mount":
			return not (_near_horse or _mounted)
		"whistle":
			return _mounted or _near_horse
		"potion":
			return ProgressManager.item_count("health_potion") <= 0
		_:
			return false


## Refresh contextual visibility from the world (throttled by
## the redraw timer in _process).
func _refresh_context() -> void:
	_mounted = _player != null and is_instance_valid(_player) \
		and _player.get("mounted_horse") != null
	_near_interactable = false
	if _player != null and is_instance_valid(_player):
		var interactor: Node = _player.get_node_or_null(
			"XROrigin3D/XRCamera3D/Interactor")
		if interactor != null:
			_near_interactable = String(
				interactor.get("_current_prompt")) != ""
	_near_horse = false
	var horse := get_tree().get_first_node_in_group("horse")
	if horse != null and _player != null and is_instance_valid(_player):
		_near_horse = (horse as Node3D).global_position.distance_to(
			(_player as Node3D).global_position) < 7.0


## PUBG-style FPP/TPP segmented toggle above the left joystick.
## Returns the segment rect; left half FPP, right half TPP.
func _camera_segment_rect() -> Rect2:
	var s := _view_size()
	var unit := minf(s.x / 1280.0, s.y / 720.0)
	var width := 184.0 * unit
	var height := 46.0 * unit
	# Centred over the joystick home (150, bottom-140, r=100).
	return Rect2(150.0 * unit - width * 0.5,
		s.y - 140.0 * unit - 100.0 * unit - height - 14.0 * unit,
		width, height)


func _camera_segment_at(point: Vector2) -> String:
	var rect := _camera_segment_rect()
	if not rect.has_point(point):
		return ""
	return "fpp" if point.x < rect.position.x + rect.size.x * 0.5 else "tpp"


## Switch through the existing player camera API, so movement,
## aim and the unified melee hitbox are untouched; VR stays in
## the CAM button / Settings (player.toggle_camera guards VR,
## and the segment is inert while vr_active).
func _set_camera_segment(mode: String) -> void:
	if _player == null or not is_instance_valid(_player):
		_find_player()
	if _player == null or bool(_player.get("vr_active")):
		return
	if _player.has_method("set_camera_mode_by_name"):
		_player.set_camera_mode_by_name(mode)
	Settings.set_value("camera_mode", mode)
	queue_redraw()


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
	var segment := _camera_segment_at(point)
	if segment != "":
		_set_camera_segment(segment)
		return
	if button != "":
		_button_touches[index] = button
		_pressed_buttons[button] = true
		_press_button(button)
		queue_redraw()
	elif point.x < _view_size().x * 0.45 and point.y > _view_size().y * 0.35 \
			and _joy_touch == -1:
		_joy_touch = index
		# Clamp the floating origin near home so the ring can
		# never slide under CALL/POT (playtest overlap).
		var unit := minf(_view_size().x / 1280.0,
			_view_size().y / 720.0)
		_joy_origin = Vector2(
			clampf(point.x, 110.0 * unit, 190.0 * unit),
			clampf(point.y, _view_size().y - 185.0 * unit,
				_view_size().y - 105.0 * unit))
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
		"settings":
			_send_action_event("pause", true)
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
		"settings":
			_send_action_event("pause", false)
		"map":
			_send_action_event("open_map", false)
		"draw":
			pass # toggle fires on press only


var _redraw_timer: float = 0.0
var _context_timer: float = 0.0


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
	_context_timer -= delta
	if _context_timer <= 0.0:
		_context_timer = 0.15
		_refresh_context()
	for id in _cached_buttons():
		if _button_hidden(id) and _pressed_buttons.has(id):
			_pressed_buttons.erase(id)
			_release_button(id)
	_redraw_timer -= delta
	if visible and _redraw_timer <= 0.0:
		_redraw_timer = 0.25
		queue_redraw()


static var _vignette_texture: GradientTexture2D


## Cheap vignette: one radial-gradient rect drawn under the
## touch buttons (same _draw, buttons paint after it). Touch
## layer only; desktop/VR get none. Max alpha 0.20 at corners.
func _draw_vignette(s: Vector2) -> void:
	if _vignette_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.55, 1.0])
		gradient.colors = PackedColorArray([
			Color(0, 0, 0, 0), Color(0.01, 0.01, 0.03, 0.20)])
		_vignette_texture = GradientTexture2D.new()
		_vignette_texture.gradient = gradient
		_vignette_texture.fill = GradientTexture2D.FILL_RADIAL
		_vignette_texture.fill_from = Vector2(0.5, 0.5)
		_vignette_texture.fill_to = Vector2(1.0, 1.0)
		_vignette_texture.width = 256
		_vignette_texture.height = 256
	draw_texture_rect(_vignette_texture, Rect2(Vector2.ZERO, s), false)


func _draw_camera_segment(font: Font, gold: Color, dark: Color,
		unit: float) -> void:
	var rect := _camera_segment_rect()
	var active := "fpp"
	if _player != null and is_instance_valid(_player) \
			and _player.has_method("get_camera_mode_name"):
		active = String(_player.get_camera_mode_name())
	draw_rect(rect, dark)
	draw_rect(rect, gold, false, 2.0)
	var half := rect.size.x * 0.5
	for i in 2:
		var mode := "fpp" if i == 0 else "tpp"
		var seg := Rect2(rect.position + Vector2(half * i, 0),
			Vector2(half, rect.size.y))
		if mode == active:
			draw_rect(seg.grow(-2.0), Color(0.85, 0.68, 0.38, 0.85))
		var label := mode.to_upper()
		var font_size := int(24.0 * unit)
		var text_size := font.get_string_size(label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		draw_string(font, seg.get_center()
			- Vector2(text_size.x, -text_size.y * 0.35) * 0.5,
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
			Color(0.08, 0.06, 0.03, 0.95) if mode == active
			else Color(0.92, 0.88, 0.78, 0.95))
	draw_line(rect.position + Vector2(half, 4.0 * unit),
		rect.position + Vector2(half, rect.size.y - 4.0 * unit),
		gold, 2.0)


## Vector icons (no emoji/font dependency) for the PUBG HUD.
func _draw_icon(id: String, c: Vector2, r: float,
		col: Color) -> void:
	var u := r / 30.0
	match id:
		"pause":
			draw_rect(Rect2(c + Vector2(-9, -12) * u,
				Vector2(6, 24) * u), col)
			draw_rect(Rect2(c + Vector2(3, -12) * u,
				Vector2(6, 24) * u), col)
		"settings":
			draw_arc(c, 8.0 * u, 0, TAU, 24, col, 4.0 * u)
			for i in 6:
				var d := Vector2.from_angle(i * PI / 3.0)
				draw_line(c + d * 10.0 * u, c + d * 15.0 * u,
					col, 4.0 * u)
		"camera":
			draw_rect(Rect2(c + Vector2(-15, -9) * u,
				Vector2(30, 19) * u), col, false, 3.5 * u)
			draw_arc(c + Vector2(0, 1) * u, 6.5 * u, 0, TAU,
				24, col, 3.5 * u)
			draw_rect(Rect2(c + Vector2(-6, -14) * u,
				Vector2(12, 5) * u), col)
		"map":
			var pts := PackedVector2Array([
				c + Vector2(-14, -10) * u, c + Vector2(-5, -14) * u,
				c + Vector2(5, -10) * u, c + Vector2(14, -14) * u,
				c + Vector2(14, 10) * u, c + Vector2(5, 14) * u,
				c + Vector2(-5, 10) * u, c + Vector2(-14, 14) * u,
				c + Vector2(-14, -10) * u])
			draw_polyline(pts, col, 3.0 * u)
			draw_line(c + Vector2(-5, -14) * u,
				c + Vector2(-5, 10) * u, col, 2.5 * u)
			draw_line(c + Vector2(5, -10) * u,
				c + Vector2(5, 14) * u, col, 2.5 * u)
		"bag":
			draw_rect(Rect2(c + Vector2(-13, -6) * u,
				Vector2(26, 20) * u), col, false, 3.5 * u)
			draw_arc(c + Vector2(0, -6) * u, 8.0 * u, PI, TAU,
				20, col, 3.5 * u)
			draw_line(c + Vector2(-13, 2) * u,
				c + Vector2(13, 2) * u, col, 2.5 * u)
		"quests":
			draw_rect(Rect2(c + Vector2(-10, -14) * u,
				Vector2(20, 28) * u), col, false, 3.0 * u)
			draw_line(c + Vector2(-5, -6) * u,
				c + Vector2(5, -6) * u, col, 2.5 * u)
			draw_line(c + Vector2(-5, 0) * u,
				c + Vector2(5, 0) * u, col, 2.5 * u)
			draw_circle(c + Vector2(0, 8) * u, 2.6 * u, col)
		"chill":
			draw_arc(c, 12.0 * u, 0.6, 5.4, 28, col, 4.5 * u)
			draw_circle(c + Vector2(9, -9) * u, 2.8 * u, col)


func _draw() -> void:
	if not visible:
		return
	var s := _view_size()
	var unit := minf(s.x / 1280.0, s.y / 720.0)
	var font := get_theme_default_font()
	var gold := Color(0.78, 0.62, 0.34, 0.9)
	var dark := Color(0.05, 0.05, 0.08, 0.55)
	_draw_vignette(s)
	_draw_camera_segment(font, gold, dark, unit)
	# Slim ornate top bar behind the menu icons.
	var bar := Rect2(s.x - 366.0 * unit, 8.0 * unit,
		358.0 * unit, 64.0 * unit) # clear of CREW button
	draw_rect(bar, Color(0.04, 0.04, 0.07, 0.45))
	draw_line(bar.position, bar.position + Vector2(bar.size.x, 0),
		gold, 2.0)
	draw_line(bar.position + Vector2(0, bar.size.y),
		bar.position + bar.size, gold, 2.0)
	# Joystick: stone/iron ring with gold trim, no text clutter.
	var home := Vector2(150.0 * unit, s.y - 140.0 * unit)
	var base := _joy_origin if _joy_touch != -1 else home
	var knob := _joy_knob if _joy_touch != -1 else home
	draw_circle(base, JOYSTICK_RADIUS * unit, dark)
	draw_arc(base, JOYSTICK_RADIUS * unit, 0, TAU, 64, gold, 3.0)
	draw_arc(base, JOYSTICK_RADIUS * unit * 0.82, 0, TAU, 64,
		Color(0.78, 0.62, 0.34, 0.35), 2.0)
	for i in 4:
		var dir := Vector2.from_angle(i * PI * 0.5)
		draw_circle(base + dir * JOYSTICK_RADIUS * unit * 0.91,
			4.0 * unit, gold)
	draw_circle(knob, 44.0 * unit, Color(0.12, 0.11, 0.14, 0.75))
	draw_arc(knob, 44.0 * unit, 0, TAU, 48, gold, 2.5)
	draw_circle(knob, 10.0 * unit, Color(0.78, 0.62, 0.34, 0.5))
	for id in _cached_buttons():
		if _button_hidden(id):
			continue
		var entry: Array = _cached_buttons()[id]
		var center: Vector2 = entry[0]
		var radius: float = entry[1]
		var active := _pressed_buttons.has(id)
		# Translucent dark-glass disc (PUBG style).
		draw_circle(center, radius,
			Color(0.95, 0.75, 0.25, 0.92) if id == "power"
			else Color(0.85, 0.68, 0.38, 0.85) if active
			else Color(0.03, 0.04, 0.07, 0.48))
		draw_arc(center, radius * 0.94, -2.4, -0.7, 24,
			Color(1, 1, 1, 0.28), 2.0) # glass sheen
		draw_arc(center, radius, 0, TAU, 56, gold, 2.5)
		draw_arc(center, radius * 0.86, 0, TAU, 48,
			Color(0.78, 0.62, 0.34, 0.3), 1.5)
		if id in ["map", "bag", "quests", "camera", "pause",
				"chill", "settings"]:
			_draw_icon(id, center, radius,
				Color(0.08, 0.06, 0.03, 0.95) if active
				else Color(0.94, 0.9, 0.8, 0.95))
			continue
		var label: String = entry[2]
		if id == "potion":
			label = "POT %d" % ProgressManager.item_count("health_potion")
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
				draw_arc(center, radius * 0.8, -PI / 2.0,
					-PI / 2.0 + TAU * (1.0 - cooldown / total), 40,
					Color(1, 0.85, 0.4, 0.95), 5.0)
		var font_size := int(24.0 * unit)
		var text_size := font.get_string_size(label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		while text_size.x > radius * 1.7 and font_size > 10:
			font_size -= 2
			text_size = font.get_string_size(label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var text_pos := center \
			- Vector2(text_size.x, -text_size.y * 0.35) * 0.5
		draw_string(font, text_pos + Vector2(1.5, 1.5), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, 0.7))
		draw_string(font, text_pos, label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
			Color(0.08, 0.06, 0.03, 0.95) if active
			else Color(0.92, 0.88, 0.78, 0.95))
