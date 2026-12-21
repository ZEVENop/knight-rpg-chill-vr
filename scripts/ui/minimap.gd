class_name Minimap
extends CanvasLayer
## Minimap — live rotating HUD minimap (v0.4.0).
##
## Top-right corner under the touch menu bar. The world rotates
## around the player (facing = up, blue arrow fixed), north
## marker orbits the rim. Icons come from MapIcons.collect()
## every 0.25 s: golden HOME, villages, Guild, Dungeon, Dragon,
## Fortress, Waystones, moving merchant caravans, quest.
## Range 95 m; farther icons pin to the rim so HOME/quest are
## always findable. Hideable via the corner button or the N key;
## hidden state persists in GameState flag "minimap_hidden"
## (carried by the normal save). Hidden during title/controls
## lock and while the full world map is open.

const RANGE_M := 95.0
const SIZE_PX := 176.0

var _canvas: Control
var _toggle_button: Button
var _icons: Array = []
var _tick: float = 0.0
var _hidden_by_user: bool = false


class MinimapCanvas:
	extends Control
	var owner_map: Minimap

	func _draw() -> void:
		if owner_map != null:
			owner_map._draw_minimap(self)


func _ready() -> void:
	layer = 11
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("minimap")
	_hidden_by_user = GameState.get_flag("minimap_hidden")
	_canvas = MinimapCanvas.new()
	_canvas.owner_map = self
	_canvas.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_canvas.position = Vector2(-SIZE_PX - 14, 84)
	_canvas.size = Vector2(SIZE_PX, SIZE_PX)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_toggle_button = Button.new()
	_toggle_button.text = "🗺"
	_toggle_button.tooltip_text = "Toggle minimap (N)"
	_toggle_button.add_theme_font_size_override("font_size", 20)
	_toggle_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toggle_button.position = Vector2(-58, 84)
	_toggle_button.size = Vector2(44, 44)
	_toggle_button.pressed.connect(toggle)
	add_child(_toggle_button)
	_refresh_icons()
	_apply_visibility()


func toggle() -> void:
	set_hidden(not _hidden_by_user)


func set_hidden(hidden: bool) -> void:
	_hidden_by_user = hidden
	GameState.set_flag("minimap_hidden", hidden)
	_apply_visibility()


func is_minimap_hidden() -> bool:
	return _hidden_by_user


func icon_count() -> int:
	return _icons.size()


func _apply_visibility() -> void:
	if _canvas != null:
		_canvas.visible = not _hidden_by_user
	if _toggle_button != null:
		# Hidden: button stays at the corner as the way back.
		# Shown: button sits just below the minimap disc.
		_toggle_button.position = Vector2(-58, 84) if _hidden_by_user \
			else Vector2(-58, 84 + SIZE_PX + 6)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_N:
			toggle()


func _process(delta: float) -> void:
	var world_map := get_tree().get_first_node_in_group("world_map")
	var map_open := world_map != null and world_map.has_method("is_open") \
		and bool(world_map.call("is_open"))
	var show := not _hidden_by_user and GameState.session_started \
		and not GameState.controls_locked and not map_open
	if _canvas.visible != show:
		_canvas.visible = show
	_toggle_button.visible = GameState.session_started \
		and not GameState.controls_locked and not map_open
	if not show:
		return
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.25
		_refresh_icons()
	_canvas.queue_redraw()


func _refresh_icons() -> void:
	_icons = MapIcons.collect(get_tree())


func _draw_minimap(canvas: Control) -> void:
	var centre := canvas.size * 0.5
	var radius := SIZE_PX * 0.5 - 4.0
	var font := canvas.get_theme_default_font()
	# Parchment disc + ink/gold rings.
	canvas.draw_circle(centre, radius, Color(0.88, 0.78, 0.58, 0.92))
	canvas.draw_circle(centre, radius * 0.66,
		Color(0.82, 0.70, 0.50, 0.55))
	canvas.draw_arc(centre, radius, 0, TAU, 64,
		Color(0.30, 0.20, 0.11), 3.0, true)
	canvas.draw_arc(centre, radius - 5.0, 0, TAU, 64,
		Color(0.92, 0.68, 0.20), 1.6, true)
	canvas.draw_arc(centre, radius * 0.5, 0, TAU, 48,
		Color(0.30, 0.20, 0.11, 0.35), 1.2, true)
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var player_pos := player.global_position
	var facing := -player.global_transform.basis.z
	var yaw := atan2(facing.x, -facing.z) # 0 = facing north (-Z)
	# North marker on the rim (rotates as the player turns).
	var north_dir := Vector2(sin(-yaw), -cos(-yaw))
	var north_pos := centre + north_dir * (radius - 13.0)
	canvas.draw_circle(north_pos, 10.0, Color(0.96, 0.89, 0.72, 0.95))
	canvas.draw_string(font, north_pos + Vector2(-5, 6), "N",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.62, 0.18, 0.14))
	# Icons: world offset rotated so facing is up, rim-pinned.
	for icon in _icons:
		var pos: Vector3 = icon["pos"]
		var offset := Vector2(pos.x - player_pos.x, pos.z - player_pos.z)
		# North-up map coords (x east, y south), then rotate by
		# -yaw so the player's facing points up.
		var rotated := offset.rotated(-yaw)
		var dist := rotated.length()
		var px := rotated / RANGE_M * radius
		if dist > RANGE_M:
			px = rotated.normalized() * (radius - 12.0)
		var point := centre + px
		var kind := String(icon["kind"])
		var discovered := bool(icon["discovered"])
		var col := MapIcons.color(kind) if discovered \
			else Color(0.45, 0.42, 0.38, 0.8)
		var dot_r := 9.0 if kind == "home" else 7.0
		canvas.draw_circle(point + Vector2(0, 1), dot_r + 1.5,
			Color(0, 0, 0, 0.35))
		canvas.draw_circle(point, dot_r + 1.5,
			Color(0.92, 0.68, 0.20) if kind == "home"
			else Color(0.30, 0.20, 0.11, 0.9))
		canvas.draw_circle(point, dot_r, col)
		var glyph := MapIcons.glyph(kind) if discovered else "?"
		var glyph_size := font.get_string_size(glyph,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
		canvas.draw_string(font,
			point + Vector2(-glyph_size.x * 0.5, 4.5), glyph,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
			Color(0.12, 0.09, 0.05))
		if kind == "home":
			canvas.draw_string(font, point + Vector2(11, 5), "HOME",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
				Color(0.55, 0.38, 0.05))
	# Player arrow, fixed pointing up, white halo.
	canvas.draw_circle(centre, 13.0, Color(1, 1, 1, 0.75))
	canvas.draw_arc(centre, 13.0, 0, TAU, 36,
		Color(0.12, 0.30, 0.72), 2.0, true)
	canvas.draw_colored_polygon(PackedVector2Array([
		centre + Vector2(0, -15), centre + Vector2(8, 9),
		centre + Vector2(0, 4), centre + Vector2(-8, 9)]),
		Color(0.14, 0.38, 0.90))
