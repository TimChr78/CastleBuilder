// Keepwright — painterly Nordic foliage.
//
// Shared canopy shader for every MultiMesh tree (pines, birches, broadleaf and
// the horizon tree ring). The tree builder authors per-vertex crown-to-underside
// shading in COLOR, and MultiMesh multiplies its per-instance tint into the same
// COLOR channel, so one varying carries the whole forest palette.
//
// On top of that base this shader samples two octaves of world-space 3D value
// noise to break the flat faceted lobes into a hand-painted leaf-cluster dapple
// and a gentle normal wobble, warms the sunlit upper canopy, cools the shadowed
// underside and keeps the material matte. Vertex positions are deliberately
// static: no wind sway, so deterministic headless renders and reduced-motion
// captures never shift frame to frame.

shader_type spatial;
// Double-sided so alpha-scissor leaf cards read cleanly from inside the crown
// as well as from outside; the authored spherical puff normal is never flipped,
// so the whole canopy shades as one soft cloud instead of intersecting planes.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Painterly dapple. `dapple_scale` is the coarse leaf-cluster frequency and
// `dapple_fine_scale` the smaller paint-daub octave; both are world-space so
// the pattern never swims across a moving canopy.
uniform float dapple_scale = 1.1;
uniform float dapple_fine_scale = 4.5;
uniform float dapple_strength : hint_range(0.0, 0.5) = 0.20;
uniform float dapple_normal_strength : hint_range(0.0, 1.0) = 0.28;
// Dapple fades out past 160 m, where one noise cell is smaller than a pixel and
// would otherwise shimmer across the horizon tree ring.
uniform float dapple_fade_near = 120.0;
uniform float dapple_fade_far = 160.0;

// Canopy lighting character: warm sunlit tops, cool forest-shadow undersides.
uniform vec3 sunlit_tint = vec3(1.07, 1.02, 0.88);
uniform vec3 shadow_tint = vec3(0.80, 0.89, 1.06);
uniform float sunlit_strength : hint_range(0.0, 1.0) = 0.55;
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.28;

uniform float foliage_roughness : hint_range(0.0, 1.0) = 0.86;
uniform float foliage_specular : hint_range(0.0, 1.0) = 0.18;

// Fluffy backlit leaf-card canopies. When `use_leaf_cards` is on, the painterly
// leaf cluster/bough alpha texture supplies the silhouette and multiplies the
// per-instance vertex colour; the remaining uniforms drive the Tiny Glade
// velvety look: crisp alpha scissors, a seasonal tint and warm transmitted light.
uniform bool use_leaf_cards = false;
uniform sampler2D leaf_alpha_tex : source_color, repeat_disable, filter_linear_mipmap_anisotropic;
uniform float alpha_scissor : hint_range(0.1, 0.9) = 0.42;
uniform vec3 season_tint = vec3(1.0, 1.0, 1.0);
uniform float backlight_strength : hint_range(0.0, 1.0) = 0.36;
// Winter snow dusting on upward-facing canopy crowns. Summer default 0.0.
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Phase 44B: 0..1 autumn strength. The environment props pass a high value for
// deciduous crowns and a low one for pines, so conifers stay evergreen while
// broadleaf/birch crowns take their own muted species-hashed autumn hue.
uniform float autumn_warmth : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_tree_origin;

// Cheap 2D hash used for deterministic per-tree palette spreads.
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Shared 256x256 white-noise lattice (scripts/noise_lattice.gd).
global uniform sampler2D cb_noise_lattice : filter_nearest, repeat_enable;

float value_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	vec3 u = f * f * (3.0 - 2.0 * f);
	// Each z slice of the lattice is the 2D lattice shifted by (37, 17); two
	// gathers fetch all eight corners.
	vec2 uv = (i.xy + vec2(37.0, 17.0) * i.z + 1.0) * (1.0 / 256.0);
	vec4 g0 = textureGather(cb_noise_lattice, uv);
	vec4 g1 = textureGather(cb_noise_lattice, uv + vec2(37.0, 17.0) * (1.0 / 256.0));
	float z0 = mix(mix(g0.w, g0.z, u.x), mix(g0.x, g0.y, u.x), u.y);
	float z1 = mix(mix(g1.w, g1.z, u.x), mix(g1.x, g1.y, u.x), u.y);
	return mix(z0, z1, u.z);
}

// Three-octave 3D FBM: cheap enough for thousands of MultiMesh crowns and free
// of the UV seams a 2D leaf texture would draw across faceted lobes.
float fbm3(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		sum += amp * value_noise3(p);
		p = p * 2.03 + vec3(11.7, 5.3, 17.9);
		amp *= 0.5;
	}
	return sum;
}

// Value noise plus its analytic gradient (xyz) in noise space, from the same
// two gathers as value_noise3.
vec4 value_noise3_grad(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	vec3 u = f * f * (3.0 - 2.0 * f);
	vec3 du = 6.0 * f * (1.0 - f);
	vec2 uv = (i.xy + vec2(37.0, 17.0) * i.z + 1.0) * (1.0 / 256.0);
	vec4 g0 = textureGather(cb_noise_lattice, uv);
	vec4 g1 = textureGather(cb_noise_lattice, uv + vec2(37.0, 17.0) * (1.0 / 256.0));
	// Bilinear form per z slice: a + (b-a)ux + (c-a)uy + (a-b-c+d)ux*uy.
	vec4 k0 = vec4(g0.w, g0.z - g0.w, g0.x - g0.w, g0.w - g0.z - g0.x + g0.y);
	vec4 k1 = vec4(g1.w, g1.z - g1.w, g1.x - g1.w, g1.w - g1.z - g1.x + g1.y);
	float v0 = k0.x + k0.y * u.x + k0.z * u.y + k0.w * u.x * u.y;
	float v1 = k1.x + k1.y * u.x + k1.z * u.y + k1.w * u.x * u.y;
	vec2 d0 = vec2(k0.y + k0.w * u.y, k0.z + k0.w * u.x);
	vec2 d1 = vec2(k1.y + k1.w * u.y, k1.z + k1.w * u.x);
	vec2 dxy = mix(d0, d1, u.z) * du.xy;
	return vec4(mix(v0, v1, u.z), dxy, (v1 - v0) * du.z);
}

// Gradient of fbm3(p) with respect to p, for the leaf-cluster normal wobble.
// Replaces a forward difference over four full fbm3 calls (~2 ms at 1440p:
// alpha-scissor foliage runs this in the depth/normal prepass too). The 0.09 m
// step blurred the third octave into uncorrelated noise, so two analytic
// octaves weighted (1.0, 0.85) reproduce the old bump's total RMS.
vec3 fbm3_gradient(vec3 p) {
	const float W[2] = float[2](1.0, 0.85);
	vec3 grad = vec3(0.0);
	float amp = 0.5;
	float freq = 1.0;
	for (int i = 0; i < 2; i++) {
		grad += amp * freq * W[i] * value_noise3_grad(p).yzw;
		p = p * 2.03 + vec3(11.7, 5.3, 17.9);
		amp *= 0.5;
		freq *= 2.03;
	}
	return grad;
}

// Combined two-octave leaf dapple in [0, 1].
float leaf_dapple(vec3 wp) {
	float coarse = fbm3(wp * dapple_scale);
	float fine = fbm3(wp * dapple_fine_scale + vec3(3.1, 7.7, 1.9));
	return clamp(coarse * 0.68 + fine * 0.32, 0.0, 1.0);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	// Object world origin, used for per-tree palette drift in the fragment
	// stage. MultiMesh instances carry their transform here, so every tree gets
	// a stable hue/warmth offset for free.
	v_tree_origin = MODEL_MATRIX[3].xyz;
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	vec3 wp = v_world_pos;

	// COLOR carries the authored sRGB crown-to-underside gradient multiplied by
	// the MultiMesh per-instance tint. Forward+ shades in linear space so we
	// decode sRGB to linear there (matching StandardMaterial3D vertex_color_is_srgb).
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 base = COLOR.rgb;
#else
	vec3 base = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
#endif

	// Muted Nordic palette: pull ~18% of the saturation out toward luminance so
	// the forest sits harmoniously inside the grey-green terrain instead of
	// clashing as an over-saturated green mass.
	float luma = dot(base, vec3(0.2126, 0.7152, 0.0722));
	base = mix(base, vec3(luma), 0.18);

	// Phase 44B: per-tree hue, value and warmth drift hashed from the object
	// world origin (MODEL_MATRIX[3].xz). A ±16% value swing plus an
	// olive→emerald→warm-bronze palette keeps neighbouring crowns from reading
	// as copy-pasted lollipops, while each individual tree stays stable.
	float tree_hue = hash12(floor(v_tree_origin.xz * 0.37) + vec2(17.0, 4.0));
	float tree_warm = hash12(floor(v_tree_origin.xz * 0.53) + vec2(11.3, 5.9));
	float tree_value = mix(
		0.84, 1.16, hash12(floor(v_tree_origin.xz * 0.71) + vec2(3.7, 9.1))
	);
	vec3 tree_palette = mix(
		vec3(0.93, 1.02, 0.88),                              // olive
		mix(vec3(0.96, 1.05, 0.95), vec3(1.07, 1.00, 0.85), tree_warm),  // emerald→bronze
		tree_hue
	);
	base *= tree_palette * tree_value;

	float cam_dist = length(CAMERA_POSITION_WORLD - wp);
	float dapple_fade = 1.0 - smoothstep(dapple_fade_near, dapple_fade_far, cam_dist);
	// Band-limit against screen-space footprint as well, so a close-up crown at
	// a shallow grazing angle does not alias into static.
	float px = length(fwidth(wp));
	dapple_fade *= 1.0 - smoothstep(0.10, 0.45, px);
	dapple_fade = clamp(dapple_fade, 0.0, 1.0);

	float dapple = leaf_dapple(wp);
	// Remap the noise to a soft 0.84..1.16 brightness swing (dapple_strength
	// 0.16): leaf clusters and gaps read as painted volume, never plastic.
	float swing = clamp(dapple_strength, 0.0, 0.5);
	float dapple_shade = mix(1.0 - swing, 1.0 + swing, dapple);
	float shade = mix(1.0, dapple_shade, dapple_fade);

	// Warm sunlit upper canopy, cool forest-shadow underside.
	float up = wn.y;
	float lit = smoothstep(0.2, 0.85, up);
	float under = smoothstep(0.0, 0.80, -up);
	vec3 lit_tint = mix(vec3(1.0), sunlit_tint, lit * sunlit_strength);
	vec3 under_tint = mix(vec3(1.0), shadow_tint, under * shadow_strength);

	// Phase 44B: crown-depth interior occlusion. Underside and inward-facing
	// lobe cores sit in deep forest shade while the sunlit outer shell stays
	// bright, so each crown reads as a soft volume instead of a flat ball.
	float ao_core = mix(0.42, 1.0, smoothstep(-0.35, 0.65, up));
	float local_h = wp.y - v_tree_origin.y;
	float radial = length(wp.xz - v_tree_origin.xz);
	float interior = (1.0 - smoothstep(0.35, 1.6, radial))
		* (1.0 - smoothstep(0.8, 2.6, local_h));
	ao_core = mix(ao_core, ao_core * 0.62, interior * 0.55);

	vec3 albedo = base * shade * lit_tint * under_tint * ao_core;
	if (use_leaf_cards) {
		// Alpha-scissor leaf cards: the painterly texture owns the silhouette,
		// the vertex/instance COLOR keeps owning the palette.
		vec4 leaf = texture(leaf_alpha_tex, UV);
		ALPHA = leaf.a;
		ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
		albedo *= leaf.rgb;
	}
	albedo *= season_tint;

	// Phase 44B: species-scale autumn spread. A per-tree hash picks one of
	// three muted Nordic autumn families instead of tinting the whole forest the
	// same neon orange:
	//   ~30% late-green olive-bronze, ~35% golden ochre, ~35% russet copper.
	// Pines are handed a low autumn_warmth so they stay rich dark evergreen
	// while birches go golden and broadleafs go varied russet/bronze.
	if (autumn_warmth > 0.001) {
		float tree_h = hash12(floor(v_tree_origin.xz * 0.25));
		vec3 autumn_col;
		if (tree_h < 0.30) {
			autumn_col = vec3(0.22, 0.24, 0.10);   // muted olive-bronze / late green
		} else if (tree_h < 0.65) {
			autumn_col = vec3(0.44, 0.32, 0.09);   // warm golden ochre
		} else {
			autumn_col = vec3(0.36, 0.16, 0.06);   // deep russet copper
		}
		autumn_col *= mix(0.84, 1.14, tree_value) * shade * ao_core;
		albedo = mix(albedo, autumn_col, autumn_warmth * 0.85);
	}

	// Phase 44B: Winter. Exposed evergreen needles deepen into a dark Nordic
	// pine tone and snow only feathers into upper-crown crevices, so winter
	// forests read as dark frosty pines rather than white cotton-ball caps
	// glued onto bright summer-green leaves.
	float snow_crown = 0.0;
	if (snow_cover > 0.001) {
		float fine_noise = fbm3(wp * 6.3 + vec3(1.7, 3.3, 9.1));
		// Gate the darkening on green dominance: the dark Nordic needle tone
		// replaces evergreen foliage but leaves cool-blue broadleaf crowns
		// and birch cards alone.
		float green_dom = smoothstep(0.0, 0.22, albedo.g - max(albedo.r, albedo.b));
		vec3 nordic_needles = vec3(0.05, 0.09, 0.07);
		albedo = mix(albedo, nordic_needles, green_dom * snow_cover * 0.72);
		snow_crown = smoothstep(0.18, 0.82, up)
			* (0.45 + 0.55 * fine_noise) * snow_cover * 0.72;
		snow_crown = clamp(snow_crown, 0.0, 1.0);
		// Cool blue-shadowed snow: brighter on upward faces, darker and bluer
		// in the shaded crevices between needle clusters.
		vec3 cool_snow = vec3(0.76, 0.82, 0.89);
		vec3 shadow_snow = mix(
			cool_snow * vec3(0.72, 0.78, 0.92), cool_snow, smoothstep(-0.2, 0.8, up)
		);
		albedo = mix(albedo, shadow_snow, snow_crown);
	}
	ALBEDO = clamp(albedo, vec3(0.0), vec3(1.0));

	ROUGHNESS = foliage_roughness;
	SPECULAR = foliage_specular;
	METALLIC = 0.0;

	// Phase 44B: warm transmitted sunlight glowing through the sunlit upper and
	// outer rim of each crown. The rim mask fades the glow out on the shadowed
	// underside (which now sits in deep interior AO) and snow dims it so frost
	// never glows like sunlit leaves.
	const vec3 warm_rim = vec3(0.62, 0.55, 0.24);
	float rim_mask = smoothstep(0.10, 0.85, up) * mix(0.55, 1.0, tree_value);
	float rim_snow = 1.0 - snow_cover * 0.85;
	float backlight_energy = backlight_strength * (use_leaf_cards ? 2.6 : 0.34);
	BACKLIGHT = ALBEDO * warm_rim * rim_mask * rim_snow * backlight_energy;

	// Leaf-cluster normal wobble: perturb the faceted lobe normal with the
	// world-space gradient of the fine noise, projected onto the surface plane.
	float bump_fade = dapple_fade;
	if (bump_fade > 0.001) {
		// Same scale as the former forward difference n(wp) - n(wp + 0.09 m).
		const float step_m = 0.09;
		vec3 grad = -step_m * dapple_fine_scale * fbm3_gradient(wp * dapple_fine_scale);
		grad -= wn * dot(grad, wn);
		float bump = dapple_normal_strength * bump_fade;
		wn = normalize(wn + grad * bump * 3.0);
	}

	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	// Soft sky-ambient fill so shaded wall shrubs stay legible green instead of
	// crushing to pitch-black blobs beside sunlit turf.
	EMISSION = ALBEDO * vec3(0.06, 0.08, 0.10) * (1.0 - snow_cover * 0.55);
}
