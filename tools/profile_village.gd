extends SceneTree
func _initialize() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var counts := {}
	var stack: Array = [main]
	while not stack.is_empty():
		var n = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		if n is MeshInstance3D or n is MultiMeshInstance3D:
			var p = (n as Node3D).global_position
			if Vector2(p.x, p.z - 150.0).length() > 75.0: continue
			var key = String(n.name).rstrip("0123456789")
			counts[key] = int(counts.get(key, 0)) + 1
	var keys = counts.keys()
	keys.sort_custom(func(a, b): return counts[a] > counts[b])
	for k in keys.slice(0, 35): print(counts[k], " ", k)
	print("PROFILE_DONE")
	quit(0)
