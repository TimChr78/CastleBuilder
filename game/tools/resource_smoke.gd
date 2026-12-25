extends SceneTree
## Export smoke test, part 1: load every resource in the project.
##
## Walks res:// and loads each scene, script, shader, material and imported
## asset through ResourceLoader, the way an exported build would. Fails if
## anything does not load, a script cannot be instantiated, or a shader with
## uniforms fails to compile (a failed parse reports no uniforms).
##
## Usage:
##   godot --headless --path game --script res://tools/resource_smoke.gd
## Run `godot --headless --path game --import` first on a fresh checkout.

const SKIP_DIRS := [".godot", ".import"]
# Source extensions that load through ResourceLoader. Imported assets (images,
# audio, meshes) are covered by their .import files below.
const DIRECT_EXTENSIONS := ["tscn", "scn", "tres", "res", "gd", "gdshader", "gdshaderinc"]


func _initialize() -> void:
	var paths: Array[String] = []
	_walk("res://", paths)
	paths.sort()
	var failures: Array[String] = []
	var counts := {}
	for path in paths:
		var ext := path.get_extension()
		counts[ext] = int(counts.get(ext, 0)) + 1
		if not ResourceLoader.exists(path):
			failures.append("%s: ResourceLoader.exists() is false" % path)
			continue
		var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE)
		if res == null:
			failures.append("%s: failed to load" % path)
			continue
		if res is GDScript and not (res as GDScript).can_instantiate() and not _is_abstract(res as GDScript):
			failures.append("%s: script does not compile" % path)
		elif res is Shader:
			var code := (res as Shader).code
			if RegEx.create_from_string("(?m)^\\s*uniform\\s").search(code) != null \
					and (res as Shader).get_shader_uniform_list().is_empty():
				failures.append("%s: shader does not compile" % path)
		elif res is PackedScene and not (res as PackedScene).can_instantiate():
			failures.append("%s: scene cannot be instantiated" % path)
	var summary := []
	for ext in counts.keys():
		summary.append("%s=%d" % [ext, counts[ext]])
	summary.sort()
	print("resource_smoke: loaded %d resources (%s)" % [paths.size(), ", ".join(summary)])
	if not failures.is_empty():
		for f in failures:
			printerr("resource_smoke: FAIL ", f)
		quit(1)
		return
	print("resource_smoke: OK")
	quit(0)


func _is_abstract(script: GDScript) -> bool:
	return script.source_code.contains("@abstract")


func _walk(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.include_hidden = false
	for sub in dir.get_directories():
		if sub in SKIP_DIRS:
			continue
		_walk(dir_path.path_join(sub), out)
	for file in dir.get_files():
		var full := dir_path.path_join(file)
		var ext := file.get_extension()
		if ext == "import":
			# The source asset of an import file (texture, audio, mesh...).
			var source := full.trim_suffix(".import")
			var cfg := ConfigFile.new()
			if cfg.load(full) == OK and str(cfg.get_value("remap", "importer", "")) in ["keep", "skip"]:
				continue
			out.append(source)
		elif ext in DIRECT_EXTENSIONS:
			out.append(full)
