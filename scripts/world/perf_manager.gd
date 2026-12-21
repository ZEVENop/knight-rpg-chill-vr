class_name PerfManager
extends Node
## PerfManager — smoothness first (v0.3.1 performance pass).
##
## Owns everything that keeps the frame cheap without changing how
## the game plays:
##  * Title/menu freeze: the whole 3D world is hidden and the tree
##    paused behind the title, so taps respond instantly and the GPU
##    only draws the 2D backdrop. In-game menus (pause/shop/map/…)
##    already pause the tree; here they also drop to half resolution
##    with shadows off behind their dim panel.
##  * Distance culling: a 4x/second sweep caps active OmniLights to
##    the nearest N for the quality tier, fades light energy with
##    distance, and sleeps far enemies/NPCs (process + physics off)
##    until the player comes back. Static decor already carries
##    visibility ranges from the builders; this adds ranges to the
##    big meshes that had none.
##  * Auto quality: when Settings.quality is Auto (-1), an FPS
##    governor steps the effective tier down if the frame rate stays
##    under target and back up when there is headroom. Fixed tiers
##    are never overridden.
##
## Created and owned by main.gd; talks to Settings for tier values.

## Effective-tier tables, indexed 0 Low / 1 Medium / 2 High / 3 Ultra.
const LIGHT_CAP: Array[int] = [2, 3, 4, 6]
const LIGHT_RANGE: Array[float] = [20.0, 28.0, 38.0, 55.0]
const ACTOR_SLEEP_RANGE: Array[float] = [30.0, 42.0, 56.0, 80.0]
const BIG_MESH_RANGE: Array[float] = [36.0, 50.0, 68.0, 100.0]
const LABEL_RANGE: Array[float] = [18.0, 24.0, 32.0, 45.0]
## Smallest mesh (max dimension, metres) that still casts a shadow.
## 5.5k casters were submitting to the shadow pass every frame.
const SHADOW_MIN_SIZE: Array[float] = [999.0, 999.0, 999.0, 1.2] # casters only on Ultra
const SWEEP_SECONDS: float = 0.25
const REGISTRY_SECONDS: float = 10.0 # was 2s: full 13k-node walk = CPU spike
## Auto governor: evaluate over a window, then cool down so tier
## changes never oscillate frame to frame.
const AUTO_WINDOW: float = 0.8
const AUTO_COOLDOWN: float = 1.5
const AUTO_UP_COOLDOWN: float = 12.0

var _world: Node3D
var _title_mode: bool = false
var _hidden_for_title: Array = [] # [Node3D, was_visible]
var _menu_render_cut: bool = false
var _sweep_timer: float = 0.0
var _registry_timer: float = 0.0
var _lights: Array = [] # OmniLight3D in "quality_lights"
var _light_base_energy: Dictionary = {}
var _actors: Array = [] # enemies + NPCs that may sleep when far
var _actor_sleeping: Dictionary = {}
var _labels: Array = [] # Label3D nameplates
var _particles: Array = [] # GPUParticles3D, off when far
var _auto_window_time: float = 0.0
var _auto_window_frames: int = 0
var _auto_cooldown: float = 0.0
var _auto_good_windows: int = 0


func _ready() -> void:
	name = "PerfManager"
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("perf_manager")
	set_process(true)


## Called by main.gd right after the world is built.
func setup(world: Node3D) -> void:
	_world = world
	# Enforce tier rendering (scale/MSAA/sun shadow off below
	# Ultra) now that the day/night sun actually exists.
	Settings.apply_quality()
	_refresh_registry()
	_apply_big_mesh_ranges()
	_clamp_camera_far()
	Settings.settings_changed.connect(_on_settings_changed)


## The tier actually in force: the fixed choice, or the governor's
## pick while quality is Auto.
func effective_tier() -> int:
	return Settings.effective_tier()


func is_title_mode() -> bool:
	return _title_mode


# ------------------------------------------------------------------
# Title / menu freeze
# ------------------------------------------------------------------

## Freeze + hide the 3D world behind the title. Rendering the live
## village behind a dim panel was the title-screen lag: thousands of
## draw calls, shadow pass and physics for a menu. The title draws
## its own cheap 2D backdrop instead.
func enter_title_mode() -> void:
	if _title_mode or _world == null:
		return
	_title_mode = true
	_hidden_for_title.clear()
	for child in _world.get_children():
		if child is Node3D:
			_hidden_for_title.append([child, (child as Node3D).visible])
			(child as Node3D).visible = false
	get_tree().paused = true
	var viewport := get_viewport()
	if viewport != null:
		viewport.scaling_3d_scale = 0.5
		viewport.msaa_3d = Viewport.MSAA_DISABLED


## Restore the world exactly as it was and hand rendering back to
## the quality tier. Call before the intro or gameplay starts.
func exit_title_mode() -> void:
	if not _title_mode:
		return
	_title_mode = false
	for entry in _hidden_for_title:
		var node: Node3D = entry[0]
		if is_instance_valid(node):
			node.visible = bool(entry[1])
	_hidden_for_title.clear()
	get_tree().paused = false
	_menu_render_cut = false
	Settings.apply_quality()
	_refresh_registry()


# ------------------------------------------------------------------
# Per-frame: throttled sweeps only, no hot-loop allocations
# ------------------------------------------------------------------

func _process(delta: float) -> void:
	_update_menu_render_cut()
	if _title_mode or get_tree().paused:
		return
	_update_auto_governor(delta)
	_sweep_timer -= delta
	if _sweep_timer <= 0.0:
		_sweep_timer = SWEEP_SECONDS
		_culling_sweep()
	_registry_timer -= delta
	if _registry_timer <= 0.0:
		_registry_timer = REGISTRY_SECONDS
		_refresh_registry()


## In-game menus pause the tree but the world still rendered at full
## resolution with a shadow pass behind the panel. Cut both while
## paused; restore through Settings when gameplay resumes.
func _update_menu_render_cut() -> void:
	if _title_mode:
		return
	var paused := get_tree().paused
	if paused == _menu_render_cut:
		return
	_menu_render_cut = paused
	if paused:
		var viewport := get_viewport()
		if viewport != null:
			viewport.scaling_3d_scale = minf(viewport.scaling_3d_scale, 0.5)
			viewport.msaa_3d = Viewport.MSAA_DISABLED
		_set_sun_shadow(false)
	else:
		Settings.apply_quality()


func _set_sun_shadow(enabled: bool) -> void:
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle == null:
		return
	var sun := cycle.get_node_or_null("Sun") as DirectionalLight3D
	if sun != null:
		sun.shadow_enabled = enabled and effective_tier() >= 3


func _on_settings_changed(key: String) -> void:
	if key != "quality":
		return
	_auto_cooldown = AUTO_COOLDOWN
	_auto_window_time = 0.0
	_auto_window_frames = 0
	if not _title_mode and not get_tree().paused:
		_apply_big_mesh_ranges()
		_culling_sweep()


# ------------------------------------------------------------------
# Culling sweep
# ------------------------------------------------------------------

func _refresh_registry() -> void:
	_lights.clear()
	for node in get_tree().get_nodes_in_group("quality_lights"):
		if node is OmniLight3D:
			(node as OmniLight3D).shadow_enabled = false
			_lights.append(node)
			if not _light_base_energy.has(node):
				_light_base_energy[node] = (node as OmniLight3D).light_energy
	_actors.clear()
	for node in get_tree().get_nodes_in_group("enemies"):
		_actors.append(node)
	if _world != null:
		_collect_actors_and_labels(_world)


func _collect_actors_and_labels(node: Node) -> void:
	_labels.clear()
	_particles.clear()
	var stack: Array = [node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is Label3D:
			_labels.append(current)
		elif current is GPUParticles3D:
			_particles.append(current)
		elif current.get_script() != null \
				and String(current.get_script().resource_path) \
					.ends_with("npc.gd"):
			if current not in _actors:
				_actors.append(current)
		for child in current.get_children():
			stack.append(child)


## Nearest-N OmniLights stay on, the rest go dark; energy fades out
## over the last third of the tier range so lights never pop.
## Tier meta from the builders still applies (Settings hides
## high-tier lights on lower settings); this only caps what's left.
func _culling_sweep() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var origin := player.global_position
	var tier := effective_tier()
	_update_lights(origin, tier)
	_update_actors(origin, tier)
	_update_labels(origin, tier)
	_update_particles(origin, tier)


func _update_lights(origin: Vector3, tier: int) -> void:
	var range_m := LIGHT_RANGE[tier]
	var range_sq := range_m * range_m
	var candidates: Array = [] # [dist_sq, light]
	for light in _lights:
		if not is_instance_valid(light):
			continue
		var omni := light as OmniLight3D
		if int(omni.get_meta("tier", 0)) > tier:
			omni.visible = false
			continue
		var dist_sq := origin.distance_squared_to(omni.global_position)
		if dist_sq > range_sq:
			omni.visible = false
		else:
			candidates.append([dist_sq, omni])
	candidates.sort_custom(func(a: Array, b: Array) -> bool:
		return float(a[0]) < float(b[0]))
	var cap := LIGHT_CAP[tier]
	for i in candidates.size():
		var omni: OmniLight3D = candidates[i][1]
		if i >= cap:
			omni.visible = false
			continue
		omni.visible = true
		var base := float(_light_base_energy.get(omni, omni.light_energy))
		var fade_start := range_m * 0.66
		var dist := sqrt(float(candidates[i][0]))
		var fade := 1.0
		if dist > fade_start:
			fade = clampf(1.0 - (dist - fade_start)
				/ maxf(range_m - fade_start, 0.01), 0.0, 1.0)
		# ArtBuilder flicker rewrites light_energy every frame for
		# torch lights, so fading is best-effort there; the cap and
		# range are the real saving.
		omni.light_energy = base * fade


## Far enemies/NPCs stop processing (AI, animation, physics) until
## the player returns. Boss and horse are never slept: the boss is a
## set-piece, the horse must answer the whistle from anywhere.
func _update_actors(origin: Vector3, tier: int) -> void:
	var sleep_sq := ACTOR_SLEEP_RANGE[tier] * ACTOR_SLEEP_RANGE[tier]
	for actor in _actors:
		if not is_instance_valid(actor) or not (actor is Node3D):
			continue
		var node := actor as Node3D
		if node.is_in_group("boss") or node.is_in_group("horse"):
			continue
		var far := origin.distance_squared_to(node.global_position) > sleep_sq
		# Never sleep an enemy in combat: it must be able to turn
		# back at safe-zone gates and finish its chase logic.
		var actor_state: Variant = node.get("state")
		if actor_state != null and int(actor_state) in [2, 3]: # CHASE, ATTACK
			far = false
		if bool(_actor_sleeping.get(node, false)) == far:
			continue
		_actor_sleeping[node] = far
		node.set_process(not far)
		node.set_physics_process(not far)
		if node is CharacterBody3D:
			(node as CharacterBody3D).velocity = Vector3.ZERO


func _update_labels(origin: Vector3, tier: int) -> void:
	var range_sq := LABEL_RANGE[tier] * LABEL_RANGE[tier]
	for label in _labels:
		if not is_instance_valid(label):
			continue
		var node := label as Label3D
		# Only touch labels we hid ourselves, so gameplay code that
		# hides a nameplate (death, quest state) is never overridden.
		var hidden_by_perf := bool(node.get_meta("perf_hidden", false))
		var far := origin.distance_squared_to(node.global_position) > range_sq
		if far and node.visible:
			node.visible = false
			node.set_meta("perf_hidden", true)
		elif not far and hidden_by_perf:
			node.visible = true
			node.set_meta("perf_hidden", false)


func _update_particles(origin: Vector3, tier: int) -> void:
	var range_m := LABEL_RANGE[tier] + 8.0
	var range_sq := range_m * range_m
	for node in _particles:
		if not is_instance_valid(node):
			continue
		var particles := node as GPUParticles3D
		var near := origin.distance_squared_to(
			particles.global_position) <= range_sq
		if particles.emitting != near:
			particles.emitting = near


## Static meshes get a visibility range from their size and the
## tier: a 0.5 m barrel does not need drawing at 90 m, and 6.8k
## MeshInstances were submitting ~5k draw calls in the village.
## Characters (limbs must not pop separately), the day/night sky
## (moon/stars) and ground slabs are exempt. Ultra keeps the
## builders' original ranges. Re-applied on quality change.
func _apply_big_mesh_ranges() -> void:
	if _world == null:
		return
	var tier := effective_tier()
	# Walk state: 0 normal, 1 under a CharacterBody (uniform range
	# so the whole actor culls together), 2 exempt (sky/moon).
	var stack: Array = [[_world, 0]]
	while not stack.is_empty():
		var entry: Array = stack.pop_back()
		var current: Node = entry[0]
		var state: int = entry[1]
		if current.name == "DayNightCycle":
			state = 2
		elif current is CharacterBody3D and state == 0:
			state = 1
		if state == 1 and current is MeshInstance3D:
			var mi := current as MeshInstance3D
			if not mi.has_meta("perf_range_applied"):
				mi.set_meta("perf_range_applied", true)
				mi.set_meta("perf_range_original",
					mi.visibility_range_end)
				mi.set_meta("perf_cast_original", int(mi.cast_shadow))
			_apply_shadow_tier(mi)
			mi.visibility_range_end = ACTOR_SLEEP_RANGE[tier] + 4.0
			mi.visibility_range_end_margin = 10.0
		elif state == 0 and current is MeshInstance3D:
			_apply_mesh_range(current as MeshInstance3D, tier)
		elif state == 0 and current is MultiMeshInstance3D \
				and current.is_in_group("decor_density"):
			var mmi := current as MultiMeshInstance3D
			if not mmi.has_meta("perf_range_original"):
				mmi.set_meta("perf_range_original",
					mmi.visibility_range_end)
			mmi.visibility_range_end = [24.0, 36.0, 52.0, 70.0][tier]
			mmi.visibility_range_end_margin = 8.0
		for child in current.get_children():
			stack.append([child, state])


func _apply_mesh_range(mi: MeshInstance3D, tier: int) -> void:
	if not mi.has_meta("perf_range_applied"):
		mi.set_meta("perf_range_applied", true)
		mi.set_meta("perf_range_original", mi.visibility_range_end)
		mi.set_meta("perf_cast_original", int(mi.cast_shadow))
	_apply_shadow_tier(mi)
	var original := float(mi.get_meta("perf_range_original", 0.0))
	var size := mi.get_aabb().size
	var scaled := Vector3(size.x * absf(mi.scale.x),
		size.y * absf(mi.scale.y), size.z * absf(mi.scale.z))
	var max_dim := maxf(scaled.x, maxf(scaled.y, scaled.z))
	if scaled.y < 0.4 and maxf(scaled.x, scaled.z) > 30.0:
		return # ground/road slab: always drawn
	var cap: float
	if max_dim < 0.6:
		cap = [12.0, 20.0, 32.0, 45.0][tier]
	elif max_dim < 1.4:
		cap = [18.0, 30.0, 48.0, 65.0][tier]
	elif max_dim < 4.0:
		cap = [32.0, 50.0, 70.0, 90.0][tier]
	else:
		cap = BIG_MESH_RANGE[tier] * (1.8 if max_dim > 14.0 else 1.0)
	if original > 0.0:
		cap = minf(cap, original)
	mi.visibility_range_end = cap
	mi.visibility_range_end_margin = clampf(cap * 0.15, 4.0, 14.0)


func _apply_shadow_tier(mi: MeshInstance3D) -> void:
	var original := int(mi.get_meta("perf_cast_original",
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON))
	if original == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		return
	var size := mi.get_aabb().size
	var scaled := Vector3(size.x * absf(mi.scale.x),
		size.y * absf(mi.scale.y), size.z * absf(mi.scale.z))
	var max_dim := maxf(scaled.x, maxf(scaled.y, scaled.z))
	# Ground/road slabs never need to cast.
	var is_slab := scaled.y < 0.4 and maxf(scaled.x, scaled.z) > 4.0
	if is_slab or max_dim < SHADOW_MIN_SIZE[effective_tier()]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		mi.cast_shadow = original as GeometryInstance3D.ShadowCastingSetting


## 700 m far plane wastes depth precision; the Demon Moon sits
## ~168 m out and the star dome at 330 m, so 420 m keeps the sky.
func _clamp_camera_far() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var camera := player.get_node_or_null(
		"XROrigin3D/XRCamera3D") as Camera3D
	if camera != null and camera.far > 420.0:
		camera.far = 420.0


# ------------------------------------------------------------------
# Auto quality governor
# ------------------------------------------------------------------

## Sustained FPS under target steps the tier down; clear headroom
## steps it up (never above High automatically — Ultra is a manual
## choice). Target follows the FPS limit (30 limit => 30 target).
func _update_auto_governor(delta: float) -> void:
	# Manual tiers are respected for tier choice, but a collapse
	# to single-digit FPS (user screenshot: FPS 2) triggers an
	# emergency resolution rescue regardless of tier.
	var manual := Settings.quality >= 0
	if _auto_cooldown > 0.0:
		_auto_cooldown -= delta
		_auto_window_time = 0.0
		_auto_window_frames = 0
		return
	_auto_window_time += delta
	_auto_window_frames += 1
	if _auto_window_time < AUTO_WINDOW:
		return
	var fps := float(_auto_window_frames) / _auto_window_time
	_auto_window_time = 0.0
	_auto_window_frames = 0
	var target := 60.0
	if Settings.fps_limit > 0:
		target = float(Settings.fps_limit)
	var auto_max := 1 if OS.has_feature("mobile") else 2
	if fps < 25.0 and (manual or Settings.auto_tier == 0):
		# Already at the floor tier (or manual): cut resolution
		# in steps until frames recover. Smoothness is #1.
		# v0.3.8: rescue starts at 25 FPS (user saw 12 in village).
		var next_scale := 0.75 if Settings.emergency_scale > 0.8 else 0.62
		if fps < 15.0:
			next_scale = 0.55
		if fps < 10.0:
			next_scale = 0.48
		if next_scale < Settings.emergency_scale:
			Settings.emergency_scale = next_scale
			_auto_cooldown = AUTO_COOLDOWN
			Settings.apply_quality()
	elif fps >= 45.0 and Settings.emergency_scale < 1.0:
		Settings.emergency_scale = 1.0
		Settings.apply_quality()
	if not manual and fps < target * 0.88 and Settings.auto_tier > 0:
		# Very slow (the 5-17 FPS phone report): drop two tiers
		# at once instead of crawling down one window at a time.
		Settings.auto_tier = maxi(0, Settings.auto_tier
			- (2 if fps < 25.0 else 1))
		_auto_good_windows = 0
		_auto_cooldown = AUTO_COOLDOWN
		Settings.apply_quality()
		_apply_big_mesh_ranges()
		_culling_sweep()
	elif not manual and fps >= target - 1.0 and Settings.auto_tier < auto_max \
			and Engine.max_fps != 0:
		# Step up only on sustained, cap-proven headroom: two
		# consecutive full-FPS windows, then a long cooldown.
		_auto_good_windows += 1
		if _auto_good_windows >= 2:
			_auto_good_windows = 0
			Settings.auto_tier += 1
			_auto_cooldown = AUTO_UP_COOLDOWN
			Settings.apply_quality()
			_apply_big_mesh_ranges()
			_culling_sweep()
	else:
		_auto_good_windows = 0
