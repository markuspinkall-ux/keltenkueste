shader_type spatial;
// Gotteshand: aus der Tattoo-Textur extrudiertes Modell.
// Finger und Daumen werden im Vertex-Shader um ihre Knöchel gebogen (curl 0 = offen, 1 = Faust).

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform bool palm_side = false;
uniform vec3 skin : source_color = vec3(0.81, 0.64, 0.56);
uniform float curl = 0.0;
uniform vec4 fbase[5];   // xy = Knöchel (lokal x/z), zw = Fingerrichtung (x/z)
uniform vec4 fdata[5];   // x = halbe Breite, y = Länge, z = max. Beugewinkel
uniform float rim_amount = 0.12;

void vertex() {
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	int best = -1;
	float best_score = 1e9;
	for (int i = 0; i < 5; i++) {
		vec2 D = normalize(fbase[i].zw);
		vec2 N = vec2(-D.y, D.x);
		vec2 q = p.xz - fbase[i].xy;
		float s = dot(q, D);
		float lat = abs(dot(q, N));
		if (s > 0.0 && lat < fdata[i].x && s < fdata[i].y * 1.4) {
			float sc = lat / fdata[i].x;
			if (sc < best_score) {
				best_score = sc;
				best = i;
			}
		}
	}
	if (best >= 0) {
		float ang = curl * fdata[best].z;
		if (ang > 0.001) {
			vec2 B = fbase[best].xy;
			vec2 D = normalize(fbase[best].zw);
			vec2 N = vec2(-D.y, D.x);
			vec2 q = p.xz - B;
			float s = dot(q, D);
			float lat = dot(q, N);
			float R = fdata[best].y / ang;
			float th = s / R;
			float r = R + p.y;
			float along = r * sin(th);
			float h = -R + r * cos(th);
			vec2 xz = B + D * along + N * lat;
			p = vec3(xz.x, h, xz.y);
			float nd = dot(n.xz, D);
			float nl = dot(n.xz, N);
			float nd2 = nd * cos(th) + n.y * sin(th);
			float ny2 = -nd * sin(th) + n.y * cos(th);
			vec2 nxz = D * nd2 + N * nl;
			n = vec3(nxz.x, ny2, nxz.y);
		}
	}
	VERTEX = p;
	NORMAL = n;
}

void fragment() {
	vec3 c;
	if (palm_side) {
		c = skin * 0.92;
	} else {
		c = texture(tex, UV).rgb * 0.82;
	}
	ALBEDO = c;
	ROUGHNESS = 0.62;
	SPECULAR = 0.25;
	RIM = rim_amount;
	RIM_TINT = 0.4;
}
