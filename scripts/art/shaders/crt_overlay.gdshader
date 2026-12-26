shader_type canvas_item;
render_mode unshaded, blend_mix;
// Echo Descent - old CRT / bunker camera overlay (scanlines + film grain + vignette + faint flicker).
// Put on a full-screen ColorRect (mouse_filter = MOUSE_FILTER_IGNORE) above the HUD or scene.
// Optional art helper: ArtMaterials.make_crt_overlay(strength) returns a ready ShaderMaterial.

uniform float overlay_strength : hint_range(0.0, 1.0) = 1.0;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.16;
uniform float scanline_count = 360.0;
uniform float grain_strength : hint_range(0.0, 0.3) = 0.05;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.6;
uniform float flicker_strength : hint_range(0.0, 0.2) = 0.02;
uniform vec3 shade_tint : source_color = vec3(0.015, 0.02, 0.016);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = UV;
	// scanlines (rolling very slightly so static screens feel alive)
	float roll = 0.6 * sin(TIME * 0.7);
	float scan = 0.5 + 0.5 * sin((uv.y + roll * 0.002) * scanline_count * 6.2831853);
	float scan_dark = 1.0 - smoothstep(0.30, 0.85, scan);
	// film grain
	vec2 px = floor(uv * vec2(460.0, 260.0));
	float t = floor(TIME * 16.0);
	float grain = hash12(px + vec2(t * 7.13, t * 3.71));
	// vignette: heavy corners, breathing slightly
	vec2 d = (uv - 0.5) * vec2(1.08, 1.0);
	float vig = smoothstep(0.30, 0.80, length(d));
	float pulse = 0.82 + 0.18 * sin(TIME * 2.9);
	float dark = scan_dark * scanline_strength + vig * vignette_strength * pulse + max(grain - 0.55, 0.0) * grain_strength * 1.6;
	float flick = 1.0 + flicker_strength * sin(TIME * 43.0) * sin(TIME * 7.3);
	float alpha = clamp(dark, 0.0, 0.92) * overlay_strength * flick;
	vec3 col = shade_tint + vec3(0.035, 0.045, 0.038) * scan_dark;
	COLOR = vec4(col, alpha);
}
