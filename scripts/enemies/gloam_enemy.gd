class_name GloamEnemy
extends BaseEnemy
## Echo Descent — The Gloam: slow, relentless darkness stalker.
##
## WANDERS from room to room in near-total darkness (random walkable floor points via
## facility.get_random_floor_point() / path-following), finds prey by sight/LOS (~8.5 m), noise
## (apply_noise within ~14 m) or chest-lamp light (~11 m), then STALKS the chosen player
## relentlessly — through rooms and corridors, never losing the target just because line of sight
## breaks — until it can land a heavy, telegraphed double-claw strike (55 dmg, 0.65 s wind-up,
## 2.4 s cooldown; two hits kill a fresh 100 HP player; 80 HP; stun 5 s; 7 s spawn grace).
##
## Darkness blend: the model is ALWAYS a solid rendered, collidable mesh (never hidden or
## transparent). Per-instance duplicated materials keep it at its authored near-black base while
## unlit (E_Gloam eyes nearly dark); while any living player's active chest lamp lights it (beam
## cone within that player's light range, clear LOS) the host sets the replicated
## FLAG_GLOAM_LIT bit and every peer smoothly brightens its own material copies (albedo boost,
## slightly lower roughness, E_Gloam emission up) and dims back to darkness when the lamp leaves.
## Clients render the reveal only from the replicated flag (host-authoritative).
##
## Audio (M6.5, ArtAudio through ActorSfx): gloam_wander_moan (sparse while wandering),
## gloam_stalk_whisper (on stalk transitions + sparse), gloam_attack / gloam_hurt / gloam_stun /
## gloam_death on the reliable events (once per peer).

# ---- Stats / movement (slow relentless stalker) --------------------------------
const DEFAULT_HEALTH := 80.0
const WANDER_SPEED := 1.0
const STALK_SPEED := 2.35
const ATTACK_RANGE := 1.9
const WINDUP_TIME := 0.65
const WINDUP_REACH_SLACK := 0.5
const CLAW_DAMAGE := 55.0
const ATTACK_COOLDOWN := 2.4
const ATTACK_ANIM_TIME := 0.4
const GAIT_STRIDE := 1.35

# ---- Perception -----------------------------------------------------------------
const SENSE_INTERVAL := 0.3
const SIGHT_RANGE := 8.5
const NOISE_RANGE := 14.0
const LAMP_SENSE_RANGE := 11.0
## Chest-lamp cone dot (cos ~22 deg, with a small aim tolerance) shared by lamp sensing + reveal.
const LAMP_CONE_DOT := 0.92
const REVEAL_INTERVAL := 0.1

# ---- Wander / stalk -------------------------------------------------------------
const WANDER_ARRIVE := 0.7
const WANDER_PAUSE_MIN := 1.5
const WANDER_PAUSE_MAX := 3.5
const WANDER_FALLBACK_RADIUS := 6.0
const STALK_NO_PROGRESS_TIME := 28.0

# ---- Darkness blend / lamp reveal (per-instance materials) -----------------------
const LIT_ALBEDO_MULT := 2.9
const LIT_ROUGH_FACTOR := 0.82
const DARK_EYE_EMISSION := 0.04
const LIT_EYE_EMISSION := 2.8
const LIT_DAMP_RATE := 7.0
const EYE_MAT_NAME := "E_Gloam"
const LIT_MAT_NAMES: Array[String] = ["Gloam_Hide", "Gloam_Rag", "Gloam_Ash", "Gloam_Bone", "Gloam_Claw", "Gloam_Moss", "Gloam_Rust"]

# ---- Animation / audio ------------------------------------------------------------
const ART_LUNGE_TIME := 0.30
const STALK_WHISPER_INTERVAL := 5.5
const WANDER_MOAN_INTERVAL := 6.5

# ---- AI state ---------------------------------------------------------------------
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _scan_timer: float = 0.0
var _reveal_timer: float = 0.0
var _attack_anim: float = 0.0
var _windup_remaining: float = -1.0
var _windup_target_peer: int = 0
var _stalk_repath_timer: float = 0.0
var _progress_check_timer: float = 0.0
var _progress_ref_dist: float = -1.0
var _no_progress_timer: float = 0.0
var _wander_target: Vector3 = Vector3.ZERO
var _has_wander_target: bool = false
var _wander_pause: float = 0.6
var _wander_phase: String = "idle"
var _investigate_pos: Vector3 = Vector3.ZERO
var _has_investigate: bool = false
var _stalking: bool = false
var _detect_count: int = 0
var _noise_events: int = 0
var _noise_heard_pos: Vector3 = Vector3.ZERO
var _stalk_whisper_time: float = -1.0
var _stalk_whisper_count: int = 0
var _was_stalking_cue: bool = false

# ---- Reveal / darkness state --------------------------------------------------------
var _revealed: bool = false
var _reveal_sources: int = 0
var _reveal_changes: int = 0
var _lit_amount: float = 0.0
var _applied_lit: float = -1.0
## Per-instance duplicated materials: [{mat, name, base_albedo, base_rough, base_emission,
## base_emission_energy, is_eye}].
var _gloam_mats: Array = []
var _mat_dups: Dictionary = {}

# ---- Art / rig ------------------------------------------------------------------------
var _art_root: Node3D = null
var _art_body: Node3D = null
var _art_head: Node3D = null
var _art_eyes: Node3D = null
var _art_rags: Node3D = null
var _rig_leg_l: Node3D = null
var _rig_leg_r: Node3D = null
var _rig_shin_l: Node3D = null
var _rig_shin_r: Node3D = null
var _rig_arm_l: Node3D = null
var _rig_arm_r: Node3D = null
var _rig_forearm_l: Node3D = null
var _rig_forearm_r: Node3D = null
var _rig_claw_l: Node3D = null
var _rig_claw_r: Node3D = null
var _windup_pose: float = 0.0
var _fx_windup: float = 0.0
var _fx_swing: float = 0.0


func _init() -> void:
	display_name = "The Gloam"
	max_health = DEFAULT_HEALTH
	move_speed = WANDER_SPEED
	attack_damage = CLAW_DAMAGE
	attack_range = ATTACK_RANGE
	attack_cooldown = ATTACK_COOLDOWN
	stun_duration = 5.0
	gait_stride_length = GAIT_STRIDE


# ===========================================================================
# Setup / visuals
# ===========================================================================

func _setup_enemy() -> void:
	_sfx_setup("gloam")
	_sfx_prime("wander_moan")
	_sfx_prime("stalk_whisper")
	_rng.seed = hash(enemy_id + "_gloam") + spawn_floor * 9781
	_scan_timer = 0.0
	_reveal_timer = 0.0
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	_windup_pose = 0.0
	_fx_windup = 0.0
	_fx_swing = 0.0
	_stalk_repath_timer = 0.0
	_progress_check_timer = 0.0
	_progress_ref_dist = -1.0
	_no_progress_timer = 0.0
	_has_wander_target = false
	_wander_pause = 0.6
	_wander_phase = "idle"
	_has_investigate = false
	_stalking = false
	_detect_count = 0
	_noise_events = 0
	_stalk_whisper_time = -1.0
	_stalk_whisper_count = 0
	_was_stalking_cue = false
	_revealed = false
	_reveal_sources = 0
	_reveal_changes = 0
	_lit_amount = 0.0
	_applied_lit = -1.0
	target_peer = 0
	if _is_host_mode():
		_set_state(STATE_PATROL)


func _create_collision_shape() -> Shape3D:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.38
	shape.height = 2.05
	return shape


func _collision_center_y() -> float:
	return 1.025


func _build_visuals(root: Node3D) -> void:
	# Art pack: `enemy_gloam` (tall rag-draped shadow: body hub, head + E_Gloam eyes, rags, long
	# arm chains with claws, legs + shins). Primitive dark humanoid fallback when the GLB is missing.
	var art: Node3D = ArtLibrary.model("enemy_gloam")
	if art != null:
		root.add_child(art)
		_art_root = art
		_gloam_mats.clear()
		_mat_dups.clear()
		for mi in ArtMaterials.mesh_instances(art):
			if mi == null or mi.mesh == null:
				continue
			for si in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(si)
				if not (mat is StandardMaterial3D):
					continue
				var base_name: String = ArtMaterials.base_material_name(mat)
				if not LIT_MAT_NAMES.has(base_name) and base_name != EYE_MAT_NAME:
					continue
				var dup: StandardMaterial3D = _mat_dups.get(base_name) as StandardMaterial3D
				if dup == null:
					dup = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					_mat_dups[base_name] = dup
					_register_gloam_mat(dup, base_name, base_name == EYE_MAT_NAME)
				mi.set_surface_override_material(si, dup)
		# Phase A articulated rig (cached rest transforms in BaseEnemy._rig_rest).
		_art_body = _rig_cache("Gloam_Body", art)
		_art_head = _rig_cache("Gloam_Head", art)
		_art_eyes = _rig_cache("Gloam_Eyes", art)
		_art_rags = _rig_cache("Gloam_Rags", art)
		_rig_leg_l = _rig_cache("Gloam_Leg_L", art)
		_rig_leg_r = _rig_cache("Gloam_Leg_R", art)
		_rig_shin_l = _rig_cache("Gloam_Shin_L", art)
		_rig_shin_r = _rig_cache("Gloam_Shin_R", art)
		_rig_arm_l = _rig_cache("Gloam_Arm_L", art)
		_rig_arm_r = _rig_cache("Gloam_Arm_R", art)
		_rig_forearm_l = _rig_cache("Gloam_Forearm_L", art)
		_rig_forearm_r = _rig_cache("Gloam_Forearm_R", art)
		_rig_claw_l = _rig_cache("Gloam_Claw_L", art)
		_rig_claw_r = _rig_cache("Gloam_Claw_R", art)
	else:
		_build_primitive_visuals(root)
	# Always dark at spawn; the first _process pass applies the authored dark base explicitly.
	_lit_amount = 0.0
	_applied_lit = -1.0


func _register_gloam_mat(mat: StandardMaterial3D, mat_name: String, is_eye: bool) -> void:
	if mat == null:
		return
	for e_v in _gloam_mats:
		if (e_v as Dictionary).get("mat") == mat:
			return
	if is_eye:
		mat.emission_enabled = true
	_gloam_mats.append({
		"mat": mat,
		"name": mat_name,
		"base_albedo": mat.albedo_color,
		"base_rough": mat.roughness,
		"base_emission": mat.emission,
		"base_emission_energy": mat.emission_energy_multiplier,
		"is_eye": is_eye,
	})


func _build_primitive_visuals(root: Node3D) -> void:
	# Fallback: tall, near-black rag-draped humanoid (same node names as the GLB so the gait works).
	_gloam_mats.clear()
	_mat_dups.clear()
	var hide: StandardMaterial3D = _make_material(Color(0.035, 0.038, 0.042), Color(0.8, 0.9, 0.82), 0.0, 0.96, 0.0)
	var rag: StandardMaterial3D = _make_material(Color(0.022, 0.022, 0.028), Color(0.0, 0.0, 0.0), 0.0, 0.98, 0.0)
	var bone: StandardMaterial3D = _make_material(Color(0.08, 0.095, 0.112), Color(0.0, 0.0, 0.0), 0.0, 0.62, 0.0)
	var eye: StandardMaterial3D = _make_material(Color(0.40, 0.43, 0.41), Color(0.8, 0.9, 0.82), DARK_EYE_EMISSION, 0.3, 0.0)
	eye.emission_enabled = true
	_register_gloam_mat(hide, "Gloam_Hide", false)
	_register_gloam_mat(rag, "Gloam_Rag", false)
	_register_gloam_mat(bone, "Gloam_Bone", false)
	_register_gloam_mat(eye, "E_Gloam", true)
	var body: MeshInstance3D = _add_box(root, Vector3(0.56, 0.9, 0.34), Vector3(0.0, 1.45, 0.0), hide, Vector3.ZERO, "Gloam_Body")
	_art_body = body
	var head: MeshInstance3D = _add_sphere(body, 0.19, Vector3(0.0, 1.62, -0.335), hide, Vector3(0.92, 1.25, 0.95), "Gloam_Head")
	_art_head = head
	_art_eyes = _add_sphere(head, 0.055, Vector3(-0.07, 0.315, -0.37), eye, Vector3.ONE, "Gloam_Eyes")
	var rags: MeshInstance3D = _add_box(body, Vector3(0.70, 1.3, 0.30), Vector3(0.0, 1.86, -0.06), rag, Vector3.ZERO, "Gloam_Rags")
	_art_rags = rags
	_rig_leg_l = _add_cylinder(body, 0.07, 0.06, 0.5, Vector3(-0.14, 1.045, 0.0), hide, Vector3.ZERO, "Gloam_Leg_L")
	_rig_shin_l = _add_cylinder(_rig_leg_l, 0.06, 0.05, 0.6, Vector3(0.07, -0.455, -0.21), hide, Vector3.ZERO, "Gloam_Shin_L")
	_rig_leg_r = _add_cylinder(body, 0.07, 0.06, 0.5, Vector3(0.14, 1.045, 0.0), hide, Vector3.ZERO, "Gloam_Leg_R")
	_rig_shin_r = _add_cylinder(_rig_leg_r, 0.06, 0.05, 0.6, Vector3(-0.07, -0.455, -0.21), hide, Vector3.ZERO, "Gloam_Shin_R")
	_rig_arm_l = _add_cylinder(body, 0.065, 0.05, 0.55, Vector3(-0.30, 1.80, -0.22), hide, Vector3.ZERO, "Gloam_Arm_L")
	_rig_forearm_l = _add_cylinder(_rig_arm_l, 0.05, 0.045, 0.6, Vector3(-0.155, -0.49, -0.07), hide, Vector3.ZERO, "Gloam_Forearm_L")
	_rig_claw_l = _add_box(_rig_forearm_l, Vector3(0.1, 0.5, 0.16), Vector3(-0.015, -0.51, -0.18), bone, Vector3.ZERO, "Gloam_Claw_L")
	_rig_arm_r = _add_cylinder(body, 0.065, 0.05, 0.55, Vector3(0.30, 1.80, -0.22), hide, Vector3.ZERO, "Gloam_Arm_R")
	_rig_forearm_r = _add_cylinder(_rig_arm_r, 0.05, 0.045, 0.6, Vector3(0.155, -0.49, -0.07), hide, Vector3.ZERO, "Gloam_Forearm_R")
	_rig_claw_r = _add_box(_rig_forearm_r, Vector3(0.1, 0.5, 0.16), Vector3(0.015, -0.51, -0.18), bone, Vector3.ZERO, "Gloam_Claw_R")


# ===========================================================================
# Darkness blend / lamp reveal (per-instance material copies, all peers)
# ===========================================================================

func _tick_lit(delta: float) -> void:
	## Smoothly blends the per-instance materials between the authored dark base (unlit) and the
	## lamp-lit look. `_revealed` is host-authoritative (flag FLAG_GLOAM_LIT on clients).
	var target: float = 1.0 if _revealed else 0.0
	_lit_amount = RigAnimator.damp(_lit_amount, target, LIT_DAMP_RATE, delta)
	if absf(_lit_amount - target) < 0.004:
		_lit_amount = target
	if absf(_lit_amount - _applied_lit) > 0.0005:
		_apply_lit(_lit_amount)
		_applied_lit = _lit_amount


func _apply_lit(k: float) -> void:
	## k = 0: authored dark base with E_Gloam emission near zero; k = 1: albedo boosted (x2.9,
	## clamped), slightly lower roughness, E_Gloam emission ~2.8 (with a faint live flicker).
	var kk: float = clampf(k, 0.0, 1.0)
	var eye_flicker: float = 1.0 + 0.06 * sin(_anim_time * 9.0) * kk
	for e_v in _gloam_mats:
		var e: Dictionary = e_v as Dictionary
		var mat: StandardMaterial3D = e.get("mat") as StandardMaterial3D
		if mat == null or not is_instance_valid(mat):
			continue
		if bool(e.get("is_eye", false)):
			mat.emission_enabled = true
			mat.emission = e.get("base_emission", Color(0.8, 0.9, 0.82)) as Color
			mat.emission_energy_multiplier = lerpf(DARK_EYE_EMISSION, LIT_EYE_EMISSION, kk) * eye_flicker
		else:
			var base: Color = e.get("base_albedo", Color(0.05, 0.05, 0.05)) as Color
			var lit := Color(minf(1.0, base.r * LIT_ALBEDO_MULT), minf(1.0, base.g * LIT_ALBEDO_MULT), minf(1.0, base.b * LIT_ALBEDO_MULT), base.a)
			mat.albedo_color = base.lerp(lit, kk)
			var base_r: float = float(e.get("base_rough", 0.9))
			mat.roughness = lerpf(base_r, base_r * LIT_ROUGH_FACTOR, kk)


func _set_revealed(flag: bool) -> void:
	## Host: updates the reveal state + replicated flag (clients follow via FLAG_GLOAM_LIT).
	if flag == _revealed:
		return
	_revealed = flag
	_reveal_changes += 1
	if _is_host_mode():
		_set_flag(FLAG_GLOAM_LIT, _revealed)


func _on_flags_applied() -> void:
	# The replicated FLAG_GLOAM_LIT bit is the single source of truth for the reveal on every peer
	# (the host sets it through _set_revealed, clients mirror it from state flags / flag events).
	_revealed = _has_flag(FLAG_GLOAM_LIT)


func _player_look(p: Node) -> Dictionary:
	## {origin, dir, active, range} of a living player's chest lamp / view (PlayerController API or
	## the same properties on test doubles).
	var ppos: Vector3 = (p as Node3D).global_position if p is Node3D else Vector3.ZERO
	var origin: Vector3 = ppos + Vector3(0.0, 1.55, 0.0)
	if p.has_method("get_look_origin"):
		var lo: Variant = p.call("get_look_origin")
		if lo is Vector3:
			origin = lo as Vector3
	var dir := Vector3(0.0, 0.0, -1.0)
	if p.has_method("get_look_direction"):
		var ld: Variant = p.call("get_look_direction")
		if ld is Vector3 and (ld as Vector3).length_squared() > 0.0001:
			dir = (ld as Vector3).normalized()
	return {"origin": origin, "dir": dir, "active": _player_lamp_active(p), "range": _player_lamp_range(p, 12.0)}


func _player_lamp_lights_point(p: Node, point: Vector3, max_range: float) -> bool:
	## True when player `p`'s active chest lamp cone (cos ~22 deg with aim tolerance) reaches
	## `point` within `max_range` with a clear world-layer line of sight.
	if p == null or not is_instance_valid(p) or not (p is Node3D):
		return false
	if not _player_lamp_active(p):
		return false
	var ppos: Vector3 = (p as Node3D).global_position
	if _flat_distance(ppos, point) > max_range + 0.25:
		return false
	var look: Dictionary = _player_look(p)
	var origin: Vector3 = look.get("origin", ppos + Vector3(0.0, 1.55, 0.0)) as Vector3
	var dir: Vector3 = look.get("dir", Vector3(0.0, 0.0, -1.0)) as Vector3
	var to_pt: Vector3 = point - origin
	var d: float = to_pt.length()
	if d < 0.05:
		return true
	if dir.dot(to_pt / d) < LAMP_CONE_DOT:
		return false
	return _has_clear_los(origin, point)


func _host_count_reveal_lights() -> int:
	## Host: number of living players whose active chest lamp currently lights the Gloam
	## (inside the beam cone, within that player's light range, clear world LOS to chest or head).
	var n: int = 0
	var chest: Vector3 = global_position + Vector3(0.0, 1.15, 0.0)
	var head_pt: Vector3 = global_position + Vector3(0.0, 1.85, 0.0)
	for p in _get_living_players():
		if not (p is Node3D):
			continue
		var lamp_range: float = _player_lamp_range(p, 12.0)
		if _player_lamp_lights_point(p, chest, lamp_range) or _player_lamp_lights_point(p, head_pt, lamp_range):
			n += 1
	return n


func _tick_reveal(delta: float) -> void:
	if not _is_host_mode():
		return
	_reveal_timer -= delta
	if _reveal_timer > 0.0:
		return
	_reveal_timer = REVEAL_INTERVAL
	_reveal_sources = _host_count_reveal_lights()
	_set_revealed(_reveal_sources > 0)


func is_revealed() -> bool:
	return _revealed


# ===========================================================================
# Host AI
# ===========================================================================

func _host_tick(delta: float) -> void:
	# Lamp reveal is evaluated every tick on the host (also during stun / spawn grace / death) so
	# the replicated FLAG_GLOAM_LIT always matches the real chest-lamp illumination.
	_tick_reveal(delta)
	super._host_tick(delta)


func _on_spawn_grace_tick(delta: float) -> void:
	## Floor-start grace: no sensing/acquiring, no wander/stalk, no wind-up; hold position.
	target_peer = 0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	_attack_anim = 0.0
	_has_wander_target = false
	_has_investigate = false
	_wander_pause = 0.6
	_stalking = false
	super._on_spawn_grace_tick(delta)



func _ai_tick(delta: float) -> void:
	if not alive:
		return
	if _tick_attack_windup(delta):
		return
	if _attack_anim > 0.0:
		_attack_anim -= delta
		_hold_position(delta)
		_face_target_or_wait()
		_set_state(STATE_ATTACK)
		if _attack_anim <= 0.0:
			_attack_anim = 0.0
			if _has_live_target():
				_set_state(STATE_CHASE)
			else:
				_drop_target_to_wander()
		return
	if target_peer == 0:
		_tick_sense(delta)
	if target_peer != 0:
		_tick_stalk(delta)
	else:
		_tick_wander(delta)


func _has_live_target() -> bool:
	if target_peer == 0:
		return false
	var tp: Node = _get_player_by_peer(target_peer)
	return tp != null and is_instance_valid(tp) and _is_player_alive(tp)


func _face_target_or_wait() -> void:
	var tp: Node = _get_player_by_peer(target_peer) if target_peer != 0 else null
	if tp != null and is_instance_valid(tp) and tp is Node3D:
		_face_point((tp as Node3D).global_position)


func _on_noise_heard(world_pos: Vector3, loudness: float, source_peer: int, _kind: String) -> void:
	## Host (base apply_noise calls this after the spawn-grace check): any real noise within
	## ~14 m draws the Gloam — a player noise selects that player as stalk target, a sourceless
	## noise (alarm) sends it to investigate the origin when it has no target yet.
	if loudness < 0.05 or not is_finite(loudness):
		return
	if global_position.distance_to(world_pos) > NOISE_RANGE:
		return
	_noise_events += 1
	_noise_heard_pos = world_pos
	if target_peer != 0:
		return
	var sp: Node = _get_player_by_peer(source_peer) if source_peer > 0 else null
	if sp != null and _is_player_alive(sp):
		_acquire_target(source_peer)
	elif source_peer <= 0:
		_investigate_pos = Vector3(world_pos.x, global_position.y, world_pos.z)
		_has_investigate = true
		_has_wander_target = false
		_wander_pause = 0.0
		_set_state(STATE_INVESTIGATE)


func _acquire_target(peer: int) -> void:
	if peer <= 0:
		return
	var changed: bool = peer != target_peer
	target_peer = peer
	target_peer = peer
	_stalking = true
	_has_investigate = false
	_has_wander_target = false
	_stalk_repath_timer = 0.0
	_progress_check_timer = 0.0
	_progress_ref_dist = -1.0
	_no_progress_timer = 0.0
	_set_flag(FLAG_AGGRESSIVE, true)
	_set_state(STATE_CHASE)
	if changed:
		_detect_count += 1


func _drop_target_to_wander() -> void:
	target_peer = 0
	target_peer = 0
	_stalking = false
	_has_wander_target = false
	_has_investigate = false
	_wander_pause = 0.8
	_wander_phase = "pause"
	_set_flag(FLAG_AGGRESSIVE, false)
	_set_state(STATE_PATROL)


func _tick_sense(delta: float) -> void:
	_scan_timer -= delta
	if _scan_timer > 0.0:
		return
	_scan_timer = SENSE_INTERVAL
	var best_peer: int = 0
	var best_score: float = INF
	var head_from: Vector3 = global_position + Vector3(0.0, 1.7, 0.0)
	var chest_pt: Vector3 = global_position + Vector3(0.0, 1.15, 0.0)
	for p in _get_living_players():
		if not (p is Node3D):
			continue
		var ppos: Vector3 = (p as Node3D).global_position
		var dist: float = _flat_distance(global_position, ppos)
		var seen: bool = false
		# (a) direct proximity + LOS within SIGHT_RANGE.
		if dist <= SIGHT_RANGE:
			var pc: Vector3 = _player_chest_pos(p, _is_player_crouched(p))
			var ph: Vector3 = ppos + Vector3(0.0, 1.55, 0.0)
			if _has_clear_los(head_from, pc) or _has_clear_los(head_from, ph):
				seen = true
		# (c) chest-lamp illumination within LAMP_SENSE_RANGE (lamp active + inside the beam cone/LOS).
		if not seen and dist <= LAMP_SENSE_RANGE and _player_lamp_active(p):
			var lamp_range: float = minf(LAMP_SENSE_RANGE, _player_lamp_range(p, 12.0))
			if _player_lamp_lights_point(p, chest_pt, lamp_range) or _player_lamp_lights_point(p, head_from, lamp_range):
				seen = true
		if seen:
			var score: float = dist
			if score < best_score:
				best_score = score
				best_peer = _peer_of(p)
	if best_peer != 0:
		_acquire_target(best_peer)


func _tick_stalk(delta: float) -> void:
	var tp: Node = _get_player_by_peer(target_peer)
	if tp == null or not is_instance_valid(tp) or not _is_player_alive(tp) or not (tp is Node3D):
		_drop_target_to_wander()
		return
	var tpos: Vector3 = (tp as Node3D).global_position
	var dist: float = _flat_distance(global_position, tpos)
	_stalking = true
	_set_flag(FLAG_AGGRESSIVE, true)
	_face_point(tpos)
	if _attack_cd <= 0.0 and dist <= attack_range and _windup_remaining < 0.0:
		_begin_attack_windup(tp)
		return
	if _attack_cd > 0.0 and dist <= attack_range + 0.35:
		_hold_position(delta)
		_set_state(STATE_CHASE)
		return
	# Relentless: always follow the target's CURRENT position through the floor path graph — a
	# broken line of sight or a long trail never drops the target.
	_set_state(STATE_CHASE)
	_stalk_repath_timer = maxf(0.0, _stalk_repath_timer - delta)
	_move_towards(tpos, STALK_SPEED, delta, maxf(0.8, attack_range - 0.35), true, true)
	_face_point(tpos)
	if _stalk_repath_timer <= 0.0:
		_stalk_repath_timer = 0.4
	# Progress watchdog: stuck/unreachable for a long stretch -> re-evaluate (nearest survivor or wander).
	_progress_check_timer -= delta
	if _progress_check_timer <= 0.0:
		_progress_check_timer = 1.0
		if _progress_ref_dist < 0.0 or dist < _progress_ref_dist - 0.5:
			_progress_ref_dist = dist
			_no_progress_timer = 0.0
		else:
			_no_progress_timer += 1.0
		if _no_progress_timer >= STALK_NO_PROGRESS_TIME:
			_no_progress_timer = 0.0
			_progress_ref_dist = -1.0
			_re_evaluate_target()


func _re_evaluate_target() -> void:
	var best_peer: int = 0
	var best_dist: float = INF
	for p in _get_living_players():
		if not (p is Node3D):
			continue
		var d: float = _flat_distance(global_position, (p as Node3D).global_position)
		if d < best_dist:
			best_dist = d
			best_peer = _peer_of(p)
	if best_peer == 0:
		_drop_target_to_wander()
	elif best_peer != target_peer:
		_acquire_target(best_peer)


func _pick_wander_point() -> Vector3:
	## Prefers the facility's walkable random floor points, then random room centres from the plan,
	## then a nearby point around home (arenas without a facility).
	var facility: Node = _get_facility_node()
	if facility != null and facility.has_method("get_random_floor_point"):
		for _try in 3:
			var rv: Variant = facility.call("get_random_floor_point")
			if rv is Vector3:
				var pt: Vector3 = rv as Vector3
				if pt != Vector3.ZERO and _flat_distance(pt, global_position) > 1.5:
					return Vector3(pt.x, global_position.y, pt.z)
	var plan: Dictionary = _get_facility_plan()
	var rooms: Array = plan.get("rooms", []) as Array
	if not rooms.is_empty():
		for _try2 in 4:
			var rid: int = _rng.randi_range(0, rooms.size() - 1)
			var room: Dictionary = rooms[rid] as Dictionary
			var c: Vector3 = room.get("center", Vector3.ZERO) as Vector3
			var sz: Vector2 = room.get("size", Vector2(8.0, 8.0)) as Vector2
			var jitter := Vector3(_rng.randf_range(-0.4, 0.4) * minf(sz.x * 0.5, 2.0), 0.0, _rng.randf_range(-0.4, 0.4) * minf(sz.y * 0.5, 2.0))
			var pt2: Vector3 = c + jitter
			if _flat_distance(pt2, global_position) > 1.5:
				return Vector3(pt2.x, global_position.y, pt2.z)
	var ang: float = _rng.randf_range(0.0, TAU)
	var rad: float = _rng.randf_range(2.5, WANDER_FALLBACK_RADIUS)
	return home_position + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)


func _tick_wander(delta: float) -> void:
	if _has_investigate:
		if _flat_distance(global_position, _investigate_pos) <= 0.85:
			_has_investigate = false
			_wander_pause = 1.2
			_hold_position(delta)
			_set_state(STATE_PATROL)
			_wander_phase = "pause"
		else:
			_set_state(STATE_INVESTIGATE)
			_wander_phase = "investigate"
			_move_towards(_investigate_pos, STALK_SPEED * 0.8, delta, 0.8, true, true)
		return
	if _wander_pause > 0.0:
		_wander_pause = maxf(0.0, _wander_pause - delta)
		_hold_position(delta)
		_set_state(STATE_PATROL)
		_wander_phase = "pause"
		return
	if not _has_wander_target:
		_wander_target = _pick_wander_point()
		_has_wander_target = true
		_wander_pause = 0.0
		_wander_phase = "idle"
	var wdist: float = _flat_distance(global_position, _wander_target)
	if wdist <= WANDER_ARRIVE or _stuck_time >= 1.2:
		_has_wander_target = false
		_wander_pause = _rng.randf_range(WANDER_PAUSE_MIN, WANDER_PAUSE_MAX)
		_hold_position(delta)
		_set_state(STATE_PATROL)
		_wander_phase = "pause"
		return
	_set_state(STATE_PATROL)
	_wander_phase = "moving"
	_move_towards(_wander_target, WANDER_SPEED, delta, WANDER_ARRIVE, true, true)


# ---- Attack -------------------------------------------------------------------------

func _begin_attack_windup(target: Node) -> void:
	_windup_remaining = WINDUP_TIME
	_windup_target_peer = _peer_of(target)
	_attack_cd = attack_cooldown
	velocity.x = 0.0
	velocity.z = 0.0
	_stuck_check_timer = 0.0
	_stuck_time = 0.0
	if target is Node3D:
		_face_point((target as Node3D).global_position)
	_set_state(STATE_ATTACK)
	_set_flag(FLAG_AGGRESSIVE, true)
	_host_event("windup", {"target_peer": _windup_target_peer, "duration": WINDUP_TIME})


func _tick_attack_windup(delta: float) -> bool:
	if _windup_remaining < 0.0:
		return false
	_windup_remaining -= delta
	_hold_position(delta)
	_face_target_or_wait()
	_set_state(STATE_ATTACK)
	_set_flag(FLAG_AGGRESSIVE, true)
	if _windup_remaining <= 0.0:
		_windup_remaining = -1.0
		_resolve_attack_windup(_get_player_by_peer(_windup_target_peer))
	return true


func _resolve_attack_windup(target: Node) -> void:
	var hit: bool = false
	var wpeer: int = _windup_target_peer
	_windup_target_peer = 0
	if target != null and is_instance_valid(target) and _is_player_alive(target) and target is Node3D:
		var tpos: Vector3 = (target as Node3D).global_position
		if _flat_distance(global_position, tpos) <= attack_range + WINDUP_REACH_SLACK:
			if target.has_method("apply_damage_from_host"):
				target.call("apply_damage_from_host", attack_damage, display_name)
				hit = true
	_host_event("attack", {"target_peer": wpeer, "damage": attack_damage, "hit": hit})
	_attack_anim = ATTACK_ANIM_TIME
	if _has_live_target():
		_face_target_or_wait()
		_set_state(STATE_CHASE)
	else:
		_drop_target_to_wander()


# ---- Hooks ----------------------------------------------------------------------------

func apply_damage_from_host(amount: float, source_peer: int = 0) -> void:
	## Direct damage interrupts a Gloam wind-up (no hit lands from that strike); the base
	## "damaged" reliable event drives the hurt cue on every peer.
	var was_winding: bool = _windup_remaining >= 0.0
	super.apply_damage_from_host(amount, source_peer)
	if not alive:
		return
	if was_winding:
		_windup_remaining = -1.0
		_windup_target_peer = 0
		_set_state(STATE_CHASE if target_peer != 0 else STATE_PATROL)


func _on_stunned(duration: float) -> void:
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	super._on_stunned(duration)


func _on_stun_ended() -> void:
	_stalk_repath_timer = 0.0


func _windup_reset_on_death() -> void:
	_windup_remaining = -1.0
	_windup_target_peer = 0
	_attack_anim = 0.0
	_fx_windup = 0.0
	_fx_swing = 0.0
	_has_wander_target = false
	_has_investigate = false
	_stalking = false


func _on_enemy_event(kind: String, data: Dictionary) -> void:
	# Runs once per peer (host local handler + reliable RPC clients): SFX + FX cues here are heard
	# and seen exactly once on every peer.
	match kind:
		"windup":
			_fx_windup = maxf(0.05, _as_float(data.get("duration", WINDUP_TIME), WINDUP_TIME))
			_sfx_rate("windup", "gloam_stalk_whisper", 0.6, -3.5, 1.20, 26.0, 0.04, 1.9)
		"attack":
			_fx_windup = 0.0
			_fx_swing = ART_LUNGE_TIME
			_sfx_play("gloam_attack", -2.5, 1.0, 26.0, 0.05, 1.9)
		"damaged":
			_sfx_rate("hurt", "gloam_hurt", 0.35, -4.0, 1.0, 24.0, 0.05, 1.9)
		"stunned":
			_fx_windup = 0.0
			_fx_swing = 0.0
			_sfx_play("gloam_stun", -4.0, 1.0, 24.0, 0.0, 1.9)
		"death":
			_fx_windup = 0.0
			_fx_swing = 0.0
			_sfx_play("gloam_death", -3.0, 1.0, 28.0, 0.0, 1.9)
		_:
			pass


# ===========================================================================
# Animation + local audio cues (all peers)
# ===========================================================================

func _process(delta: float) -> void:
	if _fx_swing > 0.0:
		_fx_swing = maxf(0.0, _fx_swing - delta)
	if _fx_windup > 0.0:
		_fx_windup = maxf(0.0, _fx_windup - delta)
	var blend: float = _tick_anim_clock(delta)
	_tick_lit(delta)
	_tick_sfx_cues()
	var windup_target: float = 1.0 if ((_windup_remaining >= 0.0 or _fx_windup > 0.0) and alive and _stun_time <= 0.0) else 0.0
	_windup_pose = RigAnimator.damp(_windup_pose, windup_target, 16.0, delta)
	_apply_gloam_pose(delta, blend)


func _tick_sfx_cues() -> void:
	## Local, rate-limited audio cues driven by replicated state: wander moan while roaming; a
	## stalk whisper on the transition into a stalk and then sparsely (4-8 s) while stalking.
	if not alive or _stun_time > 0.0 or not _has_flag(FLAG_VISIBLE):
		_was_stalking_cue = false
		return
	var stalking_now: bool = state_id == STATE_CHASE or state_id == STATE_ATTACK or _windup_remaining >= 0.0
	if stalking_now and not _was_stalking_cue:
		# Transition cue: plays right away when the stalk begins (own key, independent of the
		# primed periodic window).
		if _sfx_rate("stalk_begin", "gloam_stalk_whisper", 1.5, -6.0, 1.0, 24.0, 0.05, 1.9):
			_stalk_whisper_time = _anim_time
			_stalk_whisper_count += 1
	elif stalking_now:
		if _sfx_rate("stalk_whisper", "gloam_stalk_whisper", STALK_WHISPER_INTERVAL, -8.0, 1.0, 24.0, 0.06, 1.9):
			_stalk_whisper_time = _anim_time
			_stalk_whisper_count += 1
	else:
		_sfx_rate("wander_moan", "gloam_wander_moan", WANDER_MOAN_INTERVAL, -9.5, 1.0, 22.0, 0.06, 1.9)
	_was_stalking_cue = stalking_now


func _apply_gloam_pose(delta: float, blend: float) -> void:
	## Procedural Gloam pose (all peers): slow shambling gait (alternating legs + knee lifts, long
	## arms dragging/swinging opposite, body bob/hunch, rags lag sway, head scan), a forward-reaching
	## hunt while stalking, wind-up coil (arms raised, crouched), double-claw slash lunge, stun
	## droop/shake, death collapse and idle breathing/twitch. Every node is driven from its cached
	## rest transform each frame -> clean resets.
	var t: float = _anim_time
	var phase: float = _gait_phase
	var k_swing: float = clampf(_fx_swing / ART_LUNGE_TIME, 0.0, 1.0)
	var stunned: bool = (_stun_time > 0.0 or state_id == STATE_STUNNED) and alive
	var dead: bool = not alive
	var stalking: bool = state_id == STATE_CHASE or state_id == STATE_ATTACK or _windup_remaining >= 0.0 or _fx_windup > 0.0
	var idle_amt: float = clampf(1.0 - blend, 0.0, 1.0)
	# ---- root: attack lunge only ----
	if _visual_root != null and is_instance_valid(_visual_root):
		var target_rot: float = -0.32 * k_swing
		_visual_root.rotation.x = lerp_angle(_visual_root.rotation.x, target_rot, clampf(delta * 16.0, 0.0, 1.0))
		_visual_root.rotation.z = 0.0
		_visual_root.position = Vector3.ZERO
	# ---- torso hub: slow bob, hunch (deeper when stalking), roll, coil crouch, droop, collapse ----
	var bob_y: float = RigAnimator.bob(phase, 0.035 * blend)
	var pitch: float = -0.06 * blend - (0.12 * blend if stalking else 0.0) - 0.10 * k_swing
	pitch += 0.10 * _windup_pose
	bob_y -= 0.12 * _windup_pose
	if stalking:
		bob_y -= 0.05 * blend
	var roll: float = RigAnimator.weight_shift(phase, 0.05) * blend
	pitch += RigAnimator.idle_breath(t, 0.025, 0.9) * idle_amt
	bob_y += RigAnimator.idle_breath(t, 0.012, 0.9) * idle_amt
	if stunned:
		bob_y -= 0.20
		pitch += 0.28
		roll += 0.03 * sin(t * 30.0)
	if dead:
		bob_y -= 0.55
		pitch -= 0.65
		roll += 0.22
	_rig_apply(_art_body, Vector3(pitch, 0.0, roll), Vector3(0.0, bob_y, 0.0))
	# ---- head: scans while wandering, locks forward/down while stalking, droops when stunned/dead ----
	var head_yaw: float = 0.0
	if stalking:
		head_yaw = 0.05 * sin(t * 2.6) + 0.04 * sin(phase) * blend
	else:
		head_yaw = 0.26 * sin(t * 0.55) + 0.07 * sin(t * 1.4 + 0.5) + 0.04 * sin(phase) * blend
	var head_pitch: float = RigAnimator.idle_breath(t + 0.4, 0.03, 0.95) * idle_amt
	head_pitch += 0.08 * _windup_pose - 0.18 * k_swing - (0.06 if stalking else 0.0)
	if stunned:
		head_pitch += 0.36
		head_yaw += 0.10 * sin(t * 24.0)
	if dead:
		head_pitch += 0.50
	_rig_apply(_art_head, Vector3(head_pitch, head_yaw, 0.03 * roll))
	# ---- rags: lag behind the stride / drag, lash on wind-up, droop on death ----
	var rag_pitch: float = 0.10 * sin(phase - 0.8) * blend + RigAnimator.idle_breath(t + 0.9, 0.04, 0.9) * idle_amt + 0.12 * _windup_pose - 0.10 * k_swing
	var rag_roll: float = 0.08 * sin(phase * 0.5 - 0.5) * blend + 0.05 * roll
	if dead:
		rag_pitch -= 0.25
	_rig_apply(_art_rags, Vector3(rag_pitch, 0.06 * sin(phase - 0.4) * blend, rag_roll), Vector3(0.0, -0.02 * absf(sin(phase)) * blend, 0.03 * sin(phase - 1.0) * blend))
	# ---- legs + shins: slow shambling stride, one knee lifts at a time, coil crouch, fold ----
	var hip_amp: float = 0.38 * blend
	var knee_amp: float = 0.56 * blend
	var crouch: float = 0.22 * _windup_pose + (0.30 if stunned else 0.0) + (0.55 if dead else 0.0)
	_rig_apply(_rig_leg_l, Vector3(RigAnimator.step_swing(phase, 0, hip_amp) + crouch * 0.6, 0.0, 0.02 * blend))
	_rig_apply(_rig_leg_r, Vector3(RigAnimator.step_swing(phase, 1, hip_amp) + crouch * 0.6, 0.0, -0.02 * blend))
	_rig_apply(_rig_shin_l, Vector3(-RigAnimator.step_lift(phase, 0, knee_amp) - crouch * 1.2, 0.0, 0.0))
	_rig_apply(_rig_shin_r, Vector3(-RigAnimator.step_lift(phase, 1, knee_amp) - crouch * 1.2, 0.0, 0.0))
	# ---- long arms: swing opposite the legs / drag; reach forward while stalking; wind-up raised;
	#      double-claw slash on the attack event; droop + splay when stunned / dead ----
	var arm_amp: float = 0.30 * blend
	var arm_l: float = RigAnimator.step_swing(phase, 1, arm_amp)   # opposite the left leg
	var arm_r: float = RigAnimator.step_swing(phase, 0, arm_amp)
	var reach: float = (0.42 if stalking else 0.0) * (1.0 - _windup_pose)
	var fore_l: float = RigAnimator.step_swing(phase, 1, 0.20 * blend) - 0.12 * blend - 0.08 + 0.08 * sin(phase - 0.6) * blend
	var fore_r: float = RigAnimator.step_swing(phase, 0, 0.20 * blend) - 0.12 * blend - 0.08 + 0.08 * sin(phase + PI - 0.6) * blend
	var coil: float = -0.62 * _windup_pose
	var slash: float = 0.70 * k_swing
	var droop: float = 0.16 * (1.0 if stunned else 0.0) + 0.34 * (1.0 if dead else 0.0)
	var idle_arm: float = RigAnimator.idle_breath(t, 0.05, 1.0) * idle_amt
	_rig_apply(_rig_arm_l, Vector3(arm_l + reach + coil + slash + droop + idle_arm, 0.0, -0.06 * _windup_pose - 0.08 * k_swing))
	_rig_apply(_rig_arm_r, Vector3(arm_r + reach + coil + slash + droop - idle_arm * 0.7, 0.0, 0.06 * _windup_pose + 0.08 * k_swing))
	_rig_apply(_rig_forearm_l, Vector3(fore_l - 0.34 * _windup_pose + 0.50 * k_swing + 0.25 * reach + droop, 0.0, 0.0))
	_rig_apply(_rig_forearm_r, Vector3(fore_r - 0.34 * _windup_pose + 0.50 * k_swing + 0.25 * reach + droop, 0.0, 0.0))
	_rig_apply(_rig_claw_l, Vector3(0.06 * sin(phase) * blend + 0.30 * _windup_pose - 0.52 * k_swing + 0.20 * droop, 0.0, 0.10 * _windup_pose))
	_rig_apply(_rig_claw_r, Vector3(0.06 * sin(phase + PI) * blend + 0.30 * _windup_pose - 0.52 * k_swing + 0.20 * droop, 0.0, -0.10 * _windup_pose))
	# ---- eyes (E_Gloam mesh): base scale 1, slight lit shimmer, pull in when stunned/dead ----
	if _art_eyes != null and is_instance_valid(_art_eyes):
		var eye_scale: float = 1.0
		if dead:
			eye_scale = 0.85
		elif stunned:
			eye_scale = 0.9
		else:
			eye_scale = 1.0 + 0.05 * _lit_amount * (0.5 + 0.5 * sin(t * 6.0))
		_art_eyes.scale = Vector3.ONE * eye_scale


# ===========================================================================
# Info / bestiary
# ===========================================================================

func get_state_info() -> Dictionary:
	var info: Dictionary = super.get_state_info()
	info["target_peer"] = target_peer
	info["stalking"] = _stalking
	info["revealed"] = _revealed
	info["lit_by_lamp"] = _revealed
	info["reveal_sources"] = _reveal_sources
	info["reveal_changes"] = _reveal_changes
	info["lit_amount"] = _lit_amount
	info["lit_flag"] = _has_flag(FLAG_GLOAM_LIT)
	info["wander_phase"] = _wander_phase
	info["has_wander_target"] = _has_wander_target
	info["wander_target"] = _wander_target
	info["wander_pause"] = _wander_pause
	info["has_investigate"] = _has_investigate
	info["investigate_pos"] = _investigate_pos
	info["detect_count"] = _detect_count
	info["noise_events"] = _noise_events
	info["noise_heard_pos"] = _noise_heard_pos
	info["stalk_whisper_time"] = _stalk_whisper_time
	info["stalk_whisper_count"] = _stalk_whisper_count
	info["windup_remaining"] = _windup_remaining
	info["windup_pose"] = _windup_pose
	info["no_progress_timer"] = _no_progress_timer
	info["art_rig"] = _art_body != null and _art_head != null and _rig_leg_l != null and _rig_arm_l != null
	info["gloam_mats"] = _gloam_mats.size()
	info["eye_emission"] = _current_eye_emission()
	info["visible_root"] = _visual_root != null and is_instance_valid(_visual_root) and _visual_root.visible
	return info


func _current_eye_emission() -> float:
	for e_v in _gloam_mats:
		var e: Dictionary = e_v as Dictionary
		if bool(e.get("is_eye", false)):
			var mat: StandardMaterial3D = e.get("mat") as StandardMaterial3D
			if mat != null and is_instance_valid(mat):
				return mat.emission_energy_multiplier
	return -1.0


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Sweep your chest lamp across dark rooms: the Gloam blends into unlit spaces and only a lamp beam lights it up to be seen.",
		"It is slow - keep moving and you can outpace it, but never let it corner you while you loot.",
		"A stun baton hit cancels its raised double-claw strike: interrupt the wind-up and get clear.",
		"Gunfire, sprinting, alarms and other noise draw it from far away; it follows by sight, sound and lamp light and does not give up.",
	]
	return {
		"name": "The Gloam",
		"category": "enemy",
		"lore": "A tall, rag-draped shadow that drifts from room to room in near-total darkness. Unlit, it is almost indistinguishable from the black around it; shine a chest lamp on it and its hide and eyes flare into view. It wanders slowly until it sees motion, hears a noise or catches a lamp, then stalks its chosen prey relentlessly across the facility and brings both claws down in a heavy strike.",
		"survival_tips": tips,
	}
