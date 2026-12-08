shader_type spatial;
// One material for every plain (untextured, opaque, lit) surface merged by WorldBuild._merge.
// It reproduces the StandardMaterial3D the merge used to make per roughness/metallic pair
// (vertex_color_use_as_albedo + vertex_color_is_srgb): colour comes from COLOR, roughness and
// metallic from UV2, so a room's plain surfaces merge into one draw instead of one per pair.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

void vertex() {
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / (1.0 + 0.055)), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = UV2.x;
	METALLIC = UV2.y;
	SPECULAR = 0.5;
}
