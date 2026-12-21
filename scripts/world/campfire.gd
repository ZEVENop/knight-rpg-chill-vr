class_name Campfire
extends StaticBody3D
## Campfire — sit-and-rest interaction for Chill and Mission Mode.
##
## Interact to sit on a log by the fire: the RestController poses
## the knight, orbits a cinematic 360° camera, heals, and lets
## time drift by (Demon Moon included) until USE/JUMP/move stands
## you up. Without a RestController (unit scenes) it falls back to
## the original instant rest-until-morning/nightfall.

signal rested(hours_slept: float)

var _flame: MeshInstance3D
var _light: OmniLight3D
var _flicker_time: float = randf() * 10.0
var _flames: Array = []
var _near: bool = true
var _near_timer: float = 0.0


func _ready() -> void:
	add_to_group("campfires")
	_flame = get_node_or_null("Flame") as MeshInstance3D
	_light = get_node_or_null("FireLight") as OmniLight3D
	if _light != null:
		_light.add_to_group("quality_lights")
		_light.set_meta("tier", 1)
	_add_embers()
	_shrink_labels()
	_dress_fire_pit()
	_build_flame_layers()
	_add_smoke()


func get_interact_prompt() -> String:
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest != null and bool(rest.get("is_sitting")):
		return "Stand up"
	return "Sit by the fire 🔥"


func interact(player: Node3D) -> void:
	var rest := get_tree().get_first_node_in_group("rest_controller")
	if rest != null and bool(rest.get("is_sitting")):
		rest.stand_up()
		return
	if rest != null and rest.sit_at_campfire(self, player):
		_heal(player)
		AudioManager.play_sfx("rest_chime", -6.0)
		rested.emit(0.0)
		QuestManager.add_progress("campfire_rest", 1)
		return
	# Fallback: instant rest (by day until nightfall to watch the
	# Demon Moon rise; by night until morning).
	var cycle := get_tree().get_first_node_in_group("day_night")
	var slept := 0.0
	# By day, rest until nightfall to watch the Demon Moon rise;
	# by night, rest until morning.
	if cycle != null and cycle.has_method("rest_toggle"):
		slept = cycle.rest_toggle()
	elif cycle != null and cycle.has_method("rest_until_morning"):
		slept = cycle.rest_until_morning()
	_heal(player)
	AudioManager.play_sfx("rest_chime", -6.0)
	rested.emit(slept)
	QuestManager.add_progress("campfire_rest", 1)


func _process(delta: float) -> void:
	_near_timer -= delta
	if _near_timer <= 0.0:
		_near_timer = 0.3
		var player := get_tree().get_first_node_in_group("player")
		_near = player == null or global_position.distance_squared_to(
			(player as Node3D).global_position) < 45.0 * 45.0
	if not _near:
		return
	_flicker_time += delta
	var t := _flicker_time
	for i in _flames.size():
		var flame := _flames[i] as MeshInstance3D
		var phase := t * (7.0 + i * 2.3) + i * 1.7
		var sway := sin(phase) * 0.16 + sin(phase * 2.7) * 0.07
		flame.scale = Vector3(1.0 + sin(phase * 1.3) * 0.18,
			1.0 + sin(phase) * 0.28, 1.0)
		# Crossed flame quads keep their base yaw and sway; they
		# never spin like the old cones.
		var base_yaw := float(flame.get_meta("base_yaw", 0.0))
		flame.rotation = Vector3(sway * 0.6,
			base_yaw + sin(phase * 0.7) * 0.22, sway)
		flame.position.x = sin(phase * 0.9) * 0.045
		flame.position.z = cos(phase * 0.8) * 0.045
	if _light != null:
		_light.light_energy = 1.45 + sin(t * 9.0) * 0.22 \
			+ sin(t * 23.0) * 0.12


static var _flame_texture: ImageTexture
static var _flame_shader: Shader


## Swaying cylindrical-billboard flame shader (v0.4.0): the quad
## always faces the camera around Y, the tip sways/flickers in
## the vertex shader, colour comes from the teardrop texture
## tinted per fire (orange campfire, violet demon fire, ...).
## Shared by campfires and every ArtBuilder brazier/forge flame.
static func flame_material(tint: Color, energy: float,
		phase: float) -> ShaderMaterial:
	if _flame_shader == null:
		_flame_shader = Shader.new()
		_flame_shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform sampler2D flame_tex : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0, 0.6, 0.2, 1.0);
uniform float energy = 2.0;
uniform float phase = 0.0;
void vertex() {
	float h = 1.0 - UV.y; // 0 at base, 1 at tip
	float sway = sin(TIME * 7.0 + phase) * 0.10
		+ sin(TIME * 13.7 + phase * 1.7) * 0.05;
	VERTEX.x += sway * h * h;
	VERTEX.x *= 1.0 + sin(TIME * 9.0 + phase) * 0.10 * h;
	VERTEX.y *= 1.0 + sin(TIME * 11.3 + phase * 2.1) * 0.07 * h;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - origin;
	to_cam.y = 0.0;
	vec3 fwd = normalize(to_cam + vec3(0.0001, 0.0, 0.0));
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
	vec3 world = origin + right * VERTEX.x
		+ vec3(0.0, VERTEX.y, 0.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}
void fragment() {
	vec4 c = texture(flame_tex, UV);
	float flicker = 0.92 + 0.08 * sin(TIME * 17.0 + phase * 3.0);
	ALBEDO = c.rgb * tint.rgb * energy * flicker;
	ALPHA = c.a * tint.a;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = _flame_shader
	mat.set_shader_parameter("flame_tex", _get_flame_texture())
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("energy", energy)
	mat.set_shader_parameter("phase", phase)
	mat.render_priority = 6
	return mat


## Procedural teardrop flame sprite (white-hot core fading to
## transparent orange edge), shared by every campfire.
static func _get_flame_texture() -> ImageTexture:
	if _flame_texture != null:
		return _flame_texture
	var w := 64
	var h := 96
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var v := float(y) / float(h) # 0 top .. 1 bottom
		# Teardrop width: narrow tip, fat base, pinched foot.
		var half := 0.46 * pow(sin(PI * clampf(1.0 - v, 0.0, 1.0)
			* 0.82 + 0.12), 0.8) * (0.35 + 0.65 * v)
		for x in w:
			var u := absf(float(x) / float(w) - 0.5)
			var d := u / maxf(half, 0.001)
			if d >= 1.0:
				continue
			var core := clampf(1.0 - d, 0.0, 1.0)
			var heat := core * (0.35 + 0.65 * v)
			var c := Color(0.85, 0.25, 0.03).lerp(
				Color(1.0, 0.62, 0.14), clampf(heat * 1.6, 0.0, 1.0))
			c = c.lerp(Color(1.0, 0.92, 0.66),
				clampf(heat * heat * 1.8 - 0.35, 0.0, 1.0))
			c.a = clampf(core * 1.7, 0.0, 1.0) * (0.55 + 0.45 * v)
			image.set_pixel(x, y, c)
	image.generate_mipmaps()
	_flame_texture = ImageTexture.create_from_image(image)
	return _flame_texture


## Layered crossed-quad flames (no cones): three sizes, each two
## quads at right angles, additive teardrop sprite, animated
## sway/scale in _process. Emission > 1 so High/Ultra bloom
## catches the fire (and only the fire).
func _build_flame_layers() -> void:
	if _flame == null:
		_flame = MeshInstance3D.new()
		_flame.name = "Flame"
		add_child(_flame)
	_flames = []
	var specs := [
		[0.78, 1.05, 0.62, 1.6], # width, height, centre y, emission
		[0.54, 0.82, 0.52, 2.2],
		[0.32, 0.58, 0.42, 3.0],
	]
	for i in specs.size():
		var spec: Array = specs[i]
		for cross in 2:
			var mi: MeshInstance3D
			if i == 0 and cross == 0:
				mi = _flame
			else:
				mi = MeshInstance3D.new()
				mi.name = "FlameLayer%d_%d" % [i, cross]
				add_child(mi)
			var quad := QuadMesh.new()
			quad.size = Vector2(float(spec[0]), float(spec[1]))
			# Billboard sway shader; tint near-white because the
			# teardrop texture already carries the fire colours.
			quad.material = flame_material(
				Color(1.15, 1.05, 0.95), float(spec[3]),
				float(i) * 1.7 + float(cross) * 0.9)
			mi.mesh = quad
			mi.position = Vector3(0, float(spec[2]), 0)
			var yaw := float(cross) * PI * 0.5 + float(i) * 0.4
			mi.rotation.y = yaw
			mi.set_meta("base_yaw", yaw)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 60.0
			mi.visibility_range_end_margin = 12.0
			_flames.append(mi)


## Restyle the scene pit: slate stone ring, charred logs, glowing
## coals and an ash bed. Existing scene stones/logs are re-
## materialled in place; only coals/ash/teepee logs are added.
func _dress_fire_pit() -> void:
	if get_node_or_null("Coals") != null:
		return
	var stone_mat := PixelMaterials.named("rock", Vector3(1, 1, 1),
		Color(0.8, 0.82, 0.9))
	var char_mat := PixelMaterials.named("bark", Vector3(2, 1, 1),
		Color(0.32, 0.28, 0.28))
	for child in get_children():
		if child is MeshInstance3D and child != _flame:
			var mi := child as MeshInstance3D
			var flat := Vector2(mi.position.x, mi.position.z).length()
			mi.material_override = stone_mat if flat > 0.45 else char_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Ash bed.
	var ash := MeshInstance3D.new()
	ash.name = "AshBed"
	var ash_disc := CylinderMesh.new()
	ash_disc.top_radius = 0.62
	ash_disc.bottom_radius = 0.68
	ash_disc.height = 0.05
	ash_disc.radial_segments = 18
	ash_disc.material = PixelMaterials.flat(Color(0.30, 0.29, 0.28))
	ash.mesh = ash_disc
	ash.position.y = 0.025
	ash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ash)
	# Glowing coals nestled between the logs.
	var coals := Node3D.new()
	coals.name = "Coals"
	add_child(coals)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name) + 777
	for i in 9:
		var coal := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = rng.randf_range(0.05, 0.1)
		sphere.height = sphere.radius * 1.5
		sphere.radial_segments = 7
		sphere.rings = 5
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.10, 0.06, 0.05)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.34, 0.06)
		mat.emission_energy_multiplier = rng.randf_range(1.2, 2.4)
		sphere.material = mat
		coal.mesh = sphere
		var angle := rng.randf() * TAU
		var dist := rng.randf_range(0.05, 0.34)
		coal.position = Vector3(cos(angle) * dist, 0.10, sin(angle) * dist)
		coal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		coals.add_child(coal)
	# Teepee of charred sticks leaning into the flame.
	for i in 4:
		var stick := MeshInstance3D.new()
		stick.name = "CharredStick%d" % i
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.025
		cyl.bottom_radius = 0.045
		cyl.height = 0.85
		cyl.radial_segments = 7
		cyl.material = char_mat
		stick.mesh = cyl
		var angle := float(i) * TAU / 4.0 + 0.4
		stick.position = Vector3(cos(angle) * 0.30, 0.34, sin(angle) * 0.30)
		stick.rotation = Vector3(sin(angle) * 0.62, 0, -cos(angle) * 0.62)
		stick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(stick)


## Slow grey smoke column above the flames (PerfManager distance-
## toggles and tier-scales it like every registered emitter).
func _add_smoke() -> void:
	if get_node_or_null("Smoke") != null:
		return
	var particles := GPUParticles3D.new()
	particles.name = "Smoke"
	particles.amount = 10
	particles.lifetime = 3.2
	particles.position = Vector3(0, 1.05, 0)
	particles.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 6, 4))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0.08, 1, 0)
	process.spread = 13.0
	process.initial_velocity_min = 0.45
	process.initial_velocity_max = 0.8
	process.gravity = Vector3(0.10, 0.22, 0)
	process.scale_min = 1.6
	process.scale_max = 3.2
	process.color = Color(0.55, 0.56, 0.60, 0.16)
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(0.42, 0.42)
	var quad_mat := StandardMaterial3D.new()
	quad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad_mat.albedo_color = Color(0.55, 0.56, 0.60, 0.16)
	quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = quad_mat
	particles.draw_pass_1 = quad
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(particles)


func _heal(player: Node3D) -> void:
	if player == null:
		return
	var combat: Node = player.get_node_or_null(
		"XROrigin3D/XRCamera3D/Combat")
	if combat != null and combat.has_method("heal"):
		combat.heal(1000.0)
		combat.stamina = combat.max_stamina
		combat.stamina_changed.emit(combat.stamina, combat.max_stamina)
	var cm := get_tree().get_first_node_in_group("class_manager")
	if cm != null:
		cm.mana = cm.max_mana()
		cm.mana_changed.emit(cm.mana, cm.max_mana())


## Rising ember particles over the flame (shared helper, tier-
## scaled count; fortress braziers reuse CombatVFX.embers).
func _add_embers() -> void:
	CombatVFX.embers(self, Vector3(0, 0.55, 0),
		Color(1.0, 0.62, 0.2), 14)


## Campfire name labels were huge on phone; keep them small,
## soft and proximity-only like NPC nameplates.
func _shrink_labels() -> void:
	for child in get_children():
		if child is Label3D:
			var label := child as Label3D
			label.font_size = 28
			label.pixel_size = 0.004
			label.modulate = Color(1, 0.92, 0.8, 0.75)
			label.outline_size = 6
			label.visibility_range_end = 16.0
			label.visibility_range_end_margin = 3.0
