shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

instance uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
instance uniform vec4 flash_color : source_color = vec4(0.361, 0.902, 1.0, 1.0);

void fragment() {
	float amount = clamp(flash_amount, 0.0, 1.0);
	if (amount <= 0.001) {
		discard;
	}
	ALBEDO = clamp(flash_color.rgb * mix(1.0, 1.35, amount), vec3(0.0), vec3(1.0));
	ALPHA = clamp(amount * flash_color.a * 0.85, 0.0, 0.85);
}
