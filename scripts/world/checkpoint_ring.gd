extends Area3D
## CheckpointRing — golden ring on the meadow road. Riding the
## horse through it completes the Meadow Ride side mission.

func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	if not QuestManager.is_active("meadow_ride"):
		return
	if body.get("mounted_horse") == null:
		var hud := get_tree().get_first_node_in_group("hud")
		if hud != null and hud.has_method("show_toast"):
			hud.show_toast("Ride your horse through the ring!")
		return
	QuestManager.add_progress("meadow_ride", 1)
