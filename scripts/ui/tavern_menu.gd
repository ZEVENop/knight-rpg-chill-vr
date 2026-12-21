extends CanvasLayer
## TavernMenu — order drinks/food from the barkeep, rent the
## upstairs room. Touch-friendly rows like ShopMenu; buying closes
## the menu so the mug-raise animation plays in the world.
## Prices/effects live in RestController.CATALOG.

const RestControllerScript := preload(
	"res://scripts/world/rest_controller.gd")

var _rows: VBoxContainer
var _title_label: Label
var _gold_label: Label
var _message_label: Label
var _barkeep: String = "Barkeep"


func _ready() -> void:
	layer = 36
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("tavern_menu")
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.01, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-440, -350)
	panel.size = Vector2(880, 700)
	add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	_title_label = MenuStyle.make_title_label("🍺 Tavern", 40)
	vbox.add_child(_title_label)
	_gold_label = MenuStyle.make_label("", 26, MenuStyle.GOLD)
	_gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_gold_label)
	_message_label = MenuStyle.make_label("", 22,
		Color(1, 0.8, 0.65))
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_message_label)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)
	var close_button := MenuStyle.make_button("Close", 26, 60)
	close_button.pressed.connect(close)
	vbox.add_child(close_button)
	QuestManager.gold_changed.connect(func(_gold: int) -> void:
		if visible:
			_refresh())


func open(barkeep: String) -> void:
	_barkeep = barkeep
	visible = true
	get_tree().paused = true
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.play_sfx("board_open", -7.0)
	_message_label.text = "“What'll it be, %s?”" % GameState.player_name
	_refresh()


func close() -> void:
	visible = false
	get_tree().paused = false
	if not TouchControls.is_touch_platform() \
			and GameState.session_started:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return visible


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("interact")
			or event.is_action_pressed("pause")):
		close()
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	_title_label.text = "🍺 Emberford Tavern — " + _barkeep
	_gold_label.text = "Gold: %d" % QuestManager.gold
	for child in _rows.get_children():
		child.queue_free()
	_add_header("Drinks & Food")
	for item_id in RestControllerScript.CATALOG:
		var item: Dictionary = RestControllerScript.CATALOG[item_id]
		_add_row("%s %s" % [item["icon"], item["name"]],
			String(item["desc"]),
			"Buy · %d gold" % int(item["price"]),
			func() -> void: _buy(item_id))
	_add_header("Upstairs Room")
	var rest := get_tree().get_first_node_in_group("rest_controller")
	var paid: bool = rest != null and bool(rest.get("inn_room_paid"))
	_add_row("🛏 Rent a room for the night",
		"Sleep upstairs until morning, fully healed."
		+ (" Already paid tonight." if paid else ""),
		"Paid ✓" if paid else "Rent · %d gold"
			% RestControllerScript.INN_RENT,
		func() -> void: _rent())


func _add_header(text: String) -> void:
	_rows.add_child(MenuStyle.make_label(text, 26, MenuStyle.GOLD))


func _add_row(title: String, desc: String, button_text: String,
		action: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_rows.add_child(row)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(texts)
	texts.add_child(MenuStyle.make_label(title, 24))
	texts.add_child(MenuStyle.make_label(desc, 19,
		Color(1, 1, 1, 0.7)))
	var button := MenuStyle.make_button(button_text, 22, 56)
	button.custom_minimum_size = Vector2(200, 56)
	button.pressed.connect(action)
	row.add_child(button)


func _buy(item_id: String) -> void:
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest == null:
		return
	var error: String = rest.buy_item(item_id)
	if error != "":
		_message_label.text = error
		_refresh()
		return
	close() # watch the mug raise in the world


func _rent() -> void:
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest == null:
		return
	var error: String = rest.rent_room()
	_message_label.text = error if error != "" \
		else "“Room's yours tonight. Stairs by the south wall.”"
	_refresh()
