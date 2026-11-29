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
//
// Loop 10A fixes the Vulkan Forward+ Reversed-Z depth read (depth_texture is
// already [0, 1] there, unlike OpenGL Compatibility's [-1, 1]) and treats far
// clip / open-ocean pixels as deep water, so the coastal sea and river mouths
// keep their rich deep Nordic sapphire-teal instead of washing out to grey.

shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, ambient_light_disabled, diffuse_burley, specular_schlick_ggx;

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
uniform float deep_distance = 2.8;
uniform float foam_distance = 0.95;
uniform float fresnel_power = 4.2;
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
uniform float sun_glint_strength = 0.45;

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
	// Second swell octave rotated 37° at a different spatial scale, blended
	// 50/50 with the primary field. Two incommensurate rotated lattices mean
	// neither Plan nor Hero view can resolve the caustic/swell tiling into a
	// repeating pattern.
	mat2 swell_rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	vec2 swell_p2 = swell_rot * p_flow * 0.145 + flow * 0.12;
	float h0a = water_swell(swell_p, t);
	float hxa = water_swell(swell_p + vec2(step_m * 0.22, 0.0), t);
	float hza = water_swell(swell_p + vec2(0.0, step_m * 0.22), t);
	float h0b = water_swell(swell_p2, t);
	float hxb = water_swell(swell_p2 + vec2(step_m * 0.145, 0.0), t);
	float hzb = water_swell(swell_p2 + vec2(0.0, step_m * 0.145), t);
	float h0 = mix(h0a, h0b, 0.5);
	float hx = mix(hxa, hxb, 0.5);
	float hz = mix(hza, hzb, 0.5);
	float s0 = ripple_field(chop_p, t * 1.7);
	float sx = ripple_field(chop_p + vec2(0.09 * 0.65, 0.0), t * 1.7);
	float sz = ripple_field(chop_p + vec2(0.0, 0.09 * 0.65), t * 1.7);
	vec3 swell = vec3(h0 - hx, 0.0, h0 - hz) * ripple_strength;
	vec3 chop = vec3(s0 - sx, 0.0, s0 - sz) * secondary_ripple_strength;

	// Distance-band-limit the wave field. Fine chop is invisible (and pure
	// moiré) far out, while the primary swell and the broad ocean octave carry
	// real rolling maritime relief all the way to the distant Welsh isles
	// behind the Headland castle, instead of flattening to flat pale grey.
	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	float chop_fade = 1.0 - smoothstep(32.0, 110.0, cam_dist);
	float swell_fade = 1.0 - smoothstep(220.0, 700.0, cam_dist);
	// Broad open-ocean swell: a very low-frequency octave that gives the
	// Headland sea rolling swells, dark blue troughs and sunlit glints far into
	// the distance. Fades smoothly out over 450..900 m.
	vec2 ocean_p = p_flow * 0.075;
	float o0 = water_swell(ocean_p, t * 0.30);
	float ox = water_swell(ocean_p + vec2(0.045, 0.0), t * 0.30);
	float oz = water_swell(ocean_p + vec2(0.0, 0.045), t * 0.30);
	vec3 ocean = vec3(o0 - ox, 0.0, o0 - oz) * 0.22;
	float ocean_fade = 1.0 - smoothstep(450.0, 900.0, cam_dist);
	n = normalize(n + swell * swell_fade + chop * chop_fade + ocean * ocean_fade);

	// Opaque depth under this water fragment, in metres. Clamped to the band
	// this look is authored for: the heightfield steps and the far sea floor
	// must never push a fragment past the deep colour and re-introduce a
	// hard tonal step inside one continuous river.
	//
	// CRITICAL (Vulkan Forward+ vs OpenGL Compatibility): Godot's depth_texture
	// already stores Reversed-Z in [0, 1] on Forward+ (Vulkan/Metal/D3D12).
	// Remapping it with * 2.0 - 1.0 corrupts the reconstructed view depth on
	// Vulkan, so the coastal ocean reads as flat pale grey-blue and the
	// playable shoreline tears away from the horizon river arms. Only the
	// Compatibility (OpenGL) renderer stores [-1, 1] and needs the remap.
	float raw_depth = texture(depth_texture, SCREEN_UV).x;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_depth * 2.0 - 1.0);
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_depth);
#endif
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float bottom_depth = -view.z;
	float surface_depth = -VERTEX.z;
	float water_depth = clamp(bottom_depth - surface_depth, 0.0, 12.0);
	// Open ocean and river mouths beyond the terrain mesh sample the far clip
	// (0.0 in Vulkan Reversed-Z, 1.0 in OpenGL). Those pixels must read as deep
	// water, never as a 0 m shallow shelf that paints a bright foam band across
	// the whole sea.
	if (bottom_depth <= 0.0 || bottom_depth > 2000.0) {
		water_depth = 12.0;
	}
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
	vec3 water = mix(shallow_color.rgb, deep_color.rgb, smoothstep(0.0, 0.78, depth_t));
	water = mix(water, deep_color.rgb, smoothstep(0.55, 1.0, depth_t) * 0.35);
	water *= mix(0.84, 1.0, smoothstep(0.0, 2.5, d_noisy));
	// Phase 14B: gently restore blue-green saturation so both the near shallows
	// and the far reaches keep an unmistakable Nordic teal instead of drifting
	// desaturated grey-blue under the warm autumn sky.
	float water_luma = dot(water, vec3(0.299, 0.587, 0.114));
	water = clamp(mix(vec3(water_luma), water, 1.10), vec3(0.0), vec3(1.0));

	// Fresnel sky reflection: strong at grazing angles, faint looking down.
	// The blend is kept slightly below full so the Headland sea keeps its rich
	// deep sapphire-teal colour instead of washing out to flat pale grey.
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float fresnel = pow(1.0 - clamp(dot(n, view_dir), 0.0, 1.0), fresnel_power);
	fresnel = mix(0.04, 1.0, fresnel);
	// Phase 14B: pull the sky reflection 62% toward a cool slate-teal before the
	// Fresnel blend. Autumn's warm golden sky can no longer turn the river
	// murky brown-grey, and the blue-green Nordic body contrasts against the
	// warm orange autumn trees. The far-horizon melt below still uses the true
	// sky colour so the waterline meets the sky exactly.
	vec3 cool_sky = mix(sky_color.rgb, vec3(0.22, 0.42, 0.56), 0.62);
	vec3 col = mix(water, cool_sky, fresnel * 0.28);

	// Crisp sun glint: a tight Blinn-style highlight broken up by the fine
	// ripple field so it reads as scattered sparkles rather than a blob.
	vec3 sun = normalize(sun_dir);
	// Subsurface teal-turquoise scatter on sunlit wave crests keeps the near
	// water luminous rather than a flat opaque sheet.
	float crest = smoothstep(-0.05, 0.45, h0);
	float sun_face = clamp(dot(n, sun), 0.0, 1.0);
	col += vec3(0.10, 0.32, 0.28) * (crest * sun_face * (1.0 - fresnel) * 0.20);
	vec3 halfway = normalize(sun + view_dir);
	float glint = pow(max(dot(n, halfway), 0.0), sun_glint_power);
	float sparkle = 0.60 + 0.35 * smoothstep(-0.15, 0.65, s0);
	glint *= sun_glint_strength * sparkle * (0.35 + 0.65 * fresnel);
	// Hard-clamp the specular streak: the east river arm was blowing out to a
	// chrome-white band in Plan view. 0.22 keeps a calm painterly sparkle with
	// no diagonal rain-like glare streaks.
	glint = clamp(glint, 0.0, 0.22);
	// Calm overhead plan-view specular so the river never flashes chrome/ice
	// when viewed nearly straight down, while keeping hero/headland waves crisp.
	float top_down = smoothstep(0.28, 0.68, abs(view_dir.y));
	glint *= (1.0 - top_down * 0.90);
	col += sun_color.rgb * glint;

	// Thin, broken shoreline foam. The band is narrow and heavily masked by the
	// warped noise, so roughly 60% of the rock edge keeps NO foam at all and
	// only delicate natural lapping wisps survive — never a glowing white skirt.
	float foam = 1.0 - smoothstep(0.02, foam_distance * 1.1, d_noisy);
	foam = pow(clamp(foam, 0.0, 1.0), 1.9);
	// Domain warp the foam field so lapping water reads as delicate organic
	// lace rather than bright painted stripes along both banks.
	vec2 foam_warp = vec2(
		fbm2(p_flow * 0.60 + vec2(t * 0.20, 3.7)),
		fbm2(p_flow * 0.60 + vec2(8.2, -t * 0.18))
	) - 0.5;
	float foam_noise = fbm2(p_flow * 1.35 + foam_warp * 0.90 + vec2(t * 0.8, -t * 0.6));
	float foam_fine = fbm2(p_flow * 4.6 + foam_warp * 0.50 + vec2(-t * 1.1, t * 0.9));
	foam_noise = mix(foam_noise, foam_fine, 0.32);
	foam_noise = mix(0.5, foam_noise, 0.85);
	// Hard noise gate: below ~0.26 there is no foam, so the band breaks into
	// scattered wisps instead of tracing the whole coastline in white. The
	// softer 0.26..0.72 ramp feathers the edge organically, melting the hard
	// polygonal heightfield shoreline into a delicate lace.
	foam *= smoothstep(0.26, 0.72, foam_noise);
	foam = clamp(foam, 0.0, 1.0);
	// Clearly visible delicate lapping foam around both Bohus and Headland cliff
	// shorelines, still capped below the sunlit stone so it never glows.
	col = mix(col, foam_color.rgb * 0.92, foam * 0.48);

	// Melt into the horizon: distant water converges on the exact sky horizon
	// colour (main.gd keeps sky_color synced to it). The 420..960 m blend sits
	// inside the depth fog, so the rich deep maritime sapphire-teal stays
	// across the whole midground behind the castle instead of washing out, and
	// only the far water dissolves into the distant isles and sky. The gentle
	// pow(horizon, 0.90) curve keeps the near/mid sea deep while letting the
	// far water lift smoothly.
	float horizon = smoothstep(420.0, 960.0, cam_dist);
	horizon = pow(horizon, 0.90);
	col = mix(col, sky_color.rgb, horizon);

	ALBEDO = col;
	ROUGHNESS = mix(0.20, 0.36, depth_t);
	ROUGHNESS = mix(ROUGHNESS, 0.14, clamp(glint, 0.0, 0.70));
	ROUGHNESS = mix(ROUGHNESS, 0.85, top_down * 0.96);
	SPECULAR = mix(0.32, 0.03, top_down);
	METALLIC = 0.0;
	// Opaque by 0.35 depth so the stepped underwater terrain mesh edge never
	// shows through the surface as a hard shelf line.
	ALPHA = clamp(mix(0.74, 1.0, smoothstep(0.0, 0.35, max(depth_t, fresnel * 0.50))) + foam * 0.14, 0.0, 1.0);
	// Ambient light is disabled below (SDFGI cascade boundaries were painting a
	// circular dark disc around Bagaholmen), so carry the body colour emissively.
	EMISSION = col * 0.28;

	vec3 final_n = normalize(mix(n, v_world_normal, top_down * 0.58));
	NORMAL = normalize((VIEW_MATRIX * vec4(final_n, 0.0)).xyz);
}
