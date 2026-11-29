shader_type spatial;
// Meer mit Wellen, Tiefenfarbe (aus Terrain-Höhenkarte) und Brandungsschaum.
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D height_tex : filter_linear;
uniform sampler2D wave_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave_normal2 : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float terrain_half = 240.0;
uniform vec3 shallow_col : source_color = vec3(0.16, 0.52, 0.50);
uniform vec3 deep_col : source_color = vec3(0.03, 0.14, 0.24);

varying vec3 wpos;

float terrain_h(vec2 xz) {
	vec2 uv = (xz + terrain_half) / (2.0 * terrain_half);
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) return -20.0;
	return texture(height_tex, uv).r;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(wpos.x * 0.09 + TIME * 1.1) * 0.16 + sin(wpos.z * 0.13 + wpos.x * 0.04 + TIME * 0.8) * 0.11;
	VERTEX.y += w;
	wpos.y += w;
}

void fragment() {
	float depth = clamp(-terrain_h(wpos.xz), 0.0, 30.0);
	vec3 col = mix(shallow_col, deep_col, smoothstep(0.0, 9.0, depth));
	vec2 t = vec2(TIME);
	vec3 n1 = texture(wave_normal, wpos.xz * 0.018 + t * vec2(0.010, 0.006)).rgb;
	vec3 n2 = texture(wave_normal2, wpos.xz * 0.041 - t * vec2(0.007, 0.012)).rgb;
	NORMAL_MAP = normalize(mix(n1, n2, 0.5));
	NORMAL_MAP_DEPTH = 0.7;

	// Brandung: Schaumband an der Küstenlinie, pulsierend
	float shore = 1.0 - smoothstep(0.0, 1.1, depth);
	float pulse = 0.55 + 0.45 * sin(TIME * 1.4 - depth * 4.0 + n1.r * 5.0);
	float foam = clamp(shore * pulse * 1.3 + shore * shore * 0.5, 0.0, 1.0);
	foam *= smoothstep(0.35, 0.6, n2.g + 0.25);

	ALBEDO = mix(col, vec3(0.93, 0.96, 0.97), foam);
	ROUGHNESS = mix(0.06, 0.7, foam);
	METALLIC = 0.0;
	SPECULAR = 0.55;
	ALPHA = clamp(mix(0.62, 0.96, smoothstep(0.0, 3.5, depth)) + foam, 0.0, 1.0);
}
