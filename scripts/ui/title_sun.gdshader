shader_type canvas_item;
render_mode unshaded;

uniform vec4 sun_color : source_color = vec4(1.0, 0.36, 0.14, 1.0);
uniform float seed = 1.0;

float hash_cell(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise_cell(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash_cell(i), hash_cell(i + vec2(1.0, 0.0)), f.x),
		mix(hash_cell(i + vec2(0.0, 1.0)), hash_cell(i + vec2(1.0)), f.x), f.y
	);
}

void fragment() {
	vec2 p = (UV - 0.5) * 5.8;
	float r = length(p);
	float halo = exp(-max(r - 0.78, 0.0) * 3.7) * (1.0 - smoothstep(1.4, 2.8, r));
	float corona = exp(-abs(r - 1.0) * 19.0);
	float disk = 1.0 - smoothstep(0.97, 1.02, r);
	vec2 sphere = p / (1.0 + sqrt(max(1.0 - r * r, 0.0))) + vec2(seed, TIME * 0.028);
	float grain = noise_cell(sphere * 10.0) * 0.5 + noise_cell(sphere * 26.0) * 0.32;
	grain += noise_cell(sphere * 69.0) * 0.18;
	float filaments = smoothstep(0.52, 0.84, grain);
	float limb = smoothstep(0.59, 1.0, r);
	vec3 surface = sun_color.rgb * (0.42 + grain * 0.76 + limb * 0.32);
	surface = mix(surface, mix(sun_color.rgb, vec3(1.0, 0.95, 0.85), 0.65), filaments * 0.76);
	vec3 glow = mix(sun_color.rgb * 0.88, surface, disk);
	COLOR = vec4(glow, max(disk, halo * 0.29 + corona * 0.34)) * COLOR;
}
