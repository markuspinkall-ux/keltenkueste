shader_type spatial;
// Animation für Modelle ohne Skelett: Beine und Arme werden im Vertex-Shader
// anhand ihrer Lage im Modell (Höhe, links/rechts, vorne/hinten) bewegt.
render_mode cull_back, diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 aabb_min = vec3(-0.5);
uniform vec3 aabb_size = vec3(1.0);
uniform int body = 0;            // 0 = Mensch, 1 = Vierbeiner
uniform float walk_phase = 0.0;
uniform float walk_amount = 0.0;
uniform float work_amount = 0.0;
uniform float work_swing = 0.0;  // 0 = ausgeholt, 1 = zugeschlagen
uniform float hip = 0.47;        // Hüfthöhe (Anteil der Modellhöhe)
uniform float shoulder = 0.78;   // Schulterhöhe
uniform int tool_mode = 0;        // 1 = Werkzeug in der rechten Hand schwingen (Axt)
uniform float tool_x = 0.12;
uniform float arm_x = 0.24;      // ab diesem seitlichen Abstand zählt ein Vertex zum Arm

void vertex() {
	vec3 v = VERTEX;
	float h = aabb_size.y;
	vec3 c = aabb_min + aabb_size * 0.5;
	float sx = (v.x - c.x) / aabb_size.x;
	float sz = (v.z - c.z) / aabb_size.z;
	float hip_y = aabb_min.y + h * hip;

	if (body == 0) {
		// Beine: gegenläufig um die Hüfte schwingen
		float legw = 1.0 - smoothstep(hip_y - h * 0.1, hip_y, v.y);
		float side = clamp(sx / 0.07, -1.0, 1.0);
		float a = sin(walk_phase) * 0.42 * walk_amount * side * legw;
		float dy = v.y - hip_y;
		v.z += -dy * sin(a);
		// Fuß beim Vorschwingen leicht anheben
		v.y += max(0.0, sin(walk_phase) * side) * walk_amount * legw * h * 0.035;

		// Arme: um die Schulter drehen
		float sh_y = aabb_min.y + h * shoulder;
		float armw = smoothstep(arm_x, arm_x + 0.07, abs(sx))
			* (1.0 - smoothstep(sh_y, sh_y + h * 0.08, v.y))
			* smoothstep(aabb_min.y + h * 0.2, aabb_min.y + h * 0.42, v.y)
			* smoothstep(-0.25, -0.05, sz);
		float swing_walk = -sin(walk_phase) * 0.5 * walk_amount * sign(sx);
		float swing_work = mix(0.8, 0.0, work_swing) * work_amount;
		float b = (swing_walk + swing_work) * armw;
		if (tool_mode == 1) { b = swing_walk * armw; }
		float ady = v.y - sh_y;
		float adz = v.z - c.z;
		v.y = sh_y + ady * cos(b) + adz * sin(b);
		v.z = c.z - ady * sin(b) + adz * cos(b);
		if (tool_mode == 1) {
			// Axthieb: ganzer Oberkörper samt Axt kippt um die Hüfte – erst zurück, dann weit nach vorn
			float uw = smoothstep(hip_y - h * 0.02, hip_y + h * 0.12, v.y);
			float chop = mix(0.32, -0.95, work_swing) * work_amount * uw;
			float py = v.y - hip_y;
			float pz = v.z - c.z;
			v.y = hip_y + py * cos(chop) + pz * sin(chop);
			v.z = c.z - py * sin(chop) + pz * cos(chop);
		} else {
			// Oberkörper beim Zuschlagen leicht mitnehmen
			float torso = smoothstep(hip_y, aabb_min.y + h, v.y);
			v.z += torso * work_amount * (work_swing - 0.4) * h * 0.08;
		}
	} else {
		// Vierbeiner: diagonale Beinpaare (Kreuzgang)
		float legw = 1.0 - smoothstep(hip_y - h * 0.08, hip_y, v.y);
		float pair = sign(sx + 0.0001) * sign(sz + 0.0001);
		float a = sin(walk_phase) * 0.45 * walk_amount * pair * legw;
		float dy = v.y - hip_y;
		v.z += -dy * sin(a);
		v.y += max(0.0, sin(walk_phase) * pair) * walk_amount * legw * h * 0.04;
	}
	VERTEX = v;
}

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	ALBEDO = t.rgb;
	ROUGHNESS = texture(rough_tex, UV).g;
	METALLIC = 0.0;
	SPECULAR = 0.35;
}
