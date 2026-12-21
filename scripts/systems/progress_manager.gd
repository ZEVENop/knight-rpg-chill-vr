extends Node
## ProgressManager — open-world progression: inventory, equipment
## tiers, potions, loot, powers, level/XP, discovered locations and
## story stage. Gold itself lives in QuestManager (single wallet);
## this manager spends/earns through it so HUD/shop/save agree.

signal inventory_changed
signal equipment_changed
signal powers_changed
signal level_changed(level: int, xp: int, xp_next: int)
signal location_discovered(location_id: String, display_name: String)
signal toast_requested(text: String)

const WEAPONS: Array = [
	{"id": "wooden_sword", "name": "Wooden Sword", "damage": 14.0,
		"price": 0, "icon": "🪵", "desc": "A practice blade. Better than fists."},
	{"id": "iron_sword", "name": "Iron Sword", "damage": 25.0,
		"price": 60, "icon": "🗡️", "desc": "Honest iron, freshly sharpened."},
	{"id": "steel_sword", "name": "Steel Sword", "damage": 38.0,
		"price": 160, "icon": "⚔️", "desc": "Capital steel with a keen edge."},
	{"id": "knights_blade", "name": "Knight's Blade", "damage": 55.0,
		"price": 380, "icon": "🛡️", "desc": "Blessed at the palace shrine."},
	{"id": "flame_sword", "name": "Flame Sword", "damage": 78.0,
		"price": 800, "icon": "🔥", "desc": "The edge smoulders with old magic."},
	{"id": "legendary_sword", "name": "Legendary Sword", "damage": 110.0,
		"price": 99999, "icon": "👑", "desc": "Taken from the Demon King himself."},
]
const ARMORS: Array = [
	{"id": "cloth", "name": "Traveller's Cloth", "defense": 0.0,
		"price": 0, "icon": "👕", "desc": "Light and breezy. Not protective."},
	{"id": "leather", "name": "Leather Armor", "defense": 0.12,
		"price": 70, "icon": "🥋", "desc": "Boiled leather, goblin-proof-ish."},
	{"id": "chain", "name": "Chainmail", "defense": 0.25,
		"price": 200, "icon": "⛓️", "desc": "Rings of steel over padding."},
	{"id": "plate", "name": "Knight Plate", "defense": 0.40,
		"price": 500, "icon": "🛡️", "desc": "Full plate, polished bright."},
]
const ITEMS: Dictionary = {
	"health_potion": {"name": "Health Potion", "icon": "🧪", "price": 25,
		"sell": 10, "desc": "Restores 55 HP."},
	"stamina_potion": {"name": "Stamina Potion", "icon": "⚡", "price": 20,
		"sell": 8, "desc": "Restores all stamina."},
	"tonic": {"name": "Warrior Tonic", "icon": "🍶", "price": 45,
		"sell": 18, "desc": "+40% damage for 45 seconds."},
	"goblin_ear": {"name": "Goblin Ear", "icon": "👂", "price": 0,
		"sell": 12, "desc": "Proof of a goblin defeated. Sell it."},
	"star_crystal": {"name": "Star Crystal", "icon": "💎", "price": 0,
		"sell": 60, "desc": "A humming crystal. Merchants love these."},
	"bread": {"name": "Fresh Bread", "icon": "🍞", "price": 8,
		"sell": 3, "desc": "Restores 18 HP. Still warm."},
	"goblin_tooth": {"name": "Goblin Tooth", "icon": "🦷", "price": 0,
		"sell": 9, "desc": "Jagged and yellow. Sellable loot."},
	"glowing_mushroom": {"name": "Glowing Mushroom", "icon": "🍄", "price": 0,
		"sell": 28, "desc": "Hums with violet light. Alchemists pay well."},
	"mana_potion": {"name": "Mana Potion", "icon": "🔮", "price": 30,
		"sell": 12, "desc": "Resets all power cooldowns."},
	"power_potion": {"name": "Power Potion", "icon": "💪", "price": 55,
		"sell": 22, "desc": "+70% damage for 30 seconds."},
	"scroll_heal": {"name": "Scroll: Healing Glow", "icon": "📜", "price": 70,
		"sell": 28, "desc": "Cast Healing Glow: restore 70 HP."},
	"scroll_fire": {"name": "Scroll: Fire Blade", "icon": "📜", "price": 90,
		"sell": 36, "desc": "Cast Fire Blade without the cooldown."},
	"dungeon_key": {"name": "Dungeon Key", "icon": "🗝️", "price": 0,
		"sell": 0, "desc": "Opens Princess Elia's cell."},
	"gold_bar": {"name": "Gold Bar", "icon": "🟨", "price": 0,
		"sell": 50, "desc": "Heavy demon gold. Sell for 50 gold."},
	"demon_crown": {"name": "Demon Crown", "icon": "👑", "price": 0,
		"sell": 250, "desc": "Trophy of the fallen Demon King."},
}
const POWERS: Dictionary = {
	"power_slash": {"name": "Power Slash", "icon": "💥", "cooldown": 6.0,
		"desc": "A charged overhead slash dealing triple damage.",
		"unlock": "Reach level 2"},
	"whirlwind": {"name": "Whirlwind", "icon": "🌀", "cooldown": 10.0,
		"desc": "Spin and strike every enemy around you.",
		"unlock": "Reach Willowmere hamlet"},
	"dash": {"name": "Knight Dash", "icon": "💨", "cooldown": 4.0,
		"desc": "A swift dash in your facing direction.",
		"unlock": "Reach level 3"},
	"heal_light": {"name": "Heal Light", "icon": "✨", "cooldown": 18.0,
		"desc": "Warm light restores 40 HP.",
		"unlock": "Pray at the roadside shrine"},
	"fire_blade": {"name": "Fire Blade", "icon": "🔥", "cooldown": 24.0,
		"desc": "Your blade burns for +60% damage, 12 seconds.",
		"unlock": "Reach the capital gates"},
	"shield_bash": {"name": "Shield Bash", "icon": "🛡️", "cooldown": 8.0,
		"desc": "Bash and stun enemies in front of you.",
		"unlock": "Reach level 4"},
}
## Fast-travel / discovery locations: id -> name + arrival point.
const LOCATIONS: Dictionary = {
	"emberford": {"name": "Emberford Village", "pos": Vector3(0, 1.2, 158),
		"radius": 26.0},
	"willowmere": {"name": "Willowmere Hamlet", "pos": Vector3(-24, 1.2, 82),
		"radius": 24.0},
	"shrine": {"name": "Roadside Shrine", "pos": Vector3(14, 1.2, 104),
		"radius": 13.0},
	"capital": {"name": "Capital of the Chill Kingdom",
		"pos": Vector3(0, 1.2, 16), "radius": 26.0},
	"throne_hall": {"name": "Throne Hall", "pos": Vector3(-24, 1.2, 0),
		"radius": 17.0},
	"meadow_camp": {"name": "Meadow Campfire", "pos": Vector3(4, 1.2, -20),
		"radius": 14.0},
	"fortress_gate": {"name": "Dark Fortress Gate",
		"pos": Vector3(0, 1.2, -80), "radius": 16.0},
	"mushroom_outpost": {"name": "Mushroom Forest Outpost",
		"pos": Vector3(48, 1.2, 88), "radius": 20.0},
	"stonepeak": {"name": "Stonepeak Mountain Town",
		"pos": Vector3(-58, 1.2, 18), "radius": 24.0},
	"dungeon": {"name": "Torchlit Stone Dungeon",
		"pos": Vector3(30, 1.2, -92), "radius": 18.0},
}
## Settlement safe zones: monsters never spawn/chase inside.
const SAFE_ZONES: Array = [
	{"id": "emberford", "name": "Emberford Village — Safe Zone",
		"center": Vector3(0, 0, 150), "radius": 24.0},
	{"id": "willowmere", "name": "Willowmere Hamlet — Safe Zone",
		"center": Vector3(-27, 0, 82), "radius": 19.0},
	{"id": "mushroom_outpost", "name": "Mushroom Outpost — Safe Zone",
		"center": Vector3(48, 0, 88), "radius": 15.0},
	{"id": "stonepeak", "name": "Stonepeak Town — Safe Zone",
		"center": Vector3(-58, 0, 18), "radius": 21.0},
	{"id": "capital", "name": "Capital — Safe Zone",
		"center": Vector3(-8, 0, 4), "radius": 30.0},
]

var weapon_tier: int = 0
var armor_tier: int = 0
var inventory: Dictionary = {
	"health_potion": 2, "stamina_potion": 1, "tonic": 0,
	"goblin_ear": 0, "star_crystal": 0, "bread": 1,
}
var unlocked_powers: Dictionary = {}
var level: int = 1
var xp: int = 0
var discovered: Dictionary = {"emberford": true}
var story_stage: int = 0
var copper_wallet: int = 0
var shield_tier: int = 0
var _discovery_timer: float = 0.0


func _ready() -> void:
	QuestManager.quest_completed.connect(func(_id: String) -> void:
		add_xp(25))
	set_process(true)


func _process(delta: float) -> void:
	_discovery_timer -= delta
	if _discovery_timer > 0.0 or GameState.controls_locked:
		return
	_discovery_timer = 0.6
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	check_discovery(player.global_position)


# ------------------------------------------------------------------
# Equipment / items
# ------------------------------------------------------------------

func weapon() -> Dictionary:
	return WEAPONS[clampi(weapon_tier, 0, WEAPONS.size() - 1)]


func armor() -> Dictionary:
	return ARMORS[clampi(armor_tier, 0, ARMORS.size() - 1)]


func weapon_damage() -> float:
	return float(weapon()["damage"]) + float(level - 1) * 1.5


func armor_defense() -> float:
	return clampf(float(armor()["defense"]) + shield_tier * 0.06, 0.0, 0.65)


static func safe_zone_at(world_pos: Vector3) -> Dictionary:
	for zone in SAFE_ZONES:
		var center: Vector3 = zone["center"]
		if Vector2(world_pos.x - center.x, world_pos.z - center.z).length() \
				<= float(zone["radius"]):
			return zone
	return {}


static func is_safe_position(world_pos: Vector3) -> bool:
	return not safe_zone_at(world_pos).is_empty()


func item_count(item_id: String) -> int:
	return int(inventory.get(item_id, 0))


func add_item(item_id: String, amount: int = 1) -> void:
	inventory[item_id] = maxi(0, item_count(item_id) + amount)
	inventory_changed.emit()


## Buy the next weapon/armor tier or a consumable. Returns "" on
## success or a player-facing failure reason.
func buy(kind: String, index_or_item: Variant) -> String:
	if kind == "weapon":
		var tier := int(index_or_item)
		if tier <= weapon_tier:
			return "Already owned"
		if tier != weapon_tier + 1:
			return "Buy the previous tier first"
		var price := int(WEAPONS[tier]["price"])
		if not QuestManager.spend_gold(price):
			return "Not enough gold"
		weapon_tier = tier
		equipment_changed.emit()
		AudioManager.play_sfx("buy", -5.0)
		return ""
	if kind == "armor":
		var tier := int(index_or_item)
		if tier <= armor_tier:
			return "Already owned"
		if tier != armor_tier + 1:
			return "Buy the previous tier first"
		var price := int(ARMORS[tier]["price"])
		if not QuestManager.spend_gold(price):
			return "Not enough gold"
		armor_tier = tier
		equipment_changed.emit()
		AudioManager.play_sfx("buy", -5.0)
		return ""
	var item_id := String(index_or_item)
	if not ITEMS.has(item_id):
		return "Unknown item"
	var item_price := int(ITEMS[item_id]["price"])
	if item_price <= 0:
		return "Not for sale"
	if not QuestManager.spend_gold(item_price):
		return "Not enough gold"
	add_item(item_id, 1)
	AudioManager.play_sfx("buy", -6.0)
	return ""


func sell(item_id: String) -> String:
	if item_count(item_id) <= 0:
		return "None to sell"
	var value := int(ITEMS.get(item_id, {}).get("sell", 0))
	if value <= 0:
		return "No buyer for that"
	add_item(item_id, -1)
	QuestManager.add_gold(value)
	AudioManager.play_sfx("coin", -5.0)
	return ""


# ------------------------------------------------------------------
# Powers / level
# ------------------------------------------------------------------

func is_power_unlocked(power_id: String) -> bool:
	return bool(unlocked_powers.get(power_id, false))


func unlock_power(power_id: String, silent: bool = false) -> bool:
	if not POWERS.has(power_id) or is_power_unlocked(power_id):
		return false
	unlocked_powers[power_id] = true
	powers_changed.emit()
	if not silent:
		AudioManager.play_sfx("level_up", -5.0)
		toast_requested.emit("Power unlocked: %s %s" % [
			POWERS[power_id]["icon"], POWERS[power_id]["name"]])
	return true


func xp_for_next_level() -> int:
	return 60 + (level - 1) * 45


func add_xp(amount: int) -> void:
	xp += amount
	while xp >= xp_for_next_level():
		xp -= xp_for_next_level()
		level += 1
		AudioManager.play_sfx("level_up", -6.0)
		toast_requested.emit("Level %d! HP, stamina and damage up." % level)
		if level >= 2:
			unlock_power("power_slash", true)
		if level >= 3:
			unlock_power("dash", true)
		if level >= 4:
			unlock_power("shield_bash", true)
		powers_changed.emit()
	level_changed.emit(level, xp, xp_for_next_level())


# ------------------------------------------------------------------
# Discovery / fast travel
# ------------------------------------------------------------------

func check_discovery(world_pos: Vector3) -> String:
	for location_id in LOCATIONS:
		if discovered.get(location_id, false):
			continue
		var data: Dictionary = LOCATIONS[location_id]
		var center: Vector3 = data["pos"]
		if Vector2(world_pos.x - center.x, world_pos.z - center.z).length() \
				<= float(data["radius"]):
			discover(location_id)
			return location_id
	return ""


func discover(location_id: String) -> bool:
	if not LOCATIONS.has(location_id) or discovered.get(location_id, false):
		return false
	discovered[location_id] = true
	var display_name := String(LOCATIONS[location_id]["name"])
	AudioManager.play_sfx("discover", -6.0)
	toast_requested.emit("Discovered: " + display_name)
	location_discovered.emit(location_id, display_name)
	match location_id:
		"willowmere":
			unlock_power("whirlwind")
			story_stage = maxi(story_stage, 2)
		"shrine":
			unlock_power("heal_light")
		"capital":
			unlock_power("fire_blade")
			story_stage = maxi(story_stage, 3)
		"throne_hall":
			story_stage = maxi(story_stage, 4)
		"mushroom_outpost":
			story_stage = maxi(story_stage, 2)
	return true


func discovered_location_ids() -> Array:
	var ids: Array = []
	for location_id in LOCATIONS:
		if discovered.get(location_id, false):
			ids.append(location_id)
	return ids


## Teleport the player (and horse, if mounted/nearby) to a
## discovered location. Returns false when not discovered.
func fast_travel(location_id: String) -> bool:
	if not discovered.get(location_id, false):
		return false
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return false
	var target: Vector3 = LOCATIONS[location_id]["pos"]
	player.global_position = target
	player.velocity = Vector3.ZERO
	var horse := get_tree().get_first_node_in_group("horse")
	if horse != null and player.get("mounted_horse") == horse:
		horse.global_position = target + Vector3(1.6, 0, 0)
		horse.velocity = Vector3.ZERO
	AudioManager.play_sfx("intro_whoosh", -7.0)
	toast_requested.emit(String(LOCATIONS[location_id]["name"]))
	return true


## Physical loot pickup: coins convert 100 copper = 1 gold
## (10 copper = 1 silver, 10 silver = 1 gold); items go to bag;
## gear drops equip/upgrade visibly.
func collect_loot(kind: String, amount: int, item_id: String,
		label: String) -> void:
	match kind:
		"copper", "silver", "gold_coin":
			var copper_value := amount * (1 if kind == "copper"
				else 10 if kind == "silver" else 100)
			copper_wallet += copper_value
			var converted := copper_wallet / 100
			if converted > 0:
				copper_wallet -= converted * 100
				QuestManager.add_gold(converted)
			AudioManager.play_sfx("coin_pickup", -6.0)
			toast_requested.emit("+%d %s%s" % [amount, label,
				"  (+%d Gold)" % converted if converted > 0 else ""])
		"weapon":
			weapon_tier = maxi(weapon_tier, amount)
			equipment_changed.emit()
			AudioManager.play_sfx("level_up", -6.0)
			toast_requested.emit("Equipped: " + String(weapon()["name"]))
		"shield":
			shield_tier = maxi(shield_tier, amount)
			equipment_changed.emit()
			AudioManager.play_sfx("level_up", -6.0)
			toast_requested.emit("Shield upgraded! Defense up.")
		_:
			if item_id != "":
				add_item(item_id, amount)
			AudioManager.play_sfx("loot_pickup", -6.0)
			toast_requested.emit("+%d %s" % [amount, label])


# ------------------------------------------------------------------
# Save/load (old saves migrate through defaults)
# ------------------------------------------------------------------

func export_state() -> Dictionary:
	return {
		"weapon_tier": weapon_tier,
		"armor_tier": armor_tier,
		"inventory": inventory.duplicate(),
		"unlocked_powers": unlocked_powers.duplicate(),
		"level": level,
		"xp": xp,
		"discovered": discovered.duplicate(),
		"story_stage": story_stage,
		"copper_wallet": copper_wallet,
		"shield_tier": shield_tier,
	}


func import_state(data: Dictionary) -> void:
	weapon_tier = clampi(int(data.get("weapon_tier", 0)), 0, WEAPONS.size() - 1)
	armor_tier = clampi(int(data.get("armor_tier", 0)), 0, ARMORS.size() - 1)
	var saved_inventory: Dictionary = data.get("inventory", {})
	for item_id in ITEMS:
		inventory[item_id] = maxi(0, int(saved_inventory.get(
			item_id, inventory.get(item_id, 0))))
	unlocked_powers = {}
	var saved_powers: Dictionary = data.get("unlocked_powers", {})
	for power_id in POWERS:
		if bool(saved_powers.get(power_id, false)):
			unlocked_powers[power_id] = true
	level = maxi(1, int(data.get("level", 1)))
	xp = maxi(0, int(data.get("xp", 0)))
	discovered = {"emberford": true}
	var saved_discovered: Dictionary = data.get("discovered", {})
	for location_id in LOCATIONS:
		if bool(saved_discovered.get(location_id, false)):
			discovered[location_id] = true
	story_stage = int(data.get("story_stage", 0))
	copper_wallet = maxi(0, int(data.get("copper_wallet", 0)))
	shield_tier = clampi(int(data.get("shield_tier", 0)), 0, 3)
	inventory_changed.emit()
	equipment_changed.emit()
	powers_changed.emit()
	level_changed.emit(level, xp, xp_for_next_level())
