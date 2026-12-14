shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;

uniform vec3 ink : source_color = vec3(0.045, 0.038, 0.032);
uniform float gain = 1.0;   // set by graphics preset: stronger when the sun casts no shadows (low)

// Vertex COLOR: rg = quad size / 4 m, b = 1 for a soft patch (furniture, trees), 0 for one tile of a wall strip,
// a = strength. A patch fades over half its short side on every edge. A wall strip is laid once per 1 m tile and
// is 1.5 m long: across the wall it fades the same way, along the wall it fades linearly over the 0.5 m it shares
// with the next tile, so two neighbours add up to an even band (no dark dashes at the joints).
void fragment() {
	vec2 ext = max(COLOR.rg * 4.0, vec2(0.05));
	vec2 d = abs(UV * 2.0 - 1.0) * ext * 0.5;
	float fade = min(ext.x, ext.y) * 0.5;
	vec2 e = clamp((ext * 0.5 - d) / fade, 0.0, 1.0);
	float k = smoothstep(0.0, 1.0, e.x) * smoothstep(0.0, 1.0, e.y);
	if (COLOR.b < 0.5) {
		bool along_x = ext.x >= ext.y;
		float half_len = (along_x ? ext.x : ext.y) * 0.5;
		float lap = max(2.0 * (half_len - 0.5), 0.05);
		float k_len = clamp((half_len - (along_x ? d.x : d.y)) / lap, 0.0, 1.0);
		k = k_len * smoothstep(0.0, 1.0, along_x ? e.y : e.x);
	}
	ALBEDO = ink;
	ALPHA = k * clamp(COLOR.a * 1.45 * gain, 0.0, 0.72);
}
