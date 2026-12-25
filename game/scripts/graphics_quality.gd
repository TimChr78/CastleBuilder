extends RefCounted
## Graphics quality presets (Low / Medium / High / Ultra).
##
## Pure data plus `apply_global()` / `apply_environment()`, so main.gd only stores the active
## preset id and re-asserts it after site/season/time-of-day code rewrites
## the Environment. Ultra is the tuned look-dev reference (SDFGI bounce);
## lower presets trade GI, volumetrics, contact shadows, shadow resolution and
## internal render scale for frame time.
##
## Measured with tools/quality_bench.gd (RX 6600, 1600x900, GPU time): every
## effect costs only 0.1-0.6 ms; the frame is bound by per-pixel shading, so
## internal render scale is the main lever. FSR 1 (spatial) beats FSR 2 here:
## ~1.2 ms cheaper and no temporal ghosting on the construction animation.
## SDFGI is cheap in time (~0.4 ms) but holds ~370 MB of VRAM.

const PRESET_IDS: Array[String] = ["low", "medium", "high", "ultra"]
const DEFAULT_PRESET := "ultra"

const PRESETS := {
	"low": {
		"label": "Low",
		"sdfgi": false,
		"ssil": false,
		"volumetric_fog": false,
		"contact_shadows": false,
		"directional_shadow_size": 2048,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		"scaling_mode": Viewport.SCALING_3D_MODE_FSR,
		"scaling_scale": 0.67,
		# SDFGI-off fallback, tuned against Ultra by mean luminance (see
		# docs/GODOT_4_8_UPGRADE.md): full sky ambient at 4x energy plus
		# stronger ambient injection into the volumetric fog, which otherwise
		# loses the SDFGI light Godot injects into it.
		"gi_ambient_scale": 4.0,
		"ambient_sky_contribution": 1.0,
		"fog_ambient_inject": 1.0,
	},
	"medium": {
		"label": "Medium",
		"sdfgi": false,
		"ssil": false,
		"volumetric_fog": true,
		"contact_shadows": false,
		"directional_shadow_size": 4096,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		"scaling_mode": Viewport.SCALING_3D_MODE_FSR,
		"scaling_scale": 0.77,
		"gi_ambient_scale": 4.0,
		"ambient_sky_contribution": 1.0,
		"fog_ambient_inject": 1.0,
	},
	"high": {
		"label": "High",
		"sdfgi": false,
		"ssil": true,
		"volumetric_fog": true,
		"contact_shadows": true,
		"directional_shadow_size": 4096,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		"scaling_mode": Viewport.SCALING_3D_MODE_FSR,
		"scaling_scale": 0.80,
		"gi_ambient_scale": 4.0,
		"ambient_sky_contribution": 1.0,
		"fog_ambient_inject": 1.0,
	},
	"ultra": {
		"label": "Ultra",
		"sdfgi": true,
		"ssil": true,
		"volumetric_fog": true,
		"contact_shadows": true,
		"directional_shadow_size": 4096,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		"scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_scale": 1.0,
		# Reference look: keep the site's own sky contribution (-1 = untouched).
		"gi_ambient_scale": 1.0,
		"ambient_sky_contribution": -1.0,
		"fog_ambient_inject": 0.14,
	},
}


static func is_valid(preset_id: String) -> bool:
	return PRESETS.has(preset_id)


static func get_preset(preset_id: String) -> Dictionary:
	return PRESETS.get(preset_id, PRESETS[DEFAULT_PRESET])


static func get_label(preset_id: String) -> String:
	return String(get_preset(preset_id)["label"])


## Apply the renderer-global parts of a preset (shadow atlas, soft shadow
## filter, sun contact shadows, internal render scale). Environment toggles
## are applied by `apply_environment()` because site code rewrites them.
static func apply_global(preset_id: String, sun: DirectionalLight3D, viewport: Viewport) -> void:
	var p := get_preset(preset_id)
	RenderingServer.directional_shadow_atlas_set_size(int(p["directional_shadow_size"]), false)
	RenderingServer.directional_soft_shadow_filter_set_quality(int(p["soft_shadow_quality"]))
	if sun != null:
		# Godot 4.8 directional contact shadows: the project setting enables the
		# feature; the per-light switch is the runtime toggle.
		sun.shadow_contact_shadows_allow = bool(p["contact_shadows"])
	if viewport != null:
		viewport.scaling_3d_mode = int(p["scaling_mode"])
		viewport.scaling_3d_scale = float(p["scaling_scale"])


## Re-assert the preset's Environment toggles. Call after any code that sets
## the site/season/time-of-day look; `ambient_energy` is the value that code
## chose for the SDFGI-lit reference, scaled here when SDFGI is off.
static func apply_environment(preset_id: String, env: Environment, ambient_energy: float) -> void:
	if env == null:
		return
	var p := get_preset(preset_id)
	env.sdfgi_enabled = bool(p["sdfgi"])
	env.ssil_enabled = bool(p["ssil"])
	env.volumetric_fog_enabled = bool(p["volumetric_fog"])
	env.ambient_light_energy = ambient_energy * float(p["gi_ambient_scale"])
	if float(p["ambient_sky_contribution"]) >= 0.0:
		env.ambient_light_sky_contribution = float(p["ambient_sky_contribution"])
	env.volumetric_fog_ambient_inject = float(p["fog_ambient_inject"])


static func allows_volumetric_fog(preset_id: String) -> bool:
	return bool(get_preset(preset_id)["volumetric_fog"])
