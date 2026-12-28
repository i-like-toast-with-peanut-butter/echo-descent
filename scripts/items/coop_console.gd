class_name CoopConsole
extends Area3D
## Co-op sync console terminal (ROADMAP §5.10 / §5.11).
##
## Runtime-built terminal visual on collision layer 2. Configured with
## `console_id` (0 = Console A, 1 = Console B) before add_child. Interaction is
## forwarded to the level root (`console_interact(console_id, player)`), which
## owns the host-authoritative co-op sync rules.
##
## Visual: the Blender art-pack `console_coop` GLB (1.10 x 1.49 x 0.86 m, origin at floor centre,
## front = -Z) under `Visuals`, with per-instance emissive overrides for the two sync pads
## (`E_Cyan` / `E_Amber`), the `Screen`, the `E_Teal` sync orb and the `E_White` beacon: dim while
## offline, brighter when online. Falls back to the primitive pedestal when the art pack (or the
## model) is unavailable. Collider, accent light, prompt text and holder wiring are identical on
## both paths. No world-space floating labels / tags are built: console state is read from the
## emissive visuals and the HUD prompt (`get_interact_prompt`).
##
## Physics: the console is an interactable `Area3D` on layer 2 (`InteractShape`, generous
## 1.3 x 1.9 x 1.0 volume for easy prompts) PLUS a solid `StaticBody3D` child (`SolidBody` /
## `SolidShape`) on layer bits world|interact (3) with mask 0. The box matches the visible console
## footprint (GLB bounds x -0.56..0.597, y 0..1.479, z -0.512..0.362 -> box 1.10 x 1.48 x 0.86 m,
## centre (0.02, 0.74, -0.075) resting on the floor) so players / enemies cannot walk or stand
## inside the terminal. Because the body also carries the INTERACT bit, the player's first-person
## interaction ray (world|interact, areas+bodies) resolves a hit on `SolidBody` to this console
## through its parent (`PlayerController._resolve_interactable` climbs one parent).

const ACCENT_A := Color(0.25, 0.85, 1.0, 1.0)
const ACCENT_B := Color(1.0, 0.62, 0.22, 1.0)
const ACCENT_ONLINE := Color(0.35, 1.0, 0.55, 1.0)
# Solid world collision box (players / enemies): matched to the console_coop GLB footprint
# (manifest bounds x -0.56..0.597, y 0..1.479, z -0.512..0.362; slightly inset), resting on the
# floor at y = 0. Never include the generous 1.3 x 1.9 x 1.0 layer-2 interaction volume here.
const SOLID_SIZE := Vector3(1.10, 1.48, 0.86)
const SOLID_CENTER := Vector3(0.02, 0.74, -0.075)

# ---- Art-pack model (fails soft: no art library / model -> primitive pedestal) -------------------
const ART_ID := "console_coop"
const ART_LIBRARY_PATH := "res://scripts/art/asset_library.gd"
const ART_MATERIALS_PATH := "res://scripts/art/material_library.gd"
# Emissive energies applied to the GLB materials through per-instance overrides only.
const ART_PAD_OFFLINE := 0.5        # sync pads idle (pad A = E_Cyan, pad B = E_Amber)
const ART_PAD_ONLINE := 1.4         # sync pads synced (both ACCENT_ONLINE)
const ART_SCREEN_OFFLINE := 0.55    # screen idle
const ART_SCREEN_ONLINE := 1.42     # screen synced
const ART_ORB_OFFLINE := 0.5        # sync orb (E_Teal) idle
const ART_ORB_ONLINE := 1.3         # sync orb synced
const ART_BEACON_OFFLINE := 0.5     # top beacon (E_White) idle
const ART_BEACON_ONLINE := 1.25     # top beacon synced
const ART_SCREEN_PULSE := 0.05      # keeps the pulse inside 0.4-0.6 (offline) / 1.2-1.6 (online)
# Subtle accent A/B light (same on the art and primitive paths).
const ACCENT_LIGHT_BASE := 0.42
const ACCENT_LIGHT_WAVE := 0.06
const ACCENT_LIGHT_RANGE := 3.4

static var _art_lib_checked: bool = false
static var _art_lib_cache: Script = null
static var _art_mats_checked: bool = false
static var _art_mats_cache: Script = null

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
## (Removed) floating ConsoleLabel / HintLabel tags. Kept as always-null legacy fields so any
## external caller reading `get("_label")` / `get("_hint_label")` stays null-safe.
var _label: Label3D = null
var _hint_label: Label3D = null
# Art path (all null on the primitive fallback). The five material refs are THIS console's own
# duplicated/override materials installed by ArtMaterials.restyle(..., shared = false).
var _art_root: Node3D = null
var _art_pad_a_mat: StandardMaterial3D = null
var _art_pad_b_mat: StandardMaterial3D = null
var _art_screen_mat: StandardMaterial3D = null
var _art_orb_mat: StandardMaterial3D = null
var _art_beacon_mat: StandardMaterial3D = null
var _art_screen_base: float = ART_SCREEN_OFFLINE
var _solid_body: StaticBody3D = null
var _solid_shape: CollisionShape3D = null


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
		if _art_screen_mat != null:
			_art_screen_mat.emission_energy_multiplier = _art_screen_base + ART_SCREEN_PULSE * wave
		if _light != null:
			_light.light_energy = ACCENT_LIGHT_BASE + ACCENT_LIGHT_WAVE * wave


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


## True when the Blender `console_coop` GLB drives the visuals (false = primitive pedestal fallback).
func is_using_art_model() -> bool:
	return _art_root != null and is_instance_valid(_art_root)


## The instantiated `console_coop` GLB root (child of `Visuals`), or null on the primitive fallback.
func get_art_root() -> Node3D:
	return _art_root


## This console's per-instance emissive override materials (all null on the primitive fallback).
func get_art_emissive_materials() -> Dictionary:
	return {
		"pad_a": _art_pad_a_mat,
		"pad_b": _art_pad_b_mat,
		"screen": _art_screen_mat,
		"orb": _art_orb_mat,
		"beacon": _art_beacon_mat,
	}


## Solid world-collision body (StaticBody3D, collision_layer = world|interact = 3, mask 0) that
## blocks players / enemies walking through the console. Child of this console Area3D, so an
## interaction ray hitting it still resolves to this CoopConsole via its parent.
func get_solid_body() -> StaticBody3D:
	return _solid_body


## CollisionShape3D (BoxShape3D, SOLID_SIZE at SOLID_CENTER) inside `SolidBody`.
func get_solid_collider() -> CollisionShape3D:
	return _solid_shape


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
# Art pack script lookup (dynamic, cached, fails soft)
# ---------------------------------------------------------------------------

static func _art_lib() -> Script:
	if not _art_lib_checked:
		_art_lib_checked = true
		if ResourceLoader.exists(ART_LIBRARY_PATH):
			var res: Resource = load(ART_LIBRARY_PATH)
			if res is Script:
				_art_lib_cache = res as Script
	return _art_lib_cache


static func _art_mats() -> Script:
	if not _art_mats_checked:
		_art_mats_checked = true
		if ResourceLoader.exists(ART_MATERIALS_PATH):
			var res: Resource = load(ART_MATERIALS_PATH)
			if res is Script:
				_art_mats_cache = res as Script
	return _art_mats_cache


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

	# Interact collider on layer 2 (unchanged by the art swap).
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.3, 1.9, 1.0)
	var col := CollisionShape3D.new()
	col.name = "InteractShape"
	col.shape = shape
	col.position = Vector3(0.0, 0.95, 0.0)
	add_child(col)

	# Solid world collision (players / enemies cannot walk or stand inside the terminal). Layer
	# bits world|interact (1 + 2 = 3): blocks CharacterBody3D movement (mask world|door) and stays
	# pickable by the first-person interaction ray, which resolves a hit on SolidBody to this
	# console through its parent. Mask 0 (static obstacle, never scans).
	var solid_shape := BoxShape3D.new()
	solid_shape.size = SOLID_SIZE
	_solid_shape = CollisionShape3D.new()
	_solid_shape.name = "SolidShape"
	_solid_shape.shape = solid_shape
	_solid_shape.position = SOLID_CENTER
	_solid_body = StaticBody3D.new()
	_solid_body.name = "SolidBody"
	_solid_body.collision_layer = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT
	_solid_body.collision_mask = 0
	_solid_body.add_child(_solid_shape)
	add_child(_solid_body)

	var root := Node3D.new()
	root.name = "Visuals"
	add_child(root)

	# Preferred visual: Blender art-pack `console_coop` GLB. The old primitive pedestal is only
	# built when the art pack / model is unavailable.
	_art_root = _create_art_visual()
	if _art_root != null:
		root.add_child(_art_root)
		_setup_art_materials()
	else:
		_build_primitive_visuals(root)

	# No floating labels / tags: the terminal is just its 3D visuals + accent light; state shows
	# through the emissive pads / screen / orb / beacon and the HUD prompt ("Press E — Activate
	# Console A/B" / "Console A/B — Online").

	# Subtle accent light (A = cyan, B = amber; online = green).
	var accent := ACCENT_A if console_id == 0 else ACCENT_B
	var accent_bright := accent.lightened(0.25)
	_light = OmniLight3D.new()
	_light.name = "AccentLight"
	_light.light_color = accent_bright
	_light.light_energy = ACCENT_LIGHT_BASE
	_light.omni_range = ACCENT_LIGHT_RANGE
	_light.omni_attenuation = 1.3
	_light.shadow_enabled = false
	_light.position = Vector3(0, 2.0, -0.6)
	root.add_child(_light)


## Instantiates `console_coop` through ArtLibrary (dynamic). Returns null on any failure.
func _create_art_visual() -> Node3D:
	var lib: Script = _art_lib()
	if lib == null:
		return null
	var raw: Variant = lib.model(ART_ID)
	if not (raw is Node3D):
		return null
	var model: Node3D = raw as Node3D
	model.name = "ConsoleCoopArt"
	model.position = Vector3.ZERO
	model.rotation = Vector3.ZERO
	model.scale = Vector3.ONE
	return model


## Art path: per-instance emissive overrides on the GLB's affects (pads / screen / orb / beacon).
## `ArtMaterials.restyle` defaults to shared = false: it duplicates the imported GLB material and
## installs it as a surface override on THIS console's mesh only, so consoles never bleed into
## each other and the pristine template / future instances keep their original materials.
func _setup_art_materials() -> void:
	var mats: Script = _art_mats()
	if mats == null or _art_root == null:
		return
	mats.restyle(_art_root, "E_Cyan", ACCENT_A, ART_PAD_OFFLINE, "emission")
	mats.restyle(_art_root, "E_Amber", ACCENT_B, ART_PAD_OFFLINE, "emission")
	mats.restyle(_art_root, "Screen", _accent.lightened(0.15), ART_SCREEN_OFFLINE, "emission")
	mats.restyle(_art_root, "E_Teal", _accent, ART_ORB_OFFLINE, "emission")
	mats.restyle(_art_root, "E_White", _accent.lightened(0.25), ART_BEACON_OFFLINE, "emission")
	_art_pad_a_mat = mats.find_material(_art_root, "E_Cyan") as StandardMaterial3D
	_art_pad_b_mat = mats.find_material(_art_root, "E_Amber") as StandardMaterial3D
	_art_screen_mat = mats.find_material(_art_root, "Screen") as StandardMaterial3D
	_art_orb_mat = mats.find_material(_art_root, "E_Teal") as StandardMaterial3D
	_art_beacon_mat = mats.find_material(_art_root, "E_White") as StandardMaterial3D
	_apply_art_emissive(online)


## Primitive fallback pedestal + deck + screen + beacon dome (only when `console_coop` is missing).
func _build_primitive_visuals(root: Node3D) -> void:
	var accent := ACCENT_A if console_id == 0 else ACCENT_B
	var accent_bright := accent.lightened(0.25)
	var mat_body := _make_mat(Color(0.11, 0.13, 0.16), 0.45, 0.6)
	var mat_dark := _make_mat(Color(0.055, 0.065, 0.085), 0.55, 0.45)
	var mat_trim := _make_mat(Color(0.28, 0.32, 0.37), 0.35, 0.7)
	_strip_mat = _make_mat(accent * 0.55, 0.3, 0.1, accent, 2.6)
	_screen_mat = _make_mat(accent * 0.3, 0.2, 0.0, accent_bright, 1.9)
	_beacon_mat = _make_mat(accent * 0.6, 0.3, 0.0, accent, 2.2)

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


## Mutates ONLY a per-instance override material owned by this console (installed by
## ArtMaterials.restyle with shared = false). Never pass a shared imported GLB material here.
func _set_emission(mat: StandardMaterial3D, color: Color, energy: float) -> void:
	if mat == null:
		return
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy


## Art path emissive state: offline = each pad in its own accent colour (cyan / amber) dim,
## online = both pads + screen / orb / beacon in the synced green, clearly brighter.
func _apply_art_emissive(is_online: bool) -> void:
	var key: Color = ACCENT_ONLINE if is_online else _accent
	var pad_a: Color = ACCENT_ONLINE if is_online else ACCENT_A
	var pad_b: Color = ACCENT_ONLINE if is_online else ACCENT_B
	var pad_e: float = ART_PAD_ONLINE if is_online else ART_PAD_OFFLINE
	_art_screen_base = ART_SCREEN_ONLINE if is_online else ART_SCREEN_OFFLINE
	_set_emission(_art_pad_a_mat, pad_a, pad_e)
	_set_emission(_art_pad_b_mat, pad_b, pad_e)
	_set_emission(_art_screen_mat, key.lightened(0.15), _art_screen_base)
	_set_emission(_art_orb_mat, key, ART_ORB_ONLINE if is_online else ART_ORB_OFFLINE)
	_set_emission(_art_beacon_mat, key.lightened(0.25), ART_BEACON_ONLINE if is_online else ART_BEACON_OFFLINE)


func _apply_online_visuals() -> void:
	var on_col := ACCENT_ONLINE
	_accent = on_col
	if _art_root != null:
		_apply_art_emissive(true)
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


func _apply_offline_visuals() -> void:
	_accent = ACCENT_A if console_id == 0 else ACCENT_B
	var accent_bright := _accent.lightened(0.25)
	if _art_root != null:
		_apply_art_emissive(false)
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
