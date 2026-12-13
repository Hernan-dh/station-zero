shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
varying vec2 ground;
void vertex() { ground = VERTEX.xz; }
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	vec2 p = ground * 2.8;
	p.x += sin(p.y * 0.7 + TIME * 0.6) * 0.35;
	vec2 cell = abs(fract(vec2(p.x + p.y * 0.5, p.y)) - 0.5);
	float vein = 1.0 - smoothstep(0.025, 0.10, min(cell.x, cell.y));
	float flow = 0.5 + 0.5 * sin(ground.x * 0.9 + ground.y * 0.7 - TIME * 1.4);
	vec3 color = mix(vec3(0.34, 0.025, 0.65), vec3(0.02, 0.9, 0.85), flow * vein);
	ALBEDO = color;
	EMISSION = color * (0.5 + vein * 1.4);
	ALPHA = (0.22 + vein * 0.36) * (1.0 - smoothstep(0.94, 1.0, r));
}
