extends SceneTree
## Dump every value the per-site look writes (sun, environment, shadow rig,
## terrain/water/masonry uniforms, valley mist) for each site x season x hour,
## one `key=value` line each. Diff two dumps to prove a look refactor is exact.
##
## Usage:
##   godot --headless --path game --script res://tools/look_dump.gd -- --out /abs/path/dump.txt

const SITES := ["m0a_promontory", "coastal_headland", "lake_island", "bohus_bagaholmen", "trakai_island"]
const SEASONS := ["summer", "autumn", "winter", "spring"]
const HOURS := [6.5, 9.0, 13.25, 16.2, 19.5]
const QUALITIES := ["ultra", "low"]

const SUN_PROPS := [
	"rotation_degrees", "light_color", "light_energy", "directional_shadow_mode",
	"directional_shadow_split_1", "directional_shadow_split_2", "directional_shadow_split_3",
	"directional_shadow_max_distance", "directional_shadow_fade_start", "shadow_bias",
	"shadow_normal_bias", "shadow_blur", "directional_shadow_pancake_size",
]
const ENV_PROPS := [
	"fog_light_color", "fog_light_energy", "fog_sun_scatter", "fog_depth_begin", "fog_depth_end",
	"fog_density", "fog_depth_curve", "fog_sky_affect", "ambient_light_color", "ambient_light_energy",
	"ambient_light_sky_contribution", "ssao_intensity", "ssao_light_affect", "sdfgi_energy",
	"sdfgi_enabled", "ssil_enabled", "tonemap_exposure", "glow_hdr_threshold", "glow_bloom",
	"volumetric_fog_enabled", "volumetric_fog_density", "volumetric_fog_albedo", "sky_rotation",
]
const MAIN_VARS := [
	"_site_shadow_max_distance", "_site_shadow_blur", "_site_shadow_normal_bias",
	"_site_shadow_split_1", "_site_shadow_split_2", "_site_shadow_split_3", "_water_level",
	"_reference_ambient_energy",
]


func _initialize() -> void:
	_run.call_deferred()


func _fmt(value: Variant) -> String:
	if value is float:
		return "%.6f" % value
	if value is Color:
		var c: Color = value
		return "(%.6f, %.6f, %.6f, %.6f)" % [c.r, c.g, c.b, c.a]
	if value is Vector3:
		var v: Vector3 = value
		return "(%.5f, %.5f, %.5f)" % [v.x, v.y, v.z]
	if value is Object:
		return (value as Object).get_class() if value != null else "null"
	return str(value)


func _dump_shader(lines: PackedStringArray, prefix: String, material: Variant) -> void:
	var shader_material := material as ShaderMaterial
	if shader_material == null or shader_material.shader == null:
		return
	for uniform in shader_material.shader.get_shader_uniform_list():
		var name: String = uniform["name"]
		lines.append("%s.%s=%s" % [prefix, name, _fmt(shader_material.get_shader_parameter(name))])


func _run() -> void:
	var out_path := ""
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--out" and i + 1 < args.size():
			out_path = args[i + 1]
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var lines := PackedStringArray()
	for quality in QUALITIES:
		main.call("_apply_graphics_quality", quality)
		for site in SITES:
			for season in SEASONS:
				for hour in HOURS:
					main.call("_apply_site_look", site)
					main.call("_apply_visual_season", season)
					main.call("_apply_sun_time", hour)
					var tag := "%s/%s/%s/%.2f" % [quality, site, season, hour]
					var sun: DirectionalLight3D = main.get("_sun")
					for prop in SUN_PROPS:
						lines.append("%s sun.%s=%s" % [tag, prop, _fmt(sun.get(prop))])
					var env: Environment = main.get("_environment")
					for prop in ENV_PROPS:
						lines.append("%s env.%s=%s" % [tag, prop, _fmt(env.get(prop))])
					for prop in MAIN_VARS:
						lines.append("%s main.%s=%s" % [tag, prop, _fmt(main.get(prop))])
					var water: Node3D = main.get("_water_instance")
					lines.append("%s water.position=%s" % [tag, _fmt(water.position)])
					var shader_lines := PackedStringArray()
					_dump_shader(shader_lines, "terrain", main.get("_terrain_material"))
					_dump_shader(shader_lines, "water", main.get("_water_material"))
					_dump_shader(shader_lines, "masonry", main.get("_masonry_material"))
					_dump_shader(shader_lines, "cutaway", main.get("_cutaway_material"))
					_dump_shader(shader_lines, "sky", main.get("_sky_shader_material"))
					for line in shader_lines:
						lines.append("%s %s" % [tag, line])
					var mist_nodes: Array = main.get("_valley_mist_nodes")
					for index in range(mist_nodes.size()):
						var volume: FogVolume = mist_nodes[index]
						var mist := volume.material as FogMaterial
						lines.append("%s mist%d=%s %s %s" % [
							tag, index, volume.visible, _fmt(mist.density), _fmt(mist.albedo)
						])
	var text := "\n".join(lines) + "\n"
	if out_path.is_empty():
		print(text)
	else:
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		print("look_dump: %d lines -> %s" % [lines.size(), out_path])
	quit(0)
