// Keepwright — true 3D sculpted fractured granite cliff slabs.
//
// The terrain heightfield can only ever approximate Bohus's crag with 1 m
// stair-steps. These chunky MultiMesh outcrops are real 3D slabs sunk into the
// slope, shaded here with the same procedural cliff normal/detail maps the
// terrain uses so the island rim reads as massive interlocking Nordic granite.
//
// World-space triplanar sampling keeps vertical fractured faces, overhangs and
// flat shelves equally detailed with no UV stretching. The bare rock matches
// the terrain's weathered grey granite and upward slab tops carry only broken,
// crevice-hugging dark moss, so the outcrops merge into the crag instead of
// reading as bright mushroom-cap discs. The lowest band above the waterline
// darkens and glosses over as wet, water-lapped coastal granite.
//
// UV contract: this shader reads world position only; mesh vertex COLOR and the
// MultiMesh instance COLOR combine into a granite tint with baked crevice
// shade, decoded per renderer so the tint works on Forward+.

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool use_cliff_textures = false;
uniform sampler2D cliff_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff_detail_tex : repeat_enable, filter_linear_mipmap_anisotropic;

// Phase 21B: optional 2K PBR cliff set. Disabled by default so unbound
// materials render exactly as before; when enabled the crisp 2K albedo, normal
// and roughness maps turn the outcrops into real fractured Nordic granite while
// the procedural moss, wet shoreline and winter snow keep running on top.
uniform bool use_pbr_cliff = false;
uniform sampler2D pbr_cliff_albedo_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pbr_cliff_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pbr_cliff_roughness_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform float water_level = 0.0;
uniform vec4 rock_base : source_color = vec4(0.36, 0.37, 0.38, 1.0);
uniform vec4 rock_warm : source_color = vec4(0.45, 0.43, 0.39, 1.0);
uniform vec4 moss_cap : source_color = vec4(0.24, 0.34, 0.16, 1.0);
uniform vec4 lichen_color : source_color = vec4(0.44, 0.47, 0.36, 1.0);

// Full visual seasons. Defaults keep Summer visuals unchanged.
uniform vec3 season_grass_tint = vec3(1.0, 1.0, 1.0);
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Whole-frame Autumn warmth (Phase 8A). Summer-neutral default 0.0.
uniform float autumn_warmth : hint_range(0.0, 1.0) = 0.0;

// One world-space projection scale for every slab: 0.18 keeps the fracture
// texture reading at metre scale across a 5 m outcrop.
const float TRI_SCALE = 0.18;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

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

vec3 triplanar_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(6.0));
	return w / max(w.x + w.y + w.z, 1e-5);
}

vec3 triplanar_cliff_normal(vec3 wp, vec3 n) {
	vec3 w = triplanar_weights(n);
	vec3 nx = texture(cliff_normal_tex, wp.zy * TRI_SCALE).xyz * 2.0 - 1.0;
	vec3 ny = texture(cliff_normal_tex, wp.xz * TRI_SCALE).xyz * 2.0 - 1.0;
	vec3 nz = texture(cliff_normal_tex, wp.xy * TRI_SCALE).xyz * 2.0 - 1.0;
	nx = vec3(nx.xy + n.zy, abs(nx.z) * n.x);
	ny = vec3(ny.xy + n.xz, abs(ny.z) * n.y);
	nz = vec3(nz.xy + n.xy, abs(nz.z) * n.z);
	return normalize(nx * w.x + ny * w.y + nz * w.z);
}

vec4 triplanar_cliff_detail(vec3 wp, vec3 n) {
	vec3 w = triplanar_weights(n);
	vec4 dx = texture(cliff_detail_tex, wp.zy * TRI_SCALE);
	vec4 dy = texture(cliff_detail_tex, wp.xz * TRI_SCALE);
	vec4 dz = texture(cliff_detail_tex, wp.xy * TRI_SCALE);
	return dx * w.x + dy * w.y + dz * w.z;
}

// --- Phase 21B: 2K PBR cliff sampling -----------------------------------
// Same world-space triplanar projection (TRI_SCALE = 0.18) as the procedural
// fracture maps, so vertical faces, overhangs and flat shelves stay equally
// detailed with zero UV stretching.
vec3 pbr_cliff_albedo_tri(vec3 wp, vec3 n) {
	vec3 w = triplanar_weights(n);
	vec3 cx = texture(pbr_cliff_albedo_tex, wp.zy * TRI_SCALE).rgb;
	vec3 cy = texture(pbr_cliff_albedo_tex, wp.xz * TRI_SCALE).rgb;
	vec3 cz = texture(pbr_cliff_albedo_tex, wp.xy * TRI_SCALE).rgb;
	return cx * w.x + cy * w.y + cz * w.z;
}

vec3 pbr_cliff_normal_tri(vec3 wp, vec3 n) {
	vec3 w = triplanar_weights(n);
	vec3 nx = texture(pbr_cliff_normal_tex, wp.zy * TRI_SCALE).xyz * 2.0 - 1.0;
	vec3 ny = texture(pbr_cliff_normal_tex, wp.xz * TRI_SCALE).xyz * 2.0 - 1.0;
	vec3 nz = texture(pbr_cliff_normal_tex, wp.xy * TRI_SCALE).xyz * 2.0 - 1.0;
	nx = vec3(nx.xy + n.zy, abs(nx.z) * n.x);
	ny = vec3(ny.xy + n.xz, abs(ny.z) * n.y);
	nz = vec3(nz.xy + n.xy, abs(nz.z) * n.z);
	return normalize(nx * w.x + ny * w.y + nz * w.z);
}

float pbr_cliff_rough_tri(vec3 wp, vec3 n) {
	vec3 w = triplanar_weights(n);
	float rx = texture(pbr_cliff_roughness_tex, wp.zy * TRI_SCALE).r;
	float ry = texture(pbr_cliff_roughness_tex, wp.xz * TRI_SCALE).r;
	float rz = texture(pbr_cliff_roughness_tex, wp.xy * TRI_SCALE).r;
	return rx * w.x + ry * w.y + rz * w.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 n = normalize(v_world_normal);

	// Triplanar fracture detail. G = crevice AO, B = warm feldspar vs cool
	// slate, A = lichen flecks. Without the maps, fall back to a procedural
	// fracture field so a fresh checkout still reads as layered granite.
	float crevice = 0.62;
	float warm = 0.5;
	float lichen = 0.0;
	vec3 cn = n;
	if (use_cliff_textures) {
		vec4 cd = triplanar_cliff_detail(wp, n);
		crevice = cd.g;
		warm = cd.b;
		lichen = cd.a;
		cn = triplanar_cliff_normal(wp, n);
	} else {
		float broad = fbm2(wp.xz * 0.55 + wp.y * 0.31);
		float fracture = 1.0 - smoothstep(0.0, 0.06, abs(fbm2(wp.xz * 0.9 + wp.y * 0.5) - 0.5));
		crevice = clamp(0.58 + broad * 0.18 - fracture * 0.32, 0.0, 1.0);
		warm = smoothstep(0.36, 0.78, broad);
	}
	// Phase 21B: inject the 2K fracture normal at 0.85 so the outcrops read as
	// real split granite without overpowering the slab's stepped ledge shapes.
	if (use_pbr_cliff) {
		vec3 pn = pbr_cliff_normal_tri(wp, n);
		cn = normalize(mix(cn, pn, 0.85));
	}

	// Bare rock base matched in linear space to terrain.gdshader's source_color
	// Bohus granite. Phase 14B darkens it to the weathered dark-grey crag the
	// island is cut from, so 3D outcrops sink into the bedrock instead of
	// popping as pale grey discs.
	vec3 bare_rock = vec3(0.088, 0.098, 0.106);
	float mineral_low = fbm2(wp.xz * 0.55 + wp.y * 0.11);
	float mineral_mid = fbm2(wp.xz * 2.10 + vec2(13.7, 4.9));
	bare_rock *= 0.84 + 0.26 * mineral_low;
	bare_rock *= 0.90 + 0.20 * mineral_mid;
	// Phase 14B: multi-scale dark crevice mottling. Fine mineral grain plus a
	// mid-scale hollow field pinches the weathered Bohus crag into organic dark
	// pockets instead of one flat grey slab.
	float mineral_fine = fbm2(wp.xz * 5.60 + wp.y * 0.73);
	float crevice_mottle = smoothstep(
		0.46, 0.82, (1.0 - mineral_mid) * 0.55 + (1.0 - mineral_fine) * 0.45
	);
	bare_rock *= mix(0.70, 1.0, crevice_mottle);
	bare_rock *= 0.88 + 0.24 * mineral_fine * crevice_mottle;
	float feldspar = smoothstep(0.55, 0.86, mineral_mid * 0.6 + mineral_low * 0.4);
	bare_rock = mix(bare_rock, vec3(0.215, 0.190, 0.155), feldspar * 0.30);
	float slate_seam = smoothstep(0.52, 0.84, 1.0 - mineral_mid);
	bare_rock = mix(bare_rock, vec3(0.090, 0.105, 0.120), slate_seam * 0.24);
	// Crisp dark joints between stratified blocks (cliff detail G crevices).
	bare_rock *= mix(0.58, 1.0, crevice);
	bare_rock = mix(
		bare_rock,
		bare_rock * vec3(1.10, 1.04, 0.94),
		smoothstep(0.30, 0.78, warm) * 0.24
	);
	// Phase 21B: crisp 2K fractured granite into bare_rock before the moss,
	// wet shoreline and winter snow passes. The 0.45 value scale keeps the
	// outcrops rooted in the dark weathered Bohus crag instead of brightening
	// into pale boulders; 0.80 of the albedo then comes from the texture.
	vec3 pbr_cliff_albedo = bare_rock;
	if (use_pbr_cliff) {
		vec3 raw_cliff = pbr_cliff_albedo_tri(wp, n);
		float cluma = dot(raw_cliff, vec3(0.299, 0.587, 0.114));
		vec3 nordic_cliff = mix(raw_cliff, vec3(cluma), 0.78) * vec3(0.32, 0.35, 0.39);
		pbr_cliff_albedo = mix(bare_rock, nordic_cliff, 0.85);
	}
	vec3 albedo = pbr_cliff_albedo;
	albedo = mix(albedo, lichen_color.rgb * 0.86, lichen * 0.18);

	// Broken, crevice-hugging dark Nordic moss on upwards-facing slab tops.
	// Phase 14B: richer organic mossy/grassy tops that blend the outcrops into
	// the island's moss and turf instead of reading as pale pebbles on dirt.
	float top_moss = smoothstep(0.48, 0.80, n.y)
		* smoothstep(0.25, 0.68, fbm2(wp.xz * 0.52 + vec2(5.0, 11.0))) * 0.68;
	vec3 dark_moss = vec3(0.080, 0.135, 0.052);
	albedo = mix(albedo, dark_moss, top_moss * mix(0.55, 1.0, crevice));

	// Autumn: keep the bare granite cool grey; only the mossy tops shift toward
	// a muted olive-umber so the crag still reads as autumn Nordic rock.
	if (autumn_warmth > 0.001) {
		vec3 autumn_crack_moss = vec3(0.16, 0.13, 0.06);
		albedo = mix(albedo, autumn_crack_moss, top_moss * autumn_warmth * 0.65);
	}

	// Underside overhang shadow: every jutting stepped granite ledge casts a
	// crisp dark line underneath, which is what makes the slabs read as stacked
	// overhangs rather than a smooth painted cone.
	albedo *= mix(0.62, 1.0, smoothstep(-0.35, 0.20, n.y));
	// Phase 19B: blend the lower, outward-facing edges of each slab subtly
	// darker so the outcrops visually root into the granite hillside instead
	// of floating as separate pale blocks.
	albedo *= mix(0.84, 1.0, smoothstep(-0.10, 0.45, n.y));

	float above_water = wp.y - water_level;
	// A wave-washed core gives way to dry granite over the top of the band.
	float wet = 1.0 - smoothstep(0.35, 1.10, above_water);
	albedo *= mix(1.0, 0.55, wet);

	// Pale coastal lichen clusters on exposed upper faces above the splash zone.
	float fleck = fbm2(wp.xz * 3.4 + wp.y * vec2(2.7, -1.8));
	float lichen_speckle = smoothstep(0.59, 0.77, fleck)
		* smoothstep(0.15, 0.65, n.y) * smoothstep(1.10, 3.0, above_water)
		* (1.0 - smoothstep(0.08, 0.40, length(fwidth(wp))));
	albedo = mix(albedo, vec3(0.40, 0.45, 0.36), lichen_speckle * 0.36);

	// Keep the baked shade legible where wet rock and texture crevices already
	// lower the albedo. Forward+ shades in linear space.
	vec3 vertex_tint = mix(vec3(1.0), COLOR.rgb, 0.58);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 tint = vertex_tint;
#else
	vec3 tint = pow(max(vertex_tint, vec3(0.0)), vec3(2.2));
#endif
	albedo *= tint;

	// Winter snow on flat cliff ledges and slab tops: thick crisp white snow
	// shelves catch on every upward-facing ledge of the outcrop.
	float snow_mask = 0.0;
	if (snow_cover > 0.001) {
		// Phase 19B: a flat slab top has n.y == 1.0, so the old slope test
		// snowed 100% of every top into stark white "marshmallow" discs. A
		// multiplicative windswept patch mask now holds snow on ~55-70% of
		// upward-facing tops while weathered granite pokes through around the
		// edges and in hollows.
		float snow_patch = smoothstep(0.24, 0.66, fbm2(wp.xz * 0.34 + vec2(3.7, 9.1)));
		float snow_edge = fbm2(wp.xz * 1.15 + vec2(11.3, 4.2));
		float snow_up = smoothstep(0.46, 0.82, n.y + (snow_edge - 0.5) * 0.20);
		snow_mask = clamp(snow_up * mix(0.18, 1.0, snow_patch) * snow_cover * (1.0 - wet), 0.0, 1.0);
		albedo = mix(albedo, vec3(0.93, 0.95, 0.98), snow_mask);
	}

	ALBEDO = albedo;

	float roughness = mix(0.86, 0.92, top_moss);
	// Phase 21B: real 2K roughness so fractured granite crowns catch sharp
	// golden-hour glints; the wet shoreline and snow overrides still win below.
	if (use_pbr_cliff) {
		roughness = mix(roughness, pbr_cliff_rough_tri(wp, n), 0.85);
	}
	roughness = mix(roughness, 0.24, wet);
	roughness = mix(roughness, 0.62, snow_mask);
	ROUGHNESS = roughness;
	SPECULAR = mix(0.28, 0.62, wet);
	SPECULAR = mix(SPECULAR, 0.38, snow_mask);
	METALLIC = 0.0;

	// Crevice occlusion survives the direct-light pass so joints stay shadowed.
	AO = clamp(0.62 + 0.38 * crevice, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.4;

	// Relief: perturb the geometric normal with the triplanar fracture map.
	vec3 pert = cn - n * dot(cn, n);
	vec3 bumped = normalize(n + pert * 0.80);
	NORMAL = normalize((VIEW_MATRIX * vec4(bumped, 0.0)).xyz);

	// Cool sky fill so shaded north faces never crush to black.
	vec3 sky_fill = vec3(0.32, 0.36, 0.42) * mix(0.30, 0.80, clamp(n.y * 0.5 + 0.5, 0.0, 1.0));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	EMISSION = albedo * sky_fill * 0.55 * AO;
#else
	EMISSION = albedo * sky_fill * 0.12 * AO;
#endif
}
