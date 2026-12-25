extends SceneTree
## In-process benchmark of the graphics quality presets.
##
## Separate launches drift by several ms as the GPU changes power state, so
## this loads the Bohus showcase once, locks the camera, and cycles every
## preset for several interleaved rounds, reporting the median frame time and
## texture memory per preset.
##
## Usage:
##   godot --path game --resolution 1920x1080 --script res://tools/quality_bench.gd -- [--shot overview|close|river] [--rounds 4] [--features]

const GRAPHICS_QUALITY := preload("res://scripts/graphics_quality.gd")
const SHOTS := {
	"overview": {"eye": Vector3(68.0, 56.0, 74.0), "target": Vector3(0.0, 21.0, 2.0), "fov": 45.0},
	"close": {"eye": Vector3(-46.5, 24.5, 10.5), "target": Vector3(-31.5, 22.8, 5.0), "fov": 52.0},
	"river": {"eye": Vector3(-92.0, 17.5, 88.0), "target": Vector3(-6.0, 22.0, 8.0), "fov": 46.0},
}
const SETTLE_FRAMES := 180  # SDFGI needs many frames to rebuild its cascades after a toggle
const SAMPLE_FRAMES := 90


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await RenderingServer.frame_post_draw


func _run() -> void:
	var shot_name := "overview"
	var rounds := 4
	var features := false
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--shot" and i + 1 < args.size():
			shot_name = args[i + 1]
		elif args[i] == "--rounds" and i + 1 < args.size():
			rounds = maxi(int(args[i + 1]), 1)
		elif args[i] == "--features":
			features = true

	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(12)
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

	var vp_rid := root.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	var samples := {}
	var tex_mem := {}
	for preset_id in GRAPHICS_QUALITY.PRESET_IDS:
		samples[preset_id] = []
	for r in range(rounds):
		for preset_id in GRAPHICS_QUALITY.PRESET_IDS:
			main.call("_apply_graphics_quality", preset_id)
			await _frames(SETTLE_FRAMES)
			# GPU render time of the 3D viewport per frame (median of the run),
			# not wall-clock frame pacing.
			var gpu_ms: Array = []
			for _f in range(SAMPLE_FRAMES):
				await RenderingServer.frame_post_draw
				gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
			gpu_ms.sort()
			(samples[preset_id] as Array).append(float(gpu_ms[gpu_ms.size() / 2]))
			tex_mem[preset_id] = Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0

	# The window size is what the 3D pass renders at (canvas_items stretch keeps
	# the 2D base at 1600x900 regardless of --resolution).
	var size := Vector2(DisplayServer.window_get_size())
	print("quality_bench: shot=%s %dx%d rounds=%d gpu=%s" % [shot_name, size.x, size.y, rounds, RenderingServer.get_video_adapter_name()])
	for preset_id in GRAPHICS_QUALITY.PRESET_IDS:
		var arr: Array = samples[preset_id]
		arr.sort()
		var median: float = arr[arr.size() / 2]
		print("quality_bench: %-7s GPU median %6.2f ms (%5.1f fps)  min %6.2f  max %6.2f  texture_mem %7.1f MB" % [
			preset_id, median, 1000.0 / median, arr[0], arr[arr.size() - 1], tex_mem[preset_id]])
	if features:
		# Cost of each feature relative to Ultra (Ultra minus that feature).
		var env: Environment = main.get("_environment")
		var sun: DirectionalLight3D = main.get("_sun")
		var vp := root.get_viewport()
		var toggles := {
			"ultra (all on)": func(): pass,
			"- sdfgi": func(): env.sdfgi_enabled = false,
			"- ssil": func(): env.ssil_enabled = false,
			"- ssao": func(): env.ssao_enabled = false,
			"- volumetric_fog": func(): env.volumetric_fog_enabled = false,
			"- contact_shadows": func(): sun.shadow_contact_shadows_allow = false,
			"- glow": func(): env.glow_enabled = false,
			"- shadows 2048": func(): RenderingServer.directional_shadow_atlas_set_size(2048, false),
			"render scale 0.77 FSR2": func():
				vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
				vp.scaling_3d_scale = 0.77,
			"render scale 0.77 FSR1": func():
				vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
				vp.scaling_3d_scale = 0.77,
		}
		for label in toggles:
			main.call("_apply_graphics_quality", "ultra")
			(toggles[label] as Callable).call()
			await _frames(SETTLE_FRAMES)
			var gpu_ms: Array = []
			for _f in range(SAMPLE_FRAMES):
				await RenderingServer.frame_post_draw
				gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
			gpu_ms.sort()
			print("quality_bench: feature %-24s GPU median %6.2f ms" % [label, float(gpu_ms[gpu_ms.size() / 2])])
	main.call("_apply_graphics_quality", GRAPHICS_QUALITY.DEFAULT_PRESET)
	quit(0)
