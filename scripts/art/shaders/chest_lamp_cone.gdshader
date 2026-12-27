shader_type spatial;
// Echo Descent - soft additive chest-lamp light beam (Compatibility-safe, no real volumetric fog).
// Applied to ArtFx's crossed tapered beam planes along local -Z (lens at origin -> far end at -fade_len).
// UV.x = across the beam (0..1), UV.y = along the beam (0 at lens, 1 at far end). A smooth radial
// falloff (brightest on the beam axis, zero at the edges) plus near/far length fades and a faint
// drifting dust shimmer reads as a quiet dusty cone in darkness - never a solid triangle.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.86, 0.62, 1.0);
uniform float energy : hint_range(0.0, 4.0) = 1.0;
uniform float peak_alpha : hint_range(0.0, 0.25) = 0.10;
uniform float fade_len : hint_range(0.1, 30.0) = 7.8;
uniform float core_power : hint_range(0.5, 4.0) = 1.7;
uniform float shimmer : hint_range(0.0, 0.5) = 0.18;

varying vec3 v_local;
varying vec2 v_uv;

void vertex() {
	v_local = VERTEX;
	v_uv = UV;
}

void fragment() {
	float radial = abs(v_uv.x * 2.0 - 1.0);                     // 0 on beam axis, 1 at soft edge
	float soft = pow(clamp(1.0 - radial, 0.0, 1.0), core_power); // radial beam profile
	float t = clamp(v_uv.y, 0.0, 1.0);                           // along the beam
	float near_fade = smoothstep(0.0, 0.035, t);
	float far_fade = pow(1.0 - t, 1.35);
	// subtle drifting dust motes / uneven beam density
	float dust = 1.0 + shimmer * sin(v_local.x * 11.0 + TIME * 0.9) * sin(v_local.y * 9.0 - TIME * 0.6) * sin(v_local.z * 6.0 + TIME * 0.45);
	float a = peak_alpha * soft * near_fade * far_fade * dust * clamp(energy, 0.0, 4.0);
	ALBEDO = tint.rgb;
	ALPHA = clamp(a, 0.0, 0.20);
}
