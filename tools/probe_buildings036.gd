extends SceneTree

func _initialize() -> void:
	await process_frame
	var main_scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame
	await physics_frame
	var counts := {}
	var total := 0
	var stack: Array = [main_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		total += 1
		var nm := String(n.name)
		if "House" in nm or "Stall" in nm or "Foundation" in nm:
			counts[nm] = int(counts.get(nm, 0)) + 1
		for c in n.get_children():
			stack.append(c)
	print("TOTAL ", total)
	for k in counts.keys():
		print("NAME ", k, " ", counts[k])
	quit()
