shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

instance uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;
instance uniform float edge_width : hint_range(0.01, 0.35) = 0.14;
instance uniform vec4 edge_color : source_color = vec4(0.361, 0.902, 1.0, 1.0);
instance uniform vec4 base_tint : source_color = vec4(0.24, 0.28, 0.36, 1.0);
uniform float noise_scale = 3.2;

varying vec3 v_world_pos;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = noise3(v_world_pos * noise_scale) * 0.72 + noise3(v_world_pos * noise_scale * 2.13) * 0.28;
	float cutoff = clamp(dissolve_amount, 0.0, 1.0);
	if (n < cutoff) {
		discard;
	}
	float edge = 1.0 - smoothstep(cutoff, cutoff + max(edge_width, 0.01), n);
	ALBEDO = mix(base_tint.rgb, edge_color.rgb, edge);
	EMISSION = edge_color.rgb * edge * 2.6;
	ROUGHNESS = 0.55;
	METALLIC = 0.35;
}
