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
const TIMBER := Color(0.18, 0.125, 0.08)
const GOLD := Color(0.84, 0.66, 0.24)
const CRIMSON := Color(0.56, 0.13, 0.15)
const NORDIC_BLUE := Color(0.16, 0.29, 0.52)
# Authentic royal Swedish flag of the 1771 Bohus Fortress period: deep Nordic
# blue field with a bold golden-yellow cross.
const SWEDISH_BLUE := Color(0.06, 0.28, 0.56)
const SWEDISH_YELLOW := Color(0.95, 0.78, 0.14)
# Phase 20A: crisp period heraldry for the Edwardian and Baltic banners. These
# are painted as flat woven pixels, never as a blurry purple-to-orange gradient.
const EDWARDIAN_CRIMSON := Color(0.76, 0.11, 0.13)  # vivid crimson
const EDWARDIAN_GOLD := Color(0.96, 0.78, 0.20)  # royal gold
const EDWARDIAN_TRIM := Color(0.18, 0.08, 0.07)
const BALTIC_CREAM := Color(0.875, 0.855, 0.804)  # #DFDACD
## Soot/age multiplier for dressed coping and merlon limestone so ledges
## and caps read as weathered medieval stone instead of freshly cut cream.
## Phase 42D: deepened from (0.88, 0.87, 0.84) to a real soot-stone grey so
## merlon caps and coping trims stop reading as clean flat beige next to the
## newly grimy weathered walls.
const WEATHERED_STONE_TINT := Color(0.76, 0.75, 0.72)
## Phase 42D: the raw 2K sandstone map is a warm orange-tan, while the masonry shader
## desaturates it 48% toward luminance and lays a warm grey-buff cast over it.
## This tint reproduces that transformation on the flat-material plinth/merlon
## map (and a further ~10% linear ground-contact darkening) so the drum plinth
## transitions into the pale Welsh sandstone tower above without a warm
## orange-brown seam. Values are the sRGB encoding Godot applies to
## `albedo_color`, so the result is a warm grey-buff stone, not a blue tint.
## Phase 43D: dropped from (0.87, 0.91, 0.99). The weathered Welsh wall above
## carries grime + rain darkening, so the old near-white ratio tint left the
## flared drum plinth a visible pale band. The plinth now sits slightly
## darker/damper than the wall — natural ground contact, zero tonal step.
const WELSH_SANDSTONE_RATIO_TINT := Color(0.68, 0.72, 0.78)
const BALTIC_CRIMSON := Color(0.541, 0.137, 0.137)  # #8A2323
const BALTIC_FIMBRIATION := Color(0.78, 0.62, 0.28)
const STONE := Color(0.55, 0.54, 0.50)
# Cool dressed limestone for Edwardian battlement merlons: distinct from the
# warmer rubble wall stone so the crenellated rim reads crisply from above.
const LIMESTONE := Color(0.56, 0.53, 0.48)
const SMOKE := Color(0.76, 0.77, 0.74)

const CLOTH_COLUMNS := 9
const CLOTH_ROWS := 3

## The same procedural water shader the river uses, so the *Konsten* basin is a
## real rippling reservoir surface rather than a flat blue tarp.
const WATER_SHADER := preload("res://shaders/water.gdshader")
const TEXTURE_LOADER := preload("res://scripts/texture_loader.gd")
## Ribbed architectural metal roof shader (copper dome / slate cones). Loaded
## defensively so the castle still builds if the shader is absent.
const COPPER_ROOF_SHADER_PATH := "res://shaders/copper_roof.gdshader"

var _roof_nodes: Array[Node3D] = []
var _banner_nodes: Array[Node3D] = []
var _chimney_nodes: Array[Node3D] = []
var _puff_nodes: Array[Node3D] = []
var _basin_nodes: Array[Node3D] = []
## Phase 38C: the *Konsten* reservoir freezes over in Winter. Keep the live
## water surface and its summer water shader so the seasonal swap is a material
## override instead of a mesh rebuild; the ice material is built once.
var _cistern_surface: MeshInstance3D
var _cistern_water_mat: Material
var _cistern_ice_mat: StandardMaterial3D
var _lantern_nodes: Array[Node3D] = []
## Phase 4 architectural silhouette detail: recessed windows, roof dormers,
## eaves corbels, wall buttresses, courtyard vignettes and the river jetty.
var _detail_nodes: Array[Node3D] = []
var _banner_states: Array[Dictionary] = []
var _puff_states: Array[Dictionary] = []

var _reduced_motion := false
var _cutaway_mode := 0
var _time := 0.0
## Active live visual season (Phase 8B). Roof shaders read `snow_cover` so a
## Winter commission caps copper and slate with real snow.
var _season := "summer"

var _copper_material: Material
var _copper_trim_material: StandardMaterial3D
var _slate_material: Material
var _terracotta_material: StandardMaterial3D
var _timber_material: StandardMaterial3D
var _timber_dark_material: StandardMaterial3D
var _gold_material: StandardMaterial3D
var _stone_material: StandardMaterial3D
var _coping_material: StandardMaterial3D
## Phase 23B: Bohus's broad curtain-wall copings are local granite. They used
## the fine-grained dressed-limestone coping material, which turned the whole
## foreground wall-top into a flat beige slab. This dedicated material binds the
## authored granite PBR triple so the wall-tops read as chiselled speckled stone.
var _bohus_coping_material: StandardMaterial3D
## Site-matched masonry for the curtain-wall buttress piers. Reusing the pale
## limestone coping here turned every pier into a mismatched light strip against
## the brick/sandstone/granite walls, so the piers get their own weathered
## material bound to the active site's authored PBR triple.
var _buttress_material: StandardMaterial3D
var _limestone_material: StandardMaterial3D
## Phase 47A: soot-aged dressed stone for Baltic Keep quoins, parapet merlon
## caps and round-turret crenellations. The shared limestone/coping materials
## were bound at a loose 1.05 world-triplanar scale, so the tight rows of small
## corner blocks and capstones read as smooth untextured tan cubes next to the
## grimed brick. This dedicated material binds the authored limestone triple
## (falling back to granite) at a tight 1.35 scale with raised relief and a
## continuous soot AO so every small dressed block shows real hand-cut grain.
var _baltic_soot_stone_material: StandardMaterial3D
var _cloth_material: StandardMaterial3D
var _iron_material: StandardMaterial3D
var _lantern_glass_material: StandardMaterial3D
var _window_lit_material: StandardMaterial3D
var _window_dark_material: StandardMaterial3D
## Phase 45A: matte near-black plaster/stone lining the 0.22 m deep window
## reveal, so the recess reads as a genuine shadow pocket behind the glazing.
var _window_recess_material: StandardMaterial3D
## Phase 45A: dark weathered lead for the hall/keep roof ridge roll.
var _ridge_lead_material: StandardMaterial3D
## Phase 13A: site-matched foundation stone and chimney flue materials. These
## depend on the active style, so they are rebuilt whenever the style changes.
var _plinth_material: StandardMaterial3D
var _chimney_material: StandardMaterial3D
var _style_id := ""
## Phase 14A: shared procedural masonry maps (ashlar_normal / ashlar_detail)
## handed in by main.gd so the flat StandardMaterial3D stonework here — round
## tower merlons, foundation plinths, walkways, coping and chimneys — carries
## the same coursed-stone relief as the shader-driven curtain walls.
var _textures: Dictionary = {}


func _ready() -> void:
	_ensure_materials()


## Phase 14A: bind the shared procedural masonry maps, then re-texture every
## stone material that was already built against an empty dictionary.
func set_textures(textures: Dictionary) -> void:
	_textures = textures
	_apply_stone_textures()


## Enable world-space triplanar ashlar relief on the flat stonework materials so
## plinths, merlons, walkways, coping and chimneys read as carved coursed stone
## with real mortar joints and zero UV stretching.
func _apply_stone_textures() -> void:
	_apply_ashlar_textures()
	_apply_pbr_textures()
	# Phase 47A: rebind the Baltic dressed-stone material (quoins, parapet and
	# turret caps) so live meshes pick up newly loaded PBR maps.
	if _style_id == "baltic_brick":
		_ensure_baltic_soot_stone_material()


## Phase 14A: the shared world-space triplanar ashlar relief pass.
func _apply_ashlar_textures() -> void:
	if not _textures.has("ashlar_normal") or not _textures.has("ashlar_detail"):
		return
	var normal_tex: Texture2D = _textures["ashlar_normal"]
	var detail_tex: Texture2D = _textures["ashlar_detail"]
	var stone_materials: Array[StandardMaterial3D] = [
		_limestone_material,
		_plinth_material,
		_stone_material,
		_coping_material,
		_chimney_material,
	]
	for mat in stone_materials:
		if mat == null:
			continue
		# World-space triplanar mapping projects the coursed ashlar relief in
		# metres, so a CurvedCylinderMesh plinth and a BoxMesh merlon both get
		# correctly scaled masonry instead of smeared or pinched UVs.
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3(0.20, 0.20, 0.20)
		# Phase 15A: Godot's default sharpness of 1.0 blends all three
		# projections almost equally, which paints a hard "+" seam straight
		# across every merlon cap and plinth top. A sharp 12.0 snaps the
		# blend to the dominant axis so the coursed ashlar reads as one
		# continuous wall face.
		mat.uv1_triplanar_sharpness = 12.0
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mat.normal_enabled = true
		mat.normal_texture = normal_tex
		mat.normal_scale = 0.55
		# The ashlar detail map carries its mortar joints in the green channel;
		# feeding it through AO carves those joints dark into the stone.
		mat.ao_enabled = true
		mat.ao_texture = detail_tex
		mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		mat.ao_light_affect = 0.42
	if _coping_material != null:
		# Phase 16A: the merlon coping caps are single small monolithic
		# 0.6 m carved stones. The coursed ashlar AO map is a brick/block
		# mortar grid, so at cap scale it sliced a dark groove straight
		# across the top of every cap. Drop AO entirely and keep only a
		# whisper of the hand-dressed stone relief.
		# Phase 19A: raise the relief a touch so broad coping tops and
		# walkway caps show dressed-stone texture. AO stays off so the M2
		# merlon caps remain 100% free of "+" mortar seams.
		_coping_material.ao_enabled = false
		_coping_material.normal_scale = 0.26
	if _limestone_material != null:
		# Ground the old glaring light grey-white merlons down to a weathered
		# warm-grey limestone that sits with the sandstone rather than glowing.
		# Phase 15A: dropped from (0.66, 0.63, 0.57) to a damp, weathered
		# warm-grey so the M2 Baltic merlon caps harmonise with the red brick
		# instead of reading as pale concrete blocks on top of it.
		# Phase 17A: the 0.6 m merlon bodies are small monolithic stones, so
		# the coursed ashlar AO map painted a dark "+" cross on every face.
		# Match the clean carved coping caps: drop AO, keep a whisper of
		# hand-dressed stone relief.
		_limestone_material.ao_enabled = false
		_limestone_material.normal_scale = 0.18
		_limestone_material.albedo_color = Color(0.56, 0.53, 0.48) * WEATHERED_STONE_TINT
		_limestone_material.roughness = 0.92
		_limestone_material.metallic_specular = 0.24
	if _coping_material != null:
		# Phase 15A: warmer weathered grey coping so kerbs, pier caps and the
		# basin walls sit in the same limestone family as the merlons.
		# Phase 19A: ground it ~20% darker so the Bohus coping ledges and the
		# broad walkway caps stop glaring bright cream at Hero distance.
		_coping_material.albedo_color = Color(0.40, 0.39, 0.36) * WEATHERED_STONE_TINT
		_coping_material.roughness = 0.92
	if _plinth_material != null:
		# Phase 15A: tighter world-space courses so the Headland plinth reads
		# as the same masonry course as the tower above it. Phase 16A: the
		# plinth keeps the full coursed relief and AO like the rest of the
		# stonework (the old lighter AO bite is gone).
		_plinth_material.uv1_scale = Vector3(0.28, 0.28, 0.28)


## Phase 21B: bind the authored 1024x1024 seamless PBR maps — dressed
## limestone, Welsh sandstone, Bohus granite, Baltic brick — onto the flat
## StandardMaterial3D stonework. Runs after the ashlar pass so it deliberately
## overrides that pass's normal/AO/scale on the materials it owns: a real
## chiselled albedo + normal + roughness triple reads far better than the old
## single grey relief map on merlons, coping, plinths and chimneys.
## E4: the shared stone material (tower wall-walks, well kerb, window
## surrounds, sills) and the plinth on styles without their own plinth stone
## carried only the 256 px procedural ashlar normal at 0.20-0.28 tiles/m
## (51-72 texels/m) beside masonry walls at ~490. They now use the same CC0
## castle-wall set at the masonry wall scale and grade.
const WALL_STONE_SCALE := 0.24
const WALL_STONE_TINT := Color(0.64, 0.70, 0.78)


func _bind_wall_stone(material: StandardMaterial3D) -> void:
	var albedo: Variant = _textures.get("pbr_granite_albedo", null)
	if material == null or not (albedo is Texture2D):
		return
	material.albedo_texture = albedo
	material.albedo_color = WALL_STONE_TINT
	material.normal_texture = _textures.get("pbr_granite_normal", null)
	material.normal_enabled = material.normal_texture != null
	material.normal_scale = 1.0
	material.roughness_texture = _textures.get("pbr_granite_roughness", null)
	material.roughness = 1.0
	# The ashlar pass fed its own mortar-joint map through AO; it no longer
	# lines up with the scanned stone.
	material.ao_enabled = false
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_triplanar_sharpness = 12.0
	material.uv1_scale = Vector3.ONE * WALL_STONE_SCALE
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


func _apply_pbr_textures() -> void:
	_bind_wall_stone(_stone_material)
	if _style_id == "edwardian_welsh":
		# Phase 43D: Headland crenellation caps, coping trims and merlon bodies
		# are cut from the same weathered Welsh sandstone as the towers, not
		# dressed limestone — bind the sandstone triple first (it does not
		# depend on the limestone maps) so the whole skyline is one seamless,
		# grimy stone family with no pale cap band.
		_bind_welsh_sandstone_caps()
	if not _textures.has("pbr_limestone_albedo"):
		return
	var limestone_albedo: Variant = _textures.get("pbr_limestone_albedo", null)
	if limestone_albedo == null:
		return
	var limestone_normal: Variant = _textures.get("pbr_limestone_normal", null)
	var limestone_rough: Variant = _textures.get("pbr_limestone_roughness", null)
	# Dressed-ashlar trim: merlons, walkway caps, stringcourses and eave corbels.
	# Edwardian sites use Welsh sandstone above; Nordic granite (Bohus) uses
	# cool weathered local granite so corbels, ledges and basin copings unify
	# with the fortress masonry instead of standing out as pale cream-tan teeth.
	var use_nordic_granite := _style_id == "nordic_granite" and _textures.get("pbr_granite_albedo", null) != null
	var trim_albedo: Texture2D = _textures.get("pbr_granite_albedo") if use_nordic_granite else limestone_albedo
	var trim_normal: Texture2D = _textures.get("pbr_granite_normal") if use_nordic_granite else limestone_normal
	var trim_rough: Texture2D = _textures.get("pbr_granite_roughness") if use_nordic_granite else limestone_rough
	var trim_tint := Color(0.40, 0.44, 0.49) if use_nordic_granite else Color(0.56, 0.52, 0.46)
	var trim_scale := 0.45 if use_nordic_granite else 1.05
	if _limestone_material != null and _style_id != "edwardian_welsh":
		_limestone_material.albedo_texture = trim_albedo
		_limestone_material.normal_texture = trim_normal
		_limestone_material.roughness_texture = trim_rough
		_limestone_material.normal_scale = 1.25 if use_nordic_granite else 1.55
		_limestone_material.normal_enabled = true
		_limestone_material.ao_enabled = _bind_soot_ao(_limestone_material, trim_rough)
		_limestone_material.uv1_scale = Vector3(trim_scale, trim_scale, trim_scale)
	# Apply subtle vertical wood-grain normal relief to timber & shutters so
	# window frames, mullions and beams never read as flat untextured plastic.
	for tmat in [_timber_material, _timber_dark_material]:
		var tm: StandardMaterial3D = tmat
		if tm != null:
			tm.uv1_triplanar = true
			tm.uv1_world_triplanar = true
			tm.uv1_scale = Vector3(2.8, 0.55, 2.8)
			tm.uv1_triplanar_sharpness = 8.0
			tm.normal_enabled = true
			tm.normal_texture = limestone_normal
			tm.normal_scale = 0.42
		_limestone_material.uv1_triplanar = true
		_limestone_material.uv1_world_triplanar = true
		_limestone_material.uv1_triplanar_sharpness = 12.0
		_limestone_material.texture_filter = (
			BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		)
		# Phase 43D: warm-age the dress toward weathered smoky-ochre medieval
		# stone so the caps stop reading as clean beige next to the grimy walls.
		_limestone_material.albedo_color = trim_tint
		_limestone_material.roughness = 0.96
		_limestone_material.metallic_specular = 0.24
	if _coping_material != null and _style_id != "edwardian_welsh":
		# Keep coping kerbs, stringcourses and basin walls in the same stone
		# family as the trim above.
		_coping_material.albedo_texture = trim_albedo
		_coping_material.normal_texture = trim_normal
		_coping_material.roughness_texture = trim_rough
		_coping_material.roughness = 0.96
		_coping_material.normal_scale = 1.25 if use_nordic_granite else 1.55
		_coping_material.normal_enabled = true
		_coping_material.ao_enabled = _bind_soot_ao(_coping_material, trim_rough)
		_coping_material.uv1_scale = Vector3(trim_scale, trim_scale, trim_scale)
		_coping_material.uv1_triplanar = true
		_coping_material.uv1_world_triplanar = true
		_coping_material.uv1_triplanar_sharpness = 12.0
		_coping_material.texture_filter = (
			BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		)
		_coping_material.albedo_color = trim_tint
	# Phase 23B: Bohus wall-tops are granite, not dressed limestone.
	_configure_bohus_coping_material()
	if _plinth_material != null:
		# Site-matched foundation course: Welsh sandstone at Edwardian sites,
		# cool Bohus granite at Nordic ones.
		var plinth_prefix := ""
		if _style_id == "edwardian_welsh":
			plinth_prefix = "pbr_sandstone"
		elif _style_id == "nordic_granite":
			plinth_prefix = "pbr_granite"
		var plinth_albedo: Variant = _textures.get(plinth_prefix + "_albedo", null)
		if plinth_prefix != "" and plinth_albedo != null:
			_plinth_material.albedo_texture = plinth_albedo
			_plinth_material.normal_texture = _textures.get(plinth_prefix + "_normal", null)
			_plinth_material.roughness_texture = _textures.get(
				plinth_prefix + "_roughness", null
			)
			_plinth_material.normal_enabled = true
			_plinth_material.normal_scale = 0.85
			_plinth_material.ao_enabled = false
			_plinth_material.roughness = 1.0
			_plinth_material.uv1_triplanar = true
			_plinth_material.uv1_world_triplanar = true
			_plinth_material.uv1_triplanar_sharpness = 12.0
			_plinth_material.texture_filter = (
				BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			)
			if plinth_prefix == "pbr_sandstone":
				# Phase 22B: Headland's flared plinths sit under desaturated
				# weathered grey-buff sandstone walls, so match them instead of
				# glowing pale cream, with finer courses to suit the flare.
				# Phase 25B: match the weathered grey-buff sandstone towers
				# exactly (0.66, 0.65, 0.62) and open the courses to 0.50 so
				# the flared plinth reads as the same stone as the wall above.
				# Phase 26B: the towers' final tone is the cooler 0.58 grey-buff
				# at 0.52 course scale, so the plinth matches it seamlessly.
				# Phase 42D: the flat plinth uses the raw sandstone map, which
				# is still warm orange-tan — the old (0.58, 0.60, 0.60) tint
				# only dimmed it, leaving a hard orange-brown horizontal seam
				# under the pale Welsh tower. The ratio tint reproduces the
				# masonry shader's 48% desaturation + grey-buff cast, then
				# darkens for ground contact. Course scale stays identical
				# to the wall above so the ashlar courses run straight through.
				# Phase 43D: the tint dropped to (0.68, 0.72, 0.78) and the
				# relief to 1.25 so the flared drum plinth sits slightly
				# darker/damper than the grimy wall above — ground-contact
				# grounding with no pale horizontal band.
				_plinth_material.uv1_scale = Vector3(0.52, 0.52, 0.52)
				_plinth_material.normal_scale = 1.25
				_plinth_material.albedo_color = WELSH_SANDSTONE_RATIO_TINT
			else:
				_plinth_material.uv1_scale = Vector3(0.30, 0.30, 0.30)
				_plinth_material.albedo_color = Color(0.86, 0.86, 0.86)
		elif plinth_prefix == "":
			_bind_wall_stone(_plinth_material)
	if _chimney_material != null and _style_id == "baltic_brick":
		# Baltic red-brick flues: real brick bond instead of a flat rust tint.
		var brick_albedo: Variant = _textures.get("pbr_brick_albedo", null)
		if brick_albedo != null:
			_chimney_material.albedo_texture = brick_albedo
			_chimney_material.normal_texture = _textures.get("pbr_brick_normal", null)
			_chimney_material.roughness_texture = _textures.get(
				"pbr_brick_roughness", null
			)
			_chimney_material.normal_enabled = true
			_chimney_material.normal_scale = 0.80
			_chimney_material.ao_enabled = false
			_chimney_material.roughness = 1.0
			_chimney_material.uv1_scale = Vector3(0.38, 0.38, 0.38)
			_chimney_material.uv1_triplanar = true
			_chimney_material.uv1_world_triplanar = true
			_chimney_material.uv1_triplanar_sharpness = 12.0
			_chimney_material.texture_filter = (
				BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			)
			_chimney_material.albedo_color = Color(0.95, 0.92, 0.90)


## Phase 43D: carve a soft soot-age ambient occlusion into a cap material from an
## authored continuous-grain map (a dedicated AO map if present, otherwise the
## roughness map's dark pits/joints). Deliberately avoids the coursed-ashlar
## detail map: its mortar grid used to slice a dark "+" across every small cap.
func _bind_soot_ao(mat: StandardMaterial3D, fallback: Variant) -> bool:
	var ao_tex: Variant = _textures.get("pbr_limestone_ao", null)
	if ao_tex == null:
		ao_tex = fallback
	if ao_tex == null:
		return false
	mat.ao_texture = ao_tex
	mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.ao_light_affect = 0.55
	return true


## Phase 43D: Headland crenellation caps, coping trims and merlon bodies are cut
## from the same weathered Welsh sandstone as the curtain walls and towers. Bind
## the authored sandstone triple with the exact wall course scale so the
## skyline reads as one continuous grimed stone instead of a pale cap band.
func _bind_welsh_sandstone_caps() -> void:
	var albedo: Variant = _textures.get("pbr_sandstone_albedo", null)
	var normal: Variant = _textures.get("pbr_sandstone_normal", null)
	var rough: Variant = _textures.get("pbr_sandstone_roughness", null)
	for mat in [_limestone_material, _coping_material]:
		if mat == null:
			continue
		if albedo != null:
			mat.albedo_texture = albedo
		if normal != null:
			mat.normal_texture = normal
		if rough != null:
			mat.roughness_texture = rough
		mat.normal_enabled = normal != null
		mat.normal_scale = 1.35
		# The sandstone relief carries its own weather, no coursed-ashlar AO.
		mat.ao_enabled = false
		mat.roughness = 0.96
		mat.uv1_scale = Vector3(0.52, 0.52, 0.52)
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_triplanar_sharpness = 12.0
		mat.texture_filter = (
			BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		)
		mat.albedo_color = Color(0.72, 0.75, 0.80)


## Phase 23B: bind the authored Bohus granite triple to the dedicated curtain
## wall coping material. Compact 0.32 world-space triplanar scale keeps the
## speckled granite grain crisp on the broad 0.26 m cap tops instead of
## stretching one flat beige tone across the whole foreground wall.
func _configure_bohus_coping_material() -> void:
	if _bohus_coping_material == null:
		return
	var granite_albedo: Variant = _textures.get("pbr_granite_albedo", null)
	if granite_albedo == null:
		return
	_bohus_coping_material.albedo_texture = granite_albedo
	_bohus_coping_material.normal_texture = _textures.get("pbr_granite_normal", null)
	_bohus_coping_material.roughness_texture = _textures.get(
		"pbr_granite_roughness", null
	)
	_bohus_coping_material.normal_enabled = true
	_bohus_coping_material.normal_scale = 1.0
	_bohus_coping_material.ao_enabled = false
	_bohus_coping_material.roughness = 1.0
	_bohus_coping_material.uv1_triplanar = true
	_bohus_coping_material.uv1_world_triplanar = true
	_bohus_coping_material.uv1_triplanar_sharpness = 12.0
	_bohus_coping_material.uv1_scale = Vector3(0.32, 0.32, 0.32)
	_bohus_coping_material.texture_filter = (
		BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	)
	# Cool weathered Nordic granite so Bohus's wall-top copings and ledges
	# unify with the slate-granite masonry instead of glaring pale beige.
	_bohus_coping_material.albedo_color = Color(0.40, 0.44, 0.49)


## Phase 23B: the style-specific materials are dropped when `_style_id` changes,
## so rebuild the granite coping material on demand before the first coping
## segment is placed.
func _ensure_bohus_coping_material() -> void:
	if _bohus_coping_material == null:
		_bohus_coping_material = _make_material(Color(0.58, 0.60, 0.62), 1.0, 0.0)
	_configure_bohus_coping_material()


## Phase 47A: Baltic small dressed stonework (corner quoins, keep parapet caps,
## round-turret merlons and their coping caps). One shared material guarantees
## the whole foreground skyline shows the same soot-aged, chiselled grain, and
## idempotent reconfiguration lets `set_textures()` refresh live meshes without
## rebuilding the castle.
func _configure_baltic_soot_stone_material() -> void:
	if _baltic_soot_stone_material == null:
		return
	# Granite has distinct pits and mineral chips at the scale of a capstone.
	# Project the complete PBR set onto every world-space face, including
	# procedural cap meshes with no UV or tangent buffers.
	var family := "pbr_granite"
	if _textures.get(family + "_albedo") == null:
		family = "pbr_limestone"
	var albedo: Texture2D = _textures.get(family + "_albedo")
	var normal: Texture2D = _textures.get(family + "_normal")
	var rough: Texture2D = _textures.get(family + "_roughness")
	if albedo == null:
		albedo = _textures.get("cliff_detail")
		normal = _textures.get("cliff_normal")
	_baltic_soot_stone_material.albedo_texture = albedo
	_baltic_soot_stone_material.normal_texture = normal
	_baltic_soot_stone_material.roughness_texture = rough
	_baltic_soot_stone_material.normal_enabled = normal != null
	_baltic_soot_stone_material.normal_scale = 1.25
	_baltic_soot_stone_material.ao_enabled = false
	_baltic_soot_stone_material.uv1_scale = Vector3(1.65, 1.65, 1.65)
	_baltic_soot_stone_material.uv1_triplanar = true
	_baltic_soot_stone_material.uv1_world_triplanar = true
	_baltic_soot_stone_material.uv1_triplanar_sharpness = 12.0
	_baltic_soot_stone_material.texture_filter = (
		BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	)
	_baltic_soot_stone_material.albedo_color = Color(0.76, 0.74, 0.71)
	_baltic_soot_stone_material.roughness = 0.96
	_baltic_soot_stone_material.metallic_specular = 0.24


func _ensure_baltic_soot_stone_material() -> StandardMaterial3D:
	if _baltic_soot_stone_material == null:
		_baltic_soot_stone_material = _make_material(Color(0.76, 0.74, 0.71), 0.96, 0.0)
	_configure_baltic_soot_stone_material()
	return _baltic_soot_stone_material


## Site-matched weathered masonry for the curtain-wall buttress piers. Baltic
## brick, Headland sandstone and Bohus granite each bind their authored PBR
## triple so every pier reads as the same stone as the wall it braces instead of
## a pale limestone strip pasted onto the masonry.
func _ensure_buttress_material() -> void:
	var prefix := "pbr_limestone"
	var tint := Color(0.72, 0.70, 0.67)
	var map_scale := 0.34
	match _style_id:
		"baltic_brick":
			prefix = "pbr_brick"
			tint = Color(0.82, 0.78, 0.75)
			map_scale = 0.28
		"edwardian_welsh":
			prefix = "pbr_sandstone"
			# Match the weathered grey-buff sandstone curtain wall + plinth.
			tint = Color(0.58, 0.60, 0.60)
			map_scale = 0.52
		"nordic_granite":
			prefix = "pbr_granite"
			# Match the cool weathered Nordic slate-granite curtain wall.
			tint = Color(0.42, 0.46, 0.51)
			map_scale = 0.36
	if _buttress_material == null:
		_buttress_material = _make_material(tint, 0.94, 0.0)
	_buttress_material.albedo_color = tint
	_buttress_material.roughness = 1.0
	_buttress_material.metallic_specular = 0.26
	_buttress_material.ao_enabled = false
	_buttress_material.uv1_triplanar = true
	_buttress_material.uv1_world_triplanar = true
	_buttress_material.uv1_scale = Vector3(map_scale, map_scale, map_scale)
	_buttress_material.uv1_triplanar_sharpness = 12.0
	_buttress_material.texture_filter = (
		BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	)
	var albedo: Variant = _textures.get(prefix + "_albedo", null)
	if albedo == null:
		# Binaries may be absent on a bare checkout; the flat weathered tint
		# above still keeps the piers in the wall's colour family.
		_buttress_material.albedo_texture = null
		_buttress_material.normal_enabled = false
		return
	_buttress_material.albedo_texture = albedo
	_buttress_material.normal_texture = _textures.get(prefix + "_normal", null)
	_buttress_material.roughness_texture = _textures.get(prefix + "_roughness", null)
	_buttress_material.normal_enabled = true
	_buttress_material.normal_scale = 0.80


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
var _site_id: String = ""
var _shared_masonry_material: Material
var _terracotta_roof_material: Material
var _terracotta_cone_material: Material
var _trakai_brick_material: StandardMaterial3D
var _trakai_wood_material: StandardMaterial3D
var _pointed_arch_cache: Dictionary = {}


func rebuild(
	elements: Array,
	style_id: String,
	terrain_mesh: ArrayMesh = null,
	site_id: String = ""
) -> void:
	_clear()
	_site_id = site_id
	_ensure_materials()
	# Phase 13A: plinth and chimney materials are tinted per site, so rebuild
	# them whenever the active style changes.
	if style_id != _style_id:
		_style_id = style_id
		_plinth_material = null
		_chimney_material = null
		_bohus_coping_material = null
		_buttress_material = null
		_baltic_soot_stone_material = null
		# Phase 43D: the cap/plinth PBR binding is style-dependent (Welsh
		# sandstone caps vs Baltic soot limestone), and `set_textures()` runs
		# before this style update, so re-bind once the active style is known.
		_apply_pbr_textures()
	# A rebuild must preserve the active season: freshly ensured roof materials
	# start bare, so re-apply the snow/frost state before any caps are built.
	_apply_roof_season()

	var towers := _collect_towers(elements)
	var keeps := _collect_keeps(elements)

	var is_trakai := _site_id == "trakai_island"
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
	elif is_trakai:
		# Trakai Island Castle: steep terracotta clay-tile conical roofs on the
		# 3 round corner artillery towers, steep hipped terracotta roof + arched
		# portal on the square South Gatehouse, and a steep Gothic gabled
		# terracotta roof on the 33 m Ducal Donjon.
		for i in range(towers.size()):
			var apex := _add_trakai_tower_roof(towers[i], i)
			(towers[i] as Dictionary)["cap_apex"] = apex
		for i in range(keeps.size()):
			var apex := _add_trakai_donjon_roof(keeps[i], i, terrain_mesh)
			(keeps[i] as Dictionary)["cap_apex"] = apex
		_add_trakai_bridges()
	else:
		# Edwardian and Baltic drums are open-topped: without a cap the tower
		# would otherwise read as an empty, bottomless tube from above.
		for i in range(towers.size()):
			_add_tower_floor(towers[i], i)
		# Phase 28B: keep-core lays the square and D-shaped towers up to a bare
		# flat wall head, so unlike the round drums above they never receive a
		# crenellated parapet. Ring them so every Headland tower matches.
		_add_edwardian_shaped_tower_merlons(towers)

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

	# Phase 12C: dressed-stone flues also break the flat keep roofline.
	if style_id == "nordic_granite":
		for i in range(keeps.size()):
			_add_keep_chimney(keeps[i], i)

	# Warm practical lanterns at the gatehouse arch, keep entrances and the
	# tall inner towers: the Tiny-Glade evening read and the only light source
	# that survives after the sun goes down.
	_add_lanterns(elements)

	# Phase 4 visual leap: true 3D architectural silhouette detail. Recessed
	# arched windows and shutters, roof dormers and eaves corbels, sloped stone
	# buttresses, lived-in courtyard vignettes and the Bohus river jetty. All
	# presentation-only, deterministic, and hidden during the dollhouse cutaway.
	if not is_trakai:
		_add_architectural_windows(towers, keeps, elements)
		_add_roof_dormers(towers, style_id)
		_add_wall_buttresses(elements)
		_add_curtain_wall_coping(elements)
		_add_edwardian_wall_merlons(elements)
		_add_baltic_keep_dressing(keeps)
		_add_keep_plinths(keeps, style_id, terrain_mesh, elements)
		_add_courtyard_props(elements, towers, keeps, style_id, terrain_mesh)
		_add_wall_torches(elements, keeps)
		_add_heraldic_banners(elements, keeps, style_id)
		_add_weathering_decals(elements, towers)
	else:
		_add_trakai_gate_portal(towers)
		_add_trakai_curtain_roofs(elements)
		_add_trakai_windows(elements, keeps)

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


## Live visual season (Phase 8B). The copper and slate roof shaders carry a
## `snow_cover` uniform, so Winter buries every metal roof under deep snow and
## the other seasons strip it back to bare weathered sheet.
func set_season(season_name: String) -> void:
	var season := season_name.to_lower()
	if not season in ["summer", "autumn", "winter", "spring"]:
		season = "summer"
	_season = season
	_apply_roof_season()


func _apply_roof_season() -> void:
	var snow := 0.92 if _season == "winter" else 0.0
	for material in [
		_copper_material,
		_slate_material,
		_terracotta_roof_material,
		_terracotta_cone_material,
	]:
		if material is ShaderMaterial:
			(material as ShaderMaterial).set_shader_parameter("snow_cover", snow)
	# Phase 38C: the cistern freezes and thaws with the same season signal.
	_apply_cistern_season()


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
	# Authentic Bohus proportions (matching real *Fars Hatt*): shallow, crisp
	# straight-sloped conical copper/slate roofs (0.56 x radius on *Fars Hatt*,
	# 0.78 x radius on smaller drums) seated FLUSH inside a continuous stepped
	# weathered granite cornice collar — zero overhanging skirt.
	var dome := false
	var cap_height := maxf(radius * (0.56 if is_tallest else 0.78), 1.3)
	var overhang := -0.04
	var segments := 32 if is_tallest else 28
	var seat_y := top_y + 0.08
	var cap_radius := maxf(radius + overhang, 0.6)

	var root := Node3D.new()
	root.name = "TowerCap_%d" % index
	root.position = Vector3(centre.x, seat_y, centre.y)
	add_child(root)
	_roof_nodes.append(root)

	# Patinated sage-verdigris copper on *Fars Hatt* and main towers, dark slate
	# on occasional secondary drums.
	var material := _copper_material
	if not is_tallest and index % 4 == 3:
		material = _slate_material

	# Custom lathed shell: subtle vertical standing-seam ribs converging to apex.
	var shell := _build_ribbed_cap(cap_radius, cap_height, segments, dome)
	_add_mesh_instance(root, shell, material, Vector3.ZERO, "Cap", true)

	# Continuous twin-stepped weathered granite cornice collar crowning the top
	# of the drum (matching real *Fars Hatt*'s flush-seated stone cornice rim).
	var cornice_mat: Material = _coping_material if _coping_material != null else _stone_material
	var cornice_lower := CylinderMesh.new()
	cornice_lower.top_radius = radius + 0.14
	cornice_lower.bottom_radius = radius + 0.06
	cornice_lower.height = 0.24
	cornice_lower.radial_segments = segments
	cornice_lower.rings = 1
	_add_mesh_instance(
		root, cornice_lower, cornice_mat, Vector3(0.0, -0.22, 0.0), "CorniceLower", true
	)
	var cornice_upper := CylinderMesh.new()
	cornice_upper.top_radius = radius + 0.18
	cornice_upper.bottom_radius = radius + 0.16
	cornice_upper.height = 0.15
	cornice_upper.radial_segments = segments
	cornice_upper.rings = 1
	_add_mesh_instance(
		root, cornice_upper, cornice_mat, Vector3(0.0, -0.03, 0.0), "CorniceUpper", true
	)
	# Thin flush dark copper flashing band where the roof meets the stone cornice.
	var fascia := CylinderMesh.new()
	fascia.top_radius = cap_radius + 0.02
	fascia.bottom_radius = cap_radius + 0.03
	fascia.height = 0.09
	fascia.radial_segments = segments
	fascia.rings = 1
	_add_mesh_instance(
		root, fascia, _copper_trim_material, Vector3(0.0, 0.02, 0.0), "EavesFascia", true
	)

	# Restrained weathered-copper apex finial (no oversized gold lollipop orbs).
	var finial_material := _copper_trim_material
	var spike_height := 0.72 if is_tallest else 0.56
	var orb_radius := 0.075 if is_tallest else 0.060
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
	var plan := str(tower.get("plan", "round"))
	# Phase 13A: keep-core already builds native battlements and a flat wall
	# head for D-shaped and square towers. Adding a circular WallWalk disc and
	# a circular ring of merlons made them overhang the flat rear gorge wall
	# (the D-shaped tower) and cut across square corners. Only round drums get
	# the circular mural gallery + crenellation ring.
	if plan == "d_shaped" or plan == "square":
		return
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
	# Phase 47A: Baltic drums use the dedicated soot-aged dressed-stone material
	# and seat their merlons/caps 2-6 cm into the top course, so the foreground
	# ring reads as tightly jointed hand-dressed stone instead of jumbled smooth
	# tan cardboard cubes.
	var baltic := _style_id == "baltic_brick"
	var merlon_material: Material = _limestone_material
	var cap_material: Material = _coping_material
	if baltic:
		merlon_material = _ensure_baltic_soot_stone_material()
		cap_material = merlon_material
	var seat_sink := 0.06 if baltic else 0.0
	var merlon_count := 8 + (index % 3)
	var merlon_size := Vector3(0.9, 0.85, 0.65)
	var merlon := BoxMesh.new()
	merlon.size = merlon_size
	var rim_radius := maxf(
		radius - merlon_size.z * 0.5 - (0.015 if baltic else 0.0), 0.5
	)
	for i in range(merlon_count):
		var angle := TAU * float(i) / float(merlon_count)
		var position := Vector3(
			cos(angle) * rim_radius,
			1.1 + merlon_size.y * 0.5 - seat_sink,
			sin(angle) * rim_radius
		)
		var merlon_instance := _add_mesh_instance(
			root,
			merlon,
			merlon_material,
			position,
			"Merlon_%d" % i,
			true
		)
		# Long face tangent to the drum, depth radial across the wall head.
		merlon_instance.rotation.y = -(angle + PI * 0.5)
		_add_battlement_cap(
			root, merlon_instance, merlon_size, i, cap_material, baltic
		)


## Phase 14A: a thin projecting stone coping cap on top of each merlon. Without
## it the foreground crenellation ring read as a row of bare boxes; the proud
## coping course gives every merlon a carved medieval battlement silhouette.
func _add_battlement_cap(
	root: Node3D,
	merlon: MeshInstance3D,
	merlon_size: Vector3,
	index: int,
	cap_material: Material = null,
	tight: bool = false
) -> void:
	# Phase 47A: Baltic caps use a tighter 0.055 m overhang and bed 2 cm into the
	# merlon head so the crenellation reads as one seated dressed stone, never a
	# loose tan slab floating on a smooth cube.
	var overhang := 0.055 if tight else 0.08
	var cap_thickness := 0.10 if tight else 0.08
	var cap := BoxMesh.new()
	cap.size = Vector3(
		merlon_size.x + overhang, cap_thickness, merlon_size.z + overhang
	)
	var material: Material = _coping_material if cap_material == null else cap_material
	var cap_instance := _add_mesh_instance(
		root,
		cap,
		material,
		merlon.position
		+ Vector3(
			0.0, merlon_size.y * 0.5 + cap_thickness * 0.5 - (0.02 if tight else 0.0), 0.0
		),
		"MerlonCap_%d" % index,
		true
	)
	cap_instance.rotation.y = merlon.rotation.y


## Phase 28B: keep-core's `layout_shaped_tower()` stops a square or D-shaped
## tower at its top course and never builds the crenellated parapet that the
## round drums get from `_add_tower_floor()`, so the Headland's D-shaped tower
## read as an unfinished flat-topped slab beside its battlemented neighbours.
## Ring every shaped tower with the same dressed-limestone merlon used on the
## round drums. Strictly gated to the Edwardian showcase: Baltic keeps carry
## hipped slate roofs and Bohus drums get copper cones/domes instead.
func _add_edwardian_shaped_tower_merlons(towers: Array) -> void:
	if _style_id != "edwardian_welsh":
		return
	var merlon_material: Material = _limestone_material
	if merlon_material == null:
		merlon_material = _plinth_material
	if merlon_material == null:
		return
	# Identical merlon proportions to `_add_tower_floor()` so both tower families
	# read as one continuous battlemented set.
	var merlon_size := Vector3(0.9, 0.85, 0.65)
	var merlon_mesh := BoxMesh.new()
	merlon_mesh.size = merlon_size
	for index in range(towers.size()):
		var tower: Dictionary = towers[index]
		var plan := str(tower.get("plan", "round"))
		if plan != "square" and plan != "d_shaped":
			continue
		var radius := maxf(float(tower["radius"]), 1.2)
		var batter := maxf(float(tower.get("batter", 0.0)), 0.0)
		# keep-core tapers the head in by half the batter over the full height,
		# so the parapet ring must follow the narrowed top course, not the
		# flared base, or the merlons would float proud in mid-air.
		var top_radius := maxf(radius - batter * 0.5, 0.6)
		var thickness := maxf(float(tower.get("thickness", 1.3)), 0.4)
		var seats := _shaped_parapet_merlon_seats(plan, top_radius, thickness)
		if seats.is_empty():
			continue
		var centre: Vector2 = tower["centre"]
		var top_y := float(tower["base_y"]) + maxf(float(tower["height"]), 2.0)
		var root := Node3D.new()
		root.name = "ShapedMerlons_%d" % index
		root.position = Vector3(centre.x, top_y, centre.y)
		# Local +X is the tower's plan +U axis, exactly as keep-core rotates it.
		root.rotation.y = -deg_to_rad(float(tower.get("orientation_deg", 0.0)))
		add_child(root)
		_roof_nodes.append(root)
		# Seat each merlon 0.06 m into the top course: no light seam along the
		# parapet base and no shadow slit that reads as a floating box.
		var seat_y := merlon_size.y * 0.5 - 0.06
		var merlon_index := 0
		for seat in seats:
			var seat_pos: Vector2 = seat["position"]
			var outward: Vector2 = seat["outward"]
			# The box's long +X face runs tangent to the wall head while its
			# 0.65 m depth is pulled in so the outer face stays flush.
			var tangent := Vector2(-outward.y, outward.x)
			var position := Vector3(
				seat_pos.x - outward.x * merlon_size.z * 0.5,
				seat_y,
				seat_pos.y - outward.y * merlon_size.z * 0.5
			)
			var merlon := _add_mesh_instance(
				root,
				merlon_mesh,
				merlon_material,
				position,
				"Merlon_%d" % merlon_index,
				false
			)
			merlon.rotation.y = atan2(-tangent.y, tangent.x)
			merlon_index += 1


## Perimeter merlon seats for a shaped tower head in its own local (u, v)
## frame. Each entry is a point on the outer parapet line plus an outward
## normal; the caller pulls the merlon body in by half its depth.
func _shaped_parapet_merlon_seats(
	plan: String, radius: float, thickness: float
) -> Array:
	var seats: Array = []
	# The same ~2.2 m rhythm as the round drums' 8-10 merlon ring, so the
	# shaped towers read at the same crenellation pitch as the drums and walls.
	var spacing := 2.2
	if plan == "square":
		# keep-core's square footprint is [-r, r] squared (radius = half side).
		var half := radius
		var usable := half * 2.0 - 1.10
		if usable < 0.9:
			return seats
		var count := maxi(1, int(ceil(usable / spacing)))
		# Walk the four outer edges counter-clockwise, each with its own outward
		# normal, so every merlon sits square on its face.
		var edges := [
			[Vector2(-half, -half), Vector2(half, -half), Vector2(0.0, -1.0)],
			[Vector2(half, -half), Vector2(half, half), Vector2(1.0, 0.0)],
			[Vector2(half, half), Vector2(-half, half), Vector2(0.0, 1.0)],
			[Vector2(-half, half), Vector2(-half, -half), Vector2(-1.0, 0.0)],
		]
		for edge in edges:
			var start: Vector2 = edge[0]
			var end: Vector2 = edge[1]
			var outward: Vector2 = edge[2]
			var dir := (end - start).normalized()
			if dir.length_squared() < 1e-6:
				continue
			var from := start + dir * 0.55
			for i in range(count):
				var t := (float(i) + 0.5) / float(count)
				seats.append({
					"position": from + dir * usable * t,
					"outward": outward,
				})
		return seats
	# D-shaped: the semicircular front spans u >= 0 and the flat gorge wall
	# closes u in [-thickness, 0] across v in [-r, r] (see keep-core).
	var arc_count := maxi(3, int(ceil(PI * radius / spacing)))
	for i in range(arc_count):
		var angle := -PI * 0.5 + (float(i) + 0.5) * PI / float(arc_count)
		seats.append({
			"position": Vector2(cos(angle), sin(angle)) * radius,
			"outward": Vector2(cos(angle), sin(angle)),
		})
	var rear_span := radius * 2.0 - 1.10
	if rear_span > 0.4:
		var rear_count := maxi(1, int(ceil(rear_span / spacing)))
		var rear_u := -maxf(thickness, 0.4)
		for i in range(rear_count):
			var t := (float(i) + 0.5) / float(rear_count)
			seats.append({
				"position": Vector2(rear_u, -radius + 0.55 + rear_span * t),
				"outward": Vector2(-1.0, 0.0),
			})
	return seats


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
	# Use the dielectric sky-reflection split (`trakai_lake`) so even sunken
	# inside the shadowed granite coping walls, Konsten reads as clear, deep
	# Nordic slate-blue rainwater reflecting the sky instead of a black void.
	water_material.set_shader_parameter("trakai_lake", true)
	water_material.set_shader_parameter("summer_water", true)
	water_material.set_shader_parameter("shallow_color", Color(0.12, 0.28, 0.36))
	water_material.set_shader_parameter("deep_color", Color(0.05, 0.14, 0.22))
	water_material.set_shader_parameter("ripple_strength", 0.28)
	water_material.set_shader_parameter("secondary_ripple_strength", 0.16)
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
	water_material.set_shader_parameter("sky_color", Color(0.68, 0.78, 0.88))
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
	# Phase 38C: remember the live sheet and its water material so a season
	# change can freeze or thaw it without touching the basin geometry.
	_cistern_surface = surface
	_cistern_water_mat = water_material

	# Substantial weathered granite coping: a 0.75 m wide kerb all round the
	# basin whose outer foundation skirt extends 4.5 m down into the sloping
	# crag so no downhill corner can ever float above the grass.
	_ensure_bohus_coping_material()
	var basin_wall_material: Material = (
		_shared_masonry_material
		if _shared_masonry_material != null
		else (_bohus_coping_material if _bohus_coping_material != null else _coping_material)
	)
	var rim := 0.75
	var kerb_height := rim_height + seat_lift + 4.5
	var kerb_centre_y := rim_height - kerb_height * 0.5
	var long_kerb := BoxMesh.new()
	long_kerb.size = Vector3(size.x + rim * 2.0, kerb_height, rim)
	var short_kerb := BoxMesh.new()
	short_kerb.size = Vector3(rim, kerb_height, size.y)
	var half_y := size.y * 0.5 + rim * 0.5
	var half_x := size.x * 0.5 + rim * 0.5
	_add_mesh_instance(
		root, long_kerb, basin_wall_material, Vector3(0.0, kerb_centre_y, -half_y), "CopingN", true
	)
	_add_mesh_instance(
		root, long_kerb, basin_wall_material, Vector3(0.0, kerb_centre_y, half_y), "CopingS", true
	)
	_add_mesh_instance(
		root, short_kerb, basin_wall_material, Vector3(-half_x, kerb_centre_y, 0.0), "CopingW", true
	)
	_add_mesh_instance(
		root, short_kerb, basin_wall_material, Vector3(half_x, kerb_centre_y, 0.0), "CopingE", true
	)

	# Real basin walls, not a floating rim: four deep inner faces rise to
	# the coping top and sink well below the water line, so stone encloses the
	# water on all four sides and the surface visibly sits down inside the tank.
	var wall_depth := 4.5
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
		root, long_wall, basin_wall_material, Vector3(0.0, wall_y, -inner_z), "BasinWallN", true
	)
	_add_mesh_instance(
		root, long_wall, basin_wall_material, Vector3(0.0, wall_y, inner_z), "BasinWallS", true
	)
	_add_mesh_instance(
		root, short_wall, basin_wall_material, Vector3(-inner_x, wall_y, 0.0), "BasinWallW", true
	)
	_add_mesh_instance(
		root, short_wall, basin_wall_material, Vector3(inner_x, wall_y, 0.0), "BasinWallE", true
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

	# A fresh basin must adopt the active season immediately: Winter builds the
	# cistern already frozen instead of flashing an open blue sheet first.
	_apply_cistern_season()


## Phase 38C: freeze the *Konsten* cistern in Winter. The open summer-blue
## sheet was the brightest patch in a deep snow diorama, so Winter swaps it for
## matte Nordic blue-grey ice dusted with snow, while every other season
## restores the deep calm rainwater palette authored above.
func _apply_cistern_season() -> void:
	if _cistern_surface == null or not is_instance_valid(_cistern_surface):
		return
	if _cistern_water_mat == null:
		return
	if _season == "winter":
		if _cistern_ice_mat == null:
			_cistern_ice_mat = StandardMaterial3D.new()
			_cistern_ice_mat.albedo_color = Color(0.68, 0.75, 0.82)
			_cistern_ice_mat.roughness = 0.78
			_cistern_ice_mat.metallic = 0.0
			# Barely any specular sheen: snow-dusted ice is a soft diffuse lid,
			# not a mirror, so it can never out-glint the winter sky.
			_cistern_ice_mat.metallic_specular = 0.16
		_cistern_surface.material_override = _cistern_ice_mat
	else:
		_cistern_surface.material_override = _cistern_water_mat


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
	# Phase 45A: dark lead ridge roll plus weathered oak eaves fascia so the
	# roof-to-wall junction reads as genuinely constructed, not a naked wedge.
	_add_roof_ridge_and_fascia(root, outer_w, outer_d, roof_height)
	return root.position.y + roof_height


## Phase 45A: ridge roll and eaves fascia shared by hipped keep/great-hall
## roofs. The octagonal lead roll caps the peak along the long ridge axis and
## the four dark-oak fascia strips hold a 0.18 m eaves overhang line.
func _add_roof_ridge_and_fascia(
	root: Node3D, width: float, depth: float, roof_height: float
) -> void:
	var long_x := width >= depth
	var roll_length := absf(width - depth) + 0.60
	var roll := CylinderMesh.new()
	roll.top_radius = 0.115
	roll.bottom_radius = 0.115
	roll.height = roll_length
	roll.radial_segments = 8
	roll.rings = 1
	var roll_node := _add_mesh_instance(
		root,
		roll,
		_ridge_lead_material,
		Vector3(0.0, roof_height - 0.015, 0.0),
		"RidgeRoll",
		true
	)
	if not long_x:
		roll_node.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	# Ridge end stops close the roll against the hips.
	for side in [-1.0, 1.0]:
		var stop := BoxMesh.new()
		stop.size = Vector3(0.30, 0.20, 0.30)
		var stop_pos := Vector3(
			side * (roll_length * 0.5 - 0.10), roof_height - 0.06, 0.0
		)
		if not long_x:
			stop_pos = Vector3(0.0, roof_height - 0.06, side * (roll_length * 0.5 - 0.10))
		_add_mesh_instance(root, stop, _ridge_lead_material, stop_pos, "RidgeStop", true)

	# Weathered dark-oak bargeboard fascia along all four eaves, projecting a
	# subtle 0.18 m past the roof edge.
	var fascia_long := BoxMesh.new()
	fascia_long.size = Vector3(width + 0.36, 0.22, 0.11)
	_add_mesh_instance(
		root, fascia_long, _timber_dark_material,
		Vector3(0.0, -0.05, depth * 0.5 + 0.095), "Bargeboard", true
	)
	_add_mesh_instance(
		root, fascia_long, _timber_dark_material,
		Vector3(0.0, -0.05, -depth * 0.5 - 0.095), "Bargeboard", true
	)
	var fascia_short := BoxMesh.new()
	fascia_short.size = Vector3(0.11, 0.22, depth + 0.36)
	_add_mesh_instance(
		root, fascia_short, _timber_dark_material,
		Vector3(width * 0.5 + 0.095, -0.05, 0.0), "Bargeboard", true
	)
	_add_mesh_instance(
		root, fascia_short, _timber_dark_material,
		Vector3(-width * 0.5 - 0.095, -0.05, 0.0), "Bargeboard", true
	)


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
		# Single continuous base-to-apex cone segment: zero horizontal UV step
		# seams across conical clay-tile or standing-seam copper roofs.
		profile = [
			Vector2(1.0, 0.0),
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
			var u0 := float(segment) / float(segments)
			var u1 := float(segment + 1) / float(segments)
			var v_low := 1.0 - p0.y
			var v_high := 1.0 - p1.y
			if r1 <= 1e-4:
				var apex := Vector3(0.0, y1, 0.0)
				var color_apex := _rib_vertex_color(rib_tint, 1.0)
				st.set_uv(Vector2(u0, v_low)); st.set_color(color_low); st.set_normal(n00); st.add_vertex(v00)
				st.set_uv(Vector2(u1, v_low)); st.set_color(color_low); st.set_normal(n01); st.add_vertex(v01)
				st.set_uv(Vector2((u0 + u1) * 0.5, 0.0)); st.set_color(color_apex); st.set_normal(Vector3.UP); st.add_vertex(apex)
			else:
				var n10 := _cap_vertex_normal(
					profile, ring + 1, a0, base_radius, height, dome
				)
				var n11 := _cap_vertex_normal(
					profile, ring + 1, a1, base_radius, height, dome
				)
				var v10 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
				var v11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
				st.set_uv(Vector2(u0, v_low)); st.set_color(color_low); st.set_normal(n00); st.add_vertex(v00)
				st.set_uv(Vector2(u1, v_low)); st.set_color(color_low); st.set_normal(n01); st.add_vertex(v01)
				st.set_uv(Vector2(u1, v_high)); st.set_color(color_high); st.set_normal(n11); st.add_vertex(v11)
				st.set_uv(Vector2(u0, v_low)); st.set_color(color_low); st.set_normal(n00); st.add_vertex(v00)
				st.set_uv(Vector2(u1, v_high)); st.set_color(color_high); st.set_normal(n11); st.add_vertex(v11)
				st.set_uv(Vector2(u0, v_high)); st.set_color(color_high); st.set_normal(n10); st.add_vertex(v10)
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


## Meter-scaled planar UV for a flat masonry face, projected down the dominant
## axis of its normal. Without this a hand-built ArrayMesh (buttresses, plinths,
## roof shells, rowboat hull) carries no TEX_UV at all, so a normal-mapped
## StandardMaterial3D renders diagonal smeared streaks across the face.
func _solid_face_uv(v: Vector3, normal: Vector3) -> Vector2:
	var ax := absf(normal.x)
	var ay := absf(normal.y)
	var az := absf(normal.z)
	if ay >= ax and ay >= az:
		return Vector2(v.x, v.z) * 0.5
	if ax >= az:
		return Vector2(v.z, v.y) * 0.5
	return Vector2(v.x, v.y) * 0.5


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
	st.set_uv(_solid_face_uv(a, normal))
	st.add_vertex(a)
	st.set_color(cb)
	st.set_normal(normal)
	st.set_uv(_solid_face_uv(b, normal))
	st.add_vertex(b)
	st.set_color(cc)
	st.set_normal(normal)
	st.set_uv(_solid_face_uv(c, normal))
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
	st.generate_tangents()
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
	st.generate_tangents()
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


## Emit a planar quad with an explicit flat face normal. Hand-built masonry
## wedges (buttresses) use this so every face keeps a crisp faceted normal and
## real UVs instead of the approximate centroid normal `_add_solid_quad`
## derives from an interior point.
func _add_flat_quad(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3
) -> void:
	_add_outward_tri(st, a, b, c, normal, Color.WHITE)
	_add_outward_tri(st, a, c, d, normal, Color.WHITE)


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
		mast_height = 2.5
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
	mast.top_radius = 0.075
	mast.bottom_radius = 0.105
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
	var flag_texture: Texture2D = null
	# Phase 20A: every heraldic site flies its own crisp painted cloth instead
	# of a generic banded pennant. `nordic_granite` keeps the 1771 Swedish flag;
	# the Edwardian and Baltic sites get their own period heraldry.
	match style_id:
		"nordic_granite":
			flag_texture = _make_swedish_flag_texture()
		"edwardian_welsh":
			flag_texture = _make_edwardian_flag_texture()
		"baltic_brick":
			flag_texture = (
				_make_trakai_flag_texture()
				if _site_id == "trakai_island"
				else _make_baltic_flag_texture()
			)
	if flag_texture != null:
		var flag_material := StandardMaterial3D.new()
		flag_material.albedo_texture = flag_texture
		# White albedo so the painted heraldry is never muddied by a site tint.
		flag_material.albedo_color = Color.WHITE
		flag_material.vertex_color_use_as_albedo = false
		flag_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		flag_material.roughness = 0.84
		flag_material.metallic = 0.0
		# Phase 25B: emission pushed the crimson and gold emissive terms into
		# AgX's highlight desaturation, bleaching the quartering to pastel
		# pink/cream. The painted texture's deep crimson and royal gold are
		# saturated enough on their own, so fly the cloth unlit.
		# Phase 26B: a whisper of self-illumination (0.07, far below AgX
		# pastel blow-out) keeps shaded cloth vivid crimson/royal gold instead
		# of dropping to dark maroon-brown.
		if style_id == "edwardian_welsh" or _site_id == "trakai_island":
			flag_material.emission_enabled = true
			flag_material.emission_texture = flag_texture
			flag_material.emission_energy_multiplier = 0.07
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


## Phase 20A: crisp medieval quartering for the Edwardian Headland — crimson
## and royal gold in four flat quadrants inside a dark border trim. No blurry
## purple-to-orange gradient anywhere; every pixel stays a clean heraldic hue.
func _make_edwardian_flag_texture() -> ImageTexture:
	var width := 32
	var height := 20
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in range(height):
		for x in range(width):
			var top := y * 2 < height
			var left := x * 2 < width
			var color := EDWARDIAN_CRIMSON if top == left else EDWARDIAN_GOLD
			if x == 0 or y == 0 or x == width - 1 or y == height - 1:
				color = EDWARDIAN_TRIM
			image.set_pixel(x, y, _weave_flag_pixel(color, x, y))
	return ImageTexture.create_from_image(image)


## Grand Duchy of Lithuania / Trakai banner: deep royal crimson field with the
## gold Columns of Gediminas (Gediminaičių stulpai) emblem.
func _make_trakai_flag_texture() -> ImageTexture:
	var width := 32
	var height := 20
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	var crimson := Color(0.58, 0.08, 0.09)
	var gold := Color(0.88, 0.72, 0.24)
	for y in range(height):
		for x in range(width):
			var border := x == 0 or x == width - 1 or y == 0 or y == height - 1
			var is_emblem := false
			# Stylized Columns of Gediminas centered at x=15..16, y=4..15
			if y == 15 and x >= 9 and x <= 22:
				is_emblem = true
			elif (x == 9 or x == 22) and y >= 7 and y <= 15:
				is_emblem = true
			elif y == 11 and ((x >= 9 and x <= 13) or (x >= 18 and x <= 22)):
				is_emblem = true
			elif (x == 13 or x == 18) and y >= 7 and y <= 11:
				is_emblem = true
			elif y == 7 and x >= 13 and x <= 18:
				is_emblem = true
			elif (x == 15 or x == 16) and y >= 4 and y <= 7:
				is_emblem = true
			var base_col := gold if (is_emblem or border) else crimson
			image.set_pixel(x, y, _weave_flag_pixel(base_col, x, y))
	var tex := ImageTexture.create_from_image(image)
	return tex


## Phase 20A: Baltic brick-era banner — a cream field with a bold crimson
## Nordic/Teutonic cross and a thin gold fimbriation tracing the cross arms.
func _make_baltic_flag_texture() -> ImageTexture:
	var width := 32
	var height := 20
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(BALTIC_CREAM)
	var cross_x := int(round(float(width) * 0.32))
	var cross_w := 5
	var bar_y := int(round(float(height) * 0.5))
	var bar_h := 4
	var arm_half := floori(float(cross_w) * 0.5)
	var bar_half := floori(float(bar_h) * 0.5)
	var vertical_left := cross_x - arm_half
	var vertical_right := vertical_left + cross_w
	var bar_top := bar_y - bar_half
	var bar_bottom := bar_top + bar_h
	for y in range(height):
		for x in range(width):
			var vertical := x >= vertical_left and x < vertical_right
			var horizontal := y >= bar_top and y < bar_bottom
			if vertical or horizontal:
				image.set_pixel(x, y, _weave_flag_pixel(BALTIC_CRIMSON, x, y))
				continue
			# One-pixel gold fimbriation hugging the crimson cross.
			var touches_cross := (
				(x > 0 and x - 1 >= vertical_left and x - 1 < vertical_right)
				or (x + 1 < width and x + 1 >= vertical_left and x + 1 < vertical_right)
				or (y > 0 and y - 1 >= bar_top and y - 1 < bar_bottom)
				or (y + 1 < height and y + 1 >= bar_top and y + 1 < bar_bottom)
			)
			if touches_cross:
				image.set_pixel(x, y, _weave_flag_pixel(BALTIC_FIMBRIATION, x, y))
			else:
				image.set_pixel(x, y, _weave_flag_pixel(BALTIC_CREAM, x, y))
	return ImageTexture.create_from_image(image)


## Faint plain-weave modulation shared by the painted banners: alternating
## warp/weft threads keep the flat pixels reading as cloth at banner scale
## without softening the crisp heraldic edges.
func _weave_flag_pixel(color: Color, x: int, y: int) -> Color:
	var shade := 1.0
	shade += 0.035 if (x % 2) == 0 else -0.035
	shade += 0.025 if (y % 2) == 0 else -0.025
	return Color(
		clampf(color.r * shade, 0.0, 1.0),
		clampf(color.g * shade, 0.0, 1.0),
		clampf(color.b * shade, 0.0, 1.0),
		color.a
	)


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
	_add_chimney_stack(chimney_position, yaw, "Range")


## Phase 13A: warm site-matched flue stone. The old shared pale `_stone_material`
## made the Baltic chimney read as a grey slab against the red-brick keep.
func _ensure_chimney_material() -> void:
	if _chimney_material != null:
		return
	match _style_id:
		"baltic_brick":
			# Weathered warm red-brown brick flue.
			_chimney_material = _make_material(Color(0.50, 0.26, 0.19), 0.88, 0.0)
		"edwardian_welsh":
			# Warm weathered Welsh sandstone, matching the keep plinths.
			_chimney_material = _make_material(Color(0.56, 0.51, 0.42), 0.92, 0.0)
			_chimney_material.metallic_specular = 0.28
		"nordic_granite":
			# Cool Bohus granite flue.
			_chimney_material = _make_material(Color(0.42, 0.44, 0.46), 0.92, 0.0)
		_:
			_chimney_material = _make_material(STONE, 0.95, 0.0)
	_apply_stone_textures()


## One dressed-stone flue: a tapering square shaft, a stepped corbelled crown
## and a terracotta chimney pot. Phase 12C breaks the flat domestic roofline
## with a real medieval silhouette instead of a bare box stack.
func _add_chimney_stack(position: Vector3, yaw: float, tag: String) -> void:
	_ensure_chimney_material()
	var root := Node3D.new()
	root.name = "Chimney_%s_%d" % [tag, _chimney_nodes.size()]
	root.position = position
	root.rotation.y = yaw
	add_child(root)
	_chimney_nodes.append(root)

	# Tapered shaft in two stone courses: broad at the roof, narrower at the
	# crown, so the stack reads as drawn masonry rather than a straight pipe.
	var lower := BoxMesh.new()
	lower.size = Vector3(0.68, 1.55, 0.68)
	_add_mesh_instance(root, lower, _chimney_material, Vector3(0.0, 0.775, 0.0), "ShaftBase", true)
	var upper := BoxMesh.new()
	upper.size = Vector3(0.54, 0.98, 0.54)
	_add_mesh_instance(root, upper, _chimney_material, Vector3(0.0, 2.02, 0.0), "ShaftUpper", true)
	# Stepped corbelled crown: one projecting course, then the coping slab.
	var corbel := BoxMesh.new()
	corbel.size = Vector3(0.74, 0.14, 0.74)
	_add_mesh_instance(root, corbel, _coping_material, Vector3(0.0, 2.56, 0.0), "Corbel", true)
	var crown := BoxMesh.new()
	crown.size = Vector3(0.86, 0.13, 0.86)
	_add_mesh_instance(root, crown, _coping_material, Vector3(0.0, 2.69, 0.0), "Crown", true)
	# Terracotta pot: the warm red accent that makes the flue legible against
	# slate and sky.
	var pot := CylinderMesh.new()
	pot.top_radius = 0.15
	pot.bottom_radius = 0.22
	pot.height = 0.40
	pot.radial_segments = 10
	pot.rings = 1
	_add_mesh_instance(root, pot, _terracotta_material, Vector3(0.0, 2.95, 0.0), "Pot", true)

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
			"origin": Vector3(0.0, 3.18, 0.0),
			"phase": float(puff_index) * 0.25 + float(_chimney_nodes.size()) * 0.13,
			"speed": 0.16 + float(puff_index) * 0.012,
			"travel": 2.1,
			"scale": 0.55 + float(puff_index) * 0.07,
		})


## A second chimney stack on the keep roof, seated just off the ridge so it
## rises cleanly above the slate and never looks socketed into the apex.
func _add_keep_chimney(keep: Dictionary, index: int) -> void:
	var apex := float(keep.get("cap_apex", 0.0))
	if apex <= 0.0:
		return
	var centre: Vector2 = keep.get("centre", Vector2.ZERO)
	var yaw := float(keep.get("yaw", 0.0))
	# Local offset from the ridge, rotated into world space with the keep.
	var local := Vector2(1.05, 0.40 if index % 2 == 0 else -0.40)
	var world := local.rotated(-yaw)
	var position := Vector3(
		centre.x + world.x,
		apex - 1.35,
		centre.y + world.y
	)
	_add_chimney_stack(position, yaw, "Keep")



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
# Wrought-iron torches & heraldic wall banners (Phase 12C)
# ---------------------------------------------------------------------------

## Warm wrought-iron wall torches flanking the gatehouse portal and courtyard
## doorways. The flame is an emissive `_window_lit_material` tip only: no extra
## OmniLight3D per torch, so a torch-heavy ward keeps its frame budget while
## AgX bloom still picks up the amber glow. Cutaway-hidden via `_detail_nodes`.
func _add_wall_torches(elements: Array, keeps: Array) -> void:
	var centroid := Vector2.ZERO
	var anchors := 0
	for element in elements:
		if not (element is Dictionary):
			continue
		var kind := str((element as Dictionary).get("kind", ""))
		if kind != "tower" and kind != "round_tower" and kind != "keep":
			continue
		var centre: Variant = _element_centre(element as Dictionary)
		if centre is Vector2:
			centroid += centre as Vector2
			anchors += 1
	if anchors == 0:
		return
	centroid /= float(anchors)

	var index := 0
	# Gatehouse flank drums are exported as bare tower footprints (no `plan`
	# key). Pair them and face one torch from each drum toward the passage arch.
	var gate_drums: Array = []
	for element in elements:
		if not (element is Dictionary):
			continue
		var entry: Dictionary = element
		if str(entry.get("kind", "")) != "tower":
			continue
		if entry.has("plan"):
			continue
		var centre: Variant = _element_centre(entry)
		if centre is Vector2:
			gate_drums.append(entry)
	var gi := 0
	while gi + 1 < gate_drums.size():
		var a: Dictionary = gate_drums[gi]
		var b: Dictionary = gate_drums[gi + 1]
		var ca: Variant = _element_centre(a)
		var cb: Variant = _element_centre(b)
		if not (ca is Vector2) or not (cb is Vector2):
			gi += 2
			continue
		var midpoint := ((ca as Vector2) + (cb as Vector2)) * 0.5
		for drum: Dictionary in [a, b]:
			var dc: Vector2 = _element_centre(drum)
			var to_arch := midpoint - dc
			if to_arch.length_squared() < 1e-4:
				continue
			to_arch = to_arch.normalized()
			var radius := maxf(float(drum.get("radius", 1.0)), 0.8)
			var base_y := float(drum.get("base_y", 0.0))
			var point := dc + to_arch * (radius + 0.07)
			_add_wall_torch(
				Vector3(point.x, base_y + 2.35, point.y), to_arch, index
			)
			index += 1
		gi += 2

	# Courtyard doorways: two torches flanking the ward-facing keep entrance.
	for keep in keeps:
		var centre: Vector2 = keep.get("centre", Vector2.ZERO)
		var inward := centroid - centre
		if inward.length_squared() < 1e-4:
			inward = Vector2(0.0, 1.0)
		inward = inward.normalized()
		var half_w := maxf(float(keep.get("width", 12.0)), 1.0) * 0.5
		var half_d := maxf(float(keep.get("depth", 10.0)), 1.0) * 0.5
		var yaw := float(keep.get("yaw", 0.0))
		var local := inward.rotated(-yaw)
		var face_t := minf(
			half_w / maxf(absf(local.x), 0.001),
			half_d / maxf(absf(local.y), 0.001)
		)
		var face := centre + inward * face_t
		var lateral := Vector2(-inward.y, inward.x)
		var base_y := float(keep.get("base_y", 0.0))
		for side: float in [-1.0, 1.0]:
			var point := face + lateral * (0.95 * side)
			_add_wall_torch(
				Vector3(point.x, base_y + 2.45, point.y), inward, index
			)
			index += 1


## One hand-forged wall torch. Local +Z is the outward wall normal; the bracket
## hugs the masonry, the cup projects on an iron arm, and the flame is pure
## emissive geometry (no light node).
func _add_wall_torch(position: Vector3, outward: Vector2, index: int) -> void:
	var root := Node3D.new()
	root.name = "WallTorch_%d" % index
	root.position = position
	root.rotation.y = atan2(outward.x, outward.y)
	add_child(root)
	_detail_nodes.append(root)

	var plate := BoxMesh.new()
	plate.size = Vector3(0.10, 0.46, 0.07)
	_add_mesh_instance(root, plate, _iron_material, Vector3(0.0, 0.0, 0.035), "BackPlate", false)
	var arm := BoxMesh.new()
	arm.size = Vector3(0.07, 0.07, 0.36)
	_add_mesh_instance(root, arm, _iron_material, Vector3(0.0, 0.16, 0.20), "Arm", false)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.12
	cup.bottom_radius = 0.07
	cup.height = 0.22
	cup.radial_segments = 8
	cup.rings = 1
	_add_mesh_instance(root, cup, _iron_material, Vector3(0.0, 0.28, 0.36), "Cup", false)
	# Emissive candlelit flame tip only: AgX bloom does the rest.
	var flame := SphereMesh.new()
	flame.radius = 0.075
	flame.height = 0.22
	flame.radial_segments = 8
	flame.rings = 5
	var flame_instance := _add_mesh_instance(
		root, flame, _lantern_glass_material, Vector3(0.0, 0.45, 0.36), "Flame", false
	)
	flame_instance.scale = Vector3(0.80, 1.30, 0.80)


## 2-4 heraldic fabric banners hung from iron crossbars on the upper keep or
## gatehouse faces. Each is seated 0.08 m proud of the exact battered face and
## canted to match the batter, so no banner ever floats off the masonry.
func _add_heraldic_banners(elements: Array, keeps: Array, style_id: String) -> void:
	var primary := NORDIC_BLUE
	var secondary := GOLD
	var accent := Color(0.93, 0.80, 0.34)
	match style_id:
		"nordic_granite":
			# Deep Nordic navy and gold for Bohus.
			primary = NORDIC_BLUE.darkened(0.10)
			secondary = GOLD
			accent = Color(0.92, 0.78, 0.30)
		"baltic_brick":
			# Crimson and gold for the M2 Baltic range.
			primary = CRIMSON
			secondary = GOLD
			accent = Color(0.96, 0.82, 0.32)
		_:
			# Royal blue and gold for the Edwardian Headland.
			primary = Color(0.10, 0.20, 0.52)
			secondary = GOLD
			accent = Color(0.94, 0.80, 0.30)

	var placed := 0
	for ki in range(keeps.size()):
		if placed >= 4:
			break
		var keep: Dictionary = keeps[ki]
		var centre: Vector2 = keep.get("centre", Vector2.ZERO)
		var yaw := float(keep.get("yaw", 0.0))
		var half_w := maxf(float(keep.get("width", 12.0)), 1.0) * 0.5
		var half_d := maxf(float(keep.get("depth", 10.0)), 1.0) * 0.5
		var base_y := float(keep.get("base_y", 0.0))
		var keep_height := maxf(float(keep.get("height", 10.0)), 3.0)
		var top_y := base_y + keep_height
		var batter := maxf(float(keep.get("batter", 0.0)), 0.0)
		var x_axis := Vector2(cos(yaw), -sin(yaw))
		var z_axis := Vector2(sin(yaw), cos(yaw))
		var faces := [
			[z_axis, half_d, half_w],
			[-z_axis, half_d, half_w],
			[x_axis, half_w, half_d],
			[-x_axis, half_w, half_d],
		]
		# Two perpendicular camera-side faces carry the banners.
		for fi in [0, 2]:
			if placed >= 4:
				break
			var normal: Vector2 = faces[fi][0]
			if normal.dot(Vector2(0.70, 0.71)) < 0.15:
				continue
			var face_depth := float(faces[fi][1])
			var face_half_len := float(faces[fi][2])
			var along := Vector2(-normal.y, normal.x)
			var banner_height := 1.85
			var banner_y := top_y - 0.95
			var mid_y := banner_y - banner_height * 0.5
			var t_mid := clampf((mid_y - base_y) / keep_height, 0.0, 1.0)
			var inset := batter * t_mid * 0.5
			# Exact battered face + 0.08 m proud, offset from a window column.
			var offset := normal * (face_depth - inset + 0.08) + along * face_half_len * 0.30
			var position := Vector3(centre.x + offset.x, banner_y, centre.y + offset.y)
			var tilt := atan(batter * 0.5 / keep_height)
			_hang_wall_banner(
				position, atan2(normal.x, normal.y), -tilt,
				primary, secondary, accent, placed
			)
			placed += 1

	# Gatehouse fallback: hang banners on the upper outer face of each flank
	# drum when there is no keep summary to dress.
	if placed == 0:
		var centroid := Vector2.ZERO
		var anchors := 0
		for element in elements:
			if not (element is Dictionary):
				continue
			if str((element as Dictionary).get("kind", "")) != "tower":
				continue
			var centre: Variant = _element_centre(element as Dictionary)
			if centre is Vector2:
				centroid += centre as Vector2
				anchors += 1
		if anchors > 0:
			centroid /= float(anchors)
		for element in elements:
			if placed >= 4:
				break
			if not (element is Dictionary):
				continue
			var entry: Dictionary = element
			if str(entry.get("kind", "")) != "tower" or entry.has("plan"):
				continue
			var drum_centre: Variant = _element_centre(entry)
			if not (drum_centre is Vector2):
				continue
			var dc: Vector2 = drum_centre
			var outward := dc - centroid
			if outward.length_squared() < 1e-4:
				outward = Vector2(1.0, 0.0)
			outward = outward.normalized()
			var radius := maxf(float(entry.get("radius", 1.0)), 0.8)
			var base_y := float(entry.get("base_y", 0.0))
			var top_y := base_y + maxf(float(entry.get("height", 8.0)), 2.0)
			var mid_y := top_y - 1.75
			var point := dc + outward * (radius + 0.08)
			_hang_wall_banner(
				Vector3(point.x, mid_y, point.y),
				atan2(outward.x, outward.y), 0.0,
				primary, secondary, accent, placed
			)
			placed += 1


## Build one hanging banner: iron crossbar with gold finials, a static cloth
## panel (vertex-coloured heraldic banding) and a small gold lozenge.
func _hang_wall_banner(
	position: Vector3,
	yaw: float,
	tilt: float,
	primary: Color,
	secondary: Color,
	accent: Color,
	index: int
) -> void:
	var root := Node3D.new()
	root.name = "WallBanner_%d" % index
	root.position = position
	root.rotation.y = yaw
	root.rotation.x = tilt
	add_child(root)
	_detail_nodes.append(root)

	var bar := CylinderMesh.new()
	bar.top_radius = 0.032
	bar.bottom_radius = 0.032
	bar.height = 1.06
	bar.radial_segments = 6
	bar.rings = 1
	var bar_instance := _add_mesh_instance(
		root, bar, _iron_material, Vector3(0.0, 0.04, 0.03), "Crossbar", false
	)
	bar_instance.rotation.z = PI * 0.5
	for side: float in [-1.0, 1.0]:
		var finial := SphereMesh.new()
		finial.radius = 0.048
		finial.height = 0.096
		finial.radial_segments = 6
		finial.rings = 3
		_add_mesh_instance(
			root, finial, _iron_material,
			Vector3(side * 0.53, 0.04, 0.03), "Finial", false
		)

	var cloth_mesh := _build_weathered_wall_banner_mesh(
		0.88, 1.76, primary, secondary, accent, index
	)
	var cloth_instance := MeshInstance3D.new()
	cloth_instance.name = "Cloth"
	cloth_instance.mesh = cloth_mesh
	cloth_instance.material_override = _cloth_material
	cloth_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	cloth_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	cloth_instance.position = Vector3(0.0, -0.02, 0.03)
	root.add_child(cloth_instance)


## Weathered medieval swallowtail wall banner with soft vertical drapery folds,
## subtle fabric weave darkening, and forked lower hem (replaces flat rectangle).
func _build_weathered_wall_banner_mesh(
	width: float,
	height: float,
	primary: Color,
	secondary: Color,
	accent: Color,
	seed_index: int
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := 8
	var rows := 10
	var notch_depth := height * 0.22
	# Mute & deepen the heraldic colors so the hanging wool/linen reads like
	# sun-faded medieval royal-blue and ochre cloth under direct afternoon sun.
	var p_col := primary.lerp(Color(0.14, 0.22, 0.34), 0.45) * 0.52
	var s_col := secondary.lerp(Color(0.42, 0.32, 0.16), 0.45) * 0.56
	var a_col := accent.lerp(Color(0.46, 0.35, 0.16), 0.40) * 0.58
	var grid: Array[Array] = []
	var colors: Array[Array] = []
	for iy in range(rows + 1):
		var v := float(iy) / float(rows)
		var row_pts: Array[Vector3] = []
		var row_cols: Array[Color] = []
		for ix in range(cols + 1):
			var u := float(ix) / float(cols)
			var u_centered := u - 0.5
			# Subtle downward taper + forked swallowtail V-cut at the bottom hem.
			var taper := lerpf(1.0, 0.92, v)
			var x := u_centered * width * taper
			var center_prox := clampf(1.0 - absf(u_centered) * 2.0, 0.0, 1.0)
			var local_len := height - notch_depth * center_prox
			var y := -v * local_len
			# Vertical drapery folds that deepen smoothly from the crossbar down.
			var phase := float(seed_index) * 1.37
			var fold := (
				sin(u * PI * 3.0 + phase) * 0.036
				+ cos(u * PI * 5.0 - phase * 0.7) * 0.016
			) * smoothstep(0.0, 0.35, v)
			var sag := sin(v * PI) * 0.022
			var z := fold + sag
			row_pts.append(Vector3(x, y, z))

			# Two-tone vertical/quarterly medieval division with weathered edges.
			var base_col := p_col if (u < 0.50) else s_col
			if absf(u_centered) < 0.07 or (v > 0.34 and v < 0.44):
				base_col = base_col.lerp(a_col, 0.45)
			var fold_shade := 0.86 + 0.16 * clampf(fold / 0.045, -1.0, 1.0)
			var hem_weather := lerpf(0.96, 0.78, v * v)
			var weave := 0.94 + 0.06 * sin(u * 42.0 + v * 58.0)
			row_cols.append(base_col * fold_shade * hem_weather * weave)
		grid.append(row_pts)
		colors.append(row_cols)
	for iy in range(rows):
		for ix in range(cols):
			var p00: Vector3 = grid[iy][ix]
			var p10: Vector3 = grid[iy][ix + 1]
			var p01: Vector3 = grid[iy + 1][ix]
			var p11: Vector3 = grid[iy + 1][ix + 1]
			var c00: Color = colors[iy][ix]
			var c10: Color = colors[iy][ix + 1]
			var c01: Color = colors[iy + 1][ix]
			var c11: Color = colors[iy + 1][ix + 1]
			st.set_color(c00); st.add_vertex(p00)
			st.set_color(c10); st.add_vertex(p10)
			st.set_color(c11); st.add_vertex(p11)
			st.set_color(c00); st.add_vertex(p00)
			st.set_color(c11); st.add_vertex(p11)
			st.set_color(c01); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()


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
			"plan": str(element.get("plan", "round")),
			"orientation_deg": float(element.get("orientation_deg", 0.0)),
			"batter": maxf(float(element.get("batter", 0.0)), 0.0),
			"thickness": maxf(float(element.get("thickness", 1.3)), 0.4),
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
			# Outer wall batter (m): the face tapers in by (batter * t) / 2.
			"batter": maxf(float(element.get("batter", 0.0)), 0.0),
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
# Practical lanterns
# ---------------------------------------------------------------------------

## Hard cap so a dense plan never turns into an OmniLight soup.
const MAX_LANTERNS := 12


## Deterministic warm hanging lanterns: keeps first (flanking the entrance),
## then the flanking gatehouse drums, then the tallest inner towers. Every
## position is a pure function of the element list, so a reload or an unrelated
## edit keeps the same arrangement.
func _add_lanterns(elements: Array) -> void:
	var towers := _collect_towers(elements)
	var keeps := _collect_keeps(elements)
	var placed := 0

	# Scene centroid anchors the "inward" reference: keep lanterns face the
	# ward, tower lanterns face outward from the citadel.
	var centroid := Vector2.ZERO
	var count := 0
	for tower in towers:
		centroid += tower["centre"]
		count += 1
	for keep in keeps:
		centroid += keep["centre"]
		count += 1
	if count == 0:
		return
	centroid /= float(count)

	for keep in keeps:
		if placed >= MAX_LANTERNS:
			break
		var centre: Vector2 = keep["centre"]
		var inward := centroid - centre
		if inward.length_squared() < 0.0001:
			inward = Vector2(0.0, 1.0)
		inward = inward.normalized()
		var half_w := maxf(float(keep.get("width", 12.0)), 1.0) * 0.5
		var half_d := maxf(float(keep.get("depth", 10.0)), 1.0) * 0.5
		var yaw := float(keep.get("yaw", 0.0))
		# Exact rectangle face point: cast the inward ray in the keep's local
		# frame, then take the nearer of the two half-extent crossings.
		var local := inward.rotated(-yaw)
		var face_t := minf(
			half_w / maxf(absf(local.x), 0.001),
			half_d / maxf(absf(local.y), 0.001)
		)
		var face := centre + inward * face_t
		var lateral := Vector2(-inward.y, inward.x)
		var spread := minf(half_w * 0.45, 2.6)
		var base_y := float(keep.get("base_y", 0.0))
		var height := maxf(float(keep.get("height", 10.0)), 2.0)
		# Eye-level on the wall face, well below the eaves.
		var lantern_y := base_y + clampf(height * 0.45, 3.5, 7.0)
		for side in [-1.0, 1.0]:
			if placed >= MAX_LANTERNS:
				break
			var point: Vector2 = face + lateral * (spread * side)
			_add_lantern(Vector3(point.x, lantern_y, point.y), inward)
			placed += 1

	# Gatehouse drums are exported as ordinary tower footprints, so a close,
	# equal-height tower pair is the gatehouse: hang one lantern on each drum,
	# facing the entrance arch.
	var gate_lit := {}
	for i in range(towers.size()):
		if placed >= MAX_LANTERNS:
			break
		var a: Dictionary = towers[i]
		for j in range(i + 1, towers.size()):
			if placed >= MAX_LANTERNS:
				break
			var b: Dictionary = towers[j]
			var ca: Vector2 = a["centre"]
			var cb: Vector2 = b["centre"]
			var gap := ca.distance_to(cb) - float(a["radius"]) - float(b["radius"])
			if gap < 0.0 or gap > 9.0:
				continue
			var ha := float(a["height"])
			var hb := float(b["height"])
			if absf(ha - hb) > maxf(ha, hb) * 0.15:
				continue
			var midpoint := (ca + cb) * 0.5
			for pair in [[a, ca, i], [b, cb, j]]:
				if placed >= MAX_LANTERNS:
					break
				var drum: Dictionary = pair[0]
				var drum_centre: Vector2 = pair[1]
				var drum_index := int(pair[2])
				if gate_lit.has(drum_index):
					continue
				var to_arch := midpoint - drum_centre
				if to_arch.length_squared() < 0.0001:
					to_arch = Vector2(1.0, 0.0)
				to_arch = to_arch.normalized()
				var radius := maxf(float(drum["radius"]), 1.0)
				var point := drum_centre + to_arch * (radius + 0.12)
				var y := float(drum["base_y"]) + minf(4.4, float(drum["height"]) * 0.6)
				_add_lantern(Vector3(point.x, y, point.y), to_arch)
				gate_lit[drum_index] = true
				placed += 1

	# Tall inner towers: one warm lantern just above courtyard level so the
	# tower bases glow across the ward at dusk.
	var tall: Array = towers.duplicate()
	tall.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var a_top := float(a.get("top", 0.0))
			var b_top := float(b.get("top", 0.0))
			if not is_equal_approx(a_top, b_top):
				return a_top > b_top
			var a_centre: Vector2 = a.get("centre", Vector2.ZERO)
			var b_centre: Vector2 = b.get("centre", Vector2.ZERO)
			return a_centre.x * 31.0 + a_centre.y * 17.0 < b_centre.x * 31.0 + b_centre.y * 17.0
	)
	for index in range(tall.size()):
		if placed >= MAX_LANTERNS:
			break
		if gate_lit.has(_tower_index(towers, tall[index])):
			continue
		var tower: Dictionary = tall[index]
		var centre: Vector2 = tower["centre"]
		var outward := centre - centroid
		if outward.length_squared() < 0.0001:
			outward = Vector2(0.0, 1.0)
		outward = outward.normalized()
		var radius := maxf(float(tower["radius"]), 1.0)
		var height := maxf(float(tower["height"]), 2.0)
		var point := centre + outward * (radius + 0.12)
		var y := float(tower["base_y"]) + minf(3.5, height * 0.55)
		_add_lantern(Vector3(point.x, y, point.y), outward)
		placed += 1


## Stable index lookup so gate-lit drums are not lit twice. Identity comparison
## would be fragile on duplicated dictionaries, so match on the unique centre.
func _tower_index(towers: Array, tower: Dictionary) -> int:
	var centre: Vector2 = tower.get("centre", Vector2.ZERO)
	for i in range(towers.size()):
		if (towers[i] as Dictionary).get("centre", Vector2.ZERO) == centre:
			return i
	return -1


## One wrought-iron wall lantern: plate, arm, cap, amber glass core and a warm
## shadowless OmniLight3D. `outward` is the wall normal in plan space.
func _add_lantern(position: Vector3, outward: Vector2) -> void:
	var root := Node3D.new()
	root.name = "Lantern_%d" % _lantern_nodes.size()
	root.position = position
	# Local +Z is the outward wall normal.
	root.rotation.y = atan2(outward.x, outward.y)
	add_child(root)
	_lantern_nodes.append(root)

	var plate := BoxMesh.new()
	plate.size = Vector3(0.22, 0.46, 0.06)
	_add_mesh_instance(root, plate, _iron_material, Vector3(0.0, 0.0, 0.03), "Plate", true)

	var arm := BoxMesh.new()
	arm.size = Vector3(0.06, 0.06, 0.58)
	_add_mesh_instance(root, arm, _iron_material, Vector3(0.0, 0.20, 0.31), "Arm", true)

	var hanger := BoxMesh.new()
	hanger.size = Vector3(0.05, 0.18, 0.05)
	_add_mesh_instance(root, hanger, _iron_material, Vector3(0.0, 0.09, 0.55), "Hanger", true)

	var cap := CylinderMesh.new()
	cap.top_radius = 0.21
	cap.bottom_radius = 0.15
	cap.height = 0.12
	cap.radial_segments = 8
	cap.rings = 1
	_add_mesh_instance(root, cap, _iron_material, Vector3(0.0, -0.02, 0.55), "Cap", true)

	# Amber glass core: emissive and shadowless so it reads as the light source.
	var glass := CylinderMesh.new()
	glass.top_radius = 0.14
	glass.bottom_radius = 0.17
	glass.height = 0.34
	glass.radial_segments = 8
	glass.rings = 1
	_add_mesh_instance(
		root, glass, _lantern_glass_material, Vector3(0.0, -0.22, 0.55), "Glass", false
	)

	var base := CylinderMesh.new()
	base.top_radius = 0.13
	base.bottom_radius = 0.10
	base.height = 0.08
	base.radial_segments = 8
	base.rings = 1
	_add_mesh_instance(root, base, _iron_material, Vector3(0.0, -0.43, 0.55), "Base", true)

	var light := OmniLight3D.new()
	light.name = "Glow"
	light.position = Vector3(0.0, -0.22, 0.55)
	light.light_color = Color(1.0, 0.70, 0.34)
	light.light_energy = 1.6
	light.omni_range = 8.5
	light.omni_attenuation = 1.6
	# Shadowless: twelve tiny shadow casters would shred the Forward+ shadow
	# budget and the glow only needs to warm nearby stone, not occlude it.
	light.shadow_enabled = false
	root.add_child(light)


# ---------------------------------------------------------------------------
# Phase 4 — 3D architectural detail: windows, dormers, buttresses, props
# ---------------------------------------------------------------------------

## Recessed 3D arched windows on every round tower, plus shuttered rhythmic
## windows along the keep faces and the upper wall of domestic ranges. Every
## assembly shares one set of primitive meshes so the whole fortress costs only
## a handful of mesh resources.
func _add_architectural_windows(towers: Array, keeps: Array, elements: Array) -> void:
	var kit := _make_window_kit()
	var curved_kits := {}
	var walls := _collect_walls(elements)
	var index := 0

	for ti in range(towers.size()):
		var tower: Dictionary = towers[ti]
		var centre: Vector2 = tower["centre"]
		var radius := maxf(float(tower["radius"]), 1.2)
		var base_y := float(tower["base_y"])
		var height := maxf(float(tower["height"]), 2.0)
		var top_y := base_y + height
		var plan := str(tower.get("plan", "round"))
		var orient_rad := deg_to_rad(float(tower.get("orientation_deg", 0.0)))
		var batter := float(tower.get("batter", 0.0))
		# Phase 47A: bearings of any curtain wall or gatehouse drum that meets
		# this drum. A flat window seated across such a seam showed a bright
		# sky/glass sliver where the two masses meet, so those bearings are
		# skipped for every curved window ring.
		var seam_bearings: Array[float] = []
		if plan != "square":
			seam_bearings = _drum_seam_bearings(centre, radius, ti, towers, walls)
		# Upper two storeys only: windows must never sit at turf level.
		var levels: Array[float] = []
		if top_y - 2.6 > base_y + 2.0:
			levels.append(top_y - 2.6)
		if top_y - 5.8 > base_y + 2.0:
			levels.append(top_y - 5.8)
		for li in range(levels.size()):
			var level_t := clampf((levels[li] - base_y) / height, 0.0, 1.0)
			# Exact match to keep-core's tower_face_radii(): r_out = radius - (batter * t) / 2.
			var r_out := maxf(radius - batter * level_t * 0.5, 0.7)
			if plan == "square":
				# Square towers have 4 flat cardinal faces at +/-U, +/-V rotated
				# by orientation_deg; place one centered window per face, flush
				# against the battered flat face (never at random circle angles).
				var face_dist := maxf(r_out - 0.02, 0.7)
				for fi in range(4):
					var angle := orient_rad + float(fi) * (PI * 0.5)
					var dir := Vector2(cos(angle), sin(angle))
					var position := Vector3(
						centre.x + dir.x * face_dist,
						levels[li],
						centre.y + dir.y * face_dist
					)
					var lit := ((ti * 7 + li * 5 + fi * 3) % 10) < 6
					_add_window_assembly(kit, position, atan2(dir.x, dir.y), lit, false, index)
					index += 1
				continue
			if plan == "d_shaped":
				# D-shaped towers have a curved front semicircle (u >= 0, local
				# angle in [-PI/2, +PI/2]) and a flat rear gorge wall at u = -thickness.
				# Never place windows on the missing back semicircle!
				# Phase 47A: the curved front windows are built as arc-following
				# assemblies seated 0.11 m inside the drum skin.
				var seat_r := maxf(r_out - 0.11, 0.7)
				var use_gunloop := _style_id == "nordic_granite" and radius < 3.4
				var curved_kit := _curved_window_kit_for(curved_kits, seat_r, r_out, use_gunloop)
				for di in range(3):
					var local_a := (float(di) - 1.0) * (PI * 0.30)
					var angle := orient_rad + local_a
					if _bearing_near_seam(angle, seam_bearings):
						continue
					var dir := Vector2(cos(angle), sin(angle))
					var position := Vector3(
						centre.x + dir.x * seat_r,
						levels[li],
						centre.y + dir.y * seat_r
					)
					var lit := ((ti * 7 + li * 5 + di * 3) % 10) < 6
					_add_window_assembly(
						curved_kit, position, atan2(dir.x, dir.y), lit, false, index
					)
					index += 1
				# One centered window on the flat rear gorge wall at u = -thickness.
				var rear_dist := maxf(float(tower.get("thickness", 1.3)) - 0.02, 0.4)
				var rear_dir := Vector2(-cos(orient_rad), -sin(orient_rad))
				var rear_pos := Vector3(
					centre.x + rear_dir.x * rear_dist,
					levels[li],
					centre.y + rear_dir.y * rear_dist
				)
				_add_window_assembly(
					kit, rear_pos, atan2(rear_dir.x, rear_dir.y), (li % 2) == 0, false, index
				)
				index += 1
				continue
			# Round towers on Bohus now have real 3D carved stone embrasures &
			# gunloops in keep-core geometry — skip fake pasted surface openings.
			if _style_id == "nordic_granite":
				continue
			var count := 4 + (ti + li) % 3
			# Deterministic bearing so neighbouring drums never align their
			# window columns.
			var phase := fmod(float(ti) * 1.13 + float(li) * 2.17, TAU)
			# Phase 47A: seat the whole assembly 0.11 m inside the drum skin and
			# use an arc-following window kit, so the curved masonry wraps the
			# jambs and there is no flat side box or cool-blue sliver at grazing
			# angles.
			var seat_r := maxf(r_out - 0.11, 0.7)
			var use_gunloop := _style_id == "nordic_granite" and radius < 3.4
			var curved_kit := _curved_window_kit_for(curved_kits, seat_r, r_out, use_gunloop)
			for wi in range(count):
				var angle := phase + TAU * float(wi) / float(count)
				if _bearing_near_seam(angle, seam_bearings):
					continue
				var dir := Vector2(cos(angle), sin(angle))
				var position := Vector3(
					centre.x + dir.x * seat_r,
					levels[li],
					centre.y + dir.y * seat_r
				)
				var lit := ((ti * 7 + li * 5 + wi * 3) % 10) < 6
				_add_window_assembly(
					curved_kit, position, atan2(dir.x, dir.y), lit, false, index
				)
				index += 1

	# Keeps and domestic ranges: rhythmic shuttered windows on the upper wall.
	var scene_centre := Vector2.ZERO
	var anchors := 0
	for tower in towers:
		scene_centre += tower["centre"]
		anchors += 1
	for keep in keeps:
		scene_centre += keep["centre"]
		anchors += 1
	if anchors == 0:
		for wall in walls:
			scene_centre += wall["centre"]
			anchors += 1
	if anchors > 0:
		scene_centre /= float(anchors)

	for ki in range(keeps.size()):
		var keep: Dictionary = keeps[ki]
		var centre: Vector2 = keep["centre"]
		var yaw := float(keep.get("yaw", 0.0))
		var half_w := maxf(float(keep.get("width", 12.0)), 1.0) * 0.5
		var half_d := maxf(float(keep.get("depth", 10.0)), 1.0) * 0.5
		var top_y := float(keep.get("base_y", 0.0)) + maxf(float(keep.get("height", 10.0)), 2.0)
		var window_y := top_y - 2.2
		# Match keep-core's battered outer face: the wall tapers inward by
		# (batter * t) / 2 as it rises, so a window placed at the untappered
		# face depth floats in front of the leaning masonry on tall keeps.
		var keep_height := maxf(float(keep.get("height", 10.0)), 1.0)
		var keep_t := clampf(
			(window_y - float(keep.get("base_y", 0.0))) / keep_height, 0.0, 1.0
		)
		var keep_inset := maxf(float(keep.get("batter", 0.0)), 0.0) * keep_t * 0.5
		var x_axis := Vector2(cos(yaw), -sin(yaw))
		var z_axis := Vector2(sin(yaw), cos(yaw))
		var faces := [
			[z_axis, half_d, half_w],
			[-z_axis, half_d, half_w],
			[x_axis, half_w, half_d],
			[-x_axis, half_w, half_d],
		]
		for fi in range(faces.size()):
			var normal: Vector2 = faces[fi][0]
			var face_depth := float(faces[fi][1])
			var face_half_len := float(faces[fi][2])
			var along := Vector2(-normal.y, normal.x)
			var count := clampi(int(face_half_len * 2.0 / 2.7), 1, 3)
			for i in range(count):
				var t := (float(i) + 0.5) / float(count) - 0.5
				var offset := normal * (face_depth - keep_inset - 0.03) + along * t * face_half_len * 1.25
				var position := Vector3(centre.x + offset.x, window_y, centre.y + offset.y)
				var lit := ((ki * 5 + fi * 3 + i) % 10) < 6
				_add_window_assembly(
					kit, position, atan2(normal.x, normal.y), lit, true, index
				)
				index += 1

	for wall in walls:
		# Roofed domestic ranges are exported as 0.6 m wall runs; curtain walls
		# are much thicker and are left for the buttress pass.
		var thickness := float(wall["thickness"])
		if thickness > 0.75:
			continue
		var length := float(wall["length"])
		var height := float(wall["height"])
		if length < 6.0 or height < 5.5:
			continue
		var centre: Vector2 = wall["centre"]
		var dir: Vector2 = (wall["end"] - wall["start"]).normalized()
		var outward := Vector2(-dir.y, dir.x)
		var owner: Variant = wall.get("range_centre", null)
		if owner is Vector2:
			# A range's windows face out of its own building. Facing away from
			# the castle centre put inner wings' windows against the curtain.
			if outward.dot(centre - owner) < 0.0:
				outward = -outward
		elif anchors > 0 and outward.dot(centre - scene_centre) < 0.0:
			outward = -outward
		var base_y := float(wall["base_y"])
		var storeys: Array[float] = [base_y + height - 2.2]
		if height >= 8.0:
			storeys.append(base_y + height - 5.4)
		var count := clampi(int(length / 2.9), 1, 4)
		for si in range(storeys.size()):
			for i in range(count):
				var t := (float(i) + 0.5) / float(count) - 0.5
				var along := dir * (t * length * 0.82)
				var probe := centre + along + outward * (thickness * 0.5 + 0.7)
				if _window_blocked(probe, wall, walls, towers):
					continue
				var offset := along + outward * (thickness * 0.5 - 0.03)
				var position := Vector3(centre.x + offset.x, storeys[si], centre.y + offset.y)
				var lit := ((i * 3 + si * 7 + int(absf(centre.x))) % 10) < 6
				_add_window_assembly(kit, position, atan2(outward.x, outward.y), lit, true, index)
				index += 1


## True when the ground just outside a window is taken by other masonry (a
## curtain, another range or a tower drum), so the window would be buried.
func _window_blocked(probe: Vector2, own: Dictionary, walls: Array, towers: Array) -> bool:
	for other in walls:
		if other == own:
			continue
		var a: Vector2 = other["start"]
		var b: Vector2 = other["end"]
		var ab := b - a
		var t := clampf((probe - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		if probe.distance_to(a + ab * t) < float(other["thickness"]) * 0.5 + 0.35:
			return true
	for tower in towers:
		var c: Vector2 = tower["centre"]
		if probe.distance_to(c) < float(tower["radius"]) + 0.35:
			return true
	return false


## Shared primitive meshes for one arched window assembly. The whole dressed
## stone surround merges into one ArrayMesh and the mullion cross into another,
## so each window is four draw calls instead of eleven.
func _make_window_kit() -> Dictionary:
	var pane := BoxMesh.new()
	pane.size = Vector3(0.56, 1.05, 0.06)
	var shutter := BoxMesh.new()
	shutter.size = Vector3(0.34, 1.05, 0.06)
	return {
		"frame": _build_window_frame_mesh(),
		"recess": _build_window_recess_mesh(),
		"pane": pane,
		"cross": _build_mullion_cross_mesh(0.56, 1.05, 0.05),
		"shutter": shutter,
	}


## Phase 47A: planar bearings of every curtain wall, gatehouse drum or other
## tower that meets a given drum. Any window whose outward bearing falls within
## 32 degrees of one of these seam bearings is skipped, so no glazing is ever
## seated half-on a masonry seam and caught as a bright sky sliver.
func _drum_seam_bearings(
	centre: Vector2, radius: float, tower_index: int, towers: Array, walls: Array
) -> Array[float]:
	var bearings: Array[float] = []
	for wall in walls:
		var start: Vector2 = wall["start"]
		var end: Vector2 = wall["end"]
		var nearest := Geometry2D.get_closest_point_to_segment(centre, start, end)
		if centre.distance_to(nearest) > radius + 1.5:
			continue
		for point in [start, end, nearest]:
			var offset: Vector2 = (point as Vector2) - centre
			if offset.length_squared() > 0.09:
				bearings.append(atan2(offset.y, offset.x))
	for oi in range(towers.size()):
		if oi == tower_index:
			continue
		var other_centre: Vector2 = towers[oi]["centre"]
		var other_radius := float(towers[oi]["radius"])
		# Gatehouse flank drums sit ~0.8 m apart, so only genuinely abutting
		# drums contribute a seam.
		if centre.distance_to(other_centre) > radius + other_radius + 1.0:
			continue
		var offset := other_centre - centre
		if offset.length_squared() > 0.09:
			bearings.append(atan2(offset.y, offset.x))
	return bearings


func _bearing_near_seam(angle: float, bearings: Array[float]) -> bool:
	var limit := deg_to_rad(32.0)
	for bearing in bearings:
		if absf(wrapf(angle - bearing, -PI, PI)) < limit:
			return true
	return false


## Shared curved-window kits, cached per drum radius so every window on a drum
## reuses one set of meshes exactly like the flat kit.
func _curved_window_kit_for(
	cache: Dictionary, axis_dist: float, radius: float, gunloop: bool = false
) -> Dictionary:
	var key := "%.2f_%s" % [radius, "slit" if gunloop else "embrasure"]
	var existing: Variant = cache.get(key, null)
	if existing != null:
		return existing
	var built := _build_curved_window_kit(axis_dist, radius, gunloop)
	cache[key] = built
	return built


## Phase 47A: arc-following window assembly for round drums and the curved front
## of D-shaped towers. `axis_dist` is the distance from the window's local origin
## (seated 0.11 m inside the drum skin) back to the drum axis, and `radius` is
## the true outer drum radius, so every face follows the curved masonry exactly.
## There is therefore no flat side box to expose at a grazing angle and the pane
## is always shielded by the curved jambs.
func _build_curved_window_kit(axis_dist: float, radius: float, gunloop: bool = false) -> Dictionary:
	var r := maxf(radius, 0.8)
	if _style_id == "nordic_granite":
		if gunloop:
			# Authentic medieval vertical gunloop / musket slit for smaller
			# outer flank & gate drums: narrow pitch-black vertical slit with
			# a lower musket oylet and flush weathered granite jambs — zero
			# glass, zero bars, zero protruding frame.
			var slit_hw := 0.085
			var oylet_hw := 0.145
			var y_bot := -0.52
			var y_oylet := -0.28
			var y_top := 0.50
			var slit_a := asin(clampf(slit_hw / r, 0.008, 0.40))
			var oylet_a := asin(clampf(oylet_hw / r, 0.012, 0.45))
			var quoin_a := asin(clampf((oylet_hw + 0.11) / r, 0.02, 0.55))

			var frame := SurfaceTool.new()
			frame.begin(Mesh.PRIMITIVE_TRIANGLES)
			for side in [-1.0, 1.0]:
				var a_in: float = side * slit_a
				var a_oy: float = side * oylet_a
				var a_out: float = side * quoin_a
				_append_curved_ring_segment(
					frame, axis_dist, minf(a_in, a_out), maxf(a_in, a_out),
					r - 0.18, r + 0.018, y_oylet, y_top + 0.08, 1
				)
				_append_curved_ring_segment(
					frame, axis_dist, minf(a_oy, a_out), maxf(a_oy, a_out),
					r - 0.18, r + 0.018, y_bot - 0.06, y_oylet, 1
				)
			# Flush granite lintel & sloped sill stone.
			_append_curved_ring_segment(
				frame, axis_dist, -quoin_a, quoin_a,
				r - 0.18, r + 0.022, y_top, y_top + 0.11, 2
			)
			_append_curved_ring_segment(
				frame, axis_dist, -quoin_a, quoin_a,
				r - 0.18, r + 0.032, y_bot - 0.11, y_bot + 0.01, 2
			)
			frame.generate_tangents()

			var recess := SurfaceTool.new()
			recess.begin(Mesh.PRIMITIVE_TRIANGLES)
			_append_curved_ring_segment(
				recess, axis_dist, -slit_a, slit_a,
				r + 0.004, r + 0.015, y_oylet - 0.01, y_top, 1
			)
			_append_curved_ring_segment(
				recess, axis_dist, -oylet_a, oylet_a,
				r + 0.004, r + 0.015, y_bot, y_oylet, 1
			)
			recess.generate_tangents()

			return {
				"frame": frame.commit(),
				"recess": recess.commit(),
				"pane": null,
				"cross": null,
				"shutter": BoxMesh.new(),
				"curved": true,
				"embrasure": true,
			}

		# Authentic 16th-17th c. Bohus Fortress (*Fars Hatt*) open segmental-
		# arched cannon embrasure: raw deeply splayed pitch-black arched stone
		# opening, flush granite arch & jambs, sloped granite rainwater sill —
		# zero exterior bars, zero glass, zero projecting wooden frame.
		var half_w := 0.48
		var y_bot := -0.38
		var y_spring := 0.20
		var y_crown := 0.44
		var arch_segs := 8
		var half_angle := asin(clampf(half_w / r, 0.03, 0.86))
		var jamb_angle := asin(clampf((half_w + 0.12) / r, 0.04, 0.90))

		var frame := SurfaceTool.new()
		frame.begin(Mesh.PRIMITIVE_TRIANGLES)
		# Flush dressed granite reveal jambs (barely proud of the drum).
		for side in [-1.0, 1.0]:
			var a0: float = side * half_angle
			var a1: float = side * jamb_angle
			_append_curved_ring_segment(
				frame, axis_dist, minf(a0, a1), maxf(a0, a1),
				r - 0.22, r + 0.020, y_bot - 0.02, y_spring + 0.03, 2
			)
		# Sloped weathered granite sill catching sunlight at the embrasure foot.
		var sill_angle := asin(clampf((half_w + 0.14) / r, 0.04, 0.90))
		_append_curved_ring_segment(
			frame, axis_dist, -sill_angle, sill_angle,
			r - 0.20, r + 0.042, y_bot - 0.13, y_bot + 0.01, 3
		)
		# Flush segmental-arch granite voussoir ring following the curved head.
		var arch_outer_angle := asin(clampf((half_w + 0.11) / r, 0.04, 0.90))
		for s in range(arch_segs):
			var u0 := -1.0 + 2.0 * float(s) / float(arch_segs)
			var u1 := -1.0 + 2.0 * float(s + 1) / float(arch_segs)
			var um := 0.5 * (u0 + u1)
			var a0 := u0 * arch_outer_angle
			var a1 := u1 * arch_outer_angle
			var y_arch := y_spring + (y_crown - y_spring) * sqrt(maxf(0.0, 1.0 - um * um))
			_append_curved_ring_segment(
				frame, axis_dist, a0, a1,
				r - 0.20, r + 0.022, y_arch - 0.02, y_arch + 0.12, 1
			)
		frame.generate_tangents()

		# Deep pitch-black segmental-arched embrasure cavity (no bars or glass).
		var recess := SurfaceTool.new()
		recess.begin(Mesh.PRIMITIVE_TRIANGLES)
		for s in range(arch_segs):
			var u0 := -1.0 + 2.0 * float(s) / float(arch_segs)
			var u1 := -1.0 + 2.0 * float(s + 1) / float(arch_segs)
			var um := 0.5 * (u0 + u1)
			var a0 := u0 * half_angle
			var a1 := u1 * half_angle
			var y_arch := y_spring + (y_crown - y_spring) * sqrt(maxf(0.0, 1.0 - um * um))
			_append_curved_ring_segment(
				recess, axis_dist, a0, a1,
				r + 0.004, r + 0.016, y_bot, y_arch, 1
			)
		recess.generate_tangents()

		return {
			"frame": frame.commit(),
			"recess": recess.commit(),
			"pane": null,
			"cross": null,
			"shutter": BoxMesh.new(),
			"curved": true,
			"embrasure": true,
		}

	# Non-Bohus styles: crisp recessed medieval casement window.
	var half_w := 0.28
	var half_angle := asin(clampf(half_w / r, 0.02, 0.86))
	var jamb_angle := asin(clampf((half_w + 0.11) / r, 0.03, 0.90))
	var frame := SurfaceTool.new()
	frame.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		var a0: float = side * half_angle
		var a1: float = side * jamb_angle
		# Left/right outer timber jambs protruding 8.5 cm proud of the drum for
		# a deep shadow reveal over the recessed glass and mullions.
		_append_curved_ring_segment(
			frame, axis_dist, minf(a0, a1), maxf(a0, a1),
			r - 0.28, r + 0.085, -0.56, 0.58, 2
		)
	# Projecting lower drip sill seated cleanly under the jambs.
	var sill_angle := asin(clampf((half_w + 0.16) / r, 0.03, 0.90))
	_append_curved_ring_segment(
		frame, axis_dist, -sill_angle, sill_angle,
		r - 0.24, r + 0.125, -0.68, -0.55, 3
	)
	# Head lintel directly crowning the jambs (zero gap above the frame).
	var lintel_angle := asin(clampf((half_w + 0.15) / r, 0.03, 0.90))
	_append_curved_ring_segment(
		frame, axis_dist, -lintel_angle, lintel_angle,
		r - 0.24, r + 0.110, 0.57, 0.71, 3
	)
	frame.generate_tangents()

	var recess := SurfaceTool.new()
	recess.begin(Mesh.PRIMITIVE_TRIANGLES)
	var recess_angle := asin(clampf((half_w + 0.02) / r, 0.02, 0.88))
	_append_curved_ring_segment(
		recess, axis_dist, -recess_angle, recess_angle,
		r + 0.002, r + 0.012, -0.56, 0.58, 3
	)
	recess.generate_tangents()

	var pane_st := SurfaceTool.new()
	pane_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pane_angle := asin(clampf((half_w + 0.01) / r, 0.02, 0.86))
	_append_curved_ring_segment(
		pane_st, axis_dist, -pane_angle, pane_angle,
		r + 0.014, r + 0.026, -0.55, 0.57, 3
	)
	pane_st.generate_tangents()

	# Fine recessed 2x3 casement mullions (1 vertical bar + 2 horizontal
	# transoms), set inside the jamb reveal so the frame casts a real shadow.
	var cross := SurfaceTool.new()
	cross.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cross_half := asin(clampf(0.020 / r, 0.002, 0.20))
	_append_curved_ring_segment(
		cross, axis_dist, -cross_half, cross_half,
		r + 0.026, r + 0.048, -0.55, 0.57, 1
	)
	for ty in [-0.18, 0.19]:
		_append_curved_ring_segment(
			cross, axis_dist, -pane_angle, pane_angle,
			r + 0.026, r + 0.048, float(ty) - 0.018, float(ty) + 0.018, 3
		)
	cross.generate_tangents()

	return {
		"frame": frame.commit(),
		"recess": recess.commit(),
		"pane": pane_st.commit(),
		"cross": cross.commit(),
		"shutter": BoxMesh.new(),
		"curved": true,
	}


func _curved_point(axis_dist: float, angle: float, radius: float, y: float) -> Vector3:
	return Vector3(sin(angle) * radius, y, -axis_dist + cos(angle) * radius)


## Emit one solid annular-sector block about the drum axis: the curved analogue
## of `_append_box` for window frames, sills, hoods and glazing. Every face gets
## an explicit flat normal and real UVs so the material keeps crisp relief and
## the winding stays outward.
func _append_curved_ring_segment(
	st: SurfaceTool,
	axis_dist: float,
	a0: float,
	a1: float,
	r_inner: float,
	r_outer: float,
	y0: float,
	y1: float,
	steps: int
) -> void:
	var count := maxi(1, steps)
	var span := a1 - a0
	for i in range(count):
		var t0 := a0 + span * float(i) / float(count)
		var t1 := a0 + span * float(i + 1) / float(count)
		var mid := (t0 + t1) * 0.5
		var n_out := Vector3(sin(mid), 0.0, cos(mid))
		var p00 := _curved_point(axis_dist, t0, r_outer, y0)
		var p10 := _curved_point(axis_dist, t1, r_outer, y0)
		var p11 := _curved_point(axis_dist, t1, r_outer, y1)
		var p01 := _curved_point(axis_dist, t0, r_outer, y1)
		_add_flat_quad(st, p00, p10, p11, p01, n_out)
		var q00 := _curved_point(axis_dist, t0, r_inner, y0)
		var q10 := _curved_point(axis_dist, t1, r_inner, y0)
		var q11 := _curved_point(axis_dist, t1, r_inner, y1)
		var q01 := _curved_point(axis_dist, t0, r_inner, y1)
		_add_flat_quad(st, q10, q00, q01, q11, -n_out)
		_add_flat_quad(st, p01, p11, q11, q01, Vector3.UP)
		_add_flat_quad(st, q00, q10, p10, p00, Vector3.DOWN)
	# Close both ends of the sector so the block is a watertight solid.
	var s00 := _curved_point(axis_dist, a0, r_inner, y0)
	var s10 := _curved_point(axis_dist, a0, r_outer, y0)
	var s11 := _curved_point(axis_dist, a0, r_outer, y1)
	var s01 := _curved_point(axis_dist, a0, r_inner, y1)
	_add_flat_quad(
		st, s00, s10, s11, s01, Vector3(-cos(a0), 0.0, sin(a0))
	)
	var e00 := _curved_point(axis_dist, a1, r_inner, y0)
	var e10 := _curved_point(axis_dist, a1, r_outer, y0)
	var e11 := _curved_point(axis_dist, a1, r_outer, y1)
	var e01 := _curved_point(axis_dist, a1, r_inner, y1)
	_add_flat_quad(
		st, e10, e00, e01, e11, Vector3(cos(a1), 0.0, -sin(a1))
	)


## One recessed arched window: dressed stone sill, dark stone jambs, an arched
## lintel of five voussoirs, a recessed leaded pane and a timber mullion cross.
## Local +Z is the outward wall normal.
func _add_window_assembly(
	kit: Dictionary, position: Vector3, yaw: float, lit: bool, shutters: bool, index: int
) -> void:
	var root := Node3D.new()
	root.name = "Window_%d" % index
	root.position = position
	root.rotation.y = yaw
	add_child(root)
	_detail_nodes.append(root)

	var is_embrasure := bool(kit.get("embrasure", false))
	var glass: Material = _window_lit_material if lit else _window_dark_material
	_ensure_bohus_coping_material()
	var stone_surround: Material = (
		_bohus_coping_material if _bohus_coping_material != null else _coping_material
	)
	var surround: Material = (
		stone_surround
		if (is_embrasure or _style_id == "nordic_granite")
		else _limestone_material
	)
	if surround == null:
		surround = _coping_material
	if surround == null:
		surround = _stone_material
	_add_mesh_instance(root, kit["frame"], surround, Vector3.ZERO, "Frame", true)
	# Step 2B: deliberate rainwater/soot runoff streak projected below every window sill.
	var sill_tex := _get_decal_texture("res://assets/textures/decals/grime_streak.png")
	if sill_tex != null:
		var sill_decal := Decal.new()
		sill_decal.name = "SillGrimeDecal"
		sill_decal.texture_albedo = sill_tex
		sill_decal.size = Vector3(1.65, 1.10, 2.60)
		sill_decal.albedo_mix = 0.72
		sill_decal.normal_fade = 0.45
		sill_decal.upper_fade = 0.20
		sill_decal.lower_fade = 0.25
		sill_decal.distance_fade_enabled = true
		sill_decal.distance_fade_begin = 95.0
		sill_decal.distance_fade_length = 25.0
		# In window local space, +Z is outward normal and -Y is down.
		# Decal projects along local -Y, with texture V pointing along local +Z.
		sill_decal.transform = Transform3D(
			Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, -1.0, 0.0)),
			Vector3(0.0, -1.60, 0.12)
		)
		root.add_child(sill_decal)
	# Phase 45A: 0.22 m deep dark interior shadow box behind the glazing so the
	# window is a real hole in the wall, not a pane stuck on the face.
	_add_mesh_instance(
		root, kit["recess"], _window_recess_material, Vector3.ZERO, "ShadowBox", false
	)
	if bool(kit.get("curved", false)):
		# Phase 47A: curved drum windows carry their glazing and mullions already
		# projected onto the drum arc inside the shared kit, so no flat glass
		# plate can poke past the cylinder at a grazing angle.
		if kit["pane"] != null:
			_add_mesh_instance(root, kit["pane"], glass, Vector3.ZERO, "Pane", false)
		if kit["cross"] != null:
			var bar_mat: Material = _iron_material if is_embrasure else _timber_dark_material
			_add_mesh_instance(
				root, kit["cross"], bar_mat, Vector3.ZERO, "Mullions", false
			)
	else:
		# Glass sits just proud of the solid wall face (+0.025 m) so flat square
		# tower masonry never occludes it, while remaining recessed 11-14 cm
		# behind the projecting stone jambs, sill and lintel hood for a deep
		# reveal shadow. Flat-wall windows keep this exact Phase 45 offset.
		_add_mesh_instance(root, kit["pane"], glass, Vector3(0.0, 0.0, 0.025), "Pane", false)
		_add_mesh_instance(
			root, kit["cross"], _timber_dark_material, Vector3(0.0, 0.0, 0.055), "Mullions", false
		)
	if shutters:
		_ensure_trakai_materials()
		var shutter_mat: Material = (
			_trakai_wood_material if _trakai_wood_material != null else _timber_material
		)
		for side in [-1.0, 1.0]:
			var panel := _add_mesh_instance(
				root,
				kit["shutter"],
				shutter_mat,
				Vector3(side * 0.56, 0.0, 0.07),
				"Shutter",
				true
			)
			panel.rotation.y = side * deg_to_rad(18.0)


## Dressed stone surround for one arched window: shared by every window.
## Rear embedment is capped at 0.24 m (-Z) so windows embed cleanly into curved
## and battered masonry without ever punching through 0.60 m domestic walls.
## Phase 45A: a 0.16 m proud weathered sill, a 0.14 m proud lintel hood and a
## 0.22 m deep lined reveal give every opening a real shadow pocket.
func _build_window_frame_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Projecting weathered sill, 0.16 m proud of the wall face (front +0.16,
	# rear embedded -0.24).
	_append_box(st, Vector3(0.0, -0.615, -0.04), Vector3(0.94, 0.18, 0.40))
	# Small drip chamfer under the sill nosing softens the underside.
	_append_box(st, Vector3(0.0, -0.705, -0.06), Vector3(0.86, 0.05, 0.34))
	# Left/right dressed jambs (-0.24..+0.08).
	_append_box(st, Vector3(-0.38, 0.0, -0.08), Vector3(0.14, 1.36, 0.32))
	_append_box(st, Vector3(0.38, 0.0, -0.08), Vector3(0.14, 1.36, 0.32))
	# Lined reveal returns running 0.22 m back from the jamb face so the
	# opening has real top/bottom/cheek surfaces instead of a flat backing.
	_append_box(st, Vector3(-0.315, 0.0, -0.09), Vector3(0.05, 1.20, 0.30))
	_append_box(st, Vector3(0.315, 0.0, -0.09), Vector3(0.05, 1.20, 0.30))
	_append_box(st, Vector3(0.0, 0.58, -0.09), Vector3(0.68, 0.05, 0.30))
	_append_box(st, Vector3(0.0, -0.58, -0.09), Vector3(0.68, 0.05, 0.30))
	# Solid dressed-stone lintel architrave directly above the jambs (clean
	# continuous Nordic/Renaissance stone lintel — no floating rotated cubes).
	_append_box(st, Vector3(0.0, 0.72, -0.07), Vector3(0.94, 0.22, 0.34))
	# Projecting stone drip hood & cornice cap above the lintel.
	_append_box(st, Vector3(0.0, 0.87, -0.04), Vector3(1.04, 0.10, 0.40))
	_append_box(st, Vector3(0.0, 0.94, -0.07), Vector3(0.96, 0.05, 0.34))
	st.generate_tangents()
	return st.commit()


## Phase 45A: the dark back plate of the 0.22 m deep window recess, sitting just
## in front of the frame's rear embedment limit so it never pokes through the
## wall. The pane floats 0.09 m in front of it for a convincing shadow depth.
func _build_window_recess_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_box(st, Vector3(0.0, 0.0, 0.012), Vector3(0.66, 1.26, 0.02))
	st.generate_tangents()
	return st.commit()


## Deeply seated medieval lucarne/dormer body: extends 1.15 m back into the
## sloping tower roof cone so the cheeks and apron intersect the roof cleanly
## with zero floating gap, and frames a recessed front window niche + gable
## spandrel triangle.
func _build_dormer_body_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Deep rear housing buried into the tower roof cone (z = -1.15 .. +0.10).
	_append_box(st, Vector3(0.0, -0.05, -0.525), Vector3(0.84, 1.02, 1.25))
	# Recessed front window frame: left/right jambs, head lintel, apron & sill.
	_append_box(st, Vector3(-0.345, 0.04, 0.16), Vector3(0.15, 0.84, 0.14))
	_append_box(st, Vector3(0.345, 0.04, 0.16), Vector3(0.15, 0.84, 0.14))
	_append_box(st, Vector3(0.0, 0.42, 0.16), Vector3(0.84, 0.10, 0.14))
	_append_box(st, Vector3(0.0, -0.44, 0.14), Vector3(0.84, 0.24, 0.12))
	# Projecting drip sill at the foot of the window opening.
	_append_box(st, Vector3(0.0, -0.34, 0.21), Vector3(0.94, 0.08, 0.22))
	# Triangular gable infill under the pitched roof (z = -1.15 .. +0.20).
	var z_back := -1.15
	var z_front := 0.20
	var y_eave := 0.45
	var y_peak := 0.94
	var half_w := 0.42
	var center := Vector3(0.0, 0.62, -0.45)
	var fl := Vector3(-half_w, y_eave, z_front)
	var fr := Vector3(half_w, y_eave, z_front)
	var fp := Vector3(0.0, y_peak, z_front)
	var bl := Vector3(-half_w, y_eave, z_back)
	var br := Vector3(half_w, y_eave, z_back)
	var bp := Vector3(0.0, y_peak, z_back)
	_add_solid_tri(st, fl, fr, fp, center)
	_add_solid_tri(st, bl, bp, br, center)
	_add_solid_quad(st, bl, fl, fp, bp, center)
	_add_solid_quad(st, fr, br, bp, fp, center)
	st.generate_tangents()
	return st.commit()


## Pitched gable roof for a tower dormer, extending 1.30 m back into the main
## roof cone so the valley intersection is watertight, with crisp front & side
## eave overhangs.
func _build_dormer_gable_roof_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z_back := -1.30
	var z_front := 0.36
	var z_mid := (z_back + z_front) * 0.5
	var z_len := z_front - z_back
	var half_span := 0.56
	var rise := 0.54
	var slope_len := sqrt(half_span * half_span + rise * rise)
	var slope_ang := atan2(rise, half_span)
	var y_eave := 0.42
	var thickness := 0.085
	# Left roof slope (tilted up toward +X ridge).
	_append_box(
		st,
		Vector3(-half_span * 0.5, y_eave + rise * 0.5 + 0.02, z_mid),
		Vector3(slope_len + 0.06, thickness, z_len),
		slope_ang,
		0.0
	)
	# Right roof slope (tilted up toward -X ridge).
	_append_box(
		st,
		Vector3(half_span * 0.5, y_eave + rise * 0.5 + 0.02, z_mid),
		Vector3(slope_len + 0.06, thickness, z_len),
		-slope_ang,
		0.0
	)
	# Narrow ridge cap beam sealing the apex seam.
	_append_box(st, Vector3(0.0, y_eave + rise + 0.04, z_mid), Vector3(0.11, 0.09, z_len + 0.02))
	st.generate_tangents()
	return st.commit()


## Timber mullion cross dividing a pane into four leaded lights.
func _build_mullion_cross_mesh(width: float, height: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_box(st, Vector3.ZERO, Vector3(0.055, height, depth))
	_append_box(st, Vector3.ZERO, Vector3(width, 0.055, depth))
	st.generate_tangents()
	return st.commit()


## A full ring of projecting machicolation corbels merged into ONE ArrayMesh, so
## sixteen stone teeth cost one draw call instead of sixteen.
func _build_corbel_ring_mesh(radius: float, count: int, phase: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var size := Vector3(0.28, 0.42, 0.36)
	for ci in range(count):
		var a := TAU * float(ci) / float(count) + phase
		var dir := Vector2(cos(a), sin(a))
		_append_box(
			st,
			Vector3(dir.x * radius, 0.0, dir.y * radius),
			size,
			0.0,
			atan2(dir.x, dir.y)
		)
	st.generate_tangents()
	return st.commit()


## Append one solid flat-shaded box into a shared ArrayMesh. `angle_z` tips the
## box within the wall plane (voussoirs); `angle_y` yaws it around the vertical
## (radial corbels). The box is convex so the interior pivot gives correct
## outward winding on all six faces.
func _append_box(
	st: SurfaceTool,
	centre: Vector3,
	size: Vector3,
	angle_z: float = 0.0,
	angle_y: float = 0.0
) -> void:
	var h := size * 0.5
	var corners: Array[Vector3] = [
		Vector3(-h.x, -h.y, -h.z),
		Vector3(h.x, -h.y, -h.z),
		Vector3(-h.x, h.y, -h.z),
		Vector3(h.x, h.y, -h.z),
		Vector3(-h.x, -h.y, h.z),
		Vector3(h.x, -h.y, h.z),
		Vector3(-h.x, h.y, h.z),
		Vector3(h.x, h.y, h.z),
	]
	var cos_z := cos(angle_z)
	var sin_z := sin(angle_z)
	var cos_y := cos(angle_y)
	var sin_y := sin(angle_y)
	for i in range(corners.size()):
		var p: Vector3 = corners[i]
		var zx := p.x * cos_z - p.y * sin_z
		var zy := p.x * sin_z + p.y * cos_z
		corners[i] = Vector3(
			zx * cos_y + p.z * sin_y, zy, -zx * sin_y + p.z * cos_y
		) + centre
	var interior := centre
	_add_solid_quad(st, corners[0], corners[1], corners[3], corners[2], interior)
	_add_solid_quad(st, corners[4], corners[5], corners[7], corners[6], interior)
	_add_solid_quad(st, corners[0], corners[1], corners[5], corners[4], interior)
	_add_solid_quad(st, corners[2], corners[3], corners[7], corners[6], interior)
	_add_solid_quad(st, corners[0], corners[2], corners[6], corners[4], interior)
	_add_solid_quad(st, corners[1], corners[3], corners[7], corners[5], interior)


## Roof dormers nestled into the lower slope of every large Bohus round-tower
## cap, plus a ring of projecting stone machicolation corbels under the eaves.
func _add_roof_dormers(towers: Array, style_id: String) -> void:
	if style_id != "nordic_granite":
		return
	var tallest := _tallest_tower_index(towers)
	var hood_mesh := _build_dormer_gable_roof_mesh()
	var body_mesh := _build_dormer_body_mesh()
	var pane := BoxMesh.new()
	pane.size = Vector3(0.54, 0.68, 0.04)
	var cross_mesh := _build_mullion_cross_mesh(0.54, 0.68, 0.045)
	var finial := CylinderMesh.new()
	finial.top_radius = 0.012
	finial.bottom_radius = 0.028
	finial.height = 0.28
	finial.radial_segments = 6
	var index := 0

	for ti in range(towers.size()):
		var tower: Dictionary = towers[ti]
		var centre: Vector2 = tower["centre"]
		var radius := maxf(float(tower["radius"]), 1.2)
		var is_tallest := ti == tallest
		var dome := false
		var cap_height := maxf(radius * (0.56 if is_tallest else 0.78), 1.3)
		var overhang := -0.04
		var cap_radius := maxf(radius + overhang, 0.6)
		var seat_y := float(tower["base_y"]) + maxf(float(tower["height"]), 2.0) + 0.08
		var cap_material: Material = _copper_material
		if not is_tallest and ti % 4 == 3:
			cap_material = _slate_material

		# Medieval lucarne dormers deeply seated into the lower slope of large
		# secondary drums (*Fars Hatt*'s low copper cone stays clean like the
		# real fortress).
		if radius < 3.6 or is_tallest:
			continue
		var t := 0.24
		var surface_r := cap_radius * _cap_radius_factor(t, dome)
		var dormer_y := seat_y + cap_height * t
		var count := 2 + ti % 2
		var phase := fmod(float(ti) * 1.7 + 0.4, TAU)
		for di in range(count):
			var a := phase + TAU * float(di) / float(count)
			var dir := Vector2(cos(a), sin(a))
			var root := Node3D.new()
			root.name = "RoofDormer_%d" % index
			root.position = Vector3(
				centre.x + dir.x * (surface_r - 0.08),
				dormer_y,
				centre.y + dir.y * (surface_r - 0.08)
			)
			root.rotation.y = atan2(dir.x, dir.y)
			add_child(root)
			_detail_nodes.append(root)
			_add_mesh_instance(
				root, body_mesh, _timber_material, Vector3.ZERO, "Body", true
			)
			_add_mesh_instance(
				root, pane, _window_dark_material, Vector3(0.0, 0.04, 0.13), "Pane", false
			)
			_add_mesh_instance(
				root, cross_mesh, _timber_dark_material, Vector3(0.0, 0.04, 0.165), "Mullions", false
			)
			_add_mesh_instance(
				root, hood_mesh, cap_material, Vector3.ZERO, "Roof", true
			)
			var finial_mat: Material = _ridge_lead_material if _ridge_lead_material != null else _iron_material
			_add_mesh_instance(
				root, finial, finial_mat, Vector3(0.0, 1.12, 0.30), "Finial", false
			)
			index += 1


## Radius factor of the ribbed cap profile at normalised height `t`, matching
## `_build_ribbed_cap`, so a dormer seats exactly on the sloping shell.
func _cap_radius_factor(t: float, dome: bool) -> float:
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
		# Single continuous base-to-apex cone segment: zero horizontal UV step
		# seams across conical clay-tile or standing-seam copper roofs.
		profile = [
			Vector2(1.0, 0.0),
			Vector2(0.0, 1.0),
		]
	var clamped := clampf(t, 0.0, 1.0)
	for i in range(profile.size() - 1):
		var p0: Vector2 = profile[i]
		var p1: Vector2 = profile[i + 1]
		if clamped >= p0.y and clamped <= p1.y:
			var f := (clamped - p0.y) / maxf(p1.y - p0.y, 1e-5)
			return lerpf(p0.x, p1.x, f)
	return 0.0


## Sloped stone buttress piers spaced along long curtain walls, grounded into
## the terrain so they never float and tapering from a deep base to a slim head.
func _add_wall_buttresses(elements: Array) -> void:
	var walls := _collect_walls(elements)
	if walls.is_empty():
		return
	var centroid := Vector2.ZERO
	for wall in walls:
		centroid += wall["centre"]
	centroid /= float(walls.size())
	# Phase 27B: a curtain-wall pier placed at a gatehouse drum would push its
	# wedge-shaped front batter out through the curved drum plinth. Collect the
	# round drums so every pier can be kept clear of them.
	var round_drums: Array = []
	for drum in _round_drum_footprints(elements):
		if str(drum.get("plan", "round")) == "round":
			round_drums.append(drum)

	var cap_mesh := BoxMesh.new()
	cap_mesh.size = Vector3(1.05, 0.16, 0.62)
	# Phase 27B: site-matched piers. Baltic brick, Headland sandstone and Bohus
	# granite each reuse the wall's own authored PBR masonry so the buttresses
	# read as the same stone as the curtain wall instead of a pale limestone
	# strip pasted onto it.
	var pier_material: Material = _coping_material
	if _style_id in ["baltic_brick", "edwardian_welsh", "nordic_granite"]:
		_ensure_buttress_material()
		pier_material = _buttress_material
	var index := 0
	for wall in walls:
		var length := float(wall["length"])
		if length < 13.0:
			continue
		var thickness := float(wall["thickness"])
		if thickness < 0.8:
			continue
		var start: Vector2 = wall["start"]
		var end: Vector2 = wall["end"]
		var dir := (end - start).normalized()
		var outward := Vector2(-dir.y, dir.x)
		if outward.dot(wall["centre"] - centroid) < 0.0:
			outward = -outward
		var count := maxi(1, int(length / 11.0))
		var rise := maxf(float(wall["height"]), 3.0) * 0.72
		var mesh := _build_buttress_mesh(0.85, rise, 0.95, 0.35, 1.5)
		var base_y := float(wall["base_y"])
		for i in range(count):
			var t := (float(i) + 0.5) / float(count)
			var point: Vector2 = start.lerp(end, t) + outward * (thickness * 0.5 - 0.05)
			# Phase 27B: never ground a pier inside or tight against a round
			# drum, otherwise the buttress wedge bursts out of the drum plinth.
			var blocked := false
			for drum in round_drums:
				var drum_centre: Vector2 = drum["centre"]
				var drum_radius := maxf(float(drum.get("radius", 3.0)), 1.0)
				if point.distance_to(drum_centre) < drum_radius + 1.6:
					blocked = true
					break
			if blocked:
				continue
			var root := Node3D.new()
			root.name = "Buttress_%d" % index
			root.position = Vector3(point.x, base_y, point.y)
			root.rotation.y = atan2(outward.x, outward.y)
			add_child(root)
			_detail_nodes.append(root)
			_add_mesh_instance(root, mesh, pier_material, Vector3.ZERO, "Pier", true)
			_add_mesh_instance(
				root, cap_mesh, pier_material, Vector3(0.0, rise, 0.17), "Cap", true
			)
			index += 1


## Phase 18A: projecting dressed-stone coping on the Bohus curtain walls. A
## clean 0.22 m cap projects 0.18 m past the exterior face of each outer wall
## segment, and tall walls (>= 6 m) get a subtle 0.16 m string-course band at
## ~68% height. Deterministic, presentation-only and cutaway-hidden via
## `_detail_nodes` like every other architectural detail.
func _add_curtain_wall_coping(elements: Array) -> void:
	if _style_id != "nordic_granite":
		return
	var walls := _collect_walls(elements)
	if walls.is_empty():
		return
	# Phase 23B: Bohus wall-tops use the dedicated granite coping material, so
	# rebuild it if a style switch dropped it.
	_ensure_bohus_coping_material()
	var coping_material: Material = _bohus_coping_material
	# A ring centroid gives every segment a stable outward direction even though
	# a wall element carries only its start/end line and thickness.
	var centroid := Vector2.ZERO
	for wall in walls:
		centroid += wall["centre"]
	centroid /= float(walls.size())

	var coping_index := 0
	for wall in walls:
		var length := float(wall["length"])
		var thickness := float(wall["thickness"])
		if length < 2.0 or thickness < 0.2:
			continue
		var start: Vector2 = wall["start"]
		var end: Vector2 = wall["end"]
		var centre: Vector2 = wall["centre"]
		var dir := (end - start).normalized()
		var outward := Vector2(-dir.y, dir.x)
		if outward.dot(centre - centroid) < 0.0:
			outward = -outward
		var base_y := float(wall["base_y"])
		var height := maxf(float(wall["height"]), 0.5)
		var root := Node3D.new()
		root.name = "WallCoping_%d" % coping_index
		root.position = Vector3(centre.x, 0.0, centre.y)
		# Local +Z follows `outward`, so the copings and string courses overhang
		# cleanly past the exterior face with no per-segment ambiguity.
		root.rotation.y = atan2(outward.x, outward.y)
		add_child(root)
		_detail_nodes.append(root)

		# Mid-wall string course banding tall curtain walls at 68% of their
		# height. Wall-top coping is owned directly by keep-core's mitred
		# masonry top faces so corners mitre watertightly, stones align with
		# the wall direction, and winter snow settles naturally on top.
		if height >= 6.0:
			var band_mesh := BoxMesh.new()
			band_mesh.size = Vector3(length, 0.22, thickness + 0.15)
			_add_mesh_instance(
				root, band_mesh, coping_material,
				Vector3(0.0, base_y + height * 0.68, 0.075), "StringCourse", true
			)
		coping_index += 1


## Phase 25B: authentic Edwardian curtain-wall crenellations. Along the exterior
## top rim of every thick outer curtain-wall segment, a clean deterministic run
## of weathered sandstone merlons gives the Headland the crenellated medieval
## silhouette of IMG_0441.jpeg. Each run is inset from the segment ends so no
## merlon clips the corner towers, and the whole detail is cutaway-hidden via
## `_detail_nodes`. Phase 26B: slimmer parapet merlons (0.95 x 0.68 x 0.44 m)
## seated 0.06 m into the wall top and no longer casting shadows, so the small
## decorative crenellations stop painting harsh dark diagonal bars across the
## sunlit curtain-wall face.
func _add_edwardian_wall_merlons(elements: Array) -> void:
	if _style_id != "edwardian_welsh":
		return
	var walls := _collect_walls(elements)
	if walls.is_empty():
		return
	_ensure_plinth_material()
	# Same weathered grey-buff sandstone as the flared plinths and towers above.
	var merlon_material: Material = _plinth_material
	if merlon_material == null:
		merlon_material = _limestone_material
	if merlon_material == null:
		return
	# A ring centroid gives every segment a stable outward direction.
	var centroid := Vector2.ZERO
	for wall in walls:
		centroid += wall["centre"]
	centroid /= float(walls.size())

	var merlon_mesh := BoxMesh.new()
	merlon_mesh.size = Vector3(0.95, 0.68, 0.44)
	var segment_index := 0
	for wall in walls:
		var length := float(wall["length"])
		var thickness := float(wall["thickness"])
		var height := float(wall["height"])
		# Outer curtain walls are the thick, tall runs; the 0.6 m domestic
		# ranges stay uncrenellated so only the perimeter gets a castellated
		# skyline.
		if thickness < 0.70 or length < 3.0 or height < 3.0:
			continue
		var start: Vector2 = wall["start"]
		var end: Vector2 = wall["end"]
		var centre: Vector2 = wall["centre"]
		var dir := (end - start).normalized()
		if dir.length_squared() < 1e-6:
			continue
		var outward := Vector2(-dir.y, dir.x)
		if outward.dot(centre - centroid) < 0.0:
			outward = -outward
		# Inset both ends by 6% (clamped 0.45..1.20 m) so the merlon runs clear
		# of the corner towers they abut.
		var inset := clampf(length * 0.06, 0.45, 1.20)
		var usable := length - inset * 2.0
		if usable < 0.45:
			continue
		var count := maxi(1, int(usable / 1.75) + 1)
		# Exactly 1.75 m centre-to-centre; any shortfall beyond the clamped end
		# inset is split evenly so the run stays symmetric in the segment.
		var span := 1.75 * float(count - 1)
		var base_y := float(wall["base_y"])
		var root := Node3D.new()
		root.name = "WallMerlons_%d" % segment_index
		root.position = Vector3(centre.x, 0.0, centre.y)
		# Local +Z is outward and local +X runs along the wall, so the merlons
		# sit flush on the outer parapet face with no per-segment ambiguity.
		root.rotation.y = atan2(outward.x, outward.y)
		add_child(root)
		_detail_nodes.append(root)
		# Outer face flush with the curtain-wall face.
		var z_offset := thickness * 0.5 - 0.22
		# Seat the merlon 0.06 m into the wall top (zero gap) so no light seam or
		# shadow slit can appear along the parapet base.
		var y_offset := base_y + height - 0.06 + 0.34
		for i in range(count):
			var along := 0.0 if count == 1 else -span * 0.5 + 1.75 * float(i)
			_add_mesh_instance(
				root, merlon_mesh, merlon_material,
				Vector3(along, y_offset, z_offset), "Merlon", false
			)
		segment_index += 1


## Phase 45A / 47A: Baltic Keep dressed-stone dressings. Clean long-and-short
## rectangular ashlar quoins wrap all four vertical corners in crisp 90-degree
## returns, a projecting string-course band sits under the parapet, and every
## core-built merlon gets a chamfered weathered capstone. Every element shares
## the dedicated soot-aged dressed-stone material.
func _add_baltic_keep_dressing(keeps: Array) -> void:
	if _style_id != "baltic_brick" or keeps.is_empty():
		return
	var stone: Material = _ensure_baltic_soot_stone_material()
	if stone == null:
		stone = _limestone_material
	if stone == null:
		stone = _coping_material
	if stone == null:
		return
	for ki in range(keeps.size()):
		var keep: Dictionary = keeps[ki]
		var centre: Vector2 = keep["centre"]
		var base_y := float(keep.get("base_y", 0.0))
		var height := maxf(float(keep.get("height", 10.0)), 2.5)
		var width := maxf(float(keep.get("width", 12.0)), 2.0)
		var depth := maxf(float(keep.get("depth", 10.0)), 2.0)
		var yaw := float(keep.get("yaw", 0.0))
		var batter := maxf(float(keep.get("batter", 0.0)), 0.0)
		var root := Node3D.new()
		root.name = "BalticKeepDressing_%d" % ki
		root.position = Vector3(centre.x, base_y, centre.y)
		root.rotation.y = yaw
		add_child(root)
		_detail_nodes.append(root)

		# --- Alternating dressed-stone corner quoins -------------------------
		# Phase 47A: solid long-and-short rectangular ashlar blocks. Each 0.48 m
		# course alternates its long face between the two 90-degree returns of
		# the corner with a 0.025 m proud reveal, so the corner reads as crisp
		# orthogonal hand-dressed stonework. Never build diagonal wedges here:
		# the old alternating 0.55/0.36 m boxes rotated toward the corner and
		# rendered as a serrated zigzag of triangular facets.
		var quoin_st := SurfaceTool.new()
		quoin_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var corners := [[1.0, 1.0], [-1.0, 1.0], [-1.0, -1.0], [1.0, -1.0]]
		var half_w := width * 0.5
		var half_d := depth * 0.5
		var reveal := 0.025
		for ci in range(corners.size()):
			var sx := float(corners[ci][0])
			var sz := float(corners[ci][1])
			var y := 1.90
			var block_index := 0
			while y < height - 0.30:
				var block_h := 0.48
				if y + block_h > height - 0.28:
					block_h = height - 0.28 - y
				if block_h < 0.14:
					break
				# Track the keep's inward batter so upper quoins stay seated.
				var t := clampf((y + block_h * 0.5) / height, 0.0, 1.0)
				var hw := maxf(half_w - batter * t * 0.5, 0.4)
				var hd := maxf(half_d - batter * t * 0.5, 0.4)
				# Alternate the long face between the +X and +Z returns. Both
				# outer faces stay exactly 0.025 m proud of the battered wall.
				var long_x := (block_index + ci) % 2 == 0
				var len_x := 0.58 if long_x else 0.32
				var len_z := 0.32 if long_x else 0.58
				_append_box(
					quoin_st,
					Vector3(
						sx * (hw + reveal - len_x * 0.5),
						y + block_h * 0.5,
						sz * (hd + reveal - len_z * 0.5)
					),
					Vector3(len_x, block_h - 0.012, len_z)
				)
				y += block_h
				block_index += 1
		# Protruding corner quoins read as a serrated sawtooth at close-up range
		# on the battered Keep; keep the clean brick corner while retaining the
		# parapet string-course and chamfered merlon caps below.

		# --- Projecting string course right beneath the battlements ----------
		var top_inset := batter * 0.5
		var band_half_w := maxf(half_w - top_inset, 0.4)
		var band_half_d := maxf(half_d - top_inset, 0.4)
		_add_mesh_instance(
			root,
			_build_rect_belt_course_mesh(
				band_half_w * 2.0, band_half_d * 2.0,
				0.24, 0.12, 0.05, band_half_w + 0.02, band_half_d + 0.02
			),
			stone,
			Vector3(0.0, height - 0.30, 0.0),
			"ParapetStringCourse",
			true
		)

		# --- Chamfered capstones over the core-built parapet merlons ---------
		var thickness := clampf(float(keep.get("thickness", 0.6)), 0.30, 0.70)
		var merlon_h := clampf(height / 18.0, 0.70, 1.40)
		var merlon_w := 1.15
		var merlon_d := thickness
		var step := merlon_w + 0.80
		var cap_st := SurfaceTool.new()
		cap_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var cap_y := height + merlon_h
		for side in range(4):
			var span := band_half_w if side < 2 else band_half_d
			var start := -span + merlon_w * 0.5 + 0.20
			var end := span - merlon_w * 0.5 - 0.20
			var centre_pos := start
			while centre_pos <= end:
				var up_pos := Vector3.ZERO
				var cap_size := Vector3.ZERO
				match side:
					0:  # north (+Z)
						up_pos = Vector3(
							centre_pos, cap_y + 0.05, band_half_d - merlon_d * 0.5
						)
						cap_size = Vector3(merlon_w + 0.12, 0.10, merlon_d + 0.08)
					1:  # south (-Z)
						up_pos = Vector3(
							centre_pos, cap_y + 0.05, -band_half_d + merlon_d * 0.5
						)
						cap_size = Vector3(merlon_w + 0.12, 0.10, merlon_d + 0.08)
					2:  # east (+X)
						up_pos = Vector3(
							band_half_w - merlon_d * 0.5, cap_y + 0.05, centre_pos
						)
						cap_size = Vector3(merlon_d + 0.08, 0.10, merlon_w + 0.12)
					_:  # west (-X)
						up_pos = Vector3(
							-band_half_w + merlon_d * 0.5, cap_y + 0.05, centre_pos
						)
						cap_size = Vector3(merlon_d + 0.08, 0.10, merlon_w + 0.12)
				# Broad lower lip plus a smaller upper stone = chamfered cap.
				_append_box(cap_st, up_pos, cap_size)
				_append_box(
					cap_st,
					up_pos + Vector3(0.0, 0.075, 0.0),
					Vector3(cap_size.x - 0.10, 0.05, cap_size.z - 0.10)
				)
				centre_pos += step
		_add_mesh_instance(
			root, cap_st.commit(), stone, Vector3.ZERO, "MerlonCaps", true
		)


## Phase 13A: site-matched foundation stone. The old pale near-white collar read
## as a bright skirt pasted onto the Welsh sandstone keep; this warm weathered
## fieldstone sits into each site's masonry palette.
func _ensure_plinth_material() -> void:
	if _plinth_material != null:
		return
	match _style_id:
		"edwardian_welsh":
			# Phase 42D: no-texture fallback stays the pale grey-buff Welsh
			# sandstone wall tone (8-10% darker for ground contact), never the
			# old warm orange-brown fieldstone that seamed against the tower.
			_plinth_material = _make_material(Color(0.53, 0.55, 0.55), 0.92, 0.0)
			_plinth_material.metallic_specular = 0.28
		"baltic_brick":
			# Weathered warm-grey foundation fieldstone.
			_plinth_material = _make_material(Color(0.46, 0.44, 0.41), 0.92, 0.0)
		_:
			_plinth_material = _make_material(STONE, 0.95, 0.0)
	_apply_stone_textures()


## Battered dressed-stone foundation plinth skirt beneath every non-Nordic keep
## (Edwardian Welsh Headland, Baltic etc.). Opus noted the Headland keep looked
## pasted onto the grass: a plinth +0.55 m wider than the footprint at its foot,
## tapering inward over 2.0 m and sunk 1.6 m into the hillside, anchors it
## massively into the terrain. Bohus keeps keep their granite footing untouched.
## The Edwardian Headland showcase has no `keep` element (its great gatehouse
## drums are the tallest mass), so when no keep exists the two largest towers
## receive the same grounding skirt.
func _add_keep_plinths(
	keeps: Array,
	style_id: String,
	_terrain_mesh: ArrayMesh = null,
	elements: Array = []
) -> void:
	if style_id == "nordic_granite":
		return
	_ensure_plinth_material()
	# Phase 27B: `_plinth_fallback_footprints()` synthesises a *rectangular*
	# skirt from the largest tower/gatehouse elements, so on the keep-less
	# Headland the two great gatehouse drums received a square plinth whose
	# corners (radius * sqrt(2) at the batter) poked out through the curved
	# drum flare as angular stone wedges. Resolve the round drums first and
	# drop any rectangular skirt that would intrude on one.
	var drums := _round_drum_footprints(elements)
	var footprints: Array = keeps.duplicate()
	if footprints.is_empty():
		footprints = _plinth_fallback_footprints(elements)
	for i in range(footprints.size()):
		var keep: Dictionary = footprints[i]
		var centre: Vector2 = keep["centre"]
		if _rect_plinth_clashes_with_drum(centre, drums):
			continue
		var width := maxf(float(keep.get("width", 12.0)), 3.0)
		var depth := maxf(float(keep.get("depth", 10.0)), 3.0)
		var base_y := float(keep.get("base_y", 0.0))
		var yaw := float(keep.get("yaw", 0.0))
		var root := Node3D.new()
		root.name = "KeepPlinth_%d" % i
		root.position = Vector3(centre.x, base_y, centre.y)
		root.rotation.y = yaw
		add_child(root)
		_detail_nodes.append(root)
		_add_mesh_instance(
			root,
			_build_plinth_mesh(width, depth, 2.0, 1.6, 0.55),
			_plinth_material,
			Vector3.ZERO,
			"Plinth",
			true
		)
		# Phase 45A: dressed chamfered belt-course collar (0.20 m tall, 0.11 m
		# proud) caps the flared skirt where it meets the vertical keep wall, so
		# the horizontal plinth seam reads as deliberate Edwardian stonework.
		_add_mesh_instance(
			root,
			_build_rect_belt_course_mesh(
				width + 0.10, depth + 0.10, 0.20, 0.11, 0.045,
				width * 0.5 + 0.02, depth * 0.5 + 0.02
			),
			_limestone_material,
			Vector3(0.0, 1.795, 0.0),
			"PlinthBeltCourse",
			true
		)

	# Phase 8B / Phase 13A: round drums and gatehouse drums get a battered
	# cylindrical plinth; square towers get a rectangular battered plinth rotated
	# to their orientation; D-shaped towers are skipped because a circular skirt
	# would overhang their flat rear gorge wall.
	for i in range(drums.size()):
		var drum: Dictionary = drums[i]
		var plan := str(drum.get("plan", "round"))
		if plan == "d_shaped":
			continue
		var centre: Vector2 = drum["centre"]
		var radius := maxf(float(drum.get("radius", 3.0)), 1.0)
		var base_y := float(drum.get("base_y", 0.0))
		var root := Node3D.new()
		root.name = "DrumPlinth_%d" % i
		root.position = Vector3(centre.x, base_y, centre.y)
		var plinth_mesh: ArrayMesh
		if plan == "square":
			root.rotation.y = deg_to_rad(float(drum.get("orientation_deg", 0.0)))
			plinth_mesh = _build_plinth_mesh(radius * 2.0, radius * 2.0, 2.4, 2.0, 0.85)
		else:
			plinth_mesh = _build_round_plinth_mesh(radius, 3.2, 2.4, 1.0)
		add_child(root)
		_detail_nodes.append(root)
		_add_mesh_instance(
			root,
			plinth_mesh,
			_plinth_material,
			Vector3.ZERO,
			"DrumPlinth",
			true
		)
		# Phase 45A: the same dressed belt-course collar, 0.11 m proud of the
		# plinth crown, hides the horizontal seam where the flared drum plinth
		# meets the vertical tower shaft in Headland Close-up.
		if plan == "square":
			_add_mesh_instance(
				root,
				_build_rect_belt_course_mesh(
					radius * 2.0 + 0.10, radius * 2.0 + 0.10, 0.20, 0.11, 0.045,
					radius + 0.02, radius + 0.02
				),
				_limestone_material,
				Vector3(0.0, 2.195, 0.0),
				"PlinthBeltCourse",
				true
			)
		else:
			_add_mesh_instance(
				root,
				_build_round_belt_course_mesh(radius + 0.42, radius + 0.02, 0.20, 0.11, 0.05),
				_limestone_material,
				Vector3(0.0, 2.995, 0.0),
				"PlinthBeltCourse",
				true
			)


## Tower and gatehouse drum footprints used for the battered plinths. Each entry
## carries its plan and orientation so round drums flare cylindrically while
## square towers get a rectangular skirt; D-shaped entries are filtered later.
func _round_drum_footprints(elements: Array) -> Array:
	var drums: Array = []
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var element: Dictionary = entry
		var kind := str(element.get("kind", ""))
		if not kind in ["tower", "round_tower", "gatehouse"]:
			continue
		var centre: Variant = _element_centre(element)
		if centre == null:
			continue
		var radius := float(element.get("radius", 0.0))
		if radius <= 0.0:
			radius = maxf(
				float(element.get("width", element.get("width_m", 6.0))),
				float(element.get("depth", element.get("depth_m", 6.0)))
			) * 0.5
		drums.append({
			"centre": centre,
			"radius": maxf(radius, 1.2),
			"base_y": float(element.get("base_y", element.get("y", 0.0))),
			"plan": str(element.get("plan", "round")),
			"orientation_deg": float(
				element.get("orientation_deg", element.get("yaw_deg", 0.0))
			),
		})
	return drums


## True when a rectangular plinth footprint centred on `centre` would intrude
## into a round drum's curved skirt. Phase 27B guard: the keep-less Headland
## synthesised square fallback skirts for its gatehouse drums, and the square
## corners (half-diagonal wider than the drum radius) jabbed out through the
## cylindrical batter as angular stone wedges. Any rectilinear skirt that
## reaches a round drum is now dropped instead.
func _rect_plinth_clashes_with_drum(centre: Vector2, drums: Array) -> bool:
	for drum in drums:
		if str(drum.get("plan", "round")) != "round":
			continue
		var drum_centre: Vector2 = drum["centre"]
		var drum_radius := maxf(float(drum.get("radius", 3.0)), 1.0)
		if centre.distance_to(drum_centre) < drum_radius + 2.0:
			return true
	return false


## 24-sided battered stone drum: `top_radius` hugs the tower foot, then the
## wall batters out to `bottom_radius` where it sinks `below_y` into the turf
## and rises `above_y` up the tower shaft. `flare` scales the extra batter.
func _build_round_plinth_mesh(
	radius: float, above_y: float, below_y: float, flare: float = 1.0
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 24
	# Phase 27B: the Phase 13A profile battered from radius + 1.90 m at the
	# ground to radius + 0.55 m at the coping, which read as a giant
	# overhanging saucer with a wide horizontal shelf where it met the tower
	# shaft. The spur now tapers smoothly from radius + 1.05 * flare at the
	# turf to a near-flush radius + 0.16 m at the coping, so it hugs the drum
	# while still grounding it massively into the hillside.
	var top_radius := radius + 0.16
	var bottom_radius := radius + 1.05 * maxf(flare, 0.1)
	var top_y := maxf(above_y, 0.4)
	var bottom_y := -maxf(below_y, 0.2)
	var batter_top_y := top_y - 0.36
	# Crisp sloped coping collar: the batter runs up to a 0.26 m proud ring,
	# then a short vertical fascia caps it with a dressed-stone lip.
	var collar_radius := top_radius + 0.26
	var collar_y := top_y - 0.12
	var bottom: Array = []
	var batter_top: Array = []
	var collar: Array = []
	for s in range(sides):
		var angle := TAU * float(s) / float(sides)
		var dir := Vector2(cos(angle), sin(angle))
		bottom.append(Vector3(dir.x * bottom_radius, bottom_y, dir.y * bottom_radius))
		batter_top.append(Vector3(dir.x * top_radius, batter_top_y, dir.y * top_radius))
		collar.append(Vector3(dir.x * collar_radius, collar_y, dir.y * collar_radius))
	# Battered side wall, one quad per facet. The outward normal leans out by the
	# batter angle so the wide flare catches raking sun.
	for s in range(sides):
		var nxt := (s + 1) % sides
		var mid_angle := TAU * (float(s) + 0.5) / float(sides)
		var outward := Vector3(cos(mid_angle), 0.0, sin(mid_angle))
		var batter := (bottom_radius - top_radius) / maxf(batter_top_y - bottom_y, 0.1)
		var normal := (outward + Vector3.UP * batter).normalized()
		var shade := 0.96 if s % 2 == 0 else 1.0
		var colour := Color(shade, shade, shade)
		var b0: Vector3 = bottom[s]
		var b1: Vector3 = bottom[nxt]
		var t0: Vector3 = batter_top[s]
		var t1: Vector3 = batter_top[nxt]
		_add_outward_tri(st, b0, t0, b1, normal, colour, colour, colour)
		_add_outward_tri(st, b1, t0, t1, normal, colour, colour, colour)
	# Sloped coping underside: flares out from the batter crown to the proud
	# collar lip, catching a bright stone highlight.
	for s in range(sides):
		var nxt := (s + 1) % sides
		var mid_angle := TAU * (float(s) + 0.5) / float(sides)
		var outward := Vector3(cos(mid_angle), 0.0, sin(mid_angle))
		var coping_normal := (outward + Vector3.UP * 0.55).normalized()
		var shade := 1.04 if s % 2 == 0 else 1.08
		var colour := Color(shade, shade, shade)
		var bt0: Vector3 = batter_top[s]
		var bt1: Vector3 = batter_top[nxt]
		var col0: Vector3 = collar[s]
		var col1: Vector3 = collar[nxt]
		_add_outward_tri(st, bt0, col0, bt1, coping_normal, colour, colour, colour)
		_add_outward_tri(st, bt1, col0, col1, coping_normal, colour, colour, colour)
	# Short vertical coping fascia from the collar lip to the top surface.
	for s in range(sides):
		var nxt := (s + 1) % sides
		var mid_angle := TAU * (float(s) + 0.5) / float(sides)
		var outward := Vector3(cos(mid_angle), 0.0, sin(mid_angle))
		var shade := 0.99 if s % 2 == 0 else 1.02
		var colour := Color(shade, shade, shade)
		var fas0: Vector3 = collar[s]
		var fas1: Vector3 = collar[nxt]
		var cap_top: Vector3 = fas0 + Vector3(0.0, top_y - collar_y, 0.0)
		var cap_next: Vector3 = fas1 + Vector3(0.0, top_y - collar_y, 0.0)
		_add_outward_tri(st, fas0, cap_top, fas1, outward, colour, colour, colour)
		_add_outward_tri(st, fas1, cap_top, cap_next, outward, colour, colour, colour)
	# Flat dressed coping surface caps the spur round the tower foot.
	var top_centre := Vector3(0.0, top_y, 0.0)
	for s in range(sides):
		var nxt := (s + 1) % sides
		var cap_s: Vector3 = collar[s] + Vector3(0.0, top_y - collar_y, 0.0)
		var cap_n: Vector3 = collar[nxt] + Vector3(0.0, top_y - collar_y, 0.0)
		_add_outward_tri(
			st, top_centre, cap_s, cap_n, Vector3.UP,
			Color(1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0)
		)
	# Buried bottom cap closes the shell.
	var bottom_centre := Vector3(0.0, bottom_y - 0.2, 0.0)
	for s in range(sides):
		var nxt := (s + 1) % sides
		_add_outward_tri(
			st, bottom_centre, bottom[s], bottom[nxt], Vector3.DOWN,
			Color(0.90, 0.90, 0.90), Color(0.90, 0.90, 0.90), Color(0.90, 0.90, 0.90)
		)
	st.generate_tangents()
	return st.commit()


## Phase 45A: a 24-sided chamfered stone belt-course collar. `base_radius` is
## the plinth crown it sits on, `inner_radius` the tower shaft it abuts; the
## band projects `proud` beyond the crown and chamfers back at top and bottom.
func _build_round_belt_course_mesh(
	base_radius: float, inner_radius: float, height: float, proud: float, chamfer: float
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 24
	var r_base := maxf(base_radius, 0.3)
	var r_inner := clampf(inner_radius, 0.1, r_base - 0.03)
	var r_mid := r_base + maxf(proud, 0.01)
	var r_low := r_base + maxf(proud, 0.01) * 0.55
	var h := maxf(height, 0.08)
	var c := clampf(chamfer, 0.005, h * 0.45)
	var rings: Array = [
		Vector2(r_low, 0.0),
		Vector2(r_mid, c),
		Vector2(r_mid, h - c),
		Vector2(r_low, h),
	]
	for ri in range(rings.size() - 1):
		var low: Vector2 = rings[ri]
		var high: Vector2 = rings[ri + 1]
		var dy := maxf(high.y - low.y, 1e-4)
		var slope := (low.x - high.x) / dy
		for s in range(sides):
			var nxt := (s + 1) % sides
			var a0 := TAU * float(s) / float(sides)
			var a1 := TAU * float(nxt) / float(sides)
			var mid_angle := TAU * (float(s) + 0.5) / float(sides)
			var dir := Vector3(cos(mid_angle), 0.0, sin(mid_angle))
			var normal := Vector3(dir.x, slope, dir.z).normalized()
			var shade := 0.97 if s % 2 == 0 else 1.0
			var colour := Color(shade, shade, shade)
			var l0 := Vector3(cos(a0) * low.x, low.y, sin(a0) * low.x)
			var l1 := Vector3(cos(a1) * low.x, low.y, sin(a1) * low.x)
			var u0 := Vector3(cos(a0) * high.x, high.y, sin(a0) * high.x)
			var u1 := Vector3(cos(a1) * high.x, high.y, sin(a1) * high.x)
			_add_outward_tri(st, l0, u0, l1, normal, colour, colour, colour)
			_add_outward_tri(st, l1, u0, u1, normal, colour, colour, colour)
	# Dress the visible top ring back to the tower shaft.
	var top_radius: float = rings[rings.size() - 1].x
	var top_y: float = rings[rings.size() - 1].y
	for s in range(sides):
		var nxt := (s + 1) % sides
		var a0 := TAU * float(s) / float(sides)
		var a1 := TAU * float(nxt) / float(sides)
		var o0 := Vector3(cos(a0) * top_radius, top_y, sin(a0) * top_radius)
		var o1 := Vector3(cos(a1) * top_radius, top_y, sin(a1) * top_radius)
		var i0 := Vector3(cos(a0) * r_inner, top_y, sin(a0) * r_inner)
		var i1 := Vector3(cos(a1) * r_inner, top_y, sin(a1) * r_inner)
		_add_outward_tri(
			st, o0, o1, i0, Vector3.UP,
			Color(1.02, 1.02, 1.02), Color(1.02, 1.02, 1.02), Color(1.02, 1.02, 1.02)
		)
		_add_outward_tri(
			st, o1, i1, i0, Vector3.UP,
			Color(1.02, 1.02, 1.02), Color(1.02, 1.02, 1.02), Color(1.02, 1.02, 1.02)
		)
	st.generate_tangents()
	return st.commit()


## Phase 45A: rectangular chamfered belt-course band for keeps and square
## towers. `inner_half_*` is the masonry face the band abuts; the top annulus is
## dressed back to it so no hollow shell edge is ever visible.
func _build_rect_belt_course_mesh(
	base_width: float,
	base_depth: float,
	height: float,
	proud: float,
	chamfer: float,
	inner_half_w: float,
	inner_half_d: float
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bw := maxf(base_width, 0.6) * 0.5
	var bd := maxf(base_depth, 0.6) * 0.5
	var p := maxf(proud, 0.01)
	var h := maxf(height, 0.08)
	var c := clampf(chamfer, 0.005, h * 0.45)
	var iw := clampf(inner_half_w, 0.1, bw - 0.03)
	var id := clampf(inner_half_d, 0.1, bd - 0.03)
	# (half_w, half_d, y) for the chamfered outer profile.
	var rings: Array = [
		Vector3(bw + p * 0.55, bd + p * 0.55, 0.0),
		Vector3(bw + p, bd + p, c),
		Vector3(bw + p, bd + p, h - c),
		Vector3(bw + p * 0.55, bd + p * 0.55, h),
	]
	for ri in range(rings.size() - 1):
		var low: Vector3 = rings[ri]
		var high: Vector3 = rings[ri + 1]
		var dy := maxf(high.z - low.z, 1e-4)
		var sx := (low.x - high.x) / dy
		var sz := (low.y - high.y) / dy
		var shade := 0.97 if ri % 2 == 0 else 1.0
		var colour := Color(shade, shade, shade)
		# +X / -X faces.
		_add_flat_quad(
			st,
			Vector3(low.x, low.z, -low.y), Vector3(low.x, low.z, low.y),
			Vector3(high.x, high.z, high.y), Vector3(high.x, high.z, -high.y),
			Vector3(1.0, sx, 0.0).normalized()
		)
		_add_flat_quad(
			st,
			Vector3(-low.x, low.z, low.y), Vector3(-low.x, low.z, -low.y),
			Vector3(-high.x, high.z, -high.y), Vector3(-high.x, high.z, high.y),
			Vector3(-1.0, sx, 0.0).normalized()
		)
		# +Z / -Z faces.
		_add_flat_quad(
			st,
			Vector3(low.x, low.z, low.y), Vector3(-low.x, low.z, low.y),
			Vector3(-high.x, high.z, high.y), Vector3(high.x, high.z, high.y),
			Vector3(0.0, sz, 1.0).normalized()
		)
		_add_flat_quad(
			st,
			Vector3(-low.x, low.z, -low.y), Vector3(low.x, low.z, -low.y),
			Vector3(high.x, high.z, -high.y), Vector3(-high.x, high.z, -high.y),
			Vector3(0.0, sz, -1.0).normalized()
		)
	# Top annulus dressed back to the wall footprint.
	var top: Vector3 = rings[rings.size() - 1]
	var up := Vector3.UP
	_add_flat_quad(
		st,
		Vector3(-top.x, top.z, top.y), Vector3(top.x, top.z, top.y),
		Vector3(iw, top.z, id), Vector3(-iw, top.z, id), up
	)
	_add_flat_quad(
		st,
		Vector3(top.x, top.z, -top.y), Vector3(-top.x, top.z, -top.y),
		Vector3(-iw, top.z, -id), Vector3(iw, top.z, -id), up
	)
	_add_flat_quad(
		st,
		Vector3(top.x, top.z, top.y), Vector3(top.x, top.z, -top.y),
		Vector3(iw, top.z, -id), Vector3(iw, top.z, id), up
	)
	_add_flat_quad(
		st,
		Vector3(-top.x, top.z, -top.y), Vector3(-top.x, top.z, top.y),
		Vector3(-iw, top.z, id), Vector3(-iw, top.z, -id), up
	)
	st.generate_tangents()
	return st.commit()


## Largest non-Nordic tower/gatehouse footprints, used only when a showcase has
## no explicit keep so the dominant mass still sits on a battered stone skirt.
func _plinth_fallback_footprints(elements: Array) -> Array:
	var towers: Array = []
	for entry in elements:
		if not (entry is Dictionary):
			continue
		var element: Dictionary = entry
		if not str(element.get("kind", "")) in ["tower", "round_tower", "gatehouse"]:
			continue
		var centre: Variant = _element_centre(element)
		if centre == null:
			continue
		var radius := maxf(float(element.get("radius", 3.0)), 1.5)
		towers.append({
			"centre": centre,
			"base_y": float(element.get("base_y", 0.0)),
			"width": radius * 2.0,
			"depth": radius * 2.0,
			"yaw": 0.0,
			"height": float(element.get("height", 10.0)),
		})
	towers.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var a_mass := float(a.get("width", 0.0)) * float(a.get("height", 0.0))
			var b_mass := float(b.get("width", 0.0)) * float(b.get("height", 0.0))
			if not is_equal_approx(a_mass, b_mass):
				return a_mass > b_mass
			var a_centre: Vector2 = a.get("centre", Vector2.ZERO)
			var b_centre: Vector2 = b.get("centre", Vector2.ZERO)
			return a_centre.x * 31.0 + a_centre.y * 17.0 < b_centre.x * 31.0 + b_centre.y * 17.0
	)
	return towers.slice(0, mini(2, towers.size()))


## Solid battered plinth frustum: `batter` wider at the sunk base than the keep
## footprint, tapering back nearly flush at `height` above the keep's base.
func _build_plinth_mesh(
	width: float, depth: float, height: float, sink: float, batter: float
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bottom_y := -maxf(sink, 0.0)
	var top_y := maxf(height, 0.5)
	var half_w_bottom := maxf(width, 0.5) * 0.5 + batter
	var half_d_bottom := maxf(depth, 0.5) * 0.5 + batter
	var half_w_top := maxf(width, 0.5) * 0.5 + 0.05
	var half_d_top := maxf(depth, 0.5) * 0.5 + 0.05
	var b0 := Vector3(-half_w_bottom, bottom_y, -half_d_bottom)
	var b1 := Vector3(half_w_bottom, bottom_y, -half_d_bottom)
	var b2 := Vector3(half_w_bottom, bottom_y, half_d_bottom)
	var b3 := Vector3(-half_w_bottom, bottom_y, half_d_bottom)
	var t0 := Vector3(-half_w_top, top_y, -half_d_top)
	var t1 := Vector3(half_w_top, top_y, -half_d_top)
	var t2 := Vector3(half_w_top, top_y, half_d_top)
	var t3 := Vector3(-half_w_top, top_y, half_d_top)
	var interior := Vector3(0.0, top_y * 0.25, 0.0)
	_add_solid_quad(st, b0, b1, b2, b3, interior)
	_add_solid_quad(st, t0, t1, t2, t3, interior)
	_add_solid_quad(st, b0, b1, t1, t0, interior)
	_add_solid_quad(st, b1, b2, t2, t1, interior)
	_add_solid_quad(st, b2, b3, t3, t2, interior)
	_add_solid_quad(st, b3, b0, t0, t3, interior)
	st.generate_tangents()
	return st.commit()


## Tapered stone buttress: a convex wedge whose front batter runs from
## `base_depth` at the grounded foot to `top_depth` at the head. The back face
## stays flat for the full height so it sits flush against the curtain wall.
func _build_buttress_mesh(
	width: float, height: float, base_depth: float, top_depth: float, sink: float
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := maxf(width, 0.2) * 0.5
	height = maxf(height, 0.5)
	var b0 := Vector3(-half_w, -sink, 0.0)
	var b1 := Vector3(half_w, -sink, 0.0)
	var b2 := Vector3(half_w, -sink, base_depth)
	var b3 := Vector3(-half_w, -sink, base_depth)
	var t0 := Vector3(-half_w, height, 0.0)
	var t1 := Vector3(half_w, height, 0.0)
	var t2 := Vector3(half_w, height, top_depth)
	var t3 := Vector3(-half_w, height, top_depth)
	# Exact flat face normals: the front batter leans between the grounded foot
	# and the head, so the centroid-derived normal would tilt off the face and
	# shimmer under the wall's normal-mapped masonry.
	var front_n := Vector3(0.0, base_depth - top_depth, height + sink).normalized()
	_add_flat_quad(st, b0, b1, b2, b3, Vector3.DOWN)
	_add_flat_quad(st, t0, t1, t2, t3, Vector3.UP)
	_add_flat_quad(st, b0, b1, t1, t0, Vector3(0.0, 0.0, -1.0))
	_add_flat_quad(st, b3, b2, t2, t3, front_n)
	_add_flat_quad(st, b0, b3, t3, t0, Vector3(-1.0, 0.0, 0.0))
	_add_flat_quad(st, b1, b2, t2, t1, Vector3(1.0, 0.0, 0.0))
	st.generate_tangents()
	return st.commit()


## Lived-in courtyard props: deterministic barrel clusters, supply crates and a
## timber-roofed stone wellhead, terrain-seated so nothing floats. Bohus also
## gets a weathered timber jetty down at the southern shallow cove.
func _add_courtyard_props(
	elements: Array, towers: Array, keeps: Array, style_id: String, terrain_mesh: ArrayMesh
) -> void:
	var scene_centre := Vector2.ZERO
	var anchors := 0
	for tower in towers:
		scene_centre += tower["centre"]
		anchors += 1
	for keep in keeps:
		scene_centre += keep["centre"]
		anchors += 1
	if anchors == 0:
		for wall in _collect_walls(elements):
			scene_centre += wall["centre"]
			anchors += 1
	if anchors == 0:
		scene_centre = Vector2.ZERO
	else:
		scene_centre /= float(anchors)

	var candidates: Array[Vector2] = []
	for ki in range(keeps.size()):
		var keep: Dictionary = keeps[ki]
		var centre: Vector2 = keep["centre"]
		var reach := (
			maxf(float(keep.get("width", 12.0)), float(keep.get("depth", 10.0))) * 0.5 + 4.5
		)
		for j in range(3):
			var a := float(ki) * 1.9 + float(j) * 2.1 + 0.35
			candidates.append(centre + Vector2(cos(a), sin(a)) * reach)
	if style_id == "nordic_granite":
		# Just west of the *Konsten* coping, the working yard of the reservoir.
		candidates.append(Vector2(9.0, -10.0))
		candidates.append(Vector2(9.0, -3.2))
	for ti in range(towers.size()):
		var tower: Dictionary = towers[ti]
		var centre: Vector2 = tower["centre"]
		var inward := scene_centre - centre
		if inward.length_squared() < 0.01:
			continue
		inward = inward.normalized()
		candidates.append(centre + inward * (float(tower["radius"]) + 3.6))
	candidates.append(scene_centre + Vector2(4.5, 3.5))
	candidates.append(scene_centre + Vector2(-5.0, 2.5))

	var placed := 0
	for candidate in candidates:
		if placed >= 4:
			break
		if not _prop_spot_clear(candidate, towers, keeps, style_id):
			continue
		var ground_y := _sample_terrain_y(candidate, terrain_mesh)
		if style_id == "nordic_granite" and ground_y < 0.8:
			continue
		_add_prop_vignette(candidate, ground_y, placed)
		placed += 1

	if style_id == "nordic_granite":
		_add_river_jetty()


## True when a courtyard prop anchor is clear of tower drums, keep footprints and
## the *Konsten* reservoir, so no vignette pokes through masonry or water.
func _prop_spot_clear(
	point: Vector2, towers: Array, keeps: Array, style_id: String
) -> bool:
	for tower in towers:
		var centre: Vector2 = tower["centre"]
		if point.distance_to(centre) < maxf(float(tower["radius"]), 1.2) + 2.0:
			return false
	for keep in keeps:
		var centre: Vector2 = keep["centre"]
		var yaw := float(keep.get("yaw", 0.0))
		var local := (point - centre).rotated(-yaw)
		var half_w := maxf(float(keep.get("width", 12.0)), 1.0) * 0.5 + 1.2
		var half_d := maxf(float(keep.get("depth", 10.0)), 1.0) * 0.5 + 1.2
		if absf(local.x) < half_w and absf(local.y) < half_d:
			return false
	if style_id == "nordic_granite":
		# *Konsten* basin footprint (22 x 15 m centred at 23, -10) plus coping.
		if absf(point.x - 23.0) < 12.0 and absf(point.y + 10.0) < 8.4:
			return false
	return true


## One themed courtyard vignette: barrels and crates, or a timber-roofed well.
func _add_prop_vignette(position: Vector2, ground_y: float, index: int) -> void:
	var root := Node3D.new()
	root.name = "PropVignette_%d" % index
	root.position = Vector3(position.x, ground_y, position.y)
	root.rotation.y = fmod(float(index) * 0.9 + position.x * 0.11, TAU)
	add_child(root)
	_detail_nodes.append(root)
	if index % 3 == 2:
		_add_wellhead(root)
	else:
		_add_barrels(root, 3 + index % 2)
		_add_supply_crates(root, 1 + index % 2)


## A cluster of hooped oak barrels. `count` is capped by the authored offsets so
## the cluster keeps a natural irregularity instead of a grid.
func _add_barrels(root: Node3D, count: int) -> void:
	var body := CylinderMesh.new()
	body.top_radius = 0.30
	body.bottom_radius = 0.28
	body.height = 0.92
	body.radial_segments = 12
	body.rings = 1
	var hoop := CylinderMesh.new()
	hoop.top_radius = 0.315
	hoop.bottom_radius = 0.30
	hoop.height = 0.08
	hoop.radial_segments = 12
	hoop.rings = 1
	var offsets := [
		Vector2(0.0, 0.0),
		Vector2(0.78, 0.16),
		Vector2(0.16, 0.82),
		Vector2(0.94, 0.88),
	]
	for i in range(mini(count, offsets.size())):
		var off: Vector2 = offsets[i]
		var barrel := Node3D.new()
		barrel.position = Vector3(off.x, 0.0, off.y)
		barrel.rotation = Vector3(0.0, float(i) * 1.1, (float(i) - 1.5) * 0.035)
		root.add_child(barrel)
		_add_mesh_instance(
			barrel, body, _timber_material, Vector3(0.0, 0.46, 0.0), "Barrel", true
		)
		_add_mesh_instance(
			barrel, hoop, _iron_material, Vector3(0.0, 0.24, 0.0), "HoopLow", true
		)
		_add_mesh_instance(
			barrel, hoop, _iron_material, Vector3(0.0, 0.68, 0.0), "HoopHigh", true
		)


## Timber supply crates with iron banding, sometimes stacked two high.
func _add_supply_crates(root: Node3D, count: int) -> void:
	var crate := BoxMesh.new()
	crate.size = Vector3(0.78, 0.62, 0.78)
	var band := BoxMesh.new()
	band.size = Vector3(0.82, 0.07, 0.10)
	for i in range(count):
		var pos := Vector3(1.65 + float(i) * 0.86, 0.31 + float(i % 2) * 0.63, 0.12)
		var node := _add_mesh_instance(root, crate, _timber_material, pos, "Crate_%d" % i, true)
		node.rotation.y = float(i) * 0.37
		for b in range(2):
			_add_mesh_instance(
				node,
				band,
				_iron_material,
				Vector3(0.0, -0.16 + float(b) * 0.32, 0.40),
				"Band_%d" % b,
				true
			)


## A small stone wellhead with a dark water disc, timber posts, a winch beam and
## a pitched slate hood — the lived-in focal point of a working ward.
func _add_wellhead(root: Node3D) -> void:
	var kerb := CylinderMesh.new()
	kerb.top_radius = 0.95
	kerb.bottom_radius = 1.0
	kerb.height = 1.0
	kerb.radial_segments = 16
	kerb.rings = 1
	_add_mesh_instance(root, kerb, _stone_material, Vector3(0.0, 0.5, 0.0), "WellKerb", true)
	var water := CylinderMesh.new()
	water.top_radius = 0.72
	water.bottom_radius = 0.72
	water.height = 0.06
	water.radial_segments = 16
	water.rings = 1
	_add_mesh_instance(
		root, water, _window_dark_material, Vector3(0.0, 1.0, 0.0), "WellWater", false
	)
	var post := BoxMesh.new()
	post.size = Vector3(0.14, 1.7, 0.14)
	_add_mesh_instance(root, post, _timber_material, Vector3(-0.86, 1.85, 0.0), "PostL", true)
	_add_mesh_instance(root, post, _timber_material, Vector3(0.86, 1.85, 0.0), "PostR", true)
	var beam := BoxMesh.new()
	beam.size = Vector3(1.9, 0.14, 0.14)
	_add_mesh_instance(root, beam, _timber_dark_material, Vector3(0.0, 2.2, 0.0), "Winch", true)
	var hood := _build_hipped_roof(2.3, 1.6, 0.75)
	_add_mesh_instance(root, hood, _slate_material, Vector3(0.0, 2.7, 0.0), "WellHood", true)


## Weathered timber river jetty at the southern shallow cove of Bagaholmen:
## planked deck held 0.55 m over the water on pilings driven below the waterline,
## with mooring bollards and a small glowing lantern post at the tip.
func _add_river_jetty() -> void:
	var root := Node3D.new()
	root.name = "RiverJetty"
	root.position = Vector3(18.0, 0.55, 44.0)
	root.rotation.y = deg_to_rad(18.0)
	add_child(root)
	_detail_nodes.append(root)

	var plank := BoxMesh.new()
	plank.size = Vector3(2.6, 0.10, 0.62)
	for i in range(12):
		_add_mesh_instance(
			root,
			plank,
			_timber_material,
			Vector3(0.0, 0.0, -0.9 + float(i) * 0.70),
			"Plank_%d" % i,
			true
		)

	var stringer := BoxMesh.new()
	stringer.size = Vector3(0.16, 0.22, 8.6)
	_add_mesh_instance(
		root, stringer, _timber_dark_material, Vector3(-1.15, -0.16, 3.0), "StringerL", true
	)
	_add_mesh_instance(
		root, stringer, _timber_dark_material, Vector3(1.15, -0.16, 3.0), "StringerR", true
	)

	var piling := CylinderMesh.new()
	piling.top_radius = 0.14
	piling.bottom_radius = 0.17
	piling.height = 3.4
	piling.radial_segments = 8
	piling.rings = 1
	for px in [-1.15, 1.15]:
		for pz in [0.0, 3.0, 6.0]:
			_add_mesh_instance(
				root, piling, _timber_dark_material, Vector3(px, -1.65, pz), "Piling", true
			)

	var bollard := CylinderMesh.new()
	bollard.top_radius = 0.14
	bollard.bottom_radius = 0.16
	bollard.height = 0.55
	bollard.radial_segments = 8
	bollard.rings = 1
	for bz in [2.3, 5.4]:
		for bx in [-1.1, 1.1]:
			_add_mesh_instance(
				root, bollard, _iron_material, Vector3(bx, 0.33, bz), "Bollard", true
			)

	# Small glowing lantern post at the jetty tip.
	var post := BoxMesh.new()
	post.size = Vector3(0.14, 1.8, 0.14)
	_add_mesh_instance(
		root, post, _timber_dark_material, Vector3(1.05, 0.9, 7.0), "LanternPost", true
	)
	var lamp_cap := CylinderMesh.new()
	lamp_cap.top_radius = 0.10
	lamp_cap.bottom_radius = 0.22
	lamp_cap.height = 0.12
	lamp_cap.radial_segments = 8
	lamp_cap.rings = 1
	_add_mesh_instance(
		root, lamp_cap, _iron_material, Vector3(1.05, 2.14, 7.0), "LanternCap", true
	)
	var lamp := CylinderMesh.new()
	lamp.top_radius = 0.15
	lamp.bottom_radius = 0.18
	lamp.height = 0.32
	lamp.radial_segments = 8
	lamp.rings = 1
	_add_mesh_instance(
		root, lamp, _lantern_glass_material, Vector3(1.05, 1.92, 7.0), "LanternGlass", false
	)
	var light := OmniLight3D.new()
	light.name = "JettyGlow"
	light.position = Vector3(1.05, 1.92, 7.0)
	light.light_color = Color(1.0, 0.70, 0.34)
	light.light_energy = 1.3
	light.omni_range = 7.0
	light.omni_attenuation = 1.6
	light.shadow_enabled = false
	root.add_child(light)

	_add_moored_rowboat(root)


## Phase 21B: a small weathered oak rowboat tied up alongside the jetty planks.
## The hull is a five-station lofted shell (flat bottom, flared topsides, rising
## sheer at bow and stern) so it floats with a believable rocker instead of
## reading as a floating box. Two thwarts and a shipped oar finish the vignette.
## Everything is deterministic: no RNG, no new lights.
func _add_moored_rowboat(jetty_root: Node3D) -> void:
	var boat := Node3D.new()
	boat.name = "MooredRowboat"
	# Sits outboard of the east pilings, parallel to the jetty, floating on the
	# modelled water plane (the jetty deck rides 0.55 m above it) with ~7 cm of
	# hull below the waterline so she sits in the river, not on top of it.
	boat.position = Vector3(2.15, -0.62, 3.1)
	boat.rotation.y = deg_to_rad(-7.0)
	# Phase 22B: 1.5x so the rowboat reads clearly beside the Bohus jetty in
	# Hero Summer instead of shrinking into a few planks at distance.
	boat.scale = Vector3(1.5, 1.5, 1.5)
	jetty_root.add_child(boat)

	var hull_material := _make_material(Color(0.30, 0.23, 0.17), 0.96, 0.0)
	# Dark, rain-soaked weathered oak rather than fresh planking.
	hull_material.metallic_specular = 0.18
	var hull := _build_rowboat_hull(2.85, 1.02, 0.42)
	_add_mesh_instance(boat, hull, hull_material, Vector3.ZERO, "Hull", true)

	# Gunwale rails: two thin capping strakes tracing the sheer line.
	var rail := BoxMesh.new()
	rail.size = Vector3(0.055, 0.075, 1.62)
	for side in [-1.0, 1.0]:
		var rail_instance := _add_mesh_instance(
			boat,
			rail,
			_timber_dark_material,
			Vector3(float(side) * 0.50, 0.44, 0.0),
			"Gunwale",
			true
		)
		rail_instance.rotation.z = float(side) * deg_to_rad(2.0)

	# Two rowing thwarts across the beam.
	var thwart := BoxMesh.new()
	thwart.size = Vector3(0.92, 0.055, 0.24)
	for tz in [-0.55, 0.62]:
		_add_mesh_instance(
			boat, thwart, _timber_material, Vector3(0.0, 0.40, tz), "Thwart", true
		)

	var thwart_riser := BoxMesh.new()
	thwart_riser.size = Vector3(0.09, 0.24, 0.09)
	for tz in [-0.55, 0.62]:
		for side in [-1.0, 1.0]:
			_add_mesh_instance(
				boat,
				thwart_riser,
				_timber_dark_material,
				Vector3(float(side) * 0.38, 0.28, tz),
				"ThwartRiser",
				false
			)

	# A single oar shipped across the thwarts, blade over the stern.
	var oar_shaft := BoxMesh.new()
	oar_shaft.size = Vector3(0.055, 0.05, 1.95)
	var oar := _add_mesh_instance(
		boat, oar_shaft, _timber_material, Vector3(0.22, 0.46, 0.12), "Oar", true
	)
	oar.rotation.y = deg_to_rad(11.0)
	oar.rotation.x = deg_to_rad(4.0)
	var oar_blade := BoxMesh.new()
	oar_blade.size = Vector3(0.145, 0.022, 0.52)
	var blade := _add_mesh_instance(
		boat, oar_blade, _timber_material, Vector3(0.34, 0.47, 1.01), "OarBlade", true
	)
	blade.rotation.y = deg_to_rad(11.0)

	# Mooring line: a slim dark rope from the bow up toward the jetty bollard.
	var rope := CylinderMesh.new()
	rope.top_radius = 0.022
	rope.bottom_radius = 0.022
	rope.height = 1.15
	rope.radial_segments = 6
	rope.rings = 1
	var rope_instance := _add_mesh_instance(
		boat, rope, _timber_dark_material, Vector3(-0.42, 0.16, -1.32), "MooringLine", false
	)
	rope_instance.rotation = Vector3(deg_to_rad(38.0), 0.0, deg_to_rad(-24.0))


## Solid lofted rowboat hull: five cross-sections, each a four-point ring at the
## keel and the gunwale. Widths taper to a fine bow and a tucked stern while the
## keel and sheer both rise at the ends, giving the hull a real rocker.
func _build_rowboat_hull(length: float, beam: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# x: station position along the hull, y: half-beam fraction, z: rise fraction.
	var stations: Array[Vector3] = [
		Vector3(-0.500, 0.36, 0.62),
		Vector3(-0.285, 0.82, 0.26),
		Vector3(0.000, 1.00, 0.00),
		Vector3(0.300, 0.84, 0.20),
		Vector3(0.500, 0.32, 0.74),
	]
	var rings: Array = []
	for station in stations:
		var z := station.x * length
		var half := station.y * beam * 0.5
		var rise := station.z * depth
		var keel_y := rise * 0.55
		rings.append({
			"bl": Vector3(-half, keel_y, z),
			"br": Vector3(half, keel_y, z),
			"tr": Vector3(half * 1.06, rise + depth, z),
			"tl": Vector3(-half * 1.06, rise + depth, z),
		})
	var interior := Vector3(0.0, depth * 0.32, 0.0)
	for i in range(rings.size() - 1):
		var a: Dictionary = rings[i]
		var b: Dictionary = rings[i + 1]
		# Bottom, starboard topside, port topside, then the closed deck plane.
		_add_solid_quad(st, a["bl"], b["bl"], b["br"], a["br"], interior)
		_add_solid_quad(st, a["br"], b["br"], b["tr"], a["tr"], interior)
		_add_solid_quad(st, a["tl"], b["tl"], b["bl"], a["bl"], interior)
		_add_solid_quad(st, a["tl"], b["tl"], b["tr"], a["tr"], interior)
	var stern: Dictionary = rings[0]
	var bow: Dictionary = rings[rings.size() - 1]
	_add_solid_quad(st, stern["br"], stern["bl"], stern["tl"], stern["tr"], interior)
	_add_solid_quad(st, bow["bl"], bow["br"], bow["tr"], bow["tl"], interior)
	st.generate_tangents()
	return st.commit()


## Nearest terrain vertex height at a plan point. Falls back to 0.0 when no
## terrain mesh is supplied (headless contract tests).
func _sample_terrain_y(point: Vector2, terrain_mesh: ArrayMesh) -> float:
	if terrain_mesh == null or terrain_mesh.get_surface_count() == 0:
		return 0.0
	var arrays: Array = terrain_mesh.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_VERTEX:
		return 0.0
	var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	if not (verts is PackedVector3Array):
		return 0.0
	var best := INF
	var best_y := 0.0
	for vertex in (verts as PackedVector3Array):
		var dx := vertex.x - point.x
		var dz := vertex.z - point.y
		var distance := dx * dx + dz * dz
		if distance < best:
			best = distance
			best_y = vertex.y
			if distance <= 0.01:
				break
	return best_y


## Straight wall runs collected from the published element list, with length,
## centre and section, for the window and buttress passes.
func _collect_walls(elements: Array) -> Array:
	var walls: Array = []
	for element in elements:
		if not (element is Dictionary):
			continue
		if str(element.get("kind", "")) != "wall":
			continue
		var start: Variant = element.get("start", null)
		var end: Variant = element.get("end", null)
		if not (start is Vector2) or not (end is Vector2):
			continue
		var start_point: Vector2 = start
		var end_point: Vector2 = end
		var length := start_point.distance_to(end_point)
		if length < 0.5:
			continue
		walls.append({
			"start": start_point,
			"end": end_point,
			"length": length,
			"centre": (start_point + end_point) * 0.5,
			"thickness": float(element.get("thickness", 1.0)),
			"base_y": float(element.get("base_y", 0.0)),
			"height": float(element.get("height", 6.0)),
			"range_centre": element.get("range_centre", null),
		})
	return walls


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
		_timber_material = _make_material(TIMBER, 0.88, 0.0)
	if _timber_dark_material == null:
		# Soffits, mullions, shutters and mast steps: deep weathered dark oak.
		_timber_dark_material = _make_material(TIMBER.darkened(0.42), 0.90, 0.0)
	if _gold_material == null:
		_gold_material = _make_material(GOLD, 0.34, 0.65)
	if _stone_material == null:
		_stone_material = _make_material(STONE, 0.95, 0.0)
	if _coping_material == null:
		# *Konsten*'s coping and inner basin walls: warm weathered grey stone.
		# Phase 15A grounds the old dark cool-grey Bohus granite to the same
		# limestone family as the merlon caps and kerbs, so the basin no longer
		# reads as a cool dark patch against the warm masonry palette.
		_coping_material = _make_material(Color(0.40, 0.39, 0.36), 0.92, 0.0)
	if _bohus_coping_material == null:
		# Phase 23B: Bohus's broad curtain-wall copings are local granite. A
		# dedicated material keeps the foreground wall-tops chiselled stone
		# instead of flat beige dressed-limestone slabs.
		_bohus_coping_material = _make_material(Color(0.58, 0.60, 0.62), 1.0, 0.0)
	if _limestone_material == null:
		_limestone_material = _make_material(LIMESTONE, 0.92, 0.0)
	if _cloth_material == null:
		_cloth_material = StandardMaterial3D.new()
		_cloth_material.vertex_color_use_as_albedo = true
		_cloth_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_cloth_material.roughness = 0.88
		_cloth_material.metallic = 0.0
	if _iron_material == null:
		# Dark hand-forged wrought iron for lantern brackets, caps and hoops.
		_iron_material = _make_material(Color(0.14, 0.14, 0.15), 0.5, 0.6)
	if _lantern_glass_material == null:
		# Warm amber glass core: emissive enough that AgX's soft shoulder and
		# the low HDR glow threshold turn it into a Tiny-Glade lantern dot
		# instead of a clipped white square.
		_lantern_glass_material = StandardMaterial3D.new()
		_lantern_glass_material.albedo_color = Color(1.0, 0.85, 0.55)
		_lantern_glass_material.roughness = 0.28
		_lantern_glass_material.metallic = 0.0
		_lantern_glass_material.emission_enabled = true
		_lantern_glass_material.emission = Color(1.0, 0.68, 0.26)
		_lantern_glass_material.emission_energy_multiplier = 3.2
	if _window_lit_material == null:
		# Daylight leaded glass: deep dark reflective glazing with no artificial
		# daytime orange glow (just a faint warm interior tone vs unlit panes).
		_window_lit_material = StandardMaterial3D.new()
		_window_lit_material.albedo_color = Color(0.024, 0.024, 0.026)
		_window_lit_material.roughness = 0.15
		_window_lit_material.metallic = 0.08
		_window_lit_material.metallic_specular = 0.48
		_window_lit_material.emission_enabled = false
	if _window_dark_material == null:
		# Unlit leaded glass: deep dark charcoal-blue glazing with subtle specular.
		_window_dark_material = StandardMaterial3D.new()
		_window_dark_material.albedo_color = Color(0.018, 0.024, 0.034)
		_window_dark_material.roughness = 0.14
		_window_dark_material.metallic = 0.08
		_window_dark_material.metallic_specular = 0.50
	if _window_recess_material == null:
		# Deep unlit gun-chamber / reveal shadow cavity: dead matte near-black
		# with zero specular so stone embrasures read as deep holes in the wall.
		_window_recess_material = _make_material(Color(0.006, 0.007, 0.009), 1.0, 0.0)
		_window_recess_material.metallic_specular = 0.0
	if _ridge_lead_material == null:
		# Phase 45A: weathered dark lead/slate ridge roll capping the roof peak.
		_ridge_lead_material = _make_material(Color(0.15, 0.17, 0.19), 0.68, 0.18)
		_ridge_lead_material.metallic_specular = 0.38
	# Phase 14A: re-apply the shared ashlar relief after a fresh material build.
	_apply_stone_textures()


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
	instance.gi_mode = (
		GeometryInstance3D.GI_MODE_STATIC
		if cast_shadow
		else GeometryInstance3D.GI_MODE_DISABLED
	)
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
	for node in _lantern_nodes:
		node.visible = life_visible
	for node in _detail_nodes:
		node.visible = life_visible
	for node in _puff_nodes:
		node.visible = life_visible and not _reduced_motion
	# The *Konsten* reservoir is terrain-bound water, not a roof or banner, so
	# it stays present in every cutaway/view mode for the plan view.


func _clear() -> void:
	_banner_states.clear()
	_puff_states.clear()
	# Phase 38C: the basin nodes are about to be freed, so drop the cistern
	# handles too or a season change would touch a dead mesh instance.
	_cistern_surface = null
	_cistern_water_mat = null
	for list in [
		_roof_nodes,
		_banner_nodes,
		_chimney_nodes,
		_puff_nodes,
		_basin_nodes,
		_lantern_nodes,
		_detail_nodes
	]:
		for node in list:
			if is_instance_valid(node):
				remove_child(node)
				node.free()
		(list as Array).clear()


var _decal_textures: Dictionary = {}


func _get_decal_texture(res_path: String) -> Texture2D:
	if _decal_textures.has(res_path):
		return _decal_textures[res_path]
	var tex: Texture2D = TEXTURE_LOADER.texture(res_path)
	_decal_textures[res_path] = tex
	return tex


func _spawn_wall_decal(
	parent: Node3D,
	tex: Texture2D,
	world_pos: Vector3,
	outward: Vector3,
	width: float,
	height: float,
	depth: float,
	albedo_mix: float,
	fade_dist: float
) -> void:
	var n := Vector3(outward.x, 0.0, outward.z)
	if n.length_squared() < 1e-4:
		return
	n = n.normalized()
	var z_axis := Vector3.DOWN
	var x_axis := n.cross(z_axis).normalized()
	var decal := Decal.new()
	decal.texture_albedo = tex
	decal.size = Vector3(width, depth, height)
	decal.albedo_mix = albedo_mix
	decal.normal_fade = 0.48
	decal.upper_fade = 0.22
	decal.lower_fade = 0.25
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = fade_dist
	decal.distance_fade_length = 30.0
	decal.transform = Transform3D(Basis(x_axis, n, z_axis), world_pos)
	parent.add_child(decal)


## Step 2B: deliberate, keep-core-driven architectural weathering decals.
## Places damp/moss bands along wall & tower bases and rainwater/soot streaks
## below wall parapets and tower eaves (window sill streaks are added in
## _add_window_assembly).
func _add_weathering_decals(elements: Array, towers: Array) -> void:
	var grime_tex := _get_decal_texture("res://assets/textures/decals/grime_streak.png")
	var base_tex := _get_decal_texture("res://assets/textures/decals/wall_base_moss.png")
	if grime_tex == null and base_tex == null:
		return

	var root := Node3D.new()
	root.name = "WeatheringDecals"
	add_child(root)
	_detail_nodes.append(root)

	# 1. Curtain wall bases (damp earth + moss) and upper parapet/cornice streaks.
	for wall in _collect_walls(elements):
		var start: Vector2 = wall["start"]
		var end: Vector2 = wall["end"]
		var length := float(wall["length"])
		var thickness := float(wall["thickness"])
		var base_y := float(wall["base_y"])
		var height := float(wall["height"])
		var dir := (end - start).normalized()
		var left_n := Vector3(-dir.y, 0.0, dir.x)
		var seg_count := maxi(1, int(round(length / 6.5)))
		var seg_w := (length / float(seg_count)) * 1.18

		for side_val in [-1.0, 1.0]:
			var side := float(side_val)
			var outward: Vector3 = left_n * side
			var offset_xz := Vector2(outward.x, outward.z) * (thickness * 0.5 + 0.20)
			for s in range(seg_count):
				var frac := (float(s) + 0.5) / float(seg_count)
				var pt := start.lerp(end, frac) + offset_xz
				if base_tex != null:
					_spawn_wall_decal(
						root,
						base_tex,
						Vector3(pt.x, base_y + 1.10, pt.y),
						outward,
						seg_w,
						2.45,
						1.40,
						0.78,
						155.0
					)
				if grime_tex != null and height >= 4.5:
					_spawn_wall_decal(
						root,
						grime_tex,
						Vector3(pt.x, base_y + height - 1.15, pt.y),
						outward,
						seg_w,
						2.35,
						1.30,
						0.60,
						145.0
					)

	# 2. Tower bases (damp moss ring) and under-eave runoff streaks.
	for tower in towers:
		var centre: Vector2 = tower["centre"]
		var radius := float(tower["radius"])
		var base_y := float(tower["base_y"])
		var top_y := float(tower["top"])
		var height := top_y - base_y
		var panels := 6
		var panel_w := (TAU * radius / float(panels)) * 1.32
		for p in range(panels):
			var ang := TAU * float(p) / float(panels)
			var outward := Vector3(cos(ang), 0.0, sin(ang))
			var px := centre.x + outward.x * (radius + 0.25)
			var pz := centre.y + outward.z * (radius + 0.25)
			if base_tex != null:
				_spawn_wall_decal(
					root,
					base_tex,
					Vector3(px, base_y + 1.15, pz),
					outward,
					panel_w,
					2.55,
					1.50,
					0.80,
					155.0
				)
			if grime_tex != null and height >= 5.0:
				_spawn_wall_decal(
					root,
					grime_tex,
					Vector3(px, top_y - 1.35, pz),
					outward,
					panel_w,
					2.70,
					1.50,
					0.64,
					145.0
				)


# ---------------------------------------------------------------------------
# Trakai Island Castle (Lithuanian Brick Gothic roofs, portal & Lake Galvė bridges)
# ---------------------------------------------------------------------------

func _ensure_trakai_materials() -> void:
	if _terracotta_roof_material == null:
		if ResourceLoader.exists("res://shaders/terracotta_roof.gdshader"):
			var sh := load("res://shaders/terracotta_roof.gdshader") as Shader
			if sh != null:
				var smat := ShaderMaterial.new()
				smat.shader = sh
				var tdir := "res://assets/textures/pbr/cc0_clay_roof_tiles_02/"
				smat.set_shader_parameter("albedo_tex", load(tdir + "albedo.png"))
				smat.set_shader_parameter("normal_tex", load(tdir + "normal.png"))
				smat.set_shader_parameter("roughness_tex", load(tdir + "roughness.png"))
				smat.set_shader_parameter("ao_tex", load(tdir + "ao.png"))
				smat.set_shader_parameter("height_tex", load(tdir + "height.png"))
				smat.set_shader_parameter("radial_cone", false)
				_terracotta_roof_material = smat
				var cmat := smat.duplicate() as ShaderMaterial
				cmat.set_shader_parameter("radial_cone", true)
				_terracotta_cone_material = cmat
		if _terracotta_roof_material == null:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.62, 0.22, 0.095)
			mat.roughness = 0.68
			mat.metallic = 0.0
			_terracotta_roof_material = mat
	if _trakai_brick_material == null:
		# Match masonry_simple's warm weathered red castle brick tone & scale
		# closely so the Donjon brick gables blend seamlessly into the tower.
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(1.16, 0.94, 0.82)
		bmat.roughness = 0.86
		bmat.metallic = 0.0
		bmat.metallic_specular = 0.32
		bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		bmat.uv1_triplanar = true
		bmat.uv1_world_triplanar = true
		bmat.uv1_scale = Vector3(0.35, 0.35, 0.35)
		var bdir := "res://assets/textures/pbr/cc0_castle_brick_02_red/"
		if ResourceLoader.exists(bdir + "albedo.png"):
			bmat.albedo_texture = load(bdir + "albedo.png") as Texture2D
		if ResourceLoader.exists(bdir + "normal.png"):
			bmat.normal_enabled = true
			bmat.normal_texture = load(bdir + "normal.png") as Texture2D
			bmat.normal_scale = 1.15
		if ResourceLoader.exists(bdir + "roughness.png"):
			bmat.roughness_texture = load(bdir + "roughness.png") as Texture2D
		_trakai_brick_material = bmat
	if _trakai_wood_material == null:
		var wmat := StandardMaterial3D.new()
		# Sun-bleached silver-grey northern oak tint (cools the warm brown
		# plank scan into authentic weathered lakeside bridge timber).
		wmat.albedo_color = Color(0.68, 0.72, 0.78)
		wmat.roughness = 0.92
		wmat.metallic = 0.0
		wmat.metallic_specular = 0.16
		wmat.uv1_triplanar = true
		wmat.uv1_world_triplanar = true
		wmat.uv1_scale = Vector3(0.32, 0.32, 0.32)
		var wdir := "res://assets/textures/pbr/cc0_weathered_brown_planks/"
		if ResourceLoader.exists(wdir + "albedo.png"):
			wmat.albedo_texture = load(wdir + "albedo.png") as Texture2D
		if ResourceLoader.exists(wdir + "normal.png"):
			wmat.normal_enabled = true
			wmat.normal_texture = load(wdir + "normal.png") as Texture2D
			wmat.normal_scale = 0.75
		if ResourceLoader.exists(wdir + "roughness.png"):
			wmat.roughness_texture = load(wdir + "roughness.png") as Texture2D
		if ResourceLoader.exists(wdir + "ao.png"):
			wmat.ao_enabled = true
			wmat.ao_texture = load(wdir + "ao.png") as Texture2D
			wmat.ao_light_affect = 0.62
		_trakai_wood_material = wmat


func _add_trakai_tower_roof(tower: Dictionary, index: int) -> float:
	_ensure_trakai_materials()
	var centre: Vector2 = tower["centre"]
	var radius := maxf(float(tower["radius"]), 1.2)
	var base_y := float(tower["base_y"])
	var height := maxf(float(tower["height"]), 2.0)
	var top_y := base_y + height
	var plan := str(tower.get("plan", "round"))

	var root := Node3D.new()
	root.name = "TrakaiTowerRoof_%d" % index
	# Seat slightly below wall head so the overhanging clay-tile eaves completely
	# cover any top-course rim cleanly.
	var seat_y := top_y - 0.15
	root.position = Vector3(centre.x, seat_y, centre.y)
	add_child(root)
	_roof_nodes.append(root)

	var cap_height := 0.0
	if plan == "square":
		# Square South Gatehouse: steep 4-sided terracotta hipped/pyramidal roof.
		var outer := radius * 2.0 + 1.05
		cap_height = maxf(radius * 1.42, 4.2)
		var hip := _build_hipped_roof(outer, outer, cap_height)
		_add_mesh_instance(root, hip, _terracotta_roof_material, Vector3.ZERO, "GatehouseRoof", true)
		var soffit := _build_roof_soffit(outer, outer)
		_add_mesh_instance(root, soffit, _trakai_wood_material, Vector3(0.0, -0.02, 0.0), "Soffit", false)
	else:
		# Round corner artillery towers: iconic steep terracotta clay-tile cones
		# overhanging the brick drum. The soffit is weathered oak: the old dark
		# oak sat in permanent shadow and read as a pitch-black ring.
		var cap_radius := radius + 0.58
		cap_height = maxf(radius * 1.52, 5.2)
		var shell := _build_ribbed_cap(cap_radius, cap_height, 32, false)
		var cone_mat: Material = _terracotta_cone_material if _terracotta_cone_material != null else _terracotta_roof_material
		_add_mesh_instance(root, shell, cone_mat, Vector3.ZERO, "ConeRoof", true)
		var eaves := CylinderMesh.new()
		eaves.top_radius = cap_radius
		eaves.bottom_radius = radius - 0.1
		eaves.height = 0.24
		eaves.radial_segments = 32
		eaves.rings = 1
		_add_mesh_instance(root, eaves, _trakai_wood_material, Vector3(0.0, -0.10, 0.0), "EavesSoffit", false)

	# Slender wrought-iron weathervane finial at apex.
	var spike := CylinderMesh.new()
	spike.top_radius = 0.022
	spike.bottom_radius = 0.055
	spike.height = 1.45
	spike.radial_segments = 6
	spike.rings = 1
	_add_mesh_instance(root, spike, _iron_material, Vector3(0.0, cap_height + 0.65, 0.0), "WeathervaneRod", false)
	var vane := BoxMesh.new()
	vane.size = Vector3(0.55, 0.20, 0.025)
	_add_mesh_instance(root, vane, _iron_material, Vector3(0.24, cap_height + 1.15, 0.0), "WeathervaneFlag", false)
	return seat_y + cap_height


func _add_trakai_donjon_roof(keep: Dictionary, index: int, terrain_mesh: ArrayMesh = null) -> float:
	_ensure_trakai_materials()
	var centre: Vector2 = keep["centre"]
	var base_y := float(keep.get("base_y", 0.0))
	var height := float(keep.get("height", 24.5))
	var width := maxf(float(keep.get("width", 9.4)), 4.0)
	var depth := maxf(float(keep.get("depth", 9.6)), 4.0)
	var ground_max := _keep_ground_max(keep, terrain_mesh)
	var top_y := maxf(base_y + height, ground_max + height)

	var root := Node3D.new()
	root.name = "TrakaiDonjonRoof_%d" % index
	# Seat below the keep parapet merlons so the solid brick gable and steep
	# terracotta slopes cleanly crown the Donjon with zero teeth poking through.
	var seat_y := top_y - 1.15
	root.position = Vector3(centre.x, seat_y, centre.y)
	add_child(root)
	_roof_nodes.append(root)

	var roof_h := 8.4
	var half_w := width * 0.5 + 0.42
	# Tuck the terracotta roof slopes cleanly INSIDE the raised brick gable walls
	# on the South/North ends (matching real Trakai's brick-framed Donjon gables).
	var half_d := depth * 0.5 - 0.08
	var brick_mat: Material = (
		_shared_masonry_material if _shared_masonry_material != null else _trakai_brick_material
	)

	# Two steep terracotta clay-tile gable roof slopes running N-S (ridge along Z).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p_sw := Vector3(-half_w, 0.0, half_d)
	var p_nw := Vector3(-half_w, 0.0, -half_d)
	var p_se := Vector3(half_w, 0.0, half_d)
	var p_ne := Vector3(half_w, 0.0, -half_d)
	var p_rs := Vector3(0.0, roof_h, half_d)
	var p_rn := Vector3(0.0, roof_h, -half_d)
	var n_west := Vector3(-roof_h, half_w, 0.0).normalized()
	var n_east := Vector3(roof_h, half_w, 0.0).normalized()
	# West slope
	st.set_normal(n_west); st.add_vertex(p_nw)
	st.set_normal(n_west); st.add_vertex(p_sw)
	st.set_normal(n_west); st.add_vertex(p_rs)
	st.set_normal(n_west); st.add_vertex(p_nw)
	st.set_normal(n_west); st.add_vertex(p_rs)
	st.set_normal(n_west); st.add_vertex(p_rn)
	# East slope
	st.set_normal(n_east); st.add_vertex(p_se)
	st.set_normal(n_east); st.add_vertex(p_ne)
	st.set_normal(n_east); st.add_vertex(p_rn)
	st.set_normal(n_east); st.add_vertex(p_se)
	st.set_normal(n_east); st.add_vertex(p_rn)
	st.set_normal(n_east); st.add_vertex(p_rs)
	_add_mesh_instance(root, st.commit(), _terracotta_roof_material, Vector3.ZERO, "GableSlopes", true)

	# Solid thick Gothic brick gable walls (South & North) using the EXACT same
	# masonry shader as the Donjon walls below, with explicit outward normals
	# and a 0.55 m parapet thickness rising slightly above the clay tiles.
	var gw := width * 0.5 + 0.04
	var gd := depth * 0.5 + 0.04
	var gable_h := roof_h + 0.35
	var gable_thick := 0.55
	for side_z: float in [-1.0, 1.0]:
		var z_out := side_z * gd
		var z_in := side_z * (gd - gable_thick)
		var n_out := Vector3(0.0, 0.0, side_z)
		var n_in := Vector3(0.0, 0.0, -side_z)
		var gst := SurfaceTool.new()
		gst.begin(Mesh.PRIMITIVE_TRIANGLES)
		# Outer triangle face (Godot clockwise front-face winding + outward normal!)
		var a := Vector3(-gw, 0.0, z_out)
		var b := Vector3(gw, 0.0, z_out)
		var c := Vector3(0.0, gable_h, z_out)
		if side_z > 0.0:
			gst.set_normal(n_out); gst.add_vertex(a)
			gst.set_normal(n_out); gst.add_vertex(c)
			gst.set_normal(n_out); gst.add_vertex(b)
		else:
			gst.set_normal(n_out); gst.add_vertex(b)
			gst.set_normal(n_out); gst.add_vertex(c)
			gst.set_normal(n_out); gst.add_vertex(a)
		# Inner triangle face (clockwise facing inward)
		var ai := Vector3(-gw, 0.0, z_in)
		var bi := Vector3(gw, 0.0, z_in)
		var ci := Vector3(0.0, gable_h, z_in)
		if side_z > 0.0:
			gst.set_normal(n_in); gst.add_vertex(bi)
			gst.set_normal(n_in); gst.add_vertex(ci)
			gst.set_normal(n_in); gst.add_vertex(ai)
		else:
			gst.set_normal(n_in); gst.add_vertex(ai)
			gst.set_normal(n_in); gst.add_vertex(ci)
			gst.set_normal(n_in); gst.add_vertex(bi)
		# Sloped brick coping edges (left & right rakes of the gable parapet)
		var n_left := Vector3(-gable_h, gw, 0.0).normalized()
		var n_right := Vector3(gable_h, gw, 0.0).normalized()
		for quad in [[a, c, ci, ai, n_left], [c, b, bi, ci, n_right]]:
			var q0: Vector3 = quad[0]; var q1: Vector3 = quad[1]
			var q2: Vector3 = quad[2]; var q3: Vector3 = quad[3]
			var qn: Vector3 = quad[4]
			gst.set_normal(qn); gst.add_vertex(q0)
			gst.set_normal(qn); gst.add_vertex(q1)
			gst.set_normal(qn); gst.add_vertex(q2)
			gst.set_normal(qn); gst.add_vertex(q0)
			gst.set_normal(qn); gst.add_vertex(q2)
			gst.set_normal(qn); gst.add_vertex(q3)
		_add_mesh_instance(root, gst.commit(), brick_mat, Vector3.ZERO, "BrickGable", true)

		_add_donjon_gable_face(root, brick_mat, gw, gable_h, z_out, side_z, gable_thick)
		# Horizontal brick cornice band at the base of the gable parapet.
		var cornice := BoxMesh.new()
		cornice.size = Vector3(width + 0.18, 0.20, 0.22)
		_add_mesh_instance(
			root, cornice, brick_mat,
			Vector3(0.0, 1.12, z_out + side_z * 0.07),
			"GableCornice", true
		)

	# Solid brick parapet skirt covering keep-core merlons around the eaves.
	var skirt := BoxMesh.new()
	skirt.size = Vector3(width + 0.08, 1.30, depth + 0.08)
	_add_mesh_instance(root, skirt, brick_mat, Vector3(0.0, 0.55, 0.0), "ParapetSkirt", true)

	# Ridge beam + dual wrought-iron finials at both gable peaks.
	var ridge := CylinderMesh.new()
	ridge.top_radius = 0.14
	ridge.bottom_radius = 0.14
	ridge.height = half_d * 2.0 + 0.2
	ridge.radial_segments = 8
	ridge.rings = 1
	var rnode := _add_mesh_instance(root, ridge, _terracotta_roof_material, Vector3(0.0, roof_h, 0.0), "RidgeCap", true)
	rnode.rotation.x = PI * 0.5
	for side_z: float in [-1.0, 1.0]:
		var rod := CylinderMesh.new()
		rod.top_radius = 0.02
		rod.bottom_radius = 0.045
		rod.height = 1.6
		rod.radial_segments = 6
		rod.rings = 1
		# Rises from the apex pinnacle's pyramid cap (_add_donjon_gable_face).
		_add_mesh_instance(
			root, rod, _iron_material,
			Vector3(0.0, gable_h + DONJON_PINNACLE_TOP + 0.6, side_z * (gd - gable_thick * 0.5)),
			"GableFinial", false
		)

	return seat_y + roof_h


## Height of the apex pinnacle (shaft + pyramid cap) above the gable apex.
const DONJON_PINNACLE_TOP := 1.55


## The Donjon's brick gable face as at Trakai: seven blind pointed niches
## climbing toward the apex between projecting pilasters, ventilation slits in
## the tallest, brick coping on both rakes, and square pinnacles at the apex
## and both gable feet. Local origin is the gable foot centre; the face is at
## z_out and side_z points outward.
func _add_donjon_gable_face(
	root: Node3D, brick_mat: Material, gw: float, gable_h: float,
	z_out: float, side_z: float, gable_thick: float
) -> void:
	var rake_y := func(x: float) -> float:
		return gable_h * (1.0 - absf(x) / gw)
	# Niches read as recessed by shadow: the same brick, darkened.
	var niche_mat := _trakai_brick_material.duplicate() as StandardMaterial3D
	niche_mat.albedo_color = Color(0.50, 0.40, 0.36)
	var slit_mat := StandardMaterial3D.new()
	slit_mat.albedo_color = Color(0.035, 0.03, 0.028)
	slit_mat.roughness = 0.95
	var yaw := 0.0 if side_z > 0.0 else PI
	var niche_floor := 1.45
	var pitch := 0.98
	var niche_w := 0.64
	for i in range(-3, 4):
		var x := float(i) * pitch
		var apex: float = minf(float(rake_y.call(absf(x) + niche_w * 0.5)) - 0.42, gable_h - 1.7)
		var head_h := niche_w * 0.866
		var body_h := apex - head_h - niche_floor
		if body_h < 0.15:
			continue
		var body := BoxMesh.new()
		body.size = Vector3(niche_w, body_h, 0.02)
		_add_mesh_instance(
			root, body, niche_mat,
			Vector3(x, niche_floor + body_h * 0.5, z_out + side_z * 0.012),
			"GableNiche", false
		)
		var head := _add_mesh_instance(
			root, _pointed_arch_mesh(niche_w, 0.02), niche_mat,
			Vector3(x, niche_floor + body_h, z_out + side_z * 0.012),
			"GableNicheHead", false
		)
		head.rotation.y = yaw
		if body_h > 2.0:
			var slit := BoxMesh.new()
			slit.size = Vector3(0.13, minf(0.9, body_h * 0.3), 0.03)
			_add_mesh_instance(
				root, slit, slit_mat,
				Vector3(x, niche_floor + body_h * 0.55, z_out + side_z * 0.03),
				"GableSlit", false
			)
	# Pilasters between and outside the niches, each stopped under the rake.
	var pil_w := pitch - niche_w
	for i in range(-3, 3):
		var px := (float(i) + 0.5) * pitch
		var top: float = float(rake_y.call(absf(px) + pil_w * 0.5)) - 0.12
		var ph := top - 1.2
		if ph < 0.3:
			continue
		var pil := BoxMesh.new()
		pil.size = Vector3(pil_w, ph, 0.16)
		_add_mesh_instance(
			root, pil, brick_mat,
			Vector3(px, 1.2 + ph * 0.5, z_out + side_z * 0.08),
			"GablePilaster", true
		)
	# Brick coping riding both rakes, proud of the face and the roof tiles.
	var rake_len := sqrt(gw * gw + gable_h * gable_h)
	var rake_ang := atan2(gable_h, gw)
	var z_mid := z_out - side_z * gable_thick * 0.5
	for sx: float in [-1.0, 1.0]:
		var cop := BoxMesh.new()
		cop.size = Vector3(rake_len, 0.26, gable_thick + 0.2)
		var cnode := _add_mesh_instance(
			root, cop, brick_mat,
			Vector3(sx * gw * 0.5, gable_h * 0.5 + 0.1, z_mid),
			"GableCoping", true
		)
		cnode.rotation.z = -sx * rake_ang
	# Square brick pinnacles with steep pyramid caps: apex and both feet.
	var pyramid := CylinderMesh.new()
	pyramid.top_radius = 0.0
	pyramid.bottom_radius = 0.52
	pyramid.height = 0.75
	pyramid.radial_segments = 4
	pyramid.rings = 1
	var specs := [
		[0.0, gable_h - 0.2, 0.72, DONJON_PINNACLE_TOP - 0.75 + 0.2],
		[-(gw - 0.32), 1.0, 0.68, 1.55],
		[gw - 0.32, 1.0, 0.68, 1.55],
	]
	for spec in specs:
		var cx := float(spec[0])
		var y0 := float(spec[1])
		var size := float(spec[2])
		var shaft_h := float(spec[3])
		var shaft := BoxMesh.new()
		shaft.size = Vector3(size, shaft_h, size)
		_add_mesh_instance(
			root, shaft, brick_mat, Vector3(cx, y0 + shaft_h * 0.5, z_mid), "GablePinnacle", true
		)
		var cap := _add_mesh_instance(
			root, pyramid, _terracotta_roof_material,
			Vector3(cx, y0 + shaft_h + 0.375, z_mid), "GablePinnacleCap", true
		)
		cap.rotation.y = PI * 0.25
		cap.scale = Vector3(size / 0.72, 1.0, size / 0.72)


func _add_trakai_gate_portal(towers: Array) -> void:
	for t in towers:
		if str(t.get("plan", "round")) != "square":
			continue
		var centre: Vector2 = t["centre"]
		var radius := float(t.get("radius", 4.3))
		var base_y := float(t.get("base_y", 1.8))
		var root := Node3D.new()
		root.name = "TrakaiGatePortal"
		root.position = Vector3(centre.x, base_y, centre.y)
		add_child(root)
		_detail_nodes.append(root)

		var dark_mat := StandardMaterial3D.new()
		dark_mat.albedo_color = Color(0.04, 0.035, 0.03)
		dark_mat.roughness = 0.96
		# Recessed dark Gothic pointed gateway on South (bridge) & North
		# (courtyard) faces, in a projecting brick surround.
		for side_z: float in [-1.0, 1.0]:
			var arch := BoxMesh.new()
			arch.size = Vector3(2.8, 3.1, 0.35)
			_add_mesh_instance(
				root, arch, dark_mat,
				Vector3(0.0, 1.55, side_z * (radius + 0.04)),
				"PortalVoid", false
			)
			_add_mesh_instance(
				root, _pointed_arch_mesh(2.8, 0.35), dark_mat,
				Vector3(0.0, 3.1, side_z * (radius + 0.04)),
				"PortalArch", false
			)
			# Stepped brick reveal: a slightly larger pointed ring behind.
			var surround_mat: Material = (
				_shared_masonry_material if _shared_masonry_material != null else _trakai_brick_material
			)
			_add_mesh_instance(
				root, _pointed_arch_mesh(3.5, 0.16), surround_mat,
				Vector3(0.0, 3.1, side_z * (radius + 0.02)),
				"PortalReveal", true
			)
			# Upper Gothic arched window with mullion, transom, and brick sill.
			var frame_mat: Material = _timber_dark_material if _timber_dark_material != null else _iron_material
			var sill_mat: Material = _trakai_brick_material if _trakai_brick_material != null else _stone_material
			_place_trakai_arched_window(
				root,
				Vector3(0.0, 8.75, side_z * (radius + 0.05)),
				0.0 if side_z > 0.0 else PI,
				0.96, 2.25, dark_mat, frame_mat, sill_mat
			)


## Recessed Baltic Brick Gothic arched windows for Trakai's Ducal Palace wings,
## towering Donjon, and Foreburg casemates (dark recessed leaded glass + sill).
func _add_trakai_windows(elements: Array, keeps: Array) -> void:
	_ensure_trakai_materials()
	var root := Node3D.new()
	root.name = "TrakaiGothicWindows"
	add_child(root)
	_detail_nodes.append(root)

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.035, 0.042, 0.055)
	glass_mat.roughness = 0.28
	glass_mat.metallic_specular = 0.55
	var frame_mat: Material = _timber_dark_material if _timber_dark_material != null else _iron_material
	var sill_mat: Material = _trakai_brick_material if _trakai_brick_material != null else _stone_material

	# 1) Ducal Donjon: 3 upper storeys of Gothic arched windows on all 4 faces.
	for k in keeps:
		var centre: Vector2 = k["centre"]
		var base_y := float(k.get("base_y", 2.6))
		var width := float(k.get("width", 9.4))
		var depth := float(k.get("depth", 9.6))
		var half_w := width * 0.5
		var half_d := depth * 0.5
		for storey_y: float in [11.5, 16.5, 21.2]:
			for off_x: float in [-2.1, 0.0, 2.1]:
				# South & North faces
				for sz: float in [-1.0, 1.0]:
					_place_trakai_arched_window(
						root,
						Vector3(centre.x + off_x, base_y + storey_y, centre.y + sz * (half_d - 0.14)),
						0.0 if sz > 0.0 else PI,
						0.92, 1.85, glass_mat, frame_mat, sill_mat
					)
				# East & West faces
				for sx: float in [-1.0, 1.0]:
					_place_trakai_arched_window(
						root,
						Vector3(centre.x + sx * (half_w - 0.14), base_y + storey_y, centre.y + off_x),
						PI * 0.5 if sx > 0.0 else -PI * 0.5,
						0.92, 1.85, glass_mat, frame_mat, sill_mat
					)

	# 2) Twin Ducal Palace wings (West & East): 2 storeys of Gothic arched
	# windows + upper eave defence slits matching Trakai's real palace walls.
	var palace_base_y := 2.6
	for wing_x: float in [-6.5, 10.5]:
		var wing_z := -30.5
		var half_x := 4.6
		var half_z := 10.25
		# Long East & West facades (4 bays x 2 storeys + 6 upper eave slits).
		for sx: float in [-1.0, 1.0]:
			var face_x := wing_x + sx * (half_x + 0.06)
			var yaw_side := PI * 0.5 if sx > 0.0 else -PI * 0.5
			for sy: float in [4.8, 9.2]:
				for oz: float in [-7.2, -2.4, 2.4, 7.2]:
					_place_trakai_arched_window(
						root,
						Vector3(face_x, palace_base_y + sy, wing_z + oz),
						yaw_side,
						1.05, 2.15, glass_mat, frame_mat, sill_mat
					)
			for oz: float in [-8.2, -5.0, -1.8, 1.8, 5.0, 8.2]:
				_place_trakai_arched_window(
					root,
					Vector3(face_x, palace_base_y + 12.1, wing_z + oz),
					yaw_side,
					0.36, 0.92, glass_mat, frame_mat, sill_mat
				)
		# South & North gable ends (2 storeys of arched windows + upper slits).
		for sz: float in [-1.0, 1.0]:
			var face_z := wing_z + sz * (half_z + 0.06)
			var yaw_end := 0.0 if sz > 0.0 else PI
			for sy: float in [4.8, 9.2]:
				for ox: float in [-1.8, 1.8]:
					_place_trakai_arched_window(
						root,
						Vector3(wing_x + ox, palace_base_y + sy, face_z),
						yaw_end,
						1.02, 2.05, glass_mat, frame_mat, sill_mat
					)
			for ox: float in [-2.6, 0.0, 2.6]:
				_place_trakai_arched_window(
					root,
					Vector3(wing_x + ox, palace_base_y + 12.1, face_z),
					yaw_end,
					0.36, 0.92, glass_mat, frame_mat, sill_mat
				)

	# 3) Foreburg casemate courtyard windows + cantilevered timber galleries.
	var foreburg_base_y := 1.6
	# West Casemate Wing courtyard-facing (East) wall: runs along angle 79 deg.
	var wc_centre := Vector2(-23.2, 13.5)
	var wc_yaw := deg_to_rad(79.0)
	var wc_len := Vector2(cos(wc_yaw), -sin(wc_yaw))
	var wc_east := Vector2(sin(wc_yaw), cos(wc_yaw))
	if wc_east.x < 0.0:
		wc_east = -wc_east
	var wc_face_yaw := atan2(wc_east.x, wc_east.y)
	for i in range(5):
		var along := (float(i) - 2.0) * 4.8
		var p2 := wc_centre + wc_len * along + wc_east * 3.56
		_place_trakai_arched_window(
			root,
			Vector3(p2.x, foreburg_base_y + 4.4, p2.y),
			wc_face_yaw,
			0.95, 1.65, glass_mat, frame_mat, sill_mat
		)
	# South-West & South-East Casemates courtyard-facing (North) walls.
	for cx: float in [-13.5, 9.5]:
		for ox: float in [-3.4, 0.0, 3.4]:
			_place_trakai_arched_window(
				root,
				Vector3(cx + ox, foreburg_base_y + 3.2, 27.2 - 2.56),
				PI,
				0.90, 1.45, glass_mat, frame_mat, sill_mat
			)

	_add_trakai_courtyard_galleries(root, foreburg_base_y, palace_base_y)


## Cantilevered weathered-timber courtyard galleries along Trakai's Foreburg
## casemates and inner Ducal Palace courtyard (matching Trakai's real galleries).
func _add_trakai_courtyard_galleries(
	root: Node3D,
	foreburg_base_y: float,
	palace_base_y: float
) -> void:
	var timber_mat: Material = (
		_trakai_wood_material
		if _trakai_wood_material != null
		else _timber_dark_material
	)
	var roof_mat: Material = (
		_terracotta_roof_material
		if _terracotta_roof_material != null
		else _timber_dark_material
	)
	# 1) West Casemate courtyard timber gallery (runs along the Foreburg West wing).
	var wc_centre := Vector2(-23.2, 13.5)
	var wc_yaw := deg_to_rad(79.0)
	var wc_east := Vector2(sin(wc_yaw), cos(wc_yaw))
	if wc_east.x < 0.0:
		wc_east = -wc_east
	var g_pos := wc_centre + wc_east * 4.25
	_build_trakai_gallery_run(
		root,
		Vector3(g_pos.x, foreburg_base_y + 3.55, g_pos.y),
		wc_yaw,
		24.0,
		1.55,
		2.8,
		timber_mat,
		roof_mat,
		"WestCasemateGallery"
	)
	# 2) Inner Ducal Palace courtyard timber galleries on both facing walls.
	_build_trakai_gallery_run(
		root,
		Vector3(-1.15, palace_base_y + 4.3, -30.5),
		PI * 0.5,
		18.2,
		1.45,
		3.0,
		timber_mat,
		roof_mat,
		"WestPalaceGallery"
	)
	_build_trakai_gallery_run(
		root,
		Vector3(5.15, palace_base_y + 4.3, -30.5),
		-PI * 0.5,
		18.2,
		1.45,
		3.0,
		timber_mat,
		roof_mat,
		"EastPalaceGallery"
	)
	_add_trakai_courtyard_life(root, foreburg_base_y, timber_mat, roof_mat)


## Foreburg medieval courtyard life (roofed stone well, supply barrels/crates,
## timber benches) and two moored wooden lake skiffs beside the Lake Galve jetties.
func _add_trakai_courtyard_life(
	root: Node3D,
	foreburg_base_y: float,
	timber_mat: Material,
	roof_mat: Material
) -> void:
	var stone_mat: Material = _stone_material if _stone_material != null else timber_mat
	var iron_mat: Material = _iron_material if _iron_material != null else timber_mat

	# 1) Roofed stone courtyard well in the Foreburg yard.
	var well := Node3D.new()
	well.name = "TrakaiCourtyardWell"
	well.position = Vector3(-6.2, foreburg_base_y, 13.8)
	root.add_child(well)
	var curb := CylinderMesh.new()
	curb.top_radius = 1.05
	curb.bottom_radius = 1.15
	curb.height = 0.92
	curb.radial_segments = 14
	_add_mesh_instance(well, curb, stone_mat, Vector3(0.0, 0.46, 0.0), "Curb", true)
	var hole := CylinderMesh.new()
	hole.top_radius = 0.78
	hole.bottom_radius = 0.78
	hole.height = 0.06
	hole.radial_segments = 12
	_add_mesh_instance(well, hole, iron_mat, Vector3(0.0, 0.90, 0.0), "WaterDark", false)
	var post := BoxMesh.new()
	post.size = Vector3(0.16, 2.25, 0.16)
	for sx: float in [-0.95, 0.95]:
		_add_mesh_instance(well, post, timber_mat, Vector3(sx, 1.85, 0.0), "Post", true)
	var axle := CylinderMesh.new()
	axle.top_radius = 0.08
	axle.bottom_radius = 0.08
	axle.height = 2.05
	axle.radial_segments = 8
	var ax_n := _add_mesh_instance(well, axle, timber_mat, Vector3(0.0, 1.55, 0.0), "Windlass", false)
	ax_n.rotation.z = PI * 0.5
	var slope := BoxMesh.new()
	slope.size = Vector3(2.45, 0.12, 1.48)
	for sz: float in [-1.0, 1.0]:
		var sn := _add_mesh_instance(
			well, slope, roof_mat, Vector3(0.0, 3.22, sz * 0.52), "WellRoof", true
		)
		sn.rotation.x = sz * 0.62

	# 2) Supply barrel & crate clusters tucked along the Foreburg casemates.
	var barrel_mesh := CylinderMesh.new()
	barrel_mesh.top_radius = 0.34
	barrel_mesh.bottom_radius = 0.34
	barrel_mesh.height = 0.88
	barrel_mesh.radial_segments = 10
	var crate_mesh := BoxMesh.new()
	crate_mesh.size = Vector3(0.85, 0.72, 0.85)
	var barrel_spots: Array[Vector3] = [
		Vector3(-14.2, foreburg_base_y + 0.44, 10.5),
		Vector3(-13.4, foreburg_base_y + 0.44, 11.1),
		Vector3(-14.0, foreburg_base_y + 0.44, 11.8),
		Vector3(-10.5, foreburg_base_y + 0.44, 22.8),
		Vector3(-9.7, foreburg_base_y + 0.44, 23.1),
		Vector3(6.8, foreburg_base_y + 0.44, 22.6),
		Vector3(7.6, foreburg_base_y + 0.44, 23.0),
	]
	for idx in range(barrel_spots.size()):
		_add_mesh_instance(
			root, barrel_mesh, timber_mat, barrel_spots[idx], "ForeburgBarrel_%d" % idx, true
		)
	var crate_spots: Array[Vector3] = [
		Vector3(-14.4, foreburg_base_y + 0.36, 17.2),
		Vector3(-13.6, foreburg_base_y + 0.36, 18.1),
		Vector3(5.8, foreburg_base_y + 0.36, 23.0),
	]
	for idx in range(crate_spots.size()):
		var cn := _add_mesh_instance(
			root, crate_mesh, timber_mat, crate_spots[idx], "ForeburgCrate_%d" % idx, true
		)
		cn.rotation.y = 0.35 * float(idx + 1)

	# 3) Two moored wooden Lake Galvė rowing skiffs cleanly beside the east boat jetty.
	var skiff_specs := [
		{"pos": Vector3(11.6, 0.24, 48.2), "yaw": -0.46},
		{"pos": Vector3(5.6, 0.24, 47.2), "yaw": 0.34},
	]
	for idx in range(skiff_specs.size()):
		var spec: Dictionary = skiff_specs[idx]
		var boat := Node3D.new()
		boat.name = "TrakaiLakeSkiff_%d" % idx
		boat.position = spec["pos"]
		boat.rotation.y = float(spec["yaw"])
		root.add_child(boat)
		var hull := BoxMesh.new()
		hull.size = Vector3(1.42, 0.42, 4.1)
		_add_mesh_instance(boat, hull, timber_mat, Vector3(0.0, 0.0, 0.0), "Hull", true)
		var bow := PrismMesh.new()
		bow.size = Vector3(1.42, 0.95, 0.42)
		for sz: float in [-1.0, 1.0]:
			var bn := _add_mesh_instance(
				boat, bow, timber_mat, Vector3(0.0, 0.0, sz * 2.52), "End", true
			)
			bn.rotation.x = PI * 0.5 * sz
		var thwart := BoxMesh.new()
		thwart.size = Vector3(1.34, 0.09, 0.30)
		for oz: float in [-0.85, 0.75]:
			_add_mesh_instance(boat, thwart, timber_mat, Vector3(0.0, 0.24, oz), "Bench", false)


func _build_trakai_gallery_run(
	root: Node3D,
	origin: Vector3,
	yaw: float,
	length_m: float,
	depth_m: float,
	height_m: float,
	timber_mat: Material,
	roof_mat: Material,
	node_name: String
) -> void:
	var holder := Node3D.new()
	holder.name = node_name
	holder.position = origin
	holder.rotation.y = yaw
	root.add_child(holder)

	# Walkway plank deck
	var deck := BoxMesh.new()
	deck.size = Vector3(length_m, 0.20, depth_m)
	_add_mesh_instance(holder, deck, timber_mat, Vector3(0.0, 0.0, 0.0), "Deck", true)

	# Outer timber balustrade & handrail
	var rail := BoxMesh.new()
	rail.size = Vector3(length_m, 0.14, 0.14)
	_add_mesh_instance(holder, rail, timber_mat, Vector3(0.0, 1.05, depth_m * 0.44), "Handrail", false)
	var skirt := BoxMesh.new()
	skirt.size = Vector3(length_m, 0.65, 0.10)
	_add_mesh_instance(holder, skirt, timber_mat, Vector3(0.0, 0.42, depth_m * 0.44), "Balustrade", false)

	# Vertical posts & knee-braces every ~3.0 m
	var bays := maxi(3, int(round(length_m / 3.0)))
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.18, height_m, 0.18)
	var brace_mesh := BoxMesh.new()
	brace_mesh.size = Vector3(0.16, 1.35, 0.16)
	for i in range(bays + 1):
		var lx := -length_m * 0.5 + (float(i) / float(bays)) * length_m
		_add_mesh_instance(
			holder, post_mesh, timber_mat,
			Vector3(lx, height_m * 0.5, depth_m * 0.44), "Post_%d" % i, false
		)
		var brace := _add_mesh_instance(
			holder, brace_mesh, timber_mat,
			Vector3(lx, -0.58, depth_m * 0.08), "Brace_%d" % i, false
		)
		brace.rotation.x = 0.62

	# Sloped gallery pent roof
	var roof := BoxMesh.new()
	roof.size = Vector3(length_m + 0.35, 0.16, depth_m + 0.55)
	var rn := _add_mesh_instance(
		holder, roof, roof_mat, Vector3(0.0, height_m + 0.15, 0.08), "GalleryRoof", true
	)
	rn.rotation.x = 0.28


func _place_trakai_arched_window(
	root: Node3D,
	pos: Vector3,
	yaw: float,
	w: float,
	h: float,
	glass_mat: Material,
	frame_mat: Material,
	sill_mat: Material
) -> void:
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = yaw
	root.add_child(holder)

	var body_h := h * 0.72
	var glass := BoxMesh.new()
	glass.size = Vector3(w, body_h, 0.14)
	_add_mesh_instance(holder, glass, glass_mat, Vector3(0.0, 0.0, 0.0), "Pane", false)

	# Brick Gothic lancet head (equilateral pointed arch), not a Romanesque
	# semicircle.
	_add_mesh_instance(holder, _pointed_arch_mesh(w, 0.14), glass_mat, Vector3(0.0, body_h * 0.5, 0.0), "Arch", false)

	# Dark oak/iron vertical mullion + transom cross.
	var mullion := BoxMesh.new()
	mullion.size = Vector3(0.07, h * 0.92, 0.18)
	_add_mesh_instance(holder, mullion, frame_mat, Vector3(0.0, body_h * 0.12, 0.02), "Mullion", false)
	var transom := BoxMesh.new()
	transom.size = Vector3(w * 0.96, 0.07, 0.18)
	_add_mesh_instance(holder, transom, frame_mat, Vector3(0.0, 0.08, 0.02), "Transom", false)

	# Projecting brick windowsill.
	var sill := BoxMesh.new()
	sill.size = Vector3(w + 0.24, 0.16, 0.28)
	_add_mesh_instance(holder, sill, sill_mat, Vector3(0.0, -body_h * 0.5 - 0.08, 0.06), "Sill", true)


## Equilateral pointed (lancet) arch head: width `w` at the spring line (y = 0),
## apex at w * sin(60°), extruded `depth` along Z and centred on it. Cached
## per size since every Trakai window reuses a handful of widths.
func _pointed_arch_mesh(w: float, depth: float) -> ArrayMesh:
	var key := "%.3f_%.3f" % [w, depth]
	if _pointed_arch_cache.has(key):
		return _pointed_arch_cache[key]
	var outline: Array[Vector2] = []
	var steps := 8
	# Left half: arc centred on the right springing point, radius w.
	for i in range(steps + 1):
		var a := deg_to_rad(180.0 - 60.0 * float(i) / float(steps))
		outline.append(Vector2(w * 0.5 + w * cos(a), w * sin(a)))
	# Right half mirrors it back down to the right springing point.
	for i in range(steps - 1, -1, -1):
		var p := outline[i]
		outline.append(Vector2(-p.x, p.y))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hz := depth * 0.5
	var centre := Vector2(0.0, 0.0)
	for i in range(outline.size() - 1):
		var a2 := outline[i]
		var b2 := outline[i + 1]
		# The outline runs clockwise seen from +Z, and Godot front faces are
		# clockwise: front (+Z) fan is (centre, a, b), back (-Z) fan reversed.
		st.set_normal(Vector3.BACK)
		st.add_vertex(Vector3(centre.x, centre.y, hz))
		st.add_vertex(Vector3(a2.x, a2.y, hz))
		st.add_vertex(Vector3(b2.x, b2.y, hz))
		st.set_normal(Vector3.FORWARD)
		st.add_vertex(Vector3(centre.x, centre.y, -hz))
		st.add_vertex(Vector3(b2.x, b2.y, -hz))
		st.add_vertex(Vector3(a2.x, a2.y, -hz))
		# Outer edge strip, normal pointing away from the arch.
		var edge := b2 - a2
		st.set_normal(Vector3(-edge.y, edge.x, 0.0).normalized())
		st.add_vertex(Vector3(a2.x, a2.y, -hz))
		st.add_vertex(Vector3(b2.x, b2.y, -hz))
		st.add_vertex(Vector3(b2.x, b2.y, hz))
		st.add_vertex(Vector3(a2.x, a2.y, -hz))
		st.add_vertex(Vector3(b2.x, b2.y, hz))
		st.add_vertex(Vector3(a2.x, a2.y, hz))
	var mesh := st.commit()
	_pointed_arch_cache[key] = mesh
	return mesh


func _add_trakai_curtain_roofs(elements: Array) -> void:
	_ensure_trakai_materials()
	var root := Node3D.new()
	root.name = "TrakaiCurtainRoofs"
	add_child(root)
	_roof_nodes.append(root)
	for el in elements:
		if not (el is Dictionary) or str(el.get("kind", "")) != "wall":
			continue
		var height := float(el.get("height", 0.0))
		# Only outer Foreburg curtain walls (~8.2 m) wear terracotta gallery roofs.
		if height < 7.0 or height > 10.0:
			continue
		var s: Vector2 = el.get("start", Vector2.ZERO)
		var e: Vector2 = el.get("end", Vector2.ZERO)
		var span := e - s
		var length := span.length()
		if length < 3.0:
			continue
		var mid := (s + e) * 0.5
		# Skip the West Foreburg Curtain because the West Casemate Wing already
		# integrates directly with it as one continuous pitched roof (no double ridge).
		if mid.x < -20.0 and mid.y > -2.0 and mid.y < 30.0:
			continue
		var base_y := maxf(float(el.get("start_y", 1.8)), float(el.get("end_y", 1.8)))
		var roof := PrismMesh.new()
		roof.size = Vector3(2.9, 1.35, length + 0.4)
		var inst := _add_mesh_instance(
			root, roof, _terracotta_roof_material,
			Vector3(mid.x, base_y + height + 0.55, mid.y),
			"CurtainGalleryRoof", true
		)
		inst.rotation.y = atan2(span.x, span.y)


func _add_trakai_bridges() -> void:
	_ensure_trakai_materials()
	var root := Node3D.new()
	root.name = "TrakaiBridges"
	add_child(root)
	_detail_nodes.append(root)
	var deck_mat: Material = _trakai_wood_material if _trakai_wood_material != null else _timber_material
	var post_mat: Material = _trakai_wood_material if _trakai_wood_material != null else _timber_dark_material

	# 1) Iconic Lake Galvė wooden approach footbridge (South Gatehouse -> South shore).
	_build_trakai_wooden_bridge(root, -2.0, 35.0, 99.0, 1.92, 3.4, deck_mat, post_mat)
	# 2) Internal defensive moat drawbridge (Foreburg -> Ducal Donjon entrance).
	_build_trakai_wooden_bridge(root, -2.0, -3.5, -15.5, 2.35, 3.2, deck_mat, post_mat)

	# 3) Two small wooden lakeside boat jetties flanking the footbridge landing.
	for side_x: float in [-11.5, 9.5]:
		var jetty := BoxMesh.new()
		jetty.size = Vector3(2.2, 0.24, 9.5)
		_add_mesh_instance(root, jetty, deck_mat, Vector3(side_x, 0.65, 45.5), "BoatJetty", true)
		for jz: float in [42.0, 45.5, 49.0]:
			for px: float in [-0.85, 0.85]:
				var pile := CylinderMesh.new()
				pile.top_radius = 0.12
				pile.bottom_radius = 0.14
				pile.height = 3.2
				pile.radial_segments = 6
				pile.rings = 1
				_add_mesh_instance(root, pile, post_mat, Vector3(side_x + px, -0.6, jz), "JettyPile", false)


func _build_trakai_wooden_bridge(
	root: Node3D,
	center_x: float,
	z_start: float,
	z_end: float,
	deck_y: float,
	width: float,
	deck_mat: Material,
	post_mat: Material
) -> void:
	var z_min := minf(z_start, z_end)
	var z_max := maxf(z_start, z_end)
	var length := z_max - z_min
	var z_mid := (z_min + z_max) * 0.5
	var half_w := width * 0.5

	# Main timber plank deck + twin longitudinal stringers.
	var deck := BoxMesh.new()
	deck.size = Vector3(width, 0.24, length)
	_add_mesh_instance(root, deck, deck_mat, Vector3(center_x, deck_y, z_mid), "BridgeDeck", true)

	# Handrails along both sides.
	for side: float in [-1.0, 1.0]:
		var rail := BoxMesh.new()
		rail.size = Vector3(0.14, 0.12, length)
		_add_mesh_instance(
			root, rail, post_mat,
			Vector3(center_x + side * (half_w - 0.08), deck_y + 1.08, z_mid),
			"Handrail", true
		)
		var mid_rail := BoxMesh.new()
		mid_rail.size = Vector3(0.10, 0.09, length)
		_add_mesh_instance(
			root, mid_rail, post_mat,
			Vector3(center_x + side * (half_w - 0.08), deck_y + 0.56, z_mid),
			"MidRail", false
		)

	# Paired timber pilings + vertical rail posts + X-braces every 4.5 m.
	var bay := 4.5
	var bays := maxi(1, int(round(length / bay)))
	var step := length / float(bays)
	for i in range(bays + 1):
		var z := z_min + float(i) * step
		for side: float in [-1.0, 1.0]:
			var sx := center_x + side * (half_w - 0.08)
			# Underwater/support piling
			var pile := CylinderMesh.new()
			pile.top_radius = 0.14
			pile.bottom_radius = 0.16
			pile.height = 5.4
			pile.radial_segments = 6
			pile.rings = 1
			_add_mesh_instance(root, pile, post_mat, Vector3(sx, deck_y - 2.75, z), "BridgePile", true)
			# Railing post
			var post := BoxMesh.new()
			post.size = Vector3(0.16, 1.15, 0.16)
			_add_mesh_instance(root, post, post_mat, Vector3(sx, deck_y + 0.58, z), "RailPost", true)
			# X-bracing inside each railing bay (iconic Trakai bridge silhouette)
			if i < bays:
				var bz := z + step * 0.5
				var diag_len := sqrt(step * step + 0.92 * 0.92)
				var diag_ang := atan2(0.92, step)
				for dir: float in [-1.0, 1.0]:
					var brace := BoxMesh.new()
					brace.size = Vector3(0.08, 0.10, diag_len)
					var bn := _add_mesh_instance(
						root, brace, post_mat,
						Vector3(sx, deck_y + 0.58, bz),
						"RailBrace", false
					)
					bn.rotation.x = dir * diag_ang
