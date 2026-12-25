// Shared body of the castle masonry shader. Included by
// masonry_simple.gdshader (hot path: cull_back, no discard, so early-Z rejects
// hidden wall faces) and masonry_cutaway.gdshader (dollhouse: cull_disabled,
// defines MASONRY_CUTAWAY for the clip plane and the cut-face tint). Edit the
// look here so the two passes can never drift apart.

// Step 2 lean CC0 PBR masonry shader (~150 lines vs 2,225-line legacy shader).
// Samples a photogrammetry-scanned CC0 PBR set with world-space triplanar
// mapping, proper world-space tangent basis for crisp normal-map bumps,
// close-range height parallax relief, stochastic tile breakup, and matte
// weathered Nordic stone grading.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D height_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool dual_brick_mode = false;
uniform sampler2D brick_albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_ao_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_tile_albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_tile_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_tile_roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_tile_ao_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slate_roof_albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slate_roof_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slate_roof_roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slate_roof_ao_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float brick_transition_y = 6.2;
// One round tower laid in brick above a stone base (Bohus's Röda Tornet):
// xy = plan centre (world x, z), z = drum radius, w = world y where the brick
// starts. Set from the site look's brick_tower_names (main._apply_brick_towers).
uniform bool brick_drum_enabled = false;
uniform vec4 brick_drum = vec4(0.0, 0.0, 0.0, 0.0);
// Limewashed domestic ranges (SiteLook.range_render_*): up to 8 oriented
// boxes from main._apply_range_render. a = (centre x, centre z, half length,
// half width), b = (cos yaw, sin yaw, eaves y, gable apex y).
uniform int range_box_count = 0;
uniform vec4 range_box_a[8];
uniform vec4 range_box_b[8];
uniform vec4 range_render_color : source_color = vec4(0.80, 0.77, 0.70, 1.0);
uniform float range_render_cover : hint_range(0.0, 1.0) = 0.82;

uniform vec3 stone_tint : source_color = vec3(0.72, 0.76, 0.82);
uniform float desaturate : hint_range(0.0, 1.0) = 0.38;
uniform float tile_scale : hint_range(0.05, 1.0) = 0.24;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.95;
uniform float parallax_depth : hint_range(0.0, 0.08) = 0.036;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.78;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float macro_variation : hint_range(0.0, 0.4) = 0.24;
uniform float build_front : hint_range(0.0, 1.0) = 1.0;

#ifdef MASONRY_CUTAWAY
// --- Dollhouse cutaway (M3.1) -----------------------------------------
// 0 = off, 1 = horizontal Y clip, 2 = vertical X clip, 3 = vertical Z clip.
// Every face on the positive side of the plane is discarded, and the exposed
// cross-section is tinted as warm rubble-core stone.
uniform int cutaway_mode = 0;
uniform float cutaway_pos = 100.0;
// Width of the warm cross-section band around the cut plane (metres).
uniform float cutaway_band = 0.16;
uniform vec4 cutaway_core_color : source_color = vec4(0.42, 0.37, 0.31, 1.0);
#endif

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_ao;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	float n = hash21(p);
	return vec2(n, hash21(p + n * 17.3));
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// 2-tap stochastic tile offset (Inigo Quilez technique) with explicit gradients.
vec4 sample_notile(sampler2D tex, vec2 uv, vec2 ddx, vec2 ddy) {
	float k = vnoise(uv * 0.35);
	float l = k * 8.0;
	float f = fract(l);
	float ia = floor(l);
	float ib = ia + 1.0;
	vec2 off_a = hash22(vec2(ia, ia * 1.7));
	vec2 off_b = hash22(vec2(ib, ib * 1.7));
	vec2 uv_a = vec2(mod(ia, 2.0) > 0.5 ? -uv.x : uv.x, uv.y) + off_a;
	vec2 uv_b = vec2(mod(ib, 2.0) > 0.5 ? -uv.x : uv.x, uv.y) + off_b;
	vec4 ca = textureGrad(tex, uv_a, ddx, ddy);
	vec4 cb = textureGrad(tex, uv_b, ddx, ddy);
	return mix(ca, cb, smoothstep(0.2, 0.8, f));
}

// Normal-map version that flips X when U is mirrored so lighting stays coherent.
vec3 sample_notile_normal(sampler2D tex, vec2 uv, vec2 ddx, vec2 ddy) {
	float k = vnoise(uv * 0.35);
	float l = k * 8.0;
	float f = fract(l);
	float ia = floor(l);
	float ib = ia + 1.0;
	vec2 off_a = hash22(vec2(ia, ia * 1.7));
	vec2 off_b = hash22(vec2(ib, ib * 1.7));
	bool flip_a = mod(ia, 2.0) > 0.5;
	bool flip_b = mod(ib, 2.0) > 0.5;
	vec2 uv_a = vec2(flip_a ? -uv.x : uv.x, uv.y) + off_a;
	vec2 uv_b = vec2(flip_b ? -uv.x : uv.x, uv.y) + off_b;
	vec3 na = textureGrad(tex, uv_a, ddx, ddy).rgb * 2.0 - 1.0;
	vec3 nb = textureGrad(tex, uv_b, ddx, ddy).rgb * 2.0 - 1.0;
	if (flip_a) { na.x = -na.x; }
	if (flip_b) { nb.x = -nb.x; }
	return normalize(mix(na, nb, smoothstep(0.2, 0.8, f)));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_ao = mix(0.65, 1.0, COLOR.r);

	float order = CUSTOM0.x;
	if (build_front < 0.999 && order > build_front) {
		VERTEX = vec3(0.0, -9999.0, 0.0);
	}
}

void fragment() {
#ifdef MASONRY_CUTAWAY
	// Discard everything on the positive side of the active plane. Back faces
	// survive (cull_disabled) so the cut exposes the wall core, not a shell.
	if ((cutaway_mode == 1 && v_world_pos.y > cutaway_pos)
			|| (cutaway_mode == 2 && v_world_pos.x > cutaway_pos)
			|| (cutaway_mode == 3 && v_world_pos.z > cutaway_pos)) {
		discard;
	}
#endif
	vec3 wn = normalize(v_world_normal);
	vec3 an = abs(wn);

	// Build a true orthonormal world-space tangent frame matching the chosen
	// triplanar projection axis so normal maps & parallax sculpt real 3D bumps.
	vec2 uv;
	vec3 t_world;
	vec3 b_world;
	if (an.y > an.x && an.y > an.z) {
		uv = v_world_pos.xz * tile_scale;
		t_world = vec3(1.0, 0.0, 0.0);
		b_world = vec3(0.0, 0.0, wn.y >= 0.0 ? 1.0 : -1.0);
	} else if (an.x > an.z) {
		float sx = wn.x >= 0.0 ? 1.0 : -1.0;
		uv = vec2(v_world_pos.z * sx, -v_world_pos.y) * tile_scale;
		t_world = vec3(0.0, 0.0, sx);
		b_world = vec3(0.0, -1.0, 0.0);
	} else {
		float sz = wn.z >= 0.0 ? -1.0 : 1.0;
		uv = vec2(v_world_pos.x * sz, -v_world_pos.y) * tile_scale;
		t_world = vec3(sz, 0.0, 0.0);
		b_world = vec3(0.0, -1.0, 0.0);
	}
	// Gram-Schmidt orthogonalise against curved tower normals.
	t_world = normalize(t_world - wn * dot(t_world, wn));
	b_world = normalize(cross(wn, t_world));

	vec2 ddx = dFdx(uv);
	vec2 ddy = dFdy(uv);

	// Close-range height parallax (fades cleanly past 28 m so distant walls pay 0).
	vec3 view_world = CAMERA_POSITION_WORLD - v_world_pos;
	float cam_dist = length(view_world);
	if (cam_dist < 28.0 && parallax_depth > 0.0001) {
		vec3 vd = view_world / max(cam_dist, 0.001);
		float ndotv = max(dot(vd, wn), 0.25);
		vec2 p_dir = vec2(dot(vd, t_world), dot(vd, b_world)) / ndotv;
		float fade = 1.0 - smoothstep(14.0, 28.0, cam_dist);
		float h = sample_notile(height_tex, uv, ddx, ddy).r;
		uv -= p_dir * ((1.0 - h) * parallax_depth * fade);
	}

	vec3 alb = sample_notile(albedo_tex, uv, ddx, ddy).rgb;
	vec3 ts_nrm = sample_notile_normal(normal_tex, uv, ddx, ddy);
	float rgh = sample_notile(roughness_tex, uv, ddx, ddy).r;
	float tex_ao = sample_notile(ao_tex, uv, ddx, ddy).r;

	float dual_brick_mask_out = 0.0;
	float slate_roof_mask = 0.0;
	float brick_drum_mask = 0.0;
	float range_mask = 0.0;
	if (dual_brick_mode) {
		// Trakai Island Castle dual-zone CC0 PBR Baltic Brick Gothic masonry:
		// glacial fieldstone rubble below ~6.2 m transitioning crisply into
		// warm sunlit Baltic red brick above, and `clay_roof_tiles_02` on
		// sloped Range roofs (Ducal Palace wings & Foreburg casemates).
		vec2 brick_uv = uv * 1.45;
		// Smooth dual-tap offset blend (no mirroring or hard cell seams) breaks
		// up repeating brick grid patterns across tall flat Donjon & Palace walls.
		float brick_mix = smoothstep(
			0.22,
			0.78,
			vnoise(v_world_pos.xz * 0.14 + vec2(v_world_pos.y * 0.16, 4.3)) * 0.65
			+ vnoise(v_world_pos.xz * 0.34 + vec2(-v_world_pos.y * 0.28, 9.1)) * 0.35
		);
		vec2 brick_uv2 = brick_uv + vec2(0.53, 0.37);
		vec3 brick_alb = mix(
			texture(brick_albedo_tex, brick_uv).rgb,
			texture(brick_albedo_tex, brick_uv2).rgb,
			brick_mix
		);
		vec3 brick_nrm = normalize(mix(
			texture(brick_normal_tex, brick_uv).rgb * 2.0 - 1.0,
			texture(brick_normal_tex, brick_uv2).rgb * 2.0 - 1.0,
			brick_mix
		));
		float brick_rgh = mix(
			texture(brick_roughness_tex, brick_uv).r,
			texture(brick_roughness_tex, brick_uv2).r,
			brick_mix
		);
		float brick_ao = mix(
			texture(brick_ao_tex, brick_uv).r,
			texture(brick_ao_tex, brick_uv2).r,
			brick_mix
		);

		// South Gatehouse tower is red brick down to its low stone plinth;
		// curtains and artillery towers carry tall glacial fieldstone bases.
		float in_gatehouse = smoothstep(-6.8, -6.1, v_world_pos.x)
			* (1.0 - smoothstep(2.1, 2.8, v_world_pos.x))
			* smoothstep(26.2, 26.9, v_world_pos.z)
			* (1.0 - smoothstep(35.1, 35.8, v_world_pos.z));
		float local_trans_y = mix(brick_transition_y, 2.55, in_gatehouse);
		float seam_noise = (vnoise(v_world_pos.xz * 0.26 + vec2(3.7, 9.1)) - 0.5) * 0.95
			+ (vnoise(v_world_pos.xz * 0.90) - 0.5) * 0.35;
		float brick_mask = smoothstep(
			local_trans_y - 0.24,
			local_trans_y + 0.28,
			v_world_pos.y + seam_noise
		);

		// Glacial moraine fieldstone: the rounded rubble set (cc0_stone_wall) is
		// a warm buff limestone, so pull it toward the cool grey of Lithuanian
		// erratics while keeping some of each stone's own warm/pink variation,
		// and keep the dark mortar crevices.
		float stone_luma = dot(alb, vec3(0.299, 0.587, 0.114));
		// Grade measured against docs/lookdev/references/trakai: the
		// reference fieldstone is mid grey-brown (linear ~0.15), the raw set
		// is ~0.31, so the multiplier roughly halves it.
		vec3 fieldstone = mix(alb, vec3(stone_luma), 0.40) * vec3(0.50, 0.48, 0.50);
		float boulder_contrast = mix(0.62, 1.10, smoothstep(0.18, 0.82, tex_ao));
		fieldstone *= boulder_contrast;

		// Rich, warm sunlit Baltic Brick Gothic terracotta-red brickwork
		// (deep burnt orange-red in sun, never muddy brown or pale peach).
		vec3 brick_lifted = pow(max(brick_alb, vec3(0.001)), vec3(0.88));
		vec3 gothic_brick = brick_lifted * vec3(1.14, 0.64, 0.50);
		float brick_luma = dot(gothic_brick, vec3(0.299, 0.587, 0.114));
		gothic_brick = mix(vec3(brick_luma), gothic_brick, 1.18);
		float clinker = vnoise(v_world_pos.xz * 0.38 + vec2(v_world_pos.y * 0.30, 2.1));
		gothic_brick *= mix(0.94, 1.06, clinker);
		// Keep brick AO gentle so mortar stays crisp without blackening the wall.
		brick_ao = mix(0.76, 1.0, brick_ao);

		// Sloped clay-tile roofs on keep-core Range meshes (Ducal Palace & casemates)
		// with smooth dual-tap breakup so long roof slopes never show repeating grids.
		float roof_slope = smoothstep(0.32, 0.52, wn.y) * smoothstep(6.2, 7.6, v_world_pos.y);
		if (roof_slope > 0.01) {
			vec3 r_horiz = normalize(vec3(-wn.z, 0.0, wn.x) + vec3(1e-5, 0.0, 0.0));
			float r_sin = max(sqrt(max(1.0 - wn.y * wn.y, 0.0)), 0.35);
			vec2 r_uv = vec2(dot(v_world_pos.xz, r_horiz.xz), -v_world_pos.y / r_sin) * 0.52;
			float r_mix = smoothstep(0.25, 0.75, vnoise(v_world_pos.xz * 0.16 + vec2(5.1, 2.9)));
			vec2 r_uv2 = r_uv + vec2(0.47, 0.31);
			vec3 r_alb = mix(
				texture(roof_tile_albedo_tex, r_uv).rgb,
				texture(roof_tile_albedo_tex, r_uv2).rgb,
				r_mix
			) * vec3(0.92, 0.64, 0.46);
			// Organic olive-green moss/lichen weathering streaks on sloped
			// casemate & Ducal Palace terracotta roofs (matches 02_foreburg_courtyard).
			float r_moss_n = vnoise(v_world_pos.xz * 0.20 + vec2(3.4, 7.8)) * 0.60
				+ vnoise(v_world_pos.xz * 0.62 + vec2(9.1, 1.7)) * 0.40;
			float r_moss = smoothstep(0.54, 0.80, r_moss_n);
			r_alb = mix(r_alb, vec3(0.18, 0.22, 0.08), r_moss * 0.46);
			float r_soot = smoothstep(0.56, 0.86, vnoise(v_world_pos.xz * 0.28 + vec2(12.3, 4.5)));
			r_alb = mix(r_alb, r_alb * vec3(0.62, 0.58, 0.52), r_soot * 0.24);
			if (snow_cover > 0.01) {
				float r_sn = vnoise(v_world_pos.xz * 0.32 + vec2(6.1, 2.7)) * 0.65
					+ vnoise(v_world_pos.xz * 1.05 + vec2(13.4, 5.2)) * 0.35;
				float r_snow_mask = smoothstep(0.24, 0.66, r_sn * 0.75 + wn.y * 0.55) * snow_cover;
				r_alb = mix(r_alb, mix(vec3(0.86, 0.91, 0.97), vec3(0.95, 0.97, 1.00), r_sn), r_snow_mask * 0.90);
			}
			vec3 r_nrm = normalize(mix(
				texture(roof_tile_normal_tex, r_uv).rgb * 2.0 - 1.0,
				texture(roof_tile_normal_tex, r_uv2).rgb * 2.0 - 1.0,
				r_mix
			));
			float r_rgh = mix(
				texture(roof_tile_roughness_tex, r_uv).r,
				texture(roof_tile_roughness_tex, r_uv2).r,
				r_mix
			);
			float r_ao = mix(
				texture(roof_tile_ao_tex, r_uv).r,
				texture(roof_tile_ao_tex, r_uv2).r,
				r_mix
			);
			gothic_brick = mix(gothic_brick, r_alb, roof_slope);
			brick_nrm = normalize(mix(brick_nrm, r_nrm, roof_slope));
			brick_rgh = mix(brick_rgh, r_rgh, roof_slope);
			brick_ao = mix(brick_ao, r_ao, roof_slope);
			brick_mask = max(brick_mask, roof_slope);
		}

		alb = mix(fieldstone, gothic_brick, brick_mask);
		ts_nrm = normalize(mix(ts_nrm, brick_nrm, brick_mask));
		rgh = mix(rgh, brick_rgh, brick_mask);
		tex_ao = mix(tex_ao, brick_ao, brick_mask);
		dual_brick_mask_out = brick_mask;
	} else {
		// Bohus & Nordic/Welsh inner courtyard Range roofs: pitched roof slopes
		// (wn.y in ~0.42..0.88, excluding flat horizontal wall-walks & battered
		// walls) use CC0 weathered dark Nordic roof slates instead of wall stone.
		float s_slope = smoothstep(0.36, 0.50, wn.y) * (1.0 - smoothstep(0.86, 0.95, wn.y));
		if (s_slope > 0.01) {
			vec3 s_horiz = normalize(vec3(-wn.z, 0.0, wn.x) + vec3(1e-5, 0.0, 0.0));
			float s_sin = max(sqrt(max(1.0 - wn.y * wn.y, 0.0)), 0.35);
			vec2 s_uv = vec2(dot(v_world_pos.xz, s_horiz.xz), -v_world_pos.y / s_sin) * 0.46;
			float s_mix = smoothstep(0.25, 0.75, vnoise(v_world_pos.xz * 0.18 + vec2(4.2, 6.9)));
			vec2 s_uv2 = s_uv + vec2(0.49, 0.33);
			vec3 s_alb = mix(
				texture(slate_roof_albedo_tex, s_uv).rgb,
				texture(slate_roof_albedo_tex, s_uv2).rgb,
				s_mix
			);
			float s_luma = dot(s_alb, vec3(0.299, 0.587, 0.114));
			// E3: the old (0.22, 0.26, 0.33) tint put the slate at ~0.04 linear
			// albedo (charcoal), so every shaded roof plane and valley read as a
			// black slot from the overview. Weathered roofing slate is ~0.08-0.12.
			// Broad sunlit range roofs read as pale concrete at 0.50-0.64.
			s_alb = mix(s_alb, vec3(s_luma), 0.35) * vec3(0.40, 0.44, 0.53);
			// Subtle green Nordic moss patina along weathered slate overlaps.
			float s_moss = smoothstep(0.56, 0.82, vnoise(v_world_pos.xz * 0.28 + vec2(7.1, 3.3)));
			s_alb = mix(s_alb, vec3(0.11, 0.15, 0.07), s_moss * 0.22 * (1.0 - snow_cover * 0.85));
			if (snow_cover > 0.01) {
				float s_sn = vnoise(v_world_pos.xz * 0.32 + vec2(6.1, 2.7)) * 0.65
					+ vnoise(v_world_pos.xz * 1.05 + vec2(13.4, 5.2)) * 0.35;
				float s_snow_mask = smoothstep(0.24, 0.66, s_sn * 0.75 + wn.y * 0.55) * snow_cover;
				s_alb = mix(s_alb, mix(vec3(0.86, 0.91, 0.97), vec3(0.95, 0.97, 1.00), s_sn), s_snow_mask * 0.88);
			}
			vec3 s_nrm = normalize(mix(
				texture(slate_roof_normal_tex, s_uv).rgb * 2.0 - 1.0,
				texture(slate_roof_normal_tex, s_uv2).rgb * 2.0 - 1.0,
				s_mix
			));
			float s_rgh = mix(
				texture(slate_roof_roughness_tex, s_uv).r,
				texture(slate_roof_roughness_tex, s_uv2).r,
				s_mix
			);
			float s_ao = mix(
				texture(slate_roof_ao_tex, s_uv).r,
				texture(slate_roof_ao_tex, s_uv2).r,
				s_mix
			);
			alb = mix(alb, s_alb, s_slope);
			ts_nrm = normalize(mix(ts_nrm, s_nrm, s_slope));
			rgh = mix(rgh, s_rgh, s_slope);
			tex_ao = mix(tex_ao, s_ao, s_slope);
			slate_roof_mask = s_slope;
		}
		if (brick_drum_enabled) {
			float d_axis = length(v_world_pos.xz - brick_drum.xy);
			float b_seam = (vnoise(v_world_pos.xz * 0.9 + vec2(v_world_pos.y * 0.31, 2.3)) - 0.5) * 0.7;
			brick_drum_mask = (1.0 - smoothstep(brick_drum.z + 0.05, brick_drum.z + 0.30, d_axis))
				* smoothstep(brick_drum.w - 0.25, brick_drum.w + 0.25, v_world_pos.y + b_seam)
				* (1.0 - slate_roof_mask);
			if (brick_drum_mask > 0.01) {
				vec2 d_uv = uv * 1.45;
				vec3 d_alb = texture(brick_albedo_tex, d_uv).rgb;
				// Weathered Swedish 16th-century red brick: deeper and duller
				// than Trakai's sunlit Baltic brick, sooted by the granite.
				vec3 d_luma = vec3(dot(d_alb, vec3(0.299, 0.587, 0.114)));
				d_alb = mix(d_luma, d_alb, 0.85) * vec3(0.86, 0.60, 0.52);
				vec3 d_nrm = texture(brick_normal_tex, d_uv).rgb * 2.0 - 1.0;
				alb = mix(alb, d_alb, brick_drum_mask);
				ts_nrm = normalize(mix(ts_nrm, d_nrm, brick_drum_mask));
				rgh = mix(rgh, texture(brick_roughness_tex, d_uv).r, brick_drum_mask);
				tex_ao = mix(tex_ao, mix(0.76, 1.0, texture(brick_ao_tex, d_uv).r), brick_drum_mask);
			}
		}
		for (int i = 0; i < range_box_count; i++) {
			vec4 ra = range_box_a[i];
			vec4 rb = range_box_b[i];
			vec2 d = v_world_pos.xz - ra.xy;
			float lu = d.x * rb.x + d.y * rb.y;
			float lv = -d.x * rb.y + d.y * rb.x;
			float inside = (1.0 - smoothstep(ra.z + 0.32, ra.z + 0.42, abs(lu)))
				* (1.0 - smoothstep(ra.w + 0.32, ra.w + 0.42, abs(lv)));
			// Side walls up to the eaves; the gable ends (faces along the
			// length axis) carry on up to the apex.
			float gable_face = step(0.7, abs(dot(wn.xz, rb.xy)));
			float top = mix(rb.z, rb.w, gable_face);
			range_mask = max(range_mask, inside * (1.0 - step(top + 0.05, v_world_pos.y)));
		}
		range_mask *= (1.0 - slate_roof_mask) * (1.0 - brick_drum_mask);
		if (range_mask > 0.01) {
			// Weathered lime render over the granite: peels in patches so the
			// stone shows through, with faint vertical rain streaking.
			vec2 rq = vec2(dot(v_world_pos.xz, vec2(0.71, 0.71)), v_world_pos.y);
			float peel = vnoise(rq * 0.55 + vec2(3.1, 7.7)) * 0.65 + vnoise(rq * 2.1 + vec2(9.4, 1.3)) * 0.35;
			float cover = range_render_cover * smoothstep(0.22, 0.42, peel);
			float streak = vnoise(vec2(rq.x * 2.6, rq.y * 0.12) + vec2(5.5, 2.2));
			float stone_l = dot(alb, vec3(0.299, 0.587, 0.114));
			vec3 lime = range_render_color.rgb * (0.94 + 0.14 * stone_l) * mix(0.86, 1.0, streak);
			alb = mix(alb, lime, range_mask * cover);
			// Render fills the joints: flatten most of the stone relief.
			ts_nrm = normalize(mix(ts_nrm, vec3(0.0, 0.0, 1.0), range_mask * cover * 0.85));
			tex_ao = mix(tex_ao, mix(0.85, 1.0, tex_ao), range_mask * cover);
			range_mask *= cover;
		}
	}

	// Transform tangent-space normal into world space, then Godot view space.
	// Distance-fade high-frequency masonry normal relief at aerial distance
	// (28..88 m) so bricks stay crisp close-up without aliasing into grainy
	// pixel noise from overhead views.
	float detail_fade = 1.0 - smoothstep(28.0, 88.0, cam_dist);
	float nrm_scale = dual_brick_mode ? mix(0.28, 1.0, detail_fade) : mix(0.45, 1.0, detail_fade);
	ts_nrm.xy *= normal_strength * nrm_scale;
	ts_nrm = normalize(ts_nrm);
	vec3 world_nrm = normalize(t_world * ts_nrm.x + b_world * ts_nrm.y + wn * ts_nrm.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(world_nrm, 0.0)).xyz);

	// Cool weathered Nordic slate grading (skipped in dual_brick_mode and on
	// slate_roof_mask where the roofs carry their own calibrated slate tone).
	if (!dual_brick_mode) {
		float luma = dot(alb, vec3(0.299, 0.587, 0.114));
		vec3 graded_stone = mix(alb, vec3(luma), desaturate) * stone_tint;
		// Lime render keeps its own colour; only bare granite takes the grade.
		alb = mix(graded_stone, alb, max(max(slate_roof_mask, brick_drum_mask), range_mask));
	}

	// Large-scale world-space weathering patches (6..16 m).
	vec2 macro_uv = v_world_pos.xz * 0.09 + vec2(v_world_pos.y * 0.07, -v_world_pos.y * 0.05);
	float m1 = vnoise(macro_uv);
	float m2 = vnoise(macro_uv * 2.3 + vec2(7.1, 3.4));
	float macro = (m1 * 0.65 + m2 * 0.35) * 2.0 - 1.0;
	alb *= 1.0 + macro * (dual_brick_mode ? macro_variation * 0.42 : macro_variation);

	// Subtle damp moss tucked into deep mortar joints and weathered pockets.
	// In dual_brick_mode, confine moss to the damp lower fieldstone base so
	// red Gothic brickwork stays clean and warm.
	float moss_patch = smoothstep(0.42, 0.78, vnoise(v_world_pos.xz * 0.42 + vec2(v_world_pos.y * 0.28, 3.7)));
	float joint_moss = smoothstep(0.32, 0.72, 1.0 - tex_ao) * moss_patch;
	float moss_weight = dual_brick_mode ? (1.0 - dual_brick_mask_out) * 0.28 : 0.55 * (1.0 - brick_drum_mask * 0.7) * (1.0 - range_mask * 0.6);
	alb = mix(alb, vec3(0.055, 0.085, 0.035), joint_moss * moss_weight);

	ALBEDO = alb;
	// Dry mineral micro-sheen on protruding slate faces; dead matte in mortar
	// and calm matte brick at aerial distance so walls never sparkle into grain.
	float base_rgh = clamp(rgh * 0.38 + 0.62 + (1.0 - tex_ao) * 0.16, 0.64, 0.98);
	ROUGHNESS = dual_brick_mode ? clamp(mix(0.88, base_rgh, detail_fade), 0.72, 0.98) : base_rgh;
	float slate_gloss = slate_roof_mask * (1.0 - snow_cover * 0.9);
	// Split slate is dense and smooth: glossier than the rough granite walls.
	// 0.38-0.60 mirrored the bright sky and read as pale concrete on the
	// broad Bohus range roofs; weathered slate is a soft satin.
	ROUGHNESS = mix(ROUGHNESS, clamp(base_rgh * 0.70, 0.56, 0.74), slate_gloss);
	METALLIC = 0.0;
	SPECULAR = mix(dual_brick_mode ? mix(0.18, 0.28, detail_fade) : 0.42, 0.20, slate_gloss);
	AO = mix(1.0, mix(1.0, tex_ao, mix(0.35, 1.0, detail_fade)) * v_ao, ao_strength);
	AO_LIGHT_AFFECT = 0.62;
#ifdef MASONRY_CUTAWAY
	// Sliced blocks and every exposed back face read as a thick rubble-and-
	// mortar core, so the dollhouse looks carved rather than deleted.
	if (cutaway_mode > 0) {
		float cut_distance = cutaway_mode == 1 ? abs(v_world_pos.y - cutaway_pos)
			: (cutaway_mode == 2 ? abs(v_world_pos.x - cutaway_pos) : abs(v_world_pos.z - cutaway_pos));
		float slice = 1.0 - smoothstep(0.0, max(cutaway_band, 1e-3), cut_distance);
		float core = max(slice, FRONT_FACING ? 0.0 : 1.0);
		float core_grain = vnoise(v_world_pos.xz * 7.0 + vec2(v_world_pos.y * 3.1, 1.3));
		vec3 rubble = cutaway_core_color.rgb * (0.78 + 0.44 * core_grain);
		ALBEDO = mix(ALBEDO, rubble, core * 0.88);
		ROUGHNESS = mix(ROUGHNESS, 0.96, core);
		SPECULAR = mix(SPECULAR, 0.10, core);
		AO = mix(AO, 1.0, core);
	}
#endif
}
