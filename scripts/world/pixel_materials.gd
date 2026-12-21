class_name PixelMaterials
extends RefCounted
## PixelMaterials — detailed runtime-generated pixel-art textures.
##
## Keeps the repo text-only: every texture (stone brick, stained
## glass, red carpet, marble, doors, banners, shingles, grass...)
## is painted pixel by pixel in code at 64-256px with nearest
## filtering for the retro pixel-3D look, instead of committing
## binary PNGs. Materials and textures are cached and shared.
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


# ------------------------------------------------------------------
# Public API
# ------------------------------------------------------------------

## Named detailed texture. uv repeats the texture across a face;
## tint multiplies the albedo; emission > 0 makes it glow with its
## own texture (stained glass, windows, lava...).
static func named(tex_name: String, uv: Vector3 = Vector3.ONE,
		tint: Color = Color.WHITE, emission: float = 0.0) -> StandardMaterial3D:
	var key := "named|%s|%s|%s|%.2f" % [tex_name, uv, tint.to_html(), emission]
	if _material_cache.has(key):
		return _material_cache[key]
	var material := StandardMaterial3D.new()
	material.albedo_texture = _texture(tex_name)
	material.albedo_color = tint
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	material.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
	material.uv1_scale = uv
	material.roughness = 0.92
	match tex_name:
		"armor", "gold":
			material.metallic = 0.65
			material.roughness = 0.38
		"marble_checker", "marble_white":
			material.roughness = 0.42
		"water", "waterfall":
			material.roughness = 0.18
			material.metallic = 0.1
		"stained_glass", "window_glow":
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
	_material_cache[key] = material
	return material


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
		"banner": image = _paint_banner(Color(0.52, 0.1, 0.12))
		"banner_blue": image = _paint_banner(Color(0.13, 0.22, 0.46))
		"armor": image = _paint_armor()
		"gold": image = _paint_gold()
		"tabard": image = _paint_tabard()
		"plaster_timber": image = _paint_plaster()
		"leaves": image = _paint_leaves(Color(0.13, 0.27, 0.15))
		"pine": image = _paint_leaves(Color(0.08, 0.22, 0.14))
		"bark": image = _paint_bark()
		"water": image = _paint_water(false)
		"waterfall": image = _paint_water(true)
		"rock": image = _paint_rock()
		"window_glow": image = _paint_window()
		"awning": image = _paint_awning()
		"cobble": image = _paint_cobble()
		"shield_face": image = _paint_shield()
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
	var image := _img(128, 128, Color(0.23, 0.24, 0.3))
	var rng := _rng("stone_brick")
	var brick_h := 16
	var brick_w := 42
	for row in 8:
		var offset := -21 if row % 2 == 1 else 0
		for col in 4:
			var x := offset + col * brick_w
			var y := row * brick_h
			var tone := rng.randf_range(-0.07, 0.09)
			var base := Color(0.52 + tone, 0.55 + tone, 0.64 + tone)
			if rng.randf() < 0.18:
				base = base.lerp(Color(0.42, 0.48, 0.62), 0.55)
			_rect(image, x + 2, y + 2, brick_w - 4, brick_h - 4, base)
			_rect(image, x + 2, y + 2, brick_w - 4, 2, base.lightened(0.22))
			_rect(image, x + 2, y + brick_h - 4, brick_w - 4, 2, base.darkened(0.3))
			_rect(image, x + 2, y + 2, 2, brick_h - 4, base.lightened(0.1))
			_rect(image, x + brick_w - 4, y + 2, 2, brick_h - 4, base.darkened(0.22))
	_speckle(image, rng, 700, Color(0.34, 0.36, 0.44), Color(0.72, 0.75, 0.84))
	return image


## Bigger ashlar blocks for castle exteriors / fortress.
static func _paint_castle_stone() -> Image:
	var image := _img(128, 128, Color(0.2, 0.2, 0.26))
	var rng := _rng("castle_stone")
	for row in 4:
		var offset := -32 if row % 2 == 1 else 0
		for col in 3:
			var x := offset + col * 64
			var y := row * 32
			var tone := rng.randf_range(-0.05, 0.07)
			var base := Color(0.58 + tone, 0.59 + tone, 0.66 + tone)
			_rect(image, x + 2, y + 2, 60, 28, base)
			_rect(image, x + 2, y + 2, 60, 3, base.lightened(0.2))
			_rect(image, x + 2, y + 27, 60, 3, base.darkened(0.32))
			_frame(image, x + 5, y + 5, 54, 22, base.darkened(0.12), 1)
	_speckle(image, rng, 900, Color(0.38, 0.39, 0.47), Color(0.78, 0.79, 0.86))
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
	var blues := [Color(0.1, 0.32, 0.85), Color(0.12, 0.55, 0.95),
		Color(0.35, 0.75, 1.0), Color(0.08, 0.2, 0.65)]
	var gold := Color(0.98, 0.78, 0.22)
	var red := Color(0.78, 0.14, 0.2)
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
				_px(image, x, y, Color(0.16, 0.45, 0.95))
	# Central medallions: fleur diamonds + red gems.
	for cy in [84, 128, 166]:
		_diamond(image, w / 2, cy, 17, gold)
		_diamond(image, w / 2, cy, 12, Color(0.1, 0.3, 0.9))
		_diamond(image, w / 2, cy, 6, red)
		_circle(image, w / 2, cy, 3, gold)
		for sx in [24, w - 25]:
			_diamond(image, sx, cy, 8, gold)
			_diamond(image, sx, cy, 4, Color(0.4, 0.85, 1.0))
	# Crown near the arch top.
	_rect(image, w / 2 - 16, 34, 32, 8, gold)
	for i in 5:
		var cx := w / 2 - 14 + i * 7
		_rect(image, cx, 22, 4, 13, gold)
		_circle(image, cx + 2, 20, 3, red if i % 2 == 0 else Color(0.4, 0.85, 1.0))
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
	var image := _img(128, 128, Color(0.58, 0.07, 0.1))
	var rng := _rng("carpet")
	var gold := Color(0.9, 0.68, 0.24)
	var dark := Color(0.4, 0.04, 0.07)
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
		_diamond(image, 64, cy, 17, Color(0.66, 0.1, 0.14))
		_diamond(image, 64, cy, 8, gold)
		_circle(image, 64, cy, 3, dark)
		for sx in [34, 94]:
			_diamond(image, sx, cy, 7, gold.darkened(0.15))
	_speckle(image, rng, 500, dark, Color(0.75, 0.2, 0.22))
	return image


## Checkered black/white marble with veins, or plain white marble.
static func _paint_marble(checker: bool) -> Image:
	var image := _img(128, 128, Color(0.92, 0.91, 0.88))
	var rng := _rng("marble")
	for cell_y in 2:
		for cell_x in 2:
			var dark_cell := checker and (cell_x + cell_y) % 2 == 1
			var base := Color(0.13, 0.13, 0.17) if dark_cell else Color(0.93, 0.92, 0.89)
			_rect(image, cell_x * 64, cell_y * 64, 64, 64, base)
			# Veins: wandering diagonal streaks.
			for v in 5:
				var x := cell_x * 64 + rng.randi_range(4, 40)
				var y := cell_y * 64 + rng.randi_range(0, 20)
				var vein := Color(0.34, 0.35, 0.42) if dark_cell else Color(0.78, 0.79, 0.84)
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
		_rect(image, 0, y, 128, 32, Color(0.43 + tone, 0.29 + tone, 0.17 + tone))
		_rect(image, 0, y, 128, 3, Color(0.28, 0.17, 0.09))
		_rect(image, 0, y + 3, 128, 2, Color(0.52, 0.37, 0.23))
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
		_rect(image, x, 0, 32, 192, Color(0.39 + tone, 0.24 + tone, 0.13 + tone))
		_rect(image, x, 0, 3, 192, Color(0.24, 0.14, 0.07))
		_rect(image, x + 3, 0, 2, 192, Color(0.58, 0.39, 0.22))
		for grain in 12:
			var gx := x + rng.randi_range(7, 27)
			var gy := rng.randi_range(0, 120)
			for step in rng.randi_range(24, 64):
				_px(image, gx, gy + step, Color(0.34, 0.2, 0.1))
	var iron := Color(0.16, 0.16, 0.2)
	var gold := Color(0.92, 0.7, 0.26)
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


## Red roof shingles in overlapping rows.
static func _paint_shingles() -> Image:
	var image := _img(128, 128, Color(0.35, 0.15, 0.12))
	var rng := _rng("shingles")
	for row in 8:
		var y := row * 16
		var offset := -16 if row % 2 == 1 else 0
		for col in 5:
			var x := offset + col * 32
			var tone := rng.randf_range(-0.06, 0.07)
			var base := Color(0.47 + tone, 0.2 + tone * 0.5, 0.15 + tone * 0.5)
			_rect(image, x + 1, y, 30, 16, base)
			_rect(image, x + 1, y + 12, 30, 4, base.darkened(0.38))
			_rect(image, x + 1, y, 30, 2, base.lightened(0.18))
	_speckle(image, rng, 350, Color(0.34, 0.13, 0.1), Color(0.68, 0.34, 0.26))
	return image


static func _paint_grass() -> Image:
	# Muted moss/earth green (was brighter cartoon green).
	var image := _img(128, 128, Color(0.17, 0.27, 0.15))
	var rng := _rng("grass")
	for patch in 26:
		var cx := rng.randi_range(0, 127)
		var cy := rng.randi_range(0, 127)
		var c := Color(0.14, 0.23, 0.13) if patch % 2 == 0 else Color(0.21, 0.31, 0.17)
		_circle(image, cx, cy, rng.randi_range(7, 18), c)
	for blade in 900:
		var x := rng.randi_range(0, 127)
		var y := rng.randi_range(2, 127)
		var c := Color(0.12, 0.22, 0.11) if blade % 3 == 0 else Color(0.25, 0.36, 0.19)
		_px(image, x, y, c)
		_px(image, x, y - 1, c)
		_px(image, x, y - 2, c.lightened(0.15))
	for flower in 14:
		var x := rng.randi_range(2, 125)
		var y := rng.randi_range(2, 125)
		var petals: Color = [Color(0.85, 0.72, 0.34), Color(0.82, 0.5, 0.58),
			Color(0.88, 0.87, 0.82)][flower % 3]
		_px(image, x - 1, y, petals)
		_px(image, x + 1, y, petals)
		_px(image, x, y - 1, petals)
		_px(image, x, y + 1, petals)
		_px(image, x, y, Color(0.98, 0.7, 0.2))
	return image


static func _paint_dirt() -> Image:
	var image := _img(128, 128, Color(0.40, 0.33, 0.25))
	var rng := _rng("dirt")
	for patch in 30:
		_circle(image, rng.randi_range(0, 127), rng.randi_range(0, 127),
			rng.randi_range(6, 16),
			Color(0.35, 0.28, 0.20) if patch % 2 == 0 else Color(0.46, 0.38, 0.29))
	for stone in 130:
		var x := rng.randi_range(2, 125)
		var y := rng.randi_range(2, 125)
		var r := rng.randi_range(2, 5)
		_circle(image, x, y, r, Color(0.46, 0.45, 0.44))
		_circle(image, x - 1, y - 1, maxi(1, r - 2), Color(0.6, 0.59, 0.57))
	_speckle(image, rng, 600, Color(0.38, 0.29, 0.19), Color(0.68, 0.57, 0.42))
	return image


## Hanging banner: cloth field, gold border, shield emblem with
## fleur diamond, pointed swallow tail (transparent corners).
static func _paint_banner(field: Color) -> Image:
	var w := 80
	var h := 144
	var image := _img(w, h, Color(0, 0, 0, 0))
	var rng := _rng("banner" + field.to_html())
	var gold := Color(0.92, 0.7, 0.26)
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
		_rect(image, 0, y, 64, 16, Color(0.66, 0.7, 0.76).darkened(row * 0.04))
		_rect(image, 0, y, 64, 3, Color(0.88, 0.91, 0.96))
		_rect(image, 0, y + 13, 64, 3, Color(0.34, 0.37, 0.44))
		for rivet in 4:
			_circle(image, 8 + rivet * 16, y + 8, 2, Color(0.4, 0.43, 0.5))
			_px(image, 7 + rivet * 16, y + 7, Color(0.95, 0.97, 1.0))
	_speckle(image, rng, 200, Color(0.45, 0.48, 0.56), Color(0.9, 0.93, 0.98))
	return image


static func _paint_gold() -> Image:
	var image := _img(64, 64, Color(0.9, 0.68, 0.24))
	var rng := _rng("gold")
	for band in 4:
		_rect(image, 0, band * 16, 64, 5, Color(0.99, 0.85, 0.42))
		_rect(image, 0, band * 16 + 11, 64, 5, Color(0.68, 0.48, 0.14))
	_speckle(image, rng, 160, Color(0.72, 0.52, 0.16), Color(1.0, 0.92, 0.55))
	return image


## Red tabard cloth with gold cross emblem.
static func _paint_tabard() -> Image:
	var image := _img(64, 96, Color(0.66, 0.1, 0.13))
	var rng := _rng("tabard")
	var gold := Color(0.94, 0.74, 0.3)
	_frame(image, 3, 3, 58, 90, gold.darkened(0.15), 3)
	_rect(image, 28, 18, 8, 44, gold)
	_rect(image, 16, 30, 32, 8, gold)
	_diamond(image, 32, 78, 7, gold)
	_speckle(image, rng, 260, Color(0.48, 0.06, 0.09), Color(0.8, 0.22, 0.24))
	return image


## Cream plaster with dark timber framing (medieval houses).
static func _paint_plaster() -> Image:
	var image := _img(128, 128, Color(0.82, 0.75, 0.62))
	var rng := _rng("plaster")
	_speckle(image, rng, 700, Color(0.7, 0.62, 0.48), Color(0.9, 0.84, 0.72))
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
	return image


static func _paint_leaves(base: Color) -> Image:
	var image := _img(64, 64, base.darkened(0.25))
	var rng := _rng("leaves" + base.to_html())
	for cluster in 90:
		var x := rng.randi_range(0, 63)
		var y := rng.randi_range(0, 63)
		var c := base.lerp(Color(0.29, 0.40, 0.21), rng.randf() * 0.55)
		_circle(image, x, y, rng.randi_range(3, 7), c)
	_speckle(image, rng, 300, base.darkened(0.45), Color(0.36, 0.48, 0.26))
	return image


static func _paint_bark() -> Image:
	var image := _img(64, 64, Color(0.33, 0.22, 0.13))
	var rng := _rng("bark")
	for x in 64:
		var shade := 0.8 + 0.35 * absf(sin(float(x) * 0.55))
		_rect(image, x, 0, 1, 64, Color(0.36, 0.24, 0.15) * shade)
	for crack in 26:
		var x := rng.randi_range(0, 63)
		var y := rng.randi_range(0, 40)
		for step in rng.randi_range(10, 24):
			_px(image, x, y + step, Color(0.2, 0.12, 0.07))
	return image


static func _paint_water(falling: bool) -> Image:
	var image := _img(96, 96, Color(0.1, 0.29, 0.42))
	var rng := _rng("waterfall" if falling else "water")
	if falling:
		for x in 96:
			var shade := 0.75 + 0.45 * absf(sin(float(x) * 0.7))
			_rect(image, x, 0, 1, 96, Color(0.28, 0.48, 0.62) * shade)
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
				_px(image, x + step, y, Color(0.42, 0.64, 0.76))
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
			Color(0.44 + tone, 0.46 + tone, 0.53 + tone))
	for crack in 12:
		var x := rng.randi_range(0, 80)
		var y := rng.randi_range(0, 60)
		for step in 22:
			_px(image, x + step / 2, y + step, Color(0.24, 0.25, 0.31))
	_speckle(image, rng, 500, Color(0.29, 0.3, 0.37), Color(0.64, 0.66, 0.72))
	return image


## Warm glowing house window with frame and cross mullions.
static func _paint_window() -> Image:
	var image := _img(48, 64, Color(0.3, 0.19, 0.1))
	var rng := _rng("window")
	_rect(image, 5, 5, 38, 54, Color(1.0, 0.7, 0.28))
	_rect(image, 5, 5, 38, 18, Color(1.0, 0.82, 0.42))
	_rect(image, 5, 42, 38, 17, Color(0.95, 0.54, 0.18))
	_speckle(image, rng, 90, Color(0.9, 0.58, 0.22), Color(1.0, 0.95, 0.7))
	_rect(image, 22, 5, 4, 54, Color(0.3, 0.19, 0.1))
	_rect(image, 5, 30, 38, 4, Color(0.3, 0.19, 0.1))
	_frame(image, 0, 0, 48, 64, Color(0.22, 0.13, 0.07), 5)
	return image


static func _paint_awning() -> Image:
	var image := _img(96, 96, Color(0.76, 0.72, 0.64))
	for stripe in 6:
		if stripe % 2 == 0:
			_rect(image, stripe * 16, 0, 16, 96, Color(0.55, 0.17, 0.17))
	var rng := _rng("awning")
	_speckle(image, rng, 260, Color(0.6, 0.55, 0.48), Color(0.98, 0.96, 0.9))
	return image


static func _paint_cobble() -> Image:
	var image := _img(128, 128, Color(0.34, 0.34, 0.38))
	var rng := _rng("cobble")
	for row in 5:
		var offset := -13 if row % 2 == 1 else 0
		for col in 6:
			var x := offset + col * 26 + 13
			var y := row * 26 + 13
			var tone := rng.randf_range(-0.07, 0.09)
			_circle(image, x, y, 12, Color(0.5 + tone, 0.5 + tone, 0.54 + tone))
			_circle(image, x - 3, y - 3, 7, Color(0.61 + tone, 0.61 + tone, 0.65 + tone))
	_speckle(image, rng, 500, Color(0.28, 0.28, 0.32), Color(0.7, 0.7, 0.74))
	return image


## Player shield face: blue field, gold border, red cross, boss.
static func _paint_shield() -> Image:
	var image := _img(96, 128, Color(0.14, 0.3, 0.72))
	var rng := _rng("shield")
	var gold := Color(0.94, 0.74, 0.3)
	for y in 128:
		for x in 96:
			var shade := 0.88 + 0.18 * float(x) / 96.0
			_px(image, x, y, Color(0.15, 0.32, 0.76) * shade)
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
