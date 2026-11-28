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
##
## Castle exclusion zones are padded 3.5 m around walls, towers, gatehouses,
## keeps, ranges and ditches so no tree ever grows through masonry while the
## woodland still presses close to the outer star bastions.

const EXCLUSION_PADDING := 3.5
## Cleared glacis outside an intact fortress enceinte: no tree may stand within
## this distance of the outer rampart foot, and none inside the wards at all.
const FORTRESS_GLACIS := 10.0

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
const HORIZON_SEGMENTS := 192
const HORIZON_RINGS := 24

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

# Meadow-green grass/heather blades: a deep shaded root rising to a sunlit
# olive-green tip. The old yellow-brown card colours read as scattered cubes.
const FOLIAGE_SHADER_PATH := "res://shaders/foliage.gdshader"

const TUFT_BASE := Color(0.18, 0.30, 0.14)
const TUFT_MID := Color(0.23, 0.36, 0.16)
const TUFT_TIP := Color(0.28, 0.42, 0.18)
const HEATHER_TIP := Color(0.42, 0.30, 0.34)

var _counts: Dictionary = {
	"pines": 0, "birches": 0, "broadleaf": 0, "boulders": 0, "tufts": 0
}
var _layer_nodes: Array[Node3D] = []
var _pine_mesh: ArrayMesh
var _birch_mesh: ArrayMesh
var _broadleaf_mesh: ArrayMesh
var _boulder_mesh: ArrayMesh
var _tuft_mesh: ArrayMesh


## Rebuild every procedural layer for a new scene. Safe to call repeatedly.
func rebuild(
	terrain_mesh: ArrayMesh, elements: Array, site_id: String, water_level: float
) -> void:
	_clear()
	_counts = {"pines": 0, "birches": 0, "broadleaf": 0, "boulders": 0, "tufts": 0}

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

	_scatter_pines(verts, normals, zones, site_id, water_level, pine_rng)
	_scatter_birches(verts, normals, zones, site_id, water_level, birch_rng)
	_scatter_broadleaf(verts, normals, zones, site_id, water_level, broadleaf_rng)
	_scatter_boulders(verts, normals, zones, site_id, water_level, rock_rng)
	_scatter_tufts(verts, normals, zones, castle_centre, site_id, water_level, tuft_rng)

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
		_build_horizon_ring(site_id, water_level, terrain_centre)
		_scatter_horizon_trees(site_id, water_level, terrain_centre)
	else:
		_build_coastal_distant_isles(water_level)


## Instance counts for HUDs and tests: { "pines", "birches", "broadleaf",
## "boulders", "tufts" }.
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
	var mmi := _create_layer("Pines", _pine_mesh, _make_foliage_material(), target, true)
	var mm := mmi.multimesh
	var placed := 0
	var attempts := target * 90
	for _i in range(attempts):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_normal_y:
			continue
		if ground.y < water_level + 1.0:
			continue
		var spot := _jitter_position(rng, ground, 1.5)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		# Natural clumping: broad noise decides whether this patch is a dense
		# stand or open meadow, so trees form drifts instead of rim rows.
		if rng.randf() > _clump_density(spot, site_id, 0.0):
			continue
		if site_id == "bohus_bagaholmen" and not _edge_feather_accept(spot, rng):
			continue
		var scale := rng.randf_range(0.55, 1.65)
		var transform := _transform_at(spot, scale, rng, 0.045)
		mm.set_instance_transform(placed, transform)
		var tint := Color(
			rng.randf_range(0.86, 1.08),
			rng.randf_range(0.92, 1.10),
			rng.randf_range(0.84, 1.04)
		)
		mm.set_instance_color(placed, tint)
		placed += 1
	mm.visible_instance_count = placed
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
	var mmi := _create_layer("Birches", _birch_mesh, _make_foliage_material(), target, true)
	var mm := mmi.multimesh
	var placed := 0
	for _i in range(target * 80):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_normal_y:
			continue
		if ground.y < water_level + 1.0:
			continue
		# Birches favour riverbanks and sunny island terraces near the water;
		# only occasional birches climb into the pine-dominated uplands.
		var height_above := ground.y - water_level
		if height_above > 10.0:
			var upland_skip := clampf((height_above - 10.0) / 16.0, 0.0, 0.85)
			if rng.randf() < upland_skip:
				continue
		var spot := _jitter_position(rng, ground, 1.6)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		if rng.randf() > _clump_density(spot, site_id, 1.7):
			continue
		if site_id == "bohus_bagaholmen" and not _edge_feather_accept(spot, rng):
			continue
		var scale := rng.randf_range(0.58, 1.50)
		mm.set_instance_transform(placed, _transform_at(spot, scale, rng, 0.06))
		var tint := Color(
			rng.randf_range(0.92, 1.10),
			rng.randf_range(0.94, 1.08),
			rng.randf_range(0.82, 1.02)
		)
		mm.set_instance_color(placed, tint)
		placed += 1
	mm.visible_instance_count = placed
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
	var mmi := _create_layer("Broadleaf", _broadleaf_mesh, _make_foliage_material(), target, true)
	var mm := mmi.multimesh
	var placed := 0
	for _i in range(target * 90):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_normal_y:
			continue
		if ground.y < water_level + 1.0:
			continue
		# Low riverbanks and terraces carry the deepest broadleaf wood; the
		# higher slopes thin out into the conifers without ever emptying.
		var height_above := ground.y - water_level
		if height_above > 18.0:
			var upland_skip := clampf((height_above - 18.0) / 16.0, 0.0, 0.85)
			if rng.randf() < upland_skip:
				continue
		var spot := _jitter_position(rng, ground, 1.7)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		if rng.randf() > _clump_density(spot, site_id, 2.3):
			continue
		if site_id == "bohus_bagaholmen" and not _edge_feather_accept(spot, rng):
			continue
		var scale := rng.randf_range(0.55, 1.65)
		# Coastal shrubs and windswept broadleaf stay low and gnarled.
		if site_id == "coastal_headland":
			scale *= rng.randf_range(0.55, 0.90)
		mm.set_instance_transform(placed, _transform_at(spot, scale, rng, 0.07))
		var tint := Color(
			rng.randf_range(0.88, 1.10),
			rng.randf_range(0.92, 1.10),
			rng.randf_range(0.82, 1.02)
		)
		mm.set_instance_color(placed, tint)
		placed += 1
	mm.visible_instance_count = placed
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
	var mmi := _create_layer("Boulders", _boulder_mesh, _make_material(), target, true)
	var mm := mmi.multimesh
	var placed := 0
	for _i in range(target * 40):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		var steep_cliff_base := normal.y > 0.42 and normal.y < 0.78
		# Strictly dry ground only: a boulder sunk to the old water_level - 0.3
		# left white rock chips floating on the river surface. 0.75 m of clearance
		# means no rock can ever poke through the water plane.
		if ground.y < water_level + 0.75:
			continue
		var rocky_shore := ground.y < water_level + 3.5
		if not steep_cliff_base and not rocky_shore:
			continue
		# Coastal headland: pale granite chips scattered across the flat green
		# lawn read as litter. Only real coastal rock is kept — a steep cliff
		# face, or the near-shore band where sea-washed rock genuinely lies.
		if site_id == "coastal_headland":
			var coastal_cliff := normal.y < 0.88
			var coastal_shore := ground.y < water_level + 4.5
			if not coastal_cliff and not coastal_shore:
				continue
		var spot := _jitter_position(rng, ground, 1.2)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		# Boulder fields gather in clusters along the crag waterline rather
		# than dusting every slope evenly.
		if rocky_shore and rng.randf() > _clump_density(spot, site_id, 3.1):
			continue
		var scale := rng.randf_range(0.55, 1.45)
		if rocky_shore:
			# Cap shoreline rocks so no single boulder reads as a green-grey
			# slab sticking out of the slope.
			scale *= rng.randf_range(1.0, 1.35)
		# Non-uniform scale gives each faceted rock its own granite silhouette.
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		basis = basis * Basis(Vector3.RIGHT, rng.randf_range(-0.35, 0.35))
		basis = basis * Basis(Vector3.FORWARD, rng.randf_range(-0.35, 0.35))
		basis = basis.scaled(
			Vector3(
				scale * rng.randf_range(0.78, 1.30),
				scale * rng.randf_range(0.60, 1.05),
				scale * rng.randf_range(0.78, 1.30)
			)
		)
		mm.set_instance_transform(placed, Transform3D(basis, spot - Vector3(0.0, scale * 0.45, 0.0)))
		var tint := Color(
			rng.randf_range(0.82, 1.08),
			rng.randf_range(0.82, 1.08),
			rng.randf_range(0.82, 1.08)
		)
		# Coastal headland boulders wear dark sea-washed slate-grey, not the
		# pale pink-white granite tint that read as beach pebbles on turf.
		if site_id == "coastal_headland":
			tint = Color(tint.r * 0.70, tint.g * 0.73, tint.b * 0.76)
		mm.set_instance_color(placed, tint)
		placed += 1
	mm.visible_instance_count = placed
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
	for _i in range(target * 120):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < 0.80:
			continue
		if ground.y < water_level + 1.0:
			continue
		# Grass and heather carpet every lower slope of the island AND the
		# opposite riverbanks; the castle exclusion zones still keep them out
		# of the masonry footprint and star bastions.
		if castle_centre != null:
			var centre: Vector2 = castle_centre
			if Vector2(ground.x, ground.z).distance_to(centre) > _tuft_reach(site_id):
				continue
		var spot := _jitter_position(rng, ground, 1.0)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		# Compact meadow tufts: never taller than ~0.45 m nor wider than
		# ~0.35 m, so no tuft can read as a pale-green vertical card.
		var scale := rng.randf_range(0.55, 0.90)
		# Bury the blade roots 6 cm so no tuft card floats off a slope.
		mm.set_instance_transform(
			placed, _transform_at(spot - Vector3(0.0, 0.06, 0.0), scale, rng, 0.12)
		)
		var heather := rng.randf() < 0.28
		var tint := Color(
			rng.randf_range(0.86, 1.12),
			rng.randf_range(0.88, 1.10),
			rng.randf_range(0.82, 1.06)
		)
		if heather:
			tint = Color(1.05, 0.78, 0.92)
		mm.set_instance_color(placed, tint)
		placed += 1
	mm.visible_instance_count = placed
	_counts["tufts"] = placed


# ---------------------------------------------------------------------------
# Layer + material plumbing
# ---------------------------------------------------------------------------

func _create_layer(
	layer_name: String,
	mesh: ArrayMesh,
	material: Material,
	capacity: int,
	cast_shadow: bool
) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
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


func _make_tuft_material() -> StandardMaterial3D:
	# Crossed grass-blade cards are genuinely open, double-sided geometry, so
	# this is the one layer that must keep culling disabled.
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
	match site_id:
		"coastal_headland":
			return 180
		"lake_island":
			return 240
		"bohus_bagaholmen":
			return 350
		_:
			return 260


func _birch_target(site_id: String) -> int:
	# Silver birches are an accent among the broadleaf canopy, not the mass.
	match site_id:
		"coastal_headland":
			return 50
		"lake_island":
			return 70
		"bohus_bagaholmen":
			return 80
		_:
			return 70


func _broadleaf_target(site_id: String) -> int:
	# The lush rounded deciduous canopy that defines real Bohus: ~550 crowns
	# on Bagaholmen's lower slopes and both riverbanks, plus a rich mixed wood
	# on the lake island and the promontory.
	match site_id:
		"coastal_headland":
			return 120
		"lake_island":
			return 340
		"bohus_bagaholmen":
			return 550
		_:
			return 300


func _boulder_target(site_id: String) -> int:
	match site_id:
		"coastal_headland":
			return 240
		"lake_island":
			return 200
		"bohus_bagaholmen":
			return 260
		_:
			return 220


func _tuft_target(site_id: String) -> int:
	match site_id:
		"coastal_headland":
			return 500
		"lake_island":
			return 620
		"bohus_bagaholmen":
			return 600
		_:
			return 560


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


## Convex hull (monotone chain) of every fortress control point: element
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
	for entry in zones:
		var zone: Dictionary = entry
		var zone_type := str(zone.get("type", ""))
		if zone_type == "circle":
			var centre: Vector2 = zone["c"]
			var radius: float = zone["r"]
			if point.distance_squared_to(centre) < radius * radius:
				return true
		elif zone_type == "polygon":
			var polygon: PackedVector2Array = zone["points"]
			var glacis: float = zone["r"]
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
			var radius: float = zone["r"]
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
) -> void:
	var seed_value := _site_seed(site_id) % 7919
	var ocean_dir := Vector2(1.0, 0.0)
	var coastal := site_id == "coastal_headland"
	var base_inner := _horizon_inner_radius(site_id)

	var points: Array = []
	var normals: Array = []
	var colors: Array = []
	var seaward: Array = []
	for ring in range(HORIZON_RINGS + 1):
		var t := float(ring) / float(HORIZON_RINGS)
		# More rings close to the playable site, fewer out in the fog.
		var row_points: Array = []
		var row_normals: Array = []
		var row_colors: Array = []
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
			# Sample neighbouring heights so the ring is shaded by its true
			# 3D relief, not a flat upward normal that turned every hill into
			# an untextured green sheet.
			var ridge_dx := _horizon_fbm3(x + 3.0, z, seed_value)
			var ridge_dz := _horizon_fbm3(x, z + 3.0, seed_value)
			var height_dx := _horizon_terrain_height(
				x + 3.0, z, ridge_dx, t, site_id, water_level
			)
			var height_dz := _horizon_terrain_height(
				x, z + 3.0, ridge_dz, t, site_id, water_level
			)
			if coastal and not is_sea:
				# Ease the landward hills down beneath the water at the cut so
				# the open ring edge is never a visible cliff.
				var land_fade := smoothstep(0.0, 0.34, -ocean_align)
				height = lerpf(water_level - 9.0, height, land_fade)
				height_dx = lerpf(water_level - 9.0, height_dx, land_fade)
				height_dz = lerpf(water_level - 9.0, height_dz, land_fade)
			var normal := Vector3(
				height - height_dx, 3.0, height - height_dz
			).normalized()
			row_points.append(Vector3(x, height, z))
			row_normals.append(normal)
			row_colors.append(
				_horizon_color(ridge, height, water_level, normal, t, is_sea)
			)
			row_sea.append(is_sea)
		points.append(row_points)
		normals.append(row_normals)
		colors.append(row_colors)
		seaward.append(row_sea)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in range(HORIZON_RINGS):
		var row0_points: Array = points[ring]
		var row1_points: Array = points[ring + 1]
		var row0_normals: Array = normals[ring]
		var row1_normals: Array = normals[ring + 1]
		var row0_colors: Array = colors[ring]
		var row1_colors: Array = colors[ring + 1]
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
	instance.mesh = st.commit()
	instance.material_override = _make_horizon_material()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(instance)
	_layer_nodes.append(instance)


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
				_add_isle_tri(
					st,
					row0_points[seg], row0_points[next], row1_points[seg],
					row0_normals[seg], row0_normals[next], row1_normals[seg],
					row0_colors[seg], row0_colors[next], row1_colors[seg]
				)
				_add_isle_tri(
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
	instance.material_override = _make_horizon_material()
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


func _add_isle_tri(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	na: Vector3, nb: Vector3, nc: Vector3,
	ca: Color, cb: Color, cc: Color
) -> void:
	st.set_normal(na)
	st.set_color(ca)
	st.add_vertex(a)
	st.set_normal(nb)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_normal(nc)
	st.set_color(cc)
	st.add_vertex(c)


## ~1020 distant pines and broadleaf crowns scattered across the horizon ring
## (`r = 96..340 m`), clustered hard into groves along the north/south
## riverbanks. Without them the ring's riverbanks end in a straight rectangle at
## the terrain border; the woodland now continues naturally toward the fog as a
## rich, continuous Nordic river valley instead of two bare bars of trees on an
## empty green sheet. Coastal headland never gets a ring, so it is skipped here
## too.
func _scatter_horizon_trees(
	site_id: String, water_level: float, centre: Vector2
) -> void:
	var seed_value := _site_seed(site_id) % 7919
	var pine_rng := RandomNumberGenerator.new()
	pine_rng.seed = _site_seed(site_id) + 71
	var leaf_rng := RandomNumberGenerator.new()
	leaf_rng.seed = _site_seed(site_id) + 73
	var pine_target := 600
	var leaf_target := 420
	var pine_layer := _create_layer(
		"HorizonPines", _pine_mesh, _make_foliage_material(), pine_target, true
	)
	var leaf_layer := _create_layer(
		"HorizonBroadleaf", _broadleaf_mesh, _make_foliage_material(), leaf_target, true
	)
	_place_horizon_band(
		pine_layer, pine_target, pine_rng, site_id, water_level, centre, seed_value
	)
	_place_horizon_band(
		leaf_layer, leaf_target, leaf_rng, site_id, water_level, centre, seed_value
	)


func _place_horizon_band(
	layer: MultiMeshInstance3D,
	target: int,
	rng: RandomNumberGenerator,
	site_id: String,
	water_level: float,
	centre: Vector2,
	seed_value: int
) -> void:
	var mm := layer.multimesh
	var base_inner := _horizon_inner_radius(site_id)
	var placed := 0
	for _i in range(target * 24):
		if placed >= target:
			break
		# Start just inside the inner ring so the crowns overlap the ±120 m
		# terrain seam and the woodland bridges the tile border naturally; the
		# power bias still thickens the band toward the fogged horizon.
		var radius := 96.0 + pow(rng.randf(), 0.68) * 244.0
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
		var x := centre.x + cos(angle) * radius
		var z := centre.y + sin(angle) * radius
		# Only crowns in the border band (or fully outside the tile) belong to
		# the horizon layer: the interior is already forested by the on-tile
		# scatter, and this keeps the ±120 m seam continuously covered.
		if absf(x) < 106.0 and absf(z) < 106.0:
			continue
		# Ring radii are spaced by pow(t, 1.35); invert it so the sampled ground
		# height matches the actual ring vertex height at this radius.
		var radial_t := clampf(
			(radius - base_inner) / (HORIZON_OUTER_RADIUS - base_inner),
			0.0,
			1.0
		)
		var t := pow(radial_t, 1.0 / 1.35)
		var ridge := _horizon_fbm3(x, z, seed_value)
		var height := _horizon_terrain_height(
			x, z, ridge, t, site_id, water_level
		)
		# Keep every crown clear of the water and the carved river bed.
		if height <= water_level + 2.2:
			continue
		var spot := Vector3(x, height, z)
		# Natural clumping: the outer plain reads as dense stands and open
		# meadows, never an evenly dusted grid of dots.
		if rng.randf() > _clump_density(spot, site_id, 4.7):
			continue
		if site_id == "bohus_bagaholmen":
			# Strong multi-scale grove mask: the outer plain reads as natural
			# interlocking Nordic forest groves separated by open sunlit meadow
			# glades, never an evenly-dusted field of dots. Two FBM octaves give
			# big slow drifts broken by fine feathered edges; everything inside
			# `grove > 0.44` accepts densely, everything below stays an open
			# meadow with only the rare lone tree.
			var grove := _value_noise(x * 0.022, z * 0.022, seed_value + 307)
			var grove_fine := _value_noise(
				x * 0.071 - 13.0, z * 0.067 + 41.0, seed_value + 353
			)
			var grove_mask := grove * 0.72 + grove_fine * 0.28
			if grove_mask > 0.44:
				var grove_accept := clampf(0.55 + (grove_mask - 0.44) * 6.0, 0.0, 1.0)
				if rng.randf() > grove_accept:
					continue
			elif rng.randf() > 0.06:
				continue
		# Bagaholmen's Göta älv / Nordre älv banks carry the densest stands:
		# everything within ~130 m of the channel is thick woodland, thinning
		# only on the far inland hills, so the valley reads as continuous
		# forest either side of the water rather than an evenly dusted field.
		if site_id == "bohus_bagaholmen":
			var bank := absf(z - (-0.12 * x))
			if bank < 16.0:
				continue
			if rng.randf() > 1.0 - smoothstep(90.0, 240.0, bank) * 0.72:
				continue
		# Slightly larger distant crowns keep the forest mass readable through
		# the depth fog instead of shrinking to specks.
		var scale := rng.randf_range(0.85, 1.95)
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


func _ensure_meshes() -> void:
	if _pine_mesh == null:
		_pine_mesh = _build_pine_mesh()
	if _birch_mesh == null:
		_birch_mesh = _build_birch_mesh()
	if _broadleaf_mesh == null:
		_broadleaf_mesh = _build_broadleaf_mesh()
	if _boulder_mesh == null:
		_boulder_mesh = _build_boulder_mesh()
	if _tuft_mesh == null:
		_tuft_mesh = _build_tuft_mesh()


func _build_pine_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Trunk: origin at the ground, tapering into the lowest boughs.
	_add_cylinder(st, 0.0, 2.35, 0.24, 0.15, 7, PINE_TRUNK, PINE_TRUNK_LIGHT)
	# Three stacked evergreen tiers, broad at the bottom and narrow at the top.
	_add_cone(st, 1.15, 1.55, 2.85, 9, PINE_DARK, PINE_MID)
	_add_cone(st, 2.55, 1.22, 2.35, 9, PINE_MID, PINE_LIGHT)
	_add_cone(st, 3.80, 0.86, 1.95, 8, PINE_LIGHT, PINE_MID)
	return st.commit()


func _build_birch_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cylinder(st, 0.0, 4.10, 0.20, 0.10, 7, BIRCH_BARK_SHADE, BIRCH_BARK)
	# Dark horizontal birch bark scars; a few thin bands are enough to read.
	for y in [1.10, 2.05, 2.95, 3.55]:
		var band_y := float(y)
		_add_cylinder(st, band_y, band_y + 0.10, 0.215, 0.205, 7, BIRCH_MARK, BIRCH_MARK)
	# Painterly olive-gold crown: overlapping low-poly clusters, not one ball.
	_add_rock_sphere(st, Vector3(0.0, 4.85, 0.0), 1.15, BIRCH_LEAF_MID, 7, 5, 0.10)
	_add_rock_sphere(st, Vector3(0.72, 4.35, 0.28), 0.86, BIRCH_LEAF_DARK, 6, 4, 0.13)
	_add_rock_sphere(st, Vector3(-0.62, 4.50, -0.35), 0.92, BIRCH_LEAF_GOLD, 6, 4, 0.13)
	_add_rock_sphere(st, Vector3(0.18, 5.55, -0.42), 0.74, BIRCH_LEAF_MID, 6, 4, 0.12)
	_add_rock_sphere(st, Vector3(-0.32, 5.25, 0.55), 0.65, BIRCH_LEAF_GOLD, 6, 4, 0.12)
	return st.commit()


## Lush rounded broadleaf canopy: a stout oak/alder trunk carrying five
## overlapping faceted foliage lobes. Each lobe runs a sunlit-top to shaded-
## bottom vertex gradient so the wood glows in Nordic light instead of reading
## as a flat dark blob.
func _build_broadleaf_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cylinder(st, 0.0, 3.30, 0.28, 0.17, 7, BROADLEAF_BARK, BROADLEAF_BARK_LIGHT)
	# Two short fork branches give the crown a natural spread.
	_add_cylinder(st, 2.35, 3.85, 0.13, 0.07, 5, BROADLEAF_BARK, BROADLEAF_BARK_LIGHT)
	# Five overlapping rounded lobes: a wide sunlit crown, a shaded underside
	# on the lower sides, and a bright cap on top.
	_add_foliage_lobe(
		st, Vector3(0.0, 4.55, 0.0), 1.62,
		BROADLEAF_LEAF_BOTTOM, BROADLEAF_LEAF_MID, 8, 5, 0.13
	)
	_add_foliage_lobe(
		st, Vector3(1.12, 4.15, 0.34), 1.06,
		BROADLEAF_LEAF_DARK, BROADLEAF_LEAF_SUN, 7, 4, 0.15
	)
	_add_foliage_lobe(
		st, Vector3(-1.02, 4.28, -0.40), 1.12,
		BROADLEAF_LEAF_BOTTOM, BROADLEAF_LEAF_MID, 7, 4, 0.15
	)
	_add_foliage_lobe(
		st, Vector3(0.25, 5.45, -0.48), 1.00,
		BROADLEAF_LEAF_MID, BROADLEAF_LEAF_HIGHLIGHT, 7, 4, 0.14
	)
	_add_foliage_lobe(
		st, Vector3(-0.40, 5.25, 0.55), 0.92,
		BROADLEAF_LEAF_MID, BROADLEAF_LEAF_SUN, 7, 4, 0.14
	)
	return st.commit()


func _build_boulder_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# A faceted granite bladder with flat-shaded faces. Instances stretch it
	# non-uniformly so one mesh reads as many different shoreline rocks.
	_add_rock_sphere(st, Vector3.ZERO, 1.0, GRANITE_MID, 7, 5, 0.30)
	return st.commit()


func _build_tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# A dense fan of slender, pointed grass blades rather than three broad quad
	# cards. The cards caught the light like brown boxes from above; these thin
	# tapered triangles read as meadow grass and heather from every angle.
	var blade_count := 11
	for i in range(blade_count):
		var angle := TAU * float(i) / float(blade_count) + 0.21 * float(i % 3)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var lean := 0.08 + 0.030 * float(i % 4)
		var height := 0.26 + 0.045 * float((i * 5) % 6)
		var half_width := 0.024 + 0.008 * float(i % 3)
		var base := dir * 0.05 + Vector3(0.0, -0.04, 0.0)
		var mid := dir * (0.05 + lean * 0.45) + Vector3(0.0, height * 0.55, 0.0)
		var tip := dir * (0.05 + lean) + Vector3(0.0, height, 0.0)
		var left := base + side * half_width
		var right := base - side * half_width
		var mid_left := mid + side * half_width * 0.40
		var mid_right := mid - side * half_width * 0.40
		_add_tri_colored(st, left, right, mid_right, TUFT_BASE, TUFT_BASE, TUFT_MID)
		_add_tri_colored(st, left, mid_right, mid_left, TUFT_BASE, TUFT_MID, TUFT_MID)
		_add_tri_colored(st, mid_left, mid_right, tip, TUFT_MID, TUFT_MID, TUFT_TIP)
	# A few muted mauve heather flower spikes stand just proud of the blades.
	for i in range(3):
		var angle := TAU * float(i) / 3.0 + 0.8
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var stem_base := dir * 0.09 + Vector3(0.0, 0.24 + 0.03 * float(i), 0.0)
		var tip := dir * 0.11 + Vector3(0.0, 0.42 + 0.02 * float(i), 0.0)
		_add_tri_colored(
			st,
			stem_base - side * 0.016,
			stem_base + side * 0.016,
			tip,
			TUFT_MID,
			TUFT_MID,
			HEATHER_TIP
		)
	return st.commit()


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
