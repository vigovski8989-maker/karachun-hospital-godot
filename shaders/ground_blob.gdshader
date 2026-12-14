shader_type spatial;
// Soft round contact shadow under a character, drawn when the sun casts no shadows (graphics "low").
// One MultiMesh for every character (WorldView._sync_ground_blobs): INSTANCE_CUSTOM.r = strength.
render_mode unshaded, shadows_disabled, depth_draw_never, cull_disabled;

uniform vec3 ink : source_color = vec3(0.045, 0.038, 0.032);
varying float strength;

void vertex() {
	strength = INSTANCE_CUSTOM.r;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	ALBEDO = ink;
	ALPHA = (1.0 - smoothstep(0.42, 1.0, r)) * strength;
}
