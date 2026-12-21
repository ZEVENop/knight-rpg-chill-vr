extends SceneTree
## CC0 PBR + HDRI integration probe (headless):
##   godot --headless --path . --script res://tools/probe_pbr_cc0.gd
## Checks tier buckets (Low 1K albedo only, Medium 1K+detail,
## High/Ultra 2K+AO), in-place refresh of live materials,
## procedural fallback, and HDRI sky bind/unbind by tier.

var _fails: int = 0


func _check(label: String, ok: bool, detail: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + label
		+ (" | " + detail if detail != "" else ""))
	if not ok:
		_fails += 1


func _path(tex: Texture2D) -> String:
	return tex.resource_path if tex != null else "<null>"


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var settings: Node = root.get_node("Settings")

	# --- Low: 1K albedo only, detail unbound -------------------
	settings.quality = 0
	settings.apply_quality()
	var cobble := PixelMaterials.named("cobble", Vector3(4, 4, 1))
	_check("low cobble albedo 1k",
		"cobblestone_floor_04_diffuse_1k" in _path(cobble.albedo_texture),
		_path(cobble.albedo_texture))
	_check("low normal unbound", cobble.normal_texture == null)
	_check("low roughness unbound", cobble.roughness_texture == null)
	_check("low ao unbound", cobble.ao_texture == null)
	_check("pbr linear aniso filter",
		cobble.texture_filter
			== BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC)

	# --- Medium: same live material gains 1K detail ------------
	settings.quality = 1
	settings.apply_quality()
	_check("medium normal bound (in place)",
		"cobblestone_floor_04_nor_gl_1k" in _path(cobble.normal_texture),
		_path(cobble.normal_texture))
	_check("medium roughness bound",
		"cobblestone_floor_04_rough_1k" in _path(cobble.roughness_texture))
	_check("medium ao still unbound", cobble.ao_texture == null)
	var armor := PixelMaterials.named("armor")
	_check("armor metal_plate albedo",
		"metal_plate_diffuse" in _path(armor.albedo_texture),
		_path(armor.albedo_texture))
	_check("armor metallic map bound", armor.metallic_texture != null,
		_path(armor.metallic_texture))
	_check("armor metallic scalar", armor.metallic >= 0.75,
		str(armor.metallic))

	# --- High: 2K + AO where the set has them ------------------
	settings.quality = 2
	settings.apply_quality()
	_check("high cobble albedo 2k (in place)",
		"cobblestone_floor_04_diffuse_2k" in _path(cobble.albedo_texture),
		_path(cobble.albedo_texture))
	_check("high normal 2k bound",
		"nor_gl_2k" in _path(cobble.normal_texture))
	_check("high ao bound",
		"cobblestone_floor_04_ao_2k" in _path(cobble.ao_texture),
		_path(cobble.ao_texture))
	var castle := PixelMaterials.named("castle_stone", Vector3(2, 1, 1))
	_check("high castle_brick 2k",
		"castle_brick_01_diffuse_2k" in _path(castle.albedo_texture))
	var grass := PixelMaterials.named("grass", Vector3(8, 8, 1))
	_check("high forest_ground 2k",
		"forest_ground_04_diffuse_2k" in _path(grass.albedo_texture))
	# 1K-only sets stay 1K on High, detail still bound.
	var expected := {
		"bark": "bark_brown_02", "wood_planks": "wood_planks_dirt",
		"shingles": "roof_slates_02", "rock": "rock_face_03",
		"dirt_road": "brown_mud_02", "dungeon": "mossy_brick",
		"mossy": "mossy_brick",
		"fortress_floor": "cobblestone_large_01",
		"dark_wood": "dark_wood", "stone_brick": "stone_wall",
		"rusty_metal": "rusty_metal_02",
	}
	for tex_name in expected:
		var mat := PixelMaterials.named(tex_name, Vector3(3, 3, 1))
		_check("map %s -> %s" % [tex_name, expected[tex_name]],
			expected[tex_name] in _path(mat.albedo_texture)
				and mat.normal_texture != null,
			_path(mat.albedo_texture))

	# --- Procedural fallback names stay pixel/nearest ----------
	var marble := PixelMaterials.named("marble_checker")
	_check("marble procedural nearest",
		marble.texture_filter
			== BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			and not marble.has_meta("pm_pbr_name"))
	var window := PixelMaterials.named("window_glow", Vector3.ONE,
		Color.WHITE, 1.0)
	_check("window_glow procedural unshaded",
		window.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED)

	# --- Back to Low: detail unbinds again ---------------------
	settings.quality = 0
	settings.apply_quality()
	_check("low again normal unbound", cobble.normal_texture == null)
	_check("low again albedo back to 1k",
		"diffuse_1k" in _path(cobble.albedo_texture))

	# --- HDRI sky by tier --------------------------------------
	var cycle: Node = load("res://scripts/world/day_night_cycle.gd").new()
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	cycle.add_child(sun)
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	cycle.add_child(world_env)
	root.add_child(cycle)
	await process_frame
	await process_frame
	var sky_mat: ShaderMaterial = world_env.environment.sky.sky_material
	settings.quality = 2
	settings.apply_quality()
	cycle.refresh_glow()
	var amount := float(sky_mat.get_shader_parameter("hdri_amount"))
	var day_pano: Texture2D = sky_mat.get_shader_parameter("day_pano")
	_check("high hdri_amount > 0", amount > 0.5, str(amount))
	_check("high day pano overcast 2k",
		day_pano != null and day_pano.get_width() == 2048
			and "overcast_soil" in day_pano.resource_path,
		_path(day_pano))
	_check("sky reflections source",
		world_env.environment.reflected_light_source
			== Environment.REFLECTION_SOURCE_SKY)
	_check("ambient stays colour (no wash)",
		world_env.environment.ambient_light_source
			== Environment.AMBIENT_SOURCE_COLOR)
	_check("aces kept",
		world_env.environment.tonemap_mode
			== Environment.TONE_MAPPER_ACES)
	settings.quality = 3
	settings.apply_quality()
	cycle.refresh_glow()
	var dusk_pano: Texture2D = sky_mat.get_shader_parameter("dusk_pano")
	_check("ultra dusk pano kloppenheim",
		dusk_pano != null and "kloppenheim" in dusk_pano.resource_path,
		_path(dusk_pano))
	settings.quality = 0
	settings.apply_quality()
	cycle.refresh_glow()
	amount = float(sky_mat.get_shader_parameter("hdri_amount"))
	_check("low hdri_amount 0 (procedural)", amount == 0.0, str(amount))
	# Moon/stars/fog still driven by the cycle.
	cycle.set_time_hours(23.0)
	_check("night darkness", cycle.darkness_factor() > 0.9,
		str(cycle.darkness_factor()))
	_check("fog still enabled", world_env.environment.fog_enabled)
	cycle.set_time_hours(12.0)
	_check("day darkness 0", cycle.darkness_factor() < 0.05,
		str(cycle.darkness_factor()))

	print("PROBE DONE fails=%d" % _fails)
	quit(1 if _fails > 0 else 0)
