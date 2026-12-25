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
//
// Phase 21A replaces the flat teal fake with a Schlick Fresnel mirror: the
// reflected ray is shaded with the live sky gradient plus the same lit
// cream-gold cumulus deck the sky shader paints, so the Bohus river and the
// Baltic reflect real bright weather while steep down-looks stay deep teal.

shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, ambient_light_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.10, 0.28, 0.32, 1.0);
uniform vec4 deep_color : source_color = vec4(0.05, 0.14, 0.20, 1.0);
uniform vec4 sky_color : source_color = vec4(0.62, 0.72, 0.86, 1.0);
uniform bool use_sky_panorama = false;
uniform sampler2D sky_panorama : source_color, filter_linear, repeat_disable;
uniform mat3 world_to_sky;
uniform vec4 foam_color : source_color = vec4(0.84, 0.88, 0.84, 1.0);

// World-space ripple field: a few crossed sine waves, no texture fetches.
uniform float ripple_scale = 0.16;
uniform float ripple_speed = 0.55;
uniform float ripple_strength = 0.30;

// Depth response. `deep_distance` is the water depth (metres) at which the
// deep colour fully takes over; `foam_distance` is the shallow band that
// carries the shore foam.
uniform float deep_distance = 2.8;
uniform float foam_distance = 1.35;
uniform float fresnel_power = 4.2;
uniform float min_alpha = 0.62;
uniform float max_alpha = 0.94;
// Phase 29A: driven directly by main.gd in Winter, so the cold slate water
// never misses the season just because the sky's chroma heuristic misreads it.
uniform bool summer_water = false;
uniform bool bohus_river = false;
uniform bool sheltered_lake = false;
uniform bool trakai_lake = false;
uniform float winter_factor : hint_range(0.0, 1.0) = 0.0;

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
// Phase 38B: opaque scene colour for cheap screen-space reflections. The water
// material is blend_mix / depth_draw_never, so Forward+'s built-in opaque SSR
// pass never sees it; these reflections are marched by hand below.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;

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
		p = p * 2.03 + vec2(17.3, 9.1);
		amp *= 0.5;
	}
	return sum;
}

// --- Analytic wave slopes ---------------------------------------------------
// The surface normal used to come from forward differences, h(p) - h(p + d),
// which cost three full domain-warped fields (nine fbm2) per wave layer. These
// return value and gradient from one evaluation per field (chain rule through
// the warp). A forward difference over a step of s lattice cells attenuates an
// octave's slope by 1/(1 + 0.4 s^2) (fitted on the value noise, within 1% up
// to s = 1.6), so each octave is weighted by that factor and the result keeps
// the old normals' strength and band limit. `step_p` is the old difference
// step in the field's own units.
vec3 value_noise2_grad(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 du = 6.0 * f * (1.0 - f);
	vec4 g = textureGather(cb_noise_lattice, (i + 1.0) * (1.0 / 256.0));
	float k1 = g.z - g.w;
	float k2 = g.x - g.w;
	float k3 = g.w - g.z - g.x + g.y;
	return vec3(g.w + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
		du * vec2(k1 + k3 * u.y, k2 + k3 * u.x));
}

vec3 fbm2_grad(vec2 p, float step_p) {
	vec3 sum = vec3(0.0);
	float amp = 0.5;
	float freq = 1.0;
	for (int i = 0; i < 4; i++) {
		vec3 n = value_noise2_grad(p);
		float s = step_p * freq;
		sum += amp * vec3(n.x, n.yz * freq / (1.0 + 0.4 * s * s));
		p = p * 2.03 + vec2(17.3, 9.1);
		amp *= 0.5;
		freq *= 2.03;
	}
	return sum;
}

// Domain-warped FBM value (x, centred on 0) and gradient (yz): the warp has
// no fixed wavelength or direction, so the surface never resolves into
// repeating stripe bands. `wf` is the warp frequency, `wa` its amplitude.
vec3 warped_field_grad(vec2 p, float step_p, float wf, float wa, vec2 oa, vec2 ob, vec2 oc) {
	vec3 a = fbm2_grad(p * wf + oa, step_p * wf);
	vec3 b = fbm2_grad(p * wf + ob, step_p * wf);
	vec2 q = p + (vec2(a.x, b.x) - 0.5) * wa + oc;
	// dq/dp = I + wa * wf * [grad a; grad b]. The warp stretches the old
	// difference step by |dq/dp| in the base field, so band-limit it with the
	// stretched step (RMS of both columns).
	vec2 ga = a.yz * (wa * wf);
	vec2 gb = b.yz * (wa * wf);
	vec2 col_x = vec2(1.0 + ga.x, gb.x);
	vec2 col_z = vec2(ga.y, 1.0 + gb.y);
	float stretch = sqrt(0.5 * (dot(col_x, col_x) + dot(col_z, col_z)));
	vec3 c = fbm2_grad(q, step_p * stretch);
	vec2 grad = vec2(c.y * (1.0 + ga.x) + c.z * gb.x, c.y * ga.y + c.z * (1.0 + gb.y));
	return vec3(c.x - 0.5, grad);
}

// Broad swell.
vec3 water_swell_grad(vec2 p, float t, float step_p) {
	return warped_field_grad(p, step_p, 1.7, 1.8,
		vec2(t * 0.31, 4.1), vec2(9.3, -t * 0.27), vec2(0.0, t * 0.12));
}

// Finer, faster wind chop.
vec3 ripple_field_grad(vec2 p, float t, float step_p) {
	return warped_field_grad(p, step_p, 3.1, 2.1,
		vec2(-t * 0.45, 5.7), vec2(2.4, t * 0.38), vec2(t * 0.20, -t * 0.16));
}

// Reversed-Z view-space linear depth at a screen UV. This is the exact same
// reconstruction the body below uses for SCREEN_UV: Vulkan Forward+ stores
// Reversed-Z in [0, 1], OpenGL Compatibility in [-1, 1]. Shared with the
// screen-space reflection march so both read depth identically.
vec3 view_depth_position(vec2 uv, mat4 inv_proj) {
	float raw = texture(depth_texture, uv).x;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(uv * 2.0 - 1.0, raw * 2.0 - 1.0);
#else
	vec3 ndc = vec3(uv * 2.0 - 1.0, raw);
#endif
	vec4 view = inv_proj * vec4(ndc, 1.0);
	return view.xyz / view.w;
}

float view_linear_depth(vec2 uv, mat4 inv_proj) {
	return -view_depth_position(uv, inv_proj).z;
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
	vec2 cross_flow = vec2(-flow.y, flow.x);
	// Stretch Bohus wave crests down-current while preserving the sea and lake fields.
	mat2 wave_axes = mat2(vec2(flow.x * 0.65, cross_flow.x * 1.45),
		vec2(flow.y * 0.65, cross_flow.y * 1.45));
	if (!bohus_river) {
		wave_axes = mat2(vec2(1.0, 0.0), vec2(0.0, 1.0));
	}
	float t = TIME * ripple_speed;

	// Two domain-warped FBM octaves: broad swell at 0.22 m^-1 and fine chop at
	// 0.65 m^-1. Slopes are analytic but band-limited as if sampled with the
	// small finite steps below, so they combine into crisp non-repeating chop.
	float step_m = 0.35;
	vec2 swell_p = p_flow * 0.22 + flow * 0.35;
	vec2 chop_p = wave_axes * p_flow * 0.65 - flow * 0.60;
	// Second swell octave rotated 37° at a different spatial scale, blended
	// 50/50 with the primary field. Two incommensurate rotated lattices mean
	// neither Plan nor Hero view can resolve the caustic/swell tiling into a
	// repeating pattern.
	mat2 swell_rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	vec2 swell_p2 = swell_rot * p_flow * 0.145 + flow * 0.12;
	// Each slope term below equals the former forward difference
	// h(p) - h(p + d) = -dot(grad h, d), from one analytic evaluation.
	vec3 swell_a = water_swell_grad(swell_p, t, step_m * 0.22);
	vec3 swell_b = water_swell_grad(swell_p2, t, step_m * 0.145);
	float h0 = mix(swell_a.x, swell_b.x, 0.5);
	vec2 swell_slope = -mix(swell_a.yz * (step_m * 0.22), swell_b.yz * (step_m * 0.145), 0.5);
	vec2 chop_d0 = wave_axes[0] * (0.09 * 0.65);
	vec2 chop_d1 = wave_axes[1] * (0.09 * 0.65);
	vec3 chop_f = ripple_field_grad(chop_p, t * 1.7, length(chop_d0));
	float s0 = chop_f.x;
	vec2 gs = chop_f.yz;
	vec3 swell = vec3(swell_slope.x, 0.0, swell_slope.y) * ripple_strength;
	vec3 chop = vec3(-dot(gs, chop_d0), 0.0, -dot(gs, chop_d1)) * secondary_ripple_strength;

	// Distance-band-limit the wave field. Fine chop is invisible (and pure
	// moiré) far out, while the primary swell and the broad ocean octave carry
	// real rolling maritime relief all the way to the distant Welsh isles
	// behind the Headland castle, instead of flattening to flat pale grey.
	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	// Phase 42B: the fine wind chop now survives out to ~160 m, so the
	// overhead Plan Summer river and the near Headland sea keep crisp wavelets
	// and micro-glints instead of flattening into a milky sheet. Still faded
	// before it can alias into moire.
	float chop_fade = 1.0 - smoothstep(
		bohus_river ? 75.0 : (trakai_lake ? 32.0 : 48.0),
		bohus_river ? 220.0 : (trakai_lake ? 95.0 : 160.0),
		cam_dist
	);
	float swell_fade = 1.0 - smoothstep(220.0, 700.0, cam_dist);
	// Broad open-ocean swell: a very low-frequency octave that gives the
	// Headland sea rolling swells, dark blue troughs and sunlit glints far into
	// the distance. Fades smoothly out over 450..900 m.
	vec2 ocean_p = p_flow * 0.075;
	vec2 go = water_swell_grad(ocean_p, t * 0.30, 0.045).yz * -0.045;
	vec3 ocean = vec3(go.x, 0.0, go.y) * 0.22;
	float ocean_fade = 1.0 - smoothstep(450.0, 900.0, cam_dist);

	// --- Phase 43B: distance-resilient medium-wavelength swell ---------------
	// Plan Summer's channel centre and Headland's open sea read slightly flat
	// and grey at 60..240 m because the fine chop above has already faded and
	// the primary swell is too small-scaled to survive downsampling. This layer
	// carries two incommensurate medium wavelengths (0.085 m^-1 sea swell and
	// 0.22 m^-1 wind swell), both domain-warped so they NEVER resolve into
	// periodic stripe bands, and holds full strength out to 240 m. The gain
	// also rises gently with cam_dist, so the far water gains legible sunlit
	// facets instead of collapsing into a flat grey mirror at Plan/Headland
	// range. It only perturbs the direct NORMAL (not n_refl), so SSR of nearby
	// cliffs and towers stays crisp while the surface itself reads as living
	// water.
	vec2 med_swell_p = p_flow * 0.085 + flow * 0.20;
	mat2 med_rot = mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * wave_axes;
	vec2 wind_swell_p = med_rot * p_flow * 0.22 + flow * 0.55;
	vec3 med_f = water_swell_grad(med_swell_p, t * 0.62, step_m * 0.085);
	float m0 = med_f.x;
	vec2 gm = med_f.yz * (step_m * 0.085);
	vec2 wind_d0 = med_rot[0] * (step_m * 0.22);
	vec2 wind_d1 = med_rot[1] * (step_m * 0.22);
	vec2 gw = ripple_field_grad(wind_swell_p, t * 1.05, length(wind_d0)).yz;
	// Combined facet field, normalised so neither octave can dominate as the
	// camera pulls back and the sampling footprint grows.
	// Phase 46B: the medium-swell slope is raised 35% so sun-glint specular
	// catches swell crests across Plan Summer's channel and Headland's open
	// sea, and the surface reads as actively moving at every camera distance.
	vec3 med_swell = vec3(
		-gm.x * 0.70 - dot(gw, wind_d0) * 0.30,
		0.0,
		-gm.y * 0.70 - dot(gw, wind_d1) * 0.30
	) * ripple_strength * 1.35;
	// Full strength to 240 m, then a slow falloff so the extreme horizon keeps
	// its calm mirror instead of shimmering into aliased noise.
	float med_fade = 1.0 - smoothstep(240.0, 780.0, cam_dist);
	// Gently strengthen with distance: 1.0 near camera up to ~1.55 out at
	// Plan/Headland range, so the medium swell never fades into a flat mirror.
	float med_gain = 1.0 + smoothstep(24.0, 240.0, cam_dist) * 0.55;
	float summer = summer_water ? 1.0 : 0.0;
	// The river keeps crisp wind chop & wavelets catching sunlit glints.
	float chop_gain = bohus_river ? 2.65 : 1.0 + 0.42 * summer;
	float wavelet_gain = bohus_river ? 2.15 : 1.0 + 0.32 * summer;
	n = normalize(n + swell * swell_fade + chop * chop_fade * chop_gain
		+ ocean * ocean_fade + med_swell * med_fade * med_gain * wavelet_gain);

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
	// Phase 38B: the reconstruction now lives in view_linear_depth() so the SSR
	// march below reads the depth buffer with the exact same maths.
	vec3 bottom_view = view_depth_position(SCREEN_UV, INV_PROJECTION_MATRIX);
	float bottom_depth = -bottom_view.z;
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
	// Phase 43B: sharper, multi-scale shoreline noise. The old single low
	// frequency band (0.18 m^-1) left Plan Summer's riverbanks as an evenly
	// broad, soft transition. Three incommensurate octaves — a broad bank
	// wander, a medium crag-scale bite and a fine grain — now break the depth
	// field so the bank-to-water contact reads irregular and natural from
	// overhead instead of a smooth painted contour.
	float shore_n = (fbm2(p_flow * 0.18 + vec2(t * 0.05, 0.0)) - 0.5) * 0.42;
	shore_n += (fbm2(p_flow * 0.62 + vec2(5.2, -t * 0.03)) - 0.5) * 0.30;
	shore_n += (fbm2(p_flow * 2.15 + vec2(-t * 0.06, 8.4)) - 0.5) * 0.16;
	float d_noisy = water_depth + shore_n;
	d_noisy = max(d_noisy, 0.0);
	// Phase 43B: the shallow-to-deep band is tightened ~35% (deep_distance is
	// unchanged as a public uniform, so the transition is compressed here) so
	// the turquoise-to-navy roll-off hugs the bank instead of bleeding a broad
	// even soft band across the river.
	float depth_t = clamp(d_noisy / max(deep_distance * 0.65, 0.05), 0.0, 1.0);

	// Smooth Nordic river/sea depth transition: shallow teal easing into deep
	// steel blue with no stepped contour bands. A darker rim where the water
	// first meets land keeps the shoreline grounded.
	// Phase 37A: the bright turquoise shallow rim was the loudest "game-teal"
	// note in Plan Summer. The shallow band is pulled 45% toward the deep body
	// colour so the bank rim reads as a soft darkening, not a glowing fringe.
	vec3 calm_shallow = mix(shallow_color.rgb, deep_color.rgb, 0.45);
	vec3 water = mix(calm_shallow, deep_color.rgb, smoothstep(0.0, 0.78, depth_t));
	water = mix(water, deep_color.rgb, smoothstep(0.55, 1.0, depth_t) * 0.35);
	water *= mix(0.84, 1.0, smoothstep(0.0, 2.5, d_noisy));
	// Phase 14B: gently restore blue-green saturation so both the near shallows
	// and the far reaches keep an unmistakable Nordic teal instead of drifting
	// desaturated grey-blue under the warm autumn sky.
	float water_luma = dot(water, vec3(0.299, 0.587, 0.114));
	water = clamp(mix(vec3(water_luma), water, 1.10), vec3(0.0), vec3(1.0));
	// Phase 31A/32A: gave Summer/Autumn rivers a luminous Nordic blue-teal.
	// Phase 37A: that boost is replaced with a DARKENING toward a reflective
	// Nordic green-navy, so the Summer/Autumn river reads as the deep mirror
	// water of IMG_0478 instead of a saturated game-teal sheet. Steep down-looks
	// fall to near-black-green; grazing looks pick up the sky reflection.
	water = mix(water, water * vec3(0.45, 0.62, 0.68), (1.0 - winter_factor) * 0.62);

	bool summer_river = bohus_river && winter_factor < 0.5;
	bool bohus_winter = bohus_river && winter_factor >= 0.5;
	bool galve_lake = trakai_lake && winter_factor < 0.5;
	bool trakai_winter = trakai_lake && winter_factor >= 0.5;
	if (summer_river) {
		vec3 slate = vec3(0.035, 0.055, 0.078);
		water = mix(mix(water, slate, 0.68), slate, smoothstep(0.0, 0.78, depth_t));
	} else if (galve_lake) {
		// Lake Galve: deep dark glacial navy-sapphire with a subtle teal
		// shallow shelf around the island and reed banks.
		vec3 galve_shallow = vec3(0.016, 0.062, 0.090);
		vec3 galve_deep = vec3(0.006, 0.026, 0.066);
		water = mix(galve_shallow, galve_deep, smoothstep(0.0, 0.65, depth_t));
	}

	// --- Phase 37A/38B: Winter ice mask, resolved before the reflections ----
	// Driven strictly by winter_factor so Summer/Autumn water is unchanged.
	// It is computed here because the screen-space reflection blend below must
	// be suppressed over ice.
	float ice_mask = 0.0;
	float brash_share = 0.0;
	vec3 ice_col = vec3(0.0);
	if (winter_factor > 0.01 && bohus_river) {
		// Approximate the local bank by the plane in the opaque depth buffer.
		// Measure from the water fragment to that plane's waterline in metres.
		mat3 view_to_world = mat3(INV_VIEW_MATRIX);
		vec3 bottom_offset = view_to_world * (bottom_view - VERTEX);
		vec3 bank_normal = view_to_world * normalize(
			cross(dFdx(bottom_view), dFdy(bottom_view)) + vec3(0.0, 0.0, 0.000001));
		float bank_slope = clamp(length(bank_normal.xz) / max(abs(bank_normal.y), 0.01), 0.12, 0.85);
		float shore_distance = abs(dot(bank_normal, bottom_offset)) /
			max(length(bank_normal.xz), 0.12 * abs(bank_normal.y));

		vec2 warp = vec2(
			fbm2(p * 0.12 + vec2(4.7, 9.1)),
			fbm2(p * 0.12 + vec2(8.3, 1.6))
		) - 0.5;
		vec2 bank = p + warp * 16.0;
		float shelter = fbm2(bank * 0.085 + vec2(8.3, 6.1));
		float ragged = fbm2(bank * 0.63 + vec2(2.1, 5.9));
		float width_mod = mix(0.55, 2.0, smoothstep(0.28, 0.65, mix(shelter, ragged, 0.30)));
		float shelf_width = 4.5 * width_mod;
		float edge = clamp(fwidth(shore_distance) * 0.65, 0.12, 0.70);
		float shelf = 1.0 - smoothstep(shelf_width - edge, shelf_width, shore_distance);
		float shallow = 1.0 - smoothstep(shelf_width * bank_slope, 5.2, -bottom_offset.y);
		float shore_ice = shelf * shallow * step(0.001, water_depth)
			* step(bottom_depth, 2000.0);
		// Drifting broken ice floes across the winter river channel so ice is
		// clearly visible even away from the immediate shoreline.
		float floe_warp = fbm2(p * 0.045 + vec2(3.4, 7.1));
		float floe_cell = fbm2((p + vec2(floe_warp * 8.0, -floe_warp * 6.0)) * 0.22 + vec2(11.3, 2.9));
		float floe_ice = smoothstep(0.60, 0.70, floe_cell) * smoothstep(0.15, 0.75, water_depth);
		ice_mask = clamp(max(shore_ice, floe_ice * 0.90), 0.0, 1.0) * winter_factor;
		brash_share = smoothstep(shelf_width * 0.65, shelf_width, shore_distance);
		ice_col = mix(vec3(0.76, 0.88, 1.00), vec3(0.86, 0.93, 1.00), floe_ice) * mix(0.92, 1.04, ragged);
	} else if (winter_factor > 0.01) {
		// Phase 38B: irregular, broken, feathered ice shelf. Low-frequency
		// world-space noise swings its width between 0 m (exposed rocky points)
		// and 4.2 m (sheltered coves); the old even-width rim is gone. A soft
		// blue-grey gradient feathers the outer edge into the dark winter water.
		float shelf_field = fbm2(p * 0.055 + vec2(2.7, 8.9));
		float shelf_w = 4.2 * smoothstep(0.32, 0.76, shelf_field);
		float shelf_noise = (fbm2(p * 0.24 + vec2(3.1, 7.7)) - 0.5) * 1.4;
		float shelf_d = d_noisy + shelf_noise * 0.85;
		float shore_ice = 1.0 - smoothstep(shelf_w * 0.30, shelf_w + 0.06, shelf_d);
		shore_ice *= smoothstep(0.02, 0.45, shelf_w);
		float shelf_inner = 1.0 - smoothstep(0.0, max(shelf_w, 0.05), shelf_d);
		vec3 shelf_col = mix(
			vec3(0.42, 0.54, 0.66),
			vec3(0.74, 0.80, 0.86),
			smoothstep(0.10, 0.85, shelf_inner)
		);

		// A broken frost line sits inside the shelf along the shallow bank.
		float frost_breaks = smoothstep(0.35, 0.66, fbm2(p * 0.42 + vec2(5.4, 2.2)));
		float frost_rim = (1.0 - smoothstep(0.06, 0.45, water_depth))
			* frost_breaks * shore_ice;
		shelf_col = mix(shelf_col, vec3(0.87, 0.92, 0.96), frost_rim * 0.6);

		// Phase 38B: drifting floe density cut ~65% (far higher threshold) and
		// biased into calm water near the banks, so no scattered cow-spots dot
		// the open sea. Each floe is a blue-grey translucent rim fading into a
		// soft snow-dusted core with fractured, noisy edges — never flat white.
		float floe_warp = fbm2(p * 0.075 + vec2(11.3, 4.1)) * 1.6;
		float floe_cell = fbm2(p * 0.16 + vec2(floe_warp, -floe_warp * 0.7));
		float floe_patch = smoothstep(0.46, 0.74, fbm2(p * 0.032 + vec2(7.1, 2.3)));
		float bay_bias = 1.0 - smoothstep(6.0, 32.0, d_noisy);
		float floe_ice = smoothstep(0.70, 0.78, floe_cell)
			* floe_patch * bay_bias * smoothstep(1.6, 3.4, d_noisy) * 0.88;
		float floe_core = smoothstep(0.71, 0.82, floe_cell);
		vec3 floe_col = mix(
			vec3(0.42, 0.54, 0.66),
			vec3(0.74, 0.80, 0.86),
			floe_core * (0.65 + 0.35 * floe_patch)
		);

		float floe_sel = clamp(floe_ice / max(max(shore_ice, floe_ice), 1e-4), 0.0, 1.0);
		ice_col = mix(shelf_col, floe_col, floe_sel);
		ice_mask = clamp(max(shore_ice * 0.93, floe_ice), 0.0, 1.0) * winter_factor;
	}

	// --- Phase 42B: open-water wind streaks --------------------------------
	// A broad wind-ruffled streak field plus a finer gust octave modulate the
	// body colour and roughness of OPEN water only (deep, ice-free pixels).
	// Plan Summer's river and Headland's open sea therefore vary between calm,
	// dark slate-teal slicks and slightly brighter wind-ruffled swell instead
	// of reading as one flat milky sheet. Roughness swings 0.06..0.19 with the
	// same field below.
	float wind_streak = fbm2(p * 0.045 + vec2(3.2, 8.7));
	float wind_fine = fbm2(p * 0.16);
	float wind_mod = clamp((wind_streak - 0.5) * 1.15 + (wind_fine - 0.5) * 0.55 + 0.5, 0.0, 1.0);
	float open_water = smoothstep(0.50, 0.92, depth_t) * (1.0 - ice_mask);
	// +-12% deep slate-teal swell variation: calm slicks read slightly darker
	// and greener, wind-ruffled patches lift a touch brighter and bluer.
	vec3 wind_tint = mix(vec3(0.88, 0.95, 1.00), vec3(1.12, 1.07, 1.02), wind_mod);
	water *= mix(vec3(1.0), wind_tint, open_water);

	// Phase 43B: direct-swell facet contrast. The medium swell field above
	// shades open water troughs a touch deeper and crests a touch brighter, so
	// Plan Summer's channel and Headland's sea carry a legible deep-vs-bright
	// swell read at distance instead of one even tonal sheet.
	float swell_face = clamp(m0 + 0.5, 0.0, 1.0);
	water *= mix(1.0, 0.90 + 0.22 * swell_face, open_water * 0.35);

	// --- Phase 21A: Schlick Fresnel + procedural sky/cloud reflection ----
	// Real open water is nearly black looking straight down and turns into a
	// mirror of the sky at grazing angles; this band gives the river and the
	// sea that dramatic dark-teal-to-silver-blue swing instead of a flat sheet.
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	vec3 sun = normalize(sun_dir);
	float ndv = clamp(dot(n, view_dir), 0.0, 1.0);
	// Phase 37A: stronger grazing Fresnel. Open river bends and the coastal sea
	// now gleam with real sky/cloud mirror colour, while steep down-looks stay
	// dark and deep because the Fresnel term collapses there.
	// Phase 39A: the old (1.0 - ndv)^3.6 curve collapsed to ~0.13 at the ~30°
	// Hero grazing angle, so reflections were effectively invisible. A lower
	// exponent plus a much higher floor/ceiling makes the river read as a real
	// mirror of the castle, cliffs and trees at the angles the Hero and Headland
	// cameras actually use, while the far_sea damping below still keeps the
	// extreme ocean horizon from turning into a white bar.
	float summer_lake = sheltered_lake ? summer : 0.0;
	float fres = pow(1.0 - ndv, mix(2.3, 3.1, summer));
	fres = mix(mix(0.16, 0.07, summer), mix(0.86, 0.80, summer), fres);
	fres *= mix(1.0, 0.66, summer_lake);
	// Phase 23A: crisp maritime horizon. Very far, nearly edge-on ocean pixels
	// carry an almost saturated grazing Fresnel term, which washed the whole
	// distant sea into a pale white bar that merged into the sky.
	// Phase 28A: the old 0.32 clamp over-flattened the midground and distant
	// Headland ocean into one uniform grey-slate sheet. 0.54 keeps a good deal
	// of the natural grazing sky reflection, so the far water carries subtle
	// cloud and sun shimmer with real tonal variation instead of reading flat.
	float far_sea = smoothstep(140.0, 500.0, cam_dist);
	// Phase 43B: loosened from 0.54 to 0.60 so the open-sea horizon keeps a
	// touch more grazing sky reflection (subtle Fresnel lift) instead of a
	// uniformly damped grey sheet, still well short of the old white bar.
	fres *= mix(1.0, 0.60, far_sea);

	// Reflected ray: what a mirror at this pixel would look at.
	// Phase 39A: the full ripple normal is far too noisy for a mirror ray — a
	// single shaken normal shreds any distant hit into smeared streaks. The
	// reflection ray now uses a normal only 35% perturbed toward the animated
	// ripple field, so the distant castle, domes and cliffs mirror cleanly while
	// the surface still reads as moving water.
	vec3 n_refl = normalize(mix(vec3(0.0, 1.0, 0.0), n, bohus_river ? 0.40 : mix(0.35, 0.46, summer)));
	// Break up the broad reflected sky patches with the river wavelets while
	// keeping the screen-space ray calmer for near-bank geometry.
	vec3 sky_normal = bohus_river ? normalize(mix(normalize(v_world_normal), n, 0.70)) : n_refl;
	vec3 refl = reflect(-view_dir, sky_normal);
	vec3 sky_refl;
	if (use_sky_panorama) {
		vec3 ray = world_to_sky * refl;
		// Keep steep wavelet reflections above the HDRI ground hemisphere so
		// wave troughs reflect sky/clouds rather than muddy brown horizon dirt.
		ray = normalize(vec3(ray.x, max(ray.y, 0.04), ray.z));
		vec2 uv = vec2(fract(atan(ray.x, -ray.z) / TAU), acos(clamp(ray.y, -1.0, 1.0)) / PI);
		sky_refl = texture(sky_panorama, uv).rgb;
	} else {
		float rup = clamp(refl.y, 0.0, 1.0);

		// Sky gradient along the reflected ray: the synced horizon colour at the
		// bottom fading into a cool blue zenith, matching the sky shader's dome.
		vec3 zenith_col = mix(sky_color.rgb, vec3(0.18, 0.36, 0.66), 0.58);
		sky_refl = mix(sky_color.rgb, zenith_col, pow(rup, 0.55));
		// Phase 24A: push the reflection slightly cooler blue so Summer water never
		// shifts to muddy brown-grey under warm afternoon sun.
		sky_refl = mix(sky_refl, sky_refl * vec3(0.76, 0.90, 1.08), 0.55);

		// Fast procedural cumulus reflection: the same domain-warped FBM deck as
		// the sky shader, projected onto the reflected ray so the water mirrors
		// real cream-gold sunlit cloudbanks above the castle instead of reading
		// as dark flat teal.
		vec2 r_uv = refl.xz / max(refl.y + 0.18, 0.12);
		vec2 r_warp = vec2(
			fbm2(r_uv * 0.42 + vec2(3.1, 1.7)),
			fbm2(r_uv * 0.42 + vec2(7.7, 5.3))
		) - 0.5;
		float r_field = fbm2(r_uv * 0.68 + r_warp * 1.25);
		float cloud_mask = smoothstep(0.52, 0.80, r_field);
		cloud_mask *= smoothstep(0.02, 0.22, refl.y);
		// Self-shadow sample toward the sun, so reflected clouds carry the same
		// lit crowns and slate bellies as the ones in the sky.
		vec2 sun_step = sun.xz * (0.16 + 0.30 * (1.0 - clamp(sun.y, 0.0, 1.0)));
		float r_toward_sun = fbm2(r_uv * 0.68 + r_warp * 1.25 + sun_step);
		float r_lit = smoothstep(0.86, 0.08, r_toward_sun);
		vec3 r_lit_col = mix(vec3(1.10, 0.98, 0.85), sun_color * 1.00, 0.32);
		vec3 r_shade_col = mix(zenith_col * 0.92, vec3(0.38, 0.42, 0.50), 0.58);
		vec3 r_cloud_col = mix(r_shade_col, r_lit_col, r_lit);
		// Phase 23A: stronger reflected-cloud contrast so the mirrored cream-gold
		// cloudbanks read clearly on the rippled river instead of a faint smudge.
		sky_refl = mix(sky_refl, r_cloud_col, cloud_mask * (bohus_river ? 0.56 : 0.88));

	}

	// Phase 37A: grounded dark shoreline/crag reflection. The Bohus island crag
	// and the wooded banks stand up into the reflected view, so the mirror right
	// at their base must go dark instead of picking up bright open sky. The
	// shadow melts away over the first ~5 m of water, leaving the open river
	// bends reflecting the bright silver sky.
	float bank_shadow = smoothstep(0.0, 5.2, d_noisy);
	if (!bohus_river) {
		sky_refl *= mix(0.32, 1.0, bank_shadow);
	}

	if (!use_sky_panorama) {
		float sun_path = pow(max(dot(refl, sun), 0.0), 36.0);
		float sun_path_wide = pow(max(dot(refl, sun), 0.0), 6.0);
		sky_refl += sun_color * (sun_path * 0.85 + sun_path_wide * 0.10);
		sky_refl = mix(sky_refl, sky_refl * vec3(0.62, 0.74, 0.92), winter_factor * 0.80);
	}

	// --- Phase 38B/39A: screen-space reflections ---------------------------
	// Water is blend_mix / depth_draw_never, so Forward+'s built-in opaque SSR
	// pass skips it entirely. A view-space march along the reflected ray
	// compares each step's linear depth against the scene depth buffer, so
	// castle towers, copper domes, cliffs and trees mirror in the river and sea;
	// every miss falls straight back to the procedural sky+cloud mirror above.
	//
	// Phase 39A: the old march was 14 x 0.60 m = only 8.4 m of reach, so from
	// the Hero and Headland cameras (25..140 m to the castle, cliffs and wooded
	// banks) the ray NEVER reached anything and reflections never appeared.
	// The march now steps exponentially (0.85 m growing by 1.17x per step,
	// reaching ~400 m by step 28) and then binary-refines the last span 4 times
	// to nail the exact hit point, which removes the stepping/smearing that a
	// coarse far march would otherwise show on distant geometry.
	vec3 view_n = normalize((VIEW_MATRIX * vec4(n_refl, 0.0)).xyz);
	vec3 view_dir_v = normalize(-VERTEX);
	vec3 refl_v = reflect(-view_dir_v, view_n);
	float ssr_hit = 0.0;
	vec3 ssr_col = vec3(0.0);
	// far_sea is relaxed to 0.88 so mid-river and coastal reflections survive
	// across the full Hero and Headland frames; only the extreme horizon, where
	// the water plane itself is a sliver, skips the march.
	if (refl_v.z < -0.02 && far_sea < 0.88) {
		vec3 prev_v = VERTEX + refl_v * 0.45;
		for (int i = 0; i < 28; i++) {
			float step_len = 0.85 * pow(1.17, float(i));
			vec3 sample_v = prev_v + refl_v * step_len;
			vec4 clip = PROJECTION_MATRIX * vec4(sample_v, 1.0);
			if (clip.w <= 0.0) {
				break;
			}
			vec2 suv = clip.xy / clip.w * 0.5 + 0.5;
			if (suv.x < 0.005 || suv.x > 0.995 || suv.y < 0.005 || suv.y > 0.995) {
				break;
			}
			float sample_depth = -sample_v.z;
			float scene_depth = view_linear_depth(suv, INV_PROJECTION_MATRIX);
			float diff = sample_depth - scene_depth;
			// A hit is a sample that has crossed in front of the opaque scene by
			// a plausible amount: anything deeper than the step's own thickness
			// is a ray that flew over a silhouette gap, not a surface it struck.
			float thickness = max(2.0, step_len * 2.2);
			if (diff > 0.05 && diff < thickness && scene_depth < 4500.0) {
				// 4-step binary refinement between the last miss and this hit.
				vec3 lo = prev_v;
				vec3 hi = sample_v;
				for (int j = 0; j < 4; j++) {
					vec3 mid = mix(lo, hi, 0.5);
					vec4 mclip = PROJECTION_MATRIX * vec4(mid, 1.0);
					if (mclip.w <= 0.0) {
						break;
					}
					vec2 muv = mclip.xy / mclip.w * 0.5 + 0.5;
					float mid_depth = -mid.z;
					float mid_scene = view_linear_depth(muv, INV_PROJECTION_MATRIX);
					if (mid_depth > mid_scene) {
						hi = mid;
					} else {
						lo = mid;
					}
				}
				vec3 hit_v = mix(lo, hi, 0.5);
				vec4 hclip = PROJECTION_MATRIX * vec4(hit_v, 1.0);
				if (hclip.w > 0.0) {
					vec2 huv = hclip.xy / hclip.w * 0.5 + 0.5;
					float edge_fade =
						smoothstep(0.005, 0.08, huv.x) * smoothstep(0.005, 0.08, 1.0 - huv.x)
						* smoothstep(0.005, 0.08, huv.y) * smoothstep(0.005, 0.08, 1.0 - huv.y);
					// Phase 46B: vertically-smeared rippled SSR. The raw hit UV
					// is nudged by the animated ripple normal (more in Z than X,
					// so smearing reads vertical) and then averaged with a
					// second tap 0.008 further up the screen. Reflected castle
					// towers, cliffs and trees now shimmer and stretch across
					// the wavelets like real river water instead of mirroring
					// as a razor-sharp copy.
					vec2 refl_uv = clamp(huv + vec2(n.x * 0.008, n.z * 0.022), vec2(0.005), vec2(0.995));
					ssr_col = 0.65 * textureLod(screen_tex, refl_uv, 0.75).rgb
						+ 0.35 * textureLod(screen_tex, clamp(refl_uv + vec2(0.0, 0.008), vec2(0.005), vec2(0.995)), 1.1).rgb;
					// Phase 42B: hit-confidence fade. A hit landed by the last
					// steps of the exponential march is the least trustworthy
					// (coarsest spacing, most smearing), so its reflection
					// softens by up to 35% toward the procedural sky fallback.
					// The ice term feathers the blend out near Winter shore-ice
					// before the hard ice composite below, so shelf edges never
					// show a broken reflection seam.
					float step_conf = 1.0 - smoothstep(14.0, 28.0, float(i)) * 0.35;
					ssr_hit = edge_fade * step_conf * (1.0 - smoothstep(0.0, 0.35, ice_mask));
				}
				break;
			}
			prev_v = sample_v;
		}
	}
	// Darken SSR reflections of the crag/fortress on Bohus summer river so
	// shadowed water under the island reads as deep near-black reflective ink,
	// while open-sky water (no SSR hit) reflects crisp silver-blue Nordic sky.
	float ssr_gain = summer_river ? 0.44 : (galve_lake ? 1.12 : 0.92);
	sky_refl = mix(sky_refl, ssr_col * ssr_gain, ssr_hit * 0.92 * (1.0 - ice_mask));
	if (bohus_river) {
		float river_bank = smoothstep(0.0, 8.5, d_noisy);
		sky_refl *= mix(0.12, 1.0, river_bank);
	}
	if (summer_river) {
		float open_sky_mask = 1.0 - ssr_hit * 0.88;
		float reflection_luma = dot(sky_refl, vec3(0.2126, 0.7152, 0.0722));
		// Cool crisp silver-blue Nordic sky reflection on open water, matching
		// the 1.48 HDR sky multiplier without muddying into brown-grey.
		sky_refl = mix(sky_refl, reflection_luma * vec3(0.80, 0.98, 1.22), 0.44 * open_sky_mask);
		sky_refl *= mix(0.82, 1.42, open_sky_mask * smoothstep(0.08, 0.62, fres));
	} else if (galve_lake) {
		float open_sky_mask = 1.0 - ssr_hit * 0.92;
		float reflection_luma = dot(sky_refl, vec3(0.2126, 0.7152, 0.0722));
		// Lake Galve: crisp silver-blue sky sheen on open windswept water,
		// while preserving glowing warm-gold brick tower & cone SSR reflections.
		vec3 galve_sky = mix(vec3(0.042, 0.138, 0.255), reflection_luma * vec3(0.48, 0.76, 1.08), 0.56);
		sky_refl = mix(sky_refl, galve_sky, 0.68 * open_sky_mask);
		sky_refl *= mix(0.56, 1.05, open_sky_mask * smoothstep(0.08, 0.65, fres));
	}

	// Deep dark troughs survive at steep view angles and on back-sloped ripple
	// faces; grazing wave facets flash crisp sky/cloud mirror reflections.
	float facet_tilt = clamp(1.0 - max(dot(n, view_dir), 0.0), 0.0, 1.0);
	float wave_fres = clamp(
		mix(fres, pow(facet_tilt, summer_river ? 2.8 : 3.6), summer_river ? 0.62 : 0.42),
		0.0,
		1.0
	);
	if (summer_river) {
		// Sharp contrast between dark wind-trough backs and sky-flashing wave crests.
		float crest_flash = smoothstep(0.08, 0.68, s0 * 0.65 + h0 * 0.35);
		wave_fres = clamp(wave_fres * mix(0.42, 1.38, crest_flash), 0.0, 1.0);
	}
	float refl_mix = mix(
		wave_fres,
		max(wave_fres, galve_lake ? 0.68 : mix(0.54, 0.36, summer_lake)),
		ssr_hit * (1.0 - ice_mask)
	);
	vec3 col = mix(water * (summer_river ? 0.24 : 1.0), sky_refl, refl_mix);

	// Keep the Winter body dark while retaining grazing sky and scene reflections.
	vec3 winter_base = vec3(0.014, 0.026, 0.048);
	float winter_refl_mix = refl_mix;
	if (bohus_river && winter_factor > 0.01) {
		winter_base = vec3(0.010, 0.020, 0.040);
		// Dim sky Fresnel while retaining reflections of the banks and castle.
		winter_refl_mix *= mix(0.65, 1.0, ssr_hit * (1.0 - ice_mask));
	}
	vec3 winter_water = mix(winter_base, sky_refl, winter_refl_mix);
	col = mix(col, winter_water, winter_factor);

	// Phase 38B: close-range river water keeps its dark Nordic slate-navy body
	// tone instead of washing out to pale periwinkle under direct sun and the
	// high-energy sky fill. Only the calm near-field body is pulled down, so
	// distant grazing Fresnel reflections stay untouched.
	float near_slate = 1.0 - smoothstep(6.0, 34.0, cam_dist);
	col = mix(col, col * vec3(0.74, 0.86, 0.96), near_slate * 0.40);

	// Crisp sun glint: a tight Blinn-style highlight broken up by the fine
	// ripple field so it reads as scattered sparkles rather than a blob.
	// Subsurface teal-turquoise scatter on sunlit wave crests keeps the near
	// water luminous rather than a flat opaque sheet.
	float crest = smoothstep(-0.05, 0.45, h0);
	float sun_face = clamp(dot(n, sun), 0.0, 1.0);
	vec3 crest_tint = summer_river ? vec3(0.075, 0.16, 0.21) : vec3(0.10, 0.32, 0.28);
	col += crest_tint * (crest * sun_face * (1.0 - fres) * 0.20);
	vec3 halfway = normalize(sun + view_dir);
	float glint = pow(max(dot(n, halfway), 0.0), sun_glint_power);
	float sharp_sparkle = pow(max(dot(n, halfway), 0.0), 140.0) * (summer_river ? 0.88 : 0.52);
	float sparkle = 0.60 + 0.38 * smoothstep(-0.12, 0.62, s0);
	glint = glint * sun_glint_strength * sparkle * (0.35 + 0.65 * fres) + sharp_sparkle * (0.40 + 0.60 * fres);
	glint = clamp(glint, 0.0, summer_river ? 0.78 : 0.48);
	float top_down = smoothstep(0.28, 0.68, abs(view_dir.y));
	glint *= (1.0 - top_down * 0.62);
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
	// Phase 21A: organic lacy wave rings wrapping the rocky shores. Slow
	// concentric lapping bands keyed off the noisy depth, thresholded by the
	// same warped field, so the foam reads as advancing wave fronts around the
	// islands and the Bohus jetty rather than one solid white skirt. The band
	// fades out by the outer foam ring, which keeps the far open ocean clean.
	float ring = 0.5 + 0.5 * sin(d_noisy * 10.0 - t * 2.4 + foam_noise * 6.2);
	ring = smoothstep(0.42, 0.96, ring);
	ring *= 1.0 - smoothstep(
		0.30, 1.0, d_noisy / max(foam_distance, 0.10)
	);
	foam = clamp(foam + ring * foam * 0.55, 0.0, 1.0);
	// Phase 22A: broaden the foam response with a world-space exposure field.
	// Sheltered riverbanks stay calm dark reflective water (22% foam) while
	// rocky points and exposed shores carry crisp lacy white foam.
	// Phase 31A: broaden the coastal exposure variation so stretches of island
	// shore stay dark, calm reflective rock while coves and headlands keep
	// delicate lacy foam, breaking up the continuous pale cyan fringe.
	// Phase 32A: ~50% of the island south shore now carries ZERO pale foam rim,
	// reading as calm dark reflective water meeting wet rock.
	float foam_var = smoothstep(0.44, 0.82, fbm2(p * 0.055 + vec2(4.3, 9.1)));
	foam *= foam_var * mix(1.0, 0.42, summer_lake);
	col = mix(col, foam_color.rgb * 0.88, foam * 0.36);

	// --- Phase 37A/38B: Winter ice composite --------------------------------
	// The shelves and floes were resolved before the reflection blend above;
	// only the final composite lands here, on top of the shoreline foam.
	if (winter_factor > 0.01) {
		col = mix(col, ice_col, ice_mask * (bohus_river ? 1.0 : 0.90));
	}

	// Phase 43B: cool maritime depth gradient across the open sea. From the
	// 140..500 m band the water now runs from a rich dark Atlantic slate-teal
	// in mid-ocean into a misty, cool sky-blue haze toward the horizon, so the
	// Headland sea reads as living deep ocean with wet depth structure rather
	// than a flat grey sheet. Driven by far_sea, so the enclosed river and the
	// shallow banks are untouched.
	float sea_grad = pow(smoothstep(60.0, 820.0, cam_dist), 1.25);
	vec3 mid_ocean_teal = mix(deep_color.rgb * 1.08, vec3(0.042, 0.112, 0.138), 0.55);
	vec3 coastal_haze = mix(sky_color.rgb * 0.55, vec3(0.56, 0.68, 0.80), 0.45);
	vec3 ocean_grad_col = mix(mid_ocean_teal, coastal_haze, sea_grad);
	col = mix(col, ocean_grad_col, far_sea * 0.46 * (1.0 - ice_mask));

	// Melt into the horizon: distant water settles onto a rich, deep maritime
	// blue-slate rather than the sky colour. Phase 27A replaced the old
	// 420..960 m lerp toward bright sky_color.rgb, which — combined with the
	// 2.65-energy sun lit ALBEDO and the emissive body — turned the whole
	// 1..5 km ocean plane into a blinding grey-white horizontal bar. The far
	// sea now blends toward a deep blue-slate that lifts just enough to meet
	// the coastal sky cleanly.
	// Phase 29A: the coastal blend now starts closer (500 m, full by 2000 m)
	// so the far Headland sea genuinely dissolves into the sky.
	float horizon = smoothstep(500.0, 2000.0, cam_dist);
	horizon = pow(horizon, 0.85);
	vec3 far_sea_col = mix(deep_color.rgb * 1.08, mix(sky_color.rgb * 0.46, vec3(0.56, 0.68, 0.80), 0.30), 0.46);
	col = mix(col, far_sea_col, horizon * 0.78);
	// Phase 30A: seamless sea-to-sky horizon dissolution. Blending ALBEDO with
	// sky_color produced a warm sun-lit pale band against the unlit sky. The far
	// water now fades its lit ALBEDO to zero and lets the UNLIT EMISSION converge
	// to the exact sky horizon colour, so there is zero pale bar and zero seam.
	// Phase 46B: dissolve the far open-sea horizon softly into atmospheric
	// mist. The old 1100..4000 m band left Headland's ocean ending on a hard
	// grey line; 260..1200 m lets the sea fade seamlessly into the warm/cool
	// horizon haze well before the plane's far edge.
	float horizon_mist = smoothstep(260.0, 1200.0, cam_dist);
	horizon_mist = pow(horizon_mist, 1.15);
	if (summer_river) {
		// Physically split dielectric river water: ALBEDO holds only the deep
		// dark body + foam so the warm afternoon sun never turns open-sky
		// reflections muddy brown-tan, while EMISSION carries the already-lit
		// Fresnel sky/cloud + SSR reflections and crisp wavelet sun glints.
		vec3 river_body = mix(water * 0.18, foam_color.rgb * 0.85, foam * 0.36);
		ALBEDO = river_body * (1.0 - horizon_mist * 0.92);
	} else if (galve_lake) {
		// Lake Galve dielectric split: deep dark sapphire lake body in ALBEDO,
		// restrained blue sky Fresnel & castle SSR reflections in EMISSION.
		vec3 lake_body = mix(water * 0.42, foam_color.rgb * 0.78, foam * 0.20);
		ALBEDO = lake_body * (1.0 - horizon_mist * 0.92);
	} else if (trakai_winter || bohus_winter) {
		// Frozen Nordic/Baltic winter water: dark icy steel-blue body +
		// crisp pale blue-white shore ice shelves (no warm brown sun wash).
		vec3 winter_body = mix(vec3(0.012, 0.028, 0.058), ice_col * 0.84, ice_mask * 0.92);
		ALBEDO = winter_body * (1.0 - horizon_mist * 0.92);
	} else {
		ALBEDO = col * (1.0 - horizon_mist * 0.92);
	}
	// Phase 38B: open-water roughness stays low (0.05..0.11) so the sky/SSR
	// reflection reads as crisp dark mirror water at every distance. The old
	// 0.20..0.36 body plus the near-0.85 overhead push was turning the near river
	// into a pale diffuse periwinkle sheet under direct sun.
	ROUGHNESS = mix(0.02, 0.06, depth_t);
	ROUGHNESS = mix(ROUGHNESS, 0.02, clamp(glint, 0.0, 0.70));
	ROUGHNESS = mix(ROUGHNESS, mix(0.03, 0.09, wind_mod), open_water * 0.90);
	ROUGHNESS = mix(ROUGHNESS, 0.12, top_down * 0.30);
	ROUGHNESS = mix(ROUGHNESS, 0.06, winter_factor);
	ROUGHNESS = mix(ROUGHNESS, bohus_river ? 0.46 : mix(0.78, 0.62, brash_share), ice_mask);
	SPECULAR = mix(summer_river ? 0.85 : 0.68, 0.30, top_down);
	SPECULAR = mix(SPECULAR, mix(0.14, 0.25, brash_share), ice_mask);
	METALLIC = 0.0;
	ALPHA = clamp(mix(mix(0.78, 0.92, summer_lake), 1.0, smoothstep(0.0, 0.35, max(depth_t, fres * 0.50))) + foam * 0.12, 0.0, 1.0);
	ALPHA = mix(ALPHA, 1.0, ice_mask);
	// Restrained emissive body floor (0.07) so shaded river water & ripple
	// troughs stay deep dark mirror-slate while far horizon still dissolves cleanly.
	if (summer_river) {
		vec3 river_refl_emit = sky_refl * refl_mix * 0.68 + sun_color.rgb * glint * 0.55;
		EMISSION = mix(river_refl_emit, sky_color.rgb * 0.94, horizon_mist * 0.92);
	} else if (galve_lake) {
		float ripple_ribbon = smoothstep(-0.18, 0.36, s0 * 0.65 + h0 * 0.35);
		float ssr_wave = mix(0.52, 1.28, ripple_ribbon);
		float emit_scale = mix(0.56, 0.82 * ssr_wave, ssr_hit * (1.0 - ice_mask));
		vec3 lake_refl_emit = water * 0.22 * (1.0 - refl_mix)
			+ sky_refl * refl_mix * emit_scale
			+ sun_color.rgb * glint * 0.44;
		EMISSION = mix(lake_refl_emit, sky_color.rgb * 0.94, horizon_mist * 0.92);
	} else if (trakai_winter || bohus_winter) {
		float open_sky_mask = 1.0 - ssr_hit * 0.90;
		float rl = dot(sky_refl, vec3(0.2126, 0.7152, 0.0722));
		vec3 winter_sky = mix(vec3(0.08, 0.16, 0.28), rl * vec3(0.58, 0.76, 1.04), 0.55);
		vec3 w_refl = mix(sky_refl, winter_sky, 0.78 * open_sky_mask);
		vec3 ice_glow = vec3(0.22, 0.30, 0.42) * ice_mask;
		vec3 tw_emit = mix(w_refl * refl_mix * 0.54 + sun_color.rgb * glint * 0.30, ice_glow, ice_mask * 0.85);
		EMISSION = mix(tw_emit, sky_color.rgb * 0.94, horizon_mist * 0.92);
	} else {
		EMISSION = mix(col * mix(0.07, 0.05, horizon), sky_color.rgb * 0.94, horizon_mist * 0.92);
	}
	if (bohus_river) {
		// Cool fill stays blue under warm direct winter sunlight.
		EMISSION += vec3(0.04, 0.08, 0.14) * ice_mask * (1.0 - horizon_mist);
	}

	// Phase 42B: steep overhead Plan Summer views keep 80% of the animated
	// ripple normal instead of the old 58% flattening, so the river surface
	// carries crisp organic multi-scale wavelets and micro-glints across the
	// whole frame rather than reading as a flat milky sheet.
	vec3 final_n = normalize(mix(n, v_world_normal, max(top_down * 0.20, ice_mask * 0.75)));
	NORMAL = normalize((VIEW_MATRIX * vec4(final_n, 0.0)).xyz);
}
