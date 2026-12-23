shader_type spatial;
// Master surface: triplanar scanned material + tint + baked edge wear, grime, AO + rain response.
// Vertex colour: R = AO, G = convex edge, B = grime.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float g_wetness;
global uniform float g_rain;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_roughness_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float tile = 0.5;
uniform bool world_space = false;
uniform vec3 tint : source_color = vec3(1.0);
uniform float tint_amount : hint_range(0.0, 1.0) = 0.0;
uniform float avg_luma = 0.3;
uniform float metallic_set : hint_range(0.0, 1.0) = 0.0;
uniform float rough_mul = 1.0;
uniform float rough_add = 0.0;
uniform float normal_strength = 1.0;
uniform float wear : hint_range(0.0, 1.0) = 0.5;
uniform vec3 wear_color : source_color = vec3(0.56, 0.57, 0.58);
uniform float wear_metallic = 1.0;
uniform float grime : hint_range(0.0, 1.0) = 0.6;
uniform vec3 grime_color : source_color = vec3(0.045, 0.04, 0.035);
uniform float wet_response : hint_range(0.0, 1.0) = 1.0;
uniform float puddles : hint_range(0.0, 1.0) = 0.0;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform bool use_vcol = true;
uniform sampler2D planar_tex : hint_default_black, filter_linear, repeat_disable;
uniform float planar_amount = 0.0;
uniform float planar_y = 0.0;

varying vec3 tp;
varying vec3 tn;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = MODEL_NORMAL_MATRIX * NORMAL;
	wnrm = (any(isnan(wnrm)) || length(wnrm) < 1e-4) ? vec3(0.0, 1.0, 0.0) : normalize(wnrm);
	if (world_space) { tp = wpos; tn = wnrm; } else { tp = VERTEX; tn = NORMAL; }
}

vec3 nrm(sampler2D t, vec2 uv) {
	vec2 xy = texture(t, uv).rg * 2.0 - 1.0;
	xy *= normal_strength;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// expanding rain rings on standing water: returns a normal offset
vec2 ripples(vec2 uv, float t) {
	vec2 acc = vec2(0.0);
	for (int layer = 0; layer < 3; layer++) {
		float sc = 3.0 + float(layer) * 1.7;
		vec2 p = uv * sc + float(layer) * 17.3;
		vec2 cell = floor(p);
		for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
			vec2 c = cell + vec2(float(i), float(j));
			float h = hash21(c);
			float ph = fract(t * (0.7 + h * 0.5) + h * 7.0);
			vec2 centre = c + 0.5 + 0.35 * (vec2(hash21(c + 3.1), hash21(c + 9.7)) - 0.5);
			vec2 d = p - centre;
			float r = length(d);
			float ring = sin((r - ph * 0.9) * 40.0) * smoothstep(0.12, 0.0, abs(r - ph * 0.9)) * (1.0 - ph) * (1.0 - ph);
			acc += normalize(d + 1e-5) * ring;
		}
	}
	return acc;
}

void fragment() {
	vec3 n = (any(isnan(tn)) || length(tn) < 1e-4) ? vec3(0.0, 1.0, 0.0) : normalize(tn);
	vec3 w = pow(abs(n), vec3(6.0));
	w /= (w.x + w.y + w.z);
	vec2 ux = tp.zy * tile, uy = tp.xz * tile, uz = tp.xy * tile;
	vec3 alb = texture(albedo_tex, ux).rgb * w.x + texture(albedo_tex, uy).rgb * w.y + texture(albedo_tex, uz).rgb * w.z;
	vec3 arm = texture(arm_tex, ux).rgb * w.x + texture(arm_tex, uy).rgb * w.y + texture(arm_tex, uz).rgb * w.z;
	vec3 tx = nrm(normal_tex, ux), ty = nrm(normal_tex, uy), tz = nrm(normal_tex, uz);
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	vec3 nn = normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
	vec3 nw = world_space ? nn : normalize(MODEL_NORMAL_MATRIX * nn);

	float luma = dot(alb, vec3(0.2126, 0.7152, 0.0722));
	alb = mix(alb, tint * clamp(luma / max(avg_luma, 0.02), 0.0, 2.2), tint_amount);
	float rough = clamp(arm.g * rough_mul + rough_add, 0.03, 1.0);
	float metal = max(arm.b, metallic_set);
	float ao = arm.r;

	vec3 vc = use_vcol ? COLOR.rgb : vec3(1.0, 0.0, 0.0);
	float n1 = texture(noise_tex, ux / tile * 0.9).r * w.x + texture(noise_tex, uy / tile * 0.9).r * w.y + texture(noise_tex, uz / tile * 0.9).r * w.z;
	float n2 = texture(noise_tex, ux / tile * 3.7).g * w.x + texture(noise_tex, uy / tile * 3.7).g * w.y + texture(noise_tex, uz / tile * 3.7).g * w.z;
	// drips: grime runs down vertical faces
	float drip = texture(noise_tex, vec2((tp.x + tp.z) * 5.0, tp.y * 0.35)).b * (1.0 - abs(n.y));
	// edge wear: paint chipped to bare metal on exposed convex edges
	float wm = smoothstep(0.55, 0.75, vc.g * 1.25 + (n2 - 0.5) * 0.9 + (n1 - 0.5) * 0.5 - (1.0 - wear) * 0.9);
	alb = mix(alb, wear_color, wm);
	metal = mix(metal, wear_metallic, wm);
	rough = mix(rough, 0.32, wm);
	// grime: collects in occluded creases and undersides
	float gm = clamp(vc.b * (0.55 + n1 * 0.9) * grime, 0.0, 1.0);
	gm = max(gm, grime * 0.45 * smoothstep(0.62, 0.9, drip) * smoothstep(0.35, 0.7, n1));
	alb = mix(alb, grime_color, gm * 0.85);
	rough = mix(rough, 0.9, gm * 0.7);
	metal *= 1.0 - gm * 0.8;
	ao *= vc.r;

	// rain: wet darkening, slicker surface, streaks running down verticals, puddles on flats
	float up = clamp(wnrm.y, 0.0, 1.0);
	float wet = g_wetness * wet_response;
	float streak = texture(noise_tex, vec2(wpos.x * 2.3 + wpos.z * 2.1, wpos.y * 0.18 + TIME * 0.05)).b;
	float wetmask = wet * mix(0.35 + 0.65 * smoothstep(0.35, 0.7, streak), 1.0, up);
	alb *= mix(1.0, 0.55, wetmask * (1.0 - metal) * smoothstep(0.2, 0.9, rough));
	rough = mix(rough, rough * 0.38 + 0.09, wetmask);
	// a water film fills the micro relief, so wet flats lose most of their fine normal detail
	vec3 gn = normalize(wnrm);
	nw = normalize(mix(nw, gn, wetmask * up * 0.7));
	vec3 planar = vec3(0.0);
	if (puddles > 0.0 && up > 0.85) {
		float pn = texture(noise_tex, wpos.xz * 0.045).r * 0.5 + texture(noise_tex, wpos.xz * 0.13 + 0.3).g * 0.32 + texture(noise_tex, wpos.xz * 0.41 + 0.7).b * 0.18;
		float pm = smoothstep(1.0 - puddles * 0.74, 1.0 - puddles * 0.74 + 0.2, pn + (0.5 - luma) * 0.1) * wet * smoothstep(0.85, 0.97, up);
		vec2 rp = ripples(wpos.xz, TIME) * g_rain * 0.035;
		vec3 pnrm = normalize(vec3(rp.x, 1.0, rp.y));
		nw = normalize(mix(nw, pnrm, pm));
		alb *= mix(1.0, 0.68, pm);
		rough = mix(rough, 0.03, pm);
		metal = mix(metal, 0.0, pm);
		ao = mix(ao, 1.0, pm);
		if (planar_amount > 0.0 && abs(wpos.y - planar_y) < 0.25) {
			// mirror-camera reflection: sharp in standing water, faint and broken on the wet film around it
			float film = wetmask * (1.0 - pm) * 0.1;
			vec2 ruv = vec2(1.0 - SCREEN_UV.x, SCREEN_UV.y) + rp * 0.6 * pm + (vec2(pn, luma) - 0.5) * 0.004;
			vec3 vdir = normalize(CAMERA_POSITION_WORLD - wpos);
			float fres = 0.3 + 0.7 * pow(1.0 - clamp(vdir.y, 0.0, 1.0), 4.0); // lifted well above physical so mirrors read from a high camera
			vec3 rc = texture(planar_tex, ruv).rgb;
			float sp = 0.0035;
			vec3 rb = (rc + texture(planar_tex, ruv + vec2(sp, 0.0)).rgb + texture(planar_tex, ruv - vec2(sp, 0.0)).rgb + texture(planar_tex, ruv + vec2(0.0, sp * 1.7)).rgb + texture(planar_tex, ruv - vec2(0.0, sp * 1.7)).rgb) * 0.2;
			planar = (rc * pm + rb * film) * fres * planar_amount;
		}
	}

	if (any(isnan(nw))) { nw = vec3(0.0, 1.0, 0.0); }
	ALBEDO = alb;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.5;
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	EMISSION = emission_color * emission_energy + planar;
}
