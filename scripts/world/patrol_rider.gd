extends Node3D
## PatrolRider — a mounted knight riding the north road between
## Emberford and the capital gates, turning at each end.

var patrol_from: Vector3 = Vector3(2, 0, 138)
var patrol_to: Vector3 = Vector3(2, 0, 44)
var speed: float = 3.4
var _t: float = 0.0
var _direction: float = 1.0
var _bob: float = 0.0


func _ready() -> void:
	if has_meta("patrol_from"):
		patrol_from = get_meta("patrol_from")
	if has_meta("patrol_to"):
		patrol_to = get_meta("patrol_to")
	global_position = patrol_from


func _process(delta: float) -> void:
	var length := patrol_from.distance_to(patrol_to)
	if length < 1.0:
		return
	_t += _direction * speed * delta / length
	if _t >= 1.0:
		_t = 1.0
		_direction = -1.0
	elif _t <= 0.0:
		_t = 0.0
		_direction = 1.0
	_bob += delta * 7.0
	var pos := patrol_from.lerp(patrol_to, _t)
	pos.y += absf(sin(_bob)) * 0.06
	global_position = pos
	var heading := (patrol_to - patrol_from) * _direction
	rotation.y = atan2(-heading.x, -heading.z)
	# Leg gait on the horse body if present.
	var body := get_node_or_null("Body")
	if body != null:
		for leg_name in ["LegFL", "LegFR", "LegBL", "LegBR"]:
			var leg := body.get_node_or_null(leg_name) as Node3D
			if leg != null:
				var phase := _bob + (0.0 if leg_name in ["LegFL", "LegBR"] else PI)
				leg.rotation.x = sin(phase) * 0.5
