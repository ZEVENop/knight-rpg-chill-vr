class_name MenuStyle
extends RefCounted
## MenuStyle — shared medieval UI styling for title, settings,
## pause and mission board: dark stone panels, gold trim, big
## touch-friendly buttons.

const GOLD := Color(0.94, 0.76, 0.38)
const PARCHMENT := Color(0.96, 0.9, 0.76)
const PANEL_BG := Color(0.09, 0.08, 0.13, 0.94)
const BUTTON_BG := Color(0.16, 0.13, 0.2, 0.95)
const BUTTON_HOVER := Color(0.28, 0.2, 0.3, 0.98)
const BUTTON_ACTIVE := Color(0.48, 0.32, 0.12, 0.98)


static func panel() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.border_color = GOLD
	style.set_border_width_all(3)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(24)
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 12
	return style


static func button_style(active: bool = false, hover: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = BUTTON_ACTIVE if active else BUTTON_HOVER if hover else BUTTON_BG
	style.border_color = GOLD if active else Color(0.55, 0.45, 0.3)
	style.set_border_width_all(2 if active else 1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(10)
	return style


static func make_button(text: String, font_size: int = 26,
		min_height: float = 62.0) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, min_height)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", PARCHMENT)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_stylebox_override("normal", button_style())
	button.add_theme_stylebox_override("hover", button_style(false, true))
	button.add_theme_stylebox_override("pressed", button_style(true))
	button.add_theme_stylebox_override("focus", button_style(false, true))
	button.pressed.connect(func() -> void: AudioManager.play_sfx("ui_click", -8.0))
	return button


static func set_button_active(button: Button, active: bool) -> void:
	button.add_theme_stylebox_override("normal", button_style(active))
	button.add_theme_color_override("font_color",
		Color.WHITE if active else PARCHMENT)


static func make_label(text: String, font_size: int = 24,
		color: Color = PARCHMENT) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	return label


static func make_title_label(text: String, font_size: int = 72) -> Label:
	var label := make_label(text, font_size, GOLD)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color(0.16, 0.08, 0.02))
	label.add_theme_constant_override("outline_size", 14)
	return label
