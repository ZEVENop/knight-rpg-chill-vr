class_name Nameplate
extends RefCounted
## Nameplate — small, soft floating name labels for NPCs/enemies.
##
## v0.3.1: the old plates were 64pt at pixel_size 0.006-0.008
## (0.38-0.51 m tall letters) and art-built NPCs (guards etc.) had
## a label named "Label" while npc.gd looked for "NameLabel", so
## those plates never hid at all and cluttered every street.
##
## Now: small proximity-only plates (~0.14 m letters), thin dark
## outline, full strength inside 6 m, gone by 9 m — streets no
## longer fill with floating text (phone playtest: a huge
## "Campfire" plate filled the screen). Looking straight at the
## character (or fighting a damaged enemy) stretches the range a
## little so names stay readable when they matter. Owners call
## update() on a 0.25 s throttle (4x/sec), never per frame.

const SHOW_RANGE: float = 7.5
const FADE_START: float = 4.5
const LOOK_RANGE: float = 10.0
const DAMAGED_RANGE: float = 13.0
const FONT_SIZE: int = 32
const PIXEL_SIZE: float = 0.0022
const NPC_COLOR := Color(0.96, 0.90, 0.76)
const ENEMY_COLOR := Color(0.98, 0.72, 0.64)


## Style a Label3D as a nameplate. Idempotent: safe to call from
## both the builder and the owner's _ready. Starts hidden; the
## owner's throttled update() fades it in when the player is near
## (pass start_hidden=false for set-pieces with no updater, e.g.
## the boss, whose plate PerfManager distance-culls instead).
static func style(label: Label3D, color: Color = NPC_COLOR,
		scale_factor: float = 1.0, start_hidden: bool = true) -> Label3D:
	if label == null:
		return null
	label.font_size = FONT_SIZE
	label.pixel_size = PIXEL_SIZE * scale_factor
	label.outline_size = 5
	label.outline_modulate = Color(0.04, 0.03, 0.02, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.fixed_size = false
	label.shaded = false
	label.set_meta("nameplate_color", color)
	if not label.is_in_group("nameplates"):
		label.add_to_group("nameplates")
	if start_hidden:
		label.modulate = Color(color.r, color.g, color.b, 0.0)
		label.visible = false
	else:
		label.modulate = color
		label.visible = true
	return label


## Fade by distance to the player. `damaged` (enemy in combat)
## keeps the plate readable a bit further out. Alpha is the real
## gate (0 = invisible even if PerfManager toggles `visible` while
## distance-culling labels); visible=false at zero saves the draw.
static func update(label: Label3D, player_pos: Vector3,
		damaged: bool = false) -> void:
	if label == null or not label.is_inside_tree():
		return
	var dist := label.global_position.distance_to(player_pos)
	var range_m := SHOW_RANGE
	if damaged:
		range_m = DAMAGED_RANGE
	elif dist > SHOW_RANGE and _looking_at(label):
		range_m = LOOK_RANGE
	var alpha := 1.0
	if dist >= range_m:
		alpha = 0.0
	elif dist > FADE_START:
		alpha = clampf(1.0 - (dist - FADE_START)
			/ maxf(range_m - FADE_START, 0.01), 0.0, 1.0)
		# Ease so plates soften early instead of popping at range.
		alpha = alpha * alpha * (3.0 - 2.0 * alpha)
	# Face-to-face plates must not fill the screen (v0.3.6 phone:
	# companion at <1 m showed a HUD-sized "Ser Alden"). Fully
	# hidden inside 2.2 m, fading in by 3.2 m.
	if dist < 3.2:
		alpha *= clampf((dist - 2.2) / 1.0, 0.0, 1.0)
	# Never sit over the HUD: fade hard in the top button/bar
	# band and the bottom touch-button band (v0.3.4 video fix:
	# Borin / Innkeeper Tomas / Villager Marta overlapped HUD).
	var camera := label.get_viewport().get_camera_3d()
	if camera != null and alpha > 0.0:
		if camera.is_position_behind(label.global_position):
			alpha = 0.0
		else:
			var screen := camera.unproject_position(
				label.global_position)
			var view := label.get_viewport().get_visible_rect().size
			if screen.y < view.y * 0.17 or screen.y > view.y * 0.85:
				alpha *= 0.15
	var color: Color = label.get_meta("nameplate_color", NPC_COLOR)
	label.modulate = Color(color.r, color.g, color.b, alpha * 0.85)
	label.visible = alpha > 0.02


## True when the active camera is aimed roughly at the plate.
static func _looking_at(label: Label3D) -> bool:
	var camera := label.get_viewport().get_camera_3d()
	if camera == null:
		return false
	var to_label := label.global_position - camera.global_position
	if to_label.length() < 0.1:
		return true
	var forward := -camera.global_transform.basis.z
	return forward.dot(to_label.normalized()) > 0.94
