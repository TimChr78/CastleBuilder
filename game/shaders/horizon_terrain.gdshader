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
	for (int i = 0; i < 3; i++) {
		sum += amp * value_noise2(p);
		p *= 2.07;
		amp *= 0.5;
	}
	return sum;
}

// Phase 27A: jittered 2D Voronoi field cells. Returns
// x = distance to the nearest feature point, y = straight-edged distance to the
// nearest polygon border (d2 - d1), z = deterministic per-cell ID in [0, 1].
// Because y is a true bisector distance, the borders are exact straight
// hedgerows rather than the curving contour lines a warped grid produces.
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

	// --- Phase 27A: true Voronoi field-parcel patchwork ---------------------
	// Phase 26A's noise-warped grid read as curving topographic contour lines
	// and ovals. It is replaced by a real 2D jittered Voronoi field system: each
	// polygon is one land parcel with its own deterministic ID, so its borders
	// are exact straight-edged hedgerows and ~18% of the parcels are dark
	// woodland copses. The pattern is a broad ~120 m landform, not fine detail,
	// so it is NEVER band-limited by the pixel footprint, and it is gated above
	// wp.y > 4.2 so the wet riverbanks and the plan-view low meadows stay clean.
	float field_gate = smoothstep(4.2, 6.5, wp.y);
	// Phase 29A: elongated medieval strip fields. Isotropic Voronoi cells read
	// as a hexagonal "giraffe / cracked-mud" pattern from the plan view; the
	// coordinates are now anisotropically stretched (long thin parcels) and
	// gently domain-warped so the strip boundaries meander like real historic
	// field systems instead of forming perfect tessellation.
	vec2 field_warp = vec2(
		fbm2(wp.xz * 0.0026 + vec2(3.1, 7.4)),
		fbm2(wp.xz * 0.0026 + vec2(19.7, 2.3))
	) - 0.5;
	vec3 vf = voronoi_fields(wp.xz * vec2(0.0065, 0.024) + field_warp * 0.55);
	float edge_dist = vf.y;
	float cell_id = vf.z;
	// Phase 29A: crisp THIN dark hedgerow lines. The Phase 28A 0.025..0.115
	// band read as a wide blurred grey seam over the parcels, which is what
	// made the fields look like cracked mud; a tight band keeps a readable
	// hedge without smearing the field colours together.
	float hedge = 1.0 - smoothstep(0.012, 0.048, edge_dist);
	// Phase 42B: a wider, organic soft dark-green hedgerow/treeline strip under
	// the crisp hedge line, so the parcels read as hedged Nordic/European
	// countryside instead of flat CAD polygons. A band-limited noise breaks the
	// strip edge so it feathers like real scrubby hedgerows.
	float hedge_noise_vis = 1.0 - smoothstep(0.10, 0.45, px * 0.09);
	float hedge_noise = mix(0.55, fbm2(wp.xz * 0.09 + vec2(13.7, 6.1)), hedge_noise_vis);
	float hedge_soft = 1.0 - smoothstep(0.030, 0.098, edge_dist);
	hedge_soft = smoothstep(0.16, 0.86, hedge_soft * (0.70 + 0.60 * hedge_noise));
	float is_woodland = step(cell_id, 0.22);
	float parcel_var = fract(cell_id * 17.31);
	float slope_rock = smoothstep(0.06, 0.30, 1.0 - n.y);
	float field_open_w = field_gate * (1.0 - slope_rock);
	float field_summer_w = (1.0 - snow_cover) * (1.0 - autumn_warmth);
	float field_autumn_w = autumn_warmth * (1.0 - snow_cover);

	// Phase 28A: four distinct medieval land-use classes per parcel, with real
	// brightness contrast between lush pasture, sunlit hay meadow, damp clover
	// and warm tilled upland, so the Summer countryside reads as genuinely
	// managed farmland rather than two alternating green tints.
	float summer_w = field_summer_w * field_open_w;
	vec3 summer_crop;
	if (parcel_var < 0.28) {
		summer_crop = vec3(0.045, 0.125, 0.034);   // lush emerald pasture
	} else if (parcel_var < 0.56) {
		summer_crop = vec3(0.175, 0.195, 0.064);   // sunlit golden hay meadow
	} else if (parcel_var < 0.80) {
		summer_crop = vec3(0.030, 0.078, 0.026);   // deep dark clover / damp meadow
	} else {
		summer_crop = vec3(0.115, 0.115, 0.048);   // warm fallow upland
	}
	albedo = mix(albedo, summer_crop, summer_w * 0.62);
	albedo = mix(albedo, vec3(0.020, 0.052, 0.016), summer_w * 0.78 * is_woodland);
	// Phase 29A: crisp dark-green hedgerow instead of a wide grey seam.
	albedo = mix(albedo, vec3(0.012, 0.032, 0.009), summer_w * 0.76 * hedge);
	// Phase 42B: soft hedgerow/treeline shoulders flanking the crisp line.
	albedo = mix(albedo, vec3(0.026, 0.058, 0.020), summer_w * 0.34 * hedge_soft);

	// --- Phase 37A: per-field ploughed/mown furrow stripes -------------------
	// Each Voronoi parcel gets its own deterministic orientation so neighbouring
	// fields are worked in different directions, like real medieval strips. The
	// fine stripe is band-limited by the pixel footprint so the plan and hero
	// views never shimmer, and it is suppressed on woodland parcels and mostly
	// buried under Winter snow.
	float px_f = length(fwidth(wp));
	float furrow_fade = 1.0 - smoothstep(0.8, 3.8, px_f);
	float f_ang = cell_id * 6.28318;
	float cs = cos(f_ang);
	float sn = sin(f_ang);
	float furrow_coord = (cs * wp.x - sn * wp.z) * 0.85 + fbm2(wp.xz * 0.03) * 1.4;
	float furrow = 0.5 + 0.5 * sin(furrow_coord);
	albedo *= mix(1.0, 0.88 + 0.22 * furrow, field_open_w * furrow_fade * (1.0 - is_woodland) * (1.0 - snow_cover * 0.65));

	// --- Phase 42B: macro crop/meadow relief -------------------------------
	// Gentle rolling micro-undulation plus the directional per-field furrow
	// slope perturb the shading normal, so hillsides catch golden-hour light
	// with real relief instead of reading as flat single-colour polygons. Both
	// fade out once one relief feature drops below a few pixels, so there is
	// zero moire at distance.
	float relief_fade = 1.0 - smoothstep(1.2, 6.5, px);
	vec2 relief_p = wp.xz * 0.06;
	float u0 = fbm2(relief_p);
	float ux = fbm2(relief_p + vec2(0.04, 0.0));
	float uz = fbm2(relief_p + vec2(0.0, 0.04));
	vec3 relief_slope = vec3(u0 - ux, 0.0, u0 - uz) * 2.6;
	float furrow_slope = cos(furrow_coord) * 0.85
		* field_open_w * furrow_fade * (1.0 - is_woodland)
		* (1.0 - snow_cover * 0.65);
	vec3 furrow_n = vec3(cs, 0.0, -sn) * furrow_slope * 0.045;
	vec3 relief_n = relief_slope * 0.32 * relief_fade + furrow_n;
	// Hedgerow crests crown slightly so the soft strips catch light as raised
	// scrub/treeline rather than a flat painted dark line.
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
	albedo = mix(albedo, albedo * vec3(0.48, 0.60, 0.48), macro_forest * 0.55);
	albedo = mix(albedo, albedo * vec3(1.16, 1.10, 0.82), macro_pasture * 0.40);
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
		float autumn_open_w = field_autumn_w * field_open_w * 0.72;
		vec3 autumn_crop;
		if (parcel_var < 0.26) {
			autumn_crop = vec3(0.28, 0.21, 0.080);     // pale golden wheat stubble
		} else if (parcel_var < 0.52) {
			autumn_crop = vec3(0.036, 0.026, 0.014);   // dark freshly ploughed loam
		} else if (parcel_var < 0.78) {
			autumn_crop = vec3(0.058, 0.132, 0.040);   // lush green fallow pasture
		} else {
			autumn_crop = vec3(0.145, 0.105, 0.042);   // warm russet heath
		}
		autumn_valley = mix(autumn_valley, autumn_crop, autumn_open_w * 0.78);
		autumn_valley = mix(
			autumn_valley,
			vec3(0.055, 0.042, 0.018),
			autumn_open_w * 0.76 * is_woodland
		);
		// Phase 29A: crisp dark hedgerow lines, not wide blurred grey seams.
		autumn_valley = mix(
			autumn_valley,
			vec3(0.022, 0.022, 0.010),
			autumn_open_w * 0.75 * hedge
		);
		// Phase 42B: soft organic hedgerow/treeline shoulders.
		autumn_valley = mix(
			autumn_valley,
			vec3(0.024, 0.050, 0.021),
			autumn_open_w * 0.34 * hedge_soft
		);
		albedo = mix(albedo, autumn_valley, autumn_warmth * 0.84);
	}

	// Winter snow: slope + elevation-driven, so distant hills read as coherent
	// snow-blanketed Nordic ridges with dark steep rock and wooded hollows
	// poking through, never blotchy camouflage patches.
	if (snow_cover > 0.001) {
		float snow_field = fbm2(wp.xz * 0.020 + vec2(11.0, 4.0));
		float snow_up = smoothstep(0.48, 0.84, n.y);
		float snow_alt = smoothstep(0.8, 12.0, wp.y);
		float snow = clamp(
			snow_up * snow_alt * (0.74 + 0.26 * snow_field) * snow_cover,
			0.0, 1.0
		);
		// Phase 19B: break the flat white plateau — dark Nordic pine belts and
		// steep exposed slate ridge slopes poke cleanly through the snow
		// blanket so the Winter distance reads as dramatic snow-covered ridges
		// rather than one continuous white wall.
		snow *= 1.0 - ridge_rock * 0.65;
		// Phase 20B: stronger pine-belt / bare-ridge contrast so Winter reads as
		// unmistakable dark forest belts and exposed slate instead of white wall.
		snow *= mix(1.0, 0.45, max(woodland, macro_forest) * 0.75);
		// Phase 27A: the Voronoi woodland copses carve dark spruce blocks through
		// the snow blanket so the Winter hills carry real landform depth instead
		// of one flat white sheet.
		// Phase 29A: feathered, noise-broken copse mask so Winter woodland blends
		// organically into the snow slopes instead of stamping hard grey polygons.
		float winter_copse = smoothstep(0.42, 0.78, is_woodland * 0.65 + fbm2(wp.xz * 0.018 + vec2(4.2, 8.9)) * 0.55);
		snow *= mix(1.0, 0.60, winter_copse * field_gate);
		// Desaturate the underlying valley albedo before laying snow so no
		// faint green tint bleeds through the Winter distant hills.
		albedo = mix(albedo, vec3(dot(albedo, vec3(0.2126, 0.7152, 0.0722))), snow_cover * 0.75);
		// Phase 28A: coherent snow-on-slopes. Bright sunlit snow on the level
		// ground against crisp Nordic ice-blue shadow slopes, so the Winter
		// hills read as sculptural icy drifts instead of isolated flat grey
		// polygons or cracked dry ground.
		vec3 snow_col = mix(
			vec3(0.56, 0.70, 0.88),
			vec3(0.93, 0.96, 0.99),
			clamp(n.y * 0.65 + 0.35 * fbm2(wp.xz * 0.014), 0.0, 1.0)
		);
		albedo = mix(albedo, snow_col, snow);
		// Phase 28A: unmistakable dark frosted spruce copses and dark snow-dusted
		// hedgerow lines tied to the parcel boundaries, so the Winter landscape
		// reads as real managed Nordic countryside under snow.
		// Phase 29A: the copses use the feathered winter_copse mask (no hard grey
		// polygons) and the hedge line stays subtle under the snow blanket.
		// Phase 34A: soften the distant Winter grey copse bands so they read as
		// gentle frosted spruce drifts instead of flat grey rectangular bands.
		albedo = mix(
			albedo,
			vec3(0.14, 0.20, 0.22),
			winter_copse * field_gate * snow_cover * 0.38
		);
		albedo = mix(
			albedo,
			vec3(0.18, 0.24, 0.30),
			hedge * field_gate * snow_cover * 0.52
		);
		// Phase 42B: hedgerow crests keep a faint soft shoulder under snow too.
		albedo = mix(
			albedo,
			vec3(0.20, 0.27, 0.32),
			hedge_soft * field_gate * snow_cover * 0.20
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
				vec3(0.76, 0.82, 0.90),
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

	// Phase 36A: aerial perspective confined to the far distance only. The old
	// 240 m onset washed the mid-distance Swedish hills into pale beige/khaki
	// "sand dune" tones.
	// Phase 37A: 580..1650 m was still too far out for the far ridges to turn
	// blue, so the fade now opens at 360 m and completes by 1180 m, pulling a
	// unmistakable cool Nordic blue-slate mist over the back ridges.
	float cam_dist = length(CAMERA_POSITION_WORLD - wp);
	float aerial = smoothstep(360.0, 1180.0, cam_dist);
	aerial = pow(aerial, 1.10);
	// Low valleys gather a little more mist than high exposed hill crests.
	float h_weight = 1.0 - smoothstep(4.0, 48.0, wp.y) * 0.32;
	float aerial_mix = clamp(aerial * h_weight, 0.0, 0.82);
	// True linear cool Nordic atmospheric blue-slate (NOT bright beige): Summer
	// blue-slate mist, a cooled slate Autumn variant, bright ice-blue winter
	// morning haze under snow.
	vec3 aerial_summer = vec3(0.18, 0.30, 0.46);
	vec3 aerial_autumn = mix(aerial_summer, vec3(0.24, 0.28, 0.36), autumn_warmth * 0.45);
	vec3 aerial_winter = vec3(0.56, 0.64, 0.74);
	vec3 aerial_col = mix(aerial_autumn, aerial_winter, clamp(snow_cover, 0.0, 1.0));
	// Gentle blend so the mid-distance fields stay fully saturated while the
	// far back ridges melt into cool misty blue.
	albedo = mix(albedo, aerial_col, aerial_mix * 0.68);
	// Phase 42B: slightly stronger cool Nordic blue-slate haze on the farthest
	// ridges (650..1650 m), so the deep Winter distance settles into cold
	// blue-slate air instead of a pale flat white wall.
	float far_haze = smoothstep(650.0, 1650.0, cam_dist);
	vec3 far_slate = mix(
		vec3(0.24, 0.34, 0.50),
		vec3(0.54, 0.62, 0.76),
		clamp(snow_cover, 0.0, 1.0)
	);
	albedo = mix(albedo, far_slate, far_haze * 0.22);
	// Faint in-scattered light so far ridges genuinely dissolve into the mist
	// rather than merely darkening toward it.
	EMISSION = aerial_col * aerial_mix * 0.18 + far_slate * far_haze * 0.05;

	ALBEDO = albedo;

	// Phase 42B: apply the band-limited macro crop/meadow relief and hedgerow
	// crown to the shading normal so the golden-hour sun models it.
	n = normalize(n + relief_n);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// Matte landscape PBR: fully rough ground with a faint dielectric sheen.
	ROUGHNESS = 0.94;
	SPECULAR = 0.20;
	METALLIC = 0.0;

	// Slope darkening plus hollow occlusion gives the distant hills rich
	// sculptural relief even when the sun grazes them.
	float slope = 1.0 - clamp(n.y, 0.0, 1.0);
	float hollow_ao = smoothstep(0.35, 0.80, 1.0 - broad) * 0.12;
	float ao = 1.0 - slope * 0.38 - hollow_ao - bank * 0.10;
	AO = clamp(ao, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.30;
}
