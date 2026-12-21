extends Node
## QuestManager — lightweight quest + side-mission state machine.
##
## Each quest moves NOT_STARTED -> ACTIVE -> COMPLETED. The main
## chain (Elder -> Princess -> Demon King) auto-advances; side
## missions are accepted from the mission board (M key / QUEST
## button / board in the hub) and are ALWAYS optional: nothing here
## forces a mission, and Chill Mode hides tracker/markers (HUD
## policy) without touching this state, so progress survives any
## number of mode toggles. "Do missions if you want, or just chill."

signal quest_started(quest_id: String)
signal quest_completed(quest_id: String)
signal objective_changed(quest_id: String, objective: String)
signal progress_changed(quest_id: String, progress: int, target: int)
signal tracked_changed(quest_id: String)
signal gold_changed(gold: int)

enum QuestState { NOT_STARTED, ACTIVE, COMPLETED }

## Quest definitions. Marker positions are world coordinates the HUD
## can project; Vector3.ZERO means "no marker". Side missions carry
## a progress target and a gold reward.
const QUESTS: Dictionary = {
	"talk_to_elder": {
		"title": "Speak with Elder Rowan",
		"objective": "Find Elder Rowan in Emberford Village, {name}",
		"marker": Vector3(6, 2, 148),
		"next": "journey_willowmere",
		"reward_gold": 40,
	},
	"journey_willowmere": {
		"title": "The Road North",
		"objective": "Follow the road north to Willowmere Hamlet",
		"marker": Vector3(-24, 3, 82),
		"next": "mushroom_forest",
		"reward_gold": 50,
	},
	"mushroom_forest": {
		"title": "Glowing Mushroom Forest",
		"objective": "Hunt monsters in the Glowing Mushroom Forest east of the road, {name}",
		"marker": Vector3(48, 3, 88),
		"next": "journey_capital",
		"reward_gold": 70,
	},
	"journey_capital": {
		"title": "To the Capital",
		"objective": "Cross the river bridge and reach the capital gates",
		"marker": Vector3(0, 4, 16),
		"next": "royal_audience",
		"reward_gold": 60,
	},
	"royal_audience": {
		"title": "Royal Audience",
		"objective": "Enter the throne hall west of the plaza and greet King Aldric, {name}",
		"marker": Vector3(-43, 3, 0),
		"next": "rescue_princess",
		"reward_gold": 100,
	},
	"rescue_princess": {
		"title": "Rescue the Princess",
		"objective": "Defeat a Skeleton Knight for the Dungeon Key, then free Princess Elia in the Torchlit Dungeon",
		"marker": Vector3(38, 3, -92),
		"next": "defeat_demon_king",
		"reward_gold": 200,
	},
	"defeat_demon_king": {
		"title": "Defeat the Demon King",
		"objective": "Face the Demon King in the fortress arena",
		"marker": Vector3(8, 3, -104),
		"next": "",
		"reward_gold": 400,
	},
	# --- Side missions (optional, from mission boards) -------------
	"meadow_guard": {
		"title": "Road Guard",
		"objective": "Defeat goblins troubling the roads and meadow",
		"marker": Vector3(0, 3, 112),
		"next": "",
		"side": true,
		"target": 3,
		"reward_gold": 90,
	},
	"bread_delivery": {
		"title": "Fresh Bread Delivery",
		"objective": "Ask Mira the Baker in Emberford for a loaf for Elder Rowan",
		"marker": Vector3(-8, 2, 146),
		"next": "",
		"side": true,
		"target": 2,
		"reward_gold": 40,
	},
	"meadow_ride": {
		"title": "Meadow Ride",
		"objective": "Ride your horse through the golden ring in the meadow",
		"marker": Vector3(0, 3, -52),
		"next": "",
		"side": true,
		"target": 1,
		"reward_gold": 50,
	},
	"star_shards": {
		"title": "Star Shards",
		"objective": "Collect the glowing star shards around the kingdom",
		"marker": Vector3.ZERO,
		"next": "",
		"side": true,
		"target": 5,
		"reward_gold": 120,
	},
	"campfire_rest": {
		"title": "A Quiet Rest",
		"objective": "Rest at a campfire and watch the sky change",
		"marker": Vector3(5, 2, 154),
		"next": "",
		"side": true,
		"target": 1,
		"reward_gold": 30,
	},
	"willowmere_fish": {
		"title": "River Supper",
		"objective": "Talk to Fisher Bram in Willowmere, then bring word to Innkeeper Rosa",
		"marker": Vector3(-31, 2, 76),
		"next": "",
		"side": true,
		"target": 2,
		"reward_gold": 55,
	},
	"bounty_imps": {
		"title": "Bounty: Red Imps",
		"objective": "Defeat Red Imps in the Glowing Mushroom Forest",
		"marker": Vector3(52, 3, 96),
		"next": "",
		"side": true,
		"target": 3,
		"reward_gold": 110,
	},
	"bounty_brute": {
		"title": "Bounty: Spore Brute",
		"objective": "Defeat a Spore Brute deep in the Mushroom Forest",
		"marker": Vector3(60, 3, 104),
		"next": "",
		"side": true,
		"target": 1,
		"reward_gold": 150,
	},
	"bounty_skeletons": {
		"title": "Bounty: Skeleton Knights",
		"objective": "Defeat Skeleton Knights in the Torchlit Dungeon",
		"marker": Vector3(38, 3, -92),
		"next": "",
		"side": true,
		"target": 2,
		"reward_gold": 180,
	},
	"shrine_pilgrim": {
		"title": "Shrine Pilgrim",
		"objective": "Visit the roadside shrine east of the north road",
		"marker": Vector3(14, 3, 104),
		"next": "",
		"side": true,
		"target": 1,
		"reward_gold": 45,
	},
}

var _states: Dictionary = {}
var _progress: Dictionary = {}
## Main-chain quest currently active ("" when the chain is done).
var active_quest_id: String = ""
## Quest the tracker + world marker point at (main or side).
var tracked_quest_id: String = ""
var gold: int = 0


func _ready() -> void:
	for quest_id in QUESTS:
		_states[quest_id] = QuestState.NOT_STARTED
		_progress[quest_id] = 0


func get_state(quest_id: String) -> int:
	return int(_states.get(quest_id, QuestState.NOT_STARTED))


func is_active(quest_id: String) -> bool:
	return get_state(quest_id) == QuestState.ACTIVE


func is_completed(quest_id: String) -> bool:
	return get_state(quest_id) == QuestState.COMPLETED


func is_side_mission(quest_id: String) -> bool:
	return bool(QUESTS.get(quest_id, {}).get("side", false))


func get_target(quest_id: String) -> int:
	return int(QUESTS.get(quest_id, {}).get("target", 0))


func get_progress(quest_id: String) -> int:
	return int(_progress.get(quest_id, 0))


func get_reward_gold(quest_id: String) -> int:
	return int(QUESTS.get(quest_id, {}).get("reward_gold", 0))


func side_mission_ids() -> Array:
	var ids: Array = []
	for quest_id in QUESTS:
		if is_side_mission(quest_id):
			ids.append(quest_id)
	return ids


func start_quest(quest_id: String) -> bool:
	if not QUESTS.has(quest_id) or get_state(quest_id) != QuestState.NOT_STARTED:
		return false
	_states[quest_id] = QuestState.ACTIVE
	if not is_side_mission(quest_id):
		active_quest_id = quest_id
	if tracked_quest_id == "" or not is_side_mission(quest_id):
		track_quest(quest_id)
	quest_started.emit(quest_id)
	objective_changed.emit(quest_id, get_objective(quest_id))
	return true


## Accept a side mission from the board and track it.
func accept_mission(quest_id: String) -> bool:
	if not is_side_mission(quest_id):
		return false
	if not start_quest(quest_id):
		return false
	track_quest(quest_id)
	return true


func track_quest(quest_id: String) -> void:
	if tracked_quest_id == quest_id:
		return
	tracked_quest_id = quest_id
	tracked_changed.emit(quest_id)
	if quest_id != "":
		objective_changed.emit(quest_id, get_objective(quest_id))


func complete_quest(quest_id: String) -> bool:
	if get_state(quest_id) != QuestState.ACTIVE:
		return false
	_states[quest_id] = QuestState.COMPLETED
	if active_quest_id == quest_id:
		active_quest_id = ""
	var reward := get_reward_gold(quest_id)
	if reward > 0:
		gold += reward
		gold_changed.emit(gold)
	quest_completed.emit(quest_id)
	_apply_completion_flags(quest_id)
	var next_id: String = QUESTS[quest_id].get("next", "")
	if next_id != "":
		start_quest(next_id)
	elif tracked_quest_id == quest_id:
		# Fall back to the main chain (or nothing) after a side mission.
		track_quest(active_quest_id)
	return true


## Add progress to a counted side mission; completes at the target.
func add_progress(quest_id: String, amount: int = 1) -> bool:
	if not is_active(quest_id):
		return false
	var target := get_target(quest_id)
	if target <= 0:
		return false
	_progress[quest_id] = mini(get_progress(quest_id) + amount, target)
	progress_changed.emit(quest_id, get_progress(quest_id), target)
	objective_changed.emit(quest_id, get_objective(quest_id))
	if get_progress(quest_id) >= target:
		complete_quest(quest_id)
	return true


## NPC dialogue hook: errands and audiences advance by talking.
func npc_talked(npc_name: String) -> void:
	if is_active("bread_delivery"):
		if get_progress("bread_delivery") == 0 and npc_name == "Mira the Baker":
			add_progress("bread_delivery", 1)
		elif get_progress("bread_delivery") == 1 and npc_name == "Elder Rowan":
			add_progress("bread_delivery", 1)
	if is_active("royal_audience") and npc_name == "King Aldric":
		complete_quest("royal_audience")
	if is_active("willowmere_fish"):
		if get_progress("willowmere_fish") == 0 and npc_name == "Fisher Bram":
			add_progress("willowmere_fish", 1)
		elif get_progress("willowmere_fish") == 1 and npc_name == "Innkeeper Rosa":
			add_progress("willowmere_fish", 1)


func _apply_completion_flags(quest_id: String) -> void:
	match quest_id:
		"talk_to_elder":
			GameState.set_flag("met_elder", true)
		"royal_audience":
			GameState.set_flag("fortress_unlocked", true)
		"rescue_princess":
			GameState.set_flag("princess_rescued", true)
		"defeat_demon_king":
			GameState.set_flag("demon_king_defeated", true)


func get_title(quest_id: String) -> String:
	return GameState.format_text(String(QUESTS.get(quest_id, {}).get("title", quest_id)))


func get_objective(quest_id: String) -> String:
	var objective := GameState.format_text(String(QUESTS.get(quest_id, {}).get("objective", "")))
	if quest_id == "bread_delivery" and get_progress(quest_id) >= 1 \
			and not is_completed(quest_id):
		objective = "Take the warm loaf to Elder Rowan"
	var target := get_target(quest_id)
	if target > 1 and is_active(quest_id):
		objective += "  (%d/%d)" % [get_progress(quest_id), target]
	return objective


func get_marker_position(quest_id: String) -> Vector3:
	if quest_id == "bread_delivery" and get_progress(quest_id) >= 1:
		return Vector3(6, 2, 148)
	return QUESTS.get(quest_id, {}).get("marker", Vector3.ZERO)


func add_gold(amount: int) -> void:
	gold = maxi(0, gold + amount)
	gold_changed.emit(gold)


func spend_gold(amount: int) -> bool:
	if amount < 0 or gold < amount:
		return false
	gold -= amount
	gold_changed.emit(gold)
	return true


## Save/load support: states, progress, tracked quest and gold.
func export_state() -> Dictionary:
	return {
		"states": _states.duplicate(),
		"progress": _progress.duplicate(),
		"active": active_quest_id,
		"tracked": tracked_quest_id,
		"gold": gold,
	}


func import_state(data: Dictionary) -> void:
	var saved: Dictionary = data.get("states", {})
	var saved_progress: Dictionary = data.get("progress", {})
	for quest_id in QUESTS:
		_states[quest_id] = int(saved.get(quest_id, QuestState.NOT_STARTED))
		_progress[quest_id] = int(saved_progress.get(quest_id, 0))
	active_quest_id = String(data.get("active", ""))
	tracked_quest_id = String(data.get("tracked", active_quest_id))
	gold = int(data.get("gold", 0))
	gold_changed.emit(gold)
	tracked_changed.emit(tracked_quest_id)
	if tracked_quest_id != "" and is_active(tracked_quest_id):
		objective_changed.emit(tracked_quest_id, get_objective(tracked_quest_id))
