shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

// 海面：程序化波浪法线 + 深浅渐变 + 闪光。
// 颜色由关卡按区域传入（deep_color / shallow_color / glint_color），配合污染 / 净化的区域配色。

uniform vec3 deep_color : source_color = vec3(0.02, 0.07, 0.10);
uniform vec3 shallow_color : source_color = vec3(0.07, 0.24, 0.28);
uniform vec3 glint_color : source_color = vec3(0.72, 0.92, 1.0);
uniform float wave_scale = 0.16;
uniform float wave_speed = 0.7;
uniform float wave_strength = 0.55;
uniform float glint_strength = 0.16;

varying vec3 world_pos;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y);
}

float wave(vec2 p, float t) {
	float h = sin(p.x * 1.3 + t * 1.1) * 0.32;
	h += sin(p.y * 1.7 - t * 0.9 + p.x * 0.4) * 0.28;
	h += vnoise(p * 1.8 + vec2(t * 0.35, -t * 0.22)) * 0.5;
	h += vnoise(p * 4.1 - vec2(t * 0.5, t * 0.3)) * 0.2;
	return h;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME * wave_speed;
	vec2 p = world_pos.xz * wave_scale;
	float e = 0.06;
	float h0 = wave(p, t);
	float hx = wave(p + vec2(e, 0.0), t);
	float hz = wave(p + vec2(0.0, e), t);
	// 用高度场差分求世界法线，再转到视图空间
	vec3 n = normalize(vec3((h0 - hx) * wave_strength, e * 4.0, (h0 - hz) * wave_strength));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float level = clamp(h0 * 0.5 + 0.5, 0.0, 1.0);
	ALBEDO = mix(deep_color, shallow_color, level);
	ROUGHNESS = 0.12;
	METALLIC = 0.15;
	SPECULAR = 0.5;
	// 波峰处的高光闪烁
	float glint = pow(level, 6.0) * glint_strength;
	EMISSION = glint_color * glint;
}
