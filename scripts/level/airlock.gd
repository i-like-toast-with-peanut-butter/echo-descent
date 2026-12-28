extends Node3D
## Echo Descent — Airlock Intermission & Savepoint (ROADMAP §1.1 / §5.11, ART_DIRECTION §5.3 / §11.3).
## A cramped, derelict freight hold: wet floor, stained concrete + steel ribbing, a sealed
## rusted lift hatch (art-pack `elevator_arch` + closed `blast_door`) whose ring reads red /
## amber / moss-green with the ready state, pod pads, status panel, freight-bay dressing
## (lockers, relay rack, bunk, crates, dispenser, pipes) and exactly two dim pools:
## a cold pool over the Ready-Check terminal and an amber pool over the Vending terminal.

const ROOM_HALF_X := 7.0
const ROOM_HALF_Z := 5.0
const ROOM_HEIGHT := 3.6
const WALL_T := 0.5

const ACCENT_AMBER := Color(0.92, 0.56, 0.22, 1.0)
const ACCENT_GREEN := Color(0.45, 0.70, 0.34, 1.0)
const ACCENT_RED := Color(0.94, 0.52, 0.26, 1.0)

const COL_WAITING := Color(0.88, 0.16, 0.10)    # red ring / beacons while sealed
const COL_READY := Color(0.36, 0.82, 0.34)      # moss green when all ready / departing
const COL_OVERRIDE := Color(0.95, 0.55, 0.20)   # amber when the host overrides

const ART_LIB_PATH := "res://scripts/art/asset_library.gd"
const ART_MATS_PATH := "res://scripts/art/material_library.gd"
const ART_ATMO_PATH := "res://scripts/art/atmosphere.gd"
const WORLD_ANIM := preload("res://scripts/level/world_anim.gd")
const LEVEL_AUDIO := preload("res://scripts/level/level_audio.gd")
const INFO_SCREENS := preload("res://scripts/level/info_screens.gd")
const INFO_SCREEN_LINK := preload("res://scripts/level/info_screen_link.gd")
const AIRLOCK_AMBIENCE_SEED := 20261227
const AIRLOCK_BEACON_MIN_GAP := 4.0
const AIRLOCK_BEACON_MAX_GAP := 6.0
const AIRLOCK_HATCH_POS := Vector3(0.0, 2.5, -ROOM_HALF_Z + 0.25)

const TERMINAL_DEFS := [
	{"type": "vending", "name": "Vending Terminal", "pos": Vector3(-6.45, 0.0, -0.55), "accent": Color(0.90, 0.55, 0.22, 1.0)},
	{"type": "ready_check", "name": "Ready-Check Switch", "pos": Vector3(6.45, 0.0, 0.6), "accent": Color(0.45, 0.70, 0.34, 1.0)},
	{"type": "host_override", "name": "Host Override", "pos": Vector3(4.6, 0.0, -4.25), "accent": Color(0.92, 0.50, 0.24, 1.0)},
]

var spawn_points: Array[Transform3D] = []
var terminals: Array[HubTerminal] = []

var _world_root: Node3D = null
var _terminals_root: Node3D = null
var _mats: Dictionary = {}
var _seq: int = 0
var _art_lib: Script = null
var _art_mats: Script = null
var _art_atmo: Script = null

var _time: float = 0.0
var _status_accum: float = 0.0
var _last_status_text: String = ""
var _last_door_state: String = ""
var _status_label: Label3D = null
var _beacons: Array[OmniLight3D] = []
var _beacon_base: float = 0.5
var _beacon_mat: StandardMaterial3D = null
var _ring_mat: StandardMaterial3D = null
var _state_light: OmniLight3D = null
var _state_light_base: float = 0.42
var _pad_ring_mats: Array[StandardMaterial3D] = []
var _panel_mat: StandardMaterial3D = null
var _status_glow_mat: StandardMaterial3D = null
var _status_glow_base: float = 0.42
# M6.5 exit-hatch rig motion: spinning state ring + breathing beacon lenses (rest poses kept).
var _hatch_ring: Node3D = null
var _hatch_ring_base: Vector3 = Vector3.ZERO
var _hatch_ring_ang: float = 0.0
var _hatch_ring_speed: float = 0.20
var _hatch_departing: bool = false
var _hatch_beacons: Array = []   # [{node: Node3D, base: Vector3, phase: float}]
var _tint_amber: StandardMaterial3D = null
# M6.5 audio: scene-local loops (hum + relief bed), beacon ticks, countdown/departure cues.
var _audio = null
var _hatch_countdown: float = 0.0
var _last_countdown_tick: int = -1
var _depart_sfx_started: bool = false
# In-world CRT resource ledger screen (HUD declutter: Research / Scrap / Core Data).
var _info_resource_board: Node3D = null
var _info_link = null
var _info_poll_accum: float = 0.0
var _tint_red_dim: StandardMaterial3D = null
var _dead_lens: StandardMaterial3D = null
var _crt_teal: StandardMaterial3D = null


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
	_build_exit_hatch()
	_build_floor_markings()
	_build_pods()
	_build_set_dressing()
	_build_status_panel()
	_build_info_screen()
	_build_lighting()
	_build_terminals()
	_build_spawn_points()

	# Scene-local ambience beds (hum + quiet relief bed on Music bus) + seeded beacon timer.
	_audio.start_default_loop("amb_airlock_hum_loop")
	_audio.start_default_loop("amb_airlock_relief_loop")
	_audio.arm_ambience(AIRLOCK_AMBIENCE_SEED, maxi(1, int(GameSession.floor_depth)), "airlock", AIRLOCK_BEACON_MIN_GAP, AIRLOCK_BEACON_MAX_GAP)
	_connect_info_screen_link()

	GameSession.register_scene(self, spawn_points)
	_update_status_label()
	_refresh_door_state()


func _exit_tree() -> void:
	if _info_link != null:
		_info_link.unbind()
	if _audio != null:
		_audio.shutdown()


func get_level_audio():
	return _audio


func get_info_screens() -> Dictionary:
	return {"resource_screen": _info_resource_board}


func get_info_link():
	return _info_link


## Wall-mounted CRT resource ledger on the south wall beside the status panel (x 4.75..6.90,
## y 1.38..2.98): visible from the pod grid while waiting, clear of the status panel (ends x 4.5),
## relay/lockers, bunk/crates and the hatch. Shows live Research / Scrap / Core Data.
func _build_info_screen() -> void:
	_info_resource_board = INFO_SCREENS.build_resource_board(_world_root, "AirlockResourceScreen", Vector3(5.82, 2.18, 4.88), PI, 2.15, 1.60, "AIRLOCK LEDGER", _mats)


func _connect_info_screen_link() -> void:
	if _info_resource_board == null:
		return
	_info_link = INFO_SCREEN_LINK.new()
	_info_link.bind(_info_resource_board, get_node_or_null("/root/GameSession"), get_node_or_null("/root/NetworkManager"))


func _update_info_screen_poll(delta: float) -> void:
	_info_poll_accum += delta
	if _info_poll_accum >= 0.35:
		_info_poll_accum = 0.0
		if _info_link != null:
			_info_link.refresh()


func _process(delta: float) -> void:
	_time += delta
	# Blinking hatch beacons + breathing state ring / pod pads.
	var blink: float = 0.5 + 0.5 * sin(_time * (3.2 if _last_door_state == "waiting" else 1.9))
	for l in _beacons:
		if is_instance_valid(l):
			l.light_energy = _beacon_base * (0.62 + 0.62 * blink)
	if _beacon_mat != null:
		_beacon_mat.emission_energy_multiplier = 0.7 + 0.75 * blink
	if _ring_mat != null:
		_ring_mat.emission_energy_multiplier = 0.75 + 0.3 * (0.5 + 0.5 * sin(_time * 1.7))
	if _state_light != null:
		_state_light.light_energy = _state_light_base * (0.84 + 0.22 * blink)
	var pad_wave: float = 0.5 + 0.5 * sin(_time * 1.3)
	for m in _pad_ring_mats:
		# Dim worn marker strips (barely-glowing equipment paint), not neon pod rings.
		m.emission_energy_multiplier = 0.12 + 0.06 * pad_wave
	# Art rig: hatch ring spin (state-dependent speed: idle -> ready -> departing) + beacons.
	if _hatch_ring != null and is_instance_valid(_hatch_ring):
		_hatch_ring_ang = WORLD_ANIM.spin_step(_hatch_ring_ang, _hatch_ring_speed, delta)
		_hatch_ring.rotation = Vector3(_hatch_ring_base.x, _hatch_ring_base.y, _hatch_ring_base.z + _hatch_ring_ang)
	if not _hatch_beacons.is_empty():
		var bspeed: float = 3.2 if _hatch_departing else (2.1 if _last_door_state == "ready" else (1.7 if _last_door_state == "override" else 1.35))
		for b_v in _hatch_beacons:
			var b: Dictionary = b_v
			var bn: Node3D = b["node"] as Node3D
			if bn != null and is_instance_valid(bn):
				var base_sc: Vector3 = b["base"]
				bn.scale = base_sc * WORLD_ANIM.pulse_factor(_time, bspeed, float(b["phase"]), 0.07)
	if _status_glow_mat != null:
		# Status panel edge: gentle instrument-grade breathing (never neon).
		_status_glow_mat.emission_energy_multiplier = _status_glow_base * (1.0 + 0.08 * sin(_time * 1.1))
	_status_accum += delta
	if _status_accum >= 0.2:
		_status_accum = 0.0
		_update_status_label()
		_refresh_door_state()
	_update_ambient_audio(delta)
	_update_countdown_audio()
	_update_info_screen_poll(delta)


## Seeded sparse beacon ticks (every 4-6 s) at the hatch beacons, alternating left/right.
func _update_ambient_audio(delta: float) -> void:
	if _audio == null or _audio.is_shutdown():
		return
	var due: int = _audio.tick_ambience(delta)
	for _i in due:
		var side: int = _audio.next_ambient_int(2)
		var bx: float = -2.32 if side == 0 else 2.32
		var pitch: float = _audio.next_ambient_range(0.96, 1.04)
		_audio.play_spatial_cue("amb_beacon_tick", Vector3(bx, 2.72, -ROOM_HALF_Z + 0.2), -11.0, pitch, 16.0, 3.0)


## Final 3-second ready countdown: one subtly pitched beacon tick per second near the hatch.
func _update_countdown_audio() -> void:
	if _audio == null or _audio.is_shutdown():
		return
	if _hatch_countdown > 0.0:
		var sec: int = int(ceil(_hatch_countdown))
		if sec >= 1 and sec <= 3 and sec != _last_countdown_tick:
			_last_countdown_tick = sec
			var pitch: float = 1.08 + 0.04 * float(3 - sec)
			_audio.play_spatial_cue("amb_beacon_tick", AIRLOCK_HATCH_POS, -9.0, pitch, 16.0, 3.0)
	else:
		_last_countdown_tick = -1


# ---------------------------------------------------------------------------
# Art / material helpers (dynamic, graceful fallback)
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


func _material(kind: String, fallback_color: Color, rough: float, metal: float) -> Material:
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
		if fb is Material:
			return fb as Material
	return _make_mat(fallback_color, rough, metal)


func _palette_mat(id: String, fallback_color: Color, rough: float, metal: float) -> Material:
	if _art_mats != null:
		var pm: Variant = _art_mats.call("get_material", id)
		if pm is Material:
			return pm as Material
	return _make_mat(fallback_color, rough, metal)


func _build_palette() -> void:
	_mats = {
		"floor": _material("floor_wet", Color(0.06, 0.066, 0.06), 0.28, 0.12),
		"wall": _material("concrete_wet", Color(0.15, 0.155, 0.14), 0.88, 0.02),
		"steel_rust": _material("steel_rusted", Color(0.2, 0.16, 0.12), 0.62, 0.5),
		"hazard": _material("hazard_faded", Color(0.5, 0.36, 0.1), 0.74, 0.08),
		"steel_dark": _palette_mat("steel_dark", Color(0.07, 0.074, 0.07), 0.62, 0.45),
		"steel": _palette_mat("steel", Color(0.19, 0.2, 0.19), 0.55, 0.55),
		"dado": _palette_mat("paint_green", Color(0.125, 0.2, 0.175), 0.8, 0.15),
		"rubber": _palette_mat("rubber", Color(0.038, 0.04, 0.036), 0.94, 0.0),
		"puddle": _palette_mat("puddle", Color(0.025, 0.035, 0.03, 0.55), 0.05, 0.15),
		"moss": _palette_mat("moss_dark", Color(0.065, 0.095, 0.04), 0.95, 0.0),
	}
	var cb_v: Variant = _palette_mat("concrete", Color(0.09, 0.09, 0.085), 0.95, 0.0)
	if cb_v is StandardMaterial3D:
		var cm := (cb_v as StandardMaterial3D).duplicate() as StandardMaterial3D
		cm.albedo_color = Color(0.32, 0.33, 0.32)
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
	# Dedicated per-instance emissive materials (safe to re-tint / pulse).
	_beacon_mat = _make_mat(Color(0.2, 0.03, 0.02), 0.35, 0.0, COL_WAITING, 0.9)
	_ring_mat = _make_mat(Color(0.2, 0.03, 0.02), 0.35, 0.0, COL_WAITING, 0.9)
	_panel_mat = _make_mat(Color(0.035, 0.05, 0.055), 0.55, 0.35, Color(0.05, 0.14, 0.12), 0.35)
	_status_glow_base = 0.42
	_status_glow_mat = _make_mat(Color(0.03, 0.12, 0.11), 0.4, 0.0, Color(0.22, 0.62, 0.54), _status_glow_base)
	_tint_amber = _make_mat(Color(0.18, 0.1, 0.03), 0.35, 0.0, COL_OVERRIDE, 0.8)
	_tint_red_dim = _make_mat(Color(0.15, 0.03, 0.02), 0.35, 0.0, COL_WAITING, 0.42)
	_dead_lens = _make_mat(Color(0.055, 0.06, 0.055), 0.45, 0.1)
	_crt_teal = _make_mat(Color(0.03, 0.1, 0.075), 0.3, 0.0, Color(0.22, 0.62, 0.44), 0.85)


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


func _box_mesh(size: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = size
	return bm


func _add_box_mesh(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, base_name: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return _add_mesh(parent, _box_mesh(size), pos, mat, base_name, rot)


func _cyl_mesh(radius: float, height: float, segments: int = 24) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segments
	cm.rings = 1
	return cm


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


func _add_spot_pool(pos: Vector3, target: Vector3, color: Color, energy: float, spot_range: float, angle_deg: float, base_name: String) -> SpotLight3D:
	var sp := SpotLight3D.new()
	sp.name = "%s_%03d" % [base_name, _next_seq()]
	var dirv: Vector3 = target - pos
	if dirv.length_squared() < 0.01:
		dirv = Vector3(0, -1, 0)
	sp.transform = Transform3D(Basis.looking_at(dirv.normalized(), Vector3.UP), pos)
	sp.light_color = color
	sp.light_energy = energy
	sp.spot_range = spot_range
	sp.spot_angle = angle_deg
	sp.spot_attenuation = 1.05
	sp.spot_angle_attenuation = 1.25
	sp.shadow_enabled = false
	_world_root.add_child(sp)
	return sp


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


# ---------------------------------------------------------------------------
# Environment & shell
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	if _art_atmo != null:
		_art_atmo.call("apply_to_environment", env, "airlock")
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.006, 0.008, 0.008)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.42, 0.50, 0.46)
		env.ambient_light_energy = 0.05
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 1.0
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		env.fog_light_color = Color(0.30, 0.36, 0.33)
		env.fog_light_energy = 0.32
		env.fog_density = 0.025
		env.glow_enabled = true
		env.glow_intensity = 0.45
		env.glow_strength = 0.70
		env.glow_bloom = 0.05
	# Slight ambient lift (still deep-shadow dark) so the cramped hold corners read.
	env.ambient_light_energy = 0.058
	var we := WorldEnvironment.new()
	we.name = "AirlockEnvironment"
	we.environment = env
	add_child(we)


func _build_shell() -> void:
	var w: Material = _mats["wall"]
	var full_w := ROOM_HALF_X * 2.0 + WALL_T
	var full_d := ROOM_HALF_Z * 2.0 + WALL_T
	var mid_y := ROOM_HEIGHT * 0.5
	_add_box(_world_root, "Floor", Vector3(0, -0.2, 0), Vector3(full_w, 0.4, full_d), _mats["floor"])
	_add_box(_world_root, "Ceiling", Vector3(0, ROOM_HEIGHT + 0.2, 0), Vector3(full_w, 0.4, full_d), _mats["ceiling"])
	_add_box(_world_root, "WallNorth", Vector3(0, mid_y, -(ROOM_HALF_Z + WALL_T * 0.5)), Vector3(full_w, ROOM_HEIGHT, WALL_T), w)
	_add_box(_world_root, "WallSouth", Vector3(0, mid_y, ROOM_HALF_Z + WALL_T * 0.5), Vector3(full_w, ROOM_HEIGHT, WALL_T), w)
	_add_box(_world_root, "WallWest", Vector3(-(ROOM_HALF_X + WALL_T * 0.5), mid_y, 0), Vector3(WALL_T, ROOM_HEIGHT, ROOM_HALF_Z * 2.0), w)
	_add_box(_world_root, "WallEast", Vector3(ROOM_HALF_X + WALL_T * 0.5, mid_y, 0), Vector3(WALL_T, ROOM_HEIGHT, ROOM_HALF_Z * 2.0), w)

	# Dado band (peeling institutional paint) + rusted steel trim/ribs on the hold walls.
	var ins := 0.035
	var zin := ROOM_HALF_Z - ins
	var xin := ROOM_HALF_X - ins
	_add_box(_world_root, "DadoN", Vector3(0, 0.45, -zin), Vector3(ROOM_HALF_X * 2.0 - 0.2, 0.9, 0.07), _mats["dado"], false)
	_add_box(_world_root, "DadoS", Vector3(0, 0.45, zin), Vector3(ROOM_HALF_X * 2.0 - 0.2, 0.9, 0.07), _mats["dado"], false)
	_add_box(_world_root, "DadoW", Vector3(-xin, 0.45, 0), Vector3(0.07, 0.9, ROOM_HALF_Z * 2.0 - 0.2), _mats["dado"], false)
	_add_box(_world_root, "DadoE", Vector3(xin, 0.45, 0), Vector3(0.07, 0.9, ROOM_HALF_Z * 2.0 - 0.2), _mats["dado"], false)
	for rz in [-3.6, -1.8, 1.8, 3.6]:
		_add_box(_world_root, "RibW", Vector3(-ROOM_HALF_X + 0.09, ROOM_HEIGHT * 0.5, rz), Vector3(0.16, ROOM_HEIGHT, 0.2), _mats["steel_rust"], false)
		_add_box(_world_root, "RibE", Vector3(ROOM_HALF_X - 0.09, ROOM_HEIGHT * 0.5, rz), Vector3(0.16, ROOM_HEIGHT, 0.2), _mats["steel_rust"], false)
	for rx in [-4.6, 4.6]:
		_add_box(_world_root, "RibN", Vector3(rx, ROOM_HEIGHT * 0.5, -ROOM_HALF_Z + 0.09), Vector3(0.2, ROOM_HEIGHT, 0.16), _mats["steel_rust"], false)
	# Upper steel band at the ceiling edge.
	_add_box(_world_root, "BandN", Vector3(0, ROOM_HEIGHT - 0.3, -ROOM_HALF_Z + 0.07), Vector3(ROOM_HALF_X * 2.0 - 0.1, 0.24, 0.1), _mats["steel_rust"], false)
	_add_box(_world_root, "BandS", Vector3(0, ROOM_HEIGHT - 0.3, ROOM_HALF_Z - 0.07), Vector3(ROOM_HALF_X * 2.0 - 0.1, 0.24, 0.1), _mats["steel_rust"], false)
	_add_box(_world_root, "BandW", Vector3(-ROOM_HALF_X + 0.07, ROOM_HEIGHT - 0.3, 0), Vector3(0.1, 0.24, ROOM_HALF_Z * 2.0 - 0.1), _mats["steel_rust"], false)
	_add_box(_world_root, "BandE", Vector3(ROOM_HALF_X - 0.07, ROOM_HEIGHT - 0.3, 0), Vector3(0.1, 0.24, ROOM_HALF_Z * 2.0 - 0.1), _mats["steel_rust"], false)


# ---------------------------------------------------------------------------
# Sealed exit hatch on the north wall (art-pack lift arch + closed blast door)
# ---------------------------------------------------------------------------

func _build_exit_hatch() -> void:
	var z_wall: float = -ROOM_HALF_Z
	var arch := _add_art(_world_root, "elevator_arch", Vector3(0, 0, z_wall + 0.52), PI, 1.06, "ExitArch")
	var door := _add_art(_world_root, "blast_door", Vector3(0, 1.42 * 0.8, z_wall + 0.42), PI, 0.80, "ExitHatch")
	if arch != null:
		_replace_model_mat(arch, "E_Cyan", _ring_mat)
		_replace_model_mat(arch, "E_Amber", _tint_amber)
		_replace_model_mat(arch, "E_Red", _tint_red_dim)
		_collect_hatch_art(arch)
	if door != null:
		_replace_model_mat(door, "E_Red", _tint_red_dim)
		_replace_model_mat(door, "E_Amber", _tint_amber)
	if arch == null and door == null:
		# Primitive fallback hatch.
		_add_box(_world_root, "HatchFrameL", Vector3(-1.3, 1.5, z_wall + 0.16), Vector3(0.32, 3.0, 0.34), _mats["steel_rust"], false)
		_add_box(_world_root, "HatchFrameR", Vector3(1.3, 1.5, z_wall + 0.16), Vector3(0.32, 3.0, 0.34), _mats["steel_rust"], false)
		_add_box(_world_root, "HatchFrameTop", Vector3(0, 3.05, z_wall + 0.16), Vector3(2.92, 0.34, 0.36), _mats["steel_rust"], false)
		_add_box(_world_root, "HatchSlab", Vector3(0, 1.42, z_wall + 0.1), Vector3(2.3, 2.84, 0.16), _mats["steel_dark"], false)
		_add_box(_world_root, "HatchSeam", Vector3(0, 1.42, z_wall + 0.19), Vector3(0.06, 2.7, 0.03), _mats["steel"], false)
		_add_box(_world_root, "HatchRing", Vector3(0, 2.55, z_wall + 0.2), Vector3(0.9, 0.12, 0.05), _ring_mat, false)
		_add_box(_world_root, "HatchGlowL", Vector3(-0.95, 1.4, z_wall + 0.2), Vector3(0.07, 2.3, 0.04), _tint_red_dim, false)
		_add_box(_world_root, "HatchGlowR", Vector3(0.95, 1.4, z_wall + 0.2), Vector3(0.07, 2.3, 0.04), _tint_red_dim, false)

	# Blinking beacon lenses flanking the hatch + their dim local lights.
	var sph := SphereMesh.new()
	sph.radius = 0.075
	sph.height = 0.15
	sph.radial_segments = 12
	sph.rings = 6
	for sx in [-2.32, 2.32]:
		_add_box(_world_root, "BeaconBracket", Vector3(sx, 2.72, z_wall + 0.1), Vector3(0.26, 0.26, 0.14), _mats["steel_dark"], false)
		_add_mesh(_world_root, sph, Vector3(sx, 2.72, z_wall + 0.2), _beacon_mat, "BeaconLens")
		var bl := _add_light(_world_root, Vector3(sx, 2.62, z_wall + 0.72), COL_WAITING, 0.5, 3.4, "BeaconLight", 1.8)
		_beacons.append(bl)
	# Door stencil above the hatch.
	_add_label(_world_root, "RECON DEPLOYMENT HATCH  ·  SEALED", Vector3(0, 3.32, z_wall + 0.14), 0.0, 34, 0.0058, Color(0.72, 0.68, 0.56, 1.0), 12, "HatchSign")


func _collect_hatch_art(arch: Node) -> void:
	_hatch_ring = null
	_hatch_beacons.clear()
	_hatch_ring_ang = 0.0
	if arch == null:
		return
	var ring: Node = arch.find_child("Elevator_Ring", true, false)
	if ring is Node3D:
		_hatch_ring = ring as Node3D
		_hatch_ring_base = _hatch_ring.rotation
	var bi := 0
	for nm in ["Elevator_Beacon_L", "Elevator_Beacon_R"]:
		var b: Node = arch.find_child(str(nm), true, false)
		if b is Node3D:
			var bn: Node3D = b as Node3D
			_hatch_beacons.append({"node": bn, "base": bn.scale, "phase": float(bi) * PI})
			bi += 1


# ---------------------------------------------------------------------------
# Floor markings
# ---------------------------------------------------------------------------

func _build_floor_markings() -> void:
	var hazard: Material = _mats["hazard"]
	# Hazard threshold in front of the hatch.
	_add_box(_world_root, "ThresholdHazard", Vector3(0, 0.012, -3.95), Vector3(3.6, 0.024, 0.34), hazard, false)
	_add_box(_world_root, "ThresholdHazard2", Vector3(0, 0.012, -3.5), Vector3(3.6, 0.024, 0.1), hazard, false)
	# Hold centre ring: worn teal-grey floor paint (non-emissive) instead of a glowing circle.
	var ring := TorusMesh.new()
	ring.inner_radius = 1.95
	ring.outer_radius = 2.06
	ring.rings = 40
	ring.ring_segments = 6
	_add_mesh(_world_root, ring, Vector3(0, 0.018, 0), _make_mat(Color(0.10, 0.16, 0.14), 0.9, 0.0), "FloorRing")
	# Faded ochre painted guide lanes toward the hatch.
	for gx in [-1.6, 1.6]:
		_add_box(_world_root, "GuideLane", Vector3(gx, 0.01, -1.9), Vector3(0.1, 0.02, 2.9), _make_mat(Color(0.28, 0.21, 0.08), 0.9, 0.0), false)
	_add_box(_world_root, "GuideLaneCross", Vector3(0, 0.01, -0.4), Vector3(3.3, 0.02, 0.1), _mats["steel_dark"], false)
	# Puddles + moss in corners.
	for pv in [Vector3(-3.1, 0.012, -1.6), Vector3(3.4, 0.012, 1.4), Vector3(-1.2, 0.012, 3.9)]:
		var pp: Vector3 = pv
		_add_mesh(_world_root, _cyl_mesh(0.62, 0.012, 14), pp, _mats["puddle"], "Puddle")
	for mv in [Vector3(-6.7, 0.0, -4.7), Vector3(6.7, 0.0, -4.7), Vector3(6.72, 0.0, 4.65), Vector3(-6.7, 0.0, 4.7)]:
		var mp: Vector3 = mv
		var sm := SphereMesh.new()
		sm.radius = 0.28
		sm.height = 0.26
		sm.radial_segments = 10
		sm.rings = 5
		var mmi := _add_mesh(_world_root, sm, Vector3(mp.x, 0.07, mp.z), _mats["moss"], "Moss")
		mmi.scale = Vector3(1.0, 0.42, 1.0)


# ---------------------------------------------------------------------------
# Pods: 8 floor pads (4 x 2) with dim breathing rings at the spawn grid
# ---------------------------------------------------------------------------

func _build_pods() -> void:
	var xs: Array[float] = [-4.2, -1.4, 1.4, 4.2]
	var zs: Array[float] = [1.3, 2.9]
	var pad_mesh := CylinderMesh.new()
	pad_mesh.top_radius = 0.56
	pad_mesh.bottom_radius = 0.6
	pad_mesh.height = 0.045
	pad_mesh.radial_segments = 22
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.5
	ring_mesh.outer_radius = 0.58
	ring_mesh.rings = 26
	ring_mesh.ring_segments = 6
	for rz in zs:
		for px in xs:
			_add_mesh(_world_root, pad_mesh, Vector3(px, 0.024, rz), _mats["steel_dark"], "PodPad")
			# Worn painted pad marker with a faint equipment-indicator glow (not a neon ring).
			var ring_mat := _make_mat(Color(0.11, 0.17, 0.15), 0.82, 0.1, Color(0.22, 0.46, 0.40), 0.14)
			_pad_ring_mats.append(ring_mat)
			_add_mesh(_world_root, ring_mesh, Vector3(px, 0.052, rz), ring_mat, "PodRing")
	# Small caged marker lamps at the back-row pads.
	for px2 in xs:
		_add_box(_world_root, "PodLampHousing", Vector3(px2 - 0.66, 0.16, 3.55), Vector3(0.1, 0.14, 0.1), _mats["steel_dark"], false)
		_add_box(_world_root, "PodLampLens", Vector3(px2 - 0.66, 0.16, 3.49), Vector3(0.05, 0.07, 0.03), _tint_amber, false)


# ---------------------------------------------------------------------------
# Freight-bay set dressing along the walls (off the pod grid and walking lanes)
# ---------------------------------------------------------------------------

func _build_set_dressing() -> void:
	# South wall (behind the second pod row): relay rack + two locker banks under the status panel.
	var rack_pos := Vector3(0.0, 0.0, ROOM_HALF_Z - 0.58)
	var rack := _add_art(_world_root, "server_rack", rack_pos, 0.0, 0.96, "RelayRack")
	if rack == null:
		_add_box(_world_root, "RackFallback", rack_pos + Vector3(0, 0.98, 0), Vector3(1.0, 1.96, 0.9), _mats["steel_dark"], false)
	_add_blocker(_world_root, "RackBlock", rack_pos + Vector3(0, 0.98, 0), Vector3(1.02, 1.96, 0.92))
	for lx in [-2.86, 2.86]:
		var lpos := Vector3(lx, 0.0, ROOM_HALF_Z - 0.5)
		var locker := _add_art(_world_root, "locker_bank", lpos, 0.0, 0.97, "LockerBank")
		if locker == null:
			_add_box(_world_root, "LockerFallback", lpos + Vector3(0, 0.98, 0), Vector3(1.24, 1.96, 0.66), _mats["steel_dark"], false)
		_add_blocker(_world_root, "LockerBlock", lpos + Vector3(0, 0.98, 0), Vector3(1.24, 1.96, 0.66))

	# East wall: bunk + crates.
	var bunk_pos := Vector3(ROOM_HALF_X - 0.62, 0.0, 3.35)
	_add_art(_world_root, "bunk_bed", bunk_pos, PI * 0.5, 1.0, "HoldBunk")
	_add_blocker(_world_root, "BunkBlock", bunk_pos + Vector3(0, 0.35, 0), Vector3(1.0, 0.7, 2.0))
	var crate_e := Vector3(ROOM_HALF_X - 0.75, 0.0, -3.5)
	var ce := _add_art(_world_root, "crate_lab_b", crate_e, -0.22, 1.0, "HoldCrate")
	if ce == null:
		_add_box(_world_root, "CrateFallbackE", crate_e + Vector3(0, 0.56, 0), Vector3(1.1, 1.12, 0.9), _mats["steel_dark"], false)
	_add_blocker(_world_root, "CrateBlockE", crate_e + Vector3(0, 0.56, 0), Vector3(1.15, 1.12, 0.92))
	_add_art(_world_root, "barrel_hazard", Vector3(ROOM_HALF_X - 0.62, 0.0, -2.3), 0.0, 1.0, "HoldBarrel")

	# West wall: stacked crates + barrel near the dispenser.
	var crate_w := Vector3(-ROOM_HALF_X + 0.72, 0.0, 3.65)
	var cw := _add_art(_world_root, "crate_lab_b", crate_w, 0.2, 1.0, "HoldCrate")
	if cw == null:
		_add_box(_world_root, "CrateFallbackW", crate_w + Vector3(0, 0.56, 0), Vector3(1.1, 1.12, 0.9), _mats["steel_dark"], false)
	_add_blocker(_world_root, "CrateBlockW", crate_w + Vector3(0, 0.56, 0), Vector3(1.15, 1.12, 0.92))
	_add_art(_world_root, "crate_lab_c", Vector3(crate_w.x + 0.1, 0.0, crate_w.z + 0.95), 0.5, 1.0, "HoldCrate")
	_add_art(_world_root, "barrel_hazard", Vector3(-ROOM_HALF_X + 0.62, 0.0, -3.7), 0.0, 1.0, "HoldBarrel")

	# West wall vending dispenser prop (second, non-interactive machine beside the Vending Terminal).
	var disp_pos := Vector3(-ROOM_HALF_X + 0.56, 0.0, -2.55)
	var disp := _add_art(_world_root, "terminal_vending", disp_pos, PI * 0.5, 1.08, "Dispenser")
	if disp != null:
		_replace_model_mat(disp, "Screen", _crt_teal)
		_replace_model_mat(disp, "E_White", _tint_amber)
	else:
		_add_box(_world_root, "DispenserFallback", disp_pos + Vector3(0.2, 1.1, 0), Vector3(0.6, 2.2, 1.35), _mats["steel_dark"], false)
		_add_box(_world_root, "DispenserPanel", disp_pos + Vector3(0.52, 1.25, 0), Vector3(0.04, 1.3, 1.05), _crt_teal, false)
	_add_blocker(_world_root, "DispenserBlock", disp_pos + Vector3(0.12, 1.05, 0), Vector3(0.78, 2.1, 1.3))

	# Floor vents, wall pipes, dead ceiling fixtures.
	_add_art_rot(_world_root, "vent_grate", Vector3(-2.95, 0.03, 0.25), Vector3(-PI * 0.5, 0.0, 0.0), 0.9, "HoldVent")
	_add_art_rot(_world_root, "vent_grate", Vector3(2.95, 0.03, -1.1), Vector3(-PI * 0.5, 0.0, 0.0), 0.9, "HoldVent")
	_add_art(_world_root, "wall_pipe_set", Vector3(ROOM_HALF_X - 0.03, 3.02, -3.2), PI * 0.5, 1.05, "HoldPipes")
	_add_art(_world_root, "wall_pipe_set", Vector3(-ROOM_HALF_X + 0.03, 3.02, 1.9), -PI * 0.5, 1.05, "HoldPipes")
	for fp in [Vector3(0.0, ROOM_HEIGHT - 0.03, 0.5), Vector3(0.0, ROOM_HEIGHT - 0.03, 3.1)]:
		var fpos: Vector3 = fp
		var fx := _add_art(_world_root, "ceiling_light", fpos, 0.0, 0.9, "DeadFixture")
		if fx != null:
			_replace_model_mat(fx, "E_White", _dead_lens)


# ---------------------------------------------------------------------------
# Status panel (south wall, above the lockers / rack)
# ---------------------------------------------------------------------------

func _build_status_panel() -> void:
	var z := ROOM_HALF_Z - 0.07
	# Autonomous-unit debrief / uplink board: compact 9 m panel with smaller type so the two-line
	# status stays inside the frame from the south-east camera angles.
	_add_box(_world_root, "StatusPanelBack", Vector3(0, 2.95, z), Vector3(9.0, 0.9, 0.1), _panel_mat, false)
	_add_box(_world_root, "StatusPanelEdgeTop", Vector3(0, 3.43, z - 0.07), Vector3(9.1, 0.04, 0.04), _status_glow_mat, false)
	_add_box(_world_root, "StatusPanelEdgeBottom", Vector3(0, 2.47, z - 0.07), Vector3(9.1, 0.04, 0.04), _status_glow_mat, false)
	_status_label = _add_label(_world_root, "SURFACE COMMAND DATA UPLINK  ·  FLOOR 1\nSTAND BY", Vector3(0, 2.95, z - 0.1), PI, 40, 0.0052, Color(0.74, 0.86, 0.78, 1.0), 14, "StatusLabel")
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_last_status_text = _status_label.text
	# Small debrief stencil under the board: record / transmit, then deploy the next recon cycle.
	_add_label(_world_root, "RECORD  ·  TRANSMIT  ·  DEPLOY NEXT RECON CYCLE", Vector3(0, 2.22, z - 0.1), PI, 28, 0.0048, Color(0.56, 0.64, 0.58, 1.0), 10, "UplinkNote")
	# Faint teal wash so the panel reads from the pod grid.
	_add_light(_world_root, Vector3(0, 2.6, 3.75), Color(0.30, 0.62, 0.56), 0.42, 3.6, "StatusWash", 1.8)


# ---------------------------------------------------------------------------
# Lighting: exactly two pools (vending amber / ready-check cold) + dim state accents
# ---------------------------------------------------------------------------

func _build_lighting() -> void:
	# Cold pool above the Ready-Check terminal (east wall).
	_add_spot_pool(Vector3(5.35, ROOM_HEIGHT - 0.14, 0.35), Vector3(6.5, 0.85, 0.62), Color(0.68, 0.76, 0.66), 1.0, 5.2, 44.0, "ReadyPool")
	# Amber pool over the Vending Terminal / dispenser corner (west wall).
	_add_spot_pool(Vector3(-5.25, ROOM_HEIGHT - 0.14, -0.85), Vector3(-6.5, 0.85, -0.6), Color(0.95, 0.58, 0.24), 0.9, 5.0, 44.0, "VendingPool")
	# Faint cool fill near the vending (west) wall so the side opposite the hatch is not pitch black.
	_add_light(_world_root, Vector3(-4.6, 2.8, -2.55), Color(0.50, 0.68, 0.66), 0.58, 6.4, "VendingWallFill", 1.75)
	# State light near the hatch ring (red waiting / amber override / green ready).
	_state_light = _add_light(_world_root, Vector3(0, 2.05, -3.9), COL_WAITING, 0.42, 4.2, "HatchRingLight", 1.8)
	_beacon_base = 0.5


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
		term.transform = Transform3D(Basis.looking_at(toward.normalized(), Vector3.UP), pos)
		_terminals_root.add_child(term)
		terminals.append(term)
		if str(def["type"]) == "ready_check":
			# Nudge the floating Ready-Check labels ~0.55 m toward the room centre and slightly smaller
			# so the long title cannot clip the frame's right edge from south-east camera positions.
			var name_lv: Variant = term.get("_name_label")
			if name_lv is Label3D:
				var name_l := name_lv as Label3D
				name_l.position = Vector3(0.0, 2.3, -0.55)
				name_l.font_size = 48
				name_l.pixel_size = 0.0038
			var hint_lv: Variant = term.get("_hint_label")
			if hint_lv is Label3D:
				(hint_lv as Label3D).position = Vector3(0.0, 2.05, -0.55)


func _build_spawn_points() -> void:
	spawn_points.clear()
	var xs: Array[float] = [-4.2, -1.4, 1.4, 4.2]
	var zs: Array[float] = [1.3, 2.9]
	for z in zs:
		for x in xs:
			var pos := Vector3(x, 0.06, z)
			var dir := Vector3(-x, 0.0, -z).normalized()
			spawn_points.append(Transform3D(Basis.looking_at(dir, Vector3.UP), pos))


# ---------------------------------------------------------------------------
# Status text + hatch state colouring
# ---------------------------------------------------------------------------

func _update_status_label() -> void:
	if _status_label == null:
		return
	if not GameSession.has_method("get_airlock_status"):
		return
	var status: Dictionary = GameSession.get_airlock_status()
	var ready_count := int(status.get("ready_count", 0))
	var total := int(status.get("total", 0))
	var countdown := float(status.get("countdown", 0.0))
	var override_used := bool(status.get("override", false))
	var all_ready := bool(status.get("all_ready", false))
	var line2 := ""
	var color := Color(0.74, 0.86, 0.78, 1.0)
	if countdown > 0.0:
		line2 = "DEPARTING IN %.1f s  ·  NEXT RECON CYCLE  ·  CLEAR THE HATCH" % countdown
		color = Color(0.56, 0.86, 0.56, 1.0)
	elif override_used:
		line2 = "COMMAND OVERRIDE  ·  DEPLOYING NEXT RECON CYCLE"
		color = Color(0.92, 0.72, 0.40, 1.0)
	elif total > 0 and all_ready:
		line2 = "ALL UNITS READY  ·  UPLINK COMPLETE"
		color = Color(0.56, 0.86, 0.56, 1.0)
	else:
		line2 = "READY-CHECK  %d / %d  ·  AWAITING UNIT READY" % [ready_count, total]
	var text := "SURFACE COMMAND DATA UPLINK  ·  FLOOR %d\n%s" % [maxi(1, GameSession.floor_depth), line2]
	if text != _last_status_text:
		_last_status_text = text
		_status_label.text = text
		_status_label.modulate = color


func _refresh_door_state() -> void:
	# Hatch state colour: waiting (red) / ready or departing (moss green) / overridden (amber).
	if not GameSession.has_method("get_airlock_status"):
		return
	var status: Dictionary = GameSession.get_airlock_status()
	var countdown := float(status.get("countdown", 0.0))
	var override_used := bool(status.get("override", false))
	var all_ready := bool(status.get("all_ready", false))
	var state := "waiting"
	if countdown > 0.0 or all_ready:
		state = "ready"
	elif override_used:
		state = "override"
	_hatch_countdown = countdown
	_hatch_departing = countdown > 0.0
	_hatch_ring_speed = WORLD_ANIM.hatch_ring_omega(state, _hatch_departing)
	_update_door_state_audio(state, countdown)
	if state == _last_door_state:
		return
	_last_door_state = state
	var col := COL_WAITING
	_state_light_base = 0.42
	if state == "ready":
		col = COL_READY
		_state_light_base = 0.52
	elif state == "override":
		col = COL_OVERRIDE
		_state_light_base = 0.5
	_ring_mat.albedo_color = col.darkened(0.72)
	_ring_mat.emission = col
	_beacon_mat.albedo_color = col.darkened(0.72)
	_beacon_mat.emission = col
	if _state_light != null:
		_state_light.light_color = col
		_state_light.light_energy = _state_light_base
	for bl in _beacons:
		if is_instance_valid(bl):
			bl.light_color = col


## Ready-complete confirmation + departure hatch/motor cues. Guards keep repeated 0.2 s status
## refreshes from re-triggering (play_spatial_cue_once + _depart_sfx_started).
func _update_door_state_audio(state: String, countdown: float) -> void:
	if _audio == null or _audio.is_shutdown():
		return
	if countdown > 0.0:
		if not _depart_sfx_started:
			_depart_sfx_started = true
			_audio.play_spatial_cue_once("airlock:depart_door", "elevator_door_open", Vector3(0.0, 1.5, -ROOM_HALF_Z + 1.2), -3.0, 1.0, 28.0, 5.0)
			_audio.start_default_loop("elevator_motor_loop")
	elif _depart_sfx_started:
		_depart_sfx_started = false
		_audio.stop_loop("elevator_motor_loop")
	if state == "ready" and countdown <= 0.0 and _last_door_state != "ready":
		_audio.play_spatial_cue_once("airlock:ready_complete", "console_sync_confirm", Vector3(0.0, 2.0, -ROOM_HALF_Z + 1.4), -8.0, 1.0, 18.0, 3.5)


func get_spawn_points() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(spawn_points)
	return out
