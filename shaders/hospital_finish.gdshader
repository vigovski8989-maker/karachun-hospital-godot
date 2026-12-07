shader_type spatial;

// All patterns are measured in metres and run continuously across the build grid.
uniform int finish = 0; // basket parquet, stone floor, timber slats, ceramic wall, vinyl, terrazzo
uniform vec3 tint : source_color;
uniform sampler2D grain_tex : source_color, filter_linear_mipmap, repeat_enable;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

float variation(vec2 p) {
	vec3 h = fract(vec3(p.xyx) * 0.1031);
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float joint(float p, float width) {
	float d = 0.5 - abs(fract(p) - 0.5);
	return 1.0 - smoothstep(width, width + clamp(fwidth(p), 0.002, 0.14), d);
}

void fragment() {
	float seam = 0.0;
	float tone = 1.0;
	float rough = 0.5;
	float edge_light = 0.0;
	if (finish == 0) {
		vec2 q = world_pos.xz / 0.56;
		vec2 id = floor(q);
		bool rotated = mod(id.x + id.y, 2.0) < 1.0;
		vec2 grain_uv = rotated ? world_pos.zx : world_pos.xz;
		float across = rotated ? q.y : q.x;
		float board = variation(vec2(floor(fract(across) * 4.0), id.x + id.y * 109.0));
		seam = max(joint(across * 4.0, 0.010), max(joint(q.x, 0.007), joint(q.y, 0.007)));
		float grain = texture(grain_tex, grain_uv * vec2(0.87, 0.46)).r;
		tone = 0.91 + board * 0.10 + grain * 0.18;
		rough = 0.66 + board * 0.10;
	} else if (finish == 1 || finish == 3) {
		float along = abs(world_normal.z) > 0.5 ? world_pos.x : world_pos.z;
		vec2 q = finish == 1 ? world_pos.xz / 0.75 : vec2(along, world_pos.y) / vec2(0.60, 0.46);
		float tile = variation(floor(q));
		seam = max(joint(q.x, 0.008), joint(q.y, 0.008));
		tone = 0.94 + tile * 0.10;
		if (finish == 1) {
			float mineral = texture(grain_tex, world_pos.xz * 1.15).r;
			tone *= mix(0.96, 1.04, mineral);
		}
		rough = finish == 1 ? 0.70 : 0.66;
	} else if (finish == 2) {
		float along = abs(world_normal.z) > 0.5 ? world_pos.x : world_pos.z;
		float q = along * 9.0;
		float slat = variation(vec2(floor(q), 6.2));
		seam = joint(q, 0.050);
		edge_light = joint(q - 0.16, 0.025) * 0.07;
		float grain = texture(grain_tex, vec2(along * 0.81, world_pos.y * 0.40)).r;
		tone = 0.86 + slat * 0.14 + grain * 0.22;
		rough = 0.70 + slat * 0.10;
	} else {
		float grain = texture(grain_tex, world_pos.xz * (finish == 4 ? 1.25 : 0.94)).r;
		tone = mix(0.96, 1.03, grain);
		rough = mix(0.68, 0.80, grain);
		if (finish == 4) {
			vec2 ctile = world_pos.xz / 0.62;
			vec2 cid = floor(ctile);
			vec2 cf = fract(ctile);
			float cchk = mod(cid.x + cid.y, 2.0);
			seam = max(joint(ctile.x, 0.013), joint(ctile.y, 0.013)) * 0.55;
			float cbev = (1.0 - smoothstep(0.013, 0.048, min(min(cf.x, 1.0 - cf.x), min(cf.y, 1.0 - cf.y)))) * 0.022;
			float cmicro = variation(cid) * 0.04 - 0.02;
			float fleck = step(0.92, variation(floor(world_pos.xz * 48.0)));
			tone *= (cchk < 0.5 ? 0.958 : 1.026) + cmicro + cbev - fleck * 0.035;
			rough = 0.65 + (1.0 - grain) * 0.09;
		} else if (finish == 5) {
			vec2 tile2 = world_pos.xz / 0.5;
			vec2 tid = floor(tile2);
			vec2 tf = fract(tile2);
			float checker = mod(tid.x + tid.y, 2.0);
			seam = max(joint(tile2.x, 0.018), joint(tile2.y, 0.018)) * 0.65;
			float bevel = (1.0 - smoothstep(0.018, 0.055, min(min(tf.x, 1.0 - tf.x), min(tf.y, 1.0 - tf.y)))) * 0.028;
			float micro = variation(tid) * 0.045 - 0.022;
			float vein = texture(grain_tex, world_pos.xz * 0.62 + vec2(variation(tid) * 0.37)).r;
			tone *= (checker < 0.5 ? 0.945 : 1.032) + micro + (vein - 0.5) * 0.05 + bevel;
			rough = 0.66 + (1.0 - vein) * 0.08;
		}
	}
	float base_occlusion = (finish == 2 || finish == 3) ? mix(0.71, 1.0, smoothstep(0.0, 0.56, world_pos.y)) : 1.0;
	vec3 grout_tint = finish == 2 ? tint * 0.72 : (finish == 5 ? tint * vec3(0.76, 0.80, 0.78) : tint * vec3(0.82, 0.80, 0.76));
	vec3 lit = tint * (tone + edge_light) * base_occlusion;
	ALBEDO = mix(lit, grout_tint, seam);
	ROUGHNESS = mix(rough, 0.90, seam);
	SPECULAR = 0.20;
}
