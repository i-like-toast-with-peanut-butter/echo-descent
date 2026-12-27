class_name ArtFx
extends RefCounted
## Echo Descent - subtle environmental FX helpers (headless-safe, no autoload, no domain wiring).
##
## `make_lamp_cone()` builds a soft, low-alpha additive light cone / beam for the chest lamp:
## an open tapered mesh along local -Z (lens at origin -> far end at -length) with
## `scripts/art/shaders/chest_lamp_cone.gdshader` (Compatibility-friendly, unshaded additive,
## depth-test on / depth-write off, cull disabled, shadows off, render layer 2 / viewmodel-safe).
## If the shader resource is unavailable it falls back to a low-alpha additive StandardMaterial3D.
##
## Geometry (for light_range R and beam angle A):
##   length   = clamp(R * 0.65, 0.4, 24.0)       (60-70% of the light's reach)
##   end radius = max(0.06, tan(A/2) * length * 0.85)
## The mesh has no collision / no children; callers own it and add it to the lamp/chest node
## (e.g. parent to `operator_chest_lamp` or the player's camera/body so it follows the beam).
## Peak additive alpha is ~0.10 * energy (subtle dusty beam in darkness, never a solid cone).
##
## Usage:
##   var cone := ArtFx.make_lamp_cone(12.0, 28.0, Color(1.0, 0.86, 0.62))
##   chest_lamp.add_child(cone)                                   # cone points along node -Z
##   ArtFx.set_lamp_cone_enabled(cone, true, 1.0)                 # toggle + energy scalar
##   ArtFx.set_lamp_cone_enabled(cone, false)                     # flashlight off
##   ArtFx.update_lamp_cone(cone, 14.0, 24.0)                     # retune if the light changes
##   if ArtFx.is_lamp_cone(cone): ...                             # identify ArtFx cones

const CONE_SHADER_PATH := "res://scripts/art/shaders/chest_lamp_cone.gdshader"
const CONE_LENGTH_FACTOR := 0.65
const CONE_RADIUS_FACTOR := 0.85
const CONE_PEAK_ALPHA := 0.10
const CONE_FALLBACK_ALPHA := 0.08
const CONE_CORE_POWER := 1.7
const CONE_SHIMMER := 0.18
const CONE_RENDER_LAYER := 2          # render layer bit 2 (matches PlayerController.VM_RENDER_LAYER)
const CONE_META := "art_lamp_cone"
const CONE_MIN_LENGTH := 0.4
const CONE_MAX_LENGTH := 24.0
const CONE_MIN_RADIUS := 0.06


## Beam length along -Z for a lamp range (clamped).
static func cone_length_for(light_range: float) -> float:
	return clampf(light_range * CONE_LENGTH_FACTOR, CONE_MIN_LENGTH, CONE_MAX_LENGTH)


## Far-end radius of the beam: tan(angle/2) * length * ~0.85 (clamped).
static func cone_radius_for(light_range: float, angle_deg: float) -> float:
	var length := cone_length_for(light_range)
	var half := clampf(angle_deg, 4.0, 80.0) * 0.5
	return maxf(CONE_MIN_RADIUS, tan(deg_to_rad(half)) * length * CONE_RADIUS_FACTOR)


static func _load_cone_shader() -> Shader:
	if ResourceLoader.exists(CONE_SHADER_PATH):
		var res: Resource = load(CONE_SHADER_PATH)
		if res is Shader:
			return res as Shader
	return null


## Soft tapered beam mesh along local -Z (origin at lens, far end at z = -length):
## four tapered planes crossed at 45 degrees around the beam axis (view-independent dusty beam;
## UV.x across width 0..1, UV.y along length 0..1). AABB is +/- end_radius in X/Y and [-length, 0] in Z.
static func _build_cone_mesh(length: float, end_radius: float) -> ArrayMesh:
	var strips := 4
	var planes := 4
	var start_radius := maxf(0.012, end_radius * 0.04)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for p in planes:
		var ang := PI * float(p) / float(planes)
		var ax := Vector3(cos(ang), sin(ang), 0.0)   # width direction perpendicular to beam axis -Z
		var base := verts.size()
		for r in strips + 1:
			var t := float(r) / float(strips)
			var z := -length * t
			var rad := lerpf(start_radius, end_radius, t)
			verts.append(ax * rad + Vector3(0.0, 0.0, z))
			verts.append(-ax * rad + Vector3(0.0, 0.0, z))
			var nrm := Vector3(-sin(ang), cos(ang), 0.0)
			normals.append(nrm)
			normals.append(nrm)
			uvs.append(Vector2(1.0, t))
			uvs.append(Vector2(0.0, t))
		for r in strips:
			var i0 := base + r * 2
			var i1 := i0 + 1
			var i2 := i0 + 2
			var i3 := i0 + 3
			indices.append(i0)
			indices.append(i2)
			indices.append(i1)
			indices.append(i1)
			indices.append(i2)
			indices.append(i3)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _make_cone_material(color: Color, length: float) -> Material:
	var sh := _load_cone_shader()
	if sh != null:
		var m := ShaderMaterial.new()
		m.resource_name = "ArtLampConeShader"
		m.shader = sh
		m.set_shader_parameter("tint", color)
		m.set_shader_parameter("energy", 1.0)
		m.set_shader_parameter("peak_alpha", CONE_PEAK_ALPHA)
		m.set_shader_parameter("fade_len", length)
		m.set_shader_parameter("core_power", CONE_CORE_POWER)
		m.set_shader_parameter("shimmer", CONE_SHIMMER)
		return m
	# fallback: simple low-alpha additive unshaded material (never crashes headless / missing shader)
	var fb := StandardMaterial3D.new()
	fb.resource_name = "ArtLampConeFallback"
	fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fb.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fb.cull_mode = BaseMaterial3D.CULL_DISABLED
	fb.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	fb.disable_receive_shadows = true
	fb.albedo_color = Color(color.r, color.g, color.b, CONE_FALLBACK_ALPHA)
	return fb


## Create a subtle additive chest-lamp beam cone along local -Z (lens at origin -> -length).
## light_range / angle_deg mirror the chest SpotLight3D (range 12 m, spot_angle 28 deg default).
## Returns a MeshInstance3D (no collision, no children, shadows off, render layer 2).
static func make_lamp_cone(light_range: float = 12.0, angle_deg: float = 28.0, color: Color = Color(1.0, 0.86, 0.62)) -> MeshInstance3D:
	var length := cone_length_for(light_range)
	var radius := cone_radius_for(light_range, angle_deg)
	var mi := MeshInstance3D.new()
	mi.name = "ChestLampCone"
	mi.mesh = _build_cone_mesh(length, radius)
	var mat := _make_cone_material(color, length)
	mi.material_override = mat
	mi.layers = CONE_RENDER_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.visible = true
	mi.set_meta(CONE_META, true)
	mi.set_meta("art_cone_length", length)
	mi.set_meta("art_cone_radius", radius)
	mi.set_meta("art_cone_light_range", light_range)
	mi.set_meta("art_cone_angle_deg", angle_deg)
	mi.set_meta("art_cone_energy", 1.0)
	mi.set_meta("art_cone_base_alpha", CONE_FALLBACK_ALPHA)
	return mi


## True when `node` is an ArtFx lamp cone created by make_lamp_cone().
static func is_lamp_cone(node: Variant) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if not (node is MeshInstance3D):
		return false
	var n := node as MeshInstance3D
	return n.has_meta(CONE_META) and bool(n.get_meta(CONE_META))


## Toggle an ArtFx lamp cone (visible) and scale its brightness (energy 0..4; default 1.0).
## Safe with null / invalid / non-ArtFx nodes (does nothing).
static func set_lamp_cone_enabled(cone: MeshInstance3D, enabled: bool, energy: float = 1.0) -> void:
	if cone == null or not is_instance_valid(cone) or not is_lamp_cone(cone):
		return
	var e := clampf(energy, 0.0, 4.0)
	cone.visible = enabled
	cone.set_meta("art_cone_energy", e)
	var mat: Material = cone.material_override
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("energy", e)
	elif mat is StandardMaterial3D:
		var sm := mat as StandardMaterial3D
		var base_a := float(cone.get_meta("art_cone_base_alpha", CONE_FALLBACK_ALPHA))
		var c := sm.albedo_color
		sm.albedo_color = Color(c.r, c.g, c.b, clampf(base_a * e, 0.0, 0.25))


## Rebuild an ArtFx cone's mesh to match a new light range / beam angle (keeps material, meta, state).
## Safe with null / invalid / non-ArtFx nodes (does nothing).
static func update_lamp_cone(cone: MeshInstance3D, light_range: float, angle_deg: float) -> void:
	if cone == null or not is_instance_valid(cone) or not is_lamp_cone(cone):
		return
	var length := cone_length_for(light_range)
	var radius := cone_radius_for(light_range, angle_deg)
	cone.mesh = _build_cone_mesh(length, radius)
	cone.set_meta("art_cone_length", length)
	cone.set_meta("art_cone_radius", radius)
	cone.set_meta("art_cone_light_range", light_range)
	cone.set_meta("art_cone_angle_deg", angle_deg)
	var mat: Material = cone.material_override
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("fade_len", length)
