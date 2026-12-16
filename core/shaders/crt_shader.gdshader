shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;

group_uniforms curvature;
uniform float curvature : hint_range(0.0, 0.5) = 0.0;

group_uniforms scanlines;
uniform float scanline_count : hint_range(50.0, 1080.0) = 180.0; // roughly your game's pixel height
uniform float scanline_intensity : hint_range(0.0, 1.0) = 0.35;

group_uniforms color;
uniform float aberration : hint_range(0.0, 0.01) = 0.0015;
uniform float mask_strength : hint_range(0.0, 1.0) = 0.15;
uniform float brightness : hint_range(0.5, 2.0) = 2.0;

group_uniforms vignette_and_flicker;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.05;
uniform float flicker_amount : hint_range(0.0, 0.1) = 0.01;
uniform float flicker_speed : hint_range(0.0, 100.0) = 60.0;

vec2 curve_uv(vec2 uv) {
	uv = uv * 2.0 - 1.0;
	//vec2 offset = vec2(uv.y * uv.y, uv.x * uv.x) * curvature;
	//uv += uv * offset;
	return uv * 0.5 + 0.5;
}

void fragment() {
	vec2 uv = curve_uv(UV);

	// Outside the curved screen = black bezel
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		// Chromatic aberration (stronger toward the edges)
		vec2 dir = uv - 0.5;
		vec3 col;
		col.r = texture(screen_tex, uv + dir * aberration).r;
		col.g = texture(screen_tex, uv).g;
		col.b = texture(screen_tex, uv - dir * aberration).b;

		// Scanlines
		float s = sin(uv.y * scanline_count * 6.28318) * 0.5 + 0.5;
		col *= mix(1.0, 0.5 + 0.5 * s, scanline_intensity);

		// RGB phosphor mask
		vec3 mask = vec3(1.0 - mask_strength);
		mask[int(mod(FRAGCOORD.x, 3.0))] = 1.0;
		col *= mask;

		// Vignette
		float vig = uv.x * (1.0 - uv.x) * uv.y * (1.0 - uv.y) * 16.0;
		col *= pow(clamp(vig, 0.0, 1.0), vignette_strength);

		// Flicker and brightness compensation
		col *= 1.0 + sin(TIME * flicker_speed) * flicker_amount;
		col *= brightness;

		COLOR = vec4(col, 1.0);
	}
}