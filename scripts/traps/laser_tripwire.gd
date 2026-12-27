class_name LaserTripwireTrap
extends BaseTrap
## Echo Descent — Laser Tripwire trap.
## A red beam strung across a corridor at chest height. Standing players crossing
## the beam take damage and trigger a loud alarm noise that attracts Listeners.
## Crouching passes safely underneath. Recharges after 7 s (beam visibly dims).
## Lethality retune: floor-1 damage is 50 (two trips kill a fresh 100 HP player) and +5 per extra
## floor, capped at 85 (floors 1..8: 50/55/60/65/70/75/80/85, then 85). The recharge is 7 s.
## Legacy generated plans still carry the old `25 + 3*floor` "damage" value (28 on floor 1); that
## exact legacy formula is ignored in favour of the tuned value, while any other explicit config is
## still respected as a ceiling (lower configs kept, higher ones capped).
## Contract: ROADMAP.md §5.12.

const TRIGGER_HALF_WIDTH := 0.4
const COOLDOWN_TIME := 7.0
const BEAM_THICKNESS := 0.028
const BEAM_HEIGHT := 1.0
const ART_LENS_HEIGHT := 1.02
const ART_LENS_FORWARD := 0.27
const BEAM_ARMED_ALPHA := 0.55
const BEAM_CHARGING_ALPHA := 0.16
const CAPSULE_CENTER_HEIGHT := 0.9
const VERTICAL_TOLERANCE := 1.1
## Tuned floor-1 damage + per-floor scaling + cap: 50 on floor 1, 55 on floor 2 ... cap 85.
const BASE_DAMAGE := 45.0
const DAMAGE_PER_FLOOR := 5.0
const MAX_DAMAGE := 85.0
const INITIAL_DAMAGE := 50.0
## Old generator formula (kept only so legacy generated plans cannot drag the trap below tuning).
const LEGACY_BASE_DAMAGE := 25.0
const LEGACY_DAMAGE_PER_FLOOR := 3.0

# Config-derived world space
var _a: Vector3 = Vector3(-2.0, 1.0, 0.0)
var _b: Vector3 = Vector3(2.0, 1.0, 0.0)
var _beam_a: Vector3 = Vector3(-2.0, 1.0, 0.0)
var _beam_b: Vector3 = Vector3(2.0, 1.0, 0.0)
var _floor_y: float = 0.0
var _damage: float = BASE_DAMAGE + DAMAGE_PER_FLOOR

# Host logic state
var _cooldown: float = 0.0
# Replicated visual timer (all peers)
var _visual_cooldown: float = 0.0
var _trigger_count: int = 0

# Runtime nodes
var _beam_root: Node3D = null
var _beam_mesh: MeshInstance3D = null
var _beam_mat: StandardMaterial3D = null
var _lens_mat: StandardMaterial3D = null
var _beam_light: OmniLight3D = null
# Art pack (Blender GLB tripwire_emitter) state; 0 -> primitive posts are used.
var _art_emitters: int = 0
var _lens_energy_armed: float = 3.5
# M6.5 emitter animation: rotor/lens heads (sweep while armed, spin/kick + flash on trigger, sag and
# charging blink during the 7 s cooldown). Headless-safe procedural transforms.
var _emitters: Array = []
var _anim_time: float = 0.0
var _trigger_kick: float = 0.0
var _rotor_spin: float = 0.0
var _rotor_spin_speed: float = 0.0
var _rotor_sag: float = 0.0
var _lens_pulse: float = 0.0
const TRIGGER_KICK_TIME := 0.6
const TRIGGER_SPIN_SPEED := 26.0
const ROTOR_SAG_ANGLE := 0.30


func _init() -> void:
	display_name = "Laser Tripwire"
	trigger_radius = TRIGGER_HALF_WIDTH


# ===========================================================================
# Configuration
# ===========================================================================

func _apply_config(cfg: Dictionary) -> void:
	_a = _as_vec3(cfg.get("a", Vector3(-2.0, 1.0, 0.0)), Vector3(-2.0, 1.0, 0.0))
	_b = _as_vec3(cfg.get("b", Vector3(2.0, 1.0, 0.0)), Vector3(2.0, 1.0, 0.0))
	# The facility generator supplies endpoints at beam height (y = 1.0). Floor-level
	# endpoints (y = 0) are lifted so the beam always sits at chest height.
	if absf(_a.y) > 0.05 or absf(_b.y) > 0.05:
		_beam_a = _a
		_beam_b = _b
		_floor_y = minf(_a.y, _b.y) - BEAM_HEIGHT
	else:
		_floor_y = minf(_a.y, _b.y)
		_beam_a = _a + Vector3(0.0, BEAM_HEIGHT, 0.0)
		_beam_b = _b + Vector3(0.0, BEAM_HEIGHT, 0.0)
	# The trap owns its tuned floor-scaled damage (50 at floor 1, +5 per floor, capped at 85).
	# Legacy generated plans still pass the old `25 + 3*floor` value (28 on floor 1): that exact
	# formula is recognised and ignored so those plans get the tuned 50. Any other explicit config
	# is honoured as a ceiling (a lower value is kept, a higher one is capped to the tuned value).
	var floor_num: int = _current_floor()
	var tuned: float = _default_damage_for_floor()
	var dmg_cfg: float = _as_float(cfg.get("damage", 0.0), 0.0)
	if dmg_cfg > 0.0 and not is_equal_approx(dmg_cfg, LEGACY_BASE_DAMAGE + LEGACY_DAMAGE_PER_FLOOR * float(floor_num)):
		_damage = clampf(minf(dmg_cfg, tuned), 1.0, 500.0)
	else:
		_damage = tuned
	trigger_radius = TRIGGER_HALF_WIDTH


func _current_floor() -> int:
	var floor_num: int = 1
	var gs: Node = _autoload_node("GameSession")
	if gs != null:
		var fv: Variant = gs.get("floor_depth")
		if (fv is int or fv is float) and int(fv) >= 1:
			floor_num = int(fv)
	return floor_num


func _default_damage_for_floor() -> float:
	return minf(MAX_DAMAGE, BASE_DAMAGE + DAMAGE_PER_FLOOR * float(_current_floor()))


# ===========================================================================
# Build
# ===========================================================================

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


func _build() -> void:
	var mat_dark: StandardMaterial3D = _make_material(Color(0.1, 0.11, 0.13), Color(0.0, 0.0, 0.0), 0.0, 0.5, 0.7)
	var mat_steel: StandardMaterial3D = _make_material(Color(0.3, 0.32, 0.35), Color(0.0, 0.0, 0.0), 0.0, 0.4, 0.8)
	_lens_mat = _make_material(Color(0.5, 0.05, 0.05), Color(1.0, 0.12, 0.08), 3.5, 0.3, 0.0)
	_lens_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Thin, semi-transparent "dying red line" beam (the LaserLens material carries the post glow).
	_beam_mat = _make_material(Color(0.75, 0.12, 0.08, BEAM_ARMED_ALPHA), Color(0.85, 0.1, 0.06), 1.6, 0.3, 0.0)
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Emitter posts: Blender art pack tripwire_emitter at both endpoints (origin on the floor,
	# lens at local (0, 1.02, -0.27) facing -Z). Falls back to primitive posts if missing.
	_art_emitters = 0
	_build_emitter_art(_beam_a, _beam_b)
	_build_emitter_art(_beam_b, _beam_a)
	if _art_emitters == 0:
		_build_emitter_post(_beam_a, _beam_b, mat_dark, mat_steel)
		_build_emitter_post(_beam_b, _beam_a, mat_dark, mat_steel)

	var mid_world: Vector3 = _beam_mid_world()
	var diff: Vector3 = _beam_b - _beam_a
	var flat_len: float = Vector2(diff.x, diff.z).length()
	if flat_len > 0.1:
		_beam_root = Node3D.new()
		_beam_root.name = "BeamRig"
		_beam_root.position = _world_to_local(mid_world)
		_beam_root.rotation.y = atan2(-diff.z, diff.x)
		add_child(_beam_root)
		_beam_mesh = _add_box_mesh(_beam_root, Vector3(flat_len, BEAM_THICKNESS, BEAM_THICKNESS), Vector3.ZERO, _beam_mat, Vector3.ZERO, "LaserBeam")
		_beam_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if not GameConfig.is_headless():
			_beam_light = OmniLight3D.new()
			_beam_light.name = "BeamGlow"
			_beam_light.light_color = Color(1.0, 0.16, 0.1)
			_beam_light.light_energy = 0.45
			_beam_light.omni_range = 2.6
			_beam_light.omni_attenuation = 1.5
			_beam_light.shadow_enabled = false
			_beam_root.add_child(_beam_light)

	# M6.5 audio: ArtAudio cues + the quiet armed hum loop (loop-safe, owned by this trap).
	_sfx_setup("tripwire")
	_sfx_loop_start("hum", "tripwire_hum_loop", -16.0, 14.0, 2.0, 0.9)


func _build_emitter_art(top_world: Vector3, other_world: Vector3) -> void:
	## Places one art emitter at the endpoint (on the floor), lens aimed along the beam.
	var model: Node3D = ArtLibrary.model("tripwire_emitter")
	if model == null:
		return
	var d: Vector3 = other_world - top_world
	d.y = 0.0
	if d.length() < 0.001:
		d = Vector3.RIGHT
	d = d.normalized()
	var base_world := Vector3(top_world.x, _floor_y, top_world.z)
	var holder := Node3D.new()
	holder.name = "EmitterArt%d" % _art_emitters
	holder.position = _world_to_local(base_world)
	# Emitter local -Z (lens direction) points at the other endpoint, so the lens sits on the beam.
	holder.rotation.y = atan2(-d.x, -d.z)
	var beam_h: float = maxf(0.3, top_world.y - _floor_y)
	var sy: float = clampf(beam_h / ART_LENS_HEIGHT, 0.75, 1.3)
	holder.scale = Vector3(1.0, sy, 1.0)
	add_child(holder)
	holder.add_child(model)
	# Phase A rig: rotor head (yaw sweep/spin) carrying the lens (scale flash).
	var rotor: Node3D = ArtLibrary.find_part(model, "Emitter_Rotor")
	var lens_node: Node3D = ArtLibrary.find_part(model, "Emitter_Lens")
	if rotor != null:
		_emitters.append({
			"rotor": rotor,
			"rotor_rest_rot": rotor.rotation,
			"lens": lens_node,
			"lens_rest_scale": lens_node.scale if lens_node != null else Vector3.ONE,
			"side": _art_emitters,
		})
	if _art_emitters == 0:
		# First emitter: localize LaserLens for this trap only (GLB materials are shared).
		var lens: StandardMaterial3D = _localize_art_material(model, "LaserLens")
		if lens != null:
			_lens_mat = lens
			_lens_energy_armed = 2.15
	else:
		# Second emitter: share the same localized lens material so both flicker together.
		ArtMaterials.replace_material(model, "LaserLens", _lens_mat)
	_art_emitters += 1


func _build_emitter_post(top_world: Vector3, other_world: Vector3, mat_dark: StandardMaterial3D, mat_steel: StandardMaterial3D) -> void:
	var base_world := Vector3(top_world.x, _floor_y, top_world.z)
	var base_local: Vector3 = _world_to_local(base_world)
	var pole_h: float = maxf(0.3, top_world.y - _floor_y)
	_add_box_mesh(self, Vector3(0.3, 0.09, 0.3), base_local + Vector3(0.0, 0.045, 0.0), mat_dark, Vector3.ZERO, "EmitterFoot")
	_add_cylinder_mesh(self, 0.04, 0.055, pole_h, base_local + Vector3(0.0, 0.09 + (pole_h - 0.09) * 0.5, 0.0), mat_steel, Vector3.ZERO, "EmitterPole")
	var head_local: Vector3 = base_local + Vector3(0.0, pole_h - 0.06, 0.0)
	_add_box_mesh(self, Vector3(0.18, 0.16, 0.18), head_local, mat_dark, Vector3.ZERO, "EmitterHead")
	var toward: Vector3 = other_world - top_world
	toward.y = 0.0
	if toward.length() > 0.001:
		toward = toward.normalized()
	else:
		toward = Vector3.RIGHT
	var lens: MeshInstance3D = _add_sphere_mesh(self, 0.055, head_local + toward * 0.09, _lens_mat, "EmitterLens")
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ===========================================================================
# Visual state
# ===========================================================================

func _refresh_visuals() -> void:
	_update_beam_visual()


func _update_beam_visual() -> void:
	var charging: bool = _visual_cooldown > 0.0
	if charging:
		var elapsed: float = COOLDOWN_TIME - _visual_cooldown
		if elapsed < 0.35:
			# Trigger flicker: the beam/lens stutter before dying down for the recharge.
			var fl: float = 0.5 + 0.5 * sin(elapsed * 72.0)
			if _beam_mat != null:
				_beam_mat.albedo_color = Color(0.8, 0.1, 0.07, 0.5)
				_beam_mat.emission_energy_multiplier = 0.5 + 1.0 * fl
			if _lens_mat != null:
				_lens_mat.emission_energy_multiplier = 0.3 + 1.9 * fl
			if _beam_light != null and is_instance_valid(_beam_light):
				_beam_light.light_energy = 0.15 + 0.3 * fl
		else:
			# Recharging: beam almost off, dim slow pulse on the lens.
			var frac: float = clampf(_visual_cooldown / COOLDOWN_TIME, 0.0, 1.0)
			var pulse: float = 0.5 + 0.5 * sin(_visual_cooldown * 6.0)
			if _beam_mat != null:
				_beam_mat.albedo_color = Color(0.3, 0.05, 0.04, BEAM_CHARGING_ALPHA)
				_beam_mat.emission_energy_multiplier = 0.05 + 0.08 * pulse * (1.0 - frac * 0.4)
			if _lens_mat != null:
				_lens_mat.emission_energy_multiplier = 0.1 + 0.08 * pulse
			if _beam_light != null and is_instance_valid(_beam_light):
				_beam_light.light_energy = 0.02 + 0.025 * pulse
	else:
		if _beam_mat != null:
			_beam_mat.albedo_color = Color(0.75, 0.12, 0.08, BEAM_ARMED_ALPHA)
			_beam_mat.emission_energy_multiplier = 1.6
		if _lens_mat != null:
			_lens_mat.emission_energy_multiplier = _lens_energy_armed
		if _beam_light != null and is_instance_valid(_beam_light):
			_beam_light.light_energy = 0.45


func _process(delta: float) -> void:
	_sfx_tick(delta)
	# Replicated cooldown -> dimmed / recharging beam (all peers, visual only).
	if _visual_cooldown > 0.0:
		_visual_cooldown = maxf(0.0, _visual_cooldown - delta)
		_update_beam_visual()
	_animate_emitters(delta)


func _animate_emitters(delta: float) -> void:
	## M6.5 emitter animation (all peers, headless-safe procedural transforms): the rotor head
	## sweeps slowly left/right while armed (powered tracking, counter-phased between the two
	## posts), kicks into a fast decaying spin + lens flash on trigger, then sags (pitched down)
	## and twitches/blinks while the 7 s cooldown recharges, returning to the armed sweep on re-arm.
	_anim_time += delta
	if _trigger_kick > 0.0:
		_trigger_kick = maxf(0.0, _trigger_kick - delta)
	var charging: bool = _visual_cooldown > 0.0
	_rotor_spin_speed = RigAnimator.damp(_rotor_spin_speed, 0.0, 4.5, delta)
	if _rotor_spin_speed > 0.05:
		_rotor_spin = RigAnimator.wrap_phase(_rotor_spin + _rotor_spin_speed * delta)
	else:
		_rotor_spin_speed = 0.0
		# Idle: unwind the rotor smoothly back to its rest heading (normalise to [-PI, PI] first so
		# an angle sitting at TAU - eps resolves to 0 instead of sticking there).
		_rotor_spin = RigAnimator.damp_angle(wrapf(_rotor_spin, -PI, PI), 0.0, 5.0, delta)
		if absf(_rotor_spin) < 0.004:
			_rotor_spin = 0.0
	_rotor_sag = RigAnimator.damp(_rotor_sag, ROTOR_SAG_ANGLE if charging else 0.0, 7.0, delta)
	if not charging and _rotor_sag < 0.005:
		_rotor_sag = 0.0
	var pulse: float = 0.0
	if _trigger_kick > 0.0:
		pulse = _trigger_kick / TRIGGER_KICK_TIME
	elif charging:
		# Charging blink: quickens as the 7 s cooldown runs out.
		var charge_frac: float = 1.0 - clampf(_visual_cooldown / COOLDOWN_TIME, 0.0, 1.0)
		pulse = 0.5 + 0.5 * sin(_anim_time * (5.0 + 13.0 * charge_frac))
	_lens_pulse = pulse
	for i in _emitters.size():
		var e: Dictionary = _emitters[i] as Dictionary
		var rotor: Node3D = e.get("rotor") as Node3D
		if rotor == null or not is_instance_valid(rotor):
			continue
		var side: int = int(e.get("side", i))
		var rest_rot: Vector3 = e.get("rotor_rest_rot", Vector3.ZERO) as Vector3
		var side_sign: float = 1.0 if side == 0 else -1.0
		var sweep: float = 0.0
		if not charging:
			sweep = 0.14 * sin(_anim_time * 1.25 + PI * float(side))
		else:
			# Recharging: little stutter twitch + slow settle back to the beam heading.
			sweep = 0.05 * sin(_anim_time * 19.0 + PI * float(side)) * pulse
		var kick_pitch: float = 0.06 * (_trigger_kick / TRIGGER_KICK_TIME) * sin(_anim_time * 46.0) if _trigger_kick > 0.0 else 0.0
		rotor.rotation = rest_rot + Vector3(-_rotor_sag + kick_pitch, sweep + _rotor_spin * side_sign, 0.0)
		var lens: Node3D = e.get("lens") as Node3D
		if lens != null and is_instance_valid(lens):
			var base_scale: Vector3 = e.get("lens_rest_scale", Vector3.ONE) as Vector3
			lens.scale = base_scale * (1.0 + 0.10 * pulse)


# ===========================================================================
# Events (host local + clients)
# ===========================================================================

func _handle_trap_event(kind: String, data: Dictionary) -> void:
	match kind:
		"alarm":
			_visual_cooldown = COOLDOWN_TIME
			_trigger_count += 1
			# Emitter kick: fast spin + lens flash, then the cooldown sag/charging blink takes over.
			_trigger_kick = TRIGGER_KICK_TIME
			_rotor_spin_speed = TRIGGER_SPIN_SPEED
			_update_beam_visual()
			# M6.5 audio: the armed hum cuts out and the alarm shrieks (one-shot, every peer once).
			_sfx_loop_stop("hum")
			_sfx_play("tripwire_alarm", -1.5, 1.0, 32.0, 0.03, 0.9)
		"rearm":
			_visual_cooldown = 0.0
			_trigger_kick = 0.0
			if _is_host():
				_cooldown = 0.0
			_update_beam_visual()
			# M6.5 audio: reset chirp + armed hum loop back on.
			_sfx_play("tripwire_reset", -5.0, 1.0, 20.0, 0.03, 0.9)
			_sfx_loop_start("hum", "tripwire_hum_loop", -16.0, 14.0, 2.0, 0.9)
		"sync":
			_cooldown = clampf(_as_float(data.get("cooldown", 0.0), 0.0), 0.0, COOLDOWN_TIME)
			_visual_cooldown = clampf(_as_float(data.get("visual_cooldown", _cooldown), _cooldown), 0.0, COOLDOWN_TIME)
			_update_beam_visual()
			# Late-join / resync: the hum only loops while the beam is armed.
			if _visual_cooldown > 0.0:
				_sfx_loop_stop("hum")
			else:
				_sfx_loop_start("hum", "tripwire_hum_loop", -16.0, 14.0, 2.0, 0.9)
		_:
			pass
	super._handle_trap_event(kind, data)


func _send_sync_to_peer(peer_id: int) -> void:
	rpc_id(peer_id, "_rpc_trap_event", "sync", {"cooldown": _cooldown, "visual_cooldown": _visual_cooldown})


# ===========================================================================
# Host logic
# ===========================================================================

func _host_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(0.0, _cooldown - delta)
		if _cooldown <= 0.0:
			_cooldown = 0.0
			_host_broadcast("rearm", {})
		return
	for p in _living_players():
		if _is_crouching(p):
			continue
		if _player_touches_beam(p):
			_host_trigger(p)
			return


func _is_crouching(p: Node) -> bool:
	## PlayerController exposes `crouched`; also tolerate `crouching` / is_crouched().
	var c1: Variant = p.get("crouching")
	if c1 is bool and bool(c1):
		return true
	var c2: Variant = p.get("crouched")
	if c2 is bool and bool(c2):
		return true
	if p.has_method("is_crouched"):
		var c3: Variant = p.call("is_crouched")
		if c3 is bool and bool(c3):
			return true
	return false


func _player_touches_beam(p: Node) -> bool:
	if p == null or not is_instance_valid(p) or not (p is Node3D):
		return false
	var ppos: Vector3 = (p as Node3D).global_position
	var beam_y: float = (_beam_a.y + _beam_b.y) * 0.5
	if absf((ppos.y + CAPSULE_CENTER_HEIGHT) - beam_y) > VERTICAL_TOLERANCE:
		return false
	var center := Vector3(ppos.x, beam_y, ppos.z)
	return _dist_point_to_segment_xz(center, _beam_a, _beam_b) <= TRIGGER_HALF_WIDTH


static func _dist_point_to_segment_xz(p: Vector3, a: Vector3, b: Vector3) -> float:
	var p2 := Vector2(p.x, p.z)
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var ab: Vector2 = b2 - a2
	var len2: float = ab.length_squared()
	if len2 < 0.0001:
		return p2.distance_to(a2)
	var t: float = clampf((p2 - a2).dot(ab) / len2, 0.0, 1.0)
	return p2.distance_to(a2 + ab * t)


func _host_trigger(p: Node) -> void:
	_cooldown = COOLDOWN_TIME
	if p.has_method("apply_damage_from_host"):
		p.call("apply_damage_from_host", _damage, display_name)
	_host_broadcast("alarm", {"peer_id": _peer_of(p), "damage": _damage})
	_host_alarm(_beam_mid_world())


func _host_alarm(pos: Vector3) -> void:
	## Loud alarm noise: VoiceService.report_noise dispatches to group "enemies" on the
	## host/offline (Listeners converge). Direct fallback if VoiceService is unavailable.
	var vs: Node = _autoload_node("VoiceService")
	if vs != null and vs.has_method("report_noise"):
		vs.call("report_noise", 1.0, pos, "alarm")
		return
	if is_inside_tree():
		for n in get_tree().get_nodes_in_group("enemies"):
			if n != null and is_instance_valid(n) and n.has_method("apply_noise"):
				n.call("apply_noise", pos, 1.0, 0, "alarm")


func _beam_mid_world() -> Vector3:
	return (_beam_a + _beam_b) * 0.5


# ===========================================================================
# Info / bestiary
# ===========================================================================

func get_state_info() -> Dictionary:
	var info: Dictionary = super.get_state_info()
	info["cooldown"] = _cooldown
	info["armed"] = _cooldown <= 0.0
	info["damage"] = _damage
	info["a"] = _a
	info["b"] = _b
	info["beam_a"] = _beam_a
	info["beam_b"] = _beam_b
	info["trigger_count"] = _trigger_count
	info["visual_cooldown"] = _visual_cooldown
	info["has_beam"] = _beam_mesh != null and is_instance_valid(_beam_mesh)
	info["art_emitters"] = _art_emitters
	info["emitter_rotors"] = _emitters.size()
	info["rotor_spin"] = _rotor_spin
	info["rotor_spin_speed"] = _rotor_spin_speed
	info["rotor_sag"] = _rotor_sag
	info["trigger_kick"] = _trigger_kick
	info["lens_pulse"] = _lens_pulse
	info["hum_loop"] = _sfx_loop_active("hum")
	return info


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Crouch (Ctrl or C) to pass cleanly underneath the beam.",
		"A trip hits for 50 on the first floor and more deeper down — two trips kill a fresh chassis, so never run through a red glint.",
		"The alarm it screams pulls Listeners straight to you; after it fires the beam dims and recharges for 7 seconds, cross only while it is dim.",
		"Look for the paired emitter posts on opposite walls before stepping into a doorway.",
	]
	return {
		"name": "Laser Tripwire",
		"category": "trap",
		"lore": "A thin red line strung at chest height between two emitter posts. It looks almost decorative until it lances through your chassis armor for 50 damage — half a healthy chassis — and screams an alarm across the whole floor. Two trips in a row will kill a fresh unit, and deeper floors hit harder.",
		"survival_tips": tips,
	}
