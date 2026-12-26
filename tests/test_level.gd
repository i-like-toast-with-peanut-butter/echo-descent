extends RefCounted
## Level domain tests (LevelAndHubAgent): FacilityGenerator determinism, scaling, loot / enemy /
## trap placement invariants, path API and runtime geometry builder.
##
## Pure static helpers — no scene tree / autoloads required. Usage from a runner:
##   var result: Dictionary = load("res://tests/test_level.gd").run_all()
##   # result = {passed:int, failed:int, failures:Array[String]}
## Every `test_*` function returns the same dictionary shape.

const SEEDS: Array[int] = [1, 42, 1234, 4242, 7777, 987654321]
const REQUIRED_PLAN_KEYS: Array[String] = [
	"seed", "floor", "rooms", "edges", "room_count", "power_cells_required", "start_room",
	"exit_room", "console_rooms", "loot", "enemies", "traps", "caches", "hide_spots", "lights", "props",
]


# ---------------------------------------------------------------------------
# Entry points
# ---------------------------------------------------------------------------

static func run_all() -> Dictionary:
	var passed := 0
	var failed := 0
	var failures: Array[String] = []
	var suites: Array = [
		test_determinism(),
		test_floor_scaling(),
		test_loot_and_caches(),
		test_enemies_and_traps(),
		test_paths_and_rooms(),
		test_geometry_builder(),
	]
	for suite_v in suites:
		var suite: Dictionary = suite_v
		passed += int(suite.get("passed", 0))
		failed += int(suite.get("failed", 0))
		var fl: Array = suite.get("failures", [])
		for f in fl:
			failures.append(str(f))
	return {"passed": passed, "failed": failed, "failures": failures}


## Convenience wrapper matching the Array[String] failure-list convention used by
## some other domain helpers (empty array == all level tests passed).
static func run_all_failures() -> Array[String]:
	var res: Dictionary = run_all()
	var out: Array[String] = []
	var raw: Array = res.get("failures", [])
	for f in raw:
		out.append(str(f))
	return out


## Detailed per-test entry points (each returns {passed, failed, failures}).
static func get_test_functions() -> Array[String]:
	return ["test_determinism", "test_floor_scaling", "test_loot_and_caches", "test_enemies_and_traps", "test_paths_and_rooms", "test_geometry_builder"]


static func _result(failures: Array[String], passed: int) -> Dictionary:
	return {"passed": passed, "failed": failures.size(), "failures": failures}


static func _expect(failures: Array[String], condition: bool, message: String) -> bool:
	if not condition:
		failures.append(message)
	return condition


static func _half_floor(floor_num: int) -> int:
	return int(floor(floor_num / 2.0))


static func _expected_rooms(floor_num: int) -> int:
	return clampi(6 + floor_num * 2, 6, 20)


static func _expected_enemies(floor_num: int) -> int:
	return clampi(3 + _half_floor(floor_num), 3, 9)


static func _expected_cells(floor_num: int) -> int:
	return clampi(2 + _half_floor(floor_num), 2, 4)


static func _expected_blast(floor_num: int) -> int:
	return clampi(1 + int(floor(floor_num / 3.0)), 1, 2)


static func _expected_tripwires(floor_num: int) -> int:
	return clampi(1 + _half_floor(floor_num), 1, 4)


# ---------------------------------------------------------------------------
# 1. Determinism
# ---------------------------------------------------------------------------

static func test_determinism() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for seed_v in SEEDS:
		for fl in range(1, 11):
			var a: Dictionary = gen.generate(seed_v, fl)
			var b: Dictionary = gen.generate(seed_v, fl)
			if _expect(failures, JSON.stringify(a) == JSON.stringify(b), "non-deterministic JSON seed=%d floor=%d" % [seed_v, fl]):
				passed += 1
			if _expect(failures, var_to_str(a) == var_to_str(b), "non-deterministic var_to_str seed=%d floor=%d" % [seed_v, fl]):
				passed += 1
	# A fresh generator instance must produce the same plan as a reused one.
	var fresh := FacilityGenerator.new()
	var reused: Dictionary = gen.generate(4242, 3)
	var fresh_plan: Dictionary = fresh.generate(4242, 3)
	if _expect(failures, JSON.stringify(reused) == JSON.stringify(fresh_plan), "fresh vs reused generator mismatch"):
		passed += 1
	# Different seeds / floors must change the plan.
	if _expect(failures, JSON.stringify(gen.generate(4242, 3)) != JSON.stringify(gen.generate(4243, 3)), "different seed produced identical plan"):
		passed += 1
	if _expect(failures, JSON.stringify(gen.generate(4242, 3)) != JSON.stringify(gen.generate(4242, 4)), "different floor produced identical plan"):
		passed += 1
	# Seed 0 and negative seeds are accepted.
	var zero_plan: Dictionary = gen.generate(0, 1)
	if _expect(failures, int(zero_plan.get("room_count", 0)) == 8, "seed 0 floor 1 room count"):
		passed += 1
	var neg_a: Dictionary = gen.generate(-55, 2)
	var neg_b: Dictionary = gen.generate(-55, 2)
	if _expect(failures, JSON.stringify(neg_a) == JSON.stringify(neg_b), "negative seed determinism"):
		passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 2. Scaling, room graph, special rooms
# ---------------------------------------------------------------------------

static func test_floor_scaling() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	var floors: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 20]
	for seed_v in [1234, 4242, 7777]:
		for fl in floors:
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			for key in REQUIRED_PLAN_KEYS:
				if _expect(failures, plan.has(key), "%s missing plan key '%s'" % [tag, key]):
					passed += 1
			var rooms: Array = plan.get("rooms", [])
			var edges: Array = plan.get("edges", [])
			var room_count: int = int(plan.get("room_count", -1))
			var expect_rooms := _expected_rooms(fl)
			if _expect(failures, room_count == expect_rooms and rooms.size() == expect_rooms, "%s room count %d != %d" % [tag, rooms.size(), expect_rooms]):
				passed += 1
			if _expect(failures, int(plan.get("floor", -1)) == fl, "%s floor field" % tag):
				passed += 1
			if _expect(failures, int(plan.get("seed", 0)) == seed_v, "%s seed field" % tag):
				passed += 1
			if _expect(failures, edges.size() == room_count - 1, "%s tree edges %d != %d" % [tag, edges.size(), room_count - 1]):
				passed += 1
			if _expect(failures, int(plan.get("start_room", -1)) == 0, "%s start_room" % tag):
				passed += 1
			if _expect(failures, int(plan.get("power_cells_required", -1)) == _expected_cells(fl), "%s power_cells_required" % tag):
				passed += 1

			# Cells unique, spaced on 18 m grid, start at (0,0); footprints 10-14 even.
			var seen_cells: Dictionary = {}
			var room_by_id: Dictionary = {}
			for r_v in rooms:
				var r: Dictionary = r_v
				var rid: int = int(r.get("id", -1))
				room_by_id[rid] = r
				var cell: Vector2i = r.get("cell", Vector2i.ZERO)
				if _expect(failures, not seen_cells.has(cell), "%s duplicate cell %s" % [tag, str(cell)]):
					passed += 1
				seen_cells[cell] = rid
				var center: Vector3 = r.get("center", Vector3.ZERO)
				if _expect(failures, is_equal_approx(center.x, float(cell.x) * 18.0) and is_equal_approx(center.z, float(cell.y) * 18.0), "%s cell/center mismatch room %d" % [tag, rid]):
					passed += 1
				var sz: Vector2 = r.get("size", Vector2.ZERO)
				var ok_size: bool = sz.x >= 10.0 and sz.x <= 14.0 and sz.y >= 10.0 and sz.y <= 14.0
				ok_size = ok_size and is_equal_approx(fmod(sz.x, 2.0), 0.0) and is_equal_approx(fmod(sz.y, 2.0), 0.0)
				if _expect(failures, ok_size, "%s bad room size %s" % [tag, str(sz)]):
					passed += 1
			if _expect(failures, int((room_by_id.get(0, {}) as Dictionary).get("cell", Vector2i(99, 99)).x) == 0 and int((room_by_id.get(0, {}) as Dictionary).get("cell", Vector2i(99, 99)).y) == 0, "%s start room not at cell (0,0)" % tag):
				passed += 1

			# Edges: adjacent cells, positive corridor gap, door positions on each room boundary.
			var adj: Dictionary = {}
			var degree: Dictionary = {}
			for i in room_count:
				adj[i] = []
				degree[i] = 0
			for e_v in edges:
				var e: Dictionary = e_v
				var a: int = int(e.get("a", -1))
				var b: int = int(e.get("b", -1))
				(adj[a] as Array).append(b)
				(adj[b] as Array).append(a)
				degree[a] = int(degree[a]) + 1
				degree[b] = int(degree[b]) + 1
				if a < 0 or b < 0 or a >= room_count or b >= room_count:
					failures.append("%s edge with invalid room ids %d-%d" % [tag, a, b])
					continue
				var ra: Dictionary = room_by_id[a]
				var rb: Dictionary = room_by_id[b]
				var ca: Vector2i = ra["cell"]
				var cb: Vector2i = rb["cell"]
				var dc := cb - ca
				var manhattan: int = absi(dc.x) + absi(dc.y)
				if _expect(failures, manhattan == 1, "%s edge %d-%d cells not adjacent" % [tag, a, b]):
					passed += 1
				var door_a: Vector3 = e.get("door_a", Vector3.ZERO)
				var door_b: Vector3 = e.get("door_b", Vector3.ZERO)
				var gap: float = Vector2(door_b.x - door_a.x, door_b.z - door_a.z).length()
				if _expect(failures, gap >= 3.9 and gap <= 8.1, "%s edge %d-%d corridor gap %.2f out of range" % [tag, a, b, gap]):
					passed += 1
				if _expect(failures, is_equal_approx(door_a.y, 0.0) and is_equal_approx(door_b.y, 0.0), "%s door y != 0" % tag):
					passed += 1
				# Door centers sit on the facing walls of both rooms.
				var ca3: Vector3 = ra["center"]
				var cb3: Vector3 = rb["center"]
				var sza: Vector2 = ra["size"]
				var szb: Vector2 = rb["size"]
				var on_a: bool = (is_equal_approx(absf(door_a.x - ca3.x), sza.x * 0.5) and is_equal_approx(door_a.z, ca3.z)) or (is_equal_approx(absf(door_a.z - ca3.z), sza.y * 0.5) and is_equal_approx(door_a.x, ca3.x))
				var on_b: bool = (is_equal_approx(absf(door_b.x - cb3.x), szb.x * 0.5) and is_equal_approx(door_b.z, cb3.z)) or (is_equal_approx(absf(door_b.z - cb3.z), szb.y * 0.5) and is_equal_approx(door_b.x, cb3.x))
				if _expect(failures, on_a and on_b, "%s edge %d-%d doors not centered on facing walls" % [tag, a, b]):
					passed += 1
			# Tree connectivity (BFS from start reaches all rooms).
			var dist := _bfs_from(room_count, adj, 0)
			var all_reached := true
			for i in room_count:
				if dist[i] < 0:
					all_reached = false
			if _expect(failures, all_reached, "%s room graph not connected" % tag):
				passed += 1

			# Room types + exit = farthest room from start.
			var console_rooms: Array = plan.get("console_rooms", [])
			if _expect(failures, console_rooms.size() == 2 and int(console_rooms[0]) != int(console_rooms[1]), "%s console rooms must be two distinct ids" % tag):
				passed += 1
			var exit_id: int = int(plan.get("exit_room", -1))
			var far_id := 0
			var far_d := -1
			for i in room_count:
				if dist[i] > far_d:
					far_d = dist[i]
					far_id = i
			if _expect(failures, exit_id == far_id and exit_id != 0, "%s exit %d is not farthest room %d (dist %d)" % [tag, exit_id, far_id, far_d]):
				passed += 1
			var c0: int = int(console_rooms[0]) if console_rooms.size() > 0 else -1
			var c1: int = int(console_rooms[1]) if console_rooms.size() > 1 else -1
			for i in room_count:
				var rtype: String = str((room_by_id[i] as Dictionary).get("type", ""))
				var want := "normal"
				if i == 0:
					want = "start"
				elif i == exit_id:
					want = "exit"
				elif i == c0:
					want = "console_a"
				elif i == c1:
					want = "console_b"
				if rtype != want:
					failures.append("%s room %d type '%s' != '%s'" % [tag, i, rtype, want])
					break
				passed += 1
			if _expect(failures, c0 != 0 and c1 != 0 and c0 != exit_id and c1 != exit_id and c0 > 0 and c1 > 0, "%s console rooms overlap start/exit" % tag):
				passed += 1
			# Room edge lists mirror the global edges.
			var mirror_ok := true
			for r_v in rooms:
				var r: Dictionary = r_v
				var rid: int = int(r["id"])
				var elist: Array = r.get("edges", [])
				if elist.size() != int(degree[rid]):
					mirror_ok = false
				for ee_v in elist:
					var ee: Dictionary = ee_v
					var to_id: int = int(ee.get("to", -1))
					if not (adj[rid] as Array).has(to_id):
						mirror_ok = false
					var dself: Vector3 = ee.get("door_self", Vector3.ZERO)
					var dother: Vector3 = ee.get("door_other", Vector3.ZERO)
					if Vector2(dself.x - dother.x, dself.z - dother.z).length() < 3.9:
						mirror_ok = false
			if _expect(failures, mirror_ok, "%s room.edges mirror mismatch" % tag):
				passed += 1
			# Start hall is a 14 x 14 room.
			var start_size: Vector2 = (room_by_id[0] as Dictionary).get("size", Vector2.ZERO)
			if _expect(failures, is_equal_approx(start_size.x, 14.0) and is_equal_approx(start_size.y, 14.0), "%s start room not 14x14" % tag):
				passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 3. Loot, caches, hiding spots, lights, props
# ---------------------------------------------------------------------------

static func test_loot_and_caches() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for seed_v in [1234, 4242, 7777]:
		for fl in range(1, 11):
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			var rooms: Array = plan["rooms"]
			var loot: Array = plan["loot"]
			var req: int = int(plan["power_cells_required"])
			var counts: Dictionary = {}
			var cell_rooms: Dictionary = {}
			var cell_count := 0
			for i in loot.size():
				var ld: Dictionary = loot[i]
				var iid: String = str(ld.get("item_id", ""))
				var cnt: int = int(ld.get("count", 0))
				var rid: int = int(ld.get("room", -1))
				counts[iid] = int(counts.get(iid, 0)) + 1
				if str(ld.get("name", "")) != "Item_%03d" % i:
					failures.append("%s loot[%d] name '%s' not sequential" % [tag, i, str(ld.get("name", ""))])
				if cnt < 1:
					failures.append("%s loot[%d] non-positive count" % [tag, i])
				if rid < 0 or rid >= rooms.size():
					failures.append("%s loot[%d] invalid room %d" % [tag, i, rid])
					continue
				var pos: Vector3 = ld.get("position", Vector3(9999, 0, 9999))
				var room: Dictionary = rooms[rid]
				var c: Vector3 = room["center"]
				var sz: Vector2 = room["size"]
				if absf(pos.x - c.x) > sz.x * 0.5 or absf(pos.z - c.z) > sz.y * 0.5:
					failures.append("%s loot[%d] %s outside room %d" % [tag, i, iid, rid])
				if iid == "power_cell":
					cell_count += 1
					if rid == 0:
						failures.append("%s power cell in start room" % tag)
					if cell_rooms.has(rid):
						failures.append("%s two power cells share room %d" % [tag, rid])
					cell_rooms[rid] = true
					if cnt != 1:
						failures.append("%s power cell count != 1" % tag)
				elif iid == "research_data":
					if cnt < 15 or cnt > 35:
						failures.append("%s research_data amount %d out of 15..35" % [tag, cnt])
				elif iid == "scrap":
					if cnt < 5 or cnt > 12:
						failures.append("%s scrap amount %d out of 5..12" % [tag, cnt])
				elif iid == "keycard" or iid == "stun_baton" or iid == "motion_sensor":
					if rid == 0:
						failures.append("%s %s should not sit in start room" % [tag, iid])
			if cell_count != req:
				failures.append("%s power cells %d != required %d" % [tag, cell_count, req])
			if counts.has("keycard") and (int(counts["keycard"]) < 1 or int(counts["keycard"]) > 2):
				failures.append("%s keycard count %d not in 1..2" % [tag, int(counts["keycard"])])
			if not counts.has("keycard"):
				failures.append("%s missing keycard" % tag)
			if not counts.has("stun_baton") or int(counts["stun_baton"]) < 1 or int(counts["stun_baton"]) > 2:
				failures.append("%s stun_baton count invalid" % tag)
			if not counts.has("motion_sensor") or int(counts["motion_sensor"]) < 1 or int(counts["motion_sensor"]) > 2:
				failures.append("%s motion_sensor count invalid" % tag)
			if int(counts.get("battery_pack", 0)) != 3 + _half_floor(fl):
				failures.append("%s battery_pack count %d != %d" % [tag, int(counts.get("battery_pack", 0)), 3 + _half_floor(fl)])
			if int(counts.get("research_data", 0)) < 4:
				failures.append("%s research_data stacks %d < 4" % [tag, int(counts.get("research_data", 0))])
			if int(counts.get("scrap", 0)) < 4:
				failures.append("%s scrap stacks %d < 4" % [tag, int(counts.get("scrap", 0))])
			if int(counts.get("walkie_talkie", 0)) != 1:
				failures.append("%s walkie_talkie count != 1" % tag)
			else:
				# The walkie must be in the start room.
				for ld_v in loot:
					var ld2: Dictionary = ld_v
					if str(ld2.get("item_id", "")) == "walkie_talkie" and int(ld2.get("room", -1)) != 0:
						failures.append("%s walkie_talkie not in start room" % tag)
			passed += 1

			# Caches.
			var caches: Array = plan["caches"]
			if caches.size() < 1 or caches.size() > 2:
				failures.append("%s cache count %d not 1..2" % [tag, caches.size()])
			var c0: int = int((plan["console_rooms"] as Array)[0])
			var c1: int = int((plan["console_rooms"] as Array)[1])
			var exit_id: int = int(plan["exit_room"])
			var cache_names: Dictionary = {}
			for ci in caches.size():
				var cd: Dictionary = caches[ci]
				var crid: int = int(cd.get("room", -1))
				if crid == 0 or crid == exit_id or crid == c0 or crid == c1:
					failures.append("%s cache in start/exit/console room %d" % [tag, crid])
				var contents: Array = cd.get("contents", [])
				if contents.is_empty():
					failures.append("%s cache %d has no contents" % [tag, ci])
				for it_v in contents:
					var it: Dictionary = it_v
					if str(it.get("item_id", "")) == "" or int(it.get("count", 0)) < 1:
						failures.append("%s cache %d malformed content" % [tag, ci])
				var cname: String = str(cd.get("name", ""))
				if cname == "" or cache_names.has(cname):
					failures.append("%s cache name missing/duplicate '%s'" % [tag, cname])
				cache_names[cname] = true
				var cpos: Vector3 = cd.get("position", Vector3.ZERO)
				var croom: Dictionary = rooms[crid]
				var cc: Vector3 = croom["center"]
				var csz: Vector2 = croom["size"]
				if absf(cpos.x - cc.x) > csz.x * 0.5 or absf(cpos.z - cc.z) > csz.y * 0.5:
					failures.append("%s cache %d outside its room" % [tag, ci])
				if Vector2(cpos.x - cc.x, cpos.z - cc.z).length() < 2.0:
					failures.append("%s cache %d too close to room center" % [tag, ci])

			# Hide spots, lights, props.
			var hide_spots: Array = plan["hide_spots"]
			if hide_spots.size() < rooms.size() * 2:
				failures.append("%s hide_spots %d < %d" % [tag, hide_spots.size(), rooms.size() * 2])
			for hs_v in hide_spots:
				if not (hs_v is Vector3):
					failures.append("%s hide spot not Vector3" % tag)
					break
			var lights: Array = plan["lights"]
			if lights.size() < rooms.size():
				failures.append("%s lights %d < rooms %d" % [tag, lights.size(), rooms.size()])
			var lit_rooms: Dictionary = {}
			for l_v in lights:
				var l: Dictionary = l_v
				var lroom: int = int(l.get("room", -1))
				lit_rooms[lroom] = true
				var lpos: Vector3 = l.get("pos", Vector3.ZERO)
				if lpos.y <= 2.0 or lpos.y >= 3.2:
					failures.append("%s light y %.2f out of range" % [tag, lpos.y])
				if not (l.get("color", null) is Color):
					failures.append("%s light color not Color" % tag)
				if float(l.get("energy", 0.0)) <= 0.0 or float(l.get("energy", 0.0)) > 2.0:
					failures.append("%s light energy %.2f out of range" % [tag, float(l.get("energy", 0.0))])
				if lpos.distance_to((rooms[lroom] as Dictionary)["center"]) > 8.5:
					failures.append("%s light too far from its room center" % tag)
			if lit_rooms.size() != rooms.size():
				failures.append("%s some rooms have no lights" % tag)
			var props: Array = plan["props"]
			for pi in props.size():
				var pd: Dictionary = props[pi]
				var prid: int = int(pd.get("room", -1))
				var ppos: Vector3 = pd.get("pos", Vector3.ZERO)
				var psize: Vector3 = pd.get("size", Vector3.ZERO)
				if prid < 0 or prid >= rooms.size():
					failures.append("%s prop %d invalid room" % [tag, pi])
					continue
				var proom: Dictionary = rooms[prid]
				var pc: Vector3 = proom["center"]
				var psz: Vector2 = proom["size"]
				if not is_equal_approx(ppos.y, psize.y * 0.5):
					failures.append("%s prop %d rests below/above floor" % [tag, pi])
				if absf(ppos.x - pc.x) + psize.x * 0.5 > psz.x * 0.5 - 0.1 + 0.0001 or absf(ppos.z - pc.z) + psize.z * 0.5 > psz.y * 0.5 - 0.1 + 0.0001:
					failures.append("%s prop %d sticks outside room %d" % [tag, pi, prid])
				for pe_v in (proom["edges"] as Array):
					var door: Vector3 = (pe_v as Dictionary)["door_self"]
					if absf(ppos.x - door.x) < 1.6 + psize.x * 0.5 and absf(ppos.z - door.z) < 1.6 + psize.z * 0.5:
						failures.append("%s prop %d blocks doorway of room %d" % [tag, pi, prid])
			passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 4. Enemies & traps
# ---------------------------------------------------------------------------

static func test_enemies_and_traps() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for seed_v in [1234, 4242, 7777]:
		for fl in range(1, 11):
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			var rooms: Array = plan["rooms"]
			var enemies: Array = plan["enemies"]
			var want_enemies := _expected_enemies(fl)
			if enemies.size() != want_enemies:
				failures.append("%s enemy count %d != %d" % [tag, enemies.size(), want_enemies])
			var kinds: Dictionary = {}
			var enemy_names: Dictionary = {}
			for i in enemies.size():
				var ed: Dictionary = enemies[i]
				var kind: String = str(ed.get("kind", ""))
				kinds[kind] = int(kinds.get(kind, 0)) + 1
				if not (kind == "mimic" or kind == "listener" or kind == "lurker"):
					failures.append("%s enemy %d bad kind '%s'" % [tag, i, kind])
				var nm: String = str(ed.get("name", ""))
				if nm != "Enemy_%03d" % i or enemy_names.has(nm):
					failures.append("%s enemy %d bad name '%s'" % [tag, i, nm])
				enemy_names[nm] = true
				var rid: int = int(ed.get("room", -1))
				if rid <= 0 or rid >= rooms.size():
					failures.append("%s enemy %d in start/invalid room %d" % [tag, i, rid])
					continue
				var pos: Vector3 = ed.get("position", Vector3.ZERO)
				var rc: Vector3 = (rooms[rid] as Dictionary)["center"]
				var rsz: Vector2 = (rooms[rid] as Dictionary)["size"]
				if absf(pos.x - rc.x) > rsz.x * 0.5 - 2.0 or absf(pos.z - rc.z) > rsz.y * 0.5 - 2.0:
					failures.append("%s enemy %d too close to wall of room %d" % [tag, i, rid])
				if Vector2(pos.x - rc.x, pos.z - rc.z).length() < 1.8:
					failures.append("%s enemy %d spawned on room center" % [tag, i])
			for needed in ["mimic", "listener", "lurker"]:
				if int(kinds.get(needed, 0)) < 1:
					failures.append("%s missing enemy kind %s" % [tag, needed])
			passed += 1

			# Traps.
			var traps: Array = plan["traps"]
			var tcount: Dictionary = {"blast_door": 0, "tripwire": 0, "vent": 0}
			var trap_names: Dictionary = {}
			var c0: int = int((plan["console_rooms"] as Array)[0])
			var c1: int = int((plan["console_rooms"] as Array)[1])
			var exit_id: int = int(plan["exit_room"])
			var degrees: Dictionary = {}
			for e_v in (plan["edges"] as Array):
				var e: Dictionary = e_v
				degrees[int(e["a"])] = int(degrees.get(int(e["a"]), 0)) + 1
				degrees[int(e["b"])] = int(degrees.get(int(e["b"]), 0)) + 1
			for ti in traps.size():
				var td: Dictionary = traps[ti]
				var tkind: String = str(td.get("kind", ""))
				tcount[tkind] = int(tcount.get(tkind, 0)) + 1
				var tname: String = str(td.get("name", ""))
				if tname == "" or trap_names.has(tname):
					failures.append("%s trap %d bad/duplicate name '%s'" % [tag, ti, tname])
				trap_names[tname] = true
				var cfg: Dictionary = td.get("config", {})
				var trid: int = int(td.get("room", -1))
				if trid < 0 or trid >= rooms.size():
					failures.append("%s trap %d invalid room" % [tag, ti])
				if tkind == "blast_door":
					for key in ["room_id", "room_center", "door_center", "outside_dir", "corridor_axis", "width"]:
						if not cfg.has(key):
							failures.append("%s blast door config missing '%s'" % [tag, key])
					var brid: int = int(cfg.get("room_id", -1))
					if brid != trid:
						failures.append("%s blast door room_id mismatch" % tag)
					if brid == 0 or brid == exit_id or brid == c0 or brid == c1:
						failures.append("%s blast door on start/exit/console room %d" % [tag, brid])
					if int(degrees.get(brid, 0)) != 1:
						failures.append("%s blast door room %d is not a leaf (degree %d)" % [tag, brid, int(degrees.get(brid, 0))])
					if float(cfg.get("width", 0.0)) != 3.0:
						failures.append("%s blast door width != 3.0" % tag)
					var odir: Vector3 = cfg.get("outside_dir", Vector3.ZERO)
					if not is_equal_approx(odir.length(), 1.0):
						failures.append("%s blast door outside_dir not normalized" % tag)
					var dcenter: Vector3 = cfg.get("door_center", Vector3.ZERO)
					if dcenter.distance_to((rooms[brid] as Dictionary)["center"]) < 4.5:
						failures.append("%s blast door center not on room wall" % tag)
				elif tkind == "tripwire":
					for key2 in ["a", "b", "damage"]:
						if not cfg.has(key2):
							failures.append("%s tripwire config missing '%s'" % [tag, key2])
					var a: Vector3 = cfg.get("a", Vector3.ZERO)
					var b: Vector3 = cfg.get("b", Vector3.ZERO)
					if not is_equal_approx(a.y, 1.0) or not is_equal_approx(b.y, 1.0):
						failures.append("%s tripwire beam not at y=1.0" % tag)
					var span: float = Vector2(b.x - a.x, b.z - a.z).length()
					if span < 2.2 or span > 3.05:
						failures.append("%s tripwire span %.2f outside corridor width" % [tag, span])
					if int(cfg.get("damage", 0)) != 25 + 3 * fl:
						failures.append("%s tripwire damage %d != %d" % [tag, int(cfg.get("damage", 0)), 25 + 3 * fl])
					# The beam must lie inside a corridor (near an edge's door-to-door segment).
					var near_edge := false
					for e2_v in (plan["edges"] as Array):
						var e2: Dictionary = e2_v
						var da: Vector3 = e2["door_a"]
						var db: Vector3 = e2["door_b"]
						var mid := Vector3((a.x + b.x) * 0.5, 0.0, (a.z + b.z) * 0.5)
						if _dist_point_segment_xz(mid, da, db) < 0.02:
							near_edge = true
							break
					if not near_edge:
						failures.append("%s tripwire not placed in a corridor doorway" % tag)
				elif tkind == "vent":
					for key3 in ["position", "radius", "duration"]:
						if not cfg.has(key3):
							failures.append("%s vent config missing '%s'" % [tag, key3])
					if trid == 0:
						failures.append("%s vent placed in start room" % tag)
					if float(cfg.get("radius", 0.0)) != 2.0 or float(cfg.get("duration", 0.0)) != 8.0:
						failures.append("%s vent radius/duration mismatch" % tag)
					var vpos: Vector3 = cfg.get("position", Vector3.ZERO)
					var vc: Vector3 = (rooms[trid] as Dictionary)["center"]
					var vsz: Vector2 = (rooms[trid] as Dictionary)["size"]
					if absf(vpos.x - vc.x) > vsz.x * 0.5 or absf(vpos.z - vc.z) > vsz.y * 0.5:
						failures.append("%s vent outside its room" % tag)
				else:
					failures.append("%s unknown trap kind '%s'" % [tag, tkind])
			if int(tcount["blast_door"]) != _expected_blast(fl):
				failures.append("%s blast doors %d != %d" % [tag, int(tcount["blast_door"]), _expected_blast(fl)])
			if int(tcount["tripwire"]) != _expected_tripwires(fl):
				failures.append("%s tripwires %d != %d" % [tag, int(tcount["tripwire"]), _expected_tripwires(fl)])
			if int(tcount["vent"]) != _expected_tripwires(fl):
				failures.append("%s vents %d != %d" % [tag, int(tcount["vent"]), _expected_tripwires(fl)])
			passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 5. Path / room query API
# ---------------------------------------------------------------------------

static func test_paths_and_rooms() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for fl in [1, 3, 5, 10]:
		for seed_v in [1234, 4242]:
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			var rooms: Array = plan["rooms"]
			# Every room center resolves back to its own room.
			for i in rooms.size():
				var rc: Vector3 = (rooms[i] as Dictionary)["center"]
				var found: int = FacilityGenerator.find_room_index_for_position(plan, rc + Vector3(1.5, 0, -1.5))
				if found != i:
					failures.append("%s room lookup for room %d returned %d" % [tag, i, found])
				var p_self: PackedVector3Array = FacilityGenerator.compute_path(plan, rc, rc + Vector3(2.0, 0, 1.0))
				if p_self.size() != 2:
					failures.append("%s same-room path should be direct (size %d)" % [tag, p_self.size()])
				elif p_self[0].distance_to(Vector3(rc.x, 0, rc.z)) > 0.001 or p_self[1].distance_to(Vector3(rc.x + 2.0, 0, rc.z + 1.0)) > 0.001:
					failures.append("%s same-room path endpoints wrong" % tag)
			# Pairwise paths start/end correctly and only use finite waypoints.
			for a_i in rooms.size():
				for b_i in rooms.size():
					if a_i == b_i:
						continue
					var ca: Vector3 = (rooms[a_i] as Dictionary)["center"]
					var cb: Vector3 = (rooms[b_i] as Dictionary)["center"]
					var from := ca + Vector3(1.2, 0.7, -0.8)
					var to := cb + Vector3(-0.9, 0.3, 1.1)
					var path: PackedVector3Array = FacilityGenerator.compute_path(plan, from, to)
					if path.size() < 3:
						failures.append("%s path %d->%d too short (%d)" % [tag, a_i, b_i, path.size()])
						continue
					if path[0].distance_to(Vector3(from.x, 0.0, from.z)) > 0.001:
						failures.append("%s path %d->%d wrong start" % [tag, a_i, b_i])
					if path[path.size() - 1].distance_to(Vector3(to.x, 0.0, to.z)) > 0.001:
						failures.append("%s path %d->%d wrong end" % [tag, a_i, b_i])
					for w_v in path:
						var w: Vector3 = w_v
						if not (is_finite(w.x) and is_finite(w.y) and is_finite(w.z)) or not is_equal_approx(w.y, 0.0):
							failures.append("%s path %d->%d has non-finite or elevated waypoint" % [tag, a_i, b_i])
							break
					for k in range(0, path.size() - 1):
						if path[k].distance_to(path[k + 1]) < 0.04:
							failures.append("%s path %d->%d has duplicate consecutive waypoints" % [tag, a_i, b_i])
							break
			# Farthest room reachable from start through door midpoints.
			var start_c: Vector3 = (rooms[0] as Dictionary)["center"]
			var exit_c: Vector3 = (rooms[int(plan["exit_room"])] as Dictionary)["center"]
			var main_path: PackedVector3Array = FacilityGenerator.compute_path(plan, start_c, exit_c)
			if main_path.size() < 4:
				failures.append("%s start->exit path too short (%d)" % [tag, main_path.size()])
			# Outside every room → nearest room center fallback.
			for i in rooms.size():
				var probe: Vector3 = (rooms[i] as Dictionary)["center"] + Vector3(400.0, 0, 0)
				var idx: int = FacilityGenerator.find_room_index_for_position(plan, probe)
				if idx < 0 or idx >= rooms.size():
					failures.append("%s fallback lookup invalid" % tag)
					break
				var probe_c: Vector3 = (rooms[idx] as Dictionary)["center"]
				var nearest_d := INF
				for j in rooms.size():
					var d: float = Vector2((rooms[j] as Dictionary)["center"].x - probe.x, (rooms[j] as Dictionary)["center"].z - probe.z).length()
					if d < nearest_d:
						nearest_d = d
				var chosen_d: float = Vector2(probe_c.x - probe.x, probe_c.z - probe.z).length()
				if chosen_d > nearest_d + 0.001:
					failures.append("%s fallback did not pick nearest room" % tag)
					break
			passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 6. Geometry builder (headless safe: nodes are created, inspected and freed)
# ---------------------------------------------------------------------------

static func test_geometry_builder() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for fl in [1, 3, 10]:
		var plan: Dictionary = gen.generate(4242, fl)
		var tag := "floor=%d" % fl
		var parent := Node3D.new()
		var geo: Dictionary = gen.build_geometry(parent, plan)
		var spawn_v: Variant = geo.get("spawn_points", null)
		var world_v: Variant = geo.get("world_root", null)
		if _expect(failures, spawn_v is Array, "%s spawn_points missing" % tag):
			passed += 1
		if _expect(failures, world_v is Node3D, "%s world_root missing" % tag):
			passed += 1
		var spawn_pts: Array = spawn_v if spawn_v is Array else []
		if _expect(failures, spawn_pts.size() >= 8, "%s spawn_points %d < 8" % [tag, spawn_pts.size()]):
			passed += 1
		var start_center: Vector3 = ((plan["rooms"] as Array)[0] as Dictionary)["center"]
		var facing_ok := true
		for sp_v in spawn_pts:
			if not (sp_v is Transform3D):
				facing_ok = false
				continue
			var xf: Transform3D = sp_v
			var p: Vector3 = xf.origin
			if absf(p.x - start_center.x) > 2.6 or absf(p.z - start_center.z) > 1.3 or p.y < 0.0 or p.y > 0.4:
				facing_ok = false
			var to_center := Vector3(start_center.x - p.x, 0.0, start_center.z - p.z)
			if to_center.length_squared() < 0.05:
				continue
			var fwd: Vector3 = -xf.basis.z
			fwd.y = 0.0
			if fwd.normalized().dot(to_center.normalized()) < 0.8:
				facing_ok = false
		if _expect(failures, facing_ok, "%s spawn points not a 4x2 grid facing the start-room center" % tag):
			passed += 1
		var world: Node3D = world_v as Node3D if world_v is Node3D else null
		if world != null:
			if _expect(failures, world.get_parent() == parent and world.name == "World", "%s world_root not parented/named" % tag):
				passed += 1
		# Walk the tree: count colliders / meshes / lights / CSG.
		var stack: Array = [parent]
		var total_nodes := 0
		var static_bodies := 0
		var bad_layers := 0
		var meshes := 0
		var shapes := 0
		var lights := 0
		var csg_nodes := 0
		var world_env := 0
		while not stack.is_empty():
			var n_v: Variant = stack.pop_back()
			if not (n_v is Node):
				continue
			var n: Node = n_v
			total_nodes += 1
			if n is StaticBody3D:
				static_bodies += 1
				var sb := n as StaticBody3D
				if sb.collision_layer != GameConfig.COLLISION_WORLD or sb.collision_mask != 0:
					bad_layers += 1
			elif n is MeshInstance3D:
				meshes += 1
				var mi := n as MeshInstance3D
				if mi.mesh == null or mi.material_override == null:
					failures.append("%s mesh instance without mesh/material (%s)" % [tag, str(mi.name)])
			elif n is CollisionShape3D:
				shapes += 1
				if (n as CollisionShape3D).shape == null:
					failures.append("%s collision shape without resource (%s)" % [tag, str(n.name)])
			elif n is OmniLight3D:
				lights += 1
			elif n is WorldEnvironment:
				world_env += 1
			if str(n.get_class()).begins_with("CSG"):
				csg_nodes += 1
			for c in n.get_children():
				stack.append(c)
		if _expect(failures, bad_layers == 0, "%s static bodies with wrong layer/mask: %d" % [tag, bad_layers]):
			passed += 1
		if _expect(failures, static_bodies >= 60 and shapes == static_bodies, "%s colliders %d / shapes %d" % [tag, static_bodies, shapes]):
			passed += 1
		if _expect(failures, meshes > static_bodies, "%s expected decorative meshes beyond colliders" % tag):
			passed += 1
		if _expect(failures, lights >= (plan["rooms"] as Array).size(), "%s lights %d < rooms" % [tag, lights]):
			passed += 1
		if _expect(failures, world_env == 1, "%s expected exactly one WorldEnvironment" % tag):
			passed += 1
		if _expect(failures, csg_nodes == 0, "%s CSG nodes are forbidden" % tag):
			passed += 1
		if _expect(failures, total_nodes < 6000, "%s geometry too heavy (%d nodes)" % [tag, total_nodes]):
			passed += 1
		# Room floor colliders exist at every room center with top surface at y=0.
		var floor_ok := true
		for r_v in (plan["rooms"] as Array):
			var rc: Vector3 = (r_v as Dictionary)["center"]
			var found_floor := false
			for c_v in world.get_children() if world != null else []:
				var cat: Node = c_v
				if cat.name != "Structure":
					continue
				for b_v in cat.get_children():
					if not (b_v is StaticBody3D):
						continue
					var b := b_v as StaticBody3D
					if absf(b.position.x - rc.x) < 0.2 and absf(b.position.z - rc.z) < 0.2 and b.position.y < 0.0:
						found_floor = true
						break
			if not found_floor:
				floor_ok = false
				break
		if _expect(failures, floor_ok, "%s missing room floor collider" % tag):
			passed += 1
		parent.free()
		passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

static func _bfs_from(room_count: int, adj: Dictionary, start_id: int) -> Array[int]:
	var dist: Array[int] = []
	dist.resize(room_count)
	dist.fill(-1)
	var queue: Array[int] = [start_id]
	dist[start_id] = 0
	var head := 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		for nb_v in (adj[cur] as Array):
			var nb: int = int(nb_v)
			if dist[nb] == -1:
				dist[nb] = dist[cur] + 1
				queue.append(nb)
	return dist


static func _dist_point_segment_xz(p: Vector3, a: Vector3, b: Vector3) -> float:
	var pa := Vector2(p.x - a.x, p.z - a.z)
	var ba := Vector2(b.x - a.x, b.z - a.z)
	var denom: float = ba.length_squared()
	if denom < 0.000001:
		return pa.length()
	var t: float = clampf(pa.dot(ba) / denom, 0.0, 1.0)
	var proj := Vector2(a.x, a.z) + ba * t
	return Vector2(p.x, p.z).distance_to(proj)
