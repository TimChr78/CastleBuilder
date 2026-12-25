extends SceneTree
## Step 0 locked-camera look-dev screenshot harness for Keepwright.
##
## Loads Bohus Fortress (fixed castle), hides all UI overlays, snaps the camera
## to deterministic locked shots (close wall, mid tower, overview, river, plus
## autumn/winter/spring overviews), records per-shot GPU performance stats, and
## saves PNGs + meta.json to the output directory.
##
## Usage:
##   godot --path game --resolution 1280x720 --script res://tools/lookdev_capture.gd -- --out /abs/path
##   [--shots 04_river,03_overview_summer] [--hide Boulders,BohusHeath] (hide layers by name prefix)
##   [--eye x,y,z --target x,y,z [--fov 40] [--season summer]] (one ad-hoc shot, id 99_custom)

const SHOTS := [
	{
		"id": "01_close_wall",
		"label": "Close Wall & Gatehouse (Summer)",
		"season": "summer",
		"eye": Vector3(-46.5, 22.8, 10.5),
		"target": Vector3(-31.5, 22.8, 5.0),
		"fov": 52.0,
	},
	{
		"id": "02_mid_tower",
		"label": "Tower & Curtain Mid-Distance (Summer)",
		"season": "summer",
		"eye": Vector3(-42.0, 34.0, 44.0),
		"target": Vector3(-12.0, 26.0, 10.0),
		"fov": 46.0,
	},
	{
		"id": "03_overview_summer",
		"label": "Castle Overview (Summer)",
		"season": "summer",
		"eye": Vector3(68.0, 56.0, 74.0),
		"target": Vector3(0.0, 21.0, 2.0),
		"fov": 45.0,
	},
	{
		"id": "04_river",
		"label": "River & Crag Approach (Summer)",
		"season": "summer",
		"eye": Vector3(-92.0, 17.5, 88.0),
		"target": Vector3(-6.0, 22.0, 8.0),
		"fov": 46.0,
	},
	{
		"id": "05_season_autumn",
		"label": "Castle Overview (Autumn)",
		"season": "autumn",
		"eye": Vector3(68.0, 56.0, 74.0),
		"target": Vector3(0.0, 21.0, 2.0),
		"fov": 45.0,
	},
	{
		"id": "06_season_winter",
		"label": "Castle Overview (Winter)",
		"season": "winter",
		"eye": Vector3(68.0, 56.0, 74.0),
		"target": Vector3(0.0, 21.0, 2.0),
		"fov": 45.0,
	},
	{
		"id": "07_season_spring",
		"label": "Castle Overview (Spring)",
		"season": "spring",
		"eye": Vector3(68.0, 56.0, 74.0),
		"target": Vector3(0.0, 21.0, 2.0),
		"fov": 45.0,
	},
]


const TRAKAI_SHOTS := [
	{
		"id": "01_bridge_approach",
		"label": "Bridge Approach & South Gatehouse (Summer)",
		"season": "summer",
		"eye": Vector3(14.0, 6.2, 82.0),
		"target": Vector3(-2.0, 11.0, 14.0),
		"fov": 46.0,
	},
	{
		"id": "02_foreburg_courtyard",
		"label": "Foreburg Towers & Donjon (Summer)",
		"season": "summer",
		"eye": Vector3(-48.0, 20.0, 56.0),
		"target": Vector3(-4.0, 12.0, 6.0),
		"fov": 46.0,
	},
	{
		"id": "03_aerial_overview",
		"label": "Lake Galvė Aerial Overview (Summer)",
		"season": "summer",
		"eye": Vector3(58.0, 54.0, 88.0),
		"target": Vector3(-2.0, 8.0, 0.0),
		"fov": 45.0,
	},
	{
		"id": "04_lake_reeds",
		"label": "Lakeside Silhouette & Reflections (Summer)",
		"season": "summer",
		"eye": Vector3(-62.0, 5.5, 76.0),
		"target": Vector3(-2.0, 12.5, 4.0),
		"fov": 44.0,
	},
	{
		"id": "05_season_autumn",
		"label": "Lake Galvė Aerial Overview (Autumn)",
		"season": "autumn",
		"eye": Vector3(58.0, 54.0, 88.0),
		"target": Vector3(-2.0, 8.0, 0.0),
		"fov": 45.0,
	},
	{
		"id": "06_season_winter",
		"label": "Lake Galvė Aerial Overview (Winter)",
		"season": "winter",
		"eye": Vector3(58.0, 54.0, 88.0),
		"target": Vector3(-2.0, 8.0, 0.0),
		"fov": 45.0,
	},
	{
		"id": "07_season_spring",
		"label": "Lake Galvė Aerial Overview (Spring)",
		"season": "spring",
		"eye": Vector3(58.0, 54.0, 88.0),
		"target": Vector3(-2.0, 8.0, 0.0),
		"fov": 45.0,
	},
]


func _initialize() -> void:
	call_deferred("_run")


func _parse_args() -> Dictionary:
	var out_dir := "/tmp/keepwright_lookdev"
	var label := ""
	var preset := "bohus"
	var gray_clay := false
	var quality := "ultra"
	var hide := PackedStringArray()
	var only_shots := PackedStringArray()
	var custom := {}
	var user_args := OS.get_cmdline_user_args()
	var i := 0
	while i < user_args.size():
		var arg := user_args[i]
		if arg == "--out" and i + 1 < user_args.size():
			out_dir = user_args[i + 1]
			i += 2
		elif arg == "--label" and i + 1 < user_args.size():
			label = user_args[i + 1]
			i += 2
		elif arg == "--preset" and i + 1 < user_args.size():
			preset = user_args[i + 1]
			i += 2
		elif arg == "--quality" and i + 1 < user_args.size():
			quality = user_args[i + 1]
			i += 2
		elif arg == "--hide" and i + 1 < user_args.size():
			hide = user_args[i + 1].split(",", false)
			i += 2
		elif arg == "--shots" and i + 1 < user_args.size():
			only_shots = user_args[i + 1].split(",", false)
			i += 2
		elif arg in ["--eye", "--target", "--fov", "--season"] and i + 1 < user_args.size():
			custom[arg.substr(2)] = user_args[i + 1]
			i += 2
		elif arg == "--gray-clay":
			gray_clay = true
			i += 1
		else:
			i += 1
	return {
		"out_dir": out_dir, "label": label, "preset": preset, "gray_clay": gray_clay, "quality": quality,
		"hide": hide, "only_shots": only_shots, "custom": custom,
	}


func _parse_vec3(text: String) -> Vector3:
	var parts := text.split(",", false)
	if parts.size() != 3:
		return Vector3.ZERO
	return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))


func _is_foliage_card_node(node: Node) -> bool:
	var n := node.name.to_lower()
	for token in [
		"grass", "ivy", "shrub", "bush", "wildflower", "reed", "flower",
		"foliage", "canopy", "leaf", "leaves", "pine", "broadleaf", "birch",
		"oak", "tree", "smokepuff", "smoke", "clover", "moss",
	]:
		if n.contains(token):
			return true
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		var mat: Material = gi.material_override
		if mat == null and gi is MeshInstance3D:
			var mi := gi as MeshInstance3D
			if mi.mesh != null and mi.mesh.get_surface_count() > 0:
				mat = mi.get_active_material(0)
		elif mat == null and gi is MultiMeshInstance3D:
			var mmi := gi as MultiMeshInstance3D
			if mmi.multimesh != null and mmi.multimesh.mesh != null and mmi.multimesh.mesh.get_surface_count() > 0:
				mat = mmi.multimesh.mesh.surface_get_material(0)
		if mat is ShaderMaterial:
			var sm := mat as ShaderMaterial
			if sm.shader != null:
				var sp := sm.shader.resource_path.to_lower()
				if sp.contains("grass") or sp.contains("foliage"):
					return true
	return false


func _apply_gray_clay_recursive(node: Node, clay_mat: StandardMaterial3D) -> void:
	if _is_foliage_card_node(node):
		if node is Node3D:
			(node as Node3D).visible = false
		return
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		gi.material_override = clay_mat
	for child in node.get_children():
		_apply_gray_clay_recursive(child, clay_mat)


func _apply_gray_clay_override(main: Node) -> void:
	var clay_mat := StandardMaterial3D.new()
	clay_mat.albedo_color = Color(0.50, 0.50, 0.50, 1.0)
	clay_mat.roughness = 0.82
	clay_mat.metallic = 0.0
	clay_mat.cull_mode = BaseMaterial3D.CULL_BACK
	_apply_gray_clay_recursive(main, clay_mat)

	var env: Environment = main.get("_environment")
	if env != null:
		env.adjustment_enabled = false
		env.adjustment_color_correction = null


## Sites without authored shots: three summer views around the orbit camera's
## framed focus (front, a low shoreline view and a high three-quarter view).
func _orbit_shots(camera: Camera3D) -> Array:
	var focus: Vector3 = camera.get("_target_focus")
	var distance: float = camera.get("_target_distance")
	var shots: Array = []
	var views := [
		["01_orbit_front", 35.0, 24.0, 1.0],
		["02_orbit_low", 150.0, 9.0, 0.85],
		["03_orbit_high", 260.0, 38.0, 1.15],
	]
	for view in views:
		var yaw := deg_to_rad(float(view[1]))
		var pitch := deg_to_rad(float(view[2]))
		var d := distance * float(view[3])
		var eye := focus + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * d
		shots.append({
			"id": view[0], "label": view[0], "season": "summer",
			"eye": eye, "target": focus, "fov": 46.0,
		})
	return shots


## Hide every GeometryInstance3D whose name starts with one of `prefixes`
## (layer attribution: `--hide Boulders,BohusHeath`).
func _hide_by_prefix(node: Node, prefixes: PackedStringArray) -> void:
	if node is GeometryInstance3D:
		for prefix in prefixes:
			if String(node.name).begins_with(prefix):
				(node as GeometryInstance3D).visible = false
				break
	for child in node.get_children():
		_hide_by_prefix(child, prefixes)


func _hide_ui(main: Node) -> void:
	for prop in [
		"_hud",
		"_agent_panel",
		"_photo_mode",
		"_codex_panel",
		"_commission_panel",
		"_settings_panel",
		"_coplay_panel",
	]:
		var node = main.get(prop)
		if node is CanvasItem or node is CanvasLayer:
			node.visible = false


func _run() -> void:
	var opts := _parse_args()
	var out_dir: String = opts["out_dir"]
	var run_label: String = opts["label"]
	var preset: String = opts["preset"]
	var gray_clay: bool = opts["gray_clay"]
	var quality: String = opts["quality"]

	var err := DirAccess.make_dir_recursive_absolute(out_dir)
	if err != OK:
		push_error("lookdev_capture: failed to create output dir %s (err=%d)" % [out_dir, err])
		quit(1)
		return

	# Frame times are meaningless under vsync (they quantise to the refresh).
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("lookdev_capture: could not load res://scenes/main.tscn")
		quit(1)
		return

	var main := packed.instantiate()
	root.add_child(main)

	# Let the default showcase build, then switch preset if requested.
	for _i in range(12):
		await RenderingServer.frame_post_draw
	if preset != "bohus" and main.has_method("_rebuild"):
		# Any main._rebuild() key: trakai, showcase (promontory), edwardian
		# (coastal headland), m2 (lake island), m0b.
		main.call("_rebuild", preset)
		for _i in range(12):
			await RenderingServer.frame_post_draw

	_hide_ui(main)
	# Pin the graphics preset so captures never depend on user://settings.json.
	if main.has_method("_apply_graphics_quality"):
		main.call("_apply_graphics_quality", quality)
	if gray_clay:
		_apply_gray_clay_override(main)
	var hide: PackedStringArray = opts["hide"]
	if not hide.is_empty():
		_hide_by_prefix(main, hide)

	var camera: Camera3D = main.get("_camera")
	var bridge = main.get("_bridge")
	if camera == null:
		push_error("lookdev_capture: main._camera is null")
		quit(1)
		return

	# Disable orbit damping so every camera transform is pixel-locked.
	camera.set_process(false)
	camera.set_process_input(false)
	camera.set_process_unhandled_input(false)

	var vp := root.get_viewport()
	var vp_size := vp.get_visible_rect().size if vp != null else Vector2(1280, 720)
	var shot_records: Array = []

	var active_shots: Array = SHOTS
	if preset == "trakai":
		active_shots = TRAKAI_SHOTS
	elif preset != "bohus":
		active_shots = _orbit_shots(camera)
	var custom: Dictionary = opts["custom"]
	if custom.has("eye") and custom.has("target"):
		active_shots = [{
			"id": "99_custom", "label": "Custom", "season": custom.get("season", "summer"),
			"eye": _parse_vec3(custom["eye"]), "target": _parse_vec3(custom["target"]),
			"fov": float(custom.get("fov", "40")),
		}]
	var only_shots: PackedStringArray = opts["only_shots"]
	for shot in active_shots:
		var shot_id: String = shot["id"]
		if not only_shots.is_empty() and not shot_id in only_shots:
			continue
		var shot_label: String = shot["label"]
		var season: String = shot["season"]
		var eye: Vector3 = shot["eye"]
		var target: Vector3 = shot["target"]
		var fov: float = shot["fov"]

		# If this is the close ground shot, keep the eye 1.65 m above local terrain
		# so it sits at realistic human eye height even if ground elevation shifts.
		if shot_id == "01_close_wall" and bridge != null and bridge.has_method("terrain_height_at"):
			var ground_y: float = float(bridge.call("terrain_height_at", eye.x, eye.z))
			eye.y = ground_y + 1.65

		main.call("_apply_visual_season", season)
		if gray_clay:
			# Season switches re-enable color LUTs; keep adjustments off in clay mode.
			var env: Environment = main.get("_environment")
			if env != null:
				env.adjustment_enabled = false
				env.adjustment_color_correction = null
		camera.fov = fov
		camera.global_position = eye
		camera.look_at(target, Vector3.UP)

		# Sync orbit camera's distance state so shadow cascade tuning matches gameplay.
		var dist := eye.distance_to(target)
		camera.set("_distance", dist)
		camera.set("_target_distance", dist)
		if main.has_method("_update_dof_distances"):
			main.call("_update_dof_distances", dist)

		# Warmup frames so shadows, SSAO, and LODs settle completely.
		for _w in range(6):
			await RenderingServer.frame_post_draw

		# Measure average frame time across 6 settled frames.
		var t0 := Time.get_ticks_usec()
		const SAMPLE_FRAMES := 30
		for _s in range(SAMPLE_FRAMES):
			await RenderingServer.frame_post_draw
		var elapsed_us := Time.get_ticks_usec() - t0
		var avg_ms := float(elapsed_us) / (1000.0 * float(SAMPLE_FRAMES))
		var fps := 1000.0 / maxf(avg_ms, 0.001)

		var img := vp.get_texture().get_image()
		var png_path := out_dir.path_join("%s.png" % shot_id)
		var save_err := img.save_png(png_path)
		if save_err != OK:
			push_error("lookdev_capture: failed to save %s (err=%d)" % [png_path, save_err])

		var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))

		shot_records.append({
			"id": shot_id,
			"label": shot_label,
			"season": season,
			"file": "%s.png" % shot_id,
			"eye": [snappedf(eye.x, 0.01), snappedf(eye.y, 0.01), snappedf(eye.z, 0.01)],
			"target": [snappedf(target.x, 0.01), snappedf(target.y, 0.01), snappedf(target.z, 0.01)],
			"fov": fov,
			"avg_frame_ms": snappedf(avg_ms, 0.01),
			"fps": snappedf(fps, 0.1),
			"draw_calls": draw_calls,
			"primitives": primitives,
		})
		print(
			"lookdev_capture: [%s] %.1f fps (%.2f ms, %d draws, %.2fM tris)"
			% [shot_id, fps, avg_ms, draw_calls, float(primitives) / 1_000_000.0]
		)

	var meta := {
		"label": run_label,
		"timestamp": Time.get_datetime_string_from_system(true, true),
		"gpu": RenderingServer.get_video_adapter_name(),
		"resolution": [int(vp_size.x), int(vp_size.y)],
		"quality": quality,
		"shots": shot_records,
	}
	var meta_path := out_dir.path_join("meta.json")
	var f := FileAccess.open(meta_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(meta, "  "))
		f.close()

	print("lookdev_capture: DONE -> %s" % out_dir)
	quit(0)
