class_name FacilityGenerator
extends RefCounted
## Echo Descent — deterministic facility planner + runtime geometry builder.
##
## Derelict-bunker layout (ART_DIRECTION.md §5 / §11.3):
##   * 23 m grid, claustrophobic ribbed corridors 2.3 m wide x 2.8 m high, doorway openings 2.0 x 2.3 m
##   * compact standard rooms 8-12 m (ceiling 2.9 m) + 2-4 double-height hero rooms 14-18 m (5.0-6.5 m)
##     with seeded archetypes (reactor_hall, specimen_chamber, collapsed_storage, control_archive,
##     lift_bay) and focal set-piece landmarks on a non-walkable centre island
##   * near-black lighting plan: 1 dramatic shaft/pool per hero room, sparse weak emergency lamps,
##     dead fixtures everywhere else; terminals/consoles/caches/elevator keep their own local glow
##
## `generate(seed_value, floor_num)` is a pure function of its arguments (one seeded RNG, fixed draw
## order) so host and clients build byte-identical plans / node trees. `build_geometry(parent, plan)`
## turns a plan into primitive collider boxes + art-pack GLB models loaded dynamically from
## `res://scripts/art/*` with graceful fallback to primitive boxes when the art pack is missing.

const GRID_SPACING := 23.0
const WALL_T := 0.3
const CORRIDOR_WIDTH := 2.3
const CORRIDOR_HEIGHT := 2.8
const DOOR_WIDTH := 2.0
const DOOR_HEIGHT := 2.3
const STD_HEIGHT := 2.9
const START_SIZE := 12.0
const START_HEIGHT := 3.0
const MIN_STD_SIZE := 8.0
const MAX_STD_SIZE := 12.0
const MIN_HERO_SIZE := 14.0
const MAX_HERO_SIZE := 18.0
const CORRIDOR_RIB_SPACING := 1.5
const CORRIDOR_RIB_MAX := 8
## Hero-room path detours: waypoints stay at least keep_out_radius + margin from the landmark
## centre; HERO_DETOUR_MAX_HOP (80 deg) caps the arc one tangent-polygon hop may cover.
const HERO_DETOUR_MARGIN := 0.95
const HERO_DETOUR_MAX_HOP := 1.3962634
## Deterministic world items rest on the floor (no floating pickup height); facility._build_items
## and tests/test_level.gd share this ground-origin y.
const WORLD_ITEM_GROUND_Y := 0.05

# --- Hub layout (single source shared by hub.gd aliases + tests/test_level.gd) ---------------
# Central round mainframe: desk-ring + core column collider sizes; 8 spawns on a ring of radius
# HUB_SPAWN_RING_RADIUS around the centre (HUB_SPAWN_RING_RADIUS - HUB_MAINFRAME_DESK_RADIUS = 2.7 m
# clear walk ring outside the desk collider).
const HUB_MAINFRAME_DESK_RADIUS := 2.5
const HUB_MAINFRAME_DESK_HEIGHT := 1.2
const HUB_MAINFRAME_CORE_RADIUS := 1.15
const HUB_MAINFRAME_CORE_HEIGHT := 5.6      # floor-to-ceiling spire collider (hub ceiling 5.6 m)
const HUB_MAINFRAME_MODEL_HEIGHT := 5.0     # hub_round_computer.glb target top; hub adds the 5.0..5.6 ceiling junction
const HUB_SPAWN_RING_RADIUS := 5.2
const HUB_SPAWN_RING_COUNT := 8
const HUB_TERMINAL_DEFS := [
	{"type": "mic_calibration", "name": "Mic Calibration", "pos": Vector3(-11.4, 0.0, -5.2), "accent": Color(0.22, 0.62, 0.44, 1.0), "pool": Color(0.70, 0.80, 0.70)},
	{"type": "locker", "name": "Chassis & Optic Locker", "pos": Vector3(-11.4, 0.0, 5.2), "accent": Color(0.92, 0.56, 0.20, 1.0), "pool": Color(0.86, 0.80, 0.64)},
	{"type": "meta_progression", "name": "Meta-Progression", "pos": Vector3(11.4, 0.0, -5.2), "accent": Color(0.92, 0.56, 0.20, 1.0), "pool": Color(0.86, 0.80, 0.64)},
	{"type": "field_manual", "name": "Field Manual", "pos": Vector3(11.4, 0.0, 5.2), "accent": Color(0.22, 0.62, 0.44, 1.0), "pool": Color(0.70, 0.80, 0.70)},
	{"type": "descent_elevator", "name": "Descent Elevator", "pos": Vector3(0.0, 0.0, -10.7), "accent": Color(0.95, 0.58, 0.24, 1.0), "pool": Color(0.86, 0.80, 0.64)},
	{"type": "host_settings", "name": "Host Console", "pos": Vector3(7.6, 0.0, -10.7), "accent": Color(0.22, 0.62, 0.44, 1.0), "pool": Color(0.70, 0.80, 0.70)},
]
const DIRS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
const SIDES := ["N", "S", "W", "E"]
const HERO_KINDS: Array[String] = ["reactor_hall", "specimen_chamber", "collapsed_storage", "control_archive", "lift_bay"]

## Footprint (size X x Z, metres) and ceiling height per hero archetype.
const HERO_SPECS := {
	"lift_bay": {"size": Vector2(16.0, 16.0), "height": 5.8, "keep_out": 0.0},
	"reactor_hall": {"size": Vector2(18.0, 16.0), "height": 6.5, "keep_out": 3.2},
	"specimen_chamber": {"size": Vector2(16.0, 18.0), "height": 6.2, "keep_out": 2.7},
	"collapsed_storage": {"size": Vector2(18.0, 16.0), "height": 5.6, "keep_out": 3.1},
	"control_archive": {"size": Vector2(14.0, 16.0), "height": 5.0, "keep_out": 0.0},
}

# Dim practical light colours (ART_DIRECTION.md §2.2 / §4.2)
const L_AMBER := Color(0.95, 0.55, 0.20)
const L_TEAL := Color(0.30, 0.62, 0.56)
const L_COLD := Color(0.66, 0.75, 0.68)
const L_RED := Color(0.88, 0.14, 0.08)
const L_BIO := Color(0.32, 0.72, 0.36)
const L_CRT := Color(0.22, 0.62, 0.44)
const L_POOL_COLD := Color(0.58, 0.68, 0.64)

# Facility darkness budget (M6.5 true-darkness pass): with the chest lamp OFF the facility is
# near-total black - no readable doorway/wall silhouettes, no corridor lights or glimmers; rooms
# stay as dim local practical pools when you enter them. Asserted by tests + luminance captures.
const FACILITY_AMBIENT_ENERGY := 0.0035
const FACILITY_AMBIENT_COLOR := Color(0.30, 0.34, 0.32)
const FACILITY_FOG_DENSITY := 0.072
const FACILITY_FOG_LIGHT_ENERGY := 0.012
const FACILITY_FOG_COLOR := Color(0.035, 0.042, 0.040)
const FACILITY_BG_COLOR := Color(0.0005, 0.0006, 0.0006)
const FACILITY_GLOW_INTENSITY := 0.18
const FACILITY_GLOW_STRENGTH := 0.45
const FACILITY_GLOW_BLOOM := 0.02
const FACILITY_GLOW_HDR_THRESHOLD := 1.15

# Ground-surface zone recording (footsteps): puddles use radius * 0.9 so only actually standing in
# the puddle reads water; corridor drain strip half-width matches the recorded metal grating zone;
# hero rooms with metal deck plating are listed explicitly (the rest are concrete).
const SURFACE_PUDDLE_RADIUS_SCALE := 0.9
const SURFACE_DRAIN_HALF_WIDTH := 0.19
const SURFACE_METAL_HERO_ARCHETYPES: Array[String] = ["reactor_hall", "lift_bay"]

var _box_seq: int = 0
var _mats: Dictionary = {}
var _mat_cache: Dictionary = {}
# Surface zones recorded by build_geometry() from the existing seeded geometry (no extra RNG draws).
var _surface_puddles: PackedVector3Array = PackedVector3Array()
var _surface_drains: Array = []
var _surface_metal_rects: Array = []
var _art_checked: bool = false
var _art_lib: Script = null
var _art_mats: Script = null
var _art_atmo: Script = null
var _geo_plan: Dictionary = {}


# ===========================================================================
# RNG / generic helpers
# ===========================================================================

static func _make_rng(seed_value: int, floor_num: int, salt: int = 0) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	var s: int = absi(seed_value % 2147483647)
	var f: int = clampi(floor_num, 1, 1000)
	var mixed: int = (s * 1103515245 + f * 12345 + 1013904223 + salt * 2654435761) % 2147483647
	if mixed < 0:
		mixed = -mixed
	if mixed == 0:
		mixed = 1
	rng.seed = mixed
	return rng


static func _local_rng(key: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = int(absi(hash(key)) % 2147483646) + 1
	return r


static func _shuffle(rng: RandomNumberGenerator, arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


static func _sample_unique(rng: RandomNumberGenerator, count: int, pool: Array) -> Array[int]:
	var tmp: Array = pool.duplicate()
	var out: Array[int] = []
	var take: int = mini(count, tmp.size())
	for _k in take:
		var idx: int = rng.randi_range(0, tmp.size() - 1)
		out.append(int(tmp[idx]))
		tmp.remove_at(idx)
	return out


static func _ids_excluding(room_count: int, excluded: Array) -> Array[int]:
	var out: Array[int] = []
	for i in room_count:
		if not excluded.has(i):
			out.append(i)
	return out


static func _dist_xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _door_position(from_center: Vector3, from_half: Vector2, to_center: Vector3) -> Vector3:
	var delta := to_center - from_center
	var d := Vector2.ZERO
	if absf(delta.x) >= absf(delta.z):
		d = Vector2(signf(delta.x) if absf(delta.x) > 0.001 else 1.0, 0.0)
	else:
		d = Vector2(0.0, signf(delta.z) if absf(delta.z) > 0.001 else 1.0)
	return Vector3(from_center.x + d.x * from_half.x, 0.0, from_center.z + d.y * from_half.y)


static func _bfs_distances(room_count: int, adj: Array, start_id: int) -> Array[int]:
	var dist: Array[int] = []
	dist.resize(room_count)
	dist.fill(-1)
	var queue: Array[int] = [start_id]
	dist[start_id] = 0
	var head := 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		var nbrs: Array = adj[cur]
		for nb in nbrs:
			var nid: int = int(nb)
			if dist[nid] == -1:
				dist[nid] = dist[cur] + 1
				queue.append(nid)
	return dist


static func _light_entry(pos: Vector3, color: Color, energy: float, room_id: int, kind: String, light_range: float, spot: bool = false, target: Vector3 = Vector3.ZERO, angle: float = 40.0, flicker_k: float = 0.0, pulse: float = 0.0, phase: float = 0.0) -> Dictionary:
	return {
		"pos": pos, "color": color, "energy": energy, "room": room_id, "kind": kind,
		"range": light_range, "spot": spot, "target": target if spot else pos + Vector3(0.0, -2.0, 0.0),
		"angle": angle, "flicker": flicker_k > 0.0, "flicker_intensity": flicker_k, "pulse": pulse, "phase": phase,
	}


# ===========================================================================
# Plan generation
# ===========================================================================

func generate(seed_value: int, floor_num: int) -> Dictionary:
	var floor_n: int = clampi(floor_num, 1, 999)
	# Plan-time helpers that mirror geometry dressing (console desks, room RNG keys) read these.
	_geo_plan = {"seed": seed_value, "floor": floor_n}
	var rng := _make_rng(seed_value, floor_n)
	var room_target: int = clampi(6 + floor_n * 2, 6, 20)
	var half_floor: int = floori(float(floor_n) / 2.0)
	var power_required: int = clampi(2 + half_floor, 2, 4)

	# -----------------------------------------------------------------------
	# 1. Tree growth on the 23 m grid. Start room at cell (0,0); first three
	#    rooms always branch from start (guarantees leaves for blast doors).
	# -----------------------------------------------------------------------
	var cells: Array[Vector2i] = [Vector2i(0, 0)]
	var parents: Array[int] = [-1]
	var cell_to_id: Dictionary = {Vector2i(0, 0): 0}
	for i in range(1, room_target):
		var parent_id := -1
		var chosen_dir := Vector2i.ZERO
		if i <= 3:
			var dir_order: Array = [0, 1, 2, 3]
			_shuffle(rng, dir_order)
			for di in dir_order:
				var cand: Vector2i = DIRS[int(di)]
				if not cell_to_id.has(cand):
					parent_id = 0
					chosen_dir = cand
					break
		else:
			var attempts := 0
			while attempts < 512:
				attempts += 1
				var cand_parent: int = rng.randi_range(0, i - 1)
				var cand_dir: Vector2i = DIRS[rng.randi_range(0, 3)]
				var cand_cell: Vector2i = cells[cand_parent] + cand_dir
				if cell_to_id.has(cand_cell):
					continue
				parent_id = cand_parent
				chosen_dir = cand_dir
				break
			if parent_id == -1:
				for pi in i:
					for di2 in 4:
						var cc: Vector2i = cells[pi] + DIRS[di2]
						if not cell_to_id.has(cc):
							parent_id = pi
							chosen_dir = DIRS[di2]
							break
					if parent_id != -1:
						break
		if parent_id == -1:
			break
		var new_cell: Vector2i = cells[parent_id] + chosen_dir
		cell_to_id[new_cell] = cells.size()
		cells.append(new_cell)
		parents.append(parent_id)

	var room_count: int = cells.size()
	var adj: Array = []
	for _i in room_count:
		adj.append([])
	for i in range(1, room_count):
		(adj[parents[i]] as Array).append(i)
		(adj[i] as Array).append(parents[i])

	# -----------------------------------------------------------------------
	# 2. Exit (farthest BFS), two console rooms, blast-door leaf rooms.
	# -----------------------------------------------------------------------
	var dist: Array[int] = _bfs_distances(room_count, adj, 0)
	var exit_room := 0
	var best_dist := -1
	for i in room_count:
		if dist[i] > best_dist:
			best_dist = dist[i]
			exit_room = i

	var consoles: Array[int] = []
	var internal_candidates: Array[int] = []
	var leaf_pool: Array[int] = []
	for i in range(1, room_count):
		if i == exit_room:
			continue
		if (adj[i] as Array).size() >= 2:
			internal_candidates.append(i)
		else:
			leaf_pool.append(i)
	if internal_candidates.size() >= 2:
		consoles = _sample_unique(rng, 2, internal_candidates)
	else:
		consoles.append_array(internal_candidates)
		while consoles.size() < 2 and not leaf_pool.is_empty():
			var pick: int = rng.randi_range(0, leaf_pool.size() - 1)
			consoles.append(leaf_pool[pick])
			leaf_pool.remove_at(pick)
	consoles.sort()
	var console_a: int = consoles[0]
	var console_b: int = consoles[1]

	var blast_candidates: Array[int] = []
	for i in range(1, room_count):
		if i == exit_room or i == console_a or i == console_b:
			continue
		if (adj[i] as Array).size() == 1:
			blast_candidates.append(i)
	var blast_want: int = clampi(1 + floori(float(floor_n) / 3.0), 1, 2)
	var blast_rooms: Array[int] = _sample_unique(rng, mini(blast_want, blast_candidates.size()), blast_candidates)
	blast_rooms.sort()

	# -----------------------------------------------------------------------
	# 3. Hero rooms: 2 (floors 1-2), 3 (3-5) or 4 (6+) per floor. The exit room is
	#    always the freight lift_bay; on floors with >= 3 heroes Console A doubles
	#    as the control_archive hero room; the remaining slots get distinct
	#    archetypes from the reactor / specimen / storage (and control) pool.
	# -----------------------------------------------------------------------
	var hero_target: int = clampi(2 + (1 if floor_n >= 3 else 0) + (1 if floor_n >= 6 else 0), 2, 4)
	var hero_by_room: Dictionary = {exit_room: "lift_bay"}
	var kind_pool: Array = ["reactor_hall", "specimen_chamber", "collapsed_storage", "control_archive"]
	_shuffle(rng, kind_pool)
	var hero_slots_left: int = hero_target - 1
	if hero_slots_left > 0 and hero_target >= 3:
		hero_by_room[console_a] = "control_archive"
		kind_pool.erase("control_archive")
		hero_slots_left -= 1
	# Console rooms never become landmark hero rooms: a console sits at its room's centre, so a
	# reactor / specimen / storage hero there would bury it inside the keep-out island. (Console A
	# still doubles as the centre-free control_archive on floors with >= 3 heroes.)
	var hero_cand: Array = []
	for i in range(1, room_count):
		if not hero_by_room.has(i) and i != console_a and i != console_b:
			hero_cand.append(i)
	_shuffle(rng, hero_cand)
	for k in mini(hero_slots_left, hero_cand.size()):
		hero_by_room[int(hero_cand[k])] = str(kind_pool[k % kind_pool.size()])

	# -----------------------------------------------------------------------
	# 4. Footprints + ceilings: start 12x12, heroes per spec (14-18 m, 5.0-6.5 m),
	#    standard rooms 8/10/12 m at 2.9 m (half extents drawn from the RNG).
	# -----------------------------------------------------------------------
	var half_sizes: Array[Vector2] = [Vector2(START_SIZE * 0.5, START_SIZE * 0.5)]
	var heights: Array[float] = [START_HEIGHT]
	for i in range(1, room_count):
		if hero_by_room.has(i):
			var spec: Dictionary = HERO_SPECS[str(hero_by_room[i])]
			var hsize: Vector2 = spec["size"]
			half_sizes.append(hsize * 0.5)
			heights.append(float(spec["height"]))
		else:
			var sx: float = float(rng.randi_range(4, 6))   # 8, 10 or 12 m
			var sz: float = float(rng.randi_range(4, 6))
			half_sizes.append(Vector2(sx, sz))
			heights.append(STD_HEIGHT)

	var centers: Array[Vector3] = []
	var sizes: Array[Vector2] = []
	for i in room_count:
		centers.append(Vector3(float(cells[i].x) * GRID_SPACING, 0.0, float(cells[i].y) * GRID_SPACING))
		sizes.append(Vector2(half_sizes[i].x * 2.0, half_sizes[i].y * 2.0))

	var edges: Array = []
	for i in range(1, room_count):
		var a: int = parents[i]
		var b: int = i
		var door_a: Vector3 = _door_position(centers[a], half_sizes[a], centers[b])
		var door_b: Vector3 = _door_position(centers[b], half_sizes[b], centers[a])
		edges.append({"a": a, "b": b, "door_a": door_a, "door_b": door_b})

	# -----------------------------------------------------------------------
	# 5. Room dicts (backward compatible keys + height / is_hero / hero_archetype).
	# -----------------------------------------------------------------------
	var rooms: Array = []
	for i in room_count:
		var keep_out := 0.0
		if hero_by_room.has(i):
			var kspec: Dictionary = HERO_SPECS[str(hero_by_room[i])]
			keep_out = float(kspec.get("keep_out", 0.0))
		rooms.append({
			"id": i,
			"cell": cells[i],
			"center": centers[i],
			"size": sizes[i],
			"height": heights[i],
			"type": "normal",
			"is_hero": hero_by_room.has(i),
			"hero_archetype": str(hero_by_room.get(i, "")),
			"keep_out_radius": keep_out,
			"edges": [],
		})
	(rooms[0] as Dictionary)["type"] = "start"
	(rooms[exit_room] as Dictionary)["type"] = "exit"
	(rooms[console_a] as Dictionary)["type"] = "console_a"
	(rooms[console_b] as Dictionary)["type"] = "console_b"
	for e in edges:
		var ed: Dictionary = e
		var ra: Dictionary = rooms[int(ed["a"])]
		var rb: Dictionary = rooms[int(ed["b"])]
		(ra["edges"] as Array).append({"to": int(ed["b"]), "door_self": ed["door_a"], "door_other": ed["door_b"]})
		(rb["edges"] as Array).append({"to": int(ed["a"]), "door_self": ed["door_b"], "door_other": ed["door_a"]})

	var hero_rooms: Array[int] = []
	for i in room_count:
		if hero_by_room.has(i):
			hero_rooms.append(i)

	# -----------------------------------------------------------------------
	# 6. Enemies: 5 + floor/2 clamped to 5..10 (floor 1 = 5, floors 2-3 = 6, 4-5 = 7,
	#    6-7 = 8, 8-9 = 9, floor 10+ = 10 cap). Guaranteed at least one of each of the five
	#    kinds (mimic, listener, lurker, watcher, gloam) on every floor; extras beyond the
	#    base five come from a deterministic floor-rotated five-kind cycle (so balanced across
	#    all kinds - at the 10-enemy cap every floor is 2 of each kind). One shared plan RNG
	#    stream is kept for all placement; rooms are at least two graph steps away from the
	#    start bay (M5 spawn distance), never blast-door leaf rooms; distance-1 rooms only if
	#    no deeper room exists at all.
	# -----------------------------------------------------------------------
	var enemy_count: int = clampi(5 + half_floor, 5, 10)
	var enemy_kinds: Array = ["mimic", "listener", "lurker", "watcher", "gloam"]
	var extra_order: Array = ["mimic", "listener", "lurker", "watcher", "gloam"]
	var extra_n: int = enemy_count - enemy_kinds.size()
	if extra_n > 0:
		var rot_start: int = posmod(floor_n, extra_order.size())
		for _k in extra_n:
			enemy_kinds.append(str(extra_order[(rot_start + _k) % extra_order.size()]))
	_shuffle(rng, enemy_kinds)
	var enemies: Array = []
	var non_start_pool: Array[int] = _ids_excluding(room_count, [0])
	# Preferred pool: non-start rooms with BFS distance >= 2 from the start room that are not
	# blast-door leaf rooms (a lockdown would seal a lurker inside until the 18 s failsafe).
	var far_pool: Array[int] = []
	var near_pool: Array[int] = []
	for pool_rid_v in non_start_pool:
		var pool_rid: int = int(pool_rid_v)
		if blast_rooms.has(pool_rid):
			continue
		if int(dist[pool_rid]) >= 2:
			far_pool.append(pool_rid)
		else:
			near_pool.append(pool_rid)
	var enemy_pool: Array[int] = far_pool
	if enemy_pool.is_empty():
		enemy_pool = near_pool
	if enemy_pool.is_empty():
		enemy_pool = non_start_pool
	for i in enemy_count:
		var kind: String = str(enemy_kinds[i])
		var rid: int = enemy_pool[rng.randi_range(0, enemy_pool.size() - 1)]
		var clr: Vector2 = _clearance(rooms[rid], "enemy")
		var pos: Vector3 = _pick_point(rng, rooms[rid], clr.x, clr.y, [], 1.2, 0.55)
		enemies.append({"kind": kind, "room": rid, "position": pos, "name": "Enemy_%03d" % i})

	# -----------------------------------------------------------------------
	# 7. Traps: blast doors on leaf rooms, tripwires across the 2.3 m corridors at
	#    doorways (beam span 2.1 m), gas vents in rooms (never start).
	# -----------------------------------------------------------------------
	var traps: Array = []
	for bi in blast_rooms.size():
		var rid2: int = blast_rooms[bi]
		var room2: Dictionary = rooms[rid2]
		var e0: Dictionary = (room2["edges"] as Array)[0]
		var nb_room: Dictionary = rooms[int(e0["to"])]
		var room_center: Vector3 = room2["center"]
		var nb_center: Vector3 = nb_room["center"]
		var out_dir := Vector3(nb_center.x - room_center.x, 0.0, nb_center.z - room_center.z).normalized()
		var door_c: Vector3 = e0["door_self"]
		traps.append({
			"kind": "blast_door",
			"room": rid2,
			"config": {
				"room_id": rid2,
				"room_center": room_center,
				"door_center": door_c,
				"outside_dir": out_dir,
				"corridor_axis": out_dir,
				"width": DOOR_WIDTH,
				"room_size": room2["size"],
				"door_height": DOOR_HEIGHT,
				"corridor_width": CORRIDOR_WIDTH,
				"corridor_height": CORRIDOR_HEIGHT,
			},
			"name": "BlastDoor_%02d" % bi,
		})

	var trip_count: int = clampi(1 + half_floor, 1, 4)
	var edge_indices: Array[int] = []
	for ei in edges.size():
		edge_indices.append(ei)
	var trip_edges: Array[int] = _sample_unique(rng, mini(trip_count, edge_indices.size()), edge_indices)
	trip_edges.sort()
	for ti in trip_edges.size():
		var te: Dictionary = edges[trip_edges[ti]]
		var da: Vector3 = te["door_a"]
		var db: Vector3 = te["door_b"]
		var axis_v := Vector3(db.x - da.x, 0.0, db.z - da.z)
		var gap: float = axis_v.length()
		var axis := axis_v / maxf(gap, 0.001)
		var perp := Vector3(-axis.z, 0.0, axis.x)
		var from_a: bool = rng.randi_range(0, 1) == 0
		var t_off: float = 1.25 if from_a else maxf(1.25, gap - 1.25)
		var beam_center := Vector3(da.x + axis.x * t_off, 1.0, da.z + axis.z * t_off)
		var half_span := CORRIDOR_WIDTH * 0.5 - 0.10    # 1.05 m -> 2.1 m beam inside the 2.3 m corridor
		var wa := Vector3(beam_center.x - perp.x * half_span, 1.0, beam_center.z - perp.z * half_span)
		var wb := Vector3(beam_center.x + perp.x * half_span, 1.0, beam_center.z + perp.z * half_span)
		traps.append({
			"kind": "tripwire",
			"room": int(te["a"]) if from_a else int(te["b"]),
			"config": {"a": wa, "b": wb, "damage": 25 + 3 * floor_n, "corridor_width": CORRIDOR_WIDTH, "corridor_height": CORRIDOR_HEIGHT},
			"name": "Tripwire_%02d" % ti,
		})

	var vent_count: int = clampi(1 + half_floor, 1, 4)
	var vent_rooms: Array[int] = _sample_unique(rng, mini(vent_count, non_start_pool.size()), non_start_pool)
	vent_rooms.sort()
	var reserved_points: Array = []
	for vi in vent_rooms.size():
		var vrid: int = vent_rooms[vi]
		var vclr: Vector2 = _clearance(rooms[vrid], "vent")
		var vpos: Vector3 = _pick_point(rng, rooms[vrid], vclr.x, vclr.y, reserved_points, 1.6, 0.9)
		reserved_points.append(vpos)
		traps.append({
			"kind": "vent",
			"room": vrid,
			"config": {"position": vpos, "radius": 2.0, "duration": 8.0},
			"name": "Vent_%02d" % vi,
		})

	# -----------------------------------------------------------------------
	# 8. Loot (power cells exactly `power_required` in distinct rooms, etc.).
	# -----------------------------------------------------------------------
	var loot: Array = []
	var occupied: Array = []

	var cell_rooms: Array[int] = _sample_unique(rng, power_required, non_start_pool)
	cell_rooms.sort()
	for rid3 in cell_rooms:
		_place_loot(rng, rooms, loot, occupied, "power_cell", 1, rid3)

	var keycard_n: int = rng.randi_range(1, 2)
	var keycard_rooms: Array[int] = _sample_unique(rng, keycard_n, non_start_pool)
	keycard_rooms.sort()
	for rid4 in keycard_rooms:
		_place_loot(rng, rooms, loot, occupied, "keycard", 1, rid4)

	var baton_n: int = rng.randi_range(1, 2)
	var baton_rooms: Array[int] = _sample_unique(rng, baton_n, non_start_pool)
	baton_rooms.sort()
	for rid5 in baton_rooms:
		_place_loot(rng, rooms, loot, occupied, "stun_baton", 1, rid5)

	var sensor_n: int = rng.randi_range(1, 2)
	var sensor_rooms: Array[int] = _sample_unique(rng, sensor_n, non_start_pool)
	sensor_rooms.sort()
	for rid6 in sensor_rooms:
		_place_loot(rng, rooms, loot, occupied, "motion_sensor", 1, rid6)

	var battery_n: int = 3 + half_floor
	for _b in battery_n:
		var brid: int = non_start_pool[rng.randi_range(0, non_start_pool.size() - 1)]
		_place_loot(rng, rooms, loot, occupied, "battery_pack", 1, brid)

	var research_n: int = clampi(4 + floori(float(floor_n) / 3.0) + rng.randi_range(0, 1), 4, 9)
	for _r in research_n:
		var rrid: int = non_start_pool[rng.randi_range(0, non_start_pool.size() - 1)]
		_place_loot(rng, rooms, loot, occupied, "research_data", rng.randi_range(15, 35), rrid)

	var scrap_n: int = clampi(4 + floori(float(floor_n) / 4.0) + rng.randi_range(0, 1), 4, 9)
	for _s in scrap_n:
		var srid: int = non_start_pool[rng.randi_range(0, non_start_pool.size() - 1)]
		_place_loot(rng, rooms, loot, occupied, "scrap", rng.randi_range(5, 12), srid)

	# One extra walkie-talkie in the start staging bay.
	var start_center: Vector3 = centers[0]
	var walkie_pos := Vector3(start_center.x + 2.0, 0.0, start_center.z - 2.0)
	occupied.append(walkie_pos)
	loot.append({"item_id": "walkie_talkie", "count": 1, "room": 0, "position": walkie_pos})
	for i in loot.size():
		(loot[i] as Dictionary)["name"] = "Item_%03d" % i

	# -----------------------------------------------------------------------
	# 9. Supply caches (1-2) in ordinary rooms, keycard locked.
	# -----------------------------------------------------------------------
	var cache_n: int = rng.randi_range(1, 2)
	var cache_pool: Array[int] = []
	for i in range(1, room_count):
		if i == exit_room or i == console_a or i == console_b:
			continue
		cache_pool.append(i)
	if cache_pool.size() < cache_n:
		for i in range(1, room_count):
			if i != exit_room and not cache_pool.has(i):
				cache_pool.append(i)
	var cache_rooms: Array[int] = _sample_unique(rng, mini(cache_n, cache_pool.size()), cache_pool)
	cache_rooms.sort()
	var caches: Array = []
	for ci in cache_rooms.size():
		var crid: int = cache_rooms[ci]
		var cclr: Vector2 = _clearance(rooms[crid], "cache")
		var cpos: Vector3 = _pick_point(rng, rooms[crid], cclr.x, cclr.y, occupied, 1.5, 1.0)
		occupied.append(cpos)
		var contents: Array = []
		contents.append({"item_id": "battery_pack", "count": 1})
		contents.append({"item_id": "research_data", "count": rng.randi_range(20, 35)})
		contents.append({"item_id": "scrap", "count": rng.randi_range(8, 12)})
		var bonus_roll: float = rng.randf()
		if bonus_roll < 0.4:
			contents.append({"item_id": "motion_sensor", "count": 1})
		elif bonus_roll < 0.75:
			contents.append({"item_id": "stun_baton", "count": 1})
		else:
			contents.append({"item_id": "battery_pack", "count": 1})
		caches.append({"room": crid, "position": cpos, "name": "Cache_%02d" % ci, "contents": contents})

	# -----------------------------------------------------------------------
	# 10. Hiding-spot specs: 2 seeded dark corners per room + occasional vent recess side.
	#     Only the RNG draws happen here (same draw order as always); the specs are resolved into
	#     validated points after props are placed, so spots never land in crates, hero set pieces,
	#     keep-out islands, doorway lanes, pickups or each other.
	# -----------------------------------------------------------------------
	var hide_specs: Array = []
	for room in rooms:
		var rdict: Dictionary = room
		var first_corner: int = rng.randi_range(0, 3)
		var vent_side := ""
		if rng.randf() < 0.42:
			var door_sides: Array = []
			for e in (rdict["edges"] as Array):
				var ds: Vector3 = ((e as Dictionary)["door_self"] as Vector3) - (rdict["center"] as Vector3)
				if absf(ds.x) > absf(ds.z):
					door_sides.append("E" if ds.x > 0.0 else "W")
				else:
					door_sides.append("S" if ds.z > 0.0 else "N")
			var free_sides: Array = []
			for sd in SIDES:
				if not door_sides.has(sd):
					free_sides.append(sd)
			if not free_sides.is_empty():
				vent_side = str(free_sides[rng.randi_range(0, free_sides.size() - 1)])
		hide_specs.append({"room": int(rdict["id"]), "corner_first": first_corner, "vent_side": vent_side})
	var hide_spots: Array = []

	# -----------------------------------------------------------------------
	# 11. Lighting plan (live practicals only; dead fixtures are geometry dressing).
	# -----------------------------------------------------------------------
	var lights: Array = []
	for room in rooms:
		_plan_room_lights(rng, room, lights)
	# Guarantee at least one ordinary (non-console, non-hero, non-start) room stays fully dark
	# on every floor, even if the seeded gate lit every ordinary room (true-darkness pacing).
	var ordinary_ids: Array[int] = []
	var ordinary_dark := false
	for room in rooms:
		var rr_ld: Dictionary = room
		if bool(rr_ld.get("is_hero", false)):
			continue
		var t_ld: String = str(rr_ld.get("type", ""))
		if t_ld == "start" or t_ld == "console_a" or t_ld == "console_b":
			continue
		var rid_ld: int = int(rr_ld["id"])
		ordinary_ids.append(rid_ld)
		var has_ld := false
		for l_v in lights:
			if int((l_v as Dictionary).get("room", -1)) == rid_ld:
				has_ld = true
				break
		if not has_ld:
			ordinary_dark = true
	if not ordinary_dark and not ordinary_ids.is_empty():
		var drop_rid_ld: int = ordinary_ids[ordinary_ids.size() - 1]
		var kept_ld: Array = []
		for l_v in lights:
			if int((l_v as Dictionary).get("room", -1)) != drop_rid_ld:
				kept_ld.append(l_v)
		lights = kept_ld

	# -----------------------------------------------------------------------
	# 12. Crates (standard rooms only; hero rooms are dressed by archetype).
	# -----------------------------------------------------------------------
	var props: Array = []
	# Crates stay clear of loot / cache points (incl. the cache's probe teleport offset), walkie,
	# enemies and gas vents.
	var prop_avoid: Array = occupied.duplicate()
	for ed_v in enemies:
		prop_avoid.append((ed_v as Dictionary)["position"])
	for tr_v in traps:
		var trd: Dictionary = tr_v
		if str(trd["kind"]) == "vent":
			prop_avoid.append((trd["config"] as Dictionary)["position"])
	for room in rooms:
		var rdict2: Dictionary = room
		if bool(rdict2.get("is_hero", false)):
			continue
		var want_props: int = 1 + (1 if rng.randf() < 0.45 else 0)
		var placed := 0
		for _p in want_props:
			for _attempt in 16:
				var pcenter: Vector3 = rdict2["center"]
				var psz: Vector2 = rdict2["size"]
				var phx: float = psz.x * 0.5
				var phz: float = psz.y * 0.5
				var side: int = rng.randi_range(0, 3)
				var crate_size := Vector3(rng.randf_range(0.9, 1.3), rng.randf_range(0.8, 1.25), rng.randf_range(0.9, 1.3))
				var along_range: float
				if side == 0 or side == 1:
					along_range = maxf(0.35, phx - 1.5)
				else:
					along_range = maxf(0.35, phz - 1.5)
				var along: float = rng.randf_range(-along_range, along_range)
				var wall_gap := 0.27
				var ppos := Vector3.ZERO
				if side == 0:  # north wall
					ppos = Vector3(pcenter.x + along, crate_size.y * 0.5, pcenter.z - phz + wall_gap + crate_size.z * 0.5)
				elif side == 1:  # south wall
					ppos = Vector3(pcenter.x + along, crate_size.y * 0.5, pcenter.z + phz - wall_gap - crate_size.z * 0.5)
				elif side == 2:  # west wall
					ppos = Vector3(pcenter.x - phx + wall_gap + crate_size.x * 0.5, crate_size.y * 0.5, pcenter.z + along)
				else:  # east wall
					ppos = Vector3(pcenter.x + phx - wall_gap - crate_size.x * 0.5, crate_size.y * 0.5, pcenter.z + along)
				if not _prop_spot_ok(rdict2, ppos, crate_size, prop_avoid, props):
					continue
				props.append({"pos": ppos, "size": crate_size, "room": int(rdict2["id"])})
				placed += 1
				break

	# Resolve the hiding-spot specs now that crates exist (validated against walls, doorways,
	# keep-out islands, crates, hero set-pieces, pickups, enemies and previously accepted spots).
	hide_spots = _resolve_hide_spots(rooms, props, loot, caches, enemies, traps, hide_specs)

	return {
		"seed": seed_value,
		"floor": floor_n,
		"rooms": rooms,
		"edges": edges,
		"room_count": room_count,
		"power_cells_required": power_required,
		"start_room": 0,
		"exit_room": exit_room,
		"console_rooms": [console_a, console_b],
		"hero_rooms": hero_rooms,
		"hero_count": hero_rooms.size(),
		"loot": loot,
		"enemies": enemies,
		"traps": traps,
		"caches": caches,
		"hide_spots": hide_spots,
		"lights": lights,
		"props": props,
		"dims": {
			"grid_spacing": GRID_SPACING, "corridor_width": CORRIDOR_WIDTH, "corridor_height": CORRIDOR_HEIGHT,
			"door_width": DOOR_WIDTH, "door_height": DOOR_HEIGHT, "wall_t": WALL_T,
			"start_size": START_SIZE, "std_height": STD_HEIGHT,
		},
	}


# ---------------------------------------------------------------------------
# Placement helpers
# ---------------------------------------------------------------------------

## (boundary margin, minimum distance from room centre) for a placement kind.
func _clearance(room: Dictionary, kind: String) -> Vector2:
	if bool(room.get("is_hero", false)):
		var arch: String = str(room.get("hero_archetype", ""))
		match kind:
			"loot":
				if arch == "lift_bay":
					return Vector2(2.8, 4.2)
				if arch == "control_archive":
					return Vector2(2.7, 4.5)
				return Vector2(2.8, 5.2)
			"cache":
				return Vector2(2.9, 5.0)
			"enemy":
				return Vector2(2.9, 5.0)
			"vent":
				return Vector2(3.0, 5.3)
	else:
		match kind:
			"loot":
				return Vector2(1.75, 1.55)
			"cache":
				return Vector2(1.85, 1.7)
			"enemy":
				return Vector2(1.85, 1.55)
			"vent":
				return Vector2(1.85, 1.8)
	return Vector2(1.85, 1.7)


func _place_loot(rng: RandomNumberGenerator, rooms: Array, loot: Array, occupied: Array, item_id: String, count: int, rid: int) -> void:
	var clr: Vector2 = _clearance(rooms[rid], "loot")
	var pos: Vector3 = _pick_point(rng, rooms[rid], clr.x, clr.y, occupied, 1.1, 0.55)
	occupied.append(pos)
	loot.append({"item_id": item_id, "count": count, "room": rid, "position": pos})


func _pick_point(rng: RandomNumberGenerator, room: Dictionary, margin: float, avoid_center: float, avoid_points: Array, avoid_radius: float = 1.3, obs_pad: float = 0.5) -> Vector3:
	var center: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var limit_x: float = maxf(0.5, sz.x * 0.5 - margin)
	var limit_z: float = maxf(0.5, sz.y * 0.5 - margin)
	var fixed_obs: Array = _room_fixed_obstacles(room)
	for _attempt in 16:
		var px: float = center.x + rng.randf_range(-limit_x, limit_x)
		var pz: float = center.z + rng.randf_range(-limit_z, limit_z)
		if _point_ok_for_pick(px, pz, center, limit_x, limit_z, avoid_center, avoid_points, avoid_radius, fixed_obs, obs_pad):
			return Vector3(px, 0.0, pz)
	# Deterministic fallback: walk room-extreme offsets (diagonals first).
	var dirs: Array = [
		Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1),
		Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
	]
	var start_i: int = rng.randi_range(0, dirs.size() - 1)
	for k in dirs.size():
		var d: Vector2 = dirs[(start_i + k) % dirs.size()]
		var px2: float = center.x + d.x * limit_x * 0.92
		var pz2: float = center.z + d.y * limit_z * 0.92
		if _point_ok_for_pick(px2, pz2, center, limit_x, limit_z, avoid_center, avoid_points, avoid_radius, fixed_obs, obs_pad):
			return Vector3(px2, 0.0, pz2)
	# Deterministic 7x7 grid scan (covers tight hero rooms with big set pieces / wall props).
	for gi in 7:
		for gj in 7:
			var fx: float = float(gi) / 6.0 * 2.0 - 1.0
			var fz: float = float(gj) / 6.0 * 2.0 - 1.0
			var gx: float = center.x + fx * limit_x * 0.94
			var gz: float = center.z + fz * limit_z * 0.94
			if _point_ok_for_pick(gx, gz, center, limit_x, limit_z, avoid_center, avoid_points, avoid_radius, fixed_obs, obs_pad):
				return Vector3(gx, 0.0, gz)
	var ang: float = rng.randf_range(0.0, TAU)
	return Vector3(center.x + cos(ang) * limit_x, 0.0, center.z + sin(ang) * limit_z)


## Clearance predicate shared by the random attempts, extreme fallbacks and grid scan of
## `_pick_point`: inside the allowed box, away from the centre keep-out, the avoid list and the
## room's fixed obstacles (hero set pieces, console desks/racks, start-room locker/crate).
func _point_ok_for_pick(px: float, pz: float, center: Vector3, limit_x: float, limit_z: float, avoid_center: float, avoid_points: Array, avoid_radius: float, fixed_obs: Array, obs_pad: float) -> bool:
	if absf(px - center.x) > limit_x + 0.001 or absf(pz - center.z) > limit_z + 0.001:
		return false
	if Vector2(px - center.x, pz - center.z).length() < avoid_center:
		return false
	for q in avoid_points:
		var qv: Vector3 = q
		if Vector2(px - qv.x, pz - qv.z).length() < avoid_radius:
			return false
	for ob_v in fixed_obs:
		var ob: Dictionary = ob_v
		var oc: Vector3 = ob["c"]
		var oh: Vector2 = ob["h"]
		if absf(px - center.x - oc.x) <= oh.x + obs_pad and absf(pz - center.z - oc.z) <= oh.y + obs_pad:
			return false
	return true


func _prop_center_keep(room: Dictionary) -> float:
	if bool(room.get("is_hero", false)):
		var arch: String = str(room.get("hero_archetype", ""))
		if arch == "lift_bay" or arch == "control_archive":
			return 4.2
		return 5.2
	return 2.0


func _prop_spot_ok(room: Dictionary, pos: Vector3, size: Vector3, occupied: Array, props: Array) -> bool:
	var hx_c: float = size.x * 0.5
	var hz_c: float = size.z * 0.5
	var center: Vector3 = room["center"]
	var center_keep: float = _prop_center_keep(room)
	if absf(pos.x - center.x) < center_keep + hx_c + 0.25 and absf(pos.z - center.z) < center_keep + hz_c + 0.25:
		return false
	# Never block a 2.0 m doorway (+ margin on both sides).
	var door_keep: float = DOOR_WIDTH * 0.5 + 0.45
	for e in ((room as Dictionary)["edges"] as Array):
		var door: Vector3 = ((e as Dictionary)["door_self"] as Vector3)
		if absf(pos.x - door.x) < door_keep + hx_c and absf(pos.z - door.z) < door_keep + hz_c:
			return false
	# Keep loot / caches / enemies / vents clear of crates. 1.2 m covers the cache's probe
	# teleport offset (+0.8, +0.8) plus player radius, and the enemy capsule radius.
	for q in occupied:
		var qv: Vector3 = q
		if absf(qv.x - pos.x) < hx_c + 1.2 and absf(qv.z - pos.z) < hz_c + 1.2:
			return false
	for p in props:
		var pd: Dictionary = p
		var ppos: Vector3 = pd["pos"]
		var psize: Vector3 = pd["size"]
		if absf(ppos.x - pos.x) < (psize.x + size.x) * 0.5 + 0.25 and absf(ppos.z - pos.z) < (psize.z + size.z) * 0.5 + 0.25:
			return false
	# Never clip the room's own set dressing (start locker/crate, console desk/rack, hero pieces).
	for ob_v in _room_fixed_obstacles(room):
		var ob: Dictionary = ob_v
		var oc: Vector3 = ob["c"]
		var oh: Vector2 = ob["h"]
		if absf(pos.x - center.x - oc.x) <= oh.x + hx_c + 0.15 and absf(pos.z - center.z - oc.z) <= oh.y + hz_c + 0.15:
			return false
	return true


# ---------------------------------------------------------------------------
# Hiding-spot resolution + fixed obstacle footprints (standard dressing + hero set pieces)
# ---------------------------------------------------------------------------

## Fixed blockers inside any room (relative to the room centre, xz AABB):
##  - hero rooms: set-piece blockers + large wall props (see `_hero_hide_obstacles`);
##  - start room: corner locker bank + corner crate;
##  - console rooms: archive desk on the first doorway-free wall + opposite-corner server rack
##    (mirrors `_build_standard_room`, including its local-RNG along-wall offset).
## Used by pickup / cache / enemy / vent placement, crate placement and hide-spot validation.
func _room_fixed_obstacles(room: Dictionary) -> Array:
	if bool(room.get("is_hero", false)):
		return _hero_hide_obstacles(room)
	var out: Array = []
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var rtype: String = str(room["type"])
	if rtype == "start":
		out.append({"c": Vector3(-hx + 0.56, 0.0, hz - 2.1), "h": Vector2(0.31, 0.6)})
		out.append({"c": Vector3(hx - 1.15, 0.0, -hz + 1.15), "h": Vector2(0.55, 0.45)})
	elif rtype == "console_a" or rtype == "console_b":
		var doors: Dictionary = _room_doors(room)
		var wall: String = _pick_doorless_side(doors, ["E", "W", "N", "S"])
		if wall != "":
			var rid: int = int(room["id"])
			var lrng: RandomNumberGenerator = _local_rng("std:%d:%d:%d" % [int(_geo_plan.get("seed", 0)), int(_geo_plan.get("floor", 1)), rid])
			var along: float = -lrng.randf_range(1.15, 1.5) if hx > 5.6 else 0.0
			var inset: float = WALL_T * 0.5 + 0.62
			var desk_rel := Vector3.ZERO
			var desk_half := Vector2(0.5, 0.8)
			match wall:
				"N":
					desk_rel = Vector3(along, 0.0, -hz + inset)
					desk_half = Vector2(0.8, 0.5)
				"S":
					desk_rel = Vector3(along, 0.0, hz - inset)
					desk_half = Vector2(0.8, 0.5)
				"W":
					desk_rel = Vector3(-hx + inset, 0.0, along)
					desk_half = Vector2(0.5, 0.8)
				_:
					desk_rel = Vector3(hx - inset, 0.0, along)
					desk_half = Vector2(0.5, 0.8)
			out.append({"c": desk_rel, "h": desk_half})
		var rack_rel: Vector3 = Vector3(-(hx - 0.85), 0.0, -(hz - 1.3)) if wall != "W" else Vector3(hx - 0.95, 0.0, -(hz - 1.3))
		out.append({"c": rack_rel, "h": Vector2(0.45, 0.45)})
	return out

## Axis-aligned obstacles inside a hero room (collider blockers + large wall props), relative to
## the room centre: [{ "c": Vector3(rel_x, 0, rel_z), "h": Vector2(half_x, half_z) }].
## Mirrors the `_build_hero_*` geometry so hiding spots never resolve inside set dressing.
func _hero_hide_obstacles(room: Dictionary) -> Array:
	var out: Array = []
	var arch: String = str(room.get("hero_archetype", ""))
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	match arch:
		"lift_bay":
			out.append({"c": Vector3(-hx + 1.88, 0.0, -hz + 1.2), "h": Vector2(1.3, 0.6)})    # crate stack A
			out.append({"c": Vector3(hx - 1.3, 0.0, hz - 1.2), "h": Vector2(0.75, 0.6)})      # crate stack B
			out.append({"c": Vector3(hx - 0.88, 0.0, 3.3), "h": Vector2(0.46, 0.5)})          # server rack
			out.append({"c": Vector3(-hx + 0.56, 0.0, -3.4), "h": Vector2(0.3, 0.61)})       # locker bank
			for bp in [Vector3(hx - 1.15, 0.0, -hz + 1.2), Vector3(hx - 1.95, 0.0, -hz + 1.12), Vector3(-hx + 1.25, 0.0, hz - 1.25)]:
				out.append({"c": bp as Vector3, "h": Vector2(0.38, 0.38)})                     # barrels
		"reactor_hall":
			out.append({"c": Vector3(0.0, 0.0, 0.3), "h": Vector2(2.45, 2.65)})              # turbine plinth
			for sx in [-1.0, 1.0]:
				out.append({"c": Vector3(float(sx) * 6.2, 0.0, hz - 1.1), "h": Vector2(1.0, 0.63)})   # gensets
			out.append({"c": Vector3(-hx + 1.6, 0.0, hz - 1.2), "h": Vector2(1.1, 0.6)})      # corner crate stack
			out.append({"c": Vector3(hx - 1.15, 0.0, -hz + 1.2), "h": Vector2(0.5, 0.35)})    # rack
			out.append({"c": Vector3(-hx + 1.25, 0.0, -hz + 1.25), "h": Vector2(0.55, 0.55)}) # corner crate
			for bp2 in [Vector3(hx - 1.2, 0.0, hz - 1.2), Vector3(hx - 2.0, 0.0, hz - 1.25), Vector3(-hx + 1.2, 0.0, -2.6)]:
				out.append({"c": bp2 as Vector3, "h": Vector2(0.38, 0.38)})                     # barrels
		"specimen_chamber":
			out.append({"c": Vector3(0.0, 0.0, -0.4), "h": Vector2(1.9, 2.05)})              # tank plinth
			for tp in [Vector3(-hx + 1.45, 0.0, hz - 1.7), Vector3(hx - 1.45, 0.0, hz - 3.3), Vector3(-hx + 1.5, 0.0, -hz + 1.9)]:
				out.append({"c": tp as Vector3, "h": Vector2(0.45, 0.53)})                      # small culture tanks
			out.append({"c": Vector3(hx - 1.2, 0.0, -hz + 1.2), "h": Vector2(0.63, 0.6)})     # corner crate stack
			out.append({"c": Vector3(-hx + 0.7, 0.0, hz - 0.75), "h": Vector2(0.35, 0.35)})   # pipe elbow
			out.append({"c": Vector3(hx - 0.75, 0.0, -hz + 0.7), "h": Vector2(0.35, 0.35)})   # pipe elbow
		"collapsed_storage":
			out.append({"c": Vector3(-1.85, 0.0, -1.05), "h": Vector2(1.475, 1.125)})        # collapsed stack A
			out.append({"c": Vector3(2.15, 0.0, 1.05), "h": Vector2(1.2, 0.9)})              # collapsed stack B
			out.append({"c": Vector3(3.05, 0.0, -1.55), "h": Vector2(0.6, 0.6)})              # stray crate B1
			out.append({"c": Vector3(2.3, 0.0, -1.7), "h": Vector2(0.6, 0.6)})                # stray crate B2
			out.append({"c": Vector3(-hx + 1.05, 0.0, -hz + 0.72), "h": Vector2(0.61, 0.31)}) # lockers
			out.append({"c": Vector3(hx - 1.05, 0.0, -hz + 0.72), "h": Vector2(0.61, 0.31)})
			out.append({"c": Vector3(-(hx - 2.6), 0.0, hz - 1.12), "h": Vector2(1.0, 0.5)})  # bunks
			out.append({"c": Vector3(hx - 2.6, 0.0, hz - 1.12), "h": Vector2(1.0, 0.5)})
			out.append({"c": Vector3(-4.4, 0.0, 3.4), "h": Vector2(1.75, 1.05)})             # fallen beam (visual)
			out.append({"c": Vector3(0.4, 0.0, 2.7), "h": Vector2(0.9, 0.8)})                 # debris slab (visual)
			for bp3 in [Vector3(-hx + 1.3, 0.0, 2.1), Vector3(-hx + 1.22, 0.0, 2.95), Vector3(hx - 1.35, 0.0, hz - 1.35), Vector3(0.95, 0.0, 3.05)]:
				out.append({"c": bp3 as Vector3, "h": Vector2(0.38, 0.38)})                     # barrels + stray crate
		"control_archive":
			var doors: Dictionary = _room_doors(room)
			var back: String = _pick_doorless_side(doors, ["N", "S", "W", "E"])
			if back == "":
				out.append({"c": Vector3(hx - 3.5, 0.0, hz - 3.5), "h": Vector2(1.15, 1.15)})
			else:
				var center_dir := Vector3.ZERO
				var along_axis := Vector3.RIGHT
				var wall_dist_face := 0.0
				var half_along_face := 0.0
				var near_x := true
				match back:
					"N":
						center_dir = Vector3(0.0, 0.0, 1.0)
						along_axis = Vector3(1.0, 0.0, 0.0)
						wall_dist_face = hz - WALL_T * 0.5
						half_along_face = hx - WALL_T * 0.5
						near_x = false
					"S":
						center_dir = Vector3(0.0, 0.0, -1.0)
						along_axis = Vector3(1.0, 0.0, 0.0)
						wall_dist_face = hz - WALL_T * 0.5
						half_along_face = hx - WALL_T * 0.5
						near_x = false
					"W":
						center_dir = Vector3(1.0, 0.0, 0.0)
						along_axis = Vector3(0.0, 0.0, 1.0)
						wall_dist_face = hx - WALL_T * 0.5
						half_along_face = hz - WALL_T * 0.5
						near_x = true
					_:
						center_dir = Vector3(-1.0, 0.0, 0.0)
						along_axis = Vector3(0.0, 0.0, 1.0)
						wall_dist_face = hx - WALL_T * 0.5
						half_along_face = hz - WALL_T * 0.5
						near_x = true
				var wall_face: Vector3 = -center_dir * wall_dist_face
				out.append({"c": wall_face + center_dir * 0.86, "h": Vector2(0.51, 1.3) if near_x else Vector2(1.3, 0.51)})   # CRT bank
				for sd in [-1.0, 1.0]:
					out.append({"c": wall_face + along_axis * (float(sd) * 2.3) + center_dir * 0.68, "h": Vector2(0.46, 0.78) if near_x else Vector2(0.78, 0.46)})   # desks
				for sd2 in [-1.0, 1.0]:
					out.append({"c": wall_face + along_axis * (float(sd2) * (half_along_face - 0.64)) + center_dir * 0.56, "h": Vector2(0.46, 0.48) if near_x else Vector2(0.48, 0.46)})   # relay racks
				var opp_side := "S"
				match back:
					"N":
						opp_side = "S"
					"S":
						opp_side = "N"
					"W":
						opp_side = "E"
					_:
						opp_side = "W"
				if not bool(doors[opp_side]):
					out.append({"c": center_dir * (wall_dist_face - 0.44), "h": Vector2(0.33, 0.62) if near_x else Vector2(0.62, 0.33)})   # locker bank
	return out


## Ordered hiding-spot candidates for a room.
##  - "corner": the four 1.45 m-inset corners starting at `pref` (0..3), then wall-band points at
##    1.45 m and 2.35 m inset, so a blocked corner falls back to the nearest clear wall position.
##  - "vent": the seeded doorway-free side's recess (0.95 m inset) at the side centre first, then
##    adjacent positions along that side and the other sides; corners are appended as a last resort.
func _hide_candidates(room: Dictionary, kind: String, pref: Variant) -> Array:
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var corners: Array = [
		Vector3(c.x - (hx - 1.45), 0.0, c.z - (hz - 1.45)),
		Vector3(c.x + (hx - 1.45), 0.0, c.z - (hz - 1.45)),
		Vector3(c.x + (hx - 1.45), 0.0, c.z + (hz - 1.45)),
		Vector3(c.x - (hx - 1.45), 0.0, c.z + (hz - 1.45)),
	]
	var out: Array = []
	if kind == "corner":
		var p0: int = int(pref)
		for k in 4:
			out.append(corners[(p0 + k) % 4])
		for inset_v in [1.45, 2.35]:
			var inset: float = float(inset_v)
			var lx: float = maxf(0.6, hx - inset)
			var lz: float = maxf(0.6, hz - inset)
			for fx in [-0.55, 0.0, 0.55]:
				out.append(Vector3(c.x + float(fx) * lx, 0.0, c.z - lz))
				out.append(Vector3(c.x + float(fx) * lx, 0.0, c.z + lz))
			for fz in [-0.55, 0.0, 0.55]:
				out.append(Vector3(c.x - lx, 0.0, c.z + float(fz) * lz))
				out.append(Vector3(c.x + lx, 0.0, c.z + float(fz) * lz))
		return out
	var side: String = str(pref)
	var order: Array = [side]
	for sd_v in SIDES:
		if str(sd_v) != side:
			order.append(sd_v)
	for inset2_v in [0.95, 1.45]:
		var inset2: float = float(inset2_v)
		for s2_v in order:
			var s2: String = str(s2_v)
			for off_v in [0.0, -2.2, 2.2, -3.8, 3.8]:
				var off: float = float(off_v)
				if s2 == "N":
					if absf(off) <= hx - inset2 - 0.25:
						out.append(Vector3(c.x + off, 0.0, c.z - (hz - inset2)))
				elif s2 == "S":
					if absf(off) <= hx - inset2 - 0.25:
						out.append(Vector3(c.x + off, 0.0, c.z + (hz - inset2)))
				elif s2 == "W":
					if absf(off) <= hz - inset2 - 0.25:
						out.append(Vector3(c.x - (hx - inset2), 0.0, c.z + off))
				else:
					if absf(off) <= hz - inset2 - 0.25:
						out.append(Vector3(c.x + (hx - inset2), 0.0, c.z + off))
	for cn in corners:
		out.append(cn)
	return out


## True when `pos` is a valid Lurker hiding spot in `room`: inside the room with >= 0.85 m wall
## clearance (Lurker capsule radius 0.4 m), outside the hero keep-out island, off doorway lanes,
## clear of crates and fixed room obstacles by >= 0.6 m, and >= 1.1 / 1.3 m from pickups,
## enemies and other hiding spots.
func _hide_spot_ok(room: Dictionary, pos: Vector3, props: Array, fixed_obs: Array, avoid_pts: Array, accepted: Array) -> bool:
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var wall_d: float = minf(hx - absf(pos.x - c.x), hz - absf(pos.z - c.z))
	if wall_d < 0.85:
		return false
	var keep: float = float(room.get("keep_out_radius", 0.0))
	if keep > 0.01 and Vector2(pos.x - c.x, pos.z - c.z).length() < keep + 0.7:
		return false
	for e in (room["edges"] as Array):
		var door: Vector3 = (e as Dictionary)["door_self"]
		if Vector2(pos.x - door.x, pos.z - door.z).length() < 1.7:
			return false
	var rid: int = int(room["id"])
	for p_v in props:
		var p: Dictionary = p_v
		if int(p["room"]) != rid:
			continue
		var ppos: Vector3 = p["pos"]
		var ps: Vector3 = p["size"]
		if absf(pos.x - ppos.x) <= ps.x * 0.5 + 0.6 and absf(pos.z - ppos.z) <= ps.z * 0.5 + 0.6:
			return false
	for ob_v in fixed_obs:
		var ob: Dictionary = ob_v
		var oc: Vector3 = ob["c"]
		var oh: Vector2 = ob["h"]
		if absf(pos.x - c.x - oc.x) <= oh.x + 0.6 and absf(pos.z - c.z - oc.z) <= oh.y + 0.6:
			return false
	for q_v in avoid_pts:
		var q: Vector3 = q_v
		if Vector2(pos.x - q.x, pos.z - q.z).length() < 1.1:
			return false
	for a_v in accepted:
		var a: Vector3 = a_v
		if Vector2(pos.x - a.x, pos.z - a.z).length() < 1.3:
			return false
	return true


## Turns the seeded hiding-spot specs into validated points (2 per room + the occasional vent
## recess). Reads no RNG, so plans stay deterministic and the rest of the RNG stream is untouched.
func _resolve_hide_spots(rooms: Array, props: Array, loot: Array, caches: Array, enemies: Array, traps: Array, specs: Array) -> Array:
	var avoid_pts: Array = []
	for ld_v in loot:
		avoid_pts.append((ld_v as Dictionary)["position"])
	for cd_v in caches:
		avoid_pts.append((cd_v as Dictionary)["position"])
	for ed_v in enemies:
		avoid_pts.append((ed_v as Dictionary)["position"])
	for tr_v in traps:
		var trd: Dictionary = tr_v
		if str(trd["kind"]) == "vent":
			avoid_pts.append((trd["config"] as Dictionary)["position"])
	for r_v in rooms:
		var rr: Dictionary = r_v
		var rtype: String = str(rr["type"])
		if rtype == "exit" or rtype == "console_a" or rtype == "console_b":
			var rc0: Vector3 = rr["center"]
			avoid_pts.append(Vector3(rc0.x, 0.0, rc0.z))
	var out: Array = []
	var accepted: Array = []
	var obs_by_room: Dictionary = {}
	for sp_v in specs:
		var spec: Dictionary = sp_v
		var rid: int = int(spec["room"])
		var room: Dictionary = rooms[rid]
		var first_corner: int = int(spec.get("corner_first", 0))
		var vent_side: String = str(spec.get("vent_side", ""))
		if not obs_by_room.has(rid):
			obs_by_room[rid] = _room_fixed_obstacles(room)
		var hero_obs: Array = obs_by_room[rid]
		var jobs: Array = [["corner", first_corner], ["corner", (first_corner + 2) % 4]]
		if vent_side != "":
			jobs.append(["vent", vent_side])
		for job_v in jobs:
			var job: Array = job_v
			var kind: String = str(job[0])
			var cands: Array = _hide_candidates(room, kind, job[1])
			if kind == "vent":
				var extra: Array = _hide_candidates(room, "corner", first_corner)
				cands.append_array(extra)
			var picked := false
			for cand_v in cands:
				var cand: Vector3 = cand_v
				if _hide_spot_ok(room, cand, props, hero_obs, avoid_pts, accepted):
					out.append(cand)
					accepted.append(cand)
					picked = true
					break
			if not picked:
				continue
	return out


# ---------------------------------------------------------------------------
# Lighting plan per room (dim, sparse practicals)
# ---------------------------------------------------------------------------

func _plan_room_lights(rng: RandomNumberGenerator, room: Dictionary, out: Array) -> void:
	# Dark atmospheric pools (not lit halls): hero rooms keep one landmark shaft (1.1-1.5 energy,
	# 9-12 m) + 1-2 weak landmark lamps (0.45-0.8, 3.5-5 m); standard rooms are 0-1 weak emergency
	# lamp (0.30-0.44, 2.8-3.4 m, many fully dark); the start bay keeps one small amber pool.
	# Corridors have NO live lights at all (dead fixture meshes only, see _build_corridor).
	var rid: int = int(room["id"])
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var h: float = float(room["height"])
	var rtype: String = str(room["type"])
	var arch: String = str(room.get("hero_archetype", ""))

	if rtype == "start":
		# Small dim amber pool in the staging bay (one dying caged lamp, 3.2 m).
		out.append(_light_entry(Vector3(c.x - 2.4, h - 0.5, c.z + 1.7), L_AMBER, 0.44, rid, "lamp", 3.2, false, Vector3.ZERO, 0.0, 0.35, 0.0, 0.0))
		return

	if bool(room.get("is_hero", false)):
		match arch:
			"lift_bay":
				# Cold shaft pool over the freight lift + weak amber corner lamp + dim cold wall lamp.
				out.append(_light_entry(Vector3(c.x, h - 0.35, c.z), Color(0.55, 0.72, 0.68), 1.35, rid, "pool", 10.2, true, Vector3(c.x, 0.5, c.z), 34.0, 0.0, 0.0, 0.0))
				out.append(_light_entry(Vector3(c.x - (hx - 2.3), 2.15, c.z + (hz - 2.3)), L_AMBER, 0.55, rid, "lamp", 3.8, false, Vector3.ZERO, 0.0, 0.45, 0.0, 1.3))
				out.append(_light_entry(Vector3(c.x + (hx - 1.9), 3.1, c.z - (hz - 1.9)), Color(0.60, 0.72, 0.68), 0.62, rid, "lamp", 4.5, false, Vector3.ZERO, 0.0, 0.28, 0.0, 2.4))
			"reactor_hall":
				out.append(_light_entry(Vector3(c.x, h - 0.35, c.z + 0.3), L_POOL_COLD, 1.45, rid, "pool", 11.0, true, Vector3(c.x, 3.2, c.z + 0.3), 30.0, 0.0, 0.0, 0.0))
				out.append(_light_entry(Vector3(c.x + 1.75, 4.75, c.z - 1.25), L_RED, 0.58, rid, "beacon", 3.9, false, Vector3.ZERO, 0.0, 0.0, 0.5, 0.6))
				out.append(_light_entry(Vector3(c.x - 3.9, 1.55, c.z - 2.5), L_AMBER, 0.55, rid, "amber", 3.8, false, Vector3.ZERO, 0.0, 0.3, 0.0, 2.1))
			"specimen_chamber":
				out.append(_light_entry(Vector3(c.x, h - 0.35, c.z - 0.4), Color(0.56, 0.70, 0.64), 1.35, rid, "pool", 10.5, true, Vector3(c.x, 2.6, c.z - 0.4), 28.0, 0.0, 0.0, 0.0))
				out.append(_light_entry(Vector3(c.x + 0.3, 1.15, c.z + 1.75), L_BIO, 0.5, rid, "bio", 3.6, false, Vector3.ZERO, 0.0, 0.0, 0.32, 0.4))
				out.append(_light_entry(Vector3(c.x + hx - 2.4, 2.6, c.z + hz - 2.6), L_TEAL, 0.5, rid, "lamp", 3.6, false, Vector3.ZERO, 0.0, 0.4, 0.0, 2.7))
			"collapsed_storage":
				out.append(_light_entry(Vector3(c.x + 1.4, h - 0.35, c.z - 0.8), Color(0.62, 0.68, 0.62), 1.25, rid, "pool", 9.8, true, Vector3(c.x + 0.4, 0.6, c.z - 0.2), 27.0, 0.0, 0.0, 0.0))
				out.append(_light_entry(Vector3(c.x - 3.3, 2.45, c.z + 2.8), L_AMBER, 0.62, rid, "lamp", 3.9, false, Vector3.ZERO, 0.0, 0.6, 0.0, 0.9))
			"control_archive":
				out.append(_light_entry(Vector3(c.x, h - 0.35, c.z), Color(0.95, 0.62, 0.30), 1.12, rid, "pool", 9.0, true, Vector3(c.x, 0.5, c.z), 34.0, 0.0, 0.0, 0.0))
				out.append(_light_entry(Vector3(c.x, 1.35, c.z), L_CRT, 0.46, rid, "crt", 3.2, false, Vector3.ZERO, 0.0, 0.35, 0.0, 1.9))
			_:
				out.append(_light_entry(Vector3(c.x, h - 0.45, c.z), L_AMBER, 0.6, rid, "lamp", 3.8, false, Vector3.ZERO, 0.0, 0.4, 0.0, 0.0))
		return

	# Standard rooms: 1 weak emergency lamp at most, many fully dark (~68 % unlit). Console rooms
	# always get one small amber lamp near the console pad so the co-op console stays findable.
	var is_console: bool = rtype == "console_a" or rtype == "console_b"
	if is_console or rng.randf() < 0.32:
		var m_roll: float = rng.randf()
		if is_console or m_roll < 0.62:
			var sx: float = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
			var szs: float = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
			var lamp_pos := Vector3(c.x + sx * (hx - 1.35), h - 0.32, c.z + szs * (hz - 1.35))
			if is_console:
				# keep the console lamp slightly off-centre, near the console pad
				lamp_pos = Vector3(c.x + 1.55, h - 0.32, c.z - 1.25)
			var flick: float = 0.0 if is_console else (0.5 if rng.randf() < 0.55 else 0.0)
			var e_roll: float = rng.randf_range(0.30, 0.44)
			var r_roll: float = rng.randf_range(2.8, 3.4)
			var ph_roll: float = rng.randf_range(0.0, 6.0)
			out.append(_light_entry(lamp_pos, L_AMBER, 0.40 if is_console else e_roll, rid, "lamp", 3.1 if is_console else r_roll, false, Vector3.ZERO, 0.0, flick, 0.0, ph_roll))
		else:
			var lamp_pos2 := Vector3(c.x - (hx - 1.5), h - 0.34, c.z + (hz - 1.6))
			out.append(_light_entry(lamp_pos2, L_TEAL, rng.randf_range(0.30, 0.40), rid, "lamp", rng.randf_range(2.8, 3.3), false, Vector3.ZERO, 0.0, 0.45 if rng.randf() < 0.5 else 0.0, 0.0, rng.randf_range(0.0, 6.0)))


# ===========================================================================
# Path helpers (pure; shared by facility.gd and tests)
# ===========================================================================

static func find_room_index_for_position(plan: Dictionary, pos: Vector3) -> int:
	var rooms: Array = plan.get("rooms", [])
	if rooms.is_empty():
		return -1
	var found := -1
	var found_excess := INF
	for i in rooms.size():
		var r: Dictionary = rooms[i]
		var c: Vector3 = r["center"]
		var sz: Vector2 = r["size"]
		var dx: float = absf(pos.x - c.x)
		var dz: float = absf(pos.z - c.z)
		if dx <= sz.x * 0.5 + WALL_T * 0.5 + 0.6 and dz <= sz.y * 0.5 + WALL_T * 0.5 + 0.6:
			var excess: float = maxf(0.0, dx - sz.x * 0.5) + maxf(0.0, dz - sz.y * 0.5)
			if excess < found_excess - 0.0001:
				found_excess = excess
				found = i
	if found != -1:
		return found
	var best := 0
	var best_d := INF
	for i in rooms.size():
		var r2: Dictionary = rooms[i]
		var d: float = _dist_xz(pos, r2["center"])
		if d < best_d:
			best_d = d
			best = i
	return best


static func _edge_door_mid(room: Dictionary, to_id: int) -> Vector3:
	for e in ((room as Dictionary)["edges"] as Array):
		var ed: Dictionary = e
		if int(ed["to"]) == to_id:
			var a: Vector3 = ed["door_self"]
			var b: Vector3 = ed["door_other"]
			return Vector3((a.x + b.x) * 0.5, 0.0, (a.z + b.z) * 0.5)
	var cc: Vector3 = room["center"]
	return Vector3(cc.x, 0.0, cc.z)


static func _append_unique_path(arr: PackedVector3Array, p: Vector3) -> void:
	if arr.is_empty() or arr[arr.size() - 1].distance_to(p) > 0.05:
		arr.append(p)


## Wraps an angle to (-PI, PI].
static func _wrap_pi(angle: float) -> float:
	return fposmod(angle + PI, TAU) - PI


## Waypoints inside a hero room that route around its centre landmark (keep-out island).
## Picks the side with the shortest wrap around the landmark (the side facing the goal) so
## enemies never swing around the far side of a landmark. Returns 0..3 waypoints (0 = direct):
##  - both endpoints outside the safety ring: tangent-polygon chain around the shorter arc
##    (one tangent waypoint for narrow wraps, 2-3 for wide wraps; every leg clears the ring);
##  - one endpoint inside the ring, one outside: the tangent point from the outside endpoint
##    on the side facing the inside endpoint;
##  - both endpoints inside the ring (target beside the landmark): the ring point halfway
##    along the shorter arc between the two endpoints.
## Callers append the returned waypoints in order between `a` and `b`.
static func _hero_detour(room: Dictionary, a: Vector3, b: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var keep: float = float(room.get("keep_out_radius", 0.0))
	if keep <= 0.05:
		return out
	var c: Vector3 = room["center"]
	var room_size: Vector2 = room["size"]
	var radius: float = keep + HERO_DETOUR_MARGIN
	var ax: float = a.x - c.x
	var az: float = a.z - c.z
	var bx: float = b.x - c.x
	var bz: float = b.z - c.z
	var da: float = sqrt(ax * ax + az * az)
	var db: float = sqrt(bx * bx + bz * bz)
	var sx: float = b.x - a.x
	var szf: float = b.z - a.z
	var seg02: float = sx * sx + szf * szf
	if seg02 < 0.0025:
		return out
	# Closest point of the segment a->b to the landmark centre.
	var tseg: float = clampf(-(ax * sx + az * szf) / seg02, 0.0, 1.0)
	var qx: float = ax + sx * tseg
	var qz: float = az + szf * tseg
	if sqrt(qx * qx + qz * qz) >= radius - 0.0001:
		return out
	var a_inside: bool = da < radius
	var b_inside: bool = db < radius
	# A leg that starts (or ends) inside the ring and only moves outward from the landmark
	# never wraps around it, so the direct line is already the minimal route.
	if a_inside and not b_inside and tseg <= 0.0001:
		return out
	if b_inside and not a_inside and tseg >= 0.9999:
		return out
	var lim_x: float = room_size.x * 0.5 - 1.8
	var lim_z: float = room_size.y * 0.5 - 1.8
	if not a_inside and not b_inside:
		# Both endpoints outside the ring: follow the tangent polygon around the shorter arc.
		var theta_a: float = atan2(az, ax)
		var theta_b: float = atan2(bz, bx)
		var dtheta: float = _wrap_pi(theta_b - theta_a)
		var side: float = 1.0 if dtheta > 0.0 else -1.0
		if absf(dtheta) >= PI - 0.0001:
			side = -1.0
		var delta: float = absf(dtheta)
		var alpha_a: float = acos(clampf(radius / maxf(da, radius), -1.0, 1.0))
		var alpha_b: float = acos(clampf(radius / maxf(db, radius), -1.0, 1.0))
		var wrap_ang: float = maxf(0.001, delta - alpha_a - alpha_b)
		var hops: int = maxi(1, int(ceil(wrap_ang / HERO_DETOUR_MAX_HOP)))
		var half_hop: float = wrap_ang / (2.0 * float(hops))
		var rw: float = radius / cos(half_hop) + 0.01
		var fits := true
		var pts := PackedVector3Array()
		for k in hops:
			var psi: float = alpha_a + wrap_ang * (float(2 * k + 1) / float(2 * hops))
			var ang: float = theta_a + side * psi
			var wx: float = rw * cos(ang)
			var wz: float = rw * sin(ang)
			if absf(wx) > lim_x or absf(wz) > lim_z:
				fits = false
				break
			pts.append(Vector3(c.x + wx, 0.0, c.z + wz))
		if fits and not pts.is_empty():
			return pts
		# Fallback for unusually tight rooms: one ring point on the face of the wrap.
		var ang_fb: float = theta_a + side * (alpha_a + wrap_ang * 0.5)
		out.append(Vector3(c.x + (radius + 0.05) * cos(ang_fb), 0.0, c.z + (radius + 0.05) * sin(ang_fb)))
		return out
	if a_inside != b_inside:
		# Exactly one endpoint inside: leave/enter at the tangent point of the outside endpoint
		# that faces the inside endpoint (the near side of the landmark).
		var ox: float = bx if a_inside else ax
		var oz: float = bz if a_inside else az
		var ix: float = ax if a_inside else bx
		var iz: float = az if a_inside else bz
		var d_out: float = sqrt(ox * ox + oz * oz)
		var theta_o: float = atan2(oz, ox)
		var theta_i: float = atan2(iz, ix)
		var dtheta_i: float = _wrap_pi(theta_i - theta_o)
		var side2: float = 1.0 if dtheta_i >= 0.0 else -1.0
		var alpha_o: float = acos(clampf(radius / maxf(d_out, radius), -1.0, 1.0))
		var ang2: float = theta_o + side2 * alpha_o
		out.append(Vector3(c.x + radius * cos(ang2), 0.0, c.z + radius * sin(ang2)))
		return out
	# Both endpoints inside the ring: ring point in the middle of the shorter arc between them
	# (the side that wraps toward the goal with the least travel).
	var theta_a2: float = atan2(az, ax)
	var theta_b2: float = atan2(bz, bx)
	if da < 0.05:
		theta_a2 = theta_b2
	var dtheta2: float = _wrap_pi(theta_b2 - theta_a2)
	var mid_ang: float = theta_a2 + dtheta2 * 0.5
	out.append(Vector3(c.x + radius * cos(mid_ang), 0.0, c.z + radius * sin(mid_ang)))
	return out


static func compute_path(plan: Dictionary, from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var rooms: Array = plan.get("rooms", [])
	if rooms.is_empty():
		return out
	var start_id: int = find_room_index_for_position(plan, from)
	var goal_id: int = find_room_index_for_position(plan, to)
	if start_id < 0 or goal_id < 0:
		return out
	var f0 := Vector3(from.x, 0.0, from.z)
	var target := Vector3(to.x, 0.0, to.z)
	_append_unique_path(out, f0)
	if start_id == goal_id:
		var detour_same: PackedVector3Array = _hero_detour(rooms[start_id], f0, target)
		for dp in detour_same:
			_append_unique_path(out, dp)
		_append_unique_path(out, target)
		return out
	var n: int = rooms.size()
	var prev: Array[int] = []
	prev.resize(n)
	prev.fill(-1)
	var queue: Array[int] = [start_id]
	prev[start_id] = start_id
	var head := 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		if cur == goal_id:
			break
		for e in ((rooms[cur] as Dictionary)["edges"] as Array):
			var nxt: int = int((e as Dictionary)["to"])
			if nxt >= 0 and nxt < n and prev[nxt] == -1:
				prev[nxt] = cur
				queue.append(nxt)
	if prev[goal_id] == -1:
		_append_unique_path(out, target)
		return out
	var id_path: Array[int] = []
	var node: int = goal_id
	while node != start_id:
		id_path.push_front(node)
		node = prev[node]
	id_path.push_front(start_id)
	# Doorway midpoint before each transition.
	for pi in range(0, id_path.size() - 1):
		var a_id: int = id_path[pi]
		var b_id: int = id_path[pi + 1]
		var a_room: Dictionary = rooms[a_id]
		var b_room: Dictionary = rooms[b_id]
		# Doorway midpoint from a into the corridor.
		var door_mid: Vector3 = Vector3.ZERO
		for e2 in (a_room["edges"] as Array):
			var ed2: Dictionary = e2
			if int(ed2["to"]) == b_id:
				var da2: Vector3 = ed2["door_self"]
				var db2: Vector3 = ed2["door_other"]
				door_mid = Vector3((da2.x + db2.x) * 0.5, 0.0, (da2.z + db2.z) * 0.5)
				break
		# Start-room detour from `from` to the first doorway.
		if pi == 0:
			for dp0 in _hero_detour(a_room, f0, door_mid):
				_append_unique_path(out, dp0)
		_append_unique_path(out, door_mid)
		if pi + 1 < id_path.size() - 1:
			# Intermediate room: room centre (or a detour around a hero landmark).
			var next_door_mid: Vector3 = Vector3.ZERO
			var c_id: int = id_path[pi + 2]
			for e3 in (b_room["edges"] as Array):
				var ed3: Dictionary = e3
				if int(ed3["to"]) == c_id:
					var da3: Vector3 = ed3["door_self"]
					var db3: Vector3 = ed3["door_other"]
					next_door_mid = Vector3((da3.x + db3.x) * 0.5, 0.0, (da3.z + db3.z) * 0.5)
					break
			var mid_detour: PackedVector3Array = _hero_detour(b_room, door_mid, next_door_mid)
			if float(b_room.get("keep_out_radius", 0.0)) > 0.05:
				# Landmark hero room: never route through the centre; an empty detour means the direct
				# doorway-to-doorway line already clears the island.
				for dpm in mid_detour:
					_append_unique_path(out, dpm)
			else:
				var rc: Vector3 = b_room["center"]
				if not mid_detour.is_empty():
					for dpm2 in mid_detour:
						_append_unique_path(out, dpm2)
				else:
					_append_unique_path(out, Vector3(rc.x, 0.0, rc.z))
		else:
			# Goal room: optional detour from the doorway to the destination.
			for dpg in _hero_detour(b_room, door_mid, target):
				_append_unique_path(out, dpg)
	_append_unique_path(out, target)
	return out


# ===========================================================================
# Art-pack helpers (dynamic, fallback-safe)
# ===========================================================================

const ART_LIB_PATH := "res://scripts/art/asset_library.gd"
const ART_MATS_PATH := "res://scripts/art/material_library.gd"
const ART_ATMO_PATH := "res://scripts/art/atmosphere.gd"


func _ensure_art() -> void:
	if _art_checked:
		return
	_art_checked = true
	_art_lib = _try_load_script(ART_LIB_PATH)
	_art_mats = _try_load_script(ART_MATS_PATH)
	_art_atmo = _try_load_script(ART_ATMO_PATH)


func _try_load_script(path: String) -> Script:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	return res as Script if res is Script else null


func _art_model(id: String) -> Node3D:
	_ensure_art()
	if _art_lib == null:
		return null
	var n: Variant = _art_lib.call("model", id)
	if n is Node3D:
		return n as Node3D
	if n is Node:
		(n as Node).free()
	return null


func _next_seq() -> int:
	_box_seq += 1
	return _box_seq


func _mat_base_name(mat: Material) -> String:
	if mat == null:
		return ""
	var n: String = mat.resource_name
	if n == "":
		return ""
	return n.split(".")[0]


## Per-instance emissive material override for named GLB surfaces (never mutates shared imports).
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


func _emissive_mat(color: Color, energy: float, albedo: Color = Color(0.04, 0.045, 0.04)) -> StandardMaterial3D:
	var key := "em:%s:%.2f:%s" % [color.to_html(false), energy, albedo.to_html(false)]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = 0.45
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	_mat_cache[key] = m
	return m


## Bunker surface: world-space triplanar shader (ArtMaterials.make_bunker_surface) when available,
## else the texture-backed StandardMaterial3D alternative, else a flat bunker-toned material.
func _surface(kind: String, fallback_id: String, flat_color: Color, roughness: float, metallic: float) -> Material:
	_ensure_art()
	if _art_mats != null:
		var sm: Variant = _art_mats.call("make_bunker_surface", kind)
		if sm is Material:
			return sm as Material
		var fb: Variant = null
		match fallback_id:
			"wet_floor":
				fb = _art_mats.call("wet_floor", true)
			"concrete_wet":
				fb = _art_mats.call("concrete", true, true)
			"concrete":
				fb = _art_mats.call("concrete", false, true)
			"steel_rusted":
				fb = _art_mats.call("steel", true, false)
			"hazard_faded":
				fb = _art_mats.call("hazard_faded")
		if fb is Material:
			return fb as Material
	var m := StandardMaterial3D.new()
	m.albedo_color = flat_color
	m.roughness = roughness
	m.metallic = metallic
	return m


func _palette_mat(id: String, fallback_color: Color, roughness: float, metallic: float) -> Material:
	_ensure_art()
	if _art_mats != null:
		var pm: Variant = _art_mats.call("get_material", id)
		if pm is Material:
			return pm as Material
	var m := StandardMaterial3D.new()
	m.albedo_color = fallback_color
	m.roughness = roughness
	m.metallic = metallic
	return m


func _build_materials() -> Dictionary:
	_mat_cache.clear()
	_ensure_art()
	var m: Dictionary = {}
	# Primary surfaces (triplanar bunker shader when present, ArtMaterials StandardMaterial fallback).
	m["floor"] = _surface("floor_wet", "wet_floor", Color(0.065, 0.072, 0.064), 0.3, 0.12)
	m["corridor_floor"] = m["floor"]
	m["wall"] = _surface("concrete_wet", "concrete_wet", Color(0.17, 0.175, 0.155), 0.85, 0.02)
	m["steel_wall"] = _surface("steel_rusted", "steel_rusted", Color(0.2, 0.17, 0.14), 0.62, 0.45)
	m["hazard"] = _surface("hazard_faded", "hazard_faded", Color(0.5, 0.36, 0.1), 0.74, 0.08)
	# Darker concrete for ceilings / corridor upper walls.
	var ceiling_base: Material = _palette_mat("concrete", Color(0.09, 0.09, 0.085), 0.95, 0.0)
	if ceiling_base is StandardMaterial3D:
		var cm := (ceiling_base as StandardMaterial3D).duplicate() as StandardMaterial3D
		cm.albedo_color = Color(0.34, 0.35, 0.34)
		cm.roughness = 0.96
		m["ceiling"] = cm
	else:
		m["ceiling"] = _palette_mat("concrete_dark", Color(0.085, 0.088, 0.08), 0.95, 0.0)
	var plain_base: Material = _palette_mat("concrete", Color(0.2, 0.2, 0.185), 0.93, 0.0)
	if plain_base is StandardMaterial3D:
		var pm := (plain_base as StandardMaterial3D).duplicate() as StandardMaterial3D
		pm.albedo_color = Color(0.62, 0.61, 0.57)
		m["concrete"] = pm
	else:
		m["concrete"] = plain_base
	m["dado"] = _surface("steel_rusted", "steel_rusted", Color(0.17, 0.145, 0.12), 0.64, 0.5)
	m["steel"] = _palette_mat("steel", Color(0.19, 0.2, 0.19), 0.56, 0.55)
	m["steel_dark"] = _palette_mat("steel_dark", Color(0.07, 0.074, 0.072), 0.62, 0.45)
	m["steel_light"] = _palette_mat("steel_light", Color(0.3, 0.31, 0.28), 0.44, 0.62)
	m["rust"] = _palette_mat("rust", Color(0.33, 0.135, 0.058), 0.9, 0.15)
	m["paint_green"] = _palette_mat("paint_green", Color(0.125, 0.2, 0.175), 0.8, 0.15)
	# Worn non-emissive floor paint for room staging/console rings (dark lighting pass: floor rings
	# are aged markings, not glowing neon).
	m["paint_amber"] = _palette_mat("paint_amber", Color(0.34, 0.25, 0.09), 0.92, 0.02)
	m["paint_teal"] = _palette_mat("paint_teal", Color(0.13, 0.2, 0.17), 0.92, 0.02)
	m["copper"] = _palette_mat("copper", Color(0.34, 0.23, 0.13), 0.58, 0.62)
	m["rubber"] = _palette_mat("rubber", Color(0.038, 0.04, 0.036), 0.94, 0.0)
	m["puddle"] = _palette_mat("puddle", Color(0.025, 0.035, 0.03, 0.55), 0.05, 0.15)
	m["moss"] = _palette_mat("moss", Color(0.125, 0.185, 0.065), 0.95, 0.0)
	m["moss_dark"] = _palette_mat("moss_dark", Color(0.065, 0.095, 0.04), 0.97, 0.0)
	m["crate"] = _palette_mat("olive", Color(0.215, 0.225, 0.125), 0.8, 0.08)
	# Dim practical / fixture emissives.
	m["lens_dead"] = _make_plain_mat(Color(0.075, 0.08, 0.075), 0.4, 0.1)
	m["lens_cold"] = _emissive_mat(Color(0.70, 0.78, 0.66), 1.0, Color(0.16, 0.18, 0.15))
	m["glow_amber"] = _emissive_mat(L_AMBER, 1.05, Color(0.22, 0.12, 0.025))
	m["glow_teal"] = _emissive_mat(Color(0.16, 0.60, 0.56), 1.0, Color(0.03, 0.14, 0.13))
	m["glow_green"] = _emissive_mat(Color(0.36, 0.82, 0.34), 1.0, Color(0.05, 0.16, 0.05))
	m["glow_red"] = _emissive_mat(L_RED, 1.2, Color(0.22, 0.03, 0.02))
	m["glow_bio"] = _emissive_mat(Color(0.40, 0.82, 0.36), 1.0, Color(0.05, 0.16, 0.05))
	m["glow_crt"] = _emissive_mat(L_CRT, 1.0, Color(0.02, 0.1, 0.07))
	m["skylight"] = _emissive_mat(Color(0.50, 0.6, 0.56), 1.0, Color(0.1, 0.12, 0.12))
	return m


func _make_plain_mat(color: Color, roughness: float, metallic: float, emission: Color = Color(0, 0, 0), energy: float = 0.0) -> StandardMaterial3D:
	var key := "plain:%s:%.2f:%.2f:%s:%.2f" % [color.to_html(true), roughness, metallic, emission.to_html(false), energy]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	_mat_cache[key] = m
	return m


func _make_environment() -> Environment:
	_ensure_art()
	var env := Environment.new()
	if _art_atmo != null:
		_art_atmo.call("apply_to_environment", env, "facility")
	# Darkness override on top of the ArtAtmosphere "facility" preset (same either way): near-black
	# ambient, dark thick exp fog, filmic exposure ~1.0, muted glow. Corridors become near-black
	# with the chest lamp off (~1 m readability); rooms/set pieces stay as dim local pools.
	env.background_mode = Environment.BG_COLOR
	env.background_color = FACILITY_BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = FACILITY_AMBIENT_COLOR
	env.ambient_light_energy = FACILITY_AMBIENT_ENERGY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = FACILITY_FOG_COLOR
	env.fog_light_energy = FACILITY_FOG_LIGHT_ENERGY
	env.fog_density = FACILITY_FOG_DENSITY
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.0
	env.glow_enabled = true
	env.glow_intensity = FACILITY_GLOW_INTENSITY
	env.glow_strength = FACILITY_GLOW_STRENGTH
	env.glow_bloom = FACILITY_GLOW_BLOOM
	env.glow_hdr_threshold = FACILITY_GLOW_HDR_THRESHOLD
	return env


# ===========================================================================
# Geometry builder
# ===========================================================================

func build_geometry(parent: Node3D, plan: Dictionary) -> Dictionary:
	_box_seq = 0
	_mat_cache.clear()
	_surface_puddles = PackedVector3Array()
	_surface_drains.clear()
	_surface_metal_rects.clear()
	_ensure_art()
	_mats = _build_materials()
	_geo_plan = plan

	var world_root := Node3D.new()
	world_root.name = "World"
	parent.add_child(world_root)

	var structure := _make_container(world_root, "Structure")
	var corridors := _make_container(world_root, "Corridors")
	var props_root := _make_container(world_root, "Props")
	var hero_root := _make_container(world_root, "Hero")
	var decor := _make_container(world_root, "Decor")
	var lights_root := _make_container(world_root, "Lights")

	var we := WorldEnvironment.new()
	we.name = "FacilityEnvironment"
	we.environment = _make_environment()
	world_root.add_child(we)

	var rooms: Array = plan.get("rooms", [])
	for room in rooms:
		_build_room(structure, decor, hero_root, room)
		var room_s: Dictionary = room
		if bool(room_s.get("is_hero", false)):
			var arch_s: String = str(room_s.get("hero_archetype", ""))
			if SURFACE_METAL_HERO_ARCHETYPES.has(arch_s):
				var rc_s: Vector3 = room_s["center"]
				var rsz_s: Vector2 = room_s["size"]
				_surface_metal_rects.append({
					"cx": rc_s.x, "cz": rc_s.z,
					"hx": rsz_s.x * 0.5, "hz": rsz_s.y * 0.5,
					"archetype": arch_s,
				})
	var edges: Array = plan.get("edges", [])
	for ei in edges.size():
		_build_corridor(corridors, decor, lights_root, edges[ei], ei)
	var lights: Array = plan.get("lights", [])
	for li in lights.size():
		_build_plan_light(lights_root, decor, lights[li], li)
	var props: Array = plan.get("props", [])
	for pi in props.size():
		_build_prop(props_root, decor, props[pi], pi)
	var spawn_points: Array[Transform3D] = _build_spawn_points(plan)

	return {
		"spawn_points": spawn_points,
		"world_root": world_root,
		"surface_zones": {
			"puddles": _surface_puddles,
			"drains": _surface_drains,
			"metal_rects": _surface_metal_rects,
		},
	}


func _make_container(parent: Node3D, container_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = container_name
	parent.add_child(n)
	return n


# ---------------------------------------------------------------------------
# Primitive / art placement helpers
# ---------------------------------------------------------------------------

func _add_box(parent: Node3D, base_name: String, pos: Vector3, size: Vector3, mat: Material, collide: bool = true, rot: Vector3 = Vector3.ZERO) -> Node3D:
	_box_seq += 1
	var node: Node3D
	if collide:
		var sb := StaticBody3D.new()
		sb.collision_layer = GameConfig.COLLISION_WORLD
		sb.collision_mask = 0
		node = sb
	else:
		node = Node3D.new()
	node.name = "%s_%05d" % [base_name, _box_seq]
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


## Invisible blocking volume (collision layer 1) used under art-pack props / landmarks.
func _add_blocker(parent: Node3D, base_name: String, pos: Vector3, size: Vector3) -> StaticBody3D:
	_box_seq += 1
	var sb := StaticBody3D.new()
	sb.name = "%s_%05d" % [base_name, _box_seq]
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


func _add_disc(parent: Node3D, base_name: String, pos: Vector3, radius: float, height: float, mat: Material, segments: int = 14) -> MeshInstance3D:
	_box_seq += 1
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segments
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.name = "%s_%05d" % [base_name, _box_seq]
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_mound(parent: Node3D, base_name: String, pos: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	_box_seq += 1
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 0.9
	sm.radial_segments = 10
	sm.rings = 5
	var mi := MeshInstance3D.new()
	mi.name = "%s_%05d" % [base_name, _box_seq]
	mi.mesh = sm
	mi.material_override = mat
	mi.position = Vector3(pos.x, radius * 0.12, pos.z)
	mi.scale = Vector3(1.0, 0.42, 1.0)
	parent.add_child(mi)
	return mi


func _add_torus(parent: Node3D, base_name: String, pos: Vector3, inner: float, outer: float, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	_box_seq += 1
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = 32
	tm.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.name = "%s_%05d" % [base_name, _box_seq]
	mi.mesh = tm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


## Instantiate an art-pack GLB under `parent` (null when the art pack is unavailable).
func _add_art(parent: Node3D, id: String, pos: Vector3, rot_y: float = 0.0, scl: float = 1.0, base_name: String = "Prop") -> Node3D:
	var node := _art_model(id)
	if node == null:
		return null
	node.name = "%s_%s_%05d" % [base_name, id, _next_seq()]
	node.position = pos
	node.rotation.y = rot_y
	node.scale = Vector3.ONE * scl
	parent.add_child(node)
	return node


func _add_art_rot(parent: Node3D, id: String, pos: Vector3, rot: Vector3, scl: float = 1.0, base_name: String = "Prop") -> Node3D:
	var node := _art_model(id)
	if node == null:
		return null
	node.name = "%s_%s_%05d" % [base_name, id, _next_seq()]
	node.position = pos
	node.rotation = rot
	node.scale = Vector3.ONE * scl
	parent.add_child(node)
	return node


# ---------------------------------------------------------------------------
# Room construction
# ---------------------------------------------------------------------------

func _room_doors(room: Dictionary) -> Dictionary:
	var doors := {"N": false, "S": false, "W": false, "E": false}
	var c: Vector3 = room["center"]
	for e in (room["edges"] as Array):
		var ds: Vector3 = ((e as Dictionary)["door_self"] as Vector3) - c
		if absf(ds.x) > absf(ds.z):
			doors["E" if ds.x > 0.0 else "W"] = true
		else:
			doors["S" if ds.z > 0.0 else "N"] = true
	return doors


func _build_room(structure: Node3D, decor: Node3D, hero_root: Node3D, room: Dictionary) -> void:
	var rid: int = int(room["id"])
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var w: float = sz.x
	var d: float = sz.y
	var hx: float = w * 0.5
	var hz: float = d * 0.5
	var h: float = float(room.get("height", STD_HEIGHT))
	var doors: Dictionary = _room_doors(room)
	var is_hero: bool = bool(room.get("is_hero", false))
	_build_room_shell(structure, decor, rid, c, w, d, hx, hz, h, doors)
	_build_wall_dado(hero_root if is_hero else decor, rid, c, w, d, hx, hz, h, doors, is_hero)
	if is_hero:
		_build_hero_room(decor, hero_root, room, doors)
	else:
		_build_standard_room(decor, hero_root, room, doors)


func _build_room_shell(structure: Node3D, decor: Node3D, rid: int, c: Vector3, w: float, d: float, hx: float, hz: float, height: float, doors: Dictionary) -> void:
	# Floor + ceiling slabs (top of floor at y=0, underside of ceiling at y=height).
	_add_box(structure, "Floor_R%02d" % rid, Vector3(c.x, -0.15, c.z), Vector3(w + WALL_T, 0.3, d + WALL_T), _mats["floor"])
	_add_box(structure, "Ceil_R%02d" % rid, Vector3(c.x, height + 0.15, c.z), Vector3(w + WALL_T, 0.3, d + WALL_T), _mats["ceiling"])
	for side in SIDES:
		_build_wall_side(structure, decor, rid, str(side), c, w, d, hx, hz, height, bool(doors[side]))


func _build_wall_side(structure: Node3D, decor: Node3D, rid: int, side: String, c: Vector3, w: float, d: float, hx: float, hz: float, height: float, has_door: bool) -> void:
	var mid_y := height * 0.5
	var half_gap := DOOR_WIDTH * 0.5
	var lintel_h: float = maxf(0.2, height - DOOR_HEIGHT)
	var wall_mat: Material = _mats["wall"]
	var frame_mat: Material = _mats["steel_wall"]
	var hazard_mat: Material = _mats["hazard"]
	if side == "N" or side == "S":
		var z: float = c.z + (-hz if side == "N" else hz)
		var full_len: float = w + WALL_T
		if not has_door:
			_add_box(structure, "Wall_%s_R%02d" % [side, rid], Vector3(c.x, mid_y, z), Vector3(full_len, height, WALL_T), wall_mat)
		else:
			var total_half: float = hx + WALL_T * 0.5
			var seg_len: float = maxf(0.2, total_half - half_gap)
			var off: float = half_gap + seg_len * 0.5
			_add_box(structure, "Wall_%s_R%02d_A" % [side, rid], Vector3(c.x - off, mid_y, z), Vector3(seg_len, height, WALL_T), wall_mat)
			_add_box(structure, "Wall_%s_R%02d_B" % [side, rid], Vector3(c.x + off, mid_y, z), Vector3(seg_len, height, WALL_T), wall_mat)
			_add_box(structure, "Lintel_%s_R%02d" % [side, rid], Vector3(c.x, DOOR_HEIGHT + lintel_h * 0.5, z), Vector3(DOOR_WIDTH, lintel_h, WALL_T), wall_mat)
			# Rusted riveted door frame (decor): jambs + header + chipped hazard paint on both faces.
			_add_box(decor, "Frame_%s_R%02d_A" % [side, rid], Vector3(c.x - half_gap - 0.09, DOOR_HEIGHT * 0.5 + 0.04, z), Vector3(0.18, DOOR_HEIGHT, WALL_T + 0.12), frame_mat, false)
			_add_box(decor, "Frame_%s_R%02d_B" % [side, rid], Vector3(c.x + half_gap + 0.09, DOOR_HEIGHT * 0.5 + 0.04, z), Vector3(0.18, DOOR_HEIGHT, WALL_T + 0.12), frame_mat, false)
			_add_box(decor, "Frame_%s_R%02d_T" % [side, rid], Vector3(c.x, DOOR_HEIGHT + 0.10, z), Vector3(DOOR_WIDTH + 0.38, 0.20, WALL_T + 0.14), frame_mat, false)
			for gi in 2:
				var sgn: float = -1.0 if gi == 0 else 1.0
				_add_box(decor, "DoorHazard_%s_R%02d_%d" % [side, rid, gi], Vector3(c.x, DOOR_HEIGHT + 0.44, z + sgn * (WALL_T * 0.5 + 0.02)), Vector3(DOOR_WIDTH + 0.1, 0.13, 0.03), hazard_mat, false)
				# Short worn painted threshold mark on special rooms / heroes (non-emissive: no
				# glowing doorway outline in the dark).
				if bool(_geo_room_is_special(rid)):
					var gmat: Material = _mats["paint_amber"]
					if rid == int(_geo_plan.get("exit_room", -1)):
						gmat = _mats["paint_teal"]
					_add_box(decor, "DoorPaintMark_%s_R%02d_%d" % [side, rid, gi], Vector3(c.x, DOOR_HEIGHT + 0.62, z + sgn * (WALL_T * 0.5 + 0.03)), Vector3(0.34, 0.05, 0.025), gmat, false)
	else:
		var x: float = c.x + (-hx if side == "W" else hx)
		var full_len_z: float = d + WALL_T
		if not has_door:
			_add_box(structure, "Wall_%s_R%02d" % [side, rid], Vector3(x, mid_y, c.z), Vector3(WALL_T, height, full_len_z), wall_mat)
		else:
			var total_half_z: float = hz + WALL_T * 0.5
			var seg_len2: float = maxf(0.2, total_half_z - half_gap)
			var off2: float = half_gap + seg_len2 * 0.5
			_add_box(structure, "Wall_%s_R%02d_A" % [side, rid], Vector3(x, mid_y, c.z - off2), Vector3(WALL_T, height, seg_len2), wall_mat)
			_add_box(structure, "Wall_%s_R%02d_B" % [side, rid], Vector3(x, mid_y, c.z + off2), Vector3(WALL_T, height, seg_len2), wall_mat)
			_add_box(structure, "Lintel_%s_R%02d" % [side, rid], Vector3(x, DOOR_HEIGHT + lintel_h * 0.5, c.z), Vector3(WALL_T, lintel_h, DOOR_WIDTH), wall_mat)
			_add_box(decor, "Frame_%s_R%02d_A" % [side, rid], Vector3(x, DOOR_HEIGHT * 0.5 + 0.04, c.z - half_gap - 0.09), Vector3(WALL_T + 0.12, DOOR_HEIGHT, 0.18), frame_mat, false)
			_add_box(decor, "Frame_%s_R%02d_B" % [side, rid], Vector3(x, DOOR_HEIGHT * 0.5 + 0.04, c.z + half_gap + 0.09), Vector3(WALL_T + 0.12, DOOR_HEIGHT, 0.18), frame_mat, false)
			_add_box(decor, "Frame_%s_R%02d_T" % [side, rid], Vector3(x, DOOR_HEIGHT + 0.10, c.z), Vector3(WALL_T + 0.14, 0.20, DOOR_WIDTH + 0.38), frame_mat, false)
			for gi2 in 2:
				var sgn2: float = -1.0 if gi2 == 0 else 1.0
				_add_box(decor, "DoorHazard_%s_R%02d_%d" % [side, rid, gi2], Vector3(x + sgn2 * (WALL_T * 0.5 + 0.02), DOOR_HEIGHT + 0.44, c.z), Vector3(0.03, 0.13, DOOR_WIDTH + 0.1), hazard_mat, false)
				if bool(_geo_room_is_special(rid)):
					var gmat2: Material = _mats["paint_amber"]
					if rid == int(_geo_plan.get("exit_room", -1)):
						gmat2 = _mats["paint_teal"]
					_add_box(decor, "DoorPaintMark_%s_R%02d_%d" % [side, rid, gi2], Vector3(x + sgn2 * (WALL_T * 0.5 + 0.03), DOOR_HEIGHT + 0.62, c.z), Vector3(0.025, 0.05, 0.34), gmat2, false)


func _geo_room_is_special(rid: int) -> bool:
	var rooms: Array = _geo_plan.get("rooms", [])
	if rid < 0 or rid >= rooms.size():
		return false
	var r: Dictionary = rooms[rid]
	if bool(r.get("is_hero", false)):
		return true
	var t: String = str(r.get("type", "normal"))
	return t == "start" or t == "console_a" or t == "console_b"


## Dado band (lower 0.9 m wall cladding) + steel top trim around the room, split at doorways.
func _build_wall_dado(parent: Node3D, rid: int, c: Vector3, w: float, d: float, hx: float, hz: float, height: float, doors: Dictionary, is_hero: bool) -> void:
	var dado_mat: Material = _mats["dado"]
	var trim_mat: Material = _mats["steel_dark"]
	var band_h := 0.9
	var inset := WALL_T * 0.5 + 0.022
	for sd in SIDES:
		var side: String = str(sd)
		var has_door: bool = bool(doors[side])
		if side == "N" or side == "S":
			var z: float = c.z + ((-hz + inset) if side == "N" else (hz - inset))
			if not has_door:
				_add_box(parent, "Dado_%s_R%02d" % [side, rid], Vector3(c.x, band_h * 0.5, z), Vector3(w - 0.06, band_h, 0.045), dado_mat, false)
				_add_box(parent, "DadoTrim_%s_R%02d" % [side, rid], Vector3(c.x, band_h + 0.03, z), Vector3(w - 0.06, 0.07, 0.07), trim_mat, false)
			else:
				var seg: float = maxf(0.25, hx - DOOR_WIDTH * 0.5 - 0.32)
				for sgn in [-1.0, 1.0]:
					var seg_x: float = c.x + sgn * (DOOR_WIDTH * 0.5 + 0.22 + seg * 0.5)
					_add_box(parent, "Dado_%s_R%02d" % [side, rid], Vector3(seg_x, band_h * 0.5, z), Vector3(seg, band_h, 0.045), dado_mat, false)
					_add_box(parent, "DadoTrim_%s_R%02d" % [side, rid], Vector3(seg_x, band_h + 0.03, z), Vector3(seg, 0.07, 0.07), trim_mat, false)
		else:
			var x: float = c.x + ((-hx + inset) if side == "W" else (hx - inset))
			if not has_door:
				_add_box(parent, "Dado_%s_R%02d" % [side, rid], Vector3(x, band_h * 0.5, c.z), Vector3(0.045, band_h, d - 0.06), dado_mat, false)
				_add_box(parent, "DadoTrim_%s_R%02d" % [side, rid], Vector3(x, band_h + 0.03, c.z), Vector3(0.07, 0.07, d - 0.06), trim_mat, false)
			else:
				var seg2: float = maxf(0.25, hz - DOOR_WIDTH * 0.5 - 0.32)
				for sgn2 in [-1.0, 1.0]:
					var seg_z: float = c.z + sgn2 * (DOOR_WIDTH * 0.5 + 0.22 + seg2 * 0.5)
					_add_box(parent, "Dado_%s_R%02d" % [side, rid], Vector3(x, band_h * 0.5, seg_z), Vector3(0.045, band_h, seg2), dado_mat, false)
					_add_box(parent, "DadoTrim_%s_R%02d" % [side, rid], Vector3(x, band_h + 0.03, seg_z), Vector3(0.07, 0.07, seg2), trim_mat, false)
	# Wall-base moss / puddle dressing is added per-room by the dressing functions.


func _side_along_ok(doors: Dictionary, side: String, along: float, clearance: float = 2.15) -> bool:
	if not bool(doors.get(side, false)):
		return true
	return absf(along) > clearance


## Mount a wall art model on the inner face of a room wall at height y, offset `along` from the wall centre.
func _mount_wall_art(parent: Node3D, id: String, room_center: Vector3, hx: float, hz: float, side: String, along: float, y: float, scl: float, base_name: String) -> Node3D:
	var inset := WALL_T * 0.5 + 0.03
	var pos := Vector3.ZERO
	var rot := 0.0
	match side:
		"N":
			pos = Vector3(room_center.x + along, y, room_center.z - hz + inset)
			rot = PI
		"S":
			pos = Vector3(room_center.x + along, y, room_center.z + hz - inset)
			rot = 0.0
		"W":
			pos = Vector3(room_center.x - hx + inset, y, room_center.z + along)
			rot = -PI * 0.5
		_:
			pos = Vector3(room_center.x + hx - inset, y, room_center.z + along)
			rot = PI * 0.5
	return _add_art(parent, id, pos, rot, scl, base_name)


func _pick_doorless_side(doors: Dictionary, order: Array = ["N", "S", "W", "E"]) -> String:
	for s in order:
		if not bool(doors.get(str(s), false)):
			return str(s)
	return ""


## Light-weight dressing shared by every room: dead/live lens fixture lamps are added by
## `_build_plan_light`; floor puddles, moss clumps, a dead ceiling fixture and wall pipes live here.
func _dress_common(decor: Node3D, room: Dictionary, doors: Dictionary) -> void:
	var rid: int = int(room["id"])
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var h: float = float(room["height"])
	var rng := _local_rng("common:%d:%d:%d" % [int(_geo_plan.get("seed", 0)), int(_geo_plan.get("floor", 1)), rid])
	# Dead ceiling fixtures (pure silhouettes; mostly dark lenses, one faintly glimmering).
	var dead_light_mat: StandardMaterial3D = _emissive_mat(Color(0.62, 0.70, 0.60), 0.22, Color(0.06, 0.065, 0.06))
	var fixture_y: float = h - 0.02
	if bool(room.get("is_hero", false)):
		# Hero rooms keep their fixtures high in the roof void (handled by archetype dressing).
		pass
	else:
		var fx_off := Vector3(rng.randf_range(-hx * 0.35, hx * 0.35), 0.0, rng.randf_range(-hz * 0.3, hz * 0.3))
		var fixture := _add_art(decor, "ceiling_light", Vector3(c.x + fx_off.x, fixture_y, c.z + fx_off.z), 0.0, 0.82, "DeadFixture")
		if fixture != null:
			_replace_model_mat(fixture, "E_White", dead_light_mat)
	# Floor puddles + moss clumps.
	for _i in 2:
		var px: float = c.x + rng.randf_range(-(hx - 1.3), hx - 1.3)
		var pz: float = c.z + rng.randf_range(-(hz - 1.3), hz - 1.3)
		if Vector2(px - c.x, pz - c.z).length() < 1.25:
			px = c.x + (hx - 1.5) * (1.0 if px >= c.x else -1.0)
			pz = c.z + (hz - 1.5) * (1.0 if pz >= c.z else -1.0)
		if absf(px - c.x) < 1.7 and absf(pz - c.z) < 1.7:
			px = c.x + 1.9
		var puddle_r: float = rng.randf_range(0.42, 0.78)
		_add_disc(decor, "Puddle_R%02d" % rid, Vector3(px, 0.012, pz), puddle_r, 0.012, _mats["puddle"], 12)
		_surface_puddles.append(Vector3(px, pz, puddle_r * SURFACE_PUDDLE_RADIUS_SCALE))
	for _m in 3:
		var corner_i: int = rng.randi_range(0, 3)
		var sxm: float = -1.0 if (corner_i % 2) == 0 else 1.0
		var szm: float = -1.0 if corner_i < 2 else 1.0
		var mx: float = c.x + sxm * (hx - rng.randf_range(0.45, 1.05))
		var mz: float = c.z + szm * (hz - rng.randf_range(0.45, 1.05))
		_add_mound(decor, "Moss_R%02d" % rid, Vector3(mx, 0.0, mz), rng.randf_range(0.22, 0.42), _mats["moss_dark"] if rng.randf() < 0.6 else _mats["moss"])
	# Wall pipes high on a doorless wall, above head height (scale 0.8 -> lowest pipe ~2.2 m).
	# Hero rooms add their own larger pipes in the archetype dressing.
	if not bool(room.get("is_hero", false)):
		var pipe_side: String = _pick_doorless_side(doors, ["W", "E", "N", "S"])
		if pipe_side != "":
			var along: float = rng.randf_range(-0.35, 0.35) * (hx if (pipe_side == "N" or pipe_side == "S") else hz)
			_mount_wall_art(decor, "wall_pipe_set", c, hx, hz, pipe_side, along, h - 0.42, 0.8, "WallPipes")


func _build_standard_room(decor: Node3D, _hero_root: Node3D, room: Dictionary, doors: Dictionary) -> void:
	var rid: int = int(room["id"])
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var rtype: String = str(room["type"])
	var lrng := _local_rng("std:%d:%d:%d" % [int(_geo_plan.get("seed", 0)), int(_geo_plan.get("floor", 1)), rid])
	_dress_common(decor, room, doors)
	if rtype == "start":
		# Staging bay: worn amber landing ring (painted, non-emissive), floor vents, locker + crate.
		_add_torus(decor, "StagingRing_R%02d" % rid, Vector3(c.x, 0.022, c.z), 2.45, 2.56, _mats["paint_amber"])
		_add_art_rot(decor, "vent_grate", Vector3(c.x + 2.2, 0.03, c.z + 2.0), Vector3(-PI * 0.5, 0.0, 0.0), 0.9, "Vent")
		_add_art_rot(decor, "vent_grate", Vector3(c.x - 2.2, 0.03, c.z - 2.0), Vector3(-PI * 0.5, 0.0, 0.0), 0.9, "Vent")
		var lk := _add_art(decor, "locker_bank", Vector3(c.x - hx + 0.56, 0.0, c.z + hz - 2.1), -PI * 0.5, 1.0, "Locker")
		if lk == null:
			_add_box(decor, "LockerFallback", Vector3(c.x - hx + 0.5, 1.0, c.z + hz - 2.1), Vector3(0.5, 2.0, 1.25), _mats["crate"], false)
		_add_blocker(decor, "LockerBlock", Vector3(c.x - hx + 0.56, 1.0, c.z + hz - 2.1), Vector3(0.62, 2.0, 1.2))
		_add_art(decor, "crate_lab_b", Vector3(c.x + hx - 1.15, 0.0, c.z - hz + 1.15), 0.35, 1.0, "Crate")
		_add_blocker(decor, "CrateBlock", Vector3(c.x + hx - 1.15, 0.55, c.z - hz + 1.15), Vector3(1.1, 1.1, 0.9))
		return
	if rtype == "console_a" or rtype == "console_b":
		# Console pad marker (worn painted ring, non-emissive) + archive desk/rack set dressing.
		_add_torus(decor, "ConsoleRing_R%02d" % rid, Vector3(c.x, 0.022, c.z), 1.42, 1.52, _mats["paint_teal"])
		var wall: String = _pick_doorless_side(doors, ["E", "W", "N", "S"])
		if wall != "":
			var inset := WALL_T * 0.5 + 0.62
			var along: float = -lrng.randf_range(1.15, 1.5) if (hx > 5.6) else 0.0
			var desk_pos := Vector3.ZERO
			var desk_rot := 0.0
			match wall:
				"N":
					desk_pos = Vector3(c.x + along, 0.0, c.z - hz + inset)
					desk_rot = PI
				"S":
					desk_pos = Vector3(c.x + along, 0.0, c.z + hz - inset)
					desk_rot = 0.0
				"W":
					desk_pos = Vector3(c.x - hx + inset, 0.0, c.z + along)
					desk_rot = -PI * 0.5
				_:
					desk_pos = Vector3(c.x + hx - inset, 0.0, c.z + along)
					desk_rot = PI * 0.5
			var desk := _add_art(decor, "desk_terminal", desk_pos, desk_rot, 1.0, "ArchiveDesk")
			if desk != null:
				var half := Vector3(0.8, 0.62, 0.5) if (wall == "N" or wall == "S") else Vector3(0.5, 0.62, 0.8)
				_add_blocker(decor, "DeskBlock_R%02d" % rid, desk_pos + Vector3(0.0, half.y, 0.0), half * 2.0)
				# Dim CRT screen glow (per-instance override of the GLB Screen material).
				_replace_model_mat(desk, "Screen", _emissive_mat(L_CRT, 0.9, Color(0.02, 0.1, 0.07)))
		# One rack in the opposite corner.
		var rack_corner := Vector3(c.x - (hx - 0.85), 0.0, c.z - (hz - 1.3)) if wall != "W" else Vector3(c.x + (hx - 0.95), 0.0, c.z - (hz - 1.3))
		var rack := _add_art(decor, "server_rack", rack_corner, PI * 0.25 if wall != "W" else -PI * 0.25, 1.0, "Rack")
		if rack != null:
			_add_blocker(decor, "RackBlock_R%02d" % rid, rack_corner + Vector3(0.0, 1.0, 0.0), Vector3(0.9, 2.0, 0.9))


# ---------------------------------------------------------------------------
# Hero rooms: double-height set pieces per archetype (landmarks sit on a blocked island)
# ---------------------------------------------------------------------------

func _build_hero_room(decor: Node3D, hero_root: Node3D, room: Dictionary, doors: Dictionary) -> void:
	var rid: int = int(room["id"])
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var h: float = float(room["height"])
	var arch: String = str(room.get("hero_archetype", ""))
	var ntag: String = "H%02d" % rid

	# Shared hero shell dressing: upper steel wall band, exposed roof trusses, hanging cables.
	var band_y := 3.05
	_add_box(decor, "Band_%s_N" % ntag, Vector3(c.x, band_y, c.z - hz + WALL_T * 0.5 + 0.045), Vector3(sz.x - 0.1, 0.24, 0.09), _mats["steel_wall"], false)
	_add_box(decor, "Band_%s_S" % ntag, Vector3(c.x, band_y, c.z + hz - WALL_T * 0.5 - 0.045), Vector3(sz.x - 0.1, 0.24, 0.09), _mats["steel_wall"], false)
	_add_box(decor, "Band_%s_W" % ntag, Vector3(c.x - hx + WALL_T * 0.5 + 0.045, band_y, c.z), Vector3(0.09, 0.24, sz.y - 0.1), _mats["steel_wall"], false)
	_add_box(decor, "Band_%s_E" % ntag, Vector3(c.x + hx - WALL_T * 0.5 - 0.045, band_y, c.z), Vector3(0.09, 0.24, sz.y - 0.1), _mats["steel_wall"], false)
	for tz in [-hz * 0.5, 0.0, hz * 0.5]:
		_add_box(decor, "Truss_%s" % ntag, Vector3(c.x, h - 0.17, c.z + tz), Vector3(sz.x - 0.5, 0.26, 0.24), _mats["steel_dark"], false)
		_add_box(decor, "TrussTie_%s" % ntag, Vector3(c.x, h - 0.62, c.z + tz), Vector3(sz.x - 1.6, 0.10, 0.16), _mats["steel_dark"], false, Vector3(0.0, 0.0, 0.20 if tz <= 0.0 else -0.20))
	for tx in [-hx * 0.55, hx * 0.55]:
		_add_box(decor, "RoofBeam_%s" % ntag, Vector3(c.x + tx, h - 0.42, c.z), Vector3(0.22, 0.22, sz.y - 0.5), _mats["steel_dark"], false)
	var crng := _local_rng("hero:%s:%d:%d:%d" % [arch, int(_geo_plan.get("seed", 0)), int(_geo_plan.get("floor", 1)), rid])
	for _cab in 3:
		var cx: float = c.x + crng.randf_range(-(hx - 2.2), hx - 2.2)
		var cz: float = c.z + crng.randf_range(-(hz - 2.2), hz - 2.2)
		var clen: float = crng.randf_range(1.3, 2.5)
		_add_box(decor, "Cable_%s" % ntag, Vector3(cx, h - 0.45 - clen * 0.5, cz), Vector3(0.035, clen, 0.035), _mats["rubber"], false, Vector3(crng.randf_range(-0.08, 0.08), 0.0, crng.randf_range(-0.08, 0.08)))
	_dress_common(decor, room, doors)
	# Puddles + moss around the room base (more than a standard room).
	for _i in 2:
		var px: float = c.x + crng.randf_range(-(hx - 2.6), hx - 2.6)
		var pz: float = c.z + crng.randf_range(-(hz - 2.6), hz - 2.6)
		var hero_puddle_r: float = crng.randf_range(0.55, 0.95)
		_add_disc(decor, "HeroPuddle_%s" % ntag, Vector3(px, 0.012, pz), hero_puddle_r, 0.012, _mats["puddle"], 12)
		_surface_puddles.append(Vector3(px, pz, hero_puddle_r * SURFACE_PUDDLE_RADIUS_SCALE))
	match arch:
		"lift_bay":
			_build_hero_lift_bay(decor, hero_root, room, doors, ntag)
		"reactor_hall":
			_build_hero_reactor(decor, hero_root, room, doors, ntag)
		"specimen_chamber":
			_build_hero_specimen(decor, hero_root, room, doors, ntag)
		"collapsed_storage":
			_build_hero_storage(decor, hero_root, room, doors, ntag)
		"control_archive":
			_build_hero_control(decor, hero_root, room, doors, ntag)


func _hero_crate_stack(hero_root: Node3D, decor: Node3D, base_pos: Vector3, specs: Array, block_size: Vector3, block_center: Vector3, tag: String) -> void:
	# specs: Array of {id, pos (relative to base), rot}
	for i in specs.size():
		var s: Dictionary = specs[i]
		var rel: Vector3 = s["pos"]
		_add_art(decor, str(s["id"]), Vector3(base_pos.x + rel.x, base_pos.y + rel.y, base_pos.z + rel.z), float(s.get("rot", 0.0)), float(s.get("scl", 1.0)), "HeroCrate")
	_add_blocker(hero_root, "StackBlock_%s" % tag, Vector3(base_pos.x + block_center.x, block_center.y, base_pos.z + block_center.z), block_size)


func _hero_doorless_pipes(decor: Node3D, room: Dictionary, doors: Dictionary, ntag: String, y: float, scl: float, max_count: int) -> void:
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var placed := 0
	for side in ["N", "S", "W", "E"]:
		if placed >= max_count:
			break
		if bool(doors[str(side)]):
			continue
		var half_along: float = hx if (side == "N" or side == "S") else hz
		var along: float = (half_along - 2.6) * (1.0 if placed % 2 == 0 else -1.0)
		if half_along < 4.6:
			along = 0.0
		_mount_wall_art(decor, "wall_pipe_set", c, hx, hz, str(side), along, y, scl, "HeroPipes_%s" % ntag)
		placed += 1


func _build_hero_lift_bay(decor: Node3D, hero_root: Node3D, room: Dictionary, doors: Dictionary, ntag: String) -> void:
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var h: float = float(room["height"])
	# Corner crate staging (always away from the centre elevator island).
	_hero_crate_stack(hero_root, decor, Vector3(c.x - hx + 1.2, 0.0, c.z - hz + 1.2), [
		{"id": "crate_lab_b", "pos": Vector3(0.18, 0.0, 0.0), "rot": 0.12},
		{"id": "crate_lab_a", "pos": Vector3(0.1, 1.125, 0.05), "rot": 0.55},
		{"id": "crate_lab_a", "pos": Vector3(1.45, 0.0, -0.05), "rot": -0.22},
	], Vector3(2.6, 1.95, 1.2), Vector3(0.68, 0.975, 0.0), "LB_A")
	_hero_crate_stack(hero_root, decor, Vector3(c.x + hx - 1.2, 0.0, c.z + hz - 1.2), [
		{"id": "crate_lab_b", "pos": Vector3(-0.1, 0.0, 0.0), "rot": -0.18},
		{"id": "crate_lab_c", "pos": Vector3(-0.05, 1.125, 0.02), "rot": 0.42},
	], Vector3(1.5, 1.95, 1.2), Vector3(-0.1, 0.975, 0.0), "LB_B")
	_add_art(decor, "barrel_hazard", Vector3(c.x + hx - 1.15, 0.0, c.z - hz + 1.2), 0.0, 1.0, "HeroBarrel")
	_add_art(decor, "barrel_hazard", Vector3(c.x + hx - 1.95, 0.0, c.z - hz + 1.12), 0.0, 1.0, "HeroBarrel")
	_add_art(decor, "barrel_hazard", Vector3(c.x - hx + 1.25, 0.0, c.z + hz - 1.25), 0.0, 1.0, "HeroBarrel")
	# Server rack + lockers mid-wall (always clear of the 2.0 m doorways).
	var rack_pos := Vector3(c.x + hx - 0.88, 0.0, c.z + 3.3)
	var rack := _add_art(decor, "server_rack", rack_pos, PI * 0.5, 1.0, "HeroRack")
	if rack != null:
		_add_blocker(hero_root, "RackBlock_%s" % ntag, rack_pos + Vector3(0.0, 1.0, 0.0), Vector3(0.92, 2.0, 1.0))
	var locker_pos := Vector3(c.x - hx + 0.56, 0.0, c.z - 3.4)
	var locker := _add_art(decor, "locker_bank", locker_pos, -PI * 0.5, 1.0, "HeroLocker")
	if locker != null:
		_add_blocker(hero_root, "LockerBlock_%s" % ntag, locker_pos + Vector3(0.0, 1.0, 0.0), Vector3(0.6, 2.0, 1.22))
	# Faint teal chevron pad strips around the lift island (floor paint glow, dim).
	for i in 4:
		var ang: float = float(i) * PI * 0.5 + PI * 0.25
		_add_box(decor, "LiftChevron_%s" % ntag, Vector3(c.x + cos(ang) * 2.6, 0.015, c.z + sin(ang) * 2.6), Vector3(0.7, 0.02, 0.14), _mats["hazard"], false, Vector3(0.0, -ang + PI * 0.5, 0.0))
	_add_art_rot(decor, "vent_grate", Vector3(c.x - 3.3, 0.03, c.z + 3.3), Vector3(-PI * 0.5, 0.0, 0.0), 0.9, "HeroVent")
	_add_art_rot(decor, "vent_grate", Vector3(c.x + 3.3, 0.03, c.z - 3.3), Vector3(-PI * 0.5, 0.0, 0.0), 0.9, "HeroVent")
	_hero_doorless_pipes(decor, room, doors, ntag, 3.35, 1.3, 2)


func _build_hero_reactor(decor: Node3D, hero_root: Node3D, room: Dictionary, doors: Dictionary, ntag: String) -> void:
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var h: float = float(room["height"])
	var lc := Vector3(c.x, 0.0, c.z + 0.3)
	# Central dead reactor / turbine vessel on a raised riveted plinth (blocking island).
	_add_box(hero_root, "TurbinePlinth_%s" % ntag, Vector3(lc.x, 0.15, lc.z), Vector3(4.9, 0.3, 5.3), _mats["steel_wall"])
	_add_torus(decor, "TurbineRim_%s" % ntag, Vector3(lc.x, 0.31, lc.z), 2.55, 2.72, _mats["dado"])
	var turbine := _add_art(hero_root, "hero_reactor_turbine", Vector3(lc.x, 0.3, lc.z), 0.0, 1.0, "Landmark")
	if turbine == null:
		_add_box(decor, "TurbineFallback_%s" % ntag, Vector3(lc.x, 2.9, lc.z), Vector3(4.6, 5.4, 4.8), _mats["steel_dark"], false)
	# Two auxiliary gensets against the +Z wall, angled toward the room.
	for sx in [-1.0, 1.0]:
		var gx: float = c.x + sx * 6.2
		var gz: float = c.z + hz - 1.1
		var gen := _add_art(decor, "hub_generator", Vector3(gx, 0.0, gz), sx * -0.32, 1.0, "Genset")
		if gen == null:
			_add_box(decor, "GensetFallback_%s" % ntag, Vector3(gx, 0.83, gz), Vector3(2.0, 1.66, 1.2), _mats["steel_dark"], false)
		_add_blocker(hero_root, "GensetBlock_%s" % ntag, Vector3(gx, 0.83, gz), Vector3(2.0, 1.66, 1.25))
	# Dark catwalk ring high on both long walls.
	for sgn in [-1.0, 1.0]:
		var cz: float = c.z + sgn * (hz - 1.15)
		_add_box(decor, "Catwalk_%s" % ntag, Vector3(c.x, 4.2, cz), Vector3(sz.x - 4.2, 0.1, 0.92), _mats["steel_dark"], false)
		_add_box(decor, "CatwalkRail_%s" % ntag, Vector3(c.x, 5.08, cz - sgn * 0.42), Vector3(sz.x - 4.2, 0.06, 0.06), _mats["steel_dark"], false)
		for k in 4:
			var px: float = c.x + (float(k) - 1.5) * ((sz.x - 4.6) / 3.0)
			_add_box(decor, "CatwalkPost_%s" % ntag, Vector3(px, 4.66, cz - sgn * 0.42), Vector3(0.06, 0.84, 0.06), _mats["steel_dark"], false)
	# Corner dressing.
	_hero_crate_stack(hero_root, decor, Vector3(c.x - hx + 1.2, 0.0, c.z + hz - 1.2), [
		{"id": "crate_lab_b", "pos": Vector3(0.0, 0.0, 0.0), "rot": 0.4},
		{"id": "crate_lab_a", "pos": Vector3(0.06, 1.125, 0.02), "rot": -0.25},
		{"id": "crate_lab_a", "pos": Vector3(1.1, 0.0, 0.08), "rot": 0.15},
	], Vector3(2.2, 1.95, 1.2), Vector3(0.4, 0.975, 0.0), "RX_Crate")
	_add_art(decor, "server_rack", Vector3(c.x + hx - 1.15, 0.0, c.z - hz + 1.2), -PI * 0.75, 1.0, "HeroRack")
	if not bool(doors["N"]):
		_add_art(decor, "crate_lab_c", Vector3(c.x - hx + 1.25, 0.0, c.z - hz + 1.25), 0.5, 1.0, "HeroCrate")
	_add_art(decor, "barrel_hazard", Vector3(c.x + hx - 1.2, 0.0, c.z + hz - 1.2), 0.0, 1.0, "HeroBarrel")
	_add_art(decor, "barrel_hazard", Vector3(c.x + hx - 2.0, 0.0, c.z + hz - 1.25), 0.0, 1.0, "HeroBarrel")
	_add_art(decor, "barrel_hazard", Vector3(c.x - hx + 1.2, 0.0, c.z - 2.6), 0.0, 1.0, "HeroBarrel")
	# Small red beacon lens on the vessel crown (plan light sits next to it).
	_add_disc(decor, "BeaconLens_%s" % ntag, Vector3(c.x + 1.75, 4.82, c.z - 1.25), 0.09, 0.12, _mats["glow_red"], 10)
	_add_box(decor, "GaugeLens_%s" % ntag, Vector3(c.x - 3.85, 1.58, c.z - 2.5), Vector3(0.10, 0.2, 0.06), _mats["glow_amber"], false)
	_hero_doorless_pipes(decor, room, doors, ntag, 4.55, 1.7, 2)


func _build_hero_specimen(decor: Node3D, hero_root: Node3D, room: Dictionary, doors: Dictionary, ntag: String) -> void:
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var h: float = float(room["height"])
	var tc := Vector3(c.x, 0.0, c.z - 0.4)
	# Cracked culture tank on a mossy plinth island.
	_add_box(hero_root, "TankPlinth_%s" % ntag, Vector3(tc.x, 0.125, tc.z), Vector3(3.8, 0.25, 4.1), _mats["steel_wall"])
	var tank := _add_art(hero_root, "hero_culture_tank_broken", Vector3(tc.x, 0.25, tc.z), 0.0, 1.0, "Landmark")
	if tank == null:
		_add_box(decor, "TankFallback_%s" % ntag, Vector3(tc.x, 2.7, tc.z), Vector3(3.4, 4.9, 4.2), _mats["steel_dark"], false)
	_add_torus(decor, "GantryRing_%s" % ntag, Vector3(tc.x, h - 1.02, tc.z), 2.55, 2.78, _mats["steel_dark"], Vector3(0.14, 0.3, 0.10))
	# Bio-residue glow lens at the tank base front.
	_add_disc(decor, "BioLens_%s" % ntag, Vector3(c.x + 0.3, 0.32, c.z + 1.75), 0.22, 0.06, _mats["glow_bio"], 12)
	# Smaller culture tanks along the walls with blockers.
	var tanks: Array = [
		{"pos": Vector3(c.x - hx + 1.45, 0.0, c.z + hz - 1.7), "rot": 0.7, "tag": "A"},
		{"pos": Vector3(c.x + hx - 1.45, 0.0, c.z + hz - 3.3), "rot": -0.55, "tag": "B"},
		{"pos": Vector3(c.x - hx + 1.5, 0.0, c.z - hz + 1.9), "rot": 2.35, "tag": "C"},
	]
	for tv in tanks:
		var td: Dictionary = tv
		var tp: Vector3 = td["pos"]
		var lt := _add_art(decor, "lab_tank", tp, float(td["rot"]), 1.0, "CultureTank")
		if lt == null:
			_add_box(decor, "TankProp_%s" % ntag, tp + Vector3(0.0, 1.1, 0.0), Vector3(0.9, 2.2, 1.0), _mats["steel_dark"], false)
		_add_blocker(hero_root, "TankBlock_%s_%s" % [ntag, str(td["tag"])], tp + Vector3(0.0, 1.1, 0.0), Vector3(0.9, 2.2, 1.05))
	_hero_crate_stack(hero_root, decor, Vector3(c.x + hx - 1.2, 0.0, c.z - hz + 1.2), [
		{"id": "crate_lab_c", "pos": Vector3(0.0, 0.0, 0.0), "rot": 0.3},
		{"id": "crate_lab_c", "pos": Vector3(0.05, 1.132, 0.02), "rot": -0.35},
	], Vector3(1.25, 2.26, 1.2), Vector3(0.0, 1.13, 0.0), "SP_Crate")
	_add_art_rot(decor, "vent_grate", Vector3(c.x - 2.7, 0.03, c.z + 3.7), Vector3(-PI * 0.5, 0.0, 0.0), 0.92, "HeroVent")
	_add_art_rot(decor, "vent_grate", Vector3(c.x + 2.7, 0.03, c.z + 3.7), Vector3(-PI * 0.5, 0.0, 0.0), 0.92, "HeroVent")
	_add_art(decor, "pipe_elbow", Vector3(c.x - hx + 0.7, 0.0, c.z + hz - 0.75), 0.0, 1.0, "PipeElbow")
	_add_art(decor, "pipe_elbow", Vector3(c.x + hx - 0.75, 0.0, c.z - hz + 0.7), PI, 1.0, "PipeElbow")
	# Moss mounds ringing the island base.
	for i in 6:
		var ang: float = float(i) * TAU / 6.0 + 0.35
		_add_mound(decor, "IslandMoss_%s" % ntag, Vector3(tc.x + cos(ang) * 2.75, 0.0, tc.z + sin(ang) * 2.9), 0.42 + 0.12 * float(i % 3), _mats["moss_dark"] if i % 2 == 0 else _mats["moss"])
	_hero_doorless_pipes(decor, room, doors, ntag, 4.25, 1.55, 2)
	# Faint teal cage-lamp lens (matches the spec plan light position).
	_add_box(decor, "TealLampLens_%s" % ntag, Vector3(c.x + hx - 2.4, 2.72, c.z + hz - 2.6), Vector3(0.12, 0.12, 0.12), _mats["glow_teal"], false)


func _build_hero_storage(decor: Node3D, hero_root: Node3D, room: Dictionary, doors: Dictionary, ntag: String) -> void:
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var h: float = float(room["height"])
	# Collapsed stacks heaped toward the centre-right (two blocked islands).
	_hero_crate_stack(hero_root, decor, Vector3(c.x - 1.85, 0.0, c.z - 1.05), [
		{"id": "crate_lab_b", "pos": Vector3(-0.5, 0.0, -0.3), "rot": 0.18},
		{"id": "crate_lab_c", "pos": Vector3(-0.48, 1.125, -0.28), "rot": -0.3},
		{"id": "crate_lab_a", "pos": Vector3(0.55, 0.0, 0.25), "rot": -0.42},
		{"id": "crate_lab_a", "pos": Vector3(0.42, 0.812, -0.45), "rot": 0.75},
		{"id": "crate_lab_c", "pos": Vector3(-0.55, 0.0, 0.65), "rot": 0.6},
	], Vector3(2.95, 2.0, 2.25), Vector3(0.0, 1.0, 0.0), "CS_A")
	_hero_crate_stack(hero_root, decor, Vector3(c.x + 2.15, 0.0, c.z + 1.05), [
		{"id": "crate_lab_b", "pos": Vector3(0.0, 0.0, 0.0), "rot": 0.12},
		{"id": "crate_lab_a", "pos": Vector3(0.08, 1.125, 0.04), "rot": 0.52},
		{"id": "crate_lab_c", "pos": Vector3(-0.04, 1.937, 0.0), "rot": -0.38},
		{"id": "crate_lab_a", "pos": Vector3(0.9, 0.0, -2.6), "rot": 0.4},
		{"id": "crate_lab_a", "pos": Vector3(0.15, 0.0, -2.75), "rot": -0.22},
	], Vector3(2.4, 2.6, 1.8), Vector3(0.0, 1.3, 0.0), "CS_B")
	# Crane chain + hook silhouette hanging from the roof (bottom clearance ~2.7 m).
	_add_box(decor, "CraneChain_%s" % ntag, Vector3(c.x + 0.2, 4.42, c.z + 0.1), Vector3(0.07, 2.36, 0.07), _mats["steel_dark"], false)
	_add_box(decor, "CraneHook_%s" % ntag, Vector3(c.x + 0.2, 3.02, c.z + 0.1), Vector3(0.46, 0.5, 0.34), _mats["steel_wall"], false, Vector3(0.0, 0.0, 0.25))
	_add_box(decor, "CraneTrolley_%s" % ntag, Vector3(c.x + 0.2, 5.5, c.z + 0.1), Vector3(1.5, 0.18, 0.3), _mats["steel_dark"], false)
	# Fallen roof beam + debris slabs.
	_add_box(decor, "FallenBeam_%s" % ntag, Vector3(c.x - 4.4, 0.2, c.z + 3.4), Vector3(3.8, 0.22, 0.3), _mats["steel_dark"], false, Vector3(0.06, 0.5, 0.14))
	_add_box(decor, "DebrisSlab_%s" % ntag, Vector3(c.x + 0.4, 0.08, c.z + 2.7), Vector3(1.5, 0.12, 1.0), _mats["concrete"], false, Vector3(0.05, 0.45, 0.10))
	# Wall dressing.
	var locker_a := Vector3(c.x - hx + 1.05, 0.0, c.z - hz + 0.72)
	var locker_b := Vector3(c.x + hx - 1.05, 0.0, c.z - hz + 0.72)
	var lka := _add_art(decor, "locker_bank", locker_a, PI, 1.0, "HeroLocker")
	if lka != null:
		_add_blocker(hero_root, "LockerBlock_%s_A" % ntag, locker_a + Vector3(0.0, 1.0, 0.0), Vector3(1.22, 2.0, 0.62))
	var lkb := _add_art(decor, "locker_bank", locker_b, PI, 1.0, "HeroLocker")
	if lkb != null:
		_add_blocker(hero_root, "LockerBlock_%s_B" % ntag, locker_b + Vector3(0.0, 1.0, 0.0), Vector3(1.22, 2.0, 0.62))
	_add_art(decor, "bunk_bed", Vector3(c.x - (hx - 2.6), 0.0, c.z + hz - 1.12), 0.0, 1.0, "HeroBunk")
	_add_art(decor, "bunk_bed", Vector3(c.x + (hx - 2.6), 0.0, c.z + hz - 1.12), 0.0, 1.0, "HeroBunk")
	for bp in [Vector3(c.x - hx + 1.3, 0.0, c.z + 2.1), Vector3(c.x - hx + 1.22, 0.0, c.z + 2.95), Vector3(c.x + hx - 1.35, 0.0, c.z + hz - 1.35)]:
		_add_art(decor, "barrel_hazard", bp, 0.0, 1.0, "HeroBarrel")
	_add_art(decor, "pipe_elbow", Vector3(c.x + hx - 0.9, 0.0, c.z + hz - 0.9), PI, 1.0, "PipeElbow")
	_add_art(decor, "pipe_elbow", Vector3(c.x - hx + 0.9, 0.0, c.z - hz + 0.9), 0.0, 1.0, "PipeElbow")
	_add_art(decor, "crate_lab_c", Vector3(c.x + 0.95, 0.0, c.z + 3.05), 0.65, 1.0, "HeroCrate")
	# Dead caged fixtures in the roof void + dim amber lens matching the maintenance lamp plan light.
	var dead_lens: StandardMaterial3D = _emissive_mat(Color(0.62, 0.70, 0.60), 0.2, Color(0.06, 0.065, 0.06))
	for fxp in [Vector3(c.x - 3.0, h - 0.02, c.z + 0.5), Vector3(c.x + 3.2, h - 0.02, c.z + 0.5)]:
		var fx := _add_art(decor, "ceiling_light", fxp, 0.0, 0.88, "DeadFixture")
		if fx != null:
			_replace_model_mat(fx, "E_White", dead_lens)
	_add_box(decor, "MaintLampLens_%s" % ntag, Vector3(c.x - 3.3, 2.5, c.z + 2.8), Vector3(0.16, 0.1, 0.16), _mats["glow_amber"], false)
	_hero_doorless_pipes(decor, room, doors, ntag, 3.15, 1.35, 2)


func _build_hero_control(decor: Node3D, hero_root: Node3D, room: Dictionary, doors: Dictionary, ntag: String) -> void:
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var h: float = float(room["height"])
	var dead_lens: StandardMaterial3D = _emissive_mat(Color(0.62, 0.70, 0.60), 0.2, Color(0.06, 0.065, 0.06))
	var back: String = _pick_doorless_side(doors, ["N", "S", "W", "E"])
	if back == "":
		# Every wall has a doorway: free-standing bank in the far (+X,+Z) quadrant, facing the centre.
		var bp := Vector3(c.x + hx - 3.5, 0.0, c.z + hz - 3.5)
		var to_c := Vector3(c.x - bp.x, 0.0, c.z - bp.z)
		var yaw: float = atan2(-to_c.x, -to_c.z)
		var bank_f := _add_art(hero_root, "hub_console_bank", bp, yaw, 1.0, "ArchiveBank")
		if bank_f == null:
			_add_box(decor, "BankFallback_%s" % ntag, bp + Vector3(0.0, 0.83, 0.0), Vector3(2.6, 1.65, 1.1), _mats["steel_dark"], false)
		_add_blocker(hero_root, "BankBlock_%s" % ntag, bp + Vector3(0.0, 0.83, 0.0), Vector3(2.3, 1.65, 2.3))
		_replace_model_mat(bank_f, "Screen", _emissive_mat(L_CRT, 1.0, Color(0.02, 0.1, 0.07)))
	else:
		# Wall-frame math: center_dir points from the chosen (doorless) wall into the room.
		var center_dir := Vector3.ZERO
		var along_axis := Vector3.RIGHT
		var bank_rot := 0.0
		var wall_dist_face := 0.0     # room centre -> inner wall face
		var half_along_face := 0.0    # room centre -> inner wall corner along the wall
		var near_x := true
		match back:
			"N":
				center_dir = Vector3(0, 0, 1)
				along_axis = Vector3(1, 0, 0)
				bank_rot = PI
				wall_dist_face = hz - WALL_T * 0.5
				half_along_face = hx - WALL_T * 0.5
				near_x = false
			"S":
				center_dir = Vector3(0, 0, -1)
				along_axis = Vector3(1, 0, 0)
				bank_rot = 0.0
				wall_dist_face = hz - WALL_T * 0.5
				half_along_face = hx - WALL_T * 0.5
				near_x = false
			"W":
				center_dir = Vector3(1, 0, 0)
				along_axis = Vector3(0, 0, 1)
				bank_rot = -PI * 0.5
				wall_dist_face = hx - WALL_T * 0.5
				half_along_face = hz - WALL_T * 0.5
				near_x = true
			_:
				center_dir = Vector3(-1, 0, 0)
				along_axis = Vector3(0, 0, 1)
				bank_rot = PI * 0.5
				wall_dist_face = hx - WALL_T * 0.5
				half_along_face = hz - WALL_T * 0.5
				near_x = true
		var wall_face: Vector3 = c - center_dir * wall_dist_face
		var bank_pos: Vector3 = wall_face + center_dir * 0.86
		var bank := _add_art(hero_root, "hub_console_bank", bank_pos, bank_rot, 1.0, "ArchiveBank")
		if bank == null:
			_add_box(decor, "BankFallback_%s" % ntag, bank_pos + Vector3(0.0, 0.83, 0.0), Vector3(2.6, 1.65, 1.0) if not near_x else Vector3(1.0, 1.65, 2.6), _mats["steel_dark"], false)
		_add_blocker(hero_root, "BankBlock_%s" % ntag, bank_pos + Vector3(0.0, 0.83, 0.0), Vector3(2.6, 1.65, 1.02) if not near_x else Vector3(1.02, 1.65, 2.6))
		_replace_model_mat(bank, "Screen", _emissive_mat(L_CRT, 1.0, Color(0.02, 0.1, 0.07)))
		# Two dead desk terminals flanking the bank along the same wall.
		for sd in [-1.0, 1.0]:
			var dpos: Vector3 = wall_face + along_axis * (sd * 2.3) + center_dir * 0.68
			var desk := _add_art(hero_root, "desk_terminal", dpos, bank_rot, 1.0, "ArchiveDesk")
			if desk == null:
				_add_box(decor, "DeskFallback_%s" % ntag, dpos + Vector3(0.0, 0.6, 0.0), Vector3(1.56, 1.2, 0.92) if not near_x else Vector3(0.92, 1.2, 1.56), _mats["steel_dark"], false)
			else:
				_replace_model_mat(desk, "Screen", _emissive_mat(Color(0.22, 0.50, 0.40), 0.7, Color(0.02, 0.08, 0.06)))
			_add_blocker(hero_root, "DeskBlock_%s_%s" % [ntag, "L" if sd < 0.0 else "R"], dpos + Vector3(0.0, 0.6, 0.0), Vector3(1.56, 1.2, 0.92) if not near_x else Vector3(0.92, 1.2, 1.56))
		# Relay racks in the two corners of the bank wall.
		for sd2 in [-1.0, 1.0]:
			var rpos: Vector3 = wall_face + along_axis * (sd2 * (half_along_face - 0.64)) + center_dir * 0.56
			var rack := _add_art(hero_root, "server_rack", rpos, bank_rot, 1.0, "RelayRack")
			if rack == null:
				_add_box(decor, "RackFallback_%s" % ntag, rpos + Vector3(0.0, 1.0, 0.0), Vector3(0.95, 2.0, 0.92) if not near_x else Vector3(0.92, 2.0, 0.95), _mats["steel_dark"], false)
			_add_blocker(hero_root, "RackBlock_%s_%s" % [ntag, "L" if sd2 < 0.0 else "R"], rpos + Vector3(0.0, 1.0, 0.0), Vector3(0.95, 2.0, 0.92) if not near_x else Vector3(0.92, 2.0, 0.95))
		# Locker bank on the opposite wall when that wall has no doorway.
		var opp_side := "S"
		match back:
			"N":
				opp_side = "S"
			"S":
				opp_side = "N"
			"W":
				opp_side = "E"
			_:
				opp_side = "W"
		if not bool(doors[opp_side]):
			var opp_face: Vector3 = c + center_dir * wall_dist_face
			var lk_pos: Vector3 = opp_face - center_dir * 0.44
			var lk_rot: float = bank_rot + PI
			var lk := _add_art(hero_root, "locker_bank", lk_pos, lk_rot, 1.0, "HeroLocker")
			if lk == null:
				_add_box(decor, "LockerFallback_%s" % ntag, lk_pos + Vector3(0.0, 1.0, 0.0), Vector3(1.24, 2.0, 0.66) if not near_x else Vector3(0.66, 2.0, 1.24), _mats["steel_dark"], false)
			_add_blocker(hero_root, "LockerBlock_%s" % ntag, lk_pos + Vector3(0.0, 1.0, 0.0), Vector3(1.24, 2.0, 0.66) if not near_x else Vector3(0.66, 2.0, 1.24))
	_add_art_rot(decor, "vent_grate", Vector3(c.x - 2.4, 0.03, c.z + 2.2), Vector3(-PI * 0.5, 0.0, 0.0), 0.9, "HeroVent")
	_add_art_rot(decor, "vent_grate", Vector3(c.x + 2.4, 0.03, c.z + 2.2), Vector3(-PI * 0.5, 0.0, 0.0), 0.9, "HeroVent")
	# Dead ceiling fixtures in the roof void.
	for fxp in [Vector3(c.x - 2.6, h - 0.02, c.z), Vector3(c.x + 2.6, h - 0.02, c.z)]:
		var fx := _add_art(decor, "ceiling_light", fxp, 0.0, 0.88, "DeadFixture")
		if fx != null:
			_replace_model_mat(fx, "E_White", dead_lens)
	# Paper / tape debris: thin pale sheets scattered near the centre.
	var sheet_mat: Material = _mats["concrete"]
	for k in 4:
		var dx: float = c.x + (float(k) - 1.5) * 1.15 + 0.3
		var dz: float = c.z + (-1.0 if k % 2 == 0 else 0.8)
		_add_box(decor, "DebrisSheet_%s" % ntag, Vector3(dx, 0.013, dz), Vector3(0.3, 0.012, 0.42), sheet_mat, false, Vector3(0.0, float(k) * 0.7, 0.0))
	_hero_doorless_pipes(decor, room, doors, ntag, 3.25, 1.2, 2)


# ---------------------------------------------------------------------------
# Corridors: narrow, low, ribbed, rusted, almost dark
# ---------------------------------------------------------------------------

func _build_corridor(corridors: Node3D, decor: Node3D, lights_root: Node3D, edge: Dictionary, idx: int) -> void:
	var da: Vector3 = edge["door_a"]
	var db: Vector3 = edge["door_b"]
	var axis_v := Vector3(db.x - da.x, 0.0, db.z - da.z)
	var gap: float = axis_v.length()
	var dir := axis_v / maxf(gap, 0.001)
	var mid := Vector3((da.x + db.x) * 0.5, 0.0, (da.z + db.z) * 0.5)
	var clen: float = maxf(0.6, gap - WALL_T)
	var x_axis: bool = absf(dir.x) > 0.5
	var ch: float = CORRIDOR_HEIGHT
	var inner_w: float = CORRIDOR_WIDTH
	var outer_w: float = CORRIDOR_WIDTH + WALL_T * 2.0
	var side_off: float = CORRIDOR_WIDTH * 0.5 + WALL_T * 0.5
	var cname := "Corr_%02d" % idx
	var wall_mat: Material = _mats["wall"]
	var dado_mat: Material = _mats["dado"]
	var rib_mat: Material = _mats["steel_wall"]
	var util := Vector3(0.0, 0.0, 1.0)   # along-corridor unit vector
	var latv := Vector3(1.0, 0.0, 0.0)   # lateral unit vector
	if x_axis:
		util = Vector3(1, 0, 0)
		latv = Vector3(0, 0, 1)
	else:
		util = Vector3(0, 0, 1)
		latv = Vector3(1, 0, 0)

	# Floor / ceiling / walls (2.3 m clear width, 2.8 m ceiling).
	if x_axis:
		_add_box(corridors, "%s_Floor" % cname, Vector3(mid.x, -0.15, mid.z), Vector3(clen, 0.3, outer_w), _mats["corridor_floor"])
		_add_box(corridors, "%s_Ceil" % cname, Vector3(mid.x, ch + 0.15, mid.z), Vector3(clen, 0.3, outer_w), _mats["ceiling"])
		_add_box(corridors, "%s_WallA" % cname, Vector3(mid.x, ch * 0.5, mid.z - side_off), Vector3(clen, ch, WALL_T), wall_mat)
		_add_box(corridors, "%s_WallB" % cname, Vector3(mid.x, ch * 0.5, mid.z + side_off), Vector3(clen, ch, WALL_T), wall_mat)
	else:
		_add_box(corridors, "%s_Floor" % cname, Vector3(mid.x, -0.15, mid.z), Vector3(outer_w, 0.3, clen), _mats["corridor_floor"])
		_add_box(corridors, "%s_Ceil" % cname, Vector3(mid.x, ch + 0.15, mid.z), Vector3(outer_w, 0.3, clen), _mats["ceiling"])
		_add_box(corridors, "%s_WallA" % cname, Vector3(mid.x - side_off, ch * 0.5, mid.z), Vector3(WALL_T, ch, clen), wall_mat)
		_add_box(corridors, "%s_WallB" % cname, Vector3(mid.x + side_off, ch * 0.5, mid.z), Vector3(WALL_T, ch, clen), wall_mat)

	# Dado bands + steel trims on both walls.
	var dado_inset: float = inner_w * 0.5 - 0.022
	for lsgn in [-1.0, 1.0]:
		var wpos: Vector3 = mid + latv * (lsgn * dado_inset)
		var dsz := Vector3(clen - 0.04, 0.9, 0.045) if x_axis else Vector3(0.045, 0.9, clen - 0.04)
		_add_box(decor, "%s_Dado" % cname, Vector3(wpos.x, 0.45, wpos.z), dsz, dado_mat, false)
		var tsz := Vector3(clen - 0.04, 0.07, 0.07) if x_axis else Vector3(0.07, 0.07, clen - 0.04)
		_add_box(decor, "%s_DadoTrim" % cname, Vector3(wpos.x, 0.93, wpos.z), tsz, _mats["steel_dark"], false)

	# Centre drain channel strip (recorded metal walk zone along the corridor centreline).
	var drain_len: float = maxf(0.0, clen - 0.2)
	var drain_sz := Vector3(drain_len, 0.012, 0.34) if x_axis else Vector3(0.34, 0.012, drain_len)
	_add_box(decor, "%s_Drain" % cname, Vector3(mid.x, 0.008, mid.z), drain_sz, _mats["steel_dark"], false)
	_surface_drains.append({
		"axis_x": x_axis, "cx": mid.x, "cz": mid.z,
		"half_len": drain_len * 0.5, "half_width": SURFACE_DRAIN_HALF_WIDTH,
	})

	# Bulkhead ribs every 1.5 m (portal frames: 2 wall ribs + top rib; protrude 0.1 m, clear 2.1 m).
	var rib_count: int = clampi(int(floor(clen / CORRIDOR_RIB_SPACING)), 1, CORRIDOR_RIB_MAX)
	var rib_step: float = clen / float(rib_count + 1)
	for ri in rib_count:
		var along: float = -clen * 0.5 + rib_step * float(ri + 1)
		var rc: Vector3 = mid + util * along
		var rw := 0.16
		for lsgn2 in [-1.0, 1.0]:
			var rpos: Vector3 = rc + latv * (lsgn2 * (inner_w * 0.5 - 0.05))
			var rsz := Vector3(rw, ch, 0.11) if x_axis else Vector3(0.11, ch, rw)
			_add_box(decor, "%s_Rib" % cname, Vector3(rpos.x, ch * 0.5, rpos.z), rsz, rib_mat, false)
		var tpos: Vector3 = Vector3(rc.x, ch - 0.11, rc.z)
		var tsz2 := Vector3(rw, 0.22, inner_w) if x_axis else Vector3(inner_w, 0.22, rw)
		_add_box(decor, "%s_RibTop" % cname, tpos, tsz2, rib_mat, false)

	# Low overhead pipes + cable bundle along one wall (lowest edge ~2.47 m, above the player).
	var pipe_side: float = 0.80
	for pi in 2:
		var poff: float = pipe_side if pi == 0 else (pipe_side - 0.16)
		var py: float = 2.63 if pi == 0 else 2.55
		var psz := Vector3(clen - 0.5, 0.07, 0.07) if x_axis else Vector3(0.07, 0.07, clen - 0.5)
		var ppos: Vector3 = mid + latv * poff
		_add_box(decor, "%s_Pipe" % cname, Vector3(ppos.x, py, ppos.z), psz, _mats["copper"] if pi == 0 else _mats["steel_dark"], false)
	var csz := Vector3(clen - 0.6, 0.035, 0.035) if x_axis else Vector3(0.035, 0.035, clen - 0.6)
	var cpos: Vector3 = mid + latv * (-0.94)
	_add_box(decor, "%s_Cable" % cname, Vector3(cpos.x, 2.64, cpos.z), csz, _mats["rubber"], false)

	# Ceiling fixtures are ALL dead: barely-visible unpowered lenses (emissive 0.014-0.028) and
	# ZERO Omni/Spot lights in corridors. With the chest lamp off the corridor is total blackout
	# (no ceiling/door/wall outlines); the lamp reveals a tight line down the corridor.
	var fixture_count: int = clampi(int(round(clen / 4.4)), 1, 4)
	var dead_lens: StandardMaterial3D = _emissive_mat(Color(0.56, 0.64, 0.56), 0.014, Color(0.025, 0.027, 0.025))
	var dim_lens: StandardMaterial3D = _emissive_mat(Color(0.60, 0.68, 0.60), 0.028, Color(0.032, 0.035, 0.032))
	var glimmer_slot: int = fixture_count / 2
	for fi in fixture_count:
		var f_along: float = 0.0
		if fixture_count > 1:
			f_along = lerpf(-clen * 0.5 + 1.4, clen * 0.5 - 1.4, float(fi) / float(fixture_count - 1))
		var fpos: Vector3 = mid + util * f_along
		var fx_rot: float = 0.0 if x_axis else PI * 0.5
		var fixture := _add_art(decor, "ceiling_light", Vector3(fpos.x, ch - 0.015, fpos.z), fx_rot, 0.86, "CorrFixture")
		if fixture != null:
			_replace_model_mat(fixture, "E_White", dim_lens if fi == glimmer_slot else dead_lens)

# Corridor grime: puddles, moss clumps at wall bases, occasional wall vent.
	var crng := _local_rng("corridor:%d:%d:%d" % [int(_geo_plan.get("seed", 0)), int(_geo_plan.get("floor", 1)), idx])
	var puddle_n: int = 1 + (1 if clen > 7.0 else 0)
	for _p in puddle_n:
		var p_along: float = crng.randf_range(-clen * 0.5 + 1.0, clen * 0.5 - 1.0)
		var p_lat: float = crng.randf_range(-0.55, 0.55)
		var pp: Vector3 = mid + util * p_along + latv * p_lat
		var corr_puddle_r: float = crng.randf_range(0.3, 0.5)
		_add_disc(decor, "%s_Puddle" % cname, Vector3(pp.x, 0.012, pp.z), corr_puddle_r, 0.012, _mats["puddle"], 10)
		_surface_puddles.append(Vector3(pp.x, pp.z, corr_puddle_r * SURFACE_PUDDLE_RADIUS_SCALE))
	for _m in 3:
		var m_along: float = crng.randf_range(-clen * 0.5 + 0.8, clen * 0.5 - 0.8)
		var m_side: float = -1.0 if crng.randf() < 0.5 else 1.0
		var mp: Vector3 = mid + util * m_along + latv * (m_side * (inner_w * 0.5 - 0.22))
		_add_mound(decor, "%s_Moss" % cname, Vector3(mp.x, 0.0, mp.z), crng.randf_range(0.16, 0.28), _mats["moss_dark"] if crng.randf() < 0.65 else _mats["moss"])
	if idx % 3 == 0:
		# Vent grate lying flush on the corridor floor beside a wall.
		var v_side: float = 1.0 if (idx % 2 == 0) else -1.0
		var vp: Vector3 = mid + latv * (v_side * (inner_w * 0.5 - 0.52)) + util * crng.randf_range(-clen * 0.2, clen * 0.2)
		_add_art_rot(decor, "vent_grate", Vector3(vp.x, 0.035, vp.z), Vector3(-PI * 0.5, 0.0, 0.0), 0.8, "CorrVent")


func _lights_seq_add() -> void:
	_box_seq += 1


# ---------------------------------------------------------------------------
# Lighting nodes from the plan
# ---------------------------------------------------------------------------

func _build_plan_light(lights_root: Node3D, decor: Node3D, light: Dictionary, idx: int) -> void:
	var pos: Vector3 = light["pos"]
	var col: Color = light["color"]
	var energy: float = float(light["energy"])
	var lrange: float = float(light.get("range", 4.0))
	var rid: int = int(light.get("room", -1))
	var kind: String = str(light.get("kind", "lamp"))
	var is_spot: bool = bool(light.get("spot", false))
	var angle: float = float(light.get("angle", 40.0))
	var target: Vector3 = light.get("target", pos + Vector3(0.0, -2.0, 0.0))
	var flick_k: float = float(light.get("flicker_intensity", 0.0))
	var pulse: float = float(light.get("pulse", 0.0))
	var phase: float = float(light.get("phase", 0.0))
	var seed_v: int = int(absi(hash("plan:%d:%d:%d" % [int(_geo_plan.get("seed", 0)), idx, rid])) % 9973)
	_box_seq += 1
	if is_spot:
		var sp := SpotLight3D.new()
		sp.name = "Pool_R%02d_%05d" % [rid, _box_seq]
		sp.position = pos
		var dirv: Vector3 = target - pos
		if dirv.length_squared() < 0.01:
			dirv = Vector3(0.0, -1.0, 0.0)
		sp.transform = Transform3D(Basis.looking_at(dirv.normalized(), Vector3.UP if absf(dirv.normalized().y) < 0.95 else Vector3.FORWARD), pos)
		sp.light_color = col
		sp.light_energy = energy
		sp.spot_range = lrange
		sp.spot_angle = angle
		sp.spot_attenuation = 1.0
		sp.spot_angle_attenuation = 1.15
		sp.shadow_enabled = false
		sp.set_meta("bunker_base_energy", energy)
		sp.set_meta("bunker_flicker", flick_k)
		# Hero shaft pools: if the plan gave no flicker, add a very gentle deterministic breathing
		# pulse (<= 6 % of base energy, ~0.7 Hz) so the reveal light is never dead-static.
		sp.set_meta("bunker_pulse", pulse if pulse > 0.0 else 0.06)
		sp.set_meta("bunker_pulse_speed", 1.5 if pulse > 0.0 else 0.7)
		sp.set_meta("bunker_phase", phase)
		sp.set_meta("bunker_seed", seed_v)
		lights_root.add_child(sp)
		# Broken roof / skylight aperture just above the shaft origin.
		_add_box(decor, "Skylight_R%02d" % rid, Vector3(pos.x, pos.y + 0.46, pos.z), Vector3(2.3, 0.06, 1.9), _emissive_mat(Color(col.r * 0.85, col.g * 0.85, col.b * 0.85), 0.8, Color(0.1, 0.12, 0.12)), false, Vector3(0.0, 0.2 * float(idx % 3 - 1), 0.0))
		return
	var ol := OmniLight3D.new()
	ol.name = "Lamp_%s_R%02d_%05d" % [kind, rid, _box_seq]
	ol.position = pos
	ol.light_color = col
	ol.light_energy = energy
	ol.omni_range = lrange
	ol.omni_attenuation = 1.7
	ol.shadow_enabled = false
	ol.set_meta("bunker_base_energy", energy)
	ol.set_meta("bunker_flicker", flick_k)
	ol.set_meta("bunker_pulse", pulse)
	ol.set_meta("bunker_pulse_speed", 1.4 if kind == "bio" else 2.2)
	ol.set_meta("bunker_phase", phase)
	ol.set_meta("bunker_seed", seed_v)
	lights_root.add_child(ol)
	# Tiny visible practical fixture so the source of the glow reads in the dark.
	match kind:
		"lamp", "amber":
			_add_box(decor, "LampLens_R%02d" % rid, Vector3(pos.x, pos.y + 0.10, pos.z), Vector3(0.14, 0.1, 0.14), _emissive_mat(col, 1.0, col.darkened(0.78)), false)
			_add_box(decor, "LampCap_R%02d" % rid, Vector3(pos.x, pos.y + 0.19, pos.z), Vector3(0.24, 0.06, 0.24), _mats["steel_dark"], false)
		"beacon":
			_add_disc(decor, "BeaconOrb_R%02d" % rid, pos, 0.085, 0.16, _emissive_mat(col, 1.35, col.darkened(0.75)), 10)
		"bio":
			_add_disc(decor, "BioOrb_R%02d" % rid, pos, 0.11, 0.12, _emissive_mat(col, 1.0, col.darkened(0.75)), 10)
		"crt":
			_add_box(decor, "CrtLens_R%02d" % rid, pos, Vector3(0.22, 0.16, 0.04), _emissive_mat(col, 1.0, col.darkened(0.78)), false)


# ---------------------------------------------------------------------------
# Crates (collision from the plan box, visual from the art pack)
# ---------------------------------------------------------------------------

func _build_prop(props_root: Node3D, decor: Node3D, prop: Dictionary, idx: int) -> void:
	var pos: Vector3 = prop["pos"]
	var size: Vector3 = prop["size"]
	var rid: int = int(prop["room"])
	_add_blocker(props_root, "CrateBlock_%02d_R%02d" % [idx, rid], pos, size)
	var kinds: Array = ["crate_lab_a", "crate_lab_b", "crate_lab_c"]
	var heights: Array = [0.812, 1.125, 1.132]
	var pick: int = int(absi(hash("propkind:%d:%d:%d:%d" % [int(_geo_plan.get("seed", 0)), rid, idx, int(size.x * 100.0)])) % 3)
	var lr := _local_rng("proprot:%d:%d:%d" % [rid, idx, int(size.z * 100.0)])
	var rot_y: float = float(lr.randi_range(0, 3)) * (PI * 0.5) + lr.randf_range(-0.14, 0.14)
	var scl: float = clampf(size.y / float(heights[pick]), 0.72, 1.3)
	var model := _add_art(decor, str(kinds[pick]), Vector3(pos.x, 0.0, pos.z), rot_y, scl, "Crate")
	if model == null:
		_add_box(decor, "CrateFallback", pos, size, _mats["crate"], false)


func _build_spawn_points(plan: Dictionary) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var rooms: Array = plan.get("rooms", [])
	if rooms.is_empty():
		return out
	var start_id: int = int(plan.get("start_room", 0))
	var center: Vector3 = (rooms[start_id] as Dictionary)["center"]
	var xs: Array[float] = [-1.8, -0.6, 0.6, 1.8]
	var zs: Array[float] = [-0.6, 0.6]
	for z0 in zs:
		for x0 in xs:
			var pos := Vector3(center.x + x0, 0.05, center.z + z0)
			var dir := Vector3(-x0, 0.0, -z0).normalized()
			out.append(Transform3D(Basis.looking_at(dir, Vector3.UP), pos))
	return out
