class_name HallucinationVentTrap
extends BaseTrap
## Echo Descent — Hallucination Gas Vent trap.
## A floor grate that exhales pale gas for 2 seconds when a living player steps
## within its radius. Every player inside the radius receives `duration` seconds of
## hallucinations. 12 s cooldown. Contract: ROADMAP.md §5.12.

const DEFAULT_RADIUS := 2.0
const DEFAULT_DURATION := 8.0
const COOLDOWN_TIME := 12.0
const CHECK_INTERVAL := 0.2
const GAS_VISUAL_TIME := 2.0
const VERTICAL_LIMIT := 1.6

var _vent_pos: Vector3 = Vector3.ZERO
var _radius: float = DEFAULT_RADIUS
var _duration: float = DEFAULT_DURATION

# Host logic state
var _cooldown: float = 0.0
var _check_timer: float = 0.0

# Replicated visual timer (all peers)
var _gas_time: float = 0.0

# Runtime nodes
var _particles: CPUParticles3D = null
var _glow_mat: StandardMaterial3D = null
# Art pack (Blender GLB vent_grate) presence; false -> primitive frame/slats are built.
var _art_vent: bool = false
# M6.5 louver animation: Vent_Louver_0..8 rotate open on trigger with gas jitter, close after the
# 2 s burst, idle micro-rattle on cooldown. Headless-safe procedural transforms.
var _louvers: Array = []
var _louver_rest_rot: Array = []
var _louver_open: float = 0.0
var _anim_time: float = 0.0
const LOUVER_OPEN_ANGLE := 1.05

# Stats (debug / tests)
var _trigger_count: int = 0
var _affected_total: int = 0


func _init() -> void:
	display_name = "Hallucination Gas Vent"
	trigger_radius = DEFAULT_RADIUS


# ===========================================================================
# Configuration
# ===========================================================================

func _apply_config(cfg: Dictionary) -> void:
	var pos_v: Variant = cfg.get("position", null)
	if pos_v is Vector3:
		_vent_pos = pos_v as Vector3
	elif pos_v is Vector2:
		var p2: Vector2 = pos_v as Vector2
		_vent_pos = Vector3(p2.x, 0.0, p2.y)
	else:
		_vent_pos = global_position if is_inside_tree() else position
	var base_radius: float = trigger_radius if trigger_radius > 0.0 else DEFAULT_RADIUS
	var rv: Variant = cfg.get("radius", base_radius)
	if rv is float or rv is int:
		base_radius = float(rv)
	_radius = clampf(base_radius, 0.8, 8.0)
	trigger_radius = _radius
	var dv: Variant = cfg.get("duration", DEFAULT_DURATION)
	if dv is float or dv is int:
		_duration = clampf(float(dv), 1.0, 30.0)
	else:
		_duration = DEFAULT_DURATION


# ===========================================================================
# Build
# ===========================================================================

func _build() -> void:
	_sfx_setup("vent")
	var mat_dark: StandardMaterial3D = _make_material(Color(0.1, 0.11, 0.12), Color(0.0, 0.0, 0.0), 0.0, 0.55, 0.65)
	var mat_steel: StandardMaterial3D = _make_material(Color(0.28, 0.3, 0.32), Color(0.0, 0.0, 0.0), 0.0, 0.45, 0.75)
	_glow_mat = _make_material(Color(0.14, 0.19, 0.15), Color(0.42, 0.48, 0.42), 0.22, 0.4, 0.0)
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var rig := Node3D.new()
	rig.name = "VentRig"
	rig.position = _world_to_local(Vector3(_vent_pos.x, _vent_pos.y, _vent_pos.z))
	add_child(rig)

	# Prefer the Blender art-pack floor grate (0.74 x 0.10 x 0.82 m, origin at floor centre);
	# keep a thin murky under-glow plane so the gas state still reads from the floor.
	var art: Node3D = ArtLibrary.model("vent_grate")
	_art_vent = art != null
	if art != null:
		art.position = Vector3(0.0, 0.045, 0.0)
		art.scale = Vector3(1.1, 1.0, 1.1)
		art.name = "VentGrateArt"
		rig.add_child(art)
		# Phase A rig: 9 louver slats (Vent_Louver_0..8) under the Vent_Louvers group.
		_louvers.clear()
		_louver_rest_rot.clear()
		for li in 9:
			var lv: Node3D = ArtLibrary.find_part(art, "Vent_Louver_%d" % li)
			_louvers.append(lv)
			_louver_rest_rot.append(lv.rotation if lv != null else Vector3.ZERO)
		var under: MeshInstance3D = _add_box_mesh(rig, Vector3(0.94, 0.008, 0.98), Vector3(0.0, 0.006, 0.0), _glow_mat, Vector3.ZERO, "VentGlow")
		under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		# Fallback: floor frame, glowing pit and grate slats.
		_add_box_mesh(rig, Vector3(1.14, 0.045, 1.14), Vector3(0.0, 0.0225, 0.0), mat_steel, Vector3.ZERO, "VentFrame")
		_add_box_mesh(rig, Vector3(0.9, 0.052, 0.9), Vector3(0.0, 0.03, 0.0), _glow_mat, Vector3.ZERO, "VentPit")
		for i in 7:
			var z: float = -0.36 + 0.12 * float(i)
			_add_box_mesh(rig, Vector3(0.86, 0.04, 0.06), Vector3(0.0, 0.074, z), mat_dark, Vector3.ZERO, "Slat%d" % i)
		var bolt_x: Array[float] = [-1.0, 1.0]
		var bolt_z: Array[float] = [-1.0, 1.0]
		for sx in bolt_x:
			for sz in bolt_z:
				var bolt: MeshInstance3D = _add_cylinder_mesh(rig, 0.035, 0.035, 0.03, Vector3(sx * 0.5, 0.055, sz * 0.5), mat_steel, Vector3.ZERO, "Bolt")
				bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Gas particles are skipped entirely in headless mode.
	_particles = null
	if not GameConfig.is_headless():
		_particles = _build_gas_particles()
		if _particles != null:
			rig.add_child(_particles)


func _build_gas_particles() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "GasParticles"
	p.position = Vector3(0.0, 0.14, 0.0)
	p.amount = 26
	p.lifetime = 2.2
	p.preprocess = 0.0
	p.randomness = 0.5
	p.local_coords = true
	p.emitting = false
	p.one_shot = false
	p.explosiveness = 0.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 28.0
	p.gravity = Vector3(0.0, 0.35, 0.0)
	p.initial_velocity_min = 0.35
	p.initial_velocity_max = 0.9
	p.damping_min = 0.15
	p.damping_max = 0.45
	p.scale_amount_min = 0.55
	p.scale_amount_max = 1.35
	# Murky moss with violet accents -- never bright neon.
	p.color = Color(0.42, 0.55, 0.36, 0.5)
	var puff := SphereMesh.new()
	puff.radius = 0.17
	puff.height = 0.34
	puff.radial_segments = 10
	puff.rings = 5
	var puff_mat := StandardMaterial3D.new()
	puff_mat.albedo_color = Color(0.4, 0.5, 0.36, 0.32)
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_mat.emission_enabled = true
	puff_mat.emission = Color(0.54, 0.42, 0.68)
	puff_mat.emission_energy_multiplier = 0.3
	puff_mat.vertex_color_use_as_albedo = true
	puff.material = puff_mat
	p.mesh = puff
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


# ===========================================================================
# Visual state
# ===========================================================================

func _refresh_visuals() -> void:
	_update_glow_visual()
	if _particles != null and is_instance_valid(_particles):
		_particles.emitting = _gas_time > 0.0


func _update_glow_visual() -> void:
	# Murky moss/violet under-glow: barely visible at rest, sickly when gas is venting.
	if _glow_mat != null:
		if _gas_time > 0.0:
			_glow_mat.albedo_color = Color(0.24, 0.3, 0.2)
			_glow_mat.emission = Color(0.56, 0.44, 0.62)
			_glow_mat.emission_energy_multiplier = 1.15
		else:
			_glow_mat.albedo_color = Color(0.14, 0.19, 0.15)
			_glow_mat.emission = Color(0.42, 0.48, 0.42)
			_glow_mat.emission_energy_multiplier = 0.22


func _start_gas_visual() -> void:
	_gas_time = GAS_VISUAL_TIME
	if _particles != null and is_instance_valid(_particles):
		_particles.emitting = true
	_update_glow_visual()
	# M6.5 audio (ArtAudio): louver pop + gas burst + hiss loop owned for the 2 s burst.
	_sfx_play("vent_open", -4.0, 1.0, 22.0, 0.04, 0.4)
	_sfx_play("vent_gas_burst", -2.0, 1.0, 26.0, 0.04, 0.4)
	_sfx_loop_start("hiss", "gas_hiss_loop", -12.0, 18.0, 2.5, 0.4)


func _process(delta: float) -> void:
	_sfx_tick(delta)
	if _gas_time > 0.0:
		_gas_time = maxf(0.0, _gas_time - delta)
		if _gas_time <= 0.0:
			if _particles != null and is_instance_valid(_particles):
				_particles.emitting = false
			_update_glow_visual()
			# M6.5 audio: burst over -> stop/free the hiss loop and close the louvers with a clack.
			_sfx_loop_stop("hiss")
			_sfx_play("vent_close", -5.0, 1.0, 20.0, 0.04, 0.4)
	_animate_louvers(delta)


func _animate_louvers(delta: float) -> void:
	## M6.5 louver animation (all peers, headless-safe): Vent_Louver_0..8 snap open around local X
	## while gas vents (with a staggered rattle/jitter), close again as the 2 s burst ends, and
	## carry a faint idle micro-rattle the rest of the time.
	_anim_time += delta
	var want: float = 1.0 if _gas_time > 0.0 else 0.0
	_louver_open = RigAnimator.damp(_louver_open, want, 12.0 if want > 0.5 else 7.5, delta)
	if want <= 0.0 and _louver_open < 0.01:
		_louver_open = 0.0
	var venting: bool = _louver_open > 0.02
	for i in _louvers.size():
		var lv: Node3D = _louvers[i] as Node3D
		if lv == null or not is_instance_valid(lv):
			continue
		var rest: Vector3 = _louver_rest_rot[i] as Vector3 if i < _louver_rest_rot.size() else Vector3.ZERO
		# Stagger: slats nearer the centre open slightly later; each rattles on its own phase.
		var stagger: float = clampf(_louver_open * 1.35 - absf(float(i) - 4.0) * 0.035, 0.0, 1.0)
		var angle: float = LOUVER_OPEN_ANGLE * stagger
		var rattle: float = 0.10 * sin(_anim_time * 21.0 + float(i) * 1.7) * stagger
		var idle: float = 0.012 * sin(_anim_time * 2.3 + float(i) * 0.9)
		lv.rotation = rest + Vector3(angle + rattle + idle, 0.0, 0.0)


# ===========================================================================
# Events (host local + clients)
# ===========================================================================

func _handle_trap_event(kind: String, data: Dictionary) -> void:
	match kind:
		"gas":
			_trigger_count += 1
			_start_gas_visual()
		_:
			pass
	super._handle_trap_event(kind, data)


func _send_sync_to_peer(peer_id: int) -> void:
	if _gas_time > 0.0:
		rpc_id(peer_id, "_rpc_trap_event", "gas", {"duration": _duration, "radius": _radius, "affected": 0})


# ===========================================================================
# Host logic
# ===========================================================================

func _host_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(0.0, _cooldown - delta)
		if _cooldown < 0.0:
			_cooldown = 0.0
	_check_timer -= delta
	if _check_timer > 0.0:
		return
	_check_timer = CHECK_INTERVAL
	if _cooldown > 0.0:
		return
	var affected: Array[Node] = []
	for p in _living_players():
		if not (p is Node3D):
			continue
		var ppos: Vector3 = (p as Node3D).global_position
		if absf(ppos.y - _vent_pos.y) > VERTICAL_LIMIT:
			continue
		if _flat_distance(ppos, _vent_pos) <= _radius:
			affected.append(p)
	if affected.is_empty():
		return
	for p in affected:
		if p.has_method("apply_hallucination_from_host"):
			p.call("apply_hallucination_from_host", _duration)
		_notify_peer(_peer_of(p), "Hallucinogenic gas floods the vent!")
	_cooldown = COOLDOWN_TIME
	_affected_total += affected.size()
	_host_broadcast("gas", {"duration": _duration, "radius": _radius, "affected": affected.size()})


# ===========================================================================
# Info / bestiary
# ===========================================================================

func get_state_info() -> Dictionary:
	var info: Dictionary = super.get_state_info()
	info["vent_pos"] = _vent_pos
	info["radius"] = _radius
	info["duration"] = _duration
	info["cooldown"] = _cooldown
	info["gas_time"] = _gas_time
	info["trigger_count"] = _trigger_count
	info["affected_total"] = _affected_total
	info["has_particles"] = _particles != null and is_instance_valid(_particles)
	info["emitting"] = _particles != null and is_instance_valid(_particles) and _particles.emitting
	info["art_vent"] = _art_vent
	info["art_louvers"] = _louver_count()
	info["louver_open"] = _louver_open
	info["hiss_loop"] = _sfx_loop_active("hiss")
	return info


func _louver_count() -> int:
	var n: int = 0
	for lv in _louvers:
		if lv != null and is_instance_valid(lv):
			n += 1
	return n


static func get_bestiary_entry() -> Dictionary:
	var tips: Array[String] = [
		"Step wide around floor grates: the trigger radius is about two metres.",
		"If the gas hits you, trust your HUD and your teammates — voices in the fog are not real.",
		"The vent needs 12 seconds to recharge, but the hallucinations last 8; keep moving with a partner.",
		"Crouching does not protect you from gas. Distance does.",
	]
	return {
		"name": "Hallucination Gas Vent",
		"category": "trap",
		"lore": "A floor grate that exhales sweet, pale gas the moment footsteps pass too near. The whispers that follow sound exactly like your teammates — until they start telling you to walk toward the dark.",
		"survival_tips": tips,
	}
