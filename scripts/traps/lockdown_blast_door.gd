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
var _slam_player: AudioStreamPlayer3D = null
var _slam_stream: AudioStreamWAV = null
var _open_stream: AudioStreamWAV = null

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
	var axis: Vector3 = _corridor_axis
	var mat_door: StandardMaterial3D = _make_material(Color(0.46, 0.07, 0.05), Color(0.0, 0.0, 0.0), 0.0, 0.55, 0.35)
	var mat_dark: StandardMaterial3D = _make_material(Color(0.1, 0.11, 0.13), Color(0.0, 0.0, 0.0), 0.0, 0.5, 0.65)
	var mat_steel: StandardMaterial3D = _make_material(Color(0.27, 0.29, 0.32), Color(0.0, 0.0, 0.0), 0.0, 0.42, 0.75)
	var mat_hazard: StandardMaterial3D = _make_material(Color(0.78, 0.6, 0.12), Color(0.0, 0.0, 0.0), 0.0, 0.6, 0.2)
	_strip_mat = _make_material(Color(0.5, 0.06, 0.04), Color(1.0, 0.14, 0.08), 3.2, 0.35, 0.0)
	_status_mat = _make_material(Color(0.08, 0.3, 0.14), Color(0.25, 1.0, 0.45), 1.3, 0.35, 0.0)
	_strip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_status_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	# ---- Door rig: local +X = corridor axis (thickness), local Z = width ----
	_door_rig = Node3D.new()
	_door_rig.name = "DoorRig"
	_door_rig.position = _world_to_local(_door_center)
	_door_rig.rotation.y = atan2(-axis.z, axis.x)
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

	# Red industrial slab with steel ribs and hazard bands.
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS, DOOR_HEIGHT, _door_width), Vector3(0.0, DOOR_HEIGHT * 0.5, 0.0), mat_door, Vector3.ZERO, "DoorSlab")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.07, 0.16, _door_width + 0.02), Vector3(0.0, 0.42, 0.0), mat_steel, Vector3.ZERO, "RibLow")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.07, 0.2, _door_width + 0.02), Vector3(0.0, 1.42, 0.0), mat_steel, Vector3.ZERO, "RibMid")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.07, 0.16, _door_width + 0.02), Vector3(0.0, 2.42, 0.0), mat_steel, Vector3.ZERO, "RibHigh")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.09, 0.24, _door_width * 0.5), Vector3(0.0, 1.98, 0.0), mat_hazard, Vector3.ZERO, "HazardBandHigh")
	_add_box_mesh(_blocker, Vector3(DOOR_THICKNESS + 0.09, 0.1, _door_width * 0.36), Vector3(0.0, 0.9, 0.0), mat_hazard, Vector3.ZERO, "HazardBandLow")

	# Emissive strips on both faces so the door reads from inside and outside.
	var sx_values: Array[float] = [-1.0, 1.0]
	var sz_values: Array[float] = [-1.0, 1.0]
	for sx in sx_values:
		for sz in sz_values:
			var strip_pos := Vector3(sx * (DOOR_THICKNESS * 0.5 + 0.02), DOOR_HEIGHT * 0.5, sz * (_door_width * 0.5 - 0.24))
			var strip: MeshInstance3D = _add_box_mesh(_blocker, Vector3(0.035, DOOR_HEIGHT - 0.55, 0.07), strip_pos, _strip_mat, Vector3.ZERO, "Strip")
			strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Always-visible frame posts + lintel (no collision when the door is open).
	_add_box_mesh(_door_rig, Vector3(DOOR_THICKNESS + 0.26, DOOR_FRAME_HEIGHT, 0.28), Vector3(0.0, DOOR_FRAME_HEIGHT * 0.5, _door_width * 0.5 + 0.14), mat_steel, Vector3.ZERO, "FramePostA")
	_add_box_mesh(_door_rig, Vector3(DOOR_THICKNESS + 0.26, DOOR_FRAME_HEIGHT, 0.28), Vector3(0.0, DOOR_FRAME_HEIGHT * 0.5, -_door_width * 0.5 - 0.14), mat_steel, Vector3.ZERO, "FramePostB")
	_add_box_mesh(_door_rig, Vector3(DOOR_THICKNESS + 0.3, 0.26, _door_width + 0.56), Vector3(0.0, DOOR_FRAME_HEIGHT - 0.13, 0.0), mat_dark, Vector3.ZERO, "Lintel")
	# Status light on the outside face of the lintel.
	var outside_side: float = axis.dot(_outside_dir)
	if outside_side >= 0.0:
		outside_side = 1.0
	else:
		outside_side = -1.0
	var sig: MeshInstance3D = _add_box_mesh(_door_rig, Vector3(0.06, 0.1, _door_width * 0.5), Vector3(outside_side * (DOOR_THICKNESS * 0.5 + 0.2), DOOR_FRAME_HEIGHT - 0.13, 0.0), _status_mat, Vector3.ZERO, "StatusLight")
	sig.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# ---- Outside override console -------------------------------------------
	_console_rig = Node3D.new()
	_console_rig.name = "ConsoleRig"
	_console_rig.position = _world_to_local(_console_world_pos)
	_console_rig.rotation.y = atan2(-_outside_dir.z, _outside_dir.x)
	add_child(_console_rig)

	_panel_screen_mat = _make_material(Color(0.1, 0.3, 0.16), Color(0.3, 1.0, 0.5), 1.4, 0.3, 0.0)
	_panel_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_progress_mat = _make_material(Color(0.2, 0.85, 0.5), Color(0.3, 1.0, 0.55), 2.6, 0.3, 0.0)
	_progress_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_add_cylinder_mesh(_console_rig, 0.04, 0.055, CONSOLE_HEIGHT, Vector3(0.0, -CONSOLE_HEIGHT * 0.5, 0.0), mat_steel, Vector3.ZERO, "ConsolePole")
	_add_box_mesh(_console_rig, Vector3(0.36, 0.06, 0.36), Vector3(0.0, -CONSOLE_HEIGHT + 0.03, 0.0), mat_dark, Vector3.ZERO, "ConsoleBase")
	_add_box_mesh(_console_rig, Vector3(0.12, 0.66, 0.56), Vector3.ZERO, mat_dark, Vector3.ZERO, "ConsoleBody")
	_add_box_mesh(_console_rig, Vector3(0.04, 0.56, 0.46), Vector3(0.065, 0.0, 0.0), mat_steel, Vector3.ZERO, "ConsoleBezel")
	var screen_mi: MeshInstance3D = _add_box_mesh(_console_rig, Vector3(0.025, 0.26, 0.4), Vector3(0.085, -0.06, 0.0), _panel_screen_mat, Vector3.ZERO, "ConsoleScreen")
	screen_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# "OVERRIDE" legend faces the outside (+X of the console rig).
	var lbl := Label3D.new()
	lbl.name = "OverrideLabel"
	lbl.text = "OVERRIDE"
	lbl.font_size = 44
	lbl.pixel_size = 0.0032
	lbl.modulate = Color(1.0, 0.82, 0.55, 1.0)
	lbl.outline_size = 12
	lbl.outline_modulate = Color(0.02, 0.01, 0.01, 1.0)
	lbl.shaded = false
	lbl.position = Vector3(0.094, 0.2, 0.0)
	lbl.rotation.y = PI * 0.5
	_console_rig.add_child(lbl)

	# Hack progress bar (hidden unless a hack is running).
	_progress_bg = _add_box_mesh(_console_rig, Vector3(0.02, 0.064, 0.46), Vector3(0.08, -0.255, 0.0), mat_dark, Vector3.ZERO, "ProgressBg")
	_progress_fill = _add_box_mesh(_console_rig, Vector3(0.028, 0.052, 0.42), Vector3(0.095, -0.255, -0.21), _progress_mat, Vector3.ZERO, "ProgressFill")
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

	# Procedural audio (headless-safe: streams are null when headless).
	_slam_stream = _make_tone_stream(0.72, 96.0, 30.0, 0.95, 0.38)
	_open_stream = _make_tone_stream(0.42, 190.0, 85.0, 0.42, 0.22)
	_slam_player = _create_audio_player(_world_to_local(_door_center) + Vector3(0.0, 1.4, 0.0), 36.0, 6.0)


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
	_update_strip_material()


func _update_strip_material() -> void:
	if _strip_mat != null:
		if _closed:
			_strip_mat.albedo_color = Color(0.5, 0.06, 0.04)
			_strip_mat.emission = Color(1.0, 0.14, 0.08)
			_strip_mat.emission_energy_multiplier = 3.0
		else:
			_strip_mat.albedo_color = Color(0.08, 0.3, 0.14)
			_strip_mat.emission = Color(0.25, 1.0, 0.45)
			_strip_mat.emission_energy_multiplier = 1.1
	if _status_mat != null:
		if _closed:
			_status_mat.albedo_color = Color(0.5, 0.06, 0.04)
			_status_mat.emission = Color(1.0, 0.14, 0.08)
			_status_mat.emission_energy_multiplier = 2.6
		elif _cooldown > 0.0:
			_status_mat.albedo_color = Color(0.4, 0.28, 0.06)
			_status_mat.emission = Color(1.0, 0.65, 0.15)
			_status_mat.emission_energy_multiplier = 1.6
		else:
			_status_mat.albedo_color = Color(0.08, 0.3, 0.14)
			_status_mat.emission = Color(0.25, 1.0, 0.45)
			_status_mat.emission_energy_multiplier = 1.3


func _update_panel_visuals() -> void:
	if _panel_screen_mat != null:
		if _closed:
			_panel_screen_mat.albedo_color = Color(0.4, 0.06, 0.04)
			_panel_screen_mat.emission = Color(1.0, 0.2, 0.1)
			if _hack_visual_active:
				_panel_screen_mat.emission = Color(1.0, 0.72, 0.2)
			_panel_screen_mat.emission_energy_multiplier = 1.7
		else:
			_panel_screen_mat.albedo_color = Color(0.1, 0.3, 0.16)
			_panel_screen_mat.emission = Color(0.3, 1.0, 0.5)
			_panel_screen_mat.emission_energy_multiplier = 1.4
	if _progress_bg != null and is_instance_valid(_progress_bg):
		_progress_bg.visible = _hack_visual_active
	if _progress_fill != null and is_instance_valid(_progress_fill):
		_progress_fill.visible = _hack_visual_active
		var prog: float = clampf(_hack_visual_progress, 0.0, 1.0)
		_progress_fill.scale.z = maxf(0.001, prog)
		_progress_fill.position.z = -0.21 + 0.21 * prog


func _process(_delta: float) -> void:
	# Subtle emissive pulsing (visual only).
	if not _built:
		return
	var t: float = float(Time.get_ticks_msec())
	if _strip_mat != null and _closed:
		_strip_mat.emission_energy_multiplier = 2.8 + 0.7 * sin(t * 0.006)
	if _panel_screen_mat != null and _closed and _hack_visual_active:
		_panel_screen_mat.emission_energy_multiplier = 1.9 + 0.6 * sin(t * 0.014)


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
				_play_audio(_slam_player, _slam_stream)
			elif reason != "" and not _closed:
				_play_audio(_slam_player, _open_stream)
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
