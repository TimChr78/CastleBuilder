// Keepwright — golden-hour altocumulus & stratus sky dome (Phase 35A).
//
// Projects rounded multi-octave cumulus cloudbanks onto a curved atmospheric
// dome (`EYEDIR.xz / (EYEDIR.y + 0.38)`), so clouds form wide, natural
// horizontal cloudbanks receding toward the horizon with zero vertical
// raymarch pillar stretching. Directional self-shadowing along
// `LIGHT0_DIRECTION` lights every puff with warm golden-cream crowns and cool
// slate-blue undersides, while warm horizon scattering melts the sky cleanly
// into `sky_horizon_color`.
//
// Phase 35A adds a golden-hour Nordic/Welsh atmosphere: wind-stretched
// altocumulus banding, a fine high-altitude wispy stratus veil with silver-gold
// edges, a warm forward-scattering rim on sun-facing cloud edges, and a soft
// ~8 degree golden-peach horizon haze band strongest toward the sun azimuth.

shader_type sky;

uniform vec4 sky_top_color : source_color = vec4(0.32, 0.56, 0.88, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.84, 0.88, 0.92, 1.0);
uniform vec4 sun_color : source_color = vec4(1.0, 0.90, 0.72, 1.0);
// Phase 25A: coverage stays at 36%, but a softer 0.21 edge gives Autumn's
// cumulus soft, natural feathery margins instead of hard-edged "Swiss-cheese"
// blue holes, while the warm sunlit crowns and cool slate-blue bases remain.
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.36;
uniform float cloud_softness : hint_range(0.02, 0.50) = 0.21;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.78;
uniform float atmosphere_glow : hint_range(0.0, 1.0) = 0.78;
// Phase 24A: shifts the whole cloud field in the dome projection so Summer,
// Autumn and Winter each display a unique sculptural cumulus layout.
uniform float cloud_seed_offset = 0.0;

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

// Phase 35A: three-octave value-noise fbm used for the high-altitude wispy
// stratus veil. Deliberately smooth and low-contrast so it reads as thin
// wind-sheared ice-crystal haze rather than another cumulus bank.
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

// Rounded cauliflower-like cumulus fbm: blends smooth value noise with soft
// billowing domes (1 - |2n - 1|)^0.75 at isotropic scales so clouds form puffy
// horizontal cumulus banks rather than ribbons or vertical pillars.
float cumulus_fbm(vec2 p) {
	float sum = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 5; i++) {
		float n = value_noise2(p);
		float puff = 1.0 - abs(n * 2.0 - 1.0);
		sum += amp * mix(n, pow(puff, 0.75), 0.45);
		p = rot * p * 2.04 + vec2(13.7, 7.1);
		amp *= 0.50;
	}
	return sum;
}

float cumulus_density(vec2 p, float cov, float soft) {
	// Broad macro cloud-bank envelope + billowing mid-scale puffs.
	float bank = value_noise2(p * 0.38 + vec2(4.2, 11.7));
	float puffs = cumulus_fbm(p * 1.05 + vec2(2.1, -3.4));
	float shape = puffs * 0.72 + bank * 0.38;
	float thresh = mix(0.76, 0.34, cov);
	return smoothstep(thresh - soft * 0.5, thresh + soft * 0.85, shape);
}

void sky() {
	if (EYEDIR.y <= 0.0) {
		// Phase 26A: never paint a solid pale-white wall below the horizon.
		// When the water plane ends short of EYEDIR.y == 0.0 this branch fills
		// the gap, so it now fades smoothly from the horizon haze into a deep
		// maritime sea tone instead of flashing bright white.
		float below = clamp(-EYEDIR.y, 0.0, 1.0);
		vec3 sea_deep = mix(sky_horizon_color.rgb * 0.42, vec3(0.08, 0.18, 0.28), 0.72);
		COLOR = mix(sky_horizon_color.rgb * 0.88, sea_deep, smoothstep(0.0, 0.045, below));
	} else {
		float up = clamp(EYEDIR.y, 0.0, 1.0);
		vec3 sun_dir = normalize(LIGHT0_DIRECTION);
		float sun_dot = max(dot(EYEDIR, sun_dir), 0.0);

		// Base atmospheric gradient: crisp zenith transitioning into a soft
		// warm-lit horizon.
		vec3 sky = mix(sky_horizon_color.rgb, sky_top_color.rgb, pow(up, 0.52));

		// Golden-hour forward atmospheric scattering halo toward the sun.
		float halo_broad = pow(sun_dot, 4.0) * 0.34;
		float halo_tight = pow(sun_dot, 20.0) * 0.42;
		float horizon_pool = exp(-up * 5.2);
		vec3 warm_glow = mix(sun_color.rgb, vec3(1.05, 0.86, 0.62), 0.45);
		sky += warm_glow * (halo_broad + halo_tight) * horizon_pool * atmosphere_glow;

		// Phase 35A: warm ~8 degree golden horizon haze band. Strongest toward
		// the sun azimuth and falling off quickly with elevation, so the low
		// sky over Summer, Autumn and Winter hero views glows peach-gold
		// instead of a flat neutral grey horizon line.
		float horiz_glow = exp(-max(EYEDIR.y, 0.0) * 9.5);
		vec3 eye_flat = normalize(vec3(EYEDIR.x, 0.0, EYEDIR.z) + vec3(1e-5, 0.0, 1e-5));
		vec3 sun_flat = normalize(vec3(sun_dir.x, 0.0, sun_dir.z) + vec3(1e-5, 0.0, 1e-5));
		float sun_az = pow(max(dot(eye_flat, sun_flat), 0.0), 3.0);
		vec3 horizon_band = mix(sky_horizon_color.rgb, sun_color.rgb * 1.05, 0.35 * sun_az);
		sky = mix(sky, horizon_band, clamp(horiz_glow, 0.0, 1.0) * 0.55 * atmosphere_glow);

		// Phase 46B: warm the low horizon band toward the sun azimuth. The
		// `exp(-abs(dir.y) * 9.0)` falloff keeps the boost confined to the
		// band right where the far terrain and ocean meet the sky, so
		// golden-hour and low-Winter skies glow naturally instead of showing
		// a flat neutral horizon line.
		float low_horizon = exp(-abs(EYEDIR.y) * 9.0);
		float low_sun_az = pow(max(dot(eye_flat, sun_flat), 0.0), 2.0);
		vec3 low_glow_col = sun_color.rgb * vec3(1.06, 0.94, 0.76);
		sky += low_glow_col * low_horizon * low_sun_az * 0.22 * atmosphere_glow;

		// Curved spherical dome projection: the +0.38 curvature offset keeps
		// low-elevation cloudbanks wide, layered and horizontal all the way to
		// the horizon with zero vertical stretching.
		vec2 dome_uv = EYEDIR.xz / (up + 0.38) * 1.45 + vec2(TIME * 0.0025, 0.0);
		// Phase 24A: per-season seed offset gives each season its own cloud map.
		dome_uv += vec2(cloud_seed_offset * 3.7, cloud_seed_offset * 2.1);
		// Phase 35A: elongate the primary cloud field slightly along the wind
		// axis so the banks read as natural wind-stretched altocumulus bands
		// instead of uniform round puffs.
		vec2 stretch_uv = dome_uv * vec2(1.0, 1.65);
		float d_main = cumulus_density(stretch_uv, cloud_coverage, cloud_softness);
		// Second high-altitude wisps/tops layer for layered sky depth.
		float d_high = cumulus_density(stretch_uv * 1.65 + vec2(17.3, -9.2), cloud_coverage * 0.72, cloud_softness * 1.25) * 0.45;
		float density = clamp(max(d_main, d_high), 0.0, 1.0);

		// Directional self-shadowing: sample density offset toward the sun and
		// slightly upward so cloud crowns glow warm cream-gold while cloud
		// bellies drop to cool warm-slate shade.
		vec2 sun_off = normalize(sun_dir.xz + vec2(1e-4, 0.0)) * 0.22;
		float d_sun = cumulus_density(stretch_uv + sun_off, cloud_coverage, cloud_softness);
		float d_up = cumulus_density(stretch_uv * 0.96, cloud_coverage, cloud_softness);
		float lit = clamp(1.0 - (d_sun - d_main) * 2.1 - d_main * 0.36 * cloud_shadow_strength, 0.0, 1.0);
		// Brighter crown at top of puffs, darker flat base underneath.
		float crown = smoothstep(0.15, 0.85, clamp(lit + (d_main - d_up) * 0.9, 0.0, 1.0));

		// Respect seasonal palette: warm golden-cream in Summer/Autumn, crisp
		// cool silver-white in Winter when sky_top_color/sun_color cool down.
		// Phase 24A: dramatic 3D light-vs-shadow separation. Every cumulus puff
		// has a bright warm sunlit crown against a deep cool-slate base.
		vec3 lit_col = mix(vec3(1.18, 0.98, 0.80), sun_color.rgb * 1.12, 0.45);
		vec3 shade_col = mix(sky_top_color.rgb * 0.48, vec3(0.28, 0.32, 0.42), 0.68);
		// Phase 46B: shaded cloud bellies deepen toward cool slate-blue, so the
		// light-vs-shadow separation reads photographic rather than muddy.
		vec3 cloud_shade = mix(shade_col, vec3(0.32, 0.38, 0.48), 0.35);
		vec3 cloud_col = mix(cloud_shade, lit_col, crown);
		// Silver-gold rim on thin sun-facing cloud edges.
		float rim = pow(sun_dot, 5.0) * (1.0 - density * 0.65) * 0.45 * atmosphere_glow;
		cloud_col += warm_glow * rim;
		// Phase 35A: warm golden forward-scattering rim where cloud edges face
		// the low sun, so every bank catches a luminous gold margin.
		float sun_rim = pow(max(dot(EYEDIR, sun_dir), 0.0), 5.0) * 0.35;
		cloud_col += sun_color.rgb * sun_rim * (1.0 - density * 0.55) * atmosphere_glow;

		// Phase 46B: forward-scattered golden silver-lining. A smooth halo
		// plus a tight high-power term brighten only the cloud rims that face
		// the low sun, in warm sunlit cream-gold, so every bank carries the
		// luminous photographic edge of real backlit cloud.
		float sun_scatter = pow(max(dot(EYEDIR, sun_dir), 0.0), 6.0);
		float sun_silver = pow(max(dot(EYEDIR, sun_dir), 0.0), 24.0);
		vec3 scatter_col = mix(sun_color.rgb, vec3(1.15, 1.02, 0.86), 0.45);
		cloud_col += scatter_col * (sun_scatter * 0.30 + sun_silver * 0.85)
			* (1.0 - density * 0.55) * atmosphere_glow;

		// Soft aerial fade right at the horizon so clouds melt into mist.
		float horizon_fade = smoothstep(0.015, 0.15, up);
		float alpha = density * horizon_fade * 0.92;
		sky = mix(sky, cloud_col, alpha);

		// Phase 35A: secondary high-altitude wispy stratus veil — a finer,
		// more strongly stretched fbm sheet with soft silver-gold sunlit edges
		// that overlays the cumulus and adds real layered sky depth.
		vec2 veil_uv = dome_uv * vec2(2.40, 4.10) + vec2(cloud_seed_offset * 5.1, 21.7);
		veil_uv += vec2(TIME * 0.0060, 0.0);
		float veil = smoothstep(0.46, 0.80, fbm2(veil_uv));
		float veil_alpha = veil * smoothstep(0.02, 0.24, up) * (0.10 + 0.10 * atmosphere_glow);
		vec3 veil_col = mix(mix(sky_top_color.rgb * 0.92, vec3(0.98, 0.94, 0.90), 0.35), sun_color.rgb, 0.35);
		veil_col += sun_color.rgb * pow(sun_dot, 3.0) * 0.18 * atmosphere_glow;
		sky = mix(sky, veil_col, veil_alpha);

		// Gentle mist fold into sky_horizon_color right above the horizon line.
		float mist = 1.0 - smoothstep(0.0, 0.09, up);
		sky = mix(sky, mix(sky_horizon_color.rgb, warm_glow * 0.88, halo_broad * 0.5 * atmosphere_glow), mist * 0.72);

		COLOR = sky;
	}
}
