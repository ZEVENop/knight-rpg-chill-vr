class_name PartyUI
extends CanvasLayer
## PartyUI — crew cards (portrait, name, role, HP bar, downed
## state), crew-slot indicator, follow/wait button, and the CREW
## touch button. Built in code like the other external-controller
## UIs (class manager, rest controller); refreshes at 4 Hz, not
## per frame. Hidden until the first companion joins, so Chill
## Mode stays clean; the slot hint appears once Lv3 is near.

var _manager: Node # PartyManager
var _root: VBoxContainer
var _cards_box: VBoxContainer
var _slot_label: Label
var _command_button: Button
var _crew_touch_button: Button
var _refresh_timer: float = 0.0
var _card_count: int = -1


func setup(manager: Node) -> void:
	_manager = manager
	layer = 12
	_build()
	refresh()


func _build() -> void:
	_root = VBoxContainer.new()
	_root.name = "PartyCards"
	_root.position = Vector2(16, 300)
	_root.add_theme_constant_override("separation", 6)
	add_child(_root)

	_slot_label = Label.new()
	_slot_label.add_theme_font_size_override("font_size", 15)
	_slot_label.add_theme_color_override("font_color",
		Color(1, 0.9, 0.65))
	_slot_label.add_theme_color_override("font_shadow_color",
		Color(0, 0, 0, 0.8))
	_slot_label.add_theme_constant_override("shadow_offset_x", 1)
	_slot_label.add_theme_constant_override("shadow_offset_y", 1)
	_root.add_child(_slot_label)

	_cards_box = VBoxContainer.new()
	_cards_box.add_theme_constant_override("separation", 5)
	_root.add_child(_cards_box)

	_command_button = Button.new()
	_command_button.custom_minimum_size = Vector2(176, 32)
	_command_button.add_theme_font_size_override("font_size", 15)
	_command_button.pressed.connect(func() -> void:
		if _manager != null:
			_manager.cycle_command())
	_root.add_child(_command_button)

	# CREW touch button: clean circle continuing the TouchControls
	# top row (MAP BAG QUEST CAM II CHILL at x-542..x-62, r=42,
	# y=64), so CREW centres at x-638 in the same row instead of
	# floating over the right-hand action cluster.
	_crew_touch_button = Button.new()
	_crew_touch_button.name = "CrewButton"
	_crew_touch_button.text = "\u2691" # crew flag icon (v0.4.2)
	_crew_touch_button.custom_minimum_size = Vector2(54, 54)
	_crew_touch_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_crew_touch_button.position = Vector2(-442, 13)
	_crew_touch_button.size = Vector2(54, 54)
	_crew_touch_button.add_theme_font_size_override("font_size", 13)
	_crew_touch_button.add_theme_color_override("font_color",
		Color(1, 1, 1, 0.85))
	for state in ["normal", "hover", "pressed", "focus"]:
		var circle := StyleBoxFlat.new()
		circle.bg_color = Color(0.05, 0.05, 0.08, 0.55) if state != "pressed" \
			else Color(0.85, 0.68, 0.38, 0.85)
		circle.border_color = Color(0.78, 0.62, 0.34, 0.9)
		circle.set_border_width_all(2)
		circle.set_corner_radius_all(27)
		_crew_touch_button.add_theme_stylebox_override(state, circle)
	_crew_touch_button.pressed.connect(func() -> void:
		if _manager != null:
			_manager.cycle_command())
	_crew_touch_button.visible = _wants_touch()
	add_child(_crew_touch_button)


static func _wants_touch() -> bool:
	if "--touch-controls" in OS.get_cmdline_user_args():
		return true
	return OS.get_name() in ["Android", "iOS"] \
		or DisplayServer.is_touchscreen_available()


func _process(delta: float) -> void:
	if _crew_touch_button != null:
		_crew_touch_button.visible = _wants_touch() \
			and GameState.session_started \
			and not GameState.controls_locked \
			and not get_tree().paused
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = 0.25
		refresh()


func card_count() -> int:
	if _cards_box == null:
		return 0
	var count := 0
	for child in _cards_box.get_children():
		if not child.is_queued_for_deletion():
			count += 1
	return count


func refresh() -> void:
	if _manager == null or _root == null:
		return
	var members: Array = _manager.recruited_members()
	var slots: int = _manager.unlocked_slots()
	var next_level: int = _manager.next_unlock_level()
	_root.visible = not members.is_empty() \
		or ProgressManager.level >= 2
	if not _root.visible:
		return
	var slot_text := "Crew %d/%d" % [members.size(), PartyManager.MAX_CREW]
	if next_level > 0:
		slot_text += "  ·  Lv%d: new companion" % next_level
	_slot_label.text = slot_text
	_command_button.visible = not members.is_empty()
	_command_button.text = "Crew: " \
		+ String(_manager.command_mode).to_upper() \
		+ ("" if _wants_touch() else " (Y)")
	if members.size() != _card_count:
		_card_count = members.size()
		for child in _cards_box.get_children():
			child.queue_free()
		for companion in members:
			_cards_box.add_child(_make_card(companion))
	# Update HP bars in place (no rebuild churn).
	var cards: Array = []
	for child in _cards_box.get_children():
		if not child.is_queued_for_deletion():
			cards.append(child)
	for i in mini(cards.size(), members.size()):
		_update_card(cards[i], members[i])


func _make_card(companion: Companion) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "Card_" + companion.companion_id
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.1, 0.72)
	style.border_color = companion.portrait_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(5)
	panel.add_theme_stylebox_override("panel", style)
	panel.custom_minimum_size = Vector2(176, 0)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)

	var portrait := Label.new()
	portrait.name = "Portrait"
	portrait.text = companion.portrait
	portrait.add_theme_font_size_override("font_size", 24)
	portrait.add_theme_color_override("font_color",
		companion.portrait_color.lightened(0.35))
	row.add_child(portrait)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)

	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", Color(1, 0.95, 0.85))
	column.add_child(name_label)

	var hp_bar := ProgressBar.new()
	hp_bar.name = "HpBar"
	hp_bar.min_value = 0.0
	hp_bar.max_value = 1.0
	hp_bar.custom_minimum_size = Vector2(0, 10)
	hp_bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.12, 0.16, 0.9)
	bg.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.35, 0.9, 0.4)
	fill.set_corner_radius_all(4)
	hp_bar.add_theme_stylebox_override("background", bg)
	hp_bar.add_theme_stylebox_override("fill", fill)
	column.add_child(hp_bar)
	_update_card(panel, companion)
	return panel


func _update_card(panel: Node, companion: Companion) -> void:
	var name_label := panel.find_child("NameLabel", true, false) as Label
	if name_label != null:
		var state := "  [DOWN]" if companion.is_downed \
			else ("  [ATK]" if companion.command == "attack"
			else "  [HOLD]" if companion.command == "hold" else "")
		name_label.text = companion.display_name + state
	var hp_bar := panel.find_child("HpBar", true, false) as ProgressBar
	if hp_bar != null:
		var fraction: float = companion.hp / companion.max_hp \
			if companion.max_hp > 0.0 else 0.0
		hp_bar.value = fraction
		var fill := hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
		if fill != null:
			fill.bg_color = Color(0.9, 0.25, 0.2) if fraction < 0.3 \
				else Color(0.95, 0.75, 0.3) if fraction < 0.6 \
				else Color(0.35, 0.9, 0.4)
