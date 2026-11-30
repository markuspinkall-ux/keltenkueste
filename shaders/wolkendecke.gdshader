shader_type spatial;
// Wolkendecke über dem Bestiarium: dichte, langsam ziehende Wolken.
// Die unterste Schicht ist undurchsichtig, darüber lockere Schichten für Tiefe.
render_mode cull_disabled, depth_draw_opaque, shadows_disabled;

uniform sampler2D noise_a : repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_b : repeat_enable, filter_linear_mipmap;
uniform float density = 1.0;      // 1 = undurchsichtig
uniform float radius = 80.0;
uniform float speed = 0.004;
uniform vec3 tint : source_color = vec3(0.86, 0.88, 0.92);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz * 0.006;
	float a = texture(noise_a, uv + vec2(TIME * speed, TIME * speed * 0.6)).r;
	float b = texture(noise_b, uv * 2.3 - vec2(TIME * speed * 1.4, 0.0)).r;
	float n = a * 0.65 + b * 0.35;
	// Rand weich auslaufen lassen (liegt auf den Bergflanken)
	float r = length(UV - vec2(0.5)) * 2.0;
	float edge = 1.0 - smoothstep(0.82, 1.0, r);
	float cover = mix(smoothstep(0.35, 0.7, n), 1.0, density);
	ALPHA = clamp(cover * edge, 0.0, 1.0);
	float shade = 0.72 + n * 0.38;
	ALBEDO = tint * shade;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	BACKLIGHT = vec3(0.4);
}
