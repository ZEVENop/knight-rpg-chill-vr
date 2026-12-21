class_name NPC
extends CharacterBody3D
## NPC — dialogue trigger with optional quest give/complete hooks.
##
## Set npc_name, lines and quest ids in the editor (or in the scene
## builder). Talking starts dialogue; when it ends, the quest hook
## fires once.

@export var npc_name: String = "Villager"
@export var lines: Array[String] = ["A fine day in the kingdom, knight."]
@export var quest_to_start: String = ""
@export var quest_to_complete: String = ""
@export var face_player: bool = true

var _talked: bool = false


func get_interact_prompt() -> String:
	return "Talk to " + npc_name


func interact(player: Node3D) -> void:
	if face_player and player != null:
		var direction := player.global_position - global_position
		if direction.length() > 0.1:
			rotation.y = atan2(-direction.x, -direction.z)
	if DialogueManager.is_active:
		return
	DialogueManager.dialogue_ended.connect(_on_dialogue_ended, CONNECT_ONE_SHOT)
	DialogueManager.start_dialogue(npc_name, lines)


func _on_dialogue_ended() -> void:
	if quest_to_complete != "" and QuestManager.is_active(quest_to_complete):
		QuestManager.complete_quest(quest_to_complete)
	elif quest_to_start != "" and not _talked:
		QuestManager.start_quest(quest_to_start)
	_talked = true
	# Side-mission errands/audiences advance by talking.
	QuestManager.npc_talked(npc_name)
