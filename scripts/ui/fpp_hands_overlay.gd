class_name FppHandsOverlay
extends CanvasLayer
## FppHandsOverlay — v0.3.1 illustrated pixel-art FPP hands + ornate
## HUD frame accents (hosted by LandmarksBuilder; hud.gd untouched).
##
## States (bottom-right, code-painted 128px textures, nearest filter):
##  * SWORD  — gauntlet forearm/fist gripping at the frame edge,
##             complementing the existing 3D sword viewmodel.
##  * EMPTY  — sheathed: clean view, nothing drawn.
##  * GOBLET — raised hand holding a golden goblet (drinking potion
##             or tavern ale), tilts up toward the mouth.
##  * FIRE   — open gauntlet palm wreathed in pixel flames (casting
##             a power / fire blade active).
## State is observed externally (no edits to combat/sheathe/player):
## SheatheController.is_sheathed / player meta, RestController drink
## timer, potion inventory drops, power cooldown jumps, fire timer.
## Hidden in TPP/VR/title. Bob syncs to player speed; swing progress
## kicks the sword arm. Ornate gold corner frame draws under touch UI.

enum HandState { EMPTY, SWORD, GOBLET, FIRE }

var force_state: int = -1  # capture/QA hook; -1 = auto

var _state: int = HandState.EMPTY
var _state_timer: float = 0.0
var _hand: TextureRect
var _frame: Control
var _textures: Dictionary = {}
var _poll_timer: float = 0.0
var _time: float = 0.0
var _bob_phase: float = 0.0
var _last_potion_count: int = -1
var _last_cooldown: float = 0.0
var _main: Node


func _ready() -> void:
	layer = 12  # above HUD (10), below touch controls (20)
	add_to_group("fpp_hands_overlay")
	_main = get_parent().get_parent() if get_parent() != null else null
	_textures[HandState.SWORD] = _paint_sword_grip()
	_textures[HandState.GOBLET] = _paint_goblet()
	_textures[HandState.FIRE] = _paint_fire_palm()
	_frame = Control.new()
	_frame.name = "OrnateHudFrame"
	_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.draw.connect(_draw_frame)
	add_child(_frame)
	_hand = TextureRect.new()
	_hand.name = "FppHand"
	_hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hand.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hand.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hand.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	add_child(_hand)
	get_viewport().size_changed.connect(func() -> void:
		_frame.queue_redraw())


func set_hand_state(state: int, hold_seconds: float = 0.0) -> void:
	_state = state
	_state_timer = hold_seconds
	_refresh_texture()


func _refresh_texture() -> void:
	if _state == HandState.EMPTY:
		_hand.visible = false
	else:
		_hand.texture = _textures[_state]
		_hand.visible = true


func _process(delta: float) -> void:
	_time += delta
	_poll_timer -= delta
	if _poll_timer <= 0.0:
		_poll_timer = 0.22
		_poll_state()
	_layout(delta)


func _poll_state() -> void:
	var player := get_tree().get_first_node_in_group("player")
	var show: bool = GameState.session_started and not GameState.controls_locked \
		and player != null and not bool(player.get("vr_active")) \
		and not (player.has_method("is_tpp") and player.is_tpp())
	_frame.visible = show
	if not show:
		_hand.visible = false
		return
	if force_state >= 0:
		if _state != force_state:
			set_hand_state(force_state)
		return
	# Drinking: tavern drink timer or a potion leaving the inventory.
	var potions := 0
	for item_id in ["health_potion", "mana_potion", "power_potion",
			"stamina_potion", "tonic"]:
		potions += ProgressManager.item_count(item_id)
	if _last_potion_count >= 0 and potions < _last_potion_count:
		set_hand_state(HandState.GOBLET, 1.7)
	_last_potion_count = potions
	var rest: Node = _main.get_node_or_null("RestController") \
		if _main != null else null
	if rest != null and float(rest.get("_drink_timer")) > 0.0:
		set_hand_state(HandState.GOBLET, 0.6)
	# Casting: selected power cooldown jumping up = just cast.
	var cooldown := 0.0
	if player.has_method("power_cooldown_left"):
		cooldown = float(player.power_cooldown_left(
			String(player.get("selected_power"))))
	if cooldown > _last_cooldown + 0.5:
		set_hand_state(HandState.FIRE, 1.25)
	_last_cooldown = cooldown
	var combat: Node = player.get_node_or_null("XROrigin3D/XRCamera3D/Combat")
	if combat != null and float(combat.get("fire_blade_timer")) > 10.5 \
			and _state != HandState.GOBLET:
		set_hand_state(HandState.FIRE, 0.5)
	# Timed states (goblet/fire) fall back to sword/empty by sheathe.
	if _state_timer > 0.0:
		_state_timer -= 0.22
		if _state_timer > 0.0:
			return
	var sheathed := false
	if player.has_meta("weapon_sheathed"):
		sheathed = bool(player.get_meta("weapon_sheathed"))
	var sheathe: Node = _main.get_node_or_null("SheatheController") \
		if _main != null else null
	if sheathe != null:
		sheathed = bool(sheathe.get("is_sheathed"))
	# v0.3.6: no painted sword sprite — it overlapped ATK and
	# doubled the 3D viewmodel. Goblet/fire states still show.
	var base := HandState.EMPTY
	if _state != base:
		set_hand_state(base)
	elif not _hand.visible and base != HandState.EMPTY:
		_refresh_texture()


func _layout(delta: float) -> void:
	if not _hand.visible:
		return
	var view := get_viewport().get_visible_rect().size
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var speed := 0.0
	if player != null and "velocity" in player:
		var v: Vector3 = player.get("velocity")
		speed = Vector2(v.x, v.z).length()
	_bob_phase += delta * (2.2 + speed * 1.35)
	var bob := sin(_bob_phase) * clampf(speed, 0.0, 6.0) * 1.6 \
		+ sin(_time * 1.8) * 2.0  # idle breathing
	# Size/anchor per state; goblet rises + tilts while drinking.
	var hand_size := view.y * (0.52 if _state != HandState.SWORD else 0.44)
	var pos := Vector2(view.x - hand_size * 0.94,
		view.y - hand_size * 0.90 + bob)
	_hand.rotation = 0.0
	if _state == HandState.GOBLET:
		var raise: float = clampf(1.7 - _state_timer, 0.0, 1.0) \
			if force_state < 0 else 0.75
		pos += Vector2(-view.x * 0.10 * raise, -view.y * 0.16 * raise)
		_hand.rotation = -0.38 * raise
	elif _state == HandState.FIRE:
		pos += Vector2(-view.x * 0.05, -view.y * 0.07
			+ sin(_time * 9.0) * 3.0)
		_hand.rotation = sin(_time * 7.0) * 0.045
	elif _state == HandState.SWORD and player != null:
		var combat: Node = player.get_node_or_null(
			"XROrigin3D/XRCamera3D/Combat")
		if combat != null and combat.has_method("is_swinging") \
				and combat.is_swinging():
			var swing := float(combat.swing_progress())
			pos += Vector2(-sin(swing * PI) * view.x * 0.09,
				-sin(swing * PI) * view.y * 0.05)
			_hand.rotation = -sin(swing * PI) * 0.5
	_hand.size = Vector2(hand_size, hand_size)
	_hand.position = pos
	_hand.pivot_offset = _hand.size * 0.5


# ------------------------------------------------------------------
# Ornate HUD frame (gold corners + gems, drawn, no assets)
# ------------------------------------------------------------------

func _draw_frame() -> void:
	var view := _frame.size
	if view.x < 100.0:
		return
	var gold := Color(0.92, 0.72, 0.32, 0.9)
	var gold_dark := Color(0.55, 0.38, 0.14, 0.9)
	var gem := Color(0.85, 0.16, 0.22, 0.95)
	var m := 10.0
	var len_c := 54.0
	# Thin double border.
	_frame.draw_rect(Rect2(m, m, view.x - m * 2, view.y - m * 2),
		Color(gold, 0.35), false, 2.0)
	_frame.draw_rect(Rect2(m + 5, m + 5, view.x - (m + 5) * 2,
		view.y - (m + 5) * 2), Color(gold_dark, 0.30), false, 1.5)
	# Corner brackets + diamond gems.
	for corner in [Vector2(m, m), Vector2(view.x - m, m),
			Vector2(m, view.y - m), Vector2(view.x - m, view.y - m)]:
		var sx := 1.0 if corner.x < view.x * 0.5 else -1.0
		var sy := 1.0 if corner.y < view.y * 0.5 else -1.0
		_frame.draw_line(corner, corner + Vector2(sx * len_c, 0), gold, 5.0)
		_frame.draw_line(corner, corner + Vector2(0, sy * len_c), gold, 5.0)
		_frame.draw_line(corner + Vector2(sx * 8, sy * 8),
			corner + Vector2(sx * (len_c - 14), sy * 8), gold_dark, 2.5)
		_frame.draw_line(corner + Vector2(sx * 8, sy * 8),
			corner + Vector2(sx * 8, sy * (len_c - 14)), gold_dark, 2.5)
		var d := 9.0
		_frame.draw_colored_polygon(PackedVector2Array([
			corner + Vector2(0, -d), corner + Vector2(d, 0),
			corner + Vector2(0, d), corner + Vector2(-d, 0)]), gem)
		_frame.draw_circle(corner, 3.0, Color(1, 0.85, 0.6, 0.95))
	# Center-top crest diamond.
	var crest := Vector2(view.x * 0.5, m)
	_frame.draw_colored_polygon(PackedVector2Array([
		crest + Vector2(0, -11), crest + Vector2(14, 0),
		crest + Vector2(0, 11), crest + Vector2(-14, 0)]), gold)
	_frame.draw_circle(crest, 4.0, gem)


# ------------------------------------------------------------------
# Pixel-art painting (128x128 canvases, chunky shapes + outlines)
# ------------------------------------------------------------------

func _canvas() -> Image:
	return Image.create(128, 128, false, Image.FORMAT_RGBA8)


func _px(img: Image, x: int, y: int, color: Color) -> void:
	if x >= 0 and x < 128 and y >= 0 and y < 128:
		img.set_pixel(x, y, color)


func _rect(img: Image, x: int, y: int, w: int, h: int, color: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			_px(img, xx, yy, color)


func _ellipse(img: Image, cx: float, cy: float, rx: float, ry: float,
		color: Color) -> void:
	for y in range(int(cy - ry), int(cy + ry) + 1):
		for x in range(int(cx - rx), int(cx + rx) + 1):
			var d := Vector2((x - cx) / rx, (y - cy) / ry).length()
			if d <= 1.0:
				_px(img, x, y, color)


func _poly(img: Image, points: Array, color: Color) -> void:
	var min_y := 128
	var max_y := 0
	for p in points:
		min_y = mini(min_y, int(p.y))
		max_y = maxi(max_y, int(p.y))
	for y in range(min_y, max_y + 1):
		var nodes: Array = []
		for i in points.size():
			var a: Vector2 = points[i]
			var b: Vector2 = points[(i + 1) % points.size()]
			if (a.y <= y and b.y > y) or (b.y <= y and a.y > y):
				nodes.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x))
		nodes.sort()
		for i in range(0, nodes.size() - 1, 2):
			for x in range(int(nodes[i]), int(nodes[i + 1]) + 1):
				_px(img, x, y, color)


func _thick_line(img: Image, a: Vector2, b: Vector2, width: float,
		color: Color) -> void:
	var steps := int(a.distance_to(b)) + 1
	for i in steps + 1:
		var p := a.lerp(b, float(i) / float(maxi(steps, 1)))
		_ellipse(img, p.x, p.y, width, width, color)


func _outline(img: Image, color: Color) -> void:
	# Dark rim around every opaque pixel touching transparency.
	var copy := img.duplicate() as Image
	for y in 128:
		for x in 128:
			if copy.get_pixel(x, y).a > 0.05:
				continue
			for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1),
					Vector2i(0, -1)]:
				var nx: int = x + dir.x
				var ny: int = y + dir.y
				if nx >= 0 and nx < 128 and ny >= 0 and ny < 128 \
						and copy.get_pixel(nx, ny).a > 0.05:
					img.set_pixel(x, y, color)
					break


func _finish(img: Image) -> ImageTexture:
	_outline(img, Color(0.10, 0.07, 0.10, 1.0))
	_outline(img, Color(0.10, 0.07, 0.10, 0.55))
	return ImageTexture.create_from_image(img)


func _gauntlet_arm(img: Image, fist: Vector2, elbow: Vector2) -> void:
	## Armoured forearm from frame edge to fist + fist blob.
	var steel := Color(0.62, 0.66, 0.74)
	var steel_dark := Color(0.38, 0.42, 0.52)
	var leather := Color(0.42, 0.28, 0.16)
	_thick_line(img, elbow, fist, 17.0, steel_dark)
	_thick_line(img, elbow + Vector2(-4, -5), fist + Vector2(-3, -4), 13.0,
		steel)
	# Plate bands + gold trim near the wrist.
	for t in [0.25, 0.5, 0.75]:
		var p := elbow.lerp(fist, t)
		_thick_line(img, p + Vector2(-13, 9), p + Vector2(11, -11), 3.2,
			steel_dark)
	var wrist := elbow.lerp(fist, 0.86)
	_thick_line(img, wrist + Vector2(-14, 10), wrist + Vector2(12, -12), 4.5,
		Color(0.92, 0.72, 0.32))
	_ellipse(img, fist.x, fist.y, 19, 17, steel)
	_ellipse(img, fist.x - 5, fist.y - 6, 13, 10, Color(0.78, 0.82, 0.90))
	# Finger segments curled over the grip.
	for i in 4:
		_ellipse(img, fist.x - 13 + i * 8.5, fist.y + 9 - i * 2.0, 5.2, 6.5,
			steel_dark)
		_ellipse(img, fist.x - 14 + i * 8.5, fist.y + 6 - i * 2.0, 4.0, 4.6,
			steel)
	_rect(img, int(elbow.x) - 20, int(elbow.y) - 8, 42, 14, leather)


func _paint_sword_grip() -> ImageTexture:
	var img := _canvas()
	# Short illustrated blade stub + gold guard above the fist; the
	# 3D viewmodel blade continues the line in-game.
	_poly(img, [Vector2(66, 58), Vector2(96, 6), Vector2(104, 10),
		Vector2(80, 64)], Color(0.82, 0.87, 0.95))
	_poly(img, [Vector2(74, 60), Vector2(98, 14), Vector2(101, 17),
		Vector2(80, 62)], Color(0.62, 0.70, 0.84))
	_thick_line(img, Vector2(52, 74), Vector2(88, 52), 6.0,
		Color(0.92, 0.72, 0.32))
	_ellipse(img, 50, 92, 8, 8, Color(0.92, 0.72, 0.32))  # pommel
	_ellipse(img, 50, 92, 4, 4, Color(0.85, 0.16, 0.22))
	_thick_line(img, Vector2(54, 88), Vector2(68, 66), 7.0,
		Color(0.36, 0.22, 0.12))  # grip
	_gauntlet_arm(img, Vector2(64, 78), Vector2(122, 126))
	return _finish(img)


func _paint_goblet() -> ImageTexture:
	var img := _canvas()
	var gold := Color(0.95, 0.74, 0.30)
	var gold_dark := Color(0.72, 0.50, 0.16)
	var gold_light := Color(1.0, 0.88, 0.52)
	# Cup bowl + rim + wine surface.
	_poly(img, [Vector2(34, 26), Vector2(94, 26), Vector2(86, 62),
		Vector2(72, 74), Vector2(56, 74), Vector2(42, 62)], gold)
	_poly(img, [Vector2(42, 30), Vector2(58, 30), Vector2(54, 66),
		Vector2(46, 58)], gold_light)
	_poly(img, [Vector2(78, 30), Vector2(92, 30), Vector2(85, 60),
		Vector2(74, 70)], gold_dark)
	_ellipse(img, 64, 26, 31, 8, gold_dark)
	_ellipse(img, 64, 25, 28, 6.5, Color(0.62, 0.08, 0.20))  # wine
	_ellipse(img, 52, 24, 10, 3, Color(0.88, 0.30, 0.42))
	# Gem studs + stem + foot.
	for gx in [46, 64, 82]:
		_poly(img, [Vector2(gx, 40), Vector2(gx + 6, 48), Vector2(gx, 56),
			Vector2(gx - 6, 48)], Color(0.85, 0.16, 0.22))
	_rect(img, 59, 72, 10, 22, gold_dark)
	_ellipse(img, 64, 84, 11, 7, gold)
	_ellipse(img, 64, 100, 24, 7, gold_dark)
	_ellipse(img, 64, 97, 20, 5, gold)
	# Gauntlet hand gripping the stem from below-right.
	_gauntlet_arm(img, Vector2(72, 88), Vector2(124, 128))
	_ellipse(img, 60, 82, 7, 9, Color(0.62, 0.66, 0.74))  # thumb
	return _finish(img)


func _paint_fire_palm() -> ImageTexture:
	var img := _canvas()
	# Flame halo behind the palm (layered teardrops).
	var flames := [[64.0, 34.0, 30.0, Color(0.92, 0.36, 0.08)],
		[44.0, 48.0, 20.0, Color(0.96, 0.50, 0.10)],
		[86.0, 46.0, 21.0, Color(0.96, 0.50, 0.10)],
		[64.0, 44.0, 21.0, Color(1.0, 0.68, 0.16)],
		[64.0, 54.0, 13.0, Color(1.0, 0.88, 0.42)]]
	for flame in flames:
		var cx: float = flame[0]
		var cy: float = flame[1]
		var r: float = flame[2]
		_poly(img, [Vector2(cx, cy - r * 1.7), Vector2(cx + r * 0.72, cy + r * 0.4),
			Vector2(cx + r * 0.4, cy + r), Vector2(cx - r * 0.4, cy + r),
			Vector2(cx - r * 0.72, cy + r * 0.4)], flame[3])
		_ellipse(img, cx, cy + r * 0.45, r * 0.62, r * 0.58, flame[3])
	# Sparks.
	for spark in [Vector2(30, 30), Vector2(98, 24), Vector2(106, 58),
			Vector2(22, 62), Vector2(78, 12), Vector2(48, 14)]:
		_ellipse(img, spark.x, spark.y, 3, 3, Color(1.0, 0.80, 0.35))
	# Open gauntlet palm facing viewer + spread fingers.
	var steel := Color(0.62, 0.66, 0.74)
	var steel_dark := Color(0.38, 0.42, 0.52)
	_gauntlet_arm(img, Vector2(66, 96), Vector2(124, 128))
	_ellipse(img, 62, 82, 21, 23, steel)
	_ellipse(img, 56, 74, 13, 15, Color(0.78, 0.82, 0.90))
	_ellipse(img, 62, 84, 10, 11, Color(1.0, 0.62, 0.18))  # palm ember
	_ellipse(img, 62, 84, 5.5, 6, Color(1.0, 0.90, 0.50))
	var fingers := [[42.0, 52.0], [54.0, 44.0], [67.0, 42.0], [80.0, 48.0]]
	for finger in fingers:
		_thick_line(img, Vector2(finger[0] + 4, 68),
			Vector2(finger[0], finger[1]), 6.0, steel_dark)
		_thick_line(img, Vector2(finger[0] + 3, 66),
			Vector2(finger[0] - 1, finger[1] + 2), 4.2, steel)
	_thick_line(img, Vector2(46, 88), Vector2(32, 74), 6.5, steel_dark)
	_thick_line(img, Vector2(45, 86), Vector2(33, 75), 4.5, steel)
	return _finish(img)
