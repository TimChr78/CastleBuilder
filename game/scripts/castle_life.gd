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
# Warm aged bronze-copper for eaves fascias, finials, lanterns and mast
# collars: greener than plain bronze, less blue than the oxidised verdigris,
# and clearly a different metal from the dark slate roofs.
const COPPER_BRONZE := Color(0.30, 0.32, 0.24)
const SLATE := Color(0.16, 0.19, 0.23)
const TERRACOTTA := Color(0.46, 0.20, 0.14)
const TIMBER := Color(0.34, 0.23, 0.13)
const GOLD := Color(0.84, 0.66, 0.24)
const CRIMSON := Color(0.56, 0.13, 0.15)
const NORDIC_BLUE := Color(0.16, 0.29, 0.52)
# Authentic royal Swedish flag of the 1771 Bohus Fortress period: deep Nordic
# blue field with a bold golden-yellow cross.
const SWEDISH_BLUE := Color(0.06, 0.28, 0.56)
const SWEDISH_YELLOW := Color(0.95, 0.78, 0.14)
const STONE := Color(0.55, 0.54, 0.50)
# Cool dressed limestone for Edwardian battlement merlons: distinct from the
# warmer rubble wall stone so the crenellated rim reads crisply from above.
const LIMESTONE := Color(0.58, 0.59, 0.56)
const SMOKE := Color(0.76, 0.77, 0.74)

const CLOTH_COLUMNS := 9
const CLOTH_ROWS := 3

## The same procedural water shader the river uses, so the *Konsten* basin is a
## real rippling reservoir surface rather than a flat blue tarp.
const WATER_SHADER := preload("res://shaders/water.gdshader")
## Ribbed architectural metal roof shader (copper dome / slate cones). Loaded
## defensively so the castle still builds if the shader is absent.
const COPPER_ROOF_SHADER_PATH := "res://shaders/copper_roof.gdshader"

var _roof_nodes: Array[Node3D] = []
var _banner_nodes: Array[Node3D] = []
var _chimney_nodes: Array[Node3D] = []
var _puff_nodes: Array[Node3D] = []
var _basin_nodes: Array[Node3D] = []
var _banner_states: Array[Dictionary] = []
var _puff_states: Array[Dictionary] = []

var _reduced_motion := false
var _cutaway_mode := 0
var _time := 0.0

var _copper_material: Material
var _copper_trim_material: StandardMaterial3D
var _slate_material: Material
var _terracotta_material: StandardMaterial3D
var _timber_material: StandardMaterial3D
var _timber_dark_material: StandardMaterial3D
var _gold_material: StandardMaterial3D
var _stone_material: StandardMaterial3D
var _coping_material: StandardMaterial3D
var _limestone_material: StandardMaterial3D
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
			var apex := _add_tower_cap(towers[i], i, i == tallest_index)
			(towers[i] as Dictionary)["cap_apex"] = apex
		# Intact Bohus keeps read as roofed royal citadel towers rather than
		# flat-topped masonry boxes.
		for i in range(keeps.size()):
			var apex := _add_keep_roof(keeps[i], i, terrain_mesh)
			(keeps[i] as Dictionary)["cap_apex"] = apex
		# The *Konsten* reservoir: a calm stone-rimmed sheet of water in the
		# north-east ward, legible from both the hero camera and the plan view.
		_add_konsten_basin(terrain_mesh)
	else:
		# Edwardian and Baltic drums are open-topped: without a cap the tower
		# would otherwise read as an empty, bottomless tube from above.
		for i in range(towers.size()):
			_add_tower_floor(towers[i], i)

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
		_add_banner(banner_candidates[i], i, style_id)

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

## Build one round-tower cap and return the world Y of its apex so flags can be
## mounted on the finial instead of piercing the roof.
func _add_tower_cap(tower: Dictionary, index: int, is_tallest: bool) -> float:
	var centre: Vector2 = tower["centre"]
	var radius := maxf(float(tower["radius"]), 1.2)
	var base_y := float(tower["base_y"])
	var height := maxf(float(tower["height"]), 2.0)
	var top_y := base_y + height
	# Authentic Bohus proportions. *Fars Hatt* carries the low-to-medium
	# patinated copper dome (height ≈ 0.85 × radius); the other drums
	# (*Röda Tornet*, *Mors Mössa*, the south-east tower) get sleek medium
	# conical slate/copper caps at 1.15 × radius with a 0.20 m overhang.
	var dome := is_tallest
	var cap_height := maxf(radius * (0.85 if dome else 1.15), 1.4)
	var overhang := 0.12 if dome else 0.20
	# Dense enough that the smooth analytical normals below read as a continuous
	# curved shell: no flat facet striping on the dome or the cones.
	var segments := 32 if dome else 28
	# Seat the eaves flush: the cap base sits 0.15 m below the parapet top so
	# the drum and the copper fascia overlap with zero visible air gap.
	var seat_y := top_y - 0.15
	var cap_radius := radius + overhang

	var root := Node3D.new()
	root.name = "TowerCap_%d" % index
	root.position = Vector3(centre.x, seat_y, centre.y)
	add_child(root)
	_roof_nodes.append(root)

	# Patinated sage-verdigris copper for the dome, weathered copper or
	# dark-slate for the conical caps, with occasional slate accents.
	var material := _copper_material
	if not dome and index % 4 == 3:
		material = _slate_material

	# Custom lathed shell: flat radial facets darken toward each seam, giving
	# the cap subtle vertical standing-seam ribs instead of a smooth shell.
	var shell := _build_ribbed_cap(cap_radius, cap_height, segments, dome)
	_add_mesh_instance(root, shell, material, Vector3.ZERO, "Cap", true)

	# Horizontal eaves fascia sitting on the parapet, then a solid dark-timber
	# soffit disc closing the cap from below — never a hollow shell.
	var fascia := CylinderMesh.new()
	fascia.top_radius = cap_radius + 0.03
	fascia.bottom_radius = cap_radius + 0.03
	fascia.height = 0.16
	fascia.radial_segments = segments
	fascia.rings = 1
	_add_mesh_instance(
		root, fascia, _copper_trim_material, Vector3(0.0, -0.02, 0.0), "EavesFascia", true
	)
	var soffit := CylinderMesh.new()
	soffit.top_radius = cap_radius
	soffit.bottom_radius = cap_radius
	soffit.height = 0.12
	soffit.radial_segments = segments
	soffit.rings = 1
	_add_mesh_instance(
		root, soffit, _timber_dark_material, Vector3(0.0, 0.02, 0.0), "Soffit", false
	)

	# Finial spike and orb at the apex. The tallest tower is crowned with a
	# weathered copper lantern/finial; other caps keep the gold accent.
	var finial_material := _gold_material
	var spike_height := 0.95
	var orb_radius := 0.13
	if dome:
		finial_material = _copper_trim_material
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
	if dome:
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
			_copper_trim_material,
			Vector3(0.0, cap_height + 0.46, 0.0),
			"Lantern",
			false
		)
	return seat_y + cap_height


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


## Solid recessed stone wall-walk floor inside an uncapped round tower. Without
## it an Edwardian/Baltic drum is an empty bottomless tube when seen from above;
## the disc drops 1.1 m below the parapet so it reads as a real mural gallery.
func _add_tower_floor(tower: Dictionary, index: int) -> void:
	var centre: Vector2 = tower["centre"]
	var radius := maxf(float(tower["radius"]), 1.2)
	var top_y := float(tower["base_y"]) + maxf(float(tower["height"]), 2.0)
	var floor_radius := maxf(radius - 0.3, 0.5)

	var root := Node3D.new()
	root.name = "TowerFloor_%d" % index
	root.position = Vector3(centre.x, top_y - 1.1, centre.y)
	add_child(root)
	_roof_nodes.append(root)

	var disc := CylinderMesh.new()
	disc.top_radius = floor_radius
	disc.bottom_radius = floor_radius
	disc.height = 0.24
	disc.radial_segments = 24
	disc.rings = 1
	_add_mesh_instance(root, disc, _stone_material, Vector3.ZERO, "WallWalk", true)
	# A dark inner ring fakes the shadowed wall joint around the walkway.
	var joint := CylinderMesh.new()
	joint.top_radius = floor_radius
	joint.bottom_radius = floor_radius + 0.16
	joint.height = 0.10
	joint.radial_segments = 24
	joint.rings = 1
	_add_mesh_instance(
		root, joint, _timber_dark_material, Vector3(0.0, -0.08, 0.0), "WallJoint", false
	)

	# Edwardian crenellations: a ring of low dressed-limestone merlons on the
	# parapet so an uncapped round tower reads as a fortified battlement rather
	# than a hollow pipe seen from above. 8-10 merlons keep the rhythm varied.
	var merlon_count := 8 + (index % 3)
	var merlon_size := Vector3(0.9, 0.85, 0.65)
	var merlon := BoxMesh.new()
	merlon.size = merlon_size
	var rim_radius := maxf(radius - merlon_size.z * 0.5, 0.5)
	for i in range(merlon_count):
		var angle := TAU * float(i) / float(merlon_count)
		var position := Vector3(
			cos(angle) * rim_radius,
			1.1 + merlon_size.y * 0.5,
			sin(angle) * rim_radius
		)
		var merlon_instance := _add_mesh_instance(
			root,
			merlon,
			_limestone_material,
			position,
			"Merlon_%d" % i,
			true
		)
		# Long face tangent to the drum, depth radial across the wall head.
		merlon_instance.rotation.y = -(angle + PI * 0.5)


## The *Konsten* reservoir at Bohus: a crisp stone-coped basin of calm dark
## water in the north-east ward, placed to be unmistakable from both the hero
## viewpoint and the bird's-eye plan view.
func _add_konsten_basin(terrain_mesh: ArrayMesh = null) -> void:
	# The 1771 plan's major north-east outer-ward water basin: a broad sheet
	# twice the area of the old 15 x 11 m pool so it is unmistakable from the
	# hero view and reads as a deliberate reservoir in plan.
	var centre := Vector2(23.0, -10.0)
	var size := Vector2(22.0, 15.0)
	# The authored reservoir level is 12.6 m, but the local heightfield can sit
	# above that; seat the basin on the terrain there so it can never be buried
	# and invisible under the ground mesh.
	var basin_y := 12.6
	var ground_max := _terrain_max_in_rect(centre, size, terrain_mesh)
	if ground_max > -INF:
		basin_y = maxf(basin_y, ground_max + 0.02)
	# Seat the stone shell 1.2 m proud of the ground so the recessed water (1.2 m
	# below the rim top) and the slate bed under it clear the heightfield: the
	# basin reads as a real sunken cistern instead of a water sheet flush with
	# the grass.
	var seat_lift := 1.2
	var root := Node3D.new()
	root.name = "KonstenBasin"
	root.position = Vector3(centre.x, basin_y + seat_lift, centre.y)
	add_child(root)
	_basin_nodes.append(root)

	var water := PlaneMesh.new()
	water.size = size
	# Real water, not a flat tarp: the shared river shader with a deep, grounded
	# historic-reservoir palette and the same lively ripple/glint detail as the
	# river, so the cistern reads as a living sheet of standing water sunk into
	# stone — never a bright flat blue glass slab flush with the wall top.
	var water_material := ShaderMaterial.new()
	water_material.shader = WATER_SHADER
	water_material.set_shader_parameter("shallow_color", Color(0.06, 0.18, 0.23))
	water_material.set_shader_parameter("deep_color", Color(0.03, 0.09, 0.14))
	water_material.set_shader_parameter("ripple_strength", 0.34)
	water_material.set_shader_parameter("secondary_ripple_strength", 0.22)
	water_material.set_shader_parameter("ripple_scale", 0.26)
	water_material.set_shader_parameter("ripple_speed", 0.28)
	# Lively sun glints on the basin surface, matching the river's sparkle so
	# the reservoir is never a dead matte rectangle from the hero camera.
	water_material.set_shader_parameter("sun_glint_strength", 1.45)
	# Shallower depth falloff than the river: a 15 x 22 m cistern reads deep
	# within a couple of metres of the coping rather than over 4 m.
	water_material.set_shader_parameter("deep_distance", 2.4)
	# Tight shore foam band: a stone cistern has a thin lapping line at the
	# coping, not a foaming surf ring.
	water_material.set_shader_parameter("foam_distance", 0.18)
	water_material.set_shader_parameter("sky_color", Color(0.58, 0.68, 0.78))
	# Partially translucent so the wet slate bed below reads through the water,
	# while the surface still hides the basin interior as a dark void.
	water_material.set_shader_parameter("min_alpha", 0.65)
	water_material.set_shader_parameter("max_alpha", 0.88)
	var surface := MeshInstance3D.new()
	surface.name = "KonstenWater"
	surface.mesh = water
	surface.material_override = water_material
	# Rim top sits at rim_height; the water is set a full 1.2 m below it so the
	# basin reads as a real recessed stone cistern from the hero and plan views.
	var rim_height := 0.65
	var water_drop := 1.2
	surface.position = Vector3(0.0, rim_height - water_drop, 0.0)
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(surface)

	# Substantial weathered granite coping: a 0.75 m wide kerb all round the
	# basin whose outer face runs from the ground up to the rim top, so it reads
	# unmistakably as a solid stone-walled water reservoir and not a painted
	# rectangle on the grass. Dark weathered cool-grey Bohus granite that matches
	# the curtain walls, never the old pale beige kerb stone.
	var rim := 0.75
	var kerb_height := rim_height + seat_lift
	var kerb_centre_y := rim_height - kerb_height * 0.5
	var long_kerb := BoxMesh.new()
	long_kerb.size = Vector3(size.x + rim * 2.0, kerb_height, rim)
	var short_kerb := BoxMesh.new()
	short_kerb.size = Vector3(rim, kerb_height, size.y)
	var half_y := size.y * 0.5 + rim * 0.5
	var half_x := size.x * 0.5 + rim * 0.5
	_add_mesh_instance(
		root, long_kerb, _coping_material, Vector3(0.0, kerb_centre_y, -half_y), "CopingN", true
	)
	_add_mesh_instance(
		root, long_kerb, _coping_material, Vector3(0.0, kerb_centre_y, half_y), "CopingS", true
	)
	_add_mesh_instance(
		root, short_kerb, _coping_material, Vector3(-half_x, kerb_centre_y, 0.0), "CopingW", true
	)
	_add_mesh_instance(
		root, short_kerb, _coping_material, Vector3(half_x, kerb_centre_y, 0.0), "CopingE", true
	)

	# Real basin walls, not a floating rim: four 1.8 m deep inner faces rise to
	# the coping top and sink well below the water line, so stone encloses the
	# water on all four sides and the surface visibly sits down inside the tank.
	var wall_depth := 1.8
	var wall_thickness := 0.6
	var wall_y := rim_height - wall_depth * 0.5
	var long_wall := BoxMesh.new()
	long_wall.size = Vector3(size.x, wall_depth, wall_thickness)
	var short_wall := BoxMesh.new()
	short_wall.size = Vector3(wall_thickness, wall_depth, size.y)
	# 2 cm inset from the coping's inner face so no coplanar faces z-fight.
	var inner_z := size.y * 0.5 - wall_thickness * 0.5 - 0.02
	var inner_x := size.x * 0.5 - wall_thickness * 0.5 - 0.02
	_add_mesh_instance(
		root, long_wall, _coping_material, Vector3(0.0, wall_y, -inner_z), "BasinWallN", true
	)
	_add_mesh_instance(
		root, long_wall, _coping_material, Vector3(0.0, wall_y, inner_z), "BasinWallS", true
	)
	_add_mesh_instance(
		root, short_wall, _coping_material, Vector3(-inner_x, wall_y, 0.0), "BasinWallW", true
	)
	_add_mesh_instance(
		root, short_wall, _coping_material, Vector3(inner_x, wall_y, 0.0), "BasinWallE", true
	)

	# Dark wet-slate bed two metres below the rim: the reservoir has a real
	# silty stone floor beneath the translucent water, not an open hole.
	var bed := PlaneMesh.new()
	bed.size = Vector2(size.x - 0.6, size.y - 0.6)
	var bed_material := _make_material(Color(0.10, 0.12, 0.13), 0.74, 0.0)
	bed_material.metallic_specular = 0.35
	_add_mesh_instance(
		root,
		bed,
		bed_material,
		Vector3(0.0, rim_height - 2.0, 0.0),
		"KonstenBed",
		false
	)


# ---------------------------------------------------------------------------
# Keep roofs
# ---------------------------------------------------------------------------

## Steep pitched hipped roof atop an intact keep so the inner royal citadel
## reads as a roofed tower rather than a flat-topped masonry box. The roof is
## inset by the wall thickness so it rises cleanly inside the parapet. Returns
## the world Y of the ridge so flags can rise from the peak.
func _add_keep_roof(keep: Dictionary, index: int, terrain_mesh: ArrayMesh = null) -> float:
	var centre: Vector2 = keep["centre"]
	var base_y := float(keep.get("base_y", 0.0))
	var height := float(keep.get("height", 10.0))
	var width := maxf(float(keep.get("width", 12.0)), 3.0)
	var depth := maxf(float(keep.get("depth", 10.0)), 3.0)
	var yaw := float(keep.get("yaw", 0.0))
	# keep-core tops the masonry at the highest ground under the footprint, while
	# the element export only carries the mid-edge terrain height. Sample the
	# terrain so the roof sits on the true parapet top instead of inside it.
	var ground_max := _keep_ground_max(keep, terrain_mesh)
	var top_y := maxf(base_y + height, ground_max + height)

	var root := Node3D.new()
	root.name = "KeepRoof_%d" % index
	# Seat the roof on the OUTER parapet, not inset inside it. The eaves sit a
	# hair below the battlement top and overhang the merlons by 0.25 m, and the
	# ridge is always at least 3 m above the eaves, so the hipped roof can never
	# be buried below the merlons and read as a flat-topped box.
	root.position = Vector3(centre.x, top_y - 0.1, centre.y)
	root.rotation.y = yaw
	add_child(root)
	_roof_nodes.append(root)

	var outer_w := width + 0.5
	var outer_d := depth + 0.5
	var roof_height := maxf(outer_w * 0.55, 3.0)
	var mesh := _build_hipped_roof(outer_w, outer_d, roof_height)
	# The central keep always wears crisp dark slate, matching Fars Hatt's
	# spire and setting off the terracotta hall gables around it.
	_add_mesh_instance(root, mesh, _slate_material, Vector3.ZERO, "HippedRoof", true)
	# Solid timber soffit closes the roof from below so the underside can never
	# read as a hollow shell through the parapet opening.
	var soffit := _build_roof_soffit(outer_w, outer_d)
	_add_mesh_instance(
		root, soffit, _timber_dark_material, Vector3(0.0, -0.01, 0.0), "RoofSoffit", false
	)
	return root.position.y + roof_height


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


## Highest terrain vertex inside an axis-aligned rectangle, or -INF when no
## mesh/sample is available. Used to seat terrain-bound features like the
## *Konsten* basin so they can never sink under the ground mesh.
func _terrain_max_in_rect(
	centre: Vector2, size: Vector2, terrain_mesh: ArrayMesh
) -> float:
	if terrain_mesh == null or terrain_mesh.get_surface_count() == 0:
		return -INF
	var arrays: Array = terrain_mesh.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_VERTEX:
		return -INF
	var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	if not (verts is PackedVector3Array):
		return -INF
	var half := size * 0.5
	var best := -INF
	for vertex in (verts as PackedVector3Array):
		if absf(vertex.x - centre.x) <= half.x and absf(vertex.z - centre.y) <= half.y:
			best = maxf(best, vertex.y)
	return best


## Lathed cap shell with a genuine standing-seam rib every other radial face.
## The dome profile is the rounded *Fars Hatt* copper dome; the cone profile is
## the sleek slate/copper caps of the other Bohus drums. Vertex colours carry the
## rib shading — dark oxidised bronze-green down in the seam valleys, sunlit
## sea-salt verdigris on the rib crowns, and a darker weathered eaves edge — and
## every triangle is explicitly wound to face outward.
func _build_ribbed_cap(
	base_radius: float, height: float, segments: int, dome: bool
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	segments = maxi(segments, 8)
	height = maxf(height, 0.05)
	# Profile points are (radius factor, height factor), base → apex.
	var profile: Array = []
	if dome:
		profile = [
			Vector2(1.0, 0.0),
			Vector2(0.985, 0.18),
			Vector2(0.93, 0.38),
			Vector2(0.84, 0.58),
			Vector2(0.68, 0.76),
			Vector2(0.42, 0.90),
			Vector2(0.0, 1.0),
		]
	else:
		profile = [
			Vector2(1.0, 0.0),
			Vector2(0.72, 0.30),
			Vector2(0.42, 0.62),
			Vector2(0.0, 1.0),
		]
	for segment in range(segments):
		var a0 := TAU * float(segment) / float(segments)
		var a1 := TAU * float(segment + 1) / float(segments)
		# Standing-seam ribs: even facets are the sunlit rib crowns, odd facets
		# sit down in the oxidised seam valley. Vertex colours multiply the
		# shared copper albedo, so the valley tint resolves exactly to the
		# authored COPPER_DARK and crown and valley stay the same metal.
		var crown := segment % 2 == 0
		var rib_tint := Color(1.12, 1.16, 1.02)
		if not crown:
			rib_tint = Color(
				COPPER_DARK.r / COPPER.r,
				COPPER_DARK.g / COPPER.g,
				COPPER_DARK.b / COPPER.b
			)
			if not dome:
				# The steep cones oxidise harder than the shallow dome.
				rib_tint = rib_tint.darkened(0.16)
		for ring in range(profile.size() - 1):
			var p0: Vector2 = profile[ring]
			var p1: Vector2 = profile[ring + 1]
			var y0 := p0.y * height
			var y1 := p1.y * height
			var r0 := p0.x * base_radius
			var r1 := p1.x * base_radius
			if y1 - y0 <= 1e-5:
				continue
			var color_low := _rib_vertex_color(rib_tint, p0.y)
			var color_high := _rib_vertex_color(rib_tint, p1.y)
			# Smooth ANALYTICAL normals per vertex, not flat face normals: each
			# vertex takes the true lathe normal at its own (theta, profile)
			# position, so the cone shades as one clean curved surface and the
			# dome as a continuous curved shell with zero facet striping.
			var n00 := _cap_vertex_normal(
				profile, ring, a0, base_radius, height, dome
			)
			var n01 := _cap_vertex_normal(
				profile, ring, a1, base_radius, height, dome
			)
			var v00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var v01 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
			if r1 <= 1e-4:
				var apex := Vector3(0.0, y1, 0.0)
				var color_apex := _rib_vertex_color(rib_tint, 1.0)
				_add_smooth_tri(
					st,
					v00,
					v01,
					apex,
					n00,
					n01,
					Vector3.UP,
					color_low,
					color_low,
					color_apex
				)
			else:
				var n10 := _cap_vertex_normal(
					profile, ring + 1, a0, base_radius, height, dome
				)
				var n11 := _cap_vertex_normal(
					profile, ring + 1, a1, base_radius, height, dome
				)
				var v10 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
				var v11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
				_add_smooth_tri(
					st, v00, v01, v11, n00, n01, n11, color_low, color_low, color_high
				)
				_add_smooth_tri(
					st, v00, v11, v10, n00, n11, n10, color_low, color_high, color_high
				)
	return st.commit()


## Exact analytic normal of the cap surface at one profile ring and azimuth.
## Cones use the closed-form normal of a right cone; the dome uses the profile
## tangent dr/dt, dy/dt crossed with the azimuthal direction, which gives the
## true outward normal of the lathed surface at that vertex.
func _cap_vertex_normal(
	profile: Array, ring: int, theta: float, base_radius: float, height: float, dome: bool
) -> Vector3:
	if not dome:
		var cone_normal := Vector3(
			cos(theta) * height, base_radius, sin(theta) * height
		)
		if cone_normal.length_squared() > 1e-12:
			return cone_normal.normalized()
		return Vector3.UP
	var p: Vector2 = profile[ring]
	if p.x <= 1e-4:
		return Vector3.UP
	var prev: Vector2 = profile[maxi(ring - 1, 0)]
	var next: Vector2 = profile[mini(ring + 1, profile.size() - 1)]
	var dr := (next.x - prev.x) * base_radius
	var dy := (next.y - prev.y) * height
	if absf(dr) < 1e-6 and absf(dy) < 1e-6:
		return Vector3.UP
	# Tangent (dr, dy) crossed with the azimuthal direction (-sin, 0, cos)
	# resolves to (dy·cosθ, −dr, dy·sinθ): outward and tilted by the profile
	# slope exactly as the dome surface faces.
	var normal := Vector3(cos(theta) * dy, -dr, sin(theta) * dy)
	if normal.length_squared() < 1e-12:
		return Vector3.UP
	return normal.normalized()


## Emit a triangle with per-vertex smooth normals. Godot renders clockwise
## triangles as front faces, so the winding is flipped (carrying the normals
## and colours with it) whenever the right-hand normal points outward.
func _add_smooth_tri(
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
	var face := (na + nb + nc)
	if face.length_squared() < 1e-12:
		return
	if right_hand.dot(face) > 0.0:
		var swap_v := b
		b = c
		c = swap_v
		var swap_n := nb
		nb = nc
		nc = swap_n
		var swap_c := cb
		cb = cc
		cc = swap_c
	st.set_color(ca)
	st.set_normal(na)
	st.add_vertex(a)
	st.set_color(cb)
	st.set_normal(nb)
	st.add_vertex(b)
	st.set_color(cc)
	st.set_normal(nc)
	st.add_vertex(c)


## One ribbed-cap vertex colour from the seam/rib tint and the normalised height
## up the cap: dark weathered eaves at the base, richer sea-salt verdigris
## climbing toward the sunlit crown.
func _rib_vertex_color(rib_tint: Color, height_t: float) -> Color:
	var eaves := lerpf(0.52, 1.0, smoothstep(0.0, 0.30, height_t))
	var color := rib_tint * eaves
	var patina := smoothstep(0.68, 1.0, height_t) * 0.30
	return color.lerp(Color(0.66, 0.80, 0.72), patina)


## Emit a triangle guaranteed to face `outward`. Godot renders clockwise
## triangles as front faces, so the right-hand normal (b−a)×(c−a) of a front
## face points *into* the solid; swap two vertices whenever it points out. The
## optional per-vertex colours let a shell run a base-to-crown gradient.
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
	var normal := outward.normalized()
	var cb: Color = color if color_b == null else color_b
	var cc: Color = color if color_c == null else color_c
	if right_hand.dot(normal) > 0.0:
		var swap := b
		b = c
		c = swap
		var swap_color := cb
		cb = cc
		cc = swap_color
	st.set_color(color)
	st.set_normal(normal)
	st.add_vertex(a)
	st.set_color(cb)
	st.set_normal(normal)
	st.add_vertex(b)
	st.set_color(cc)
	st.set_normal(normal)
	st.add_vertex(c)


func _build_hipped_roof(width: float, depth: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := width * 0.5
	var half_d := depth * 0.5
	height = maxf(height, 0.1)
	var b0 := Vector3(-half_w, 0.0, -half_d)
	var b1 := Vector3(half_w, 0.0, -half_d)
	var b2 := Vector3(half_w, 0.0, half_d)
	var b3 := Vector3(-half_w, 0.0, half_d)
	# Any interior point works for a convex solid; this one keeps every face
	# normal pointing reliably away from the volume.
	var interior := Vector3(0.0, height * 0.3, 0.0)
	if width >= depth:
		var ridge := (width - depth) * 0.5
		var r0 := Vector3(-ridge, height, 0.0)
		var r1 := Vector3(ridge, height, 0.0)
		_add_solid_quad(st, b0, b1, r1, r0, interior)  # back slope
		_add_solid_quad(st, b3, b2, r1, r0, interior)  # front slope
		_add_solid_tri(st, b0, b3, r0, interior)  # left hip
		_add_solid_tri(st, b1, b2, r1, interior)  # right hip
	else:
		var ridge := (depth - width) * 0.5
		var r0 := Vector3(0.0, height, -ridge)
		var r1 := Vector3(0.0, height, ridge)
		_add_solid_quad(st, b0, b3, r1, r0, interior)  # left slope
		_add_solid_quad(st, b1, b2, r1, r0, interior)  # right slope
		_add_solid_tri(st, b0, b1, r0, interior)  # back hip
		_add_solid_tri(st, b3, b2, r1, interior)  # front hip
	return st.commit()


## Flat underside closing the hipped roof volume, facing down.
func _build_roof_soffit(width: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := width * 0.5
	var half_d := depth * 0.5
	var down := Vector3.DOWN
	var white := Color.WHITE
	var b0 := Vector3(-half_w, 0.0, -half_d)
	var b1 := Vector3(half_w, 0.0, -half_d)
	var b2 := Vector3(half_w, 0.0, half_d)
	var b3 := Vector3(-half_w, 0.0, half_d)
	_add_outward_tri(st, b0, b1, b2, down, white)
	_add_outward_tri(st, b0, b2, b3, down, white)
	return st.commit()


func _add_solid_tri(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, interior: Vector3
) -> void:
	var centroid := (a + b + c) / 3.0
	var outward := centroid - interior
	if outward.length_squared() < 1e-9:
		return
	_add_outward_tri(st, a, b, c, outward, Color.WHITE)


func _add_solid_quad(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	interior: Vector3
) -> void:
	_add_solid_tri(st, a, b, c, interior)
	_add_solid_tri(st, a, c, d, interior)


# ---------------------------------------------------------------------------
# Banners / pennants
# ---------------------------------------------------------------------------

func _add_banner(candidate: Dictionary, index: int, style_id: String = "") -> void:
	var centre: Vector2 = candidate["centre"]
	var kind := str(candidate.get("kind", "tower"))
	var anchor := centre
	var anchor_y := float(candidate.get("top", 0.0))
	var mast_height := 3.2
	# Deterministic bearing per site position. It only picks WHERE on the rim
	# the mast is seated; the cloth itself always flies along world +X (the
	# prevailing wind), so no pennant can ever render edge-on to the camera.
	var bearing := fmod(absf(centre.x * 1.37 + centre.y * 0.73), TAU)
	if candidate.has("cap_apex"):
		# Roof-capped: the mast rises from the finial tip so it can never pierce
		# the cone or float inside the hollow drum.
		anchor_y = float(candidate["cap_apex"])
		mast_height = 4.0
	else:
		# Open parapet: stand the pole on the solid wall rim, never in the
		# hollow centre of the tower well.
		var rim := 0.4
		if kind == "keep":
			rim = maxf(
				minf(float(candidate.get("width", 8.0)), float(candidate.get("depth", 8.0))) * 0.5
				- 0.9,
				0.4
			)
		else:
			rim = maxf(float(candidate.get("radius", 3.0)) - 0.6, 0.4)
		anchor = centre + Vector2(cos(bearing), sin(bearing)) * rim

	var root := Node3D.new()
	root.name = "Banner_%d" % index
	root.position = Vector3(anchor.x, anchor_y, anchor.y)
	# Every flag streams along world +X with zero yaw: a consistent wind
	# direction at hero and close-up distance, never a flat edge-on sliver.
	root.rotation.y = 0.0
	add_child(root)
	_banner_nodes.append(root)

	# Copper/iron collar seating the mast on the apex/parapet instead of
	# hovering, plus a thick mast that stays readable against the bright sky.
	var collar := CylinderMesh.new()
	collar.top_radius = 0.18
	collar.bottom_radius = 0.24
	collar.height = 0.36
	collar.radial_segments = 10
	collar.rings = 1
	_add_mesh_instance(
		root, collar, _copper_trim_material, Vector3(0.0, 0.18, 0.0), "MastCollar", true
	)

	var mast := CylinderMesh.new()
	# 3x the old 0.05/0.09 m pole: clearly visible as a real flagstaff from the
	# hero viewpoint without turning into a ship's spar.
	mast.top_radius = 0.11
	mast.bottom_radius = 0.15
	mast.height = mast_height
	mast.radial_segments = 10
	mast.rings = 1
	var mast_instance := _add_mesh_instance(
		root, mast, _timber_material, Vector3(0.0, mast_height * 0.5, 0.0), "Mast", true
	)
	# Strictly vertical flagstaff at every site: no inherited lean, so no mast
	# can read as a crooked spar against the sky.
	mast_instance.rotation = Vector3.ZERO
	var cap := SphereMesh.new()
	cap.radius = 0.13
	cap.height = 0.26
	cap.radial_segments = 8
	cap.rings = 4
	_add_mesh_instance(
		root, cap, _gold_material, Vector3(0.0, mast_height + 0.06, 0.0), "MastCap", false
	)

	var cloth: Dictionary
	var cloth_material: Material = _cloth_material
	if style_id == "nordic_granite":
		# 1771 Bohus flew the Swedish flag, not a generic heraldic pennant.
		# The texture is painted in code (32x20 px), so no external asset ships.
		var flag_material := StandardMaterial3D.new()
		flag_material.albedo_texture = _make_swedish_flag_texture()
		flag_material.vertex_color_use_as_albedo = false
		flag_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		flag_material.roughness = 0.84
		flag_material.metallic = 0.0
		cloth_material = flag_material
		cloth = _build_cloth(2.35, 1.35, Color.WHITE, Color.WHITE, Color.WHITE)
	else:
		# Crimson/gold Welsh and Baltic heraldry keeps its banded cloth.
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
		cloth = _build_cloth(2.35, 1.35, primary, secondary, accent)

	var cloth_instance := MeshInstance3D.new()
	cloth_instance.name = "Cloth"
	cloth_instance.mesh = cloth["mesh"]
	cloth_instance.material_override = cloth_material
	cloth_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloth_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# The cloth mesh hangs downward from its transform. Clamp the hem to at
	# least 0.6 m above the cone/roof apex the mast is seated on, so the waving
	# fly end can never clip into a cap, finial or roof ridge.
	var cloth_height := 1.35
	var cloth_y := maxf(mast_height - 0.18, 0.6 + cloth_height)
	cloth_instance.position = Vector3(0.04, cloth_y, 0.0)
	root.add_child(cloth_instance)

	cloth["instance"] = cloth_instance
	cloth["phase"] = float(index) * 1.7 + root.rotation.y
	_banner_states.append(cloth)
	_deform_cloth(cloth)


## Authentic Swedish flag painted into a tiny ImageTexture entirely in code:
## royal blue field with a bold golden-yellow Nordic cross, the vertical arm set
## toward the hoist. No external image file is ever needed.
func _make_swedish_flag_texture() -> ImageTexture:
	var width := 32
	var height := 20
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(SWEDISH_BLUE)
	# Authentic proportions: the vertical arm is set toward the hoist and both
	# arms are a bold but not bloated fraction of the field.
	var cross_x := int(round(float(width) * 0.30))
	var cross_w := 5
	var bar_y := int(round(float(height) * 0.5))
	var bar_h := 4
	var arm_half := floori(float(cross_w) * 0.5)
	var bar_half := floori(float(bar_h) * 0.5)
	for y in range(height):
		for x in range(width):
			var vertical := x >= cross_x - arm_half and x < cross_x - arm_half + cross_w
			var horizontal := y >= bar_y - bar_half and y < bar_y - bar_half + bar_h
			if vertical or horizontal:
				image.set_pixel(x, y, SWEDISH_YELLOW)
	return ImageTexture.create_from_image(image)


func _build_cloth(
	length: float, height: float, primary: Color, secondary: Color, accent: Color
) -> Dictionary:
	var base := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var uvs := PackedVector2Array()

	for row in range(CLOTH_ROWS + 1):
		for column in range(CLOTH_COLUMNS + 1):
			var u := float(column) / float(CLOTH_COLUMNS)
			var v := float(row) / float(CLOTH_ROWS)
			base.append(Vector3(u * length, -v * height, 0.0))
			uvs.append(Vector2(u, v))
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
		"uvs": uvs,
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
	arrays[Mesh.ARRAY_TEX_UV] = state["uvs"]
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
	# Preferred path: keep-gd publishes a dedicated keep summary in real metres.
	for element in elements:
		if not (element is Dictionary):
			continue
		if str(element.get("kind", "")) != "keep":
			continue
		var centre: Variant = _element_centre(element)
		if centre == null:
			continue
		var base_y := float(element.get("base_y", 0.0))
		var height := maxf(float(element.get("height", 10.0)), 1.0)
		keeps.append({
			"centre": centre,
			"base_y": base_y,
			"height": height,
			"width": maxf(float(element.get("width", 12.0)), 1.0),
			"depth": maxf(float(element.get("depth", 10.0)), 1.0),
			"thickness": float(element.get("thickness", 2.4)),
			# Plan degrees clockwise from +X map to a Godot yaw of -degrees.
			"yaw": -deg_to_rad(float(element.get("orientation_deg", 0.0))),
			"top": base_y + height,
			"kind": "keep",
		})
	if not keeps.is_empty():
		return keeps

	# Legacy fallback: reconstruct the footprint from four closed wall segments.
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
	# The keep summary is roofed by castle_life itself; a flue at parapet height
	# would sit inside that hipped roof, so only domestic ranges smoke here.
	if kind == "hall" or kind == "kitchen":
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
		if value is Vector3:
			# Keep summaries publish a world-space Vector3 (x, base_y, z).
			var point: Vector3 = value
			return Vector2(point.x, point.z)
	var start: Variant = element.get("start", null)
	var end: Variant = element.get("end", null)
	if start is Vector2 and end is Vector2:
		return ((start as Vector2) + (end as Vector2)) * 0.5
	return null


# ---------------------------------------------------------------------------
# Materials & visibility
# ---------------------------------------------------------------------------

func _ensure_materials() -> void:
	var roof_shader: Shader = null
	if ResourceLoader.exists(COPPER_ROOF_SHADER_PATH):
		roof_shader = load(COPPER_ROOF_SHADER_PATH) as Shader
	if _copper_material == null:
		if roof_shader != null:
			# Ribbed copper shader: patinated verdigris sheet with standing-seam
			# ribs, weathering streaks and a real aged-metal sheen. Vertex
			# colours still carry the base-to-crown patina gradient.
			var copper := ShaderMaterial.new()
			copper.shader = roof_shader
			copper.set_shader_parameter("roof_kind", 0)
			copper.set_shader_parameter("rib_count", 20)
			_copper_material = copper
		else:
			# Fallback: hammered patinated copper StandardMaterial3D.
			var fallback_copper := _make_material(COPPER, 0.48, 0.26)
			fallback_copper.vertex_color_use_as_albedo = true
			fallback_copper.metallic_specular = 0.55
			_copper_material = fallback_copper
	if _copper_trim_material == null:
		# Eaves fascia and finials use warmer aged bronze-copper (no ribs).
		_copper_trim_material = _make_material(COPPER_BRONZE, 0.44, 0.34)
		_copper_trim_material.metallic_specular = 0.60
	if _slate_material == null:
		if roof_shader != null:
			var slate := ShaderMaterial.new()
			slate.shader = roof_shader
			slate.set_shader_parameter("roof_kind", 1)
			slate.set_shader_parameter("rib_count", 20)
			_slate_material = slate
		else:
			_slate_material = _make_material(SLATE, 0.62, 0.10)
	if _terracotta_material == null:
		_terracotta_material = _make_material(TERRACOTTA, 0.86, 0.0)
	if _timber_material == null:
		_timber_material = _make_material(TIMBER, 0.94, 0.0)
	if _timber_dark_material == null:
		# Soffits and mast steps: deep shadowed timber.
		_timber_dark_material = _make_material(TIMBER.darkened(0.45), 0.96, 0.0)
	if _gold_material == null:
		_gold_material = _make_material(GOLD, 0.34, 0.65)
	if _stone_material == null:
		_stone_material = _make_material(STONE, 0.95, 0.0)
	if _coping_material == null:
		# *Konsten*'s coping and inner basin walls: dark weathered cool-grey
		# Bohus granite, matched to the granite fortress walls. The old pale
		# beige kerb read as bright garden-pond stone against the dark curtain
		# wall; this deep rough grey sits the basin into the masonry palette.
		_coping_material = _make_material(Color(0.30, 0.31, 0.32), 0.90, 0.0)
	if _limestone_material == null:
		_limestone_material = _make_material(LIMESTONE, 0.92, 0.0)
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
	# Caps are closed solids with verified outward winding, so back faces stay
	# culled; disabled culling would only hide inverted geometry.
	material.cull_mode = BaseMaterial3D.CULL_BACK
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
	# The *Konsten* reservoir is terrain-bound water, not a roof or banner, so
	# it stays present in every cutaway/view mode for the plan view.


func _clear() -> void:
	_banner_states.clear()
	_puff_states.clear()
	for list in [_roof_nodes, _banner_nodes, _chimney_nodes, _puff_nodes, _basin_nodes]:
		for node in list:
			if is_instance_valid(node):
				remove_child(node)
				node.free()
		(list as Array).clear()
