class_name HubTerminal
extends Area3D
## Generic interactable terminal used in the Surface Hub and the Airlock (ROADMAP §5.11).
##
## Derelict-bunker look: art-pack GLB models (`terminal_hub`, `terminal_vending` or an
## `override_panel` on a steel post) with per-instance muted CRT screen tints and a weak
## local accent glow. Falls back to the runtime primitive kiosk when the art pack is missing.
## Front of the kiosk faces local -Z (so `Basis.looking_at(center - pos, UP)` faces the room).
##
## Physics: besides the layer-2 `InteractShape` Area3D (generous prompt volume), a solid
## `StaticBody3D` child (`SolidBody` / `SolidShape`) sits on layer bits world|interact (3) with
## mask 0 and a box matching the visible kiosk / override-post footprint (never the floor marker).
## It blocks player/enemy movement while the interaction ray resolves a solid hit up one parent
## to this HubTerminal (`PlayerController._resolve_interactable`), keeping prompts/E working.

const DEFAULT_ACCENT := Color(0.88, 0.58, 0.24, 1.0)   # dying amber CRT
const ART_LIB_PATH := "res://scripts/art/asset_library.gd"
const ART_MATS_PATH := "res://scripts/art/material_library.gd"
const INTERACT_SOLID := preload("res://scripts/level/interact_solid.gd")

static var _art_lib: Script = null
static var _art_mats: Script = null
static var _art_checked: bool = false

var terminal_type: String = ""
var display_name: String = "Terminal"
var accent_color: Color = DEFAULT_ACCENT

var _screen_mat: StandardMaterial3D = null
var _strip_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
var _name_label: Label3D = null
var _hint_label: Label3D = null
var _art_node: Node3D = null
var _solid_body: StaticBody3D = null
var _solid_shape: CollisionShape3D = null
var _pulse: float = 0.0
var _phase: float = 0.0
var _built: bool = false
## Optional scene LevelAudio helper (hub / airlock) so local console press cues are counted there.
var audio_helper: Variant = null
var press_count: int = 0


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
	# Deterministic per-terminal pulse phase (by terminal type) so neighbouring consoles breathe
	# out of sync; resets when the scene is rebuilt.
	_phase = float(absi(hash(terminal_type)) % 628) * 0.01
	_build_visuals()
	set_process(true)


func _process(delta: float) -> void:
	_pulse += delta
	var wave: float = sin(_pulse * 2.1 + _phase)
	if _screen_mat != null:
		# Dim CRT screen: slow phosphor breathing + faint faster scan shimmer (bounded 0.73..1.17).
		var scan: float = sin(_pulse * 7.3 + _phase * 1.7)
		_screen_mat.emission_energy_multiplier = 0.95 + 0.18 * wave + 0.04 * scan
	if _strip_mat != null:
		_strip_mat.emission_energy_multiplier = 0.85 + 0.25 * wave
	if _light != null:
		_light.light_energy = 0.64 + 0.08 * wave


func interact(player: Node = null) -> void:
	# Subtle local console press cue once per interact (UI still owns its own modal chirp).
	_play_press_cue()
	GameSession.request_terminal(terminal_type, player)


func _play_press_cue() -> void:
	press_count += 1
	if audio_helper != null and is_instance_valid(audio_helper) and audio_helper.has_method("play_cue"):
		if audio_helper.has_method("is_shutdown") and bool(audio_helper.call("is_shutdown")):
			return
		audio_helper.call("play_cue", "console_press", -8.0)
		return
	ArtAudio.play_one_shot(self, "console_press", -8.0)


func get_interact_prompt(_player: Node = null) -> String:
	return "Press E — %s" % display_name


func get_terminal_type() -> String:
	return terminal_type


## Solid world-collision body (StaticBody3D, layer world|interact = 3, mask 0) that blocks players
## and enemies walking through the kiosk. Child of this Area3D so an interaction ray hitting it
## resolves up one parent to this HubTerminal.
func get_solid_body() -> StaticBody3D:
	return _solid_body


## CollisionShape3D (BoxShape3D, size/centre from InteractSolid spec) inside `SolidBody`.
func get_solid_collider() -> CollisionShape3D:
	return _solid_shape


# ---------------------------------------------------------------------------
# Runtime visuals
# ---------------------------------------------------------------------------

static func _ensure_art() -> void:
	if _art_checked:
		return
	_art_checked = true
	_art_lib = _load_script(ART_LIB_PATH)
	_art_mats = _load_script(ART_MATS_PATH)


static func _load_script(path: String) -> Script:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	return res as Script if res is Script else null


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
	parent.add_child(mi)
	return mi


func _box_mesh(size: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = size
	return bm


func _mat_base_name(mat: Material) -> String:
	if mat == null:
		return ""
	var n: String = mat.resource_name
	if n == "":
		return ""
	return n.split(".")[0]


## Per-instance emissive replacement for a named GLB material (keeps shared imports untouched).
func _replace_model_mat(root: Node, mat_name: String, replacement: Material) -> int:
	if root == null or replacement == null:
		return 0
	var touched := 0
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(i)
				if mat != null and _mat_base_name(mat) == mat_name:
					mi.set_surface_override_material(i, replacement)
					touched += 1
	for c in root.get_children():
		touched += _replace_model_mat(c, mat_name, replacement)
	return touched


func _model_id_for_type() -> String:
	return INTERACT_SOLID.hub_terminal_model_id(terminal_type)


func _build_visuals() -> void:
	if _built:
		return
	_built = true
	_phase = float(absi(hash(terminal_type)) % 17) * 0.37
	_ensure_art()

	var accent := accent_color
	var accent_bright := accent.lightened(0.12)
	# Muted CRT screen tint (per-instance override): dim glowing phosphor, dark glass body.
	_screen_mat = _make_mat(accent.darkened(0.80), 0.25, 0.0, accent, 1.0)
	_strip_mat = _make_mat(accent.darkened(0.78), 0.4, 0.1, accent, 0.9)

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

	# --- Solid world collision: players / enemies can no longer walk through terminals. Layer
	# bits world|interact (1 + 2 = 3), mask 0; box fits the visible kiosk / override post (not the
	# generous layer-2 InteractShape and not the floor marker strip). Child of this Area3D so a
	# ray hit on SolidBody resolves up one parent to this terminal (prompt + E keep working).
	var solid_spec: Dictionary = INTERACT_SOLID.hub_terminal_spec(terminal_type)
	_solid_body = INTERACT_SOLID.build_solid_body(self, solid_spec["size"] as Vector3, solid_spec["center"] as Vector3)
	_solid_shape = _solid_body.get_node_or_null("SolidShape") as CollisionShape3D

	# --- Art-pack kiosk (fallback: primitive console) ---
	var model_id := _model_id_for_type()
	var art: Node3D = null
	if _art_lib != null:
		var inst: Variant = _art_lib.call("model", model_id)
		if inst is Node3D:
			art = inst as Node3D
		elif inst is Node:
			(inst as Node).free()
	if art != null:
		_art_node = art
		art.name = "ArtTerminal"
		if model_id == "override_panel":
			# Wall-style override panel mounted on a rusted steel post so it reads as a pedestal console.
			_build_override_post(visual_root)
			art.position = Vector3(0.0, 1.34, 0.16)
			visual_root.add_child(art)
			_replace_model_mat(art, "Screen", _screen_mat)
			# Kill the bright white lamp material on the panel; keep the muted amber LED only.
			_replace_model_mat(art, "E_White", _strip_mat)
		else:
			art.position = Vector3.ZERO
			art.scale = Vector3.ONE * 1.04
			visual_root.add_child(art)
			_replace_model_mat(art, "Screen", _screen_mat)
			if model_id == "terminal_vending":
				_replace_model_mat(art, "E_White", _strip_mat)
		# Faint floor marker strip in front of the kiosk (helps find terminals in the dark).
		_add_mesh(visual_root, _box_mesh(Vector3(0.86, 0.035, 0.04)), Vector3(0, 0.018, -0.62), _strip_mat, Vector3.ZERO, "FloorMarker")
		# Base plate under the kiosk.
		_add_mesh(visual_root, _box_mesh(Vector3(1.12, 0.08, 0.86)), Vector3(0, 0.04, 0), _make_mat(Color(0.07, 0.074, 0.07), 0.62, 0.45), Vector3.ZERO, "BasePlate")
	else:
		_build_primitive_console(visual_root, accent, accent_bright)

	# --- Floating name label + interact hint ---
	_name_label = Label3D.new()
	_name_label.name = "NameLabel"
	_name_label.text = display_name.to_upper()
	_name_label.font_size = 56
	_name_label.pixel_size = 0.0040
	_name_label.modulate = accent_bright.lerp(Color(0.86, 0.82, 0.72, 1.0), 0.45)
	_name_label.outline_size = 18
	_name_label.outline_modulate = Color(0.02, 0.024, 0.022, 1.0)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = true
	_name_label.shaded = false
	_name_label.position = Vector3(0, 2.34, 0)
	visual_root.add_child(_name_label)

	_hint_label = Label3D.new()
	_hint_label.name = "HintLabel"
	_hint_label.text = "[ E ]  INTERACT"
	_hint_label.font_size = 28
	_hint_label.pixel_size = 0.0038
	_hint_label.modulate = Color(0.66, 0.68, 0.6, 0.92)
	_hint_label.outline_size = 10
	_hint_label.outline_modulate = Color(0.02, 0.024, 0.022, 1.0)
	_hint_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hint_label.no_depth_test = true
	_hint_label.shaded = false
	_hint_label.position = Vector3(0, 2.11, 0)
	visual_root.add_child(_hint_label)

	# --- Weak local accent glow so the terminal is findable in the dark ---
	_light = OmniLight3D.new()
	_light.name = "AccentLight"
	_light.light_color = accent_bright
	_light.light_energy = 0.66
	_light.omni_range = 4.2
	_light.omni_attenuation = 1.7
	_light.shadow_enabled = false
	_light.position = Vector3(0, 1.95, -0.55)
	visual_root.add_child(_light)


func _build_override_post(visual_root: Node3D) -> void:
	var mat_dark := _make_mat(Color(0.07, 0.076, 0.072), 0.6, 0.5)
	var mat_steel := _make_mat(Color(0.19, 0.2, 0.19), 0.52, 0.6)
	_add_mesh(visual_root, _box_mesh(Vector3(0.46, 0.06, 0.42)), Vector3(0, 0.03, 0.12), mat_dark, Vector3.ZERO, "PostBase")
	_add_mesh(visual_root, _box_mesh(Vector3(0.14, 1.42, 0.14)), Vector3(0, 0.74, 0.16), mat_steel, Vector3.ZERO, "Post")
	_add_mesh(visual_root, _box_mesh(Vector3(0.62, 0.08, 0.34)), Vector3(0, 1.86, 0.14), mat_dark, Vector3.ZERO, "PanelHood")
	_add_mesh(visual_root, _box_mesh(Vector3(0.06, 0.26, 0.06)), Vector3(0, 2.02, 0.14), _strip_mat, Vector3.ZERO, "Beacon")


func _build_primitive_console(visual_root: Node3D, accent: Color, accent_bright: Color) -> void:
	# Fallback primitives (used only when the art pack GLBs are unavailable).
	var mat_body := _make_mat(Color(0.1, 0.105, 0.1), 0.62, 0.45)
	var mat_dark := _make_mat(Color(0.05, 0.052, 0.05), 0.7, 0.35)
	var mat_trim := _make_mat(Color(0.2, 0.21, 0.2), 0.5, 0.6)
	_add_mesh(visual_root, _box_mesh(Vector3(1.2, 0.1, 0.86)), Vector3(0, 0.05, 0), mat_dark, Vector3.ZERO, "BasePlate")
	_add_mesh(visual_root, _box_mesh(Vector3(0.94, 0.88, 0.62)), Vector3(0, 0.54, 0), mat_body, Vector3.ZERO, "Pedestal")
	_add_mesh(visual_root, _box_mesh(Vector3(0.86, 0.045, 0.03)), Vector3(0, 0.16, -0.325), _strip_mat, Vector3.ZERO, "KickStrip")
	_add_mesh(visual_root, _box_mesh(Vector3(0.04, 0.72, 0.04)), Vector3(-0.51, 0.58, -0.27), _strip_mat, Vector3.ZERO, "GlowBarL")
	_add_mesh(visual_root, _box_mesh(Vector3(0.04, 0.72, 0.04)), Vector3(0.51, 0.58, -0.27), _strip_mat, Vector3.ZERO, "GlowBarR")
	_add_mesh(visual_root, _box_mesh(Vector3(1.04, 0.08, 0.5)), Vector3(0, 1.0, -0.12), mat_trim, Vector3(deg_to_rad(24.0), 0, 0), "Deck")
	var housing_rot := Vector3(deg_to_rad(15.0), 0, 0)
	_add_mesh(visual_root, _box_mesh(Vector3(1.12, 0.76, 0.1)), Vector3(0, 1.47, 0.1), mat_body, housing_rot, "ScreenHousing")
	_add_mesh(visual_root, _box_mesh(Vector3(0.98, 0.62, 0.03)), Vector3(0, 1.47, 0.035), _screen_mat, housing_rot, "Screen")
	_add_mesh(visual_root, _box_mesh(Vector3(0.78, 0.05, 0.012)), Vector3(0, 1.63, 0.005), mat_dark, housing_rot, "UiBlock1")
	_add_mesh(visual_root, _box_mesh(Vector3(0.52, 0.05, 0.012)), Vector3(-0.12, 1.52, -0.005), mat_dark, housing_rot, "UiBlock2")
	_add_mesh(visual_root, _box_mesh(Vector3(0.66, 0.05, 0.012)), Vector3(-0.05, 1.41, -0.015), mat_dark, housing_rot, "UiBlock3")
	_add_mesh(visual_root, _box_mesh(Vector3(1.16, 0.1, 0.74)), Vector3(0, 1.9, 0.02), mat_trim, Vector3.ZERO, "HeaderBar")
	_add_mesh(visual_root, _box_mesh(Vector3(0.9, 0.035, 0.76)), Vector3(0, 1.955, 0.02), _strip_mat, Vector3.ZERO, "HeaderGlow")
	_add_mesh(visual_root, _box_mesh(Vector3(0.86, 0.035, 0.04)), Vector3(0, 0.018, -0.62), _strip_mat, Vector3.ZERO, "FloorMarker")
	# Keep the accent parameter referenced for clarity of intent (tint comes from _screen_mat/_strip_mat).
	if accent.a < 0.0:
		_screen_mat.emission = accent_bright
