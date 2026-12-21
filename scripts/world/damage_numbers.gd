class_name DamageNumbers
extends Node3D
## DamageNumbers — pooled floating combat text (Label3D).
##
## Add one instance to the world (at the origin) and call
## spawn_number() from combat code:
##   damage_numbers.spawn_number(enemy.global_position + Vector3(0, 2, 0),
##       int(amount), crit)
## Numbers pop in with an overshoot scale, float up with a slight
## sideways drift, then fade out. Crits are bigger, yellow and get
## a "!". Pass color_override for heals (green), player damage
## (red), XP, etc. The pool is fixed (24 labels, oldest reused),
## and _process only runs while numbers are active.

const POOL_SIZE: int = 24
const LIFE_SECONDS: float = 0.95
const CRIT_LIFE_SECONDS: float = 1.15

var _pool: Array[Label3D] = []
var _active: Array[Dictionary] = []
var _next_index: int = 0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	name = "DamageNumbers"
	_rng.randomize()
	_build_pool()
	set_process(false)


func _build_pool() -> void:
	if not _pool.is_empty():
		return
	for i in POOL_SIZE:
		var label := Label3D.new()
		label.name = "DamageNumber%d" % i
		label.visible = false
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.shaded = false
		label.double_sided = true
		label.font_size = 48
		label.pixel_size = 0.0032
		label.outline_size = 14
		label.outline_modulate = Color(0.05, 0.03, 0.08, 0.95)
		label.render_priority = 20
		add_child(label)
		_pool.append(label)


## Spawn a floating number at a world position. color_override
## defaults to white (yellow for crits); pass an explicit colour
## for heals / player damage / XP.
func spawn_number(world_pos: Vector3, amount: int, crit: bool = false,
		color_override: Color = Color.WHITE) -> void:
	_build_pool()
	var label := _pool[_next_index]
	_next_index = (_next_index + 1) % POOL_SIZE
	# If this label was still animating, drop its old entry.
	for i in range(_active.size() - 1, -1, -1):
		if _active[i]["label"] == label:
			_active.remove_at(i)
	var color := color_override
	if color == Color.WHITE and crit:
		color = Color(1.0, 0.82, 0.15)
	label.text = "%d%s" % [amount, "!" if crit else ""]
	label.font_size = 64 if crit else 48
	label.modulate = color
	label.outline_modulate = Color(0.05, 0.03, 0.08, 0.95)
	label.visible = true
	var start := world_pos + Vector3(
		_rng.randf_range(-0.22, 0.22), _rng.randf_range(0.0, 0.14),
		_rng.randf_range(-0.22, 0.22))
	if is_inside_tree():
		label.global_position = start
	else:
		label.position = start
	var base_scale := 1.15 if crit else 1.0
	label.scale = Vector3.ONE * base_scale * 0.4
	_active.append({
		"label": label,
		"age": 0.0,
		"life": CRIT_LIFE_SECONDS if crit else LIFE_SECONDS,
		"velocity": Vector3(_rng.randf_range(-0.35, 0.35),
			1.55 if crit else 1.25, _rng.randf_range(-0.2, 0.2)),
		"color": color,
		"base_scale": base_scale,
	})
	set_process(true)


func _process(delta: float) -> void:
	for i in range(_active.size() - 1, -1, -1):
		var entry: Dictionary = _active[i]
		var label := entry["label"] as Label3D
		entry["age"] = float(entry["age"]) + delta
		var age := float(entry["age"])
		var life := float(entry["life"])
		if age >= life or label == null:
			if label != null:
				label.visible = false
			_active.remove_at(i)
			continue
		var t := age / life
		var velocity: Vector3 = entry["velocity"]
		velocity.y = maxf(velocity.y - delta * 1.15, 0.32)
		entry["velocity"] = velocity
		if is_inside_tree():
			label.global_position += velocity * delta
		else:
			label.position += velocity * delta
		# Pop: fast overshoot, then settle to base scale.
		var pop := 1.0
		if age < 0.22:
			pop = 0.4 + 0.85 * sin(clampf(age / 0.22, 0.0, 1.0) * PI * 0.62)
		label.scale = Vector3.ONE * float(entry["base_scale"]) * pop
		# Fade over the last 40% of life.
		var color: Color = entry["color"]
		color.a = 1.0 if t < 0.6 else clampf(1.0 - (t - 0.6) / 0.4, 0.0, 1.0)
		label.modulate = color
		var outline := label.outline_modulate
		outline.a = 0.95 * color.a
		label.outline_modulate = outline
	if _active.is_empty():
		set_process(false)
