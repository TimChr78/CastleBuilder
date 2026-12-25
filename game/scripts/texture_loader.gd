extends RefCounted
## Single entry point for authored texture files (PBR maps, decals, cards,
## HDR skies, colour LUT strips).
##
## Prefers the imported resource, so textures arrive VRAM-compressed (BC7/BC6H)
## with importer mip chains, preserved alpha-test coverage on foliage cards,
## and work in exported builds. The presets live in
## tools/apply_texture_import_presets.py.
##
## A raw-file fallback keeps a fresh checkout booting before
## `godot --headless --path game --import` has populated .godot/imported. That
## path is uncompressed, mipmapped on the CPU, and will not work on export.


## Load a texture for 3D sampling. Returns null if the file is absent.
static func texture(res_path: String) -> Texture2D:
	if _is_imported(res_path):
		var tex := ResourceLoader.load(res_path, "Texture2D") as Texture2D
		if tex != null:
			return tex
	var img := _raw_image(res_path)
	if img == null:
		return null
	if not img.has_mipmaps():
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Load a texture's pixels on the CPU (e.g. LUT strips). Import such files
## lossless and without mipmaps so get_image() returns the exact source pixels.
static func image(res_path: String) -> Image:
	if _is_imported(res_path):
		var tex := ResourceLoader.load(res_path, "Texture2D") as Texture2D
		if tex != null:
			var img := tex.get_image()
			if img != null and not img.is_empty():
				if img.is_compressed():
					img.decompress()
				return img
	return _raw_image(res_path)


## True when the file has an import config and its imported artifact exists,
## so ResourceLoader.load() will not print errors on a fresh checkout.
static func _is_imported(res_path: String) -> bool:
	if not ResourceLoader.exists(res_path, "Texture2D"):
		return false
	var cfg := ConfigFile.new()
	if cfg.load(res_path + ".import") != OK:
		# Exported builds strip the source and keep only the remap; trust it.
		return true
	for key in cfg.get_section_keys("remap"):
		if key == "path" or key.begins_with("path."):
			if FileAccess.file_exists(String(cfg.get_value("remap", key))):
				return true
	return false


static func _raw_image(res_path: String) -> Image:
	var absolute := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(absolute):
		return null
	var img := Image.load_from_file(absolute)
	if img == null or img.is_empty():
		return null
	return img
