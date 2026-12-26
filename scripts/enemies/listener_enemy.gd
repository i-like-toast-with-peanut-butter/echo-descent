class_name ListenerEnemy
extends BaseEnemy
## Echo Descent — Listener: blind, fast hunter that tracks noise events.
## Ignores vision entirely. Sprint footsteps, loud voices and alarms pull it to the
## noise origin; it attacks anything close while alerted, then searches briefly and
## returns to patrol. Contract: ROADMAP.md §5.12.

const NOISE_SCORE_THRESHOLD := 0.035
const LOSE_TARGET_TIME := 4.0
const SEARCH_TIME := 4.0
const PATROL_RADIUS := 6.0
const PATROL_MIN_RADIUS := 2.0
const ATTACK_ANIM_TIME := 0.45
const NOISE_VERTICAL_LIMIT := 4.0

## A noise qualifies when `loudness / max(1, distance) >= hearing_threshold`.
var hearing_threshold: float = NOISE_SCORE_THRESHOLD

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


func _init() -> void:
	display_name = "Listener"
	max_health = 70.0
	move_speed = 4.8
	attack_damage = 18.0
	attack_range = 1.9
	attack_cooldown = 1.2
	stun_duration = 5.0


# ===========================================================================
# Setup / visuals
# ===========================================================================

func _setup_enemy() -> void:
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
	# Visual-only attack lunge (host and clients).
	if _fx_swing > 0.0:
		_fx_swing = maxf(0.0, _fx_swing - delta)
	if _visual_root != null and is_instance_valid(_visual_root):
		var target_rot: float = -0.38 * clampf(_fx_swing / 0.28, 0.0, 1.0)
		_visual_root.rotation.x = lerp_angle(_visual_root.rotation.x, target_rot, clampf(delta * 16.0, 0.0, 1.0))


# ===========================================================================
# Noise handling
# ===========================================================================

func apply_noise(world_pos: Vector3, loudness: float, source_peer: int = 0, kind: String = "noise") -> void:
	super.apply_noise(world_pos, loudness, source_peer, kind)
	if not _is_host_mode():
		return
	if not alive or not _initialized or not _setup_done:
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


func _tick_hunt(delta: float) -> void:
	_noise_timer += delta
	if _searching:
		_tick_search(delta)
		return
	if _noise_timer >= LOSE_TARGET_TIME:
		_begin_search()
		_tick_search(delta)
		return
	if _try_attack_nearest_in_range():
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
	if _try_attack_nearest_in_range():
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
	if _flat_distance(global_position, _search_point) > 0.45 and _stuck_time < 1.2:
		_move_towards(_search_point, maxf(1.8, move_speed * 0.6), delta, 0.4, false, true)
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
	super._on_stunned(duration)


func _on_stun_ended() -> void:
	if not _has_target and not _searching:
		_patrol_wait = 0.2


func _on_enemy_event(kind: String, _data: Dictionary) -> void:
	if kind == "attack":
		_fx_swing = 0.28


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
	return info


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Walk or crouch in open corridors — sprint footsteps hand it a precise fix on your position.",
		"Tripwires and alarms ring like a dinner bell: crouch under the beam or avoid the corridor entirely.",
		"When it reaches your last noise, freeze and stay silent for a few seconds until it loses interest.",
		"A stunned Listener is harmless for five seconds — use that window to relocate quietly.",
	]
	return {
		"name": "Listener",
		"category": "enemy",
		"lore": "Blind, gaunt and entirely without eyes, it maps the dark by sound alone. Sprint footsteps, panicked voices and shrieking alarms pull it across the facility with terrifying speed, and it claws at anything that moves too close.",
		"survival_tips": tips,
	}
