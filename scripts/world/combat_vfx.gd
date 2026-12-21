class_name CombatVFX
extends RefCounted
## CombatVFX — one-shot particle bursts and shockwave rings.
##
##   CombatVFX.burst(enemy, Vector3(0, 1.25, 0), Color(1, 0.85, 0.4), 22)
##   CombatVFX.ring(boss, Vector3(0, 0.25, 0), Color(1, 0.4, 0.3), 5.2)
##
## The position is LOCAL to `parent` (pass the scene/world root as
## parent to use world coordinates directly). The effect itself is
## placed in the scene at the matching world position, so it keeps
## playing even if the parent is freed the same frame — e.g. an
## enemy death burst right before queue_free(). Everything is
## one-shot and frees itself; no pooling needed at this scale.


## Coloured spark burst: `amount` billboard quads flying out at
## roughly `speed` m/s, falling under light gravity, shrinking.
static func burst(parent: Node, world_pos: Vector3, color: Color,
		amount: int = 18, speed: float = 2.6) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = "CombatBurst"
	particles.amount = maxi(amount, 1)
	particles.lifetime = 0.55
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.local_coords = false
	particles.visibility_aabb = AABB(Vector3(-4, -4, -4), Vector3(8, 8, 8))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 1, 0)
	process.spread = 180.0
	process.initial_velocity_min = speed * 0.45
	process.initial_velocity_max = speed
	process.gravity = Vector3(0, -4.5, 0)
	process.damping_min = 1.2
	process.damping_max = 2.4
	process.scale_min = 0.7
	process.scale_max = 1.5
	process.color = color
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	quad.material = _particle_material()
	particles.draw_pass_1 = quad
	_place(parent, particles, world_pos)
	particles.emitting = true
	_free_after(particles, particles.lifetime + 0.25)
	return particles


## Expanding flat shockwave ring on the ground (boss slams, AoE
## telegraphs). Grows to `radius` metres while fading out.
static func ring(parent: Node, world_pos: Vector3, color: Color,
		radius: float = 2.0, duration: float = 0.45) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = "CombatRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.0
	torus.rings = 40
	torus.ring_segments = 8
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(color.r, color.g, color.b, 0.85)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.render_priority = 8
	torus.material = material
	instance.mesh = torus
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# TorusMesh lies in the XY plane; lay it flat on the ground.
	instance.rotation.x = PI * 0.5
	instance.scale = Vector3.ONE * radius * 0.15
	_place(parent, instance, world_pos)
	if instance.is_inside_tree():
		var tween := instance.create_tween()
		tween.set_parallel(true)
		tween.tween_property(instance, "scale",
			Vector3.ONE * radius, duration) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_property(material, "albedo_color:a", 0.0, duration) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.chain().tween_callback(instance.queue_free)
	return instance


static func _particle_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.render_priority = 9
	return material


## Add `node` to the scene at parent-local `local_pos`, converted
## to world space, so the effect outlives the parent. Falls back
## to parenting directly when there is no scene (headless tests).
static func _place(parent: Node, node: Node3D, local_pos: Vector3) -> void:
	if parent == null:
		return
	var scene: Node = null
	if parent.is_inside_tree():
		scene = parent.get_tree().current_scene
		if scene == null:
			scene = parent.get_tree().root
	if scene == null:
		parent.add_child(node)
		node.position = local_pos
		return
	var global_pos := local_pos
	if parent is Node3D:
		global_pos = (parent as Node3D).to_global(local_pos)
	scene.add_child(node)
	node.global_position = global_pos


static func _free_after(node: Node, seconds: float) -> void:
	if not node.is_inside_tree():
		return
	var tween := node.create_tween()
	tween.tween_interval(seconds)
	tween.tween_callback(node.queue_free)
