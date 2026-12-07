shader_type spatial;
uniform vec3 c1 : source_color = vec3(0.25, 0.50, 0.21);
uniform vec3 c2 : source_color = vec3(0.19, 0.42, 0.17);
varying vec3 wp;
float h21(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p){ vec2 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
  return mix(mix(h21(i),h21(i+vec2(1,0)),f.x), mix(h21(i+vec2(0,1)),h21(i+vec2(1,1)),f.x), f.y); }
void vertex(){ wp = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment(){
  float patches = vn(wp.xz * 0.14);
  // Subtle mowed park-lawn stripes like Two Point campus grounds
  float stripe = smoothstep(-0.35, 0.35, sin((wp.x - wp.z) * 1.35));
  float grain = vn(wp.xz * 3.2) * 0.6 + vn(wp.xz * 11.0) * 0.4;
  float clover = step(0.972, h21(floor(wp.xz * 10.0))) * step(0.52, patches);
  vec3 base = mix(c1, c2, patches * 0.72);
  base *= mix(0.94, 1.05, stripe);
  base = mix(base, vec3(0.32, 0.54, 0.23), vn(wp.xz * 0.06 + vec2(3.1, 1.9)) * 0.28);
  base = mix(base, vec3(0.84, 0.76, 0.44), clover * 0.30);
  ALBEDO = base * (0.93 + 0.11 * grain);
  ROUGHNESS = 0.92;
  SPECULAR = 0.08;
}
