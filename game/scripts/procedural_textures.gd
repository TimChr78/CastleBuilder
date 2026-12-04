extends RefCounted
## Keepwright — deterministic, seamless, hardware-mipmapped procedural textures.
##
## Loop 16A: every texture is generated procedurally with zero external files.
## Each noise field is rendered by FastNoiseLite in C++ and made periodic with a
## border wrap-blend; the ashlar block layout, joints and grain also wrap modulo
## the tile size. Every Image gets `generate_mipmaps()` before becoming an
## ImageTexture, so the hardware anisotropic sampler removes shimmer at every
## zoom level.
##
## All six 256x256 textures are built in a fraction of a second at startup:
## noise generation happens in C++ inside FastNoiseLite and the GDScript passes
## only perform cheap per-pixel composition. The result is cached by the caller.

const SIZE := 256
const PIXELS := SIZE * SIZE
const COURSE_COUNT := 6
const COURSE_HEIGHT := float(SIZE) / float(COURSE_COUNT)
const INV8 := 1.0 / 255.0

## Phase 21B: the authored 1024x1024 seamless PBR texture families. Each value
## is the file stem inside `res://assets/textures/pbr/`; the three maps of a
## family share it and differ only by the `_albedo` / `_normal` /
## `_roughness` suffix.
const PBR_TEXTURE_STEMS := {
	"brick": "brick_baltic",
	"slate": "slate_roof",
	"granite": "granite_nordic",
	"sandstone": "sandstone_welsh",
	"limestone": "limestone_dressed",
	"cliff": "cliff_granite",
}

# Palette anchors, authored in display space.
const MEADOW_LUSH := Color(0.38, 0.52, 0.27)
const MEADOW_MOSS := Color(0.33, 0.47, 0.25)
const MEADOW_DRY := Color(0.58, 0.59, 0.33)
const MEADOW_OLIVE := Color(0.49, 0.52, 0.29)
const MEADOW_CLOVER := Color(0.29, 0.42, 0.23)
const FLOWER_CREAM := Color(0.86, 0.84, 0.62)
const FLOWER_GOLD := Color(0.82, 0.74, 0.38)


## Build every texture once and return them keyed by shader uniform name.
static func build_all() -> Dictionary:
	var t_start := Time.get_ticks_usec()

	var ashlar_medium := _seamless_field(_noise(517, 0.013, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 3))
	var ashlar_micro := _seamless_field(_noise(941, 0.045, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 2))
	var ashlar := _ashlar(ashlar_medium, ashlar_micro)

	var meadow_macro := _seamless_field(_noise(1201, 0.0045, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 4))
	var meadow_clump := _seamless_field(_noise(1292, 0.013, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 4))
	var meadow_fine := _seamless_field(_noise(1374, 0.11, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 2))
	var meadow_grain := _seamless_field(_noise(1433, 0.42, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 1))

	var cliff_fracture := _seamless_field(_cellular_noise(5501, 0.0065, 3))
	var cliff_ridged := _seamless_field(_ridged_noise(5694, 0.016, 3))
	var cliff_broad := _seamless_field(_noise(5771, 0.0035, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 2))
	var cliff := _cliff_build(cliff_fracture, cliff_ridged, cliff_broad)

	var ashlar_height: PackedFloat32Array = ashlar["height"]
	var ashlar_normal := _height_to_normal(ashlar_height, 7.5)
	var ashlar_detail: ImageTexture = ashlar["detail"]
	var meadow_albedo := _meadow_albedo(meadow_macro, meadow_clump, meadow_fine, meadow_grain)
	var meadow_normal := _height_to_normal(_meadow_heightfield(meadow_macro, meadow_clump, meadow_fine), 1.8)
	var cliff_height: PackedFloat32Array = cliff["height"]
	var cliff_normal := _height_to_normal(cliff_height, 12.0)
	var cliff_detail: ImageTexture = cliff["detail"]

	var leaf_cluster := _leaf_cluster_texture()
	var pine_bough := _pine_bough_texture()

	# Phase 21B: the six new 1024x1024 seamless PBR material families shipped in
	# `assets/textures/pbr/`. Loaded here once so every material that binds them
	# (dressed limestone, sandstone plinth, brick chimney, cliff rock) shares the
	# same hardware-mipmapped ImageTexture instead of decoding the PNG per mesh.
	var pbr := _load_pbr_set()

	var elapsed_ms := float(Time.get_ticks_usec() - t_start) / 1000.0
	print_verbose("Procedural textures built in %.2f ms" % elapsed_ms)

	return {
		"ashlar_normal": ashlar_normal,
		"ashlar_detail": ashlar_detail,
		"meadow_albedo": meadow_albedo,
		"meadow_normal": meadow_normal,
		"cliff_normal": cliff_normal,
		"cliff_detail": cliff_detail,
		"leaf_cluster": leaf_cluster,
		"pine_bough": pine_bough,
		"pbr_brick_albedo": pbr.get("brick_albedo", null),
		"pbr_brick_normal": pbr.get("brick_normal", null),
		"pbr_brick_roughness": pbr.get("brick_roughness", null),
		"pbr_slate_albedo": pbr.get("slate_albedo", null),
		"pbr_slate_normal": pbr.get("slate_normal", null),
		"pbr_slate_roughness": pbr.get("slate_roughness", null),
		"pbr_granite_albedo": pbr.get("granite_albedo", null),
		"pbr_granite_normal": pbr.get("granite_normal", null),
		"pbr_granite_roughness": pbr.get("granite_roughness", null),
		"pbr_sandstone_albedo": pbr.get("sandstone_albedo", null),
		"pbr_sandstone_normal": pbr.get("sandstone_normal", null),
		"pbr_sandstone_roughness": pbr.get("sandstone_roughness", null),
		"pbr_limestone_albedo": pbr.get("limestone_albedo", null),
		"pbr_limestone_normal": pbr.get("limestone_normal", null),
		"pbr_limestone_roughness": pbr.get("limestone_roughness", null),
		"pbr_cliff_albedo": pbr.get("cliff_albedo", null),
		"pbr_cliff_normal": pbr.get("cliff_normal", null),
		"pbr_cliff_roughness": pbr.get("cliff_roughness", null),
	}


## Load every authored PBR map family once. Missing files resolve to `null` so a
## checkout without the binary assets still boots on the procedural fallbacks.
static func _load_pbr_set() -> Dictionary:
	var out := {}
	for family in PBR_TEXTURE_STEMS:
		var stem: String = PBR_TEXTURE_STEMS[family]
		for channel in ["albedo", "normal", "roughness"]:
			out["%s_%s" % [family, channel]] = _load_pbr_texture(
				"res://assets/textures/pbr/%s_%s.png" % [stem, channel]
			)
	# Step 3D: prefer scanned CC0 Poly Haven PBR sets over the legacy self-made maps.
	var cc0_overrides := {
		"granite": "res://assets/textures/pbr/cc0_castle_wall_slates/",
		"slate": "res://assets/textures/pbr/cc0_roof_slates_03/",
		"cliff": "res://assets/textures/pbr/cc0_rock_face_03/",
	}
	for family in cc0_overrides:
		var folder: String = cc0_overrides[family]
		var alb := _load_pbr_texture(folder + "albedo.jpg")
		var nrm := _load_pbr_texture(folder + "normal.png")
		var rgh := _load_pbr_texture(folder + "roughness.png")
		if alb != null and nrm != null and rgh != null:
			out["%s_albedo" % family] = alb
			out["%s_normal" % family] = nrm
			out["%s_roughness" % family] = rgh
	return out


## Load one authored PBR map from disk with a full hardware mip chain. The PNGs
## are not imported Resources, so `Image.load_from_file` reads the bytes direct
## off disk; `generate_mipmaps()` then gives the anisotropic sampler a trilinear
## chain exactly like the procedural maps above.
static func _load_pbr_texture(res_path: String) -> ImageTexture:
	var absolute := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(absolute):
		return null
	var img := Image.load_from_file(absolute)
	if img == null or img.is_empty():
		return null
	if not img.has_mipmaps():
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# --- Noise setup -------------------------------------------------------------

static func _noise(
	seed: int, frequency: float, type: int, octaves: int
) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.noise_type = type
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.fractal_gain = 0.5
	noise.fractal_lacunarity = 2.0
	return noise


static func _cellular_noise(seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var noise := _noise(seed, frequency, FastNoiseLite.TYPE_CELLULAR, octaves)
	noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	noise.cellular_jitter = 1.0
	return noise


static func _ridged_noise(seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var noise := _noise(seed, frequency, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, octaves)
	noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	return noise


## Build a seamless 256x256 noise field. FastNoiseLite renders only the base
## quadrant plus two narrow wrap strips (C++), using the noise offset to sample
## the wrapped coordinates directly. The strips are cross-faded into the right
## and bottom borders with smoothstep weights, so both tile axes stay
## continuous and the interior keeps its full isotropic contrast.
static func _seamless_field(noise: FastNoiseLite) -> PackedByteArray:
	const BORDER := 96
	noise.offset = Vector3(SIZE, SIZE, 0.0)
	var base := noise.get_image(SIZE, SIZE, false, false, false)
	var data := base.get_data()

	noise.offset = Vector3(SIZE - BORDER, SIZE, 0.0)
	var right := noise.get_image(BORDER, SIZE, false, false, false)
	var right_data := right.get_data()
	noise.offset = Vector3(SIZE, SIZE - BORDER, 0.0)
	var bottom := noise.get_image(SIZE, BORDER, false, false, false)
	var bottom_data := bottom.get_data()

	var span := float(BORDER - 1)

	# Right border: wrapped sample source(x, y+SIZE) meets base at x=0.
	for y in range(SIZE):
		var dst_row := y * SIZE
		var src_row := y * BORDER
		for x in range(SIZE - BORDER, SIZE):
			var t := float(x - (SIZE - BORDER)) / span
			var a := t * t * (3.0 - 2.0 * t)
			var i := dst_row + x
			data[i] = int(float(data[i]) * (1.0 - a) + float(right_data[src_row + x - (SIZE - BORDER)]) * a)

	# Bottom border: wrapped sample source(x+SIZE, y) meets base at y=0.
	for y in range(SIZE - BORDER, SIZE):
		var t := float(y - (SIZE - BORDER)) / span
		var a := t * t * (3.0 - 2.0 * t)
		var src_row := (y - (SIZE - BORDER)) * SIZE
		var dst_row := y * SIZE
		for x in range(SIZE):
			data[dst_row + x] = int(float(data[dst_row + x]) * (1.0 - a) + float(bottom_data[src_row + x]) * a)

	return data


# --- Ashlar masonry ----------------------------------------------------------

## Per-course block layout: block index and horizontal edge distance for every
## pixel column, plus per-block tone/height hashes. Everything is precomputed
## once so the height/detail pass is pure array lookup and arithmetic.
static func _ashlar_courses() -> Array:
	var courses: Array = []
	for c in range(COURSE_COUNT):
		var count := 3
		if _rand01(c, 0, 991) > 0.46:
			count = 4
		var weights := PackedFloat32Array()
		var total := 0.0
		for b in range(count):
			var w := 0.55 + _rand01(c, b, 3329) * 0.90
			weights.append(w)
			total += w
		var bounds := PackedFloat32Array()
		var acc := 0.0
		bounds.append(0.0)
		var block_var := PackedFloat32Array()
		var tone := PackedFloat32Array()
		for b in range(count):
			acc += weights[b] / total * float(SIZE)
			bounds.append(acc)
			var bv := _rand01(c, b, 4177)
			block_var.append(bv)
			tone.append(clampf(0.50 + (bv - 0.5) * 0.30, 0.35, 0.65))
		bounds[count] = float(SIZE)

		var index := PackedInt32Array()
		var edge := PackedFloat32Array()
		index.resize(SIZE)
		edge.resize(SIZE)
		for x in range(SIZE):
			var bi := 0
			while bi < count - 1 and float(x) >= bounds[bi + 1]:
				bi += 1
			index[x] = bi
			edge[x] = minf(float(x) - bounds[bi], bounds[bi + 1] - float(x))
		courses.append({
			"index": index,
			"edge": edge,
			"block_var": block_var,
			"tone": tone,
		})
	return courses


## Build the dressed-ashlar heightfield and its packed detail image in one
## pass: R height, G mortar AO, B per-block tone, A mineral grain.
static func _ashlar(medium: PackedByteArray, micro: PackedByteArray) -> Dictionary:
	var height := PackedFloat32Array()
	height.resize(PIXELS)
	var data := PackedByteArray()
	data.resize(PIXELS * 4)
	var courses := _ashlar_courses()

	for y in range(SIZE):
		var course := mini(int(float(y) / COURSE_HEIGHT), COURSE_COUNT - 1)
		var local_y := float(y) - float(course) * COURSE_HEIGHT
		var dy := minf(local_y, COURSE_HEIGHT - local_y)
		var info: Dictionary = courses[course]
		var index: PackedInt32Array = info["index"]
		var edge: PackedFloat32Array = info["edge"]
		var block_var: PackedFloat32Array = info["block_var"]
		var tone: PackedFloat32Array = info["tone"]
		var row := y * SIZE
		for x in range(SIZE):
			var bi := index[x]
			var dx := edge[x]
			var d := dy if dy < dx else dx
			var i := row + x
			var bv := block_var[bi]
			var medium_v := float(medium[i]) * INV8
			var micro_v := float(micro[i]) * INV8

			# Chiselled face: per-block height plus medium grain and fine
			# mineral micro-relief.
			var face := 0.80 + (bv - 0.5) * 0.09
			face += (medium_v - 0.5) * 0.075 + (micro_v - 0.5) * 0.045

			# Crisp ~4 px recessed groove with a 2-3 px bevel up to the face.
			var t := (d - 0.8) / 3.4
			if t < 0.0:
				t = 0.0
			elif t > 1.0:
				t = 1.0
			var groove := 1.0 - t * t * (3.0 - 2.0 * t)
			var h := face + (0.20 - face) * groove
			h += (micro_v - 0.5) * 0.022 * (1.0 - groove)
			if h < 0.0:
				h = 0.0
			elif h > 1.0:
				h = 1.0
			height[i] = h

			var ao := 1.0 - groove * 0.92
			if ao < 0.0:
				ao = 0.0
			var grain := micro_v * 0.70 + medium_v * 0.18 + bv * 0.12
			if grain > 1.0:
				grain = 1.0

			var j := i * 4
			data[j] = int(h * 255.0)
			data[j + 1] = int(ao * 255.0)
			data[j + 2] = int(tone[bi] * 255.0)
			data[j + 3] = int(grain * 255.0)

	return {
		"height": height,
		"detail": _make_texture(data, Image.FORMAT_RGBA8),
	}


# --- Meadow ------------------------------------------------------------------

static func _meadow_albedo(
	macro: PackedByteArray, clump: PackedByteArray, fine: PackedByteArray, grain: PackedByteArray
) -> ImageTexture:
	var data := PackedByteArray()
	data.resize(PIXELS * 3)
	for i in range(PIXELS):
		var m := float(macro[i]) * INV8
		var c := float(clump[i]) * INV8
		var f := float(fine[i]) * INV8
		var g := float(grain[i]) * INV8

		# Broad moss/dry patches, then softer layer clumps. Isotropic in every
		# octave so the headland never shows directional streaks.
		var dry := smoothstep(0.52, 0.80, m * 0.62 + c * 0.38)
		var color := MEADOW_LUSH.lerp(MEADOW_MOSS, smoothstep(0.30, 0.70, m))
		color = color.lerp(MEADOW_DRY, dry * 0.62)
		color = color.lerp(MEADOW_OLIVE, smoothstep(0.44, 0.78, c) * 0.30)

		# Painterly blade feel: soft layered modulation, never hard lines.
		var shade := (0.82 + f * 0.24 + c * 0.14 + g * 0.10) * (0.94 + m * 0.12)
		color = color * shade

		# Tiny desaturated clover and wildflower flecks, sparse and soft.
		color = color.lerp(MEADOW_CLOVER, smoothstep(0.76, 0.94, c * 0.5 + f * 0.3 + g * 0.2) * 0.24)
		var flower := smoothstep(0.84, 0.96, f * 0.45 + g * 0.25 + m * 0.30)
		if flower > 0.01:
			var petal := FLOWER_CREAM if m > 0.5 else FLOWER_GOLD
			color = color.lerp(petal, flower * 0.55)

		var j := i * 3
		data[j] = int(clampf(color.r, 0.0, 1.0) * 255.0)
		data[j + 1] = int(clampf(color.g, 0.0, 1.0) * 255.0)
		data[j + 2] = int(clampf(color.b, 0.0, 1.0) * 255.0)
	return _make_texture(data, Image.FORMAT_RGB8)


static func _meadow_heightfield(
	macro: PackedByteArray, clump: PackedByteArray, fine: PackedByteArray
) -> PackedFloat32Array:
	var height := PackedFloat32Array()
	height.resize(PIXELS)
	for i in range(PIXELS):
		# Soft turf clumps: low amplitude, isotropic, multi-octave.
		height[i] = (macro[i] * 0.58 + clump[i] * 0.30 + fine[i] * 0.12) * INV8
	return height


# --- Cliff granite -----------------------------------------------------------

## Build the rugged granite heightfield and its packed detail image in one
## pass: R rock height, G fracture AO, B feldspar/slate mottling, A lichen.
static func _cliff_build(
	fracture: PackedByteArray, ridged: PackedByteArray, broad: PackedByteArray
) -> Dictionary:
	var height := PackedFloat32Array()
	height.resize(PIXELS)
	var data := PackedByteArray()
	data.resize(PIXELS * 4)
	for i in range(PIXELS):
		# Cellular F2-F1 gives angular intersecting fracture planes; the ridged
		# octaves chisel the faces between them.
		var v := float(fracture[i]) * INV8 / 0.10
		if v > 1.0:
			v = 1.0
		var face := v * v * (3.0 - 2.0 * v)
		var rd := float(ridged[i]) * INV8
		var bd := float(broad[i]) * INV8
		var rock := 0.22 + face * 0.42 + rd * 0.30 + (bd - 0.5) * 0.10
		if rock < 0.0:
			rock = 0.0
		elif rock > 1.0:
			rock = 1.0
		height[i] = rock

		var ao := 0.15 + face * 0.85
		var mottle := bd * 0.6 + rd * 0.4
		if mottle > 1.0:
			mottle = 1.0
		v = (rd - 0.62) / 0.26
		if v < 0.0:
			v = 0.0
		elif v > 1.0:
			v = 1.0
		var lichen := v * v * (3.0 - 2.0 * v) * face

		var j := i * 4
		data[j] = int(rock * 255.0)
		data[j + 1] = int(ao * 255.0)
		data[j + 2] = int(mottle * 255.0)
		data[j + 3] = int(lichen * 255.0)

	return {
		"height": height,
		"detail": _make_texture(data, Image.FORMAT_RGBA8),
	}


# --- Painterly foliage cards -------------------------------------------------

## A fertile cloud of overlapping oak/birch leaves for alpha-scissor leaf cards.
##
## RGB is authored as a near-neutral grayscale/warm-sage multiplier so the tree
## builder's per-vertex and per-instance COLOR still owns the forest palette.
## Crucially, transparent background pixels are filled with the average leaf
## colour instead of black: the generated mip chain then averages leafy tones
## into the silhouette and never bleeds a dark fringe around distant crowns.
static func _leaf_cluster_texture() -> ImageTexture:
	var bg := Color(0.82, 0.85, 0.78)
	var buf := _rgba_buffer(bg)
	# Leaf tips stay well inside the 12 px padding so the card never shows a
	# square texture border.
	var centre := float(SIZE) * 0.5

	for leaf in range(34):
		# Two concentric jittered rings keep the cloud organic but balanced, so
		# the card never favours one edge of its square texture.
		var ring_index := leaf
		var ring_count := 12
		var ring_radius := 30.0
		if leaf >= 12:
			ring_index = leaf - 12
			ring_count = 22
			ring_radius = 66.0
		var angle := (float(ring_index) / float(ring_count)) * TAU
		angle += (_rand01(leaf, 7, 8111) - 0.5) * 0.35
		var radius := ring_radius + (_rand01(leaf, 3, 7103) - 0.5) * 8.0
		var cx := centre + cos(angle) * radius
		var cy := centre + sin(angle) * radius
		var half_l := 24.0 + _rand01(leaf, 11, 9137) * 16.0
		var half_w := half_l * (0.40 + _rand01(leaf, 13, 1013) * 0.14)
		var rot := _rand01(leaf, 17, 1117) * TAU
		var dx := cos(rot)
		var dy := sin(rot)
		var px := -dy
		var py := dx
		var tone := 0.72 + _rand01(leaf, 19, 1223) * 0.33
		var warm := _rand01(leaf, 23, 1327)
		var lobe_phase := _rand01(leaf, 29, 1429) * TAU

		var extent := int(half_l) + 2
		var y0 := maxi(0, int(cy) - extent)
		var y1 := mini(SIZE - 1, int(cy) + extent)
		var x0 := maxi(0, int(cx) - extent)
		var x1 := mini(SIZE - 1, int(cx) + extent)
		for y in range(y0, y1 + 1):
			var ly := float(y) + 0.5 - cy
			for x in range(x0, x1 + 1):
				var lx := float(x) + 0.5 - cx
				var uu := (lx * dx + ly * dy) / half_l
				if absf(uu) >= 1.0:
					continue
				var vv := (lx * px + ly * py) / half_w
				# Rounded oval with a slightly pointed tip and gentle oak lobes.
				var profile := sqrt(maxf(0.0, 1.0 - uu * uu))
				profile *= 0.80 + 0.20 * (1.0 - uu) * 0.5
				profile *= 1.0 + 0.06 * sin(uu * PI * 2.5 + lobe_phase)
				var d := (profile - absf(vv)) * half_w
				var ca := clampf(d * 0.85 + 0.5, 0.0, 1.0)
				if ca <= 0.0:
					continue
				var spine := absf(vv) / maxf(profile, 0.001)
				var tip := smoothstep(-0.35, 0.95, uu)
				var shade := (0.90 + 0.18 * tip) * (0.93 + 0.07 * spine)
				shade *= 1.0 + 0.05 * sin(lx * 0.21 + lobe_phase) * cos(ly * 0.19)
				var g := tone * shade
				var cr := g * (0.97 + 0.06 * warm)
				var cg := g * (1.00 + 0.03 * warm)
				var cb := g * (0.90 - 0.03 * warm)
				# Overlapping leaves sit slightly deeper in the cloud.
				var dark: float = 1.0 - 0.12 * float(buf[(y * SIZE + x) * 4 + 3])
				_composite(buf, y * SIZE + x, cr * dark, cg * dark, cb * dark, ca)

	return _finalize_rgba(buf)


## A feathery Nordic spruce bough: needle-sprig fronds fanning from a central
## twig. Same average-colour background fill as the leaf cloud keeps distant
## pines soft instead of fringed with black.
static func _pine_bough_texture() -> ImageTexture:
	var bg := Color(0.76, 0.82, 0.76)
	var buf := _rgba_buffer(bg)
	var centre := float(SIZE) * 0.5
	var fronds := 24

	for frond in range(fronds):
		var angle := (float(frond) / float(fronds)) * TAU
		angle += (_rand01(frond, 5, 3301) - 0.5) * 0.34
		var dx := cos(angle)
		var dy := sin(angle)
		var px := -dy
		var py := dx
		var length := 60.0 + _rand01(frond, 9, 4409) * 36.0
		# Gentle bend gives the bough an organic droop instead of a flat star.
		var curve := (_rand01(frond, 15, 8801) - 0.5) * 22.0

		# Woody stem from the central twig out to the frond tip, drawn in short
		# curved segments.
		var prev_x := centre
		var prev_y := centre
		for seg in range(3):
			var t := float(seg + 1) / 3.0
			var sx := centre + dx * length * t + px * curve * sin(PI * t)
			var sy := centre + dy * length * t + py * curve * sin(PI * t)
			var sx_dx := sx - prev_x
			var sx_dy := sy - prev_y
			var seg_len := sqrt(sx_dx * sx_dx + sx_dy * sx_dy)
			if seg_len > 0.01:
				_stamp_stroke(
					buf, prev_x, prev_y, sx_dx / seg_len, sx_dy / seg_len,
					seg_len, 1.7 - 0.25 * float(seg),
					Color(0.44, 0.48, 0.36), 0.10
				)
			prev_x = sx
			prev_y = sy

		# Needle sprigs along the outer part of the stem, in mirror pairs.
		var steps := 10
		for k in range(steps):
			var t := 0.18 + 0.79 * float(k) / float(steps - 1)
			var ox := centre + dx * length * t + px * curve * sin(PI * t)
			var oy := centre + dy * length * t + py * curve * sin(PI * t)
			for side in [-1.0, 1.0]:
				var nlen := (9.0 + _rand01(frond * 31 + k, int(side) + 2, 5501) * 13.0)
				nlen *= 0.72 + 0.5 * (1.0 - absf(t - 0.55))
				var nang: float = angle + side * (0.52 + _rand01(frond * 17 + k, int(side) + 9, 6607) * 0.30)
				var ndx := cos(nang)
				var ndy := sin(nang)
				var tone := 0.60 + _rand01(frond * 13 + k, int(side) + 4, 7703) * 0.34
				var col := Color(tone * 0.93, tone * 1.03, tone * 0.95)
				_stamp_stroke(buf, ox, oy, ndx, ndy, nlen, 1.55, col, 0.28)

	return _finalize_rgba(buf)


## Allocate a reference-passed RGBA float buffer filled with `bg`.
static func _rgba_buffer(bg: Color) -> Array:
	var buf: Array = []
	buf.resize(PIXELS * 4)
	for i in range(PIXELS):
		var j := i * 4
		buf[j] = bg.r
		buf[j + 1] = bg.g
		buf[j + 2] = bg.b
		buf[j + 3] = 0.0
	return buf


## Straight-alpha "source over" composite into one RGBA float pixel.
static func _composite(buf: Array, i: int, r: float, g: float, b: float, a: float) -> void:
	var j := i * 4
	var out_a: float = buf[j + 3]
	var inv := 1.0 - a
	buf[j] = buf[j] * inv + clampf(r, 0.0, 1.0) * a
	buf[j + 1] = buf[j + 1] * inv + clampf(g, 0.0, 1.0) * a
	buf[j + 2] = buf[j + 2] * inv + clampf(b, 0.0, 1.0) * a
	buf[j + 3] = out_a + a * (1.0 - out_a)


## Rasterise one tapered, slightly jagged needle/stem stroke. `jag` adds an
## organic edge wobble so pine fronds never read as straight vector lines.
static func _stamp_stroke(
	buf: Array,
	ox: float,
	oy: float,
	dx: float,
	dy: float,
	length: float,
	base_half: float,
	col: Color,
	jag: float
) -> void:
	var x0 := maxi(0, int(minf(ox, ox + dx * length)) - 3)
	var x1 := mini(SIZE - 1, int(maxf(ox, ox + dx * length)) + 3)
	var y0 := maxi(0, int(minf(oy, oy + dy * length)) - 3)
	var y1 := mini(SIZE - 1, int(maxf(oy, oy + dy * length)) + 3)
	for y in range(y0, y1 + 1):
		var ly := float(y) + 0.5 - oy
		for x in range(x0, x1 + 1):
			var lx := float(x) + 0.5 - ox
			var t := (lx * dx + ly * dy) / length
			if t <= 0.0 or t >= 1.0:
				continue
			var perp := absf(lx * -dy + ly * dx)
			var half := base_half * (1.0 - 0.80 * t)
			half *= 1.0 + jag * sin(t * 27.0)
			var ca := clampf((half - perp) * 1.4 + 0.5, 0.0, 1.0)
			if ca <= 0.0:
				continue
			var dark: float = 1.0 - 0.10 * float(buf[(y * SIZE + x) * 4 + 3])
			_composite(
				buf, y * SIZE + x,
				col.r * dark, col.g * dark, col.b * dark, ca
			)


## Pack an RGBA float buffer into a mipmapped FORMAT_RGBA8 texture.
static func _finalize_rgba(buf: Array) -> ImageTexture:
	var data := PackedByteArray()
	data.resize(PIXELS * 4)
	for i in range(PIXELS * 4):
		data[i] = int(clampf(buf[i], 0.0, 1.0) * 255.0)
	return _make_texture(data, Image.FORMAT_RGBA8)


# --- Height -> normal --------------------------------------------------------

## Convert a [0..1] heightfield into a tangent-space normal map. Godot's C++
## `bump_map_to_normal_map()` does the derivative math far faster than a
## GDScript loop, and it samples with wrap-friendly edge behaviour. The mip
## chain is generated afterwards so the hardware sampler stays crisp.
static func _height_to_normal(height: PackedFloat32Array, strength: float) -> ImageTexture:
	var data := PackedByteArray()
	data.resize(PIXELS)
	for i in range(PIXELS):
		data[i] = int(height[i] * 255.0)
	var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_L8, data)
	image.bump_map_to_normal_map(strength)
	image.convert(Image.FORMAT_RGB8)

	# Godot's bump conversion samples clamped borders. Overwrite the outermost
	# frame with exact wrapped central differences so the normal map tiles with
	# no seam line under repeat sampling.
	var bytes := image.get_data()
	for x in range(SIZE):
		_patch_normal(bytes, height, x, 0, strength)
		_patch_normal(bytes, height, x, SIZE - 1, strength)
	for y in range(SIZE):
		_patch_normal(bytes, height, 0, y, strength)
		_patch_normal(bytes, height, SIZE - 1, y, strength)

	var sealed := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGB8, bytes)
	sealed.generate_mipmaps()
	return ImageTexture.create_from_image(sealed)


static func _patch_normal(
	bytes: PackedByteArray, height: PackedFloat32Array, x: int, y: int, strength: float
) -> void:
	var xm := (x - 1 + SIZE) % SIZE
	var xp := (x + 1) % SIZE
	var ym := (y - 1 + SIZE) % SIZE
	var yp := (y + 1) % SIZE
	var dx := height[y * SIZE + xp] - height[y * SIZE + xm]
	var dy := height[yp * SIZE + x] - height[ym * SIZE + x]
	var nx := -dx * strength
	var ny := -dy * strength
	var inv := 1.0 / sqrt(nx * nx + ny * ny + 1.0)
	var r := nx * inv * 0.5 + 0.5
	var g := ny * inv * 0.5 + 0.5
	var b := inv * 0.5 + 0.5
	var j := (y * SIZE + x) * 3
	bytes[j] = int(clampf(r, 0.0, 1.0) * 255.0)
	bytes[j + 1] = int(clampf(g, 0.0, 1.0) * 255.0)
	bytes[j + 2] = int(clampf(b, 0.0, 1.0) * 255.0)


# --- Deterministic integer hash ----------------------------------------------

static func _hash2(x: int, y: int, seed: int) -> int:
	var h := (x * 374761393 + y * 668265263 + seed * 1442695041) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return (h ^ (h >> 16)) & 0xFFFFFFFF


static func _rand01(x: int, y: int, seed: int) -> float:
	return float(_hash2(x, y, seed)) / 4294967295.0


## Build an Image, generate its full mip chain and freeze it into an
## ImageTexture. The mip chain is what makes the hardware sampler crisp and
## shimmer-free at every zoom level.
static func _make_texture(data: PackedByteArray, format: Image.Format) -> ImageTexture:
	var image := Image.create_from_data(SIZE, SIZE, false, format, data)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
