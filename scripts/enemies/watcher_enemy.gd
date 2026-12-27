class_name WatcherEnemy
extends BaseEnemy
## Echo Descent — Watcher: sighted hunter built on the reused eyed asset (`enemy_watcher`).
## Hunts by sight only: a ~75 degree frontal cone, longer reach when the target's chest lamp is
## lit, full-circle attraction to a lit chest lamp that is unobstructed, and a short proximity
## sense. It ignores noise completely (no radio hijack / voice), chases the last-seen position
## when line of sight breaks, loses the target after ~3.8 s unseen, then searches and patrols.
## Host-authoritative AI on BaseEnemy (spawn grace, door-aware path helpers, RPC replication).
## Contract: ROADMAP.md §4 (Expansion M1 enemy roster), §5.12.

# ---- Perception tuning (M1) -------------------------------------------------
const SCAN_INTERVAL := 0.13
## ~75 degree horizontal field of view in front (half-angle 37.5 deg).
const FOV_HALF_ANGLE_DEG := 37.5
const FOV_COS := 0.79335334
const DETECT_RANGE := 8.5
## Crouched with the chest lamp off: only detected very close in the cone.
const DETECT_RANGE_CROUCH_DARK := 4.8
## Extra frontal reach granted by an active chest lamp (total ~17 m standing).
const LAMP_BONUS_RANGE := 8.5
## A lit chest lamp is conspicuous even outside the FOV cone when unobstructed, up to this range.
const LAMP_OUTSIDE_FOV_RANGE := 11.5
## Minimum proximity sense (also needs clear line of sight).
const PROXIMITY_RANGE := 2.4
const HEAD_HEIGHT := 1.7
## Loses a target that has been unseen for this long (last-seen position chase first).
const LOSE_TARGET_TIME := 3.8
const SEARCH_TIME := 4.0
const PATROL_RADIUS := 5.0
const PATROL_MIN_RADIUS := 2.0

# ---- Combat tuning (lethality retune: 2 hits kill a fresh 100 HP player) ----
const CLAW_DAMAGE := 52.0
const ATTACK_COOLDOWN := 2.2
const ATTACK_RANGE := 1.9
const WINDUP_TIME := 0.6
const WINDUP_REACH_SLACK := 0.5
const ATTACK_ANIM_TIME := 0.4
const CHASE_SPEED_MIN := 4.9

# ---- Art --------------------------------------------------------------------
const ART_GAZE_COLOR := Color(1.0, 0.78, 0.44)
const ART_GAZE_BASE_ENERGY := 2.6
const ART_GAZE_CHASE_ENERGY := 4.1
const ART_LUNGE_TIME := 0.28
const ART_SKIN_TINT := Color(0.47, 0.47, 0.42)
const ART_BONE_TINT := Color(0.52, 0.48, 0.39)
const ART_MEMBRANE_TINT := Color(0.32, 0.34, 0.30)
const ART_MEMBRANE_GLOW := 0.5

# ---- Perception state ---------------------------------------------------------
var _scan_timer: float = 0.0
var _seen_now: bool = false
var _seen_peer: int = 0
var _seen_pos: Vector3 = Vector3.ZERO
var _last_seen_pos: Vector3 = Vector3.ZERO
var _has_last_seen: bool = false
var _unseen_timer: float = 0.0
var _detect_count: int = 0

# ---- Search / patrol ----------------------------------------------------------
var _searching: bool = false
var _search_timer: float = 0.0
var _search_origin: Vector3 = Vector3.ZERO
var _search_point: Vector3 = Vector3.ZERO
var _has_search_point: bool = false
var _search_move_timer: float = 0.0
var _patrol_target: Vector3 = Vector3.ZERO
var _has_patrol_target: bool = false
var _patrol_wait: float = 0.6
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# ---- Combat -------------------------------------------------------------------
var _attack_anim: float = 0.0
var _windup_remaining: float = -1.0
var _windup_target_peer: int = 0

# ---- Art runtime ----------------------------------------------------------------
var _art_root: Node3D = null
var _art_eyes: Node3D = null
var _art_claws: Node3D = null
var _art_glow_mat: StandardMaterial3D = null
var _art_time: float = 0.0
var _fx_swing: float = 0.0
## Phase A articulated rig nodes (cached rest transforms in BaseEnemy._rig_rest).
var _art_body: Node3D = null
var _art_head: Node3D = null
var _rig_ear_l: Node3D = null
var _rig_ear_r: Node3D = null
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
## Smoothed wind-up coil weight (0 = normal, 1 = full telegraph coil: arms drawn back, crouched).
var _windup_pose: float = 0.0
## Client-side wind-up timer fed by the reliable "windup" event (host uses `_windup_remaining`).
var _fx_windup: float = 0.0


func _init() -> void:
	display_name = "The Watcher"
	max_health = 90.0
	move_speed = 4.0
	attack_damage = CLAW_DAMAGE
	attack_range = ATTACK_RANGE
	attack_cooldown = ATTACK_COOLDOWN
	stun_duration = 5.0
	gait_stride_length = 1.45


# ===========================================================================
# Setup / visuals
# ===========================================================================

func _setup_enemy() -> void:
	_sfx_setup("watcher")
	_sfx_prime("growl")
	_sfx_prime("idle_growl")
	_rng.seed = hash(enemy_id + "_watcher") + spawn_floor * 8431
	_scan_timer = 0.0
	_seen_now = false
	_seen_peer = 0
	_seen_pos = Vector3.ZERO
	_last_seen_pos = home_position
	_has_last_seen = false
	_unseen_timer = 0.0
	_detect_count = 0
	_searching = false
	_search_timer = 0.0
	_has_search_point = false
	_has_patrol_target = false
	_patrol_wait = 0.6
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	_fx_swing = 0.0
	_windup_pose = 0.0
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
	# Reused eyed asset: `enemy_watcher` (Watcher_Body, Watcher_Claws, Watcher_Eyes with the
	# E_Gaze_Amber glow material). Primitive fallback when the GLB is unavailable.
	var art: Node3D = ArtLibrary.model("enemy_watcher")
	if art != null:
		root.add_child(art)
		_art_root = art
		_art_eyes = ArtLibrary.find_part(art, "Watcher_Eyes")
		_art_claws = ArtLibrary.find_part(art, "Watcher_Claws")
		# Per-instance glow copy (GLB materials are shared across instances).
		_art_glow_mat = _localize_art_material(_art_eyes, "E_Gaze_Amber")
		if _art_glow_mat != null:
			_art_glow_mat.emission_enabled = true
			_art_glow_mat.emission = ART_GAZE_COLOR
			_art_glow_mat.emission_energy_multiplier = ART_GAZE_BASE_ENERGY
		_style_art_organic(art)
		# Phase A articulated rig (cached rest transforms): torso hub, head + ears + eyes, walking
		# legs + shins, and the claw group -> arm -> forearm -> claw chains.
		_art_body = _rig_cache("Watcher_Body", art)
		_art_head = _rig_cache("Watcher_Head", art)
		_rig_ear_l = _rig_cache("Watcher_Ear_L", art)
		_rig_ear_r = _rig_cache("Watcher_Ear_R", art)
		_rig_cache("Watcher_Eyes", art)
		_rig_leg_l = _rig_cache("Watcher_Leg_L", art)
		_rig_leg_r = _rig_cache("Watcher_Leg_R", art)
		_rig_shin_l = _rig_cache("Watcher_Shin_L", art)
		_rig_shin_r = _rig_cache("Watcher_Shin_R", art)
		_rig_arm_l = _rig_cache("Watcher_Arm_L", art)
		_rig_arm_r = _rig_cache("Watcher_Arm_R", art)
		_rig_forearm_l = _rig_cache("Watcher_Forearm_L", art)
		_rig_forearm_r = _rig_cache("Watcher_Forearm_R", art)
		_rig_claw_l = _rig_cache("Watcher_Claw_L", art)
		_rig_claw_r = _rig_cache("Watcher_Claw_R", art)
	else:
		_build_primitive_visuals(root)
	# No world-space nameplate / floating tag on the Watcher (identity is visual-only).


func _style_art_organic(art: Node3D) -> void:
	## Instance-local restyle (shared = false -> per-MeshInstance surface overrides only on this
	## Watcher; the shared imported GLB materials stay untouched).
	if art == null or not is_instance_valid(art):
		return
	ArtMaterials.restyle(art, "Flesh_Pale", ART_SKIN_TINT, -1.0, "albedo", false)
	ArtMaterials.restyle(art, "Bone", ART_BONE_TINT, -1.0, "albedo", false)
	ArtMaterials.restyle(art, "Membrane", ART_MEMBRANE_TINT, ART_MEMBRANE_GLOW, "both", false)


func _build_primitive_visuals(root: Node3D) -> void:
	# Tall, gaunt, long-limbed sentinel with a cluster of burning amber eyes.
	var pale: StandardMaterial3D = _make_material(Color(0.46, 0.45, 0.4), Color(0.0, 0.0, 0.0), 0.0, 0.85, 0.0)
	var dark: StandardMaterial3D = _make_material(Color(0.16, 0.15, 0.14), Color(0.0, 0.0, 0.0), 0.0, 0.9, 0.0)
	var eye_col := Color(1.0, 0.74, 0.38)
	_add_cylinder(root, 0.06, 0.045, 1.02, Vector3(-0.14, 0.51, 0.0), pale, Vector3(0.0, 0.0, 3.0), "LegL")
	_add_cylinder(root, 0.06, 0.045, 1.02, Vector3(0.14, 0.51, 0.0), pale, Vector3(0.0, 0.0, -3.0), "LegR")
	_add_box(root, Vector3(0.17, 0.07, 0.27), Vector3(-0.16, 0.035, -0.04), dark, Vector3.ZERO, "FootL")
	_add_box(root, Vector3(0.17, 0.07, 0.27), Vector3(0.16, 0.035, -0.04), dark, Vector3.ZERO, "FootR")
	_add_box(root, Vector3(0.4, 0.3, 0.22), Vector3(0.0, 1.08, 0.0), dark, Vector3.ZERO, "Hips")
	_add_box(root, Vector3(0.46, 0.74, 0.26), Vector3(0.0, 1.55, 0.02), pale, Vector3.ZERO, "Torso")
	_add_cylinder(root, 0.055, 0.045, 1.25, Vector3(-0.4, 1.25, 0.02), pale, Vector3(0.0, 0.0, 5.0), "ArmL")
	_add_cylinder(root, 0.055, 0.045, 1.25, Vector3(0.4, 1.25, 0.02), pale, Vector3(0.0, 0.0, -5.0), "ArmR")
	_add_box(root, Vector3(0.12, 0.06, 0.3), Vector3(-0.47, 0.62, -0.08), dark, Vector3.ZERO, "ClawL")
	_add_box(root, Vector3(0.12, 0.06, 0.3), Vector3(0.47, 0.62, -0.08), dark, Vector3.ZERO, "ClawR")
	_add_cylinder(root, 0.07, 0.08, 0.18, Vector3(0.0, 1.98, 0.0), dark, Vector3.ZERO, "Neck")
	_add_sphere(root, 0.17, Vector3(0.0, 2.12, -0.02), pale, Vector3(0.86, 1.2, 0.96), "Head")
	_add_eye(root, Vector3(-0.075, 2.14, -0.16), eye_col, 0.038, 4.0, "EyeL")
	_add_eye(root, Vector3(0.075, 2.14, -0.16), eye_col, 0.038, 4.0, "EyeR")
	_add_eye(root, Vector3(0.0, 2.2, -0.165), eye_col, 0.026, 4.4, "EyeC")


func _localize_art_material(mesh_root: Node, mat_name: String) -> StandardMaterial3D:
	## Duplicates the imported GLB material for this instance only and binds the copy to its surface.
	if mesh_root == null or not is_instance_valid(mesh_root) or not (mesh_root is Node):
		return null
	for mi in ArtMaterials.mesh_instances(mesh_root):
		if mi == null or mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(i)
			if mat is StandardMaterial3D and ArtMaterials.base_material_name(mat) == mat_name:
				var dup: StandardMaterial3D = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				mi.set_surface_override_material(i, dup)
				return dup
	return null


func _process(delta: float) -> void:
	# Visual-only animation (host and clients): gait, state poses, lunge/maul, glow.
	if _fx_swing > 0.0:
		_fx_swing = maxf(0.0, _fx_swing - delta)
	if _fx_windup > 0.0:
		_fx_windup = maxf(0.0, _fx_windup - delta)
	var blend: float = _tick_anim_clock(delta)
	# M6.5 audio (local, rate-limited): prowl growl while hunting (sparser idle growl while patrolling).
	if alive and _stun_time <= 0.0 and _has_flag(FLAG_VISIBLE):
		if _windup_remaining >= 0.0 or state_id == STATE_CHASE or state_id == STATE_ATTACK or _searching or state_id == STATE_INVESTIGATE:
			_sfx_rate("growl", "watcher_stalk_growl", 5.5, -7.5, 1.0, 24.0, 0.05)
		else:
			_sfx_rate("idle_growl", "watcher_stalk_growl", 11.0, -11.5, 0.9, 18.0, 0.05)
	var windup_target: float = 1.0 if ((_windup_remaining >= 0.0 or _fx_windup > 0.0) and alive and _stun_time <= 0.0) else 0.0
	_windup_pose = RigAnimator.damp(_windup_pose, windup_target, 16.0, delta)
	_apply_watcher_pose(delta, blend)
	_update_art_life(delta)


func _apply_watcher_pose(delta: float, blend: float) -> void:
	## Procedural Watcher stalker pose (all peers): alternating legs + knee lifts, opposite arm /
	## forearm / claw swing, body bob + forward lean (lower/faster in a chase), head scan/track,
	## ear twitch, wind-up coil (arms drawn back, crouched), maul lunge (arms/forearms/claws thrown
	## forward on the attack event + root lunge), stun droop/shake, death collapse, idle breathing.
	## Every rig node is driven from its cached rest transform each frame -> clean resets.
	var t: float = _anim_time
	var phase: float = _gait_phase
	var k_swing: float = clampf(_fx_swing / ART_LUNGE_TIME, 0.0, 1.0)
	var stunned: bool = (_stun_time > 0.0 or state_id == STATE_STUNNED) and alive
	var dead: bool = not alive
	var chasing: bool = state_id == STATE_CHASE or state_id == STATE_ATTACK or _windup_remaining >= 0.0
	var idle_amt: float = clampf(1.0 - blend, 0.0, 1.0)
	# ---- root: maul lunge only (forward pitch around the feet origin) ----
	if _visual_root != null and is_instance_valid(_visual_root):
		var target_rot: float = -0.36 * k_swing
		_visual_root.rotation.x = lerp_angle(_visual_root.rotation.x, target_rot, clampf(delta * 16.0, 0.0, 1.0))
		_visual_root.rotation.z = 0.0
		_visual_root.position = Vector3.ZERO
	# ---- torso hub: bob, lean, roll, crouch ----
	var bob_y: float = RigAnimator.bob(phase, 0.04 * blend)
	var pitch: float = -0.05 * blend - (0.10 * blend if chasing else 0.0)
	pitch += 0.10 * _windup_pose          # coil back slightly before the maul
	bob_y -= 0.10 * _windup_pose
	bob_y -= 0.08 * blend if chasing else 0.0
	var roll: float = RigAnimator.weight_shift(phase, 0.04) * blend
	pitch += RigAnimator.idle_breath(t, 0.018, 1.05) * idle_amt
	bob_y += RigAnimator.idle_breath(t, 0.012, 1.05) * idle_amt
	if stunned:
		bob_y -= 0.17
		pitch += 0.26
		roll += 0.03 * sin(t * 31.0)
	if dead:
		bob_y -= 0.46
		pitch -= 0.62
		roll += 0.22
	_rig_apply(_art_body, Vector3(pitch, 0.0, roll), Vector3(0.0, bob_y, 0.0))
	# ---- head: idle scanning, tracking while chasing, droop when stunned/dead ----
	var head_yaw: float = 0.0
	if chasing:
		head_yaw = 0.05 * sin(t * 3.1) + 0.04 * sin(phase) * blend
	else:
		head_yaw = 0.24 * sin(t * 0.7) + 0.06 * sin(t * 1.9 + 0.8) + 0.04 * sin(phase) * blend
	var head_pitch: float = RigAnimator.idle_breath(t + 0.5, 0.035, 1.1) * idle_amt
	head_pitch += 0.10 * _windup_pose - 0.16 * k_swing
	if stunned:
		head_pitch += 0.34
		head_yaw += 0.12 * sin(t * 26.0)
	if dead:
		head_pitch += 0.48
	_rig_apply(_art_head, Vector3(head_pitch, head_yaw, 0.03 * roll))
	# ---- ears: fan twitch, flare on wind-up ----
	var twitch_l: float = 0.06 * sin(t * 7.3 + 0.4) + 0.05 * sin(t * 1.7)
	var twitch_r: float = 0.06 * sin(t * 6.9 + 1.1) + 0.05 * sin(t * 1.9 + 0.6)
	_rig_apply(_rig_ear_l, Vector3(-0.14 * _windup_pose - 0.10 * k_swing, 0.0, twitch_l))
	_rig_apply(_rig_ear_r, Vector3(-0.14 * _windup_pose - 0.10 * k_swing, 0.0, -twitch_r))
	# ---- legs + shins: alternating stalker stride, knee bend/lift, coil crouch ----
	var hip_amp: float = 0.50 * blend
	var knee_amp: float = 0.80 * blend
	var crouch: float = 0.20 * _windup_pose + (0.28 if stunned else 0.0) + (0.50 if dead else 0.0)
	_rig_apply(_rig_leg_l, Vector3(RigAnimator.step_swing(phase, 0, hip_amp) + crouch * 0.6, 0.0, 0.02 * blend))
	_rig_apply(_rig_leg_r, Vector3(RigAnimator.step_swing(phase, 1, hip_amp) + crouch * 0.6, 0.0, -0.02 * blend))
	_rig_apply(_rig_shin_l, Vector3(-RigAnimator.step_lift(phase, 0, knee_amp) - crouch * 1.2, 0.0, 0.0))
	_rig_apply(_rig_shin_r, Vector3(-RigAnimator.step_lift(phase, 1, knee_amp) - crouch * 1.2, 0.0, 0.0))
	# ---- arms: swing opposite the legs; wind-up draws them back; the maul throws them forward ----
	var arm_amp: float = 0.34 * blend
	var arm_swing_l: float = RigAnimator.step_swing(phase, 1, arm_amp)     # opposite left leg
	var arm_swing_r: float = RigAnimator.step_swing(phase, 0, arm_amp)     # opposite right leg
	var fore_swing_l: float = RigAnimator.step_swing(phase, 1, 0.18 * blend) - 0.10 * blend
	var fore_swing_r: float = RigAnimator.step_swing(phase, 0, 0.18 * blend) - 0.10 * blend
	var idle_arm: float = RigAnimator.idle_breath(t, 0.04, 1.2) * idle_amt
	var coil: float = -0.58 * _windup_pose
	var maul: float = 0.64 * k_swing
	var droop: float = 0.16 * (1.0 if stunned else 0.0) + 0.32 * (1.0 if dead else 0.0)
	_rig_apply(_rig_arm_l, Vector3(arm_swing_l + coil + maul + droop + idle_arm, 0.0, -0.05 * _windup_pose - 0.06 * k_swing))
	_rig_apply(_rig_arm_r, Vector3(arm_swing_r + coil + maul + droop - idle_arm * 0.6, 0.0, 0.05 * _windup_pose + 0.06 * k_swing))
	_rig_apply(_rig_forearm_l, Vector3(fore_swing_l - 0.36 * _windup_pose + 0.46 * k_swing + droop, 0.0, 0.0))
	_rig_apply(_rig_forearm_r, Vector3(fore_swing_r - 0.36 * _windup_pose + 0.46 * k_swing + droop, 0.0, 0.0))
	_rig_apply(_rig_claw_l, Vector3(0.05 * sin(phase) * blend - 0.34 * _windup_pose - 0.48 * k_swing + 0.20 * droop, 0.0, 0.0))
	_rig_apply(_rig_claw_r, Vector3(0.05 * sin(phase + PI) * blend - 0.34 * _windup_pose - 0.48 * k_swing + 0.20 * droop, 0.0, 0.0))
	# Claw group (holds both arm chains): small wind-up tuck / maul thrust on the group as well.
	if _art_claws != null and is_instance_valid(_art_claws):
		_art_claws.position = Vector3.ZERO + Vector3(0.0, 0.03 * k_swing, -0.07 * k_swing)
		_art_claws.rotation = Vector3(-0.08 * _windup_pose - 0.06 * k_swing, 0.0, 0.0)


func _update_art_life(delta: float) -> void:
	## Deterministic eye-glow pulse driven by replicated state (art model only). The imported
	## E_Gaze_Amber is duplicated per instance so each Watcher pulses independently.
	if _art_root == null or not is_instance_valid(_art_root):
		return
	_art_time += delta
	var eye_scale: float = 1.0
	var glow_energy: float = ART_GAZE_BASE_ENERGY
	if not alive:
		eye_scale = 0.85
		glow_energy = 0.0
	elif _stun_time > 0.0 or state_id == STATE_STUNNED:
		eye_scale = 0.9
		glow_energy = 0.45 + 0.1 * sin(_art_time * 1.4)
	elif state_id == STATE_CHASE or state_id == STATE_ATTACK or _windup_remaining >= 0.0:
		eye_scale = 1.0 + 0.08 * sin(_art_time * 6.2)
		glow_energy = ART_GAZE_CHASE_ENERGY + 0.75 * sin(_art_time * 6.2)
	elif state_id == STATE_INVESTIGATE or _searching:
		eye_scale = 1.0 + 0.04 * sin(_art_time * 3.1)
		glow_energy = 3.1 + 0.4 * sin(_art_time * 4.4)
	else:
		eye_scale = 1.0 + 0.02 * sin(_art_time * 2.0)
		glow_energy = ART_GAZE_BASE_ENERGY + 0.2 * sin(_art_time * 2.0)
	if _art_eyes != null and is_instance_valid(_art_eyes):
		_art_eyes.scale = Vector3.ONE * eye_scale
	if _art_glow_mat != null:
		_art_glow_mat.emission_energy_multiplier = maxf(0.0, glow_energy)


# ===========================================================================
# Perception (host): sight only — noise is ignored (apply_noise -> base no-op)
# ===========================================================================

func get_detect_range(p: Node) -> float:
	## Effective frontal detection range against `p`: 17 m with the chest lamp lit, 4.8 m crouched
	## in the dark, 8.5 m standing in the dark.
	if _player_lamp_active(p):
		return DETECT_RANGE + LAMP_BONUS_RANGE
	if _is_player_crouched(p):
		return DETECT_RANGE_CROUCH_DARK
	return DETECT_RANGE


func _forward_xz() -> Vector3:
	return Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))


func _can_see_player(p: Node, fov_cos: float = FOV_COS) -> bool:
	## True when the Watcher can see `p` right now:
	##  - LOS ray on the world layer (1) from the Watcher head (~1.7 m) to the player's chest,
	##    head or look origin must be clear;
	##  - inside the ~75 degree frontal FOV within the detection range (8.5 m standing in the
	##    dark, 4.8 m crouched with the lamp off, +8.5 m when the chest lamp is active);
	##  - an active chest lamp is also conspicuous OUTSIDE the FOV up to 11.5 m unobstructed;
	##  - within PROXIMITY_RANGE (2.4 m) with clear LOS regardless of facing.
	if p == null or not is_instance_valid(p) or not _is_player_alive(p) or not (p is Node3D):
		return false
	var ppos: Vector3 = (p as Node3D).global_position
	if absf(ppos.y - global_position.y) > 2.5:
		return false
	var dx: float = ppos.x - global_position.x
	var dz: float = ppos.z - global_position.z
	var dist: float = Vector2(dx, dz).length()
	var head: Vector3 = global_position + Vector3(0.0, HEAD_HEIGHT, 0.0)
	var crouched: bool = _is_player_crouched(p)
	var chest: Vector3 = _player_chest_pos(p, crouched)
	var top: Vector3 = ppos + Vector3(0.0, 0.95 if crouched else 1.62, 0.0)
	var look_pt: Vector3 = top
	if p.has_method("get_look_origin"):
		var lo: Variant = p.call("get_look_origin")
		if lo is Vector3:
			look_pt = lo as Vector3
	var los: bool = _has_clear_los(head, chest) or _has_clear_los(head, top) or _has_clear_los(head, look_pt)
	if not los:
		return false
	if dist <= PROXIMITY_RANGE:
		return true
	var in_fov: bool = true
	if dist > 0.001:
		var fwd: Vector3 = _forward_xz()
		in_fov = (fwd.x * dx + fwd.z * dz) / dist >= fov_cos
	var lamp_on: bool = _player_lamp_active(p)
	if lamp_on:
		if in_fov and dist <= DETECT_RANGE + LAMP_BONUS_RANGE:
			return true
		# A lit chest lamp draws its gaze even from behind / outside the cone when unobstructed.
		return dist <= LAMP_OUTSIDE_FOV_RANGE
	if not in_fov:
		return false
	var reach: float = DETECT_RANGE_CROUCH_DARK if crouched else DETECT_RANGE
	return dist <= reach


func can_see_player(p: Node) -> bool:
	## Public test/debug wrapper around the sight check.
	return _can_see_player(p)


func _host_scan_sight() -> void:
	## Scans every living player and keeps the best visible one (nearest; lamp-lit targets and
	## the current target get a small preference).
	_seen_now = false
	_seen_peer = 0
	_seen_pos = Vector3.ZERO
	var best_score := INF
	for p in _get_living_players():
		if not (p is Node3D):
			continue
		if not _can_see_player(p):
			continue
		var ppos: Vector3 = (p as Node3D).global_position
		var score: float = _flat_distance(global_position, ppos)
		if _player_lamp_active(p):
			score -= 4.0
		if _peer_of(p) == target_peer:
			score -= 1.0
		if score < best_score:
			best_score = score
			_seen_now = true
			_seen_peer = _peer_of(p)
			_seen_pos = ppos


# ===========================================================================
# Host AI
# ===========================================================================

func _on_spawn_grace_tick(delta: float) -> void:
	## Floor-start grace: no scanning/acquiring, no wind-up, stand still.
	_seen_now = false
	_seen_peer = 0
	target_peer = 0
	_searching = false
	_search_timer = 0.0
	_unseen_timer = 0.0
	_has_last_seen = false
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	super._on_spawn_grace_tick(delta)


func _ai_tick(delta: float) -> void:
	if not alive:
		return
	if _tick_attack_windup(delta):
		return
	if _attack_anim > 0.0:
		_attack_anim -= delta
		_hold_position(delta)
		_face_last_seen()
		_set_state(STATE_ATTACK)
		if _attack_anim <= 0.0:
			_attack_anim = 0.0
			_set_state(STATE_CHASE if _has_live_target() else STATE_PATROL)
		return
	# ---- perception scan ----
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = SCAN_INTERVAL
		_host_scan_sight()
		if _seen_now:
			if target_peer == 0:
				_detect_count += 1
			target_peer = _seen_peer
			_last_seen_pos = _seen_pos
			_has_last_seen = true
			_unseen_timer = 0.0
	# ---- target tracking ----
	if target_peer != 0:
		var tp: Node = _get_player_by_peer(target_peer)
		if tp == null or not is_instance_valid(tp) or not _is_player_alive(tp) or not (tp is Node3D):
			_drop_target()
		elif not _seen_now:
			_unseen_timer += delta
			if _unseen_timer >= LOSE_TARGET_TIME:
				_begin_search(_last_seen_pos)
	if target_peer != 0:
		_tick_hunt(delta)
		return
	if _searching:
		_tick_search(delta)
		return
	_tick_patrol(delta)


func _has_live_target() -> bool:
	if target_peer == 0:
		return false
	var tp: Node = _get_player_by_peer(target_peer)
	return tp != null and is_instance_valid(tp) and _is_player_alive(tp)


func _chase_speed() -> float:
	return maxf(move_speed * 1.25, CHASE_SPEED_MIN)


func _face_last_seen() -> void:
	var tp: Node = _get_player_by_peer(target_peer) if target_peer != 0 else null
	if _seen_now and tp != null and is_instance_valid(tp) and tp is Node3D:
		_face_point((tp as Node3D).global_position)
	else:
		_face_point(_last_seen_pos)


func _drop_target() -> void:
	## Target died / vanished: go look where it was last seen, then patrol.
	if _has_last_seen:
		_begin_search(_last_seen_pos)
	else:
		target_peer = 0
		_set_flag(FLAG_AGGRESSIVE, false)
		_set_state(STATE_PATROL)
		_has_patrol_target = false
		_patrol_wait = 0.4


func _tick_hunt(delta: float) -> void:
	var tp: Node = _get_player_by_peer(target_peer)
	if tp == null or not is_instance_valid(tp) or not _is_player_alive(tp) or not (tp is Node3D):
		_drop_target()
		return
	var tpos: Vector3 = (tp as Node3D).global_position
	var goal: Vector3 = tpos if _seen_now else _last_seen_pos
	var goal_dist: float = _flat_distance(global_position, goal)
	var target_dist: float = _flat_distance(global_position, tpos)
	_set_flag(FLAG_AGGRESSIVE, true)
	_face_point(goal)
	# In reach of the target it can currently see: telegraphed claw wind-up.
	if _seen_now and target_dist <= attack_range and _attack_cd <= 0.0 and _windup_remaining < 0.0:
		_begin_attack_windup(tp)
		return
	if _attack_cd > 0.0 and _seen_now and target_dist <= attack_range + 0.35:
		_hold_position(delta)
		_set_state(STATE_CHASE)
		return
	if goal_dist <= maxf(0.75, attack_range - 0.3):
		# Reached the last-seen spot (or hovering at the edge of reach) with no sight: wait + scan.
		_hold_position(delta)
		_set_state(STATE_CHASE if _seen_now else STATE_INVESTIGATE)
		return
	_set_state(STATE_CHASE if _seen_now else STATE_INVESTIGATE)
	_move_towards(goal, _chase_speed(), delta, maxf(0.8, attack_range - 0.3), true, true)


# ---- Search / patrol ----------------------------------------------------------

func _begin_search(origin: Vector3) -> void:
	target_peer = 0
	_set_flag(FLAG_AGGRESSIVE, false)
	_searching = true
	_search_timer = SEARCH_TIME
	_search_origin = origin
	_search_point = origin
	_has_search_point = false
	_search_move_timer = 0.0
	_unseen_timer = 0.0
	_has_last_seen = false
	_set_state(STATE_INVESTIGATE)


func _end_search() -> void:
	_searching = false
	_search_timer = 0.0
	target_peer = 0
	_has_patrol_target = false
	_patrol_wait = 0.5
	_set_state(STATE_PATROL)


func _tick_search(delta: float) -> void:
	_search_timer -= delta
	if _search_timer <= 0.0:
		_end_search()
		_hold_position(delta)
		return
	_search_move_timer -= delta
	if _search_move_timer <= 0.0 or not _has_search_point:
		_search_move_timer = 1.1
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = _rng.randf_range(0.8, 2.6)
		_search_point = _search_origin + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		_search_point.y = global_position.y
		_has_search_point = true
	_set_state(STATE_INVESTIGATE)
	if _flat_distance(global_position, _search_point) > 0.45 and _stuck_time < 1.2:
		_move_towards(_search_point, maxf(1.8, move_speed * 0.6), delta, 0.4, true, true)
	elif _stuck_time >= 1.2:
		_has_search_point = false
		_hold_position(delta)
	else:
		_hold_position(delta)


func _tick_patrol(delta: float) -> void:
	_patrol_wait -= delta
	if _has_patrol_target and _flat_distance(global_position, _patrol_target) > 0.7:
		_set_state(STATE_PATROL)
		_move_towards(_patrol_target, maxf(1.6, move_speed * 0.45), delta, 0.6, true, true)
		if _stuck_time > 1.0:
			_has_patrol_target = false
			_patrol_wait = 0.3
	elif _patrol_wait > 0.0:
		_set_state(STATE_PATROL)
		# Slow sweep so the frontal gaze cone pans across the room while waiting.
		_yaw_target += delta * 0.9
		_hold_position(delta)
	else:
		_set_state(STATE_PATROL)
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = _rng.randf_range(PATROL_MIN_RADIUS, PATROL_RADIUS)
		_patrol_target = Vector3(home_position.x + cos(ang) * rad, global_position.y, home_position.z + sin(ang) * rad)
		_has_patrol_target = true
		_patrol_wait = _rng.randf_range(1.2, 2.4)


# ---- Attack ---------------------------------------------------------------------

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
	_host_event("windup", {"target_peer": _windup_target_peer, "duration": WINDUP_TIME})


func _tick_attack_windup(delta: float) -> bool:
	if _windup_remaining < 0.0:
		return false
	_windup_remaining -= delta
	_hold_position(delta)
	_face_last_seen()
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
	if hit and target != null and is_instance_valid(target) and target is Node3D:
		_face_point((target as Node3D).global_position)
		_set_state(STATE_ATTACK)
	else:
		_set_state(STATE_CHASE if _has_live_target() else STATE_PATROL)


# ---- Hooks ------------------------------------------------------------------------

func _on_stunned(duration: float) -> void:
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	super._on_stunned(duration)


func _on_stun_ended() -> void:
	_patrol_wait = 0.2


func _windup_reset_on_death() -> void:
	_windup_remaining = -1.0
	_windup_target_peer = 0
	_attack_anim = 0.0
	_fx_swing = 0.0


func _on_enemy_event(kind: String, data: Dictionary) -> void:
	match kind:
		"windup":
			_fx_windup = maxf(0.05, _as_float(data.get("duration", WINDUP_TIME), WINDUP_TIME))
			_sfx_rate("windup", "watcher_stalk_growl", 0.6, -3.5, 1.18, 26.0, 0.04)
		"attack":
			_fx_windup = 0.0
			_fx_swing = 0.28
			_sfx_play("watcher_attack_swipe", -3.0, 1.0, 26.0, 0.06)
		"damaged":
			_sfx_rate("hurt", "watcher_hurt", 0.35, -4.0, 1.0, 24.0, 0.05)
		"stunned":
			_fx_windup = 0.0
			_fx_swing = 0.0
			_sfx_play("watcher_stun", -4.0, 1.0, 24.0, 0.0)
		"death":
			_fx_windup = 0.0
			_fx_swing = 0.0
			_sfx_play("watcher_death", -3.5, 1.0, 28.0, 0.0)
		_:
			pass


# ===========================================================================
# Info / bestiary
# ===========================================================================

func get_state_info() -> Dictionary:
	var info: Dictionary = super.get_state_info()
	info["seen_now"] = _seen_now
	info["seen_peer"] = _seen_peer
	info["has_last_seen"] = _has_last_seen
	info["last_seen_pos"] = _last_seen_pos
	info["unseen_timer"] = _unseen_timer
	info["detect_count"] = _detect_count
	info["searching"] = _searching
	info["search_timer"] = _search_timer
	info["windup_remaining"] = _windup_remaining
	info["windup_pose"] = _windup_pose
	info["art_rig"] = _art_body != null and _rig_leg_l != null and _rig_arm_l != null and _art_head != null
	return info


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Turn your chest lamp off (F) when it is near: a lit lamp is visible to the Watcher out to ~17 m in front and still draws its gaze from behind out to ~11.5 m.",
		"Crouch and douse the lamp to slip past: a crouched, dark runner is only spotted inside about 5 m in its frontal gaze.",
		"Break line of sight behind a wall or crate and keep moving — it chases your last-seen spot, then loses you after about four seconds.",
		"Its claw hits for 52: two hits kill a fresh chassis, so stay out of its frontal cone while the light is on.",
	]
	return {
		"name": "The Watcher",
		"category": "enemy",
		"lore": "A tall, long-limbed sentinel with a cluster of burning amber eyes — the old eyed hunter rebuilt for the dark. It hunts by sight alone and is drawn to your chest lamp: a lit lamp betrays you far beyond its gaze cone, while a crouched runner in darkness can pass within a few metres unseen. Once it locks on it stalks your last-seen position and claws for 52 — turn the lamp off, crouch and break line of sight.",
		"survival_tips": tips,
	}
