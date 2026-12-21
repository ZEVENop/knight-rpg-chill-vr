class_name HeroModels
extends RefCounted
## HeroModels — CC0 GLB hero classes (v0.4.4).
## Static single-mesh GLBs (no skeleton/animation in the pack), so
## Locomotion adds bob/lean/roll sway on the root. Models are
## normalised ~1.9 m tall centred on the origin; we scale to the
## class height and ground them at Y=0 facing -Z.

const PATHS := {
	"knight": "res://assets/models/heroes/knight__medieval-knight-character.glb",
	"knight_alt": "res://assets/models/heroes/knight_alt__armored-skeleton-knight.glb",
	"mage": "res://assets/models/heroes/wizard__hooded-wizard-robe.glb",
	"mage_apprentice": "res://assets/models/heroes/wizard__wizard-apprentice-character.glb",
	"elf": "res://assets/models/heroes/elf_archer__elf-archer-character.glb",
	"dwarf": "res://assets/models/heroes/dwarf__fantasy-dwarf-king.glb",
	"dwarf_alt": "res://assets/models/heroes/dwarf__low-poly-dwarf.glb",
	"war_axe": "res://assets/models/heroes/war_axe__double-bladed-war-axe.glb",
}
const HEIGHTS := {
	"knight": 1.82, "knight_alt": 1.82, "mage": 1.78,
	"mage_apprentice": 1.68, "elf": 1.80, "dwarf": 1.38,
	"dwarf_alt": 1.32,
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
		_:
			return "knight"


## Build the GLB hero under parent; null when the asset is missing
## (caller falls back to the procedural model, clone stays runnable).
static func build(class_id: String, parent: Node,
		opts: Dictionary = {}) -> Node3D:
	var key := _key_for(class_id, opts)
	var scene := _scene(key)
	if scene == null:
		return null
	var root := Node3D.new()
	root.name = "Visuals"
	root.set_meta("hero_glb", key)
	root.scale = Vector3.ONE * float(opts.get("scale", 1.0))
	parent.add_child(root)
	var height := float(HEIGHTS.get(key, 1.8))
	var inner := scene.instantiate() as Node3D
	inner.name = "HeroGLB"
	# Source mesh spans y -0.96..0.95 (height ~1.91, centred).
	var s := height / 1.91
	inner.scale = Vector3.ONE * s
	inner.position = Vector3(0, height * 0.5, 0)
	inner.rotation.y = PI # pack models face +Z; game faces -Z
	root.add_child(inner)
	_tune(inner)
	if key in ["dwarf", "dwarf_alt"]:
		_attach_axe(root)
	# Compatibility anchors: sheathe/locomotion look for arm and
	# weapon nodes. GLB mesh already carries its weapon/shield,
	# so these are empty pivots at hand height.
	for def in [["ArmR", Vector3(0.42, 1.42, 0)],
			["ArmL", Vector3(-0.42, 1.42, 0)],
			["RightHand", Vector3(0.48, 0.95, -0.05)],
			["LeftHand", Vector3(-0.48, 0.95, -0.05)]]:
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


static func _attach_axe(root: Node3D) -> void:
	var scene := _scene("war_axe")
	if scene == null:
		return
	var axe := scene.instantiate() as Node3D
	axe.name = "WarAxeGLB"
	# Axe mesh is ~1.91 tall centred; scale to a 0.95 m war axe
	# held at the dwarf's right side, blade up.
	axe.scale = Vector3.ONE * 0.5
	axe.position = Vector3(0.5, 0.85, -0.08)
	axe.rotation = Vector3(deg_to_rad(-8), deg_to_rad(90), deg_to_rad(-14))
	root.add_child(axe)
	_tune(axe)


static func _tune(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.visibility_range_end = 90.0
		mi.visibility_range_end_margin = 12.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_tune(child)
