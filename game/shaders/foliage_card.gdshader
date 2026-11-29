// Keepwright — alpha-tested botanical leaf-card foliage.
//
// Dedicated shader for the fluffy leaf-card canopies (broadleaf, birch and the
// pine bough cards). Unlike the spherical-lobe `foliage.gdshader`, the painted
// leaf-cluster texture owns the silhouette: every card is alpha-scissored so
// the crown reads as crisp, individually-cut botanical leaves with zero sorting
// artifacts, and the depth prepass keeps the thousands of overlapping cards
// correctly self-occluded.
//
// Per-vertex COLOR contract authored by the tree builder:
//   r = baked crown-depth ambient occlusion (0 = deep interior, 1 = sunlit rim)
//   g = tip sway weight, so only the outer leaf tips flutter
//   b = per-card hue/value jitter seed
// MultiMesh multiplies its per-instance tint into the same COLOR stream, so a
// single varying still carries the whole forest palette.
//
// Seasonal uniforms (`season_tint`, `snow_cover`, `autumn_warmth`,
// `wind_strength`, `alpha_scissor`) are the same names `environment_props.gd`
// writes into every foliage material, so season switches and `_reduced_motion`
// flow through unchanged.

shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

// Painted leaf-cluster / pine-bough alpha texture.
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Crisp botanical cut-out. Higher values thin the crown, lower values fatten it.
uniform float alpha_scissor : hint_range(0.1, 0.9) = 0.42;
// Authored base tint for the leaf texture (white leaves the texture untouched).
uniform vec3 base_tint : source_color = vec3(1.0, 1.0, 1.0);
// Live seasonal tint written by environment_props.gd / main.gd.
uniform vec3 season_tint = vec3(1.0, 1.0, 1.0);
// Winter snow dusting on upward-facing leaf cards. Summer default 0.0.
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Phase 44B: 0..1 autumn strength. Deciduous crowns get a high value and take
// one of three species-hashed autumn hues; evergreen pines are passed a low
// 0.08 so they stay rich dark pine-green.
uniform float autumn_warmth : hint_range(0.0, 1.0) = 0.0;
// Gentle organic flutter. Set to 0.0 for reduced-motion captures.
uniform float wind_strength : hint_range(0.0, 1.0) = 0.08;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec2 v_root_xz;
varying float v_ao;
varying float v_card_jitter;

// Cheap 2D hash used for deterministic per-tree palette spreads and card jitter.
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
	vec3 p3 = fract(p * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Two-octave fine snow noise: settles frost organically into crown crevices.
float fbm2(vec2 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 2; i++) {
		sum += amp * value_noise2(p);
		p = p * 2.07 + vec2(13.1, 7.7);
		amp *= 0.5;
	}
	return sum;
}

void vertex() {
	// World-space tree origin drives both the wind phase and the per-tree
	// palette, so every card of one tree moves and tints as a single crown.
	vec3 tree_origin = MODEL_MATRIX[3].xyz;
	v_root_xz = tree_origin.xz;
	v_ao = COLOR.r;
	v_card_jitter = COLOR.b;

	// Gentle organic flutter: only the outer tips (COLOR.g) move, and the
	// whole sway scales by wind_strength so reduced motion stills it at 0.0.
	// Two offset sine octaves phase-locked to the tree's world footprint give a
	// soft non-repeating breeze without any per-card randomness that would
	// shimmer.
	float sway = clamp(COLOR.g, 0.0, 1.0);
	float phase = tree_origin.x * 0.71 + tree_origin.z * 0.53;
	float breeze = sin(TIME * 1.55 + phase) * 0.65
		+ sin(TIME * 2.65 + phase * 1.73) * 0.35;
	// World wind expressed in the card's local axes (no matrix inverse needed).
	vec3 wind_world = normalize(vec3(0.82, 0.0, 0.57));
	vec3 axis_x = normalize(mat3(MODEL_MATRIX) * vec3(1.0, 0.0, 0.0));
	vec3 axis_z = normalize(mat3(MODEL_MATRIX) * vec3(0.0, 0.0, 1.0));
	vec3 wind_local = vec3(dot(wind_world, axis_x), 0.0, dot(wind_world, axis_z));
	float amp = sway * wind_strength * 0.35;
	VERTEX += wind_local * breeze * amp;
	// A touch of perpendicular lift keeps the flutter from looking planar.
	VERTEX.y += sin(TIME * 3.1 + phase * 1.37) * sway * wind_strength * 0.05;

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	vec3 wp = v_world_pos;

	// The painted texture owns leaf detail; alpha-scissor it into crisp cards.
	vec4 tex = texture(leaf_tex, UV);
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;

	// Base palette: leaf texture × authored base tint × season tint.
	// Note: COLOR.rgb carries packed vertex channels (r=AO, g=sway, b=jitter),
	// NOT an RGB tint, so we never multiply albedo by COLOR.rgb.
	vec3 albedo = tex.rgb * base_tint * season_tint;
	// Preserve the leaf texture's own luminance and vein detail for every
	// palette shift below.
	float leaf_luma = dot(tex.rgb, vec3(0.2126, 0.7152, 0.0722));

	// Per-tree ±15% natural hue/value spread. Neighbouring crowns of the same
	// species read as individuals while each tree stays perfectly stable.
	float tree_hash = hash12(floor(v_root_xz * 0.25));
	float card_hash = hash12(vec2(v_card_jitter * 37.1, tree_hash * 91.7));
	float hue = (tree_hash - 0.5) * 0.30;             // ±0.15 hue drift
	float value = 1.0 + (tree_hash - 0.5) * 0.30       // ±15% per-tree value
		+ (card_hash - 0.5) * 0.08;                    // subtle per-card jitter
	// Nudge red/blue in opposition for an olive↔emerald↔bronze hue drift.
	vec3 hue_tint = vec3(1.0 + hue * 0.55, 1.0 + hue * 0.10, 1.0 - hue * 0.55);
	albedo *= hue_tint * value;

	// Phase 44B: species-true Autumn. A per-tree hash picks one of three muted
	// Nordic autumn families so the forest is not one neon-orange wash:
	//   ~30% late-green olive-bronze, ~35% golden ochre, ~35% russet copper.
	// Pines receive a low autumn_warmth and stay rich dark evergreen.
	if (autumn_warmth > 0.001) {
		vec3 autumn_col;
		if (tree_hash < 0.30) {
			autumn_col = vec3(0.24, 0.25, 0.11);   // muted olive-bronze
		} else if (tree_hash < 0.65) {
			autumn_col = vec3(0.46, 0.34, 0.10);   // warm golden ochre
		} else {
			autumn_col = vec3(0.38, 0.16, 0.06);   // deep russet copper
		}
		// Modulate the autumn hue by the leaf texture's luminance so veins,
		// shading and cut-out detail stay intact inside the new colour.
		vec3 autumn_tinted = autumn_col * (0.32 + leaf_luma * 1.85);
		albedo = mix(albedo, autumn_tinted, autumn_warmth * 0.88);
	}

	// Phase 44B: Nordic Winter. Cool and deepen exposed evergreen foliage, then
	// feather crisp cool-white snow onto upward-facing cards only, so dark
	// green/brown boughs show underneath and the crown never becomes a white
	// cotton ball.
	if (snow_cover > 0.001) {
		// Cool, slightly darker winter needles.
		albedo = mix(albedo, albedo * vec3(0.72, 0.82, 0.90), snow_cover * 0.55);
		float fine = fbm2(wp.xz * 6.3 + vec2(1.7, 9.1));
		float snow_mask = smoothstep(0.15, 0.78, wn.y)
			* (0.45 + 0.55 * fine) * snow_cover;
		snow_mask = clamp(snow_mask, 0.0, 1.0);
		vec3 cool_snow = vec3(0.84, 0.88, 0.93);
		albedo = mix(albedo, cool_snow, snow_mask);
	}

	// Baked crown-depth AO: deep interior shade, bright sunlit rim.
	albedo *= mix(0.38, 1.0, clamp(v_ao, 0.0, 1.0));

	ALBEDO = clamp(albedo, vec3(0.0), vec3(1.0));

	ROUGHNESS = mix(0.76, 0.88, snow_cover);
	SPECULAR = 0.20;
	METALLIC = 0.0;

	// Warm sunlit translucency through the outer rim, dimmed on the shaded
	// interior and by snow so frost never glows like a sunlit leaf.
	BACKLIGHT = ALBEDO * vec3(0.65, 0.58, 0.25)
		* clamp(v_ao, 0.2, 1.0) * (1.0 - snow_cover * 0.85);

	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
