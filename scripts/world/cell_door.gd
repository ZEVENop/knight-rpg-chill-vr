extends StaticBody3D
## CellDoor — Princess Elia's dungeon cell. Locked until the player
## carries the Dungeon Key (dropped by a Skeleton Knight).

var _opened: bool = false


func get_interact_prompt() -> String:
	if _opened:
		return "Cell door (open)"
	return "Unlock Elia's cell (needs Dungeon Key)" \
		if ProgressManager.item_count("dungeon_key") > 0 \
		else "Locked cell — find the Dungeon Key"


func interact(_player: Node3D) -> void:
	if _opened:
		return
	if ProgressManager.item_count("dungeon_key") <= 0:
		AudioManager.play_sfx("shop_error", -6.0)
		ProgressManager.toast_requested.emit(
			"Locked! Defeat a Skeleton Knight for the Dungeon Key.")
		return
	ProgressManager.add_item("dungeon_key", -1)
	_opened = true
	AudioManager.play_sfx("cell_unlock", -4.0)
	ProgressManager.toast_requested.emit("Cell unlocked! Talk to Princess Elia.")
	var tween := create_tween()
	tween.tween_property(self, "rotation:y", rotation.y - deg_to_rad(105), 0.9)
	tween.tween_callback(func() -> void:
		for child in get_children():
			if child is CollisionShape3D:
				(child as CollisionShape3D).disabled = true)


func is_open() -> bool:
	return _opened
