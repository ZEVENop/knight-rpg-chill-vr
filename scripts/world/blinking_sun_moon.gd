class_name BlinkingCelestialFaces
extends Node3D
## Surreal retro dark-fantasy Sun & grinning Crescent Moon with slow blinking eyelids.
## Zero dynamic shadows for smooth mobile FPS (GL Compatibility safe).

@export var show_sun: bool = true
@export var show_moon: bool = true
@export var sun_position: Vector3 = Vector3(240, 260, -480)
@export var moon_position: Vector3 = Vector3(-220, 230, -440)
@export var face_scale: float = 34.0

var _sun_lids: Array[MeshInstance3D] = []
var _moon_lids: Array[MeshInstance3D] = []
var _t: float = 0.0

func _ready() -> void:
	if show_sun:
		_build_sun()
	if show_moon:
		_build_moon()

func _make_emissive(col: Color, energy: float = 1.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m

func _build_sun() -> void:
	var root := Node3D.new()
	root.position = sun_position
	root.scale = Vector3.ONE * face_scale
	add_child(root)

	var disc := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 1.8
	disc.mesh = sm
	disc.scale = Vector3(1.0, 1.0, 0.35)
	disc.material_override = _make_emissive(Color(0.95, 0.38, 0.08), 1.8)
	root.add_child(disc)

	# 12 fiery sun spikes
	for i in range(12):
		var ang := TAU * float(i) / 12.0
		var spike := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.03
		cm.bottom_radius = 0.22
		cm.height = 0.85
		cm.radial_segments = 5
		spike.mesh = cm
		spike.material_override = _make_emissive(Color(1.0, 0.62, 0.12), 2.1)
		spike.position = Vector3(cos(ang) * 1.25, sin(ang) * 1.25, 0.0)
		spike.rotation.z = ang - PI * 0.5
		root.add_child(spike)

	# Eyes + sleepy eyelids
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.22
		eye.mesh = em
		eye.position = Vector3(side * 0.36, 0.18, 0.32)
		eye.material_override = _make_emissive(Color(0.98, 0.96, 0.88), 1.4)
		root.add_child(eye)

		var pupil := MeshInstance3D.new()
		var pm := SphereMesh.new()
		pm.radius = 0.1
		pupil.mesh = pm
		pupil.position = Vector3(0, 0, 0.18)
		pupil.material_override = _make_emissive(Color(0.05, 0.03, 0.02), 0.1)
		eye.add_child(pupil)

		var lid := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.48, 0.24, 0.18)
		lid.mesh = lm
		lid.position = Vector3(side * 0.36, 0.36, 0.44)
		lid.material_override = _make_emissive(Color(0.85, 0.28, 0.06), 1.2)
		root.add_child(lid)
		_sun_lids.append(lid)

func _build_moon() -> void:
	var root := Node3D.new()
	root.position = moon_position
	root.scale = Vector3.ONE * face_scale
	add_child(root)

	# Mottled indigo/violet moon face
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.05
	body.mesh = sm
	body.scale = Vector3(0.92, 1.05, 0.35)
	body.material_override = _make_emissive(Color(0.32, 0.24, 0.56), 1.5)
	root.add_child(body)

	# Glowing yellow crescent eyes + blinking lids
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.2
		eye.mesh = em
		eye.position = Vector3(side * 0.32, 0.2, 0.34)
		eye.material_override = _make_emissive(Color(1.0, 0.85, 0.22), 2.3)
		root.add_child(eye)

		var lid := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.44, 0.24, 0.18)
		lid.mesh = lm
		lid.position = Vector3(side * 0.32, 0.38, 0.46)
		lid.material_override = _make_emissive(Color(0.24, 0.17, 0.44), 1.1)
		root.add_child(lid)
		_moon_lids.append(lid)

	# Eerie grin bar
	var grin := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.92, 0.16, 0.14)
	grin.mesh = gm
	grin.position = Vector3(0.0, -0.32, 0.36)
	grin.material_override = _make_emissive(Color(0.92, 0.9, 1.0), 1.6)
	root.add_child(grin)

func _process(delta: float) -> void:
	_t += delta
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		for child in get_children():
			if child is Node3D:
				child.look_at(cam.global_position, Vector3.UP, true)

	# Periodic eerie blinks
	var sun_wave := sin(_t * 0.85)
	var sun_closed := 1.0 if sun_wave > 0.96 else 0.0
	for lid in _sun_lids:
		lid.position.y = lerpf(lid.position.y, 0.20 if sun_closed > 0.5 else 0.38, delta * 14.0)

	var moon_wave := sin(_t * 0.55 + 1.8)
	var moon_closed := 1.0 if moon_wave > 0.97 else 0.0
	for lid in _moon_lids:
		lid.position.y = lerpf(lid.position.y, 0.22 if moon_closed > 0.5 else 0.40, delta * 14.0)
