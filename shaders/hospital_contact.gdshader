shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;

uniform vec3 ink : source_color = vec3(0.045, 0.038, 0.032);

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float distance_to_edge = max(p.x, p.y) + min(p.x, p.y) * 0.18;
	ALBEDO = ink;
	ALPHA = (1.0 - smoothstep(0.08, 0.98, distance_to_edge)) * clamp(COLOR.a * 1.45, 0.0, 0.62);
}
