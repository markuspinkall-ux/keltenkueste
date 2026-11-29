shader_type spatial;
// Grasbüschel (MultiMesh) mit Wind.
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform vec3 base_col : source_color = vec3(0.07, 0.14, 0.04);
uniform vec3 tip_col : source_color = vec3(0.30, 0.42, 0.16);
varying vec3 tint;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = UV.y;
	VERTEX.x += sin(TIME * 1.7 + wp.x * 0.25 + wp.z * 0.18) * 0.09 * h;
	VERTEX.z += cos(TIME * 1.3 + wp.x * 0.17) * 0.06 * h;
	NORMAL = vec3(0.0, 1.0, 0.0);
	tint = COLOR.rgb;
}
void fragment() {
	ALBEDO = mix(base_col, tip_col, UV.y) * tint;
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.15, 0.2, 0.05);
}
