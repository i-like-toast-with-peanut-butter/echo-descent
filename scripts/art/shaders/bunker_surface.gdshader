shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Echo Descent - world-space triplanar grimy bunker surface.
// Works on ANY mesh (BoxMesh walls, CSG-free floors, bulky debris) without UVs:
//   * tileable albedo texture sampled triplanar in world space
//   * moss creeping on upward-facing + low geometry (cavities, floor edges)
//   * damp/wet darkening + gloss near the floor, plus optional ORM (AO/roughness/metallic)
// Optional art helper: ArtMaterials.make_bunker_surface("concrete" | "concrete_wet" |
//   "steel_rusted" | "floor_wet" | "hazard_faded").

uniform sampler2D albedo_tex : source_color, hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float use_orm : hint_range(0.0, 1.0) = 0.0;
uniform vec3 tint : source_color = vec3(0.85, 0.85, 0.80);
uniform float world_scale = 0.5;
uniform vec3 moss_color : source_color = vec3(0.105, 0.155, 0.062);
uniform vec3 moss_color_light : source_color = vec3(0.23, 0.28, 0.145);
uniform float moss_amount : hint_range(0.0, 1.0) = 0.55;
uniform float wetness : hint_range(0.0, 1.0) = 0.2;
uniform float damp_height = 1.4;
uniform float overall_roughness : hint_range(0.0, 1.0) = 0.85;
uniform float overall_metallic : hint_range(0.0, 1.0) = 0.05;
uniform float emission_glow : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

vec3 tri_rgb(sampler2D tex, vec3 p, vec3 w, float sc) {
	vec3 x = texture(tex, p.zy * sc).rgb;
	vec3 y = texture(tex, p.xz * sc).rgb;
	vec3 z = texture(tex, p.xy * sc).rgb;
	return x * w.x + y * w.y + z * w.z;
}

void fragment() {
	vec3 n = normalize(v_world_nrm);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z + 0.0001);
	vec3 alb = tri_rgb(albedo_tex, v_world_pos, w, world_scale) * tint;
	vec3 orm = tri_rgb(orm_tex, v_world_pos, w, world_scale);

	// moss mask: favors up-facing surfaces, low elevations in the room and blotchy noise
	float up = smoothstep(0.35, 0.92, n.y);
	float low = 1.0 - smoothstep(-0.25, damp_height, v_world_pos.y);
	float blotch = texture(albedo_tex, v_world_pos.xz * world_scale * 1.9 + vec2(v_world_pos.y * 0.11)).g;
	float moss = clamp((up * 0.80 + low * 0.70 + blotch * 0.30 - 0.28) * moss_amount * 1.9, 0.0, 1.0);
	moss *= smoothstep(0.22, 0.72, blotch + 0.30 * up);
	vec3 moss_col = mix(moss_color, moss_color_light, smoothstep(0.35, 0.80, blotch));
	alb = mix(alb, moss_col, moss * 0.92);

	// damp/wet near floor level, non-up-facing faces slightly wetter (seeping walls)
	float wet_band = wetness * (1.0 - smoothstep(-0.1, 0.75, v_world_pos.y));
	float wet = clamp(wet_band * (1.0 - moss * 0.75) + wetness * (1.0 - up) * 0.18, 0.0, 1.0);

	float rough_src = mix(overall_roughness, orm.g, use_orm);
	float metal_src = mix(overall_metallic, orm.b, use_orm);
	ALBEDO = alb * (1.0 - 0.45 * wet);
	ROUGHNESS = clamp(mix(rough_src, 0.09, wet), 0.05, 1.0);
	METALLIC = clamp(metal_src + wet * 0.15, 0.0, 1.0);
	AO = mix(1.0, orm.r, use_orm);
	AO_LIGHT_AFFECT = 0.25;
	SPECULAR = 0.32;
	EMISSION = vec3(0.03, 0.045, 0.035) * emission_glow;
}
