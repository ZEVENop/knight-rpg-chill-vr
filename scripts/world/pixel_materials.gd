class_name PixelMaterials
extends RefCounted
## PixelMaterials — CC0 PBR surfaces + procedural pixel textures.
##
## Stone/grass/wood/armor/roof/rock/road names (see PBR_MAP)
## use Poly Haven CC0 PBR sets from assets/textures/pbr/ with
## linear mipmap filtering, tier-scaled (Low 1K albedo only,
## Medium 1K + normal/roughness, High/Ultra 2K + AO where
## available). Everything else (stained glass, carpet, marble,
## doors, banners, windows...) is still painted pixel by pixel
## in code at 64-256px with nearest filtering, and the painters
## remain the fallback if a PBR file is missing. Materials and
## textures are cached and shared.
##
## v0.3.1 palette: earthy, desaturated, darker — moody dark-
## fantasy daytime instead of neon cartoon green/blue. Warm
## window/lantern glow is pushed the other way so it reads
## against the muted day.
##
## Main entry point: PixelMaterials.named("stone_brick", uv_scale)
## Legacy entry point: PixelMaterials.make(base, accent, pattern)
## for scene-builder metadata tags.

static var _material_cache: Dictionary = {}
static var _texture_cache: Dictionary = {}
static var _normal_cache: Dictionary = {}
static var _rough_cache: Dictionary = {}
## Detail maps (normal + roughness variation) are Medium+;
## Settings.apply_quality() flips this and Low unbinds them.
static var _detail_enabled: bool = true

## Textures that get procedural detail maps, with normal strength.
## Stone/armor/wood/castle floors per v0.3.9 spec; unshaded glow
## textures (windows, stained glass) deliberately excluded.
## (PBR-backed names below only use these if the CC0 files are
## missing and the procedural fallback paints the albedo.)
const DETAIL_STRENGTH: Dictionary = {
	"stone_brick": 2.2, "castle_stone": 2.0, "cobble": 2.4,
	"rock": 2.0, "armor": 1.1, "gold": 0.8, "wood_planks": 1.6,
	"door": 1.6, "marble_checker": 0.7, "marble_white": 0.7,
	"plaster_timber": 1.2, "shingles": 1.5, "bark": 1.8,
	"dirt_road": 1.4, "grass": 1.2, "terrain": 1.2, "road": 2.4,
	"dungeon": 2.0, "mossy": 2.0, "mossy_brick": 2.0,
	"dark_wood": 1.6, "fortress_floor": 2.0, "cobble_large": 2.0,
	"mountain": 2.0, "mountains": 2.0, "dirt": 1.4,
	"trail": 1.4, "trails": 1.4, "rusty_metal": 1.1,
	"armor_rusty": 1.1,
}

## CC0 PBR sets (Poly Haven, assets/textures/pbr/<set>/):
## name -> [set, moody tint, normal_scale, metallic].
## The moody tint cools/darkens the bright warm Poly Haven
## albedo toward the v0.3.9 desaturated palette (the global
## adjustment saturation does the rest); it multiplies the
## caller's tint. Tier buckets: Low = 1K albedo only,
## Medium = 1K + normal/roughness, High/Ultra = 2K where the
## set has it (cobble/castle/stone/forest) + AO. Sets without
## a 2K variant stay 1K on every tier. Missing files fall back
## to the procedural painter + procedural detail maps.
const PBR_DIR := "res://assets/textures/pbr/"
const PBR_MAP: Dictionary = {
	"cobble": ["cobblestone_floor_04", Color(0.55, 0.58, 0.63), 0.9, 0.0],
	"road": ["cobblestone_floor_04", Color(0.55, 0.58, 0.63), 0.9, 0.0],
	"castle_stone": ["castle_brick_01", Color(0.64, 0.68, 0.74), 0.85, 0.0],
	"stone_brick": ["stone_wall", Color(0.58, 0.62, 0.68), 0.9, 0.0],
	"dungeon": ["mossy_brick", Color(1.12, 1.18, 1.05), 0.9, 0.0],
	"mossy": ["mossy_brick", Color(1.12, 1.18, 1.05), 0.9, 0.0],
	"mossy_brick": ["mossy_brick", Color(1.12, 1.18, 1.05), 0.9, 0.0],
	"grass": ["forest_ground_04", Color(0.82, 0.88, 0.80), 0.7, 0.0],
	"terrain": ["forest_ground_04", Color(0.82, 0.88, 0.80), 0.7, 0.0],
	"bark": ["bark_brown_02", Color(0.80, 0.82, 0.84), 1.0, 0.0],
	"wood_planks": ["wood_planks_dirt", Color(0.72, 0.74, 0.78), 0.8, 0.0],
	"armor": ["metal_plate", Color(1.18, 1.24, 1.38), 0.7, 0.8],
	"rusty_metal": ["rusty_metal_02", Color(0.70, 0.72, 0.78), 0.8, 0.55],
	"armor_rusty": ["rusty_metal_02", Color(0.70, 0.72, 0.78), 0.8, 0.55],
	"shingles": ["roof_slates_02", Color(0.60, 0.64, 0.72), 0.9, 0.0],
	"rock": ["rock_face_03", Color(0.66, 0.70, 0.76), 1.0, 0.0],
	"mountain": ["rock_face_03", Color(0.66, 0.70, 0.76), 1.0, 0.0],
	"mountains": ["rock_face_03", Color(0.66, 0.70, 0.76), 1.0, 0.0],
	"dirt_road": ["brown_mud_02", Color(0.84, 0.86, 0.88), 0.8, 0.0],
	"dirt": ["brown_mud_02", Color(0.84, 0.86, 0.88), 0.8, 0.0],
	"trail": ["brown_mud_02", Color(0.84, 0.86, 0.88), 0.8, 0.0],
	"trails": ["brown_mud_02", Color(0.84, 0.86, 0.88), 0.8, 0.0],
	"fortress_floor": ["cobblestone_large_01", Color(0.64, 0.67, 0.72), 0.9, 0.0],
	"cobble_large": ["cobblestone_large_01", Color(0.64, 0.67, 0.72), 0.9, 0.0],
	"dark_wood": ["dark_wood", Color(0.92, 1.02, 1.08), 0.8, 0.0],
}
static var _pbr_tex_cache: Dictionary = {}
## Bucket the cached materials were last refreshed to (-1 none).
static var _pbr_bucket: int = -1


# ------------------------------------------------------------------
# Public API
# ------------------------------------------------------------------

## Named detailed texture. uv repeats the texture across a face;
## tint multiplies the albedo; emission > 0 makes it glow with its
## own texture (stained glass, windows, lava...).
static func named(tex_name: String, uv: Vector3 = Vector3.ONE,
		tint: Color = Color.WHITE, emission: float = 0.0) -> StandardMaterial3D:
	# Cache key carries the PBR tier bucket: a material built on
	# Low (1K albedo only) must not be handed out on High (2K +
	# AO), and vice versa. Tier changes also refresh every
	# cached material in place (set_detail_maps_enabled), since
	# live meshes keep holding the material they were built with.
	var bucket := _bucket()
	var key := "named|%s|%s|%s|%.2f|b%d" % [tex_name, uv,
		tint.to_html(), emission, bucket]
	if _material_cache.has(key):
		return _material_cache[key]
	var material := StandardMaterial3D.new()
	var pbr: Dictionary = _pbr_textures(tex_name, bucket) \
		if PBR_MAP.has(tex_name) else {}
	if not pbr.is_empty():
		# Real PBR: linear filtering + mipmaps (nearest is for
		# the pixel-art painters only), moody tint over caller.
		material.albedo_texture = pbr["albedo"]
		material.albedo_color = tint * (PBR_MAP[tex_name][1] as Color)
		material.texture_filter = \
			BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC \
			if bucket >= 2 else \
			BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		material.metallic = float(PBR_MAP[tex_name][3])
		# Roughness map holds absolute values: scalar stays 1.
		material.roughness = 1.0 if pbr.has("rough") else 0.92
		material.set_meta("pm_pbr_name", tex_name)
	else:
		material.albedo_texture = _texture(tex_name)
		material.albedo_color = tint
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		material.roughness = 0.92
	material.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
	material.uv1_scale = uv
	match tex_name:
		"armor", "gold":
			# PBR armor keeps its map-driven metallic/roughness.
			if pbr.is_empty():
				material.metallic = 0.65
				material.roughness = 0.38
		"marble_checker", "marble_white":
			material.roughness = 0.42
		"water", "waterfall":
			material.roughness = 0.18
			material.metallic = 0.1
		"stained_glass", "window_glow":
			# Arched gothic shape: transparent corners scissored.
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			material.alpha_scissor_threshold = 0.5
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		"banner", "banner_blue":
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			material.alpha_scissor_threshold = 0.5
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emission > 0.0:
		# Lantern/window warmth must survive the moodier day.
		if tex_name == "window_glow":
			emission *= 1.45
		material.emission_enabled = true
		material.emission_texture = material.albedo_texture
		material.emission = Color.WHITE
		material.emission_energy_multiplier = emission
	_apply_detail_maps(material, tex_name)
	_material_cache[key] = material
	return material


## Bind (or stash for later) the cached normal + roughness maps
## for a detail texture. Roughness map is a variation factor
## multiplied by material.roughness, so the scalar is raised to
## the top of the wanted range first (armor 0.30..0.55 etc.).
static func _apply_detail_maps(material: StandardMaterial3D,
		tex_name: String) -> void:
	if material.has_meta("pm_pbr_name"):
		_apply_pbr_maps(material, _bucket())
		return
	if not DETAIL_STRENGTH.has(tex_name):
		return
	if material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return
	var normal := _normal_texture(tex_name)
	var rough := _roughness_texture(tex_name)
	material.set_meta("pm_normal", normal)
	material.set_meta("pm_rough", rough)
	material.set_meta("pm_normal_scale",
		clampf(float(DETAIL_STRENGTH[tex_name]) * 0.55, 0.3, 1.4))
	match tex_name:
		"armor":
			material.roughness = 0.55
		"gold":
			material.roughness = 0.5
		"marble_checker", "marble_white":
			material.roughness = 0.55
		_:
			material.roughness = maxf(material.roughness, 0.98)
	if _detail_enabled:
		_bind_detail_maps(material)


static func _meta_tex(material: StandardMaterial3D,
		key: String) -> Texture2D:
	if not material.has_meta(key):
		return null
	return material.get_meta(key) as Texture2D


static func _bind_detail_maps(material: StandardMaterial3D) -> void:
	material.normal_texture = _meta_tex(material, "pm_normal")
	material.normal_scale = float(material.get_meta("pm_normal_scale")) \
		if material.has_meta("pm_normal_scale") else 1.0
	material.roughness_texture = _meta_tex(material, "pm_rough")
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	# PBR-only maps (procedural materials never stash these).
	material.ao_texture = _meta_tex(material, "pm_ao")
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.ao_light_affect = 0.5
	material.metallic_texture = _meta_tex(material, "pm_metal")
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED


static func _unbind_detail_maps(material: StandardMaterial3D) -> void:
	material.normal_texture = null
	material.roughness_texture = null
	material.ao_texture = null
	material.metallic_texture = null


# ------------------------------------------------------------------
# CC0 PBR (Poly Haven) loading + tier buckets
# ------------------------------------------------------------------

## Live quality tier from the Settings autoload (0 Low ..
## 3 Ultra). Static code has no node, so go through the main
## loop; Medium is the safe default before Settings exists.
static func _tier() -> int:
	var loop := Engine.get_main_loop() as SceneTree
	if loop != null and loop.root != null:
		var settings := loop.root.get_node_or_null("Settings")
		if settings != null and settings.has_method("effective_tier"):
			return clampi(int(settings.effective_tier()), 0, 3)
	return 1


## 0 = Low (1K albedo, no detail), 1 = Medium (1K + detail),
## 2 = High/Ultra (2K + AO where the set provides them).
static func _bucket() -> int:
	return mini(_tier(), 2)


static func _pbr_load(set_name: String, suffix: String,
		bucket: int) -> Texture2D:
	# Prefer the bucket resolution, fall back to the other one
	# (1K-only sets on High, metal map which only ships 1K...).
	var order: Array = ["1k"] # v0.4.5: 2K sets removed for APK size
	for res in order:
		var path := "%s%s/%s_%s_%s.jpg" % [PBR_DIR, set_name,
			set_name, suffix, res]
		if _pbr_tex_cache.has(path):
			if _pbr_tex_cache[path] != null:
				return _pbr_tex_cache[path]
			continue
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
		_pbr_tex_cache[path] = tex
		if tex != null:
			return tex
	return null


## Map bundle for a PBR name at a bucket; {} when the albedo
## file is missing (caller falls back to the procedural
## painter). AO only loads on High/Ultra, per the tier spec.
static func _pbr_textures(tex_name: String, bucket: int) -> Dictionary:
	var set_name := String(PBR_MAP[tex_name][0])
	var albedo := _pbr_load(set_name, "diffuse", bucket)
	if albedo == null:
		return {}
	var maps := {"albedo": albedo}
	# v0.4.1 strict tiers (FPS 8-9 daytime fix): Low loads the
	# 1K albedo ONLY (normal/rough/metal were loaded + uploaded
	# even though unbound); Medium adds the 1K normal only;
	# High/Ultra get 2K normal+rough+AO+metal.
	if bucket >= 1:
		var normal := _pbr_load(set_name, "nor_gl", bucket)
		if normal != null:
			maps["normal"] = normal
	if bucket >= 2:
		var rough := _pbr_load(set_name, "rough", bucket)
		if rough != null:
			maps["rough"] = rough
		var ao := _pbr_load(set_name, "ao", bucket)
		if ao != null:
			maps["ao"] = ao
		var metal := _pbr_load(set_name, "metal", bucket)
		if metal != null:
			maps["metal"] = metal
	return maps


## (Re)point a PBR material at a bucket's maps, in place, so
## live meshes pick up tier changes. Detail maps bind only
## when enabled (Medium+); Low keeps the 1K albedo alone.
static func _apply_pbr_maps(material: StandardMaterial3D,
		bucket: int) -> void:
	var tex_name := String(material.get_meta("pm_pbr_name"))
	var maps := _pbr_textures(tex_name, bucket)
	if maps.is_empty():
		return # files vanished; keep whatever is bound
	material.albedo_texture = maps["albedo"]
	material.texture_filter = \
		BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC \
		if bucket >= 2 else \
		BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if material.emission_enabled:
		material.emission_texture = maps["albedo"]
	material.set_meta("pm_normal", maps.get("normal"))
	material.set_meta("pm_rough", maps.get("rough"))
	material.set_meta("pm_ao", maps.get("ao"))
	material.set_meta("pm_metal", maps.get("metal"))
	material.set_meta("pm_normal_scale",
		float(PBR_MAP[tex_name][2]))
	material.metallic = float(PBR_MAP[tex_name][3])
	material.roughness = 1.0 if maps.has("rough") else 0.92
	if _detail_enabled and bucket >= 1:
		_bind_detail_maps(material)
	else:
		_unbind_detail_maps(material)


## Tier switch from Settings.apply_quality() (also driven by
## the Auto FPS governor): Low unbinds detail maps from every
## cached material (saves the fragment fetches); Medium+
## rebinds. PBR materials additionally swap resolution bucket
## in place (1K <-> 2K+AO), so Medium->High upgrades the live
## world even though detail stays enabled across that step.
static func set_detail_maps_enabled(enabled: bool) -> void:
	var bucket := _bucket()
	if _detail_enabled == enabled and _pbr_bucket == bucket:
		return # named() already honours the current state
	_detail_enabled = enabled
	_pbr_bucket = bucket
	for material in _material_cache.values():
		var mat := material as StandardMaterial3D
		if mat == null:
			continue
		if mat.has_meta("pm_pbr_name"):
			_apply_pbr_maps(mat, bucket)
		elif mat.has_meta("pm_normal"):
			if enabled:
				_bind_detail_maps(mat)
			else:
				_unbind_detail_maps(mat)


## Height (albedo luminance) -> tangent-space normal map, Sobel
## gradient with wrap-around so the pixel texture still tiles.
## Generated once per texture name and shared by every variant.
static func _normal_texture(tex_name: String) -> ImageTexture:
	if _normal_cache.has(tex_name):
		return _normal_cache[tex_name]
	var albedo := _texture(tex_name).get_image()
	var w := albedo.get_width()
	var h := albedo.get_height()
	var strength := float(DETAIL_STRENGTH.get(tex_name, 1.5))
	var image := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		for x in w:
			var dx := (_height(albedo, x + 1, y, w, h)
				- _height(albedo, x - 1, y, w, h)) * strength
			var dy := (_height(albedo, x, y + 1, w, h)
				- _height(albedo, x, y - 1, w, h)) * strength
			var n := Vector3(-dx, dy, 1.0).normalized()
			image.set_pixel(x, y, Color(n.x * 0.5 + 0.5,
				n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_normal_cache[tex_name] = texture
	return texture


## Roughness variation: recessed/dark texels rougher, bright
## worn texels smoother, plus a whisper of deterministic grain.
## Values are a 0.55..1.0 factor on material.roughness.
static func _roughness_texture(tex_name: String) -> ImageTexture:
	if _rough_cache.has(tex_name):
		return _rough_cache[tex_name]
	var albedo := _texture(tex_name).get_image()
	var w := albedo.get_width()
	var h := albedo.get_height()
	var rng := _rng("rough|" + tex_name)
	var image := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		for x in w:
			var lum := _height(albedo, x, y, w, h)
			var factor := clampf(1.02 - lum * 0.42
				+ rng.randf_range(-0.05, 0.05), 0.55, 1.0)
			image.set_pixel(x, y, Color(factor, factor, factor))
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_rough_cache[tex_name] = texture
	return texture


static func _height(image: Image, x: int, y: int,
		w: int, h: int) -> float:
	var c := image.get_pixel(posmod(x, w), posmod(y, h))
	return c.r * 0.299 + c.g * 0.587 + c.b * 0.114


static func flat(color: Color, emission: float = 0.0) -> StandardMaterial3D:
	var key := "flat|%s|%.2f" % [color.to_html(), emission]
	if _material_cache.has(key):
		return _material_cache[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	_material_cache[key] = material
	return material


## Legacy two-colour patterns from scene metadata, now at 64px with
## shading and speckle instead of flat 16px noise.
static func make(base: Color, accent: Color, pattern: String = "noise") -> StandardMaterial3D:
	var key := "make|%s|%s|%s" % [base.to_html(), accent.to_html(), pattern]
	if _material_cache.has(key):
		return _material_cache[key]
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	for y in size:
		for x in size:
			var c := base
			match pattern:
				"checker":
					var cell := (x / 16 + y / 16) % 2 == 0
					c = accent if cell else base
					if x % 16 == 0 or y % 16 == 0:
						c = c.darkened(0.25)
				"brick":
					var row := y / 10
					var offset := 16 if row % 2 == 0 else 0
					if y % 10 < 2 or (x + offset) % 32 < 2:
						c = accent
					else:
						c = base.lerp(accent, rng.randf() * 0.35)
						if y % 10 == 2:
							c = c.lightened(0.12)
				"planks":
					c = base.lerp(accent, rng.randf() * 0.3)
					if y % 16 < 2:
						c = accent.darkened(0.2)
					elif (x * 7 + y * 13) % 29 == 0:
						c = c.darkened(0.18)
				_:
					c = base.lerp(accent, rng.randf() * 0.45)
			image.set_pixel(x, y, c)
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	material.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
	material.uv1_scale = Vector3(4, 4, 4)
	material.roughness = 0.92
	_material_cache[key] = material
	return material


# ------------------------------------------------------------------
# Texture painting helpers
# ------------------------------------------------------------------

static func _texture(tex_name: String) -> ImageTexture:
	if _texture_cache.has(tex_name):
		return _texture_cache[tex_name]
	var image: Image
	match tex_name:
		"stone_brick": image = _paint_stone_brick()
		"castle_stone": image = _paint_castle_stone()
		"stained_glass": image = _paint_stained_glass()
		"carpet": image = _paint_carpet()
		"marble_checker": image = _paint_marble(true)
		"marble_white": image = _paint_marble(false)
		"wood_planks": image = _paint_wood()
		"door": image = _paint_door()
		"shingles": image = _paint_shingles()
		"grass": image = _paint_grass()
		"dirt_road": image = _paint_dirt()
		"banner": image = _paint_banner(Color(0.30, 0.07, 0.09))
		"banner_blue": image = _paint_banner(Color(0.10, 0.15, 0.30))
		"armor": image = _paint_armor()
		"gold": image = _paint_gold()
		"tabard": image = _paint_tabard()
		"plaster_timber": image = _paint_plaster()
		"leaves": image = _paint_leaves(Color(0.13, 0.20, 0.13))
		"pine": image = _paint_leaves(Color(0.08, 0.16, 0.12))
		"bark": image = _paint_bark()
		"water": image = _paint_water(false)
		"waterfall": image = _paint_water(true)
		"rock": image = _paint_rock()
		"window_glow": image = _paint_window()
		"awning": image = _paint_awning()
		"cobble": image = _paint_cobble()
		"shield_face": image = _paint_shield()
		# PBR-name aliases, painted only if the CC0 files are
		# missing (fallback keeps a text-only clone playable).
		"road", "fortress_floor", "cobble_large":
			image = _paint_cobble()
		"dungeon", "mossy", "mossy_brick":
			image = _paint_stone_brick()
		"terrain": image = _paint_grass()
		"mountain", "mountains": image = _paint_rock()
		"dark_wood": image = _paint_wood()
		"dirt", "trail", "trails": image = _paint_dirt()
		"rusty_metal", "armor_rusty": image = _paint_armor()
		_: image = _paint_rock()
	# Mipmaps: distant pixel textures stop shimmering and cost less
	# texture bandwidth; +33% of a few hundred KB total.
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_texture_cache[tex_name] = texture
	return texture


static func _img(w: int, h: int, fill: Color) -> Image:
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	image.fill(fill)
	return image


static func _px(image: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < image.get_width() and y < image.get_height():
		image.set_pixel(x, y, c)


static func _rect(image: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			_px(image, xx, yy, c)


static func _frame(image: Image, x: int, y: int, w: int, h: int, c: Color, t: int = 1) -> void:
	_rect(image, x, y, w, t, c)
	_rect(image, x, y + h - t, w, t, c)
	_rect(image, x, y, t, h, c)
	_rect(image, x + w - t, y, t, h, c)


static func _diamond(image: Image, cx: int, cy: int, r: int, c: Color) -> void:
	for dy in range(-r, r + 1):
		var half := r - absi(dy)
		for dx in range(-half, half + 1):
			_px(image, cx + dx, cy + dy, c)


static func _circle(image: Image, cx: int, cy: int, r: int, c: Color, filled: bool = true) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var d := dx * dx + dy * dy
			if filled and d <= r * r:
				_px(image, cx + dx, cy + dy, c)
			elif not filled and d <= r * r and d >= (r - 2) * (r - 2):
				_px(image, cx + dx, cy + dy, c)


static func _speckle(image: Image, rng: RandomNumberGenerator, count: int,
		dark: Color, light: Color) -> void:
	for i in count:
		var x := rng.randi_range(0, image.get_width() - 1)
		var y := rng.randi_range(0, image.get_height() - 1)
		if image.get_pixel(x, y).a < 0.5:
			continue
		_px(image, x, y, dark if rng.randf() < 0.5 else light)


## Weathering pass: grime streaks, hairline cracks and mossy
## speckle over a painted texture (v0.3.9 moody palette). Alpha
## (arched windows/banners) is preserved.
static func _weather(image: Image, rng: RandomNumberGenerator,
		grime: int = 14, cracks: int = 6, moss: int = 260) -> void:
	var w := image.get_width()
	var h := image.get_height()
	for i in grime:
		var x := rng.randi_range(0, w - 1)
		var y := rng.randi_range(0, h - 24)
		var len := rng.randi_range(10, 34)
		for step in len:
			if y + step >= h:
				break
			var c := image.get_pixel(x, y + step)
			if c.a < 0.5:
				continue
			image.set_pixel(x, y + step,
				c.lerp(Color(0.08, 0.08, 0.09), 0.35))
	for i in cracks:
		var x := rng.randi_range(4, w - 5)
		var y := rng.randi_range(0, h - 20)
		for step in rng.randi_range(10, 26):
			if x < 0 or x >= w or y + step >= h:
				break
			var c := image.get_pixel(x, y + step)
			if c.a >= 0.5:
				image.set_pixel(x, y + step,
					c.lerp(Color(0.05, 0.05, 0.06), 0.6))
			x += rng.randi_range(-1, 1)
	# Moss gathers low and in speckle, desaturated grey-green.
	for i in moss:
		var x := rng.randi_range(0, w - 1)
		var y := h - 1 - int(pow(rng.randf(), 1.6) * float(h))
		var c := image.get_pixel(x, y)
		if c.a < 0.5:
			continue
		image.set_pixel(x, y,
			c.lerp(Color(0.16, 0.22, 0.14), rng.randf_range(0.25, 0.6)))


static func _rng(seed_text: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_text)
	return rng


# ------------------------------------------------------------------
# Individual textures
# ------------------------------------------------------------------

## Grey-blue varied bricks with dark mortar, top highlight, bottom
## shade and speckle — the reference throne-room / castle wall.
static func _paint_stone_brick() -> Image:
	var image := _img(128, 128, Color(0.13, 0.13, 0.16))
	var rng := _rng("stone_brick")
	var brick_h := 16
	var brick_w := 42
	for row in 8:
		var offset := -21 if row % 2 == 1 else 0
		for col in 4:
			var x := offset + col * brick_w
			var y := row * brick_h
			var tone := rng.randf_range(-0.07, 0.09)
			var base := Color(0.26 + tone, 0.27 + tone, 0.32 + tone) # #424550-ish
			if rng.randf() < 0.18:
				base = base.lerp(Color(0.20, 0.23, 0.30), 0.55)
			_rect(image, x + 2, y + 2, brick_w - 4, brick_h - 4, base)
			_rect(image, x + 2, y + 2, brick_w - 4, 2, base.lightened(0.22))
			_rect(image, x + 2, y + brick_h - 4, brick_w - 4, 2, base.darkened(0.3))
			_rect(image, x + 2, y + 2, 2, brick_h - 4, base.lightened(0.1))
			_rect(image, x + brick_w - 4, y + 2, 2, brick_h - 4, base.darkened(0.22))
	_speckle(image, rng, 700, Color(0.16, 0.17, 0.21), Color(0.38, 0.39, 0.45))
	_weather(image, rng, 16, 7, 320)
	return image


## Bigger ashlar blocks for castle exteriors / fortress.
static func _paint_castle_stone() -> Image:
	var image := _img(128, 128, Color(0.11, 0.11, 0.14))
	var rng := _rng("castle_stone")
	for row in 4:
		var offset := -32 if row % 2 == 1 else 0
		for col in 3:
			var x := offset + col * 64
			var y := row * 32
			var tone := rng.randf_range(-0.05, 0.07)
			var base := Color(0.27 + tone, 0.28 + tone, 0.33 + tone) # #454856-ish
			_rect(image, x + 2, y + 2, 60, 28, base)
			_rect(image, x + 2, y + 2, 60, 3, base.lightened(0.2))
			_rect(image, x + 2, y + 27, 60, 3, base.darkened(0.32))
			_frame(image, x + 5, y + 5, 54, 22, base.darkened(0.12), 1)
	_speckle(image, rng, 900, Color(0.17, 0.18, 0.22), Color(0.40, 0.41, 0.47))
	_weather(image, rng, 18, 8, 380)
	return image


## Tall arched stained-glass window: blue/cyan/gold panels, lead
## lines, fleur-de-lis diamonds and a crown at the top. Corners
## above the arch are transparent (alpha scissor).
static func _paint_stained_glass() -> Image:
	var w := 96
	var h := 192
	var image := _img(w, h, Color(0, 0, 0, 0))
	var rng := _rng("stained_glass")
	var lead := Color(0.12, 0.11, 0.16)
	var blues := [Color(0.10, 0.20, 0.42), Color(0.13, 0.30, 0.48),
		Color(0.22, 0.38, 0.52), Color(0.07, 0.14, 0.34)]
	var gold := Color(0.62, 0.47, 0.18)
	var red := Color(0.42, 0.10, 0.13)
	# Arch mask: semicircle top over a rectangle.
	for y in h:
		for x in w:
			var inside := false
			if y >= 44:
				inside = x >= 4 and x < w - 4
			else:
				var dx := float(x - w / 2) / float(w / 2 - 4)
				var dy := float(y - 44) / 44.0
				inside = dx * dx + dy * dy <= 1.0
			if inside:
				_px(image, x, y, blues[(x / 16 + y / 24) % blues.size()]
					.lerp(Color.WHITE, rng.randf() * 0.12))
	# Gold inner field with diamond lattice.
	for y in range(58, h - 8):
		for x in range(14, w - 14):
			if (x + y) % 28 < 3 or ((x - y) % 28 + 28) % 28 < 3:
				_px(image, x, y, gold.darkened(0.15))
			elif (x / 14 + y / 14) % 2 == 0:
				_px(image, x, y, Color(0.12, 0.26, 0.46))
	# Central medallions: fleur diamonds + red gems.
	for cy in [84, 128, 166]:
		_diamond(image, w / 2, cy, 17, gold)
		_diamond(image, w / 2, cy, 12, Color(0.09, 0.19, 0.40))
		_diamond(image, w / 2, cy, 6, red)
		_circle(image, w / 2, cy, 3, gold)
		for sx in [24, w - 25]:
			_diamond(image, sx, cy, 8, gold)
			_diamond(image, sx, cy, 4, Color(0.30, 0.48, 0.58))
	# Crown near the arch top.
	_rect(image, w / 2 - 16, 34, 32, 8, gold)
	for i in 5:
		var cx := w / 2 - 14 + i * 7
		_rect(image, cx, 22, 4, 13, gold)
		_circle(image, cx + 2, 20, 3, red if i % 2 == 0 else Color(0.30, 0.48, 0.58))
	_circle(image, w / 2, 38, 4, red)
	# Lead lines: border, mullions, horizontal bands.
	_frame(image, 4, 44, w - 8, h - 48, lead, 3)
	_rect(image, w / 2 - 2, 10, 4, h - 14, lead)
	for y in [56, 104, 148]:
		_rect(image, 4, y, w - 8, 3, lead)
	for y in range(0, 48):
		for x in w:
			var dx := float(x - w / 2) / float(w / 2 - 4)
			var dy := float(y - 44) / 44.0
			var d := dx * dx + dy * dy
			if d <= 1.0 and d > 0.82:
				_px(image, x, y, lead)
	return image


## Deep red carpet with gold border and diamond pattern (tiles
## along its length; border runs down both long edges).
static func _paint_carpet() -> Image:
	var image := _img(128, 128, Color(0.30, 0.06, 0.08))
	var rng := _rng("carpet")
	var gold := Color(0.58, 0.44, 0.18)
	var dark := Color(0.20, 0.03, 0.05)
	_rect(image, 0, 0, 10, 128, dark)
	_rect(image, 118, 0, 10, 128, dark)
	_rect(image, 10, 0, 3, 128, gold)
	_rect(image, 115, 0, 3, 128, gold)
	_rect(image, 17, 0, 2, 128, gold.darkened(0.25))
	_rect(image, 109, 0, 2, 128, gold.darkened(0.25))
	for y in range(8, 128, 24):
		_diamond(image, 5, y, 4, gold)
		_diamond(image, 122, y, 4, gold)
	for cy in [32, 96]:
		_diamond(image, 64, cy, 22, gold.darkened(0.1))
		_diamond(image, 64, cy, 17, Color(0.36, 0.08, 0.10))
		_diamond(image, 64, cy, 8, gold)
		_circle(image, 64, cy, 3, dark)
		for sx in [34, 94]:
			_diamond(image, sx, cy, 7, gold.darkened(0.15))
	_speckle(image, rng, 500, dark, Color(0.44, 0.14, 0.15))
	return image


## Checkered black/white marble with veins, or plain white marble.
static func _paint_marble(checker: bool) -> Image:
	var image := _img(128, 128, Color(0.62, 0.61, 0.58))
	var rng := _rng("marble")
	for cell_y in 2:
		for cell_x in 2:
			var dark_cell := checker and (cell_x + cell_y) % 2 == 1
			var base := Color(0.13, 0.13, 0.17) if dark_cell else Color(0.64, 0.63, 0.60)
			_rect(image, cell_x * 64, cell_y * 64, 64, 64, base)
			# Veins: wandering diagonal streaks.
			for v in 5:
				var x := cell_x * 64 + rng.randi_range(4, 40)
				var y := cell_y * 64 + rng.randi_range(0, 20)
				var vein := Color(0.34, 0.35, 0.42) if dark_cell else Color(0.48, 0.49, 0.52)
				for step in 26:
					_px(image, x, y, vein)
					_px(image, x + 1, y, vein)
					x += rng.randi_range(0, 2)
					y += rng.randi_range(1, 2)
					if x >= cell_x * 64 + 62 or y >= cell_y * 64 + 62:
						break
	_frame(image, 0, 0, 64, 64, Color(0.45, 0.45, 0.5), 2)
	_frame(image, 64, 0, 64, 64, Color(0.45, 0.45, 0.5), 2)
	_frame(image, 0, 64, 64, 64, Color(0.45, 0.45, 0.5), 2)
	_frame(image, 64, 64, 64, 64, Color(0.45, 0.45, 0.5), 2)
	return image


static func _paint_wood() -> Image:
	var image := _img(128, 128, Color(0.38, 0.26, 0.15))
	var rng := _rng("wood")
	for plank in 4:
		var y := plank * 32
		var tone := rng.randf_range(-0.04, 0.05)
		_rect(image, 0, y, 128, 32, Color(0.30 + tone, 0.21 + tone, 0.13 + tone))
		_rect(image, 0, y, 128, 3, Color(0.28, 0.17, 0.09))
		_rect(image, 0, y + 3, 128, 2, Color(0.38, 0.28, 0.18))
		for grain in 9:
			var gy := y + rng.randi_range(6, 28)
			var gx := rng.randi_range(0, 60)
			for step in rng.randi_range(20, 60):
				_px(image, gx + step, gy, Color(0.38, 0.24, 0.13))
		_circle(image, rng.randi_range(16, 112), y + 16, 4, Color(0.32, 0.2, 0.11))
		_circle(image, rng.randi_range(16, 112), y + 16, 2, Color(0.22, 0.13, 0.07))
	return image


## Big castle door: vertical planks, iron bands, gold studs, ring.
static func _paint_door() -> Image:
	var image := _img(128, 192, Color(0.34, 0.21, 0.11))
	var rng := _rng("door")
	for plank in 4:
		var x := plank * 32
		var tone := rng.randf_range(-0.04, 0.05)
		_rect(image, x, 0, 32, 192, Color(0.27 + tone, 0.18 + tone, 0.10 + tone))
		_rect(image, x, 0, 3, 192, Color(0.24, 0.14, 0.07))
		_rect(image, x + 3, 0, 2, 192, Color(0.58, 0.39, 0.22))
		for grain in 12:
			var gx := x + rng.randi_range(7, 27)
			var gy := rng.randi_range(0, 120)
			for step in rng.randi_range(24, 64):
				_px(image, gx, gy + step, Color(0.34, 0.2, 0.1))
	var iron := Color(0.16, 0.16, 0.2)
	var gold := Color(0.60, 0.46, 0.19)
	for band_y in [18, 88, 158]:
		_rect(image, 0, band_y, 128, 14, iron)
		_rect(image, 0, band_y, 128, 2, iron.lightened(0.35))
		for stud in 6:
			_diamond(image, 12 + stud * 21, band_y + 7, 5, gold)
			_circle(image, 12 + stud * 21, band_y + 7, 2, gold.lightened(0.3))
	_frame(image, 0, 0, 128, 192, Color(0.2, 0.12, 0.06), 4)
	# Ring handle.
	_circle(image, 96, 108, 13, gold, false)
	_circle(image, 96, 108, 10, gold.darkened(0.25), false)
	_circle(image, 96, 94, 6, iron)
	_circle(image, 96, 94, 3, gold)
	return image


## Roof shingles in overlapping rows: charcoal / slate /
## burgundy mix (builder tints shift the family per building).
static func _paint_shingles() -> Image:
	var image := _img(128, 128, Color(0.12, 0.10, 0.11))
	var rng := _rng("shingles")
	for row in 8:
		var y := row * 16
		var offset := -16 if row % 2 == 1 else 0
		for col in 5:
			var x := offset + col * 32
			var tone := rng.randf_range(-0.04, 0.05)
			var family := rng.randf()
			var base := Color(0.16, 0.16, 0.18) if family < 0.4 \
				else Color(0.17, 0.20, 0.26) if family < 0.72 \
				else Color(0.28, 0.11, 0.12) # charcoal/slate/burgundy
			base = Color(base.r + tone, base.g + tone, base.b + tone)
			_rect(image, x + 1, y, 30, 16, base)
			_rect(image, x + 1, y + 12, 30, 4, base.darkened(0.38))
			_rect(image, x + 1, y, 30, 2, base.lightened(0.18))
	_speckle(image, rng, 350, Color(0.08, 0.07, 0.08), Color(0.34, 0.30, 0.30))
	_weather(image, rng, 10, 3, 420)
	return image


static func _paint_grass() -> Image:
	# Desaturated moody grass, #2c3828 base to #3a4430 patches
	# (builder tints darken further; no cartoon green).
	var image := _img(128, 128, Color(0.20, 0.25, 0.18))
	var rng := _rng("grass")
	for patch in 26:
		var cx := rng.randi_range(0, 127)
		var cy := rng.randi_range(0, 127)
		var c := Color(0.17, 0.22, 0.16) if patch % 2 == 0 else Color(0.23, 0.27, 0.19)
		_circle(image, cx, cy, rng.randi_range(7, 18), c)
	for blade in 900:
		var x := rng.randi_range(0, 127)
		var y := rng.randi_range(2, 127)
		var c := Color(0.14, 0.19, 0.12) if blade % 3 == 0 else Color(0.26, 0.31, 0.20)
		_px(image, x, y, c)
		_px(image, x, y - 1, c)
		_px(image, x, y - 2, c.lightened(0.15))
	for flower in 6: # sparse, muted wildflowers only
		var x := rng.randi_range(2, 125)
		var y := rng.randi_range(2, 125)
		var petals: Color = [Color(0.55, 0.47, 0.26), Color(0.52, 0.36, 0.38),
			Color(0.60, 0.59, 0.55)][flower % 3]
		_px(image, x - 1, y, petals)
		_px(image, x + 1, y, petals)
		_px(image, x, y - 1, petals)
		_px(image, x, y + 1, petals)
		_px(image, x, y, Color(0.98, 0.7, 0.2))
	return image


static func _paint_dirt() -> Image:
	# Natural dirt road around #3b322a with soft wagon ruts
	# (two darker worn tracks + lighter centre ridge; repeats
	# with the road UVs, edges stay geometry/UV work).
	var image := _img(128, 128, Color(0.19, 0.16, 0.13))
	var rng := _rng("dirt")
	for patch in 30:
		_circle(image, rng.randi_range(0, 127), rng.randi_range(0, 127),
			rng.randi_range(6, 16),
			Color(0.16, 0.13, 0.11) if patch % 2 == 0 else Color(0.23, 0.19, 0.15))
	for x in 128:
		# Rut profile: gaussian dips at x=34 and x=94.
		var rut := exp(-pow(float(x - 34) / 9.0, 2.0)) \
			+ exp(-pow(float(x - 94) / 9.0, 2.0))
		var ridge := exp(-pow(float(x - 64) / 12.0, 2.0))
		for y in 128:
			var wobble := 0.92 + 0.08 * sin(float(y) * 0.35 + float(x) * 0.05)
			var c := image.get_pixel(x, y)
			c = c.lerp(Color(0.13, 0.11, 0.09), clampf(rut, 0.0, 1.0) * 0.55 * wobble)
			c = c.lerp(Color(0.26, 0.22, 0.17), ridge * 0.35)
			image.set_pixel(x, y, c)
	for stone in 110:
		var x := rng.randi_range(2, 125)
		var y := rng.randi_range(2, 125)
		var r := rng.randi_range(2, 5)
		_circle(image, x, y, r, Color(0.32, 0.31, 0.30))
		_circle(image, x - 1, y - 1, maxi(1, r - 2), Color(0.42, 0.41, 0.39))
	_speckle(image, rng, 600, Color(0.14, 0.12, 0.09), Color(0.34, 0.29, 0.22))
	_weather(image, rng, 6, 2, 500) # moss creeping into the dirt
	return image


## Hanging banner: cloth field, gold border, shield emblem with
## fleur diamond, pointed swallow tail (transparent corners).
static func _paint_banner(field: Color) -> Image:
	var w := 80
	var h := 144
	var image := _img(w, h, Color(0, 0, 0, 0))
	var rng := _rng("banner" + field.to_html())
	var gold := Color(0.60, 0.46, 0.19)
	for y in h:
		var half := w / 2
		if y > h - 34:
			half = int(float(w / 2) * float(h - y) / 34.0)
		for x in range(w / 2 - half, w / 2 + half):
			var shade := 0.92 + 0.08 * sin(float(x) / float(w) * PI)
			_px(image, x, y, field * shade)
	_frame(image, 4, 4, w - 8, h - 40, gold, 3)
	# Shield emblem.
	_rect(image, 24, 30, 32, 34, gold)
	_rect(image, 28, 34, 24, 26, field.darkened(0.25))
	for i in 16:
		_rect(image, 24 + i, 64 + i / 2, 32 - i * 2, 1, gold)
	_diamond(image, w / 2, 47, 11, gold)
	_diamond(image, w / 2, 47, 6, Color(0.95, 0.9, 0.8))
	_circle(image, w / 2, 18, 5, gold)
	_diamond(image, w / 2, 92, 7, gold)
	_speckle(image, rng, 220, field.darkened(0.3), field.lightened(0.25))
	return image


static func _paint_armor() -> Image:
	var image := _img(64, 64, Color(0.62, 0.66, 0.72))
	var rng := _rng("armor")
	for row in 4:
		var y := row * 16
		_rect(image, 0, y, 64, 16, Color(0.42, 0.45, 0.50).darkened(row * 0.04))
		_rect(image, 0, y, 64, 3, Color(0.62, 0.65, 0.70))
		_rect(image, 0, y + 13, 64, 3, Color(0.34, 0.37, 0.44))
		for rivet in 4:
			_circle(image, 8 + rivet * 16, y + 8, 2, Color(0.4, 0.43, 0.5))
			_px(image, 7 + rivet * 16, y + 7, Color(0.95, 0.97, 1.0))
	_speckle(image, rng, 200, Color(0.24, 0.26, 0.30), Color(0.66, 0.69, 0.74))
	_weather(image, rng, 8, 2, 60)
	return image


static func _paint_gold() -> Image:
	var image := _img(64, 64, Color(0.58, 0.44, 0.18))
	var rng := _rng("gold")
	for band in 4:
		_rect(image, 0, band * 16, 64, 5, Color(0.72, 0.58, 0.28))
		_rect(image, 0, band * 16 + 11, 64, 5, Color(0.44, 0.32, 0.12))
	_speckle(image, rng, 160, Color(0.72, 0.52, 0.16), Color(1.0, 0.92, 0.55))
	return image


## Red tabard cloth with gold cross emblem.
static func _paint_tabard() -> Image:
	var image := _img(64, 96, Color(0.34, 0.07, 0.09))
	var rng := _rng("tabard")
	var gold := Color(0.60, 0.46, 0.19)
	_frame(image, 3, 3, 58, 90, gold.darkened(0.15), 3)
	_rect(image, 28, 18, 8, 44, gold)
	_rect(image, 16, 30, 32, 8, gold)
	_diamond(image, 32, 78, 7, gold)
	_speckle(image, rng, 260, Color(0.48, 0.06, 0.09), Color(0.8, 0.22, 0.24))
	return image


## Cream plaster with dark timber framing (medieval houses).
static func _paint_plaster() -> Image:
	var image := _img(128, 128, Color(0.52, 0.48, 0.41))
	var rng := _rng("plaster")
	_speckle(image, rng, 700, Color(0.40, 0.36, 0.29), Color(0.62, 0.58, 0.50))
	var beam := Color(0.27, 0.17, 0.1)
	_rect(image, 0, 0, 128, 10, beam)
	_rect(image, 0, 118, 128, 10, beam)
	_rect(image, 0, 59, 128, 9, beam)
	_rect(image, 0, 0, 10, 128, beam)
	_rect(image, 118, 0, 10, 128, beam)
	_rect(image, 59, 0, 9, 128, beam)
	for i in 30:
		_px(image, i * 2, 68 + i, beam)
		_px(image, 127 - i * 2, 10 + i, beam)
	_weather(image, rng, 20, 6, 300)
	return image


static func _paint_leaves(base: Color) -> Image:
	var image := _img(64, 64, base.darkened(0.25))
	var rng := _rng("leaves" + base.to_html())
	for cluster in 90:
		var x := rng.randi_range(0, 63)
		var y := rng.randi_range(0, 63)
		var c := base.lerp(Color(0.20, 0.28, 0.17), rng.randf() * 0.55)
		_circle(image, x, y, rng.randi_range(3, 7), c)
	_speckle(image, rng, 300, base.darkened(0.45), Color(0.26, 0.34, 0.20))
	return image


static func _paint_bark() -> Image:
	var image := _img(64, 64, Color(0.33, 0.22, 0.13))
	var rng := _rng("bark")
	for x in 64:
		var shade := 0.8 + 0.35 * absf(sin(float(x) * 0.55))
		_rect(image, x, 0, 1, 64, Color(0.25, 0.18, 0.12) * shade)
	for crack in 26:
		var x := rng.randi_range(0, 63)
		var y := rng.randi_range(0, 40)
		for step in rng.randi_range(10, 24):
			_px(image, x, y + step, Color(0.2, 0.12, 0.07))
	return image


static func _paint_water(falling: bool) -> Image:
	var image := _img(96, 96, Color(0.08, 0.18, 0.24))
	var rng := _rng("waterfall" if falling else "water")
	if falling:
		for x in 96:
			var shade := 0.75 + 0.45 * absf(sin(float(x) * 0.7))
			_rect(image, x, 0, 1, 96, Color(0.20, 0.34, 0.42) * shade)
		for streak in 70:
			var x := rng.randi_range(0, 95)
			var y := rng.randi_range(0, 60)
			for step in rng.randi_range(14, 36):
				_px(image, x, y + step, Color(0.82, 0.88, 0.92))
	else:
		for wave in 42:
			var y := rng.randi_range(0, 95)
			var x := rng.randi_range(0, 70)
			for step in rng.randi_range(10, 26):
				_px(image, x + step, y, Color(0.28, 0.42, 0.48))
				_px(image, x + step, y + 1, Color(0.16, 0.4, 0.58))
		_speckle(image, rng, 200, Color(0.07, 0.22, 0.36), Color(0.62, 0.78, 0.86))
	return image


static func _paint_rock() -> Image:
	var image := _img(96, 96, Color(0.42, 0.44, 0.5))
	var rng := _rng("rock")
	for facet in 34:
		var x := rng.randi_range(0, 95)
		var y := rng.randi_range(0, 95)
		var tone := rng.randf_range(-0.12, 0.14)
		_circle(image, x, y, rng.randi_range(6, 16),
			Color(0.27 + tone, 0.28 + tone, 0.33 + tone))
	for crack in 12:
		var x := rng.randi_range(0, 80)
		var y := rng.randi_range(0, 60)
		for step in 22:
			_px(image, x + step / 2, y + step, Color(0.24, 0.25, 0.31))
	_speckle(image, rng, 500, Color(0.16, 0.17, 0.21), Color(0.42, 0.43, 0.48))
	_weather(image, rng, 12, 8, 300)
	return image


## Gothic arched village/tavern window: pointed-arch top with
## transparent corners (alpha scissor), iron bars, leaded panes
## in warm amber against a dark interior. Never a pink rectangle:
## emission comes from the material, panes stay amber/umber.
static func _paint_window() -> Image:
	var w := 48
	var h := 72
	var image := _img(w, h, Color(0, 0, 0, 0))
	var rng := _rng("window")
	var iron := Color(0.07, 0.07, 0.09)
	var frame := Color(0.16, 0.13, 0.11)
	# Pointed arch mask: two arcs meeting at the top centre.
	for y in h:
		for x in w:
			var inside := false
			if y >= 22:
				inside = x >= 3 and x < w - 3
			else:
				var t := float(y) / 22.0
				var half := lerpf(2.0, float(w / 2 - 3), pow(t, 0.62))
				inside = absf(float(x - w / 2)) <= half
			if not inside:
				continue
			# Leaded panes: amber variation, darker at the edges.
			var pane := (x / 9 + y / 13) % 3
			var c: Color = [Color(0.85, 0.52, 0.18), Color(0.72, 0.42, 0.15),
				Color(0.92, 0.62, 0.24)][pane]
			c = c.lerp(Color(0.35, 0.22, 0.10),
				clampf(absf(float(x - w / 2)) / float(w / 2), 0.0, 1.0) * 0.45)
			_px(image, x, y, c.lerp(Color.WHITE, rng.randf() * 0.06))
	# Stone/iron frame following the arch + sill.
	for y in h:
		for x in w:
			var edge := false
			if y >= 22:
				edge = x < 6 or x >= w - 6 or y >= h - 4
			else:
				var t := float(y) / 22.0
				var half := lerpf(2.0, float(w / 2 - 3), pow(t, 0.62))
				edge = absf(float(x - w / 2)) > half - 3.0 \
					and absf(float(x - w / 2)) <= half
			if edge and image.get_pixel(x, y).a > 0.5:
				_px(image, x, y, frame)
	# Iron bars: two verticals, two horizontals, centre mullion.
	for bar_x in [14, 24, 34]:
		_rect(image, bar_x - 1, 8, 3, h - 12, iron)
	for bar_y in [30, 50]:
		_rect(image, 5, bar_y, w - 10, 3, iron)
	# Small diamond tracery in the arch.
	_diamond(image, w / 2, 15, 5, iron)
	_diamond(image, w / 2, 15, 2, Color(0.92, 0.62, 0.24))
	_speckle(image, rng, 70, Color(0.45, 0.28, 0.12),
		Color(1.0, 0.78, 0.42))
	return image


static func _paint_awning() -> Image:
	var image := _img(96, 96, Color(0.50, 0.47, 0.42))
	for stripe in 6:
		if stripe % 2 == 0:
			_rect(image, stripe * 16, 0, 16, 96, Color(0.32, 0.11, 0.11))
	var rng := _rng("awning")
	_speckle(image, rng, 260, Color(0.6, 0.55, 0.48), Color(0.98, 0.96, 0.9))
	return image


static func _paint_cobble() -> Image:
	var image := _img(128, 128, Color(0.15, 0.16, 0.15))
	var rng := _rng("cobble")
	for row in 5:
		var offset := -13 if row % 2 == 1 else 0
		for col in 6:
			var x := offset + col * 26 + 13
			var y := row * 26 + 13
			var tone := rng.randf_range(-0.07, 0.09)
			_circle(image, x, y, 12, Color(0.30 + tone, 0.30 + tone, 0.32 + tone))
			_circle(image, x - 3, y - 3, 7, Color(0.38 + tone, 0.38 + tone, 0.40 + tone))
	_speckle(image, rng, 500, Color(0.14, 0.15, 0.16), Color(0.46, 0.46, 0.48))
	_weather(image, rng, 8, 4, 700)
	return image


## Player shield face: blue field, gold border, red cross, boss.
static func _paint_shield() -> Image:
	var image := _img(96, 128, Color(0.10, 0.17, 0.36))
	var rng := _rng("shield")
	var gold := Color(0.60, 0.46, 0.19)
	for y in 128:
		for x in 96:
			var shade := 0.88 + 0.18 * float(x) / 96.0
			_px(image, x, y, Color(0.11, 0.19, 0.38) * shade)
	_frame(image, 4, 4, 88, 120, gold, 5)
	_rect(image, 42, 16, 12, 84, Color(0.78, 0.14, 0.18))
	_rect(image, 20, 38, 56, 12, Color(0.78, 0.14, 0.18))
	_circle(image, 48, 64, 13, gold)
	_circle(image, 48, 64, 9, gold.darkened(0.25))
	_circle(image, 45, 61, 4, gold.lightened(0.35))
	for corner in [Vector2i(16, 16), Vector2i(80, 16), Vector2i(16, 112), Vector2i(80, 112)]:
		_diamond(image, corner.x, corner.y, 6, gold)
	_speckle(image, rng, 220, Color(0.08, 0.18, 0.5), Color(0.4, 0.6, 1.0))
	return image
