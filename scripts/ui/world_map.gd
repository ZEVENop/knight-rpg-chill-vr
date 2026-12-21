class_name WorldMap
extends CanvasLayer
## WorldMap — full-screen parchment kingdom map.
##
## Draws roads, discovered/undiscovered locations from
## ProgressManager.LOCATIONS, the player arrow and the tracked
## quest marker. Clicking/tapping a discovered settlement
## fast-travels there and closes. Tree is paused while open.
## North is up: world -Z maps to the top of the parchment.

const MIN_X := -90.0
const MAX_X := 90.0
const MIN_Z := -120.0
const MAX_Z := 185.0
const CLICK_RADIUS := 30.0

## Road polylines in world XZ (Vector2 = x, z).
const ROADS: Array = [
	[Vector2(0, 178), Vector2(0, 150), Vector2(0, 126), Vector2(0, 104),
		Vector2(0, 82), Vector2(0, 58), Vector2(0, 24), Vector2(0, 16),
		Vector2(0, -20), Vector2(0, -80)],
	[Vector2(0, 82), Vector2(-27, 82)],
	[Vector2(0, 16), Vector2(-20, 2), Vector2(-34, 0)],
	[Vector2(0, 96), Vector2(20, 98), Vector2(36, 97), Vector2(48, 88)],
	[Vector2(-6, 19), Vector2(-30, 19), Vector2(-58, 18)],
	[Vector2(0, -76), Vector2(28, -76), Vector2(28, -92), Vector2(38, -92)],
	[Vector2(0, 104), Vector2(14, 104)],
]

const PARCHMENT := Color(0.93, 0.85, 0.66)
const PARCHMENT_DARK := Color(0.82, 0.71, 0.5)
const INK := Color(0.32, 0.22, 0.12)
const ROAD_INK := Color(0.55, 0.4, 0.24)
const GOLD := Color(0.95, 0.72, 0.2)
const GREY := Color(0.55, 0.52, 0.48)


class MapCanvas:
	extends Control
	var owner_map: WorldMap

	func _draw() -> void:
		if owner_map != null:
			owner_map._draw_map(self)

	func _gui_input(event: InputEvent) -> void:
		if owner_map != null:
			owner_map._on_map_input(event, self)


var _canvas: MapCanvas
var _open: bool = false


## Convert a world position (Vector3, or Vector2 as x/z) into a
## point inside `rect` on the parchment. North (-Z) is up.
static func world_to_map(pos: Variant, rect: Rect2) -> Vector2:
	var world_x := 0.0
	var world_z := 0.0
	if pos is Vector3:
		world_x = pos.x
		world_z = pos.z
	elif pos is Vector2:
		world_x = pos.x
		world_z = pos.y
	var u := clampf((world_x - MIN_X) / (MAX_X - MIN_X), 0.0, 1.0)
	var v := clampf((world_z - MIN_Z) / (MAX_Z - MIN_Z), 0.0, 1.0)
	return rect.position + Vector2(u * rect.size.x, v * rect.size.y)


func _ready() -> void:
	layer = 38
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("world_map")
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.06, 0.66)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 36
	panel.offset_top = 24
	panel.offset_right = -36
	panel.offset_bottom = -24
	add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	vbox.add_child(MenuStyle.make_title_label("Kingdom Map", 44))
	_canvas = MapCanvas.new()
	_canvas.owner_map = self
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.custom_minimum_size = Vector2(320, 320)
	vbox.add_child(_canvas)
	var legend := MenuStyle.make_label(
		"◆ quest   ● discovered — tap to fast travel   ? undiscovered   ▲ you",
		20, MenuStyle.PARCHMENT)
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(legend)
	var close_button := MenuStyle.make_button("Close", 26, 56)
	close_button.pressed.connect(close)
	vbox.add_child(close_button)


func open() -> void:
	_open = true
	visible = true
	get_tree().paused = true
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.play_sfx("board_open", -8.0)
	if _canvas != null:
		_canvas.queue_redraw()


func close() -> void:
	_open = false
	visible = false
	get_tree().paused = false
	if not TouchControls.is_touch_platform() and GameState.session_started:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return _open


func _on_map_input(event: InputEvent, canvas: Control) -> void:
	var click_pos := Vector2.ZERO
	var clicked := false
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			click_pos = mouse.position
			clicked = true
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			click_pos = touch.position
			clicked = true
	if not clicked:
		return
	var rect := Rect2(Vector2.ZERO, canvas.size)
	var best_id := ""
	var best_dist := CLICK_RADIUS
	for location_id in ProgressManager.LOCATIONS:
		if not ProgressManager.discovered.get(location_id, false):
			continue
		var data: Dictionary = ProgressManager.LOCATIONS[location_id]
		var point := world_to_map(data["pos"], rect)
		var dist := click_pos.distance_to(point)
		if dist < best_dist:
			best_dist = dist
			best_id = String(location_id)
	if best_id != "" and ProgressManager.fast_travel(best_id):
		close()


func _draw_map(canvas: Control) -> void:
	var rect := Rect2(Vector2.ZERO, canvas.size)
	var font := canvas.get_theme_default_font()
	# Parchment sheet with a darker worn edge.
	canvas.draw_rect(rect, PARCHMENT_DARK)
	canvas.draw_rect(rect.grow(-10), PARCHMENT)
	canvas.draw_rect(rect.grow(-22), INK, false, 2.0)
	var inner := rect.grow(-30)
	# Faint latitude/longitude grid.
	for i in range(1, 6):
		var gx := inner.position.x + inner.size.x * float(i) / 6.0
		canvas.draw_line(Vector2(gx, inner.position.y),
			Vector2(gx, inner.end.y), Color(INK, 0.14), 1.0)
		var gy := inner.position.y + inner.size.y * float(i) / 6.0
		canvas.draw_line(Vector2(inner.position.x, gy),
			Vector2(inner.end.x, gy), Color(INK, 0.14), 1.0)
	# River band (world z=58) and lake, under the roads.
	var river_a := world_to_map(Vector3(MIN_X, 0, 58), inner)
	var river_b := world_to_map(Vector3(MAX_X, 0, 58), inner)
	canvas.draw_line(river_a, river_b, Color(0.4, 0.62, 0.9, 0.75), 7.0)
	canvas.draw_circle(world_to_map(Vector3(-52, 0, 58), inner), 13.0,
		Color(0.4, 0.62, 0.9, 0.75))
	# Mushroom forest blob.
	canvas.draw_circle(world_to_map(Vector3(53, 0, 96), inner), 26.0,
		Color(0.55, 0.42, 0.85, 0.4))
	# Roads.
	for road in ROADS:
		var points := PackedVector2Array()
		for point in road:
			points.append(world_to_map(point, inner))
		if points.size() >= 2:
			canvas.draw_polyline(points, ROAD_INK, 3.5, true)
	# Compass rose, top-right of the parchment.
	var compass := Vector2(inner.end.x - 34, inner.position.y + 40)
	canvas.draw_circle(compass, 24.0, Color(PARCHMENT, 0.6))
	canvas.draw_arc(compass, 24.0, 0, TAU, 40, INK, 1.6, true)
	canvas.draw_colored_polygon(PackedVector2Array([
		compass + Vector2(0, -22), compass + Vector2(6, 0),
		compass + Vector2(-6, 0)]), Color(0.72, 0.2, 0.16))
	canvas.draw_string(font, compass + Vector2(-7, -28), "N",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 24, INK)
	# Settlements / locations.
	for location_id in ProgressManager.LOCATIONS:
		var data: Dictionary = ProgressManager.LOCATIONS[location_id]
		var point := world_to_map(data["pos"], inner)
		if ProgressManager.discovered.get(location_id, false):
			canvas.draw_circle(point, 10.0, Color(INK, 0.85))
			canvas.draw_circle(point, 7.5, GOLD)
			canvas.draw_circle(point, 3.0, Color(1, 0.95, 0.8))
			var label := String(data["name"])
			var text_size := font.get_string_size(label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 19)
			var label_pos := point + Vector2(13, 6)
			if label_pos.x + text_size.x > inner.end.x:
				label_pos.x = point.x - 13 - text_size.x
			canvas.draw_string(font, label_pos + Vector2(1, 1), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color(PARCHMENT, 0.9))
			canvas.draw_string(font, label_pos, label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 19, INK)
		else:
			canvas.draw_circle(point, 9.0, Color(GREY, 0.35))
			canvas.draw_arc(point, 9.0, 0, TAU, 28, GREY, 1.8, true)
			canvas.draw_string(font, point + Vector2(-6, 7), "?",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 22, GREY)
	# Tracked quest marker: magenta diamond.
	var tracked := String(QuestManager.tracked_quest_id)
	if tracked != "":
		var marker_pos: Vector3 = QuestManager.get_marker_position(tracked)
		if marker_pos != Vector3.ZERO:
			var point := world_to_map(marker_pos, inner)
			var diamond := PackedVector2Array([
				point + Vector2(0, -15), point + Vector2(11, 0),
				point + Vector2(0, 15), point + Vector2(-11, 0)])
			canvas.draw_colored_polygon(diamond, Color(0.9, 0.25, 0.75))
			canvas.draw_polyline(PackedVector2Array([
				diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]),
				Color.WHITE, 2.0, true)
	# Player arrow, rotated to facing.
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		var point := world_to_map(player.global_position, inner)
		var facing := -player.global_transform.basis.z
		var dir := Vector2(facing.x, -facing.z)
		if dir.length() < 0.01:
			dir = Vector2.UP
		dir = dir.normalized()
		var side := Vector2(-dir.y, dir.x)
		canvas.draw_circle(point, 13.0, Color(1, 1, 1, 0.55))
		canvas.draw_colored_polygon(PackedVector2Array([
			point + dir * 16.0, point - dir * 10.0 + side * 9.0,
			point - dir * 4.0, point - dir * 10.0 - side * 9.0]),
			Color(0.16, 0.4, 0.9))
