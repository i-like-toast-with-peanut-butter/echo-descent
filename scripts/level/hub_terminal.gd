class_name HubTerminal
extends Area3D
## Generic interactable terminal used in the Surface Hub, the Airlock and anywhere a
## "press E to request a terminal UI" style interaction is needed (ROADMAP §5.11).
##
## Built entirely at runtime from primitive meshes + emissive materials + Label3D + light.
## Front of the console faces local -Z (so `Basis.looking_at(center - pos, UP)` faces the room).

const DEFAULT_ACCENT := Color(0.25, 0.85, 1.0, 1.0)

var terminal_type: String = ""
var display_name: String = "Terminal"
var accent_color: Color = DEFAULT_ACCENT

var _screen_mat: StandardMaterial3D = null
var _strip_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
var _name_label: Label3D = null
var _pulse: float = 0.0
var _phase: float = 0.0
var _built: bool = false


func setup(p_terminal_type: String, p_display_name: String, p_accent_color: Color = DEFAULT_ACCENT) -> void:
	terminal_type = p_terminal_type
	display_name = p_display_name
	accent_color = p_accent_color


func _ready() -> void:
	collision_layer = GameConfig.COLLISION_INTERACT
	collision_mask = 0
	monitoring = false
	monitorable = true
	input_ray_pickable = false
	add_to_group("interactables")
	_build_visuals()
	set_process(true)


func _process(delta: float) -> void:
	_pulse += delta
	var wave: float = sin(_pulse * 2.1 + _phase)
	if _screen_mat != null:
		_screen_mat.emission_energy_multiplier = 2.0 + 0.45 * wave
	if _light != null:
		_light.light_energy = 1.45 + 0.22 * wave


func interact(player: Node = null) -> void:
	GameSession.request_terminal(terminal_type, player)


func get_interact_prompt(_player: Node = null) -> String:
	return "Press E — %s" % display_name


func get_terminal_type() -> String:
	return terminal_type


# ---------------------------------------------------------------------------
# Runtime visuals
# ---------------------------------------------------------------------------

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


func _add_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, mesh_name: String = "Mesh") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _box_mesh(size: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = size
	return bm


func _build_visuals() -> void:
	if _built:
		return
	_built = true
	_phase = float(absi(hash(terminal_type)) % 17) * 0.37

	var accent := accent_color
	var accent_bright := accent.lightened(0.25)
	var mat_body := _make_mat(Color(0.12, 0.14, 0.17), 0.42, 0.6)
	var mat_dark := _make_mat(Color(0.06, 0.07, 0.09), 0.55, 0.45)
	var mat_trim := _make_mat(Color(0.30, 0.34, 0.39), 0.35, 0.7)
	var mat_key := _make_mat(Color(0.16, 0.18, 0.21), 0.7, 0.1)
	_strip_mat = _make_mat(accent * 0.55, 0.3, 0.1, accent, 2.6)
	_screen_mat = _make_mat(accent * 0.35, 0.2, 0.0, accent_bright, 2.0)

	var visual_root := Node3D.new()
	visual_root.name = "Visuals"
	add_child(visual_root)

	# --- Interact collider (generous box so the 2.8 m raycast lands easily) ---
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.5, 2.0, 1.1)
	var col := CollisionShape3D.new()
	col.name = "InteractShape"
	col.shape = shape
	col.position = Vector3(0.0, 1.0, 0.0)
	add_child(col)

	# --- Base plate + pedestal ---
	_add_mesh(visual_root, _box_mesh(Vector3(1.2, 0.1, 0.86)), Vector3(0, 0.05, 0), mat_dark, Vector3.ZERO, "BasePlate")
	_add_mesh(visual_root, _box_mesh(Vector3(0.94, 0.88, 0.62)), Vector3(0, 0.54, 0), mat_body, Vector3.ZERO, "Pedestal")
	# Front kick strip + corner glow bars (front = -Z).
	_add_mesh(visual_root, _box_mesh(Vector3(0.86, 0.045, 0.03)), Vector3(0, 0.16, -0.325), _strip_mat, Vector3.ZERO, "KickStrip")
	_add_mesh(visual_root, _box_mesh(Vector3(0.04, 0.72, 0.04)), Vector3(-0.51, 0.58, -0.27), _strip_mat, Vector3.ZERO, "GlowBarL")
	_add_mesh(visual_root, _box_mesh(Vector3(0.04, 0.72, 0.04)), Vector3(0.51, 0.58, -0.27), _strip_mat, Vector3.ZERO, "GlowBarR")

	# Processing slots on the pedestal front.
	for i in 3:
		_add_mesh(visual_root, _box_mesh(Vector3(0.5, 0.035, 0.03)), Vector3(0, 0.36 + float(i) * 0.11, -0.325), mat_key, Vector3.ZERO, "Vent%d" % i)

	# --- Keyboard deck (slanted toward the player) ---
	_add_mesh(visual_root, _box_mesh(Vector3(1.04, 0.08, 0.5)), Vector3(0, 1.0, -0.12), mat_trim, Vector3(deg_to_rad(24.0), 0, 0), "Deck")
	_add_mesh(visual_root, _box_mesh(Vector3(0.86, 0.03, 0.32)), Vector3(0, 1.045, -0.15), mat_key, Vector3(deg_to_rad(24.0), 0, 0), "KeyPad")
	_add_mesh(visual_root, _box_mesh(Vector3(0.5, 0.025, 0.05)), Vector3(0, 1.072, -0.21), _strip_mat, Vector3(deg_to_rad(24.0), 0, 0), "KeyGlow")

	# --- Screen housing + emissive screen (leaning back so it reads from the room) ---
	var housing_rot := Vector3(deg_to_rad(15.0), 0, 0)
	_add_mesh(visual_root, _box_mesh(Vector3(1.12, 0.76, 0.1)), Vector3(0, 1.47, 0.1), mat_body, housing_rot, "ScreenHousing")
	_add_mesh(visual_root, _box_mesh(Vector3(0.98, 0.62, 0.03)), Vector3(0, 1.47, 0.035), _screen_mat, housing_rot, "Screen")
	# Dark scan-lines / UI blocks on the screen for a "live console" look.
	_add_mesh(visual_root, _box_mesh(Vector3(0.78, 0.05, 0.012)), Vector3(0, 1.63, 0.005), mat_dark, housing_rot, "UiBlock1")
	_add_mesh(visual_root, _box_mesh(Vector3(0.52, 0.05, 0.012)), Vector3(-0.12, 1.52, -0.005), mat_dark, housing_rot, "UiBlock2")
	_add_mesh(visual_root, _box_mesh(Vector3(0.66, 0.05, 0.012)), Vector3(-0.05, 1.41, -0.015), mat_dark, housing_rot, "UiBlock3")
	_add_mesh(visual_root, _box_mesh(Vector3(0.3, 0.05, 0.012)), Vector3(-0.23, 1.31, -0.025), mat_dark, housing_rot, "UiBlock4")

	# Header bar with accent trim.
	_add_mesh(visual_root, _box_mesh(Vector3(1.16, 0.1, 0.74)), Vector3(0, 1.9, 0.02), mat_trim, Vector3.ZERO, "HeaderBar")
	_add_mesh(visual_root, _box_mesh(Vector3(0.9, 0.035, 0.76)), Vector3(0, 1.955, 0.02), _strip_mat, Vector3.ZERO, "HeaderGlow")

	# Shoulder fins.
	_add_mesh(visual_root, _box_mesh(Vector3(0.08, 0.42, 0.5)), Vector3(-0.6, 1.55, 0.06), mat_trim, Vector3.ZERO, "FinL")
	_add_mesh(visual_root, _box_mesh(Vector3(0.08, 0.42, 0.5)), Vector3(0.6, 1.55, 0.06), mat_trim, Vector3.ZERO, "FinR")

	# --- Floating name label above the terminal ---
	_name_label = Label3D.new()
	_name_label.name = "NameLabel"
	_name_label.text = display_name.to_upper()
	_name_label.font_size = 64
	_name_label.pixel_size = 0.0042
	_name_label.modulate = accent_bright.lightened(0.35)
	_name_label.outline_size = 18
	_name_label.outline_modulate = Color(0.02, 0.03, 0.05, 1.0)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = true
	_name_label.shaded = false
	_name_label.position = Vector3(0, 2.42, 0)
	visual_root.add_child(_name_label)

	var hint := Label3D.new()
	hint.name = "HintLabel"
	hint.text = "[ E ]  INTERACT"
	hint.font_size = 30
	hint.pixel_size = 0.0042
	hint.modulate = Color(0.78, 0.86, 0.95, 0.92)
	hint.outline_size = 10
	hint.outline_modulate = Color(0.02, 0.03, 0.05, 1.0)
	hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hint.no_depth_test = true
	hint.shaded = false
	hint.position = Vector3(0, 2.16, 0)
	visual_root.add_child(hint)

	# --- Colored accent light so each terminal glows in the room ---
	_light = OmniLight3D.new()
	_light.name = "AccentLight"
	_light.light_color = accent_bright
	_light.light_energy = 1.5
	_light.omni_range = 6.0
	_light.omni_attenuation = 1.2
	_light.shadow_enabled = false
	_light.position = Vector3(0, 2.3, -0.6)
	visual_root.add_child(_light)
