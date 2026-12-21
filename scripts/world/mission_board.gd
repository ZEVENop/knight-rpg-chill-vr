extends StaticBody3D
## MissionBoard — hub notice board. Interact to open the mission
## list (same UI as the M key / QUEST touch button). Missions are
## always optional; Chill Mode never forces them.

func get_interact_prompt() -> String:
	return "Open mission board"


func interact(_player: Node3D) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("open_mission_board"):
		hud.open_mission_board()
