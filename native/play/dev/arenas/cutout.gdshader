shader_type spatial;
// Grey test surface with a world grid. Fragments that stand between the camera and the player are
// dithered away inside a circle around the player, so the player is never lost behind scenery.
uniform vec3 base : source_color = vec3(0.2, 0.21, 0.22);
uniform vec3 line_col : source_color = vec3(0.3, 0.31, 0.33);
uniform float grid = 1.0;
uniform float cut = 0.0;                 // 0 solid .. 1 fully cut (set per occluder by the camera rig)
uniform vec3 holes[4];                   // x, y: a focus on screen, 0..1. z: its distance from the camera
uniform int hole_count = 0;
uniform float cut_radius = 0.11;         // fraction of the screen height
uniform float aspect = 1.7778;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 an = abs(wnrm);
	vec2 g = an.y > 0.5 ? wpos.xz : (an.x > 0.5 ? wpos.zy : wpos.xy);
	vec2 f = abs(fract(g / grid - 0.5) - 0.5) * grid;
	float w = fwidth(g.x) + fwidth(g.y);
	float l = 1.0 - smoothstep(0.015, 0.015 + w, min(f.x, f.y));
	ALBEDO = mix(base, line_col, l * 0.8);
	ROUGHNESS = 0.82;
	METALLIC = 0.0;
	if (cut > 0.001) {
		float hole = 0.0;
		float rim = 0.0;
		for (int i = 0; i < hole_count; i++) {
			vec2 d = SCREEN_UV - holes[i].xy;
			d.x *= aspect;
			float r = length(d) / cut_radius;
			float nearer = step(-VERTEX.z, holes[i].z - 0.4);
			hole = max(hole, (1.0 - smoothstep(0.75, 1.0, r)) * nearer);
			rim = max(rim, smoothstep(0.94, 1.0, r) * (1.0 - smoothstep(1.0, 1.03, r)) * nearer);
		}
		// ordered dither so the hole has a soft edge without transparency sorting
		vec2 px = floor(FRAGCOORD.xy);
		float dither = fract(dot(px, vec2(0.5, 0.25)) + 0.125 * mod(px.x + px.y, 2.0));
		if (hole * cut > dither) {
			discard;
		}
		EMISSION = vec3(0.5, 0.55, 0.6) * rim * cut * 0.25;
	}
}
