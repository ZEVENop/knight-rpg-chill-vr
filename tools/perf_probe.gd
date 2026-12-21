extends SceneTree
## Dev-only performance probe (xvfb, software GL — numbers are
## RELATIVE, not phone FPS):
##   xvfb-run godot --path . --resolution 1280x720 \
##       --script res://tools/perf_probe.gd -- [--shots]
## Prints node/light/body counts, world-build time, and frame time /
## draw calls at title, village, forest and night per quality tier.

var _main: Node
var _player: Node
var _cycle: Node
var _settings: Node
var _shots: bool = false


func _initialize() -> void:
	_shots = "--shots" in OS.get_cmdline_user_args()
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var t0 := Time.get_ticks_msec()
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	var t1 := Time.get_ticks_msec()
	root.add_child(_main) # _ready: pixel materials + ArtBuilder world
	var t2 := Time.get_ticks_msec()
	print("BUILD instantiate_ms=", t1 - t0, " ready_world_ms=", t2 - t1)
	await process_frame
	await physics_frame
	_player = get_first_node_in_group("player")
	_cycle = get_first_node_in_group("day_night")
	_settings = root.get_node("Settings")
	_counts()
	# Title state exactly as the game shows it.
	_place(Vector3(0, 1.2, 166), 0.0)
	if _cycle != null and _cycle.has_method("set_time_hours"):
		_cycle.set_time_hours(10.0)
	if _main.get("_touch_layer") != null:
		_main.show_title_for_capture()
	else:
		print("WARN title flow unavailable (world build error?)")
	await _measure("title")
	if _shots:
		await _save_shot("user://shots/perf_title.png")
	if "--title-only" in OS.get_cmdline_user_args():
		print("PROBE_DONE")
		quit()
		return
	# Gameplay states.
	if _main.has_method("_begin_gameplay") and _main.get("_touch_layer") != null:
		_main._begin_gameplay()
	var title := _main.get_node_or_null("TitleScreen")
	if title != null:
		title.hide_title()
	paused = false
	if "--village-shot" in OS.get_cmdline_user_args():
		_cycle.set_time_hours(10.0)
		_place(Vector3(0, 1.2, 164), 0.0)
		for quality in [0, 1, 2]:
			_settings.set_value("quality", quality)
			_diag("village_q%d" % quality)
			await _measure("village_q%d" % quality)
			if quality == 2:
				await _save_shot("user://shots/perf_village_high.png")
		_cycle.set_time_hours(22.5)
		_settings.set_value("quality", 0)
		await _measure("night_village_q0")
		_settings.set_value("quality", 1)
		await _measure("night_q1")
		# FPS-2 spot: night north road in rain, Low + Medium.
		var weather: Node = get_first_node_in_group("weather_system_v2")
		if weather != null:
			weather.set("force_rain", true)
		_place(Vector3(0, 1.2, 132), 0.0)
		_settings.set_value("quality", 0)
		await _measure("night_road_rain_q0")
		_settings.set_value("quality", 1)
		await _measure("night_road_rain_q1")
		if weather != null:
			weather.set("force_rain", false)
		_cycle.set_time_hours(10.0)
		paused = true
		await _measure("paused_menu")
		paused = false
		print("PROBE_DONE")
		quit()
		return
	for quality in [1, 2]:
		_settings.set_value("quality", quality)
		_cycle.set_time_hours(10.0)
		_place(Vector3(0, 1.2, 164), 0.0)
		await _measure("village_q%d" % quality)
		if _shots and quality == 2:
			await _save_shot("user://shots/perf_village_high.png")
		_place(Vector3(38, 1.2, 96), deg_to_rad(-72))
		await _measure("forest_q%d" % quality)
		_cycle.set_time_hours(22.5)
		_place(Vector3(0, 1.2, 164), 0.0)
		await _measure("night_q%d" % quality)
	# Menu pause cost (shop/map/pause all set tree paused).
	_cycle.set_time_hours(10.0)
	_place(Vector3(0, 1.2, 164), 0.0)
	paused = true
	await _measure("paused_menu")
	paused = false
	print("PROBE_DONE")
	quit()


func _counts() -> void:
	var tally := {}
	var stack: Array = [_main]
	var total := 0
	var multimesh_instances := 0
	var scripted := 0
	var shadow_casters := 0
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		total += 1
		var cls := node.get_class()
		tally[cls] = int(tally.get(cls, 0)) + 1
		if node.get_script() != null:
			scripted += 1
		if node is MultiMeshInstance3D:
			var mm := (node as MultiMeshInstance3D).multimesh
			if mm != null:
				multimesh_instances += mm.instance_count
		if node is GeometryInstance3D and (node as GeometryInstance3D) \
				.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			shadow_casters += 1
		for child in node.get_children():
			stack.append(child)
	print("COUNTS total_nodes=", total, " scripted=", scripted,
		" multimesh_instances=", multimesh_instances,
		" shadow_casters=", shadow_casters)
	var keys := tally.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		return int(tally[a]) > int(tally[b]))
	for key in keys:
		if int(tally[key]) >= 3:
			print("  ", key, "=", tally[key])
	print("GROUPS quality_lights=", get_nodes_in_group("quality_lights").size(),
		" decor_density=", get_nodes_in_group("decor_density").size(),
		" enemies=", get_nodes_in_group("enemies").size())


func _place(pos: Vector3, yaw: float) -> void:
	if _player == null:
		return
	_player.global_position = pos
	_player.rotation.y = yaw
	_player.velocity = Vector3.ZERO


func _measure(label: String) -> void:
	for i in 6:
		await process_frame
	var frames := 16
	var t0 := Time.get_ticks_usec()
	for i in frames:
		await process_frame
	var elapsed_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var draw_calls := RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var objects := RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	var primitives := RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	print("PERF ", label,
		" frame_ms=", snappedf(elapsed_ms / frames, 0.01),
		" fps=", snappedf(1000.0 * frames / elapsed_ms, 0.1),
		" draw_calls=", draw_calls, " objects=", objects,
		" primitives=", primitives,
		" process_ms=", snappedf(Performance.get_monitor(
			Performance.TIME_PROCESS) * 1000.0, 0.01),
		" physics_ms=", snappedf(Performance.get_monitor(
			Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01),
		" scale=", root.scaling_3d_scale)


func _save_shot(path: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://shots")
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(path)
	print("SHOT ", path, " -> ", ProjectSettings.globalize_path(path))


## How many meshes carry a visibility range / cast shadows now.
func _diag(label: String) -> void:
	var ranged := 0
	var unranged := 0
	var casters := 0
	var stack: Array = [_main]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.visibility_range_end > 0.0:
				ranged += 1
			else:
				unranged += 1
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				casters += 1
		for child in node.get_children():
			stack.append(child)
	print("DIAG ", label, " ranged=", ranged, " unranged=", unranged,
		" casters=", casters)
