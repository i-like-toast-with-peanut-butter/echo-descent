class_name LockdownBlastDoorTrap
extends BaseTrap
## Echo Descent — Lockdown Blast Door trap.
## Seals a leaf room's only doorway when a survivor lingers inside. An OVERRIDE
## console on the OUTSIDE of the doorway can be hacked (E, 2.5 s hold-still) to
## reopen it. Failsafes: if no living responder is outside for 18 s, or after a
## 45 s hard timeout, the door auto-releases. 8 s re-arm cooldown after reopening.
## Contract: ROADMAP.md §5.12.

const HACK_DURATION := 2.5
const HACK_MAX_DRIFT := 2.5
const CONSOLE_REACH := 3.0
const CONSOLE_OUTSIDE_OFFSET := 1.6
const CONSOLE_HEIGHT := 1.0
const DOOR_THICKNESS := 0.35
const DOOR_HEIGHT := 2.8
const DOOR_FRAME_HEIGHT := 3.2
const DOOR_DEFAULT_WIDTH := 3.0
const OUTSIDE_SIDE_MIN := 0.3
const DEFAULT_ROOM_RADIUS := 6.5
const ROOM_HEIGHT_TOLERANCE := 2.0
const FAILSAFE_NO_OUTSIDE_TIME := 18.0
const FAILSAFE_HARD_TIMEOUT := 45.0
const REOPEN_COOLDOWN := 8.0
const OUTSIDE_RESPONDER_RANGE := 9.0
const HACK_PROGRESS_INTERVAL := 0.12
const NOTIFY_OUTSIDE_ONLY := "Override is on the outside."
# Art pack (Blender GLB) dimensions: blast_door slab 3.02 x 2.82 x 0.46 m, blast_door_frame
# outer 3.60 x 3.04 m with a 2.6 m clear opening. Models are scaled to the configured width.
const DOOR_ART_WIDTH := 3.02
const DOOR_ART_HEIGHT := 2.82
const FRAME_ART_OPENING_WIDTH := 2.6
const DOOR_SLIDE_TIME := 0.28
const DOOR_SLIDE_CLEARANCE := 0.06
## Solid world collider for the outside override console (ConsoleRig-local axes: X = outside
## direction / depth, Y = up, Z = lateral width). Matches the real console footprint (panel + post
## + base, standing on the floor): 0.54 m deep x 1.92 m tall x 0.80 m wide, centred on the
## post/panel line. The generous PanelShape Area stays the interaction volume.
const CONSOLE_SOLID_SIZE := Vector3(0.54, 1.92, 0.80)
## ConsoleRig-local centre of the solid box (position of SolidBody; SolidShape stays at its origin):
## from the floor (local y = -CONSOLE_HEIGHT) up 1.92 m, shifted 5 cm behind the post/panel line
## so the whole art/primitive console (panel front, pole, base) sits inside the box.
const CONSOLE_SOLID_CENTER := Vector3(-0.05, -CONSOLE_HEIGHT + 0.96, 0.0)


## Interactable override console (Area3D layer 2, group "interactables").
class OverridePanel extends Area3D:
	var trap: Node = null

	func _ready() -> void:
		collision_layer = GameConfig.COLLISION_INTERACT
		collision_mask = 0
		monitoring = false
		monitorable = true
		input_ray_pickable = false
		add_to_group("interactables")

	func interact(player: Node = null) -> void:
		if trap != null and is_instance_valid(trap) and trap.has_method("_on_override_interact"):
			trap.call("_on_override_interact", player)

	func get_interact_prompt(player: Node = null) -> String:
		if trap != null and is_instance_valid(trap) and trap.has_method("get_override_prompt"):
			var res: Variant = trap.call("get_override_prompt", player)
			if res is String:
				return res as String
		return "[E] Override"

	func get_interact_target() -> Node:
		return trap

	func get_solid_body() -> StaticBody3D:
		## Solid world collider ("SolidBody", layer world|interact, mask 0) that gives the console
		## real physics while the interact ray still resolves a hit on it to this panel through the
		## parent climb (SolidBody -> OverridePanel.interact).
		return get_node_or_null("SolidBody") as StaticBody3D

	func get_solid_collider() -> CollisionShape3D:
		var sb: StaticBody3D = get_solid_body()
		return sb.get_node_or_null("SolidShape") as CollisionShape3D if sb != null else null


# ---- Config-derived state --------------------------------------------------
var _room_id: int = 0
var _room_center: Vector3 = Vector3.ZERO
var _door_center: Vector3 = Vector3.ZERO
var _outside_dir: Vector3 = Vector3(0.0, 0.0, 1.0)
var _corridor_axis: Vector3 = Vector3(1.0, 0.0, 0.0)
var _door_width: float = DOOR_DEFAULT_WIDTH
var _room_radius: float = DEFAULT_ROOM_RADIUS
var _room_half_extents: Vector2 = Vector2.ZERO
var _has_room_size: bool = false
var _console_world_pos: Vector3 = Vector3.ZERO

# ---- Host logic state ------------------------------------------------------
var _closed: bool = false
var _cooldown: float = 0.0
var _closed_time: float = 0.0
var _no_outside_time: float = 0.0
var _exempt_inside: Dictionary = {}
var _hack_peer: int = -1
var _hack_time: float = 0.0
var _hack_origin: Vector3 = Vector3.ZERO
var _hack_progress_event_timer: float = 0.0

# ---- Replicated visual state (all peers) -----------------------------------
var _hack_visual_active: bool = false
var _hack_visual_progress: float = 0.0
var _hack_visual_peer: int = -1

# ---- Runtime nodes ---------------------------------------------------------
var _door_rig: Node3D = null
var _console_rig: Node3D = null
var _blocker: StaticBody3D = null
var _blocker_col: CollisionShape3D = null
var _strip_mat: StandardMaterial3D = null
var _status_mat: StandardMaterial3D = null
var _panel_screen_mat: StandardMaterial3D = null
var _progress_mat: StandardMaterial3D = null
var _progress_bg: MeshInstance3D = null
var _progress_fill: MeshInstance3D = null
var _panel: OverridePanel = null
var _console_solid_body: StaticBody3D = null
var _console_solid_col: CollisionShape3D = null
# Art pack visuals (null when the GLB models are unavailable -> primitive fallback).
var _door_art_root: Node3D = null
var _door_art_holder: Node3D = null
var _door_slide: float = 1.0
var _door_slide_target: float = 1.0
var _art_frame_glow: bool = false
var _art_console: bool = false
var _progress_center_z: float = 0.0
# M6.5 trap animation: Blast_Door slab (slam settle vibration) + BlastDoor_Bolt_L/R locking pins.
var _art_slab: Node3D = null
var _art_bolt_l: Node3D = null
var _art_bolt_r: Node3D = null
var _bolt_rest_l: Vector3 = Vector3.ZERO
var _bolt_rest_r: Vector3 = Vector3.ZERO
var _slab_rest_pos: Vector3 = Vector3.ZERO
var _bolt_ext: float = 0.0        # 0 = pins retracted (open), 1 = pins thrown (locked)
var _slam_settle: float = 0.0     # seconds since the slab hit the floor after a lockdown slam
var _slam_vibe: float = 0.0       # current slab vibration offset (m)
var _anim_time: float = 0.0
const BOLT_TRAVEL := 0.13         # metres each bolt group slides outward into the frame
const SLAM_SETTLE_TIME := 0.55

# ---- Stats (debug / tests) -------------------------------------------------
var _trigger_count: int = 0
var _override_count: int = 0
var _failsafe_count: int = 0
var _last_open_reason: String = ""


func _init() -> void:
	display_name = "Lockdown Blast Door"
	trigger_radius = DEFAULT_ROOM_RADIUS


# ===========================================================================
# Configuration
# ===========================================================================

func _apply_config(cfg: Dictionary) -> void:
	_room_id = _as_int(cfg.get("room_id", 0), 0)
	_room_center = _as_vec3(cfg.get("room_center", Vector3.ZERO), Vector3.ZERO)
	_door_center = _as_vec3(cfg.get("door_center", _room_center + Vector3(0.0, 0.0, 5.0)), _room_center + Vector3(0.0, 0.0, 5.0))
	_outside_dir = _as_vec3(cfg.get("outside_dir", Vector3(0.0, 0.0, 1.0)), Vector3(0.0, 0.0, 1.0))
	_outside_dir.y = 0.0
	if _outside_dir.length() < 0.01:
		_outside_dir = Vector3(0.0, 0.0, 1.0)
	_outside_dir = _outside_dir.normalized()
	_corridor_axis = _as_vec3(cfg.get("corridor_axis", Vector3(1.0, 0.0, 0.0)), Vector3(1.0, 0.0, 0.0))
	_corridor_axis.y = 0.0
	if _corridor_axis.length() < 0.01:
		_corridor_axis = Vector3(1.0, 0.0, 0.0)
	_corridor_axis = _corridor_axis.normalized()
	_door_width = clampf(_as_float(cfg.get("width", DOOR_DEFAULT_WIDTH), DOOR_DEFAULT_WIDTH), 1.6, 6.0)
	# Room footprint: rectangular when the generator supplies room_size, else radius.
	_has_room_size = false
	_room_half_extents = Vector2.ZERO
	if cfg.has("room_size"):
		var rs_v: Variant = cfg.get("room_size")
		if rs_v is Vector2:
			var rs2: Vector2 = rs_v as Vector2
			if rs2.x > 0.0 and rs2.y > 0.0:
				_room_half_extents = rs2 * 0.5
				_has_room_size = true
		elif rs_v is Vector3:
			var rs3: Vector3 = rs_v as Vector3
			if rs3.x > 0.0 and rs3.z > 0.0:
				_room_half_extents = Vector2(rs3.x, rs3.z) * 0.5
				_has_room_size = true
	if not _has_room_size:
		var radius: float = trigger_radius if trigger_radius > 0.0 else DEFAULT_ROOM_RADIUS
		_room_radius = clampf(_as_float(cfg.get("radius", radius), radius), 2.0, 30.0)
		trigger_radius = _room_radius
	_console_world_pos = _door_center + _outside_dir * CONSOLE_OUTSIDE_OFFSET + Vector3(0.0, CONSOLE_HEIGHT, 0.0)


# ===========================================================================
# Build
# ===========================================================================

func _build() -> void:
	var mat_dark: StandardMaterial3D = _make_material(Color(0.1, 0.11, 0.13), Color(0.0, 0.0, 0.0), 0.0, 0.5, 0.65)
	var mat_steel: StandardMaterial3D = _make_material(Color(0.27, 0.29, 0.32), Color(0.0, 0.0, 0.0), 0.0, 0.42, 0.75)

	# ---- Door rig: local +X = corridor axis (thickness), local Z = width ----
	_door_rig = Node3D.new()
	_door_rig.name = "DoorRig"
	_door_rig.position = _world_to_local(_door_center)
	_door_rig.rotation.y = atan2(-_corridor_axis.z, _corridor_axis.x)
	add_child(_door_rig)

	# Blocker on layer 16 (blocks the local player on every peer while closed).
	_blocker = StaticBody3D.new()
	_blocker.name = "BlastDoorBlocker"
	_blocker.collision_layer = GameConfig.COLLISION_DOOR
	_blocker.collision_mask = 0
	_door_rig.add_child(_blocker)

	var shape := BoxShape3D.new()
	shape.size = Vector3(DOOR_THICKNESS, DOOR_HEIGHT, _door_width)
	_blocker_col = CollisionShape3D.new()
	_blocker_col.name = "BlockerShape"
	_blocker_col.shape = shape
	_blocker_col.position = Vector3(0.0, DOOR_HEIGHT * 0.5, 0.0)
	_blocker.add_child(_blocker_col)

	# Visuals: Blender art pack (blast_door slab + blast_door_frame) with primitive fallback.
	_build_door_art()

	# ---- Outside override console (art override_panel + hack progress gauge / interact Area3D) ----
	_build_console_art(mat_dark, mat_steel)

	# M6.5 audio: all cues go through ArtAudio / ActorSfx (_sfx_play inside _handle_trap_event).
	_sfx_setup("blast_door")


func _localize_art_material(root: Node, mat_name: String) -> StandardMaterial3D:
	## Duplicates the imported GLB material for this trap instance only (GLB materials are
	## shared across every instance of a model) and binds the copy to all matching surfaces.
	if root == null or not is_instance_valid(root):
		return null
	var dup: StandardMaterial3D = null
	for mi in ArtMaterials.mesh_instances(root):
		if mi == null or mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(i)
			if mat is StandardMaterial3D and ArtMaterials.base_material_name(mat) == mat_name:
				if dup == null:
					dup = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				mi.set_surface_override_material(i, dup)
	return dup


func _build_door_art() -> void:
	# State materials: red when locked, amber-grey when released (updated by _update_strip_material).
	_strip_mat = _make_material(Color(0.36, 0.07, 0.05), Color(0.88, 0.12, 0.06), 1.8, 0.35, 0.0)
	_status_mat = _make_material(Color(0.3, 0.26, 0.18), Color(0.8, 0.58, 0.3), 1.1, 0.35, 0.0)
	_strip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_status_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	# Slab (3.02 x 2.82 x 0.46 m, origin at floor centre, front -Z in model space) mounted in a
	# slide holder: drops in on lockdown, raises out of sight when released.
	var door_model: Node3D = ArtLibrary.model("blast_door")
	if door_model != null:
		_door_art_root = Node3D.new()
		_door_art_root.name = "DoorArt"
		_door_rig.add_child(_door_art_root)
		_door_art_holder = Node3D.new()
		_door_art_holder.name = "DoorSlide"
		# Rig local Z = door width, rig local X = corridor axis -> rotate so the slab's width
		# spans the opening and its thickness follows the corridor axis.
		_door_art_holder.rotation.y = -PI * 0.5
		var slab_sx: float = _door_width / DOOR_ART_WIDTH
		var slab_sy: float = DOOR_HEIGHT / DOOR_ART_HEIGHT
		var slab_sz: float = clampf(_door_width / DOOR_DEFAULT_WIDTH, 0.75, 1.0)
		_door_art_holder.scale = Vector3(slab_sx, slab_sy, slab_sz)
		_door_art_root.add_child(_door_art_holder)
		_door_art_holder.add_child(door_model)
		_art_slab = ArtLibrary.find_part(door_model, "Blast_Door")
		_art_bolt_l = ArtLibrary.find_part(door_model, "BlastDoor_Bolt_L")
		_art_bolt_r = ArtLibrary.find_part(door_model, "BlastDoor_Bolt_R")
		if _art_slab != null:
			_slab_rest_pos = _art_slab.position
		if _art_bolt_l != null:
			_bolt_rest_l = _art_bolt_l.position
		if _art_bolt_r != null:
			_bolt_rest_r = _art_bolt_r.position
		var door_glow: StandardMaterial3D = _localize_art_material(door_model, "E_Red")
		if door_glow != null:
			_strip_mat = door_glow
		_door_slide = 0.0 if _closed else 1.0
		_door_slide_target = _door_slide
		_door_art_root.visible = _closed
		_door_art_holder.position.y = _door_slide * (DOOR_HEIGHT + DOOR_SLIDE_CLEARANCE)
	else:
		_build_primitive_door_slab()

	# Frame around the opening (art clear opening 2.6 m at scale 1 -> scale with config width).
	var frame_model: Node3D = ArtLibrary.model("blast_door_frame")
	if frame_model != null:
		var frame_holder := Node3D.new()
		frame_holder.name = "FrameArt"
		frame_holder.rotation.y = -PI * 0.5
		var frame_scale: float = _door_width / FRAME_ART_OPENING_WIDTH
		frame_holder.scale = Vector3(frame_scale, frame_scale, frame_scale)
		_door_rig.add_child(frame_holder)
		frame_holder.add_child(frame_model)
		var frame_glow: StandardMaterial3D = _localize_art_material(frame_model, "E_Red")
		if frame_glow != null:
			_status_mat = frame_glow
			_art_frame_glow = true
	else:
		_build_primitive_door_frame()


func _build_primitive_door_slab() -> void:
	# Fallback: red industrial slab with steel ribs, hazard bands and emissive strips.
	var mat_door: StandardMaterial3D = _make_material(Color(0.46, 0.07, 0.05), Color(0.0, 0.0, 0.0), 0.0, 0.55, 0.35)
	var mat_steel: StandardMaterial3D = _make_material(Color(0.27, 0.29, 0.32), Color(0.0, 0.0, 0.0), 0.0, 0.42, 0.75)
	var mat_hazard: StandardMaterial3D = _make_material(Color(0.78, 0.6, 0.12), Color(0.0, 0.0, 0.0), 0.0, 0.6, 0.2)
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS, DOOR_HEIGHT, _door_width), Vector3(0.0, DOOR_HEIGHT * 0.5, 0.0), mat_door, Vector3.ZERO, "DoorSlab")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.07, 0.16, _door_width + 0.02), Vector3(0.0, 0.42, 0.0), mat_steel, Vector3.ZERO, "RibLow")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.07, 0.2, _door_width + 0.02), Vector3(0.0, 1.42, 0.0), mat_steel, Vector3.ZERO, "RibMid")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.07, 0.16, _door_width + 0.02), Vector3(0.0, 2.42, 0.0), mat_steel, Vector3.ZERO, "RibHigh")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.09, 0.24, _door_width * 0.5), Vector3(0.0, 1.98, 0.0), mat_hazard, Vector3.ZERO, "HazardBandHigh")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.09, 0.1, _door_width * 0.36), Vector3(0.0, 0.9, 0.0), mat_hazard, Vector3.ZERO, "HazardBandLow")
	var sx_values: Array[float] = [-1.0, 1.0]
	var sz_values: Array[float] = [-1.0, 1.0]
	for sx in sx_values:
		for sz in sz_values:
			var strip_pos := Vector3(sx * (DOOR_THICKNESS * 0.5 + 0.02), DOOR_HEIGHT * 0.5, sz * (_door_width * 0.5 - 0.24))
			var strip: MeshInstance3D = _add_box_mesh(_blocker, Vector3(0.035, DOOR_HEIGHT - 0.55, 0.07), strip_pos, _strip_mat, Vector3.ZERO, "Strip")
			strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_primitive_door_frame() -> void:
	# Fallback: always-visible frame posts + lintel + outside status light (no collision).
	var mat_dark: StandardMaterial3D = _make_material(Color(0.1, 0.11, 0.13), Color(0.0, 0.0, 0.0), 0.0, 0.5, 0.65)
	var mat_steel: StandardMaterial3D = _make_material(Color(0.27, 0.29, 0.32), Color(0.0, 0.0, 0.0), 0.0, 0.42, 0.75)
	_add_box_mesh(_door_rig, Vector3(DOOR_THICKNESS + 0.26, DOOR_FRAME_HEIGHT, 0.28), Vector3(0.0, DOOR_FRAME_HEIGHT * 0.5, _door_width * 0.5 + 0.14), mat_steel, Vector3.ZERO, "FramePostA")
	_add_box_mesh(_door_rig, Vector3(DOOR_THICKNESS + 0.26, DOOR_FRAME_HEIGHT, 0.28), Vector3(0.0, DOOR_FRAME_HEIGHT * 0.5, -_door_width * 0.5 - 0.14), mat_steel, Vector3.ZERO, "FramePostB")
	_add_box_mesh(_door_rig, Vector3(DOOR_THICKNESS + 0.3, 0.26, _door_width + 0.56), Vector3(0.0, DOOR_FRAME_HEIGHT - 0.13, 0.0), mat_dark, Vector3.ZERO, "Lintel")
	var outside_side: float = _corridor_axis.dot(_outside_dir)
	if outside_side >= 0.0:
		outside_side = 1.0
	else:
		outside_side = -1.0
	var sig: MeshInstance3D = _add_box_mesh(_door_rig, Vector3(0.06, 0.1, _door_width * 0.5), Vector3(outside_side * (DOOR_THICKNESS * 0.5 + 0.2), DOOR_FRAME_HEIGHT - 0.13, 0.0), _status_mat, Vector3.ZERO, "StatusLight")
	sig.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_console_art(mat_dark: StandardMaterial3D, mat_steel: StandardMaterial3D) -> void:
	_console_rig = Node3D.new()
	_console_rig.name = "ConsoleRig"
	_console_rig.position = _world_to_local(_console_world_pos)
	_console_rig.rotation.y = atan2(-_outside_dir.z, _outside_dir.x)
	add_child(_console_rig)

	_progress_mat = _make_material(Color(0.2, 0.85, 0.5), Color(0.3, 1.0, 0.55), 2.6, 0.3, 0.0)
	_progress_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var panel_model: Node3D = ArtLibrary.model("override_panel")
	# No floating "OVERRIDE" text tag: the console is identified by its screen/lamp/emissive panel
	# and the HUD interaction prompt; only the hack progress gauge (mesh bar) sits on the console.
	var bar_x: float = 0.08
	_progress_center_z = 0.0
	_art_console = false
	if panel_model != null:
		# Art panel: 0.56 m wide (local X), front faces -Z, body extends 0.30 m in front of its
		# mounting plane. Rotate -90 deg so the front faces the outside (+X of ConsoleRig).
		_art_console = true
		var panel_holder := Node3D.new()
		panel_holder.name = "OverridePanelArt"
		panel_holder.position = Vector3(-0.14, 0.09, 0.0)
		panel_holder.rotation.y = -PI * 0.5
		_console_rig.add_child(panel_holder)
		panel_holder.add_child(panel_model)
		_panel_screen_mat = _localize_art_material(panel_model, "Screen")
		if _panel_screen_mat != null:
			_panel_screen_mat.emission_enabled = true
		# Slim post + foot from the floor to the back of the panel.
		_add_cylinder_mesh(_console_rig, 0.045, 0.06, CONSOLE_HEIGHT - 0.42, Vector3(-0.14, -(CONSOLE_HEIGHT + 0.42) * 0.5, 0.0), mat_steel, Vector3.ZERO, "ConsolePole")
		_add_box_mesh(_console_rig, Vector3(0.36, 0.06, 0.36), Vector3(-0.14, -CONSOLE_HEIGHT + 0.03, 0.0), mat_dark, Vector3.ZERO, "ConsoleBase")
		# Hack bar floats just in front of the art panel face.
		bar_x = 0.185
		_progress_center_z = 0.04
	else:
		_panel_screen_mat = _make_material(Color(0.1, 0.3, 0.16), Color(0.3, 1.0, 0.5), 1.4, 0.3, 0.0)
		_panel_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_add_cylinder_mesh(_console_rig, 0.04, 0.055, CONSOLE_HEIGHT, Vector3(0.0, -CONSOLE_HEIGHT * 0.5, 0.0), mat_steel, Vector3.ZERO, "ConsolePole")
		_add_box_mesh(_console_rig, Vector3(0.36, 0.06, 0.36), Vector3(0.0, -CONSOLE_HEIGHT + 0.03, 0.0), mat_dark, Vector3.ZERO, "ConsoleBase")
		_add_box_mesh(_console_rig, Vector3(0.12, 0.66, 0.56), Vector3.ZERO, mat_dark, Vector3.ZERO, "ConsoleBody")
		_add_box_mesh(_console_rig, Vector3(0.04, 0.56, 0.46), Vector3(0.065, 0.0, 0.0), mat_steel, Vector3.ZERO, "ConsoleBezel")
		var screen_mi: MeshInstance3D = _add_box_mesh(_console_rig, Vector3(0.025, 0.26, 0.4), Vector3(0.085, -0.06, 0.0), _panel_screen_mat, Vector3.ZERO, "ConsoleScreen")
		screen_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Hack progress bar (hidden unless a hack is running).
	_progress_bg = _add_box_mesh(_console_rig, Vector3(0.02, 0.064, 0.46), Vector3(bar_x, -0.255, _progress_center_z), mat_dark, Vector3.ZERO, "ProgressBg")
	_progress_fill = _add_box_mesh(_console_rig, Vector3(0.028, 0.052, 0.42), Vector3(bar_x + 0.015, -0.255, _progress_center_z - 0.21), _progress_mat, Vector3.ZERO, "ProgressFill")
	_progress_bg.visible = false
	_progress_fill.visible = false

	# Interact collider (layer 2, Area3D) picked up by the player's interact ray.
	_panel = OverridePanel.new()
	_panel.name = "OverridePanel"
	_panel.trap = self
	_panel.collision_layer = GameConfig.COLLISION_INTERACT
	_panel.collision_mask = 0
	_panel.monitoring = false
	_panel.monitorable = true
	_panel.input_ray_pickable = false
	_panel.add_to_group("interactables")
	var panel_col := CollisionShape3D.new()
	panel_col.name = "PanelShape"
	var panel_shape := BoxShape3D.new()
	panel_shape.size = Vector3(0.55, 1.05, 0.9)
	panel_col.shape = panel_shape
	panel_col.position = Vector3(0.07, 0.0, 0.0)
	_panel.add_child(panel_col)
	_console_rig.add_child(_panel)

	# Solid world collider for the console (the panel Area above is only a generous interact volume;
	# without this the console has no physics at all). Layer world|interact (1 + 2 = 3): blocks
	# CharacterBody players/enemies (mask world|door / world) while the player's interact ray
	# (mask world|interact) still hits it first and `PlayerController._resolve_interactable` climbs
	# SolidBody -> OverridePanel (parent) to get the prompt + hack. Mask 0 (static obstacle, never
	# scans). Lives under the OverridePanel Area so the parent chain is SolidBody -> OverridePanel;
	# the box uses ConsoleRig-local axes (X = outside/depth, Y = up, Z = lateral width): 0.54 m deep
	# x 1.92 m tall x 0.80 m wide, standing on the floor (world y 0 .. 1.92 at door_center.y) and
	# centred on the post/panel line (art: panel x -0.14..0.22 + pole/base; primitive: body + pole).
	var solid_shape := BoxShape3D.new()
	solid_shape.size = CONSOLE_SOLID_SIZE
	_console_solid_col = CollisionShape3D.new()
	_console_solid_col.name = "SolidShape"
	_console_solid_col.shape = solid_shape
	_console_solid_col.position = Vector3.ZERO
	_console_solid_body = StaticBody3D.new()
	_console_solid_body.name = "SolidBody"
	_console_solid_body.collision_layer = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT
	_console_solid_body.collision_mask = 0
	_console_solid_body.position = CONSOLE_SOLID_CENTER
	_console_solid_body.add_child(_console_solid_col)
	_panel.add_child(_console_solid_body)


# ===========================================================================
# Visual state
# ===========================================================================

func _refresh_visuals() -> void:
	_apply_door_state()
	_update_panel_visuals()


func _apply_door_state() -> void:
	if _blocker != null and is_instance_valid(_blocker):
		_blocker.visible = _closed
		if _blocker_col != null and is_instance_valid(_blocker_col):
			_blocker_col.set_deferred("disabled", not _closed)
	# Art door slab: drops in from above when locking, raises out of sight when released.
	# Collision still toggles instantly with the blocker; this is visual-only.
	if _door_art_root != null and is_instance_valid(_door_art_root):
		var want_slide: float = 0.0 if _closed else 1.0
		if not is_equal_approx(want_slide, _door_slide_target):
			_door_slide_target = want_slide
			if _closed:
				_door_slide = 1.0
				_slam_settle = 0.0
			_door_art_root.visible = true
		elif _closed:
			_door_art_root.visible = true
		elif _door_slide >= 0.995:
			_door_art_root.visible = false
	_update_strip_material()


func _update_strip_material() -> void:
	# Locked: dim red emissive pulse; released: neutral amber-grey.
	if _strip_mat != null:
		_strip_mat.emission_enabled = true
		if _closed:
			_strip_mat.albedo_color = Color(0.36, 0.07, 0.05)
			_strip_mat.emission = Color(0.88, 0.12, 0.06)
			_strip_mat.emission_energy_multiplier = 1.85
		else:
			_strip_mat.albedo_color = Color(0.3, 0.27, 0.2)
			_strip_mat.emission = Color(0.8, 0.62, 0.36)
			_strip_mat.emission_energy_multiplier = 0.55
	if _status_mat != null:
		_status_mat.emission_enabled = true
		if _closed:
			_status_mat.albedo_color = Color(0.36, 0.07, 0.05)
			_status_mat.emission = Color(0.88, 0.12, 0.06)
			_status_mat.emission_energy_multiplier = 1.75
		elif _cooldown > 0.0:
			_status_mat.albedo_color = Color(0.32, 0.24, 0.1)
			_status_mat.emission = Color(0.9, 0.62, 0.28)
			_status_mat.emission_energy_multiplier = 1.0
		else:
			_status_mat.albedo_color = Color(0.3, 0.26, 0.18)
			_status_mat.emission = Color(0.75, 0.58, 0.34)
			_status_mat.emission_energy_multiplier = 0.6


func _update_panel_visuals() -> void:
	if _panel_screen_mat != null:
		_panel_screen_mat.emission_enabled = true
		if _closed:
			_panel_screen_mat.albedo_color = Color(0.3, 0.08, 0.06)
			_panel_screen_mat.emission = Color(0.9, 0.18, 0.1)
			if _hack_visual_active:
				_panel_screen_mat.emission = Color(0.95, 0.62, 0.2)
			_panel_screen_mat.emission_energy_multiplier = 1.35
		else:
			_panel_screen_mat.albedo_color = Color(0.14, 0.24, 0.17)
			_panel_screen_mat.emission = Color(0.36, 0.72, 0.48)
			_panel_screen_mat.emission_energy_multiplier = 0.95
	if _progress_bg != null and is_instance_valid(_progress_bg):
		_progress_bg.visible = _hack_visual_active
	if _progress_fill != null and is_instance_valid(_progress_fill):
		_progress_fill.visible = _hack_visual_active
		var prog: float = clampf(_hack_visual_progress, 0.0, 1.0)
		_progress_fill.scale.z = maxf(0.001, prog)
		_progress_fill.position.z = _progress_center_z - 0.21 + 0.21 * prog


func _process(delta: float) -> void:
	# Subtle emissive pulsing + art door slide (visual only, all peers).
	if not _built:
		return
	_sfx_tick(delta)
	# M6.5 audio: periodic hack progress ticks while an outside player holds the console (rate-limited).
	if _closed and _hack_visual_active:
		_sfx_rate("hack_progress", "blast_door_hack_progress", 0.55, -6.0, 1.0, 22.0, 0.0, 1.0)
	if _door_art_root != null and is_instance_valid(_door_art_root) and _door_art_holder != null and is_instance_valid(_door_art_holder):
		if not is_equal_approx(_door_slide, _door_slide_target):
			_door_slide = move_toward(_door_slide, _door_slide_target, delta / DOOR_SLIDE_TIME)
			_door_art_holder.position.y = _door_slide * (DOOR_HEIGHT + DOOR_SLIDE_CLEARANCE)
			if _door_slide >= 0.995 and not _closed:
				_door_art_root.visible = false
	# ---- M6.5 trap animation: locking pins (BlastDoor_Bolt_L/R slide along local X) + slam settle ----
	_anim_time += delta
	_bolt_ext = RigAnimator.damp(_bolt_ext, 1.0 if _closed else 0.0, 16.0, delta)
	if not _closed and _bolt_ext < 0.01:
		_bolt_ext = 0.0
	if _art_bolt_l != null and is_instance_valid(_art_bolt_l):
		_art_bolt_l.position = _bolt_rest_l + Vector3(-BOLT_TRAVEL * _bolt_ext, 0.0, 0.0)
	if _art_bolt_r != null and is_instance_valid(_art_bolt_r):
		_art_bolt_r.position = _bolt_rest_r + Vector3(BOLT_TRAVEL * _bolt_ext, 0.0, 0.0)
	# Slam settle: when the slab hits the floor (slide reaches 0 while locked) it bounces/vibrates
	# and settles within SLAM_SETTLE_TIME; reopening clears the vibration at once.
	if _closed and _door_slide <= 0.001 and _slam_settle < SLAM_SETTLE_TIME:
		_slam_settle += delta
		var k: float = 1.0 - clampf(_slam_settle / SLAM_SETTLE_TIME, 0.0, 1.0)
		_slam_vibe = 0.024 * k * sin(_slam_settle * 62.0)
	else:
		_slam_vibe = 0.0
	if _art_slab != null and is_instance_valid(_art_slab):
		_art_slab.position = _slab_rest_pos + Vector3(_slam_vibe, 0.0, 0.0)
		_art_slab.rotation.z = _slam_vibe * 0.25
	var t: float = float(Time.get_ticks_msec())
	if _strip_mat != null and _closed:
		_strip_mat.emission_energy_multiplier = 1.65 + 0.4 * sin(t * 0.006)
	if _status_mat != null and _closed and _art_frame_glow:
		_status_mat.emission_energy_multiplier = 1.45 + 0.35 * sin(t * 0.006)
	if _panel_screen_mat != null and _closed and _hack_visual_active:
		_panel_screen_mat.emission_energy_multiplier = 1.5 + 0.5 * sin(t * 0.014)


# ===========================================================================
# Event handler (host local + clients)
# ===========================================================================

func _handle_trap_event(kind: String, data: Dictionary) -> void:
	match kind:
		"state":
			_closed = _as_bool(data.get("closed", false), false)
			_cooldown = maxf(0.0, _as_float(data.get("cooldown", 0.0), 0.0))
			var reason: String = _as_string(data.get("reason", ""), "")
			# Count real lockdown closures on every peer (snapshots use reason "").
			if _closed and reason == "trigger":
				_trigger_count += 1
			if not _closed:
				_hack_visual_active = false
				_hack_visual_progress = 0.0
				_hack_visual_peer = -1
			_apply_door_state()
			_update_panel_visuals()
			if reason == "trigger":
				# M6.5 audio (ArtAudio): heavy slam on lockdown.
				_sfx_play("blast_door_slam", -1.0, 1.0, 32.0, 0.03, 1.4)
			elif reason != "" and not _closed:
				# M6.5 audio (ArtAudio): release hiss/servo on override, failsafe or tester reopen.
				_sfx_play("blast_door_release", -3.0, 1.0, 28.0, 0.03, 1.4)
		"cooldown":
			_cooldown = maxf(0.0, _as_float(data.get("cooldown", 0.0), 0.0))
			_update_strip_material()
		"hack_start":
			_hack_visual_active = true
			_hack_visual_progress = 0.0
			_hack_visual_peer = _as_int(data.get("peer_id", -1), -1)
			_update_panel_visuals()
		"hack_progress":
			_hack_visual_active = true
			_hack_visual_progress = clampf(_as_float(data.get("progress", 0.0), 0.0), 0.0, 1.0)
			_hack_visual_peer = _as_int(data.get("peer_id", -1), -1)
			_update_panel_visuals()
		"hack_cancel", "hack_done":
			_hack_visual_active = false
			_hack_visual_progress = 0.0
			_hack_visual_peer = -1
			_update_panel_visuals()
			if kind == "hack_done":
				# M6.5 audio: override complete confirmation chime.
				_sfx_play("blast_door_override_done", -3.0, 1.0, 24.0, 0.0, 1.2)
		_:
			pass
	super._handle_trap_event(kind, data)


func _send_sync_to_peer(peer_id: int) -> void:
	rpc_id(peer_id, "_rpc_trap_event", "state", {"closed": _closed, "cooldown": _cooldown, "reason": ""})


# ===========================================================================
# Geometry queries
# ===========================================================================

func _is_outside_position(pos: Vector3) -> bool:
	var rel: Vector3 = pos - _door_center
	rel.y = 0.0
	return rel.dot(_outside_dir) > OUTSIDE_SIDE_MIN


func _is_near_console(pos: Vector3) -> bool:
	return _flat_distance(pos, _console_world_pos) <= CONSOLE_REACH


func _is_inside_room(node: Node) -> bool:
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return false
	var pos: Vector3 = (node as Node3D).global_position
	if absf(pos.y - _room_center.y) > ROOM_HEIGHT_TOLERANCE:
		return false
	if _has_room_size:
		return absf(pos.x - _room_center.x) <= _room_half_extents.x + 0.15 and absf(pos.z - _room_center.z) <= _room_half_extents.y + 0.15
	return _flat_distance(pos, _room_center) <= _room_radius


func _host_has_outside_responder() -> bool:
	for p in _living_players():
		var ppos: Vector3 = (p as Node3D).global_position
		if not _is_outside_position(ppos):
			continue
		if _flat_distance(ppos, _door_center) <= OUTSIDE_RESPONDER_RANGE:
			return true
	return false


# ===========================================================================
# Host logic
# ===========================================================================

func _host_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(0.0, _cooldown - delta)
		if _cooldown <= 0.0:
			_cooldown = 0.0
			_host_broadcast("cooldown", {"cooldown": 0.0})
	if _closed:
		_closed_time += delta
		if _hack_peer != -1:
			_host_tick_hack(delta)
		if _closed:
			if _host_has_outside_responder():
				_no_outside_time = 0.0
			else:
				_no_outside_time += delta
			if _no_outside_time >= FAILSAFE_NO_OUTSIDE_TIME:
				_failsafe_count += 1
				_host_open_door("failsafe")
			elif _closed_time >= FAILSAFE_HARD_TIMEOUT:
				_failsafe_count += 1
				_host_open_door("timeout")
	else:
		_closed_time = 0.0
		_no_outside_time = 0.0
		_host_update_exempt_inside()
		if _cooldown <= 0.0:
			_host_check_trigger()


func _host_update_exempt_inside() -> void:
	if _exempt_inside.is_empty():
		return
	for pid_v in _exempt_inside.keys():
		var pid: int = int(pid_v)
		var node: Node = _get_player_by_peer(pid)
		if node == null or not _is_player_alive(node) or not _is_inside_room(node):
			_exempt_inside.erase(pid_v)


func _host_check_trigger() -> void:
	for p in _living_players():
		if not _is_inside_room(p):
			continue
		var pid: int = _peer_of(p)
		# Players who were inside when the door last opened are not re-trapped
		# until they leave the room ("other than the one who just left").
		if _exempt_inside.has(pid):
			continue
		_host_close_door(pid)
		return


func _host_close_door(trigger_peer: int) -> void:
	if _closed:
		return
	_closed = true
	_closed_time = 0.0
	_no_outside_time = 0.0
	_cooldown = 0.0
	_hack_peer = -1
	_hack_time = 0.0
	_hack_visual_active = false
	_hack_visual_progress = 0.0
	_hack_visual_peer = -1
	_exempt_inside.clear()
	_host_broadcast("state", {"closed": true, "cooldown": 0.0, "reason": "trigger", "player_peer": trigger_peer})
	if trigger_peer > 0:
		_notify_peer(trigger_peer, "Lockdown engaged — the blast door sealed you in! Find the outside override or wait for the failsafe.")
	_update_strip_material()


func _host_open_door(reason: String) -> void:
	if not _closed:
		return
	# Remember who was inside: they are exempt from re-triggering until they leave.
	_exempt_inside.clear()
	for p in _living_players():
		if _is_inside_room(p):
			_exempt_inside[_peer_of(p)] = true
	_closed = false
	_closed_time = 0.0
	_no_outside_time = 0.0
	_hack_peer = -1
	_hack_time = 0.0
	_hack_visual_active = false
	_hack_visual_progress = 0.0
	_hack_visual_peer = -1
	_cooldown = REOPEN_COOLDOWN
	_last_open_reason = reason
	_host_broadcast("state", {"closed": false, "cooldown": _cooldown, "reason": reason})
	if reason == "override":
		_override_count += 1
		_notify_all("Blast door override engaged — lockdown released.")
	elif reason == "failsafe":
		_notify_all("Blast door failsafe released the lockdown.")
	elif reason == "timeout":
		_notify_all("Blast door emergency release.")
	_update_strip_material()


func _host_start_hack(peer_id: int, player: Node) -> void:
	_hack_peer = peer_id
	_hack_time = 0.0
	_hack_progress_event_timer = 0.0
	_hack_visual_active = true
	_hack_visual_progress = 0.0
	_hack_visual_peer = peer_id
	if player is Node3D:
		_hack_origin = (player as Node3D).global_position
	_host_broadcast("hack_start", {"peer_id": peer_id, "duration": HACK_DURATION})
	_notify_peer(peer_id, "Hacking…")
	_update_panel_visuals()


func _host_cancel_hack(reason: String, message: String) -> void:
	if _hack_peer == -1:
		return
	var peer_id: int = _hack_peer
	_hack_peer = -1
	_hack_time = 0.0
	_hack_visual_active = false
	_hack_visual_progress = 0.0
	_hack_visual_peer = -1
	_host_broadcast("hack_cancel", {"peer_id": peer_id, "reason": reason})
	if message != "":
		_notify_peer(peer_id, message)
	_update_panel_visuals()


func _host_tick_hack(delta: float) -> void:
	var node: Node = _get_player_by_peer(_hack_peer)
	if node == null or not (node is Node3D) or not _is_player_alive(node):
		_host_cancel_hack("dead", "Hack interrupted — the operator is down.")
		return
	var ppos: Vector3 = (node as Node3D).global_position
	if ppos.distance_to(_hack_origin) > HACK_MAX_DRIFT:
		_host_cancel_hack("moved", "Hack interrupted — stay at the console.")
		return
	if not _is_outside_position(ppos):
		_host_cancel_hack("side", NOTIFY_OUTSIDE_ONLY)
		return
	_hack_time += delta
	var progress: float = clampf(_hack_time / HACK_DURATION, 0.0, 1.0)
	_hack_visual_active = true
	_hack_visual_progress = progress
	_hack_visual_peer = _hack_peer
	_update_panel_visuals()
	_hack_progress_event_timer -= delta
	if _hack_progress_event_timer <= 0.0:
		_hack_progress_event_timer = HACK_PROGRESS_INTERVAL
		_host_broadcast("hack_progress", {"peer_id": _hack_peer, "progress": progress})
	if _hack_time >= HACK_DURATION:
		var done_peer: int = _hack_peer
		_hack_peer = -1
		_hack_time = 0.0
		_hack_visual_active = false
		_hack_visual_progress = 0.0
		_hack_visual_peer = -1
		_host_broadcast("hack_done", {"peer_id": done_peer})
		_notify_peer(done_peer, "Override complete — blast door opening.")
		_host_open_door("override")


# ===========================================================================
# Override interaction (local + client -> host RPC)
# ===========================================================================

func _on_override_interact(player: Node) -> void:
	## Called by OverridePanel.interact(player) on the interacting peer.
	if player == null or not is_instance_valid(player):
		return
	if _is_host():
		_host_handle_override_interact(player)
	elif _can_rpc():
		rpc_id(1, "_rpc_req_trap_interact", "override", {})


func _handle_remote_interact(kind: String, _data: Dictionary, sender: int) -> void:
	## Host: validate a client's override request using the host's own proxy position.
	if kind != "override":
		return
	var node: Node = _get_player_by_peer(sender)
	if node == null or not (node is Node3D):
		_notify_peer(sender, "Override rejected.")
		return
	_host_handle_override_interact(node)


func _host_handle_override_interact(player: Node) -> void:
	if not _is_host():
		return
	var peer_id: int = _peer_of(player)
	if _peer_id_is_local(peer_id):
		peer_id = _local_peer_id()
	if not _closed:
		_notify_peer(peer_id, "Blast door is already open.")
		return
	if not _is_player_alive(player):
		_notify_peer(peer_id, "You cannot operate the override.")
		return
	if not (player is Node3D):
		_notify_peer(peer_id, "Override rejected.")
		return
	var ppos: Vector3 = (player as Node3D).global_position
	# The console only works from the OUTSIDE; a trapped player inside is rejected.
	if not _is_outside_position(ppos):
		_notify_peer(peer_id, NOTIFY_OUTSIDE_ONLY)
		return
	if not _is_near_console(ppos):
		_notify_peer(peer_id, "Move closer to the override console.")
		return
	if _hack_peer != -1 and _hack_peer != peer_id:
		_notify_peer(peer_id, "Override is already in use.")
		return
	if _hack_peer == peer_id:
		_notify_peer(peer_id, "Hacking…")
		return
	_host_start_hack(peer_id, player)


func _peer_id_is_local(peer_id: int) -> bool:
	return peer_id <= 0 or peer_id == _local_peer_id()


# ===========================================================================
# Prompts / info / bestiary
# ===========================================================================

func get_override_prompt(player: Node = null) -> String:
	if not _closed:
		return "Override console (standby)"
	var active: bool = _hack_peer != -1 or (_hack_visual_active and not _is_host())
	if active:
		var who: int = _hack_peer if _hack_peer != -1 else _hack_visual_peer
		if player != null and _peer_of(player) == who:
			var prog: float = clampf(_hack_time / HACK_DURATION, 0.0, 1.0) if _is_host() else _hack_visual_progress
			return "Hacking… %d%%" % int(round(prog * 100.0))
		return "Override in use…"
	return "[E] Hack override (2.5 s)"


func is_closed() -> bool:
	return _closed


func get_cooldown() -> float:
	return _cooldown


func is_hacking() -> bool:
	return _hack_peer != -1


func get_override_panel_node() -> Node:
	return _panel


func get_solid_body() -> StaticBody3D:
	## Solid world collider of the outside override console (StaticBody3D "SolidBody" under the
	## OverridePanel Area: layer world|interact, mask 0). Blocks players/enemies; interact ray hits
	## resolve to the panel through the parent climb.
	return _console_solid_body


func get_solid_collider() -> CollisionShape3D:
	## Box shape of the console solid collider (ConsoleRig-local axes: depth, height, lateral width).
	return _console_solid_col


func get_state_info() -> Dictionary:
	var info: Dictionary = super.get_state_info()
	info["room_id"] = _room_id
	info["room_center"] = _room_center
	info["door_center"] = _door_center
	info["outside_dir"] = _outside_dir
	info["corridor_axis"] = _corridor_axis
	info["console_pos"] = _console_world_pos
	info["closed"] = _closed
	info["cooldown"] = _cooldown
	info["closed_time"] = _closed_time
	info["no_outside_time"] = _no_outside_time
	info["hack_peer"] = _hack_peer
	info["hack_time"] = _hack_time
	info["hack_progress"] = _hack_visual_progress if not _is_host() else clampf(_hack_time / HACK_DURATION, 0.0, 1.0)
	info["hack_visual_active"] = _hack_visual_active
	info["trigger_count"] = _trigger_count
	info["override_count"] = _override_count
	info["failsafe_count"] = _failsafe_count
	info["last_open_reason"] = _last_open_reason
	info["exempt_peers"] = _exempt_inside.keys()
	info["art_door"] = _door_art_root != null and is_instance_valid(_door_art_root)
	info["art_frame"] = _art_frame_glow
	info["art_console"] = _art_console
	info["door_slide"] = _door_slide
	info["door_art_visible"] = _door_art_root != null and is_instance_valid(_door_art_root) and _door_art_root.visible
	info["art_bolts"] = (1 if _art_bolt_l != null else 0) + (1 if _art_bolt_r != null else 0)
	info["bolt_extension"] = _bolt_ext
	info["slam_vibe"] = _slam_vibe
	info["slam_settle"] = _slam_settle
	return info


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"A teammate outside must hold E on the OVERRIDE console for 2.5 seconds and stay within 2.5 m of it.",
		"The console only works from the outside of the doorway — trapped players should wait for rescue.",
		"If nobody is free outside, the failsafe releases the door after about 18 seconds (45 seconds at most).",
		"After it reopens it re-arms within 8 seconds: don't linger in small side rooms.",
	]
	return {
		"name": "Lockdown Blast Door",
		"category": "trap",
		"lore": "A red-lit industrial bulkhead that slams shut behind a wandering survivor. The override console sits on the outside of the doorway, deliberately just out of reach of whoever is trapped.",
		"survival_tips": tips,
	}
