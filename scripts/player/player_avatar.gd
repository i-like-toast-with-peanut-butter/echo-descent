class_name PlayerAvatar
extends Node3D
## Procedural third-person player avatar (ROADMAP §5.10).
##
## Built entirely at runtime from primitive meshes: helmet, torso, arms, legs,
## backpack, colored suit, four distinct visor styles, billboard callsign
## nameplate, shoulder lamp + SpotLight3D flashlight and a radio indicator.
##
## Used for remote player proxies and copied by `MimicEnemy` (which always uses
## a full non-first-person avatar). All setters are safe to call before the node
## enters the tree: configuration is stored and applied in `_ready()`.

const DEFAULT_SUIT_COLOR := Color(0.24, 0.46, 0.64, 1.0)
const VISOR_STYLES: Array[String] = ["standard", "split", "halo", "veteran"]

const VISOR_COLORS := {
	"standard": Color(0.35, 0.9, 1.0, 1.0),
	"split": Color(1.0, 0.62, 0.16, 1.0),
	"halo": Color(1.0, 0.88, 0.5, 1.0),
	"veteran": Color(1.0, 0.36, 0.2, 1.0),
}

const CROUCH_DROP := 0.42
const NAME_HEIGHT := 2.1

var callsign: String = "Operator"
var suit_color: Color = DEFAULT_SUIT_COLOR
var visor_style: String = "standard"

var _flashlight_on: bool = false
var _flashlight_range: float = 12.0
var _crouched: bool = false
var _first_person: bool = false
var _alive: bool = true
var _radio_on: bool = false
var _look_pitch: float = 0.0

var _built: bool = false
var _body: Node3D = null
var _head_pivot: Node3D = null
var _visor_container: Node3D = null
var _nameplate: Label3D = null
var _light: SpotLight3D = null
var _lens_mi: MeshInstance3D = null
var _radio_mi: MeshInstance3D = null

var _suit_mat: StandardMaterial3D = null
var _suit_dark_mat: StandardMaterial3D = null
var _trim_mat: StandardMaterial3D = null
var _visor_mat: StandardMaterial3D = null
var _lens_mat: StandardMaterial3D = null
var _radio_mat: StandardMaterial3D = null


func _ready() -> void:
	_ensure_built()
	_apply_all()


# ---------------------------------------------------------------------------
# Public API (all safe before add_child)
# ---------------------------------------------------------------------------

## info keys: `name` (callsign), `suit_color` (Color or html string), `visor` (style id).
func configure(info: Dictionary) -> void:
	if info == null:
		return
	if info.has("name"):
		var nm := str(info.get("name", ""))
		if nm != "":
			callsign = nm
	elif info.has("callsign"):
		var nm2 := str(info.get("callsign", ""))
		if nm2 != "":
			callsign = nm2
	if info.has("suit_color"):
		suit_color = _to_color(info.get("suit_color"), suit_color)
	if info.has("visor"):
		visor_style = _normalize_visor(str(info.get("visor", "standard")))
	if info.has("alive"):
		_alive = bool(info.get("alive", true))
	_apply_all()


func set_callsign(text: String) -> void:
	callsign = text
	if _built:
		_apply_callsign()


func set_suit_color(color: Variant, new_visor_style: String = "") -> void:
	suit_color = _to_color(color, suit_color)
	if new_visor_style != "":
		visor_style = _normalize_visor(new_visor_style)
	if _built:
		_apply_suit()
		_apply_visor()


func set_visor_style(style: String) -> void:
	visor_style = _normalize_visor(style)
	if _built:
		_apply_visor()


func set_flashlight(on: bool, range_m: float = 12.0) -> void:
	_flashlight_on = on
	_flashlight_range = maxf(1.0, range_m)
	if _built:
		_apply_flashlight()


func set_crouched(crouched: bool) -> void:
	_crouched = crouched
	if _built:
		_apply_pose()


func set_first_person(hidden: bool) -> void:
	_first_person = hidden
	if _built:
		_apply_visibility()


func set_alive(alive: bool) -> void:
	_alive = alive
	if _built:
		_apply_visibility()


func set_radio_indicator(on: bool) -> void:
	_radio_on = on
	if _built:
		_apply_radio()


## Optional helper used by remote proxies so the head follows network pitch.
func set_look_pitch(pitch: float) -> void:
	_look_pitch = clampf(pitch, -1.2, 1.2)
	if _built and _head_pivot != null:
		_head_pivot.rotation.x = _look_pitch * 0.6


func is_first_person() -> bool:
	return _first_person


func is_crouched() -> bool:
	return _crouched


func is_alive() -> bool:
	return _alive


func is_flashlight_on() -> bool:
	return _flashlight_on


func get_visor_style() -> String:
	return visor_style


func get_flashlight_node() -> SpotLight3D:
	return _light


func get_nameplate_node() -> Label3D:
	return _nameplate


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_build_materials()
	_build_body()


func _build_materials() -> void:
	_suit_mat = _make_mat(suit_color, 0.62, 0.18)
	_suit_dark_mat = _make_mat(suit_color.darkened(0.32), 0.7, 0.22)
	_trim_mat = _make_mat(Color(0.075, 0.085, 0.105), 0.78, 0.35)
	_visor_mat = _make_mat(Color(0.05, 0.08, 0.1), 0.2, 0.1, VISOR_COLORS["standard"], 2.6)
	_lens_mat = _make_mat(Color(0.28, 0.26, 0.2), 0.3, 0.1, Color(1.0, 0.93, 0.74), 0.0)
	_radio_mat = _make_mat(Color(0.08, 0.16, 0.1), 0.4, 0.1, Color(0.25, 1.0, 0.45), 0.0)


func _build_body() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	# ---- Legs / boots / pelvis ----
	for side in [-1.0, 1.0]:
		var sx: float = side
		_add_capsule(_body, 0.085, 0.84, Vector3(sx * 0.115, 0.45, 0.0), _suit_dark_mat, "Leg%s" % ("L" if sx < 0.0 else "R"))
		_add_box(_body, Vector3(0.19, 0.11, 0.30), Vector3(sx * 0.115, 0.055, -0.04), _trim_mat, Vector3.ZERO, "Boot%s" % ("L" if sx < 0.0 else "R"))
		_add_box(_body, Vector3(0.13, 0.14, 0.05), Vector3(sx * 0.115, 0.51, -0.09), _trim_mat, Vector3.ZERO, "KneePad%s" % ("L" if sx < 0.0 else "R"))
	_add_box(_body, Vector3(0.37, 0.2, 0.25), Vector3(0.0, 0.93, 0.0), _trim_mat, Vector3.ZERO, "Pelvis")
	_add_box(_body, Vector3(0.41, 0.075, 0.28), Vector3(0.0, 1.03, 0.0), _trim_mat, Vector3.ZERO, "Belt")
	_add_box(_body, Vector3(0.09, 0.07, 0.04), Vector3(0.0, 1.03, -0.15), _lens_mat, Vector3.ZERO, "BeltBuckle")

	# ---- Torso / chest rig ----
	_add_box(_body, Vector3(0.46, 0.56, 0.27), Vector3(0.0, 1.33, 0.0), _suit_mat, Vector3.ZERO, "Torso")
	_add_box(_body, Vector3(0.31, 0.24, 0.05), Vector3(0.0, 1.39, -0.145), _trim_mat, Vector3.ZERO, "ChestRig")
	_add_box(_body, Vector3(0.08, 0.09, 0.05), Vector3(-0.105, 1.43, -0.15), _trim_mat, Vector3.ZERO, "ChestPouchL")
	_add_box(_body, Vector3(0.08, 0.09, 0.05), Vector3(0.105, 1.43, -0.15), _trim_mat, Vector3.ZERO, "ChestPouchR")
	_add_box(_body, Vector3(0.44, 0.06, 0.29), Vector3(0.0, 1.09, 0.0), _trim_mat, Vector3.ZERO, "WaistSeal")

	# ---- Shoulders / arms / gloves ----
	for side in [-1.0, 1.0]:
		var sx2: float = side
		var tag := "L" if sx2 < 0.0 else "R"
		_add_box(_body, Vector3(0.15, 0.13, 0.26), Vector3(sx2 * 0.295, 1.56, 0.0), _suit_dark_mat, Vector3.ZERO, "Shoulder%s" % tag)
		_add_capsule(_body, 0.07, 0.66, Vector3(sx2 * 0.335, 1.2, 0.0), _suit_mat, "Arm%s" % tag)
		_add_sphere(_body, 0.078, Vector3(sx2 * 0.335, 0.84, -0.02), _trim_mat, "Glove%s" % tag)
		_add_box(_body, Vector3(0.11, 0.05, 0.11), Vector3(sx2 * 0.335, 0.98, 0.0), _trim_mat, Vector3.ZERO, "Cuff%s" % tag)

	# ---- Backpack / antenna ----
	_add_box(_body, Vector3(0.35, 0.43, 0.19), Vector3(0.0, 1.34, 0.23), _trim_mat, Vector3.ZERO, "Backpack")
	_add_box(_body, Vector3(0.27, 0.13, 0.05), Vector3(0.0, 1.43, 0.335), _suit_dark_mat, Vector3.ZERO, "PackPanel")
	_add_box(_body, Vector3(0.3, 0.05, 0.05), Vector3(0.0, 1.19, 0.335), _lens_mat, Vector3.ZERO, "PackStrip")
	_add_cylinder(_body, 0.072, 0.3, Vector3(0.0, 1.59, 0.24), _suit_dark_mat, Vector3(0.0, 0.0, deg_to_rad(90.0)), "Bedroll")
	_add_cylinder(_body, 0.012, 0.38, Vector3(0.14, 1.7, 0.26), _trim_mat, Vector3.ZERO, "Antenna")

	# ---- Head pivot (helmet, visor, lamp, radio indicator follow look pitch) ----
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 1.62, 0.0)
	_body.add_child(_head_pivot)

	_add_cylinder(_head_pivot, 0.062, 0.12, Vector3(0.0, 0.03, 0.0), _trim_mat, Vector3.ZERO, "Neck")
	_add_sphere(_head_pivot, 0.168, Vector3(0.0, 0.17, 0.0), _suit_mat, "Helmet")
	_add_box(_head_pivot, Vector3(0.32, 0.045, 0.12), Vector3(0.0, 0.235, -0.105), _trim_mat, Vector3.ZERO, "HelmetBrow")
	_add_box(_head_pivot, Vector3(0.07, 0.6, 0.24), Vector3(0.0, 0.17, 0.01), _suit_dark_mat, Vector3.ZERO, "HelmetRidge")

	_visor_container = Node3D.new()
	_visor_container.name = "Visor"
	_visor_container.position = Vector3(0.0, 0.17, 0.0)
	_head_pivot.add_child(_visor_container)

	# Shoulder lamp housing + lens (front-right of the chest, facing -Z).
	_add_box(_head_pivot, Vector3(0.11, 0.09, 0.12), Vector3(0.2, -0.07, -0.11), _trim_mat, Vector3.ZERO, "LampHousing")
	_lens_mi = _add_sphere(_head_pivot, 0.042, Vector3(0.2, -0.07, -0.165), _lens_mat, "LampLens")
	_light = SpotLight3D.new()
	_light.name = "Flashlight"
	_light.position = Vector3(0.2, -0.05, -0.2)
	_light.spot_range = _flashlight_range
	_light.spot_angle = 28.0
	_light.spot_angle_attenuation = 0.65
	_light.spot_attenuation = 0.9
	_light.light_energy = 3.2
	_light.light_color = Color(1.0, 0.94, 0.8, 1.0)
	_light.shadow_enabled = false
	_light.visible = false
	_head_pivot.add_child(_light)

	# Radio handset on the left chest strap with an LED indicator.
	_add_box(_head_pivot, Vector3(0.075, 0.13, 0.055), Vector3(-0.165, -0.2, -0.14), _trim_mat, Vector3(0.0, 0.0, 0.08), "RadioBody")
	_radio_mi = _add_sphere(_head_pivot, 0.024, Vector3(-0.165, -0.155, -0.172), _radio_mat, "RadioLed")

	# ---- Nameplate (billboard, stays upright even when crouched) ----
	_nameplate = Label3D.new()
	_nameplate.name = "Nameplate"
	_nameplate.text = callsign
	_nameplate.font_size = 44
	_nameplate.pixel_size = 0.0042
	_nameplate.modulate = Color(0.88, 0.96, 1.0, 1.0)
	_nameplate.outline_size = 14
	_nameplate.outline_modulate = Color(0.02, 0.03, 0.05, 0.96)
	_nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_nameplate.shaded = false
	_nameplate.no_depth_test = false
	_nameplate.double_sided = true
	_nameplate.position = Vector3(0.0, NAME_HEIGHT, 0.0)
	add_child(_nameplate)


func _apply_all() -> void:
	if not _built:
		return
	_apply_suit()
	_apply_callsign()
	_apply_visor()
	_apply_pose()
	_apply_flashlight()
	_apply_radio()
	_apply_visibility()


func _apply_suit() -> void:
	if _suit_mat != null:
		_suit_mat.albedo_color = suit_color
	if _suit_dark_mat != null:
		_suit_dark_mat.albedo_color = suit_color.darkened(0.32)


func _apply_callsign() -> void:
	if _nameplate == null:
		return
	_nameplate.text = callsign
	_apply_visibility()


func _apply_visor() -> void:
	if _visor_container == null:
		return
	for child in _visor_container.get_children():
		# queue_free only (no remove_child): removing a MeshInstance3D from the tree
		# first trips a noisy null-mesh error in the headless dummy renderer.
		if child is Node3D:
			(child as Node3D).visible = false
		child.queue_free()
	var vc: Color = VISOR_COLORS.get(visor_style, VISOR_COLORS["standard"])
	_visor_mat = _make_mat(vc.darkened(0.6), 0.15, 0.2, vc, 2.8)
	match visor_style:
		"split":
			# Two-tone split visor: amber left half, cyan right half, thin dark seam.
			var left_col := Color(1.0, 0.6, 0.16, 1.0)
			var right_col := Color(0.2, 0.86, 1.0, 1.0)
			var left_mat := _make_mat(left_col.darkened(0.55), 0.15, 0.2, left_col, 2.9)
			var right_mat := _make_mat(right_col.darkened(0.55), 0.15, 0.2, right_col, 2.9)
			_add_box(_visor_container, Vector3(0.105, 0.08, 0.055), Vector3(-0.06, 0.0, -0.148), left_mat, Vector3.ZERO, "VisorHalfL")
			_add_box(_visor_container, Vector3(0.105, 0.08, 0.055), Vector3(0.06, 0.0, -0.148), right_mat, Vector3.ZERO, "VisorHalfR")
			_add_box(_visor_container, Vector3(0.018, 0.1, 0.05), Vector3(0.0, 0.0, -0.152), _trim_mat, Vector3.ZERO, "VisorSeam")
		"halo":
			# Slim visor with a glowing halo ring hovering above the helmet.
			_add_box(_visor_container, Vector3(0.2, 0.048, 0.055), Vector3(0.0, 0.0, -0.148), _visor_mat, Vector3.ZERO, "VisorSlim")
			_add_box(_visor_container, Vector3(0.06, 0.07, 0.05), Vector3(0.0, 0.0, -0.153), _visor_mat, Vector3.ZERO, "VisorNode")
			var torus := TorusMesh.new()
			torus.inner_radius = 0.155
			torus.outer_radius = 0.215
			torus.rings = 28
			torus.ring_segments = 10
			var mi := MeshInstance3D.new()
			mi.name = "HaloRing"
			mi.mesh = torus
			mi.material_override = _visor_mat
			mi.position = Vector3(0.0, 0.37, 0.02)
			mi.rotation = Vector3(deg_to_rad(90.0), 0.0, 0.0)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_visor_container.add_child(mi)
		"veteran":
			# Wide battle-worn visor with a heavy brow plate and a jagged scar notch.
			_add_box(_visor_container, Vector3(0.27, 0.06, 0.055), Vector3(0.0, 0.005, -0.146), _visor_mat, Vector3.ZERO, "VisorWide")
			_add_box(_visor_container, Vector3(0.3, 0.04, 0.075), Vector3(0.0, 0.085, -0.13), _trim_mat, Vector3.ZERO, "BrowPlate")
			var scar_mat := _make_mat(Color(0.16, 0.06, 0.05), 0.5, 0.3, Color(1.0, 0.3, 0.15), 1.4)
			_add_box(_visor_container, Vector3(0.022, 0.125, 0.06), Vector3(-0.078, 0.0, -0.149), scar_mat, Vector3(0.0, 0.0, deg_to_rad(14.0)), "ScarNotch")
			_add_box(_visor_container, Vector3(0.05, 0.03, 0.07), Vector3(0.118, -0.055, -0.12), _trim_mat, Vector3.ZERO, "CheekVent")
		_:
			# "standard": clean single-pane cyan visor.
			_add_box(_visor_container, Vector3(0.235, 0.075, 0.055), Vector3(0.0, 0.0, -0.148), _visor_mat, Vector3.ZERO, "VisorPane")
			_add_box(_visor_container, Vector3(0.27, 0.022, 0.065), Vector3(0.0, 0.055, -0.142), _trim_mat, Vector3.ZERO, "VisorFrame")


func _apply_pose() -> void:
	if _body == null:
		return
	_body.position.y = -CROUCH_DROP if _crouched else 0.0
	_body.rotation.x = deg_to_rad(-11.0) if _crouched else 0.0
	if _nameplate != null:
		_nameplate.position.y = (NAME_HEIGHT - CROUCH_DROP) if _crouched else NAME_HEIGHT
	if _head_pivot != null:
		_head_pivot.rotation.x = _look_pitch * 0.6


func _apply_flashlight() -> void:
	if _light != null:
		_light.spot_range = _flashlight_range
		_light.visible = _flashlight_on and _alive and not _first_person
	if _lens_mat != null:
		_lens_mat.emission_enabled = true
		_lens_mat.emission = Color(1.0, 0.93, 0.74)
		_lens_mat.emission_energy_multiplier = 3.2 if _flashlight_on else 0.0
		_lens_mat.albedo_color = Color(1.0, 0.93, 0.72) if _flashlight_on else Color(0.26, 0.24, 0.19)


func _apply_radio() -> void:
	if _radio_mat != null:
		_radio_mat.emission_enabled = true
		_radio_mat.emission = Color(0.25, 1.0, 0.45)
		_radio_mat.emission_energy_multiplier = 3.4 if _radio_on else 0.0
		_radio_mat.albedo_color = Color(0.25, 1.0, 0.45) if _radio_on else Color(0.07, 0.13, 0.09)


func _apply_visibility() -> void:
	var show_body: bool = _alive and not _first_person
	# Dead avatars hide the whole node; first-person only hides the body meshes.
	visible = _alive
	if _body != null:
		_body.visible = show_body
	if _nameplate != null:
		_nameplate.visible = show_body and callsign.strip_edges() != ""
	if _light != null:
		_light.visible = show_body and _flashlight_on


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _to_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String:
		var s: String = value
		if s != "" and Color.html_is_valid(s):
			return Color.html(s)
	return fallback


func _normalize_visor(style: String) -> String:
	var s := style.strip_edges().to_lower()
	if VISOR_STYLES.has(s):
		return s
	return "standard"


func _make_mat(color: Color, roughness: float, metallic: float, emission: Color = Color(0, 0, 0), energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, mi_name: String = "Box") -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _attach_mesh(parent, bm, pos, mat, rot, mi_name)


func _attach_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3, mi_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = mi_name
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _add_capsule(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, mi_name: String = "Capsule") -> MeshInstance3D:
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	cm.radial_segments = 12
	cm.rings = 4
	return _attach_mesh(parent, cm, pos, mat, Vector3.ZERO, mi_name)


func _add_sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, mi_name: String = "Sphere") -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 14
	sm.rings = 7
	return _attach_mesh(parent, sm, pos, mat, Vector3.ZERO, mi_name)


func _add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, mi_name: String = "Cylinder") -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	return _attach_mesh(parent, cm, pos, mat, rot, mi_name)
