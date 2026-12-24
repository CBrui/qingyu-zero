shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

// 区域门能量场：横向扫描光带 + 边缘渐隐 + 轻微脉冲，叠加混合发光（配合 glow 有泛光）。
// 颜色由 RegionGate 传入：锁定 = 橙红，开启后能量场收起。

uniform vec4 field_color : source_color = vec4(1.0, 0.32, 0.22, 1.0);
uniform float intensity = 1.25;
uniform float scroll_speed = 1.6;

void fragment() {
	vec2 uv = UV;
	float band = sin(uv.y * 26.0 + TIME * scroll_speed * 4.0);
	float scan = 0.55 + 0.45 * band;
	float edge = smoothstep(0.0, 0.14, uv.x) * smoothstep(0.0, 0.14, 1.0 - uv.x)
			* smoothstep(0.0, 0.10, uv.y) * smoothstep(0.0, 0.10, 1.0 - uv.y);
	float pulse = 0.88 + 0.12 * sin(TIME * 2.4);
	float flicker = 0.94 + 0.06 * sin(uv.x * 40.0 + TIME * 9.0);
	float a = edge * (0.34 + 0.42 * scan) * pulse * flicker;
	ALBEDO = field_color.rgb * intensity * (0.7 + 0.3 * scan);
	ALPHA = clamp(a, 0.0, 1.0);
}
