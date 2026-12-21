extends SceneTree

func _initialize() -> void:
	var ps := load("res://assets/models/world/animals/Horse.fbx") as PackedScene
	print("packed=", ps)
	if ps != null:
		var inst := ps.instantiate()
		root.add_child(inst)
		_dump(inst, 0)
	quit(0)

func _dump(n: Node, d: int) -> void:
	var extra := ""
	if n is MeshInstance3D:
		extra = " aabb=" + str((n as MeshInstance3D).get_aabb())
	if n is AnimationPlayer:
		extra = " anims=" + str((n as AnimationPlayer).get_animation_list())
	if n is Skeleton3D:
		extra = " bones=" + str((n as Skeleton3D).get_bone_count())
	print("  ".repeat(d), n.name, " <", n.get_class(), ">", extra)
	for c in n.get_children():
		_dump(c, d + 1)
