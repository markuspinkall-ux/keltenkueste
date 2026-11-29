shader_type spatial;
// Bauvorschau (grün = möglich, rot = nicht möglich).
render_mode blend_mix, depth_draw_always, cull_back, unshaded;
uniform vec4 col : source_color = vec4(0.3, 1.0, 0.4, 0.45);
void fragment() {
	float rim = 1.0 - abs(dot(NORMAL, VIEW));
	ALBEDO = col.rgb * (0.6 + rim * 0.8);
	ALPHA = col.a * (0.6 + rim * 0.6);
}
