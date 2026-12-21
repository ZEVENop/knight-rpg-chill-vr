class_name ModelLibrary
extends RefCounted
## ModelLibrary — v0.4.0 imported 3D models (assets/models/).
##
## One spawn path for every imported model so scale, grounding,
## shadows and visibility ranges stay consistent and phone-safe:
##  * scaled to a target height (or length for swords),
##  * inner model offset so its AABB min-Y sits at local y=0
##    (feet/base flush — nothing sinks, nothing floats) and its
##    XZ centre sits at the holder origin,
##  * cast_shadow OFF unless explicitly requested (small decor
##    never pays shadow cost),
##  * visibility_range_end set per instance (default 62 m),
##  * first matching AnimationPlayer clip looped (Walk/Idle/…).
##
## spawn() returns null when the resource is missing/broken so
## callers keep their procedural fallback visuals. Loaded/failed
## ids are counted for probes and the Credits screen.
##
## Sources (see assets/models/CREDITS_AND_LICENSES.txt):
##  monsters/*.gltf  Quaternius Ultimate Monsters (CC0), animated
##  bone_golem/*.obj Mophs Bone Golem (CC-BY 3.0)
##  wolf/*.fbx       Prjsj8guge Wolf Mutant (CC-BY), Mixamo anim
##  castle/*.fbx     unForastero Medieval Castle/Manor (CC0);
##                   its PBR textures were not in the bundle, so
##                   callers tint it stone-grey.
##  swords/*.obj     Lamoot Low-poly Swords (CC-BY), converted
##                   from .blend via assimp (01-05/09 sheaths,
##                   06 Sword, 07 Aztec, 08 Dha, 10 Falcata,
##                   11 Sword 2, 12 Weird Sword).
##  mushrooms/*.obj  Clint Bellanger Low-Poly Mushrooms (CC-BY),
##                   converted from .blend via assimp.
##  source_blend/    PSX Skeleton (LonesomeDucky, CC-BY 4.0) and
##                   Undead Male (TiZiana, CC-BY 3.0) shipped as
##                   .blend only; no Blender on the build box and
##                   assimp cannot parse them, so they are archived
##                   there (.gdignore) and the game uses the
##                   procedural skeleton + Orc_Skull/Ghost_Skull
##                   glTF stand-ins until converted to glTF.

const MODELS: Dictionary = {
	"orc": "res://assets/models/monsters/Orc.gltf",
	"orc_skull": "res://assets/models/monsters/Orc_Skull.gltf",
	"blue_demon": "res://assets/models/monsters/BlueDemon.gltf",
	"mushroom_king": "res://assets/models/monsters/MushroomKing.gltf",
	"cactoro": "res://assets/models/monsters/Cactoro.gltf",
	"yeti": "res://assets/models/monsters/Yeti.gltf",
	"flying_demon": "res://assets/models/monsters/Flying_Demon.gltf",
	"ghost_skull": "res://assets/models/monsters/Flying_Ghost_Skull.gltf",
	"bone_golem": "res://assets/models/bone_golem/Bone_Golem.obj",
	"wolf": "res://assets/models/wolf/wolf_walking.fbx",
	"wolf_static": "res://assets/models/wolf/wolf_model.fbx",
	"castle": "res://assets/models/castle/castle_001.fbx",
	"sword_06": "res://assets/models/swords/sword_06.obj",
	"sword_07": "res://assets/models/swords/sword_07.obj",
	"sword_08": "res://assets/models/swords/sword_08.obj",
	"sword_10": "res://assets/models/swords/sword_10.obj",
	"sword_11": "res://assets/models/swords/sword_11.obj",
	"sword_12": "res://assets/models/swords/sword_12.obj",
	"sheath_01": "res://assets/models/swords/sword_01.obj",
	"mushroom_01": "res://assets/models/mushrooms/mushroom_01.obj",
	"mushroom_02": "res://assets/models/mushrooms/mushroom_02.obj",
	"mushroom_03": "res://assets/models/mushrooms/mushroom_03.obj",
	"mushroom_04": "res://assets/models/mushrooms/mushroom_04.obj",
	"mushroom_05": "res://assets/models/mushrooms/mushroom_05.obj",
	"mushroom_06": "res://assets/models/mushrooms/mushroom_06.obj",
	"mushroom_07": "res://assets/models/mushrooms/mushroom_07.obj",
	"mushroom_08": "res://assets/models/mushrooms/mushroom_08.obj",
	"mushroom_09": "res://assets/models/mushrooms/mushroom_09.obj",
}

static var _cache: Dictionary = {}
static var loaded_ids: Dictionary = {}
static var failed_ids: Dictionary = {}
static var spawn_count: int = 0


static func reset_stats() -> void:
	loaded_ids.clear()
	failed_ids.clear()
	spawn_count = 0


static func loaded_count() -> int:
	return loaded_ids.size()


## Load (cached) the PackedScene/Mesh for an id, or null.
static func resource_for(model_id: String) -> Resource:
	if _cache.has(model_id):
		return _cache[model_id]
	var path := String(MODELS.get(model_id, ""))
	var res: Resource = null
	if path != "" and ResourceLoader.exists(path):
		res = load(path)
	if res == null:
		failed_ids[model_id] = true
		push_warning("ModelLibrary: cannot load '%s' (%s)" % [model_id, path])
	else:
		loaded_ids[model_id] = true
	_cache[model_id] = res
	return res


## AABB of a node subtree in the subtree root's local space,
## computed from local transforms (works before entering tree,
## unlike global_transform). Skeleton rest-pose AABBs from the
## importer are used as-is; that is what grounding needs.
static func local_aabb(root: Node) -> AABB:
	var result := AABB()
	var first := true
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var entry: Array = stack.pop_back()
		var node: Node = entry[0]
		var xf: Transform3D = entry[1]
		if node is Node3D and node != root:
			xf = xf * (node as Node3D).transform
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null:
				var box: AABB = xf * mi.get_aabb()
				if first:
					result = box
					first = false
				else:
					result = result.merge(box)
		for child in node.get_children():
			stack.append([child, xf])
	return result


## Spawn a model under `parent`. opts:
##   anim: Array of preferred clip names (first match loops)
##   anim_speed: float playback scale
##   tint: Color material_override tint (alpha<1 ignored unless
##         tint_alpha true) — for wolf/castle recolouring
##   shadow: bool cast shadows (default false)
##   vis_range: float visibility_range_end (default 62, 0 = none)
##   scale_mode: "height" (default) | "length" (max dimension)
##   ground: bool min-Y at holder y=0 + XZ centred (default true)
##   yaw: extra Y rotation applied to the inner model
## Returns the holder Node3D, or null on load failure (caller
## keeps procedural visuals).
static func spawn(parent: Node, model_id: String, pos: Vector3,
		target_size: float, yaw: float = 0.0,
		opts: Dictionary = {}) -> Node3D:
	var res := resource_for(model_id)
	if res == null or parent == null:
		return null
	var inner: Node = null
	if res is PackedScene:
		inner = (res as PackedScene).instantiate()
	elif res is Mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = res
		inner = mi
	if inner == null:
		failed_ids[model_id] = true
		return null
	var holder := Node3D.new()
	holder.name = "Model_" + model_id
	holder.position = pos
	holder.rotation.y = yaw
	parent.add_child(holder)
	holder.add_child(inner)
	var aabb := local_aabb(inner)
	var size := aabb.size
	var basis_size := size.y
	if String(opts.get("scale_mode", "height")) == "length":
		basis_size = maxf(size.x, maxf(size.y, size.z))
	var scale_factor := 1.0
	if basis_size > 0.0001 and target_size > 0.0:
		scale_factor = target_size / basis_size
	if inner is Node3D:
		var inner3d := inner as Node3D
		inner3d.scale = Vector3.ONE * scale_factor
		inner3d.rotation.y = float(opts.get("yaw", 0.0))
		if bool(opts.get("ground", true)):
			# Rotate the AABB centre offset by the inner yaw so
			# grounding/centring survives re-facing the model.
			var centre := aabb.get_center()
			var offset := Vector3(-centre.x, -aabb.position.y, -centre.z)
			offset = offset.rotated(Vector3.UP,
				float(opts.get("yaw", 0.0)))
			inner3d.position = offset * scale_factor
	holder.set_meta("model_id", model_id)
	holder.set_meta("model_scale", scale_factor)
	holder.set_meta("model_aabb_size", size * scale_factor)
	_apply_perf_and_tint(inner, opts)
	_play_animation(inner, opts)
	spawn_count += 1
	return holder


static func _apply_perf_and_tint(root: Node, opts: Dictionary) -> void:
	var vis := float(opts.get("vis_range", 62.0))
	var shadow := bool(opts.get("shadow", false))
	var tint: Color = opts.get("tint", Color(0, 0, 0, 0))
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON \
				if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if vis > 0.0:
				mi.visibility_range_end = vis
				mi.visibility_range_end_margin = 8.0
			if tint.a > 0.0:
				var mat := StandardMaterial3D.new()
				mat.albedo_color = tint
				mat.roughness = 0.85
				mi.material_override = mat


static func _play_animation(root: Node, opts: Dictionary) -> void:
	var wanted: Array = opts.get("anim", ["Walk", "Idle", "Flying_Idle",
		"mixamo_com"])
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		if node is AnimationPlayer:
			var player := node as AnimationPlayer
			var clips := player.get_animation_list()
			for clip_name in wanted:
				if clip_name in clips:
					var anim := player.get_animation(clip_name)
					if anim != null:
						anim.loop_mode = Animation.LOOP_LINEAR
					player.speed_scale = float(opts.get("anim_speed", 1.0))
					player.play(clip_name)
					return
			if not clips.is_empty():
				player.play(clips[0])
			return
