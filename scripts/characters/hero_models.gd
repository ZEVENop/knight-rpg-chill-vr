class_name HeroModels
extends RefCounted
## HeroModels — rigged CC0 KayKit heroes (v0.4.6).
## Knight/Mage/Rogue_Hooded(Elf)/Barbarian(Dwarf) + Skeleton
## variants, full Skeleton3D + 76 baked animations driven by
## RiggedAnimator via the shared Locomotion pass. Replaces the
## static GLB heroes (sliding feet / frozen swings / 780 MB).
## Albedo darkened toward the gritty dark-fantasy palette;
## soft blob shadow disc (no baked stand disk).

const PATHS := {
	"knight": "res://assets/models/rigged/Knight.glb",
	"mage": "res://assets/models/rigged/Mage.glb",
	"mage_apprentice": "res://assets/models/rigged/Mage.glb",
	"elf": "res://assets/models/rigged/Rogue_Hooded.glb",
	"dwarf": "res://assets/models/rigged/Barbarian.glb",
	"skeleton": "res://assets/models/rigged/Skeleton_Warrior.glb",
	"skeleton_mage": "res://assets/models/rigged/Skeleton_Mage.glb",
	"skeleton_rogue": "res://assets/models/rigged/Skeleton_Rogue.glb",
	"skeleton_minion": "res://assets/models/rigged/Skeleton_Minion.glb",
}
const HEIGHTS := {
	"knight": 1.82, "mage": 1.78, "mage_apprentice": 1.66,
	"elf": 1.80, "dwarf": 1.45, "skeleton": 1.80,
	"skeleton_mage": 1.78, "skeleton_rogue": 1.78,
	"skeleton_minion": 1.62,
}
## KayKit mesh height (feet y=0 to head top ~2.31).
const SOURCE_HEIGHT := 2.31
## Bone-attachment props to KEEP per key; all other weapon /
## shield / mug variants in the GLB are hidden.
const KEEP_PROPS := {
	"knight": ["1H_Sword", "Round_Shield", "Knight_Helmet",
		"Knight_Cape"],
	"mage": ["2H_Staff", "Mage_Hat", "Mage_Cape"],
	"mage_apprentice": ["1H_Wand", "Spellbook", "Mage_Cape"],
	"elf": ["1H_Crossbow", "Rogue_Cape"],
	"dwarf": ["2H_Axe", "Barbarian_Hat", "Barbarian_Cape"],
	"skeleton": ["Skeleton_Warrior_Helmet"],
}
static var _cache: Dictionary = {}


static func _scene(key: String) -> PackedScene:
	if _cache.has(key):
		return _cache[key]
	var path: String = PATHS.get(key, "")
	var scene: PackedScene = null
	if path != "" and ResourceLoader.exists(path):
		scene = load(path) as PackedScene
	_cache[key] = scene
	return scene


static func available(class_id: String) -> bool:
	return _scene(_key_for(class_id, {})) != null


static func _key_for(class_id: String, opts: Dictionary) -> String:
	var variant := String(opts.get("hero_variant", ""))
	if variant != "" and PATHS.has(variant):
		return variant
	match class_id:
		"mage", "healer":
			return "mage"
		"elf":
			return "elf"
		"dwarf":
			return "dwarf"
		"skeleton", "skeleton_mage", "skeleton_rogue", \
				"skeleton_minion":
			return class_id
		_:
			return "knight"


## Build the rigged hero under parent; null when asset missing
## (caller falls back to procedural, clone stays runnable).
static func build(class_id: String, parent: Node,
		opts: Dictionary = {}) -> Node3D:
	var key := _key_for(class_id, opts)
	var scene := _scene(key)
	if scene == null:
		return null
	var root := Node3D.new()
	root.name = "Visuals"
	root.set_meta("hero_glb", key)
	root.set_meta("rigged", true)
	root.scale = Vector3.ONE * float(opts.get("scale", 1.0))
	parent.add_child(root)
	var height := float(HEIGHTS.get(key, 1.8))
	var inner := scene.instantiate() as Node3D
	inner.name = "RiggedGLB"
	var s := height / SOURCE_HEIGHT
	inner.scale = Vector3.ONE * s
	inner.position = Vector3.ZERO # feet already at y=0
	# KayKit faces +Z; game faces -Z.
	inner.rotation.y = PI
	root.add_child(inner)
	_tune(inner, key)
	# Animation driver (Locomotion feeds it each frame).
	var ap := inner.find_child("AnimationPlayer", true, false) \
		as AnimationPlayer
	if ap != null:
		var animator := RiggedAnimator.new()
		animator.name = "RiggedAnimator"
		root.add_child(animator)
		animator.setup(ap, key)
	# Soft blob shadow (contact grounding, all tiers).
	var blob := MeshInstance3D.new()
	blob.name = "BlobShadow"
	var disc := CylinderMesh.new()
	disc.top_radius = 0.42
	disc.bottom_radius = 0.42
	disc.height = 0.02
	disc.radial_segments = 20
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.albedo_color = Color(0, 0, 0, 0.38)
	disc.material = bmat
	blob.mesh = disc
	blob.position = Vector3(0, 0.015, 0)
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blob.add_to_group("contact_shadows")
	root.add_child(blob)
	# Compatibility anchors for sheathe/locomotion lookups.
	for def in [["ArmR", Vector3(0.42, 1.42, 0)],
			["ArmL", Vector3(-0.42, 1.42, 0)],
			["RightHand", Vector3(0.48, 0.95, -0.05)],
			["LeftHand", Vector3(-0.48, 0.95, -0.05)],
			["LegL", Vector3(0.16, 0.92, 0)],
			["LegR", Vector3(-0.16, 0.92, 0)]]:
		var anchor := Node3D.new()
		anchor.name = def[0]
		anchor.position = def[1]
		root.add_child(anchor)
	var sword := Node3D.new()
	sword.name = {"mage": "Staff", "elf": "Bow",
		"dwarf": "Axe"}.get(class_id, "Sword")
	root.get_node("ArmR").add_child(sword)
	var shield := Node3D.new()
	shield.name = "Shield"
	root.get_node("ArmL").add_child(shield)
	return root


static func _tune(node: Node, key: String) -> void:
	var keep: Array = KEEP_PROPS.get(key, [])
	if node is BoneAttachment3D and not keep.is_empty() \
			and String(node.name) not in keep:
		(node as Node3D).visible = false
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.visibility_range_end = 55.0
		mi.visibility_range_end_margin = 10.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Darken/desaturate albedo toward dark fantasy.
		if mi.mesh != null:
			for surf in mi.mesh.get_surface_count():
				var mat := mi.get_surface_override_material(surf)
				if mat == null:
					mat = mi.mesh.surface_get_material(surf)
				if mat is StandardMaterial3D:
					var dup := (mat as StandardMaterial3D).duplicate() \
						as StandardMaterial3D
					var c := dup.albedo_color
					var grey := (c.r + c.g + c.b) / 3.0
					dup.albedo_color = Color(
						lerpf(c.r, grey, 0.30) * 0.58,
						lerpf(c.g, grey, 0.30) * 0.58,
						lerpf(c.b, grey, 0.30) * 0.64, c.a)
					dup.roughness = 0.92
					mi.set_surface_override_material(surf, dup)
	for child in node.get_children():
		_tune(child, key)
