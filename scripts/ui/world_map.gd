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

const PARCHMENT := Color(0.90, 0.80, 0.60)
const PARCHMENT_DARK := Color(0.74, 0.60, 0.40)
const INK := Color(0.30, 0.20, 0.11)
const ROAD_INK := Color(0.52, 0.38, 0.22)
const GOLD := Color(0.92, 0.68, 0.20)
const GREY := Color(0.52, 0.49, 0.44)
const FOREST := Color(0.24, 0.38, 0.24)
const RIVER := Color(0.32, 0.50, 0.66)
const MEADOW := Color(0.62, 0.68, 0.42, 0.35)
const ASH := Color(0.36, 0.33, 0.34, 0.45)
const ROCK := Color(0.45, 0.40, 0.36)

## Settlement icon kind per location id.
const ICON_KIND: Dictionary = {
	"emberford": "village", "willowmere": "village",
	"shrine": "shrine", "capital": "castle",
	"throne_hall": "castle", "meadow_camp": "camp",
	"fortress_gate": "fortress", "mushroom_outpost": "mushroom",
	"stonepeak": "village", "dungeon": "dungeon",
}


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
		"◆ quest   gold ring — tap to fast travel   ? undiscovered   blue arrow — you",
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
	# Touch arrives as emulated mouse (emulate_mouse_from_touch);
	# handling ScreenTouch too would fast-travel twice per tap.
	if not clicked:
		return
	# Pins are drawn inside the parchment inner rect (grow(-30));
	# hit-testing the full canvas offset every pin by up to 30 px.
	var rect := Rect2(Vector2.ZERO, canvas.size).grow(-30)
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
	var rng := RandomNumberGenerator.new()
	rng.seed = 1379 # fixed: stains/trees never flicker between draws
	# --- Parchment sheet: worn edge, stains, double ink border.
	canvas.draw_rect(rect, PARCHMENT_DARK)
	canvas.draw_rect(rect.grow(-8), PARCHMENT)
	for i in 46:
		var stain := Vector2(rng.randf_range(rect.position.x + 14,
			rect.end.x - 14), rng.randf_range(rect.position.y + 14,
			rect.end.y - 14))
		canvas.draw_circle(stain, rng.randf_range(6.0, 30.0),
			Color(0.72, 0.58, 0.36, rng.randf_range(0.05, 0.14)))
	canvas.draw_rect(rect.grow(-18), INK, false, 2.5)
	canvas.draw_rect(rect.grow(-24), Color(INK, 0.55), false, 1.0)
	var inner := rect.grow(-30)
	# --- Terrain region washes.
	_region_wash(canvas, inner, Vector3(0, 0, 150), 52.0, MEADOW)
	_region_wash(canvas, inner, Vector3(-27, 0, 82), 40.0, MEADOW)
	_region_wash(canvas, inner, Vector3(0, 0, 4), 48.0,
		Color(0.70, 0.66, 0.44, 0.35))
	_region_wash(canvas, inner, Vector3(53, 0, 96), 40.0,
		Color(0.50, 0.42, 0.58, 0.32)) # mushroom forest
	_region_wash(canvas, inner, Vector3(-58, 0, 18), 42.0,
		Color(0.55, 0.50, 0.42, 0.40)) # stonepeak highlands
	_region_wash(canvas, inner, Vector3(0, 0, -88), 58.0, ASH)
	_region_wash(canvas, inner, Vector3(38, 0, -92), 34.0, ASH)
	# Faint survey grid under the illustration.
	for i in range(1, 6):
		var gx := inner.position.x + inner.size.x * float(i) / 6.0
		canvas.draw_line(Vector2(gx, inner.position.y),
			Vector2(gx, inner.end.y), Color(INK, 0.10), 1.0)
		var gy := inner.position.y + inner.size.y * float(i) / 6.0
		canvas.draw_line(Vector2(inner.position.x, gy),
			Vector2(inner.end.x, gy), Color(INK, 0.10), 1.0)
	# --- River (world z=58) winding west->east into a lake, with
	# pale banks; a second stream runs south from the highlands.
	_draw_river(canvas, inner, rng)
	# --- Mountains: Stonepeak west, dark peaks guarding the north.
	_draw_mountain_range(canvas, inner, rng, Vector3(-72, 0, 34), 7, 30.0)
	_draw_mountain_range(canvas, inner, rng, Vector3(-66, 0, -6), 5, 26.0)
	_draw_mountain_range(canvas, inner, rng, Vector3(-44, 0, -96), 6, 30.0)
	_draw_mountain_range(canvas, inner, rng, Vector3(52, 0, -104), 6, 30.0)
	_draw_mountain_range(canvas, inner, rng, Vector3(70, 0, 30), 5, 24.0)
	# --- Forests: pine glyphs in named clusters.
	_draw_forest(canvas, inner, rng, Vector3(-38, 0, 128), 16, 34.0)
	_draw_forest(canvas, inner, rng, Vector3(36, 0, 140), 14, 32.0)
	_draw_forest(canvas, inner, rng, Vector3(-48, 0, 62), 12, 28.0)
	_draw_forest(canvas, inner, rng, Vector3(34, 0, 44), 12, 28.0)
	_draw_forest(canvas, inner, rng, Vector3(-36, 0, -38), 14, 32.0)
	_draw_forest(canvas, inner, rng, Vector3(40, 0, -44), 12, 30.0)
	_draw_forest(canvas, inner, rng, Vector3(62, 0, 118), 10, 26.0)
	# Mushroom caps in the mushroom forest.
	for i in 12:
		var mp := world_to_map(Vector3(53 + rng.randf_range(-20, 20), 0,
			96 + rng.randf_range(-18, 18)), inner)
		canvas.draw_arc(mp, rng.randf_range(4.0, 7.0), PI, TAU, 12,
			Color(0.55, 0.30, 0.48, 0.8), 3.0, true)
	# --- Roads: pale track with dashed ink centre line.
	for road in ROADS:
		var points := PackedVector2Array()
		for point in road:
			points.append(world_to_map(point, inner))
		if points.size() >= 2:
			canvas.draw_polyline(points, Color(0.96, 0.88, 0.68, 0.85),
				6.0, true)
			_draw_dashed(canvas, points, ROAD_INK, 2.2)
	# Bridge where the king's road crosses the river (z=58).
	var bridge := world_to_map(Vector3(0, 0, 58), inner)
	canvas.draw_rect(Rect2(bridge + Vector2(-9, -5), Vector2(18, 10)),
		Color(0.55, 0.42, 0.28))
	canvas.draw_rect(Rect2(bridge + Vector2(-9, -5), Vector2(18, 10)),
		INK, false, 1.5)
	# --- Compass rose, top-right.
	var compass := Vector2(inner.end.x - 36, inner.position.y + 42)
	canvas.draw_circle(compass, 25.0, Color(PARCHMENT, 0.65))
	canvas.draw_arc(compass, 25.0, 0, TAU, 40, INK, 1.6, true)
	for k in 4:
		var dir := Vector2.UP.rotated(TAU * float(k) / 4.0)
		var side := Vector2(-dir.y, dir.x)
		canvas.draw_colored_polygon(PackedVector2Array([
			compass + dir * 22.0, compass + side * 5.0,
			compass - side * 5.0]),
			Color(0.62, 0.18, 0.14) if k == 0 else Color(INK, 0.75))
	canvas.draw_string(font, compass + Vector2(-7, -30), "N",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 24, INK)
	# --- Settlements: illustrated icon + gold fast-travel ring.
	for location_id in ProgressManager.LOCATIONS:
		var data: Dictionary = ProgressManager.LOCATIONS[location_id]
		var point := world_to_map(data["pos"], inner)
		var kind := String(ICON_KIND.get(location_id, "village"))
		if ProgressManager.discovered.get(location_id, false):
			canvas.draw_circle(point, 17.0, Color(GOLD, 0.28))
			canvas.draw_arc(point, 16.0, 0, TAU, 36, GOLD, 3.0, true)
			_draw_settlement(canvas, point, kind, INK, 1.0)
			var label := String(data["name"])
			var text_size := font.get_string_size(label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
			var label_pos := point + Vector2(20, 6)
			if label_pos.x + text_size.x > inner.end.x:
				label_pos.x = point.x - 20 - text_size.x
			if label_pos.y > inner.end.y - 6:
				label_pos.y = point.y - 22
			for offset in [Vector2(1, 1), Vector2(-1, 1),
					Vector2(1, -1), Vector2(-1, -1)]:
				canvas.draw_string(font, label_pos + offset, label,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 18,
					Color(PARCHMENT, 0.92))
			canvas.draw_string(font, label_pos, label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 18, INK)
		else:
			_draw_settlement(canvas, point, kind, Color(GREY, 0.55), 0.9)
			canvas.draw_arc(point, 14.0, 0, TAU, 32, Color(GREY, 0.7),
				1.8, true)
			canvas.draw_string(font, point + Vector2(12, -8), "?",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 22, GREY)
	# --- Tracked quest marker: crimson diamond, white outline.
	var tracked := String(QuestManager.tracked_quest_id)
	if tracked != "":
		var marker_pos: Vector3 = QuestManager.get_marker_position(tracked)
		if marker_pos != Vector3.ZERO:
			var point := world_to_map(marker_pos, inner)
			var diamond := PackedVector2Array([
				point + Vector2(0, -16), point + Vector2(12, 0),
				point + Vector2(0, 16), point + Vector2(-12, 0)])
			canvas.draw_colored_polygon(diamond, Color(0.72, 0.16, 0.14))
			canvas.draw_polyline(PackedVector2Array([
				diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]),
				Color.WHITE, 2.0, true)
	# --- Player arrow, rotated to facing, white halo.
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		var point := world_to_map(player.global_position, inner)
		var facing := -player.global_transform.basis.z
		var dir := Vector2(facing.x, -facing.z)
		if dir.length() < 0.01:
			dir = Vector2.UP
		dir = dir.normalized()
		var side := Vector2(-dir.y, dir.x)
		canvas.draw_circle(point, 15.0, Color(1, 1, 1, 0.6))
		canvas.draw_arc(point, 15.0, 0, TAU, 36,
			Color(0.14, 0.32, 0.72), 2.0, true)
		canvas.draw_colored_polygon(PackedVector2Array([
			point + dir * 17.0, point - dir * 10.0 + side * 9.0,
			point - dir * 4.0, point - dir * 10.0 - side * 9.0]),
			Color(0.14, 0.36, 0.85))
	# --- Legend box, bottom-left inside the parchment.
	_draw_legend(canvas, inner, font)


func _region_wash(canvas: Control, inner: Rect2, centre: Vector3,
		radius_m: float, color: Color) -> void:
	var point := world_to_map(centre, inner)
	var scale_px := inner.size.x / (MAX_X - MIN_X)
	for ring in 3:
		canvas.draw_circle(point,
			radius_m * scale_px * (1.0 - float(ring) * 0.22),
			Color(color, color.a * (0.45 + float(ring) * 0.28)))


func _draw_river(canvas: Control, inner: Rect2,
		rng: RandomNumberGenerator) -> void:
	var points := PackedVector2Array()
	for i in 25:
		var wx := lerpf(MIN_X, MAX_X, float(i) / 24.0)
		var wz := 58.0 + sin(float(i) * 0.9) * 3.2
		points.append(world_to_map(Vector3(wx, 0, wz), inner))
	canvas.draw_polyline(points, Color(0.82, 0.86, 0.78, 0.8), 11.0, true)
	canvas.draw_polyline(points, Color(RIVER, 0.85), 7.0, true)
	canvas.draw_polyline(points, Color(0.62, 0.76, 0.88, 0.7), 2.5, true)
	# Lake west, where the river widens.
	var lake := world_to_map(Vector3(-58, 0, 58), inner)
	canvas.draw_circle(lake, 17.0, Color(RIVER, 0.8))
	canvas.draw_circle(lake + Vector2(-4, -4), 10.0,
		Color(0.55, 0.70, 0.84, 0.8))
	canvas.draw_arc(lake, 17.0, 0, TAU, 36, Color(INK, 0.35), 1.2, true)
	# Highland stream joining from Stonepeak.
	var stream := PackedVector2Array()
	for i in 9:
		var t := float(i) / 8.0
		stream.append(world_to_map(Vector3(
			lerpf(-58.0, -46.0, t) + sin(t * 9.0) * 2.0, 0,
			lerpf(26.0, 56.0, t)), inner))
	canvas.draw_polyline(stream, Color(RIVER, 0.75), 4.0, true)


func _draw_mountain_range(canvas: Control, inner: Rect2,
		rng: RandomNumberGenerator, centre: Vector3, count: int,
		spread_m: float) -> void:
	for i in count:
		var wx := centre.x + rng.randf_range(-spread_m, spread_m)
		var wz := centre.z + rng.randf_range(-10.0, 10.0)
		var base := world_to_map(Vector3(wx, 0, wz), inner)
		var w := rng.randf_range(13.0, 20.0)
		var h := rng.randf_range(16.0, 26.0)
		var peak := base + Vector2(0, -h)
		canvas.draw_colored_polygon(PackedVector2Array([
			base + Vector2(-w, 0), peak, base + Vector2(w, 0)]),
			Color(ROCK, 0.9))
		canvas.draw_colored_polygon(PackedVector2Array([
			peak, base + Vector2(w, 0), base + Vector2(0, 0)]),
			Color(ROCK.darkened(0.28), 0.9))
		# Snow cap.
		canvas.draw_colored_polygon(PackedVector2Array([
			peak, peak + Vector2(-w * 0.30, h * 0.34),
			peak + Vector2(-w * 0.08, h * 0.26),
			peak + Vector2(w * 0.10, h * 0.36),
			peak + Vector2(w * 0.30, h * 0.34)]),
			Color(0.94, 0.93, 0.88, 0.95))
		canvas.draw_polyline(PackedVector2Array([
			base + Vector2(-w, 0), peak, base + Vector2(w, 0)]),
			Color(INK, 0.55), 1.4, true)


func _draw_forest(canvas: Control, inner: Rect2,
		rng: RandomNumberGenerator, centre: Vector3, count: int,
		spread_m: float) -> void:
	for i in count:
		var wx := centre.x + rng.randf_range(-spread_m, spread_m)
		var wz := centre.z + rng.randf_range(-spread_m * 0.55,
			spread_m * 0.55)
		_draw_pine(canvas, world_to_map(Vector3(wx, 0, wz), inner),
			rng.randf_range(0.8, 1.25), FOREST)


func _draw_pine(canvas: Control, base: Vector2, scale: float,
		color: Color) -> void:
	canvas.draw_line(base, base + Vector2(0, -4.0 * scale),
		Color(0.36, 0.25, 0.15), 2.2 * scale)
	for tier in 3:
		var w := (8.5 - float(tier) * 2.2) * scale
		var y := base.y - (3.0 + float(tier) * 5.0) * scale
		canvas.draw_colored_polygon(PackedVector2Array([
			Vector2(base.x - w, y), Vector2(base.x, y - 8.0 * scale),
			Vector2(base.x + w, y)]),
			color.lightened(float(tier) * 0.08))


func _draw_dashed(canvas: Control, points: PackedVector2Array,
		color: Color, width: float) -> void:
	var carry := 0.0
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var length := a.distance_to(b)
		var travelled := carry
		while travelled < length:
			var dash_end := minf(travelled + 7.0, length)
			canvas.draw_line(a.lerp(b, travelled / length),
				a.lerp(b, dash_end / length), color, width, true)
			travelled += 12.0
		carry = travelled - length


## Illustrated settlement glyphs, ink on parchment.
func _draw_settlement(canvas: Control, point: Vector2, kind: String,
		ink: Color, scale: float) -> void:
	match kind:
		"castle", "fortress":
			var dark := ink if kind == "castle" \
				else Color(0.16, 0.14, 0.18)
			# Keep + twin towers with crenellations and a banner.
			canvas.draw_rect(Rect2(point + Vector2(-6, -14) * scale,
				Vector2(12, 20) * scale), dark)
			for side in [-1.0, 1.0]:
				var tower := point + Vector2(side * 11.0, 0) * scale
				canvas.draw_rect(Rect2(tower + Vector2(-4, -9) * scale,
					Vector2(8, 15) * scale), dark)
				for tooth in 3:
					canvas.draw_rect(Rect2(
						tower + Vector2(-4 + tooth * 3.0, -12) * scale,
						Vector2(2, 3) * scale), dark)
			for tooth in 4:
				canvas.draw_rect(Rect2(
					point + Vector2(-6 + tooth * 3.4, -17) * scale,
					Vector2(2.2, 3) * scale), dark)
			canvas.draw_line(point + Vector2(0, -17) * scale,
				point + Vector2(0, -24) * scale, ink, 1.6)
			canvas.draw_colored_polygon(PackedVector2Array([
				point + Vector2(0, -24) * scale,
				point + Vector2(8, -21.5) * scale,
				point + Vector2(0, -19) * scale]),
				Color(0.62, 0.18, 0.14))
			canvas.draw_rect(Rect2(point + Vector2(-2.5, -2) * scale,
				Vector2(5, 8) * scale), PARCHMENT)
		"shrine":
			canvas.draw_arc(point + Vector2(0, 4) * scale, 8.0 * scale,
				PI, TAU, 20, ink, 3.0, true)
			canvas.draw_line(point + Vector2(-8, 4) * scale,
				point + Vector2(-8, 8) * scale, ink, 3.0)
			canvas.draw_line(point + Vector2(8, 4) * scale,
				point + Vector2(8, 8) * scale, ink, 3.0)
			canvas.draw_circle(point + Vector2(0, -1) * scale,
				2.6 * scale, GOLD)
		"camp":
			for log_side in [-1.0, 1.0]:
				canvas.draw_line(point + Vector2(log_side * 8, 7) * scale,
					point + Vector2(-log_side * 3, 3) * scale,
					Color(0.40, 0.28, 0.16), 3.0)
			canvas.draw_colored_polygon(PackedVector2Array([
				point + Vector2(0, -13) * scale,
				point + Vector2(6, 2) * scale,
				point + Vector2(0, 5) * scale,
				point + Vector2(-6, 2) * scale]),
				Color(0.85, 0.42, 0.14))
			canvas.draw_colored_polygon(PackedVector2Array([
				point + Vector2(0, -7) * scale,
				point + Vector2(3.2, 2) * scale,
				point + Vector2(-3.2, 2) * scale]),
				Color(0.97, 0.75, 0.30))
		"mushroom":
			canvas.draw_arc(point + Vector2(0, 1) * scale, 10.0 * scale,
				PI, TAU, 20, Color(0.55, 0.30, 0.48), 6.0, true)
			canvas.draw_rect(Rect2(point + Vector2(-3.5, 0) * scale,
				Vector2(7, 8) * scale), Color(0.88, 0.82, 0.70))
			canvas.draw_circle(point + Vector2(-4, -5) * scale,
				1.8 * scale, PARCHMENT)
			canvas.draw_circle(point + Vector2(3.5, -7) * scale,
				1.5 * scale, PARCHMENT)
		"dungeon":
			canvas.draw_colored_polygon(PackedVector2Array([
				point + Vector2(-11, 8) * scale,
				point + Vector2(-6, -8) * scale,
				point + Vector2(2, -12) * scale,
				point + Vector2(11, 8) * scale]), ROCK.darkened(0.15))
			canvas.draw_arc(point + Vector2(0, 8) * scale, 5.5 * scale,
				PI, TAU, 16, Color(0.08, 0.07, 0.09), 5.0, true)
		_: # village: two houses with pitched roofs
			for spec in [[-7.0, 1.0], [6.0, 0.78]]:
				var home := point + Vector2(spec[0], 6.0) * scale
				var hs: float = spec[1] * scale
				canvas.draw_rect(Rect2(home + Vector2(-6, -8) * hs,
					Vector2(12, 9) * hs), Color(0.88, 0.80, 0.64))
				canvas.draw_rect(Rect2(home + Vector2(-6, -8) * hs,
					Vector2(12, 9) * hs), ink, false, 1.4)
				canvas.draw_colored_polygon(PackedVector2Array([
					home + Vector2(-8, -8) * hs,
					home + Vector2(0, -15) * hs,
					home + Vector2(8, -8) * hs]),
					Color(0.58, 0.30, 0.20))
				canvas.draw_rect(Rect2(home + Vector2(-2, -4) * hs,
					Vector2(4, 5) * hs), ink)


func _draw_legend(canvas: Control, inner: Rect2, font: Font) -> void:
	var box := Rect2(inner.position + Vector2(10, inner.size.y - 118),
		Vector2(168, 108))
	canvas.draw_rect(box, Color(PARCHMENT, 0.88))
	canvas.draw_rect(box, INK, false, 1.6)
	canvas.draw_string(font, box.position + Vector2(10, 20), "Legend",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 17, INK)
	var rows := ["forest", "mountains", "river", "settlement"]
	for i in rows.size():
		var y := box.position.y + 40.0 + float(i) * 18.0
		var glyph := Vector2(box.position.x + 18, y)
		match rows[i]:
			"forest":
				_draw_pine(canvas, glyph + Vector2(0, 5), 0.85, FOREST)
			"mountains":
				canvas.draw_colored_polygon(PackedVector2Array([
					glyph + Vector2(-9, 5), glyph + Vector2(0, -8),
					glyph + Vector2(9, 5)]), ROCK)
			"river":
				canvas.draw_line(glyph + Vector2(-10, 0),
					glyph + Vector2(10, 0), RIVER, 4.0, true)
			"settlement":
				_draw_settlement(canvas, glyph, "village", INK, 0.62)
		canvas.draw_string(font, Vector2(box.position.x + 38, y + 5),
			String(rows[i]).capitalize(),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK)
