shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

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

uniform vec3 stone_tint : source_color = vec3(0.72, 0.76, 0.82);
uniform float desaturate : hint_range(0.0, 1.0) = 0.38;
uniform float tile_scale : hint_range(0.05, 1.0) = 0.24;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.95;
uniform float parallax_depth : hint_range(0.0, 0.08) = 0.036;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.78;
uniform float macro_variation : hint_range(0.0, 0.4) = 0.24;
uniform float build_front : hint_range(0.0, 1.0) = 1.0;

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

	// Transform tangent-space normal into world space, then Godot view space.
	ts_nrm.xy *= normal_strength;
	ts_nrm = normalize(ts_nrm);
	vec3 world_nrm = normalize(t_world * ts_nrm.x + b_world * ts_nrm.y + wn * ts_nrm.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(world_nrm, 0.0)).xyz);

	// Cool weathered Nordic slate grading.
	float luma = dot(alb, vec3(0.299, 0.587, 0.114));
	alb = mix(alb, vec3(luma), desaturate) * stone_tint;

	// Large-scale world-space weathering patches (6..16 m).
	vec2 macro_uv = v_world_pos.xz * 0.09 + vec2(v_world_pos.y * 0.07, -v_world_pos.y * 0.05);
	float m1 = vnoise(macro_uv);
	float m2 = vnoise(macro_uv * 2.3 + vec2(7.1, 3.4));
	float macro = (m1 * 0.65 + m2 * 0.35) * 2.0 - 1.0;
	alb *= 1.0 + macro * macro_variation;

	// Subtle damp moss tucked into deep mortar joints and weathered pockets.
	float moss_patch = smoothstep(0.42, 0.78, vnoise(v_world_pos.xz * 0.42 + vec2(v_world_pos.y * 0.28, 3.7)));
	float joint_moss = smoothstep(0.32, 0.72, 1.0 - tex_ao) * moss_patch;
	alb = mix(alb, vec3(0.055, 0.085, 0.035), joint_moss * 0.55);

	ALBEDO = alb;
	// Dry mineral micro-sheen on protruding slate faces; dead matte in mortar.
	ROUGHNESS = clamp(rgh * 0.38 + 0.62 + (1.0 - tex_ao) * 0.16, 0.64, 0.98);
	METALLIC = 0.0;
	SPECULAR = 0.42;
	AO = mix(1.0, tex_ao * v_ao, ao_strength);
	AO_LIGHT_AFFECT = 0.62;
}
