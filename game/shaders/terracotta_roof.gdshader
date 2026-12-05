shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Trakai Island Castle weathered Lithuanian terracotta clay-tile roof shader.
// Renders horizontal overlapping clay-tile courses, vertical pantile ribs,
// kiln-fired hue variation, subtle soot/lichen weathering, and crisp normal
// step relief without UV seam artifacts on conical/hipped/gabled roofs.

varying vec3 v_world_pos;
varying vec3 v_world_normal;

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
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	// Slope-aligned coordinates: course rows run along world Y, columns wrap
	// horizontally around cones and gables alike.
	float row_coord = v_world_pos.y * 3.85;
	float row_idx = floor(row_coord);
	float row_f = fract(row_coord);

	// Horizontal wrap coordinate along the roof eaves tangent.
	vec3 horiz = normalize(vec3(-wn.z, 0.0, wn.x) + vec3(1e-5, 0.0, 0.0));
	float col_coord = dot(v_world_pos.xz, horiz.xz) * 4.4 + mod(row_idx, 2.0) * 0.5;
	float col_idx = floor(col_coord);
	float col_f = fract(col_coord);

	// Per-tile kiln-fired terracotta variation (warm orange-red to burnt sienna).
	float tile_rand = hash21(vec2(col_idx, row_idx));
	float macro_var = vnoise(v_world_pos.xz * 0.22 + vec2(v_world_pos.y * 0.18, 2.7));
	vec3 tile_light = vec3(0.68, 0.25, 0.10);
	vec3 tile_mid = vec3(0.54, 0.18, 0.075);
	vec3 tile_dark = vec3(0.38, 0.125, 0.055);
	vec3 alb = mix(tile_dark, tile_light, clamp(tile_rand * 0.55 + macro_var * 0.45, 0.0, 1.0));
	alb = mix(alb, tile_mid, 0.22);

	// Horizontal tile-lip overlap shadow + subtle vertical pantile rib shading.
	float lip_shadow = smoothstep(0.0, 0.16, row_f);
	float rib = sin(col_f * 6.2831853);
	float rib_ao = 0.88 + 0.12 * (0.5 + 0.5 * rib);
	alb *= mix(0.62, 1.04, lip_shadow) * rib_ao;

	// Gentle dark roof-soot & weathered moss patina in sheltered macro patches.
	float weather = smoothstep(0.58, 0.88, vnoise(v_world_pos.xz * 0.42 + vec2(9.3, v_world_pos.y * 0.3)));
	alb = mix(alb, vec3(0.18, 0.11, 0.07), weather * 0.28);

	// Perturb normal across tile lips and pantile flutes for crisp sun catch.
	vec3 up_t = normalize(cross(horiz, wn));
	float d_lip = (1.0 - smoothstep(0.0, 0.14, row_f)) * 0.34;
	float d_rib = cos(col_f * 6.2831853) * 0.16;
	vec3 world_nrm = normalize(wn + up_t * d_lip + horiz * d_rib);
	NORMAL = normalize((VIEW_MATRIX * vec4(world_nrm, 0.0)).xyz);

	ALBEDO = alb;
	ROUGHNESS = clamp(0.62 + (1.0 - lip_shadow) * 0.22 + weather * 0.16, 0.54, 0.94);
	METALLIC = 0.0;
	SPECULAR = 0.36;
}
