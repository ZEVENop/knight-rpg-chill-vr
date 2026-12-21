class_name HorseModel
extends Node3D
## HorseModel — the ONE clean animated Horse.fbx visual (v0.4.1).
##
## Replaces the procedural sphere/tube horse everywhere it was
## duplicated (player mount, caravan, patrol rider): the old
## procedural body overlapping a second horse read as a
## two-headed balloon horse in playtest screenshots. The FBX
## ships Idle/WalkSlow/Walk/Run clips on a 39-bone skeleton;
## set_speed() picks the clip by gait speed. Falls back to the
## procedural build only if the FBX fails to load.

const HORSE_PATH := "res://assets/models/world/animals/Horse.fbx"

var _anim: AnimationPlayer
var _current: String = ""
var _speed: float = 0.0
var gait_phase: float = 0.0


## Build a fitted horse under parent. target_h = total height
## (ears included) in metres; feet land exactly on parent Y=0,
## facing -Z like every other actor. Returns the HorseModel.
static func build(parent: Node, target_h: float = 1.95,
		with_saddle: bool = false) -> HorseModel:
	var model := HorseModel.new()
	model.name = "Body"
	parent.add_child(model)
	model._build(target_h, with_saddle)
	return model


func _build(target_h: float, with_saddle: bool) -> void:
	var packed := load(HORSE_PATH) as PackedScene
	if packed == null:
		# Fallback: procedural horse (never two horses at once).
		var fallback := CharacterVisuals.build_horse(self)
		fallback.name = "ProceduralFallback"
		return
	var inst := packed.instantiate() as Node3D
	inst.name = "HorseFBX"
	# FBX forward is +Z; actors face -Z.
	inst.rotation.y = PI
	add_child(inst)
	# Fit: measure the skinned mesh AABB in holder space.
	var aabb := _measure(inst)
	if aabb.size.y > 0.001:
		var s := target_h / aabb.size.y
		inst.scale = Vector3.ONE * s
		var centre := aabb.get_center()
		inst.position = Vector3(-centre.x * s,
			-aabb.position.y * s, -centre.z * s)
	_anim = _find_anim(inst)
	if _anim != null:
		# Loop every gait clip (FBX imports default to one-shot).
		for anim_name in _anim.get_animation_list():
			var anim := _anim.get_animation(anim_name)
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR
		_play("Idle", 1.0)
	if with_saddle:
		_add_saddle(target_h)


func _measure(root_node: Node3D) -> AABB:
	var result := AABB()
	var first := true
	var stack: Array = [root_node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is MeshInstance3D:
			var mi := current as MeshInstance3D
			var rel := global_transform.affine_inverse() \
				* mi.global_transform
			var box := mi.get_aabb()
			for i in 8:
				var corner := box.position + Vector3(
					box.size.x if i & 1 else 0.0,
					box.size.y if i & 2 else 0.0,
					box.size.z if i & 4 else 0.0)
				var p := rel * corner
				if first:
					result = AABB(p, Vector3.ZERO)
					first = false
				else:
					result = result.expand(p)
		for child in current.get_children():
			stack.append(child)
	return result


func _find_anim(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found := _find_anim(child)
		if found != null:
			return found
	return null


func _add_saddle(target_h: float) -> void:
	# Blanket + seat on the back (back line ~0.78 of height).
	var blanket := MeshInstance3D.new()
	blanket.name = "SaddleBlanket"
	var blanket_mesh := BoxMesh.new()
	blanket_mesh.size = Vector3(0.78, 0.07, 0.95)
	var blanket_mat := StandardMaterial3D.new()
	blanket_mat.albedo_color = Color(0.42, 0.14, 0.16)
	blanket_mat.roughness = 0.95
	blanket_mesh.material = blanket_mat
	blanket.mesh = blanket_mesh
	blanket.position = Vector3(0, target_h * 0.775, 0.08)
	add_child(blanket)
	var seat := MeshInstance3D.new()
	seat.name = "SaddleSeat"
	var seat_mesh := BoxMesh.new()
	seat_mesh.size = Vector3(0.5, 0.12, 0.62)
	var seat_mat := StandardMaterial3D.new()
	seat_mat.albedo_color = Color(0.3, 0.19, 0.11)
	seat_mat.roughness = 0.85
	seat_mesh.material = seat_mat
	seat.mesh = seat_mesh
	seat.position = Vector3(0, target_h * 0.815, 0.08)
	add_child(seat)


## Gait by signed forward speed (m/s). Clip rate scales with
## speed so hooves roughly plant instead of skating.
func set_speed(speed: float) -> void:
	_speed = speed
	if _anim == null:
		return
	var abs_speed := absf(speed)
	if abs_speed < 0.25:
		_play("Idle", 1.0)
	elif abs_speed < 2.6:
		_play("WalkSlow", clampf(abs_speed / 1.8, 0.7, 1.5))
	elif abs_speed < 6.5:
		_play("Walk", clampf(abs_speed / 3.6, 0.8, 1.8))
	else:
		_play("Run", clampf(abs_speed / 8.5, 0.85, 1.35))
	if speed < -0.25:
		_anim.speed_scale = -absf(_anim.speed_scale)


func _play(clip: String, rate: float) -> void:
	if _anim == null:
		return
	var full := "Armature|" + clip
	if not _anim.has_animation(full):
		full = clip
	if not _anim.has_animation(full):
		return
	if _current != full or not _anim.is_playing():
		_anim.play(full, 0.25)
		_current = full
	_anim.speed_scale = rate


func _process(delta: float) -> void:
	# Phase for rider bounce sync (approx stride frequency).
	gait_phase = fmod(gait_phase + delta * (1.6 + absf(_speed) * 0.55),
		TAU)
