// Keepwright — dense 3D grass and wildflowers.
//
// GPU-instanced blade cards shared by the meadow tufts and flower stems. The
// instance/vertex COLOR stream carries each blade or petal colour; the shader
// adds a grounded root-to-tip gradient, a gentle wind sway and a luminous
// backlit glow. Blades shrink smoothly into the meadow at distance so the
// finite scatter dissolves with zero popping.
//
// UV contract: UV.y = 0.0 at the blade root, 1.0 at the tip.

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Gentle breeze. Set to 0.0 for reduced-motion captures.
uniform float wind_strength : hint_range(0.0, 1.0) = 0.08;
uniform float wind_speed : hint_range(0.0, 5.0) = 1.6;
// Smooth distance shrink: fully grown near, invisible past fade_far.
uniform float fade_near = 75.0;
uniform float fade_far = 135.0;
uniform vec3 season_tint = vec3(1.0, 1.0, 1.0);
// Winter rime on the blade tips. Summer default 0.0 keeps turf unchanged.
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Whole-frame Autumn warmth (Phase 8A). Summer-neutral default 0.0.
uniform float autumn_warmth : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	vec3 world_origin = MODEL_MATRIX[3].xyz;

	// Wind bend in instance-local space: upper blade only, phase-locked to the
	// blade's world position so neighbours move coherently as gusts.
	float sway = sin(TIME * wind_speed + world_origin.x * 0.35 + world_origin.z * 0.28);
	float bend = sway * wind_strength * UV.y * UV.y;
	VERTEX.x += bend;
	VERTEX.z += bend * 0.45;

	// Fade the whole blade toward its root with distance instead of letting it
	// pop out of the scatter radius.
	float cam_dist = length(CAMERA_POSITION_WORLD - world_origin);
	float dist_scale = 1.0 - smoothstep(fade_near, fade_far, cam_dist);
	VERTEX *= max(dist_scale, 0.0);

	// Upward-biased soft normal: cards blend into the meadow light without
	// hard dark facets from their intersecting planes.
	NORMAL = normalize(vec3(0.0, 1.0, 0.0) + NORMAL * 0.35);
}

void fragment() {
	// COLOR carries authored sRGB blade/wildflower colour. Forward+ shades in
	// linear space, so decode there; Compatibility keeps the raw value.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 base = COLOR.rgb;
#else
	vec3 base = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
#endif

	// Grounded root, sunlit tip: a soft vertical AO/warmth gradient. The root
	// stays lifted so individual clumps never read as dark flecks against the
	// sunlit lawn.
	float tip = clamp(UV.y, 0.0, 1.0);
	float gradient = mix(0.80, 1.10, tip);
	vec3 albedo = base * gradient;
	albedo *= mix(vec3(1.0), vec3(1.06, 1.02, 0.92), smoothstep(0.45, 1.0, tip) * 0.5);
	albedo *= season_tint;
	// Whole-frame Autumn warmth: shift the blade toward golden straw and
	// amber-ochre, slightly deeper at the tip, so the meadow reads autumn.
	if (autumn_warmth > 0.001) {
		vec3 autumn_blade = mix(
			vec3(0.54, 0.36, 0.12),
			vec3(0.68, 0.48, 0.16),
			smoothstep(0.2, 0.9, tip)
		);
		albedo = mix(albedo, autumn_blade, autumn_warmth * 0.85);
	}
	// Winter frost rimes the upper blade toward pale snow. It strengthens
	// toward the tip so the meadow floor stays warm beneath the frost line.
	albedo = mix(
		albedo,
		vec3(0.82, 0.87, 0.92),
		snow_cover * smoothstep(0.15, 0.85, tip) * 0.78
	);
	ALBEDO = clamp(albedo, vec3(0.0), vec3(1.0));

	// Luminous sunlit grass glow.
	BACKLIGHT = ALBEDO * 0.28;

	ROUGHNESS = 0.84;
	SPECULAR = 0.16;
	METALLIC = 0.0;
}
