class_name ShopMenu
extends CanvasLayer
## ShopMenu — touch-friendly blacksmith / general store.
##
## Blacksmith sells weapon + armor tiers (next tier only, visible
## model change via ProgressManager.equipment_changed). General
## store sells potions/tonics/bread and buys loot. Insufficient
## gold gives sound + message feedback; nothing is ever forced.

var _panel: PanelContainer
var _rows: VBoxContainer
var _title_label: Label
var _gold_label: Label
var _message_label: Label
var _shop_type: String = "general"
var _shopkeeper: String = ""


func _ready() -> void:
	layer = 36
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("shop_menu")
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.06, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.position = Vector2(-470, -340)
	_panel.size = Vector2(940, 680)
	add_child(_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)
	_title_label = MenuStyle.make_title_label("Shop", 42)
	vbox.add_child(_title_label)
	_gold_label = MenuStyle.make_label("", 26, MenuStyle.GOLD)
	_gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_gold_label)
	_message_label = MenuStyle.make_label("", 22, Color(1, 0.75, 0.6))
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_message_label)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 430)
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
	ProgressManager.inventory_changed.connect(func() -> void:
		if visible:
			_refresh())
	ProgressManager.equipment_changed.connect(func() -> void:
		if visible:
			_refresh())


func open(shop_type: String, shopkeeper: String) -> void:
	_shop_type = shop_type
	_shopkeeper = shopkeeper
	visible = true
	get_tree().paused = true
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.play_sfx("board_open", -7.0)
	_message_label.text = "Welcome, %s the %s!" % [
		GameState.player_name,
		ClassManager.display_name(ProgressManager.character_class)]
	_refresh()


func close() -> void:
	visible = false
	get_tree().paused = false
	if not TouchControls.is_touch_platform() and GameState.session_started:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return visible


func _refresh() -> void:
	_title_label.text = ("⚒ Blacksmith — " if _shop_type == "blacksmith"
		else "✨ Magic Shop — " if _shop_type == "magic"
		else "Potion General Store — ") + _shopkeeper
	_gold_label.text = "Gold: %d   ·   Weapon: %s   ·   Armor: %s" % [
		QuestManager.gold, ProgressManager.weapon()["name"],
		ProgressManager.armor()["name"]]
	for child in _rows.get_children():
		child.queue_free()
	if _shop_type == "blacksmith":
		_add_header("Weapons")
		for tier in ProgressManager.WEAPONS.size():
			var weapon: Dictionary = ProgressManager.WEAPONS[tier]
			_add_row("%s %s — DMG %d" % [weapon["icon"],
					ProgressManager.weapon_name(tier),
					int(weapon["damage"])],
				String(weapon["desc"]),
				_equipment_button_text(tier, ProgressManager.weapon_tier,
					ProgressManager.blacksmith_price(int(weapon["price"]))),
				tier == ProgressManager.weapon_tier + 1,
				func() -> void: _buy("weapon", tier))
		_add_header("Armor")
		for tier in ProgressManager.ARMORS.size():
			var armor: Dictionary = ProgressManager.ARMORS[tier]
			_add_row("%s %s — DEF %d%%" % [armor["icon"], armor["name"],
					int(float(armor["defense"]) * 100.0)],
				String(armor["desc"]),
				_equipment_button_text(tier, ProgressManager.armor_tier,
					ProgressManager.blacksmith_price(int(armor["price"]))),
				tier == ProgressManager.armor_tier + 1,
				func() -> void: _buy("armor", tier))
	else:
		_add_header("Buy")
		var stock := ["mana_potion", "power_potion", "scroll_heal",
			"scroll_fire", "health_potion"] if _shop_type == "magic" \
			else ["health_potion", "stamina_potion", "tonic", "bread",
				"arrows"]
		if ProgressManager.character_class == "elf" \
				and _shop_type == "magic":
			stock.append("arrows")
		for item_id in stock:
			var item: Dictionary = ProgressManager.ITEMS[item_id]
			_add_row("%s %s (have %d)" % [item["icon"], item["name"],
					ProgressManager.item_count(item_id)],
				String(item["desc"]),
				"Buy · %d gold" % int(item["price"]), true,
				func() -> void: _buy("item", item_id))
		if _shop_type == "magic":
			# Power training (v0.3.1): powers are earned by level,
			# quest reward, or bought here — never by walking in.
			_add_header("Power training")
			for power_id in ProgressManager.POWERS:
				var power: Dictionary = ProgressManager.POWERS[power_id]
				var price := int(power.get("price", 0))
				if price <= 0:
					continue
				var learned := ProgressManager.is_power_unlocked(power_id)
				_add_row("%s %s" % [power["icon"], power["name"]],
					String(power["desc"]) if learned else
						"Locked — " + String(power["unlock"]),
					"Learned" if learned else "Learn · %d gold" % price,
					not learned,
					func() -> void: _buy("power", power_id))
	_add_header("Sell loot")
	for item_id in ["goblin_ear", "goblin_tooth", "glowing_mushroom",
			"star_crystal", "gold_bar", "demon_crown", "health_potion",
			"stamina_potion", "mana_potion", "power_potion", "tonic",
			"scroll_heal", "scroll_fire", "bread"]:
		var count := ProgressManager.item_count(item_id)
		if count <= 0:
			continue
		var item: Dictionary = ProgressManager.ITEMS[item_id]
		_add_row("%s %s ×%d" % [item["icon"], item["name"], count],
			String(item["desc"]),
			"Sell · %d gold" % int(item["sell"]), true,
			func() -> void: _sell(item_id))


func _equipment_button_text(tier: int, owned_tier: int, price: int) -> String:
	if tier <= owned_tier:
		return "Owned"
	if tier == owned_tier + 1:
		return "Buy · %d gold" % price
	return "Locked"


func _add_header(text: String) -> void:
	var label := MenuStyle.make_label(text, 26, MenuStyle.GOLD)
	_rows.add_child(label)


func _add_row(title: String, desc: String, button_text: String,
		enabled: bool, action: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_rows.add_child(row)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(texts)
	texts.add_child(MenuStyle.make_label(title, 24))
	var desc_label := MenuStyle.make_label(desc, 19, Color(1, 1, 1, 0.7))
	texts.add_child(desc_label)
	var button := MenuStyle.make_button(button_text, 22, 56)
	button.custom_minimum_size = Vector2(210, 56)
	button.disabled = not enabled
	button.pressed.connect(action)
	row.add_child(button)


func _buy(kind: String, index_or_item: Variant) -> void:
	var error := ProgressManager.buy(kind, index_or_item)
	if error != "":
		_message_label.text = error
		AudioManager.play_sfx("shop_error", -6.0)
	else:
		_message_label.text = "Thank you, %s the %s!" % [
			GameState.player_name,
			ClassManager.display_name(ProgressManager.character_class)]
	_refresh()


func _sell(item_id: String) -> void:
	var error := ProgressManager.sell(item_id)
	if error != "":
		_message_label.text = error
		AudioManager.play_sfx("shop_error", -6.0)
	else:
		_message_label.text = "Sold!"
	_refresh()
