shader_type spatial;

// Diorama architectural wall shader: sRGB vertex colors + subtle plaster grain + grounded floor-seam AO.
uniform sampler2D plaster_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float use_tex = 1.0;
uniform float rough = 0.84;

varying vec3 world_pos;
varying vec3 world_normal;

vec3 srgb_to_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 base = srgb_to_lin(COLOR.rgb);
	float is_cap = step(0.55, world_normal.y);
	float grain = use_tex > 0.5 ? texture(plaster_tex, UV).r : 0.5;
	float tex_mod = mix(1.0, mix(0.95, 1.04, grain), use_tex * (1.0 - is_cap));
	// Grounded Two Point-style floor-junction AO on vertical wall surfaces
	float base_ao = mix(mix(0.73, 1.0, smoothstep(-0.02, 0.54, world_pos.y)), 1.04, is_cap);
	ALBEDO = base * tex_mod * base_ao;
	ROUGHNESS = mix(rough, 0.50, is_cap);
	SPECULAR = mix(0.14, 0.28, is_cap);
}
