shader_type spatial;
// Gebäude mit Stammesfarbe: Dachflächen (nach oben zeigend, im oberen Teil
// des Modells) werden in team_color eingefärbt, die Ziegelstruktur bleibt.
render_mode cull_back, diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 team_color : source_color = vec3(0.62, 0.11, 0.12);
uniform vec3 aabb_min = vec3(-0.5);
uniform vec3 aabb_size = vec3(1.0);
uniform float roof_start = 0.38;  // ab dieser Höhe (Anteil) kann Dach sein
uniform float roof_slope = 0.3;   // Normalen-Y ab der eine Fläche als Dach gilt
uniform float strength = 1.0;

varying float hnorm;
varying vec3 lnorm;

void vertex() {
	hnorm = (VERTEX.y - aabb_min.y) / aabb_size.y;
	lnorm = NORMAL;
}

void fragment() {
	vec3 col = texture(albedo_tex, UV).rgb;
	float up = smoothstep(roof_slope, roof_slope + 0.15, normalize(lnorm).y);
	float high = smoothstep(roof_start, roof_start + 0.08, hnorm);
	// Weiße/helle Flächen (Putz, Schnee) und sehr dunkle nicht einfärben
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	float sat = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
	float paintable = smoothstep(0.98, 0.9, l);
	float m = up * high * paintable * strength;
	// Helligkeitsdetail behalten, Farbton durch Teamfarbe ersetzen
	// Helligkeit relativ zum mittleren Dachton -> gleichmäßiges Rot, dunkle Bretter werden dunkelrot
	vec3 tinted = team_color * clamp(l / 0.4, 0.5, 1.05);
	ALBEDO = mix(col, tinted, m);
	ROUGHNESS = texture(rough_tex, UV).g;
	METALLIC = 0.0;
	SPECULAR = 0.3;
}
