class_name CombatVFX
extends RefCounted
## CombatVFX — one-shot particle bursts and shockwave rings.
##
##   CombatVFX.burst(enemy, Vector3(0, 1.25, 0), Color(1, 0.85, 0.4), 22)
##   CombatVFX.ring(boss, Vector3(0, 0.25, 0), Color(1, 0.4, 0.3), 5.2)
##
## v0.3.9 juice: slash_arc(), hit_stop(), shake(), embers() and
## contact_shadow() (the shared blob disc). Particle counts scale
## with the quality tier inside burst()/embers(), so Low stays
## minimal without callers caring.
##
## The position is LOCAL to `parent` (pass the scene/world root as
## parent to use world coordinates directly). The effect itself is
## placed in the scene at the matching world position, so it keeps
## playing even if the parent is freed the same frame — e.g. an
## enemy death burst right before queue_free(). Everything is
## one-shot and frees itself; no pooling needed at this scale.


## Coloured spark burst: `amount` billboard quads flying out at
## roughly `speed` m/s, falling under light gravity, shrinking.
## Particle count factor per tier (Low minimal .. Ultra fuller).
static func particle_scale() -> float:
	var tier := Settings.effective_tier() if Settings != null else 1
	return [0.4, 0.7, 1.0, 1.25][tier]


static func burst(parent: Node, world_pos: Vector3, color: Color,
		amount: int = 18, speed: float = 2.6) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = "CombatBurst"
	particles.amount = maxi(int(round(amount * particle_scale())), 3)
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


## Bright crescent slash trail in `parent` local space (XY plane,
## facing -Z). FPP: parent = Combat (camera space, radius ~0.8).
## TPP: parent = player body (radius ~1.6, chest height offset via
## `centre`). Combo picks the sweep direction; fades in 0.18 s.
static func slash_arc(parent: Node3D, combo: int, color: Color,
		radius: float = 0.8,
		centre: Vector3 = Vector3(0, -0.05, -1.05)) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = "SlashArc"
	# Sweep windows (radians, 0 = +X, CCW seen from camera):
	# combo 0 high-right -> low-left, 1 low-left -> high-right,
	# 2 overhead chop top -> bottom.
	var windows := [[0.85, -2.35], [-2.35, 0.85], [1.65, -1.65]]
	var win: Array = windows[combo % 3]
	var a0 := float(win[0])
	var a1 := float(win[1])
	var segments := 18
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in segments + 1:
		var t := float(i) / float(segments)
		var angle := lerpf(a0, a1, t)
		var dir := Vector2(cos(angle), sin(angle))
		# Tapered ends, fat middle; alpha fades along the sweep.
		var width := radius * 0.22 * sin(PI * clampf(t, 0.02, 0.98))
		var alpha := 0.75 * sin(PI * clampf(t, 0.0, 1.0))
		var inner := centre + Vector3(dir.x, dir.y, 0) * (radius - width)
		var outer := centre + Vector3(dir.x, dir.y, 0) * radius
		mesh.surface_set_color(Color(color.r, color.g, color.b, alpha))
		mesh.surface_add_vertex(inner)
		mesh.surface_set_color(Color(color.r, color.g, color.b, alpha * 0.25))
		mesh.surface_add_vertex(outer)
	mesh.surface_end()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.no_depth_test = radius < 1.2 # FPP view-model arc only
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.render_priority = 9
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	if instance.is_inside_tree():
		var tween := instance.create_tween()
		tween.tween_property(instance, "transparency", 1.0, 0.18)
		tween.tween_callback(instance.queue_free)
	return instance


static var _hit_stop_active: bool = false


## Brief slow-motion punch on heavy hits (crit / boss / two-hand).
## Real-time duration (timer ignores time_scale), restores 1.0,
## never runs while paused (menus) and never stacks.
static func hit_stop(node: Node, duration: float = 0.04,
		scale: float = 0.08) -> void:
	if node == null or not node.is_inside_tree() or _hit_stop_active:
		return
	if node.get_tree().paused:
		return
	_hit_stop_active = true
	Engine.time_scale = scale
	var timer := node.get_tree().create_timer(duration, true, false, true)
	timer.timeout.connect(func() -> void:
		Engine.time_scale = 1.0
		_hit_stop_active = false)


## Tiny camera shake through the player's own shake channel
## (h/v offset decay, VR-safe). Boss slam integrator hook:
## CombatVFX.shake(self, 0.06, 0.35) next to the ring() call.
static func shake(node: Node, strength: float = 0.02,
		duration: float = 0.25) -> void:
	if node == null or not node.is_inside_tree():
		return
	var player := node.get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_camera_shake"):
		player.add_camera_shake(strength, duration)


## Continuous rising embers for campfires / braziers. Attached to
## `parent` at local `pos` (unlike burst, which is world-placed).
## Reusable by the fortress braziers: CombatVFX.embers(brazier,
## Vector3(0, 0.9, 0), Color(1, 0.55, 0.18), 14). One emitter per
## parent (second call returns the existing one).
static func embers(parent: Node3D, pos: Vector3, color: Color,
		amount: int = 14, rise: float = 1.0) -> GPUParticles3D:
	var existing := parent.get_node_or_null("Embers") as GPUParticles3D
	if existing != null:
		return existing
	var particles := GPUParticles3D.new()
	particles.name = "Embers"
	particles.amount = maxi(int(round(amount * particle_scale())), 3)
	particles.lifetime = 1.9
	particles.position = pos
	particles.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 5, 4))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 1, 0)
	process.spread = 24.0
	process.initial_velocity_min = 0.55 * rise
	process.initial_velocity_max = 1.15 * rise
	process.gravity = Vector3(0.12, 0.35, 0)
	process.scale_min = 0.5
	process.scale_max = 1.0
	process.color = Color(color.r, color.g, color.b, 0.9)
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(0.055, 0.055)
	var quad_mat := StandardMaterial3D.new()
	quad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad_mat.albedo_color = color
	quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = quad_mat
	particles.draw_pass_1 = quad
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Count already tier-scaled above; PerfManager must not rescale.
	particles.set_meta("perf_no_scale", true)
	parent.add_child(particles)
	return particles


## Drifting ash/fog wisps for the fortress approach (integrator
## placement: CombatVFX.wisps(fortress_root, Vector3(0, 1.2, -80),
## Color(0.62, 0.64, 0.72, 0.10), 26, 14.0)). Wide, slow, flat
## billboards; PerfManager distance-toggles/tier-scales them.
static func wisps(parent: Node3D, pos: Vector3, color: Color,
		amount: int = 22, radius: float = 12.0) -> GPUParticles3D:
	return _drift(parent, "AshWisps", pos, color, amount, radius,
		0.55, 7.0, 2.6)


## Pale mushroom-forest spores drifting at ankle-to-head height
## (integrator placement in the mushroom forest / portal woods).
static func spores(parent: Node3D, pos: Vector3,
		amount: int = 30, radius: float = 9.0) -> GPUParticles3D:
	return _drift(parent, "Spores", pos,
		Color(0.72, 0.85, 0.62, 0.5), amount, radius, 0.09, 6.0, 0.35)


static func _drift(parent: Node3D, node_name: String, pos: Vector3,
		color: Color, amount: int, radius: float, quad_size: float,
		lifetime: float, speed: float) -> GPUParticles3D:
	var existing := parent.get_node_or_null(node_name) as GPUParticles3D
	if existing != null:
		return existing
	var particles := GPUParticles3D.new()
	particles.name = node_name
	particles.amount = amount # PerfManager tier-scales continuous emitters
	particles.lifetime = lifetime
	particles.position = pos
	particles.visibility_aabb = AABB(
		Vector3(-radius - 4, -3, -radius - 4),
		Vector3(radius * 2 + 8, 9, radius * 2 + 8))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(radius, 1.1, radius)
	process.direction = Vector3(1, 0.06, 0.25).normalized()
	process.spread = 26.0
	process.initial_velocity_min = speed * 0.5
	process.initial_velocity_max = speed
	process.gravity = Vector3.ZERO
	process.scale_min = 0.7
	process.scale_max = 1.6
	process.color = color
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(quad_size, quad_size * 0.55)
	var quad_mat := StandardMaterial3D.new()
	quad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad_mat.albedo_color = color
	quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = quad_mat
	particles.draw_pass_1 = quad
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(particles)
	return particles


static var _contact_texture: ImageTexture


## Soft radial contact-shadow disc under an actor (all tiers;
## hidden only when Settings Shadows = Off). One shared gradient
## texture, one draw call per actor, culled past ~55 m by its
## visibility range. Idempotent per parent.
static func contact_shadow(parent: Node3D, radius_x: float = 0.55,
		radius_z: float = 0.55, alpha: float = 0.36) -> MeshInstance3D:
	var existing := parent.get_node_or_null("BlobShadow") as MeshInstance3D
	if existing != null:
		return existing
	if _contact_texture == null:
		var size := 64
		var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var d := Vector2(float(x) / size - 0.5,
					float(y) / size - 0.5).length() * 2.0
				var a := clampf(1.0 - d, 0.0, 1.0)
				image.set_pixel(x, y, Color(0, 0, 0, a * a))
		image.generate_mipmaps()
		_contact_texture = ImageTexture.create_from_image(image)
	var instance := MeshInstance3D.new()
	instance.name = "BlobShadow"
	var quad := PlaneMesh.new()
	quad.size = Vector2(radius_x * 2.0, radius_z * 2.0)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = _contact_texture
	material.albedo_color = Color(0, 0, 0, alpha)
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.render_priority = 1
	quad.material = material
	instance.mesh = quad
	instance.position.y = 0.03
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = 55.0
	instance.visibility_range_end_margin = 10.0
	instance.add_to_group("contact_shadows")
	instance.visible = Settings == null or Settings.blob_shadows_enabled()
	parent.add_child(instance)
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
