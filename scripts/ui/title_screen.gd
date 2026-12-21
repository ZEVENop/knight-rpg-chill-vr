class_name TitleScreen
extends CanvasLayer
## TitleScreen — game title, New Game / Continue / Settings, and
## knight name entry (type your own, pick a suggestion, or random).
##
## Performance (v0.3.1): the 3D world is frozen and hidden behind
## the title (PerfManager.enter_title_mode) — rendering the live
## village behind a menu was the title lag. The painted splash
## art (assets/icon/splash.png, cover-cropped + dimmed for menu
## legibility; procedural backdrop as fallback) replaces it, so
## taps respond instantly. The intro theme plays from
## AudioManager's replaceable slot; controls stay locked until the
## journey begins.

signal new_game_requested(knight_name: String)
signal continue_requested

const NAME_SUGGESTIONS: Array[String] = [
	"Kael", "Elowen", "Bram", "Aria", "Thorne", "Seraphine",
]
const RANDOM_NAMES: Array[String] = [
	"Kael", "Elowen", "Bram", "Aria", "Thorne", "Seraphine", "Cedric",
	"Rowena", "Gareth", "Isolde", "Percival", "Mirabel", "Aldous",
	"Freya", "Roland", "Guinevere", "Tristan", "Odette", "Baldwin",
	"Ysolde",
]

var _menu_panel: PanelContainer
var _name_panel: PanelContainer
var _name_edit: LineEdit
var _begin_button: Button
var _continue_button: Button
var _settings_menu: SettingsMenu
var _character_select: CharacterSelect
## Class picked on the character-select screen (read by main.gd
## when new_game_requested fires).
var selected_class: String = "knight"
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_build_menu()
	_build_name_entry()
	_settings_menu = SettingsMenu.new()
	_settings_menu.name = "SettingsMenu"
	add_child(_settings_menu)
	_character_select = CharacterSelect.new()
	_character_select.name = "CharacterSelect"
	add_child(_character_select)
	_character_select.confirmed.connect(_on_class_confirmed)
	_character_select.back_requested.connect(func() -> void:
		_set_preview_active(false)
		_name_panel.visible = true)
	_set_preview_active(false)


func show_title() -> void:
	visible = true
	_menu_panel.visible = true
	_name_panel.visible = false
	if _character_select != null:
		_character_select.close()
	_continue_button.disabled = not SaveSystem.has_save()
	_continue_button.text = "Continue" if SaveSystem.has_save() \
		else "Continue (no save yet)"


func hide_title() -> void:
	visible = false
	_set_preview_active(false)
	if _character_select != null:
		_character_select.close()


func _dim() -> void:
	var backdrop := TitleBackdrop.new()
	backdrop.name = "TitleBackdrop"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)


## Painted dusk backdrop: gradient bands, moon, mountains and a
## castle silhouette. ~30 canvas primitives, redrawn only on
## resize — effectively free next to rendering the 3D world.
class TitleBackdrop:
	extends Control

	var _splash: Texture2D

	func _init() -> void:
		resized.connect(queue_redraw)
		if ResourceLoader.exists("res://assets/icon/splash.png"):
			_splash = load("res://assets/icon/splash.png")

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 10.0 or h < 10.0:
			return
		if _splash != null:
			# Cover-crop the splash art to any aspect, then dim
			# (stronger behind the centred menu panel) so the
			# title/buttons stay readable on phone + desktop.
			var tex_size := _splash.get_size()
			var scale_factor := maxf(w / tex_size.x, h / tex_size.y)
			var drawn := tex_size * scale_factor
			draw_texture_rect(_splash,
				Rect2((Vector2(w, h) - drawn) * 0.5, drawn), false)
			draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.03, 0.07, 0.38))
			var panel_w := minf(w * 0.62, 760.0)
			draw_rect(Rect2((w - panel_w) * 0.5, 0, panel_w, h),
				Color(0.02, 0.03, 0.07, 0.30))
			return
		var top := Color(0.05, 0.08, 0.20)
		var horizon := Color(0.52, 0.31, 0.24) # muted dusk, no salmon wash
		var bands := 16
		for i in bands:
			var t := float(i) / float(bands - 1)
			draw_rect(Rect2(0, h * t * 0.78, w, h * 0.78 / bands + 1.0),
				top.lerp(horizon, pow(t, 1.6)))
		draw_rect(Rect2(0, h * 0.78, w, h * 0.22), Color(0.10, 0.14, 0.10))
		# Stars in the upper sky (fixed pseudo-random pattern).
		var rng := RandomNumberGenerator.new()
		rng.seed = 777
		for i in 48:
			var pos := Vector2(rng.randf() * w, rng.randf() * h * 0.42)
			draw_circle(pos, rng.randf_range(1.0, 2.2),
				Color(1, 1, 1, rng.randf_range(0.25, 0.8)))
		# Moon with halo.
		var moon := Vector2(w * 0.82, h * 0.18)
		draw_circle(moon, h * 0.085, Color(1.0, 0.85, 0.6, 0.16))
		draw_circle(moon, h * 0.055, Color(0.98, 0.90, 0.72))
		draw_circle(moon + Vector2(h * 0.02, -h * 0.012), h * 0.012,
			Color(0.88, 0.80, 0.62))
		# Mountain ranges.
		_ridge(h * 0.62, h * 0.16, Color(0.16, 0.18, 0.34), 3)
		_ridge(h * 0.72, h * 0.12, Color(0.11, 0.13, 0.26), 7)
		# Castle silhouette on the left hill.
		_castle(Vector2(w * 0.16, h * 0.80), h * 0.34)
		_castle(Vector2(w * 0.88, h * 0.82), h * 0.20)

	func _ridge(base_y: float, amp: float, color: Color,
			seed_value: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var points := PackedVector2Array()
		var steps := 14
		for i in steps + 1:
			var x := size.x * float(i) / float(steps)
			var y := base_y - rng.randf() * amp
			points.append(Vector2(x, y))
		points.append(Vector2(size.x, size.y))
		points.append(Vector2(0, size.y))
		draw_colored_polygon(points, color)

	func _castle(base: Vector2, height: float) -> void:
		var stone := Color(0.07, 0.08, 0.16)
		var roof := Color(0.35, 0.10, 0.14)
		var lit := Color(1.0, 0.78, 0.38)
		var unit := height / 10.0
		# Keep + two towers.
		draw_rect(Rect2(base.x - unit * 1.6, base.y - unit * 7.0,
			unit * 3.2, unit * 7.0), stone)
		draw_rect(Rect2(base.x - unit * 3.0, base.y - unit * 5.4,
			unit * 1.5, unit * 5.4), stone)
		draw_rect(Rect2(base.x + unit * 1.5, base.y - unit * 5.4,
			unit * 1.5, unit * 5.4), stone)
		# Roofs.
		draw_colored_polygon(PackedVector2Array([
			Vector2(base.x - unit * 1.9, base.y - unit * 7.0),
			Vector2(base.x + unit * 1.9, base.y - unit * 7.0),
			Vector2(base.x, base.y - unit * 10.0)]), roof)
		for side in [-2.25, 2.25]:
			draw_colored_polygon(PackedVector2Array([
				Vector2(base.x + unit * (side - 1.0), base.y - unit * 5.4),
				Vector2(base.x + unit * (side + 1.0), base.y - unit * 5.4),
				Vector2(base.x + unit * side, base.y - unit * 7.6)]), roof)
		# Lit windows.
		for offset in [Vector2(-0.7, -5.6), Vector2(0.5, -4.4),
				Vector2(-2.4, -3.6), Vector2(2.1, -3.6),
				Vector2(-0.15, -2.4)]:
			draw_rect(Rect2(base + offset * unit,
				Vector2(unit * 0.34, unit * 0.5)), lit)


func _build_menu() -> void:
	_dim()
	_menu_panel = PanelContainer.new()
	_menu_panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	_menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	_menu_panel.position = Vector2(-330, -320)
	_menu_panel.size = Vector2(660, 640)
	add_child(_menu_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	_menu_panel.add_child(vbox)
	var title := MenuStyle.make_title_label("KNIGHTBOUND", 76)
	vbox.add_child(title)
	var subtitle := MenuStyle.make_label("—  Chill Kingdom  —", 30,
		MenuStyle.PARCHMENT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)
	var tagline := MenuStyle.make_label(
		"Rescue the princess… or just chill.\nFPP / TPP / VR · Mission & Chill Mode",
		21, Color(1, 1, 1, 0.75))
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(tagline)
	var new_button := MenuStyle.make_button("⚔  New Game", 30, 72)
	new_button.pressed.connect(_show_name_entry)
	vbox.add_child(new_button)
	_continue_button = MenuStyle.make_button("Continue", 30, 72)
	_continue_button.pressed.connect(func() -> void:
		AudioManager.play_sfx("name_confirm", -6.0)
		continue_requested.emit())
	vbox.add_child(_continue_button)
	var settings_button := MenuStyle.make_button("Settings", 28, 66)
	settings_button.pressed.connect(func() -> void: _settings_menu.open())
	vbox.add_child(settings_button)
	var version := MenuStyle.make_label("v%s · Godot 4" % ProjectSettings.get_setting("application/config/version", "0.3.6"), 18,
		Color(1, 1, 1, 0.5))
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(version)


func _build_name_entry() -> void:
	_name_panel = PanelContainer.new()
	_name_panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	_name_panel.set_anchors_preset(Control.PRESET_CENTER)
	_name_panel.position = Vector2(-400, -320)
	_name_panel.size = Vector2(800, 640)
	_name_panel.visible = false
	add_child(_name_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	_name_panel.add_child(vbox)
	var title := MenuStyle.make_title_label("Name Your Knight", 48)
	vbox.add_child(title)
	var hint := MenuStyle.make_label(
		"The kingdom will know you by this name, brave one.", 22,
		Color(1, 1, 1, 0.8))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Type your knight's name…"
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(0, 72)
	_name_edit.add_theme_font_size_override("font_size", 34)
	_name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_edit.text_changed.connect(func(_text: String) -> void:
		_refresh_begin_button())
	_name_edit.text_submitted.connect(func(_text: String) -> void:
		_begin_journey())
	vbox.add_child(_name_edit)
	var chips_label := MenuStyle.make_label("Suggestions:", 20,
		Color(1, 1, 1, 0.7))
	vbox.add_child(chips_label)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 10)
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(chips)
	for suggestion in NAME_SUGGESTIONS:
		var chip := MenuStyle.make_button(suggestion, 22, 54)
		chip.custom_minimum_size = Vector2(112, 54)
		chip.pressed.connect(func() -> void:
			_name_edit.text = suggestion
			_refresh_begin_button())
		chips.add_child(chip)
	var random_button := MenuStyle.make_button("🎲  Random Name", 24, 58)
	random_button.pressed.connect(func() -> void:
		_name_edit.text = RANDOM_NAMES[_rng.randi_range(
			0, RANDOM_NAMES.size() - 1)]
		_refresh_begin_button())
	vbox.add_child(random_button)
	_begin_button = MenuStyle.make_button("Choose Your Class  ▸", 30, 72)
	_begin_button.pressed.connect(_begin_journey)
	vbox.add_child(_begin_button)
	var back_button := MenuStyle.make_button("Back", 24, 56)
	back_button.pressed.connect(func() -> void:
		_name_panel.visible = false
		_menu_panel.visible = true)
	vbox.add_child(back_button)


func _show_name_entry() -> void:
	_menu_panel.visible = false
	_name_panel.visible = true
	if _name_edit.text.strip_edges() == "":
		_name_edit.text = RANDOM_NAMES[_rng.randi_range(
			0, RANDOM_NAMES.size() - 1)]
	_refresh_begin_button()
	# Opens the touch keyboard on Android.
	_name_edit.grab_focus()


func _refresh_begin_button() -> void:
	_begin_button.disabled = _name_edit.text.strip_edges() == ""


func _begin_journey() -> void:
	var knight_name := _name_edit.text.strip_edges()
	if knight_name == "":
		return
	AudioManager.play_sfx("name_confirm", -5.0)
	# Name first, then class select; confirming there starts the game.
	_name_panel.visible = false
	_set_preview_active(true)
	_character_select.open(knight_name)


func _on_class_confirmed(class_id: String) -> void:
	selected_class = class_id
	_set_preview_active(false)
	_character_select.close()
	new_game_requested.emit(_name_edit.text.strip_edges())


## For tests / capture: the character-select screen node.
func character_select() -> CharacterSelect:
	return _character_select


## For tests / capture: drive the name entry without a keyboard.
func set_name_text(text: String) -> void:
	_name_edit.text = text
	_refresh_begin_button()


func begin_button_enabled() -> bool:
	return not _begin_button.disabled


## The class-select 3D preview uses an always-updating SubViewport;
## only let it render while that screen is actually open, otherwise
## it costs draw calls behind every title menu.
func _set_preview_active(active: bool) -> void:
	if _character_select == null:
		return
	var stack: Array = [_character_select]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is SubViewport:
			(node as SubViewport).render_target_update_mode = \
				SubViewport.UPDATE_ALWAYS if active \
				else SubViewport.UPDATE_DISABLED
		for child in node.get_children():
			stack.append(child)
