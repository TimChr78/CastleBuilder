extends SceneTree
## Bake the CC0 rock scans into small ArrayMesh resources for export.
##
## Each glTF in ROCK_SCAN_PATHS is normalised, decimated to ROCK_SCAN_MAX_TRIS,
## given its LOD chain and graded material exactly as at runtime, then saved
## next to the source as `<scan>_baked.res`. The full-resolution sources stay
## in the repo for re-baking but are excluded from the export presets.
##
## Usage (rerun after changing a scan, the budget or the rock pipeline):
##   godot --headless --path game --script res://tools/bake_rock_scans.gd


func _initialize() -> void:
	var props: Node = (load("res://scripts/environment_props.gd") as GDScript).new()
	var paths: Array = props.get("ROCK_SCAN_PATHS")
	var failed := 0
	for path in paths:
		var mesh: ArrayMesh = props.call("build_cc0_rock_mesh", path)
		var out: String = props.call("rock_baked_path", path)
		if mesh == null:
			push_error("bake_rock_scans: could not build %s" % path)
			failed += 1
			continue
		var err := ResourceSaver.save(mesh, out, ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_error("bake_rock_scans: save %s failed (%d)" % [out, err])
			failed += 1
			continue
		print("bake_rock_scans: %s  %d tris, %d LODs, %d KB" % [
			out, mesh.get_faces().size() / 3, (RenderingServer.mesh_get_surface((load(out) as ArrayMesh).get_rid(), 0).get("lods", []) as Array).size(),
			FileAccess.get_file_as_bytes(out).size() / 1024,
		])
	props.free()
	quit(1 if failed > 0 else 0)
