shader_type spatial;
// The sea of the seaside levels: from the wet sand of a winding shore to the open water, with no far bank.
// It used to be a flat blue strip 22 m wide with grass behind it, and looked like a moat.
// One quad (WorldBuild._sea): x along the shore, z away from the beach, metres.
render_mode shadows_disabled;

uniform float shore = 0.0;     // world z of the water's edge
uniform vec3 sand : source_color = vec3(0.91, 0.827, 0.624);
uniform vec3 wet : source_color = vec3(0.76, 0.66, 0.47);
uniform vec3 shallow : source_color = vec3(0.50, 0.80, 0.77);
uniform vec3 water : source_color = vec3(0.21, 0.58, 0.66);
uniform vec3 deep : source_color = vec3(0.13, 0.42, 0.56);
uniform vec3 foam : source_color = vec3(0.93, 0.98, 0.97);

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float bay = sin(at.x * 0.115) * 1.05 + sin(at.x * 0.31 + 1.7) * 0.42 + sin(at.x * 0.83 + 0.4) * 0.13;
	float wash = sin(TIME * 0.7 + at.x * 0.06) * 0.28;                 // the wave runs up the sand and back
	float off = at.z - shore - bay;                                    // metres from the edge, > 0 is water
	float d = off - wash;
	float swell = sin(at.z * 0.9 + sin(at.x * 0.21) * 1.6 - TIME * 0.8) * sin(at.x * 0.17 + at.z * 0.23 + TIME * 0.25);
	vec3 c = mix(shallow, water, smoothstep(0.4, 7.0, d));
	c = mix(c, deep, smoothstep(9.0, 46.0, d));
	c *= 1.0 + 0.045 * swell * smoothstep(1.0, 5.0, d) * (1.0 - smoothstep(40.0, 90.0, d));
	float crest = smoothstep(0.82, 0.97, sin(d * 1.25 + sin(at.x * 0.37) * 0.9 - TIME * 0.55)) * smoothstep(0.7, 1.6, d) * (1.0 - smoothstep(3.0, 8.5, d));
	c = mix(c, foam, crest * 0.42 * (0.55 + 0.45 * sin(at.x * 0.52 + 2.0)));
	c = mix(foam, c, smoothstep(0.10, 0.42, d));
	vec3 beach = mix(sand, wet, smoothstep(-1.5, -0.35, off));
	ALBEDO = mix(beach, c, smoothstep(-0.05, 0.05, d));
	ROUGHNESS = mix(0.95, 0.42, smoothstep(0.0, 1.5, d));
	SPECULAR = mix(0.05, 0.28, smoothstep(0.0, 1.5, d));
}
