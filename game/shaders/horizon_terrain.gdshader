// Keepwright — painterly horizon valley terrain.
//
// HorizonRing is a ring of low hills and riverbanks built in code; its vertex
// COLOR carries the authored sRGB valley palette (riverbank, meadow, woodland,
// ridge). This shader layers two very low-frequency world-space fields on top
// so the distant land reads as a rich Nordic valley of pine-floor shadow,
// olive meadow clearings, mossy hilltops and dark wet banks instead of a flat
// painted sheet. Both fields are band-limited by the screen-space pixel
// footprint, so there is zero shimmer even from the high plan view.
//
// Rendering contract: the mesh supplies only POSITION, NORMAL and COLOR. No
// UVs, no per-frame uniforms, and no dynamic branch on materials.

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Full visual seasons. Default white tint + zero snow keeps Summer startup
// visuals unchanged; Autumn/Spring retint the valley turf, Winter lays snow.
uniform vec3 season_grass_tint = vec3(1.0, 1.0, 1.0);
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Whole-frame Autumn warmth (Phase 8A). Summer-neutral default 0.0.
uniform float autumn_warmth : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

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
	for (int i = 0; i < 3; i++) {
		sum += amp * value_noise2(p);
		p *= 2.07;
		amp *= 0.5;
	}
	return sum;
}

// Jittered Voronoi cells. Y is the distance gap between the two nearest
// seeds and Z is the deterministic ID of the nearest seed.
vec3 voronoi_fields(vec2 p) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	float id = 0.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = vec2(hash12(n + g), hash12(n + g + vec2(31.7, 17.3)));
			o = 0.15 + 0.70 * o;
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				id = hash12(n + g + vec2(11.3, 5.9));
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return vec3(sqrt(d1), sqrt(d2) - sqrt(d1), id);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 n = normalize(v_world_normal);
	float cam_dist = length(CAMERA_POSITION_WORLD - wp);

	// HorizonRing vertex colors are authored in sRGB. Forward+ shades in
	// linear space, so decode there (matching StandardMaterial3D's
	// vertex_color_is_srgb); Compatibility already works in sRGB.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 base = COLOR.rgb;
#else
	vec3 base = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
#endif

	// World-space size of one pixel, used to band-limit both noise fields.
	float px = length(fwidth(wp));

	// Broad woodland/meadow patches (~70 m features) and finer dry-olive vs
	// deep-moss turf drifts (~19 m features). Each fades back to its mean once
	// one feature drops below a few pixels, so distance never shimmers.
	float broad_vis = 1.0 - smoothstep(0.10, 0.45, px * 0.014);
	float turf_vis = 1.0 - smoothstep(0.10, 0.45, px * 0.052);
	float broad = mix(0.5, fbm2(wp.xz * 0.014 + vec2(3.7, 11.2)), broad_vis);
	float turf = mix(0.5, fbm2(wp.xz * 0.052 + vec2(23.4, 7.8)), turf_vis);

	vec3 albedo = base;

	// Deep pine-floor shadow patches against warm olive meadow clearings.
	float woodland = smoothstep(0.36, 0.70, broad);
	float clearing = smoothstep(0.42, 0.78, 1.0 - broad);
	albedo = mix(albedo, albedo * vec3(0.56, 0.68, 0.56), woodland * 0.62);
	albedo = mix(albedo, albedo * vec3(1.24, 1.12, 0.70), clearing * 0.54);

	// Dry-olive turf drifts against deep, cool mossy hollows.
	float dry = smoothstep(0.44, 0.80, turf);
	float mossy = smoothstep(0.40, 0.76, 1.0 - turf);
	albedo = mix(albedo, albedo * vec3(1.20, 1.08, 0.68), dry * 0.46);
	albedo = mix(albedo, albedo * vec3(0.68, 0.94, 0.68), mossy * 0.44);

	// Elongated parcels bend at both field and hedgerow scales.
	float field_gate = smoothstep(4.2, 6.5, wp.y);
	vec2 field_warp = vec2(
		fbm2(wp.xz * 0.014 + vec2(3.1, 7.4)),
		fbm2(wp.xz * 0.014 + vec2(19.7, 2.3))
	) - 0.5;
	vec3 vf = voronoi_fields(wp.xz * vec2(0.0065, 0.024) + field_warp * 1.25);
	float edge_dist = vf.y;
	float cell_id = vf.z;
	float edge_aa = clamp(fwidth(edge_dist) * 0.75, 0.005, 0.12);
	// Fade each parcel cleanly at the boundary, then grow crisp narrow
	// hedgerow/treeline strips and occasional dusty farm verges over it.
	float parcel_interior = smoothstep(0.0, 0.032 + edge_aa, edge_dist);
	float hedge_noise_vis = 1.0 - smoothstep(0.10, 0.45, px * 0.09);
	float hedge_noise = mix(0.55, fbm2(wp.xz * 0.09 + vec2(13.7, 6.1)), hedge_noise_vis);
	float hedge_breaks = smoothstep(0.34, 0.64, fbm2(wp.xz * 0.034 + vec2(4.1, 16.7)));
	float hedge_width = mix(0.022, 0.056, hedge_noise);
	float parcel_visibility = 1.0 - smoothstep(0.35, 0.85, snow_cover);
	float hedge_soft = (1.0 - smoothstep(0.0, hedge_width + edge_aa, edge_dist))
		* hedge_breaks * (1.0 - smoothstep(5.0, 18.0, px))
		* parcel_visibility;
	float track_edge = (1.0 - smoothstep(0.0, 0.018 + edge_aa, edge_dist))
		* (1.0 - hedge_breaks) * smoothstep(0.45, 0.72, fract(cell_id * 9.13))
		* (1.0 - smoothstep(3.0, 12.0, px)) * parcel_visibility;
	float is_woodland = step(cell_id, 0.24);
	float parcel_var = fract(cell_id * 17.31);
	float slope_rock = smoothstep(0.08, 0.34, 1.0 - n.y);
	float field_open_w = field_gate * (1.0 - slope_rock);
	float parcel_w = field_open_w * parcel_interior;
	float field_summer_w = parcel_visibility * (1.0 - autumn_warmth);
	float field_autumn_w = autumn_warmth * parcel_visibility;

	// Sunlit late-summer Nordic valley crop classes: golden wheat/barley,
	// pale oat stubble, warm ploughed taupe earth, sage pasture, and deep
	// clover meadow — brighter and warmer than the dark conifer belts so
	// treelines and hedgerows read crisply against the open valley.
	float summer_w = field_summer_w * parcel_w;
	vec3 summer_crop;
	if (parcel_var < 0.16) {
		summer_crop = vec3(0.068, 0.118, 0.048);   // deep clover meadow
	} else if (parcel_var < 0.38) {
		summer_crop = vec3(0.142, 0.168, 0.086);   // sunlit sage-olive pasture
	} else if (parcel_var < 0.64) {
		summer_crop = vec3(0.305, 0.248, 0.112);   // sunlit golden wheat / barley
	} else if (parcel_var < 0.84) {
		summer_crop = vec3(0.248, 0.218, 0.145);   // pale dry oat stubble
	} else {
		summer_crop = vec3(0.148, 0.118, 0.082);   // warm ploughed ochre-taupe earth
	}
	// Internal soil/moisture brightness variation inside every parcel so no
	// field reads as a flat single-colour polygon.
	float soil_vis = 1.0 - smoothstep(0.10, 0.45, px * 0.075);
	float moist_vis = 1.0 - smoothstep(0.10, 0.45, px * 0.031);
	float soil_var = mix(0.5,
		fbm2(wp.xz * 0.075 + vec2(parcel_var * 31.0, parcel_var * 13.0)), soil_vis);
	float moisture = mix(0.5,
		fbm2(wp.xz * 0.031 + vec2(parcel_var * 17.0, parcel_var * 9.0)), moist_vis);
	vec3 summer_crop_var = summer_crop
		* (1.0 + (soil_var - 0.5) * 0.34 + (moisture - 0.5) * 0.18);
	albedo = mix(albedo, summer_crop_var, summer_w * 0.86);
	// Dusty pale farm track / field verge along un-hedged parcel edges.
	albedo = mix(albedo, vec3(0.23, 0.195, 0.135), field_summer_w * field_open_w * track_edge * 0.55);

	// Band-limited conifer/deciduous canopy micro-grain for woodland parcels
	// and hedgerows so distant forest belts read as textured tree crowns
	// instead of smooth painted green polygons.
	float canopy_vis = 1.0 - smoothstep(0.12, 0.55, px * 0.18);
	float canopy_fine = mix(0.5,
		fbm2(wp.xz * 0.22 + vec2(7.3, 19.1)) * 0.65
		+ value_noise2(wp.xz * 0.48 + vec2(2.9, 11.7)) * 0.35,
		canopy_vis);
	vec3 woodland_col = mix(vec3(0.018, 0.042, 0.016), vec3(0.056, 0.088, 0.034),
		smoothstep(0.22, 0.78, canopy_fine));
	albedo = mix(albedo, woodland_col, summer_w * 0.88 * is_woodland);
	albedo = mix(albedo, woodland_col * 0.92, field_summer_w * field_open_w * 0.82 * hedge_soft);

	// --- Per-field ploughed/mown furrow & harvest swath stripes --------------
	// Combine broad hay/harvest swaths (visible at 200-650 m) with finer
	// plough furrows (visible closer in), each oriented per parcel.
	float swath_fade = 1.0 - smoothstep(1.8, 6.0, px);
	float furrow_fade = 1.0 - smoothstep(0.8, 3.8, px);
	float f_ang = cell_id * 6.28318;
	float cs = cos(f_ang);
	float sn = sin(f_ang);
	float furrow_base = (cs * wp.x - sn * wp.z) + fbm2(wp.xz * 0.028) * 1.6;
	float swath = 0.5 + 0.5 * sin(furrow_base * 0.32);
	float furrow_coord = furrow_base * 0.85;
	float furrow = 0.5 + 0.5 * sin(furrow_coord);
	float crop_stripe_mask = parcel_w * (1.0 - is_woodland) * parcel_visibility * (1.0 - hedge_soft);
	albedo *= mix(1.0, 0.90 + 0.18 * swath, crop_stripe_mask * swath_fade);
	albedo *= mix(1.0, 0.88 + 0.22 * furrow, crop_stripe_mask * furrow_fade);

	// Directional soil/grass micro-grain breaks up smooth polygons even at
	// mid-far overview distances (~150-450 m).
	vec2 grain_uv = vec2(cs * wp.x - sn * wp.z, sn * wp.x + cs * wp.z);
	float grain_med = fbm2(grain_uv * vec2(0.28, 0.11));
	float grain = fbm2(grain_uv * vec2(0.76, 0.24));
	float grain_med_w = crop_stripe_mask * (1.0 - smoothstep(0.9, 3.6, px));
	float grain_w = crop_stripe_mask * (1.0 - smoothstep(0.22, 1.10, px));
	albedo *= 1.0 + (grain_med - 0.5) * 0.22 * grain_med_w;
	albedo *= 1.0 + (grain - 0.5) * 0.18 * grain_w;

	// --- Macro crop/meadow relief + canopy crown normal bump -----------------
	float relief_fade = 1.0 - smoothstep(1.2, 6.5, px);
	vec2 relief_p = wp.xz * 0.06;
	float u0 = fbm2(relief_p);
	float ux = fbm2(relief_p + vec2(0.04, 0.0));
	float uz = fbm2(relief_p + vec2(0.0, 0.04));
	vec3 relief_slope = vec3(u0 - ux, 0.0, u0 - uz) * 2.6;
	float furrow_slope = cos(furrow_coord) * 0.85 * crop_stripe_mask * furrow_fade;
	vec3 furrow_n = vec3(cs, 0.0, -sn) * furrow_slope * 0.045;
	vec3 relief_n = relief_slope * 0.34 * relief_fade + furrow_n;
	// Canopy crown normal perturbation on woodland parcels & hedgerows so
	// distant forest belts catch raking sunlight as textured treetops.
	float c0 = canopy_fine;
	float cx = fbm2((wp.xz + vec2(1.4, 0.0)) * 0.22 + vec2(7.3, 19.1));
	float cz = fbm2((wp.xz + vec2(0.0, 1.4)) * 0.22 + vec2(7.3, 19.1));
	vec3 canopy_n = vec3(c0 - cx, 0.0, c0 - cz) * 1.8 * canopy_vis;
	float tree_mask = clamp(is_woodland * parcel_w + hedge_soft * field_open_w, 0.0, 1.0);
	relief_n += canopy_n * tree_mask * 0.55;
	relief_n += vec3(relief_slope.x, 0.0, relief_slope.z)
		* (hedge_soft * field_gate * 0.45) * relief_fade;

	// Phase 19B: very-low-frequency macro landscape field (~180 m features)
	// that is NEVER band-limited by the pixel footprint. It carves the distant
	// hills into broad dark Nordic pine-forest belts against open sunlit
	// pasture clearings, and raises cool grey granite ridge outcrops on the
	// steeper flanks. Without it the far countryside reads as one uniform
	// sheet in Summer and Autumn, and as a flat white wall in Winter.
	float macro_land = fbm2(wp.xz * 0.0055 + vec2(5.1, 13.7));
	float macro_forest = smoothstep(0.42, 0.72, macro_land);
	float macro_pasture = smoothstep(0.44, 0.78, 1.0 - macro_land);
	// Phase 20B: the rock outcrops are gated above the wet riverbank so the
	// banks keep their lush dark-green cover while the upper distant flanks
	// show the exposed granite. The old 0.24..0.27 grey was authored by eye as
	// if it were sRGB; decoded to linear in Forward+ it rendered as pale
	// chalk-white on the steep left bank, so it is now a true dark linear
	// weathered Nordic granite tone.
	float ridge_rock = slope_rock
		* smoothstep(0.38, 0.70, fbm2(wp.xz * 0.022 + vec2(17.0, 2.3)))
		* smoothstep(4.0, 12.0, wp.y);
	// Apply macro forest darkening mostly off open summer crop parcels so
	// sunlit golden wheat & pasture stay bright while pine belts stay deep.
	float forest_belt_w = macro_forest * mix(0.55, 0.26, summer_w * (1.0 - is_woodland));
	albedo = mix(albedo, mix(albedo * vec3(0.42, 0.56, 0.44), woodland_col, 0.35), forest_belt_w);
	albedo = mix(albedo, albedo * vec3(1.16, 1.10, 0.84), macro_pasture * 0.36);
	// Phase 26A: wider, softer slope threshold and a lighter blend weight so the
	// exposed granite fades organically into the snow/turf instead of stamping
	// a harsh dark linear streak down the steep hillside.
	albedo = mix(albedo, vec3(0.068, 0.076, 0.084), ridge_rock * 0.58);

	// Subtle grey-mossy hilltops: higher ground loses saturation toward a cool
	// granite-moss tone while keeping its luminance, so ridges read sculptural
	// rather than glowing bright green from the plan view.
	float hill = smoothstep(7.0, 34.0, wp.y);
	float luma = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
	vec3 cool_moss = luma * vec3(0.78, 0.92, 0.80);
	albedo = mix(albedo, cool_moss, hill * 0.36);

	// Dark, wet riverbanks at the valley floor.
	float bank = 1.0 - smoothstep(0.0, 1.2, wp.y);
	albedo = mix(albedo, albedo * vec3(0.50, 0.56, 0.50), bank * 0.55);

	// Desaturate valley hills ~22% so the outer countryside sits in a grounded
	// Nordic olive-moss palette instead of flat saturated lime green.
	float valley_luma = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
	albedo = mix(albedo, vec3(valley_luma), 0.22);

	// --- Phase 41A: natural pasture & riverbank colour depth ---------------
	// Sunlit warmth on gentle hilltops and sun-facing slopes, deep Nordic
	// olive-emerald on the low damp riverbanks. Purely low-frequency, so it
	// reads cleanly even from 200-800 m away.
	float sun_slope = smoothstep(0.55, 0.95, n.y) * smoothstep(4.0, 26.0, wp.y);
	albedo = mix(albedo, albedo * vec3(1.18, 1.08, 0.78), sun_slope * 0.34);
	float damp_bank = 1.0 - smoothstep(1.5, 5.5, wp.y);
	albedo = mix(albedo, albedo * vec3(0.78, 0.92, 0.76), damp_bank * 0.32);
	// Organic pasture mottling: two band-limited low-frequency fields modulate
	// open pastures and riverbanks by ~18% between warm dry hay-green, fresh
	// clover-green and muted heather-olive, so no hillside reads as one wash.
	float pasture_vis_a = 1.0 - smoothstep(0.10, 0.45, px * 0.014);
	float pasture_vis_b = 1.0 - smoothstep(0.10, 0.45, px * 0.042);
	float pasture_a = mix(0.5, fbm2(wp.xz * 0.014 + vec2(7.3, 15.1)), pasture_vis_a);
	float pasture_b = mix(0.5, fbm2(wp.xz * 0.042 + vec2(19.2, 3.8)), pasture_vis_b);
	vec3 warm_hay = vec3(1.18, 1.08, 0.82);
	vec3 fresh_clover = vec3(0.84, 1.02, 0.86);
	vec3 heather_olive = vec3(1.04, 0.98, 0.80);
	vec3 pasture_tone = mix(warm_hay, fresh_clover, smoothstep(0.30, 0.62, pasture_b));
	pasture_tone = mix(pasture_tone, heather_olive, smoothstep(0.55, 0.80, pasture_a) * 0.60);
	albedo = mix(albedo, albedo * pasture_tone, 0.18);

	// Seasonal grass tint (white in Summer, golden ochre in Autumn). In Autumn
	// the golden multiplier is neutralised so the earthy umber/olive/moss mix
	// below controls the valley directly instead of bleaching it to sand.
	albedo *= mix(season_grass_tint, vec3(1.0), autumn_warmth);

	// --- Whole-frame Autumn warmth ---------------------------------------
	// Phase 12B: grounded Nordic late-autumn valley. Orange/tan saturation is
	// cut by ~35% in favour of pine woodland, damp umber heath and muted
	// olive-brown meadow, so the Autumn hills read as Northern Europe rather
	// than desert dunes.
	if (autumn_warmth > 0.001) {
		float autumn_field = fbm2(wp.xz * 0.026 + vec2(9.1, 4.3));
		// Preserve strong woodland / heathland / clearing tonal contrast across
		// the distant hills instead of flattening into one uniform mustard.
		// Damp umber heath against a muted olive-brown meadow clearing.
		vec3 autumn_valley = mix(
			vec3(0.18, 0.12, 0.06),
			vec3(0.14, 0.15, 0.07),
			clearing
		);
		// Deep, cool pine woodland: the dark conifer belt now holds nearly the
		// full woodland mask so it reads as grounded Nordic forest rather than
		// a thin tint over sepia ground.
		autumn_valley = mix(autumn_valley, vec3(0.06, 0.11, 0.05), woodland * 0.95);
		// Leftover cool mossy-green hollows along the riverbanks.
		float river_hollow = 1.0 - smoothstep(0.5, 3.5, wp.y);
		autumn_valley = mix(autumn_valley, vec3(0.10, 0.16, 0.065), river_hollow * 0.70);
		// Phase 13B: ~58% cool mossy-olive retention held across the whole
		// valley floor and foothills so Autumn's warm trees punch against
		// grounded olive-green/umber Nordic hills instead of a sepia wash.
		float moss_keep = (1.0 - smoothstep(4.0, 34.0, wp.y)) * 0.58;
		autumn_valley = mix(autumn_valley, vec3(0.11, 0.15, 0.075), moss_keep);
		// Broad organic tonal drift so the valley never reads as a flat sheet.
		autumn_valley *= 0.88 + 0.26 * autumn_field;
		// Phase 28A: four genuine Autumn land-use classes instead of one uniform
		// ochre. Pale wheat stubble, dark freshly ploughed umber loam, green
		// fallow pasture and warm russet-olive heath give the parcels real value
		// contrast, so the valley never reads as cracked dry mud.
		float autumn_open_w = field_autumn_w * parcel_w * 0.72;
		// Phase 44C: same five-tone Nordic palette, retuned for Autumn stubble,
		// loam, sage fallow pasture and russet heath.
		vec3 autumn_crop;
		if (parcel_var < 0.20) {
			autumn_crop = vec3(0.275, 0.208, 0.082);   // pale golden barley stubble
		} else if (parcel_var < 0.40) {
			autumn_crop = vec3(0.120, 0.118, 0.070);   // muted sage stubble
		} else if (parcel_var < 0.60) {
			autumn_crop = vec3(0.040, 0.028, 0.015);   // dark freshly-ploughed loam
		} else if (parcel_var < 0.80) {
			autumn_crop = vec3(0.062, 0.128, 0.044);   // lush green fallow pasture
		} else {
			autumn_crop = vec3(0.142, 0.104, 0.042);   // warm russet heath
		}
		autumn_crop *= 1.0 + (soil_var - 0.5) * 0.30 + (moisture - 0.5) * 0.14;
		autumn_valley = mix(autumn_valley, autumn_crop, autumn_open_w * 0.80);
		autumn_valley = mix(
			autumn_valley,
			vec3(0.055, 0.042, 0.018),
			autumn_open_w * 0.76 * is_woodland
		);
		autumn_valley = mix(
			autumn_valley,
			vec3(0.045, 0.075, 0.035),
			field_autumn_w * field_open_w * 0.48 * hedge_soft
		);
		albedo = mix(albedo, autumn_valley, autumn_warmth * 0.84);
	}

	// Winter snow: slope + elevation-driven, so distant hills read as coherent
	// snow-blanketed Nordic ridges with dark steep rock and wooded hollows
	// poking through, never blotchy camouflage patches.
	if (snow_cover > 0.001) {
		float snow_field = fbm2(wp.xz * 0.020 + vec2(11.0, 4.0));
		float snow_up = smoothstep(0.45, 0.80, n.y);
		float snow_alt = smoothstep(0.8, 8.5, wp.y);
		float snow = clamp(
			snow_up * snow_alt * (0.94 + 0.06 * snow_field) * snow_cover,
			0.0, 1.0
		);
		// Phase 19B: break the flat white plateau — dark Nordic pine belts and
		// steep exposed slate ridge slopes poke cleanly through the snow
		// blanket so the Winter distance reads as dramatic snow-covered ridges
		// rather than one continuous white wall.
		snow *= 1.0 - ridge_rock * 0.65;
		// Winter spruce drifts follow continuous terrain noise instead of parcel IDs.
		snow *= mix(1.0, 0.45, macro_forest * 0.62);
		float winter_copse = smoothstep(0.48, 0.75, fbm2(wp.xz * 0.018 + vec2(4.2, 8.9)));
		snow *= mix(1.0, 0.72, winter_copse * field_gate);
		// Desaturate the underlying valley albedo before laying snow so no
		// faint green tint bleeds through the Winter distant hills.
		albedo = mix(albedo, vec3(dot(albedo, vec3(0.2126, 0.7152, 0.0722))), snow_cover * 0.75);
		// Phase 28A: coherent snow-on-slopes. Bright sunlit snow on the level
		// ground against crisp Nordic ice-blue shadow slopes, so the Winter
		// hills read as sculptural icy drifts instead of isolated flat grey
		// polygons or cracked dry ground.
		vec3 snow_col = mix(
			vec3(0.88, 0.91, 0.96),
			vec3(0.94, 0.96, 0.98),
			clamp(n.y * 0.65 + 0.35 * fbm2(wp.xz * 0.014), 0.0, 1.0)
		);
		albedo = mix(albedo, snow_col, snow);
		albedo = mix(
			albedo,
			vec3(0.14, 0.20, 0.22),
			winter_copse * field_gate * snow_cover * 0.24
		);

		// --- Phase 42B: wind-swept snow drift streaks ----------------------
		// Anisotropic drift field (broad across the wind, tight along it) so the
		// flat white Winter plain reads as sculpted wind-swept snow rather than
		// faceted white. Albedo swings between cool blue-shadowed troughs and
		// bright sunlit crests, band-limited by the pixel footprint.
		if (snow_cover > 0.3) {
			float drift_vis = 1.0 - smoothstep(0.10, 0.45, px * 0.085);
			float drift = mix(
				0.5,
				fbm2(vec2(wp.x * 0.025, wp.z * 0.085) + vec2(4.1, 11.3)),
				drift_vis
			);
			float drift_band = smoothstep(0.34, 0.74, drift);
			vec3 drift_col = mix(
				vec3(0.85, 0.89, 0.94),
				vec3(0.92, 0.94, 0.97),
				drift_band
			);
			albedo = mix(albedo, drift_col, snow * drift_vis * 0.55);
			// Dark ploughed-furrow crests poke through the wind-scoured ridge
			// tops, so Winter hills look sculpted and Nordic, never flat white.
			float scour = smoothstep(0.58, 0.82, drift);
			float furrow_crest = smoothstep(0.66, 0.92, furrow);
			albedo = mix(
				albedo,
				vec3(0.30, 0.31, 0.30),
				scour * furrow_crest * field_gate * snow_cover * drift_vis * 0.18
			);
		}

		// Winter riverbanks: un-snowed low ground goes cold wet dark earth /
		// frosted slate so Summer green strips never survive on the banks.
		float bank_low = (1.0 - smoothstep(1.8, 4.8, wp.y)) * (1.0 - snow);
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
	}

	// --- Phase 44C: drifting cloud shadows over the far countryside ----------
	// Broad cloud shadows retain their blue tint over snow.
	float cloud_sh = smoothstep(0.36, 0.66, fbm2(wp.xz * 0.0045 + vec2(3.1, 7.4)));
	cloud_sh *= smoothstep(15.0, 80.0, cam_dist);
	albedo *= 1.0 - cloud_sh * mix(0.28, 0.08, snow_cover);
	albedo = mix(albedo, albedo * vec3(0.92, 0.96, 1.0), cloud_sh * snow_cover);

	// Build cool aerial perspective across the visible ridges beyond 300 m.
	float aerial = smoothstep(300.0, 980.0, cam_dist);
	// Low valleys gather a little more mist than high exposed hill crests.
	float h_weight = 1.0 - smoothstep(4.0, 48.0, wp.y) * 0.19;
	float aerial_mix = clamp(aerial * h_weight, 0.0, 0.86);
	// Season-matched cool Nordic horizon tones: crisp pale sky-blue Summer
	// ridges, muted grey-blue Autumn, pale icy Winter mist.
	vec3 aerial_summer = vec3(0.40, 0.50, 0.62);
	vec3 aerial_autumn = vec3(0.34, 0.36, 0.40);
	vec3 aerial_winter = vec3(0.74, 0.81, 0.90);
	vec3 aerial_col = mix(aerial_summer, aerial_autumn,
		clamp(autumn_warmth, 0.0, 1.0) * (1.0 - clamp(snow_cover, 0.0, 1.0)));
	aerial_col = mix(aerial_col, aerial_winter, clamp(snow_cover, 0.0, 1.0));
	float mist_strength = max(snow_cover, autumn_warmth);
	albedo = mix(albedo, aerial_col, aerial_mix * mix(0.48, 0.86, mist_strength));
	// A last whisper-thin mist wash on the farthest ridges so they melt fully
	// into the horizon band.
	float far_haze = smoothstep(900.0, 1500.0, cam_dist);
	albedo = mix(albedo, aerial_col, far_haze * mix(0.14, 0.22, mist_strength));
	// Faint in-scattered light so far ridges genuinely dissolve into the mist
	// rather than merely darkening toward it.
	EMISSION = aerial_col * (aerial_mix * 0.10 + far_haze * 0.04)
		* mix(0.30, 1.0, mist_strength);

	ALBEDO = albedo;

	// Phase 42B: apply the band-limited macro crop/meadow relief and hedgerow
	// crown to the shading normal so the golden-hour sun models it.
	n = normalize(n + relief_n);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// Matte landscape PBR: fully rough ground with a faint dielectric sheen.
	// Phase 44C: specular damped hard so flat triangle facets never catch a
	// sharp specular break; far fields and snow stay >= 0.92 roughness.
	ROUGHNESS = 0.94;
	SPECULAR = 0.06;
	METALLIC = 0.0;

	// Slope darkening plus hollow occlusion gives the distant hills rich
	// sculptural relief even when the sun grazes them.
	float slope = 1.0 - clamp(n.y, 0.0, 1.0);
	float hollow_ao = smoothstep(0.35, 0.80, 1.0 - broad) * 0.12;
	float ao = 1.0 - slope * 0.38 - hollow_ao - bank * 0.10;
	AO = clamp(ao, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.30;
}
