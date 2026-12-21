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
@export var shop_type: String = ""
@export var patrol_points: PackedVector3Array = []
@export var patrol_speed: float = 1.5

var _talked: bool = false
var _patrol_index: int = 0
var _patrol_wait: float = 0.0
var _anim_time: float = 0.0
var _label_timer: float = 0.0


func get_interact_prompt() -> String:
	return ("Shop: " if shop_type != "" else "Talk to ") + npc_name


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
	if shop_type != "":
		var shop := get_tree().get_first_node_in_group("shop_menu")
		if shop != null and shop.has_method("open"):
			shop.open(shop_type, npc_name)


func _physics_process(delta: float) -> void:
	_label_timer -= delta
	if _label_timer <= 0.0:
		_label_timer = 0.5
		var label := get_node_or_null("NameLabel") as Label3D
		var player := get_tree().get_first_node_in_group("player")
		if label != null and player != null:
			label.visible = global_position.distance_to(
				player.global_position) < 24.0
	if patrol_points.size() < 2 or DialogueManager.is_active:
		return
	if _patrol_wait > 0.0:
		_patrol_wait -= delta
		velocity = Vector3.ZERO
		return
	var target := patrol_points[_patrol_index]
	var to_target := target - global_position
	to_target.y = 0.0
	if to_target.length() < 0.7:
		_patrol_index = (_patrol_index + 1) % patrol_points.size()
		_patrol_wait = randf_range(1.5, 4.0)
		velocity = Vector3.ZERO
		return
	var direction := to_target.normalized()
	velocity.x = direction.x * patrol_speed
	velocity.z = direction.z * patrol_speed
	velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta
	rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z),
		delta * 5.0)
	move_and_slide()
	_anim_time += delta * patrol_speed * 2.4
	var visuals := get_node_or_null("Visuals")
	if visuals != null:
		var swing := sin(_anim_time) * 0.5
		for pair in [["LegL", swing], ["LegR", -swing],
				["ArmL", -swing * 0.7], ["ArmR", swing * 0.7]]:
			var limb := visuals.get_node_or_null(pair[0]) as Node3D
			if limb != null:
				limb.rotation.x = lerpf(limb.rotation.x, pair[1],
					1.0 - exp(-14.0 * delta))
