class_name AdventureMenu
extends CanvasLayer
## AdventureMenu — bag (inventory), powers and fast travel in one
## touch-friendly panel (BAG button / I or N key / pause menu).

var _rows: VBoxContainer
var _header_label: Label


func _ready() -> void:
	layer = 36
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("adventure_menu")
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.06, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-470, -340)
	panel.size = Vector2(940, 680)
	add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	vbox.add_child(MenuStyle.make_title_label("Knight's Bag", 42))
	_header_label = MenuStyle.make_label("", 24, MenuStyle.GOLD)
	_header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_header_label)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 452)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)
	var close_button := MenuStyle.make_button("Close", 26, 60)
	close_button.pressed.connect(close)
	vbox.add_child(close_button)


func open() -> void:
	visible = true
	get_tree().paused = true
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.play_sfx("board_open", -8.0)
	_refresh()


func close() -> void:
	visible = false
	get_tree().paused = false
	if not TouchControls.is_touch_platform() and GameState.session_started:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return visible


func _player() -> Node:
	return get_tree().get_first_node_in_group("player")


func _refresh() -> void:
	_header_label.text = "%s · Level %d (XP %d/%d) · Gold %d · %s · %s" % [
		GameState.player_name, ProgressManager.level, ProgressManager.xp,
		ProgressManager.xp_for_next_level(), QuestManager.gold,
		ProgressManager.weapon()["name"], ProgressManager.armor()["name"]]
	for child in _rows.get_children():
		child.queue_free()
	_add_header("Items (tap Use)")
	for item_id in ProgressManager.ITEMS:
		var count := ProgressManager.item_count(item_id)
		if count <= 0:
			continue
		var item: Dictionary = ProgressManager.ITEMS[item_id]
		var usable: bool = item_id in ["health_potion", "stamina_potion",
			"tonic", "bread", "mana_potion", "power_potion",
			"scroll_heal", "scroll_fire"]
		_add_row("%s %s ×%d" % [item["icon"], item["name"], count],
			String(item["desc"]), "Use" if usable else "Sell at shop",
			usable, func() -> void:
				var player := _player()
				if player != null and player.has_method("use_item"):
					player.use_item(item_id)
				_refresh())
	_add_header("Powers (select one for the POW button)" \
		if TouchControls.is_touch_platform() else
		"Powers (select one for the POW button; keys 1-6)")
	var player := _player()
	var selected := ""
	if player != null:
		selected = String(player.get("selected_power"))
	for power_id in ProgressManager.POWERS:
		var power: Dictionary = ProgressManager.POWERS[power_id]
		var unlocked := ProgressManager.is_power_unlocked(power_id)
		_add_row("%s %s%s" % [power["icon"], power["name"],
				"  ★ selected" if selected == power_id else ""],
			String(power["desc"]) if unlocked
				else "Locked — " + String(power["unlock"]),
			"Select" if unlocked else "Locked", unlocked,
			func() -> void:
				if player != null:
					player.set("selected_power", power_id)
				AudioManager.play_sfx("settings_tick", -8.0)
				_refresh())
	_add_header("Fast travel (discovered places)")
	for location_id in ProgressManager.LOCATIONS:
		var data: Dictionary = ProgressManager.LOCATIONS[location_id]
		var discovered := bool(ProgressManager.discovered.get(location_id, false))
		_add_row("📍 " + String(data["name"]),
			"Travel there instantly." if discovered else "Not discovered yet.",
			"Travel" if discovered else "???", discovered,
			func() -> void:
				close()
				ProgressManager.fast_travel(location_id))


func _add_header(text: String) -> void:
	_rows.add_child(MenuStyle.make_label(text, 26, MenuStyle.GOLD))


func _add_row(title: String, desc: String, button_text: String,
		enabled: bool, action: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_rows.add_child(row)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(texts)
	texts.add_child(MenuStyle.make_label(title, 24))
	texts.add_child(MenuStyle.make_label(desc, 19, Color(1, 1, 1, 0.7)))
	var button := MenuStyle.make_button(button_text, 22, 56)
	button.custom_minimum_size = Vector2(190, 56)
	button.disabled = not enabled
	button.pressed.connect(action)
	row.add_child(button)
