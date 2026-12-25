extends Node3D
## Track 4C — lush procedural MultiMesh environment props.
##
## The castle document owns the world; this node only decorates the terrain
## mesh that keep-core already handed us. It deterministically scatters the
## full Nordic woodland palette around the site with one seeded RNG per
## `site_id`, so every reload of a saved castle shows exactly the same trees,
## shrubs, boulders and heather tufts.
##
## Everything is generated in code: no textures, no imported meshes, no
## external assets. The public API is deliberately tiny:
##
##   rebuild(terrain_mesh, elements, site_id, water_level)
##   get_instance_counts()
##   get_grounding_mask_texture()
##   get_grounding_mask_bounds()
##
## Castle exclusion zones are padded 3.5 m around walls, towers, gatehouses,
## keeps, ranges and ditches so no tree ever grows through masonry while the
## woodland still presses close to the outer star bastions.

const EXCLUSION_PADDING := 3.5
const GROUNDING_MASK_ORIGIN := Vector2(-128.0, -128.0)
const GROUNDING_MASK_SPAN := 256.0
const GROUNDING_MASK_SIZE := 512
# The packed texture is sampled at 0.5 m. Rasterize broad fields on coarser
# grids to keep dense woodland and long curtain walls cheap to rebuild.
const GROUNDING_SOFT_SIZE := 80
const GROUNDING_FOOTPRINT_SIZE := 192
const GROUNDING_SOFT_TEXELS_PER_METRE := GROUNDING_SOFT_SIZE / GROUNDING_MASK_SPAN
const GROUNDING_FOOTPRINT_TEXELS_PER_METRE := GROUNDING_FOOTPRINT_SIZE / GROUNDING_MASK_SPAN
const GROUNDING_WALL_FALLOFF := 3.5

## Cleared glacis outside an intact fortress enceinte: no tree may stand within
## this distance of the outer rampart foot, and none inside the wards at all.
const FORTRESS_GLACIS := 10.0
## The 3D grass carpet hugs the masonry instead of respecting the fortress
## glacis, so Bohus's wards and courtyards are lushly carpeted. Only the actual
## wall/tower/keep footprints (plus this hair of padding) stay bare.
const GRASS_EXCLUSION_PADDING := 0.30
## 14,000 clumps x 9 blades + 1,400 flower clumps x 5 blades ≈ 133,000 blades.
const GRASS_CLUMP_TARGET := 14000
const FLOWER_CLUMP_TARGET := 1400
const GRASS_BLADES_PER_CLUMP := 9
const GRASS_BLADES_PER_FLOWER := 5

# Hexaquo-style continuous blade carpet. Phase 41: one instance is now a
# five-blade splayed micro-cluster (25 triangles) packed into a tight 0.26 m
# patch instead of a single ribbon, so tens of thousands of instances interlock
# into a genuinely plush, gap-free meadow instead of a sparse scatter.
const GRASS_BLADES_PER_CARPET_CLUSTER := 5
## Per-blade authored proportions inside one cluster: root height (m), root
## half-width (m), yaw around the cluster (degrees), root offset from the patch
## centre (m) and outward splay from vertical (degrees). One tall centre blade
## plus four staggered neighbours whose varied heights, widths and yaws overlap
## the next cluster, so the turf reads thick and velvety rather than tiled.
const GRASS_CLUSTER_HEIGHTS := [0.48, 0.44, 0.36, 0.38, 0.42]
const GRASS_CLUSTER_HALF_WIDTHS := [0.039, 0.036, 0.032, 0.034, 0.037]
const GRASS_CLUSTER_YAWS := [0.0, 72.0, 148.0, 225.0, 305.0]
const GRASS_CLUSTER_OFFSETS := [0.0, 0.09, 0.13, 0.12, 0.10]
const GRASS_CLUSTER_SPLAYS := [0.0, 14.0, 22.0, 16.0, 24.0]
## Blade cross-section: three root-to-tip rings (t, width as a fraction of the
## blade's own root half-width) plus a sealed point. Two quads and one tip
## triangle per blade keep the cluster at 25 triangles while the profile still
## tapers smoothly from a 6.4-7.8 cm root to a soft point.
const GRASS_BLADE_RING_T := [0.0, 0.40, 0.74]
const GRASS_BLADE_RING_WIDTH_SCALE := [1.0, 0.66, 0.32]
const GRASS_CHUNK_SIZE := 14.0
## 48 m covers the whole Headland plateau, its foreground slopes and the castle
## surrounds; the old 64 m disc merely spent blade budget out at the horizon.
const GRASS_CARPET_RADIUS := 60.0
## 32 clusters/m² x 5 blades = up to 160 real curved blades per square metre on
## the Headland; the hard cap then spreads 325,000 blades over the entire disc.
const GRASS_BLADE_DENSITY_COASTAL := 34.0
const GRASS_BLADE_DENSITY_DEFAULT := 26.0
const GRASS_BLADE_CAP_COASTAL := 65000
const GRASS_BLADE_CAP_DEFAULT := 44000
## Coarse 4 m bucket grid over the carpet disc. Bucketing the wall/tower
## exclusion shapes and tree trunks keeps the per-blade test to a couple of
## entries instead of every zone on the site.
const GRASS_CELL_SIZE := 4.0
const GRASS_CELL_SPAN := 64.0
const GRASS_CELL_RES := 32
## Baked 2 m bilinear drift field: the meadow's rise and fall in blade height
## becomes one lookup per blade instead of four trig calls.
const GRASS_DRIFT_STEP := 2.0
const GRASS_DRIFT_NODES := 61
## Headland footpath distance field: a 1 m grid over the path's own bounding box.
const GRASS_PATH_FIELD_X := -4.0
const GRASS_PATH_FIELD_Z := -7.0
const GRASS_PATH_FIELD_NX := 36
const GRASS_PATH_FIELD_NZ := 35

# Far-ground horizon ring: starts just inside the 240 m playable site border,
# overlaps the heightfield smoothly, and carries the eye out to 920 m where
# depth fog dissolves the rolling pine hills into the sky horizon. The inner
# rings also carry an organic +/-12 m radial FBM wobble so the shoreline never
# reads as a geometric circle cut around Bagaholmen.
const HORIZON_INNER_RADIUS := 114.0
const HORIZON_OUTER_RADIUS := 920.0
## Bagaholmen's playable island is only ~68 m across inside a 240 m tile, so the
## generic 114 m inner cut left a rounded-rectangle lake ringing the island in
## plan view. Its ring starts at 92 m and follows an organic FBM shoreline.
const BOHUS_HORIZON_INNER_RADIUS := 92.0
## Painterly far-meadow / forest-floor shader for the horizon plain. Loaded
## defensively so the ring still renders if the shader is missing.
const HORIZON_TERRAIN_SHADER_PATH := "res://shaders/horizon_terrain.gdshader"
# 192 segments keep the 68 m-wide river mouths readable all the way out to
# 920 m (the far ring spacing stays near 30 m), and 24 rings give the FBM
# ridges enough vertices to shade as real 3D relief from the plan view.
const HORIZON_SEGMENTS := 256
const HORIZON_RINGS := 44

const PINE_TRUNK := Color(0.28, 0.18, 0.10)
const PINE_TRUNK_LIGHT := Color(0.38, 0.25, 0.14)
# Authentic Nordic forest greens: deep enough to keep their weight under
# Forward+ ACES, never the pastel lime toy look of bright surface colours.
const PINE_DARK := Color(0.10, 0.21, 0.11)
const PINE_MID := Color(0.15, 0.29, 0.14)
const PINE_LIGHT := Color(0.22, 0.37, 0.18)

const BIRCH_BARK := Color(0.82, 0.80, 0.72)
const BIRCH_BARK_SHADE := Color(0.66, 0.64, 0.58)
const BIRCH_MARK := Color(0.28, 0.26, 0.24)
const BIRCH_LEAF_DARK := Color(0.24, 0.37, 0.15)
const BIRCH_LEAF_MID := Color(0.31, 0.44, 0.18)
const BIRCH_LEAF_GOLD := Color(0.39, 0.50, 0.21)

# Lush rounded Bohus broadleaf wood: oaks, alders and birches carpet the lower
# island slopes and the opposite riverbanks in real Bagaholmen. Each crown is
# five overlapping faceted lobes with a sunlit-top to shaded-bottom gradient.
const BROADLEAF_BARK := Color(0.29, 0.21, 0.14)
const BROADLEAF_BARK_LIGHT := Color(0.39, 0.30, 0.20)
const BROADLEAF_LEAF_BOTTOM := Color(0.11, 0.20, 0.09)
const BROADLEAF_LEAF_DARK := Color(0.16, 0.28, 0.12)
const BROADLEAF_LEAF_MID := Color(0.22, 0.36, 0.15)
const BROADLEAF_LEAF_SUN := Color(0.31, 0.45, 0.18)
const BROADLEAF_LEAF_HIGHLIGHT := Color(0.39, 0.52, 0.22)

# Weathered, moss-stained Nordic granite: mid-to-dark grey. Never chalk-white.
const GRANITE_DARK := Color(0.22, 0.23, 0.24)
const GRANITE_MID := Color(0.30, 0.31, 0.31)
const GRANITE_LIGHT := Color(0.37, 0.38, 0.37)
const GRANITE_MOSS := Color(0.24, 0.30, 0.21)

# Wall ivy sways more gently than tree crowns. Wall shrubs use a separate
# palette for their baked leaf tones.
const IVY_CARD_WIND := 0.03
# E3: summer ivy tint on a white base_tint (see _apply_season_tints).
const IVY_SUMMER_TINT := Vector3(0.15, 0.175, 0.21)
const SHRUB_LEAF_BOTTOM := Color(0.28, 0.40, 0.20)
const SHRUB_LEAF_TOP := Color(0.46, 0.62, 0.30)

# Meadow-green grass/heather blades: a deep shaded root rising to a sunlit
# olive-green tip. The old yellow-brown card colours read as scattered cubes.
const FOLIAGE_SHADER_PATH := "res://shaders/foliage.gdshader"
## Alpha-scissor botanical leaf-card shader used by the imported Blender trees.
## It owns the per-tree wind sway, colour spread and season uniforms, so every
## imported crown must use it instead of the procedural foliage fallback.
const FOLIAGE_CARD_SHADER_PATH := "res://shaders/foliage_card.gdshader"
const GRASS_SHADER_PATH := "res://shaders/grass_blade.gdshader"
const CLIFF_ROCK_SHADER_PATH := "res://shaders/cliff_rock.gdshader"
const CLIFF_MODEL_PATHS: Array[String] = [
	"res://assets/models/cliffs/cliff_0.glb",
	"res://assets/models/cliffs/cliff_1.glb",
	"res://assets/models/cliffs/cliff_2.glb",
	"res://assets/models/cliffs/cliff_3.glb",
	"res://assets/models/cliffs/cliff_4.glb",
]

# Poly Haven CC0 photogrammetry rock scans (E1). Index 0 (rock_09) also feeds
# the wall-base cobbles. Each scan is normalised to a ~1 m radius and decimated
# to ROCK_SCAN_MAX_TRIS before LODs are generated.
const ROCK_SCAN_PATHS: Array[String] = [
	"res://assets/models/rocks_cc0/rock_09/rock_09_1k.gltf",
	"res://assets/models/rocks_cc0/namaqualand_boulder_05/namaqualand_boulder_05_1k.gltf",
	"res://assets/models/rocks_cc0/namaqualand_boulder_04/namaqualand_boulder_04_1k.gltf",
	"res://assets/models/rocks_cc0/boulder_01/boulder_01_1k.gltf",
	"res://assets/models/rocks_cc0/rock_07/rock_07_1k.gltf",
]
# Per-scan linear albedo multiplier that maps each diffuse map's mean colour
# onto rock_09's, so all scans grade to the same charcoal granite. Measured
# from the 1k diffuse maps (mean linear RGB, rock_09 / scan).
const ROCK_SCAN_ALBEDO_FACTORS: Array[Vector3] = [
	Vector3(1.0, 1.0, 1.0),
	Vector3(0.224, 0.190, 0.157),
	Vector3(0.458, 0.508, 0.492),
	Vector3(0.493, 0.443, 0.332),
	Vector3(0.456, 0.418, 0.332),
]
const ROCK_SCAN_MAX_TRIS := 2000
# Dry, lichened granite. The scans' ARM roughness channels are not usable as
# shipped: rock_07 averages 0.30 and rock_09 0.51 (wet/polished captures), so
# under a low sun they read as crumpled foil. The scans take this constant
# instead, and the ARM map is used only for its red (ambient occlusion)
# channel, imported at 512 px (tools/apply_texture_import_presets.py).
const ROCK_SCAN_ROUGHNESS := 0.85

# Imported Blender branching tree variants (real-world authored height). Each
# species ships three deterministic silhouettes that are scattered evenly.
const PINE_TREE_PATHS: Array[String] = [
	"res://assets/models/trees/pine_0.glb",
	"res://assets/models/trees/pine_1.glb",
	"res://assets/models/trees/pine_2.glb",
]
const BIRCH_TREE_PATHS: Array[String] = [
	"res://assets/models/trees/birch_0.glb",
	"res://assets/models/trees/birch_1.glb",
	"res://assets/models/trees/birch_2.glb",
]
const BROADLEAF_TREE_PATHS: Array[String] = [
	"res://assets/models/trees/oak_0.glb",
	"res://assets/models/trees/oak_1.glb",
	"res://assets/models/trees/oak_2.glb",
]
# Botanical leaf-card textures painted for the imported crowns.
const PINE_CARD_TEXTURE := "res://assets/textures/foliage_pine_card.png"
const BIRCH_CARD_TEXTURE := "res://assets/textures/foliage_birch_card.png"
const BROADLEAF_CARD_TEXTURE := "res://assets/textures/foliage_broadleaf_card.png"
# Per-species card tuning: crisp cut-out and a gentle breeze amplitude.
const PINE_CARD_ALPHA_SCISSOR := 0.36
const PINE_CARD_WIND := 0.06
const BIRCH_CARD_ALPHA_SCISSOR := 0.34
const BIRCH_CARD_WIND := 0.10
const BROADLEAF_CARD_ALPHA_SCISSOR := 0.35
const BROADLEAF_CARD_WIND := 0.08
# The glTF trees are authored at real-world height (pine 12-14 m, oak 9-10 m,
# birch 8.5-10 m), so these multipliers calibrate them against the old
# procedural trees and the castle massing: grand, but never castle-dwarfing.
const PINE_MODEL_SCALE := 0.78
const BIRCH_MODEL_SCALE := 0.94
const BROADLEAF_MODEL_SCALE := 0.86

# Phase 38B lush tussock ramp: grounded moss shadow at the root, rich meadow
# green through the blade, and a sunlit warm olive-gold tip. A few blades also
# carry a drier bentgrass gold so one tussock mixes several natural hues.
const TUFT_BASE := Color(0.24, 0.34, 0.15)
const TUFT_MID := Color(0.46, 0.60, 0.26)
const TUFT_TIP := Color(0.76, 0.82, 0.44)
const TUFT_TIP_DRY := Color(0.84, 0.78, 0.42)
const TUFT_INNER_BLADES := 6
const TUFT_OUTER_BLADES := 8

var _counts: Dictionary = {
	"pines": 0, "birches": 0, "broadleaf": 0, "boulders": 0, "tufts": 0,
	"grass_blades": 0, "grass_clusters": 0, "grass_chunks": 0, "cliff_slabs": 0,
	"ivy": 0, "shrubs": 0,
	"wall_base_grass": 0, "wall_base_cobbles": 0, "root_tufts": 0
}
var _layer_nodes: Array[Node3D] = []
var _pine_mesh: ArrayMesh
var _birch_mesh: ArrayMesh
var _broadleaf_mesh: ArrayMesh
## Imported Blender GLB variants, loaded once and shared across every scatter
## instance. Empty when the assets are missing, in which case the procedural
## tree meshes above remain the fallback.
var _pine_meshes: Array[Mesh] = []
var _birch_meshes: Array[Mesh] = []
var _broadleaf_meshes: Array[Mesh] = []
## Shared leaf-card shader materials and species bark materials applied to the
## imported GLB surfaces (surface 0 = Bark, surface 1 = Foliage).
var _pine_card_mat: Material
var _birch_card_mat: Material
var _broadleaf_card_mat: Material
var _pine_bark_mat: StandardMaterial3D
var _birch_bark_mat: StandardMaterial3D
var _broadleaf_bark_mat: StandardMaterial3D
var _boulder_mesh: ArrayMesh
var _cc0_rock_material: StandardMaterial3D
## All loaded rock scans (E1) and their graded scan materials, same order as
## ROCK_SCAN_PATHS minus any that failed to load. _boulder_mesh is entry 0.
var _rock_scan_meshes: Array[ArrayMesh] = []
var _rock_scan_materials: Array[StandardMaterial3D] = []
var _rock_scan_factors: Array[Vector3] = []
var _tuft_mesh: ArrayMesh
var _grass_clump_mesh: ArrayMesh
var _grass_blade_mesh: ArrayMesh
var _flower_clump_mesh: ArrayMesh
var _ivy_patch_mesh: ArrayMesh
var _ivy_patch_meshes: Array[ArrayMesh] = []
var _shrub_mesh: ArrayMesh
var _cliff_slab_meshes: Array[ArrayMesh] = []
var _grass_material: Material
var _grass_carpet_material: Material
const GRASS_TUFT_TEX_PATH := "res://assets/textures/grass_tuft_card.png"
const TEXTURE_LOADER := preload("res://scripts/texture_loader.gd")
var _reduced_motion := false
## Live visual season shared with `main.gd` ("summer" default). Every scatter
## layer keeps its material reference so a season switch re-tints the whole
## diorama in place instead of rebuilding meshes.
var _season := "summer"
var _bohus_ice: MultiMeshInstance3D
var _ivy_season_material: Material
var _shrub_season_material: Material
var _cliff_season_material: Material
var _horizon_season_material: Material
## Phase 35B: dark cool pine-slate material for the distant coastal peninsulas
## that frame the Headland estuary. Owned here so a season switch can frost it.
var _peninsula_season_material: StandardMaterial3D
## Season-tinted StandardMaterial3D for the tree-root tufts and the mossy
## wall-foot cobbles: they sit outside the grass shader, so they carry their
## own live tint slot instead of being rebuilt on a season switch.
var _tuft_season_material: StandardMaterial3D
var _base_cobble_material: StandardMaterial3D
## World-space positions of every placed tree, bucketed into a 5 m grid so the
## grass carpet can find its wall-base and tree-base lush tufts cheaply.
var _tree_spots: Array[Vector2] = []
## Matching full 3D ground points (x, terrain height, z) for the tree-base
## grounding pass, so root tufts are seated on the real sampled turf.
var _tree_ground: Array[Vector3] = []
var _tree_grid: Dictionary = {}
var _grounding_mask_texture: ImageTexture
# Planar positions and radii of the instances placed during this rebuild.
var _canopy_stamps := PackedVector3Array()
var _cliff_stamps := PackedVector3Array()
## Painterly leaf/pine-bough textures handed in by `main.gd`. When absent the
## canopy material falls back to opaque vertex-coloured cards.
var _textures: Dictionary = {}


## Hand in the procedural texture set built by `main.gd` (`leaf_cluster` and
## `pine_bough`). Cached tree meshes are invalidated so the fluffy canopy
## material is rebuilt with the real alpha-cut leaf textures.
func set_textures(textures: Dictionary) -> void:
	_textures = textures.duplicate()
	_pine_mesh = null
	_birch_mesh = null
	_broadleaf_mesh = null
	_ivy_patch_mesh = null
	_ivy_patch_meshes.clear()
	_tree_shadow_proxies.clear()
	_shrub_mesh = null


## Reduced motion stills the 3D grass carpet: the shader wind drops to zero
## while every blade keeps its authored lean, so the meadow reads calm, not flat.
func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	if _grass_material is ShaderMaterial:
		(_grass_material as ShaderMaterial).set_shader_parameter(
			"wind_strength", 0.0 if enabled else 0.08
		)
	if _grass_carpet_material is ShaderMaterial:
		(_grass_carpet_material as ShaderMaterial).set_shader_parameter(
			"wind_strength", 0.0 if enabled else 0.08
		)
	# Still the imported leaf cards too: every species' card material shares the
	# same `wind_strength` uniform, so reduced motion calms the whole forest.
	_apply_card_wind(enabled)


## Push the authored breeze amplitude (or zero for reduced motion) into all
## shared leaf-card materials.
func _apply_card_wind(reduced: bool) -> void:
	var materials: Array = [
		[_pine_card_mat, PINE_CARD_WIND],
		[_birch_card_mat, BIRCH_CARD_WIND],
		[_broadleaf_card_mat, BROADLEAF_CARD_WIND],
		[_ivy_season_material, IVY_CARD_WIND],
	]
	for entry in materials:
		var material: Material = entry[0]
		if material is ShaderMaterial:
			(material as ShaderMaterial).set_shader_parameter(
				"wind_strength", 0.0 if reduced else float(entry[1])
			)


## Live visual season for every procedural layer. Updates the canopy, grass,
## ivy/shrub, cliff and horizon shader tints plus the snow/frost coverage in
## place; nothing is rebuilt, so switching seasons mid-orbit is instant.
func set_season(season_name: String) -> void:
	var season := season_name.to_lower()
	if not season in ["summer", "autumn", "winter", "spring"]:
		season = "summer"
	_season = season
	_capture_season_materials()
	_apply_season_tints()


## Rebuild every procedural layer for a new scene. Safe to call repeatedly.
func rebuild(
	terrain_mesh: ArrayMesh, elements: Array, site_id: String, water_level: float
) -> void:
	_clear()
	_counts = {
		"pines": 0, "birches": 0, "broadleaf": 0, "boulders": 0, "tufts": 0,
		"grass_blades": 0, "grass_clusters": 0, "grass_chunks": 0, "cliff_slabs": 0,
		"ivy": 0, "shrubs": 0,
		"wall_base_grass": 0, "wall_base_cobbles": 0, "root_tufts": 0,
		"coastal_scrub": 0, "tuft_clusters": 0, "tuft_drift": 0
	}
	_tree_spots.clear()
	_tree_ground.clear()
	_tree_grid.clear()
	_canopy_stamps.clear()
	_cliff_stamps.clear()
	_grounding_mask_texture = null

	if terrain_mesh == null or terrain_mesh.get_surface_count() == 0:
		return
	var arrays: Array = terrain_mesh.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_VERTEX:
		return
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		return

	# Terrain normals are baked by keep-core. If a caller supplies only
	# positions, treat the surface as gently rolling ground.
	var normals: PackedVector3Array = PackedVector3Array()
	if arrays.size() > Mesh.ARRAY_NORMAL:
		normals = arrays[Mesh.ARRAY_NORMAL]
	if normals.size() != verts.size():
		normals.resize(verts.size())
		for i in range(normals.size()):
			normals[i] = Vector3.UP
	# Some sites ship a normal buffer derived from a different height pass, so
	# a flat plateau can report 45-degree slopes. The heightfield is a regular
	# row-major grid, so derive slope normals straight from neighbouring
	# heights; this keeps trees on every site's real meadows and off cliffs.
	normals = _grid_normals(verts, normals)

	# Terrain ships indexed; the carpet walks real triangles (not vertex triples)
	# so blade density matches the rendered surface exactly.
	var indices := PackedInt32Array()
	if arrays.size() > Mesh.ARRAY_INDEX:
		indices = arrays[Mesh.ARRAY_INDEX]

	var zones: Array = _build_exclusion_zones(elements, site_id)
	var castle_centre: Variant = _castle_centre(elements)
	_ensure_meshes()

	var pine_rng := RandomNumberGenerator.new()
	pine_rng.seed = _site_seed(site_id) + 11
	var birch_rng := RandomNumberGenerator.new()
	birch_rng.seed = _site_seed(site_id) + 23
	var broadleaf_rng := RandomNumberGenerator.new()
	broadleaf_rng.seed = _site_seed(site_id) + 53
	var rock_rng := RandomNumberGenerator.new()
	rock_rng.seed = _site_seed(site_id) + 37
	var tuft_rng := RandomNumberGenerator.new()
	tuft_rng.seed = _site_seed(site_id) + 41
	var grass_rng := RandomNumberGenerator.new()
	grass_rng.seed = _site_seed(site_id) + 401
	var cliff_rng := RandomNumberGenerator.new()
	cliff_rng.seed = _site_seed(site_id) + 91

	_scatter_pines(verts, normals, zones, site_id, water_level, pine_rng)
	_scatter_birches(verts, normals, zones, site_id, water_level, birch_rng)
	_scatter_broadleaf(verts, normals, zones, site_id, water_level, broadleaf_rng)
	# Bucket the placed trees so the grass carpet can concentrate lush tufts at
	# their feet without an O(trees) scan per blade candidate.
	_build_tree_grid()
	# Trakai's paved yards sit within the rocky-shore band above the lake, so
	# they are cleared explicitly or boulders land on the cobbles.
	_scatter_boulders(
		verts, normals, zones + _paved_yard_zones(site_id), site_id, water_level, rock_rng
	)
	# Phase 40B: the chunked full-geometry grass carpet replaces the old sparse
	# tuft layer across all sites so the meadow reads as one continuous lush
	# grass cover without leftover bristle clusters.
	# Phase 36B: the headland gains a dense wild coastal scrub/bracken/gorse
	# carpet around the foreground mounds, ditch slopes and castle approaches.
	if site_id == "coastal_headland":
		var scrub_rng := RandomNumberGenerator.new()
		scrub_rng.seed = _site_seed(site_id) + 173
		_scatter_coastal_scrub(
			verts, normals, zones, castle_centre, water_level, scrub_rng
		)
	_scatter_grass_carpet(
		verts, normals, _build_grass_exclusion_zones(elements, site_id), site_id, water_level,
		grass_rng, indices
	)
	# True 3D fractured granite slabs replace the stair-stepped heightfield rim
	# around Bohus's crag, the coastal headland and the lake island.
	if site_id in ["bohus_bagaholmen", "coastal_headland", "lake_island", "trakai_island"]:
		_scatter_cliff_outcrops(
			verts, normals, _build_cliff_exclusion_zones(elements), site_id, water_level, cliff_rng
		)

	# Tiny Glade wall dressing: climbing ivy clings to the lower outer faces of
	# every curtain wall and round tower while flowering mossy shrubs nestle
	# along wall feet, tower corners and rocky cliff rims, hiding the seam where
	# stone meets turf.
	var wall_green_rng := RandomNumberGenerator.new()
	wall_green_rng.seed = _site_seed(site_id) + 113
	_scatter_wall_ivy_and_shrubs(elements, terrain_mesh, site_id, wall_green_rng)

	# Keep low heath outside the ramparts while allowing it onto the
	# exposed glacis where the separate tree exclusion is wider.
	if site_id == "bohus_bagaholmen":
		var heath_rng := RandomNumberGenerator.new()
		heath_rng.seed = _site_seed(site_id) + 149
		var heath_zones := _build_exclusion_zones(elements)
		var hull := _fortress_hull(elements)
		if hull.size() >= 3:
			heath_zones.append({"type": "polygon", "points": hull, "r": 0.0})
		_scatter_bohus_heath(verts, normals, heath_zones, water_level, heath_rng)
		_scatter_bohus_ice(verts, water_level)
	elif site_id == "trakai_island":
		var reed_rng := RandomNumberGenerator.new()
		reed_rng.seed = _site_seed(site_id) + 197
		_scatter_trakai_reeds(verts, normals, water_level, reed_rng)

	# Phase 12C grounding: break the hard 90-degree wall-to-turf and
	# trunk-to-turf seams with dense living clumps instead of a crisp line.
	var grounding_rng := RandomNumberGenerator.new()
	grounding_rng.seed = _site_seed(site_id) + 137
	_scatter_wall_base_grounding(verts, elements, site_id, grounding_rng)
	_scatter_gatehouse_flagstones(verts, elements, castle_centre, grounding_rng)
	_scatter_tree_root_tufts(site_id, grounding_rng)

	var terrain_centre := Vector2.ZERO
	for vertex in verts:
		terrain_centre += Vector2(vertex.x, vertex.z)
	if not verts.is_empty():
		terrain_centre /= float(verts.size())
	# coastal_headland deliberately gets NO horizon ring: a green sheet sticking
	# out of an ocean headland reads as a flat cardboard cut-out. The 2.2 km
	# ocean plane + depth fog already carry the sea to a seamless horizon.
	# Loop 15B: scatter a few low, misty distant coastal headlands instead so
	# the sea horizon is never an empty flat strip.
	if site_id != "coastal_headland":
		var horizon_points := _build_horizon_ring(site_id, water_level, terrain_centre)
		_scatter_horizon_trees(site_id, water_level, terrain_centre, horizon_points)
	else:
		_build_coastal_distant_isles(water_level)
		# Staggered coastal ridges frame the sea behind the castle.
		_build_coastal_peninsulas(water_level)

	# Split map-wide MultiMeshes into spatial cells so frustum culling and
	# mesh LOD selection work per cell instead of per whole island.
	_cellify_layers()
	_split_tree_shadows()

	# Adopt the current live season on every freshly built layer, so a rebuild
	# (site switch, edit) never snaps back to plain summer.
	_capture_season_materials()
	_apply_season_tints()
	_bake_grounding_mask(elements)


## RGB stores masonry contact, canopy density, and cliff contact in world XZ.
func get_grounding_mask_texture() -> Texture2D:
	return _grounding_mask_texture


func get_grounding_mask_bounds() -> Vector4:
	return Vector4(GROUNDING_MASK_ORIGIN.x, GROUNDING_MASK_ORIGIN.y, GROUNDING_MASK_SPAN, 1.0)


func _record_canopy(spot: Vector3, tree_scale: float) -> void:
	var radius := clampf(5.0 * tree_scale, 3.8, 6.0)
	_canopy_stamps.append(Vector3(spot.x, spot.z, radius))


func _bake_grounding_mask(elements: Array) -> void:
	# Canopy and scree are broad gradients. Rasterize those first, then let
	# Image interpolate them natively before adding the finer masonry footprints.
	var image := Image.create_empty(GROUNDING_SOFT_SIZE, GROUNDING_SOFT_SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 1.0))
	var soft_pixels := image.get_data()
	for stamp in _canopy_stamps:
		_stamp_grounding_disc(soft_pixels, stamp, 1)
	for stamp in _cliff_stamps:
		_stamp_grounding_disc(soft_pixels, stamp, 2)
	image.set_data(GROUNDING_SOFT_SIZE, GROUNDING_SOFT_SIZE, false, Image.FORMAT_RGBA8, soft_pixels)
	image.resize(GROUNDING_FOOTPRINT_SIZE, GROUNDING_FOOTPRINT_SIZE, Image.INTERPOLATE_BILINEAR)
	var pixels := image.get_data()
	for entry in elements:
		if entry is Dictionary:
			_stamp_grounding_footprint(pixels, entry)
	image.set_data(GROUNDING_FOOTPRINT_SIZE, GROUNDING_FOOTPRINT_SIZE, false, Image.FORMAT_RGBA8, pixels)
	image.resize(GROUNDING_MASK_SIZE, GROUNDING_MASK_SIZE, Image.INTERPOLATE_BILINEAR)
	_grounding_mask_texture = ImageTexture.create_from_image(image)


func _grounding_pixel(point: Vector2, pixels_per_metre: float) -> Vector2:
	# An integer pixel coordinate represents the centre of its texel.
	return (point - GROUNDING_MASK_ORIGIN) * pixels_per_metre - Vector2(0.5, 0.5)


func _grounding_stamp_rect(centre: Vector2, reach: Vector2, size: int) -> Rect2i:
	var low := Vector2i((centre - reach).ceil())
	var high := Vector2i((centre + reach).floor()) + Vector2i.ONE
	return Rect2i(low, high - low).intersection(Rect2i(0, 0, size, size))


func _stamp_grounding_disc(pixels: PackedByteArray, stamp: Vector3, channel: int) -> void:
	var cx := (stamp.x - GROUNDING_MASK_ORIGIN.x) * GROUNDING_SOFT_TEXELS_PER_METRE - 0.5
	var cy := (stamp.y - GROUNDING_MASK_ORIGIN.y) * GROUNDING_SOFT_TEXELS_PER_METRE - 0.5
	var radius := stamp.z * GROUNDING_SOFT_TEXELS_PER_METRE
	var left := maxi(0, ceili(cx - radius))
	var right := mini(GROUNDING_SOFT_SIZE, floori(cx + radius) + 1)
	var top := maxi(0, ceili(cy - radius))
	var bottom := mini(GROUNDING_SOFT_SIZE, floori(cy + radius) + 1)
	var inverse_radius_sq := 1.0 / (radius * radius)
	var additive := channel == 1
	for y in range(top, bottom):
		var dy := y - cy
		var row_dist := 1.0 - dy * dy * inverse_radius_sq
		var index := (y * GROUNDING_SOFT_SIZE + left) * 4 + channel
		for x in range(left, right):
			var dx := x - cx
			var falloff := row_dist - dx * dx * inverse_radius_sq
			if falloff > 0.0:
				var weight := int(255.0 * falloff * falloff + 0.5)
				if additive:
					pixels[index] = mini(255, pixels[index] + weight)
				else:
					pixels[index] = maxi(pixels[index], weight)
			index += 4


func _stamp_grounding_footprint(pixels: PackedByteArray, element: Dictionary) -> void:
	var kind := str(element.get("kind", ""))
	var centre: Variant = _element_centre(element)
	var axis := Vector2.RIGHT.rotated(deg_to_rad(float(element.get("orientation_deg", 0.0))))
	var half_size := Vector2.ZERO
	var radius := 0.0
	var half_disc := false
	match kind:
		"wall":
			var start: Variant = element.get("start")
			var end: Variant = element.get("end")
			if not (start is Vector2 and end is Vector2):
				return
			var edge: Vector2 = end - start
			var length_m := edge.length()
			if length_m > 0.0:
				axis = edge / length_m
			half_size = Vector2(length_m, float(element.get("thickness", 1.0))) * 0.5
		"keep", "range":
			if element.get("center") is Vector3:
				var point: Vector3 = element["center"]
				centre = Vector2(point.x, point.z)
			var width := float(element.get("width", element.get("width_m", 12.0)))
			if kind == "keep":
				var depth := float(element.get("depth", element.get("depth_m", 10.0)))
				half_size = Vector2(width, depth) * 0.5
			else:
				var length_m := float(element.get("length", element.get("length_m", 18.0)))
				half_size = Vector2(length_m, width) * 0.5
		"tower", "round_tower", "gatehouse":
			radius = _element_radius(element)
			match str(element.get("plan", "round")):
				"square":
					half_size = Vector2.ONE * radius
					radius = 0.0
				"d_shaped":
					half_disc = true
		_:
			return
	if centre == null:
		return

	var pixel := _grounding_pixel(centre, GROUNDING_FOOTPRINT_TEXELS_PER_METRE)
	var side := Vector2(-axis.y, axis.x)
	half_size *= GROUNDING_FOOTPRINT_TEXELS_PER_METRE
	radius *= GROUNDING_FOOTPRINT_TEXELS_PER_METRE
	var fade := GROUNDING_WALL_FALLOFF * GROUNDING_FOOTPRINT_TEXELS_PER_METRE
	var padded_half := half_size + Vector2.ONE * fade
	var reach := axis.abs() * padded_half.x + side.abs() * padded_half.y
	if radius > 0.0:
		reach = Vector2.ONE * (radius + fade)
	var rect := _grounding_stamp_rect(pixel, reach, GROUNDING_FOOTPRINT_SIZE)
	var end := rect.end
	var inverse_fade := 1.0 / fade
	var fade_sq := fade * fade
	var max_radius_sq := (radius + fade) * (radius + fade)
	var axis_x := axis.x
	var axis_y := axis.y
	var half_x := half_size.x
	var half_y := half_size.y
	for y in range(rect.position.y, end.y):
		var dy := y - pixel.y
		var low := rect.position.x
		var high := end.x
		var u_offset := dy * axis_y
		var v_offset := dy * axis_x
		if radius == 0.0:
			# Clip each scanline to the padded oriented footprint so long
			# diagonal curtain walls visit only their immediate surroundings.
			if absf(axis_x) > 0.001:
				var middle := pixel.x - u_offset / axis_x
				var extent := padded_half.x / absf(axis_x)
				low = maxi(low, ceili(middle - extent))
				high = mini(high, floori(middle + extent) + 1)
			if absf(axis_y) > 0.001:
				var middle := pixel.x + v_offset / axis_y
				var extent := padded_half.y / absf(axis_y)
				low = maxi(low, ceili(middle - extent))
				high = mini(high, floori(middle + extent) + 1)
		var index := (y * GROUNDING_FOOTPRINT_SIZE + low) * 4
		for x in range(low, high):
			if pixels[index] == 255:
				index += 4
				continue
			var dx := x - pixel.x
			var distance := 0.0
			if radius > 0.0 and (not half_disc or dx * axis_x + u_offset >= 0.0):
				var distance_sq := dx * dx + dy * dy
				if distance_sq >= max_radius_sq:
					index += 4
					continue
				distance = maxf(sqrt(distance_sq) - radius, 0.0)
			else:
				var u := dx * axis_x + u_offset
				var v := v_offset - dx * axis_y
				var gap_u := maxf(absf(u) - half_x, 0.0)
				var gap_v := maxf(absf(v) - half_y, 0.0)
				if half_disc:
					# Closest point on the flat gorge wall.
					gap_v = maxf(absf(v) - radius, 0.0)
				var distance_sq := gap_u * gap_u + gap_v * gap_v
				if distance_sq >= fade_sq:
					index += 4
					continue
				distance = sqrt(distance_sq)
			var t := 1.0 - distance * inverse_fade
			var weight := int(255.0 * t * t * (3.0 - 2.0 * t) + 0.5)
			pixels[index] = maxi(pixels[index], weight)
			index += 4


## Instance counts for HUDs and tests: { "pines", "birches", "broadleaf",
## "boulders", "tufts", "grass_blades", "grass_chunks", "cliff_slabs", "ivy",
## "shrubs" }.
func get_instance_counts() -> Dictionary:
	return _counts.duplicate()


# ---------------------------------------------------------------------------
# Scattering
# ---------------------------------------------------------------------------

## Recompute surface normals from the regular heightfield grid. Returns the
## caller's normals untouched when the vertex buffer is not a square grid.
func _grid_normals(
	verts: PackedVector3Array, fallback: PackedVector3Array
) -> PackedVector3Array:
	var side := int(round(sqrt(float(verts.size()))))
	if side < 3 or side * side != verts.size():
		return fallback
	var computed := PackedVector3Array()
	computed.resize(verts.size())
	for row in range(side):
		var row_base := row * side
		var prev_row := maxi(row - 1, 0) * side
		var next_row := mini(row + 1, side - 1) * side
		for col in range(side):
			var left: Vector3 = verts[row_base + maxi(col - 1, 0)]
			var right: Vector3 = verts[row_base + mini(col + 1, side - 1)]
			var back: Vector3 = verts[prev_row + col]
			var front: Vector3 = verts[next_row + col]
			var dx := right.x - left.x
			var dz := front.z - back.z
			var normal := Vector3.UP
			if absf(dx) > 1e-6 and absf(dz) > 1e-6:
				normal = Vector3(
					-(right.y - left.y) / dx,
					1.0,
					-(front.y - back.y) / dz
				).normalized()
			computed[row_base + col] = normal
	return computed

func _scatter_pines(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	site_id: String,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	var target := _pine_target(site_id)
	var min_normal_y := 0.44 if site_id == "bohus_bagaholmen" else 0.52
	# Each tree mesh carries its own bark + leaf-card surface materials, so the
	# layers must not override them. GLB variants scatter evenly across three
	# MultiMesh layers; the procedural mesh is only the missing-asset fallback.
	var layers := _create_tree_layers("Pines", _pine_meshes, _pine_mesh, target)
	var counters := PackedInt32Array()
	counters.resize(layers.size())
	var placed := 0
	var attempts := target * 90
	for _i in range(attempts):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_normal_y or _on_bohus_front_crag(site_id, ground, normal):
			continue
		if ground.y < water_level + 1.0:
			continue
		# Coastal headland: keep the whole tree line back off the sculpted sea
		# cliffs (low elevation OR steep rim) so the grey coastal rock along the
		# right shore is clearly visible instead of hidden behind foreground
		# pines.
		if site_id == "coastal_headland":
			var rim_slope := (
				sqrt(normal.x * normal.x + normal.z * normal.z)
				/ maxf(normal.y, 0.08)
			)
			if ground.y < water_level + 5.2 or rim_slope > 0.24:
				continue
		var spot := _jitter_position(rng, ground, 1.5)
		if not _tree_site_accept(spot, zones, site_id):
			continue
		# Natural clumping: broad noise decides whether this patch is a dense
		# stand or open meadow, so trees form drifts instead of rim rows.
		var density := _clump_density(spot, site_id, 0.0)
		if site_id == "coastal_headland":
			# Phase 44B: low-frequency woodland clumps gather the pines into
			# natural coastal groves with open sunlit heath glades between them.
			var clump_n := sin(spot.x * 0.09 + 1.2) * cos(spot.z * 0.085 - 0.7)
			density *= clampf(0.30 + 1.05 * clump_n, 0.0, 1.0)
		if rng.randf() > density:
			continue
		if site_id == "bohus_bagaholmen" and not _edge_feather_accept(spot, rng):
			continue
		_tree_spots.append(Vector2(spot.x, spot.z))
		_tree_ground.append(spot)
		# Calibrated against the old procedural pines so the real branching
		# silhouettes tower over the meadow without dwarfing the castle.
		var age := _tree_age_scale(rng, 0.94, 1.32)
		# Phase 44B: coastal woodland groves mix saplings and tall sentinels.
		if site_id == "coastal_headland":
			age = _tree_age_scale(rng, 0.86, 1.16)
		age.x *= PINE_MODEL_SCALE
		if not _put_tree(layers, counters, spot, age, rng, 0.045):
			continue
		placed += 1
	_finish_tree_layers(layers, counters)
	_counts["pines"] = placed


func _scatter_birches(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	site_id: String,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	var target := _birch_target(site_id)
	var min_normal_y := 0.50 if site_id == "bohus_bagaholmen" else 0.56
	var layers := _create_tree_layers("Birches", _birch_meshes, _birch_mesh, target)
	var counters := PackedInt32Array()
	counters.resize(layers.size())
	var placed := 0
	for _i in range(target * 80):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_normal_y or _on_bohus_front_crag(site_id, ground, normal):
			continue
		if ground.y < water_level + 1.0:
			continue
		# Coastal headland: birches must also stand back from the sea-cliff rim
		# so the sculpted grey rock stays exposed along the shore.
		if site_id == "coastal_headland":
			var rim_slope := (
				sqrt(normal.x * normal.x + normal.z * normal.z)
				/ maxf(normal.y, 0.08)
			)
			if ground.y < water_level + 5.2 or rim_slope > 0.24:
				continue
		# Birches favour riverbanks and sunny island terraces near the water;
		# only occasional birches climb into the pine-dominated uplands.
		var height_above := ground.y - water_level
		if height_above > 10.0:
			var upland_skip := clampf((height_above - 10.0) / 16.0, 0.0, 0.85)
			if rng.randf() < upland_skip:
				continue
		var spot := _jitter_position(rng, ground, 1.6)
		if not _tree_site_accept(spot, zones, site_id):
			continue
		var density := _clump_density(spot, site_id, 1.7)
		if site_id == "coastal_headland":
			# Phase 44B: birches follow the same coastal woodland clump field so
			# groves share edges and glades stay open.
			var clump_n := sin(spot.x * 0.09 + 1.2) * cos(spot.z * 0.085 - 0.7)
			density *= clampf(0.30 + 1.05 * clump_n, 0.0, 1.0)
		if rng.randf() > density:
			continue
		if site_id == "bohus_bagaholmen" and not _edge_feather_accept(spot, rng):
			continue
		_tree_spots.append(Vector2(spot.x, spot.z))
		_tree_ground.append(spot)
		var age := _tree_age_scale(rng, 0.86, 1.32)
		if site_id == "coastal_headland":
			age = _tree_age_scale(rng, 0.80, 1.15)
		age.x *= BIRCH_MODEL_SCALE
		if not _put_tree(layers, counters, spot, age, rng, 0.06):
			continue
		placed += 1
	_finish_tree_layers(layers, counters)
	_counts["birches"] = placed


## Rounded deciduous canopy wood. Real Bagaholmen is cradled by oaks, alders
## and birches on the lower island slopes and across every opposite riverbank,
## so these favour the damp low ground near the water and fill the full 240 m
## heightfield rather than only the castle terraces.
func _scatter_broadleaf(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	site_id: String,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	var target := _broadleaf_target(site_id)
	var min_normal_y := 0.46 if site_id == "bohus_bagaholmen" else 0.54
	var layers := _create_tree_layers(
		"Broadleaf", _broadleaf_meshes, _broadleaf_mesh, target
	)
	var counters := PackedInt32Array()
	counters.resize(layers.size())
	var placed := 0
	for _i in range(target * 90):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_normal_y or _on_bohus_front_crag(site_id, ground, normal):
			continue
		if ground.y < water_level + 1.0:
			continue
		# Coastal headland: hold the broadleaf wood back from the sea-cliff rim
		# so the rocky headland shore reads unmistakably.
		if site_id == "coastal_headland":
			var rim_slope := (
				sqrt(normal.x * normal.x + normal.z * normal.z)
				/ maxf(normal.y, 0.08)
			)
			if ground.y < water_level + 5.2 or rim_slope > 0.24:
				continue
		# Low riverbanks and terraces carry the deepest broadleaf wood; the
		# higher slopes thin out into the conifers without ever emptying.
		var height_above := ground.y - water_level
		if height_above > 18.0:
			var upland_skip := clampf((height_above - 18.0) / 16.0, 0.0, 0.85)
			if rng.randf() < upland_skip:
				continue
		var spot := _jitter_position(rng, ground, 1.7)
		if not _tree_site_accept(spot, zones, site_id):
			continue
		var density := _clump_density(spot, site_id, 2.3)
		if site_id == "coastal_headland":
			# Phase 44B: broadleaf joins the same clumped coastal woodland.
			var clump_n := sin(spot.x * 0.09 + 1.2) * cos(spot.z * 0.085 - 0.7)
			density *= clampf(0.30 + 1.05 * clump_n, 0.0, 1.0)
		if rng.randf() > density:
			continue
		if site_id == "bohus_bagaholmen" and not _edge_feather_accept(spot, rng):
			continue
		_tree_spots.append(Vector2(spot.x, spot.z))
		_tree_ground.append(spot)
		var age := _tree_age_scale(rng, 0.86, 1.45)
		# Coastal shrubs and windswept broadleaf stay low and gnarled.
		if site_id == "coastal_headland":
			age = _tree_age_scale(rng, 0.80, 1.15)
			age.x *= rng.randf_range(0.62, 0.92)
		age.x *= BROADLEAF_MODEL_SCALE
		if not _put_tree(layers, counters, spot, age, rng, 0.07):
			continue
		placed += 1
	_finish_tree_layers(layers, counters)
	_counts["broadleaf"] = placed


func _scatter_boulders(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	site_id: String,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	var target := _boulder_target(site_id)
	var bohus := site_id == "bohus_bagaholmen"
	var coastal := site_id == "coastal_headland"
	# E1: every CC0 scan, each with its own graded photogrammetry material.
	var rocks := _create_rock_set("Boulders", null, target, true)
	var placed := 0
	for _i in range(target * 40):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		var steep_cliff_base := normal.y > 0.42 and normal.y < 0.78
		# On Bohus, allow dark boulders right down to the shallow waterline
		# (+0.15 m) so wet granite rocks anchor the island edge into the river.
		var min_boulder_y := water_level + (0.15 if bohus else 0.75)
		if ground.y < min_boulder_y:
			continue
		var rocky_shore := ground.y < water_level + 3.5
		if not steep_cliff_base and not rocky_shore:
			continue
		# Coastal headland: pale granite chips scattered across the flat green
		# lawn read as litter. Only real coastal rock is kept — a steep cliff
		# face, or the near-shore band where sea-washed rock genuinely lies.
		if coastal:
			var coastal_cliff := normal.y < 0.88
			var coastal_shore := ground.y < water_level + 4.5
			if not coastal_cliff and not coastal_shore:
				continue
		var spot := _jitter_position(rng, ground, 1.2)
		# Phase 32B: break the ruler-straight headland coastline. Coastal rocks
		# drift up to 2.2 m along the contour (perpendicular to the seaward
		# slope direction) so the rock line jitters in and out instead of
		# threading a neat bead row along one tide mark.
		if coastal:
			var down2 := Vector2(normal.x, normal.z)
			if down2.length_squared() < 1e-6:
				down2 = Vector2(1.0, 0.0)
			down2 = down2.normalized()
			var across2 := Vector2(-down2.y, down2.x)
			var sway := rng.randf_range(-2.2, 2.2)
			var shift := across2 * sway
			if _is_excluded(Vector2(spot.x + shift.x, spot.z + shift.y), zones):
				continue
			# Follow the terrain gradient so the nudged rock still sits on turf.
			spot = Vector3(
				spot.x + shift.x,
				spot.y - (
					shift.x * normal.x + shift.y * normal.z
				) / maxf(normal.y, 0.25),
				spot.z + shift.y
			)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		# Boulder fields gather in clusters along the crag waterline rather
		# than dusting every slope evenly.
		if rocky_shore and rng.randf() > _clump_density(spot, site_id, 3.1):
			continue
		# Power-law sizes: mostly modest rocks with the odd big erratic.
		var scale := _rock_size(rng, 0.65, 2.6, 1.6)
		if rocky_shore:
			# Keep shoreline rocks bedded: oversized chips read as a pasted
			# boulder stack on the shore.
			scale *= rng.randf_range(0.78, 1.00)
		var bed := Vector2(0.26, 0.40)
		if bohus:
			# Phase 32B: the surviving Bagaholmen outcrops are massive craggy
			# granite shoulders that grow out of the bedrock, never flat plates.
			scale *= rng.randf_range(1.45, 1.85)
			bed = Vector2(0.22, 0.30)
		elif coastal:
			# Sea-washed rocks vary in mass and sit deeper.
			scale *= rng.randf_range(0.70, 1.80)
			bed = Vector2(0.30, 0.42)
		var tint := Color(
			rng.randf_range(0.82, 1.08),
			rng.randf_range(0.82, 1.08),
			rng.randf_range(0.82, 1.08)
		)
		if bohus or rocky_shore:
			# Phase 33B: weathered Nordic granite grey. Warm/mauve instance
			# tints (r > g, the old rose-white granite drift) read as pink
			# beach pebbles scattered on the turf. Every shoreline chip is now
			# clamped into a cool grey band, and a tint that drifted warmer
			# than green is neutralised the same way.
			var granite := Color(0.36, 0.38, 0.40).lerp(
				Color(0.46, 0.48, 0.47), rng.randf()
			)
			tint = Color(
				granite.r * rng.randf_range(0.97, 1.03),
				granite.g * rng.randf_range(0.97, 1.03),
				granite.b * rng.randf_range(0.97, 1.03)
			)
			if tint.r > tint.g + 0.04:
				tint = Color(granite.g - 0.02, granite.g, granite.b)
		# Coastal headland boulders wear dark sea-washed slate-grey, not the
		# pale pink-white granite tint that read as beach pebbles on turf.
		if coastal:
			tint = Color(tint.r * 0.70, tint.g * 0.73, tint.b * 0.76)
		# Shore rocks gather a couple of smaller satellites; inland rocks
		# occasionally get one, so they read as small groups, not a grid.
		var satellites := rng.randi_range(0, 2) if rocky_shore else (1 if rng.randf() < 0.3 else 0)
		placed += _place_rock_cluster(
			rocks, spot, normal, scale, mini(satellites, target - placed - 1), bed, tint, rng,
			zones, water_level + 0.1
		)
	rocks.finish()
	_counts["boulders"] = placed


func _scatter_tufts(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	castle_centre: Variant,
	site_id: String,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	var target := _tuft_target(site_id)
	var mmi := _create_layer("Tufts", _tuft_mesh, _make_tuft_material(), target, false)
	var mm := mmi.multimesh
	var placed := 0
	# Phase 37B: the headland meadow is built from genuine clumped drifts, not a
	# uniform sprinkle, so it takes a dedicated placement pass.
	if site_id == "coastal_headland":
		placed = _place_coastal_tufts(
			verts, normals, zones, castle_centre, water_level, rng, mm, target
		)
		mm.visible_instance_count = placed
		_counts["tufts"] = placed
		return
	# Phase 38B: every other site now also gathers its tufts into overlapping
	# meadow drifts with cohesive per-patch hues instead of a uniform sprinkle of
	# single tufts. ~78% packs into seeded drift patches, the rest frays the rims.
	var centre := Vector2.ZERO
	var anchored := castle_centre is Vector2
	if anchored:
		centre = castle_centre
	var reach := _tuft_reach(site_id)
	var min_r := 5.0 if anchored else 0.0
	var max_r := reach if anchored else 1000000.0
	var drift_centres := _pick_coastal_centres(
		verts, normals, zones, centre, water_level, rng, 56, min_r, max_r, 0.0, 3.0, 0.80
	)
	if drift_centres.is_empty():
		# Defensive retry without the separation rule so a small island still
		# gets its meadow instead of no tufts at all.
		drift_centres = _pick_coastal_centres(
			verts, normals, zones, centre, water_level, rng, 56, min_r, max_r, 0.0, 0.0, 0.80
		)
	var drift_budget := int(round(float(target) * 0.78))
	var patch_total := drift_centres.size()
	# Every drift gets its radius and hue up front so the fringe pass can always
	# read them, even when the budget fills before the last patch is reached.
	for entry: Dictionary in drift_centres:
		entry["radius"] = rng.randf_range(2.0, 3.4)
		entry["hue"] = _tuft_patch_hue(rng)
	for pi in range(patch_total):
		if placed >= drift_budget:
			break
		var entry: Dictionary = drift_centres[pi]
		var base: Vector3 = entry["ground"]
		var normal: Vector3 = entry["normal"]
		var patch_radius: float = entry["radius"]
		var patch_hue: Color = entry["hue"]
		var remaining := patch_total - pi
		var share := int(round(float(drift_budget - placed) / float(maxi(remaining, 1))))
		var want := clampi(share + rng.randi_range(-3, 3), 16, 30)
		want = mini(want, drift_budget - placed)
		var made := 0
		for _a in range(want * 20):
			if made >= want:
				break
			# Uniform disc sampling keeps the tussocks overlapping shoulder to
			# shoulder inside one soft drift instead of dotted evenly apart.
			var angle := rng.randf_range(0.0, TAU)
			var offset_r := patch_radius * sqrt(rng.randf())
			var local := Vector2(cos(angle), sin(angle)) * offset_r
			var spot := Vector3(
				base.x + local.x,
				base.y - (local.x * normal.x + local.y * normal.z) / maxf(normal.y, 0.35),
				base.z + local.y
			)
			var planar := Vector2(spot.x, spot.z)
			if _is_excluded(planar, zones):
				continue
			if anchored and planar.distance_to(centre) > reach:
				continue
			# Thin the grass directly under tree trunks so canopies never hide it.
			if _near_tree(planar, 1.3) and rng.randf() < 0.70:
				continue
			# Bury the blade roots 6 cm so no tussock floats off a slope.
			mm.set_instance_transform(
				placed,
				_tuft_transform(
					spot - Vector3(0.0, 0.06, 0.0),
					rng.randf_range(0.60, 1.00),
					rng.randf_range(0.55, 0.95),
					rng,
					0.14
				)
			)
			mm.set_instance_color(placed, _tuft_jittered_hue(patch_hue, rng))
			placed += 1
			made += 1
	_counts["tuft_clusters"] = placed
	# The remaining ~22% frays each drift rim so the patches dissolve softly into
	# the surrounding turf instead of ending in a crisp disc edge.
	var fringe_budget := target - placed
	var fringe_placed := 0
	if not drift_centres.is_empty():
		for _i in range(fringe_budget * 24):
			if fringe_placed >= fringe_budget:
				break
			var anchor: Dictionary = drift_centres[rng.randi_range(0, drift_centres.size() - 1)]
			var anchor_base: Vector3 = anchor["ground"]
			var anchor_normal: Vector3 = anchor["normal"]
			var anchor_radius: float = anchor["radius"]
			var anchor_hue: Color = anchor["hue"]
			var f_angle := rng.randf_range(0.0, TAU)
			var f_r := rng.randf_range(anchor_radius * 0.85, anchor_radius * 1.45)
			var f_local := Vector2(cos(f_angle), sin(f_angle)) * f_r
			var f_spot := Vector3(
				anchor_base.x + f_local.x,
				anchor_base.y
				- (f_local.x * anchor_normal.x + f_local.y * anchor_normal.z)
				/ maxf(anchor_normal.y, 0.35),
				anchor_base.z + f_local.y
			)
			var f_planar := Vector2(f_spot.x, f_spot.z)
			if _is_excluded(f_planar, zones):
				continue
			if anchored and f_planar.distance_to(centre) > reach:
				continue
			mm.set_instance_transform(
				placed,
				_tuft_transform(
					f_spot - Vector3(0.0, 0.06, 0.0),
					rng.randf_range(0.50, 0.78),
					rng.randf_range(0.45, 0.72),
					rng,
					0.12
				)
			)
			mm.set_instance_color(placed, _tuft_jittered_hue(anchor_hue, rng))
			placed += 1
			fringe_placed += 1
	_counts["tuft_drift"] = fringe_placed
	mm.visible_instance_count = placed
	_counts["tufts"] = placed


## Phase 38B: the headland foreground is now a continuous carpet of overlapping
## meadow drifts rather than a sparse sprinkle of tussocks. 65% of the 3600-tuft
## budget packs into ~75 seeded drift patches (2.2-4.2 m radii, 24-40 overlapping
## tussocks each) banking around the castle walls, hugging the plateau and
## flanking the worn sandy footpath at >2.3 m centreline clearance. Each patch
## carries one cohesive hue multiplier, so adjacent drifts shift between lush
## emerald, sun-warmed golden bentgrass and coastal sage-heather. The remaining
## 35% frays softly around the 22 coastal scrub thickets and the drift rims so
## the meadow melts into turf instead of ending in crisp discs.
func _place_coastal_tufts(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	castle_centre: Variant,
	water_level: float,
	rng: RandomNumberGenerator,
	mm: MultiMesh,
	target: int
) -> int:
	if verts.is_empty() or normals.size() != verts.size():
		return 0
	var centre := Vector2.ZERO
	if castle_centre is Vector2:
		centre = castle_centre
	# 75 drift cores sit only 4 m apart, so their 2.2-4.2 m radii overlap into
	# long continuous meadow banks with natural glades between the groups.
	var drifts := _pick_coastal_centres(
		verts, normals, zones, centre, water_level, rng, 75, 6.0, 62.0, 2.3, 4.0, 0.80
	)
	if drifts.is_empty():
		# Defensive retry without the separation rule before giving up.
		drifts = _pick_coastal_centres(
			verts, normals, zones, centre, water_level, rng, 75, 6.0, 62.0, 2.3, 0.0, 0.80
		)
	if drifts.is_empty():
		_counts["tuft_clusters"] = 0
		_counts["tuft_drift"] = 0
		return 0
	var placed := 0
	var drift_budget := int(round(float(target) * 0.65))
	var patch_total := drifts.size()
	# Radius and hue are assigned up front so the fringe pass can always read them
	# even when the drift budget fills before the final patch is reached.
	for entry: Dictionary in drifts:
		entry["radius"] = rng.randf_range(2.2, 4.2)
		entry["hue"] = _tuft_patch_hue(rng)
	for pi in range(patch_total):
		if placed >= drift_budget:
			break
		var entry: Dictionary = drifts[pi]
		var base: Vector3 = entry["ground"]
		var normal: Vector3 = entry["normal"]
		var patch_radius: float = entry["radius"]
		var patch_hue: Color = entry["hue"]
		# Spread the remaining budget evenly, then jitter the tally so no two
		# drifts hold the same tussock count.
		var remaining := patch_total - pi
		var share := int(round(float(drift_budget - placed) / float(maxi(remaining, 1))))
		var want := clampi(share + rng.randi_range(-4, 4), 24, 40)
		want = mini(want, drift_budget - placed)
		var made := 0
		for _a in range(want * 18):
			if made >= want:
				break
			# Uniform disc sampling packs the tussocks shoulder to shoulder, so
			# a drift reads as one lush stand rather than dotted specimens.
			var angle := rng.randf_range(0.0, TAU)
			var offset_r := patch_radius * sqrt(rng.randf())
			var local := Vector2(cos(angle), sin(angle)) * offset_r
			var spot := Vector3(
				base.x + local.x,
				base.y - (local.x * normal.x + local.y * normal.z) / maxf(normal.y, 0.35),
				base.z + local.y
			)
			var planar := Vector2(spot.x, spot.z)
			if _is_excluded(planar, zones):
				continue
			if _coastal_footpath_distance(planar) < 2.3:
				continue
			# Thin the grass directly under tree trunks so canopies stay clean.
			if _near_tree(planar, 1.4) and rng.randf() < 0.72:
				continue
			# Broad, slightly squat cushions with the onshore gust leaning every
			# tussock off vertical a little.
			mm.set_instance_transform(
				placed,
				_tuft_transform(
					spot - Vector3(0.0, 0.06, 0.0),
					rng.randf_range(0.85, 1.45),
					rng.randf_range(0.75, 1.35),
					rng,
					0.20
				)
			)
			mm.set_instance_color(placed, _tuft_jittered_hue(patch_hue, rng))
			placed += 1
			made += 1
	_counts["tuft_clusters"] = placed
	var loose_budget := target - placed
	if loose_budget <= 0:
		_counts["tuft_drift"] = 0
		return placed
	# 60% of the fray hugs the 22 wild coastal scrub thickets and 40% dissolves
	# the drift rims, so patches transition organically into the open turf.
	var thickets := _coastal_thicket_centres(verts, normals, zones, centre, water_level)
	var loose_placed := 0
	for _i in range(loose_budget * 40):
		if loose_placed >= loose_budget:
			break
		var anchor_base: Vector3
		var anchor_normal: Vector3
		var l_r: float
		var hue: Color
		if not thickets.is_empty() and rng.randf() < 0.60:
			var anchor: Dictionary = thickets[rng.randi_range(0, thickets.size() - 1)]
			anchor_base = anchor["ground"]
			anchor_normal = anchor["normal"]
			l_r = sqrt(rng.randf_range(2.4 * 2.4, 5.8 * 5.8))
			hue = _tuft_patch_hue(rng)
		else:
			var drift: Dictionary = drifts[rng.randi_range(0, drifts.size() - 1)]
			anchor_base = drift["ground"]
			anchor_normal = drift["normal"]
			var drift_radius: float = drift["radius"]
			l_r = rng.randf_range(drift_radius * 0.80, drift_radius * 1.40)
			hue = drift["hue"]
		var l_angle := rng.randf_range(0.0, TAU)
		var l_local := Vector2(cos(l_angle), sin(l_angle)) * l_r
		var l_spot := Vector3(
			anchor_base.x + l_local.x,
			anchor_base.y
			- (l_local.x * anchor_normal.x + l_local.y * anchor_normal.z)
			/ maxf(anchor_normal.y, 0.35),
			anchor_base.z + l_local.y
		)
		var l_planar := Vector2(l_spot.x, l_spot.z)
		if _is_excluded(l_planar, zones):
			continue
		if _coastal_footpath_distance(l_planar) < 2.3:
			continue
		mm.set_instance_transform(
			placed,
			_tuft_transform(
				l_spot - Vector3(0.0, 0.06, 0.0),
				rng.randf_range(0.65, 1.15),
				rng.randf_range(0.60, 1.05),
				rng,
				0.16
			)
		)
		mm.set_instance_color(placed, _tuft_jittered_hue(hue, rng))
		placed += 1
		loose_placed += 1
	_counts["tuft_drift"] = loose_placed
	return placed


## Phase 37B: deterministic seeded cluster-centre sampler shared by the coastal
## scrub thickets and the grass drifts. Picks `want` terrain vertices that sit on
## walkable ground, stay clear of the castle exclusion zones and the winding
## gatehouse footpath, and keep at least `min_separation` metres apart, so the
## returned centres scatter as discrete thickets rather than an even grid.
func _pick_coastal_centres(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	centre: Vector2,
	water_level: float,
	rng: RandomNumberGenerator,
	want: int,
	min_radius: float,
	max_radius: float,
	path_clearance: float,
	min_separation: float,
	min_slope: float
) -> Array:
	var centres: Array = []
	if want <= 0 or verts.is_empty() or normals.size() != verts.size():
		return centres
	var sep_sq := min_separation * min_separation
	for _i in range(want * 260):
		if centres.size() >= want:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_slope:
			continue
		if ground.y < water_level + 1.2:
			continue
		var planar := Vector2(ground.x, ground.z)
		var dist := planar.distance_to(centre)
		if dist < min_radius or dist > max_radius:
			continue
		if path_clearance > 0.0 and _coastal_footpath_distance(planar) < path_clearance:
			continue
		if _is_excluded(planar, zones):
			continue
		var crowded := false
		for other in centres:
			var other_ground: Vector3 = other["ground"]
			if planar.distance_squared_to(Vector2(other_ground.x, other_ground.z)) < sep_sq:
				crowded = true
				break
		if crowded:
			continue
		centres.append({"ground": ground, "normal": normal})
	return centres


## Phase 37B: the 22 wild coastal scrub thicket roots. A fixed derived seed keeps
## this list identical no matter which scatter pass asks for it, so the loose
## grass drifts always hug the same thicket margins the bushes actually fill.
func _coastal_thicket_centres(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	centre: Vector2,
	water_level: float
) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = _site_seed("coastal_headland") + 173
	return _pick_coastal_centres(
		verts, normals, zones, centre, water_level, rng, 22, 9.0, 56.0, 3.2, 6.5, 0.58
	)


## Phase 36B: planar distance from `point` to the winding headland gatehouse
## footpath centreline. The path runs from the castle forecourt (4, 0) out to
## the meadow gate (26, 18), bowed by a sine so it reads as a natural desire
## line. Sampled densely because callers only need an approximate clearance.
func _coastal_footpath_distance(point: Vector2) -> float:
	var a := Vector2(4.0, 0.0)
	var b := Vector2(26.0, 18.0)
	var best := INF
	var steps := 48
	for i in range(steps + 1):
		var u := float(i) / float(steps)
		var centre := a.lerp(b, u)
		centre.y += sin(u * 4.2) * 2.4
		best = minf(best, point.distance_squared_to(centre))
	return sqrt(best)


## Phase 36B/37B: dense wild coastal scrub across the headland. Low
## bracken/gorse/heather cushions gather into 22 genuine thickets around the
## foreground mounds, ditch slopes and castle approaches so the open Welsh lawn
## never reads as mown parkland or an even polka-dot dusting. Shadow casting is
## off so the bushes cannot pepper the turf with heavy black blotches, and the
## winding gatehouse footpath stays clear.
func _scatter_coastal_scrub(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	castle_centre: Variant,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	if verts.is_empty() or normals.size() != verts.size() or _shrub_mesh == null:
		return
	var centre := Vector2.ZERO
	if castle_centre is Vector2:
		centre = castle_centre
	# Phase 37B: 22 genuine thicket roots replace the even 240-bush dusting that
	# read as polka dots. Every root sits 9-56 m out from the castle, outside the
	# wall exclusion zones and 3.2 m off the winding gatehouse footpath.
	var thickets := _coastal_thicket_centres(verts, normals, zones, centre, water_level)
	if thickets.is_empty():
		_counts["coastal_scrub"] = 0
		return
	var max_per_thicket := 19
	var target := thickets.size() * max_per_thicket
	var mm := _create_layer("CoastalScrub", _shrub_mesh, null, target, false).multimesh
	var gorse_olive := Color(0.86, 0.98, 0.72)
	var golden_bracken := Color(1.18, 1.06, 0.64)
	var heather_green := Color(0.78, 0.92, 0.68)
	var placed := 0
	for index in range(thickets.size()):
		var entry: Dictionary = thickets[index]
		var base: Vector3 = entry["ground"]
		var normal: Vector3 = entry["normal"]
		var tall_thicket := index % 3 == 0
		var want := rng.randi_range(13, max_per_thicket)
		var made := 0
		for _a in range(want * 16):
			if made >= want:
				break
			# 0.3-2.6 m from the root: bushes overlap into one solid mass, with
			# no gap wide enough to read as separate dots.
			var angle := rng.randf_range(0.0, TAU)
			var offset_r := rng.randf_range(0.3, 2.6)
			var local := Vector2(cos(angle), sin(angle)) * offset_r
			var spot := Vector3(
				base.x + local.x,
				base.y - (local.x * normal.x + local.y * normal.z) / maxf(normal.y, 0.30),
				base.z + local.y
			)
			var planar := Vector2(spot.x, spot.z)
			if _is_excluded(planar, zones):
				continue
			var path_distance := _coastal_footpath_distance(planar)
			if path_distance < 2.4:
				continue
			# Taller bramble and gorse rise out of the low coastal cushions.
			var width := rng.randf_range(0.75, 1.85)
			var height_roll := rng.randf()
			var height := lerpf(0.75, 1.85, height_roll) * 0.70
			if tall_thicket and path_distance >= 4.5 and _coastal_gatehouse_view_clear(planar):
				height = lerpf(1.15, 2.15, height_roll)
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
			basis = basis.scaled(Vector3(
				width * rng.randf_range(0.88, 1.16),
				height,
				width * rng.randf_range(0.88, 1.16)
			))
			mm.set_instance_transform(
				placed, Transform3D(basis, spot - Vector3(0.0, 0.08, 0.0))
			)
			# Three-way coastal palette: deep gorse-olive, warm golden bracken and
			# dark heather-green, softly blended so no two neighbours match.
			var roll := rng.randf()
			var tint: Color
			if roll < 0.44:
				tint = gorse_olive.lerp(golden_bracken, rng.randf() * 0.32)
			elif roll < 0.78:
				tint = golden_bracken.lerp(gorse_olive, rng.randf() * 0.55)
			else:
				tint = heather_green.lerp(gorse_olive, rng.randf() * 0.50)
			var shade := rng.randf_range(0.90, 1.14)
			mm.set_instance_color(
				placed, Color(tint.r * shade, tint.g * shade, tint.b * shade)
			)
			placed += 1
			made += 1
	mm.visible_instance_count = placed
	_counts["coastal_scrub"] = placed


## Hexaquo-style continuous grass carpet: each instance is a five-blade splayed
## micro-cluster (25 triangles) placed 32k-65k times per site over every walkable
## triangle of the terrain mesh, grouped into 14 m x 14 m MultiMesh chunks. Cluster
## samples are drawn with uniform barycentric coordinates inside the real terrain
## triangles (sunk 3 cm so no root floats), so the up-close Headland meadow is
## genuine wind-swept geometry with zero bare turf between tufts: 325,000 curved
## blades on the Headland and 160,000 elsewhere. The density is scaled down across
## the whole carpet disc when a site's walkable area would blow the hard cap, so
## the entire meadow stays covered instead of the cap filling only the first
## triangles in mesh order.
func _scatter_grass_carpet(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	site_id: String,
	water_level: float,
	rng: RandomNumberGenerator,
	indices: PackedInt32Array = PackedInt32Array()
) -> void:
	_counts["grass_blades"] = 0
	_counts["grass_clusters"] = 0
	_counts["grass_chunks"] = 0
	if _grass_blade_mesh == null or verts.size() < 3 or normals.size() != verts.size():
		return
	var material := _make_grass_carpet_material()
	var coastal := site_id == "coastal_headland"
	if material is ShaderMaterial:
		material.set_shader_parameter("coastal_heath", coastal)
	var bohus := site_id == "bohus_bagaholmen"
	var density := GRASS_BLADE_DENSITY_COASTAL if coastal else GRASS_BLADE_DENSITY_DEFAULT
	var cap := GRASS_BLADE_CAP_COASTAL if coastal else GRASS_BLADE_CAP_DEFAULT
	# Phase 43C: Bohus's south-east wedge is a gently tilted rubble apron, so its
	# grass-carpet slope gate drops to 0.56 and the height gate to +0.75 m above
	# the water. It used to stay bare brown-grey while the plateau above it was
	# lush turf.
	var slope_min := 0.70 if coastal else 0.72
	if bohus:
		slope_min = 0.56
	var radius_sq := GRASS_CARPET_RADIUS * GRASS_CARPET_RADIUS
	var min_height := water_level + (0.75 if bohus else 0.55)
	var indexed := not indices.is_empty()
	var tri_total := (
		int(indices.size() / 3) if indexed else int(verts.size() / 3)
	)
	if tri_total <= 0:
		return

	# Chunk buckets: 14 m cells (64 slots per axis) offset so one packed int is
	# the entire chunk key, and the inner loop never builds a Vector2i.
	var chunk_span := int(ceil(GRASS_CARPET_RADIUS * 2.0 / GRASS_CHUNK_SIZE)) + 2
	var inv_chunk := 1.0 / GRASS_CHUNK_SIZE
	var chunk_slots := (chunk_span * 2 + 9) * 64
	var inv_cell := 1.0 / GRASS_CELL_SIZE
	var max_cell := GRASS_CELL_RES - 1
	# Bucketed membrane data: packed circle/segment tables plus one small index
	# list per 4 m cell, so a blade near masonry tests two or three shapes with
	# no string lookups, no Dictionaries and no allocations at all.
	var zone_grid := _build_grass_zone_cells(zones)
	var cells_seg: Array = zone_grid["cells_seg"]
	var cells_circ: Array = zone_grid["cells_circ"]
	var seg_data: PackedFloat32Array = zone_grid["seg"]
	var circ_data: PackedFloat32Array = zone_grid["circ"]
	var tree_cells := _build_grass_tree_cells()

	# Pass 1: keep only walkable, unbuilt meadow triangles and measure their
	# real area, bucketed per 14 m chunk so each MultiMesh is sized once.
	var tri_a := PackedInt32Array()
	var tri_b := PackedInt32Array()
	var tri_c := PackedInt32Array()
	var tri_area := PackedFloat32Array()
	var tri_normals := PackedVector3Array()
	tri_a.resize(tri_total)
	tri_b.resize(tri_total)
	tri_c.resize(tri_total)
	tri_area.resize(tri_total)
	tri_normals.resize(tri_total)
	# Non-indexed terrain still walks the same loop: synthesise the index list
	# once so the hot path below has no per-triangle branch.
	if not indexed:
		indices = PackedInt32Array()
		indices.resize(verts.size())
		for i in range(verts.size()):
			indices[i] = i
		tri_total = int(indices.size() / 3)
	var walkable := 0
	var total_area := 0.0
	var cull := GRASS_CARPET_RADIUS + 2.0
	var chunk_area: Dictionary = {}
	for t in range(tri_total):
		var o := t * 3
		var a := indices[o]
		var b := indices[o + 1]
		var c := indices[o + 2]
		# The heightfield is a dense regular grid, so one vertex is enough to
		# throw away most of the 240 m tile without reading the other two.
		var v0 := verts[a]
		if absf(v0.x) > cull or absf(v0.z) > cull:
			continue
		var v1 := verts[b]
		var v2 := verts[c]
		if (v0.y + v1.y + v2.y) * 0.3333 < min_height:
			continue
		var cx := (v0.x + v1.x + v2.x) * 0.3333
		var cz := (v0.z + v1.z + v2.z) * 0.3333
		if cx * cx + cz * cz > radius_sq:
			continue
		# Scalar cross product gives both the area and the true surface slope in
		# one shot, so no normal reads are needed to reject cliff faces.
		var e1x := v1.x - v0.x
		var e1y := v1.y - v0.y
		var e1z := v1.z - v0.z
		var e2x := v2.x - v0.x
		var e2y := v2.y - v0.y
		var e2z := v2.z - v0.z
		var nx := e1y * e2z - e1z * e2y
		var ny := e1z * e2x - e1x * e2z
		var nz := e1x * e2y - e1y * e2x
		var length := sqrt(nx * nx + ny * ny + nz * nz)
		if length < 1e-5:
			continue
		if ny < 0.0:
			nx = -nx
			ny = -ny
			nz = -nz
		if ny < slope_min * length:
			continue
		if walkable >= tri_total:
			break
		# Centroid masonry pre-cull: leaves the whole blade budget to the meadow
		# instead of spending it inside walls the blades would only disappear in.
		var cgx := int(floor((cx + GRASS_CELL_SPAN) * inv_cell))
		var cgz := int(floor((cz + GRASS_CELL_SPAN) * inv_cell))
		if cgx < 0 or cgz < 0 or cgx > max_cell or cgz > max_cell:
			continue
		var ccell := cgx * GRASS_CELL_RES + cgz
		var cseg: Variant = cells_seg[ccell]
		if cseg != null and _excluded_by_segment_cell(cx, cz, cseg, seg_data):
			continue
		var ccirc: Variant = cells_circ[ccell]
		if ccirc != null and _excluded_by_circle_cell(cx, cz, ccirc, circ_data):
			continue
		var area := 0.5 * length
		tri_a[walkable] = a
		tri_b[walkable] = b
		tri_c[walkable] = c
		tri_area[walkable] = area
		tri_normals[walkable] = Vector3(nx / length, ny / length, nz / length)
		total_area += area
		walkable += 1
		# Bucket this triangle's area into its centroid's 14 m chunk so each
		# chunk's MultiMesh capacity covers the meadow it owns (with slack).
		var chunk_key := (
			(int(floor(cx * inv_chunk)) + chunk_span) * 64
			+ int(floor(cz * inv_chunk)) + chunk_span
		)
		chunk_area[chunk_key] = float(chunk_area.get(chunk_key, 0.0)) + area
	if walkable == 0:
		return

	# Hard cap across the whole disc: shrink the requested density uniformly so
	# every part of the meadow is thinned instead of the cap exhausting mid-walk.
	var density_scale := 1.0
	var demand := total_area * density
	if demand > float(cap):
		density_scale = float(cap) / demand

	# Baked lookup fields: two smooth, deterministic scalar fields sampled once
	# instead of four trig calls and a 49-point path walk per blade.
	var drift_field := _build_grass_drift_field()
	var drift_n := GRASS_DRIFT_NODES
	var inv_drift := 1.0 / GRASS_DRIFT_STEP
	var path_field := PackedFloat32Array()
	var path_nx := 0
	var path_nz := 0
	if coastal:
		path_field = _build_grass_path_field()
		path_nx = GRASS_PATH_FIELD_NX
		path_nz = GRASS_PATH_FIELD_NZ

	# Phase 43C: worn desire-line track from Bohus's south wall gate (13, 24)
	# down to the wooden jetty (18, 44), gently bowed by a sine. The centre tread
	# is 1.6 m wide and the verge feathered probabilistically out to 2.0 m, so
	# the turf meets the track as trampled grit instead of a mown lane.
	var bohus_track_a := Vector2(13.0, 24.0)
	var bohus_track_b := Vector2(18.0, 44.0)
	var bohus_track_dir := bohus_track_b - bohus_track_a
	var bohus_track_len_sq := maxf(bohus_track_dir.length_squared(), 1e-6)
	var bohus_track_perp := Vector2(-bohus_track_dir.y, bohus_track_dir.x).normalized()

	var chunk_mm: Array = []
	chunk_mm.resize(chunk_slots)
	var chunks_used := 0
	var placed := 0
	var up := Vector3.UP
	# 64 precomputed yaw steps replace two trig calls per blade; the granularity
	# is 5.6 degrees, invisible across 65k clusters.
	var yaw_cos := PackedFloat32Array()
	var yaw_sin := PackedFloat32Array()
	yaw_cos.resize(64)
	yaw_sin.resize(64)
	for i in range(64):
		var angle := TAU * float(i) / 64.0
		yaw_cos[i] = cos(angle)
		yaw_sin[i] = sin(angle)

	for t in range(walkable):
		if placed >= cap:
			break
		var a := tri_a[t]
		var b := tri_b[t]
		var c := tri_c[t]
		var v0 := verts[a]
		var v1 := verts[b]
		var v2 := verts[c]
		var area := tri_area[t]
		var want := int(floor(area * density * density_scale + rng.randf()))
		if want <= 0:
			continue
		if placed + want > cap:
			want = cap - placed
		# One slope-aligned orthonormal frame per triangle: the blades then just
		# rotate around the terrain normal instead of reprojecting a vector.
		var tri_normal := tri_normals[t]
		# Phase 42C: ragged, organic cliff lip. Where the meadow shoulders over
		# toward the headland cliff (normal.y 0.70..0.86) the carpet is
		# probabilistically thinned and shortened, so it dissolves into coastal
		# turf and exposed rock instead of ending on a clean tabletop bevel.
		var lip_keep := 1.0
		var lip_h := 1.0
		if coastal and tri_normal.y > 0.70 and tri_normal.y < 0.86:
			lip_keep = smoothstep(0.70, 0.85, tri_normal.y)
			lip_h = lerpf(0.55, 1.0, lip_keep)
		if tri_normal.y < 0.2:
			tri_normal = up
		var ref := Vector3(0.0, 0.0, 1.0)
		if absf(tri_normal.z) > 0.9:
			ref = Vector3(1.0, 0.0, 0.0)
		var tan := (ref - tri_normal * ref.dot(tri_normal)).normalized()
		var bitan := tri_normal.cross(tan)
		# Meadow drift varies over tens of metres, so one bilinear sample per
		# triangle is visually identical to one per blade and far cheaper.
		var tcx := (v0.x + v1.x + v2.x) * 0.3333
		var tcz := (v0.z + v1.z + v2.z) * 0.3333
		var dx_f := clampf((tcx + GRASS_CARPET_RADIUS) * inv_drift, 0.0, float(drift_n - 2))
		var dz_f := clampf((tcz + GRASS_CARPET_RADIUS) * inv_drift, 0.0, float(drift_n - 2))
		var dix := int(dx_f)
		var diz := int(dz_f)
		var dtx := dx_f - float(dix)
		var dtz := dz_f - float(diz)
		var drow := diz * drift_n + dix
		var tri_drift := lerpf(
			lerpf(drift_field[drow], drift_field[drow + 1], dtx),
			lerpf(drift_field[drow + drift_n], drift_field[drow + drift_n + 1], dtx),
			dtz
		)
		for _i in range(want):
			var r1 := rng.randf()
			var r2 := rng.randf()
			if r1 + r2 > 1.0:
				r1 = 1.0 - r1
				r2 = 1.0 - r2
			var w0 := 1.0 - r1 - r2
			# Scalar barycentric blend: no Vector3 garbage in the hot loop.
			var px := v0.x * w0 + v1.x * r1 + v2.x * r2
			var py := v0.y * w0 + v1.y * r1 + v2.y * r2
			var pz := v0.z * w0 + v1.z * r1 + v2.z * r2
			if px * px + pz * pz > radius_sq:
				continue
			var gx := int(floor((px + GRASS_CELL_SPAN) * inv_cell))
			var gz := int(floor((pz + GRASS_CELL_SPAN) * inv_cell))
			if gx < 0 or gz < 0 or gx > max_cell or gz > max_cell:
				continue
			var cell := gx * GRASS_CELL_RES + gz
			var seg_list: Variant = cells_seg[cell]
			if seg_list != null:
				if _excluded_by_segment_cell(px, pz, seg_list, seg_data):
					continue
			var circ_list: Variant = cells_circ[cell]
			if circ_list != null:
				if _excluded_by_circle_cell(px, pz, circ_list, circ_data):
					continue
			if lip_keep < 1.0 and rng.randf() > lip_keep:
				continue
			# Worn sandy footpath on the headland: only the 0.95 m centre tread
			# is bare, with a feathered, thinned and shortened verge out to
			# 2.85 m, read from the baked distance field so it costs one
			# bilinear lookup per blade.
			var edge_scale := 1.0
			if coastal:
				var fx := px - GRASS_PATH_FIELD_X
				var fz_p := pz - GRASS_PATH_FIELD_Z
				if fx >= 0.0 and fz_p >= 0.0:
					var ix := int(fx)
					var iz := int(fz_p)
					if ix < path_nx and iz < path_nz:
						var tx := fx - float(ix)
						var tz := fz_p - float(iz)
						var row := iz * (path_nx + 1) + ix
						var d00 := path_field[row]
						var d10 := path_field[row + 1]
						var d01 := path_field[row + path_nx + 1]
						var d11 := path_field[row + path_nx + 2]
						var path_d := lerpf(
							lerpf(d00, d10, tx), lerpf(d01, d11, tx), tz
						)
						# Phase 42C: only the worn centre tread is a hard cut;
						# the verge is probabilistically thinned and the
						# survivors shortened, so stray blades and short tufts
						# feather naturally into the trampled path.
						if path_d < 0.95:
							continue
						if path_d < 2.85:
							var keep_p := smoothstep(0.95, 2.75, path_d)
							if rng.randf() > keep_p:
								continue
							edge_scale = remap(path_d, 0.95, 2.85, 0.28, 1.0)
			# Phase 43C: Bohus's jetty track. Hard-bare inside 0.8 m, then a
			# feathered 0.8..2.0 m verge of thinned, shortened survivors.
			if bohus:
				var rel_x := px - bohus_track_a.x
				var rel_z := pz - bohus_track_a.y
				var track_t := clampf(
					(rel_x * bohus_track_dir.x + rel_z * bohus_track_dir.y)
						/ bohus_track_len_sq,
					0.0, 1.0
				)
				var track_bow := sin(track_t * PI * 1.5 + 0.35) * 0.55
				var track_lat := absf(
					(rel_x - bohus_track_dir.x * track_t) * bohus_track_perp.x
						+ (rel_z - bohus_track_dir.y * track_t) * bohus_track_perp.y
						- track_bow
				)
				if track_lat < 0.80:
					continue
				if track_lat < 2.0:
					if rng.randf() > smoothstep(0.80, 1.95, track_lat):
						continue
					edge_scale *= remap(track_lat, 0.80, 2.0, 0.30, 1.0)
			# Knee-high banks against ankle-high glades, so the even carpet still
			# breathes like real pasture.
			var h_scale := tri_drift * edge_scale * lip_h
			if tree_cells[cell] > 0:
				h_scale *= 0.72
			h_scale *= 0.88 + 0.24 * rng.randf()
			var yaw_i := rng.randi_range(0, 63)
			var cy := yaw_cos[yaw_i]
			var sy := yaw_sin[yaw_i]
			var side := tan * sy - bitan * cy
			var fwd := tan * cy + bitan * sy
			# Width jitter keeps neighbouring blades from reading as one stamped
			# tile. Height is deliberately NOT baked into the transform: it rides
			# in custom-data r and the shader scales the blade there, so height
			# can never be applied twice.
			var width_scale := 0.85 + 0.30 * rng.randf()
			var basis := Basis(side * width_scale, tri_normal, fwd * width_scale)
			var key := (
				(int(floor(px * inv_chunk)) + chunk_span) * 64
				+ int(floor(pz * inv_chunk)) + chunk_span
			)
			var entry: Variant = chunk_mm[key]
			var target: Array
			if entry == null:
				var multimesh := MultiMesh.new()
				multimesh.transform_format = MultiMesh.TRANSFORM_3D
				multimesh.use_colors = false
				multimesh.use_custom_data = true
				multimesh.mesh = _grass_blade_mesh
				# Capacity from the chunk's own walkable area plus slack for the
				# per-triangle rounding, so no blade is ever dropped.
				multimesh.instance_count = (
					int(ceil(float(chunk_area.get(key, 0.0)) * density * density_scale))
					+ 256
				)
				multimesh.visible_instance_count = 0
				target = [multimesh, 0]
				chunk_mm[key] = target
			else:
				target = entry
			var fill := int(target[1])
			var mm: MultiMesh = target[0]
			if fill >= mm.instance_count:
				continue
			mm.set_instance_transform(
				fill, Transform3D(basis, Vector3(px, py - 0.03, pz))
			)
			# Custom data contract for grass_blade.gdshader:
			#   r = height scale (0.55..1.45), g = authored bend (0.30..0.90)
			#   b = per-blade hue seed (0..1), a = gust phase (0..TAU)
			mm.set_instance_custom_data(
				fill,
				Color(
					h_scale,
					0.30 + 0.60 * rng.randf(),
					rng.randf(),
					rng.randf() * TAU
				)
			)
			target[1] = fill + 1
			placed += 1

	# Pass 2: publish one MultiMeshInstance3D per non-empty 14 m chunk. Shadows
	# stay off so 65k thin-bladed clusters never pepper the meadow with striped
	# acne.
	for entry in chunk_mm:
		if entry == null:
			continue
		var chunk_entry: Array = entry
		var mm: MultiMesh = chunk_entry[0]
		var count := int(chunk_entry[1])
		if count <= 0:
			continue
		# Never reassign `mm.instance_count` after filling the MultiMesh: in
		# Godot 4 resizing `instance_count` reallocates and zero-clears every
		# transform and custom-data slot. `visible_instance_count` alone trims
		# the draw call to the exact placed blade count.
		mm.visible_instance_count = count
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "GrassChunk_%d" % chunks_used
		mmi.multimesh = mm
		mmi.material_override = material
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mmi.visibility_range_end = 140.0
		mmi.visibility_range_end_margin = 16.0
		add_child(mmi)
		_layer_nodes.append(mmi)
		chunks_used += 1
	_counts["tufts"] = placed
	_counts["grass_clusters"] = placed
	_counts["grass_blades"] = placed * GRASS_BLADES_PER_CARPET_CLUSTER
	_counts["grass_chunks"] = chunks_used


## Bake the worn footpath's 1 m distance field over its own bounding box. The
## 49-point centreline is walked once per grid node instead of once per blade,
## and every blade then reads it with a single bilinear sample.
func _build_grass_path_field() -> PackedFloat32Array:
	var nx := GRASS_PATH_FIELD_NX
	var nz := GRASS_PATH_FIELD_NZ
	var points := PackedVector2Array()
	var a := Vector2(4.0, 0.0)
	var b := Vector2(26.0, 18.0)
	for i in range(49):
		var u := float(i) / 48.0
		var centre := a.lerp(b, u)
		centre.y += sin(u * 4.2) * 2.4
		points.append(centre)
	var field := PackedFloat32Array()
	field.resize((nx + 1) * (nz + 1))
	var point_count := points.size()
	for j in range(nz + 1):
		var wz := GRASS_PATH_FIELD_Z + float(j)
		var row := j * (nx + 1)
		for i in range(nx + 1):
			var wx := GRASS_PATH_FIELD_X + float(i)
			var best := INF
			for k in range(point_count):
				var point := points[k]
				var dx := wx - point.x
				var dz := wz - point.y
				var d2 := dx * dx + dz * dz
				if d2 < best:
					best = d2
			field[row + i] = sqrt(best)
	return field


## Bake the meadow's low-frequency height drift into a 2 m bilinear field. Four
## trig calls per blade became one texture-like lookup, and the field still
## reads as organic knee-high banks against grazed glades.
func _build_grass_drift_field() -> PackedFloat32Array:
	var nodes := GRASS_DRIFT_NODES
	var field := PackedFloat32Array()
	field.resize(nodes * nodes)
	var step := GRASS_DRIFT_STEP
	var origin := -GRASS_CARPET_RADIUS
	for j in range(nodes):
		var wz := origin + float(j) * step
		var row := j * nodes
		for i in range(nodes):
			var wx := origin + float(i) * step
			var drift := clampf(
				0.5
				+ 0.5
				* sin(wx * 0.19 + cos(wz * 0.16) * 1.7)
				* cos(wz * 0.17 - sin(wx * 0.13) * 1.5),
				0.0, 1.0
			)
			field[row + i] = lerpf(0.55, 1.45, smoothstep(0.18, 0.92, drift))
	return field


## Compact, allocation-free exclusion tables: circles as (x, z, r^2) and wall /
## ditch segments as (ax, az, bx, bz, r^2), plus a 4 m bucket grid of indices so
## the carpet only tests the shapes that can actually reach a blade.
func _build_grass_zone_cells(zones: Array) -> Dictionary:
	var cells_seg: Array = []
	cells_seg.resize(GRASS_CELL_RES * GRASS_CELL_RES)
	var cells_circ: Array = []
	cells_circ.resize(GRASS_CELL_RES * GRASS_CELL_RES)
	var seg := PackedFloat32Array()
	var circ := PackedFloat32Array()
	if zones.is_empty():
		return {"cells_seg": cells_seg, "cells_circ": cells_circ, "seg": seg, "circ": circ}
	var inv := 1.0 / GRASS_CELL_SIZE
	var max_cell := GRASS_CELL_RES - 1
	for zi in range(zones.size()):
		var entry: Dictionary = zones[zi]
		var is_circle := str(entry.get("type", "")) == "circle"
		var radius := float(entry.get("r", 0.0))
		var min_x := 0.0
		var max_x := 0.0
		var min_z := 0.0
		var max_z := 0.0
		if is_circle:
			var centre: Vector2 = entry.get("c", Vector2.ZERO)
			min_x = centre.x - radius
			max_x = centre.x + radius
			min_z = centre.y - radius
			max_z = centre.y + radius
		else:
			var a: Vector2 = entry.get("a", Vector2.ZERO)
			var b: Vector2 = entry.get("b", Vector2.ZERO)
			min_x = minf(a.x, b.x) - radius
			max_x = maxf(a.x, b.x) + radius
			min_z = minf(a.y, b.y) - radius
			max_z = maxf(a.y, b.y) + radius
		if max_x < -GRASS_CELL_SPAN or min_x > GRASS_CELL_SPAN:
			continue
		if max_z < -GRASS_CELL_SPAN or min_z > GRASS_CELL_SPAN:
			continue
		var x0 := clampi(int(floor((min_x + GRASS_CELL_SPAN) * inv)), 0, max_cell)
		var x1 := clampi(int(floor((max_x + GRASS_CELL_SPAN) * inv)), 0, max_cell)
		var z0 := clampi(int(floor((min_z + GRASS_CELL_SPAN) * inv)), 0, max_cell)
		var z1 := clampi(int(floor((max_z + GRASS_CELL_SPAN) * inv)), 0, max_cell)
		var index := 0
		if is_circle:
			var centre: Vector2 = entry["c"]
			index = int(circ.size() / 3)
			circ.append(centre.x)
			circ.append(centre.y)
			circ.append(radius * radius)
		else:
			var a: Vector2 = entry["a"]
			var b: Vector2 = entry["b"]
			index = int(seg.size() / 5)
			seg.append(a.x)
			seg.append(a.y)
			seg.append(b.x)
			seg.append(b.y)
			seg.append(radius * radius)
		var grid := cells_circ if is_circle else cells_seg
		for gx in range(x0, x1 + 1):
			for gz in range(z0, z1 + 1):
				var cell := gx * GRASS_CELL_RES + gz
				var list: Variant = grid[cell]
				var packed: PackedInt32Array
				if list == null:
					packed = PackedInt32Array()
				else:
					packed = list
				packed.append(index)
				grid[cell] = packed
	return {"cells_seg": cells_seg, "cells_circ": cells_circ, "seg": seg, "circ": circ}


## Count placed trees per 4 m cell so a blade only pays for the exact trunk test
## when it actually falls in a cell that holds a tree.
func _build_grass_tree_cells() -> PackedInt32Array:
	var counts := PackedInt32Array()
	counts.resize(GRASS_CELL_RES * GRASS_CELL_RES)
	if _tree_spots.is_empty():
		return counts
	var inv := 1.0 / GRASS_CELL_SIZE
	for spot in _tree_spots:
		if absf(spot.x) > GRASS_CELL_SPAN or absf(spot.y) > GRASS_CELL_SPAN:
			continue
		var gx := clampi(int(floor((spot.x + GRASS_CELL_SPAN) * inv)), 0, GRASS_CELL_RES - 1)
		var gz := clampi(int(floor((spot.y + GRASS_CELL_SPAN) * inv)), 0, GRASS_CELL_RES - 1)
		counts[gx * GRASS_CELL_RES + gz] += 1
	return counts


## Exact circle test against the handful of shapes bucketed into one cell.
func _excluded_by_circle_cell(
	px: float, pz: float, indices: PackedInt32Array, data: PackedFloat32Array
) -> bool:
	for index in indices:
		var o := index * 3
		var dx := px - data[o]
		var dz := pz - data[o + 1]
		if dx * dx + dz * dz < data[o + 2]:
			return true
	return false


## Exact capsule test (wall / ditch footprint) for one cell's segment list.
func _excluded_by_segment_cell(
	px: float, pz: float, indices: PackedInt32Array, data: PackedFloat32Array
) -> bool:
	for index in indices:
		var o := index * 5
		var ax := data[o]
		var az := data[o + 1]
		var abx := data[o + 2] - ax
		var abz := data[o + 3] - az
		var apx := px - ax
		var apz := pz - az
		var length_sq := abx * abx + abz * abz
		var best := 0.0
		if length_sq > 1e-8:
			best = clampf((apx * abx + apz * abz) / length_sq, 0.0, 1.0)
		var dx := apx - abx * best
		var dz := apz - abz * best
		if dx * dx + dz * dz < data[o + 4]:
			return true
	return false


## Bucket every placed tree into a 5 m world-space grid. The grass carpet only
## needs a 3x3 cell lookup per candidate, so tree-base tufts stay cheap even
## with thousands of blade attempts.
func _build_tree_grid() -> void:
	_tree_grid.clear()
	for spot in _tree_spots:
		var key := Vector2i(
			int(floor(spot.x / 5.0)), int(floor(spot.y / 5.0))
		)
		if not _tree_grid.has(key):
			_tree_grid[key] = []
		(_tree_grid[key] as Array).append(spot)


## True when any placed tree trunk stands within `reach` metres of `point`.
func _near_tree(point: Vector2, reach: float) -> bool:
	if _tree_grid.is_empty():
		return false
	var cell := Vector2i(int(floor(point.x / 5.0)), int(floor(point.y / 5.0)))
	var reach_sq := reach * reach
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := cell + Vector2i(dx, dz)
			if not _tree_grid.has(key):
				continue
			for spot in (_tree_grid[key] as Array):
				if (spot as Vector2).distance_squared_to(point) <= reach_sq:
					return true
	return false


## True when `point` falls within `reach` metres of a wall/tower/tree exclusion
## shape. Used to guarantee lush tufts right at every masonry foot.
func _near_zone(point: Vector2, zones: Array, reach: float) -> bool:
	var reach_sq := reach * reach
	for zone in zones:
		if not (zone is Dictionary):
			continue
		var entry: Dictionary = zone
		var kind := str(entry.get("type", ""))
		if kind == "segment":
			var a: Vector2 = entry.get("a", Vector2.ZERO)
			var b: Vector2 = entry.get("b", Vector2.ZERO)
			if _distance_squared_to_segment(point, a, b) <= reach_sq:
				return true
		elif kind == "circle":
			var c: Vector2 = entry.get("c", Vector2.ZERO)
			var radius := float(entry.get("r", 0.0)) + reach
			if point.distance_squared_to(c) <= radius * radius:
				return true
	return false


## Cache the seasonal ivy, shrub, and grass materials.
func _capture_season_materials() -> void:
	_ivy_season_material = _surface_material(_ivy_patch_mesh, 0)
	_shrub_season_material = _surface_material(_shrub_mesh, 0)
	# The chunked blade carpet shares one live material across every chunk, so
	# season tints, snow cover and reduced-motion stilling apply instantly.
	if _grass_material == null:
		_grass_material = _make_grass_material()


func _surface_material(mesh: ArrayMesh, surface: int) -> Material:
	if mesh == null or surface < 0 or surface >= mesh.get_surface_count():
		return null
	return mesh.surface_get_material(surface)


## Apply the live `_season` palette to every layer. Tints are vec3 multipliers
## (foliage/grass shaders) and snow coverage is 0..1; StandardMaterial3D
## fallbacks take the same tint through albedo_color.
func _apply_season_tints() -> void:
	if is_instance_valid(_bohus_ice):
		_bohus_ice.visible = _season == "winter"
	# Step 3A: deep, rich Nordic summer foliage greens (linear-space multipliers
	# calibrated for Step 1's SDFGI + SSIL + 2.55 raking sun).
	var grass := Vector3(0.42, 0.56, 0.30)
	var broad := Vector3(0.32, 0.46, 0.24)
	var birch := Vector3(0.40, 0.54, 0.28)
	var pine := Vector3(0.24, 0.38, 0.22)
	var shrub := Vector3(0.24, 0.38, 0.18)
	var cliff := Vector3(1.0, 1.0, 1.0)
	var horizon := Vector3(0.48, 0.60, 0.40)
	var warmth := 0.0
	var turf_snow := 0.0
	var crown_snow := 0.0
	var shrub_snow := 0.0
	var cliff_snow := 0.0
	var horizon_snow := 0.0
	match _season:
		"autumn":
			# Phase 8B Tiny Glade autumn: vivid multi-hue deciduous crowns.
			# The foliage shader multiplies vertex albedo, so these factors turn
			# the green leaf gradients into a crimson-scarlet broadleaf canopy
			# and a bright golden-amber birch canopy instead of one muddy olive.
			grass = Vector3(1.20, 0.94, 0.56)          # golden-straw meadow
			broad = Vector3(4.05, 0.92, 1.05)          # crimson-scarlet / burnt orange
			birch = Vector3(3.25, 1.75, 1.22)          # honey-gold / amber
			pine = Vector3(0.76, 0.88, 0.74)           # rich deep evergreen
			shrub = Vector3(1.45, 0.82, 0.40)          # russet-amber shrubs
			cliff = Vector3(1.08, 1.00, 0.88)          # warm weathered granite
			horizon = Vector3(1.16, 0.96, 0.62)
			warmth = 0.88
		"winter":
			# Snow diorama: cold bleached turf, frosted crowns and pale crags.
			grass = Vector3(0.82, 0.88, 0.92)
			broad = Vector3(0.86, 0.92, 0.96)
			birch = Vector3(0.86, 0.92, 0.96)
			pine = Vector3(0.90, 0.96, 0.96)
			shrub = Vector3(0.84, 0.90, 0.92)
			cliff = Vector3(0.92, 0.95, 1.0)
			horizon = Vector3(0.86, 0.90, 0.94)
			turf_snow = 0.92
			crown_snow = 0.90
			shrub_snow = 0.55
			cliff_snow = 0.70
			horizon_snow = 0.55
		"spring":
			grass = Vector3(0.95, 1.09, 0.88)
			broad = Vector3(1.02, 1.12, 0.86)
			birch = Vector3(1.02, 1.12, 0.86)
			pine = Vector3(1.0, 1.07, 0.94)
			shrub = Vector3(1.0, 1.10, 0.90)
			cliff = Vector3(0.99, 1.0, 0.97)
			horizon = Vector3(0.98, 1.06, 0.90)
	_apply_material_season(_grass_material, grass, turf_snow, warmth)
	_apply_material_season(_grass_carpet_material, grass, turf_snow, warmth)
	_apply_tree_season(_broadleaf_mesh, _broadleaf_card_mat, broad, crown_snow, warmth)
	_apply_tree_season(_birch_mesh, _birch_card_mat, birch, crown_snow, warmth)
	# Phase 44B: pines hold their rich dark evergreen needles through Autumn
	# instead of turning the same orange as the deciduous crowns.
	_apply_tree_season(
		_pine_mesh, _pine_card_mat, pine, crown_snow, minf(warmth, 0.08)
	)
	# E3: ivy is evergreen, so every season scales one dark, muted ivy green
	# (~0.021, 0.037, 0.012 linear on the leaf card) instead of reusing the
	# shrub tints, which made spring and winter ivy ~3x brighter than summer.
	# The old summer tint multiplied the saturated leaf card to green ~13x blue.
	var ivy_tint := IVY_SUMMER_TINT * (
		Vector3(1.12, 1.0, 0.80) if _season == "autumn" else (
			Vector3(0.92, 0.95, 1.0) if _season == "winter" else (
				Vector3(1.04, 1.10, 0.96) if _season == "spring" else Vector3.ONE
			)
		)
	)
	_apply_material_season(_ivy_season_material, ivy_tint, shrub_snow, warmth * 0.20)
	_apply_material_season(_shrub_season_material, shrub, shrub_snow, warmth)
	_apply_material_season(_cliff_season_material, cliff, cliff_snow, warmth)
	_apply_material_season(_horizon_season_material, horizon, horizon_snow, warmth)
	# Phase 35B: the distant peninsulas keep their dark pine-slate base and only
	# take a little autumn warmth or winter frost from the horizon palette.
	if _peninsula_season_material != null:
		var peninsula := Color(0.16, 0.24, 0.22)
		if warmth > 0.0:
			peninsula = peninsula.lerp(Color(0.34, 0.27, 0.16), warmth * 0.45)
		if horizon_snow > 0.0:
			peninsula = peninsula.lerp(Color(0.80, 0.85, 0.90), horizon_snow * 0.55)
		_peninsula_season_material.albedo_color = peninsula
	# Phase 12C: the wall-foot fringe and tree-root tufts share the same live
	# season palette, so winter rimes them and autumn turns them warm amber.
	_apply_material_season(_tuft_season_material, shrub, shrub_snow * 0.70, warmth)
	var cobble_tint := cliff
	if _base_cobble_material == _cc0_rock_material and _cc0_rock_material != null:
		# Keep Poly Haven rock_09 graded to dark charcoal Nordic granite across
		# seasons (without letting summer's white season tint reset it to brown).
		cobble_tint = Vector3(cliff.x * 0.24, cliff.y * 0.28, cliff.z * 0.33)
	_apply_material_season(_base_cobble_material, cobble_tint, cliff_snow * 0.85, warmth)
	# E1: every rock scan takes the same grade, then its own albedo factor so
	# the brighter Namaqualand and boulder_01 maps land on rock_09's granite.
	var scan_tint := Vector3(cliff.x * 0.24, cliff.y * 0.28, cliff.z * 0.33)
	for i in range(_rock_scan_materials.size()):
		var scan_material := _rock_scan_materials[i]
		if scan_material == null or (scan_material == _base_cobble_material and i == 0):
			continue
		_apply_material_season(scan_material, scan_tint, cliff_snow * 0.85, warmth)
		var linear := scan_material.albedo_color.srgb_to_linear()
		var factor := _rock_scan_factors[i]
		scan_material.albedo_color = Color(
			linear.r * factor.x, linear.g * factor.y, linear.b * factor.z
		).linear_to_srgb()


func _apply_tree_season(
	procedural_mesh: ArrayMesh, cards: Material, tint: Vector3, snow: float, warmth: float
) -> void:
	# Near GLB variants share cards by species. Horizon bands still use the
	# procedural mesh and need their own seasonal update even when GLBs load.
	_apply_material_season(cards, tint, snow, warmth)
	var horizon_snow := 0.92 if _season == "winter" else snow
	_apply_material_season(_surface_material(procedural_mesh, 1), tint, horizon_snow, warmth)


func _apply_material_season(
	material: Material, tint: Vector3, snow: float, warmth: float = 0.0
) -> void:
	if material == null:
		return
	if material is ShaderMaterial:
		var shader_material := material as ShaderMaterial
		shader_material.set_shader_parameter("season_tint", tint)
		shader_material.set_shader_parameter("season_grass_tint", tint)
		shader_material.set_shader_parameter("snow_cover", snow)
		shader_material.set_shader_parameter("autumn_warmth", warmth)
	elif material is StandardMaterial3D:
		# StandardMaterial3D multiplies the vertex/instance COLOR stream by
		# albedo_color, so one shared tint slot can carry frost and autumn amber
		# without rebuilding any foliage or cobble mesh.
		var albedo := Color(tint.x, tint.y, tint.z)
		if warmth > 0.0:
			albedo = albedo.lerp(Color(1.12, 0.90, 0.56), warmth * 0.62)
		if snow > 0.0:
			albedo = albedo.lerp(Color(0.93, 0.95, 0.99), snow * 0.70)
		(material as StandardMaterial3D).albedo_color = albedo


# ---------------------------------------------------------------------------
# Layer + material plumbing
# ---------------------------------------------------------------------------

func _create_layer(
	layer_name: String,
	mesh: Mesh,
	material: Material,
	capacity: int,
	cast_shadow: bool,
	use_colors: bool = true
) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = use_colors
	multimesh.mesh = mesh
	multimesh.instance_count = maxi(capacity, 0)
	multimesh.visible_instance_count = 0

	var mmi := MultiMeshInstance3D.new()
	mmi.name = layer_name
	mmi.multimesh = multimesh
	mmi.material_override = material
	mmi.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadow
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mmi)
	_layer_nodes.append(mmi)
	return mmi


## Return `mesh` with automatic LODs (meshoptimizer via ImporterMesh). Meshes
## built at runtime from GLTFDocument or surface arrays carry no LODs, so the
## renderer would draw full-detail rocks and trees at any distance.
func _with_lods(mesh: Mesh) -> Mesh:
	if mesh == null or not (mesh is ArrayMesh) or mesh.get_surface_count() == 0:
		return mesh
	var source := mesh as ArrayMesh
	if source.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
		return mesh
	var importer := ImporterMesh.new()
	for surface in range(source.get_surface_count()):
		importer.add_surface(
			source.surface_get_primitive_type(surface),
			source.surface_get_arrays(surface),
			[],
			{},
			source.surface_get_material(surface),
			source.surface_get_name(surface)
		)
	importer.generate_lods(25.0, 60.0, [])
	var out := importer.get_mesh()
	return out if out != null else mesh


const LAYER_CELL_SIZE := 64.0
const LAYER_CELL_MIN_INSTANCES := 24


## Split every large, spatially spread MultiMeshInstance3D layer into
## LAYER_CELL_SIZE square cells. One MultiMesh spanning the whole site is
## culled and LOD-selected as a single object, so a rock 400 m away was
## drawn at full detail because another sat at the camera's feet. Cells keep
## the shared mesh/material resources, so season tints still apply in one go.
func _cellify_layers() -> void:
	var originals := _layer_nodes.duplicate()
	for node in originals:
		if not (node is MultiMeshInstance3D) or node == _bohus_ice:
			continue
		var mmi := node as MultiMeshInstance3D
		if String(mmi.name).begins_with("GrassChunk"):
			continue
		var mm := mmi.multimesh
		if mm == null or mm.mesh == null or mm.transform_format != MultiMesh.TRANSFORM_3D:
			continue
		var count := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		if count < LAYER_CELL_MIN_INSTANCES:
			continue
		var buckets := {}
		for i in range(count):
			var xf := mm.get_instance_transform(i)
			var key := Vector2i(
				floori(xf.origin.x / LAYER_CELL_SIZE), floori(xf.origin.z / LAYER_CELL_SIZE)
			)
			if not buckets.has(key):
				buckets[key] = []
			# Plain Array: a PackedInt32Array stored in a Dictionary is a
			# copy-on-write value, so appending to it would be lost.
			(buckets[key] as Array).append(i)
		if buckets.size() < 2:
			continue
		var keys := buckets.keys()
		keys.sort()
		for key in keys:
			var ids: Array = buckets[key]
			var cell_mm := MultiMesh.new()
			cell_mm.transform_format = MultiMesh.TRANSFORM_3D
			cell_mm.use_colors = mm.use_colors
			cell_mm.use_custom_data = mm.use_custom_data
			cell_mm.mesh = mm.mesh
			cell_mm.instance_count = ids.size()
			for j in range(ids.size()):
				var src: int = ids[j]
				cell_mm.set_instance_transform(j, mm.get_instance_transform(src))
				if mm.use_colors:
					cell_mm.set_instance_color(j, mm.get_instance_color(src))
				if mm.use_custom_data:
					cell_mm.set_instance_custom_data(j, mm.get_instance_custom_data(src))
			var cell := MultiMeshInstance3D.new()
			cell.name = "%s_cell_%d_%d" % [mmi.name, key.x, key.y]
			cell.multimesh = cell_mm
			cell.material_override = mmi.material_override
			cell.cast_shadow = mmi.cast_shadow
			cell.gi_mode = mmi.gi_mode
			cell.layers = mmi.layers
			cell.lod_bias = mmi.lod_bias
			cell.visibility_range_begin = mmi.visibility_range_begin
			cell.visibility_range_end = mmi.visibility_range_end
			cell.visibility_range_begin_margin = mmi.visibility_range_begin_margin
			cell.visibility_range_end_margin = mmi.visibility_range_end_margin
			cell.visibility_range_fade_mode = mmi.visibility_range_fade_mode
			cell.transform = mmi.transform
			mmi.get_parent().add_child(cell)
			_layer_nodes.append(cell)
		_layer_nodes.erase(mmi)
		mmi.get_parent().remove_child(mmi)
		mmi.free()


## Build one MultiMesh layer per imported GLB variant so each species scatters
## three distinct branching silhouettes. Imported material colours and vertex
## colours carry the crown palette, so the layers must not use per-instance
## colors; the procedural mesh fallback keeps its instance tint stream.
func _create_tree_layers(
	base_name: String,
	variants: Array[Mesh],
	fallback: ArrayMesh,
	target: int
) -> Array[MultiMeshInstance3D]:
	var layers: Array[MultiMeshInstance3D] = []
	if variants.is_empty():
		layers.append(_create_layer(base_name, fallback, null, target, true, true))
		return layers
	var per_variant := int(ceil(float(target) / float(variants.size())))
	for i in range(variants.size()):
		layers.append(
			_create_layer(
				"%s_%d" % [base_name, i], variants[i], null,
				per_variant, true, false
			)
		)
	return layers


## E1: one MultiMesh layer per rock scan, so every silhouette appears and
## each keeps its own LOD chain. `put()` picks a random scan and falls through
## to the next one when that layer is full.
class RockSet:
	var layers: Array[MultiMeshInstance3D] = []
	var counters := PackedInt32Array()
	## Per-variant mesh bottom (AABB min y) and height, in mesh units. The
	## scans are normalised by their longest axis, so a flat slab is far
	## shallower than a round boulder and needs its own bedding depth.
	var bottoms := PackedFloat32Array()
	var heights := PackedFloat32Array()

	## Place one rock standing on `ground` with `bed` (0..1) of its height buried.
	func put(
		basis: Basis, y_scale: float, ground: Vector3, bed: float, color: Color,
		rng: RandomNumberGenerator
	) -> bool:
		if layers.is_empty():
			return false
		var start := rng.randi_range(0, layers.size() - 1)
		for step in range(layers.size()):
			var i := (start + step) % layers.size()
			var mm := layers[i].multimesh
			if counters[i] < mm.instance_count:
				var lift := (-bottoms[i] - bed * heights[i]) * y_scale
				mm.set_instance_transform(counters[i], Transform3D(basis, ground + Vector3(0.0, lift, 0.0)))
				if mm.use_colors:
					mm.set_instance_color(counters[i], color)
				counters[i] += 1
				return true
		return false

	func count() -> int:
		var total := 0
		for c in counters:
			total += c
		return total

	func finish() -> void:
		for i in range(layers.size()):
			layers[i].multimesh.visible_instance_count = counters[i]


## Build a RockSet named `<base_name>_<variant>`. A null `material` keeps each
## scan's graded photogrammetry material; otherwise it overrides all of them
## (the triplanar cliff material on Bohus). Falls back to `_boulder_mesh`.
func _create_rock_set(
	base_name: String, material: Material, capacity: int, cast_shadow: bool
) -> RockSet:
	var rocks := RockSet.new()
	var meshes: Array[ArrayMesh] = _rock_scan_meshes
	if meshes.is_empty():
		meshes = [_boulder_mesh]
	var per_variant := int(ceil(float(capacity) / float(meshes.size())))
	for i in range(meshes.size()):
		var layer_material: Material = material
		if layer_material == null:
			layer_material = (
				_rock_scan_materials[i] if i < _rock_scan_materials.size() else _make_material()
			)
		rocks.layers.append(
			_create_layer("%s_%d" % [base_name, i], meshes[i], layer_material, per_variant, cast_shadow)
		)
		rocks.counters.append(0)
		var bounds := meshes[i].get_aabb()
		rocks.bottoms.append(bounds.position.y)
		rocks.heights.append(bounds.size.y)
	return rocks


## Truncated power-law (Pareto) size between `lo` and `hi`: many small rocks,
## a few big ones. `alpha` ~1.5 matches natural boulder fields.
func _rock_size(rng: RandomNumberGenerator, lo: float, hi: float, alpha: float = 1.5) -> float:
	var ratio := pow(lo / hi, alpha)
	var u := rng.randf()
	return lo / pow(1.0 - u * (1.0 - ratio), 1.0 / alpha)


## One natural rock cluster: an anchor rock plus `satellites` smaller ones
## bedded around it, following the local slope. `sink` is the range of the
## fraction of each rock's height buried. Returns how many rocks were placed.
func _place_rock_cluster(
	rocks: RockSet,
	centre: Vector3,
	normal: Vector3,
	anchor: float,
	satellites: int,
	sink: Vector2,
	tint: Color,
	rng: RandomNumberGenerator,
	zones: Array = [],
	min_y: float = -INF,
	small_rocks: RockSet = null,
	small_below: float = 0.0
) -> int:
	var placed := 0
	for k in range(satellites + 1):
		var size := anchor
		var pos := centre
		if k > 0:
			size = anchor * rng.randf_range(0.28, 0.62)
			var off := Vector2.from_angle(rng.randf_range(0.0, TAU)) * anchor * rng.randf_range(0.85, 1.9)
			var rise := -(normal.x * off.x + normal.z * off.y) / maxf(normal.y, 0.25)
			pos = centre + Vector3(off.x, clampf(rise, -1.8, 1.8), off.y)
			if pos.y < min_y:
				continue
			if not zones.is_empty() and _is_excluded(Vector2(pos.x, pos.z), zones):
				continue
		var y_scale := size * rng.randf_range(0.62, 1.0)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		basis = basis * Basis(Vector3.RIGHT, rng.randf_range(-0.30, 0.30))
		basis = basis * Basis(Vector3.FORWARD, rng.randf_range(-0.30, 0.30))
		basis = basis.scaled(Vector3(
			size * rng.randf_range(0.82, 1.22), y_scale, size * rng.randf_range(0.82, 1.22)
		))
		var jitter := rng.randf_range(0.90, 1.10)
		var color := Color(tint.r * jitter, tint.g * jitter, tint.b * jitter)
		# Rocks under `small_below` go to the non-shadow-casting set: contact
		# shadows and SSAO ground them, and the 4-cascade shadow map is the
		# expensive part of a big rock field.
		var target_set := small_rocks if small_rocks != null and size < small_below else rocks
		if target_set.put(basis, y_scale, pos, rng.randf_range(sink.x, sink.y), color, rng):
			placed += 1
	return placed


## Commit the per-layer visible counts after an even variant scatter.
## Trees within this camera distance cast their real alpha-tested leaf-card
## shadows; beyond it an opaque crown proxy casts instead.
const TREE_CARD_SHADOW_RANGE := 70.0
const TREE_SHADOW_PROXY_SHRINK := 0.95
var _tree_shadow_proxies := {}


## Foliage overdraw follow-up: tree shadow casting cost 0.82 ms of the close
## shot and 0.44 ms of the overview at 1440p High (most of the trees' cost),
## because every alpha-scissored leaf card ran its fragment shader in all four
## cascades. Past ~50 m the trees land in cascades 3-4, whose 0.1-0.2 m texels
## blur the card gaps anyway. Each GLB tree cell now draws without casting,
## plus two shadows-only twins switched by camera distance: the same cards up
## to TREE_CARD_SHADOW_RANGE, and an opaque low-poly crown beyond it (Godot's
## depth-only fast path, no fragment shader).
func _split_tree_shadows() -> void:
	for node in _layer_nodes.duplicate():
		if not (node is MultiMeshInstance3D):
			continue
		var mmi := node as MultiMeshInstance3D
		var layer_name := String(mmi.name)
		if not (layer_name.begins_with("Pines_") or layer_name.begins_with("Broadleaf_") \
				or layer_name.begins_with("Birches_")):
			continue
		if mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var mm := mmi.multimesh
		if mm == null or mm.mesh == null or mm.mesh.get_surface_count() < 2:
			continue
		var count := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		if count <= 0:
			continue
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var near := MultiMeshInstance3D.new()
		near.name = layer_name + "_shadow_cards"
		near.multimesh = mm
		near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		near.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		near.visibility_range_end = TREE_CARD_SHADOW_RANGE
		near.visibility_range_end_margin = 6.0
		near.transform = mmi.transform

		var proxy_mm := MultiMesh.new()
		proxy_mm.transform_format = MultiMesh.TRANSFORM_3D
		proxy_mm.use_colors = mm.use_colors
		proxy_mm.use_custom_data = mm.use_custom_data
		proxy_mm.mesh = _tree_shadow_proxy(mm.mesh)
		proxy_mm.instance_count = mm.instance_count
		var data := mm.buffer
		if not data.is_empty() and data.size() == proxy_mm.buffer.size():
			proxy_mm.buffer = data
		else:
			for i in range(count):
				proxy_mm.set_instance_transform(i, mm.get_instance_transform(i))
		proxy_mm.visible_instance_count = count
		var far := MultiMeshInstance3D.new()
		far.name = layer_name + "_shadow_proxy"
		far.multimesh = proxy_mm
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		far.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		far.visibility_range_begin = TREE_CARD_SHADOW_RANGE
		far.visibility_range_begin_margin = 6.0
		far.transform = mmi.transform

		var parent := mmi.get_parent()
		parent.add_child(near)
		parent.add_child(far)
		_layer_nodes.append(near)
		_layer_nodes.append(far)


## Opaque shadow caster for one tree variant: an ellipsoid inside the canopy
## card bounds (shrunk so its solid shadow covers about as much ground as the
## gappy card cloud) plus a trunk prism.
func _tree_shadow_proxy(tree: Mesh) -> ArrayMesh:
	if _tree_shadow_proxies.has(tree):
		return _tree_shadow_proxies[tree]
	var crown := _surface_aabb(tree, 1)
	var bark := _surface_aabb(tree, 0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var centre := crown.get_center()
	var radii := crown.size * 0.5 * TREE_SHADOW_PROXY_SHRINK
	var rings := 6
	var segments := 10
	for r in range(rings):
		var t0 := PI * float(r) / float(rings)
		var t1 := PI * float(r + 1) / float(rings)
		for g in range(segments):
			var p0 := TAU * float(g) / float(segments)
			var p1 := TAU * float(g + 1) / float(segments)
			var a := _ellipsoid_point(centre, radii, t0, p0)
			var b := _ellipsoid_point(centre, radii, t1, p0)
			var c := _ellipsoid_point(centre, radii, t1, p1)
			var d := _ellipsoid_point(centre, radii, t0, p1)
			for v in [a, b, c, a, c, d]:
				st.add_vertex(v)
	# Trunk from the ground to the crown's lower third.
	var half := maxf(minf(bark.size.x, bark.size.z) * 0.08, 0.06)
	var bottom := bark.position.y
	var top := centre.y - radii.y * 0.4
	var bx := bark.get_center().x
	var bz := bark.get_center().z
	var corners := [
		Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)
	]
	for i in range(4):
		var p: Vector2 = corners[i]
		var q: Vector2 = corners[(i + 1) % 4]
		var v0 := Vector3(bx + p.x, bottom, bz + p.y)
		var v1 := Vector3(bx + q.x, bottom, bz + q.y)
		var v2 := Vector3(bx + q.x, top, bz + q.y)
		var v3 := Vector3(bx + p.x, top, bz + p.y)
		for v in [v0, v2, v1, v0, v3, v2]:
			st.add_vertex(v)
	st.generate_normals()
	var proxy := st.commit()
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	proxy.surface_set_material(0, material)
	_tree_shadow_proxies[tree] = proxy
	return proxy


func _ellipsoid_point(centre: Vector3, radii: Vector3, theta: float, phi: float) -> Vector3:
	return centre + Vector3(
		sin(theta) * cos(phi) * radii.x, cos(theta) * radii.y, sin(theta) * sin(phi) * radii.z
	)


func _surface_aabb(mesh: Mesh, surface: int) -> AABB:
	var verts: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		return mesh.get_aabb()
	var box := AABB(verts[0], Vector3.ZERO)
	for v in verts:
		box = box.expand(v)
	return box


func _finish_tree_layers(
	layers: Array[MultiMeshInstance3D], counters: PackedInt32Array
) -> void:
	for i in range(layers.size()):
		layers[i].multimesh.visible_instance_count = counters[i]



func _make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.94
	material.metallic = 0.0
	# Every generated mesh is a closed shell with verified outward winding, so
	# back-face culling is safe and keeps normals facing the camera correctly.
	# Culling disabled would only mask inverted geometry as pitch-black props.
	material.cull_mode = BaseMaterial3D.CULL_BACK
	return material


## Painterly foliage material shared by every tree layer. The vegetation
## shader reads the vertex and instance COLOR streams for the leaf gradients
## and handles back-face culling; while the shader file is absent (a fresh
## checkout or a parallel edit) this falls back to the standard prop material
## so the forest never disappears.
func _make_foliage_material() -> Material:
	if ResourceLoader.exists(FOLIAGE_SHADER_PATH):
		var shader := load(FOLIAGE_SHADER_PATH) as Shader
		if shader != null:
			var material := ShaderMaterial.new()
			material.shader = shader
			return material
	return _make_material()


## Alpha-scissor leaf-card material for the fluffy canopy surface. Uses the
## painterly foliage shader in leaf-card mode with the procedural leaf-cluster /
## pine-bough texture; without a texture it falls back to the opaque card mode so
## a fresh checkout still renders every crown.
func _make_leaf_card_material(is_pine: bool) -> Material:
	if ResourceLoader.exists(FOLIAGE_SHADER_PATH):
		var shader := load(FOLIAGE_SHADER_PATH) as Shader
		if shader != null:
			var material := ShaderMaterial.new()
			material.shader = shader
			var texture: Variant = _textures.get(
				"pine_bough" if is_pine else "leaf_cluster", null
			)
			material.set_shader_parameter("use_leaf_cards", texture != null)
			material.set_shader_parameter("leaf_alpha_tex", texture)
			material.set_shader_parameter("alpha_scissor", 0.42)
			material.set_shader_parameter("backlight_strength", 0.36)
			return material
	return _make_material()


## Phase 33B: opaque weathered-brown woody stem material for the ivy
## centerlines. Vertex colours carry the bark tone, and culling is disabled so a
## stem ribbon is never invisible from the camera side.
func _make_ivy_stem_material() -> StandardMaterial3D:
	var material := _make_material()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.92
	return material


## Bright blossom material for the flower clusters tucked into every wall
## shrub. Vertex colours carry lavender / pink / cream and the material stays
## matte so the tiny blooms read as painted dabs, not plastic beads.
func _make_blossom_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.72
	material.metallic = 0.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.emission_enabled = true
	material.emission = Color(0.16, 0.12, 0.14)
	material.emission_energy_multiplier = 0.10
	return material


## Wind-swaying 3D grass material. The dedicated blade shader is preferred; the
## fallback keeps double-sided vertex-coloured blades visible during a parallel
## edit or on a fresh checkout.
func _make_grass_material() -> Material:
	var material: Material = null
	if ResourceLoader.exists(GRASS_SHADER_PATH):
		var shader := load(GRASS_SHADER_PATH) as Shader
		if shader != null:
			var shader_material := ShaderMaterial.new()
			shader_material.shader = shader
			shader_material.set_shader_parameter(
				"wind_strength", 0.0 if _reduced_motion else 0.08
			)
			material = shader_material
	if material == null:
		var fallback := _make_material()
		fallback.cull_mode = BaseMaterial3D.CULL_DISABLED
		fallback.roughness = 0.98
		material = fallback
	_grass_material = material
	return material


## Botanical crossed-card grass carpet material: shares grass_blade.gdshader
## with `use_tuft_card = true` and the painted 512x512 meadow tuft texture.
func _make_grass_carpet_material() -> Material:
	var mat := _make_grass_material()
	if mat is ShaderMaterial:
		var dup := (mat as ShaderMaterial).duplicate() as ShaderMaterial
		var tex: Texture2D = TEXTURE_LOADER.texture(GRASS_TUFT_TEX_PATH)
		if tex != null:
			dup.set_shader_parameter("use_tuft_card", true)
			dup.set_shader_parameter("tuft_tex", tex)
		_grass_carpet_material = dup
		return dup
	_grass_carpet_material = mat
	return mat


## True 3D fractured granite slab material. Binds the same procedural cliff
## normal/detail maps the terrain uses, plus the site's water level for the wet
## shoreline sheen. Falls back to the plain prop material when the shader is
## unavailable (fresh checkout / parallel edit).
func _make_cliff_rock_material(water_level: float) -> Material:
	if ResourceLoader.exists(CLIFF_ROCK_SHADER_PATH):
		var shader := load(CLIFF_ROCK_SHADER_PATH) as Shader
		if shader != null:
			var material := ShaderMaterial.new()
			material.shader = shader
			var normal_tex: Variant = _textures.get("cliff_normal", null)
			var detail_tex: Variant = _textures.get("cliff_detail", null)
			material.set_shader_parameter(
				"use_cliff_textures", normal_tex != null and detail_tex != null
			)
			material.set_shader_parameter("cliff_normal_tex", normal_tex)
			material.set_shader_parameter("cliff_detail_tex", detail_tex)
			# Phase 21B: the authored 1024x1024 granite cliff PBR triple. The
			# flag only flips on when all three maps actually loaded, so a
			# checkout without the binary assets still renders the procedural
			# cliff path instead of a black or untextured rock face.
			var pbr_albedo: Variant = _textures.get("pbr_cliff_albedo", null)
			var pbr_normal: Variant = _textures.get("pbr_cliff_normal", null)
			var pbr_roughness: Variant = _textures.get("pbr_cliff_roughness", null)
			material.set_shader_parameter(
				"use_pbr_cliff",
				pbr_albedo != null and pbr_normal != null and pbr_roughness != null
			)
			material.set_shader_parameter("pbr_cliff_albedo_tex", pbr_albedo)
			material.set_shader_parameter("pbr_cliff_normal_tex", pbr_normal)
			material.set_shader_parameter("pbr_cliff_roughness_tex", pbr_roughness)
			material.set_shader_parameter("water_level", water_level)
			return material
	return _make_material()


## Tussock blades are genuinely open, double-sided geometry, so this is the one
## layer that must keep culling disabled.
func _make_tuft_material() -> StandardMaterial3D:
	var material := _make_material()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.98
	return material


## Distant hills are matte, fully rough landscape: a slightly rougher material
## than the near props keeps the horizon reading as soft land, not shiny vinyl.
## Loop 13A prefers the dedicated horizon shader, which paints dry/lush meadow
## mottling and dark forest-floor patches from world-space noise instead of one
## flat uniform green. Falls back to the plain matte material if it is absent.
func _make_horizon_material() -> Material:
	if ResourceLoader.exists(HORIZON_TERRAIN_SHADER_PATH):
		var shader := load(HORIZON_TERRAIN_SHADER_PATH) as Shader
		if shader != null:
			var material := ShaderMaterial.new()
			material.shader = shader
			return material
	var fallback := _make_material()
	fallback.roughness = 0.95
	fallback.metallic = 0.0
	return fallback


func _clear() -> void:
	_bohus_ice = null
	for node in _layer_nodes:
		if is_instance_valid(node):
			remove_child(node)
			node.free()
	_layer_nodes.clear()


func _jitter_position(rng: RandomNumberGenerator, ground: Vector3, radius: float) -> Vector3:
	return Vector3(
		ground.x + rng.randf_range(-radius, radius),
		ground.y,
		ground.z + rng.randf_range(-radius, radius)
	)


## Low-frequency deterministic clump field in [0.2, 1.0]. Sampling it as an
## acceptance probability turns uniform vertex picking into natural stands and
## boulder fields instead of evenly spaced rows.
func _clump_density(point: Vector3, site_id: String, salt: float) -> float:
	var seed_phase := float(_site_seed(site_id) % 977) * 0.013 + salt
	var p := Vector2(point.x, point.z)
	var broad := sin(p.x * 0.035 + seed_phase) + sin(p.y * 0.041 - seed_phase * 1.7)
	var fine := sin(p.x * 0.113 + p.y * 0.074 + seed_phase * 0.5)
	var value := 0.5 + 0.25 * broad * 0.5 + 0.15 * fine
	var density := clampf(0.20 + 0.80 * value, 0.0, 1.0)
	if site_id == "bohus_bagaholmen":
		# Push the mid densities apart: dense forest groves against genuinely
		# open grassy clearings, instead of a uniform half-density dusting of
		# trees across the whole island and both riverbanks.
		density = smoothstep(0.20, 0.74, density) * 0.94 + 0.04
	return clampf(density, 0.0, 1.0)


func _on_bohus_front_crag(site_id: String, ground: Vector3, normal: Vector3) -> bool:
	# The hero camera looks in from +X/+Z. Beyond |z| = 74 m the opposite
	# riverbanks begin, so their woodland can still grow on moderate slopes.
	return (
		site_id == "bohus_bagaholmen" and absf(ground.z) < 74.0
		and normal.y < 0.62 and normal.x + normal.z > 0.0
	)


func _tree_site_accept(spot: Vector3, zones: Array, site_id: String) -> bool:
	var point := Vector2(spot.x, spot.z)
	if site_id == "coastal_headland":
		# Reserve the winding walk and the foreground view toward the gatehouse
		# from the south-east. The wider view corridor allows for crown overhang.
		return (
			not _is_excluded_margin(point, zones, 6.0)
			and _coastal_grove_accept(spot)
			and _coastal_footpath_distance(point) >= 4.5
			and _coastal_gatehouse_view_clear(point)
		)
	if site_id == "trakai_island":
		# Keep the Foreburg courtyard, Ducal Palace enclosure, internal moat
		# crossing, and Lake Galvė footbridge landing open while framing the
		# outer island shoreline and satellite islets with deciduous groves.
		if point.x >= -28.0 and point.x <= 20.0 and point.y >= -6.0 and point.y <= 33.0:
			return false
		if point.x >= -18.0 and point.x <= 22.0 and point.y >= -47.0 and point.y <= -13.0:
			return false
		if point.x >= -17.0 and point.x <= 13.0 and point.y >= 31.0 and point.y <= 104.0:
			return false
		return not _is_excluded_margin(point, zones, 2.2)
	var margin := 1.5 if site_id == "lake_island" else 0.0
	return not _is_excluded_margin(point, zones, margin)


func _coastal_gatehouse_view_clear(point: Vector2) -> bool:
	return _distance_squared_to_segment(point, Vector2(4.0, 0.0), Vector2(27.0, 35.0)) >= 49.0


## Phase 34B: deterministic multi-grove mask for the coastal headland. The
## product of two low-frequency waves carves three or four picturesque stands
## out of the residual candidates, so the trees gather into groves framing the
## castle instead of dusting evenly across the open Welsh meadow ring.
func _coastal_grove_accept(point: Vector3) -> bool:
	var grove := 0.5 + 0.5 * sin(point.x * 0.085 + 0.9) * cos(point.z * 0.085 - 0.6)
	return grove >= 0.36


## Organic feather mask for the Bagaholmen tile edge. The on-tile forest belts
## must dissolve across the last 28 m before the ±120 m heightfield boundary, so
## a patchy FBM noise fades acceptance out instead of the woodland ending in a
## crisp rectangular wall of crowns across the plan view — and so the north and
## south banks never read as straight bars of trees.
func _edge_feather_accept(spot: Vector3, rng: RandomNumberGenerator) -> bool:
	var edge_dist := 120.0 - maxf(absf(spot.x), absf(spot.z))
	if edge_dist >= 28.0:
		return true
	var edge_t := clampf(edge_dist / 28.0, 0.0, 1.0)
	# Two noise octaves at different scales so the dissolving edge breaks into
	# groves and peninsulas rather than a straight gradient.
	var coarse := _value_noise(spot.x * 0.031 + 5.0, spot.z * 0.031 - 3.0, 401)
	var fine := _value_noise(spot.x * 0.127 - 9.0, spot.z * 0.127 + 6.0, 811)
	var noise := coarse * 0.68 + fine * 0.32
	var accept := lerpf(0.06, 1.0, smoothstep(0.0, 1.0, edge_t))
	return rng.randf() < accept * (0.35 + 1.05 * noise)


## E2: tree age classes. Uniform scale draws in a narrow band made every
## stand one even height of identical crowns. Returns Vector2(height scale,
## crown width factor) relative to the species' mature band [lo, hi]:
## 14% saplings, 26% young trees, 46% mature, 14% broad veterans. The width
## factor stretches the crown sideways independently of the height, so one
## authored silhouette reads as several trees.
func _tree_age_scale(rng: RandomNumberGenerator, lo: float, hi: float) -> Vector2:
	var roll := rng.randf()
	if roll < 0.14:
		return Vector2(lo * rng.randf_range(0.56, 0.76), rng.randf_range(0.80, 0.98))
	if roll < 0.40:
		return Vector2(lo * rng.randf_range(0.78, 1.0), rng.randf_range(0.86, 1.06))
	if roll < 0.86:
		return Vector2(rng.randf_range(lo, hi), rng.randf_range(0.90, 1.12))
	return Vector2(hi * rng.randf_range(1.0, 1.16), rng.randf_range(1.04, 1.22))


## Yaw, small lean, then a crown-widening scale in the tree's own frame.
func _tree_transform(
	position: Vector3, age: Vector2, rng: RandomNumberGenerator, tilt: float
) -> Transform3D:
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
	if tilt > 0.0:
		var axis := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))
		if axis.length_squared() > 1e-4:
			basis = basis * Basis(axis.normalized(), rng.randf_range(-tilt, tilt))
	var width := age.x * age.y
	return Transform3D(basis * Basis.from_scale(Vector3(width, age.x, width)), position)


## Place one on-tile tree in a random variant layer (falling through to the
## next when full) and record its canopy for the grounding mask. A modulo
## pick cycled the variants in placement order, so neighbours repeated.
func _put_tree(
	layers: Array[MultiMeshInstance3D], counters: PackedInt32Array, spot: Vector3,
	age: Vector2, rng: RandomNumberGenerator, tilt: float
) -> bool:
	var start := rng.randi_range(0, layers.size() - 1)
	for step in range(layers.size()):
		var i := (start + step) % layers.size()
		var mm := layers[i].multimesh
		if counters[i] < mm.instance_count:
			_record_canopy(spot, age.x * sqrt(age.y))
			mm.set_instance_transform(counters[i], _tree_transform(spot, age, rng, tilt))
			counters[i] += 1
			return true
	return false


func _transform_at(
	position: Vector3, scale_value: float, rng: RandomNumberGenerator, tilt: float
) -> Transform3D:
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
	if tilt > 0.0:
		var axis := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))
		if axis.length_squared() > 1e-4:
			basis = basis * Basis(axis.normalized(), rng.randf_range(-tilt, tilt))
	basis = basis.scaled(Vector3.ONE * scale_value)
	return Transform3D(basis, position)


## Phase 38B: tussocks are squashed non-uniformly (a wide cushion with a shorter
## crown), so grass drifts need their own transform builder rather than the
## uniform `_transform_at`. A small lean keeps wind-combed blades off vertical.
func _tuft_transform(
	position: Vector3,
	width: float,
	height: float,
	rng: RandomNumberGenerator,
	tilt: float
) -> Transform3D:
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
	if tilt > 0.0:
		var axis := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))
		if axis.length_squared() > 1e-4:
			basis = basis * Basis(axis.normalized(), rng.randf_range(-tilt, tilt))
	basis = basis.scaled(Vector3(width, height, width))
	return Transform3D(basis, position)


## Phase 38B: cohesive per-drift grass hue. Vertex colours already carry the
## base green, so these multipliers stay near white: lush emerald, sun-warmed
## golden bentgrass and coastal sage-heather. Adjacent drifts pick independently,
## which is what keeps the meadow from flattening into one uniform field.
func _tuft_patch_hue(rng: RandomNumberGenerator) -> Color:
	var roll := rng.randf()
	if roll < 0.42:
		return Color(0.88, 1.02, 0.80)
	if roll < 0.74:
		return Color(1.14, 1.06, 0.74)
	return Color(0.84, 0.94, 0.78)


## One instance colour inside a drift: the shared patch hue with subtle per-tuft
## jitter, so a drift reads as one stand without every tussock matching exactly.
func _tuft_jittered_hue(patch_hue: Color, rng: RandomNumberGenerator) -> Color:
	var jitter := rng.randf_range(0.90, 1.12)
	return Color(patch_hue.r * jitter, patch_hue.g * jitter, patch_hue.b * jitter)


# ---------------------------------------------------------------------------
# Site targets & deterministic seeding
# ---------------------------------------------------------------------------

func _site_seed(site_id: String) -> int:
	# FNV-1a keeps the same site stable across runs and platforms.
	var hash := 2166136261
	for i in range(site_id.length()):
		hash = (hash ^ site_id.unicode_at(i)) & 0xFFFFFFFF
		hash = (hash * 16777619) & 0xFFFFFFFF
	return hash


func _pine_target(site_id: String) -> int:
	# Tiered Nordic spruce/pine: the dark conifer frame around the broadleaf
	# wood on the higher slopes.
	# Phase 21B: Bohus and the lake island carry ~30% more conifers so the crag
	# and back ridge read as dense Nordic forest, not dotted specimens. The
	# coastal headland deliberately keeps its old count: its foreground castle
	# clear-zone and open sea-cliff rim must stay unobstructed.
	# Phase 33B: the Headland foreground thins by ~18% (180 -> 148) so the
	# castle separates cleanly from the tree line and sunlit meadow breathes
	# between the clusters instead of merging into dark shadow pools.
	match site_id:
		"coastal_headland":
			return 105
		"lake_island":
			return 165
		"bohus_bagaholmen":
			return 310
		_:
			return 135


func _birch_target(site_id: String) -> int:
	# Silver birches are an accent among the broadleaf canopy, not the mass.
	match site_id:
		"coastal_headland":
			return 30
		"lake_island":
			return 40
		"bohus_bagaholmen":
			return 50
		_:
			return 35


func _broadleaf_target(site_id: String) -> int:
	# The lush rounded deciduous canopy that defines real Bohus: a deep
	# broadleaf wood on Bagaholmen's lower slopes and both riverbanks, plus a
	# rich mixed wood on the lake island and the promontory.
	match site_id:
		"coastal_headland":
			return 75
		"lake_island":
			return 220
		"bohus_bagaholmen":
			return 285
		_:
			return 155


func _boulder_target(site_id: String) -> int:
	match site_id:
		"coastal_headland":
			return 240
		"lake_island":
			return 200
		"bohus_bagaholmen":
			# Phase 32B: 45% fewer shoreline rocks (260 -> 145). The hero island
			# ring read as a cluttered carpet of flat stepping stones; a handful
			# of massive embedded outcrops with open mossy heath between them
			# gives the crag far more scale and legibility.
			return 145
		_:
			return 220


func _tuft_target(site_id: String) -> int:
	match site_id:
		"coastal_headland":
			# Phase 38B: the headland foreground is now a continuous meadow of
			# overlapping tussock drifts rather than sparse dots, so the budget
			# quadruples (900 -> 3600). One MultiMesh keeps it a single draw call.
			return 3600
		"lake_island":
			return 1550
		"bohus_bagaholmen":
			return 1500
		_:
			return 1400


## How far from the castle centre tufts may carpet the heightfield. The full
## 240 m site is decorated so the opposite riverbanks stay lush all the way to
## the horizon ring.
func _tuft_reach(_site_id: String) -> float:
	return 118.0


# ---------------------------------------------------------------------------
# Castle exclusion zones
# ---------------------------------------------------------------------------

func _build_exclusion_zones(elements: Array, site_id: String = "") -> Array:
	var zones: Array = []
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var element: Dictionary = entry
		var kind := str(element.get("kind", ""))
		if kind == "wall" or kind == "ditch":
			var start: Variant = element.get("start", null)
			var end: Variant = element.get("end", null)
			if start is Vector2 and end is Vector2:
				var half_width := 0.5
				if kind == "wall":
					half_width = float(element.get("thickness", 1.0)) * 0.5
				else:
					half_width = float(element.get("width", element.get("width_m", 2.0))) * 0.5
				zones.append({
					"type": "segment",
					"a": start,
					"b": end,
					"r": half_width + EXCLUSION_PADDING,
				})
			continue
		var centre: Variant = _element_centre(element)
		if centre != null:
			zones.append({
				"type": "circle",
				"c": centre,
				"r": _element_radius(element) + EXCLUSION_PADDING,
			})

	# Intact Bohus Fortress: no woodland may grow inside the outer ramparts or
	# against their foot. The individual wall/tower circles above already clear
	# the masonry, but the wards between them would otherwise still sprout
	# trees; a convex hull of every fortress element plus a 10 m cleared glacis
	# keeps the whole enceinte bare while the wood presses close outside.
	if site_id == "bohus_bagaholmen":
		var hull := _fortress_hull(elements)
		if hull.size() >= 3:
			zones.append({
				"type": "polygon",
				"points": hull,
				"r": FORTRESS_GLACIS,
			})
	return zones


## Tight grass-only exclusions: wall / ditch segments and the masonry footprints
## of towers, keeps, gatehouses and ranges, each padded just 1.2 m. Deliberately
## leaves out the 10 m fortress glacis so Bohus's wards and courtyards stay
## carpeted in 3D meadow and wildflowers right up to the stone.
func _build_grass_exclusion_zones(elements: Array, site_id: String = "") -> Array:
	var zones: Array = []
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var element: Dictionary = entry
		var kind := str(element.get("kind", ""))
		if kind == "wall" or kind == "ditch":
			var start: Variant = element.get("start", null)
			var end: Variant = element.get("end", null)
			if start is Vector2 and end is Vector2:
				var half_width := 0.5
				if kind == "wall":
					half_width = float(element.get("thickness", 1.0)) * 0.5
				else:
					half_width = float(
						element.get("width", element.get("width_m", 2.0))
					) * 0.5
				zones.append({
					"type": "segment",
					"a": start,
					"b": end,
					"r": half_width + GRASS_EXCLUSION_PADDING,
				})
			continue
		if kind in ["tower", "round_tower", "gatehouse", "keep", "range"]:
			var centre: Variant = _element_centre(element)
			if centre is Vector2:
				zones.append({
					"type": "circle",
					"c": centre,
					"r": _element_radius(element) + GRASS_EXCLUSION_PADDING,
				})
	zones.append_array(_paved_yard_zones(site_id))
	return zones


## Trakai's paved Foreburg courtyard, bridgehead apron and inner Ducal Palace
## yard (the terrain shader's trakai_courtyard mask), kept inside the SW
## curtain wall. Cleared of grass blades and boulders.
func _paved_yard_zones(site_id: String) -> Array:
	if site_id != "trakai_island":
		return []
	return [
		{"type": "segment", "a": Vector2(-10.5, 2.0), "b": Vector2(-8.0, 25.5), "r": 11.8},
		{"type": "segment", "a": Vector2(0.0, 5.0), "b": Vector2(7.5, 25.5), "r": 9.8},
		{"type": "circle", "c": Vector2(-2.0, 34.0), "r": 2.4},
		{"type": "segment", "a": Vector2(-2.0, -37.0), "b": Vector2(-2.0, -18.0), "r": 8.0},
	]


## Tight cliff-slab exclusions: walls, towers, keeps, gatehouses and ranges
## padded just 2.2 m so a 5 m granite slab can lie right up against the crag
## foot without ever clipping through masonry or a courtyard.
func _build_cliff_exclusion_zones(elements: Array) -> Array:
	var zones: Array = []
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var element: Dictionary = entry
		var kind := str(element.get("kind", ""))
		if kind == "wall":
			var start: Variant = element.get("start", null)
			var end: Variant = element.get("end", null)
			if start is Vector2 and end is Vector2:
				var half_width := float(element.get("thickness", 1.0)) * 0.5
				zones.append({
					"type": "segment",
					"a": start,
					"b": end,
					"r": half_width + 2.2,
				})
			continue
		if kind in ["tower", "round_tower", "gatehouse", "keep", "range"]:
			var centre: Variant = _element_centre(element)
			if centre is Vector2:
				zones.append({
					"type": "circle",
					"c": centre,
					"r": _element_radius(element) + 2.2,
				})
	return zones


## True 3D fractured granite ledge fields (Phase 8B). Five modular silhouettes
## (see `_cliff_slab_profile`) chain into overlapping stepped clusters so the
## crag reads as bold, hand-placed bedrock terraces. Bohus gets a 338-372 ledge
## blanket across its whole camera-facing grey mound; the Headland gets 168-196
## sea-cliff ledges breaking its turf into the water.
func _scatter_cliff_outcrops(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	site_id: String,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	var slab_target := 0
	var bohus := site_id == "bohus_bagaholmen"
	var coastal := site_id == "coastal_headland"
	match site_id:
		"bohus_bagaholmen":
			# Phase 32B: 440 -> 242 ledges (~45% fewer). Massive embedded
			# outcrops with open mossy heath between them read as real crag;
			# a 440-ledge blanket read as a cluttered field of flat plates.
			slab_target = 242
		"coastal_headland":
			slab_target = rng.randi_range(168, 196)
		"lake_island":
			slab_target = 96
	if slab_target <= 0 or _cliff_slab_meshes.is_empty():
		return
	var cluster_target := maxi(1, int(ceil(float(slab_target) / 3.5)))
	var material := _make_cliff_rock_material(water_level)
	_cliff_season_material = material
	# One MultiMesh layer per silhouette so all five shapes appear on screen.
	var mms: Array = []
	var placed_per: Array = []
	for v in range(_cliff_slab_meshes.size()):
		var layer := _create_layer(
			"CliffSlabs%d" % v, _cliff_slab_meshes[v], material, slab_target, false
		)
		# Outcrops are static GI contributors: they ground the crag in ambient
		# light and cast real shadows across the turf.
		layer.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mms.append(layer.multimesh)
		placed_per.append(0)
	var total_placed := 0
	var clusters := 0
	# Bohus: bucket crag vertices into evenly spaced height tiers so successive
	# terrace bands climb the entire visible crag instead of clumping wherever
	# the random vertex draw happens to land.
	var bohus_tiers: Array = []
	if bohus:
		var tier_count := 12
		var tier_lo := water_level + 2.0
		var tier_hi := water_level + 23.0
		for ti in range(tier_count):
			var y0 := lerpf(tier_lo, tier_hi, float(ti) / float(tier_count))
			var y1 := lerpf(tier_lo, tier_hi, float(ti + 1) / float(tier_count))
			var bucket: Array[int] = []
			for vi in range(verts.size()):
				var bucket_normal_y := normals[vi].y
				if bucket_normal_y < 0.20 or bucket_normal_y > 0.88:
					continue
				var vy := verts[vi].y
				if vy >= y0 and vy < y1:
					bucket.append(vi)
			if not bucket.is_empty():
				bohus_tiers.append(bucket)
	for _i in range(cluster_target * 260):
		if total_placed >= slab_target or clusters >= cluster_target:
			break
		var index := 0
		if bohus and not bohus_tiers.is_empty():
			var tier: Array = bohus_tiers[clusters % bohus_tiers.size()]
			if tier.is_empty():
				continue
			index = int(tier[rng.randi_range(0, tier.size() - 1)])
		else:
			index = rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		var normal_y := normal.y
		var slope := (
			sqrt(normal.x * normal.x + normal.z * normal.z) / maxf(normal_y, 0.08)
		)
		if bohus:
			# Blanket the smooth grey crag: relaxed 0.20..0.88 normal band so
			# moderate-to-steep faces across the whole scenic mound accept
			# ledges, instead of only near-vertical rim fragments.
			if normal_y < 0.20 or normal_y > 0.88:
				continue
			# The Hero crag runs from the waterline all the way up to the
			# curtain-wall foot at ~24.5 m. Cover that full slope, not just the
			# bottom 13 m, so stepped granite ledges climb the whole mound.
			if ground.y < water_level + 1.0 or ground.y > water_level + 24.5:
				continue
			if slope < 0.20:
				continue
		elif coastal:
			# Sea cliffs: gentle-to-steep coastal drop-offs at the water line so
			# the green headland visibly breaks over sculpted grey ledges.
			if ground.y < water_level - 0.6 or ground.y > water_level + 5.0:
				continue
			if normal_y < 0.12:
				continue
			if slope < 0.12:
				continue
		else:
			if normal_y >= 0.86 or normal_y <= 0.08:
				continue
			if ground.y < water_level - 0.8 or ground.y > water_level + 17.0:
				continue
		var spot := _jitter_position(rng, ground, 0.7)
		# Phase 32B: coastal outcrops (and their slab clusters) sway up to 2.2 m
		# along the contour so the sea-cliff edge never lines up like a kerb.
		if coastal:
			var coast_down := Vector2(normal.x, normal.z)
			if coast_down.length_squared() < 1e-6:
				coast_down = Vector2(1.0, 0.0)
			coast_down = coast_down.normalized()
			var coast_across := Vector2(-coast_down.y, coast_down.x)
			spot += Vector3(
				coast_across.x * rng.randf_range(-2.2, 2.2),
				0.0,
				coast_across.y * rng.randf_range(-2.2, 2.2)
			)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue

		# Step downhill along the terrain gradient: the horizontal part of the
		# surface normal points downslope, and its magnitude gives the slope.
		var down := Vector2(normal.x, normal.z)
		if down.length_squared() < 1e-6:
			down = Vector2(1.0, 0.0)
		down = down.normalized()
		var lateral := Vector2(-down.y, down.x)
		# Build this cluster's slab positions. Bohus terraces stride laterally
		# ALONG THE CONTOUR so each band becomes one wide, continuous horizontal
		# granite shelf wrapping the crag, instead of a narrow stack of pillars
		# marching downhill. Every other site keeps its downhill cascade.
		var positions: Array[Vector3] = []
		if bohus:
			var slabs := rng.randi_range(3, 4)
			# Wider strides between fewer, larger outcrops leave strips of turf
			# and heath visible between the granite shelves.
			var lateral_step := rng.randf_range(2.6, 4.6)
			var terrace_y := spot.y
			var start_offset := -lateral_step * float(slabs - 1) * 0.5
			for s in range(slabs):
				var contour_offset := start_offset + lateral_step * float(s)
				positions.append(Vector3(
					spot.x + lateral.x * contour_offset,
					terrace_y + rng.randf_range(-0.45, 0.45),
					spot.z + lateral.y * contour_offset
				))
		else:
			var slabs := rng.randi_range(3, 5)
			var cursor := spot
			var step := rng.randf_range(0.55, 1.05)
			for _slab in range(slabs):
				var across_max := 2.2 if coastal else 0.9
				var across := rng.randf_range(-across_max, across_max)
				positions.append(Vector3(
					cursor.x + lateral.x * across,
					cursor.y,
					cursor.z + lateral.y * across
				))
				# Advance the next slab down the slope so the cluster cascades into
				# continuous, overlapping stepped ledges.
				cursor = Vector3(
					cursor.x + down.x * step,
					cursor.y - maxf(slope, 0.2) * step,
					cursor.z + down.y * step
				)
				step = rng.randf_range(0.55, 1.05)

		for _slab in range(positions.size()):
			if total_placed >= slab_target:
				break
			var position := positions[_slab]
			var variant := rng.randi_range(0, _cliff_slab_meshes.size() - 1)
			var profile := _cliff_slab_profile(variant)
			var mesh_height: float = float((profile["heights"] as Array)[-1])
			var mesh_width: float = float(profile["half_x"]) * 2.0
			var mesh_depth: float = float(profile["half_z"]) * 2.0
			# Bohus bedrock ribs: larger outcrops stride 2.6-4.6 m laterally so
			# adjacent slabs still overlap into rugged fractured bands that
			# follow the island contour, while turf shows between the bands.
			var target_width := rng.randf_range(2.4, 5.0)
			var target_height := rng.randf_range(1.3, 2.8)
			var target_depth := 0.0
			if bohus:
				# Phase 32B: each surviving Bohus outcrop is 1.45-1.95x wider and
				# deeper, and 1.55x+ taller, so it reads as a massive craggy
				# Nordic granite bedrock shoulder with real vertical relief, not
				# a flat lily-pad plate skimmed over the turf.
				target_width = rng.randf_range(4.2, 7.6) * rng.randf_range(1.45, 1.95)
				target_height = rng.randf_range(1.8, 3.0) * rng.randf_range(1.55, 1.85)
				target_depth = rng.randf_range(2.8, 4.4) * rng.randf_range(1.45, 1.95)
			elif coastal:
				# Coastal ledges break up into visibly varied sizes along the
				# sea-washed edge instead of one repeated rock module.
				var ledge_vary := rng.randf_range(0.70, 1.80)
				target_width = rng.randf_range(2.8, 5.0) * ledge_vary
				target_height = rng.randf_range(1.6, 2.8) * ledge_vary
			var sx := target_width / maxf(mesh_width, 0.1)
			var sy := target_height / maxf(mesh_height, 0.1)
			var sz := sx * rng.randf_range(0.85, 1.15)
			if bohus:
				sz = target_depth / maxf(mesh_depth, 0.1)
			var slab_scale := Vector3(sx, sy, sz)
			# Phase 11B: Bohus slabs tilt 40% into the crag slope so their tops
			# follow the granite's natural dip instead of reading as flat,
			# floating lilypads; other sites keep their subtle 14% bed.
			var up_tilt := 0.40 if bohus else 0.14
			var up := Vector3.UP.lerp(normal, up_tilt).normalized()
			var align := Basis.IDENTITY
			var tilt_axis := Vector3.UP.cross(up)
			if tilt_axis.length_squared() > 1e-8:
				align = Basis(tilt_axis.normalized(), Vector3.UP.angle_to(up))
			var yaw := atan2(normal.x, normal.z) + rng.randf_range(-0.35, 0.35)
			var basis := (align * Basis(Vector3.UP, yaw)).scaled(slab_scale)
			# Phase 11B: Bohus outcrops sink DEEP into the crag (44-58% of their
			# height + 0.25 m) and only creep a subtle 0.35-0.85 m downslope, so
			# each rock emerges organically from the granite instead of
			# cantilevering out like a mushroom-cap disc. The Headland shore
			# keeps its prouder 0.8-1.4 m push.
			var sink := target_height * rng.randf_range(0.18, 0.28)
			var outward_push := 0.0
			if bohus:
				# Phase 32B: keep the Phase 18A 0.42 m embed and deepen it by a
				# further 0.35 m, so the larger outcrops sit even more firmly in
				# the crag slope as fractured bedrock rather than perched slabs.
				sink = target_height * rng.randf_range(0.44, 0.58) + 0.25 + 0.42 + 0.35
				outward_push = rng.randf_range(0.35, 0.85)
			elif coastal:
				# Deeper burial breaks the tidy ledge line into outcrops bedded
				# down into the headland turf.
				sink = target_height * rng.randf_range(0.30, 0.45) + 0.20
				outward_push = rng.randf_range(0.8, 1.4)
			var slab_position := position + Vector3(
				down.x, 0.0, down.y
			) * outward_push
			var collar_radius := clampf(2.5 + target_width * 0.25, 3.2, 5.5)
			_cliff_stamps.append(Vector3(slab_position.x, slab_position.z, collar_radius))
			var mm: MultiMesh = mms[variant]
			var slot: int = int(placed_per[variant])
			mm.set_instance_transform(
				slot, Transform3D(basis, slab_position - Vector3(0.0, sink, 0.0))
			)
			var tint := rng.randf_range(0.95, 1.07)
			mm.set_instance_color(slot, Color(
				tint * rng.randf_range(0.96, 1.02),
				tint,
				tint * rng.randf_range(0.96, 1.02)
			))
			placed_per[variant] = slot + 1
			total_placed += 1
		clusters += 1
	for v in range(mms.size()):
		var mm: MultiMesh = mms[v]
		mm.visible_instance_count = int(placed_per[v])
	_counts["cliff_slabs"] = total_placed


## Tiny Glade wall dressing (Phase 8B, reworked in Phase 32B). Wall ivy now grows
## as a handful of organic climbing clusters: each selected root spot on a wall
## or tower base sends 2-3 slightly overlapping shoots up the stone together,
## leaving the remaining wall faces genuinely clean. Every anchor sits on the
## ground/plinth band (0.25-2.8 m above the wall or tower base), never floating
## as an isolated mid-wall polka dot. Flowering mossy shrubs still nestle along
## wall feet, tower corners and rocky cliff rims. Everything is seeded from the
## per-site RNG so a reload shows the identical dressing. Each patch is
## anchored on the masonry face and carries a shallow relief of folded leaves.
func _scatter_wall_ivy_and_shrubs(
	elements: Array,
	terrain_mesh: ArrayMesh,
	site_id: String,
	rng: RandomNumberGenerator
) -> void:
	var walls: Array = []
	var towers: Array = []
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var element: Dictionary = entry
		var kind := str(element.get("kind", ""))
		if kind == "wall":
			var start: Variant = element.get("start", null)
			var end: Variant = element.get("end", null)
			if start is Vector2 and end is Vector2:
				if (end as Vector2).distance_to(start as Vector2) > 0.9:
					walls.append(element)
		elif kind in ["tower", "round_tower"]:
			var centre: Variant = element.get("center", null)
			if centre is Vector2:
				towers.append(element)

	# Phase 32B: these are ROOT CLUSTER counts, not single trails. Each root
	# spawns 2-3 overlapping shoots, so 24 clusters on Bohus still produce ~60
	# vine columns, gathered into believable climbing patches.
	var ivy_target := 17
	match site_id:
		"bohus_bagaholmen":
			ivy_target = 24
		"coastal_headland":
			ivy_target = 14
	# The showcase cameras orbit from HOME_YAW = 0.65 rad, so the camera sits on
	# the +x/+z side of the castle. Round-tower trails are therefore biased to
	# that facing half instead of scattered uniformly round the drum.
	var front_angle := PI * 0.5 - 0.65
	# Spare slots guarantee clustered climbing growth on every round tower.
	# Preserve the leaf shader’s packed per-vertex AO, sway and jitter channels.
	var ivy_capacity := ivy_target * 3 + towers.size() * 9 + 10
	var ivy_layers: Array[MultiMeshInstance3D] = []
	for variant in range(_ivy_patch_meshes.size()):
		ivy_layers.append(_create_layer(
			"WallIvy_%d" % variant,
			_ivy_patch_meshes[variant],
			null,
			ivy_capacity,
			# Godot 4.8 directional contact shadows ground the ivy on the wall
			# face; casting into the 4-split shadow map only added speckled acne.
			false, false
		))
	var ivy_counters := PackedInt32Array()
	ivy_counters.resize(ivy_layers.size())
	var coastal := site_id == "coastal_headland"
	var shrub_target := 465 if coastal else 75
	var shrub_layer := _create_layer("WallShrubs", _shrub_mesh, null, shrub_target, false)
	var shrub_mm := shrub_layer.multimesh
	var castle_centre: Variant = _castle_centre(elements)
	var ivy_placed := 0
	if not walls.is_empty() or not towers.is_empty():
		for _attempt in range(900):
			if ivy_placed >= ivy_target * 3:
				break
			var on_wall := not walls.is_empty() and (
				towers.is_empty() or rng.randf() < 0.62
			)
			var base_position := Vector3.ZERO
			var tangent := Vector2.RIGHT
			var yaw := 0.0
			var on_round_plinth := false
			if on_wall:
				var wall: Dictionary = _pick_wall_by_length(walls, rng)
				var a: Vector2 = wall.get("start", Vector2.ZERO)
				var b: Vector2 = wall.get("end", Vector2.ZERO)
				var direction := (b - a).normalized()
				if direction.length_squared() < 1e-6:
					continue
				var t := rng.randf_range(0.06, 0.94)
				var along := a.lerp(b, t)
				var perp := Vector2(-direction.y, direction.x)
				# Curtain walls are dressed on their outward-facing face, with
				# the occasional cluster on the courtyard side for depth.
				if castle_centre is Vector2:
					var away := (a.lerp(b, 0.5) - (castle_centre as Vector2))
					if perp.dot(away) < 0.0:
						perp = -perp
				var side := 1.0 if rng.randf() < 0.84 else -1.0
				var outward := perp * side
				var thickness := float(wall.get("thickness", 1.0))
				var offset := thickness * 0.5
				var base_y := lerpf(
					float(wall.get("start_y", wall.get("base_y", 0.0))),
					float(wall.get("end_y", wall.get("base_y", 0.0))),
					t
				)
				base_position = Vector3(
					along.x + outward.x * offset,
					base_y,
					along.y + outward.y * offset
				)
				tangent = direction
				yaw = atan2(outward.x, outward.y)
			else:
				var tower: Dictionary = towers[rng.randi_range(0, towers.size() - 1)]
				var centre: Vector2 = tower.get("center", Vector2.ZERO)
				var radius := float(tower.get("radius", 1.0))
				var angle := rng.randf_range(0.0, TAU)
				var outward := Vector2(cos(angle), sin(angle))
				var base_y := float(tower.get("base_y", 0.0))
				var offset := radius
				on_round_plinth = str(tower.get("plan", "round")) == "round"
				base_position = Vector3(
					centre.x + outward.x * offset,
					base_y,
					centre.y + outward.y * offset
				)
				tangent = Vector2(-outward.y, outward.x)
				yaw = atan2(outward.x, outward.y)

			# Phase 32B: one root spot, 2-3 shoots rising together. The anchor
			# always sits on the ground/plinth band 0.25..2.8 m above the base
			# (weighted low), so ivy visibly grows out of the soil or plinth top
			# and never appears as an isolated floating mid-wall decal.
			var shoots := rng.randi_range(2, 3)
			var height_offset := lerpf(0.25, 2.8, pow(rng.randf(), 1.70))
			# Phase 34B: only the Headland's ROUND drum towers flare into a
			# sloped plinth coping, so only those vines start just above the
			# collar. D-shaped and square towers keep their flat footings and
			# anchor right in the soil (base_y + 0.25..0.55) with no float gap;
			# the plinth-level greenery is left to the 3D WallShrubs.
			if site_id == "coastal_headland" and on_round_plinth:
				height_offset = 2.85 + pow(rng.randf(), 1.40) * 0.70
			elif site_id == "coastal_headland" and not on_wall:
				height_offset = rng.randf_range(0.25, 0.55)
			# Phase 34B: vary each root cluster's height and width so adjacent
			# vine columns read as different plants, not parallel cutouts.
			var cluster_y_scale := rng.randf_range(0.55, 1.35)
			var cluster_x_scale := rng.randf_range(0.72, 1.35)
			for shot in range(shoots):
				if ivy_placed >= ivy_capacity:
					break
				var frac := 0.0
				if shoots > 1:
					frac = float(shot) / float(shoots - 1) - 0.5
				var lateral := (
					frac * rng.randf_range(0.55, 1.20) + rng.randf_range(-0.10, 0.10)
				)
				var basis := Basis(Vector3.UP, yaw)
				basis = basis * Basis(Vector3.BACK, rng.randf_range(-0.13, 0.13))
				# Cluster-scale variation with a little per-shoot jitter keeps
				# every column's silhouette genuinely different.
				var across_scale := cluster_x_scale * rng.randf_range(0.94, 1.06)
				basis = basis.scaled_local(Vector3(
					across_scale,
					cluster_y_scale * rng.randf_range(0.92, 1.08),
					1.0
				))
				var piece := base_position + Vector3(
					tangent.x * lateral,
					height_offset + rng.randf_range(-0.06, 0.10),
					tangent.y * lateral
				)
				_put_ivy(ivy_layers, ivy_counters, Transform3D(basis, piece))
				ivy_placed += 1

	# Dedicated round-tower pass: 2-3 clustered growths per drum, spread across
	# the CAMERA-FACING half so Fars Hatt, the Bohus front towers and the
	# Headland front drums all wear unmistakable vine patches. Each cluster is
	# 2-3 shoots rooted together at the drum base and aligned with the
	# tangent of the curved stone face. The rest of the drum stays bare stone.
	for tower in towers:
		var tower_centre: Vector2 = tower.get("center", tower.get("centre", Vector2.ZERO))
		var radius := float(tower.get("radius", 1.0))
		var base_y := float(tower.get("base_y", 0.0))
		var clusters := rng.randi_range(2, 3)
		for cluster in range(clusters):
			if ivy_placed >= ivy_capacity:
				break
			var spread := lerpf(
				-1.05, 1.05,
				(float(cluster) + rng.randf_range(0.15, 0.85)) / float(clusters)
			)
			var angle := front_angle + spread
			var outward := Vector2(cos(angle), sin(angle))
			var tangent := Vector2(-outward.y, outward.x)
			var offset := radius
			var base_position := Vector3(
				tower_centre.x + outward.x * offset,
				base_y,
				tower_centre.y + outward.y * offset
			)
			var yaw := atan2(outward.x, outward.y)
			var shoots := rng.randi_range(2, 3)
			var height_offset := lerpf(0.25, 2.6, pow(rng.randf(), 1.70))
			# Phase 34B: only the flared ROUND drum towers need the vine lifted
			# above their sloped plinth coping (base_y + 2.85). D-shaped and
			# square towers have flat footings, so their ivy roots directly in
			# the soil (base_y + 0.25..0.55) with no floating gap.
			var tower_round := str(tower.get("plan", "round")) == "round"
			if site_id == "coastal_headland" and tower_round:
				height_offset = 2.85 + pow(rng.randf(), 1.40) * 0.80
			elif site_id == "coastal_headland":
				height_offset = rng.randf_range(0.25, 0.55)
			# Phase 34B: per-cluster height and width variation breaks up the
			# old row of identical parallel columns.
			var cluster_y_scale := rng.randf_range(0.55, 1.35)
			var cluster_x_scale := rng.randf_range(0.72, 1.35)
			for shot in range(shoots):
				if ivy_placed >= ivy_capacity:
					break
				var frac := 0.0
				if shoots > 1:
					frac = float(shot) / float(shoots - 1) - 0.5
				var lateral := (
					frac * rng.randf_range(0.45, 0.95) + rng.randf_range(-0.08, 0.08)
				)
				var shot_angle := angle + lateral / maxf(radius, 1.5)
				var shot_outward := Vector2(cos(shot_angle), sin(shot_angle))
				var shot_yaw := atan2(shot_outward.x, shot_outward.y)
				var basis := Basis(Vector3.UP, shot_yaw + rng.randf_range(-0.025, 0.025))
				basis = basis * Basis(Vector3.BACK, rng.randf_range(-0.10, 0.10))
				var across_scale := cluster_x_scale * rng.randf_range(0.94, 1.06)
				basis = basis.scaled_local(Vector3(
					across_scale,
					cluster_y_scale * rng.randf_range(0.92, 1.08),
					1.0
				))
				var piece := Vector3(
					tower_centre.x + shot_outward.x * (radius - 0.05),
					base_y + height_offset + rng.randf_range(-0.06, 0.10),
					tower_centre.y + shot_outward.y * (radius - 0.05)
				)
				_put_ivy(ivy_layers, ivy_counters, Transform3D(basis, piece))
				ivy_placed += 1
	for variant in range(ivy_layers.size()):
		ivy_layers[variant].multimesh.visible_instance_count = ivy_counters[variant]
	_counts["ivy"] = ivy_placed

	# Wider coastal belts tuck bronze bracken and heather around the wall feet
	# and plinths. The remaining shrubs settle where turf meets crag.
	var shrub_scale_min := 0.75 if coastal else 0.82
	var shrub_scale_max := 1.85 if coastal else 1.20
	var shrub_placed := 0
	var zones := _build_grass_exclusion_zones(elements)
	if not walls.is_empty() or not towers.is_empty():
		var footing_target := 390 if coastal else shrub_target
		for _attempt in range(1800 if coastal else 900):
			if shrub_placed >= footing_target:
				break
			var on_wall := not walls.is_empty() and (
				towers.is_empty() or rng.randf() < (0.68 if coastal else 0.58)
			)
			var position := Vector3.ZERO
			if on_wall:
				var wall: Dictionary = _pick_wall_by_length(walls, rng)
				var a: Vector2 = wall.get("start", Vector2.ZERO)
				var b: Vector2 = wall.get("end", Vector2.ZERO)
				var direction := (b - a).normalized()
				if direction.length_squared() < 1e-6:
					continue
				var t := rng.randf_range(0.04, 0.96)
				var along := a.lerp(b, t)
				var perp := Vector2(-direction.y, direction.x)
				if castle_centre is Vector2:
					var away := (a.lerp(b, 0.5) - (castle_centre as Vector2))
					if perp.dot(away) < 0.0:
						perp = -perp
				var side := 1.0 if rng.randf() < 0.86 else -1.0
				var outward := perp * side
				if coastal:
					var drift := _value_noise(along.x * 0.34, along.y * 0.34, 173)
					if rng.randf() > lerpf(0.30, 0.98, smoothstep(0.22, 0.74, drift)):
						continue
				var thickness := float(wall.get("thickness", 1.0))
				var offset := thickness * 0.5 + rng.randf_range(0.16, 1.32 if coastal else 0.74)
				var base_y := lerpf(
					float(wall.get("start_y", wall.get("base_y", 0.0))),
					float(wall.get("end_y", wall.get("base_y", 0.0))),
					t
				)
				position = Vector3(
					along.x + outward.x * offset,
					base_y,
					along.y + outward.y * offset
				)
			else:
				var tower: Dictionary = towers[rng.randi_range(0, towers.size() - 1)]
				var centre: Vector2 = tower.get("center", Vector2.ZERO)
				var radius := float(tower.get("radius", 1.0))
				var angle := rng.randf_range(0.0, TAU)
				var outward := Vector2(cos(angle), sin(angle))
				var offset := radius + rng.randf_range(0.16, 0.72)
				position = Vector3(
					centre.x + outward.x * offset,
					float(tower.get("base_y", 0.0)),
					centre.y + outward.y * offset
				)
			shrub_placed = _place_wall_shrub(
				shrub_mm, shrub_placed, position, rng,
				shrub_scale_min, shrub_scale_max, coastal, true
			)

	# Phase 25B: Headland-specific lush grounding. The flared plinths widen each
	# tower foot by up to ~0.55 m, so a dedicated coastal pass packs big dark-
	# emerald and sunlit-olive bushes tightly against every drum base, wall
	# footing and the foreground shoulder, rooting the towers organically into
	# coastal scrub and breaking up the bare seaward slope.
	if coastal:
		for tower in towers:
			if shrub_placed >= shrub_target:
				break
			var tower_centre: Vector2 = tower.get(
				"center", tower.get("centre", Vector2.ZERO)
			)
			var tower_radius := float(tower.get("radius", 1.0))
			var tower_y := float(tower.get("base_y", 0.0))
			var per_tower := rng.randi_range(6, 10)
			for _j in range(per_tower):
				if shrub_placed >= shrub_target:
					break
				# Bias the ring slightly toward the camera-facing half.
				var angle := rng.randf_range(-1.35, 1.35) + 0.65
				var outward := Vector2(cos(angle), sin(angle))
				# Clear of the flared plinth skirt, hugging the footing seam.
				var offset := tower_radius + rng.randf_range(0.62, 2.20)
				var bush := Vector3(
					tower_centre.x + outward.x * offset,
					tower_y + rng.randf_range(-0.12, 0.06),
					tower_centre.y + outward.y * offset
				)
				if _is_excluded(Vector2(bush.x, bush.z), zones):
					continue
				shrub_placed = _place_wall_shrub(
					shrub_mm, shrub_placed, bush, rng,
					shrub_scale_min, shrub_scale_max, true, true
				)

	# Rocky cliff rims: a sparse pass over the steep heightfield shoulder fills
	# any remaining shrub budget with mossy bushes tucked into the crag itself.
	if shrub_placed < shrub_target and terrain_mesh != null:
		if terrain_mesh.get_surface_count() > 0:
			var arrays: Array = terrain_mesh.surface_get_arrays(0)
			if arrays.size() > Mesh.ARRAY_NORMAL:
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				if normals.size() == verts.size() and not verts.is_empty():
					var stride := maxi(1, int(verts.size() / 900))
					var rim: Array = []
					for index in range(0, verts.size(), stride):
						var normal := normals[index]
						if normal.y < 0.30 or normal.y > 0.68:
							continue
						rim.append(index)
					if not rim.is_empty():
						var cursor := rng.randi_range(0, rim.size() - 1)
						var scanned := 0
						while (
							shrub_placed < shrub_target
							and scanned < rim.size()
						):
							var rim_index: int = rim[cursor]
							var vertex: Vector3 = verts[rim_index]
							cursor = (cursor + 1) % rim.size()
							scanned += 1
							if _is_excluded(Vector2(vertex.x, vertex.z), zones):
								continue
							var spot := _jitter_position(rng, vertex, 0.6)
							shrub_placed = _place_wall_shrub(
								shrub_mm, shrub_placed, spot - Vector3(0.0, 0.08, 0.0), rng,
								shrub_scale_min, shrub_scale_max, coastal
							)

	# Phase 25B: any remaining coastal budget thickens the foreground hillside
	# ditch on the camera-facing (+x/+z) shoulder below the Headland, so the
	# slope reads as windswept coastal scrub rather than a bare green sheet.
	if coastal and shrub_placed < shrub_target and terrain_mesh != null:
		if terrain_mesh.get_surface_count() > 0:
			var ditch_arrays: Array = terrain_mesh.surface_get_arrays(0)
			if ditch_arrays.size() > Mesh.ARRAY_NORMAL:
				var ditch_verts: PackedVector3Array = ditch_arrays[Mesh.ARRAY_VERTEX]
				var ditch_normals: PackedVector3Array = ditch_arrays[Mesh.ARRAY_NORMAL]
				if ditch_normals.size() == ditch_verts.size() and not ditch_verts.is_empty():
					var forward := Vector2(0.605, 0.796)
					var origin: Vector2 = (
						castle_centre if castle_centre is Vector2 else Vector2.ZERO
					)
					var ditch_stride := maxi(1, int(ditch_verts.size() / 1600))
					for index in range(0, ditch_verts.size(), ditch_stride):
						if shrub_placed >= shrub_target:
							break
						var normal := ditch_normals[index]
						if normal.y < 0.34 or normal.y > 0.86:
							continue
						var vertex: Vector3 = ditch_verts[index]
						var planar := Vector2(vertex.x, vertex.z) - origin
						if planar.dot(forward) < 6.0:
							continue
						var dist := planar.length()
						if dist < 14.0 or dist > 92.0:
							continue
						if rng.randf() > 0.55:
							continue
						if _is_excluded(Vector2(vertex.x, vertex.z), zones):
							continue
						var spot := _jitter_position(rng, vertex, 0.9)
						shrub_placed = _place_wall_shrub(
							shrub_mm, shrub_placed, spot - Vector3(0.0, 0.08, 0.0), rng,
							shrub_scale_min, shrub_scale_max, true
						)
	shrub_mm.visible_instance_count = shrub_placed
	_counts["shrubs"] = shrub_placed


## Low heath follows the island's green inclines and crag shelves, leaving
## room for exposed granite and the walking route to the jetty.
func _scatter_bohus_heath(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	if verts.is_empty() or normals.size() != verts.size():
		return
	# E1: 2500 -> 1700 heath cushions. The evenly sprinkled bright sprigs
	# read as confetti between the shore rocks.
	var shrub_target := 1700
	var tuft_target := 5800
	# E1: ~600 scanned rocks in noise-masked clusters (anchor + satellites)
	# replace the 980 faceted spheres that carpeted the shore evenly.
	var shore_boulder_target := 760
	var shrub_mm := _create_layer(
		"BohusHeath", _shrub_mesh, null, shrub_target, false
	).multimesh
	var tuft_mm := _create_layer(
		"BohusHeathTufts", _tuft_mesh, _make_tuft_material(), tuft_target, false
	).multimesh
	# The scans take the triplanar cliff material so they share the slabs'
	# moss caps, wet waterline and winter snow.
	var rock_mat: Material = _cliff_season_material if _cliff_season_material != null else _make_material()
	var rubble := _create_rock_set("BohusCreviceRubble", rock_mat, 640, false)
	var shore := _create_rock_set("BohusShorelineBoulders", rock_mat, 300, true)
	var shore_small := _create_rock_set("BohusShorelineStones", rock_mat, shore_boulder_target, false)
	var cobble_placed := 0
	var shrub_placed := 0
	var tuft_placed := 0
	var shore_placed := 0
	var path_a := Vector2(13.0, 24.0)
	var path_b := Vector2(18.0, 44.0)
	var candidates := PackedInt32Array()
	var shore_candidates := PackedInt32Array()
	for i in range(verts.size()):
		var v := verts[i]
		if absf(v.x) > 84.0 or absf(v.z) > 84.0:
			continue
		var steep_skirt := normals[i].y < 0.72 and v.y <= water_level + 8.5
		if v.y >= water_level - 0.15 and (v.y <= water_level + 3.6 or steep_skirt):
			shore_candidates.append(i)
		if absf(v.x) > 80.0 or absf(v.z) > 80.0:
			continue
		if v.y < water_level + 0.30 or v.y > water_level + 23.0:
			continue
		if normals[i].y < 0.18:
			continue
		candidates.append(i)

	# Shoreline and lower cliff-skirt boulders anchoring the crag into the
	# river. A low-frequency mask gathers them into rock fields with bare
	# wet shore between; each field is an anchor boulder with smaller
	# satellites, sizes drawn from a power law (many small, few massive).
	var shore_seed := _site_seed("bohus_bagaholmen") + 311
	var granite := Color(GRANITE_MID.r, GRANITE_MID.g, GRANITE_MID.b)
	while not shore_candidates.is_empty() and shore_placed < shore_boulder_target:
		var spick := rng.randi_range(0, shore_candidates.size() - 1)
		var sidx := shore_candidates[spick]
		shore_candidates[spick] = shore_candidates[shore_candidates.size() - 1]
		shore_candidates.resize(shore_candidates.size() - 1)
		var sv := verts[sidx]
		var sn := normals[sidx]
		var splanar := Vector2(sv.x, sv.z)
		if _distance_squared_to_segment(splanar, path_a, path_b) < 2.2 * 2.2:
			continue
		if _is_excluded_margin(splanar, zones, 0.8):
			continue
		var field := _value_noise(splanar.x * 0.055, splanar.y * 0.055, shore_seed)
		var in_field := field > 0.36
		# Outside the fields only an occasional lone rock survives.
		if not in_field and rng.randf() > 0.16:
			continue
		var anchor := _rock_size(rng, 2.0, 6.0, 1.3) if in_field else _rock_size(rng, 1.3, 2.8, 1.8)
		var satellites := rng.randi_range(2, 4) if in_field else rng.randi_range(0, 1)
		shore_placed += _place_rock_cluster(
			shore, sv, sn, anchor, satellites, Vector2(0.18, 0.32), granite, rng,
			zones, water_level - 0.35, shore_small, 2.2
		)

	# Dense sunlit mossy heather & wild-grass carpet across the crag slopes,
	# jittered off the terrain vertex grid so lower slopes read as lush living
	# coastal heath instead of dark dots on bare brown terrain.
	var seed_value := _site_seed("bohus_bagaholmen")
	while not candidates.is_empty() and shrub_placed < shrub_target:
		var pick := rng.randi_range(0, candidates.size() - 1)
		var index := candidates[pick]
		candidates[pick] = candidates[candidates.size() - 1]
		candidates.resize(candidates.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		var planar := Vector2(ground.x, ground.z)
		var drift := _value_noise(planar.x * 0.20, planar.y * 0.20, seed_value)
		var crag := normal.y < 0.74
		var low_shore := ground.y < water_level + 14.0
		var threshold := rng.randf_range(0.30, 0.60) - (0.24 if crag else 0.0) - (0.22 if low_shore else 0.0)
		if drift < threshold:
			continue
		if _distance_squared_to_segment(planar, path_a, path_b) < 1.6 * 1.6:
			continue
		if _is_excluded_margin(planar, zones, 1.0):
			continue

		var cushion_reps := 4 if (crag and low_shore) else 1
		for rep in range(cushion_reps):
			if shrub_placed >= shrub_target:
				break
			var coff := Vector2.ZERO if rep == 0 else Vector2.from_angle(rng.randf_range(0.0, TAU)) * rng.randf_range(0.75, 2.35)
			var crise := -(normal.x * coff.x + normal.z * coff.y) / maxf(normal.y, 0.26)
			var cpos := ground + Vector3(coff.x, clampf(crise, -1.6, 1.6), coff.y)
			if cpos.y < water_level + 0.20:
				continue
			var width := rng.randf_range(1.80, 3.45) if low_shore else rng.randf_range(1.10, 2.25)
			var up_dir := normal.lerp(Vector3.UP, 0.35).normalized()
			var ref_x := Vector3.RIGHT if absf(up_dir.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
			var tan_z := ref_x.cross(up_dir).normalized()
			var tan_x := up_dir.cross(tan_z).normalized()
			var slope_basis := Basis(tan_x, up_dir, tan_z) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
			var basis := slope_basis.scaled(
				Vector3(width * 1.18, rng.randf_range(0.95, 1.80) * 0.62, width)
			)
			shrub_mm.set_instance_transform(
				shrub_placed, Transform3D(basis, cpos - up_dir * 0.14)
			)
			# _shrub_mesh already bakes deep green SHRUB_LEAF vertex colors.
			# E1: muted olive, dry moss and heather-rose instead of the bright
			# saturated green that read as sprigs sprinkled over the crag.
			var tint: Color
			if rng.randf() < 0.22 and low_shore:
				tint = Color(0.98, 0.66, 0.72)
			elif crag or low_shore:
				tint = Color(0.70, 0.76, 0.52).lerp(Color(0.94, 0.86, 0.58), rng.randf())
			else:
				tint = Color(0.72, 0.80, 0.56)
			shrub_mm.set_instance_color(shrub_placed, tint * rng.randf_range(0.84, 1.08))
			shrub_placed += 1

		if crag:
			var downhill := Vector2(normal.x, normal.z).normalized() * rng.randf_range(0.38, 0.95)
			var drop := -Vector2(normal.x, normal.z).dot(downhill) / maxf(normal.y, 0.26)
			var rubble_spot := ground + Vector3(downhill.x, drop, downhill.y)
			if cobble_placed < 640:
				var chip := rng.randf_range(0.24, 0.46)
				cobble_placed += _place_rock_cluster(
					rubble, rubble_spot, normal, chip, 0, Vector2(0.12, 0.22),
					Color(0.276, 0.347, 0.254), rng
				)
		var tuft_reps := 6 if (crag and low_shore) else 2
		for _companion in range(tuft_reps):
			if tuft_placed >= tuft_target:
				break
			var offset := Vector2.from_angle(rng.randf_range(0.0, TAU)) * rng.randf_range(0.35, 2.35)
			var rise := -(normal.x * offset.x + normal.z * offset.y) / maxf(normal.y, 0.26)
			var tuft_spot := ground + Vector3(offset.x, clampf(rise, -1.6, 1.6) - 0.08, offset.y)
			if tuft_spot.y < water_level + 0.25:
				continue
			var tuft_scale := rng.randf_range(1.15, 2.15) if low_shore else rng.randf_range(0.60, 1.15)
			tuft_mm.set_instance_transform(
				tuft_placed, _transform_at(tuft_spot, tuft_scale, rng, 0.16)
			)
			var tuft_col := _tuft_jittered_hue(_tuft_patch_hue(rng), rng)
			if low_shore:
				# Warm sunlit golden-olive coastal meadow blades across the lower crag.
				tuft_col = tuft_col.lerp(Color(0.42, 0.44, 0.16), rng.randf_range(0.18, 0.46))
			tuft_mm.set_instance_color(tuft_placed, tuft_col)
			tuft_placed += 1
	shore.finish()
	shore_small.finish()
	rubble.finish()
	_counts["bohus_shore_rocks"] = shore_placed
	shrub_mm.visible_instance_count = shrub_placed
	tuft_mm.visible_instance_count = tuft_placed
	_counts["bohus_heath_shrubs"] = shrub_placed
	_counts["bohus_heath_tufts"] = tuft_placed


## Pack shore-fast plates around the jetty and coves, with broken floes just offshore.
func _build_trakai_reed_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stalks := 11
	for i in range(stalks):
		var angle := (TAU * float(i)) / float(stalks) + float(i % 2) * 0.22
		var dist := 0.05 + 0.16 * float(i % 3)
		var ox := cos(angle) * dist
		var oz := sin(angle) * dist
		var height := 0.90 + 0.72 * float((i * 5) % 5) / 4.0
		var lean_x := cos(angle + 0.35 * float(i % 3)) * (0.18 + 0.14 * float(i % 3))
		var lean_z := sin(angle + 0.35 * float(i % 3)) * (0.18 + 0.14 * float(i % 3))
		var hw := 0.036
		var px := -sin(angle) * hw
		var pz := cos(angle) * hw
		var base_col := Color(0.12, 0.21, 0.08)
		var mid_col := Color(0.28, 0.35, 0.12)
		var tip_col := Color(0.48, 0.45, 0.20)
		var b0 := Vector3(ox - px, 0.0, oz - pz)
		var b1 := Vector3(ox + px, 0.0, oz + pz)
		var m0 := Vector3(ox + lean_x * 0.45 - px * 0.72, height * 0.62, oz + lean_z * 0.45 - pz * 0.72)
		var m1 := Vector3(ox + lean_x * 0.45 + px * 0.72, height * 0.62, oz + lean_z * 0.45 + pz * 0.72)
		var t0 := Vector3(ox + lean_x - px * 0.42, height, oz + lean_z - pz * 0.42)
		var t1 := Vector3(ox + lean_x + px * 0.42, height, oz + lean_z + pz * 0.42)
		var n := Vector3(cos(angle), 0.25, sin(angle)).normalized()
		# Lower stalk (olive-green)
		st.set_normal(n); st.set_color(base_col); st.add_vertex(b0)
		st.set_normal(n); st.set_color(base_col); st.add_vertex(b1)
		st.set_normal(n); st.set_color(mid_col); st.add_vertex(m1)
		st.set_normal(n); st.set_color(base_col); st.add_vertex(b0)
		st.set_normal(n); st.set_color(mid_col); st.add_vertex(m1)
		st.set_normal(n); st.set_color(mid_col); st.add_vertex(m0)
		# Upper reed plume (golden-buff)
		st.set_normal(n); st.set_color(mid_col); st.add_vertex(m0)
		st.set_normal(n); st.set_color(mid_col); st.add_vertex(m1)
		st.set_normal(n); st.set_color(tip_col); st.add_vertex(t1)
		st.set_normal(n); st.set_color(mid_col); st.add_vertex(m0)
		st.set_normal(n); st.set_color(tip_col); st.add_vertex(t1)
		st.set_normal(n); st.set_color(tip_col); st.add_vertex(t0)
	return st.commit()


func _scatter_trakai_reeds(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	water_level: float,
	rng: RandomNumberGenerator,
) -> void:
	if verts.size() == 0 or normals.size() != verts.size():
		return
	var candidates: Array[Vector3] = []
	for i in range(verts.size()):
		var v := verts[i]
		# Shallow shoreline band right in and beside Lake Galvė water.
		if v.y < water_level - 0.62 or v.y > water_level + 0.68:
			continue
		if normals[i].y < 0.70:
			continue
		# Keep the footbridge deck & boat jetty lanes open.
		if v.x > -6.0 and v.x < 2.2 and v.z > 30.0 and v.z < 92.0:
			continue
		if v.x > 4.5 and v.x < 12.5 and v.z > 38.0 and v.z < 49.0:
			continue
		# Keep the narrow internal moat channel under the drawbridge clear.
		if v.x > -18.0 and v.x < 14.0 and v.z > -16.0 and v.z < -2.0:
			continue
		# Cluster reeds organically in lush shore beds around the island.
		var bed := sin(v.x * 0.085 + 1.3) * cos(v.z * 0.095 - 0.7) + sin((v.x + v.z) * 0.055) * 0.45
		if bed < -0.52:
			continue
		candidates.append(v)
	if candidates.is_empty():
		return
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var max_clumps := 2600
	var stride := maxi(1, candidates.size() / 680)
	for idx in range(0, candidates.size(), stride):
		if transforms.size() >= max_clumps:
			break
		var base_p := candidates[idx]
		var cluster_n := rng.randi_range(3, 6)
		for _c in range(cluster_n):
			if transforms.size() >= max_clumps:
				break
			var ox := rng.randf_range(-1.5, 1.5)
			var oz := rng.randf_range(-1.5, 1.5)
			var px := base_p.x + ox
			var pz := base_p.z + oz
			if px > -5.5 and px < 2.0 and pz > 31.0 and pz < 92.0:
				continue
			var py := minf(base_p.y, water_level + 0.22) - 0.08
			var yaw := rng.randf_range(0.0, TAU)
			var sx := rng.randf_range(0.95, 1.55)
			var sy := rng.randf_range(0.95, 1.68)
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(sx, sy, sx))
			transforms.append(Transform3D(basis, Vector3(px, py, pz)))
			var warm := rng.randf_range(0.88, 1.12)
			colors.append(Color(warm, warm * rng.randf_range(0.95, 1.04), warm * 0.90))
	if transforms.is_empty():
		return
	var mesh := _build_trakai_reed_mesh()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.88
	mat.metallic = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "TrakaiShoreReeds"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _scatter_bohus_ice(verts: PackedVector3Array, water_level: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _site_seed("bohus_bagaholmen") + 197
	var shore := PackedVector3Array()
	var jetty := PackedVector3Array()
	var broken := PackedVector3Array()
	for point in verts:
		var depth := water_level - point.y
		if depth < 0.28 or depth > 3.6 or absf(point.z) > 69.0 or absf(point.x) > 96.0:
			continue
		var planar := Vector2(point.x, point.z)
		var jetty_local := (planar - Vector2(18.0, 44.0)).rotated(deg_to_rad(18.0))
		if jetty_local.y > -3.0 and jetty_local.y < 17.0 and absf(jetty_local.x) < 10.0:
			if absf(jetty_local.x) < 1.9 or jetty_local.distance_to(Vector2(2.15, 3.1)) < 2.0:
				continue
			jetty.append(point)
		elif depth <= 2.35:
			shore.append(point)
		else:
			broken.append(point)

	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.84, 0.89, 0.94, 0.88)
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.46
	material.metallic = 0.0
	material.metallic_specular = 0.28
	# The transparent water plane must blend before the plates above it.
	material.render_priority = 1
	var capacity := 162
	_bohus_ice = _create_layer("BohusWinterIce", _build_ice_floe(rng), material, capacity, false, false)
	var mm := _bohus_ice.multimesh
	var used: Array[Vector3] = []
	var pools := [jetty, shore, broken]
	var cluster_counts := [8, 11, 8]
	for group in range(pools.size()):
		var pool: PackedVector3Array = pools[group]
		if pool.is_empty():
			continue
		for _cluster in range(cluster_counts[group]):
			var anchor := pool[rng.randi_range(0, pool.size() - 1)]
			var radius := rng.randf_range(4.5, 8.0)
			var candidates := PackedVector3Array()
			for point in pool:
				if Vector2(point.x - anchor.x, point.z - anchor.z).length_squared() < radius * radius:
					candidates.append(point)
			var target := 1 if group == 2 else rng.randi_range(6, 8)
			var placed := 0
			for _attempt in range(target * 12):
				if placed >= target or used.size() >= capacity:
					break
				var point := candidates[rng.randi_range(0, candidates.size() - 1)]
				var planar := Vector2(point.x, point.z)
				var width := rng.randf_range(0.8, 1.55 if group == 2 else 3.2)
				var clear := true
				for occupied in used:
					var spacing := (occupied.y + width) * (0.70 if group == 2 else 0.43)
					if Vector2(occupied.x, occupied.z).distance_squared_to(planar) < spacing * spacing:
						clear = false
						break
				if not clear:
					continue
				var scale := Vector3(width / 2.4, rng.randf_range(0.18, 0.36), width / 2.4)
				var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(scale)
				point.y = water_level + 0.01
				mm.set_instance_transform(used.size(), Transform3D(basis, point))
				used.append(Vector3(planar.x, width, planar.y))
				placed += 1
	mm.visible_instance_count = used.size()
	_counts["bohus_ice_floes"] = used.size()


func _build_ice_floe(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rim := PackedVector3Array()
	var segments := 9
	for i in range(segments):
		var angle := TAU * float(i) / float(segments) + rng.randf_range(-0.22, 0.22)
		var radius := rng.randf_range(0.57, 1.0)
		rim.append(Vector3(cos(angle) * radius, 0.0, sin(angle) * radius * 0.78))
	var diameter := 0.0
	for a in rim:
		for b in rim:
			diameter = maxf(diameter, a.distance_to(b))
	for i in range(segments):
		var a := rim[i] * (2.4 / diameter)
		var b := rim[(i + 1) % segments] * (2.4 / diameter)
		var top_a := a * 0.96 + Vector3.UP * 0.025
		var top_b := b * 0.96 + Vector3.UP * 0.025
		var bottom_a := a * 0.97 - Vector3.UP * 0.032
		var bottom_b := b * 0.97 - Vector3.UP * 0.032
		var outward := Vector3(b.z - a.z, 0.0, a.x - b.x).normalized()
		var frost := Color(0.94, 0.97, 1.0)
		var edge := Color(0.79, 0.89, 0.97)
		var bevel := outward + Vector3.UP
		_add_outward_tri(st, Vector3.UP * 0.025, top_a, top_b, Vector3.UP, Color.WHITE, frost, frost)
		_add_outward_tri(st, top_a, a, b, bevel, frost, edge, edge)
		_add_outward_tri(st, top_a, b, top_b, bevel, frost, edge, frost)
		_add_outward_tri(st, a, bottom_a, bottom_b, outward, edge)
		_add_outward_tri(st, a, bottom_b, b, outward, edge)
	return st.commit()


## Weighted wall selection: long curtain walls receive proportionally more
## ivy and shrubs than the short interior partitions, so the dressing follows
## the real perimeter instead of clustering on the keep's inner faces.
## E3: one ivy shoot into a variant layer picked from its position, so the
## shared scatter rng (and every shrub placed after the ivy) is unchanged.
func _put_ivy(
	layers: Array[MultiMeshInstance3D], counters: PackedInt32Array, xf: Transform3D
) -> void:
	var key := absi(int(xf.origin.x * 7.31) * 73856093 ^ int(xf.origin.z * 7.31) * 19349663)
	var variant := key % layers.size()
	layers[variant].multimesh.set_instance_transform(counters[variant], xf)
	counters[variant] += 1


func _pick_wall_by_length(walls: Array, rng: RandomNumberGenerator) -> Dictionary:
	var total := 0.0
	for wall in walls:
		total += _wall_length(wall)
	if total <= 0.0:
		return walls[rng.randi_range(0, walls.size() - 1)]
	var target := rng.randf() * total
	for wall in walls:
		target -= _wall_length(wall)
		if target <= 0.0:
			return wall
	return walls[walls.size() - 1]


func _wall_length(wall: Dictionary) -> float:
	var a: Variant = wall.get("start", null)
	var b: Variant = wall.get("end", null)
	if a is Vector2 and b is Vector2:
		return (b as Vector2).distance_to(a as Vector2)
	return 1.0


## Place one wall shrub (upright, gently scaled and tinted) at `position`.
## Returns the incremented instance slot so the callers can chain placements.
## Wall-foot scrub shares a mesh, with a warmer bracken and heather palette
## on the headland.
func _place_wall_shrub(
	mm: MultiMesh,
	slot: int,
	position: Vector3,
	rng: RandomNumberGenerator,
	scale_min: float = 0.82,
	scale_max: float = 1.20,
	coastal: bool = false,
	at_footing: bool = false
) -> int:
	var path_distance := INF
	var tall_thicket := false
	if coastal:
		var point := Vector2(position.x, position.z)
		path_distance = _coastal_footpath_distance(point)
		if path_distance < 2.4:
			return slot
		tall_thicket = (
			at_footing and path_distance >= 4.5 and _coastal_gatehouse_view_clear(point)
			and _value_noise(point.x * 0.34, point.y * 0.34, 173) > 0.56
		)
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
	var scale := rng.randf_range(scale_min, scale_max)
	var width_x := scale * rng.randf_range(0.92, 1.10)
	var height := scale * rng.randf_range(0.88, 1.08)
	var width_z := scale * rng.randf_range(0.92, 1.10)
	if tall_thicket:
		height = remap(scale, scale_min, scale_max, 1.15, 2.15)
	basis = basis.scaled(Vector3(
		width_x, height, width_z
	))
	mm.set_instance_transform(slot, Transform3D(basis, position))
	if coastal:
		# Shadowed heather alternates with sunlit bronze bracken.
		if rng.randf() < 0.55:
			mm.set_instance_color(slot, Color(
				rng.randf_range(0.86, 1.04),
				rng.randf_range(0.82, 0.99),
				rng.randf_range(0.80, 1.02)
			))
		else:
			mm.set_instance_color(slot, Color(
				rng.randf_range(1.10, 1.29),
				rng.randf_range(0.90, 1.04),
				rng.randf_range(0.60, 0.81)
			))
	else:
		mm.set_instance_color(slot, Color(
			rng.randf_range(0.90, 1.06),
			rng.randf_range(0.94, 1.06),
			rng.randf_range(0.88, 1.04)
		))
	return slot + 1


## Phase 12C organic masonry grounding. Every curtain wall and tower drum gets
## a dense fringe of lush grass, wildflowers and half-buried mossy cobbles in
## the 0.10..0.95 m band outside the footing. Wall start/end heights are the
## exact sampled terrain heights exported by keep-gd, so the fringe is seated on
## the real turf and the hard 90-degree stone-to-meadow seam dissolves.
func _sample_grid_y(
	verts: PackedVector3Array,
	side: int,
	min_x: float,
	min_z: float,
	step_x: float,
	step_z: float,
	x: float,
	z: float,
	fallback_y: float
) -> float:
	if side < 2 or step_x <= 0.0 or step_z <= 0.0:
		return fallback_y
	var fx := (x - min_x) / step_x
	var fz := (z - min_z) / step_z
	if fx < 0.0 or fz < 0.0 or fx >= float(side - 1) or fz >= float(side - 1):
		return fallback_y
	var ix := int(floor(fx))
	var iz := int(floor(fz))
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var y00 := verts[iz * side + ix].y
	var y10 := verts[iz * side + ix + 1].y
	var y01 := verts[(iz + 1) * side + ix].y
	var y11 := verts[(iz + 1) * side + ix + 1].y
	return lerpf(lerpf(y00, y10, tx), lerpf(y01, y11, tx), tz)


func _scatter_wall_base_grounding(
	verts: PackedVector3Array, elements: Array, site_id: String, rng: RandomNumberGenerator
) -> void:
	var grid_side := int(round(sqrt(float(verts.size()))))
	var grid_min_x := 0.0
	var grid_min_z := 0.0
	var grid_step_x := 0.0
	var grid_step_z := 0.0
	if grid_side >= 2 and grid_side * grid_side == verts.size():
		grid_min_x = verts[0].x
		grid_min_z = verts[0].z
		grid_step_x = (verts[grid_side - 1].x - grid_min_x) / float(grid_side - 1)
		grid_step_z = (verts[(grid_side - 1) * grid_side].z - grid_min_z) / float(grid_side - 1)
	var walls: Array = []
	var towers: Array = []
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var element: Dictionary = entry
		var kind := str(element.get("kind", ""))
		if kind == "wall":
			var start: Variant = element.get("start", null)
			var end: Variant = element.get("end", null)
			if start is Vector2 and end is Vector2:
				if (end as Vector2).distance_to(start as Vector2) > 0.9:
					walls.append(element)
		elif kind in ["tower", "round_tower"]:
			var centre: Variant = element.get("center", null)
			if centre is Vector2:
				towers.append(element)
	if walls.is_empty() and towers.is_empty():
		return

	var grass_material: Material = _grass_material
	if grass_material == null:
		grass_material = _make_grass_material()
	var cobble_material: StandardMaterial3D = _cc0_rock_material if _cc0_rock_material != null else _make_material()
	_base_cobble_material = cobble_material
	var grass_layer := _create_layer(
		"WallBaseGrass", _grass_clump_mesh, grass_material, 3400, false
	)
	grass_layer.visibility_range_end = 125.0
	var flower_layer := _create_layer(
		"WallBaseFlowers", _flower_clump_mesh, grass_material, 1200, false
	)
	flower_layer.visibility_range_end = 105.0
	var cobble_layer := _create_layer(
		"WallBaseCobbles", _boulder_mesh, cobble_material, 420, false
	)
	cobble_layer.visibility_range_end = 60.0
	var grass_mm := grass_layer.multimesh
	var flower_mm := flower_layer.multimesh
	var cobble_mm := cobble_layer.multimesh
	var grass_placed := 0
	var flower_placed := 0
	var cobble_placed := 0
	var castle_centre: Variant = _castle_centre(elements)
	var wall_total := 0.0
	for wall in walls:
		wall_total += _wall_length(wall)
	# Scale the fringe budget with the real perimeter so a sprawling plan and a
	# compact keep both stay densely fringed without a fixed cap starving either.
	var wall_spacing := clampf(wall_total / 1400.0, 0.30, 0.62)
	var coastal := site_id == "coastal_headland"
	var castle_origin: Vector2 = castle_centre if castle_centre is Vector2 else Vector2.ZERO

	for wall in walls:
		var a: Vector2 = wall.get("start", Vector2.ZERO)
		var b: Vector2 = wall.get("end", Vector2.ZERO)
		var direction := (b - a).normalized()
		if direction.length_squared() < 1e-6:
			continue
		var length := a.distance_to(b)
		var perp := Vector2(-direction.y, direction.x)
		if castle_centre is Vector2:
			var away := ((a + b) * 0.5 - (castle_centre as Vector2))
			if perp.dot(away) < 0.0:
				perp = -perp
		var thickness := float(wall.get("thickness", 1.0))
		var base_y_start := float(wall.get("start_y", wall.get("base_y", 0.0)))
		var base_y_end := float(wall.get("end_y", wall.get("base_y", 0.0)))
		var samples := maxi(4, int(length / wall_spacing))
		var wall_cobbles := 0
		var max_wall_cobbles := maxi(4, int(length / 3.2))
		for i in range(samples):
			var t := clampf(
				(float(i) + rng.randf_range(0.15, 0.85)) / float(samples), 0.0, 1.0
			)
			var along := a.lerp(b, t) + direction * rng.randf_range(-0.18, 0.18)
			# Mostly the outward meadow face; a small share dresses the courtyard
			# face too so wall feet never read as clean on one side only.
			var side := 1.0 if rng.randf() < 0.86 else -1.0
			var outward := perp * side
			var offset := thickness * 0.5 + rng.randf_range(0.10, 0.95)
			var px := along.x + outward.x * offset
			var pz := along.y + outward.y * offset
			var ground_y := _sample_grid_y(
				verts, grid_side, grid_min_x, grid_min_z, grid_step_x, grid_step_z,
				px, pz, lerpf(base_y_start, base_y_end, clampf(t, 0.0, 1.0))
			)
			var point := Vector3(px, ground_y, pz)
			if rng.randf() < 0.24 and flower_placed < flower_mm.instance_count:
				var flower_scale := rng.randf_range(0.62, 0.92)
				flower_mm.set_instance_transform(
					flower_placed,
					_transform_at(
						point - Vector3(0.0, 0.01, 0.0), flower_scale, rng, 0.10
					)
				)
				var petal := rng.randf_range(0.94, 1.10)
				flower_mm.set_instance_color(
					flower_placed,
					Color(petal, petal * rng.randf_range(0.92, 1.0), petal * rng.randf_range(0.88, 1.0))
				)
				flower_placed += 1
			elif grass_placed < grass_mm.instance_count:
				var grass_scale := rng.randf_range(0.58, 1.02)
				var grass_transform := _transform_at(
					point - Vector3(0.0, 0.02, 0.0), grass_scale, rng, 0.14
				)
				grass_transform.basis.y *= rng.randf_range(0.75, 1.12)
				grass_mm.set_instance_transform(grass_placed, grass_transform)
				var meadow := Color(0.14, 0.24, 0.09).lerp(
					Color(0.23, 0.31, 0.12), rng.randf()
				)
				grass_mm.set_instance_color(
					grass_placed,
					Color(
						meadow.r * rng.randf_range(0.90, 1.12),
						meadow.g * rng.randf_range(0.94, 1.10),
						meadow.b * rng.randf_range(0.84, 1.04)
					)
				)
				grass_placed += 1
			var rubble_chance := 0.14
			if coastal:
				var local := Vector2(point.x, point.z) - castle_origin
				var drift := _value_noise(local.x * 0.46, local.y * 0.46, 173)
				rubble_chance = lerpf(0.14, 0.36, smoothstep(0.20, 0.72, drift))
			if rng.randf() < rubble_chance and wall_cobbles < max_wall_cobbles and cobble_placed < cobble_mm.instance_count:
				cobble_placed = _place_base_cobble(cobble_mm, cobble_placed, point, rng)
				wall_cobbles += 1

	for tower in towers:
		var centre: Vector2 = tower.get("center", Vector2.ZERO)
		var radius := maxf(float(tower.get("radius", 1.0)), 0.8)
		var base_y := float(tower.get("base_y", 0.0))
		var circumference := TAU * (radius + 0.6)
		var samples := maxi(12, int(circumference / 0.46))
		var tower_cobbles := 0
		for i in range(samples):
			var angle := TAU * (
				(float(i) + rng.randf_range(0.10, 0.90)) / float(samples)
			)
			var outward := Vector2(cos(angle), sin(angle))
			var offset := radius + rng.randf_range(0.10, 0.95)
			var tpx := centre.x + outward.x * offset
			var tpz := centre.y + outward.y * offset
			var tgy := _sample_grid_y(
				verts, grid_side, grid_min_x, grid_min_z, grid_step_x, grid_step_z,
				tpx, tpz, base_y
			)
			var point := Vector3(tpx, tgy, tpz)
			if rng.randf() < 0.26 and flower_placed < flower_mm.instance_count:
				var flower_scale := rng.randf_range(0.62, 0.92)
				flower_mm.set_instance_transform(
					flower_placed,
					_transform_at(
						point - Vector3(0.0, 0.01, 0.0), flower_scale, rng, 0.10
					)
				)
				var petal := rng.randf_range(0.94, 1.10)
				flower_mm.set_instance_color(
					flower_placed,
					Color(petal, petal * rng.randf_range(0.92, 1.0), petal * rng.randf_range(0.88, 1.0))
				)
				flower_placed += 1
			elif grass_placed < grass_mm.instance_count:
				var grass_scale := rng.randf_range(0.58, 1.02)
				var grass_transform := _transform_at(
					point - Vector3(0.0, 0.02, 0.0), grass_scale, rng, 0.14
				)
				grass_transform.basis.y *= rng.randf_range(0.75, 1.12)
				grass_mm.set_instance_transform(grass_placed, grass_transform)
				var meadow := Color(0.14, 0.24, 0.09).lerp(
					Color(0.23, 0.31, 0.12), rng.randf()
				)
				grass_mm.set_instance_color(
					grass_placed,
					Color(
						meadow.r * rng.randf_range(0.90, 1.12),
						meadow.g * rng.randf_range(0.94, 1.10),
						meadow.b * rng.randf_range(0.84, 1.04)
					)
				)
				grass_placed += 1
			if rng.randf() < 0.22 and tower_cobbles < 8 and cobble_placed < cobble_mm.instance_count:
				cobble_placed = _place_base_cobble(cobble_mm, cobble_placed, point, rng)
				tower_cobbles += 1

	grass_mm.visible_instance_count = grass_placed
	flower_mm.visible_instance_count = flower_placed
	cobble_mm.visible_instance_count = cobble_placed
	_counts["wall_base_grass"] = grass_placed
	_counts["wall_base_cobbles"] = cobble_placed


## One small mossy cobble/scree stone at a wall or tower foot, sunk 50% into the
## turf so it reads as embedded bedrock rather than a pebble dropped on the
## lawn. Returns the incremented instance slot.
func _place_base_cobble(
	mm: MultiMesh, slot: int, ground: Vector3, rng: RandomNumberGenerator
) -> int:
	# 0.24..0.46 m across: visible weathered stones & rubble peeking out of the
	# grass along wall and tower bases.
	var size := rng.randf_range(0.24, 0.46)
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
	basis = basis * Basis(Vector3.RIGHT, rng.randf_range(-0.30, 0.30))
	basis = basis.scaled(Vector3(
		size * rng.randf_range(0.85, 1.35),
		size * rng.randf_range(0.50, 0.80),
		size * rng.randf_range(0.85, 1.35)
	))
	var sink := size * rng.randf_range(0.22, 0.38)
	mm.set_instance_transform(
		slot, Transform3D(basis, ground - Vector3(0.0, sink, 0.0))
	)
	# Granite multiplied by a warm mossy green-grey so each chip reads as damp
	# lichened stone, not a bright beach pebble.
	mm.set_instance_color(slot, Color(
		rng.randf_range(0.82, 1.02),
		rng.randf_range(1.02, 1.22),
		rng.randf_range(0.72, 0.92)
	))
	return slot + 1


## Scatter irregular flat sunken stepping flagstones along the worn approach
## leading up to every gatehouse doorway (camera-independent, works on every site).
func _scatter_gatehouse_flagstones(
	verts: PackedVector3Array, elements: Array, castle_centre: Variant, rng: RandomNumberGenerator
) -> void:
	if _boulder_mesh == null or verts.size() < 9:
		return
	var side := int(round(sqrt(float(verts.size()))))
	if side < 3 or side * side != verts.size():
		return
	var min_x := verts[0].x
	var min_z := verts[0].z
	var step_x := (verts[side - 1].x - min_x) / float(side - 1)
	var step_z := (verts[(side - 1) * side].z - min_z) / float(side - 1)
	if absf(step_x) < 1e-5 or absf(step_z) < 1e-5:
		return
	var gates: Array = []
	for entry in elements:
		if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "gatehouse":
			gates.append(entry)
	if gates.is_empty():
		return
	var mat := _make_material()
	mat.roughness = 0.92
	var capacity := gates.size() * 48
	var flagstone_mesh := _build_boulder_mesh()
	var layer := _create_layer("GatehouseFlagstones", flagstone_mesh, mat, capacity, false)
	layer.visibility_range_end = 85.0
	var mm := layer.multimesh
	var placed := 0
	var centre2 := castle_centre as Vector2 if castle_centre is Vector2 else Vector2.ZERO
	for gate in gates:
		var gcentre: Variant = _element_centre(gate)
		if not (gcentre is Vector2):
			continue
		var origin: Vector2 = gcentre
		# Approach vector follows the gatehouse's doorway normal, flipped to
		# point outward away from the castle centre.
		var orient := deg_to_rad(float(gate.get("orientation", 0.0)))
		var outward := Vector2(cos(orient), sin(orient))
		if outward.dot(origin - centre2) < 0.0:
			outward = -outward
		if outward.length_squared() < 1e-4:
			outward = Vector2(-1.0, 0.0)
		outward = outward.normalized()
		var side_v := Vector2(-outward.y, outward.x)
		var start_dist := float(gate.get("depth", 8.0)) * 0.35
		for i in range(44):
			if placed >= capacity:
				break
			var t := float(i) / 43.0
			var dist := start_dist + t * 14.0 + rng.randf_range(-0.30, 0.30)
			var wobble := sin(t * PI * 2.2) * 0.70
			var lateral := wobble + rng.randf_range(-1.10, 1.10) * (0.50 + 0.65 * t)
			var spot_xz := origin + outward * dist + side_v * lateral
			var fx := (spot_xz.x - min_x) / step_x
			var fz := (spot_xz.y - min_z) / step_z
			if fx < 0.0 or fz < 0.0 or fx >= float(side - 1) or fz >= float(side - 1):
				continue
			var ix := int(floor(fx))
			var iz := int(floor(fz))
			var tx := fx - float(ix)
			var tz := fz - float(iz)
			var y00 := verts[iz * side + ix].y
			var y10 := verts[iz * side + ix + 1].y
			var y01 := verts[(iz + 1) * side + ix].y
			var y11 := verts[(iz + 1) * side + ix + 1].y
			var gy := lerpf(lerpf(y00, y10, tx), lerpf(y01, y11, tx), tz)
			var sx := rng.randf_range(0.38, 0.80)
			var sz := rng.randf_range(0.32, 0.72)
			var sy := rng.randf_range(0.08, 0.14)
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sx, sy, sz))
			# Seat firmly into the turf so the flat weathered flagstone face peeks cleanly above.
			var pos := Vector3(spot_xz.x, gy - sy * 0.08, spot_xz.y)
			mm.set_instance_transform(placed, Transform3D(basis, pos))
			var shade := rng.randf_range(0.48, 0.64)
			mm.set_instance_color(placed, Color(shade * 1.03, shade * 1.00, shade * 0.94))
			placed += 1
	mm.visible_instance_count = placed


## Phase 12C tree grounding: 3-5 small grass/fern tufts hugging each placed
## pine, birch and broadleaf trunk at 0.35..0.85 m from the base. Trunks on the
## coastal headland and Bohus stop reading as smooth poles stuck into bare turf.
func _scatter_tree_root_tufts(_site_id: String, rng: RandomNumberGenerator) -> void:
	if _tree_ground.is_empty():
		return
	var material := _make_tuft_material()
	_tuft_season_material = material
	var capacity := _tree_ground.size() * 3
	var layer := _create_layer("TreeRootTufts", _tuft_mesh, material, capacity, false)
	layer.visibility_range_end = 90.0
	var mm := layer.multimesh
	var placed := 0
	for point in _tree_ground:
		var count := rng.randi_range(2, 3)
		for i in range(count):
			if placed >= mm.instance_count:
				break
			var angle := (
				TAU * ((float(i) + rng.randf_range(0.10, 0.90)) / float(count))
				+ rng.randf_range(-0.35, 0.35)
			)
			var distance := rng.randf_range(0.35, 0.85)
			var spot := point + Vector3(
				cos(angle) * distance, -0.02, sin(angle) * distance
			)
			var scale := rng.randf_range(0.62, 1.02)
			var transform := _transform_at(spot, scale, rng, 0.18)
			transform.basis.y *= rng.randf_range(1.05, 1.35)
			mm.set_instance_transform(placed, transform)
			mm.set_instance_color(placed, Color(
				rng.randf_range(0.86, 1.08),
				rng.randf_range(0.94, 1.12),
				rng.randf_range(0.78, 1.00)
			))
			placed += 1
	mm.visible_instance_count = placed
	_counts["root_tufts"] = placed


## centres, wall/ditch endpoints, and each element's outer footprint samples.
## Deterministic and order-independent so a reload clears the same ground.
func _fortress_hull(elements: Array) -> PackedVector2Array:
	var samples: Array = []
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var element: Dictionary = entry
		var centre: Variant = _element_centre(element)
		if centre is Vector2:
			samples.append(centre)
			var radius := _element_radius(element)
			for step in range(8):
				var angle := TAU * float(step) / 8.0
				samples.append(
					(centre as Vector2)
					+ Vector2(cos(angle), sin(angle)) * radius
				)
		for key in ["start", "end"]:
			var point: Variant = element.get(key, null)
			if point is Vector2:
				samples.append(point)
	if samples.size() < 3:
		return PackedVector2Array()
	samples.sort_custom(
		func(a: Vector2, b: Vector2) -> bool:
			if not is_equal_approx(a.x, b.x):
				return a.x < b.x
			return a.y < b.y
	)
	var lower: Array = []
	for point in samples:
		while lower.size() >= 2 and _cross_2d(lower[-2], lower[-1], point) <= 0.0:
			lower.pop_back()
		lower.append(point)
	var upper: Array = []
	for i in range(samples.size() - 1, -1, -1):
		var point: Vector2 = samples[i]
		while upper.size() >= 2 and _cross_2d(upper[-2], upper[-1], point) <= 0.0:
			upper.pop_back()
		upper.append(point)
	lower.pop_back()
	upper.pop_back()
	var hull := PackedVector2Array()
	hull.append_array(PackedVector2Array(lower))
	hull.append_array(PackedVector2Array(upper))
	return hull


func _cross_2d(o: Vector2, a: Vector2, b: Vector2) -> float:
	return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)


func _point_in_polygon(point: Vector2, polygon: PackedVector2Array) -> bool:
	var inside := false
	var count := polygon.size()
	var j := count - 1
	for i in range(count):
		var pi := polygon[i]
		var pj := polygon[j]
		j = i
		# Ray cast along +X. The side test guarantees the edge crosses the
		# horizontal through `point`, so the divisor is safely non-zero here.
		if (pi.y > point.y) == (pj.y > point.y):
			continue
		var dy := pj.y - pi.y
		if absf(dy) < 1e-9:
			continue
		var cross_x := (pj.x - pi.x) * (point.y - pi.y) / dy + pi.x
		if point.x < cross_x:
			inside = not inside
	return inside


func _is_excluded(point: Vector2, zones: Array) -> bool:
	return _is_excluded_margin(point, zones, 0.0)


## Same clearance test with an extra deterministic ring of `margin` metres added
## to every wall/tower/polygon exclusion. The Headland uses a +6 m margin so the
## sunlit meadow ring around the castle reads as open grass before the groves.
func _is_excluded_margin(point: Vector2, zones: Array, margin: float) -> bool:
	for entry in zones:
		var zone: Dictionary = entry
		var zone_type := str(zone.get("type", ""))
		if zone_type == "circle":
			var centre: Vector2 = zone["c"]
			var radius: float = zone["r"] + margin
			if point.distance_squared_to(centre) < radius * radius:
				return true
		elif zone_type == "polygon":
			var polygon: PackedVector2Array = zone["points"]
			var glacis: float = zone["r"] + margin
			if _point_in_polygon(point, polygon):
				return true
			var count := polygon.size()
			for i in range(count):
				var a := polygon[i]
				var b := polygon[(i + 1) % count]
				if _distance_squared_to_segment(point, a, b) < glacis * glacis:
					return true
		else:
			var a: Vector2 = zone["a"]
			var b: Vector2 = zone["b"]
			var radius: float = zone["r"] + margin
			if _distance_squared_to_segment(point, a, b) < radius * radius:
				return true
	return false


func _distance_squared_to_segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var length_sq := ab.length_squared()
	if length_sq < 1e-8:
		return point.distance_squared_to(a)
	var t := clampf((point - a).dot(ab) / length_sq, 0.0, 1.0)
	return point.distance_squared_to(a + ab * t)


func _element_centre(element: Dictionary) -> Variant:
	for key in ["center", "centre"]:
		var value: Variant = element.get(key, null)
		if value is Vector2:
			return value
	var start: Variant = element.get("start", null)
	var end: Variant = element.get("end", null)
	if start is Vector2 and end is Vector2:
		return ((start as Vector2) + (end as Vector2)) * 0.5
	return null


func _element_radius(element: Dictionary) -> float:
	var kind := str(element.get("kind", ""))
	if kind == "tower" or kind == "round_tower" or kind == "gatehouse":
		return float(element.get("radius", element.get("tower_radius", 3.0)))
	if kind == "keep":
		var width := float(element.get("width", element.get("width_m", 12.0)))
		var depth := float(element.get("depth", element.get("depth_m", 10.0)))
		return sqrt(width * width + depth * depth) * 0.5
	if kind == "range":
		var length := float(element.get("length", element.get("length_m", 18.0)))
		var width := float(element.get("width", element.get("width_m", 8.0)))
		return sqrt(length * length + width * width) * 0.5
	return float(element.get("radius", 3.0))


func _castle_centre(elements: Array) -> Variant:
	var total := Vector2.ZERO
	var count := 0
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var centre: Variant = _element_centre(entry)
		if centre is Vector2:
			total += centre
			count += 1
	if count == 0:
		return null
	return total / float(count)


# ---------------------------------------------------------------------------
# Procedural meshes
# ---------------------------------------------------------------------------

## Procedural annulus of rolling Nordic hills from 92 m (Bagaholmen) / 114 m
## (other sites) out to 920 m, so the finite 240 m terrain edge dissolves into a
## living valley and finally into depth fog instead of ending in a dark band or
## a white seam.
##
## Bagaholmen's two real river channels are carved straight through the ring at
## the same world-space centrelines keep-core uses, so the Göta älv and Nordre
## älv visibly flow east and west to the horizon, and an organic noise-feathered
## island-clearing mask replaces the old circular hole that read as a rounded-
## rectangle lake in plan view.
func _build_horizon_ring(
	site_id: String, water_level: float, centre: Vector2 = Vector2.ZERO
) -> Array:
	var seed_value := _site_seed(site_id) % 7919
	var ocean_dir := Vector2(1.0, 0.0)
	var coastal := site_id == "coastal_headland"
	var base_inner := _horizon_inner_radius(site_id)

	var points: Array = []
	var ridges: Array = []
	var seaward: Array = []
	for ring in range(HORIZON_RINGS + 1):
		var t := float(ring) / float(HORIZON_RINGS)
		# More rings close to the playable site, fewer out in the fog.
		var row_points := PackedVector3Array()
		var row_ridges := PackedFloat32Array()
		var row_sea: Array = []
		for seg in range(HORIZON_SEGMENTS):
			var angle := TAU * float(seg) / float(HORIZON_SEGMENTS)
			var dir := Vector2(cos(angle), sin(angle))
			# Gentle, smooth low-frequency shoreline undulation (frequency 2.4
			# around the perimeter, never per-segment noise) so the inner ring
			# stays organic with zero sawtooth spikes.
			var wobble := 0.0
			if t < 0.24:
				var shore := _value_noise(
					dir.x * 2.4 + 11.0, dir.y * 2.4 + 7.0,
					seed_value + 613
				)
				wobble = (shore - 0.5) * 10.0 * (1.0 - smoothstep(0.0, 0.24, t))
			var radius := (
				lerpf(base_inner, HORIZON_OUTER_RADIUS, pow(t, 1.35))
				+ wobble
			)
			var x := centre.x + dir.x * radius
			var z := centre.y + dir.y * radius
			var is_sea := false
			var ocean_align := 0.0
			if coastal:
				# The seaward half of the ring is omitted entirely so the 2 km
				# ocean plane carries the sea to the horizon with no split
				# black/white band along the coast.
				ocean_align = dir.dot(ocean_dir)
				is_sea = ocean_align >= 0.0
			var ridge := _horizon_fbm3(x, z, seed_value)
			var height := _horizon_terrain_height(
				x, z, ridge, t, site_id, water_level
			)
			if coastal:
				# Ease the landward hills down beneath the water at the cut so
				# the open ring edge is never a visible cliff.
				var land_fade := smoothstep(0.0, 0.34, -ocean_align)
				height = lerpf(water_level - 9.0, height, land_fade)
			row_points.append(Vector3(x, height, z))
			row_ridges.append(ridge)
			row_sea.append(is_sea)
		points.append(row_points)
		ridges.append(row_ridges)
		seaward.append(row_sea)

	# Differentiate the sampled heightfield along the angular and radial axes.
	# Each triangle shares these vertex normals, including at the angular seam.
	var normals: Array = []
	var colors: Array = []
	for ring in range(HORIZON_RINGS + 1):
		var t := float(ring) / float(HORIZON_RINGS)
		var row_points: PackedVector3Array = points[ring]
		var inner_points: PackedVector3Array = points[maxi(ring - 1, 0)]
		var outer_points: PackedVector3Array = points[mini(ring + 1, HORIZON_RINGS)]
		var row_ridges: PackedFloat32Array = ridges[ring]
		var row_normals := PackedVector3Array()
		var row_colors := PackedColorArray()
		for seg in range(HORIZON_SEGMENTS):
			var prev := (seg + HORIZON_SEGMENTS - 1) % HORIZON_SEGMENTS
			var next := (seg + 1) % HORIZON_SEGMENTS
			var angular := row_points[next] - row_points[prev]
			var radial := outer_points[seg] - inner_points[seg]
			var normal := angular.cross(radial).normalized()
			row_normals.append(normal)
			row_colors.append(_horizon_color(
				row_ridges[seg], row_points[seg].y, water_level, normal, t, seaward[ring][seg]
			))
		normals.append(row_normals)
		colors.append(row_colors)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in range(HORIZON_RINGS):
		var row0_points: PackedVector3Array = points[ring]
		var row1_points: PackedVector3Array = points[ring + 1]
		var row0_normals: PackedVector3Array = normals[ring]
		var row1_normals: PackedVector3Array = normals[ring + 1]
		var row0_colors: PackedColorArray = colors[ring]
		var row1_colors: PackedColorArray = colors[ring + 1]
		var row0_sea: Array = seaward[ring]
		var row1_sea: Array = seaward[ring + 1]
		for seg in range(HORIZON_SEGMENTS):
			var next := (seg + 1) % HORIZON_SEGMENTS
			if coastal and (
				bool(row0_sea[seg])
				or bool(row0_sea[next])
				or bool(row1_sea[seg])
				or bool(row1_sea[next])
			):
				continue
			var a: Vector3 = row0_points[seg]
			var b: Vector3 = row0_points[next]
			var c: Vector3 = row1_points[seg]
			var d: Vector3 = row1_points[next]
			var na: Vector3 = row0_normals[seg]
			var nb: Vector3 = row0_normals[next]
			var nc: Vector3 = row1_normals[seg]
			var nd: Vector3 = row1_normals[next]
			var ca: Color = row0_colors[seg]
			var cb: Color = row0_colors[next]
			var cc: Color = row1_colors[seg]
			var cd: Color = row1_colors[next]
			_add_horizon_tri(st, a, b, c, na, nb, nc, ca, cb, cc)
			_add_horizon_tri(st, b, d, c, nb, nd, nc, cb, cd, cc)

	var instance := MeshInstance3D.new()
	instance.name = "HorizonRing"
	st.index()
	instance.mesh = st.commit()
	_horizon_season_material = _make_horizon_material()
	instance.material_override = _horizon_season_material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(instance)
	_layer_nodes.append(instance)
	return points


## Loop 15B: coastal_headland skips the horizon ring, so its sea horizon was an
## empty flat strip. These 3–4 low, misty Welsh coastal headlands / sea-stacks
## break it up far out at r = 440..640 m. Each is an organic FBM dome rising
## 14..32 m above the sea and tapering smoothly underwater at its base, shaded
## with cool hazy sea-slate vertex colours so it sits softly in the ocean mist.
## They sit at their own bearings and footprints, so they read as scattered
## distant land, never a ring or a cardboard cut-out.
func _build_coastal_distant_isles(water_level: float) -> void:
	# Bearing (deg, in the seaward +X half), distance (m), footprint radius (m),
	# peak height above the sea (m).
	var isles := [
		[-58.0, 500.0, 155.0, 19.0],
		[-12.0, 560.0, 185.0, 22.0],
		[34.0, 520.0, 145.0, 16.0],
		[72.0, 620.0, 130.0, 14.0],
	]
	var seed_value := _site_seed("coastal_headland") % 7919
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := 40
	var rings := 16
	for isle in isles:
		var bearing := deg_to_rad(float(isle[0]))
		var distance := float(isle[1])
		var footprint := float(isle[2])
		var peak := float(isle[3])
		var centre := Vector2(cos(bearing), sin(bearing)) * distance
		var isle_seed := seed_value + int(distance) * 7
		var rows: Array = []
		var row_normals: Array = []
		var row_colors: Array = []
		for ring in range(rings + 1):
			var q := float(ring) / float(rings)
			# A hair of radius at the centre avoids degenerate fan triangles.
			var radius := maxf(footprint * q, 0.35)
			var row_points: Array = []
			var row_norms: Array = []
			var row_cols: Array = []
			for seg in range(segments):
				var angle := TAU * float(seg) / float(segments)
				var dir := Vector2(cos(angle), sin(angle))
				var x := centre.x + dir.x * radius
				var z := centre.y + dir.y * radius
				var height := _coastal_isle_height(
					x, z, radius, footprint, peak, water_level, isle_seed
				)
				# Sample neighbouring heights so the dome is shaded by its true
				# relief instead of a flat upward normal.
				var rx := Vector2(x + 3.0 - centre.x, z - centre.y).length()
				var rz := Vector2(x - centre.x, z + 3.0 - centre.y).length()
				var hx := _coastal_isle_height(
					x + 3.0, z, rx, footprint, peak, water_level, isle_seed
				)
				var hz := _coastal_isle_height(
					x, z + 3.0, rz, footprint, peak, water_level, isle_seed
				)
				var normal := Vector3(height - hx, 3.0, height - hz).normalized()
				var dome := pow(maxf(1.0 - q * q, 0.0), 1.4)
				# Cool hazy sea-slate, lifting slightly on the bare crest and
				# sinking toward a wet darker tone at the waterline base.
				var color := Color(0.30, 0.37, 0.42)
				color = color.lerp(Color(0.36, 0.43, 0.48), dome * 0.40)
				color = color.lerp(Color(0.19, 0.25, 0.30), (1.0 - dome) * 0.55)
				row_points.append(Vector3(x, height, z))
				row_norms.append(normal)
				row_cols.append(color)
			rows.append(row_points)
			row_normals.append(row_norms)
			row_colors.append(row_cols)

		for ring in range(rings):
			var row0_points: Array = rows[ring]
			var row1_points: Array = rows[ring + 1]
			var row0_normals: Array = row_normals[ring]
			var row1_normals: Array = row_normals[ring + 1]
			var row0_colors: Array = row_colors[ring]
			var row1_colors: Array = row_colors[ring + 1]
			for seg in range(segments):
				var next := (seg + 1) % segments
				_add_horizon_tri(
					st,
					row0_points[seg], row0_points[next], row1_points[seg],
					row0_normals[seg], row0_normals[next], row1_normals[seg],
					row0_colors[seg], row0_colors[next], row1_colors[seg]
				)
				_add_horizon_tri(
					st,
					row0_points[next], row1_points[next], row1_points[seg],
					row0_normals[next], row1_normals[next], row1_normals[seg],
					row0_colors[next], row1_colors[next], row1_colors[seg]
				)

	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var instance := MeshInstance3D.new()
	instance.name = "CoastalDistantIsles"
	instance.mesh = mesh
	_horizon_season_material = _make_horizon_material()
	instance.material_override = _horizon_season_material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(instance)
	_layer_nodes.append(instance)


## Phase 35B: the Headland Close-up look wants 2–3 staggered, low wooded coastal
## peninsulas / distant estuary shores framing the far water behind the castle
## instead of one empty straight ocean horizon. Each is a wide, low FBM headland
## sitting 500..1400 m out across the sea (never inside the >480 m keep-out, so
## it can never clip the playable headland) on the left-rear and right-rear arcs,
## 12..34 m tall and 220..520 m wide, shaded dark cool coastal pine-slate so it
## dissolves naturally into the maritime blue haze in both headland presets.
func _build_coastal_peninsulas(water_level: float) -> void:
	# Bearing (deg), distance (m), footprint radius (m), peak height above sea.
	var peninsulas := [
		[-33.0, 450.0, 99.0, 15.0],
		[11.0, 480.0, 112.0, 19.0],
		[52.0, 515.0, 110.0, 17.0],
		[-47.0, 680.0, 172.0, 33.0],
		[0.0, 720.0, 178.0, 34.0],
		[43.0, 770.0, 181.0, 32.0],
		[70.0, 780.0, 147.0, 24.0],
	]
	var seed_value := _site_seed("coastal_headland") % 7919
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := 32
	var rings := 12
	for peninsula in peninsulas:
		var bearing := deg_to_rad(float(peninsula[0]))
		var distance := float(peninsula[1])
		var footprint := float(peninsula[2])
		var peak := float(peninsula[3])
		# Hard guard: never let a distant shore creep inside the playable
		# headland's keep-out radius.
		if distance - footprint < 325.0:
			continue
		var centre := Vector2(cos(bearing), sin(bearing)) * distance
		var ridge_seed := seed_value + int(distance) * 13
		var mist := smoothstep(440.0, 780.0, distance)
		var coastal_tint := Color.WHITE.lerp(Color(1.68, 1.51, 1.86), mist)
		var rows: Array = []
		var row_normals: Array = []
		var row_colors: Array = []
		for ring in range(rings + 1):
			var q := float(ring) / float(rings)
			var radius := maxf(footprint * q, 0.35)
			var row_points: Array = []
			var row_norms: Array = []
			var row_cols: Array = []
			for seg in range(segments):
				var angle := TAU * float(seg) / float(segments)
				var dir := Vector2(cos(angle), sin(angle))
				var x := centre.x + dir.x * radius
				var z := centre.y + dir.y * radius
				var height := _coastal_isle_height(
					x, z, radius, footprint, peak, water_level, ridge_seed
				)
				var rx := Vector2(x + 3.0 - centre.x, z - centre.y).length()
				var rz := Vector2(x - centre.x, z + 3.0 - centre.y).length()
				var hx := _coastal_isle_height(
					x + 3.0, z, rx, footprint, peak, water_level, ridge_seed
				)
				var hz := _coastal_isle_height(
					x, z + 3.0, rz, footprint, peak, water_level, ridge_seed
				)
				var normal := Vector3(height - hx, 3.0, height - hz).normalized()
				var dome := pow(maxf(1.0 - q * q, 0.0), 1.4)
				# Near-white vertex colours so the dark pine-slate albedo stays
				# authoritative: a hair lighter on the wooded crest, sinking
				# toward a wet darker skirt at the waterline.
				var color := Color(1.0, 1.0, 1.0).lerp(Color(1.22, 1.18, 1.10), dome * 0.45)
				color = color.lerp(Color(0.62, 0.68, 0.70), (1.0 - dome) * 0.50)
				row_points.append(Vector3(x, height, z))
				row_norms.append(normal)
				row_cols.append(color * coastal_tint)
			rows.append(row_points)
			row_normals.append(row_norms)
			row_colors.append(row_cols)

		for ring in range(rings):
			var row0_points: Array = rows[ring]
			var row1_points: Array = rows[ring + 1]
			var row0_normals: Array = row_normals[ring]
			var row1_normals: Array = row_normals[ring + 1]
			var row0_colors: Array = row_colors[ring]
			var row1_colors: Array = row_colors[ring + 1]
			for seg in range(segments):
				var next := (seg + 1) % segments
				_add_horizon_tri(
					st,
					row0_points[seg], row0_points[next], row1_points[seg],
					row0_normals[seg], row0_normals[next], row1_normals[seg],
					row0_colors[seg], row0_colors[next], row1_colors[seg]
				)
				_add_horizon_tri(
					st,
					row0_points[next], row1_points[next], row1_points[seg],
					row0_normals[next], row1_normals[next], row1_normals[seg],
					row0_colors[next], row1_colors[next], row1_colors[seg]
				)

	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var instance := MeshInstance3D.new()
	instance.name = "CoastalPeninsulas"
	instance.mesh = mesh
	_peninsula_season_material = StandardMaterial3D.new()
	_peninsula_season_material.albedo_color = Color(0.16, 0.24, 0.22)
	_peninsula_season_material.roughness = 0.95
	_peninsula_season_material.metallic = 0.0
	_peninsula_season_material.vertex_color_use_as_albedo = true
	instance.material_override = _peninsula_season_material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(instance)
	_layer_nodes.append(instance)


## World-space height of one distant coastal isle vertex. A smooth FBM-domed
## headland that peaks 14..32 m above the sea and eases to 8 m below the water
## at its base, so the shoreline tapers underwater with no hard edge.
func _coastal_isle_height(
	x: float,
	z: float,
	radius: float,
	footprint: float,
	peak: float,
	water_level: float,
	isle_seed: int
) -> float:
	var q := clampf(radius / maxf(footprint, 1.0), 0.0, 1.0)
	# Smoothly tapers underwater at the rim with zero hard edge, while strong
	# multi-octave ridged noise carves irregular multi-peaked Welsh sea cliffs
	# instead of smooth parabolic domes.
	var envelope := pow(maxf(1.0 - q * q, 0.0), 1.25)
	var n1 := 1.0 - absf(_value_noise(x * 0.016, z * 0.016, isle_seed) * 2.0 - 1.0)
	var n2 := 1.0 - absf(_value_noise(x * 0.038 + 13.0, z * 0.038 - 9.0, isle_seed + 17) * 2.0 - 1.0)
	var n3 := _value_noise(x * 0.085 - 5.0, z * 0.085 + 7.0, isle_seed + 41)
	var crag := clampf(n1 * 0.55 + n2 * 0.30 + n3 * 0.15, 0.0, 1.0)
	var ridge_height := peak * (0.22 + 1.08 * crag * crag)
	return water_level - 8.0 + (ridge_height + 8.0) * envelope


## Thousands of distant pines and broadleaf crowns scattered across the horizon
## ring (`r = 96..340 m`), clustered hard into groves along the north/south
## riverbanks. Without them the ring's riverbanks end in a straight rectangle at
## the terrain border; the woodland now continues naturally toward the fog as a
## rich, continuous Nordic river valley instead of two bare bars of trees on an
## empty green sheet. Coastal headland never gets a ring, so it is skipped here
## too.
## Phase 21B: both bands are 2.6x denser (~1560 / ~1090 crowns) so the Bohus
## Hero and Keep Close-up views read as continuous forest along the banks and
## back ridge instead of scattered dots.
func _scatter_horizon_trees(
	site_id: String, water_level: float, centre: Vector2, horizon_points: Array
) -> void:
	var seed_value := _site_seed(site_id) % 7919
	var pine_rng := RandomNumberGenerator.new()
	pine_rng.seed = _site_seed(site_id) + 71
	var leaf_rng := RandomNumberGenerator.new()
	leaf_rng.seed = _site_seed(site_id) + 73
	var bohus := site_id == "bohus_bagaholmen"
	var pine_target := 1560 if bohus else 1560
	var leaf_target := 780 if bohus else 1092
	var pine_layer := _create_layer("HorizonPines", _pine_mesh, null, pine_target, false)
	var leaf_layer := _create_layer("HorizonBroadleaf", _broadleaf_mesh, null, leaf_target, false)
	if bohus:
		_place_bohus_woodland(pine_layer, pine_rng, horizon_points, centre, water_level)
		_place_bohus_woodland(leaf_layer, leaf_rng, horizon_points, centre, water_level)
		return
	# Phase 22B: one shared set of grove centres so pines and broadleaf crowns
	# interlock into the same natural forested banks and woodland clumps.
	var grove_centres := _horizon_grove_centres(
		centre, _horizon_inner_radius(site_id), seed_value
	)
	_place_horizon_band(
		pine_layer, pine_target, pine_rng, site_id, water_level, centre,
		seed_value, grove_centres
	)
	_place_horizon_band(
		leaf_layer, leaf_target, leaf_rng, site_id, water_level, centre,
		seed_value, grove_centres
	)


## Phase 22B: deterministic grove centres around the horizon perimeter. The old
## sinuous sine-noise threshold painted narrow ribbon bands of trees ("snake"
## contours). Instead, 14..18 grove centres are seeded around the ring with a
## broad radial jitter, so crowns gather into organic woodland clumps with open glades
## between them. Each centre stores (x, z, radius).
func _horizon_grove_centres(
	centre: Vector2, base_inner: float, seed_value: int
) -> Array[Vector3]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 977
	var centres: Array[Vector3] = []
	var grove_count := 14 + int(abs(seed_value) % 5)
	for g in range(grove_count):
		var angle := (
			TAU * (float(g) + rng.randf_range(-0.28, 0.28)) / float(grove_count)
		)
		var radius := base_inner + rng.randf_range(-10.0, 205.0)
		var x := centre.x + cos(angle) * radius
		var z := centre.y + sin(angle) * radius
		centres.append(Vector3(x, z, rng.randf_range(26.0, 62.0)))
	return centres


## Smooth radial falloff in [0, 1] for the nearest grove centre: full density
## at each heart, feathered to zero across a soft 45%..100% radius shoulder.
func _grove_falloff(x: float, z: float, centres: Array[Vector3]) -> float:
	var best := 0.0
	for c in centres:
		var d := Vector2(x - c.x, z - c.y).length()
		best = maxf(best, 1.0 - smoothstep(c.z * 0.45, c.z, d))
	return best


func _place_horizon_band(
	layer: MultiMeshInstance3D,
	target: int,
	rng: RandomNumberGenerator,
	site_id: String,
	water_level: float,
	centre: Vector2,
	seed_value: int,
	grove_centres: Array[Vector3]
) -> void:
	var mm := layer.multimesh
	var base_inner := _horizon_inner_radius(site_id)
	var placed := 0
	var trakai_islands := [
		Vector3(-175.0, -165.0, 34.0),
		Vector3(-275.0, -310.0, 48.0),
		Vector3(-240.0, -470.0, 56.0),
		Vector3(150.0, -215.0, 32.0),
		Vector3(310.0, -150.0, 44.0),
		Vector3(-200.0, -55.0, 28.0),
	]
	var max_attempts := target * (48 if site_id == "trakai_island" else 24)
	for _i in range(max_attempts):
		if placed >= target:
			break
		var x := 0.0
		var z := 0.0
		var radius := 0.0
		if site_id == "trakai_island":
			# Place 92% of the horizon tree budget directly on the 6 Lake Galvė
			# glacial islands and the rest on the southern Trakai peninsula
			# (z > 140 m), so every island is lushly forested with zero stray
			# lone trees peeking out on the distant east/west horizon.
			if rng.randf() < 0.92:
				var isl: Vector3 = trakai_islands[rng.randi() % trakai_islands.size()]
				var ia := rng.randf_range(0.0, TAU)
				var ir := sqrt(rng.randf()) * isl.z * 1.15
				x = isl.x + cos(ia) * ir
				z = isl.y + sin(ia) * ir
				radius = Vector2(x - centre.x, z - centre.y).length()
			else:
				x = rng.randf_range(-260.0, 260.0)
				z = rng.randf_range(145.0, 340.0)
				radius = Vector2(x - centre.x, z - centre.y).length()
		else:
			# Start just inside the inner ring so the crowns overlap the ±120 m
			# terrain seam and the woodland bridges the tile border naturally; the
			# power bias still thickens the band toward the fogged horizon.
			radius = 96.0 + pow(rng.randf(), 0.68) * 244.0
			var angle := rng.randf_range(0.0, TAU)
			# Match the ring's own per-angle inner shoreline wobble: a crown must
			# stand on the ring surface, never float over the terrain hole the
			# wobble opens up at this bearing.
			var shore := _value_noise(
				cos(angle) * 2.4 + 11.0, sin(angle) * 2.4 + 7.0,
				seed_value + 613
			)
			var inner_radius := base_inner + (shore - 0.5) * 10.0
			# Let the band reach a few metres inside the ring's inner rim so its
			# crowns overlap the tile border instead of stopping short of it.
			if radius < inner_radius - 6.0:
				continue
			x = centre.x + cos(angle) * radius
			z = centre.y + sin(angle) * radius
		# Only crowns in the border band (or fully outside the tile) belong to
		# the horizon layer: the interior is already forested by the on-tile
		# scatter, and this keeps the ±120 m seam continuously covered.
		if absf(x) < 106.0 and absf(z) < 106.0:
			continue
		var radial_t := inverse_lerp(base_inner, HORIZON_OUTER_RADIUS, radius)
		var t := pow(clampf(radial_t, 0.0, 1.0), 1.0 / 1.35)
		var ridge := _horizon_fbm3(x, z, seed_value)
		var height := _horizon_terrain_height(x, z, ridge, t, site_id, water_level)
		# Keep every crown clear of the water and the carved river bed.
		var min_water_clear := 0.55 if site_id == "trakai_island" else 2.2
		if height <= water_level + min_water_clear:
			continue
		var spot := Vector3(x, height, z)
		if site_id != "trakai_island":
			# Phase 22B: natural clustered groves. The old sine-noise threshold
			# carved narrow sinuous ribbons of trees across the ring; accepting by
			# smooth radial falloff from 14..18 deterministic grove centres instead
			# gathers the crowns into organic forested banks and woodland clumps
			# with open sunlit glades between them. Broad jitter feathers every
			# grove edge so no contour or ribbon can read in plan view.
			var grove_hit := _grove_falloff(x, z, grove_centres)
			var grove_jitter := 0.70 + rng.randf() * 0.55
			var grove_accept := clampf(0.005 + grove_hit * 1.25 * grove_jitter, 0.0, 1.0)
			if rng.randf() > grove_accept:
				continue
		else:
			# On Lake Galvė, densely forest every distant glacial island right
			# to its shore, and keep a lush continuous treeline on the far shore.
			if radius > 560.0 and rng.randf() > 0.72:
				continue
		# Phase 22B: a wider 0.85..1.90 scale range gives each grove a natural
		# mix of young saplings and tall mature crowns, so the woodland masses
		# read as layered forest rather than one flat wall of identical trees.
		var scale := (
			rng.randf_range(1.15, 2.25)
			if site_id == "trakai_island"
			else rng.randf_range(0.85, 1.90)
		)
		mm.set_instance_transform(
			placed, _transform_at(spot, scale, rng, 0.045)
		)
		var tint := Color(
			rng.randf_range(0.86, 1.10),
			rng.randf_range(0.86, 1.10),
			rng.randf_range(0.86, 1.10)
		)
		mm.set_instance_color(placed, tint)
		placed += 1
	mm.visible_instance_count = placed


## Interpolate the same two triangles emitted by _build_horizon_ring. Within
## an angular wedge, each ring edge separates inner and outer radii.
func _sample_horizon_surface(point: Vector2, centre: Vector2, rows: Array) -> float:
	var angle := fposmod((point - centre).angle(), TAU)
	var seg := mini(int(angle / TAU * HORIZON_SEGMENTS), HORIZON_SEGMENTS - 1)
	var next := (seg + 1) % HORIZON_SEGMENTS
	var low := 0
	var high := HORIZON_RINGS + 1
	while low < high:
		var mid := (low + high) >> 1
		var first: Vector3 = rows[mid][seg]
		var last: Vector3 = rows[mid][next]
		var edge_start := Vector2(first.x, first.z)
		var edge := Vector2(last.x, last.z) - edge_start
		if edge.cross(point - edge_start) > 0.0:
			high = mid
		else:
			low = mid + 1
	if low == 0 or low > HORIZON_RINGS:
		return -INF
	var a: Vector3 = rows[low - 1][seg]
	var b: Vector3 = rows[low - 1][next]
	var c: Vector3 = rows[low][seg]
	var d: Vector3 = rows[low][next]
	var bp := Vector2(b.x, b.z)
	var cp := Vector2(c.x, c.z)
	if (cp - bp).cross(point - bp) > 0.0:
		a = b
		b = d
	var ap := Vector2(a.x, a.z)
	var ab := Vector2(b.x, b.z) - ap
	var ac := cp - ap
	var offset := point - ap
	var area := ab.cross(ac)
	return a.y + (b.y - a.y) * offset.cross(ac) / area + (c.y - a.y) * ab.cross(offset) / area


## Four wooded slope belts and two deeper stands wrap the river bend.
## Both species share the curved footprints and sample the rendered terrain.
func _place_bohus_woodland(
	layer: MultiMeshInstance3D, rng: RandomNumberGenerator, rows: Array,
	centre: Vector2, water_level: float
) -> void:
	var mm := layer.multimesh
	var belts := [
		Vector4(-170.0, -20.0, -138.0, -110.0),
		Vector4(-48.0, 104.0, -119.0, -143.0),
		Vector4(-140.0, 12.0, 149.0, 105.0),
		Vector4(-16.0, 138.0, 109.0, 148.0),
		Vector4(-230.0, -95.0, -43.0, -76.0),
		Vector4(-230.0, -95.0, 77.0, 108.0),
		# Eastern & northeastern valley conifer/woodland belts visible behind
		# the fortress in mid-tower and summer overview angles.
		Vector4(125.0, 265.0, -105.0, -20.0),
		Vector4(135.0, 295.0, 15.0, 125.0),
		Vector4(-55.0, 195.0, -225.0, -180.0),
	]
	var bank_target := 115 if layer.name == &"HorizonPines" else 62
	var east_target := 245 if layer.name == &"HorizonPines" else 108
	var west_target := maxi(40, (mm.instance_count - bank_target * 4 - east_target * 3) >> 1)
	var placed := 0
	for index in range(belts.size()):
		var belt: Vector4 = belts[index]
		var west := index == 4 or index == 5
		var east := index >= 6
		var target_per_belt := east_target if east else (west_target if west else bank_target)
		# E2: groves instead of one wavy line. Sampling a single lerp line with a
		# sine wave and a narrow lateral spread drew the far banks as ruler rows
		# of crowns. Each belt now seeds its own grove centres (shared by both
		# species via a belt-only seed, so pines and broadleaf mix in the same
		# stands) and trees gather around them; a few stragglers keep the
		# glades between groves from reading as empty holes.
		var groves := _bohus_belt_groves(belt, index, west, east)
		var weight_total := 0.0
		for g in groves:
			weight_total += g.z * g.z
		var belt_count := 0
		for _attempt in range(target_per_belt * 12):
			if belt_count >= target_per_belt:
				break
			var point: Vector2
			if rng.randf() < 0.16:
				var t := rng.randf()
				var half := lerpf(16.0, 40.0, sin(t * PI))
				var axis := Vector2(belt.y - belt.x, belt.w - belt.z).normalized()
				point = (
					Vector2(lerpf(belt.x, belt.y, t), lerpf(belt.z, belt.w, t))
					+ Vector2(-axis.y, axis.x) * rng.randf_range(-half, half)
				)
			else:
				var pick := rng.randf() * weight_total
				var grove: Vector3 = groves[groves.size() - 1]
				for g in groves:
					pick -= g.z * g.z
					if pick <= 0.0:
						grove = g
						break
				# Sum of two uniforms: dense heart, feathered edge.
				var r := (rng.randf() + rng.randf()) * 0.5 * grove.z * 1.25
				var a := rng.randf_range(0.0, TAU)
				point = Vector2(grove.x + cos(a) * r, grove.y + sin(a) * r * 0.8)
			var height := _sample_horizon_surface(point, centre, rows)
			if height < water_level + 4.0:
				continue
			var age := _tree_age_scale(rng, 1.05, 1.70) if east else _tree_age_scale(rng, 0.90, 1.50)
			var tree_scale := age.x
			# Seat distant horizon canopies low into the hillside undergrowth so
			# tall bare lower trunks never form an orange picket-fence row along
			# the riverbanks (especially the right bank of 04_river).
			var is_pine := layer.name == &"HorizonPines"
			var sink := (1.85 if is_pine else 1.10) * tree_scale
			var spot := Vector3(point.x, height - sink, point.y)
			if Rect2(GROUNDING_MASK_ORIGIN, Vector2.ONE * GROUNDING_MASK_SPAN).has_point(point):
				_record_canopy(spot, tree_scale)
			mm.set_instance_transform(placed, _tree_transform(spot, age, rng, 0.045))
			var tint := rng.randf_range(0.80, 1.06)
			if is_pine:
				# Deep Nordic spruce-conifer greens with subtle cool-shadow variety.
				var spruce := Color(0.58, 0.74, 0.62).lerp(Color(0.78, 0.88, 0.70), rng.randf())
				mm.set_instance_color(placed, spruce * tint)
			else:
				# Late-summer golden-olive birch/oak crowns contrasting with spruce.
				var leaf := Color(0.76, 0.86, 0.56).lerp(Color(1.02, 0.94, 0.60), rng.randf())
				mm.set_instance_color(placed, leaf * tint)
			placed += 1
			belt_count += 1
	mm.visible_instance_count = placed
	_counts[String(layer.name)] = placed


## E2: grove centres (x, z, radius) along one Bohus woodland belt. Seeded by
## the belt alone so the pine and broadleaf passes share the same stands.
func _bohus_belt_groves(belt: Vector4, index: int, west: bool, east: bool) -> Array[Vector3]:
	var rng := RandomNumberGenerator.new()
	rng.seed = _site_seed("bohus_bagaholmen") + 977 + index * 131
	var start := Vector2(belt.x, belt.z)
	var stop := Vector2(belt.y, belt.w)
	var axis := (stop - start).normalized()
	var side := Vector2(-axis.y, axis.x)
	var length := start.distance_to(stop)
	var count := maxi(3, int(length / (34.0 if east else 28.0)))
	var reach := 26.0 if west else (12.0 if east else 20.0)
	var groves: Array[Vector3] = []
	for g in range(count):
		var t := (float(g) + rng.randf_range(0.1, 0.9)) / float(count)
		var along := start.lerp(stop, t)
		var offset := rng.randf_range(-1.0, 1.0) * reach
		var radius := rng.randf_range(10.0, 22.0) if east else rng.randf_range(12.0, 30.0)
		var heart := along + side * offset
		groves.append(Vector3(heart.x, heart.y, radius))
	return groves


func _horizon_inner_radius(site_id: String) -> float:
	if site_id == "bohus_bagaholmen":
		return BOHUS_HORIZON_INNER_RADIUS
	return HORIZON_INNER_RADIUS


## World-space ground height for one horizon vertex. `coastal_headland` keeps
## gentle, varied landward hills in the +4..+18 m band instead of a giant smooth
## dome wall; Bagaholmen carves the two real river channels into the relief.
func _horizon_terrain_height(
	x: float,
	z: float,
	ridge: float,
	t: float,
	site_id: String,
	water_level: float
) -> float:
	if site_id == "coastal_headland":
		return water_level + 4.0 + 14.0 * ridge
	# The inner edge tucks in just above the water and rises smoothly into
	# rolling mid-tone hills, so no black gap or hard step shows at the terrain
	# border. The far ring grows taller so the skyline still meets the fog.
	var rise := smoothstep(0.0, 0.60, t)
	var hill := water_level + 7.0 + 28.0 * ridge + 16.0 * t
	# Layered distant horizon: past t = 0.58 of the ring a second, taller Nordic
	# mountain range lifts behind the near wooded riverbanks, so the skyline is
	# a misty blue-green layered range instead of a single flat horizontal line
	# at the edge of the fog.
	var far_ridge := smoothstep(0.58, 0.96, t) * (18.0 + 26.0 * ridge)
	hill += far_ridge
	var height := lerpf(water_level + 4.6, hill, rise)
	if site_id == "trakai_island":
		return _trakai_lake_galve_height(x, z, ridge, t, water_level)
	if site_id == "bohus_bagaholmen":
		height = _carve_bohus_rivers(x, z, height, water_level)
		# Organic island-clearing mask. A circular inner ring cut a rounded-
		# rectangle hole of open water around Bagaholmen in plan view. Instead,
		# every vertex inside a noise-feathered elliptical clearing around the
		# island is dropped to a river bed 4.5 m under the surface, and the
		# shoreline blends across a 16 m band straight into the carved Nordre
		# älv / Göta älv banks, so the playable island floats in a natural
		# curved river fork rather than a decal-shaped lake.
		var dist_island := Vector2(x * 0.82, z * 1.15).length()
		var clearing := 98.0 + (ridge - 0.5) * 26.0
		if dist_island < clearing + 16.0:
			var shore := smoothstep(clearing, clearing + 16.0, dist_island)
			height = lerpf(water_level - 4.5, height, shore)
	return height


## Vast Lake Galvė basin for Trakai Island Castle: wide open lake stretching
## 400–820 m north, east, and west with scattered wooded glacial islands, while
## the Trakai town mainland shore begins south of the wooden footbridge.
func _trakai_lake_galve_height(
	x: float, z: float, ridge: float, t: float, water_level: float
) -> float:
	# Gentle Lithuanian glacial moraine shores (no steep Nordic mountains).
	var shore_hill := water_level + 3.8 + 16.0 * ridge + 12.0 * smoothstep(0.35, 1.0, t)
	# Asymmetric lake basin matching the real Lake Galvė satellite geometry:
	# - North (z < 0): vast open lake out to ~760 m
	# - East/West: wide channels out to ~420-480 m
	# - South (z > 0): Trakai mainland peninsula starts around z ~ 125-155 m
	var shore_wobble := (ridge - 0.5) * 95.0
	var rad_x := 460.0 + shore_wobble
	var rad_z := (760.0 + shore_wobble * 1.2) if z < 0.0 else (140.0 + shore_wobble * 0.35)
	var basin_d := Vector2(x / maxf(rad_x, 80.0), z / maxf(rad_z, 80.0)).length()
	var lake_bed := water_level - 4.8
	var mainland_t := smoothstep(0.92, 1.18, basin_d)
	var h := lerpf(lake_bed, shore_hill, mainland_t)

	# Scattered wooded glacial islands in Lake Galvė (matching the satellite map):
	# low, irregular organic silhouettes densely clothed in forest.
	var islands := [
		Vector3(-175.0, -165.0, 34.0),
		Vector3(-275.0, -310.0, 48.0),
		Vector3(-240.0, -470.0, 56.0),
		Vector3(150.0, -215.0, 32.0),
		Vector3(310.0, -150.0, 44.0),
		Vector3(-200.0, -55.0, 28.0),
	]
	for idx in range(islands.size()):
		var isl: Vector3 = islands[idx]
		var dx := x - isl.x
		var dz := z - isl.y
		var d := Vector2(dx, dz).length()
		var ang := atan2(dz, dx)
		var lobe := (
			1.0
			+ 0.24 * sin(ang * 2.0 + float(idx) * 1.7)
			+ 0.16 * cos(ang * 3.0 - float(idx) * 1.1)
		)
		var r := isl.z * lobe + (ridge - 0.5) * 18.0
		if d < r * 1.40:
			var mask := 1.0 - smoothstep(r * 0.42, r * 1.32, d)
			var isl_h := water_level + 1.6 + 2.4 * ridge
			h = maxf(h, lerpf(lake_bed, isl_h, mask))
	return h


## Carve ONE wide, super-smooth Bagaholmen river valley into the ring instead
## of the two narrow parallel cuts that produced jagged white/green triangle
## spikes. A single broad channel (`z ≈ -0.12x`, half-width 48 m) blends down to
## a bed 5.5 m under the water over a 42 m alluvial bank, so the water surface
## always sits clear of the geometry and no white cliff/wall can appear at the
## far edge of the river.
##
## Past the playable island the centreline bows into a slow meander and the
## valley narrows, so the river bends away between the wooded hills instead of
## shooting dead straight to 920 m and painting a stark pale V-wedge that points
## at the edge of the world.
func _carve_bohus_rivers(
	x: float, z: float, height: float, water_level: float
) -> float:
	var half_width := 48.0
	var bend := smoothstep(130.0, 340.0, absf(x)) * sin(x * 0.0055) * 95.0
	var centre := -0.12 * x + bend
	var distance := absf(z - centre)
	# Beyond 480 m the far valley closes in slightly so the wooded hills wrap
	# naturally around the bend and the channel melts into the fog.
	var far_taper := smoothstep(480.0, 760.0, Vector2(x, z).length())
	half_width *= lerpf(1.0, 0.72, far_taper)
	if distance >= half_width:
		return height
	# Deep enough that even a coarse ring vertex whose neighbours bulge up
	# still sits well under the water plane: no rock lip, no white wall.
	var bed := water_level - 5.5
	# 42 m of smooth bank transition: the wide smoothstep leaves a soft river
	# valley with zero narrow crests. The bank scales with the tapered width so
	# the narrowed far channel keeps a flat bed rather than pinching to a slit.
	var bank_start := maxf(half_width - 42.0, half_width * 0.25)
	var bank := smoothstep(bank_start, half_width, distance)
	return lerpf(bed, height, bank)


## Deterministic domain-warped 3D fractal Brownian motion in [0, 1]. The warp
## breaks the ridgelines into interlocking spurs and the fifth octave adds
## real crest detail, so the hills never read as a smooth 2D green sheet.
func _horizon_fbm3(x: float, z: float, seed_value: int) -> float:
	var warp_x := (
		_value_noise(x * 0.0018, z * 0.0018, seed_value + 911) - 0.5
	) * 62.0
	var warp_z := (
		_value_noise(x * 0.0018 + 19.3, z * 0.0018 - 11.7, seed_value + 1231) - 0.5
	) * 62.0
	var px := x + warp_x
	var pz := z + warp_z
	var total := 0.0
	var amplitude := 1.0
	var weight := 0.0
	var frequency := 0.0026
	for octave in range(5):
		var n := _value_noise3(
			px * frequency,
			float(octave) * 7.31,
			pz * frequency,
			seed_value + octave * 173
		)
		# Ridged transform sharpens the high ground into readable crests.
		var ridged := 1.0 - absf(n * 2.0 - 1.0)
		total += amplitude * (0.55 + 0.45 * ridged)
		weight += amplitude
		amplitude *= 0.52
		frequency *= 2.07
	var mean := total / maxf(weight, 1e-6)
	# The ridged blend only spans [0.55, 1.0]; remap so valleys and crests use
	# the full colour and relief range.
	return clampf((mean - 0.55) / 0.45, 0.0, 1.0)


func _value_noise(x: float, z: float, seed_value: int) -> float:
	var x0 := floori(x)
	var z0 := floori(z)
	var fx := x - float(x0)
	var fz := z - float(z0)
	var sx := fx * fx * (3.0 - 2.0 * fx)
	var sz := fz * fz * (3.0 - 2.0 * fz)
	var n00 := _hash01(x0, z0, seed_value)
	var n10 := _hash01(x0 + 1, z0, seed_value)
	var n01 := _hash01(x0, z0 + 1, seed_value)
	var n11 := _hash01(x0 + 1, z0 + 1, seed_value)
	var top := lerpf(n00, n10, sx)
	var bottom := lerpf(n01, n11, sx)
	return lerpf(top, bottom, sz)


func _value_noise3(x: float, y: float, z: float, seed_value: int) -> float:
	var x0 := floori(x)
	var y0 := floori(y)
	var z0 := floori(z)
	var fx := x - float(x0)
	var fy := y - float(y0)
	var fz := z - float(z0)
	var sx := fx * fx * (3.0 - 2.0 * fx)
	var sy := fy * fy * (3.0 - 2.0 * fy)
	var sz := fz * fz * (3.0 - 2.0 * fz)
	var n000 := _hash03(x0, y0, z0, seed_value)
	var n100 := _hash03(x0 + 1, y0, z0, seed_value)
	var n010 := _hash03(x0, y0 + 1, z0, seed_value)
	var n110 := _hash03(x0 + 1, y0 + 1, z0, seed_value)
	var n001 := _hash03(x0, y0, z0 + 1, seed_value)
	var n101 := _hash03(x0 + 1, y0, z0 + 1, seed_value)
	var n011 := _hash03(x0, y0 + 1, z0 + 1, seed_value)
	var n111 := _hash03(x0 + 1, y0 + 1, z0 + 1, seed_value)
	var nx00 := lerpf(n000, n100, sx)
	var nx10 := lerpf(n010, n110, sx)
	var nx01 := lerpf(n001, n101, sx)
	var nx11 := lerpf(n011, n111, sx)
	var ny0 := lerpf(nx00, nx10, sy)
	var ny1 := lerpf(nx01, nx11, sy)
	return lerpf(ny0, ny1, sz)


func _hash01(ix: int, iz: int, seed_value: int) -> float:
	# Mask to 31 bits between steps so the 64-bit multiplications can never
	# overflow; the result is identical on every platform.
	var h := (ix * 73856093) ^ (iz * 19349663) ^ (seed_value * 83492791)
	h = h & 0x7FFFFFFF
	h = (h ^ (h >> 13)) * 1274126177
	h = h & 0x7FFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / 16777216.0


func _hash03(ix: int, iy: int, iz: int, seed_value: int) -> float:
	var h := (
		(ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791)
		^ (seed_value * 2654435761)
	)
	h = h & 0x7FFFFFFF
	h = (h ^ (h >> 13)) * 1274126177
	h = h & 0x7FFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / 16777216.0


## Slope/elevation and distance shading for the horizon relief: deep mossy
## Nordic woodland in the shaded valleys, richer green on the sunlit ridges and
## dark wet rock at the waterline. Kept deliberately dark so the ring matches
## the near terrain's forest greens with no bright pale-yellow seam.
func _horizon_color(
	ridge: float,
	elevation: float,
	water_level: float,
	normal: Vector3,
	distance_t: float,
	sea: bool
) -> Color:
	if sea:
		return Color(0.22, 0.30, 0.26)
	var valley := Color(0.16, 0.27, 0.12)
	var sunlit := Color(0.24, 0.34, 0.15)
	var far := Color(0.20, 0.28, 0.23)
	# The layered far mountain range behind the near banks: a cool atmospheric
	# blue-slate so the distant silhouette reads with genuine aerial perspective
	# rather than a dark near-black cut-out on the sky.
	var distant := Color(0.32, 0.42, 0.48)
	var slope := clampf((1.0 - normal.y) * 3.2, 0.0, 1.0)
	var lit := clampf(
		smoothstep(0.34, 0.88, ridge) * 0.72 + slope * 0.28, 0.0, 1.0
	)
	var color := valley.lerp(sunlit, lit)
	# Wet riverbed and shoreline darken toward a cool sediment green.
	if elevation < water_level + 0.25:
		color = color.lerp(Color(0.12, 0.16, 0.15), 0.60)
	# Aerial perspective: far ridges settle toward the cool fogged blue-green
	# long before the depth fog takes over.
	color = color.lerp(far, smoothstep(0.22, 1.0, distance_t) * 0.85)
	# Outer third of the ring blends a further step into the misty blue-slate
	# far range, so the second horizon layer sits behind the near woodland
	# under real atmospheric haze instead of meeting it as an equal-value band.
	color = color.lerp(distant, smoothstep(0.55, 0.98, distance_t) * 0.62)
	return color


## Load and cache every imported tree variant plus the shared leaf-card and bark
## materials. Runs once: the meshes are reused by every MultiMesh layer.
func _ensure_tree_meshes() -> void:
	if _pine_card_mat == null:
		_pine_card_mat = _make_card_material(
			PINE_CARD_TEXTURE, PINE_CARD_ALPHA_SCISSOR, PINE_CARD_WIND
		)
	if _birch_card_mat == null:
		_birch_card_mat = _make_card_material(
			BIRCH_CARD_TEXTURE, BIRCH_CARD_ALPHA_SCISSOR, BIRCH_CARD_WIND
		)
	if _broadleaf_card_mat == null:
		_broadleaf_card_mat = _make_card_material(
			BROADLEAF_CARD_TEXTURE, BROADLEAF_CARD_ALPHA_SCISSOR, BROADLEAF_CARD_WIND
		)
	if _pine_bark_mat == null:
		# Rich reddish-brown Scots-pine bark over the grayscale baked vertex AO.
		_pine_bark_mat = _make_tree_bark_material(Color(0.32, 0.18, 0.11))
	if _birch_bark_mat == null:
		# Weathered silvery-grey birch bark; baked dark base & lenticels stay visible.
		_birch_bark_mat = _make_tree_bark_material(Color(0.68, 0.65, 0.60))
	if _broadleaf_bark_mat == null:
		# Rich dark-brown weathered oak/ash bark.
		_broadleaf_bark_mat = _make_tree_bark_material(Color(0.22, 0.16, 0.11))
	if _pine_meshes.is_empty():
		_load_tree_variants(
			PINE_TREE_PATHS, _pine_bark_mat, _pine_card_mat, _pine_meshes
		)
	if _birch_meshes.is_empty():
		_load_tree_variants(
			BIRCH_TREE_PATHS, _birch_bark_mat, _birch_card_mat, _birch_meshes
		)
	if _broadleaf_meshes.is_empty():
		_load_tree_variants(
			BROADLEAF_TREE_PATHS, _broadleaf_bark_mat, _broadleaf_card_mat,
			_broadleaf_meshes
		)
	_apply_card_wind(_reduced_motion)


## Import every GLB in `paths` and apply the species bark + foliage materials.
## A failed load simply leaves fewer variants; an empty list triggers the
## procedural mesh fallback in `_create_tree_layers`.
func _load_tree_variants(
	paths: Array[String],
	bark: Material,
	foliage: Material,
	target: Array[Mesh]
) -> void:
	for path in paths:
		var mesh := _load_glb_mesh(path)
		if mesh == null:
			continue
		_apply_tree_materials(mesh, bark, foliage)
		target.append(mesh)


## Instantiate a glTF/GLB model as a temporary scene (caller frees it).
## Prefers the imported PackedScene: exported builds pack only the imported
## scene, never the source .glb, so parsing the raw file there finds nothing
## and the trees, cliffs and rocks vanish. Falls back to parsing the source
## with GLTFDocument on a fresh checkout that has not been imported yet.
func _instantiate_model(res_path: String) -> Node:
	if ResourceLoader.exists(res_path):
		var packed := load(res_path) as PackedScene
		if packed != null:
			return packed.instantiate()
	var abs_path := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_path):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(abs_path, state) != OK:
		return null
	return document.generate_scene(state)


## Load a model and return its tree MeshInstance3D's mesh (with LODs); the
## mesh resource outlives the temporary scene, which is freed.
func _load_glb_mesh(res_path: String) -> Mesh:
	var scene := _instantiate_model(res_path)
	if scene == null:
		return null
	var mesh_instance := _find_tree_mesh_instance(scene)
	var mesh: Mesh = null
	if mesh_instance != null:
		mesh = _with_lods(mesh_instance.mesh)
	scene.free()
	return mesh


## Depth-first search for the GLB's TreeMesh instance, preferring a node whose
## name says TreeMesh and falling back to any mesh instance in the scene.
func _find_tree_mesh_instance(root: Node) -> MeshInstance3D:
	var first: MeshInstance3D = null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mesh_instance := node as MeshInstance3D
			if mesh_instance.mesh != null:
				if mesh_instance.name.to_lower().contains("tree"):
					return mesh_instance
				if first == null:
					first = mesh_instance
		for child in node.get_children():
			stack.append(child)
	return first


## Surface 0 (Bark) receives the matte species bark material; surface 1
## (Foliage) receives the species leaf-card shader. Surface names are honoured
## when present so a reordered export can never swap bark and leaves.
func _apply_tree_materials(mesh: Mesh, bark: Material, foliage: Material) -> void:
	var array_mesh := mesh as ArrayMesh
	if array_mesh == null:
		return
	var surface_count := array_mesh.get_surface_count()
	if surface_count == 0:
		return
	var bark_at := 0
	var foliage_at := surface_count - 1
	for surface in range(surface_count):
		var label := ""
		var existing := array_mesh.surface_get_material(surface)
		if existing != null:
			label = String(existing.resource_name).to_lower()
		if label.contains("foliage") or label.contains("leaf"):
			foliage_at = surface
		elif (
			label.contains("bark")
			or label.contains("trunk")
			or label.contains("wood")
		):
			bark_at = surface
	array_mesh.surface_set_material(bark_at, bark)
	if foliage_at != bark_at:
		array_mesh.surface_set_material(foliage_at, foliage)


## Matte species bark: vertex colours carry the baked bark AO and lenticels,
## while `albedo_color` adds a clean warm/silvery species tint on top.
func _make_tree_bark_material(tint: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.albedo_color = tint
	material.roughness = 0.94
	material.metallic = 0.0
	material.cull_mode = BaseMaterial3D.CULL_BACK
	return material


## Alpha-scissor botanical leaf-card material bound to the imported GLB crowns.
## Falls back to the procedural leaf-card material only if the shader is absent.
func _make_card_material(
	texture_path: String, alpha_scissor: float, wind_strength: float
) -> Material:
	var texture := _load_surface_texture(texture_path)
	if ResourceLoader.exists(FOLIAGE_CARD_SHADER_PATH):
		var shader := load(FOLIAGE_CARD_SHADER_PATH) as Shader
		if shader != null:
			var material := ShaderMaterial.new()
			material.shader = shader
			material.set_shader_parameter("leaf_tex", texture)
			material.set_shader_parameter("alpha_scissor", alpha_scissor)
			material.set_shader_parameter("wind_strength", wind_strength)
			material.set_shader_parameter("season_tint", Vector3.ONE)
			material.set_shader_parameter("snow_cover", 0.0)
			material.set_shader_parameter("autumn_warmth", 0.0)
			return material
	return _make_leaf_card_material(false)


## Load an authored card/surface texture through the shared loader.
func _load_surface_texture(res_path: String) -> Texture2D:
	return TEXTURE_LOADER.texture(res_path)


func _ensure_meshes() -> void:
	_ensure_tree_meshes()
	if _pine_mesh == null:
		_pine_mesh = _build_pine_mesh()
	if _birch_mesh == null:
		_birch_mesh = _build_birch_mesh()
	if _broadleaf_mesh == null:
		_broadleaf_mesh = _build_broadleaf_mesh()
	if _boulder_mesh == null:
		for i in range(ROCK_SCAN_PATHS.size()):
			var loaded := _load_cc0_rock_mesh(ROCK_SCAN_PATHS[i])
			if loaded == null:
				continue
			_rock_scan_meshes.append(loaded)
			_rock_scan_materials.append(loaded.surface_get_material(0) as StandardMaterial3D)
			_rock_scan_factors.append(ROCK_SCAN_ALBEDO_FACTORS[i])
		if not _rock_scan_meshes.is_empty():
			_boulder_mesh = _rock_scan_meshes[0]
			_cc0_rock_material = _rock_scan_materials[0]
		else:
			_boulder_mesh = _build_boulder_mesh()
	if _tuft_mesh == null:
		_tuft_mesh = _build_tuft_mesh()
	if _grass_clump_mesh == null:
		_grass_clump_mesh = _build_grass_clump_mesh()
	if _grass_blade_mesh == null:
		_grass_blade_mesh = _build_grass_blade_mesh()
	if _flower_clump_mesh == null:
		_flower_clump_mesh = _build_flower_clump_mesh()
	if _ivy_patch_mesh == null:
		_ivy_patch_mesh = _build_ivy_patch_mesh()
		_ivy_patch_meshes = [_ivy_patch_mesh]
		for variant in range(1, IVY_VARIANTS.size()):
			_ivy_patch_meshes.append(_build_ivy_patch_mesh(variant))
	if _shrub_mesh == null:
		_shrub_mesh = _build_wall_shrub_mesh()
	if _cliff_slab_meshes.is_empty():
		for variant in range(CLIFF_MODEL_PATHS.size()):
			var mesh := _load_glb_mesh(CLIFF_MODEL_PATHS[variant]) as ArrayMesh
			if mesh == null:
				mesh = _build_cliff_slab_mesh(variant)
			_cliff_slab_meshes.append(mesh)


## Sturdy spruce trunk with three angled fork branches (surface 0) beneath a
## dense two-layer canopy (surface 1): a steeply pitched inner foliage core
## plus overlapping drooping conical boughs. The card normals are authored
## radially outward from the crown axis, so the whole conifer shades as one
## sculptural puff of needles instead of stacked faceted cones. Phase 17A: the
## old 44 near-horizontal cards left vertical air gaps between tiers, which
## Headland's low sun sliced into razor-sharp parallel "comb" shadow stripes
## across the meadow; steep, overlapping cards close those gaps.
func _build_pine_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Phase 36B: tall clear Scots-pine bole. The lowest bough tier now starts
	# around a third of the tree's height, leaving the reddish-brown lower
	# trunk genuinely visible instead of burying it in needles at the turf.
	_add_cylinder(st, 0.0, 2.70, 0.26, 0.14, 7, PINE_TRUNK, PINE_TRUNK_LIGHT)
	_add_branch(
		st, Vector3(0.0, 2.02, 0.0), Vector3(0.66, 3.15, 0.30),
		0.09, 0.045, 5, PINE_TRUNK, PINE_TRUNK_LIGHT
	)
	_add_branch(
		st, Vector3(0.0, 2.34, 0.0), Vector3(-0.60, 3.60, -0.32),
		0.08, 0.040, 5, PINE_TRUNK, PINE_TRUNK_LIGHT
	)
	_add_branch(
		st, Vector3(0.0, 3.05, 0.0), Vector3(0.34, 4.30, -0.48),
		0.07, 0.035, 5, PINE_TRUNK, PINE_TRUNK_LIGHT
	)
	var mesh := st.commit()

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x51F0
	# A slight crown offset plus a rising lean gives the conifer an asymmetric,
	# wind-shaped poise instead of a perfectly vertical cone.
	var crown_centre := Vector3(0.16, 3.95, -0.10)
	var lean := Vector3(0.10, 0.0, -0.06)
	# Inner foliage core: 20 small-to-medium cards hugging the trunk, pitched
	# steeply rather than flat, so low-angle sunlight cannot slice through
	# horizontal Venetian-blind gaps between tiers.
	for i in range(20):
		var t := float(i) / 19.0
		var y := lerpf(2.30, 5.90, t)
		var ring_radius := lerpf(0.58, 0.08, t)
		var angle := rng.randf_range(0.0, TAU)
		var centre := Vector3(cos(angle), 0.0, sin(angle)) * (
			ring_radius * rng.randf_range(0.52, 1.0)
		) + lean * t
		centre.y = y + rng.randf_range(-0.09, 0.09)
		var size := lerpf(1.75, 0.85, t)
		var basis := Basis(Vector3.UP, angle + rng.randf_range(-0.5, 0.5))
		basis = basis * Basis(Vector3.RIGHT, rng.randf_range(0.32, 0.68))
		basis = basis * Basis(Vector3.BACK, rng.randf_range(0.0, TAU))
		_add_leaf_card(
			st, centre, size, basis, crown_centre,
			PINE_DARK, PINE_LIGHT, 2.0, 6.2, rng.randf_range(0.90, 1.10)
		)
	# Outer drooping conical boughs: 56 cards overlapping continuously. A
	# low-frequency tier wobble and non-uniform bough sizes break the silhouette
	# into irregular, layered, slightly asymmetric needle tiers.
	for i in range(56):
		var t := float(i) / 55.0
		var y := lerpf(2.10, 6.25, t)
		var tier_wobble := 0.86 + 0.18 * sin(t * 11.0 + 1.7)
		var ring_radius := lerpf(1.55, 0.12, pow(t, 0.90)) * tier_wobble
		var angle := rng.randf_range(0.0, TAU)
		var centre := Vector3(cos(angle), 0.0, sin(angle)) * (
			ring_radius * rng.randf_range(0.68, 1.02)
		) + lean * t
		centre.y = y + rng.randf_range(-0.12, 0.12)
		var size := clampf(
			lerpf(2.05, 1.05, t) * rng.randf_range(0.86, 1.10), 1.02, 2.08
		)
		var basis := Basis(Vector3.UP, angle + rng.randf_range(-0.6, 0.6))
		basis = basis * Basis(Vector3.RIGHT, rng.randf_range(0.62, 1.08))
		basis = basis * Basis(Vector3.BACK, rng.randf_range(0.0, TAU))
		_add_leaf_card(
			st, centre, size, basis, crown_centre,
			PINE_DARK, PINE_LIGHT, 2.0, 6.3, rng.randf_range(0.90, 1.10)
		)
	st.commit(mesh)
	return _finalize_tree_mesh(mesh, true)


## Slender white-barked birch with dark scars and angled branches (surface 0)
## under 40 airy light-green/gold leaf cards (surface 1).
func _build_birch_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Trunk baked as stacked tapered segments so the dark horizontal birch bark
	# rings live in the trunk's own vertex colours, flush with the bark instead
	# of protruding as false hoops. Each [start, end] pair is a band; the odd
	# entries are the dark scars that break up the pale white pipe.
	var trunk_height := 4.10
	var trunk_base_radius := 0.20
	var trunk_top_radius := 0.10
	var bark_segments: Array = [
		[0.00, 1.04, false], [1.04, 1.16, true],
		[1.16, 2.00, false], [2.00, 2.12, true],
		[2.12, 2.82, false], [2.82, 2.94, true],
		[2.94, 3.42, false], [3.42, 3.54, true],
		[3.54, 4.10, false],
	]
	for segment in bark_segments:
		var y0: float = segment[0]
		var y1: float = segment[1]
		var scar: bool = segment[2]
		var r0 := lerpf(trunk_base_radius, trunk_top_radius, y0 / trunk_height)
		var r1 := lerpf(trunk_base_radius, trunk_top_radius, y1 / trunk_height)
		var c0 := BIRCH_MARK if scar else BIRCH_BARK_SHADE
		var c1 := BIRCH_MARK if scar else BIRCH_BARK
		_add_cylinder(st, y0, y1, r0, r1, 7, c0, c1)
	_add_branch(
		st, Vector3(0.0, 3.00, 0.0), Vector3(0.62, 4.25, 0.24),
		0.06, 0.030, 5, BIRCH_BARK_SHADE, BIRCH_BARK
	)
	_add_branch(
		st, Vector3(0.0, 3.60, 0.0), Vector3(-0.55, 4.75, -0.22),
		0.05, 0.026, 5, BIRCH_BARK_SHADE, BIRCH_BARK
	)
	var mesh := st.commit()

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xB1C4
	var crown_centre := Vector3(0.0, 4.75, 0.0)
	var clusters: Array = [
		[Vector3(0.0, 4.65, 0.0), 1.02],
		[Vector3(0.60, 4.35, 0.24), 0.72],
		[Vector3(-0.52, 4.45, -0.30), 0.76],
		[Vector3(0.18, 5.25, -0.34), 0.66],
		[Vector3(-0.28, 5.05, 0.42), 0.60],
		[Vector3(0.36, 5.55, 0.20), 0.48],
	]
	for i in range(40):
		var cluster: Array = clusters[i % clusters.size()]
		var centre: Vector3 = cluster[0]
		var radius: float = cluster[1]
		centre += _random_in_unit_sphere(rng) * radius
		var size := rng.randf_range(1.10, 1.65)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		basis = basis * Basis(Vector3.RIGHT, rng.randf_range(-1.25, 1.25))
		basis = basis * Basis(Vector3.BACK, rng.randf_range(0.0, TAU))
		_add_leaf_card(
			st, centre, size, basis, crown_centre,
			BIRCH_LEAF_DARK, BIRCH_LEAF_GOLD, 3.5, 6.0, rng.randf_range(0.90, 1.10)
		)
	st.commit(mesh)
	return _finalize_tree_mesh(mesh, false)


## Lush rounded broadleaf crown: a stout oak/alder trunk with three angled fork
## branches (surface 0) beneath 52 overlapping painterly leaf-cluster cards
## (surface 1) gathered into six organic puffed lobes. Card normals radiate from
## the crown centre so the whole canopy shades as one soft backlit cloud.
func _build_broadleaf_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cylinder(st, 0.0, 3.30, 0.28, 0.17, 7, BROADLEAF_BARK, BROADLEAF_BARK_LIGHT)
	# Phase 36B: four angled upper limbs diverge from the upper trunk (60-75%
	# of its height), splitting the canopy into an open, multi-limbed oak/ash
	# frame so the crown can never read as one central lollipop puff.
	var upper_limbs: Array = [
		[Vector3(0.0, 2.00, 0.0), Vector3(1.18, 3.95, 0.42), 0.125, 0.060],
		[Vector3(0.0, 2.14, 0.0), Vector3(-1.10, 4.15, -0.48), 0.115, 0.055],
		[Vector3(0.0, 2.30, 0.0), Vector3(0.34, 4.60, -0.82), 0.100, 0.050],
		[Vector3(0.0, 2.48, 0.0), Vector3(-0.32, 4.35, 0.76), 0.090, 0.045],
	]
	for limb in upper_limbs:
		_add_branch(
			st, limb[0] as Vector3, limb[1] as Vector3, float(limb[2]), float(limb[3]),
			5, BROADLEAF_BARK, BROADLEAF_BARK_LIGHT
		)
	var mesh := st.commit()

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x0A4C
	# Slightly off-centre crown so the whole silhouette leans a touch.
	var crown_centre := Vector3(0.10, 4.75, -0.06)
	# Six irregular leaf-card clusters at varied heights and radial offsets: the
	# mass is deliberately ragged and asymmetric, with open sky between lobes.
	var lobes: Array = [
		[Vector3(0.0, 4.62, 0.02), 1.18],
		[Vector3(1.48, 4.06, 0.40), 0.82],
		[Vector3(-1.34, 4.42, -0.54), 0.86],
		[Vector3(0.40, 5.52, -0.66), 0.72],
		[Vector3(-0.70, 5.28, 0.72), 0.64],
		[Vector3(0.98, 4.96, 0.74), 0.60],
	]
	for i in range(56):
		var lobe: Array = lobes[i % lobes.size()]
		var centre: Vector3 = lobe[0]
		var radius: float = lobe[1]
		centre += _random_in_unit_sphere(rng) * radius
		var size := rng.randf_range(1.15, 2.10)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		basis = basis * Basis(Vector3.RIGHT, rng.randf_range(-1.45, 1.45))
		basis = basis * Basis(Vector3.BACK, rng.randf_range(0.0, TAU))
		_add_leaf_card(
			st, centre, size, basis, crown_centre,
			BROADLEAF_LEAF_BOTTOM, BROADLEAF_LEAF_HIGHLIGHT,
			2.6, 6.6, rng.randf_range(0.88, 1.12)
		)
	st.commit(mesh)
	return _finalize_tree_mesh(mesh, false)


## Attach the matte bark and alpha-scissor leaf-card materials to a two-surface
## tree mesh. The layer must pass `material_override = null` so both render.
func _finalize_tree_mesh(mesh: ArrayMesh, is_pine: bool) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() < 2:
		return mesh
	mesh.surface_set_material(0, _make_material())
	mesh.surface_set_material(1, _make_leaf_card_material(is_pine))
	return mesh


## Load a Poly Haven CC0 photogrammetry rock GLTF at runtime, normalising it to
## a ~1 m unit radius so it drops into all boulder, rubble and wall-base cobble
## scatter layers with its baked 1K PBR diffuse/normal/ORM material intact.
## Baked twin of a rock scan source: `<dir>/<scan>_baked.res`.
func rock_baked_path(gltf_res_path: String) -> String:
	return "%s/%s_baked.res" % [gltf_res_path.get_base_dir(), gltf_res_path.get_file().get_basename()]


## Load a rock scan. Exports ship only the baked mesh (normalised, decimated
## to ROCK_SCAN_MAX_TRIS, LOD chain, graded material referencing the imported
## textures) written by `tools/bake_rock_scans.gd`; the full-resolution glTF
## sources are excluded from export presets. Without a bake (fresh checkout,
## source changed) the scan is rebuilt from the glTF at load.
func _load_cc0_rock_mesh(gltf_res_path: String) -> ArrayMesh:
	var baked := rock_baked_path(gltf_res_path)
	if ResourceLoader.exists(baked):
		var mesh := load(baked) as ArrayMesh
		if mesh != null:
			return mesh
	return build_cc0_rock_mesh(gltf_res_path)


## Normalise, decimate and LOD one rock scan from its glTF source.
func build_cc0_rock_mesh(gltf_res_path: String) -> ArrayMesh:
	var scene := _instantiate_model(gltf_res_path)
	if scene == null:
		return null

	var found_mesh: Mesh = null
	var found_mat: Material = null
	var stack: Array[Node] = [scene]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and mi.mesh.get_surface_count() > 0:
				found_mesh = mi.mesh
				found_mat = mi.get_active_material(0)
				if found_mat == null:
					found_mat = mi.mesh.surface_get_material(0)
				break
		for child in cur.get_children():
			stack.append(child)

	var out_mesh: ArrayMesh = null
	if found_mesh != null:
		var arrays := found_mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.size() > 0:
			var aabb := found_mesh.get_aabb()
			var centre := aabb.position + aabb.size * 0.5
			var half_max := maxf(maxf(aabb.size.x, aabb.size.y), aabb.size.z) * 0.5
			var inv_scale := 1.0 / maxf(half_max, 0.001)
			var norm_verts := PackedVector3Array()
			norm_verts.resize(verts.size())
			for i in range(verts.size()):
				var v := (verts[i] - centre) * inv_scale
				# Seat rock base slightly below y=0 so it embeds naturally in soil.
				v.y += 0.15
				norm_verts[i] = v
			arrays[Mesh.ARRAY_VERTEX] = norm_verts
			# The scans are 12k-90k triangles and instanced hundreds of times;
			# their baked normal maps carry the surface detail, so LOD0 is
			# decimated to a budget and then gets its own LOD chain. Without
			# LODs rock_09 alone cost 9 M triangles per frame.
			arrays = _decimate_arrays(arrays, ROCK_SCAN_MAX_TRIS)
			out_mesh = ArrayMesh.new()
			out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out_mesh = _with_lods(out_mesh)

			if found_mat is StandardMaterial3D:
				var mat := (found_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				# Dark charcoal-slate Nordic granite tint so shoreline boulders
				# match the dark crag bedrock instead of reading as warm brown.
				mat.albedo_color = Color(0.24, 0.28, 0.33, 1.0)
				mat.vertex_color_use_as_albedo = false
				var arm: Texture2D = mat.roughness_texture
				mat.roughness_texture = null
				mat.roughness = ROCK_SCAN_ROUGHNESS
				mat.metallic_texture = null
				mat.metallic = 0.0
				if arm != null:
					mat.ao_enabled = true
					mat.ao_texture = arm
					mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				out_mesh.surface_set_material(0, mat)

	scene.free()
	return out_mesh


## Replace a triangle surface's index buffer with the first meshoptimizer LOD
## at or under `max_tris`. Unreferenced vertices stay (memory only).
func _decimate_arrays(arrays: Array, max_tris: int) -> Array:
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if indices.is_empty() or indices.size() / 3 <= max_tris:
		return arrays
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	importer.generate_lods(25.0, 60.0, [])
	for lod in range(importer.get_surface_lod_count(0)):
		var lod_indices := importer.get_surface_lod_indices(0, lod)
		if lod_indices.size() / 3 <= max_tris:
			return _compact_arrays(arrays, lod_indices)
	return arrays


## Keep only the vertices `indices` references, in first-use order, so the
## decimated scan doesn't drag its full-resolution vertex buffer along.
func _compact_arrays(arrays: Array, indices: PackedInt32Array) -> Array:
	var remap := {}
	var order := PackedInt32Array()
	var new_indices := PackedInt32Array()
	new_indices.resize(indices.size())
	for i in range(indices.size()):
		var old := indices[i]
		if not remap.has(old):
			remap[old] = order.size()
			order.append(old)
		new_indices[i] = remap[old]
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for slot in range(Mesh.ARRAY_MAX):
		var source: Variant = arrays[slot]
		if source == null or slot == Mesh.ARRAY_INDEX:
			continue
		var per_vertex := 1
		if slot == Mesh.ARRAY_TANGENT or slot == Mesh.ARRAY_WEIGHTS or slot == Mesh.ARRAY_BONES:
			per_vertex = 4
		var packed: Variant = source.duplicate()
		packed.resize(order.size() * per_vertex)
		for v in range(order.size()):
			for k in range(per_vertex):
				packed[v * per_vertex + k] = source[order[v] * per_vertex + k]
		out[slot] = packed
	out[Mesh.ARRAY_INDEX] = new_indices
	return out


func _build_boulder_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# A faceted granite bladder with flat-shaded faces. Instances stretch it
	# non-uniformly so one mesh reads as many different shoreline rocks.
	_add_rock_sphere(st, Vector3.ZERO, 1.0, GRANITE_MID, 7, 5, 0.30)
	return st.commit()


## One splayed five-blade grass micro-cluster: 25 triangles rooted inside a tight
## 0.26 m patch (one tall centre blade plus four staggered, splayed neighbours).
## Every blade is a curved, tapered ribbon with three root-to-tip rings (two
## quads and a sealed tip triangle, 5 triangles each) rising to its own authored
## height with a smooth forward arc, so no two blades in a cluster read alike.
## UV = (side, t) where side is -1 on the left edge, +1 on the right edge and 0
## at the tip, so `grass_blade.gdshader` can drive its quadratic bend, wind
## waves, edge fattening and root-to-tip AO straight from the mesh. Each blade
## carries its own forward-facing normal, pre-rotated into the cluster frame, so
## every ribbon catches sky light instead of flashing as it turns. Vertex colours
## carry the authored meadow ramp, because the carpet uses no per-instance COLOR
## stream (the instance count is far too high to pay for the extra calls).
func _build_grass_blade_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 3 crossed botanical grass-tuft cards at 0°, 60°, 120° (6 triangles total,
	# ~4x fewer triangles than the old 25-tri chunky cluster while rendering ~44
	# slender arched blades + seed stalks per card via grass_tuft_card.png).
	var half_w := 0.34
	var height := 0.46
	var sink_y := -0.02
	var root_col := Color(0.80, 0.85, 0.76)
	var tip_col := Color(1.0, 1.0, 1.0)
	for c in range(3):
		var yaw := deg_to_rad(float(c) * 60.0)
		var turn := Basis(Vector3.UP, yaw)
		var tilt := turn * Basis(Vector3.RIGHT, deg_to_rad(8.0))
		var normal := (tilt * Vector3(0.0, 0.35, 1.0).normalized()).normalized()
		var bl := turn * Vector3(-half_w, sink_y, 0.0)
		var br := turn * Vector3(half_w, sink_y, 0.0)
		var tl := tilt * Vector3(-half_w, height, 0.0)
		var tr := tilt * Vector3(half_w, height, 0.0)
		_add_blade_vertex(st, bl, normal, Vector2(0.0, 0.0), root_col)
		_add_blade_vertex(st, br, normal, Vector2(1.0, 0.0), root_col)
		_add_blade_vertex(st, tr, normal, Vector2(1.0, 1.0), tip_col)
		_add_blade_vertex(st, bl, normal, Vector2(0.0, 0.0), root_col)
		_add_blade_vertex(st, tr, normal, Vector2(1.0, 1.0), tip_col)
		_add_blade_vertex(st, tl, normal, Vector2(0.0, 1.0), tip_col)
	return st.commit()


func _add_blade_vertex(
	st: SurfaceTool, vertex: Vector3, normal: Vector3, uv: Vector2, color: Color
) -> void:
	st.set_normal(normal)
	st.set_uv(uv)
	st.set_color(color)
	st.add_vertex(vertex)


func _build_tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Phase 38B: a lush 14-blade meadow tussock instead of the old skinny
	# 11-straw pinch. Six tall inner blades form the heart of the clump and
	# eight shorter outer blades splay wide to fill a soft, cushiony 0.7-0.9 m
	# footprint, so the tuft still reads as a dense mound from top-down and
	# side-on instead of a few vertical straws. Every blade is a two-segment
	# tapered ribbon: wide arched base, narrower mid, soft point.
	var blade_count := TUFT_INNER_BLADES + TUFT_OUTER_BLADES
	for i in range(blade_count):
		var inner := i < TUFT_INNER_BLADES
		var slot := i if inner else i - TUFT_INNER_BLADES
		var slots := TUFT_INNER_BLADES if inner else TUFT_OUTER_BLADES
		# Cheap deterministic integer hash gives every blade its own organic
		# proportions without a runtime RNG (the mesh is built exactly once).
		var w0 := float((i * 37 + 11) % 29) / 28.0
		var w1 := float((i * 53 + 7) % 31) / 30.0
		var w2 := float((i * 19 + 23) % 23) / 22.0
		var angle := TAU * (float(slot) + 0.34 * (w0 - 0.5)) / float(slots)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var base_radius: float
		var height: float
		var lean: float
		var half_base: float
		var half_mid: float
		if inner:
			# Tall heart blades: 0.38-0.56 m, gently arching 0.14-0.24 m out.
			base_radius = 0.05 + 0.05 * w2
			height = lerpf(0.38, 0.56, w0)
			lean = lerpf(0.14, 0.24, w1)
			half_base = lerpf(0.08, 0.11, w2) * 0.5
			half_mid = lerpf(0.06, 0.08, w2) * 0.5
		else:
			# Splayed outer blades: 0.22-0.40 m out from the crown, 0.24-0.40 m
			# tall, so the silhouette softens into a broad coastal cushion.
			base_radius = lerpf(0.22, 0.40, w0)
			height = lerpf(0.24, 0.40, w1)
			lean = lerpf(0.10, 0.20, w2)
			half_base = lerpf(0.07, 0.10, w0) * 0.5
			half_mid = lerpf(0.05, 0.07, w1) * 0.5
		var root := dir * base_radius + Vector3(0.0, -0.04, 0.0)
		var mid := dir * (base_radius + lean * 0.42) + Vector3(0.0, height * 0.58, 0.0)
		var tip := dir * (base_radius + lean) + Vector3(0.0, height, 0.0)
		var left := root + side * half_base
		var right := root - side * half_base
		var mid_left := mid + side * half_mid
		var mid_right := mid - side * half_mid
		# One smooth upward-biased normal per blade (never per triangle) keeps
		# the two-segment arch reading as a soft curved surface that catches
		# golden-hour light without faceted breaks.
		var normal := Vector3(dir.x * lean * 0.35, 0.92, dir.z * lean * 0.35).normalized()
		# Three blades carry a drier bentgrass tip so each tussock mixes a little
		# natural sun-bleached straw into the lush green.
		var dry := i == 2 or i == 7 or i == 12
		var tip_col := TUFT_TIP_DRY if dry else TUFT_TIP
		_add_tri_lit_colored(
			st, left, right, mid_right, TUFT_BASE, TUFT_BASE, TUFT_MID, normal
		)
		_add_tri_lit_colored(
			st, left, mid_right, mid_left, TUFT_BASE, TUFT_MID, TUFT_MID, normal
		)
		_add_tri_lit_colored(
			st, mid_left, mid_right, tip, TUFT_MID, TUFT_MID, tip_col, normal
		)
	return st.commit()


## Seven tapered, slightly curved 3D blades in a natural clump: 0.24–0.52 m tall,
## 4.5 cm wide at the root tapering to a pointed tip, radiating at organic angles
## with a gentle outward bend. UV.y runs 0 at the root to 1 at the tip.
## Five distinct modular granite ledge silhouettes (Phase 8B). Every variant is
## a deformed 8-segment x 5-ring rock prism with outward-wound triangles; the
## profile table below drives both the mesh and the scatter sizing so an
## instance can be placed at a real target width and height in metres.
##   0: wide stratified granite terrace ledge (flat mossy top, sheer front)
##   1: tall fractured crag buttress (stepped vertical rib)
##   2: cantilevered stepped shelf (overhanging upper lip)
##   3: angular wedge outcrop (chiselled diagonal facet)
##   4: broad coastal sea-cliff block (heavy base, broken stepped crest)
func _cliff_slab_profile(variant: int) -> Dictionary:
	match variant:
		0:
			return {
				"heights": [0.0, 0.55, 1.15, 1.75, 2.25],
				"rings": [1.0, 1.05, 1.10, 1.02, 0.94],
				"half_x": 3.05, "half_z": 2.45,
				"twist": 0.05, "shear": Vector3(0.24, 0.0, -0.16),
				"jitter": 0.03,
			}
		1:
			return {
				"heights": [0.0, 1.45, 2.90, 4.35, 5.70],
				"rings": [1.0, 1.02, 0.94, 1.06, 0.76],
				"half_x": 1.95, "half_z": 1.80,
				"twist": -0.10, "shear": Vector3(-0.36, 0.0, 0.26),
				"jitter": 0.10,
			}
		2:
			return {
				"heights": [0.0, 0.70, 1.45, 2.20, 2.95],
				"rings": [0.92, 1.00, 1.18, 1.06, 0.84],
				"half_x": 2.60, "half_z": 2.30,
				"twist": 0.08, "shear": Vector3(0.42, 0.0, 0.12),
				"jitter": 0.05,
			}
		3:
			return {
				"heights": [0.0, 1.05, 2.15, 3.20, 4.25],
				"rings": [1.0, 0.90, 1.04, 0.76, 0.48],
				"half_x": 2.55, "half_z": 1.95,
				"twist": 0.12, "shear": Vector3(0.68, 0.0, -0.54),
				"jitter": 0.08,
			}
		_:
			return {
				"heights": [0.0, 1.10, 2.20, 3.35, 4.60],
				"rings": [1.0, 1.03, 0.97, 0.90, 0.82],
				"half_x": 3.45, "half_z": 2.85,
				"twist": -0.05, "shear": Vector3(-0.18, 0.0, 0.24),
				"jitter": 0.14,
			}


func _build_cliff_slab_mesh(variant: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile := _cliff_slab_profile(variant)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xC11F5A + variant * 7919
	var segments := 8
	var ring_heights: Array = profile["heights"]
	var ring_scale: Array = profile["rings"]
	var half_x: float = profile["half_x"]
	var half_z: float = profile["half_z"]
	var shear: Vector3 = profile["shear"]
	var twist: float = profile["twist"]
	var jitter: float = profile["jitter"]
	var seg_angle: Array = []
	var seg_radius: Array = []
	for s in range(segments):
		seg_angle.append(
			TAU * float(s) / float(segments) + rng.randf_range(-0.10, 0.10)
		)
		seg_radius.append(rng.randf_range(0.82, 1.08))
	var ring_points: Array = []
	for r in range(ring_heights.size()):
		var t := float(r) / float(ring_heights.size() - 1)
		var row: Array = []
		for s in range(segments):
			var ang: float = seg_angle[s] + twist * t
			var facet: float = seg_radius[s] * float(ring_scale[r])
			# Deterministic step-fracture ridges: segment bands step inward at
			# the mid rings, and one band juts out as a stratified shelf.
			if r >= 1 and r < 4 and ((s + variant) % 3 == 0):
				facet *= 0.86
			if r == 2 and ((s + variant) % 4 == 0):
				facet *= 1.12
			match variant:
				0:
					# Stacked horizontal bedding planes: alternating narrow and
					# proud bands give a stratified terrace ledge.
					if r == 1 or r == 3:
						facet *= 1.05
				2:
					# Cantilevered shelf: the upper lip overhangs the foot.
					if r == 2 or r == 3:
						facet *= 1.16
				3:
					# Chiselled diagonal facet: one flank recedes as it climbs.
					facet *= 1.0 - 0.34 * t * cos(ang)
				4:
					# Broken stepped crest: the top two rings are jagged blocks.
					if r >= 3:
						facet *= 0.82 + 0.22 * float((s + r) % 3)
			var px := cos(ang) * half_x * facet
			var pz := sin(ang) * half_z * facet
			var py := float(ring_heights[r])
			if r > 0:
				py += rng.randf_range(-jitter, jitter)
			row.append(Vector3(px + shear.x * t * t, py, pz + shear.z * t * t))
		ring_points.append(row)

	# Phase 33B: glacier-smoothed Nordic whaleback. The old cap was a dead-flat
	# tabletop fan, so every Bohus outcrop read as a tilted dinner plate (and
	# winter snow stacked on it like a white plate). The top ring now lifts into
	# sloped shoulders and the cap is rebuilt as concentric parabolic domes with
	# a subtle ridge bias, so each outcrop is a convex, ice-planed bedrock back
	# that snow curves over naturally.
	var top_ring_i := ring_heights.size() - 1
	var top_outer: Array = ring_points[top_ring_i]
	var top_y_flat := float(ring_heights[top_ring_i])
	var dome_rise := clampf(top_y_flat * rng.randf_range(0.26, 0.34), 0.30, 1.35)
	var ridge_yaw := rng.randf_range(0.0, TAU)
	for s in range(segments):
		var ang: float = seg_angle[s] + twist
		var shoulder := dome_rise * (0.13 + 0.045 * sin(ang * 2.0 + float(variant)))
		var shoulder_point: Vector3 = top_outer[s]
		top_outer[s] = shoulder_point + Vector3(0.0, shoulder, 0.0)

	for r in range(ring_heights.size() - 1):
		var row0: Array = ring_points[r]
		var row1: Array = ring_points[r + 1]
		for s in range(segments):
			var nxt := (s + 1) % segments
			var a: Vector3 = row0[s]
			var b: Vector3 = row0[nxt]
			var c: Vector3 = row1[s]
			var d: Vector3 = row1[nxt]
			var mid := (a + b + c + d) * 0.25
			var outward := Vector3(mid.x, 0.0, mid.z)
			# Near-neutral granite shade multipliers; the shader owns the actual
			# rock colour, while these lift sunlit crowns and sink shaded feet.
			var shade0 := 0.94 + 0.025 * float(r) + 0.02 * sin(float(s) * 1.7)
			var shade1 := 0.94 + 0.025 * float(r + 1) + 0.02 * sin(float(s) * 1.7 + 0.6)
			var ca := Color(shade0, shade0, shade0)
			var cb := Color(shade0 * 0.98, shade0, shade0 * 1.01)
			var cc := Color(shade1, shade1, shade1)
			var cd := Color(shade1 * 0.98, shade1, shade1 * 1.01)
			_add_outward_tri(st, a, c, b, outward, ca, cc, cb)
			_add_outward_tri(st, b, c, d, outward, cb, cc, cd)

	# Glacier-planed whaleback cap: concentric parabolic dome rings rising to a
	# low crown, with a ridge bias so the ice-stream smoothing is subtly organic
	# rather than a perfect dome of revolution.
	var top: Array = ring_points[top_ring_i]
	var top_centre := Vector3.ZERO
	for point in top:
		var point_v: Vector3 = point
		top_centre += point_v
	top_centre /= float(segments)
	var dome_base_y := 0.0
	for point in top:
		var base_v: Vector3 = point
		dome_base_y += base_v.y
	dome_base_y /= float(segments)
	var cap_rows: Array = [top]
	var cap_factors := [0.74, 0.46, 0.20]
	for f in cap_factors:
		var cap_factor := float(f)
		var row: Array = []
		for s in range(segments):
			var outer_point: Vector3 = top[s]
			var ang: float = seg_angle[s] + twist
			var ridge := 1.0 + 0.16 * cos(2.0 * (ang - ridge_yaw))
			var rise := dome_rise * (1.0 - cap_factor * cap_factor) * ridge
			row.append(Vector3(
				lerpf(top_centre.x, outer_point.x, cap_factor),
				dome_base_y + rise,
				lerpf(top_centre.z, outer_point.z, cap_factor)
			))
		cap_rows.append(row)
	for k in range(cap_rows.size() - 1):
		var row0: Array = cap_rows[k]
		var row1: Array = cap_rows[k + 1]
		var shade := 1.0 + 0.04 * float(k)
		for s in range(segments):
			var nxt := (s + 1) % segments
			var a: Vector3 = row0[s]
			var b: Vector3 = row0[nxt]
			var c: Vector3 = row1[s]
			var d: Vector3 = row1[nxt]
			var mid := (a + b + c + d) * 0.25
			var normal := Vector3(
				(mid.x - top_centre.x) * 0.55,
				dome_rise * 1.15,
				(mid.z - top_centre.z) * 0.55
			).normalized()
			var ca := Color(shade, shade, shade)
			var cb := Color(shade * 0.99, shade, shade * 1.01)
			var cc := Color(shade + 0.02, shade + 0.02, shade + 0.02)
			var cd := Color(
				(shade + 0.02) * 0.99, shade + 0.02, (shade + 0.02) * 1.01
			)
			_add_outward_tri(st, a, c, b, normal, ca, cc, cb)
			_add_outward_tri(st, b, c, d, normal, cb, cc, cd)
	# Low crown apex closes the ridge so snow sweeps over a rounded back.
	var apex := Vector3(
		top_centre.x, dome_base_y + dome_rise * 1.16, top_centre.z
	)
	var last_row: Array = cap_rows[cap_rows.size() - 1]
	for s in range(segments):
		var nxt := (s + 1) % segments
		var apex_shade := 1.13 + 0.02 * float(s % 3)
		var apex_color := Color(apex_shade, apex_shade, apex_shade)
		_add_outward_tri(
			st, apex, last_row[s], last_row[nxt], Vector3.UP,
			apex_color, apex_color, apex_color
		)

	# Buried bottom cap closes the shell so back-face culling never shows a hole.
	var bottom: Array = ring_points[0]
	var bottom_centre := Vector3.ZERO
	for point in bottom:
		bottom_centre += point
	bottom_centre /= float(segments)
	bottom_centre.y -= 0.25
	for s in range(segments):
		var nxt := (s + 1) % segments
		_add_outward_tri(
			st, bottom_centre, bottom[s], bottom[nxt], Vector3.DOWN,
			Color(0.90, 0.90, 0.90), Color(0.90, 0.90, 0.90), Color(0.90, 0.90, 0.90)
		)
	return st.commit()


func _build_grass_clump_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x6A55
	var root_color := Color(0.14, 0.24, 0.09)
	var mid_color := Color(0.23, 0.37, 0.14)
	var tip_color := Color(0.36, 0.48, 0.20)
	for i in range(GRASS_BLADES_PER_CLUMP):
		var angle := (
			TAU * float(i) / float(GRASS_BLADES_PER_CLUMP)
			+ rng.randf_range(-0.38, 0.38)
		)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var base := dir * rng.randf_range(0.0, 0.035)
		base.y = -0.02
		var height := rng.randf_range(0.26, 0.50)
		var lean := rng.randf_range(0.05, 0.17)
		var mid := base + dir * (lean * 0.45)
		mid.y = base.y + height * 0.55
		var tip := base + dir * lean
		tip.y = base.y + height
		var vary := rng.randf_range(0.90, 1.08)
		# 0.068 m base width: fuller blades that read as a velvety carpet rather
		# than sparse dark needles against the AgX meadow.
		_add_grass_blade(
			st, base, mid, tip, Vector3(-dir.z, 0.0, dir.x),
			0.068 * 0.5, 0.068 * 0.31,
			Color(root_color.r * vary, root_color.g * vary, root_color.b * vary),
			Color(mid_color.r * vary, mid_color.g * vary, mid_color.b * vary),
			Color(tip_color.r * vary, tip_color.g * vary, tip_color.b * vary)
		)
	return st.commit()


## Five meadow blades plus three tiny bright wildflower blooms — cream daisy,
## buttercup gold and soft lavender-pink — on slender green stems.
func _build_flower_clump_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xF10E
	var root_color := Color(0.13, 0.23, 0.09)
	var mid_color := Color(0.22, 0.36, 0.14)
	var tip_color := Color(0.33, 0.46, 0.19)
	for i in range(GRASS_BLADES_PER_FLOWER):
		var angle := (
			TAU * float(i) / float(GRASS_BLADES_PER_FLOWER)
			+ rng.randf_range(-0.42, 0.42)
		)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var base := dir * rng.randf_range(0.0, 0.035)
		base.y = -0.02
		var height := rng.randf_range(0.22, 0.42)
		var lean := rng.randf_range(0.04, 0.15)
		var mid := base + dir * (lean * 0.45)
		mid.y = base.y + height * 0.55
		var tip := base + dir * lean
		tip.y = base.y + height
		_add_grass_blade(
			st, base, mid, tip, Vector3(-dir.z, 0.0, dir.x),
			0.045 * 0.5, 0.045 * 0.31, root_color, mid_color, tip_color
		)
	var petal_colors: Array = [
		Color(0.94, 0.92, 0.80),
		Color(0.92, 0.76, 0.24),
		Color(0.76, 0.64, 0.82),
	]
	for bloom in range(3):
		var angle := TAU * float(bloom) / 3.0 + rng.randf_range(-0.35, 0.35)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var stem_base := dir * rng.randf_range(0.01, 0.06)
		stem_base.y = 0.08 + rng.randf_range(-0.02, 0.03)
		var bloom_centre := stem_base + Vector3(
			0.0, rng.randf_range(0.20, 0.34), 0.0
		)
		var stem_mid := (stem_base + bloom_centre) * 0.5
		var side := Vector3(-dir.z, 0.0, dir.x)
		_add_grass_blade(
			st, stem_base, stem_mid, bloom_centre, side,
			0.012, 0.007, root_color, mid_color, mid_color
		)
		var petal: Color = petal_colors[bloom]
		for p in range(5):
			var pa := TAU * float(p) / 5.0 + rng.randf_range(-0.12, 0.12)
			var pdir := Vector3(
				cos(pa), rng.randf_range(0.05, 0.28), sin(pa)
			).normalized()
			var pside := pdir.cross(Vector3.UP)
			if pside.length_squared() < 1e-6:
				pside = Vector3.RIGHT
			pside = pside.normalized()
			var inner := bloom_centre
			var outer := bloom_centre + pdir * 0.045
			var half := 0.019
			var a := inner - pside * half
			var b := inner + pside * half
			var c := outer + pside * half * 0.45
			var d := outer - pside * half * 0.45
			_add_grass_tri(
				st, a, b, c, petal, petal, petal,
				Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0)
			)
			_add_grass_tri(
				st, a, c, d, petal, petal, petal,
				Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)
			)
		var heart := petal.darkened(0.28)
		_add_grass_tri(
			st, bloom_centre + Vector3(-0.012, 0.0, 0.0),
			bloom_centre + Vector3(0.012, 0.0, 0.0),
			bloom_centre + Vector3(0.0, 0.018, 0.0),
			heart, heart, heart,
			Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(0.5, 1.0)
		)
	return st.commit()


## Three branching shoots carry 32 folded leaf cards, with an opaque woody
## framework tucked against the wall (local +Z points away from the masonry).
## E3: ivy patch silhouettes (seed, shoots, shoot spacing, min/max top).
## One shared mesh made every patch on a wall the same cut-out; variant 0 is
## the original three-shoot patch.
const IVY_VARIANTS := [
	[0x1A1B, 3, 0.62, 4.4, 6.0],
	[0x2C3D, 2, 0.80, 2.8, 4.4],
	[0x4E5F, 4, 0.44, 4.8, 6.8],
]


func _build_ivy_patch_mesh(variant: int = 0) -> ArrayMesh:
	var spec: Array = IVY_VARIANTS[variant]
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stems := SurfaceTool.new()
	stems.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spec[0])
	var bark := Color(0.18, 0.13, 0.09)
	var shoots: int = spec[1]
	for shoot in range(shoots):
		var root_x := (float(shoot) - float(shoots - 1) * 0.5) * float(spec[2])
		var top := rng.randf_range(float(spec[3]), float(spec[4]))
		# Root the woody vine flush against the stepped plinth, then lean
		# slightly inward (-y * 0.030) to hug battered walls and curved drums.
		var previous := Vector3(root_x, -0.08, 0.24)
		for step in range(8):
			var t := 0.06 + 0.94 * pow(float(step) / 7.0, 1.18)
			var y_pos := top * t
			var x_pos := root_x * (1.0 + 0.52 * t) + rng.randf_range(-0.20, 0.20)
			var plinth_drape := (1.0 - smoothstep(0.50, 0.90, y_pos)) * 0.22
			var batter_lean := -y_pos * 0.065 - x_pos * x_pos * 0.035
			var z_hug := plinth_drape + batter_lean
			var node := Vector3(
				x_pos,
				y_pos,
				rng.randf_range(0.012, 0.026) + z_hug
			)
			_add_ivy_stem(stems, previous, node, lerpf(0.038, 0.010, t), bark)
			previous = node
			var side := -1.0 if (step + shoot) % 2 == 0 else 1.0
			var spread := lerpf(0.92, 0.42, t)
			var centre := node + Vector3(side * 0.22 * spread, -0.08, rng.randf_range(0.01, 0.03))
			_add_ivy_stem(stems, node, centre, 0.012, bark)
			_add_ivy_card(leaves, centre, rng.randf_range(0.56, 0.86) * spread, side, rng, z_hug)
			if t < 0.72:
				var inner := node + Vector3(-side * 0.20 * spread, -0.34, 0.012)
				_add_ivy_stem(stems, node, inner, 0.012, bark)
				_add_ivy_card(leaves, inner, rng.randf_range(0.56, 0.82) * spread, -side, rng, z_hug)
	var mesh := leaves.commit()
	if _ivy_season_material != null and variant > 0:
		mesh.surface_set_material(0, _ivy_season_material)
		stems.commit(mesh)
		mesh.surface_set_material(1, _ivy_patch_mesh.surface_get_material(1))
		return mesh
	var material := _make_card_material(
		BROADLEAF_CARD_TEXTURE, 0.38, 0.0 if _reduced_motion else IVY_CARD_WIND
	)
	if material is ShaderMaterial:
		material.set_shader_parameter("base_tint", Vector3.ONE)
		material.set_shader_parameter("season_tint", IVY_SUMMER_TINT)
		# Old and young leaves differ a lot in value; a wide per-card spread
		# breaks the flat cut-out read.
		material.set_shader_parameter("card_value_spread", 0.55)
	mesh.surface_set_material(0, material)
	_ivy_season_material = material
	stems.commit(mesh)
	mesh.surface_set_material(1, _make_ivy_stem_material())
	return mesh


func _add_ivy_card(
	st: SurfaceTool,
	centre: Vector3,
	size: float,
	side: float,
	rng: RandomNumberGenerator,
	plinth_drape: float = 0.0
) -> void:
	var yaw := side * rng.randf_range(0.12, 0.42)
	var pitch := rng.randf_range(-0.28, 0.22)
	var roll := side * rng.randf_range(0.16, 0.85)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)
	var right := basis.x * size * 0.5
	var up := basis.y * size * rng.randf_range(0.48, 0.63)
	var fold := basis.z * size * 0.16
	var jitter := rng.randf()
	var z_min := 0.016 + plinth_drape
	var z_max := 0.075 + plinth_drape
	# Split the full texture down the midrib. Bend the edge normals away
	# from the fold and toward open air so the two wings catch different light.
	for wing in range(2):
		var sign_x := float(wing * 2 - 1)
		var edge := centre + right * sign_x - fold
		var mid_bottom := centre - up
		var mid_top := centre + up + fold * 0.35
		var edge_bottom := edge - up
		var edge_top := edge + up
		var mid_normal := (basis.z + Vector3.BACK * 0.26 + Vector3.UP * 0.14).normalized()
		var edge_normal := (mid_normal + basis.x * sign_x * 0.55).normalized()
		# Keep the relief shallow even where the two wings tilt and fold.
		mid_bottom.z = clampf(mid_bottom.z, z_min, z_max)
		mid_top.z = clampf(mid_top.z, z_min, z_max)
		edge_bottom.z = clampf(edge_bottom.z, z_min, z_max)
		edge_top.z = clampf(edge_top.z, z_min, z_max)
		var u := float(wing)
		var c0 := _ivy_card_channels(mid_bottom, 0.08, jitter)
		var c1 := _ivy_card_channels(edge_bottom, 0.20, jitter)
		var c2 := _ivy_card_channels(edge_top, 0.64, jitter)
		var c3 := _ivy_card_channels(mid_top, 0.88, jitter)
		_add_leaf_tri(
			st, mid_bottom, edge_bottom, edge_top, mid_normal, edge_normal, edge_normal,
			c0, c1, c2, Vector2(0.5, 1.0), Vector2(u, 1.0), Vector2(u, 0.0)
		)
		_add_leaf_tri(
			st, mid_bottom, edge_top, mid_top, mid_normal, edge_normal, mid_normal,
			c0, c2, c3, Vector2(0.5, 1.0), Vector2(u, 0.0), Vector2(0.5, 0.0)
		)


func _ivy_card_channels(point: Vector3, sway: float, jitter: float) -> Color:
	var ao := lerpf(0.55, 1.0, smoothstep(0.04, 0.18, point.z))
	return Color(ao, sway, jitter)


## Phase 33B: one tapered woody stem ribbon between two points on a vine
## centerline. Dark weathered brown, drawn on the ivy mesh's own opaque surface
## so the alpha-scissored leaf cards can never cut the stem away.
func _add_ivy_stem(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	half_width: float,
	color: Color
) -> void:
	var delta := b - a
	if delta.length_squared() < 1e-6:
		return
	var side := delta.cross(Vector3.BACK)
	if side.length_squared() < 1e-6:
		side = Vector3.RIGHT
	side = side.normalized() * maxf(half_width, 0.006)
	var a0 := a - side
	var a1 := a + side
	var b0 := b - side * 0.72
	var b1 := b + side * 0.72
	var normal := Vector3.BACK
	_add_leaf_tri(
		st, a0, a1, b1, normal, normal, normal, color, color, color,
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0)
	)
	_add_leaf_tri(
		st, a0, b1, b0, normal, normal, normal, color, color, color,
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)
	)


## Cozy Tiny Glade flowering shrub: fourteen overlapping leaf-cluster puffs
## (0.8..1.3 m across) form a rounded mossy bush, with six tiny lavender, pink
## and cream blossom clusters tucked into the sunlit crown. Surface 0 is the
## alpha-scissor foliage, surface 1 the bright painted blossoms.
func _build_wall_shrub_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5A4B
	# Place the spherical-normal centre below ground so every leaf card on the
	# shrub — including the lower skirt — carries an upward/outward dome normal
	# that catches sky light instead of pointing underground and crushing black.
	var crown_centre := Vector3(0.0, -0.35, 0.0)
	var puffs: Array = []
	puffs.append([Vector3(0.0, 0.68, 0.0), 0.36])
	for i in range(5):
		var angle := TAU * float(i) / 5.0 + rng.randf_range(-0.25, 0.25)
		puffs.append([
			Vector3(cos(angle) * 0.26, 0.48, sin(angle) * 0.26),
			rng.randf_range(0.32, 0.44),
		])
	for i in range(8):
		var angle := TAU * float(i) / 8.0 + rng.randf_range(-0.22, 0.22)
		puffs.append([
			Vector3(cos(angle) * 0.40, 0.24, sin(angle) * 0.40),
			rng.randf_range(0.28, 0.40),
		])
	for puff in puffs:
		var puff_centre: Vector3 = puff[0]
		var puff_radius: float = puff[1]
		for _card in range(6):
			var card_centre := puff_centre + _random_in_unit_sphere(rng) * puff_radius * 0.55
			card_centre.y = maxf(card_centre.y, 0.08)
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
			basis = basis * Basis(Vector3.RIGHT, rng.randf_range(-0.85, 0.85))
			basis = basis * Basis(Vector3.BACK, rng.randf_range(0.0, TAU))
			_add_leaf_card(
				st,
				card_centre,
				rng.randf_range(0.26, 0.40),
				basis,
				crown_centre,
				SHRUB_LEAF_BOTTOM,
				SHRUB_LEAF_TOP,
				0.0,
				1.05,
				rng.randf_range(0.92, 1.12)
			)
	var shrub := st.commit()

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bloom_centres: Array = [
		Vector3(0.30, 0.86, 0.18),
		Vector3(-0.32, 0.80, 0.12),
		Vector3(0.08, 0.94, -0.24),
		Vector3(-0.14, 0.68, 0.40),
		Vector3(0.42, 0.60, -0.18),
		Vector3(-0.40, 0.58, -0.26),
	]
	var blossom_colors: Array = [
		Color(0.78, 0.66, 0.90),
		Color(0.93, 0.64, 0.75),
		Color(0.97, 0.93, 0.79),
		Color(0.71, 0.62, 0.88),
		Color(0.94, 0.70, 0.80),
		Color(0.98, 0.95, 0.82),
	]
	for i in range(bloom_centres.size()):
		_add_blossom_cluster(
			st,
			bloom_centres[i] * Vector3(0.82, 0.82, 0.82),
			rng.randf_range(0.026, 0.038),
			blossom_colors[i].lerp(Color(0.58, 0.54, 0.48), 0.28),
			rng
		)
	st.commit(shrub)
	shrub.surface_set_material(0, _make_leaf_card_material(false))
	shrub.surface_set_material(1, _make_blossom_material())
	return shrub


## Six tiny painted petals around one blossom centre, each a diamond quad
## facing away from the bush. Bright enough to read as a flower at gameplay
## distance without any bloom or emission bloom pass.
func _add_blossom_cluster(
	st: SurfaceTool,
	centre: Vector3,
	radius: float,
	color: Color,
	rng: RandomNumberGenerator
) -> void:
	var outward := Vector3(centre.x, maxf(centre.y - 0.42, 0.25), centre.z)
	if outward.length_squared() < 1e-5:
		outward = Vector3.UP
	outward = outward.normalized()
	var side := outward.cross(Vector3.UP)
	if side.length_squared() < 1e-5:
		side = Vector3.RIGHT
	side = side.normalized()
	var plane_up := outward.cross(side).normalized()
	for petal in range(6):
		var angle := TAU * float(petal) / 6.0 + rng.randf_range(-0.14, 0.14)
		var direction := side * cos(angle) + plane_up * sin(angle)
		var across := -side * sin(angle) + plane_up * cos(angle)
		var inner := centre + direction * radius * 0.18
		var mid := centre + direction * radius * 0.62 + outward * radius * 0.10
		var tip := centre + direction * radius + outward * radius * 0.16
		var half_w := radius * 0.34
		_add_outward_tri(
			st, inner, mid - across * half_w, tip, outward,
			color, color.lightened(0.06), color
		)
		_add_outward_tri(
			st, inner, tip, mid + across * half_w, outward,
			color, color, color.darkened(0.06)
		)
	_add_outward_tri(
		st,
		centre + side * radius * 0.22,
		centre - side * radius * 0.22,
		centre + plane_up * radius * 0.30,
		outward,
		color.darkened(0.18),
		color.darkened(0.18),
		color.darkened(0.10)
	)


# ---------------------------------------------------------------------------
# Primitive builders
# ---------------------------------------------------------------------------

func _add_tri_colored(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ca: Color,
	cb: Color,
	cc: Color
) -> void:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 1e-12:
		return
	normal = normal.normalized()
	st.set_normal(normal)
	st.set_color(ca)
	st.add_vertex(a)
	st.set_normal(normal)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_normal(normal)
	st.set_color(cc)
	st.add_vertex(c)


## Same as `_add_tri_colored` but with a caller-supplied shading normal, so one
## curved grass blade can share a single smooth upward-biased normal across both
## of its segments instead of faceting along the arch. Tufts render with culling
## disabled, so winding never affects visibility here.
func _add_tri_lit_colored(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ca: Color,
	cb: Color,
	cc: Color,
	normal: Vector3
) -> void:
	st.set_normal(normal)
	st.set_color(ca)
	st.add_vertex(a)
	st.set_normal(normal)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_normal(normal)
	st.set_color(cc)
	st.add_vertex(c)


## Emit one solid triangle whose front face points along `outward`. Godot
## renders clockwise triangles as front faces, so the right-hand normal
## (b−a)×(c−a) of a front face points *into* the solid; two vertices are swapped
## whenever it points out. Explicit normals are authored outward rather than
## derived from the winding, so a slip can never flip foliage black. Optional
## per-vertex colours allow gradient shells (canopy lobes, horizon hills).
func _add_outward_tri(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	outward: Vector3,
	color: Color,
	color_b: Variant = null,
	color_c: Variant = null
) -> void:
	var right_hand := (b - a).cross(c - a)
	if right_hand.length_squared() < 1e-12:
		return
	var normal := outward
	if normal.length_squared() < 1e-9:
		normal = right_hand
	normal = normal.normalized()
	var cb: Color = color if color_b == null else color_b
	var cc: Color = color if color_c == null else color_c
	if right_hand.dot(normal) > 0.0:
		var swap := b
		b = c
		c = swap
		var swap_color := cb
		cb = cc
		cc = swap_color
	st.set_normal(normal)
	st.set_color(color)
	st.add_vertex(a)
	st.set_normal(normal)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_normal(normal)
	st.set_color(cc)
	st.add_vertex(c)


## Emit one horizon-hill triangle with smooth per-vertex relief normals. The
## generic `_add_outward_tri` shares a single upward normal across the face,
## which flattened every ridge when the ring was viewed from above; these
## normals come from the heightfield gradient and are swapped with their
## vertices whenever the winding is flipped.
func _add_horizon_tri(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	na: Vector3,
	nb: Vector3,
	nc: Vector3,
	ca: Color,
	cb: Color,
	cc: Color
) -> void:
	var right_hand := (b - a).cross(c - a)
	if right_hand.length_squared() < 1e-12:
		return
	var normal := na + nb + nc
	if normal.length_squared() < 1e-9:
		return
	normal = normal.normalized()
	if right_hand.dot(normal) > 0.0:
		var swap := b
		b = c
		c = swap
		var swap_normal := nb
		nb = nc
		nc = swap_normal
		var swap_color := cb
		cb = cc
		cc = swap_color
	st.set_normal(na)
	st.set_color(ca)
	st.add_vertex(a)
	st.set_normal(nb)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_normal(nc)
	st.set_color(cc)
	st.add_vertex(c)


func _add_cylinder(
	st: SurfaceTool,
	base_y: float,
	top_y: float,
	base_radius: float,
	top_radius: float,
	segments: int,
	bottom_color: Color,
	top_color: Color
) -> void:
	for i in range(segments):
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var mid := (a0 + a1) * 0.5
		var outward := Vector3(cos(mid), 0.0, sin(mid))
		var b0 := Vector3(cos(a0) * base_radius, base_y, sin(a0) * base_radius)
		var b1 := Vector3(cos(a1) * base_radius, base_y, sin(a1) * base_radius)
		var t0 := Vector3(cos(a0) * top_radius, top_y, sin(a0) * top_radius)
		var t1 := Vector3(cos(a1) * top_radius, top_y, sin(a1) * top_radius)
		_add_outward_tri(st, b0, t0, b1, outward, bottom_color, top_color, bottom_color)
		_add_outward_tri(st, b1, t0, t1, outward, bottom_color, top_color, top_color)


## Tapered cylinder between two arbitrary points, used for angled fork branches.
func _add_branch(
	st: SurfaceTool,
	base: Vector3,
	tip: Vector3,
	base_radius: float,
	top_radius: float,
	segments: int,
	bottom_color: Color,
	top_color: Color
) -> void:
	var axis := tip - base
	if axis.length_squared() < 1e-8:
		return
	axis = axis.normalized()
	var reference := Vector3.UP
	if absf(axis.dot(reference)) > 0.95:
		reference = Vector3.RIGHT
	var u := axis.cross(reference).normalized()
	var v := axis.cross(u).normalized()
	for i in range(segments):
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var n0 := u * cos(a0) + v * sin(a0)
		var n1 := u * cos(a1) + v * sin(a1)
		var outward := (n0 + n1).normalized()
		var b0 := base + n0 * base_radius
		var b1 := base + n1 * base_radius
		var t0 := tip + n0 * top_radius
		var t1 := tip + n1 * top_radius
		_add_outward_tri(st, b0, t0, b1, outward, bottom_color, top_color, bottom_color)
		_add_outward_tri(st, b1, t0, t1, outward, bottom_color, top_color, top_color)


## One painterly leaf-cluster quad. Corners carry proper (0,0)..(1,1) UVs and a
## spherical puff normal pointing radially outward from the canopy centre, so
## every card shades as part of one velvety backlit cloud.
func _add_leaf_card(
	st: SurfaceTool,
	centre: Vector3,
	size: float,
	basis: Basis,
	crown_centre: Vector3,
	bottom_color: Color,
	top_color: Color,
	y_min: float,
	y_max: float,
	vary: float
) -> void:
	var right := basis.x.normalized()
	var up := basis.y.normalized()
	var half_w := size * 0.5
	var half_h := size * 0.5 * 0.92
	var p00 := centre - right * half_w - up * half_h
	var p10 := centre + right * half_w - up * half_h
	var p11 := centre + right * half_w + up * half_h
	var p01 := centre - right * half_w + up * half_h
	var n00 := _puff_normal(p00, crown_centre)
	var n10 := _puff_normal(p10, crown_centre)
	var n11 := _puff_normal(p11, crown_centre)
	var n01 := _puff_normal(p01, crown_centre)
	var c00 := _leaf_card_color(p00.y, y_min, y_max, bottom_color, top_color, vary)
	var c10 := _leaf_card_color(p10.y, y_min, y_max, bottom_color, top_color, vary)
	var c11 := _leaf_card_color(p11.y, y_min, y_max, bottom_color, top_color, vary)
	var c01 := _leaf_card_color(p01.y, y_min, y_max, bottom_color, top_color, vary)
	_add_leaf_tri(
		st, p00, p10, p11, n00, n10, n11, c00, c10, c11,
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0)
	)
	_add_leaf_tri(
		st, p00, p11, p01, n00, n11, n01, c00, c11, c01,
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)
	)


func _puff_normal(point: Vector3, crown_centre: Vector3) -> Vector3:
	var normal := point - crown_centre
	if normal.length_squared() < 1e-6:
		return Vector3.UP
	return normal.normalized()


func _leaf_card_color(
	y: float,
	y_min: float,
	y_max: float,
	bottom_color: Color,
	top_color: Color,
	vary: float
) -> Color:
	var span := maxf(y_max - y_min, 1e-3)
	var t := clampf((y - y_min) / span, 0.0, 1.0)
	var shade := bottom_color.lerp(top_color, smoothstep(0.0, 1.0, t))
	return Color(shade.r * vary, shade.g * vary, shade.b * vary, 1.0)


## One leaf-card triangle with per-vertex puff normals, colours and UVs. The
## winding is forced to agree with the authored outward normal so a flipped card
## can never render as a black back-face.
func _add_leaf_tri(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	na: Vector3,
	nb: Vector3,
	nc: Vector3,
	ca: Color,
	cb: Color,
	cc: Color,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2
) -> void:
	var right_hand := (b - a).cross(c - a)
	if right_hand.length_squared() < 1e-12:
		return
	var outward := na + nb + nc
	if outward.dot(right_hand) > 0.0:
		var swap_point := b
		b = c
		c = swap_point
		var swap_normal := nb
		nb = nc
		nc = swap_normal
		var swap_color := cb
		cb = cc
		cc = swap_color
		var swap_uv := ub
		ub = uc
		uc = swap_uv
	st.set_normal(na)
	st.set_color(ca)
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_normal(nb)
	st.set_color(cb)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_normal(nc)
	st.set_color(cc)
	st.set_uv(uc)
	st.add_vertex(c)


## One three-segment tapered grass blade (root, mid, pointed tip) with per-vertex
## colours and root-to-tip UVs.
func _add_grass_blade(
	st: SurfaceTool,
	base: Vector3,
	mid: Vector3,
	tip: Vector3,
	side: Vector3,
	base_half_width: float,
	mid_half_width: float,
	root_color: Color,
	mid_color: Color,
	tip_color: Color
) -> void:
	var bl := base + side * base_half_width
	var br := base - side * base_half_width
	var ml := mid + side * mid_half_width
	var mr := mid - side * mid_half_width
	_add_grass_tri(
		st, bl, br, mr, root_color, root_color, mid_color,
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 0.55)
	)
	_add_grass_tri(
		st, bl, mr, ml, root_color, mid_color, mid_color,
		Vector2(0.0, 0.0), Vector2(1.0, 0.55), Vector2(0.0, 0.55)
	)
	_add_grass_tri(
		st, ml, mr, tip, mid_color, mid_color, tip_color,
		Vector2(0.0, 0.55), Vector2(1.0, 0.55), Vector2(0.5, 1.0)
	)


func _add_grass_tri(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ca: Color,
	cb: Color,
	cc: Color,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2
) -> void:
	st.set_normal(Vector3.UP)
	st.set_color(ca)
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_normal(Vector3.UP)
	st.set_color(cb)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_normal(Vector3.UP)
	st.set_color(cc)
	st.set_uv(uc)
	st.add_vertex(c)


func _random_in_unit_sphere(rng: RandomNumberGenerator) -> Vector3:
	var point := Vector3(
		rng.randf_range(-1.0, 1.0),
		rng.randf_range(-1.0, 1.0),
		rng.randf_range(-1.0, 1.0)
	)
	if point.length_squared() > 1.0:
		point = point.normalized() * rng.randf()
	return point


func _add_cone(
	st: SurfaceTool,
	base_y: float,
	radius: float,
	height: float,
	segments: int,
	bottom_color: Color,
	tip_color: Color
) -> void:
	var apex := Vector3(0.0, base_y + height, 0.0)
	for i in range(segments):
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var mid := (a0 + a1) * 0.5
		# Side normal of a cone tilts upward by the base radius over the height.
		var outward := Vector3(cos(mid) * height, radius, sin(mid) * height)
		var r0 := Vector3(cos(a0) * radius, base_y, sin(a0) * radius)
		var r1 := Vector3(cos(a1) * radius, base_y, sin(a1) * radius)
		_add_outward_tri(st, r0, apex, r1, outward, bottom_color, tip_color, bottom_color)


func _add_rock_sphere(
	st: SurfaceTool,
	centre: Vector3,
	radius: float,
	base_color: Color,
	segments: int,
	rings: int,
	jitter: float
) -> void:
	var ring_points: Array = []
	for ring in range(rings + 1):
		var v := float(ring) / float(rings)
		var phi := PI * v
		var row: Array = []
		for seg in range(segments):
			var u := float(seg) / float(segments)
			var theta := TAU * u
			var n := Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
			# Deterministic per-vertex lumpiness, so boulders stay faceted and
			# asymmetric without ever looking like a noise-sphere.
			var lump := 1.0 + jitter * (
				sin(theta * 3.0 + phi * 5.0) * 0.55 + sin(theta * 7.0 - phi * 3.0) * 0.45
			)
			row.append(centre + n * radius * lump)
		ring_points.append(row)
	for ring in range(rings):
		var row0: Array = ring_points[ring]
		var row1: Array = ring_points[ring + 1]
		var shade0 := base_color.lerp(GRANITE_LIGHT, float(ring) / float(rings) * 0.25)
		var shade1 := base_color.lerp(GRANITE_DARK, float(ring + 1) / float(rings) * 0.18)
		for seg in range(segments):
			var next := (seg + 1) % segments
			var a: Vector3 = row0[seg]
			var b: Vector3 = row0[next]
			var c: Vector3 = row1[seg]
			var d: Vector3 = row1[next]
			var outward := ((a + b + c + d) * 0.25) - centre
			_add_outward_tri(st, a, c, b, outward, shade0, shade1, shade0)
			_add_outward_tri(st, b, c, d, outward, shade0, shade1, shade1)


## Faceted foliage lobe with a vertical sunlit-top to shaded-bottom gradient.
## The per-vertex colours vary with height and a little azimuthal shading so
## overlapping lobes read as one soft, rounded, sun-catching crown.
func _add_foliage_lobe(
	st: SurfaceTool,
	centre: Vector3,
	radius: float,
	bottom_color: Color,
	top_color: Color,
	segments: int,
	rings: int,
	jitter: float
) -> void:
	var ring_points: Array = []
	var ring_colors: Array = []
	for ring in range(rings + 1):
		var v := float(ring) / float(rings)
		var phi := PI * v
		var row: Array = []
		var row_colors: Array = []
		for seg in range(segments):
			var theta := TAU * float(seg) / float(segments)
			var n := Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
			var lump := 1.0 + jitter * (
				sin(theta * 3.0 + phi * 5.0) * 0.55 + sin(theta * 7.0 - phi * 3.0) * 0.45
			)
			row.append(centre + n * radius * lump)
			# Ring 0 is the top of the sphere (n.y = +1), so sky_t falls from 1
			# at the sunlit crown to 0 at the shaded underside.
			var sky_t := clampf((1.0 - v) * 1.18 - 0.06, 0.0, 1.0)
			var shade := bottom_color.lerp(top_color, smoothstep(0.0, 1.0, sky_t))
			var vary := 0.90 + 0.14 * sin(theta * 5.0 + v * 6.0 + centre.x)
			row_colors.append(Color(shade.r * vary, shade.g * vary, shade.b * vary, 1.0))
		ring_points.append(row)
		ring_colors.append(row_colors)
	for ring in range(rings):
		var row0: Array = ring_points[ring]
		var row1: Array = ring_points[ring + 1]
		var colors0: Array = ring_colors[ring]
		var colors1: Array = ring_colors[ring + 1]
		for seg in range(segments):
			var next := (seg + 1) % segments
			var a: Vector3 = row0[seg]
			var b: Vector3 = row0[next]
			var c: Vector3 = row1[seg]
			var d: Vector3 = row1[next]
			var ca: Color = colors0[seg]
			var cb: Color = colors0[next]
			var cc: Color = colors1[seg]
			var cd: Color = colors1[next]
			var outward := ((a + b + c + d) * 0.25) - centre
			_add_outward_tri(st, a, c, b, outward, ca, cc, cb)
			_add_outward_tri(st, b, c, d, outward, cb, cc, cd)
