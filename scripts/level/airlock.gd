extends Node3D
## Echo Descent — Airlock Intermission & Savepoint (ROADMAP §1.1 / §5.11).
## Sealed 14 x 10 m room, 3.6 m tall, heavy blast door, 8 pod/spawn positions,
## blinking beacon lights, floor markings, a live status panel and three
## HubTerminal interactables: vending, ready_check, host_override.

const ROOM_HALF_X := 7.0
const ROOM_HALF_Z := 5.0
const ROOM_HEIGHT := 3.6
const WALL_T := 0.5

const ACCENT_CYAN := Color(0.3, 0.9, 1.0, 1.0)
const ACCENT_GREEN := Color(0.3, 1.0, 0.55, 1.0)
const ACCENT_RED := Color(1.0, 0.34, 0.4, 1.0)

const TERMINAL_DEFS := [
	{"type": "vending", "name": "Vending Terminal", "pos": Vector3(-6.45, 0.0, -0.55), "accent": Color(0.3, 0.9, 1.0, 1.0)},
	{"type": "ready_check", "name": "Ready-Check Switch", "pos": Vector3(6.45, 0.0, 0.6), "accent": Color(0.3, 1.0, 0.55, 1.0)},
	{"type": "host_override", "name": "Host Override", "pos": Vector3(4.6, 0.0, -4.25), "accent": Color(1.0, 0.34, 0.4, 1.0)},
]

var spawn_points: Array[Transform3D] = []
var terminals: Array[HubTerminal] = []

var _world_root: Node3D = null
var _terminals_root: Node3D = null
var _mats: Dictionary = {}
var _seq: int = 0
var _time: float = 0.0
var _status_accum: float = 0.0
var _last_status_text: String = ""
var _status_label: Label3D = null
var _beacons: Array[OmniLight3D] = []
var _beacon_mat: StandardMaterial3D = null
var _pad_ring_mats: Array[StandardMaterial3D] = []
var _panel_mat: StandardMaterial3D = null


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
	_build_blast_door()
	_build_floor_markings()
	_build_pods()
	_build_status_panel()
	_build_vending_machine()
	_build_lighting()
	_build_terminals()
	_build_spawn_points()

	GameSession.register_scene(self, spawn_points)
	_update_status_label()


func _process(delta: float) -> void:
	_time += delta
	# Blinking door beacons.
	var blink: float = maxf(0.0, sin(_time * 3.4))
	for l in _beacons:
		if is_instance_valid(l):
			l.light_energy = 0.4 + 1.7 * blink
	if _beacon_mat != null:
		_beacon_mat.emission_energy_multiplier = 1.2 + 2.0 * blink
	# Slow breathing glow on the pod pads.
	var pad_wave: float = 0.5 + 0.5 * sin(_time * 1.6)
	for m in _pad_ring_mats:
		m.emission_energy_multiplier = 1.2 + 0.8 * pad_wave
	_status_accum += delta
	if _status_accum >= 0.2:
		_status_accum = 0.0
		_update_status_label()


# ---------------------------------------------------------------------------
# Materials & primitive helpers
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
		"floor": _make_mat(Color(0.12, 0.135, 0.16), 0.68, 0.35),
		"wall": _make_mat(Color(0.15, 0.17, 0.2), 0.82, 0.2),
		"wall_dark": _make_mat(Color(0.07, 0.085, 0.1), 0.75, 0.25),
		"ceiling": _make_mat(Color(0.055, 0.065, 0.08), 0.9, 0.1),
		"steel": _make_mat(Color(0.31, 0.36, 0.41), 0.35, 0.8),
		"steel_dark": _make_mat(Color(0.1, 0.12, 0.14), 0.45, 0.7),
		"door": _make_mat(Color(0.21, 0.235, 0.27), 0.32, 0.86),
		"hazard": _make_mat(Color(0.72, 0.52, 0.08), 0.5, 0.2, Color(1.0, 0.68, 0.12), 0.85),
		"strip_cyan": _make_mat(Color(0.05, 0.16, 0.2), 0.3, 0.1, Color(0.2, 0.85, 1.0), 2.4),
		"strip_green": _make_mat(Color(0.04, 0.16, 0.08), 0.3, 0.1, Color(0.3, 1.0, 0.55), 2.2),
		"strip_dim": _make_mat(Color(0.04, 0.12, 0.17), 0.3, 0.1, Color(0.2, 0.72, 0.95), 0.95),
		"strip_red": _make_mat(Color(0.22, 0.03, 0.04), 0.3, 0.1, Color(1.0, 0.2, 0.22), 2.6),
		"panel": _make_mat(Color(0.045, 0.075, 0.11), 0.5, 0.4, Color(0.05, 0.18, 0.3), 0.45),
		"fixture": _make_mat(Color(0.55, 0.65, 0.8), 0.4, 0.0, Color(0.66, 0.8, 1.0), 2.3),
	}
	_beacon_mat = _mats["strip_red"]
	_panel_mat = _mats["panel"]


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


func _box_mesh(size: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = size
	return bm


func _add_box_mesh(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, base_name: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return _add_mesh(parent, _box_mesh(size), pos, mat, base_name, rot)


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


func _add_label(parent: Node3D, text: String, pos: Vector3, rot_y: float, font_size: int, pixel_size: float, color: Color, outline_size: int = 16, base_name: String = "Label") -> Label3D:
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
	parent.add_child(lb)
	return lb


# ---------------------------------------------------------------------------
# Environment & shell
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.014, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.5, 0.62)
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.1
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

	# Ribbed wall armor panels + coves.
	var dusky: Material = _mats["wall_dark"]
	var steel: Material = _mats["steel"]
	var cyan: Material = _mats["strip_cyan"]
	_add_box(_world_root, "WainscotN", Vector3(0, 0.55, -ROOM_HALF_Z + 0.05), Vector3(ROOM_HALF_X * 2.0 - 0.3, 1.1, 0.1), dusky, false)
	_add_box(_world_root, "WainscotS", Vector3(0, 0.55, ROOM_HALF_Z - 0.05), Vector3(ROOM_HALF_X * 2.0 - 0.3, 1.1, 0.1), dusky, false)
	_add_box(_world_root, "WainscotW", Vector3(-ROOM_HALF_X + 0.05, 0.55, 0), Vector3(0.1, 1.1, ROOM_HALF_Z * 2.0 - 0.3), dusky, false)
	_add_box(_world_root, "WainscotE", Vector3(ROOM_HALF_X - 0.05, 0.55, 0), Vector3(0.1, 1.1, ROOM_HALF_Z * 2.0 - 0.3), dusky, false)
	_add_box(_world_root, "RailN", Vector3(0, 2.2, -ROOM_HALF_Z + 0.06), Vector3(ROOM_HALF_X * 2.0 - 0.3, 0.1, 0.12), steel, false)
	_add_box(_world_root, "RailW", Vector3(-ROOM_HALF_X + 0.06, 2.2, 0), Vector3(0.12, 0.1, ROOM_HALF_Z * 2.0 - 0.3), steel, false)
	_add_box(_world_root, "RailE", Vector3(ROOM_HALF_X - 0.06, 2.2, 0), Vector3(0.12, 0.1, ROOM_HALF_Z * 2.0 - 0.3), steel, false)
	_add_box(_world_root, "CoveW", Vector3(-ROOM_HALF_X + 0.05, ROOM_HEIGHT - 0.28, 0), Vector3(0.07, 0.1, ROOM_HALF_Z * 2.0 - 0.8), cyan, false)
	_add_box(_world_root, "CoveE", Vector3(ROOM_HALF_X - 0.05, ROOM_HEIGHT - 0.28, 0), Vector3(0.07, 0.1, ROOM_HALF_Z * 2.0 - 0.8), cyan, false)
	for rz in [-2.6, 2.6]:
		_add_box(_world_root, "RibW", Vector3(-ROOM_HALF_X + 0.08, 1.7, rz), Vector3(0.12, 3.0, 0.24), steel, false)
		_add_box(_world_root, "RibE", Vector3(ROOM_HALF_X - 0.08, 1.7, rz), Vector3(0.12, 3.0, 0.24), steel, false)


# ---------------------------------------------------------------------------
# Heavy blast door (north wall)
# ---------------------------------------------------------------------------

func _build_blast_door() -> void:
	var z_wall := -ROOM_HALF_Z
	var door_mat: Material = _mats["door"]
	var steel: Material = _mats["steel"]
	var dark: Material = _mats["steel_dark"]

	# Frame.
	_add_box(_world_root, "DoorFrameL", Vector3(-2.6, 1.8, z_wall + 0.14), Vector3(0.55, 3.6, 0.44), steel, false)
	_add_box(_world_root, "DoorFrameR", Vector3(2.6, 1.8, z_wall + 0.14), Vector3(0.55, 3.6, 0.44), steel, false)
	_add_box(_world_root, "DoorFrameTop", Vector3(0, 3.36, z_wall + 0.14), Vector3(5.75, 0.48, 0.44), steel, false)
	# Door slab + armor.
	_add_box(_world_root, "DoorSlab", Vector3(0, 1.56, z_wall + 0.12), Vector3(4.3, 3.06, 0.24), door_mat, false)
	_add_box(_world_root, "DoorSeam", Vector3(0, 1.56, z_wall + 0.26), Vector3(0.09, 3.0, 0.05), dark, false)
	for by in [0.92, 2.2]:
		_add_box(_world_root, "DoorBar", Vector3(0, by, z_wall + 0.26), Vector3(4.24, 0.18, 0.07), dark, false)
	_add_box(_world_root, "DoorHazardLow", Vector3(0, 0.32, z_wall + 0.26), Vector3(4.24, 0.16, 0.04), _mats["hazard"], false)
	_add_box(_world_root, "DoorHazardHigh", Vector3(0, 2.92, z_wall + 0.26), Vector3(4.24, 0.14, 0.04), _mats["hazard"], false)
	# Red warning strips down the door edges.
	_add_box(_world_root, "DoorWarnL", Vector3(-1.86, 1.6, z_wall + 0.26), Vector3(0.07, 2.5, 0.04), _mats["strip_red"], false)
	_add_box(_world_root, "DoorWarnR", Vector3(1.86, 1.6, z_wall + 0.26), Vector3(0.07, 2.5, 0.04), _mats["strip_red"], false)

	# Locking bolts (cylinders poking out of the slab).
	var bolt_mesh := CylinderMesh.new()
	bolt_mesh.top_radius = 0.13
	bolt_mesh.bottom_radius = 0.13
	bolt_mesh.height = 0.26
	bolt_mesh.radial_segments = 14
	for bx in [-2.05, 2.05]:
		for by2 in [0.55, 1.56, 2.57]:
			_add_mesh(_world_root, bolt_mesh, Vector3(bx, by2, z_wall + 0.3), steel, "DoorBolt", Vector3(deg_to_rad(90.0), 0, 0))

	# Blinking beacons flanking the frame.
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.3
	sphere.radial_segments = 16
	sphere.rings = 8
	for sx in [-3.2, 3.2]:
		_add_box(_world_root, "BeaconBracket", Vector3(sx, 3.0, z_wall + 0.1), Vector3(0.42, 0.42, 0.2), dark, false)
		_add_mesh(_world_root, sphere, Vector3(sx, 3.0, z_wall + 0.28), _mats["strip_red"], "Beacon")
		var bl := _add_light(_world_root, Vector3(sx, 2.95, z_wall + 0.65), Color(1.0, 0.22, 0.2), 1.4, 6.5, "BeaconLight")
		_beacons.append(bl)

	# Door signage.
	_add_label(_world_root, "BLAST DOOR  ·  SEALED", Vector3(0, 3.36, z_wall + 0.4), 0.0, 38, 0.006, Color(0.96, 0.86, 0.72, 1.0), 12, "DoorSign")


# ---------------------------------------------------------------------------
# Floor markings
# ---------------------------------------------------------------------------

func _build_floor_markings() -> void:
	var hazard: Material = _mats["hazard"]
	var dim: Material = _mats["strip_dim"]
	# Hazard threshold under the blast door.
	_add_box(_world_root, "ThresholdHazard", Vector3(0, 0.012, -4.28), Vector3(4.7, 0.024, 0.38), hazard, false)
	_add_box(_world_root, "ThresholdHazard2", Vector3(0, 0.012, -3.75), Vector3(4.7, 0.024, 0.12), hazard, false)
	# Central floor ring + cross.
	var ring := TorusMesh.new()
	ring.inner_radius = 2.1
	ring.outer_radius = 2.22
	ring.rings = 40
	ring.ring_segments = 6
	_add_mesh(_world_root, ring, Vector3(0, 0.018, 0), _mats["steel"], "FloorRing")
	var ring2 := TorusMesh.new()
	ring2.inner_radius = 1.0
	ring2.outer_radius = 1.08
	ring2.rings = 32
	ring2.ring_segments = 6
	_add_mesh(_world_root, ring2, Vector3(0, 0.018, 0), dim, "FloorRingInner")
	# Guide lanes from the pod grid to the door.
	for gx in [-1.6, 1.6]:
		_add_box(_world_root, "GuideLane", Vector3(gx, 0.01, -1.9), Vector3(0.12, 0.02, 3.4), dim, false)
	_add_box(_world_root, "GuideLaneCross", Vector3(0, 0.01, -0.3), Vector3(3.3, 0.02, 0.12), dim, false)
	# Chevron arrow markers toward the door.
	for i in 3:
		var az := -0.9 - float(i) * 0.85
		_add_box(_world_root, "ArrowL", Vector3(-0.32, 0.013, az), Vector3(0.55, 0.022, 0.1), hazard, false, Vector3(0, deg_to_rad(35.0), 0))
		_add_box(_world_root, "ArrowR", Vector3(0.32, 0.013, az), Vector3(0.55, 0.022, 0.1), hazard, false, Vector3(0, deg_to_rad(-35.0), 0))


# ---------------------------------------------------------------------------
# Pods (8 positions along the south side)
# ---------------------------------------------------------------------------

func _build_pods() -> void:
	var xs: Array[float] = [-4.2, -1.4, 1.4, 4.2]
	var zs: Array[float] = [1.3, 2.9]
	var pad_mesh := CylinderMesh.new()
	pad_mesh.top_radius = 0.58
	pad_mesh.bottom_radius = 0.62
	pad_mesh.height = 0.05
	pad_mesh.radial_segments = 24
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.5
	ring_mesh.outer_radius = 0.6
	ring_mesh.rings = 28
	ring_mesh.ring_segments = 6
	for ri in zs.size():
		var row_z: float = zs[ri]
		for xi in xs.size():
			var px: float = xs[xi]
			_add_mesh(_world_root, pad_mesh, Vector3(px, 0.025, row_z), _mats["steel_dark"], "PodPad")
			var ring_mat := _make_mat(Color(0.04, 0.16, 0.1), 0.3, 0.1, Color(0.3, 1.0, 0.6), 1.4)
			_pad_ring_mats.append(ring_mat)
			_add_mesh(_world_root, ring_mesh, Vector3(px, 0.055, row_z), ring_mat, "PodRing")
	# Back-row pod alcoves along the south wall (visual only; tucked against the wall).
	for xi in xs.size():
		var ax: float = xs[xi]
		_add_box(_world_root, "PodBack", Vector3(ax, 1.16, 4.52), Vector3(1.0, 2.32, 0.3), _mats["steel_dark"], false)
		_add_box(_world_root, "PodInnerGlow", Vector3(ax, 1.2, 4.36), Vector3(0.5, 1.7, 0.04), _mats["strip_dim"], false)
		_add_box(_world_root, "PodCap", Vector3(ax, 2.38, 4.46), Vector3(1.12, 0.14, 0.44), _mats["steel"], false)
		_add_box(_world_root, "PodSideL", Vector3(ax - 0.52, 1.16, 4.44), Vector3(0.08, 2.3, 0.4), _mats["steel"], false)
		_add_box(_world_root, "PodSideR", Vector3(ax + 0.52, 1.16, 4.44), Vector3(0.08, 2.3, 0.4), _mats["steel"], false)


# ---------------------------------------------------------------------------
# Status panel (south wall, above the pods)
# ---------------------------------------------------------------------------

func _build_status_panel() -> void:
	var z := ROOM_HALF_Z - 0.07
	_add_box(_world_root, "StatusPanelBack", Vector3(0, 2.98, z), Vector3(11.6, 0.92, 0.1), _panel_mat, false)
	_add_box(_world_root, "StatusPanelEdgeTop", Vector3(0, 3.46, z - 0.07), Vector3(11.7, 0.05, 0.05), _mats["strip_cyan"], false)
	_add_box(_world_root, "StatusPanelEdgeBottom", Vector3(0, 2.5, z - 0.07), Vector3(11.7, 0.05, 0.05), _mats["strip_cyan"], false)
	_status_label = _add_label(_world_root, "AIRLOCK  ·  FLOOR 1\nSTAND BY", Vector3(0, 2.98, z - 0.1), PI, 56, 0.0062, Color(0.75, 0.95, 1.0, 1.0), 16, "StatusLabel")
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_last_status_text = _status_label.text
	# A soft cyan wash so the panel reads from anywhere in the room.
	_add_light(_world_root, Vector3(0, 2.7, 3.9), Color(0.34, 0.78, 1.0), 1.0, 4.5, "StatusWash")


# ---------------------------------------------------------------------------
# Vending machine prop (west wall)
# ---------------------------------------------------------------------------

func _build_vending_machine() -> void:
	var body_x := -6.55
	var body_z := -2.3
	_add_box(_world_root, "VendingBody", Vector3(body_x, 1.125, body_z), Vector3(0.85, 2.25, 1.5), _mats["steel_dark"])
	_add_box(_world_root, "VendingTop", Vector3(body_x, 2.3, body_z), Vector3(0.95, 0.12, 1.6), _mats["steel"], false)
	# Glass front (+X side faces the room).
	_add_box(_world_root, "VendingGlass", Vector3(body_x + 0.44, 1.28, body_z), Vector3(0.04, 1.36, 1.12), _mats["panel"], false)
	for i in 4:
		_add_box(_world_root, "VendingShelf", Vector3(body_x + 0.47, 0.74 + float(i) * 0.36, body_z), Vector3(0.03, 0.08, 1.0), _mats["strip_cyan"], false)
		_add_box(_world_root, "VendingItem", Vector3(body_x + 0.47, 0.62 + float(i) * 0.36, body_z - 0.3 + float(i % 2) * 0.5), Vector3(0.02, 0.14, 0.18), _mats["strip_green"], false)
	_add_box(_world_root, "VendingSign", Vector3(body_x + 0.46, 2.12, body_z), Vector3(0.04, 0.22, 1.2), _mats["strip_cyan"], false)
	_add_box(_world_root, "VendingDispenser", Vector3(body_x + 0.44, 0.32, body_z), Vector3(0.05, 0.2, 0.8), _mats["hazard"], false)
	_add_light(_world_root, Vector3(body_x + 0.95, 1.55, body_z), Color(0.3, 0.85, 1.0), 1.1, 4.8, "VendingWash")
	_add_label(_world_root, "SUPPLY", Vector3(body_x + 0.5, 2.55, body_z), PI * 0.5, 44, 0.0055, Color(0.55, 0.9, 1.0, 1.0), 12, "VendingSignLabel")


# ---------------------------------------------------------------------------
# Lighting
# ---------------------------------------------------------------------------

func _build_lighting() -> void:
	var cool := Color(0.66, 0.78, 0.95)
	for lz in [-2.3, 2.3]:
		_add_light(_world_root, Vector3(0, 3.25, lz), cool, 1.25, 11.0, "CeilingLight")
		_add_box_mesh(_world_root, Vector3(2.2, 0.07, 0.5), Vector3(0, ROOM_HEIGHT - 0.05, lz), _mats["fixture"], "Fixture")
	# Green wash around the ready-check console and a soft cyan wash on the vending side.
	_add_light(_world_root, Vector3(5.6, 2.3, 0.6), Color(0.3, 1.0, 0.6), 0.85, 5.5, "ReadyWash")
	_add_light(_world_root, Vector3(-5.4, 2.3, -0.55), Color(0.3, 0.85, 1.0), 0.8, 5.5, "VendingTerminalWash")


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
	var xs: Array[float] = [-4.2, -1.4, 1.4, 4.2]
	var zs: Array[float] = [1.3, 2.9]
	for z in zs:
		for x in xs:
			var pos := Vector3(x, 0.06, z)
			var dir := Vector3(-x, 0.0, -z).normalized()
			spawn_points.append(Transform3D(Basis.looking_at(dir, Vector3.UP), pos))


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
	var color := Color(0.75, 0.95, 1.0, 1.0)
	if countdown > 0.0:
		line2 = "DEPARTING IN %.1f s  ·  STAND CLEAR OF THE BLAST DOOR" % countdown
		color = Color(0.45, 1.0, 0.6, 1.0)
	elif override_used:
		line2 = "HOST OVERRIDE ENGAGED  ·  DESCENDING"
		color = Color(1.0, 0.72, 0.32, 1.0)
	elif total > 0 and all_ready:
		line2 = "ALL SURVIVORS READY"
		color = Color(0.45, 1.0, 0.6, 1.0)
	else:
		line2 = "READY-CHECK  %d / %d  ·  WAITING FOR CREW" % [ready_count, total]
	var text := "AIRLOCK  ·  FLOOR %d\n%s" % [maxi(1, GameSession.floor_depth), line2]
	if text != _last_status_text:
		_last_status_text = text
		_status_label.text = text
		_status_label.modulate = color


func get_spawn_points() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(spawn_points)
	return out
