extends Node
## QuestManager — lightweight quest state machine.
##
## Each quest moves NOT_STARTED -> ACTIVE -> COMPLETED. Chill Mode hides
## the tracker and markers (HUD policy) but never touches this state,
## so progress survives any number of mode toggles.

signal quest_started(quest_id: String)
signal quest_completed(quest_id: String)
signal objective_changed(quest_id: String, objective: String)

enum QuestState { NOT_STARTED, ACTIVE, COMPLETED }

## Quest definitions. Marker positions are world coordinates the HUD
## can project; Vector3.ZERO means "no marker".
const QUESTS: Dictionary = {
	"talk_to_elder": {
		"title": "Speak with Elder Rowan",
		"objective": "Find Elder Rowan in the kingdom hub",
		"marker": Vector3(6, 2, -8),
		"next": "rescue_princess",
	},
	"rescue_princess": {
		"title": "Rescue the Princess",
		"objective": "Reach the dark fortress and free Princess Elia",
		"marker": Vector3(0, 3, -95),
		"next": "defeat_demon_king",
	},
	"defeat_demon_king": {
		"title": "Defeat the Demon King",
		"objective": "Face the Demon King in the fortress arena",
		"marker": Vector3(10, 3, -105),
		"next": "",
	},
}

var _states: Dictionary = {}
var active_quest_id: String = ""


func _ready() -> void:
	for quest_id in QUESTS:
		_states[quest_id] = QuestState.NOT_STARTED


func get_state(quest_id: String) -> int:
	return int(_states.get(quest_id, QuestState.NOT_STARTED))


func is_active(quest_id: String) -> bool:
	return get_state(quest_id) == QuestState.ACTIVE


func is_completed(quest_id: String) -> bool:
	return get_state(quest_id) == QuestState.COMPLETED


func start_quest(quest_id: String) -> bool:
	if not QUESTS.has(quest_id) or get_state(quest_id) != QuestState.NOT_STARTED:
		return false
	_states[quest_id] = QuestState.ACTIVE
	active_quest_id = quest_id
	quest_started.emit(quest_id)
	objective_changed.emit(quest_id, get_objective(quest_id))
	return true


func complete_quest(quest_id: String) -> bool:
	if get_state(quest_id) != QuestState.ACTIVE:
		return false
	_states[quest_id] = QuestState.COMPLETED
	if active_quest_id == quest_id:
		active_quest_id = ""
	quest_completed.emit(quest_id)
	_apply_completion_flags(quest_id)
	var next_id: String = QUESTS[quest_id].get("next", "")
	if next_id != "":
		start_quest(next_id)
	return true


func _apply_completion_flags(quest_id: String) -> void:
	match quest_id:
		"talk_to_elder":
			GameState.set_flag("met_elder", true)
			GameState.set_flag("fortress_unlocked", true)
		"rescue_princess":
			GameState.set_flag("princess_rescued", true)
		"defeat_demon_king":
			GameState.set_flag("demon_king_defeated", true)


func get_title(quest_id: String) -> String:
	return String(QUESTS.get(quest_id, {}).get("title", quest_id))


func get_objective(quest_id: String) -> String:
	return String(QUESTS.get(quest_id, {}).get("objective", ""))


func get_marker_position(quest_id: String) -> Vector3:
	return QUESTS.get(quest_id, {}).get("marker", Vector3.ZERO)


## Save/load support. States are stored as ints keyed by quest id.
func export_state() -> Dictionary:
	return {"states": _states.duplicate(), "active": active_quest_id}


func import_state(data: Dictionary) -> void:
	var saved: Dictionary = data.get("states", {})
	for quest_id in QUESTS:
		_states[quest_id] = int(saved.get(quest_id, QuestState.NOT_STARTED))
	active_quest_id = String(data.get("active", ""))
	if active_quest_id != "" and is_active(active_quest_id):
		objective_changed.emit(active_quest_id, get_objective(active_quest_id))
