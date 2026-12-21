class_name ZoneTrigger
extends Area3D
## ZoneTrigger — named area that announces player entry/exit.
## Use for music zones, fortress gates, tutorial prompts, etc.

signal player_entered(zone_name: String)
signal player_exited(zone_name: String)

@export var zone_name: String = "Zone"


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		player_entered.emit(zone_name)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("player"):
		player_exited.emit(zone_name)
