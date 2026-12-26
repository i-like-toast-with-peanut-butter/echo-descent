class_name CoopConsole
extends Area3D
## Co-op sync console terminal (ROADMAP §5.10 / §5.11).
##
## Runtime-built terminal visual on collision layer 2. Configured with
## `console_id` (0 = Console A, 1 = Console B) before add_child. Interaction is
## forwarded to the level root (`console_interact(console_id, player)`), which
## owns the host-authoritative co-op sync rules.

const ACCENT_A := Color(0.25, 0.85, 1.0, 1.0)
const ACCENT_B := Color(1.0, 0.62, 0.22, 1.0)
const ACCENT_ONLINE := Color(0.35, 1.0, 0.55, 1.0)

var console_id: int = 0
var holder: Node = null
var online: bool = false

var _built: bool = false
var _t: float = 0.0
var _accent: Color = ACCENT_A
var _screen_mat: StandardMaterial3D = null
var _strip_mat: StandardMaterial3D = null
var _beacon_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
var _label: Label3D = null
var _hint_label: Label3D = null


func setup(p_console_id: int, p_holder: Node = null) -> void:
	console_id = clampi(p_console_id, 0, 1)
	holder = p_holder


func _ready() -> void:
	collision_layer = GameConfig.COLLISION_INTERACT
	collision_mask = 0
	monitoring = false
	monitorable = true
	input_ray_pickable = false
	add_to_group("interactables")
	add_to_group("coop_consoles")
	_accent = ACCENT_A if console_id == 0 else ACCENT_B
	_build_visuals()
	if online:
		_apply_online_visuals()


func _process(delta: float) -> void:
	if _built:
		_t += delta
		var wave: float = sin(_t * 2.8 + float(console_id) * 1.9)
		if _screen_mat != null:
			_screen_mat.emission_energy_multiplier = 1.9 + 0.4 * wave
		if _light != null:
			_light.light_energy = 0.55 + 0.18 * wave


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func get_console_letter() -> String:
	return "A" if console_id == 0 else "B"


func get_display_name() -> String:
	return "Console %s" % get_console_letter()


func get_interact_prompt(_player: Node = null) -> String:
	if online:
		return "Console %s — Online" % get_console_letter()
	return "Press E — Activate %s" % get_display_name()


func interact(player: Node = null) -> void:
	var root: Node = _find_level_root()
	if root != null and root.has_method("console_interact"):
		root.call("console_interact", console_id, player)
		return
	GameSession.post_notification("Console %s is not connected to a facility." % get_console_letter())


## Visual feedback for the synced/online state (set by the level when known).
func set_online(value: bool) -> void:
	online = value
	if _built:
		if online:
			_apply_online_visuals()
		else:
			_apply_offline_visuals()


func _find_level_root() -> Node:
	if holder != null and is_instance_valid(holder) and holder.has_method("console_interact"):
		return holder
	if has_node("/root/GameSession"):
		var root: Node = GameSession.current_scene_root
		if root != null and is_instance_valid(root) and root.has_method("console_interact"):
			return root
		if is_inside_tree():
			var g: Node = get_tree().get_first_node_in_group("facility_map")
			if g != null and g.has_method("console_interact"):
				return g
	return null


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


func _add_box(parent: Node3D, box_name: String, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = box_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _build_visuals() -> void:
	if _built:
		return
	_built = true

	var accent := _accent
	var accent_bright := accent.lightened(0.25)
	var mat_body := _make_mat(Color(0.11, 0.13, 0.16), 0.45, 0.6)
	var mat_dark := _make_mat(Color(0.055, 0.065, 0.085), 0.55, 0.45)
	var mat_trim := _make_mat(Color(0.28, 0.32, 0.37), 0.35, 0.7)
	_strip_mat = _make_mat(accent * 0.55, 0.3, 0.1, accent, 2.6)
	_screen_mat = _make_mat(accent * 0.3, 0.2, 0.0, accent_bright, 1.9)
	_beacon_mat = _make_mat(accent * 0.6, 0.3, 0.0, accent, 2.2)

	# Interact collider on layer 2.
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.3, 1.9, 1.0)
	var col := CollisionShape3D.new()
	col.name = "InteractShape"
	col.shape = shape
	col.position = Vector3(0.0, 0.95, 0.0)
	add_child(col)

	var root := Node3D.new()
	root.name = "Visuals"
	add_child(root)

	# Pedestal + base.
	_add_box(root, "BasePlate", Vector3(1.1, 0.1, 0.82), Vector3(0, 0.05, 0), mat_dark)
	_add_box(root, "Pedestal", Vector3(0.86, 0.86, 0.58), Vector3(0, 0.53, 0), mat_body)
	_add_box(root, "KickStrip", Vector3(0.8, 0.045, 0.03), Vector3(0, 0.17, -0.3), _strip_mat)
	_add_box(root, "GlowBarL", Vector3(0.04, 0.68, 0.04), Vector3(-0.46, 0.57, -0.24), _strip_mat)
	_add_box(root, "GlowBarR", Vector3(0.04, 0.68, 0.04), Vector3(0.46, 0.57, -0.24), _strip_mat)

	# Angled keyboard deck with two large sync pads (front = -Z).
	var deck_rot := Vector3(deg_to_rad(24.0), 0.0, 0.0)
	_add_box(root, "Deck", Vector3(0.96, 0.08, 0.46), Vector3(0, 0.99, -0.12), mat_trim, deck_rot)
	_add_box(root, "LeftPad", Vector3(0.3, 0.035, 0.3), Vector3(-0.22, 1.04, -0.15), _screen_mat, deck_rot)
	_add_box(root, "RightPad", Vector3(0.3, 0.035, 0.3), Vector3(0.22, 1.04, -0.15), _screen_mat, deck_rot)
	_add_box(root, "PadDivider", Vector3(0.04, 0.045, 0.32), Vector3(0.0, 1.048, -0.15), mat_dark, deck_rot)

	# Screen housing + emissive screen.
	var housing_rot := Vector3(deg_to_rad(14.0), 0.0, 0.0)
	_add_box(root, "ScreenHousing", Vector3(0.98, 0.68, 0.1), Vector3(0, 1.44, 0.1), mat_body, housing_rot)
	_add_box(root, "Screen", Vector3(0.84, 0.54, 0.03), Vector3(0, 1.44, 0.04), _screen_mat, housing_rot)
	# Two sync column glyphs on the screen (one lit for this console, one dim).
	var other_mat := _make_mat(Color(0.1, 0.12, 0.15), 0.4, 0.1, accent * 0.4, 0.3)
	_add_box(root, "SyncColumnSelf", Vector3(0.2, 0.36, 0.012), Vector3(-0.2 if console_id == 0 else 0.2, 1.44, 0.02), _screen_mat, housing_rot)
	_add_box(root, "SyncColumnOther", Vector3(0.2, 0.36, 0.012), Vector3(0.2 if console_id == 0 else -0.2, 1.44, 0.02), other_mat, housing_rot)
	_add_box(root, "ScreenHeader", Vector3(0.62, 0.05, 0.012), Vector3(0.0, 1.68, 0.03), mat_dark, housing_rot)
	_add_box(root, "ScreenFooter", Vector3(0.44, 0.05, 0.012), Vector3(-0.1, 1.2, 0.01), mat_dark, housing_rot)

	# Header trim + beacon dome.
	_add_box(root, "HeaderBar", Vector3(1.02, 0.09, 0.68), Vector3(0, 1.84, 0.03), mat_trim)
	_add_box(root, "HeaderGlow", Vector3(0.78, 0.035, 0.7), Vector3(0, 1.9, 0.03), _strip_mat)
	var dome := SphereMesh.new()
	dome.radius = 0.09
	dome.height = 0.18
	var dome_mi := MeshInstance3D.new()
	dome_mi.name = "BeaconDome"
	dome_mi.mesh = dome
	dome_mi.material_override = _beacon_mat
	dome_mi.position = Vector3(0, 1.98, -0.08)
	root.add_child(dome_mi)

	# Floating labels.
	_label = Label3D.new()
	_label.name = "ConsoleLabel"
	_label.text = get_display_name().to_upper()
	_label.font_size = 60
	_label.pixel_size = 0.0042
	_label.modulate = accent_bright.lightened(0.3)
	_label.outline_size = 16
	_label.outline_modulate = Color(0.02, 0.03, 0.05, 1.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.shaded = false
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector3(0, 2.48, 0)
	root.add_child(_label)

	_hint_label = Label3D.new()
	_hint_label.name = "HintLabel"
	_hint_label.text = "[ E ]  ACTIVATE SYNC"
	_hint_label.font_size = 30
	_hint_label.pixel_size = 0.0040
	_hint_label.modulate = Color(0.82, 0.88, 0.95, 0.92)
	_hint_label.outline_size = 10
	_hint_label.outline_modulate = Color(0.02, 0.03, 0.05, 1.0)
	_hint_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hint_label.no_depth_test = true
	_hint_label.shaded = false
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.position = Vector3(0, 2.22, 0)
	root.add_child(_hint_label)

	# Accent light.
	_light = OmniLight3D.new()
	_light.name = "AccentLight"
	_light.light_color = accent_bright
	_light.light_energy = 0.6
	_light.omni_range = 4.5
	_light.omni_attenuation = 1.3
	_light.shadow_enabled = false
	_light.position = Vector3(0, 2.0, -0.6)
	root.add_child(_light)


func _apply_online_visuals() -> void:
	var on_col := ACCENT_ONLINE
	_accent = on_col
	if _screen_mat != null:
		_screen_mat.albedo_color = on_col * 0.3
		_screen_mat.emission = on_col.lightened(0.2)
		_screen_mat.emission_energy_multiplier = 2.2
	if _strip_mat != null:
		_strip_mat.albedo_color = on_col * 0.55
		_strip_mat.emission = on_col
	if _beacon_mat != null:
		_beacon_mat.albedo_color = on_col * 0.6
		_beacon_mat.emission = on_col
	if _light != null:
		_light.light_color = on_col.lightened(0.25)
	if _label != null:
		_label.text = "%s  ONLINE" % get_display_name().to_upper()
		_label.modulate = on_col.lightened(0.35)
	if _hint_label != null:
		_hint_label.text = "SYNC COMPLETE"


func _apply_offline_visuals() -> void:
	_accent = ACCENT_A if console_id == 0 else ACCENT_B
	var accent_bright := _accent.lightened(0.25)
	if _screen_mat != null:
		_screen_mat.albedo_color = _accent * 0.3
		_screen_mat.emission = accent_bright
		_screen_mat.emission_energy_multiplier = 1.9
	if _strip_mat != null:
		_strip_mat.albedo_color = _accent * 0.55
		_strip_mat.emission = _accent
	if _beacon_mat != null:
		_beacon_mat.albedo_color = _accent * 0.6
		_beacon_mat.emission = _accent
	if _light != null:
		_light.light_color = accent_bright
	if _label != null:
		_label.text = get_display_name().to_upper()
		_label.modulate = accent_bright.lightened(0.3)
	if _hint_label != null:
		_hint_label.text = "[ E ]  ACTIVATE SYNC"
