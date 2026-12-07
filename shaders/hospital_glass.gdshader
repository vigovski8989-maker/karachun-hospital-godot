shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform vec3 glass_tint : source_color = vec3(0.48, 0.71, 0.76);
uniform vec3 glint_tint : source_color = vec3(0.87, 0.97, 1.0);

void fragment() {
	float fresnel = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.3);
	float stripe = 1.0 - smoothstep(0.010, 0.019, abs(UV.y - 0.46));
	float reflection = 1.0 - smoothstep(0.016, 0.092, abs(UV.x + UV.y * 0.62 - 0.89));
	ALBEDO = mix(glass_tint, glint_tint, clamp(stripe + reflection + fresnel, 0.0, 1.0));
	ALPHA = 0.065 + fresnel * 0.21 + stripe * 0.18 + reflection * 0.062;
}
