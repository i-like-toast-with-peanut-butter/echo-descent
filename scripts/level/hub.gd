extends Node3D
## Echo Descent — Surface Command Staging Hub (ROADMAP §1.1 / §5.11, ART_DIRECTION §5.3 / §11.3).
## A dim, cavernous derelict-bunker staging hall: wet concrete floor, stained concrete walls,
## rusted steel beams/columns, art-pack set dressing (hub_signal_dish, hub_console_bank,
## hub_generator, lift arch + blast door, lockers, crates, bunks, racks) and localized light
## pools around the six terminals. At the centre stands an old round mainframe computer ring
## (`hub_round_computer` GLB with a primitive old-metal fallback) instead of any glowing sci-fi
## pedestal: worn painted floor markings, cable trunks and moss replace the old neon rings.
## Everything else sits in deep shadow — the hub is safe, not bright. Terminals, spawn points,
## colliders and register_scene stay contract-compatible.

const HALL_HALF_X := 15.0
const HALL_HALF_Z := 12.0
const HALL_HEIGHT := 5.6
const WALL_T := 0.5

# Central round mainframe (old computer ring) + spawn ring. Values live in FacilityGenerator
# (single source asserted by tests/test_level.gd); SPAWN_RING_RADIUS - MAINFRAME_DESK_RADIUS =
# 2.7 m clear walk ring outside the desk collider.
const MAINFRAME_DESK_RADIUS := FacilityGenerator.HUB_MAINFRAME_DESK_RADIUS
const MAINFRAME_DESK_HEIGHT := FacilityGenerator.HUB_MAINFRAME_DESK_HEIGHT
const MAINFRAME_CORE_RADIUS := FacilityGenerator.HUB_MAINFRAME_CORE_RADIUS
const MAINFRAME_CORE_HEIGHT := FacilityGenerator.HUB_MAINFRAME_CORE_HEIGHT
const MAINFRAME_MODEL_HEIGHT := FacilityGenerator.HUB_MAINFRAME_MODEL_HEIGHT
const SPAWN_RING_RADIUS := FacilityGenerator.HUB_SPAWN_RING_RADIUS
const SPAWN_RING_COUNT := FacilityGenerator.HUB_SPAWN_RING_COUNT

const ACCENT_AMBER := Color(0.92, 0.56, 0.20, 1.0)
const ACCENT_TEAL := Color(0.22, 0.62, 0.44, 1.0)
const POOL_WARM := Color(0.86, 0.80, 0.64)
const POOL_COOL := Color(0.70, 0.80, 0.70)

const ART_LIB_PATH := "res://scripts/art/asset_library.gd"
const ART_MATS_PATH := "res://scripts/art/material_library.gd"
const ART_ATMO_PATH := "res://scripts/art/atmosphere.gd"
const WORLD_ANIM := preload("res://scripts/level/world_anim.gd")
const LEVEL_AUDIO := preload("res://scripts/level/level_audio.gd")
const INFO_SCREENS := preload("res://scripts/level/info_screens.gd")
const INFO_SCREEN_LINK := preload("res://scripts/level/info_screen_link.gd")
const HUB_AMBIENCE_SEED := 20261227
const HUB_AMBIENCE_MIN_GAP := 18.0
const HUB_AMBIENCE_MAX_GAP := 35.0
const HUB_AMBIENT_POINTS: Array[Vector3] = [
	Vector3(-11.8, 2.2, -9.0),   # signal dish / NW corner
	Vector3(12.6, 2.0, 1.0),     # generator bay / east wall
	Vector3(0.0, 2.4, -10.6),    # descent lift arch / north wall
	Vector3(-12.5, 2.0, 9.0),    # crate stack / SW corner
]

const TERMINAL_DEFS := FacilityGenerator.HUB_TERMINAL_DEFS

var spawn_points: Array[Transform3D] = []
var terminals: Array[HubTerminal] = []

var _world_root: Node3D = null
var _terminals_root: Node3D = null
var _mats: Dictionary = {}
var _seq: int = 0
var _fx_time: float = 0.0
var _flicker_lights: Array = []
# Milestone 6.5 world animation state (local accumulated time; rests stored separately).
var _anim_time: float = 0.0
var _reels: Array = []            # [{index, node, base: Vector3, angle}]
var _mf_mats: Array = []          # [{mat: StandardMaterial3D, base, amp, speed, phase}]
var _dish_rotor: Node3D = null
var _dish_base: Vector3 = Vector3.ZERO
var _flywheels: Array = []        # [{index, node, base: Vector3, angle}]
var _lift_arch_ring: Node3D = null
var _lift_arch_ring_base: Vector3 = Vector3.ZERO
var _lift_ring_ang: float = 0.0
var _lift_arch_beacons: Array = []   # [{node, base: Vector3, phase}]
var _audio = null                     # LevelAudio helper (scene-local loops + cues)
# In-world CRT info screens (HUD declutter: controls/mission briefing + live resource ledger).
var _info_briefing: Node3D = null
var _info_board: Node3D = null
var _info_link = null
var _info_poll_accum: float = 0.0
var _art_lib: Script = null
var _art_mats: Script = null
var _art_atmo: Script = null


func _ready() -> void:
	_ensure_art()
	_audio = LEVEL_AUDIO.new()
	_audio.attach(self)
	_build_palette()
	_world_root = Node3D.new()
	_world_root.name = "World"
	add_child(_world_root)
	_terminals_root = Node3D.new()
	_terminals_root.name = "Terminals"
	add_child(_terminals_root)

	_build_environment()
	_build_shell()
	_build_roof_structure()
	_build_mainframe()
	_build_floor_markings()
	_build_lift_lobby()
	_build_set_dressing()
	_build_signage()
	_build_info_screens()
	_build_lighting()
	_build_terminals()
	_build_spawn_points()

	# Scene-local ambience beds (parented under the hub root) + deterministic sparse metal groans.
	_audio.start_default_loop("amb_hub_hum_loop")
	_audio.start_default_loop("amb_electrical_buzz_loop")
	_audio.arm_ambience(HUB_AMBIENCE_SEED, 0, "hub", HUB_AMBIENCE_MIN_GAP, HUB_AMBIENCE_MAX_GAP)
	_connect_info_screen_link()

	GameSession.register_scene(self, spawn_points)


func _exit_tree() -> void:
	if _info_link != null:
		_info_link.unbind()
	if _audio != null:
		_audio.shutdown()


func get_level_audio():
	return _audio


func get_info_screens() -> Dictionary:
	return {"briefing": _info_briefing, "resource_board": _info_board}


func get_info_link():
	return _info_link


func _process(delta: float) -> void:
	_animate_world(delta)
	_animate_flicker(delta)
	_update_ambient_audio(delta)
	_info_poll_accum += delta
	if _info_poll_accum >= 0.35:
		_info_poll_accum = 0.0
		if _info_link != null:
			_info_link.refresh()


## Sparse deterministic hub ambience: an occasional low-volume spatial metal groan from a fixed
## perimeter point every 18-35 s (seeded; own RNG, never touches gameplay/plan RNGs).
func _update_ambient_audio(delta: float) -> void:
	if _audio == null or _audio.is_shutdown():
		return
	var due: int = _audio.tick_ambience(delta)
	for _i in due:
		var idx: int = _audio.next_ambient_int(HUB_AMBIENT_POINTS.size())
		var pos: Vector3 = HUB_AMBIENT_POINTS[idx]
		var id: String = _audio.next_ambient_variant("amb_metal_groan", 3)
		var pitch: float = _audio.next_ambient_range(0.94, 1.04)
		_audio.play_spatial_cue(id, pos, -12.0, pitch, 24.0, 4.0)


## Deterministic world motion (M6.5): mainframe tape reels / status LEDs, signal dish scan,
## generator flywheels and the descent-lift arch ring/beacons. Purely visual, local time only;
## no colliders, lights or labels are added/removed. Delta <= 0 frames are ignored.
func _animate_world(delta: float) -> void:
	if delta <= 0.0 or is_nan(delta) or is_inf(delta):
		return
	_anim_time += delta
	for e_v in _reels:
		var e: Dictionary = e_v
		var n_v: Variant = e["node"]
		if n_v == null or not is_instance_valid(n_v):
			continue
		var n: Node3D = n_v as Node3D
		var idx: int = int(e["index"])
		var ang: float = WORLD_ANIM.spin_step(float(e["angle"]), WORLD_ANIM.reel_omega(idx, _anim_time), delta)
		e["angle"] = ang
		var base: Vector3 = e["base"]
		n.rotation = Vector3(base.x, base.y, base.z + ang)
	for m_v in _mf_mats:
		var m: Dictionary = m_v
		var mat_v: Variant = m["mat"]
		if mat_v == null or not is_instance_valid(mat_v):
			continue
		var mat: StandardMaterial3D = mat_v as StandardMaterial3D
		var f: float = 1.0 + float(m["amp"]) * sin(_anim_time * float(m["speed"]) + float(m["phase"]))
		mat.emission_energy_multiplier = float(m["base"]) * f
	if _dish_rotor != null and is_instance_valid(_dish_rotor):
		_dish_rotor.rotation = Vector3(
			_dish_base.x + WORLD_ANIM.dish_pitch(_anim_time),
			_dish_base.y + WORLD_ANIM.dish_yaw(_anim_time),
			_dish_base.z)
	for e_v in _flywheels:
		var e: Dictionary = e_v
		var n_v: Variant = e["node"]
		if n_v == null or not is_instance_valid(n_v):
			continue
		var n: Node3D = n_v as Node3D
		var idx: int = int(e["index"])
		var ang: float = WORLD_ANIM.spin_step(float(e["angle"]), WORLD_ANIM.flywheel_omega(idx, _anim_time), delta)
		e["angle"] = ang
		var base: Vector3 = e["base"]
		n.rotation = Vector3(base.x + ang, base.y, base.z)
	if _lift_arch_ring != null and is_instance_valid(_lift_arch_ring):
		_lift_ring_ang = WORLD_ANIM.spin_step(_lift_ring_ang, WORLD_ANIM.lift_ring_omega(false, false), delta)
		_lift_arch_ring.rotation = Vector3(_lift_arch_ring_base.x, _lift_arch_ring_base.y, _lift_arch_ring_base.z + _lift_ring_ang)
	for b_v in _lift_arch_beacons:
		var b: Dictionary = b_v
		var bn_v: Variant = b["node"]
		if bn_v == null or not is_instance_valid(bn_v):
			continue
		var bn: Node3D = bn_v as Node3D
		var sc: Vector3 = b["base"]
		bn.scale = sc * WORLD_ANIM.pulse_factor(_anim_time, 1.35, float(b["phase"]), 0.05)


func _animate_flicker(delta: float) -> void:
	if _flicker_lights.is_empty() or delta <= 0.0:
		return
	_fx_time += delta
	for e_v in _flicker_lights:
		var e: Dictionary = e_v
		var l: Variant = e["node"]
		if l == null or not is_instance_valid(l):
			continue
		var light := l as Light3D
		var mult := 1.0
		var k: float = float(e["intensity"])
		if k > 0.0:
			if _art_atmo != null:
				var fm: Variant = _art_atmo.call("flicker_multiplier", _fx_time, int(e["seed"]), k)
				if fm is float or fm is int:
					mult = float(fm)
			else:
				var ph: float = float(int(e["seed"]) % 997) * 0.137
				var slow: float = 0.86 + 0.14 * sin(_fx_time * 0.8 + ph)
				var bad: float = 1.0 if fmod(_fx_time * 0.6 + ph, 4.5) > 0.35 else 0.35
				mult = slow * bad * (1.0 - 0.18 * absf(sin(_fx_time * 18.0 + ph)))
		light.light_energy = float(e["base"]) * clampf(mult, 0.0, 1.1)


# ---------------------------------------------------------------------------
# Art-pack / material helpers (dynamic, graceful fallback to bunker-toned primitives)
# ---------------------------------------------------------------------------

func _ensure_art() -> void:
	_art_lib = _try_script(ART_LIB_PATH)
	_art_mats = _try_script(ART_MATS_PATH)
	_art_atmo = _try_script(ART_ATMO_PATH)


func _try_script(path: String) -> Script:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	return res as Script if res is Script else null


func _material(kind: String) -> Material:
	if _art_mats != null:
		var sm: Variant = _art_mats.call("make_bunker_surface", kind)
		if sm is Material:
			return sm as Material
		var fb: Variant = null
		match kind:
			"floor_wet":
				fb = _art_mats.call("wet_floor", true)
			"concrete_wet":
				fb = _art_mats.call("concrete", true, true)
			"steel_rusted":
				fb = _art_mats.call("steel", true, false)
			"hazard_faded":
				fb = _art_mats.call("hazard_faded")
			_:
				fb = _art_mats.call("concrete", false, true)
		if fb is Material:
			return fb as Material
	# Fallback flat materials.
	var m := StandardMaterial3D.new()
	match kind:
		"floor_wet":
			m.albedo_color = Color(0.06, 0.066, 0.06)
			m.roughness = 0.28
			m.metallic = 0.12
		"steel_rusted":
			m.albedo_color = Color(0.2, 0.16, 0.12)
			m.roughness = 0.62
			m.metallic = 0.5
		"hazard_faded":
			m.albedo_color = Color(0.5, 0.36, 0.1)
			m.roughness = 0.74
		_:
			m.albedo_color = Color(0.14, 0.145, 0.13)
			m.roughness = 0.9
	return m


func _make_mat(color: Color, roughness: float, metallic: float, emission: Color = Color(0, 0, 0), energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _palette_mat(id: String, fallback_color: Color, roughness: float, metallic: float) -> Material:
	if _art_mats != null:
		var pm: Variant = _art_mats.call("get_material", id)
		if pm is Material:
			return pm as Material
	return _make_mat(fallback_color, roughness, metallic)


func _build_palette() -> void:
	_mats = {
		"floor": _material("floor_wet"),
		"wall": _material("concrete_wet"),
		"steel_rust": _material("steel_rusted"),
		"hazard": _material("hazard_faded"),
		"steel": _palette_mat("steel", Color(0.19, 0.2, 0.19), 0.55, 0.55),
		"steel_dark": _palette_mat("steel_dark", Color(0.07, 0.074, 0.07), 0.62, 0.45),
		"dado": _palette_mat("paint_green", Color(0.125, 0.2, 0.175), 0.8, 0.15),
		"puddle": _palette_mat("puddle", Color(0.025, 0.035, 0.03, 0.55), 0.05, 0.15),
		"moss": _palette_mat("moss_dark", Color(0.065, 0.095, 0.04), 0.95, 0.0),
		"rubber": _palette_mat("rubber", Color(0.038, 0.04, 0.036), 0.94, 0.0),
	}
	var cb_v: Variant = _palette_mat("concrete", Color(0.09, 0.09, 0.085), 0.95, 0.0)
	if cb_v is StandardMaterial3D:
		var cm := (cb_v as StandardMaterial3D).duplicate() as StandardMaterial3D
		cm.albedo_color = Color(0.30, 0.31, 0.30)
		cm.roughness = 0.96
		_mats["ceiling"] = cm
	else:
		_mats["ceiling"] = cb_v
	var cp_v: Variant = _palette_mat("concrete", Color(0.2, 0.2, 0.185), 0.93, 0.0)
	if cp_v is StandardMaterial3D:
		var pm2 := (cp_v as StandardMaterial3D).duplicate() as StandardMaterial3D
		pm2.albedo_color = Color(0.56, 0.55, 0.5)
		_mats["concrete"] = pm2
	else:
		_mats["concrete"] = cp_v
	# Old-hardware emissives only: dim amber/teal CRT phosphor faces and tiny indicator LEDs
	# (no glowing rings, neon strips or big emissive bars).
	_mats["crt_amber"] = _make_mat(Color(0.16, 0.10, 0.03), 0.35, 0.0, Color(0.96, 0.60, 0.24), 0.9)
	_mats["crt_teal"] = _make_mat(Color(0.03, 0.10, 0.08), 0.35, 0.0, Color(0.30, 0.64, 0.48), 0.8)
	_mats["led_amber"] = _make_mat(Color(0.22, 0.12, 0.03), 0.4, 0.0, ACCENT_AMBER, 0.9)
	_mats["led_green"] = _make_mat(Color(0.05, 0.16, 0.06), 0.4, 0.0, Color(0.42, 0.78, 0.38), 0.8)
	_mats["lens_dead"] = _make_mat(Color(0.07, 0.075, 0.07), 0.45, 0.1)
	# Worn, non-emissive industrial paint + old hardware surfaces.
	_mats["paint_amber"] = _make_mat(Color(0.34, 0.25, 0.09), 0.92, 0.0)
	_mats["paint_teal"] = _make_mat(Color(0.13, 0.20, 0.17), 0.92, 0.0)
	_mats["gauge_face"] = _make_mat(Color(0.50, 0.47, 0.38), 0.55, 0.05)
	_mats["copper"] = _palette_mat("copper", Color(0.31, 0.20, 0.12), 0.55, 0.6)


# ---------------------------------------------------------------------------
# Primitive / art helpers
# ---------------------------------------------------------------------------

func _next_seq() -> int:
	_seq += 1
	return _seq


func _add_box(parent: Node3D, base_name: String, pos: Vector3, size: Vector3, mat: Material, collide: bool = true, rot: Vector3 = Vector3.ZERO) -> Node3D:
	var node: Node3D
	if collide:
		var sb := StaticBody3D.new()
		sb.collision_layer = GameConfig.COLLISION_WORLD
		sb.collision_mask = 0
		node = sb
	else:
		node = Node3D.new()
	node.name = "%s_%03d" % [base_name, _next_seq()]
	node.position = pos
	node.rotation = rot
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	node.add_child(mi)
	if collide:
		var cs := CollisionShape3D.new()
		cs.name = "Shape"
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		node.add_child(cs)
	parent.add_child(node)
	return node


func _add_blocker(parent: Node3D, base_name: String, pos: Vector3, size: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = "%s_%03d" % [base_name, _next_seq()]
	sb.position = pos
	sb.collision_layer = GameConfig.COLLISION_WORLD
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	parent.add_child(sb)
	return sb


func _add_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, base_name: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "%s_%03d" % [base_name, _next_seq()]
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _add_box_mesh(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, base_name: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _add_mesh(parent, bm, pos, mat, base_name, rot)


func _cyl_mesh(radius: float, height: float, segments: int = 28) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segments
	cm.rings = 1
	return cm


func _torus_mesh(inner_radius: float, outer_radius: float) -> TorusMesh:
	var tm := TorusMesh.new()
	tm.inner_radius = inner_radius
	tm.outer_radius = outer_radius
	tm.rings = 40
	tm.ring_segments = 6
	return tm


func _sphere_mesh(radius: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	return sm


func _add_label(parent: Node3D, text: String, pos: Vector3, rot_y: float, font_size: int, pixel_size: float, color: Color, outline_size: int = 16, base_name: String = "Label") -> Label3D:
	var lb := Label3D.new()
	lb.name = "%s_%03d" % [base_name, _next_seq()]
	lb.text = text
	lb.position = pos
	lb.rotation.y = rot_y
	lb.font_size = font_size
	lb.pixel_size = pixel_size
	lb.modulate = color
	lb.outline_size = outline_size
	lb.outline_modulate = Color(0.012, 0.016, 0.014, 1.0)
	lb.shaded = false
	lb.double_sided = false
	parent.add_child(lb)
	return lb


func _add_light(parent: Node3D, pos: Vector3, color: Color, energy: float, light_range: float, base_name: String = "Light", attenuation: float = 1.7) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = "%s_%03d" % [base_name, _next_seq()]
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	l.omni_attenuation = attenuation
	l.shadow_enabled = false
	parent.add_child(l)
	return l


func _register_flicker(light: Light3D, base_energy: float, intensity: float, seed_v: int) -> void:
	_flicker_lights.append({"node": light, "base": base_energy, "intensity": intensity, "seed": seed_v})


func _add_mf_mat(mat: StandardMaterial3D, base_energy: float, amp: float, speed: float, phase: float) -> void:
	_mf_mats.append({"mat": mat, "base": base_energy, "amp": amp, "speed": speed, "phase": phase})


## Collect the 12 mainframe tape-reel rig pivots (`TapeReel_0..11`, rest transforms intact).
func _collect_mainframe_reels(art: Node) -> void:
	_reels.clear()
	for k in WORLD_ANIM.REEL_COUNT:
		var reel: Node = art.find_child("TapeReel_%d" % k, true, false)
		if reel is Node3D:
			var rn: Node3D = reel as Node3D
			_reels.append({"index": k, "node": rn, "base": rn.rotation, "angle": 0.0})


func _collect_lift_arch_anim(arch: Node) -> void:
	_lift_arch_ring = null
	_lift_arch_beacons.clear()
	_lift_ring_ang = 0.0
	if arch == null:
		return
	var ring: Node = arch.find_child("Elevator_Ring", true, false)
	if ring is Node3D:
		_lift_arch_ring = ring as Node3D
		_lift_arch_ring_base = _lift_arch_ring.rotation
	var bi := 0
	for nm in ["Elevator_Beacon_L", "Elevator_Beacon_R"]:
		var b: Node = arch.find_child(str(nm), true, false)
		if b is Node3D:
			var bn: Node3D = b as Node3D
			_lift_arch_beacons.append({"node": bn, "base": bn.scale, "phase": float(bi) * PI})
			bi += 1


func _art_model(id: String) -> Node3D:
	if _art_lib == null:
		return null
	var n: Variant = _art_lib.call("model", id)
	if n is Node3D:
		return n as Node3D
	if n is Node:
		(n as Node).free()
	return null


func _add_art(parent: Node3D, id: String, pos: Vector3, rot_y: float = 0.0, scl: float = 1.0, base_name: String = "Prop") -> Node3D:
	var node := _art_model(id)
	if node == null:
		return null
	node.name = "%s_%s_%03d" % [base_name, id, _next_seq()]
	node.position = pos
	node.rotation.y = rot_y
	node.scale = Vector3.ONE * scl
	parent.add_child(node)
	return node


func _add_art_rot(parent: Node3D, id: String, pos: Vector3, rot: Vector3, scl: float = 1.0, base_name: String = "Prop") -> Node3D:
	var node := _art_model(id)
	if node == null:
		return null
	node.name = "%s_%s_%03d" % [base_name, id, _next_seq()]
	node.position = pos
	node.rotation = rot
	node.scale = Vector3.ONE * scl
	parent.add_child(node)
	return node


func _mat_base_name(mat: Material) -> String:
	if mat == null:
		return ""
	var n: String = mat.resource_name
	if n == "":
		return ""
	return n.split(".")[0]


func _replace_model_mat(root: Node, mat_name: String, replacement: Material) -> int:
	if root == null or replacement == null:
		return 0
	var touched := 0
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(i)
				if mat != null and _mat_base_name(mat) == mat_name:
					mi.set_surface_override_material(i, replacement)
					touched += 1
	for c in root.get_children():
		touched += _replace_model_mat(c, mat_name, replacement)
	return touched


## Crate stack helper: art crates + one invisible box blocker covering the footprint.
func _crate_stack(base_pos: Vector3, crates: Array, block_size: Vector3, block_center: Vector3) -> void:
	for i in crates.size():
		var c: Dictionary = crates[i]
		var rel: Vector3 = c["pos"]
		_add_art(_world_root, str(c["id"]), Vector3(base_pos.x + rel.x, rel.y, base_pos.z + rel.z), float(c.get("rot", 0.0)), 1.0, "HubCrate")
	if block_size.x > 0.05:
		_add_blocker(_world_root, "CrateBlock", Vector3(base_pos.x + block_center.x, block_center.y, base_pos.z + block_center.z), block_size)


# ---------------------------------------------------------------------------
# Environment
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	if _art_atmo != null:
		_art_atmo.call("apply_to_environment", env, "hub")
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.006, 0.008, 0.008)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.42, 0.50, 0.46)
		env.ambient_light_energy = 0.06
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 1.0
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		env.fog_light_color = Color(0.30, 0.36, 0.33)
		env.fog_light_energy = 0.32
		env.fog_density = 0.02
		env.glow_enabled = true
		env.glow_intensity = 0.5
		env.glow_strength = 0.75
		env.glow_bloom = 0.06
	# Readability pass: ambient lifted a little (still deep-shadow bunker dark) and slightly
	# warmer exposure so set-piece silhouettes read without a torch.
	env.ambient_light_color = Color(0.44, 0.52, 0.48)
	env.ambient_light_energy = 0.082
	env.tonemap_exposure = 1.06
	env.fog_light_energy = 0.36
	env.fog_density = 0.02
	var we := WorldEnvironment.new()
	we.name = "HubEnvironment"
	we.environment = env
	add_child(we)


# ---------------------------------------------------------------------------
# Shell (wet floor, stained walls, dark ceiling, rusted steel columns)
# ---------------------------------------------------------------------------

func _build_shell() -> void:
	var f: Material = _mats["floor"]
	var w: Material = _mats["wall"]
	var c: Material = _mats["ceiling"]
	_add_box(_world_root, "Floor", Vector3(0, -0.25, 0), Vector3(HALL_HALF_X * 2.0, 0.5, HALL_HALF_Z * 2.0), f)
	_add_box(_world_root, "Ceiling", Vector3(0, HALL_HEIGHT + 0.25, 0), Vector3(HALL_HALF_X * 2.0, 0.5, HALL_HALF_Z * 2.0), c)
	_add_box(_world_root, "WallNorth", Vector3(0, HALL_HEIGHT * 0.5, -(HALL_HALF_Z + WALL_T * 0.5)), Vector3(HALL_HALF_X * 2.0 + WALL_T, HALL_HEIGHT, WALL_T), w)
	_add_box(_world_root, "WallSouth", Vector3(0, HALL_HEIGHT * 0.5, HALL_HALF_Z + WALL_T * 0.5), Vector3(HALL_HALF_X * 2.0 + WALL_T, HALL_HEIGHT, WALL_T), w)
	_add_box(_world_root, "WallWest", Vector3(-(HALL_HALF_X + WALL_T * 0.5), HALL_HEIGHT * 0.5, 0), Vector3(WALL_T, HALL_HEIGHT, HALL_HALF_Z * 2.0), w)
	_add_box(_world_root, "WallEast", Vector3(HALL_HALF_X + WALL_T * 0.5, HALL_HEIGHT * 0.5, 0), Vector3(WALL_T, HALL_HEIGHT, HALL_HALF_Z * 2.0), w)

	# Rusted steel support columns (corners + mid walls).
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(_world_root, "Column", Vector3(sx * (HALL_HALF_X - 0.62), HALL_HEIGHT * 0.5, sz * (HALL_HALF_Z - 0.65)), Vector3(0.85, HALL_HEIGHT, 0.85), _mats["steel_rust"])
			_add_box(_world_root, "ColumnFoot", Vector3(sx * (HALL_HALF_X - 0.62), 0.2, sz * (HALL_HALF_Z - 0.65)), Vector3(1.05, 0.4, 1.05), _mats["steel_dark"], false)
	for sx2 in [-1.0, 1.0]:
		_add_box(_world_root, "MidColumn", Vector3(sx2 * (HALL_HALF_X - 0.58), HALL_HEIGHT * 0.5, 0.0), Vector3(0.7, HALL_HEIGHT, 0.7), _mats["steel_rust"])

	# Dado band (peeling institutional paint) + rusted trim around the walls.
	var z_n: float = -HALL_HALF_Z + 0.035
	var z_s: float = HALL_HALF_Z - 0.035
	var x_w: float = -HALL_HALF_X + 0.035
	var x_e: float = HALL_HALF_X - 0.035
	_add_box(_world_root, "DadoN_A", Vector3(-(HALL_HALF_X + 2.0) * 0.5, 0.55, z_n), Vector3(HALL_HALF_X - 2.0, 1.1, 0.07), _mats["dado"], false)
	_add_box(_world_root, "DadoN_B", Vector3((HALL_HALF_X + 2.0) * 0.5, 0.55, z_n), Vector3(HALL_HALF_X - 2.0, 1.1, 0.07), _mats["dado"], false)
	_add_box(_world_root, "DadoS", Vector3(0, 0.55, z_s), Vector3(HALL_HALF_X * 2.0 - 1.2, 1.1, 0.07), _mats["dado"], false)
	_add_box(_world_root, "DadoW", Vector3(x_w, 0.55, 0), Vector3(0.07, 1.1, HALL_HALF_Z * 2.0 - 1.2), _mats["dado"], false)
	_add_box(_world_root, "DadoE", Vector3(x_e, 0.55, 0), Vector3(0.07, 1.1, HALL_HALF_Z * 2.0 - 1.2), _mats["dado"], false)
	_add_box(_world_root, "RailN", Vector3(0, 1.14, -HALL_HALF_Z + 0.06), Vector3(HALL_HALF_X * 2.0 - 1.2, 0.08, 0.08), _mats["steel_rust"], false)
	_add_box(_world_root, "RailS", Vector3(0, 1.14, HALL_HALF_Z - 0.06), Vector3(HALL_HALF_X * 2.0 - 1.2, 0.08, 0.08), _mats["steel_rust"], false)
	_add_box(_world_root, "RailW", Vector3(-HALL_HALF_X + 0.06, 1.14, 0), Vector3(0.08, 0.08, HALL_HALF_Z * 2.0 - 1.2), _mats["steel_rust"], false)
	_add_box(_world_root, "RailE", Vector3(HALL_HALF_X - 0.06, 1.14, 0), Vector3(0.08, 0.08, HALL_HALF_Z * 2.0 - 1.2), _mats["steel_rust"], false)


func _build_roof_structure() -> void:
	# Exposed rusted roof trusses (dark silhouettes high above the pools). No truss or tie crosses
	# the hall centre (z = 0): the mainframe spire meets its ceiling junction there.
	for tz in [-8.4, -4.2, 4.2, 8.4]:
		_add_box(_world_root, "Truss", Vector3(0, HALL_HEIGHT - 0.24, tz), Vector3(HALL_HALF_X * 2.0 - 0.5, 0.34, 0.24), _mats["steel_dark"], false)
		# Shorter / gentler ties: they keep the diagonal roof-truss silhouette but their dipped ends
		# stay clear of the wall stencils, wall pipes and banners.
		_add_box(_world_root, "TrussTie", Vector3(0, HALL_HEIGHT - 0.78, tz), Vector3(HALL_HALF_X * 2.0 - 8.0, 0.12, 0.16), _mats["steel_dark"], false, Vector3(0, 0, 0.12 if tz <= 0.0 else -0.12))
	for tx in [-7.4, 7.4]:
		_add_box(_world_root, "RoofBeam", Vector3(tx, HALL_HEIGHT - 0.5, 0), Vector3(0.24, 0.26, HALL_HALF_Z * 2.0 - 0.6), _mats["steel_dark"], false)
	# A few hanging cables for silhouette.
	for cab in [Vector3(-4.6, HALL_HEIGHT - 0.2, -7.0), Vector3(5.2, HALL_HEIGHT - 0.2, 5.6), Vector3(-10.6, HALL_HEIGHT - 0.2, 2.4), Vector3(10.2, HALL_HEIGHT - 0.2, -4.0)]:
		var cpos: Vector3 = cab
		_add_box(_world_root, "HangingCable", Vector3(cpos.x, cpos.y - 0.8, cpos.z), Vector3(0.035, 1.6, 0.035), _mats["rubber"], false, Vector3(0.1, 0.0, 0.14))


# ---------------------------------------------------------------------------
# Central round mainframe computer (old-metal ring; replaces the old sci-fi dais)
# ---------------------------------------------------------------------------

func _add_cylinder_blocker(parent: Node3D, base_name: String, pos: Vector3, radius: float, height: float) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = "%s_%03d" % [base_name, _next_seq()]
	sb.position = pos
	sb.collision_layer = GameConfig.COLLISION_WORLD
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	cs.shape = cyl
	sb.add_child(cs)
	parent.add_child(sb)
	return sb


func _build_mainframe() -> void:
	# Static collision (layer 1): round desk ring (2.5 m radius x 1.2 m) + floor-to-ceiling central
	# spire column (1.15 m radius x 5.6 m = hub ceiling). With the 8 spawns on SPAWN_RING_RADIUS
	# (5.2 m) this leaves a 2.7 m clear walk ring outside the desk collider.
	_add_cylinder_blocker(_world_root, "MainframeDeskBlock", Vector3(0.0, MAINFRAME_DESK_HEIGHT * 0.5, 0.0), MAINFRAME_DESK_RADIUS, MAINFRAME_DESK_HEIGHT)
	_add_cylinder_blocker(_world_root, "MainframeCoreBlock", Vector3(0.0, MAINFRAME_CORE_HEIGHT * 0.5, 0.0), MAINFRAME_CORE_RADIUS, MAINFRAME_CORE_HEIGHT)
	# Preferred visual: art pack GLB `hub_round_computer` (~5.0 m tower; loaded dynamically so a
	# missing / not-yet-imported asset falls back to the primitive old-mainframe tower below).
	var art := _add_art(_world_root, "hub_round_computer", Vector3.ZERO, 0.0, 1.0, "Mainframe")
	if art != null:
		# Per-instance emissive overrides keep the imported model dim / old-CRT (shared import untouched).
		# The per-instance materials registered with _add_mf_mat get a very gentle deterministic
		# shimmer (existing nodes only; no new lights/labels) so the old mainframe reads as alive.
		var mf_screen := _make_mat(Color(0.03, 0.10, 0.08), 0.35, 0.0, Color(0.30, 0.64, 0.48), 0.8)
		_replace_model_mat(art, "Screen", mf_screen)
		_add_mf_mat(mf_screen, 0.8, 0.08, 1.25, 0.0)
		var mf_teal := _make_mat(Color(0.03, 0.10, 0.08), 0.4, 0.0, Color(0.30, 0.58, 0.46), 0.5)
		_replace_model_mat(art, "E_Teal", mf_teal)
		_add_mf_mat(mf_teal, 0.5, 0.10, 0.9, 0.6)
		var mf_cyan := _make_mat(Color(0.03, 0.10, 0.08), 0.4, 0.0, Color(0.30, 0.58, 0.46), 0.5)
		_replace_model_mat(art, "E_Cyan", mf_cyan)
		_add_mf_mat(mf_cyan, 0.5, 0.10, 0.8, 2.1)
		var mf_warm := _make_mat(Color(0.16, 0.10, 0.03), 0.4, 0.0, Color(0.94, 0.66, 0.36), 0.55)
		_replace_model_mat(art, "E_Warm", mf_warm)
		_add_mf_mat(mf_warm, 0.55, 0.07, 0.7, 1.3)
		var mf_amber := _make_mat(Color(0.16, 0.10, 0.03), 0.4, 0.0, ACCENT_AMBER, 0.55)
		_replace_model_mat(art, "E_Amber", mf_amber)
		_add_mf_mat(mf_amber, 0.55, 0.08, 1.6, 0.2)
		var mf_green := _make_mat(Color(0.05, 0.16, 0.06), 0.4, 0.0, Color(0.42, 0.78, 0.38), 0.5)
		_replace_model_mat(art, "E_Green", mf_green)
		_add_mf_mat(mf_green, 0.5, 0.14, 1.9, 0.9)
		var mf_red := _make_mat(Color(0.14, 0.03, 0.02), 0.4, 0.0, Color(0.80, 0.16, 0.10), 0.38)
		_replace_model_mat(art, "E_Red", mf_red)
		_add_mf_mat(mf_red, 0.38, 0.16, 1.4, 2.4)
		_replace_model_mat(art, "E_White", _mats["lens_dead"])
		_collect_mainframe_reels(art)
	else:
		_build_primitive_mainframe()
	# Old industrial ceiling junction (riveted plenum housing + collar flanges + four diagonal
	# cable-tray arms + plaques) bridging the ~5.0 m model top to the 5.6 m ceiling slab, so the
	# tower visibly meets the roof from every spawn side.
	_build_mainframe_ceiling_cap()
	# Subtle practicals so the tall spire, cable drops and CRT ring read in the dark without
	# brightening the hall: two low ceiling spot pools outside the tower footprint, four small old
	# work-lamps on the desk ring (warm amber / CRT-teal) and two dim upper spire bulkhead washes.
	var mf_pool_a := _add_spot_pool(_world_root, Vector3(3.7, 5.15, 2.3), Vector3(2.0, 1.0, 1.25), Color(0.86, 0.74, 0.52), 1.3, 8.0, 42.0, "MainframePoolA")
	_register_flicker(mf_pool_a, 1.3, 0.08, 931)
	_add_pool_fixture(Vector3(3.7, HALL_HEIGHT, 2.3), Color(0.86, 0.74, 0.52))
	var mf_pool_b := _add_spot_pool(_world_root, Vector3(-3.7, 5.15, -2.3), Vector3(-2.0, 1.0, -1.25), Color(0.48, 0.68, 0.62), 1.2, 8.0, 42.0, "MainframePoolB")
	_register_flicker(mf_pool_b, 1.2, 0.08, 932)
	_add_pool_fixture(Vector3(-3.7, HALL_HEIGHT, -2.3), Color(0.48, 0.68, 0.62))
	var lamp_angles: Array = [0.0, PI * 0.5, PI, PI * 1.5]
	for li in 4:
		var la: float = float(lamp_angles[li])
		var ldir := Vector3(cos(la), 0.0, sin(la))
		var lpos: Vector3 = ldir * 2.2
		var warm_l: bool = li % 2 == 0
		var lcol: Color = Color(0.94, 0.66, 0.36) if warm_l else Color(0.36, 0.64, 0.54)
		var lens_mat: Material = _mats["led_amber"] if warm_l else _mats["led_green"]
		_add_box_mesh(_world_root, Vector3(0.06, 0.34, 0.06), Vector3(lpos.x, 1.28, lpos.z), _mats["steel_dark"], "DeskLampPost")
		_add_box_mesh(_world_root, Vector3(0.2, 0.1, 0.2), Vector3(lpos.x, 1.49, lpos.z), _mats["steel_rust"], "DeskLampHead")
		_add_box_mesh(_world_root, Vector3(0.13, 0.05, 0.13), Vector3(lpos.x, 1.43, lpos.z), lens_mat, "DeskLampLens")
		var l_en: float = 0.52 if warm_l else 0.44
		var ll := _add_light(_world_root, Vector3(lpos.x, 1.58, lpos.z), lcol, l_en, 5.4 if warm_l else 5.0, "MainframeLamp", 1.7)
		_register_flicker(ll, l_en, 0.2 + 0.05 * float(li), 911 + li)
	# Two small bulkhead lamps on the spire (warm low, cool-teal high) wash the upper column/cables.
	var spire_lamps: Array = [[0.85, 3.35, 0.5, true, 921], [-1.85, 3.95, -1.15, false, 922]]
	for sl_v in spire_lamps:
		var sl: Array = sl_v
		var slp := Vector3(float(sl[0]), float(sl[1]), float(sl[2]))
		var sl_warm: bool = bool(sl[3])
		var sl_ang: float = atan2(slp.z, slp.x)
		var sl_dir := Vector3(cos(sl_ang), 0.0, sin(sl_ang))
		var sl_col: Color = Color(0.94, 0.68, 0.38) if sl_warm else Color(0.38, 0.64, 0.54)
		var sl_en: float = 0.6 if sl_warm else 0.5
		_add_box_mesh(_world_root, Vector3(0.16, 0.12, 0.06), sl_dir * 0.52 + Vector3(0.0, slp.y, 0.0), _mats["steel_rust"], "SpireBulkheadLamp", Vector3(0.0, PI * 0.5 - sl_ang, 0.0))
		_add_box_mesh(_world_root, Vector3(0.09, 0.05, 0.03), sl_dir * 0.555 + Vector3(0.0, slp.y, 0.0), _mats["led_amber"] if sl_warm else _mats["led_green"], "SpireBulkheadLens", Vector3(0.0, PI * 0.5 - sl_ang, 0.0))
		var sll := _add_light(_world_root, slp, sl_col, sl_en, 6.2 if sl_warm else 5.8, "MainframeSpireWash", 1.65)
		_register_flicker(sll, sl_en, 0.2 if sl_warm else 0.24, int(sl[4]))


## Shared ceiling junction for the central mainframe (visual only, no collision): an old steel
## plenum housing bridging the ~5.0 m model top to the 5.6 m ceiling slab, with lower/upper collar
## flanges, four diagonal cable-tray arms and four small enamel plaques ("COMMAND MAINFRAME /
## STAGING CORE") readable from every spawn side.
func _build_mainframe_ceiling_cap() -> void:
	var root := Node3D.new()
	root.name = "MainframeCeilingJunction"
	_world_root.add_child(root)
	var top_y: float = HALL_HEIGHT
	# Sits directly on the ~5.0 m tower top (GLB CeilingJunction flange or fallback spire flange):
	# 5.0..5.6 m plenum extension reaching the actual 5.6 m hub ceiling slab.
	var housing_bottom: float = MAINFRAME_MODEL_HEIGHT + 0.03
	var housing_h: float = maxf(0.4, top_y - housing_bottom - 0.05)
	var housing_cy: float = housing_bottom + housing_h * 0.5
	# Square riveted plenum housing (flat cardinal faces carry the plaques).
	_add_box_mesh(root, Vector3(1.56, housing_h, 1.56), Vector3(0.0, housing_cy, 0.0), _mats["steel_dark"], "CeilingJunctionBox")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box_mesh(root, Vector3(0.12, housing_h + 0.04, 0.12), Vector3(sx * 0.74, housing_cy, sz * 0.74), _mats["steel_rust"], "CeilingJunctionCorner")
		_add_box_mesh(root, Vector3(1.6, 0.07, 0.05), Vector3(0.0, housing_cy - 0.2, sx * 0.79), _mats["steel_rust"], "CeilingJunctionBand")
		_add_box_mesh(root, Vector3(0.05, 0.07, 1.6), Vector3(sx * 0.79, housing_cy - 0.2, 0.0), _mats["steel_rust"], "CeilingJunctionBand")
	# Lower clamping collar sitting on the 5.0 m tower top + upper ceiling plate & ring so the top
	# meets the ceiling slab cleanly (flange top penetrates the slab slightly, no gap / z-fight).
	_add_mesh(root, _cyl_mesh(0.98, 0.08, 28), Vector3(0.0, MAINFRAME_MODEL_HEIGHT + 0.04, 0.0), _mats["steel_rust"], "CeilingCollar")
	_add_mesh(root, _torus_mesh(0.92, 1.06), Vector3(0.0, MAINFRAME_MODEL_HEIGHT + 0.01, 0.0), _mats["steel_dark"], "CeilingCollarRing")
	_add_mesh(root, _cyl_mesh(1.55, 0.14, 32), Vector3(0.0, top_y - 0.05, 0.0), _mats["steel_rust"], "CeilingFlangePlate")
	_add_mesh(root, _torus_mesh(1.42, 1.6), Vector3(0.0, top_y - 0.14, 0.0), _mats["steel_dark"], "CeilingFlangeRing")
	# Four diagonal cable-tray arms from the junction toward the ceiling outside the tower footprint.
	for di in 4:
		var da: float = PI * 0.25 + float(di) * PI * 0.5
		var ddir := Vector3(cos(da), 0.0, sin(da))
		var dyaw: float = PI * 0.5 - da
		var dtan := Vector3(-sin(da), 0.0, cos(da))
		var arm_mid: Vector3 = ddir * 1.78 + Vector3(0.0, top_y - 0.2, 0.0)
		_add_box_mesh(root, Vector3(0.42, 0.09, 1.75), arm_mid, _mats["steel_dark"], "CableTrayArm", Vector3(0.0, dyaw, 0.0))
		_add_box_mesh(root, Vector3(0.05, 0.11, 1.75), arm_mid + dtan * 0.2 + Vector3(0.0, 0.06, 0.0), _mats["steel_rust"], "CableTrayRail", Vector3(0.0, dyaw, 0.0))
		_add_box_mesh(root, Vector3(0.05, 0.11, 1.75), arm_mid - dtan * 0.2 + Vector3(0.0, 0.06, 0.0), _mats["steel_rust"], "CableTrayRail", Vector3(0.0, dyaw, 0.0))
		for cab in [-0.11, 0.0, 0.12]:
			_add_box_mesh(root, Vector3(0.06, 0.06, 1.62), arm_mid + dtan * float(cab) + Vector3(0.0, 0.07, 0.0), _mats["rubber"] if cab != 0.0 else _mats["copper"], "CableTrayCable", Vector3(0.0, dyaw, 0.0))
		_add_box_mesh(root, Vector3(0.08, 0.3, 0.08), ddir * 1.0 + Vector3(0.0, top_y - 0.4, 0.0), _mats["steel_dark"], "CableTrayBracket", Vector3(0.0, dyaw, 0.0))
	# Four small enamel plaques on the cardinal faces of the housing (old terminal stencil style).
	var plaque_faces: Array = [
		[Vector3(0.0, housing_cy, 0.81), 0.0],
		[Vector3(0.0, housing_cy, -0.81), PI],
		[Vector3(0.81, housing_cy, 0.0), PI * 0.5],
		[Vector3(-0.81, housing_cy, 0.0), -PI * 0.5],
	]
	for pf_v in plaque_faces:
		var pf: Array = pf_v
		var ppos: Vector3 = pf[0]
		var prot: float = float(pf[1])
		var pout := Vector3(sin(prot), 0.0, cos(prot))
		_add_box_mesh(root, Vector3(1.34, 0.42, 0.04), ppos, _mats["steel_rust"], "CeilingJunctionPlaque", Vector3(0.0, prot, 0.0))
		_add_label(root, "COMMAND MAINFRAME\nSTAGING CORE", ppos + pout * 0.03, prot, 30, 0.0036, Color(0.78, 0.68, 0.46, 0.96), 10, "MainframeLabel")


## One heavy cable trunk for the primitive mainframe: from the spire junction down the spire,
## along the core, across the desk top, down the outer cabinet face and onto the floor trunk.
func _add_mainframe_cable_run(root: Node3D, ang: float) -> void:
	var dirv := Vector3(cos(ang), 0.0, sin(ang))
	var tanv := Vector3(-sin(ang), 0.0, cos(ang))
	var yaw: float = PI * 0.5 - ang
	# Spire drop: junction → upper drum (hugs the spire).
	_add_box_mesh(root, Vector3(0.1, 2.25, 0.08), dirv * 0.56 + Vector3(0.0, 3.575, 0.0), _mats["rubber"], "TowerCable", Vector3(0.0, yaw, 0.0))
	_add_box_mesh(root, Vector3(0.05, 2.25, 0.05), dirv * 0.63 + tanv * 0.08 + Vector3(0.0, 3.575, 0.0), _mats["copper"], "TowerCable", Vector3(0.0, yaw, 0.0))
	# Core column drop: upper drum → base drum.
	_add_box_mesh(root, Vector3(0.11, 1.45, 0.08), dirv * 1.01 + Vector3(0.0, 1.105, 0.0), _mats["rubber"], "TowerCable", Vector3(0.0, yaw, 0.0))
	_add_box_mesh(root, Vector3(0.05, 1.45, 0.05), dirv * 1.08 + tanv * 0.08 + Vector3(0.0, 1.105, 0.0), _mats["copper"], "TowerCable", Vector3(0.0, yaw, 0.0))
	# Sloped connector: upper drum side → column bundle top.
	_add_box_mesh(root, Vector3(0.1, 0.06, 0.5), dirv * 0.82 + Vector3(0.0, 1.84, 0.0), _mats["rubber"], "TowerCableElbow", Vector3(0.55, yaw, 0.0))
	# Sloped connector: base drum top → desk top cable run.
	_add_box_mesh(root, Vector3(0.11, 0.07, 1.04), dirv * 1.46 + Vector3(0.0, 0.76, 0.0), _mats["rubber"], "TowerCableSlope", Vector3(-0.87, yaw, 0.0))
	_add_box_mesh(root, Vector3(0.05, 0.05, 1.04), dirv * 1.46 + tanv * 0.09 + Vector3(0.0, 0.76, 0.0), _mats["copper"], "TowerCableSlope", Vector3(-0.87, yaw, 0.0))
	# Across the desk top (old rubber cable bed, bolted with two rusted cleats).
	_add_box_mesh(root, Vector3(0.13, 0.07, 0.76), dirv * 2.06 + Vector3(0.0, 1.16, 0.0), _mats["rubber"], "DeskCableRun", Vector3(0.0, yaw, 0.0))
	_add_box_mesh(root, Vector3(0.06, 0.09, 0.1), dirv * 1.86 + Vector3(0.0, 1.16, 0.0), _mats["steel_rust"], "DeskCableCleat", Vector3(0.0, yaw, 0.0))
	_add_box_mesh(root, Vector3(0.06, 0.09, 0.1), dirv * 2.28 + Vector3(0.0, 1.16, 0.0), _mats["steel_rust"], "DeskCableCleat", Vector3(0.0, yaw, 0.0))
	# Down the outer cabinet face to the floor cable trunk.
	_add_box_mesh(root, Vector3(0.13, 0.06, 1.16), dirv * 2.64 + Vector3(0.0, 0.6, 0.0), _mats["rubber"], "DeskCableDrop", Vector3(1.17, yaw, 0.0))
	_add_box_mesh(root, Vector3(0.05, 0.05, 1.16), dirv * 2.64 + tanv * 0.1 + Vector3(0.0, 0.6, 0.0), _mats["copper"], "DeskCableDrop", Vector3(1.17, yaw, 0.0))
	# Floor entry boot where the drop meets the radial floor trunk cover.
	_add_box_mesh(root, Vector3(0.34, 0.09, 0.3), dirv * 2.86 + Vector3(0.0, 0.11, 0.0), _mats["steel_rust"], "CableBoot", Vector3(0.0, yaw, 0.0))


## Primitive circular old-mainframe tower (fallback when `hub_round_computer.glb` is absent):
## round riveted desk ring, four amber/teal CRT terminals, stepped core with tape reels, gauges
## and indicator LEDs, then a tall spire with junction box and heavy cable trunks running down to
## the floor (~5.0 m model top, meeting the shared ceiling junction at the 5.6 m roof).
func _build_primitive_mainframe() -> void:
	var root := Node3D.new()
	root.name = "MainframeFallback"
	_world_root.add_child(root)
	# Round steel plinth + worn concrete pad under the ring.
	_add_mesh(root, _cyl_mesh(2.72, 0.08, 36), Vector3(0.0, 0.04, 0.0), _mats["steel_dark"], "MainframePlinth")
	_add_mesh(root, _cyl_mesh(2.52, 0.03, 36), Vector3(0.0, 0.095, 0.0), _mats["concrete"], "MainframePad")
	# Desk ring: 16 old steel cabinet segments (two lower "open bay" panels expose cabling).
	var seg_count := 16
	for i in seg_count:
		var ang: float = float(i) * TAU / float(seg_count)
		var dirv := Vector3(cos(ang), 0.0, sin(ang))
		var yaw: float = PI * 0.5 - ang
		var open_bay: bool = i == 5 or i == 12
		var seg_h: float = 0.52 if open_bay else 0.98
		var seg_mat: Material = _mats["steel_rust"] if i % 3 == 0 else (_mats["steel"] if i % 3 == 1 else _mats["steel_dark"])
		_add_box_mesh(root, Vector3(0.76, seg_h, 0.62), dirv * 2.04 + Vector3(0.0, 0.08 + seg_h * 0.5, 0.0), seg_mat, "DeskSeg", Vector3(0.0, yaw, 0.0))
		if open_bay:
			_add_box_mesh(root, Vector3(0.66, 0.05, 0.5), dirv * 2.02 + Vector3(0.0, 0.66, 0.0), _mats["steel"], "DeskShelf", Vector3(0.0, yaw, 0.0))
			_add_box_mesh(root, Vector3(0.16, 0.2, 0.34), dirv * 1.98 + Vector3(0.0, 0.42, 0.0), _mats["rubber"], "DeskCableBundle", Vector3(0.0, yaw, 0.0))
		else:
			_add_box_mesh(root, Vector3(0.8, 0.06, 0.72), dirv * 2.06 + Vector3(0.0, 1.09, 0.0), _mats["steel"], "DeskTop", Vector3(0.0, yaw, 0.0))
			_add_box_mesh(root, Vector3(0.56, 0.34, 0.03), dirv * 2.36 + Vector3(0.0, 0.52, 0.0), _mats["steel_dark"], "DeskPanel", Vector3(0.0, yaw, 0.0))
	_add_mesh(root, _torus_mesh(2.5, 2.58), Vector3(0.0, 0.11, 0.0), _mats["steel_rust"], "DeskKickRail")
	# Four old CRT terminals on the desk ring (amber / teal phosphor faces, outward-facing).
	for ti in 4:
		var ta: float = PI * 0.25 + float(ti) * PI * 0.5
		var crt_mat: Material = _mats["crt_amber"] if ti % 2 == 0 else _mats["crt_teal"]
		_add_mainframe_terminal(root, ta, crt_mat)
	# Central core: stepped drums + vertical ribs + banding.
	_add_mesh(root, _cyl_mesh(1.15, 0.36, 28), Vector3(0.0, 0.18, 0.0), _mats["steel_dark"], "CoreBaseDrum")
	_add_mesh(root, _cyl_mesh(0.96, 1.5, 28), Vector3(0.0, 1.08, 0.0), _mats["steel"], "CoreColumn")
	for bi in 3:
		_add_mesh(root, _cyl_mesh(1.0, 0.06, 28), Vector3(0.0, 0.62 + float(bi) * 0.5, 0.0), _mats["steel_rust"], "CoreBand")
	for ri in 8:
		var bang: float = float(ri) * TAU / 8.0 + 0.2
		var bdir := Vector3(cos(bang), 0.0, sin(bang))
		_add_box_mesh(root, Vector3(0.1, 1.44, 0.06), bdir * 0.97 + Vector3(0.0, 1.08, 0.0), _mats["steel_rust"], "CoreRib", Vector3(0.0, PI * 0.5 - bang, 0.0))
	# Upper recirculation drum → stepped transition collar → tall spire up to the ceiling junction.
	_add_mesh(root, _cyl_mesh(0.64, 0.55, 24), Vector3(0.0, 2.1, 0.0), _mats["steel_rust"], "CoreUpperDrum")
	_add_mesh(root, _cyl_mesh(0.72, 0.1, 24), Vector3(0.0, 2.4, 0.0), _mats["steel_rust"], "CoreUpperFlange")
	_add_mesh(root, _cyl_mesh(0.5, 0.34, 22), Vector3(0.0, 2.62, 0.0), _mats["steel_dark"], "SpireCollar")
	_add_mesh(root, _torus_mesh(0.46, 0.55), Vector3(0.0, 2.78, 0.0), _mats["steel_rust"], "SpireCollarRing")
	_add_mesh(root, _cyl_mesh(0.42, MAINFRAME_MODEL_HEIGHT - 2.78 - 0.28, 22), Vector3(0.0, (2.78 + MAINFRAME_MODEL_HEIGHT - 0.28) * 0.5, 0.0), _mats["steel"], "SpireColumn")
	for sb in 3:
		_add_mesh(root, _torus_mesh(0.42, 0.5), Vector3(0.0, 3.25 + float(sb) * 0.62, 0.0), _mats["steel_rust"], "SpireBand")
	for sr in 3:
		var sra: float = float(sr) * TAU / 3.0 + 0.25
		var srdir := Vector3(cos(sra), 0.0, sin(sra))
		_add_box_mesh(root, Vector3(0.07, 2.0, 0.05), srdir * 0.44 + Vector3(0.0, 3.82, 0.0), _mats["steel_rust"], "SpireRib", Vector3(0.0, PI * 0.5 - sra, 0.0))
	# Top junction box + flange (the shared ceiling junction cap sits above from ~4.94 m).
	_add_box_mesh(root, Vector3(1.05, 0.32, 1.05), Vector3(0.0, MAINFRAME_MODEL_HEIGHT - 0.18, 0.0), _mats["steel_dark"], "SpireJunctionBox")
	_add_mesh(root, _cyl_mesh(0.6, 0.1, 22), Vector3(0.0, MAINFRAME_MODEL_HEIGHT - 0.02, 0.0), _mats["steel_rust"], "SpireJunctionFlange")
	# Spire cable bundles (copper + rubber) running down from the junction toward the upper drum.
	for sc in 4:
		var sca: float = 0.55 + float(sc) * PI * 0.5
		var scdir := Vector3(cos(sca), 0.0, sin(sca))
		_add_box_mesh(root, Vector3(0.08, 2.2, 0.07), scdir * 0.5 + Vector3(0.0, 3.74, 0.0), _mats["rubber"] if sc % 2 == 0 else _mats["copper"], "SpireCable", Vector3(0.0, PI * 0.5 - sca, 0.0))
		_add_box_mesh(root, Vector3(0.07, 0.75, 0.06), scdir * 0.74 + Vector3(0.0, 2.28, 0.0), _mats["rubber"], "SpireCableDrop", Vector3(0.0, PI * 0.5 - sca, 0.0))
	# Heavy cable trunks running down the tower and desk ring onto the floor (aligned with the
	# radial floor cable trunk covers at the same angles).
	for ta in [0.3927, 1.9635, 3.5343, 5.1051]:
		_add_mainframe_cable_run(root, float(ta))
	# Tape-drive reels: four old open spools on the core drum (axis pointing radially out).
	for ki in 4:
		var kang: float = float(ki) * TAU / 4.0 + PI * 0.5
		var kdir := Vector3(cos(kang), 0.0, sin(kang))
		var kyaw: float = PI * 0.5 - kang
		_add_mesh(root, _cyl_mesh(0.23, 0.05, 16), kdir * 1.0 + Vector3(0.0, 1.42, 0.0), _mats["steel"], "TapeReel", Vector3(PI * 0.5, kyaw, 0.0))
		_add_mesh(root, _cyl_mesh(0.08, 0.07, 12), kdir * 1.03 + Vector3(0.0, 1.42, 0.0), _mats["rubber"], "TapeReelHub", Vector3(PI * 0.5, kyaw, 0.0))
		_add_box_mesh(root, Vector3(0.5, 0.56, 0.06), kdir * 0.95 + Vector3(0.0, 1.42, 0.0), _mats["steel_dark"], "TapeDriveBacking", Vector3(0.0, kyaw, 0.0))
	# Analog gauges + tiny indicator LEDs around the upper core band.
	for gi in 8:
		var gang: float = float(gi) * TAU / 8.0 + 0.45
		var gdir := Vector3(cos(gang), 0.0, sin(gang))
		var gyaw: float = PI * 0.5 - gang
		_add_mesh(root, _cyl_mesh(0.085, 0.035, 14), gdir * 0.94 + Vector3(0.0, 1.86, 0.0), _mats["steel"], "GaugeBezel", Vector3(PI * 0.5, gyaw, 0.0))
		_add_mesh(root, _cyl_mesh(0.062, 0.045, 14), gdir * 0.945 + Vector3(0.0, 1.86, 0.0), _mats["gauge_face"], "GaugeFace", Vector3(PI * 0.5, gyaw, 0.0))
		if gi % 2 == 0:
			_add_box_mesh(root, Vector3(0.035, 0.05, 0.03), gdir * 0.93 + Vector3(0.0, 1.62, 0.0), _mats["led_amber"] if gi % 4 == 0 else _mats["led_green"], "CoreLed", Vector3(0.0, gyaw, 0.0))
	# Vertical conduit bundle down the core.
	for ci in 3:
		var cang: float = 0.95 + float(ci) * 0.16
		var cdir := Vector3(cos(cang), 0.0, sin(cang))
		_add_box_mesh(root, Vector3(0.07, 1.55, 0.07), cdir * 0.99 + Vector3(0.0, 1.05, 0.0), _mats["rubber"] if ci == 1 else _mats["copper"], "CoreCable", Vector3(0.0, PI * 0.5 - cang, 0.0))
	# Weathered vent covers on the base drum.
	for wi in 6:
		var wang: float = float(wi) * TAU / 6.0 + 0.15
		var wdir := Vector3(cos(wang), 0.0, sin(wang))
		_add_box_mesh(root, Vector3(0.34, 0.18, 0.05), wdir * 1.12 + Vector3(0.0, 0.24, 0.0), _mats["steel_rust"] if wi % 2 == 0 else _mats["steel"], "BaseVent", Vector3(0.0, PI * 0.5 - wang, 0.0))


## Old desk CRT terminal for the primitive mainframe: steel case, recessed phosphor screen on the
## outward (+Z local) face, hood, chunky key slab, knobs, power LED and a short cable boot.
func _add_mainframe_terminal(root: Node3D, ang: float, crt_mat: Material) -> void:
	var node := Node3D.new()
	node.name = "MainframeTerminal_%03d" % _next_seq()
	var dirv := Vector3(cos(ang), 0.0, sin(ang))
	node.position = dirv * 2.02 + Vector3(0.0, 1.12, 0.0)
	node.rotation.y = PI * 0.5 - ang
	root.add_child(node)
	_add_box_mesh(node, Vector3(0.6, 0.06, 0.42), Vector3(0.0, 0.02, 0.16), _mats["steel_dark"], "CrtKeyboard", Vector3(0.16, 0.0, 0.0))
	_add_box_mesh(node, Vector3(0.46, 0.03, 0.2), Vector3(0.0, 0.06, 0.2), _mats["steel"], "CrtKeys", Vector3(0.16, 0.0, 0.0))
	var housing := Node3D.new()
	housing.name = "CrtHousing"
	housing.position = Vector3(0.0, 0.22, -0.06)
	housing.rotation.x = 0.14
	node.add_child(housing)
	_add_box_mesh(housing, Vector3(0.52, 0.42, 0.4), Vector3(0.0, 0.0, 0.0), _mats["steel_dark"], "CrtCase")
	_add_box_mesh(housing, Vector3(0.46, 0.36, 0.06), Vector3(0.0, 0.0, 0.2), _mats["steel_rust"], "CrtBezel")
	_add_box_mesh(housing, Vector3(0.36, 0.26, 0.03), Vector3(0.0, 0.01, 0.235), crt_mat, "CrtScreen")
	_add_box_mesh(housing, Vector3(0.54, 0.05, 0.46), Vector3(0.0, 0.235, 0.0), _mats["steel"], "CrtHood")
	_add_box_mesh(housing, Vector3(0.1, 0.04, 0.03), Vector3(-0.16, -0.015, 0.225), _mats["led_green"], "CrtPowerLed")
	_add_mesh(housing, _cyl_mesh(0.028, 0.04, 10), Vector3(0.17, -0.06, 0.225), _mats["rubber"], "CrtKnob", Vector3(PI * 0.5, 0.0, 0.0))
	_add_mesh(housing, _cyl_mesh(0.028, 0.04, 10), Vector3(0.25, -0.06, 0.225), _mats["rubber"], "CrtKnob", Vector3(PI * 0.5, 0.0, 0.0))
	_add_box_mesh(node, Vector3(0.08, 0.3, 0.06), Vector3(-0.12, 0.05, -0.26), _mats["rubber"], "CrtCable", Vector3(0.3, 0.0, 0.0))


func _build_floor_markings() -> void:
	var hazard: Material = _mats["hazard"]
	var paint_amber: Material = _mats["paint_amber"]
	var paint_teal: Material = _mats["paint_teal"]
	# Worn painted hazard arcs around the mainframe base (non-emissive faded paint; missing
	# segments read as scuffs/wear). Replaces the old glowing ring circles.
	var arc_r := 3.35
	var arc_segs := 20
	for i in arc_segs:
		if i == 3 or i == 4 or i == 11 or i == 17 or i == 18:
			continue
		var ang: float = float(i) * TAU / float(arc_segs)
		var dirv := Vector3(cos(ang), 0.0, sin(ang))
		var seg_len: float = TAU * arc_r / float(arc_segs) * 0.92
		_add_box_mesh(_world_root, Vector3(seg_len, 0.008, 0.16), dirv * arc_r + Vector3(0.0, 0.012, 0.0), hazard, "PaintHazardArc", Vector3(0.0, PI * 0.5 - ang, 0.0))
	# Second, thinner ring of worn teal-grey paint with larger gaps (old floor lane marking).
	var arc_r2 := 4.55
	var arc_segs2 := 18
	for i2 in arc_segs2:
		if i2 == 2 or i2 == 7 or i2 == 8 or i2 == 13 or i2 == 14:
			continue
		var ang2: float = float(i2) * TAU / float(arc_segs2) + 0.08
		var dirv2 := Vector3(cos(ang2), 0.0, sin(ang2))
		var seg_len2: float = TAU * arc_r2 / float(arc_segs2) * 0.9
		_add_box_mesh(_world_root, Vector3(seg_len2, 0.008, 0.1), dirv2 * arc_r2 + Vector3(0.0, 0.011, 0.0), paint_teal, "PaintTealArc", Vector3(0.0, PI * 0.5 - ang2, 0.0))
	# Faded ochre painted lane from the mainframe ring toward the descent lift (old floor paint).
	_add_box_mesh(_world_root, Vector3(0.14, 0.01, 3.2), Vector3(0.0, 0.011, -5.95), paint_amber, "PaintLaneLift")
	for tz in [-4.95, -5.95, -6.95]:
		_add_box_mesh(_world_root, Vector3(0.55, 0.01, 0.09), Vector3(0.0, 0.011, float(tz)), paint_amber, "PaintLaneTick")
	# Faded hazard threshold in front of the lift arch.
	_add_box(_world_root, "LiftHazard", Vector3(0, 0.016, -10.05), Vector3(3.4, 0.026, 0.5), hazard, false)
	# Worn painted bay marks leading to the side terminal banks (paint, no emission).
	for sx in [-1.0, 1.0]:
		_add_box(_world_root, "PaintBayMark", Vector3(sx * 6.3, 0.012, -5.2 if sx > 0.0 else 5.2), Vector3(2.2, 0.012, 0.12), paint_teal, false)
		_add_box(_world_root, "PaintBayMark2", Vector3(sx * 6.3, 0.012, 5.2 if sx > 0.0 else -5.2), Vector3(2.2, 0.012, 0.12), paint_teal, false)
	# Cable trunk covers running radially from the mainframe plinth to the walk ring (flat, no
	# collision): old steel trunking with rusted cleats and a rubber cable bed on top.
	for ta in [0.3927, 1.9635, 3.5343, 5.1051]:
		var tang: float = float(ta)
		var tdir := Vector3(cos(tang), 0.0, sin(tang))
		var tyaw: float = PI * 0.5 - tang
		_add_box_mesh(_world_root, Vector3(0.26, 0.055, 1.75), tdir * 3.72 + Vector3(0.0, 0.03, 0.0), _mats["steel_dark"], "CableTrunk", Vector3(0.0, tyaw, 0.0))
		_add_box_mesh(_world_root, Vector3(0.09, 0.03, 1.68), tdir * 3.72 + Vector3(0.0, 0.07, 0.0), _mats["rubber"], "CableTrunkBed", Vector3(0.0, tyaw, 0.0))
		for tr in [2.95, 3.72, 4.48]:
			_add_box_mesh(_world_root, Vector3(0.32, 0.03, 0.07), tdir * float(tr) + Vector3(0.0, 0.077, 0.0), _mats["steel_rust"], "CableTrunkCleat", Vector3(0.0, tyaw, 0.0))
	# Loose old steel floor plates set around the ring (uneven, scuffed, non-colliding).
	var plates: Array = [[1.178, 0.2, "steel_rust"], [2.749, -0.15, "steel_dark"], [4.32, 0.28, "steel_rust"], [5.59, -0.22, "steel_dark"]]
	for pv in plates:
		var pa: float = float(pv[0])
		var pdir := Vector3(cos(pa), 0.0, sin(pa))
		_add_box_mesh(_world_root, Vector3(0.95, 0.02, 0.62), pdir * 4.28 + Vector3(0.0, 0.012, 0.0), _mats[str(pv[2])], "FloorPlate", Vector3(0.0, PI * 0.5 - pa + float(pv[1]), 0.0))
	# Oil / water puddles on the wet floor.
	for puv in [Vector3(-6.4, 0.012, 2.2), Vector3(5.8, 0.012, -2.6), Vector3(-2.4, 0.012, 8.6), Vector3(8.2, 0.012, 6.8), Vector3(-9.2, 0.012, -8.2), Vector3(2.8, 0.012, -7.4), Vector3(3.6, 0.012, -3.0), Vector3(-3.9, 0.012, 3.1)]:
		var pp: Vector3 = puv
		var pm := CylinderMesh.new()
		pm.top_radius = 0.62
		pm.bottom_radius = 0.62
		pm.height = 0.012
		pm.radial_segments = 14
		var pmi := _add_mesh(_world_root, pm, pp, _mats["puddle"], "Puddle")
		if pp.x > -4.5 and pp.x < 4.5:
			pmi.scale = Vector3(0.78, 1.0, 0.72)
	# Scattered moss clumps at wall bases / column feet + around the mainframe plinth.
	for mv in [Vector3(-14.2, 0.0, -11.2), Vector3(-14.25, 0.0, 11.3), Vector3(14.2, 0.0, 11.2), Vector3(14.25, 0.0, -11.25), Vector3(-14.4, 0.0, 0.9), Vector3(14.4, 0.0, -0.8), Vector3(-1.2, 0.0, -11.5), Vector3(11.6, 0.0, 11.5)]:
		var mp: Vector3 = mv
		var sm := SphereMesh.new()
		sm.radius = 0.34
		sm.height = 0.3
		sm.radial_segments = 10
		sm.rings = 5
		var mmi := _add_mesh(_world_root, sm, Vector3(mp.x, 0.09, mp.z), _mats["moss"], "Moss")
		mmi.scale = Vector3(1.0, 0.45, 1.0)
	for ma in [0.5, 1.75, 2.9, 4.05, 5.3]:
		var mdir := Vector3(cos(float(ma)), 0.0, sin(float(ma)))
		var sm2 := SphereMesh.new()
		sm2.radius = 0.26
		sm2.height = 0.24
		sm2.radial_segments = 10
		sm2.rings = 5
		var mmi2 := _add_mesh(_world_root, sm2, mdir * 2.78 + Vector3(0.0, 0.06, 0.0), _mats["moss"], "MossPlinth")
		mmi2.scale = Vector3(1.0, 0.42, 1.0)


# ---------------------------------------------------------------------------
# Descent lift lobby at the north wall (art pack arch + closed blast door)
# ---------------------------------------------------------------------------

func _build_lift_lobby() -> void:
	var z_wall: float = -HALL_HALF_Z
	var arch := _add_art(_world_root, "elevator_arch", Vector3(0, 0, z_wall + 0.62), PI, 1.06, "LiftArch")
	if arch != null:
		# Worn old lift indicator lamps: dim, dirty teal/amber/red (no bright ring); the terminal in
		# front of the arch carries the interaction.
		_replace_model_mat(arch, "E_Cyan", _make_mat(Color(0.04, 0.12, 0.11), 0.45, 0.0, Color(0.22, 0.52, 0.46), 0.42))
		_replace_model_mat(arch, "E_Amber", _make_mat(Color(0.16, 0.09, 0.03), 0.45, 0.0, Color(0.92, 0.56, 0.20), 0.36))
		_replace_model_mat(arch, "E_Red", _make_mat(Color(0.14, 0.03, 0.02), 0.45, 0.0, Color(0.80, 0.16, 0.10), 0.2))
		_collect_lift_arch_anim(arch)
		var door := _add_art(_world_root, "blast_door", Vector3(0, 1.42 * 0.8, z_wall + 0.5), PI, 0.8, "LiftDoor")
		if door != null:
			_replace_model_mat(door, "E_Red", _make_mat(Color(0.14, 0.03, 0.02), 0.45, 0.0, Color(0.80, 0.16, 0.10), 0.22))
	else:
		# Primitive fallback lift frame (faded painted door cheeks instead of glowing strips).
		_add_box(_world_root, "LiftFrameL", Vector3(-1.72, 1.7, z_wall + 0.16), Vector3(0.34, 3.4, 0.34), _mats["steel_rust"], false)
		_add_box(_world_root, "LiftFrameR", Vector3(1.72, 1.7, z_wall + 0.16), Vector3(0.34, 3.4, 0.34), _mats["steel_rust"], false)
		_add_box(_world_root, "LiftFrameTop", Vector3(0, 3.5, z_wall + 0.16), Vector3(3.8, 0.36, 0.36), _mats["steel_rust"], false)
		_add_box(_world_root, "LiftSlab", Vector3(0, 1.6, z_wall + 0.08), Vector3(3.0, 3.2, 0.14), _mats["steel_dark"], false)
		_add_box(_world_root, "LiftSeam", Vector3(0, 1.6, z_wall + 0.16), Vector3(0.06, 3.1, 0.04), _mats["steel"], false)
		_add_box(_world_root, "LiftPaintL", Vector3(-0.9, 1.55, z_wall + 0.17), Vector3(0.1, 2.7, 0.03), _mats["paint_amber"], false)
		_add_box(_world_root, "LiftPaintR", Vector3(0.9, 1.55, z_wall + 0.17), Vector3(0.1, 2.7, 0.03), _mats["paint_amber"], false)
	_add_label(_world_root, "DESCENT LIFT  ·  FLOOR 1+", Vector3(0, 4.08, z_wall + 0.06), 0.0, 54, 0.0068, Color(0.82, 0.68, 0.42, 1.0), 16, "LiftSign")


# ---------------------------------------------------------------------------
# Set dressing (art pack hub hero props + kit props; all off the main walking lanes)
# ---------------------------------------------------------------------------

func _build_set_dressing() -> void:
	# --- Signal dish in the north-west corner pool ---
	var dish := _add_art(_world_root, "hub_signal_dish", Vector3(-12.1, 0, -9.2), -0.55, 1.05, "SignalDish")
	if dish == null:
		_add_box(_world_root, "DishFallback", Vector3(-12.1, 0.8, -9.2), Vector3(1.6, 1.6, 1.6), _mats["steel_dark"], false)
	else:
		var rotor: Node = dish.find_child("Dish_Rotor", true, false)
		if rotor is Node3D:
			_dish_rotor = rotor as Node3D
			_dish_base = _dish_rotor.rotation
	_add_blocker(_world_root, "DishBlock", Vector3(-12.1, 0.85, -9.2), Vector3(1.9, 1.7, 1.8))

	# --- Command stations: hub_console_bank pair against the south wall ---
	for sx in [-1.0, 1.0]:
		var bank_pos := Vector3(sx * 8.7, 0.0, 10.85)
		var bank := _add_art(_world_root, "hub_console_bank", bank_pos, 0.0, 0.96, "CommandBank")
		if bank != null:
			_replace_model_mat(bank, "Screen", _mats["crt_teal"])
		else:
			_add_box(_world_root, "BankFallback", bank_pos + Vector3(0, 0.85, 0), Vector3(2.6, 1.7, 1.1), _mats["steel_dark"], false)
		_add_blocker(_world_root, "BankBlock", bank_pos + Vector3(0, 0.85, 0), Vector3(2.55, 1.7, 1.1))

	# --- Generator pair on the east wall (amber spill pool) ---
	var gen_i := 0
	for gz in [1.0, -2.6]:
		var gpos := Vector3(13.62, 0.0, gz)
		var gen := _add_art(_world_root, "hub_generator", gpos, -PI * 0.5, 1.0, "Generator")
		if gen == null:
			_add_box(_world_root, "GenFallback", gpos + Vector3(0, 0.83, 0), Vector3(1.3, 1.66, 2.0), _mats["steel_dark"], false)
		else:
			var fl: Node = gen.find_child("Generator_Flywheel_L", true, false)
			if fl is Node3D:
				var fln: Node3D = fl as Node3D
				_flywheels.append({"index": gen_i * 2, "node": fln, "base": fln.rotation, "angle": 0.0})
			var fr: Node = gen.find_child("Generator_Flywheel_R", true, false)
			if fr is Node3D:
				var frn: Node3D = fr as Node3D
				_flywheels.append({"index": gen_i * 2 + 1, "node": frn, "base": frn.rotation, "angle": 0.0})
		_add_blocker(_world_root, "GenBlock", gpos + Vector3(0, 0.83, 0), Vector3(1.3, 1.66, 2.05))
		gen_i += 1

	# --- Bunks along the east wall, south part ---
	for bz in [5.4, 7.6]:
		_add_art(_world_root, "bunk_bed", Vector3(14.4, 0.0, bz), PI * 0.5, 1.0, "Bunk")

	# --- Server racks beside the Host Console on the north wall ---
	for rx in [9.85, 11.05]:
		var rpos := Vector3(rx, 0.0, -11.36)
		var rack := _add_art(_world_root, "server_rack", rpos, PI, 1.0, "HubRack")
		if rack == null:
			_add_box(_world_root, "RackFallback", rpos + Vector3(0, 1.0, 0), Vector3(1.0, 2.0, 0.9), _mats["steel_dark"], false)
		_add_blocker(_world_root, "RackBlock", rpos + Vector3(0, 1.0, 0), Vector3(1.0, 2.0, 0.92))

	# --- Lockers along the west wall ---
	for lz in [1.9, 3.2]:
		var lpos := Vector3(-14.55, 0.0, lz)
		var locker := _add_art(_world_root, "locker_bank", lpos, -PI * 0.5, 1.0, "Locker")
		if locker == null:
			_add_box(_world_root, "LockerFallback", lpos + Vector3(0, 1.0, 0), Vector3(0.62, 2.0, 1.22), _mats["steel_dark"], false)
		_add_blocker(_world_root, "LockerBlock", lpos + Vector3(0, 1.0, 0), Vector3(0.62, 2.0, 1.22))

	# --- Crate stacks in the corners ---
	_crate_stack(Vector3(-13.5, 0.0, 10.0), [
		{"id": "crate_lab_b", "pos": Vector3(0.0, 0.0, 0.0), "rot": 0.14},
		{"id": "crate_lab_a", "pos": Vector3(0.05, 1.125, 0.03), "rot": -0.3},
		{"id": "crate_lab_a", "pos": Vector3(1.25, 0.0, -0.1), "rot": 0.28},
	], Vector3(2.4, 1.95, 1.3), Vector3(0.65, 0.975, 0.0))
	_crate_stack(Vector3(13.2, 0.0, 10.5), [
		{"id": "crate_lab_b", "pos": Vector3(0.0, 0.0, 0.0), "rot": -0.2},
		{"id": "crate_lab_c", "pos": Vector3(0.06, 1.125, 0.0), "rot": 0.45},
		{"id": "crate_lab_c", "pos": Vector3(-1.2, 0.0, -0.05), "rot": 0.2},
	], Vector3(1.7, 1.95, 1.3), Vector3(-0.1, 0.975, 0.0))
	_crate_stack(Vector3(13.6, 0.0, -9.6), [
		{"id": "crate_lab_c", "pos": Vector3(0.0, 0.0, 0.0), "rot": 0.35},
		{"id": "crate_lab_a", "pos": Vector3(-0.15, 0.0, 1.0), "rot": -0.2},
	], Vector3(1.3, 1.15, 2.1), Vector3(-0.1, 0.575, 0.45))
	_crate_stack(Vector3(-13.7, 0.0, 7.6), [
		{"id": "crate_lab_c", "pos": Vector3(0.0, 0.0, 0.0), "rot": -0.3},
	], Vector3(1.0, 1.1, 1.0), Vector3(0.0, 0.55, 0.0))

	# --- Hazard barrels near the lift lanes and corners ---
	for bp in [Vector3(-3.4, 0, -10.9), Vector3(4.4, 0, -10.85), Vector3(12.8, 0, -5.6), Vector3(-13.6, 0, -2.4)]:
		var bpos: Vector3 = bp
		_add_art(_world_root, "barrel_hazard", bpos, 0.0, 1.0, "Barrel")

	# --- Floor vents, pipe elbows, wall pipes, dead ceiling fixtures ---
	for vp in [Vector3(-6.4, 0.03, -9.4), Vector3(5.6, 0.03, 8.9), Vector3(-9.8, 0.03, 8.6)]:
		var vpos: Vector3 = vp
		_add_art_rot(_world_root, "vent_grate", vpos, Vector3(-PI * 0.5, 0.0, 0.0), 0.95, "FloorVent")
	_add_art(_world_root, "pipe_elbow", Vector3(-14.1, 0.0, -11.1), 0.0, 1.0, "PipeElbow")
	_add_art(_world_root, "pipe_elbow", Vector3(14.1, 0.0, 11.1), PI, 1.0, "PipeElbow")
	_add_art(_world_root, "wall_pipe_set", Vector3(-HALL_HALF_X + 0.03, 4.25, -9.4), -PI * 0.5, 1.45, "WallPipes")
	_add_art(_world_root, "wall_pipe_set", Vector3(-HALL_HALF_X + 0.03, 4.25, 9.4), -PI * 0.5, 1.45, "WallPipes")
	_add_art(_world_root, "wall_pipe_set", Vector3(HALL_HALF_X - 0.03, 4.25, -9.4), PI * 0.5, 1.45, "WallPipes")
	_add_art(_world_root, "wall_pipe_set", Vector3(HALL_HALF_X - 0.03, 4.25, 9.6), PI * 0.5, 1.45, "WallPipes")
	var dead_lens: StandardMaterial3D = _make_mat(Color(0.055, 0.06, 0.055), 0.45, 0.1)
	# Dead ceiling fixtures only around the hall corners (nothing hangs over the central tower).
	for fp in [Vector3(-9, 0, -6), Vector3(9, 0, -6), Vector3(-9, 0, 6), Vector3(9, 0, 6)]:
		var fpos2: Vector3 = fp
		var fx := _add_art(_world_root, "ceiling_light", Vector3(fpos2.x, HALL_HEIGHT - 0.03, fpos2.z), 0.0, 0.95, "DeadFixture")
		if fx != null:
			_replace_model_mat(fx, "E_White", dead_lens)


# ---------------------------------------------------------------------------
# Signage
# ---------------------------------------------------------------------------

## In-world old-CRT info screens on the south wall below the mission banner (HUD declutter):
## big briefing CRT (controls + mission/objective) left and live resource ledger CRT right.
## Wall-mounted at y 1.22..3.06 between the rail (y 1.14) and banner trim (y 3.11), clear of the
## command banks (x +-8.7), terminals, mainframe, walk ring and all existing labels/signage.
func _build_info_screens() -> void:
	# Viewer-facing (looking south at the wall): briefing left (world +X), resource ledger right.
	_info_briefing = INFO_SCREENS.build_briefing(_world_root, Vector3(1.85, 2.14, 11.86), PI, _mats, "HubBriefingScreen")
	_info_board = INFO_SCREENS.build_resource_board(_world_root, "HubResourceBoard", Vector3(-3.75, 2.14, 11.86), PI, 3.4, 1.84, "RECON LEDGER", _mats)


func _connect_info_screen_link() -> void:
	if _info_board == null:
		return
	_info_link = INFO_SCREEN_LINK.new()
	_info_link.bind(_info_board, get_node_or_null("/root/GameSession"), get_node_or_null("/root/NetworkManager"))


func _build_signage() -> void:
	var panel_z: float = HALL_HALF_Z - 0.08
	# Compact, split mission banner (reads cleanly from the overview spawn without clipping at the
	# frame edges, and stays well inside the HUD safe area). Thin worn-paint trim bars instead of
	# the old glowing neon edging.
	_add_box(_world_root, "SignBacking", Vector3(0, 4.25, panel_z), Vector3(11.4, 2.2, 0.1), _make_mat(Color(0.035, 0.05, 0.06), 0.6, 0.4), false)
	_add_box(_world_root, "SignTrimTop", Vector3(0, 5.39, panel_z - 0.07), Vector3(11.6, 0.05, 0.05), _mats["paint_amber"], false)
	_add_box(_world_root, "SignTrimBottom", Vector3(0, 3.11, panel_z - 0.07), Vector3(11.6, 0.05, 0.05), _mats["paint_teal"], false)
	# Recon narrative: the staging hall is a Surface Command uplink where autonomous units are
	# briefed, serviced and sent down; extraction is explicitly not part of the mission.
	_add_label(_world_root, "SURFACE COMMAND — RECON UPLINK", Vector3(0, 4.74, panel_z - 0.1), PI, 70, 0.0058, Color(0.82, 0.80, 0.68, 1.0), 20, "SignTitle")
	_add_label(_world_root, "AUTONOMOUS RECON UNIT STAGING", Vector3(0, 4.12, panel_z - 0.1), PI, 48, 0.0052, Color(0.80, 0.62, 0.36, 1.0), 16, "SignSub")
	_add_label(_world_root, "RECORD  ·  TRANSMIT  ·  DO NOT EXPECT EXTRACTION", Vector3(0, 3.58, panel_z - 0.1), PI, 34, 0.005, Color(0.52, 0.62, 0.56, 1.0), 12, "SignNote")
	# Wall section stencils: centred in the wall bay between roof trusses (z = -6.3, between the
	# z = -8.4 and z = -4.2 frames) and shrunk so the mid-wall columns (z = 0), wall pipes
	# (z = +/-9.4) and racks no longer cut through the lettering.
	_add_label(_world_root, "UNIT SERVICE BAY", Vector3(-HALL_HALF_X + 0.12, 3.85, -6.3), PI * 0.5, 44, 0.0056, Color(0.48, 0.56, 0.48, 1.0), 14, "WallSignW")
	_add_label(_world_root, "RECORDER SYSTEMS", Vector3(HALL_HALF_X - 0.12, 3.85, -6.3), -PI * 0.5, 44, 0.0056, Color(0.48, 0.56, 0.48, 1.0), 14, "WallSignE")
	# Generator bay stencil on the east wall: north of the mid column, above the generator pair and
	# below the wall pipes, so it is clear of every fixture.
	_add_label(_world_root, "POWER BAY", Vector3(HALL_HALF_X - 0.12, 2.62, -1.25), -PI * 0.5, 34, 0.0052, Color(0.74, 0.60, 0.36, 1.0), 12, "GenSign")


# ---------------------------------------------------------------------------
# Lighting: localized pools only (terminal pools + dish / generator / dais accents)
# ---------------------------------------------------------------------------

func _add_spot_pool(parent: Node3D, pos: Vector3, target: Vector3, color: Color, energy: float, spot_range: float, angle_deg: float, base_name: String) -> SpotLight3D:
	var sp := SpotLight3D.new()
	sp.name = "%s_%03d" % [base_name, _next_seq()]
	var dirv: Vector3 = target - pos
	if dirv.length_squared() < 0.01:
		dirv = Vector3(0, -1, 0)
	var nd: Vector3 = dirv.normalized()
	sp.transform = Transform3D(Basis.looking_at(nd, Vector3.UP if absf(nd.y) < 0.95 else Vector3.FORWARD), pos)
	sp.light_color = color
	sp.light_energy = energy
	sp.spot_range = spot_range
	sp.spot_angle = angle_deg
	sp.spot_attenuation = 1.05
	sp.spot_angle_attenuation = 1.25
	sp.shadow_enabled = false
	parent.add_child(sp)
	return sp


## Dim caged ceiling fixture above a spot pool: dark housing + cage bars + low-energy lens so
## the light source reads without blooming into a white blob.
func _add_pool_fixture(pos: Vector3, pool_col: Color) -> void:
	_add_box(_world_root, "PoolFixture", Vector3(pos.x, HALL_HEIGHT - 0.1, pos.z), Vector3(0.36, 0.12, 0.36), _mats["steel_dark"], false)
	_add_box(_world_root, "PoolCageA", Vector3(pos.x, HALL_HEIGHT - 0.19, pos.z), Vector3(0.38, 0.025, 0.04), _mats["steel_rust"], false)
	_add_box(_world_root, "PoolCageB", Vector3(pos.x, HALL_HEIGHT - 0.19, pos.z), Vector3(0.04, 0.025, 0.38), _mats["steel_rust"], false)
	_add_box(_world_root, "PoolLens", Vector3(pos.x, HALL_HEIGHT - 0.175, pos.z), Vector3(0.2, 0.03, 0.2), _make_mat(pool_col.darkened(0.72), 0.45, 0.0, pool_col, 0.38), false)


func _build_lighting() -> void:
	# Weak, non-shadowed set-piece practicals (0.34-0.9 energy omnis, 1.35-1.5 spot pools, 4-8.6 m
	# range): readable silhouettes and pools in deep shadow, never bright overall lighting.
	# (The central round mainframe brings its own small warm/teal practicals — see _build_mainframe.)
	# Signal dish corner (NW): cool-teal ceiling practical aimed at the dish + soft local bounce.
	_add_spot_pool(_world_root, Vector3(-10.2, 5.15, -7.4), Vector3(-12.1, 1.0, -9.2), Color(0.52, 0.70, 0.66), 1.45, 8.5, 44.0, "DishPoolSpot")
	_add_pool_fixture(Vector3(-10.2, HALL_HEIGHT, -7.4), Color(0.52, 0.70, 0.66))
	_add_light(_world_root, Vector3(-11.25, 3.1, -8.55), Color(0.60, 0.72, 0.68), 0.74, 6.6, "DishPool", 1.6)
	# Generator pair (east wall): failing amber work lamp + cool-teal overhead pool over both units.
	var gen_light := _add_light(_world_root, Vector3(12.35, 2.0, -0.8), Color(0.95, 0.56, 0.22), 0.86, 6.4, "GeneratorGlow", 1.65)
	_register_flicker(gen_light, 0.86, 0.42, 4242)
	_add_spot_pool(_world_root, Vector3(12.55, 5.15, -0.8), Vector3(13.62, 0.95, -0.8), Color(0.46, 0.68, 0.62), 1.5, 8.2, 42.0, "GeneratorPoolSpot")
	_add_pool_fixture(Vector3(12.55, HALL_HEIGHT, -0.8), Color(0.46, 0.68, 0.62))
	# Command stations (south wall, both hub_console_bank units): teal ceiling pools + CRT glows.
	for sx in [-1.0, 1.0]:
		var bx: float = sx * 8.7
		_add_spot_pool(_world_root, Vector3(bx, 5.15, 8.9), Vector3(bx, 0.95, 10.8), Color(0.40, 0.66, 0.58), 1.35, 8.0, 44.0, "StationPoolSpot")
		_add_pool_fixture(Vector3(bx, HALL_HEIGHT, 8.9), Color(0.40, 0.66, 0.58))
		var crt_light := _add_light(_world_root, Vector3(bx, 1.5, 9.75), Color(0.24, 0.62, 0.46), 0.52, 4.0, "StationCrtGlow", 1.75)
		if sx < 0.0:
			_register_flicker(crt_light, 0.52, 0.35, 777)
		else:
			_register_flicker(crt_light, 0.52, 0.28, 778)
	# Descent lift arch (north wall): dim cool practical so arch + blast door silhouette read.
	var lift_light := _add_light(_world_root, Vector3(0, 2.85, -9.65), Color(0.58, 0.72, 0.68), 0.72, 6.8, "LiftGlow", 1.65)
	_register_flicker(lift_light, 0.72, 0.22, 19)
	# Two very weak wall grazers so the long side walls and roof trusses keep a dark silhouette.
	_add_light(_world_root, Vector3(-13.9, 3.9, -4.4), Color(0.42, 0.56, 0.52), 0.34, 6.2, "WallFillW", 1.9)
	_add_light(_world_root, Vector3(13.9, 3.9, 4.6), Color(0.42, 0.56, 0.52), 0.34, 6.2, "WallFillE", 1.9)


# ---------------------------------------------------------------------------
# Terminals & spawn points
# ---------------------------------------------------------------------------

func _build_terminals() -> void:
	for def in TERMINAL_DEFS:
		var pos: Vector3 = def["pos"]
		var term := HubTerminal.new()
		term.name = "Terminal_%s" % str(def["type"])
		term.audio_helper = _audio
		term.setup(str(def["type"]), str(def["name"]), def["accent"] as Color)
		var toward := Vector3(-pos.x, 0.0, -pos.z)
		if toward.length_squared() < 0.001:
			toward = Vector3(0, 0, 1)
		toward = toward.normalized()
		term.transform = Transform3D(Basis.looking_at(toward, Vector3.UP), pos)
		_terminals_root.add_child(term)
		terminals.append(term)
		# Localized downward pool light over each terminal: slightly wider/stronger than before so
		# each terminal reads as its own readable pool of light in the dark hall.
		var pool_col: Color = def["pool"] as Color
		var pool_pos: Vector3 = pos + toward * 0.78 + Vector3(0.0, HALL_HEIGHT - 0.55, 0.0)
		var pool_target: Vector3 = pos + toward * 0.55 + Vector3(0.0, 0.85, 0.0)
		_add_spot_pool(_world_root, pool_pos, pool_target, pool_col, 1.5, 7.2, 46.0, "TerminalPool")
		_add_pool_fixture(pool_pos, pool_col)


func _build_spawn_points() -> void:
	spawn_points.clear()
	# 8 spawns evenly spaced on a ring around the central mainframe, facing inward (toward the
	# mainframe / hall centre). SPAWN_RING_RADIUS - MAINFRAME_DESK_RADIUS = 2.7 m clear walk ring;
	# nothing else (terminals, crates, lockers, generators) sits on the spawn ring.
	for k in SPAWN_RING_COUNT:
		var ang: float = TAU * float(k) / float(SPAWN_RING_COUNT)
		var dirv := Vector3(cos(ang), 0.0, sin(ang))
		var pos := dirv * SPAWN_RING_RADIUS + Vector3(0.0, 0.05, 0.0)
		var face := Vector3(-dirv.x, 0.0, -dirv.z)
		spawn_points.append(Transform3D(Basis.looking_at(face.normalized(), Vector3.UP), pos))


func get_spawn_points() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(spawn_points)
	return out
