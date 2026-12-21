class_name NPC
extends CharacterBody3D
## NPC — dialogue trigger with optional quest give/complete hooks.
##
## Set npc_name, lines and quest ids in the editor (or in the scene
## builder). Talking starts dialogue; when it ends, the quest hook
## fires once. Patrol walking uses the shared Locomotion animator
## (distance-driven gait with knee/elbow bend); idle NPCs breathe.

const LocomotionScript := preload("res://scripts/characters/locomotion.gd")
const NameplateScript := preload("res://scripts/world/nameplate.gd")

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
var _label_timer: float = randf() * 0.25
var _loco
var _loco_visuals: Node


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


## Attach locomotion lazily: visuals are built after the NPC node
## enters the tree (art pass), and may be rebuilt; re-setup when
## the Visuals node identity changes.
func _ensure_locomotion() -> void:
	var visuals := get_node_or_null("Visuals")
	if visuals == null or visuals == _loco_visuals:
		return
	_loco_visuals = visuals
	_loco = LocomotionScript.new()
	_loco.setup(visuals, {"amplitude_scale": 0.92})


func _animate(delta: float) -> void:
	_ensure_locomotion()
	if _loco == null:
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	_loco.update(delta, speed, is_on_floor(), velocity.y)


func _ready() -> void:
	# Scene-built NPCs already carry their plate; art-built ones get
	# it styled in ArtBuilder._make_npc (created after _ready).
	var label := _nameplate()
	if label != null:
		NameplateScript.style(label)
		label.position.y = maxf(label.position.y, 2.42)


## Art-built NPCs name the plate "Label", scene NPCs "NameLabel".
func _nameplate() -> Label3D:
	var label := get_node_or_null("NameLabel") as Label3D
	if label == null:
		label = get_node_or_null("Label") as Label3D
	return label


func _physics_process(delta: float) -> void:
	# Nameplate distance fade, throttled to 4x/sec (staggered).
	_label_timer -= delta
	if _label_timer <= 0.0:
		_label_timer = 0.25
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			NameplateScript.update(_nameplate(), player.global_position)
	if patrol_points.size() < 2 or DialogueManager.is_active:
		velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
		_animate(delta)
		return
	if _patrol_wait > 0.0:
		_patrol_wait -= delta
		velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
		velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta
		move_and_slide()
		_animate(delta)
		return
	var target := patrol_points[_patrol_index]
	var to_target := target - global_position
	to_target.y = 0.0
	if to_target.length() < 0.7:
		_patrol_index = (_patrol_index + 1) % patrol_points.size()
		_patrol_wait = randf_range(1.5, 4.0)
		velocity.x = 0.0
		velocity.z = 0.0
		_animate(delta)
		return
	var direction := to_target.normalized()
	# Ease into/out of the patrol speed so the gait weight and
	# stride length follow the body instead of snapping.
	velocity.x = move_toward(velocity.x, direction.x * patrol_speed,
		6.0 * delta)
	velocity.z = move_toward(velocity.z, direction.z * patrol_speed,
		6.0 * delta)
	velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta
	rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z),
		delta * 5.0)
	move_and_slide()
	_animate(delta)
