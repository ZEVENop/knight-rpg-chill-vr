extends SceneTree
## Enumerate decorative slope meshes overlapping playable flat areas.
const ZONES := [
	["emberford", Vector2(0, 150), 24.0], ["willowmere", Vector2(-27, 82), 19.0],
	["mushroom", Vector2(48, 88), 15.0], ["stonepeak", Vector2(-58, 18), 21.0],
	["capital", Vector2(-8, 4), 30.0], ["fortress", Vector2(0, -80), 16.0],
	["dungeon", Vector2(30, -92), 18.0], ["castle_approach", Vector2(-30, -111), 14.0],
]
const KEYS := ["Mountain", "Hill", "Cliff", "Plateau", "Boulder", "CaveCliff", "NorthRim", "SouthRim"]

func _initialize() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main = scene.instantiate()
	root.add_child(main)
	await process_frame
	await physics_frame
	var stack: Array = [main]
	var hits := 0
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		var match_key := false
		for k in KEYS:
			if String(mi.name).begins_with(k):
				match_key = true
		if not match_key:
			continue
		var aabb: AABB = mi.global_transform * mi.get_aabb()
		if aabb.end.y < 0.15:
			continue
		for z in ZONES:
			var center: Vector2 = z[1]
			var r: float = z[2]
			var cx := clampf(center.x, aabb.position.x, aabb.end.x)
			var cz := clampf(center.y, aabb.position.z, aabb.end.z)
			if Vector2(cx, cz).distance_to(center) < r:
				hits += 1
				print("OVERLAP ", z[0], " ", mi.name, " aabb_pos=", aabb.position,
					" aabb_end=", aabb.end, " path=", mi.get_path())
	print("TOTAL_OVERLAPS=", hits)
	quit(0)
