shader_type spatial;
// Auswahlring unter Einheiten / Gebäuden.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;
uniform vec4 col : source_color = vec4(0.4, 1.0, 0.4, 0.9);
uniform float thickness = 0.1;
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float a = smoothstep(1.0 - thickness - 0.06, 1.0 - thickness, d) * (1.0 - smoothstep(0.94, 1.0, d));
	ALBEDO = col.rgb;
	ALPHA = a * col.a;
}
