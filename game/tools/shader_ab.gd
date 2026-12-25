extends SceneTree
## In-process A/B GPU timing of shader variants.
##
## Loads the Bohus showcase once, locks the camera, then swaps every
## ShaderMaterial that uses the target shader between the shipped code (A) and
## one or more variant files (B, C, ...), interleaving rounds so GPU clock
## drift cancels out. Reports the median viewport GPU time per variant.
##
## Usage:
##   godot --path game --resolution 2560x1440 --script res://tools/shader_ab.gd -- \
##       --shader res://shaders/terrain.gdshader --variant /abs/path/terrain_b.gdshader \
##       [--variant ...] [--shot overview|close|river] [--rounds 5] [--quality ultra]
##
## Variant paths may be res:// or absolute filesystem paths (handy for
## throwaway experiments kept outside the project).

const SHOTS := {
	"overview": {"eye": Vector3(68.0, 56.0, 74.0), "target": Vector3(0.0, 21.0, 2.0), "fov": 45.0},
	"close": {"eye": Vector3(-46.5, 24.5, 10.5), "target": Vector3(-31.5, 22.8, 5.0), "fov": 52.0},
	"river": {"eye": Vector3(-92.0, 17.5, 88.0), "target": Vector3(-6.0, 22.0, 8.0), "fov": 46.0},
}
const SETTLE_FRAMES := 40
const SAMPLE_FRAMES := 90


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await RenderingServer.frame_post_draw


func _collect_materials(node: Node, shader_path: String, out: Array) -> void:
	var mats: Array = []
	if node is GeometryInstance3D:
		mats.append((node as GeometryInstance3D).material_override)
		mats.append((node as GeometryInstance3D).material_overlay)
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for s in range(mi.get_surface_override_material_count()):
			mats.append(mi.get_surface_override_material(s))
		if mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				mats.append(mi.mesh.surface_get_material(s))
	if node is MultiMeshInstance3D:
		var mm := (node as MultiMeshInstance3D).multimesh
		if mm != null and mm.mesh != null:
			for s in range(mm.mesh.get_surface_count()):
				mats.append(mm.mesh.surface_get_material(s))
	for m in mats:
		if m is ShaderMaterial and (m as ShaderMaterial).shader != null \
				and (m as ShaderMaterial).shader.resource_path == shader_path and not out.has(m):
			out.append(m)
	for child in node.get_children():
		_collect_materials(child, shader_path, out)


func _load_variant(path: String) -> Shader:
	var code := FileAccess.get_file_as_string(path)
	if code.is_empty():
		push_error("shader_ab: cannot read %s" % path)
		return null
	var sh := Shader.new()
	sh.code = code
	return sh


func _run() -> void:
	var shader_path := ""
	var variant_paths: Array[String] = []
	var shot_name := "overview"
	var rounds := 5
	var quality := "ultra"
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if i + 1 >= args.size():
			break
		match args[i]:
			"--shader": shader_path = args[i + 1]
			"--variant": variant_paths.append(args[i + 1])
			"--shot": shot_name = args[i + 1]
			"--rounds": rounds = maxi(int(args[i + 1]), 1)
			"--quality": quality = args[i + 1]
	if shader_path.is_empty() or variant_paths.is_empty():
		push_error("shader_ab: need --shader and at least one --variant")
		quit(1)
		return

	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(12)
	main.call("_apply_graphics_quality", quality)
	for prop in ["_hud", "_agent_panel", "_photo_mode", "_codex_panel", "_commission_panel", "_settings_panel", "_coplay_panel"]:
		var ui = main.get(prop)
		if ui is CanvasItem or ui is CanvasLayer:
			ui.visible = false
	var camera: Camera3D = main.get("_camera")
	camera.set_process(false)
	camera.set_process_input(false)
	camera.set_process_unhandled_input(false)
	var shot: Dictionary = SHOTS.get(shot_name, SHOTS["overview"])
	camera.fov = shot["fov"]
	camera.global_position = shot["eye"]
	camera.look_at(shot["target"], Vector3.UP)

	var materials: Array = []
	_collect_materials(root, shader_path, materials)
	if materials.is_empty():
		push_error("shader_ab: no materials use %s" % shader_path)
		quit(1)
		return
	var original: Shader = (materials[0] as ShaderMaterial).shader
	var labels: Array[String] = ["A (shipped)"]
	# A is rebuilt from the shipped file the same way as the variants. Timing
	# the material's original Shader resource against fresh Shader objects
	# showed a constant ~0.1 ms bias even for byte-identical code.
	var shipped := _load_variant(shader_path)
	if shipped == null:
		quit(1)
		return
	var shaders: Array[Shader] = [shipped]
	for p in variant_paths:
		var sh := _load_variant(p)
		if sh == null:
			quit(1)
			return
		# A variant that fails to compile draws nothing and would look like a
		# huge saving. A failed parse reports no uniforms, so refuse it.
		if sh.get_shader_uniform_list().is_empty() and not original.get_shader_uniform_list().is_empty():
			push_error("shader_ab: %s failed to compile (see SHADER ERROR above)" % p)
			quit(1)
			return
		labels.append(p.get_file())
		shaders.append(sh)

	var vp_rid := root.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	await _frames(180)  # SDFGI / fog settle once
	var samples: Array = []
	for _s in shaders:
		samples.append([])
	for _r in range(rounds):
		for v in range(shaders.size()):
			for m in materials:
				(m as ShaderMaterial).shader = shaders[v]
			await _frames(SETTLE_FRAMES)
			var gpu_ms: Array = []
			for _f in range(SAMPLE_FRAMES):
				await RenderingServer.frame_post_draw
				gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
			gpu_ms.sort()
			(samples[v] as Array).append(float(gpu_ms[gpu_ms.size() / 2]))
	for m in materials:
		(m as ShaderMaterial).shader = original

	var size := Vector2(DisplayServer.window_get_size())
	print("shader_ab: %s on %d materials, shot=%s %dx%d quality=%s rounds=%d" % [
		shader_path.get_file(), materials.size(), shot_name, size.x, size.y, quality, rounds])
	var base := 0.0
	for v in range(shaders.size()):
		var arr: Array = samples[v]
		arr.sort()
		var median: float = arr[arr.size() / 2]
		if v == 0:
			base = median
		print("shader_ab: %-28s GPU median %6.2f ms  (%+5.2f vs A)  min %6.2f  max %6.2f" % [
			labels[v], median, median - base, arr[0], arr[arr.size() - 1]])
	quit(0)
