shader_type canvas_item;
render_mode unshaded, blend_mix;
// Echo Descent - hallucination gas post effect (wave warp + chromatic split + sickly violet/moss tint
// + grain + rolling shadow bands). Put on a full-screen ColorRect (mouse_filter = MOUSE_FILTER_IGNORE)
// as the LAST child of the HUD CanvasLayer; animate `intensity` 0 -> 1 during hallucinations.
// Optional art helper: ArtMaterials.make_hallucination(intensity).

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float warp_strength = 0.016;
uniform float chroma_strength = 0.009;
uniform vec3 tint_violet : source_color = vec3(0.55, 0.34, 0.72);
uniform vec3 tint_moss : source_color = vec3(0.36, 0.50, 0.33);
uniform float grain_strength = 0.10;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float k = clamp(intensity, 0.0, 1.0);
	vec2 uv = SCREEN_UV;
	float w = k * warp_strength;
	// two slow interfering waves so the image "breathes" like gas
	float wave_x = sin(uv.y * 24.0 + TIME * 3.4) * 0.62 + sin(uv.y * 7.0 - TIME * 1.9) * 0.55;
	float wave_y = cos(uv.x * 19.0 + TIME * 2.7) * 0.50 + sin(uv.x * 5.0 + TIME * 1.3) * 0.42;
	vec2 warped = uv + vec2(wave_x, wave_y) * w;
	// chromatic split grows with intensity + heartbeat pulse
	float ca = k * chroma_strength * (0.6 + 0.4 * sin(TIME * 4.1));
	float r = texture(screen_texture, warped + vec2(ca, 0.0)).r;
	float g = texture(screen_texture, warped).g;
	float b = texture(screen_texture, warped - vec2(ca, 0.0)).b;
	vec3 col = vec3(r, g, b);
	// sickly violet <-> moss vertical banding tint
	float band = 0.5 + 0.5 * sin(uv.y * 9.0 + TIME * 2.2 + sin(uv.x * 5.0 + TIME) * 0.8);
	vec3 sick = mix(tint_violet, tint_moss, band);
	col = mix(col, col * (0.72 + 0.62 * sick) + sick * 0.045, k * 0.78);
	// closing darkness at the edges
	float vig = smoothstep(0.22, 0.85, length((uv - 0.5) * vec2(1.05, 1.0)));
	col *= 1.0 - k * vig * 0.62;
	// static grain + crawling shadow scan
	float n = hash21(floor(uv * vec2(340.0, 190.0)) + floor(TIME * 16.0)) - 0.5;
	col += vec3(n, n * 0.85, n * 1.1) * grain_strength * k;
	col *= 1.0 - k * 0.20 * (0.5 + 0.5 * sin(TIME * 6.0 + uv.y * 28.0));
	col += vec3(0.012, 0.0, 0.022) * k;
	COLOR = vec4(col, 1.0);
}
