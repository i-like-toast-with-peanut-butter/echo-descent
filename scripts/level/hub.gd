extends Node3D
## Echo Descent — Surface Command Staging Hub (ROADMAP §1.1 / §5.11).
## Fully built at runtime: one large atmospheric hall (30 x 24 m, 5 m tall),
## six HubTerminal interactables, ambient/colored lighting, props and 8 spawn points.

const HALL_HALF_X := 15.0
const HALL_HALF_Z := 12.0
const HALL_HEIGHT := 5.0
const WALL_T := 0.5

const ACCENT_CYAN := Color(0.2, 0.85, 1.0, 1.0)
const ACCENT_AMBER := Color(1.0, 0.62, 0.18, 1.0)
const ACCENT_VIOLET := Color(0.58, 0.5, 1.0, 1.0)
const ACCENT_GREEN := Color(0.3, 1.0, 0.6, 1.0)
const ACCENT_BLUE := Color(0.35, 0.62, 1.0, 1.0)
const ACCENT_RED := Color(1.0, 0.34, 0.4, 1.0)

const TERMINAL_DEFS := [
	{"type": "mic_calibration", "name": "Mic Calibration", "pos": Vector3(-11.4, 0.0, -5.2), "accent": Color(0.2, 0.85, 1.0, 1.0)},
	{"type": "locker", "name": "Suit & Visor Locker", "pos": Vector3(-11.4, 0.0, 5.2), "accent": Color(0.58, 0.5, 1.0, 1.0)},
	{"type": "meta_progression", "name": "Meta-Progression", "pos": Vector3(11.4, 0.0, -5.2), "accent": Color(0.3, 1.0, 0.6, 1.0)},
	{"type": "field_manual", "name": "Field Manual", "pos": Vector3(11.4, 0.0, 5.2), "accent": Color(0.35, 0.62, 1.0, 1.0)},
	{"type": "descent_elevator", "name": "Descent Elevator", "pos": Vector3(0.0, 0.0, -10.7), "accent": Color(1.0, 0.62, 0.18, 1.0)},
	{"type": "host_settings", "name": "Host Console", "pos": Vector3(7.6, 0.0, -10.7), "accent": Color(1.0, 0.34, 0.4, 1.0)},
]

var spawn_points: Array[Transform3D] = []
var terminals: Array[HubTerminal] = []

var _world_root: Node3D = null
var _terminals_root: Node3D = null
var _mats: Dictionary = {}
var _seq: int = 0


func _ready() -> void:
	_build_palette()
	_world_root = Node3D.new()
	_world_root.name = "World"
	add_child(_world_root)
	_terminals_root = Node3D.new()
	_terminals_root.name = "Terminals"
	add_child(_terminals_root)

	_build_environment()
	_build_shell()
	_build_wall_trim()
	_build_platform()
	_build_floor_guides()
	_build_props()
	_build_signage()
	_build_lighting()
	_build_terminals()
	_build_spawn_points()

	GameSession.register_scene(self, spawn_points)


# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------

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


func _build_palette() -> void:
	_mats = {
		"floor": _make_mat(Color(0.13, 0.15, 0.18), 0.82, 0.2),
		"floor_plate": _make_mat(Color(0.19, 0.22, 0.26), 0.55, 0.45),
		"wall": _make_mat(Color(0.16, 0.19, 0.23), 0.86, 0.1),
		"wall_dark": _make_mat(Color(0.075, 0.09, 0.115), 0.75, 0.25),
		"ceiling": _make_mat(Color(0.065, 0.08, 0.1), 0.9, 0.05),
		"steel": _make_mat(Color(0.3, 0.35, 0.4), 0.36, 0.78),
		"steel_dark": _make_mat(Color(0.11, 0.13, 0.16), 0.45, 0.68),
		"crate": _make_mat(Color(0.3, 0.24, 0.15), 0.72, 0.2),
		"crate_trim": _make_mat(Color(0.44, 0.37, 0.22), 0.5, 0.55),
		"panel": _make_mat(Color(0.055, 0.085, 0.12), 0.5, 0.4, Color(0.05, 0.18, 0.3), 0.45),
		"strip_cyan": _make_mat(Color(0.05, 0.16, 0.2), 0.3, 0.1, Color(0.2, 0.85, 1.0), 2.6),
		"strip_amber": _make_mat(Color(0.2, 0.12, 0.03), 0.3, 0.1, Color(1.0, 0.62, 0.18), 2.6),
		"strip_dim": _make_mat(Color(0.04, 0.12, 0.17), 0.3, 0.1, Color(0.2, 0.72, 0.95), 1.15),
		"strip_green": _make_mat(Color(0.03, 0.14, 0.08), 0.3, 0.1, Color(0.3, 1.0, 0.6), 2.2),
		"glow_core": _make_mat(Color(0.4, 0.85, 1.0), 0.2, 0.0, Color(0.4, 0.9, 1.0), 3.2),
		"fixture": _make_mat(Color(0.55, 0.65, 0.8), 0.4, 0.0, Color(0.66, 0.8, 1.0), 2.4),
		"hazard": _make_mat(Color(0.55, 0.42, 0.08), 0.5, 0.2, Color(1.0, 0.72, 0.15), 0.85),
	}


# ---------------------------------------------------------------------------
# Primitive helpers
# ---------------------------------------------------------------------------

func _add_box(parent: Node3D, base_name: String, pos: Vector3, size: Vector3, mat: Material, collide: bool = true, rot: Vector3 = Vector3.ZERO) -> Node3D:
	_seq += 1
	var node: Node3D
	if collide:
		var sb := StaticBody3D.new()
		sb.collision_layer = GameConfig.COLLISION_WORLD
		sb.collision_mask = 0
		node = sb
	else:
		node = Node3D.new()
	node.name = "%s_%03d" % [base_name, _seq]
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


func _add_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, base_name: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	_seq += 1
	var mi := MeshInstance3D.new()
	mi.name = "%s_%03d" % [base_name, _seq]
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
	tm.ring_segments = 8
	return tm


func _sphere_mesh(radius: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 24
	sm.rings = 12
	return sm


func _add_label(parent: Node3D, text: String, pos: Vector3, rot_y: float, font_size: int, pixel_size: float, color: Color, outline_size: int = 16, base_name: String = "Label", billboard: bool = false) -> Label3D:
	_seq += 1
	var lb := Label3D.new()
	lb.name = "%s_%03d" % [base_name, _seq]
	lb.text = text
	lb.position = pos
	lb.rotation.y = rot_y
	lb.font_size = font_size
	lb.pixel_size = pixel_size
	lb.modulate = color
	lb.outline_size = outline_size
	lb.outline_modulate = Color(0.01, 0.025, 0.05, 1.0)
	lb.shaded = false
	lb.double_sided = false
	if billboard:
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(lb)
	return lb


func _add_light(parent: Node3D, pos: Vector3, color: Color, energy: float, light_range: float, base_name: String = "Light") -> OmniLight3D:
	_seq += 1
	var l := OmniLight3D.new()
	l.name = "%s_%03d" % [base_name, _seq]
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	l.omni_attenuation = 1.15
	l.shadow_enabled = false
	parent.add_child(l)
	return l


# ---------------------------------------------------------------------------
# Environment
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.018, 0.028)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.52, 0.68)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.12
	var we := WorldEnvironment.new()
	we.name = "HubEnvironment"
	we.environment = env
	add_child(we)


# ---------------------------------------------------------------------------
# Shell (floor, ceiling, walls)
# ---------------------------------------------------------------------------

func _build_shell() -> void:
	var f: Material = _mats["floor"]
	var w: Material = _mats["wall"]
	var c: Material = _mats["ceiling"]
	# Floor + ceiling (top of floor at y=0, bottom of ceiling at y=5).
	_add_box(_world_root, "Floor", Vector3(0, -0.25, 0), Vector3(HALL_HALF_X * 2.0, 0.5, HALL_HALF_Z * 2.0), f)
	_add_box(_world_root, "Ceiling", Vector3(0, HALL_HEIGHT + 0.25, 0), Vector3(HALL_HALF_X * 2.0, 0.5, HALL_HALF_Z * 2.0), c)
	# Perimeter walls (0.5 m thick, sitting just outside the 30 x 24 interior).
	_add_box(_world_root, "WallNorth", Vector3(0, HALL_HEIGHT * 0.5, -(HALL_HALF_Z + WALL_T * 0.5)), Vector3(HALL_HALF_X * 2.0 + WALL_T, HALL_HEIGHT, WALL_T), w)
	_add_box(_world_root, "WallSouth", Vector3(0, HALL_HEIGHT * 0.5, HALL_HALF_Z + WALL_T * 0.5), Vector3(HALL_HALF_X * 2.0 + WALL_T, HALL_HEIGHT, WALL_T), w)
	_add_box(_world_root, "WallWest", Vector3(-(HALL_HALF_X + WALL_T * 0.5), HALL_HEIGHT * 0.5, 0), Vector3(WALL_T, HALL_HEIGHT, HALL_HALF_Z * 2.0), w)
	_add_box(_world_root, "WallEast", Vector3(HALL_HALF_X + WALL_T * 0.5, HALL_HEIGHT * 0.5, 0), Vector3(WALL_T, HALL_HEIGHT, HALL_HALF_Z * 2.0), w)

	# Corner structural columns (collidable, tucked into the corners).
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(_world_root, "Column", Vector3(sx * (HALL_HALF_X - 0.62), HALL_HEIGHT * 0.5, sz * (HALL_HALF_Z - 0.65)), Vector3(0.85, HALL_HEIGHT, 0.85), _mats["steel_dark"])
			_add_box(_world_root, "ColumnGlow", Vector3(sx * (HALL_HALF_X - 1.06), 2.4, sz * (HALL_HALF_Z - 1.1)), Vector3(0.05, 3.2, 0.05), _mats["strip_dim"], false)

	# Ceiling beams (decorative, above head height).
	for bz in [-6.0, 0.0, 6.0]:
		_add_box(_world_root, "BeamX", Vector3(0, HALL_HEIGHT - 0.28, bz), Vector3(HALL_HALF_X * 2.0 - 0.4, 0.34, 0.42), _mats["steel_dark"], false)
	_add_box(_world_root, "BeamZ", Vector3(0, HALL_HEIGHT - 0.52, 0), Vector3(0.42, 0.24, HALL_HALF_Z * 2.0 - 0.4), _mats["steel_dark"], false)


func _build_wall_trim() -> void:
	var dusky: Material = _mats["wall_dark"]
	var steel: Material = _mats["steel"]
	var cyan: Material = _mats["strip_cyan"]
	var dim: Material = _mats["strip_dim"]
	var h := HALL_HEIGHT
	# Wainscot band.
	_add_box(_world_root, "WainscotN", Vector3(0, 0.6, -HALL_HALF_Z + 0.05), Vector3(HALL_HALF_X * 2.0 - 0.4, 1.2, 0.1), dusky, false)
	_add_box(_world_root, "WainscotS", Vector3(0, 0.6, HALL_HALF_Z - 0.05), Vector3(HALL_HALF_X * 2.0 - 0.4, 1.2, 0.1), dusky, false)
	_add_box(_world_root, "WainscotW", Vector3(-HALL_HALF_X + 0.05, 0.6, 0), Vector3(0.1, 1.2, HALL_HALF_Z * 2.0 - 0.4), dusky, false)
	_add_box(_world_root, "WainscotE", Vector3(HALL_HALF_X - 0.05, 0.6, 0), Vector3(0.1, 1.2, HALL_HALF_Z * 2.0 - 0.4), dusky, false)
	# Mid-height steel rail.
	_add_box(_world_root, "RailN", Vector3(0, 2.35, -HALL_HALF_Z + 0.06), Vector3(HALL_HALF_X * 2.0 - 0.4, 0.12, 0.12), steel, false)
	_add_box(_world_root, "RailS", Vector3(0, 2.35, HALL_HALF_Z - 0.06), Vector3(HALL_HALF_X * 2.0 - 0.4, 0.12, 0.12), steel, false)
	_add_box(_world_root, "RailW", Vector3(-HALL_HALF_X + 0.06, 2.35, 0), Vector3(0.12, 0.12, HALL_HALF_Z * 2.0 - 0.4), steel, false)
	_add_box(_world_root, "RailE", Vector3(HALL_HALF_X - 0.06, 2.35, 0), Vector3(0.12, 0.12, HALL_HALF_Z * 2.0 - 0.4), steel, false)
	# Emissive ceiling coves.
	_add_box(_world_root, "CoveN", Vector3(0, h - 0.42, -HALL_HALF_Z + 0.05), Vector3(HALL_HALF_X * 2.0 - 0.9, 0.14, 0.08), cyan, false)
	_add_box(_world_root, "CoveS", Vector3(0, h - 0.42, HALL_HALF_Z - 0.05), Vector3(HALL_HALF_X * 2.0 - 0.9, 0.14, 0.08), cyan, false)
	_add_box(_world_root, "CoveW", Vector3(-HALL_HALF_X + 0.05, h - 0.42, 0), Vector3(0.08, 0.14, HALL_HALF_Z * 2.0 - 1.6), cyan, false)
	_add_box(_world_root, "CoveE", Vector3(HALL_HALF_X - 0.05, h - 0.42, 0), Vector3(0.08, 0.14, HALL_HALF_Z * 2.0 - 1.6), cyan, false)
	# Vertical wall light bars.
	for vx in [-12.2, -4.4, 4.4, 12.2]:
		_add_box(_world_root, "VBernN", Vector3(vx, 2.55, -HALL_HALF_Z + 0.06), Vector3(0.14, 2.5, 0.07), dim, false)
	_add_box(_world_root, "VBarW", Vector3(-HALL_HALF_X + 0.06, 2.55, -9.3), Vector3(0.07, 2.5, 0.14), dim, false)
	_add_box(_world_root, "VBarW2", Vector3(-HALL_HALF_X + 0.06, 2.55, 9.3), Vector3(0.07, 2.5, 0.14), dim, false)
	_add_box(_world_root, "VBarE", Vector3(HALL_HALF_X - 0.06, 2.55, -9.3), Vector3(0.07, 2.5, 0.14), dim, false)
	_add_box(_world_root, "VBarE2", Vector3(HALL_HALF_X - 0.06, 2.55, 9.3), Vector3(0.07, 2.5, 0.14), dim, false)


# ---------------------------------------------------------------------------
# Central platform / holographic beacon
# ---------------------------------------------------------------------------

func _build_platform() -> void:
	var center := Vector3(0, 0, 0)
	_add_mesh(_world_root, _cyl_mesh(4.2, 0.1, 40), Vector3(center.x, 0.05, center.z), _mats["floor_plate"], "Platform")
	_add_mesh(_world_root, _torus_mesh(3.92, 4.16), Vector3(center.x, 0.115, center.z), _mats["strip_cyan"], "PlatformRingOuter")
	_add_mesh(_world_root, _torus_mesh(2.3, 2.4), Vector3(center.x, 0.115, center.z), _mats["strip_dim"], "PlatformRingInner")
	# A painted spoke cross on the platform.
	_add_box_mesh(_world_root, Vector3(8.0, 0.012, 0.22), Vector3(0, 0.112, 0), _mats["steel_dark"], "PlatformSpoke")
	_add_box_mesh(_world_root, Vector3(0.22, 0.012, 8.0), Vector3(0, 0.112, 0), _mats["steel_dark"], "PlatformSpokeCross")

	# Central beacon pedestal (visual only).
	_add_mesh(_world_root, _cyl_mesh(0.62, 0.14, 24), Vector3(0, 0.17, 0), _mats["steel"], "PedestalBase")
	_add_mesh(_world_root, _cyl_mesh(0.42, 1.05, 20), Vector3(0, 0.75, 0), _mats["steel_dark"], "PedestalColumn")
	_add_mesh(_world_root, _cyl_mesh(0.58, 0.08, 24), Vector3(0, 1.31, 0), _mats["steel"], "PedestalCap")
	_add_mesh(_world_root, _torus_mesh(0.46, 0.52), Vector3(0, 1.36, 0), _mats["strip_cyan"], "PedestalRingLow")
	_add_mesh(_world_root, _sphere_mesh(0.3), Vector3(0, 1.72, 0), _mats["glow_core"], "BeaconOrb")
	var ring_a := _add_mesh(_world_root, _torus_mesh(0.48, 0.53), Vector3(0, 1.72, 0), _mats["strip_cyan"], "OrbitRingA")
	ring_a.rotation = Vector3(deg_to_rad(68.0), 0.0, 0.0)
	var ring_b := _add_mesh(_world_root, _torus_mesh(0.58, 0.62), Vector3(0, 1.72, 0), _mats["strip_dim"], "OrbitRingB")
	ring_b.rotation = Vector3(deg_to_rad(68.0), 0.0, deg_to_rad(62.0))
	_add_light(_world_root, Vector3(0, 2.1, 0), Color(0.35, 0.85, 1.0), 2.0, 12.0, "BeaconLight")


func _build_floor_guides() -> void:
	var amber: Material = _mats["strip_amber"]
	var dim: Material = _mats["strip_dim"]
	# Amber path from the platform to the Descent Elevator.
	_add_box(_world_root, "GuideElevator", Vector3(0, 0.012, -7.35), Vector3(0.24, 0.024, 6.2), amber, false)
	# Dim cyan branches to each side terminal.
	_add_box(_world_root, "GuideMic", Vector3(-8.35, 0.012, -5.2), Vector3(4.3, 0.02, 0.16), dim, false)
	_add_box(_world_root, "GuideLocker", Vector3(-8.35, 0.012, 5.2), Vector3(4.3, 0.02, 0.16), dim, false)
	_add_box(_world_root, "GuideMeta", Vector3(8.35, 0.012, -5.2), Vector3(4.3, 0.02, 0.16), dim, false)
	_add_box(_world_root, "GuideManual", Vector3(8.35, 0.012, 5.2), Vector3(4.3, 0.02, 0.16), dim, false)
	_add_box(_world_root, "GuideHost", Vector3(7.6, 0.012, -7.2), Vector3(0.16, 0.02, 5.0), dim, false)
	# Centre guide toward the spawn rows.
	_add_box(_world_root, "GuideSpawns", Vector3(0, 0.012, 7.1), Vector3(0.24, 0.02, 5.2), dim, false)
	# Threshold landing markers in front of the elevator.
	_add_box(_world_root, "ElevatorThreshold", Vector3(0, 0.014, -9.55), Vector3(4.6, 0.028, 0.18), amber, false)
	_add_box(_world_root, "ElevatorLaneL", Vector3(-2.25, 0.012, -7.6), Vector3(0.12, 0.02, 4.1), dim, false)
	_add_box(_world_root, "ElevatorLaneR", Vector3(2.25, 0.012, -7.6), Vector3(0.12, 0.02, 4.1), dim, false)


func _add_crate(pos: Vector3, size: Vector3, with_bands: bool = true) -> void:
	_add_box(_world_root, "Crate", pos, size, _mats["crate"])
	if with_bands:
		var band_h := 0.09
		var band_y := pos.y + size.y * 0.5 - 0.14
		_add_box(_world_root, "CrateBand", Vector3(pos.x, band_y, pos.z), Vector3(size.x + 0.04, band_h, size.z + 0.04), _mats["crate_trim"], false)
		_add_box(_world_root, "CrateBandLow", Vector3(pos.x, pos.y - size.y * 0.5 + 0.14, pos.z), Vector3(size.x + 0.04, band_h, size.z + 0.04), _mats["crate_trim"], false)


func _add_wall_console(pos: Vector3, width: float) -> void:
	# Decorative console bank against a wall; front faces -Z.
	_add_box(_world_root, "ConsoleBank", pos, Vector3(width, 1.0, 0.8), _mats["steel_dark"])
	_add_box(_world_root, "ConsoleTop", Vector3(pos.x, pos.y + 0.53, pos.z - 0.05), Vector3(width + 0.08, 0.07, 0.92), _mats["steel"], false)
	var screen := _add_box(_world_root, "ConsoleScreen", Vector3(pos.x, pos.y + 0.42, pos.z - 0.42), Vector3(width - 0.5, 0.34, 0.04), _mats["strip_green"], false, Vector3(deg_to_rad(-12.0), 0, 0))
	screen.name = "%s_s" % screen.name
	_add_box(_world_root, "ConsoleGlow", Vector3(pos.x, pos.y - 0.38, pos.z - 0.42), Vector3(width - 0.3, 0.05, 0.03), _mats["strip_dim"], false)


func _build_props() -> void:
	# Crate stacks tucked against side walls.
	_add_crate(Vector3(-14.0, 0.55, 6.2), Vector3(1.5, 1.1, 1.3))
	_add_crate(Vector3(-14.0, 1.4, 6.25), Vector3(0.95, 0.6, 0.9))
	_add_crate(Vector3(-14.05, 0.45, -6.3), Vector3(1.4, 0.9, 1.2))
	_add_crate(Vector3(14.0, 0.55, -6.4), Vector3(1.5, 1.1, 1.3))
	_add_crate(Vector3(14.0, 1.38, -6.35), Vector3(0.9, 0.55, 0.9))
	_add_crate(Vector3(14.05, 0.45, 6.3), Vector3(1.4, 0.9, 1.2))
	# Crates along the south wall, either side of the spawn rows.
	_add_crate(Vector3(-6.0, 0.45, 11.3), Vector3(1.6, 0.9, 1.0))
	_add_crate(Vector3(-4.3, 0.32, 11.35), Vector3(0.9, 0.64, 0.9))
	_add_crate(Vector3(6.0, 0.45, 11.3), Vector3(1.6, 0.9, 1.0))
	_add_crate(Vector3(6.0, 1.15, 11.3), Vector3(0.95, 0.5, 0.85))
	# Decorative console banks on the south wall.
	_add_wall_console(Vector3(-10.2, 0.5, 11.3), 2.8)
	_add_wall_console(Vector3(10.2, 0.5, 11.3), 2.8)

	# Descent elevator door frame on the north wall behind the Descent Elevator terminal.
	var door_z := -HALL_HALF_Z + 0.1
	_add_box(_world_root, "ElevatorDoor", Vector3(0, 1.72, door_z - 0.02), Vector3(3.0, 3.44, 0.14), _mats["steel_dark"], false)
	_add_box(_world_root, "ElevatorDoorSeam", Vector3(0, 1.72, door_z + 0.06), Vector3(0.06, 3.3, 0.03), _mats["steel"], false)
	_add_box(_world_root, "ElevatorDoorGlowL", Vector3(-0.75, 1.72, door_z + 0.06), Vector3(0.12, 3.1, 0.04), _mats["strip_amber"], false)
	_add_box(_world_root, "ElevatorDoorGlowR", Vector3(0.75, 1.72, door_z + 0.06), Vector3(0.12, 3.1, 0.04), _mats["strip_amber"], false)
	_add_box(_world_root, "ElevatorFrameL", Vector3(-1.72, 1.9, door_z + 0.06), Vector3(0.34, 3.8, 0.34), _mats["steel"], false)
	_add_box(_world_root, "ElevatorFrameR", Vector3(1.72, 1.9, door_z + 0.06), Vector3(0.34, 3.8, 0.34), _mats["steel"], false)
	_add_box(_world_root, "ElevatorFrameTop", Vector3(0, 3.92, door_z + 0.06), Vector3(3.8, 0.36, 0.36), _mats["steel"], false)
	_add_box(_world_root, "ElevatorHazardL", Vector3(-1.3, 0.32, door_z + 0.07), Vector3(0.38, 0.6, 0.03), _mats["hazard"], false)
	_add_box(_world_root, "ElevatorHazardR", Vector3(1.3, 0.32, door_z + 0.07), Vector3(0.38, 0.6, 0.03), _mats["hazard"], false)

	# Host Console terminal gets a small databank rack next to it.
	_add_box(_world_root, "HostRack", Vector3(9.9, 0.95, -11.35), Vector3(1.1, 1.9, 0.7), _mats["steel_dark"])
	for i in 4:
		_add_box(_world_root, "HostRackLed", Vector3(9.9, 1.45 - float(i) * 0.28, -10.98), Vector3(0.8, 0.05, 0.03), _mats["strip_cyan" if i % 2 == 0 else "strip_amber"], false)


# ---------------------------------------------------------------------------
# Signage
# ---------------------------------------------------------------------------

func _build_signage() -> void:
	# Large backlit sign on the south wall.
	var panel_z := HALL_HALF_Z - 0.08
	_add_box(_world_root, "SignBacking", Vector3(0, 3.72, panel_z), Vector3(24.0, 2.2, 0.1), _mats["panel"], false)
	_add_box(_world_root, "SignEdgeTop", Vector3(0, 4.86, panel_z - 0.07), Vector3(24.2, 0.07, 0.06), _mats["strip_cyan"], false)
	_add_box(_world_root, "SignEdgeBottom", Vector3(0, 2.58, panel_z - 0.07), Vector3(24.2, 0.07, 0.06), _mats["strip_cyan"], false)
	_add_label(_world_root, "SURFACE COMMAND — STAGING HUB", Vector3(0, 3.86, panel_z - 0.1), PI, 128, 0.008, Color(0.8, 0.94, 1.0, 1.0), 22, "SignTitle")
	_add_label(_world_root, "ECHO DESCENT  ·  8-OPERATOR CO-OP DESCENT LOBBY  ·  ALL TERMINALS ONLINE", Vector3(0, 2.94, panel_z - 0.1), PI, 40, 0.0078, Color(0.48, 0.72, 0.9, 1.0), 14, "SignSub")

	# Elevator header above the north door.
	_add_label(_world_root, "DESCENT ELEVATOR", Vector3(0, 4.4, -HALL_HALF_Z + 0.12), 0.0, 56, 0.007, Color(1.0, 0.72, 0.3, 1.0), 16, "ElevatorSign")

	# Wall section titles.
	_add_label(_world_root, "CREW SERVICES", Vector3(-HALL_HALF_X + 0.12, 4.1, 0), PI * 0.5, 64, 0.0065, Color(0.42, 0.74, 0.92, 1.0), 16, "WallSignW")
	_add_label(_world_root, "RUN SYSTEMS", Vector3(HALL_HALF_X - 0.12, 4.1, 0), -PI * 0.5, 64, 0.0065, Color(0.42, 0.92, 0.68, 1.0), 16, "WallSignE")


# ---------------------------------------------------------------------------
# Lighting
# ---------------------------------------------------------------------------

func _build_lighting() -> void:
	var cool := Color(0.64, 0.76, 0.95)
	for lx in [-9.0, 0.0, 9.0]:
		for lz in [-6.2, 6.2]:
			_add_light(_world_root, Vector3(lx, 4.35, lz), cool, 1.25, 18.0, "CeilingLight")
			_add_box_mesh(_world_root, Vector3(2.6, 0.08, 0.6), Vector3(lx, HALL_HEIGHT - 0.06, lz), _mats["fixture"], "Fixture")
	# Warm accent washes near the side walls to break up the blue.
	_add_light(_world_root, Vector3(-12.5, 3.6, 0.0), Color(1.0, 0.66, 0.38), 1.0, 11.0, "WarmWashW")
	_add_light(_world_root, Vector3(12.5, 3.6, 0.0), Color(0.5, 0.95, 0.72), 1.0, 11.0, "WarmWashE")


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
		term.transform = Transform3D(Basis.looking_at(toward.normalized(), Vector3.UP), pos)
		_terminals_root.add_child(term)
		terminals.append(term)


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
