// Keepwright — lightweight procedural water surface.
//
// A single large plane under each site provides the lake, sea and river. The
// shader animates subtle ripple normals, mixes shallow/deep water colour from
// the opaque depth buffer, adds a Fresnel sky reflection and paints shore foam
// where the water is shallow. It samples no colour textures, so it stays cheap
// even at full-screen coverage.
//
// Track 4C replaces the old periodic sine grid with domain-warped value-noise
// FBM, so the Nordic river and sea show organic chop with ZERO repeating
// diagonal or horizontal stripe bands. Every original uniform is unchanged.

shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.10, 0.28, 0.32, 1.0);
uniform vec4 deep_color : source_color = vec4(0.05, 0.14, 0.20, 1.0);
uniform vec4 sky_color : source_color = vec4(0.62, 0.72, 0.86, 1.0);
uniform vec4 foam_color : source_color = vec4(0.84, 0.88, 0.84, 1.0);

// World-space ripple field: a few crossed sine waves, no texture fetches.
uniform float ripple_scale = 0.16;
uniform float ripple_speed = 0.55;
uniform float ripple_strength = 0.30;

// Depth response. `deep_distance` is the water depth (metres) at which the
// deep colour fully takes over; `foam_distance` is the shallow band that
// carries the shore foam.
uniform float deep_distance = 7.5;
uniform float foam_distance = 1.4;
uniform float fresnel_power = 4.0;
uniform float min_alpha = 0.62;
uniform float max_alpha = 0.94;

// --- Track 1B: flowing Nordic water & sun glint -----------------------
// Downstream direction in world XZ and how fast the current carries the wave
// field: the river bends visually without moving the plane itself.
uniform vec2 flow_dir = vec2(0.7, 0.35);
uniform float flow_speed = 0.55;
// A finer, faster ripple octave breaks the main swell into small chop.
uniform float secondary_ripple_scale = 3.1;
uniform float secondary_ripple_strength = 0.16;
// Direction toward the sun (same stylised key as the masonry/terrain shaders).
uniform vec3 sun_dir = vec3(-0.45, 0.35, 0.82);
uniform vec3 sun_color = vec3(1.0, 0.88, 0.70);
uniform float sun_glint_power = 190.0;
uniform float sun_glint_strength = 1.35;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

// Cheap crossing wave field. Values are in [-1, 1].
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
		p = p * 2.03 + vec2(17.3, 9.1);
		amp *= 0.5;
	}
	return sum;
}

// Domain-warped FBM swell. There is no fixed wavelength or direction in the
// field, so the surface never resolves into repeating stripe bands.
float water_swell(vec2 p, float t) {
	vec2 warp = vec2(
		fbm2(p * 1.7 + vec2(t * 0.31, 4.1)),
		fbm2(p * 1.7 + vec2(9.3, -t * 0.27))
	);
	return fbm2(p + (warp - 0.5) * 1.8 + vec2(0.0, t * 0.12)) - 0.5;
}

// Finer, faster wind chop, also domain-warped so it reads as scattered
// texture rather than a regular lattice.
float ripple_field(vec2 p, float t) {
	vec2 warp = vec2(
		fbm2(p * 3.1 + vec2(-t * 0.45, 5.7)),
		fbm2(p * 3.1 + vec2(2.4, t * 0.38))
	);
	return fbm2(p + (warp - 0.5) * 2.1 + vec2(t * 0.20, -t * 0.16)) - 0.5;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 n = normalize(v_world_normal);

	// Current-advected coordinates: waves travel downstream while the surface
	// plane and its world position stay fixed.
	vec2 p = v_world_pos.xz;
	vec2 flow = normalize(flow_dir + vec2(1e-5, 0.0));
	vec2 advect = flow * TIME * flow_speed;
	vec2 p_flow = p - advect;
	float t = TIME * ripple_speed;

	// Two domain-warped FBM octaves: broad swell at 0.22 m^-1 and fine chop at
	// 0.65 m^-1, sampled with small finite steps so they combine into crisp
	// non-repeating chop.
	float step_m = 0.35;
	vec2 swell_p = p_flow * 0.22 + flow * 0.35;
	vec2 chop_p = p_flow * 0.65 - flow * 0.60;
	float h0 = water_swell(swell_p, t);
	float hx = water_swell(swell_p + vec2(step_m * 0.22, 0.0), t);
	float hz = water_swell(swell_p + vec2(0.0, step_m * 0.22), t);
	float s0 = ripple_field(chop_p, t * 1.7);
	float sx = ripple_field(chop_p + vec2(0.09 * 0.65, 0.0), t * 1.7);
	float sz = ripple_field(chop_p + vec2(0.0, 0.09 * 0.65), t * 1.7);
	vec3 swell = vec3(h0 - hx, 0.0, h0 - hz) * ripple_strength;
	vec3 chop = vec3(s0 - sx, 0.0, s0 - sz) * secondary_ripple_strength;

	// Distance-band-limit the wave field. Fine chop is invisible (and pure
	// moiré) past ~110 m, while the primary swell flattens out toward the
	// horizon so the surface reads as calm deep water rather than a noisy
	// repeating grid.
	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	float chop_fade = 1.0 - smoothstep(25.0, 110.0, cam_dist);
	float swell_fade = 1.0 - smoothstep(110.0, 260.0, cam_dist);
	n = normalize(n + swell * swell_fade + chop * chop_fade);

	// Opaque depth under this water fragment, in metres. Clamped to the band
	// this look is authored for: the heightfield steps and the far sea floor
	// must never push a fragment past the deep colour and re-introduce a
	// hard tonal step inside one continuous river.
	float raw_depth = texture(depth_texture, SCREEN_UV).x;
	vec3 ndc = vec3(SCREEN_UV, raw_depth) * 2.0 - 1.0;
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float bottom_depth = -view.z;
	float surface_depth = -VERTEX.z;
	float water_depth = clamp(bottom_depth - surface_depth, 0.0, 12.0);
	// The underlying heightfield is stepped, so a raw depth read turns shallow
	// water into stair-stepped contour bands. Nudge the depth with a smooth
	// domain-warped noise so the shallow/deep gradient and foam wash read as
	// continuous water.
	float d_noisy = water_depth + (fbm2(p_flow * 0.18 + vec2(t * 0.05, 0.0)) - 0.5) * 0.55;
	d_noisy = max(d_noisy, 0.0);
	float depth_t = clamp(d_noisy / deep_distance, 0.0, 1.0);

	// Smooth Nordic river/sea depth transition: shallow teal easing into deep
	// steel blue with no stepped contour bands. A darker rim where the water
	// first meets land keeps the shoreline grounded.
	vec3 water = mix(shallow_color.rgb, deep_color.rgb, smoothstep(0.0, 0.85, depth_t));
	water = mix(water, deep_color.rgb, smoothstep(0.55, 1.0, depth_t) * 0.35);
	water *= mix(0.72, 1.0, smoothstep(0.0, 5.0, d_noisy));

	// Fresnel sky reflection: strong at grazing angles, faint looking down.
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float fresnel = pow(1.0 - clamp(dot(n, view_dir), 0.0, 1.0), fresnel_power);
	fresnel = mix(0.04, 1.0, fresnel);
	vec3 sky = sky_color.rgb;
	vec3 col = mix(water, sky, fresnel * 0.55);

	// Crisp sun glint: a tight Blinn-style highlight broken up by the fine
	// ripple field so it reads as scattered sparkles rather than a blob.
	vec3 sun = normalize(sun_dir);
	vec3 halfway = normalize(sun + view_dir);
	float glint = pow(max(dot(n, halfway), 0.0), sun_glint_power);
	float sparkle = 0.55 + 0.75 * smoothstep(-0.15, 0.65, s0);
	glint *= sun_glint_strength * sparkle * (0.35 + 0.65 * fresnel);
	col += sun_color.rgb * glint;

	// Softer shoreline foam: a wide, feathered wash modulated by two octaves of
	// FBM so the rocky island waterline dissolves organically into the rock
	// instead of drawing a hard bright ring (the old stepped depth read made
	// that ring look like a sawtooth comb along the crag).
	float foam = 1.0 - smoothstep(0.02, foam_distance * 1.9, d_noisy);
	foam = pow(clamp(foam, 0.0, 1.0), 1.6);
	float foam_noise = fbm2(p_flow * 1.35 + vec2(t * 0.8, -t * 0.6));
	float foam_fine = fbm2(p_flow * 4.6 + vec2(-t * 1.1, t * 0.9));
	foam_noise = mix(foam_noise, foam_fine, 0.32);
	foam_noise = mix(0.5, foam_noise, 0.85);
	foam *= 0.30 + 0.70 * smoothstep(0.15, 0.85, foam_noise);
	col = mix(col, foam_color.rgb, clamp(foam, 0.0, 1.0) * 0.42);

	// Melt into the horizon: distant water converges on the exact sky horizon
	// colour (main.gd keeps sky_color synced to it). The blend is pushed out to
	// 320..740 m to match the 240..680 m depth fog, so the moat around
	// Bagaholmen and the east/west river arms keep ONE continuous rich
	// blue-teal surface with no pale pasted-lake seam in plan view.
	float horizon = smoothstep(320.0, 740.0, cam_dist);
	col = mix(col, sky_color.rgb, horizon);

	ALBEDO = col;
	ROUGHNESS = mix(0.08, 0.30, depth_t);
	ROUGHNESS = mix(ROUGHNESS, 0.05, clamp(glint, 0.0, 1.0));
	SPECULAR = 0.65;
	METALLIC = 0.0;
	ALPHA = clamp(mix(min_alpha, max_alpha, max(depth_t, fresnel)) + foam * 0.16, 0.0, 0.96);

	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
