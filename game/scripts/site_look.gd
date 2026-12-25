extends Resource
## Per-site look profile (plan item D1). One `.tres` per curated site lives in
## `res://sites/looks/<site_id>.tres`; main.gd reads it instead of branching on
## site ids. Defaults below are the neutral look an unprofiled site falls back
## to. `season_overrides` maps a season name to `{property: value}` pairs that
## replace the base values for that season only (see `resolved()`).
##
## Season-wide rules that every site shares (winter key energy, the fixed
## summer/autumn/winter key colours, autumn's lower sun, winter fog thinning)
## stay in main.gd; only what differs between sites lives here.

## What the look is going for, for whoever tunes it next.
@export_multiline var description := ""

## Terrain palette and slope thresholds (terrain.gdshader uniforms).
@export_group("Terrain")
@export var grass_tint := Color(1.0, 1.0, 1.0)
@export var rock_tint := Color(1.0, 1.0, 1.0)
@export var grass_lush := Color(0.24, 0.34, 0.16)
@export var grass_dry := Color(0.34, 0.35, 0.19)
@export var bedrock_color := Color(0.46, 0.46, 0.42)
@export var scree_color := Color(0.34, 0.29, 0.21)
@export var grass_slope_limit := 0.30
@export var scree_slope := 0.45
@export var bedrock_slope := 0.68
@export var shore_height := -1000.0
@export var wet_shore_band := 0.0
@export var lakebed_color := Color(0.29, 0.30, 0.26)
@export var damp_lake_island := false
@export var trakai_courtyard := false
## PBR set under res://assets/textures/pbr/ paved into the courtyard mask
## (albedo.jpg, normal.png, roughness.png). Empty keeps procedural gravel.
@export var courtyard_paving_set := ""

## Water plane height and tint (water.gdshader uniforms).
@export_group("Water")
@export var water_level := 0.0
@export var water_shallow := Color(0.16, 0.42, 0.40)
@export var water_deep := Color(0.05, 0.18, 0.23)
@export var water_foam := Color(0.84, 0.88, 0.84)
@export var sheltered_lake := false
@export var bohus_river := false
@export var trakai_lake := false

## Masonry uniforms: foot of the damp/moss course and the Baltic brick split.
@export_group("Masonry")
@export var wet_base_y := 6.0
@export var dual_brick_mode := false
## Wall stone texture set under res://assets/textures/pbr/ (albedo.jpg,
## normal/roughness/ao/height.png) and its grade. In dual_brick_mode it is the
## fieldstone base under the brick.
@export var wall_stone_set := "cc0_castle_wall_slates"
@export var wall_stone_tint := Color(0.64, 0.70, 0.78)
@export var wall_stone_desaturate := 0.34
@export var wall_stone_tile_scale := 0.24
## Round towers laid in brick above a stone base, by document name (Bohus's
## Röda Tornet), and the fraction of the drum height where the brick starts.
@export var brick_tower_names: PackedStringArray = PackedStringArray()
@export var brick_tower_from := 0.45
## Weathered lime render on roofed domestic ranges, so inner wings read as
## dwellings rather than more curtain. Coverage 0 keeps bare stone.
@export var range_render_cover := 0.0
@export var range_render_color := Color(0.80, 0.77, 0.70)

## Sun shadow rig (restored every frame by main._enforce_shadow_rig()).
@export_group("Shadows")
@export var shadow_max_distance := 220.0
@export var shadow_blur := 0.24
@export var shadow_normal_bias := 2.0
@export var shadow_split_1 := 0.08
@export var shadow_split_2 := 0.22
@export var shadow_split_3 := 0.50

## Sun position. `sun_elevation` >= 0 pins the elevation (degrees); otherwise
## the hour arc is scaled and clamped. Winter clamps again to its own range.
## `sun_azimuth_fixed` pins the azimuth instead of sweeping it with the hour.
@export_group("Sun")
@export var sun_elevation := -1.0
@export var sun_elevation_scale := 1.0
@export var sun_elevation_range := Vector2(0.0, 90.0)
@export var winter_sun_elevation_range := Vector2(13.0, 15.0)
@export var sun_azimuth_fixed := false
@export var sun_azimuth := 0.0
## Key energy, lerped from dawn/dusk to midday. Winter uses its own key.
@export var sun_energy_low := 2.45
@export var sun_energy_high := 2.75
## Spring key colour; alpha 0 keeps the graded hour colour.
@export var spring_sun_color := Color(0.0, 0.0, 0.0, 0.0)
## Pull the sky horizon toward this colour (weight 0 = off).
@export var horizon_tint := Color(0.0, 0.0, 0.0)
@export var horizon_tint_weight := 0.0

## Depth fog. The colour is the sky horizon lerped toward `fog_tint`.
@export_group("Fog")
@export var fog_tint := Color(0.0, 0.0, 0.0)
@export var fog_tint_weight := 0.0
## Skip the fog tint when the HDR panorama sky is active.
@export var fog_tint_skip_hdr := false
@export var fog_depth_begin := 135.0
@export var fog_depth_end := 760.0
@export var fog_density := 0.01
@export var volumetric_fog_density := 0.0005
## Localized Bohus river-valley FogVolumes.
@export var valley_mist := false

## Ambient fill and post. With `seasonal_ambient` the ambient colour comes from
## the shared season table and winter uses a fixed 0.20 energy; `ambient_color`
## (alpha > 0) overrides the colour either way.
@export_group("Ambient")
@export var seasonal_ambient := true
@export var ambient_color := Color(0.0, 0.0, 0.0, 0.0)
@export var ambient_energy_low := 0.24
@export var ambient_energy_high := 0.31
## -1 = the shared default (0.90 with the HDR sky, 0.85 without).
@export var ambient_sky_contribution := -1.0
@export var ssao_intensity := 2.15
@export var ssao_light_affect := 0.42
@export var sdfgi_energy := 1.55
@export var tonemap_exposure_low := 0.98
@export var tonemap_exposure_high := 1.02

@export_group("")
## { "winter": { "sun_elevation": 12.0, ... }, ... }
@export var season_overrides: Dictionary = {}


## A copy with this season's overrides applied. Unknown keys are an authoring
## error and are reported rather than silently ignored.
func resolved(season: String) -> Resource:
	var overrides: Dictionary = season_overrides.get(season, {})
	if overrides.is_empty():
		return self
	var look := duplicate()
	for key in overrides:
		if not (key in look):
			push_error("SiteLook %s: unknown override '%s' for %s." % [resource_path, key, season])
			continue
		look.set(key, overrides[key])
	return look
