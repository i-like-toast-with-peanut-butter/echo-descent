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
const WORLD_ANIM := preload("res://scripts/level/world_anim.gd")
const LEVEL_AUDIO := preload("res://scripts/level/level_audio.gd")
const INFO_SCREENS := preload("res://scripts/level/info_screens.gd")
const INFO_SCREEN_LINK := preload("res://scripts/level/info_screen_link.gd")
const INTERACT_SOLID := preload("res://scripts/level/interact_solid.gd")
const SURFACE_QUERY := preload("res://scripts/level/surface_query.gd")
const GRID := FacilityGenerator.GRID_SPACING


class FakeInfoSource extends Node:
	signal economy_changed(research: int, scrap: int)
	signal profile_updated(profile: Dictionary)
	var research_total: int = 0
	var scrap_total: int = 0
	var core_data: int = 0

	func get_core_data() -> int:
		return core_data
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
		test_hub_layout(),
		test_world_item_ground(),
		test_dark_lighting_contract(),
		test_floating_label_policy(),
		test_hub_airlock_info_screens(),
		test_console_physics(),
		test_surface_query(),
		test_lift_hide_room_contract(),
		test_world_animation(),
		test_level_audio(),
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
	return ["test_determinism", "test_floor_scaling", "test_hero_rooms", "test_loot_and_caches", "test_lights", "test_enemies_and_traps", "test_paths_and_rooms", "test_hero_detour_side", "test_hide_spots_and_robustness", "test_geometry_builder", "test_hub_layout", "test_world_item_ground", "test_dark_lighting_contract", "test_floating_label_policy", "test_hub_airlock_info_screens", "test_console_physics", "test_surface_query", "test_lift_hide_room_contract", "test_world_animation", "test_level_audio"]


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


const ENEMY_KINDS: Array[String] = ["mimic", "listener", "lurker", "watcher", "gloam"]


static func _expected_enemies(floor_num: int) -> int:
	return clampi(5 + _half_floor(floor_num), 5, 10)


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
		for fl in range(1, 16):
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
		for fl in range(1, 16):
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
	var std_total := 0
	var unlit_total := 0
	var gen := FacilityGenerator.new()
	for seed_v in [1234, 4242, 7777]:
		for fl in [1, 2, 3, 5, 6, 10, 12, 15]:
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
				# Sparse & dim budget (dark-corridor lighting pass): rooms are atmospheric pools, not
				# lit halls. Corridors carry no live plan lights at all (asserted in geometry builder).
				var rtype_l: String = str(room["type"])
				if kind == "pool":
					if not is_spot:
						failures.append("%s pool light in room %d must be a SpotLight shaft" % [tag, rid])
					if energy < 1.05 or energy > 1.55:
						failures.append("%s pool energy %.2f out of 1.05..1.55" % [tag, energy])
					if lrange < 8.8 or lrange > 12.2:
						failures.append("%s pool range %.1f out of 8.8..12.2" % [tag, lrange])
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
					if energy < 0.28 or energy > 0.85:
						failures.append("%s %s energy %.2f out of 0.28..0.85" % [tag, kind, energy])
					if lrange < 2.7 or lrange > 5.2:
						failures.append("%s %s range %.1f out of 2.7..5.2" % [tag, kind, lrange])
					if rtype_l == "start":
						if energy < 0.36 or energy > 0.55 or lrange < 2.8 or lrange > 3.8:
							failures.append("%s start lamp energy %.2f range %.1f out of 0.36..0.55 / 2.8..3.8" % [tag, energy, lrange])
					elif is_hero:
						if kind == "crt":
							if energy < 0.42 or energy > 0.6 or lrange < 3.0 or lrange > 3.6:
								failures.append("%s hero crt energy %.2f range %.1f out of 0.42..0.6 / 3.0..3.6" % [tag, energy, lrange])
						elif energy < 0.42 or energy > 0.85 or lrange < 3.3 or lrange > 5.2:
							failures.append("%s hero %s energy %.2f range %.1f out of 0.42..0.85 / 3.3..5.2" % [tag, kind, energy, lrange])
						if kind == "beacon" and energy > 0.72:
							failures.append("%s beacon too bright (%.2f)" % [tag, energy])
					else:
						if energy < 0.28 or energy > 0.47 or lrange < 2.7 or lrange > 3.6:
							failures.append("%s standard %s energy %.2f range %.1f out of 0.28..0.47 / 2.7..3.6" % [tag, kind, energy, lrange])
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
			std_total += standard_count
			unlit_total += unlit_standard
			passed += 1
	# Aggregate: most standard rooms are fully dark (no live light at all), only a minority get a
	# weak emergency lamp.
	if std_total > 0:
		var unlit_frac: float = float(unlit_total) / float(std_total)
		if _expect(failures, unlit_frac >= 0.6 and unlit_frac <= 0.92,
				"standard rooms dark fraction %.2f (%d/%d) outside 0.60..0.92" % [unlit_frac, unlit_total, std_total]):
			passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 6. Enemies & traps
# ---------------------------------------------------------------------------

static func _bfs_dist_from_edges(edges: Array, room_count: int) -> Array[int]:
	var adj: Array = []
	for _i in room_count:
		adj.append([])
	for e_v in edges:
		var e: Dictionary = e_v
		(adj[int(e["a"])] as Array).append(int(e["b"]))
		(adj[int(e["b"])] as Array).append(int(e["a"]))
	var dist: Array[int] = []
	dist.resize(room_count)
	dist.fill(-1)
	dist[0] = 0
	var queue: Array = [0]
	var head := 0
	while head < queue.size():
		var cur: int = int(queue[head])
		head += 1
		for nb in (adj[cur] as Array):
			if dist[int(nb)] == -1:
				dist[int(nb)] = dist[cur] + 1
				queue.append(int(nb))
	return dist


static func test_enemies_and_traps() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var gen := FacilityGenerator.new()
	for seed_v in [1234, 4242, 7777]:
		for fl in range(1, 16):
			var plan: Dictionary = gen.generate(seed_v, fl)
			var tag := "seed=%d floor=%d" % [seed_v, fl]
			var rooms: Array = plan["rooms"]
			var enemies: Array = plan["enemies"]
			var want_enemies := _expected_enemies(fl)
			if enemies.size() != want_enemies or enemies.size() > 10:
				failures.append("%s enemy count %d != %d (max 10)" % [tag, enemies.size(), want_enemies])
			var kinds: Dictionary = {}
			var enemy_names: Dictionary = {}
			for i in enemies.size():
				var ed: Dictionary = enemies[i]
				var kind: String = str(ed.get("kind", ""))
				kinds[kind] = int(kinds.get(kind, 0)) + 1
				if not ENEMY_KINDS.has(kind):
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
			for needed in ENEMY_KINDS:
				if int(kinds.get(needed, 0)) < 1:
					failures.append("%s missing enemy kind %s" % [tag, needed])
			# Five-kind extra rotation: every floor guarantees one of each kind; extras come from
			# a floor-rotated 5-kind cycle so counts differ by at most 1. At the 10-enemy cap
			# (floor 10+) the roster is exactly 2 of each kind.
			var k_min := 999
			var k_max := 0
			for kk2 in ENEMY_KINDS:
				var kc: int = int(kinds.get(kk2, 0))
				k_min = mini(k_min, kc)
				k_max = maxi(k_max, kc)
			if k_max - k_min > 1:
				failures.append("%s roster not balanced across 5 kinds (min %d max %d: %s)" % [tag, k_min, k_max, str(kinds)])
			if _expected_enemies(fl) == 10 and k_min != 2:
				failures.append("%s cap roster should be 2 of each kind at 10 enemies (%s)" % [tag, str(kinds)])
			if fl == 1 and k_min != 1:
				failures.append("%s floor 1 roster should be exactly 1 of each kind (%s)" % [tag, str(kinds)])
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
			# M5 spawn distance: enemies spawn at graph distance >= 2 from the start room (blast
			# rooms excluded); distance-1 rooms are only a fallback when no deeper room exists.
			var edist: Array[int] = _bfs_dist_from_edges(plan["edges"], rooms.size())
			var has_far_room := false
			for di in range(1, rooms.size()):
				if not blast_room_ids.has(di) and int(edist[di]) >= 2:
					has_far_room = true
					break
			for i in enemies.size():
				var ers2: Dictionary = enemies[i]
				var eroom2: int = int(ers2.get("room", -1))
				if eroom2 <= 0 or eroom2 >= rooms.size():
					continue
				var need_dist: int = 2 if has_far_room else 1
				if int(edist[eroom2]) < need_dist:
					failures.append("%s enemy %d (%s) spawned at BFS distance %d from start (room %d, need >= %d)" % [tag, i, str(ers2.get("kind", "")), int(edist[eroom2]), eroom2, need_dist])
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
	# Gloam spawn integration: dynamic GloamEnemy load/instantiate when the Enemies script is a
	# loadable BaseEnemy subclass, else LurkerEnemy fallback so the spawn is never lost.
	var fac_gloam_src: String = _source_text("res://scripts/level/facility.gd")
	var gloam_wiring_ok: bool = fac_gloam_src.find("GLOAM_ENEMY_PATH := \"res://scripts/enemies/gloam_enemy.gd\"") != -1 \
		and fac_gloam_src.find("elif kind == \"gloam\"") != -1 \
		and fac_gloam_src.find("_new_gloam_enemy()") != -1 \
		and fac_gloam_src.find("func _new_dynamic_enemy(") != -1 \
		and fac_gloam_src.find("enemy = LurkerEnemy.new()") != -1
	var gloam_note := "gloam_enemy.gd not on disk yet -> LurkerEnemy fallback path verified"
	var gloam_class_ok := true
	if ResourceLoader.exists("res://scripts/enemies/gloam_enemy.gd"):
		var gr: Resource = load("res://scripts/enemies/gloam_enemy.gd")
		if gr is Script and (gr as Script).can_instantiate():
			var gi: Variant = (gr as Script).new()
			gloam_class_ok = gi is BaseEnemy
			if gi is Node:
				(gi as Node).free()
			gloam_note = "gloam_enemy.gd loads as BaseEnemy" if gloam_class_ok else "gloam_enemy.gd is not a BaseEnemy -> LurkerEnemy fallback"
		else:
			gloam_note = "gloam_enemy.gd present but not compilable -> LurkerEnemy fallback"
	if _expect(failures, gloam_wiring_ok and gloam_class_ok, "Gloam spawn wiring/fallback invalid (%s)" % gloam_note):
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
		for fl in range(1, 16):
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
			# --- M5: enemy spawn distance, endless scaling (floors 1-15), early-floor fairness, lighting ---
			var m5_dist: Array[int] = _bfs_dist_from_edges(plan["edges"], rc_n)
			var m5_far_rooms := 0
			for m5_i in range(1, rc_n):
				if not blast_ids.has(m5_i) and int(m5_dist[m5_i]) >= 2:
					m5_far_rooms += 1
			if m5_far_rooms < 1:
				failures.append("%s no non-blast room at graph distance >= 2 from start" % tag)
			for ed_v4 in enemies:
				var ed4: Dictionary = ed_v4
				var m5_erid: int = int(ed4["room"])
				if m5_erid <= 0 or m5_erid >= rc_n:
					continue
				var m5_need: int = 2 if m5_far_rooms > 0 else 1
				if int(m5_dist[m5_erid]) < m5_need:
					failures.append("%s enemy %s spawned at BFS distance %d from start (room %d, need >= %d)" % [tag, str(ed4["name"]), int(m5_dist[m5_erid]), m5_erid, m5_need])
			var m5_exp_enemies: int = _expected_enemies(fl)
			if enemies.size() != m5_exp_enemies or enemies.size() > 10:
				failures.append("%s enemy count %d != clamped scaling %d (max 10)" % [tag, enemies.size(), m5_exp_enemies])
			var m5_kinds: Dictionary = {}
			for ed_k_v in enemies:
				var ed_k: Dictionary = ed_k_v
				var kk: String = str(ed_k.get("kind", ""))
				m5_kinds[kk] = int(m5_kinds.get(kk, 0)) + 1
			for k_need in ENEMY_KINDS:
				if int(m5_kinds.get(k_need, 0)) < 1:
					failures.append("%s roster missing guaranteed kind %s (%s)" % [tag, k_need, str(m5_kinds)])
			var m5_kmin := 999
			var m5_kmax := 0
			for kk5 in ENEMY_KINDS:
				var kc5: int = int(m5_kinds.get(kk5, 0))
				m5_kmin = mini(m5_kmin, kc5)
				m5_kmax = maxi(m5_kmax, kc5)
			if m5_kmax - m5_kmin > 1:
				failures.append("%s roster not balanced across 5 kinds at scaling (%s)" % [tag, str(m5_kinds)])
			if m5_exp_enemies == 10 and m5_kmin != 2:
				failures.append("%s cap roster should be 2 of each kind at 10 enemies (%s)" % [tag, str(m5_kinds)])
			var m5_req: int = int(plan["power_cells_required"])
			var m5_exp_cells: int = clampi(2 + _half_floor(fl), 2, 4)
			if m5_req != m5_exp_cells or m5_req < 2 or m5_req > 4:
				failures.append("%s power cell requirement %d != clamped scaling %d" % [tag, m5_req, m5_exp_cells])
			var m5_traps: Dictionary = {"blast_door": 0, "tripwire": 0, "vent": 0}
			for t5_v in (plan["traps"] as Array):
				var t5: Dictionary = t5_v
				var t5k: String = str(t5["kind"])
				m5_traps[t5k] = int(m5_traps.get(t5k, 0)) + 1
			if int(m5_traps["blast_door"]) != clampi(1 + int(floor(float(fl) / 3.0)), 1, 2) or int(m5_traps["blast_door"]) > 2:
				failures.append("%s blast door count %d out of clamped scaling" % [tag, int(m5_traps["blast_door"])])
			if int(m5_traps["tripwire"]) != clampi(1 + _half_floor(fl), 1, 4) or int(m5_traps["tripwire"]) > 4:
				failures.append("%s tripwire count %d out of clamped scaling" % [tag, int(m5_traps["tripwire"])])
			if int(m5_traps["vent"]) != clampi(1 + _half_floor(fl), 1, 4) or int(m5_traps["vent"]) > 4:
				failures.append("%s vent count %d out of clamped scaling" % [tag, int(m5_traps["vent"])])
			# Loot scaling + early-floor supply floor (batteries / research / scrap).
			var m5_loose: Dictionary = {}
			var m5_research := 0
			var m5_scrap := 0
			for ld5_v in (plan["loot"] as Array):
				var ld5: Dictionary = ld5_v
				var iid5: String = str(ld5.get("item_id", ""))
				m5_loose[iid5] = int(m5_loose.get(iid5, 0)) + 1
				if iid5 == "research_data":
					m5_research += int(ld5.get("count", 0))
				elif iid5 == "scrap":
					m5_scrap += int(ld5.get("count", 0))
			if int(m5_loose.get("battery_pack", 0)) != 3 + _half_floor(fl):
				failures.append("%s battery_pack stacks %d != %d" % [tag, int(m5_loose.get("battery_pack", 0)), 3 + _half_floor(fl)])
			if int(m5_loose.get("research_data", 0)) < 4 or int(m5_loose.get("research_data", 0)) > 9:
				failures.append("%s research_data stacks %d outside 4..9" % [tag, int(m5_loose.get("research_data", 0))])
			if int(m5_loose.get("scrap", 0)) < 4 or int(m5_loose.get("scrap", 0)) > 9:
				failures.append("%s scrap stacks %d outside 4..9" % [tag, int(m5_loose.get("scrap", 0))])
			for m5_it in ["keycard", "stun_baton", "motion_sensor"]:
				if int(m5_loose.get(m5_it, 0)) < 1 or int(m5_loose.get(m5_it, 0)) > 2:
					failures.append("%s %s count %d outside 1..2" % [tag, m5_it, int(m5_loose.get(m5_it, 0))])
			if int(m5_loose.get("walkie_talkie", 0)) != 1:
				failures.append("%s walkie_talkie count %d != 1" % [tag, int(m5_loose.get("walkie_talkie", 0))])
			var m5_batteries: int = int(m5_loose.get("battery_pack", 0))
			var m5_research_total: int = m5_research
			var m5_scrap_total: int = m5_scrap
			for cd5_v in (plan["caches"] as Array):
				var cd5: Dictionary = cd5_v
				for it5_v in (cd5.get("contents", []) as Array):
					var it5: Dictionary = it5_v
					var iid5b: String = str(it5.get("item_id", ""))
					if iid5b == "battery_pack":
						m5_batteries += int(it5.get("count", 0))
					elif iid5b == "research_data":
						m5_research_total += int(it5.get("count", 0))
					elif iid5b == "scrap":
						m5_scrap_total += int(it5.get("count", 0))
			if fl <= 3 and (m5_batteries < 4 or m5_research_total < 80 or m5_scrap_total < 30):
				failures.append("%s early-floor supplies too thin: batteries=%d research=%d scrap=%d" % [tag, m5_batteries, m5_research_total, m5_scrap_total])
			# Dark-corridor lighting budget stays coherent at every floor: hero = 1 shaft (1.05..1.55
			# energy, 8.8..12.2 m) + 2..3 weak lamps (0.42..0.85); start 1 small pool; standard <= 1
			# weak lamp (0.28..0.47, 2.7..3.6 m); total within budget.
			var m5_lcount: Dictionary = {}
			var m5_pools: Dictionary = {}
			for l5_v in (plan["lights"] as Array):
				var l5: Dictionary = l5_v
				var l5rid: int = int(l5.get("room", -1))
				m5_lcount[l5rid] = int(m5_lcount.get(l5rid, 0)) + 1
				if str(l5.get("kind", "")) == "pool":
					m5_pools[l5rid] = int(m5_pools.get(l5rid, 0)) + 1
					if not bool(l5.get("spot", false)) or float(l5.get("energy", 0.0)) < 1.05 or float(l5.get("energy", 0.0)) > 1.55:
						failures.append("%s hero pool shaft out of budget" % tag)
					if float(l5.get("range", 0.0)) < 8.8 or float(l5.get("range", 0.0)) > 12.2:
						failures.append("%s hero pool range %.1f out of 8.8..12.2" % [tag, float(l5.get("range", 0.0))])
				else:
					if bool(l5.get("spot", false)) or float(l5.get("energy", 0.0)) < 0.28 or float(l5.get("energy", 0.0)) > 0.85:
						failures.append("%s practical emitter out of budget (kind=%s energy=%.2f)" % [tag, str(l5.get("kind", "")), float(l5.get("energy", 0.0))])
					if float(l5.get("range", 0.0)) < 2.7 or float(l5.get("range", 0.0)) > 5.2:
						failures.append("%s practical range %.1f out of 2.7..5.2" % [tag, float(l5.get("range", 0.0))])
			for m5_li in rc_n:
				var m5_lr: Dictionary = rooms[m5_li]
				var m5_cnt: int = int(m5_lcount.get(m5_li, 0))
				if bool(m5_lr.get("is_hero", false)):
					if int(m5_pools.get(m5_li, 0)) != 1 or m5_cnt < 2 or m5_cnt > 3:
						failures.append("%s hero room %d light budget invalid (lights=%d pools=%d)" % [tag, m5_li, m5_cnt, int(m5_pools.get(m5_li, 0))])
				elif str(m5_lr.get("type", "")) == "start":
					if m5_cnt != 1:
						failures.append("%s start room light count %d != 1" % [tag, m5_cnt])
				elif m5_cnt > 1:
					failures.append("%s standard room %d has %d lights (> 1)" % [tag, m5_li, m5_cnt])
			if (plan["lights"] as Array).size() > rc_n + int(plan["hero_count"]) * 2:
				failures.append("%s total live lights %d exceed budget %d" % [tag, (plan["lights"] as Array).size(), rc_n + int(plan["hero_count"]) * 2])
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
		var env_node: WorldEnvironment = null
		var corridor_fixtures := 0
		var corridor_lens_overrides := 0
		var corridor_lens_max_emission := 0.0
		var corridor_glow_lights := 0
		var door_lamps := 0
		var door_paint_marks := 0
		var door_paint_emissive := 0
		var corridor_mesh_max_emission := 0.0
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
				# Corridor ceiling fixtures: dead lenses only (emissive override <= 0.035, never a
				# light). Audit every mesh under the Corridors container for stray emissive trims.
				var in_corridors := false
				var anc_c: Node = mi.get_parent()
				for _dc in 8:
					if anc_c == null:
						break
					if str(anc_c.name) == "Corridors":
						in_corridors = true
						break
					anc_c = anc_c.get_parent()
				if in_corridors:
					for s_c in mi.mesh.get_surface_count():
						var cm: Material = mi.get_active_material(s_c)
						if cm is BaseMaterial3D:
							var cbm := cm as BaseMaterial3D
							if cbm.emission_enabled:
								corridor_mesh_max_emission = maxf(corridor_mesh_max_emission, cbm.emission_energy_multiplier)
				var anc: Node = mi.get_parent()
				var under_corr_fixture := false
				for _d in 4:
					if anc == null:
						break
					if str(anc.name).begins_with("CorrFixture"):
						under_corr_fixture = true
						break
					anc = anc.get_parent()
				if under_corr_fixture:
					for s_i in mi.get_surface_override_material_count():
						var om := mi.get_surface_override_material(s_i)
						if om is StandardMaterial3D:
							corridor_lens_overrides += 1
							var sm := om as StandardMaterial3D
							if sm.emission_enabled:
								corridor_lens_max_emission = maxf(corridor_lens_max_emission, sm.emission_energy_multiplier)
			elif n is CollisionShape3D:
				shapes += 1
				if (n as CollisionShape3D).shape == null:
					failures.append("%s collision shape without resource (%s)" % [tag, str(n.name)])
			elif n is OmniLight3D or n is SpotLight3D:
				var any_l := n as Light3D
				if str(n.name).begins_with("CorrDyingLight") or str(n.name).begins_with("Corr"):
					# True darkness: corridors have ZERO live lights (no dying glimmer / CorrLamp).
					corridor_glow_lights += 1
					failures.append("%s corridor live light not allowed: %s" % [tag, str(n.name)])
				else:
					lights += 1
					if not any_l.has_meta("bunker_base_energy"):
						failures.append("%s practical light %s lacks flicker metadata" % [tag, str(n.name)])
					if any_l.light_energy > 2.25:
						failures.append("%s light %s too bright (%.2f)" % [tag, str(n.name), any_l.light_energy])
					if any_l.light_energy < 0.28:
						failures.append("%s light %s too dim to matter (%.2f)" % [tag, str(n.name), any_l.light_energy])
					if any_l is OmniLight3D and (any_l as OmniLight3D).omni_range > 5.2:
						failures.append("%s lamp %s range %.1f spills beyond a local pool" % [tag, str(n.name), (any_l as OmniLight3D).omni_range])
			elif n is WorldEnvironment:
				world_env += 1
				env_node = n as WorldEnvironment
			if str(n.name).begins_with("Landmark_"):
				landmark_nodes += 1
			if str(n.name).begins_with("CorrFixture"):
				corridor_fixtures += 1
			if str(n.name).begins_with("DoorLamp"):
				door_lamps += 1
			if str(n.name).begins_with("DoorPaintMark"):
				door_paint_marks += 1
				for dc in n.get_children():
					if dc is MeshInstance3D:
						var dpm := (dc as MeshInstance3D).material_override
						if dpm is BaseMaterial3D and (dpm as BaseMaterial3D).emission_enabled and (dpm as BaseMaterial3D).emission_energy_multiplier > 0.02:
							door_paint_emissive += 1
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
		# True darkness: the live lights are EXACTLY the plan's room lights; corridors have zero
		# live lights and only barely-visible dead fixture lenses (<= 0.035); doorway trims are
		# non-emissive paint marks.
		var expected_plan: int = (plan["lights"] as Array).size()
		if _expect(failures, lights == expected_plan and lights >= 1, "%s room live lights %d != plan lights %d" % [tag, lights, expected_plan]):
			passed += 1
		if _expect(failures, corridor_glow_lights == 0, "%s corridors must have ZERO live lights (found %d)" % [tag, corridor_glow_lights]):
			passed += 1
		if _expect(failures, corridor_fixtures > 0, "%s expected dead corridor ceiling fixtures" % tag):
			passed += 1
		if _expect(failures, corridor_lens_overrides > 0 and corridor_lens_max_emission <= 0.035 and corridor_lens_max_emission >= 0.01,
				"%s corridor fixture lens overrides %d max emission %.3f (must be barely-visible 0.01..0.035)" % [tag, corridor_lens_overrides, corridor_lens_max_emission]):
			passed += 1
		if _expect(failures, corridor_mesh_max_emission <= 0.035,
				"%s corridor mesh emission %.3f exceeds dead-lens cap 0.035 (glowing trim?)" % [tag, corridor_mesh_max_emission]):
			passed += 1
		if _expect(failures, door_lamps == 0 and door_paint_marks > 0 and door_paint_emissive == 0,
				"%s doorway trims: glowing DoorLamp=%d paintMarks=%d emissivePaint=%d" % [tag, door_lamps, door_paint_marks, door_paint_emissive]):
			passed += 1
		if _expect(failures, world_env == 1, "%s expected exactly one WorldEnvironment" % tag):
			passed += 1
		if env_node != null and env_node.environment != null:
			var env := env_node.environment
			if _expect(failures, env.ambient_light_energy >= 0.002 and env.ambient_light_energy <= 0.004,
					"%s ambient energy %.4f outside true-dark band 0.002..0.004" % [tag, env.ambient_light_energy]):
				passed += 1
			if _expect(failures, env.ambient_light_color.r <= 0.42 and env.ambient_light_color.g <= 0.42 and env.ambient_light_color.b <= 0.42,
					"%s ambient colour not neutral/dim (%s)" % [tag, str(env.ambient_light_color)]):
				passed += 1
			if _expect(failures, env.fog_enabled and env.fog_density >= 0.065 and env.fog_density <= 0.08,
					"%s fog density %.3f outside true-dark band 0.065..0.08" % [tag, env.fog_density]):
				passed += 1
			if _expect(failures, env.fog_light_energy >= 0.004 and env.fog_light_energy <= 0.02,
					"%s fog light energy %.3f outside true-dark band 0.004..0.02" % [tag, env.fog_light_energy]):
				passed += 1
			if _expect(failures, env.fog_light_color.r <= 0.06 and env.fog_light_color.g <= 0.06 and env.fog_light_color.b <= 0.06,
					"%s fog colour not dark (%s)" % [tag, str(env.fog_light_color)]):
				passed += 1
			if _expect(failures, env.background_color.r <= 0.0012 and env.background_color.g <= 0.0012 and env.background_color.b <= 0.0012,
					"%s background colour not true-black (%s)" % [tag, str(env.background_color)]):
				passed += 1
			if _expect(failures, env.glow_intensity <= 0.22 and env.glow_strength <= 0.5 and env.glow_bloom <= 0.03 and env.glow_hdr_threshold >= 1.1,
					"%s glow not reduced (%f/%f/%f/%f)" % [tag, env.glow_intensity, env.glow_strength, env.glow_bloom, env.glow_hdr_threshold]):
				passed += 1
			if _expect(failures, env.tonemap_exposure >= 0.95 and env.tonemap_exposure <= 1.05,
					"%s tonemap exposure %.3f outside 0.95..1.05" % [tag, env.tonemap_exposure]):
				passed += 1
		else:
			failures.append("%s WorldEnvironment has no Environment" % tag)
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


# ---------------------------------------------------------------------------
# 9. Hub layout constants (round mainframe collider + 8 ring spawns + terminal contract)
# ---------------------------------------------------------------------------

static func test_hub_layout() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	# Hub layout constants live in FacilityGenerator (pure class_name, no autoload dependency), so
	# this suite stays usable from static/pure contexts while hub.gd aliases the same values.
	var desk_r: float = FacilityGenerator.HUB_MAINFRAME_DESK_RADIUS
	var desk_h: float = FacilityGenerator.HUB_MAINFRAME_DESK_HEIGHT
	var core_r: float = FacilityGenerator.HUB_MAINFRAME_CORE_RADIUS
	var core_h: float = FacilityGenerator.HUB_MAINFRAME_CORE_HEIGHT
	var ring_r: float = FacilityGenerator.HUB_SPAWN_RING_RADIUS
	var ring_n: int = FacilityGenerator.HUB_SPAWN_RING_COUNT
	var model_h: float = FacilityGenerator.HUB_MAINFRAME_MODEL_HEIGHT
	# Round mainframe collider (M5 follow-up): desk ring ~2.5 m x 1.2 m + floor-to-ceiling spire
	# column ~1.15 m radius; the art GLB tower is ~5.0 m tall and the hub adds the 5.0..5.6 ceiling
	# junction so the spire meets the 5.6 m roof slab.
	if desk_r < 2.45 or desk_r > 2.55:
		failures.append("hub mainframe desk collider radius %.2f outside 2.45..2.55 m" % desk_r)
	if desk_h < 1.1 or desk_h > 1.2:
		failures.append("hub mainframe desk collider height %.2f outside 1.1..1.2 m" % desk_h)
	if core_r < 1.0 or core_r > 1.2 or core_r >= desk_r:
		failures.append("hub mainframe spire collider radius %.2f outside 1.0..1.2 m" % core_r)
	if core_h < 5.0 or core_h > 5.6 or core_h <= desk_h:
		failures.append("hub mainframe spire collider height %.2f not floor-to-ceiling (need 5.0..5.6 m)" % core_h)
	if model_h < 4.8 or model_h > 5.2:
		failures.append("hub mainframe model height %.2f outside ~5.0 m" % model_h)
	if core_h < model_h - 0.001:
		failures.append("hub mainframe spire collider %.2f shorter than the %.2f m model top" % [core_h, model_h])
	# 8 spawns on a 4.6..5.2 m ring leaving >= 2.7 m clear walk ring outside the desk collider.
	if ring_n != 8:
		failures.append("hub spawn ring count %d != 8" % ring_n)
	if ring_r < 4.6 or ring_r > 5.2:
		failures.append("hub spawn ring radius %.2f outside 4.6..5.2 m" % ring_r)
	if ring_r - desk_r < 2.7 - 0.001:
		failures.append("hub clear walk ring %.2f m < 2.7 m outside mainframe collider" % (ring_r - desk_r))
	if ring_r - desk_r - 0.35 < 2.3:
		failures.append("hub spawn ring leaves < 2.3 m after player capsule radius 0.35")
	passed += 6
	var spawns: Array = []
	for k2 in ring_n:
		var ang: float = TAU * float(k2) / float(ring_n)
		var dirv := Vector3(cos(ang), 0.0, sin(ang))
		var pos := dirv * ring_r + Vector3(0.0, 0.05, 0.0)
		if absf(pos.x) > 14.0 or absf(pos.z) > 11.0:
			failures.append("hub spawn %d at %s too close to the hall wall" % [k2, str(pos)])
		if Vector2(pos.x, pos.z).length() - desk_r < 2.7 - 0.001:
			failures.append("hub spawn %d overlaps the mainframe walk ring" % k2)
		for prev in spawns:
			if Vector2(pos.x - (prev as Vector3).x, pos.z - (prev as Vector3).z).length() < 2.5:
				failures.append("hub spawn %d too close to another spawn" % k2)
				break
		spawns.append(pos)
		passed += 1
	# Terminal contract: 6 defs, types/names/positions pinned; spawn ring clear of them.
	var expect := {
		"mic_calibration": {"name": "Mic Calibration", "pos": Vector3(-11.4, 0.0, -5.2)},
		"locker": {"name": "Chassis & Optic Locker", "pos": Vector3(-11.4, 0.0, 5.2)},
		"meta_progression": {"name": "Meta-Progression", "pos": Vector3(11.4, 0.0, -5.2)},
		"field_manual": {"name": "Field Manual", "pos": Vector3(11.4, 0.0, 5.2)},
		"descent_elevator": {"name": "Descent Elevator", "pos": Vector3(0.0, 0.0, -10.7)},
		"host_settings": {"name": "Host Console", "pos": Vector3(7.6, 0.0, -10.7)},
	}
	var defs: Array = FacilityGenerator.HUB_TERMINAL_DEFS
	if defs.size() != 6:
		failures.append("hub TERMINAL_DEFS has %d entries (expected 6)" % defs.size())
	var seen_types: Dictionary = {}
	for d_v in defs:
		var d: Dictionary = d_v
		var t: String = str(d.get("type", ""))
		seen_types[t] = true
		if not expect.has(t):
			failures.append("hub terminal unexpected type '%s'" % t)
			continue
		var ex: Dictionary = expect[t]
		if str(d.get("name", "")) != str(ex["name"]):
			failures.append("hub terminal %s name '%s' != '%s'" % [t, str(d.get("name", "")), str(ex["name"])])
		var dpos: Vector3 = d.get("pos", Vector3.ZERO)
		if not dpos.is_equal_approx(ex["pos"] as Vector3):
			failures.append("hub terminal %s position %s != %s" % [t, str(dpos), str(ex["pos"])])
		for sp_v in spawns:
			var sp: Vector3 = sp_v
			if Vector2(sp.x - dpos.x, sp.z - dpos.z).length() < 2.0:
				failures.append("hub spawn ring too close to terminal %s" % t)
				break
		passed += 1
	for et in expect.keys():
		if not seen_types.has(et):
			failures.append("hub terminal missing required type '%s'" % et)
	# Source-level contract for hub.gd (no compile/autoload dependency): the old sci-fi centre
	# identifiers are gone, the round mainframe GLB + colliders + art fallback + painted floor
	# markings + ring spawns are wired to the shared FacilityGenerator constants.
	var f: FileAccess = FileAccess.open("res://scripts/level/hub.gd", FileAccess.READ)
	if f == null:
		failures.append("hub.gd source not readable for static contract check")
	else:
		var src: String = f.get_as_text()
		for banned in ["PlatformRing", "BeaconOrb", "PedestalBlock", "DaisGlow", "glow_teal", "glow_amber", "glow_red", "teal_panel", "GuideLift", "GuideSide", "PlatformInlay", "AntennaMast"]:
			if src.find(banned) != -1:
				failures.append("hub.gd still references old sci-fi element '%s'" % banned)
		for needed_tok in ["hub_round_computer", "MainframeDeskBlock", "MainframeCoreBlock", "COMMAND MAINFRAME", "paint_amber", "FacilityGenerator.HUB_MAINFRAME_DESK_RADIUS", "FacilityGenerator.HUB_SPAWN_RING_RADIUS", "FacilityGenerator.HUB_MAINFRAME_MODEL_HEIGHT", "FacilityGenerator.HUB_TERMINAL_DEFS", "SPAWN_RING_COUNT", "CableTrunk", "MainframeCeilingJunction", "CeilingCollar", "TowerCable"]:
			if src.find(needed_tok) == -1:
				failures.append("hub.gd missing expected mainframe token '%s'" % needed_tok)
		passed += 1
	return _result(failures, passed)

# ---------------------------------------------------------------------------
# 10. World items rest on the ground (no floating pickup height)
# ---------------------------------------------------------------------------

static func test_world_item_ground() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var ground_y: float = FacilityGenerator.WORLD_ITEM_GROUND_Y
	if ground_y < 0.03 or ground_y > 0.09:
		failures.append("WORLD_ITEM_GROUND_Y %.3f outside ground band 0.03..0.09" % ground_y)
	passed += 1
	# Deterministic loot / cache / walkie plan positions are on the floor plane (y = 0).
	var gen := FacilityGenerator.new()
	for fl in [1, 2, 3]:
		var plan: Dictionary = gen.generate(1234, fl)
		for ld_v in (plan["loot"] as Array):
			var ld: Dictionary = ld_v
			var lp: Vector3 = ld["position"]
			if absf(lp.y) > 0.001:
				failures.append("floor %d loot %s plan y=%.3f not on the floor plane" % [fl, str(ld["item_id"]), lp.y])
		for cd_v in (plan["caches"] as Array):
			var cp: Vector3 = (cd_v as Dictionary)["position"]
			if absf(cp.y) > 0.001:
				failures.append("floor %d cache plan y=%.3f not on the floor plane" % [fl, cp.y])
		passed += 1
	# facility.gd `_build_items` spawns deterministic WorldItems at ITEM_GROUND_Y (not 0.45),
	# with a guarded hand-off to any ground-settle helper newer WorldItem revisions expose.
	var f: FileAccess = FileAccess.open("res://scripts/level/facility.gd", FileAccess.READ)
	if f == null:
		failures.append("facility.gd source not readable for ground-item contract check")
	else:
		var src: String = f.get_as_text()
		if src.find("const ITEM_GROUND_Y := FacilityGenerator.WORLD_ITEM_GROUND_Y") == -1:
			failures.append("facility.gd ITEM_GROUND_Y is not wired to FacilityGenerator.WORLD_ITEM_GROUND_Y")
		var i0: int = src.find("func _build_items()")
		var i1: int = src.find("func _build_enemies()", maxi(i0, 0))
		if i0 < 0 or i1 <= i0:
			failures.append("facility.gd _build_items block not found")
		else:
			var blk: String = src.substr(i0, i1 - i0)
			if blk.find("WorldItem.new()") == -1:
				failures.append("facility.gd _build_items no longer builds WorldItems")
			if blk.find("item.position = Vector3(pos.x, ITEM_GROUND_Y, pos.z)") == -1:
				failures.append("facility.gd _build_items does not spawn items at ground level")
			if blk.find("0.45") != -1:
				failures.append("facility.gd _build_items still references the old 0.45 floating height")
			if blk.find("settle") == -1 or blk.find("has_method") == -1:
				failures.append("facility.gd _build_items missing guarded WorldItem ground-settle hand-off")
		passed += 1
	return _result(failures, passed)

# ---------------------------------------------------------------------------
# 11. Dark-corridor lighting contract (user lighting direction)
# ---------------------------------------------------------------------------

static func _source_text(res_path: String) -> String:
	var f: FileAccess = FileAccess.open(res_path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


static func _fn_block(src: String, start_marker: String, end_marker: String) -> String:
	var i0: int = src.find(start_marker)
	if i0 < 0:
		return ""
	var i1: int = src.find(end_marker, i0 + start_marker.length())
	return src.substr(i0, (i1 - i0) if i1 > i0 else (src.length() - i0))


static func test_dark_lighting_contract() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	# Facility environment: true-darkness constants (ambient ~black, dark thick fog, muted glow).
	if _expect(failures, FacilityGenerator.FACILITY_AMBIENT_ENERGY >= 0.002 and FacilityGenerator.FACILITY_AMBIENT_ENERGY <= 0.004,
			"FACILITY_AMBIENT_ENERGY %.4f outside true-dark band 0.002..0.004" % FacilityGenerator.FACILITY_AMBIENT_ENERGY):
		passed += 1
	if _expect(failures, FacilityGenerator.FACILITY_AMBIENT_COLOR.r <= 0.42 and FacilityGenerator.FACILITY_AMBIENT_COLOR.g <= 0.42 and FacilityGenerator.FACILITY_AMBIENT_COLOR.b <= 0.42,
			"FACILITY_AMBIENT_COLOR not neutral/dim (%s)" % str(FacilityGenerator.FACILITY_AMBIENT_COLOR)):
		passed += 1
	if _expect(failures, FacilityGenerator.FACILITY_FOG_DENSITY >= 0.065 and FacilityGenerator.FACILITY_FOG_DENSITY <= 0.08,
			"FACILITY_FOG_DENSITY %.3f outside true-dark band 0.065..0.08" % FacilityGenerator.FACILITY_FOG_DENSITY):
		passed += 1
	if _expect(failures, FacilityGenerator.FACILITY_FOG_LIGHT_ENERGY >= 0.004 and FacilityGenerator.FACILITY_FOG_LIGHT_ENERGY <= 0.02,
			"FACILITY_FOG_LIGHT_ENERGY %.3f outside true-dark band 0.004..0.02" % FacilityGenerator.FACILITY_FOG_LIGHT_ENERGY):
		passed += 1
	if _expect(failures, FacilityGenerator.FACILITY_FOG_COLOR.r <= 0.06 and FacilityGenerator.FACILITY_FOG_COLOR.g <= 0.06 and FacilityGenerator.FACILITY_FOG_COLOR.b <= 0.06,
			"FACILITY_FOG_COLOR not dark (%s)" % str(FacilityGenerator.FACILITY_FOG_COLOR)):
		passed += 1
	if _expect(failures, FacilityGenerator.FACILITY_BG_COLOR.r <= 0.0012 and FacilityGenerator.FACILITY_BG_COLOR.g <= 0.0012 and FacilityGenerator.FACILITY_BG_COLOR.b <= 0.0012,
			"FACILITY_BG_COLOR not true-black (%s)" % str(FacilityGenerator.FACILITY_BG_COLOR)):
		passed += 1
	if _expect(failures, FacilityGenerator.FACILITY_GLOW_INTENSITY <= 0.22 and FacilityGenerator.FACILITY_GLOW_STRENGTH <= 0.5
			and FacilityGenerator.FACILITY_GLOW_BLOOM <= 0.03 and FacilityGenerator.FACILITY_GLOW_HDR_THRESHOLD >= 1.1,
			"facility glow settings not reduced (%.2f/%.2f/%.2f/%.2f)" % [FacilityGenerator.FACILITY_GLOW_INTENSITY, FacilityGenerator.FACILITY_GLOW_STRENGTH, FacilityGenerator.FACILITY_GLOW_BLOOM, FacilityGenerator.FACILITY_GLOW_HDR_THRESHOLD]):
		passed += 1
	var gen_src: String = _source_text("res://scripts/level/facility_generator.gd")
	var env_blk: String = _fn_block(gen_src, "func _make_environment()", "\n# ---")
	if env_blk == "":
		env_blk = _fn_block(gen_src, "func _make_environment()", "\nfunc ")
	if _expect(failures, env_blk != "", "generator _make_environment() not found"):
		passed += 1
		if _expect(failures, env_blk.find("env.ambient_light_energy = FACILITY_AMBIENT_ENERGY") != -1
				and env_blk.find("env.fog_density = FACILITY_FOG_DENSITY") != -1
				and env_blk.find("env.fog_light_energy = FACILITY_FOG_LIGHT_ENERGY") != -1
				and env_blk.find("env.tonemap_exposure = 1.0") != -1
				and env_blk.find("env.background_mode = Environment.BG_COLOR") != -1,
				"generator _make_environment() does not apply the dark facility overrides"):
			passed += 1
	# Corridors: ZERO live lights (no CorrDyingLight / CorrLamp), dead ceiling fixtures only.
	var corr_blk: String = _fn_block(gen_src, "func _build_corridor(", "\nfunc ")
	if _expect(failures, corr_blk != "", "generator _build_corridor() not found"):
		passed += 1
		if _expect(failures, corr_blk.find("SpotLight3D.new") == -1
				and corr_blk.find("OmniLight3D.new") == -1
				and corr_blk.find("CorrDyingLight") == -1 and corr_blk.find("CorrLamp") == -1
				and corr_blk.find("dead_lens") != -1 and corr_blk.find("dim_lens") != -1
				and gen_src.find("CorrDyingLight") == -1
				and gen_src.find("_corridor_is_live") == -1,
				"corridor builder must create zero live lights (dead lenses only, no CorrDyingLight)"):
			passed += 1
	# Doorway glow strips converted to non-emissive worn paint marks.
	if _expect(failures, gen_src.find("DoorLamp") == -1 and gen_src.find("DoorPaintMark") != -1
			and gen_src.find("Vector3(0.34, 0.05, 0.025), gmat") != -1,
			"doorway frames still contain glowing DoorLamp strips"):
		passed += 1
	# Interactables keep small local glows (modest energy / range, not whole-room fill).
	var fac_src: String = _source_text("res://scripts/level/facility.gd")
	if _expect(failures, fac_src.find("_light.light_energy = 0.42") != -1 and fac_src.find("_light.omni_range = 3.4") != -1
			and fac_src.find("_base_energy = 0.42") != -1 and fac_src.find("_base_energy = 0.47") != -1
			and fac_src.find("_base_energy = 0.54") != -1,
			"facility elevator local glow not in modest 0.42..0.54 / 3.4 m band"):
		passed += 1
	var cache_src: String = _source_text("res://scripts/level/supply_cache.gd")
	if _expect(failures, cache_src.find("_light.light_energy = 0.5") != -1 and cache_src.find("_light.omni_range = 3.2") != -1
			and cache_src.find("0.50 + 0.06 * wave") != -1,
			"supply cache local glow not in modest 0.44..0.56 / 3.2 m band"):
		passed += 1
	var console_src: String = _source_text("res://scripts/items/coop_console.gd")
	if _expect(failures, console_src.find("const ACCENT_LIGHT_BASE := 0.42") != -1
			and console_src.find("const ACCENT_LIGHT_WAVE := 0.06") != -1
			and console_src.find("const ACCENT_LIGHT_RANGE := 3.4") != -1,
			"co-op console local glow not in modest 0.36..0.48 / 3.4 m band"):
		passed += 1
	return _result(failures, passed)

# ---------------------------------------------------------------------------
# 12. Floating world-tag policy: no facility tags; hub/airlock console + sign tags only
# ---------------------------------------------------------------------------

static func _count_sub(src: String, needle: String) -> int:
	var n := 0
	var i: int = src.find(needle)
	while i != -1:
		n += 1
		i = src.find(needle, i + needle.length())
	return n


static func test_floating_label_policy() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	# Facility: zero level-owned floating tags (elevator name/status, co-op sync hint sign, cache
	# tag). Local glows and prompts remain.
	var fac_src: String = _source_text("res://scripts/level/facility.gd")
	if _expect(failures, fac_src.find("Label3D") == -1 and fac_src.find("_add_label") == -1
			and fac_src.find("_console_labels") == -1 and fac_src.find("ElevatorName") == -1
			and fac_src.find("ElevatorStatus") == -1 and fac_src.find("_Hint\"") == -1
			and fac_src.find("CO-OP SYNC\\nPRESS BOTH") == -1,
			"facility.gd still creates floating Label3D world tags"):
		passed += 1
	if _expect(failures, fac_src.find("ElevatorLight") != -1 and fac_src.find("get_interact_prompt(") != -1
			and fac_src.find("CoopConsole.new()") != -1 and fac_src.find("SupplyCache.new()") != -1,
			"facility.gd must keep elevator local glow, interact prompts and console/cache spawns"):
		passed += 1
	var cache_src: String = _source_text("res://scripts/level/supply_cache.gd")
	if _expect(failures, cache_src.find("Label3D") == -1 and cache_src.find("CacheLabel") == -1
			and cache_src.find("SUPPLY CACHE") == -1 and cache_src.find("_label") == -1,
			"supply_cache.gd still has the floating cache label"):
		passed += 1
	if _expect(failures, cache_src.find("func set_opened(") != -1 and cache_src.find("func get_interact_prompt(") != -1
			and cache_src.find("CacheLight") != -1 and cache_src.find("_apply_opened_visuals") != -1,
			"supply_cache.gd must keep crate visuals, local glow, prompt and opened state"):
		passed += 1
	var gen_src: String = _source_text("res://scripts/level/facility_generator.gd")
	if _expect(failures, gen_src.find("Label3D") == -1, "facility_generator.gd must not create Label3D tags"):
		passed += 1
	# Hub terminals + airlock terminals keep NameLabel & HintLabel via HubTerminal (2 per terminal).
	var term_src: String = _source_text("res://scripts/level/hub_terminal.gd")
	if _expect(failures, _count_sub(term_src, "Label3D.new()") == 2 and term_src.find("\"NameLabel\"") != -1
			and term_src.find("\"HintLabel\"") != -1,
			"hub_terminal.gd must keep NameLabel + HintLabel (2 Label3D per console)"):
		passed += 1
	if _expect(failures, FacilityGenerator.HUB_TERMINAL_DEFS.size() == 6,
			"hub must still define 6 terminal defs (6 consoles x 2 tags)"):
		passed += 1
	# Hub: 12 console tags + 11 old environmental labels + 6 briefing CRT labels + 4 resource
	# board labels = 33 world Label3D nodes total.
	var hub_src: String = _source_text("res://scripts/level/hub.gd")
	if _expect(failures, _count_sub(hub_src, "Label3D.new()") == 1 and _count_sub(hub_src, "_add_label(") - 1 == 8
			and hub_src.find("HubTerminal.new()") != -1,
			"hub.gd label creation changed: Label3D.new=%d _add_label calls=%d" % [_count_sub(hub_src, "Label3D.new()"), _count_sub(hub_src, "_add_label(") - 1]):
		passed += 1
	var hub_tokens_ok := true
	for tok in ["\"MainframeLabel\"", "\"LiftSign\"", "\"SignTitle\"", "\"SignSub\"", "\"SignNote\"", "\"WallSignW\"", "\"WallSignE\"", "\"GenSign\""]:
		if hub_src.find(tok) == -1:
			hub_tokens_ok = false
	if _expect(failures, hub_tokens_ok, "hub.gd missing mainframe plaque / banner / wall / lift signage labels"):
		passed += 1
	var hub_screen_tokens_ok := true
	for tok in ["HubBriefingScreen", "HubResourceBoard", "INFO_SCREENS.build_briefing", "INFO_SCREENS.build_resource_board", "INFO_SCREEN_LINK.new()", "_connect_info_screen_link"]:
		if hub_src.find(tok) == -1:
			hub_screen_tokens_ok = false
	if _expect(failures, hub_screen_tokens_ok and INFO_SCREENS.BRIEFING_LABEL_NAMES.size() == 6 and INFO_SCREENS.RESOURCE_LABEL_NAMES.size() == 4,
			"hub.gd missing info-screen builders or label policy totals (expect 33 hub labels = 12+11+6+4)"):
		passed += 1
	# Airlock: 6 console tags + 3 old environmental/status labels + 4 resource-screen labels = 13.
	var air_src: String = _source_text("res://scripts/level/airlock.gd")
	var td0: int = air_src.find("const TERMINAL_DEFS := [")
	var td1: int = air_src.find("]", td0) if td0 != -1 else -1
	var air_defs: int = _count_sub(air_src.substr(td0, maxi(0, td1 - td0)), "\"type\":") if td0 != -1 and td1 > td0 else 0
	if _expect(failures, _count_sub(air_src, "Label3D.new()") == 1 and _count_sub(air_src, "_add_label(") - 1 == 3
			and air_src.find("HubTerminal.new()") != -1 and air_defs == 3
			and air_src.find("\"vending\"") != -1 and air_src.find("\"ready_check\"") != -1 and air_src.find("\"host_override\"") != -1,
			"airlock.gd must keep 3 HubTerminal consoles + 3 environmental/status labels (Label3D.new=%d calls=%d defs=%d)" % [_count_sub(air_src, "Label3D.new()"), _count_sub(air_src, "_add_label(") - 1, air_defs]):
		passed += 1
	if _expect(failures, air_src.find("\"HatchSign\"") != -1 and air_src.find("\"StatusLabel\"") != -1 and air_src.find("\"UplinkNote\"") != -1,
			"airlock.gd missing hatch sign / status panel / uplink note labels"):
		passed += 1
	if _expect(failures, air_src.find("AirlockResourceScreen") != -1 and air_src.find("INFO_SCREENS.build_resource_board") != -1
			and air_src.find("INFO_SCREEN_LINK.new()") != -1 and air_src.find("_connect_info_screen_link") != -1,
			"airlock.gd missing resource-screen wiring (expect 13 airlock labels = 6+3+4)"):
		passed += 1
	return _result(failures, passed)

# ---------------------------------------------------------------------------
# 13. Milestone 6.5 world animation (deterministic motion, rig nodes, bounds, wiring)
# ---------------------------------------------------------------------------

static func _load_model_scene(id: String) -> Node3D:
	var path: String = "res://assets/models/%s.glb" % id
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	if not (res is PackedScene):
		return null
	var n: Variant = (res as PackedScene).instantiate()
	return n as Node3D if n is Node3D else null


static func _simulate_world_motion(seconds: float, dt: float) -> Dictionary:
	var t := 0.0
	var reels: Array[float] = []
	reels.resize(WORLD_ANIM.REEL_COUNT)
	for k in WORLD_ANIM.REEL_COUNT:
		reels[k] = 0.0
	var fly: Array[float] = []
	fly.resize(WORLD_ANIM.FLYWHEEL_SPEEDS.size())
	for k in fly.size():
		fly[k] = 0.0
	var steps: int = int(round(seconds / dt))
	for _i in steps:
		t += dt
		for k in WORLD_ANIM.REEL_COUNT:
			reels[k] = WORLD_ANIM.spin_step(reels[k], WORLD_ANIM.reel_omega(k, t), dt)
		for k in fly.size():
			fly[k] = WORLD_ANIM.spin_step(fly[k], WORLD_ANIM.flywheel_omega(k, t), dt)
	return {
		"t": t,
		"reels": reels,
		"fly": fly,
		"dish_yaw": WORLD_ANIM.dish_yaw(t),
		"dish_pitch": WORLD_ANIM.dish_pitch(t),
	}


static func test_world_animation() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	# --- 1. Pure deterministic motion helpers over simulated frames --------------------------
	var run_a: Dictionary = _simulate_world_motion(2.0, 1.0 / 30.0)
	var run_b: Dictionary = _simulate_world_motion(2.0, 1.0 / 30.0)
	if _expect(failures, JSON.stringify(run_a) == JSON.stringify(run_b), "world animation simulation is not deterministic"):
		passed += 1
	var reels: Array = run_a["reels"] as Array
	var moved := 0
	var pos_dir := 0
	var neg_dir := 0
	var max_w := 0.0
	var min_w := 999.0
	var angles_ok := true
	for k in WORLD_ANIM.REEL_COUNT:
		if absf(float(reels[k])) > 0.0001:
			moved += 1
		var w: float = WORLD_ANIM.reel_omega(k, 1.7)
		if w > 0.0:
			pos_dir += 1
		else:
			neg_dir += 1
		max_w = maxf(max_w, absf(w))
		min_w = minf(min_w, absf(w))
		if absf(float(reels[k])) > PI + 0.0001:
			angles_ok = false
	if _expect(failures, moved == 12, "only %d/12 tape reels moved over simulated frames" % moved):
		passed += 1
	if _expect(failures, pos_dir >= 3 and neg_dir >= 3, "tape reel spin directions not varied (%d+/%d-)" % [pos_dir, neg_dir]):
		passed += 1
	if _expect(failures, max_w >= 1.25 and min_w > 0.05 and max_w <= 2.2, "tape reel speed band %.2f..%.2f not varied capstan range" % [min_w, max_w]):
		passed += 1
	if _expect(failures, angles_ok, "reel angle drifted outside [-PI, PI]"):
		passed += 1
	# Easing: a cautious reel's speed oscillates meaningfully over ~30 s but never reverses or stops.
	var w_a: float = WORLD_ANIM.reel_omega(2, 0.0)
	var w_min := 99.0
	var w_max := -99.0
	var w_sign_ok := true
	for i in 600:
		var wt: float = WORLD_ANIM.reel_omega(2, float(i) * 0.05)
		w_min = minf(w_min, wt)
		w_max = maxf(w_max, wt)
		if signf(wt) != signf(w_a) or absf(wt) < 0.05:
			w_sign_ok = false
	if _expect(failures, w_sign_ok and (w_max - w_min) >= absf(w_a) * 0.4,
			"cautious reel easing missing/not gentle (%.3f..%.3f)" % [w_min, w_max]):
		passed += 1
	# Flywheels: 4 slots move, alternate direction, bounded.
	var fly: Array = run_a["fly"] as Array
	var fly_moved := 0
	var fly_dirs_ok := true
	for k in fly.size():
		if absf(float(fly[k])) > 0.01:
			fly_moved += 1
		var fw: float = WORLD_ANIM.flywheel_omega(k, 0.9)
		if not is_finite(fw) or absf(fw) < 1.0 or absf(fw) > 3.5:
			fly_dirs_ok = false
		if k >= 1 and signf(fw) == signf(WORLD_ANIM.flywheel_omega(k - 1, 0.9)) and k % 2 == 1:
			fly_dirs_ok = false
	if _expect(failures, fly_moved == 4, "only %d/4 generator flywheels moved" % fly_moved):
		passed += 1
	if _expect(failures, fly_dirs_ok, "flywheel speeds/directions out of range"):
		passed += 1
	# Dish scan: bounded yaw/pitch, non-zero motion.
	if _expect(failures, absf(WORLD_ANIM.dish_yaw(0.0)) < 0.0001 and absf(WORLD_ANIM.dish_yaw(9.0)) > 0.05
			and absf(WORLD_ANIM.dish_yaw(100.0)) <= 0.55 + 0.0001 and absf(WORLD_ANIM.dish_pitch(100.0)) <= 0.10 + 0.0001,
			"signal dish scan curve unbounded or static"):
		passed += 1
	# Elevator / lift ring: unlocked spins faster than armed, faster than locked; hatch states too.
	var r_lock: float = WORLD_ANIM.lift_ring_omega(false, false)
	var r_arm: float = WORLD_ANIM.lift_ring_omega(false, true)
	var r_open: float = WORLD_ANIM.lift_ring_omega(true, false)
	if _expect(failures, r_lock > 0.05 and r_arm > r_lock and r_open > r_arm,
			"lift ring speed states not escalating (%.2f/%.2f/%.2f)" % [r_lock, r_arm, r_open]):
		passed += 1
	var h_wait: float = WORLD_ANIM.hatch_ring_omega("waiting", false)
	var h_ready: float = WORLD_ANIM.hatch_ring_omega("ready", false)
	var h_dep: float = WORLD_ANIM.hatch_ring_omega("ready", true)
	var h_ovr: float = WORLD_ANIM.hatch_ring_omega("override", false)
	if _expect(failures, h_wait > 0.05 and h_ready > h_wait and h_dep > h_ready and h_ovr > h_wait,
			"airlock hatch ring state speeds invalid (%.2f/%.2f/%.2f/%.2f)" % [h_wait, h_ready, h_dep, h_ovr]):
		passed += 1
	# --- 2. Cache hinge lid opening curve (closed -> open in ~0.42 s, resettable) ------------
	var mid_angle: float = WORLD_ANIM.lid_angle(0.21)
	var monotonic := true
	var prev_angle := 0.0
	for i in 26:
		var el: float = float(i) * 0.02
		var ang: float = WORLD_ANIM.lid_angle(el)
		if ang > prev_angle + 0.00001 or ang < WORLD_ANIM.LID_OPEN_ANGLE - 0.00001:
			monotonic = false
		prev_angle = ang
	if _expect(failures, is_zero_approx(WORLD_ANIM.lid_angle(0.0)) and mid_angle < -0.5 and mid_angle > WORLD_ANIM.LID_OPEN_ANGLE
			and monotonic and is_equal_approx(WORLD_ANIM.lid_angle(WORLD_ANIM.LID_OPEN_SECONDS), WORLD_ANIM.LID_OPEN_ANGLE)
			and is_equal_approx(WORLD_ANIM.lid_angle(5.0), WORLD_ANIM.LID_OPEN_ANGLE),
			"cache lid curve not a 0..-1.25 monotonic open over %.2f s" % WORLD_ANIM.LID_OPEN_SECONDS):
		passed += 1
	if _expect(failures, WORLD_ANIM.LID_OPEN_SECONDS >= 0.35 and WORLD_ANIM.LID_OPEN_SECONDS <= 0.5
			and WORLD_ANIM.PRIMITIVE_LID_OPEN_ANGLE < -1.0, "cache lid timing/fallback angle out of spec"):
		passed += 1
	# --- 3. Console pulse / press bounds -----------------------------------------------------
	var pad_lo := 9.0
	var pad_hi := -9.0
	var orb_lo := 9.0
	var orb_hi := -9.0
	var beac_lo := 9.0
	var beac_hi := -9.0
	for i in 180:
		var t: float = float(i) * 0.05
		for online in [false, true]:
			var pf0: float = WORLD_ANIM.console_pad_factor(t, 0.37, bool(online))
			var pf1: float = WORLD_ANIM.console_pad_factor(t, 0.37, bool(online), true)
			var of: float = WORLD_ANIM.console_orb_factor(t, 0.37, bool(online))
			var bf: float = WORLD_ANIM.console_beacon_factor(t, 0.37, bool(online))
			pad_lo = minf(pad_lo, minf(pf0, pf1))
			pad_hi = maxf(pad_hi, maxf(pf0, pf1))
			orb_lo = minf(orb_lo, of)
			orb_hi = maxf(orb_hi, of)
			beac_lo = minf(beac_lo, bf)
			beac_hi = maxf(beac_hi, bf)
	if _expect(failures, pad_lo >= 0.90 and pad_hi <= 1.10 and pad_hi - pad_lo > 0.1
			and orb_lo >= 0.92 and orb_hi <= 1.08 and beac_lo >= 0.85 and beac_hi <= 1.15,
			"console pulse bounds invalid pad %.2f..%.2f orb %.2f..%.2f beacon %.2f..%.2f" % [pad_lo, pad_hi, orb_lo, orb_hi, beac_lo, beac_hi]):
		passed += 1
	if _expect(failures, is_zero_approx(WORLD_ANIM.press_dip(0.0)) and is_zero_approx(WORLD_ANIM.press_dip(WORLD_ANIM.PRESS_DURATION))
			and WORLD_ANIM.press_dip(WORLD_ANIM.PRESS_DURATION * 0.5) < -0.02 and WORLD_ANIM.press_dip(0.1) >= -WORLD_ANIM.PRESS_DEPTH - 0.0001,
			"console press dip curve invalid"):
		passed += 1
	# --- 4. Real art GLB rig nodes exist and the deterministic curves move them --------------
	var hub_model := _load_model_scene("hub_round_computer")
	if _expect(failures, hub_model != null, "hub_round_computer.glb missing for animation rig check"):
		passed += 1
		if hub_model != null:
			var found := 0
			var z_moved := 0
			var rest_ok := true
			for k in WORLD_ANIM.REEL_COUNT:
				var rn := hub_model.find_child("TapeReel_%d" % k, true, false) as Node3D
				if rn == null:
					continue
				found += 1
				var base := rn.rotation
				if absf(base.z) > 0.0001:
					rest_ok = false
				rn.rotation = Vector3(base.x, base.y, base.z + float(reels[k]))
				if absf(rn.rotation.z - base.z) > 0.0001 and absf(rn.rotation.x - base.x) < 0.0001 and absf(rn.rotation.y - base.y) < 0.0001:
					z_moved += 1
				rn.rotation = base
			if _expect(failures, found == 12 and z_moved == 12 and rest_ok,
					"mainframe tape reels: found %d/12, moved %d/12, rest_z_zero=%s" % [found, z_moved, str(rest_ok)]):
				passed += 1
			hub_model.free()
	var dish_model := _load_model_scene("hub_signal_dish")
	if _expect(failures, dish_model != null, "hub_signal_dish.glb missing for animation rig check"):
		passed += 1
		if dish_model != null:
			var rotor := dish_model.find_child("Dish_Rotor", true, false) as Node3D
			if _expect(failures, rotor != null, "hub_signal_dish.glb missing Dish_Rotor rig pivot"):
				passed += 1
				var d0 := rotor.rotation
				rotor.rotation = Vector3(d0.x + WORLD_ANIM.dish_pitch(3.2), d0.y + WORLD_ANIM.dish_yaw(3.2), d0.z)
				if _expect(failures, absf(rotor.rotation.y - d0.y) > 0.05 and absf(rotor.rotation.x - d0.x) > 0.01,
						"signal dish rotor did not scan on X/Y"):
					passed += 1
				rotor.rotation = d0
			dish_model.free()
	var gen_model := _load_model_scene("hub_generator")
	if _expect(failures, gen_model != null, "hub_generator.glb missing for animation rig check"):
		passed += 1
		if gen_model != null:
			var fw_l := gen_model.find_child("Generator_Flywheel_L", true, false) as Node3D
			var fw_r := gen_model.find_child("Generator_Flywheel_R", true, false) as Node3D
			var fw_ok: bool = fw_l != null and fw_r != null
			if fw_ok:
				var bl := fw_l.rotation
				# Two hub generators consume indices 0..3; each GLB instance carries L/R.
				fw_l.rotation = Vector3(bl.x + float(fly[0]), bl.y, bl.z)
				fw_r.rotation = Vector3((fw_r.rotation.x) + float(fly[1]), fw_r.rotation.y, fw_r.rotation.z)
				fw_ok = absf(fw_l.rotation.x - bl.x) > 0.01 and absf(fw_r.rotation.x) > 0.01
			if _expect(failures, fw_ok, "generator flywheel rig pivots missing or not spinning on local X"):
				passed += 1
			gen_model.free()
	var arch_model := _load_model_scene("elevator_arch")
	if _expect(failures, arch_model != null, "elevator_arch.glb missing for animation rig check"):
		passed += 1
		if arch_model != null:
			var ering := arch_model.find_child("Elevator_Ring", true, false) as Node3D
			var ebl := arch_model.find_child("Elevator_Beacon_L", true, false) as Node3D
			var ebr := arch_model.find_child("Elevator_Beacon_R", true, false) as Node3D
			if _expect(failures, ering != null and ebl != null and ebr != null, "elevator_arch.glb missing ring/beacon rig pivots"):
				passed += 1
				var rb := ering.rotation
				var spun: float = WORLD_ANIM.spin_step(0.0, WORLD_ANIM.lift_ring_omega(true, false), 0.5)
				ering.rotation = Vector3(rb.x, rb.y, rb.z + spun)
				if _expect(failures, absf(ering.rotation.z - rb.z) > 0.1, "elevator ring did not spin on local Z"):
					passed += 1
				ering.rotation = rb
			arch_model.free()
	var cache_model := _load_model_scene("supply_cache")
	if _expect(failures, cache_model != null, "supply_cache.glb missing for animation rig check"):
		passed += 1
		if cache_model != null:
			var lid := cache_model.find_child("Cache_Lid", true, false) as Node3D
			if _expect(failures, lid != null, "supply_cache.glb missing Cache_Lid hinge rig pivot"):
				passed += 1
				var hinge_ok: bool = lid.position.distance_to(Vector3(0.0, 0.665, 0.405)) < 0.05
				var lr := lid.rotation
				lid.rotation.x = mid_angle
				if _expect(failures, hinge_ok and is_zero_approx(lr.x) and absf(lid.rotation.x - mid_angle) < 0.0001,
						"cache lid hinge position/rotation mismatch"):
					passed += 1
				lid.rotation = lr
			cache_model.free()
	# --- 5. Flicker bounded (ArtAtmosphere + gentle mainframe pool flicker) -----------------
	var atmo_path := "res://scripts/art/atmosphere.gd"
	if ResourceLoader.exists(atmo_path):
		var atmo_res: Resource = load(atmo_path)
		if atmo_res is Script:
			var atmo: Script = atmo_res as Script
			var fmin := 9.0
			var fmax := -9.0
			var f_ok := true
			for k_v in [0.08, 0.2, 0.42]:
				for sd in [19, 777, 931, 932, 4242]:
					for i in 240:
						var fm: Variant = atmo.call("flicker_multiplier", float(i) * 0.05, int(sd), float(k_v))
						if fm is float or fm is int:
							var f: float = float(fm)
							fmin = minf(fmin, f)
							fmax = maxf(fmax, f)
							if f < 0.15 or f > 1.06:
								f_ok = false
			if _expect(failures, f_ok and fmin < 0.7 and fmax <= 1.06, "practical light flicker unbounded (%.2f..%.2f)" % [fmin, fmax]):
				passed += 1
	# --- 6. Source wiring contract across owned level scripts --------------------------------
	var hub_src: String = _source_text("res://scripts/level/hub.gd")
	var hub_tokens_ok := true
	for tok in ["world_anim.gd", "TapeReel_", "Dish_Rotor", "Generator_Flywheel_L", "Generator_Flywheel_R", "Elevator_Ring", "Elevator_Beacon_L", "Elevator_Beacon_R", "_add_mf_mat", "reel_omega", "flywheel_omega", "_register_flicker(mf_pool_a", "_register_flicker(mf_pool_b"]:
		if hub_src.find(tok) == -1:
			hub_tokens_ok = false
			failures.append("hub.gd missing animation wiring token '%s'" % tok)
	if _expect(failures, hub_tokens_ok, "hub.gd animation wiring incomplete"):
		passed += 1
	var fac_src: String = _source_text("res://scripts/level/facility.gd")
	var fac_tokens_ok := true
	for tok in ["world_anim.gd", "Elevator_Ring", "Elevator_Beacon_L", "lift_ring_omega", "_collect_console_anim", "_trigger_console_press", "console_pad_factor", "console_beacon_factor", "press_dip", "CoopConsole.ART_PAD_ONLINE", "_animate_console_visuals", "get_art_emissive_materials"]:
		if fac_src.find(tok) == -1:
			fac_tokens_ok = false
			failures.append("facility.gd missing animation wiring token '%s'" % tok)
	if _expect(failures, fac_tokens_ok, "facility.gd animation wiring incomplete"):
		passed += 1
	var cache_src: String = _source_text("res://scripts/level/supply_cache.gd")
	if _expect(failures, cache_src.find("world_anim.gd") != -1 and cache_src.find("lid_open_progress") != -1
			and cache_src.find("Cache_Lid") != -1 and cache_src.find("_lid_animating") != -1
			and cache_src.find("is_lid_animating") != -1 and cache_src.find("set_opened") != -1
			and cache_src.find("_snap_lid_open") != -1 and cache_src.find("Label3D") == -1,
			"supply_cache.gd lid animation wiring incomplete or label returned"):
		passed += 1
	var air_src: String = _source_text("res://scripts/level/airlock.gd")
	if _expect(failures, air_src.find("world_anim.gd") != -1 and air_src.find("Elevator_Ring") != -1
			and air_src.find("Elevator_Beacon_L") != -1 and air_src.find("hatch_ring_omega") != -1
			and air_src.find("_collect_hatch_art") != -1 and air_src.find("_hatch_ring_speed") != -1
			and _count_sub(air_src, "_add_label(") - 1 == 3,
			"airlock.gd hatch ring/beacon wiring incomplete or label count changed"):
		passed += 1
	var term_src: String = _source_text("res://scripts/level/hub_terminal.gd")
	if _expect(failures, term_src.find("absi(hash(terminal_type))") != -1 and term_src.find("_screen_mat.emission_energy_multiplier") != -1
			and _count_sub(term_src, "Label3D.new()") == 2,
			"hub_terminal.gd pulse phase/screen shimmer wiring incomplete or console labels changed"):
		passed += 1
	var gen_src2: String = _source_text("res://scripts/level/facility_generator.gd")
	if _expect(failures, gen_src2.find("bunker_pulse_speed") != -1 and gen_src2.find("0.06") != -1
			and gen_src2.find("CorrDyingLight") == -1 and gen_src2.find("Label3D") == -1
			and gen_src2.find("FACILITY_AMBIENT_ENERGY := 0.0035") != -1
			and gen_src2.find("DoorPaintMark") != -1,
			"generator gentle pool pulse / true-dark corridor policy wiring missing"):
		passed += 1
	# --- 7. Animation never alters deterministic floor plans ----------------------------------
	var gen := FacilityGenerator.new()
	var plan_a: Dictionary = gen.generate(4242, 4)
	var plan_b: Dictionary = gen.generate(4242, 4)
	var _ignored_sim: Dictionary = _simulate_world_motion(1.5, 1.0 / 30.0)
	var plan_c: Dictionary = gen.generate(4242, 4)
	if _expect(failures, JSON.stringify(plan_a) == JSON.stringify(plan_b) and JSON.stringify(plan_a) == JSON.stringify(plan_c),
			"floor plan changed after simulated world animation frames"):
		passed += 1
	return _result(failures, passed)

# ---------------------------------------------------------------------------
# 14. Milestone 6.5 Level / Hub / Airlock audio phase
# ---------------------------------------------------------------------------

static func _simulate_level_audio_events(seed_value: int, floor_num: int, tag: String, min_gap: float, max_gap: float, seconds: float, dt: float) -> Dictionary:
	var la = LEVEL_AUDIO.new()
	la.arm_ambience(seed_value, floor_num, tag, min_gap, max_gap)
	var picks: Array[String] = []
	var steps: int = int(round(seconds / dt))
	for _i in steps:
		var due: int = la.tick_ambience(dt)
		for _j in due:
			picks.append(la.next_ambient_variant("amb_drip", 3))
	var times: Array[float] = la.get_ambient_event_times()
	var out := {"times": times, "picks": picks, "fired": la.get_ambient_events_fired()}
	la.shutdown()
	return out


static func test_level_audio() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	# --- 1. Registry: every used id exists; loops are loop-safe; required cue map present ------
	var used: Array[String] = LEVEL_AUDIO.all_used_ids()
	var missing: Array[String] = []
	for id in used:
		if not ArtAudio.has_sound(id):
			missing.append(id)
	if _expect(failures, missing.is_empty() and used.size() >= 20, "LevelAudio used ids missing/unknown: %s" % str(missing)):
		passed += 1
	if _expect(failures, LEVEL_AUDIO.all_loop_safe() and LEVEL_AUDIO.USED_LOOP_IDS.size() == 7,
			"LevelAudio loop ids are not all loop-safe / count changed"):
		passed += 1
	var required_ids: Array[String] = [
		"amb_hub_hum_loop", "amb_electrical_buzz_loop", "amb_corridor_loop", "amb_hero_drone_loop",
		"amb_airlock_hum_loop", "amb_airlock_relief_loop", "elevator_motor_loop",
		"console_press", "console_sync_confirm", "cache_latch", "cache_open", "elevator_arrive",
		"elevator_door_open", "amb_beacon_tick", "amb_drip_1", "amb_drip_2", "amb_drip_3",
		"amb_metal_groan_1", "amb_metal_groan_2", "amb_metal_groan_3",
	]
	var req_ok := true
	for rid in required_ids:
		if not used.has(rid):
			req_ok = false
			failures.append("LevelAudio required id missing from cue map: %s" % rid)
	if _expect(failures, req_ok, "LevelAudio cue map incomplete"):
		passed += 1
	var foreign_ids: Array[String] = ["ui_modal_open", "ui_ready_confirm", "power_cell_insert", "item_pickup", "keycard_swipe", "blast_door_slam", "blast_door_release", "blast_door_hack_progress", "player_servo_loop", "radio_static_loop", "tripwire_hum_loop"]
	var foreign_ok := true
	for fid in foreign_ids:
		if used.has(fid):
			foreign_ok = false
			failures.append("LevelAudio must not own foreign cue id: %s" % fid)
	if _expect(failures, foreign_ok, "LevelAudio cue map includes ids owned by other domains"):
		passed += 1
	# Loop spec volumes within the requested mix bands + expected bus routing.
	var hub_spec: Dictionary = LEVEL_AUDIO.LOOPS["amb_hub_hum_loop"]
	var buzz_spec: Dictionary = LEVEL_AUDIO.LOOPS["amb_electrical_buzz_loop"]
	var corr_spec: Dictionary = LEVEL_AUDIO.LOOPS["amb_corridor_loop"]
	var hero_spec: Dictionary = LEVEL_AUDIO.LOOPS["amb_hero_drone_loop"]
	var ahum_spec: Dictionary = LEVEL_AUDIO.LOOPS["amb_airlock_hum_loop"]
	var relief_spec: Dictionary = LEVEL_AUDIO.LOOPS["amb_airlock_relief_loop"]
	if _expect(failures,
			float(hub_spec["volume_db"]) <= -12.0 and float(hub_spec["volume_db"]) >= -16.0
			and float(buzz_spec["volume_db"]) <= -20.0 and float(buzz_spec["volume_db"]) >= -26.0
			and float(corr_spec["volume_db"]) <= -14.0 and float(corr_spec["volume_db"]) >= -18.0
			and float(hero_spec["volume_db"]) <= -15.0 and float(hero_spec["volume_db"]) >= -20.0
			and float(ahum_spec["volume_db"]) <= -13.0 and float(ahum_spec["volume_db"]) >= -18.0
			and float(relief_spec["volume_db"]) <= -16.0 and float(relief_spec["volume_db"]) >= -20.0,
			"LevelAudio loop mix trims outside requested bands"):
		passed += 1
	if _expect(failures, ArtAudio.bus_for("amb_hub_hum_loop") == "Ambience"
			and ArtAudio.bus_for("amb_corridor_loop") == "Ambience"
			and ArtAudio.bus_for("amb_hero_drone_loop") == "Ambience"
			and ArtAudio.bus_for("amb_airlock_hum_loop") == "Ambience"
			and ArtAudio.bus_for("amb_airlock_relief_loop") == "Music"
			and ArtAudio.bus_for("elevator_motor_loop") == "SFX"
			and ArtAudio.bus_for("console_press") == "SFX",
			"ArtAudio bus routing mismatch for level beds/cues"):
		passed += 1
	# --- 2. Loop creation: stream/bus/parent/volume, idempotent start, stop + shutdown cleanup -
	var host := Node3D.new()
	var la = LEVEL_AUDIO.new()
	la.attach(host)
	var loop_specs_check: Array[String] = ["amb_hub_hum_loop", "amb_electrical_buzz_loop", "amb_corridor_loop", "amb_hero_drone_loop", "amb_airlock_hum_loop", "amb_airlock_relief_loop"]
	var loops_ok := true
	for lid in loop_specs_check:
		var lp: AudioStreamPlayer = la.start_default_loop(lid)
		var spec: Dictionary = LEVEL_AUDIO.LOOPS[lid]
		if lp == null or lp.get_parent() != host or lp.stream == null:
			loops_ok = false
			failures.append("loop %s player/stream/parent missing" % lid)
			continue
		if lp.bus != StringName(ArtAudio.resolve_bus(lid)) or not is_equal_approx(lp.volume_db, float(spec["volume_db"])):
			loops_ok = false
			failures.append("loop %s bus/volume mismatch (bus=%s vol=%.1f)" % [lid, str(lp.bus), lp.volume_db])
		var st_v: Variant = lp.stream
		if st_v is AudioStreamWAV:
			var w := st_v as AudioStreamWAV
			if w.loop_mode != AudioStreamWAV.LOOP_FORWARD or w.loop_end <= w.loop_begin:
				loops_ok = false
				failures.append("loop %s stream is not LOOP_FORWARD" % lid)
		else:
			loops_ok = false
			failures.append("loop %s stream is not AudioStreamWAV" % lid)
	if _expect(failures, loops_ok and la.get_loop_count() == 6, "ambience loop players misconfigured (%d loops)" % la.get_loop_count()):
		passed += 1
	var hub_p0: AudioStreamPlayer = la.get_loop_player("amb_hub_hum_loop")
	var hub_p1: AudioStreamPlayer = la.start_default_loop("amb_hub_hum_loop")
	if _expect(failures, hub_p0 != null and hub_p0 == hub_p1 and la.get_loop_count() == 6, "starting an existing loop must not duplicate it"):
		passed += 1
	var corr_p: AudioStreamPlayer = la.get_loop_player("amb_corridor_loop")
	la.stop_loop("amb_corridor_loop")
	if _expect(failures, la.get_loop_player("amb_corridor_loop") == null and la.get_loop_count() == 5 and not is_instance_valid(corr_p),
			"stop_loop did not remove/free the corridor player"):
		passed += 1
	var em_p: AudioStreamPlayer = la.start_default_loop("elevator_motor_loop")
	if _expect(failures, em_p != null and em_p.get_parent() == host and em_p.bus == StringName(ArtAudio.resolve_bus("elevator_motor_loop")) and la.get_loop_count() == 6,
			"elevator_motor_loop default start failed"):
		passed += 1
	var old_loops: Array = []
	for lid2 in la.get_loop_ids():
		old_loops.append(la.get_loop_player(str(lid2)))
	la.shutdown()
	var start_hist_ok: bool = la.was_loop_started("amb_hub_hum_loop") and la.was_loop_started("elevator_motor_loop") and not la.was_loop_started("amb_chase_tension_loop")
	if _expect(failures, start_hist_ok, "loop start diagnostic history wrong: %s" % str(la.get_loop_start_history())):
		passed += 1
	var all_freed := true
	for pv in old_loops:
		if is_instance_valid(pv):
			all_freed = false
	if _expect(failures, la.is_shutdown() and la.get_loop_count() == 0 and all_freed
			and la.start_default_loop("amb_hub_hum_loop") == null and la.play_cue("console_press") == null
			and la.play_spatial_cue("console_press", Vector3.ZERO) == null,
			"shutdown left loops alive or helper accepted playback after shutdown"):
		passed += 1
	host.free()
	# --- 3. Cue counters / once-key dedup / spam safety / out-of-tree cleanup ------------------
	var host2 := Node3D.new()
	var la2 = LEVEL_AUDIO.new()
	la2.attach(host2)
	var p3: AudioStreamPlayer = la2.play_cue("console_press", -8.0)
	for _i in 2:
		la2.play_cue("console_press", -8.0)
	if _expect(failures, p3 != null and p3.get_parent() == host2 and la2.get_cue_count("console_press") == 3,
			"console_press repeated legitimate presses should count 3 (got %d)" % la2.get_cue_count("console_press")):
		passed += 1
	la2.play_spatial_cue("console_press", Vector3(1.0, 2.0, 3.0), -4.5, 1.0, 20.0, 3.5)
	var hist: Array = la2.get_cue_history()
	var last_h: Dictionary = hist[hist.size() - 1] if not hist.is_empty() else {}
	if _expect(failures, la2.get_cue_count("console_press") == 4 and bool(last_h.get("spatial", false)) and (last_h.get("position", Vector3.ZERO) as Vector3).is_equal_approx(Vector3(1.0, 2.0, 3.0)),
			"spatial cue did not record position/spatial flag"):
		passed += 1
	var latch_p = la2.play_spatial_cue_once("cache:0:cache_latch", "cache_latch", Vector3(2.0, 1.0, 3.0), -5.0, 1.0, 20.0, 3.5)
	var latch_dup = la2.play_spatial_cue_once("cache:0:cache_latch", "cache_latch", Vector3(2.0, 1.0, 3.0), -5.0, 1.0, 20.0, 3.5)
	for _i in 5:
		la2.play_spatial_cue_once("cache:0:cache_latch", "cache_latch", Vector3(2.0, 1.0, 3.0), -5.0, 1.0, 20.0, 3.5)
	if _expect(failures, latch_p != null and latch_dup == null and la2.get_cue_count("cache_latch") == 1 and la2.has_cue_key("cache:0:cache_latch") and la2.was_cue_played("cache_latch"),
			"play_spatial_cue_once did not deduplicate latch cue (count=%d)" % la2.get_cue_count("cache_latch")):
		passed += 1
	var open_p = la2.play_spatial_cue_once("cache:0:cache_open", "cache_open", Vector3(2.0, 1.0, 3.0), -4.0, 1.0, 20.0, 3.5)
	var open_dup = la2.play_spatial_cue_once("cache:0:cache_open", "cache_open", Vector3(2.0, 1.0, 3.0), -4.0, 1.0, 20.0, 3.5)
	if _expect(failures, open_p != null and open_dup == null and la2.get_cue_count("cache_open") == 1, "cache_open once-key dedup failed"):
		passed += 1
	var arr_p = la2.play_spatial_cue_once("elevator:arrive", "elevator_arrive", Vector3.ZERO, -3.0, 1.0, 26.0, 5.0)
	var arr_dup = la2.play_spatial_cue_once("elevator:arrive", "elevator_arrive", Vector3.ZERO, -3.0, 1.0, 26.0, 5.0)
	if _expect(failures, arr_p != null and arr_dup == null and la2.get_cue_count("elevator_arrive") == 1, "elevator_arrive once-key dedup failed"):
		passed += 1
	var oops = la2.play_cue("definitely_not_a_sound_id")
	if _expect(failures, oops == null and la2.get_cue_count("definitely_not_a_sound_id") == 0, "unknown cue id must fail softly"):
		passed += 1
	var loose_before: int = la2.get_loose_player_count()
	la2.shutdown()
	if _expect(failures, loose_before > 0 and la2.get_loose_player_count() == 0 and la2.is_shutdown(), "shutdown did not release out-of-tree cue players (%d -> %d)" % [loose_before, la2.get_loose_player_count()]):
		passed += 1
	host2.free()
	# --- 4. Deterministic seeded ambience schedule (gap RNG + pick RNG separated) -------------
	var sched_a: Array[float] = LEVEL_AUDIO.ambient_schedule_times(4242, 3, "facility", 4.5, 9.0, 30.0)
	var sched_b: Array[float] = LEVEL_AUDIO.ambient_schedule_times(4242, 3, "facility", 4.5, 9.0, 30.0)
	var sched_c: Array[float] = LEVEL_AUDIO.ambient_schedule_times(1234, 3, "facility", 4.5, 9.0, 30.0)
	if _expect(failures, str(sched_a) == str(sched_b) and str(sched_a) != str(sched_c) and sched_a.size() >= 3,
			"ambient schedule not deterministic/seed-sensitive (%s vs %s)" % [str(sched_a), str(sched_b)]):
		passed += 1
	var sched_ok := true
	var prev_t := 0.0
	for i in sched_a.size():
		var t: float = sched_a[i]
		if i == 0:
			if t < 4.5 * LEVEL_AUDIO.AMBIENT_FIRST_GAP_MIN_SCALE - 0.0001 or t > 4.5 * LEVEL_AUDIO.AMBIENT_FIRST_GAP_MAX_SCALE + 0.0001:
				sched_ok = false
		else:
			var gap: float = t - prev_t
			if gap < 4.5 - 0.0001 or gap > 9.0 + 0.0001:
				sched_ok = false
		if t > 30.0 + 0.0001 or t <= prev_t and i > 0:
			sched_ok = false
		prev_t = t
	if _expect(failures, sched_ok, "ambient schedule gaps/order outside bands: %s" % str(sched_a)):
		passed += 1
	var sim_a: Dictionary = _simulate_level_audio_events(4242, 3, "facility", 4.5, 9.0, 30.0, 0.25)
	var sim_b: Dictionary = _simulate_level_audio_events(4242, 3, "facility", 4.5, 9.0, 30.0, 0.25)
	var sim_c: Dictionary = _simulate_level_audio_events(1234, 3, "facility", 4.5, 9.0, 30.0, 0.25)
	var tick_times: Array = sim_a["times"] as Array
	var times_match := tick_times.size() == sched_a.size() and tick_times.size() >= 3
	if times_match:
		for i in sched_a.size():
			if absf(float(tick_times[i]) - sched_a[i]) > 0.0005:
				times_match = false
	var picks: Array = sim_a["picks"] as Array
	var picks_ok := picks.size() == tick_times.size() and picks.size() >= 3
	for pv in picks:
		if not str(pv).begins_with("amb_drip_") or not ArtAudio.has_sound(str(pv)):
			picks_ok = false
	if _expect(failures, times_match and JSON.stringify(picks) == JSON.stringify(sim_b["picks"]) and JSON.stringify(picks) != JSON.stringify(sim_c["picks"]) and picks_ok,
			"tick-driven ambience not deterministic/seeded or variant picks invalid"):
		passed += 1
	var la_stop = LEVEL_AUDIO.new()
	la_stop.arm_ambience(4242, 3, "facility", 4.5, 9.0)
	la_stop.stop_ambience()
	if _expect(failures, la_stop.tick_ambience(60.0) == 0 and not la_stop.is_ambience_active() and la_stop.get_ambient_events_fired() == 0,
			"stop_ambience did not halt ticking"):
		passed += 1
	la_stop.arm_ambience(4242, 3, "facility", 4.5, 9.0)
	var due_big: int = la_stop.tick_ambience(20.0)
	if _expect(failures, due_big >= 2 and due_big <= 8 and la_stop.get_ambient_events_fired() == due_big and la_stop.get_next_ambient_time() > 20.0,
			"large tick due count/next time wrong (due=%d next=%.2f)" % [due_big, la_stop.get_next_ambient_time()]):
		passed += 1
	la_stop.shutdown()
	# --- 5. Source wiring + spawn/transition guard strings + foreign-owner hygiene -------------
	var hub_src: String = _source_text("res://scripts/level/hub.gd")
	var hub_audio_ok := true
	for tok in ["LEVEL_AUDIO", "LEVEL_AUDIO.new()", "_audio.attach(self)", "start_default_loop(\"amb_hub_hum_loop\")",
			"start_default_loop(\"amb_electrical_buzz_loop\")", "arm_ambience(HUB_AMBIENCE_SEED, 0, \"hub\"",
			"HUB_AMBIENCE_MIN_GAP := 18.0", "HUB_AMBIENCE_MAX_GAP := 35.0", "_update_ambient_audio",
			"amb_metal_groan", "term.audio_helper = _audio", "_audio.shutdown()", "get_level_audio",
			"func _exit_tree"]:
		if hub_src.find(tok) == -1:
			hub_audio_ok = false
			failures.append("hub.gd missing audio wiring token '%s'" % tok)
	if _expect(failures, hub_audio_ok and hub_src.find("ui_modal_open") == -1, "hub.gd audio wiring incomplete or duplicated UI modal cue"):
		passed += 1
	var term_src: String = _source_text("res://scripts/level/hub_terminal.gd")
	if _expect(failures, term_src.find("\"console_press\"") != -1 and term_src.find("audio_helper.call(\"play_cue\"") != -1
			and term_src.find("ArtAudio.play_one_shot(self, \"console_press\"") != -1 and term_src.find("press_count += 1") != -1
			and term_src.find("ui_modal_open") == -1,
			"hub_terminal.gd console_press cue wiring missing or duplicates UI modal chirp"):
		passed += 1
	var fac_src2: String = _source_text("res://scripts/level/facility.gd")
	var fac_audio_ok := true
	for tok in ["LEVEL_AUDIO.new()", "_audio.attach(self)", "start_default_loop(\"amb_corridor_loop\")",
			"start_default_loop(\"amb_hero_drone_loop\")", "arm_ambience(run_seed, floor_num, \"facility\"",
			"AMBIENCE_MIN_GAP := 4.5", "AMBIENCE_MAX_GAP := 9.0", "tick_ambience", "amb_drip", "amb_metal_groan",
			"\"console_press\"", "\"console_sync_confirm\"", "\"elevator_arrive\"", "\"elevator_door_open\"",
			"start_default_loop(\"elevator_motor_loop\")", "facility:depart_door", "cache.audio_helper = _audio",
			"_audio.shutdown()", "func _exit_tree", "get_level_audio", "play_spatial_cue_once"]:
		if fac_src2.find(tok) == -1:
			fac_audio_ok = false
			failures.append("facility.gd missing audio wiring token '%s'" % tok)
	if _expect(failures, fac_audio_ok and fac_src2.find("\"power_cell_insert\"") == -1 and fac_src2.find("\"item_pickup\"") == -1,
			"facility.gd audio wiring incomplete or duplicates Gameplay-owned cues"):
		passed += 1
	if _expect(failures, fac_src2.find("func _host_console_press") != -1 and fac_src2.find("_trigger_console_press(console_id)") != -1
			and fac_src2.find("var cid := clampi(console_id, 0, 1)\n\tif _is_host():") != -1,
			"facility console press path no longer funnels host/client through one press-cue trigger"):
		passed += 1
	var cache_src2: String = _source_text("res://scripts/level/supply_cache.gd")
	if _expect(failures, cache_src2.find("\"cache_latch\"") != -1 and cache_src2.find("\"cache_open\"") != -1
			and cache_src2.find("_latch_sfx_played") != -1 and cache_src2.find("_open_sfx_played") != -1
			and cache_src2.find("play_spatial_cue_once") != -1 and cache_src2.find("_play_cache_open_sfx") != -1
			and cache_src2.find("not was_opened") != -1 and cache_src2.find("set_opened") != -1
			and cache_src2.find("Label3D") == -1,
			"supply_cache.gd latch/open audio wiring or closed->open guard incomplete"):
		passed += 1
	var air_src2: String = _source_text("res://scripts/level/airlock.gd")
	var air_audio_ok := true
	for tok in ["LEVEL_AUDIO.new()", "_audio.attach(self)", "start_default_loop(\"amb_airlock_hum_loop\")",
			"start_default_loop(\"amb_airlock_relief_loop\")", "arm_ambience(AIRLOCK_AMBIENCE_SEED",
			"AIRLOCK_BEACON_MIN_GAP := 4.0", "AIRLOCK_BEACON_MAX_GAP := 6.0", "\"amb_beacon_tick\"",
			"tick_ambience", "_update_countdown_audio", "\"elevator_door_open\"", "start_default_loop(\"elevator_motor_loop\")",
			"\"console_sync_confirm\"", "term.audio_helper = _audio", "_audio.shutdown()", "func _exit_tree",
			"get_level_audio", "play_spatial_cue_once"]:
		if air_src2.find(tok) == -1:
			air_audio_ok = false
			failures.append("airlock.gd missing audio wiring token '%s'" % tok)
	if _expect(failures, air_audio_ok and air_src2.find("ui_modal_open") == -1 and air_src2.find("ui_ready_confirm") == -1,
			"airlock.gd audio wiring incomplete or duplicates UI cues"):
		passed += 1
	var helper_src: String = _source_text("res://scripts/level/level_audio.gd")
	if _expect(failures, helper_src.find("ArtAudio.play_loop") != -1 and helper_src.find("ArtAudio.play_one_shot") != -1
			and helper_src.find("ArtAudio.play_spatial") != -1 and helper_src.find("RandomNumberGenerator") != -1
			and helper_src.find("func shutdown") != -1 and helper_src.find("ambient_schedule_times") != -1,
			"level_audio.gd helper contract incomplete"):
		passed += 1
	# Level scripts must not directly own other domains' cue ids as string literals.
	var foreign_owner_ok := true
	for pair in [["res://scripts/level/hub.gd", hub_src], ["res://scripts/level/facility.gd", fac_src2], ["res://scripts/level/airlock.gd", air_src2], ["res://scripts/level/supply_cache.gd", cache_src2], ["res://scripts/level/hub_terminal.gd", term_src]]:
		var src_t: String = str(pair[1])
		for fid2 in ["ui_modal_open", "ui_ready_confirm", "power_cell_insert", "item_pickup", "blast_door_slam", "radio_static_loop", "tripwire_hum_loop"]:
			if src_t.find("\"%s\"" % fid2) != -1:
				foreign_owner_ok = false
				failures.append("%s references foreign-owned cue id %s" % [str(pair[0]), fid2])
	if _expect(failures, foreign_owner_ok, "level scripts reference cue ids owned by other domains"):
		passed += 1
	return _result(failures, passed)

# ---------------------------------------------------------------------------
# 15. In-world info screens (Hub briefing/resource CRTs + Airlock resource CRT)
# ---------------------------------------------------------------------------

static func _label_map(root: Node) -> Dictionary:
	var out: Dictionary = {}
	for n in root.find_children("*", "Label3D", true, false):
		out[str(n.name)] = n as Label3D
	return out


static func _screen_labels_legible(screen_root: Node3D) -> bool:
	var screen := screen_root.find_child("ScreenPanel", true, false) as MeshInstance3D
	if screen == null:
		return false
	var labels: Array = screen_root.find_children("*", "Label3D", true, false)
	if labels.is_empty():
		return false
	for l_v in labels:
		var lb := l_v as Label3D
		if lb == null:
			return false
		if lb.billboard != BaseMaterial3D.BILLBOARD_DISABLED or lb.shaded or lb.outline_size < 8:
			return false
		if lb.modulate.a < 0.99 or maxf(lb.modulate.r, maxf(lb.modulate.g, lb.modulate.b)) < 0.6:
			return false
		if lb.font_size < 24 or lb.pixel_size <= 0.0:
			return false
		# Mounted flat in front of the phosphor panel (no z-fighting / no floating tag).
		if lb.position.z <= screen.position.z + 0.02:
			return false
	return true


static func test_hub_airlock_info_screens() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var host := Node3D.new()

	# --- 1. Hub briefing CRT: old-metal housing, dim emissive screen, readable mounted text ----
	var briefing = INFO_SCREENS.build_briefing(host, Vector3(1.85, 2.14, 11.86), PI, {}, "HubBriefingScreen")
	if _expect(failures, briefing != null and briefing.name == "HubBriefingScreen" and briefing.get_parent() == host
			and briefing.position.distance_to(Vector3(1.85, 2.14, 11.86)) < 0.01,
			"HubBriefingScreen root/parent/position wrong"):
		passed += 1
	var face_n: Vector3 = briefing.transform.basis.z.normalized() if briefing != null else Vector3.ZERO
	var toward_center: Vector3 = (Vector3(0.0, 1.4, 0.0) - briefing.position).normalized() if briefing != null else Vector3.ZERO
	if _expect(failures, briefing != null and absf(briefing.rotation.y - PI) < 0.001 and face_n.dot(toward_center) > 0.8
			and briefing.position.z > 11.0 and briefing.position.y > 1.2 and briefing.position.y < 3.1,
			"HubBriefingScreen not wall-mounted facing the central floor"):
		passed += 1
	var b_labels: Array = briefing.find_children("*", "Label3D", true, false) if briefing != null else []
	var b_map: Dictionary = _label_map(briefing) if briefing != null else {}
	if _expect(failures, b_labels.size() == 6 and INFO_SCREENS.BRIEFING_LABEL_NAMES.size() == 6,
			"HubBriefingScreen label count %d != 6" % b_labels.size()):
		passed += 1
	var header_txt: String = str((b_map.get("BriefingHeader", null) as Label3D).text) if b_map.has("BriefingHeader") else ""
	var controls_txt: String = ""
	for nm in ["BriefingControls1", "BriefingControls2"]:
		if b_map.has(nm):
			controls_txt += str((b_map[nm] as Label3D).text) + " "
	var mission_txt: String = ""
	for nm in ["BriefingMissionHeader", "BriefingMission1", "BriefingMission2"]:
		if b_map.has(nm):
			mission_txt += str((b_map[nm] as Label3D).text) + " "
	if _expect(failures, header_txt.find("SURFACE COMMAND // FIELD BRIEFING") != -1,
			"briefing header missing: '%s'" % header_txt):
		passed += 1
	var controls_ok := true
	for tok in ["WASD MOVE", "SHIFT SPRINT", "CTRL/C CROUCH", "F CHEST LAMP", "E INTERACT", "LMB USE", "G DROP", "HOTBAR", "V RADIO PTT", "ESC PAUSE"]:
		if controls_txt.find(tok) == -1:
			controls_ok = false
			failures.append("briefing controls missing token '%s'" % tok)
	if _expect(failures, controls_ok and (controls_txt.find("1–4") != -1 or controls_txt.find("1-4") != -1),
			"briefing controls block incomplete: '%s'" % controls_txt.strip_edges()):
		passed += 1
	var mission_ok := true
	for tok in ["DESCENT PROTOCOL", "RECOVER POWER CELLS", "SYNC BOTH CONSOLES", "REACH THE AIRLOCK ELEVATOR", "PREPARE AT TERMINALS, THEN RIDE THE DESCENT LIFT"]:
		if mission_txt.find(tok) == -1:
			mission_ok = false
			failures.append("briefing mission missing token '%s'" % tok)
	if _expect(failures, mission_ok, "briefing mission/objective block incomplete: '%s'" % mission_txt.strip_edges()):
		passed += 1
	var b_screen: MeshInstance3D = briefing.find_child("ScreenPanel", true, false) as MeshInstance3D if briefing != null else null
	var b_sm: StandardMaterial3D = b_screen.material_override as StandardMaterial3D if b_screen != null else null
	if _expect(failures, b_screen != null and b_sm != null and b_sm.emission_enabled
			and b_sm.emission_energy_multiplier >= 0.2 and b_sm.emission_energy_multiplier <= 0.9
			and b_screen.has_meta("screen_kind") and b_screen.mesh != null,
			"briefing CRT dark phosphor screen panel missing/dim-emissive bounds wrong"):
		passed += 1
	if _expect(failures, _screen_labels_legible(briefing) if briefing != null else false,
			"briefing labels not bright/flat/outlined/offset in front of screen"):
		passed += 1
	if _expect(failures, briefing != null and briefing.find_children("*", "Light3D", true, false).is_empty()
			and briefing.find_children("*", "CollisionObject3D", true, false).is_empty()
			and briefing.find_children("*", "MeshInstance3D", true, false).size() >= 12,
			"briefing CRT added a Light3D/collider or lacks old-CRT housing detail"):
		passed += 1

	# --- 2. Hub resource board CRT + live economy/profile updates via ResourceLink ------------
	var hub_board = INFO_SCREENS.build_resource_board(host, "HubResourceBoard", Vector3(-3.75, 2.14, 11.86), PI, 3.4, 1.84, "RECON LEDGER", {})
	if _expect(failures, hub_board != null and hub_board.name == "HubResourceBoard" and hub_board.get_parent() == host
			and INFO_SCREENS.RESOURCE_LABEL_NAMES.size() == 4 and hub_board.find_children("*", "Label3D", true, false).size() == 4,
			"HubResourceBoard missing or label count != 4"):
		passed += 1
	var hub_legible: bool = _screen_labels_legible(hub_board) if hub_board != null else false
	var hub_legible_ok: bool = hub_legible and hub_board != null and hub_board.find_children("*", "Light3D", true, false).is_empty()
	if _expect(failures, hub_legible_ok, "HubResourceBoard labels not legible or added a Light3D"):
		passed += 1
	var hb_map: Dictionary = _label_map(hub_board) if hub_board != null else {}
	var initial_ok: bool = (
		hb_map.has("ResourceResearch") and hb_map.has("ResourceScrap") and hb_map.has("ResourceCore")
		and str((hb_map["ResourceResearch"] as Label3D).text).find("RESEARCH DATA") != -1
		and str((hb_map["ResourceScrap"] as Label3D).text).find("SCRAP") != -1
		and str((hb_map["ResourceCore"] as Label3D).text).find("CORE DATA") != -1
		and str((hb_map["ResourceResearch"] as Label3D).text).find("0") != -1)
	if _expect(failures, initial_ok, "HubResourceBoard missing 3 resource lines / zero initial values"):
		passed += 1
	if _expect(failures, INFO_SCREENS.update_resources(hub_board, 123, 45, 6) and hub_board.has_meta("resource_core")
			and str((hb_map["ResourceResearch"] as Label3D).text).find("123") != -1
			and str((hb_map["ResourceScrap"] as Label3D).text).find("45") != -1
			and str((hb_map["ResourceCore"] as Label3D).text).find("6") != -1,
			"update_resources did not refresh displayed Research/Scrap/Core values"):
		passed += 1

	# --- 3. Airlock resource CRT (smaller wall CRT) + real signal-driven live binding ----------
	var fake := FakeInfoSource.new()
	fake.research_total = 12
	fake.scrap_total = 34
	fake.core_data = 56
	var air_board = INFO_SCREENS.build_resource_board(host, "AirlockResourceScreen", Vector3(5.82, 2.18, 4.88), PI, 2.15, 1.60, "AIRLOCK LEDGER", {})
	if _expect(failures, air_board != null and air_board.name == "AirlockResourceScreen" and air_board.get_parent() == host
			and air_board.find_children("*", "Label3D", true, false).size() == 4 and _screen_labels_legible(air_board),
			"AirlockResourceScreen missing/illegible or label count != 4"):
		passed += 1
	var ab_map: Dictionary = _label_map(air_board) if air_board != null else {}
	var link = INFO_SCREEN_LINK.new()
	link.bind(air_board, fake, fake)
	if _expect(failures, link.is_bound() and link.last_values.get("research", -1) == 12 and link.last_values.get("scrap", -1) == 34 and link.last_values.get("core", -1) == 56
			and str((ab_map["ResourceResearch"] as Label3D).text).find("12") != -1
			and str((ab_map["ResourceScrap"] as Label3D).text).find("34") != -1
			and str((ab_map["ResourceCore"] as Label3D).text).find("56") != -1,
			"AirlockResourceScreen did not initialise from sources on bind (values %s)" % str(link.last_values)):
		passed += 1
	# Emitting economy_changed refreshes immediately (research + scrap; core stays).
	fake.research_total = 123
	fake.scrap_total = 45
	fake.economy_changed.emit(123, 45)
	if _expect(failures, str((ab_map["ResourceResearch"] as Label3D).text).find("123") != -1
			and str((ab_map["ResourceScrap"] as Label3D).text).find("45") != -1
			and str((ab_map["ResourceCore"] as Label3D).text).find("56") != -1,
			"economy_changed signal did not update Research (%s) / Scrap (%s)" % [str((ab_map["ResourceResearch"] as Label3D).text), str((ab_map["ResourceScrap"] as Label3D).text)]):
		passed += 1
	# Emitting profile_updated refreshes Core Data.
	fake.core_data = 789
	fake.profile_updated.emit({"core_data": 789})
	if _expect(failures, str((ab_map["ResourceCore"] as Label3D).text).find("789") != -1,
			"profile_updated signal did not update Core Data (%s)" % str((ab_map["ResourceCore"] as Label3D).text)):
		passed += 1
	# Duplicate bind must not double-connect; spam signals stay single connection.
	link.bind(air_board, fake, fake)
	fake.research_total = 222
	fake.scrap_total = 333
	fake.core_data = 444
	fake.economy_changed.emit(222, 333)
	fake.profile_updated.emit({})
	if _expect(failures, fake.get_signal_connection_list("economy_changed").size() == 1
			and fake.get_signal_connection_list("profile_updated").size() == 1
			and str((ab_map["ResourceResearch"] as Label3D).text).find("222") != -1
			and str((ab_map["ResourceScrap"] as Label3D).text).find("333") != -1
			and str((ab_map["ResourceCore"] as Label3D).text).find("444") != -1,
			"duplicate bind / emitted signals double-connected or failed to refresh"):
		passed += 1
	# Poll fallback refresh() with no signal emitted.
	fake.research_total = 555
	fake.scrap_total = 666
	fake.core_data = 777
	link.refresh()
	if _expect(failures, str((ab_map["ResourceResearch"] as Label3D).text).find("555") != -1
			and str((ab_map["ResourceScrap"] as Label3D).text).find("666") != -1
			and str((ab_map["ResourceCore"] as Label3D).text).find("777") != -1,
			"ResourceLink poll refresh() did not update displayed values"):
		passed += 1
	# unbind disconnects and stops updates.
	link.unbind()
	var conns_after: bool = fake.get_signal_connection_list("economy_changed").is_empty() and fake.get_signal_connection_list("profile_updated").is_empty()
	fake.research_total = 999
	fake.economy_changed.emit(999, 999)
	if _expect(failures, not link.is_bound() and conns_after and str((ab_map["ResourceResearch"] as Label3D).text).find("555") != -1,
			"unbind left signal connections alive or labels changed after unbind"):
		passed += 1
	# Empty/missing sources safely default to zeros (late join / headless guard).
	if _expect(failures, INFO_SCREENS.update_resources_from_sources(hub_board, null, null).get("research", -1) == 0
			and str((hb_map["ResourceResearch"] as Label3D).text).find("0") != -1,
			"missing GameSession/NetworkManager sources did not degrade to zero values"):
		passed += 1
	fake.free()

	# --- 4. Hub/Airlock source wiring, screen placement, no light/collider/facility regressions --
	var hub_src: String = _source_text("res://scripts/level/hub.gd")
	var hub_ok := true
	for tok in ["INFO_SCREENS.build_briefing(_world_root, Vector3(1.85, 2.14, 11.86), PI", "INFO_SCREENS.build_resource_board(_world_root, \"HubResourceBoard\", Vector3(-3.75, 2.14, 11.86), PI, 3.4, 1.84",
			"INFO_SCREEN_LINK.new()", "_info_link.bind(_info_board, get_node_or_null(\"/root/GameSession\"), get_node_or_null(\"/root/NetworkManager\"))",
			"_info_link.refresh()", "_info_link.unbind()", "HubBriefingScreen", "HubResourceBoard"]:
		if hub_src.find(tok) == -1:
			hub_ok = false
			failures.append("hub.gd missing info-screen token '%s'" % tok)
	if _expect(failures, hub_ok, "hub.gd info-screen build/live-refresh wiring incomplete"):
		passed += 1
	var air_src: String = _source_text("res://scripts/level/airlock.gd")
	var air_ok := true
	for tok in ["INFO_SCREENS.build_resource_board(_world_root, \"AirlockResourceScreen\", Vector3(5.82, 2.18, 4.88), PI, 2.15, 1.60",
			"INFO_SCREEN_LINK.new()", "_info_link.bind(_info_resource_board, get_node_or_null(\"/root/GameSession\"), get_node_or_null(\"/root/NetworkManager\"))",
			"_info_link.refresh()", "_info_link.unbind()", "AirlockResourceScreen"]:
		if air_src.find(tok) == -1:
			air_ok = false
			failures.append("airlock.gd missing info-screen token '%s'" % tok)
	if _expect(failures, air_ok, "airlock.gd info-screen build/live-refresh wiring incomplete"):
		passed += 1
	var scr_src: String = _source_text("res://scripts/level/info_screens.gd")
	var link_src: String = _source_text("res://scripts/level/info_screen_link.gd")
	if _expect(failures, scr_src.find("Light3D") == -1 and scr_src.find("Collision") == -1
			and scr_src.find("BILLBOARD_DISABLED") != -1 and scr_src.find("InfoScreenPhosphor") != -1
			and scr_src.find("BRIEFING_CONTROLS_1") != -1 and scr_src.find("BRIEFING_MISSION_2") != -1
			and link_src.find("economy_changed") != -1 and link_src.find("profile_updated") != -1 and link_src.find("get_core_data") != -1,
			"info_screens/info_screen_link helper contract incomplete (light/collider/billboard/signals)"):
		passed += 1
	# Exact world label budgets: hub 23 -> 33 (+6 briefing +4 board), airlock 9 -> 13 (+4),
	# facility stays 0. Helper label counts + source policy ensure no extra floating tags.
	if _expect(failures, 23 + INFO_SCREENS.BRIEFING_LABEL_NAMES.size() + INFO_SCREENS.RESOURCE_LABEL_NAMES.size() == 33
			and 9 + INFO_SCREENS.RESOURCE_LABEL_NAMES.size() == 13
			and _source_text("res://scripts/level/facility.gd").find("INFO_SCREENS") == -1,
			"world label policy totals wrong (expected hub 33 / airlock 13 / facility 0)"):
		passed += 1
	# Screens sit clear of the mainframe/walk ring/command banks/terminals on Hub south wall and
	# clear of status panel/relay/lockers/hatch on Airlock south wall.
	var hub_clear: bool = (
		briefing.position.z > 11.5 and briefing.position.x > 1.0 and briefing.position.x < 5.5
		and hub_board.position.z > 11.5 and hub_board.position.x > -5.6 and hub_board.position.x < -2.0
		and absf(briefing.position.y - hub_board.position.y) < 0.05)
	var air_clear: bool = (
		air_board.position.z > 4.5 and air_board.position.z < 4.98
		and air_board.position.x > 4.5 and air_board.position.x < 6.95 and air_board.position.y > 1.4 and air_board.position.y < 3.0)
	if _expect(failures, hub_clear and air_clear, "screen placement overlaps fixture/wall clearances"):
		passed += 1
	host.free()
	return _result(failures, passed)

# ---------------------------------------------------------------------------
# 16. Console/cache solid physics (HubTerminal / SupplyCache SolidBody layer 3)
# ---------------------------------------------------------------------------

class FakeSolidInteractable extends Area3D:
	var label: String = "Terminal"
	func interact(_player: Node = null) -> void:
		pass
	func get_interact_prompt(_player: Node = null) -> String:
		return "Press E - %s" % label


static func _resolve_interactable_like_player(obj: Object) -> Node:
	# Replicated PlayerController._resolve_interactable (layer-2 bit required; climb <=3 parents
	# until an `interact` method is found).
	if obj == null or not (obj is Node):
		return null
	if obj is CollisionObject3D:
		var co: CollisionObject3D = obj as CollisionObject3D
		if (co.collision_layer & GameConfig.COLLISION_INTERACT) == 0:
			return null
	var cur: Node = obj as Node
	for _depth in 3:
		if cur == null:
			break
		if cur.has_method("interact"):
			return cur
		cur = cur.get_parent()
	return null


static func _point_solid_distance(pos_world: Vector3, basis: Basis, origin: Vector3, center: Vector3, size: Vector3) -> float:
	var local: Vector3 = basis.inverse() * (pos_world - origin) - center
	var dx: float = maxf(absf(local.x) - size.x * 0.5, 0.0)
	var dy: float = maxf(absf(local.y) - size.y * 0.5, 0.0)
	var dz: float = maxf(absf(local.z) - size.z * 0.5, 0.0)
	return Vector3(dx, dy, dz).length()


static func test_console_physics() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var world_layer: int = GameConfig.COLLISION_WORLD
	var interact_layer: int = GameConfig.COLLISION_INTERACT
	var want_layer: int = world_layer | interact_layer
	var player_mask: int = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_DOOR
	var ray_mask: int = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT

	# --- 1. Shared specs: 3 HubTerminal variants + SupplyCache; envelope checks ----------------
	var specs: Dictionary = INTERACT_SOLID.HUB_TERMINAL_SPECS
	if _expect(failures, specs.size() == 3 and specs.has("terminal_hub") and specs.has("terminal_vending") and specs.has("override_panel"),
			"InteractSolid HubTerminal specs missing variants"):
		passed += 1
	for model_id in ["terminal_hub", "terminal_vending"]:
		var sp: Dictionary = specs[model_id]
		var sz: Vector3 = sp["size"]
		var ct: Vector3 = sp["center"]
		var bottom: float = ct.y - sz.y * 0.5
		var top: float = ct.y + sz.y * 0.5
		if _expect(failures, sz.x >= 1.05 and sz.x <= 1.15 and sz.y >= 1.90 and sz.y <= 2.00 and sz.z >= 0.72 and sz.z <= 0.84
				and ct.y >= 0.90 and ct.y <= 1.02 and ct.z >= 0.02 and ct.z <= 0.05
				and bottom >= -0.02 and bottom <= 0.10 and top >= 1.90 and top <= 2.02,
				"%s solid spec out of kiosk envelope size=%s center=%s (bottom %.2f top %.2f)" % [model_id, str(sz), str(ct), bottom, top]):
			passed += 1
		# Footprint stays off the floor marker strip (local z -0.62) and inside the visible kiosk depth.
		if _expect(failures, ct.z - sz.z * 0.5 >= -0.50 and ct.z + sz.z * 0.5 <= 0.52,
				"%s solid box depth extends over floor marker / outside kiosk" % model_id):
			passed += 1
	var ov: Dictionary = specs["override_panel"]
	var ov_sz: Vector3 = ov["size"]
	var ov_ct: Vector3 = ov["center"]
	var ov_bottom: float = ov_ct.y - ov_sz.y * 0.5
	var ov_top: float = ov_ct.y + ov_sz.y * 0.5
	if _expect(failures, ov_sz.x >= 0.70 and ov_sz.x <= 0.86 and ov_sz.y >= 1.88 and ov_sz.y <= 2.00
			and ov_sz.z >= 0.46 and ov_sz.z <= 0.52 and ov_ct.y >= 0.92 and ov_ct.y <= 1.00
			and ov_ct.z >= 0.10 and ov_ct.z <= 0.16 and ov_bottom >= -0.02 and ov_bottom <= 0.10 and ov_top >= 1.88 and ov_top <= 2.02,
			"override_panel solid spec out of envelope size=%s center=%s" % [str(ov_sz), str(ov_ct)]):
		passed += 1
	var csp: Dictionary = INTERACT_SOLID.supply_cache_spec()
	var csz: Vector3 = csp["size"]
	var cct: Vector3 = csp["center"]
	var cb: float = cct.y - csz.y * 0.5
	var ctop: float = cct.y + csz.y * 0.5
	if _expect(failures, csz.x >= 1.00 and csz.x <= 1.15 and csz.y >= 0.78 and csz.y <= 0.95 and csz.z >= 0.85 and csz.z <= 1.00
			and cct.y >= 0.42 and cct.y <= 0.48 and cb >= -0.02 and cb <= 0.10 and ctop >= 0.78 and ctop <= 0.95,
			"SupplyCache solid spec out of crate envelope size=%s center=%s" % [str(csz), str(cct)]):
		passed += 1

	# --- 2. Builder contract + _resolve_interactable climb + layer/mask/ray/player checks ------
	var solid_ok := true
	var fake := FakeSolidInteractable.new()
	fake.collision_layer = GameConfig.COLLISION_INTERACT
	fake.label = "Test Terminal"
	var built_bodies: Array = []
	for model_id in ["terminal_hub", "terminal_vending", "override_panel"]:
		var sp2: Dictionary = specs[model_id]
		var host := FakeSolidInteractable.new()
		host.label = model_id
		var body: StaticBody3D = INTERACT_SOLID.build_solid_body(host, sp2["size"] as Vector3, sp2["center"] as Vector3)
		built_bodies.append(body)
		var static_count := 0
		for ch in host.get_children():
			if ch is StaticBody3D:
				static_count += 1
		if body.name != "SolidBody" or static_count != 1 or body.get_parent() != host:
			solid_ok = false
			failures.append("%s SolidBody parent/name/count wrong (name=%s count=%d)" % [model_id, str(body.name), static_count])
		if body.collision_layer != want_layer or body.collision_mask != 0:
			solid_ok = false
			failures.append("%s SolidBody layer/mask %d/%d != %d/0" % [model_id, body.collision_layer, body.collision_mask, want_layer])
		if (body.collision_layer & player_mask) == 0 or (body.collision_layer & ray_mask) == 0 or (body.collision_layer & interact_layer) == 0:
			solid_ok = false
			failures.append("%s SolidBody bits cannot both block player (17) and be ray-resolved (3)" % model_id)
		if (body.collision_layer & GameConfig.COLLISION_DOOR) != 0:
			solid_ok = false
			failures.append("%s SolidBody must not use the door bit" % model_id)
		var cs: CollisionShape3D = body.get_node_or_null("SolidShape") as CollisionShape3D
		if cs == null or not (cs.shape is BoxShape3D):
			solid_ok = false
			failures.append("%s SolidShape missing / not BoxShape3D" % model_id)
			continue
		var bs: BoxShape3D = cs.shape as BoxShape3D
		if not bs.size.is_equal_approx(sp2["size"] as Vector3) or not cs.position.is_equal_approx(sp2["center"] as Vector3) or cs.position.y - bs.size.y * 0.5 > 0.1:
			solid_ok = false
			failures.append("%s SolidShape size/centre/bottom mismatch" % model_id)
		var resolved: Node = _resolve_interactable_like_player(body)
		if resolved != host:
			solid_ok = false
			failures.append("%s SolidBody resolved to %s instead of parent terminal" % [model_id, str(resolved)])
		if host.get_interact_prompt() != "Press E - %s" % model_id:
			solid_ok = false
		host.free()
	if _expect(failures, solid_ok, "HubTerminal SolidBody builder/resolver checks failed"):
		passed += 1
	# Layer-1-only body must NOT resolve as an interactable (prompt safety).
	var plain := Node3D.new()
	var layer1_body := StaticBody3D.new()
	layer1_body.collision_layer = world_layer
	layer1_body.collision_mask = 0
	var l1_shape := CollisionShape3D.new()
	var l1_box := BoxShape3D.new()
	l1_box.size = Vector3(0.5, 1.0, 0.5)
	l1_shape.shape = l1_box
	layer1_body.add_child(l1_shape)
	plain.add_child(layer1_body)
	if _expect(failures, _resolve_interactable_like_player(layer1_body) == null and _resolve_interactable_like_player(fake) == fake,
			"layer-1-only solid must not resolve; direct interactable Area still resolves"):
		passed += 1
	plain.free()
	fake.free()
	# SupplyCache builder/resolver.
	var cache_host := FakeSolidInteractable.new()
	var cache_body: StaticBody3D = INTERACT_SOLID.build_solid_body(cache_host, csz, cct)
	var cache_cs: CollisionShape3D = cache_body.get_node_or_null("SolidShape") as CollisionShape3D
	if _expect(failures, cache_body.name == "SolidBody" and cache_body.collision_layer == want_layer and cache_body.collision_mask == 0
			and cache_host.get_child_count() == 1 and cache_cs != null and cache_cs.shape is BoxShape3D
			and (cache_cs.shape as BoxShape3D).size.is_equal_approx(csz) and cache_cs.position.is_equal_approx(cct)
			and _resolve_interactable_like_player(cache_body) == cache_host,
			"SupplyCache SolidBody builder/layer/resolver failed"):
		passed += 1
	cache_host.free()

	# --- 3. Source wiring: HubTerminal / SupplyCache use the shared helper + getters ------------
	var ht_src: String = _source_text("res://scripts/level/hub_terminal.gd")
	var ht_ok := true
	for tok in ["interact_solid.gd", "INTERACT_SOLID.hub_terminal_spec(terminal_type)", "INTERACT_SOLID.build_solid_body(self",
			"SolidBody", "SolidShape", "get_solid_body()", "get_solid_collider()", "GameConfig"]:
		if ht_src.find(tok) == -1:
			ht_ok = false
			failures.append("hub_terminal.gd missing solid-physics token '%s'" % tok)
	if _expect(failures, ht_ok and ht_src.find("func _model_id_for_type()") != -1 and ht_src.find("INTERACT_SOLID.hub_terminal_model_id") != -1,
			"hub_terminal.gd solid-body wiring incomplete"):
		passed += 1
	var sc_src: String = _source_text("res://scripts/level/supply_cache.gd")
	var sc_ok := true
	for tok in ["interact_solid.gd", "INTERACT_SOLID.supply_cache_spec()", "INTERACT_SOLID.build_solid_body(self",
			"SolidBody", "SolidShape", "get_solid_body()", "get_solid_collider()"]:
		if sc_src.find(tok) == -1:
			sc_ok = false
			failures.append("supply_cache.gd missing solid-physics token '%s'" % tok)
	if _expect(failures, sc_ok, "supply_cache.gd solid-body wiring incomplete"):
		passed += 1
	var helper_src: String = _source_text("res://scripts/level/interact_solid.gd")
	if _expect(failures, helper_src.find("GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT") != -1
			and helper_src.find("body.collision_mask = 0") != -1 and helper_src.find("body.name = \"SolidBody\"") != -1
			and helper_src.find("shape.name = \"SolidShape\"") != -1 and helper_src.find("BoxShape3D.new()") != -1,
			"interact_solid.gd layer/mask/body/shape contract incomplete"):
		passed += 1

	# --- 4. All 9 terminals (6 hub + 3 airlock) map to a valid spec; hub spawns/props clear -----
	var air_src: String = _source_text("res://scripts/level/airlock.gd")
	var air_types := ["vending", "ready_check", "host_override"]
	var all_type_specs_ok := true
	for d_v in FacilityGenerator.HUB_TERMINAL_DEFS:
		var dd: Dictionary = d_v
		var sp3: Dictionary = INTERACT_SOLID.hub_terminal_spec(str(dd["type"]))
		if not sp3.has("size") or not sp3.has("center"):
			all_type_specs_ok = false
	for at in air_types:
		var sp4: Dictionary = INTERACT_SOLID.hub_terminal_spec(at)
		if not sp4.has("size") or not sp4.has("center") or air_src.find("\"type\": \"%s\"" % at) == -1:
			all_type_specs_ok = false
	if _expect(failures, all_type_specs_ok and FacilityGenerator.HUB_TERMINAL_DEFS.size() + air_types.size() == 9,
			"all 6 hub + 3 airlock HubTerminal types must resolve to a valid solid spec"):
		passed += 1
	# Hub terminals face the hall centre (Basis.looking_at(toward, UP)); spawn ring points and the
	# 1.2 m front approach must stay clear of every solid box (player radius 0.35 m).
	var hub_clear := true
	var hub_spawns: Array[Vector3] = []
	for k in FacilityGenerator.HUB_SPAWN_RING_COUNT:
		var ang: float = TAU * float(k) / float(FacilityGenerator.HUB_SPAWN_RING_COUNT)
		hub_spawns.append(Vector3(cos(ang), 0.0, sin(ang)) * FacilityGenerator.HUB_SPAWN_RING_RADIUS + Vector3(0.0, 0.05, 0.0))
	var hub_rects: Array = []
	for d_v in FacilityGenerator.HUB_TERMINAL_DEFS:
		var dd: Dictionary = d_v
		var tpos: Vector3 = dd["pos"]
		var sp5: Dictionary = INTERACT_SOLID.hub_terminal_spec(str(dd["type"]))
		var toward := Vector3(-tpos.x, 0.0, -tpos.z).normalized()
		var basis: Basis = Basis.looking_at(toward, Vector3.UP)
		var sz5: Vector3 = sp5["size"]
		var ct5: Vector3 = sp5["center"]
		# Inside hub walls with margin.
		if absf(tpos.x) + sz5.x * 0.5 > 14.4 or absf(tpos.z) + sz5.z * 0.5 > 11.4:
			hub_clear = false
			failures.append("hub terminal %s solid box too close to hall wall" % str(dd["type"]))
		# Clear of the central mainframe desk/spire footprint.
		for oth_v in FacilityGenerator.HUB_TERMINAL_DEFS:
			var oth: Dictionary = oth_v
			if oth["type"] == dd["type"]:
				continue
			var op: Vector3 = oth["pos"]
			if Vector2(tpos.x - op.x, tpos.z - op.z).length() < 2.0:
				hub_clear = false
		hub_rects.append({"pos": tpos, "basis": basis, "center": ct5, "size": sz5})
		for spw in hub_spawns:
			if _point_solid_distance(spw, basis, tpos, ct5, sz5) < 0.35:
				hub_clear = false
				failures.append("hub spawn %s inside %s terminal solid box" % [str(spw), str(dd["type"])])
		# Front interaction spot (1.2 m out along local -Z / toward centre) is outside the box.
		var front_w: Vector3 = tpos + basis * Vector3(0.0, 0.0, -1.2) + Vector3(0.0, 0.05, 0.0)
		if _point_solid_distance(front_w, basis, tpos, ct5, sz5) < 0.25:
			hub_clear = false
			failures.append("hub terminal %s blocks 1.2 m front approach" % str(dd["type"]))
		# Floor marker at local z=-0.62 stays outside the solid box.
		var marker_w: Vector3 = tpos + basis * Vector3(0.0, 0.02, -0.62)
		if _point_solid_distance(marker_w, basis, tpos, ct5, sz5) <= 0.02:
			hub_clear = false
			failures.append("hub terminal %s solid box covers the floor marker strip" % str(dd["type"]))
	if _expect(failures, hub_clear, "hub terminals/spawn ring/front approaches/floor markers overlap solids"):
		passed += 1
	# Airlock terminals (same facing rule): solid boxes fit inside the hold walls and clear the
	# pod spawn points (player radius 0.35 m).
	var air_clear := true
	var air_tpos: Array = [Vector3(-6.45, 0.0, -0.55), Vector3(6.45, 0.0, 0.6), Vector3(4.6, 0.0, -4.25)]
	var air_spawns: Array[Vector3] = []
	for sx in [-4.2, -1.4, 1.4, 4.2]:
		for sz6 in [1.3, 2.9]:
			air_spawns.append(Vector3(float(sx), 0.06, float(sz6)))
	for i in air_tpos.size():
		var ap: Vector3 = air_tpos[i]
		var sp6: Dictionary = INTERACT_SOLID.hub_terminal_spec(air_types[i])
		var toward6 := Vector3(-ap.x, 0.0, -ap.z).normalized()
		var basis6: Basis = Basis.looking_at(toward6, Vector3.UP)
		var sz7: Vector3 = sp6["size"]
		var ct7: Vector3 = sp6["center"]
		if absf(ap.x) + sz7.x * 0.5 + 0.05 > 7.0 and absf(toward6.x) > 0.5:
			pass
		# Conservative footprint radius inside room bounds x +-7, z +-5.
		var rad: float = Vector2(sz7.x, sz7.z).length() * 0.5 + Vector2(ct7.x, ct7.z).length()
		if absf(ap.x) + rad > 7.0 - 0.1 or absf(ap.z) + rad > 5.0 - 0.1:
			# Only fail when the oriented box actually crosses a wall (use its corners).
			for cx in [-1.0, 1.0]:
				for cz in [-1.0, 1.0]:
					var corner: Vector3 = ap + basis6 * (Vector3(ct7.x + cx * sz7.x * 0.5, 0.0, ct7.z + cz * sz7.z * 0.5))
					if absf(corner.x) > 6.95 or absf(corner.z) > 4.95:
						air_clear = false
						failures.append("airlock terminal %s solid corner outside hold wall (%s)" % [air_types[i], str(corner)])
		for aproach_sp in air_spawns:
			if _point_solid_distance(aproach_sp, basis6, ap, ct7, sz7) < 0.35:
				air_clear = false
				failures.append("airlock spawn %s inside %s terminal solid box" % [str(aproach_sp), air_types[i]])
	if _expect(failures, air_clear, "airlock terminals overlap hold walls or pod spawn points"):
		passed += 1

	# --- 5. SupplyCache placement: solid footprint stays inside room walls / clear of spawns ---
	var cache_clear := true
	var cache_radius: float = Vector2(csz.x, csz.z).length() * 0.5
	var gen := FacilityGenerator.new()
	for seed_v in [1234, 4242, 7777]:
		for fl in [1, 2, 5, 10, 12]:
			var plan: Dictionary = gen.generate(seed_v, fl)
			var rooms: Array = plan["rooms"]
			for cd_v in (plan["caches"] as Array):
				var cd: Dictionary = cd_v
				var crid: int = int(cd.get("room", -1))
				var cpos: Vector3 = cd.get("position", Vector3.ZERO)
				if crid <= 0 or crid >= rooms.size():
					cache_clear = false
					continue
				var room: Dictionary = rooms[crid]
				var rc: Vector3 = room["center"]
				var rsz: Vector2 = room["size"]
				# Solid box has ~0.73 m half-diagonal (worst-case rotation); footprint must stay
				# inside the room and away from the doorway centre lanes.
				if absf(cpos.x - rc.x) + cache_radius > rsz.x * 0.5 - 0.35 or absf(cpos.z - rc.z) + cache_radius > rsz.y * 0.5 - 0.35:
					cache_clear = false
					failures.append("seed=%d floor=%d cache %d solid footprint too close to wall" % [seed_v, fl, int(crid)])
				var start_center: Vector3 = (rooms[0] as Dictionary)["center"]
				var ssz: Vector2 = (rooms[0] as Dictionary)["size"]
				if crid == 0 or (absf(cpos.x - start_center.x) < ssz.x * 0.5 + cache_radius
						and absf(cpos.z - start_center.z) < ssz.y * 0.5 + cache_radius):
					cache_clear = false
					failures.append("seed=%d floor=%d cache solid overlaps start-room spawn area" % [seed_v, fl])
	if _expect(failures, cache_clear and cache_radius <= 0.78, "SupplyCache solid footprint wall/start-room clearance failed (radius %.2f)" % cache_radius):
		passed += 1
	return _result(failures, passed)

# ---------------------------------------------------------------------------
# 17. Ground-surface query (facility footsteps: water puddle > metal > concrete)
# ---------------------------------------------------------------------------

static func _surface_bounds_for_rooms(rooms: Array) -> Rect2:
	if rooms.is_empty():
		return Rect2()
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
	return Rect2(min_x, min_z, max_x - min_x, max_z - min_z)


static func _puddle_covered(x: float, z: float, puddles: PackedVector3Array, skip_index: int = -1) -> bool:
	for i in puddles.size():
		if i == skip_index:
			continue
		var p: Vector3 = puddles[i]
		var dx: float = x - p.x
		var dz: float = z - p.y
		if dx * dx + dz * dz <= p.z * p.z:
			return true
	return false


static func _metal_rect_covered(x: float, z: float, metal_rects: Array) -> bool:
	for i in metal_rects.size():
		var r: Dictionary = metal_rects[i]
		if absf(x - float(r["cx"])) <= float(r["hx"]) and absf(z - float(r["cz"])) <= float(r["hz"]):
			return true
	return false


static func _drain_covered(x: float, z: float, drains: Array) -> bool:
	for i in drains.size():
		var d: Dictionary = drains[i]
		var dx: float = x - float(d["cx"])
		var dz: float = z - float(d["cz"])
		var hl: float = float(d["half_len"])
		var hw: float = float(d["half_width"])
		if bool(d["axis_x"]):
			if absf(dx) <= hl and absf(dz) <= hw:
				return true
		else:
			if absf(dz) <= hl and absf(dx) <= hw:
				return true
	return false


static func test_surface_query() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var allowed: Array[String] = ["concrete", "metal", "water"]
	# --- 1. Synthetic precedence / bounds / strip orientation --------------------------------
	var s_bounds := Rect2(-10.0, -10.0, 20.0, 20.0)
	var s_puddles: PackedVector3Array = PackedVector3Array([Vector3(0.0, 0.0, 0.5)])
	var s_drains: Array = [
		{"axis_x": true, "cx": 7.0, "cz": 0.0, "half_len": 2.0, "half_width": 0.19},
		{"axis_x": false, "cx": -7.0, "cz": -4.0, "half_len": 1.5, "half_width": 0.19},
	]
	var s_metals: Array = [{"cx": 0.0, "cz": 0.0, "hx": 5.0, "hz": 5.0, "archetype": "reactor_hall"}]
	if _expect(failures, SURFACE_QUERY.surface_at(Vector3(0.0, 0.0, 0.0), s_puddles, s_drains, s_metals, s_bounds) == "water"
			and SURFACE_QUERY.surface_at(Vector3(0.4, 0.0, 0.0), s_puddles, s_drains, s_metals, s_bounds) == "water",
			"puddle center/inside not reporting water"):
		passed += 1
	if _expect(failures, SURFACE_QUERY.surface_at(Vector3(0.8, 0.0, 0.0), s_puddles, s_drains, s_metals, s_bounds) == "metal"
			and SURFACE_QUERY.surface_at(Vector3(0.0, 0.0, 4.9), s_puddles, s_drains, s_metals, s_bounds) == "metal"
			and SURFACE_QUERY.surface_at(Vector3(-5.2, 0.0, 0.0), s_puddles, s_drains, s_metals, s_bounds) == "concrete",
			"metal-decked rect mapping/boundary wrong"):
		passed += 1
	if _expect(failures, SURFACE_QUERY.surface_at(Vector3(7.0, 0.0, 0.0), s_puddles, s_drains, s_metals, s_bounds) == "metal"
			and SURFACE_QUERY.surface_at(Vector3(7.0, 0.0, 0.18), s_puddles, s_drains, s_metals, s_bounds) == "metal"
			and SURFACE_QUERY.surface_at(Vector3(7.0, 0.0, 0.35), s_puddles, s_drains, s_metals, s_bounds) == "concrete"
			and SURFACE_QUERY.surface_at(Vector3(-7.0, 0.0, -2.5), s_puddles, s_drains, s_metals, s_bounds) == "metal"
			and SURFACE_QUERY.surface_at(Vector3(-6.8, 0.0, -2.5), s_puddles, s_drains, s_metals, s_bounds) == "concrete",
			"X/Z corridor drain strip extent/orientation wrong"):
		passed += 1
	if _expect(failures, SURFACE_QUERY.surface_at(Vector3(11.0, 0.0, 0.0), s_puddles, s_drains, s_metals, s_bounds) == "concrete"
			and SURFACE_QUERY.surface_at(Vector3(0.0, 0.0, 10.5), s_puddles, s_drains, s_metals, s_bounds) == "concrete"
			and SURFACE_QUERY.surface_at(Vector3(-9999.0, 0.0, 9999.0), s_puddles, s_drains, s_metals, s_bounds) == "concrete"
			and SURFACE_QUERY.surface_at(Vector3(0.0, 5.0, 0.0), s_puddles, s_drains, s_metals, s_bounds) == "water",
			"out-of-range bounds or Y-independence wrong"):
		passed += 1

	# --- 2. Generated geometry zones: hero mapping, drains, puddles, exact recording --------
	var gen := FacilityGenerator.new()
	var plans_to_build: Array = [[1234, 1], [1234, 5], [1234, 6], [4242, 3]]
	var hero_surfaces: Dictionary = {}
	var all_ok := true
	var puddle_count := 0
	var drain_count := 0
	var metal_rect_count := 0
	for pf_v in plans_to_build:
		var pf: Array = pf_v
		var seed_v: int = int(pf[0])
		var fl: int = int(pf[1])
		var tag := "seed=%d floor=%d" % [seed_v, fl]
		var plan: Dictionary = gen.generate(seed_v, fl)
		var parent := Node3D.new()
		var geo: Dictionary = gen.build_geometry(parent, plan)
		var zones_v: Variant = geo.get("surface_zones", null)
		if not (zones_v is Dictionary):
			failures.append("%s geometry did not return surface_zones" % tag)
			parent.free()
			continue
		var zones: Dictionary = zones_v
		var puddles: PackedVector3Array = zones.get("puddles", PackedVector3Array())
		var drains: Array = zones.get("drains", [])
		var metals: Array = zones.get("metal_rects", [])
		var rooms: Array = plan["rooms"]
		var edges: Array = plan["edges"]
		var bounds: Rect2 = _surface_bounds_for_rooms(rooms)
		puddle_count += puddles.size()
		drain_count += drains.size()
		metal_rect_count += metals.size()
		# Exact source accounting: 2 common puddles per room + 2 hero puddles per hero room +
		# 1 (2 if corridor interior length > 7 m) puddles per corridor; 1 drain per corridor.
		var hero_count := 0
		var expect_metal := 0
		for r_v in rooms:
			var r: Dictionary = r_v
			if bool(r.get("is_hero", false)):
				hero_count += 1
				if FacilityGenerator.SURFACE_METAL_HERO_ARCHETYPES.has(str(r.get("hero_archetype", ""))):
					expect_metal += 1
		var expect_puddles: int = rooms.size() * 2 + hero_count * 2
		for e_v in edges:
			var e: Dictionary = e_v
			var gap: float = ((e["door_b"] as Vector3) - (e["door_a"] as Vector3)).length()
			var clen: float = maxf(0.6, gap - FacilityGenerator.WALL_T)
			expect_puddles += 1 + (1 if clen > 7.0 else 0)
		if _expect(failures, puddles.size() == expect_puddles and drains.size() == edges.size() and metals.size() == expect_metal,
				"%s zone counts puddles=%d (want %d) drains=%d (want %d) metal_rects=%d (want %d)" % [tag, puddles.size(), expect_puddles, drains.size(), edges.size(), metals.size(), expect_metal]):
			passed += 1
		# Recorded puddle radii are visual radius * 0.9 => overall 0.27..0.855 m.
		var radii_ok := true
		for p_v in puddles:
			var p: Vector3 = p_v
			if p.z < 0.27 - 0.001 or p.z > 0.855 + 0.001:
				radii_ok = false
				failures.append("%s puddle radius %.3f outside scaled 0.27..0.855" % [tag, p.z])
		if _expect(failures, radii_ok, "%s puddle recorded radius scale wrong" % tag):
			passed += 1
		# Drain centres/extents match every corridor's midpoint and inner length (half_width 0.19).
		var drains_ok := drains.size() == edges.size()
		for ei in edges.size():
			if ei >= drains.size():
				break
			var ed: Dictionary = edges[ei]
			var mid: Vector3 = ((ed["door_a"] as Vector3) + (ed["door_b"] as Vector3)) * 0.5
			var gap2: float = ((ed["door_b"] as Vector3) - (ed["door_a"] as Vector3)).length()
			var clen2: float = maxf(0.6, gap2 - FacilityGenerator.WALL_T)
			var dd: Dictionary = drains[ei]
			if not is_equal_approx(float(dd["cx"]), mid.x) or not is_equal_approx(float(dd["cz"]), mid.z) \
					or not is_equal_approx(float(dd["half_len"]), (clen2 - 0.2) * 0.5) or not is_equal_approx(float(dd["half_width"]), 0.19):
				drains_ok = false
				failures.append("%s drain %d geometry mismatch %s" % [tag, ei, str(dd)])
		if _expect(failures, drains_ok, "%s drain zone records do not match corridor drains" % tag):
			passed += 1
		# Hero mapping: reactor_hall + lift_bay -> metal; specimen_chamber/collapsed_storage/
		# control_archive -> concrete; every hero room has (or lacks) a matching metal rect.
		for r_v in rooms:
			var r: Dictionary = r_v
			if not bool(r.get("is_hero", false)):
				continue
			var arch: String = str(r.get("hero_archetype", ""))
			var expect_s: String = "metal" if FacilityGenerator.SURFACE_METAL_HERO_ARCHETYPES.has(arch) else "concrete"
			var rc: Vector3 = r["center"]
			var val: String = SURFACE_QUERY.surface_at(Vector3(rc.x, 0.0, rc.z), puddles, drains, metals, bounds)
			var found_rect := false
			for m_v in metals:
				var mr: Dictionary = m_v
				if absf(float(mr["cx"]) - rc.x) < 0.01 and absf(float(mr["cz"]) - rc.z) < 0.01:
					found_rect = true
					var rsz: Vector2 = r["size"]
					if not is_equal_approx(float(mr["hx"]), rsz.x * 0.5) or not is_equal_approx(float(mr["hz"]), rsz.y * 0.5) \
							or str(mr.get("archetype", "")) != arch:
						failures.append("%s hero %s metal rect extents/archetype mismatch" % [tag, arch])
			if found_rect != (expect_s == "metal"):
				failures.append("%s hero %s metal rect presence wrong (found=%s expect=%s)" % [tag, arch, str(found_rect), expect_s])
			if not hero_surfaces.has(arch):
				hero_surfaces[arch] = val
			elif hero_surfaces[arch] != val:
				# Same kind may differ only if a puddle happens to cover its centre (water).
				if not (hero_surfaces[arch] == "water" and val == expect_s) and not (val == "water" and hero_surfaces[arch] == expect_s):
					failures.append("%s hero %s surface inconsistent %s vs %s" % [tag, arch, val, str(hero_surfaces[arch])])
			var center_ok: bool = val == expect_s
			if val == "water" and _puddle_covered(rc.x, rc.z, puddles):
				# Precedence: a puddle on the centre overrides metal; still confirm the room deck
				# away from the puddle reads the expected material.
				var probe_x: float = rc.x + 3.0
				var val2: String = SURFACE_QUERY.surface_at(Vector3(probe_x, 0.0, rc.z), puddles, drains, metals, bounds)
				center_ok = (val2 == expect_s) if not _puddle_covered(probe_x, rc.z, puddles) else true
			if not center_ok:
				failures.append("%s hero %s centre surface '%s' != expected '%s'" % [tag, arch, val, expect_s])
			if allowed.find(val) == -1:
				all_ok = false
		# Standard / start / console room centres never read metal.
		for r_v in rooms:
			var r: Dictionary = r_v
			if bool(r.get("is_hero", false)):
				continue
			var rc2: Vector3 = r["center"]
			var val3: String = SURFACE_QUERY.surface_at(Vector3(rc2.x, 0.0, rc2.z), puddles, drains, metals, bounds)
			if val3 == "metal" or (val3 != "concrete" and val3 != "water"):
				failures.append("%s non-hero room %d centre surface '%s' should be concrete/water" % [tag, int(r["id"]), val3])
				all_ok = false
		# Corridor drain centreline metal (unless puddle) vs near-wall lateral concrete.
		var corr_metal_seen := 0
		var corr_wall_concrete_seen := 0
		for di in drains.size():
			var d: Dictionary = drains[di]
			var cx: float = float(d["cx"])
			var cz: float = float(d["cz"])
			var hl: float = float(d["half_len"])
			var hw: float = float(d["half_width"])
			var is_x: bool = bool(d["axis_x"])
			var along_offsets: Array[float] = [0.0, -0.6, 0.6, -1.2, 1.2]
			var got_metal := false
			for off in along_offsets:
				if absf(off) > hl - 0.05:
					continue
				var px: float = cx + (float(off) if is_x else 0.0)
				var pz: float = cz + (0.0 if is_x else float(off))
				var dv: String = SURFACE_QUERY.surface_at(Vector3(px, 0.0, pz), puddles, drains, metals, bounds)
				if _puddle_covered(px, pz, puddles):
					if dv != "water":
						failures.append("%s corridor drain point in puddle '%s' != water" % [tag, dv])
				else:
					if dv != "metal":
						failures.append("%s corridor drain centreline '%s' != metal (drain %d off %.1f)" % [tag, dv, di, float(off)])
					else:
						got_metal = true
						break
			if got_metal:
				corr_metal_seen += 1
			# Near-wall lateral (0.75 m off centre: corridor half-width 1.15 m) must be concrete unless puddle.
			var got_concrete := false
			for lat_v in [0.75, -0.75, 0.62, -0.62, 0.9, -0.9]:
				var lat: float = float(lat_v)
				for off2 in [0.0, -0.5, 0.5]:
					if absf(float(off2)) > hl - 0.05:
						continue
					var wx: float = cx + (float(off2) if is_x else lat)
					var wz: float = cz + (lat if is_x else float(off2))
					if _puddle_covered(wx, wz, puddles) or _metal_rect_covered(wx, wz, metals) or _drain_covered(wx, wz, drains):
						continue
					var wv: String = SURFACE_QUERY.surface_at(Vector3(wx, 0.0, wz), puddles, drains, metals, bounds)
					if wv == "concrete":
						got_concrete = true
						break
					else:
						failures.append("%s corridor near-wall lateral '%s' != concrete" % [tag, wv])
				if got_concrete:
					break
			if got_concrete:
				corr_wall_concrete_seen += 1
		if _expect(failures, corr_metal_seen == drains.size() and corr_wall_concrete_seen == drains.size(),
				"%s corridor drain checks metal=%d concrete=%d of %d" % [tag, corr_metal_seen, corr_wall_concrete_seen, drains.size()]):
			passed += 1
		# Puddle centres -> water; just outside radius -> concrete/metal/other-puddle as modelled,
		# never water from this puddle.
		var puddle_ok := true
		var outside_concrete := 0
		for pi in puddles.size():
			var p2: Vector3 = puddles[pi]
			var cv: String = SURFACE_QUERY.surface_at(Vector3(p2.x, 0.0, p2.y), puddles, drains, metals, bounds)
			if cv != "water":
				puddle_ok = false
				failures.append("%s puddle %d centre '%s' != water" % [tag, pi, cv])
			var ox: float = p2.x + p2.z + 0.06
			var oz: float = p2.y
			var ov: String = SURFACE_QUERY.surface_at(Vector3(ox, 0.0, oz), puddles, drains, metals, bounds)
			if _puddle_covered(ox, oz, puddles):
				if ov != "water":
					puddle_ok = false
					failures.append("%s puddle %d outside hits other puddle but '%s'" % [tag, pi, ov])
			elif _drain_covered(ox, oz, drains) or _metal_rect_covered(ox, oz, metals):
				if ov != "metal":
					puddle_ok = false
					failures.append("%s puddle %d outside in metal zone but '%s'" % [tag, pi, ov])
			else:
				if ov != "concrete":
					puddle_ok = false
					failures.append("%s puddle %d just-outside '%s' != concrete" % [tag, pi, ov])
				else:
					outside_concrete += 1
		if _expect(failures, puddle_ok and outside_concrete >= maxi(1, puddles.size() / 2),
				"%s puddle centre/just-outside checks failed (concrete-outside=%d/%d)" % [tag, outside_concrete, puddles.size()]):
			passed += 1
		# All sampled values within allowed set; out-of-bounds safe.
		var vals_ok := true
		for gx in range(-2, 18):
			for gz in range(-2, 12):
				var wp: Vector3 = Vector3(bounds.position.x + bounds.size.x * float(gx) / 20.0, 0.0, bounds.position.y + bounds.size.y * float(gz) / 14.0)
				if allowed.find(SURFACE_QUERY.surface_at(wp, puddles, drains, metals, bounds)) == -1:
					vals_ok = false
		if SURFACE_QUERY.surface_at(Vector3(bounds.end.x + 50.0, 0.0, 0.0), puddles, drains, metals, bounds) != "concrete" \
				or SURFACE_QUERY.surface_at(Vector3(-99999.0, 0.0, 99999.0), puddles, drains, metals, bounds) != "concrete":
			vals_ok = false
		if _expect(failures, vals_ok, "%s surface query returned non-allowed value or leaked out-of-bounds" % tag):
			passed += 1
		# Determinism: rebuilding the same plan produces identical zones.
		if seed_v == 1234 and fl == 6:
			var parent_b := Node3D.new()
			var geo_b: Dictionary = gen.build_geometry(parent_b, plan)
			var zones_b: Dictionary = geo_b.get("surface_zones", {}) as Dictionary
			var same: bool = str(zones.get("puddles", PackedVector3Array())) == str(zones_b.get("puddles", PackedVector3Array())) \
				and str(zones.get("drains", [])) == str(zones_b.get("drains", [])) \
				and str(zones.get("metal_rects", [])) == str(zones_b.get("metal_rects", []))
			if _expect(failures, same, "%s surface zones not deterministic across rebuilds" % tag):
				passed += 1
			parent_b.free()
		parent.free()
		if not all_ok:
			break
	# All 5 hero archetypes covered by the built plans + exact mapping.
	for arch_v in ["reactor_hall", "lift_bay", "specimen_chamber", "collapsed_storage", "control_archive"]:
		var want_s: String = "metal" if FacilityGenerator.SURFACE_METAL_HERO_ARCHETYPES.has(arch_v) else "concrete"
		if not hero_surfaces.has(arch_v):
			failures.append("hero archetype %s never built in surface-query test set" % arch_v)
		elif hero_surfaces[arch_v] != want_s:
			failures.append("hero archetype %s centre surface '%s' != '%s'" % [arch_v, str(hero_surfaces[arch_v]), want_s])
	if _expect(failures, hero_surfaces.size() == 5 and FacilityGenerator.SURFACE_METAL_HERO_ARCHETYPES.size() == 2,
			"hero mapping set incomplete or metal archetype list changed: %s" % str(hero_surfaces)):
		passed += 1
	if _expect(failures, puddle_count > 0 and drain_count > 0 and metal_rect_count > 0 and all_ok,
			"no surface zones recorded or sampled values invalid"):
		passed += 1

	# --- 3. API + source wiring contract ----------------------------------------------------
	var gr_src: String = _source_text("res://scripts/level/facility_generator.gd")
	var fac_src: String = _source_text("res://scripts/level/facility.gd")
	var sq_src: String = _source_text("res://scripts/level/surface_query.gd")
	if _expect(failures, gr_src.find("\"surface_zones\": {") != -1 and gr_src.find("\"puddles\": _surface_puddles") != -1
			and gr_src.find("\"drains\": _surface_drains") != -1 and gr_src.find("\"metal_rects\": _surface_metal_rects") != -1
			and gr_src.find("SURFACE_PUDDLE_RADIUS_SCALE := 0.9") != -1 and gr_src.find("SURFACE_DRAIN_HALF_WIDTH := 0.19") != -1
			and gr_src.find("SURFACE_METAL_HERO_ARCHETYPES: Array[String] = [\"reactor_hall\", \"lift_bay\"]") != -1,
			"generator surface-zone recording contract incomplete"):
		passed += 1
	if _expect(failures, fac_src.find("func get_surface_at(world_pos: Vector3) -> String") != -1
			and fac_src.find("SURFACE_QUERY.surface_at(world_pos, _surface_puddles, _surface_drains, _surface_metal_rects, _surface_bounds)") != -1
			and fac_src.find("func get_surface_zones() -> Dictionary") != -1
			and fac_src.find("geo.get(\"surface_zones\"") != -1
			and fac_src.find("_compute_surface_bounds(rooms)") != -1
			and fac_src.find("surface_query.gd") != -1,
			"facility get_surface_at/get_surface_zones API wiring incomplete"):
		passed += 1
	if _expect(failures, sq_src.find("SURFACE_CONCRETE := \"concrete\"") != -1 and sq_src.find("SURFACE_METAL := \"metal\"") != -1
			and sq_src.find("SURFACE_WATER := \"water\"") != -1
			and sq_src.find("# 1) Water puddles") != -1 and sq_src.find("# 2) Corridor centreline") != -1 and sq_src.find("# 3) Metal-decked") != -1
			and sq_src.find("# 1) Water puddles") < sq_src.find("# 2) Corridor centreline")
			and sq_src.find("# 2) Corridor centreline") < sq_src.find("# 3) Metal-decked")
			and sq_src.find("bounds.size.x <= 0.0") != -1,
			"surface_query.gd precedence/bounds contract incomplete"):
		passed += 1
	return _result(failures, passed)


# ---------------------------------------------------------------------------
# 18b. Airlock Elevator lift vestibule (enclosed lift-car hide room)
# ---------------------------------------------------------------------------
# The exit-room Airlock Elevator is a real enclosed lift-car vestibule built around the
# `elevator_arch` art: worn concrete/steel shell, one world-layer StaticBody3D (`LiftRoomBody`)
# with seven box colliders, and a 3.3 m x 2.95 m doorway facing the approach direction (local
# -Z). Standing inside hides players from enemies (BaseEnemy._is_player_alive()); the doorway
# threshold and the outside approach are NOT hidden.

const LIFT_FACILITY_SCRIPT_PATH := "res://scripts/level/facility.gd"


static func _lift_room_script() -> Script:
	var res: Resource = load(LIFT_FACILITY_SCRIPT_PATH)
	return res as Script if res is Script else null


static func test_lift_hide_room_contract() -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	var scr: Script = _lift_room_script()
	if not _expect(failures, scr != null, "facility.gd script missing for lift hide room contract"):
		return _result(failures, passed)
	var consts: Dictionary = scr.get_script_constant_map()
	var c_half_w: float = float(consts.get("LIFT_ROOM_HALF_W", -1.0))
	var c_front_z: float = float(consts.get("LIFT_ROOM_FRONT_Z", 99.0))
	var c_back_z: float = float(consts.get("LIFT_ROOM_BACK_Z", -99.0))
	var c_height: float = float(consts.get("LIFT_ROOM_HEIGHT", -1.0))
	var c_wall_t: float = float(consts.get("LIFT_ROOM_WALL_T", -1.0))
	var c_open_half_w: float = float(consts.get("LIFT_ROOM_OPEN_HALF_W", -1.0))
	var c_open_height: float = float(consts.get("LIFT_ROOM_OPEN_HEIGHT", -1.0))
	if _expect(failures, is_equal_approx(c_half_w, 2.8) and is_equal_approx(c_front_z, -2.0) and is_equal_approx(c_back_z, 2.4)
			and is_equal_approx(c_height, 3.5) and is_equal_approx(c_wall_t, 0.24) and is_equal_approx(c_open_half_w, 1.65)
			and is_equal_approx(c_open_height, 2.95),
			"lift room constants mismatch: half_w=%.2f front_z=%.2f back_z=%.2f height=%.2f wall_t=%.2f open_half_w=%.2f open_h=%.2f" % [c_half_w, c_front_z, c_back_z, c_height, c_wall_t, c_open_half_w, c_open_height]):
		passed += 1
	if _expect(failures, c_open_half_w * 2.0 >= 3.3 - 0.001 and c_open_half_w < c_half_w and c_open_height >= 2.9 and c_open_height < c_height
			and c_front_z < 0.0 and c_back_z > 0.0,
			"lift room doorway/interior proportions invalid"):
		passed += 1
	# Fits inside the 16 x 16 lift bay and inside the generator's 4.2 m lift_bay loot keep-out
	# radius around the exit-room centre, so generated loot never lands inside the lift room.
	var outer_half_x: float = c_half_w + c_wall_t
	var outer_half_z: float = c_back_z + c_wall_t
	var outer_corner_r: float = Vector2(outer_half_x, outer_half_z).length()
	if _expect(failures, outer_half_x * 2.0 <= 16.0 - 2.0 and outer_half_z * 2.0 <= 16.0 - 2.0 and outer_corner_r <= 4.2
			and (c_front_z - c_wall_t) < 0.0 and (c_front_z + c_wall_t) < 0.0,
			"lift room footprint does not fit the lift bay / generator keep-out (corner r=%.2f)" % outer_corner_r):
		passed += 1
	if _expect(failures, c_back_z - c_wall_t > 0.0 and c_height - c_wall_t > 0.0 and c_half_w - c_wall_t > 0.0,
			"lift room wall thickness intrudes into the interior"):
		passed += 1

	# ---- Instance-level hiding API without a tree (pure query math) ---------------------------
	var fac_v: Variant = scr.new()
	if not _expect(failures, fac_v is Node, "facility.gd could not be instantiated for lift room contract"):
		return _result(failures, passed)
	var fac: Node = fac_v as Node
	var api_ok: bool = fac.has_method("has_lift_hide_room") and fac.has_method("get_lift_room_bounds") and fac.has_method("is_point_in_lift_room")
	if _expect(failures, api_ok, "facility.gd missing lift hide room API (has_lift_hide_room/get_lift_room_bounds/is_point_in_lift_room)"):
		passed += 1
	if api_ok:
		if _expect(failures, bool(fac.call("has_lift_hide_room")) == false and bool(fac.call("is_point_in_lift_room", Vector3.ZERO)) == false,
				"unbuilt facility must report no lift hide room and hide no points"):
			passed += 1
		var faces: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, 1.0), Vector3(0.6, 0.0, -0.8).normalized()]
		var origins: Array[Vector3] = [Vector3(12.0, 0.0, 34.0), Vector3(40.0, 0.0, -40.0), Vector3(10.0, 0.0, -20.0)]
		for oi in faces.size():
			var face: Vector3 = faces[oi]
			var origin: Vector3 = origins[oi]
			var xf := Transform3D(Basis.looking_at(face, Vector3.UP), origin)
			fac.set("_lift_room_xf", xf)
			fac.set("_lift_room_built", true)
			if not _expect(failures, bool(fac.call("has_lift_hide_room")) == true, "has_lift_hide_room false after build (%d)" % oi):
				continue
			passed += 1
			# Local -Z is the approach / doorway direction.
			var doorway_dir: Vector3 = xf.basis * Vector3(0.0, 0.0, -1.0)
			if _expect(failures, doorway_dir.distance_to(face) < 0.001 and (xf.basis * Vector3(0.0, 0.0, 1.0)).distance_to(-face) < 0.001,
					"lift room basis does not put the doorway on local -Z toward the approach (%d)" % oi):
				passed += 1
			var b_v: Variant = fac.call("get_lift_room_bounds")
			var bounds: Dictionary = b_v if b_v is Dictionary else {}
			var keys_ok: bool = true
			for k in ["origin", "basis", "half_width", "front_z", "back_z", "height", "wall_t", "open_half_width", "open_height"]:
				if not bounds.has(k):
					keys_ok = false
			if _expect(failures, keys_ok and bounds.get("origin") == origin and bounds.get("basis") == xf.basis
					and is_equal_approx(float(bounds.get("half_width", -1.0)), c_half_w)
					and is_equal_approx(float(bounds.get("front_z", 99.0)), c_front_z)
					and is_equal_approx(float(bounds.get("back_z", -99.0)), c_back_z)
					and is_equal_approx(float(bounds.get("height", -1.0)), c_height)
					and is_equal_approx(float(bounds.get("wall_t", -1.0)), c_wall_t)
					and is_equal_approx(float(bounds.get("open_half_width", -1.0)), c_open_half_w)
					and is_equal_approx(float(bounds.get("open_height", -1.0)), c_open_height),
					"get_lift_room_bounds keys/values mismatch (%d): %s" % [oi, str(bounds)]):
				passed += 1
			# Duplicate-safe: mutating the returned dictionary must not affect the facility.
			if not bounds.is_empty():
				bounds["origin"] = Vector3(999.0, 999.0, 999.0)
				bounds["basis"] = Basis.IDENTITY
				bounds["half_width"] = -5.0
				var b2: Dictionary = fac.call("get_lift_room_bounds") as Dictionary
				if _expect(failures, b2.get("origin") == origin and b2.get("basis") == xf.basis and is_equal_approx(float(b2.get("half_width", -1.0)), c_half_w),
						"get_lift_room_bounds is not duplicate-safe (%d)" % oi):
					passed += 1
			# --- Inside points (hidden) ---
			var inside_cases: Array = [
				["elevator origin", Vector3.ZERO],
				["inside near left wall", Vector3(-(c_half_w - 0.30), 0.0, 1.0)],
				["inside near right wall", Vector3(c_half_w - 0.30, 0.0, 1.0)],
				["inside behind the arch", Vector3(0.0, 0.0, c_back_z - 0.30)],
				["just inside the front threshold", Vector3(0.0, 0.0, c_front_z + 0.13)],
				["under the roof", Vector3(0.0, c_height - 0.12, 0.5)],
			]
			for ic_v in inside_cases:
				var ic: Array = ic_v
				var wpos: Vector3 = xf * (ic[1] as Vector3)
				if _expect(failures, bool(fac.call("is_point_in_lift_room", wpos)) == true,
						"lift hide zone must include '%s' (local %s) (%d)" % [str(ic[0]), str(ic[1]), oi]):
					passed += 1
			# --- Outside points (not hidden) ---
			var outside_cases: Array = [
				["threshold plane (front_z)", Vector3(0.0, 0.0, c_front_z)],
				["just outside the front wall", Vector3(0.0, 0.0, c_front_z - 0.05)],
				["inside front inset (too close to doorway)", Vector3(0.0, 0.0, c_front_z + 0.05)],
				["outside left wall", Vector3(-(c_half_w + 0.30), 0.0, 1.0)],
				["outside right wall", Vector3(c_half_w + 0.30, 0.0, 1.0)],
				["hugging the left wall (inset margin)", Vector3(-(c_half_w - 0.10), 0.0, 1.0)],
				["hugging the right wall (inset margin)", Vector3(c_half_w - 0.10, 0.0, 1.0)],
				["behind the back wall", Vector3(0.0, 0.0, c_back_z + 0.30)],
				["hugging the back wall (inset margin)", Vector3(0.0, 0.0, c_back_z - 0.10)],
				["above the roof", Vector3(0.0, c_height + 0.20, 0.5)],
				["below the floor", Vector3(0.0, -0.05, 0.5)],
			]
			for oc_v in outside_cases:
				var oc: Array = oc_v
				var wpos2: Vector3 = xf * (oc[1] as Vector3)
				if _expect(failures, bool(fac.call("is_point_in_lift_room", wpos2)) == false,
						"lift hide zone must exclude '%s' (local %s) (%d)" % [str(oc[0]), str(oc[1]), oi]):
					passed += 1
			for dist_f in [2.0, 2.5, 4.0, 9.0]:
				var approach_pt: Vector3 = origin + face * float(dist_f)
				if _expect(failures, bool(fac.call("is_point_in_lift_room", approach_pt)) == false,
						"front approach point %.1f m toward start room must not hide player (%d)" % [float(dist_f), oi]):
					passed += 1
			if _expect(failures, bool(fac.call("is_point_in_lift_room", Vector3(NAN, 0.0, 0.0))) == false,
					"non-finite point must not count as hidden (%d)" % oi):
				passed += 1
	fac.free()

	# ---- Source wiring contract -----------------------------------------------------------------
	var src: String = _source_text(LIFT_FACILITY_SCRIPT_PATH)
	var body_block: String = _fn_block(src, "func _build_lift_hide_room(", "func _lift_room_piece(")
	var src_ok: bool = body_block != ""
	for tok in ["LiftHideRoom", "LiftRoomBody", "collision_layer = GameConfig.COLLISION_WORLD", "collision_mask = 0",
			"FrontPillarL", "FrontPillarR", "FrontHeader", "LeftWall", "RightWall", "BackWall", "Roof",
			"ThresholdStrip", "StandardMaterial3D.new()", "LIFT_ROOM_OPEN_HALF_W", "LIFT_ROOM_OPEN_HEIGHT", "LIFT_ROOM_WALL_T"]:
		if body_block.find(tok) == -1:
			src_ok = false
			failures.append("facility.gd _build_lift_hide_room missing token '%s'" % tok)
	if body_block.find("OmniLight3D") != -1 or body_block.find("SpotLight3D") != -1:
		src_ok = false
		failures.append("facility.gd _build_lift_hide_room must not add new lights (reuses elevator light)")
	var src_tail: String = src.substr(src.find("func _lift_room_piece(")) if src.find("func _lift_room_piece(") != -1 else ""
	if src.find("func has_lift_hide_room() -> bool") == -1 or src.find("func get_lift_room_bounds() -> Dictionary") == -1 or src.find("func is_point_in_lift_room(world_pos: Vector3) -> bool") == -1:
		src_ok = false
		failures.append("facility.gd lift hide room query API signatures missing")
	if src.find("_build_lift_hide_room(_elevator.transform)") == -1:
		src_ok = false
		failures.append("facility.gd _build_elevator must build the lift hide room around the elevator transform")
	# Build order: world population first, lift room last (inside _build_elevator in _ready).
	var ready_at: int = src.find("func _ready() -> void:")
	var idx_items: int = src.find("_build_items()", ready_at) if ready_at != -1 else -1
	var idx_enemies: int = src.find("_build_enemies()", ready_at) if ready_at != -1 else -1
	var idx_elev: int = src.find("_build_elevator()", ready_at) if ready_at != -1 else -1
	if ready_at == -1 or idx_items == -1 or idx_enemies == -1 or idx_elev == -1 or not (idx_items < idx_elev and idx_enemies < idx_elev):
		src_ok = false
		failures.append("facility.gd must build the lift room in _build_elevator after _build_items/_build_enemies")
	if src_tail.find("BoxShape3D.new()") == -1 or src_tail.find("CollisionShape3D.new()") == -1 or src_tail.find("BoxMesh.new()") == -1:
		src_ok = false
		failures.append("facility.gd lift room helper block missing box mesh/collider creation")
	if _expect(failures, src_ok, "facility.gd lift hide room source wiring incomplete"):
		passed += 1
	return _result(failures, passed)


static func _lift_probe_ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	## World-layer (1) raycast used by `run_lift_room_probe`; empty dictionary == unobstructed.
	if space == null:
		return {}
	var params := PhysicsRayQueryParameters3D.create(from, to, GameConfig.COLLISION_WORLD)
	params.collide_with_areas = false
	params.collide_with_bodies = true
	params.hit_from_inside = false
	return space.intersect_ray(params)


static func _lift_probe_hit_local(xf: Transform3D, hit: Dictionary) -> Vector3:
	return xf.affine_inverse() * (hit.get("position", Vector3.ZERO) as Vector3)


## Tree/physics-backed probe (windowed or headless): builds a REAL Facility in `p_host`'s tree and
## verifies the lift vestibule end to end: LiftRoomBody layer 1 / mask 0 with >= 7 box shapes,
## hiding-zone membership in world space, doorway ray clearance from the approach point to the
## elevator, and blocking rays through the side walls / back wall / roof / pillars / header.
## Usage from a harness with a SceneTree + autoloads:
##   var res: Dictionary = await load("res://tests/test_level.gd").run_lift_room_probe(host_node)
## Returns {passed, failed, failures}; restores the GameSession fields it touches.
static func run_lift_room_probe(p_host: Node, seed_val: int = 1234, floor_num: int = 1) -> Dictionary:
	var failures: Array[String] = []
	var passed := 0
	if p_host == null or not p_host.is_inside_tree():
		failures.append("lift room probe needs a host node inside the SceneTree")
		return _result(failures, passed)
	var tree: SceneTree = p_host.get_tree()
	var scr: Script = _lift_room_script()
	if not _expect(failures, scr != null and scr.can_instantiate(), "facility.gd script missing / not instantiable for lift room probe"):
		return _result(failures, passed)
	var prev_seed: int = int(GameSession.run_seed)
	var prev_floor: int = int(GameSession.floor_depth)
	var prev_scene_root: Node = GameSession.current_scene_root
	var prev_local_player: Node = GameSession.local_player
	var prev_spawn: Array = GameSession.spawn_transforms.duplicate()
	var prev_player_nodes: Dictionary = GameSession.player_nodes.duplicate()
	GameSession.run_seed = seed_val
	GameSession.floor_depth = floor_num
	var fac_v: Variant = scr.new()
	if not (fac_v is Node3D):
		GameSession.run_seed = prev_seed
		GameSession.floor_depth = prev_floor
		failures.append("facility.gd instance is not a Node3D")
		return _result(failures, passed)
	var fac: Node3D = fac_v as Node3D
	fac.name = "LiftProbeFacility"
	p_host.add_child(fac)
	# Let the physics server register the freshly added body shapes before raycasting.
	for _i in 4:
		await tree.physics_frame

	var built: bool = fac.has_method("has_lift_hide_room") and bool(fac.call("has_lift_hide_room"))
	if _expect(failures, built, "real facility has_lift_hide_room() must be true after _ready"):
		passed += 1

	# ---- Elevator interactable unchanged/outside the hide room, at exit-room centre ----
	var epos: Vector3 = fac.call("get_elevator_position") as Vector3
	var plan: Dictionary = fac.call("get_plan") as Dictionary
	var rooms: Array = plan.get("rooms", []) as Array
	var exit_center: Vector3 = Vector3.ZERO
	var start_center: Vector3 = Vector3.ZERO
	if int(plan.get("exit_room", -1)) >= 0 and int(plan.get("exit_room", -1)) < rooms.size():
		exit_center = (rooms[int(plan.get("exit_room", 0))] as Dictionary).get("center", Vector3.ZERO) as Vector3
	if int(plan.get("start_room", -1)) >= 0 and int(plan.get("start_room", -1)) < rooms.size():
		start_center = (rooms[int(plan.get("start_room", 0))] as Dictionary).get("center", Vector3.ZERO) as Vector3
	var epos_ok: bool = Vector2(epos.x - exit_center.x, epos.z - exit_center.z).length() < 0.01
	# Approach direction toward the start room (same rule as _build_elevator).
	var face := Vector3(0.0, 0.0, -1.0)
	var pts: PackedVector3Array = FacilityGenerator.compute_path(plan, epos, start_center)
	if pts.size() >= 2:
		var dd := Vector3(pts[1].x - epos.x, 0.0, pts[1].z - epos.z)
		if dd.length_squared() > 0.01:
			face = dd.normalized()
	var elev: Node = fac.get_node_or_null("AirlockElevator")
	var elev_area: Area3D = elev as Area3D
	var elev_prompt: String = str(elev.call("get_interact_prompt")) if elev != null and elev.has_method("get_interact_prompt") else ""
	if _expect(failures, epos_ok and elev_area != null and elev_area.collision_layer == GameConfig.COLLISION_INTERACT and elev_area.collision_mask == 0
			and elev_area.global_transform.origin.distance_to(epos) < 0.01 and fac.call("get_elevator_node") == elev and elev_prompt != "",
			"AirlockElevator interactable must stay at exit-room centre with its interact layer/prompt (elev=%s prompt='%s')" % [str(elev != null), elev_prompt]):
		passed += 1
	var elev_xf: Transform3D = elev_area.global_transform if elev_area != null else Transform3D.IDENTITY

	# ---- Bounds + alignment ----
	var b_v: Variant = fac.call("get_lift_room_bounds")
	var bounds: Dictionary = b_v if b_v is Dictionary else {}
	var half_w: float = float(bounds.get("half_width", 0.0))
	var front_z: float = float(bounds.get("front_z", 0.0))
	var back_z: float = float(bounds.get("back_z", 0.0))
	var height: float = float(bounds.get("height", 0.0))
	var wall_t: float = float(bounds.get("wall_t", 0.0))
	var open_half_w: float = float(bounds.get("open_half_width", 0.0))
	var open_h: float = float(bounds.get("open_height", 0.0))
	var basis: Basis = bounds.get("basis", Basis.IDENTITY) as Basis
	var origin: Vector3 = bounds.get("origin", Vector3.ZERO) as Vector3
	var xf := Transform3D(basis, origin)
	if _expect(failures, origin.distance_to(epos) < 0.01 and basis.z.distance_to(elev_xf.basis.z) < 0.001
			and (basis * Vector3(0.0, 0.0, -1.0)).distance_to(face) < 0.01
			and is_equal_approx(half_w, 2.8) and is_equal_approx(front_z, -2.0) and is_equal_approx(back_z, 2.4)
			and is_equal_approx(height, 3.5) and is_equal_approx(wall_t, 0.24) and is_equal_approx(open_half_w, 1.65) and is_equal_approx(open_h, 2.95),
			"lift room bounds mismatch or not aligned with elevator frame (origin=%s basis.z=%s face=%s)" % [str(origin), str(basis.z), str(face)]):
		passed += 1

	# ---- LiftHideRoom + LiftRoomBody ----
	var room := fac.get_node_or_null("LiftHideRoom") as Node3D
	var body := fac.find_child("LiftRoomBody", true, false) as StaticBody3D
	if _expect(failures, room != null and room.is_inside_tree() and room.global_transform.origin.distance_to(epos) < 0.01
			and room.global_transform.basis.z.distance_to(elev_xf.basis.z) < 0.001,
			"LiftHideRoom Node3D missing or not at the elevator transform"):
		passed += 1
	var shapes: Array[CollisionShape3D] = []
	if body != null:
		for ch in body.get_children():
			if ch is CollisionShape3D:
				shapes.append(ch as CollisionShape3D)
	var all_boxes: bool = shapes.size() > 0
	for cs in shapes:
		var bs := cs.shape as BoxShape3D
		if bs == null or bs.size.x <= 0.0 or bs.size.y <= 0.0 or bs.size.z <= 0.0 or not cs.position.is_finite():
			all_boxes = false
	if _expect(failures, body != null and room != null and body.get_parent() == room and body.collision_layer == GameConfig.COLLISION_WORLD
			and body.collision_mask == 0 and shapes.size() >= 7 and all_boxes,
			"LiftRoomBody must be one StaticBody3D under LiftHideRoom, layer %d mask 0, >= 7 box shapes (found %s, shapes=%d, all_boxes=%s)" % [GameConfig.COLLISION_WORLD, str(body != null), shapes.size(), str(all_boxes)]):
		passed += 1
	var static_body_count := 0
	if room != null:
		for ch2 in room.get_children():
			if ch2 is StaticBody3D:
				static_body_count += 1
	if _expect(failures, room != null and static_body_count == 1, "LiftHideRoom must contain exactly one StaticBody3D (LiftRoomBody), found %d" % static_body_count):
		passed += 1
	# The elevator arch/pad at local origin sits inside the room; the lift bay floor is the floor.
	var arch_node: Node = elev.find_child("ArtElevatorArch", true, false) if elev != null else null
	var arch_inside: bool = arch_node is Node3D and bool(fac.call("is_point_in_lift_room", (arch_node as Node3D).global_position))
	if _expect(failures, arch_inside, "elevator arch must sit inside the lift hide room interior"):
		passed += 1

	# ---- Hiding-zone membership in world space ----
	var inside_ok: bool = bool(fac.call("is_point_in_lift_room", epos)) \
		and bool(fac.call("is_point_in_lift_room", xf * Vector3(0.0, 0.0, back_z - 0.4))) \
		and bool(fac.call("is_point_in_lift_room", xf * Vector3(0.0, 0.0, front_z + 0.3)))
	if _expect(failures, inside_ok, "hide zone must include the elevator position and interior points"):
		passed += 1
	var walls_in: bool = bool(fac.call("is_point_in_lift_room", xf * Vector3(-(half_w - 0.45), 0.0, 1.0))) \
		and bool(fac.call("is_point_in_lift_room", xf * Vector3(half_w - 0.45, 0.0, 1.0))) \
		and bool(fac.call("is_point_in_lift_room", xf * Vector3(-(half_w - 0.30), 0.0, -1.2))) \
		and bool(fac.call("is_point_in_lift_room", xf * Vector3(half_w - 0.30, 0.0, -1.2)))
	if _expect(failures, walls_in, "interior points near the left/right walls inside the inset bounds must be hidden"):
		passed += 1
	var front_hidden_any := false
	for dist2 in [2.5, 3.0, 4.0, 6.0]:
		if bool(fac.call("is_point_in_lift_room", epos + face * float(dist2))):
			front_hidden_any = true
	if _expect(failures, not front_hidden_any, "front approach points (2.5 m+ toward start room, epos + face*d) must not be hidden"):
		passed += 1
	var outside_ok: bool = not bool(fac.call("is_point_in_lift_room", xf * Vector3(half_w + 0.35, 0.0, 1.0))) \
		and not bool(fac.call("is_point_in_lift_room", xf * Vector3(-(half_w + 0.35), 0.0, 1.0))) \
		and not bool(fac.call("is_point_in_lift_room", xf * Vector3(0.0, 0.0, back_z + 0.35))) \
		and not bool(fac.call("is_point_in_lift_room", xf * Vector3(0.0, height + 0.25, 0.5))) \
		and not bool(fac.call("is_point_in_lift_room", xf * Vector3(0.0, 0.0, front_z))) \
		and not bool(fac.call("is_point_in_lift_room", xf * Vector3(0.0, 0.0, front_z + 0.05)))
	if _expect(failures, outside_ok, "points outside the side/back walls, above the roof or on/just inside the doorway plane must not be hidden"):
		passed += 1

	# ---- World-space physics rays ----
	var world: World3D = fac.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	if not _expect(failures, space != null, "lift room probe needs a physics world / direct_space_state"):
		space = null
	if space != null:
		# Doorway: approach point 3 m in front of the arch (local front_z - 1.0) at y = 1.2 to the
		# elevator position must be unobstructed, plus a lane sweep through the 3.3 x 2.95 opening.
		var approach: Vector3 = xf * Vector3(0.0, 1.2, front_z - 1.0)
		var target: Vector3 = xf * Vector3(0.0, 1.2, 0.0)
		var hit_door: Dictionary = _lift_probe_ray(space, approach, target)
		var door_clear: bool = hit_door.is_empty()
		if not hit_door.is_empty():
			failures.append("approach -> elevator doorway ray blocked at %s" % str(hit_door.get("position", "?")))
		var lanes: Array = [
			Vector3(-1.25, 1.0, 0.0), Vector3(1.25, 1.0, 0.0),
			Vector3(-1.25, 2.5, 0.0), Vector3(1.25, 2.5, 0.0),
			Vector3(0.0, 2.55, 0.0), Vector3(-1.25, 1.0, 0.6), Vector3(1.25, 1.0, 0.6),
		]
		for lane_v in lanes:
			var lane: Vector3 = lane_v
			var h_lane: Dictionary = _lift_probe_ray(space, xf * Vector3(lane.x, lane.y, front_z - 1.0), xf * Vector3(lane.x, lane.y, lane.z))
			if not h_lane.is_empty():
				door_clear = false
				failures.append("doorway lane %s blocked at %s (opening must stay clear)" % [str(lane), str(h_lane.get("position", "?"))])
		var h_through: Dictionary = _lift_probe_ray(space, approach, xf * Vector3(0.0, 1.2, back_z - 0.5))
		if not h_through.is_empty():
			door_clear = false
			failures.append("straight approach through the doorway to behind the arch blocked at %s" % str(h_through.get("position", "?")))
		if _expect(failures, door_clear, "lift room doorway must be unobstructed from the approach point to the elevator"):
			passed += 1

		# Side walls: rays from the interior centre into both side walls hit the inner faces.
		var side_ok := true
		var hit_r: Dictionary = _lift_probe_ray(space, xf * Vector3(0.0, 1.2, 0.0), xf * Vector3(half_w + 1.2, 1.2, 0.0))
		if hit_r.is_empty():
			side_ok = false
			failures.append("ray into the right side wall was not blocked")
		else:
			var lr: Vector3 = _lift_probe_hit_local(xf, hit_r)
			if absf(lr.x - half_w) > 0.08 or absf(lr.y - 1.2) > 0.08:
				side_ok = false
				failures.append("right side wall hit at local %s (expected inner face x=%.2f)" % [str(lr), half_w])
		var hit_l: Dictionary = _lift_probe_ray(space, xf * Vector3(0.0, 1.2, 0.0), xf * Vector3(-(half_w + 1.2), 1.2, 0.0))
		if hit_l.is_empty():
			side_ok = false
			failures.append("ray into the left side wall was not blocked")
		else:
			var ll: Vector3 = _lift_probe_hit_local(xf, hit_l)
			if absf(ll.x + half_w) > 0.08 or absf(ll.y - 1.2) > 0.08:
				side_ok = false
				failures.append("left side wall hit at local %s (expected inner face x=%.2f)" % [str(ll), -half_w])
		# Outside-in side wall rays hit the outer wall faces.
		var hit_ro: Dictionary = _lift_probe_ray(space, xf * Vector3(half_w + 1.2, 1.2, 1.0), xf * Vector3(0.0, 1.2, 1.0))
		if hit_ro.is_empty():
			side_ok = false
			failures.append("outside-in ray through the right side wall was not blocked")
		else:
			var lro: Vector3 = _lift_probe_hit_local(xf, hit_ro)
			if absf(lro.x - (half_w + wall_t)) > 0.08:
				side_ok = false
				failures.append("outside-in right wall hit at local %s (expected outer face x=%.2f)" % [str(lro), half_w + wall_t])
		if _expect(failures, side_ok, "rays through the left/right side walls must be blocked at the wall planes"):
			passed += 1

		# Back wall: inside-out and outside-in rays.
		var back_ok := true
		var hit_b: Dictionary = _lift_probe_ray(space, xf * Vector3(0.0, 1.2, 0.0), xf * Vector3(0.0, 1.2, back_z + 1.2))
		if hit_b.is_empty():
			back_ok = false
			failures.append("ray into the back wall was not blocked")
		else:
			var lb: Vector3 = _lift_probe_hit_local(xf, hit_b)
			if absf(lb.z - back_z) > 0.08:
				back_ok = false
				failures.append("back wall hit at local %s (expected inner face z=%.2f)" % [str(lb), back_z])
		var hit_bo: Dictionary = _lift_probe_ray(space, xf * Vector3(1.6, 1.1, back_z + 1.4), xf * Vector3(1.6, 1.1, 0.0))
		if hit_bo.is_empty():
			back_ok = false
			failures.append("outside-in ray through the back wall was not blocked")
		else:
			var lbo: Vector3 = _lift_probe_hit_local(xf, hit_bo)
			if absf(lbo.z - (back_z + wall_t)) > 0.08:
				back_ok = false
				failures.append("outside-in back wall hit at local %s (expected outer face z=%.2f)" % [str(lbo), back_z + wall_t])
		if _expect(failures, back_ok, "rays through the back wall must be blocked at the wall planes"):
			passed += 1

		# Roof: up from inside and down from above the room.
		var roof_ok := true
		var hit_t: Dictionary = _lift_probe_ray(space, xf * Vector3(0.0, 1.0, 0.5), xf * Vector3(0.0, height + 1.4, 0.5))
		if hit_t.is_empty():
			roof_ok = false
			failures.append("upward ray into the roof was not blocked")
		else:
			var lt: Vector3 = _lift_probe_hit_local(xf, hit_t)
			if absf(lt.y - height) > 0.08:
				roof_ok = false
				failures.append("roof hit at local %s (expected inner face y=%.2f)" % [str(lt), height])
		var hit_to: Dictionary = _lift_probe_ray(space, xf * Vector3(1.2, height + 1.2, 0.8), xf * Vector3(1.2, 1.0, 0.8))
		if hit_to.is_empty():
			roof_ok = false
			failures.append("downward ray through the roof was not blocked")
		else:
			var lto: Vector3 = _lift_probe_hit_local(xf, hit_to)
			if absf(lto.y - (height + wall_t)) > 0.08:
				roof_ok = false
				failures.append("outside roof hit at local %s (expected outer face y=%.2f)" % [str(lto), height + wall_t])
		if _expect(failures, roof_ok, "rays through the roof (inside-up and above-down) must be blocked at the roof planes"):
			passed += 1

		# Front wall around the doorway: pillars block outside the 3.3 m opening; header blocks above 2.95 m.
		var front_ok := true
		var pillar_x: float = (open_half_w + half_w) * 0.5
		for sx in [-1.0, 1.0]:
			var hit_p: Dictionary = _lift_probe_ray(space, xf * Vector3(sx * pillar_x, 1.2, front_z - 1.0), xf * Vector3(sx * pillar_x, 1.2, 0.0))
			if hit_p.is_empty():
				front_ok = false
				failures.append("front pillar ray (sx=%.0f) was not blocked" % sx)
			else:
				var lp2: Vector3 = _lift_probe_hit_local(xf, hit_p)
				if absf(lp2.z - (front_z - wall_t)) > 0.08:
					front_ok = false
					failures.append("front pillar hit at local %s (expected outer face z=%.2f)" % [str(lp2), front_z - wall_t])
		var hit_hd: Dictionary = _lift_probe_ray(space, xf * Vector3(0.0, (open_h + height) * 0.5, front_z - 1.0), xf * Vector3(0.0, (open_h + height) * 0.5, 0.0))
		if hit_hd.is_empty():
			front_ok = false
			failures.append("front header ray (above the doorway) was not blocked")
		else:
			var lhd: Vector3 = _lift_probe_hit_local(xf, hit_hd)
			if absf(lhd.z - (front_z - wall_t)) > 0.08:
				front_ok = false
				failures.append("front header hit at local %s (expected outer face z=%.2f)" % [str(lhd), front_z - wall_t])
		# The interior floor (lift bay floor) is solid at the elevator position.
		var hit_floor: Dictionary = _lift_probe_ray(space, xf * Vector3(0.0, 1.5, 0.0), xf * Vector3(0.0, -0.8, 0.0))
		if hit_floor.is_empty():
			front_ok = false
			failures.append("interior floor ray under the elevator hit nothing")
		else:
			var fy: float = (hit_floor.get("position", Vector3.ZERO) as Vector3).y
			if fy < -0.15 or fy > 0.15:
				front_ok = false
				failures.append("interior floor under the elevator at y=%.3f (expected ~0.0)" % fy)
		if _expect(failures, front_ok, "front pillars/header and the interior floor must block rays as built"):
			passed += 1

	# ---- Cleanup: free the probe facility and restore GameSession fields ----
	# Restore the GameSession fields BEFORE awaiting frames so nothing observes a dangling
	# current_scene_root while the probe facility is being freed.
	GameSession.run_seed = prev_seed
	GameSession.floor_depth = prev_floor
	GameSession.current_scene_root = prev_scene_root
	GameSession.local_player = prev_local_player
	GameSession.spawn_transforms = prev_spawn
	GameSession.player_nodes = prev_player_nodes
	fac.queue_free()
	for _i in 2:
		await tree.process_frame
	return _result(failures, passed)
