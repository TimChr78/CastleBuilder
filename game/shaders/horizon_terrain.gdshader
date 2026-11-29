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

	// --- Phase 26A: medieval hedged field & woodland patchwork -------------
	// Distant hills past the riverbanks used to read as one uniform sheet in
	// Summer and Autumn and as a flat white wall in Winter. A gently noise-
	// warped parcel grid now gives the upper countryside organic irregular
	// pasture/meadow/woodland blocks with dark hedgerow seams along their
	// edges. This layer is NEVER band-limited by the pixel footprint (it is a
	// broad ~120 m landform pattern, not fine detail) and is gated above
	// wp.y > 3.5 so the wet riverbanks stay clean.
	float field_gate = smoothstep(3.5, 5.2, wp.y);
	vec2 field_warp = vec2((fbm2(wp.xz * 0.004 + vec2(3.1, 9.4)) - 0.5) * 7.5);
	vec2 field_p = wp.xz * 0.0085 + field_warp;
	vec2 field_cell = floor(field_p);
	vec2 field_fract = fract(field_p);
	float field_id = hash12(field_cell);
	// Distance to the nearest parcel boundary, used for the hedgerow lines.
	float field_edge = min(
		min(field_fract.x, 1.0 - field_fract.x),
		min(field_fract.y, 1.0 - field_fract.y)
	);
	// Only some parcel borders are hedged, breaking up the grid regularity.
	float hedgerow = (1.0 - smoothstep(0.0, 0.07, field_edge))
		* smoothstep(0.42, 0.62, hash12(field_cell + vec2(7.7, 2.3)));
	float field_wood = smoothstep(0.70, 0.92, field_id);
	float field_pasture = smoothstep(0.28, 0.62, field_id) * (1.0 - field_wood);

	// Sunlit golden-olive pasture, rich dark meadow and darker distant
	// woodland blocks, all multiplicative so the authored valley palette keeps
	// its identity.
	vec3 parcel_tone = mix(
		vec3(1.12, 1.08, 0.84),
		vec3(0.78, 0.90, 0.72),
		smoothstep(0.30, 0.68, field_id)
	);
	parcel_tone = mix(parcel_tone, vec3(0.52, 0.64, 0.48), field_wood);
	albedo = mix(albedo, albedo * parcel_tone, field_gate * 0.30);
	// Dark-green hedgerow lines along the parcel edges.
	albedo = mix(albedo, albedo * vec3(0.42, 0.52, 0.34), hedgerow * field_gate * 0.55);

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
	float ridge_rock = smoothstep(0.06, 0.30, 1.0 - n.y)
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
		// Phase 26A: drive the autumn patchwork from the hedged field/woodland
		// parcels so the distant hills break up the flat mustard into deep
		// pine-green woodland, burnt russet heath and muted olive pasture.
		autumn_valley = mix(
			autumn_valley,
			vec3(0.06, 0.10, 0.05),
			field_wood * field_gate * 0.82
		);
		autumn_valley = mix(
			autumn_valley,
			vec3(0.19, 0.10, 0.045),
			(1.0 - field_wood) * smoothstep(0.18, 0.40, field_id) * field_gate * 0.55
		);
		autumn_valley = mix(
			autumn_valley,
			vec3(0.13, 0.15, 0.07),
			field_pasture * field_gate * 0.45
		);
		// Hedgerows stay a shade darker than the pasture they divide.
		autumn_valley *= 1.0 - hedgerow * field_gate * 0.35;
		albedo = mix(albedo, autumn_valley, autumn_warmth * 0.84);
	}

	// Winter snow: slope + elevation-driven, so distant hills read as coherent
	// snow-blanketed Nordic ridges with dark steep rock and wooded hollows
	// poking through, never blotchy camouflage patches.
	if (snow_cover > 0.001) {
		float snow_field = fbm2(wp.xz * 0.020 + vec2(11.0, 4.0));
		float snow_up = smoothstep(0.48, 0.84, n.y);
		float snow_alt = smoothstep(1.5, 16.0, wp.y);
		float snow = clamp(
			snow_up * snow_alt * (0.68 + 0.32 * snow_field) * snow_cover,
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
		// Phase 26A: the field/woodland patchwork carves dark conifer blocks
		// through the snow blanket so the Winter hills carry real landform
		// depth instead of one flat white sheet.
		snow *= mix(1.0, 0.55, field_wood * field_gate);
		// Desaturate the underlying valley albedo before laying snow so no
		// faint green tint bleeds through the Winter distant hills.
		albedo = mix(albedo, vec3(dot(albedo, vec3(0.2126, 0.7152, 0.0722))), snow_cover * 0.75);
		// Wind-sculpted blue-grey snow: north/leeward flanks and hollows hold a
		// cooler shadow tone while sunlit crowns lift to a bright white.
		vec3 snow_col = mix(
			vec3(0.72, 0.80, 0.90),
			vec3(0.93, 0.95, 0.98),
			clamp(n.y * 0.7 + 0.3 * fbm2(wp.xz * 0.015), 0.0, 1.0)
		);
		albedo = mix(albedo, snow_col, snow);
		// Dark conifer woodland patches and hedgerows show softly through the
		// snow, wrapping the landform in real 3D relief.
		albedo = mix(albedo, vec3(0.09, 0.13, 0.09), field_wood * field_gate * snow_cover * 0.40);
		albedo = mix(albedo, albedo * vec3(0.55, 0.64, 0.52), hedgerow * field_gate * snow_cover * 0.45);

		// Winter riverbanks: un-snowed low ground goes cold wet dark earth /
		// frosted slate so Summer green strips never survive on the banks.
		float bank_low = (1.0 - smoothstep(2.6, 4.0, wp.y)) * (1.0 - snow);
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

	ALBEDO = albedo;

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
