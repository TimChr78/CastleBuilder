// Keepwright — limestone ashlar masonry.
//
// Grounded painterly realism at golden hour. Rendering contract with keep-gd:
//   UV      : local block-face UV in [0, 1]
//   COLOR   : r = baked sky/hemisphere AO, g = warm/cool tint, b = age, a = jitter seed
//   CUSTOM0 : r = build_index_norm [0,1], g = course_index, b = block width (m),
//             a = block height (m), negative when the block is a roof tile
//
// Bevelled edges and mortar joints are produced procedurally from UV, so ordinary
// 6-10 triangle blocks read as crisp dressed stone without extra geometry.
// The construction front is a single uniform; no per-frame vertex uploads.

shader_type spatial;
// Dollhouse-only variant of masonry.gdshader (M4b). Culling is disabled so the
// cutaway can shade the inside of sliced walls; main.gd swaps chunk materials
// to this one only while cutaway_mode > 0. The visual shading, construction
// front, weathering and winter frost/thatching are identical to the hot-path
// masonry shader.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D grounding_mask : filter_linear, repeat_disable;
uniform vec4 grounding_bounds = vec4(-128.0, -128.0, 256.0, 0.0);

// --- Dollhouse cutaway (M3.1) -----------------------------------------
// 0 = off, 1 = horizontal Y clip, 2 = vertical X clip, 3 = vertical Z clip.
// Every face on the positive side of the plane is discarded, and the exposed
// masonry cross-section is tinted as warm rubble-core stone.
uniform int cutaway_mode = 0;
uniform float cutaway_pos = 100.0;
// Width of the warm cross-section band around the cut plane (metres).
uniform float cutaway_band = 0.16;
uniform vec4 cutaway_core_color : source_color = vec4(0.42, 0.37, 0.31, 1.0);

// --- Limestone palette -------------------------------------------------
uniform vec4 stone_light : source_color = vec4(0.66, 0.61, 0.50, 1.0);
uniform vec4 stone_warm : source_color = vec4(0.57, 0.49, 0.37, 1.0);
uniform vec4 stone_cool : source_color = vec4(0.47, 0.49, 0.48, 1.0);
uniform vec4 mortar_color : source_color = vec4(0.32, 0.30, 0.27, 1.0);
// 0 = limestone ashlar, 1 = Baltic weathered red brick.
uniform int material_palette = 0;
// --- Baltic red brick palette ------------------------------------------
uniform vec4 brick_light : source_color = vec4(0.56, 0.24, 0.17, 1.0);
uniform vec4 brick_warm : source_color = vec4(0.48, 0.20, 0.14, 1.0);
uniform vec4 brick_cool : source_color = vec4(0.42, 0.17, 0.13, 1.0);
// Aged warm lime-sand mortar. The old near-white 0.76 grid drew stark white
// lines between every brick (and read as toy-like brickwork up close); real
// Baltic brick sits in a sandy, ochre-grey lime bed that is barely lighter
// than the brick itself.
uniform vec4 brick_mortar : source_color = vec4(0.54, 0.46, 0.36, 1.0);
// --- Nordic grey-rose granite palette (material_palette == 2) ----------
// Cool weathered Bohus granite ashlar with warm feldspar and dark biotite.
uniform vec4 granite_light : source_color = vec4(0.46, 0.48, 0.50, 1.0);
uniform vec4 granite_warm : source_color = vec4(0.43, 0.43, 0.43, 1.0);
uniform vec4 granite_cool : source_color = vec4(0.37, 0.40, 0.44, 1.0);
uniform vec4 granite_mortar : source_color = vec4(0.20, 0.21, 0.22, 1.0);
uniform float granite_fleck_strength : hint_range(0.0, 1.0) = 0.58;
// Patinated copper-verdigris and warm Nordic red for intact granite roofs.
uniform vec4 copper_patina : source_color = vec4(0.26, 0.50, 0.42, 1.0);
uniform vec4 nordic_roof_red : source_color = vec4(0.36, 0.18, 0.15, 1.0);
// --- Medieval roof slate (shared by both palettes) ---------------------
uniform vec4 slate_light : source_color = vec4(0.18, 0.21, 0.25, 1.0);
uniform vec4 slate_dark : source_color = vec4(0.11, 0.13, 0.16, 1.0);
uniform vec4 sky_fill_color : source_color = vec4(0.46, 0.50, 0.56, 1.0);
uniform vec4 bounce_color : source_color = vec4(0.96, 0.66, 0.36, 1.0);

// Warm key direction used only for the baked-looking bounce term. This is a
// stylised fill, not a real second light; it keeps the wall readable without GI.
uniform vec3 sun_bounce_dir = vec3(-0.45, 0.35, 0.82);

// --- Construction animation -------------------------------------------
// Blocks whose build_index_norm is at or ahead of build_front are collapsed
// below the ground; those just behind the front drop and settle into place.
uniform float build_front : hint_range(0.0, 1.0) = 1.0;
uniform float build_feather : hint_range(0.001, 0.30) = 0.05;
uniform float build_drop_height : hint_range(0.0, 4.0) = 1.2;
// Blocks well ahead of the front are sunk far below the site so they read as
// hidden without alpha tests, keeping the shadow pass cheap and correct.
uniform float build_hide_depth : hint_range(0.0, 1000.0) = 400.0;

// --- Winter frost & wall-top thatching (M3.2) --------------------------
// 0 = summer, 1 = deep winter. On upward-facing masonry this lays a crisp rime
// dusting once the build is finished, or a straw thatch cap while the wall is
// still rising: fresh mortar must be protected from the frost.
uniform float winter_frost : hint_range(0.0, 1.0) = 0.0;

// --- Whole-frame Winter snow (Phase 8A) -------------------------------
// Summer-neutral default. Combined with winter_frost, upward-facing masonry
// (roofs, wall-walks, merlon tops, buttress caps) collects a dense crisp snow
// cap while steep walls keep only a subtle cold rime.
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;

// --- Surface detail (metres) ------------------------------------------
uniform float bevel_width : hint_range(0.0, 0.20) = 0.045;
uniform float bevel_strength : hint_range(0.0, 2.0) = 0.26;
uniform float mortar_width : hint_range(0.0, 0.05) = 0.016;
uniform float grain_scale : hint_range(0.1, 64.0) = 11.0;
uniform float grain_strength : hint_range(0.0, 1.0) = 0.28;
uniform float weathering_strength : hint_range(0.0, 2.0) = 0.80;
uniform float sky_fill_strength : hint_range(0.0, 2.0) = 0.16;
uniform float bounce_strength : hint_range(0.0, 2.0) = 0.12;
// Ground level for the wet/damp course at the foot of the wall (metres).
uniform float wet_base_y : hint_range(-50.0, 100.0) = 0.0;
// Height over which dampness and moss fade out above the base (metres).
uniform float damp_height : hint_range(0.2, 8.0) = 2.8;

// --- LOD shells --------------------------------------------------------
// LOD1/LOD2 are single quads per element face whose UV spans the whole face,
// so the per-block UV pipeline above would paint one giant slab with a dark
// border at every chunk seam. Those LODs instead recompose coursed ashlar in
// world space, which also keeps courses continuous across chunk boundaries.
// 0 = LOD0 full blocks (per-face UV), 1 = LOD1 shell, 2 = LOD2 massing proxy.
instance uniform int lod_level = 0;
// Larger historic courses than LOD0's 450 mm/950 mm brickwork: LOD shells sit
// farther out, so expansive hand-laid granite blocks read better than a fine
// tiled sheet, especially on curved tower drums.
uniform float lod_course_height : hint_range(0.10, 1.00) = 0.58;
uniform float lod_block_width : hint_range(0.20, 2.00) = 1.40;

// --- Loop 16B: hardware-mipmapped ashlar textures ---------------------
// When enabled, clean isotropic triplanar world-space UVs sample 16x
// anisotropic mipmapped stone detail/normal maps. 7.5 m wide x 5.0 m tall
// (massive ~0.83 m courses of 1700s fortress granite) stays 100% stretch-free on straight
// walls AND curved tower drums, with zero screen-door shimmer at distance.
uniform bool use_ashlar_textures = false;
uniform sampler2D ashlar_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D ashlar_detail_tex : repeat_enable, filter_linear_mipmap_anisotropic;

// --- Phase 21B: optional 2K seamless PBR detail maps -------------------
// Disabled by default so an unbound material renders exactly as before. When
// enabled, crisp 2K albedo/normal/roughness maps supply the close-range stone
// and hand-split slate detail while the procedural weathering keeps running on
// top (age, damp base, rain wash, moss skirt, soffit, winter snow).
uniform bool use_pbr_albedo = false;
uniform sampler2D pbr_wall_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pbr_wall_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pbr_wall_roughness : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pbr_roof_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pbr_roof_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pbr_roof_roughness : repeat_enable, filter_linear_mipmap_anisotropic;
uniform float pbr_wall_scale = 0.28;
uniform float pbr_roof_scale = 0.42;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_color;
varying vec4 v_custom;

// --- Cheap procedural noise -------------------------------------------
float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Deterministic per-cell hash used by the LOD shell's virtual stonework.
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);

	float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

	float nx00 = mix(n000, n100, u.x);
	float nx10 = mix(n010, n110, u.x);
	float nx01 = mix(n001, n101, u.x);
	float nx11 = mix(n011, n111, u.x);
	float nxy0 = mix(nx00, nx10, u.y);
	float nxy1 = mix(nx01, nx11, u.y);
	return mix(nxy0, nxy1, u.z);
}

float fbm3(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise3(p);
		p *= 2.03;
		amp *= 0.5;
	}
	return sum;
}

// Phase 15B: two-dimensional value-noise FBM. The Hero-distance rain wash and
// broad stone drift are surface-aligned fields, so a cheap 2D tap is enough
// and keeps the extra cost negligible on 200k-block scenes.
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

// Fine chisel-grain micro-relief. Three octaves are plenty for a normal-only
// perturbation, and the finite-difference gradient is projected back into the
// surface tangent plane so it never tilts the macro normal.
float fbm3_micro(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		sum += amp * value_noise3(p);
		p *= 2.03;
		amp *= 0.5;
	}
	return sum;
}

vec3 stone_micro_normal(vec3 wp, vec3 wn, float footprint) {
	float ms = grain_scale * 1.35;
	float eps = 0.03;
	float h0 = fbm3_micro(wp * ms);
	float hx = fbm3_micro((wp + vec3(eps, 0.0, 0.0)) * ms);
	float hy = fbm3_micro((wp + vec3(0.0, eps, 0.0)) * ms);
	float hz = fbm3_micro((wp + vec3(0.0, 0.0, eps)) * ms);
	vec3 grad = vec3(h0 - hx, h0 - hy, h0 - hz) / eps;
	grad -= wn * dot(grad, wn);
	// Fade to zero once one grain cell drops below half a pixel: no distant moiré.
	float vis = 1.0 - smoothstep(0.18, 0.55, footprint * ms);
	return grad * (0.14 * vis);
}

// --- Phase 38A: shared damp-base and weathering helpers ---------------
// 0 at ~1.8 m above the wet base, 1 at the wall foot. Used by both the
// albedo soak pass and the wet-stone roughness so moisture reads consistently.
float damp_base_factor(vec3 wp) {
	float above = max(wp.y - wet_base_y, 0.0);
	return 1.0 - smoothstep(0.0, 1.8, above);
}

// Coarse +/-0.08 roughness drift. Hand-weathered masonry never carries one
// uniform surface polish: whole patches of wall read smoother or chalkier.
float weather_rough_patch(vec3 wp) {
	return (fbm2(wp.xz * 0.55 + vec2(wp.y * 0.22, 3.7)) - 0.5) * 0.16;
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

vec3 grounded_stone(vec3 albedo, vec3 wp, float wall_facing, inout float contact_ao) {
	float above_base = wp.y - wet_base_y;
	float splash = (1.0 - smoothstep(0.0, 1.1, above_base)) * wall_facing;
	if (above_base < 0.0 || splash <= 0.0 || grounding_bounds.w <= 0.5) {
		return albedo;
	}
	vec3 gmask = sample_grounding_mask(wp.xz);
	float damp = max(gmask.r, gmask.b * 0.78) * splash;
	if (damp <= 0.0) {
		return albedo;
	}
	float moss = smoothstep(0.34, 0.68, fbm2(wp.xz * 2.0 + vec2(wp.y * 1.7, 4.2)));
	contact_ao *= mix(1.0, 0.90, damp);
	return albedo * mix(vec3(1.0), mix(vec3(0.84), vec3(0.74, 0.91, 0.66), moss), damp);
}

// Gentle weathering shared by both LOD pipelines:
//   * damp darkening in the lowest ~2 m, strongest where the wall meets soil;
//   * a cool, faintly mossy cast on north-facing masonry;
//   * a warm fresh-mortar blush just behind the active construction lift.
vec3 weathered_stone(vec3 albedo, vec3 wp, vec3 wn, float fresh_lift, out float contact_ao, float lichen_scale) {
	float above_base = max(wp.y - wet_base_y, 0.0);
	float damp = 1.0 - smoothstep(0.0, damp_height, above_base);
	float north = smoothstep(0.0, 0.75, -wn.z);
	float moss = damp * north;
	float weather = clamp(weathering_strength, 0.0, 2.0);

	// Broad macro stone mottling (~7 m cells). This is the large-scale tonal
	// life that keeps a tower drum from reading as one flat CAD surface even
	// after the per-block tint has been compressed toward the mean.
	float macro = fbm3(wp * 0.14 + vec3(4.1, 2.3, 8.7));
	albedo *= mix(0.88, 1.08, macro);

	// --- World-space organic mineral warmth -----------------------------
	// The per-block checkerboard is replaced by multi-metre mineral patches:
	// warm feldspar/ochre drifts against cool damp slate hollows, each powering
	// only +/-10% natural stone variation. Nothing here is block-sized, so a
	// curved tower drum reads as real weathered granite rather than a tiled
	// sheet of pixels.
	float macro_warm = fbm3(wp * 0.22 + vec3(3.1, 7.4, 1.9));
	float med_var = fbm3(wp * 0.85 + vec3(13.2, 2.7, 9.1));
	float warm_patch = smoothstep(0.30, 0.74, macro_warm * 0.65 + med_var * 0.35);
	albedo = mix(albedo, albedo * vec3(1.10, 1.045, 0.92), warm_patch * 0.30);
	float cool_patch = smoothstep(0.32, 0.76, (1.0 - macro_warm) * 0.60 + med_var * 0.40);
	albedo = mix(albedo, albedo * vec3(0.92, 0.97, 1.08), cool_patch * 0.28);

	// Phase 15B: broad low-frequency warm/cool stone tonal drift (~12 m spans).
	// At Hero distance a long Bohus curtain wall used to flatten into one
	// uniform grey sheet; these gentle ratio tints keep the stone alive.
	// Phase 16B: doubled to a readable macro drift so the long 108 m curtain
	// walls carry rich organic warm/cool weathering at Hero distance.
	// Phase 17B: re-centred on ~11 m cells and lifted to a true ±12% tonal
	// swing, so no long Bohus curtain wall reads as a flat grey sheet from the
	// 108 m Hero camera. Dressed brick and trim pass a reduced lichen_scale, so
	// stone_patina scales these granite tints back and keeps M2 Baltic red
	// brick warm and vibrant instead of washing it out towards cool grey.
	float stone_patina = mix(0.42, 1.0, smoothstep(0.35, 0.95, lichen_scale));
	float stone_drift = fbm3(wp * 0.09 + vec3(2.7, 5.9, 1.3));
	float drift_warm = smoothstep(0.38, 0.72, stone_drift);
	albedo = mix(albedo, albedo * vec3(1.19, 1.10, 0.89), drift_warm * 0.62 * stone_patina);
	float drift_cool = smoothstep(0.38, 0.72, 1.0 - stone_drift);
	albedo = mix(albedo, albedo * vec3(0.83, 0.92, 1.16), drift_cool * 0.60 * stone_patina);

	// --- Phase 41A: true linear-space medieval grime & soot patina -------
	// Phase 40A mixed albedo toward vec3(0.28, 0.26, 0.23). On a linear
	// (Forward+) pipeline that value is a light grey (sRGB ~0.57), i.e.
	// BRIGHTER than red brick (~0.18), so the "grime" pass silently lifted the
	// masonry and was invisible. Grime is now strictly multiplicative: albedo
	// is darkened toward true charcoal-umber soot (0.03, 0.026, 0.022), which
	// can never brighten any palette. Two broad fields (5 m and ~1.9 m cells)
	// weave centuries of uneven soot, dust and rain-beaten patina across every
	// wall. Upward-facing coping and wall-walks are gated out here; they take
	// their own dusty-charcoal patina at the end of the shader.
	float grime_low = fbm3(wp * 0.20 + vec3(4.2, 1.7, 9.1));
	float grime_mid = fbm3(wp * 0.52 + vec3(11.3, 6.4, 2.8));
	float grime_field = clamp(grime_low * 0.62 + grime_mid * 0.38, 0.0, 1.0);
	float grime_mask = smoothstep(0.48, 0.62, grime_field)
		* (1.0 - smoothstep(0.55, 0.88, abs(wn.y)));
	// Clean sun-washed stone and brick stay at 0.0 while grimy pockets reach
	// 0.85..1.0, so the medieval soot reads at Close-up and the 108 m Hero view.
	albedo = mix(albedo, albedo * vec3(0.44, 0.41, 0.37), grime_mask * 0.82 * weather);
	// Deep charcoal-soot pockets ground the grime in centuries of hearth smoke.
	albedo = mix(albedo, vec3(0.025, 0.022, 0.018), smoothstep(0.53, 0.64, grime_mid) * grime_mask * 0.45 * weather);

	// Subtle warm mossy-grass bounce where the wall meets the meadow, so the
	// base feels grounded into the turf instead of floating on it.
	albedo = mix(albedo, albedo * vec3(1.06, 1.02, 0.86), damp * 0.22);

	// Crisp vertical rain streaks carrying dirt down the wall below parapets
	// and copings. The field varies fast in XZ and slowly in Y, so the streaks
	// stay strictly vertical: never horizontal smeared bands.
	// Phase 17B: runoff deepens ~1.5x into dark slate-olive streaks (peaks
	// ~25-29% darker at the default weathering_strength). The Y axis is slowed
	// further so each band runs a full storey height instead of breaking into
	// short dashes, and no fwidth/px fade is applied to the field, so the
	// streaks stay unmistakable at the 108 m Hero camera.
	float streak_field = fbm3(vec3(wp.x * 2.4, wp.y * 0.11, wp.z * 2.4) + 5.0);
	float rain_streaks = smoothstep(0.52, 0.70, streak_field);
	vec3 runoff_tint = vec3(0.55, 0.62, 0.48);
	albedo *= mix(vec3(1.0), runoff_tint, rain_streaks * 0.70 * weather);

	// Phase 15B: additional macro rain-wash on near-vertical Hero curtain
	// walls. Fast in XZ and slow in Y, so the wash runs straight down the
	// face instead of smearing into horizontal bands.
	// Phase 16B: doubled contrast so the vertical wash reads clearly even at
	// 108 m Hero distance. Phase 17B: the wash floor deepens from 0.76 to a
	// slate-olive 0.60-0.70 tint and now tracks weathering_strength, reaching
	// ~24-29% darkening under parapets at the default weather.
	float rain = smoothstep(
		0.45, 0.82, fbm2(vec2((wp.x + wp.z) * 0.42, wp.y * 0.08))
	);
	vec3 wash_tint = vec3(0.64, 0.70, 0.60);
	albedo *= mix(vec3(1.0), wash_tint, rain * (1.0 - abs(wn.y)) * weather);

	// --- Phase 38A: vertical rain/dirt runoff ----------------------------
	// Rainwater sheds off copings, merlons and sills in narrow vertical
	// columns. Fast in XZ and very slow in Y so the stain runs straight down
	// the face; gated to vertical faces so walkway tops never stain. Peaks are
	// only 7-13% darker, so it reads as organic dirt rather than hard stripes.
	float runoff_field = fbm3(vec3(wp.x * 1.4, wp.y * 0.18, wp.z * 1.4) + vec3(9.1, 2.4, 5.7));
	float runoff = smoothstep(0.54, 0.78, runoff_field) * (1.0 - clamp(wn.y, 0.0, 1.0));
	albedo *= 1.0 - runoff * 0.11 * weather;

	// --- Phase 42A: architectural runoff, not parallel bars ---------------
	// Phase 41A ran one fast-XZ / slow-Y field across whole wall faces, so the
	// columns came out slightly parallel and read as painted stripes across
	// blank masonry. A second low-frequency break mask now gates the columns
	// in horizontal AND vertical patches, so runs vary organically in width
	// and length like real water shed from copings and sills. Column frequency
	// is slightly softer (0.95 cycles/m) and peak contrast is dialled back to
	// ~28% with a warm-neutral soot-umber so the streaks stay unmistakable at
	// Close-up without ever striping a long uninterrupted wall face.
	float streak_break = smoothstep(0.42, 0.64, fbm3(wp * 0.28 + vec3(17.3, 4.1, 9.8)));
	float streak_n = fbm3(vec3(wp.x * 0.95, wp.y * 0.15, wp.z * 0.95) + vec3(2.7, 8.3, 4.9));
	float streak = smoothstep(0.49, 0.61, streak_n)
		* streak_break
		* (1.0 - smoothstep(0.55, 0.90, wn.y));
	albedo *= mix(vec3(1.0), vec3(0.46, 0.43, 0.40), streak * 0.72 * weather);

	// Damp dirt band at the foot of the wall, strongest where the wall meets
	// soil. This is the band that stops the base reading like a clean CAD solid.
	// Phase 17B: deepened to ~28% at the default weather so curtain walls and
	// round towers visibly anchor into the Bohus crag and Headland turf from
	// afar without crushing the base to black.
	albedo *= 1.0 - damp * 0.35 * weather;
	// Mossy earth tint over the lowest 2.0 m above the wet base. Applied as a
	// tint ratio over the stone albedo (mossy earth is darker and greener than
	// the granite, never a bright band pasted onto the plinth).
	float ground_band = 1.0 - smoothstep(0.0, 2.0, above_base);
	vec3 mossy_earth = albedo * vec3(0.70, 0.78, 0.64);
	albedo = mix(
		albedo,
		mossy_earth,
		ground_band * damp * 0.48 * weather
	);

	// --- Phase 38A: damp wall-base soak + summer moss ---------------------
	// Water wicks up out of the turf, so the lowest ~1.8 m reads as richer,
	// cooler soaked stone (12-18% darker) rather than a clean CAD footing.
	float soak = damp_base_factor(wp);
	albedo *= 1.0 - soak * 0.15 * weather;
	// Muted olive moss gathers in the crevices of the damp zone through summer
	// and fades out entirely in winter, so the cold stone never glows green.
	float crevice_field = fbm3(wp * 1.9 + vec3(7.7, 3.3, 1.1));
	float crevice = 1.0 - smoothstep(0.0, 0.34, abs(crevice_field - 0.5));
	float summer_moss = soak * crevice * (1.0 - smoothstep(0.05, 0.30, winter_frost));
	albedo = mix(albedo, albedo * vec3(0.82, 0.88, 0.74), summer_moss * 0.22 * weather);

	// --- Phase 41A: rich damp earth-splash & mossy base collar -----------
	// Turf splash and rising damp stain the lowest 0..2.6 m with a ragged
	// world-space edge. The soak is now deep and multiplicative (15-40%
	// darker), so walls visibly grow out of the wet ground. Patchy dark olive
	// moss then clings to the damp collar in summer and dies back once
	// winter_frost rises, so cold stone never glows green.
	float splash_wobble = (fbm3(wp * 0.85 + vec3(6.3, 1.9, 8.7)) - 0.5) * 0.55;
	float splash_above = max(above_base + splash_wobble, 0.0);
	float base_grime = 1.0 - smoothstep(0.0, 2.6, splash_above);
	albedo *= mix(1.0, 0.38, base_grime * 0.85 * weather);
	float moss_patch = smoothstep(0.46, 0.60, fbm3(wp * 0.65 + vec3(7.2, 3.1, 14.5)));
	float collar_moss = base_grime * moss_patch
		* (1.0 - smoothstep(0.05, 0.30, winter_frost));
	// True linear dark olive-moss, not a mid-grey fresnel band: it multiplies
	// into the stone so the collar reads as living growth in the joints.
	albedo = mix(albedo, vec3(0.04, 0.09, 0.022), collar_moss * 0.68 * weather);
	// --- Height-based weathering gradient ------------------------------
	// Centuries-old masonry reads as a vertical gradient: a damp, mossy,
	// near-black base (0.0..2.8 m above the wet base) easing smoothly into
	// subtly sun-bleached, pale-lichen-speckled stone toward the upper wall
	// (above_base > 6.0 m). Without this the wall looks like a freshly
	// extruded slab; with it, every tower drum carries real age.
	float damp_base = 1.0 - smoothstep(0.0, 2.8, above_base);
	albedo = mix(
		albedo,
		albedo * vec3(0.80, 0.845, 0.79),
		damp_base * 0.34 * weather
	);
	// Stronger damp, mossy-dark footing over the lowest 2.8 m so the base sits
	// distinctly darker and greener than the sun-bleached upper wall.
	albedo *= mix(0.66, 1.0, smoothstep(0.0, 2.8, above_base));
	// --- Organic wall-to-ground moss skirt -------------------------------
	// Below ~2.2 m the stone/turf join is broken by a world-space FBM offset so
	// the base of walls and towers creeps into damp dark earth instead of
	// meeting the turf along a harsh straight line.
	float skirt_field = fbm3(wp * 0.65);
	float skirt_above = max(above_base + (skirt_field - 0.5) * 1.30, 0.0);
	float earth_skirt = 1.0 - smoothstep(0.0, 2.2, skirt_above);
	albedo *= mix(0.62, 1.0, 1.0 - earth_skirt);
	// Creeping olive-moss lichen; in winter/frost it dulls to a muted russet-
	// brown so the snowline skirt never glows green against the cold stone.
	vec3 skirt_moss = mix(vec3(0.14, 0.19, 0.09), vec3(0.20, 0.15, 0.09), clamp(max(winter_frost, snow_cover), 0.0, 1.0));
	float skirt_moss_amt = smoothstep(0.40, 0.72, skirt_field) * earth_skirt;
	albedo = mix(albedo, skirt_moss, skirt_moss_amt * 0.42 * weather);
	float bleached = smoothstep(2.0, 6.0, above_base);
	albedo = mix(
		albedo,
		albedo * vec3(1.055, 1.045, 1.020) + vec3(0.020, 0.018, 0.014),
		bleached * 0.55 * weather
	);
	// Subtle sun-bleached stone lift on the tall upper walls above ~6 m.
	albedo *= mix(1.0, 1.06, smoothstep(6.0, 10.0, above_base));
	// Pale lichen gathers on the sunlit upper courses, never a flat pasted
	// band: the FBM field breaks it into organic colonies. Phase 12B:
	// lichen_scale < 1 (brick and dressed trim) turns the old chalky white
	// "bird-dropping" blotches into soft olive-grey moss/soot weathering.
	// Phase 40A: the field frequency now follows lichen_scale, so Baltic brick
	// (0.35) samples a broad ~1.5 m soot/lichen wash instead of the old
	// 1.7 cycles/m field that stippled the keep's upper third with dark
	// high-contrast speckle. Granite keeps its crisp pale lichen colonies.
	float lichen_freq = mix(0.62, 1.7, smoothstep(0.30, 0.90, clamp(lichen_scale, 0.0, 1.0)));
	float lichen_field = fbm3(wp * lichen_freq + vec3(21.3, 6.1, 3.7));
	float pale_lichen = smoothstep(0.52, 0.86, lichen_field) * bleached * weather * lichen_scale;
	vec3 lichen_tone = mix(vec3(0.66, 0.68, 0.60), vec3(0.38, 0.41, 0.33), 1.0 - clamp(lichen_scale, 0.0, 1.0));
	albedo = mix(albedo, lichen_tone, pale_lichen * 0.26);
	// Strong 0.0-2.0 m ground-contact AO band so walls sit with weighty contact
	// shadow on the terrain, not floating above it.
	contact_ao = mix(0.54, 1.0, smoothstep(0.0, 2.0, above_base));
	albedo *= contact_ao;
	// Subtle dirt/moss gathers in the same contact band.
	albedo *= mix(vec3(1.0), vec3(0.84, 0.90, 0.78), (1.0 - contact_ao) * 0.55);

	albedo = mix(
		albedo,
		albedo * vec3(0.86, 0.97, 0.90),
		north * 0.30 * weather
	);
	albedo *= 1.0 - moss * 0.10 * weather;
	albedo = mix(
		albedo,
		albedo * vec3(1.05, 1.01, 0.95) + vec3(0.045, 0.040, 0.030),
		fresh_lift * 0.60
	);
	return albedo;
}


// The authored roughness maps separate porous lime mortar from stone faces.
float wall_pbr_joint(float roughness) {
	return smoothstep(0.88, 0.955, roughness);
}

vec3 wall_relief_tint(float joint, float ledge) {
	return vec3(1.0 - 0.10 * joint)
		+ vec3(0.055, 0.032, 0.012) * ledge * (1.0 - joint);
}

// Preserve at least 44% of the pre-weathered colour after ambient occlusion.
float wall_ao_floor(vec3 weathered, vec3 base) {
	vec3 retention = (weathered + vec3(1e-4)) / (base + vec3(1e-4));
	return 0.44 / max(0.44, min(retention.r, min(retention.g, retention.b)));
}

// Palette selection is shared by LOD0 and the LOD1/LOD2 shells so the Nordic
// granite palette stays consistent at every distance.
vec3 palette_light() {
	if (material_palette == 2) return granite_light.rgb;
	if (material_palette == 1) return brick_light.rgb;
	return stone_light.rgb;
}

vec3 palette_warm() {
	if (material_palette == 2) return granite_warm.rgb;
	if (material_palette == 1) return brick_warm.rgb;
	return stone_warm.rgb;
}

vec3 palette_cool() {
	if (material_palette == 2) return granite_cool.rgb;
	if (material_palette == 1) return brick_cool.rgb;
	return stone_cool.rgb;
}

vec3 palette_mortar() {
	if (material_palette == 2) return granite_mortar.rgb;
	if (material_palette == 1) return brick_mortar.rgb;
	return mortar_color.rgb;
}

// --- Hardware-mipmapped ashlar sampling (Loop 16B) --------------------
// Isotropic triplanar world-space UVs at 10.5 m wide x 7.0 m tall: massive
// authentic 1700s Bohuslän granite ashlar (~1.17 m tall x ~2.9 m wide blocks)
// instead of small modern bricks. The same on-surface scale is used by every
// projection, so straight walls, oblique facets and curved tower drums are
// all 100% stretch-free with no seam, and the anisotropic mip chain kills
// screen-door aliasing at every distance (including grazing rear walls).
const vec2 ASHLAR_TEX_SCALE = vec2(1.0 / 10.5, 1.0 / 7.0);

// --- Phase 12B: triplanar sharpness -------------------------------------
// Exponent 16.0 keeps oblique 45-degree star-bastion facets locked to ONE
// dominant projection. At the old 6.0 the .zy and .xy projections blended
// 50/50 there, ghosting two crossed stone grids into vertical/diagonal
// striping. Straight walls are unaffected (weights stay ~1.0/0.0).
vec3 ashlar_triplanar_weights(vec3 wn) {
	vec3 w = pow(abs(wn), vec3(16.0));
	return w / max(w.x + w.y + w.z, 1e-5);
}

// --- Phase 12B: per-course running-bond randomiser ----------------------
// The ashlar map holds exactly 6 stone courses per 7.0 m tile, so its mortar
// grooves sit at uv.y = k / 6 and the tile repeats every 10.5 m x 7.0 m. That
// fixed running bond is what stamped the visible 45-degree diagonal repeating
// lines across Bohus's 35 m curtain walls.
//
// Shifting U by a hash of the *absolute* course index re-staggers every
// course's vertical joints. A purely horizontal shift can never move a
// horizontal mortar groove, so the shift stays perfectly continuous along the
// course and lands exactly on the texture's own course boundaries: no seams.
// The course index is unbounded world space (not the wrapped tile index), so
// it never repeats and the diagonal band cannot re-form. Gradients are always
// taken from the UNJITTERED UVs and handed to textureGrad, so the mip level
// never jumps at a course boundary (zero mip-seam artifacts).
float ashlar_course_phase(float uv_y) {
	float course_index = floor(uv_y * 6.0);
	return hash21(vec2(course_index, 3.7));
}

vec2 ashlar_course_shift(vec2 uv, float amount) {
	return uv + vec2(ashlar_course_phase(uv.y) * amount, 0.0);
}

// Explicit-gradient taps preserve the old 0.55 (detail) and 0.65 (normal)
// mip bias by scaling the footprint gradients (2^bias). grad_scale is passed
// per projection: vertical walls keep the old 1.46/1.57 taps, while clean
// upward-facing walkway tops use a gentler 1.35 bias so flat coping has zero
// moiré and zero stretching.
vec4 sample_ashlar_detail(vec2 uv, float amount, float grad_scale) {
	vec2 shadow = ashlar_course_shift(uv, amount);
	vec2 ddx = dFdx(uv) * grad_scale;
	vec2 ddy = dFdy(uv) * grad_scale;
	return textureGrad(ashlar_detail_tex, shadow, ddx, ddy);
}

vec3 sample_ashlar_normal(vec2 uv, float amount, float grad_scale) {
	vec2 shadow = ashlar_course_shift(uv, amount);
	vec2 ddx = dFdx(uv) * grad_scale;
	vec2 ddy = dFdy(uv) * grad_scale;
	return textureGrad(ashlar_normal_tex, shadow, ddx, ddy).xyz * 2.0 - 1.0;
}

// uv_scale is the Phase 13B Baltic brick correction: red brick masonry tiles
// the ashlar map 2.35x finer (real 280 mm brick courses), while Bohus granite
// and Welsh sandstone keep their monumental 1.0x dressed blocks. Because the
// scale is baked into the coordinate before dFdx/dFdy is taken, the mip
// gradients are scaled identically: exact mip selection, zero aliasing.
vec4 triplanar_ashlar_detail(vec3 wp, vec3 wn, float uv_scale) {
	vec3 w = ashlar_triplanar_weights(wn);
	// Near-horizontal parapet tops keep the plain tiled flagstone: a phase
	// shift there would read as 1.17 m stripes across the walkway.
	float jitter = 1.0 - smoothstep(0.65, 0.85, abs(wn.y));
	vec4 dx = sample_ashlar_detail(wp.zy * ASHLAR_TEX_SCALE * uv_scale, jitter, 1.46);
	// Upward-facing walkway tops stay cleanly isotropic at 1.0x with a gentle
	// mip bias: no brick rescale, no crosshatch, no stretched flagstones.
	vec4 dy = sample_ashlar_detail(wp.xz * ASHLAR_TEX_SCALE, jitter, 1.35);
	vec4 dz = sample_ashlar_detail(wp.xy * ASHLAR_TEX_SCALE * uv_scale, jitter, 1.46);
	return dx * w.x + dy * w.y + dz * w.z;
}

// Whiteout/UDN triplanar tangent projection. Each projection rebuilds its
// world-space normal from the decoded tangent-space map plus the geometric
// normal, so every stone course and beveled block edge carries real relief.
vec3 triplanar_ashlar_normal(vec3 wp, vec3 wn, float uv_scale) {
	vec3 w = ashlar_triplanar_weights(wn);
	float jitter = 1.0 - smoothstep(0.65, 0.85, abs(wn.y));
	vec3 nx = sample_ashlar_normal(wp.zy * ASHLAR_TEX_SCALE * uv_scale, jitter, 1.46);
	vec3 ny = sample_ashlar_normal(wp.xz * ASHLAR_TEX_SCALE, jitter, 1.35);
	vec3 nz = sample_ashlar_normal(wp.xy * ASHLAR_TEX_SCALE * uv_scale, jitter, 1.46);
	nx = vec3(nx.xy + wn.zy, abs(nx.z) * wn.x);
	ny = vec3(ny.xy + wn.xz, abs(ny.z) * wn.y);
	nz = vec3(nz.xy + wn.xy, abs(nz.z) * wn.z);
	return normalize(nx * w.x + ny * w.y + nz * w.z);
}

// --- Phase 21B: sharp world-space triplanar PBR sampling -----------------
// Exponent 12 keeps oblique star-bastion facets locked to a single projection,
// so the 2K wall maps never ghost two crossed stone grids into diagonal
// striping. Straight walls and curved tower drums are unaffected.
vec3 pbr_tri_weights(vec3 wn) {
	vec3 w = pow(abs(wn), vec3(12.0));
	return w / max(w.x + w.y + w.z, 1e-5);
}

// Palette chroma transfer. The shared 2K wall albedo supplies stone pattern and
// detail; this ratio restores each palette's identity (neutral Bohus granite,
// red Baltic brick, warm Edwardian sandstone) without tinting the relief maps.
vec3 pbr_palette_tint(vec3 pal) {
	float lum = max(dot(pal, vec3(0.299, 0.587, 0.114)), 1e-3);
	return clamp(pal / lum, vec3(0.55), vec3(1.85));
}

// --- Phase 42A: true 2-cell Voronoi stochastic wall detiling -------------
// One seamless wall map repeats every 1.0 / pbr_wall_scale metres (~2.8 m),
// which stamped a readable grid up the 20 m Baltic brick keep face: the same
// row of dark brick clusters came back at every tile boundary. The wall is now
// driven by an organic Voronoi patch field (~3.5 m patches). Each patch samples
// the map under its own rigid transformation; the two nearest cells cross-fade
// only along their shared border, so a pixel is never a permanent 50/50 ghost
// of two taps. V is only ever shifted by exactly half a tile or mirrored, never
// scaled, so every horizontal mortar course stays perfectly level and continues
// straight across patch borders.
vec2 hash22(vec2 p) {
	return vec2(hash21(p), hash21(p + vec2(19.3, 41.7)));
}

vec3 hash32(vec2 p) {
	return vec3(
		hash21(p),
		hash21(p + vec2(37.1, 11.7)),
		hash21(p + vec2(53.9, 71.3))
	);
}

// Per-cell course-preserving UV transform. The two mirror signs are returned so
// the normal map can reflect its tangent-space relief to match the tap.
vec2 detile_uv(vec2 uv, vec2 cell_id, out float flip_x, out float flip_y) {
	vec3 h = hash32(cell_id);
	float u_off = h.x;
	flip_x = (h.y > 0.5) ? -1.0 : 1.0;
	// Half-tile vertical offset plus an optional vertical mirror: both preserve
	// the brick courses exactly (a mirror about the tile mid-line is periodic),
	// they only break the repeating dark-cluster pattern.
	float v_off = (h.z > 0.5) ? 0.5 : 0.0;
	flip_y = (fract(h.x * 13.7 + h.z * 7.3) > 0.5) ? -1.0 : 1.0;
	return vec2(uv.x * flip_x + u_off, uv.y * flip_y + v_off);
}

// Two closest Voronoi cells over the 3x3 neighbourhood of the base cell.
// cell_a is the nearest cell, cell_b the runner-up. blend_w is the weight of
// cell_a: 1.0 deep inside a patch and only 0.5 on the razor-thin border itself,
// so the cross-fade is confined to the narrow d2 - d1 < 0.22 boundary band and
// is symmetric about the border (the near/far labels swap there, and a signed
// ramp would therefore tear the patch exactly on the border line).
void wall_detile_params(vec3 wp, out vec2 cell_a, out vec2 cell_b, out float blend_w) {
	vec2 cell_p = vec2(wp.x + wp.z, wp.y) * 0.28;
	vec2 base = floor(cell_p);
	float d1 = 1e9;
	float d2 = 1e9;
	cell_a = base;
	cell_b = base + vec2(1.0, 0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 cid = base + vec2(float(i), float(j));
			vec2 d = cid + hash22(cid) - cell_p;
			float dist = length(d);
			if (dist < d1) {
				d2 = d1;
				cell_b = cell_a;
				d1 = dist;
				cell_a = cid;
			} else if (dist < d2) {
				d2 = dist;
				cell_b = cid;
			}
		}
	}
	blend_w = 0.5 + 0.5 * smoothstep(0.0, 0.28, abs(d2 - d1));
}

// Phase 47A: the same 2-cell Voronoi field, but over the horizontal plan
// projection (xz) alone. Wall-walks and parapet tops look almost straight down
// the .xz axis, so a single raw tap there stamped the map's repeat into a
// regular checkerboard across every broad horizontal surface. This field is
// independent of the wall field above because xz has no course axis to keep
// level, and it feeds only the .xz plan taps.
void wall_detile_params_xz(vec2 xz, out vec2 cell_a, out vec2 cell_b, out float blend_w) {
	vec2 cell_p = xz * 0.28;
	vec2 base = floor(cell_p);
	float d1 = 1e9;
	float d2 = 1e9;
	cell_a = base;
	cell_b = base + vec2(1.0, 0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 cid = base + vec2(float(i), float(j));
			vec2 d = cid + hash22(cid) - cell_p;
			float dist = length(d);
			if (dist < d1) {
				d2 = d1;
				cell_b = cell_a;
				d1 = dist;
				cell_a = cid;
			} else if (dist < d2) {
				d2 = dist;
				cell_b = cid;
			}
		}
	}
	blend_w = 0.5 + 0.5 * smoothstep(0.0, 0.28, abs(d2 - d1));
}

vec3 pbr_wall_albedo_tri(vec3 wp, vec3 wn) {
	vec3 w = pbr_tri_weights(wn);
	vec2 cell_a;
	vec2 cell_b;
	float blend_w;
	wall_detile_params(wp, cell_a, cell_b, blend_w);
	float ax;
	float ay;
	float bx;
	float by;
	// Vertical projections (.zy and .xy) get Voronoi detiling with explicit
	// continuous derivatives via textureGrad so mipmap selection never spikes
	// at cell swaps. Phase 47A: the plan projection (.xz) gets the same
	// treatment from its own xz Voronoi field, which removes the checkerboard
	// repeat that used to show on broad wall-walks and parapet tops.
	vec2 uvx = wp.zy * pbr_wall_scale;
	vec2 ddx_x = dFdx(uvx);
	vec2 ddy_x = dFdy(uvx);
	vec2 uvx_a = detile_uv(uvx, cell_a, ax, ay);
	vec2 uvx_b = detile_uv(uvx, cell_b, bx, by);
	vec3 cx_a = textureGrad(pbr_wall_albedo, uvx_a, ddx_x * vec2(ax, ay), ddy_x * vec2(ax, ay)).rgb;
	vec3 cx_b = textureGrad(pbr_wall_albedo, uvx_b, ddx_x * vec2(bx, by), ddy_x * vec2(bx, by)).rgb;
	vec3 cx = mix(cx_b, cx_a, blend_w);
	vec2 uvy = wp.xz * pbr_wall_scale;
	vec2 ddx_y = dFdx(uvy);
	vec2 ddy_y = dFdy(uvy);
	vec2 cell_ya;
	vec2 cell_yb;
	float blend_y;
	wall_detile_params_xz(wp.xz, cell_ya, cell_yb, blend_y);
	vec2 uvy_a = detile_uv(uvy, cell_ya, ax, ay);
	vec2 uvy_b = detile_uv(uvy, cell_yb, bx, by);
	vec3 cy_a = textureGrad(pbr_wall_albedo, uvy_a, ddx_y * vec2(ax, ay), ddy_y * vec2(ax, ay)).rgb;
	vec3 cy_b = textureGrad(pbr_wall_albedo, uvy_b, ddx_y * vec2(bx, by), ddy_y * vec2(bx, by)).rgb;
	vec3 cy = mix(cy_b, cy_a, blend_y);
	vec2 uvz = wp.xy * pbr_wall_scale;
	vec2 ddx_z = dFdx(uvz);
	vec2 ddy_z = dFdy(uvz);
	vec2 uvz_a = detile_uv(uvz, cell_a, ax, ay);
	vec2 uvz_b = detile_uv(uvz, cell_b, bx, by);
	vec3 cz_a = textureGrad(pbr_wall_albedo, uvz_a, ddx_z * vec2(ax, ay), ddy_z * vec2(ax, ay)).rgb;
	vec3 cz_b = textureGrad(pbr_wall_albedo, uvz_b, ddx_z * vec2(bx, by), ddy_z * vec2(bx, by)).rgb;
	vec3 cz = mix(cz_b, cz_a, blend_w);
	return cx * w.x + cy * w.y + cz * w.z;
}

// Phase 22A/23A/24A: the shared 2K wall map is a warm orange sandstone.
// Headland (material_palette == 0) is weathered Welsh sandstone/limestone, so
// pull 62% of the chroma out toward its own luminance and lay a cooler
// weathered grey-buff cast over it. Under warm 4200 K golden-hour sun this
// reads as authentic salt-bleached Welsh stone instead of tan/orange cardboard.
vec3 pbr_wall_albedo_for_palette(vec3 wp, vec3 wn) {
	vec3 a = pbr_wall_albedo_tri(wp, wn);
	if (material_palette == 0) {
		// Phase 25A: keep natural weathered warm-grey Welsh limestone/sandstone.
		// A 48% desaturation toward luminance removes the orange-cardboard cast,
		// while the warm neutral (0.90, 0.88, 0.83) tint keeps a living sunlit
		// warmth in the stone so it never flattens to cold grey.
		float lum = dot(a, vec3(0.299, 0.587, 0.114));
		a = mix(a, vec3(lum), 0.48);
		a *= vec3(0.90, 0.88, 0.83);
		// --- Phase 45B: richer per-stone hue variation -------------------
		// Headland's dressed ashlar was still one flat sandstone tone head-on.
		// A gentle stone-course swing between warm ochre, buff and cool
		// weathered grey lets the Headland towers read as authentic multi-tone
		// quarried stone. The field is stretched 2.2x vertically so it follows
		// individual courses instead of broad wall bays.
		float course_hue = fbm3(vec3(wp.x * 0.9, wp.y * 2.2, wp.z * 0.9));
		vec3 sand_ochre = vec3(1.06, 1.01, 0.92);
		vec3 sand_grey = vec3(0.92, 0.95, 0.99);
		a *= mix(sand_grey, sand_ochre, smoothstep(0.34, 0.66, course_hue));
	}
	if (material_palette == 1) {
		// Phase 41A: kill the high-contrast dark flecking on the Baltic keep.
		// The shared wall map carries scattered near-black grains that, tiled
		// 2.35x finer on brick, read as sharp speckle right below the right
		// merlons. Lift only the dark tail (below ~5.5% linear) back toward the
		// brick's own mid tone and compress the remaining contrast, so coursed
		// brick stays legible without salt-and-pepper dotting.
		float lum = dot(a, vec3(0.299, 0.587, 0.114));
		float lifted = max(lum, 0.055);
		a *= lifted / max(lum, 1e-4);
		float lum2 = dot(a, vec3(0.299, 0.587, 0.114));
		a = mix(vec3(lum2), a, 0.82);
		// --- Phase 45B: calmer, earthier historic Baltic brick -----------
		// Opus 5.5: the keep still read as saturated orange-red everywhere.
		// Pull another 24% of the chroma back toward the brick's own luminance
		// and nudge the hue toward a deeper, earthier medieval kiln-fired
		// terracotta-red. The result is calmer and more historic up close
		// without losing the Baltic red identity from the Hero camera.
		float lum3 = dot(a, vec3(0.299, 0.587, 0.114));
		a = mix(vec3(lum3), a, 0.76);
		a *= vec3(0.92, 0.88, 0.84);
		// Scattered burnt dark-clinker headers. The field is stretched 5x in Y
		// so the clinker batches follow whole courses/headers instead of
		// dotting individual bricks like noise.
		float clinker = smoothstep(0.56, 0.68, fbm3(vec3(wp.x * 2.2, wp.y * 5.0, wp.z * 2.2)));
		if (clinker > 0.001) {
			// Charred umber hue, renormalised so a clinker header lands ~22%
			// darker than its neighbours instead of collapsing to black.
			vec3 charred = a * vec3(0.58, 0.50, 0.45);
			charred *= 0.78 / max(dot(vec3(0.58, 0.50, 0.45), vec3(0.299, 0.587, 0.114)), 1e-3);
			a = mix(a, charred, clinker);
		}
	}
	return a;
}

vec3 pbr_wall_normal_tri(vec3 wp, vec3 wn) {
	vec3 w = pbr_tri_weights(wn);
	vec2 cell_a;
	vec2 cell_b;
	float blend_w;
	wall_detile_params(wp, cell_a, cell_b, blend_w);
	float ax;
	float ay;
	float bx;
	float by;
	vec2 uvx = wp.zy * pbr_wall_scale;
	vec2 ddx_x = dFdx(uvx);
	vec2 ddy_x = dFdy(uvx);
	vec2 uvx_a = detile_uv(uvx, cell_a, ax, ay);
	vec2 uvx_b = detile_uv(uvx, cell_b, bx, by);
	vec3 nx_a = textureGrad(pbr_wall_normal, uvx_a, ddx_x * vec2(ax, ay), ddy_x * vec2(ax, ay)).xyz * 2.0 - 1.0;
	vec3 nx_b = textureGrad(pbr_wall_normal, uvx_b, ddx_x * vec2(bx, by), ddy_x * vec2(bx, by)).xyz * 2.0 - 1.0;
	// Mirroring a UV axis reflects only the matching tangent-space X/Y relief
	// component; tangent Z stays outward-facing (+Z) so cross-fading two cells
	// across a Voronoi border never cancels Z to zero.
	nx_a.x *= ax;
	nx_a.y *= ay;
	nx_b.x *= bx;
	nx_b.y *= by;
	vec3 nx = mix(nx_b, nx_a, blend_w);
	// Phase 47A: the plan projection is detiled from its own xz Voronoi field
	// with explicit continuous derivatives. The per-cell UV mirrors reflect only
	// tangent X/Y relief; tangent Z stays outward-facing (+Z) so cross-fading
	// across the xz cell borders never cancels the plan normal's Z to zero.
	vec2 uvy = wp.xz * pbr_wall_scale;
	vec2 ddx_y = dFdx(uvy);
	vec2 ddy_y = dFdy(uvy);
	vec2 cell_ya;
	vec2 cell_yb;
	float blend_y;
	wall_detile_params_xz(wp.xz, cell_ya, cell_yb, blend_y);
	vec2 uvy_a = detile_uv(uvy, cell_ya, ax, ay);
	vec2 uvy_b = detile_uv(uvy, cell_yb, bx, by);
	vec3 ny_a = textureGrad(pbr_wall_normal, uvy_a, ddx_y * vec2(ax, ay), ddy_y * vec2(ax, ay)).xyz * 2.0 - 1.0;
	vec3 ny_b = textureGrad(pbr_wall_normal, uvy_b, ddx_y * vec2(bx, by), ddy_y * vec2(bx, by)).xyz * 2.0 - 1.0;
	ny_a.x *= ax;
	ny_a.y *= ay;
	ny_b.x *= bx;
	ny_b.y *= by;
	vec3 ny = mix(ny_b, ny_a, blend_y);
	vec2 uvz = wp.xy * pbr_wall_scale;
	vec2 ddx_z = dFdx(uvz);
	vec2 ddy_z = dFdy(uvz);
	vec2 uvz_a = detile_uv(uvz, cell_a, ax, ay);
	vec2 uvz_b = detile_uv(uvz, cell_b, bx, by);
	vec3 nz_a = textureGrad(pbr_wall_normal, uvz_a, ddx_z * vec2(ax, ay), ddy_z * vec2(ax, ay)).xyz * 2.0 - 1.0;
	vec3 nz_b = textureGrad(pbr_wall_normal, uvz_b, ddx_z * vec2(bx, by), ddy_z * vec2(bx, by)).xyz * 2.0 - 1.0;
	nz_a.x *= ax;
	nz_a.y *= ay;
	nz_b.x *= bx;
	nz_b.y *= by;
	vec3 nz = mix(nz_b, nz_a, blend_w);
	nx = vec3(nx.xy + wn.zy, abs(nx.z) * wn.x);
	ny = vec3(ny.xy + wn.xz, abs(ny.z) * wn.y);
	nz = vec3(nz.xy + wn.xy, abs(nz.z) * wn.z);
	return normalize(nx * w.x + ny * w.y + nz * w.z);
}

float pbr_wall_rough_tri(vec3 wp, vec3 wn) {
	vec3 w = pbr_tri_weights(wn);
	vec2 cell_a;
	vec2 cell_b;
	float blend_w;
	wall_detile_params(wp, cell_a, cell_b, blend_w);
	float ax;
	float ay;
	float bx;
	float by;
	vec2 uvx = wp.zy * pbr_wall_scale;
	vec2 ddx_x = dFdx(uvx);
	vec2 ddy_x = dFdy(uvx);
	vec2 uvx_a = detile_uv(uvx, cell_a, ax, ay);
	vec2 uvx_b = detile_uv(uvx, cell_b, bx, by);
	float rx_a = textureGrad(pbr_wall_roughness, uvx_a, ddx_x * vec2(ax, ay), ddy_x * vec2(ax, ay)).r;
	float rx_b = textureGrad(pbr_wall_roughness, uvx_b, ddx_x * vec2(bx, by), ddy_x * vec2(bx, by)).r;
	float rx = mix(rx_b, rx_a, blend_w);
	vec2 uvy = wp.xz * pbr_wall_scale;
	vec2 ddx_y = dFdx(uvy);
	vec2 ddy_y = dFdy(uvy);
	vec2 cell_ya;
	vec2 cell_yb;
	float blend_y;
	wall_detile_params_xz(wp.xz, cell_ya, cell_yb, blend_y);
	vec2 uvy_a = detile_uv(uvy, cell_ya, ax, ay);
	vec2 uvy_b = detile_uv(uvy, cell_yb, bx, by);
	float ry_a = textureGrad(pbr_wall_roughness, uvy_a, ddx_y * vec2(ax, ay), ddy_y * vec2(ax, ay)).r;
	float ry_b = textureGrad(pbr_wall_roughness, uvy_b, ddx_y * vec2(bx, by), ddy_y * vec2(bx, by)).r;
	float ry = mix(ry_b, ry_a, blend_y);
	vec2 uvz = wp.xy * pbr_wall_scale;
	vec2 ddx_z = dFdx(uvz);
	vec2 ddy_z = dFdy(uvz);
	vec2 uvz_a = detile_uv(uvz, cell_a, ax, ay);
	vec2 uvz_b = detile_uv(uvz, cell_b, bx, by);
	float rz_a = textureGrad(pbr_wall_roughness, uvz_a, ddx_z * vec2(ax, ay), ddy_z * vec2(ax, ay)).r;
	float rz_b = textureGrad(pbr_wall_roughness, uvz_b, ddx_z * vec2(bx, by), ddy_z * vec2(bx, by)).r;
	float rz = mix(rz_b, rz_a, blend_w);
	return rx * w.x + ry * w.y + rz * w.z;
}

// --- Phase 39A: macro quarry / kiln-batch variation ---------------------
// Even after detiling, one seamless map still shares its broad tonal pattern
// across a whole wall. Two very low-frequency world-space fields split large
// expanses into authentic medieval masonry lifts and kiln batches: a gentle
// +/-14% lightness drift (0.86..1.14) plus a subtle warm/cool cast. Both fields
// are continuous 3D noise, so they introduce no grid, band or seam of their own
// while the Baltic brick keep and Bohus granite bastions break up naturally.
// Phase 42A: the light curve is tightened (0.42..0.60 instead of 0.30..0.70) so
// fbm3 variance actually reaches both ends of the range; the wide ramp left most
// of a 20 m flat wall hovering near the mid tone and did none of the batch
// break-up the tall keep face needs.
vec3 quarry_batch_tint(vec3 wp) {
	float batch_light = smoothstep(0.42, 0.60, fbm3(wp * 0.12));
	float batch_hue = smoothstep(0.42, 0.60, fbm3(wp * 0.29));
	float value = mix(0.86, 1.14, batch_light);
	vec3 hue = mix(vec3(0.96, 0.98, 1.03), vec3(1.04, 1.00, 0.95), batch_hue);
	return hue * value;
}

// Slope-aligned roof frame: u runs horizontally across the pitch and v runs
// straight down it, so overlapping hand-split slate courses stay level on every
// gable and never shear into a world-projected diagonal grid.
void pbr_roof_frame(vec3 wn, out vec3 t_u, out vec3 t_v) {
	vec3 down = vec3(0.0, -1.0, 0.0);
	vec3 slope = down - wn * dot(down, wn);
	if (dot(slope, slope) < 1e-6) {
		slope = vec3(0.0, 0.0, 1.0) - wn * wn.z;
	}
	t_v = normalize(slope);
	vec3 across = cross(t_v, wn);
	if (dot(across, across) < 1e-6) {
		across = vec3(1.0, 0.0, 0.0);
	}
	t_u = normalize(across);
}

vec3 pbr_roof_albedo_slope(vec3 wp, vec3 wn) {
	vec3 t_u;
	vec3 t_v;
	pbr_roof_frame(wn, t_u, t_v);
	vec2 ruv = vec2(dot(wp, t_u), dot(wp, t_v)) * pbr_roof_scale;
	return texture(pbr_roof_albedo, ruv).rgb;
}

vec3 pbr_roof_normal_slope(vec3 wp, vec3 wn) {
	vec3 t_u;
	vec3 t_v;
	pbr_roof_frame(wn, t_u, t_v);
	vec2 ruv = vec2(dot(wp, t_u), dot(wp, t_v)) * pbr_roof_scale;
	vec3 nt = texture(pbr_roof_normal, ruv).xyz * 2.0 - 1.0;
	return normalize(t_u * nt.x + t_v * nt.y + wn * nt.z);
}

float pbr_roof_rough_slope(vec3 wp, vec3 wn) {
	vec3 t_u;
	vec3 t_v;
	pbr_roof_frame(wn, t_u, t_v);
	vec2 ruv = vec2(dot(wp, t_u), dot(wp, t_v)) * pbr_roof_scale;
	return texture(pbr_roof_roughness, ruv).r;
}

// Roof tile colouring. Both classic palettes keep the cool slate tiles;
// Nordic granite (Bohus) gets authentic weathered clay pantiles — muted
// red-ochre and brownish terracotta, never neon orange — so the intact Great
// Hall, Chapel and Kitchen gables sit warmly above the cool granite walls.
vec3 roof_albedo(float tintv, float seedv, float grainv, float patchv, vec3 wp, out float roof_rough) {
	vec3 slate_albedo = mix(slate_dark.rgb, slate_light.rgb, smoothstep(0.12, 0.92, tintv));
	slate_albedo *= 0.88 + (seedv - 0.5) * 0.24;
	slate_albedo *= mix(1.0, 0.82 + 0.36 * grainv, grain_strength * 0.7);
	roof_rough = 0.62;
	if (material_palette == 2) {
		// Deep fired terracotta. These are raw linear values on Forward+, so
		// they render as authentic rich burnt clay (#9a4b33) under ACES rather
		// than the pale pinkish salmon that high sRGB-ish reds turn into.
		vec3 tile_light = vec3(0.28, 0.085, 0.042);
		vec3 tile_dark = vec3(0.16, 0.045, 0.024);
		vec3 clay = mix(tile_dark, tile_light, smoothstep(0.10, 0.90, tintv));
		clay *= 0.90 + (seedv - 0.5) * 0.20;
		// Fine fired-clay grain at a much higher spatial frequency than the
		// ashlar grain, so pantiles read as fired clay rather than painted red panels.
		float tile_grain = fbm3(wp * (grain_scale * 3.4) + vec3(3.0, 7.0, 1.0));
		clay *= mix(1.0, 0.86 + 0.28 * tile_grain, 0.60);
		clay *= mix(1.0, 0.80 + 0.38 * grainv, grain_strength * 0.7);
		// Weathered earthy patches break up uniform red batches.
		clay = mix(clay, vec3(0.26, 0.16, 0.11), smoothstep(0.55, 0.85, patchv) * 0.28);

		// --- Overlapping pantile ribs -----------------------------------
		// Vertical tile channels plus horizontal course-overlap shadows. Both
		// are band-limited with fwidth so a 130 m plan view averages them into
		// flat terracotta instead of shimmering.
		float course_f = wp.y / 0.34;
		float course_frac = fract(course_f);
		float course_px = fwidth(course_f);
		float course_shadow = 1.0 - smoothstep(0.0, 0.085 + course_px * 1.4, course_frac);
		course_shadow *= 1.0 - smoothstep(0.22, 0.55, course_px);
		// The bottom sliver of each tile row sits in the shadow of the tile
		// below it: a dark eave line that gives the courses real 3D relief.
		float eave = 1.0 - smoothstep(0.0, 0.18, course_frac);
		eave *= 1.0 - smoothstep(0.22, 0.55, course_px);

		float channel_f = (wp.x + wp.z * 0.85) / 0.24;
		float channel_px = fwidth(channel_f);
		float channel = 0.5 + 0.5 * sin(channel_f * 6.2831853);
		float rib_vis = 1.0 - smoothstep(0.22, 0.55, channel_px);
		float rib = mix(0.5, channel, rib_vis);
		float trough = (1.0 - rib) * rib_vis;

		// Sun-baked terracotta crowns, darker crevice lows and a faint olive
		// lichen patina gathering in the shaded channels.
		clay = mix(clay, clay * vec3(1.12, 1.05, 0.95), rib * 0.30 * rib_vis);
		clay = mix(clay, clay * vec3(0.72, 0.70, 0.72), trough * 0.55);
		clay *= 1.0 - course_shadow * 0.68;
		clay *= 1.0 - eave * 0.20;
		clay = mix(clay, vec3(0.30, 0.33, 0.22), trough * 0.14 * smoothstep(0.35, 0.85, patchv));

		// Slightly less flat than raw clay: ridge crowns catch a little sheen.
		roof_rough = mix(0.76, 0.62, clamp(rib * rib_vis, 0.0, 1.0) * 0.75);
		slate_albedo = clay;
	}
	return slate_albedo;
}

void vertex() {
	// Chunk meshes arrive in world space and instances stay at the identity
	// transform, so VERTEX is already in world coordinates here.

	// GPU construction front. block_index is normalised across the whole build.
	float block_index = CUSTOM0.r;
	float reveal = smoothstep(block_index - build_feather, block_index, build_front);
	float drop = 1.0 - reveal;

	// Collapse straight down, with a tiny settle sway as the block lands.
	// The sharp power term sinks not-yet-built blocks far below the terrain.
	float sink = pow(drop, 16.0) * build_hide_depth;
	VERTEX.y -= drop * drop * build_drop_height + sink;
	VERTEX.x += sin(reveal * 3.14159265) * 0.02 * drop;

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_NORMAL_MATRIX * NORMAL));
	v_color = COLOR;
	v_custom = CUSTOM0;
}

void fragment() {
	// --- Dollhouse cutaway clip ---------------------------------------
	// Discard everything on the positive side of the active plane. Back faces
	// survive (cull_disabled) so the cut exposes interior masonry instead of a
	// hollow shell.
	if (cutaway_mode == 1 && v_world_pos.y > cutaway_pos) {
		discard;
	}
	if (cutaway_mode == 2 && v_world_pos.x > cutaway_pos) {
		discard;
	}
	if (cutaway_mode == 3 && v_world_pos.z > cutaway_pos) {
		discard;
	}

	// Narrow warm band of freshly laid mortar just behind the active lift.
	// Disabled as soon as the build finishes so the completed wall reads calm.
	float block_index = v_custom.r;
	float fresh_lift = 0.0;
	if (build_front < 0.995) {
		float behind = build_front - block_index;
		fresh_lift = (1.0 - smoothstep(0.0, 0.08, behind)) * step(0.0, behind);
	}

	// Phase 15B/20B: fractional coverage of the matte flagstone-paved wall-walk.
	// Set inside each LOD branch below for every stone palette; roofs opt out
	// because they carry their own tile detail.
	float walk_pave = 0.0;

	if (lod_level >= 1) {
		// --- World-space coursed ashlar for simplified LOD shells ---------
		vec3 wp = v_world_pos;
		vec3 wn = normalize(v_world_normal);
		float cam_dist = length(wp - CAMERA_POSITION_WORLD);
		float normal_dist_fade = 1.0 - smoothstep(26.0, 58.0, cam_dist);
		float grain_dist_fade = 1.0 - smoothstep(35.0, 75.0, cam_dist);
		// LOD shells keep the roof-tile flag in CUSTOM0.a.
		bool is_roof = v_custom.a < 0.0;
		// Phase 20B: every stone palette paves its wall-walks; roofs keep tiles.
		if (!is_roof) {
			walk_pave = smoothstep(0.72, 0.84, wn.y);
		}
		// Phase 25A: when the crisp 1024x1024 PBR set is active, the old
		// low-res procedural ashlar normal/detail must not stamp a second,
		// 1.5 m block grid over it: let the PBR maps own 100% of the coursing.
		bool ashlar_surface = use_ashlar_textures && !is_roof && !use_pbr_albedo;
		// Phase 13B: LOD shells cannot resolve per-block dressed trim, so the
		// whole Baltic brick palette gets the finer 2.35x ashlar tiling. Granite
		// and sandstone shells stay at their monumental 1.0x block scale.
		float ashlar_uv_scale = material_palette == 1 ? 2.35 : 1.0;

		float grain = fbm3(wp * grain_scale);
		float patches = fbm3(wp * (grain_scale * 0.17) + vec3(7.1, 3.7, 11.3));
		float streak_field = fbm3(vec3(wp.x * 1.8, wp.y * 0.22, wp.z * 1.8) + 5.0);
		float age = clamp(v_color.b, 0.0, 1.0);
		float streaks = smoothstep(0.48, 0.86, streak_field) * (0.35 + age * 0.65);

		// Pick the horizontal running axis per pixel. Both vertical projections
		// share the same world-Y row phase, so courses stay level across the
		// blend on oblique tower facets; near-horizontal caps switch to a plan
		// projection so they read as flagstones rather than stripes.
		float along_x = step(abs(wn.z), abs(wn.x));
		float horiz = smoothstep(0.55, 0.95, abs(wn.y));
		float u_m = mix(mix(wp.x, wp.z, along_x), wp.x, horiz);
		float v_m = mix(wp.y, wp.z, horiz);

		// Running bond: alternating courses shift by half a block.
		float row_f = v_m / lod_course_height;
		float row = floor(row_f);
		// Per-row stone-length jitter: hand-laid granite courses are never a
		// uniform tiled sheet, so each course stretches or shrinks its nominal
		// block width by up to ±18%.
		float row_width = lod_block_width * (0.82 + 0.36 * hash21(vec2(row, 13.7)));
		float col_f = u_m / row_width + mod(row, 2.0) * 0.5;
		float col = floor(col_f);
		vec2 cfrac = vec2(fract(col_f), fract(row_f));
		vec2 cell = vec2(col, row);

		float edge_m = min(
			min(cfrac.x, 1.0 - cfrac.x) * row_width,
			min(cfrac.y, 1.0 - cfrac.y) * lod_course_height
		);

		// Metres covered by one pixel along the coursing axes. Everything below
		// fades detail once joints/bevels fall below a pixel, so far LOD2 shells
		// soften into warm limestone instead of moiré-shimmering.
		float aa_m = max(
			fwidth(col_f) * row_width, fwidth(row_f) * lod_course_height
		);
		aa_m = max(aa_m, 1e-4);

		float joint_visible = 1.0 - smoothstep(0.45, 1.45, aa_m / max(mortar_width, 1e-5));
		float mortar = 1.0 - smoothstep(
			mortar_width * 0.5, mortar_width * 0.5 + aa_m * 0.75, edge_m
		);
		mortar *= joint_visible;
		// Camera-distance mortar fade: joints stay crisp on close towers and
		// dissolve into cohesive weathered stone at hero distance, killing the
		// mid-distance screen-door shimmer.
		mortar *= 1.0 - smoothstep(26.0, 58.0, length(wp - CAMERA_POSITION_WORLD));
		// When mipmapped textures are active the texture's G channel carries
		// the recessed mortar joint, so retire the procedural un-mipmapped
		// joint entirely (no double darkening, no screen-door dots).
		if (use_ashlar_textures) {
			mortar = 0.0;
		}

		float bevel_visible = 1.0 - smoothstep(0.5, 1.5, aa_m / max(bevel_width, 1e-5));
		float bevel = 1.0 - smoothstep(0.0, max(bevel_width, aa_m), edge_m);
		bevel *= bevel_visible;
		// Smoothly retire the bevel relief between 18 m and 45 m. Curved tower
		// drums were reading as a low-res pixel checkerboard because every
		// shell cell carried a strong bevel normal; at medium distance the drum
		// should read as smooth dressed cylindrical masonry instead.
		bevel *= 1.0 - smoothstep(18.0, 45.0, length(wp - CAMERA_POSITION_WORLD));
		if (use_ashlar_textures) {
			bevel = 0.0;
		}

		// Bevel tangent frame follows the same projection as the coursing.
		vec3 axis_u = mix(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), along_x);
		axis_u = mix(axis_u, vec3(1.0, 0.0, 0.0), horiz);
		vec3 axis_v = mix(vec3(0.0, 0.0, 1.0), vec3(0.0, 1.0, 0.0), along_x);
		axis_v = mix(axis_v, vec3(0.0, 0.0, 1.0), horiz);
		vec2 bdir = cfrac * 2.0 - 1.0;
		vec3 bevel_world = axis_u * bdir.x + axis_v * bdir.y;
		// NORMAL is view space in the fragment stage; rotate the world-space
		// bevel direction into it. LOD0's derivative tangent frame does the
		// same job implicitly, but shells have no per-block UVs to derive from.
		vec3 bevel_view = (VIEW_MATRIX * vec4(bevel_world, 0.0)).xyz;
		NORMAL = normalize(NORMAL + bevel_view * bevel * bevel_strength);
		float joint_relief = mortar;
		float ledge_relief = 0.0;
		float wall_roughness = 0.5;
		if (ashlar_surface) {
			// Real mipmapped course/bevel relief on vertical walls; upward
			// parapet tops read as clean dressed flagstone with zero crosshatch.
			// Phase 14B: Baltic brick (LOD shells cannot resolve dressed trim)
			// drops 30% of the relief so hand-laid brick never reads
			// over-embossed with deep uniform joints.
			float brick_relief = material_palette == 1 ? -0.38 : -0.66;
			float ashlar_n = abs(wn.y) > 0.7 ? -0.30 : brick_relief;
			vec3 n_tex_w = triplanar_ashlar_normal(wp, wn, ashlar_uv_scale);
			vec3 n_tex_t = n_tex_w - wn * dot(n_tex_w, wn);
			ledge_relief = -n_tex_t.y;
			NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(n_tex_t, 0.0)).xyz * ashlar_n * normal_dist_fade);
		} else {
			// Phase 41A: brick keeps a calmer relief footprint (0.5x) so the
			// keep's upper courses never read as crusty pitted speckle.
			float micro_amp = material_palette == 1 ? 0.5 : 1.0;
			vec3 micro = stone_micro_normal(wp, wn, aa_m) * micro_amp;
			NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(micro, 0.0)).xyz);
		}

		// Phase 21B: crisp 2K PBR relief. The sharp triplanar wall map keeps
		// battered towers and oblique bastion facets free of projection ghosting;
		// the roof map is projected in the slope-aligned shingle frame so every
		// hand-split course runs level on all four pitches.
		if (use_pbr_albedo) {
			if (is_roof) {
				vec3 pn = pbr_roof_normal_slope(wp, wn);
				vec3 pt = pn - wn * dot(pn, wn);
				NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(pt, 0.0)).xyz * 0.88 * normal_dist_fade);
			} else if (walk_pave < 0.5) {
				vec3 pn = pbr_wall_normal_tri(wp, wn);
				vec3 pt = pn - wn * dot(pn, wn);
				// Phase 33A: Baltic red brick keeps its crisp coursed mortar
				// relief but the normal strength is scaled back so the close-up
				// wall stops reading as crusty, pitted grain.
				float brick_normal_scale = material_palette == 1 ? 0.72 : 1.0;
				float relief_gain = mix(1.35, 1.0, smoothstep(0.55, 0.85, abs(wn.y)));
				NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(pt, 0.0)).xyz * 0.78 * brick_normal_scale * relief_gain * normal_dist_fade);
				ledge_relief = pt.y;
				wall_roughness = pbr_wall_rough_tri(wp, wn);
				joint_relief = wall_pbr_joint(wall_roughness);
			}
		}

		// Per-virtual-stone tint and brightness, compressed hard toward the
		// mean so a curved tower drum never reads as a checkerboard. Organic
		// variety now comes from the world-space mineral patches below.
		float h_tint = hash21(cell);
		float h_bright = hash21(cell + vec2(31.7, 7.3));
		float far_soft = smoothstep(0.12, 0.50, aa_m);
		float bright_amp = 0.025;
		float course_amp = 0.03;
		float cell_tint = mix(mix(0.10, 0.95, h_tint), 0.52, far_soft);
		cell_tint = mix(0.5, cell_tint, 0.12);
		float cell_bright = mix(1.0 + (h_bright - 0.5) * bright_amp, 1.0, far_soft);
		float course_var = 1.0 + (hash21(vec2(row, 7.0)) - 0.5) * course_amp;
		float view_dist = length(wp - CAMERA_POSITION_WORLD);
		// Phase 12B: beyond 35..80 m the per-virtual-block tint/seed variation
		// dissolves into broad world-space mottling, so a distant curtain wall
		// reads as organic weathered stone instead of repeating running-bond
		// bands. Close towers keep their crisp dressed ashlar.
		float far_organic = smoothstep(35.0, 80.0, view_dist);
		cell_tint = mix(cell_tint, 0.5, far_organic);
		float granite_mean_blend = (material_palette == 2)
			? smoothstep(40.0, 120.0, view_dist) * 0.85
			: 0.0;

		// Sub-pixel grain would alias on distant shells; fade it to its mean.
		float grain_mix = mix(0.5, grain, 1.0 - smoothstep(0.05, 0.18, aa_m));

		vec3 pal_light = palette_light();
		vec3 pal_warm = palette_warm();
		vec3 pal_cool = palette_cool();
		vec3 pal_mortar = palette_mortar();

		vec3 stone = mix(pal_cool, pal_warm, smoothstep(0.12, 0.92, cell_tint));
		stone = mix(pal_light, stone, 0.55);
		stone *= cell_bright * course_var;
		if (material_palette == 1) {
			// Baltic brick: per-brick fired hue drift. Sun-baked ochre/terracotta
			// bricks against dark clinker bricks, so the wall never reads as one
			// flat toy red (or, on the trim pass, as flat pale grey blocks).
			float brick_hue = h_tint;
			stone = mix(stone, stone * vec3(1.14, 1.03, 0.86), smoothstep(0.55, 0.95, brick_hue) * 0.45);
			stone = mix(stone, stone * vec3(0.86, 0.93, 1.03), smoothstep(0.55, 0.95, 1.0 - brick_hue) * 0.35);
		}
		// With mipmapped ashlar textures active the detail map already carries
		// mineral grain; halve the procedural grain so the two never double up
		// into a fine dotted/flickery pattern on close towers and window
		// surrounds.
		float grain_amp = use_ashlar_textures ? grain_strength * 0.5 : grain_strength;
		stone *= mix(1.0, 0.78 + 0.42 * grain_mix, grain_amp * grain_dist_fade * (material_palette == 1 ? 0.45 : 1.0));
		stone *= mix(vec3(1.0), vec3(0.86, 0.90, 0.80), age * 0.55);
		if (material_palette == 2 && !ashlar_surface) {
			// Slightly stronger granite mineral flecks: quartz highlights and
			// dark biotite specks break up the ashlar at close range. Parapet
			// coping top faces are damped so they do not look gritty next to
			// the wall faces they cap.
			float fleck = fbm3(wp * (grain_scale * 3.1) + vec3(19.0, 7.0, 2.0));
			float bright_spot = smoothstep(0.58, 0.76, fleck);
			float dark_spot = smoothstep(0.30, 0.46, fleck) * (1.0 - bright_spot);
			float fleck_amp = granite_fleck_strength * mix(1.0, 0.45, step(0.7, wn.y));
			stone = mix(stone, granite_light.rgb * 1.10, bright_spot * fleck_amp * 0.55);
			stone = mix(stone, granite_cool.rgb * 0.78, dark_spot * fleck_amp * 0.50);
		}

		vec3 granite_mean = mix(pal_light, mix(pal_warm, pal_cool, 0.5), 0.5);
		stone = mix(stone, granite_mean, granite_mean_blend);
		// Broad organic world-space mottling replaces the block variation at
		// distance (~7 m cells at fbm3(wp * 0.14)): weathered granite, not tiles.
		if (far_organic > 0.001) {
			float organic = fbm3(wp * 0.14 + vec3(11.3, 5.1, 2.7));
			stone = mix(stone, stone * mix(0.80, 1.18, organic), far_organic * 0.60);
		}

		vec3 joint = pal_mortar * (0.85 + 0.30 * patches);
		// LOD shells keep the roof-tile flag in CUSTOM0.a. Roofs take the exact
		// same roof_albedo() path as LOD0 so the weathered clay pantiles stay
		// unmistakably red from a 120 m bird's-eye plan view.
		vec3 albedo;
		float roof_rough = 0.62;
		if (is_roof) {
			albedo = roof_albedo(cell_tint, hash21(cell + vec2(11.9, 5.3)), grain_mix, patches, wp, roof_rough);
		} else {
			// Aged lime-sand brick mortar instead of a stark white grid.
			float mortar_amt = material_palette == 1 ? 0.62 : 0.78;
			albedo = mix(stone, joint, mortar * mortar_amt);
		}
		if (ashlar_surface) {
			// Mipmapped stone detail: G = mortar/crevice (vertical walls only so
			// parapet tops stay clean flagstone), B = per-block variation (+/-12%),
			// A = subtle mineral grain (damped so blocks never read like fabric).
			vec4 d = triplanar_ashlar_detail(wp, wn, ashlar_uv_scale);
			float wall_mask = 1.0 - smoothstep(0.65, 0.85, abs(wn.y));
			// Fade mortar contrast with camera distance so hero-distance curtain
			// walls read as smooth, cohesive weathered stone with zero moiré.
			// Gentler mip bias above plus this tighter fade: distant curtain
			// walls and towers carry zero stipple/moire while staying sharp up close.
			float mortar_dist_fade = 1.0 - smoothstep(20.0, 52.0, cam_dist);
			joint_relief = 1.0 - d.g;
			// Phase 14B: soften the deepest Baltic brick crevice darkening
			// (~28% at d.g = 0) so joints read as sandy lime bedding, not
			// harsh black grooves.
			float brick_crevice = material_palette == 1 ? mix(0.78, 1.0, d.g) : 1.0;
			albedo = mix(albedo, palette_mortar() * (0.88 + 0.24 * d.b), (1.0 - d.g) * mortar_dist_fade * 0.58 * wall_mask * brick_crevice);
			albedo *= 1.0 + (d.b - 0.5) * 0.24 * mix(0.35, 1.0, wall_mask);
			albedo *= 0.90 + 0.16 * d.a;
			albedo *= mix(0.84, 1.04, patches);
		}
		// Phase 21B: hand the crisp 2K albedo into the pipeline just before the
		// weathering pass, so macro drift, rain wash, damp base, moss skirt and
		// per-block tonal drift still run over every PBR-textured surface.
		if (use_pbr_albedo) {
			if (is_roof) {
				// Bohus gables keep their warm terracotta cast over the shingle
				// map; Baltic and Edwardian roofs keep natural blue-grey slate.
				vec3 roof_tint = material_palette == 2 ? vec3(1.18, 0.74, 0.55) : vec3(0.60, 0.72, 0.90);
				vec3 roof_tex = pbr_roof_albedo_slope(wp, wn) * roof_tint;
				// Phase 22A: broad organic roof patch variation plus damp mossy
				// crevice darkening, so hand-split slate and terracotta read as
				// richly aged instead of one uniform tiled sheet.
				roof_tex *= 0.84 + 0.30 * fbm3(wp * 0.28);
				albedo = mix(albedo, roof_tex, 0.86);
				albedo = mix(
					albedo, vec3(0.10, 0.15, 0.07),
					smoothstep(0.62, 0.84, fbm3(wp * 0.65)) * 0.32
				);
			} else if (walk_pave < 0.5) {
				albedo = mix(albedo, pbr_wall_albedo_for_palette(wp, wn) * mix(vec3(1.0), pbr_palette_tint(pal_light), 0.20), 0.84);
			}
		}
		// Phase 39A: whole wall bays become distinct quarry lifts / kiln
		// batches, so no tiled tonal grid survives on large flat faces.
		if (use_pbr_albedo && !is_roof && walk_pave < 0.5) {
			albedo *= quarry_batch_tint(wp);
		}
		float contact_ao = 1.0;
		// Brick and dressed trim keep soft olive moss/soot weathering instead
		// of chalky white lichen blotches.
		float lichen_amt = material_palette == 1 ? 0.35 : 1.0;
		bool wall_surface = !is_roof && walk_pave < 0.5;
		float wall_facing = 1.0 - smoothstep(0.55, 0.85, abs(wn.y));
		float wall_detail = wall_facing * normal_dist_fade;
		if (wall_surface) {
			float upper_ledge = smoothstep(0.06, 0.32, ledge_relief);
			albedo *= wall_relief_tint(joint_relief * wall_detail, upper_ledge * wall_detail);
		}
		vec3 pre_weather_albedo = albedo;
		albedo = weathered_stone(albedo, wp, wn, fresh_lift, contact_ao, lichen_amt);
		if (wall_surface) {
			albedo = grounded_stone(albedo, wp, wall_facing, contact_ao);
			albedo = max(albedo, pre_weather_albedo * 0.44);
		}
		float roof_dust = 0.0;
		if (is_roof) {
			// --- Phase 42A: course-hugging roof moss & soft soot ----------
			// Phase 41A sampled fbm3(wp * 0.55): ~1.8 m blotches that read as
			// camouflage patches competing with the slate courses. Fine
			// multi-scale moss now clings in small pockets along the laps and
			// lower eaves, so every slate tile stays crisp and legible in the
			// Keep Close-up. Soot stays a soft broad wash, never a hard mask.
			float soot = smoothstep(0.46, 0.60, fbm3(wp * 0.24 + vec3(5.3, 2.1, 8.9)));
			albedo *= mix(1.0, 0.58, soot * 0.65);
			float eave_damp = 1.0 - smoothstep(0.0, 6.0, max(wp.y - wet_base_y, 0.0));
			float moss_fine = fbm3(wp * 1.95 + vec3(13.1, 4.7, 2.3)) * 0.65
				+ fbm3(wp * 4.4 + vec3(5.2, 9.1, 1.7)) * 0.35;
			// Eave/lower-slope wetness gates the growth and a subtle shade bias
			// favours the shaded laps, so moss never blankets the sunlit field.
			float lichen_patch = smoothstep(0.50, 0.62, moss_fine)
				* mix(0.45, 1.0, eave_damp)
				* (1.0 - smoothstep(0.55, 0.95, wn.y) * 0.35);
			lichen_patch *= 1.0 - smoothstep(0.05, 0.30, winter_frost);
			albedo = mix(albedo, vec3(0.11, 0.14, 0.045), lichen_patch * 0.58);
			roof_dust = clamp(soot * 0.7 + lichen_patch, 0.0, 1.0);
		}

		// --- Softened 90-degree architectural corners (edge wear) ---------
		// Screen-space normal curvature peaks on sharp arrises (merlons,
		// parapets, keeps, buttresses). Lift and slightly polish them so every
		// right-angle corner reads as centuries of worn stone, not a CAD edge.
		// Phase 26A: with the crisp PBR Welsh sandstone active on Headland the
		// derivative-driven corner wear can stamp a staggered quoin-like seam
		// down a curved drum tower, so attenuate it to a quarter there. The
		// curved drum then wraps in continuous stone with no vertical stripe.
		float corner_wear_atten = (use_pbr_albedo && material_palette == 0) ? 0.25 : 1.0;
		float corner_wear = clamp(length(fwidth(wn)) * 1.15, 0.0, 1.0) * (1.0 - smoothstep(18.0, 48.0, cam_dist)) * corner_wear_atten;
		albedo = mix(albedo, albedo * vec3(1.12, 1.10, 1.06), corner_wear * 0.42);

		ALBEDO = albedo;
		ROUGHNESS = clamp(
			0.58 + 0.16 * grain_mix + 0.18 * mortar + 0.12 * age
			- streaks * 0.10 * weathering_strength,
			0.0, 1.0
		);
		if (is_roof) {
			ROUGHNESS = clamp(roof_rough, 0.0, 1.0);
		}
		// Phase 21B: real PBR roughness so every slate shingle and stone face
		// carries its own golden-hour specular response.
		if (use_pbr_albedo) {
			if (is_roof) {
				ROUGHNESS = mix(ROUGHNESS, pbr_roof_rough_slope(wp, wn), 0.90);
			} else if (walk_pave < 0.5) {
				ROUGHNESS = mix(ROUGHNESS, wall_roughness, 0.85);
			}
		}
		// Phase 41A: sooty and lichen-crusted slate is chalkier underfoot, so
		// aged patches pick up +0.08 roughness on top of the shingle map.
		if (is_roof) {
			ROUGHNESS = clamp(ROUGHNESS + roof_dust * 0.08, 0.0, 1.0);
		}
		ROUGHNESS = mix(ROUGHNESS, 0.56, corner_wear * 0.35);
		// Phase 38A: coarse hand-weathered roughness patches (+/-0.08) plus a
		// slightly smoother, moisture-darkened skin at the damp wall foot.
		ROUGHNESS = clamp(ROUGHNESS + weather_rough_patch(wp), 0.0, 1.0);
		float base_wet = damp_base_factor(wp) * (1.0 - smoothstep(0.55, 0.85, wn.y));
		ROUGHNESS = mix(ROUGHNESS, 0.62, base_wet * 0.45);
		if (wall_surface) {
			float face_roughness = mix(0.76, 0.84, clamp((ROUGHNESS - 0.66) / 0.27, 0.0, 1.0));
			float joint_roughness = mix(0.92, 0.85, base_wet);
			float wall_rough = mix(face_roughness, joint_roughness, joint_relief * normal_dist_fade);
			ROUGHNESS = mix(ROUGHNESS, wall_rough, wall_facing);
		}
		SPECULAR = 0.32;
		METALLIC = 0.0;

		float baked_ao = clamp(v_color.r, 0.0, 1.0);
		AO = clamp(baked_ao * (1.0 - 0.62 * mortar) * contact_ao, 0.0, 1.0);
		if (wall_surface) {
			AO = max(AO, wall_ao_floor(albedo, pre_weather_albedo));
		}
		AO_LIGHT_AFFECT = wall_surface ? 0.30 : 0.48;

		float up = clamp(wn.y * 0.5 + 0.5, 0.0, 1.0);
		float sky_vis = mix(0.35, 1.0, up);
		float sun_facing = clamp(dot(wn, normalize(sun_bounce_dir)), 0.0, 1.0);
		float ground_facing = clamp(-wn.y, 0.0, 1.0);

		vec3 fill = sky_fill_color.rgb * (sky_fill_strength * sky_vis);
		vec3 bounce = bounce_color.rgb
			* (bounce_strength * (sun_facing * 0.35 + ground_facing * 0.65));
		// Compatibility has no GI, so the emissive fill carries the lighting.
		// Forward+ runs real SDFGI + SSIL, so emission is only a faint base.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		EMISSION = albedo * (fill + bounce);
#else
		EMISSION = albedo * (fill + bounce) * 0.12;
#endif
	} else {
		// --- LOD0: per-block UV bevel/mortar pipeline (unchanged) ----------
		vec2 uv = UV;
	vec4 custom = v_custom;
	// Roof tiles carry a negative encoded height; only real wall/plinth
	// surfaces take the mipmapped ashlar stone detail.
	// Phase 25A: gated off under PBR so the old procedural ashlar normal/detail
	// never double-stamps Headland's crisp 1024x1024 coursed stone.
	bool ashlar_surface = use_ashlar_textures && custom.a >= 0.0 && !use_pbr_albedo;
	// Phase 20B: every stone palette paves its wall-walks; roofs keep tiles.
	if (custom.a >= 0.0) {
		walk_pave = smoothstep(0.72, 0.84, normalize(v_world_normal).y);
	}

	// Blocks may be different sizes, so convert UV distance to metres using the
	// per-block dimensions. Roof tiles encode their height as a negative value,
	// so read the magnitude and keep the sign as an explicit roof flag.
	float block_height_m = abs(custom.a);
	// --- Phase 12B: M2 Baltic dressed limestone trim ---------------------
	// A Baltic curtain wall is 280 mm brick courses and the keep is 430 mm
	// ashlar courses, while parapet merlons and coping stones are 700-1400 mm
	// tall dressed limestone blocks. Height is therefore the reliable
	// discriminator: anything above 0.60 m is trim, everything else stays brick.
	// Trim gets the warm-cream weathered limestone treatment instead of the
	// brick palette, which is what made the merlons read as flat pale cubes.
	bool brickwork = material_palette == 1;
	bool dressed_trim = brickwork && block_height_m > 0.60;
	// Phase 13B: Baltic red brick masonry is tiled 2.35x finer so one course
	// reads as real ~280 mm brickwork instead of window-wide slabs. Dressed
	// trim, Bohus granite and Welsh sandstone keep the monumental 1.0x scale.
	float ashlar_uv_scale = (brickwork && !dressed_trim) ? 2.35 : 1.0;
	float dims_valid = step(0.001, custom.b) * step(0.001, block_height_m);
	vec2 block_size_m = mix(vec2(0.40, 0.25), vec2(custom.b, block_height_m), dims_valid);
	vec2 edge_uv = min(uv, vec2(1.0) - uv);
	vec2 edge_m = edge_uv * block_size_m;
	float edge_distance = min(edge_m.x, edge_m.y);

	// Analytical band-limiting. fwidth() gives the UV footprint of one pixel;
	// multiplying by the block size converts it to metres. At grazing angles and
	// 40-90 m the joint/bevel/grain features fall below a pixel, so they fade to
	// their mean instead of shimmering (the same contract LOD1 enforces).
	vec2 uv_footprint = vec2(
		length(vec2(dFdx(uv.x), dFdy(uv.x))),
		length(vec2(dFdx(uv.y), dFdy(uv.y)))
	);
	vec2 aa_m = max(uv_footprint * block_size_m, vec2(1e-5));
	float aa_edge = max(aa_m.x, aa_m.y);

	float mortar_visible = 1.0 - smoothstep(
		0.45, 1.45, aa_edge / max(mortar_width, 1e-5)
	);
	// Widening the transition by the pixel footprint keeps the joint's true
	// width up close while averaging it away once it falls below a pixel.
	float mortar = 1.0 - smoothstep(
		max(mortar_width - aa_edge, 0.0),
		mortar_width + aa_edge,
		edge_distance
	);
	mortar *= mortar_visible;
	// Camera-distance mortar fade: crisp joints on close towers (20-45 m) and
	// a seamless weathered stone surface at hero distance (70-95 m).
	mortar *= 1.0 - smoothstep(26.0, 58.0, length(v_world_pos - CAMERA_POSITION_WORLD));
	// With mipmapped textures active the G channel supplies the recessed
	// mortar joint, so retire the procedural un-mipmapped joint entirely.
	if (use_ashlar_textures) {
		mortar = 0.0;
	}

	float bevel_visible = 1.0 - smoothstep(
		0.35, 1.0, aa_edge / max(bevel_width, 1e-5)
	);
	float bevel = 1.0 - smoothstep(0.0, max(bevel_width, aa_edge), edge_distance);
	bevel *= bevel_visible;
	// Phase 25A: the 1024x1024 pbr_sandstone albedo already carries crisp
	// coursed ashlar mortar joints, so Headland's oversized per-block
	// procedural grooves fought it: giant grooved curtain blocks sat beside
	// finely coursed drum towers. With PBR active on Edwardian Welsh walls the
	// oversized procedural block-bevel grid is removed completely, so the
	// curtain wall and curved drum towers share ONE unified, authentic
	// medieval stone coursing.
	float pbr_edge_soften = (use_pbr_albedo && material_palette == 0) ? 0.0 : 1.0;
	mortar *= pbr_edge_soften;
	bevel *= pbr_edge_soften;

	// Derivative tangent frame (Mikkelsen-style) so bevel normals work even
	// though chunk meshes deliberately omit tangents.
	vec3 dp1 = dFdx(VERTEX);
	vec3 dp2 = dFdy(VERTEX);
	vec2 duv1 = dFdx(uv);
	vec2 duv2 = dFdy(uv);
	vec3 dp2perp = cross(dp2, NORMAL);
	vec3 dp1perp = cross(NORMAL, dp1);
	vec3 tangent = dp2perp * duv1.x + dp1perp * duv2.x;
	vec3 bitangent = dp2perp * duv1.y + dp1perp * duv2.y;
	// Normalise each axis independently so bevel normals stay equally crisp
	// along the short and long edges of a non-square stone.
	tangent *= inversesqrt(max(dot(tangent, tangent), 1e-12));
	bitangent *= inversesqrt(max(dot(bitangent, bitangent), 1e-12));

	// If UV is constant (mesh without usable UVs), fade the procedural joint
	// shading out rather than flooding the whole block with mortar.
	float uv_span = abs(duv1.x) + abs(duv1.y) + abs(duv2.x) + abs(duv2.y);
	float uv_valid = smoothstep(0.0, 0.0005, uv_span);
	mortar *= uv_valid;
	bevel *= uv_valid;

	vec2 bevel_dir = uv * 2.0 - 1.0;
	vec3 bevel_normal = tangent * bevel_dir.x + bitangent * bevel_dir.y;
	// Fade the bevel relief out between 18 m and 45 m so curved tower drums
	// read as smooth dressed cylindrical masonry instead of a stepped pixel
	// grid at medium distance.
	bevel *= 1.0 - smoothstep(18.0, 45.0, length(v_world_pos - CAMERA_POSITION_WORLD));
	if (use_ashlar_textures) {
		bevel = 0.0;
	}
	NORMAL = normalize(NORMAL + bevel_normal * bevel * bevel_strength);

	// --- Procedural limestone grain, mottling and weathering streaks ---
	vec3 wp = v_world_pos;
	vec3 wn = normalize(v_world_normal);
	float cam_dist = length(wp - CAMERA_POSITION_WORLD);
	float normal_dist_fade = 1.0 - smoothstep(26.0, 58.0, cam_dist);
	float grain_dist_fade = 1.0 - smoothstep(35.0, 75.0, cam_dist);
	// Phase 12B: beyond 35..80 m per-block tint/seed variation dissolves into
	// broad world-space mottling so distant curtain walls read as weathered
	// granite instead of repeating diagonal running-bond bands.
	float far_organic = smoothstep(35.0, 80.0, cam_dist);
	float joint_relief = mortar;
	float ledge_relief = 0.0;
	float wall_roughness = 0.5;
	if (ashlar_surface) {
		// Real mipmapped course/bevel relief. Upward-facing parapet tops get a
		// gentle 0.22 strength so coping stays crisp with zero speckle. Phase
		// 14B: Baltic brick drops 30% of the vertical relief so hand-laid face
		// brick never reads over-embossed with deep uniform joints.
		float brick_relief = (material_palette == 1 && !dressed_trim) ? -0.38 : -0.66;
		float ashlar_n = abs(wn.y) > 0.7 ? -0.30 : brick_relief;
		vec3 n_tex_w = triplanar_ashlar_normal(wp, wn, ashlar_uv_scale);
		vec3 n_tex_t = n_tex_w - wn * dot(n_tex_w, wn);
		ledge_relief = -n_tex_t.y;
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(n_tex_t, 0.0)).xyz * ashlar_n * normal_dist_fade);
	} else {
		// Phase 41A: same calm brick relief on the per-block geometry path.
		float micro_amp = material_palette == 1 ? 0.5 : 1.0;
		vec3 micro = stone_micro_normal(wp, wn, aa_edge) * micro_amp;
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(micro, 0.0)).xyz);
	}
	// Phase 21B: 2K PBR relief on per-block geometry. The roof flag is the
	// negative encoded height; wall-walk tops stay clean flagstone.
	if (use_pbr_albedo) {
		if (custom.a < 0.0) {
			vec3 pn = pbr_roof_normal_slope(wp, wn);
			vec3 pt = pn - wn * dot(pn, wn);
			NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(pt, 0.0)).xyz * 0.88 * normal_dist_fade);
		} else if (walk_pave < 0.5) {
			vec3 pn = pbr_wall_normal_tri(wp, wn);
			vec3 pt = pn - wn * dot(pn, wn);
			// Phase 33A: same Baltic brick relief softening on the per-block
			// geometry path.
			float brick_normal_scale = material_palette == 1 ? 0.72 : 1.0;
			float relief_gain = mix(1.35, 1.0, smoothstep(0.55, 0.85, abs(wn.y)));
			NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(pt, 0.0)).xyz * 0.78 * brick_normal_scale * relief_gain * normal_dist_fade);
			ledge_relief = pt.y;
			wall_roughness = pbr_wall_rough_tri(wp, wn);
			joint_relief = wall_pbr_joint(wall_roughness);
		}
	}
	float grain = fbm3(wp * grain_scale);
	float patches = fbm3(wp * (grain_scale * 0.17) + vec3(7.1, 3.7, 11.3));
	float streak_field = fbm3(vec3(wp.x * 1.8, wp.y * 0.22, wp.z * 1.8) + 5.0);
	float age = clamp(v_color.b, 0.0, 1.0);
	float streaks = smoothstep(0.48, 0.86, streak_field) * (0.35 + age * 0.65);

	// Band-limit the procedural fields: once one grain cell (or mottling cell)
	// covers less than a few pixels, blend it back to its mean value. This is
	// what kills the moiré shimmer on distant/grazing LOD0 faces.
	float grain_aa = aa_edge * grain_scale;
	float grain_visible = 1.0 - smoothstep(0.20, 0.60, grain_aa);
	float grain_mix = mix(0.5, grain, grain_visible);
	float patch_aa = aa_edge * grain_scale * 0.17;
	float patches_mix = mix(0.5, patches, 1.0 - smoothstep(0.50, 1.50, patch_aa));

	// --- Per-vertex data ---
	float baked_ao = clamp(v_color.r, 0.0, 1.0);
	float tint = clamp(v_color.g, 0.0, 1.0);
	// Compress the per-block tint hard toward the mean stone tone (12% for
	// both palettes) so individual 0.5 m blocks no longer read as a pixel
	// checkerboard around curved tower drums at 30-60 m.
	tint = mix(0.5, tint, 0.12);
	// Distance also retires the remaining per-block tint drift entirely.
	tint = mix(tint, 0.5, far_organic);
	float seed = clamp(v_color.a, 0.0, 1.0);
	// Per-block brightness and course banding are reduced to whisper-quiet
	// amplitudes: the checkerboard is gone, and the broad world-space mineral
	// patches in weathered_stone() carry the visible stone variation instead.
	float bright_amp = 0.025;
	float course_amp = 0.03;
	float course_var = 1.0 + (hash21(vec2(custom.g, 5.3)) - 0.5) * course_amp;
	float granite_mean_blend = (material_palette == 2)
		? smoothstep(40.0, 120.0, length(wp - CAMERA_POSITION_WORLD)) * 0.85
		: 0.0;

	vec3 pal_light = palette_light();
	vec3 pal_warm = palette_warm();
	vec3 pal_cool = palette_cool();
	vec3 pal_mortar = palette_mortar();
	if (dressed_trim) {
		// Phase 13B: grounded weathered warm-grey limestone trim. The old
		// bright-cream palette made M2 Baltic merlons pop as phosphorescent
		// cubes against the red brick; these muted stone tones sit down into
		// the wall and read as centuries-old dressed limestone.
		pal_light = mix(stone_light.rgb, vec3(0.48, 0.45, 0.40), 0.58);
		pal_warm = mix(stone_warm.rgb, vec3(0.44, 0.41, 0.36), 0.58);
		pal_cool = mix(stone_cool.rgb, vec3(0.39, 0.39, 0.36), 0.58);
		pal_mortar = vec3(0.30, 0.28, 0.25);
	}

	vec3 stone = mix(pal_cool, pal_warm, smoothstep(0.12, 0.92, tint));
	stone = mix(pal_light, stone, 0.55);
	stone *= 1.0 + (seed - 0.5) * bright_amp;
	stone *= course_var;
	if (brickwork && !dressed_trim) {
		// Baltic brick: per-brick fired hue drift (sun-baked ochre and terracotta
		// against dark clinker bricks) so the wall never reads as one flat,
		// toy-like red.
		float brick_hue = seed;
		stone = mix(stone, stone * vec3(1.16, 1.04, 0.84), smoothstep(0.55, 0.95, brick_hue) * 0.45);
		stone = mix(stone, stone * vec3(0.84, 0.92, 1.04), smoothstep(0.55, 0.95, 1.0 - brick_hue) * 0.35);
	}
	// With mipmapped ashlar textures active the detail map already carries
	// mineral grain; halve the procedural grain so the two never double up into
	// a fine dotted/flickery pattern on close towers and window surrounds.
	float grain_amp = use_ashlar_textures ? grain_strength * 0.5 : grain_strength;
	stone *= mix(1.0, 0.78 + 0.42 * grain_mix, grain_amp * grain_dist_fade * (material_palette == 1 ? 0.45 : 1.0));
	stone *= mix(vec3(1.0), vec3(0.86, 0.90, 0.80), age * 0.55);
	if (material_palette == 2 && !ashlar_surface) {
		// Slightly stronger granite mineral flecks: quartz highlights and
		// dark biotite specks break up the ashlar at close range. Parapet
		// coping top faces are damped so they do not look gritty next to the
		// wall faces they cap.
		float fleck = fbm3(wp * (grain_scale * 3.1) + vec3(19.0, 7.0, 2.0));
		float bright_spot = smoothstep(0.58, 0.76, fleck);
		float dark_spot = smoothstep(0.30, 0.46, fleck) * (1.0 - bright_spot);
		float fleck_amp = granite_fleck_strength * mix(1.0, 0.45, step(0.7, wn.y));
		stone = mix(stone, granite_light.rgb * 1.10, bright_spot * fleck_amp * 0.55);
		stone = mix(stone, granite_cool.rgb * 0.78, dark_spot * fleck_amp * 0.50);
	}

	vec3 granite_mean = mix(pal_light, mix(pal_warm, pal_cool, 0.5), 0.5);
	stone = mix(stone, granite_mean, granite_mean_blend);
	// Broad organic world-space mottling replaces the block variation at
	// distance (~7 m cells): weathered granite rather than a repeating tiled
	// running bond.
	if (far_organic > 0.001) {
		float organic = fbm3(wp * 0.14 + vec3(11.3, 5.1, 2.7));
		stone = mix(stone, stone * mix(0.80, 1.18, organic), far_organic * 0.60);
	}

	vec3 joint = pal_mortar * (0.85 + 0.30 * patches_mix);
	// Aged lime-sand brick mortar instead of a stark white grid.
	float mortar_amt = brickwork && !dressed_trim ? 0.62 : 0.78;
	vec3 albedo = mix(stone, joint, mortar * mortar_amt);

	// Explicit roof flag: only blocks the generator tagged as slate carry the
	// negative encoded height. Short bricks and gatehouse courses stay stone.
	// Nordic granite roofs weather into copper-verdigris and warm red slate.
	float slate = (custom.a < 0.0) ? 1.0 : 0.0;
	float roof_rough = 0.62;
	vec3 slate_albedo = roof_albedo(tint, seed, grain_mix, patches_mix, wp, roof_rough);
	albedo = mix(albedo, slate_albedo, slate);
	if (ashlar_surface) {
		// Mipmapped stone detail: G = mortar/crevice (vertical walls only so
		// parapet tops stay clean flagstone), B = per-block variation (+/-12%),
		// A = subtle mineral grain (damped so blocks never read like fabric).
		vec4 d = triplanar_ashlar_detail(wp, wn, ashlar_uv_scale);
		float wall_mask = 1.0 - smoothstep(0.65, 0.85, abs(wn.y));
		// Fade mortar contrast with camera distance so hero-distance curtain
		// walls read as smooth, cohesive weathered stone with zero moiré.
		// Gentler mip bias above plus this tighter fade: distant curtain
		// walls and towers carry zero stipple/moire while staying sharp up close.
		float mortar_dist_fade = 1.0 - smoothstep(20.0, 52.0, cam_dist);
		joint_relief = 1.0 - d.g;
		// Phase 14B: soften the deepest Baltic brick crevice darkening (~28%
		// at d.g = 0) so joints read as sandy lime bedding, not harsh black
		// grooves on the shaded M2 wall.
		float brick_crevice = (material_palette == 1 && !dressed_trim) ? mix(0.78, 1.0, d.g) : 1.0;
		albedo = mix(albedo, palette_mortar() * (0.88 + 0.24 * d.b), (1.0 - d.g) * mortar_dist_fade * 0.58 * wall_mask * brick_crevice);
		albedo *= 1.0 + (d.b - 0.5) * 0.24 * mix(0.35, 1.0, wall_mask);
		albedo *= 0.90 + 0.16 * d.a;
		albedo *= mix(0.84, 1.04, patches_mix);
		if (dressed_trim) {
			// Weathered limestone mottle (0.84..1.04) plus damp and crevice
			// darkening low on the wall. Dressed merlons, copings and plinths
			// now read as centuries-old stone, never flat grey cubes.
			float trim_mottle = fbm3(wp * 0.42 + vec3(9.3, 2.6, 5.1));
			albedo *= mix(0.84, 1.04, trim_mottle);
			albedo = mix(albedo, albedo * vec3(1.01, 1.00, 0.97), 0.30);
			float trim_above = max(wp.y - wet_base_y, 0.0);
			float trim_damp = 1.0 - smoothstep(0.0, 1.8, trim_above);
			float trim_crevice = 1.0 - smoothstep(0.0, 0.055, abs(d.g - 0.55));
			albedo *= 1.0 - trim_damp * 0.26 - trim_crevice * 0.32;
		}
	}
	// Phase 21B: inject the crisp 2K PBR albedo before weathering so every
	// textured wall and roof keeps the organic age, damp base and macro drift.
	if (use_pbr_albedo) {
		if (custom.a < 0.0) {
			// Terracotta over the shingle map on Bohus; natural dark blue-grey
			// hand-split slate on Baltic and Edwardian roofs.
			vec3 roof_tint = material_palette == 2 ? vec3(1.18, 0.74, 0.55) : vec3(0.60, 0.72, 0.90);
			vec3 roof_tex = pbr_roof_albedo_slope(wp, wn) * roof_tint;
			// Phase 22A: broad organic patch variation plus damp mossy crevice
			// darkening, so every pitched roof reads as centuries of weathered
			// hand-split slate and terracotta rather than one uniform sheet.
			roof_tex *= 0.84 + 0.30 * fbm3(wp * 0.28);
			albedo = mix(albedo, roof_tex, 0.86);
			albedo = mix(
				albedo, vec3(0.10, 0.15, 0.07),
				smoothstep(0.62, 0.84, fbm3(wp * 0.65)) * 0.32
			);
		} else if (walk_pave < 0.5) {
			albedo = mix(albedo, pbr_wall_albedo_for_palette(wp, wn) * mix(vec3(1.0), pbr_palette_tint(pal_light), 0.20), 0.84);
		}
	}
	// Phase 39A: macro quarry / kiln-batch tonal split over every textured
	// wall face (roofs and wall-walks keep their own detail authority).
	if (use_pbr_albedo && slate < 0.5 && walk_pave < 0.5) {
		albedo *= quarry_batch_tint(wp);
	}
	// Phase 32A/33A: natural weathering on Edwardian Welsh sandstone so
	// Headland's sandy ochre walls are not one flat uniform colour. A broad
	// low-frequency tint now swings with strong contrast between cool weathered
	// buff-grey and warm sunlit golden-ochre across individual broad stone
	// zones, and the lowest ~3.8 m of wall sinks toward damp mossy stone.
	if (use_pbr_albedo && material_palette == 0 && slate < 0.5) {
		float sand_var = fbm2(wp.xz * 0.16 + vec2(wp.y * 0.14, 5.1));
		vec3 sand_tint = mix(
			vec3(0.80, 0.84, 0.88),
			vec3(1.14, 1.06, 0.90),
			smoothstep(0.30, 0.70, sand_var)
		);
		albedo = mix(albedo, albedo * sand_tint, 0.72);
		float base_damp = 1.0 - smoothstep(wet_base_y - 0.5, wet_base_y + 3.8, wp.y);
		albedo = mix(albedo, albedo * vec3(0.70, 0.74, 0.70), base_damp * 0.36);
	}
	float contact_ao = 1.0;
	// Brick and dressed trim take soft olive moss/soot weathering rather than
	// chalky white lichen blotches.
	float lichen_amt = material_palette == 1 ? 0.35 : 1.0;
	bool wall_surface = slate < 0.5 && walk_pave < 0.5;
	float wall_facing = 1.0 - smoothstep(0.55, 0.85, abs(wn.y));
	float wall_detail = wall_facing * normal_dist_fade;
	if (wall_surface) {
		float upper_ledge = smoothstep(0.06, 0.32, ledge_relief);
		albedo *= wall_relief_tint(joint_relief * wall_detail, upper_ledge * wall_detail);
	}
	vec3 pre_weather_albedo = albedo;
	albedo = weathered_stone(albedo, wp, wn, fresh_lift, contact_ao, lichen_amt);
	if (wall_surface) {
		albedo = grounded_stone(albedo, wp, wall_facing, contact_ao);
		albedo = max(albedo, pre_weather_albedo * 0.44);
	}
	float roof_dust = 0.0;
	if (slate > 0.5) {
		// --- Phase 42A: course-hugging roof moss & soft soot ---------------
		// The Great Hall roofs are drawn by THIS shader (the negative encoded
		// height roof flag), not copper_roof.gdshader, so the roof aging lives
		// here. Phase 41A sampled fbm3(wp * 0.55): ~1.8 m blotches that read as
		// camouflage patches competing with the slate courses. Fine multi-scale
		// moss now clings in small pockets along the laps and lower eaves, so
		// individual hand-split tiles stay crisp and legible in the Keep
		// Close-up. Soot remains a soft broad wash rather than a hard mask.
		float soot = smoothstep(0.46, 0.60, fbm3(wp * 0.24 + vec3(5.3, 2.1, 8.9)));
		albedo *= mix(1.0, 0.58, soot * 0.65);
		float eave_damp = 1.0 - smoothstep(0.0, 6.0, max(wp.y - wet_base_y, 0.0));
		float moss_fine = fbm3(wp * 1.95 + vec3(13.1, 4.7, 2.3)) * 0.65
			+ fbm3(wp * 4.4 + vec3(5.2, 9.1, 1.7)) * 0.35;
		// Eave/lower-slope wetness gates the growth and a subtle shade bias
		// favours the shaded laps, so moss never blankets the sunlit field.
		float lichen_patch = smoothstep(0.50, 0.62, moss_fine)
			* mix(0.45, 1.0, eave_damp)
			* (1.0 - smoothstep(0.55, 0.95, wn.y) * 0.35);
		lichen_patch *= 1.0 - smoothstep(0.05, 0.30, winter_frost);
		albedo = mix(albedo, vec3(0.11, 0.14, 0.045), lichen_patch * 0.58);
		roof_dust = clamp(soot * 0.7 + lichen_patch, 0.0, 1.0);
	}

	// --- Softened 90-degree architectural corners (edge wear) -------------
	// Screen-space normal curvature peaks on sharp arrises (merlons, parapets,
	// keeps, buttresses). Lift and slightly polish them so every right-angle
	// corner reads as centuries of worn stone instead of a razor CAD edge.
	// Phase 26A: attenuate the derivative corner wear to a quarter when the
	// crisp PBR Welsh sandstone is active, so the curved Headland drum tower
	// wraps cleanly instead of showing a staggered quoin-like vertical seam.
	float corner_wear_atten = (use_pbr_albedo && material_palette == 0) ? 0.25 : 1.0;
	float corner_wear = clamp(length(fwidth(wn)) * 1.15, 0.0, 1.0) * (1.0 - smoothstep(18.0, 48.0, cam_dist)) * corner_wear_atten;
	albedo = mix(albedo, albedo * vec3(1.12, 1.10, 1.06), corner_wear * 0.42);

	ALBEDO = albedo;
	ROUGHNESS = clamp(0.58 + 0.16 * grain_mix + 0.18 * mortar + 0.12 * age - streaks * 0.10 * weathering_strength, 0.0, 1.0);
	ROUGHNESS = mix(ROUGHNESS, clamp(roof_rough, 0.0, 1.0), slate);
	// Phase 21B: real PBR roughness, keep the slate-vs-stone split intact.
	if (use_pbr_albedo) {
		if (slate > 0.5) {
			ROUGHNESS = mix(ROUGHNESS, pbr_roof_rough_slope(wp, wn), 0.90);
		} else if (walk_pave < 0.5) {
			ROUGHNESS = mix(ROUGHNESS, wall_roughness, 0.85);
		}
	}
	// Phase 41A: sooty, lichen-crusted slate patches are chalkier: +0.08
	// roughness on the aged roof so the Great Hall never reads freshly laid.
	ROUGHNESS = clamp(ROUGHNESS + roof_dust * 0.08, 0.0, 1.0);
	ROUGHNESS = mix(ROUGHNESS, 0.56, corner_wear * 0.35);
	// Phase 38A: coarse hand-weathered roughness patches (+/-0.08) plus a
	// slightly smoother, moisture-darkened skin at the damp wall foot.
	ROUGHNESS = clamp(ROUGHNESS + weather_rough_patch(wp), 0.0, 1.0);
	float base_wet = damp_base_factor(wp) * (1.0 - smoothstep(0.55, 0.85, wn.y));
	ROUGHNESS = mix(ROUGHNESS, 0.62, base_wet * 0.45);
	if (wall_surface) {
		float face_roughness = mix(0.76, 0.84, clamp((ROUGHNESS - 0.66) / 0.27, 0.0, 1.0));
		float joint_roughness = mix(0.92, 0.85, base_wet);
		float wall_rough = mix(face_roughness, joint_roughness, joint_relief * normal_dist_fade);
		ROUGHNESS = mix(ROUGHNESS, wall_rough, wall_facing);
	}
	SPECULAR = 0.32;
	METALLIC = 0.0;

	// Baked AO is applied exactly once, through Godot's AO output. Keeping it out
	// of ALBEDO and EMISSION avoids the triple-darkening that crushed shadowed
	// vertical faces to black; AO_LIGHT_AFFECT keeps some sky-fill on them.
	AO = clamp(baked_ao * (1.0 - 0.62 * mortar) * contact_ao, 0.0, 1.0);
	if (wall_surface) {
		AO = max(AO, wall_ao_floor(albedo, pre_weather_albedo));
	}
	AO_LIGHT_AFFECT = wall_surface ? 0.30 : 0.48;

	// --- Sky fill + warm directional bounce (no dynamic GI needed) ---
	float up = clamp(wn.y * 0.5 + 0.5, 0.0, 1.0);
	float sky_vis = mix(0.35, 1.0, up);
	float sun_facing = clamp(dot(wn, normalize(sun_bounce_dir)), 0.0, 1.0);
	float ground_facing = clamp(-wn.y, 0.0, 1.0);

	vec3 fill = sky_fill_color.rgb * (sky_fill_strength * sky_vis);
	vec3 bounce = bounce_color.rgb * (bounce_strength * (sun_facing * 0.35 + ground_facing * 0.65));
	// Compatibility has no GI, so the emissive fill carries the lighting.
	// Forward+ runs real SDFGI + SSIL, so emission is only a faint base.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	EMISSION = albedo * (fill + bounce);
#else
	EMISSION = albedo * (fill + bounce) * 0.12;
#endif
	}

	// --- Phase 15B/16B/20B: crisp weathered flagstone wall-walk -----------
	// The parapet deck between the merlons used to shade as glossy smooth
	// brick or a flat beige slab. It now reads as weathered paving stone laid
	// as staggered flagstone courses with crisp dark mortar grooves: matte,
	// tactile and unmistakably a hand-laid walked surface. Phase 20B extends
	// the paving from Baltic brick to every stone palette so Bohus granite and
	// Edwardian sandstone wall-walks stop reading as smooth plain slabs.
	if (walk_pave > 0.001) {
		vec3 wpave = v_world_pos;
		// Staggered courses: alternate rows shift half a flagstone so the deck
		// reads as real hand-laid paving rather than a tiled grid.
		vec2 fuv = wpave.xz * 1.15;
		// Phase 22A: a low-frequency world warp breaks the rigid rectangular
		// grid into weathered, uneven medieval flagstones instead of UI tiles.
		fuv += (vec2(
			fbm3(vec3(wpave.xz * 0.45, 1.0)),
			fbm3(vec3(wpave.xz * 0.45, 5.0))
		) - 0.5) * 0.16;
		float pave_row = floor(fuv.y);
		fuv.x += mod(pave_row, 2.0) * 0.5;
		vec2 fcell = floor(fuv);
		float joint_px = max(fwidth(fuv.x), fwidth(fuv.y));
		vec2 fedge = min(fract(fuv), 1.0 - fract(fuv));
		float joint = 1.0 - smoothstep(0.0, 0.06 + joint_px, min(fedge.x, fedge.y));
		// Average the crisp grooves away once they fall below a pixel so the
		// wall-walk never shimmers at distance (critical for the plan view).
		joint *= 1.0 - smoothstep(0.30, 0.75, joint_px);
		float flag_id = hash21(fcell + vec2(7.3, 11.9));
		float flag_grain = fbm3(vec3(wpave.x * 1.7, wpave.z * 1.7, 3.1));
		// Per-palette weathered flagstone tint so the deck always belongs to the
		// wall beneath it instead of bolted-on generic grey slabs.
		vec3 pave_tint = vec3(0.22, 0.22, 0.20);        // Baltic cool grey flags
		if (material_palette == 2) {
			pave_tint = vec3(0.20, 0.21, 0.21);          // Nordic cool granite
		} else if (material_palette == 0) {
			pave_tint = vec3(0.26, 0.24, 0.20);          // Edwardian Welsh sandstone
		}
		// Weathered paving stone with per-flagstone tone (0.86..1.14).
		vec3 pave = pave_tint * (0.86 + 0.28 * flag_id);
		pave *= 0.94 + 0.12 * flag_grain;
		// Phase 22A: when the 2K PBR set is active, lay real weathered stone
		// across the walk — desaturated 55% toward cool grey flagstone and
		// carrying a per-flag tonal drift — so Bohus and Baltic wall-walks
		// stop reading as flat tan tiles.
		if (use_pbr_albedo) {
			vec3 pstone = pbr_wall_albedo_tri(
				wpave * 0.85, vec3(0.0, 1.0, 0.0)
			);
			float p_lum = dot(pstone, vec3(0.299, 0.587, 0.114));
			pstone = mix(pstone, vec3(p_lum), 0.55);
			pstone = mix(pstone, pstone * vec3(0.88, 0.90, 0.88), 0.55);
			pave = pstone * (0.78 + 0.36 * flag_id);
		}
		// Phase 22A: deepen the staggered flagstone joints and gather tiny
		// dark moss specks in the grooves so the paving reads centuries old.
		float joint_floor = use_pbr_albedo ? 0.32 : 0.44;
		pave *= mix(joint_floor, 1.0, joint);
		float moss_specks = smoothstep(
			0.58, 0.86, fbm3(wpave * 2.9 + vec3(3.1, 0.7, 8.3))
		) * joint;
		pave = mix(pave, vec3(0.11, 0.16, 0.07), moss_specks * 0.45);
		// --- Phase 45B: irregular flagstone joints & crevice moss ---------
		// The staggered grid above still left wall-walk tops reading a little
		// flat from a standing eye height. A pair of fast sine fields (one per
		// world axis) lays faint cross-joints across the deck; each is broken
		// and widened by its own coarse noise, so the paving reads hand-cut and
		// centuries old instead of a perfect grid. walk_pave is already gated to
		// upward-facing stone (normal.y > 0.72) and off for roofs/slate.
		float crack_noise = fbm3(wpave * 0.75 + vec3(2.3, 4.1, 7.9));
		float crack_field = min(abs(sin(wpave.x * 3.14)), abs(sin(wpave.z * 3.14)));
		float crack = 1.0 - smoothstep(
			0.0, 0.05 + 0.05 * crack_noise + joint_px, crack_field
		);
		// Break the lines into uneven stubs rather than continuous seams.
		crack *= smoothstep(0.34, 0.72, crack_noise);
		// Band-limit with the existing pixel footprint: no hero-distance shimmer.
		crack *= 1.0 - smoothstep(0.30, 0.75, joint_px);
		pave *= 1.0 - crack * 0.30;
		// Small damp moss pockets gather in the same cracks through summer and
		// die back once frost returns, so cold decks never glow green.
		float crack_moss = crack
			* smoothstep(0.52, 0.78, fbm3(wpave * 2.3 + vec3(9.7, 1.3, 5.1)))
			* (1.0 - smoothstep(0.05, 0.30, winter_frost));
		pave = mix(pave, vec3(0.05, 0.09, 0.025), crack_moss * 0.55);
		ALBEDO = mix(ALBEDO, pave, walk_pave);
		ROUGHNESS = mix(ROUGHNESS, 0.88, walk_pave);
		SPECULAR = mix(SPECULAR, 0.18, walk_pave);
	}

	// --- Phase 38A: weathered pale coping stones -------------------------
	// Bright sun-bleached coping tops gather a faint warm-grey lichen/dust
	// patina (5-8%) so close-ups read as hand-weathered medieval stone rather
	// than freshly cast concrete.
	vec3 up_n_w = normalize(v_world_normal);
	float coping_lum = dot(ALBEDO, vec3(0.299, 0.587, 0.114));
	float pale_coping = smoothstep(0.42, 0.66, coping_lum) * smoothstep(0.55, 0.85, up_n_w.y);
	float coping_dust = fbm2(v_world_pos.xz * 0.85 + vec2(v_world_pos.y * 0.30, 2.1));
	ALBEDO = mix(
		ALBEDO,
		ALBEDO * vec3(1.02, 0.99, 0.93) + vec3(0.012, 0.010, 0.006),
		pale_coping * (0.05 + 0.03 * coping_dust)
	);

	// --- Phase 41A: grime-stained, trodden coping & wall-walks ------------
	// Every horizontal/upward coping, merlon cap, ledge and walkway edge
	// gathers warm-charcoal dust and grime in organic dusty patches. Applied
	// multiplicatively (0.55 floor, i.e. up to 45% darker) so pale limestone
	// and granite caps read as aged and trodden, never freshly poured, and
	// the dust raises roughness by up to +0.08.
	float coping_patch = smoothstep(
		0.46, 0.60,
		fbm2(v_world_pos.xz * 0.58 + vec2(4.7, 9.3))
	);
	float coping_up = smoothstep(0.52, 0.82, up_n_w.y);
	float coping_grime = coping_up * (0.35 + 0.65 * coping_patch);
	float dust_patch = clamp(coping_grime * mix(0.55, 1.0, coping_dust), 0.0, 1.0);
	ALBEDO *= mix(1.0, 0.55, dust_patch);
	ALBEDO = mix(ALBEDO, ALBEDO * vec3(1.03, 1.00, 0.92), dust_patch * 0.35);
	ROUGHNESS = clamp(ROUGHNESS + dust_patch * 0.08, 0.0, 1.0);

	// --- Winter frost / snow caps (M3.2 + Phase 8A) -------------------
	// Upward-facing surfaces (roof pitches, wall-walks, merlon tops, buttress
	// caps) collect a dense crisp white snow cap, so the terracotta roofs turn
	// genuinely snow-white instead of pinkish-grey. Steep vertical walls keep
	// only a subtle cold rime so the granite stays crisp. An unfinished wall
	// top is capped with golden winter straw while the build is rising.
	if (winter_frost > 0.0 || snow_cover > 0.001) {
		vec3 wn = normalize(v_world_normal);
		float s_cov = max(snow_cover, winter_frost);
		float upward = smoothstep(0.42, 0.78, wn.y);
		float roof_snow = upward * s_cov * (0.78 + 0.22 * fbm3(v_world_pos * 0.65));
		if (roof_snow > 0.001) {
			ALBEDO = mix(ALBEDO, vec3(0.90, 0.93, 0.97), clamp(roof_snow * 0.94, 0.0, 0.95));
			ROUGHNESS = mix(ROUGHNESS, 0.60, clamp(roof_snow, 0.0, 1.0));
			SPECULAR = mix(SPECULAR, 0.38, clamp(roof_snow, 0.0, 1.0));
		}
		if (winter_frost > 0.0 && build_front < 0.99) {
			// Directional straw grain running along the wall top.
			float frost_noise = fbm3(v_world_pos * 2.7 + vec3(11.0, 3.0, 7.0));
			float straw_grain = 0.5 + 0.5 * sin(
				v_world_pos.x * 42.0 + v_world_pos.z * 13.0 + frost_noise * 7.0
			);
			vec3 thatch = vec3(0.68, 0.57, 0.34) * (0.86 + 0.22 * straw_grain);
			float thatch_mix = clamp(upward * winter_frost * 0.72, 0.0, 0.92);
			ALBEDO = mix(ALBEDO, thatch, thatch_mix);
			ROUGHNESS = mix(ROUGHNESS, 0.94, upward * winter_frost);
		}
		// Steep vertical walls: damp cold winter granite darkening instead of
		// pale white rime, so dark Bohus stone reads dramatically against the
		// crisp snow above. Upward-facing caps keep their bright snow.
		float wall_damp = (1.0 - smoothstep(0.10, 0.42, wn.y)) * s_cov;
		ALBEDO *= mix(vec3(1.0), vec3(0.82, 0.85, 0.90), wall_damp);

		// --- Phase 38A: unified ledge snow caps --------------------------
		// Every upward-facing stone surface — wall-walks, merlon tops, coping
		// stones, tower ledges and plinth steps — collects crisp Nordic snow in
		// Winter. Soft multi-scale XZ drift breaks the snowline so it never
		// reads as a razor-sharp geometric edge; vertical walls stay clean.
		float up_n = clamp(normalize(v_world_normal).y, 0.0, 1.0);
		float snow_n = fbm2(v_world_pos.xz * 0.35) * 0.6
			+ fbm2(v_world_pos.xz * 1.1 + vec2(3.7, 8.1)) * 0.4;
		float ledge_snow = smoothstep(
			0.62 - 0.14 * snow_n, 0.88 - 0.08 * snow_n, up_n
		) * smoothstep(0.15, 0.75, winter_frost);
		if (ledge_snow > 0.001) {
			float ls = clamp(ledge_snow * 0.92, 0.0, 1.0);
			ALBEDO = mix(ALBEDO, vec3(0.84, 0.88, 0.93), ls);
			ROUGHNESS = mix(ROUGHNESS, 0.86, ls);
			SPECULAR = mix(SPECULAR, 0.22, ls);
		}
		// Near-vertical upper faces gather only a faint patchy rime, never a cap.
		float rime = smoothstep(0.16, 0.46, up_n)
			* (1.0 - smoothstep(0.55, 0.80, up_n))
			* smoothstep(0.35, 0.85, winter_frost)
			* smoothstep(0.45, 0.80, fbm3(v_world_pos * 1.7 + vec3(2.0, 5.0, 3.0)));
		ALBEDO = mix(ALBEDO, vec3(0.80, 0.83, 0.87), rime * 0.12);
	}

	// --- Warm masonry cross-section on the cut ------------------------
	// Sliced blocks and every exposed back face read as a thick rubble-and-
	// mortar core instead of a paper-thin shell, so the dollhouse looks carved
	// rather than deleted.
	if (cutaway_mode > 0) {
		float cut_distance = 1e6;
		if (cutaway_mode == 1) {
			cut_distance = abs(v_world_pos.y - cutaway_pos);
		} else if (cutaway_mode == 2) {
			cut_distance = abs(v_world_pos.x - cutaway_pos);
		} else {
			cut_distance = abs(v_world_pos.z - cutaway_pos);
		}
		float slice = 1.0 - smoothstep(0.0, max(cutaway_band, 1e-3), cut_distance);
		float interior = FRONT_FACING ? 0.0 : 1.0;
		float core = max(slice, interior);
		float core_grain = fbm3(v_world_pos * 7.0 + vec3(3.7, 1.3, 9.1));
		vec3 rubble = cutaway_core_color.rgb * (0.78 + 0.44 * core_grain);
		ALBEDO = mix(ALBEDO, rubble, core * 0.88);
		ROUGHNESS = mix(ROUGHNESS, 0.96, core);
		SPECULAR = mix(SPECULAR, 0.10, core);
		EMISSION = mix(EMISSION, rubble * 0.10, core);
	}

	// Phase 34A: gentle cool sky-bounce floor on the Edwardian Welsh sandstone
	// only, so the shaded Headland curtain-wall foot and tower junctions stay
	// legible (masonry, ivy and ground separable) without flattening the warm
	// sunlit faces. Bohus granite and Baltic brick are untouched.
	if (material_palette == 0) {
		EMISSION += ALBEDO * vec3(0.09, 0.11, 0.13);
	}
}
