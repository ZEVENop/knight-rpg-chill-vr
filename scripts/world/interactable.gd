extends StaticBody3D
## Interactable — generic USE target for doors, beds and signs.
## The Interactor raycast finds interact()/get_interact_prompt()
## on the collider; behaviour is selected by `action` so interior
## building stays data-driven and player.gd needs no changes.
##
## Actions:
##   "door"  fade-teleport to destination/destination_yaw
##   "bed"   sleep via RestController (rent gold if > 0)
##   "menu"  open the tavern menu
##   "toast" show `line` on the HUD
##   "home_chest" / "home_rack"  Player Home storage / weapon rack
##        (v0.4.0, delegated to group "player_home")

var prompt: String = "Interact"
var action: String = "toast"
var line: String = ""
var destination: Vector3 = Vector3.ZERO
var destination_yaw: float = 0.0
var bed_id: String = ""
var rent: int = 0


func get_interact_prompt() -> String:
	if action == "bed" and rent > 0:
		var rest := get_tree().get_first_node_in_group("rest_controller")
		if rest != null and bool(rest.get("inn_room_paid")):
			return prompt + " (room paid)"
		return "%s (%d gold/night)" % [prompt, rent]
	return prompt


func interact(player: Node3D) -> void:
	match action:
		"door":
			var rest := get_tree().get_first_node_in_group(
				"rest_controller")
			if rest != null:
				rest.fade_teleport(player, destination,
					destination_yaw)
		"bed":
			var rest := get_tree().get_first_node_in_group(
				"rest_controller")
			if rest != null:
				rest.sleep_in_bed(player, bed_id, rent)
		"home_chest", "home_rack":
			var home := get_tree().get_first_node_in_group("player_home")
			if home != null:
				if action == "home_chest" and home.has_method("open_chest"):
					home.open_chest()
				elif action == "home_rack" \
						and home.has_method("inspect_rack"):
					home.inspect_rack()
		"menu":
			var menu := get_tree().get_first_node_in_group(
				"tavern_menu")
			if menu != null and menu.has_method("open"):
				menu.open(line if line != "" else "Barkeep")
		_:
			var hud := get_tree().get_first_node_in_group("hud")
			if hud != null and hud.has_method("show_toast"):
				hud.show_toast(line if line != "" else prompt)
			AudioManager.play_sfx("dialogue_blip", -9.0)
