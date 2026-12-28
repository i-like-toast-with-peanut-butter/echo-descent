extends Node3D
## Echo Descent — procedural facility level (ROADMAP §5.11).
##
## Builds the deterministic floor from `GameSession.run_seed` + `GameSession.floor_depth`
## identically on host and clients: geometry, WorldItems, enemies, traps, CoopConsoles,
## SupplyCaches and the AirlockElevator interactable.
##
## Facility progress (Power Cells inserted, Co-op Console online, elevator unlocked,
## opened caches) is host-authoritative and replicated via `_rpc_facility_progress`.

const SOLO_ARM_SECONDS := 4.0
const COOP_CONSOLE_WINDOW_SECONDS := 12.0
const ELEVATOR_DEPART_RADIUS := 6.5
const ELEVATOR_INSERT_RADIUS := 9.0
const CONSOLE_USE_RADIUS := 9.0
const CACHE_OPEN_RADIUS := 5.5
const WATCHER_ENEMY_PATH := "res://scripts/enemies/watcher_enemy.gd"
const GLOAM_ENEMY_PATH := "res://scripts/enemies/gloam_enemy.gd"
# Deterministic loot rests on the floor (was a floating y = 0.45 pickup height); shared with the
# generator constant so tests assert the same ground origin.
const ITEM_GROUND_Y := FacilityGenerator.WORLD_ITEM_GROUND_Y
const WORLD_ANIM := preload("res://scripts/level/world_anim.gd")
const LEVEL_AUDIO := preload("res://scripts/level/level_audio.gd")
const SURFACE_QUERY := preload("res://scripts/level/surface_query.gd")
const AMBIENCE_MIN_GAP := 4.5
const AMBIENCE_MAX_GAP := 9.0
const AMBIENCE_DRIP_CHANCE := 0.68

# ---- Airlock Elevator lift vestibule (enclosed lift-car hide room) ----------
# Layout in the elevator's frame (`Basis.looking_at(face, Vector3.UP)`): local -Z is the
# approach/front direction (the doorway faces the start room), local +Z extends behind the arch.
# Interior: x in [-HALF_W, HALF_W], y in [0, HEIGHT], z in [FRONT_Z, BACK_Z]; the walls are
# WALL_T thick and sit outside those interior planes. The doorway cut into the front wall is
# 2 * OPEN_HALF_W wide and OPEN_HEIGHT tall. Standing inside hides players from enemies.
const LIFT_ROOM_HALF_W := 2.8
const LIFT_ROOM_FRONT_Z := -2.0
const LIFT_ROOM_BACK_Z := 2.4
const LIFT_ROOM_HEIGHT := 3.5
const LIFT_ROOM_WALL_T := 0.24
const LIFT_ROOM_OPEN_HALF_W := 1.65
const LIFT_ROOM_OPEN_HEIGHT := 2.95

# ---- Public state (synced on all peers; mutated on host only) --------------
var run_seed: int = 0
var floor_num: int = 1
var plan: Dictionary = {}
var power_cells_required: int = 2
var power_cells_inserted: int = 0
var console_online: bool = false
var elevator_unlocked: bool = false
var caches_opened: Array = []

# ---- Internals --------------------------------------------------------------
var generator: FacilityGenerator = null
var _spawn_points: Array[Transform3D] = []
var _world_root: Node3D = null
var _items_root: Node3D = null
var _enemies_root: Node3D = null
var _traps_root: Node3D = null
var _consoles_root: Node3D = null
var _caches_root: Node3D = null
var _decor_root: Node3D = null
var _elevator: ElevatorInteractable = null
var _elevator_pos: Vector3 = Vector3.ZERO
# World transform of the lift vestibule (same frame as the AirlockElevator arch); valid once
# `_lift_room_built` is true (set by `_build_lift_hide_room` inside `_build_elevator`).
var _lift_room_xf: Transform3D = Transform3D.IDENTITY
var _lift_room_built: bool = false
var _console_room_ids: Array[int] = []
var _console_nodes: Array = []
var _cache_nodes: Dictionary = {}
var _point_rng: RandomNumberGenerator = null
# Purely visual practical-light animation (flicker / pulse) gathered from the geometry metadata.
var _practical_lights: Array = []
var _fx_time: float = 0.0
# M6.5 console micro-animation (pad/orb/beacon breathing + press dip), driven from the level so
# CoopConsole stays a pure state widget. Purely visual; no gameplay state is touched.
var _console_anim: Array = []
var _console_fx_time: float = 0.0
# M6.5 audio: scene-local LevelAudio helper (loops parented under this facility root + cues).
var _audio = null
var _amb_points: Array[Vector3] = []
var _sync_confirm_cue_done: bool = false
var _elevator_arrive_cue_done: bool = false
var _art_atmo: Script = null
var _atmo_checked: bool = false
# Ground-surface zones copied from FacilityGenerator.build_geometry() (footstep material query):
# puddles (x, z, radius*0.9), corridor drain strips, metal-decked hero room rects.
var _surface_puddles: PackedVector3Array = PackedVector3Array()
var _surface_drains: Array = []
var _surface_metal_rects: Array = []
var _surface_bounds: Rect2 = Rect2()

# Host-only console arming state.
var _host_clock: float = 0.0
var _pending_console_id: int = -1
var _pending_peer: int = -1
var _coop_wait_left: float = 0.0
var _arm_console_active: bool = false
var _arm_time_left: float = 0.0
var _arm_last_bucket: int = -1
var _departing: bool = false
# Per-peer refund tally ("<item_id>:<peer_id>" -> count) so rejection refunds stay
# bounded and an RPC spammer cannot mint items (legit races need at most one refund).
var _refund_counts: Dictionary = {}


# ===========================================================================
# Airlock elevator interactable (inner class; built runtime at exit room center)
# ===========================================================================

class ElevatorInteractable extends Area3D:
	const ART_LIB_PATH := "res://scripts/art/asset_library.gd"
	const COL_LOCKED := Color(0.22, 0.62, 0.56)     # dying teal ring
	const COL_ARMED := Color(0.95, 0.55, 0.20)      # amber (console online / arming)
	const COL_OPEN := Color(0.36, 0.82, 0.34)       # moss green when unlocked

	static var _art_lib: Script = null
	static var _art_checked: bool = false

	var facility: Node = null
	var _beacon_mat: StandardMaterial3D = null
	var _ring_mat: StandardMaterial3D = null
	var _amber_mat: StandardMaterial3D = null
	var _red_mat: StandardMaterial3D = null
	var _light: OmniLight3D = null
	var _art_node: Node3D = null
	var _state: Dictionary = {"unlocked": false, "inserted": 0, "required": 2, "console_online": false, "arm": false}
	var _base_energy: float = 0.42
	var _t: float = 0.0
	var _built: bool = false
	# M6.5 art rig motion: spinning state ring + breathing beacon lenses (rest transforms kept).
	var _art_ring: Node3D = null
	var _art_ring_base: Vector3 = Vector3.ZERO
	var _art_ring_ang: float = 0.0
	var _art_beacons: Array = []   # [{node: Node3D, base: Vector3, phase: float}]

	static func _ensure_art() -> void:
		if _art_checked:
			return
		_art_checked = true
		if ResourceLoader.exists(ART_LIB_PATH):
			var res: Resource = load(ART_LIB_PATH)
			_art_lib = res as Script if res is Script else null

	func _ready() -> void:
		collision_layer = GameConfig.COLLISION_INTERACT
		collision_mask = 0
		monitoring = false
		monitorable = true
		input_ray_pickable = false
		add_to_group("interactables")
		_build_visuals()
		_refresh_visuals()

	func _process(delta: float) -> void:
		if not _built:
			return
		_t += delta
		var unlocked: bool = bool(_state.get("unlocked", false))
		var online: bool = bool(_state.get("console_online", false))
		var arm: bool = bool(_state.get("arm", false))
		var speed: float = 3.6 if arm else (1.6 if unlocked else 2.0)
		var wave: float = 0.5 + 0.5 * sin(_t * speed)
		if _light != null:
			_light.light_energy = _base_energy * (0.84 + 0.24 * wave)
		if _ring_mat != null:
			_ring_mat.emission_energy_multiplier = 0.85 + 0.35 * wave
		if _beacon_mat != null:
			_beacon_mat.emission_energy_multiplier = 0.85 + 0.35 * wave
		# Art rig: ring spin speed mixes idle -> online/armed -> unlocked; beacons breathe faster
		# as the lift approaches departure readiness. Rest rotations/scales are stored separately.
		if _art_ring != null and is_instance_valid(_art_ring):
			_art_ring_ang = WORLD_ANIM.spin_step(_art_ring_ang, WORLD_ANIM.lift_ring_omega(unlocked, online or arm), delta)
			_art_ring.rotation = Vector3(_art_ring_base.x, _art_ring_base.y, _art_ring_base.z + _art_ring_ang)
		var bspeed: float = 3.1 if unlocked else (2.3 if (online or arm) else 1.8)
		for b_v in _art_beacons:
			var b: Dictionary = b_v
			var bn_v: Variant = b["node"]
			if bn_v == null or not is_instance_valid(bn_v):
				continue
			var bn: Node3D = bn_v as Node3D
			var base_sc: Vector3 = b["base"]
			bn.scale = base_sc * WORLD_ANIM.pulse_factor(_t, bspeed, float(b["phase"]), 0.06)

	func interact(player: Node = null) -> void:
		if facility != null and is_instance_valid(facility):
			facility.elevator_interact(player)

	func get_interact_prompt(player: Node = null) -> String:
		if facility != null and is_instance_valid(facility) and facility.has_method("get_elevator_prompt"):
			return str(facility.get_elevator_prompt(player))
		return "Airlock Elevator"

	func set_state(st: Dictionary) -> void:
		_state = st.duplicate(true)
		if _built:
			_refresh_visuals()

	func _refresh_visuals() -> void:
		if not _built:
			return
		var unlocked: bool = bool(_state.get("unlocked", false))
		var online: bool = bool(_state.get("console_online", false))
		var arm: bool = bool(_state.get("arm", false))
		var inserted: int = int(_state.get("inserted", 0))
		var required: int = maxi(1, int(_state.get("required", 2)))
		var col := COL_LOCKED
		_base_energy = 0.42
		if unlocked:
			col = COL_OPEN
			_base_energy = 0.54
		elif online or arm:
			col = COL_ARMED
			_base_energy = 0.47
		if _ring_mat != null:
			_ring_mat.albedo_color = col.darkened(0.72)
			_ring_mat.emission = col
		if _beacon_mat != null:
			_beacon_mat.albedo_color = col.darkened(0.72)
			_beacon_mat.emission = col
		if _light != null:
			_light.light_color = col
			_light.light_energy = _base_energy
		# No floating world tags: the elevator state reads through its local glow / ring / beacon
		# colour and the HUD interact prompt (get_interact_prompt).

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

	func _box(parent: Node3D, box_name: String, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.name = box_name
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
		mi.position = pos
		parent.add_child(mi)
		return mi

	func _mat_base_name(mat: Material) -> String:
		if mat == null:
			return ""
		var n: String = mat.resource_name
		if n == "":
			return ""
		return n.split(".")[0]

	## Per-instance emissive override for a named GLB surface (shared imports stay untouched).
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

	func _build_visuals() -> void:
		if _built:
			return
		_built = true
		_ensure_art()
		_ring_mat = _make_mat(Color(0.05, 0.15, 0.13), 0.4, 0.1, COL_LOCKED, 0.9)
		_beacon_mat = _make_mat(Color(0.05, 0.15, 0.13), 0.4, 0.1, COL_LOCKED, 0.9)
		_amber_mat = _make_mat(Color(0.17, 0.1, 0.03), 0.35, 0.0, COL_ARMED, 0.85)
		_red_mat = _make_mat(Color(0.16, 0.03, 0.02), 0.35, 0.0, Color(0.88, 0.14, 0.08), 0.6)

		# Interact collider (generous cube around the pad so the raycast lands easily).
		var shape := BoxShape3D.new()
		shape.size = Vector3(3.3, 3.0, 3.4)
		var col := CollisionShape3D.new()
		col.name = "InteractShape"
		col.shape = shape
		col.position = Vector3(0, 1.5, 0.1)
		add_child(col)

		var root := Node3D.new()
		root.name = "Visuals"
		add_child(root)

		# Art-pack freight lift arch (status ring / beacons are re-tinted per instance).
		if _art_lib != null:
			var inst: Variant = _art_lib.call("model", "elevator_arch")
			if inst is Node3D:
				_art_node = inst as Node3D
			elif inst is Node:
				(inst as Node).free()
		var light_pos := Vector3(0, 2.55, 0.2)
		if _art_node != null:
			_art_node.name = "ArtElevatorArch"
			_art_node.position = Vector3.ZERO
			root.add_child(_art_node)
			_replace_model_mat(_art_node, "E_Cyan", _ring_mat)
			_replace_model_mat(_art_node, "E_Amber", _amber_mat)
			_replace_model_mat(_art_node, "E_Red", _red_mat)
			_collect_art_anim()
			light_pos = Vector3(0, 2.1, -0.65)
		else:
			_build_primitive_elevator(root)

		# No floating world tags: the arch, state ring/beacons and local glow identify the lift;
		# the HUD prompt gives interaction text.
		# Weak state-coloured local glow (teal locked / amber armed / moss unlocked): modest 0.42-0.54
		# energy, 3.4 m range so the elevator stays findable without lighting the hero room.
		_light = OmniLight3D.new()
		_light.name = "ElevatorLight"
		_light.position = light_pos
		_light.light_color = COL_LOCKED
		_light.light_energy = 0.42
		_light.omni_range = 3.4
		_light.omni_attenuation = 1.75
		_light.shadow_enabled = false
		root.add_child(_light)

	func _collect_art_anim() -> void:
		_art_ring = null
		_art_beacons.clear()
		_art_ring_ang = 0.0
		if _art_node == null:
			return
		var ring: Node = _art_node.find_child("Elevator_Ring", true, false)
		if ring is Node3D:
			_art_ring = ring as Node3D
			_art_ring_base = _art_ring.rotation
		var bi := 0
		for nm in ["Elevator_Beacon_L", "Elevator_Beacon_R"]:
			var b: Node = _art_node.find_child(str(nm), true, false)
			if b is Node3D:
				var bn: Node3D = b as Node3D
				_art_beacons.append({"node": bn, "base": bn.scale, "phase": float(bi) * PI})
				bi += 1

	func _build_primitive_elevator(root: Node3D) -> void:
		# Fallback: primitive freight arch + pad (used only without the art pack).
		var mat_dark := _make_mat(Color(0.07, 0.075, 0.07), 0.6, 0.5)
		var mat_steel := _make_mat(Color(0.19, 0.2, 0.19), 0.5, 0.6)
		var mat_pad := _make_mat(Color(0.085, 0.09, 0.082), 0.45, 0.35)
		var mat_door := _make_mat(Color(0.14, 0.15, 0.145), 0.42, 0.65)
		var pad_mesh := CylinderMesh.new()
		pad_mesh.top_radius = 1.9
		pad_mesh.bottom_radius = 1.96
		pad_mesh.height = 0.08
		pad_mesh.radial_segments = 36
		pad_mesh.rings = 1
		var pad := MeshInstance3D.new()
		pad.name = "Pad"
		pad.mesh = pad_mesh
		pad.material_override = mat_pad
		pad.position = Vector3(0, 0.04, 0)
		root.add_child(pad)
		var ring := TorusMesh.new()
		ring.inner_radius = 1.95
		ring.outer_radius = 2.1
		ring.rings = 40
		ring.ring_segments = 6
		var ring_mi := MeshInstance3D.new()
		ring_mi.name = "PadRing"
		ring_mi.mesh = ring
		ring_mi.material_override = _ring_mat
		ring_mi.position = Vector3(0, 0.09, 0)
		root.add_child(ring_mi)
		var ring2 := TorusMesh.new()
		ring2.inner_radius = 1.2
		ring2.outer_radius = 1.27
		ring2.rings = 36
		ring2.ring_segments = 6
		var ring2_mi := MeshInstance3D.new()
		ring2_mi.name = "PadRingInner"
		ring2_mi.mesh = ring2
		ring2_mi.material_override = _ring_mat
		ring2_mi.position = Vector3(0, 0.09, 0)
		root.add_child(ring2_mi)
		_box(root, "PillarL", Vector3(-1.35, 1.3, 1.0), Vector3(0.3, 2.6, 0.3), mat_steel)
		_box(root, "PillarR", Vector3(1.35, 1.3, 1.0), Vector3(0.3, 2.6, 0.3), mat_steel)
		_box(root, "PillarGlowL", Vector3(-1.17, 1.3, 1.0), Vector3(0.04, 2.1, 0.04), _ring_mat)
		_box(root, "PillarGlowR", Vector3(1.17, 1.3, 1.0), Vector3(0.04, 2.1, 0.04), _ring_mat)
		_box(root, "TopBeam", Vector3(0, 2.72, 1.0), Vector3(3.0, 0.24, 0.34), mat_steel)
		_box(root, "BackPanel", Vector3(0, 1.3, 1.16), Vector3(2.5, 2.6, 0.14), mat_dark)
		_box(root, "DoorSlabL", Vector3(-0.42, 0.85, 1.07), Vector3(0.8, 1.2, 0.06), mat_door)
		_box(root, "DoorSlabR", Vector3(0.42, 0.85, 1.07), Vector3(0.8, 1.2, 0.06), mat_door)
		_box(root, "DoorSeam", Vector3(0, 0.85, 1.03), Vector3(0.05, 1.2, 0.03), mat_steel)
		_box(root, "SideStripL", Vector3(-1.02, 1.05, 1.07), Vector3(0.06, 1.9, 0.04), _ring_mat)
		_box(root, "SideStripR", Vector3(1.02, 1.05, 1.07), Vector3(0.06, 1.9, 0.04), _ring_mat)
		var sph := SphereMesh.new()
		sph.radius = 0.15
		sph.height = 0.3
		sph.radial_segments = 18
		sph.rings = 9
		var beacon := MeshInstance3D.new()
		beacon.name = "Beacon"
		beacon.mesh = sph
		beacon.material_override = _beacon_mat
		beacon.position = Vector3(0, 2.96, 1.0)
		root.add_child(beacon)


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	add_to_group("facility_map")
	_audio = LEVEL_AUDIO.new()
	_audio.attach(self)
	if not NetworkManager.roster_updated.is_connected(_on_roster_updated):
		NetworkManager.roster_updated.connect(_on_roster_updated)
	run_seed = int(GameSession.run_seed)
	floor_num = int(GameSession.floor_depth)
	if run_seed == 0:
		run_seed = 1234
	if floor_num <= 0:
		floor_num = 1

	generator = FacilityGenerator.new()
	plan = generator.generate(run_seed, floor_num)
	power_cells_required = maxi(1, int(plan.get("power_cells_required", 2)))
	power_cells_inserted = 0
	console_online = false
	elevator_unlocked = false
	caches_opened.clear()
	_refund_counts.clear()

	var rooms: Array = plan["rooms"]
	var exit_id: int = int(plan["exit_room"])
	var exit_center: Vector3 = (rooms[exit_id] as Dictionary)["center"]
	_elevator_pos = Vector3(exit_center.x, 0.0, exit_center.z)
	_amb_points.clear()
	for r_av in rooms:
		var rc_av: Vector3 = (r_av as Dictionary)["center"]
		_amb_points.append(Vector3(rc_av.x, 1.2, rc_av.z))
	_amb_points.append(Vector3(_elevator_pos.x, 1.4, _elevator_pos.z))
	_console_room_ids.clear()
	for cid in (plan["console_rooms"] as Array):
		_console_room_ids.append(int(cid))
	_point_rng = _make_point_rng()

	var geo: Dictionary = generator.build_geometry(self, plan)
	_world_root = geo.get("world_root", null) as Node3D
	_spawn_points.assign(geo.get("spawn_points", []))
	# Footstep ground-surface zones recorded by the geometry builder from the existing seeded
	# puddle discs / corridor drains / metal-decked hero rooms (no extra RNG draws).
	_surface_puddles = PackedVector3Array()
	_surface_drains.clear()
	_surface_metal_rects.clear()
	var zones_v: Variant = geo.get("surface_zones", null)
	if zones_v is Dictionary:
		var zones_d: Dictionary = zones_v
		var pv: Variant = zones_d.get("puddles", null)
		if pv is PackedVector3Array:
			_surface_puddles = pv as PackedVector3Array
		var dv: Variant = zones_d.get("drains", null)
		if dv is Array:
			_surface_drains = dv as Array
		var mv: Variant = zones_d.get("metal_rects", null)
		if mv is Array:
			_surface_metal_rects = mv as Array
	_compute_surface_bounds(rooms)

	_items_root = _make_container("Items")
	_enemies_root = _make_container("Enemies")
	_traps_root = _make_container("Traps")
	_consoles_root = _make_container("Consoles")
	_caches_root = _make_container("Caches")
	_decor_root = _make_container("Decor")

	_build_items()
	_build_enemies()
	_build_traps()
	_build_consoles()
	_build_caches()
	_build_elevator()
	_collect_console_anim()
	_update_state_visuals()
	_collect_practical_lights()
	_start_core_audio()

	GameSession.register_scene(self, _spawn_points)

	# Late join / safety: ask the host for the authoritative progress snapshot as soon
	# as this node exists on the client (complements GameSession's delayed sync call).
	if not _is_host() and NetworkManager.is_online():
		rpc_id(1, "_rpc_req_progress")


func _exit_tree() -> void:
	if _audio != null:
		_audio.shutdown()


func get_level_audio():
	return _audio


func _start_core_audio() -> void:
	if _audio == null or _audio.is_shutdown():
		return
	# Zone beds parented under this facility root; freed on scene exit (+ explicit _exit_tree).
	_audio.start_default_loop("amb_corridor_loop")
	_audio.start_default_loop("amb_hero_drone_loop")
	# Sparse deterministic drips / metal groans (own seeded RNGs derived from plan seed + floor).
	_audio.arm_ambience(run_seed, floor_num, "facility", AMBIENCE_MIN_GAP, AMBIENCE_MAX_GAP)


func _make_container(container_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = container_name
	add_child(node)
	return node


func _make_point_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	var s: int = absi(run_seed % 2147483647)
	var mixed: int = (s * 69069 + floor_num * 362437 + 777) % 2147483647
	if mixed < 0:
		mixed = -mixed
	rng.seed = mixed if mixed > 0 else 1
	return rng


# ===========================================================================
# Deterministic world population
# ===========================================================================

func _build_items() -> void:
	var loot: Array = plan.get("loot", [])
	for i in loot.size():
		var ld: Dictionary = loot[i]
		var item := WorldItem.new()
		item.name = str(ld.get("name", "Item_%03d" % i))
		item.setup(str(ld.get("item_id", "")), int(ld.get("count", 1)))
		var pos: Vector3 = ld.get("position", Vector3.ZERO)
		# Loot lies on the floor: the plan's loot xy is already validated walkable floor (room
		# inset, clear of crates/hero set pieces/keep-out islands); no floating pickup height.
		item.position = Vector3(pos.x, ITEM_GROUND_Y, pos.z)
		_items_root.add_child(item)
		# Guarded hand-off to newer WorldItem revisions that expose a ground-settle helper (raycast
		# under the spawn to rest on the surface); harmless when the method is absent.
		for settle_m in ["settle_to_ground", "snap_to_ground", "settle_on_floor"]:
			if item.has_method(str(settle_m)):
				item.call(str(settle_m))
				break


func _build_enemies() -> void:
	var enemies: Array = plan.get("enemies", [])
	for i in enemies.size():
		var ed: Dictionary = enemies[i]
		var kind: String = str(ed.get("kind", "lurker"))
		var enemy: Node = null
		if kind == "mimic":
			enemy = MimicEnemy.new()
		elif kind == "listener":
			enemy = ListenerEnemy.new()
		elif kind == "watcher":
			# WatcherEnemy (sighted chest-lamp hunter) is resolved dynamically: if the enemy
			# agent's script is not present / not yet compilable the level still builds with a
			# temporary Listener substitute instead of losing the spawn.
			enemy = _new_watcher_enemy()
			if enemy == null:
				enemy = ListenerEnemy.new()
		elif kind == "gloam":
			# GloamEnemy (slow darkness stalker) is resolved dynamically like Watcher; while the
			# enemy agent's script is missing / not yet compilable, fall back to a Lurker so the
			# spawn is never lost.
			enemy = _new_gloam_enemy()
			if enemy == null:
				enemy = LurkerEnemy.new()
		else:
			enemy = LurkerEnemy.new()
		if enemy == null:
			continue
		var spawn_name := str(ed.get("name", "Enemy_%03d" % i))
		enemy.name = spawn_name
		if enemy.has_method("setup_enemy"):
			enemy.setup_enemy(spawn_name, floor_num)
		var epos: Vector3 = ed.get("position", Vector3.ZERO)
		if enemy is Node3D:
			(enemy as Node3D).position = Vector3(epos.x, 0.0, epos.z)
		_enemies_root.add_child(enemy)


## Dynamically instantiates an enemy script (Watcher / Gloam) when the path exists and loads as
## a BaseEnemy subclass; returns null otherwise so `_build_enemies` can apply its fallback.
func _new_dynamic_enemy(script_path: String) -> Node:
	if not ResourceLoader.exists(script_path):
		return null
	var res: Resource = load(script_path)
	if res == null or not (res is Script) or not (res as Script).can_instantiate():
		return null
	var inst: Variant = (res as Script).new()
	if inst is BaseEnemy:
		return inst as Node
	if inst is Node:
		(inst as Node).free()
	return null


## Dynamically instantiates WatcherEnemy when `scripts/enemies/watcher_enemy.gd` exists and is a
## loadable BaseEnemy subclass; returns null otherwise so `_build_enemies` can fall back.
func _new_watcher_enemy() -> Node:
	return _new_dynamic_enemy(WATCHER_ENEMY_PATH)


## Dynamically instantiates GloamEnemy when `scripts/enemies/gloam_enemy.gd` exists and is a
## loadable BaseEnemy subclass; returns null otherwise so `_build_enemies` can fall back.
func _new_gloam_enemy() -> Node:
	return _new_dynamic_enemy(GLOAM_ENEMY_PATH)


func _build_traps() -> void:
	var traps: Array = plan.get("traps", [])
	for i in traps.size():
		var td: Dictionary = traps[i]
		var kind: String = str(td.get("kind", ""))
		var tname := str(td.get("name", "Trap_%02d" % i))
		var cfg: Dictionary = (td.get("config", {}) as Dictionary).duplicate(true)
		if kind == "blast_door":
			var blast := LockdownBlastDoorTrap.new()
			blast.name = tname
			var door_center: Vector3 = cfg.get("door_center", Vector3.ZERO)
			var bpos := Vector3(door_center.x, 0.0, door_center.z)
			blast.position = bpos
			blast.configure(cfg)
			blast.position = bpos
			_traps_root.add_child(blast)
		elif kind == "tripwire":
			var trip := LaserTripwireTrap.new()
			trip.name = tname
			var wa: Vector3 = cfg.get("a", Vector3.ZERO)
			var wb: Vector3 = cfg.get("b", Vector3.ZERO)
			var tpos := Vector3((wa.x + wb.x) * 0.5, 0.0, (wa.z + wb.z) * 0.5)
			trip.position = tpos
			trip.configure(cfg)
			trip.position = tpos
			_traps_root.add_child(trip)
		elif kind == "vent":
			var vent := HallucinationVentTrap.new()
			vent.name = tname
			var vp: Vector3 = cfg.get("position", Vector3.ZERO)
			var vpos := Vector3(vp.x, 0.0, vp.z)
			vent.position = vpos
			vent.configure(cfg)
			vent.position = vpos
			_traps_root.add_child(vent)


func _build_consoles() -> void:
	var rooms: Array = plan["rooms"]
	for i in _console_room_ids.size():
		var rid: int = _console_room_ids[i]
		var room: Dictionary = rooms[rid]
		var rc: Vector3 = room["center"]
		var console_name := "CoopConsole_A" if i == 0 else "CoopConsole_B"
		var console := CoopConsole.new()
		console.name = console_name
		console.setup(i, self)
		var console_pos := Vector3(rc.x, 0.0, rc.z)
		var toward := _approach_direction_for_room(rid)
		console.transform = Transform3D(Basis.looking_at(toward, Vector3.UP), console_pos)
		_consoles_root.add_child(console)
		_console_nodes.append(console)
		# No level-level floating co-op hint sign: CoopConsole carries its own prompt/state
		# (Gameplay scope) and the HUD prompt guides interaction.


func _build_caches() -> void:
	var caches: Array = plan.get("caches", [])
	var rooms: Array = plan["rooms"]
	for i in caches.size():
		var cd: Dictionary = caches[i]
		var cache := SupplyCache.new()
		cache.name = str(cd.get("name", "Cache_%02d" % i))
		cache.audio_helper = _audio
		cache.setup(i, cd.get("contents", []))
		var cp: Vector3 = cd.get("position", Vector3.ZERO)
		var cache_pos := Vector3(cp.x, 0.0, cp.z)
		var rid: int = int(cd.get("room", 0))
		var rc: Vector3 = (rooms[rid] as Dictionary)["center"]
		var toward := Vector3(rc.x - cache_pos.x, 0.0, rc.z - cache_pos.z)
		if toward.length_squared() < 0.01:
			toward = Vector3(0, 0, 1)
		cache.transform = Transform3D(Basis.looking_at(toward.normalized(), Vector3.UP), cache_pos)
		_caches_root.add_child(cache)
		_cache_nodes[i] = cache


func _build_elevator() -> void:
	var rooms: Array = plan["rooms"]
	var epos := Vector3(_elevator_pos.x, 0.0, _elevator_pos.z)
	var start_center: Vector3 = (rooms[int(plan["start_room"])] as Dictionary)["center"]
	var face := Vector3(0.0, 0.0, -1.0)
	var pts: PackedVector3Array = FacilityGenerator.compute_path(plan, epos, start_center)
	if pts.size() >= 2:
		var d := Vector3(pts[1].x - epos.x, 0.0, pts[1].z - epos.z)
		if d.length_squared() > 0.01:
			face = d.normalized()
	_elevator = ElevatorInteractable.new()
	_elevator.name = "AirlockElevator"
	_elevator.facility = self
	_elevator.transform = Transform3D(Basis.looking_at(face, Vector3.UP), epos)
	add_child(_elevator)
	# Build the enclosed lift vestibule (hide room) around the arch. Runs last (after items,
	# enemies, traps, consoles and caches were placed) so it never perturbs world population.
	_build_lift_hide_room(_elevator.transform)


## Builds the enclosed lift-car vestibule ("LiftHideRoom") around the Airlock Elevator arch:
## a worn concrete/steel shell with a 3.3 m x 2.95 m doorway facing local -Z (the approach
## direction) and ONE world-layer StaticBody3D (`LiftRoomBody`) carrying seven box colliders
## (left/right/back walls, roof, front-left/right pillars, front header). Purely deterministic;
## no RNG, no new lights (the elevator's own glow lights the interior). Visual-only threshold
## and wall trim never collide. The arch/pad stay at local origin inside the room.
func _build_lift_hide_room(xf: Transform3D) -> void:
	var half_w: float = LIFT_ROOM_HALF_W
	var front_z: float = LIFT_ROOM_FRONT_Z
	var back_z: float = LIFT_ROOM_BACK_Z
	var height: float = LIFT_ROOM_HEIGHT
	var wall_t: float = LIFT_ROOM_WALL_T
	var open_half_w: float = LIFT_ROOM_OPEN_HALF_W
	var open_h: float = LIFT_ROOM_OPEN_HEIGHT
	var outer_half_w: float = half_w + wall_t
	var outer_front_z: float = front_z - wall_t
	var outer_back_z: float = back_z + wall_t
	var outer_depth: float = outer_back_z - outer_front_z
	var outer_width: float = outer_half_w * 2.0
	var mid_z: float = (outer_front_z + outer_back_z) * 0.5
	var pillar_w: float = half_w - open_half_w
	var pillar_cx: float = (half_w + open_half_w) * 0.5
	var header_h: float = height - open_h
	var front_wall_cz: float = front_z - wall_t * 0.5
	var interior_depth: float = back_z - front_z
	var interior_cz: float = (front_z + back_z) * 0.5

	var room := Node3D.new()
	room.name = "LiftHideRoom"
	room.transform = xf
	add_child(room)

	# Worn dark bunker materials: dirty concrete shell, rust-steel casing/ribs, dark trim.
	var mat_concrete := StandardMaterial3D.new()
	mat_concrete.resource_name = "LiftRoomDirtyConcrete"
	mat_concrete.albedo_color = Color(0.165, 0.16, 0.145)
	mat_concrete.roughness = 0.94
	mat_concrete.metallic = 0.04
	var mat_steel := StandardMaterial3D.new()
	mat_steel.resource_name = "LiftRoomRustSteel"
	mat_steel.albedo_color = Color(0.2, 0.15, 0.115)
	mat_steel.roughness = 0.74
	mat_steel.metallic = 0.55
	var mat_trim := StandardMaterial3D.new()
	mat_trim.resource_name = "LiftRoomDarkTrim"
	mat_trim.albedo_color = Color(0.08, 0.078, 0.074)
	mat_trim.roughness = 0.82
	mat_trim.metallic = 0.35
	var mat_hazard := StandardMaterial3D.new()
	mat_hazard.resource_name = "LiftRoomHazardStrip"
	mat_hazard.albedo_color = Color(0.44, 0.32, 0.06)
	mat_hazard.roughness = 0.86
	mat_hazard.metallic = 0.1

	var visuals := Node3D.new()
	visuals.name = "Visuals"
	room.add_child(visuals)

	var body := StaticBody3D.new()
	body.name = "LiftRoomBody"
	body.collision_layer = GameConfig.COLLISION_WORLD
	body.collision_mask = 0
	room.add_child(body)

	# ---- Structural shell (mesh + collider): seven box colliders ----------------
	# Side walls span the full outer depth; back wall and roof span the full outer width.
	_lift_room_piece(visuals, body, "LeftWall", Vector3(-(half_w + wall_t * 0.5), height * 0.5, mid_z), Vector3(wall_t, height, outer_depth), mat_concrete, true)
	_lift_room_piece(visuals, body, "RightWall", Vector3(half_w + wall_t * 0.5, height * 0.5, mid_z), Vector3(wall_t, height, outer_depth), mat_concrete, true)
	_lift_room_piece(visuals, body, "BackWall", Vector3(0.0, height * 0.5, back_z + wall_t * 0.5), Vector3(outer_width, height, wall_t), mat_concrete, true)
	_lift_room_piece(visuals, body, "Roof", Vector3(0.0, height + wall_t * 0.5, mid_z), Vector3(outer_width, wall_t, outer_depth), mat_concrete, true)
	# Front wall cut into two pillars flanking the doorway plus a header above it.
	_lift_room_piece(visuals, body, "FrontPillarL", Vector3(-pillar_cx, open_h * 0.5, front_wall_cz), Vector3(pillar_w, open_h, wall_t), mat_concrete, true)
	_lift_room_piece(visuals, body, "FrontPillarR", Vector3(pillar_cx, open_h * 0.5, front_wall_cz), Vector3(pillar_w, open_h, wall_t), mat_concrete, true)
	_lift_room_piece(visuals, body, "FrontHeader", Vector3(0.0, open_h + header_h * 0.5, front_wall_cz), Vector3(outer_width, header_h, wall_t), mat_concrete, true)

	# ---- Visual-only dressing (no colliders) -----------------------------------
	# Rust-steel casing wrapping the doorway edges (flush with the 3.3 m opening).
	_lift_room_piece(visuals, body, "DoorJambL", Vector3(-(open_half_w + 0.07), (open_h + 0.06) * 0.5, front_wall_cz), Vector3(0.14, open_h + 0.06, wall_t + 0.05), mat_steel, false)
	_lift_room_piece(visuals, body, "DoorJambR", Vector3(open_half_w + 0.07, (open_h + 0.06) * 0.5, front_wall_cz), Vector3(0.14, open_h + 0.06, wall_t + 0.05), mat_steel, false)
	_lift_room_piece(visuals, body, "DoorLintel", Vector3(0.0, open_h + 0.05, front_wall_cz), Vector3((open_half_w + 0.14) * 2.0, 0.1, wall_t + 0.06), mat_steel, false)
	# Thin hazard threshold strip across the doorway floor (22 mm tall, visual only).
	_lift_room_piece(visuals, body, "ThresholdStrip", Vector3(0.0, 0.011, front_z + 0.02), Vector3(open_half_w * 2.0 - 0.28, 0.022, 0.16), mat_hazard, false)
	# Rust-steel skirting along the three solid interior walls.
	_lift_room_piece(visuals, body, "LeftSkirt", Vector3(-(half_w - 0.03), 0.16, interior_cz), Vector3(0.06, 0.32, interior_depth), mat_steel, false)
	_lift_room_piece(visuals, body, "RightSkirt", Vector3(half_w - 0.03, 0.16, interior_cz), Vector3(0.06, 0.32, interior_depth), mat_steel, false)
	_lift_room_piece(visuals, body, "BackSkirt", Vector3(0.0, 0.16, back_z - 0.03), Vector3(half_w * 2.0 - 0.12, 0.32, 0.06), mat_steel, false)
	# Vertical ribs on the side walls and a closed lift hatch panel on the back wall.
	for rib_i in 2:
		var rib_z: float = -0.8 + float(rib_i) * 1.9
		_lift_room_piece(visuals, body, "LeftRib%d" % rib_i, Vector3(-(half_w - 0.035), height * 0.5, rib_z), Vector3(0.07, height, 0.22), mat_trim, false)
		_lift_room_piece(visuals, body, "RightRib%d" % rib_i, Vector3(half_w - 0.035, height * 0.5, rib_z), Vector3(0.07, height, 0.22), mat_trim, false)
	_lift_room_piece(visuals, body, "BackHatch", Vector3(0.0, 1.32, back_z - 0.022), Vector3(2.4, 2.64, 0.044), mat_trim, false)
	_lift_room_piece(visuals, body, "BackHatchBand", Vector3(0.0, 2.36, back_z - 0.05), Vector3(2.5, 0.12, 0.04), mat_steel, false)
	_lift_room_piece(visuals, body, "BackHatchSeam", Vector3(0.0, 1.32, back_z - 0.048), Vector3(0.06, 2.52, 0.02), mat_hazard, false)

	_lift_room_xf = xf
	_lift_room_built = true


## Adds one box mesh (under `visuals`) and, when `collide` is true, one matching BoxShape3D
## CollisionShape3D child (under `body`). Used by `_build_lift_hide_room`.
func _lift_room_piece(visuals: Node3D, body: StaticBody3D, piece_name: String, center: Vector3, size: Vector3, mat: Material, collide: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = piece_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = center
	visuals.add_child(mi)
	if collide:
		var shape := BoxShape3D.new()
		shape.size = size
		var col := CollisionShape3D.new()
		col.name = piece_name + "Shape"
		col.shape = shape
		col.position = center
		body.add_child(col)
	return mi


func _approach_direction_for_room(rid: int) -> Vector3:
	var rooms: Array = plan["rooms"]
	var rc: Vector3 = (rooms[rid] as Dictionary)["center"]
	var sc: Vector3 = (rooms[int(plan["start_room"])] as Dictionary)["center"]
	var pts: PackedVector3Array = FacilityGenerator.compute_path(plan, rc, sc)
	if pts.size() >= 2:
		var d := Vector3(pts[1].x - rc.x, 0.0, pts[1].z - rc.z)
		if d.length_squared() > 0.01:
			return d.normalized()
	return Vector3(0.0, 0.0, 1.0)


# ===========================================================================
# Visual state sync
# ===========================================================================

func _update_state_visuals() -> void:
	var arm: bool = _arm_console_active or _coop_wait_left > 0.0
	if _elevator != null and is_instance_valid(_elevator):
		_elevator.set_state({
			"unlocked": elevator_unlocked,
			"inserted": power_cells_inserted,
			"required": power_cells_required,
			"console_online": console_online,
			"arm": arm,
		})
	for i in _console_nodes.size():
		var c: Variant = _console_nodes[i]
		if c != null and is_instance_valid(c) and c.has_method("set_online"):
			c.set_online(console_online)
	for cid in _cache_nodes.keys():
		if caches_opened.has(int(cid)):
			var cache: Variant = _cache_nodes[cid]
			if cache != null and is_instance_valid(cache) and not bool(cache.opened):
				cache.set_opened()
	# State-transition audio cues (guarded once per transition on every peer; spatial).
	if _audio != null and not _audio.is_shutdown():
		if console_online:
			if not _sync_confirm_cue_done:
				_sync_confirm_cue_done = true
				_audio.play_spatial_cue("console_sync_confirm", _console_audio_position(0), -4.0, 1.0, 24.0, 4.0)
		else:
			_sync_confirm_cue_done = false
		if elevator_unlocked:
			if not _elevator_arrive_cue_done:
				_elevator_arrive_cue_done = true
				_audio.play_spatial_cue("elevator_arrive", _elevator_pos + Vector3(0.0, 1.8, 0.0), -3.0, 1.0, 26.0, 5.0)
		else:
			_elevator_arrive_cue_done = false


# ===========================================================================
# Progress payload + RPCs
# ===========================================================================

func _build_progress_data(msg: String = "") -> Dictionary:
	var arm: bool = _arm_console_active or _coop_wait_left > 0.0
	var tleft: float = _arm_time_left if _arm_console_active else _coop_wait_left
	return {
		"inserted": power_cells_inserted,
		"required": power_cells_required,
		"console_online": console_online,
		"unlocked": elevator_unlocked,
		"arm_console": arm,
		"arm_time_left": maxf(0.0, tleft),
		"caches_opened": caches_opened.duplicate(),
		"items_gone": _collect_items_gone(),
		"msg": msg,
	}


## Host: indices of loot entries whose WorldItem no longer exists (already picked up).
## Sent with every progress snapshot so late joiners remove the ghost items that their
## fresh deterministic facility build spawned (WorldItem removal RPCs predate their join).
func _collect_items_gone() -> Array:
	var gone: Array = []
	if _items_root == null or not is_instance_valid(_items_root):
		return gone
	var loot: Array = plan.get("loot", [])
	for i in loot.size():
		var node: Node = _items_root.get_node_or_null("Item_%03d" % i)
		if node == null or node.is_queued_for_deletion():
			gone.append(i)
	return gone


func _remove_gone_item(idx: int) -> void:
	if _items_root == null or not is_instance_valid(_items_root):
		return
	var node: Node = _items_root.get_node_or_null("Item_%03d" % idx)
	if node == null or node.is_queued_for_deletion():
		return
	# Reuse WorldItem's own local removal path (cleanup + queue_free) when available.
	if node.has_method("_rpc_remove"):
		node.call("_rpc_remove", 0)
	else:
		node.queue_free()


func _broadcast_progress(msg: String = "") -> void:
	if not _is_host():
		return
	var data: Dictionary = _build_progress_data(msg)
	_apply_progress(data)
	if NetworkManager.is_host():
		rpc("_rpc_facility_progress", data)


func _notify_peer(peer_id: int, text: String) -> void:
	if peer_id == _local_peer() or not NetworkManager.is_host():
		GameSession.post_notification(text)
		return
	rpc_id(peer_id, "_rpc_facility_progress", _build_progress_data(text))


## Host helper: re-send current facility progress + run economy state to one peer
## (ROADMAP §5.11: "re-sends current facility progress/economy state to one peer").
func sync_progress_to_peer(peer_id: int) -> void:
	if not NetworkManager.is_host():
		return
	if peer_id <= 0 or peer_id == _local_peer() or not NetworkManager.get_players().has(peer_id):
		return
	rpc_id(peer_id, "_rpc_facility_progress", _build_sync_data())


## Progress payload for late-join snapshots: also carries the host's authoritative run
## economy (research, scrap, run upgrades) because GameSession's facility late-join payload
## only carries seed/floor. Regular progress broadcasts stay lean (no economy fields).
func _build_sync_data() -> Dictionary:
	var data: Dictionary = _build_progress_data("")
	var upgrades: Dictionary = {}
	var raw_up: Variant = GameSession.run_upgrades
	if raw_up is Dictionary:
		upgrades = (raw_up as Dictionary).duplicate(true)
	data["economy"] = {
		"research": int(GameSession.research_total),
		"scrap": int(GameSession.scrap_total),
		"upgrades": upgrades,
	}
	return data


## Client: adopt the host's economy snapshot carried by a late-join progress sync.
func _apply_economy_snapshot(eco: Dictionary) -> void:
	var research: int = maxi(0, int(eco.get("research", 0)))
	var scrap: int = maxi(0, int(eco.get("scrap", 0)))
	var upgrades: Dictionary = {}
	var raw_up: Variant = eco.get("upgrades", {})
	if raw_up is Dictionary:
		upgrades = (raw_up as Dictionary).duplicate(true)
	if GameSession.has_method("_apply_economy"):
		GameSession.call("_apply_economy", upgrades, research, scrap)
	else:
		# Fallback if the private helper is ever renamed: set fields directly.
		GameSession.set("run_upgrades", upgrades)
		GameSession.set("research_total", research)
		GameSession.set("scrap_total", scrap)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_insert_cell() -> void:
	if not NetworkManager.is_host() or _departing:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _is_valid_remote_sender(sender):
		return
	_host_insert_cell(sender)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_console(console_id: int) -> void:
	if not NetworkManager.is_host() or _departing:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _is_valid_remote_sender(sender):
		return
	_host_console_press(clampi(console_id, 0, 1), sender)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_elevator_use() -> void:
	if not NetworkManager.is_host() or _departing:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _is_valid_remote_sender(sender):
		return
	_host_elevator_use(sender)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_cache(cache_id: int) -> void:
	if not NetworkManager.is_host() or _departing:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _is_valid_remote_sender(sender):
		return
	_host_cache_open(cache_id, sender)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_progress() -> void:
	if not NetworkManager.is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 0 or not NetworkManager.get_players().has(sender):
		return
	rpc_id(sender, "_rpc_facility_progress", _build_sync_data())


@rpc("authority", "call_remote", "reliable")
func _rpc_facility_progress(data: Dictionary) -> void:
	_apply_progress(data)


@rpc("authority", "call_remote", "reliable")
func _rpc_cache_opened(cache_id: int) -> void:
	_apply_cache_opened(cache_id)


func _apply_progress(data: Dictionary) -> void:
	power_cells_required = maxi(1, int(data.get("required", power_cells_required)))
	power_cells_inserted = clampi(int(data.get("inserted", 0)), 0, power_cells_required)
	console_online = bool(data.get("console_online", false))
	elevator_unlocked = bool(data.get("unlocked", false))
	caches_opened.clear()
	var raw_caches = data.get("caches_opened", [])
	if raw_caches is Array:
		for x in raw_caches:
			var cid := int(x)
			if not caches_opened.has(cid):
				caches_opened.append(cid)
	caches_opened.sort()
	var raw_gone = data.get("items_gone", [])
	if raw_gone is Array:
		for idx_v in raw_gone:
			_remove_gone_item(int(idx_v))
	if not _is_host():
		_arm_console_active = bool(data.get("arm_console", false))
		_arm_time_left = maxf(0.0, float(data.get("arm_time_left", 0.0)))
		_pending_console_id = -1
		_coop_wait_left = 0.0
		var eco: Variant = data.get("economy", null)
		if eco is Dictionary:
			_apply_economy_snapshot(eco as Dictionary)
	_update_state_visuals()
	var msg := str(data.get("msg", ""))
	if msg != "":
		GameSession.post_notification(msg)


# ===========================================================================
# Player interaction entry points (local caller)
# ===========================================================================

## Elevator interact: insert a carried Power Cell (owner consumes it locally) or
## request departure when all cells are in.
func elevator_interact(player: Node = null) -> void:
	var p: Node = player
	if p == null or not is_instance_valid(p):
		p = GameSession.local_player
	var peer_id := _peer_of(p)
	if _is_host():
		if power_cells_inserted < power_cells_required:
			if _consume_local_item(p, "power_cell", 1):
				_host_insert_cell(peer_id)
			else:
				GameSession.post_notification("Power Cell required — %d/%d inserted at the elevator." % [power_cells_inserted, power_cells_required])
		else:
			_host_elevator_use(peer_id)
		return
	if power_cells_inserted < power_cells_required:
		if not _local_has_item(p, "power_cell"):
			GameSession.post_notification("Power Cell required — %d/%d inserted at the elevator." % [power_cells_inserted, power_cells_required])
			return
		if _consume_local_item(p, "power_cell", 1):
			rpc_id(1, "_rpc_req_insert_cell")
	else:
		rpc_id(1, "_rpc_req_elevator_use")


func console_interact(console_id: int, player: Node = null) -> void:
	var cid := clampi(console_id, 0, 1)
	if _is_host():
		# Host local press: _host_console_press triggers the dent + cue once.
		_host_console_press(cid, _peer_of(player))
	else:
		# Client local feedback once; the host repeats visual + spatial cue in _host_console_press.
		_trigger_console_press(cid, true)
		rpc_id(1, "_rpc_req_console", cid)


func cache_interact(cache_id: int, player: Node = null) -> void:
	if not _is_cache_valid(cache_id):
		return
	if caches_opened.has(cache_id):
		GameSession.post_notification("Supply cache already opened.")
		return
	var p: Node = player
	if p == null or not is_instance_valid(p):
		p = GameSession.local_player
	if not _consume_local_item(p, "keycard", 1):
		GameSession.post_notification("Keycard required to open this Supply Cache.")
		return
	if _is_host():
		_host_cache_open(cache_id, _peer_of(p))
	else:
		rpc_id(1, "_rpc_req_cache", cache_id)


func get_elevator_prompt(player: Node = null) -> String:
	if elevator_unlocked:
		return "Press E — Depart to Airlock"
	if power_cells_inserted < power_cells_required:
		var p: Node = player
		if p == null or not is_instance_valid(p):
			p = GameSession.local_player
		if _local_has_item(p, "power_cell"):
			return "Press E — Insert Power Cell (%d/%d)" % [power_cells_inserted, power_cells_required]
		return "Airlock Elevator — Power Cells %d/%d (find a Power Cell)" % [power_cells_inserted, power_cells_required]
	if not console_online:
		return "Airlock Elevator — Locked (Co-op Console offline)"
	return "Airlock Elevator — Locked"


# ===========================================================================
# Host-authoritative progress logic
# ===========================================================================

## Gather every practical light in the generated world (they carry flicker/pulse metadata)
## so the dying lamps can be animated deterministically on all peers.
func _collect_practical_lights() -> void:
	_practical_lights.clear()
	if _world_root == null or not is_instance_valid(_world_root):
		return
	var stack: Array = [_world_root]
	while not stack.is_empty():
		var n: Variant = stack.pop_back()
		if not (n is Node):
			continue
		var node: Node = n
		if (node is OmniLight3D or node is SpotLight3D) and node.has_meta("bunker_base_energy"):
			_practical_lights.append({
				"node": node,
				"base": float(node.get_meta("bunker_base_energy")),
				"flicker": float(node.get_meta("bunker_flicker", 0.0)),
				"pulse": float(node.get_meta("bunker_pulse", 0.0)),
				"speed": float(node.get_meta("bunker_pulse_speed", 1.6)),
				"phase": float(node.get_meta("bunker_phase", 0.0)),
				"seed": int(node.get_meta("bunker_seed", 0)),
			})
		for c in node.get_children():
			stack.append(c)


func _animate_practical_lights(delta: float) -> void:
	if _practical_lights.is_empty():
		return
	_fx_time += delta
	if not _atmo_checked:
		_atmo_checked = true
		var path := "res://scripts/art/atmosphere.gd"
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Script:
				_art_atmo = res as Script
	for e_v in _practical_lights:
		var e: Dictionary = e_v
		var l: Variant = e["node"]
		if l == null or not is_instance_valid(l):
			continue
		var light := l as Light3D
		var mult := 1.0
		var fl: float = float(e["flicker"])
		var seed_v: int = int(e["seed"])
		if fl > 0.0:
			if _art_atmo != null:
				var fm: Variant = _art_atmo.call("flicker_multiplier", _fx_time, seed_v, fl)
				if fm is float or fm is int:
					mult *= float(fm)
			else:
				# Local fallback flicker (same spirit as ArtAtmosphere.flicker_multiplier).
				var ph: float = float(seed_v % 997) * 0.137
				var slow: float = 0.86 + 0.14 * sin(_fx_time * 0.8 + ph)
				var bad: float = 1.0 if fmod(_fx_time * 0.6 + ph, 4.5) > 0.35 else 0.3
				mult *= slow * bad * (1.0 - 0.2 * absf(sin(_fx_time * 19.0 + ph)))
		var pulse: float = float(e["pulse"])
		if pulse > 0.0:
			mult *= 1.0 - pulse * (0.5 + 0.5 * sin(_fx_time * float(e["speed"]) + float(e["phase"])))
		light.light_energy = float(e["base"]) * clampf(mult, 0.0, 1.15)


## Cache the console visual rigs/materials + press targets once (no per-frame node lookups).
func _collect_console_anim() -> void:
	_console_anim.clear()
	for i in _console_nodes.size():
		var c_v: Variant = _console_nodes[i]
		if c_v == null or not is_instance_valid(c_v) or not (c_v is Node3D):
			continue
		var cnode: Node3D = c_v as Node3D
		var vis: Node3D = cnode.get_node_or_null("Visuals") as Node3D
		var target: Node3D = null
		if cnode.has_method("get_art_root"):
			var ar: Variant = cnode.call("get_art_root")
			if ar is Node3D:
				target = ar as Node3D
		if target == null:
			target = vis
		if target == null:
			continue
		var mats: Dictionary = {}
		if cnode.has_method("get_art_emissive_materials"):
			var mv: Variant = cnode.call("get_art_emissive_materials")
			if mv is Dictionary:
				mats = mv as Dictionary
		_console_anim.append({
			"node": cnode,
			"press_target": target,
			"base_pos": target.position,
			"pad_a": mats.get("pad_a", null),
			"pad_b": mats.get("pad_b", null),
			"orb": mats.get("orb", null),
			"beacon": mats.get("beacon", null),
			"phase": float(i) * 1.63 + 0.37,
			"press": 0.0,
			"was_online": false,
		})


func _console_audio_position(cid: int) -> Vector3:
	var cp: Vector3 = _console_position(clampi(cid, 0, 1))
	return cp + Vector3(0.0, 1.15, 0.0)


## Trigger a short button-press depression (+ optional one-shot console_press spatial cue) on
## a console rig. Called once per press on the local peer and once on the host for remote presses;
## never from the online-transition confirmation path.
func _trigger_console_press(cid: int, play_cue: bool = true) -> void:
	if cid < 0 or cid >= _console_anim.size():
		return
	var e: Dictionary = _console_anim[cid]
	e["press"] = WORLD_ANIM.PRESS_DURATION
	if play_cue and _audio != null and not _audio.is_shutdown():
		_audio.play_spatial_cue("console_press", _console_audio_position(cid), -4.5, 1.0, 20.0, 3.5)


## Console micro-animation on every peer: pads/orb/beacon breathe around the online/offline base
## energies owned by CoopConsole (the lights/screen keep CoopConsole's own pulse); the visual rig
## dips briefly on a press / online transition. Base energies are read from CoopConsole constants.
func _animate_console_visuals(delta: float) -> void:
	if _console_anim.is_empty() or delta <= 0.0:
		return
	_console_fx_time += delta
	for e_v in _console_anim:
		var e: Dictionary = e_v
		var node_v: Variant = e["node"]
		if node_v == null or not is_instance_valid(node_v):
			continue
		var node: Node = node_v as Node
		var online: bool = bool(node.get("online"))
		var ph: float = float(e["phase"])
		if online != bool(e["was_online"]):
			# Online/offline transition: every console gets a short mechanical confirmation dip.
			e["was_online"] = online
			e["press"] = WORLD_ANIM.PRESS_DURATION
		var pad_base: float = CoopConsole.ART_PAD_ONLINE if online else CoopConsole.ART_PAD_OFFLINE
		var pa: StandardMaterial3D = e["pad_a"] as StandardMaterial3D
		if pa != null:
			pa.emission_energy_multiplier = pad_base * WORLD_ANIM.console_pad_factor(_console_fx_time, ph, online, false)
		var pb: StandardMaterial3D = e["pad_b"] as StandardMaterial3D
		if pb != null:
			pb.emission_energy_multiplier = pad_base * WORLD_ANIM.console_pad_factor(_console_fx_time, ph, online, true)
		var om: StandardMaterial3D = e["orb"] as StandardMaterial3D
		if om != null:
			var orb_base: float = CoopConsole.ART_ORB_ONLINE if online else CoopConsole.ART_ORB_OFFLINE
			om.emission_energy_multiplier = orb_base * WORLD_ANIM.console_orb_factor(_console_fx_time, ph, online)
		var bm: StandardMaterial3D = e["beacon"] as StandardMaterial3D
		if bm != null:
			var beacon_base: float = CoopConsole.ART_BEACON_ONLINE if online else CoopConsole.ART_BEACON_OFFLINE
			bm.emission_energy_multiplier = beacon_base * WORLD_ANIM.console_beacon_factor(_console_fx_time, ph, online)
		var press: float = float(e["press"])
		if press > 0.0:
			press = maxf(0.0, press - delta)
			e["press"] = press
			var elapsed: float = WORLD_ANIM.PRESS_DURATION - press
			var tgt_v: Variant = e["press_target"]
			if tgt_v != null and is_instance_valid(tgt_v):
				var tgt: Node3D = tgt_v as Node3D
				var bp: Vector3 = e["base_pos"]
				tgt.position = Vector3(bp.x, bp.y + WORLD_ANIM.press_dip(elapsed), bp.z)


## Deterministic sparse facility ambience: every 4.5-9 s a low-positional drip or metal groan at
## the room centre nearest the local player (or the elevator area when no player exists). Event
## times/variants come from seeded LevelAudio RNGs (plan seed + floor); plan RNGs are untouched.
func _update_ambient_audio(delta: float) -> void:
	if _audio == null or _audio.is_shutdown():
		return
	var due: int = _audio.tick_ambience(delta)
	for _i in due:
		_play_facility_ambient_cue()


func _nearest_ambient_point() -> Vector3:
	if _amb_points.is_empty():
		return _elevator_pos + Vector3(0.0, 1.2, 0.0)
	var p: Node = GameSession.local_player
	if p == null or not is_instance_valid(p) or not (p is Node3D):
		return _amb_points[_amb_points.size() - 1]
	var pp: Vector3 = (p as Node3D).global_position
	var best_i := 0
	var best_d := INF
	for i in _amb_points.size():
		var d: float = _amb_points[i].distance_squared_to(pp)
		if d < best_d:
			best_d = d
			best_i = i
	return _amb_points[best_i]


func _play_facility_ambient_cue() -> void:
	if _audio == null or _audio.is_shutdown():
		return
	var pos: Vector3 = _nearest_ambient_point()
	var roll: float = _audio.next_ambient_float()
	if roll < AMBIENCE_DRIP_CHANCE:
		var id: String = _audio.next_ambient_variant("amb_drip", 3)
		var pitch: float = _audio.next_ambient_range(0.94, 1.05)
		pos.y = 0.28
		_audio.play_spatial_cue(id, pos, -9.0, pitch, 20.0, 3.0)
	else:
		var id2: String = _audio.next_ambient_variant("amb_metal_groan", 3)
		var pitch2: float = _audio.next_ambient_range(0.94, 1.04)
		pos.y = 2.6
		_audio.play_spatial_cue(id2, pos, -6.0, pitch2, 24.0, 4.0)


func _process(delta: float) -> void:
	# Visual practical-light + console animation runs on every peer (no gameplay state touched).
	_animate_practical_lights(delta)
	_animate_console_visuals(delta)
	_update_ambient_audio(delta)
	if not _is_host() or _departing:
		return
	_host_clock += delta
	if _arm_console_active and not console_online:
		_arm_time_left = maxf(0.0, _arm_time_left - delta)
		if _arm_time_left <= 0.0:
			_arm_console_active = false
			_arm_time_left = 0.0
			_arm_last_bucket = -1
			_complete_console_online()
			return
		var bucket: int = int(ceil(_arm_time_left))
		if bucket != _arm_last_bucket:
			_arm_last_bucket = bucket
			_broadcast_progress("")
	if _coop_wait_left > 0.0 and not console_online:
		_coop_wait_left = maxf(0.0, _coop_wait_left - delta)
		if _coop_wait_left <= 0.0:
			_coop_wait_left = 0.0
			_pending_console_id = -1
			_pending_peer = -1
			_arm_last_bucket = -1
			_broadcast_progress("Console sync window expired — press both consoles again.")
		else:
			var bucket2: int = int(ceil(_coop_wait_left))
			if bucket2 != _arm_last_bucket:
				_arm_last_bucket = bucket2
				_broadcast_progress("")


## Host: react to roster changes (peer left / died) so a pending console press from an
## operator who is no longer living is cancelled immediately instead of ticking down.
func _on_roster_updated(_roster: Dictionary) -> void:
	if not _is_host() or _departing:
		return
	if _coop_wait_left > 0.0 and _pending_peer > 0 and not _living_peer_ids().has(_pending_peer):
		_coop_wait_left = 0.0
		_pending_console_id = -1
		_pending_peer = -1
		_arm_last_bucket = -1
		_broadcast_progress("Console sync cancelled — the other operator is gone. Press both consoles again.")


func _complete_console_online() -> void:
	if console_online:
		return
	console_online = true
	_coop_wait_left = 0.0
	_pending_console_id = -1
	_pending_peer = -1
	var msg := "Co-op Console sync complete — consoles online!"
	if power_cells_inserted >= power_cells_required and not elevator_unlocked:
		elevator_unlocked = true
		msg = "Co-op Console online! Elevator unlocked — gather at the Airlock Elevator!"
	_broadcast_progress(msg)


func _host_insert_cell(peer_id: int) -> void:
	if not _is_host() or _departing:
		return
	if power_cells_inserted >= power_cells_required:
		_refund_item_capped(peer_id, "power_cell", 1)
		_notify_peer(peer_id, "All Power Cells are already inserted — cell returned.")
		return
	if not _host_player_near(peer_id, _elevator_pos, ELEVATOR_INSERT_RADIUS):
		_refund_item_capped(peer_id, "power_cell", 1)
		_notify_peer(peer_id, "Move closer to the Airlock Elevator to insert a Power Cell.")
		return
	power_cells_inserted = clampi(power_cells_inserted + 1, 0, power_cells_required)
	var msg := "Power Cell inserted (%d/%d)." % [power_cells_inserted, power_cells_required]
	if power_cells_inserted >= power_cells_required and console_online and not elevator_unlocked:
		elevator_unlocked = true
		msg = "Power Cell inserted (%d/%d). Elevator unlocked — gather at the Airlock Elevator!" % [power_cells_inserted, power_cells_required]
	_broadcast_progress(msg)


func _host_console_press(console_id: int, peer_id: int) -> void:
	if not _is_host() or _departing:
		return
	console_id = clampi(console_id, 0, 1)
	_trigger_console_press(console_id)
	var letter := "A" if console_id == 0 else "B"
	if console_online:
		_notify_peer(peer_id, "Co-op Console is already online.")
		return
	if not _host_player_near(peer_id, _console_position(console_id), CONSOLE_USE_RADIUS):
		_notify_peer(peer_id, "Move closer to Co-op Console %s." % letter)
		return
	var living := _living_peer_ids()
	if living.size() <= 1:
		# Solo fallback: one press arms a 4 s auto-complete timer.
		if _arm_console_active:
			_notify_peer(peer_id, "Console sync already in progress…")
			return
		_coop_wait_left = 0.0
		_pending_console_id = -1
		_pending_peer = -1
		_arm_console_active = true
		_arm_time_left = SOLO_ARM_SECONDS
		_arm_last_bucket = int(ceil(_arm_time_left))
		_broadcast_progress("Console %s armed — sync completes in %d s." % [letter, int(SOLO_ARM_SECONDS)])
		return

	# Multi-player: two different peers on the two consoles within 12 s.
	if _coop_wait_left > 0.0 and not _living_peer_ids().has(_pending_peer):
		# The operator who armed the first console died or disconnected: drop the stale press
		# so it can never be paired with a new press to complete the sync.
		_coop_wait_left = 0.0
		_pending_console_id = -1
		_pending_peer = -1
		_arm_last_bucket = -1
	if _coop_wait_left > 0.0:
		if _pending_console_id == console_id:
			_notify_peer(peer_id, "Console %s is already armed — activate Console %s." % [letter, ("B" if console_id == 0 else "A")])
			return
		if _pending_peer == peer_id:
			_notify_peer(peer_id, "Two different operators are required — Console %s needs another survivor." % letter)
			return
		# Different peer + different console inside the window: success.
		_coop_wait_left = 0.0
		_pending_console_id = -1
		_pending_peer = -1
		_arm_last_bucket = -1
		_complete_console_online()
		return

	# First press: open the 12 s window.
	_pending_console_id = console_id
	_pending_peer = peer_id
	_coop_wait_left = COOP_CONSOLE_WINDOW_SECONDS
	_arm_last_bucket = int(ceil(_coop_wait_left))
	_broadcast_progress("Console %s armed by %s — activate the other console within %d s." % [letter, _peer_name(peer_id), int(COOP_CONSOLE_WINDOW_SECONDS)])


func _host_elevator_use(peer_id: int) -> void:
	if not _is_host() or _departing:
		return
	if not elevator_unlocked:
		var msg := ""
		if power_cells_inserted < power_cells_required:
			msg = "Elevator locked — Power Cells %d/%d inserted." % [power_cells_inserted, power_cells_required]
		else:
			msg = "Elevator locked — bring the Co-op Console online first."
		_notify_peer(peer_id, msg)
		return
	# Every living connected player must be within 6.5 m of the elevator.
	var missing: Array[String] = []
	var living := _living_peer_ids()
	if living.is_empty():
		living.append(_local_peer())
	for pid_v in living:
		var pid: int = int(pid_v)
		var node: Node = _player_node_for(pid)
		var near := false
		if node != null and node is Node3D:
			var p: Vector3 = (node as Node3D).global_position
			near = Vector2(p.x - _elevator_pos.x, p.z - _elevator_pos.z).length() <= ELEVATOR_DEPART_RADIUS
		if not near:
			missing.append(_peer_name(pid))
	if not missing.is_empty():
		_broadcast_progress("Waiting for survivors at the elevator: %s" % ", ".join(missing))
		return
	_departing = true
	# Departure cues: door unlock + lift motor loop (parented under this facility; freed with the
	# scene change). Guarded once by play_spatial_cue_once.
	if _audio != null and not _audio.is_shutdown():
		_audio.play_spatial_cue_once("facility:depart_door", "elevator_door_open", _elevator_pos + Vector3(0.0, 1.5, 0.0), -2.0, 1.0, 28.0, 5.0)
		_audio.start_default_loop("elevator_motor_loop")
	_broadcast_progress("All survivors aboard — descending to the Airlock.")
	GameSession.facility_request_airlock()


func _host_cache_open(cache_id: int, peer_id: int) -> void:
	if not _is_host() or _departing:
		return
	if not _is_cache_valid(cache_id):
		# No client ever consumes a keycard for an invalid cache id: reject silently, no refund.
		return
	if caches_opened.has(cache_id):
		_refund_item_capped(peer_id, "keycard", 1)
		_notify_peer(peer_id, "Supply cache was already opened — keycard returned.")
		return
	if not _host_player_near(peer_id, _cache_position(cache_id), CACHE_OPEN_RADIUS):
		_refund_item_capped(peer_id, "keycard", 1)
		_notify_peer(peer_id, "Move closer to the Supply Cache.")
		return
	_apply_cache_opened(cache_id)
	if NetworkManager.is_host():
		rpc("_rpc_cache_opened", cache_id)
	var contents: Array = _cache_contents(cache_id)
	for entry in contents:
		var entry_d: Dictionary = entry
		var item_id: String = str(entry_d.get("item_id", ""))
		var cnt: int = maxi(1, int(entry_d.get("count", 1)))
		if item_id == "research_data":
			GameSession.add_run_currency("research", cnt)
		elif item_id == "scrap":
			GameSession.add_run_currency("scrap", cnt)
		elif item_id != "":
			GameSession.grant_item_to_peer(peer_id, item_id, cnt)
	_broadcast_progress("%s opened a Supply Cache." % _peer_name(peer_id))


func _apply_cache_opened(cache_id: int) -> void:
	if not _is_cache_valid(cache_id):
		return
	if not caches_opened.has(cache_id):
		caches_opened.append(cache_id)
		caches_opened.sort()
	var cache: Variant = _cache_nodes.get(cache_id, null)
	if cache != null and is_instance_valid(cache) and cache.has_method("set_opened"):
		cache.set_opened()


## Bounded refund for legitimate host/client race rejections (capped per peer per floor).
func _refund_item_capped(peer_id: int, item_id: String, count: int, max_per_peer: int = 2) -> void:
	if count <= 0:
		return
	var key := "%s:%d" % [item_id, peer_id]
	var used: int = int(_refund_counts.get(key, 0))
	if used >= max_per_peer:
		return
	_refund_counts[key] = used + 1
	_refund_item(peer_id, item_id, count)


func _refund_item(peer_id: int, item_id: String, count: int) -> void:
	if count <= 0:
		return
	if NetworkManager.is_host():
		GameSession.grant_item_to_peer(peer_id, item_id, count)
		return
	# Offline debug fallback: grant directly to the local player's inventory if possible.
	if peer_id == _local_peer():
		var p: Node = _local_player_node(null)
		if p != null:
			var inv = p.get("inventory")
			if inv != null and inv.has_method("add_item"):
				inv.add_item(item_id, count)


# ===========================================================================
# Host helper queries
# ===========================================================================

func _is_host() -> bool:
	# Offline editor/debug runs behave as an authoritative host.
	return NetworkManager.is_host() or not NetworkManager.is_online()


func _local_peer() -> int:
	return int(NetworkManager.get_local_peer_id())


func _peer_of(player: Variant) -> int:
	if player != null and player is Node and is_instance_valid(player):
		var pid: Variant = (player as Node).get("peer_id")
		if pid is int:
			return int(pid)
	return _local_peer()


func _is_valid_remote_sender(sender: int) -> bool:
	if sender <= 0:
		return false
	var roster: Dictionary = NetworkManager.get_players()
	if not roster.has(sender):
		return false
	var info: Variant = roster[sender]
	if info is Dictionary and not bool((info as Dictionary).get("alive", true)):
		return false
	return true


func _player_node_for(peer_id: int) -> Node:
	var nodes: Dictionary = GameSession.player_nodes
	if nodes.has(peer_id):
		var n: Variant = nodes[peer_id]
		if n != null and is_instance_valid(n) and n is Node:
			return n as Node
	return null


func _host_player_near(peer_id: int, center: Vector3, radius: float) -> bool:
	var node: Node = _player_node_for(peer_id)
	if node == null or not (node is Node3D):
		# Local peer without a spawned body (offline debug/tests) is allowed.
		return peer_id == _local_peer()
	if not node.is_inside_tree():
		return peer_id == _local_peer()
	var p: Vector3 = (node as Node3D).global_position
	return Vector2(p.x - center.x, p.z - center.z).length() <= radius


func _living_peer_ids() -> Array:
	var out: Array = []
	var roster: Dictionary = NetworkManager.get_players()
	var keys: Array = roster.keys()
	keys.sort()
	for pid_v in keys:
		var pid: int = int(pid_v)
		var info: Variant = roster[pid_v]
		if info is Dictionary and not bool((info as Dictionary).get("alive", true)):
			continue
		var cached: Dictionary = GameSession.get_cached_state(pid)
		if not cached.is_empty() and not bool(cached.get("alive", true)):
			continue
		out.append(pid)
	return out


func _peer_name(peer_id: int) -> String:
	var roster: Dictionary = NetworkManager.get_players()
	if roster.has(peer_id):
		var info: Variant = roster[peer_id]
		if info is Dictionary:
			return str((info as Dictionary).get("name", "Operator %d" % peer_id))
	return "Operator %d" % peer_id


func _local_player_node(player: Variant) -> Node:
	if player != null and player is Node and is_instance_valid(player):
		return player as Node
	var lp: Variant = GameSession.local_player
	if lp != null and lp is Node and is_instance_valid(lp):
		return lp as Node
	return null


func _local_has_item(player: Variant, item_id: String) -> bool:
	var p: Node = _local_player_node(player)
	if p == null:
		return false
	var inv: Variant = p.get("inventory")
	if inv != null and inv.has_method("count_item"):
		return int(inv.count_item(item_id)) > 0
	return false


func _consume_local_item(player: Variant, item_id: String, count: int = 1) -> bool:
	var p: Node = _local_player_node(player)
	if p == null:
		return false
	var inv: Variant = p.get("inventory")
	if inv != null and inv.has_method("remove_item"):
		var removed: Variant = inv.remove_item(item_id, count)
		if removed is int:
			return int(removed) >= count
		if removed is bool:
			return bool(removed)
		return false
	return false


# ===========================================================================
# Plan queries
# ===========================================================================

func _is_cache_valid(cache_id: int) -> bool:
	var caches: Array = plan.get("caches", [])
	return cache_id >= 0 and cache_id < caches.size()


func _cache_position(cache_id: int) -> Vector3:
	var caches: Array = plan.get("caches", [])
	if not _is_cache_valid(cache_id):
		return Vector3.ZERO
	var cd: Dictionary = caches[cache_id]
	var cp: Vector3 = cd.get("position", Vector3.ZERO)
	return Vector3(cp.x, 0.0, cp.z)


func _cache_contents(cache_id: int) -> Array:
	var caches: Array = plan.get("caches", [])
	if not _is_cache_valid(cache_id):
		return []
	var cd: Dictionary = caches[cache_id]
	return cd.get("contents", [])


func _console_position(console_id: int) -> Vector3:
	var rooms: Array = plan.get("rooms", [])
	if console_id < 0 or console_id >= _console_room_ids.size() or rooms.is_empty():
		return Vector3.ZERO
	var rid: int = _console_room_ids[console_id]
	var rc: Vector3 = (rooms[rid] as Dictionary)["center"]
	return Vector3(rc.x, 0.0, rc.z)


# ===========================================================================
# Public API (ROADMAP §5.11)
# ===========================================================================

## NOTE: ROADMAP §5.11 names this `get_path(from, to)`, but Godot 4.3 rejects a script
## method named `get_path` on a Node3D because it collides with the native
## `Node.get_path() -> NodePath` (signature mismatch is a hard parse error). The path API
## therefore lives on `get_floor_path(from, to)` (alias: `find_path`). Both return room
## centers + doorway waypoints as a PackedVector3Array (y = 0).
func get_floor_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	return FacilityGenerator.compute_path(plan, from, to)


func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	return FacilityGenerator.compute_path(plan, from, to)


func get_room_center_for_position(pos: Vector3) -> Vector3:
	var idx: int = FacilityGenerator.find_room_index_for_position(plan, pos)
	var rooms: Array = plan.get("rooms", [])
	if idx < 0 or idx >= rooms.size():
		return Vector3.ZERO
	var c: Vector3 = (rooms[idx] as Dictionary)["center"]
	return Vector3(c.x, 0.0, c.z)


func get_random_floor_point() -> Vector3:
	var rooms: Array = plan.get("rooms", [])
	if rooms.is_empty() or _point_rng == null:
		return Vector3.ZERO
	var rid: int = _point_rng.randi_range(0, rooms.size() - 1)
	var room: Dictionary = rooms[rid]
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var is_hero: bool = bool(room.get("is_hero", false))
	var edge_margin: float = 2.7 if is_hero else 1.75
	var keep_out: float = maxf(2.2, float(room.get("keep_out_radius", 0.0)) + 1.3) if is_hero else 1.8
	var lx: float = maxf(0.5, sz.x * 0.5 - edge_margin)
	var lz: float = maxf(0.5, sz.y * 0.5 - edge_margin)
	for _i in 10:
		var p := Vector3(c.x + _point_rng.randf_range(-lx, lx), 0.0, c.z + _point_rng.randf_range(-lz, lz))
		if Vector2(p.x - c.x, p.z - c.z).length() > keep_out:
			return p
	return Vector3(c.x + lx * 0.92, 0.0, c.z + lz * 0.92)


func get_hiding_spots() -> Array:
	return (plan.get("hide_spots", []) as Array).duplicate()


func get_objective_text() -> String:
	if elevator_unlocked:
		return "Elevator unlocked — gather at the Airlock Elevator and depart."
	var cells_done: bool = power_cells_inserted >= power_cells_required
	if cells_done and not console_online:
		return "Power Cells %d/%d inserted · Console offline — sync both Co-op Consoles (A + B within 12 s)." % [power_cells_inserted, power_cells_required]
	if console_online and not cells_done:
		return "Console online · Power Cells %d/%d inserted — insert Power Cells at the Airlock Elevator." % [power_cells_inserted, power_cells_required]
	if not cells_done and not console_online:
		return "Power Cells %d/%d · Co-op Console offline — insert cells at the Airlock Elevator and sync both consoles." % [power_cells_inserted, power_cells_required]
	return "Elevator unlocked — gather at the Airlock Elevator and depart."


func get_elevator_position() -> Vector3:
	return _elevator_pos


# ---- Airlock Elevator lift vestibule hiding query ---------------------------

## True once the enclosed lift vestibule (hide room) around the elevator arch has been built.
func has_lift_hide_room() -> bool:
	return _lift_room_built


## Lift vestibule layout in world space (duplicate-safe dictionary):
## {origin: Vector3, basis: Basis, half_width, front_z, back_z, height, wall_t,
##  open_half_width, open_height}. Local -Z is the doorway/approach side, local +Z the back wall.
func get_lift_room_bounds() -> Dictionary:
	return {
		"origin": _lift_room_xf.origin,
		"basis": _lift_room_xf.basis,
		"half_width": LIFT_ROOM_HALF_W,
		"front_z": LIFT_ROOM_FRONT_Z,
		"back_z": LIFT_ROOM_BACK_Z,
		"height": LIFT_ROOM_HEIGHT,
		"wall_t": LIFT_ROOM_WALL_T,
		"open_half_width": LIFT_ROOM_OPEN_HALF_W,
		"open_height": LIFT_ROOM_OPEN_HEIGHT,
	}


## True only for world points inside the lift vestibule's interior (inset from the walls, above
## the floor and under the roof). The doorway plane, the threshold and the outside approach are
## NOT hidden — one step inside is. Enemies consult this through
## BaseEnemy._is_player_alive(), so a player standing inside cannot be perceived or attacked.
## False before the room is built.
func is_point_in_lift_room(world_pos: Vector3) -> bool:
	if not _lift_room_built:
		return false
	if not world_pos.is_finite():
		return false
	var lp: Vector3 = _lift_room_xf.affine_inverse() * world_pos
	if absf(lp.x) > LIFT_ROOM_HALF_W - 0.18:
		return false
	if lp.z < LIFT_ROOM_FRONT_Z + 0.12 or lp.z > LIFT_ROOM_BACK_Z - 0.12:
		return false
	if lp.y < 0.0 or lp.y > LIFT_ROOM_HEIGHT - 0.10:
		return false
	return true


func get_player_spawn_points() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(_spawn_points)
	return out


# ---- Ground-surface query (footstep material feedback) ----------------------

func _compute_surface_bounds(rooms: Array) -> void:
	if rooms.is_empty():
		_surface_bounds = Rect2()
		return
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	for r_v in rooms:
		var r: Dictionary = r_v
		var c: Vector3 = r["center"]
		var sz: Vector2 = r["size"]
		min_x = minf(min_x, c.x - sz.x * 0.5 - 2.0)
		max_x = maxf(max_x, c.x + sz.x * 0.5 + 2.0)
		min_z = minf(min_z, c.z - sz.y * 0.5 - 2.0)
		max_z = maxf(max_z, c.z + sz.y * 0.5 + 2.0)
	_surface_bounds = Rect2(min_x, min_z, max_x - min_x, max_z - min_z)


## Ground surface at a world position: "water" (inside a generated floor puddle, radius*0.9),
## else "metal" (corridor centre drain strip ±0.19 m, or a metal-decked hero room
## reactor_hall / lift_bay), else "concrete". Out-of-facility positions -> "concrete".
## Allocation-free loop query over the zones recorded by build_geometry().
func get_surface_at(world_pos: Vector3) -> String:
	return SURFACE_QUERY.surface_at(world_pos, _surface_puddles, _surface_drains, _surface_metal_rects, _surface_bounds)


## Diagnostics/test helper: recorded surface zones (puddles/drains/metal_rects/bounds/counts).
func get_surface_zones() -> Dictionary:
	return {
		"puddles": _surface_puddles,
		"drains": _surface_drains,
		"metal_rects": _surface_metal_rects,
		"bounds": _surface_bounds,
		"counts": {
			"puddles": _surface_puddles.size(),
			"drains": _surface_drains.size(),
			"metal_rects": _surface_metal_rects.size(),
		},
	}


func get_surface_zone_counts() -> Dictionary:
	return {
		"puddles": _surface_puddles.size(),
		"drains": _surface_drains.size(),
		"metal_rects": _surface_metal_rects.size(),
	}


# ---- Extra debug / test helpers ---------------------------------------------

func get_plan() -> Dictionary:
	return plan

func get_elevator_node() -> Node:
	return _elevator

func get_console_node(console_id: int) -> Node:
	if console_id < 0 or console_id >= _console_nodes.size():
		return null
	return _console_nodes[console_id]

func get_cache_node(cache_id: int) -> Node:
	var v: Variant = _cache_nodes.get(cache_id, null)
	return v as Node if v != null and is_instance_valid(v) else null

func get_cache_count() -> int:
	return (plan.get("caches", []) as Array).size()

func get_cache_pos(cache_id: int) -> Vector3:
	return _cache_position(cache_id)

func get_console_pos(console_id: int) -> Vector3:
	return _console_position(console_id)

func get_host_arm_state() -> Dictionary:
	return {
		"arm_active": _arm_console_active,
		"arm_time_left": _arm_time_left,
		"coop_wait_left": _coop_wait_left,
		"pending_console": _pending_console_id,
		"pending_peer": _pending_peer,
		"departing": _departing,
	}
