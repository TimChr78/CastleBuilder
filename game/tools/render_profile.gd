extends SceneTree
## Per-group render cost profiler for Keepwright.
##
## Loads the Bohus showcase, locks the camera on the overview (or close-wall)
## shot, then hides each group of GeometryInstance3D nodes in turn and records
## how many draw calls and primitives disappear. Also reports VRAM monitors.
## Groups are keyed by node name with trailing digits/underscores stripped, so
## "GrassChunk_12" and "GrassChunk_13" are costed together.
##
## Usage:
##   godot --path game --resolution 1280x720 --script res://tools/render_profile.gd -- [--shot close|overview] [--top 25] [--quality ultra] [--only StandardMaterial3D] [--prefix Boulders,BohusShoreline]

const SHOTS := {
	"overview": {"eye": Vector3(68.0, 56.0, 74.0), "target": Vector3(0.0, 21.0, 2.0), "fov": 45.0},
	"close": {"eye": Vector3(-46.5, 24.5, 10.5), "target": Vector3(-31.5, 22.8, 5.0), "fov": 52.0},
}


func _initialize() -> void:
	_run.call_deferred()


func _group_key(node: Node) -> String:
	var n := String(node.name)
	var regex := RegEx.create_from_string("[_\\-]?[0-9@]+$")
	while true:
		var stripped := regex.sub(n, "")
		if stripped == n:
			break
		n = stripped
	if n.is_empty() or n.begins_with("@"):
		n = node.get_class()
	# Prefix with the parent's name for context (e.g. EnvironmentProps/Grass).
	var parent := node.get_parent()
	var pn := String(parent.name) if parent != null else ""
	pn = RegEx.create_from_string("[_\\-]?[0-9@]+$").sub(pn, "")
	return "%s/%s" % [pn, n]


func _collect(node: Node, out: Dictionary) -> void:
	if node is GeometryInstance3D and (node as GeometryInstance3D).visible:
		var key := _group_key(node)
		if not out.has(key):
			out[key] = []
		out[key].append(node)
	for child in node.get_children():
		_collect(child, out)


func _collect_textures(node: Node, out: Dictionary) -> void:
	if node is GeometryInstance3D:
		var mats: Array = []
		var gi := node as GeometryInstance3D
		if gi.material_override != null:
			mats.append(gi.material_override)
		var mesh: Mesh = null
		if gi is MeshInstance3D:
			mesh = (gi as MeshInstance3D).mesh
			for s in range((gi as MeshInstance3D).get_surface_override_material_count()):
				mats.append((gi as MeshInstance3D).get_surface_override_material(s))
		elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh != null:
			mesh = (gi as MultiMeshInstance3D).multimesh.mesh
		if mesh != null:
			for s in range(mesh.get_surface_count()):
				mats.append(mesh.surface_get_material(s))
		for m in mats:
			_collect_material_textures(m, String(node.name), out)
	if node is WorldEnvironment and (node as WorldEnvironment).environment != null:
		var env := (node as WorldEnvironment).environment
		if env.sky != null:
			_collect_material_textures(env.sky.sky_material, "Sky", out)
	for child in node.get_children():
		_collect_textures(child, out)


func _collect_material_textures(m: Material, owner_name: String, out: Dictionary) -> void:
	if m == null:
		return
	for prop in m.get_property_list():
		var v = m.get(prop["name"])
		if v is Texture2D and not out.has(v):
			var label := (v as Texture2D).resource_path
			if label.is_empty():
				label = "<runtime> %s.%s" % [owner_name, prop["name"]]
			out[v] = label
	if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
		var sm := m as ShaderMaterial
		for u in sm.shader.get_shader_uniform_list():
			var v = sm.get_shader_parameter(u["name"])
			if v is Texture2D and not out.has(v):
				var label := (v as Texture2D).resource_path
				if label.is_empty():
					label = "<runtime> %s:%s" % [sm.shader.resource_path.get_file(), u["name"]]
				out[v] = label


func _settle(frames: int = 5) -> void:
	for _i in range(frames):
		await RenderingServer.frame_post_draw


var _vp_rid: RID
## When set (e.g. "StandardMaterial3D"), the instance-group table is skipped
## and the material table lists that material's slots per object group.
var _only := ""


## Median GPU render time (ms) of the main viewport over `frames` frames.
func _gpu_ms(frames: int = 40) -> float:
	await _settle(8)
	var samples: Array = []
	for _i in range(frames):
		await RenderingServer.frame_post_draw
		samples.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid))
	samples.sort()
	return float(samples[samples.size() / 2])


func _measure() -> Vector2i:
	await _settle(4)
	return Vector2i(
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	)


var _prefixes := PackedStringArray()
var _shadow_only := false


## Cost of every visible GeometryInstance3D whose name starts with one of
## `prefixes`, hidden together: interleaved shown/hidden rounds, median delta.
func _prefix_cost(main: Node, prefixes: PackedStringArray) -> void:
	var nodes: Array = []
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is GeometryInstance3D and (n as GeometryInstance3D).visible:
			for prefix in prefixes:
				if String(n.name).begins_with(prefix):
					nodes.append(n)
					break
		for child in n.get_children():
			stack.append(child)
	var deltas: Array = []
	var shown_ms: Array = []
	var counts := Vector2i.ZERO
	for _round in range(7):
		var shown := await _gpu_ms(30)
		var with := await _measure()
		var casts: Array = []
		for n in nodes:
			if _shadow_only:
				casts.append((n as GeometryInstance3D).cast_shadow)
				(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				n.visible = false
		var hidden := await _gpu_ms(30)
		var without := await _measure()
		for i in range(nodes.size()):
			if _shadow_only:
				(nodes[i] as GeometryInstance3D).cast_shadow = casts[i]
			else:
				nodes[i].visible = true
		deltas.append(shown - hidden)
		shown_ms.append(shown)
		counts = with - without
	deltas.sort()
	shown_ms.sort()
	print("render_profile: prefix %s%s: %d nodes, %d draws, %.2fM prims, GPU %.2f ms of %.2f ms" % [
		",".join(prefixes), " (shadow casting only)" if _shadow_only else "", nodes.size(), counts.x, counts.y / 1.0e6,
		deltas[deltas.size() / 2], shown_ms[shown_ms.size() / 2],
	])


func _run() -> void:
	var shot_name := "overview"
	var top := 25
	var quality := "ultra"
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--shot" and i + 1 < args.size():
			shot_name = args[i + 1]
		elif args[i] == "--top" and i + 1 < args.size():
			top = int(args[i + 1])
		elif args[i] == "--quality" and i + 1 < args.size():
			quality = args[i + 1]
		elif args[i] == "--only" and i + 1 < args.size():
			_only = args[i + 1]
		elif args[i] == "--prefix" and i + 1 < args.size():
			_prefixes = args[i + 1].split(",", false)
		elif args[i] == "--shadows":
			# With --prefix: cost only the matching nodes' shadow casting.
			_shadow_only = true

	# Frame times are meaningless under vsync (they quantise to the refresh).
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _settle(12)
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

	_vp_rid = root.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	if not _prefixes.is_empty():
		await _prefix_cost(main, _prefixes)
		quit(0)
		return
	var base := await _measure()
	var base_gpu := await _gpu_ms(60)
	var win := DisplayServer.window_get_size()
	print("render_profile: shot=%s %dx%d total draws=%d prims=%.2fM GPU %.2f ms" % [shot_name, win.x, win.y, base.x, base.y / 1.0e6, base_gpu])
	print("render_profile: texture_mem=%.1f MB  buffer_mem=%.1f MB  video_mem=%.1f MB" % [
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
	])

	# Largest textures referenced by scene materials (estimated GPU bytes).
	var textures := {}
	_collect_textures(main, textures)
	var tex_rows: Array = []
	var tex_total := 0
	for tex in textures.keys():
		var t := tex as Texture2D
		var img: Image = t.get_image() if t.get_width() * t.get_height() <= 4096 * 4096 else null
		var bytes := 0
		var fmt := -1
		var mips := false
		if img != null:
			bytes = img.get_data_size()
			fmt = img.get_format()
			mips = img.has_mipmaps()
		tex_total += bytes
		tex_rows.append({"bytes": bytes, "w": t.get_width(), "h": t.get_height(), "fmt": fmt, "mips": mips,
			"cls": t.get_class(), "path": textures[tex]})
	tex_rows.sort_custom(func(a, b): return a["bytes"] > b["bytes"])
	print("render_profile: %d material textures, %.1f MB estimated; largest:" % [tex_rows.size(), tex_total / 1048576.0])
	for i in range(mini(top, tex_rows.size())):
		var r: Dictionary = tex_rows[i]
		print("render_profile:   %7.1f MB %5dx%-5d fmt=%-2d mips=%-5s %-18s %s" % [
			r["bytes"] / 1048576.0, r["w"], r["h"], r["fmt"], str(r["mips"]), r["cls"], r["path"]])

	# Attribute render-buffer memory by toggling the heavy Environment effects.
	var env: Environment = main.get("_environment")
	if env != null and _only.is_empty():
		for fx in ["sdfgi_enabled", "volumetric_fog_enabled", "ssil_enabled", "ssao_enabled", "glow_enabled"]:
			if not bool(env.get(fx)):
				continue
			var before := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
			var on_ms := await _gpu_ms()
			env.set(fx, false)
			var off_ms := await _gpu_ms()
			var after := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
			print("render_profile: %-24s frees %6.1f MB texture mem, GPU %.2f -> %.2f ms" % [fx, (before - after) / 1048576.0, on_ms, off_ms])
			env.set(fx, true)
			await _settle(180 if fx == "sdfgi_enabled" else 6)

	# Noise floor: the same off/on/off measurement with nothing hidden. Rows
	# within a few times this of zero are not real costs.
	var noise: Array = []
	for _k in range(6):
		var a_ms := await _gpu_ms()
		var b_ms := await _gpu_ms()
		noise.append(absf(a_ms - b_ms))
	noise.sort()
	print("render_profile: noise floor (median |A-A| of 6 null toggles) %.3f ms, max %.3f ms" % [noise[3], noise[5]])

	var groups := {}
	if _only.is_empty():
		_collect(main, groups)
	var rows: Array = []
	for key in groups.keys():
		var nodes: Array = groups[key]
		for n in nodes:
			(n as GeometryInstance3D).visible = false
		var without := await _measure()
		var without_gpu := await _gpu_ms()
		for n in nodes:
			(n as GeometryInstance3D).visible = true
		# Re-measure the baseline next to each sample so GPU clock drift over
		# the run does not bias every row.
		var with_gpu := await _gpu_ms()
		rows.append({"key": key, "count": nodes.size(), "draws": base.x - without.x, "prims": base.y - without.y, "gpu": with_gpu - without_gpu})
	rows.sort_custom(func(a, b): return a["gpu"] > b["gpu"])
	print("render_profile: %-48s %6s %7s %10s %9s" % ["group (GPU ms saved when hidden)", "nodes", "draws", "prims", "GPU ms"])
	for i in range(mini(top, rows.size())):
		var r: Dictionary = rows[i]
		print("render_profile: %-48s %6d %7d %9.2fM %8.2f" % [r["key"], r["count"], r["draws"], r["prims"] / 1.0e6, r["gpu"]])

	# Same, by the material that draws each surface. Multi-surface meshes
	# (tree trunk + canopy) are split correctly: instead of hiding instances,
	# each material slot is swapped for a vertex-culling material, so only that
	# surface's cost (all passes, shadows included) disappears.
	var slots: Array = []
	_collect_material_slots(main, slots, {})
	var cull_mat := ShaderMaterial.new()
	cull_mat.shader = Shader.new()
	cull_mat.shader.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled;\nvoid vertex() { POSITION = vec4(0.0, 0.0, -2.0, 1.0); }\nvoid fragment() { ALBEDO = vec3(0.0); }\n"
	var buckets := {}
	for slot in slots:
		var bkey: String = slot["key"] if _only.is_empty() else ("%s  [%s]" % [slot["label"], slot["key"]])
		if not _only.is_empty() and slot["key"] != _only:
			continue
		if not buckets.has(bkey):
			buckets[bkey] = []
		buckets[bkey].append(slot)
	var shader_rows: Array = []
	for key in buckets.keys():
		var bucket: Array = buckets[key]
		var with_a := await _gpu_ms()
		for slot in bucket:
			_swap_slot(slot, cull_mat)
		var without_gpu := await _gpu_ms()
		for slot in bucket:
			_swap_slot(slot, slot["mat"])
		var with_b := await _gpu_ms()
		shader_rows.append({"key": key, "count": bucket.size(), "gpu": 0.5 * (with_a + with_b) - without_gpu})
	shader_rows.sort_custom(func(a, b): return a["gpu"] > b["gpu"])
	print("render_profile: %-60s %6s %9s" % ["material (GPU ms saved when its surfaces are culled)", "slots", "GPU ms"])
	for i in range(shader_rows.size() if _only.is_empty() else mini(top, shader_rows.size())):
		var r: Dictionary = shader_rows[i]
		print("render_profile: %-60s %6d %8.2f" % [r["key"], r["count"], r["gpu"]])
	quit(0)


func _material_key(m: Material) -> String:
	if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
		var path := (m as ShaderMaterial).shader.resource_path
		return path.get_file() if not path.is_empty() else "<inline shader>"
	return m.get_class()


## Every visible material slot: (instance override | surface override | mesh
## surface material), deduplicated for meshes shared by several instances.
func _collect_material_slots(node: Node, out: Array, seen: Dictionary) -> void:
	if node is GeometryInstance3D and (node as GeometryInstance3D).visible:
		var gi := node as GeometryInstance3D
		var label := RegEx.create_from_string("_cell.*$").sub(_group_key(node), "")
		if gi.material_override != null:
			out.append({"key": _material_key(gi.material_override), "label": label, "kind": 0, "obj": gi, "idx": 0, "mat": gi.material_override})
		else:
			var mesh: Mesh = null
			if gi is MeshInstance3D:
				mesh = (gi as MeshInstance3D).mesh
			elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh != null:
				mesh = (gi as MultiMeshInstance3D).multimesh.mesh
			if mesh != null:
				for si in range(mesh.get_surface_count()):
					if gi is MeshInstance3D and (gi as MeshInstance3D).get_surface_override_material(si) != null:
						var m := (gi as MeshInstance3D).get_surface_override_material(si)
						out.append({"key": _material_key(m), "label": label, "kind": 1, "obj": gi, "idx": si, "mat": m})
					elif mesh.surface_get_material(si) != null:
						var id := "%d:%d" % [mesh.get_instance_id(), si]
						if seen.has(id):
							continue
						seen[id] = true
						var m2 := mesh.surface_get_material(si)
						out.append({"key": _material_key(m2), "label": label, "kind": 2, "obj": mesh, "idx": si, "mat": m2})
	for child in node.get_children():
		_collect_material_slots(child, out, seen)


func _swap_slot(slot: Dictionary, mat: Material) -> void:
	match int(slot["kind"]):
		0: (slot["obj"] as GeometryInstance3D).material_override = mat
		1: (slot["obj"] as MeshInstance3D).set_surface_override_material(int(slot["idx"]), mat)
		2: (slot["obj"] as Mesh).surface_set_material(int(slot["idx"]), mat)
