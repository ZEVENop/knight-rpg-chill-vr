class_name HealthBar3D
extends Node3D
## HealthBar3D — world-space billboard HP bar floating over an enemy.
##
## Two unshaded QuadMeshes (dark background + coloured foreground)
## with billboard materials, so the bar always faces the camera in
## FPP/TPP/VR without any per-frame code. The foreground quad is
## scaled and offset in local space so it drains from the right;
## the billboard rotates each quad around its own origin, which
## keeps the left edge anchored for the usual viewing angles.
##
## Usage:
##   var bar := HealthBar3D.new()
##   bar.position = Vector3(0, 2.35, 0)
##   add_child(bar)
##   bar.set_fraction(hp / max_hp)   # 0..1, hides itself at 0
##   bar.set_visible_bar(false)      # e.g. until first damaged
## Scale the node (bar.scale = Vector3(1.8, 1.4, 1)) for bosses.

const BAR_WIDTH: float = 1.1
const BAR_HEIGHT: float = 0.14
const BORDER: float = 0.03

var _fraction: float = 1.0
var _bar_visible: bool = true
var _bg: MeshInstance3D
var _fg: MeshInstance3D
var _fg_material: StandardMaterial3D


func _init() -> void:
	name = "HealthBar3D"
	_build()


func _build() -> void:
	if _bg != null:
		return
	# Background: slightly larger dark quad reads as a border.
	_bg = MeshInstance3D.new()
	_bg.name = "Background"
	var bg_mesh := QuadMesh.new()
	bg_mesh.size = Vector2(BAR_WIDTH + BORDER * 2.0, BAR_HEIGHT + BORDER * 2.0)
	bg_mesh.material = _bar_material(Color(0.04, 0.04, 0.07, 0.82), 10)
	_bg.mesh = bg_mesh
	_bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_bg)
	# Foreground: full-size quad, scaled in x by the fraction.
	_fg = MeshInstance3D.new()
	_fg.name = "Foreground"
	var fg_mesh := QuadMesh.new()
	fg_mesh.size = Vector2(BAR_WIDTH, BAR_HEIGHT)
	_fg_material = _bar_material(Color(0.25, 0.9, 0.3, 1.0), 11)
	fg_mesh.material = _fg_material
	_fg.mesh = fg_mesh
	_fg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fg)
	_apply()


static func _bar_material(color: Color, priority: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.no_depth_test = false
	material.render_priority = priority
	return material


## Set HP fraction 0..1. Colour runs green -> yellow -> red as it
## drains; the bar hides itself at (near) zero.
func set_fraction(f: float) -> void:
	_fraction = clampf(f, 0.0, 1.0)
	_build()
	_apply()


func get_fraction() -> float:
	return _fraction


## Show/hide without losing the fraction (hidden until damaged,
## hidden on death, shown again on respawn...).
func set_visible_bar(bar_visible: bool) -> void:
	_bar_visible = bar_visible
	_build()
	_apply()


func _apply() -> void:
	if _fg == null:
		return
	visible = _bar_visible and _fraction > 0.001
	# Anchor the left edge: shrink in x and shift the quad centre
	# left by half the lost width.
	var shown := maxf(_fraction, 0.001)
	_fg.scale = Vector3(shown, 1.0, 1.0)
	_fg.position = Vector3(-BAR_WIDTH * (1.0 - shown) * 0.5, 0.0, 0.0)
	_fg_material.albedo_color = _fraction_color(_fraction)


static func _fraction_color(f: float) -> Color:
	var green := Color(0.25, 0.9, 0.3)
	var yellow := Color(0.98, 0.82, 0.15)
	var red := Color(0.92, 0.18, 0.14)
	if f >= 0.5:
		return yellow.lerp(green, (f - 0.5) * 2.0)
	return red.lerp(yellow, f * 2.0)
