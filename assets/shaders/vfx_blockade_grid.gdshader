shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec4 grid_color : source_color = vec4(0.749, 0.878, 1.0, 0.72);
uniform float slow_intensity : hint_range(0.1, 1.0) = 0.4;
uniform float grid_density = 6.0;

void fragment() {
	vec2 centered = UV * 2.0 - vec2(1.0);
	float r = length(centered);
	if (r > 1.0) {
		discard;
	}
	vec2 g = abs(fract(centered * grid_density) - 0.5);
	float line = 1.0 - smoothstep(0.04, 0.09, min(g.x, g.y));
	float ripple = 0.5 + 0.5 * sin(r * 22.0 - TIME * 4.2);
	float slow_rings = smoothstep(0.72, 0.96, ripple) * (0.35 + 0.65 * slow_intensity);
	float border = smoothstep(0.86, 0.97, r);
	float base_fill = 0.16 + 0.12 * slow_intensity;
	float alpha = clamp(base_fill + line * 0.24 + slow_rings * 0.22 + border * 0.48, 0.0, 0.76);
	ALBEDO = grid_color.rgb * (0.9 + border * 0.45 + slow_rings * 0.25);
	ALPHA = alpha * grid_color.a;
}
