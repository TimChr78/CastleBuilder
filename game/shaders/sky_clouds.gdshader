// Keepwright — painterly Nordic sky with soft sunlit cumulus clouds.
//
// A hand-painted alternative to ProceduralSkyMaterial: a Rayleigh-ish zenith
// gradient, a warm golden glow around the sun, and soft domain-warped cumulus
// painted over the dome. The horizon line is absolutely invariant: for every
// direction at or below the eye equator the shader returns the exact horizon
// colour, so the ground hemisphere always meets the depth fog and the water
// plane without a grey band between them.
//
// `main.gd` drives sky_top_color, sky_horizon_color and sun_color from the
// time-of-day rig, keeping fog and water locked to sky_horizon_color.
shader_type sky;

uniform vec4 sky_top_color : source_color = vec4(0.22, 0.40, 0.70, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.68, 0.76, 0.84, 1.0);
uniform vec4 sun_color : source_color = vec4(1.0, 0.90, 0.74, 1.0);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.42;
uniform float cloud_softness : hint_range(0.05, 0.6) = 0.26;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Smooth 2D value noise. A cheap painter's brush: no derivatives, no seams.
float value_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float n00 = hash21(i);
	float n10 = hash21(i + vec2(1.0, 0.0));
	float n01 = hash21(i + vec2(0.0, 1.0));
	float n11 = hash21(i + vec2(1.0, 1.0));
	return mix(mix(n00, n10, u.x), mix(n01, n11, u.x), u.y);
}

// Four-octave 2D FBM normalised to [0, 1].
float fbm2(vec2 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise2(p);
		p = p * 2.02 + vec2(17.3, 9.1);
		amp *= 0.5;
	}
	return sum / 0.9375;
}

void sky() {
	// Horizon invariant: everything at or below the equator is the exact
	// horizon colour. No horizon glow, no ground tint, no grey band.
	if (EYEDIR.y <= 0.0) {
		COLOR = sky_horizon_color.rgb;
	} else {
		// Sun direction. In the sky pass LIGHT0_DIRECTION points from the eye
		// toward the light, so dot(EYEDIR, sun_dir) peaks at the sun disc.
		vec3 sun_dir = vec3(0.0, 1.0, 0.0);
		float sun_energy = 1.0;
#ifdef LIGHT0_ENABLED
		sun_dir = LIGHT0_DIRECTION;
		sun_energy = clamp(LIGHT0_ENERGY, 0.0, 4.0);
#endif

		// Rayleigh-ish zenith gradient: pale at the horizon, deep blue above.
		float up = clamp(EYEDIR.y, 0.0, 1.0);
		vec3 sky_col = mix(
			sky_horizon_color.rgb,
			sky_top_color.rgb,
			pow(up, 0.48)
		);

		// Subtle warm golden solar glow plus a tight, soft sun disc.
		float sun_dot = max(dot(EYEDIR, sun_dir), 0.0);
		float sun_glow = pow(sun_dot, 12.0) * 0.22;
		float sun_disc = smoothstep(0.9994, 0.99985, sun_dot)
			* 0.55 * clamp(sun_energy, 0.0, 2.0);
		sky_col += sun_color.rgb * (sun_glow + sun_disc);

		// Soft painterly cumulus: project the view direction onto a sky plane,
		// domain-warp a 4-octave FBM, then fade the whole layer out before the
		// horizon so no cloud ever clips harshly against the fog line.
		vec2 sky_uv = EYEDIR.xz / max(EYEDIR.y + 0.14, 0.14);
		vec2 warp = vec2(
			fbm2(sky_uv * 0.55 + vec2(3.1, 1.7)),
			fbm2(sky_uv * 0.55 + vec2(7.7, 5.3))
		);
		float cloud_noise = fbm2(sky_uv * 0.90 + warp * 0.62);
		float threshold = mix(0.78, 0.26, clamp(cloud_coverage, 0.0, 1.0));
		float density = smoothstep(
			threshold, threshold + max(cloud_softness, 0.05), cloud_noise
		);
		float horizon_fade = smoothstep(0.03, 0.22, EYEDIR.y);
		density *= horizon_fade;

		if (density > 0.001) {
			// Lit cream-gold tops over cool slate undersides, with a second
			// noise pass so every cumulus reads as a soft painted volume.
			float lit = fbm2(sky_uv * 1.55 + warp * 0.85 + vec2(1.9, 8.4));
			vec3 cloud_top = mix(vec3(0.95, 0.96, 0.98), sun_color.rgb, 0.30);
			vec3 cloud_bottom = sky_horizon_color.rgb * 0.86;
			vec3 cloud_col = mix(cloud_bottom, cloud_top, smoothstep(0.18, 0.86, lit));
			float sun_side = pow(sun_dot, 4.0);
			cloud_col = mix(cloud_col, cloud_top, sun_side * 0.35);
			sky_col = mix(sky_col, cloud_col, density * 0.92);
		}

		COLOR = sky_col;
	}
}
