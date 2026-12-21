extends Area3D
## StarShard — collectible for the Star Shards side mission.
## Only collectible while that mission is active, so wandering into
## one early (or in Chill Mode) never breaks the mission.

var shard_id: String = ""


func _ready() -> void:
	add_to_group("star_shards")
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group("player") or not visible:
		return
	if not QuestManager.is_active("star_shards"):
		return
	if GameState.get_flag(shard_id):
		return
	GameState.set_flag(shard_id, true)
	visible = false
	QuestManager.add_progress("star_shards", 1)
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast("Star shard collected! (%d/5)"
			% QuestManager.get_progress("star_shards"))
