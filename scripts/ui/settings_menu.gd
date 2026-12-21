class_name SettingsMenu
extends CanvasLayer
## SettingsMenu — touch-friendly options, from title and pause.
##
## Graphics quality, FPS limit, camera FPP/TPP, sword grip style,
## look sensitivity, day/night speed, music/SFX volume + mute,
## ambience, FPS counter, replay intro. Everything applies live
## through Settings.set_value() and persists immediately.

signal closed
signal replay_intro_requested

var _panel: PanelContainer
var _option_buttons: Dictionary = {} # key -> {value: Button}
var _sliders: Dictionary = {}
var _toggles: Dictionary = {}


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false


func open() -> void:
	_refresh()
	visible = true
	AudioManager.play_sfx("board_open", -8.0)


func close() -> void:
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.position = Vector2(-450, -330)
	_panel.size = Vector2(900, 660)
	add_child(_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)
	var title := MenuStyle.make_title_label("Settings", 44)
	vbox.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(840, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)

	_add_option_row(rows, "Graphics Quality", "quality",
		[[-1, "Auto"], [0, "Low"], [1, "Medium"], [2, "High"],
		[3, "Ultra"]])
	# Render scale is a cap (60-100%): it can only lower the tier /
	# Auto dynamic resolution, never raise it. See Settings.
	_add_slider_row(rows, "Render Scale (cap)", "render_scale", 0.6, 1.0, 0.05)
	_add_option_row(rows, "Shadows", "shadow_mode",
		[["off", "Off"], ["blob", "Blob"], ["dynamic", "Dynamic"]])
	_add_option_row(rows, "Target FPS", "fps_limit",
		[[30, "30 Battery"], [60, "60 Smooth"], [120, "120"],
		[0, "Unlimited"]])
	_add_option_row(rows, "Camera", "camera_mode",
		[["fpp", "First Person"], ["tpp", "Third Person"]])
	_add_option_row(rows, "Sword Grip", "grip_style",
		[["one_hand", "One-Hand"], ["two_hand", "Two-Hand"],
			["reverse", "Reverse Grip"]])
	_add_slider_row(rows, "Look Sensitivity", "look_sensitivity", 0.4, 2.0, 0.05)
	_add_option_row(rows, "Day / Night Speed", "day_speed",
		[[0.5, "Slow"], [1.0, "Normal"], [2.5, "Fast"]])
	_add_slider_row(rows, "Music Volume", "music_volume", 0.0, 1.0, 0.05)
	_add_toggle_row(rows, "Mute Music", "music_muted")
	_add_slider_row(rows, "Sound Effects Volume", "sfx_volume", 0.0, 1.0, 0.05)
	_add_toggle_row(rows, "Mute Sound Effects", "sfx_muted")
	_add_toggle_row(rows, "Ambience (birds, wind, crickets)", "ambience_enabled")
	_add_toggle_row(rows, "Show FPS Counter", "fps_counter")

	var replay := MenuStyle.make_button("Replay Intro", 24, 56)
	replay.pressed.connect(func() -> void:
		close()
		replay_intro_requested.emit())
	vbox.add_child(replay)
	var close_button := MenuStyle.make_button("Close", 26, 60)
	close_button.pressed.connect(close)
	vbox.add_child(close_button)


func _row_shell(rows: VBoxContainer, label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	rows.add_child(row)
	var label := MenuStyle.make_label(label_text, 24)
	label.custom_minimum_size = Vector2(300, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	return row


func _add_option_row(rows: VBoxContainer, label_text: String, key: String,
		options: Array) -> void:
	var row := _row_shell(rows, label_text)
	_option_buttons[key] = {}
	for option in options:
		var value: Variant = option[0]
		var button := MenuStyle.make_button(String(option[1]), 22, 54)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void:
			Settings.set_value(key, value)
			AudioManager.play_sfx("settings_tick", -10.0)
			if key == "camera_mode":
				var player := get_tree().get_first_node_in_group("player")
				if player != null and player.has_method("set_camera_mode_by_name"):
					player.set_camera_mode_by_name(String(value))
			_refresh())
		row.add_child(button)
		_option_buttons[key][value] = button


func _add_slider_row(rows: VBoxContainer, label_text: String, key: String,
		min_value: float, max_value: float, step: float) -> void:
	var row := _row_shell(rows, label_text)
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.custom_minimum_size = Vector2(380, 54)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(value: float) -> void:
		Settings.set_value(key, value))
	slider.drag_ended.connect(func(_changed: bool) -> void:
		AudioManager.play_sfx("settings_tick", -10.0))
	row.add_child(slider)
	var value_label := MenuStyle.make_label("", 22)
	value_label.custom_minimum_size = Vector2(70, 0)
	row.add_child(value_label)
	_sliders[key] = [slider, value_label]


func _add_toggle_row(rows: VBoxContainer, label_text: String, key: String) -> void:
	var row := _row_shell(rows, label_text)
	var button := MenuStyle.make_button("Off", 22, 54)
	button.custom_minimum_size = Vector2(180, 54)
	button.pressed.connect(func() -> void:
		Settings.set_value(key, not bool(Settings.get_value(key)))
		AudioManager.play_sfx("settings_tick", -10.0)
		_refresh())
	row.add_child(button)
	_toggles[key] = button


func _refresh() -> void:
	for key in _option_buttons:
		var current: Variant = Settings.get_value(key)
		for value in _option_buttons[key]:
			var matches := false
			if typeof(value) == TYPE_FLOAT or typeof(current) == TYPE_FLOAT:
				matches = absf(float(value) - float(current)) < 0.001
			else:
				matches = value == current
			MenuStyle.set_button_active(_option_buttons[key][value], matches)
	for key in _sliders:
		var slider: HSlider = _sliders[key][0]
		var label: Label = _sliders[key][1]
		slider.set_value_no_signal(float(Settings.get_value(key)))
		label.text = "%.2f" % float(Settings.get_value(key)) \
			if key == "look_sensitivity" \
			else "%d%%" % int(round(float(Settings.get_value(key)) * 100.0))
	for key in _toggles:
		var on := bool(Settings.get_value(key))
		var button: Button = _toggles[key]
		button.text = "On" if on else "Off"
		MenuStyle.set_button_active(button, on)
