extends Node3D
## Track 1B — castle life: conical tower caps, banners and chimney smoke.
##
## The castle document stays authoritative: this node reads the same plain
## element dictionaries that keep-gd publishes to the construction scaffold and
## adds presentation-only detail on top. Nothing here is saved or simulated.
##
## Public API:
##   rebuild(elements, style_id)
##   set_reduced_motion(enabled)
##   set_visible_for_cutaway(cutaway_mode)
##
## Nordic granite sites (Bohus Fortress) give every round tower an intact
## conical patinated-copper or dark-slate cap with a finial, a fluttering
## heraldic pennant on the tallest tower(s) and keep, and gentle chimney smoke
## above heated ranges. All motion freezes under reduced-motion and every
## roof/banner/chimney hides cleanly while the dollhouse cutaway is active.

const COPPER := Color(0.26, 0.40, 0.35)
const COPPER_DARK := Color(0.19, 0.31, 0.28)
const SLATE := Color(0.16, 0.19, 0.23)
const CHARCOAL_SLATE := Color(0.18, 0.20, 0.23)
const TERRACOTTA := Color(0.46, 0.20, 0.14)
const TIMBER := Color(0.34, 0.23, 0.13)
const GOLD := Color(0.84, 0.66, 0.24)
const CRIMSON := Color(0.56, 0.13, 0.15)
const NORDIC_BLUE := Color(0.16, 0.29, 0.52)
const STONE := Color(0.55, 0.54, 0.50)
const SMOKE := Color(0.76, 0.77, 0.74)

const CLOTH_COLUMNS := 9
const CLOTH_ROWS := 3

var _roof_nodes: Array[Node3D] = []
var _banner_nodes: Array[Node3D] = []
var _chimney_nodes: Array[Node3D] = []
var _puff_nodes: Array[Node3D] = []
var _banner_states: Array[Dictionary] = []
var _puff_states: Array[Dictionary] = []

var _reduced_motion := false
var _cutaway_mode := 0
var _time := 0.0

var _copper_material: StandardMaterial3D
var _slate_material: StandardMaterial3D
var _charcoal_slate_material: StandardMaterial3D
var _terracotta_material: StandardMaterial3D
var _timber_material: StandardMaterial3D
var _gold_material: StandardMaterial3D
var _stone_material: StandardMaterial3D
var _cloth_material: StandardMaterial3D


func _ready() -> void:
	_ensure_materials()


func _process(delta: float) -> void:
	_time += delta
	if _reduced_motion:
		return
	for state in _banner_states:
		_deform_cloth(state)
	for state in _puff_states:
		_animate_puff(state)


## Rebuild all castle life from the current element list. Safe to call on
## every scene edit; all previous nodes are freed first.
func rebuild(elements: Array, style_id: String, terrain_mesh: ArrayMesh = null) -> void:
	_clear()
	_ensure_materials()

	var towers := _collect_towers(elements)
	var keeps := _collect_keeps(elements)

	if style_id == "nordic_granite":
		# *Fars Hatt*: the tallest round tower gets the dramatic dark-slate
		# spire and weathered copper lantern that define the Bohus silhouette.
		var tallest_index := _tallest_tower_index(towers)
		for i in range(towers.size()):
			_add_tower_cap(towers[i], i, i == tallest_index)
		# Intact Bohus keeps read as roofed royal citadel towers rather than
		# flat-topped masonry boxes.
		for i in range(keeps.size()):
			_add_keep_roof(keeps[i], i, terrain_mesh)

	# Pennants fly from the tallest tower(s) and from the keep. Sorting is
	# deterministic (top height then world position) so a reload keeps the same
	# arrangement.
	var banner_candidates: Array = towers.duplicate()
	if not keeps.is_empty():
		banner_candidates.append(keeps[0])
	banner_candidates.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var a_top := float(a.get("top", 0.0))
			var b_top := float(b.get("top", 0.0))
			if not is_equal_approx(a_top, b_top):
				return a_top > b_top
			var a_centre: Vector2 = a.get("centre", Vector2.ZERO)
			var b_centre: Vector2 = b.get("centre", Vector2.ZERO)
			return a_centre.x * 31.0 + a_centre.y * 17.0 < b_centre.x * 31.0 + b_centre.y * 17.0
	)
	var banner_count := mini(2, banner_candidates.size())
	for i in range(banner_count):
		_add_banner(banner_candidates[i], i)

	for element in elements:
		if not (element is Dictionary):
			continue
		if _is_heated_room(element):
			_add_chimney(element)

	_apply_visibility()


func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	if enabled:
		# Snap every banner back to its base shape so freezing motion never
		# leaves a wave locked midway.
		for state in _banner_states:
			_reset_cloth(state)
	_apply_visibility()


func set_visible_for_cutaway(cutaway_mode: int) -> void:
	_cutaway_mode = clampi(cutaway_mode, 0, 3)
	_apply_visibility()


# ---------------------------------------------------------------------------
# Tower caps
# ---------------------------------------------------------------------------

func _add_tower_cap(tower: Dictionary, index: int, is_tallest: bool) -> void:
	var centre: Vector2 = tower["centre"]
	var radius := maxf(float(tower["radius"]), 1.2)
	var base_y := float(tower["base_y"])
	var height := maxf(float(tower["height"]), 2.0)
	var top_y := base_y + height
	# Sleek, steep caps: standard drums get a tall cone, while the tallest
	# tower (*Fars Hatt*) rises into a dramatic dark-slate spire.
	var cap_height := maxf(radius * 1.85, 1.35)
	if is_tallest:
		cap_height = maxf(radius * 2.45, 1.8)

	var root := Node3D.new()
	root.name = "TowerCap_%d" % index
	root.position = Vector3(centre.x, top_y, centre.y)
	add_child(root)
	_roof_nodes.append(root)

	# Patinated sage-verdigris copper for most drums, charcoal slate for the
	# tallest spire and occasional dark-slate accents.
	var material := _copper_material
	if is_tallest:
		material = _charcoal_slate_material
	elif index % 4 == 3:
		material = _slate_material

	# Custom ribbed cone: flat radial facets darken toward each seam, giving the
	# copper cap subtle vertical standing-seam ribs instead of a smooth shell.
	var cone := _build_ribbed_cap(radius + 0.25, 0.08, cap_height, 16)
	var cone_instance := _add_mesh_instance(
		root, cone, material, Vector3(0.0, cap_height * 0.5, 0.0), "Cone", true
	)
	cone_instance.rotation.y = float(index) * 0.37

	# Finial spike and orb at the apex. The tallest tower is crowned with a
	# weathered copper lantern/finial; other caps keep the gold accent.
	var finial_material := _gold_material
	var spike_height := 0.95
	var orb_radius := 0.13
	if is_tallest:
		finial_material = _copper_material
		spike_height = 1.25
		orb_radius = 0.17
	var spike := CylinderMesh.new()
	spike.top_radius = 0.02
	spike.bottom_radius = 0.055
	spike.height = spike_height
	spike.radial_segments = 6
	spike.rings = 1
	_add_mesh_instance(
		root,
		spike,
		finial_material,
		Vector3(0.0, cap_height + spike_height * 0.44, 0.0),
		"Finial",
		false
	)
	var orb := SphereMesh.new()
	orb.radius = orb_radius
	orb.height = orb_radius * 2.0
	orb.radial_segments = 8
	orb.rings = 4
	_add_mesh_instance(
		root,
		orb,
		finial_material,
		Vector3(0.0, cap_height + spike_height * 0.99, 0.0),
		"FinialOrb",
		false
	)
	if is_tallest:
		# Small weathered copper lantern drum beneath the finial orb.
		var lantern := CylinderMesh.new()
		lantern.top_radius = 0.16
		lantern.bottom_radius = 0.20
		lantern.height = 0.34
		lantern.radial_segments = 8
		lantern.rings = 1
		_add_mesh_instance(
			root,
			lantern,
			_copper_material,
			Vector3(0.0, cap_height + 0.46, 0.0),
			"Lantern",
			false
		)


## Deterministic index of the highest round tower, with a position tie-break so
## a reload always crowns the same tower.
func _tallest_tower_index(towers: Array) -> int:
	var best := -1
	var best_top := -INF
	for i in range(towers.size()):
		var top := float((towers[i] as Dictionary).get("top", 0.0))
		if top > best_top + 1e-4:
			best_top = top
			best = i
		elif is_equal_approx(top, best_top) and best >= 0:
			var a: Vector2 = (towers[i] as Dictionary).get("centre", Vector2.ZERO)
			var b: Vector2 = (towers[best] as Dictionary).get("centre", Vector2.ZERO)
			if a.x * 31.0 + a.y * 17.0 < b.x * 31.0 + b.y * 17.0:
				best = i
	return best


# ---------------------------------------------------------------------------
# Keep roofs
# ---------------------------------------------------------------------------

## Steep pitched hipped roof atop an intact keep so the inner royal citadel
## reads as a roofed tower rather than a flat-topped masonry box. The roof is
## inset by the wall thickness so it rises cleanly inside the parapet.
func _add_keep_roof(keep: Dictionary, index: int, terrain_mesh: ArrayMesh = null) -> void:
	var centre: Vector2 = keep["centre"]
	var base_y := float(keep.get("base_y", 0.0))
	var height := float(keep.get("height", 10.0))
	var width := maxf(float(keep.get("width", 12.0)), 3.0)
	var depth := maxf(float(keep.get("depth", 10.0)), 3.0)
	var thickness := clampf(float(keep.get("thickness", 2.4)), 0.4, 4.0)
	var yaw := float(keep.get("yaw", 0.0))
	# keep-core tops the masonry at the highest ground under the footprint, while
	# the element export only carries the mid-edge terrain height. Sample the
	# terrain so the roof sits on the true parapet top instead of inside it.
	var ground_max := _keep_ground_max(keep, terrain_mesh)
	var top_y := maxf(base_y + height, ground_max + height)

	var root := Node3D.new()
	root.name = "KeepRoof_%d" % index
	root.position = Vector3(centre.x, top_y - 0.02, centre.y)
	root.rotation.y = yaw
	add_child(root)
	_roof_nodes.append(root)

	# Inset the eaves to the inner face of the parapet so the roof rises inside
	# the battlements rather than resting on top of them.
	var inner_w := maxf(width - (thickness + 0.2) * 2.0, 2.0)
	var inner_d := maxf(depth - (thickness + 0.2) * 2.0, 2.0)
	var span := minf(inner_w, inner_d)
	var roof_height := maxf(span * 0.85, 1.2)
	var mesh := _build_hipped_roof(inner_w, inner_d, roof_height)
	# The central keep always wears crisp dark slate, matching Fars Hatt's
	# spire and setting off the terracotta hall gables around it.
	_add_mesh_instance(root, mesh, _slate_material, Vector3.ZERO, "HippedRoof", true)


## Highest terrain vertex under a keep footprint, in world Y. Falls back to the
## exported base height when no mesh is supplied (headless contract tests).
func _keep_ground_max(keep: Dictionary, terrain_mesh: ArrayMesh) -> float:
	var fallback := float(keep.get("base_y", 0.0))
	if terrain_mesh == null or terrain_mesh.get_surface_count() == 0:
		return fallback
	var arrays: Array = terrain_mesh.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_VERTEX:
		return fallback
	var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	if not (verts is PackedVector3Array):
		return fallback
	var centre: Vector2 = keep["centre"]
	var half_w := float(keep.get("width", 12.0)) * 0.5 + 0.5
	var half_d := float(keep.get("depth", 10.0)) * 0.5 + 0.5
	var yaw := float(keep.get("yaw", 0.0))
	var cos_yaw := cos(yaw)
	var sin_yaw := sin(yaw)
	var best := -INF
	for vertex in (verts as PackedVector3Array):
		var dx := vertex.x - centre.x
		var dz := vertex.z - centre.y
		var u := cos_yaw * dx - sin_yaw * dz
		var v := sin_yaw * dx + cos_yaw * dz
		if absf(u) <= half_w and absf(v) <= half_d:
			best = maxf(best, vertex.y)
	return fallback if best == -INF else best


## Flat-faceted cone with a subtle darker seam every other radial face, used for
## the weathered copper tower caps. Vertex colours carry the rib shading.
func _build_ribbed_cap(
	bottom_radius: float, top_radius: float, height: float, segments: int
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_height := height * 0.5
	segments = maxi(segments, 6)
	for segment in range(segments):
		var a0 := TAU * float(segment) / float(segments)
		var a1 := TAU * float(segment + 1) / float(segments)
		var b0 := Vector3(cos(a0) * bottom_radius, -half_height, sin(a0) * bottom_radius)
		var b1 := Vector3(cos(a1) * bottom_radius, -half_height, sin(a1) * bottom_radius)
		var t0 := Vector3(cos(a0) * top_radius, half_height, sin(a0) * top_radius)
		var t1 := Vector3(cos(a1) * top_radius, half_height, sin(a1) * top_radius)
		# Alternate face shade plus a dark seam vertex pair keeps the ribs
		# crisp at close range but disappears into the silhouette at distance.
		var face_shade := 1.0 if segment % 2 == 0 else 0.86
		_add_colored_rib_quad(st, b0, b1, t1, t0, face_shade)
	return st.commit()


func _add_colored_rib_quad(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, shade: float
) -> void:
	# Winding a→d→c→b faces outward on the cone surface.
	var normal := (d - a).cross(c - a)
	if normal.length_squared() < 1e-12:
		return
	normal = normal.normalized()
	var color := Color(shade, shade, shade, 1.0)
	for vertex in [a, d, c, a, c, b]:
		st.set_color(color)
		st.set_normal(normal)
		st.add_vertex(vertex)


func _build_hipped_roof(width: float, depth: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := width * 0.5
	var half_d := depth * 0.5
	var b0 := Vector3(-half_w, 0.0, -half_d)
	var b1 := Vector3(half_w, 0.0, -half_d)
	var b2 := Vector3(half_w, 0.0, half_d)
	var b3 := Vector3(-half_w, 0.0, half_d)
	var ridge := 0.0
	var r0 := Vector3.ZERO
	var r1 := Vector3.ZERO
	if width >= depth:
		ridge = (width - depth) * 0.5
		r0 = Vector3(-ridge, height, 0.0)
		r1 = Vector3(ridge, height, 0.0)
	else:
		ridge = (depth - width) * 0.5
		r0 = Vector3(0.0, height, -ridge)
		r1 = Vector3(0.0, height, ridge)
	# Winding is outward-facing for both ridge orientations.
	_add_roof_quad(st, b1, b0, r0, r1)  # back slope
	_add_roof_quad(st, b3, b2, r1, r0)  # front slope
	_add_roof_tri(st, b0, b3, r0)       # left hip
	_add_roof_tri(st, b1, r1, b2)       # right hip
	return st.commit()


func _add_roof_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 1e-12:
		return
	normal = normal.normalized()
	st.set_normal(normal)
	st.add_vertex(a)
	st.set_normal(normal)
	st.add_vertex(b)
	st.set_normal(normal)
	st.add_vertex(c)


func _add_roof_quad(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3
) -> void:
	_add_roof_tri(st, a, b, c)
	_add_roof_tri(st, a, c, d)


# ---------------------------------------------------------------------------
# Banners / pennants
# ---------------------------------------------------------------------------

func _add_banner(candidate: Dictionary, index: int) -> void:
	var centre: Vector2 = candidate["centre"]
	var base_y := float(candidate["top"])
	var mast_height := 3.0

	var root := Node3D.new()
	root.name = "Banner_%d" % index
	root.position = Vector3(centre.x, base_y + 0.35, centre.y)
	# Deterministic yaw per site position so the pennant faces a plausible
	# breeze direction without depending on call order.
	root.rotation.y = fmod(absf(centre.x * 1.37 + centre.y * 0.73), TAU)
	add_child(root)
	_banner_nodes.append(root)

	var mast := CylinderMesh.new()
	mast.top_radius = 0.045
	mast.bottom_radius = 0.075
	mast.height = mast_height
	mast.radial_segments = 6
	mast.rings = 1
	_add_mesh_instance(
		root, mast, _timber_material, Vector3(0.0, mast_height * 0.5, 0.0), "Mast", true
	)
	var cap := SphereMesh.new()
	cap.radius = 0.10
	cap.height = 0.20
	cap.radial_segments = 8
	cap.rings = 4
	_add_mesh_instance(
		root, cap, _gold_material, Vector3(0.0, mast_height + 0.06, 0.0), "MastCap", false
	)

	var primary := GOLD
	var secondary := CRIMSON
	var accent := NORDIC_BLUE
	match index % 3:
		1:
			primary = CRIMSON
			secondary = GOLD
		2:
			primary = NORDIC_BLUE
			secondary = GOLD
			accent = CRIMSON

	var cloth := _build_cloth(2.35, 1.35, primary, secondary, accent)
	var cloth_instance := MeshInstance3D.new()
	cloth_instance.name = "Cloth"
	cloth_instance.mesh = cloth["mesh"]
	cloth_instance.material_override = _cloth_material
	cloth_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloth_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	cloth_instance.position = Vector3(0.04, mast_height - 0.18, 0.0)
	root.add_child(cloth_instance)

	cloth["instance"] = cloth_instance
	cloth["phase"] = float(index) * 1.7 + root.rotation.y
	_banner_states.append(cloth)
	_deform_cloth(cloth)


func _build_cloth(
	length: float, height: float, primary: Color, secondary: Color, accent: Color
) -> Dictionary:
	var base := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	for row in range(CLOTH_ROWS + 1):
		for column in range(CLOTH_COLUMNS + 1):
			var u := float(column) / float(CLOTH_COLUMNS)
			var v := float(row) / float(CLOTH_ROWS)
			base.append(Vector3(u * length, -v * height, 0.0))
			var color := primary
			if row == CLOTH_ROWS - 1:
				color = secondary
			elif row == CLOTH_ROWS:
				color = accent
			# Heraldic vertical band near the fly end.
			if column >= CLOTH_COLUMNS - 2 and row < CLOTH_ROWS:
				color = accent if row > 0 else secondary
			colors.append(color)

	for row in range(CLOTH_ROWS):
		for column in range(CLOTH_COLUMNS):
			var a := row * (CLOTH_COLUMNS + 1) + column
			var b := a + 1
			var c := a + CLOTH_COLUMNS + 1
			var d := c + 1
			indices.append(a)
			indices.append(c)
			indices.append(b)
			indices.append(b)
			indices.append(c)
			indices.append(d)

	var mesh := ArrayMesh.new()
	var state := {
		"mesh": mesh,
		"base": base,
		"colors": colors,
		"indices": indices,
		"length": length,
		"height": height,
	}
	_write_cloth_surface(state, 0.0)
	return state


func _deform_cloth(state: Dictionary) -> void:
	var phase := float(state.get("phase", 0.0))
	var length := maxf(float(state.get("length", 1.0)), 0.001)
	_write_cloth_surface(state, _time + phase)


func _reset_cloth(state: Dictionary) -> void:
	_write_cloth_surface(state, 0.0)


func _write_cloth_surface(state: Dictionary, wave_time: float) -> void:
	var base: PackedVector3Array = state["base"]
	var length := maxf(float(state.get("length", 1.0)), 0.001)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	vertices.resize(base.size())
	normals.resize(base.size())
	for i in range(base.size()):
		var point := base[i]
		var u := clampf(point.x / length, 0.0, 1.0)
		# A travelling ripple pinned at the mast, growing toward the free fly
		# end. Two frequencies keep it from looking like a metronome.
		var sway := sin(wave_time * 2.6 + u * 4.4) * 0.20 * u
		sway += sin(wave_time * 4.1 - u * 2.1) * 0.055 * u
		vertices[i] = Vector3(point.x, point.y + sin(wave_time * 3.1 + u * 3.0) * 0.045 * u, sway)
		normals[i] = Vector3(0.0, 0.0, 1.0)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = state["colors"]
	arrays[Mesh.ARRAY_INDEX] = state["indices"]
	var mesh: ArrayMesh = state["mesh"]
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


# ---------------------------------------------------------------------------
# Chimneys & smoke
# ---------------------------------------------------------------------------

func _add_chimney(element: Dictionary) -> void:
	var centre: Variant = _element_centre(element)
	if centre == null:
		return
	var centre_2d: Vector2 = centre
	var base_y := float(element.get("base_y", element.get("y", 0.0)))
	var height := float(element.get("height", element.get("wall_height", 6.0)))
	var roof_y := float(element.get("roof_y", base_y + maxf(height, 3.0)))
	var length := float(element.get("length", element.get("length_m", 8.0)))
	var yaw := deg_to_rad(float(element.get("orientation_deg", element.get("yaw_deg", 0))))
	# Offset the stack along the ridge so it never sits dead-centre over the
	# roof and reads as a real masonry flue.
	var offset := Vector2(cos(yaw), sin(yaw)) * minf(length * 0.22, 2.4)
	var chimney_position := Vector3(centre_2d.x + offset.x, roof_y, centre_2d.y + offset.y)

	var root := Node3D.new()
	root.name = "Chimney_%d" % _chimney_nodes.size()
	root.position = chimney_position
	add_child(root)
	_chimney_nodes.append(root)

	var stack := BoxMesh.new()
	stack.size = Vector3(0.58, 2.25, 0.58)
	_add_mesh_instance(root, stack, _stone_material, Vector3(0.0, 1.12, 0.0), "Stack", true)
	var cap := BoxMesh.new()
	cap.size = Vector3(0.76, 0.16, 0.76)
	_add_mesh_instance(root, cap, _slate_material, Vector3(0.0, 2.30, 0.0), "Cap", true)

	# Four soft puffs per flue, each with its own material so they can fade
	# independently while remaining a single trivial mesh each.
	for puff_index in range(4):
		var puff_mesh := SphereMesh.new()
		puff_mesh.radius = 0.30
		puff_mesh.height = 0.60
		puff_mesh.radial_segments = 7
		puff_mesh.rings = 4
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(SMOKE.r, SMOKE.g, SMOKE.b, 0.0)
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		var puff := MeshInstance3D.new()
		puff.name = "SmokePuff_%d" % puff_index
		puff.mesh = puff_mesh
		puff.material_override = material
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		puff.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		root.add_child(puff)
		_puff_nodes.append(puff)
		_puff_states.append({
			"node": puff,
			"material": material,
			"origin": Vector3(0.0, 2.38, 0.0),
			"phase": float(puff_index) * 0.25 + float(_chimney_nodes.size()) * 0.13,
			"speed": 0.16 + float(puff_index) * 0.012,
			"travel": 2.1,
			"scale": 0.55 + float(puff_index) * 0.07,
		})


func _animate_puff(state: Dictionary) -> void:
	var node: MeshInstance3D = state["node"]
	var material: StandardMaterial3D = state["material"]
	var origin: Vector3 = state["origin"]
	var phase := float(state["phase"])
	var speed := float(state["speed"])
	var travel := float(state["travel"])
	var base_scale := float(state["scale"])
	var t := fmod(_time * speed + phase, 1.0)
	var drift := sin(t * 5.7 + phase * 9.0) * 0.24 * t
	node.position = origin + Vector3(drift, t * travel, cos(t * 4.3 + phase * 7.0) * 0.16 * t)
	var size := base_scale * (0.55 + t * 1.55)
	node.scale = Vector3.ONE * size
	var alpha := (1.0 - t) * (1.0 - t) * 0.34
	material.albedo_color = Color(SMOKE.r, SMOKE.g, SMOKE.b, alpha)


# ---------------------------------------------------------------------------
# Element collection
# ---------------------------------------------------------------------------

func _collect_towers(elements: Array) -> Array:
	var towers: Array = []
	for element in elements:
		if not (element is Dictionary):
			continue
		var kind := str(element.get("kind", ""))
		if kind != "tower" and kind != "round_tower":
			continue
		var centre: Variant = _element_centre(element)
		if centre == null:
			continue
		var base_y := float(element.get("base_y", element.get("y", 0.0)))
		var height := maxf(float(element.get("height", element.get("height_m", 8.0))), 0.1)
		var radius := maxf(
			float(element.get("radius", element.get("tower_radius", 3.0))), 0.8
		)
		towers.append({
			"centre": centre,
			"radius": radius,
			"base_y": base_y,
			"height": height,
			"top": base_y + height,
			"kind": "tower",
		})
	return towers


func _collect_keeps(elements: Array) -> Array:
	var keeps: Array = []
	var index := 0
	while index + 3 < elements.size():
		var quad := _keep_quad_at(elements, index)
		if quad.is_empty():
			index += 1
			continue
		index += 4
		# keep-gd publishes a keep as four closed curtain-wall segments with the
		# keep's thick wall section. Roofed ranges also emit four walls but with
		# the generic 0.6 m section, so they are skipped here.
		if float(quad.get("thickness", 0.0)) < 1.2:
			continue
		keeps.append(quad)
	return keeps


## Recognise four consecutive wall entries that close into one rectangle and
## return the keep footprint reconstructed from them. Empty when the run is not
## a closed quad.
func _keep_quad_at(elements: Array, start_index: int) -> Dictionary:
	var corners: Array = []
	var thickness := -1.0
	var height := -1.0
	var top_y := -INF
	for step in range(4):
		var entry: Variant = elements[start_index + step]
		if not (entry is Dictionary):
			return {}
		var wall: Dictionary = entry
		if str(wall.get("kind", "")) != "wall":
			return {}
		var start: Variant = wall.get("start", null)
		var end: Variant = wall.get("end", null)
		if not (start is Vector2) or not (end is Vector2):
			return {}
		var wall_thickness := float(wall.get("thickness", 0.0))
		var wall_height := float(wall.get("height", 0.0))
		if wall_thickness <= 0.0 or wall_height <= 0.1:
			return {}
		if step == 0:
			thickness = wall_thickness
			height = wall_height
		elif (
			not is_equal_approx(wall_thickness, thickness)
			or not is_equal_approx(wall_height, height)
		):
			return {}
		if step > 0:
			var previous: Dictionary = elements[start_index + step - 1]
			var previous_end: Variant = previous.get("end", null)
			if not (previous_end is Vector2) or not (previous_end as Vector2).is_equal_approx(
				start as Vector2
			):
				return {}
		corners.append(start)
		top_y = maxf(top_y, float(wall.get("base_y", 0.0)) + wall_height)
	var closing: Dictionary = elements[start_index + 3]
	var closing_end: Variant = closing.get("end", null)
	if not (closing_end is Vector2) or not (corners[0] as Vector2).is_equal_approx(
		closing_end as Vector2
	):
		return {}
	var c0: Vector2 = corners[0]
	var c1: Vector2 = corners[1]
	var c2: Vector2 = corners[2]
	var c3: Vector2 = corners[3]
	var centre := (c0 + c1 + c2 + c3) * 0.25
	var raw_width := c0.distance_to(c1)
	var raw_depth := c1.distance_to(c2)
	# keep-gd currently feeds the rect helper half-extents in millimetres while
	# the centre is already metres, so keep/range wall corners arrive scaled by
	# 1000. Normalise any clearly millimetre-sized quad back to metres.
	if maxf(raw_width, raw_depth) > 500.0:
		raw_width /= 1000.0
		raw_depth /= 1000.0
	# The four outer battered curtain walls also close into a rectangle; a real
	# keep footprint is compact, so reject the much larger bailey loop.
	if maxf(raw_width, raw_depth) > 30.0:
		return {}
	var width := maxf(raw_width, 1.0)
	var depth := maxf(raw_depth, 1.0)
	var edge := c1 - c0
	return {
		"centre": centre,
		"base_y": top_y - height,
		"height": height,
		"width": width,
		"depth": depth,
		"thickness": thickness,
		"yaw": atan2(-edge.y, edge.x),
		"top": top_y,
		"kind": "keep",
	}


func _is_heated_room(element: Dictionary) -> bool:
	var kind := str(element.get("kind", "")).to_lower()
	if kind == "keep" or kind == "hall" or kind == "kitchen":
		return true
	if kind != "range":
		return false
	var flavour := str(
		element.get(
			"range_kind",
			element.get("subtype", element.get("room", element.get("function", "")))
		)
	).to_lower()
	if flavour.is_empty():
		# Future exports may omit the range flavour; a stack still reads better
		# than a cold, silent roof.
		return true
	return flavour.contains("kitchen") or flavour.contains("hall")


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


# ---------------------------------------------------------------------------
# Materials & visibility
# ---------------------------------------------------------------------------

func _ensure_materials() -> void:
	if _copper_material == null:
		# Matte weathered verdigris. Vertex colours carry the standing-seam
		# facets built into the ribbed cap mesh, so the metal reads as hammered
		# architectural copper instead of smooth mint plastic.
		_copper_material = _make_material(COPPER, 0.70, 0.12)
		_copper_material.vertex_color_use_as_albedo = true
	if _slate_material == null:
		_slate_material = _make_material(SLATE, 0.62, 0.10)
	if _charcoal_slate_material == null:
		_charcoal_slate_material = _make_material(CHARCOAL_SLATE, 0.58, 0.12)
	if _terracotta_material == null:
		_terracotta_material = _make_material(TERRACOTTA, 0.86, 0.0)
	if _timber_material == null:
		_timber_material = _make_material(TIMBER, 0.94, 0.0)
	if _gold_material == null:
		_gold_material = _make_material(GOLD, 0.34, 0.65)
	if _stone_material == null:
		_stone_material = _make_material(STONE, 0.95, 0.0)
	if _cloth_material == null:
		_cloth_material = StandardMaterial3D.new()
		_cloth_material.vertex_color_use_as_albedo = true
		_cloth_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_cloth_material.roughness = 0.88
		_cloth_material.metallic = 0.0


func _make_material(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


func _add_mesh_instance(
	parent: Node3D,
	mesh: Mesh,
	material: Material,
	position: Vector3,
	node_name: String,
	cast_shadow: bool
) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	instance.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadow
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	parent.add_child(instance)
	return instance


func _apply_visibility() -> void:
	var life_visible := _cutaway_mode == 0
	for node in _roof_nodes:
		node.visible = life_visible
	for node in _banner_nodes:
		node.visible = life_visible
	for node in _chimney_nodes:
		node.visible = life_visible
	for node in _puff_nodes:
		node.visible = life_visible and not _reduced_motion


func _clear() -> void:
	_banner_states.clear()
	_puff_states.clear()
	for list in [_roof_nodes, _banner_nodes, _chimney_nodes, _puff_nodes]:
		for node in list:
			if is_instance_valid(node):
				remove_child(node)
				node.free()
		(list as Array).clear()
