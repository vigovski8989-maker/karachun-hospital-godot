shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

// The plate under the name of a room: it faces the camera, keeps the scale of its node, and has the colour of the
// department on its left. Sizes are in metres before that scale.
uniform vec2 size;
uniform vec3 fill : source_color;
uniform vec3 rim : source_color;
uniform vec3 band : source_color;

varying vec2 at;

void vertex() {
	at = VERTEX.xy * size;
	VERTEX = vec3(at * length(MODEL_MATRIX[0].xyz), 0.0);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	float r = size.y * 0.24;
	vec2 q = abs(at) - size * 0.5 + r;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
	float soft = max(fwidth(d), 0.0001);
	float edge = size.y * 0.075;
	vec3 inside = mix(band, fill, smoothstep(-soft, soft, at.x + size.x * 0.5 - size.y * 0.42));
	ALBEDO = mix(inside, rim, smoothstep(-soft, soft, d + edge));
	ALPHA = 1.0 - smoothstep(-soft, soft, d);
}
