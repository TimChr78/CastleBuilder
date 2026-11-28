// Keepwright — lightweight procedural water surface.
//
// A single large plane under each site provides the lake, sea and river. The
// shader animates subtle ripple normals, mixes shallow/deep water colour from
// the opaque depth buffer, adds a Fresnel sky reflection and paints shore foam
// where the water is shallow. It samples no colour textures, so it stays cheap
// even at full-screen coverage.
//
// Track 1B adds a directional river current, a second finer ripple octave and
// a crisp sun specular glint, so the Nordic river and sea sparkle at golden
// hour instead of reading as flat glass. Every original uniform is unchanged.

shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.16, 0.42, 0.40, 1.0);
uniform vec4 deep_color : source_color = vec4(0.05, 0.18, 0.23, 1.0);
uniform vec4 sky_color : source_color = vec4(0.62, 0.72, 0.86, 1.0);
uniform vec4 foam_color : source_color = vec4(0.84, 0.88, 0.84, 1.0);

// World-space ripple field: a few crossed sine waves, no texture fetches.
uniform float ripple_scale = 0.16;
uniform float ripple_speed = 0.55;
uniform float ripple_strength = 0.30;

// Depth response. `deep_distance` is the water depth (metres) at which the
// deep colour fully takes over; `foam_distance` is the shallow band that
// carries the shore foam.
uniform float deep_distance = 14.0;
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
float wave_field(vec2 p, float t) {
	float w = 0.0;
	w += sin(dot(p, vec2(0.80, 0.60)) * 1.7 + t * 1.10);
	w += 0.50 * sin(dot(p, vec2(-0.50, 0.86)) * 3.1 - t * 1.60);
	w += 0.25 * sin(dot(p, vec2(0.94, -0.34)) * 5.3 + t * 2.30);
	return w;
}

// Fine wind chop, slightly advected faster than the main current.
float ripple_field(vec2 p, float t) {
	float w = 0.0;
	w += sin(dot(p, vec2(0.36, 0.93)) * 7.7 + t * 3.40);
	w += 0.55 * sin(dot(p, vec2(-0.88, 0.47)) * 12.3 - t * 4.10);
	w += 0.30 * sin(dot(p, vec2(0.62, -0.78)) * 19.1 + t * 5.70);
	return w;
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
	vec2 p_flow = p - flow * TIME * flow_speed;
	float t = TIME * ripple_speed;

	// Animate the main swell plus a finer ripple octave, differentiated with
	// small finite steps so the two fields combine into crisp chop.
	float step_m = 0.35;
	float h0 = wave_field(p_flow * ripple_scale, t);
	float hx = wave_field((p_flow + vec2(step_m, 0.0)) * ripple_scale, t);
	float hz = wave_field((p_flow + vec2(0.0, step_m)) * ripple_scale, t);
	float s0 = ripple_field(p_flow * secondary_ripple_scale, t * 1.7);
	float sx = ripple_field((p_flow + vec2(0.09, 0.0)) * secondary_ripple_scale, t * 1.7);
	float sz = ripple_field((p_flow + vec2(0.0, 0.09)) * secondary_ripple_scale, t * 1.7);
	vec3 swell = vec3(h0 - hx, 0.0, h0 - hz) * ripple_strength;
	vec3 chop = vec3(s0 - sx, 0.0, s0 - sz) * secondary_ripple_strength;

	// Distance-band-limit the wave field. Fine chop is invisible (and pure
	// moiré) past ~60 m, while the primary swell flattens out toward the
	// horizon so the surface reads as calm deep water rather than a noisy
	// repeating grid.
	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	float chop_fade = 1.0 - smoothstep(25.0, 90.0, cam_dist);
	float swell_fade = 1.0 - smoothstep(120.0, 300.0, cam_dist);
	n = normalize(n + swell * swell_fade + chop * chop_fade);

	// Opaque depth under this water fragment, in metres.
	float raw_depth = texture(depth_texture, SCREEN_UV).x;
	vec3 ndc = vec3(SCREEN_UV, raw_depth) * 2.0 - 1.0;
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float bottom_depth = -view.z;
	float surface_depth = -VERTEX.z;
	float water_depth = max(bottom_depth - surface_depth, 0.0);
	// The underlying heightfield is stepped, so a raw depth read turns shallow
	// water into stair-stepped contour bands. Nudge the depth with the live wave
	// field so the shallow/deep gradient and foam wash read as smooth water.
	float d_noisy = water_depth + (wave_field(p_flow * 0.45, t * 0.25) * 0.35);
	d_noisy = max(d_noisy, 0.0);
	float depth_t = clamp(d_noisy / deep_distance, 0.0, 1.0);

	// Rich emerald shallows easing through a teal mid-band into deep Nordic
	// steel blue, with a darker rim where the water first meets land.
	vec3 mid_color = mix(shallow_color.rgb, deep_color.rgb, 0.42);
	vec3 water = mix(shallow_color.rgb, mid_color, smoothstep(0.0, 0.55, depth_t));
	water = mix(water, deep_color.rgb, smoothstep(0.42, 1.0, depth_t));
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

	// Softer shoreline foam: a wider, gentler wash with two noise octaves so
	// the waterline fades instead of drawing a hard bright ring.
	float foam = 1.0 - smoothstep(0.05, foam_distance * 1.6, d_noisy);
	foam = pow(clamp(foam, 0.0, 1.0), 1.35);
	float foam_noise = wave_field(p_flow * 1.9, t * 0.8) * 0.5 + 0.5;
	foam_noise = mix(foam_noise, smoothstep(-0.2, 0.6, s0), 0.35);
	foam *= 0.55 + 0.45 * foam_noise;
	col = mix(col, foam_color.rgb, clamp(foam, 0.0, 1.0) * 0.44);

	// Melt into the horizon: distant water converges on the sky band so the
	// finite plane edge is never visible as a hard line against the sky.
	float horizon = smoothstep(150.0, 400.0, cam_dist);
	col = mix(col, sky_color.rgb * 0.85, horizon);

	ALBEDO = col;
	ROUGHNESS = mix(0.08, 0.30, depth_t);
	ROUGHNESS = mix(ROUGHNESS, 0.05, clamp(glint, 0.0, 1.0));
	SPECULAR = 0.65;
	METALLIC = 0.0;
	ALPHA = clamp(mix(min_alpha, max_alpha, max(depth_t, fresnel)) + foam * 0.16, 0.0, 0.96);

	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
