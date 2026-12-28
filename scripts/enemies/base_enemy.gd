class_name BaseEnemy
extends CharacterBody3D
## Echo Descent — base hostile entity (host-authoritative AI + RPC scaffolding).
## Owned by EnemiesAndTrapsAgent. Contract: ROADMAP.md §5.12.
##
## Host simulates all AI and replicates state to clients (~10 Hz unreliable state +
## reliable events). Clients interpolate position/yaw and mirror flags; they never run AI.
## Offline editor/test runs behave as an authoritative host.

# ---- State IDs (networked) -------------------------------------------------
const STATE_IDLE := 0
const STATE_PATROL := 1
const STATE_INVESTIGATE := 2
const STATE_CHASE := 3
const STATE_ATTACK := 4
const STATE_FLEE := 5
const STATE_STUNNED := 6
const STATE_SPECIAL := 7
## Expansion M1 / lethality: Listener feeding on a dismembered victim (stationary, ignores noise).
const STATE_FEEDING := 8

const STATE_NAMES: Array[String] = ["idle", "patrol", "investigate", "chase", "attack", "flee", "stunned", "special", "feeding"]

# ---- Network flag bits -----------------------------------------------------
const FLAG_VISIBLE := 1
const FLAG_RADIO_HIJACK := 2
const FLAG_AGGRESSIVE := 4
const FLAG_SPEAKING := 8
## Expansion M1: chest lamp lit (Mimic mirrors its copied target's lamp on/off; replicated so
## clients toggle the disguise avatar's chest lamp + additive cone). Bit 5 = 16.
const FLAG_LAMP_ON := 16
## Expansion M2 / Gloam: the Gloam is currently lit by a player's chest lamp (darkness-blend
## reveal; replicated so clients brighten its per-instance materials). Bit 6 = 32.
const FLAG_GLOAM_LIT := 32

# ---- Tuning ----------------------------------------------------------------
const STATE_SEND_INTERVAL := 0.1
const NET_INTERP_SPEED := 14.0
const NET_YAW_INTERP_SPEED := 12.0
const GRAVITY := 18.0
const MAX_FALL_SPEED := 30.0
const BOUNDS_HALF_EXTENT := 300.0
const FALL_RESET_DEPTH := 10.0
const TURN_SPEED := 9.0
const ISOLATION_RADIUS := 8.0
const SIDESTEP_TRIGGER_STUCK := 0.35
const SIDESTEP_TIME := 0.55
const SIDESTEP_SETTLE := 0.25
const SIDESTEP_MIN_PROGRESS := 0.25
## After a sidestep ends, keep steering for this long, then check whether the body actually
## got closer to the waypoint it was stuck on. If not, the next sidestep tries the other side.
const SIDESTEP_VERIFY_DELAY := 0.4
const SIDESTEP_PROGRESS_EPS := 0.1
## While strafing, check this far ahead along the wanted direction: as soon as it is clear,
## end the sidestep early (so the body slips through the opening it just reached).
const SIDESTEP_CLEAR_PROBE := 0.4
## When a sidestep triggers, probe both perpendicular sides this far ahead and pick the open one.
const SIDESTEP_SIGN_PROBE := 0.65
## Door-aware steering: facility paths hand out corridor midpoints, so the straight line to the
## next waypoint can clip a doorway jamb (off-axis start, hero-room detour, prop beside a door).
## When the line ahead is blocked by a wall, walk to the doorway of the current room first and
## step through it instead of grinding along the wall.
const DOOR_STEER_PROBE := 2.0
const DOOR_APPROACH_RADIUS := 0.95
const DOOR_EXIT_LEAD := 1.6
## Corridor-side doorstep ring: a body standing in a doorway is up to ~0.7 m outside the room
## rectangle (radius + wall), still counts as being at that room's door.
const DOOR_ROOM_MARGIN := 0.9
const DOOR_MARGIN_DOOR_RADIUS := 2.45
## M5 fairness — floor-start spawn grace: a freshly spawned enemy holds position and does not
## acquire targets, commit to director ambush orders or attack for this long (host only). Direct
## damage or a stun wakes it immediately. Set `spawn_grace_time = 0` on an instance to opt out.
const SPAWN_GRACE_TIME := 7.0

@export var display_name: String = "Entity"
@export var max_health: float = 100.0
@export var move_speed: float = 3.5
@export var attack_damage: float = 20.0
@export var attack_range: float = 2.0
@export var attack_cooldown: float = 1.5
@export var stun_duration: float = 5.0
## Seconds of spawn grace applied when this enemy is set up (tests / special spawns may zero it).
@export var spawn_grace_time: float = SPAWN_GRACE_TIME

# ---- Public runtime state --------------------------------------------------
var enemy_id: String = ""
var spawn_floor: int = 1
var health: float = 100.0
var alive: bool = true
var state_id: int = STATE_IDLE
var net_flags: int = FLAG_VISIBLE
var target_peer: int = 0
var home_position: Vector3 = Vector3.ZERO

# ---- Internal state --------------------------------------------------------
var _initialized: bool = false
var _body_built: bool = false
var _setup_done: bool = false
var _home_from_tree: bool = false
var _host_mode: bool = true
var _reliable_flags_sent: int = -1
var _applied_visible: bool = true
var _state_dirty: bool = true
var _state_time: float = 0.0
var _attack_cd: float = 0.0
var _stun_time: float = 0.0
var _stun_immune_time: float = 0.0
var _stun_prev_state: int = STATE_IDLE
var _net_send_accum: float = STATE_SEND_INTERVAL
var _yaw_target: float = 0.0
var _net_target_pos: Vector3 = Vector3.ZERO
var _net_target_yaw: float = 0.0
var _has_net_state: bool = false

var _collision: CollisionShape3D = null
var _visual_root: Node3D = null

var _path: PackedVector3Array = PackedVector3Array()
var _path_index: int = 0
var _path_goal: Vector3 = Vector3.ZERO
var _path_timer: float = 0.0
var _path_has_goal: bool = false
var _stuck_time: float = 0.0
var _stuck_anchor: Vector3 = Vector3.ZERO
var _stuck_check_timer: float = 0.0
var _sidestep_timer: float = 0.0
var _sidestep_cooldown: float = 0.0
var _sidestep_sign: float = 1.0
var _sidestep_from: Vector3 = Vector3.ZERO
var _last_sidestep_failed: bool = false
var _sidestep_goal: Vector3 = Vector3.ZERO
var _sidestep_start_dist: float = 0.0
var _sidestep_verify_timer: float = 0.0

var _last_noise_pos: Vector3 = Vector3.ZERO
var _last_noise_loudness: float = 0.0
var _last_noise_peer: int = 0
var _last_noise_kind: String = ""
## Host-only countdown of the floor-start spawn grace (never ticks on clients).
var _spawn_grace_left: float = 0.0

# ---- Procedural animation / gait state (M6.5) --------------------------------
## Metres travelled per full gait cycle (one stride = phase advance of TAU); subclasses tune it.
@export var gait_stride_length: float = 1.35
## Gait phase advances ONLY with real horizontal distance travelled (RigAnimator.advance_phase):
## one full cycle = `gait_stride_length` metres. Host: authoritative; clients: advanced by their
## own interpolated displacement and snapped to the host's replicated phase on big drift/teleports.
var _gait_phase: float = 0.0
## Smoothed horizontal speed (m/s): host measures actual displacement per tick (blocked/stunned/
## dead => 0); clients derive it from the interpolated displacement each tick.
var _anim_speed: float = 0.0
## 0 = standing/rest pose, 1 = full gait blend (smoothed in _tick_anim_clock on all peers).
var _gait_blend: float = 0.0
## Local idle / pose clock (all peers, advanced in _process via _tick_anim_clock).
var _anim_time: float = 0.0
## Host-only: foot plants crossed so far (SFX / noise hook counter), incremented via _on_gait_step.
var _gait_steps: int = 0
## Last host position used to measure actual displacement.
var _anim_last_pos: Vector3 = Vector3.ZERO
## Clients: last gait snapshot from the host (authoritative phase + speed).
var _net_gait_phase: float = 0.0
var _net_gait_speed: float = 0.0
var _gait_sync_count: int = 0
## Cached rest transforms of animated rig parts: node -> {"pos": Vector3, "rot": Vector3}.
var _rig_rest: Dictionary = {}
## M6.5 audio: per-actor SFX router (set up by subclasses in _setup_enemy via _sfx_setup).
var _sfx: ActorSfx = null


# ===========================================================================
# Lifecycle
# ===========================================================================

func _enter_tree() -> void:
	add_to_group("enemies")


func _ready() -> void:
	add_to_group("enemies")
	_ensure_initialized()


func setup_enemy(new_enemy_id: String, spawn_floor_num: int) -> void:
	## Called by the facility before or after add_child(). Safe to call repeatedly.
	enemy_id = new_enemy_id
	spawn_floor = maxi(1, spawn_floor_num)
	max_health = maxf(1.0, max_health)
	health = max_health
	alive = true
	state_id = STATE_IDLE
	_state_time = 0.0
	net_flags = FLAG_VISIBLE
	_reliable_flags_sent = -1
	_applied_visible = true
	target_peer = 0
	_attack_cd = 0.0
	_spawn_grace_left = maxf(0.0, spawn_grace_time)
	_stun_time = 0.0
	_stun_immune_time = 0.0
	_stun_prev_state = STATE_IDLE
	_has_net_state = false
	_net_send_accum = STATE_SEND_INTERVAL
	_state_dirty = true
	_path = PackedVector3Array()
	_path_index = 0
	_path_has_goal = false
	_path_timer = 0.0
	_stuck_time = 0.0
	_stuck_check_timer = 0.0
	_sidestep_timer = 0.0
	_sidestep_cooldown = 0.0
	_sidestep_sign = 1.0
	_sidestep_from = Vector3.ZERO
	_last_sidestep_failed = false
	_sidestep_goal = Vector3.ZERO
	_sidestep_start_dist = 0.0
	_sidestep_verify_timer = 0.0
	_reset_gait_state()
	_setup_done = false
	if is_inside_tree():
		home_position = global_position
		_home_from_tree = true
		_ensure_initialized()


func _ensure_initialized() -> void:
	if not is_inside_tree():
		return
	if not _initialized:
		_initialized = true
		_body_built = true
		collision_layer = GameConfig.COLLISION_ENEMY
		collision_mask = GameConfig.LAYER_MASK_WORLD
		floor_max_angle = deg_to_rad(46.0)
		floor_snap_length = 0.3
		up_direction = Vector3.UP
		_build_collision()
		_visual_root = Node3D.new()
		_visual_root.name = "Visuals"
		add_child(_visual_root)
		_build_visuals(_visual_root)
		if not _home_from_tree:
			home_position = global_position
			_home_from_tree = true
		_stuck_anchor = global_position
		_net_target_pos = global_position
		_yaw_target = rotation.y
		_net_target_yaw = rotation.y
		_reset_gait_state()
		_host_mode = _compute_is_host()
		_spawn_grace_left = maxf(0.0, spawn_grace_time)
		net_flags = FLAG_VISIBLE
		_reliable_flags_sent = -1
		_applied_visible = true
		_apply_all_flags()
		_reliable_flags_sent = -1
	if not _setup_done:
		_setup_done = true
		_setup_enemy()


func _physics_process(delta: float) -> void:
	_ensure_initialized()
	if not _initialized or not _setup_done:
		return
	_host_mode = _compute_is_host()
	if _host_mode:
		_host_tick(delta)
	else:
		_client_tick(delta)


# ===========================================================================
# Virtuals (override in subclasses)
# ===========================================================================

func _setup_enemy() -> void:
	## Host-side initialization hook (called once the node is in the tree).
	pass


func _ai_tick(_delta: float) -> void:
	## Host-only AI tick. Not called while stunned or dead.
	_hold_position(_delta)


func _on_stunned(_duration: float) -> void:
	## Called on host and clients when a stun starts. Base freezes the body only.
	_stun_time = maxf(_stun_time, _duration)
	velocity.x = 0.0
	velocity.z = 0.0
	_anim_speed = 0.0
	_set_state(STATE_STUNNED)


func _on_stun_ended() -> void:
	## Host hook: stun finished, state has been restored to the pre-stun state.
	pass


func _can_be_stunned() -> bool:
	return alive and _has_flag(FLAG_VISIBLE)


func _build_collision() -> void:
	_collision = CollisionShape3D.new()
	_collision.name = "BodyShape"
	_collision.shape = _create_collision_shape()
	_collision.position = Vector3(0.0, _collision_center_y(), 0.0)
	add_child(_collision)


func _create_collision_shape() -> Shape3D:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.8
	return shape


func _collision_center_y() -> float:
	return 0.9


func _build_visuals(root: Node3D) -> void:
	## Default primitive visual: simple capsule torso with two dim eyes.
	var body_mat: StandardMaterial3D = _make_material(Color(0.2, 0.21, 0.24), Color(0, 0, 0), 0.0, 0.85, 0.05)
	_add_capsule(root, 0.36, 1.6, Vector3(0.0, 0.85, 0.0), body_mat)
	_add_eye(root, Vector3(-0.12, 1.32, -0.3), Color(1.0, 0.3, 0.2), 0.05, 3.0)
	_add_eye(root, Vector3(0.12, 1.32, -0.3), Color(1.0, 0.3, 0.2), 0.05, 3.0)


# ===========================================================================
# Public API
# ===========================================================================

func _in_spawn_grace() -> bool:
	## True while the floor-start grace is active (host only). Enemies in grace hold position and
	## do not acquire targets, commit to ambush orders or attack.
	return _spawn_grace_left > 0.0


func _wake_from_spawn_grace() -> void:
	## Direct damage or a stun ends the spawn grace immediately.
	_spawn_grace_left = 0.0


func _on_spawn_grace_tick(delta: float) -> void:
	## Host-only: called instead of _ai_tick while the floor-start grace is active. Drop target
	## locks and aggression, stand still. Subclasses may tick their non-aggressive timers here.
	target_peer = 0
	_set_flag(FLAG_AGGRESSIVE, false)
	velocity.x = 0.0
	velocity.z = 0.0
	_stuck_check_timer = 0.0
	_stuck_time = 0.0
	_gait_phase = 0.0
	_anim_speed = 0.0
	_apply_gravity_and_slide(delta)


func apply_noise(world_pos: Vector3, loudness: float, source_peer: int = 0, kind: String = "noise") -> void:
	## Called on the host (or via VoiceService dispatch) when a world noise event happens.
	if loudness <= 0.0 or not alive:
		return
	if not is_finite(loudness):
		return
	_last_noise_pos = world_pos
	_last_noise_loudness = loudness
	_last_noise_peer = source_peer
	_last_noise_kind = kind
	if not _is_host_mode():
		return
	if _in_spawn_grace():
		# Nothing acquires targets during the floor-start grace.
		return
	_on_noise_heard(world_pos, loudness, source_peer, kind)


func _on_noise_heard(_world_pos: Vector3, _loudness: float, _source_peer: int, _kind: String) -> void:
	pass


func request_stun(source_peer: int, origin: Vector3, direction: Vector3, reach: float) -> void:
	## Stun baton hit. Host/offline validates locally; clients forward to the host.
	if not alive:
		return
	if _is_host_mode():
		_host_validate_stun(source_peer, origin, direction, reach)
	elif _can_rpc():
		rpc_id(1, "_rpc_req_stun", source_peer, origin, direction, reach)


func apply_damage_from_host(amount: float, source_peer: int = 0) -> void:
	## Host-authoritative damage entry point (no player weapon uses this in M1, but
	## health, death replication and future weapons rely on it).
	if not _is_host_mode():
		return
	if not alive or amount <= 0.0 or not is_finite(amount):
		return
	# Direct damage wakes the enemy out of its floor-start spawn grace.
	_wake_from_spawn_grace()
	health = maxf(0.0, health - amount)
	_host_event("damaged", {"health": health, "max_health": max_health, "source_peer": source_peer, "amount": amount})
	if health <= 0.0:
		_host_die(source_peer)


func get_state_info() -> Dictionary:
	## Debug / test snapshot. Safe to call outside the scene tree.
	var pos: Vector3 = global_position if is_inside_tree() else position
	return {
		"enemy_id": enemy_id,
		"display_name": display_name,
		"health": health,
		"max_health": max_health,
		"alive": alive,
		"state_id": state_id,
		"state_name": state_name(state_id),
		"flags": net_flags,
		"visible": _has_flag(FLAG_VISIBLE),
		"aggressive": _has_flag(FLAG_AGGRESSIVE),
		"radio_hijack": _has_flag(FLAG_RADIO_HIJACK),
		"speaking": _has_flag(FLAG_SPEAKING),
		"position": pos,
		"home_position": home_position,
		"target_peer": target_peer,
		"enemy_class": _script_class_name(),
		"spawn_floor": spawn_floor,
		"host_mode": _is_host_mode(),
		"stunned": _stun_time > 0.0,
		"attack_cooldown_left": _attack_cd,
		"spawn_grace_left": _spawn_grace_left,
		"spawn_grace_time": spawn_grace_time,
		"gait_phase": _gait_phase,
		"anim_speed": _anim_speed,
		"gait_stride": gait_stride_length,
		"gait_blend": _gait_blend,
		"stepping": _anim_speed > 0.05,
		"gait_steps": _gait_steps,
		"net_gait_phase": _net_gait_phase,
		"net_gait_speed": _net_gait_speed,
		"gait_sync_count": _gait_sync_count,
	}


func set_net_visibility(visible_flag: bool) -> void:
	## Host helper: reliably toggles visual visibility + collision on all peers.
	if not _is_host_mode():
		return
	if not visible_flag:
		# Hidden (e.g. Lurker in its hide spot): stop the gait so it re-emerges from a clean phase.
		_gait_phase = 0.0
		_anim_speed = 0.0
		_gait_blend = 0.0
	if _set_flag(FLAG_VISIBLE, visible_flag):
		_broadcast_flags_reliable()
		_state_dirty = true
		_host_send_state()


# ===========================================================================
# Procedural animation / gait (M6.5) — shared by all enemies, host + clients
# ===========================================================================

func _reset_gait_state() -> void:
	_gait_phase = 0.0
	_anim_speed = 0.0
	_gait_blend = 0.0
	_gait_steps = 0
	_net_gait_phase = 0.0
	_net_gait_speed = 0.0
	_anim_last_pos = global_position if is_inside_tree() else position


func _on_gait_step(_count: int) -> void:
	## Virtual hook: one or more foot plants just landed (RigAnimator.step_crossed). Called on the
	## host (from _update_host_gait) AND on clients (from _update_client_gait) — i.e. exactly once
	## per peer — so gait/footstep cues (Listener clicks, Lurker skitter, ...) are deterministic
	## local SFX hooks. `_gait_steps` counts the plants on every peer.
	pass


# ---- SFX helpers (M6.5 audio: ArtAudio-backed, per-actor router in ActorSfx) ----------------

func _sfx_setup(seed_key: String) -> void:
	## Creates (or re-owns) this actor's SFX router; deterministic jitter seed from id/floor.
	if _sfx == null:
		_sfx = ActorSfx.new(self, seed_key + "|" + str(enemy_id) + "|" + str(spawn_floor))
	else:
		_sfx.set_owner(self)


func _sfx_pos(height: float = 1.2) -> Vector3:
	return global_position + Vector3(0.0, height, 0.0) if is_inside_tree() else position + Vector3(0.0, height, 0.0)


func _sfx_play(id: String, volume_db: float = -5.0, pitch: float = 1.0, max_distance: float = 24.0, pitch_jitter: float = 0.0, height: float = 1.2) -> bool:
	## One-shot spatial cue played locally on this peer (unknown ids / caps are suppressed).
	if _sfx == null:
		return false
	return _sfx.play(id, _sfx_pos(height), volume_db, pitch, max_distance, pitch_jitter)


func _sfx_rate(key: String, id: String, min_interval: float, volume_db: float = -5.0, pitch: float = 1.0, max_distance: float = 24.0, pitch_jitter: float = 0.0, height: float = 1.2) -> bool:
	## Rate-limited spatial cue (sparse idle / gait / hurt cues): at most one per `min_interval`.
	if _sfx == null:
		return false
	return _sfx.rate(key, id, min_interval, _sfx_pos(height), volume_db, pitch, max_distance, pitch_jitter)


func _sfx_prime(key: String) -> void:
	## Defers the first rate-limited cue for `key` by a full interval (sparse idle cues start quiet).
	if _sfx != null:
		_sfx.prime(key)


func _sfx_tick(delta: float) -> void:
	if _sfx != null:
		_sfx.tick(delta)


func get_sfx_stats() -> Dictionary:
	## Diagnostics / tests: {"played": {id: count}, "suppressed": {key: count}, "total": n,
	## "loops_active": [keys], "loop_starts": n, "loop_stops": n, "clock": seconds}.
	if _sfx == null:
		return {"played": {}, "suppressed": {}, "total": 0, "loops_active": [], "loop_starts": 0, "loop_stops": 0, "clock": 0.0}
	return _sfx.stats()


func _update_host_gait(delta: float) -> void:
	## Host: gait phase advances strictly with the real horizontal displacement of the body; the
	## measured speed drives the gait blend. Teleports reset cleanly, stun/death hold the limbs.
	if delta <= 0.0:
		return
	var pos: Vector3 = global_position
	var moved: float = _flat_distance(pos, _anim_last_pos)
	_anim_last_pos = pos
	if moved > 2.5:
		# Teleport / respawn / fall reset: face the new spot in the rest pose, no giant phase jump.
		_gait_phase = 0.0
		_anim_speed = 0.0
		return
	var inst_speed: float = clampf(moved / delta, 0.0, 14.0)
	if _stun_time > 0.0 or not alive:
		inst_speed = 0.0
	_anim_speed = RigAnimator.damp(_anim_speed, inst_speed, 14.0, delta)
	if inst_speed <= 0.0 and _anim_speed < 0.03:
		_anim_speed = 0.0
	var stride: float = maxf(0.2, gait_stride_length)
	if inst_speed > 0.05:
		var prev_phase: float = _gait_phase
		# speed * delta == moved, so the phase advances by exactly TAU * moved / stride.
		_gait_phase = RigAnimator.advance_phase(prev_phase, moved / delta, delta, stride)
		var crossed: int = RigAnimator.step_crossed(prev_phase, _gait_phase)
		if crossed > 0:
			_gait_steps += crossed
			_on_gait_step(crossed)


func _update_client_gait(delta: float, prev_pos: Vector3) -> void:
	## Client: derive movement speed from the interpolated position itself (no sliding, no
	## moonwalking) and advance the same distance-driven phase; resync to the host's replicated
	## phase only on large drift / teleports (or when both sides stand still).
	if delta <= 0.0:
		return
	var moved: float = _flat_distance(global_position, prev_pos)
	if moved > 2.5:
		_gait_phase = _net_gait_phase
		_anim_speed = 0.0
		return
	var inst_speed: float = clampf(moved / delta, 0.0, 14.0)
	if _stun_time > 0.0 or not alive or state_id == STATE_STUNNED:
		inst_speed = 0.0
	_anim_speed = RigAnimator.damp(_anim_speed, inst_speed, 14.0, delta)
	if inst_speed <= 0.0 and _anim_speed < 0.03:
		_anim_speed = 0.0
	var stride: float = maxf(0.2, gait_stride_length)
	if inst_speed > 0.05:
		# Foot-locked: the client phase advances by its OWN interpolated displacement. Normal
		# interpolation lag makes the host phase run slightly ahead, so only a genuine desync
		# (more than ~140 deg off, e.g. a missed respawn) snaps to the host's replicated phase.
		var prev_phase_c: float = _gait_phase
		_gait_phase = RigAnimator.advance_phase(_gait_phase, moved / delta, delta, stride)
		var crossed_c: int = RigAnimator.step_crossed(prev_phase_c, _gait_phase)
		if crossed_c > 0:
			_gait_steps += crossed_c
			_on_gait_step(crossed_c)
		var err: float = wrapf(_net_gait_phase - _gait_phase, -PI, PI)
		if absf(err) > 2.4:
			_gait_phase = _net_gait_phase
	elif inst_speed <= 0.0 and _net_gait_speed <= 0.05:
		# Standing still on both sides: hold the host's frozen phase.
		_gait_phase = _net_gait_phase
	elif _net_gait_speed > 0.05 and inst_speed <= 0.0:
		# Host is already stepping but this client has not started interpolating yet: line up on the
		# host's phase so the first step lands on the same foot.
		_gait_phase = _net_gait_phase


func _tick_anim_clock(delta: float) -> float:
	## All peers (called from _process): advances the local pose clock and returns the smoothed
	## gait blend in [0, 1] (0 = rest/idle when standing, 1 = full stride at walking speed+).
	_anim_time += delta
	_sfx_tick(delta)
	var want: float = clampf(_anim_speed / 1.1, 0.0, 1.0)
	if _stun_time > 0.0 or not alive or state_id == STATE_STUNNED:
		want = 0.0
	_gait_blend = RigAnimator.damp(_gait_blend, want, 9.0, delta)
	if want <= 0.0 and _gait_blend < 0.01:
		_gait_blend = 0.0
	return _gait_blend


func _rig_cache(part_name: String, art: Node3D) -> Node3D:
	## Caches the rest (position, rotation) of an animated rig node found by name under `art` and
	## returns it (null when absent, e.g. primitive fallback).
	var n: Node3D = null
	if art != null and is_instance_valid(art):
		n = ArtLibrary.find_part(art, part_name)
	if n != null:
		_rig_rest[n] = {"pos": n.position, "rot": n.rotation}
	return n


func _rig_rest_rot(node: Node3D) -> Vector3:
	if node != null and _rig_rest.has(node):
		return (_rig_rest[node] as Dictionary).get("rot", Vector3.ZERO) as Vector3
	return Vector3.ZERO


func _rig_rest_pos(node: Node3D) -> Vector3:
	if node != null and _rig_rest.has(node):
		return (_rig_rest[node] as Dictionary).get("pos", Vector3.ZERO) as Vector3
	return Vector3.ZERO


func _rig_apply(node: Node3D, rot_off: Vector3 = Vector3.ZERO, pos_off: Vector3 = Vector3.ZERO) -> void:
	## Sets a cached rig node to rest + additive offsets (rotation in radians, position in metres).
	## Calling it every frame guarantees the limb returns to rest when the offset goes to zero.
	if node == null or not is_instance_valid(node) or not _rig_rest.has(node):
		return
	var r: Dictionary = _rig_rest[node]
	node.rotation = (r["rot"] as Vector3) + rot_off
	node.position = (r["pos"] as Vector3) + pos_off


func _rig_reset(node: Node3D) -> void:
	_rig_apply(node, Vector3.ZERO, Vector3.ZERO)


func _script_class_name() -> String:
	var scr: Script = get_script() as Script
	if scr != null:
		var gn: String = str(scr.get_global_name())
		if gn != "":
			return gn
	return get_class()


static func state_name(id: int) -> String:
	var idx: int = clampi(id, 0, STATE_NAMES.size() - 1)
	return STATE_NAMES[idx]


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Watch its movement and listen for audio cues before it closes in.",
		"Use doorways and teammates to break its line of approach.",
	]
	return {
		"name": "Unclassified Anomaly",
		"category": "enemy",
		"lore": "An entity that has not been catalogued by the Field Manual. Whatever it is, it hunts by rules you have not learned yet.",
		"survival_tips": tips,
	}


func _get_bestiary_entry() -> Dictionary:
	return get_bestiary_entry()


# ===========================================================================
# Host simulation
# ===========================================================================

func _host_tick(delta: float) -> void:
	_attack_cd = maxf(0.0, _attack_cd - delta)
	if _stun_immune_time > 0.0:
		_stun_immune_time = maxf(0.0, _stun_immune_time - delta)
	if _sidestep_cooldown > 0.0:
		_sidestep_cooldown = maxf(0.0, _sidestep_cooldown - delta)
	if _sidestep_verify_timer > 0.0:
		_sidestep_verify_timer = maxf(0.0, _sidestep_verify_timer - delta)
		if _sidestep_verify_timer <= 0.0:
			# Deferred sidestep check: once normal steering resumed, did it get closer to the
			# waypoint we were stuck on? If not, the sidestep went the wrong way -> try the
			# other side next time (e.g. wall-hugging into a doorway jamb).
			if _flat_distance(global_position, _sidestep_goal) > _sidestep_start_dist - SIDESTEP_PROGRESS_EPS:
				_sidestep_sign = -_sidestep_sign
	# Floor-start spawn grace ticks on the host only (clients never decrement it).
	if _spawn_grace_left > 0.0:
		_spawn_grace_left = maxf(0.0, _spawn_grace_left - delta)
	_state_time += delta
	# Gait: host measures real horizontal displacement this tick (also while stunned/dead -> speed 0).
	_update_host_gait(delta)
	if not alive:
		_net_send_accum += delta
		if _net_send_accum >= STATE_SEND_INTERVAL:
			_net_send_accum = 0.0
			_host_send_state()
		return
	if _stun_time > 0.0:
		_stun_time -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		_stuck_check_timer = 0.0
		_stuck_time = 0.0
		_apply_gravity_and_slide(delta)
		if _stun_time <= 0.0:
			_stun_time = 0.0
			_stun_immune_time = 0.25
			var resume_state: int = _stun_prev_state
			if resume_state == STATE_STUNNED:
				resume_state = STATE_IDLE
			_set_state(resume_state)
			_stun_prev_state = STATE_IDLE
			_host_event("unstun", {})
			_on_stun_ended()
			_state_dirty = true
		_net_send_accum += delta
		if _net_send_accum >= STATE_SEND_INTERVAL or _state_dirty:
			_net_send_accum = 0.0
			_host_send_state()
			_state_dirty = false
		return
	if _spawn_grace_left > 0.0:
		_on_spawn_grace_tick(delta)
	else:
		_ai_tick(delta)
	# Smooth body yaw toward the AI's desired facing.
	if not is_equal_approx(rotation.y, _yaw_target):
		rotation.y = lerp_angle(rotation.y, _yaw_target, clampf(delta * TURN_SPEED, 0.0, 1.0))
	# Reliable flag sync whenever a flag bit changes (visibility, radio hijack, ...).
	if net_flags != _reliable_flags_sent:
		_broadcast_flags_reliable()
		_state_dirty = true
	_net_send_accum += delta
	if _net_send_accum >= STATE_SEND_INTERVAL or _state_dirty:
		_net_send_accum = 0.0
		_host_send_state()
		_state_dirty = false


func _host_die(source_peer: int) -> void:
	if not alive:
		return
	alive = false
	health = 0.0
	_stun_time = 0.0
	_anim_speed = 0.0
	_windup_reset_on_death()
	_set_flag(FLAG_VISIBLE, false)
	_set_flag(FLAG_AGGRESSIVE, false)
	velocity = Vector3.ZERO
	_host_event("death", {"source_peer": source_peer})
	_broadcast_flags_reliable()
	_state_dirty = true
	_host_send_state()


func _windup_reset_on_death() -> void:
	pass


func _host_validate_stun(source_peer: int, origin: Vector3, direction: Vector3, reach: float) -> void:
	if not alive or not _can_be_stunned():
		return
	if _stun_time > 0.0 or state_id == STATE_STUNNED or _stun_immune_time > 0.0:
		return
	if not origin.is_finite() or not direction.is_finite() or not is_finite(reach):
		return
	var safe_reach: float = clampf(reach, 0.5, 4.0)
	var to_me: Vector3 = global_position - origin
	to_me.y = 0.0
	var flat_dist: float = to_me.length()
	if flat_dist > safe_reach + 1.0:
		return
	var dir_flat := Vector3(direction.x, 0.0, direction.z)
	if dir_flat.length() > 0.01 and flat_dist > 0.35:
		if dir_flat.normalized().dot(to_me / flat_dist) < 0.2:
			return
	_host_apply_stun(stun_duration, source_peer)


func _host_apply_stun(duration: float, source_peer: int) -> void:
	if not alive:
		return
	if _stun_time > 0.0 or state_id == STATE_STUNNED:
		return
	# A stun wakes the enemy out of its floor-start spawn grace.
	_wake_from_spawn_grace()
	var dur: float = clampf(duration, 0.5, 10.0)
	_stun_prev_state = state_id
	_attack_cd = maxf(_attack_cd, 0.75)
	velocity.x = 0.0
	velocity.z = 0.0
	_host_event("stunned", {"duration": dur, "source_peer": source_peer})
	_state_dirty = true


# ===========================================================================
# Client mirror (no AI)
# ===========================================================================

func _client_tick(delta: float) -> void:
	_state_time += delta
	if _stun_time > 0.0:
		_stun_time = maxf(0.0, _stun_time - delta)
	if not _has_net_state:
		return
	var prev_pos: Vector3 = global_position
	var t: float = clampf(delta * NET_INTERP_SPEED, 0.0, 1.0)
	global_position = global_position.lerp(_net_target_pos, t)
	rotation.y = lerp_angle(rotation.y, _net_target_yaw, clampf(delta * NET_YAW_INTERP_SPEED, 0.0, 1.0))
	_update_client_gait(delta, prev_pos)


func _on_net_state_changed(_new_state: int) -> void:
	pass


func _apply_net_flags(flags: int) -> void:
	var changed: bool = flags != net_flags
	net_flags = flags
	var vis: bool = (flags & FLAG_VISIBLE) != 0
	if vis != _applied_visible:
		if not vis:
			# Hidden on every peer (hide spot / death): hold the rest phase for the next reveal.
			_gait_phase = 0.0
			_anim_speed = 0.0
		_apply_all_flags()
	elif changed:
		_on_flags_applied()


func _apply_all_flags() -> void:
	_apply_net_visibility(_has_flag(FLAG_VISIBLE))
	_on_flags_applied()


func _on_flags_applied() -> void:
	## Subclass hook: mirror flag-driven visuals (radio hijack, aggressive, speaking).
	pass


func _apply_net_visibility(vis: bool) -> void:
	_applied_visible = vis
	if _visual_root != null and is_instance_valid(_visual_root):
		_visual_root.visible = vis
	if _collision != null and is_instance_valid(_collision):
		_collision.set_deferred("disabled", not vis)
	collision_layer = GameConfig.COLLISION_ENEMY if vis else 0


func _on_enemy_event(_kind: String, _data: Dictionary) -> void:
	## Subclass hook for extra reliable event kinds (windup, attack, hidden, ...).
	pass


# ===========================================================================
# Events / RPCs
# ===========================================================================

func _handle_event(kind: String, data: Dictionary) -> void:
	match kind:
		"flags":
			net_flags = _as_int(data.get("flags", net_flags), net_flags)
			_apply_all_flags()
		"stunned":
			_on_stunned(_as_float(data.get("duration", stun_duration), stun_duration))
		"unstun":
			_stun_time = 0.0
		"death":
			alive = false
			health = 0.0
			_stun_time = 0.0
			_anim_speed = 0.0
			velocity = Vector3.ZERO
			_apply_all_flags()
		_:
			pass
	_on_enemy_event(kind, data)


func _host_event(kind: String, data: Dictionary = {}) -> void:
	## Host: runs the local handler and (if online) mirrors it reliably to clients.
	_handle_event(kind, data)
	if _can_rpc():
		rpc("_rpc_enemy_event", kind, data)


func _broadcast_flags_reliable() -> void:
	_reliable_flags_sent = net_flags
	_host_event("flags", {"flags": net_flags})


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_enemy_state(pos: Vector3, yaw: float, new_state: int, flags: int) -> void:
	var jumped: bool = _has_net_state and _net_target_pos.distance_to(pos) > 3.0
	_net_target_pos = pos
	_net_target_yaw = yaw
	if not _has_net_state and global_position.distance_to(pos) > 25.0:
		global_position = pos
		rotation.y = yaw
		_gait_phase = _net_gait_phase
		_anim_speed = 0.0
	elif jumped:
		# Teleport / repositioning snapshot: restart the gait from the host's phase (no moonwalk).
		_gait_phase = _net_gait_phase
		_anim_speed = 0.0
	_has_net_state = true
	if state_id != new_state:
		state_id = new_state
		_state_time = 0.0
		if new_state == STATE_STUNNED or new_state == STATE_FEEDING:
			_anim_speed = 0.0
		_on_net_state_changed(new_state)
	_apply_net_flags(flags)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_enemy_gait(phase: float, speed: float) -> void:
	## Compact gait snapshot (10 Hz, 2 floats, unreliable-ordered): the host's distance-driven
	## walk-cycle phase [0, TAU) and smoothed horizontal speed (m/s). Clients render their own
	## foot-locked phase from interpolated displacement and only snap to this on large drift.
	if not is_finite(phase) or not is_finite(speed):
		return
	_net_gait_phase = fposmod(phase, TAU)
	_net_gait_speed = clampf(speed, 0.0, 14.0)
	_gait_sync_count += 1
	if not _has_net_state:
		_gait_phase = _net_gait_phase


@rpc("authority", "call_remote", "reliable")
func _rpc_enemy_event(kind: String, data: Dictionary) -> void:
	_handle_event(kind, data)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_stun(_source_peer: int, origin: Vector3, direction: Vector3, reach: float) -> void:
	if not _is_host_mode():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0:
		return
	_host_validate_stun(sender, origin, direction, reach)


func _host_send_state() -> void:
	if not _can_rpc():
		return
	rpc("_rpc_enemy_state", global_position, rotation.y, state_id, net_flags)
	# Compact gait snapshot (2 floats) so clients stay in step without sliding.
	rpc("_rpc_enemy_gait", _gait_phase, _anim_speed)


# ===========================================================================
# Movement helpers (host)
# ===========================================================================

func _set_state(new_state: int) -> void:
	if state_id != new_state:
		state_id = new_state
		_state_time = 0.0
		_state_dirty = true


func _set_flag(bit: int, on: bool) -> bool:
	var old: int = net_flags
	if on:
		net_flags = net_flags | bit
	else:
		net_flags = net_flags & ~bit
	return net_flags != old


func _has_flag(bit: int) -> bool:
	return (net_flags & bit) != 0


func _face_point(world_pos: Vector3) -> void:
	var d: Vector3 = world_pos - global_position
	d.y = 0.0
	if d.length_squared() > 0.0004:
		_yaw_target = atan2(-d.x, -d.z)


func _face_dir(dir: Vector3) -> void:
	var d := Vector3(dir.x, 0.0, dir.z)
	if d.length_squared() > 0.0004:
		_yaw_target = atan2(-d.x, -d.z)


func _hold_position(delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	_stuck_check_timer = 0.0
	_stuck_time = 0.0
	_sidestep_timer = 0.0
	_sidestep_verify_timer = 0.0
	_apply_gravity_and_slide(delta)


func _move_towards(target_pos: Vector3, speed: float, delta: float, stop_distance: float = 0.6, use_path: bool = true, face_move_dir: bool = true) -> void:
	## Steering helper: path-follows via facility.get_floor_path() when available, otherwise
	## steers directly. Applies gravity + move_and_slide(); un-wedges stuck bodies by sidestepping.
	var pos: Vector3 = global_position
	var flat_target := Vector3(target_pos.x, pos.y, target_pos.z)
	var to_target := flat_target - pos
	to_target.y = 0.0
	var dist: float = to_target.length()
	if dist <= stop_distance or speed <= 0.0:
		velocity.x = 0.0
		velocity.z = 0.0
		if face_move_dir and dist > 0.05:
			_face_point(flat_target)
		_stuck_check_timer = 0.0
		_stuck_time = 0.0
		_apply_gravity_and_slide(delta)
		return
	var step_target: Vector3 = flat_target
	if use_path:
		step_target = _path_next_waypoint(flat_target, delta)
	var dir: Vector3 = step_target - pos
	dir.y = 0.0
	if dir.length() < 0.08:
		dir = to_target
	if dir.length() < 0.001:
		velocity.x = 0.0
		velocity.z = 0.0
		_apply_gravity_and_slide(delta)
		return
	dir = dir.normalized()
	# Corner un-wedging: after being stuck briefly, strafe sideways for a moment so the
	# body slides around door jambs / prop corners instead of pushing straight into them.
	var move_dir: Vector3 = dir
	var sidestep_started: bool = false
	if _sidestep_timer > 0.0:
		move_dir = Vector3(-dir.z, 0.0, dir.x) * _sidestep_sign
	elif _stuck_time >= SIDESTEP_TRIGGER_STUCK and _sidestep_cooldown <= 0.0:
		# Pick the side that is actually open: probe both perpendicular candidates and prefer the
		# unblocked one (at a doorway jamb the side toward the opening is free, the other is wall).
		var perp_step := Vector3(-dir.z, 0.0, dir.x)
		var probe_a: bool = test_move(global_transform, perp_step * SIDESTEP_SIGN_PROBE)
		var probe_b: bool = test_move(global_transform, -perp_step * SIDESTEP_SIGN_PROBE)
		if probe_a != probe_b:
			_sidestep_sign = 1.0 if not probe_a else -1.0
			_last_sidestep_failed = false
		elif _last_sidestep_failed:
			_sidestep_sign = -_sidestep_sign
			_last_sidestep_failed = false
		_sidestep_timer = SIDESTEP_TIME
		_sidestep_cooldown = SIDESTEP_TIME + SIDESTEP_SETTLE + 0.6
		_sidestep_from = pos
		_sidestep_goal = Vector3(step_target.x, pos.y, step_target.z)
		_sidestep_start_dist = _flat_distance(pos, _sidestep_goal)
		_sidestep_verify_timer = 0.0
		_stuck_time = 0.0
		_stuck_check_timer = 0.0
		_path_timer = 0.0
		move_dir = Vector3(-dir.z, 0.0, dir.x) * _sidestep_sign
		sidestep_started = true
	if _sidestep_timer > 0.0:
		_sidestep_timer -= delta
		if not sidestep_started and _sidestep_timer > 0.0 and _sidestep_timer < SIDESTEP_TIME - 0.1:
			# Wall-following stop: once the wanted direction ahead is free again, resume normal
			# steering instead of strafing past the opening / around the corner.
			if not test_move(global_transform, dir * SIDESTEP_CLEAR_PROBE):
				_sidestep_timer = 0.0
				move_dir = dir
		if _sidestep_timer <= 0.0:
			_sidestep_timer = 0.0
			_last_sidestep_failed = _flat_distance(global_position, _sidestep_from) < SIDESTEP_MIN_PROGRESS
			if not _last_sidestep_failed:
				# Moved, but maybe the wrong way: judge progress after steering resumes.
				_sidestep_verify_timer = SIDESTEP_VERIFY_DELAY
			_stuck_time = 0.0
			_stuck_check_timer = 0.0
			_stuck_anchor = global_position
			_path_timer = 0.0
	velocity.x = move_dir.x * speed
	velocity.z = move_dir.z * speed
	if face_move_dir:
		_yaw_target = atan2(-dir.x, -dir.z)
	_apply_gravity_and_slide(delta)
	_track_stuck(delta, speed)


func _apply_gravity_and_slide(delta: float) -> void:
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y = maxf(velocity.y - GRAVITY * delta, -MAX_FALL_SPEED)
	move_and_slide()
	_constrain_to_bounds()


func _constrain_to_bounds() -> void:
	## Keeps falling or runaway bodies near their home position.
	var pos: Vector3 = global_position
	if pos.y < home_position.y - FALL_RESET_DEPTH:
		global_position = home_position + Vector3(0.0, 0.2, 0.0)
		velocity = Vector3.ZERO
		_path_timer = 0.0
		return
	var dx: float = pos.x - home_position.x
	var dz: float = pos.z - home_position.z
	if absf(dx) > BOUNDS_HALF_EXTENT or absf(dz) > BOUNDS_HALF_EXTENT:
		global_position.x = home_position.x + clampf(dx, -BOUNDS_HALF_EXTENT, BOUNDS_HALF_EXTENT)
		global_position.z = home_position.z + clampf(dz, -BOUNDS_HALF_EXTENT, BOUNDS_HALF_EXTENT)


func _track_stuck(delta: float, speed: float) -> void:
	## Detects blocked movement so AI can repath/abandon instead of grinding into walls.
	if _stuck_check_timer <= 0.0:
		_stuck_anchor = global_position
		_stuck_check_timer = 0.4
		return
	_stuck_check_timer -= delta
	if _stuck_check_timer <= 0.0:
		var moved: float = _flat_distance(global_position, _stuck_anchor)
		if moved < maxf(0.04, speed * 0.1):
			_stuck_time += 0.4
			_path_timer = 0.0
		else:
			_stuck_time = 0.0
		_stuck_anchor = global_position
		_stuck_check_timer = 0.4


func _path_next_waypoint(goal: Vector3, delta: float) -> Vector3:
	## Uses facility.get_floor_path() (alias find_path()) when the scene exposes it.
	## Empty/failed paths fall back to the direct goal.
	_path_timer = maxf(0.0, _path_timer - delta)
	var need_refresh: bool = (not _path_has_goal) or _path.is_empty() or _path_goal.distance_to(goal) > 1.5 or _path_timer <= 0.0
	if need_refresh:
		_path_timer = 0.7
		_path_goal = goal
		_path_has_goal = true
		_path_index = 0
		_path = PackedVector3Array()
		var facility: Node = _get_facility_node()
		if facility != null:
			# Facility exposes get_floor_path(from, to) (alias find_path); never Node.get_path().
			var res: Variant = null
			var goal_query: Vector3 = goal + Vector3(0.0, 0.05, 0.0)
			if facility.has_method("get_floor_path"):
				res = facility.call("get_floor_path", global_position, goal_query)
			elif facility.has_method("find_path"):
				res = facility.call("find_path", global_position, goal_query)
			if res is PackedVector3Array:
				var raw_path: PackedVector3Array = res
				if raw_path.size() > 64:
					raw_path = raw_path.slice(0, 64)
				var cleaned := PackedVector3Array()
				for i in raw_path.size():
					var pt: Vector3 = raw_path[i]
					if is_finite(pt.x) and is_finite(pt.y) and is_finite(pt.z):
						cleaned.append(pt)
				_path = cleaned
	if _path.is_empty():
		return goal
	var pos: Vector3 = global_position
	var guard: int = 0
	while _path_index < _path.size() - 1 and guard < 64:
		guard += 1
		var wp0: Vector3 = _path[_path_index]
		var d0: float = Vector2(wp0.x - pos.x, wp0.z - pos.z).length()
		if d0 <= 0.75:
			_path_index += 1
		else:
			break
	var wp: Vector3 = _path[_path_index]
	var wp_flat := Vector3(wp.x, pos.y, wp.z)
	var door_target: Vector3 = _door_steer_override(pos, wp_flat)
	if door_target != Vector3.INF:
		return door_target
	return wp_flat


func _door_steer_override(pos: Vector3, wp_pos: Vector3) -> Vector3:
	## Returns a doorway steer target when the straight line to the next waypoint is blocked by a
	## wall, or Vector3.INF when the normal waypoint steering should be used. Only applies inside a
	## room of the facility plan (MockFacility / arenas without a plan keep the plain waypoints).
	var to_wp: Vector3 = wp_pos - pos
	to_wp.y = 0.0
	var dist: float = to_wp.length()
	if dist < 0.6:
		return Vector3.INF
	var dir: Vector3 = to_wp / dist
	if not test_move(global_transform, dir * minf(dist, DOOR_STEER_PROBE)):
		return Vector3.INF
	var plan: Dictionary = _get_facility_plan()
	if plan.is_empty():
		return Vector3.INF
	var rooms: Array = plan.get("rooms", []) as Array
	var rid: int = _find_plan_room_index(plan, pos)
	if rid < 0 or rid >= rooms.size():
		return Vector3.INF
	var room: Dictionary = rooms[rid] as Dictionary
	# A waypoint inside the same room means a prop/corner is in the way: normal steering + sidestep.
	if _plan_point_in_room(room, wp_pos):
		return Vector3.INF
	var edges: Array = room.get("edges", []) as Array
	if edges.is_empty():
		return Vector3.INF
	# In the corridor-side doorstep ring only steer through a door when we are actually standing
	# at one of this room's doorways (not while simply walking along the corridor beside a wall).
	var in_margin_ring: bool = not _plan_point_in_room(room, pos)
	var best: Vector3 = Vector3.ZERO
	var best_score: float = INF
	for e_v in edges:
		var e: Dictionary = e_v as Dictionary
		var ds: Vector3 = e.get("door_self", Vector3.ZERO) as Vector3
		var do: Vector3 = e.get("door_other", Vector3.ZERO) as Vector3
		var ds_f := Vector3(ds.x, pos.y, ds.z)
		# Door axis: door_self (room side) -> door_other (corridor side).
		var axis := Vector3(do.x - ds.x, 0.0, do.z - ds.z)
		var axis_len: float = axis.length()
		if axis_len < 0.05:
			continue
		axis /= axis_len
		var d_pos: float = _flat_distance(pos, ds_f)
		# Step through the opening: leaving the room goes outward (+axis); from the corridor-side
		# doorstep ring head to whichever side of the door the waypoint is on.
		var through: Vector3 = axis
		if in_margin_ring:
			var wp_side: float = (wp_pos.x - ds_f.x) * axis.x + (wp_pos.z - ds_f.z) * axis.z
			through = axis if wp_side >= 0.0 else -axis
		var exit_pt: Vector3 = ds_f + through * DOOR_EXIT_LEAD
		var score: float = INF
		if in_margin_ring:
			# At a doorstep from the corridor: enter by the nearest door (and only if it is close).
			if d_pos > DOOR_MARGIN_DOOR_RADIUS:
				continue
			score = d_pos
		else:
			# Inside the room: go to the door that leads to the waypoint (standing on its far side
			# after stepping through must not pull us back out the way we came).
			score = d_pos + DOOR_EXIT_LEAD + _flat_distance(exit_pt, wp_pos)
		if score < best_score:
			best_score = score
			if d_pos <= DOOR_APPROACH_RADIUS:
				# Aligned with the opening: step through it to the far side of the wall.
				best = exit_pt
			else:
				best = ds_f
	if best_score == INF:
		return Vector3.INF
	return best


func _get_facility_plan() -> Dictionary:
	var facility: Node = _get_facility_node()
	if facility == null:
		return {}
	var pv: Variant = null
	if facility.has_method("get_plan"):
		pv = facility.call("get_plan")
	if not (pv is Dictionary):
		pv = facility.get("plan")
	if pv is Dictionary:
		return pv as Dictionary
	return {}


func _find_plan_room_index(plan: Dictionary, pos: Vector3) -> int:
	## Room of the facility plan whose rectangle (plus a small door-threshold margin) holds `pos`;
	## -1 for corridors / outside.
	var rooms: Array = plan.get("rooms", []) as Array
	var found: int = -1
	var found_excess: float = INF
	for i in rooms.size():
		var r: Dictionary = rooms[i] as Dictionary
		var c: Vector3 = r.get("center", Vector3.ZERO) as Vector3
		var sz: Vector2 = r.get("size", Vector2(8.0, 8.0)) as Vector2
		var dx: float = absf(pos.x - c.x)
		var dz: float = absf(pos.z - c.z)
		if dx <= sz.x * 0.5 + DOOR_ROOM_MARGIN and dz <= sz.y * 0.5 + DOOR_ROOM_MARGIN:
			var excess: float = maxf(0.0, dx - sz.x * 0.5) + maxf(0.0, dz - sz.y * 0.5)
			if excess < found_excess - 0.0001:
				found_excess = excess
				found = i
	return found


func _plan_point_in_room(room: Dictionary, pt: Vector3) -> bool:
	var c: Vector3 = room.get("center", Vector3.ZERO) as Vector3
	var sz: Vector2 = room.get("size", Vector2(8.0, 8.0)) as Vector2
	return absf(pt.x - c.x) <= sz.x * 0.5 + 0.1 and absf(pt.z - c.z) <= sz.y * 0.5 + 0.1


func _node_exposes_floor_path(node: Node) -> bool:
	return node.has_method("get_floor_path") or node.has_method("find_path")


func _get_facility_node() -> Node:
	if not is_inside_tree():
		return null
	for n in get_tree().get_nodes_in_group("facility_map"):
		if n != null and is_instance_valid(n) and _node_exposes_floor_path(n):
			return n
	var gs: Node = _autoload_node("GameSession")
	if gs != null:
		var root_v: Variant = gs.get("current_scene_root")
		if root_v is Node and is_instance_valid(root_v) and _node_exposes_floor_path(root_v as Node):
			return root_v as Node
	return null


func _apply_vertical_only(delta: float) -> void:
	## Move with current horizontal velocity + gravity (no steer).
	_apply_gravity_and_slide(delta)


# ===========================================================================
# Player / combat helpers (host)
# ===========================================================================

func _get_living_players() -> Array[Node]:
	var out: Array[Node] = []
	if not is_inside_tree():
		return out
	for n in get_tree().get_nodes_in_group("players"):
		if n == null or not is_instance_valid(n) or not (n is Node3D):
			continue
		if _is_player_alive(n):
			out.append(n)
	return out


func _is_player_in_lift_hide_room(p: Node) -> bool:
	## True when `p` is standing inside the Airlock Elevator lift vestibule (the enclosed lift-car
	## hide room around the elevator arch). That vestibule is a HIDE ROOM: enemies cannot perceive,
	## target, hear-as-a-target or attack units inside it; stepping out makes them targetable
	## again. Never errors when the facility is absent or lacks the hiding query (returns false).
	if p == null or not is_instance_valid(p):
		return false
	if not is_inside_tree() or not p.is_inside_tree() or not (p is Node3D):
		return false
	var facility: Node = null
	var tree: SceneTree = get_tree()
	if tree != null:
		facility = tree.get_first_node_in_group("facility_map")
	if facility == null or not is_instance_valid(facility):
		# Fallback: the active scene root registered with the /root/GameSession autoload.
		var gs: Node = _autoload_node("GameSession")
		if gs != null:
			var root_v: Variant = gs.get("current_scene_root")
			if root_v is Node and is_instance_valid(root_v) and (root_v as Node).is_inside_tree():
				facility = root_v as Node
	if facility == null or not is_instance_valid(facility):
		return false
	if not facility.has_method("is_point_in_lift_room"):
		return false
	var res: Variant = facility.call("is_point_in_lift_room", (p as Node3D).global_position)
	return res is bool and bool(res)


func _is_player_alive(p: Node) -> bool:
	## Single choke point for player target/attack validity across all enemy kinds: a unit is a
	## valid target only while its `alive` flag is true AND it is not hidden inside the lift
	## vestibule hide room (see `_is_player_in_lift_hide_room`).
	if p == null or not is_instance_valid(p):
		return false
	var av: Variant = p.get("alive")
	if av is bool and not bool(av):
		return false
	# Alive (or no alive flag): a player standing inside the lift vestibule hides from every enemy.
	if _is_player_in_lift_hide_room(p):
		return false
	return true


# ---- Chest lamp helpers (Expansion M1: the handheld flashlight item is gone; the chest lamp
# ---- is the only player light, owned by PlayerController) ------------------------------------

func _player_lamp_active(p: Node) -> bool:
	## True when a living player's chest lamp is on with charge. Prefers the PlayerController API
	## `is_flashlight_active()` (flashlight_on and battery > 0 and alive) and falls back to the
	## `flashlight_on` + `flashlight_battery` properties.
	if p == null or not is_instance_valid(p) or not _is_player_alive(p):
		return false
	if p.has_method("is_flashlight_active"):
		var v: Variant = p.call("is_flashlight_active")
		if v is bool:
			return bool(v)
	var on_v: Variant = p.get("flashlight_on")
	var on: bool = on_v is bool and bool(on_v)
	if not on:
		return false
	var bat_v: Variant = p.get("flashlight_battery")
	if bat_v is float or bat_v is int:
		return float(bat_v) > 0.0
	return true


func _player_lamp_range(p: Node, fallback: float = 12.0) -> float:
	## Chest-lamp beam range of a player (PlayerController.get_light_range(), else `light_range`).
	if p != null and is_instance_valid(p):
		if p.has_method("get_light_range"):
			var v: Variant = p.call("get_light_range")
			if (v is float or v is int) and is_finite(float(v)) and float(v) > 0.0:
				return float(v)
		var rv: Variant = p.get("light_range")
		if (rv is float or rv is int) and is_finite(float(rv)) and float(rv) > 0.0:
			return float(rv)
	return fallback


func _is_player_crouched(p: Node) -> bool:
	if p == null or not is_instance_valid(p):
		return false
	var cv: Variant = p.get("crouched")
	if cv is bool and bool(cv):
		return true
	var c2: Variant = p.get("crouching")
	if c2 is bool and bool(c2):
		return true
	if p.has_method("is_crouched"):
		var c3: Variant = p.call("is_crouched")
		if c3 is bool and bool(c3):
			return true
	return false


func _player_chest_pos(p: Node, crouched: bool = false) -> Vector3:
	## World position of a player's chest-lamp housing (the beam origin the Watcher/Lurker watch).
	if p is Node3D:
		var pp: Vector3 = (p as Node3D).global_position
		return pp + Vector3(0.0, 0.85 if crouched else 1.2, 0.0)
	return Vector3.ZERO


func _peer_of(p: Node) -> int:
	if p == null or not is_instance_valid(p):
		return 0
	var pid: Variant = p.get("peer_id")
	if pid is int:
		return int(pid)
	if pid is float:
		return int(pid)
	return 0


func _get_player_by_peer(peer_id: int) -> Node:
	if peer_id <= 0 or not is_inside_tree():
		return null
	for n in get_tree().get_nodes_in_group("players"):
		if n == null or not is_instance_valid(n):
			continue
		if _peer_of(n) == peer_id:
			return n
	return null


func _is_player_isolated(target: Node, isolation_dist: float = ISOLATION_RADIUS) -> bool:
	return _is_isolated_among(target, _get_living_players(), isolation_dist)


func _is_isolated_among(target: Node, candidates: Array[Node], isolation_dist: float = ISOLATION_RADIUS) -> bool:
	if target == null or not is_instance_valid(target) or not (target is Node3D):
		return false
	var tpos: Vector3 = (target as Node3D).global_position
	for other in candidates:
		if other == target or other == null or not is_instance_valid(other) or not (other is Node3D):
			continue
		var opos: Vector3 = (other as Node3D).global_position
		if Vector2(opos.x - tpos.x, opos.z - tpos.z).length() < isolation_dist:
			return false
	return true


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _try_attack(target: Node, _delta: float = 0.0, range_mult: float = 1.0) -> bool:
	## Performs an immediate melee attack if target is in range and cooldown is ready.
	## Returns true only when an attack was actually executed.
	if _spawn_grace_left > 0.0:
		return false
	if target == null or not is_instance_valid(target) or not (target is Node3D):
		return false
	if not _is_player_alive(target):
		return false
	var tpos: Vector3 = (target as Node3D).global_position
	if _flat_distance(global_position, tpos) > attack_range * range_mult:
		return false
	if _attack_cd > 0.0:
		return false
	_attack_cd = attack_cooldown
	_face_point(tpos)
	_perform_attack(target)
	_on_attack_performed(target)
	return true


func _perform_attack(target: Node) -> void:
	if target == null or not is_instance_valid(target):
		return
	if target.has_method("apply_damage_from_host"):
		target.call("apply_damage_from_host", attack_damage, display_name)
	_host_event("attack", {"target_peer": _peer_of(target), "damage": attack_damage, "hit": true})


func _on_attack_performed(_target: Node) -> void:
	pass


func _try_attack_nearest_in_range() -> bool:
	if _spawn_grace_left > 0.0 or _attack_cd > 0.0:
		return false
	for p in _get_living_players():
		if _try_attack(p):
			return true
	return false


func _has_clear_los(from: Vector3, to: Vector3) -> bool:
	## World-only (layer 1) raycast. Returns true when nothing blocks the segment.
	if not is_inside_tree():
		return true
	var world: World3D = get_world_3d()
	if world == null:
		return true
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return true
	var params := PhysicsRayQueryParameters3D.create(from, to, GameConfig.COLLISION_WORLD)
	params.collide_with_areas = false
	params.collide_with_bodies = true
	params.hit_from_inside = false
	var exclude: Array[RID] = [get_rid()]
	params.exclude = exclude
	var hit: Dictionary = space.intersect_ray(params)
	return hit.is_empty()


# ===========================================================================
# Visual primitive helpers
# ===========================================================================

func _make_material(color: Color, emission: Color = Color(0.0, 0.0, 0.0), emission_energy: float = 0.0, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	return m


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, mesh_name: String = "Box") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _add_capsule(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, mesh_name: String = "Capsule") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = maxf(height, radius * 2.0)
	mesh.radial_segments = 10
	mesh.rings = 4
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node3D, top_radius: float, bottom_radius: float, height: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, mesh_name: String = "Cylinder") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _add_sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, scale_vec: Vector3 = Vector3.ONE, mesh_name: String = "Sphere") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_vec
	parent.add_child(mi)
	return mi


func _add_eye(parent: Node3D, pos: Vector3, color: Color, radius: float = 0.055, energy: float = 3.5, mesh_name: String = "Eye") -> MeshInstance3D:
	var mat: StandardMaterial3D = _make_material(color.darkened(0.2), color, energy, 0.3, 0.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi: MeshInstance3D = _add_sphere(parent, radius, pos, mat, Vector3.ONE, mesh_name)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# ===========================================================================
# Host / network detection
# ===========================================================================

func _is_host_mode() -> bool:
	## Offline (no NetworkManager / not online) counts as local host.
	var nm: Node = _autoload_node("NetworkManager")
	if nm == null or not nm.has_method("is_online") or not nm.has_method("is_host"):
		return true
	var online_v: Variant = nm.call("is_online")
	if not (online_v is bool) or not bool(online_v):
		return true
	var host_v: Variant = nm.call("is_host")
	if host_v is bool:
		return bool(host_v)
	return true


func _compute_is_host() -> bool:
	if _is_host_mode():
		return true
	# Offline / no network manager always simulates locally.
	return false


func _can_rpc() -> bool:
	if not is_inside_tree():
		return false
	var nm: Node = _autoload_node("NetworkManager")
	if nm == null or not nm.has_method("is_online"):
		return false
	var online_v: Variant = nm.call("is_online")
	if not (online_v is bool) or not bool(online_v):
		return false
	return multiplayer.has_multiplayer_peer()


func _autoload_node(aname: String) -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var root_node: Window = (loop as SceneTree).root
		if root_node != null:
			return root_node.get_node_or_null(aname)
	return null


# ===========================================================================
# Variant safety helpers
# ===========================================================================

static func _as_int(value: Variant, fallback: int = 0) -> int:
	if value is int:
		return int(value)
	if value is float:
		return int(value)
	if value is bool:
		return 1 if bool(value) else 0
	return fallback


static func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is float or value is int:
		return float(value)
	return fallback


static func _as_bool(value: Variant, fallback: bool = false) -> bool:
	if value is bool:
		return bool(value)
	if value is int or value is float:
		return float(value) != 0.0
	return fallback


static func _as_string(value: Variant, fallback: String = "") -> String:
	if value is String:
		return value as String
	if value is StringName:
		return str(value)
	return fallback


static func _as_vec3(value: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Vector3:
		return value as Vector3
	if value is Vector2:
		var v2: Vector2 = value as Vector2
		return Vector3(v2.x, 0.0, v2.y)
	return fallback


static func _as_color(value: Variant, fallback: Color = Color(0.25, 0.4, 0.62)) -> Color:
	if value is Color:
		return value as Color
	if value is String and (value as String) != "":
		return Color.from_string(value as String, fallback)
	return fallback
