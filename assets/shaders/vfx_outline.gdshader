shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, blend_mix;

instance uniform float outline_amount : hint_range(0.0, 2.5) = 0.0;
instance uniform vec4 outline_color : source_color = vec4(0.361, 0.902, 1.0, 1.0);
instance uniform float outline_width : hint_range(0.0, 0.2) = 0.04;

void vertex() {
	float active = step(0.001, outline_amount);
	float pulse = mix(1.0, 1.55, clamp(outline_amount - 1.0, 0.0, 1.0));
	vec3 obj_scale = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	vec3 safe_normal = length(NORMAL) > 0.0001 ? normalize(NORMAL) : vec3(0.0, 1.0, 0.0);
	VERTEX += (safe_normal * (outline_width * active * pulse)) / max(obj_scale, vec3(0.001));
}

void fragment() {
	if (outline_amount <= 0.001) {
		discard;
	}
	float boost = mix(0.95, 1.25, clamp(outline_amount - 1.0, 0.0, 1.0));
	ALBEDO = clamp(outline_color.rgb * boost, vec3(0.0), vec3(1.0));
	ALPHA = clamp(min(outline_amount, 1.0) * 0.88, 0.0, 0.88);
}
