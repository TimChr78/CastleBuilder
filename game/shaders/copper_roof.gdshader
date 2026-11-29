// Keepwright — standing-seam copper & dark Nordic slate roofs.
//
// Loop 12A hero-material pass. The medieval keep and its round towers need two
// convincing metal/slate roofs at 30-90 m:
//
//   roof_kind == 0 : patinated copper. Thin standing-seam ribs radiate from the
//                    roof axis, band-limited with fwidth so they never alias,
//                    over multi-scale verdigris patina and vertical drip
//                    streaks. Darker weathered bronze-green gathers at the eaves.
//   roof_kind == 1 : dark Nordic slate / tarred wooden shingles. Overlapping
//                    staggered courses with per-shingle tone variation and a
//                    soft stone-slate sheen — never a flat black pancake.
//
// All detail is procedural from the mesh-local position (azimuth + height) and
// world position (patina), so no textures or per-frame uploads are involved.

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 0 = patinated copper, 1 = dark Nordic slate / tarred shingles.
uniform int roof_kind = 0;

// --- Winter snow caps --------------------------------------------------
// Summer-neutral default: no snow until the season system drives this up.
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;

// Number of radial standing seams around the full roof azimuth.
uniform int rib_count = 20;

// --- Patinated copper palette ------------------------------------------
// source_color uniforms are sRGB-decoded by Godot, matching the masonry
// palette conventions used across the project.
uniform vec4 copper_base : source_color = vec4(0.23, 0.42, 0.35, 1.0);
uniform vec4 copper_bright : source_color = vec4(0.34, 0.56, 0.47, 1.0);
uniform vec4 copper_oxidized : source_color = vec4(0.14, 0.24, 0.21, 1.0);

// --- Dark Nordic slate / tarred shingle palette ------------------------
uniform vec4 slate_base : source_color = vec4(0.14, 0.16, 0.19, 1.0);
uniform vec4 slate_highlight : source_color = vec4(0.22, 0.25, 0.29, 1.0);

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_local_pos;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, u.x);
	float nx10 = mix(n010, n110, u.x);
	float nx01 = mix(n001, n101, u.x);
	float nx11 = mix(n011, n111, u.x);
	return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm3(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise3(p);
		p = p * 2.03 + vec3(7.7, 3.1, 11.9);
		amp *= 0.5;
	}
	return sum;
}

// Phase 40A: 2D surface-aligned FBM for roof lichen and soot patches. Roof
// weathering is a plan-space field, so a cheap 2D tap is plenty and keeps the
// extra cost negligible across every dome and pitched cap.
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
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	v_local_pos = VERTEX;
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	vec3 wp = v_world_pos;
	vec3 lp = v_local_pos;

	// Azimuth around the roof axis and height up the slope. Both drive the
	// seam/course layout, so a rotated roof keeps its own seam pattern.
	float angle = atan(lp.z, lp.x);
	float height = lp.y;

	vec3 albedo;
	float roughness;
	float metallic;
	float specular;

	// Mesh vertex colour is an authored tint (rib crown/valley, eave gradient,
	// salt bloom). Raw multiply keeps those ratios as painted; uncoloured
	// meshes arrive white and stay neutral.
	vec3 vertex_tint = mix(vec3(1.0), clamp(COLOR.rgb, vec3(0.0), vec3(1.6)), 0.9);

	if (roof_kind == 1) {
		// ---- Dark Nordic slate / tarred shingles ----------------------
		float course_f = height * 3.8;
		float course = floor(course_f);
		float course_frac = fract(course_f);
		float course_px = fwidth(course_f);

		// Staggered vertical joints: every other course is offset half a
		// shingle, so the roof never reads as a brick lattice.
		float u = (lp.x * 0.82 + lp.z * 0.57) * 4.6 + mod(course, 2.0) * 0.5;
		float shingle = floor(u);
		float shingle_frac = fract(u);
		float u_px = fwidth(u);

		// Per-shingle tone variation (band-limited, so distant courses average
		// into a calm slate face rather than shimmering).
		float tone = hash21(vec2(shingle, course));
		float tone_vis = 1.0 - smoothstep(0.35, 0.90, max(u_px, course_px));
		vec3 slate = mix(slate_base.rgb, slate_highlight.rgb, smoothstep(0.15, 0.85, tone));
		slate = mix(mix(slate_base.rgb, slate_highlight.rgb, 0.45), slate, tone_vis);

		// Weathered mottling so the slate has stone character, never flat black.
		float grain = fbm3(wp * 1.9 + vec3(5.1, 2.7, 9.3));
		slate *= mix(0.90, 1.12, grain);

		// --- Phase 40A: roof lichen/moss & chimney soot wash ------------
		// Pale olive and ochre lichen colonies gather across the slate in two
		// smooth plan-space FBM layers. They are heavier toward the lower eaves
		// where rainwater lingers, so a close-up Keep roof never reads as one
		// clean uniform blue-grey sheet.
		float lichen_broad = fbm2(wp.xz * 0.45 + vec2(3.1, 8.7));
		float lichen_fine = fbm2(wp.xz * 1.35 + vec2(11.9, 2.4));
		float lichen_field = lichen_broad * 0.62 + lichen_fine * 0.38;
		float roof_lichen = smoothstep(0.54, 0.80, lichen_field);
		float eave_wet = 1.0 - smoothstep(0.0, 3.2, height);
		float lichen_amt = roof_lichen * (0.45 + 0.55 * eave_wet);
		vec3 lichen_tone = mix(
			vec3(0.30, 0.32, 0.20),
			vec3(0.42, 0.34, 0.17),
			smoothstep(0.35, 0.75, lichen_fine)
		);
		slate = mix(slate, lichen_tone, lichen_amt * 0.42);

		// Dark charcoal-brown chimney/ridge soot drifts organically across the
		// pitch (10-18%), with slightly higher roughness in the dusty patches
		// so the slate reads rain-washed and genuinely old.
		float roof_soot = smoothstep(
			0.44, 0.80,
			fbm2(wp.xz * 0.22 + vec2(6.4, 1.3)) * 0.60
			+ fbm2(wp.xz * 0.68 + vec2(2.8, 9.6)) * 0.40
		);
		float soot_amt = roof_soot * mix(0.10, 0.18, smoothstep(0.40, 0.75, lichen_broad));
		slate *= 1.0 - soot_amt;
		slate = mix(slate, slate * vec3(0.90, 0.86, 0.78), roof_soot * 0.45);

		// Shadowed underside of every course plus a hairline vertical joint.
		float shadow = 1.0 - smoothstep(0.0, 0.16 + course_px * 1.5, course_frac);
		shadow *= 1.0 - smoothstep(0.22, 0.55, course_px);
		float joint = 1.0 - smoothstep(0.0, 0.05 + u_px * 1.5, min(shingle_frac, 1.0 - shingle_frac));
		joint *= 1.0 - smoothstep(0.22, 0.55, u_px);
		slate *= 1.0 - shadow * 0.55 - joint * 0.28;

		// Soft normal relief across the course lip so rows catch the key light.
		float lip = (1.0 - smoothstep(0.0, 0.22, course_frac)) * (1.0 - smoothstep(0.22, 0.55, course_px));
		wn = normalize(wn - vec3(0.0, 1.0, 0.0) * lip * 0.35);

		albedo = slate;
		// Dusty, lichen-crusted patches read matte; wet eave-run slate stays a
		// touch sleeker from lingering rainwater.
		roughness = clamp(0.58 + soot_amt * 0.55 + lichen_amt * 0.14 - eave_wet * 0.05, 0.40, 0.94);
		metallic = 0.05;
		specular = 0.42;
	} else {
		// ---- Patinated standing-seam copper ---------------------------
		float ribs = max(float(rib_count), 1.0);
		float seam_u = angle / TAU * ribs;
		float f = fract(seam_u);
		float seam_px = fwidth(seam_u);

		// Thin raised seam (bright) with a dark groove on its shadow side.
		// Every edge widens by the pixel footprint, so the rib pattern fades
		// smoothly into flat metal instead of aliasing into a moire star.
		float seam_hi = 1.0 - smoothstep(0.0, 0.045 + seam_px, f);
		float groove = smoothstep(0.045, 0.06, f) * (1.0 - smoothstep(0.10, 0.14 + seam_px, f));
		float seam_vis = 1.0 - smoothstep(0.25, 0.65, seam_px);
		seam_hi *= seam_vis;
		groove *= seam_vis;

		// Multi-scale verdigris patina: broad oxidation fields plus fine bloom.
		float patina_low = fbm3(wp * 0.42 + vec3(3.3, 7.1, 1.7));
		float patina_mid = fbm3(wp * 1.35 + vec3(11.7, 2.9, 6.5));
		float patina = clamp(patina_low * 0.65 + patina_mid * 0.35, 0.0, 1.0);

		vec3 copper = mix(copper_base.rgb, copper_bright.rgb, smoothstep(0.30, 0.78, patina));
		copper = mix(copper, copper_oxidized.rgb, smoothstep(0.52, 0.92, patina) * 0.55);

		// Vertical verdigris drip streaks running down the pitch.
		float drip = fbm3(vec3(wp.x * 2.2, wp.y * 0.35, wp.z * 2.2));
		float drip_mask = smoothstep(0.48, 0.82, drip);
		copper = mix(copper, copper_oxidized.rgb * 1.10, drip_mask * 0.38);

		// --- Phase 40A: aged verdigris streaking & dark oxidized grime ---
		// A lower-frequency patina field stretched vertically down the dome
		// slope lays authentic rainwater streaks: pale verdigris runs where the
		// wash carries copper salts, dark oxidized grime where soot and dirt
		// collect. Seams gather their own grime, so the standing-seam metal
		// reads decades old rather than freshly installed.
		float verd_field = fbm3(vec3(wp.x * 0.55, wp.y * 0.18, wp.z * 0.55) + vec3(4.2, 9.3, 1.6));
		float verd_run = smoothstep(0.46, 0.74, verd_field);
		copper = mix(copper, copper_bright.rgb * 1.06, verd_run * 0.28);
		float oxid_field = fbm3(vec3(wp.x * 0.55, wp.y * 0.16, wp.z * 0.55) + vec3(8.8, 2.1, 5.4));
		float oxid_run = smoothstep(0.50, 0.80, oxid_field) * (1.0 - verd_run * 0.45);
		copper = mix(copper, copper_oxidized.rgb * 0.78, oxid_run * 0.34);

		// Darker weathered bronze-green near the eaves, where water collects.
		// The cap mesh also authors an eave gradient in COLOR, so this stays
		// gentle instead of doubling up into a black rim.
		float eave = 1.0 - smoothstep(0.0, 0.7, height);
		copper = mix(copper, copper_oxidized.rgb * 0.82, eave * 0.22);

		// Seam relief: bright raised rib, shadowed groove beside it.
		copper *= 1.0 + seam_hi * 0.40 - groove * 0.35;
		// Phase 40A: seam darkening where soot and rain dirt settle against the
		// raised rib, so every seam carries a weathered dark line.
		float seam_grime = (seam_hi * 0.55 + groove * 0.90)
			* smoothstep(0.40, 0.78, verd_field);
		copper = mix(copper, copper * 0.80, seam_grime * 0.55);
		// Tilt the normal around the roof axis so the ribs read as real metal.
		vec3 radial = normalize(vec3(cos(angle), 0.0, sin(angle)));
		vec3 tangent = cross(wn, radial);
		if (length(tangent) > 1e-4) {
			wn = normalize(wn + normalize(tangent) * (seam_hi * 0.55 - groove * 0.35));
		}

		albedo = copper;
		// Smooth polished crowns, chalky oxidised valleys.
		roughness = mix(0.40, 0.68, patina);
		roughness = mix(roughness, 0.52, seam_hi);
		metallic = 0.28;
		specular = 0.55;
	}

	// --- Winter snow caps ---------------------------------------------
	// Upward-facing domes and slate caps collect crisp sunlit snow, swept by
	// wind-driven FBM so the cap edge is ragged rather than a painted rim.
	// Steeper lower eaves keep their patinated copper / slate showing through.
	if (snow_cover > 0.001) {
		// Gentle wind breakup so the snow blanket edge is softly ragged instead
		// of a hard painted rim.
		float snow_wind = mix(
			0.76, 1.0, fbm3(wp * 0.45 + vec3(3.0, 0.0, 7.0))
		);
		// Low upward threshold + 0.96 blend: the copper domes wear thick, cozy
		// snow blankets across their upper two-thirds, with patinated teal-copper
		// only peeking around the steeper lower eaves.
		float snow = clamp(smoothstep(0.06, 0.42, wn.y) * snow_wind * snow_cover, 0.0, 1.0);
		float snow_blend = clamp(snow * 0.96, 0.0, 0.96);
		albedo = mix(albedo, vec3(0.92, 0.95, 0.98), snow_blend);
		roughness = mix(roughness, 0.58, snow_blend);
		metallic = mix(metallic, 0.0, snow_blend);
		specular = mix(specular, 0.36, snow_blend);
	}

	ALBEDO = clamp(albedo * vertex_tint, vec3(0.0), vec3(1.0));
	ROUGHNESS = clamp(roughness, 0.0, 1.0);
	METALLIC = metallic;
	SPECULAR = specular;

	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
