class_name ArtLibrary
extends RefCounted
## Echo Descent - art pack runtime library (models, icons, fonts, theme).
##
## All lookups are cached and fail soft: missing / not-yet-imported assets return null (or the
## engine fallback font) so every gameplay system keeps working with its procedural primitives.
## Works headless. Models are glTF-binary files under res://assets/models/<id>.glb.
##
## Quick examples:
##   var hub_terminal := ArtLibrary.model("terminal_hub")          # Node3D or null
##   var enemy := ArtLibrary.model("enemy_listener")
##   var parts := ArtLibrary.extract_parts(operator, ["operator_helmet", "operator_torso"])
##   ArtLibrary.configure_operator(operator, info.suit_color, info.visor)
##   button.icon = ArtLibrary.ui_icon("terminal")
##   ArtLibrary.ui_theme()                                         # cached ArtTheme Theme
##   ArtLibrary.font("mono")

const MODEL_DIR := "res://assets/models/"
const ICON_DIR := "res://assets/icons/"
const FONT_DIR := "res://assets/fonts/"

## Every model shipped with the art pack (id == file stem == res://assets/models/<id>.glb).
const MODEL_IDS: Array[String] = [
	# characters / enemies (three old-robot chassis variants of the operator: recon / bulwark / searcher;
	# blind eyeless Listener + sighted Watcher hunter + Gloam darkness stalker + Lurker crawler + Mimic tell prop)
	"operator_body", "operator_body_bulwark", "operator_body_searcher", "enemy_listener", "enemy_watcher",
	"enemy_lurker", "enemy_gloam", "mimic_tell_eye",
	# hub / facility kit
	"terminal_hub", "terminal_vending", "console_coop", "supply_cache", "elevator_arch",
	"blast_door", "blast_door_frame", "override_panel", "crate_lab_a", "crate_lab_b",
	"crate_lab_c", "barrel_hazard", "lab_tank", "server_rack", "locker_bank", "bunk_bed",
	"desk_terminal", "ceiling_light", "wall_pipe_set", "pipe_elbow", "vent_grate",
	"tripwire_emitter",
	# hub hero props + Expansion M1 hub centrepiece (5.0 m ceiling-high round mainframe / old server)
	"hub_signal_dish", "hub_generator", "hub_console_bank", "hub_round_computer",
	# hero-room landmark set pieces (large decorative silhouettes)
	"hero_reactor_turbine", "hero_culture_tank_broken",
	# first-person viewmodel hands (origin at palm/grip centre, forearm toward +Z)
	"fp_hand_r", "fp_hand_l",
	# item pickups
	"item_walkie_talkie", "item_battery_pack", "item_power_cell",
	"item_keycard", "item_stun_baton", "item_motion_sensor", "item_research_data", "item_scrap",
]

const ICON_NAMES: Array[String] = [
	"terminal", "mic", "locker", "meta", "manual", "elevator", "host", "vending", "ready",
	"override", "warning", "radio", "battery", "health", "stamina", "power", "research", "scrap",
	"core", "skull", "eye", "footer_logo",
]

const FONT_FILES := {
	"display": "ChakraPetch-SemiBold.ttf",
	"display_regular": "ChakraPetch-Regular.ttf",
	"body": "ChakraPetch-Regular.ttf",
	"display_semibold": "ChakraPetch-SemiBold.ttf",
	"display_bold": "ChakraPetch-Bold.ttf",
	"heading": "ChakraPetch-Bold.ttf",
	"mono": "ShareTechMono-Regular.ttf",
	"readout": "ShareTechMono-Regular.ttf",
}

const VISOR_NODES := ["operator_visor_standard", "operator_visor_split", "operator_visor_halo", "operator_visor_veteran"]

# --- Operator robot chassis variants (story: old autonomous recon robots; all share the 13 part
#     node names, the chest lamp pivot/lens coordinates and the tint/visor material names) --------
## Chassis key -> operator_body GLB id. Unknown keys fall back to "operator_body" (recon).
const OPERATOR_BODY_VARIANTS := {
	"recon": "operator_body",
	"bulwark": "operator_body_bulwark",
	"searcher": "operator_body_searcher",
}
const OPERATOR_DEFAULT_MODEL := "operator_body"

# --- Chest-mounted flashlight (primary lamp on operator_body) ------------------------------------
const OPERATOR_CHEST_LAMP := "operator_chest_lamp"
## Legacy node name kept only as a fallback lookup for older avatars/prefabs (no longer exported).
const OPERATOR_CHEST_LAMP_LEGACY := "operator_shoulder_lamp"
## Lens centre in operator_chest_lamp local space (Godot): flush recessed caged chest headlamp,
## 3.5 cm in front of the lamp pivot (0, 0.19, 1.37 Blender = 0, 1.37, -0.19 Godot).
const CHEST_LAMP_LENS_LOCAL := Vector3(0.0, 0.0, -0.035)
## Lens centre in rest-pose avatar/root space (operator_body origin between the feet).
## = pivot (0, 1.37, -0.19) + (0, 0, -0.035); the chest plate front sits at z ~ -0.196.
const CHEST_LAMP_LENS_REST_LOCAL := Vector3(0.0, 1.37, -0.225)
## Legacy shoulder-lamp lens offset (Godot local) - only used if a legacy node is present.
const LEGACY_SHOULDER_LAMP_LENS_LOCAL := Vector3(-0.04, 0.08, -0.177)

# --- First-person viewmodel hands (origin = palm/grip centre; forearm runs toward +Z) -----------
const FP_HAND_R_ID := "fp_hand_r"
const FP_HAND_L_ID := "fp_hand_l"
## Suggested camera-local placement for the right hand: forward-right-below the lens.
const FP_HAND_R_CAMERA_POS := Vector3(0.24, -0.24, -0.38)
## Suggested inward yaw in radians (positive Y rotation turns the hand's -Z toward the centre).
const FP_HAND_R_CAMERA_YAW := 0.16
## Suggested camera-local placement / inward yaw for the optional left support hand.
const FP_HAND_L_CAMERA_POS := Vector3(-0.16, -0.26, -0.52)
const FP_HAND_L_CAMERA_YAW := -0.20

## Visor glow colours per style (dim, sickly; index 0 = standard, 1 = split A, 2 = split B).
const VISOR_GLOW := {
	"standard": Color(0.24, 0.72, 0.68),
	"halo": Color(0.92, 0.76, 0.42),
	"veteran": Color(0.92, 0.32, 0.14),
	"split_a": Color(0.95, 0.52, 0.14),
	"split_b": Color(0.20, 0.66, 0.64),
}

static var _scene_cache: Dictionary = {}
static var _model_cache: Dictionary = {}
static var _icon_cache: Dictionary = {}
static var _font_cache: Dictionary = {}
static var _warned: Dictionary = {}
static var _theme: Theme = null


# ---------------------------------------------------------------------------
# Models
# ---------------------------------------------------------------------------

static func model_ids() -> PackedStringArray:
	return PackedStringArray(MODEL_IDS)


static func model_path(id: String) -> String:
	return MODEL_DIR + id + ".glb"


static func has_model(id: String) -> bool:
	if id == "" or id.contains("/") or id.contains(".."):
		return false
	if _scene_cache.has(id):
		return true
	var path := model_path(id)
	if ResourceLoader.exists(path):
		return true
	return FileAccess.file_exists(path)


## Load (and cache) the PackedScene for model id. Returns null if missing or broken.
static func scene(id: String) -> PackedScene:
	if id == "" or id.contains("/") or id.contains(".."):
		return null
	if _scene_cache.has(id):
		return _scene_cache[id] as PackedScene
	if not has_model(id):
		_warn_once("missing:" + id, "ArtLibrary: model '%s' not found at %s (using primitive fallback)" % [id, model_path(id)])
		_scene_cache[id] = null
		return null
	var res: Resource = load(model_path(id))
	if res is PackedScene:
		_scene_cache[id] = res
		return res as PackedScene
	_warn_once("broken:" + id, "ArtLibrary: failed to load PackedScene for model '%s'" % id)
	_scene_cache[id] = null
	return null


## Instantiate model id as a Node3D. Returns null (never throws) if unavailable.
static func model(id: String) -> Node3D:
	if _model_cache.has(id):
		var cached: Variant = _model_cache[id]
		if cached != null and is_instance_valid(cached) and (cached as Node).get_parent() == null:
			return (cached as Node3D).duplicate() as Node3D
	var ps := scene(id)
	if ps == null:
		return null
	var inst: Node = null
	if ps.can_instantiate():
		inst = ps.instantiate()
	else:
		_warn_once("inst:" + id, "ArtLibrary: PackedScene for '%s' cannot be instantiated" % id)
		return null
	if inst == null:
		return null
	if not (inst is Node3D):
		_warn_once("type:" + id, "ArtLibrary: model '%s' root is not Node3D" % id)
		inst.free()
		return null
	var node := inst as Node3D
	node.name = id
	if not _model_cache.has(id):
		_model_cache[id] = node   # keep one pristine template for fast duplicate() calls
	else:
		return node
	return node


## Instantiate the pickup model for an ItemDatabase id ("walkie_talkie" -> "item_walkie_talkie").
## The 8 active item models are walkie_talkie, battery_pack, power_cell, keycard, stun_baton,
## motion_sensor, research_data, scrap. (Expansion M1 removed the handheld flashlight pickup art:
## "flashlight" / "item_flashlight" has no model and returns null; the chest-mounted lamp stays.)
static func item_model(item_id: String) -> Node3D:
	var id := item_id
	if not id.begins_with("item_"):
		id = "item_" + id
	return model(id)


## Count triangles below a node (ArrayMesh surfaces or primitive meshes). Returns -1 if unknown.
static func count_triangles(root: Node) -> int:
	var total := 0
	for mi in ArtMaterials.mesh_instances(root):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			if arrays.size() == 0:
				continue
			var idx: Variant = arrays[Mesh.ARRAY_INDEX]
			if idx != null and (idx as PackedInt32Array).size() > 0:
				total += (idx as PackedInt32Array).size() / 3
			else:
				var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
				if verts != null:
					total += (verts as PackedVector3Array).size() / 3
	return total


# ---------------------------------------------------------------------------
# Node / part helpers (glTF child node names)
# ---------------------------------------------------------------------------

static func _norm_node_name(n: String) -> String:
	var s := n
	var at := s.find("@")
	if at >= 0:
		s = s.substr(0, at)
	return s


## Deep-search for a named child node (exact base name, ignoring Godot "@" duplicate suffixes).
static func find_part(root: Node, part_name: String) -> Node3D:
	if root == null:
		return null
	if root is Node3D and _norm_node_name(root.name) == part_name:
		return root as Node3D
	for c in root.get_children():
		var found := find_part(c, part_name)
		if found != null:
			return found
	return null


## Extract the requested named child nodes: {"operator_helmet": Node3D, ...}. Missing names omitted.
static func extract_parts(root: Node, names: Array) -> Dictionary:
	var out: Dictionary = {}
	if root == null:
		return out
	for n in names:
		var key := str(n)
		var node := find_part(root, key)
		if node != null:
			out[key] = node
	return out


## Collect every descendant whose base name starts with `prefix` (e.g. "operator_visor_").
static func parts_with_prefix(root: Node, prefix: String) -> Dictionary:
	var out: Dictionary = {}
	_collect_prefix(root, prefix, out)
	return out


static func _collect_prefix(node: Node, prefix: String, out: Dictionary) -> void:
	if node == null:
		return
	if node is Node3D:
		var base := _norm_node_name(node.name)
		if base.begins_with(prefix):
			out[base] = node
	for c in node.get_children():
		_collect_prefix(c, prefix, out)


# ---------------------------------------------------------------------------
# Operator (PlayerAvatar / Mimic) helpers
# ---------------------------------------------------------------------------

## Map a chassis key ("recon" / "bulwark" / "searcher") or model id to an operator_body GLB id.
## Unknown / empty input falls back to the recon chassis ("operator_body"). Case-insensitive;
## also accepts the full model ids ("operator_body_bulwark", ...).
static func operator_model_id(chassis: String) -> String:
	var key := chassis.strip_edges().to_lower()
	if key.begins_with("operator_body"):
		key = key.substr("operator_body".length()).trim_prefix("_")
	if OPERATOR_BODY_VARIANTS.has(key):
		return str(OPERATOR_BODY_VARIANTS[key])
	if key == "operator_body":
		return "operator_body"
	return OPERATOR_DEFAULT_MODEL


## Instantiate an operator robot chassis by key ("recon" / "bulwark" / "searcher"; unknown -> recon).
## Every variant exposes the same 13 part node names, same chest lamp pivot/lens coordinates and the
## same Suit_Base / Suit_Dark / visor glow / chest lamp material names.
static func operator_model(chassis: String = "recon") -> Node3D:
	return model(operator_model_id(chassis))


## Configure an instantiated operator robot: tint the painted armour (Suit_Base / Suit_Dark), show
## only the requested visor style, and set the visor glow colour + dim energy. Works on any chassis
## variant (parts are looked up by name). Returns the found part nodes.
## `root_or_chassis`: an instantiated operator_body* Node3D, or a chassis String key
## ("recon" / "bulwark" / "searcher") — in the String case a fresh instance is created via
## operator_model() and returned ONLY through the returned parts dictionary (free it yourself).
static func configure_operator(root_or_chassis: Variant, suit_color: Color, visor_style: String = "standard",
		visor_energy: float = 1.15) -> Dictionary:
	var root: Node3D = null
	var created_from_chassis := false
	if root_or_chassis is Node3D:
		root = root_or_chassis as Node3D
	elif root_or_chassis is String or root_or_chassis is StringName:
		root = operator_model(str(root_or_chassis))
		created_from_chassis = root != null
	if root == null:
		return {}
	var style := visor_style.to_lower()
	if not ["standard", "split", "halo", "veteran"].has(style):
		style = "standard"
	tint_operator(root, suit_color)
	var parts := extract_parts(root, ["operator_torso", "operator_pelvis", "operator_leg_l", "operator_leg_r",
		"operator_arm_l", "operator_arm_r", "operator_helmet", "operator_backpack", OPERATOR_CHEST_LAMP,
		OPERATOR_CHEST_LAMP_LEGACY])
	var visor := set_operator_visor(root, style, visor_energy)
	if visor != null:
		parts["operator_visor_" + style] = visor
	if created_from_chassis:
		parts["_root"] = root
	return parts


## Return the avatar's primary lamp node: `operator_chest_lamp`, falling back to the legacy
## `operator_shoulder_lamp` name for old assets/prefabs. Null if neither exists.
static func chest_lamp_node(root: Node3D) -> Node3D:
	if root == null:
		return null
	var node := find_part(root, OPERATOR_CHEST_LAMP)
	if node != null:
		return node
	return find_part(root, OPERATOR_CHEST_LAMP_LEGACY)


## Lens-centre offset in the lamp node's local space (Godot): chest lamp (0, 0, -0.035) facing -Z
## (recessed caged chest headlamp; rest-pose (0, 1.37, -0.225)); legacy shoulder lamp
## (-0.04, 0.08, -0.177) only for old assets. Use with attach_chest_flashlight() or manually.
static func chest_lamp_lens_local(root: Node3D) -> Vector3:
	var lamp := chest_lamp_node(root)
	if lamp != null and _norm_node_name(lamp.name) == OPERATOR_CHEST_LAMP:
		return CHEST_LAMP_LENS_LOCAL
	if lamp != null:
		return LEGACY_SHOULDER_LAMP_LENS_LOCAL
	return CHEST_LAMP_LENS_LOCAL


## Parent a SpotLight3D to the chest lamp at the lens position, pointing forward (-Z, the lamp's
## own forward axis, so the light follows torso turns/leans). Returns false if no lamp node exists
## (caller keeps the light on the avatar root / camera instead).
static func attach_chest_flashlight(root: Node3D, light: SpotLight3D) -> bool:
	if root == null or light == null:
		return false
	var lamp := chest_lamp_node(root)
	if lamp == null:
		return false
	if light.get_parent() != lamp:
		if light.get_parent() != null and light.get_parent().is_inside_tree() and lamp.is_inside_tree():
			light.reparent(lamp)
		else:
			if light.get_parent() != null:
				light.get_parent().remove_child(light)
			lamp.add_child(light)
	light.position = chest_lamp_lens_local(root)
	light.rotation = Vector3.ZERO
	return true


## Instantiate a first-person viewmodel hand: side "r" (or "fp_hand_r") / "l" (or "fp_hand_l").
## Origin is the palm/grip centre where the held item sits (grip axis ~ Godot Z, item points -Z).
static func fp_hand(side: String = "r") -> Node3D:
	var s := side.strip_edges().to_lower()
	if s == "l" or s == "left" or s == FP_HAND_L_ID:
		return model(FP_HAND_L_ID)
	return model(FP_HAND_R_ID)


## Tint the suit regions only (materials Suit_Base = primary wear panels, Suit_Dark = secondary).
static func tint_operator(root: Node3D, suit_color: Color) -> void:
	if root == null:
		return
	ArtMaterials.restyle(root, "Suit_Base", suit_color)
	ArtMaterials.restyle(root, "Suit_Dark", suit_color.darkened(0.42))


## Show only one of operator_visor_standard / _split / _halo / _veteran and colour its glow.
## Returns the visible visor node (or null).
static func set_operator_visor(root: Node3D, style: String, visor_energy: float = 1.15) -> Node3D:
	if root == null:
		return null
	var keep := "operator_visor_" + style.to_lower()
	var visors := parts_with_prefix(root, "operator_visor_")
	for visor_name in visors.keys():
		var n := visors[visor_name] as Node3D
		if n != null:
			n.visible = (visor_name == keep)
	match style.to_lower():
		"split":
			ArtMaterials.restyle(root, "VisorGlow_A", VISOR_GLOW["split_a"], visor_energy, "both")
			ArtMaterials.restyle(root, "VisorGlow_B", VISOR_GLOW["split_b"], visor_energy, "both")
		"halo":
			ArtMaterials.restyle(root, "VisorGlow", VISOR_GLOW["halo"], visor_energy + 0.1, "both")
		"veteran":
			ArtMaterials.restyle(root, "VisorGlow", VISOR_GLOW["veteran"], visor_energy + 0.1, "both")
		_:
			ArtMaterials.restyle(root, "VisorGlow", VISOR_GLOW["standard"], visor_energy, "both")
	return find_part(root, keep)


# ---------------------------------------------------------------------------
# Icons / fonts / theme
# ---------------------------------------------------------------------------

## Load an SVG icon as Texture2D. Accepts "terminal" or "icon_terminal". Returns null if missing.
static func ui_icon(icon_name: String) -> Texture2D:
	var id := icon_name
	if id.begins_with("icon_"):
		id = id.substr(5)
	var key := "icon_" + id
	if _icon_cache.has(key):
		return _icon_cache[key] as Texture2D
	var path := ICON_DIR + key + ".svg"
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Texture2D:
			tex = res as Texture2D
	if tex == null:
		_warn_once("icon:" + key, "ArtLibrary: icon '%s' not found at %s" % [key, path])
	_icon_cache[key] = tex
	return tex


static func icon_names() -> PackedStringArray:
	return PackedStringArray(ICON_NAMES)


## Load a bundled OFL font. kind: display | display_regular | display_semibold | display_bold |
## body | heading | mono | readout. Falls back to ThemeDB.fallback_font.
static func font(kind: String) -> Font:
	var key := kind.to_lower()
	if _font_cache.has(key):
		return _font_cache[key] as Font
	var file_name: String = FONT_FILES.get(key, "")
	var f: Font = null
	if file_name != "":
		var path := FONT_DIR + file_name
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Font:
				f = res as Font
	if f == null:
		f = ThemeDB.fallback_font
	_font_cache[key] = f
	return f


## Cached project UI theme (built by ArtTheme, "analog bunker terminal" look).
static func ui_theme() -> Theme:
	if _theme == null:
		_theme = ArtTheme.build_theme()
	return _theme


## Drop every cache (mainly for tests / hot reload).
static func clear_cache() -> void:
	for node in _model_cache.values():
		if node != null and is_instance_valid(node) and (node as Node).get_parent() == null:
			(node as Node).free()
	_scene_cache.clear()
	_model_cache.clear()
	_icon_cache.clear()
	_font_cache.clear()
	_warned.clear()
	_theme = null


static func _warn_once(key: String, message: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(message)
