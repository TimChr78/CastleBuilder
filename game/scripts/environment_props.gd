extends Node3D
## Track 1B — procedural MultiMesh environment props.
##
## The castle document owns the world; this node only decorates the terrain
## mesh that keep-core already handed us. It deterministically scatters four
## high-impact low-poly layers around the site with one seeded RNG per
## `site_id`, so every reload of a saved castle shows exactly the same pines,
## birches, boulders and heather tufts.
##
## Everything is generated in code: no textures, no imported meshes, no
## external assets. The public API is deliberately tiny:
##
##   rebuild(terrain_mesh, elements, site_id, water_level)
##   get_instance_counts()
##
## Castle exclusion zones are padded 4.5 m around walls, towers, gatehouses,
## keeps, ranges and ditches so no tree ever grows through masonry.

const EXCLUSION_PADDING := 4.5

# Far-ground horizon ring: outside the 240 m playable site, out to deep fog.
# The inner edge sits just inside the terrain's 120 m radius so no dark water
# band shows between the playable heightfield and the distant pine ridge.
const HORIZON_INNER_RADIUS := 118.0
const HORIZON_OUTER_RADIUS := 680.0
const HORIZON_SEGMENTS := 96
const HORIZON_RINGS := 16

const PINE_TRUNK := Color(0.28, 0.18, 0.10)
const PINE_TRUNK_LIGHT := Color(0.38, 0.25, 0.14)
# Lush sunlit Nordic forest: bright enough to read as living foliage even in
# shadow, never as black blobs against the granite.
const PINE_DARK := Color(0.14, 0.28, 0.15)
const PINE_MID := Color(0.20, 0.37, 0.19)
const PINE_LIGHT := Color(0.28, 0.46, 0.23)

const BIRCH_BARK := Color(0.82, 0.80, 0.72)
const BIRCH_BARK_SHADE := Color(0.66, 0.64, 0.58)
const BIRCH_MARK := Color(0.28, 0.26, 0.24)
const BIRCH_LEAF_DARK := Color(0.38, 0.52, 0.22)
const BIRCH_LEAF_MID := Color(0.43, 0.55, 0.24)
const BIRCH_LEAF_GOLD := Color(0.48, 0.58, 0.26)

const GRANITE_DARK := Color(0.36, 0.37, 0.38)
const GRANITE_MID := Color(0.47, 0.47, 0.46)
const GRANITE_LIGHT := Color(0.57, 0.56, 0.54)
const GRANITE_MOSS := Color(0.33, 0.38, 0.29)

const TUFT_BASE := Color(0.16, 0.23, 0.10)
const TUFT_MID := Color(0.29, 0.35, 0.14)
const TUFT_TIP := Color(0.45, 0.43, 0.20)
const HEATHER_TIP := Color(0.46, 0.31, 0.34)

var _counts: Dictionary = {"pines": 0, "birches": 0, "boulders": 0, "tufts": 0}
var _layer_nodes: Array[Node3D] = []
var _pine_mesh: ArrayMesh
var _birch_mesh: ArrayMesh
var _boulder_mesh: ArrayMesh
var _tuft_mesh: ArrayMesh


## Rebuild every procedural layer for a new scene. Safe to call repeatedly.
func rebuild(
	terrain_mesh: ArrayMesh, elements: Array, site_id: String, water_level: float
) -> void:
	_clear()
	_counts = {"pines": 0, "birches": 0, "boulders": 0, "tufts": 0}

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

	var zones: Array = _build_exclusion_zones(elements)
	var castle_centre: Variant = _castle_centre(elements)
	_ensure_meshes()

	var pine_rng := RandomNumberGenerator.new()
	pine_rng.seed = _site_seed(site_id) + 11
	var birch_rng := RandomNumberGenerator.new()
	birch_rng.seed = _site_seed(site_id) + 23
	var rock_rng := RandomNumberGenerator.new()
	rock_rng.seed = _site_seed(site_id) + 37
	var tuft_rng := RandomNumberGenerator.new()
	tuft_rng.seed = _site_seed(site_id) + 41

	_scatter_pines(verts, normals, zones, site_id, water_level, pine_rng)
	_scatter_birches(verts, normals, zones, site_id, water_level, birch_rng)
	_scatter_boulders(verts, normals, zones, site_id, water_level, rock_rng)
	_scatter_tufts(verts, normals, zones, castle_centre, site_id, water_level, tuft_rng)

	var terrain_centre := Vector2.ZERO
	for vertex in verts:
		terrain_centre += Vector2(vertex.x, vertex.z)
	if not verts.is_empty():
		terrain_centre /= float(verts.size())
	_build_horizon_ring(site_id, water_level, terrain_centre)


## Instance counts for HUDs and tests: { "pines", "birches", "boulders", "tufts" }.
func get_instance_counts() -> Dictionary:
	return _counts.duplicate()


# ---------------------------------------------------------------------------
# Scattering
# ---------------------------------------------------------------------------

func _scatter_pines(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	zones: Array,
	site_id: String,
	water_level: float,
	rng: RandomNumberGenerator
) -> void:
	var target := _pine_target(site_id)
	var min_normal_y := 0.50 if site_id == "bohus_bagaholmen" else 0.62
	var mmi := _create_layer("Pines", _pine_mesh, _make_material(), target, true)
	var mm := mmi.multimesh
	var placed := 0
	var attempts := target * 36
	for _i in range(attempts):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_normal_y:
			continue
		if ground.y < water_level + 0.8:
			continue
		var spot := _jitter_position(rng, ground, 1.5)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		# Natural clumping: broad noise decides whether this patch is a dense
		# stand or open meadow, so trees form drifts instead of rim rows.
		if rng.randf() > _clump_density(spot, site_id, 0.0):
			continue
		var scale := rng.randf_range(0.72, 1.38)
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
	var min_normal_y := 0.56 if site_id == "bohus_bagaholmen" else 0.62
	var mmi := _create_layer("Birches", _birch_mesh, _make_material(), target, true)
	var mm := mmi.multimesh
	var placed := 0
	for _i in range(target * 40):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < min_normal_y:
			continue
		if ground.y < water_level + 0.8:
			continue
		# Birches favour riverbanks and sunny island terraces near the water;
		# only occasional birches climb into the pine-dominated uplands.
		var height_above := ground.y - water_level
		if height_above > 6.0:
			var upland_skip := clampf((height_above - 6.0) / 12.0, 0.0, 0.90)
			if rng.randf() < upland_skip:
				continue
		var spot := _jitter_position(rng, ground, 1.6)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		if rng.randf() > _clump_density(spot, site_id, 1.7):
			continue
		var scale := rng.randf_range(0.78, 1.28)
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
		var rocky_shore := ground.y > water_level - 0.3 and ground.y < water_level + 3.5
		if not steep_cliff_base and not rocky_shore:
			continue
		var spot := _jitter_position(rng, ground, 1.2)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		# Boulder fields gather in clusters along the crag waterline rather
		# than dusting every slope evenly.
		if rocky_shore and rng.randf() > _clump_density(spot, site_id, 3.1):
			continue
		var scale := rng.randf_range(0.60, 1.75)
		if rocky_shore:
			scale *= rng.randf_range(1.0, 1.8)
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
		mm.set_instance_transform(placed, Transform3D(basis, spot - Vector3(0.0, scale * 0.25, 0.0)))
		var tint := Color(
			rng.randf_range(0.82, 1.08),
			rng.randf_range(0.82, 1.08),
			rng.randf_range(0.82, 1.08)
		)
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
	for _i in range(target * 30):
		if placed >= target:
			break
		var index := rng.randi_range(0, verts.size() - 1)
		var ground := verts[index]
		var normal := normals[index]
		if normal.y < 0.86:
			continue
		if ground.y < water_level + 0.4:
			continue
		# Grass and heather tufts gather on the flat terraces around the
		# castle rather than dusting the whole 240 m heightfield.
		if castle_centre != null:
			var centre: Vector2 = castle_centre
			if Vector2(ground.x, ground.z).distance_to(centre) > 55.0:
				continue
		var spot := _jitter_position(rng, ground, 1.0)
		if _is_excluded(Vector2(spot.x, spot.z), zones):
			continue
		var scale := rng.randf_range(0.65, 1.45)
		mm.set_instance_transform(placed, _transform_at(spot, scale, rng, 0.12))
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
	material.roughness = 0.94
	material.metallic = 0.0
	# Procedural low-poly primitives are authored as open shells (grass blades,
	# cone skirts); disabling culling keeps every silhouette readable from any
	# camera orbit and avoids winding-order surprises on generated triangles.
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _make_tuft_material() -> StandardMaterial3D:
	var material := _make_material()
	material.roughness = 0.98
	return material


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
	return clampf(0.20 + 0.80 * value, 0.0, 1.0)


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
	match site_id:
		"coastal_headland":
			return 190
		"lake_island":
			return 320
		"bohus_bagaholmen":
			return 520
		_:
			return 340


func _birch_target(site_id: String) -> int:
	match site_id:
		"coastal_headland":
			return 90
		"lake_island":
			return 150
		"bohus_bagaholmen":
			return 130
		_:
			return 110


func _boulder_target(site_id: String) -> int:
	match site_id:
		"coastal_headland":
			return 250
		"lake_island":
			return 200
		"bohus_bagaholmen":
			return 240
		_:
			return 220


func _tuft_target(site_id: String) -> int:
	# The castle-centre filter keeps this layer concentrated on the terraces
	# near the walls; the damp lake island gets the richest meadow.
	match site_id:
		"coastal_headland":
			return 440
		"lake_island":
			return 580
		"bohus_bagaholmen":
			return 540
		_:
			return 500


# ---------------------------------------------------------------------------
# Castle exclusion zones
# ---------------------------------------------------------------------------

func _build_exclusion_zones(elements: Array) -> Array:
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
	return zones


func _is_excluded(point: Vector2, zones: Array) -> bool:
	for entry in zones:
		var zone: Dictionary = entry
		if str(zone.get("type", "")) == "circle":
			var centre: Vector2 = zone["c"]
			var radius: float = zone["r"]
			if point.distance_squared_to(centre) < radius * radius:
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

## Procedural low-poly annulus of rolling forested hills from 135 m to 680 m,
## so the finite 240 m terrain edge dissolves into distant Nordic landscape and
## depth fog instead of ending in empty sky.
func _build_horizon_ring(
	site_id: String, water_level: float, centre: Vector2 = Vector2.ZERO
) -> void:
	var seed_phase := float(_site_seed(site_id) % 613) * 0.017
	var ocean_dir := Vector2(1.0, 0.0)
	var coastal := site_id == "coastal_headland"

	var points: Array = []
	var colors: Array = []
	for ring in range(HORIZON_RINGS + 1):
		var t := float(ring) / float(HORIZON_RINGS)
		# More rings close to the playable site, fewer out in the fog.
		var radius := lerpf(HORIZON_INNER_RADIUS, HORIZON_OUTER_RADIUS, pow(t, 1.35))
		var row_points: Array = []
		var row_colors: Array = []
		for seg in range(HORIZON_SEGMENTS):
			var angle := TAU * float(seg) / float(HORIZON_SEGMENTS)
			var dir := Vector2(cos(angle), sin(angle))
			var x := centre.x + dir.x * radius
			var z := centre.y + dir.y * radius
			var ridge := _horizon_ridge(x, z, seed_phase)
			var height := water_level + 12.0 + 30.0 * ridge
			var sea := false
			if coastal:
				var ocean_align := dir.dot(ocean_dir)
				if ocean_align > 0.0:
					# Open sea on the ocean side: sink to a low, hazy distant
					# headland so the coastline reads as sea, not a wall.
					var open := smoothstep(0.0, 0.8, ocean_align)
					height = lerpf(height, water_level + 1.5 + 5.0 * ridge, open)
					sea = ocean_align > 0.45
			else:
				# Keep the whole vantage horizon continuously above the water so
				# the far distance reads as a serene, layered pine ridge instead
				# of a dark-blue sea dip cutting across the skyline.
				height = maxf(height, water_level + 8.0)
			row_points.append(Vector3(x, height, z))
			row_colors.append(_horizon_color(ridge, t, sea))
		points.append(row_points)
		colors.append(row_colors)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in range(HORIZON_RINGS):
		var row0_points: Array = points[ring]
		var row1_points: Array = points[ring + 1]
		var row0_colors: Array = colors[ring]
		var row1_colors: Array = colors[ring + 1]
		for seg in range(HORIZON_SEGMENTS):
			var next := (seg + 1) % HORIZON_SEGMENTS
			var a: Vector3 = row0_points[seg]
			var b: Vector3 = row0_points[next]
			var c: Vector3 = row1_points[seg]
			var d: Vector3 = row1_points[next]
			var ca: Color = row0_colors[seg]
			var cb: Color = row0_colors[next]
			var cc: Color = row1_colors[seg]
			var cd: Color = row1_colors[next]
			_add_tri_colored(st, a, b, c, ca, cb, cc)
			_add_tri_colored(st, b, d, c, cb, cd, cc)

	var instance := MeshInstance3D.new()
	instance.name = "HorizonRing"
	instance.mesh = st.commit()
	instance.material_override = _make_material()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(instance)
	_layer_nodes.append(instance)


func _horizon_ridge(x: float, z: float, phase: float) -> float:
	var value := sin(x * 0.011 + phase)
	value += sin(z * 0.013 - phase * 1.3)
	value += 0.60 * sin((x + z) * 0.021 + phase * 0.7)
	value += 0.35 * sin(x * 0.047 - z * 0.039 + phase * 1.9)
	return clampf(0.5 + 0.16 * value, 0.0, 1.0)


func _horizon_color(ridge: float, distance_t: float, sea: bool) -> Color:
	var pine := Color(0.16, 0.25, 0.19)
	var slate := Color(0.19, 0.24, 0.24)
	var rock := Color(0.26, 0.28, 0.27)
	var color := pine.lerp(slate, clampf(ridge * 0.55 + distance_t * 0.15, 0.0, 1.0))
	color = color.lerp(rock, smoothstep(0.72, 1.0, ridge) * 0.35)
	if sea:
		color = color.lerp(Color(0.20, 0.27, 0.30), 0.45)
	# Distant hills desaturate toward a blue-green slate fog band rather than a
	# flat steel blue, keeping the layered Nordic pine ridge readable.
	return color.lerp(Color(0.26, 0.35, 0.35), distance_t * 0.42)


func _ensure_meshes() -> void:
	if _pine_mesh == null:
		_pine_mesh = _build_pine_mesh()
	if _birch_mesh == null:
		_birch_mesh = _build_birch_mesh()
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
	# Three crossed blade planes make a cheap, readable tuft from every angle.
	for i in range(3):
		var angle := TAU * float(i) / 3.0
		var right := Vector3(cos(angle), 0.0, sin(angle)) * 0.42
		var up := Vector3.UP * 0.82
		var base := Vector3(0.0, -0.04, 0.0)
		var top_left := base + up - right
		var top_right := base + up + right
		_add_tri_colored(st, base - right, base + right, top_right, TUFT_BASE, TUFT_BASE, TUFT_TIP)
		_add_tri_colored(st, base - right, top_right, top_left, TUFT_BASE, TUFT_TIP, TUFT_TIP)
		# A short heather flower spike on every third tuft instance colour.
		_add_tri_colored(
			st,
			base + up * 0.72 - right * 0.16,
			base + up * 0.72 + right * 0.16,
			base + up * 1.08,
			HEATHER_TIP,
			HEATHER_TIP,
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
		var b0 := Vector3(cos(a0) * base_radius, base_y, sin(a0) * base_radius)
		var b1 := Vector3(cos(a1) * base_radius, base_y, sin(a1) * base_radius)
		var t0 := Vector3(cos(a0) * top_radius, top_y, sin(a0) * top_radius)
		var t1 := Vector3(cos(a1) * top_radius, top_y, sin(a1) * top_radius)
		_add_tri_colored(st, b0, t0, b1, bottom_color, top_color, bottom_color)
		_add_tri_colored(st, b1, t0, t1, bottom_color, top_color, top_color)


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
		var r0 := Vector3(cos(a0) * radius, base_y, sin(a0) * radius)
		var r1 := Vector3(cos(a1) * radius, base_y, sin(a1) * radius)
		_add_tri_colored(st, r0, apex, r1, bottom_color, tip_color, bottom_color)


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
			_add_tri_colored(st, a, c, b, shade0, shade1, shade0)
			_add_tri_colored(st, b, c, d, shade0, shade1, shade1)
