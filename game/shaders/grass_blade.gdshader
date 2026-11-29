// Keepwright — Hexaquo-style full-geometry meadow blades.
//
// GPU-instanced 3D blades for the meadow carpet and wildflower clumps. This is a
// full-geometry grass shader: every blade is real, opaque, double-sided
// geometry that is arched, wind-combed, edge-fattened and biome-shaded, so the
// turf reads as a solid lush carpet that melts into `terrain.gdshader` at
// distance with no pop-in and no alpha-test overdraw.
//
// UV contract: UV.y = 0.0 at the blade root, 1.0 at the tip; UV.x runs
// -1.0..+1.0 across the blade (legacy meshes use 0.0..1.0 and still shade).
//
// Per-instance attributes (MultiMesh custom data, all optional):
//   r = height scale, g = natural arch amount, b = hue seed, a = wind phase.
// All four fall back to safe defaults, so legacy tufts and flower clumps that
// never wrote custom data keep rendering exactly as before.

shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Gentle breeze. Set to 0.0 for reduced-motion captures.
uniform float wind_strength : hint_range(0.0, 1.0) = 0.08;
uniform float wind_speed : hint_range(0.0, 5.0) = 1.6;
// Smooth distance shrink: fully grown near, invisible past fade_far. The band
// starts where the terrain turf LOD takes over, so blades dissolve into the
// ground shader instead of popping out of the scatter radius.
uniform float fade_near = 72.0;
uniform float fade_far = 132.0;
uniform vec3 season_tint = vec3(1.0, 1.0, 1.0);
// Live seasonal grass tint written by environment_props.gd / main.gd.
uniform vec3 season_grass_tint = vec3(1.0, 1.0, 1.0);
// Winter rime on the blade tips. Summer default 0.0 keeps turf unchanged.
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Whole-frame Autumn warmth (Phase 8A). Summer-neutral default 0.0.
uniform float autumn_warmth : hint_range(0.0, 1.0) = 0.0;

varying float v_t;
varying vec3 v_world_pos;
varying float v_hue;
varying vec3 v_root_wp;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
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

float fbm2(vec2 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise2(p);
		p *= 2.07;
		amp *= 0.5;
	}
	return sum;
}

void vertex() {
	// 0 at the root, 1 at the pointed tip.
	float t = clamp(UV.y, 0.0, 1.0);

	// Blade root in world space. Every grass wave and fade is keyed off it so
	// neighbouring blades move as one coherent carpet.
	vec3 root_wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;

	// Per-instance shaping. MultiMesh custom data is optional: legacy tufts and
	// wildflower clumps leave it at zero, so every channel falls back to the
	// authored meadow default.
	float h_scale = INSTANCE_CUSTOM.r > 0.001 ? INSTANCE_CUSTOM.r : 1.0;
	float bend = INSTANCE_CUSTOM.g > 0.001 ? INSTANCE_CUSTOM.g : 0.42;
	float hue_seed = INSTANCE_CUSTOM.b;
	float phase = INSTANCE_CUSTOM.a;
	// Legacy geometry that never wrote custom data (the shared wildflower clump
	// mesh, a stale checkout) is centimetre-scale, not a 0.42 m blade. The full
	// Hexaquo arch and gust would tear its petals apart, so legacy meshes get a
	// gentle fraction of the authored motion and keep their previous calm sway.
	float legacy_gain = INSTANCE_CUSTOM.r > 0.001 ? 1.0 : 0.22;

	// Smooth distance scale-down. The blade shrinks toward its root rather than
	// vanishing, so the finite scatter dissolves seamlessly into terrain turf.
	float cam_dist = length(CAMERA_POSITION_WORLD - root_wp);
	float dist_fade = 1.0 - smoothstep(fade_near, fade_far, cam_dist);
	dist_fade = clamp(dist_fade, 0.0, 1.0);

	// Height comes from the mesh; the instance only scales the whole blade.
	VERTEX.y *= h_scale * dist_fade;

	// Quadratic natural arch along local +Z. The blade folds forward more the
	// taller it is and shortens slightly as it bends, so it keeps its length.
	float arch = bend * t * t * h_scale * 0.42 * dist_fade * legacy_gain;
	VERTEX.z += arch;
	VERTEX.y *= 1.0 - 0.10 * t * t * dist_fade;

	// Rolling world-space wind waves: two octaves of phase-locked gusts. The
	// wind vector is world-space, so the whole meadow is combed one way even
	// though every clump is rotated independently. wind_speed scales the
	// timeline (1.6 = the authored default tempo) and wind_strength is the
	// amplitude, so _reduced_motion stills it cleanly at 0.0.
	float ws = wind_speed / 1.6;
	float w_wave = sin(
		root_wp.x * 0.14 + root_wp.z * 0.09 + TIME * 1.55 * ws + phase
	) * 0.65 + sin(
		root_wp.x * 0.37 - root_wp.z * 0.28 + TIME * 2.65 * ws + phase * 1.7
	) * 0.35;
	vec3 wind_world = normalize(vec3(0.82, 0.0, 0.57));
	// Blade local axes in world space, used to express the world wind in the
	// blade's own frame without an expensive matrix inverse.
	vec3 axis_x = normalize(mat3(MODEL_MATRIX) * vec3(1.0, 0.0, 0.0));
	vec3 axis_z = normalize(mat3(MODEL_MATRIX) * vec3(0.0, 0.0, 1.0));
	float gust = w_wave * wind_strength * t * t * h_scale * dist_fade * 1.8 * legacy_gain;
	VERTEX.x += dot(wind_world, axis_x) * gust;
	VERTEX.z += dot(wind_world, axis_z) * gust;

	// Hexaquo view-angle edge fattening: a blade seen nearly edge-on is widened
	// up to 1.45x through its middle so it never collapses into a sub-pixel
	// needle that shimmers or flickers out.
	vec3 blade_normal_world = normalize(mat3(MODEL_MATRIX) * vec3(0.0, 0.0, 1.0));
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - root_wp);
	float facing = abs(dot(to_cam, blade_normal_world));
	float edge_on = 1.0 - smoothstep(0.10, 0.55, facing);
	float widen_band = smoothstep(0.12, 0.32, t) * (1.0 - smoothstep(0.68, 0.88, t));
	VERTEX.x *= mix(1.0, 1.45, edge_on * widen_band);

	// Terrain-matched root normal: the blade base leans hard toward world up so
	// it shades like the turf it grows out of (no dark seams at the roots),
	// while the tip keeps the blade's own surface normal.
	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), NORMAL, 0.15 + 0.55 * t));

	v_t = t;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_hue = hue_seed;
	v_root_wp = root_wp;
}

void fragment() {
	float t = clamp(v_t, 0.0, 1.0);

	// Far blades are only a pixel or two wide: flatten the noise fields toward
	// their mean there so the carpet never shimmers as it recedes.
	float far_mix = smoothstep(70.0, 140.0, distance(v_world_pos, CAMERA_POSITION_WORLD));
	vec2 wp = v_root_wp.xz;

	// --- Macro meadow biome, matched to terrain.gdshader -------------------
	float macro_a = fbm2(wp * 0.032 + vec2(11.3, 5.7));
	float macro_b = fbm2(wp * 0.075 + vec2(3.1, 19.4));
	float macro_c = fbm2(wp * 0.18 + vec2(27.7, 8.2));
	macro_a = mix(0.5, macro_a, 1.0 - far_mix);
	macro_b = mix(0.5, macro_b, 1.0 - far_mix);
	macro_c = mix(0.5, macro_c, 1.0 - far_mix);
	float biome = clamp(macro_a * 0.55 + macro_b * 0.30 + macro_c * 0.15, 0.0, 1.0);

	// Grounded root green -> lush mid-blade emerald -> sunlit olive-gold tip.
	// Linear space, deliberately muted so the carpet never reads neon.
	vec3 albedo = mix(
		vec3(0.11, 0.18, 0.06), vec3(0.22, 0.34, 0.11),
		smoothstep(0.0, 0.55, t)
	);
	albedo = mix(
		albedo, vec3(0.46, 0.52, 0.19),
		smoothstep(0.42, 1.0, t)
	);

	// Warm golden-ochre dry bentgrass drifts and deep emerald damp hollows.
	float dry_patch = smoothstep(0.48, 0.74, biome);
	float damp_hollow = 1.0 - smoothstep(0.30, 0.52, biome);
	albedo *= mix(vec3(1.0), vec3(1.24, 1.12, 0.74), dry_patch * 0.85);
	albedo *= mix(vec3(1.0), vec3(0.76, 0.96, 0.78), damp_hollow * 0.75);

	// Per-blade hue: roughly 18% of blades carry dry straw / seed-head gold,
	// the rest stay varied meadow green. Legacy meshes without custom data get
	// a stable hash of the clump position instead.
	float hue = v_hue > 0.001 ? v_hue : hash12(floor(wp * 23.0));
	float straw = smoothstep(0.78, 0.90, hue);
	albedo = mix(
		albedo,
		mix(vec3(0.52, 0.44, 0.19), vec3(0.62, 0.54, 0.26), smoothstep(0.2, 0.9, t)),
		straw * 0.85
	);

	// Authored COLOR nudges the biome shade without flattening it. Only the
	// chromatic part is used, so an uncoloured (white) instance leaves the
	// meadow palette untouched. The stream is authored in sRGB, so decode it
	// for Forward+.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 inst = COLOR.rgb;
#else
	vec3 inst = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
#endif
	vec3 colour_tint = inst / max(max(inst.r, max(inst.g, inst.b)), 1e-4);
	albedo *= mix(vec3(1.0), colour_tint, 0.30);

	// Seasonal tint: neutralised in Autumn, exactly as terrain.gdshader does, so
	// the golden season multiplier never stacks on top of the autumn palette.
	albedo *= mix(season_grass_tint, vec3(1.0), autumn_warmth);
	albedo *= season_tint;

	// Soft root-to-tip AO. The meadow floor sits in its own shade, which gives
	// the carpet depth without paying for blade shadow casting.
	float ao = mix(0.48, 1.0, pow(t, 0.65));
	albedo *= ao;

	// Autumn: golden-straw and ochre-russet, deeper toward the root.
	if (autumn_warmth > 0.001) {
		vec3 autumn_blade = mix(
			vec3(0.30, 0.22, 0.09),
			vec3(0.42, 0.30, 0.11),
			smoothstep(0.15, 0.90, t)
		);
		albedo = mix(albedo, autumn_blade, autumn_warmth * 0.85);
	}

	// Winter: cool crisp Nordic rime dusts the upper blades smoothly, leaving
	// the sheltered meadow floor warm beneath the frost line.
	float rime = snow_cover * smoothstep(0.15, 0.85, t);
	albedo = mix(albedo, vec3(0.84, 0.88, 0.93), rime * 0.92);

	ALBEDO = clamp(albedo, vec3(0.0), vec3(1.0));

	// Matte, drier roots and slightly waxy sunlit tips; snow roughens it again.
	ROUGHNESS = mix(mix(0.88, 0.62, t), 0.88, snow_cover);
	SPECULAR = 0.22;
	METALLIC = 0.0;

	// Golden-hour sunlight glowing through the carpet. Frost kills the glow.
	BACKLIGHT = ALBEDO * vec3(0.58, 0.54, 0.24) * t * (1.0 - snow_cover * 0.85);

	// Sky-hemisphere fill on shaded undersides so blade backs lit only by the
	// sky never crush to black. Compatibility already receives ambient light,
	// so its emissive share is scaled down. Frost dims the green fill.
	float fill_scale = 1.0 - snow_cover * 0.70;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	EMISSION = ALBEDO * vec3(0.24, 0.30, 0.18) * 0.35 * fill_scale;
#else
	EMISSION = ALBEDO * vec3(0.24, 0.30, 0.18) * 0.65 * fill_scale;
#endif
}
