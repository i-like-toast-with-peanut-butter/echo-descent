class_name ListenerEnemy
extends BaseEnemy
## Echo Descent — Listener: blind, fast hunter that tracks noise events.
## Ignores vision entirely. Sprint footsteps, loud voices and alarms pull it to the
## noise origin; it attacks anything close while alerted, then searches briefly and
## returns to patrol. Contract: ROADMAP.md §5.12.

## Blind, acoustic-only hunter: it maps the facility by sound alone (no lamp/sight detection).
## M5 fairness: tighter hearing (0.05 -> fresh range 20 m), longer trail memory (6 s).
## Lethality retune: a LANDED strike is always lethal (9999 — kills 100 HP or 190 HP in one blow):
## silence is the only defense. The blow is telegraphed (0.85 s first-contact wind-up, 0.55 s
## follow-up swings, 1.8 s cooldown). After a kill it stays occupied tearing the victim's robot
## chassis apart for FEED_DURATION (~8 s, state 8), ignoring everything — survivors can escape or
## interrupt it with a Stun Baton (a stun cancels the feed immediately).
const NOISE_SCORE_THRESHOLD := 0.05
const LOSE_TARGET_TIME := 6.0
const SEARCH_TIME := 4.0
const PATROL_RADIUS := 6.0
const PATROL_MIN_RADIUS := 2.0
const ATTACK_ANIM_TIME := 0.45
## Attack telegraph: the first swing of an engagement takes ENGAGE_WINDUP_TIME before it can land;
## follow-up swings use WINDUP_TIME. The cooldown starts with the wind-up, so hit-to-hit spacing
## is max(attack_cooldown, wind-up).
const ENGAGE_WINDUP_TIME := 0.85
const WINDUP_TIME := 0.55
const WINDUP_REACH_SLACK := 0.45
## Nominal listed strike stat (used as the printed bestiary figure); the landed blow is lethal.
const STRIKE_DAMAGE := 40.0
const LETHAL_STRIKE_DAMAGE := 9999.0
const ATTACK_COOLDOWN := 1.8
## How long the Listener stays occupied dismembering a victim's chassis after a lethal strike.
const FEED_DURATION := 8.0
const NOISE_VERTICAL_LIMIT := 4.0
const ART_SONAR_BASE_ENERGY := 1.02
const ART_LUNGE_TIME := 0.28
## Art pack: the Tympanum Listener (`enemy_listener` GLB) is a hunched, non-humanoid acoustic
## predator facing -Z: body origin at the feet, 4 folded mantis forelimbs (`Listener_Claws`) at
## the chest, and a big ear/sonar dish (`Listener_Ears` + `Listener_SonarGlow`, shared pivot at
## chest height) spanning y ~0.57..2.03 m. Everything below pivots around those nodes.
const ART_EAR_PIVOT := Vector3(0.0, 1.24, -0.44)
const ART_CLAW_SLASH_DIP := 0.14
const ART_CLAW_SLASH_Z := 0.09
## Tearing animation (feeding) tuning — deterministic, headless-safe procedural offsets around
## the feet origin; negative rotation.x hunches the body FORWARD (toward -Z, the victim).
const FEED_HUNCH := -0.42
const FEED_BOB_AMP := 0.05
const FEED_LUNGE_Z := 0.16
const FEED_GLOW_BASE := 1.45
## Instance-local restyle of the imported organics (imported Tympanum GLB: Flesh_Pale
## 0.64,0.65,0.62; Bone 0.71,0.68,0.60; Membrane 0.49,0.55,0.49 emitting; plus Hide_Blue skin,
## Chitin_* plates, Vein_Green vessels). The pale organics read near-white under the chest lamp,
## so tone them to a sickly pale grey-green / darker bone and pull the ear-membrane glow down so
## the sonar pulse stays the brightest thing on the creature.
const ART_SKIN_TINT := Color(0.45, 0.49, 0.41)
const ART_BONE_TINT := Color(0.50, 0.47, 0.38)
const ART_MEMBRANE_TINT := Color(0.30, 0.37, 0.30)
const ART_MEMBRANE_GLOW := 0.55

## A noise qualifies when `loudness / max(1, distance) >= hearing_threshold`.
var hearing_threshold: float = NOISE_SCORE_THRESHOLD
## Seconds spent feeding on a victim after a lethal strike (exported; tests may shorten it).
@export var feed_duration: float = FEED_DURATION

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _target_pos: Vector3 = Vector3.ZERO
var _has_target: bool = false
var _noise_timer: float = 0.0
var _searching: bool = false
var _search_timer: float = 0.0
var _search_origin: Vector3 = Vector3.ZERO
var _search_point: Vector3 = Vector3.ZERO
var _has_search_point: bool = false
var _search_move_timer: float = 0.0
var _patrol_target: Vector3 = Vector3.ZERO
var _has_patrol_target: bool = false
var _patrol_wait: float = 0.0
var _attack_anim: float = 0.0
var _fx_swing: float = 0.0
var _noise_events: int = 0
var _windup_remaining: float = -1.0
var _windup_target_peer: int = 0
var _first_contact: bool = true

# Feeding (post-kill dismemberment, state 8)
var _feeding: bool = false
var _feed_left: float = 0.0
var _feed_target_peer: int = 0
var _feed_facing_pos: Vector3 = Vector3.ZERO
var _feed_anim_time: float = 0.0
var _feed_events: int = 0
var _feed_events_recv: int = 0
var _feed_pose_active: bool = false

# Art pack (Blender GLB) state. Null when the model is missing -> primitive fallback is used.
var _art_root: Node3D = null
var _art_ears: Node3D = null
var _art_claws: Node3D = null
var _art_sonar_glow: Node3D = null
var _art_glow_mat: StandardMaterial3D = null
var _art_time: float = 0.0
var _claws_rest_pos: Vector3 = Vector3.ZERO
var _claws_rest_rot: Vector3 = Vector3.ZERO
## Animated rig parts of the Tympanum (cached rest transforms live in BaseEnemy._rig_rest).
var _art_body: Node3D = null
var _rig_hind_l: Node3D = null
var _rig_hind_r: Node3D = null
var _rig_shin_l: Node3D = null
var _rig_shin_r: Node3D = null
var _rig_tail: Node3D = null
var _rig_forelimbs: Array = []
var _rig_forearms: Array = []
## Smoothed wind-up coil weight (0 = normal, 1 = full telegraph coil).
var _windup_pose: float = 0.0
## Client-side wind-up timer fed by the reliable "windup" event (host uses `_windup_remaining`).
var _fx_windup: float = 0.0
## Alternates listener_gait_click_1 / _2 on foot plants.
var _sfx_step_parity: int = 0


func _init() -> void:
	display_name = "Listener"
	max_health = 70.0
	move_speed = 4.8
	attack_damage = STRIKE_DAMAGE
	attack_range = 1.9
	attack_cooldown = ATTACK_COOLDOWN
	stun_duration = 5.0
	gait_stride_length = 1.3


# ===========================================================================
# Setup / visuals
# ===========================================================================

func _setup_enemy() -> void:
	_sfx_setup("listener")
	_sfx_prime("sonar_pulse")
	_sfx_prime("ear_twitch")
	_sfx_step_parity = 0
	_rng.seed = hash(enemy_id + "_listener") + spawn_floor * 7919
	_target_pos = home_position
	_has_target = false
	_noise_timer = 0.0
	_searching = false
	_search_timer = 0.0
	_has_search_point = false
	_has_patrol_target = false
	_patrol_wait = 0.6
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	_first_contact = true
	_feeding = false
	_feed_left = 0.0
	_feed_target_peer = 0
	_feed_anim_time = 0.0
	_feed_pose_active = false
	_windup_pose = 0.0
	var listening: bool = _is_host_mode()
	if listening and state_id == STATE_IDLE:
		_set_state(STATE_PATROL)


func _create_collision_shape() -> Shape3D:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.36
	shape.height = 2.15
	return shape


func _collision_center_y() -> float:
	return 1.075


func _build_visuals(root: Node3D) -> void:
	# Prefer the Blender art-pack model (Tympanum: hunched, non-humanoid eyeless acoustic
	# predator — Listener_Body, 4 folded mantis forelimbs Listener_Claws, ear dish Listener_Ears
	# + sonar core Listener_SonarGlow sharing the chest-height pivot ART_EAR_PIVOT).
	# The primitive build below stays as the fallback when the GLB is unavailable.
	var art: Node3D = ArtLibrary.model("enemy_listener")
	if art != null:
		root.add_child(art)
		_art_root = art
		_art_ears = ArtLibrary.find_part(art, "Listener_Ears")
		_art_claws = ArtLibrary.find_part(art, "Listener_Claws")
		_art_sonar_glow = ArtLibrary.find_part(art, "Listener_SonarGlow")
		if _art_claws != null:
			_claws_rest_pos = _art_claws.position
			_claws_rest_rot = _art_claws.rotation
		# Phase A articulated rig nodes (cached rest transforms): torso hub + hind legs + tail +
		# the 4 folded mantis forelimbs (upper) and their forearms, plus the shared ear/sonar dish.
		_art_body = _rig_cache("Listener_Body", art)
		_rig_hind_l = _rig_cache("Listener_Hind_L", art)
		_rig_hind_r = _rig_cache("Listener_Hind_R", art)
		_rig_shin_l = _rig_cache("Listener_Shin_L", art)
		_rig_shin_r = _rig_cache("Listener_Shin_R", art)
		_rig_tail = _rig_cache("Listener_Tail", art)
		_rig_forelimbs.clear()
		_rig_forearms.clear()
		for _limb_name in ["UL", "UR", "LL", "LR"]:
			_rig_forelimbs.append(_rig_cache("Listener_Forelimb_" + _limb_name, art))
			_rig_forearms.append(_rig_cache("Listener_Forearm_" + _limb_name, art))
		_rig_cache("Listener_Ears", art)
		_rig_cache("Listener_SonarGlow", art)
		# Localize the glow material for this instance (GLB materials are shared across instances).
		_art_glow_mat = _localize_art_material(_art_sonar_glow, "E_Bio_Green")
		if _art_glow_mat != null:
			_art_glow_mat.emission_enabled = true
			_art_glow_mat.emission = Color(0.73, 1.0, 0.69)
			_art_glow_mat.emission_energy_multiplier = ART_SONAR_BASE_ENERGY
		_style_art_organic(art)
	else:
		_build_primitive_visuals(root)
	# No world-space nameplate / floating tag on the Listener (identity is visual-only).


func _style_art_organic(art: Node3D) -> void:
	## Instance-local restyle (shared = false -> per-MeshInstance surface overrides on this
	## Listener only; the shared imported GLB materials stay untouched).
	if art == null or not is_instance_valid(art):
		return
	ArtMaterials.restyle(art, "Flesh_Pale", ART_SKIN_TINT, -1.0, "albedo", false)
	ArtMaterials.restyle(art, "Bone", ART_BONE_TINT, -1.0, "albedo", false)
	ArtMaterials.restyle(art, "Membrane", ART_MEMBRANE_TINT, ART_MEMBRANE_GLOW, "both", false)


func _build_primitive_visuals(root: Node3D) -> void:
	# Tall, gaunt, eyeless humanoid with oversized ears and glowing ear slits.
	var pale: StandardMaterial3D = _make_material(Color(0.44, 0.42, 0.47), Color(0.0, 0.0, 0.0), 0.0, 0.85, 0.0)
	var dark: StandardMaterial3D = _make_material(Color(0.15, 0.14, 0.17), Color(0.0, 0.0, 0.0), 0.0, 0.9, 0.0)
	var ear_mat: StandardMaterial3D = _make_material(Color(0.36, 0.33, 0.38), Color(0.0, 0.0, 0.0), 0.0, 0.8, 0.0)
	var slit_color := Color(1.0, 0.32, 0.72)
	var slit_mat: StandardMaterial3D = _make_material(slit_color.darkened(0.25), slit_color, 4.0, 0.3, 0.0)
	slit_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	# Legs + feet.
	_add_cylinder(root, 0.055, 0.04, 0.96, Vector3(-0.13, 0.48, 0.0), pale, Vector3(0.0, 0.0, 3.0), "LegL")
	_add_cylinder(root, 0.055, 0.04, 0.96, Vector3(0.13, 0.48, 0.0), pale, Vector3(0.0, 0.0, -3.0), "LegR")
	_add_box(root, Vector3(0.16, 0.07, 0.26), Vector3(-0.15, 0.035, -0.04), dark, Vector3.ZERO, "FootL")
	_add_box(root, Vector3(0.16, 0.07, 0.26), Vector3(0.15, 0.035, -0.04), dark, Vector3.ZERO, "FootR")
	_add_box(root, Vector3(0.12, 0.34, 0.12), Vector3(-0.13, 0.84, 0.0), dark, Vector3.ZERO, "KneeL")
	_add_box(root, Vector3(0.12, 0.34, 0.12), Vector3(0.13, 0.84, 0.0), dark, Vector3.ZERO, "KneeR")

	# Hips, narrow torso and shoulders.
	_add_box(root, Vector3(0.34, 0.16, 0.2), Vector3(0.0, 0.98, 0.0), dark, Vector3.ZERO, "Hips")
	_add_box(root, Vector3(0.4, 0.68, 0.24), Vector3(0.0, 1.36, 0.02), pale, Vector3.ZERO, "Torso")
	_add_box(root, Vector3(0.52, 0.16, 0.27), Vector3(0.0, 1.68, 0.02), ear_mat, Vector3.ZERO, "Shoulders")
	for i in 3:
		_add_box(root, Vector3(0.3, 0.025, 0.02), Vector3(0.0, 1.2 + 0.13 * float(i), -0.105), dark, Vector3.ZERO, "Rib%d" % i)

	# Long arms hanging past the knees.
	_add_cylinder(root, 0.05, 0.04, 1.1, Vector3(-0.37, 1.1, 0.02), pale, Vector3(0.0, 0.0, 4.0), "ArmL")
	_add_cylinder(root, 0.05, 0.04, 1.1, Vector3(0.37, 1.1, 0.02), pale, Vector3(0.0, 0.0, -4.0), "ArmR")
	_add_sphere(root, 0.075, Vector3(-0.41, 0.54, 0.02), pale, Vector3(0.8, 1.4, 0.8), "HandL")
	_add_sphere(root, 0.075, Vector3(0.41, 0.54, 0.02), pale, Vector3(0.8, 1.4, 0.8), "HandR")

	# Neck and eyeless head with a smooth blank face plate.
	_add_cylinder(root, 0.06, 0.07, 0.2, Vector3(0.0, 1.83, 0.0), dark, Vector3.ZERO, "Neck")
	_add_sphere(root, 0.16, Vector3(0.0, 2.0, -0.03), pale, Vector3(0.82, 1.3, 0.98), "Head")
	_add_sphere(root, 0.125, Vector3(0.0, 1.985, -0.115), ear_mat, Vector3(0.86, 1.15, 0.45), "FacePlate")

	# Oversized ear cones opening outward, with glowing inner slits.
	_add_cylinder(root, 0.035, 0.3, 0.15, Vector3(-0.36, 2.04, 0.02), ear_mat, Vector3(0.0, 0.0, -90.0), "EarL")
	_add_cylinder(root, 0.035, 0.3, 0.15, Vector3(0.36, 2.04, 0.02), ear_mat, Vector3(0.0, 0.0, 90.0), "EarR")
	_add_box(root, Vector3(0.03, 0.2, 0.05), Vector3(-0.435, 2.04, -0.02), slit_mat, Vector3(0.0, 0.0, 8.0), "EarSlitL")
	_add_box(root, Vector3(0.03, 0.2, 0.05), Vector3(0.435, 2.04, -0.02), slit_mat, Vector3(0.0, 0.0, -8.0), "EarSlitR")
	_add_box(root, Vector3(0.02, 0.12, 0.04), Vector3(-0.447, 2.04, 0.09), slit_mat, Vector3.ZERO, "EarSlitL2")
	_add_box(root, Vector3(0.02, 0.12, 0.04), Vector3(0.447, 2.04, 0.09), slit_mat, Vector3.ZERO, "EarSlitR2")


func _process(delta: float) -> void:
	# Visual-only animation (host and clients): gait, state poses, attack lunge, feeding, glow.
	if _fx_swing > 0.0:
		_fx_swing = maxf(0.0, _fx_swing - delta)
	if _fx_windup > 0.0:
		_fx_windup = maxf(0.0, _fx_windup - delta)
	var blend: float = _tick_anim_clock(delta)
	# M6.5 audio (local, rate-limited on every peer): sparse sonar pulse + ear twitch while
	# active, and tearing rips while feeding on a carcass (never per-frame spam).
	if alive and _stun_time <= 0.0 and _has_flag(FLAG_VISIBLE):
		if _is_feeding_visual():
			_sfx_rate("feed_rip", "listener_feed_rip", 0.72, -4.5, 1.0, 22.0, 0.10)
		else:
			_sfx_rate("sonar_pulse", "listener_sonar_pulse", 4.5, -9.0, 1.0, 22.0, 0.05)
			_sfx_rate("ear_twitch", "listener_ear_twitch", 8.0, -10.0, 1.0, 16.0, 0.08)
	var windup_target: float = 1.0 if ((_windup_remaining >= 0.0 or _fx_windup > 0.0) and alive and _stun_time <= 0.0 and not _is_feeding_visual()) else 0.0
	_windup_pose = RigAnimator.damp(_windup_pose, windup_target, 16.0, delta)
	if _is_feeding_visual():
		# Tearing animation: deterministic procedural offsets driven by the local feed clock.
		_feed_anim_time += delta
		_apply_feed_pose(blend)
		_update_art_life(delta)
		return
	if _feed_pose_active:
		_reset_feed_pose()
	_apply_listener_pose(delta, blend)
	_update_art_life(delta)


func _apply_listener_pose(delta: float, blend: float) -> void:
	## Procedural Tympanum pose (all peers): distance-driven hind-leg gait (alternating hips + knee
	## lifts), body bob/lean/roll, tail sway, folded forelimb counter-sway, ear-dish quiver, plus
	## state poses: wind-up coil, attack lash (root lunge + forelimb unfurl), stun droop/shake,
	## death collapse and idle breathing/twitch. Every rig node is driven from its cached rest
	## transform each frame, so poses always reset cleanly.
	var t: float = _anim_time
	var phase: float = _gait_phase
	var k_swing: float = clampf(_fx_swing / ART_LUNGE_TIME, 0.0, 1.0)
	var stunned: bool = (_stun_time > 0.0 or state_id == STATE_STUNNED) and alive
	var dead: bool = not alive
	var chasing: bool = state_id == STATE_CHASE or state_id == STATE_ATTACK
	# ---- root: attack lunge only (forward pitch around the feet origin) ----
	if _visual_root != null and is_instance_valid(_visual_root):
		var target_rot: float = -0.38 * k_swing
		_visual_root.rotation.x = lerp_angle(_visual_root.rotation.x, target_rot, clampf(delta * 16.0, 0.0, 1.0))
		_visual_root.rotation.z = 0.0
		_visual_root.position = Vector3.ZERO
	# ---- body (torso hub carrying legs/tail/forelimbs): bob, forward lean, roll ----
	var move_amt: float = blend
	var idle_amt: float = clampf(1.0 - blend, 0.0, 1.0)
	var bob_y: float = RigAnimator.bob(phase, 0.035 * move_amt)
	var pitch: float = -0.05 * move_amt - (0.055 * move_amt if chasing else 0.0) - 0.10 * k_swing
	pitch -= 0.16 * _windup_pose
	bob_y -= 0.07 * _windup_pose
	var roll: float = RigAnimator.weight_shift(phase, 0.045) * move_amt
	pitch += RigAnimator.idle_breath(t, 0.02, 1.3) * idle_amt
	bob_y += RigAnimator.idle_breath(t, 0.008, 1.3) * idle_amt
	if stunned:
		bob_y -= 0.10
		pitch += 0.20
		roll += 0.035 * sin(t * 30.0)
	if dead:
		bob_y -= 0.34
		pitch -= 0.55
		roll += 0.18
	_rig_apply(_art_body, Vector3(pitch, 0.0, roll), Vector3(0.0, bob_y, 0.0))
	# ---- hind legs: alternating hip swing + knee lift while moving; tuck when coiled/stunned/dead ----
	var hip_amp: float = 0.52 * move_amt
	var knee_amp: float = 0.75 * move_amt
	var tuck: float = 0.24 * _windup_pose + (0.34 if stunned else 0.0) + (0.50 if dead else 0.0)
	_rig_apply(_rig_hind_l, Vector3(RigAnimator.step_swing(phase, 0, hip_amp) + tuck, 0.0, 0.03 * move_amt))
	_rig_apply(_rig_hind_r, Vector3(RigAnimator.step_swing(phase, 1, hip_amp) + tuck, 0.0, -0.03 * move_amt))
	_rig_apply(_rig_shin_l, Vector3(-RigAnimator.step_lift(phase, 0, knee_amp) - tuck * 1.4, 0.0, 0.0))
	_rig_apply(_rig_shin_r, Vector3(-RigAnimator.step_lift(phase, 1, knee_amp) - tuck * 1.4, 0.0, 0.0))
	# ---- tail: sways with the stride, slow idle drift, lashes when stunned/dead ----
	var tail_yaw: float = 0.20 * sin(phase + 0.5) * move_amt + 0.08 * sin(t * 1.6 + 0.3) * idle_amt
	var tail_pitch: float = 0.06 * cos(phase * 2.0) * move_amt + RigAnimator.idle_breath(t, 0.035, 1.3) * idle_amt
	if stunned:
		tail_yaw += 0.14 * sin(t * 21.0)
	if dead:
		tail_pitch -= 0.35
	_rig_apply(_rig_tail, Vector3(tail_pitch, tail_yaw, 0.04 * sin(t * 19.0) * move_amt + 0.10 * roll))
	# ---- 4 folded mantis forelimbs (upper + forearm): counter-sway, coil, lash, droop ----
	for i in _rig_forelimbs.size():
		var side_f: float = 1.0 if (i % 2) == 0 else -1.0
		var ph: float = phase + (0.0 if (i < 2) else 0.6) + (0.0 if side_f > 0.0 else PI)
		var u_x: float = 0.05 * sin(ph) * move_amt + RigAnimator.idle_breath(t + float(i) * 0.4, 0.03, 1.5) * idle_amt
		var l_x: float = 0.04 * sin(ph + 0.8) * move_amt + RigAnimator.idle_breath(t + float(i) * 0.3, 0.025, 1.5) * idle_amt
		# wind-up: raise/cock the limbs (telepgraph); attack: lash forward/out; stun/dead: droop.
		u_x += 0.30 * _windup_pose + 0.58 * k_swing * (1.0 + 0.1 * side_f)
		l_x += -0.45 * _windup_pose + 0.30 * k_swing
		u_x += 0.14 * (1.0 if stunned else 0.0) + 0.30 * (1.0 if dead else 0.0)
		l_x += 0.20 * (1.0 if stunned else 0.0) + 0.35 * (1.0 if dead else 0.0)
		_rig_apply(_rig_forelimbs[i] as Node3D, Vector3(u_x, 0.0, 0.03 * side_f * move_amt + 0.08 * side_f * _windup_pose))
		if i < _rig_forearms.size():
			_rig_apply(_rig_forearms[i] as Node3D, Vector3(l_x, 0.0, 0.0))
	# ---- claws group (holds the 4 limbs): group-level attack lash + wind-up tuck (feed pose owns it) ----
	if _art_claws != null and is_instance_valid(_art_claws):
		_art_claws.position = _claws_rest_pos + Vector3(0.0, 0.035 * k_swing, -ART_CLAW_SLASH_Z * k_swing)
		_art_claws.rotation = _claws_rest_rot + Vector3(-ART_CLAW_SLASH_DIP * k_swing - 0.08 * _windup_pose, 0.0, 0.0)
	# ---- ear dish + sonar core (shared chest pivot): follow the body bob + quiver / twitch ----
	var ear_pos_off := Vector3(0.0, bob_y * 0.85, 0.0)
	var ear_quiver: float = 0.035 * sin(t * 11.0) * idle_amt + 0.02 * sin(t * 23.0) * _windup_pose + 0.03 * sin(t * 27.0) * (1.0 if stunned else 0.0)
	var ear_rot := Vector3(pitch * 0.6 + ear_quiver, 0.04 * sin(t * 2.3) * idle_amt, 0.05 * sin(t * 7.3) * idle_amt + 0.04 * roll)
	_rig_apply(_art_ears, ear_rot, ear_pos_off)
	_rig_apply(_art_sonar_glow, ear_rot, ear_pos_off)


# ---- Feeding visuals (tearing the victim's chassis apart) -----------------------------------

func _is_feeding_visual() -> bool:
	## True on the host while `_feeding` and on clients while the replicated state is STATE_FEEDING
	## (or a reliable feed event arrived).
	if _feeding and _feed_left > 0.0:
		return true
	return state_id == STATE_FEEDING and alive and _feed_left > 0.0


func _apply_feed_pose(blend: float = 0.0) -> void:
	## Tympanum tearing pose: body hunched FORWARD (negative rotation.x around the feet origin,
	## toward the victim at -Z) with a lunge bob, the 4 mantis forelimbs ripping forward/down with
	## alternating swipes, the ear/sonar dish (shared chest-height pivot) twitching/pulsing and
	## periodic jitter bursts — pure Node3D transforms keyed off `_feed_anim_time` (headless-safe).
	var t: float = _feed_anim_time
	var burst: float = pow(maxf(0.0, sin(t * 4.2)), 6.0)
	var jitter := Vector3(sin(t * 57.0), sin(t * 71.0), sin(t * 63.0)) * (0.03 * burst)
	var rip: float = sin(t * 10.4)
	var rip_abs: float = 0.5 + 0.5 * sin(t * 20.8)
	_feed_pose_active = true
	# The feeding pose fully owns the root, claws group, forelimbs, legs, tail and dish.
	_rig_apply(_art_body, Vector3(0.10 * rip_abs, 0.0, 0.04 * rip), Vector3(0.0, -0.05 + 0.03 * sin(t * 7.0), 0.0))
	if _visual_root != null and is_instance_valid(_visual_root):
		_visual_root.position = Vector3(0.0, -0.14 + FEED_BOB_AMP * sin(t * 7.0) + jitter.y, -FEED_LUNGE_Z + 0.07 * sin(t * 6.5) + jitter.z)
		_visual_root.rotation.x = FEED_HUNCH + 0.14 * sin(t * 8.6) + 0.05 * burst * sin(t * 44.0)
		_visual_root.rotation.z = 0.06 * rip + jitter.x
	if _art_claws != null and is_instance_valid(_art_claws):
		# Pivot at the feet origin: negative x rotation dips the forelimbs forward/down into the
		# victim; the alternating rip offsets/jitter keep the four limbs swiping asynchronously.
		_art_claws.position = _claws_rest_pos + Vector3(0.11 * rip, 0.10 * rip_abs + 0.04 * burst, -0.09 * absf(cos(t * 10.4))) + jitter
		_art_claws.rotation = _claws_rest_rot + Vector3(-0.18 * rip_abs, 0.10 * rip, 0.20 * rip)
	# Hind legs squat/tuck around the victim, tail lashes, the 4 forelimbs rip asynchronously.
	var f_tuck: float = 0.30 + 0.06 * sin(t * 7.0)
	_rig_apply(_rig_hind_l, Vector3(f_tuck + 0.05 * rip, 0.0, 0.04))
	_rig_apply(_rig_hind_r, Vector3(f_tuck - 0.05 * rip, 0.0, -0.04))
	_rig_apply(_rig_shin_l, Vector3(-f_tuck * 1.5, 0.0, 0.0))
	_rig_apply(_rig_shin_r, Vector3(-f_tuck * 1.5, 0.0, 0.0))
	_rig_apply(_rig_tail, Vector3(0.10 * sin(t * 9.0), 0.30 * sin(t * 8.2 + 0.4), 0.12 * rip))
	for i in _rig_forelimbs.size():
		var ph: float = 0.0 if (i % 4) < 2 else 0.5
		if i == 1 or i == 3:
			ph += PI
		var rip_i: float = sin(t * 10.4 + ph)
		var lift_i: float = maxf(0.0, sin(t * 10.4 + ph + 0.7))
		_rig_apply(_rig_forelimbs[i] as Node3D, Vector3(0.22 + 0.34 * rip_i + 0.04 * burst, 0.10 * rip_i, 0.06 * jitter.x))
		if i < _rig_forearms.size():
			_rig_apply(_rig_forearms[i] as Node3D, Vector3(-0.28 - 0.36 * lift_i, 0.0, 0.0))
	var ear_twitch: float = 0.94 + 0.06 * sin(t * 16.0) + 0.05 * absf(sin(t * 23.0)) + 0.08 * burst
	# Ear dish + sonar glow share the same pivot, so they scale together around it (keeps the glow
	# concentric inside the dish: dish spans y ~0.57..2.03 m around ART_EAR_PIVOT, never hits floor).
	var ear_vec := Vector3(ear_twitch + 0.04 * rip, ear_twitch, ear_twitch)
	if _art_ears != null and is_instance_valid(_art_ears):
		_art_ears.scale = ear_vec
	if _art_sonar_glow != null and is_instance_valid(_art_sonar_glow):
		_art_sonar_glow.scale = ear_vec
	_rig_apply(_art_ears, Vector3(0.06 * sin(t * 9.0), 0.0, 0.05 * rip), Vector3(0.0, -0.16, 0.0))
	_rig_apply(_art_sonar_glow, Vector3(0.06 * sin(t * 9.0), 0.0, 0.05 * rip), Vector3(0.0, -0.16, 0.0))
	if _art_glow_mat != null:
		_art_glow_mat.emission_energy_multiplier = maxf(0.0, FEED_GLOW_BASE + 0.35 * sin(t * 14.0) + 1.25 * burst)


func _reset_feed_pose() -> void:
	## Restores the neutral pose/offsets after feeding ends (or on stun/death): body origin,
	## forelimbs at rest, ear/sonar dish back to unit scale around ART_EAR_PIVOT.
	_feed_pose_active = false
	_feed_anim_time = 0.0
	if _visual_root != null and is_instance_valid(_visual_root):
		_visual_root.position = Vector3.ZERO
		_visual_root.rotation.x = 0.0
		_visual_root.rotation.z = 0.0
	if _art_claws != null and is_instance_valid(_art_claws):
		_art_claws.position = _claws_rest_pos
		_art_claws.rotation = _claws_rest_rot
	if _art_ears != null and is_instance_valid(_art_ears):
		_art_ears.scale = Vector3.ONE
	if _art_sonar_glow != null and is_instance_valid(_art_sonar_glow):
		_art_sonar_glow.scale = Vector3.ONE
	for part in _rig_forelimbs:
		_rig_reset(part as Node3D)
	for part2 in _rig_forearms:
		_rig_reset(part2 as Node3D)
	_rig_reset(_art_body)
	_rig_reset(_rig_hind_l)
	_rig_reset(_rig_hind_r)
	_rig_reset(_rig_shin_l)
	_rig_reset(_rig_shin_r)
	_rig_reset(_rig_tail)
	_rig_reset(_art_ears)
	_rig_reset(_art_sonar_glow)


func _localize_art_material(mesh_root: Node, mat_name: String) -> StandardMaterial3D:
	## Duplicates the imported GLB material for this instance only (GLB materials are shared
	## across every instance of a model) and binds the copy to that surface.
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


func _update_art_life(delta: float) -> void:
	## Deterministic sonar-ear flare + bio-glow pulse driven by replicated state (art model only;
	## primitive fallback simply has no nodes to animate). On the Tympanum asset the ear dish
	## (Listener_Ears) and sonar core (Listener_SonarGlow) share the chest-height pivot
	## ART_EAR_PIVOT, so scaling both around it flares/folds the dish without detaching the glow.
	if _art_root == null or not is_instance_valid(_art_root):
		return
	_art_time += delta
	if _is_feeding_visual():
		# Pose, claws, ears and sonar pulse are driven by _apply_feed_pose().
		return
	var ear_scale: float = 1.0
	var glow_energy: float = 0.85
	if not alive:
		ear_scale = 0.9
		glow_energy = 0.0
	elif _stun_time > 0.0 or state_id == STATE_STUNNED:
		# Stunned: ears fold back and the sonar glow nearly dies.
		ear_scale = 0.9
		glow_energy = 0.22 + 0.06 * sin(_art_time * 1.4)
	elif state_id == STATE_CHASE:
		ear_scale = 1.0 + 0.08 * sin(_art_time * 2.1 * 1.6)
		glow_energy = 1.65 + 0.38 * sin(_art_time * 6.4)
	elif state_id == STATE_INVESTIGATE or state_id == STATE_ATTACK or _searching:
		ear_scale = 1.0 + 0.04 * sin(_art_time * 2.1)
		glow_energy = 1.3 + 0.32 * sin(_art_time * 4.4)
	else:
		# Patrol / idle: slow breathing flare of the ear dish around ART_EAR_PIVOT.
		ear_scale = 1.0 + 0.015 * sin(_art_time * 2.1)
		glow_energy = 0.85 + 0.16 * sin(_art_time * 2.1)
	if _art_ears != null and is_instance_valid(_art_ears):
		_art_ears.scale = Vector3.ONE * ear_scale
	if _art_sonar_glow != null and is_instance_valid(_art_sonar_glow):
		_art_sonar_glow.scale = Vector3.ONE * ear_scale
	if _art_glow_mat != null:
		_art_glow_mat.emission_energy_multiplier = maxf(0.0, glow_energy)


# ===========================================================================
# Noise handling
# ===========================================================================

func apply_noise(world_pos: Vector3, loudness: float, source_peer: int = 0, kind: String = "noise") -> void:
	super.apply_noise(world_pos, loudness, source_peer, kind)
	if not _is_host_mode():
		return
	if not alive or not _initialized or not _setup_done:
		return
	if _in_spawn_grace():
		# Floor-start grace: nothing acquires targets from noise yet.
		return
	if _feeding or state_id == STATE_FEEDING:
		# Feeding on a carcass: completely occupied, deaf to everything until the feed ends (or a
		# stun / damage interrupts it).
		return
	if _stun_time > 0.0 or state_id == STATE_STUNNED:
		return
	if loudness <= 0.0 or not is_finite(loudness):
		return
	var dist: float = global_position.distance_to(world_pos)
	# Noises on another vertical level are muffled away.
	if absf(world_pos.y - global_position.y) > NOISE_VERTICAL_LIMIT:
		return
	var score: float = loudness / maxf(1.0, dist)
	var already_hunting: bool = _noise_timer < LOSE_TARGET_TIME and (state_id == STATE_CHASE or state_id == STATE_INVESTIGATE or _searching)
	var threshold: float = hearing_threshold * (0.55 if already_hunting else 1.0)
	if score < threshold:
		return
	var source_player: Node = _get_player_by_peer(source_peer)
	if source_player != null and not _is_player_alive(source_player):
		source_player = null
	_noise_events += 1
	_target_pos = world_pos
	_has_target = true
	_noise_timer = 0.0
	_searching = false
	_search_timer = 0.0
	_has_search_point = false
	# A fresh hunt opens with the longer engage wind-up; a continued hunt keeps the normal swing.
	if not already_hunting:
		_first_contact = true
	target_peer = source_peer if source_player != null else 0
	# A noisy living player triggers a chase; faint or sourceless noises are investigated.
	if source_player != null and (score >= threshold * 1.25 or dist <= 8.0 or already_hunting):
		_set_state(STATE_CHASE)
	else:
		_set_state(STATE_INVESTIGATE)
	_host_event("heard", {"source_peer": target_peer, "kind": kind, "loudness": loudness})


# ===========================================================================
# Host AI
# ===========================================================================

func _ai_tick(delta: float) -> void:
	if _tick_attack_windup(delta):
		return
	if _feeding:
		_tick_feeding(delta)
		return
	if _attack_anim > 0.0:
		_attack_anim -= delta
		_hold_position(delta)
		_face_attack_target()
		if _attack_anim <= 0.0:
			_attack_anim = 0.0
			if _searching:
				_set_state(STATE_INVESTIGATE)
			elif _has_target and _noise_timer < LOSE_TARGET_TIME:
				_set_state(STATE_CHASE)
			else:
				_set_state(STATE_PATROL)
		return
	match state_id:
		STATE_INVESTIGATE, STATE_CHASE, STATE_ATTACK, STATE_SPECIAL:
			_tick_hunt(delta)
		_:
			_tick_patrol(delta)


func _on_spawn_grace_tick(delta: float) -> void:
	## Floor-start grace: ignore noises/targets, no wind-up, stand still.
	_has_target = false
	_searching = false
	_noise_timer = 0.0
	_search_timer = 0.0
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	if _feeding or _feed_pose_active:
		_feeding = false
		_feed_left = 0.0
		_feed_target_peer = 0
		_reset_feed_pose()
	super._on_spawn_grace_tick(delta)


# ===========================================================================
# Feeding (post-kill dismemberment, state 8)
# ===========================================================================

func is_feeding() -> bool:
	return _feeding


func _begin_feeding(victim_peer: int, victim_pos: Vector3) -> void:
	## Enters STATE_FEEDING for `feed_duration` seconds anchored at the strike position: stands
	## still facing the victim, drops targets/aggression, ignores noise and attacks nobody else.
	_feeding = true
	_feed_left = maxf(0.5, feed_duration)
	_feed_target_peer = victim_peer
	_feed_facing_pos = victim_pos
	_feed_anim_time = 0.0
	_feed_events += 1
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	_has_target = false
	_searching = false
	_noise_timer = 0.0
	_search_timer = 0.0
	_has_search_point = false
	target_peer = 0
	_set_flag(FLAG_AGGRESSIVE, false)
	velocity.x = 0.0
	velocity.z = 0.0
	_face_point(victim_pos)
	rotation.y = _yaw_target
	_set_state(STATE_FEEDING)
	# Reliable feed event so clients orient + animate for the full duration.
	_host_event("listener_feed", {"pos": global_position, "duration": _feed_left, "target_peer": victim_peer, "facing": _yaw_target})
	_state_dirty = true


func _tick_feeding(delta: float) -> void:
	## Host-only: counts down the feed. No movement, no targeting, no attacks on anyone else.
	_feed_left = maxf(0.0, _feed_left - delta)
	velocity.x = 0.0
	velocity.z = 0.0
	_stuck_check_timer = 0.0
	_stuck_time = 0.0
	_apply_gravity_and_slide(delta)
	var vp: Vector3 = _feed_facing_pos
	var vp_node: Node = _get_player_by_peer(_feed_target_peer) if _feed_target_peer > 0 else null
	if vp_node != null and is_instance_valid(vp_node) and vp_node is Node3D:
		vp = (vp_node as Node3D).global_position
		_feed_facing_pos = vp
	_face_point(vp)
	_set_state(STATE_FEEDING)
	target_peer = 0
	_has_target = false
	_searching = false
	_noise_timer = 0.0
	if _feed_left <= 0.0:
		_end_feeding(STATE_PATROL)


func _end_feeding(resume_state: int = STATE_PATROL) -> void:
	## Leaves the feeding state (timer expiry, stun interrupt or damage interrupt). A fresh hunt
	## gets the long first-contact wind-up again; nothing resumes the interrupted feed.
	var was_feeding: bool = _feeding
	_feeding = false
	_feed_left = 0.0
	_feed_target_peer = 0
	_feed_anim_time = 0.0
	_first_contact = true
	_has_target = false
	_searching = false
	target_peer = 0
	_noise_timer = 0.0
	_search_timer = 0.0
	_has_patrol_target = false
	_patrol_wait = 0.5
	_reset_feed_pose()
	if was_feeding:
		_host_event("listener_feed_end", {})
	_set_state(resume_state)


func _try_begin_attack() -> bool:
	## Starts a telegraphed claw wind-up when a living player is inside attack range and the
	## cooldown is ready. Returns true when a swing (or wind-up) owns this tick.
	if _windup_remaining >= 0.0 or _attack_cd > 0.0 or _spawn_grace_left > 0.0:
		return false
	for p in _get_living_players():
		if p is Node3D and _flat_distance(global_position, (p as Node3D).global_position) <= attack_range:
			_begin_attack_windup(p)
			return true
	return false


func _begin_attack_windup(target: Node) -> void:
	_windup_remaining = ENGAGE_WINDUP_TIME if _first_contact else WINDUP_TIME
	_first_contact = false
	_windup_target_peer = _peer_of(target)
	_attack_cd = attack_cooldown
	velocity.x = 0.0
	velocity.z = 0.0
	_stuck_check_timer = 0.0
	_stuck_time = 0.0
	if target is Node3D:
		_face_point((target as Node3D).global_position)
	_set_state(STATE_ATTACK)
	_host_event("windup", {"target_peer": _windup_target_peer, "duration": _windup_remaining})


func _tick_attack_windup(delta: float) -> bool:
	## Counts down an active claw wind-up; resolves the hit when it expires. True while winding up.
	if _windup_remaining < 0.0:
		return false
	_windup_remaining -= delta
	_hold_position(delta)
	var t: Node = _get_player_by_peer(_windup_target_peer)
	if t != null and is_instance_valid(t) and t is Node3D:
		_face_point((t as Node3D).global_position)
	_set_state(STATE_ATTACK)
	if _windup_remaining <= 0.0:
		_windup_remaining = -1.0
		_resolve_attack_windup(t)
	return true


func _resolve_attack_windup(target: Node) -> void:
	## Resolves a claw wind-up. A landed strike is LETHAL (9999): the victim's chassis is torn apart
	## (`begin_dismembered_from_host` when Gameplay provides it) and the Listener begins feeding.
	var hit: bool = false
	var wpeer: int = _windup_target_peer
	if target != null and is_instance_valid(target) and _is_player_alive(target) and target is Node3D:
		var tpos: Vector3 = (target as Node3D).global_position
		if _flat_distance(global_position, tpos) <= attack_range + WINDUP_REACH_SLACK:
			if target.has_method("apply_damage_from_host"):
				target.call("apply_damage_from_host", LETHAL_STRIKE_DAMAGE, display_name)
				# Guarded: Gameplay's PlayerController tears the robot chassis into flying parts
				# (networked + fade/free) — optional so early tests without the method still run.
				if target.has_method("begin_dismembered_from_host"):
					target.call("begin_dismembered_from_host", display_name, feed_duration)
				hit = true
				_host_event("attack", {"target_peer": wpeer, "damage": LETHAL_STRIKE_DAMAGE, "hit": true, "lethal": true})
				_face_point(tpos)
				rotation.y = _yaw_target
				_begin_feeding(wpeer, tpos)
				return
	_windup_target_peer = 0
	_host_event("attack", {"target_peer": wpeer, "damage": attack_damage, "hit": hit, "lethal": false})
	# Whiffed (target stepped out of reach): recover briefly, keep hunting.
	_attack_anim = ATTACK_ANIM_TIME
	_set_state(STATE_CHASE if target_peer != 0 else STATE_INVESTIGATE)


func _tick_hunt(delta: float) -> void:
	_noise_timer += delta
	if _searching:
		_tick_search(delta)
		return
	if _noise_timer >= LOSE_TARGET_TIME:
		_begin_search()
		_tick_search(delta)
		return
	if _try_begin_attack():
		return
	var goal: Vector3 = _target_pos if _has_target else global_position
	var arrive: float = 0.7
	if _flat_distance(global_position, goal) <= arrive:
		# Reached the noise origin: stand still and listen until the trail goes cold.
		_hold_position(delta)
		_set_state(STATE_CHASE if target_peer != 0 else STATE_INVESTIGATE)
		return
	_set_state(STATE_CHASE if target_peer != 0 else STATE_INVESTIGATE)
	_move_towards(goal, move_speed, delta, arrive, true, true)


func _begin_search() -> void:
	_searching = true
	_search_timer = SEARCH_TIME
	_search_origin = _target_pos if _has_target else global_position
	_search_point = _search_origin
	_has_search_point = false
	_search_move_timer = 0.0
	target_peer = 0
	_set_state(STATE_INVESTIGATE)


func _tick_search(delta: float) -> void:
	if _try_begin_attack():
		return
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
	# Path-following (floor paths), not direct steering: a search point across a wall/doorway is
	# routed through the doorway instead of grinding into the wall.
	if _flat_distance(global_position, _search_point) > 0.45 and _stuck_time < 1.2:
		_move_towards(_search_point, maxf(1.8, move_speed * 0.6), delta, 0.4, true, true)
	elif _stuck_time >= 1.2:
		_has_search_point = false
		_hold_position(delta)
	else:
		_hold_position(delta)


func _end_search() -> void:
	_searching = false
	_search_timer = 0.0
	_has_target = false
	target_peer = 0
	_noise_timer = 0.0
	_first_contact = true
	_has_patrol_target = false
	_patrol_wait = 0.5
	_set_state(STATE_PATROL)


func _tick_patrol(delta: float) -> void:
	_patrol_wait -= delta
	if _has_patrol_target and _flat_distance(global_position, _patrol_target) > 0.7:
		_set_state(STATE_PATROL)
		_move_towards(_patrol_target, maxf(1.6, move_speed * 0.45), delta, 0.6, true, true)
		if _stuck_time > 1.0:
			_has_patrol_target = false
			_patrol_wait = 0.3
	elif _patrol_wait > 0.0:
		_hold_position(delta)
	else:
		_pick_patrol_point()


func _pick_patrol_point() -> void:
	var ang: float = _rng.randf_range(0.0, TAU)
	var rad: float = _rng.randf_range(PATROL_MIN_RADIUS, PATROL_RADIUS)
	_patrol_target = Vector3(home_position.x + cos(ang) * rad, global_position.y, home_position.z + sin(ang) * rad)
	_has_patrol_target = true
	_patrol_wait = _rng.randf_range(1.2, 2.6)


func _face_attack_target() -> void:
	var p: Node = _get_player_by_peer(target_peer) if target_peer != 0 else null
	if p == null or not is_instance_valid(p) or not (p is Node3D):
		p = null
		var best_dist := INF
		for candidate in _get_living_players():
			var d: float = _flat_distance(global_position, (candidate as Node3D).global_position)
			if d < best_dist:
				best_dist = d
				p = candidate
	if p != null and p is Node3D:
		_face_point((p as Node3D).global_position)


func _on_attack_performed(target: Node) -> void:
	_attack_anim = ATTACK_ANIM_TIME
	if target != null and target is Node3D:
		_face_point((target as Node3D).global_position)
	_set_state(STATE_ATTACK)


func _on_stunned(duration: float) -> void:
	_attack_anim = 0.0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	# Stun interrupt: a feeding Listener drops the carcass at once; when the stun ends it resumes
	# as PATROL (base restores _stun_prev_state) and never resumes the interrupted feed.
	if _feeding or state_id == STATE_FEEDING or _stun_prev_state == STATE_FEEDING:
		_feeding = false
		_feed_left = 0.0
		_feed_target_peer = 0
		_feed_anim_time = 0.0
		_reset_feed_pose()
		_first_contact = true
		_has_target = false
		_searching = false
		_noise_timer = 0.0
		target_peer = 0
		if _stun_prev_state == STATE_FEEDING:
			_stun_prev_state = STATE_PATROL
	super._on_stunned(duration)


func _on_stun_ended() -> void:
	if not _has_target and not _searching:
		_patrol_wait = 0.2


func apply_damage_from_host(amount: float, source_peer: int = 0) -> void:
	## Direct damage also interrupts a feed (normal wake behaviour): it leaves the carcass and
	## hunts/investigates instead of continuing to tear.
	var was_feeding: bool = _feeding
	super.apply_damage_from_host(amount, source_peer)
	if was_feeding and alive:
		_end_feeding(STATE_INVESTIGATE)


func _windup_reset_on_death() -> void:
	_feeding = false
	_feed_left = 0.0
	_feed_target_peer = 0
	_windup_remaining = -1.0
	_windup_target_peer = 0
	_attack_anim = 0.0
	_reset_feed_pose()


func _on_net_state_changed(new_state: int) -> void:
	## Clients: mirror the replicated feeding state (state 8 -> tearing animation; leaving it resets).
	if new_state == STATE_FEEDING:
		if not _feeding:
			_feeding = true
			_feed_left = maxf(0.5, feed_duration)
			_feed_anim_time = 0.0
	elif _feeding and not _is_host_mode():
		_feeding = false
		_feed_left = 0.0
		_reset_feed_pose()


func _on_gait_step(count: int) -> void:
	# Footstep clicks: one per placed foot, alternating click 1/2, rate-limited to a sparse cadence
	# (runs on the host AND on clients from the deterministic gait hook: once per peer).
	if not alive or _stun_time > 0.0 or _is_feeding_visual() or not _has_flag(FLAG_VISIBLE):
		return
	for _ci in count:
		if _sfx_rate("gait", "listener_gait_click_%d" % (1 + _sfx_step_parity), 0.24, -7.0, 1.0, 20.0, 0.08, 0.4):
			_sfx_step_parity = 1 - _sfx_step_parity


func _on_enemy_event(kind: String, data: Dictionary) -> void:
	match kind:
		"windup":
			_fx_windup = maxf(0.05, _as_float(data.get("duration", ENGAGE_WINDUP_TIME), ENGAGE_WINDUP_TIME))
			_sfx_rate("windup", "listener_sonar_pulse", 0.4, -4.0, 1.28, 26.0, 0.03)
		"attack":
			_fx_windup = 0.0
			_fx_swing = 0.28
			_sfx_play("listener_attack_swipe", -3.0, 1.0, 26.0, 0.06)
		"damaged":
			_sfx_rate("hurt", "listener_hurt", 0.35, -4.0, 1.0, 24.0, 0.05)
		"stunned":
			_fx_windup = 0.0
			_fx_swing = 0.0
			_sfx_play("listener_stun", -4.0, 1.0, 24.0, 0.0)
		"listener_feed":
			# Reliable feed start (runs on clients; the host's local handler runs too and keeps the
			# same timers in step). Clients orient + animate from this event.
			_feed_events_recv += 1
			if not _is_host_mode():
				_feeding = true
				_feed_left = maxf(0.5, _as_float(data.get("duration", feed_duration), feed_duration))
				_feed_target_peer = _as_int(data.get("target_peer", 0), 0)
				_feed_anim_time = 0.0
				var facing_v: Variant = data.get("facing", null)
				if facing_v is float or facing_v is int:
					rotation.y = float(facing_v)
		"listener_feed_end":
			_feed_events_recv += 1
			if not _is_host_mode():
				_feeding = false
				_feed_left = 0.0
				_feed_target_peer = 0
				_reset_feed_pose()
		"death":
			_feeding = false
			_feed_left = 0.0
			_feed_target_peer = 0
			_reset_feed_pose()
			_sfx_play("listener_death", -3.5, 1.0, 28.0, 0.0)
		_:
			pass


# ===========================================================================
# Info / bestiary
# ===========================================================================

func get_state_info() -> Dictionary:
	var info: Dictionary = super.get_state_info()
	info["target_pos"] = _target_pos
	info["has_target"] = _has_target
	info["noise_timer"] = _noise_timer
	info["searching"] = _searching
	info["search_timer"] = _search_timer
	info["hearing_threshold"] = hearing_threshold
	info["noise_events"] = _noise_events
	info["windup_remaining"] = _windup_remaining
	info["first_contact"] = _first_contact
	info["lethal_strike"] = true
	info["strike_damage"] = LETHAL_STRIKE_DAMAGE
	info["feeding"] = _feeding
	info["feed_remaining"] = _feed_left
	info["feed_duration"] = feed_duration
	info["feed_events"] = _feed_events
	info["feed_events_recv"] = _feed_events_recv
	info["feed_anim_time"] = _feed_anim_time
	info["feed_pose_active"] = _feed_pose_active
	info["windup_pose"] = _windup_pose
	info["art_rig"] = _art_body != null and _rig_hind_l != null and _rig_forelimbs.size() == 4
	return info


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Walk or crouch in open corridors — sprint footsteps hand it a precise fix on your position. A landed strike is lethal: silence is your only armor.",
		"A landed strike is lethal. After a kill it spends ~8 seconds tearing the chassis apart — use that window to escape or stun it.",
		"Tripwires and alarms ring like a dinner bell: crouch under the beam or avoid the corridor entirely.",
		"A stunned Listener is harmless for five seconds — use that window to relocate quietly, or to interrupt it while it feeds.",
	]
	return {
		"name": "Listener",
		"category": "enemy",
		"lore": "Blind, gaunt and entirely without eyes, it maps the dark by sound alone — your chest lamp means nothing to it. Sprint footsteps, panicked voices and shrieking alarms pull it across the facility with terrifying speed, and one landed claw strike kills outright, whether you wear 100 or 190 points of chassis armor. Freeze and fall silent before the swing lands and it loses you again. When it does kill, it stays hunched over the wreck for ~8 seconds, tearing the robot chassis apart — the only window for the rest of the squad to escape or stun it.",
		"survival_tips": tips,
	}
