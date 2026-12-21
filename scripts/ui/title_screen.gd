class_name TitleScreen
extends CanvasLayer
## TitleScreen — game title, New Game / Continue / Settings, and
## knight name entry (type your own, pick a suggestion, or random).
##
## The world renders behind the title (the hub at morning), the
## user's intro theme plays from AudioManager's replaceable slot,
## and gameplay controls stay locked until the journey begins.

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


func show_title() -> void:
	visible = true
	_menu_panel.visible = true
	_name_panel.visible = false
	_continue_button.disabled = not SaveSystem.has_save()
	_continue_button.text = "Continue" if SaveSystem.has_save() \
		else "Continue (no save yet)"


func hide_title() -> void:
	visible = false


func _dim() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.08, 0.42)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)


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
	var version := MenuStyle.make_label("v0.3.0 · Godot 4", 18,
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
	_begin_button = MenuStyle.make_button("Begin the Journey  ▸", 30, 72)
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
	new_game_requested.emit(knight_name)


## For tests / capture: drive the name entry without a keyboard.
func set_name_text(text: String) -> void:
	_name_edit.text = text
	_refresh_begin_button()


func begin_button_enabled() -> bool:
	return not _begin_button.disabled
