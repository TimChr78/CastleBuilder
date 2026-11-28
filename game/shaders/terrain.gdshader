// Keepwright — terrain splat for M0a/M1.
//
// Blends grounded medieval Northern European meadow grass, earthy scree/soil
// and cool Welsh grey-limestone bedrock using keep-core's baked
// height/bedrock/slope vertex fields plus world-space slope, with procedural
// macro variation and a cheap normal perturbation so the heightfield reads as
// ground rather than a low-poly sheet. Per-site uniforms retint grass and rock
// and add a wet shoreline band around each site's water level.
//
// Track 1B upgrades the steep-rock path to triplanar strata/fracture sampling
// (wp.xy / wp.zy / wp.xz blended by |normal|) so vertical Nordic granite
// cliffs show crisp horizontal bedding with no UV stretching, and layers
// heather/moss micro-variation plus damp-rock sheen and crevice occlusion on
// top of the original palette. Every original uniform name is unchanged.

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Meadow green, mossy dry grass, earthy scree and cool grey-slate granite.
// Rich Nordic mossy greens: saturated enough to read vividly against the cool
// weathered granite crag instead of blending into it.
uniform vec4 grass_lush : source_color = vec4(0.21, 0.37, 0.15, 1.0);
uniform vec4 grass_dry : source_color = vec4(0.35, 0.43, 0.19, 1.0);
uniform vec4 scree_color : source_color = vec4(0.31, 0.28, 0.21, 1.0);
uniform vec4 bedrock_color : source_color = vec4(0.44, 0.46, 0.47, 1.0);
uniform vec4 lichen_color : source_color = vec4(0.40, 0.44, 0.32, 1.0);
// Multi-octave mineral mottling for weathered Nordic granite: warm feldspar
// patches and cool damp slate hollows keep the stone alive, never purple.
uniform vec4 granite_warm_color : source_color = vec4(0.51, 0.48, 0.43, 1.0);
uniform vec4 granite_dark_color : source_color = vec4(0.33, 0.36, 0.38, 1.0);

// Per-site tint multipliers keep the same palette while giving each site its
// own character (warm upland, windswept slate coast, lush damp island).
uniform vec4 grass_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 rock_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// World-space Y of the site's water level and the width of the damp band above
// it. A non-positive band disables shoreline wetting entirely.
uniform float shore_height = -1000.0;
uniform float wet_shore_band = 0.0;
uniform vec4 wet_shore_color : source_color = vec4(0.15, 0.14, 0.11, 1.0);
uniform vec4 lakebed_color : source_color = vec4(0.29, 0.30, 0.26, 1.0);

uniform float grass_slope_limit : hint_range(0.0, 1.0) = 0.30;
uniform float scree_slope : hint_range(0.0, 1.0) = 0.45;
uniform float bedrock_slope : hint_range(0.0, 1.0) = 0.68;
uniform float bedrock_elevation_gain : hint_range(0.0, 1.0) = 0.35;
uniform float macro_scale = 0.06;
uniform float detail_scale = 1.0;
uniform float bump_strength : hint_range(0.0, 2.0) = 0.45;

// --- Track 1B: triplanar cliff strata & Nordic biome detail -----------
// Horizontal bedding frequency (radians per metre of world Y) and the
// projection blend sharpness. Higher sharpness keeps the strata locked to one
// face on blocky rock instead of smearing across the normal blend. Low
// frequency (~4.5 m period) makes Bohus granite read as massive stone sheets
// rather than fine sedimentary striping.
uniform float strata_frequency : hint_range(0.2, 12.0) = 1.4;
uniform float strata_strength : hint_range(0.0, 1.0) = 0.38;
uniform float fracture_strength : hint_range(0.0, 1.0) = 0.62;
uniform float triplanar_sharpness : hint_range(1.0, 16.0) = 6.0;

// Heather and moss read as soft painterly patches over the meadow rather than
// a uniform green wash, especially on the damp lake island and riverbank.
uniform vec4 heather_color : source_color = vec4(0.33, 0.23, 0.27, 1.0);
uniform vec4 moss_color : source_color = vec4(0.27, 0.34, 0.16, 1.0);
uniform float heather_strength : hint_range(0.0, 1.0) = 0.55;
uniform float moss_strength : hint_range(0.0, 1.0) = 0.60;

// Damp rock near the waterline gets a crisp dark sheen instead of the dry,
// chalky roughness of the upper cliff.
uniform float wet_rock_sheen : hint_range(0.0, 1.0) = 0.70;
uniform float crevice_ao_strength : hint_range(0.0, 1.0) = 0.55;

// keep-core bakes the authoritative terrain fields into vertex colour:
//   r = normalised height, g = bedrock mask, b = slope.
varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_color;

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

// Three-projection world-space noise. Sampling wp.zy, wp.xz and wp.xy keeps
// detail evenly scaled on vertical cliffs, overhangs and flat ground alike;
// the |normal| weights pick the projection that faces the camera.
float tri_noise(vec3 wp, vec3 n, float scale, float sharp) {
	vec3 w = pow(abs(n), vec3(sharp));
	w /= max(w.x + w.y + w.z, 1e-5);
	float px = fbm2(wp.zy * scale + vec2(17.3, 41.7));
	float py = fbm2(wp.xz * scale + vec2(3.1, 9.4));
	float pz = fbm2(wp.xy * scale + vec2(73.9, 23.6));
	return w.x * px + w.y * py + w.z * pz;
}

// Horizontal sedimentary bedding in world Y, carved by the triplanar noise.
// `side` is how vertical the surface is: strata dominate cliffs, while flat
// rock tops read as fractured flagstone instead of striped pancakes.
float rock_strata(vec3 wp, vec3 n, float tri_low, float tri_high) {
	float side = 1.0 - clamp(abs(n.y), 0.0, 1.0);
	// Verticality mask: flat and gentle slopes must never receive bedding
	// contour seams, otherwise the meadow reads as a contoured map.
	float verticality = smoothstep(0.10, 0.65, side);
	float phase = wp.y * strata_frequency + tri_low * 4.6;
	float band = 0.5 + 0.5 * sin(phase);
	float seam = smoothstep(0.80, 1.0, abs(sin(phase * 0.5 + 1.3))) * verticality;
	// Subtle cool bedding rather than brown contour stripes; the granite's
	// character now comes from mineral mottling in the fragment stage.
	float tone = 0.90 + band * 0.10 - seam * 0.12 * fracture_strength;
	// Fracture planes break the bedding on flat tops and add blocky joints.
	float fracture = smoothstep(0.56, 0.86, tri_high);
	tone = mix(tone, 0.90 + 0.10 * fracture, smoothstep(0.55, 0.92, abs(n.y)));
	return mix(1.0, tone, smoothstep(0.10, 0.65, side));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	v_color = COLOR;
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 n = normalize(v_world_normal);

	// Authoritative fields straight from keep-core's heightfield mesh.
	float baked_height = clamp(v_color.r, 0.0, 1.0);
	float baked_bedrock = clamp(v_color.g, 0.0, 1.0);
	float baked_slope = clamp(v_color.b, 0.0, 1.0);

	float geo_slope = 1.0 - clamp(n.y, 0.0, 1.0);
	float slope = max(geo_slope, baked_slope);
	float elevation = baked_height;

	float macro = fbm2(wp.xz * macro_scale + vec2(13.0, 7.0));
	float detail = fbm2(wp.xz * (0.90 * detail_scale) + wp.y * 0.15);
	float rock_noise = fbm2(wp.xz * 2.30 + vec2(3.1, 9.4));

	// Triplanar rock fields: broad bedding, fracture blocks and fine mineral
	// grain. These replace the old XZ-only sampling on steep faces.
	float tri_low = tri_noise(wp, n, 0.42, triplanar_sharpness);
	float tri_high = tri_noise(wp, n, 1.70, triplanar_sharpness);
	float tri_fine = tri_noise(wp, n, 5.10, triplanar_sharpness);
	// Distance-aware high-frequency fade. `px` is roughly the world-space size
	// of one pixel; once fine grain falls below a few pixels it is averaged to
	// its mean so distant cliffs stop shimmering/moiréing.
	float px = length(fwidth(v_world_pos));
	float hf = 1.0 - smoothstep(0.04, 0.25, px);
	tri_fine = mix(0.5, tri_fine, hf);
	float strata_tone = rock_strata(wp, n, tri_low, tri_high);
	strata_tone = mix(1.0, strata_tone, strata_strength);

	// Slope bands. Grass yields to scree, scree yields to bedrock on the steeps.
	// A little macro/detail noise softens the slope threshold so the plateau
	// grass edge breaks up organically instead of tracing terrain-grid diamonds.
	float grass_edge = clamp(
		grass_slope_limit + (macro - 0.5) * 0.07 + (detail - 0.5) * 0.04, 0.0, 0.95
	);
	float grass_mask = 1.0 - smoothstep(grass_edge, grass_edge + 0.16, slope);
	grass_mask *= 1.0 - smoothstep(0.72, 1.0, elevation) * 0.60;
	grass_mask = clamp(grass_mask + (macro - 0.5) * 0.28, 0.0, 1.0);

	float scree_mask = smoothstep(grass_slope_limit * 0.80, scree_slope, slope);
	scree_mask *= 1.0 - smoothstep(scree_slope + 0.12, 0.95, slope);

	float bedrock_mask = smoothstep(bedrock_slope, min(bedrock_slope + 0.22, 0.98), slope);
	bedrock_mask = max(bedrock_mask, smoothstep(0.55, 1.0, elevation) * bedrock_elevation_gain * smoothstep(0.20, 0.60, slope));
	// keep-core's bedrock mask is authoritative: never let the procedural guess
	// hide rock the heightfield has already exposed.
	bedrock_mask = max(bedrock_mask, baked_bedrock);
	// The forested riverbanks and lower shelves bake almost no bedrock. Hold
	// back the procedural cliff guess there so those banks stay lush green
	// instead of turning into pale white rock.
	bedrock_mask *= mix(0.25, 1.0, smoothstep(0.08, 0.16, baked_bedrock));
	bedrock_mask = clamp(bedrock_mask, 0.0, 1.0);

	// --- Meadow: heather patches and moss micro-variation -----------------
	vec3 grass = mix(grass_lush.rgb, grass_dry.rgb, clamp(macro * 0.80 + elevation * 0.35, 0.0, 1.0));
	grass *= 0.82 + 0.38 * detail;
	grass *= grass_tint.rgb;

	float heather_field = fbm2(wp.xz * 0.34 + vec2(11.7, 5.2));
	float heather = smoothstep(0.50, 0.78, heather_field) * heather_strength;
	float heather_micro = 0.80 + 0.40 * fbm2(wp.xz * 4.1 + wp.y * 0.9);
	grass = mix(grass, heather_color.rgb * grass_tint.rgb * heather_micro, heather * 0.58);

	float moss_field = fbm2(wp.xz * 0.62 + vec2(4.4, 19.2));
	float moss = smoothstep(0.46, 0.82, moss_field) * moss_strength;
	grass = mix(grass, moss_color.rgb * grass_tint.rgb * (0.82 + 0.30 * detail), moss * 0.34);

	// Warm-green to olive-moss meadow variation: broad, painterly drifts of
	// drier olive turf so the meadow never reads as one flat green wash.
	float olive_field = fbm2(wp.xz * 0.19 + vec2(31.0, 12.0));
	float olive = smoothstep(0.48, 0.84, olive_field);
	grass = mix(grass, grass * vec3(1.10, 1.03, 0.74), olive * 0.38);
	grass *= 0.94 + 0.12 * smoothstep(0.0, 0.35, slope);

	// --- Scree and weathered grey-slate / mossy granite bedrock -----------
	vec3 scree = scree_color.rgb * rock_tint.rgb;
	scree *= (0.82 + 0.36 * rock_noise) * (0.88 + 0.22 * detail);
	scree *= mix(1.0, strata_tone, 0.30);
	// Natural earthy soil transition between turf and exposed stone.
	float soil_blend = smoothstep(0.32, 0.64, fbm2(wp.xz * 0.46 + vec2(6.3, 14.1)));
	scree = mix(scree, scree * vec3(1.10, 1.02, 0.86), soil_blend * 0.45);

	vec3 bedrock = bedrock_color.rgb * rock_tint.rgb;
	// Multi-octave mineral mottling: cool slate/granite body with warm
	// weathered feldspar patches and dark damp hollows. No purple-brown bands.
	float mineral_low = fbm2(wp.xz * 0.55 + wp.y * 0.11);
	float mineral_mid = fbm2(wp.xz * 2.10 + vec2(13.7, 4.9));
	bedrock *= 0.84 + 0.26 * mineral_low;
	bedrock *= 0.90 + 0.20 * mineral_mid;
	bedrock *= 0.92 + 0.16 * tri_fine;
	float feldspar = smoothstep(0.55, 0.86, mineral_mid * 0.6 + mineral_low * 0.4);
	bedrock = mix(bedrock, granite_warm_color.rgb * rock_tint.rgb, feldspar * 0.30);
	float slate_seam = smoothstep(0.52, 0.84, 1.0 - mineral_mid);
	bedrock = mix(bedrock, granite_dark_color.rgb * rock_tint.rgb, slate_seam * 0.20);
	bedrock *= mix(1.0, strata_tone, 0.34);
	// Crisp bedding seams still catch shadow on steep faces, but stay subtle
	// so the cliff reads as massive granite, not corrugated stripes.
	float seam_phase = wp.y * strata_frequency + tri_low * 4.6;
	float verticality = smoothstep(0.10, 0.65, 1.0 - abs(n.y));
	float seam = smoothstep(0.82, 1.0, abs(sin(seam_phase * 0.5 + 1.3)));
	seam *= verticality;
	seam *= hf;
	bedrock *= 1.0 - seam * 0.14 * fracture_strength;
	// Damp moss and lichen creep over weathered stone, richer low and on
	// shaded facets.
	float granite_moss_field = fbm2(wp.xz * 0.34 + vec2(9.4, 3.1));
	float granite_moss = smoothstep(0.50, 0.80, granite_moss_field);
	granite_moss *= smoothstep(0.20, 0.62, slope + baked_bedrock * 0.25);
	bedrock = mix(
		bedrock,
		moss_color.rgb * rock_tint.rgb * (0.86 + 0.26 * tri_fine),
		granite_moss * 0.28
	);
	float lichen = smoothstep(0.55, 0.86, macro) * (0.20 + 0.16 * tri_high);
	bedrock = mix(bedrock, lichen_color.rgb * rock_tint.rgb * (0.90 + 0.16 * tri_fine), lichen);

	vec3 albedo = grass;
	albedo = mix(albedo, scree, clamp(scree_mask, 0.0, 1.0));
	albedo = mix(albedo, bedrock, bedrock_mask);

	// Damp shoreline: darken and desaturate ground near the site's water level,
	// and read the submerged lakebed as wet pebbles/sediment.
	float shore_valid = step(0.001, wet_shore_band);
	float above_water = wp.y - shore_height;
	float wet = shore_valid * (1.0 - smoothstep(0.0, wet_shore_band, max(above_water, 0.0)));
	float submerged = shore_valid * (1.0 - smoothstep(-0.05, 0.30, above_water));
	float pebble = fbm2(wp.xz * 5.2 + vec2(7.3, 1.9));
	vec3 wet_ground = wet_shore_color.rgb * (0.84 + 0.32 * rock_noise);
	vec3 lakebed = mix(lakebed_color.rgb, wet_shore_color.rgb, pebble * 0.45);
	lakebed *= 0.80 + 0.34 * pebble;
	albedo = mix(albedo, wet_ground, wet * 0.60);
	albedo = mix(albedo, lakebed, submerged * 0.72);

	// Moss creeps onto the lower rock faces just above the waterline.
	float rock_moss = smoothstep(0.54, 0.86, fbm2(wp.xz * 0.31 + vec2(21.0, 8.0)));
	rock_moss *= shore_valid * smoothstep(0.15, 1.8, above_water) * (1.0 - smoothstep(4.5, 9.0, above_water));
	rock_moss *= smoothstep(0.15, 0.55, bedrock_mask + scree_mask * 0.5);
	albedo = mix(albedo, moss_color.rgb * 1.02, rock_moss * 0.34);

	// --- Crevice / slope-transition ambient occlusion ---------------------
	// Dark seams where grass gives way to scree and where fracture noise
	// pinches the cliff, faking contact shadow without baked occlusion.
	float crevice_field = fbm2(wp.xz * 1.15 + vec2(23.0, 5.0));
	crevice_field = mix(crevice_field, tri_high, 0.45);
	float slope_occl = smoothstep(grass_slope_limit, grass_slope_limit + 0.24, slope);
	slope_occl *= 1.0 - smoothstep(0.80, 0.98, slope);
	float crevice = smoothstep(0.44, 0.74, crevice_field) * slope_occl * crevice_ao_strength;
	albedo *= 1.0 - crevice * 0.24;

	ALBEDO = albedo;

	float base_roughness = mix(mix(0.95, 0.82, scree_mask), 0.72, bedrock_mask);
	float wet_rock = wet * smoothstep(0.35, 0.80, max(bedrock_mask, scree_mask * 0.65));
	float sheen = wet_rock * wet_rock_sheen;
	ROUGHNESS = mix(mix(base_roughness, 0.40, wet * 0.75), 0.14, sheen);
	ROUGHNESS = mix(ROUGHNESS, 0.55, submerged);
	SPECULAR = mix(mix(0.25, 0.48, wet), 0.66, sheen);
	METALLIC = 0.0;

	// Darken crevices through Godot's AO channel as well, so the occlusion
	// survives the direct-light pass and keeps cliffs readable in shadow.
	AO = clamp(1.0 - crevice * 0.45 - submerged * 0.10, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.35;

	// Subtle procedural bump from the same triplanar field, so cliffs and turf
	// both get relief without any projection stretching. A world-space
	// gradient projected onto the surface tangent plane is used instead of
	// XZ-only derivatives.
	float h0 = tri_noise(wp, n, 2.40, triplanar_sharpness);
	float hx = tri_noise(wp + vec3(0.15, 0.0, 0.0), n, 2.40, triplanar_sharpness);
	float hy = tri_noise(wp + vec3(0.0, 0.15, 0.0), n, 2.40, triplanar_sharpness);
	float hz = tri_noise(wp + vec3(0.0, 0.0, 0.15), n, 2.40, triplanar_sharpness);
	vec3 grad = vec3(h0 - hx, h0 - hy, h0 - hz);
	grad -= n * dot(grad, n);
	float rock_weight = max(scree_mask, bedrock_mask);
	float bump = bump_strength * (0.25 + 0.75 * rock_weight) * (1.0 - grass_mask * 0.65);
	// Flat and gentle meadow grass: the 1 m heightfield plus the shadow map turn
	// any fine bump into diagonal stripe moiré across the meadows. Smoothly
	// collapse the procedural bump to 15% once grass_mask passes ~0.5 while
	// leaving cliffs and scree fully bumped.
	bump *= mix(1.0, 0.15, smoothstep(0.35, 0.75, grass_mask));
	bump *= hf;
	vec3 bumped = normalize(n + grad * bump * 2.5);

	NORMAL = normalize((VIEW_MATRIX * vec4(bumped, 0.0)).xyz);
}
