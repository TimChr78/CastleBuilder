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
//
// Loop 10A cools the intermediate scree path toward weathered Nordic granite
// scree and lets authored bedrock engage on steeper crags (bedrock_slope
// 0.56), so Bohus's fortress reads as grey-slate granite with mossy crevices,
// dark wet shoreline rock and intact rich turf in the excavated ditches.

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D grounding_mask : filter_linear, repeat_disable;
uniform vec4 grounding_bounds = vec4(-128.0, -128.0, 256.0, 0.0);

// Meadow green, mossy dry grass, earthy scree and cool grey-slate granite.
// Rich Nordic mossy greens: saturated enough to read vividly against the cool
// weathered granite crag instead of blending into it.
uniform vec4 grass_lush : source_color = vec4(0.21, 0.37, 0.15, 1.0);
uniform vec4 grass_dry : source_color = vec4(0.35, 0.43, 0.19, 1.0);
uniform vec4 scree_color : source_color = vec4(0.30, 0.31, 0.28, 1.0);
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

// --- Full visual seasons -----------------------------------------------
// Default white tint + zero snow keeps the Summer startup visuals unchanged.
// Autumn warms the turf to golden ochre, Spring to a fresh mint; winter drives
// snow_cover to lay crisp sunlit snow on upward-facing ground.
uniform vec3 season_grass_tint = vec3(1.0, 1.0, 1.0);
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Whole-frame Autumn warmth (Phase 8A). Summer-neutral default 0.0; drives the
// island plateau from green summer turf into golden-straw Tiny Glade autumn.
uniform float autumn_warmth : hint_range(0.0, 1.0) = 0.0;

// World-space Y of the site's water level and the width of the damp band above
// it. A non-positive band disables shoreline wetting entirely.
uniform float shore_height = -1000.0;
uniform float wet_shore_band = 0.0;
uniform vec4 wet_shore_color : source_color = vec4(0.15, 0.14, 0.11, 1.0);
uniform bool damp_lake_island = false;
uniform bool trakai_courtyard = false;
// Photo-scanned courtyard paving under the Trakai gravel mask (SiteLook
// courtyard_paving_set). Off means the procedural gravel fill is used.
uniform bool courtyard_paving_enabled = false;
uniform sampler2D courtyard_paving_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D courtyard_paving_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D courtyard_paving_roughness : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
// Texture repeats per metre: the scan tile spans ~2.2 m of 12-15 cm cobbles.
uniform float courtyard_paving_scale = 0.45;
uniform vec4 lakebed_color : source_color = vec4(0.29, 0.30, 0.26, 1.0);

uniform float grass_slope_limit : hint_range(0.0, 1.0) = 0.30;
uniform float scree_slope : hint_range(0.0, 1.0) = 0.45;
uniform float bedrock_slope : hint_range(0.0, 1.0) = 0.56;
uniform float bedrock_elevation_gain : hint_range(0.0, 1.0) = 0.35;
uniform float macro_scale = 0.06;
uniform float detail_scale = 1.0;
uniform float bump_strength : hint_range(0.0, 2.0) = 0.45;

// --- Loop 16B: mipmapped painterly meadow & rugged granite cliffs ------
// Hardware-mipmapped 16x anisotropic textures replace un-band-limited
// procedural turf/rock detail, so the meadow and cliffs stay crisp up close
// and dissolve cleanly with zero moire at Bohus plan-view distance.
uniform bool use_terrain_textures = false;
uniform sampler2D meadow_albedo_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D meadow_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff_detail_tex : repeat_enable, filter_linear_mipmap_anisotropic;

// --- Track 1B: triplanar cliff strata & Nordic biome detail -----------
// Horizontal bedding frequency (radians per metre of world Y) and the
// projection blend sharpness. Higher sharpness keeps the strata locked to one
// face on blocky rock instead of smearing across the normal blend. Low
// frequency (~4.5 m period) makes Bohus granite read as massive stone sheets
// rather than fine sedimentary striping.
uniform float strata_frequency : hint_range(0.2, 12.0) = 1.4;
uniform float strata_strength : hint_range(0.0, 1.0) = 0.55;
uniform float fracture_strength : hint_range(0.0, 1.0) = 0.78;
uniform float triplanar_sharpness : hint_range(1.0, 16.0) = 6.0;

// Heather and moss read as soft painterly patches over the meadow rather than
// a uniform green wash, especially on the damp lake island and riverbank.
uniform vec4 heather_color : source_color = vec4(0.27, 0.30, 0.20, 1.0);
uniform vec4 moss_color : source_color = vec4(0.27, 0.34, 0.16, 1.0);
uniform float heather_strength : hint_range(0.0, 1.0) = 0.18;
uniform float moss_strength : hint_range(0.0, 1.0) = 0.60;

// Damp rock near the waterline gets a crisp dark sheen instead of the dry,
// chalky roughness of the upper cliff.
uniform float wet_rock_sheen : hint_range(0.0, 1.0) = 0.70;
uniform float crevice_ao_strength : hint_range(0.0, 1.0) = 0.72;

// keep-core bakes the authoritative terrain fields into vertex colour:
//   r = normalised height, g = bedrock mask, b = slope.
varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_color;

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

// Three-projection world-space noise. Sampling wp.zy, wp.xz and wp.xy keeps
// detail evenly scaled on vertical cliffs, overhangs and flat ground alike;
// the |normal| weights pick the projection that faces the camera.
float tri_noise(vec3 wp, vec3 n, float scale, float sharp) {
	vec3 w = pow(abs(n), vec3(sharp));
	w /= max(w.x + w.y + w.z, 1e-5);
	// Drop near-zero projections (most pixels face mostly one axis). Subtracting
	// the threshold before renormalising keeps the blend continuous.
	w = max(w - 0.03, vec3(0.0));
	w /= max(w.x + w.y + w.z, 1e-5);
	float sum = 0.0;
	if (w.x > 0.0) sum += w.x * fbm2(wp.zy * scale + vec2(17.3, 41.7));
	if (w.y > 0.0) sum += w.y * fbm2(wp.xz * scale + vec2(3.1, 9.4));
	if (w.z > 0.0) sum += w.z * fbm2(wp.xy * scale + vec2(73.9, 23.6));
	return sum;
}

// --- Loop 16B: hardware-mipmapped cliff rock detail -------------------
// Triplanar world-space sampling at a fixed on-surface scale so vertical
// crags, overhangs and flat ledges all carry the same craggy relief with no
// projection stretching.
const vec2 CLIFF_TEX_SCALE = vec2(0.30);

vec3 cliff_triplanar_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(6.0));
	return w / max(w.x + w.y + w.z, 1e-5);
}

vec4 triplanar_cliff_detail(vec3 wp, vec3 n) {
	vec3 w = cliff_triplanar_weights(n);
	vec4 dx = texture(cliff_detail_tex, wp.zy * CLIFF_TEX_SCALE);
	vec4 dy = texture(cliff_detail_tex, wp.xz * CLIFF_TEX_SCALE);
	vec4 dz = texture(cliff_detail_tex, wp.xy * CLIFF_TEX_SCALE);
	return dx * w.x + dy * w.y + dz * w.z;
}

vec3 triplanar_cliff_normal(vec3 wp, vec3 n) {
	vec3 w = cliff_triplanar_weights(n);
	vec3 nx = texture(cliff_normal_tex, wp.zy * CLIFF_TEX_SCALE).xyz * 2.0 - 1.0;
	vec3 ny = texture(cliff_normal_tex, wp.xz * CLIFF_TEX_SCALE).xyz * 2.0 - 1.0;
	vec3 nz = texture(cliff_normal_tex, wp.xy * CLIFF_TEX_SCALE).xyz * 2.0 - 1.0;
	nx = vec3(nx.xy + n.zy, abs(nx.z) * n.x);
	ny = vec3(ny.xy + n.xz, abs(ny.z) * n.y);
	nz = vec3(nz.xy + n.xy, abs(nz.z) * n.z);
	return normalize(nx * w.x + ny * w.y + nz * w.z);
}

// Angular fractured granite tone. The old crisp horizontal sine bedding has
// been reduced to a very soft tonal drift because it smeared into stretched
// grey bands across tall crags. The character now comes from triplanar
// fracture planes: pinching abs(tri_high - 0.5) carves crisp dark joints in
// three orthogonal directions, and the two scales cross to break any single
// plane. `side` keeps bedding/fracture off the flat meadow.
float rock_strata(vec3 wp, vec3 n, float tri_low, float tri_high) {
	float side = 1.0 - clamp(abs(n.y), 0.0, 1.0);
	float verticality = smoothstep(0.10, 0.65, side);
	// Residual bedding: ~7% tonal drift, no visible contour seams.
	float phase = wp.y * strata_frequency + tri_low * 4.6;
	float bedding = 0.5 + 0.5 * sin(phase);

	// Blocky 3D fracture joints. The narrow pinch into abs(x - 0.5) turns the
	// triplanar field into crisp dark rock joints instead of smooth blotches.
	float joint_hi = 1.0 - smoothstep(0.0, 0.050, abs(tri_high - 0.5));
	float joint_lo = 1.0 - smoothstep(0.0, 0.065, abs(tri_low - 0.5));
	float crevice = max(joint_hi, joint_lo * 0.72);

	// Cool-slate hollows vs warm-feldspar crowns give each block facet its own
	// mineral tone; flat rock tops read as fractured flagstone, never stripes.
	float facet = smoothstep(0.28, 0.72, tri_high);
	float tone = 0.87 + bedding * 0.07 + facet * 0.10;
	tone -= crevice * 0.26 * fracture_strength;
	float fracture_top = smoothstep(0.56, 0.86, tri_high);
	tone = mix(tone, 0.90 + 0.10 * fracture_top, smoothstep(0.55, 0.92, abs(n.y)));
	return mix(1.0, tone, verticality);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	v_color = COLOR;
}

// Fade over the outer four metres so clamped texels never bleed beyond the bake.
vec3 sample_grounding_mask(vec2 world_xz) {
	if (grounding_bounds.w <= 0.5) {
		return vec3(0.0);
	}
	vec2 uv = (world_xz - grounding_bounds.xy) / grounding_bounds.z;
	vec2 edge = min(uv, 1.0 - uv) * grounding_bounds.z;
	float border = smoothstep(0.0, 4.0, min(edge.x, edge.y));
	return texture(grounding_mask, clamp(uv, vec2(0.01), vec2(0.99))).rgb * border;
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 n = normalize(v_world_normal);

	// World-space size of one pixel. Every medium/fine turf and rock detail
	// field is faded by this footprint so nothing above the low-frequency
	// painterly layers can alias into moiré or striping at distance.
	float px = length(fwidth(v_world_pos));

	// Authoritative fields straight from keep-core's heightfield mesh.
	float baked_height = clamp(v_color.r, 0.0, 1.0);
	float baked_bedrock = clamp(v_color.g, 0.0, 1.0);
	float baked_slope = clamp(v_color.b, 0.0, 1.0);

	float geo_slope = 1.0 - clamp(n.y, 0.0, 1.0);
	float slope = max(geo_slope, baked_slope);
	float elevation = baked_height;

	float macro = fbm2(wp.xz * macro_scale + vec2(13.0, 7.0));
	float detail_raw = tri_noise(wp, n, 0.90 * detail_scale, 4.0);
	// Band-limit the medium turf detail: back to its mean once a 0.9 m cell
	// drops below a couple of pixels, so mid/far meadows stay smooth.
	float detail = mix(
		0.5, detail_raw, 1.0 - smoothstep(0.035, 0.16, px * 0.90 * detail_scale)
	);
	// Domain-warped meadow field. Warp coordinates use wp.xz only: feeding
	// elevation into grass noise paints diagonal contour stripes down every
	// sloping meadow, so wp.y is deliberately absent from all turf layers.
	vec2 gw = vec2(
		fbm2(wp.xz * 0.14 + vec2(5.2, 1.3)),
		fbm2(wp.xz * 0.14 + vec2(19.4, 8.7))
	);
	vec2 gwarp = (gw - 0.5) * 2.0;
	// Phase 31A: 3D triplanar rock grain. The old XZ-only high-frequency
	// field streaked across steep Headland turf/ditch faces; sampling all
	// three world axes keeps rock mottling isotropic on any slope.
	float rock_noise = tri_noise(wp, n, 2.30, 3.0);

	// Triplanar rock fields: broad bedding, fracture blocks and fine mineral
	// grain. These replace the old XZ-only sampling on steep faces.
	float tri_low = tri_noise(wp, n, 0.42, triplanar_sharpness);
	float tri_high = tri_noise(wp, n, 1.70, triplanar_sharpness);
	float tri_fine = tri_noise(wp, n, 5.10, triplanar_sharpness);
	// Distance-aware high-frequency fade. `px` is roughly the world-space size
	// of one pixel; once fine grain falls below a few pixels it is averaged to
	// its mean so distant cliffs stop shimmering/moiréing.
	float hf = 1.0 - smoothstep(0.04, 0.25, px);
	tri_fine = mix(0.5, tri_fine, hf);
	float strata_tone = rock_strata(wp, n, tri_low, tri_high);
	strata_tone = mix(1.0, strata_tone, strata_strength);

	// Slope bands. Grass yields to scree, scree yields to bedrock on the steeps.
	// A little macro/detail noise softens the slope threshold so the plateau
	// grass edge breaks up organically instead of tracing terrain-grid diamonds.
	// Wide noise-feathered band with a broad world-space FBM perturbation so the
	// plateau turf rolls over the granite cliff edge instead of showing a
	// stair-stepped heightfield rim.
	// Phase 38B: Bohus's gentle-to-moderate south-east apron between the south
	// curtain wall and the south dock held a bare grey scree/bedrock skin in
	// Summer, Autumn AND Winter: its slope sits just past the turf threshold, so
	// grass collapsed and scree took over across the whole face. This gate is 1
	// on the moderate apron (n.y 0.58..0.78) and 0 on genuinely steep crags
	// (n.y < 0.56), so the rock below keeps its dark craggy granite while mossy
	// Nordic heath/grass blends organically down the gentle south slope.
	float apron_gentle = smoothstep(0.54, 0.78, n.y);
	float grass_edge = clamp(
		grass_slope_limit + apron_gentle * 0.16
		+ (macro - 0.5) * 0.12 + (detail - 0.5) * 0.05, 0.0, 0.95
	);
	float grass_mask = 1.0 - smoothstep(grass_edge - 0.10, grass_edge + 0.16, slope);
	grass_mask *= 1.0 - smoothstep(0.72, 1.0, elevation) * 0.60;
	grass_mask = clamp(grass_mask + (macro - 0.5) * 0.28, 0.0, 1.0);

	float scree_mask = smoothstep(grass_slope_limit * 0.80, scree_slope, slope);
	scree_mask *= 1.0 - smoothstep(scree_slope + 0.12, 0.95, slope);
	// Phase 38B: hold the grey talus back on the moderate apron, so the turf
	// that now reaches down it is not immediately overpainted with bare scree.
	scree_mask *= mix(1.0, 0.28, apron_gentle);

	float bedrock_mask = smoothstep(bedrock_slope, min(bedrock_slope + 0.26, 0.98), slope);
	bedrock_mask = max(bedrock_mask, smoothstep(0.55, 1.0, elevation) * bedrock_elevation_gain * smoothstep(0.20, 0.60, slope));
	// Phase 38B: soften the procedural bedrock onset across moderate slopes
	// (n.y 0.58..0.78) so the apron is never guessed into bare granite. The
	// authoritative keep-core baked bedrock mask below still always wins, so
	// real exposed stone (Bohus's crags) stays fully visible.
	bedrock_mask *= 1.0 - apron_gentle * 0.85;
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
	// Seasonal grass tint (white in Summer, golden ochre in Autumn, fresh mint
	// in Spring). Multiplied before the painterly layers so every drift warms.
	// In Autumn this golden multiplier is neutralised: it was brightening and
	// yellowing the meadow on top of the earthy autumn mix below, which made the
	// whole island read as bright beige desert sand. With it neutralised the
	// deep umber/olive/moss palette controls the Autumn ground directly.
	grass *= mix(season_grass_tint, vec3(1.0), autumn_warmth);

	// Lush painterly meadow: emerald hollows, sunlit warm-olive drifts and
	// soft clover patches, all in warped XZ so no elevation contour bands
	// can form across sloping ground. Medium/fine fields fade to their mean
	// by world-space pixel footprint so they never stripe at distance.
	float slope_turf_flat = smoothstep(0.58, 0.88, n.y);
	float fp_med = (1.0 - smoothstep(0.20, 0.80, px)) * slope_turf_flat;
	float fp_fine = (1.0 - smoothstep(0.05, 0.22, px)) * slope_turf_flat;
	float hollow = smoothstep(0.32, 0.72, fbm2(wp.xz * 0.22 + gwarp * 1.10));
	hollow = mix(0.5, hollow, fp_med);
	grass = mix(grass, grass * vec3(0.80, 1.06, 0.86), hollow * 0.34);
	float sun_drift = smoothstep(0.34, 0.78, fbm2(wp.xz * 0.31 + gwarp * 0.80 + vec2(7.7, 2.2)));
	sun_drift = mix(0.5, sun_drift, fp_med);
	grass = mix(grass, grass * vec3(1.14, 1.06, 0.72), sun_drift * 0.40);
	float clover = smoothstep(0.62, 0.80, fbm2(wp.xz * 1.70 + gwarp * 0.40 + vec2(3.3, 8.9)));
	clover = mix(0.5, clover, fp_fine);
	grass = mix(grass, grass * vec3(0.88, 1.10, 0.80), clover * 0.22);

	float heather_field = fbm2(wp.xz * 0.34 + gwarp * 0.60 + vec2(11.7, 5.2));
	float heather = smoothstep(0.50, 0.78, heather_field) * heather_strength * fp_med;
	float heather_micro = 0.80 + 0.40 * mix(0.5, fbm2(wp.xz * 4.1 + gwarp * 0.55), fp_fine);
	grass = mix(grass, heather_color.rgb * grass_tint.rgb * heather_micro, heather * 0.58);

	float moss_field = fbm2(wp.xz * 0.62 + gwarp * 0.50 + vec2(4.4, 19.2));
	float moss = smoothstep(0.46, 0.82, moss_field) * moss_strength * fp_med;
	grass = mix(grass, moss_color.rgb * grass_tint.rgb * (0.82 + 0.30 * detail), moss * 0.34);

	// Warm-green to olive-moss meadow variation: broad, painterly drifts of
	// drier olive turf so the meadow never reads as one flat green wash.
	float olive_field = fbm2(wp.xz * 0.19 + gwarp * 0.70 + vec2(31.0, 12.0));
	float olive = smoothstep(0.48, 0.84, olive_field) * fp_med;
	grass = mix(grass, grass * vec3(1.10, 1.03, 0.74), olive * 0.38);

	// --- Broad two-hue macro meadow variation (~12-28 m spans) -----------
	// Warm golden-olive dry drifts against cool emerald-moss hollows. This
	// is the large tonal life that stops a whole meadow reading as one flat
	// saturated green from hero or plan altitude.
	float meadow_two = fbm2(wp.xz * 0.052 + gwarp * 0.35 + vec2(41.7, 6.3));
	float meadow_two_vis = mix(0.5, meadow_two, fp_med);
	float dry_hue = smoothstep(0.34, 0.72, meadow_two_vis);
	grass = mix(grass, grass * vec3(1.16, 1.07, 0.74), dry_hue * 0.34);
	float lush_hue = smoothstep(0.30, 0.68, 1.0 - meadow_two_vis);
	grass = mix(grass, grass * vec3(0.82, 1.04, 0.88), lush_hue * 0.32);

	// --- Multi-scale painterly meadow tonal depth -------------------------
	// Very low-frequency fields that survive to the high plan view: broad
	// dry-olive drifts, deep lush mossy hollows and warm golden-grass
	// highlights. These give the meadow organic tonal depth from hero and
	// aerial altitude instead of one flat green wash.
	float fp_broad = (1.0 - smoothstep(4.0, 18.0, px)) * smoothstep(0.45, 0.82, n.y);
	float drift_field = fbm2(wp.xz * 0.045 + vec2(7.3, 19.1));
	float dry_drift = smoothstep(0.36, 0.74, drift_field) * fp_broad;
	grass = mix(grass, grass * vec3(1.18, 1.07, 0.70), dry_drift * 0.42);
	float hollow_low = fbm2(wp.xz * 0.095 + vec2(29.4, 3.7));
	float deep_hollow = smoothstep(0.38, 0.78, hollow_low) * fp_broad;
	// Phase 38B: this broad dark hollow dip was reading as dirty turf blotches
	// across the sunlit Headland plateau. Its darkening is cut ~35% and its
	// darkest channels are lifted, so the plateau reads as sunlit coastal meadow
	// while the finer painterly drifts keep the meadow's tonal life.
	grass = mix(grass, grass * vec3(0.79, 0.98, 0.80), deep_hollow * 0.26);
	float gold_field = fbm2(wp.xz * 0.072 + vec2(53.1, 11.8));
	float gold_grass = smoothstep(0.54, 0.86, gold_field) * fp_broad;
	grass = mix(grass, grass * vec3(1.24, 1.16, 0.74), gold_grass * 0.30);

	// --- Phase 41A: rich multi-scale meadow biome variation ---------------
	// Three purely low-frequency world-space XZ biome fields so the turf keeps
	// living tonal variety from 30-300 m away with zero aliasing/moire. These
	// are ALBEDO-ONLY: the Phase 31 clean grass normal rule is untouched.
	// A healthy luminance floor keeps every drift sunlit/dappled rather than
	// sinking into dirty dark stains.
	vec3 grass_macro_base = grass;
	float dry_patch = smoothstep(0.42, 0.82, fbm2(wp.xz * 0.032 + vec2(4.1, 11.7)));
	// 1) Broad sun-warmed dry bentgrass drifts over open sunlit meadow.
	grass = mix(grass, grass * vec3(1.24, 1.12, 0.74), dry_patch * 0.42);
	float lush_patch = smoothstep(0.40, 0.80, fbm2(wp.xz * 0.075 + vec2(23.5, 6.2)));
	// 2) Damp emerald-moss and clover hollows in sheltered swales.
	grass = mix(grass, grass * vec3(0.76, 0.96, 0.78), lush_patch * 0.34);
	// 3) Coastal sage-heather and wild-thyme mottling across mid-distance
	//    slopes: warm olive-russet against muted heather undertones.
	float heather_n = fbm2(wp.xz * 0.18 + vec2(9.3, 17.8));
	vec3 heather_tone = mix(vec3(0.92, 0.96, 0.84), vec3(1.12, 0.98, 0.78), heather_n);
	grass *= mix(vec3(1.0), heather_tone, 0.30);
	grass = max(grass, grass_macro_base * 0.72);

	// --- Loop 16B: mipmapped painterly meadow turf -----------------------
	// Two rotated world-space XZ taps blended 55/45 give smooth, isotropic,
	// painterly turf with zero directional streaks across the Headland lawn.
	if (use_terrain_textures) {
		// Phase 29A: TRIPLANAR meadow sampling. The old XZ-only projection
		// smeared the turf texture vertically down the steep Headland ditch
		// banks into parallel brush-stroke streaks (a 3-way Vulkan A/B proved
		// this was NOT shadowing). Blending Y/X/Z by the squared world normal
		// keeps the ground-plane lawn identical while steep banks receive
		// properly proportioned turf instead of infinite vertical smears.
		// Phase 31A: softened exponent (4.0 -> 2.5) removes the hard
		// axis-transition creases that appeared across curved mounds.
		vec3 mw = pow(abs(n), vec3(2.5));
		mw /= max(mw.x + mw.y + mw.z, 1e-5);
		vec3 meadow_y_a = texture(meadow_albedo_tex, wp.xz * 0.055).rgb;
		// Second sample rotated 43 degrees so the dual-tap blend has ZERO
		// repeating herringbone/streak pattern across the Headland meadow.
		mat2 meadow_rot = mat2(vec2(0.7314, -0.6820), vec2(0.6820, 0.7314));
		vec3 meadow_y_b = texture(meadow_albedo_tex, meadow_rot * wp.xz * 0.037).rgb;
		vec3 meadow_y = mix(meadow_y_a, meadow_y_b, 0.45);
		vec3 meadow_x = texture(meadow_albedo_tex, wp.zy * 0.055).rgb;
		vec3 meadow_z = texture(meadow_albedo_tex, wp.xy * 0.055).rgb;
		vec3 meadow = meadow_x * mw.x + meadow_y * mw.y + meadow_z * mw.z;
		float meadow_luma = dot(meadow, vec3(0.299, 0.587, 0.114));
		// Softened painterly contrast (+12% around the sample mean instead of
		// +45%) so the Headland foreground lawn reads as smooth, painterly
		// grass instead of harsh high-contrast streaks.
		meadow = clamp((meadow - meadow_luma) * 1.12 + meadow_luma, 0.0, 1.0);
		// Desaturate the sampled meadow ~15% toward natural Nordic/Welsh tones.
		meadow = mix(meadow, vec3(meadow_luma), 0.15);
		// Final desaturation toward a smooth, painterly turf tone: 78% of the
		// texture is kept so fine stretched streaks never survive up close.
		meadow = mix(vec3(dot(meadow, vec3(0.3, 0.59, 0.11))), meadow, 0.78);
		grass *= 0.72 + 0.56 * meadow;
		// Stronger broad two-hue macro variation: warm dry yellow-green
		// sunlit drifts vs cool emerald-moss hollows, so grass never reads as
		// one saturated lime green.
		float warm_hue = smoothstep(0.42, 0.72, meadow_luma);
		grass = mix(
			grass * vec3(0.90, 1.04, 0.94),
			grass * vec3(1.12, 1.05, 0.82),
			warm_hue
		);
		float grass_luma = dot(grass, vec3(0.299, 0.587, 0.114));
		grass = mix(grass, vec3(grass_luma), 0.15);
		// The old vertical `bank_turf` projection (wp.zy / wp.xy) has been
		// removed: on gentle grass slopes it smeared the meadow texture into
		// vertical streaks down the Headland foreground. Steep slopes already
		// transition to scree/bedrock, so no vertical turf projection remains.
	}

	// --- Phase 12B: band-limited foreground turf breakup ------------------
	// Two multi-scale meadow fields (2.6 m clover-scale and 0.75 m tussock
	// scale) give Headland's near lawn rich, tactile grass instead of a flat
	// blurry wash. Each fades to its mean once its own cell drops below a few
	// pixels AND is gated by camera distance (full inside 12 m, gone by 40 m),
	// so distant meadows stay clean and never moiré.
	// Phase 31A: 3D triplanar turf breakup. The XZ-only fields smeared into
	// long streaks on the steep ditch banks (the proven 31A diagnostic);
	// triplanar sampling plus a steep-slope gate removes them entirely.
	float turf_near_dist = smoothstep(40.0, 12.0, length(wp - CAMERA_POSITION_WORLD))
		* smoothstep(0.55, 0.85, n.y);
	float turf_fine = mix(
		0.5, tri_noise(wp, n, 2.6, 3.0),
		1.0 - smoothstep(0.035, 0.16, px * 2.6)
	);
	float turf_mid = mix(
		0.5, tri_noise(wp, n, 0.75, 3.0),
		1.0 - smoothstep(0.05, 0.22, px * 0.75)
	);
	grass *= mix(1.0, 0.84 + 0.34 * turf_mid, turf_near_dist * 0.55);
	grass *= mix(1.0, 0.90 + 0.22 * turf_fine, turf_near_dist * 0.45);
	// Slight warm/cool hue breakup at the same scale so the turf is never one
	// uniform green even where the albedo texture averages to its mean.
	grass = mix(
		grass,
		grass * mix(vec3(0.92, 1.04, 0.86), vec3(1.10, 1.03, 0.80), turf_mid),
		turf_near_dist * 0.30
	);
	// Phase 32A: albedo-only 3D triplanar turf mottling (zero normal perturbation)
	// so streak-free Headland meadows carry natural dry-straw and clover-hollow
	// colour richness at every distance.
	float mottle_gate = smoothstep(0.20, 0.40, grass_mask);
	float mottle_broad = tri_noise(wp, n, 0.11, 2.5);
	float mottle_med = tri_noise(wp, n, 0.34, 2.5);
	grass = mix(grass, grass * vec3(1.16, 1.09, 0.78), smoothstep(0.46, 0.78, mottle_broad) * 0.34 * mottle_gate);
	grass = mix(grass, grass * vec3(0.76, 0.96, 0.76), smoothstep(0.46, 0.78, 1.0 - mottle_med) * 0.30 * mottle_gate);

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

	// --- Angular fractured cool grey granite ---------------------------
	// Only steep crag faces carry the fracture map; flat rock tops stay
	// fractured flagstone and the meadow is never touched. `steep` is the
	// whole island plinth turning from a smooth beige slab into rugged,
	// craggy Nordic bedrock.
	float steep = smoothstep(0.32, 0.62, slope);
	float fracture_px = 1.0 - smoothstep(0.10, 0.45, px);
	// Pinching abs(tri - 0.5) yields crisp dark rock joints in three
	// orthogonal planes; crossing the two scales breaks a single plane and
	// gives vertical plus diagonal crevices instead of horizontal banding.
	float joint_hi = 1.0 - smoothstep(0.0, 0.050, abs(tri_high - 0.5));
	float joint_lo = 1.0 - smoothstep(0.0, 0.065, abs(tri_low - 0.5));
	float joint_noise = tri_noise(wp, n, 2.60, triplanar_sharpness);
	float joint_line = 1.0 - smoothstep(0.0, 0.055, abs(joint_noise - 0.5));
	float rock_joint = max(max(joint_hi, joint_lo * 0.72), joint_line * 0.85);
	rock_joint *= steep * fracture_px;
	bedrock *= 1.0 - rock_joint * 0.44 * fracture_strength;

	// Block facets: cool-slate hollows against warm-feldspar crowns so each
	// fractured block face carries its own mineral tone instead of a flat
	// grey sheet.
	float facet = smoothstep(0.28, 0.72, tri_high);
	bedrock = mix(bedrock, granite_dark_color.rgb * rock_tint.rgb, (1.0 - facet) * steep * 0.20);
	bedrock = mix(bedrock, granite_warm_color.rgb * rock_tint.rgb, facet * steep * 0.16);

	// Damp moss and lichen creep over weathered stone, richer low and on
	// shaded facets.
	float granite_moss_field = fbm2(wp.xz * 0.34 + vec2(9.4, 3.1));
	float granite_moss = smoothstep(0.50, 0.80, granite_moss_field);
	granite_moss *= smoothstep(0.20, 0.62, slope + baked_bedrock * 0.25);
	bedrock = mix(
		bedrock,
		moss_color.rgb * rock_tint.rgb * (0.86 + 0.26 * tri_fine),
		granite_moss * 0.32
	);

	// Dark mossy pockets collect on the flat ledges of the crag, where rain
	// sits instead of running off.
	float ledge_flat = smoothstep(0.45, 0.72, n.y) * smoothstep(0.30, 0.62, bedrock_mask);
	float ledge_moss_field = fbm2(wp.xz * 1.10 + vec2(17.0, 4.0)) * 0.55 + tri_low * 0.45;
	float ledge_moss = smoothstep(0.50, 0.78, ledge_moss_field) * ledge_flat;
	bedrock = mix(bedrock, moss_color.rgb * rock_tint.rgb * 0.92, ledge_moss * 0.42);

	// Lichen: soft macro colonies plus crisp pale-green/grey patches on the
	// bare steep faces.
	float lichen = smoothstep(0.55, 0.86, macro) * (0.20 + 0.16 * tri_high);
	float lichen_patch = smoothstep(
		0.60, 0.80,
		tri_high * 0.55 + fbm2(wp.xz * 1.65 + vec2(31.0, 9.0)) * 0.45
	);
	lichen = clamp(lichen + lichen_patch * steep * 0.55, 0.0, 1.0);
	bedrock = mix(bedrock, lichen_color.rgb * rock_tint.rgb * (1.02 + 0.16 * tri_fine), lichen);

	// --- Loop 16B: mipmapped craggy granite cliff relief -----------------
	// Only the steep rock picks up the cliff detail map: G darkens crevices
	// and A lays lichen onto the exposed crag faces.
	if (use_terrain_textures) {
		vec4 cd = triplanar_cliff_detail(wp, n);
		float cliff_w = smoothstep(0.25, 0.62, bedrock_mask);
		bedrock *= mix(1.0, 0.68 + 0.32 * cd.g, cliff_w);
		bedrock = mix(
			bedrock,
			lichen_color.rgb * rock_tint.rgb * (0.92 + 0.22 * cd.r),
			cliff_w * cd.a * 0.50
		);
	}

	// --- Whole-frame Autumn warmth: deep Nordic umber/olive stubble ---------
	// Only the living turf recolours; bare granite bedrock and scree stay cool
	// grey so the fortress stone contrasts richly against the autumn turf.
	if (autumn_warmth > 0.001) {
		// Broad world FBM (~40 m) so the fields read as one earthy Nordic
		// autumn carpet rather than bright beige desert sand dunes.
		float autumn_field = fbm2(wp.xz * 0.026 + vec2(9.1, 4.3));
		// Deep umber-olive stubble against warm damp peat-ochre ground.
		vec3 autumn_meadow = mix(
			vec3(0.15, 0.13, 0.055),
			vec3(0.21, 0.13, 0.048),
			smoothstep(0.35, 0.75, autumn_field)
		);
		// ~35% of the fields keep leftover cool mossy-green meadow patches.
		float autumn_moss = smoothstep(0.36, 0.66, autumn_field);
		// Riverbanks and low ground hold green much longer, so the valley
		// floor never dries into a uniform brown sheet.
		float autumn_low = 1.0 - smoothstep(1.0, 3.5, wp.y);
		autumn_moss = clamp(autumn_moss + autumn_low * 0.55, 0.0, 1.0);
		autumn_meadow = mix(autumn_meadow, vec3(0.10, 0.16, 0.065), autumn_moss * 0.70);
		// Never warm the waterline: a bright brown/orange bank traced the
		// heightfield as a jagged shoreline triangle ring.
		float autumn_shore = smoothstep(shore_height + 1.0, shore_height + 2.6, wp.y);
		grass = mix(grass, autumn_meadow, autumn_warmth * 0.82 * autumn_shore);
	}

	// --- Phase 36A: Headland coastal heath & worn dirt footpath -----------
	// Gated cleanly to the Headland site via its shore height so no other
	// island ever grows these features.
	// Phase 43C: visible-weight gate for the sandy headland footpath, so the
	// surface roughness pass below can make the tread matte gravel.
	float path_gloss_gate = 0.0;
	// Phase 44A: the footpath is composited after every turf/rock layer, so it
	// has to survive the is_headland block's scope.
	vec3 path_surface = vec3(0.0);
	float path_coverage = 0.0;
	bool is_headland = abs(shore_height + 0.3) < 0.05;
	if (is_headland) {
		// Richer wild coastal heath/bracken mottling: warm golden-bracken
		// patches and deep heather-green pockets break the uniform green into
		// living Swedish coastal heath. Two 3D fields at different scales so
		// the patches read organic rather than as one repeating blob.
		float heath_bracken = tri_noise(wp, n, 0.16, 2.5);
		float heath_heather = tri_noise(wp, n, 0.37, 2.5);
		float heath_gate = smoothstep(0.25, 0.65, grass_mask);
		float bracken_patch = smoothstep(0.52, 0.84, heath_bracken) * heath_gate;
		float heather_patch = smoothstep(0.54, 0.86, heath_heather) * heath_gate;
		grass = mix(grass, vec3(0.24, 0.22, 0.09), bracken_patch * 0.34);
		// Phase 38B: the deep heather pockets were the darkest low-frequency
		// blotches on the plateau; lift them ~35% so they stay a cool green heath
		// shadow instead of a dirty dark patch on sunlit meadow.
		grass = mix(grass, vec3(0.10, 0.16, 0.07), heather_patch * 0.21);

		// Phase 44A: the worn gatehouse track is now built as a standalone
		// surface (colour + coverage) and composited at the very END of the
		// terrain stack. Phase 43C mixed it into `grass` here and gated it with
		// `smoothstep(0.3, 0.7, grass_mask)`; the Headland plateau's grass mask
		// sits at 0.1-0.3 nearly everywhere (elevation attenuation * 0.6 plus
		// the baked slope threshold), so the gate multiplied the whole track to
		// zero and the blade-free corridor showed plain turf. On top of that,
		// the scree / bedrock / crag-turf / loam passes below repainted the
		// track. Both are fixed: no grass-mask gate, and the track is applied
		// after every turf/rock layer.
		//
		// Measure the continuous tread between samples. Distances to the
		// sample points alone scallop the verges and close the rut into rings.
		float path_u = clamp((wp.x - 4.0) / 22.0, 0.0, 1.0);
		float pd = 1e6;
		vec2 previous = vec2(4.0, 0.0);
		for (int pi = 1; pi <= 12; pi++) {
			float pu = float(pi) / 12.0;
			vec2 centre = mix(vec2(4.0, 0.0), vec2(26.0, 18.0), pu)
				+ vec2(0.0, sin(pu * 4.2) * 2.4);
			vec2 segment = centre - previous;
			vec2 offset = wp.xz - previous;
			float t = clamp(dot(offset, segment) / dot(segment, segment), 0.0, 1.0);
			pd = min(pd, length(offset - segment * t));
			previous = centre;
		}
		float tread_distance = pd;
		pd = max(pd + (fbm2(wp.xz * 0.74) - 0.5) * 0.94, 0.0);
		// Crisp multi-scale pebble/grit grain: coarse gravel clumps plus fine
		// sharp grit, so the tread reads as compacted dirt and stone rather
		// than a smooth colour swatch, even at the close-up camera.
		float path_grit = tri_noise(wp, n, 4.5, 3.0);
		float path_fine = mix(0.5, fbm2(wp.xz * 17.3 + vec2(4.2, 18.1)), fp_fine);
		float path_pebble = fbm2(wp.xz * 1.6 + vec2(6.3, 2.7));
		// Warm ochre-tan compacted earth and gravel.
		vec3 path_earth = vec3(0.32, 0.22, 0.12);
		path_earth *= 0.69 + 0.41 * path_grit + 0.23 * path_fine;
		// Cool grey stone scuff scattered through the warm earth.
		path_earth = mix(
			path_earth,
			vec3(0.27, 0.25, 0.21),
			smoothstep(0.55, 0.88, path_pebble) * 0.26
		);
		// Shade the compacted centre like a shallow worn depression.
		float rut_field = fbm2(wp.xz * 0.85 + vec2(31.0, 7.0));
		float rut = (1.0 - smoothstep(0.05, 0.62, tread_distance)) * (0.4 + rut_field);
		path_earth *= 1.0 - rut * 0.16;
		float end_fade = 1.0 - smoothstep(0.68, 1.0, path_u);
		float tread_width = mix(0.35, 1.0, end_fade);
		float path_mask = (1.0 - smoothstep(0.55, 2.55, pd / tread_width))
			* smoothstep(0.0, 0.08, path_u)
			* end_fade
			* smoothstep(shore_height + 0.35, shore_height + 0.95, wp.y);
		// Ragged feathered verge: stray heath survives into the track edges.
		float path_edge = smoothstep(1.0, 1.8, pd) * (1.0 - smoothstep(2.05, 2.65, pd));
		path_mask *= 1.0 - path_edge
			* smoothstep(0.52, 0.84, tri_noise(wp, n, 4.6, 2.0)) * 0.50;
		path_mask = clamp(path_mask, 0.0, 1.0);
		path_gloss_gate = path_mask;
		path_surface = path_earth * 0.76;
		// Nearly opaque centre tread so the ochre gravel dominates the turf.
		path_coverage = path_mask * 0.97;

		// Phase 43C: patchy exposed slate rock and coastal earth breaking
		// through the seaward cliff lip. A low-frequency field gates irregular
		// weathered pockets across the shoulder band (slope 0.18..0.44) so the
		// continuous green bevel along the sea edge breaks up naturally.
		float lip_band = smoothstep(0.18, 0.44, slope) * (1.0 - smoothstep(0.50, 0.70, slope));
		float lip_breakup = smoothstep(0.44, 0.62, fbm2(wp.xz * 0.26));
		float lip_grit = smoothstep(0.30, 0.68, tri_noise(wp, n, 2.6, 3.0));
		vec3 lip_earth = vec3(0.24, 0.21, 0.16)
			* (0.82 + 0.36 * tri_noise(wp, n, 4.2, 3.0));
		vec3 lip_slate = vec3(0.13, 0.13, 0.12)
			* (0.78 + 0.36 * tri_noise(wp, n, 5.0, 3.0));
		float lip_cover = lip_band * lip_breakup * (0.55 + 0.45 * lip_grit);
		grass = mix(grass, lip_earth, lip_cover * 0.70);
		grass = mix(grass, lip_slate, lip_cover * lip_grit * 0.45);
	}

	vec3 albedo = grass;
	albedo = mix(albedo, scree, clamp(scree_mask, 0.0, 1.0));
	albedo = mix(albedo, bedrock, bedrock_mask);

	// Deep fracture crevices on steep bedrock: the triplanar high-frequency
	// field cuts shadowed joints that read as real fissures in the granite.
	float cliff_fracture = smoothstep(0.46, 0.80, tri_high) * bedrock_mask;
	cliff_fracture *= smoothstep(0.45, 0.90, slope);
	cliff_fracture = max(cliff_fracture, rock_joint * bedrock_mask);
	albedo *= 1.0 - cliff_fracture * 0.30 * crevice_ao_strength;

	// --- Phase 14B/15B/16B: mossy turf & heather pockets on the crag ------
	// The exposed Bohus bedrock mound used to read as bare dark grey dirt on
	// its mid-slope flanks. Broader organic patches of rich Nordic moss-green
	// and warm earthy heather are woven across roughly half of the exposed crag
	// apron, above the shore, so Bohus's island reads as a lush, lived-in
	// Nordic crag instead of a flat charcoal slope.
	// Phase 16B: this weave is applied AFTER the cliff_fracture darkening so the
	// green moss pockets keep their colour instead of being crushed back into
	// dark charcoal by the fracture occlusion.
	// Phase 33A: the minimum slope was dropped from 0.16 so the broad, gently
	// tilted rubble apron above the wooden jetty also grows living turf. Opus
	// 5.5 and GPT 6.2 Sol both flagged that apron as a bare grey-brown scar.
	// Phase 34A: broaden the band down to near-flat slopes so Bohus's gently
	// tilted south-east rubble apron above the jetty greens over too.
	float crag_band = smoothstep(0.02, 0.14, slope) * (1.0 - smoothstep(0.76, 0.86, slope));
	// Organic noisy transition above the waterline so there is no ruler-straight band.
	float shore_jitter = (fbm2(wp.xz * 0.28 + vec2(3.1, 7.9)) - 0.5) * 1.1;
	crag_band *= smoothstep(shore_height + 0.35 + shore_jitter, shore_height + 1.85 + shore_jitter, wp.y);
	if (crag_band > 0.001) {
		float crag_weave = fbm2(wp.xz * 0.18 + vec2(4.1, 8.7));
		float crag_soil = fbm2(wp.xz * 0.48 + vec2(9.7, 3.4));
		float crag_grit = fbm2(wp.xz * 1.90 + vec2(2.3, 11.4));
		float crag_field = crag_weave * 0.62 + crag_soil * 0.38;
		float crag_patch = smoothstep(0.14, 0.52, crag_field) * crag_band * max(bedrock_mask, scree_mask * 0.90);
		// Sunlit Nordic coastal moss, golden-olive heath grass & dark peaty earth
		// matching the lush lower-crag carpet in the Bohus river reference.
		vec3 crag_moss = mix(
			grass_lush.rgb * 0.64,
			grass_dry.rgb * vec3(0.86, 0.82, 0.62),
			smoothstep(0.32, 0.76, crag_weave)
		) * season_grass_tint;
		vec3 crag_heather = vec3(0.16, 0.11, 0.10) * (0.82 + 0.36 * crag_grit);
		vec3 crag_earth = vec3(0.095, 0.080, 0.052) * (0.78 + 0.44 * crag_grit);
		vec3 crag_turf = mix(crag_moss, crag_earth, smoothstep(0.34, 0.78, crag_soil) * 0.72);
		crag_turf = mix(crag_turf, crag_heather, smoothstep(0.62, 0.88, crag_soil) * 0.35);
		crag_turf *= 0.84 + 0.34 * crag_grit;
		crag_turf = mix(crag_turf, vec3(0.16, 0.12, 0.055), autumn_warmth * 0.60);
		float crag_cover = smoothstep(0.08, 0.42, crag_patch) * 0.86;
		albedo = mix(albedo, crag_turf, clamp(crag_cover, 0.0, 1.0));
	}

	// Damp shoreline: dark wet Nordic granite & river-washed stone right into the
	// waterline (organic noisy height edge, no pale sand beach stripe).
	float shore_valid = step(0.001, wet_shore_band);
	float above_water = wp.y - shore_height;
	float wet_jitter = (fbm2(wp.xz * 0.42 + vec2(5.7, 2.3)) - 0.5) * 0.65;
	float wet = shore_valid * (1.0 - smoothstep(0.0, wet_shore_band, max(above_water + wet_jitter, 0.0)));
	float submerged = shore_valid * (1.0 - smoothstep(-0.08, 0.25, above_water + wet_jitter * 0.35));
	float pebble = fbm2(wp.xz * 4.6 + vec2(7.3, 1.9));
	vec3 wet_ground = vec3(0.050, 0.054, 0.052) * (0.76 + 0.48 * rock_noise) * (0.84 + 0.32 * pebble);
	vec3 lakebed = vec3(0.038, 0.044, 0.046) * (0.78 + 0.44 * pebble);
	albedo = mix(albedo, wet_ground, wet * 0.76);
	albedo = mix(albedo, lakebed, submerged * 0.86);

	// Moss creeps onto the lower rock faces just above the waterline.
	float rock_moss = smoothstep(0.54, 0.86, fbm2(wp.xz * 0.31 + vec2(21.0, 8.0)));
	rock_moss *= shore_valid * smoothstep(0.15, 1.8, above_water) * (1.0 - smoothstep(4.5, 9.0, above_water));
	rock_moss *= smoothstep(0.15, 0.55, bedrock_mask + scree_mask * 0.5);
	albedo = mix(albedo, moss_color.rgb * 1.02, rock_moss * 0.34);

	// Dark wet shoreline rock: the lowest metre of crag that the sea laps at
	// reads near-black slate, grounding Bagaholmen in the water instead of
	// letting the cool granite glow right down into the foam line.
	float wet_rock_dark = shore_valid * smoothstep(0.30, 0.85, max(bedrock_mask, scree_mask));
	wet_rock_dark *= smoothstep(0.0, 1.1, above_water) * (1.0 - smoothstep(1.1, 2.8, above_water));
	wet_rock_dark = max(wet_rock_dark, shore_valid * submerged * smoothstep(0.30, 0.85, max(bedrock_mask, scree_mask)));
	albedo *= 1.0 - clamp(wet_rock_dark, 0.0, 1.0) * 0.30;

	// Medium-slope turf-and-earth ditch (M1 earthworks). Where an excavated
	// bank exposes little bedrock, bias the pale scree toward mossy loam and
	// turf roots so the ditch reads as sculpted earth, not grey bedrock. The
	// band stops before the crag slope so Bohus's excavated ditches stay rich
	// mossy turf while the fortress crag above them turns to grey granite.
	float earth_band = smoothstep(0.28, 0.36, slope) * (1.0 - smoothstep(0.48, 0.58, slope));
	float earth_exposed = earth_band * (1.0 - smoothstep(0.10, 0.20, baked_bedrock));
	if (earth_exposed > 0.001) {
		// Phase 31A: 3D triplanar loam/root fields stop the XZ-only diagonal
		// contour streaks that ran down every excavated ditch bank.
		float loam_field = tri_noise(wp, n, 0.72, 3.0);
		vec3 loam = mix(scree_color.rgb * vec3(0.92, 1.02, 0.84), moss_color.rgb * 0.72, 0.42);
		loam *= 0.82 + 0.34 * loam_field;
		float turf_roots = smoothstep(0.52, 0.82, tri_noise(wp, n, 2.4, 3.0));
		loam = mix(loam, moss_color.rgb * 1.02, turf_roots * 0.30);
		albedo = mix(albedo, loam, earth_exposed * 0.62);
	}

	// --- Crevice / slope-transition ambient occlusion ---------------------
	// Dark seams where grass gives way to scree and where fracture noise
	// pinches the cliff, faking contact shadow without baked occlusion.
	float crevice_field = fbm2(wp.xz * 1.15 + vec2(23.0, 5.0));
	crevice_field = mix(crevice_field, tri_high, 0.45);
	float slope_occl = smoothstep(grass_slope_limit, grass_slope_limit + 0.24, slope);
	slope_occl *= 1.0 - smoothstep(0.80, 0.98, slope);
	float crevice = smoothstep(0.44, 0.74, crevice_field) * slope_occl * crevice_ao_strength;
	float earth_crevice = smoothstep(0.52, 0.80, crevice_field) * earth_exposed;
	crevice = max(crevice, earth_crevice * 0.55);
	// Suppress crevice occlusion cleanly on meadow turf: every tiny heightfield
	// crease across gentle grass slopes was being amplified into brushed
	// streaks. Crevice shading stays strictly on scree and rocky cliffs.
	crevice *= 1.0 - smoothstep(0.20, 0.60, grass_mask);
	albedo *= 1.0 - crevice * 0.24;

	// Low, gently sloping Baltic ground carries damp moss and exposed loam.
	// Keep the full snow pass below, including the winter shoreline.
	float damp_floor = 0.0;
	if (damp_lake_island) {
		damp_floor = (1.0 - smoothstep(5.0, 7.2, above_water))
			* (1.0 - smoothstep(0.22, 0.49, slope)) * (1.0 - snow_cover);
		float moss = smoothstep(0.29, 0.72, fbm2(wp.xz * 0.51 + vec2(12.0, 3.0)));
		vec3 damp_loam = mix(vec3(0.086, 0.055, 0.032), vec3(0.095, 0.127, 0.047), moss);
		albedo = mix(albedo, damp_loam * (0.79 + 0.38 * pebble), damp_floor * 0.78);
	}

	// --- Phase 44A: worn ochre footpath, composited LAST ------------------
	// The track is cut through every turf, scree, bedrock, crag-turf and loam
	// layer so it can never be repainted green-grey by them. Winter snow below
	// still settles on it, which is physically correct.
	if (path_coverage > 0.001 && !trakai_courtyard) {
		albedo = mix(albedo, path_surface, path_coverage);
	}

	// --- Full visual seasons: winter snow ---------------------------------
	// Slope + elevation-driven snow: coherent snow-blanketed Nordic ridges with
	// dark steep rock and wooded hollows poking through, rather than blotchy
	// camouflage FBM patches.
	float snow_mask = 0.0;
	if (snow_cover > 0.001) {
		float snow_field =
			fbm2(wp.xz * 0.26 + vec2(17.0, 5.0)) * 0.60
			+ fbm2(wp.xz * 1.10 + vec2(3.0, 11.0)) * 0.40;
		// Phase 34A: widen the snow band down toward flat ground and pull the
		// altitude gate down to the waterline so Bohus's whole island apron
		// carries a coherent Winter blanket right down to the wet shore rock.
		// Phase 38B: the slope gate is now wide enough that moderate rock
		// (n.y > 0.54) accumulates continuous Winter snow. Bohus's whole
		// south-east apron down to the south dock is therefore snow-covered, and
		// only truly steep vertical crags (n.y < ~0.36) stay dark exposed granite.
		// The snow line is noise-modulated so it stays ragged, never a contour.
		// Phase 44A: Bohus's south-east triangular gravel apron/ramp stayed a
		// bare grey triangle while the plateau directly above it was pure white.
		// Root cause: the snow gate was driven by the *geometric* normal only.
		// The wedge is a moderate-to-steep battered slope whose n.y fell below
		// the Phase 43C snow line, so snow_up collapsed to zero there, the
		// bank_low pass then painted it dark wet earth, and the "dust" pass did
		// not even begin until shore_height + 1.5 m. Snow now settles on every
		// upward-ish surface above the waterline with an explicit floor, so no
		// terrain patch can remain a glaring bare triangle under a white plateau.
		float snow_edge = 0.14 + (snow_field - 0.5) * 0.10;
		// Phase 44A ROOT CAUSE: keep-core's `SiteTerrain::normal_at()` computes
		// `dhdx = (height_mm(x + 500) - height_mm(x - 500)) / 1.0` — it divides a
		// MILLIMETRE height difference by a METRE epsilon, so every baked
		// terrain normal is ~1000x too steep in XZ. On perfectly flat cells the
		// difference is zero and n.y stays 1, which is why flat plateau tiles
		// snowed correctly, but on any sloped ground n.y collapses toward 0.
		// Phase 49A: keep-core SiteTerrain::normal_at() now produces true
		// dimensionless m/m slopes (fixed the 1000x mm/m bug), so `n.y` is
		// already the exact geometric surface up-cosine.
		float snow_ny = clamp(n.y, 0.0, 1.0);
		float snow_up = smoothstep(snow_edge - 0.08, snow_edge + 0.18, snow_ny);
		float snow_alt = smoothstep(shore_height + 0.05, shore_height + 0.30, wp.y);
		float drift = 0.97 + 0.03 * snow_field;
		snow_mask = clamp(snow_up * snow_alt * drift * snow_cover, 0.0, 1.0);
		// Hard floor: above shore + 0.1 m the ground is snow-covered regardless
		// of slope, so no terrain face — not even a near-vertical crag or the
		// Bohus south-east approach ramp down at the dock — can stay a glaring
		// bare triangle under a white plateau. Wind streaks below keep it from
		// reading as a flat white cut-out.
		float ground_floor = smoothstep(shore_height + 0.10, shore_height + 0.45, wp.y);
		snow_mask = max(snow_mask, ground_floor * 0.90 * snow_cover);
		// Wind-blown streaks: along the prevailing wind snow thins on the
		// steepest faces and gathers in the lee.
		float streak_band = 1.0 - smoothstep(0.30, 0.60, snow_ny);
		vec2 wind_axis = vec2(0.78, 0.62);
		float streak = fbm2(vec2(
			dot(wp.xz, wind_axis) * 0.55,
			dot(wp.xz, vec2(-wind_axis.y, wind_axis.x)) * 2.30
		) + vec2(9.4, 2.1));
		snow_mask *= mix(1.0, 0.84 + 0.20 * streak, streak_band);
		// The floor is applied AFTER the streaks, so even the wind-scoured
		// faces still hold >= 0.90 snow_mask once snow_cover is high.
		snow_mask = max(snow_mask, ground_floor * 0.90 * snow_cover);
		snow_mask = clamp(snow_mask, 0.0, 1.0);
		albedo = mix(albedo, vec3(0.93, 0.95, 0.98), snow_mask);

		// Winter riverbanks: un-snowed low ground goes cold wet dark earth /
		// frosted slate so Summer green strips never survive on the banks.
		// Phase 43C: this band is measured RELATIVE to the site's water level.
		// Phase 44A: and it is now fully suppressed wherever snow actually
		// settled. Previously it mixed ~50% dark grey over the Bohus south-east
		// wedge because it only used (1 - snow_mask) and snow_mask was partial
		// there, so the bank pass itself turned the snowy slope grey-brown.
		float bank_low = (1.0 - smoothstep(shore_height + 2.6, shore_height + 4.0, wp.y))
			* (1.0 - smoothstep(0.10, 0.45, snow_mask));
		float bank_field = fbm2(wp.xz * 0.90 + vec2(5.7, 13.1));
		albedo = mix(
			albedo,
			vec3(0.16, 0.17, 0.16),
			bank_low * snow_cover * (0.52 + 0.26 * bank_field)
		);
		// Thin patchy frost catches the exposed damp earth.
		albedo = mix(
			albedo,
			vec3(0.78, 0.82, 0.86),
			bank_low * 0.30 * snow_cover * smoothstep(0.45, 0.75, bank_field)
		);

		// Wind-blown snow dusting on the steep crag flank and the south-east
		// approach slope so the island crag is not a bare grey cone beneath the
		// white plateau; the snow_field modulation keeps the drift ragged.
		// Phase 44A: starts right above the waterline now so the lowest apron
		// band is frosted too, not left as a dark grey rim.
		float dust = 0.42 * snow_cover * smoothstep(0.10, 0.45, snow_ny)
			* smoothstep(shore_height + 0.55, shore_height + 4.0, wp.y)
			* (0.55 + 0.45 * snow_field);
		albedo = mix(albedo, vec3(0.88, 0.91, 0.96), dust * (1.0 - snow_mask));
		// Phase 44A: wind-blown rime veil on the steepest terrain faces (down to
		// true vertical) so no crag or approach ramp can remain a glaring bare
		// grey/brown triangle under the white plateau. Thinner than the flat
		// snow cover so the granite still reads through it.
		float crag_rime = 0.60 * snow_cover
			* smoothstep(shore_height + 0.45, shore_height + 3.0, wp.y)
			* (0.60 + 0.40 * snow_field);
		albedo = mix(albedo, vec3(0.88, 0.91, 0.96), crag_rime * (1.0 - snow_mask));
	}

	// --- Phase 38B: narrow wet darkened shoreline band --------------------
	// A thin, damp, darkened band immediately above the water line grounds the
	// water-to-bank transition on every river and sea view instead of letting the
	// dry turf run straight into the surface. Frozen off as snow_cover rises, so
	// it never cuts a dark wet stripe through a snow-covered winter shore.
	float shore_h = wp.y - shore_height;
	float wet_shore = (1.0 - smoothstep(-0.15, 0.95, shore_h))
		* smoothstep(-0.6, -0.05, shore_h);
	wet_shore *= shore_valid * (1.0 - snow_cover * 0.7);
	albedo *= mix(1.0, 0.62, wet_shore);

	vec3 gmask = sample_grounding_mask(wp.xz);
	float wall_contact = gmask.r;
	float canopy = gmask.g;
	float cliff_contact = gmask.b;
	if (max(wall_contact, max(canopy, cliff_contact)) > 0.0) {
		vec3 litter = vec3(0.11, 0.10, 0.07) * (0.75 + 0.45 * tri_fine);
		vec3 snow_understory = mix(vec3(0.10, 0.12, 0.14), albedo * vec3(0.54, 0.65, 0.74), snow_mask);
		albedo = mix(albedo, mix(litter, snow_understory, snow_cover), canopy * 0.86);

		vec3 mossy_earth = vec3(0.12, 0.14, 0.085) * (0.72 + 0.47 * tri_fine);
		vec3 granite_grit = mix(scree, bedrock, rock_noise);
		vec3 scree_soil = mix(mossy_earth, granite_grit, 0.35 + 0.45 * soil_blend);
		albedo = mix(albedo, scree_soil, cliff_contact * 0.68 * (1.0 - 0.65 * snow_mask));
		albedo *= mix(1.0, 0.72, cliff_contact);

		// A proximity of ~0.10 is the outer edge of the 2.8 m grit band.
		float foot_grit = smoothstep(0.10, 0.85, wall_contact);
		vec3 wall_earth = mix(mossy_earth, granite_grit, 0.24 + 0.40 * tri_fine);
		albedo = mix(albedo, wall_earth, foot_grit * 0.65 * (1.0 - 0.65 * snow_mask));
		albedo *= mix(1.0, 0.58, wall_contact);
	}

	// Close-range fuzzy moss, warm brown soil pockets, matted thatch and dark
	// loam so ground visible between grass tufts reads as living earth & moss
	// instead of flat green rock. Shares the exact clump field used by
	// grass_blade.gdshader so bare soil aligns with thin/open grass patches.
	float close_turf = (1.0 - smoothstep(12.0, 30.0, length(wp - CAMERA_POSITION_WORLD)))
		* grass_mask * (1.0 - snow_mask);
	float moss_fuzz_h = 0.5;
	if (close_turf > 0.001) {
		float clump_broad = fbm2(wp.xz * 0.14 + vec2(4.3, 9.1));
		float clump_fine = fbm2(wp.xz * 0.58 + vec2(17.2, 3.8));
		float clump_field = clump_broad * 0.62 + clump_fine * 0.38;
		float bare_soil = 1.0 - smoothstep(0.20, 0.27, clump_field);
		float moss_cushion = fbm2(wp.xz * 4.2 + vec2(3.1, 8.7));
		float moss_grain = fbm2(wp.xz * 15.0 + vec2(11.4, 2.3));
		float moss_fuzz = fbm2(wp.xz * 38.0 + vec2(5.9, 17.2));
		float thatch = smoothstep(0.40, 0.76, fbm2(wp.xz * 12.5 + vec2(7.2, 1.9)));
		float soil_crevice = 1.0 - smoothstep(0.24, 0.54, moss_cushion * 0.65 + moss_grain * 0.35);
		moss_fuzz_h = moss_cushion * 0.45 + moss_grain * 0.35 + moss_fuzz * 0.20;
		albedo *= mix(1.0, 0.68 + 0.56 * moss_fuzz_h, close_turf * 0.85);
		// Rich damp Nordic brown earth, deep olive velvet moss, muted dry
		// thatch and scattered limestone pebbles/gravel chips near walls and
		// bare soil pockets (calibrated in linear space so bare earth reads as
		// dark loamy soil instead of pale sand).
		float pebble_cell = fbm2(wp.xz * 7.8 + vec2(13.7, 5.1)) * 0.55
			+ fbm2(wp.xz * 19.5 + vec2(2.3, 14.9)) * 0.45;
		float pebble_mask = smoothstep(0.64, 0.77, pebble_cell)
			* clamp(bare_soil * 0.85 + wall_contact * 0.55 + 0.22, 0.0, 1.0);
		vec3 earth_litter = vec3(0.088, 0.064, 0.042) * (0.76 + 0.48 * moss_grain);
		vec3 velvet_moss = vec3(0.058, 0.098, 0.032) * (0.78 + 0.44 * moss_fuzz);
		vec3 dry_thatch = vec3(0.118, 0.094, 0.048) * (0.78 + 0.44 * moss_grain);
		vec3 dark_loam = vec3(0.036, 0.028, 0.018);
		vec3 soil_pebble = vec3(0.195, 0.188, 0.168) * (0.78 + 0.44 * moss_fuzz);
		albedo = mix(albedo, earth_litter, (0.24 + 0.74 * bare_soil) * close_turf);
		albedo = mix(albedo, velvet_moss, smoothstep(0.44, 0.74, moss_cushion) * (1.0 - bare_soil) * close_turf * 0.56);
		albedo = mix(albedo, dry_thatch, thatch * close_turf * 0.38);
		albedo = mix(albedo, dark_loam, soil_crevice * close_turf * 0.52);
		albedo = mix(albedo, soil_pebble, pebble_mask * close_turf * 0.82);
		// Subtle velvety grazing-angle fuzz sheen on moss cushions.
		vec3 view_w = normalize(CAMERA_POSITION_WORLD - wp);
		float fuzz_rim = pow(clamp(1.0 - abs(dot(n, view_w)), 0.0, 1.0), 2.4);
		albedo += vec3(0.022, 0.032, 0.010) * fuzz_rim * smoothstep(0.35, 0.75, moss_cushion) * (1.0 - bare_soil) * close_turf;
	}

	// Trakai Island Castle: packed medieval gravel/cobble inside the Foreburg
	// courtyard, south bridgehead apron, and inner Ducal Palace yard.
	float trakai_gravel_mask = 0.0;
	vec3 paving_nrm = vec3(0.0, 1.0, 0.0);
	float paving_rgh = 0.9;
	float paving_w = 0.0;
	if (trakai_courtyard && wp.y > 0.30) {
		// Foreburg trapezoidal courtyard: z in [-3.5, 30.8], west edge leans
		// from x=-30.5 at z=-4 to x=-23.5 at z=31; east edge from x=+8 at z=-4
		// to x=+12 at z=10 to x=+20.5 at z=31.
		float t_z = clamp((wp.z + 4.0) / 35.0, 0.0, 1.0);
		float west_x = mix(-30.2, -23.4, t_z);
		float east_x = wp.z < 10.0
			? mix(7.8, 11.8, clamp((wp.z + 4.0) / 14.0, 0.0, 1.0))
			: mix(11.8, 20.4, clamp((wp.z - 10.0) / 21.0, 0.0, 1.0));
		float in_foreburg = smoothstep(west_x - 0.6, west_x + 1.2, wp.x)
			* (1.0 - smoothstep(east_x - 1.2, east_x + 0.6, wp.x))
			* smoothstep(-4.2, -2.6, wp.z)
			* (1.0 - smoothstep(29.8, 31.4, wp.z));
		// Narrow worn gravel footpath from South Gatehouse (-2, 31) onto the
		// wooden bridgehead, keeping the surrounding lakeside banks lush green.
		float path_w = 1.0 - smoothstep(1.35, 2.55, abs(wp.x + 2.0));
		float path_z = smoothstep(30.4, 31.4, wp.z) * (1.0 - smoothstep(37.5, 39.2, wp.z));
		float in_apron = path_w * path_z * smoothstep(0.35, 0.85, wp.y);
		// Inner Ducal Palace yard between the twin palace wings.
		float in_inner = smoothstep(-10.5, -8.5, wp.x)
			* (1.0 - smoothstep(6.5, 8.5, wp.x))
			* smoothstep(-40.0, -38.0, wp.z)
			* (1.0 - smoothstep(-16.0, -14.0, wp.z))
			* smoothstep(0.90, 1.50, wp.y);
		float edge_jitter = (fbm2(wp.xz * 0.42 + vec2(3.7, 8.1)) - 0.5) * 0.22;
		trakai_gravel_mask = clamp(max(max(in_foreburg, in_apron), in_inner) + edge_jitter * 0.5, 0.0, 1.0);
		trakai_gravel_mask = smoothstep(0.18, 0.72, trakai_gravel_mask) * (1.0 - snow_mask * 0.85);
		if (trakai_gravel_mask > 0.001) {
			float gravel_macro = fbm2(wp.xz * 0.14 + vec2(5.1, 2.9));
			float gravel_med = fbm2(wp.xz * 0.85 + vec2(11.3, 7.4));
			float gravel_cobble = fbm2(wp.xz * 3.4 + vec2(7.1, 3.8));
			float gravel_fine = fbm2(wp.xz * 9.5 + vec2(2.4, 15.6));
			// Subtle worn flagstone/gravel path from South Gatehouse (-2, 31)
			// to the moat drawbridge (-2, -4), plus a branch toward the West
			// Casemate gallery.
			float walk_dist = abs(wp.x + 2.0 + sin(wp.z * 0.08) * 1.1);
			float walkway = (1.0 - smoothstep(1.6, 4.2, walk_dist)) * in_foreburg;
			// Darker damp cobble-earth near the perimeter walls.
			float edge_damp = 1.0 - smoothstep(0.18, 0.72, trakai_gravel_mask);
			// Warm sunlit medieval cobble & gravel courtyard with subtle footpaths.
			vec3 gravel_dark = vec3(0.14, 0.13, 0.11);
			vec3 gravel_mid = vec3(0.24, 0.21, 0.17);
			vec3 gravel_light = vec3(0.32, 0.28, 0.23);
			float patch_t = smoothstep(0.20, 0.80, gravel_macro * 0.55 + gravel_med * 0.45);
			vec3 gravel_col = mix(gravel_dark, gravel_mid, patch_t);
			gravel_col = mix(gravel_col, gravel_light, walkway * 0.52 + smoothstep(0.52, 0.78, gravel_cobble) * 0.32);
			// Cobble & gravel micro-contrast so the yard reads crisp from above.
			float pebble_var = 0.72 + 0.52 * (gravel_cobble * 0.55 + gravel_fine * 0.45);
			gravel_col *= pebble_var * mix(1.0, 0.76, edge_damp);
			if (courtyard_paving_enabled) {
				// Two rotated, offset samples blended by low-frequency noise hide
				// the 2 m tile repeat across the 30 m yard.
				vec2 puv = wp.xz * courtyard_paving_scale;
				mat2 prot = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));
				vec2 puv2 = prot * puv + vec2(0.37, 0.61);
				float pblend = smoothstep(0.35, 0.65, gravel_macro);
				vec3 pav_a = texture(courtyard_paving_albedo, puv).rgb;
				vec3 pav_b = texture(courtyard_paving_albedo, puv2).rgb;
				vec3 pav = mix(pav_a, pav_b, pblend);
				// Normal in world space: GL map, U = +x, image-up = -z. The
				// rotated sample's tangent frame is rotated back by prot.
				vec3 tna = texture(courtyard_paving_normal, puv).rgb * 2.0 - 1.0;
				vec3 tnb = texture(courtyard_paving_normal, puv2).rgb * 2.0 - 1.0;
				vec2 tnb_xy = transpose(prot) * tnb.xy;
				vec3 tn = normalize(mix(tna, vec3(tnb_xy, tnb.z), pblend));
				paving_nrm = normalize(vec3(tn.x, tn.z, -tn.y));
				paving_rgh = mix(
					texture(courtyard_paving_roughness, puv).r,
					texture(courtyard_paving_roughness, puv2).r,
					pblend
				);
				// Reference yard: cool mid-grey cobbles, a lighter worn footpath,
				// darker damp earth along the walls, faint macro staining.
				float pav_luma = dot(pav, vec3(0.299, 0.587, 0.114));
				pav = mix(vec3(pav_luma), pav, 0.60) * vec3(0.74, 0.72, 0.82);
				pav *= mix(0.86, 1.08, gravel_macro);
				pav = mix(pav, pav * 1.14 + vec3(0.02), walkway * 0.60);
				pav *= mix(1.0, 0.70, edge_damp);
				gravel_col = pav;
				paving_w = trakai_gravel_mask;
			}
			albedo = mix(albedo, gravel_col, trakai_gravel_mask * 0.94);
		}
		// Keep Trakai's exposed lakeside banks lush green turf right down to the
		// water/reeds (replacing any pale scree/mud strips on the foreground cape).
		float bank_green = (1.0 - trakai_gravel_mask) * smoothstep(0.05, 0.45, wp.y) * (1.0 - snow_mask);
		if (bank_green > 0.001) {
			float turf_v = fbm2(wp.xz * 0.32 + vec2(4.7, 9.2)) * 0.6 + fbm2(wp.xz * 1.6 + vec2(1.3, 6.8)) * 0.4;
			vec3 lush_bank = mix(grass_lush.rgb * 0.82, grass_dry.rgb * 0.88, smoothstep(0.25, 0.78, turf_v));
			albedo = mix(albedo, lush_bank, bank_green * 0.68);
		}
	}

	ALBEDO = albedo;

	float base_roughness = mix(mix(0.95, 0.82, scree_mask), 0.72, bedrock_mask);
	float wet_rock = wet * smoothstep(0.35, 0.80, max(bedrock_mask, scree_mask * 0.65));
	float sheen = wet_rock * wet_rock_sheen;
	// Wet coastal granite gets an extra specular kick on steep faces.
	sheen = clamp(sheen * (1.0 + 0.22 * bedrock_mask), 0.0, 1.0);
	ROUGHNESS = mix(mix(base_roughness, 0.62, wet * 0.75), 0.52, sheen);
	ROUGHNESS = mix(ROUGHNESS, 0.68, submerged);
	// Phase 43C: sandy-ochre gravel tread is matte grit, not polished turf.
	ROUGHNESS = mix(ROUGHNESS, 0.96, max(path_gloss_gate, trakai_gravel_mask));
	ROUGHNESS = mix(ROUGHNESS, clamp(paving_rgh, 0.55, 1.0), paving_w);
	SPECULAR = mix(mix(mix(0.25, 0.30, wet), 0.34, sheen), 0.15, max(damp_floor, trakai_gravel_mask));
	// Crisp sunlit snow is smoother and more reflective than turf or rock.
	if (snow_mask > 0.001) {
		ROUGHNESS = mix(ROUGHNESS, 0.62, snow_mask);
		SPECULAR = mix(SPECULAR, 0.38, snow_mask);
	}
	// Phase 38B: the wet shoreline band is glossier than the dry bank above it,
	// so the water reads as lapping a damp, reflective edge.
	ROUGHNESS = mix(ROUGHNESS, 0.58, wet_shore);
	METALLIC = 0.0;

	// Darken crevices through Godot's AO channel as well, so the occlusion
	// survives the direct-light pass and keeps cliffs readable in shadow.
	float ao_out = clamp(
		1.0 - crevice * 0.45 - cliff_fracture * 0.30 * crevice_ao_strength - submerged * 0.10,
		0.0, 1.0
	);
	AO = ao_out * mix(1.0, 0.62, canopy);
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
	// Phase 31: a shader bisect (NORMAL vs ALBEDO) proved that procedural bump,
	// meadow_normal_tex and grass-mask normal warping were the sole source of
	// the Headland brush-stroke turf streaks. Keep grass and gentle ditch slopes
	// on the clean mesh vertex normal `n` (zero streaks!), and apply procedural
	// bump + triplanar cliff_normal_tex strictly to steep exposed bedrock.
	float cliff_norm_w = smoothstep(0.42, 0.76, bedrock_mask);
	float bump = bump_strength * cliff_norm_w * hf;
	vec3 bumped = normalize(n + grad * bump * 2.5);

	if (use_terrain_textures && cliff_norm_w > 0.001) {
		vec3 cn = triplanar_cliff_normal(wp, n);
		vec3 cliff_pert = cn - n * dot(cn, n);
		bumped = normalize(bumped + cliff_pert * 0.85 * cliff_norm_w);
	}
	// Close-range isotropic moss/thatch micro-normal (< 22 m only) so bare
	// patches between grass tufts catch directional light like velvety moss
	// cushions instead of smooth flat polygons.
	float turf_bump_w = close_turf * (1.0 - cliff_norm_w) * (1.0 - smoothstep(10.0, 22.0, length(wp - CAMERA_POSITION_WORLD)));
	if (turf_bump_w > 0.001) {
		float eps = 0.045;
		float m0 = fbm2(wp.xz * 7.8 + vec2(13.7, 5.1)) * 0.45 + fbm2(wp.xz * 19.5 + vec2(2.3, 14.9)) * 0.35 + fbm2(wp.xz * 38.0 + vec2(5.9, 17.2)) * 0.20;
		float mx = fbm2((wp.xz + vec2(eps, 0.0)) * 7.8 + vec2(13.7, 5.1)) * 0.45 + fbm2((wp.xz + vec2(eps, 0.0)) * 19.5 + vec2(2.3, 14.9)) * 0.35 + fbm2((wp.xz + vec2(eps, 0.0)) * 38.0 + vec2(5.9, 17.2)) * 0.20;
		float mz = fbm2((wp.xz + vec2(0.0, eps)) * 7.8 + vec2(13.7, 5.1)) * 0.45 + fbm2((wp.xz + vec2(0.0, eps)) * 19.5 + vec2(2.3, 14.9)) * 0.35 + fbm2((wp.xz + vec2(0.0, eps)) * 38.0 + vec2(5.9, 17.2)) * 0.20;
		vec3 mgrad = vec3(m0 - mx, 0.0, m0 - mz) * (4.6 * turf_bump_w);
		mgrad -= n * dot(mgrad, n);
		bumped = normalize(bumped + mgrad);
	}

	if (paving_w > 0.001) {
		// Ground is near-flat in the yard, so the world-space map normal is
		// tilted onto the mesh normal by adding its horizontal perturbation.
		vec3 pav_pert = paving_nrm - vec3(0.0, paving_nrm.y, 0.0);
		pav_pert -= n * dot(pav_pert, n);
		bumped = normalize(bumped + pav_pert * paving_w);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(bumped, 0.0)).xyz);

	// Cool Nordic sky hemisphere fill so shaded meadow slopes and north-facing
	// hills stay at ~45-50% of lit brightness instead of crushing into dark
	// black-green pools under trees or on north slopes.
	float sky_up = clamp(n.y * 0.5 + 0.5, 0.0, 1.0);
	vec3 sky_fill = vec3(0.34, 0.38, 0.43) * mix(0.35, 0.85, sky_up) * AO;
	// Compatibility has no GI, so the emissive fill carries the lighting.
	// Forward+ runs real SDFGI + SSIL sky bounce, so emission is a faint base.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	EMISSION = albedo * sky_fill;
#else
	// Step 1's SDFGI + SSIL supply real multi-bounce shadow fill in Forward+;
	// keep terrain EMISSION off so slopes and shorelines never self-glow.
	EMISSION = vec3(0.0);
#endif
}
