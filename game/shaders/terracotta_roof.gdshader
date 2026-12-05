shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Trakai Island Castle CC0 PBR terracotta clay-tile roof shader.
// Samples Poly Haven's photogrammetry-scanned `clay_roof_tiles_02` (albedo,
// normal, roughness, AO, height) with seamless UVs, screen-space cotangent
// normal basis, and close-range parallax height relief for crisp 3D tile steps.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D height_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec3 tile_tint : source_color = vec3(0.92, 0.64, 0.46);
uniform float tile_scale : hint_range(0.1, 2.0) = 0.52;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.45;
uniform float parallax_depth : hint_range(0.0, 0.08) = 0.022;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.72;
uniform bool radial_cone = false;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_local_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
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

void vertex() {
	v_local_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 wn = normalize(v_world_normal);

	vec2 uv;
	if (radial_cone) {
		// Continuous single-ring cone UV at fine medieval pantile density.
		uv = vec2(UV.x * 8.2, UV.y * 5.2);
	} else {
		float sin_slope = max(sqrt(max(1.0 - wn.y * wn.y, 0.0)), 0.35);
		float v_coord = (-v_local_pos.y / sin_slope) * tile_scale;
		float u_coord = (abs(wn.x) > abs(wn.z) ? v_world_pos.z : v_world_pos.x) * tile_scale;
		uv = vec2(u_coord, v_coord);
	}

	// Screen-space cotangent frame aligned strictly to UV derivatives.
	vec3 dp1 = dFdx(v_world_pos);
	vec3 dp2 = dFdy(v_world_pos);
	vec2 duv1 = dFdx(uv);
	vec2 duv2 = dFdy(uv);
	vec3 dp2perp = cross(dp2, wn);
	vec3 dp1perp = cross(wn, dp1);
	vec3 t_raw = dp2perp * duv1.x + dp1perp * duv2.x;
	vec3 b_raw = dp2perp * duv1.y + dp1perp * duv2.y;
	float invmax = inversesqrt(max(dot(t_raw, t_raw), dot(b_raw, b_raw)) + 1e-8);
	vec3 t_world = normalize(t_raw * invmax);
	vec3 b_world = normalize(b_raw * invmax);

	vec3 view_world = CAMERA_POSITION_WORLD - v_world_pos;
	float cam_dist = length(view_world);
	// Distance-fade normal/parallax relief so mid & far cones stay silky smooth
	// with ZERO high-frequency pantile moire while close-ups stay crisp 3D.
	float detail_fade = 1.0 - smoothstep(16.0, 52.0, cam_dist);
	if (cam_dist < 24.0 && parallax_depth > 0.0001) {
		vec3 vd = view_world / max(cam_dist, 0.001);
		float ndotv = max(dot(vd, wn), 0.25);
		vec2 p_dir = vec2(dot(vd, t_world), dot(vd, b_world)) / ndotv;
		float fade = 1.0 - smoothstep(10.0, 24.0, cam_dist);
		float h = texture(height_tex, uv).r;
		uv -= p_dir * ((1.0 - h) * parallax_depth * fade);
	}

	// Smooth dual-tap breakup on non-cone roofs to eliminate repeating tile patches.
	vec3 alb;
	vec3 ts_nrm;
	float rgh;
	float tex_ao;
	if (!radial_cone) {
		float tile_mix = smoothstep(0.25, 0.75, vnoise(v_world_pos.xz * 0.16 + vec2(3.7, 7.1)));
		vec2 uv2 = uv + vec2(0.47, 0.31);
		alb = mix(texture(albedo_tex, uv).rgb, texture(albedo_tex, uv2).rgb, tile_mix);
		ts_nrm = normalize(mix(
			texture(normal_tex, uv).rgb * 2.0 - 1.0,
			texture(normal_tex, uv2).rgb * 2.0 - 1.0,
			tile_mix
		));
		rgh = mix(texture(roughness_tex, uv).r, texture(roughness_tex, uv2).r, tile_mix);
		tex_ao = mix(texture(ao_tex, uv).r, texture(ao_tex, uv2).r, tile_mix);
	} else {
		alb = texture(albedo_tex, uv).rgb;
		ts_nrm = texture(normal_tex, uv).rgb * 2.0 - 1.0;
		rgh = texture(roughness_tex, uv).r;
		tex_ao = texture(ao_tex, uv).r;
	}

	ts_nrm.xy *= mix(0.28, normal_strength, detail_fade);
	ts_nrm = normalize(ts_nrm);
	vec3 world_nrm = normalize(t_world * ts_nrm.x + b_world * ts_nrm.y + wn * ts_nrm.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(world_nrm, 0.0)).xyz);

	// Rich weathered Lithuanian burnt-sienna terracotta + eave darkening + subtle moss patina.
	alb *= tile_tint;
	float macro = vnoise(v_world_pos.xz * 0.14 + vec2(v_world_pos.y * 0.12, 3.1));
	alb *= mix(0.88, 1.08, macro);
	if (radial_cone) {
		// Subtle darker weathering right along the lower cone eave rim.
		float eave_shade = smoothstep(0.0, 0.24, UV.y);
		alb *= mix(0.76, 1.0, eave_shade);
	}
	float soot = smoothstep(0.58, 0.88, vnoise(v_world_pos.xz * 0.30 + vec2(8.4, v_world_pos.y * 0.22)));
	alb = mix(alb, alb * vec3(0.58, 0.54, 0.50), soot * 0.28);
	float moss_n = vnoise(v_world_pos.xz * 0.22 + vec2(4.1, 9.7)) * 0.65
		+ vnoise(v_world_pos.xz * 0.68 + vec2(11.3, 2.5)) * 0.35;
	float moss_mask = smoothstep(0.60, 0.84, moss_n) * (radial_cone ? 0.22 : 0.42);
	alb = mix(alb, vec3(0.18, 0.22, 0.08), moss_mask * (1.0 - snow_cover * 0.85));

	// Winter snowdrifts dusting terracotta clay-tile roofs (thicker on eaves
	// and gentler slopes, letting warm red tiles peek through steep faces).
	float roof_snow = 0.0;
	if (snow_cover > 0.01) {
		float sn_n = vnoise(v_world_pos.xz * 0.35 + vec2(3.7, 8.1)) * 0.65
			+ vnoise(v_world_pos.xz * 1.15 + vec2(11.2, 4.4)) * 0.35;
		float slope_hold = smoothstep(0.24, 0.68, wn.y);
		float cone_bias = radial_cone ? mix(0.88, 0.48, smoothstep(0.0, 0.85, UV.y)) : 0.78;
		roof_snow = smoothstep(0.28, 0.68, sn_n * 0.65 + slope_hold * 0.45 + cone_bias * 0.30) * snow_cover;
		vec3 snow_col = mix(vec3(0.86, 0.91, 0.97), vec3(0.95, 0.97, 1.00), sn_n);
		alb = mix(alb, snow_col, roof_snow * 0.88);
	}

	ALBEDO = alb;
	ROUGHNESS = mix(
		clamp(rgh * 0.45 + 0.48 + (1.0 - detail_fade) * 0.12, 0.58, 0.95),
		0.56,
		roof_snow
	);
	METALLIC = 0.0;
	SPECULAR = mix(0.22, 0.38, roof_snow);
	AO = mix(1.0, tex_ao, ao_strength * mix(0.35, 1.0, detail_fade));
	AO_LIGHT_AFFECT = 0.55;
}
