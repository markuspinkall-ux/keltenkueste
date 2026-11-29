shader_type spatial;
// Keltisches Küstenterrain: Gras, Erde, Sand, Granit (triplanar) – Mischung nach Höhe/Hang.
render_mode cull_back, diffuse_burley;

uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D paint_tex : filter_linear;
uniform float terrain_half = 240.0;
uniform float sea_level = 0.0;

varying vec3 wpos;
varying vec3 wnorm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 triplanar(sampler2D t, vec3 p, vec3 n, float s) {
	vec3 b = pow(abs(n), vec3(4.0));
	b /= (b.x + b.y + b.z);
	return texture(t, p.zy * s).rgb * b.x + texture(t, p.xz * s).rgb * b.y + texture(t, p.xy * s).rgb * b.z;
}

void fragment() {
	vec2 uv = wpos.xz;
	float n_big = texture(noise_tex, uv * 0.0035).r;
	float n_mid = texture(noise_tex, uv * 0.017).r;
	float n_small = texture(noise_tex, uv * 0.09).r;

	// Gras: zwei Maßstäbe gegen Kachelmuster, Farbvariation (sattes Grün bis Heide-Oliv)
	vec3 grass = mix(texture(grass_tex, uv * 0.11).rgb, texture(grass_tex, uv * 0.027 + 0.3).rgb, 0.45);
	vec3 tint = mix(vec3(0.48, 0.58, 0.40), vec3(0.74, 0.72, 0.50), smoothstep(0.3, 0.75, n_big));
	tint = mix(tint, vec3(0.70, 0.62, 0.55), smoothstep(0.62, 0.8, n_mid) * 0.45); // Heide-Flecken
	grass *= tint * (0.8 + n_small * 0.3);
	grass = mix(vec3(dot(grass, vec3(0.3, 0.55, 0.15))), grass, 0.78);

	vec3 dirt = texture(dirt_tex, uv * 0.09).rgb * (0.85 + n_small * 0.3);
	vec3 sand = texture(sand_tex, uv * 0.07).rgb * (0.9 + n_mid * 0.2);
	vec3 rock = triplanar(rock_tex, wpos, wnorm, 0.055) * (0.8 + n_mid * 0.35);

	float slope = 1.0 - wnorm.y;
	float h = wpos.y;
	vec3 col = grass;

	// natürliche Erdflecken
	float dirt_amt = smoothstep(0.66, 0.78, n_mid * 0.55 + n_big * 0.5) * 0.65;
	// gemalter Erdboden (Bauplätze, Pfade)
	vec2 puv = (wpos.xz + terrain_half) / (2.0 * terrain_half);
	float painted = texture(paint_tex, puv).r * (0.75 + n_small * 0.5);
	dirt_amt = max(dirt_amt, clamp(painted, 0.0, 1.0));
	col = mix(col, dirt, dirt_amt);

	// Strand
	float sand_amt = 1.0 - smoothstep(sea_level + 1.4, sea_level + 2.4 + n_mid * 1.6, h);
	col = mix(col, sand, sand_amt);
	// nasser Sand / Meeresboden
	col *= mix(1.0, 0.62, smoothstep(sea_level + 0.4, sea_level - 1.5, h));

	// Granit an steilen Hängen und auf Gipfeln
	float rock_amt = smoothstep(0.26, 0.42, slope + (n_mid - 0.5) * 0.18);
	rock_amt = max(rock_amt, smoothstep(21.0, 27.0, h + n_mid * 4.0));
	col = mix(col, rock, rock_amt);

	ALBEDO = col;
	ROUGHNESS = mix(0.92, 0.55, smoothstep(sea_level + 0.6, sea_level - 0.5, h));
	SPECULAR = 0.3;
}
