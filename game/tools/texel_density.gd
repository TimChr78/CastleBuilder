extends SceneTree
## E4 texel-density audit. Builds every site and lists each world-mapped
## textured material with its texels per metre (texture width x tiles per
## metre), so mixed resolutions and tiling scales can be compared directly.
##
## Usage:
##   godot --headless --path game --script res://tools/texel_density.gd [-- --sites bohus,trakai]
##   [--fail-below 300] (exit 1 if any albedo/normal map lands under N texels/m)
##
## StandardMaterial3D: world-triplanar materials, uv1_scale.x tiles per metre.
## ShaderMaterial: the projections declared in SHADER_SAMPLERS below (uniform
## name -> tiles per metre, either a constant or a shader parameter times a
## factor), mirroring the UV maths in each shader.

const SITES := ["showcase", "edwardian", "m2", "bohus", "trakai"]

## shader file -> [[sampler uniform, scale parameter or "", factor], ...]
const SHADER_SAMPLERS := {
	"masonry_simple.gdshader": [
		["albedo_tex", "tile_scale", 1.0],
		["brick_albedo_tex", "tile_scale", 1.45],
		["roof_tile_albedo_tex", "", 0.52],
		["slate_roof_albedo_tex", "", 0.46],
	],
	"masonry_cutaway.gdshader": [
		["albedo_tex", "tile_scale", 1.0],
	],
	"cliff_rock.gdshader": [
		["pbr_cliff_albedo_tex", "", 0.18],
	],
	"terracotta_roof.gdshader": [
		["albedo_tex", "tile_scale", 1.0],
	],
}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var sites: Array = SITES.duplicate()
	var args := OS.get_cmdline_user_args()
	var at := args.find("--sites")
	if at >= 0 and at + 1 < args.size():
		sites = Array(args[at + 1].split(",", false))
	var floor_tpm := -1.0
	at = args.find("--fail-below")
	if at >= 0 and at + 1 < args.size():
		floor_tpm = float(args[at + 1])
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for _i in range(6):
		await process_frame
	var rows := {}
	for site in sites:
		main.call("_rebuild", site)
		for _i in range(6):
			await process_frame
		_walk(main, site, rows)
	var keys := rows.keys()
	keys.sort_custom(func(a, b): return rows[a]["tpm"] < rows[b]["tpm"])
	print("texel_density: texels/m  size  tiles/m  material  texture  sites")
	for key in keys:
		var r: Dictionary = rows[key]
		print("texel_density: %7.0f  %5d  %6.3f  %-28s %-58s %s" % [
			r["tpm"], r["size"], r["scale"], r["material"], r["texture"],
			",".join(PackedStringArray(r["sites"].keys())),
		])
	var low := keys.filter(func(k): return rows[k]["tpm"] < floor_tpm)
	if not low.is_empty():
		print("texel_density: FAIL %d material(s) under %.0f texels/m" % [low.size(), floor_tpm])
		quit(1)
		return
	quit(0)


func _walk(node: Node, site: String, rows: Dictionary) -> void:
	if node is GeometryInstance3D:
		for material in _materials(node as GeometryInstance3D):
			_record(material, site, rows)
	for child in node.get_children():
		_walk(child, site, rows)


func _materials(gi: GeometryInstance3D) -> Array[Material]:
	var out: Array[Material] = []
	if gi.material_override != null:
		out.append(gi.material_override)
	var mesh: Mesh = null
	if gi is MeshInstance3D:
		mesh = (gi as MeshInstance3D).mesh
		var mi := gi as MeshInstance3D
		for s in range(mi.get_surface_override_material_count()):
			if mi.get_surface_override_material(s) != null:
				out.append(mi.get_surface_override_material(s))
	elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh != null:
		mesh = (gi as MultiMeshInstance3D).multimesh.mesh
	if mesh != null:
		for s in range(mesh.get_surface_count()):
			if mesh.surface_get_material(s) != null:
				out.append(mesh.surface_get_material(s))
	return out


func _record(material: Material, site: String, rows: Dictionary) -> void:
	if material is StandardMaterial3D:
		var sm := material as StandardMaterial3D
		var tex := sm.albedo_texture if sm.albedo_texture != null else sm.normal_texture
		if tex == null or not sm.uv1_world_triplanar:
			return
		_add(rows, site, _name(sm), tex, sm.uv1_scale.x)
	elif material is ShaderMaterial:
		var shm := material as ShaderMaterial
		if shm.shader == null:
			return
		var file := shm.shader.resource_path.get_file()
		for spec in SHADER_SAMPLERS.get(file, []):
			var tex: Variant = shm.get_shader_parameter(spec[0])
			if not (tex is Texture2D):
				continue
			var scale: float = spec[2]
			if spec[1] != "":
				var p: Variant = shm.get_shader_parameter(spec[1])
				if p == null:
					p = _uniform_default(shm.shader, spec[1])
				scale *= float(p) if p != null else 1.0
			_add(rows, site, "%s:%s" % [file.get_basename(), spec[0]], tex, scale)


func _add(rows: Dictionary, site: String, label: String, tex: Texture2D, scale: float) -> void:
	var path := tex.resource_path.replace("res://assets/textures/", "")
	if path == "":
		path = "<runtime %dx%d>" % [tex.get_width(), tex.get_height()]
	var key := "%s|%s|%.4f" % [label, path, scale]
	if not rows.has(key):
		rows[key] = {
			"material": label, "texture": path, "size": tex.get_width(),
			"scale": scale, "tpm": tex.get_width() * scale, "sites": {},
		}
	rows[key]["sites"][site] = true


func _name(sm: StandardMaterial3D) -> String:
	if sm.resource_name != "":
		return sm.resource_name
	return "std(%s)" % ("%.2f,%.2f,%.2f" % [sm.albedo_color.r, sm.albedo_color.g, sm.albedo_color.b])


## Default value of a float uniform, read from the shader source.
func _uniform_default(shader: Shader, uniform_name: String) -> Variant:
	var re := RegEx.new()
	re.compile("uniform\\s+float\\s+%s\\b[^=;]*=\\s*([0-9.]+)" % uniform_name)
	var hit := re.search(shader.code)
	return float(hit.get_string(1)) if hit != null else null
