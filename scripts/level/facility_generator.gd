class_name FacilityGenerator
extends RefCounted
## Echo Descent — deterministic facility planner + runtime geometry builder (ROADMAP §5.11).
##
## `generate(seed_value, floor_num)` is a pure function of its arguments: every random
## choice is drawn from one seeded RandomNumberGenerator in a fixed order, so host and
## clients build byte-identical plans (and therefore identical node trees) from the same
## `run_seed` / `floor_depth`.
##
## `build_geometry(parent, plan)` turns a plan into primitive-mesh nodes (BoxMesh /
## StaticBody3D — no CSG) and returns `{spawn_points: Array[Transform3D], world_root: Node3D}`.

const GRID_SPACING := 18.0
const WALL_HEIGHT := 3.2
const DOOR_WIDTH := 3.0
const DOOR_HEIGHT := 2.6
const WALL_T := 0.3
const MIN_ROOM_SIZE := 10.0
const MAX_ROOM_SIZE := 14.0
const DIRS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
const SIDES := ["N", "S", "W", "E"]

var _box_seq: int = 0
var _mats: Dictionary = {}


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


# ===========================================================================
# Plan generation
# ===========================================================================

func generate(seed_value: int, floor_num: int) -> Dictionary:
	var floor_n: int = clampi(floor_num, 1, 999)
	var rng := _make_rng(seed_value, floor_n)
	var room_target: int = clampi(6 + floor_n * 2, 6, 20)
	var half_floor: int = floori(float(floor_n) / 2.0)
	var power_required: int = clampi(2 + half_floor, 2, 4)

	# -----------------------------------------------------------------------
	# 1. Tree growth on the 18 m grid. Start room at cell (0,0).
	#    The first three rooms always branch directly off the start room so
	#    the tree can never degenerate into a single chain (guarantees enough
	#    leaf rooms for blast doors).
	# -----------------------------------------------------------------------
	var cells: Array[Vector2i] = [Vector2i(0, 0)]
	var half_sizes: Array[Vector2] = [Vector2(7.0, 7.0)]  # start hall = 14 x 14 m
	var cell_to_id: Dictionary = {Vector2i(0, 0): 0}
	var parents: Array[int] = [-1]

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
				# Deterministic fallback scan (practically unreachable with <= 20 rooms).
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
		var hx: float = float(rng.randi_range(5, 7))  # 10, 12 or 14 m (always even)
		var hz: float = float(rng.randi_range(5, 7))
		cell_to_id[new_cell] = cells.size()
		cells.append(new_cell)
		half_sizes.append(Vector2(hx, hz))
		parents.append(parent_id)

	var room_count: int = cells.size()

	# Centers, footprints, adjacency.
	var centers: Array[Vector3] = []
	var sizes: Array[Vector2] = []
	for i in room_count:
		centers.append(Vector3(float(cells[i].x) * GRID_SPACING, 0.0, float(cells[i].y) * GRID_SPACING))
		sizes.append(Vector2(half_sizes[i].x * 2.0, half_sizes[i].y * 2.0))

	var adj: Array = []
	for _i in room_count:
		adj.append([])
	var edges: Array = []
	for i in range(1, room_count):
		var a: int = parents[i]
		var b: int = i
		var door_a: Vector3 = _door_position(centers[a], half_sizes[a], centers[b])
		var door_b: Vector3 = _door_position(centers[b], half_sizes[b], centers[a])
		edges.append({"a": a, "b": b, "door_a": door_a, "door_b": door_b})
		(adj[a] as Array).append(b)
		(adj[b] as Array).append(a)

	# -----------------------------------------------------------------------
	# 2. Special rooms: exit = farthest from start (BFS); two console rooms;
	#    blast-door leaf rooms.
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
	# 3. Room dicts (types + per-room edge info).
	# -----------------------------------------------------------------------
	var rooms: Array = []
	for i in room_count:
		rooms.append({
			"id": i,
			"cell": cells[i],
			"center": centers[i],
			"size": sizes[i],
			"type": "normal",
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

	# -----------------------------------------------------------------------
	# 4. Enemies: at least one of each kind; extras drawn randomly.
	# -----------------------------------------------------------------------
	var enemy_count: int = clampi(3 + half_floor, 3, 9)
	var enemy_kinds: Array = ["mimic", "listener", "lurker"]
	var kind_table: Array = ["mimic", "listener", "lurker"]
	for _k in range(3, enemy_count):
		enemy_kinds.append(kind_table[rng.randi_range(0, 2)])
	_shuffle(rng, enemy_kinds)
	var enemies: Array = []
	var enemy_rooms_pool: Array[int] = _ids_excluding(room_count, [0])
	for i in enemy_count:
		var kind: String = str(enemy_kinds[i])
		var rid: int = enemy_rooms_pool[rng.randi_range(0, enemy_rooms_pool.size() - 1)]
		var pos: Vector3 = _pick_point(rng, rooms[rid], 2.8, 2.3, [], 1.2)
		enemies.append({"kind": kind, "room": rid, "position": pos, "name": "Enemy_%03d" % i})

	# -----------------------------------------------------------------------
	# 5. Traps.
	# -----------------------------------------------------------------------
	var traps: Array = []
	# 5a. Lockdown blast doors on leaf rooms (config per ROADMAP §5.11).
	for bi in blast_rooms.size():
		var rid2: int = blast_rooms[bi]
		var room2: Dictionary = rooms[rid2]
		var redges: Array = room2["edges"]
		var e0: Dictionary = redges[0]
		var nb_room: Dictionary = rooms[int(e0["to"])]
		var room_center: Vector3 = room2["center"]
		var nb_center: Vector3 = nb_room["center"]
		var out_dir := Vector3(nb_center.x - room_center.x, 0.0, nb_center.z - room_center.z)
		out_dir = out_dir.normalized()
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
			},
			"name": "BlastDoor_%02d" % bi,
		})

	# 5b. Laser tripwires across corridors near doorways.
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
		var t_off: float = 0.65 if from_a else maxf(0.65, gap - 0.65)
		var beam_center := Vector3(da.x + axis.x * t_off, 1.0, da.z + axis.z * t_off)
		var half_span := 1.3
		var wa := Vector3(beam_center.x - perp.x * half_span, 1.0, beam_center.z - perp.z * half_span)
		var wb := Vector3(beam_center.x + perp.x * half_span, 1.0, beam_center.z + perp.z * half_span)
		traps.append({
			"kind": "tripwire",
			"room": int(te["a"]) if from_a else int(te["b"]),
			"config": {"a": wa, "b": wb, "damage": 25 + 3 * floor_n},
			"name": "Tripwire_%02d" % ti,
		})

	# 5c. Hallucination gas vents in rooms (never the start room).
	var vent_count: int = clampi(1 + half_floor, 1, 4)
	var vent_rooms: Array[int] = _sample_unique(rng, mini(vent_count, enemy_rooms_pool.size()), enemy_rooms_pool)
	vent_rooms.sort()
	var reserved_points: Array = []
	for vi in vent_rooms.size():
		var vrid: int = vent_rooms[vi]
		var vpos: Vector3 = _pick_point(rng, rooms[vrid], 2.8, 2.6, reserved_points, 1.6)
		reserved_points.append(vpos)
		traps.append({
			"kind": "vent",
			"room": vrid,
			"config": {"position": vpos, "radius": 2.0, "duration": 8.0},
			"name": "Vent_%02d" % vi,
		})

	# -----------------------------------------------------------------------
	# 6. Loot.
	# -----------------------------------------------------------------------
	var loot: Array = []
	var occupied: Array = []
	var pool_non_start: Array[int] = _ids_excluding(room_count, [0])

	# Power cells: exactly `power_required`, each in a distinct room (never start).
	var cell_rooms: Array[int] = _sample_unique(rng, power_required, pool_non_start)
	cell_rooms.sort()
	for rid3 in cell_rooms:
		_place_loot(rng, rooms, loot, occupied, "power_cell", 1, rid3)

	# Keycards 1-2 (distinct rooms, never start).
	var keycard_n: int = rng.randi_range(1, 2)
	var keycard_rooms: Array[int] = _sample_unique(rng, keycard_n, pool_non_start)
	keycard_rooms.sort()
	for rid4 in keycard_rooms:
		_place_loot(rng, rooms, loot, occupied, "keycard", 1, rid4)

	# Stun batons 1-2 (distinct rooms, never start).
	var baton_n: int = rng.randi_range(1, 2)
	var baton_rooms: Array[int] = _sample_unique(rng, baton_n, pool_non_start)
	baton_rooms.sort()
	for rid5 in baton_rooms:
		_place_loot(rng, rooms, loot, occupied, "stun_baton", 1, rid5)

	# Motion sensors 1-2 (distinct rooms, never start).
	var sensor_n: int = rng.randi_range(1, 2)
	var sensor_rooms: Array[int] = _sample_unique(rng, sensor_n, pool_non_start)
	sensor_rooms.sort()
	for rid6 in sensor_rooms:
		_place_loot(rng, rooms, loot, occupied, "motion_sensor", 1, rid6)

	# Batteries: 3 + floor/2.
	var battery_n: int = 3 + half_floor
	for _b in battery_n:
		var brid: int = pool_non_start[rng.randi_range(0, pool_non_start.size() - 1)]
		_place_loot(rng, rooms, loot, occupied, "battery_pack", 1, brid)

	# Research Data stacks (15-35 each).
	var research_n: int = clampi(4 + floori(float(floor_n) / 3.0) + rng.randi_range(0, 1), 4, 9)
	for _r in research_n:
		var rrid: int = pool_non_start[rng.randi_range(0, pool_non_start.size() - 1)]
		_place_loot(rng, rooms, loot, occupied, "research_data", rng.randi_range(15, 35), rrid)

	# Scrap stacks (5-12 each).
	var scrap_n: int = clampi(4 + floori(float(floor_n) / 4.0) + rng.randi_range(0, 1), 4, 9)
	for _s in scrap_n:
		var srid: int = pool_non_start[rng.randi_range(0, pool_non_start.size() - 1)]
		_place_loot(rng, rooms, loot, occupied, "scrap", rng.randi_range(5, 12), srid)

	# One extra walkie-talkie near the start (guaranteed if the start player dropped theirs).
	var start_center: Vector3 = centers[0]
	var walkie_pos := Vector3(start_center.x + 2.4, 0.0, start_center.z - 2.4)
	occupied.append(walkie_pos)
	loot.append({"item_id": "walkie_talkie", "count": 1, "room": 0, "position": walkie_pos})

	for i in loot.size():
		(loot[i] as Dictionary)["name"] = "Item_%03d" % i

	# -----------------------------------------------------------------------
	# 7. Supply caches (1-2), keycard-locked, content bundles.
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
		var cpos: Vector3 = _pick_point(rng, rooms[crid], 2.9, 2.7, occupied, 1.6)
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
	# 8. Hiding spots: 2 dark corners per room + an occasional vent recess.
	# -----------------------------------------------------------------------
	var hide_spots: Array = []
	for room in rooms:
		var rc: Vector3 = (room as Dictionary)["center"]
		var rsz: Vector2 = (room as Dictionary)["size"]
		var rhx: float = rsz.x * 0.5
		var rhz: float = rsz.y * 0.5
		var corners: Array[Vector3] = [
			Vector3(rc.x - (rhx - 1.5), 0.0, rc.z - (rhz - 1.5)),
			Vector3(rc.x + (rhx - 1.5), 0.0, rc.z - (rhz - 1.5)),
			Vector3(rc.x + (rhx - 1.5), 0.0, rc.z + (rhz - 1.5)),
			Vector3(rc.x - (rhx - 1.5), 0.0, rc.z + (rhz - 1.5)),
		]
		var first_corner: int = rng.randi_range(0, 3)
		hide_spots.append(corners[first_corner])
		hide_spots.append(corners[(first_corner + 2) % 4])
		# Vent hiding recess in some rooms (never on a doorway side).
		if rng.randf() < 0.42:
			var door_sides: Array = []
			for e in ((room as Dictionary)["edges"] as Array):
				var ds: Vector3 = ((e as Dictionary)["door_self"] as Vector3) - rc
				if absf(ds.x) > absf(ds.z):
					door_sides.append("E" if ds.x > 0.0 else "W")
				else:
					door_sides.append("S" if ds.z > 0.0 else "N")
			var free_sides: Array = []
			for sd in SIDES:
				if not door_sides.has(sd):
					free_sides.append(sd)
			if not free_sides.is_empty():
				var pick_side: String = str(free_sides[rng.randi_range(0, free_sides.size() - 1)])
				var inset := 1.0
				var vent_pos := rc
				if pick_side == "N":
					vent_pos = Vector3(rc.x, 0.0, rc.z - (rhz - inset))
				elif pick_side == "S":
					vent_pos = Vector3(rc.x, 0.0, rc.z + (rhz - inset))
				elif pick_side == "W":
					vent_pos = Vector3(rc.x - (rhx - inset), 0.0, rc.z)
				else:
					vent_pos = Vector3(rc.x + (rhx - inset), 0.0, rc.z)
				hide_spots.append(vent_pos)

	# -----------------------------------------------------------------------
	# 9. Room lights (dim; flashlight stays relevant).
	# -----------------------------------------------------------------------
	var lights: Array = []
	for room in rooms:
		var lc: Vector3 = (room as Dictionary)["center"]
		var lsz: Vector2 = (room as Dictionary)["size"]
		var rtype: String = str((room as Dictionary)["type"])
		var long_x: bool = lsz.x >= lsz.y
		var long_len: float = lsz.x if long_x else lsz.y
		var col: Color
		var energy: float
		if rtype == "start":
			col = Color(0.72, 0.86, 1.0)
			energy = 1.5
		elif rtype == "exit":
			col = Color(0.46, 0.95, 0.8)
			energy = 1.25
		elif rtype == "console_a" or rtype == "console_b":
			col = Color(1.0, 0.74, 0.44)
			energy = 1.15
		else:
			var palette: Array = [Color(0.62, 0.78, 1.0), Color(0.86, 0.83, 0.72), Color(0.72, 0.9, 0.95)]
			col = palette[rng.randi_range(0, palette.size() - 1)]
			energy = rng.randf_range(0.85, 1.12)
		var light_count: int = 2 if long_len >= 12.0 else 1
		for li in light_count:
			var lpos := Vector3(lc.x, 3.02, lc.z)
			if light_count == 2:
				var off: float = long_len * 0.23
				if long_x:
					lpos.x += (-off if li == 0 else off)
				else:
					lpos.z += (-off if li == 0 else off)
			lights.append({"pos": lpos, "color": col, "energy": energy, "room": int((room as Dictionary)["id"])})

	# -----------------------------------------------------------------------
	# 10. Crates against walls (never block doorways or room centers).
	# -----------------------------------------------------------------------
	var props: Array = []
	for room in rooms:
		var rdict: Dictionary = room
		var want_props: int = 1 + (1 if rng.randf() < 0.45 else 0)
		var placed := 0
		for _p in want_props:
			for _attempt in 14:
				var pcenter: Vector3 = rdict["center"]
				var psz: Vector2 = rdict["size"]
				var phx: float = psz.x * 0.5
				var phz: float = psz.y * 0.5
				var side: int = rng.randi_range(0, 3)
				var crate_size := Vector3(rng.randf_range(0.9, 1.3), rng.randf_range(0.8, 1.25), rng.randf_range(0.9, 1.3))
				var along_range: float
				if side == 0 or side == 1:
					along_range = maxf(0.3, phx - 1.9)
				else:
					along_range = maxf(0.3, phz - 1.9)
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
				if not _prop_spot_ok(rdict, ppos, crate_size, occupied, props):
					continue
				props.append({"pos": ppos, "size": crate_size, "room": int(rdict["id"])})
				placed += 1
				break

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
		"loot": loot,
		"enemies": enemies,
		"traps": traps,
		"caches": caches,
		"hide_spots": hide_spots,
		"lights": lights,
		"props": props,
	}


# ---------------------------------------------------------------------------
# Placement helpers
# ---------------------------------------------------------------------------

func _place_loot(rng: RandomNumberGenerator, rooms: Array, loot: Array, occupied: Array, item_id: String, count: int, rid: int) -> void:
	var pos: Vector3 = _pick_point(rng, rooms[rid], 2.4, 2.3, occupied, 1.25)
	occupied.append(pos)
	loot.append({"item_id": item_id, "count": count, "room": rid, "position": pos})


func _pick_point(rng: RandomNumberGenerator, room: Dictionary, margin: float, avoid_center: float, avoid_points: Array, avoid_radius: float = 1.3) -> Vector3:
	var center: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var limit_x: float = maxf(0.5, sz.x * 0.5 - margin)
	var limit_z: float = maxf(0.5, sz.y * 0.5 - margin)
	for _attempt in 16:
		var px: float = center.x + rng.randf_range(-limit_x, limit_x)
		var pz: float = center.z + rng.randf_range(-limit_z, limit_z)
		if Vector2(px - center.x, pz - center.z).length() < avoid_center:
			continue
		var ok := true
		for q in avoid_points:
			var qv: Vector3 = q
			if Vector2(px - qv.x, pz - qv.z).length() < avoid_radius:
				ok = false
				break
		if ok:
			return Vector3(px, 0.0, pz)
	# Deterministic fallback: walk the room-extreme offsets (diagonals first) so the
	# point still respects the center clearance and avoid radii.
	var dirs: Array = [
		Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1),
		Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
	]
	var start_i: int = rng.randi_range(0, dirs.size() - 1)
	for k in dirs.size():
		var d: Vector2 = dirs[(start_i + k) % dirs.size()]
		var px2: float = center.x + d.x * limit_x * 0.92
		var pz2: float = center.z + d.y * limit_z * 0.92
		if Vector2(px2 - center.x, pz2 - center.z).length() < avoid_center:
			continue
		var ok2 := true
		for q in avoid_points:
			var qv: Vector3 = q
			if Vector2(px2 - qv.x, pz2 - qv.z).length() < avoid_radius:
				ok2 = false
				break
		if ok2:
			return Vector3(px2, 0.0, pz2)
	# Last resort: a random room-extreme corner.
	var ang: float = rng.randf_range(0.0, TAU)
	return Vector3(center.x + cos(ang) * limit_x, 0.0, center.z + sin(ang) * limit_z)


func _prop_spot_ok(room: Dictionary, pos: Vector3, size: Vector3, occupied: Array, props: Array) -> bool:
	var hx_c: float = size.x * 0.5
	var hz_c: float = size.z * 0.5
	var center: Vector3 = room["center"]
	# Never crowd the room center (consoles, elevator pad, spawn grid).
	var center_keep := 2.1
	if absf(pos.x - center.x) < center_keep + hx_c + 0.35 and absf(pos.z - center.z) < center_keep + hz_c + 0.35:
		return false
	# Never block a doorway (3 m gap + margin on both sides).
	for e in ((room as Dictionary)["edges"] as Array):
		var door: Vector3 = ((e as Dictionary)["door_self"] as Vector3)
		if absf(pos.x - door.x) < 1.75 + hx_c and absf(pos.z - door.z) < 1.75 + hz_c:
			return false
	# Keep loot / caches reachable.
	for q in occupied:
		var qv: Vector3 = q
		if absf(qv.x - pos.x) < hx_c + 0.45 and absf(qv.z - pos.z) < hz_c + 0.45:
			return false
	# No overlap with other crates.
	for p in props:
		var pd: Dictionary = p
		var ppos: Vector3 = pd["pos"]
		var psize: Vector3 = pd["size"]
		if absf(ppos.x - pos.x) < (psize.x + size.x) * 0.5 + 0.3 and absf(ppos.z - pos.z) < (psize.z + size.z) * 0.5 + 0.3:
			return false
	return true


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
	# Outside every room: nearest room center.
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


static func compute_path(plan: Dictionary, from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var rooms: Array = plan.get("rooms", [])
	if rooms.is_empty():
		return out
	var start_id: int = find_room_index_for_position(plan, from)
	var goal_id: int = find_room_index_for_position(plan, to)
	if start_id < 0 or goal_id < 0:
		return out
	_append_unique_path(out, Vector3(from.x, 0.0, from.z))
	var target := Vector3(to.x, 0.0, to.z)
	if start_id == goal_id:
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
	for pi in range(0, id_path.size() - 1):
		var a_id: int = id_path[pi]
		var b_id: int = id_path[pi + 1]
		_append_unique_path(out, _edge_door_mid(rooms[a_id], b_id))
		if pi + 1 < id_path.size() - 1:
			var rc: Vector3 = (rooms[b_id] as Dictionary)["center"]
			_append_unique_path(out, Vector3(rc.x, 0.0, rc.z))
	_append_unique_path(out, target)
	return out


# ===========================================================================
# Geometry builder
# ===========================================================================

func build_geometry(parent: Node3D, plan: Dictionary) -> Dictionary:
	_box_seq = 0
	_mats = _build_materials()

	var world_root := Node3D.new()
	world_root.name = "World"
	parent.add_child(world_root)

	var structure := Node3D.new()
	structure.name = "Structure"
	world_root.add_child(structure)
	var corridors := Node3D.new()
	corridors.name = "Corridors"
	world_root.add_child(corridors)
	var props_root := Node3D.new()
	props_root.name = "Props"
	world_root.add_child(props_root)
	var decor := Node3D.new()
	decor.name = "Decor"
	world_root.add_child(decor)
	var lights_root := Node3D.new()
	lights_root.name = "Lights"
	world_root.add_child(lights_root)

	var we := WorldEnvironment.new()
	we.name = "FacilityEnvironment"
	we.environment = _make_environment()
	world_root.add_child(we)

	var rooms: Array = plan.get("rooms", [])
	for room in rooms:
		_build_room(structure, decor, props_root, room)
	var edges: Array = plan.get("edges", [])
	for ei in edges.size():
		_build_corridor(corridors, decor, lights_root, edges[ei], ei)
	for light in (plan.get("lights", []) as Array):
		_build_light(lights_root, decor, light)
	var props: Array = plan.get("props", [])
	for pi in props.size():
		_build_prop(props_root, decor, props[pi], pi)
	var spawn_points: Array[Transform3D] = _build_spawn_points(plan)

	return {"spawn_points": spawn_points, "world_root": world_root}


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


func _build_materials() -> Dictionary:
	return {
		"floor": _make_mat(Color(0.15, 0.16, 0.18), 0.9, 0.1),
		"corridor_floor": _make_mat(Color(0.115, 0.125, 0.145), 0.9, 0.15),
		"wall": _make_mat(Color(0.2, 0.22, 0.25), 0.86, 0.12),
		"ceiling": _make_mat(Color(0.085, 0.095, 0.11), 0.92, 0.08),
		"steel": _make_mat(Color(0.33, 0.37, 0.41), 0.4, 0.76),
		"crate": _make_mat(Color(0.3, 0.25, 0.17), 0.7, 0.25),
		"crate_trim": _make_mat(Color(0.43, 0.38, 0.27), 0.5, 0.5),
		"strip_start": _make_mat(Color(0.04, 0.14, 0.18), 0.3, 0.1, Color(0.2, 0.85, 1.0), 2.0),
		"strip_exit": _make_mat(Color(0.03, 0.15, 0.08), 0.3, 0.1, Color(0.3, 1.0, 0.55), 2.2),
		"strip_console": _make_mat(Color(0.18, 0.1, 0.03), 0.3, 0.1, Color(1.0, 0.68, 0.28), 2.2),
		"strip_normal": _make_mat(Color(0.16, 0.05, 0.02), 0.3, 0.1, Color(1.0, 0.36, 0.18), 1.15),
		"strip_corridor": _make_mat(Color(0.16, 0.08, 0.03), 0.3, 0.1, Color(1.0, 0.55, 0.2), 1.0),
		"fixture": _make_mat(Color(0.6, 0.7, 0.85), 0.4, 0.0, Color(0.75, 0.85, 1.0), 2.0),
		"start_pad": _make_mat(Color(0.05, 0.13, 0.17), 0.5, 0.2, Color(0.2, 0.75, 1.0), 0.7),
		"exit_pad": _make_mat(Color(0.04, 0.14, 0.08), 0.5, 0.2, Color(0.3, 1.0, 0.6), 0.8),
		"console_pad": _make_mat(Color(0.15, 0.09, 0.03), 0.5, 0.2, Color(1.0, 0.65, 0.25), 0.75),
	}


func _make_environment() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.006, 0.008, 0.012)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.43, 0.56)
	env.ambient_light_energy = 0.22
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.08
	return env


func _room_accent_key(room_type: String) -> String:
	if room_type == "start":
		return "strip_start"
	if room_type == "exit":
		return "strip_exit"
	if room_type == "console_a" or room_type == "console_b":
		return "strip_console"
	return "strip_normal"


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
	node.name = "%s_%04d" % [base_name, _box_seq]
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


func _add_torus(parent: Node3D, base_name: String, pos: Vector3, inner: float, outer: float, mat: Material) -> MeshInstance3D:
	_box_seq += 1
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = 36
	tm.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.name = "%s_%04d" % [base_name, _box_seq]
	mi.mesh = tm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_room(structure: Node3D, decor: Node3D, _props_root: Node3D, room: Dictionary) -> void:
	var rid: int = int(room["id"])
	var c: Vector3 = room["center"]
	var sz: Vector2 = room["size"]
	var w: float = sz.x
	var d: float = sz.y
	var hx: float = w * 0.5
	var hz: float = d * 0.5
	var room_type: String = str(room["type"])
	var accent_mat: Material = _mats[_room_accent_key(room_type)]

	# Door sides for this room.
	var doors := {"N": false, "S": false, "W": false, "E": false}
	for e in (room["edges"] as Array):
		var ds: Vector3 = ((e as Dictionary)["door_self"] as Vector3) - c
		if absf(ds.x) > absf(ds.z):
			doors["E" if ds.x > 0.0 else "W"] = true
		else:
			doors["S" if ds.z > 0.0 else "N"] = true

	# Floor + ceiling slabs (top of floor at y=0, underside of ceiling at y=WALL_HEIGHT).
	_add_box(structure, "Floor_R%02d" % rid, Vector3(c.x, -0.15, c.z), Vector3(w + WALL_T, 0.3, d + WALL_T), _mats["floor"])
	_add_box(structure, "Ceil_R%02d" % rid, Vector3(c.x, WALL_HEIGHT + 0.15, c.z), Vector3(w + WALL_T, 0.3, d + WALL_T), _mats["ceiling"])

	# Walls with optional doorway gap + lintel.
	for side in SIDES:
		_build_wall_side(structure, decor, rid, str(side), c, w, d, hx, hz, bool(doors[side]), accent_mat)

	# Low emissive wall strips (baseboard emergency lighting).
	_build_wall_strips(decor, rid, c, w, d, hx, hz, doors, accent_mat)

	# Special room floor marker.
	if room_type == "exit":
		_add_box(decor, "ExitPad_R%02d" % rid, Vector3(c.x, 0.011, c.z), Vector3(3.8, 0.022, 3.8), _mats["exit_pad"], false)
		_add_torus(decor, "ExitRing_R%02d" % rid, Vector3(c.x, 0.03, c.z), 2.26, 2.38, _mats["strip_exit"])
	elif room_type == "console_a" or room_type == "console_b":
		_add_box(decor, "ConsolePad_R%02d" % rid, Vector3(c.x, 0.011, c.z), Vector3(2.8, 0.022, 2.8), _mats["console_pad"], false)
		_add_torus(decor, "ConsoleRing_R%02d" % rid, Vector3(c.x, 0.03, c.z), 1.55, 1.66, _mats["strip_console"])
	elif room_type == "start":
		_add_torus(decor, "StartRing_R%02d" % rid, Vector3(c.x, 0.03, c.z), 2.55, 2.68, _mats["strip_start"])
		_add_box(decor, "StartPadLine_R%02d" % rid, Vector3(c.x, 0.012, c.z), Vector3(w - 3.2, 0.02, 0.14), _mats["start_pad"], false)


func _build_wall_side(structure: Node3D, decor: Node3D, rid: int, side: String, c: Vector3, w: float, d: float, hx: float, hz: float, has_door: bool, accent: Material) -> void:
	var wall_h := WALL_HEIGHT
	var mid_y := wall_h * 0.5
	var half_gap := DOOR_WIDTH * 0.5
	var lintel_h := wall_h - DOOR_HEIGHT
	if side == "N" or side == "S":
		var z: float = c.z + (-hz if side == "N" else hz)
		var full_len: float = w + WALL_T
		if not has_door:
			_add_box(structure, "Wall_%s_R%02d" % [side, rid], Vector3(c.x, mid_y, z), Vector3(full_len, wall_h, WALL_T), _mats["wall"])
		else:
			var total_half: float = hx + WALL_T * 0.5
			var seg_len: float = maxf(0.2, total_half - half_gap)
			var off: float = half_gap + seg_len * 0.5
			_add_box(structure, "Wall_%s_R%02d_A" % [side, rid], Vector3(c.x - off, mid_y, z), Vector3(seg_len, wall_h, WALL_T), _mats["wall"])
			_add_box(structure, "Wall_%s_R%02d_B" % [side, rid], Vector3(c.x + off, mid_y, z), Vector3(seg_len, wall_h, WALL_T), _mats["wall"])
			_add_box(structure, "Lintel_%s_R%02d" % [side, rid], Vector3(c.x, DOOR_HEIGHT + lintel_h * 0.5, z), Vector3(DOOR_WIDTH, lintel_h, WALL_T), _mats["wall"])
			# Steel door frame (decor).
			_add_box(decor, "Frame_%s_R%02d_A" % [side, rid], Vector3(c.x - half_gap - 0.08, DOOR_HEIGHT * 0.5, z), Vector3(0.16, DOOR_HEIGHT, WALL_T + 0.12), _mats["steel"], false)
			_add_box(decor, "Frame_%s_R%02d_B" % [side, rid], Vector3(c.x + half_gap + 0.08, DOOR_HEIGHT * 0.5, z), Vector3(0.16, DOOR_HEIGHT, WALL_T + 0.12), _mats["steel"], false)
			_add_box(decor, "Frame_%s_R%02d_T" % [side, rid], Vector3(c.x, DOOR_HEIGHT + 0.07, z), Vector3(DOOR_WIDTH + 0.32, 0.14, WALL_T + 0.12), _mats["steel"], false)
			for gi in 2:
				var sgn: float = -1.0 if gi == 0 else 1.0
				_add_box(decor, "DoorGlow_%s_R%02d_%d" % [side, rid, gi], Vector3(c.x, DOOR_HEIGHT + 0.2, z + sgn * (WALL_T * 0.5 + 0.025)), Vector3(DOOR_WIDTH + 0.1, 0.05, 0.03), accent, false)
	else:
		var x: float = c.x + (-hx if side == "W" else hx)
		var full_len_z: float = d + WALL_T
		if not has_door:
			_add_box(structure, "Wall_%s_R%02d" % [side, rid], Vector3(x, mid_y, c.z), Vector3(WALL_T, wall_h, full_len_z), _mats["wall"])
		else:
			var total_half_z: float = hz + WALL_T * 0.5
			var seg_len2: float = maxf(0.2, total_half_z - half_gap)
			var off2: float = half_gap + seg_len2 * 0.5
			_add_box(structure, "Wall_%s_R%02d_A" % [side, rid], Vector3(x, mid_y, c.z - off2), Vector3(WALL_T, wall_h, seg_len2), _mats["wall"])
			_add_box(structure, "Wall_%s_R%02d_B" % [side, rid], Vector3(x, mid_y, c.z + off2), Vector3(WALL_T, wall_h, seg_len2), _mats["wall"])
			_add_box(structure, "Lintel_%s_R%02d" % [side, rid], Vector3(x, DOOR_HEIGHT + lintel_h * 0.5, c.z), Vector3(WALL_T, lintel_h, DOOR_WIDTH), _mats["wall"])
			_add_box(decor, "Frame_%s_R%02d_A" % [side, rid], Vector3(x, DOOR_HEIGHT * 0.5, c.z - half_gap - 0.08), Vector3(WALL_T + 0.12, DOOR_HEIGHT, 0.16), _mats["steel"], false)
			_add_box(decor, "Frame_%s_R%02d_B" % [side, rid], Vector3(x, DOOR_HEIGHT * 0.5, c.z + half_gap + 0.08), Vector3(WALL_T + 0.12, DOOR_HEIGHT, 0.16), _mats["steel"], false)
			_add_box(decor, "Frame_%s_R%02d_T" % [side, rid], Vector3(x, DOOR_HEIGHT + 0.07, c.z), Vector3(WALL_T + 0.12, 0.14, DOOR_WIDTH + 0.32), _mats["steel"], false)
			for gi2 in 2:
				var sgn2: float = -1.0 if gi2 == 0 else 1.0
				_add_box(decor, "DoorGlow_%s_R%02d_%d" % [side, rid, gi2], Vector3(x + sgn2 * (WALL_T * 0.5 + 0.025), DOOR_HEIGHT + 0.2, c.z), Vector3(0.03, 0.05, DOOR_WIDTH + 0.1), accent, false)


func _build_wall_strips(decor: Node3D, rid: int, c: Vector3, w: float, d: float, hx: float, hz: float, doors: Dictionary, accent: Material) -> void:
	var strip_y := 0.17
	for side in SIDES:
		var sd: String = str(side)
		var has_door: bool = bool(doors[sd])
		if sd == "N" or sd == "S":
			var z: float = c.z + ((-hz + WALL_T * 0.5 + 0.025) if sd == "N" else (hz - WALL_T * 0.5 - 0.025))
			if not has_door:
				_add_box(decor, "BaseStripe_%s_R%02d" % [sd, rid], Vector3(c.x, strip_y, z), Vector3(w - 0.9, 0.09, 0.04), accent, false)
			else:
				var seg: float = maxf(0.3, hx - 1.85)
				for sgn in [-1.0, 1.0]:
					_add_box(decor, "BaseStripe_%s_R%02d" % [sd, rid], Vector3(c.x + sgn * (1.6 + seg * 0.5), strip_y, z), Vector3(seg, 0.09, 0.04), accent, false)
		else:
			var x: float = c.x + ((-hx + WALL_T * 0.5 + 0.025) if sd == "W" else (hx - WALL_T * 0.5 - 0.025))
			if not has_door:
				_add_box(decor, "BaseStripe_%s_R%02d" % [sd, rid], Vector3(x, strip_y, c.z), Vector3(0.04, 0.09, d - 0.9), accent, false)
			else:
				var seg2: float = maxf(0.3, hz - 1.85)
				for sgn2 in [-1.0, 1.0]:
					_add_box(decor, "BaseStripe_%s_R%02d" % [sd, rid], Vector3(x, strip_y, c.z + sgn2 * (1.6 + seg2 * 0.5)), Vector3(0.04, 0.09, seg2), accent, false)


func _build_corridor(corridors: Node3D, decor: Node3D, lights_root: Node3D, edge: Dictionary, idx: int) -> void:
	var da: Vector3 = edge["door_a"]
	var db: Vector3 = edge["door_b"]
	var axis_v := Vector3(db.x - da.x, 0.0, db.z - da.z)
	var gap: float = axis_v.length()
	var dir := axis_v / maxf(gap, 0.001)
	var mid := Vector3((da.x + db.x) * 0.5, 0.0, (da.z + db.z) * 0.5)
	var clen: float = maxf(0.6, gap - WALL_T)
	var x_axis: bool = absf(dir.x) > 0.5
	var inner_w: float = DOOR_WIDTH
	var outer_w: float = DOOR_WIDTH + WALL_T * 2.0
	var side_off: float = DOOR_WIDTH * 0.5 + WALL_T * 0.5
	var wall_mat: Material = _mats["wall"]
	var cname := "Corr_%02d" % idx

	if x_axis:
		_add_box(corridors, "%s_Floor" % cname, Vector3(mid.x, -0.15, mid.z), Vector3(clen, 0.3, outer_w), _mats["corridor_floor"])
		_add_box(corridors, "%s_Ceil" % cname, Vector3(mid.x, WALL_HEIGHT + 0.15, mid.z), Vector3(clen, 0.3, outer_w), _mats["ceiling"])
		_add_box(corridors, "%s_WallN" % cname, Vector3(mid.x, WALL_HEIGHT * 0.5, mid.z - side_off), Vector3(clen, WALL_HEIGHT, WALL_T), wall_mat)
		_add_box(corridors, "%s_WallS" % cname, Vector3(mid.x, WALL_HEIGHT * 0.5, mid.z + side_off), Vector3(clen, WALL_HEIGHT, WALL_T), wall_mat)
		_add_box(decor, "%s_Strip" % cname, Vector3(mid.x, 0.014, mid.z), Vector3(maxf(0.4, clen - 0.8), 0.024, 0.14), _mats["strip_corridor"], false)
		_add_box(decor, "%s_Fixture" % cname, Vector3(mid.x, WALL_HEIGHT - 0.05, mid.z), Vector3(0.55, 0.07, 0.26), _mats["fixture"], false)
	else:
		_add_box(corridors, "%s_Floor" % cname, Vector3(mid.x, -0.15, mid.z), Vector3(outer_w, 0.3, clen), _mats["corridor_floor"])
		_add_box(corridors, "%s_Ceil" % cname, Vector3(mid.x, WALL_HEIGHT + 0.15, mid.z), Vector3(outer_w, 0.3, clen), _mats["ceiling"])
		_add_box(corridors, "%s_WallW" % cname, Vector3(mid.x - side_off, WALL_HEIGHT * 0.5, mid.z), Vector3(WALL_T, WALL_HEIGHT, clen), wall_mat)
		_add_box(corridors, "%s_WallE" % cname, Vector3(mid.x + side_off, WALL_HEIGHT * 0.5, mid.z), Vector3(WALL_T, WALL_HEIGHT, clen), wall_mat)
		_add_box(decor, "%s_Strip" % cname, Vector3(mid.x, 0.014, mid.z), Vector3(0.14, 0.024, maxf(0.4, clen - 0.8)), _mats["strip_corridor"], false)
		_add_box(decor, "%s_Fixture" % cname, Vector3(mid.x, WALL_HEIGHT - 0.05, mid.z), Vector3(0.26, 0.07, 0.55), _mats["fixture"], false)

	# Dim amber corridor light (keeps corridors moody but navigable).
	_box_seq += 1
	var l := OmniLight3D.new()
	l.name = "CorrLight_%02d_%04d" % [idx, _box_seq]
	l.position = Vector3(mid.x, 2.82, mid.z)
	l.light_color = Color(1.0, 0.62, 0.32)
	l.light_energy = 0.55
	l.omni_range = 6.0
	l.omni_attenuation = 1.25
	l.shadow_enabled = false
	lights_root.add_child(l)


func _build_light(lights_root: Node3D, decor: Node3D, light: Dictionary) -> void:
	var pos: Vector3 = light["pos"]
	var col: Color = light["color"]
	var energy: float = float(light["energy"])
	var rid: int = int(light["room"])
	_box_seq += 1
	var l := OmniLight3D.new()
	l.name = "RoomLight_R%02d_%04d" % [rid, _box_seq]
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = 10.5
	l.omni_attenuation = 1.2
	l.shadow_enabled = false
	lights_root.add_child(l)
	_add_box(decor, "LightFixture_R%02d" % rid, Vector3(pos.x, WALL_HEIGHT - 0.045, pos.z), Vector3(0.95, 0.07, 0.42), _mats["fixture"], false)


func _build_prop(props_root: Node3D, decor: Node3D, prop: Dictionary, idx: int) -> void:
	var pos: Vector3 = prop["pos"]
	var size: Vector3 = prop["size"]
	var rid: int = int(prop["room"])
	_add_box(props_root, "Crate_%02d_R%02d" % [idx, rid], pos, size, _mats["crate"])
	# Metal banding (decor only, slightly proud of the collider).
	var band_h := 0.08
	_add_box(decor, "CrateBand_%02d_A" % idx, Vector3(pos.x, pos.y + size.y * 0.5 - 0.14, pos.z), Vector3(size.x + 0.04, band_h, size.z + 0.04), _mats["crate_trim"], false)
	_add_box(decor, "CrateBand_%02d_B" % idx, Vector3(pos.x, pos.y - size.y * 0.5 + 0.13, pos.z), Vector3(size.x + 0.04, band_h, size.z + 0.04), _mats["crate_trim"], false)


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
