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

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_tree_origin;

float hash13(vec3 p) {
	vec3 p3 = fract(p * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	float x00 = mix(n000, n100, u.x);
	float x10 = mix(n010, n110, u.x);
	float x01 = mix(n001, n101, u.x);
	float x11 = mix(n011, n111, u.x);
	return mix(mix(x00, x10, u.y), mix(x01, x11, u.y), u.z);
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

	// Per-tree hue and warmth drift from the object world origin: no two
	// neighbouring crowns share a cloned colour, but each tree is stable.
	float tree_hue = hash13(v_tree_origin + vec3(0.0, 3.7, 0.0));
	float tree_warm = hash13(v_tree_origin + vec3(11.3, 0.0, 5.9));
	base *= mix(vec3(0.95, 1.00, 0.97), vec3(1.05, 1.01, 0.92), tree_hue);
	base = mix(base, base * vec3(1.06, 1.02, 0.88), tree_warm * 0.35);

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

	vec3 albedo = base * shade * lit_tint * under_tint;
	if (use_leaf_cards) {
		// Alpha-scissor leaf cards: the painterly texture owns the silhouette,
		// the vertex/instance COLOR keeps owning the palette.
		vec4 leaf = texture(leaf_alpha_tex, UV);
		ALPHA = leaf.a;
		ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
		albedo *= leaf.rgb;
	}
	albedo *= season_tint;
	// Phase 38B: whole-crown Winter frost dusting. The old harsh white-blob cap
	// is gone: a smooth rime dusting spreads across the upper ~60% of each crown
	// (n_up -0.08..0.72) modulated by fine 3D noise so it reads as cold frost
	// caught on the needles. The underlying foliage is gently desaturated and
	// cooled first, so Winter trees look naturally snow-dusted and cold rather
	// than white snowballs glued onto bright summer-green leaves.
	float snow_crown = 0.0;
	if (snow_cover > 0.001) {
		float rime_field = fbm3(wp * 2.3 + vec3(5.0, 11.0, 3.0));
		float rime_fine = fbm3(wp * 7.1 + vec3(1.7, 3.3, 9.1));
		float n_up = wn.y;
		snow_crown = smoothstep(-0.08, 0.72, n_up);
		snow_crown *= 0.62 + 0.38 * (rime_field * 0.65 + rime_fine * 0.35);
		snow_crown = clamp(snow_crown, 0.0, 1.0);
		float needle_luma = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
		vec3 cold_needles = mix(
			vec3(needle_luma) * vec3(0.78, 0.86, 0.96), albedo, 0.55
		);
		albedo = mix(albedo, cold_needles, snow_cover * 0.45);
		albedo = mix(albedo, vec3(0.78, 0.84, 0.90), snow_crown * snow_cover * 0.62);
	}
	ALBEDO = clamp(albedo, vec3(0.0), vec3(1.0));

	ROUGHNESS = foliage_roughness;
	SPECULAR = foliage_specular;
	METALLIC = 0.0;

	// Warm transmitted sunlight glowing through the fluffy leaf edges. Solid
	// canopy lobes keep a much gentler ambient bounce. Snow-capped crowns dim
	// the transmitted glow slightly so frost never glows like sunlit leaves.
	// Phase 36A: golden-hour backlit translucency. The transmitted light is
	// tinted with warm golden-green so sunlit crowns glow like real leaves held
	// against a low evening sun, instead of glowing flat white-green. The
	// scalar multipliers compensate for the tint's lower luminance so overall
	// glow energy stays at the previous level.
	const vec3 golden_backlight = vec3(0.42, 0.54, 0.20);
	float backlight_scale = 1.0 - snow_cover * 0.35 * snow_crown;
	if (use_leaf_cards) {
		BACKLIGHT = ALBEDO * golden_backlight * (backlight_strength * 2.6) * backlight_scale;
	} else {
		BACKLIGHT = ALBEDO * golden_backlight * 0.34 * backlight_scale;
	}

	// Leaf-cluster normal wobble: perturb the faceted lobe normal with the
	// world-space gradient of the same noise, projected onto the surface plane.
	float bump_fade = dapple_fade;
	if (bump_fade > 0.001) {
		float step_m = 0.09;
		float n0 = fbm3(wp * dapple_fine_scale);
		float nx = fbm3((wp + vec3(step_m, 0.0, 0.0)) * dapple_fine_scale);
		float ny = fbm3((wp + vec3(0.0, step_m, 0.0)) * dapple_fine_scale);
		float nz = fbm3((wp + vec3(0.0, 0.0, step_m)) * dapple_fine_scale);
		vec3 grad = vec3(n0 - nx, n0 - ny, n0 - nz);
		grad -= wn * dot(grad, wn);
		float bump = dapple_normal_strength * bump_fade;
		wn = normalize(wn + grad * bump * 3.0);
	}

	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
