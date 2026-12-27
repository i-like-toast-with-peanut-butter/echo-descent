extends RefCounted
## Level domain tests (LevelAndHubAgent): Derelict-Bunker FacilityGenerator determinism, scaling,
## compact standard rooms, double-height hero rooms + archetypes, narrow corridors, loot / enemy /
## trap placement invariants, path API (hero keep-out detours) and the runtime geometry builder.
##
## Pure static helpers — no scene tree / autoloads required. Usage from a runner:
##   var result: Dictionary = load("res://tests/test_level.gd").run_all()
##   # result = {passed:int, failed:int, failures:Array[String]}
## Every `test_*` function returns the same dictionary shape.

const SEEDS: Array[int] = [1, 42, 1234, 4242, 7777, 987654321]
const REQUIRED_PLAN_KEYS: Array[String] = [
	"seed", "floor", "rooms", "edges", "room_count", "power_cells_required", "start_room",
	"exit_room", "console_rooms", "hero_rooms", "loot", "enemies", "traps", "caches",
	"hide_spots", "lights", "props",
]
const HERO_KINDS: Array[String] = ["reactor_hall", "specimen_chamber", "collapsed_storage", "control_archive", "lift_bay"]
const GRID := FacilityGenerator.GRID_SPACING
const STD_H := FacilityGenerator.STD_HEIGHT
const DOOR_W := FacilityGenerator.DOOR_WIDTH
const CORR_W := FacilityGenerator.CORRIDOR_WIDTH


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
		test_hero_rooms(),
		test_loot_and_caches(),
		test_lights(),
		test_enemies_and_traps(),
		test_paths_and_rooms(),
		test_hero_detour_side(),
		test_hide_spots_and_robustness(),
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
	return ["test_determinism", "test_floor_scaling", "test_hero_rooms", "test_loot_and_caches", "test_lights", "test_enemies_and_traps", "test_paths_and_rooms", "test_hero_detour_side", "test_hide_spots_and_robustness", "test_geometry_builder"]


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


static func _expected_heroes(floor_num: int) -> int:
	return clampi(2 + (1 if floor_num >= 3 else 0) + (1 if floor_num >= 6 else 0), 2, 4)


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
	var fresh := FacilityGenerator.new()
	var reused: Dictionary = gen.generate(4242, 3)
	var fresh_plan: Dictionary = fresh.generate(4242, 3)
	if _expect(failures, JSON.stringify(reused) == JSON.stringify(fresh_plan), "fresh vs reused generator mismatch"):
		passed += 1
	if _expect(failures, JSON.stringify(gen.generate(4242, 3)) != JSON.stringify(gen.generate(4243, 3)), "different seed produced identical plan"):
		passed += 1
	if _expect(failures, JSON.stringify(gen.generate(4242, 3)) != JSON.stringify(gen.generate(4242, 4)), "different floor produced identical plan"):
		passed += 1
	var zero_plan: Dictionary = gen.generate(0, 1)
	if _expect(failures, int(zero_plan.get("room_count", 0)) == 8, "seed 0 floor 1 room count"):
		passed += 1
	var neg_a: Dictionary = gen.generate(-55, 2)
	var neg_b: Dictionary = gen.generate(-55, 2)
	if _expect(failures, JSON.stringify(neg_a) == JSON.stringify(neg_b), "negative seed determinism"):
		passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 2. Scaling, room graph, dimensions, special rooms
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
				if _expect(failures, is_equal_approx(center.x, float(cell.x) * GRID) and is_equal_approx(center.z, float(cell.y) * GRID), "%s cell/center mismatch (grid %.0f) room %d" % [tag, GRID, rid]):
					passed += 1
				var sz: Vector2 = r.get("size", Vector2.ZERO)
				var h: float = float(r.get("height", 0.0))
				var is_hero: bool = bool(r.get("is_hero", false))
				var rtype: String = str(r.get("type", ""))
				if rid == 0:
					if _expect(failures, is_equal_approx(sz.x, FacilityGenerator.START_SIZE) and is_equal_approx(sz.y, FacilityGenerator.START_SIZE), "%s start room not %s m" % [tag, str(FacilityGenerator.START_SIZE)]):
						passed += 1
					if _expect(failures, h >= 2.8 and h <= 3.0 and not is_hero, "%s start room height/hero flag (h=%.2f hero=%s)" % [tag, h, str(is_hero)]):
						passed += 1
					if _expect(failures, rtype == "start", "%s start type" % tag):
						passed += 1
				elif is_hero:
					var ok_hero: bool = sz.x >= 14.0 and sz.x <= 18.0 and sz.y >= 14.0 and sz.y <= 18.0
					ok_hero = ok_hero and is_equal_approx(fmod(sz.x, 2.0), 0.0) and is_equal_approx(fmod(sz.y, 2.0), 0.0)
					ok_hero = ok_hero and h >= 5.0 and h <= 6.5
					if _expect(failures, ok_hero, "%s hero room %d footprint/height %s h=%.2f" % [tag, rid, str(sz), h]):
						passed += 1
				else:
					var ok_std: bool = sz.x >= 8.0 and sz.x <= 12.0 and sz.y >= 8.0 and sz.y <= 12.0
					ok_std = ok_std and is_equal_approx(fmod(sz.x, 2.0), 0.0) and is_equal_approx(fmod(sz.y, 2.0), 0.0)
					ok_std = ok_std and h >= 2.8 and h <= 3.0
					if _expect(failures, ok_std, "%s standard room %d footprint/height %s h=%.2f" % [tag, rid, str(sz), h]):
						passed += 1
			var start_cell: Vector2i = (room_by_id[0] as Dictionary).get("cell", Vector2i(99, 99))
			if _expect(failures, start_cell.x == 0 and start_cell.y == 0, "%s start room not at cell (0,0)" % tag):
				passed += 1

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
				# 23 m spacing, half extents 4-9 -> corridor runs 5..15 m between facing room walls.
				if _expect(failures, gap >= 4.99 and gap <= 15.01, "%s edge %d-%d corridor gap %.2f out of range 5..15" % [tag, a, b, gap]):
					passed += 1
				if _expect(failures, is_equal_approx(door_a.y, 0.0) and is_equal_approx(door_b.y, 0.0), "%s door y != 0" % tag):
					passed += 1
				var ca3: Vector3 = ra["center"]
				var cb3: Vector3 = rb["center"]
				var sza: Vector2 = ra["size"]
				var szb: Vector2 = rb["size"]
				var on_a: bool = (is_equal_approx(absf(door_a.x - ca3.x), sza.x * 0.5) and is_equal_approx(door_a.z, ca3.z)) or (is_equal_approx(absf(door_a.z - ca3.z), sza.y * 0.5) and is_equal_approx(door_a.x, ca3.x))
				var on_b: bool = (is_equal_approx(absf(door_b.x - cb3.x), szb.x * 0.5) and is_equal_approx(door_b.z, cb3.z)) or (is_equal_approx(absf(door_b.z - cb3.z), szb.y * 0.5) and is_equal_approx(door_b.x, cb3.x))
				if _expect(failures, on_a and on_b, "%s edge %d-%d doors not centered on facing walls" % [tag, a, b]):
					passed += 1
				# Corridor must actually be long enough for its 2.3 m width / 0.3 m walls.
				if _expect(failures, gap - FacilityGenerator.WALL_T >= 3.5, "%s corridor too short (%.2f)" % [tag, gap - FacilityGenerator.WALL_T]):
					passed += 1
			var dist := _bfs_from(room_count, adj, 0)
			var all_reached := true
			for i in room_count:
				if dist[i] < 0:
					all_reached = false
			if _expect(failures, all_reached, "%s room graph not connected" % tag):
				passed += 1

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
				var rtype2: String = str((room_by_id[i] as Dictionary).get("type", ""))
				var want := "normal"
				if i == 0:
					want = "start"
				elif i == exit_id:
					want = "exit"
				elif i == c0:
					want = "console_a"
				elif i == c1:
					want = "console_b"
				if rtype2 != want:
					failures.append("%s room %d type '%s' != '%s'" % [tag, i, rtype2, want])
					break
				passed += 1
			if _expect(failures, c0 != 0 and c1 != 0 and c0 != exit_id and c1 != exit_id and c0 > 0 and c1 > 0, "%s console rooms overlap start/exit" % tag):
				passed += 1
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
					if Vector2(dself.x - dother.x, dself.z - dother.z).length() < 4.99:
						mirror_ok = false
			if _expect(failures, mirror_ok, "%s room.edges mirror mismatch" % tag):
				passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 3. Hero rooms & archetypes
# ---------------------------------------------------------------------------

static func test_hero_rooms() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for seed_v in [1234, 4242, 7777]:
		for fl in [1, 2, 3, 4, 5, 6, 8, 10, 15]:
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			var rooms: Array = plan["rooms"]
			var hero_list: Array = plan.get("hero_rooms", [])
			var expect_heroes := _expected_heroes(fl)
			if _expect(failures, hero_list.size() == expect_heroes and int(plan.get("hero_count", -1)) == expect_heroes, "%s hero count %d != %d" % [tag, hero_list.size(), expect_heroes]):
				passed += 1
			if _expect(failures, expect_heroes >= 2 and expect_heroes <= 4, "%s hero count outside 2..4" % tag):
				passed += 1
			var arches: Array = []
			var hero_room_ids: Array = []
			for r_v in rooms:
				var r: Dictionary = r_v
				var rid: int = int(r["id"])
				var is_hero: bool = bool(r.get("is_hero", false))
				var arch: String = str(r.get("hero_archetype", ""))
				if is_hero:
					hero_room_ids.append(rid)
					if _expect(failures, HERO_KINDS.has(arch), "%s hero room %d has unknown archetype '%s'" % [tag, rid, arch]):
						passed += 1
					if _expect(failures, not arches.has(arch), "%s duplicate hero archetype '%s'" % [tag, arch]):
						passed += 1
					arches.append(arch)
				else:
					if _expect(failures, arch == "", "%s non-hero room %d has archetype '%s'" % [tag, rid, arch]):
						passed += 1
			if _expect(failures, hero_room_ids == hero_list, "%s hero_rooms list does not match is_hero rooms" % tag):
				passed += 1
			var exit_id: int = int(plan["exit_room"])
			var exit_room: Dictionary = rooms[exit_id]
			if _expect(failures, bool(exit_room.get("is_hero", false)) and str(exit_room.get("hero_archetype", "")) == "lift_bay", "%s exit room must be a lift_bay hero room" % tag):
				passed += 1
			if _expect(failures, not bool((rooms[0] as Dictionary).get("is_hero", false)), "%s start room must stay a compact room" % tag):
				passed += 1
			var cons: Array = plan["console_rooms"]
			if expect_heroes >= 3:
				var ca_room: Dictionary = rooms[int(cons[0])]
				if _expect(failures, bool(ca_room.get("is_hero", false)) and str(ca_room.get("hero_archetype", "")) == "control_archive", "%s floor >= 3 must place Console A in a control_archive hero room" % tag):
					passed += 1
			# Keep-out radius consistency: the set-piece archetypes block the centre; bay/archive don't.
			for r_v in rooms:
				var r: Dictionary = r_v
				var arch2: String = str(r.get("hero_archetype", ""))
				var keep: float = float(r.get("keep_out_radius", 0.0))
				if not bool(r.get("is_hero", false)):
					if _expect(failures, is_equal_approx(keep, 0.0), "%s standard room has keep-out radius" % tag):
						passed += 1
				elif arch2 == "reactor_hall" or arch2 == "specimen_chamber" or arch2 == "collapsed_storage":
					if _expect(failures, keep >= 2.4 and keep <= 4.0, "%s %s keep_out_radius %.2f out of range" % [tag, arch2, keep]):
						passed += 1
				else:
					if _expect(failures, is_equal_approx(keep, 0.0), "%s %s should not block the room centre" % [tag, arch2]):
						passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 4. Loot, caches, hiding spots, props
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
				var is_hero: bool = bool(room.get("is_hero", false))
				var edge_margin := 1.25 if not is_hero else 2.2
				if absf(pos.x - c.x) > sz.x * 0.5 - edge_margin or absf(pos.z - c.z) > sz.y * 0.5 - edge_margin:
					failures.append("%s loot[%d] %s too close to a wall / outside room %d" % [tag, i, iid, rid])
				var min_center: float = 1.4 if not is_hero else 4.0
				if Vector2(pos.x - c.x, pos.z - c.z).length() < min_center:
					failures.append("%s loot[%d] %s inside the room-centre keep-out zone of room %d" % [tag, i, iid, rid])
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
			if not counts.has("keycard") or int(counts["keycard"]) < 1 or int(counts["keycard"]) > 2:
				failures.append("%s keycard count invalid" % tag)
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
				for ld_v in loot:
					var ld2: Dictionary = ld_v
					if str(ld2.get("item_id", "")) == "walkie_talkie" and int(ld2.get("room", -1)) != 0:
						failures.append("%s walkie_talkie not in start room" % tag)
			passed += 1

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
				if absf(cpos.x - cc.x) > csz.x * 0.5 - 1.2 or absf(cpos.z - cc.z) > csz.y * 0.5 - 1.2:
					failures.append("%s cache %d too close to wall / outside its room" % [tag, ci])
				var min_cc: float = 1.5 if not bool(croom.get("is_hero", false)) else 4.6
				if Vector2(cpos.x - cc.x, cpos.z - cc.z).length() < min_cc:
					failures.append("%s cache %d inside the centre keep-out zone" % [tag, ci])

			var hide_spots: Array = plan["hide_spots"]
			if hide_spots.size() < rooms.size() * 2:
				failures.append("%s hide_spots %d < %d" % [tag, hide_spots.size(), rooms.size() * 2])
			for hs_v in hide_spots:
				if not (hs_v is Vector3):
					failures.append("%s hide spot not Vector3" % tag)
					break
				var hs: Vector3 = hs_v
				var hs_ok := false
				for r_v in rooms:
					var r: Dictionary = r_v
					var hc: Vector3 = r["center"]
					var hsz: Vector2 = r["size"]
					if absf(hs.x - hc.x) <= hsz.x * 0.5 + 0.2 and absf(hs.z - hc.z) <= hsz.y * 0.5 + 0.2:
						hs_ok = true
						break
				if not hs_ok:
					failures.append("%s hide spot %s outside every room" % [tag, str(hs)])
					break
			# Props: standard rooms only, wall-hugging, never blocking 2.0 m doorways or the centre.
			var props: Array = plan["props"]
			if props.size() < 1:
				failures.append("%s no props placed" % tag)
			for pi in props.size():
				var pd: Dictionary = props[pi]
				var prid: int = int(pd.get("room", -1))
				var ppos: Vector3 = pd.get("pos", Vector3.ZERO)
				var psize: Vector3 = pd.get("size", Vector3.ZERO)
				if prid < 0 or prid >= rooms.size():
					failures.append("%s prop %d invalid room" % [tag, pi])
					continue
				var proom: Dictionary = rooms[prid]
				if bool(proom.get("is_hero", false)):
					failures.append("%s prop %d placed in hero room %d (hero rooms are dressed by archetype)" % [tag, pi, prid])
				var pc: Vector3 = proom["center"]
				var psz: Vector2 = proom["size"]
				if not is_equal_approx(ppos.y, psize.y * 0.5):
					failures.append("%s prop %d rests below/above floor" % [tag, pi])
				if absf(ppos.x - pc.x) + psize.x * 0.5 > psz.x * 0.5 - 0.1 + 0.0001 or absf(ppos.z - pc.z) + psize.z * 0.5 > psz.y * 0.5 - 0.1 + 0.0001:
					failures.append("%s prop %d sticks outside room %d" % [tag, pi, prid])
				for pe_v in (proom["edges"] as Array):
					var door: Vector3 = (pe_v as Dictionary)["door_self"]
					var dkeep: float = DOOR_W * 0.5 + 0.3
					if absf(ppos.x - door.x) < dkeep + psize.x * 0.5 and absf(ppos.z - door.z) < dkeep + psize.z * 0.5:
						failures.append("%s prop %d blocks doorway of room %d" % [tag, pi, prid])
			passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 5. Lighting plan (sparse, dim, hero shafts)
# ---------------------------------------------------------------------------

static func test_lights() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for seed_v in [1234, 4242, 7777]:
		for fl in [1, 2, 3, 5, 6, 10]:
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			var rooms: Array = plan["rooms"]
			var lights: Array = plan["lights"]
			var room_by_id: Dictionary = {}
			for r_v in rooms:
				var r: Dictionary = r_v
				room_by_id[int(r["id"])] = r
			var per_room: Dictionary = {}
			var pools_per_room: Dictionary = {}
			for l_v in lights:
				var l: Dictionary = l_v
				for key in ["pos", "color", "energy", "room", "kind", "range", "spot"]:
					if not l.has(key):
						failures.append("%s light missing key '%s'" % [tag, key])
				var rid: int = int(l.get("room", -1))
				if rid < 0 or not room_by_id.has(rid):
					failures.append("%s light references invalid room %d" % [tag, rid])
					continue
				var room: Dictionary = room_by_id[rid]
				var pos: Vector3 = l["pos"]
				var energy: float = float(l["energy"])
				var kind: String = str(l["kind"])
				var is_spot: bool = bool(l["spot"])
				var lrange: float = float(l["range"])
				var rh: float = float(room["height"])
				var is_hero: bool = bool(room.get("is_hero", false))
				per_room[rid] = int(per_room.get(rid, 0)) + 1
				if not (l.get("color", null) is Color):
					failures.append("%s light colour is not Color" % tag)
				if pos.y <= 0.2 or pos.y >= rh - 0.05:
					failures.append("%s light y %.2f outside room height %.1f" % [tag, pos.y, rh])
				# Sparse & dim budget (ART_DIRECTION §4.2 / §11.5).
				if kind == "pool":
					if not is_spot:
						failures.append("%s pool light in room %d must be a SpotLight shaft" % [tag, rid])
					if energy < 0.9 or energy > 2.2:
						failures.append("%s pool energy %.2f out of 0.9..2.2" % [tag, energy])
					if lrange < 8.0 or lrange > 14.0:
						failures.append("%s pool range %.1f out of 8..14" % [tag, lrange])
					var ang: float = float(l.get("angle", 0.0))
					if ang < 24.0 or ang > 36.0:
						failures.append("%s pool angle %.1f out of 24..36" % [tag, ang])
					if not is_hero:
						failures.append("%s pool light in non-hero room %d" % [tag, rid])
					pools_per_room[rid] = int(pools_per_room.get(rid, 0)) + 1
					if pos.y < rh - 1.2:
						failures.append("%s pool origin is not at the top of the room (y=%.2f, h=%.1f)" % [tag, pos.y, rh])
				else:
					if is_spot:
						failures.append("%s non-pool light in room %d should be an OmniLight" % [tag, rid])
					if energy < 0.35 or energy > 1.0:
						failures.append("%s %s energy %.2f out of 0.35..1.0" % [tag, kind, energy])
					if lrange < 2.0 or lrange > 5.0:
						failures.append("%s %s range %.1f out of 2..5" % [tag, kind, lrange])
					if kind == "beacon" and is_hero and energy > 0.85:
						failures.append("%s beacon too bright (%.2f)" % [tag, energy])
			# Per-room budget: hero rooms = 1 shaft + 1-2 lamps; start = 1; standard = 0-1.
			var unlit_standard := 0
			var standard_count := 0
			for r_v in rooms:
				var r: Dictionary = r_v
				var rid2: int = int(r["id"])
				var count: int = int(per_room.get(rid2, 0))
				var is_hero2: bool = bool(r.get("is_hero", false))
				var rtype: String = str(r["type"])
				if is_hero2:
					if int(pools_per_room.get(rid2, 0)) != 1:
						failures.append("%s hero room %d must have exactly 1 key pool shaft (has %d)" % [tag, rid2, int(pools_per_room.get(rid2, 0))])
					if count < 2 or count > 3:
						failures.append("%s hero room %d light count %d not in 2..3" % [tag, rid2, count])
				elif rtype == "start":
					if count < 1 or count > 1:
						failures.append("%s start room light count %d != 1" % [tag, rid2, count])
				else:
					standard_count += 1
					if count > 1:
						failures.append("%s standard room %d has %d lamps (max 1)" % [tag, rid2, count])
					if count == 0:
						unlit_standard += 1
					if (rtype == "console_a" or rtype == "console_b") and count < 1:
						failures.append("%s console room %d has no emergency lamp" % [tag, rid2])
			if standard_count > 0 and unlit_standard == 0:
				failures.append("%s every standard room is lit — lighting is not sparse/dark enough" % tag)
			# Global darkness budget: live lights stay far below one-per-room.
			var max_allowed: int = rooms.size() + int(plan.get("hero_count", 0)) * 2
			if lights.size() > max_allowed:
				failures.append("%s too many live lights: %d > %d" % [tag, lights.size(), max_allowed])
			passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 6. Enemies & traps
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
				var is_hero: bool = bool((rooms[rid] as Dictionary).get("is_hero", false))
				var margin: float = 2.4 if is_hero else 1.6
				if absf(pos.x - rc.x) > rsz.x * 0.5 - margin or absf(pos.z - rc.z) > rsz.y * 0.5 - margin:
					failures.append("%s enemy %d too close to wall of room %d" % [tag, i, rid])
				var min_c: float = 4.6 if is_hero else 1.4
				if Vector2(pos.x - rc.x, pos.z - rc.z).length() < min_c:
					failures.append("%s enemy %d spawned in the room-centre keep-out zone" % [tag, i])
			for needed in ["mimic", "listener", "lurker"]:
				if int(kinds.get(needed, 0)) < 1:
					failures.append("%s missing enemy kind %s" % [tag, needed])
			# Normal enemies must never spawn inside a blast-door leaf room: a lockdown would seal
			# them in (e.g. a lurker fleeing to a hide spot) until the 18 s failsafe.
			var blast_room_ids: Dictionary = {}
			for tr_v in (plan["traps"] as Array):
				var tr: Dictionary = tr_v
				if str(tr.get("kind", "")) == "blast_door":
					blast_room_ids[int((tr.get("config", {}) as Dictionary).get("room_id", -1))] = true
			if blast_room_ids.is_empty():
				failures.append("%s expected at least one blast-door room to exclude from enemy spawns" % tag)
			for i in enemies.size():
				var ers: Dictionary = enemies[i]
				var eroom: int = int(ers.get("room", -1))
				if blast_room_ids.has(eroom):
					failures.append("%s enemy %d (%s) spawned inside blast-door leaf room %d" % [tag, i, str(ers.get("kind", "")), eroom])
			passed += 1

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
					for key in ["room_id", "room_center", "door_center", "outside_dir", "corridor_axis", "width", "room_size", "door_height"]:
						if not cfg.has(key):
							failures.append("%s blast door config missing '%s'" % [tag, key])
					var brid: int = int(cfg.get("room_id", -1))
					if brid != trid:
						failures.append("%s blast door room_id mismatch" % tag)
					if brid == 0 or brid == exit_id or brid == c0 or brid == c1:
						failures.append("%s blast door on start/exit/console room %d" % [tag, brid])
					if int(degrees.get(brid, 0)) != 1:
						failures.append("%s blast door room %d is not a leaf (degree %d)" % [tag, brid, int(degrees.get(brid, 0))])
					# Config must describe the new narrow doorway.
					if not is_equal_approx(float(cfg.get("width", 0.0)), DOOR_W):
						failures.append("%s blast door width %.2f != %.2f" % [tag, float(cfg.get("width", 0.0)), DOOR_W])
					if not is_equal_approx(float(cfg.get("door_height", 0.0)), FacilityGenerator.DOOR_HEIGHT):
						failures.append("%s blast door door_height %.2f != %.2f" % [tag, float(cfg.get("door_height", 0.0)), FacilityGenerator.DOOR_HEIGHT])
					var rsz_cfg = cfg.get("room_size", null)
					if not (rsz_cfg is Vector2) or not (rsz_cfg as Vector2).is_equal_approx((rooms[brid] as Dictionary)["size"]):
						failures.append("%s blast door room_size mismatch" % tag)
					var odir: Vector3 = cfg.get("outside_dir", Vector3.ZERO)
					if not is_equal_approx(odir.length(), 1.0):
						failures.append("%s blast door outside_dir not normalized" % tag)
					var cax: Vector3 = cfg.get("corridor_axis", Vector3.ZERO)
					if not is_equal_approx(cax.length(), 1.0) or cax.dot(odir) < 0.99:
						failures.append("%s blast door corridor_axis must equal outside_dir" % tag)
					var dcenter: Vector3 = cfg.get("door_center", Vector3.ZERO)
					var leaf_half: Vector2 = (rooms[brid] as Dictionary)["size"] * 0.5
					var leaf_bc: Vector3 = (rooms[brid] as Dictionary)["center"]
					var on_wall: bool = (is_equal_approx(absf(dcenter.x - leaf_bc.x), leaf_half.x) and is_equal_approx(dcenter.z, leaf_bc.z)) or (is_equal_approx(absf(dcenter.z - leaf_bc.z), leaf_half.y) and is_equal_approx(dcenter.x, leaf_bc.x))
					if not on_wall:
						failures.append("%s blast door center not on a wall of leaf room %d" % [tag, brid])
				elif tkind == "tripwire":
					for key2 in ["a", "b", "damage"]:
						if not cfg.has(key2):
							failures.append("%s tripwire config missing '%s'" % [tag, key2])
					var a: Vector3 = cfg.get("a", Vector3.ZERO)
					var b: Vector3 = cfg.get("b", Vector3.ZERO)
					if not is_equal_approx(a.y, 1.0) or not is_equal_approx(b.y, 1.0):
						failures.append("%s tripwire beam not at y=1.0" % tag)
					var span: float = Vector2(b.x - a.x, b.z - a.z).length()
					if span < 1.9 or span > CORR_W - 0.15:
						failures.append("%s tripwire span %.2f does not fit the %.1f m corridor" % [tag, span, CORR_W])
					if int(cfg.get("damage", 0)) != 25 + 3 * fl:
						failures.append("%s tripwire damage %d != %d" % [tag, int(cfg.get("damage", 0)), 25 + 3 * fl])
					# The beam must cross a corridor perpendicularly, 1.25 m in from one of its doorways.
					var beam_ok := false
					var mid := Vector3((a.x + b.x) * 0.5, 0.0, (a.z + b.z) * 0.5)
					var beam_dir := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
					for e2_v in (plan["edges"] as Array):
						var e2: Dictionary = e2_v
						var da: Vector3 = e2["door_a"]
						var db: Vector3 = e2["door_b"]
						var axis_v := Vector3(db.x - da.x, 0.0, db.z - da.z)
						var gap: float = axis_v.length()
						var axis := axis_v / maxf(gap, 0.001)
						if _dist_point_segment_xz(mid, da, db) < 0.02:
							var along: float = Vector2(mid.x - da.x, mid.z - da.z).dot(Vector2(axis.x, axis.z))
							var at_end: bool = absf(along - 1.25) < 0.05 or absf(along - (gap - 1.25)) < 0.05
							var perp: bool = absf(beam_dir.dot(axis)) < 0.02
							if at_end and perp:
								beam_ok = true
								break
					if not beam_ok:
						failures.append("%s tripwire not placed across a corridor 1.25 m in from a doorway" % tag)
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
					if absf(vpos.x - vc.x) > vsz.x * 0.5 - 1.2 or absf(vpos.z - vc.z) > vsz.y * 0.5 - 1.2:
						failures.append("%s vent outside its room" % tag)
					var vhero: bool = bool((rooms[trid] as Dictionary).get("is_hero", false))
					if Vector2(vpos.x - vc.x, vpos.z - vc.z).length() < (4.8 if vhero else 1.5):
						failures.append("%s vent inside the room-centre keep-out zone" % tag)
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
# 7. Path / room query API (including hero keep-out detours)
# ---------------------------------------------------------------------------

static func test_paths_and_rooms() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for fl in [1, 3, 6, 10]:
		for seed_v in [1234, 4242]:
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			var rooms: Array = plan["rooms"]
			var kept_rooms: Array = []
			for r_v in rooms:
				var r: Dictionary = r_v
				if float(r.get("keep_out_radius", 0.0)) > 0.1:
					kept_rooms.append(r)
			for i in rooms.size():
				var rc: Vector3 = (rooms[i] as Dictionary)["center"]
				var found: int = FacilityGenerator.find_room_index_for_position(plan, rc + Vector3(1.5, 0, -1.5))
				if found != i:
					failures.append("%s room lookup for room %d returned %d" % [tag, i, found])
				# Same-room path: direct for centre-free rooms, detoured around landmark islands.
				var target := rc + Vector3(2.0, 0, 1.0)
				var p_self: PackedVector3Array = FacilityGenerator.compute_path(plan, rc, target)
				if float((rooms[i] as Dictionary).get("keep_out_radius", 0.0)) <= 0.1:
					if p_self.size() != 2:
						failures.append("%s centre-free same-room path should be direct (size %d)" % [tag, p_self.size()])
					elif p_self[0].distance_to(Vector3(rc.x, 0, rc.z)) > 0.001 or p_self[1].distance_to(Vector3(target.x, 0, target.z)) > 0.001:
						failures.append("%s same-room path endpoints wrong" % tag)
				else:
					# From the centre (inside the island) to a point 2 m away: must step outside the keep-out circle.
					var keep_r: float = float((rooms[i] as Dictionary).get("keep_out_radius", 0.0))
					if p_self.size() < 2:
						failures.append("%s same-room hero path empty" % tag)
					else:
						for wi in range(1, p_self.size() - 1):
							var wp: Vector3 = p_self[wi]
							if Vector2(wp.x - rc.x, wp.z - rc.z).length() < keep_r + 0.5:
								failures.append("%s hero detour waypoint %.2f m from centre is inside keep-out %.2f" % [tag, Vector2(wp.x - rc.x, wp.z - rc.z).length(), keep_r])
								break
			# A trip right through a landmark hero room (door -> door) must route around the island.
			for kr_v in kept_rooms:
				var kr: Dictionary = kr_v
				var kc: Vector3 = kr["center"]
				var keep_r2: float = float(kr["keep_out_radius"])
				var ksz: Vector2 = kr["size"]
				var start_pt := Vector3(kc.x - ksz.x * 0.5 + 1.2, 0.0, kc.z)
				var end_pt := Vector3(kc.x + ksz.x * 0.5 - 1.2, 0.0, kc.z)
				var kpath: PackedVector3Array = FacilityGenerator.compute_path(plan, start_pt, end_pt)
				if kpath.size() < 3:
					failures.append("%s same-room path across %s island was not detoured (size %d)" % [tag, str(kr["hero_archetype"]), kpath.size()])
				else:
					var clear_ok := true
					for wi2 in range(1, kpath.size() - 1):
						var wp2: Vector3 = kpath[wi2]
						if Vector2(wp2.x - kc.x, wp2.z - kc.z).length() < keep_r2:
							clear_ok = false
					if not clear_ok:
						failures.append("%s detour across %s still enters the keep-out island" % [tag, str(kr["hero_archetype"])])
			# Pairwise room paths: endpoints, finite floor waypoints, no waypoint inside a hero island.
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
					# Interior waypoints must never sit inside a hero landmark island.
					for wi3 in range(1, path.size() - 1):
						var wp3: Vector3 = path[wi3]
						for kr2_v in kept_rooms:
							var kr2: Dictionary = kr2_v
							var kc2: Vector3 = kr2["center"]
							var ksz2: Vector2 = kr2["size"]
							if absf(wp3.x - kc2.x) <= ksz2.x * 0.5 and absf(wp3.z - kc2.z) <= ksz2.y * 0.5:
								if Vector2(wp3.x - kc2.x, wp3.z - kc2.z).length() < float(kr2["keep_out_radius"]) - 0.01:
									failures.append("%s path %d->%d waypoint inside %s keep-out island" % [tag, a_i, b_i, str(kr2["hero_archetype"])])
									break
			var start_c: Vector3 = (rooms[0] as Dictionary)["center"]
			var exit_c: Vector3 = (rooms[int(plan["exit_room"])] as Dictionary)["center"]
			var main_path: PackedVector3Array = FacilityGenerator.compute_path(plan, start_c, exit_c)
			if main_path.size() < 4:
				failures.append("%s start->exit path too short (%d)" % [tag, main_path.size()])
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


static func _polyline_len_xz(path: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(0, path.size() - 1):
		total += Vector2(path[i + 1].x - path[i].x, path[i + 1].z - path[i].z).length()
	return total


# ---------------------------------------------------------------------------
# 7b. Hero detour side selection: always wrap the near/shorter side (never the far side)
# ---------------------------------------------------------------------------

static func test_hero_detour_side() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	# (a) Exact regression case from the Enemies pass: specimen chamber (centre (0,-23), 16x18,
	#     keep-out 2.7), start near the north-east plinth corner (1.59,-21.01), chase target beside
	#     the landmark (-1.40,-23.58). The old detour swung to (2.15,-25.50) on the far side; the
	#     fixed detour must stay on the short-arc (north-west) side facing start and goal.
	var syn_room := {"center": Vector3(0.0, 0.0, -23.0), "size": Vector2(16.0, 18.0), "keep_out_radius": 2.7}
	var syn_a := Vector3(1.59, 0.0, -21.01)
	var syn_b := Vector3(-1.40, 0.0, -23.58)
	var syn_c: Vector3 = syn_room["center"]
	var syn_keep: float = float(syn_room["keep_out_radius"])
	var det: PackedVector3Array = FacilityGenerator._hero_detour(syn_room, syn_a, syn_b)
	var ua := Vector2(syn_a.x - syn_c.x, syn_a.z - syn_c.z).normalized()
	var ub := Vector2(syn_b.x - syn_c.x, syn_b.z - syn_c.z).normalized()
	var short_mid := (ua + ub).normalized()
	if _expect(failures, det.size() >= 1, "reported specimen-case detour is empty"):
		var w0 := Vector2(det[0].x - syn_c.x, det[0].z - syn_c.z)
		if w0.length() < 0.05:
			failures.append("reported specimen-case detour waypoint sits on the landmark centre")
		else:
			_expect(failures, w0.length() >= syn_keep + 0.5, "reported specimen-case waypoint %.2f m from centre is inside the keep-out ring" % w0.length())
			_expect(failures, w0.normalized().dot(short_mid) > 0.3, "reported specimen-case detour picked the far side (dot=%.2f waypoint=%s)" % [w0.normalized().dot(short_mid), str(det[0])])
		_expect(failures, det[0].z > syn_c.z + 0.5, "reported specimen-case detour should wrap the near north side, got %s" % str(det[0]))
	passed += 1
	# (b) Per-plan checks on every landmark hero room.
	var gen := FacilityGenerator.new()
	for fl in [1, 3, 6, 10]:
		for seed_v in [1234, 4242]:
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			for r_v in (plan["rooms"] as Array):
				var r: Dictionary = r_v
				var keep_r: float = float(r.get("keep_out_radius", 0.0))
				if keep_r <= 0.1:
					continue
				var c: Vector3 = r["center"]
				var rsz: Vector2 = r["size"]
				var arch: String = str(r.get("hero_archetype", ""))
				var ring_r: float = keep_r + FacilityGenerator.HERO_DETOUR_MARGIN
				var rad: float = minf(rsz.x, rsz.y) * 0.5 - 1.6
				# 1) Crossing from one side to the other (149 deg apart, chord through the island):
				#    every waypoint clears the keep-out ring and stays on the short-arc side.
				var ang_a := 0.4
				var ang_b := 0.4 + 2.6
				var pa := Vector3(c.x + cos(ang_a) * rad, 0.0, c.z + sin(ang_a) * rad)
				var pb := Vector3(c.x + cos(ang_b) * rad, 0.0, c.z + sin(ang_b) * rad)
				var path_cross: PackedVector3Array = FacilityGenerator.compute_path(plan, pa, pb)
				if _expect(failures, path_cross.size() >= 3, "%s %s side-to-side crossing was not detoured (size %d)" % [tag, arch, path_cross.size()]):
					var bis := (Vector2(cos(ang_a), sin(ang_a)) + Vector2(cos(ang_b), sin(ang_b))).normalized()
					for wi in range(1, path_cross.size() - 1):
						var wp: Vector3 = path_cross[wi]
						var wv := Vector2(wp.x - c.x, wp.z - c.z)
						if wv.length() < keep_r + 0.5:
							failures.append("%s %s crossing waypoint %.2f m from centre is inside the ring" % [tag, arch, wv.length()])
						if wv.length() > 0.05 and wv.normalized().dot(bis) < 0.2:
							failures.append("%s %s crossing waypoint %s is on the far side of the landmark" % [tag, arch, str(wp)])
				# 2) Target near/inside the keep-out ring (start on the ring, target ~149 deg away at
				#    0.55 x keep-out): the detour must wrap the short-arc side facing the goal.
				for off_deg in [0.0, 120.0, 240.0]:
					var ang0: float = deg_to_rad(float(off_deg)) + 0.35
					var ang_t: float = ang0 + 2.6
					var a_near := Vector3(c.x + cos(ang0) * (keep_r + 0.25), 0.0, c.z + sin(ang0) * (keep_r + 0.25))
					var b_near := Vector3(c.x + cos(ang_t) * (keep_r * 0.55), 0.0, c.z + sin(ang_t) * (keep_r * 0.55))
					var path_near: PackedVector3Array = FacilityGenerator.compute_path(plan, a_near, b_near)
					if _expect(failures, path_near.size() >= 3, "%s %s near-ring target was not detoured (off=%d)" % [tag, arch, int(off_deg)]):
						var bis2 := (Vector2(cos(ang0), sin(ang0)) + Vector2(cos(ang_t), sin(ang_t))).normalized()
						var w1: Vector3 = path_near[1]
						var wv2 := Vector2(w1.x - c.x, w1.z - c.z)
						if wv2.length() < keep_r + 0.5:
							failures.append("%s %s near-ring waypoint %.2f m from centre is inside the ring" % [tag, arch, wv2.length()])
						if wv2.length() > 0.05 and wv2.normalized().dot(bis2) < 0.2:
							failures.append("%s %s near-ring target routed around the far side (dot=%.2f off=%d waypoint=%s)" % [tag, arch, wv2.normalized().dot(bis2), int(off_deg), str(w1)])
				# 3) Opposite-side crossing straight through the landmark: detoured, ring clear, and the
				#    polyline stays within a minimal-wrap bound (no long loop around the room).
				var opp_a := Vector3(c.x + cos(0.6) * rad, 0.0, c.z + sin(0.6) * rad)
				var opp_b := Vector3(c.x - cos(0.6) * rad, 0.0, c.z - sin(0.6) * rad)
				var path_opp: PackedVector3Array = FacilityGenerator.compute_path(plan, opp_a, opp_b)
				if _expect(failures, path_opp.size() >= 3, "%s %s opposite-side crossing was not detoured" % [tag, arch]):
					var plen: float = _polyline_len_xz(path_opp)
					var direct_d: float = opp_a.distance_to(opp_b)
					_expect(failures, plen <= direct_d + 2.5 * ring_r + 0.5, "%s %s opposite-side crossing detour too long (%.1f m vs direct %.1f m)" % [tag, arch, plen, direct_d])
					for wi2 in range(1, path_opp.size() - 1):
						var wp2: Vector3 = path_opp[wi2]
						if Vector2(wp2.x - c.x, wp2.z - c.z).length() < keep_r + 0.5:
							failures.append("%s %s opposite-side crossing waypoint inside the ring" % [tag, arch])
				# 4) A same-room leg that clears the ring must stay direct (no gratuitous detour).
				var side_z: float = minf(keep_r + 1.9, rsz.y * 0.5 - 1.5)
				var clear_x: float = rsz.x * 0.5 - 1.5
				var k_a := Vector3(c.x + clear_x, 0.0, c.z + side_z)
				var k_b := Vector3(c.x + clear_x, 0.0, c.z - side_z)
				var path_clear: PackedVector3Array = FacilityGenerator.compute_path(plan, k_a, k_b)
				_expect(failures, path_clear.size() == 2, "%s %s clear-of-ring leg should stay direct (size %d)" % [tag, arch, path_clear.size()])
				passed += 1
	return _result(failures, passed)


static func _blocked_by_props_xz(p: Vector3, props: Array, rid: int, pad: float) -> bool:
	for p_v in props:
		var pd: Dictionary = p_v
		if int(pd.get("room", -1)) != rid:
			continue
		var ppos: Vector3 = pd["pos"]
		var ps: Vector3 = pd["size"]
		if absf(p.x - ppos.x) <= ps.x * 0.5 + pad and absf(p.z - ppos.z) <= ps.z * 0.5 + pad:
			return true
	return false


static func _blocked_by_obs_xz(p: Vector3, room_center: Vector3, obs: Array, pad: float) -> bool:
	for ob_v in obs:
		var ob: Dictionary = ob_v
		var oc: Vector3 = ob["c"]
		var oh: Vector2 = ob["h"]
		if absf(p.x - room_center.x - oc.x) <= oh.x + pad and absf(p.z - room_center.z - oc.z) <= oh.y + pad:
			return true
	return false


# ---------------------------------------------------------------------------
# 7c. Robustness sweep (floors 1-12) + hiding-spot quality
# ---------------------------------------------------------------------------

static func test_hide_spots_and_robustness() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for seed_v in [1234, 4242, 7777, 42]:
		for fl in range(1, 13):
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			# --- Determinism ---
			if JSON.stringify(plan) != JSON.stringify(gen.generate(seed_v, fl)):
				failures.append("%s plan is not deterministic" % tag)
			var rooms: Array = plan["rooms"]
			var rc_n: int = rooms.size()
			if rc_n != clampi(6 + fl * 2, 6, 20) or int(plan["room_count"]) != rc_n:
				failures.append("%s room count %d outside expectation" % [tag, rc_n])
			var exp_heroes: int = clampi(2 + (1 if fl >= 3 else 0) + (1 if fl >= 6 else 0), 2, 4)
			if (plan["hero_rooms"] as Array).size() != exp_heroes or int(plan["hero_count"]) != exp_heroes or exp_heroes < 2 or exp_heroes > 4:
				failures.append("%s hero count %d != %d (must stay in 2..4)" % [tag, (plan["hero_rooms"] as Array).size(), exp_heroes])
			var exit_id: int = int(plan["exit_room"])
			var exit_room: Dictionary = rooms[exit_id]
			if not bool(exit_room.get("is_hero", false)) or str(exit_room.get("hero_archetype", "")) != "lift_bay" or float(exit_room.get("keep_out_radius", 0.0)) > 0.01:
				failures.append("%s exit room must be a centre-free lift_bay hero room" % tag)
			if bool((rooms[0] as Dictionary).get("is_hero", false)):
				failures.append("%s start room must not be a hero room" % tag)
			# --- Edges: corridor gap fits a 2.3 m corridor + walls; doors aligned + on walls ---
			var edges: Array = plan["edges"]
			var adj: Dictionary = {}
			for e_v in edges:
				var e: Dictionary = e_v
				var ea: int = int(e["a"])
				var eb: int = int(e["b"])
				if not adj.has(ea):
					adj[ea] = []
				(adj[ea] as Array).append(eb)
				if not adj.has(eb):
					adj[eb] = []
				(adj[eb] as Array).append(ea)
				var da: Vector3 = e["door_a"]
				var db: Vector3 = e["door_b"]
				var gap: float = Vector2(db.x - da.x, db.z - da.z).length()
				if gap < 4.0:
					failures.append("%s corridor %d-%d gap %.2f m too short for a 2.3 m corridor + walls" % [tag, ea, eb, gap])
				if absf(da.x - db.x) > 0.05 and absf(da.z - db.z) > 0.05:
					failures.append("%s corridor %d-%d doorways not aligned" % [tag, ea, eb])
				for pr_v in [[ea, da], [eb, db]]:
					var rid_d: int = int(pr_v[0])
					var dp: Vector3 = pr_v[1]
					var rd: Dictionary = rooms[rid_d]
					var rdc: Vector3 = rd["center"]
					var rdhx: float = (rd["size"] as Vector2).x * 0.5
					var rdhz: float = (rd["size"] as Vector2).y * 0.5
					var on_wall: bool = (is_equal_approx(absf(dp.x - rdc.x), rdhx) and absf(dp.z - rdc.z) <= rdhz + 0.01) or (is_equal_approx(absf(dp.z - rdc.z), rdhz) and absf(dp.x - rdc.x) <= rdhx + 0.01)
					if not on_wall:
						failures.append("%s doorway %s is not on a wall of room %d" % [tag, str(dp), rid_d])
			# --- Graph connectivity + path API arrival for every room ---
			var seen: Dictionary = {0: true}
			var queue: Array = [0]
			var head := 0
			while head < queue.size():
				var cur: int = int(queue[head])
				head += 1
				for nb_v in (adj.get(cur, []) as Array):
					if not seen.has(int(nb_v)):
						seen[int(nb_v)] = true
						queue.append(int(nb_v))
			if seen.size() != rc_n:
				failures.append("%s only %d/%d rooms reachable from start" % [tag, seen.size(), rc_n])
			var start_c: Vector3 = (rooms[0] as Dictionary)["center"]
			for i in rc_n:
				var tgt: Vector3 = (rooms[i] as Dictionary)["center"]
				var pr: PackedVector3Array = FacilityGenerator.compute_path(plan, start_c, Vector3(tgt.x + 0.3, 0.0, tgt.z - 0.3))
				if pr.size() < 2 or pr[pr.size() - 1].distance_to(Vector3(tgt.x + 0.3, 0.0, tgt.z - 0.3)) > 0.02:
					failures.append("%s compute_path(start -> room %d) does not arrive" % [tag, i])
			# --- Consoles, blast rooms, enemy spawn pool ---
			var consoles: Array = plan["console_rooms"]
			var c0: int = int(consoles[0])
			var c1: int = int(consoles[1])
			if c0 == c1 or c0 == 0 or c1 == 0 or c0 == exit_id or c1 == exit_id:
				failures.append("%s console rooms invalid %s" % [tag, str(consoles)])
			var blast_ids: Dictionary = {}
			for t_v in (plan["traps"] as Array):
				var td: Dictionary = t_v
				if str(td["kind"]) == "blast_door":
					var brid: int = int((td["config"] as Dictionary)["room_id"])
					blast_ids[brid] = true
				if blast_ids.has(c0) or blast_ids.has(c1) or blast_ids.has(0) or blast_ids.has(exit_id):
					failures.append("%s blast-door room overlaps start/exit/console room" % tag)
			for cid_v in [c0, c1]:
				var croom: Dictionary = rooms[int(cid_v)]
				if float(croom.get("keep_out_radius", 0.0)) > 0.01:
					failures.append("%s console room %d is a landmark hero room (%s): console would be buried in the centre keep-out island" % [tag, int(cid_v), str(croom.get("hero_archetype", ""))])
				var cpad: PackedVector3Array = FacilityGenerator.compute_path(plan, start_c, croom["center"])
				if cpad.size() < 2 or cpad[cpad.size() - 1].distance_to(croom["center"]) > 0.02:
					failures.append("%s console room %d unreachable via compute_path" % [tag, int(cid_v)])
			var enemies: Array = plan["enemies"]
			var allowed_rooms := 0
			for i in rc_n:
				if i != 0 and not blast_ids.has(i):
					allowed_rooms += 1
			if allowed_rooms < enemies.size() or allowed_rooms < 5:
				failures.append("%s only %d valid enemy spawn rooms (excluding blast rooms) for %d enemies" % [tag, allowed_rooms, enemies.size()])
			for ed_v in enemies:
				var ed: Dictionary = ed_v
				if blast_ids.has(int(ed["room"])):
					failures.append("%s enemy %s spawns inside blast-door room %d" % [tag, str(ed["name"]), int(ed["room"])])
			# --- Fixed room obstacles + prop / point collision checks ---
			var fixed_by_room: Dictionary = {}
			for rv in rooms:
				var rr: Dictionary = rv
				fixed_by_room[int(rr["id"])] = gen._room_fixed_obstacles(rr)
			var props: Array = plan["props"]
			var loot: Array = plan["loot"]
			var caches: Array = plan["caches"]
			var avoid_pts: Array = []
			var cells := 0
			var cell_rooms: Dictionary = {}
			var req: int = int(plan["power_cells_required"])
			for ld_v in loot:
				var ld: Dictionary = ld_v
				var iid: String = str(ld["item_id"])
				var lrid: int = int(ld["room"])
				var lpos: Vector3 = ld["position"]
				avoid_pts.append(lpos)
				if lrid < 0 or lrid >= rc_n or FacilityGenerator.find_room_index_for_position(plan, lpos) != lrid:
					failures.append("%s loot %s not inside its room %d" % [tag, iid, lrid])
					continue
				var lr: Dictionary = rooms[lrid]
				if _blocked_by_props_xz(lpos, props, lrid, 0.45):
					failures.append("%s loot %s at %s clips a crate in room %d" % [tag, iid, str(lpos), lrid])
				if _blocked_by_obs_xz(lpos, lr["center"], fixed_by_room[lrid], 0.4):
					failures.append("%s loot %s at %s sits inside fixed room dressing in room %d" % [tag, iid, str(lpos), lrid])
				var lkeep: float = float(lr.get("keep_out_radius", 0.0))
				if lkeep > 0.01 and Vector2(lpos.x - (lr["center"] as Vector3).x, lpos.z - (lr["center"] as Vector3).z).length() < lkeep + 0.5:
					failures.append("%s loot %s inside hero keep-out island of room %d" % [tag, iid, lrid])
				if iid == "power_cell":
					cells += 1
					if lrid == 0 or cell_rooms.has(lrid):
						failures.append("%s power cell room %d invalid/duplicate" % [tag, lrid])
					cell_rooms[lrid] = true
					var cpath: PackedVector3Array = FacilityGenerator.compute_path(plan, start_c, lpos)
					if cpath.size() < 2 or cpath[cpath.size() - 1].distance_to(lpos) > 0.02:
						failures.append("%s power cell in room %d unreachable via compute_path" % [tag, lrid])
			if cells != req:
				failures.append("%s power cells %d != required %d" % [tag, cells, req])
			for cd_v in caches:
				var cd: Dictionary = cd_v
				var crid2: int = int(cd["room"])
				var cpos: Vector3 = cd["position"]
				avoid_pts.append(cpos)
				var cr2: Dictionary = rooms[crid2]
				if _blocked_by_props_xz(cpos, props, crid2, 0.95):
					failures.append("%s cache at %s clips a crate in room %d" % [tag, str(cpos), crid2])
				if _blocked_by_obs_xz(cpos, cr2["center"], fixed_by_room[crid2], 0.7):
					failures.append("%s cache at %s sits inside fixed room dressing in room %d" % [tag, str(cpos), crid2])
				var ctp: Vector3 = cpos + Vector3(0.8, 0.0, 0.8)
				var crsz: Vector2 = cr2["size"]
				var crc: Vector3 = cr2["center"]
				if absf(ctp.x - crc.x) > crsz.x * 0.5 - 0.5 or absf(ctp.z - crc.z) > crsz.y * 0.5 - 0.5:
					failures.append("%s cache probe teleport %s leaves room %d" % [tag, str(ctp), crid2])
				if _blocked_by_props_xz(ctp, props, crid2, 0.35) or _blocked_by_obs_xz(ctp, crc, fixed_by_room[crid2], 0.35):
					failures.append("%s cache probe teleport %s is blocked in room %d" % [tag, str(ctp), crid2])
			for ed_v2 in enemies:
				var ed2: Dictionary = ed_v2
				var erid: int = int(ed2["room"])
				var epos: Vector3 = ed2["position"]
				avoid_pts.append(epos)
				if erid < 0 or erid >= rc_n:
					continue
				var eroom: Dictionary = rooms[erid]
				if _blocked_by_props_xz(epos, props, erid, 0.5):
					failures.append("%s enemy %s at %s clips a crate in room %d" % [tag, str(ed2["name"]), str(epos), erid])
				if _blocked_by_obs_xz(epos, eroom["center"], fixed_by_room[erid], 0.45):
					failures.append("%s enemy %s at %s sits inside fixed room dressing in room %d" % [tag, str(ed2["name"]), str(epos), erid])
			for t2_v in (plan["traps"] as Array):
				var t2: Dictionary = t2_v
				if str(t2["kind"]) == "vent":
					avoid_pts.append((t2["config"] as Dictionary)["position"])
			for rv3 in rooms:
				var r3: Dictionary = rv3
				var rtype3: String = str(r3["type"])
				if rtype3 == "console_a" or rtype3 == "console_b" or rtype3 == "exit":
					avoid_pts.append(r3["center"])
			# Props: never clip fixed room dressing.
			for p_v in props:
				var pd2: Dictionary = p_v
				var prid: int = int(pd2["room"])
				var ppos: Vector3 = pd2["pos"]
				var psz: Vector3 = pd2["size"]
				for ob_v2 in (fixed_by_room[prid] as Array):
					var ob2: Dictionary = ob_v2
					var oc2: Vector3 = ob2["c"]
					var oh2: Vector2 = ob2["h"]
					var prc: Vector3 = rooms[prid]["center"]
					if absf(ppos.x - prc.x - oc2.x) <= oh2.x + psz.x * 0.5 + 0.1 and absf(ppos.z - prc.z - oc2.z) <= oh2.y + psz.z * 0.5 + 0.1:
						failures.append("%s crate at %s overlaps fixed room dressing in room %d" % [tag, str(ppos), prid])
						break
			# Spawn points: 8 inside the start room, clear of crates and the start-room dressing.
			var spawns: Array = gen._build_spawn_points(plan)
			if spawns.size() != 8:
				failures.append("%s expected 8 spawn points (got %d)" % [tag, spawns.size()])
			var start_room: Dictionary = rooms[0]
			var start_sz: Vector2 = start_room["size"]
			for sp_v in spawns:
				var sp: Vector3 = (sp_v as Transform3D).origin
				if absf(sp.x - start_c.x) > start_sz.x * 0.5 - 0.8 or absf(sp.z - start_c.z) > start_sz.y * 0.5 - 0.8:
					failures.append("%s spawn %s too close to the start room wall" % [tag, str(sp)])
				if _blocked_by_props_xz(sp, props, 0, 0.4) or _blocked_by_obs_xz(sp, start_c, fixed_by_room[0], 0.4):
					failures.append("%s spawn %s collides with start-room geometry" % [tag, str(sp)])
			# --- Hero detours: waypoints stay outside keep-out islands and inside room bounds ---
			for rv4 in rooms:
				var rh: Dictionary = rv4
				var keep_r: float = float(rh.get("keep_out_radius", 0.0))
				if keep_r <= 0.05:
					continue
				var hc: Vector3 = rh["center"]
				var hsz: Vector2 = rh["size"]
				var hrad: float = minf(hsz.x, hsz.y) * 0.5
				for qk in 6:
					var ang: float = float(qk) * 1.047 + 0.3
					var ha := Vector3(hc.x + cos(ang) * (keep_r + 0.4), 0.0, hc.z + sin(ang) * (keep_r + 0.4))
					var hb := Vector3(hc.x + cos(ang * 1.7) * hrad * 0.72, 0.0, hc.z + sin(ang * 1.7) * hrad * 0.72)
					var hp: PackedVector3Array = FacilityGenerator.compute_path(plan, ha, hb)
					if hp.size() < 2:
						failures.append("%s hero detour query returned an empty path" % tag)
						continue
					for wk in range(1, hp.size() - 1):
						var wp: Vector3 = hp[wk]
						if Vector2(wp.x - hc.x, wp.z - hc.z).length() < keep_r:
							failures.append("%s hero detour waypoint %s lands inside the keep-out island" % [tag, str(wp)])
						if absf(wp.x - hc.x) > hsz.x * 0.5 - 0.4 or absf(wp.z - hc.z) > hsz.y * 0.5 - 0.4:
							failures.append("%s hero detour waypoint %s lands outside its room bounds" % [tag, str(wp)])
			# --- Hiding spots: valid Lurker hiding points across every room ---
			var hide_spots: Array = plan["hide_spots"]
			if hide_spots.size() < rc_n * 2:
				failures.append("%s hide spots %d < %d (2 per room)" % [tag, hide_spots.size(), rc_n * 2])
			var covered: Dictionary = {}
			var accepted_hs: Array = []
			for hi in hide_spots.size():
				var hs_w: Variant = hide_spots[hi]
				if not (hs_w is Vector3):
					failures.append("%s hide spot %d is not a Vector3" % [tag, hi])
					continue
				var hs: Vector3 = hs_w
				var hrid: int = FacilityGenerator.find_room_index_for_position(plan, hs)
				var hr: Dictionary = rooms[hrid]
				var hrc: Vector3 = hr["center"]
				var hrsz: Vector2 = hr["size"]
				covered[hrid] = int(covered.get(hrid, 0)) + 1
				var wall_d: float = minf(hrsz.x * 0.5 - absf(hs.x - hrc.x), hrsz.y * 0.5 - absf(hs.z - hrc.z))
				if wall_d < 0.8:
					failures.append("%s hide spot %d wall clearance %.2f m < 0.8 m (room %d)" % [tag, hi, wall_d, hrid])
				if absf(hs.x - hrc.x) > hrsz.x * 0.5 + 0.01 or absf(hs.z - hrc.z) > hrsz.y * 0.5 + 0.01:
					failures.append("%s hide spot %d outside room %d" % [tag, hi, hrid])
				var hkeep: float = float(hr.get("keep_out_radius", 0.0))
				if hkeep > 0.01 and Vector2(hs.x - hrc.x, hs.z - hrc.z).length() < hkeep + 0.6:
					failures.append("%s hide spot %d inside hero keep-out island of room %d" % [tag, hi, hrid])
				for he_v in (hr["edges"] as Array):
					var hdoor: Vector3 = (he_v as Dictionary)["door_self"]
					if Vector2(hs.x - hdoor.x, hs.z - hdoor.z).length() < 1.5:
						failures.append("%s hide spot %d sits in a doorway lane of room %d" % [tag, hi, hrid])
						break
				if _blocked_by_props_xz(hs, props, hrid, 0.5):
					failures.append("%s hide spot %d clips a crate in room %d" % [tag, hi, hrid])
				if _blocked_by_obs_xz(hs, hrc, fixed_by_room[hrid], 0.5):
					failures.append("%s hide spot %d sits inside room dressing in room %d" % [tag, hi, hrid])
				for q_v in avoid_pts:
					var qp: Vector3 = q_v
					if Vector2(hs.x - qp.x, hs.z - qp.z).length() < 1.0:
						failures.append("%s hide spot %d within 1 m of a pickup/enemy/console/vent" % [tag, hi])
						break
				for a_v in accepted_hs:
					var ap: Vector3 = a_v
					if Vector2(hs.x - ap.x, hs.z - ap.z).length() < 1.2:
						failures.append("%s hide spot %d duplicates another spot (< 1.2 m apart)" % [tag, hi])
						break
				accepted_hs.append(hs)
			if covered.size() != rc_n:
				failures.append("%s hide spots only cover %d/%d rooms" % [tag, covered.size(), rc_n])
			for i2 in rc_n:
				if int(covered.get(i2, 0)) < 2:
					failures.append("%s room %d has only %d hide spots (< 2)" % [tag, i2, int(covered.get(i2, 0))])
			passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 8. Geometry builder (headless safe: nodes are created, inspected and freed)
# ---------------------------------------------------------------------------

static func test_geometry_builder() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for fl in [1, 3, 6, 10]:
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
		if _expect(failures, facing_ok, "%s spawn points not a 4x2 grid facing the start-room centre" % tag):
			passed += 1
		var world: Node3D = world_v as Node3D if world_v is Node3D else null
		if world != null:
			if _expect(failures, world.get_parent() == parent and world.name == "World", "%s world_root not parented/named" % tag):
				passed += 1
		var stack: Array = [parent]
		var total_nodes := 0
		var static_bodies := 0
		var bad_layers := 0
		var meshes := 0
		var shapes := 0
		var lights := 0
		var csg_nodes := 0
		var world_env := 0
		var visible_static := 0
		var landmark_nodes := 0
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
				if sb.get_child_count() > 0 and sb.get_child(0) is MeshInstance3D:
					visible_static += 1
			elif n is MeshInstance3D:
				meshes += 1
				var mi := n as MeshInstance3D
				if mi.mesh == null:
					failures.append("%s mesh instance without mesh (%s)" % [tag, str(mi.name)])
			elif n is CollisionShape3D:
				shapes += 1
				if (n as CollisionShape3D).shape == null:
					failures.append("%s collision shape without resource (%s)" % [tag, str(n.name)])
			elif n is OmniLight3D or n is SpotLight3D:
				lights += 1
				var any_l := n as Light3D
				if not any_l.has_meta("bunker_base_energy"):
					failures.append("%s practical light %s lacks flicker metadata" % [tag, str(n.name)])
				if any_l.light_energy > 2.25:
					failures.append("%s light %s too bright (%.2f)" % [tag, str(n.name), any_l.light_energy])
				if any_l.light_energy < 0.3:
					failures.append("%s light %s too dim to matter (%.2f)" % [tag, str(n.name), any_l.light_energy])
			elif n is WorldEnvironment:
				world_env += 1
			if str(n.name).begins_with("Landmark_"):
				landmark_nodes += 1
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
		# Live practicals: plan lights + sparse corridor fixtures (never more than rooms + hero*2 + 24).
		var expected_plan: int = (plan["lights"] as Array).size()
		var max_lights: int = expected_plan + 24
		if _expect(failures, lights >= 1 and lights <= max_lights, "%s live lights %d outside 1..%d" % [tag, lights, max_lights]):
			passed += 1
		if _expect(failures, world_env == 1, "%s expected exactly one WorldEnvironment" % tag):
			passed += 1
		if _expect(failures, csg_nodes == 0, "%s CSG nodes are forbidden" % tag):
			passed += 1
		if _expect(failures, total_nodes < 9000, "%s geometry too heavy (%d nodes)" % [tag, total_nodes]):
			passed += 1
		# Every room has a floor collider (top at y=0) and a ceiling collider at its own height.
		var floor_ok := true
		var ceil_ok := true
		var structure: Node = world.get_node_or_null("Structure") if world != null else null
		if structure == null:
			floor_ok = false
			ceil_ok = false
		else:
			for r_v in (plan["rooms"] as Array):
				var rd: Dictionary = r_v
				var rc: Vector3 = rd["center"]
				var rh: float = float(rd["height"])
				var found_floor := false
				var found_ceil := false
				for b_v in structure.get_children():
					if not (b_v is StaticBody3D):
						continue
					var b := b_v as StaticBody3D
					if absf(b.position.x - rc.x) < 0.2 and absf(b.position.z - rc.z) < 0.2:
						if b.position.y < 0.0:
							found_floor = true
						elif absf(b.position.y - (rh + 0.15)) < 0.05:
							found_ceil = true
				if not found_floor:
					floor_ok = false
				if not found_ceil:
					ceil_ok = false
		if _expect(failures, floor_ok, "%s missing room floor collider" % tag):
			passed += 1
		if _expect(failures, ceil_ok, "%s missing/incorrect room ceiling collider at per-room height" % tag):
			passed += 1
		# Corridor floors exist at every corridor midpoint (y=0) under the narrow 2.3 m runs.
		var corr_ok := true
		var corr_root: Node = world.get_node_or_null("Corridors") if world != null else null
		if corr_root == null:
			corr_ok = false
		else:
			for e_v in (plan["edges"] as Array):
				var e: Dictionary = e_v
				var mid: Vector3 = ((e["door_a"] as Vector3) + (e["door_b"] as Vector3)) * 0.5
				var found := false
				for b_v2 in corr_root.get_children():
					if b_v2 is StaticBody3D:
						var sb2 := b_v2 as StaticBody3D
						if absf(sb2.position.x - mid.x) < 0.25 and absf(sb2.position.z - mid.z) < 0.25 and sb2.position.y < 0.0:
							found = true
							break
				if not found:
					corr_ok = false
					break
		if _expect(failures, corr_ok, "%s missing corridor floor collider" % tag):
			passed += 1
		# Art pack landmarks when the GLB models are available (graceful fallback otherwise).
		var art_ready: bool = ResourceLoader.exists("res://assets/models/hero_reactor_turbine.glb")
		if art_ready:
			var hero_count: int = int(plan.get("hero_count", 0))
			var expect_landmarks := 0
			for r_v2 in (plan["rooms"] as Array):
				var arch: String = str((r_v2 as Dictionary).get("hero_archetype", ""))
				if arch == "reactor_hall" or arch == "specimen_chamber":
					expect_landmarks += 1
			if _expect(failures, landmark_nodes == expect_landmarks, "%s expected %d hero landmark models, found %d" % [tag, expect_landmarks, landmark_nodes]):
				passed += 1
			if _expect(failures, meshes >= 200 or hero_count < 0, "%s expected art-pack meshes in geometry (meshes=%d)" % [tag, meshes]):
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
