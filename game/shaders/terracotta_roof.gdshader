shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Trakai Island Castle CC0 PBR terracotta clay-tile roof shader.
// Samples Poly Haven's photogrammetry-scanned `clay_roof_tiles_02` (albedo,
// normal, roughness, AO) with distortion-free object-space UVs (clean radial
// wrap on conical towers, straight eaves-aligned projection on hipped/gabled
// roofs) and an orthonormal world-space tangent basis.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec3 tile_tint : source_color = vec3(1.04, 0.84, 0.70);
uniform float tile_scale : hint_range(0.1, 2.0) = 0.44;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.35;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.70;
uniform bool radial_cone = false;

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
	vec3 t_world = normalize(vec3(-wn.z, 0.0, wn.x) + vec3(1e-5, 0.0, 0.0));
	vec3 b_world = normalize(cross(wn, t_world));

	vec2 uv;
	if (radial_cone) {
		// Use the lathed cone mesh's native polar UV — crisp horizontal clay
		// tile courses wrapping cleanly around the cone with zero branch seam.
		uv = vec2(UV.x * 7.5, UV.y * 4.5);
	} else {
		float sin_slope = max(sqrt(max(1.0 - wn.y * wn.y, 0.0)), 0.35);
		float v_coord = (-v_local_pos.y / sin_slope) * tile_scale;
		float u_coord = (abs(wn.x) > abs(wn.z) ? v_world_pos.z : v_world_pos.x) * tile_scale;
		uv = vec2(u_coord, v_coord);
	}

	vec3 alb = texture(albedo_tex, uv).rgb;
	vec3 ts_nrm = texture(normal_tex, uv).rgb * 2.0 - 1.0;
	float rgh = texture(roughness_tex, uv).r;
	float tex_ao = texture(ao_tex, uv).r;

	ts_nrm.xy *= normal_strength;
	ts_nrm = normalize(ts_nrm);
	vec3 world_nrm = normalize(t_world * ts_nrm.x + b_world * ts_nrm.y + wn * ts_nrm.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(world_nrm, 0.0)).xyz);

	// Warm weathered Lithuanian terracotta grading + subtle macro weathering.
	alb *= tile_tint;
	float macro = vnoise(v_world_pos.xz * 0.16 + vec2(v_world_pos.y * 0.14, 3.1));
	alb *= mix(0.88, 1.10, macro);
	float soot = smoothstep(0.62, 0.90, vnoise(v_world_pos.xz * 0.36 + vec2(8.4, v_world_pos.y * 0.24)));
	alb = mix(alb, alb * vec3(0.58, 0.54, 0.50), soot * 0.28);

	ALBEDO = alb;
	ROUGHNESS = clamp(rgh * 0.55 + 0.38, 0.54, 0.94);
	METALLIC = 0.0;
	SPECULAR = 0.34;
	AO = mix(1.0, tex_ao, ao_strength);
	AO_LIGHT_AFFECT = 0.62;
}
