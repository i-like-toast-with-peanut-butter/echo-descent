class_name LurkerEnemy
extends BaseEnemy
## Echo Descent — Lurker: skittish ambush predator.
## It flees when directly observed (gaze cone or flashlight beam) and hides in a
## far-away hiding spot. While hidden it ambushes nearby players who look away,
## whose flashlight battery is low, or who are isolated. Contract: ROADMAP.md §5.12.

const GAZE_RANGE := 16.0
const GAZE_DOT := 0.8480481      # cos(32 deg)
const FLASH_DOT := 0.8829476     # cos(28 deg)
const FLASH_RANGE_MARGIN := 2.0
const OBSERVE_INTERVAL := 0.12
const FLEE_SPEED := 5.6
const CHASE_SPEED := 4.6
const HIDE_CONFIRM_TIME := 1.5
const HIDDEN_EMERGE_RADIUS := 7.0
const LOW_BATTERY_RATIO := 0.2
const HIDDEN_ISOLATION_RADIUS := 8.0
const PATROL_RADIUS := 5.0
const ATTACK_ANIM_TIME := 0.4
const MAX_CHASE_TIME := 9.0
const AMBUSH_GRACE_TIME := 0.9
const MAX_HIDE_TRAVEL := 48.0
const MAP_CLAMP_HALF_EXTENT := 120.0
const OBSERVER_MEMORY_RADIUS := 22.0
const EYE_HEIGHT_FALLBACK := 1.5

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Observation
var _observe_timer: float = 0.0
var _observed: bool = false
var _observer_count: int = 0
var _observer_nearest_pos: Vector3 = Vector3.ZERO

# Flee / hide
var _hidden: bool = false
var _hide_target: Vector3 = Vector3.ZERO
var _has_hide_target: bool = false
var _unobserved_timer: float = 0.0
var _flee_repath_timer: float = 0.0

# Ambush / chase
var _ambush_grace: float = 0.0
var _ambush_target_peer: int = 0
var _ambush_target: Node = null
var _lose_timer: float = 0.0
var _chase_time: float = 0.0
var _attack_anim: float = 0.0

# Patrol
var _patrol_target: Vector3 = Vector3.ZERO
var _has_patrol_target: bool = false
var _patrol_wait: float = 0.0

# Misc
var _fx_swing: float = 0.0
var _hide_count: int = 0
var _emerge_count: int = 0

# Art pack (Blender GLB) state. Null when the model is missing -> primitive fallback is used.
var _art_root: Node3D = null
var _art_eye_cluster: Node3D = null
var _art_eye_mat: StandardMaterial3D = null
var _art_time: float = 0.0

const ART_LUNGE_TIME := 0.22
const ART_EYE_BASE_ENERGY := 1.33


func _init() -> void:
	display_name = "Lurker"
	max_health = 90.0
	move_speed = 3.2
	attack_damage = 28.0
	attack_range = 1.9
	attack_cooldown = 1.8
	stun_duration = 5.0


# ===========================================================================
# Setup / visuals
# ===========================================================================

func _setup_enemy() -> void:
	_rng.seed = hash(enemy_id + "_lurker") + spawn_floor * 6151
	_hidden = false
	_observed = false
	_observer_count = 0
	_observer_nearest_pos = Vector3.ZERO
	_has_hide_target = false
	_hide_target = home_position
	_unobserved_timer = 0.0
	_flee_repath_timer = 0.0
	_ambush_grace = 0.0
	_ambush_target_peer = 0
	_ambush_target = null
	_lose_timer = 0.0
	_chase_time = 0.0
	_attack_anim = 0.0
	_has_patrol_target = false
	_patrol_wait = 0.8
	_observe_timer = 0.0
	if _is_host_mode():
		_set_state(STATE_IDLE)


func _create_collision_shape() -> Shape3D:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.15
	return shape


func _collision_center_y() -> float:
	return 0.575


func _build_visuals(root: Node3D) -> void:
	# Prefer the Blender art-pack model (low spiny chitin crawler with a violet eye cluster).
	# The primitive build below stays as the fallback when the GLB is unavailable.
	var art: Node3D = ArtLibrary.model("enemy_lurker")
	if art != null:
		root.add_child(art)
		_art_root = art
		_art_eye_cluster = ArtLibrary.find_part(art, "Lurker_EyeCluster")
		# Localize the eye material for this instance (GLB materials are shared across instances).
		_art_eye_mat = _localize_art_material(_art_eye_cluster, "Eye_Violet")
		if _art_eye_mat != null:
			_art_eye_mat.emission_enabled = true
			_art_eye_mat.emission_energy_multiplier = ART_EYE_BASE_ENERGY
		return
	_build_primitive_visuals(root)


func _build_primitive_visuals(root: Node3D) -> void:
	# Low, spindly, pale creature with a hunched back and clustered glowing eyes.
	var pale: StandardMaterial3D = _make_material(Color(0.68, 0.67, 0.62), Color(0.05, 0.05, 0.04), 0.12, 0.82, 0.0)
	var bone: StandardMaterial3D = _make_material(Color(0.5, 0.49, 0.45), Color(0.0, 0.0, 0.0), 0.0, 0.9, 0.0)
	var eye_col := Color(0.86, 1.0, 0.42)

	# Elongated low body + hunched back plate.
	_add_box(root, Vector3(0.5, 0.32, 0.86), Vector3(0.0, 0.68, 0.04), pale, Vector3(-6.0, 0.0, 0.0), "Torso")
	_add_box(root, Vector3(0.42, 0.2, 0.54), Vector3(0.0, 0.88, 0.16), bone, Vector3(-14.0, 0.0, 0.0), "BackPlate")
	_add_sphere(root, 0.24, Vector3(0.0, 0.7, 0.42), pale, Vector3(1.0, 0.85, 1.1), "Haunch")
	for i in 3:
		_add_cylinder(root, 0.012, 0.035, 0.22, Vector3(0.0, 1.0 + 0.02 * float(i), -0.08 + 0.2 * float(i)), bone, Vector3(-24.0, 0.0, 0.0), "Spine%d" % i)

	# Head thrust forward, low to the ground.
	_add_sphere(root, 0.21, Vector3(0.0, 0.68, -0.5), pale, Vector3(0.95, 0.82, 1.18), "Head")
	_add_box(root, Vector3(0.26, 0.1, 0.2), Vector3(0.0, 0.6, -0.66), bone, Vector3.ZERO, "Jaw")
	# Clustered glowing eyes (two large, two small, asymmetric for an off-putting look).
	_add_eye(root, Vector3(-0.085, 0.75, -0.7), eye_col, 0.04, 4.2, "EyeA")
	_add_eye(root, Vector3(0.085, 0.75, -0.7), eye_col, 0.04, 4.2, "EyeB")
	_add_eye(root, Vector3(-0.14, 0.83, -0.64), eye_col, 0.026, 3.6, "EyeC")
	_add_eye(root, Vector3(0.13, 0.84, -0.64), eye_col, 0.026, 3.6, "EyeD")
	_add_eye(root, Vector3(0.0, 0.86, -0.63), eye_col, 0.02, 3.2, "EyeE")

	# Spindly limbs: two long forelimbs + two bent hind legs ending in claws.
	_add_cylinder(root, 0.034, 0.028, 0.78, Vector3(-0.34, 0.38, -0.34), pale, Vector3(18.0, 0.0, 26.0), "ForelimbL")
	_add_cylinder(root, 0.034, 0.028, 0.78, Vector3(0.34, 0.38, -0.34), pale, Vector3(18.0, 0.0, -26.0), "ForelimbR")
	_add_box(root, Vector3(0.1, 0.04, 0.2), Vector3(-0.45, 0.03, -0.48), bone, Vector3(0.0, 12.0, 0.0), "ClawL")
	_add_box(root, Vector3(0.1, 0.04, 0.2), Vector3(0.45, 0.03, -0.48), bone, Vector3(0.0, -12.0, 0.0), "ClawR")
	_add_cylinder(root, 0.04, 0.03, 0.62, Vector3(-0.36, 0.36, 0.36), pale, Vector3(-32.0, 0.0, 20.0), "HindLegL")
	_add_cylinder(root, 0.04, 0.03, 0.62, Vector3(0.36, 0.36, 0.36), pale, Vector3(-32.0, 0.0, -20.0), "HindLegR")
	_add_box(root, Vector3(0.1, 0.04, 0.18), Vector3(-0.47, 0.03, 0.56), bone, Vector3.ZERO, "FootL")
	_add_box(root, Vector3(0.1, 0.04, 0.18), Vector3(0.47, 0.03, 0.56), bone, Vector3.ZERO, "FootR")


func _process(delta: float) -> void:
	# Visual-only attack lunge (host and clients).
	if _fx_swing > 0.0:
		_fx_swing = maxf(0.0, _fx_swing - delta)
	if _visual_root != null and is_instance_valid(_visual_root):
		var target_rot: float = -0.3 * clampf(_fx_swing / ART_LUNGE_TIME, 0.0, 1.0)
		_visual_root.rotation.x = lerp_angle(_visual_root.rotation.x, target_rot, clampf(delta * 16.0, 0.0, 1.0))
	_update_art_life(delta)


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
	## Deterministic eye-cluster pulse driven by replicated state (art model only; the
	## primitive fallback has no cluster node to animate). Visibility itself is handled by
	## BaseEnemy via FLAG_VISIBLE, so hidden Lurkers stay hidden.
	if _art_root == null or not is_instance_valid(_art_root):
		return
	_art_time += delta
	var eye_scale: float = 1.0
	var eye_energy: float = ART_EYE_BASE_ENERGY
	if not alive:
		eye_scale = 0.8
		eye_energy = 0.0
	elif _stun_time > 0.0 or state_id == STATE_STUNNED:
		eye_scale = 0.9
		eye_energy = 0.35
	elif _hidden or state_id == STATE_SPECIAL:
		# Hiding: eyes pulled in and nearly dark (root is also hidden by the visibility flag).
		eye_scale = 0.8
		eye_energy = 0.3
	elif state_id == STATE_CHASE or state_id == STATE_ATTACK or _has_flag(FLAG_AGGRESSIVE):
		# Ambush / chase: eyes flare wide and pulse hard.
		eye_scale = 1.0 + 0.08 * (0.5 + 0.5 * sin(_art_time * 5.2))
		eye_energy = 1.85 + 0.55 * sin(_art_time * 5.2)
	elif _observed:
		# Caught in a gaze / flashlight on the host: shrink and flicker.
		eye_scale = 0.86 + 0.03 * sin(_art_time * 33.0)
		eye_energy = 0.7 + 0.35 * absf(sin(_art_time * 21.0))
	elif state_id == STATE_FLEE:
		# Bolting for cover: small, flickering slit-eyes.
		eye_scale = 0.9 + 0.02 * sin(_art_time * 24.0)
		eye_energy = 0.85 + 0.3 * absf(sin(_art_time * 15.0))
	else:
		# Patrol / idle: slow dim breathing pulse.
		eye_scale = 1.0 + 0.03 * sin(_art_time * 2.4)
		eye_energy = ART_EYE_BASE_ENERGY + 0.2 * sin(_art_time * 2.4)
	if _art_eye_cluster != null and is_instance_valid(_art_eye_cluster):
		_art_eye_cluster.scale = Vector3.ONE * eye_scale
	if _art_eye_mat != null:
		_art_eye_mat.emission_energy_multiplier = maxf(0.0, eye_energy)


# ===========================================================================
# Observation (host)
# ===========================================================================

func _player_observes(p: Node, target_eye: Vector3) -> bool:
	if p == null or not is_instance_valid(p) or not (p is Node3D):
		return false
	var pn: Node3D = p as Node3D
	var ppos: Vector3 = pn.global_position
	var look_origin: Vector3 = ppos + Vector3(0.0, EYE_HEIGHT_FALLBACK, 0.0)
	var look_dir: Vector3 = Vector3.ZERO
	var has_look: bool = false
	if p.has_method("get_look_origin"):
		var lo: Variant = p.call("get_look_origin")
		if lo is Vector3:
			look_origin = lo as Vector3
	if p.has_method("get_look_direction"):
		var ld: Variant = p.call("get_look_direction")
		if ld is Vector3:
			var ldv: Vector3 = ld as Vector3
			if ldv.length_squared() > 0.0001:
				look_dir = ldv.normalized()
				has_look = true
	# 1) Direct gaze: within 16 m, inside a 32 degree half-angle cone, unobstructed.
	if has_look:
		var to_eye: Vector3 = target_eye - look_origin
		var d_eye: float = to_eye.length()
		if d_eye > 0.05 and d_eye <= GAZE_RANGE + 0.5:
			if look_dir.dot(to_eye / d_eye) > GAZE_DOT:
				if _has_clear_los(look_origin, target_eye):
					return true
	# 2) Flashlight beam: active with charge, within light range + 2 m, 28 degree cone.
	if p.has_method("is_flashlight_active") and p.has_method("get_light_range"):
		var fl_on: bool = bool(p.call("is_flashlight_active"))
		if fl_on:
			var battery: float = 100.0
			var bv: Variant = p.get("flashlight_battery")
			if bv is float or bv is int:
				battery = float(bv)
			if battery > 0.0:
				var light_range: float = 12.0
				var lr: Variant = p.call("get_light_range")
				if lr is float or lr is int:
					light_range = float(lr)
				var center: Vector3 = global_position + Vector3(0.0, 0.65, 0.0)
				var flat_player_dist: float = _flat_distance(ppos, global_position)
				var to_center: Vector3 = center - look_origin
				var d_center: float = to_center.length()
				var beam_dir: Vector3 = look_dir if has_look else Vector3(0.0, 0.0, -1.0)
				if d_center > 0.05 and flat_player_dist <= light_range + FLASH_RANGE_MARGIN and beam_dir.dot(to_center / d_center) > FLASH_DOT:
					if _has_clear_los(look_origin, center):
						return true
	return false


func _host_scan_observers() -> void:
	_observed = false
	_observer_count = 0
	var best_d := INF
	var eye: Vector3 = global_position + Vector3(0.0, 0.65, 0.0)
	for p in _get_living_players():
		if not (p is Node3D):
			continue
		if _player_observes(p, eye):
			_observer_count += 1
			var pp: Vector3 = (p as Node3D).global_position
			var d: float = pp.distance_to(global_position)
			if d < best_d:
				best_d = d
				_observer_nearest_pos = pp
	_observed = _observer_count > 0


func _is_battery_low(p: Node) -> bool:
	var max_b: float = 100.0
	var mv: Variant = p.get("max_battery")
	if (mv is float or mv is int) and float(mv) > 0.0:
		max_b = float(mv)
	var b: float = max_b
	var bv: Variant = p.get("flashlight_battery")
	if bv is float or bv is int:
		b = float(bv)
	return b < max_b * LOW_BATTERY_RATIO


# ===========================================================================
# Host AI
# ===========================================================================

func _ai_tick(delta: float) -> void:
	if not alive:
		return
	if _attack_anim > 0.0:
		_attack_anim -= delta
		_hold_position(delta)
		_face_ambush_target()
		_set_state(STATE_ATTACK)
		if _attack_anim <= 0.0:
			_attack_anim = 0.0
			_set_state(STATE_CHASE)
		return
	if _hidden:
		_tick_hidden(delta)
		return
	_observe_timer -= delta
	if _observe_timer <= 0.0:
		_observe_timer = OBSERVE_INTERVAL
		_host_scan_observers()
	if _ambush_grace > 0.0:
		_ambush_grace = maxf(0.0, _ambush_grace - delta)
	if state_id == STATE_CHASE:
		_tick_chase(delta)
		return
	if _observed and _ambush_grace <= 0.0 and state_id != STATE_FLEE:
		_begin_flee()
	if state_id == STATE_FLEE:
		_tick_flee(delta)
		return
	_tick_patrol(delta)


# ---- Flee / hide -----------------------------------------------------------

func _begin_flee() -> void:
	_attack_anim = 0.0
	_chase_time = 0.0
	_ambush_target = null
	_ambush_target_peer = 0
	_lose_timer = 0.0
	_unobserved_timer = 0.0
	_has_hide_target = false
	_flee_repath_timer = 0.0
	# Works both when fleeing while visible and when a hidden Lurker is discovered at
	# its hiding spot and has to relocate: never run while invisible.
	if not _has_flag(FLAG_VISIBLE):
		set_net_visibility(true)
	_hidden = false
	target_peer = 0
	_set_state(STATE_FLEE)
	_host_event("flee", {"observer_pos": _observer_nearest_pos})


func _tick_flee(delta: float) -> void:
	_flee_repath_timer = maxf(0.0, _flee_repath_timer - delta)
	if not _has_hide_target:
		_hide_target = _host_pick_hide_spot(false)
		_has_hide_target = true
		_unobserved_timer = 0.0
	var dist_to_hide: float = _flat_distance(global_position, _hide_target)
	if dist_to_hide > 0.85:
		_unobserved_timer = 0.0
		# Watched near our destination? Pick a different spot instead of running into view.
		if _observed and _flee_repath_timer <= 0.0 and dist_to_hide < 6.5:
			_hide_target = _host_pick_hide_spot(true)
			_flee_repath_timer = 0.6
		_move_towards(_hide_target, FLEE_SPEED, delta, 0.6, true, true)
		if _stuck_time > 1.6:
			# Never grind into geometry: repath somewhere else.
			_hide_target = _host_pick_hide_spot(true)
			_flee_repath_timer = 0.6
			_path_timer = 0.0
		return
	# Reached / waiting at the hiding spot.
	_hold_position(delta)
	if _observed:
		_unobserved_timer = 0.0
		if _flee_repath_timer <= 0.0:
			var old_target: Vector3 = _hide_target
			var next_target: Vector3 = _host_pick_hide_spot(true)
			if _flat_distance(next_target, old_target) < 1.0:
				# No better hiding spot: slip directly away from the observer.
				var away: Vector3 = global_position - _observer_nearest_pos
				away.y = 0.0
				if away.length() < 0.05:
					away = Vector3(1.0, 0.0, 0.0)
				next_target = _clamp_to_map(global_position + away.normalized() * 6.0)
			_hide_target = next_target
			_has_hide_target = true
			_flee_repath_timer = 0.7
		return
	_unobserved_timer += delta
	if _unobserved_timer >= HIDE_CONFIRM_TIME:
		_enter_hidden()


func _host_pick_hide_spot(avoid_current: bool = false) -> Vector3:
	## Picks a hiding spot far from nearby observers, with a travel-cost bias.
	var observer_positions: Array[Vector3] = []
	for p in _get_living_players():
		if p is Node3D:
			var pp: Vector3 = (p as Node3D).global_position
			if _flat_distance(pp, global_position) <= OBSERVER_MEMORY_RADIUS:
				observer_positions.append(pp)
	var spots: Array[Vector3] = []
	var facility: Node = _get_facility_node()
	if facility != null and facility.has_method("get_hiding_spots"):
		var raw: Variant = facility.call("get_hiding_spots")
		if raw is Array:
			var raw_arr: Array = raw
			for item in raw_arr:
				if item is Vector3:
					var v: Vector3 = item as Vector3
					if is_finite(v.x) and is_finite(v.y) and is_finite(v.z):
						spots.append(_clamp_to_map(Vector3(v.x, global_position.y, v.z)))
	if spots.is_empty():
		# Farthest-corner fallback around home when the facility exposes no hiding spots.
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				spots.append(_clamp_to_map(home_position + Vector3(float(sx) * 8.0, 0.0, float(sz) * 8.0)))
	var best: Vector3 = global_position
	var best_score: float = -INF
	for i in spots.size():
		var s: Vector3 = spots[i]
		var travel: float = _flat_distance(global_position, s)
		if travel < 1.5:
			continue
		if avoid_current and _flat_distance(s, _hide_target) < 2.5:
			continue
		var min_obs: float = 18.0
		if not observer_positions.is_empty():
			min_obs = 999.0
			for op in observer_positions:
				min_obs = minf(min_obs, _flat_distance(s, op))
		var score: float = minf(min_obs, 16.0) - travel * 0.3
		if min_obs < 3.5:
			score -= 9.0
		if travel > MAX_HIDE_TRAVEL:
			score -= 6.0
		score += sin(float(i) * 12.9898 + float(abs(hash(enemy_id)) % 97)) * 0.35
		if score > best_score:
			best_score = score
			best = s
	if best_score == -INF:
		# Everything was filtered out: run to the farthest candidate.
		for s2 in spots:
			if _flat_distance(global_position, s2) > _flat_distance(global_position, best):
				best = s2
	return _clamp_to_map(best)


func _clamp_to_map(pos: Vector3) -> Vector3:
	return Vector3(
		clampf(pos.x, home_position.x - MAP_CLAMP_HALF_EXTENT, home_position.x + MAP_CLAMP_HALF_EXTENT),
		home_position.y,
		clampf(pos.z, home_position.z - MAP_CLAMP_HALF_EXTENT, home_position.z + MAP_CLAMP_HALF_EXTENT)
	)


func _enter_hidden() -> void:
	if _hidden:
		return
	_hidden = true
	_hide_count += 1
	_unobserved_timer = 0.0
	_has_hide_target = false
	_flee_repath_timer = 0.0
	_attack_anim = 0.0
	velocity = Vector3.ZERO
	_set_state(STATE_SPECIAL)
	# Push the final position first, then reliably vanish (reliable event + flags).
	_host_send_state()
	_host_event("hidden", {"pos": global_position})
	set_net_visibility(false)
	_state_dirty = true


# ---- Hidden / ambush -------------------------------------------------------

func _tick_hidden(delta: float) -> void:
	# Collision is disabled while hidden, so never run gravity/move_and_slide here
	# (the body would sink through the floor and trip the fall reset).
	velocity = Vector3.ZERO
	_stuck_check_timer = 0.0
	_stuck_time = 0.0
	_observe_timer -= delta
	if _observe_timer > 0.0:
		return
	_observe_timer = OBSERVE_INTERVAL
	var eye: Vector3 = global_position + Vector3(0.0, 0.6, 0.0)
	var nearby_any: bool = false
	var observed_here: bool = false
	var should_emerge: bool = false
	var emerge_peer: int = 0
	var best_emerge_dist := INF
	for p in _get_living_players():
		if not (p is Node3D):
			continue
		var ppos: Vector3 = (p as Node3D).global_position
		var d: float = _flat_distance(global_position, ppos)
		if d > HIDDEN_EMERGE_RADIUS or absf(ppos.y - global_position.y) > 2.0:
			continue
		nearby_any = true
		var sees: bool = _player_observes(p, eye)
		if sees:
			observed_here = true
		var low_battery: bool = _is_battery_low(p)
		var isolated: bool = _is_player_isolated(p, HIDDEN_ISOLATION_RADIUS)
		# Emerge when a nearby player looks away, has a dying flashlight, or is alone.
		if (not sees) or low_battery or isolated:
			if d < best_emerge_dist:
				best_emerge_dist = d
				should_emerge = true
				emerge_peer = _peer_of(p)
	if should_emerge:
		_host_emerge(emerge_peer)
		return
	if nearby_any and observed_here:
		# Discovered at the hiding place by watchful, well-lit survivors: relocate.
		_begin_flee()


func _host_emerge(peer: int) -> void:
	if not _hidden:
		return
	_hidden = false
	_emerge_count += 1
	_has_hide_target = false
	_ambush_grace = AMBUSH_GRACE_TIME
	_attack_cd = 0.0
	_attack_anim = 0.0
	_lose_timer = 0.0
	_chase_time = 0.0
	_observe_timer = 0.0
	_ambush_target_peer = peer
	_ambush_target = _get_player_by_peer(peer) if peer > 0 else null
	if _ambush_target == null or not is_instance_valid(_ambush_target):
		_ambush_target = _resolve_ambush_target()
	target_peer = _ambush_target_peer
	if _ambush_target != null and _ambush_target is Node3D:
		_face_point((_ambush_target as Node3D).global_position)
		rotation.y = _yaw_target
	_set_state(STATE_CHASE)
	set_net_visibility(true)
	_host_event("emerge", {"target_peer": _ambush_target_peer, "pos": global_position})
	_state_dirty = true


func _resolve_ambush_target() -> Node:
	if _ambush_target != null and is_instance_valid(_ambush_target) and _is_player_alive(_ambush_target) and _ambush_target is Node3D:
		if _flat_distance(global_position, (_ambush_target as Node3D).global_position) <= 28.0:
			return _ambush_target
	_ambush_target = null
	var best: Node = null
	var best_score := INF
	for p in _get_living_players():
		var ppos: Vector3 = (p as Node3D).global_position
		var d: float = _flat_distance(global_position, ppos)
		if d > 24.0:
			continue
		var score: float = d
		if _is_player_isolated(p, ISOLATION_RADIUS):
			score -= 4.0
		if _is_battery_low(p):
			score -= 3.0
		if score < best_score:
			best_score = score
			best = p
	if best != null:
		_ambush_target = best
		_ambush_target_peer = _peer_of(best)
		target_peer = _ambush_target_peer
		_chase_time = 0.0
	return best


func _tick_chase(delta: float) -> void:
	_ambush_grace = maxf(0.0, _ambush_grace - delta)
	_chase_time += delta
	var target: Node = _resolve_ambush_target()
	if target == null:
		_lose_timer += delta
		_hold_position(delta)
		if _lose_timer >= 0.6:
			_begin_flee()
		return
	_lose_timer = 0.0
	var tpos: Vector3 = (target as Node3D).global_position
	var dist: float = _flat_distance(global_position, tpos)
	_face_point(tpos)
	if _try_attack(target):
		return  # _on_attack_performed started the attack wind-up
	if _attack_cd > 0.0 and dist <= attack_range + 0.35:
		_face_point(tpos)
		_hold_position(delta)
		_set_state(STATE_CHASE)
		return
	_set_state(STATE_CHASE)
	_move_towards(tpos, maxf(move_speed, CHASE_SPEED), delta, maxf(0.8, attack_range - 0.35), true, false)
	_face_point(tpos)
	if _chase_time > MAX_CHASE_TIME or dist > 32.0:
		_begin_flee()


func _face_ambush_target() -> void:
	if _ambush_target != null and is_instance_valid(_ambush_target) and _ambush_target is Node3D:
		_face_point((_ambush_target as Node3D).global_position)
		return
	var best: Node = null
	var best_dist := INF
	for p in _get_living_players():
		var d: float = _flat_distance(global_position, (p as Node3D).global_position)
		if d < best_dist:
			best_dist = d
			best = p
	if best != null and best is Node3D:
		_face_point((best as Node3D).global_position)


# ---- Patrol ----------------------------------------------------------------

func _tick_patrol(delta: float) -> void:
	_patrol_wait -= delta
	if _has_patrol_target and _flat_distance(global_position, _patrol_target) > 0.65:
		_set_state(STATE_PATROL)
		_move_towards(_patrol_target, maxf(1.8, move_speed * 0.72), delta, 0.55, true, true)
		if _stuck_time > 1.0:
			_has_patrol_target = false
			_patrol_wait = 0.25
	elif _patrol_wait > 0.0:
		_set_state(STATE_PATROL)
		# Idle skitter: slowly scan left and right while waiting.
		_yaw_target += delta * 1.15
		_hold_position(delta)
	else:
		_set_state(STATE_PATROL)
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = _rng.randf_range(2.0, PATROL_RADIUS)
		_patrol_target = _clamp_to_map(home_position + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad))
		_has_patrol_target = true
		_patrol_wait = _rng.randf_range(1.2, 2.8)


# ---- Hooks -----------------------------------------------------------------

func _on_attack_performed(target: Node) -> void:
	_attack_anim = ATTACK_ANIM_TIME
	if target != null and is_instance_valid(target):
		_ambush_target = target
		_ambush_target_peer = _peer_of(target)
		if target is Node3D:
			_face_point((target as Node3D).global_position)
	_set_state(STATE_ATTACK)


func _on_stunned(duration: float) -> void:
	_attack_anim = 0.0
	super._on_stunned(duration)


func _on_stun_ended() -> void:
	_lose_timer = 0.0


func _on_enemy_event(kind: String, data: Dictionary) -> void:
	match kind:
		"attack":
			_fx_swing = 0.22
		"hidden":
			_net_target_pos = _as_vec3(data.get("pos", _net_target_pos), _net_target_pos)
		"emerge":
			_net_target_pos = _as_vec3(data.get("pos", _net_target_pos), _net_target_pos)
		_:
			pass


# ===========================================================================
# Info / bestiary
# ===========================================================================

func is_hidden() -> bool:
	return _hidden


func get_state_info() -> Dictionary:
	var info: Dictionary = super.get_state_info()
	info["hidden"] = _hidden
	info["observed"] = _observed
	info["observer_count"] = _observer_count
	info["observer_nearest_pos"] = _observer_nearest_pos
	info["hide_target"] = _hide_target
	info["has_hide_target"] = _has_hide_target
	info["unobserved_timer"] = _unobserved_timer
	info["ambush_target_peer"] = _ambush_target_peer
	info["hide_count"] = _hide_count
	info["emerge_count"] = _emerge_count
	info["stuck_time"] = _stuck_time
	return info


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Sweep your flashlight beam across dark corners — direct light within range forces it to bolt.",
		"Never let your battery fall below 20 percent: a dying light invites it to emerge and strike.",
		"Stay close to teammates. An isolated player is its favourite target.",
		"If it hides, either keep a steady light on the spot with a partner or leave the area before it repositions.",
	]
	return {
		"name": "Lurker",
		"category": "enemy",
		"lore": "A low, pale, spindly thing that cannot bear to be seen. Your gaze and a charged flashlight burn its cover, so it bolts for a dark hiding place the moment you look at it — then creeps back out when you turn away or your battery runs dry.",
		"survival_tips": tips,
	}
