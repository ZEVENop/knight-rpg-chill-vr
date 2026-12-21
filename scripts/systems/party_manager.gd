class_name PartyManager
extends Node3D
## PartyManager — NPC crew system: 4 recruitable companions
## gated by player level (Lv2 Knight tank, Lv4 Elf archer,
## Lv6 Mage, Lv8 Dwarf warrior; crew cap 3),
## follow/wait commands, formation + catch-up teleport, campfire
## seating/revive, party UI, and party persistence.
##
## Persistence: own JSON at user://party.json (ids, recruited,
## HP, command), written on recruit/command/downed and whenever
## SaveSystem saves; re-applied on SaveSystem.game_loaded. This
## deliberately avoids editing save_system/progress_manager while
## other systems are in flight — export_state()/import_state()
## below are the exact hooks to fold party data into the main
## save file later (one line each in collect_data/apply_data).
##
## MULTIPLAYER NOTE (honest scope): there is NO online play here.
## get_party_data() returns the party as a plain data structure
## with stable player/companion identity fields (player_id,
## owner_player_id, role, class, level) so a future co-op phase
## can map real players into the same slots. True co-op needs a
## server/backend phase: authoritative movement/combat, session
## hosting/join codes, state replication and anti-grief rules —
## none of that is faked in this build.

signal party_changed
signal companion_recruited(companion: Companion)
signal slot_unlocked(slots: int)

const SAVE_PATH: String = "user://party.json"
const MAX_CREW: int = 3
const SLOT_LEVELS: Array[int] = [2, 4, 6, 8]
const CATCHUP_DISTANCE: float = 28.0

## The four recruitables, gated by level: Knight tank in the
## starter village (Lv2), Elf archer at Riverside/Willowmere
## forest (Lv4), Mage at Mushroom Camp (Lv6, bolts + party
## heal), Dwarf warrior in Stonepeak mountain town (Lv8).
const ROSTER: Array = [
	{
		"id": "alden", "name": "Ser Alden", "role": "tank",
		"class_id": "knight", "portrait": "A", "required_level": 2,
		"color": Color(0.3, 0.42, 0.85),
		"pos": Vector3(4.5, 0.2, 146.5), "yaw": 3.0,
		"max_hp": 200.0, "damage": 15.0, "attack_range": 2.1,
		"attack_cooldown": 1.5, "move_speed": 3.9, "cost": 0,
		"task": "Just ask — he guards Emberford and its heroes",
		"lines_intro": [
			"Ser Alden, shield of Emberford. I have held this gate for twenty years, {name}.",
			"You look like you are walking toward trouble. Let my shield walk in front of you."],
		"lines_join": ["Then I am your wall. Stay behind me when it matters."],
		"lines_banter": ["Shield up. Always shield up.", "Emberford sleeps safe tonight."],
	},
	{
		"id": "sylvaris", "name": "Sylvaris", "role": "archer",
		"class_id": "elf", "portrait": "S", "required_level": 4,
		"color": Color(0.25, 0.6, 0.35),
		"pos": Vector3(-20.0, 0.2, 79.0), "yaw": 2.4,
		"max_hp": 95.0, "damage": 17.0, "attack_range": 17.0,
		"attack_cooldown": 1.5, "move_speed": 4.4, "cost": 50,
		"task": "50 gold hiring fee",
		"lines_intro": [
			"Sylvaris of the Willowmere watch. My bow has kept this riverside hamlet safe for a decade.",
			"But the forest darkens, and one bow is no longer enough. I will march with you — for 50 gold, and a share of the glory."],
		"lines_join": ["Then it is settled. Point me at the darkness, {name}."],
		"lines_banter": ["The wind is with us today.", "I can hear the river from here."],
	},
	{
		"id": "elowen", "name": "Elowen", "role": "mage",
		"class_id": "mage", "portrait": "E", "required_level": 6,
		"color": Color(0.42, 0.3, 0.68),
		"pos": Vector3(45.0, 0.2, 84.5), "yaw": -2.2,
		"max_hp": 90.0, "damage": 22.0, "attack_range": 16.0,
		"attack_cooldown": 1.9, "move_speed": 3.9, "cost": 0,
		"task": "Bring 2 Glowing Mushrooms for her research",
		"task_item": "glowing_mushroom", "task_item_count": 2,
		"lines_intro": [
			"Elowen, scholar of Mushroom Camp. I study the Demon Moon's spores — fascinating, lethal, fascinating.",
			"Bring me 2 Glowing Mushrooms and I shall lend you my fire and my mending light, {name}."],
		"lines_join": ["Splendid specimens! Now, where shall we burn things first?"],
		"lines_banter": ["The spores sing at night. Can you hear them?", "Mind the robe, please."],
	},
	{
		"id": "borin", "name": "Borin", "role": "fighter",
		"class_id": "dwarf", "portrait": "B", "required_level": 8,
		"color": Color(0.72, 0.34, 0.14),
		"pos": Vector3(-54.0, 0.8, 14.0), "yaw": -1.2,
		"max_hp": 175.0, "damage": 25.0, "attack_range": 2.1,
		"attack_cooldown": 1.6, "move_speed": 3.7, "cost": 80,
		"task": "80 gold hiring fee (and he drinks free)",
		"lines_intro": [
			"Borin Ironfist of Stonepeak! Fifty years in these mines, and the tavern owes me a tab I will never pay.",
			"80 gold and my axe is yours, {name}. Best bargain in the mountain town, ask anyone."],
		"lines_join": ["HA! Finally, some honest work. Lead on!"],
		"lines_banter": ["Ale first, heroics second.", "My beard has seen worse than this."],
	},
]
var save_path: String = SAVE_PATH
var combat_alert_timer: float = 0.0
var command_mode: String = "follow"

var _companions: Dictionary = {} # id -> Companion
var _ui: CanvasLayer
var _tick_timer: float = 0.0
var _was_sitting: bool = false
var _known_slots: int = 0
var _pending_recruit: Companion


static func slots_for_level(level: int) -> int:
	var slots := 0
	for required in SLOT_LEVELS:
		if level >= required:
			slots += 1
	return mini(slots, MAX_CREW)


func _ready() -> void:
	add_to_group("party_manager")
	_known_slots = ProgressManager.level
	call_deferred("_spawn_roster")
	ProgressManager.level_changed.connect(_on_level_changed)
	SaveSystem.game_saved.connect(save_party)
	SaveSystem.game_loaded.connect(load_party)


func _spawn_roster() -> void:
	var world := get_parent()
	for data in ROSTER:
		var companion := Companion.new()
		companion.setup(data, self)
		world.add_child(companion)
		companion.hp_changed.connect(func(_c: Companion) -> void:
			_refresh_ui())
		_companions[companion.companion_id] = companion
	_ui = PartyUI.new()
	_ui.name = "PartyUI"
	add_child(_ui)
	_ui.setup(self)
	load_party()
	_wire_combat_alert()
	_refresh_ui()


func _wire_combat_alert() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var combat: Node = player.get_node_or_null(
		"XROrigin3D/XRCamera3D/Combat")
	if combat == null:
		return
	# Crew joins fights the player starts or suffers (Chill-safe).
	combat.swing_started.connect(func(_i: int) -> void:
		combat_alert_timer = 6.0)
	combat.damaged.connect(func(_a: float, _b: bool) -> void:
		combat_alert_timer = 6.0)


# ------------------------------------------------------------------
# Queries
# ------------------------------------------------------------------

func companions() -> Array:
	return _companions.values()


func companion_by_id(companion_id: String) -> Companion:
	return _companions.get(companion_id)


func recruited_members() -> Array:
	var members: Array = []
	for companion in _companions.values():
		if companion.recruited:
			members.append(companion)
	members.sort_custom(func(a: Companion, b: Companion) -> bool:
		return a.formation_slot < b.formation_slot)
	return members


func unlocked_slots() -> int:
	return slots_for_level(ProgressManager.level)


func next_unlock_level() -> int:
	for required in SLOT_LEVELS:
		if ProgressManager.level < required:
			return required
	return -1


## Party as plain data with identity fields — the co-op hook.
## player_id "local" today; a networked phase would put the
## remote player's id in owner_player_id / leader.player_id.
func get_party_data() -> Dictionary:
	var members: Array = []
	for companion in recruited_members():
		members.append({
			"companion_id": companion.companion_id,
			"display_name": companion.display_name,
			"role": companion.role,
			"class_id": companion.class_id,
			"owner_player_id": "local",
			"is_ai": true,
			"hp": companion.hp,
			"max_hp": companion.max_hp,
			"command": companion.command,
			"downed": companion.is_downed,
		})
	return {
		"party_id": "local_party",
		"net_mode": "offline", # no server exists yet — see header
		"max_members": MAX_CREW,
		"leader": {
			"player_id": "local",
			"display_name": GameState.player_name,
			"class_id": ProgressManager.character_class,
			"level": ProgressManager.level,
			"is_ai": false,
		},
		"members": members,
	}


# ------------------------------------------------------------------
# Recruitment
# ------------------------------------------------------------------

## Why recruitment would fail right now ("" = can recruit).
func recruit_blocker(companion: Companion) -> String:
	if companion == null:
		return "No such companion"
	if companion.recruited:
		return companion.display_name + " already marches with you"
	if ProgressManager.level < companion.required_level:
		return companion.display_name + " joins at Level " \
			+ str(companion.required_level) + " (you are Level " \
			+ str(ProgressManager.level) + ")"
	if recruited_members().size() >= MAX_CREW:
		return "Your crew is full (" + str(MAX_CREW) + ")"
	if companion.task_item != "" \
			and ProgressManager.item_count(companion.task_item) \
				< companion.task_item_count:
		return companion.display_name + " needs: " + companion.recruit_task \
			+ " (you have " + str(ProgressManager.item_count(
				companion.task_item)) + ")"
	if companion.recruit_cost > 0 and QuestManager.gold < companion.recruit_cost:
		return "Needs " + str(companion.recruit_cost) + " gold (you have " \
			+ str(QuestManager.gold) + ")"
	return ""


## Recruit by id. Pays the cost / consumes task items.
## Returns "" on success, else the blocker message.
func recruit(companion_id: String) -> String:
	var companion := companion_by_id(companion_id)
	var blocker := recruit_blocker(companion)
	if blocker != "":
		return blocker
	if companion.recruit_cost > 0:
		QuestManager.spend_gold(companion.recruit_cost)
	if companion.task_item != "":
		ProgressManager.add_item(companion.task_item,
			-companion.task_item_count)
	companion.set_recruited(true)
	companion.set_command(command_mode)
	companion.set_sitting(false)
	_reassign_slots()
	# Join at the player's side (tavern dwarf steps out with you).
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null and companion.global_position.distance_to(
			player.global_position) > 12.0:
		companion.global_position = _slot_position(player, companion)
	AudioManager.play_sfx("quest_accept", -5.0)
	_toast("🎉 " + companion.display_name + " joined your crew! ("
		+ str(recruited_members().size()) + "/" + str(MAX_CREW) + ")")
	companion_recruited.emit(companion)
	party_changed.emit()
	save_party()
	_refresh_ui()
	return ""


func dismiss(companion_id: String) -> void:
	var companion := companion_by_id(companion_id)
	if companion == null or not companion.recruited:
		return
	companion.set_recruited(false)
	companion.formation_slot = -1
	companion.global_position = companion.home_position
	companion.rotation.y = companion.home_yaw
	_reassign_slots()
	party_changed.emit()
	save_party()
	_refresh_ui()


func reset_party() -> void:
	for companion in _companions.values():
		companion.set_recruited(false)
		companion.formation_slot = -1
		companion.set_command("follow")
		companion.set_hp(companion.max_hp)
		companion.global_position = companion.home_position
		companion.rotation.y = companion.home_yaw
	command_mode = "follow"
	party_changed.emit()
	_refresh_ui()


func _reassign_slots() -> void:
	var slot := 0
	for companion in recruited_members():
		companion.formation_slot = slot
		slot += 1


func on_companion_interact(companion: Companion) -> void:
	if DialogueManager.is_active:
		return
	if companion.recruited:
		companion.cycle_command()
		_maybe_tavern_sit(companion)
		_toast(companion.display_name + ": " + {
			"follow": "Right behind you!",
			"attack": "Attacking! For the kingdom!",
			"hold": "Holding this position."}[companion.command])
		save_party()
		_refresh_ui()
		return
	var blocker := recruit_blocker(companion)
	var lines: Array = []
	for line in companion.lines_intro:
		lines.append(GameState.format_text(String(line)))
	if blocker != "":
		lines.append(blocker + ".")
		DialogueManager.start_dialogue(companion.display_name, lines)
		return
	_pending_recruit = companion
	DialogueManager.dialogue_ended.connect(_on_recruit_dialogue_ended,
		CONNECT_ONE_SHOT)
	DialogueManager.start_dialogue(companion.display_name, lines)


func _on_recruit_dialogue_ended() -> void:
	if _pending_recruit == null:
		return
	var companion := _pending_recruit
	_pending_recruit = null
	var result := recruit(companion.companion_id)
	if result == "" and not companion.lines_join.is_empty():
		var lines: Array = []
		for line in companion.lines_join:
			lines.append(GameState.format_text(String(line)))
		DialogueManager.start_dialogue(companion.display_name, lines)


func on_companion_downed(companion: Companion) -> void:
	_toast("💀 " + companion.display_name
		+ " is down! Revive them, or rest at a campfire.")
	save_party()
	_refresh_ui()


# ------------------------------------------------------------------
# Commands (Y key / CREW touch button / party UI button)
# ------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if GameState.controls_locked or GameState.dialogue_active \
			or get_tree().paused or not GameState.session_started:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.physical_keycode == KEY_Y:
			cycle_command()
			get_viewport().set_input_as_handled()


## Y / CREW button cycles the whole crew:
## Follow -> Attack -> Hold -> Follow...
func cycle_command() -> void:
	var order := ["follow", "attack", "hold"]
	set_command_mode(order[(order.find(command_mode) + 1) % order.size()])


func set_command_mode(value: String) -> void:
	command_mode = value if value in ["follow", "attack", "hold"] \
		else "follow"
	for companion in recruited_members():
		companion.set_command(command_mode)
		if command_mode == "hold":
			_maybe_tavern_sit(companion)
		else:
			companion.set_sitting(false)
	if not recruited_members().is_empty():
		_toast("🧭 Crew: " + {"follow": "Follow me!",
			"attack": "Attack!",
			"hold": "Hold position!"}[command_mode])
		AudioManager.play_sfx("ui_click", -8.0)
	save_party()
	_refresh_ui()


## Holding inside the tavern = sit down and idle with a drink.
func _maybe_tavern_sit(companion: Companion) -> void:
	if companion.command != "hold":
		return
	var tavern := Vector3(-15, -45, 156)
	if companion.global_position.distance_to(tavern) < 9.0:
		companion.set_sitting(true, companion.global_position,
			companion.rotation.y)


# ------------------------------------------------------------------
# Per-tick: catch-up teleport, campfire seating, alert decay
# ------------------------------------------------------------------

func _process(delta: float) -> void:
	combat_alert_timer = maxf(0.0, combat_alert_timer - delta)
	_tick_timer -= delta
	if _tick_timer > 0.0:
		return
	_tick_timer = 0.4
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	_check_catchup(player)
	_check_campfire(player)


func _check_catchup(player: Node3D) -> void:
	for companion in recruited_members():
		if companion.command == "hold" or companion.is_downed \
				or companion.sitting:
			continue
		var dist: float = companion.global_position.distance_to(
			player.global_position)
		var height_gap := absf(companion.global_position.y
			- player.global_position.y)
		if dist > CATCHUP_DISTANCE or height_gap > 14.0:
			companion.global_position = _slot_position(player, companion)
			companion.velocity = Vector3.ZERO


func _slot_position(player: Node3D, companion: Companion) -> Vector3:
	var offsets := [Vector3(-1.7, 0.3, 2.0), Vector3(1.7, 0.3, 2.0),
		Vector3(0.0, 0.3, 3.4)]
	var offset: Vector3 = offsets[clampi(companion.formation_slot, 0, 2)]
	return player.global_position \
		+ Basis(Vector3.UP, player.rotation.y) * offset


## When the player sits at a campfire, the crew sits around it,
## downed members revive and everyone mends. Standing releases.
func _check_campfire(player: Node3D) -> void:
	var rest := get_tree().get_first_node_in_group("rest_controller")
	var sitting: bool = rest != null and bool(rest.get("is_sitting"))
	if sitting == _was_sitting:
		if sitting:
			for companion in recruited_members():
				companion.heal(2.0) # gentle mend while resting
		return
	_was_sitting = sitting
	if sitting:
		var fire := _nearest_campfire(player.global_position)
		var centre := fire.global_position if fire != null \
			else player.global_position
		var members := recruited_members()
		for i in members.size():
			var companion: Companion = members[i]
			var angle := player.rotation.y + PI \
				+ (float(i) - float(members.size() - 1) * 0.5) * 0.85
			var seat := centre + Vector3(sin(angle), 0, cos(angle)) * 2.1
			seat.y = centre.y
			companion.revive(0.6)
			companion.set_sitting(true, seat,
				atan2(-(centre.x - seat.x), -(centre.z - seat.z)))
		if not members.is_empty():
			_toast("🔥 Your crew rests by the fire.")
	else:
		for companion in recruited_members():
			companion.set_sitting(false)
	_refresh_ui()


func _nearest_campfire(from: Vector3) -> Node3D:
	var best: Node3D = null
	var best_dist := 12.0
	for fire in get_tree().get_nodes_in_group("campfires"):
		if fire is Node3D:
			var dist := from.distance_to((fire as Node3D).global_position)
			if dist < best_dist:
				best = fire
				best_dist = dist
	return best


func revive_all(fraction: float = 0.6) -> void:
	for companion in recruited_members():
		companion.revive(fraction)
	_refresh_ui()


# ------------------------------------------------------------------
# Persistence (own JSON + export/import hooks for the main save)
# ------------------------------------------------------------------

func export_state() -> Dictionary:
	var members: Dictionary = {}
	for companion in _companions.values():
		members[companion.companion_id] = {
			"recruited": companion.recruited,
			"hp": companion.hp,
			"command": companion.command,
		}
	return {"version": 2, "command_mode": command_mode, "members": members}


func import_state(data: Dictionary) -> void:
	if data.is_empty():
		return
	command_mode = String(data.get("command_mode",
		"follow" if bool(data.get("follow_mode", true)) else "hold"))
	var members: Dictionary = data.get("members", {})
	var player := get_tree().get_first_node_in_group("player") as Node3D
	for companion_id in members:
		var companion := companion_by_id(String(companion_id))
		if companion == null:
			continue
		var entry: Dictionary = members[companion_id]
		companion.set_recruited(bool(entry.get("recruited", false)))
		companion.set_command(String(entry.get("command", "follow"))
			.replace("wait", "hold"))
		companion.set_hp(float(entry.get("hp", companion.max_hp)))
		if companion.recruited and player != null:
			companion.global_position = _slot_position(player, companion)
	_reassign_slots()
	party_changed.emit()
	_refresh_ui()


func save_party() -> void:
	if _companions.is_empty():
		return
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(export_state()))
	file.close()


func load_party() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		import_state(parsed)


# ------------------------------------------------------------------
# Misc
# ------------------------------------------------------------------

func _on_level_changed(level: int, _xp: int, _next: int) -> void:
	var slots := slots_for_level(level)
	if level in SLOT_LEVELS and level > _known_slots:
		_known_slots = level
		var who: String = String({2: "Ser Alden the Knight tank (Emberford)",
			4: "Sylvaris the Elf archer (Willowmere)",
			6: "Elowen the Mage (Mushroom Camp)",
			8: "Borin the Dwarf warrior (Stonepeak)"}.get(level, ""))
		_toast("👥 New companion available: " + who
			+ "! (Y = Follow/Attack/Hold)")
		AudioManager.play_sfx("level_up", -8.0)
		slot_unlocked.emit(slots)
	_refresh_ui()


func _refresh_ui() -> void:
	if _ui != null and _ui.has_method("refresh"):
		_ui.refresh()


func _toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(text)
