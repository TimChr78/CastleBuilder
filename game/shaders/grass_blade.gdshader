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

// Gentle breeze (damped with distance so TAA never shimmers on sub-pixel blades).
uniform float wind_strength : hint_range(0.0, 1.0) = 0.025;
uniform float wind_speed : hint_range(0.0, 5.0) = 0.9;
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
uniform bool coastal_heath = false;
// Botanical crossed-card grass tuft mode: when enabled, a 6-triangle crossed
// tuft card samples a 512x512 painted grass/seed-head alpha-scissored texture
// instead of wide geometric triangles.
uniform bool use_tuft_card = false;
uniform sampler2D tuft_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

varying float v_t;
varying vec3 v_world_pos;
varying float v_hue;
varying vec3 v_root_wp;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Shared 256x256 white-noise lattice (scripts/noise_lattice.gd).
global uniform sampler2D cb_noise_lattice : filter_nearest, repeat_enable;

float value_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	vec2 u = f * f * (3.0 - 2.0 * f);
	// One gather fetches the four lattice corners (w=00, z=10, x=01, y=11).
	vec4 g = textureGather(cb_noise_lattice, (i + 1.0) * (1.0 / 256.0));
	return mix(mix(g.w, g.z, u.x), mix(g.x, g.y, u.x), u.y);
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

	// Uneven grazed-meadow height clumping: ~55% short grazed turf (0.35-0.55x),
	// ~30% mid turf, ~15% tall wild tussocks (1.25-1.50x), plus small bare-soil
	// pockets collapsed cleanly to 0 so the meadow breaks into organic patches.
	float clump_broad = fbm2(root_wp.xz * 0.14 + vec2(4.3, 9.1));
	float clump_fine = fbm2(root_wp.xz * 0.58 + vec2(17.2, 3.8));
	float clump_field = clump_broad * 0.62 + clump_fine * 0.38;
	float grazed_scale = mix(0.36, 1.42, smoothstep(0.26, 0.76, clump_field));
	// Small 5% bare-earth pockets (matching terrain.gdshader's bare soil mask).
	float bare_pocket = 1.0 - smoothstep(0.18, 0.24, clump_field);
	float final_h = h_scale * grazed_scale * (1.0 - bare_pocket) * dist_fade;

	// Height comes from the mesh; the instance only scales the whole blade.
	VERTEX.y *= final_h;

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

	// Hexaquo view-angle edge fattening applies to narrow geometric ribbons,
	// not crossed 3-card botanical tufts (which already face every angle).
	if (!use_tuft_card) {
		vec3 blade_normal_world = normalize(mat3(MODEL_MATRIX) * vec3(0.0, 0.0, 1.0));
		vec3 to_cam = normalize(CAMERA_POSITION_WORLD - root_wp);
		float facing = abs(dot(to_cam, blade_normal_world));
		float edge_on = 1.0 - smoothstep(0.10, 0.55, facing);
		float widen_band = smoothstep(0.12, 0.32, t) * (1.0 - smoothstep(0.68, 0.88, t));
		VERTEX.x *= mix(1.0, 1.45, edge_on * widen_band);
	}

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
	vec4 card_tex = vec4(1.0);
	if (use_tuft_card) {
		card_tex = texture(tuft_tex, vec2(UV.x, 1.0 - UV.y));
		ALPHA = card_tex.a;
		ALPHA_SCISSOR_THRESHOLD = 0.36;
	}

	// Far blades are only a pixel or two wide: flatten the noise fields toward
	// their mean there so the carpet never shimmers as it recedes.
	float far_mix = smoothstep(70.0, 140.0, distance(v_world_pos, CAMERA_POSITION_WORLD));
	vec2 wp = v_root_wp.xz;

	// Broad drifts keep their shape at distance, while fine detail softens.
	float comm_a = fbm2(wp * 0.04 + vec2(11.3, 5.7));
	float comm_b = fbm2(wp * 0.11 + vec2(3.1, 19.4));
	float comm_c = fbm2(wp * 0.26 + vec2(27.7, 8.2));
	// Grounded Nordic meadow ramp: dark earthy moss-litter root -> rich deep
	// damp-meadow mid-blade -> soft olive-green tip (not neon yellow-lime).
	vec3 albedo = mix(
		vec3(0.045, 0.072, 0.030),
		vec3(0.10, 0.17, 0.062),
		smoothstep(0.0, 0.55, t)
	);
	albedo = mix(albedo, vec3(0.18, 0.25, 0.10), smoothstep(0.42, 1.0, t));

	// Restored lush 4-community wild coastal heath palette (Phase 44A/47):
	// keeps broad drifts visible at distance while preserving deep emerald-moss
	// hollows, russet-purple heather pockets, and subtle per-blade golden stems.
	comm_a = mix(0.5, comm_a, 1.0 - far_mix * 0.55);
	comm_b = mix(0.5, comm_b, 1.0 - far_mix * 0.85);
	comm_c = mix(0.5, comm_c, 1.0 - far_mix);
	float heath_field = comm_a * 0.50 + comm_b * 0.32 + comm_c * 0.18;
	// 1) Dry golden-straw / bentgrass drifts: sun-baked seed-head patches.
	float straw_drift = smoothstep(0.44, 0.68, heath_field);
	// 3) Deep damp emerald-moss hollows: the cool complement of the drifts.
	float damp_hollow = 1.0 - smoothstep(0.40, 0.62, heath_field);
	// 2) Warm russet-purple heather & bracken pockets, driven by the mid and
	// fine octaves so they cut through both the drifts and the hollows.
	float russet_field = comm_b * 0.62 + comm_c * 0.38;
	float russet_patch = smoothstep(0.45, 0.68, russet_field);

	albedo = mix(albedo, vec3(0.28, 0.24, 0.11), straw_drift * 0.48);
	albedo = mix(albedo, vec3(0.19, 0.12, 0.08), russet_patch * 0.45);
	albedo = mix(albedo, vec3(0.07, 0.14, 0.05), damp_hollow * 0.65);

	// 4) Per-blade dry stem / seed-head variation: ~18% of individual blades
	// shift toward warm straw-gold so close-up grass has rich blade-to-blade
	// variety without yellowing the whole lawn.
	float hue = v_hue > 0.001 ? v_hue : hash12(floor(wp * 23.0));
	float straw_blade = step(0.82, hue);
	albedo = mix(
		albedo,
		mix(vec3(0.24, 0.21, 0.10), vec3(0.32, 0.28, 0.13), smoothstep(0.15, 0.90, t)),
		straw_blade * 0.65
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
	if (use_tuft_card) {
		// Preserve the painted tuft texture's individual blade shading, midrib
		// highlights and golden seed-head stalks while tinting with the live
		// biome/community palette.
		float card_luma = dot(card_tex.rgb, vec3(0.2126, 0.7152, 0.0722));
		albedo = mix(albedo * (0.55 + card_luma * 1.45), card_tex.rgb * mix(vec3(1.0), season_grass_tint, 0.55), 0.42);
	}
	float ao = mix(0.24, 1.0, pow(t, 0.80));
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

	// Matte, drier grass blades prevent high-frequency specular TAA shimmering.
	ROUGHNESS = mix(mix(0.94, 0.82, t), 0.90, snow_cover);
	SPECULAR = 0.10;
	METALLIC = 0.0;

	// Subtle sunlit translucency through upper blade tips only.
	BACKLIGHT = ALBEDO * vec3(0.32, 0.34, 0.14) * smoothstep(0.45, 1.0, t) * (1.0 - snow_cover * 0.85);

	// Real-time SDFGI + SSIL provide natural shadow bounce in Forward+; keep
	// EMISSION off so shaded grass sits naturally in deep shade.
	float fill_scale = 1.0 - snow_cover * 0.70;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	EMISSION = ALBEDO * vec3(0.24, 0.30, 0.18) * 0.35 * fill_scale;
#else
	EMISSION = vec3(0.0);
#endif
}
