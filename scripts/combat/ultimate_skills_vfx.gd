class_name UltimateSkillsVFX
extends Node
## Ready-to-use Godot 4 Ultimate Skills VFX & AoE controller for KNIGHTBOUND.
## Works identically in FPP, TPP, and VR/OpenXR.
## Usage:
##   UltimateSkillsVFX.mage_arcane_explosion(self, target_pos, 180.0)
##   UltimateSkillsVFX.archer_arrow_rain(self, target_pos, 45.0, 28)
##   UltimateSkillsVFX.dwarf_earthshaker(self, player_pos, 160.0)
##   UltimateSkillsVFX.knight_divine_golden_slash(self, origin, forward_dir, 999.0)

static func _emit_shockwave_ring(parent: Node, pos: Vector3, color: Color, end_radius: float, duration: float = 1.0) -> void:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.65
	torus.outer_radius = 1.0
	torus.rings = 24
	torus.ring_segments = 12
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 8.0
	torus.material = mat
	mi.mesh = torus
	parent.add_child(mi)
	mi.global_position = pos + Vector3(0, 0.25, 0)
	mi.scale = Vector3(0.4, 0.25, 0.4)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(end_radius, 0.45, end_radius), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, duration)
	tw.chain().tween_callback(mi.queue_free)

## Tall unshaded light pillar so ultimates read in daylight.
static func _emit_beam(parent: Node, pos: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.6
	cyl.bottom_radius = 2.6
	cyl.height = 16.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 6.0
	cyl.material = mat
	mi.mesh = cyl
	parent.add_child(mi)
	mi.global_position = pos + Vector3(0, 8.0, 0)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(1.8, 1.0, 1.8), 0.9)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.9)
	tw.chain().tween_callback(mi.queue_free)


static func _damage_enemies_in_radius(tree: SceneTree, center: Vector3, radius: float, damage: float, knockback: float = 8.0) -> int:
	var hits := 0
	for enemy in tree.get_nodes_in_group("enemies") \
			+ tree.get_nodes_in_group("boss"):
		if not is_instance_valid(enemy) or not (enemy is Node3D):
			continue
		var d := (enemy as Node3D).global_position.distance_to(center)
		if d <= radius:
			if enemy.has_method("take_damage"):
				# Bosses take massive burst, never a one-shot.
				var dealt := minf(damage, 380.0) \
					if enemy.is_in_group("boss") else damage
				enemy.call("take_damage", dealt)
			if enemy is CharacterBody3D and knockback > 0.0:
				var dir := ((enemy as Node3D).global_position - center).normalized()
				dir.y = 0.35
				(enemy as CharacterBody3D).velocity += dir * knockback
			hits += 1
	return hits

static func _micro_hitstop(tree: SceneTree, seconds: float = 0.045) -> void:
	Engine.time_scale = 0.15
	await tree.create_timer(seconds, true, false, true).timeout
	Engine.time_scale = 1.0

## 1. MAGE — ARCANE EXPLOSION (Massive fiery/purple shockwave + core sphere + embers)
static func mage_arcane_explosion(caller: Node, target_pos: Vector3, damage: float = 180.0, radius: float = 7.5) -> void:
	var root: Node = caller.get_tree().current_scene
	if root == null:
		root = caller.get_tree().root
	var sphere := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.45, 0.1, 0.95)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.38, 0.05)
	mat.emission_energy_multiplier = 6.0
	sm.material = mat
	sphere.mesh = sm
	root.add_child(sphere)
	sphere.global_position = target_pos + Vector3(0, 1.0, 0)
	sphere.scale = Vector3.ONE * 0.6
	var tw := sphere.create_tween()
	tw.set_parallel(true)
	tw.tween_property(sphere, "scale", Vector3.ONE * radius, 0.75).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.95)
	tw.chain().tween_callback(sphere.queue_free)

	_emit_shockwave_ring(root, target_pos, Color(1.0, 0.35, 0.95, 0.95), radius * 1.15, 1.1)
	_emit_beam(root, target_pos, Color(1.0, 0.6, 0.15, 0.9))
	_emit_shockwave_ring(root, target_pos, Color(1.0, 0.72, 0.2, 0.95), radius * 0.85, 0.85)

	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.55, 0.2)
	flash.light_energy = 10.0
	flash.omni_range = radius * 2.5
	flash.shadow_enabled = false
	root.add_child(flash)
	flash.global_position = target_pos + Vector3(0, 2.2, 0)
	var ltw := flash.create_tween()
	ltw.tween_property(flash, "light_energy", 0.0, 1.0)
	ltw.tween_callback(flash.queue_free)

	_damage_enemies_in_radius(caller.get_tree(), target_pos, radius, damage, 12.0)
	_micro_hitstop(caller.get_tree(), 0.045)

## 2. ELF ARCHER — ARROW RAIN (28 glowing arrows raining onto aimed zone)
static func archer_arrow_rain(caller: Node, target_pos: Vector3, per_arrow_dmg: float = 40.0, count: int = 28) -> void:
	var root: Node = caller.get_tree().current_scene
	if root == null:
		root = caller.get_tree().root
	_emit_shockwave_ring(root, target_pos, Color(0.45, 1.0, 0.65, 0.95), 6.5, 1.6)
	_emit_beam(root, target_pos, Color(0.55, 1.0, 0.4, 0.85))
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in count:
		var delay := float(i) * 0.035
		caller.get_tree().create_timer(delay).timeout.connect(func() -> void:
			var offset := Vector3(rng.randf_range(-5.5, 5.5), 0.0, rng.randf_range(-5.5, 5.5))
			var land := target_pos + offset
			var arrow := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.09
			cyl.bottom_radius = 0.09
			cyl.height = 2.6
			var amat := StandardMaterial3D.new()
			amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			amat.albedo_color = Color(0.85, 1.0, 0.55)
			amat.emission_enabled = true
			amat.emission = Color(0.65, 1.0, 0.35)
			amat.emission_energy_multiplier = 8.0
			cyl.material = amat
			arrow.mesh = cyl
			root.add_child(arrow)
			arrow.global_position = land + Vector3(0, 18.0, 0)
			var tw := arrow.create_tween()
			tw.tween_property(arrow, "global_position", land + Vector3(0, 0.4, 0), 0.22)
			tw.tween_callback(func() -> void:
				_emit_shockwave_ring(root, land, Color(0.7, 1.0, 0.45, 0.9), 2.4, 0.5)
				_damage_enemies_in_radius(caller.get_tree(), land, 2.2, per_arrow_dmg, 2.5)
				arrow.queue_free()))

## 3. DWARF — EARTHSHAKER GROUND SLAM (Glowing fissures + dual shockwaves + knockback)
static func dwarf_earthshaker(caller: Node, origin: Vector3, damage: float = 165.0, radius: float = 7.0) -> void:
	var root: Node = caller.get_tree().current_scene
	if root == null:
		root = caller.get_tree().root
	_emit_shockwave_ring(root, origin, Color(1.0, 0.58, 0.15, 1.0), radius, 1.0)
	_emit_beam(root, origin, Color(1.0, 0.55, 0.1, 0.9))
	_emit_shockwave_ring(root, origin, Color(0.95, 0.85, 0.65, 0.9), radius * 1.25, 1.2)
	for i in 8:
		var ang := TAU * float(i) / 8.0
		var shard := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.45, 0.9, 0.45)
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.32, 0.28, 0.24)
		smat.emission_enabled = true
		smat.emission = Color(1.0, 0.42, 0.08)
		smat.emission_energy_multiplier = 1.6
		box.material = smat
		shard.mesh = box
		root.add_child(shard)
		shard.global_position = origin + Vector3(cos(ang) * 2.2, 0.2, sin(ang) * 2.2)
		shard.rotation = Vector3(0.4, -ang, 0.3)
		var tw := shard.create_tween()
		tw.set_parallel(true)
		tw.tween_property(shard, "global_position", origin + Vector3(cos(ang) * 5.2, 1.6, sin(ang) * 5.2), 0.35)
		tw.tween_property(shard, "scale", Vector3.ZERO, 0.65)
		tw.chain().tween_callback(shard.queue_free)
	_damage_enemies_in_radius(caller.get_tree(), origin, radius, damage, 14.0)
	_micro_hitstop(caller.get_tree(), 0.05)

## 4. KNIGHT — DIVINE GOLDEN SLASH (Colossal golden greatsword energy wave!)
static func knight_divine_golden_slash(caller: Node, origin: Vector3, forward: Vector3, damage: float = 999.0) -> void:
	var root: Node = caller.get_tree().current_scene
	if root == null:
		root = caller.get_tree().root
	var dir := Vector3(forward.x, 0.0, forward.z).normalized()
	if dir.length() < 0.01:
		dir = Vector3.FORWARD
	var wave := MeshInstance3D.new()
	var prism := BoxMesh.new()
	prism.size = Vector3(7.5, 4.8, 0.6)
	var gmat := StandardMaterial3D.new()
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.albedo_color = Color(1.0, 0.88, 0.3, 0.95)
	gmat.emission_enabled = true
	gmat.emission = Color(1.0, 0.82, 0.2)
	gmat.emission_energy_multiplier = 7.0
	prism.material = gmat
	wave.mesh = prism
	root.add_child(wave)
	wave.global_position = origin + Vector3(0, 2.2, 0) + dir * 2.0
	wave.look_at(wave.global_position + dir, Vector3.UP)
	var target := wave.global_position + dir * 26.0
	var tw := wave.create_tween()
	tw.set_parallel(true)
	tw.tween_property(wave, "global_position", target, 0.85)
	tw.tween_property(wave, "scale", Vector3(1.5, 1.35, 1.0), 0.85)
	tw.tween_property(gmat, "albedo_color:a", 0.0, 0.9)
	tw.chain().tween_callback(wave.queue_free)
	_emit_shockwave_ring(root, origin, Color(1.0, 0.86, 0.25, 1.0), 8.5, 1.0)
	# Swept damage along the golden wave path
	for step in 5:
		var pt := origin + dir * (float(step + 1) * 5.0)
		caller.get_tree().create_timer(float(step) * 0.09).timeout.connect(func() -> void:
			_damage_enemies_in_radius(caller.get_tree(), pt, 5.5, damage, 16.0))
	_micro_hitstop(caller.get_tree(), 0.055)
