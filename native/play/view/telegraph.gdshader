shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, blend_mix;
// The warning language: an amber outline of exactly the zone that will be struck, filling from the machine
// outwards as the wind-up runs. It turns red when the aim locks and flashes white on the strike.
uniform float progress = 0.0;
uniform float hot = 0.0;
uniform float flash = 0.0;
uniform float alpha = 1.0;

void fragment() {
	float edge = max(smoothstep(0.93, 0.97, UV.x), smoothstep(0.9, 0.96, UV.y));
	float fill = 1.0 - smoothstep(progress - 0.02, progress, UV.x);
	vec3 amber = vec3(1.0, 0.62, 0.08);
	vec3 red = vec3(1.0, 0.12, 0.05);
	vec3 col = mix(amber, red, hot);
	col = mix(col, vec3(1.0), flash);
	float a = max(edge * 0.95, mix(0.07, 0.34, fill));
	a = mix(a, 0.8, flash);
	ALBEDO = col * (1.5 + flash * 2.0 + edge * 1.0);
	ALPHA = a * alpha;
}
