class_name EyeMountainWeenie
extends Node3D
## Giant horned stone peak with a glowing blinking eye that tracks the player.
## Uses separate upper/lower eyelid shutters anchored to world/local stone UVs
## so rock textures never slide during blink animations (GL Compatibility friendly).

@export var mountain_height: float = 180.0
@export var base_radius: float = 95.0
@export var iris_color: Color = Color(0.15, 0.95, 0.45) ## Switch to orange Color(1.0, 0.48, 0.1) for fire theme
@export var stone_color: Color = Color(0.22, 0.21, 0.25)
@export var track_player: bool = true
@export var blink_interval_min: float = 3.5
@export var blink_interval_max: float = 7.5
@export var blink_duration: float = 0.28

var _eye_pivot: Node3D
var _upper_lid: MeshInstance3D
var _lower_lid: MeshInstance3D
var _iris_mesh: MeshInstance3D
var _blink_timer: float = 2.0
var _blink_progress: float = -1.0
var _lid_open_y: float = 12.0
var _player: Node3D

func _ready() -> void:
	_build_mountain()
	_blink_timer = randf_range(blink_interval_min, blink_interval_max)

func _build_mountain() -> void:
	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = stone_color
	stone_mat.roughness = 0.92
	stone_mat.metallic = 0.05

	# Main towering stone peak (mobile-safe low poly)
	var body := MeshInstance3D.new()
	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = base_radius * 0.28
	body_mesh.bottom_radius = base_radius
	body_mesh.height = mountain_height
	body_mesh.radial_segments = 14
	body_mesh.rings = 3
	body.mesh = body_mesh
	body.material_override = stone_mat
	body.position = Vector3(0, mountain_height * 0.5, 0)
	add_child(body)

	# 3 jagged crown horns (iconic dark fantasy silhouette)
	var horn_specs := [
		[Vector3(0, mountain_height + 24.0, 0), 10.0, 52.0, Vector3.ZERO],
		[Vector3(-24.0, mountain_height + 12.0, 6.0), 7.5, 36.0, Vector3(0.08, 0, 0.24)],
		[Vector3(24.0, mountain_height + 12.0, -4.0), 7.5, 36.0, Vector3(-0.06, 0, -0.24)],
	]
	for hs in horn_specs:
		var horn := MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = 0.6
		hm.bottom_radius = hs[1]
		hm.height = hs[2]
		hm.radial_segments = 7
		horn.mesh = hm
		horn.material_override = stone_mat
		horn.position = hs[0]
		horn.rotation = hs[3]
		add_child(horn)

	# Eye socket recess on front face (+Z)
	_eye_pivot = Node3D.new()
	_eye_pivot.position = Vector3(0, mountain_height * 0.68, base_radius * 0.42)
	add_child(_eye_pivot)

	var sclera := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 22.0
	sm.height = 36.0
	sm.radial_segments = 16
	sm.rings = 10
	sclera.mesh = sm
	sclera.scale = Vector3(1.15, 0.62, 0.55)
	var sclera_mat := StandardMaterial3D.new()
	sclera_mat.albedo_color = Color(0.88, 0.85, 0.78)
	sclera_mat.emission_enabled = true
	sclera_mat.emission = iris_color * 0.18
	sclera.material_override = sclera_mat
	_eye_pivot.add_child(sclera)

	# Glowing iris + dark vertical slit pupil (tracks player)
	_iris_mesh = MeshInstance3D.new()
	var im := SphereMesh.new()
	im.radius = 10.5
	im.height = 21.0
	im.radial_segments = 14
	im.rings = 8
	_iris_mesh.mesh = im
	_iris_mesh.scale = Vector3(0.95, 0.95, 0.35)
	_iris_mesh.position = Vector3(0, 0, 11.2)
	var iris_mat := StandardMaterial3D.new()
	iris_mat.albedo_color = iris_color
	iris_mat.emission_enabled = true
	iris_mat.emission = iris_color
	iris_mat.emission_energy_multiplier = 2.4
	_iris_mesh.material_override = iris_mat
	_eye_pivot.add_child(_iris_mesh)

	var pupil := MeshInstance3D.new()
	var pm := SphereMesh.new()
	pm.radius = 4.2
	pm.height = 12.0
	pupil.mesh = pm
	pupil.scale = Vector3(0.55, 1.0, 0.35)
	pupil.position = Vector3(0, 0, 3.8)
	var pupil_mat := StandardMaterial3D.new()
	pupil_mat.albedo_color = Color(0.02, 0.02, 0.03)
	pupil.material_override = pupil_mat
	_iris_mesh.add_child(pupil)

	# Solid stone eyelid shutters (move cleanly without sliding body rock texture!)
	var lid_mesh := BoxMesh.new()
	lid_mesh.size = Vector3(54.0, 14.5, 18.0)

	_upper_lid = MeshInstance3D.new()
	_upper_lid.mesh = lid_mesh
	_upper_lid.material_override = stone_mat
	_upper_lid.position = Vector3(0, _lid_open_y + 4.5, 7.5)
	_eye_pivot.add_child(_upper_lid)

	_lower_lid = MeshInstance3D.new()
	_lower_lid.mesh = lid_mesh
	_lower_lid.material_override = stone_mat
	_lower_lid.position = Vector3(0, -(_lid_open_y + 4.5), 7.5)
	_eye_pivot.add_child(_lower_lid)

	# Soft local glow (shadow OFF for mobile FPS!)
	var glow := OmniLight3D.new()
	glow.light_color = iris_color
	glow.light_energy = 3.2
	glow.omni_range = 160.0
	glow.shadow_enabled = false
	glow.position = Vector3(0, 0, 26.0)
	_eye_pivot.add_child(glow)

func _process(delta: float) -> void:
	# Track player horizontally & slightly vertically
	if track_player:
		if _player == null:
			_player = get_tree().get_first_node_in_group("player") as Node3D
		if _player != null:
			var to_p := (_player.global_position - _eye_pivot.global_position).normalized()
			var local_dir := global_transform.basis.inverse() * to_p
			_iris_mesh.position.x = clampf(local_dir.x * 7.5, -7.0, 7.0)
			_iris_mesh.position.y = clampf(local_dir.y * 4.2, -3.5, 3.5)

	# Smooth creepy blink animation
	if _blink_progress < 0.0:
		_blink_timer -= delta
		if _blink_timer <= 0.0:
			_blink_progress = 0.0
			_blink_timer = randf_range(blink_interval_min, blink_interval_max)
	else:
		_blink_progress += delta / blink_duration
		var close_amt := 0.0
		if _blink_progress < 0.5:
			close_amt = _blink_progress * 2.0
		elif _blink_progress < 1.0:
			close_amt = (1.0 - _blink_progress) * 2.0
		else:
			_blink_progress = -1.0
			close_amt = 0.0
		var y_off := lerpf(_lid_open_y + 4.5, 6.8, close_amt)
		_upper_lid.position.y = y_off
		_lower_lid.position.y = -y_off
