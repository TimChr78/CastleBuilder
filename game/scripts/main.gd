extends Node3D
## Keepwright M0a/M0b — look and feel spike.
##
## Everything is built in code (see AGENTS.md rule 5): a golden-hour
## WorldEnvironment, a warm low sun with tuned cascades, an orbit camera, the
## debug HUD and the KeepBridge GDExtension. Terrain and chunk meshes returned by
## keep-gd are already in world space, so they are wrapped in identity-transform
## MeshInstance3D nodes with visibility ranges for LOD0 (0-90 m), LOD1 (90-200 m)
## and LOD2 (200 m to infinity). Every LOD of a chunk shares one `custom_aabb` and
## zero fade margins so Godot evaluates the exact same camera distance for all
## three LODs; otherwise their slightly different mesh AABBs create pops.
##
## M0b adds the construction theater (climbing scaffolding + rising dust), the
## procedural generator audio and the interactive design-tool overlay.

const MASONRY_SHADER := preload("res://shaders/masonry.gdshader")
const MASONRY_CUTAWAY_SHADER := preload("res://shaders/masonry_cutaway.gdshader")
const TERRAIN_SHADER := preload("res://shaders/terrain.gdshader")
const WATER_SHADER := preload("res://shaders/water.gdshader")
## Painterly cloud sky. Loaded defensively in `_setup_environment()` so a fresh
## checkout or a parallel edit still falls back to ProceduralSkyMaterial.
const SKY_CLOUDS_SHADER_PATH := "res://shaders/sky_clouds.gdshader"
# Scene-linear equator colors measured from our CC0 Poly Haven puresky EXR HDRIs
# (sunflowers_puresky, kloppenheim_06_puresky, evening_road_01_puresky), shared by fog & water.
const HDR_SKIES := {
	"summer": ["res://assets/textures/sky_summer_golden.exr", Color(0.44, 0.46, 0.39)],
	"autumn": ["res://assets/textures/sky_autumn_amber.exr", Color(0.76, 0.68, 0.58)],
	"winter": ["res://assets/textures/sky_winter_nordic.exr", Color(0.74, 0.84, 0.90)],
}
const ORBIT_CAMERA_SCRIPT := preload("res://scripts/orbit_camera.gd")
const DEBUG_HUD_SCRIPT := preload("res://scripts/debug_hud.gd")
const CONSTRUCTION_FX_SCRIPT := preload("res://scripts/construction_fx.gd")
const BUILD_AUDIO_SCRIPT := preload("res://scripts/build_audio.gd")
const DESIGN_TOOL_SCRIPT := preload("res://scripts/design_tool.gd")
const AGENT_PANEL_SCRIPT := preload("res://scripts/agent_panel.gd")
const INTERIOR_PROPS_SCRIPT := preload("res://scripts/interior_props.gd")
const ENVIRONMENT_PROPS_SCRIPT := preload("res://scripts/environment_props.gd")
const CASTLE_LIFE_SCRIPT := preload("res://scripts/castle_life.gd")
const PHOTO_MODE_SCRIPT := preload("res://scripts/photo_mode.gd")
const CODEX_PANEL_SCRIPT := preload("res://scripts/codex_panel.gd")
const COMMISSION_PANEL_SCRIPT := preload("res://scripts/commission_panel.gd")
const SETTINGS_PANEL_SCRIPT := preload("res://scripts/settings_panel.gd")
const COPLAY_NET_SCRIPT := preload("res://scripts/coplay_net.gd")
const COPLAY_PANEL_SCRIPT := preload("res://scripts/coplay_panel.gd")
const PROCEDURAL_TEXTURES := preload("res://scripts/procedural_textures.gd")
const TEXTURE_LOADER := preload("res://scripts/texture_loader.gd")
const GRAPHICS_QUALITY := preload("res://scripts/graphics_quality.gd")
const NOISE_LATTICE := preload("res://scripts/noise_lattice.gd")

## Preferred loopback port for the live MCP/JSON-RPC control server.
const CONTROL_PORT := 17731
## Captured render_view size requested by agents (architecture section 7.3).
const RENDER_VIEW_SIZE := Vector2i(768, 512)

# Chunk visibility ranges in metres. Keep aligned with the M0a budget. LOD0
# extends far enough that the default framing (~50 m) always shows full detail.
const LOD_BEGIN := [0.0, 180.0, 380.0]
## 0.0 means "infinite far distance": distant chunks never disappear.
const LOD_END := [180.0, 380.0, 0.0]

## Seconds for the construction front to sweep 0 → 1 at 1× speed; the HUD's
## 4× and 20× presets divide this by the speed multiplier.
const BASE_BUILD_SECONDS := 30.0
## Time-lapse replay duration and camera yaw rate (radians/second).
const TIMELAPSE_SECONDS := 9.0
const TIMELAPSE_YAW_RATE := 0.28

## Save slot shared by the HUD Save/Load buttons.
const SAVE_PATH := "user://castle.keep.json"

## M4b proposal-ghost palettes. The amber option is the colourblind-safe
## high-contrast choice against green terrain and blue sky.
const GHOST_COLOR_DEFAULT := Color(0.24, 0.84, 1.0, 0.36)
const GHOST_COLOR_HIGH_CONTRAST := Color(1.0, 0.72, 0.18, 0.42)

var _bridge: Object
var _camera: Camera3D
var _hud: CanvasLayer
var _sun: DirectionalLight3D
var _fx: Node3D
var _audio: Node
var _design_tool: Node3D
var _agent_panel: CanvasLayer
var _ghost_root: Node3D
var _ghost_material: StandardMaterial3D
var _ghost_nodes: Array[MeshInstance3D] = []
var _ghost_visibility: Dictionary = {}
var _control_token := ""
var _control_url := ""

var _interior_props: Node3D
var _environment_props: Node3D
var _castle_life: Node3D
var _photo_mode: CanvasLayer
var _codex_panel: CanvasLayer
var _commission_panel: CanvasLayer
var _settings_panel: CanvasLayer
var _coplay_net: Node3D
var _coplay_panel: CanvasLayer
var _coplay_marker_timer := 0.0
var _coplay_heartbeat_timer := 0.0
## Latest authoritative hashes seen in a scene payload, reused for the host's
## periodic clock/hash heartbeat without rebuilding the layout.
var _coplay_doc_hash := ""
var _coplay_layout_hash := ""
## True once the guest has applied its first host snapshot; later resyncs must
## not reset the build clock or reframe the guest's camera.
var _coplay_has_snapshot := false
var _panorama_sky_material: PanoramaSkyMaterial
var _hdr_sky_textures: Dictionary[String, Texture2D] = {}
var _sky_material: ProceduralSkyMaterial
## Painterly cloud sky, driven in `_apply_sun_time()`. Null when the shader is
## unavailable (fresh checkout / parallel edit), in which case the procedural
## fallback sky is used instead.
var _sky_shader_material: ShaderMaterial
var _environment: Environment
var _color_luts: Dictionary[String, ImageTexture3D] = {}
var _cutaway_mode := 0
var _cutaway_pos := 100.0
var _masonry_bounds := AABB(Vector3(-12.0, 0.0, -12.0), Vector3(24.0, 12.0, 24.0))
var _ground_min_y := 0.0
var _ground_max_y := 0.0
var _ground_median_y := 0.0
var _terrain_tool := ""
var _default_fov := 75.0
## Opt-in photo-mode diorama DOF. Attached to the orbit camera and left fully
## disabled at all other times so gameplay shots stay razor sharp.
var _camera_attributes: CameraAttributesPractical
var _dof_active := false
## Water height of the active site, reused when rebuilding procedural props.
var _water_level := 0.0
## Live visual season for the diorama ("summer" default). Driven by the
## photo-bar season button and by Commission season changes; it re-tints the
## terrain, masonry, foliage and sky rig without rebuilding any geometry.
var _visual_season := "summer"
## Last hour handed to `_apply_sun_time`; replayed so a season change can regrade
## the whole lighting rig without inventing a new sun position.
var _sun_hour := 16.2
# Active graphics quality preset (graphics_quality.gd) and the ambient energy
# the site/season/time-of-day code chose for the SDFGI-lit reference look; the
# preset scales it up when SDFGI bounce is off.
var _graphics_quality: String = GRAPHICS_QUALITY.DEFAULT_PRESET
var _reference_ambient_energy := 0.24
## Cached procedural texture set (ashlar, meadow, cliff and the foliage
## leaf-cluster / pine-bough atlases) shared by the masonry, terrain and
## environment-prop materials.
var _procedural_textures: Dictionary = {}
var _reduced_motion := false

var _masonry_material: Material
var _cutaway_material: ShaderMaterial
var _terrain_material: ShaderMaterial
var _water_material: ShaderMaterial
var _water_instance: MeshInstance3D
var _chunk_instances: Array[MeshInstance3D] = []
## Chunk meshes only (no terrain); their material is swapped for the cutaway
## render pass while a dollhouse cut is active (M4b).
var _masonry_instances: Array[MeshInstance3D] = []

var _build_front := 1.0
var _playing := false
var _speed_multiplier := 1.0
var _timelapse_active := false
var _timelapse_elapsed := 0.0
var _render_view_busy := false
var _tick_timer := 0.0
var _mode_busy := false
var _winter_frost := false
var _commission_active := false
var _commission_was_visible := false
# Loop 17B per-site shadow rig: the Headland's wide view needs a longer cascade
# so its trees keep crisp silhouette shadows, while the closer citadel sites
# stay on the tight 120 m rig. _enforce_shadow_rig() re-applies these values
# after every camera update so the orbit camera can never flatten them.
var _site_shadow_max_distance := 105.0
var _site_shadow_blur := 0.35
var _site_shadow_normal_bias := 2.0
var _site_shadow_split_1 := 0.06
var _site_shadow_split_2 := 0.18
var _site_shadow_split_3 := 0.42
# Phase 18A: the live site id so _apply_sun_time can lift the Headland key
# without disturbing the other sites' exact sun elevation.
var _active_site_id := "m0a_promontory"
# Phase 35B: two lightweight localized FogVolumes over the upper Bohus river
# valley bends. They are created once and only made visible on Bagaholmen, so
# every other site keeps its clean aerial haze untouched.
var _valley_mist_nodes: Array[FogVolume] = []
var _valley_mist_materials: Array[FogMaterial] = []
# Debounced prop/mask rebuild after interactive terrain sculpting so brush
# strokes swap only the terrain mesh immediately instead of stalling on a full
# tree/grass/mask rebuild every tick.
var _sculpt_rebuild_timer: Timer
var _pending_sculpt_scene: Dictionary = {}


func _ready() -> void:
	NOISE_LATTICE.install()
	_make_materials()
	_setup_environment()
	_setup_sun()
	_setup_camera()
	_setup_hud()
	_setup_feel()
	_setup_bridge()
	_setup_agent_layer()
	_setup_interior_props()
	_setup_world_detail()
	_setup_photo_mode()
	_setup_codex()
	_setup_commission_panel()
	_setup_settings_panel()
	_setup_coplay()
	_sculpt_rebuild_timer = Timer.new()
	_sculpt_rebuild_timer.one_shot = true
	_sculpt_rebuild_timer.wait_time = 0.45
	_sculpt_rebuild_timer.timeout.connect(_flush_pending_sculpt_rebuild)
	add_child(_sculpt_rebuild_timer)

	if _bridge != null:
		_start_control_server()
		_rebuild("bohus")
		_refresh_commission_panel()


func _process(delta: float) -> void:
	if _sun != null:
		# The per-site cascade rig is the single owner of the sun's shadow
		# parameters (the old camera-reactive retune was overwritten here
		# every frame anyway).
		_enforce_shadow_rig()

	if _camera_attributes != null and _camera != null:
		_update_dof_distances(float(_camera.call("get_view_distance")))

	# Zoom-reactive procedural mix + stone-setting ticks while the build plays.
	if _audio != null and _camera != null:
		_audio.call("set_camera_distance", float(_camera.call("get_view_distance")))

	if _timelapse_active:
		if _winter_frost:
			# Frost season also pauses the time-lapse replay (L4): the masons
			# have stopped raising courses, so the front must not creep up.
			if _hud != null:
				_hud.call(
					"set_tool_status",
					"Winter frost — time-lapse paused while fresh walls are thatched"
				)
		else:
			_timelapse_elapsed += delta
			var progress := clampf(_timelapse_elapsed / TIMELAPSE_SECONDS, 0.0, 1.0)
			_apply_build_front(progress)
			if _hud != null:
				_hud.call("set_build_front", _build_front)
			if _build_front > 0.01 and _audio != null:
				_tick_timer -= delta
				if _tick_timer <= 0.0:
					_audio.call("play_stone_tick", _build_front)
					_tick_timer = randf_range(0.08, 0.18)
			if progress >= 1.0:
				_stop_timelapse(true)
	elif _playing:
		if _winter_frost:
			# Frost season: the masons thatch the fresh wall tops and stop
			# raising courses until spring. Never advance the visible build.
			if _hud != null:
				_hud.call(
					"set_tool_status",
					"Winter frost — construction paused while fresh walls are thatched"
				)
		elif _build_front < 1.0:
			# Guard against a zero/huge multiplier; Instant is handled by snapping.
			var speed := maxf(_speed_multiplier, 0.01)
			_apply_build_front(
				minf(_build_front + delta * speed / BASE_BUILD_SECONDS, 1.0)
			)
			if _hud != null:
				_hud.call("set_build_front", _build_front)
		# Hold the finished wall at 1.0 instead of wrapping back to bare ground.
		if _build_front >= 1.0:
			_playing = false
			if _hud != null:
				_hud.call("set_playing", false)
		elif not _winter_frost and _build_front > 0.01 and _audio != null:
			_tick_timer -= delta
			if _tick_timer <= 0.0:
				_audio.call("play_stone_tick", _build_front)
				_tick_timer = randf_range(0.08, 0.18)

	_poll_control()
	_update_coplay_presence(delta)
	_update_coplay_heartbeat(delta)


func _load_pbr_texture(res_path: String) -> Texture2D:
	return TEXTURE_LOADER.texture(res_path)


const MASONRY_SIMPLE_SHADER := preload("res://shaders/masonry_simple.gdshader")


func _make_standard_masonry_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = MASONRY_SIMPLE_SHADER
	var base := "res://assets/textures/pbr/cc0_castle_wall_slates/"
	mat.set_shader_parameter("albedo_tex", _load_pbr_texture(base + "albedo.jpg"))
	mat.set_shader_parameter("normal_tex", _load_pbr_texture(base + "normal.png"))
	mat.set_shader_parameter("roughness_tex", _load_pbr_texture(base + "roughness.png"))
	mat.set_shader_parameter("ao_tex", _load_pbr_texture(base + "ao.png"))
	mat.set_shader_parameter("height_tex", _load_pbr_texture(base + "height.png"))
	var brick_dir := "res://assets/textures/pbr/cc0_castle_brick_02_red/"
	var tile_dir := "res://assets/textures/pbr/cc0_clay_roof_tiles_02/"
	mat.set_shader_parameter("dual_brick_mode", false)
	mat.set_shader_parameter("brick_albedo_tex", _load_pbr_texture(brick_dir + "albedo.png"))
	mat.set_shader_parameter("brick_normal_tex", _load_pbr_texture(brick_dir + "normal.png"))
	mat.set_shader_parameter("brick_roughness_tex", _load_pbr_texture(brick_dir + "roughness.png"))
	mat.set_shader_parameter("brick_ao_tex", _load_pbr_texture(brick_dir + "ao.png"))
	mat.set_shader_parameter("roof_tile_albedo_tex", _load_pbr_texture(tile_dir + "albedo.png"))
	mat.set_shader_parameter("roof_tile_normal_tex", _load_pbr_texture(tile_dir + "normal.png"))
	mat.set_shader_parameter("roof_tile_roughness_tex", _load_pbr_texture(tile_dir + "roughness.png"))
	mat.set_shader_parameter("roof_tile_ao_tex", _load_pbr_texture(tile_dir + "ao.png"))
	var slate_dir := "res://assets/textures/pbr/cc0_roof_slates_03/"
	mat.set_shader_parameter("slate_roof_albedo_tex", _load_pbr_texture(slate_dir + "albedo.jpg"))
	mat.set_shader_parameter("slate_roof_normal_tex", _load_pbr_texture(slate_dir + "normal.png"))
	mat.set_shader_parameter("slate_roof_roughness_tex", _load_pbr_texture(slate_dir + "roughness.png"))
	mat.set_shader_parameter("slate_roof_ao_tex", _load_pbr_texture(slate_dir + "ao.png"))
	mat.set_shader_parameter("brick_transition_y", 6.2)
	mat.set_shader_parameter("stone_tint", Color(0.64, 0.70, 0.78))
	mat.set_shader_parameter("desaturate", 0.34)
	mat.set_shader_parameter("tile_scale", 0.24)
	mat.set_shader_parameter("normal_strength", 1.65)
	mat.set_shader_parameter("parallax_depth", 0.028)
	mat.set_shader_parameter("ao_strength", 0.65)
	mat.set_shader_parameter("macro_variation", 0.22)
	mat.set_shader_parameter("build_front", 1.0)
	return mat


func _make_materials() -> void:
	# Step 2 (Remove before you add): replace the 2,225-line masonry.gdshader
	# with a clean StandardMaterial3D driven by a scanned CC0 PBR stone set.
	_masonry_material = _make_standard_masonry_material()

	# Dollhouse pass: identical shading, but with back-face culling disabled so
	# sliced walls show their interior. Only assigned while a cut is active.
	_cutaway_material = ShaderMaterial.new()
	_cutaway_material.shader = MASONRY_CUTAWAY_SHADER
	_cutaway_material.set_shader_parameter("build_front", 1.0)

	_terrain_material = ShaderMaterial.new()
	_terrain_material.shader = TERRAIN_SHADER

	_water_material = ShaderMaterial.new()
	_water_material.shader = WATER_SHADER

	_apply_procedural_textures()


## Build the deterministic, seamless, hardware-mipmapped texture set once and
## bind it to both masonry passes and the terrain splat. Every texture carries a
## full mip chain, so distant walls and headland turf stay crisp instead of
## shimmering.
func _apply_procedural_textures() -> void:
	_procedural_textures = PROCEDURAL_TEXTURES.build_all()
	var tex := _procedural_textures
	_set_masonry_parameter("ashlar_normal_tex", tex["ashlar_normal"])
	_set_masonry_parameter("ashlar_detail_tex", tex["ashlar_detail"])
	_set_masonry_parameter("use_ashlar_textures", true)
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("meadow_albedo_tex", tex["meadow_albedo"])
		_terrain_material.set_shader_parameter("meadow_normal_tex", tex["meadow_normal"])
		_terrain_material.set_shader_parameter("cliff_normal_tex", tex["cliff_normal"])
		_terrain_material.set_shader_parameter("cliff_detail_tex", tex["cliff_detail"])
		_terrain_material.set_shader_parameter("use_terrain_textures", true)


## Mirror a shared masonry uniform onto both render passes so a material swap
## never shows a stale construction front, palette, frost or light direction.
func _set_masonry_parameter(parameter: StringName, value: Variant) -> void:
	if _masonry_material is ShaderMaterial:
		(_masonry_material as ShaderMaterial).set_shader_parameter(parameter, value)
	if _cutaway_material != null:
		_cutaway_material.set_shader_parameter(parameter, value)


## Retint the shared terrain material and place the water plane for a site.
## Heights come from core/keep-core/src/terrain.rs:
##   promontory  plateau +10.5 m, river shelf bottom -12.7 m  -> river at -6.0 m
##   headland    upper shelf +17.5 m, sea-cliff foot  -16.0 m -> sea at -0.3 m
##   lake        island +4.2 m, lake basin -3.44 m            -> lake at -1.6 m
func _apply_site_look(site_id: String) -> void:
	var site_changed := site_id != _active_site_id
	_active_site_id = site_id
	var grass_tint := Color(1.0, 1.0, 1.0)
	var rock_tint := Color(1.0, 1.0, 1.0)
	var grass_lush := Color(0.24, 0.34, 0.16)
	var grass_dry := Color(0.34, 0.35, 0.19)
	var bedrock_color := Color(0.46, 0.46, 0.42)
	var scree_color := Color(0.34, 0.29, 0.21)
	var shore_height := -1000.0
	var wet_band := 0.0
	var water_level := 0.0
	var water_shallow := Color(0.16, 0.42, 0.40)
	var water_deep := Color(0.05, 0.18, 0.23)
	var water_foam := Color(0.84, 0.88, 0.84)
	# Slope thresholds are per-site so lush turf can hold the flat coastal
	# shelves while real granite cliffs still expose bare stone.
	var grass_slope_limit := 0.30
	var scree_slope := 0.45
	var bedrock_slope := 0.68
	# Phase 14A shadow balance for the 4x sharper 8192 shadow map. The old 0.07
	# depth bias + 2.05 normal offset was tuned for the coarser 4096 map and now
	# over-compensates: 1.35 clears the wall/merlon acne while staying tight
	# enough that the Headland's sloped terrain no longer smears tree shadows.
	var shadow_bias := 0.06
	# Every site starts on the tight 185 m citadel rig with the steep splits and
	# a tight 0.28 blur; the wide Headland view overrides the span below.
	_site_shadow_max_distance = 220.0
	_site_shadow_blur = 0.24
	_site_shadow_normal_bias = 2.0
	_site_shadow_split_1 = 0.08
	_site_shadow_split_2 = 0.22
	_site_shadow_split_3 = 0.50
	# Foot of this site's masonry for the weathered damp/moss course. The old
	# 0.0 default meant Bohus (y ~ 20 m) and the headland (y ~ 9 m) masonry sat
	# far above the band, so weathered_stone() never drew base-of-wall AO.
	var wet_base_y := 6.0

	match site_id:
		"bohus_bagaholmen":
			# Bagaholmen: cool Nordic pine-meadow turf over grey-rose granite
			# rising straight from the Göta älv / Nordre älv fork.
			grass_lush = Color(0.18, 0.30, 0.14)
			grass_dry = Color(0.30, 0.32, 0.19)
			# Deep weathered granite: cool grey-slate Nordic crag instead of brown soil.
			bedrock_color = Color(0.34, 0.35, 0.36)
			scree_color = Color(0.26, 0.28, 0.26)
			rock_tint = Color(0.95, 0.96, 0.98)
			grass_slope_limit = 0.30
			scree_slope = 0.40
			bedrock_slope = 0.54
			shore_height = 0.0
			wet_band = 2.8
			water_level = 0.0
			# One cohesive Nordic river: the shallow band sits close in
			# luminance to the deep channel so the forks and the basin read as
			# a single emerald-teal water body from the plan view, never a
			# bright turquoise band edged with white.
			water_shallow = Color(0.05, 0.11, 0.12)
			water_deep = Color(0.018, 0.042, 0.055)
			water_foam = Color(0.68, 0.72, 0.72)
			wet_base_y = 19.5
		"trakai_island":
			# Lake Galvė (Trakai, Lithuania): lush green glacial moraine lawn
			# rising gently out of deep blue-teal lake water.
			grass_lush = Color(0.19, 0.35, 0.14)
			grass_dry = Color(0.31, 0.40, 0.17)
			bedrock_color = Color(0.38, 0.37, 0.35)
			scree_color = Color(0.28, 0.27, 0.23)
			rock_tint = Color(0.92, 0.90, 0.86)
			grass_slope_limit = 0.68
			scree_slope = 0.78
			bedrock_slope = 0.86
			shore_height = 0.0
			wet_band = 0.35
			water_level = 0.0
			water_shallow = Color(0.04, 0.15, 0.20)
			water_deep = Color(0.012, 0.058, 0.115)
			water_foam = Color(0.72, 0.78, 0.80)
			wet_base_y = 1.8
		"coastal_headland":
			# Lush windswept coastal turf over weathered slate-grey sea cliffs.
			grass_tint = Color(0.92, 1.04, 0.92)
			rock_tint = Color(0.90, 0.95, 1.00)
			grass_lush = Color(0.23, 0.36, 0.15)
			grass_dry = Color(0.34, 0.37, 0.20)
			bedrock_color = Color(0.38, 0.41, 0.39)
			scree_color = Color(0.23, 0.25, 0.19)
			# Phase 31B: the 0.42 slope limit broke the rolling grassy ditch
			# mounds around the castle into muddy grey-brown scree blotches.
			# Raising it keeps that turf lush green, while 0.70 keeps full
			# grey bedrock on the steep coastal cliffs above it.
			grass_slope_limit = 0.54
			scree_slope = 0.70
			bedrock_slope = 0.80
			wet_base_y = 8.5
			shore_height = -0.3
			wet_band = 2.6
			water_level = -0.3
			# Rich Welsh maritime sapphire: deep cold water under a golden
			# sky, never a pale grey sky-mirror stripe.
			water_shallow = Color(0.05, 0.17, 0.26)
			water_deep = Color(0.02, 0.08, 0.16)
			water_foam = Color(0.78, 0.84, 0.84)
			# Phase 28B: the Phase 27B 1.65 blur smeared the low-res shadow
			# texels into brush-stroke streaks across the grass, and the 125 m
			# cascade spent half its 8192 px budget far out at sea. A 0.65 blur
			# keeps the shade crisp, and a 95 m cascade concentrates the whole
			# shadow map on the Headland castle and its foreground meadow.
			# The 0.85 normal bias and tighter splits keep the shorter cascade
			# free of self-shadow acne on the battered masonry.
			_site_shadow_max_distance = 95.0
			_site_shadow_blur = 0.65
			_site_shadow_normal_bias = 0.85
			_site_shadow_split_1 = 0.08
			_site_shadow_split_2 = 0.22
			_site_shadow_split_3 = 0.48
		"lake_island":
			# Lush damp island grass rising out of a blue-green lake.
			grass_tint = Color(0.94, 1.12, 0.84)
			rock_tint = Color(0.95, 0.99, 0.98)
			grass_lush = Color(0.22, 0.36, 0.16)
			grass_dry = Color(0.32, 0.38, 0.20)
			bedrock_color = Color(0.42, 0.45, 0.43)
			scree_color = Color(0.31, 0.28, 0.21)
			grass_slope_limit = 0.34
			scree_slope = 0.48
			bedrock_slope = 0.70
			shore_height = -1.6
			wet_band = 3.0
			water_level = -1.6
			water_shallow = Color(0.16, 0.44, 0.40)
			water_deep = Color(0.05, 0.19, 0.22)
			water_foam = Color(0.80, 0.84, 0.78)
			wet_base_y = 2.0
		_:
			# m0a_promontory (and any unknown id): green upland meadow, warm pale
			# limestone cliff and a dark wet river bank in the lower shelf.
			grass_tint = Color(1.02, 1.06, 0.94)
			rock_tint = Color(1.20, 1.07, 0.88)
			grass_lush = Color(0.24, 0.34, 0.16)
			grass_dry = Color(0.35, 0.34, 0.19)
			shore_height = -6.0
			wet_band = 3.5
			water_level = -6.0
			water_shallow = Color(0.18, 0.34, 0.30)
			water_deep = Color(0.06, 0.16, 0.15)
			water_foam = Color(0.72, 0.76, 0.70)

	_set_masonry_parameter("dual_brick_mode", site_id == "trakai_island")
	_set_masonry_parameter("brick_transition_y", 6.2)
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("grass_lush", grass_lush)
		_terrain_material.set_shader_parameter("grass_dry", grass_dry)
		_terrain_material.set_shader_parameter("grass_tint", grass_tint)
		_terrain_material.set_shader_parameter("rock_tint", rock_tint)
		_terrain_material.set_shader_parameter("bedrock_color", bedrock_color)
		_terrain_material.set_shader_parameter("scree_color", scree_color)
		_terrain_material.set_shader_parameter("grass_slope_limit", grass_slope_limit)
		_terrain_material.set_shader_parameter("scree_slope", scree_slope)
		_terrain_material.set_shader_parameter("bedrock_slope", bedrock_slope)
		_terrain_material.set_shader_parameter("shore_height", shore_height)
		_terrain_material.set_shader_parameter("wet_shore_band", wet_band)
		var lake_island := site_id == "lake_island"
		_terrain_material.set_shader_parameter("damp_lake_island", lake_island)
		_terrain_material.set_shader_parameter("trakai_courtyard", site_id == "trakai_island")
		_terrain_material.set_shader_parameter(
			"lakebed_color", Color(0.22, 0.20, 0.13) if lake_island else Color(0.29, 0.30, 0.26)
		)

	_configure_water(water_level, water_shallow, water_deep, water_foam)
	_water_level = water_level
	_set_masonry_parameter("wet_base_y", wet_base_y)
	if _sun != null:
		# Loop 17B per-site rig: the Headland rides a wider 135 m cascade so
		# distant tree silhouettes stay crisp, while the citadel sites keep the
		# tight 185 m rig. Values live on the _site_* members so
		# _enforce_shadow_rig() can restore them every frame.
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		_sun.directional_shadow_split_1 = 0.08
		_sun.directional_shadow_split_2 = 0.22
		_sun.directional_shadow_split_3 = 0.50
		_sun.directional_shadow_blend_splits = true
		_sun.directional_shadow_max_distance = maxf(_site_shadow_max_distance, 220.0)
		# Fade only the outermost fifth of the span (80% -> 100%) so the far
		# cascade edge dissolves before it can smear into a hard shadow ring.
		_sun.directional_shadow_fade_start = 0.80
		_sun.shadow_bias = shadow_bias
		_sun.shadow_normal_bias = _site_shadow_normal_bias
		_sun.shadow_blur = _site_shadow_blur
		# Phase 13A: a 25 m pancake keeps tall Bohus/Baltic keeps inside the
		# shadow ortho volume without widening the cascade and losing precision.
		_sun.directional_shadow_pancake_size = 25.0
	# Phase 35B: toggle the localized Bohus valley mist to match the new site.
	_ensure_valley_mist()
	# Phase 18A: replay the current hour so a site switch re-evaluates the
	# Headland's lifted sun elevation instead of keeping the previous site's arc.
	if site_changed:
		_apply_sun_time(_sun_hour)


func _ensure_water() -> void:
	if _water_instance != null and is_instance_valid(_water_instance):
		return
	var plane := PlaneMesh.new()
	# Phase 26B: 10 km (5 km in every direction) carries the sea all the way to
	# the geometric horizon on the flat Headland, so the far sapphire ocean
	# meets the coastal sky with no visible plane edge anywhere. The camera's
	# 6000 m far clip keeps that horizon inside the frustum.
	plane.size = Vector2(10000.0, 10000.0)
	_water_instance = MeshInstance3D.new()
	_water_instance.name = "Water"
	_water_instance.mesh = plane
	_water_instance.material_override = _water_material
	_water_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_water_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_water_instance)


func _configure_water(
	level: float, shallow: Color, deep: Color, foam: Color
) -> void:
	_ensure_water()
	_water_instance.position = Vector3(0.0, level, 0.0)
	_water_instance.visible = true
	if _water_material != null:
		_water_material.set_shader_parameter("shallow_color", shallow)
		_water_material.set_shader_parameter("deep_color", deep)
		_water_material.set_shader_parameter("foam_color", foam)
		_water_material.set_shader_parameter("sheltered_lake", _active_site_id == "lake_island" or _active_site_id == "trakai_island")
		_water_material.set_shader_parameter("bohus_river", _active_site_id == "bohus_bagaholmen")
		_water_material.set_shader_parameter("trakai_lake", _active_site_id == "trakai_island")


func _load_hdr_sky_texture(res_path: String) -> Texture2D:
	if not _hdr_sky_textures.has(res_path):
		# Imported as BC6H (tools/apply_texture_import_presets.py).
		_hdr_sky_textures[res_path] = TEXTURE_LOADER.texture(res_path)
	return _hdr_sky_textures[res_path]


func _setup_environment() -> void:
	var horizon := Color(0.68, 0.76, 0.84)
	var top_color := Color(0.22, 0.40, 0.70)
	var sun_sky_color := Color(1.0, 0.90, 0.74)
	var sky := Sky.new()
	var sky_shader: Shader = null
	if ResourceLoader.exists(SKY_CLOUDS_SHADER_PATH):
		sky_shader = load(SKY_CLOUDS_SHADER_PATH) as Shader
	if sky_shader != null:
		# Painterly sunlit cumulus sky. The shader keeps the exact horizon
		# colour below the eye equator so fog and water meet it seamlessly.
		var shader_material := ShaderMaterial.new()
		shader_material.shader = sky_shader
		shader_material.set_shader_parameter("sky_top_color", top_color)
		shader_material.set_shader_parameter("sky_horizon_color", horizon)
		shader_material.set_shader_parameter("sun_color", sun_sky_color)
		sky.sky_material = shader_material
		_sky_shader_material = shader_material
		_sky_material = null
	else:
		var sky_material := ProceduralSkyMaterial.new()
		# Deeper Nordic zenith over a cool pale horizon: the 0.19 curve gives a
		# slightly richer atmospheric gradient so the high sky reads as real depth
		# above the citadel instead of a flat blue sheet.
		sky_material.sky_top_color = top_color
		sky_material.sky_horizon_color = horizon
		sky_material.sky_curve = 0.19
		sky_material.sky_energy_multiplier = 1.0
		# The ground hemisphere must meet the sky horizon EXACTLY at BOTH ends: the
		# old darkened ground_bottom_color painted a grey horizontal band between
		# the water plane edge and the sky equator in all four views.
		sky_material.ground_horizon_color = horizon
		sky_material.ground_bottom_color = horizon
		sky_material.ground_curve = 0.05
		sky_material.sun_angle_max = 18.0
		sky_material.sun_curve = 0.08
		sky_material.use_debanding = true
		sky.sky_material = sky_material
		_sky_material = sky_material

	var summer_texture := _load_hdr_sky_texture(HDR_SKIES["summer"][0])
	if summer_texture != null:
		_panorama_sky_material = PanoramaSkyMaterial.new()
		_panorama_sky_material.panorama = summer_texture
		_panorama_sky_material.filter = true
		_panorama_sky_material.energy_multiplier = 1.0
		sky.sky_material = _panorama_sky_material

	var environment := Environment.new()
	_environment = environment
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	# Phase 1A: with SDFGI + SSIL computing true sky and bounce light, ambient
	# can come from the sky itself at a low energy instead of a flat colour
	# wash. Shadows then carry authentic multi-bounce GI depth and the granite
	# reads sculptural rather than milky.
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_sky_contribution = 0.92
	environment.ambient_light_color = Color(0.76, 0.80, 0.86)
	environment.ambient_light_energy = 0.24
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# AgX tone mapping with wide filmic shoulder and sunlit Nordic clarity.
	environment.background_energy_multiplier = 1.48
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.06
	environment.tonemap_white = 6.5

	# Subtle cinematic glow on sunlit highlights.
	environment.glow_enabled = true
	environment.glow_normalized = true
	environment.glow_intensity = 0.24
	environment.glow_strength = 0.65
	environment.glow_bloom = 0.09
	environment.glow_hdr_threshold = 1.18
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT

	# Contact darkening in wall corners, under eaves, and along plinths.
	environment.ssao_enabled = true
	environment.ssao_radius = 1.6
	environment.ssao_intensity = 1.55
	environment.ssao_power = 1.45
	environment.ssao_detail = 0.55
	environment.ssao_horizon = 0.06
	environment.ssao_sharpness = 0.96
	environment.ssao_light_affect = 0.12

	# Screen-space indirect lighting for local crevice and ground-to-wall bounce.
	environment.ssil_enabled = true
	environment.ssil_radius = 4.5
	environment.ssil_intensity = 0.90
	environment.ssil_sharpness = 0.95
	environment.ssil_normal_rejection = 1.0

	environment.ssr_enabled = false

	# Real-time SDFGI multi-bounce lighting with occlusion OFF so thick masonry
	# probes never crush exterior walls to #000000.
	environment.sdfgi_enabled = true
	environment.sdfgi_use_occlusion = false
	environment.sdfgi_read_sky_light = true
	environment.sdfgi_bounce_feedback = 0.60
	environment.sdfgi_cascades = 4
	environment.sdfgi_min_cell_size = 0.4
	environment.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	environment.sdfgi_energy = 0.90
	environment.sdfgi_normal_bias = 1.6
	environment.sdfgi_probe_bias = 1.6

	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = horizon
	environment.fog_light_energy = 1.08
	environment.fog_sun_scatter = 0.52
	environment.fog_depth_begin = 135.0
	environment.fog_depth_end = 760.0
	environment.fog_depth_curve = 0.85
	environment.fog_sky_affect = 0.0

	environment.volumetric_fog_enabled = true
	environment.volumetric_fog_density = 0.0017
	environment.volumetric_fog_albedo = Color(1.0, 0.96, 0.88)
	environment.volumetric_fog_anisotropy = 0.82
	environment.volumetric_fog_length = 300.0
	environment.volumetric_fog_detail_spread = 2.0
	environment.volumetric_fog_ambient_inject = 0.14
	environment.volumetric_fog_sky_affect = 0.12

	environment.adjustment_contrast = 1.06
	environment.adjustment_saturation = 0.98
	_apply_season_color_lut()

	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	var probe := ReflectionProbe.new()
	probe.name = "CastleReflectionProbe"
	probe.size = Vector3(170.0, 90.0, 170.0)
	probe.position = Vector3(0.0, 32.0, 0.0)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	probe.intensity = 0.80
	probe.max_distance = 220.0
	add_child(probe)


func _load_color_lut(res_path: String) -> ImageTexture3D:
	if _color_luts.has(res_path):
		return _color_luts[res_path]

	const LUT_SIZE := 33
	# LUT strips are imported lossless without mipmaps, so the imported
	# texture's pixels are the exact authored strip (and work on export).
	var strip := TEXTURE_LOADER.image(res_path)
	if strip == null or strip.get_size() != Vector2i(LUT_SIZE * LUT_SIZE, LUT_SIZE):
		push_warning("Missing or invalid color LUT strip: %s" % res_path)
		return null

	strip.convert(Image.FORMAT_RGB8)
	var slices: Array[Image] = []
	for blue in range(LUT_SIZE):
		slices.append(strip.get_region(Rect2i(blue * LUT_SIZE, 0, LUT_SIZE, LUT_SIZE)))
	var lut := ImageTexture3D.new()
	var result := lut.create(Image.FORMAT_RGB8, LUT_SIZE, LUT_SIZE, LUT_SIZE, false, slices)
	if result != OK:
		push_warning("Could not create color LUT %s: %s" % [res_path, error_string(result)])
		return null
	_color_luts[res_path] = lut
	return lut


func _apply_season_color_lut() -> void:
	if _environment == null:
		return
	var path := "res://assets/textures/lut_summer_golden.png"
	match _visual_season:
		"autumn":
			path = "res://assets/textures/lut_autumn_amber.png"
		"winter":
			path = "res://assets/textures/lut_winter_nordic.png"
	_environment.adjustment_enabled = true
	_environment.adjustment_color_correction = _load_color_lut(path)


func _setup_sun() -> void:
	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	# Low warm key at golden hour: just above the horizon, raking across the wall.
	_sun.rotation_degrees = Vector3(-11.0, 42.0, 0.0)
	_sun.light_color = Color(1.0, 0.74, 0.46)
	_sun.light_energy = 2.05
	_sun.light_angular_distance = 0.85
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_split_1 = 0.08
	_sun.directional_shadow_split_2 = 0.22
	_sun.directional_shadow_split_3 = 0.50
	_sun.directional_shadow_blend_splits = true
	_sun.directional_shadow_max_distance = 220.0
	_sun.directional_shadow_fade_start = 0.80
	_sun.shadow_bias = 0.06
	_sun.shadow_normal_bias = 2.0
	_sun.shadow_blur = 0.24
	# A 25 m pancake keeps tall keeps inside the shadow ortho volume without
	# widening the cascade and losing depth precision.
	_sun.directional_shadow_pancake_size = 25.0
	_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	# Godot 4.8 directional contact shadows (project setting
	# rendering/lights_and_shadows/contact_shadow/enabled). A little blur keeps
	# grass and heath contact shading soft instead of pixel-hard.
	_sun.shadow_contact_shadows_allow = true
	_sun.shadow_contact_shadows_blur = 1.5
	add_child(_sun)

	# Adopt the photo-mode lighting rig at the default golden-hour time so the
	# startup look, the time-of-day slider and the born-in-code shaders agree.
	# Phase 22B: 16.2 h drops the key into the golden-hour band with the
	# azimuth further west, a genuine raking sun whose long sculpted shadows
	# make the new PBR normal maps read on Bohus and Baltic stone.
	_apply_sun_time(16.2)


## Position the sun, retint the sky/fog and realign the masonry bounce fill for
## an hour between 06:00 and 20:30 (M3.1 photo mode).
func _apply_sun_time(hour: float) -> void:
	if _sun == null:
		return
	_sun_hour = clampf(hour, 6.0, 20.5)
	var t := clampf((hour - 6.0) / 14.5, 0.0, 1.0)
	# A low, fast-setting arc: high and steady around noon, dropping to a warm
	# horizon at dawn and dusk. The 1.8 exponent lifts the whole afternoon:
	# the 16.2 h startup sits low in the golden band with the azimuth further
	# west, so the terrain gets clean raking relief while the warmth holds.
	var arc := sin(PI * t)
	var elevation := 5.0 + 40.0 * pow(maxf(arc, 0.0), 1.8)
	# Phase 8B: Autumn rides a genuinely low golden sun. Phase 22B keeps the
	# drop at 4 degrees (clamped to 12) so the copper season still lengthens
	# every shadow into a rich golden rake while the key stays above the horizon.
	if _visual_season == "autumn":
		elevation = maxf(elevation - 4.0, 12.0)
	# Phase 46A: the Headland's flat midday lighting washed out the cliff relief,
	# so the key now rides a genuine low golden-hour rake.
	# Phase 47: Bohus now rides a true golden-hour low sun per season: Summer
	# 15..17 deg, Autumn 14..16 deg, Winter 10.5..12 deg. At these angles every
	# wall, tree and far field throws long raking shadows across the island.
	if _active_site_id == "coastal_headland":
		elevation = clampf(elevation * 0.6, 15.0, 18.0)
	elif _active_site_id == "bohus_bagaholmen":
		match _visual_season:
			"autumn":
				elevation = 16.0
			"winter":
				elevation = 12.0
			"spring":
				elevation = 19.0
			_:
				elevation = 20.0
	elif _active_site_id == "trakai_island":
		match _visual_season:
			"autumn":
				elevation = 16.5
			"winter":
				elevation = 13.0
			"spring":
				elevation = 20.5
			_:
				elevation = 22.0
	if _visual_season == "winter":
		if _active_site_id == "bohus_bagaholmen":
			elevation = clampf(elevation, 10.5, 12.0)
		else:
			elevation = clampf(elevation, 13.0, 15.0)
	var azimuth := lerpf(10.0, 120.0, t)
	if _active_site_id == "bohus_bagaholmen":
		# West-southwest raking late-afternoon sun: lights the west gatehouse,
		# round towers, and front-left overview bastion with strong sunlit-vs-
		# shadow relief across all 4 angles.
		azimuth = -72.0
	elif _active_site_id == "trakai_island":
		# West-southwest afternoon cross-light: brightly lights the South and
		# West faces (giving crisp sunlit-vs-shadow pop even in the SE aerial
		# overview) while keeping strong 3D tower modeling on the SW lake views.
		azimuth = -64.0
	_sun.rotation_degrees = Vector3(-elevation, azimuth, 0.0)

	# 1.0 at midday, falling to 0.0 at the ends of the day.
	var midday := clampf(1.0 - absf(hour - 13.25) / 7.25, 0.0, 1.0)
	# Warm golden key through the 15-17 h late afternoon, cooling to a hot
	# white noon and deepening to amber at dawn and dusk. Phase 24B balances
	# the 16.2 h key at a crisp golden-hour Color(1.0, 0.86, 0.66): stone,
	# brick and towers still glow warm golden, but the green meadows no longer
	# pick up a muddy yellow-olive cast from an over-saturated amber sun.
	# Phase 35B: the golden-hour ramp key is a touch warmer (1.0, 0.82, 0.58) so
	# sunlit stone glows like real late afternoon while shaded faces keep the
	# cool blue sky fill.
	var sun_color := Color(1.0, 0.62, 0.38)
	sun_color = sun_color.lerp(Color(1.0, 0.82, 0.58), smoothstep(0.0, 0.45, midday))
	# Only the true midday peak whitens the key; the golden afternoon holds.
	sun_color = sun_color.lerp(Color(1.0, 0.95, 0.86), smoothstep(0.72, 0.96, midday))
	# Phase 47: crisp golden-hour key energy. The lit stone faces must glow
	# warmly against the cool blue shadows instead of a hot neutral wash.
	# Winter gets its own strong-but-pale low sun, which the 0.90 winter scale
	# below lands at roughly 1.45..1.55.
	if _visual_season == "winter":
		_sun.light_energy = lerpf(1.62, 1.72, midday)
	elif _active_site_id == "trakai_island":
		_sun.light_energy = 3.95
	elif (
		_active_site_id == "bohus_bagaholmen"
		or _active_site_id == "coastal_headland"
	):
		_sun.light_energy = 3.85 if _active_site_id == "bohus_bagaholmen" else lerpf(1.85, 2.05, midday)
	else:
		_sun.light_energy = lerpf(2.45, 2.75, midday)

	# ProceduralSkyMaterial only: PhysicalSkyMaterial's turbidity / rayleigh /
	# mie fields do not exist here, so the sky is retinted through the colours
	# it actually exposes (top, horizon, ground).
	var high_noon := smoothstep(0.35, 0.95, midday)
	var evening := clampf((hour - 13.25) / 5.0, 0.0, 1.0)
	var warm_horizon := Color(0.90, 0.74, 0.62).lerp(Color(0.84, 0.64, 0.56), evening)
	var horizon := warm_horizon.lerp(
		Color(0.68, 0.76, 0.84), smoothstep(0.0, 0.60, midday)
	)
	var top_color := Color(0.20, 0.34, 0.62).lerp(
		Color(0.22, 0.40, 0.70), high_noon
	)
	# Seasonal grading rides on top of the hour palette so the time-of-day
	# slider stays authoritative: autumn warms the key and horizon to copper,
	# winter cools everything to crisp slate-blue, spring brightens the sky.
	var graded := _season_grade_colors(sun_color, horizon, top_color)
	sun_color = graded[0]
	horizon = graded[1]
	top_color = graded[2]
	match _visual_season:
		"summer":
			sun_color = Color(1.0, 0.84, 0.62)
		"autumn":
			sun_color = Color(1.0, 0.80, 0.56)
		"winter":
			sun_color = Color(1.0, 0.78, 0.54)
		"spring":
			if _active_site_id in ["bohus_bagaholmen", "coastal_headland"]:
				sun_color = Color(1.0, 0.80, 0.54)
	# Phase 21A: on the Headland the 3.6 km sea ends right at the sky, so pull
	# the sky horizon itself toward the same cool maritime blue the fog uses.
	# Phase 23B: a crisper, slightly deeper maritime blue-grey (and a stronger
	# 0.55 blend) gives a clean, natural coastal horizon line where the deep
	# blue sea meets the sky, with no washed-out white bar.
	if _active_site_id == "coastal_headland":
		horizon = horizon.lerp(Color(0.52, 0.64, 0.78), 0.55)
	_sun.light_color = sun_color
	_sun.light_energy *= _season_energy_scale()
	var sky_preset: Array = HDR_SKIES.get(_visual_season, HDR_SKIES["summer"])
	var panorama: Texture2D
	if _panorama_sky_material != null:
		panorama = _load_hdr_sky_texture(sky_preset[0])
	var hdr_sky := _panorama_sky_material != null and panorama != null
	if hdr_sky:
		if _panorama_sky_material.panorama != panorama:
			_panorama_sky_material.panorama = panorama
		_environment.sky.sky_material = _panorama_sky_material
		# The baked disc points along +Z at zero yaw, just like the light.
		# Keep the panorama level so the horizon meets the terrain at every hour.
		_environment.sky_rotation = Vector3(0.0, deg_to_rad(azimuth), 0.0)
		var linear_horizon: Color = sky_preset[1]
		horizon = linear_horizon.linear_to_srgb()
	elif _environment != null:
		_environment.sky_rotation = Vector3.ZERO
		_environment.sky.sky_material = (
			_sky_shader_material if _sky_shader_material != null else _sky_material
		)
	if not hdr_sky and _sky_shader_material != null:
		# Painterly cumulus sky: drive its zenith, horizon and sun tints in
		# lockstep with the fog, so horizon == fog == water sky at every hour.
		_sky_shader_material.set_shader_parameter("sky_top_color", top_color)
		_sky_shader_material.set_shader_parameter("sky_horizon_color", horizon)
		_sky_shader_material.set_shader_parameter("sun_color", sun_color)
		# Phase 24B: a per-season seed offset gives every season its own
		# distinct cloud formation instead of the identical summer banks.
		var cloud_seed_offset := 0.0
		match _visual_season:
			"autumn":
				cloud_seed_offset = 4.7
			"winter":
				cloud_seed_offset = 11.3
			"spring":
				cloud_seed_offset = 7.2
		_sky_shader_material.set_shader_parameter("cloud_seed_offset", cloud_seed_offset)
	elif not hdr_sky and _sky_material != null:
		# Dawn/dusk violet-blue zenith warming into the crisp Nordic noon blue.
		_sky_material.sky_top_color = top_color
		_sky_material.sky_horizon_color = horizon
		_sky_material.sky_curve = 0.19
		# Keep the ground hemisphere locked to the horizon at every hour: any
		# darker band at the equator reads as a hard grey seam across the sky,
		# so both the horizon and bottom ground colours are the horizon colour.
		_sky_material.ground_horizon_color = horizon
		_sky_material.ground_bottom_color = horizon
	if _environment != null:
		# Fog mirrors the sky horizon exactly at every hour so the distant
		# hills dissolve seamlessly into the sky with no hard white band. The
		# 320..920 m curve pushes the haze back so the far woodland and
		# layered ridge stay crisp while the citadel is never fogged at all.
		var fog_color := horizon
		var fog_density := 0.01
		var fog_depth_begin := 135.0
		var fog_depth_end := 760.0
		if _active_site_id == "bohus_bagaholmen":
			if _visual_season == "summer":
				fog_color = horizon.lerp(Color(0.76, 0.84, 0.92), 0.35)
			fog_depth_begin = 260.0
			fog_depth_end = 1350.0
		# Phase 27B: the Headland's 5 km sea sat behind a 320..920 m depth
		# wall, so everything past 920 m was 100 % opaque fog and the ocean
		# ended in a flat grey veil. Push the haze out to 950..4800 m and tint
		# it a muted maritime blue-slate that is slightly darker than the sky
		# horizon, so the far water darkens naturally instead of bleaching.
		if _active_site_id == "coastal_headland":
			if not hdr_sky:
				fog_color = horizon.lerp(Color(0.28, 0.40, 0.56), 0.62)
			fog_depth_begin = 950.0
			fog_depth_end = 4800.0
			# Ultra-light coastal air: even 0.00055 accumulated into a pale
			# white bar over the 5 km sea, so 0.00035 keeps the far sapphire
			# ocean blue all the way to the sky.
			fog_density = 0.00035
		if _active_site_id == "lake_island" and _visual_season == "summer":
			fog_color = horizon.lerp(Color(0.22, 0.34, 0.40), 0.56)
			fog_depth_begin = 430.0
			fog_depth_end = 1550.0
		elif _active_site_id == "trakai_island":
			# Clear Lithuanian lake air across all seasons so the 115 m aerial
			# overview stays razor-sharp while distant shores soften gently.
			fog_color = (
				horizon.lerp(Color(0.76, 0.84, 0.94), 0.55)
				if _visual_season == "winter"
				else horizon.lerp(Color(0.56, 0.68, 0.78), 0.42)
			)
			fog_depth_begin = 380.0
			fog_depth_end = 1750.0
			fog_density = 0.0014
		_environment.fog_light_color = fog_color
		_environment.fog_light_energy = 1.08 if hdr_sky else 0.98
		# Phase 35B: a little sun scatter makes the horizon haze glow warmly
		# toward the sun instead of reading as a flat grey-blue wall.
		_environment.fog_sun_scatter = 0.68
		_environment.fog_depth_begin = fog_depth_begin
		# Phase 15A: winter's snow-bleached horizon needs roughly 35% less
		# aerial haze, otherwise the snow-blanketed Nordic hills melt into the
		# pale winter sky. Depth fog owns the look (FOG_MODE_DEPTH), so the
		# winter scale pushes the far edge out by the inverse factor AND
		# lightens the density field to keep both knobs in agreement.
		var winter_fog_scale := 0.68 if _visual_season == "winter" else 1.0
		_environment.fog_depth_end = fog_depth_end / winter_fog_scale
		_environment.fog_density = fog_density * winter_fog_scale
		_environment.fog_depth_curve = 0.85
		# Phase 27B: depth fog must never paint a band on the sky, so sky
		# affect is zero on every site (the Headland's old 0.25 smeared a pale
		# veil across the upper sky above the sea).
		_environment.fog_sky_affect = 0.0
		# Sky-sourced ambient at low energy: SDFGI/SSIL supply the multi-bounce
		# depth, so the fill only needs to keep shade readable while the raking
		# golden key owns the sunlit faces. Phase 28B: the Headland's wall
		# recesses, tower bases and tree shade crushed to near-black, so its
		# fill is lifted to a cool maritime-blue at higher energy, recovering
		# crisp masonry and grass detail while the sunlit faces keep their warm
		# key. Phase 31B lifts the Headland fill to 0.68..0.78; Phase 33B takes
		# it to 0.76..0.86 so the curtain-wall recess and the foreground tree
		# shade stay clearly readable without flattening the sunlit towers.
		# Phase 38C raises the cool sky fill floor again to 0.82..0.90: the
		# deepest curtain-wall base and courtyard corners still pooled to
		# crushed black at golden hour, and a slightly higher cool ambient
		# floor recovers that detail while the raking key keeps its contrast.
		# Other sites stay on the restrained 0.26..0.34 fill.
		if _active_site_id == "coastal_headland":
			_environment.ambient_light_color = Color(0.74, 0.77, 0.80)
			_set_reference_ambient(lerpf(0.78, 0.88, midday))
		else:
			# Phase 46A: enrich the cool sky-fill so shaded walls and snow read
			# as Nordic blue against the warm key, instead of muddy grey.
			# Phase 47: Winter drops to a deep cold Nordic blue fill (0.44,
			# 0.62, 0.94) at 0.24 energy, so the warm pink-gold highlights on
			# the snow crests and towers read against genuinely cold shadows.
			match _visual_season:
				"winter":
					_environment.ambient_light_color = Color(0.44, 0.62, 0.94)
				"autumn":
					_environment.ambient_light_color = Color(0.62, 0.68, 0.80)
				_:
					_environment.ambient_light_color = Color(0.56, 0.70, 0.92)
			_set_reference_ambient(
				0.20 if _visual_season == "winter" else (
					0.15 if _active_site_id == "trakai_island" else (
						0.17 if _active_site_id == "bohus_bagaholmen" else lerpf(0.24, 0.31, midday)
					)
				)
			)
			if _active_site_id == "trakai_island" and _visual_season == "summer":
				_environment.ambient_light_color = Color(0.46, 0.65, 0.96)
		# Phase 29B: a 3-way Vulkan A/B diagnostic proved the peak 8.63 / 8.38
		# look's 2.15 SSAO with 0.42 light affect and 1.15 SDFGI energy crushed
		# the Headland's tight curtain-wall recess and foreground tree shade to
		# pure black. The Headland alone gets a softer occlusion field and a
		# stronger GI bounce so the masonry reads inside the deep recesses; the
		# other sites keep the peak-look values untouched.
		if _active_site_id == "coastal_headland":
			# Phase 30B: a further soft-occlusion trim recovers the shaded
			# curtain-wall base and foreground foliage detail that the 1.10 /
			# 0.16 / 1.40 field still pooled toward black, while the brighter
			# GI bounce keeps the deep masonry recesses readable. Phase 31B
			# softens the field again to 0.65 / 0.08 so the central
			# curtain-wall recess and shaded tree foliage stay clearly legible.
			# Phase 33B trims the occlusion to 0.60 / 0.06 and lifts SDFGI to
			# 1.70 so the recess and tree shade read clearly while the sunlit
			# towers keep their crisp contrast. Phase 38C trims the occlusion
			# a further ~15% to 0.51 so the deepest courtyard and curtain-wall
			# shadow floor is lifted slightly rather than staying crushed.
			# Other sites are untouched.
			_environment.ssao_intensity = 1.15
			_environment.ssao_light_affect = 0.22
			_environment.sdfgi_energy = 1.70
		else:
			_environment.ssao_intensity = 2.15
			_environment.ssao_light_affect = 0.42
			# Phase 46A: healthy GI bounce (1.15 -> 1.55) so grass and sunlit
			# stone softly fill the cool shaded faces.
			_environment.sdfgi_energy = (
				0.95 if _active_site_id == "trakai_island" else (
					1.08 if _active_site_id == "bohus_bagaholmen" else 1.55
				)
			)
		# Phase 47: expose for the golden key: 0.98..1.02 on Bohus so sunlit
		# stone pops warmly against grounded darks; a steady 0.92 on the
		# Headland keeps its pale Welsh sandstone inside AgX's shoulder.
		if _active_site_id == "coastal_headland":
			_environment.tonemap_exposure = 0.92
		else:
			_environment.tonemap_exposure = lerpf(0.98, 1.02, midday)
		match _visual_season:
			"summer":
				_environment.ambient_light_sky_contribution = (
					0.42 if _active_site_id == "trakai_island" else (
						0.48 if _active_site_id == "bohus_bagaholmen" else 0.72
					)
				)
			"autumn":
				_environment.ambient_light_sky_contribution = (
					0.52 if _active_site_id in ["trakai_island", "bohus_bagaholmen"] else 0.70
				)
			_:
				_environment.ambient_light_sky_contribution = 0.90 if hdr_sky else 0.85
		_environment.glow_hdr_threshold = 1.60 if hdr_sky else 1.15
		_environment.glow_bloom = 0.04 if hdr_sky else 0.08
		# Phase 24B: cool crisp Nordic atmospheric mist so Summer and Winter
		# read as clear northern air rather than sepia haze. Autumn keeps a
		# soft neutral warmth, but the golden glow now lives in the sunlight.
		# Phase 27B: the Headland's 5 km ocean needs far thinner mist, otherwise
		# the volumetric field accumulated into a bright haze across the sea.
		# Phase 47: Bohus gets a 0.0012 global volumetric floor so the foreground
		# castle stays crystal-sharp while the localized river-bend FogVolumes
		# read as real valley steam. Volumetric fog must be ON for those
		# FogVolume nodes to render at all.
		_environment.volumetric_fog_enabled = GRAPHICS_QUALITY.allows_volumetric_fog(_graphics_quality)
		if _active_site_id == "coastal_headland" or _active_site_id == "trakai_island":
			_environment.volumetric_fog_density = 0.00018
		elif _visual_season == "winter":
			_environment.volumetric_fog_density = 0.0012
		else:
			_environment.volumetric_fog_density = 0.00050
		if _visual_season == "winter":
			_environment.volumetric_fog_albedo = Color(0.84, 0.90, 0.96)
		elif _visual_season == "autumn":
			_environment.volumetric_fog_albedo = Color(0.90, 0.88, 0.84)
		else:
			_environment.volumetric_fog_albedo = Color(0.84, 0.90, 0.96)

	# A directional light shines along its local -Z, so +Z points from the scene
	# toward the sun; the shader's stylised bounce uses the same direction.
	if _sun != null:
		var sun_dir := _sun.global_transform.basis.z.normalized()
		_set_masonry_parameter("sun_bounce_dir", sun_dir)
		_set_masonry_parameter("bounce_color", sun_color)
		# Keep the river's sunlit specular glints locked to the same sun, and
		# tint its Fresnel reflection with the exact sky horizon so the distant
		# water plane melts into the sky with no grey strip.
		if _water_material != null:
			_water_material.set_shader_parameter("summer_water", _visual_season == "summer")
			_water_material.set_shader_parameter("sun_dir", sun_dir)
			_water_material.set_shader_parameter("sun_color", sun_color)
			_water_material.set_shader_parameter("sky_color", horizon)
			_water_material.set_shader_parameter("use_sky_panorama", hdr_sky)
			if hdr_sky:
				_water_material.set_shader_parameter("sky_panorama", panorama)
				_water_material.set_shader_parameter(
					"world_to_sky", Basis.from_euler(_environment.sky_rotation).inverse()
				)
			# Phase 29B: winter's bleached, low-sun sea needs its own tone in the
			# water shader, so the live season drives the shared uniform here.
			_water_material.set_shader_parameter(
				"winter_factor", 1.0 if _visual_season == "winter" else 0.0
			)
	# Phase 35B: keep the localized river-valley mist in step with the hour and
	# season (the sun color and fog above are re-derived every call).
	_ensure_valley_mist()
	# The look code above rewrites the Environment; re-assert the quality preset.
	GRAPHICS_QUALITY.apply_environment(_graphics_quality, _environment, _reference_ambient_energy)


## Record the ambient energy the reference (SDFGI-lit) look wants and apply it
## scaled for the active quality preset.
func _set_reference_ambient(energy: float) -> void:
	_reference_ambient_energy = energy
	if _environment != null:
		_environment.ambient_light_energy = energy * float(
			GRAPHICS_QUALITY.get_preset(_graphics_quality)["gi_ambient_scale"]
		)


## Switch graphics quality preset (Settings modal, tests, look-dev captures).
func _apply_graphics_quality(preset_id: String) -> void:
	if not GRAPHICS_QUALITY.is_valid(preset_id):
		push_warning("Keepwright: unknown graphics quality preset '%s'." % preset_id)
		preset_id = GRAPHICS_QUALITY.DEFAULT_PRESET
	_graphics_quality = preset_id
	GRAPHICS_QUALITY.apply_global(preset_id, _sun, get_viewport())
	if _environment != null and _sun != null:
		# Re-derive the site/season/hour look so switching back to Ultra
		# restores the exact per-site values; it ends by applying the preset.
		_apply_sun_time(_sun_hour)
	else:
		GRAPHICS_QUALITY.apply_environment(preset_id, _environment, _reference_ambient_energy)


## Phase 35B: two soft, localized FogVolumes hugging the upper Bohus river
## valley bends. They only show on `bohus_bagaholmen`, where winter turns them
## into dramatic drifting river steam and summer/autumn into delicate valley
## mist. Every other site hides them so no stray volume sits over the sea.
func _ensure_valley_mist() -> void:
	# Built lazily and once: the nodes are cheap and re-created only if freed.
	if _valley_mist_nodes.is_empty():
		var specs := [
			[Vector3(-75.0, 6.0, -90.0), Vector3(140.0, 18.0, 120.0)],
			[Vector3(110.0, 7.0, -65.0), Vector3(150.0, 20.0, 130.0)],
		]
		for spec in specs:
			var volume := FogVolume.new()
			volume.name = "ValleyMist_%d" % _valley_mist_nodes.size()
			# Ellipsoid (the default shape) is index 0 of the fog-volume shape
			# enum; the GDScript-facing constant lives on RenderingServer.
			volume.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
			volume.size = spec[1]
			volume.position = spec[0]
			var mist := FogMaterial.new()
			mist.edge_fade = 0.65
			volume.material = mist
			add_child(volume)
			_valley_mist_nodes.append(volume)
			_valley_mist_materials.append(mist)
	var visible_here := _active_site_id == "bohus_bagaholmen"
	var winter := _visual_season == "winter"
	# FogVolume nodes ONLY render when Environment.volumetric_fog_enabled is
	# true, so assert it here whenever the Bohus mist is live instead of
	# trusting the global setup to have left it on.
	if visible_here and _environment != null:
		_environment.volumetric_fog_enabled = GRAPHICS_QUALITY.allows_volumetric_fog(_graphics_quality)
	# Winter: thick, dramatic drifting river steam. Summer/autumn: a delicate
	# low mist that only softens the far bends. Phase 47 lifts the winter
	# density (0.044 -> 0.075) and tints it pale icy-blue (0.88, 0.93, 0.99)
	# so the steam unmistakably separates the dark open river from the snowy
	# far banks.
	var density := 0.075 if winter else 0.007
	var albedo := Color(0.88, 0.93, 0.99) if winter else Color(0.96, 0.93, 0.88)
	for index in range(_valley_mist_nodes.size()):
		var volume := _valley_mist_nodes[index]
		if not is_instance_valid(volume):
			continue
		volume.visible = visible_here
		var mist := _valley_mist_materials[index]
		if mist != null:
			mist.density = density
			mist.albedo = albedo


## Live visual season (Phase 7B). Tints every shared shader and the procedural
## environment in place — terrain, masonry, cutaway, foliage/grass/cliff layers
## and the sun/sky/water mood — without rebuilding a single mesh. Safe to call
## repeatedly and before the first scene rebuild (null material guards).
func _apply_visual_season(season_name: String) -> void:
	var season := season_name.to_lower()
	if not season in ["summer", "autumn", "winter", "spring"]:
		season = "summer"
	_visual_season = season
	_apply_season_color_lut()

	var grass_tint := Vector3(0.58, 0.72, 0.44)
	var snow_cover := 0.0
	var winter_frost := 0.0
	# Whole-frame autumn warmth: drives the low golden sun bleed in the terrain,
	# masonry, cutaway and scatter shaders.
	var autumn_warmth := 0.0
	match season:
		"autumn":
			# Tiny Glade golden-copper autumn meadow.
			grass_tint = Vector3(1.16, 0.92, 0.58)
			autumn_warmth = 0.88
		"winter":
			# Snow-diorama winter: cold bleached turf under thick snow.
			grass_tint = Vector3(0.82, 0.88, 0.92)
			snow_cover = 0.92
			winter_frost = 0.90
		"spring":
			grass_tint = Vector3(0.95, 1.09, 0.88)
	for material in [_terrain_material, _masonry_material, _cutaway_material]:
		if material == null:
			continue
		var shader_material := material as ShaderMaterial
		if shader_material == null:
			continue
		shader_material.set_shader_parameter("season_grass_tint", grass_tint)
		shader_material.set_shader_parameter("snow_cover", snow_cover)
		shader_material.set_shader_parameter("winter_frost", winter_frost)
		shader_material.set_shader_parameter("autumn_warmth", autumn_warmth)

	# Scatter layers (canopies, grass, ivy, cliffs, horizon) own their tint.
	if _environment_props != null and _environment_props.has_method("set_season"):
		_environment_props.call("set_season", season)
	# Castle life owns the copper/slate roof materials, so it must hear about
	# Winter directly or the drums would keep bare metal under a snow diorama.
	if _castle_life != null and _castle_life.has_method("set_season"):
		_castle_life.call("set_season", season)

	# Keep the photo-bar button label in sync when the Commission season drives
	# the change and when the host adopts a season at startup.
	if _photo_mode != null and _photo_mode.has_method("set_season"):
		_photo_mode.call("set_season", season)
	if _hud != null and _hud.has_method("set_season"):
		_hud.call("set_season", season)

	# Regrade the sun/sky/water mood around the current hour.
	_apply_sun_time(_sun_hour)


## Season grading for the hour's base sun/horizon/zenith palette. Returns
## [sun_color, horizon, top_color]; the hour formula stays the source of truth
## so the time-of-day slider and the season always compose cleanly.
func _season_grade_colors(
	sun_color: Color, horizon: Color, top_color: Color
) -> Array:
	match _visual_season:
		"autumn":
			# Phase 14A: a crisp, clear golden October sky. The old 0.55 muddy
			# brown horizon wash and 0.52 copper key drowned the autumn palette
			# in haze, so the horizon blend drops to 0.28 and the key keeps a
			# clean warm gold while the zenith holds a crisp cool blue.
			sun_color = sun_color.lerp(Color(1.0, 0.72, 0.42), 0.42)
			horizon = horizon.lerp(Color(0.84, 0.74, 0.62), 0.28)
			top_color = top_color.lerp(Color(0.24, 0.40, 0.66), 0.22)
		"winter":
			# Phase 47: a crisp, very low winter sun carries a warm pale
			# rose-gold key (1.0, 0.78, 0.54) that rakes the snow and stone,
			# while the cool sky-blue fill keeps every shadow cold and clear.
			sun_color = Color(1.0, 0.78, 0.54)
			horizon = horizon.lerp(Color(0.80, 0.86, 0.93), 0.55)
			top_color = top_color.lerp(Color(0.30, 0.42, 0.62), 0.40)
		"spring":
			sun_color = sun_color.lerp(Color(1.0, 0.96, 0.82), 0.20)
			horizon = horizon.lerp(Color(0.76, 0.84, 0.86), 0.25)
	return [sun_color, horizon, top_color]


## Slight key-light intensity trim per season: winter sun is softer and colder,
## spring is a touch brighter and fresher, autumn/summer keep the hero exposure.
func _season_energy_scale() -> float:
	match _visual_season:
		"summer", "autumn":
			return 1.12
		"winter":
			return 0.90
		"spring":
			return 1.02
	return 1.0


## Hold the per-site Forward+ shadow rig. The orbit camera used to retune the
## cascade span, splits, normal offset and blur while zooming; the span now
## comes from the _site_* rig that _apply_site_look() stored, and the steep
## splits, 0.35 blur, 1.35 normal offset and 0.80 fade start are restored after
## every camera update. Phase 14A's 0.05 depth bias + 1.35 normal offset balance
## the 8192 shadow map, and the 25 m pancake keeps tall keeps covered.
func _enforce_shadow_rig() -> void:
	if _sun == null:
		return
	if not is_equal_approx(_sun.directional_shadow_max_distance, _site_shadow_max_distance):
		_sun.directional_shadow_max_distance = _site_shadow_max_distance
	if not is_equal_approx(_sun.directional_shadow_split_1, _site_shadow_split_1):
		_sun.directional_shadow_split_1 = _site_shadow_split_1
	if not is_equal_approx(_sun.directional_shadow_split_2, _site_shadow_split_2):
		_sun.directional_shadow_split_2 = _site_shadow_split_2
	if not is_equal_approx(_sun.directional_shadow_split_3, _site_shadow_split_3):
		_sun.directional_shadow_split_3 = _site_shadow_split_3
	if not is_equal_approx(_sun.directional_shadow_fade_start, 0.80):
		_sun.directional_shadow_fade_start = 0.80
	if not is_equal_approx(_sun.shadow_bias, 0.06):
		_sun.shadow_bias = 0.06
	if not is_equal_approx(_sun.shadow_normal_bias, _site_shadow_normal_bias):
		_sun.shadow_normal_bias = _site_shadow_normal_bias
	if not is_equal_approx(_sun.shadow_blur, _site_shadow_blur):
		_sun.shadow_blur = _site_shadow_blur
	if not is_equal_approx(_sun.directional_shadow_pancake_size, 25.0):
		_sun.directional_shadow_pancake_size = 25.0


func _setup_camera() -> void:
	_camera = ORBIT_CAMERA_SCRIPT.new()
	_camera.name = "OrbitCamera"
	# Phase 26B: a 10 km ocean plane needs a 6000 m far clip so the sea reaches
	# the horizon instead of being sliced into a hard line near the camera.
	_camera.far = 6000.0
	add_child(_camera)
	_camera.current = true
	_camera.connect("auto_orbit_cancelled", Callable(self, "_on_camera_auto_orbit_cancelled"))
	# Hero framing for real Bohus: from the south-east looking down 26 degrees
	# across the whole 1771 star-bastion ring, Fars Hatt and the cruciform West
	# Royal Wing, with the forested Göta älv / Nordre älv fork beyond.
	_camera.call("focus_on", Vector3(0.0, 18.0, 0.0), 92.0)
	_camera.call("set_orbit_view", 34.0, 26.0, 92.0)

	# Diorama DOF rig, off by default. CameraAttributesPractical (not the
	# physical variant) gives the explicit near/far blur distance + transition
	# fields the tilt-shift miniature look needs.
	_camera_attributes = CameraAttributesPractical.new()
	_camera_attributes.dof_blur_far_enabled = false
	_camera_attributes.dof_blur_near_enabled = false
	_camera.attributes = _camera_attributes


func _setup_hud() -> void:
	_hud = DEBUG_HUD_SCRIPT.new()
	_hud.name = "DebugHud"
	add_child(_hud)
	_hud.connect("build_front_changed", Callable(self, "_on_hud_build_front_changed"))
	_hud.connect("playing_changed", Callable(self, "_on_hud_playing_changed"))
	_hud.connect("speed_requested", Callable(self, "_on_hud_speed_requested"))
	_hud.connect("timelapse_requested", Callable(self, "_on_hud_timelapse_requested"))
	_hud.connect("mute_toggled", Callable(self, "_on_hud_mute_toggled"))
	_hud.connect("mode_requested", Callable(self, "_on_hud_mode_requested"))
	_hud.connect("style_requested", Callable(self, "_on_hud_style_requested"))
	_hud.connect("site_requested", Callable(self, "_on_hud_site_requested"))
	_hud.connect("tool_requested", Callable(self, "_on_hud_tool_requested"))
	_hud.connect("fix_requested", Callable(self, "_on_hud_fix_requested"))
	_hud.connect("undo_requested", Callable(self, "_on_undo_requested"))
	_hud.connect("save_requested", Callable(self, "_on_save_requested"))
	_hud.connect("load_requested", Callable(self, "_on_load_requested"))
	_hud.connect("cutaway_mode_requested", Callable(self, "_on_hud_cutaway_mode_requested"))
	_hud.connect(
		"cutaway_position_changed", Callable(self, "_on_hud_cutaway_position_changed")
	)
	_hud.connect("terrain_tool_requested", Callable(self, "_on_hud_terrain_tool_requested"))
	_hud.connect("photo_requested", Callable(self, "_on_hud_photo_requested"))
	_hud.connect("season_requested", Callable(self, "_apply_visual_season"))
	_hud.connect("codex_requested", Callable(self, "_on_hud_codex_requested"))
	_hud.connect("commissions_requested", Callable(self, "_on_hud_commissions_requested"))
	_hud.connect("settings_requested", Callable(self, "_on_hud_settings_requested"))
	_hud.connect("coplay_requested", Callable(self, "_on_hud_coplay_requested"))


func _setup_feel() -> void:
	_audio = BUILD_AUDIO_SCRIPT.new()
	_audio.name = "BuildAudio"
	add_child(_audio)

	_fx = CONSTRUCTION_FX_SCRIPT.new()
	_fx.name = "ConstructionFx"
	add_child(_fx)

	_design_tool = DESIGN_TOOL_SCRIPT.new()
	_design_tool.name = "DesignTool"
	add_child(_design_tool)
	_design_tool.connect("wall_committed", Callable(self, "_on_wall_committed"))
	_design_tool.connect("tower_committed", Callable(self, "_on_tower_committed"))
	_design_tool.connect(
		"tower_shaped_committed", Callable(self, "_on_tower_shaped_committed")
	)
	_design_tool.connect("gatehouse_committed", Callable(self, "_on_gatehouse_committed"))
	_design_tool.connect("ditch_committed", Callable(self, "_on_ditch_committed"))
	_design_tool.connect("keep_committed", Callable(self, "_on_keep_committed"))
	_design_tool.connect("range_committed", Callable(self, "_on_range_committed"))
	_design_tool.connect("snap_feedback", Callable(self, "_on_snap_feedback"))
	_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.NONE)
	# Startup is the View tool: no preview ghost should ever hover at spawn.
	_design_tool.visible = false


func _setup_bridge() -> void:
	if not ClassDB.class_exists("KeepBridge"):
		var message := (
			"KeepBridge GDExtension is not registered.\n"
			+ "Build it with: cargo build --manifest-path core/Cargo.toml -p keep-gd\n"
			+ "and check that game/keep_gd.gdextension resolves."
		)
		_hud.call("show_error", message)
		push_warning("Keepwright: KeepBridge class not found; scene is environment-only.")
		return

	var instance: Object = ClassDB.instantiate("KeepBridge")
	if instance == null:
		_hud.call("show_error", "ClassDB.instantiate(\"KeepBridge\") returned null.")
		return
	if not instance.has_method("build_m0a_showcase"):
		_hud.call("show_error", "KeepBridge is registered but has no build_m0a_showcase() method.")
		if instance is Node:
			(instance as Node).free()
		return

	_bridge = instance
	if instance is Node:
		add_child(instance as Node)
	if _design_tool != null:
		_design_tool.call("set_bridge", _bridge)


## Procedural furniture for the dollhouse cutaway (M3.1).
func _setup_interior_props() -> void:
	_interior_props = INTERIOR_PROPS_SCRIPT.new()
	_interior_props.name = "InteriorProps"
	add_child(_interior_props)


## Track 1B world detail: procedural pines/birches/boulders/heather plus the
## intact tower caps, pennants and chimney smoke for Nordic granite castles.
func _setup_world_detail() -> void:
	_environment_props = ENVIRONMENT_PROPS_SCRIPT.new()
	_environment_props.name = "EnvironmentProps"
	add_child(_environment_props)

	_castle_life = CASTLE_LIFE_SCRIPT.new()
	_castle_life.name = "CastleLife"
	add_child(_castle_life)


## Photo-mode overlay (M3.1): time of day, FOV and clean PNG capture.
func _setup_photo_mode() -> void:
	_photo_mode = PHOTO_MODE_SCRIPT.new()
	_photo_mode.name = "PhotoMode"
	add_child(_photo_mode)
	_photo_mode.connect("sun_time_changed", Callable(self, "_on_photo_sun_time_changed"))
	_photo_mode.connect("fov_changed", Callable(self, "_on_photo_fov_changed"))
	_photo_mode.connect("capture_requested", Callable(self, "_on_photo_capture_requested"))
	_photo_mode.connect("exit_requested", Callable(self, "_on_photo_exit_requested"))
	_photo_mode.connect("dof_toggled", Callable(self, "_on_photo_dof_toggled"))
	_photo_mode.connect("season_changed", Callable(self, "_apply_visual_season"))
	if _camera != null:
		_default_fov = _camera.fov


## In-game historical codex (M3.1), fed by the bridge's codex entries.
func _setup_codex() -> void:
	_codex_panel = CODEX_PANEL_SCRIPT.new()
	_codex_panel.name = "CodexPanel"
	add_child(_codex_panel)
	_codex_panel.connect("close_requested", Callable(self, "_close_codex"))
	_refresh_codex_entries()


func _refresh_codex_entries() -> void:
	if _codex_panel == null or _bridge == null:
		return
	if not _bridge.has_method("list_codex_entries"):
		return
	var entries: Variant = _bridge.call("list_codex_entries")
	if entries is Array:
		_codex_panel.call("set_entries", entries)


## M3.2 commission picker + active-commission HUD.
func _setup_commission_panel() -> void:
	_commission_panel = COMMISSION_PANEL_SCRIPT.new()
	_commission_panel.name = "CommissionPanel"
	add_child(_commission_panel)
	_commission_panel.connect(
		"commission_selected", Callable(self, "_on_commission_selected")
	)
	_commission_panel.connect(
		"advance_season_requested", Callable(self, "_on_advance_season_requested")
	)
	_commission_panel.connect(
		"exit_commission_requested", Callable(self, "_on_exit_commission_requested")
	)
	_refresh_commission_entries()


## M4b: accessibility, settings and the in-game credits modal.
func _setup_settings_panel() -> void:
	_settings_panel = SETTINGS_PANEL_SCRIPT.new()
	_settings_panel.name = "SettingsPanel"
	add_child(_settings_panel)
	_settings_panel.connect("ui_scale_changed", Callable(self, "_apply_ui_scale"))
	_settings_panel.connect(
		"ghost_palette_changed", Callable(self, "_apply_ghost_palette")
	)
	_settings_panel.connect(
		"reduced_motion_changed", Callable(self, "_apply_reduced_motion")
	)
	_settings_panel.connect("mute_changed", Callable(self, "_apply_mute_setting"))
	_settings_panel.connect(
		"graphics_quality_changed", Callable(self, "_apply_graphics_quality")
	)
	var loaded := bool(_settings_panel.call("load_settings"))
	if not loaded:
		_apply_graphics_quality(String(_settings_panel.call("get_graphics_quality")))
		_apply_ui_scale(float(_settings_panel.call("get_ui_scale")))
		_apply_ghost_palette(bool(_settings_panel.call("is_high_contrast")))
		_apply_reduced_motion(bool(_settings_panel.call("is_reduced_motion")))
		_apply_mute_setting(bool(_settings_panel.call("is_muted")))


func _on_hud_settings_requested() -> void:
	_toggle_settings()


func _toggle_settings() -> void:
	if _settings_panel == null:
		return
	if not _settings_panel.visible:
		if _photo_mode != null and _photo_mode.visible:
			_set_photo_mode(false)
		if _codex_panel != null and _codex_panel.visible:
			_close_codex()
		if _coplay_panel != null and _coplay_panel.visible:
			_close_coplay()
	_settings_panel.visible = not _settings_panel.visible


func _close_settings() -> void:
	if _settings_panel != null:
		_settings_panel.visible = false


# ---------------------------------------------------------------------------
# M5 Release 2: co-play LAN transport, modal and presence markers
# ---------------------------------------------------------------------------

## Build the idle co-play transport and modal. Both stay completely inert until
## the player presses Host LAN or Join LAN; single-player never opens a socket.
func _setup_coplay() -> void:
	_coplay_net = COPLAY_NET_SCRIPT.new()
	_coplay_net.name = "CoplayNet"
	add_child(_coplay_net)
	_coplay_net.connect(
		"session_state_changed", Callable(self, "_on_coplay_session_state_changed")
	)
	_coplay_net.connect("snapshot_received", Callable(self, "_on_coplay_snapshot_received"))
	_coplay_net.connect(
		"remote_batch_received", Callable(self, "_on_coplay_remote_batch_received")
	)
	_coplay_net.connect(
		"remote_undo_received", Callable(self, "_on_coplay_remote_undo_received")
	)
	_coplay_net.connect("clock_sync_received", Callable(self, "_on_coplay_clock_received"))
	_coplay_net.connect("hash_check_received", Callable(self, "_on_coplay_hash_check_received"))
	_coplay_net.connect("presence_received", Callable(self, "_on_coplay_presence_received"))
	_coplay_net.connect("peer_joined", Callable(self, "_on_coplay_peer_joined"))
	_coplay_net.connect("peer_left", Callable(self, "_on_coplay_peer_left"))
	_coplay_net.connect(
		"guest_join_requested", Callable(self, "_on_coplay_guest_join_requested")
	)
	_coplay_net.connect(
		"peer_left_player", Callable(self, "_on_coplay_peer_left_player")
	)
	_coplay_net.connect("status_message", Callable(self, "_on_coplay_status_message"))

	_coplay_panel = COPLAY_PANEL_SCRIPT.new()
	_coplay_panel.name = "CoplayPanel"
	add_child(_coplay_panel)
	_coplay_panel.connect("host_requested", Callable(self, "_on_coplay_host_requested"))
	_coplay_panel.connect("join_requested", Callable(self, "_on_coplay_join_requested"))
	_coplay_panel.connect(
		"disconnect_requested", Callable(self, "_on_coplay_disconnect_requested")
	)
	_coplay_panel.connect("close_requested", Callable(self, "_close_coplay"))
	_refresh_coplay_ui()


func _on_hud_coplay_requested() -> void:
	_toggle_coplay()


func _toggle_coplay() -> void:
	if _coplay_panel == null:
		return
	if not _coplay_panel.visible:
		if _photo_mode != null and _photo_mode.visible:
			_set_photo_mode(false)
		if _codex_panel != null and _codex_panel.visible:
			_close_codex()
		if _settings_panel != null and _settings_panel.visible:
			_close_settings()
		if _commission_panel != null and _commission_panel.visible:
			_commission_panel.visible = false
	_coplay_panel.call("toggle")


func _close_coplay() -> void:
	if _coplay_panel != null:
		_coplay_panel.visible = false


func _on_coplay_host_requested(port: int, player_name: String, max_players: int) -> void:
	if _coplay_net == null:
		return
	var result: Variant = _coplay_net.call("host_session", port, player_name, max_players)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_report_coplay_error("Could not host LAN session", result)
		return
	if _bridge != null and _bridge.has_method("coplay_set_max_players"):
		_bridge.call("coplay_set_max_players", max_players)
		_bridge.call(
			"coplay_register_player", "host", player_name, "#e8b04b", "host"
		)
	_coplay_marker_timer = 0.0
	_refresh_coplay_ui()
	_hud.call("set_tool_status", "Co-play: hosting LAN session as %s" % player_name)


func _on_coplay_join_requested(address: String, port: int, player_name: String) -> void:
	if _coplay_net == null:
		return
	var result: Variant = _coplay_net.call("join_session", address, port, player_name)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_report_coplay_error("Could not join LAN session", result)
		return
	_refresh_coplay_ui()
	_hud.call("set_tool_status", "Co-play: joining %s:%d as %s" % [address, port, player_name])


func _on_coplay_disconnect_requested() -> void:
	if _coplay_net != null:
		var local_id := str(_coplay_net.call("get_local_player_id"))
		_coplay_net.call("disconnect_session")
		if _bridge != null and _bridge.has_method("coplay_remove_player"):
			_bridge.call("coplay_remove_player", local_id)
	_coplay_has_snapshot = false
	_refresh_coplay_ui()
	_hud.call("set_tool_status", "Co-play: disconnected")


func _on_coplay_session_state_changed(_state: Dictionary) -> void:
	_refresh_coplay_ui()


## Host side: a peer finished the ENet handshake. Wait for its join request
## before sending any authoritative state; the host assigns the player id there.
func _on_coplay_peer_joined(peer_id: int) -> void:
	if _bridge == null or _coplay_net == null:
		return
	if not _coplay_net.call("is_hosting"):
		return
	_hud.call("set_tool_status", "Co-play: peer %d connected, awaiting join" % peer_id)


func _on_coplay_peer_left(peer_id: int) -> void:
	_hud.call("set_tool_status", "Co-play: peer %d disconnected" % peer_id)


## Host side: a guest asked to join. Register it with the host-assigned id and
## send the fresh authoritative snapshot (H1).
func _on_coplay_guest_join_requested(
	peer_id: int, player_id: String, player_name: String
) -> void:
	if _bridge == null or _coplay_net == null:
		return
	if not _coplay_net.call("is_hosting"):
		return
	if not _bridge.has_method("coplay_register_player"):
		return
	var registered: Variant = _bridge.call(
		"coplay_register_player", player_id, player_name, "#4b9be8", "builder"
	)
	if not (registered is Dictionary) or not bool((registered as Dictionary).get("ok", false)):
		_report_coplay_error("Co-play join rejected", registered)
		_coplay_net.call("reject_peer", peer_id)
		return
	if not _bridge.has_method("coplay_snapshot_json"):
		return
	var snapshot_json := str(_bridge.call("coplay_snapshot_json"))
	if snapshot_json.is_empty():
		_hud.call("show_error", "Co-play: could not serialise the host snapshot.")
		return
	_coplay_net.call("send_snapshot", peer_id, snapshot_json)
	# Bring earlier guests up to date with the new player list.
	_coplay_net.call("broadcast_snapshot_to_all", snapshot_json)
	_refresh_coplay_markers()
	_refresh_coplay_ui()
	_hud.call(
		"set_tool_status",
		"Co-play: %s joined as %s" % [player_name, player_id]
	)


## Host side: a registered peer left, so drop its player and claims and tell
## the remaining guests (M4).
func _on_coplay_peer_left_player(_peer_id: int, player_id: String) -> void:
	if _bridge == null or player_id.is_empty():
		return
	if _bridge.has_method("coplay_remove_player"):
		_bridge.call("coplay_remove_player", player_id)
	_refresh_coplay_markers()
	_refresh_coplay_ui()
	if _coplay_net != null and _coplay_net.call("is_hosting"):
		if _bridge.has_method("coplay_snapshot_json"):
			var snapshot_json := str(_bridge.call("coplay_snapshot_json"))
			if not snapshot_json.is_empty():
				_coplay_net.call("broadcast_snapshot_to_all", snapshot_json)
	_broadcast_coplay_clock_and_hash()
	_hud.call("set_tool_status", "Co-play: player %s left" % player_id)


func _on_coplay_snapshot_received(snapshot_json: String) -> void:
	# Only a guest applies host snapshots; the host's castle is authoritative
	# and must never be overwritten by a packet (H2).
	if _coplay_net == null or not _coplay_net.call("is_guest"):
		return
	if _bridge == null or not _bridge.has_method("coplay_apply_snapshot_json"):
		return
	var result: Variant = _bridge.call("coplay_apply_snapshot_json", snapshot_json)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_report_coplay_error("Co-play snapshot rejected", result)
		return
	var first_snapshot := not _coplay_has_snapshot
	_coplay_has_snapshot = true
	_apply_scene(result as Dictionary, first_snapshot, first_snapshot, false)
	var local_name := "Guest"
	var local_id := "guest"
	if _coplay_net != null:
		var status: Dictionary = _coplay_net.call("get_status")
		local_name = str(status.get("player_name", local_name))
		local_id = str(status.get("player_id", local_id))
	_bridge.call(
		"coplay_register_player", local_id, local_name, "#4b9be8", "builder"
	)
	_hud.call("set_mode_label", "Co-Play — Guest")
	_hud.call("clear_error")
	_hud.call("set_tool_status", "Co-play: joined the host session")
	_refresh_coplay_ui()


func _on_coplay_remote_batch_received(author_id: String, ops_json: String) -> void:
	if _bridge == null or not _bridge.has_method("coplay_apply_remote_batch_json"):
		return
	var result: Variant = _bridge.call(
		"coplay_apply_remote_batch_json", author_id, ops_json
	)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_report_coplay_error("Co-play batch rejected", result)
		return
	_apply_scene(result as Dictionary, false, false)
	_hud.call("clear_error")
	_refresh_coplay_ui()


func _on_coplay_remote_undo_received(author_id: String) -> void:
	if _bridge == null or not _bridge.has_method("coplay_apply_remote_undo"):
		return
	var result: Variant = _bridge.call("coplay_apply_remote_undo", author_id)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_report_coplay_error("Co-play undo rejected", result)
		return
	_apply_scene(result as Dictionary, false, false)
	_hud.call("clear_error")
	_refresh_coplay_ui()


## The host owns the simulation clock; guests follow it without streaming any
## build events or meshes.
func _on_coplay_clock_received(build_front: float, playing: bool, speed: float) -> void:
	if _coplay_net == null or not _coplay_net.call("is_guest"):
		return
	_speed_multiplier = speed
	_playing = playing
	_hud.call("set_speed", speed)
	_hud.call("set_playing", playing)
	_hud.call("set_build_front", build_front)
	_apply_build_front(build_front)


func _on_coplay_presence_received(
	player_id: String, cam_pos: Vector3, cam_target: Vector3, status: String
) -> void:
	if _bridge != null and _bridge.has_method("coplay_update_presence"):
		_bridge.call("coplay_update_presence", player_id, cam_pos, cam_target, status)
		_refresh_coplay_markers()


func _on_coplay_hash_check_received(doc_hash: String, layout_hash: String) -> void:
	if _bridge == null or not _bridge.has_method("coplay_verify_hashes"):
		return
	var result: Variant = _bridge.call("coplay_verify_hashes", doc_hash, layout_hash)
	if not (result is Dictionary):
		return
	var kind := str((result as Dictionary).get("kind", ""))
	match kind:
		"match":
			_hud.call("set_tool_status", "Co-play: document and layout hashes match")
		"document_mismatch":
			_hud.call(
				"show_error",
				"Co-play divergence: document hashes differ — a command was missed or corrupted. The host will resend state."
			)
		"generator_divergence":
			_hud.call(
				"show_error",
				"Co-play generator divergence: documents match but layout hashes differ. This is a generator bug; resending state cannot fix it."
			)
		_:
			_hud.call("show_error", "Co-play hash check returned '%s'." % kind)


func _on_coplay_status_message(text: String) -> void:
	if _coplay_panel != null:
		_refresh_coplay_ui()
	if _hud != null and not text.is_empty():
		_hud.call("set_tool_status", "Co-play: %s" % text)


func _report_coplay_error(context: String, result: Variant) -> void:
	var detail := _dictionary_error(result)
	_hud.call("show_error", "%s: %s" % [context, detail])
	_hud.call("set_tool_status", "Co-play error: %s" % detail)


## Send the local camera beacon at ~10 Hz and refresh remote markers.
func _update_coplay_presence(delta: float) -> void:
	if _coplay_net == null or _bridge == null:
		return
	if not _coplay_net.call("is_connected_session"):
		return
	if _camera != null:
		var view_dir := -_camera.global_transform.basis.z
		var status := "sculpting" if _terrain_tool != "" else "surveying"
		_coplay_net.call(
			"send_presence",
			_camera.global_position,
			_camera.global_position + view_dir * 12.0,
			status
		)
	_coplay_marker_timer -= delta
	if _coplay_marker_timer <= 0.0:
		_coplay_marker_timer = 0.25
		_refresh_coplay_markers()


func _refresh_coplay_markers() -> void:
	if _coplay_net == null or _bridge == null:
		return
	if not _bridge.has_method("coplay_state"):
		return
	var state: Variant = _bridge.call("coplay_state")
	if not (state is Dictionary):
		return
	var players: Variant = (state as Dictionary).get("players", [])
	if players is Array:
		_coplay_net.call("update_remote_markers", players)


## Merge transport status with the authoritative player list for the modal.
func _refresh_coplay_ui() -> void:
	if _coplay_panel == null or _coplay_net == null:
		return
	var status: Dictionary = _coplay_net.call("get_status")
	if _bridge != null and _bridge.has_method("coplay_state"):
		var state: Variant = _bridge.call("coplay_state")
		if state is Dictionary:
			status["players"] = (state as Dictionary).get("players", [])
	_coplay_panel.call("set_session_state", status)


## Push the authoritative castle plus clock/hash to every guest after a host
## edit. Never called from a guest, so host state cannot be echoed back.
func _broadcast_coplay_state() -> void:
	if _bridge == null or _coplay_net == null:
		return
	if not _coplay_net.call("is_hosting"):
		return
	if _bridge.has_method("coplay_snapshot_json"):
		var snapshot_json := str(_bridge.call("coplay_snapshot_json"))
		if not snapshot_json.is_empty():
			_update_coplay_hashes_from_snapshot(snapshot_json)
			_coplay_net.call("broadcast_snapshot_to_all", snapshot_json)
	_broadcast_coplay_clock_and_hash()


func _broadcast_coplay_clock_and_hash() -> void:
	if _coplay_net == null or not _coplay_net.call("is_hosting"):
		return
	_coplay_net.call("broadcast_clock", _build_front, _playing, _speed_multiplier)
	if not _coplay_layout_hash.is_empty():
		_coplay_net.call(
			"broadcast_hash_check", _coplay_doc_hash, _coplay_layout_hash
		)


func _update_coplay_hashes_from_snapshot(snapshot_json: String) -> void:
	var parsed: Variant = JSON.parse_string(snapshot_json)
	if not (parsed is Dictionary):
		return
	_coplay_doc_hash = str((parsed as Dictionary).get("document_hash", ""))
	_coplay_layout_hash = str((parsed as Dictionary).get("layout_hash", ""))


## Host heartbeat: guests get the shared clock and a periodic divergence check
## even when nobody is editing (~2.5 s).
func _update_coplay_heartbeat(delta: float) -> void:
	if _coplay_net == null or not _coplay_net.call("is_hosting"):
		return
	_coplay_heartbeat_timer -= delta
	if _coplay_heartbeat_timer > 0.0:
		return
	_coplay_heartbeat_timer = 2.5
	_broadcast_coplay_clock_and_hash()



## UI scale is applied through the window so every CanvasLayer and 3D viewport
## scales together. Guarded for headless runs and scene-tree-less instances.
func _apply_ui_scale(scale_value: float) -> void:
	if not is_inside_tree():
		return
	var window := get_window()
	if window == null:
		return
	window.content_scale_factor = clampf(scale_value, 0.85, 1.5)


## Recolour the proposal ghosts. Amber is the colourblind-safe high-contrast
## option against green terrain and blue sky.
func _apply_ghost_palette(high_contrast: bool) -> void:
	if _ghost_material == null:
		return
	var colour := GHOST_COLOR_HIGH_CONTRAST if high_contrast else GHOST_COLOR_DEFAULT
	_ghost_material.albedo_color = colour
	_ghost_material.emission = Color(colour.r, colour.g, colour.b)


## Reduced motion kills the masonry drop-sway (build_drop_height = 0) and the
## rising dust bursts while leaving the scaffolding legible.
func _apply_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	_set_masonry_parameter("build_drop_height", 0.0 if enabled else 1.2)
	if _fx != null and _fx.has_method("set_reduced_motion"):
		_fx.call("set_reduced_motion", enabled)
	if _castle_life != null:
		_castle_life.call("set_reduced_motion", enabled)
	if _environment_props != null:
		_environment_props.call("set_reduced_motion", enabled)


func _apply_mute_setting(muted: bool) -> void:
	if _audio != null:
		_audio.call("set_muted", muted)
	if _hud != null:
		_hud.call("set_muted", muted)


func _refresh_commission_entries() -> void:
	if _commission_panel == null or _bridge == null:
		return
	if not _bridge.has_method("list_commissions"):
		return
	var entries: Variant = _bridge.call("list_commissions")
	if entries is Array:
		_commission_panel.call("set_commissions", entries)


## Pull the authoritative commission state and render it. Also drives the
## winter frost shader uniform so the season is visually unmistakable.
func _refresh_commission_panel() -> void:
	if _commission_panel == null or _bridge == null:
		return
	if not _bridge.has_method("get_commission_state"):
		return
	var state: Variant = _bridge.call("get_commission_state")
	if not (state is Dictionary):
		return
	var data: Dictionary = state
	_commission_active = bool(data.get("active", false))
	_commission_panel.call("refresh", data)
	_apply_commission_season(data)


func _apply_commission_season(state: Dictionary) -> void:
	var commission: Variant = state.get("commission", {})
	var frost := false
	var season_name := ""
	if commission is Dictionary:
		frost = bool((commission as Dictionary).get("frost_active", false))
		season_name = str((commission as Dictionary).get("season", "")).to_lower()
	_winter_frost = frost
	if season_name in ["summer", "autumn", "winter", "spring"]:
		# Commission seasons drive the same live visual season as the photo-bar
		# switcher, so the turf, foliage, masonry frost and sky mood all agree.
		_apply_visual_season(season_name)
	else:
		_set_masonry_parameter("winter_frost", 1.0 if frost else 0.0)


func _on_hud_commissions_requested() -> void:
	if _commission_panel == null:
		return
	if _commission_active:
		_refresh_commission_panel()
	else:
		_refresh_commission_entries()
		_commission_panel.call("open_picker")


## Build the in-game agent panel and the proposal ghost overlay root.
func _setup_agent_layer() -> void:
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.albedo_color = Color(0.25, 0.85, 0.95, 0.42)
	_ghost_material.emission_enabled = true
	_ghost_material.emission = Color(0.25, 0.85, 0.95)
	_ghost_material.emission_energy_multiplier = 1.6
	_ghost_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_ghost_root = Node3D.new()
	_ghost_root.name = "ProposalGhosts"
	add_child(_ghost_root)

	_agent_panel = AGENT_PANEL_SCRIPT.new()
	_agent_panel.name = "AgentPanel"
	add_child(_agent_panel)
	_agent_panel.connect(
		"permission_changed", Callable(self, "_on_agent_permission_changed")
	)
	_agent_panel.connect(
		"proposal_accept_requested", Callable(self, "_on_proposal_accept_requested")
	)
	_agent_panel.connect(
		"proposal_reject_requested", Callable(self, "_on_proposal_reject_requested")
	)
	_agent_panel.connect("ghost_toggled", Callable(self, "_on_ghost_toggled"))
	_agent_panel.connect("demo_proposal_requested", Callable(self, "_on_demo_proposal_requested"))
	_agent_panel.connect(
		"agent_pause_toggled", Callable(self, "_on_agent_pause_toggled")
	)
	_agent_panel.connect("request_submitted", Callable(self, "_on_request_submitted"))
	_agent_panel.connect(
		"proposal_changes_requested", Callable(self, "_on_proposal_changes_requested")
	)


func _start_control_server() -> void:
	if _bridge == null or not _bridge.has_method("start_control_server"):
		return
	# Headless verification must not hold the preferred port; an ephemeral bind
	# still exercises the exact same security and request path.
	var port := CONTROL_PORT
	if DisplayServer.get_name() == "headless":
		port = 0
	var result: Variant = _bridge.call("start_control_server", port)
	if not (result is Dictionary):
		push_warning("Keepwright: start_control_server() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		push_warning(
			"Keepwright: control server failed to start: %s" % str(data.get("error", "unknown"))
		)
		_agent_panel.call("set_server", "", false, "")
		return
	_control_url = str(data.get("url", ""))
	_control_token = str(data.get("token", ""))
	_agent_panel.call("set_server", _control_url, true, _control_token)
	print("Keepwright: control server listening on %s" % _control_url)


## Drain queued agent requests, refresh the scene/panel and fulfil render_view.
func _poll_control() -> void:
	if _bridge == null or not _bridge.has_method("poll_control"):
		return
	var result: Variant = _bridge.call("poll_control")
	if not (result is Dictionary):
		return
	var state: Dictionary = result

	var render_id := int(state.get("render_view_request_id", -1))
	if render_id >= 0 and not _render_view_busy:
		_fulfill_render_view(render_id, state)

	if bool(state.get("dirty", false)):
		var snapshot: Variant = _bridge.call("get_scene_snapshot")
		if snapshot is Dictionary:
			_apply_scene(snapshot as Dictionary, false, false)
		_refresh_agent_panel()

	if bool(state.get("proposals_changed", false)):
		_refresh_agent_panel()
		_refresh_ghosts()


## Capture a clean 3:2 render_view: hide HUD/agent overlays, wait one frame so
## the capture does not include them, crop before resizing (avoids squashing a
## 16:9 window) and restore the overlays afterwards.
func _fulfill_render_view(request_id: int, state: Dictionary) -> void:
	if _bridge == null or not _bridge.has_method("complete_render_view"):
		return
	_render_view_busy = true

	var yaw_deg := _render_view_option(state, "yaw_deg")
	var pitch_deg := _render_view_option(state, "pitch_deg")
	var distance_m := _render_view_option(state, "distance_m")
	var moved_camera := false
	var prev_yaw_deg := 0.0
	var prev_pitch_deg := 0.0
	var prev_distance_m := 0.0
	if _camera != null and (is_finite(yaw_deg) or is_finite(pitch_deg) or is_finite(distance_m)):
		prev_yaw_deg = rad_to_deg(float(_camera.get("_yaw")))
		prev_pitch_deg = rad_to_deg(float(_camera.get("_pitch")))
		prev_distance_m = float(_camera.get("_distance"))
		_camera.call("set_orbit_view", yaw_deg, pitch_deg, distance_m)
		moved_camera = true

	var hud_was_visible := false
	var panel_was_visible := false
	var photo_was_visible := false
	var codex_was_visible := false
	var commission_was_visible := false
	var settings_was_visible := false
	var coplay_was_visible := false
	var prev_fov := _default_fov
	var prev_cutaway_mode := _cutaway_mode
	if _hud != null:
		hud_was_visible = _hud.visible
		_hud.visible = false
	if _agent_panel != null:
		panel_was_visible = _agent_panel.visible
		_agent_panel.visible = false
	if _photo_mode != null:
		photo_was_visible = _photo_mode.visible
		_photo_mode.visible = false
	if _codex_panel != null:
		codex_was_visible = _codex_panel.visible
		_codex_panel.visible = false
	if _commission_panel != null:
		commission_was_visible = _commission_panel.visible
		_commission_panel.visible = false
	if _settings_panel != null:
		settings_was_visible = _settings_panel.visible
		_settings_panel.visible = false
	if _coplay_panel != null:
		coplay_was_visible = _coplay_panel.visible
		_coplay_panel.visible = false
	# Capture the raw architectural form: no dollhouse cut and the default lens
	# (M7). Both are restored after the frame is read.
	if _cutaway_mode != 0:
		_cutaway_mode = 0
		_apply_cutaway()
	if _camera != null:
		prev_fov = _camera.fov
		_camera.fov = _default_fov

	# Let the renderer present one frame without the overlays before we read it.
	await RenderingServer.frame_post_draw

	var viewport := get_viewport()
	var image: Image = null
	if viewport != null and viewport.get_texture() != null:
		image = viewport.get_texture().get_image()

	if moved_camera and _camera != null:
		_camera.call("set_orbit_view", prev_yaw_deg, prev_pitch_deg, prev_distance_m)
	if _camera != null:
		_camera.fov = prev_fov
	if _cutaway_mode != prev_cutaway_mode:
		_cutaway_mode = prev_cutaway_mode
		_apply_cutaway()
	if _hud != null:
		_hud.visible = hud_was_visible
	if _agent_panel != null:
		_agent_panel.visible = panel_was_visible
	if _photo_mode != null:
		_photo_mode.visible = photo_was_visible
	if _codex_panel != null:
		_codex_panel.visible = codex_was_visible
	if _commission_panel != null:
		_commission_panel.visible = commission_was_visible
	if _settings_panel != null:
		_settings_panel.visible = settings_was_visible
	if _coplay_panel != null:
		_coplay_panel.visible = coplay_was_visible

	if image == null or image.is_empty():
		_render_view_busy = false
		_bridge.call(
			"complete_render_view", request_id, "", "viewport capture is unavailable"
		)
		return

	image = _crop_to_aspect(image, float(RENDER_VIEW_SIZE.x) / float(RENDER_VIEW_SIZE.y))
	image.resize(RENDER_VIEW_SIZE.x, RENDER_VIEW_SIZE.y, Image.INTERPOLATE_BILINEAR)
	var png := image.save_png_to_buffer()
	var encoded := Marshalls.raw_to_base64(png)
	_bridge.call("complete_render_view", request_id, encoded, "")
	_render_view_busy = false


## Optional capture parameters may arrive either as flat keys
## (`render_view_yaw_deg`) or inside a nested `render_view` dictionary.
func _render_view_option(state: Dictionary, key: String) -> float:
	var nested: Variant = state.get("render_view", null)
	if nested is Dictionary and (nested as Dictionary).has(key):
		var nested_value: Variant = (nested as Dictionary).get(key)
		if nested_value is float or nested_value is int:
			return float(nested_value)
	var flat := "render_view_%s" % key
	var flat_value: Variant = state.get(flat, null)
	if flat_value is float or flat_value is int:
		return float(flat_value)
	return NAN


## Centre-crop to the requested aspect ratio before resizing so wide windows
## are not stretched into the 3:2 capture.
func _crop_to_aspect(image: Image, aspect: float) -> Image:
	var width := image.get_width()
	var height := image.get_height()
	if width <= 0 or height <= 0 or aspect <= 0.0:
		return image

	var target_width := int(round(float(height) * aspect))
	if target_width <= width:
		if target_width == width:
			return image
		var offset_x := int((width - target_width) * 0.5)
		return image.get_region(Rect2i(offset_x, 0, target_width, height))

	var target_height := int(round(float(width) / aspect))
	if target_height >= height:
		return image
	var offset_y := int((height - target_height) * 0.5)
	return image.get_region(Rect2i(0, offset_y, width, target_height))


func _refresh_agent_panel() -> void:
	if _agent_panel == null or _bridge == null:
		return
	if not _bridge.has_method("get_agent_panel_state"):
		return
	var state: Variant = _bridge.call("get_agent_panel_state")
	if state is Dictionary:
		_agent_panel.call("refresh", state as Dictionary)
		_ghost_visibility = _agent_panel.call("get_ghost_visibility")


func _refresh_ghosts() -> void:
	_clear_ghosts()
	if _bridge == null or _ghost_root == null:
		return
	if not _bridge.has_method("get_agent_panel_state"):
		return
	var state: Variant = _bridge.call("get_agent_panel_state")
	if not (state is Dictionary):
		return
	var proposals: Variant = (state as Dictionary).get("proposals", [])
	if not (proposals is Array):
		return
	for entry in (proposals as Array):
		if not (entry is Dictionary):
			continue
		var proposal: Dictionary = entry
		if str(proposal.get("status", "")) != "submitted":
			continue
		var proposal_id := str(proposal.get("id", ""))
		if not bool(_ghost_visibility.get(proposal_id, true)):
			continue
		var ghost: Variant = _bridge.call("build_proposal_ghost", proposal_id)
		if not (ghost is Dictionary) or not bool((ghost as Dictionary).get("ok", false)):
			continue
		_add_ghost_chunks((ghost as Dictionary).get("chunks", []))


func _add_ghost_chunks(chunks: Variant) -> void:
	if not (chunks is Array):
		return
	for entry in (chunks as Array):
		if not (entry is Dictionary):
			continue
		var mesh: Variant = (entry as Dictionary).get("lod0", null)
		if not (mesh is ArrayMesh):
			continue
		var instance := MeshInstance3D.new()
		instance.mesh = mesh as ArrayMesh
		instance.material_override = _ghost_material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_ghost_root.add_child(instance)
		_ghost_nodes.append(instance)


func _clear_ghosts() -> void:
	for instance in _ghost_nodes:
		if is_instance_valid(instance):
			instance.queue_free()
	_ghost_nodes.clear()


func _on_demo_proposal_requested() -> void:
	if _bridge == null or not _bridge.has_method("create_demo_proposal"):
		return
	var result: Variant = _bridge.call("create_demo_proposal")
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call(
			"show_error",
			"Demo proposal failed: %s" % str(_dictionary_error(result))
		)
		return
	_hud.call("clear_error")
	_hud.call(
		"set_tool_status",
		"Demo proposal %s ready — review it in AGENTS & MCP"
		% str((result as Dictionary).get("proposal_id", ""))
	)
	_refresh_agent_panel()
	_refresh_ghosts()


func _on_proposal_accept_requested(proposal_id: String) -> void:
	if _bridge == null or not _bridge.has_method("accept_proposal"):
		return
	var result: Variant = _bridge.call("accept_proposal", proposal_id)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call("show_error", "Proposal rejected: %s" % str(_dictionary_error(result)))
		return
	_apply_scene(result as Dictionary, false, false)
	_hud.call("clear_error")
	_hud.call("set_tool_status", "Proposal %s accepted and applied" % proposal_id)
	_refresh_agent_panel()
	_refresh_ghosts()


func _on_proposal_reject_requested(proposal_id: String, reason: String) -> void:
	if _bridge == null or not _bridge.has_method("reject_proposal"):
		return
	var result: Variant = _bridge.call("reject_proposal", proposal_id, reason)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call("show_error", "Reject failed: %s" % str(_dictionary_error(result)))
		return
	_hud.call("set_tool_status", "Proposal %s rejected" % proposal_id)
	_refresh_agent_panel()
	_refresh_ghosts()


func _on_agent_permission_changed(agent_id: String, permission: String) -> void:
	if _bridge == null or not _bridge.has_method("set_agent_permission"):
		return
	_bridge.call("set_agent_permission", agent_id, permission)
	_refresh_agent_panel()


func _on_agent_pause_toggled(agent_id: String, paused: bool) -> void:
	if _bridge == null:
		return
	var method := "pause_agent" if paused else "resume_agent"
	if not _bridge.has_method(method):
		return
	var result: Variant = _bridge.call(method, agent_id)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call("show_error", "Agent update failed: %s" % _dictionary_error(result))
		return
	_hud.call("clear_error")
	_refresh_agent_panel()


func _on_request_submitted(prompt: String) -> void:
	if _bridge == null or not _bridge.has_method("submit_request"):
		return
	var result: Variant = _bridge.call("submit_request", prompt, "", 0)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call("show_error", "Request failed: %s" % _dictionary_error(result))
		return
	_hud.call("clear_error")
	_hud.call(
		"set_tool_status",
		"Request %s queued for an agent" % str((result as Dictionary).get("request_id", ""))
	)
	_refresh_agent_panel()


func _on_proposal_changes_requested(proposal_id: String, feedback: String) -> void:
	if _bridge == null or not _bridge.has_method("ask_for_changes"):
		return
	var result: Variant = _bridge.call("ask_for_changes", proposal_id, feedback)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call("show_error", "Change request failed: %s" % _dictionary_error(result))
		return
	_hud.call("clear_error")
	_hud.call("set_tool_status", "Asked for changes to %s" % proposal_id)
	_refresh_agent_panel()


func _on_ghost_toggled(proposal_id: String, visible: bool) -> void:
	_ghost_visibility[proposal_id] = visible
	_refresh_ghosts()


func _dictionary_error(result: Variant) -> String:
	if result is Dictionary:
		return str((result as Dictionary).get("error", "unknown error"))
	return "no dictionary returned"


func _rebuild(mode: String) -> void:
	if _bridge == null:
		_hud.call("show_error", "Cannot build: KeepBridge is unavailable.")
		return
	if _mode_busy:
		return

	var method := "build_m1_edwardian"
	var label := "M1 Edwardian"
	match mode:
		"bohus":
			method = "build_bohus"
			label = "Bohus Fortress"
		"trakai":
			method = "build_trakai"
			label = "Trakai Island Castle"
		"showcase":
			method = "build_m0a_showcase"
			label = "M0a Showcase"
		"m0b":
			method = "build_m0b_showcase"
			label = "M0b Showcase"
		"stress":
			method = "build_stress_200k"
			label = "200k Stress Test"
		"m2":
			method = "build_m2_baltic"
			label = "M2 Baltic Brick"
		_:
			method = "build_m1_edwardian"
			label = "M1 Edwardian"

	if not _bridge.has_method(method):
		_hud.call("show_error", "KeepBridge has no %s() method." % method)
		return

	_mode_busy = true
	var started := Time.get_ticks_msec()
	var result: Variant = _bridge.call(method)
	var elapsed := Time.get_ticks_msec() - started

	if not (result is Dictionary):
		_hud.call("show_error", "%s() did not return a Dictionary." % method)
		_mode_busy = false
		return

	var data: Dictionary = result
	_apply_scene(data, true, true)
	_refresh_agent_panel()
	_refresh_ghosts()
	_hud.call("set_active_castle", mode)
	_hud.call("set_mode_label", label)
	_hud.call("clear_error")

	var block_count := int(data.get("block_count", 0))
	var chunk_count := int(data.get("chunk_count", 0))
	var triangle_count := int(data.get("triangle_count", 0))
	var layout_hash := str(data.get("layout_hash", ""))
	var document_hash := str(data.get("document_hash", ""))

	print(
		"Keepwright: %s built in %d ms — %d blocks, %d chunks, %d tris, layout %s, doc %s"
		% [mode, elapsed, block_count, chunk_count, triangle_count, layout_hash, document_hash]
	)
	_mode_busy = false


## Apply a scene dictionary from any KeepBridge command (build or interactive
## edit). `reset_play` restarts the construction front; `reframe` recentres the
## orbit camera, which is desirable for a mode switch but not for every edit.
func _apply_scene(
	data: Dictionary, reset_play: bool, reframe: bool, propagate: bool = true
) -> void:
	if _timelapse_active:
		_stop_timelapse(false)
	_clear_world_meshes()
	var site_id := str(data.get("site_id", "m0a_promontory"))
	_apply_site_look(site_id)
	if _camera != null and _camera.has_method("set_ground_clamp") and _bridge != null and _bridge.has_method("terrain_height_at"):
		_camera.call("set_ground_clamp", Callable(_bridge, "terrain_height_at"), _water_level)
	_spawn_terrain(data.get("terrain"))
	_spawn_chunks(data.get("chunks"))

	# Track 1B: decorative environment and castle life both derive from the
	# authoritative scene payload, so rebuild them whenever terrain or elements
	# change. Both are presentation-only and never saved.
	var scene_elements: Variant = data.get("elements", [])
	var element_array: Array = []
	if scene_elements is Array:
		element_array = scene_elements
	var terrain_mesh: Variant = data.get("terrain")
	if _environment_props != null:
		# Hand in the leaf-cluster / pine-bough textures before rebuilding so the
		# fluffy spherical-normal canopies build with the real alpha-cut cards.
		_environment_props.call("set_textures", _procedural_textures)
		_environment_props.call(
			"rebuild",
			terrain_mesh if terrain_mesh is ArrayMesh else null,
			element_array,
			site_id,
			_water_level
		)
		_environment_props.call("set_reduced_motion", _reduced_motion)
		# Phase 59B: bind the baked 512x512 world-space grounding & canopy-understory
		# mask (R=wall contact, G=canopy understory, B=cliff scree) to terrain & masonry.
		if _environment_props.has_method("get_grounding_mask_texture"):
			var gmask: Variant = _environment_props.call("get_grounding_mask_texture")
			var gbounds: Vector4 = _environment_props.call("get_grounding_mask_bounds")
			if gmask is Texture2D:
				if _terrain_material != null:
					_terrain_material.set_shader_parameter("grounding_mask", gmask)
					_terrain_material.set_shader_parameter("grounding_bounds", gbounds)
				_set_masonry_parameter("grounding_mask", gmask)
				_set_masonry_parameter("grounding_bounds", gbounds)
	if _castle_life != null:
		# Phase 14A: hand the shared ashlar normal/detail maps to castle life too,
		# so the M2 Baltic round-tower merlons, the Headland sandstone plinths and
		# the stone walkways pick up real coursed-stone relief before rebuilding.
		if _castle_life.has_method("set_textures"):
			_castle_life.call("set_textures", _procedural_textures)
		_castle_life.set("_shared_masonry_material", _masonry_material)
		_castle_life.call(
			"rebuild",
			element_array,
			str(data.get("style_id", "edwardian_welsh")),
			terrain_mesh if terrain_mesh is ArrayMesh else null,
			_active_site_id
		)
		_castle_life.call("set_visible_for_cutaway", _cutaway_mode)
		_castle_life.call("set_reduced_motion", _reduced_motion)

	# Dollhouse furniture is derived pure data; rebuild it for every scene edit.
	if _interior_props != null:
		var props: Variant = data.get("interior_props", [])
		if props is Array:
			_interior_props.call("build_props", props)
		else:
			_interior_props.call("clear_props")

	var block_count := int(data.get("block_count", 0))
	var chunk_count := int(data.get("chunk_count", 0))
	var triangle_count := int(data.get("triangle_count", 0))
	var layout_hash := str(data.get("layout_hash", ""))
	var document_hash := str(data.get("document_hash", ""))
	_coplay_doc_hash = document_hash
	_coplay_layout_hash = layout_hash

	_hud.call(
		"set_scene_stats", block_count, chunk_count, layout_hash, triangle_count, document_hash
	)
	var assessment: Variant = data.get("assessment", {})
	if assessment is Dictionary:
		_hud.call("set_assessment", assessment as Dictionary)

	var historian: Variant = data.get("historian", {})
	if historian is Dictionary:
		_hud.call("set_historian", historian as Dictionary)

	# Mid-build salvage feedback (M3.2): an edit during the rising build may
	# dismantle already-laid stone, which is credited back to the commission.
	var salvage: Variant = data.get("salvage", null)
	if salvage is Dictionary and int((salvage as Dictionary).get("dismantled_blocks", 0)) > 0:
		var dismantled := int((salvage as Dictionary).get("dismantled_blocks", 0))
		var credit := int((salvage as Dictionary).get("salvage_credit_silver", 0))
		var preserved := int(
			round(float((salvage as Dictionary).get("preserved_fraction", 0.0)) * 100.0)
		)
		_hud.call(
			"show_warning",
			"Mid-build salvage: %d blocks dismantled (+%d silver), %d%% lower courses preserved"
			% [dismantled, credit, preserved]
		)
		_hud.call(
			"set_tool_status",
			"Mid-build salvage: %d blocks dismantled (+%d silver) — %d%% preserved"
			% [dismantled, credit, preserved]
		)
		_refresh_commission_panel()
	elif not data.has("salvage"):
		_hud.call("clear_warning")

	var style_id := str(data.get("style_id", "edwardian_welsh"))
	_hud.call("set_style_selection", style_id)
	_hud.call("set_site_selection", site_id)
	var palette_index := 0
	var pbr_wall_stem := "pbr_sandstone"
	# Phase 22B calibrated PBR scales: each stone now reads at its true
	# medieval course height instead of stretching the authored 1024² maps
	# across oversized blocks. Baltic brick gets ~1.7x finer courses, the
	# Edwardian Welsh sandstone blocks come out crisper, and the coursed
	# Bohus granite reads as tight, crisp Nordic courses.
	var pbr_wall_scale := 0.38
	match str(data.get("material_palette", "limestone")):
		"limestone":
			# Phase 24B: Headland's Edwardian Welsh sandstone needed finer,
			# naturally proportioned blocks (0.38 -> 0.52 scale) so the
			# coursed stone no longer reads as oversized slabs.
			pbr_wall_scale = 0.52
		"red_brick":
			palette_index = 1
			pbr_wall_stem = "pbr_brick"
			pbr_wall_scale = 0.62
		"nordic_granite":
			palette_index = 2
			pbr_wall_stem = "pbr_granite"
			pbr_wall_scale = 0.28
	_set_masonry_parameter("material_palette", palette_index)
	var wall_alb: Variant = _procedural_textures.get("%s_albedo" % pbr_wall_stem, null)
	var wall_nrm: Variant = _procedural_textures.get("%s_normal" % pbr_wall_stem, null)
	var wall_rgh: Variant = _procedural_textures.get("%s_roughness" % pbr_wall_stem, null)
	var roof_alb: Variant = _procedural_textures.get("pbr_slate_albedo", null)
	var roof_nrm: Variant = _procedural_textures.get("pbr_slate_normal", null)
	var roof_rgh: Variant = _procedural_textures.get("pbr_slate_roughness", null)
	if wall_alb != null and wall_nrm != null and wall_rgh != null and roof_alb != null and roof_nrm != null and roof_rgh != null:
		_set_masonry_parameter("pbr_wall_albedo", wall_alb)
		_set_masonry_parameter("pbr_wall_normal", wall_nrm)
		_set_masonry_parameter("pbr_wall_roughness", wall_rgh)
		_set_masonry_parameter("pbr_roof_albedo", roof_alb)
		_set_masonry_parameter("pbr_roof_normal", roof_nrm)
		_set_masonry_parameter("pbr_roof_roughness", roof_rgh)
		_set_masonry_parameter("pbr_wall_scale", pbr_wall_scale)
		_set_masonry_parameter("pbr_roof_scale", 0.48)
		_set_masonry_parameter("use_pbr_albedo", true)
	else:
		_set_masonry_parameter("use_pbr_albedo", false)

	if reset_play:
		_hud.call("clear_error")
		_hud.call("set_playing", false)
		_hud.call("set_build_front", 1.0)
		_playing = false
		_apply_build_front(1.0)
	else:
		_apply_build_front(_build_front)

	var bounds := _compute_masonry_bounds(data)
	_masonry_bounds = bounds
	_update_ground_bounds(data)
	# Anchor the damp/moss course to the foot of this site's masonry.
	_set_masonry_parameter("wet_base_y", bounds.position.y)
	_apply_cutaway()
	_update_cutaway_range()
	if _fx != null:
		var elements: Variant = data.get("elements", [])
		if elements is Array and not (elements as Array).is_empty():
			_fx.call("configure_elements", elements as Array, bounds)
		else:
			_fx.call("configure_bounds", bounds)
	if _design_tool != null:
		_design_tool.call("set_ground_height", bounds.position.y)

	if reframe:
		_frame_camera(data)

	# Every player edit lands here, so refresh the agent panel and proposal
	# ghosts too: stale proposal badges and Accept buttons must follow the live
	# document immediately (neither helper calls back into _apply_scene).
	if _agent_panel != null:
		_refresh_agent_panel()
		_refresh_ghosts()

	# Keep the commission card authoritative after every scene: this resyncs
	# frost/pause state on showcase loads (H1) and treasury/goal ticks after
	# ordinary edits, undo and accepted proposals (H2). The helper only reads
	# bridge state and never calls back into _apply_scene (no recursion).
	if _commission_panel != null:
		_refresh_commission_panel()

	# Host-authoritative propagation: after any local or agent edit, guests get
	# the new snapshot and the shared clock/hash. Guests pass `propagate=false`
	# when applying a host snapshot, and are never hosting anyway.
	if propagate and _coplay_net != null and _coplay_net.call("is_hosting"):
		_broadcast_coplay_state()


func _spawn_terrain(mesh: Variant) -> void:
	if mesh == null or not (mesh is ArrayMesh):
		push_warning("Keepwright: build result has no usable terrain ArrayMesh.")
		return
	var instance := MeshInstance3D.new()
	instance.name = "Terrain"
	instance.mesh = mesh as ArrayMesh
	instance.material_override = _terrain_material
	# Loop 13A: the gentle 1 m grass heightfield never casts shadows. Letting it
	# self-shadow at grazing sun angles produced diagonal acne stripes across
	# every sunlit slope; castles, towers, walls, roofs, flags, trees and
	# boulders all still cast crisp 4096 shadows ONTO this surface.
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# SDFGI ignores GI_MODE_DISABLED geometry entirely: the terrain must feed
	# the distance field or every courtyard and slope loses its bounce light.
	instance.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	add_child(instance)
	_chunk_instances.append(instance)


func _spawn_chunks(chunks: Variant) -> void:
	if chunks == null or not (chunks is Array):
		push_warning("Keepwright: build result has no chunks Array.")
		return

	var chunk_array: Array = chunks
	for chunk_index in chunk_array.size():
		var entry: Variant = chunk_array[chunk_index]
		if not (entry is Dictionary):
			continue
		var chunk: Dictionary = entry

		# One shared AABB for every LOD of this chunk. Godot measures the
		# camera-to-AABB distance for visibility ranges, so differing per-LOD
		# mesh AABBs would make LOD0/LOD1/LOD2 swap at slightly different
		# distances and flicker. Sharing the AABB removes that mismatch.
		var shared_aabb := _chunk_shared_aabb(chunk)
		var has_shared := (
			shared_aabb.size.x > 0.0
			or shared_aabb.size.y > 0.0
			or shared_aabb.size.z > 0.0
		)

		for lod in range(3):
			var mesh: Variant = chunk.get("lod%d" % lod, null)
			if mesh == null or not (mesh is ArrayMesh):
				continue

			var instance := MeshInstance3D.new()
			instance.name = "Chunk%d_LOD%d" % [chunk_index, lod]
			instance.mesh = mesh as ArrayMesh
			instance.material_override = _active_masonry_material()
			# LOD1/LOD2 shells are single quads per element face whose UV spans
			# the whole face, so the shader recomposes coursed masonry in world
			# space for them. Tell it which pipeline this instance needs.
			instance.set_instance_shader_parameter(&"lod_level", lod)
			# keep-core already emits world-space vertices; leave the node at the
			# identity transform so its AABB matches the real world position.
			instance.position = Vector3.ZERO
			if has_shared:
				instance.custom_aabb = shared_aabb
			instance.visibility_range_begin = LOD_BEGIN[lod]
			# Zero margins with FADE_DISABLED: non-zero margins create hysteresis
			# dead zones where both LOD0 and LOD1 are hidden at once.
			instance.visibility_range_begin_margin = 0.0
			instance.visibility_range_end = LOD_END[lod]
			instance.visibility_range_end_margin = 0.0
			instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			# SDFGI only voxelises static-GI geometry; the castle chunks are the
			# main bounce source, so they must never stay GI_MODE_DISABLED.
			instance.gi_mode = GeometryInstance3D.GI_MODE_STATIC
			add_child(instance)
			_chunk_instances.append(instance)
			_masonry_instances.append(instance)


## Merge the LOD meshes' world-space bounds for one chunk. LOD0 anchors the
## result; LOD1/LOD2 contribute only when they actually contain geometry.
func _chunk_shared_aabb(chunk: Dictionary) -> AABB:
	var bounds := AABB()
	var have_bounds := false
	for lod in range(3):
		var mesh: Variant = chunk.get("lod%d" % lod, null)
		if not (mesh is ArrayMesh):
			continue
		var array_mesh: ArrayMesh = mesh as ArrayMesh
		if array_mesh.get_surface_count() == 0:
			continue
		var mesh_bounds: AABB = array_mesh.get_aabb()
		if not have_bounds:
			bounds = mesh_bounds
			have_bounds = true
		else:
			bounds = bounds.merge(mesh_bounds)
	return bounds


func _clear_world_meshes() -> void:
	for instance in _chunk_instances:
		if is_instance_valid(instance):
			instance.queue_free()
	_chunk_instances.clear()
	_masonry_instances.clear()


## World-space bounds of the generated masonry (all LOD0 chunk meshes).
func _compute_masonry_bounds(data: Dictionary) -> AABB:
	var bounds := AABB()
	var have_bounds := false
	var chunks: Variant = data.get("chunks", null)
	if chunks is Array:
		for entry in (chunks as Array):
			if not (entry is Dictionary):
				continue
			var mesh: Variant = (entry as Dictionary).get("lod0", null)
			if not (mesh is ArrayMesh):
				continue
			var mesh_bounds: AABB = (mesh as ArrayMesh).get_aabb()
			if not have_bounds:
				bounds = mesh_bounds
				have_bounds = true
			else:
				bounds = bounds.merge(mesh_bounds)
	if not have_bounds:
		bounds = AABB(Vector3(-12.0, 0.0, -12.0), Vector3(24.0, 12.0, 24.0))
	return bounds


func _frame_camera(data: Dictionary) -> void:
	var focus := Vector3(0.0, 8.0, 0.0)
	var span := 60.0
	var have_bounds := false

	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)

	var chunks: Variant = data.get("chunks", null)
	if chunks is Array and not (chunks as Array).is_empty():
		for entry in (chunks as Array):
			if not (entry is Dictionary):
				continue
			var chunk: Dictionary = entry
			var center: Vector3 = chunk.get("center", Vector3.ZERO)
			low = low.min(center)
			high = high.max(center)
			have_bounds = true

	if have_bounds:
		focus = (low + high) * 0.5
		span = maxf(high.x - low.x, high.z - low.z) + 30.0
	else:
		var terrain: Variant = data.get("terrain", null)
		if terrain is ArrayMesh:
			var aabb: AABB = (terrain as ArrayMesh).get_aabb()
			focus = aabb.get_center()
			span = maxf(aabb.size.x, aabb.size.z)

	focus.y = maxf(focus.y + 4.0, 6.0)
	if str(data.get("site_id", "")) == "bohus_bagaholmen":
		# Hero framing for Bagaholmen: a tighter push-in so Bohus Fortress fills
		# roughly a third of the frame width on launch. The target sits just
		# above the plateau so the curtain wall, Fars Hatt and the crag all read.
		var bohus_target := Vector3(0.0, 22.0, 0.0)
		_camera.call("focus_on", bohus_target, 76.0)
		_camera.call("set_orbit_view", 42.0, 24.0, 76.0)
		return
	var distance := clampf(span * 0.85, 35.0, 220.0)
	_camera.call("focus_on", focus, distance)


func _on_hud_build_front_changed(value: float) -> void:
	# Scrubbing the slider takes manual control; stop any scripted replay.
	if _timelapse_active:
		_stop_timelapse(false)
	_apply_build_front(value)


func _on_hud_playing_changed(playing: bool) -> void:
	if playing and _timelapse_active:
		_stop_timelapse(false)
	_playing = playing
	_tick_timer = 0.0
	# Replaying a finished build starts cleanly from bare ground.
	if playing and _build_front >= 0.99:
		_apply_build_front(0.0)
		if _hud != null:
			_hud.call("set_build_front", 0.0)
	if _fx != null:
		_fx.call("set_build_front", _build_front, _playing)


## HUD speed preset. 0.0 is "Instant": snap to the completed wall.
func _on_hud_speed_requested(multiplier: float) -> void:
	if multiplier <= 0.0:
		_speed_multiplier = 1.0
		_playing = false
		if _timelapse_active:
			_stop_timelapse(false)
		if _hud != null:
			_hud.call("set_playing", false)
			_hud.call("set_build_front", 1.0)
			_hud.call("set_speed", 1.0)
		_apply_build_front(1.0)
		return
	_speed_multiplier = maxf(multiplier, 0.01)


func _on_hud_timelapse_requested() -> void:
	if _timelapse_active:
		_stop_timelapse(false)
		return
	_start_timelapse()


func _on_hud_mute_toggled(muted: bool) -> void:
	if _audio != null:
		_audio.call("set_muted", muted)
	if _hud != null:
		_hud.call("set_muted", muted)
	if _settings_panel != null:
		_settings_panel.call("set_muted", muted)
		_settings_panel.call("save_settings")


func _start_timelapse() -> void:
	_playing = false
	_timelapse_active = true
	_timelapse_elapsed = 0.0
	_tick_timer = 0.0
	if _hud != null:
		_hud.call("set_playing", false)
		_hud.call("set_timelapse", true)
		_hud.call("set_build_front", 0.0)
	_apply_build_front(0.0)
	if _camera != null:
		_camera.call("start_auto_orbit", TIMELAPSE_YAW_RATE)


## Stop the replay. `complete` snaps the wall shut at 1.0 for a clean finish;
## otherwise the front holds where it was when the user took control.
func _stop_timelapse(complete: bool) -> void:
	_timelapse_active = false
	_timelapse_elapsed = 0.0
	if _camera != null:
		_camera.call("stop_auto_orbit")
	if _hud != null:
		_hud.call("set_timelapse", false)
	if complete:
		if _hud != null:
			_hud.call("set_build_front", 1.0)
		_apply_build_front(1.0)
	else:
		if _fx != null:
			_fx.call("set_build_front", _build_front, false)


func _on_camera_auto_orbit_cancelled() -> void:
	if _timelapse_active:
		_stop_timelapse(false)


func _apply_build_front(value: float) -> void:
	_build_front = clampf(value, 0.0, 1.0)
	if _bridge != null and _bridge.has_method("set_build_front_norm"):
		# Keep the authoritative mid-build salvage reference in sync with the
		# visible construction front before any interactive edit.
		_bridge.call("set_build_front_norm", _build_front)
	if _masonry_material != null:
		_set_masonry_parameter("build_front", _build_front)
	if _fx != null:
		# A time-lapse is a cinematic replay even though Play is not engaged;
		# scaffolding and dust must climb with the front either way.
		_fx.call("set_build_front", _build_front, _playing or _timelapse_active)
	# Hide roof domes, banners, lanterns and other castle-life trim until the
	# masonry courses finish topping out so roofs never float in mid-air.
	if _castle_life != null:
		_castle_life.visible = _build_front >= 0.96


func _on_hud_mode_requested(mode: String) -> void:
	_rebuild(mode)


# ---------------------------------------------------------------------------
# M3.1: cutaway, terrain brushes, photo mode and the codex
# ---------------------------------------------------------------------------

func _on_hud_cutaway_mode_requested(mode: int) -> void:
	_set_cutaway_mode(mode)


func _on_hud_cutaway_position_changed(position: float) -> void:
	_set_cutaway_position(position)


func _default_storey_cut_y() -> float:
	if _masonry_bounds.size.y > 0.5:
		return _masonry_bounds.position.y + minf(5.5, _masonry_bounds.size.y * 0.45)
	return _ground_max_y + 2.0


func _set_cutaway_mode(mode: int) -> void:
	var clamped := clampi(mode, 0, 3)
	var changed := clamped != _cutaway_mode
	_cutaway_mode = clamped
	match clamped:
		1:
			# Horizontal plane: default to mid-first-storey of the castle so
			# the slice opens the masonry cleanly on every site elevation.
			if changed:
				_cutaway_pos = _default_storey_cut_y()
			_update_cutaway_range()
		2, 3:
			if changed:
				_cutaway_pos = 0.0
			_update_cutaway_range()
		_:
			_cutaway_pos = 100.0
			if _hud != null:
				var low := minf(_ground_min_y - 2.0, _masonry_bounds.position.y - 1.0)
				var high := maxf(
					_ground_max_y + 24.0,
					_masonry_bounds.position.y + _masonry_bounds.size.y + 4.0
				)
				_hud.call(
					"set_cutaway_range", low, high, clampf(_default_storey_cut_y(), low, high)
				)
	if _hud != null:
		_hud.call("set_cutaway_mode", clamped)
	_apply_cutaway()


## Sample the terrain surface to learn its true vertical range so the cutaway
## slider always spans the loaded site. Uses a bounded stride so a large terrain
## mesh never stalls an edit.
func _update_ground_bounds(data: Dictionary) -> void:
	var terrain: Variant = data.get("terrain", null)
	if terrain is ArrayMesh:
		var arrays: Array = (terrain as ArrayMesh).surface_get_arrays(0)
		if arrays.size() > Mesh.ARRAY_VERTEX:
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if not verts.is_empty():
				var stride := maxi(1, verts.size() / 2048)
				var heights := PackedFloat32Array()
				var index := 0
				while index < verts.size():
					heights.append(verts[index].y)
					index += stride
				heights.sort()
				_ground_min_y = heights[0]
				_ground_max_y = heights[heights.size() - 1]
				_ground_median_y = heights[heights.size() / 2]
				return
	# Fall back to the masonry foot when the terrain mesh is unavailable.
	_ground_min_y = _masonry_bounds.position.y
	_ground_max_y = _masonry_bounds.position.y
	_ground_median_y = _masonry_bounds.position.y


## Push a mode-appropriate slider range to the HUD. Horizontal cuts follow the
## site relief; vertical sections use a generous ±80 m window.
func _update_cutaway_range() -> void:
	if _hud == null:
		return
	match _cutaway_mode:
		1:
			var low := minf(_ground_min_y - 2.0, _masonry_bounds.position.y - 1.0)
			var high := maxf(
				_ground_max_y + 24.0,
				_masonry_bounds.position.y + _masonry_bounds.size.y + 4.0
			)
			_cutaway_pos = clampf(_cutaway_pos, low, high)
			_hud.call("set_cutaway_range", low, high, _cutaway_pos)
		2, 3:
			_cutaway_pos = clampf(_cutaway_pos, -80.0, 80.0)
			_hud.call("set_cutaway_range", -80.0, 80.0, _cutaway_pos)


func _set_cutaway_position(position: float) -> void:
	_cutaway_pos = position
	_apply_cutaway()


func _apply_cutaway() -> void:
	_set_masonry_parameter("cutaway_mode", _cutaway_mode)
	_set_masonry_parameter("cutaway_pos", _cutaway_pos)
	# The hot-path `cull_back` shader does the normal rendering; the cutaway
	# pass (cull_disabled + clipping) is only assigned while a cut is live.
	var material := _active_masonry_material()
	for instance in _masonry_instances:
		if is_instance_valid(instance):
			instance.material_override = material
	if _interior_props != null:
		_interior_props.call("set_cutaway", _cutaway_mode, _cutaway_pos)
	if _castle_life != null:
		_castle_life.call("set_visible_for_cutaway", _cutaway_mode)


## Material for chunk meshes under the current cutaway state (M4b).
func _active_masonry_material() -> Material:
	if _cutaway_mode > 0 and _cutaway_material != null:
		return _cutaway_material
	return _masonry_material


func _on_hud_terrain_tool_requested(kind: String) -> void:
	_terrain_tool = kind
	if _design_tool != null:
		_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.NONE)
		_design_tool.visible = false
	if _hud != null:
		_hud.call(
			"set_tool_status",
			"Terrain: %s — LMB on the ground (Ctrl+Z undoes)" % kind.capitalize()
		)


## Apply the armed terrain brush at the ground point under a screen position.
func _sculpt_at_screen_position(screen_position: Vector2) -> void:
	if _bridge == null or not _bridge.has_method("sculpt_terrain"):
		return
	if not _bridge.has_method("pick_terrain"):
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var from := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var hit: Variant = _bridge.call("pick_terrain", from, direction)
	if not (hit is Dictionary) or not bool((hit as Dictionary).get("hit", false)):
		return
	var point: Variant = (hit as Dictionary).get("point", null)
	if not (point is Vector3):
		return
	var ground: Vector3 = point

	var delta := 1.5
	match _terrain_tool:
		"flatten":
			delta = ground.y
		"smooth":
			delta = 0.65
	var result: Variant = _bridge.call(
		"sculpt_terrain", _terrain_tool, Vector2(ground.x, ground.z), 8.0, delta
	)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call("show_error", "Sculpt rejected: %s" % _dictionary_error(result))
		return
	_apply_terrain_sculpt(result as Dictionary)
	if _audio != null:
		_audio.call("play_place_thud", 0.62)
	_hud.call("clear_error")
	_hud.call(
		"set_tool_status",
		"Terrain %s at %.1f, %.1f m — Ctrl+Z to undo"
		% [_terrain_tool, ground.x, ground.z]
	)


## Fast-path apply for interactive terrain sculpting: swaps the terrain mesh
## (and masonry chunks only if the layout hash changed) immediately in < 5 ms,
## and debounces the heavy environment-prop / grounding-mask rebuild until the
## user pauses sculpting.
func _apply_terrain_sculpt(data: Dictionary) -> void:
	var new_layout_hash := str(data.get("layout_hash", ""))
	var layout_changed := new_layout_hash != _coplay_layout_hash
	var terrain_mesh: Variant = data.get("terrain")
	var updated_terrain := false
	for node in _chunk_instances:
		if is_instance_valid(node) and node.name == "Terrain":
			if terrain_mesh is ArrayMesh:
				node.mesh = terrain_mesh as ArrayMesh
				updated_terrain = true
			break
	if not updated_terrain:
		_spawn_terrain(terrain_mesh)
	if layout_changed:
		var kept: Array[MeshInstance3D] = []
		for node in _chunk_instances:
			if is_instance_valid(node) and node.name == "Terrain":
				kept.append(node)
			elif is_instance_valid(node):
				node.queue_free()
		_chunk_instances = kept
		_spawn_chunks(data.get("chunks"))
	_coplay_doc_hash = str(data.get("document_hash", ""))
	_coplay_layout_hash = new_layout_hash
	_hud.call(
		"set_scene_stats",
		int(data.get("block_count", 0)),
		int(data.get("chunk_count", 0)),
		new_layout_hash,
		int(data.get("triangle_count", 0)),
		_coplay_doc_hash
	)
	_pending_sculpt_scene = data
	if _sculpt_rebuild_timer != null:
		_sculpt_rebuild_timer.start()


func _flush_pending_sculpt_rebuild() -> void:
	if _pending_sculpt_scene.is_empty():
		return
	var data := _pending_sculpt_scene
	_pending_sculpt_scene = {}
	var site_id := str(data.get("site_id", _active_site_id))
	var scene_elements: Variant = data.get("elements", [])
	var element_array: Array = scene_elements if scene_elements is Array else []
	var terrain_mesh: Variant = data.get("terrain")
	if _environment_props != null:
		_environment_props.call("set_textures", _procedural_textures)
		_environment_props.call(
			"rebuild",
			terrain_mesh if terrain_mesh is ArrayMesh else null,
			element_array,
			site_id,
			_water_level
		)
		_environment_props.call("set_reduced_motion", _reduced_motion)
		if _environment_props.has_method("get_grounding_mask_texture"):
			var gmask: Variant = _environment_props.call("get_grounding_mask_texture")
			var gbounds: Vector4 = _environment_props.call("get_grounding_mask_bounds")
			if gmask is Texture2D:
				if _terrain_material != null:
					_terrain_material.set_shader_parameter("grounding_mask", gmask)
					_terrain_material.set_shader_parameter("grounding_bounds", gbounds)
				_set_masonry_parameter("grounding_mask", gmask)
				_set_masonry_parameter("grounding_bounds", gbounds)
	if _castle_life != null:
		_castle_life.call(
			"rebuild",
			element_array,
			str(data.get("style_id", "edwardian_welsh")),
			terrain_mesh if terrain_mesh is ArrayMesh else null,
			_active_site_id
		)
		_castle_life.call("set_visible_for_cutaway", _cutaway_mode)
		_castle_life.call("set_reduced_motion", _reduced_motion)


func _on_hud_photo_requested() -> void:
	_set_photo_mode(not _photo_mode.visible)


func _on_photo_exit_requested() -> void:
	_set_photo_mode(false)


func _set_photo_mode(enabled: bool) -> void:
	if _photo_mode == null:
		return
	_photo_mode.visible = enabled
	if _hud != null:
		_hud.visible = not enabled
	if _agent_panel != null:
		_agent_panel.visible = not enabled
	if enabled:
		if _codex_panel != null:
			_codex_panel.visible = false
		if _settings_panel != null:
			_settings_panel.visible = false
		if _coplay_panel != null:
			_coplay_panel.visible = false
		if _commission_panel != null:
			_commission_was_visible = _commission_panel.visible
			_commission_panel.visible = false
		if _camera != null:
			_camera.fov = float(_photo_mode.call("get_fov"))
		_apply_sun_time(float(_photo_mode.call("get_sun_time")))
	else:
		if _commission_panel != null:
			_commission_panel.visible = _commission_was_visible
		if _camera != null:
			_camera.fov = _default_fov
		# Diorama DOF is a photo-mode-only lens: turn it and its toggle off so
		# gameplay and the next photo session start with a sharp frame.
		if _dof_active or (_photo_mode != null and bool(_photo_mode.call("is_dof_enabled"))):
			if _photo_mode != null:
				_photo_mode.call("set_dof_enabled", false)
			_on_photo_dof_toggled(false)
		# Keep the chosen sun time: the scene stays photogenic after exiting.


func _on_photo_sun_time_changed(hour: float) -> void:
	_apply_sun_time(hour)


func _on_photo_fov_changed(fov: float) -> void:
	if _camera != null:
		_camera.fov = fov


## Opt-in diorama DOF: a subtle tilt-shift miniature blur that scales with the
## orbit distance so the effect reads the same at every zoom. Off by default.
func _on_photo_dof_toggled(enabled: bool) -> void:
	_dof_active = enabled
	if _camera_attributes == null:
		return
	_camera_attributes.dof_blur_far_enabled = enabled
	_camera_attributes.dof_blur_near_enabled = enabled
	if not enabled:
		return
	_camera_attributes.dof_blur_amount = 0.08
	var dist := 92.0
	if _camera != null:
		dist = maxf(float(_camera.call("get_view_distance")), 1.0)
	_update_dof_distances(dist)


## Keep the focus band locked to orbit distance. In photo mode (`_dof_active`),
## use the stronger miniature tilt-shift blur; in normal builder view, apply a
## subtle far-hill tilt-shift softness only past 42 m so close-ups stay razor sharp.
func _update_dof_distances(dist: float) -> void:
	if _camera_attributes == null:
		return
	var focus := maxf(dist, 1.0)
	if _dof_active:
		_camera_attributes.dof_blur_far_enabled = true
		_camera_attributes.dof_blur_near_enabled = true
		_camera_attributes.dof_blur_amount = 0.08
		_camera_attributes.dof_blur_far_distance = focus * 1.35
		_camera_attributes.dof_blur_far_transition = focus * 0.70
		_camera_attributes.dof_blur_near_distance = maxf(focus * 0.45, 8.0)
		_camera_attributes.dof_blur_near_transition = focus * 0.30
	else:
		var builder_t := smoothstep(42.0, 95.0, focus)
		var enable := builder_t > 0.02
		_camera_attributes.dof_blur_far_enabled = enable
		_camera_attributes.dof_blur_near_enabled = false
		if enable:
			_camera_attributes.dof_blur_amount = lerpf(0.006, 0.016, builder_t)
			_camera_attributes.dof_blur_far_distance = focus * 1.75
			_camera_attributes.dof_blur_far_transition = focus * 1.25


func _on_photo_capture_requested() -> void:
	if _photo_mode == null:
		return
	# Hide the whole photo overlay (not just its bar) for a full frame so it can
	# never leak into the PNG, then capture and restore it (M3.1 M8).
	var was_visible := _photo_mode.visible
	_photo_mode.visible = false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := str(_photo_mode.call("capture_photo"))
	_photo_mode.visible = was_visible
	print("Keepwright: photo saved — %s" % path)


func _on_hud_codex_requested() -> void:
	_toggle_codex()


func _toggle_codex() -> void:
	if _codex_panel == null:
		return
	if not _codex_panel.visible:
		if _photo_mode != null and _photo_mode.visible:
			_set_photo_mode(false)
		if _settings_panel != null and _settings_panel.visible:
			_close_settings()
		if _coplay_panel != null and _coplay_panel.visible:
			_close_coplay()
	_codex_panel.visible = not _codex_panel.visible


func _close_codex() -> void:
	if _codex_panel != null:
		_codex_panel.visible = false


# ---------------------------------------------------------------------------
# M3.2: commissions, seasons and winter frost
# ---------------------------------------------------------------------------

func _on_commission_selected(commission_id: String) -> void:
	if _bridge == null or not _bridge.has_method("start_commission"):
		_hud.call(
			"show_error",
			"Cannot start commission: KeepBridge.start_commission() is unavailable."
		)
		return
	var result: Variant = _bridge.call("start_commission", commission_id)
	if not (result is Dictionary):
		_hud.call("show_error", "start_commission() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Commission rejected: %s" % _dictionary_error(result))
		return

	_apply_scene(data, true, true)
	_commission_active = true
	_apply_commission_season(data)
	_refresh_commission_panel()
	_refresh_agent_panel()
	_hud.call("clear_error")
	var title := commission_id
	var commission: Variant = data.get("commission", {})
	if commission is Dictionary:
		title = str((commission as Dictionary).get("title", commission_id))
	_hud.call("set_mode_label", "Commission — %s" % title)
	_hud.call("set_tool_status", "Commission accepted — raise the patron's castle")


func _on_advance_season_requested() -> void:
	if _bridge == null or not _bridge.has_method("advance_season"):
		_hud.call("show_error", "KeepBridge.advance_season() is unavailable.")
		return
	var result: Variant = _bridge.call("advance_season")
	if not (result is Dictionary):
		_hud.call("show_error", "advance_season() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Season failed: %s" % _dictionary_error(result))
		return

	var commission: Variant = data.get("commission", {})
	if commission is Dictionary:
		_apply_commission_season({"active": true, "commission": commission})
		var season_name := str((commission as Dictionary).get("season", "")).capitalize()
		if bool((commission as Dictionary).get("frost_active", false)):
			_hud.call(
				"set_tool_status",
				"%s — frost on the works; wall tops are thatched and construction is paused"
				% season_name
			)
		else:
			_hud.call(
				"set_tool_status",
				"%s — %s"
				% [season_name, str((commission as Dictionary).get("status_note", ""))]
			)
	_refresh_commission_panel()
	_hud.call("clear_error")


func _on_exit_commission_requested() -> void:
	if _bridge == null or not _bridge.has_method("end_commission"):
		_hud.call("show_error", "KeepBridge.end_commission() is unavailable.")
		return
	var result: Variant = _bridge.call("end_commission")
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call("show_error", "Exit failed: %s" % _dictionary_error(result))
		return
	_commission_active = false
	_winter_frost = false
	_apply_commission_season({"active": false})
	if _commission_panel != null:
		_commission_panel.call("refresh", {"active": false})
		_commission_panel.visible = false
	_hud.call("clear_error")
	_hud.call("set_mode_label", "Sandbox")
	_hud.call("set_tool_status", "Returned to the free-build sandbox")


func _text_input_focused() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return focused is LineEdit or focused is TextEdit


func _on_hud_tool_requested(tool: String) -> void:
	_terrain_tool = ""
	if _design_tool == null:
		return
	# View (Mode.NONE) must never leave a translucent build ghost or snap ring
	# standing on the meadow. Hide the preview root before switching; arming a
	# construction tool reveals it again through set_mode().
	_design_tool.visible = tool != "view"
	match tool:
		"wall":
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.WALL)
			_hud.call("set_tool_status", "Tool: Wall — drag LMB between two points")
		"tower":
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.TOWER)
			_hud.call("set_tool_status", "Tool: Round Tower — click LMB to place")
		"tower_d":
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.TOWER_D)
			_hud.call("set_tool_status", "Tool: D-Tower — click LMB to place")
		"tower_square":
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.TOWER_SQUARE)
			_hud.call("set_tool_status", "Tool: Square Tower — click LMB to place")
		"gatehouse":
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.GATEHOUSE)
			_hud.call("set_tool_status", "Tool: Gatehouse — click LMB to place")
		"ditch":
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.DITCH)
			_hud.call("set_tool_status", "Tool: Ditch — drag LMB across the approach")
		"keep":
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.KEEP)
			_hud.call("set_tool_status", "Tool: Keep — click LMB to place a great keep")
		"hall":
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.HALL)
			_hud.call("set_tool_status", "Tool: Hall — click LMB to place a pitched-roof range")
		_:
			_design_tool.call("set_mode", DESIGN_TOOL_SCRIPT.Mode.NONE)
			_hud.call("set_tool_status", "Tool: View — orbit around the site")


func _on_hud_style_requested(style_id: String) -> void:
	if _bridge == null or not _bridge.has_method("set_style"):
		_hud.call("show_error", "Cannot switch style: KeepBridge.set_style() is unavailable.")
		return
	var result: Variant = _bridge.call("set_style", style_id)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		_hud.call("show_error", "Style rejected: %s" % _dictionary_error(result))
		return
	# Rebuild the scene dictionary so the shader palette and historian line follow
	# the new active pack without changing the document.
	if _bridge.has_method("get_scene_snapshot"):
		var snapshot: Variant = _bridge.call("get_scene_snapshot")
		if snapshot is Dictionary:
			_apply_scene(snapshot as Dictionary, false, false)
	_hud.call("clear_error")
	_hud.call("set_tool_status", "Style: %s" % style_id)


func _on_hud_site_requested(site_id: String) -> void:
	if _bridge == null or not _bridge.has_method("load_site"):
		_hud.call("show_error", "Cannot switch sites: KeepBridge.load_site() is unavailable.")
		return
	var result: Variant = _bridge.call("load_site", site_id)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.load_site() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Site rejected: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, true, true)
	_refresh_agent_panel()
	_refresh_ghosts()
	_hud.call("set_mode_label", "Empty site — %s" % site_id)
	_hud.call("clear_error")
	_hud.call("set_tool_status", "Loaded empty site %s" % site_id)


func _on_hud_fix_requested(fix_json: String) -> void:
	if _bridge == null or not _bridge.has_method("apply_fix_json"):
		_hud.call("show_error", "Cannot fix: KeepBridge.apply_fix_json() is unavailable.")
		return
	var result: Variant = _bridge.call("apply_fix_json", fix_json)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.apply_fix_json() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Fix rejected: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, false, false)
	_hud.call("clear_error")
	_hud.call("set_tool_status", "Structural fix applied — Ctrl+Z to undo")


func _on_snap_feedback() -> void:
	if _audio != null:
		_audio.call("play_place_thud", 1.18)


func _on_wall_committed(
	start_m: Vector2,
	end_m: Vector2,
	height_m: float,
	thickness_m: float
) -> void:
	if _audio != null:
		_audio.call("play_place_thud", 1.0)
	var length := start_m.distance_to(end_m)
	print(
		"Keepwright: wall committed — %.1f m long, %.1f m high, %.1f m thick (start %s → end %s)" %
		[length, height_m, thickness_m, str(start_m), str(end_m)]
	)
	if _bridge == null or not _bridge.has_method("add_wall"):
		_hud.call(
			"set_tool_status",
			"Wall committed: %.1f m · H %.1f m · T %.1f m" % [length, height_m, thickness_m]
		)
		return
	var result: Variant = _bridge.call("add_wall", start_m, end_m, height_m, thickness_m)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.add_wall() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Wall rejected: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, false, false)
	_hud.call(
		"set_tool_status",
		"Wall added: %.1f m · H %.1f m · T %.1f m — Ctrl+Z to undo"
		% [length, height_m, thickness_m]
	)


func _on_tower_committed(center_m: Vector2, radius_m: float, height_m: float) -> void:
	if _audio != null:
		_audio.call("play_place_thud", 0.82)
	print(
		"Keepwright: tower committed — centre %s, radius %.1f m, height %.1f m" %
		[str(center_m), radius_m, height_m]
	)
	if _bridge == null or not _bridge.has_method("add_tower"):
		_hud.call(
			"set_tool_status",
			"Tower committed: r %.1f m · H %.1f m" % [radius_m, height_m]
		)
		return
	var result: Variant = _bridge.call("add_tower", center_m, radius_m, height_m)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.add_tower() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Tower rejected: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, false, false)
	_hud.call(
		"set_tool_status",
		"Tower added: r %.1f m · H %.1f m — Ctrl+Z to undo" % [radius_m, height_m]
	)


func _on_tower_shaped_committed(
	center_m: Vector2,
	radius_m: float,
	height_m: float,
	plan: String,
	orientation_deg: int
) -> void:
	if _audio != null:
		_audio.call("play_place_thud", 0.82)
	print(
		"Keepwright: %s tower committed — centre %s, radius %.1f m, height %.1f m"
		% [plan, str(center_m), radius_m, height_m]
	)
	if _bridge == null or not _bridge.has_method("add_tower_shaped"):
		_hud.call("set_tool_status", "%s tower committed: r %.1f m" % [plan, radius_m])
		return
	var result: Variant = _bridge.call(
		"add_tower_shaped", center_m, radius_m, height_m, plan, orientation_deg
	)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.add_tower_shaped() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Tower rejected: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, false, false)
	_hud.call("set_tool_status", "%s tower added — Ctrl+Z to undo" % plan)


func _on_gatehouse_committed(center_m: Vector2, orientation_deg: int) -> void:
	if _audio != null:
		_audio.call("play_place_thud", 0.95)
	print(
		"Keepwright: gatehouse committed — centre %s, orientation %d°"
		% [str(center_m), orientation_deg]
	)
	if _bridge == null or not _bridge.has_method("add_gatehouse"):
		_hud.call("set_tool_status", "Gatehouse committed at %s" % str(center_m))
		return
	var result: Variant = _bridge.call("add_gatehouse", center_m, orientation_deg)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.add_gatehouse() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call(
			"show_error", "Gatehouse rejected: %s" % str(data.get("error", "unknown error"))
		)
		return
	_apply_scene(data, false, false)
	_hud.call("set_tool_status", "Gatehouse added — Ctrl+Z to undo")


func _on_ditch_committed(start_m: Vector2, end_m: Vector2, width_m: float, depth_m: float) -> void:
	if _audio != null:
		_audio.call("play_place_thud", 0.70)
	var length := start_m.distance_to(end_m)
	print(
		"Keepwright: ditch committed — %.1f m long, %.1f m wide, %.1f m deep"
		% [length, width_m, depth_m]
	)
	if _bridge == null or not _bridge.has_method("add_ditch"):
		_hud.call("set_tool_status", "Ditch committed: %.1f m" % length)
		return
	var result: Variant = _bridge.call("add_ditch", start_m, end_m, width_m, depth_m)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.add_ditch() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Ditch rejected: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, false, false)
	_hud.call("set_tool_status", "Ditch added: %.1f m — Ctrl+Z to undo" % length)


func _on_keep_committed(center_m: Vector2, orientation_deg: int) -> void:
	if _audio != null:
		_audio.call("play_place_thud", 1.1)
	print(
		"Keepwright: keep committed — centre %s, orientation %d°"
		% [str(center_m), orientation_deg]
	)
	if _bridge == null or not _bridge.has_method("add_keep"):
		_hud.call("set_tool_status", "Keep committed at %s" % str(center_m))
		return
	var result: Variant = _bridge.call("add_keep", center_m, orientation_deg)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.add_keep() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Keep rejected: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, false, false)
	_hud.call("set_tool_status", "Keep added — Ctrl+Z to undo")


func _on_range_committed(center_m: Vector2, kind: String, orientation_deg: int) -> void:
	if _audio != null:
		_audio.call("play_place_thud", 0.92)
	print(
		"Keepwright: %s range committed — centre %s, orientation %d°"
		% [kind, str(center_m), orientation_deg]
	)
	if _bridge == null or not _bridge.has_method("add_range"):
		_hud.call("set_tool_status", "%s range committed at %s" % [kind, str(center_m)])
		return
	var result: Variant = _bridge.call("add_range", center_m, kind, orientation_deg)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.add_range() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Range rejected: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, false, false)
	_hud.call("set_tool_status", "%s range added — Ctrl+Z to undo" % kind)


func _on_undo_requested() -> void:
	if _bridge == null or not _bridge.has_method("undo_last"):
		_hud.call("show_error", "Cannot undo: KeepBridge.undo_last() is unavailable.")
		return
	var result: Variant = _bridge.call("undo_last")
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.undo_last() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if bool(data.get("undone", false)):
		_apply_scene(data, false, false)
		_hud.call("set_tool_status", str(data.get("summary", "Undid last edit")))
	else:
		_hud.call(
			"set_tool_status", "Undo refused: %s" % str(data.get("reason", "nothing to undo"))
		)


func _on_save_requested() -> void:
	if _bridge == null or not _bridge.has_method("save_castle_json"):
		_hud.call("show_error", "Cannot save: KeepBridge.save_castle_json() is unavailable.")
		return
	var result: Variant = _bridge.call("save_castle_json")
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.save_castle_json() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Save failed: %s" % str(data.get("error", "unknown error")))
		return

	var tmp_path := SAVE_PATH + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		_hud.call(
			"show_error",
			"Could not open %s for writing (error %d)."
			% [tmp_path, FileAccess.get_open_error()]
		)
		return
	var wrote := file.store_string(str(data.get("json", "")))
	var write_error := file.get_error()
	file.close()
	if not wrote or write_error != OK:
		_hud.call(
			"show_error",
			"Could not write %s (error %d)." % [tmp_path, write_error]
		)
		return

	# Replace the live save only after the temporary file is fully written, so a
	# crash or full disk cannot leave a truncated castle.keep.json behind.
	var rename_error := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp_path),
		ProjectSettings.globalize_path(SAVE_PATH)
	)
	if rename_error != OK:
		_hud.call(
			"show_error",
			"Could not replace %s (error %d)." % [SAVE_PATH, rename_error]
		)
		return
	_hud.call("clear_error")
	_hud.call("set_tool_status", "Saved castle.keep.json")


func _on_load_requested() -> void:
	if _bridge == null or not _bridge.has_method("load_castle_json"):
		_hud.call("show_error", "Cannot load: KeepBridge.load_castle_json() is unavailable.")
		return
	if not FileAccess.file_exists(SAVE_PATH):
		_hud.call("set_tool_status", "No save file yet")
		return

	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		_hud.call(
			"show_error",
			"Could not open %s for reading (error %d)."
			% [SAVE_PATH, FileAccess.get_open_error()]
		)
		return
	var json := file.get_as_text()
	file.close()

	var result: Variant = _bridge.call("load_castle_json", json)
	if not (result is Dictionary):
		_hud.call("show_error", "KeepBridge.load_castle_json() did not return a Dictionary.")
		return
	var data: Dictionary = result
	if not bool(data.get("ok", false)):
		_hud.call("show_error", "Load failed: %s" % str(data.get("error", "unknown error")))
		return
	_apply_scene(data, true, true)
	_refresh_agent_panel()
	_refresh_ghosts()
	_hud.call("clear_error")
	_hud.call("set_tool_status", "Loaded castle.keep.json")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if (
			_terrain_tool != ""
			and mouse.button_index == MOUSE_BUTTON_LEFT
			and mouse.pressed
		):
			_sculpt_at_screen_position(mouse.position)
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.ctrl_pressed and key.keycode == KEY_Z:
		_on_undo_requested()
		get_viewport().set_input_as_handled()
		return
	if key.ctrl_pressed or key.alt_pressed:
		return
	match key.keycode:
		KEY_P:
			if not _text_input_focused():
				_on_hud_photo_requested()
				get_viewport().set_input_as_handled()
		KEY_C:
			if not _text_input_focused():
				_on_hud_codex_requested()
				get_viewport().set_input_as_handled()
		KEY_F10:
			if not _text_input_focused():
				_toggle_settings()
				get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if _coplay_panel != null and _coplay_panel.visible:
				_close_coplay()
				get_viewport().set_input_as_handled()
			elif _settings_panel != null and _settings_panel.visible:
				_close_settings()
				get_viewport().set_input_as_handled()
			elif _photo_mode != null and _photo_mode.visible:
				_set_photo_mode(false)
				get_viewport().set_input_as_handled()
			elif _codex_panel != null and _codex_panel.visible:
				_close_codex()
				get_viewport().set_input_as_handled()
