extends Node3D
## Echo Descent — Surface Command Staging Hub (ROADMAP §1.1 / §5.11, ART_DIRECTION §5.3 / §11.3).
## A dim, cavernous derelict-bunker staging hall: wet concrete floor, stained concrete walls,
## rusted steel beams/columns, art-pack set dressing (hub_signal_dish, hub_console_bank,
## hub_generator, lift arch + blast door, lockers, crates, bunks, racks) and localized light
## pools around the six terminals. Everything else sits in deep shadow — the hub is safe,
## not bright. Terminals, spawn points, colliders and register_scene stay contract-compatible.

const HALL_HALF_X := 15.0
const HALL_HALF_Z := 12.0
const HALL_HEIGHT := 5.6
const WALL_T := 0.5

const ACCENT_AMBER := Color(0.92, 0.56, 0.20, 1.0)
const ACCENT_TEAL := Color(0.22, 0.62, 0.44, 1.0)
const POOL_WARM := Color(0.86, 0.80, 0.64)
const POOL_COOL := Color(0.70, 0.80, 0.70)

const ART_LIB_PATH := "res://scripts/art/asset_library.gd"
const ART_MATS_PATH := "res://scripts/art/material_library.gd"
const ART_ATMO_PATH := "res://scripts/art/atmosphere.gd"

const TERMINAL_DEFS := [
	{"type": "mic_calibration", "name": "Mic Calibration", "pos": Vector3(-11.4, 0.0, -5.2), "accent": Color(0.22, 0.62, 0.44, 1.0), "pool": Color(0.70, 0.80, 0.70)},
	{"type": "locker", "name": "Chassis & Optic Locker", "pos": Vector3(-11.4, 0.0, 5.2), "accent": Color(0.92, 0.56, 0.20, 1.0), "pool": Color(0.86, 0.80, 0.64)},
	{"type": "meta_progression", "name": "Meta-Progression", "pos": Vector3(11.4, 0.0, -5.2), "accent": Color(0.92, 0.56, 0.20, 1.0), "pool": Color(0.86, 0.80, 0.64)},
	{"type": "field_manual", "name": "Field Manual", "pos": Vector3(11.4, 0.0, 5.2), "accent": Color(0.22, 0.62, 0.44, 1.0), "pool": Color(0.70, 0.80, 0.70)},
	{"type": "descent_elevator", "name": "Descent Elevator", "pos": Vector3(0.0, 0.0, -10.7), "accent": Color(0.95, 0.58, 0.24, 1.0), "pool": Color(0.86, 0.80, 0.64)},
	{"type": "host_settings", "name": "Host Console", "pos": Vector3(7.6, 0.0, -10.7), "accent": Color(0.22, 0.62, 0.44, 1.0), "pool": Color(0.70, 0.80, 0.70)},
]

var spawn_points: Array[Transform3D] = []
var terminals: Array[HubTerminal] = []

var _world_root: Node3D = null
var _terminals_root: Node3D = null
var _mats: Dictionary = {}
var _seq: int = 0
var _fx_time: float = 0.0
var _flicker_lights: Array = []
var _art_lib: Script = null
var _art_mats: Script = null
var _art_atmo: Script = null


func _ready() -> void:
	_ensure_art()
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
	_build_platform()
	_build_floor_markings()
	_build_lift_lobby()
	_build_set_dressing()
	_build_signage()
	_build_lighting()
	_build_terminals()
	_build_spawn_points()

	GameSession.register_scene(self, spawn_points)


func _process(delta: float) -> void:
	if _flicker_lights.is_empty():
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
	# Dim emissives (practical markers only — never neon).
	_mats["glow_amber"] = _make_mat(Color(0.22, 0.12, 0.025), 0.4, 0.0, ACCENT_AMBER, 0.85)
	_mats["glow_teal"] = _make_mat(Color(0.03, 0.13, 0.11), 0.4, 0.0, Color(0.20, 0.60, 0.50), 0.75)
	_mats["glow_red"] = _make_mat(Color(0.2, 0.03, 0.02), 0.4, 0.0, Color(0.88, 0.14, 0.08), 0.9)
	_mats["lens_dead"] = _make_mat(Color(0.07, 0.075, 0.07), 0.45, 0.1)
	_mats["teal_panel"] = _make_mat(Color(0.03, 0.09, 0.09), 0.5, 0.35, Color(0.16, 0.46, 0.38), 0.42)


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
	# Exposed rusted roof trusses (dark silhouettes high above the pools).
	for tz in [-8.4, -4.2, 0.0, 4.2, 8.4]:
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
# Central dais (dim, not brightly lit)
# ---------------------------------------------------------------------------

func _build_platform() -> void:
	_add_mesh(_world_root, _cyl_mesh(3.7, 0.1, 40), Vector3(0, 0.05, 0), _mats["steel_dark"], "Platform")
	_add_mesh(_world_root, _cyl_mesh(3.45, 0.02, 40), Vector3(0, 0.111, 0), _mats["concrete"], "PlatformInlay")
	_add_mesh(_world_root, _torus_mesh(3.5, 3.62), Vector3(0, 0.115, 0), _mats["glow_teal"], "PlatformRingOuter")
	_add_mesh(_world_root, _torus_mesh(2.15, 2.24), Vector3(0, 0.115, 0), _mats["glow_amber"], "PlatformRingInner")
	# Dead uplink mast / beacon pedestal at the centre (visual only + small blocker).
	_add_mesh(_world_root, _cyl_mesh(0.62, 0.16, 22), Vector3(0, 0.18, 0), _mats["steel_rust"], "PedestalBase")
	_add_mesh(_world_root, _cyl_mesh(0.4, 1.5, 18), Vector3(0, 1.0, 0), _mats["steel_dark"], "PedestalColumn")
	_add_mesh(_world_root, _cyl_mesh(0.56, 0.1, 22), Vector3(0, 1.8, 0), _mats["steel_rust"], "PedestalCap")
	_add_mesh(_world_root, _torus_mesh(0.46, 0.52), Vector3(0, 1.86, 0), _mats["steel"], "PedestalRing")
	_add_mesh(_world_root, _sphere_mesh(0.13), Vector3(0, 2.08, 0), _mats["glow_red"], "BeaconOrb")
	_add_box(_world_root, "AntennaMast", Vector3(0, 2.72, 0), Vector3(0.06, 1.15, 0.06), _mats["steel_dark"], false)
	_add_blocker(_world_root, "PedestalBlock", Vector3(0, 0.9, 0), Vector3(0.95, 1.8, 0.95))


func _build_floor_markings() -> void:
	var amber: Material = _mats["glow_amber"]
	var hazard: Material = _mats["hazard"]
	# Single dim amber guide strip from the dais toward the descent lift (worn floor marking).
	_add_box(_world_root, "GuideLift", Vector3(0, 0.014, -7.0), Vector3(0.16, 0.024, 5.4), amber, false)
	_add_box(_world_root, "GuideLiftTip", Vector3(0, 0.014, -9.85), Vector3(1.6, 0.024, 0.14), amber, false)
	# Faded hazard threshold in front of the lift arch.
	_add_box(_world_root, "LiftHazard", Vector3(0, 0.016, -10.05), Vector3(3.4, 0.026, 0.5), hazard, false)
	# Very short dim floor markers leading toward the side terminal banks (paint, not neon).
	for sx in [-1.0, 1.0]:
		_add_box(_world_root, "GuideSide", Vector3(sx * 6.3, 0.012, -5.2 if sx > 0.0 else 5.2), Vector3(2.4, 0.02, 0.12), _mats["teal_panel"], false)
		_add_box(_world_root, "GuideSide2", Vector3(sx * 6.3, 0.012, 5.2 if sx > 0.0 else -5.2), Vector3(2.4, 0.02, 0.12), _mats["teal_panel"], false)
	# Oil / water puddles on the wet floor.
	for pv in [Vector3(-6.4, 0.012, 2.2), Vector3(5.8, 0.012, -2.6), Vector3(-2.4, 0.012, 8.6), Vector3(8.2, 0.012, 6.8), Vector3(-9.2, 0.012, -8.2), Vector3(2.8, 0.012, -7.4)]:
		var pp: Vector3 = pv
		var pm := CylinderMesh.new()
		pm.top_radius = 0.62
		pm.bottom_radius = 0.62
		pm.height = 0.012
		pm.radial_segments = 14
		_add_mesh(_world_root, pm, pp, _mats["puddle"], "Puddle")
	# Scattered moss clumps at wall bases / column feet.
	for mv in [Vector3(-14.2, 0.0, -11.2), Vector3(-14.25, 0.0, 11.3), Vector3(14.2, 0.0, 11.2), Vector3(14.25, 0.0, -11.25), Vector3(-14.4, 0.0, 0.9), Vector3(14.4, 0.0, -0.8), Vector3(-1.2, 0.0, -11.5), Vector3(11.6, 0.0, 11.5)]:
		var mp: Vector3 = mv
		var sm := SphereMesh.new()
		sm.radius = 0.34
		sm.height = 0.3
		sm.radial_segments = 10
		sm.rings = 5
		var mmi := _add_mesh(_world_root, sm, Vector3(mp.x, 0.09, mp.z), _mats["moss"], "Moss")
		mmi.scale = Vector3(1.0, 0.45, 1.0)


# ---------------------------------------------------------------------------
# Descent lift lobby at the north wall (art pack arch + closed blast door)
# ---------------------------------------------------------------------------

func _build_lift_lobby() -> void:
	var z_wall: float = -HALL_HALF_Z
	var arch := _add_art(_world_root, "elevator_arch", Vector3(0, 0, z_wall + 0.62), PI, 1.06, "LiftArch")
	if arch != null:
		# Dim teal ring by default; the terminal in front carries the interaction.
		_replace_model_mat(arch, "E_Cyan", _make_mat(Color(0.04, 0.15, 0.14), 0.35, 0.0, Color(0.20, 0.62, 0.54), 0.95))
		_replace_model_mat(arch, "E_Amber", _make_mat(Color(0.18, 0.1, 0.03), 0.35, 0.0, ACCENT_AMBER, 0.8))
		_replace_model_mat(arch, "E_Red", _make_mat(Color(0.16, 0.03, 0.02), 0.35, 0.0, Color(0.88, 0.14, 0.08), 0.45))
		var door := _add_art(_world_root, "blast_door", Vector3(0, 1.42 * 0.8, z_wall + 0.5), PI, 0.8, "LiftDoor")
		if door != null:
			_replace_model_mat(door, "E_Red", _make_mat(Color(0.16, 0.03, 0.02), 0.35, 0.0, Color(0.88, 0.14, 0.08), 0.5))
	else:
		# Primitive fallback lift frame.
		_add_box(_world_root, "LiftFrameL", Vector3(-1.72, 1.7, z_wall + 0.16), Vector3(0.34, 3.4, 0.34), _mats["steel_rust"], false)
		_add_box(_world_root, "LiftFrameR", Vector3(1.72, 1.7, z_wall + 0.16), Vector3(0.34, 3.4, 0.34), _mats["steel_rust"], false)
		_add_box(_world_root, "LiftFrameTop", Vector3(0, 3.5, z_wall + 0.16), Vector3(3.8, 0.36, 0.36), _mats["steel_rust"], false)
		_add_box(_world_root, "LiftSlab", Vector3(0, 1.6, z_wall + 0.08), Vector3(3.0, 3.2, 0.14), _mats["steel_dark"], false)
		_add_box(_world_root, "LiftSeam", Vector3(0, 1.6, z_wall + 0.16), Vector3(0.06, 3.1, 0.04), _mats["steel"], false)
		_add_box(_world_root, "LiftGlowL", Vector3(-0.9, 1.55, z_wall + 0.17), Vector3(0.1, 2.7, 0.03), _mats["glow_amber"], false)
		_add_box(_world_root, "LiftGlowR", Vector3(0.9, 1.55, z_wall + 0.17), Vector3(0.1, 2.7, 0.03), _mats["glow_amber"], false)
	_add_label(_world_root, "DESCENT LIFT  ·  FLOOR 1+", Vector3(0, 4.08, z_wall + 0.06), 0.0, 54, 0.0068, Color(0.82, 0.68, 0.42, 1.0), 16, "LiftSign")


# ---------------------------------------------------------------------------
# Set dressing (art pack hub hero props + kit props; all off the main walking lanes)
# ---------------------------------------------------------------------------

func _build_set_dressing() -> void:
	# --- Signal dish in the north-west corner pool ---
	var dish := _add_art(_world_root, "hub_signal_dish", Vector3(-12.1, 0, -9.2), -0.55, 1.05, "SignalDish")
	if dish == null:
		_add_box(_world_root, "DishFallback", Vector3(-12.1, 0.8, -9.2), Vector3(1.6, 1.6, 1.6), _mats["steel_dark"], false)
	_add_blocker(_world_root, "DishBlock", Vector3(-12.1, 0.85, -9.2), Vector3(1.9, 1.7, 1.8))

	# --- Command stations: hub_console_bank pair against the south wall ---
	for sx in [-1.0, 1.0]:
		var bank_pos := Vector3(sx * 8.7, 0.0, 10.85)
		var bank := _add_art(_world_root, "hub_console_bank", bank_pos, 0.0, 0.96, "CommandBank")
		if bank != null:
			_replace_model_mat(bank, "Screen", _make_mat(Color(0.03, 0.1, 0.075), 0.3, 0.0, ACCENT_TEAL, 0.85))
		else:
			_add_box(_world_root, "BankFallback", bank_pos + Vector3(0, 0.85, 0), Vector3(2.6, 1.7, 1.1), _mats["steel_dark"], false)
		_add_blocker(_world_root, "BankBlock", bank_pos + Vector3(0, 0.85, 0), Vector3(2.55, 1.7, 1.1))

	# --- Generator pair on the east wall (amber spill pool) ---
	for gz in [1.0, -2.6]:
		var gpos := Vector3(13.62, 0.0, gz)
		var gen := _add_art(_world_root, "hub_generator", gpos, -PI * 0.5, 1.0, "Generator")
		if gen == null:
			_add_box(_world_root, "GenFallback", gpos + Vector3(0, 0.83, 0), Vector3(1.3, 1.66, 2.0), _mats["steel_dark"], false)
		_add_blocker(_world_root, "GenBlock", gpos + Vector3(0, 0.83, 0), Vector3(1.3, 1.66, 2.05))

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
	for fp in [Vector3(-9, 0, -6), Vector3(9, 0, -6), Vector3(-9, 0, 6), Vector3(9, 0, 6), Vector3(0, 0, -2.4), Vector3(0, 0, 3.4)]:
		var fpos2: Vector3 = fp
		var fx := _add_art(_world_root, "ceiling_light", Vector3(fpos2.x, HALL_HEIGHT - 0.03, fpos2.z), 0.0, 0.95, "DeadFixture")
		if fx != null:
			_replace_model_mat(fx, "E_White", dead_lens)


# ---------------------------------------------------------------------------
# Signage
# ---------------------------------------------------------------------------

func _build_signage() -> void:
	var panel_z: float = HALL_HALF_Z - 0.08
	# Compact, split mission banner (reads cleanly from the overview spawn without clipping at the
	# frame edges, and stays well inside the HUD safe area).
	# Raised so all three lines sit above the pedestal/mast silhouette when viewed from the hall.
	_add_box(_world_root, "SignBacking", Vector3(0, 4.25, panel_z), Vector3(11.4, 2.2, 0.1), _make_mat(Color(0.035, 0.05, 0.06), 0.6, 0.4), false)
	_add_box(_world_root, "SignEdgeTop", Vector3(0, 5.39, panel_z - 0.07), Vector3(11.6, 0.05, 0.05), _mats["glow_amber"], false)
	_add_box(_world_root, "SignEdgeBottom", Vector3(0, 3.11, panel_z - 0.07), Vector3(11.6, 0.05, 0.05), _mats["glow_teal"], false)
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
	sp.transform = Transform3D(Basis.looking_at(dirv.normalized(), Vector3.UP), pos)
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
	_add_box(_world_root, "PoolLens", Vector3(pos.x, HALL_HEIGHT - 0.175, pos.z), Vector3(0.2, 0.03, 0.2), _make_mat(pool_col.darkened(0.72), 0.45, 0.0, pool_col, 0.5), false)


func _build_lighting() -> void:
	# Weak, non-shadowed set-piece practicals (0.34-0.9 energy omnis, 1.35-1.5 spot pools, 4-8.6 m
	# range): readable silhouettes and pools in deep shadow, never bright overall lighting.
	# Central dais: weak teal wash on the beacon pedestal and floor rings.
	_add_light(_world_root, Vector3(0, 2.7, 0), Color(0.52, 0.68, 0.62), 0.62, 8.6, "DaisGlow", 1.75)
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
	var xs: Array[float] = [-4.5, -1.5, 1.5, 4.5]
	var zs: Array[float] = [5.2, 7.6]
	for z in zs:
		for x in xs:
			var pos := Vector3(x, 0.05, z)
			var dir := Vector3(-x, 0.0, -z).normalized()
			spawn_points.append(Transform3D(Basis.looking_at(dir, Vector3.UP), pos))


func get_spawn_points() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(spawn_points)
	return out
