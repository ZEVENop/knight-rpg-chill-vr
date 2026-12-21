class_name MapIcons
extends RefCounted
## MapIcons — shared live icon source for the world map and the
## rotating minimap (v0.4.0).
##
## collect(tree) returns Array[Dictionary]:
##   {id, kind, label, pos: Vector3, discovered: bool,
##    travel: String}  travel = "" | "home" | "waystone:<id>" |
##    "location:<id>"
##
## Kinds: home (golden), village, guild, dungeon, dragon,
## fortress, waystone, merchant (moving), quest.
##
## Parallel systems are queried by group and only appear when
## their nodes exist: "guild_hq", "dragon_cavern",
## "merchant_caravans", "waystones", "player_home". Guild and
## Dragon also have fixed-coordinate fallbacks (matching the
## living-world builder's published positions) so the map is
## complete even before those nodes spawn:
##   Guild HQ fallback      (30, 0, 40)   east of the capital
##   Dragon Cavern fallback (262, 0, -40) far east (edge-pinned
##                                         on the parchment map)
## Waystones come from DiscoveryManager.WAYSTONES (discovered
## state included) merged with any "waystones" group nodes.
## Merchant caravans are read live every collect() so their
## icons move with the carts.

static var _waystones_cache: Dictionary = {}
const GUILD_FALLBACK := Vector3(30, 0, 40)
const DRAGON_FALLBACK := Vector3(262, 0, -40)
const HOME_FALLBACK := Vector3(17.5, 0, 161)
const VILLAGE_IDS: Array = ["emberford", "willowmere",
	"mushroom_outpost", "stonepeak", "capital"]


static func collect(tree: SceneTree) -> Array:
	var icons: Array = []
	# --- HOME (golden, always discovered, fast-travel target).
	var home_pos := HOME_FALLBACK
	var home := tree.get_first_node_in_group("player_home") as Node3D
	if home != null:
		home_pos = home.global_position
		if home.has_method("home_position"):
			home_pos = home.call("home_position")
	icons.append({"id": "home", "kind": "home", "label": "HOME",
		"pos": home_pos, "discovered": true, "travel": "home"})
	# --- 5 villages + dungeon + fortress from ProgressManager
	# (dynamic autoload access: this class may compile before
	# autoloads register in --script probe contexts).
	var pm := tree.root.get_node_or_null("ProgressManager")
	var locations: Dictionary = pm.get_script().get_script_constant_map().get(
		"LOCATIONS", {}) if pm != null else {}
	var discovered_map: Dictionary = pm.get("discovered") if pm != null else {}
	for location_id in locations:
		var id := String(location_id)
		var kind := ""
		if id in VILLAGE_IDS:
			kind = "village"
		elif id == "dungeon":
			kind = "dungeon"
		elif id == "fortress_gate":
			kind = "fortress"
		else:
			continue
		icons.append({"id": id, "kind": kind,
			"label": String(locations[id]["name"]),
			"pos": locations[id]["pos"],
			"discovered": bool(discovered_map.get(id, false)),
			"travel": "location:" + id})
	# --- Guild HQ (group node, else fixed fallback).
	var guild := tree.get_first_node_in_group("guild_hq") as Node3D
	icons.append({"id": "guild", "kind": "guild",
		"label": "Adventurers' Guild",
		"pos": guild.global_position if guild != null else GUILD_FALLBACK,
		"discovered": true, "travel": ""})
	# --- Dragon Cavern (group node, else fixed fallback).
	var dragon := tree.get_first_node_in_group("dragon_cavern") as Node3D
	icons.append({"id": "dragon", "kind": "dragon",
		"label": "Dragon Cavern",
		"pos": dragon.global_position if dragon != null
			else DRAGON_FALLBACK,
		"discovered": true, "travel": ""})
	# --- Waystones (DiscoveryManager state + group nodes).
	var dm := tree.get_first_node_in_group("discovery_manager")
	var seen_waystones: Dictionary = {}
	# Lazy-load (not preload) so this class compiles before
	# autoloads register in --script probe contexts.
	if _waystones_cache.is_empty():
		var dm_script: Script = load(
			"res://scripts/systems/discovery_manager.gd")
		if dm_script != null:
			_waystones_cache = dm_script.get_script_constant_map().get(
				"WAYSTONES", {})
	var waystones: Dictionary = _waystones_cache
	for waystone_id in waystones:
		var id := String(waystone_id)
		seen_waystones[id] = true
		var discovered := dm != null and dm.has_method(
			"is_waystone_discovered") and bool(dm.call(
			"is_waystone_discovered", id))
		icons.append({"id": "waystone_" + id, "kind": "waystone",
			"label": String(waystones[id]["name"]),
			"pos": waystones[id]["pos"],
			"discovered": discovered,
			"travel": "waystone:" + id})
	for node in tree.get_nodes_in_group("waystones"):
		if node is Node3D and not seen_waystones.has(String(node.name)):
			icons.append({"id": "waystone_node_" + String(node.name),
				"kind": "waystone", "label": String(node.name),
				"pos": (node as Node3D).global_position,
				"discovered": true, "travel": ""})
	# --- Merchant caravans (live positions, icons move).
	var caravan_index := 0
	for node in tree.get_nodes_in_group("merchant_caravans"):
		if node is Node3D:
			icons.append({"id": "merchant_%d" % caravan_index,
				"kind": "merchant", "label": "Merchant Caravan",
				"pos": (node as Node3D).global_position,
				"discovered": true, "travel": ""})
			caravan_index += 1
	# --- v0.4.2 outer-ring landmarks (1800x1800 world).
	for node in tree.get_nodes_in_group("expansion_landmarks"):
		if node is Node3D:
			var lname := String(node.get_meta("landmark_name", node.name))
			icons.append({"id": "landmark_" + String(node.name),
				"kind": "landmark", "label": lname,
				"pos": (node as Node3D).global_position,
				"discovered": true, "travel": ""})
	# --- Tracked quest.
	var qm := tree.root.get_node_or_null("QuestManager")
	var tracked := String(qm.get("tracked_quest_id")) if qm != null else ""
	if tracked != "" and qm != null and bool(qm.call("is_active", tracked)):
		var marker: Vector3 = qm.call("get_marker_position", tracked)
		if marker != Vector3.ZERO:
			icons.append({"id": "quest", "kind": "quest",
				"label": "Quest", "pos": marker,
				"discovered": true, "travel": ""})
	return icons


## Perform a map fast-travel for an icon. Returns true on travel.
## Only discovered HOME / Waystone / location icons travel.
static func travel(tree: SceneTree, icon: Dictionary) -> bool:
	if not bool(icon.get("discovered", false)):
		return false
	var target := String(icon.get("travel", ""))
	if target == "home":
		var player := tree.get_first_node_in_group("player") as Node3D
		if player == null:
			return false
		var arrival := HOME_FALLBACK + Vector3(-3.15, 1.15, 0)
		var home := tree.get_first_node_in_group("player_home")
		if home != null and home.has_method("home_arrival"):
			arrival = home.call("home_arrival")
		player.global_position = arrival
		player.set("velocity", Vector3.ZERO)
		var audio := tree.root.get_node_or_null("AudioManager")
		if audio != null:
			audio.call("play_sfx", "intro_whoosh", -7.0)
		var hud := tree.get_first_node_in_group("hud")
		if hud != null and hud.has_method("show_toast"):
			hud.show_toast("🏠 Home — Emberford")
		return true
	if target.begins_with("waystone:"):
		var dm := tree.get_first_node_in_group("discovery_manager")
		if dm != null and dm.has_method("travel_to_waystone"):
			return bool(dm.call("travel_to_waystone",
				target.trim_prefix("waystone:")))
		return false
	if target.begins_with("location:"):
		var pm := tree.root.get_node_or_null("ProgressManager")
		return pm != null and bool(pm.call("fast_travel",
			target.trim_prefix("location:")))
	return false


## Glyph + colour per kind, shared by map and minimap drawing.
static func glyph(kind: String) -> String:
	match kind:
		"home": return "⌂"
		"village": return "⌂"
		"guild": return "⚔"
		"dungeon": return "☠"
		"dragon": return "🐉"
		"fortress": return "♜"
		"waystone": return "◆"
		"merchant": return "🛒"
		"quest": return "!"
	return "•"


static func color(kind: String) -> Color:
	match kind:
		"home": return Color(1.0, 0.78, 0.18)
		"village": return Color(0.98, 0.88, 0.62)
		"guild": return Color(0.45, 0.75, 1.0)
		"dungeon": return Color(0.72, 0.5, 0.95)
		"dragon": return Color(1.0, 0.42, 0.25)
		"fortress": return Color(0.85, 0.3, 0.35)
		"waystone": return Color(0.45, 0.95, 0.9)
		"merchant": return Color(0.55, 0.95, 0.5)
		"quest": return Color(0.95, 0.25, 0.2)
	return Color.WHITE
