class_name PixelMaterials
extends RefCounted
## PixelMaterials — runtime-generated pixel-art textures.
##
## Keeps the repo text-only: 16x16 checker/noise textures are generated
## in code with nearest filtering for the PS1 pixel-3D look, instead of
## committing binary PNGs. Swap in real textures under assets/textures/
## later without changing scene code.

static var _cache: Dictionary = {}


static func make(base: Color, accent: Color, pattern: String = "noise") -> StandardMaterial3D:
	var key := "%s|%s|%s" % [base.to_html(), accent.to_html(), pattern]
	if _cache.has(key):
		return _cache[key]
	var size := 16
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	for y in size:
		for x in size:
			var use_accent := false
			match pattern:
				"checker":
					use_accent = (x / 4 + y / 4) % 2 == 0
				"brick":
					use_accent = y % 4 == 0 or (x + (y / 4 % 2) * 4) % 8 == 0
				"planks":
					use_accent = y % 4 == 0
				_:
					use_accent = rng.randf() < 0.28
			image.set_pixel(x, y, accent if use_accent else base)
	var texture := ImageTexture.create_from_image(image)
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.uv1_scale = Vector3(4, 4, 4)
	_cache[key] = material
	return material


static func flat(color: Color) -> StandardMaterial3D:
	var key := "flat|" + color.to_html()
	if _cache.has(key):
		return _cache[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	_cache[key] = material
	return material
