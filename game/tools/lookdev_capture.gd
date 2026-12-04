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


func _initialize() -> void:
	call_deferred("_run")


func _parse_args() -> Dictionary:
	var out_dir := "/tmp/keepwright_lookdev"
	var label := ""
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
		else:
			i += 1
	return {"out_dir": out_dir, "label": label}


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

	var err := DirAccess.make_dir_recursive_absolute(out_dir)
	if err != OK:
		push_error("lookdev_capture: failed to create output dir %s (err=%d)" % [out_dir, err])
		quit(1)
		return

	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("lookdev_capture: could not load res://scenes/main.tscn")
		quit(1)
		return

	var main := packed.instantiate()
	root.add_child(main)

	# Let Bohus Fortress build, scatter props, and compile pipelines.
	for _i in range(12):
		await RenderingServer.frame_post_draw

	_hide_ui(main)

	var camera: Camera3D = main.get("_camera")
	var sun: DirectionalLight3D = main.get("_sun")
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

	for shot in SHOTS:
		var shot_id: String = shot["id"]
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
		camera.fov = fov
		camera.global_position = eye
		camera.look_at(target, Vector3.UP)

		# Sync orbit camera's distance state so shadow cascade tuning matches gameplay.
		var dist := eye.distance_to(target)
		camera.set("_distance", dist)
		camera.set("_target_distance", dist)
		if sun != null and camera.has_method("update_shadow_splits"):
			camera.call("update_shadow_splits", sun)

		# Warmup frames so shadows, SSAO, and LODs settle completely.
		for _w in range(6):
			await RenderingServer.frame_post_draw

		# Measure average frame time across 6 settled frames.
		var t0 := Time.get_ticks_usec()
		const SAMPLE_FRAMES := 6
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
		"shots": shot_records,
	}
	var meta_path := out_dir.path_join("meta.json")
	var f := FileAccess.open(meta_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(meta, "  "))
		f.close()

	print("lookdev_capture: DONE -> %s" % out_dir)
	quit(0)
