class_name ClassProjectile
extends Node3D
## ClassProjectile — fireball / arrow fired by ClassManager.
##
## Deliberately physics-light: travels in a straight line (arrows
## droop slightly), checks distance to every node in the "enemies"
## and "boss" groups each physics frame, and applies damage through
## the same take_damage(amount, stun, crit) contract melee uses.
## Fireballs splash. Walls are not collided with (documented
## limitation; range is short enough that it rarely matters).

signal hit_target(target: Node, damage: float)

var kind: String = "fireball"  # "fireball" | "arrow"
var velocity: Vector3 = Vector3.FORWARD * 20.0
var damage: float = 20.0
var splash_radius: float = 0.0
var life: float = 2.6
var gravity: float = 0.0

var _age: float = 0.0
var _done: bool = false


## Spawn + launch. Parent should be the world (main scene) so the
## projectile survives independently of the player.
static func launch(parent: Node, projectile_kind: String,
		from: Vector3, direction: Vector3, speed: float,
		proj_damage: float) -> ClassProjectile:
	var projectile := ClassProjectile.new()
	projectile.kind = projectile_kind
	projectile.damage = proj_damage
	projectile.velocity = direction.normalized() * speed
	if projectile_kind == "fireball":
		projectile.splash_radius = 2.3
		projectile.life = 2.4
	elif projectile_kind in ["bolt", "wave", "meteor"]:
		projectile.life = 2.2
	else:
		projectile.gravity = 3.2
		projectile.life = 3.0
	parent.add_child(projectile)
	projectile.global_position = from
	if direction.length() > 0.01:
		projectile.look_at(from + direction, Vector3.UP)
	if projectile_kind in ["fireball", "bolt", "meteor"]:
		ClassVisuals.build_fireball(projectile)
		if projectile_kind == "bolt":
			projectile.scale = Vector3.ONE * 0.62
		elif projectile_kind == "meteor":
			projectile.scale = Vector3.ONE * 2.6
	elif projectile_kind == "wave":
		var wave_mesh := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 1.5
		torus.outer_radius = 2.1
		torus.rings = 24
		torus.ring_segments = 8
		var wm := StandardMaterial3D.new()
		wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wm.albedo_color = Color(1.0, 0.85, 0.3)
		wm.emission_enabled = true
		wm.emission = Color(1.0, 0.75, 0.2)
		wm.emission_energy_multiplier = 2.4
		torus.material = wm
		wave_mesh.mesh = torus
		projectile.add_child(wave_mesh)
	else:
		# Arrow model points +Y; rotate it onto the flight axis (-Z).
		var arrow := ClassVisuals.build_arrow(projectile, Vector3.ZERO,
			Vector3(deg_to_rad(90), 0, 0))
		arrow.scale = Vector3.ONE * 1.05
	projectile.add_to_group("class_projectiles")
	return projectile


func _physics_process(delta: float) -> void:
	if _done:
		return
	_age += delta
	if _age >= life:
		_expire()
		return
	velocity.y -= gravity * delta
	global_position += velocity * delta
	if velocity.length() > 0.1:
		look_at(global_position + velocity, Vector3.UP)
	# Trail puffs for the fireball.
	if kind in ["fireball", "bolt", "arrow", "wave", "meteor"] and Engine.get_physics_frames() % 3 == 0:
		CombatVFX.burst(get_parent(), global_position,
			Color(1.0, 0.55, 0.2), 3, 0.7)
	var target := _nearest_target()
	if target != null:
		_impact(target)


func _nearest_target() -> Node3D:
	var best: Node3D = null
	var best_dist := 1.05
	for group_name in ["enemies", "boss"]:
		for node in get_tree().get_nodes_in_group(group_name):
			var body := node as Node3D
			if body == null or not body.has_method("take_damage"):
				continue
			if float(body.get("hp")) <= 0.0:
				continue
			var centre := body.global_position + Vector3(0, 1.0, 0)
			var dist := global_position.distance_to(centre)
			var reach := best_dist + (0.9 if group_name == "boss" else 0.0)
			if dist < reach:
				best = body
				best_dist = dist
	return best


func _impact(target: Node3D) -> void:
	if _done:
		return
	_done = true
	var crit := randf() < 0.15
	var dealt := damage * (1.8 if crit else 1.0)
	if kind == "wave" and target.is_in_group("boss"):
		dealt = 380.0 # massive vs boss, one-shot vs regular
	target.take_damage(dealt, 0.25 if kind == "fireball" else 0.0, crit)
	hit_target.emit(target, dealt)
	if kind in ["fireball", "bolt", "meteor", "wave"]:
		AudioManager.play_sfx_3d("fireball_hit", global_position, -4.0)
		CombatVFX.burst(get_parent(), global_position,
			Color(1.0, 0.6, 0.25), 30, 3.4)
		CombatVFX.ring(get_parent(), global_position,
			Color(1.0, 0.7, 0.35), splash_radius)
		# Splash: half damage to everything else nearby.
		for group_name in ["enemies", "boss"]:
			for node in get_tree().get_nodes_in_group(group_name):
				var body := node as Node3D
				if body == null or body == target:
					continue
				if not body.has_method("take_damage"):
					continue
				if float(body.get("hp")) <= 0.0:
					continue
				if global_position.distance_to(
						body.global_position + Vector3(0, 1, 0)) \
						<= splash_radius:
					body.take_damage(damage * 0.5, 0.15, false)
	else:
		AudioManager.play_sfx_3d("arrow_hit", global_position, -6.0)
		CombatVFX.burst(get_parent(), global_position,
			Color(0.85, 0.8, 0.65), 8, 1.4)
	queue_free()


func _expire() -> void:
	if _done:
		return
	_done = true
	if kind == "fireball":
		CombatVFX.burst(get_parent(), global_position,
			Color(1.0, 0.6, 0.25), 14, 2.0)
	queue_free()
