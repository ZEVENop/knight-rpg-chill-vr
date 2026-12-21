extends SceneTree
## Probe: load every v0.4.0 model, print AABB + animations.

const PATHS: Array = [
	"res://assets/models/monsters/Orc.gltf",
	"res://assets/models/monsters/Orc_Skull.gltf",
	"res://assets/models/monsters/BlueDemon.gltf",
	"res://assets/models/monsters/MushroomKing.gltf",
	"res://assets/models/monsters/Cactoro.gltf",
	"res://assets/models/monsters/Yeti.gltf",
	"res://assets/models/monsters/Flying_Demon.gltf",
	"res://assets/models/monsters/Flying_Ghost_Skull.gltf",
	"res://assets/models/bone_golem/Bone_Golem.obj",
	"res://assets/models/wolf/wolf_model.fbx",
	"res://assets/models/wolf/wolf_walking.fbx",
	"res://assets/models/castle/castle_001.fbx",
	"res://assets/models/swords/sword_06.obj",
	"res://assets/models/swords/sword_11.obj",
	"res://assets/models/mushrooms/mushroom_08.obj",
]


func _init() -> void:
	for path in PATHS:
		var res: Resource = load(path)
		if res == null:
			print("MODEL_FAIL ", path)
			continue
		var node: Node = null
		if res is PackedScene:
			node = (res as PackedScene).instantiate()
		elif res is Mesh:
			var mi := MeshInstance3D.new()
			mi.mesh = res
			node = mi
		if node == null:
			print("MODEL_ODD ", path, " ", res.get_class())
			continue
		root.add_child(node)
		var aabb := AABB()
		var first := true
		var meshes := 0
		var anims: Array = []
		var stack: Array = [node]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
			if n is MeshInstance3D:
				meshes += 1
				var mi := n as MeshInstance3D
				var local := mi.get_aabb()
				var xf := mi.global_transform
				var world := xf * local
				if first:
					aabb = world
					first = false
				else:
					aabb = aabb.merge(world)
			if n is AnimationPlayer:
				anims = (n as AnimationPlayer).get_animation_list()
		print("MODEL_OK ", path.get_file(), " meshes=", meshes,
			" aabb_pos=", aabb.position, " aabb_size=", aabb.size,
			" anims=", anims)
		node.queue_free()
	quit()
