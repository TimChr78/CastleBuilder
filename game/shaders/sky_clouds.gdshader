// Keepwright — painterly Nordic sky with sculpted golden-hour cumulus.
//
// A hand-painted alternative to ProceduralSkyMaterial: a Rayleigh-ish zenith
// gradient, a warm golden-hour scattering halo around the sun, and a deck of
// domain-warped cumulus clouds with directional self-shadowing painted over
// the dome. The horizon line is absolutely invariant: for every direction at or
// below the eye equator the shader returns the exact horizon colour, so the
// ground hemisphere always meets the depth fog and the water plane without a
// grey band between them.
//
// Phase 21A turns the old flat grey wisps into lit volumes: the cloud density
// field is projected onto a curved deck (EYEDIR.xz / (EYEDIR.y + 0.14)) so the
// banks recede in perspective toward the horizon, and a second density sample
// taken one step toward LIGHT0_DIRECTION gives each puff a bright cream-gold
// sunlit crown, a peach-gold sun-facing rim and a cool slate-blue underside.
//
// `main.gd` drives sky_top_color, sky_horizon_color and sun_color from the
// time-of-day rig, keeping fog and water locked to sky_horizon_color, so Winter
// stays crisp cool Nordic silver-blue and Autumn stays rich warm amber.
shader_type sky;

uniform vec4 sky_top_color : source_color = vec4(0.22, 0.40, 0.70, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.68, 0.76, 0.84, 1.0);
uniform vec4 sun_color : source_color = vec4(1.0, 0.90, 0.74, 1.0);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.64;
uniform float cloud_softness : hint_range(0.05, 0.6) = 0.24;
// How strongly the offset sun-direction density sample darkens an underside.
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.72;
// Strength of the warm golden-hour halo pooled around the sun and horizon.
uniform float atmosphere_glow : hint_range(0.0, 1.0) = 0.55;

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

// Cumulus density on the projected cloud deck. Two warp octaves shear the base
// field so the billows break into rounded puffs rather than smooth blobs, and
// the coverage/softness pair keeps the same authored knobs as before.
float cloud_field(vec2 uv, float coverage, float softness) {
	vec2 warp = vec2(
		fbm2(uv * 0.42 + vec2(3.1, 1.7)),
		fbm2(uv * 0.42 + vec2(7.7, 5.3))
	) - 0.5;
	float base = fbm2(uv * 0.64 + warp * 0.95);
	float threshold = mix(0.80, 0.28, clamp(coverage, 0.0, 1.0));
	return smoothstep(
		threshold, threshold + max(softness, 0.05), base
	);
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
		sun_dir = normalize(LIGHT0_DIRECTION);
		sun_energy = clamp(LIGHT0_ENERGY, 0.0, 4.0);
	#endif

		// Rayleigh-ish zenith gradient: pale at the horizon, deep blue above.
		float up = clamp(EYEDIR.y, 0.0, 1.0);
		vec3 sky_col = mix(
			sky_horizon_color.rgb,
			sky_top_color.rgb,
			pow(up, 0.48)
		);

		float sun_dot = max(dot(EYEDIR, sun_dir), 0.0);

		// Warm golden-hour atmospheric scattering: a broad amber halo around the
		// sun that pools along the horizon and rides high with the light, so the
		// west sky glows gold while the zenith keeps its cool blue.
		float halo = pow(sun_dot, 5.0) * 0.42 + pow(sun_dot, 22.0) * 0.30;
		float low_band = exp(-up * 5.0);
		vec3 golden = sun_color.rgb * vec3(1.02, 0.86, 0.62);
		sky_col += golden * halo * atmosphere_glow * (0.55 + 0.45 * low_band);
		// A whisper of broad forward scatter keeps the whole sun quarter warm.
		sky_col += sun_color.rgb * pow(sun_dot, 12.0) * 0.20;

		// Tight, soft sun disc.
		float sun_disc = smoothstep(0.9994, 0.99985, sun_dot)
			* 0.55 * clamp(sun_energy, 0.0, 2.0);
		sky_col += sun_color.rgb * sun_disc;

		// --- Sculpted cumulus deck -----------------------------------------
		// Project the view direction onto the deck. The +0.14 bias keeps the
		// projection finite at the horizon and the 1/y term supplies real
		// perspective: cells stretch and recede naturally toward the horizon.
		float h = max(EYEDIR.y + 0.14, 0.10);
		vec2 uv = EYEDIR.xz / h;

		float density = cloud_field(uv, cloud_coverage, cloud_softness);

		// The deck melts into the horizon mist: fade in across 0.02..0.16 of the
		// sky's elevation so no cloud ever clips against a hard band.
		float deck = smoothstep(0.02, 0.16, EYEDIR.y);
		density *= deck;
		// Compress the fade curve so those first few degrees still carry solid
		// billows; the deck reaches full strength without ever hard-cutting.
		float body = pow(clamp(density, 0.0, 1.0), 0.58);

		if (density > 0.001) {
			// Directional self-shadowing: sample the same field one step toward
			// the sun. Dense sky that way means this pixel sits in the puff's own
			// shadow, so every cumulus reads as a volume with a lit crown and a
			// shaded belly. A low sun casts longer shadows across the deck.
			float sun_low = 1.0 - clamp(sun_dir.y, 0.0, 1.0);
			vec2 sun_step = sun_dir.xz * (0.16 + 0.30 * sun_low);
			float toward_sun = cloud_field(
				uv + sun_step, cloud_coverage, cloud_softness
			);
			float lit = smoothstep(0.85, 0.05, toward_sun);
			lit = mix(0.62, lit, cloud_shadow_strength);

			// Cool warm-grey / slate-blue shaded underside.
			vec3 shade = mix(
				sky_top_color.rgb * 0.65, vec3(0.42, 0.45, 0.52), 0.55
			);
			shade = mix(shade, sky_horizon_color.rgb * 0.78, 0.18);

			// Bright warm cream-gold sunlit tops, nudged by the live sun tint so
			// winter clouds stay silver and autumn clouds stay amber.
			vec3 lit_col = vec3(1.06, 0.96, 0.84);
			lit_col = mix(lit_col, lit_col * sun_color.rgb, 0.35);

			vec3 cloud_col = mix(shade, lit_col, smoothstep(0.10, 0.95, lit));

			// Peach-gold forward-scattering rim on thin sun-facing edges.
			float rim = pow(sun_dot, 3.2);
			float edge = smoothstep(0.92, 0.35, body);
			vec3 rim_col = mix(vec3(1.10, 1.02, 0.90), sun_color.rgb, 0.55);
			cloud_col += rim_col * rim * edge * 0.55;

			// Blend in proportion to how much cloud there is, so torn edges keep
			// the sky gradient showing through instead of a painted cut-out.
			sky_col = mix(sky_col, cloud_col, clamp(body, 0.0, 1.0) * 0.96);
		}

		// Fold the whole dome into the horizon mist: at the equator the result is
		// exactly sky_horizon_color and it lifts into the gradient within a few
		// degrees, so there is zero hard white horizon band.
		float haze = 1.0 - smoothstep(0.0, 0.13, EYEDIR.y);
		sky_col = mix(sky_col, sky_horizon_color.rgb, haze * 0.40);

		COLOR = sky_col;
	}
}
