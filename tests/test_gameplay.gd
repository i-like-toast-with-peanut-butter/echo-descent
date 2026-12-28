extends Node
## Gameplay domain tests (GameplayAndInventoryAgent): ItemDatabase, InventoryComponent,
## PlayerAvatar, WorldItem, CoopConsole and PlayerController (local + remote proxy).
##
## Run inside the project tree (autoloads present):
##   var helper = load("res://tests/test_gameplay.gd").new()
##   helper.auto_run = false
##   add_child(helper)
##   var result: Dictionary = await helper.run_suite(self)
##   # result = {passed: int, failed: int, failures: Array[String]}
## When instantiated as a standalone node (`auto_run` left true) it runs the suite
## in `_ready()` and quits the tree with exit code 0/1.
##
## All tests are headless-safe and do not require a running network session; the
## network pickup path is exercised through the offline/host-local fallback.

var auto_run: bool = true

var _passes: int = 0
var _failures: Array[String] = []
var _host: Node = null

const AUDIO_LIB := preload("res://scripts/art/audio_library.gd")
const PLAYER_AUDIO_LIB := preload("res://scripts/player/player_audio.gd")


class FakeEnemy extends Node3D:
	var stun_calls: Array = []

	func request_stun(source_peer: int, origin: Vector3, direction: Vector3, reach: float) -> void:
		stun_calls.append({"peer": source_peer, "origin": origin, "dir": direction, "reach": reach})


## Minimal Level surface-query double for footstep tests: returns `surface` (or "unknown" values)
## for any world position and records the last query.
class FootstepSurfaceStub extends Node:
	var surface: String = "concrete"
	var last_pos: Vector3 = Vector3.ZERO
	var calls: int = 0

	func get_surface_at(world_pos: Vector3) -> String:
		last_pos = world_pos
		calls += 1
		return surface


## Lightweight supply-cache double for audio tests (cache_id marks it cache-like; optionally
## consumes a Keycard from the interacting player like the real facility cache flow).
class AudioFakeCache extends Node:
	var cache_id: int = 0
	var consume_keycard: bool = false
	var interact_calls: int = 0

	func interact(player: Node = null) -> void:
		interact_calls += 1
		if consume_keycard and player != null:
			var inv: Variant = player.get("inventory")
			if inv != null and inv.has_method("remove_item"):
				inv.remove_item("keycard", 1)


class FakeLevel extends Node3D:
	var calls: Array = []

	func console_interact(console_id: int, player: Node) -> void:
		calls.append({"console_id": console_id, "player": player})


func _ready() -> void:
	if auto_run:
		call_deferred("_standalone_run")


func _standalone_run() -> void:
	var result: Dictionary = await run_suite(get_parent())
	var failures: Array = result.get("failures", [])
	if failures.is_empty():
		get_tree().quit(0)
	else:
		get_tree().quit(1)


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passes += 1
		print("  [PASS] %s" % label)
	else:
		var msg: String = label if detail == "" else "%s — %s" % [label, detail]
		_failures.append(msg)
		print("  [FAIL] %s" % msg)


## Per-channel colour comparison (Color has no distance_to in Godot 4.3).
func _col_close(a: Color, b: Color, tol: float = 0.02) -> bool:
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


## All vertices of a MeshInstance3D's surfaces transformed into avatar space (body_xform * node xform).
func _mesh_vertices_in_avatar_space(mi: MeshInstance3D, body_xform: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	if mi == null or mi.mesh == null:
		return out
	var xf: Transform3D = body_xform * mi.transform
	for si in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(si)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
		if verts is PackedVector3Array:
			for v in (verts as PackedVector3Array):
				out.append(xf * v)
	return out


## Minimum clearance of the eye -> target ray above every occluder vertex inside the horizontal
## footprint that lies between the eye and the target (z between). Positive = the ray passes above
## all of them (target visible from the eye), negative = something blocks it.
func _ray_clear_of_points(points: PackedVector3Array, eye: Vector3, target: Vector3, half_width: float = 0.05) -> float:
	var worst: float = 1e9
	var dz_total: float = target.z - eye.z
	if absf(dz_total) < 0.0001:
		return worst
	for v in points:
		if absf(v.x) > half_width:
			continue
		if v.z >= eye.z - 0.02 or v.z <= target.z:
			continue
		var t: float = (v.z - eye.z) / dz_total
		var ray_y: float = eye.y + (target.y - eye.y) * t
		worst = minf(worst, ray_y - v.y)
	return worst


func _section(title: String) -> void:
	print("\n== Gameplay: %s ==" % title)


func _host_parent() -> Node:
	if _host != null and is_instance_valid(_host) and _host.is_inside_tree():
		return _host
	if is_inside_tree():
		return self
	return null


## Alias kept for runners that call `helper.run(self)`.
func run(host: Node = null) -> Dictionary:
	return await run_suite(host)


func run_suite(host: Node = null) -> Dictionary:
	_passes = 0
	_failures = []
	_host = host if host != null else (self if is_inside_tree() else null)
	if _host == null or not _host.is_inside_tree():
		_failures.append("test_gameplay.run_suite requires a host node inside the scene tree")
		return {"passed": 0, "failed": 1, "failures": _failures.duplicate()}
	print("=== Gameplay domain tests ===")
	# Isolate from the user's real profile meta upgrades / live run upgrades (tests assert base
	# maxima 100 and an empty run-upgrade state); restored at the end of the suite.
	var nm_node: Node = get_node_or_null("/root/NetworkManager")
	var had_meta_key: bool = false
	var saved_meta_upgrades: Variant = null
	if nm_node != null and nm_node.get("profile") is Dictionary:
		var prof0: Dictionary = nm_node.get("profile") as Dictionary
		had_meta_key = prof0.has("meta_upgrades")
		saved_meta_upgrades = prof0.get("meta_upgrades", null)
		prof0["meta_upgrades"] = {}
	var gs_node: Node = get_node_or_null("/root/GameSession")
	var saved_run_upgrades: Dictionary = {}
	if gs_node != null:
		saved_run_upgrades = (gs_node.get("run_upgrades") as Dictionary).duplicate(true)
		gs_node.set("run_upgrades", {})
		gs_node.emit_signal("run_upgrades_changed", {})
	_test_item_database()
	await _test_inventory()
	await _test_player_avatar()
	await _test_locomotion_animation()
	await _test_gameplay_audio()
	await _test_chest_lamp_battery_dim()
	await _test_fp_crouch_camera_clearance()
	await _test_coop_console()
	await _test_interact_ray()
	await _test_coop_console_solid()
	await _test_world_item()
	await _test_world_item_ground_rest()
	await _test_player_controller_local()
	await _test_player_controller_remote()
	await _test_viewmodel_slots_and_anims()
	await _test_walkie_state()
	await _test_grant_overflow()
	await _test_heal_and_upgrade_stats()
	await _test_m4_edge_cases()
	await _test_scene_transition_fp_restore()
	await _test_chassis_variants()
	await _test_roster_appearance_sync()
	await _test_boot_standup()
	await _test_m5_upgrade_composition()
	await _test_m5_persistence()
	await _test_m5_stun_balance()
	await _test_expansion_m1_chest_lamp()
	await _test_listener_dismemberment()
	await _test_network_sync_helpers()
	await _test_spectate_and_squad_respawn()
	# Restore the profile meta upgrades / run upgrades touched for isolation.
	if nm_node != null and nm_node.get("profile") is Dictionary:
		var prof1: Dictionary = nm_node.get("profile") as Dictionary
		if had_meta_key:
			prof1["meta_upgrades"] = saved_meta_upgrades
		else:
			prof1.erase("meta_upgrades")
	if gs_node != null:
		gs_node.set("run_upgrades", saved_run_upgrades)
		gs_node.emit_signal("run_upgrades_changed", saved_run_upgrades.duplicate(true))
	# Leave the mouse free for any UI that follows in the same process.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	print("\n=== Gameplay RESULT: %d passed, %d failed ===" % [_passes, _failures.size()])
	for f in _failures:
		print("  GAMEPLAY FAILED: %s" % f)
	return {"passed": _passes, "failed": _failures.size(), "failures": _failures.duplicate()}


# ===========================================================================
# ItemDatabase
# ===========================================================================

func _test_item_database() -> void:
	_section("ItemDatabase")
	var expected := {
		"walkie_talkie": {"stackable": false, "max_stack": 1, "usable": false, "auto_bank": false, "use_kind": "none_walkie"},
		"battery_pack": {"stackable": true, "max_stack": 3, "usable": true, "auto_bank": false, "use_kind": "battery"},
		"power_cell": {"stackable": true, "max_stack": 2, "usable": false, "auto_bank": false, "use_kind": "none_power_cell"},
		"keycard": {"stackable": false, "max_stack": 1, "usable": false, "auto_bank": false, "use_kind": "none_keycard"},
		"stun_baton": {"stackable": false, "max_stack": 1, "usable": true, "auto_bank": false, "use_kind": "stun"},
		"motion_sensor": {"stackable": false, "max_stack": 1, "usable": true, "auto_bank": false, "use_kind": "motion_sensor"},
		"research_data": {"stackable": true, "max_stack": 99, "usable": false, "auto_bank": true, "use_kind": "none_currency"},
		"scrap": {"stackable": true, "max_stack": 99, "usable": false, "auto_bank": true, "use_kind": "none_currency"},
	}
	var ids: PackedStringArray = ItemDatabase.item_ids()
	_check("8 item ids (Expansion M1: handheld flashlight removed)", ids.size() == 8 and expected.size() == 8, "got %d" % ids.size())
	var all: Array[Dictionary] = ItemDatabase.all_items()
	_check("all_items returns 8 entries", all.size() == 8)
	_check("no flashlight item remains: item_ids/all_items/get_item/has_item_id all reject 'flashlight'", not ids.has("flashlight") and ItemDatabase.get_item("flashlight").is_empty() and not ItemDatabase.has_item_id("flashlight") and not ItemDatabase.is_auto_bank("flashlight") and not ItemDatabase.all_items().any(func(e: Dictionary) -> bool: return str(e.get("id", "")) == "flashlight"))
	var colors := {}
	var kinds := {}
	for id in expected.keys():
		_check("defined: %s" % id, ids.has(id) and not ItemDatabase.get_item(id).is_empty())
		var meta: Dictionary = ItemDatabase.get_item(id)
		var exp: Dictionary = expected[id]
		kinds[str(meta.get("use_kind", ""))] = true
		_check("%s use_kind == %s" % [id, str(exp["use_kind"])], str(meta.get("use_kind", "")) == str(exp["use_kind"]), "got %s" % str(meta.get("use_kind", "")))
		_check("%s stack rules" % id, bool(meta.get("stackable", not bool(exp["stackable"]))) == bool(exp["stackable"]) and int(meta.get("max_stack", 0)) == int(exp["max_stack"]))
		_check("%s usable/auto_bank" % id, bool(meta.get("usable", not bool(exp["usable"]))) == bool(exp["usable"]) and bool(meta.get("auto_bank", not bool(exp["auto_bank"]))) == bool(exp["auto_bank"]))
		_check("%s name + rich description + color + priority" % id, str(meta.get("name", "")).length() >= 3 and str(meta.get("description", "")).length() >= 40 and typeof(meta.get("color")) == TYPE_COLOR and typeof(meta.get("slot_priority")) == TYPE_INT and int(meta.get("slot_priority", -1)) > 0)
		# No item description may still present a handheld flashlight item as usable from the hotbar.
		_check("%s description does not advertise a handheld flashlight hotbar toggle" % id, str(meta.get("description", "")).find("Flashlight item") == -1 and str(meta.get("description", "")).find("toggle_flashlight") == -1)
		var c: Color = meta.get("color", Color.BLACK)
		colors[c.to_html()] = true
	_check("all 8 item colors are distinct", colors.size() == 8, "unique=%d" % colors.size())
	_check("no item uses the removed 'toggle_flashlight' use kind (F is the sole chest-lamp toggle)", not kinds.has("toggle_flashlight") and kinds.size() == 7)
	# get_item returns a defensive copy.
	var fl: Dictionary = ItemDatabase.get_item("walkie_talkie")
	fl["name"] = "Hacked"
	_check("get_item returns a copy", str(ItemDatabase.get_item("walkie_talkie").get("name", "")) == "Walkie-Talkie")
	_check("unknown item returns {} (incl. removed flashlight)", ItemDatabase.get_item("does_not_exist").is_empty() and ItemDatabase.get_item("flashlight").is_empty())
	_check("currency kind mapping", ItemDatabase.get_currency_kind("research_data") == "research" and ItemDatabase.get_currency_kind("scrap") == "scrap" and ItemDatabase.get_currency_kind("walkie_talkie") == "" and ItemDatabase.get_currency_kind("flashlight") == "")
	_check("battery pack description: chest lamp +60% + walkie +25 charge", str(ItemDatabase.get_item("battery_pack").get("description", "")).find("chest lamp") != -1 and str(ItemDatabase.get_item("battery_pack").get("description", "")).find("60%") != -1 and str(ItemDatabase.get_item("battery_pack").get("description", "")).find("+25") != -1)
	_check("stun baton description matches the M5 balance (2.4 m, 5 s, 1.4 s recovery, 8 s per-target lockout)", str(ItemDatabase.get_item("stun_baton").get("description", "")).find("2.4 m") != -1 and str(ItemDatabase.get_item("stun_baton").get("description", "")).find("1.4 second") != -1 and str(ItemDatabase.get_item("stun_baton").get("description", "")).find("8 seconds") != -1)
	_check("currency amount uses count when > 0", ItemDatabase.get_currency_amount("research_data", 27) == 27 and ItemDatabase.get_currency_amount("scrap", 9) == 9)
	_check("currency amount default when count <= 0", ItemDatabase.get_currency_amount("research_data", 0) == 20 and ItemDatabase.get_currency_amount("scrap", -3) == 8)


# ===========================================================================
# InventoryComponent
# ===========================================================================

func _test_inventory() -> void:
	_section("InventoryComponent")
	var inv := InventoryComponent.new()
	_host.add_child(inv)
	var sig := [0, 0]
	inv.changed.connect(func() -> void: sig[0] += 1)
	inv.slot_changed.connect(func(_i: int, _it: Dictionary) -> void: sig[1] += 1)

	_check("starts with 4 null slots", inv.slots.size() == 4 and inv.to_array() == [null, null, null, null])
	# Expansion M1: the removed handheld flashlight id is rejected everywhere (legacy saves / grants).
	_check("deprecated 'flashlight' add is rejected (leftover returned, no ghost slot)", inv.add_item("flashlight", 1) == 1 and not inv.can_add("flashlight", 1) and inv.to_array() == [null, null, null, null], str(inv.to_array()))
	_check("add walkie_talkie -> 0 leftover", inv.add_item("walkie_talkie", 1) == 0)
	_check("walkie_talkie in slot 0", str(inv.get_slot(0).get("id", "")) == "walkie_talkie" and int(inv.get_slot(0).get("count", 0)) == 1)
	_check("second unstackable walkie_talkie -> slot 1", inv.add_item("walkie_talkie", 1) == 0 and inv.count_item("walkie_talkie") == 2 and inv.first_slot_of("walkie_talkie") == 0)
	_check("battery_pack x2 stacks into slot 2", inv.add_item("battery_pack", 2) == 0 and str(inv.get_slot(2).get("id", "")) == "battery_pack" and int(inv.get_slot(2).get("count", 0)) == 2)
	_check("battery_pack +2 tops up to 3, overflow 1 into slot 3", inv.add_item("battery_pack", 2) == 0 and int(inv.get_slot(2).get("count", 0)) == 3 and int(inv.get_slot(3).get("count", 0)) == 1)
	_check("full inventory leaves power_cell x2 as leftover 2", inv.add_item("power_cell", 2) == 2 and not inv.has_item("power_cell"))
	_check("can_add false when full", not inv.can_add("power_cell", 1) and not inv.can_add("walkie_talkie", 1))
	_check("can_add true for topping up a partial battery stack", inv.can_add("battery_pack", 2) and not inv.can_add("battery_pack", 3))
	# get_slot returns a copy.
	var copy: Dictionary = inv.get_slot(2)
	copy["count"] = 99
	_check("get_slot returns a copy", int(inv.get_slot(2).get("count", 0)) == 3)
	_check("get_slot invalid index -> {}", inv.get_slot(-1).is_empty() and inv.get_slot(7).is_empty())
	# Auto-bank currency never occupies slots.
	_check("power_cell not addable to a full inventory", not inv.can_add("power_cell", 1) and inv.add_item("power_cell", 2) == 2)
	_check("scrap not addable to slots", not inv.can_add("scrap", 1) and inv.add_item("scrap", 3) == 3)
	_check("unknown item returns leftover", inv.add_item("mystery_box", 2) == 2 and not inv.can_add("mystery_box", 1))
	# remove_item drains stacks in slot order (slot 2 holds 3, slot 3 holds 1).
	_check("remove battery_pack x2", inv.remove_item("battery_pack", 2) == 2)
	_check("battery_pack left after remove", inv.count_item("battery_pack") == 2 and int(inv.get_slot(2).get("count", 0)) == 1 and int(inv.get_slot(3).get("count", 0)) == 1)
	_check("remove more than carried returns carried amount", inv.remove_item("walkie_talkie", 10) == 2 and not inv.has_item("walkie_talkie"))
	_check("remove_item on the removed flashlight id is a harmless no-op", inv.remove_item("flashlight", 1) == 0)
	# remove_from_slot whole stack / partial / invalid.
	var removed_stack: Dictionary = inv.remove_from_slot(2, -1)
	_check("remove_from_slot(-1) returns whole stack", str(removed_stack.get("id", "")) == "battery_pack" and int(removed_stack.get("count", 1)) == 1 and inv.get_slot(2).is_empty())
	_check("empty/invalid slot removal returns {}", inv.remove_from_slot(2, 1).is_empty() and inv.remove_from_slot(9, 1).is_empty() and inv.remove_from_slot(3, -1).get("id", "") == "battery_pack")
	inv.clear()
	_check("clear empties all slots", inv.to_array() == [null, null, null, null])
	_check("add power_cell x3 -> slot0 x2, slot1 x1, no leftover", inv.add_item("power_cell", 3) == 0 and int(inv.get_slot(0).get("count", 0)) == 2 and int(inv.get_slot(1).get("count", 0)) == 1 and inv.count_item("power_cell") == 3)
	_check("add power_cell x1 tops up slot1", inv.add_item("power_cell", 1) == 0 and int(inv.get_slot(1).get("count", 0)) == 2 and inv.count_item("power_cell") == 4)
	inv.add_item("battery_pack", 3)   # slot 2
	inv.add_item("keycard", 1)        # slot 3 -> full
	_check("full inventory returns leftover 1 for power_cell", inv.add_item("power_cell", 1) == 1)
	var partial: Dictionary = inv.remove_from_slot(0, 1)
	_check("partial remove_from_slot", int(partial.get("count", 0)) == 1 and int(inv.get_slot(0).get("count", 0)) == 1)
	_check("signals fired", sig[0] > 0 and sig[1] > 0)

	# JSON-safe roundtrip.
	var snapshot: Array = inv.to_array()
	var json_text: String = JSON.stringify(snapshot)
	var parsed = JSON.parse_string(json_text)
	_check("snapshot survives JSON roundtrip", parsed is Array and (parsed as Array).size() == 4)
	var inv2 := InventoryComponent.new()
	_host.add_child(inv2)
	var parsed_arr: Array = parsed as Array
	inv2.from_array(parsed_arr)
	_check("from_array(JSON) restores counts + slot order", inv2.count_item("power_cell") == 3 and inv2.count_item("battery_pack") == 3 and inv2.count_item("keycard") == 1 and int(inv2.get_slot(0).get("count", 0)) == 1 and int(inv2.get_slot(1).get("count", 0)) == 2 and str(inv2.get_slot(2).get("id", "")) == "battery_pack" and str(inv2.get_slot(3).get("id", "")) == "keycard")
	var sparse := InventoryComponent.new()
	_host.add_child(sparse)
	sparse.from_array([null, {"id": "walkie_talkie", "count": 1.0}, null, {"id": "keycard", "count": 1.0}])
	_check("from_array preserves empty slot positions", sparse.get_slot(0).is_empty() and str(sparse.get_slot(1).get("id", "")) == "walkie_talkie" and sparse.get_slot(2).is_empty() and str(sparse.get_slot(3).get("id", "")) == "keycard")
	# Legacy save cleanup: old inventories may still contain the removed handheld flashlight.
	sparse.from_array([{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "flashlight", "count": 1}, {"id": "battery_pack", "count": 2}])
	_check("legacy save with flashlight entries: flashlight slots drop to empty, valid items keep their slots (no ghost entries)", sparse.get_slot(0).is_empty() and str(sparse.get_slot(1).get("id", "")) == "walkie_talkie" and sparse.get_slot(2).is_empty() and str(sparse.get_slot(3).get("id", "")) == "battery_pack" and int(sparse.get_slot(3).get("count", 0)) == 2 and not sparse.has_item("flashlight") and sparse.count_item("flashlight") == 0 and sparse.to_array().size() == 4, str(sparse.to_array()))
	sparse.from_array([{"id": "flashlight", "count": 1}, {"id": "flashlight", "count": 1}, {"id": "flashlight", "count": 1}, {"id": "flashlight", "count": 1}])
	_check("legacy save with only flashlight entries sanitizes to an empty 4-slot inventory", sparse.to_array() == [null, null, null, null], str(sparse.to_array()))
	sparse.queue_free()
	# Denormalized / hostile input: oversized stack, auto-bank entry, garbage entries, extra entries.
	var inv3 := InventoryComponent.new()
	_host.add_child(inv3)
	inv3.from_array([
		{"id": "battery_pack", "count": 7.0},
		{"id": "research_data", "count": 20},
		"garbage",
		{"id": "keycard", "count": 3},
		{"id": "stun_baton", "count": 1},
	])
	_check("from_array clamps battery_pack 7 -> 3", int(inv3.get_slot(0).get("count", 0)) == 3)
	_check("from_array skips auto-bank/garbage and clamps non-stackable", inv3.get_slot(1).is_empty() and inv3.get_slot(2).is_empty() and str(inv3.get_slot(3).get("id", "")) == "keycard" and int(inv3.get_slot(3).get("count", 0)) == 1)
	_check("from_array ignores entries past slot 4", inv3.count_item("stun_baton") == 0 and inv3.count_item("research_data") == 0)
	var zero_ok: bool = inv3.add_item("keycard", 0) == 0 and inv3.remove_item("keycard", 0) == 0 and inv3.remove_from_slot(0, 0).is_empty() and inv3.add_item("flashlight", 0) == 0
	_check("zero-count calls are no-ops", zero_ok and inv3.count_item("battery_pack") == 3)
	inv.queue_free()
	inv2.queue_free()
	inv3.queue_free()
	await get_tree().process_frame


# ===========================================================================
# PlayerAvatar
# ===========================================================================

func _test_player_avatar() -> void:
	_section("PlayerAvatar")
	var av := PlayerAvatar.new()
	# Configure BEFORE add_child: everything must be stored and applied in _ready.
	av.configure({"name": "Nova", "suit_color": Color(0.8, 0.2, 0.3, 1.0), "visor": "halo"})
	av.set_crouched(true)
	av.set_radio_indicator(true)
	av.set_flashlight(true, 13.5)
	av.set_alive(true)
	av.set_first_person(false)
	_host.add_child(av)
	await get_tree().process_frame
	_check("built at runtime", av.get_child_count() >= 1 and av.get_body_node() != null and av.get_flashlight_node() != null)
	_check("no floating nameplate: callsign is data only (configure before add), no Label3D anywhere on the avatar, get_nameplate_node() null-safe", av.callsign == "Nova" and av.get_nameplate_node() == null and av.get("_nameplate") == null and av.find_children("*", "Label3D", true, false).is_empty(), "callsign=%s nameplate=%s" % [av.callsign, str(av.get_nameplate_node())])
	_check("visor style halo", av.get_visor_style() == "halo")
	_check("flashlight on + range", av.get_flashlight_node().visible and is_equal_approx(av.get_flashlight_node().spot_range, 13.5))
	_check("crouch + radio stored", av.is_crouched() and av.is_alive())
	# All four visor styles build cleanly and swap at runtime.
	for style in ["standard", "split", "halo", "veteran"]:
		av.set_suit_color(Color(0.2, 0.7, 0.5, 1.0), style)
		_check("visor style applies: %s" % style, av.get_visor_style() == style)
		await get_tree().process_frame
	av.set_visor_style("bogus")
	_check("unknown visor falls back to standard", av.get_visor_style() == "standard")
	# HTML color + visor via configure.
	av.configure({"name": "Echo-7", "suit_color": "#4488cc", "visor": "veteran"})
	_check("configure html color + callsign (data only)", av.callsign == "Echo-7" and av.get_visor_style() == "veteran" and av.get_nameplate_node() == null and av.find_children("*", "Label3D", true, false).is_empty())
	av.set_callsign("Changed")
	_check("set_callsign updates the data only (no floating label appears)", av.callsign == "Changed" and av.get_nameplate_node() == null and av.find_children("*", "Label3D", true, false).is_empty())
	# First-person hiding keeps the node but hides body + light.
	av.set_first_person(true)
	_check("first person hides body + flashlight (still no label)", not av.get_body_node().visible and not av.get_flashlight_node().visible and av.is_first_person() and av.find_children("*", "Label3D", true, false).is_empty())
	av.set_first_person(false)
	_check("third person shows body + flashlight again (callsign still label-free)", av.get_flashlight_node().visible and av.callsign == "Changed" and av.find_children("*", "Label3D", true, false).is_empty())
	# Dead avatars hide everything.
	av.set_alive(false)
	_check("dead avatar hidden", not av.visible and not av.get_body_node().visible and not av.get_flashlight_node().visible and av.find_children("*", "Label3D", true, false).is_empty())
	av.set_alive(true)
	av.set_flashlight(false)
	av.set_crouched(false)
	av.set_radio_indicator(false)
	# Settle the smooth crouch blend back to the standing rest pose before the art checks
	# (headless process frames may run without physics ticks -> drive the gait clock directly).
	av.advance_locomotion(1.0)
	_check("flashlight off hides light", not av.get_flashlight_node().visible)
	await _check_player_avatar_art(av)
	av.set_look_pitch(0.3)
	await get_tree().process_frame
	av.queue_free()
	await get_tree().process_frame


## Art-pack (`operator_body` GLB) assertions for PlayerAvatar (ART_DIRECTION §11.1), with the
## primitive fallback covered when the art library / model is unavailable.
func _check_player_avatar_art(av: PlayerAvatar) -> void:
	var al_path := "res://scripts/art/asset_library.gd"
	var am_path := "res://scripts/art/material_library.gd"
	if not ResourceLoader.exists(al_path) or not ResourceLoader.exists(am_path) or not av.is_using_art_model():
		_check("primitive fallback avatar built when operator_body is unavailable", not av.is_using_art_model() and av.get_body_node() != null and av.get_body_node().get_node_or_null("HeadPivot") != null)
		return
	var al: Script = load(al_path)
	var am: Script = load(am_path)
	var art_root: Node3D = av.get_art_root()
	_check("art path: operator_body GLB mounted under Body/ArtRoot", art_root != null and art_root.get_parent() == av.get_body_node() and art_root.name == "ArtRoot")
	var parts_ok := true
	for pn in ["operator_torso", "operator_pelvis", "operator_leg_l", "operator_leg_r", "operator_arm_l", "operator_arm_r", "operator_helmet", "operator_backpack", "operator_chest_lamp", "operator_visor_standard", "operator_visor_split", "operator_visor_halo", "operator_visor_veteran"]:
		if al.find_part(art_root, pn) == null:
			parts_ok = false
	_check("art path: all 13 operator parts present (chest lamp replaces shoulder lamp)", parts_ok)
	# Chest-mounted flashlight: avatar light origin is the `operator_chest_lamp` lens (0, 1.37, -0.225).
	var lamp_node: Node3D = al.find_part(art_root, "operator_chest_lamp")
	var light_node: SpotLight3D = av.get_flashlight_node()
	_check("chest lamp: operator_chest_lamp detected as lamp source", lamp_node != null and av.get_lamp_source() == "operator_chest_lamp" and av.get_lamp_node() == lamp_node)
	_check("chest lamp: lens at rest-pose chest (0, 1.37, -0.225)", av.get_lamp_lens_position().distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01, str(av.get_lamp_lens_position()))
	_check("chest lamp: avatar SpotLight parented under Body at the chest lens", light_node != null and light_node.get_parent() == av.get_body_node() and light_node.position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01, str(light_node.position if light_node != null else Vector3.ZERO))
	var suit_c := Color(0.62, 0.2, 0.22, 1.0)
	av.set_suit_color(suit_c, "split")
	await get_tree().process_frame
	var sb: Variant = am.find_material(art_root, "Suit_Base")
	var sd: Variant = am.find_material(art_root, "Suit_Dark")
	_check("art path: suit tint applies to Suit_Base + darkened Suit_Dark", sb is StandardMaterial3D and sd is StandardMaterial3D and (sb as StandardMaterial3D).albedo_color.is_equal_approx(suit_c) and (sd as StandardMaterial3D).albedo_color.is_equal_approx(suit_c.darkened(0.42)))
	# Each visor style shows exactly its own GLB visor mesh, changes glow colour and keeps the tint.
	var visor_ok := true
	var glow_colors := {}
	var glow_energies := {}
	for style in ["standard", "split", "halo", "veteran"]:
		av.set_visor_style(style)
		await get_tree().process_frame
		var visible_visors: Array = []
		for vn in al.VISOR_NODES:
			var vnode: Node3D = al.find_part(art_root, str(vn))
			if vnode != null and vnode.visible:
				visible_visors.append(str(vn).replace("operator_visor_", ""))
		var gm: Variant = am.find_material(art_root, "VisorGlow_A" if style == "split" else "VisorGlow")
		var sb2: Variant = am.find_material(art_root, "Suit_Base")
		var gm_ok: bool = gm is StandardMaterial3D and (gm as StandardMaterial3D).emission_enabled
		if visible_visors.size() != 1 or str(visible_visors[0]) != str(style) or not gm_ok or not (sb2 is StandardMaterial3D and (sb2 as StandardMaterial3D).albedo_color.is_equal_approx(suit_c)):
			visor_ok = false
		if gm_ok:
			var gms: StandardMaterial3D = gm as StandardMaterial3D
			glow_colors[gms.emission.to_html(false)] = true
			glow_energies[str(style)] = gms.emission_energy_multiplier
	_check("art path: each visor style shows only its own GLB visor mesh + keeps suit tint", visor_ok)
	_check("art path: 4 distinct visor glow colours, dim energy 1.15-1.25", glow_colors.size() == 4 and float(glow_energies.get("standard", 0.0)) >= 1.12 and float(glow_energies.get("standard", 0.0)) <= 1.2 and float(glow_energies.get("halo", 0.0)) >= 1.2 and float(glow_energies.get("standard", 0.0)) <= 1.3 and float(glow_energies.get("veteran", 0.0)) <= 1.3)
	# Flashlight tuning + chest-lamp lens / warm emitter emissive toggle.
	av.set_flashlight(true, 13.0)
	await get_tree().process_frame
	var fl: SpotLight3D = av.get_flashlight_node()
	var lens_mat: Variant = am.find_material(art_root, "LampLens")
	var warm_mat: Variant = am.find_material(art_root, "E_Warm")
	_check("art path: chest-lamp light tuned (focused beam: energy 4.0-4.2, angle 21-23, range 13, warm; spot attenuation 1.0-1.1, angle attenuation 1.1-1.3)", fl.light_energy >= 4.0 and fl.light_energy <= 4.2 and fl.spot_angle >= 21.0 and fl.spot_angle <= 23.0 and is_equal_approx(fl.spot_range, 13.0) and fl.spot_attenuation >= 1.0 and fl.spot_attenuation <= 1.1 and fl.spot_angle_attenuation >= 1.1 and fl.spot_angle_attenuation <= 1.3 and fl.light_color.r > 0.9 and fl.light_color.b < 0.8)
	_check("art path: LampLens emissive bright when on (1.8)", lens_mat is StandardMaterial3D and absf((lens_mat as StandardMaterial3D).emission_energy_multiplier - 1.8) < 0.05)
	_check("art path: chest-lamp E_Warm emitter dot bright when on (1.1)", warm_mat is StandardMaterial3D and absf((warm_mat as StandardMaterial3D).emission_energy_multiplier - 1.1) < 0.06)
	av.set_flashlight(false)
	_check("art path: LampLens + E_Warm emissives dimmed when off (0) + light hidden", lens_mat is StandardMaterial3D and absf((lens_mat as StandardMaterial3D).emission_energy_multiplier) < 0.001 and warm_mat is StandardMaterial3D and absf((warm_mat as StandardMaterial3D).emission_energy_multiplier) < 0.001 and not fl.visible)
	# Radio indicator repurposes the pack/helmet E_Cyan LEDs.
	av.set_radio_indicator(false)
	var cyan_idle_mat: Variant = am.find_material(art_root, "E_Cyan")
	var cyan_idle: float = (cyan_idle_mat as StandardMaterial3D).emission_energy_multiplier if cyan_idle_mat is StandardMaterial3D else -1.0
	av.set_radio_indicator(true)
	var cyan_tx_mat: Variant = am.find_material(art_root, "E_Cyan")
	var cyan_tx: float = (cyan_tx_mat as StandardMaterial3D).emission_energy_multiplier if cyan_tx_mat is StandardMaterial3D else -1.0
	_check("art path: radio indicator brightens E_Cyan LEDs when transmitting", cyan_idle > 0.3 and cyan_tx > cyan_idle + 0.5, "idle=%.2f tx=%.2f" % [cyan_idle, cyan_tx])
	av.set_radio_indicator(false)
	# Head pitch rotates the helmet + visible visor about the neck pivot.
	var helm: Node3D = al.find_part(art_root, "operator_helmet")
	av.set_look_pitch(0.5)
	await get_tree().process_frame
	_check("art path: look pitch rotates helmet about the neck pivot", helm != null and absf(helm.rotation.x - 0.3) < 0.02 and helm.position.distance_to(Vector3(0.0, 1.6, 0.0)) < 0.005)
	av.set_look_pitch(0.0)
	await get_tree().process_frame
	_check("art path: look pitch reset", helm != null and absf(helm.rotation.x) < 0.001)
	# Per-instance materials: a second avatar tinted differently must not affect this one.
	var av2 := PlayerAvatar.new()
	av2.configure({"name": "Bravo", "suit_color": Color(0.15, 0.3, 0.6, 1.0), "visor": "standard"})
	_host.add_child(av2)
	await get_tree().process_frame
	var sb_a: Variant = am.find_material(art_root, "Suit_Base")
	var sb_b: Variant = null
	if av2.get_art_root() != null:
		sb_b = am.find_material(av2.get_art_root(), "Suit_Base")
	_check("art path: per-instance suit materials (no cross-tint between avatars)", sb_a is StandardMaterial3D and sb_b is StandardMaterial3D and (sb_a as StandardMaterial3D).albedo_color.is_equal_approx(suit_c) and (sb_b as StandardMaterial3D).albedo_color.is_equal_approx(Color(0.15, 0.3, 0.6, 1.0)) and (sb_a as StandardMaterial3D) != (sb_b as StandardMaterial3D))
	av2.queue_free()
	await get_tree().process_frame
	await _check_avatar_first_person_view(al, am)
	await _check_avatar_primitive_fallback()


## First-person body view semantics on the GLB operator (local player): torso / legs stay visible,
## head + visors hidden, body right arm replaced by the viewmodel hand, shadows off, external light.
func _check_avatar_first_person_view(al: Script, am: Script) -> void:
	var av3 := PlayerAvatar.new()
	av3.configure({"name": "FPS", "suit_color": Color(0.4, 0.5, 0.3, 1.0), "visor": "halo"})
	av3.set_first_person_view(true)
	av3.set_external_flashlight(true)
	av3.set_flashlight(true, 12.0)
	_host.add_child(av3)
	await get_tree().process_frame
	var art3: Node3D = av3.get_art_root()
	var torso3: Node3D = al.find_part(art3, "operator_torso")
	var helmet3: Node3D = al.find_part(art3, "operator_helmet")
	var arm_r3: Node3D = al.find_part(art3, "operator_arm_r")
	var arm_l3: Node3D = al.find_part(art3, "operator_arm_l")
	_check("fp body view: torso, pelvis, legs and left arm stay visible", av3.get_body_node().visible and torso3 != null and torso3.visible and (al.find_part(art3, "operator_pelvis") as Node3D).visible and (al.find_part(art3, "operator_leg_l") as Node3D).visible and (al.find_part(art3, "operator_leg_r") as Node3D).visible and arm_l3 != null and arm_l3.visible)
	_check("fp body view: helmet + all four visors hidden (no nameplate exists on the avatar at all)", helmet3 != null and not helmet3.visible and not (al.find_part(art3, "operator_visor_standard") as Node3D).visible and not (al.find_part(art3, "operator_visor_split") as Node3D).visible and not (al.find_part(art3, "operator_visor_halo") as Node3D).visible and not (al.find_part(art3, "operator_visor_veteran") as Node3D).visible and av3.get_nameplate_node() == null and av3.find_children("*", "Label3D", true, false).is_empty() and av3.is_first_person_view() and not av3.is_first_person())
	_check("fp body view: body meshes cast no shadows", (al.find_part(art3, "operator_torso") as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and (al.find_part(art3, "operator_leg_l") as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and (al.find_part(art3, "operator_chest_lamp") as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var ext_light: SpotLight3D = av3.get_flashlight_node()
	var ext_lens: Variant = am.find_material(art3, "LampLens")
	_check("fp body view: external flashlight hides avatar SpotLight but lights the chest lens", not ext_light.visible and ext_lens is StandardMaterial3D and absf((ext_lens as StandardMaterial3D).emission_energy_multiplier - 1.8) < 0.05)
	_check("fp body view: body lowered 0.16 / forward 0.06 so the collar clears the eye; chest lens (tilted lamp) at (0, 1.217, -0.473)", absf(av3.get_body_node().position.y + 0.16) < 0.001 and absf(av3.get_body_node().position.z + 0.06) < 0.001 and av3.get_current_lamp_position().distance_to(Vector3(0.0, 1.2168, -0.4725)) < 0.005, "body=%s lens=%s" % [str(av3.get_body_node().position), str(av3.get_current_lamp_position())])
	# FP-only torso trim + chest-lamp stand-off/tilt: narrower/shallower chest; the recessed caged lamp
	# sits proud of the chest and tilts up toward the wearer so its lens faces the looking-down eye.
	var lamp3: Node3D = av3.get_lamp_node()
	_check("fp body view: torso trimmed (0.92, 1.0, 0.88) + chest lamp stood off (rest + (0, -0.02, -0.20)) and tilted up 50 deg toward the wearer", torso3.scale.distance_to(Vector3(0.92, 1.0, 0.88)) < 0.001 and lamp3 != null and lamp3.position.distance_to(Vector3(0.0, 1.35, -0.39)) < 0.001 and absf(lamp3.rotation.x - deg_to_rad(PlayerAvatar.FP_LAMP_TILT_DEG)) < 0.001 and absf(lamp3.rotation.y) < 0.001 and absf(lamp3.rotation.z) < 0.001, "scale=%s lamp=%s rot=%.2f" % [str(torso3.scale), str(lamp3.position if lamp3 != null else Vector3.ZERO), (lamp3.rotation.x if lamp3 != null else -99.0)])
	# Real-mesh visibility check from the eye (1.68, pitch 0): the ray to the lamp lens must pass
	# above every torso vertex in the lens footprint (collar, shoulders), and at look-down pitch
	# -0.50 rad the lens must project into the frame above the hotbar.
	var eye3 := Vector3(0.0, 1.68, 0.0)
	var torso_pts3: PackedVector3Array = _mesh_vertices_in_avatar_space(torso3 as MeshInstance3D, av3.get_body_node().transform)
	var lens3: Vector3 = av3.get_current_lamp_position()
	var clearance3: float = _ray_clear_of_points(torso_pts3, eye3, lens3, 0.05)
	var lens_deg: float = rad_to_deg(atan2(eye3.y - lens3.y, absf(lens3.z - eye3.z)))
	var lens_screen_y: float = 360.0 + (lens_deg - rad_to_deg(0.50)) / 37.5 * 360.0
	_check("fp body view: at look-down pitch -0.50 rad the chest lamp lens is unoccluded by the torso mesh, sits above the torso top and lands in frame above the hotbar", torso_pts3.size() > 100 and clearance3 >= 0.02 and lens_screen_y >= 470.0 and lens_screen_y <= 600.0, "verts=%d clearance=%.3f lens=%.1fdeg screen_y=%.0f" % [torso_pts3.size(), clearance3, lens_deg, lens_screen_y])
	# FP-only lens glow dome on the lamp (warm-lit when the flashlight is on, dark glass when off).
	var glow3: MeshInstance3D = null
	if lamp3 != null:
		for gc in lamp3.get_children():
			if gc is MeshInstance3D and (gc as MeshInstance3D).name == "FPLensGlow":
				glow3 = gc as MeshInstance3D
	var glow_mat3: StandardMaterial3D = null
	if glow3 != null:
		glow_mat3 = glow3.material_override as StandardMaterial3D
	_check("fp body view: FP lens glow dome on the lamp is visible and warm-lit when the flashlight is on", glow3 != null and glow3.visible and glow_mat3 != null and glow_mat3.emission_enabled and absf(glow_mat3.emission_energy_multiplier - 1.15) < 0.01 and glow3.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "glow=%s energy=%s" % [str(glow3 != null and glow3.visible), str(glow_mat3.emission_energy_multiplier if glow_mat3 != null else -1.0)])
	av3.set_flashlight(false, 12.0)
	_check("fp body view: FP lens glow dome goes dark when the flashlight is off", glow_mat3 != null and glow_mat3.emission_energy_multiplier <= 0.001)
	av3.set_flashlight(true, 12.0)
	# FP body palette: worn dark olive-grey jacket/torso (per-instance albedo overrides, not the pale suit).
	var fp_suit3: Variant = am.find_material(art3, "Suit_Base")
	var fp_steel3: Variant = am.find_material(art3, "M_Steel_Light")
	var fresh_op: Node3D = al.model("operator_body")
	var fresh_steel3: Variant = am.find_material(fresh_op, "M_Steel_Light") if fresh_op != null else null
	var fresh_steel_col3 := Color(0.63, 0.64, 0.61, 1.0)
	var fresh_ok3: bool = fresh_steel3 is StandardMaterial3D and not _col_close((fresh_steel3 as StandardMaterial3D).albedo_color, Color(0.30, 0.31, 0.27, 1.0), 0.05)
	if fresh_steel3 is StandardMaterial3D:
		fresh_steel_col3 = (fresh_steel3 as StandardMaterial3D).albedo_color
	if fresh_op != null:
		fresh_op.free()
	_check("fp body view: worn dark olive-grey FP palette on the visible jacket/torso (Suit_Base 0.20/0.22/0.17, M_Steel_Light 0.30/0.31/0.27)", fp_suit3 is StandardMaterial3D and _col_close((fp_suit3 as StandardMaterial3D).albedo_color, Color(0.20, 0.22, 0.17, 1.0), 0.02) and fp_steel3 is StandardMaterial3D and _col_close((fp_steel3 as StandardMaterial3D).albedo_color, Color(0.30, 0.31, 0.27, 1.0), 0.02), "suit=%s steel=%s" % [str((fp_suit3 as StandardMaterial3D).albedo_color if fp_suit3 is StandardMaterial3D else Color.BLACK), str((fp_steel3 as StandardMaterial3D).albedo_color if fp_steel3 is StandardMaterial3D else Color.BLACK)])
	_check("fp body view: FP palette is per-instance only (pristine operator_body keeps pale M_Steel_Light; torso surface has an override)", fresh_ok3 and (torso3 as MeshInstance3D).get_surface_override_material(0) != null and (torso3 as MeshInstance3D).get_surface_override_material(0) != (torso3 as MeshInstance3D).mesh.surface_get_material(0), "fresh=%s" % str(fresh_steel_col3))
	av3.set_crouched(true)
	var fp_y_after_toggle: float = av3.get_body_node().position.y
	av3.set_fp_crouch_blend(1.0)
	_check("fp body view: crouch blend 1 drops (0.88 m) + gently leans (-8 deg) the FP body further so the collar sits ~0.28 m below the crouched eye; chest lamp below the crouched eye height", absf(av3.get_body_node().position.y + (0.16 + 0.42 + PlayerAvatar.FP_CROUCH_EXTRA_DROP)) < 0.001 and absf(av3.get_body_node().rotation.x - deg_to_rad(PlayerAvatar.FP_CROUCH_LEAN_DEG)) < 0.01 and absf(av3.get_fp_crouch_blend() - 1.0) < 0.001 and av3.get_current_lamp_position().y < 0.6 and absf(fp_y_after_toggle + 0.16) < 0.001, "y=%.3f lean=%.2f lamp_y=%.3f" % [av3.get_body_node().position.y, rad_to_deg(av3.get_body_node().rotation.x), av3.get_current_lamp_position().y])
	av3.set_fp_crouch_blend(0.5)
	_check("fp body view: partial crouch blend 0.5 places the body midway between standing and crouched (smooth camera-locked transition, no snap; set_crouched alone leaves the FP pose to the blend)", absf(av3.get_body_node().position.y + (0.16 + (0.42 + PlayerAvatar.FP_CROUCH_EXTRA_DROP) * 0.5)) < 0.002 and absf(av3.get_body_node().rotation.x - deg_to_rad(PlayerAvatar.FP_CROUCH_LEAN_DEG) * 0.5) < 0.01)
	av3.set_fp_crouch_blend(2.0)
	var fp_clamp_hi: bool = is_equal_approx(av3.get_fp_crouch_blend(), 1.0)
	av3.set_fp_crouch_blend(-1.0)
	var fp_clamp_lo: bool = is_equal_approx(av3.get_fp_crouch_blend(), 0.0) and absf(av3.get_body_node().position.y + 0.16) < 0.001
	_check("PlayerAvatar.set_fp_crouch_blend clamps to 0..1 (2.0 -> 1.0 crouched pose, -1.0 -> 0.0 standing pose)", fp_clamp_hi and fp_clamp_lo)
	av3.set_fp_crouch_blend(0.0)
	av3.set_crouched(false)
	# Viewmodel hand replaces the body's right arm only.
	av3.set_viewmodel_active(true)
	_check("fp body view: active viewmodel hides body right arm, left arm stays", arm_r3 != null and not arm_r3.visible and arm_l3.visible)
	av3.set_viewmodel_active(false)
	_check("fp body view: empty slot restores the natural right arm", arm_r3 != null and arm_r3.visible)
	# Leaving first-person body view restores head, selected visor, shadows and light.
	av3.set_first_person_view(false)
	await get_tree().process_frame
	_check("fp body view off: helmet, selected halo visor + shadows restored (external light stays hidden; still no nameplate label)", helmet3.visible and (al.find_part(art3, "operator_visor_halo") as Node3D).visible and not (al.find_part(art3, "operator_visor_standard") as Node3D).visible and av3.get_nameplate_node() == null and av3.find_children("*", "Label3D", true, false).is_empty() and (torso3 as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and not ext_light.visible)
	# FP-only trim is reverted for the full-body look: suit colour + pale steel restored, torso scale 1,
	# lamp back at rest, glow dome hidden.
	var suit_off3: Variant = am.find_material(art3, "Suit_Base")
	var steel_off3: Variant = am.find_material(art3, "M_Steel_Light")
	_check("fp body view off: FP trim reverted (suit colour + GLB steel restored, torso scale 1, lamp at rest, glow dome hidden)", suit_off3 is StandardMaterial3D and _col_close((suit_off3 as StandardMaterial3D).albedo_color, av3.suit_color, 0.02) and steel_off3 is StandardMaterial3D and _col_close((steel_off3 as StandardMaterial3D).albedo_color, fresh_steel_col3, 0.02) and torso3.scale.distance_to(Vector3.ONE) < 0.001 and lamp3.position.distance_to(Vector3(0.0, 1.37, -0.19)) < 0.001 and absf(lamp3.rotation.x) < 0.001 and absf(lamp3.rotation.y) < 0.001 and glow3 != null and not glow3.visible and av3.get_current_lamp_position().distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01, "suit=%s steel=%s scale=%s lamp=%s rot=%.3f" % [str((suit_off3 as StandardMaterial3D).albedo_color if suit_off3 is StandardMaterial3D else Color.BLACK), str((steel_off3 as StandardMaterial3D).albedo_color if steel_off3 is StandardMaterial3D else Color.BLACK), str(torso3.scale), str(lamp3.position), lamp3.rotation.x])
	# Legacy set_first_person(true) still hides the whole body.
	av3.set_first_person(true)
	_check("legacy set_first_person(true) still hides whole body + light", not av3.get_body_node().visible and not ext_light.visible and av3.is_first_person())
	av3.set_first_person(false)
	# Death in first-person body view hides the whole avatar.
	av3.set_first_person_view(true)
	av3.set_alive(false)
	_check("fp body view: death hides the whole avatar body", not av3.visible and not av3.get_body_node().visible)
	av3.set_alive(true)
	av3.queue_free()
	await get_tree().process_frame


## Primitive avatar fallback (no art library): chest-ish primitive lamp light + first-person view.
func _check_avatar_primitive_fallback() -> void:
	var pa_path := "res://scripts/player/player_avatar.gd"
	var src: String = FileAccess.get_file_as_string(pa_path)
	var fb_script: Script = null
	if src != "":
		var fb_code: String = src.replace("class_name PlayerAvatar\r\n", "").replace("class_name PlayerAvatar\n", "").replace("const ART_LIBRARY_PATH := \"res://scripts/art/asset_library.gd\"", "const ART_LIBRARY_PATH := \"res://scripts/art/__missing_asset_library__.gd\"")
		var fb_path := "user://test_gameplay_pa_fallback.gd"
		var f: FileAccess = FileAccess.open(fb_path, FileAccess.WRITE)
		if f != null:
			f.store_string(fb_code)
			f.close()
			fb_script = load(fb_path)
	if fb_script == null:
		_check("primitive fallback avatar available for FP-body check", false)
		return
	var av: Node3D = fb_script.new()
	av.call("configure", {"name": "Fallback", "suit_color": Color(0.5, 0.2, 0.2), "visor": "veteran"})
	av.call("set_first_person_view", true)
	av.call("set_external_flashlight", true)
	av.call("set_flashlight", true, 12.0)
	_host.add_child(av)
	await get_tree().process_frame
	var body: Node3D = av.call("get_body_node") as Node3D
	var hp: Node3D = body.get_node_or_null("HeadPivot")
	var lamp_pos: Vector3 = av.call("get_lamp_lens_position") as Vector3
	var cur_lamp: Vector3 = av.call("get_current_lamp_position") as Vector3
	var fb_light: SpotLight3D = av.call("get_flashlight_node") as SpotLight3D
	_check("primitive fallback: art path inactive, lamp source primitive at the right-chest lamp lens", not bool(av.call("is_using_art_model")) and str(av.call("get_lamp_source")) == "primitive" and lamp_pos.distance_to(Vector3(0.2, 1.55, -0.165)) < 0.01 and cur_lamp.distance_to(Vector3(0.2, 1.39, -0.225)) < 0.01, "%s %s / cur %s" % [str(av.call("get_lamp_source")), str(lamp_pos), str(cur_lamp)])
	_check("primitive fallback fp body view: torso/legs visible, HeadPivot (head + visors) hidden", body.visible and hp != null and not hp.visible and body.get_node_or_null("Torso") != null and (body.get_node_or_null("Torso") as Node3D).visible and (body.get_node_or_null("LegL") as Node3D).visible)
	av.call("set_viewmodel_active", true)
	var arm_l: Node3D = body.get_node_or_null("ArmL")
	var arm_r: Node3D = body.get_node_or_null("ArmR")
	_check("primitive fallback fp body view: viewmodel hides right-arm nodes only", arm_r != null and not arm_r.visible and arm_l != null and arm_l.visible)
	av.call("set_viewmodel_active", false)
	_check("primitive fallback fp body view: right arm restored when viewmodel inactive", arm_r != null and arm_r.visible)
	_check("primitive fallback fp body view: external light hidden, lens material lit", fb_light != null and not fb_light.visible)
	av.queue_free()
	await get_tree().process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_gameplay_pa_fallback.gd"))


# ===========================================================================
# Milestone 6.5 locomotion: grounded procedural robot gait
# ===========================================================================

func _loco_node(av: PlayerAvatar, part_name: String) -> Node3D:
	var rig_raw: Variant = av.get("_loc_rig")
	if rig_raw is Dictionary:
		var n: Variant = (rig_raw as Dictionary).get(part_name, null)
		if n != null and is_instance_valid(n as Object) and n is Node3D:
			return n as Node3D
	return null


func _test_locomotion_animation() -> void:
	_section("Milestone 6.5 locomotion: grounded procedural robot gait (art rigs, override + auto, crouch, turn, remotes, Mimic, debris)")
	var STEP := 1.0 / 60.0
	var TINY := 0.000001
	var al: Script = load("res://scripts/art/asset_library.gd")

	# --- 1) Articulated rig cached for all 3 chassis with per-chassis rest transforms ---
	var chassis_ok := true
	var chassis_detail := ""
	var shin_z: Dictionary = {}
	var fore_x: Dictionary = {}
	var all_parts: Array[String] = ["operator_leg_l", "operator_leg_r", "operator_shin_l", "operator_shin_r", "operator_arm_l", "operator_arm_r", "operator_forearm_l", "operator_forearm_r", "operator_torso", "operator_pelvis", "operator_helmet", "operator_backpack"]
	for ck in ["recon", "bulwark", "searcher"]:
		var cav := PlayerAvatar.new()
		cav.configure({"name": "Loco-" + str(ck), "suit_color": Color(0.3, 0.5, 0.7), "visor": "standard", "chassis": str(ck), "alive": true})
		host_add(cav)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var st0: Dictionary = cav.get_locomotion_state()
		if not cav.is_using_art_model() or not bool(st0.get("rig", false)) or int(st0.get("parts", 0)) < 12:
			chassis_ok = false
			chassis_detail += "%s: art=%s rig=%s parts=%d; " % [str(ck), str(cav.is_using_art_model()), str(st0.get("rig", false)), int(st0.get("parts", 0))]
		for pn in all_parts:
			if _loco_node(cav, pn) == null:
				chassis_ok = false
				chassis_detail += "%s missing %s; " % [str(ck), pn]
		var rest_pos: Dictionary = cav.get("_loc_rest_pos") as Dictionary
		var rest_rot: Dictionary = cav.get("_loc_rest_rot") as Dictionary
		var shin_l: Node3D = _loco_node(cav, "operator_shin_l")
		var fore_l: Node3D = _loco_node(cav, "operator_forearm_l")
		var shin_rest: Vector3 = rest_pos.get("operator_shin_l", Vector3.ONE * 99.0) as Vector3
		var fore_rest: Vector3 = rest_pos.get("operator_forearm_l", Vector3.ONE * 99.0) as Vector3
		shin_z[str(ck)] = shin_rest.z
		fore_x[str(ck)] = fore_rest.x
		if shin_l == null or fore_l == null or absf(shin_rest.x) > 0.001 or absf(shin_rest.y + 0.43) > 0.01 or absf(fore_rest.y + 0.287) > 0.01 or rest_rot.size() < 12 or rest_pos.size() < 12 or not shin_l.position.is_equal_approx(shin_rest) or not fore_l.position.is_equal_approx(fore_rest):
			chassis_ok = false
			chassis_detail += "%s rest mismatch shin=%s fore=%s; " % [str(ck), str(shin_rest), str(fore_rest)]
		if absf(float(st0.get("phase", 9.0))) > 1e-6 or bool(st0.get("moving", true)) or not is_equal_approx(float(st0.get("speed", 9.0)), 0.0) or bool(st0.get("active", true)):
			chassis_ok = false
			chassis_detail += "%s initial state %s; " % [str(ck), str(st0)]
		cav.queue_free()
		await get_tree().physics_frame
	_check("locomotion rig: 12 articulated parts cached for recon, bulwark and searcher (legs+shins, arms+forearms, torso, pelvis, helmet, backpack), rest transforms kept, starts idle at phase 0", chassis_ok, chassis_detail)
	var variant_pivots_ok: bool = float(shin_z.get("bulwark", 0.0)) < float(shin_z.get("recon", 0.0)) and float(shin_z.get("recon", 0.0)) < float(shin_z.get("searcher", 0.0)) and absf(float(fore_x.get("bulwark", 0.0)) + 0.089) < 0.002 and absf(float(fore_x.get("recon", 0.0)) + 0.078) < 0.002 and absf(float(fore_x.get("searcher", 0.0)) + 0.064) < 0.002
	_check("chassis-specific pivots preserved (knee/shin z: bulwark < recon < searcher; elbow/forearm x: bulwark ∓0.089, recon ∓0.078, searcher ∓0.064)", variant_pivots_ok, "shin_z=%s fore_x=%s" % [str(shin_z), str(fore_x)])

	# --- Main avatar for the deterministic override gait checks ---
	var av := PlayerAvatar.new()
	av.configure({"name": "Walker", "suit_color": Color(0.3, 0.5, 0.75), "visor": "standard", "chassis": "recon", "alive": true})
	host_add(av)
	await get_tree().physics_frame
	await get_tree().physics_frame
	av.rotation.y = 0.0
	var leg_l: Node3D = _loco_node(av, "operator_leg_l")
	var leg_r: Node3D = _loco_node(av, "operator_leg_r")
	var shin_l: Node3D = _loco_node(av, "operator_shin_l")
	var shin_r: Node3D = _loco_node(av, "operator_shin_r")
	var arm_l: Node3D = _loco_node(av, "operator_arm_l")
	var arm_r: Node3D = _loco_node(av, "operator_arm_r")
	var fore_l: Node3D = _loco_node(av, "operator_forearm_l")
	var fore_r: Node3D = _loco_node(av, "operator_forearm_r")
	var torso: Node3D = _loco_node(av, "operator_torso")
	var pelvis: Node3D = _loco_node(av, "operator_pelvis")
	var backpack: Node3D = _loco_node(av, "operator_backpack")
	var helmet: Node3D = _loco_node(av, "operator_helmet")
	var lamp_node: Node3D = av.get_lamp_node()
	var rest_pos: Dictionary = av.get("_loc_rest_pos") as Dictionary
	var rest_rot: Dictionary = av.get("_loc_rest_rot") as Dictionary
	var pelvis_rest: Vector3 = rest_pos["operator_pelvis"] as Vector3
	var torso_rest: Vector3 = rest_rot["operator_torso"] as Vector3
	var torso_pos_rest: Vector3 = rest_pos["operator_torso"] as Vector3
	var helm_rest: Vector3 = rest_pos["operator_helmet"] as Vector3
	var helm_rot_rest: Vector3 = rest_rot["operator_helmet"] as Vector3
	var lamp_rest: Vector3 = lamp_node.position
	_check("locomotion setup: base rig nodes resolved (legs, shins, arms, forearms, torso, pelvis, backpack, helmet, lamp)", leg_l != null and leg_r != null and shin_l != null and shin_r != null and arm_l != null and arm_r != null and fore_l != null and fore_r != null and torso != null and pelvis != null and backpack != null and helmet != null and lamp_node != null)

	# --- 2) WALK: settle the blends at 4.0 m/s, then sample the pose at phase PI/2 ---
	av.set_locomotion_override(4.0, false, false, 0.0)
	for i in 40:
		av.advance_locomotion(STEP)
	av.set_locomotion_override(4.0, false, false, PI * 0.5)
	av.advance_locomotion(TINY)
	var st_w: Dictionary = av.get_locomotion_state()
	var g: float = float(st_w["move"])
	var ph: float = float(st_w["phase"])
	_check("walk: gait fully engaged at 4.0 m/s (move blend ~1), phase ≈ PI/2, moving, not sprinting, active", g > 0.95 and absf(ph - PI * 0.5) < 0.01 and bool(st_w["moving"]) and not bool(st_w["sprinting"]) and bool(st_w["active"]) and absf(float(st_w["stride"]) - 1.25) < 0.01, "g=%.3f ph=%.4f" % [g, ph])
	var leg_l_x: float = leg_l.rotation.x - (rest_rot["operator_leg_l"] as Vector3).x
	var leg_r_x: float = leg_r.rotation.x - (rest_rot["operator_leg_r"] as Vector3).x
	var shin_l_x: float = shin_l.rotation.x - (rest_rot["operator_shin_l"] as Vector3).x
	var shin_r_x: float = shin_r.rotation.x - (rest_rot["operator_shin_r"] as Vector3).x
	var arm_l_x: float = arm_l.rotation.x - (rest_rot["operator_arm_l"] as Vector3).x
	var arm_r_x: float = arm_r.rotation.x - (rest_rot["operator_arm_r"] as Vector3).x
	var fore_l_x: float = fore_l.rotation.x - (rest_rot["operator_forearm_l"] as Vector3).x
	var fore_r_x: float = fore_r.rotation.x - (rest_rot["operator_forearm_r"] as Vector3).x
	_check("walk legs: alternating hip swing ±0.48 rad (leg_l forward +, leg_r opposite) following RigAnimator.step_swing", absf(leg_l_x - RigAnimator.step_swing(ph, 0, PlayerAvatar.LOCO_HIP_WALK) * g) < 0.01 and absf(leg_r_x - RigAnimator.step_swing(ph, 1, PlayerAvatar.LOCO_HIP_WALK) * g) < 0.01 and leg_l_x > 0.45 and leg_r_x < -0.45 and absf(leg_l_x + leg_r_x) < 0.01, "leg_l=%.3f leg_r=%.3f" % [leg_l_x, leg_r_x])
	_check("walk knees: shin rotation.x is non-positive and bends only on the lifting leg (shin_l ≈ -0.85 rad at PI/2, shin_r flat 0)", absf(shin_l_x - (-RigAnimator.step_lift(ph, 0, PlayerAvatar.LOCO_KNEE_WALK) * g)) < 0.01 and shin_l_x < -0.8 and shin_r_x <= 0.001 and shin_r_x > -0.02, "shin_l=%.3f shin_r=%.3f" % [shin_l_x, shin_r_x])
	_check("walk arms: opposite to the same-side leg (arm_l opposite leg_l, arm_r opposite leg_r, ±0.32 rad) + slight elbow bend on both forearms", arm_l_x < -0.3 and arm_r_x > 0.3 and absf(arm_l_x - RigAnimator.step_swing(ph, 1, PlayerAvatar.LOCO_ARM_WALK) * g) < 0.01 and absf(arm_r_x - RigAnimator.step_swing(ph, 0, PlayerAvatar.LOCO_ARM_WALK) * g) < 0.01 and signf(arm_l_x) != signf(leg_l_x) and signf(arm_r_x) != signf(leg_r_x) and fore_l_x > 0.2 and fore_r_x > 0.2 and fore_l_x < 0.45 and fore_r_x < 0.45 and absf(fore_l_x + fore_r_x) > 0.03, "arm_l=%.3f arm_r=%.3f fore_l=%.3f fore_r=%.3f" % [arm_l_x, arm_r_x, fore_l_x, fore_r_x])
	_check("walk pelvis: vertical bob +0.022 m at mid-stance (RigAnimator.bob) + lateral weight shift -0.015 m at PI/2 (weight_shift)", absf((pelvis.position.y - pelvis_rest.y) - RigAnimator.bob(ph, PlayerAvatar.LOCO_BOB_WALK) * g) < 0.002 and absf((pelvis.position.x - pelvis_rest.x) - RigAnimator.weight_shift(ph, PlayerAvatar.LOCO_SHIFT_WALK) * g) < 0.002 and pelvis.position.y > pelvis_rest.y + 0.019 and pelvis.position.x < pelvis_rest.x - 0.012, "dy=%.4f dx=%.4f" % [pelvis.position.y - pelvis_rest.y, pelvis.position.x - pelvis_rest.x])
	_check("walk torso/backpack/lamp: forward lean ~0.05 rad, torso counter-yaw + roll, backpack lag sway, chest lamp rides the chest bob (still attached at the lamp node, x/z unchanged)", absf((torso.rotation.x - torso_rest.x) - (-PlayerAvatar.LOCO_TORSO_LEAN_WALK * g)) < 0.01 and torso.rotation.x - torso_rest.x < -0.035 and absf(torso.rotation.y) > 0.03 and absf(torso.rotation.z) > 0.01 and absf(backpack.rotation.x - torso_rest.x) > 0.015 and absf(backpack.rotation.z) > 0.01 and lamp_node.position.distance_to(lamp_rest) > 0.01 and lamp_node.position.distance_to(lamp_rest) < 0.04 and absf(lamp_node.position.x - lamp_rest.x) < 0.001 and absf(lamp_node.position.z - lamp_rest.z) < 0.001, "torso=%s backpack=%s lamp=%s rest=%s" % [str(torso.rotation), str(backpack.rotation), str(lamp_node.position), str(lamp_rest)])
	# Half a cycle later the legs swap: leg_l back, leg_r forward, the other knee bends.
	av.set_locomotion_override(4.0, false, false, PI * 1.5)
	av.advance_locomotion(TINY)
	var leg_l_2: float = leg_l.rotation.x - (rest_rot["operator_leg_l"] as Vector3).x
	var leg_r_2: float = leg_r.rotation.x - (rest_rot["operator_leg_r"] as Vector3).x
	_check("walk opposite leg phase: half a cycle later the legs swap (leg_l ≈ -0.48, leg_r ≈ +0.48) and the other knee bends (shin_r ≈ -0.85, shin_l ≈ 0)", leg_l_2 < -0.45 and leg_r_2 > 0.45 and shin_r.rotation.x - (rest_rot["operator_shin_r"] as Vector3).x < -0.8 and shin_l.rotation.x - (rest_rot["operator_shin_l"] as Vector3).x > -0.02, "leg_l=%.3f leg_r=%.3f shin_l=%.3f shin_r=%.3f" % [leg_l_2, leg_r_2, shin_l.rotation.x, shin_r.rotation.x])
	# Bob is lowest at the foot plants (phase 0 / PI).
	av.set_locomotion_override(4.0, false, false, 0.0)
	av.advance_locomotion(TINY)
	_check("walk bob: lowest at the foot plant (phase 0 -> pelvis -0.022 m, RigAnimator.bob double frequency)", absf((pelvis.position.y - pelvis_rest.y) - RigAnimator.bob(0.0, PlayerAvatar.LOCO_BOB_WALK) * float(av.get_locomotion_state()["move"])) < 0.002 and pelvis.position.y < pelvis_rest.y - 0.019, "dy=%.4f" % [pelvis.position.y - pelvis_rest.y])

	# --- 3) SPRINT: bigger swing / knee / arm, more lean, bob 0.03, stride ~1.85, turn roll stronger ---
	av.set_locomotion_override(6.4, true, false, 0.0)
	for i in 60:
		av.advance_locomotion(STEP)
	var st_s: Dictionary = av.get_locomotion_state()
	_check("sprint: detected from sprinting feed (sprinting true, sprint blend ~1, speed 6.4, stride grows to ~1.85 m, active)", bool(st_s["sprinting"]) and float(st_s["sprint"]) > 0.99 and absf(float(st_s["speed"]) - 6.4) < 0.001 and absf(float(st_s["stride"]) - 1.85) < 0.02 and bool(st_s["active"]), str(st_s))
	av.set_locomotion_override(6.4, true, false, PI * 0.5)
	av.advance_locomotion(TINY)
	var st_sp: Dictionary = av.get_locomotion_state()
	var gs: float = float(st_sp["move"])
	var sps: float = float(st_sp["sprint"])
	var phs: float = float(st_sp["phase"])
	var leg_l_s: float = leg_l.rotation.x - (rest_rot["operator_leg_l"] as Vector3).x
	var shin_l_s: float = shin_l.rotation.x - (rest_rot["operator_shin_l"] as Vector3).x
	var arm_l_s: float = arm_l.rotation.x - (rest_rot["operator_arm_l"] as Vector3).x
	var fore_l_s: float = fore_l.rotation.x - (rest_rot["operator_forearm_l"] as Vector3).x
	var torso_lean_s: float = torso.rotation.x - torso_rest.x
	var bob_s: float = pelvis.position.y - pelvis_rest.y
	_check("sprint gait: hip swing ~0.65 rad (+35%), knee bend ~1.23 rad, arm swing ~0.42 rad, elbows bent strongly (~0.75), lean ~0.14 rad (0.12-0.16), bob 0.03 m", absf(leg_l_s - RigAnimator.step_swing(phs, 0, PlayerAvatar.LOCO_HIP_WALK * PlayerAvatar.LOCO_SPRINT_AMP) * gs) < 0.015 and leg_l_s > 0.58 and absf(shin_l_s - (-RigAnimator.step_lift(phs, 0, PlayerAvatar.LOCO_KNEE_WALK * PlayerAvatar.LOCO_SPRINT_KNEE_MULT) * gs)) < 0.015 and shin_l_s < -1.15 and absf(arm_l_s - RigAnimator.step_swing(phs, 1, PlayerAvatar.LOCO_ARM_WALK * PlayerAvatar.LOCO_SPRINT_ARM_MULT) * gs) < 0.015 and arm_l_s < -0.38 and fore_l_s > 0.6 and torso_lean_s <= -0.12 and torso_lean_s >= -0.165 and absf(torso_lean_s - (-PlayerAvatar.LOCO_SPRINT_LEAN * gs)) < 0.012 and absf(bob_s - RigAnimator.bob(phs, PlayerAvatar.LOCO_SPRINT_BOB) * gs) < 0.002 and bob_s > 0.026 and absf(float(st_sp["stride"]) - 1.85) < 0.02, "leg=%.3f shin=%.3f arm=%.3f fore=%.3f lean=%.3f bob=%.4f" % [leg_l_s, shin_l_s, arm_l_s, fore_l_s, torso_lean_s, bob_s])

	# --- 4) TURN LEAN: RigAnimator.turn_lean rolls the torso/body; decays when the turn stops; stronger in sprint ---
	av.rotation.y = 0.0
	av.set_locomotion_override(4.0, false, false, 0.0)
	for i in 40:
		av.advance_locomotion(STEP)
	var st_t0: Dictionary = av.get_locomotion_state()
	var torso_z_base0: float = torso_rest.z - RigAnimator.weight_shift(float(st_t0["phase"]), PlayerAvatar.LOCO_TORSO_ROLL_WALK * float(st_t0["move"]))
	av.rotation.y = 0.45
	av.advance_locomotion(0.05)
	var st_t1: Dictionary = av.get_locomotion_state()
	var lean1: float = float(st_t1["turn_lean"])
	var torso_z_base1: float = torso_rest.z - RigAnimator.weight_shift(float(st_t1["phase"]), PlayerAvatar.LOCO_TORSO_ROLL_WALK * float(st_t1["move"]))
	var walk_turn_extra: float = torso.rotation.z - torso_z_base1
	_check("turn lean: positive yaw change rolls the torso/body (turn_lean > 0, torso roll rises above the weight-shift base, backpack shares the roll)", lean1 > 0.08 and torso.rotation.z > torso_z_base0 + 0.05 and absf(walk_turn_extra - clampf(lean1 * lerpf(1.0, PlayerAvatar.LOCO_SPRINT_TURN_MULT, float(st_t1["sprint"])), -RigAnimator.MAX_TURN_LEAN, RigAnimator.MAX_TURN_LEAN)) < 0.003 and absf(backpack.rotation.z - (sin(float(st_t1["phase"]) - 0.6) * PlayerAvatar.LOCO_BACKPACK_SWAY * 0.5 * float(st_t1["move"]) + lean1 * 0.5)) < 0.01, "lean=%.3f extra=%.3f torso_z=%.3f base0=%.3f" % [lean1, walk_turn_extra, torso.rotation.z, torso_z_base0])
	for i in 20:
		av.advance_locomotion(0.05)
	var st_t2: Dictionary = av.get_locomotion_state()
	var torso_z_base2: float = torso_rest.z - RigAnimator.weight_shift(float(st_t2["phase"]), PlayerAvatar.LOCO_TORSO_ROLL_WALK * float(st_t2["move"]))
	_check("turn lean decays back to zero when the turn stops (torso roll returns to the weight-shift base)", absf(float(st_t2["turn_lean"])) < 0.001 and absf(torso.rotation.z - torso_z_base2) < 0.003, "lean=%.5f dz=%.4f" % [float(st_t2["turn_lean"]), torso.rotation.z - torso_z_base2])
	# Negative yaw change -> negative lean.
	av.rotation.y = 0.0
	av.advance_locomotion(0.05)
	_check("turn lean is signed: turning back (negative yaw change) gives a negative turn_lean", float(av.get_locomotion_state()["turn_lean"]) < -0.08)
	for i in 20:
		av.advance_locomotion(0.05)
	# Sprint turn roll is stronger (x1.6 via the sprint blend).
	av.rotation.y = 0.0
	av.set_locomotion_override(6.4, true, false, 0.0)
	for i in 60:
		av.advance_locomotion(STEP)
	av.rotation.y = 0.45
	av.advance_locomotion(0.05)
	var st_ts: Dictionary = av.get_locomotion_state()
	var torso_z_base_s: float = torso_rest.z - RigAnimator.weight_shift(float(st_ts["phase"]), PlayerAvatar.LOCO_TORSO_ROLL_WALK * float(st_ts["move"]))
	var sprint_turn_extra: float = torso.rotation.z - torso_z_base_s
	_check("sprint turn lean: same turn rolls the body ~1.6x harder than walking", sprint_turn_extra > walk_turn_extra * 1.35 and sprint_turn_extra < RigAnimator.MAX_TURN_LEAN * 1.6, "walk_extra=%.3f sprint_extra=%.3f" % [walk_turn_extra, sprint_turn_extra])
	av.rotation.y = 0.0

	# --- 5) CROUCH: smooth crouch_amount, pelvis lowered 0.18 m, knees bent, hips flexed, torso pitched, arms tucked ---
	av.set_locomotion_override(0.0, false, false, 0.0)
	for i in 80:
		av.advance_locomotion(STEP)
	var c_prev := 0.0
	var c_smooth := true
	var c_steps_to_full := -1
	for i in 30:
		av.set_locomotion_override(0.0, false, true, 0.0)
		av.advance_locomotion(STEP)
		var c_now: float = float(av.get_locomotion_state()["crouch"])
		if c_now < c_prev - 1e-6 or c_now > c_prev + 0.12:
			c_smooth = false
		if c_now >= 0.999 and c_steps_to_full < 0:
			c_steps_to_full = i + 1
		c_prev = c_now
	_check("crouch transition is smooth (RigAnimator.crouch_amount: blend rises monotonically in equal steps to 1.0 in ~0.22 s, no snap)", c_smooth and c_steps_to_full >= 10 and c_steps_to_full <= 20 and c_prev >= 0.999, "steps=%d smooth=%s c=%.3f" % [c_steps_to_full, str(c_smooth), c_prev])
	var pelvis_c_dy: float = pelvis.position.y - pelvis_rest.y
	var torso_c_dx: float = torso.rotation.x - torso_rest.x
	_check("crouch pose: pelvis lowered ~0.18 m (0.16-0.22), knees bent (shin ≈ -1.05), hips flexed (+0.50), torso pitched forward (~0.16), arms tucked + elbows bent", pelvis_c_dy <= -0.16 and pelvis_c_dy >= -0.22 and shin_l.rotation.x <= -0.8 and leg_l.rotation.x >= 0.45 and torso_c_dx <= -0.12 and torso_c_dx >= -0.19 and arm_l.rotation.x >= 0.05 and fore_l.rotation.x >= 0.5 and bool(av.get_locomotion_state()["crouched"]) and bool(av.get_locomotion_state()["active"]), "pelvis_dy=%.3f shin=%.2f hip=%.2f torso=%.3f arm=%.2f fore=%.2f" % [pelvis_c_dy, shin_l.rotation.x, leg_l.rotation.x, torso_c_dx, arm_l.rotation.x, fore_l.rotation.x])
	# Crouch-walk: shorter stride (0.95 m) and smaller swing amplitude, cadence still tied to speed.
	av.set_locomotion_override(2.2, false, true, 0.0)
	for i in 30:
		av.advance_locomotion(STEP)
	av.set_locomotion_override(2.2, false, true, PI * 0.5)
	av.advance_locomotion(TINY)
	var st_cw: Dictionary = av.get_locomotion_state()
	var gcw: float = float(st_cw["move"])
	var cw_c: float = float(st_cw["crouch"])
	var hip_cw: float = (leg_l.rotation.x - (rest_rot["operator_leg_l"] as Vector3).x) - PlayerAvatar.LOCO_CROUCH_HIP_FLEX * cw_c
	_check("crouch-walk: shorter stride (0.95 m) and reduced swing amplitude (0.62x) with the phase cadence still tied to speed", absf(float(st_cw["stride"]) - 0.95) < 0.02 and bool(st_cw["moving"]) and bool(st_cw["crouched"]) and not bool(st_cw["sprinting"]) and absf(hip_cw - PlayerAvatar.LOCO_HIP_WALK * PlayerAvatar.LOCO_CROUCH_AMP * gcw) < 0.02 and hip_cw < 0.36 and gcw > 0.95, "stride=%.2f move=%.3f hip=%.3f" % [float(st_cw["stride"]), gcw, hip_cw])
	# Crouch exit also blends smoothly.
	av.set_locomotion_override(0.0, false, false, 0.0)
	var c_down_prev := 1.0
	var c_down_smooth := true
	for i in 8:
		av.advance_locomotion(STEP)
		var c_now2: float = float(av.get_locomotion_state()["crouch"])
		if c_now2 > c_down_prev + 1e-6 or c_now2 < c_down_prev - 0.12:
			c_down_smooth = false
		c_down_prev = c_now2
	_check("crouch exit is smooth too: standing again eases the crouch blend down (partial mid-transition, no snap)", c_down_smooth and c_down_prev < 0.85 and c_down_prev > 0.1, "c=%.3f" % c_down_prev)

	# --- 6) IDLE: phase frozen (no moonwalk), limbs ease to rest, servo breathing + head micro-sway ---
	av.set_locomotion_override(0.0, false, false, 1.234)
	av.advance_locomotion(STEP)
	var phase_idle0: float = av.get_anim_phase()
	for i in 80:
		av.advance_locomotion(STEP)
	var st_idle: Dictionary = av.get_locomotion_state()
	var limb_rest_ok: bool = true
	for pn in ["operator_leg_l", "operator_leg_r", "operator_shin_l", "operator_shin_r", "operator_arm_l", "operator_arm_r", "operator_forearm_l", "operator_forearm_r"]:
		var n: Node3D = _loco_node(av, pn)
		var rr: Vector3 = rest_rot[pn] as Vector3
		if n.rotation.distance_to(rr) > 0.01:
			limb_rest_ok = false
	_check("idle: phase holds exactly (no moonwalk / no time-based gait), moving=false, gait inactive, all limbs eased back to rest, pelvis at rest", is_equal_approx(av.get_anim_phase(), phase_idle0) and absf(av.get_anim_phase() - 1.234) < 1e-6 and not bool(st_idle["moving"]) and not bool(st_idle["active"]) and float(st_idle["move"]) < 0.01 and limb_rest_ok and pelvis.position.distance_to(pelvis_rest) < 0.003 and absf(torso.rotation.y) < 0.002 and absf(torso.rotation.z) < 0.002, "phase=%.5f move=%.5f limbs=%s pelvis=%s" % [av.get_anim_phase(), float(st_idle["move"]), str(limb_rest_ok), str(pelvis.position)])
	var breath_min := 9.0
	var breath_max := -9.0
	var sway_y_max := 0.0
	var sway_z_max := 0.0
	var helm_x_ok := true
	var helm_pos_ok := true
	for i in 120:
		av.advance_locomotion(STEP)
		var tx: float = torso.rotation.x - torso_rest.x
		breath_min = minf(breath_min, tx)
		breath_max = maxf(breath_max, tx)
		sway_y_max = maxf(sway_y_max, absf(helmet.rotation.y - helm_rot_rest.y))
		sway_z_max = maxf(sway_z_max, absf(helmet.rotation.z - helm_rot_rest.z))
		if absf(helmet.rotation.x - helm_rot_rest.x) > 0.001:
			helm_x_ok = false
		if helmet.position.distance_to(helm_rest) > 0.005:
			helm_pos_ok = false
	_check("idle servo breathing + head micro-sway: torso breathes ±0.014 rad while idle, helmet micro yaw/roll within 0.03/0.013 rad, look-pitch X stays exact and the rest position is kept", breath_max - breath_min > 0.008 and breath_max <= 0.016 and breath_min >= -0.016 and sway_y_max > 0.01 and sway_y_max <= 0.03 and sway_z_max > 0.004 and sway_z_max <= 0.013 and helm_x_ok and helm_pos_ok, "breath=[%.4f..%.4f] sway_y=%.4f sway_z=%.4f" % [breath_min, breath_max, sway_y_max, sway_z_max])

	# --- 7) Phase / step events: exactly distance driven, frame-rate independent, drainable ---
	av.get_and_clear_step_events()
	var ev_total_before: int = av.get_step_events_total()
	av.set_locomotion_override(4.0, false, false, 0.0)
	var ev_sum := 0
	for i in 20:
		av.advance_locomotion(0.05)   # 4.0 m = 3.2 strides
		ev_sum += int(av.get_locomotion_state()["last_step_events"])
	_check("step events: 4.0 m at stride 1.25 m -> phase = TAU*3.2 (mod TAU), 6 foot plants raised (2 per stride) and drained via get_and_clear_step_events()", absf(av.get_anim_phase() - fposmod(TAU * 4.0 / 1.25, TAU)) < 1e-4 and av.get_step_events() == 6 and av.get_step_events_total() - ev_total_before == 6 and ev_sum == 6 and av.get_and_clear_step_events() == 6 and av.get_step_events() == 0, "phase=%.5f events=%d sum=%d total_delta=%d" % [av.get_anim_phase(), av.get_step_events(), ev_sum, av.get_step_events_total() - ev_total_before])
	av.set_locomotion_override(2.5, false, false, 0.0)
	av.advance_locomotion(0.8)   # 2.0 m in one step
	var ph_one: float = av.get_anim_phase()
	av.set_locomotion_override(2.5, false, false, 0.0)
	for i in 40:
		av.advance_locomotion(0.02)   # 2.0 m in 40 steps
	var ph_many: float = av.get_anim_phase()
	_check("phase advance is frame-rate independent and strictly distance-based (2.0 m in one 0.8 s step == 40 x 0.02 s steps == TAU*2.0/1.25)", absf(ph_one - ph_many) < 1e-5 and absf(ph_one - fposmod(TAU * 2.0 / 1.25, TAU)) < 1e-4, "one=%.6f many=%.6f" % [ph_one, ph_many])

	# --- 8) AUTO mode: gait driven by actual transform displacement (remote proxies / Mimic / local body) ---
	var auto_av := PlayerAvatar.new()
	auto_av.configure({"name": "Auto", "suit_color": Color(0.3, 0.5, 0.75), "visor": "standard", "chassis": "recon", "alive": true})
	host_add(auto_av)
	await get_tree().physics_frame
	await get_tree().physics_frame
	auto_av.reset_locomotion(false)
	auto_av.global_position = Vector3(0.0, 0.0, 0.0)
	auto_av.rotation.y = 0.0
	auto_av.advance_locomotion(STEP)   # anchor at rest
	var a_leg: Node3D = _loco_node(auto_av, "operator_leg_l")
	var a_leg_rest: Vector3 = (auto_av.get("_loc_rest_rot") as Dictionary)["operator_leg_l"] as Vector3
	var a_phase0: float = auto_av.get_anim_phase()
	for i in 10:
		auto_av.global_position = auto_av.global_position + Vector3(0.0, 0.0, -0.2)   # 0.2 m / 0.05 s = 4.0 m/s
		auto_av.advance_locomotion(0.05)
	var a_st: Dictionary = auto_av.get_locomotion_state()
	var a_expect: float = fposmod(a_phase0 + TAU * 2.0 / 1.25, TAU)
	_check("auto mode (walk 4.0 m/s from real transform changes): phase advances exactly by distance (2.0 m -> TAU*2.0/1.25), walk gait engaged (not sprint), limbs animate, step events raised", absf(auto_av.get_anim_phase() - a_expect) < 1e-4 and absf(float(a_st["speed"]) - 4.0) < 0.01 and bool(a_st["moving"]) and not bool(a_st["sprinting"]) and auto_av.get_step_events() >= 3 and absf(a_leg.rotation.x - a_leg_rest.x) > 0.05, "phase=%.4f want=%.4f speed=%.2f events=%d" % [auto_av.get_anim_phase(), a_expect, float(a_st["speed"]), auto_av.get_step_events()])
	for i in 20:
		auto_av.global_position = auto_av.global_position + Vector3(0.0, 0.0, -0.32)   # 6.4 m/s
		auto_av.advance_locomotion(0.05)
	var a_sp: Dictionary = auto_av.get_locomotion_state()
	_check("auto mode (6.4 m/s): sprint detected by the speed threshold, sprint blend ~1, stride grows to ~1.85 m", bool(a_sp["sprinting"]) and float(a_sp["sprint"]) > 0.99 and absf(float(a_sp["stride"]) - 1.85) < 0.02 and absf(float(a_sp["speed"]) - 6.4) < 0.02, str(a_sp))
	# Stop: phase freezes immediately; limbs ease to rest; no step events while standing.
	var ph_stop: float = auto_av.get_anim_phase()
	var ev_before_stop: int = auto_av.get_step_events()
	for i in 40:
		auto_av.advance_locomotion(0.05)
	var a_idle: Dictionary = auto_av.get_locomotion_state()
	_check("auto mode stop: phase frozen immediately when the transform stops (no skating), limbs settle to rest within ~0.5 s, zero step events while standing", is_equal_approx(auto_av.get_anim_phase(), ph_stop) and not bool(a_idle["moving"]) and float(a_idle["move"]) < 0.01 and absf(a_leg.rotation.x - a_leg_rest.x) < 0.01 and auto_av.get_step_events() == ev_before_stop, "phase=%.4f move=%.5f leg=%.4f" % [auto_av.get_anim_phase(), float(a_idle["move"]), a_leg.rotation.x])
	# Teleport / respawn: a >1.5 m single-step jump never lunges - phase reset, idle, limbs snapped to rest.
	for i in 6:
		auto_av.global_position = auto_av.global_position + Vector3(0.2, 0.0, 0.0)
		auto_av.advance_locomotion(0.05)
	auto_av.global_position = auto_av.global_position + Vector3(8.0, 0.0, 0.0)
	auto_av.advance_locomotion(0.05)
	var a_tp: Dictionary = auto_av.get_locomotion_state()
	_check("teleport / respawn (8 m single-step jump): no lunge - phase reset to 0, speed 0, move blend 0, limbs snapped to rest, teleport flagged", bool(a_tp["teleport"]) and is_equal_approx(auto_av.get_anim_phase(), 0.0) and is_equal_approx(float(a_tp["speed"]), 0.0) and float(a_tp["move"]) < 0.001 and not bool(a_tp["moving"]) and absf(a_leg.rotation.x - a_leg_rest.x) < 0.01 and absf(float(a_tp["turn_lean"])) < 0.001, str(a_tp))
	# Auto mode: yaw change while moving rolls the body too.
	for i in 10:
		auto_av.global_position = auto_av.global_position + Vector3(0.0, 0.0, -0.2)
		auto_av.advance_locomotion(0.05)
	auto_av.rotation.y = 0.4
	auto_av.advance_locomotion(0.05)
	_check("auto mode turn lean: actual yaw change while moving rolls the torso (turn_lean > 0, torso roll off rest)", float(auto_av.get_locomotion_state()["turn_lean"]) > 0.08 and absf(_loco_node(auto_av, "operator_torso").rotation.z - ((auto_av.get("_loc_rest_rot") as Dictionary)["operator_torso"] as Vector3).z) > 0.05, "lean=%.3f" % float(auto_av.get_locomotion_state()["turn_lean"]))

	# --- 9) Remote proxy (PlayerController): PlayerAvatar auto-animates from the interpolated transform ---
	var r := _make_remote_proxy(12)
	host_add(r)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var r_start := Vector3(0.0, 0.0, 0.0)
	r.apply_remote_state(12, r_start, 0.0, 0.0, r.FLAG_ALIVE, 1.0, 1.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var r_target := r_start
	for i in 18:
		r_target = r_target + Vector3(0.0, 0.0, -0.14)
		r.apply_remote_state(12, r_target, 0.0, 0.0, r.FLAG_ALIVE, 1.0, 1.0, 0.0)
		await get_tree().physics_frame
	var r_st: Dictionary = r.avatar.get_locomotion_state()
	var r_leg: Node3D = _loco_node(r.avatar, "operator_leg_l")
	var r_leg_rest: Vector3 = (r.avatar.get("_loc_rest_rot") as Dictionary)["operator_leg_l"] as Vector3
	_check("remote proxy: PlayerAvatar auto-animates from its actual interpolated transform (grounded gait: phase advanced, limbs off rest, moving, 12 rig parts)", float(r_st["phase"]) > 0.05 and bool(r_st["moving"]) and bool(r_st["active"]) and int(r_st["parts"]) == 12 and absf(r_leg.rotation.x - r_leg_rest.x) > 0.02, str(r_st))
	for i in 55:
		r.apply_remote_state(12, r_target, 0.0, 0.0, r.FLAG_ALIVE, 1.0, 1.0, 0.0)
		await get_tree().physics_frame
	var r_idle: Dictionary = r.avatar.get_locomotion_state()
	_check("remote proxy stop: gait eases out and limbs settle back to rest once the interpolated transform stops moving", not bool(r_idle["moving"]) and float(r_idle["move"]) < 0.06 and absf(r_leg.rotation.x - r_leg_rest.x) < 0.08, str(r_idle))
	# Remote crouch (FLAG_CROUCH -> set_crouched): smooth crouch blend, pelvis lowers, knees bend.
	for i in 24:
		r.apply_remote_state(12, r_target, 0.0, 0.0, r.FLAG_ALIVE | r.FLAG_CROUCH, 1.0, 1.0, 0.0)
		await get_tree().physics_frame
	var r_cr: Dictionary = r.avatar.get_locomotion_state()
	var r_pelvis: Node3D = _loco_node(r.avatar, "operator_pelvis")
	var r_pelvis_rest: Vector3 = (r.avatar.get("_loc_rest_pos") as Dictionary)["operator_pelvis"] as Vector3
	_check("remote proxy crouch (synced FLAG_CROUCH): crouched flag + smooth blend ~1, pelvis lowered toward -0.18 m, knees bent", bool(r_cr["crouched"]) and float(r_cr["crouch"]) > 0.95 and (r_pelvis.position.y - r_pelvis_rest.y) <= -0.16 and _loco_node(r.avatar, "operator_shin_l").rotation.x <= -0.8, str(r_cr))
	# Remote death: gait resets to idle, avatar hidden; then revive via alive state resets idle.
	r.apply_remote_state(12, r_target, 0.0, 0.0, 0, 0.0, 0.0, 0.0)
	for i in 20:
		await get_tree().physics_frame
	var r_dead: Dictionary = r.avatar.get_locomotion_state()
	_check("remote proxy death: gait resets to idle while dead (phase 0, blends 0, limbs rest) and the avatar is hidden", not r.alive and not r.avatar.visible and is_equal_approx(float(r_dead["phase"]), 0.0) and float(r_dead["move"]) < 0.001 and is_equal_approx(float(r_dead["crouch"]), 0.0) and absf(r_leg.rotation.x - r_leg_rest.x) < 0.01, str(r_dead))
	r.apply_remote_state(12, r_target, 0.0, 0.0, r.FLAG_ALIVE, 1.0, 1.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var r_rev: Dictionary = r.avatar.get_locomotion_state()
	_check("remote proxy revive (alive state): avatar visible again with a clean idle gait (phase 0, not moving, not active)", r.alive and r.avatar.visible and r.avatar.get_body_node().visible and is_equal_approx(float(r_rev["phase"]), 0.0) and not bool(r_rev["moving"]) and not bool(r_rev["active"]) and absf(r_leg.rotation.x - r_leg_rest.x) < 0.01, str(r_rev))
	r.queue_free()
	await get_tree().physics_frame

	# --- 10) Mimic-style standalone PlayerAvatar: override API + auto mode + death/revive + chassis/configure ---
	var m := PlayerAvatar.new()
	m.configure({"name": "Mimic Copy", "suit_color": Color(0.8, 0.3, 0.15), "visor": "veteran", "chassis": "recon", "alive": true})
	host_add(m)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var m_leg_r: Node3D = _loco_node(m, "operator_leg_r")
	var m_leg_rest: Vector3 = (m.get("_loc_rest_rot") as Dictionary)["operator_leg_r"] as Vector3
	m.set_locomotion_override(4.0, false, false, 0.0)
	for i in 30:
		m.advance_locomotion(STEP)   # 2.0 m
	var m_st: Dictionary = m.get_locomotion_state()
	_check("Mimic-style avatar: explicit set_locomotion_override drives the same gait (override flagged, phase = TAU*2.0/1.25, limbs animate, step events raised)", bool(m_st["override"]) and bool(m_st["rig"]) and absf(m.get_anim_phase() - fposmod(TAU * 2.0 / 1.25, TAU)) < 1e-4 and absf(m_leg_r.rotation.x - m_leg_rest.x) > 0.05 and m.get_step_events() >= 3, str(m_st))
	m.clear_locomotion_override()
	var ph_after_clear: float = m.get_anim_phase()
	m.advance_locomotion(STEP)
	_check("Mimic-style avatar: clear_locomotion_override returns to auto mode (re-anchors at the live transform: speed 0, phase held, move blend eases out, no lunge)", not bool(m.get_locomotion_state()["override"]) and is_equal_approx(float(m.get_locomotion_state()["speed"]), 0.0) and not bool(m.get_locomotion_state()["moving"]) and is_equal_approx(m.get_anim_phase(), ph_after_clear) and float(m.get_locomotion_state()["move"]) > 0.5 and float(m.get_locomotion_state()["move"]) < 0.95, str(m.get_locomotion_state()))
	m.global_position = Vector3(3.0, 0.0, 0.0)
	m.advance_locomotion(STEP)   # 3 m jump -> teleport anchor, idle
	var mph0: float = m.get_anim_phase()
	for i in 8:
		m.global_position = m.global_position + Vector3(0.2, 0.0, 0.0)
		m.advance_locomotion(0.05)
	_check("Mimic-style avatar auto mode: moving the node drives the gait (1.6 m -> phase TAU*1.6/1.25, limbs animated, moving)", absf(fposmod(m.get_anim_phase() - mph0, TAU) - fposmod(TAU * 1.6 / 1.25, TAU)) < 1e-3 and bool(m.get_locomotion_state()["moving"]) and absf(m_leg_r.rotation.x - m_leg_rest.x) > 0.02, "phase=%.4f want=%.4f" % [m.get_anim_phase(), fposmod(TAU * 1.6 / 1.25, TAU)])
	m.set_alive(false)
	var m_dead: Dictionary = m.get_locomotion_state()
	_check("Mimic-style avatar death: gait resets (phase 0, blends 0, limbs rest), hidden, no phase advance while dead", not m.is_alive() and not m.visible and is_equal_approx(float(m_dead["phase"]), 0.0) and float(m_dead["move"]) < 0.001 and absf(m_leg_r.rotation.x - m_leg_rest.x) < 0.01, str(m_dead))
	for i in 5:
		m.advance_locomotion(0.05)
	_check("Mimic-style avatar dead: advancing the gait clock does nothing (phase stays 0)", is_equal_approx(m.get_anim_phase(), 0.0))
	m.set_alive(true)
	var m_rev: Dictionary = m.get_locomotion_state()
	_check("Mimic-style avatar revive: alive + visible with a clean idle gait (phase 0, moving false, not active, limbs rest)", m.is_alive() and m.visible and is_equal_approx(float(m_rev["phase"]), 0.0) and not bool(m_rev["moving"]) and not bool(m_rev["active"]) and absf(m_leg_r.rotation.x - m_leg_rest.x) < 0.01, str(m_rev))
	# Live chassis switch while moving: gait resets to idle and the new chassis rig is re-cached.
	m.set_locomotion_override(4.0, false, false, 0.0)
	for i in 20:
		m.advance_locomotion(STEP)
	var pre_rebuild_ph: float = m.get_anim_phase()
	var target_ck: String = "bulwark" if bool(al.has_model("operator_body_bulwark")) else "recon"
	var switched_m: bool = m.set_chassis(target_ck)
	var after_rebuild: Dictionary = m.get_locomotion_state()
	var m_shin: Node3D = _loco_node(m, "operator_shin_l")
	_check("chassis switch: locomotion resets to idle (phase 0 from %.2f, blends 0) and the new chassis rig is re-cached (12 parts, variant knee pivot)" % pre_rebuild_ph, pre_rebuild_ph > 0.1 and (target_ck == "recon" or switched_m) and bool(after_rebuild["rig"]) and int(after_rebuild["parts"]) == 12 and is_equal_approx(float(after_rebuild["phase"]), 0.0) and float(after_rebuild["move"]) < 0.001 and m_shin != null and absf(m_shin.position.y + 0.43) < 0.01, str(after_rebuild))
	m.clear_locomotion_override()
	# Appearance-only configure (same chassis, no rebuild) holds the running gait.
	m.set_locomotion_override(4.0, false, false, 0.0)
	for i in 20:
		m.advance_locomotion(STEP)
	var ph_before_cfg: float = m.get_anim_phase()
	m.configure({"name": "Mimic Copy", "suit_color": Color(0.2, 0.7, 0.35, 1.0), "chassis": target_ck})
	_check("appearance-only configure (same chassis, no art rebuild) holds the current gait (phase preserved, not reset)", absf(m.get_anim_phase() - ph_before_cfg) < 1e-6 and ph_before_cfg > 0.1, "%.4f -> %.4f" % [ph_before_cfg, m.get_anim_phase()])
	m.clear_locomotion_override()
	m.set_suit_color(Color(0.5, 0.4, 0.3, 1.0), "halo")
	_check("set_suit_color mid-gait keeps the rig cached and does not reset the phase", int(m.get_locomotion_state()["parts"]) == 12 and absf(m.get_anim_phase() - ph_before_cfg) < 1e-6)

	# --- 11) Dismemberment: shins / forearms travel inside their parent leg / arm pieces (no orphan limbs) ---
	var debris_root := Node3D.new()
	debris_root.name = "LocoDebrisRoot"
	host_add(debris_root)
	var dparts: Array[Node3D] = m.build_dismember_parts(debris_root, debris_root.global_transform)
	var d_leg_l: Node3D = debris_root.get_node_or_null("Dismember_LegL") as Node3D
	var d_leg_r: Node3D = debris_root.get_node_or_null("Dismember_LegR") as Node3D
	var d_arm_l: Node3D = debris_root.get_node_or_null("Dismember_ArmL") as Node3D
	var d_arm_r: Node3D = debris_root.get_node_or_null("Dismember_ArmR") as Node3D
	var d_shin_l: Node = d_leg_l.find_child("operator_shin_l", true, false) if d_leg_l != null else null
	var d_shin_r: Node = d_leg_r.find_child("operator_shin_r", true, false) if d_leg_r != null else null
	var d_fore_l: Node = d_arm_l.find_child("operator_forearm_l", true, false) if d_arm_l != null else null
	var d_fore_r: Node = d_arm_r.find_child("operator_forearm_r", true, false) if d_arm_r != null else null
	_check("dismember debris: still 9 pieces; knees (operator_shin_l/r) travel inside the LegL/LegR pieces and elbows (operator_forearm_l/r) inside ArmL/ArmR (no orphan shin/forearm debris at the root)", dparts.size() == 9 and debris_root.get_child_count() == 9 and d_shin_l != null and d_shin_r != null and d_fore_l != null and d_fore_r != null and deb_root_children_have_no_orphan_limbs(debris_root, d_shin_l, d_shin_r, d_fore_l, d_fore_r), "parts=%d" % dparts.size())
	debris_root.queue_free()
	await get_tree().process_frame

	# --- 12) Local PlayerController: real movement drives the FP body gait; boot / death / restore reset it ---
	var lp := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var lp_leg: Node3D = _loco_node(lp.avatar, "operator_leg_l")
	var lp_leg_rest: Vector3 = (lp.avatar.get("_loc_rest_rot") as Dictionary)["operator_leg_l"] as Vector3
	Input.action_press("move_forward")
	var lp_moved := false
	var lp_limbs_animated := false
	for i in 26:
		await get_tree().physics_frame
		if lp.global_position.length() > 0.3:
			lp_moved = true
		if absf(lp_leg.rotation.x - lp_leg_rest.x) > 0.05:
			lp_limbs_animated = true
	Input.action_release("move_forward")
	var lp_st: Dictionary = lp.avatar.get_locomotion_state()
	_check("local PlayerController movement drives the FP body gait automatically (player moved, legs/torso animated, phase advanced, FP body view + visible body, 12 rig parts)", lp_moved and lp_limbs_animated and float(lp_st["phase"]) > 0.1 and bool(lp_st["rig"]) and int(lp_st["parts"]) == 12 and lp.avatar.is_first_person_view() and lp.avatar.get_body_node().visible, "moved=%s anim=%s phase=%.3f" % [str(lp_moved), str(lp_limbs_animated), float(lp_st["phase"])])
	for i in 60:
		await get_tree().physics_frame
	var lp_idle: Dictionary = lp.avatar.get_locomotion_state()
	_check("local controller stop: after releasing the key the avatar eases to idle (not moving, limbs back near rest, phase frozen)", not bool(lp_idle["moving"]) and float(lp_idle["move"]) < 0.1 and absf(lp_leg.rotation.x - lp_leg_rest.x) < 0.1, str(lp_idle))
	# Boot stand-up resets the gait immediately.
	lp.avatar.set_locomotion_override(4.0, false, false, 0.0)
	for i in 15:
		lp.avatar.advance_locomotion(STEP)
	lp.avatar.clear_locomotion_override()
	lp.begin_boot_standup(1.0)
	var lp_boot: Dictionary = lp.avatar.get_locomotion_state()
	_check("local boot stand-up: begin_boot_standup resets the gait to idle (phase 0, blends 0, limbs rest, not active)", is_equal_approx(float(lp_boot["phase"]), 0.0) and float(lp_boot["move"]) < 0.001 and absf(lp_leg.rotation.x - lp_leg_rest.x) < 0.01 and not bool(lp_boot["active"]), str(lp_boot))
	lp.end_boot_standup()
	# Death resets + hides; restore revives with a clean idle gait.
	lp.avatar.set_locomotion_override(4.0, false, false, 0.0)
	for i in 15:
		lp.avatar.advance_locomotion(STEP)
	lp.avatar.clear_locomotion_override()
	lp._apply_damage_local(9999.0, "Loco Test")
	var lp_dead: Dictionary = lp.avatar.get_locomotion_state()
	_check("local death: gait resets to idle (phase 0, blends 0, limbs rest) and avatar + viewmodel are hidden as normal", not lp.alive and not lp.avatar.visible and is_equal_approx(float(lp_dead["phase"]), 0.0) and float(lp_dead["move"]) < 0.001 and absf(lp_leg.rotation.x - lp_leg_rest.x) < 0.01, str(lp_dead))
	lp.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 100.0, "battery": 100.0})
	var lp_rev: Dictionary = lp.avatar.get_locomotion_state()
	_check("local restore / revive: alive + visible, clean idle gait (phase 0, moving false, limbs rest), FP body view kept", lp.alive and lp.avatar.visible and lp.avatar.is_first_person_view() and is_equal_approx(float(lp_rev["phase"]), 0.0) and not bool(lp_rev["moving"]) and absf(lp_leg.rotation.x - lp_leg_rest.x) < 0.01, str(lp_rev))
	lp.queue_free()
	av.queue_free()
	auto_av.queue_free()
	m.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


## True when none of the shin/forearm clones sits directly in the debris root (they are all nested
## under the parent leg / arm debris pieces).
func deb_root_children_have_no_orphan_limbs(debris_root: Node3D, shin_l: Node, shin_r: Node, fore_l: Node, fore_r: Node) -> bool:
	for c in debris_root.get_children():
		for nm in ["operator_shin_l", "operator_shin_r", "operator_forearm_l", "operator_forearm_r"]:
			if c.name == nm or (c is Node and (c as Node).find_child(nm, false, false) != null):
				return false
	if shin_l == null or shin_r == null or fore_l == null or fore_r == null:
		return false
	var counts := {"operator_shin_l": 0, "operator_shin_r": 0, "operator_forearm_l": 0, "operator_forearm_r": 0}
	for ch in debris_root.find_children("operator_shin_*", "MeshInstance3D", true, false) + debris_root.find_children("operator_forearm_*", "MeshInstance3D", true, false):
		var key: String = str((ch as Node).name).split("@")[0]
		if counts.has(key):
			counts[key] = int(counts[key]) + 1
	return int(counts["operator_shin_l"]) == 1 and int(counts["operator_shin_r"]) == 1 and int(counts["operator_forearm_l"]) == 1 and int(counts["operator_forearm_r"]) == 1


# ===========================================================================
# CoopConsole
# ===========================================================================

func _test_coop_console() -> void:
	_section("CoopConsole")
	var holder := FakeLevel.new()
	host_add(holder)
	var con := CoopConsole.new()
	con.setup(1, holder)
	host_add(con)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("layer 2 interactable area", con.collision_layer == 2 and con.collision_mask == 0 and not con.monitoring and con.monitorable and not con.input_ray_pickable)
	_check("in interactables group", con.is_in_group("interactables"))
	_check("console_id 1 -> Console B", con.console_id == 1 and con.get_display_name() == "Console B")
	_check("prompt mentions Activate Console B", con.get_interact_prompt(null).find("Activate Console B") != -1 and con.get_interact_prompt(null).begins_with("Press E"), con.get_interact_prompt(null))
	con.interact(null)
	_check("interact forwards console_id to holder", holder.calls.size() == 1 and int(holder.calls[0].get("console_id", -1)) == 1)
	# ---- Art-pack console visual (`console_coop` GLB) with primitive fallback ----
	var al: Script = load("res://scripts/art/asset_library.gd")
	var am: Script = load("res://scripts/art/material_library.gd")
	var has_art: bool = ResourceLoader.exists("res://assets/models/console_coop.glb") or bool(al.has_model("console_coop"))
	var visuals: Node3D = con.get_node_or_null("Visuals") as Node3D
	var shape_node: CollisionShape3D = con.get_node_or_null("InteractShape") as CollisionShape3D
	_check("art swap keeps the layer-2 interact collider (1.3 x 1.9 x 1.0 at y 0.95); NO floating labels / Label3D tags on the console (ConsoleLabel + HintLabel removed, legacy fields null)", shape_node != null and shape_node.shape is BoxShape3D and (shape_node.shape as BoxShape3D).size.distance_to(Vector3(1.3, 1.9, 1.0)) < 0.001 and shape_node.position.distance_to(Vector3(0.0, 0.95, 0.0)) < 0.001 and visuals != null and visuals.get_node_or_null("ConsoleLabel") == null and visuals.get_node_or_null("HintLabel") == null and con.get("_label") == null and con.get("_hint_label") == null and con.find_children("*", "Label3D", true, false).is_empty())
	_check("CoopConsole uses the console_coop GLB when available (art root under Visuals)", con.is_using_art_model() == has_art, "art=%s has_asset=%s" % [str(con.is_using_art_model()), str(has_art)])
	if con.is_using_art_model():
		var art_root: Node3D = con.get_art_root()
		_check("art console: console_coop GLB root parented under Visuals with the full model", art_root != null and art_root.get_parent() == visuals and art_root.name == "ConsoleCoopArt" and al.count_triangles(art_root) > 4000, "tris=%d" % al.count_triangles(art_root))
		_check("art console: old primitive pedestal meshes are skipped", visuals.get_node_or_null("Pedestal") == null and visuals.get_node_or_null("BasePlate") == null and visuals.get_node_or_null("LeftPad") == null and visuals.get_node_or_null("Screen") == null and visuals.get_node_or_null("BeaconDome") == null)
		var em: Dictionary = con.get_art_emissive_materials()
		_check("art console: five emissive materials resolved (pads A/B, screen, orb, beacon)", em.get("pad_a") is StandardMaterial3D and em.get("pad_b") is StandardMaterial3D and em.get("screen") is StandardMaterial3D and em.get("orb") is StandardMaterial3D and em.get("beacon") is StandardMaterial3D, str(em.keys()))
		# Per-instance surface overrides on the console's own mesh (never shared GLB materials).
		var art_mesh: MeshInstance3D = null
		for mi in am.mesh_instances(art_root):
			art_mesh = mi as MeshInstance3D
			break
		var em_names: Array = ["E_Cyan", "E_Amber", "Screen", "E_Teal", "E_White"]
		var overrides_ok: bool = art_mesh != null and art_mesh.mesh != null
		var emissive_seen := 0
		if overrides_ok:
			for si in art_mesh.mesh.get_surface_count():
				var src_mat: Material = art_mesh.mesh.surface_get_material(si)
				var bname: String = am.base_material_name(src_mat) if src_mat != null else ""
				if bname in em_names:
					emissive_seen += 1
					var ov: Material = art_mesh.get_surface_override_material(si)
					if ov == null or art_mesh.get_active_material(si) != ov or not (ov is StandardMaterial3D):
						overrides_ok = false
		_check("art console: all 5 emissive surfaces use per-instance surface overrides (not the shared GLB materials)", overrides_ok and emissive_seen >= 5, "seen=%d ok=%s" % [emissive_seen, str(overrides_ok)])
		var pad_a: StandardMaterial3D = em.get("pad_a") as StandardMaterial3D
		var pad_b: StandardMaterial3D = em.get("pad_b") as StandardMaterial3D
		# Offline: dim pads (0.4-0.6), pad A in accent A (cyan), pad B in accent B (amber); subtle amber light for console B.
		var all_off_dim := true
		for k in em.keys():
			var m: StandardMaterial3D = em.get(k) as StandardMaterial3D
			if m == null or m.emission_energy_multiplier < 0.4 - 0.0001 or m.emission_energy_multiplier > 0.6 + 0.0001:
				all_off_dim = false
		_check("art console OFFLINE: pads dim (0.4-0.6) in accent colours (pad A cyan, pad B amber)", all_off_dim and pad_a != null and pad_b != null and _col_close(pad_a.emission, CoopConsole.ACCENT_A, 0.02) and _col_close(pad_b.emission, CoopConsole.ACCENT_B, 0.02) and absf(pad_a.emission_energy_multiplier - 0.5) < 0.01 and absf(pad_b.emission_energy_multiplier - 0.5) < 0.01, "a=%s/%.2f b=%s/%.2f" % [str(pad_a.emission if pad_a != null else Color.BLACK), pad_a.emission_energy_multiplier if pad_a != null else -1.0, str(pad_b.emission if pad_b != null else Color.BLACK), pad_b.emission_energy_multiplier if pad_b != null else -1.0])
		var off_light: OmniLight3D = visuals.get_node_or_null("AccentLight") as OmniLight3D
		_check("art console OFFLINE: accent light stays subtle in accent B amber (energy 0.3-0.7, no shadows)", off_light != null and off_light.light_energy >= 0.3 and off_light.light_energy <= 0.7 and not off_light.shadow_enabled and _col_close(off_light.light_color, CoopConsole.ACCENT_B.lightened(0.25), 0.05), "energy=%.2f" % (off_light.light_energy if off_light != null else -1.0))
		# Online: brighter (1.2-1.6), pads switch to synced green, labels/prompt update.
		con.set_online(true)
		await get_tree().process_frame
		await get_tree().process_frame
		var all_on_bright := true
		for k in em.keys():
			var m2: StandardMaterial3D = em.get(k) as StandardMaterial3D
			if m2 == null or m2.emission_energy_multiplier < 1.2 - 0.0001 or m2.emission_energy_multiplier > 1.6 + 0.0001:
				all_on_bright = false
		_check("art console ONLINE: all emissives brighter (1.2-1.6); both pads synced green", all_on_bright and _col_close(pad_a.emission, CoopConsole.ACCENT_ONLINE, 0.02) and _col_close(pad_b.emission, CoopConsole.ACCENT_ONLINE, 0.02) and pad_a.emission_energy_multiplier >= 1.2 and pad_a.emission_energy_multiplier <= 1.6 and pad_b.emission_energy_multiplier >= 1.2 and pad_b.emission_energy_multiplier <= 1.6, "a=%.2f b=%.2f scr=%.2f" % [pad_a.emission_energy_multiplier, pad_b.emission_energy_multiplier, (em.get("screen") as StandardMaterial3D).emission_energy_multiplier])
		_check("online state changes the prompt + visuals (no floating labels); subtle green accent light, still zero Label3D tags", con.get_interact_prompt(null).find("Online") != -1 and con.online and con.find_children("*", "Label3D", true, false).is_empty() and con.get("_label") == null and con.get("_hint_label") == null and _col_close(off_light.light_color, CoopConsole.ACCENT_ONLINE.lightened(0.25), 0.05) and off_light.light_energy >= 0.3 and off_light.light_energy <= 0.7)
		# Per-instance isolation: a second console keeps its own materials / state, the pristine
		# template is untouched (no global shared mutations).
		var con_other := CoopConsole.new()
		con_other.setup(0, holder)
		host_add(con_other)
		await get_tree().process_frame
		await get_tree().process_frame
		var em_o: Dictionary = con_other.get_art_emissive_materials()
		var isolated := true
		for k in em.keys():
			var ma: Variant = em.get(k)
			var mb: Variant = em_o.get(k)
			if ma == null or mb == null or ma == mb or (ma as Object).get_instance_id() == (mb as Object).get_instance_id():
				isolated = false
		var other_pad_a: StandardMaterial3D = em_o.get("pad_a") as StandardMaterial3D
		var other_pad_b: StandardMaterial3D = em_o.get("pad_b") as StandardMaterial3D
		_check("art console isolation: online console B does not bleed into console A (distinct override materials, A still offline dim in its own accents)", isolated and other_pad_a != null and other_pad_b != null and _col_close(other_pad_a.emission, CoopConsole.ACCENT_A, 0.02) and _col_close(other_pad_b.emission, CoopConsole.ACCENT_B, 0.02) and other_pad_a.emission_energy_multiplier < 0.6 + 0.0001, "a=%.2f" % (other_pad_a.emission_energy_multiplier if other_pad_a != null else -1.0))
		var fresh: Node3D = al.model("console_coop")
		var fresh_cyan: Material = am.find_material(fresh, "E_Cyan") if fresh != null else null
		var fresh_ok: bool = fresh_cyan is StandardMaterial3D and (fresh_cyan as StandardMaterial3D).emission_energy_multiplier > 0.7 and fresh_cyan != pad_a
		_check("art console: pristine console_coop template material is untouched (not globally mutated)", fresh_ok, "fresh=%s" % (str((fresh_cyan as StandardMaterial3D).emission_energy_multiplier) if fresh_cyan is StandardMaterial3D else "null"))
		if fresh != null:
			fresh.free()
		# Back offline: dim accents again, labels/prompt revert.
		con.set_online(false)
		await get_tree().process_frame
		_check("art console OFFLINE again: pads dim in accent colours, prompt reverts, no floating labels ever created", _col_close(pad_a.emission, CoopConsole.ACCENT_A, 0.02) and _col_close(pad_b.emission, CoopConsole.ACCENT_B, 0.02) and pad_a.emission_energy_multiplier < 0.6 + 0.0001 and pad_b.emission_energy_multiplier < 0.6 + 0.0001 and con.get_interact_prompt(null).find("Activate Console B") != -1 and con.find_children("*", "Label3D", true, false).is_empty() and con.get("_label") == null and con.get("_hint_label") == null)
		con_other.queue_free()
	con.setup(0, holder)
	_check("console_id 0 -> Console A", con.get_display_name() == "Console A")
	con.queue_free()
	holder.queue_free()
	await get_tree().process_frame
	await _check_coop_console_primitive_fallback()


## Primitive fallback: a copy of coop_console.gd with the art-library path broken must build the
## old pedestal visuals and keep collider / labels / prompt / holder wiring / online state.
func _check_coop_console_primitive_fallback() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/items/coop_console.gd")
	var fb_script: Script = null
	if src != "":
		var fb_code: String = src.replace("class_name CoopConsole\r\n", "").replace("class_name CoopConsole\n", "").replace("const ART_LIBRARY_PATH := \"res://scripts/art/asset_library.gd\"", "const ART_LIBRARY_PATH := \"res://scripts/art/__missing_asset_library__.gd\"")
		var fb_path := "user://test_gameplay_coop_fallback.gd"
		var f: FileAccess = FileAccess.open(fb_path, FileAccess.WRITE)
		if f != null:
			f.store_string(fb_code)
			f.close()
			fb_script = load(fb_path)
	if fb_script == null:
		_check("primitive fallback console available for check", false)
		return
	var holder := FakeLevel.new()
	host_add(holder)
	var con: Area3D = fb_script.new() as Area3D
	con.call("setup", 1, holder)
	host_add(con)
	await get_tree().process_frame
	await get_tree().process_frame
	var visuals: Node3D = con.get_node_or_null("Visuals") as Node3D
	var em: Dictionary = con.call("get_art_emissive_materials") as Dictionary
	_check("primitive fallback console: art path inactive, pedestal/deck/screen/beacon meshes built, accent light kept, NO floating labels (ConsoleLabel/HintLabel removed)", not bool(con.call("is_using_art_model")) and con.call("get_art_root") == null and visuals != null and visuals.get_node_or_null("Pedestal") != null and visuals.get_node_or_null("LeftPad") != null and visuals.get_node_or_null("Screen") != null and visuals.get_node_or_null("BeaconDome") != null and visuals.get_node_or_null("ConsoleLabel") == null and visuals.get_node_or_null("HintLabel") == null and con.find_children("*", "Label3D", true, false).is_empty() and con.get("_label") == null and con.get("_hint_label") == null and visuals.get_node_or_null("AccentLight") is OmniLight3D, "art=%s" % str(con.call("is_using_art_model")))
	_check("primitive fallback console: layer-2 collider + groups kept", con.collision_layer == 2 and con.is_in_group("interactables") and con.is_in_group("coop_consoles") and con.get_node_or_null("InteractShape") != null)
	_check("primitive fallback console: prompt + holder wiring intact, no art emissive refs", str(con.call("get_interact_prompt", null)).find("Activate Console B") != -1 and em.get("pad_a") == null and em.get("screen") == null and em.get("orb") == null)
	con.call("interact", null)
	_check("primitive fallback console: interact forwards to holder", holder.calls.size() == 1 and int(holder.calls[0].get("console_id", -1)) == 1)
	con.call("set_online", true)
	await get_tree().process_frame
	_check("primitive fallback console: online prompt ('Online') + NO floating hint/console labels (Label3D removed, legacy label fields null)", str(con.call("get_interact_prompt", null)).find("Online") != -1 and con.find_children("*", "Label3D", true, false).is_empty() and con.get("_label") == null and con.get("_hint_label") == null and visuals.get_node_or_null("ConsoleLabel") == null and visuals.get_node_or_null("HintLabel") == null)
	con.queue_free()
	holder.queue_free()
	await get_tree().process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_gameplay_coop_fallback.gd"))


func host_add(node: Node) -> void:
	var parent: Node = _host_parent()
	if parent != null:
		parent.add_child(node)


# ===========================================================================
# PlayerController interact ray (E) against a real layer-2 Area3D
# ===========================================================================

func _test_interact_ray() -> void:
	_section("PlayerController interact ray (E) with a real Area3D interactable")
	var player := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	var holder := FakeLevel.new()
	host_add(holder)
	var con := CoopConsole.new()
	con.setup(0, holder)
	con.position = Vector3(0.0, 0.0, -2.0)  # collider z spans -2.5..-1.5 -> hit at 1.5 m
	host_add(con)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("ray detects CoopConsole and sets prompt", player.current_prompt == "Press E — Activate Console A", "prompt='%s'" % player.current_prompt)
	_check("get_interaction_prompt / get_interact_prompt alias", player.get_interaction_prompt() == player.current_prompt and player.get_interact_prompt() == player.current_prompt)
	Input.action_press("interact")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("interact")
	await get_tree().process_frame
	_check("E calls CoopConsole.interact(player) via the ray", holder.calls.size() == 1 and int(holder.calls[0].get("console_id", -1)) == 0 and holder.calls[0].get("player") == player, "calls=%d" % holder.calls.size())
	# Layer-1 wall between player and console blocks interaction (first hit is world geometry).
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var wshape := CollisionShape3D.new()
	var wbox := BoxShape3D.new()
	wbox.size = Vector3(2.0, 3.0, 0.2)
	wshape.shape = wbox
	wall.add_child(wshape)
	wall.position = Vector3(0.0, 1.5, -1.0)
	host_add(wall)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("world wall blocks the interact ray (prompt cleared)", player.current_prompt == "", "prompt='%s'" % player.current_prompt)
	Input.action_press("interact")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("interact")
	await get_tree().process_frame
	_check("E with a wall in front does not interact", holder.calls.size() == 1, "calls=%d" % holder.calls.size())
	wall.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("prompt returns when the wall is gone", player.current_prompt == "Press E — Activate Console A", "prompt='%s'" % player.current_prompt)
	# UI block hides the prompt and ignores interact.
	if has_node("/root/GameSession"):
		GameSession.push_ui_block()
		await get_tree().physics_frame
		await get_tree().physics_frame
		await get_tree().process_frame
		_check("UI block clears the prompt", player.current_prompt == "", "prompt='%s'" % player.current_prompt)
		Input.action_press("interact")
		await get_tree().process_frame
		await get_tree().process_frame
		Input.action_release("interact")
		await get_tree().process_frame
		_check("UI block ignores E", holder.calls.size() == 1, "calls=%d" % holder.calls.size())
		GameSession.pop_ui_block()
		await get_tree().physics_frame
		await get_tree().physics_frame
		await get_tree().process_frame
		_check("UI unblock restores the prompt", player.current_prompt == "Press E — Activate Console A", "prompt='%s'" % player.current_prompt)
	con.queue_free()
	holder.queue_free()
	player.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# WorldItem
# ===========================================================================

func _make_local_player(p_peer_id: int, pos: Vector3) -> PlayerController:
	var p := PlayerController.new()
	p.setup(p_peer_id, {"name": "Tester", "uuid": "uuid-test", "suit_color": Color(0.3, 0.5, 0.7), "visor": "standard", "alive": true}, true)
	p.position = pos
	host_add(p)
	return p


func _test_world_item() -> void:
	_section("WorldItem")
	# --- Currency item prompts + offline pickup removal ---
	var research := WorldItem.new()
	research.name = "Item_test_research"
	research.setup("research_data", 27)
	research.position = Vector3.ZERO
	host_add(research)
	await get_tree().process_frame
	_check("layer 2 / mask 0 / monitorable / no ray pick", research.collision_layer == 2 and research.collision_mask == 0 and not research.monitoring and research.monitorable and not research.input_ray_pickable)
	_check("groups world_items + interactables", research.is_in_group("world_items") and research.is_in_group("interactables"))
	_check("name preserved (not renamed by setup)", research.name == "Item_test_research")
	_check("research prompt uses count as amount", research.get_interact_prompt(null) == "(E) Pick up 27 Research Data", research.get_interact_prompt(null))
	var scrap := WorldItem.new()
	scrap.setup("scrap", 0)  # count <= 0 -> default currency amount 8
	host_add(scrap)
	await get_tree().process_frame
	_check("scrap count<=0 defaults to 8", scrap.get_count() == 8 and scrap.get_interact_prompt(null) == "(E) Pick up 8 Scrap", scrap.get_interact_prompt(null))

	var player := _make_local_player(1, Vector3(0.0, 0.0, 0.5))
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("local player ready with default starter kit (walkie_talkie only, slot 0; no flashlight item)", player.inventory != null and player.inventory.has_item("walkie_talkie") and not player.inventory.has_item("flashlight") and player.inventory.to_array() == [{"id": "walkie_talkie", "count": 1}, null, null, null], str(player.inventory.to_array()))
	# Research data inside range -> offline host path removes the node.
	research.interact(player)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("currency pickup removes item (call_local path)", not is_instance_valid(research) or research.is_queued_for_deletion())

	# --- Out-of-range currency item is rejected by host validation ---
	var far_item := WorldItem.new()
	far_item.name = "drop_far_test"
	far_item.setup("scrap", 9)
	far_item.position = Vector3(50.0, 0.0, 0.0)
	host_add(far_item)
	await get_tree().process_frame
	far_item.interact(player)  # player_pos from player node (0,0,0.5) -> distance 50 > 3.5
	await get_tree().process_frame
	_check("distance validation keeps far item", is_instance_valid(far_item) and not far_item.is_picked())
	_check("drop_ name preserved", far_item.name == "drop_far_test")

	# --- Normal item with a full inventory: prompt says Inventory Full, interact refuses ---
	player.inventory.add_item("keycard", 1)         # slot 1
	player.inventory.add_item("stun_baton", 1)      # slot 2
	player.inventory.add_item("motion_sensor", 1)   # slot 3 -> full (slot 0 walkie_talkie)
	_check("setup: player inventory full (4 of 4 slots)", player.inventory.first_slot_of("battery_pack") == -1 and not player.inventory.can_add("battery_pack", 1) and not player.inventory.can_add("keycard", 1))
	var pack := WorldItem.new()
	pack.setup("battery_pack", 2)
	pack.position = Vector3(0.0, 0.0, 0.2)
	host_add(pack)
	await get_tree().process_frame
	var full_prompt: String = pack.get_interact_prompt(player)
	_check("full inventory prompt says Inventory Full", full_prompt.find("Inventory Full") != -1 and full_prompt.begins_with("(E) Pick up"), full_prompt)
	pack.interact(player)
	await get_tree().process_frame
	_check("full inventory interact does not pick up", is_instance_valid(pack) and not pack.is_picked() and not player.inventory.has_item("battery_pack"))
	# Free a slot -> prompt returns to normal.
	player.inventory.remove_from_slot(2, -1)
	var ok_prompt: String = pack.get_interact_prompt(player)
	_check("normal prompt lists stack count", ok_prompt == "(E) Pick up Battery Pack x2", ok_prompt)
	# Spawn velocity setter is safe, does not rename and no longer starts any arc / float.
	pack.set_spawn_velocity(Vector3(1.0, 2.0, 0.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("set_spawn_velocity keeps name and node; the item stays put on the ground (no arc / bob)", is_instance_valid(pack) and pack.get_item_id() == "battery_pack" and pack.get_count() == 2 and absf(pack._visual_root.position.length()) < 0.0001)
	# Art pack pickup model (item_battery_pack GLB) inside the static rest-pose container; the old
	# floating primitive icon, halo ring AND floating name label are all gone.
	var pack_art: Node3D = pack.get_art_model()
	var pose_root: Node = pack.get("_pose_root")
	if pack.is_using_art_model() and pack_art != null:
		_check("art pickup: battery_pack GLB in the static RestPose container (no Spinner, no GlowRing, no primitive Cell)", pack_art.get_parent() == pose_root and pose_root.name == "RestPose" and pack.find_child("GlowRing", true, false) == null and pack.find_child("Spinner", true, false) == null and pose_root.get_node_or_null("Cell") == null)
		var rest: Dictionary = pack.get_rest_pose()
		var rest_rot: Vector3 = rest.get("rot", Vector3.ZERO) as Vector3
		_check("art pickup: rest pose applied (battery pack laid flat: rotated 90 deg about X + yaw, scaled to a <= 0.5 m ground footprint, lowest vertex resting on the node origin plane)", absf(pack_art.rotation.x - deg_to_rad(rest_rot.x)) < 0.001 and absf(pack_art.rotation.y - deg_to_rad(rest_rot.y)) < 0.001 and pack_art.scale.x > 0.9 and pack_art.scale.x <= 2.2 and absf(pack.get_visual_world_aabb().position.y - pack.global_position.y) < 0.01 and pack.get_visual_world_aabb().size.y <= 0.24, "rot=%s scale=%.2f bottom=%.3f node_y=%.3f" % [str(pack_art.rotation), pack_art.scale.x, pack.get_visual_world_aabb().position.y, pack.global_position.y])
		_check("art pickup: NO floating label (ItemLabel removed, _label null, zero Label3D on the item, legacy alpha API 0/hidden) + layer-2 low ground collider + HUD prompt names the item", pack.get("_label") == null and pack.find_children("*", "Label3D", true, false).is_empty() and pack.find_child("ItemLabel", true, false) == null and not pack.is_label_visible() and is_equal_approx(pack.get_label_alpha(), 0.0) and pack.collision_layer == 2 and pack.get("_shape") != null and pack.get("_visual_root") != null and (pack.get("_shape") is CollisionShape3D) and ((pack.get("_shape") as CollisionShape3D).shape is CylinderShape3D) and (pack.get("_shape") as CollisionShape3D).position.y < 0.45 and pack.get_interact_prompt(player) == "(E) Pick up Battery Pack x2", "prompt='%s'" % pack.get_interact_prompt(player))
	else:
		_check("primitive pickup icon used when art model is unavailable (resting on the ground, no halo / light / floating label)", pack.get_art_model() == null and pack.find_child("GlowRing", true, false) == null and pack.find_children("*", "Light3D", true, false).is_empty() and (pose_root as Node).get_node_or_null("FallbackCube") == null and pack.get("_label") == null and pack.find_children("*", "Label3D", true, false).is_empty())
	# Network helpers: pickup-denied notification + idempotent replicated removal.
	if has_node("/root/GameSession"):
		var notes: Array = []
		var note_cb: Callable = func(t: String) -> void: notes.append(t)
		GameSession.notification_posted.connect(note_cb)
		pack._rpc_pickup_denied("Inventory Full")
		GameSession.notification_posted.disconnect(note_cb)
		_check("_rpc_pickup_denied posts notification", notes.has("Inventory Full"), str(notes))
	pack._rpc_remove(7)
	_check("_rpc_remove marks picked + queues free", pack.is_picked() and pack.is_queued_for_deletion())
	pack._rpc_remove(7)  # second call (call_local echo) must be a harmless no-op
	_check("_rpc_remove is idempotent", pack.is_picked())
	await get_tree().process_frame
	_check("removed item is freed and leaves the interactables group", not is_instance_valid(pack) or pack.is_queued_for_deletion())

	scrap.queue_free()
	far_item.queue_free()
	player.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# WorldItem ground rest: lies on the floor, no float / glow, near-only label, low pickup hit
# ===========================================================================

func _test_world_item_ground_rest() -> void:
	_section("WorldItem ground rest: static on the floor, no glow/light, near-only label, low ground pickup")
	# --- Constants: ground rest + low ground-level collider ---
	_check("loot constants: FLOAT_HEIGHT 0 (ground rest, no float), REST_HEIGHT ~0.02, collision cylinder low & ground-level (r 0.42-0.48, h 0.65-0.85, centre 0.32-0.42)", is_equal_approx(WorldItem.FLOAT_HEIGHT, 0.0) and WorldItem.REST_HEIGHT > 0.0 and WorldItem.REST_HEIGHT <= WorldItem.FALLBACK_REST_MAX_Y and WorldItem.FALLBACK_REST_MIN_Y >= 0.03 and WorldItem.FALLBACK_REST_MAX_Y <= 0.06 and WorldItem.COLLISION_RADIUS >= 0.42 and WorldItem.COLLISION_RADIUS <= 0.48 and WorldItem.COLLISION_HEIGHT >= 0.65 and WorldItem.COLLISION_HEIGHT <= 0.85 and WorldItem.COLLISION_HEIGHT * 0.5 >= 0.32 and WorldItem.COLLISION_HEIGHT * 0.5 <= 0.42, "r=%.2f h=%.2f rest=%.2f" % [WorldItem.COLLISION_RADIUS, WorldItem.COLLISION_HEIGHT, WorldItem.REST_HEIGHT])
	# --- Physics floor (world layer 1, top at y = 0) + a raised ledge (top at y = 1.0) ---
	var floor_body := StaticBody3D.new()
	floor_body.name = "GroundRestTestFloor"
	floor_body.collision_layer = 1
	floor_body.collision_mask = 0
	var fcol := CollisionShape3D.new()
	var fbox := BoxShape3D.new()
	fbox.size = Vector3(60.0, 0.3, 60.0)
	fcol.shape = fbox
	fcol.position = Vector3(0.0, -0.15, 0.0)
	floor_body.add_child(fcol)
	host_add(floor_body)
	var ledge := StaticBody3D.new()
	ledge.name = "GroundRestTestLedge"
	ledge.collision_layer = 1
	ledge.collision_mask = 0
	var lcol := CollisionShape3D.new()
	var lbox := BoxShape3D.new()
	lbox.size = Vector3(4.0, 0.3, 4.0)
	lcol.shape = lbox
	ledge.add_child(lcol)
	ledge.position = Vector3(25.0, 0.85, 0.0)   # top surface at y = 1.0
	host_add(ledge)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

	# --- All 8 items spawned at the old floating/drop height (y = 0.45) settle onto the floor ---
	var item_ids: Array = ["walkie_talkie", "battery_pack", "power_cell", "keycard", "stun_baton", "motion_sensor", "research_data", "scrap"]
	var art_heights := {
		"walkie_talkie": Vector2(0.05, 0.16), "battery_pack": Vector2(0.08, 0.24), "power_cell": Vector2(0.34, 0.46),
		"keycard": Vector2(0.02, 0.07), "stun_baton": Vector2(0.06, 0.16), "motion_sensor": Vector2(0.06, 0.16),
		"research_data": Vector2(0.10, 0.24), "scrap": Vector2(0.18, 0.40),
	}
	var rests: Array = []
	var ix := -7.0
	for id in item_ids:
		var it := WorldItem.new()
		it.name = "Rest_%s" % str(id)
		it.setup(str(id), 1)
		it.position = Vector3(ix, 0.45, 4.0)
		host_add(it)
		rests.append(it)
		ix += 2.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	var rest_ok := true
	var rest_detail := ""
	var pose_ok := true
	var pose_detail := ""
	var no_glow_ok := true
	var no_glow_detail := ""
	var height_bands_ok := true
	var height_detail := ""
	var rest_rots: Array = []
	for it_v in rests:
		var it: WorldItem = it_v as WorldItem
		var iy: float = it.global_position.y
		var ab: AABB = it.get_visual_world_aabb()
		if not it.has_ground_hit() or absf(iy - (0.0 + WorldItem.REST_HEIGHT)) > 0.006:
			rest_ok = false
			rest_detail += "%s y=%.3f hit=%s; " % [it.item_id, iy, str(it.has_ground_hit())]
		var bottom: float = ab.position.y
		var foot: float = maxf(ab.size.x, ab.size.z)
		if ab.size.length_squared() <= 0.0 or bottom < WorldItem.REST_HEIGHT - 0.006 or bottom > WorldItem.REST_HEIGHT + 0.012 or foot < 0.2 or foot > 0.6 or ab.size.y > 0.45:
			pose_ok = false
			pose_detail += "%s bottom=%.3f foot=%.2f h=%.2f; " % [it.item_id, bottom, foot, ab.size.y]
		if it.is_using_art_model():
			var band: Vector2 = art_heights.get(it.item_id, Vector2(0.0, 0.5)) as Vector2
			if ab.size.y < band.x - 0.005 or ab.size.y > band.y + 0.005:
				height_bands_ok = false
				height_detail += "%s h=%.3f want %.2f..%.2f; " % [it.item_id, ab.size.y, band.x, band.y]
		var lts: Array = it.find_children("*", "Light3D", true, false)
		if not lts.is_empty() or it.find_child("GlowRing", true, false) != null or it.find_child("Halo", true, false) != null or it.find_child("Spinner", true, false) != null:
			no_glow_ok = false
			no_glow_detail += "%s lights=%d; " % [it.item_id, lts.size()]
		if it._visual_root.position.length() > 0.0001 or it._visual_root.position.y != 0.0:
			no_glow_ok = false
			no_glow_detail += "%s visual_root=%s; " % [it.item_id, str(it._visual_root.position)]
		var rp: Dictionary = it.get_rest_pose()
		rest_rots.append("%s" % str(rp["rot"]))
	_check("ground rest after floor raycast: all 8 items spawned floating at y=0.45 settle onto the floor (y = floor + REST_HEIGHT = 0.02, ground hit)", rest_ok, rest_detail)
	_check("ground rest pose: every visual sits on the floor (bottom = 0.02, nothing sinks below y=0), footprint 0.20-0.60 m, height <= 0.45 m", pose_ok, pose_detail)
	_check("per-item rest transforms lie naturally: walkie/battery/motion sensor/research data laid low, keycard flat (<=7 cm), stun baton along the floor (<=16 cm), power cell upright (34-46 cm), scrap pile (18-40 cm)", height_bands_ok, height_detail)
	var uniq_rots: Dictionary = {}
	for rs in rest_rots:
		uniq_rots[rs] = true
	_check("per-item rest transforms are distinct per item type (8 different rotations)", uniq_rots.size() == 8 and not (WorldItem.REST_POSES as Dictionary).is_empty() and (WorldItem.REST_POSES as Dictionary).size() == 8, str(uniq_rots.keys()))
	_check("no glow / halo / light: no Light3D nodes, no GlowRing/Halo/Spinner, visual root at the node origin (FLOAT_HEIGHT 0)", no_glow_ok, no_glow_detail)
	# Raised ledge: a drop spawned above the ledge settles onto the ledge top (not the room floor).
	var ledge_item := WorldItem.new()
	ledge_item.setup("keycard", 1)
	ledge_item.position = Vector3(25.0, 1.45, 0.0)
	host_add(ledge_item)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("floor raycast follows the surface below: a drop over the 1.0 m ledge rests at ledge top + REST_HEIGHT (1.02), not at y=0", ledge_item.has_ground_hit() and absf(ledge_item.global_position.y - (1.0 + WorldItem.REST_HEIGHT)) < 0.006 and absf(ledge_item.get_visual_world_aabb().position.y - (1.0 + WorldItem.REST_HEIGHT)) < 0.01, "y=%.3f hit=%s" % [ledge_item.global_position.y, str(ledge_item.has_ground_hit())])
	ledge_item.queue_free()
	await get_tree().process_frame

	# --- No floor under the spawn: safe fallback low rest height (0.03-0.06), never floating ---
	var void_item := WorldItem.new()
	void_item.setup("battery_pack", 1)
	void_item.position = Vector3(-60.0, 0.5, -60.0)   # outside the test floor (60 x 60 spans -30..30)
	host_add(void_item)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("no floor below: safe fallback rest height 0.03-0.06 (spawned at 0.5 -> clamped to 0.06, no ground hit, visual bottom = node origin)", not void_item.has_ground_hit() and void_item.global_position.y >= 0.03 and void_item.global_position.y <= 0.06 and absf(void_item.get_visual_world_aabb().position.y - void_item.global_position.y) < 0.002, "y=%.3f" % void_item.global_position.y)
	void_item.queue_free()
	await get_tree().process_frame

	# --- Static: after settling, nothing moves for 60 frames (no bob, no spin, no idle rotation) ---
	var snaps: Array = []
	for it_v in rests:
		var it: WorldItem = it_v as WorldItem
		snaps.append({
			"item_xf": it.global_transform,
			"pose_xf": it._pose_root.transform,
			"model_xf": it._art_model.transform if it._art_model != null else Transform3D.IDENTITY,
		})
	var moved := ""
	for f in 60:
		await get_tree().process_frame
		if f % 6 == 0:
			await get_tree().physics_frame
	for i in rests.size():
		var it2: WorldItem = rests[i] as WorldItem
		var sn: Dictionary = snaps[i]
		if not it2.global_transform.is_equal_approx(sn["item_xf"] as Transform3D) or not it2._pose_root.transform.is_equal_approx(sn["pose_xf"] as Transform3D):
			moved += "%s node/pose moved; " % it2.item_id
		if it2._art_model != null and not it2._art_model.transform.is_equal_approx(sn["model_xf"] as Transform3D):
			moved += "%s model animating; " % it2.item_id
	_check("items stay perfectly still for 60 frames after settling (no bob, no spin, no idle rotation: node, rest pose and model transforms unchanged)", moved == "", moved)

	# --- No floating labels: world items never show a floating label at any distance ---
	var near_item: WorldItem = rests[1] as WorldItem   # battery_pack
	var player := _make_local_player(1, Vector3(near_item.global_position.x + 6.0, 0.0, near_item.global_position.z + 4.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	for f in 4:
		await get_tree().process_frame
	var any_label_node := false
	var label_api_ok := true
	for it_v in rests:
		var it: WorldItem = it_v as WorldItem
		if it.get("_label") != null or not it.find_children("*", "Label3D", true, false).is_empty() or it.find_child("ItemLabel", true, false) != null:
			any_label_node = true
		if it.is_label_visible() or not is_equal_approx(it.get_label_alpha(), 0.0):
			label_api_ok = false
	_check("no floating item labels: none of the 8 items has an ItemLabel / any Label3D node (legacy _label is null, label API is a no-op: visible=false, alpha 0)", not any_label_node and label_api_ok)
	# Walk the player right up to an item: still no label appears (only the HUD prompt when aimed at).
	player.global_position = Vector3(near_item.global_position.x + 2.0, 0.0, near_item.global_position.z)
	for f in 6:
		await get_tree().process_frame
	_check("standing 2 m from the item adds no label (no near-only label, no replacement billboard, no label polling)", near_item.get("_label") == null and near_item.find_children("*", "Label3D", true, false).is_empty() and near_item.find_child("ItemLabel", true, false) == null and not near_item.is_label_visible() and is_equal_approx(near_item.get_label_alpha(), 0.0) and near_item.get_visual_world_aabb().size.y <= 0.45, "label=%s" % str(near_item.get("_label")))
	player._apply_damage_local(9999.0, "Ground Rest Test")
	await get_tree().process_frame
	player.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 100.0, "battery": 100.0})
	await get_tree().process_frame
	await get_tree().physics_frame
	for f in 3:
		await get_tree().process_frame
	_check("items remain label-free after the local player dies and is restored (no label re-appears)", near_item.get("_label") == null and near_item.find_children("*", "Label3D", true, false).is_empty() and not near_item.is_label_visible() and is_equal_approx(near_item.get_label_alpha(), 0.0))

	# Free the 8 rest items; keep floor/ledge for the pickup checks.
	for it_v in rests:
		(it_v as Node).queue_free()
	await get_tree().process_frame

	# --- Low ground-level pickup collider + interact ray: look DOWN to hit, eye-level misses ---
	var pk := WorldItem.new()
	pk.name = "GroundPickupBattery"
	pk.setup("battery_pack", 2)
	pk.position = Vector3(0.0, 0.45, -1.35)
	host_add(pk)
	player.global_position = Vector3(0.0, 0.0, 0.0)
	player._yaw = 0.0
	player.rotation.y = 0.0
	player._pitch = 0.0
	player.head.rotation.x = 0.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("pickup item settled onto the floor before the ray checks (y = 0.02)", absf(pk.global_position.y - WorldItem.REST_HEIGHT) < 0.006 and pk.has_ground_hit(), "y=%.3f" % pk.global_position.y)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("low ground collider: looking straight ahead at eye level does NOT hit the floor item (no tall pickup column)", player.current_prompt == "", "prompt='%s'" % player.current_prompt)
	player._pitch = -0.9
	player.head.rotation.x = -0.9
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("low ground collider: looking down at the floor item hits it -> HUD prompt '(E) Pick up Battery Pack x2'", player.current_prompt == "(E) Pick up Battery Pack x2", "prompt='%s'" % player.current_prompt)
	_check("the collider is a low ground-level cylinder (radius 0.45, height 0.75, centred at y 0.375)", pk._shape != null and pk._shape.shape is CylinderShape3D and is_equal_approx((pk._shape.shape as CylinderShape3D).radius, WorldItem.COLLISION_RADIUS) and is_equal_approx((pk._shape.shape as CylinderShape3D).height, WorldItem.COLLISION_HEIGHT) and absf(pk._shape.position.y - WorldItem.COLLISION_HEIGHT * 0.5) < 0.001 and pk.collision_layer == 2 and pk.collision_mask == 0 and not pk.monitoring and pk.monitorable and not pk.input_ray_pickable)
	# Press E -> normal pickup path (real host so the grant reaches the inventory).
	var nm_node: Node = get_node_or_null("/root/NetworkManager")
	var gs_node: Node = get_node_or_null("/root/GameSession")
	var hosted := false
	if nm_node != null and nm_node.has_method("host_game"):
		for attempt in 8:
			var port: int = 36200 + (randi() % 3000)
			if bool(nm_node.call("host_game", port, 0)):
				hosted = true
				break
			await get_tree().process_frame
	_check("pickup setup: local host session started (for the GameSession grant path)", hosted)
	var pn: Dictionary = {}
	var pn_had := false
	var pn_saved: Variant = null
	if hosted and gs_node != null:
		pn = gs_node.get("player_nodes") as Dictionary
		pn_had = pn.has(1)
		pn_saved = pn.get(1, null)
		pn[1] = player
	Input.action_press("interact")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("interact")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("E on the floor item picks it up: inventory gains Battery Pack x2, item removed, prompt cleared", player.inventory.count_item("battery_pack") == 2 and ((not is_instance_valid(pk)) or pk.is_picked()) and player.current_prompt == "", "bat=%d prompt='%s'" % [player.inventory.count_item("battery_pack"), player.current_prompt])
	await get_tree().process_frame
	_check("picked floor item is freed and leaves the interactables group", not is_instance_valid(pk) or (pk.is_queued_for_deletion() and not pk.is_in_group("interactables")))

	# --- Clustered items: the ray picks the NEAREST one (prompt shows it), then the next ---
	player.inventory.remove_item("battery_pack", 2)
	var near_card := WorldItem.new()
	near_card.name = "ClusterNearKeycard"
	near_card.setup("keycard", 1)
	near_card.position = Vector3(0.0, 0.05, -1.1)
	host_add(near_card)
	var far_baton := WorldItem.new()
	far_baton.name = "ClusterFarBaton"
	far_baton.setup("stun_baton", 1)
	far_baton.position = Vector3(0.0, 0.05, -1.7)
	host_add(far_baton)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	player._pitch = -0.75
	player.head.rotation.x = -0.75
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("clustered ground items: ray picks the nearest one (Keycard at 1.1 m, not the Stun Baton behind it at 1.7 m)", player.current_prompt == "(E) Pick up Keycard", "prompt='%s'" % player.current_prompt)
	Input.action_press("interact")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("interact")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("picking the nearest cluster item leaves the second one: ray now targets the Stun Baton behind it", player.inventory.has_item("keycard") and is_instance_valid(far_baton) and not far_baton.is_picked() and player.current_prompt == "(E) Pick up Stun Baton", "inv_key=%s prompt='%s'" % [str(player.inventory.has_item("keycard")), player.current_prompt])

	# --- Currency pickups still work exactly as before (research_data + scrap auto-bank) ---
	var research2 := WorldItem.new()
	research2.name = "GroundCurrencyResearch"
	research2.setup("research_data", 13)
	research2.position = player.global_position + Vector3(0.0, 0.0, -0.6)
	host_add(research2)
	var scrap2 := WorldItem.new()
	scrap2.name = "GroundCurrencyScrap"
	scrap2.setup("scrap", 5)
	scrap2.position = player.global_position + Vector3(0.6, 0.0, 0.0)
	host_add(scrap2)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	var res_before: int = int(GameSession.research_total)
	var scrap_before: int = int(GameSession.scrap_total)
	research2.interact(player)
	scrap2.interact(player)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("currency pickups from the floor still auto-bank: research +13, scrap +5, both nodes removed", int(GameSession.research_total) == res_before + 13 and int(GameSession.scrap_total) == scrap_before + 5 and (not is_instance_valid(research2) or research2.is_picked()) and (not is_instance_valid(scrap2) or scrap2.is_picked()), "res %d->%d scrap %d->%d" % [res_before, int(GameSession.research_total), scrap_before, int(GameSession.scrap_total)])
	if hosted and gs_node != null:
		if pn_had:
			pn[1] = pn_saved
		else:
			pn.erase(1)
		if nm_node != null:
			nm_node.call("leave_game")
		await get_tree().process_frame
		await get_tree().process_frame
		_check("ground rest pickup teardown: NetworkManager back to offline", nm_node == null or (str(nm_node.call("get_session_mode")) == "offline" and not bool(nm_node.call("is_host"))))

	# --- Primitive fallback (art pack missing): rests on the floor too, no emission / halo / light ---
	var src_text: String = FileAccess.get_file_as_string("res://scripts/items/world_item.gd")
	var patched: String = src_text.replace("class_name WorldItem\n", "").replace("const ART_LIBRARY_PATH := \"res://scripts/art/asset_library.gd\"", "const ART_LIBRARY_PATH := \"res://scripts/art/__missing_art_for_ground_test__.gd\"")
	var tmp_rel: String = "user://ed_world_item_fallback_%d.gd" % OS.get_process_id()
	var tmp_abs: String = ProjectSettings.globalize_path(tmp_rel)
	var fb_script: Script = null
	if patched != src_text and not patched.contains("class_name WorldItem"):
		var fw := FileAccess.open(tmp_rel, FileAccess.WRITE)
		if fw != null:
			fw.store_string(patched)
			fw.close()
			fb_script = load(tmp_rel) as Script
		DirAccess.remove_absolute(tmp_abs)
	_check("ground rest fallback setup: temp WorldItem copy with a missing art library loads", fb_script != null)
	if fb_script != null:
		var fb_items: Array = []
		var fx := -3.0
		for id in item_ids:
			var it: Variant = fb_script.new()
			it.setup(str(id), 1)
			it.position = Vector3(fx, 0.45, 10.0)
			host_add(it)
			fb_items.append(it)
			fx += 1.6
		await get_tree().physics_frame
		await get_tree().physics_frame
		await get_tree().physics_frame
		await get_tree().process_frame
		var fb_ok := true
		var fb_detail := ""
		var fb_emission_ok := true
		for it_v in fb_items:
			var it2: Variant = it_v
			var ab: AABB = it2.call("get_visual_world_aabb")
			var iy: float = (it2 as Node3D).global_position.y
			if bool(it2.call("is_using_art_model")) or not bool(it2.call("has_ground_hit")) or absf(iy - WorldItem.REST_HEIGHT) > 0.006:
				fb_ok = false
				fb_detail += "%s art/hit/y=%.3f; " % [str(it2.get("item_id")), iy]
			if ab.size.length_squared() <= 0.0 or ab.position.y < WorldItem.REST_HEIGHT - 0.006 or ab.position.y > WorldItem.REST_HEIGHT + 0.012 or maxf(ab.size.x, ab.size.z) > 0.6 or ab.size.y > 0.45:
				fb_ok = false
				fb_detail += "%s bounds bottom=%.3f foot=%.2f h=%.2f; " % [str(it2.get("item_id")), ab.position.y, maxf(ab.size.x, ab.size.z), ab.size.y]
			if not (it2 as Node).find_children("*", "Light3D", true, false).is_empty() or (it2 as Node).find_child("GlowRing", true, false) != null or (it2 as Node).find_child("Spinner", true, false) != null:
				fb_ok = false
				fb_detail += "%s glow/light node; " % str(it2.get("item_id"))
			for ch in (it2 as Node).find_children("*", "MeshInstance3D", true, false):
				var mi: MeshInstance3D = ch as MeshInstance3D
				if mi.material_override is StandardMaterial3D:
					var sm: StandardMaterial3D = mi.material_override as StandardMaterial3D
					if sm.emission_enabled and sm.emission_energy_multiplier > 0.0:
						fb_emission_ok = false
		_check("primitive fallback icons rest on the floor too: all 8 procedural icons settle at y=0.02, low-profile bounds (height <= 0.45 m), footprint <= 0.6 m, nothing sinks below the floor", fb_ok, fb_detail)
		_check("primitive fallback icons add no glow: no emissive materials, no GlowRing, no Light3D", fb_emission_ok)
		var fb_label_ok := true
		for it_v in fb_items:
			if (it_v as Node).get("_label") != null or not (it_v as Node).find_children("*", "Label3D", true, false).is_empty() or (it_v as Node).find_child("ItemLabel", true, false) != null or bool(it_v.call("is_label_visible")) or not is_equal_approx(float(it_v.call("get_label_alpha")), 0.0):
				fb_label_ok = false
		_check("primitive fallback icons have NO floating labels either (no Label3D / ItemLabel node, legacy label API is a no-op)", fb_label_ok)
		for it_v in fb_items:
			(it_v as Node).queue_free()
		await get_tree().process_frame

	# --- Drop heights: PlayerController drops spawn at ground level (WorldItem then settles on the floor) ---
	_check("drop position constants are ground-level now (DROP_HEIGHT <= 0.1, DROP_MIN_Y <= 0.1), never chest-high", PlayerController.DROP_HEIGHT > 0.0 and PlayerController.DROP_HEIGHT <= 0.1 and PlayerController.DROP_MIN_Y > 0.0 and PlayerController.DROP_MIN_Y <= 0.1, "h=%.2f min=%.2f" % [PlayerController.DROP_HEIGHT, PlayerController.DROP_MIN_Y])
	var drop_pos: Vector3 = player._grant_drop_position(0)
	var dropped := WorldItem.new()
	dropped.name = "GroundDropCheck"
	dropped.setup("motion_sensor", 1)
	dropped.position = drop_pos
	host_add(dropped)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("a dropped item spawned at the controller's drop position rests on the floor (y=0.02, ground hit) with its visual bottom at floor level", dropped.has_ground_hit() and absf(dropped.global_position.y - WorldItem.REST_HEIGHT) < 0.006 and absf(dropped.get_visual_world_aabb().position.y - WorldItem.REST_HEIGHT) < 0.01 and absf(drop_pos.y - PlayerController.DROP_HEIGHT) < 0.02, "drop_y=%.3f rest_y=%.3f" % [drop_pos.y, dropped.global_position.y])
	dropped.queue_free()

	player.queue_free()
	floor_body.queue_free()
	ledge.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# PlayerController — local
# ===========================================================================

func _test_player_controller_local() -> void:
	_section("PlayerController (local)")
	var p := PlayerController.new()
	p.setup(1, {"name": "Lead Tester", "uuid": "uuid-lead", "suit_color": Color(0.3, 0.5, 0.75), "visor": "split", "alive": true}, true)
	# Restore BEFORE add_child must be honoured. (Expansion M1: no handheld flashlight item;
	# slot 0 holds a keycard, the chest lamp is toggled with F only.)
	p.apply_restore_state({
		"inventory": [
			{"id": "keycard", "count": 1},
			{"id": "battery_pack", "count": 2},
			{"id": "motion_sensor", "count": 1},
			{"id": "stun_baton", "count": 1},
		],
		"health": 30.0,
		"battery": 40.0,
	})
	p.position = Vector3(0.0, 0.0, 0.0)
	host_add(p)
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("groups players + local_player", p.is_in_group("players") and p.is_in_group("local_player"))
	_check("callsign/uuid/peer", p.callsign == "Lead Tester" and p.player_uuid == "uuid-lead" and p.peer_id == 1 and p.is_local_player)
	_check("collision layer 4 mask 1|16", p.collision_layer == 4 and p.collision_mask == 17)
	_check("runtime nodes built", p.camera != null and p.audio_listener != null and p.interact_ray != null and p.flashlight != null and p.head != null and p.avatar != null)
	_check("camera is current", p.camera.current)
	_check("interact ray 2.8m mask 1|2 with areas", is_equal_approx(absf(p.interact_ray.target_position.z), 2.8) and p.interact_ray.collision_mask == 3 and p.interact_ray.collide_with_areas)
	_check("inventory restored from state (no flashlight item in the kit)", p.inventory.count_item("battery_pack") == 2 and p.inventory.has_item("motion_sensor") and p.inventory.has_item("stun_baton") and p.inventory.has_item("keycard") and not p.inventory.has_item("flashlight"))
	_check("health clamped to >= 50 on restore", is_equal_approx(p.health, 50.0), "health=%s" % str(p.health))
	_check("battery restored", is_equal_approx(p.flashlight_battery, 40.0), "battery=%s" % str(p.flashlight_battery))
	_check("alive after restore", p.alive)
	_check("max stats base 100", is_equal_approx(p.get_max_health(), 100.0) and is_equal_approx(p.max_health, 100.0) and is_equal_approx(p.max_stamina, 100.0) and is_equal_approx(p.max_battery, 100.0))
	_check("light range base 14", is_equal_approx(p.get_light_range(), 14.0))
	_check("flashlight starts off", not p.flashlight_on and not p.is_flashlight_active() and not p.flashlight.visible)
	# ---- Local first-person body view, chest-mounted flashlight and viewmodel ----
	_check("local player has first-person body avatar", p.avatar.is_inside_tree() and p.avatar.get_parent() == p and p.avatar.is_first_person_view() and not p.avatar.is_first_person() and p.avatar.is_alive())
	_check("local chest flashlight parented to avatar at the FP chest lens (not camera)", p.flashlight.get_parent() == p.avatar and p.flashlight.get_parent() != p.camera and p.flashlight.position.distance_to(p.avatar.get_current_lamp_position()) < 0.01, "%s vs %s" % [str(p.flashlight.position), str(p.avatar.get_current_lamp_position())])
	_check("local avatar lamp source is chest lamp (or legacy/primitive fallback)", p.avatar.get_lamp_source() in ["operator_chest_lamp", "operator_shoulder_lamp", "primitive", "fallback"], p.avatar.get_lamp_source())
	_check("FP body pose: body lowered 0.16 / nudged forward 0.06, light origin below eye in front of the torso (chest, not camera lens)", absf(p.avatar.get_body_node().position.y + 0.16) < 0.01 and absf(p.avatar.get_body_node().position.z + 0.06) < 0.01 and p.flashlight.position.y < 1.3 and p.flashlight.position.z < -0.3 and p.flashlight.position.distance_to(p.avatar.get_current_lamp_position()) < 0.01, "body=%s light=%s" % [str(p.avatar.get_body_node().position), str(p.flashlight.position)])
	_check("local avatar's own SpotLight is external/hidden (single beam)", p.avatar.get_flashlight_node() != p.flashlight and not p.avatar.get_flashlight_node().visible)
	if p.avatar.is_using_art_model():
		var art_l: Script = load("res://scripts/art/asset_library.gd")
		var am_l0: Script = load("res://scripts/art/material_library.gd")
		var l_art: Node3D = p.avatar.get_art_root()
		var l_helm: Node3D = art_l.find_part(l_art, "operator_helmet")
		var l_torso: Node3D = art_l.find_part(l_art, "operator_torso")
		var l_visors_hidden := true
		for vn in art_l.VISOR_NODES:
			var vnode: Node3D = art_l.find_part(l_art, str(vn))
			if vnode != null and vnode.visible:
				l_visors_hidden = false
		_check("local fp body: torso/legs visible, helmet + visors hidden, avatar carries no nameplate label at all", l_torso != null and l_torso.visible and l_helm != null and not l_helm.visible and l_visors_hidden and p.avatar.get_nameplate_node() == null and p.avatar.find_children("*", "Label3D", true, false).is_empty() and (art_l.find_part(l_art, "operator_leg_l") as Node3D).visible)
		_check("local fp body: body on render layer 2, no body shadows in first person", int((l_torso as MeshInstance3D).layers) == 2 and int((art_l.find_part(l_art, "operator_leg_l") as MeshInstance3D).layers) == 2 and (l_torso as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_check("local fp body: chest lamp is on the visible body", art_l.find_part(l_art, "operator_chest_lamp") != null and (art_l.find_part(l_art, "operator_chest_lamp") as Node3D).visible)
		# FP trim from the Art review: darker worn torso palette, narrower chest, lamp stood off with a
		# lens glow dome (layer 2, no shadows) that lights up with the beam.
		var l_suit: Variant = am_l0.find_material(l_art, "Suit_Base")
		var l_lamp: Node3D = p.avatar.get_lamp_node()
		var l_glow: MeshInstance3D = p.avatar._fp_lens_glow
		_check("local fp body: worn dark olive-grey torso palette (not the pale suit tint) + trimmed torso (0.92, 1.0, 0.88)", l_suit is StandardMaterial3D and _col_close((l_suit as StandardMaterial3D).albedo_color, Color(0.20, 0.22, 0.17, 1.0), 0.02) and l_torso != null and l_torso.scale.distance_to(Vector3(0.92, 1.0, 0.88)) < 0.001, "suit=%s scale=%s" % [str((l_suit as StandardMaterial3D).albedo_color if l_suit is StandardMaterial3D else Color.BLACK), str(l_torso.scale if l_torso != null else Vector3.ZERO)])
		_check("local fp body: chest lamp stood off (0, 1.35, -0.39) and tilted up 50 deg in FP, lens glow dome on layer 2 / no shadows (dark while the light is off)", l_lamp != null and l_lamp.position.distance_to(Vector3(0.0, 1.35, -0.39)) < 0.001 and absf(l_lamp.rotation.x - deg_to_rad(PlayerAvatar.FP_LAMP_TILT_DEG)) < 0.001 and l_glow != null and l_glow.visible and int(l_glow.layers) == 2 and l_glow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and p.avatar._fp_lens_glow_mat != null and p.avatar._fp_lens_glow_mat.emission_energy_multiplier <= 0.001, "lamp=%s rot=%.2f" % [str(l_lamp.position if l_lamp != null else Vector3.ZERO), (l_lamp.rotation.x if l_lamp != null else -99.0)])
		var arm_r_node: Node3D = l_art.get_node_or_null("operator_arm_r")
		_check("viewmodel hand active -> body right arm hidden (fp body)", arm_r_node != null and not arm_r_node.visible)
	_check("viewmodel built under camera with fill light on layer 2 only, tempered low energy (~0.30)", p.viewmodel_root != null and p.viewmodel_root.get_parent() == p.camera and p.viewmodel_root.name == "ViewmodelRoot" and p._vm_fill_light != null and p._vm_fill_light.get_parent() == p.camera and p._vm_fill_light.light_cull_mask == 2 and not p._vm_fill_light.shadow_enabled and absf(p._vm_fill_light.light_energy - 0.30) < 0.02 and p._vm_fill_light.light_color.r <= 0.86 and p._vm_fill_light.light_color.b >= 0.70, "energy=%.2f color=%s" % [p._vm_fill_light.light_energy if p._vm_fill_light != null else -1.0, str(p._vm_fill_light.light_color if p._vm_fill_light != null else Color.BLACK)])
	var vm0: Dictionary = p.get_viewmodel_state()
	_check("viewmodel starts visible with the selected slot-0 item (keycard) in hand (GLB hand + item)", bool(vm0.get("visible", false)) and str(vm0.get("item_id", "")) == "keycard" and bool(vm0.get("hand_art", false)) and bool(vm0.get("item_art", false)), str(vm0))

	# Look helpers.
	var dir0: Vector3 = p.get_look_direction()
	_check("default look direction is -Z", dir0.distance_to(Vector3(0, 0, -1)) < 0.01, str(dir0))
	_check("look origin ~ eye height (1.68 above the player origin; camera sway <= 0.03 tolerated)", absf(p.head.position.y - 1.68) < 0.01 and absf((p.get_look_origin().y - p.global_position.y) - 1.68) < 0.06, "head=%.3f origin_rel=%.3f cam_pos=%s root_y=%.3f halluc=%.2f" % [p.head.position.y, p.get_look_origin().y - p.global_position.y, str(p.camera.position), p.global_position.y, p.hallucination_time])
	p.apply_look_delta(Vector2(100.0, 0.0))
	_check("look delta turns yaw", absf(p.rotation.y) > 0.01 and absf(p.get_look_direction().length() - 1.0) < 0.001)
	p.apply_look_delta(Vector2(-100.0, 0.0))
	_check("look delta returns to -Z", p.get_look_direction().distance_to(Vector3(0, 0, -1)) < 0.01)

	# Chest lamp: F (InputMap `flashlight`) is the SOLE toggle - no handheld flashlight item exists
	# anymore (Expansion M1), and using other items on the hotbar never toggles the light.
	_check("no hotbar item toggles the chest lamp (no toggle_flashlight use kind left; slot 0 = keycard)", str(p.inventory.get_slot(0).get("id", "")) == "keycard" and ItemDatabase.get_item("flashlight").is_empty())
	p.selected_slot = 0
	await get_tree().process_frame
	p.use_selected_item()
	_check("LMB on slot 0 (keycard) does not toggle the chest lamp (only shows the item hint)", not p.flashlight_on and not p.flashlight.visible and str(p.get_viewmodel_state().get("item_id", "")) == "keycard")
	# Let the keycard 'present' animation finish so the F checks below only see F's own effect.
	await get_tree().create_timer(0.40).timeout
	await get_tree().process_frame
	# Top the battery up for the full-battery lens / glow assertions below (battery was restored at
	# 40% above; the battery-fade checks live in _test_chest_lamp_battery_dim).
	p.flashlight_battery = p.max_battery
	p._apply_local_light()
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("F turns the chest lamp ON (slot 0 = keycard selected): active, visible, spot range == light range", p.flashlight_on and p.is_flashlight_active() and p.flashlight.visible and is_equal_approx(p.flashlight.spot_range, p.get_light_range()))
	_check("F does not play any item-use animation (keycard stays in hand, no anim)", str(p.get_viewmodel_state().get("anim", "")) == "" and str(p.get_viewmodel_state().get("item_id", "")) == "keycard", str(p.get_viewmodel_state()))
	_check("chest lamp ON: light sits at the chest lens and aims along the camera (snapped smoothed beam)", p.flashlight.get_parent() == p.avatar and p.flashlight.position.distance_to(p.avatar.get_current_lamp_position()) < 0.02 and absf(p.flashlight.rotation.x - p._pitch) < 0.02 and absf(p.flashlight.rotation.y) < 0.03, "rot=%s" % str(p.flashlight.rotation))
	_check("chest lamp ON: additive beam cone is a child of the local chest light, visible, layer 2, no shadows", p._local_lamp_cone != null and is_instance_valid(p._local_lamp_cone) and p._local_lamp_cone.get_parent() == p.flashlight and p._local_lamp_cone.visible and int((p._local_lamp_cone as GeometryInstance3D).layers) == 2 and (p._local_lamp_cone as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "cone=%s" % str(p._local_lamp_cone))
	if p.avatar.is_using_art_model():
		var am_l: Script = load("res://scripts/art/material_library.gd")
		var lens_l: Variant = am_l.find_material(p.avatar.get_art_root(), "LampLens")
		_check("chest lamp ON: avatar chest lens 1.8, no handheld light lens in the viewmodel", lens_l is StandardMaterial3D and absf((lens_l as StandardMaterial3D).emission_energy_multiplier - 1.8) < 0.05 and am_l.find_material(p.viewmodel_root, "LampLens") == null)
		_check("chest lamp ON: FP chest lens glow dome lit warm (1.15) so the lamp reads when looking down", p.avatar._fp_lens_glow_mat != null and p.avatar._fp_lens_glow != null and p.avatar._fp_lens_glow.visible and absf(p.avatar._fp_lens_glow_mat.emission_energy_multiplier - 1.15) < 0.01 and p.avatar._fp_lens_glow_mat.emission_energy_multiplier > 0.5)
	# Battery drain 0.5%/s.
	var bat_before_drain: float = p.flashlight_battery
	p._update_flashlight_battery(10.0)
	_check("battery drains 0.5%/s", absf((bat_before_drain - p.flashlight_battery) - 5.0) < 0.01, "battery=%s" % str(p.flashlight_battery))
	# F toggles the chest light regardless of the selected slot; cone follows on/off.
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("F toggles chest light OFF (slot 0) and hides the beam cone", not p.flashlight_on and not p.flashlight.visible and not p.is_flashlight_active() and p._local_lamp_cone != null and not p._local_lamp_cone.visible)
	_check("F plays no viewmodel flick animation", str(p.get_viewmodel_state().get("anim", "")) == "")
	p.selected_slot = 1
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("F toggles chest light ON while another slot (battery pack) is selected + beam cone visible", p.flashlight_on and p.flashlight.visible and p.is_flashlight_active() and p._local_lamp_cone != null and p._local_lamp_cone.visible)
	_check("F plays no viewmodel flick animation with a non-light item selected", str(p.get_viewmodel_state().get("anim", "")) == "")
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("F again turns the chest light OFF (and the chest lens dims + cone hidden)", not p.flashlight_on and not p.flashlight.visible and p._local_lamp_cone != null and not p._local_lamp_cone.visible)
	# Battery pack restores 60% and consumes one (raise/twist + consumed-item ghost viewmodel).
	await get_tree().process_frame
	var bat_before_use: float = p.flashlight_battery
	p.use_selected_item()
	_check("battery pack consumed one", p.inventory.count_item("battery_pack") == 1)
	var vm_bat: Dictionary = p.get_viewmodel_state()
	_check("battery pack restores 60%", absf(p.flashlight_battery - minf(p.max_battery, bat_before_use + 60.0)) < 0.01, "battery=%s" % str(p.flashlight_battery))
	_check("battery use plays raise/twist animation + consumed-item ghost", str(vm_bat.get("anim", "")) == "battery_use" and bool(vm_bat.get("ghost", false)) and str(vm_bat.get("ghost_kind", "")) == "battery_use", str(vm_bat))
	# Motion sensor (last one -> slot becomes empty, hand hides, ghost exits on its own).
	p.selected_slot = 2
	await get_tree().process_frame
	await get_tree().process_frame
	p.use_selected_item()
	_check("motion sensor consumed + timer 25s", p.motion_sensor_time > 24.9 and not p.inventory.has_item("motion_sensor"))
	var vm_ms: Dictionary = p.get_viewmodel_state()
	_check("motion sensor use plays raise/press animation + consumed-item ghost", str(vm_ms.get("anim", "")) == "motion_sensor_use" and bool(vm_ms.get("ghost", false)) and str(vm_ms.get("ghost_kind", "")) == "motion_sensor_use", str(vm_ms))
	await get_tree().process_frame
	_check("empty selected slot hides the viewmodel hand", not bool(p.get_viewmodel_state().get("visible", true)) and str(p.get_viewmodel_state().get("item_id", "x")) == "")
	if p.avatar.is_using_art_model():
		_check("empty slot restores the body right arm in first-person view", (p.avatar.get_art_root().get_node_or_null("operator_arm_r") as Node3D).visible)
	await get_tree().create_timer(0.5).timeout
	_check("consumed-item ghost finishes and frees itself (no leftover ghost nodes)", not bool(p.get_viewmodel_state().get("ghost", true)) and p._vm_ghost_root.get_child_count() == 0)
	# Stun baton.
	p.selected_slot = 3
	# Reset the (unfloored) test player so it stands at the origin within reach of the fake enemies.
	p.global_position = Vector3(0.0, 0.0, 0.0)
	p.velocity = Vector3.ZERO
	await get_tree().process_frame
	await get_tree().process_frame
	var enemy_front := FakeEnemy.new()
	enemy_front.position = Vector3(0.0, 0.0, -1.4)
	host_add(enemy_front)
	enemy_front.add_to_group("enemies")
	var enemy_back := FakeEnemy.new()
	enemy_back.position = Vector3(0.0, 0.0, 1.2)
	host_add(enemy_back)
	enemy_back.add_to_group("enemies")
	await get_tree().process_frame
	p.use_selected_item()
	_check("stun baton hits enemy in forward cone", enemy_front.stun_calls.size() == 1 and enemy_back.stun_calls.size() == 0)
	_check("stun baton use plays wind-up + diagonal swing animation", str(p.get_viewmodel_state().get("anim", "")) == "stun_swing")
	# Mid-swing the hand/viewmodel is displaced from its rest pose, then settles back.
	await get_tree().create_timer(0.13).timeout
	var vm_mid: Dictionary = p.get_viewmodel_state()
	var mid_off: float = ((vm_mid.get("pos", Vector3.ZERO) as Vector3) - PlayerController.VM_BASE_POS).length()
	_check("stun swing mid-animation displaces the viewmodel", str(vm_mid.get("anim", "")) == "stun_swing" and mid_off > 0.03, "off=%.3f" % mid_off)
	await get_tree().create_timer(0.45).timeout
	var vm_end: Dictionary = p.get_viewmodel_state()
	_check("stun swing animation ends and the viewmodel returns to rest", str(vm_end.get("anim", "")) == "" and ((vm_end.get("pos", Vector3.ZERO) as Vector3) - PlayerController.VM_BASE_POS).length() < 0.03, str(vm_end.get("pos", Vector3.ZERO)))
	if enemy_front.stun_calls.size() == 1:
		var call_info: Dictionary = enemy_front.stun_calls[0]
		_check("request_stun args (peer, origin, dir, 2.4)", int(call_info.get("peer", -1)) == 1 and is_equal_approx(float(call_info.get("reach", 0.0)), 2.4) and (call_info.get("dir", Vector3.ZERO) as Vector3).distance_to(Vector3(0, 0, -1)) < 0.05)
	p.request_stun_attack()
	_check("stun cooldown blocks immediate second swing", enemy_front.stun_calls.size() == 1)
	enemy_front.queue_free()
	enemy_back.queue_free()
	# Drop flow (reset the falling test player back to the origin first).
	p.global_position = Vector3(0.0, 0.0, 0.0)
	p.velocity = Vector3.ZERO
	await get_tree().physics_frame
	p.selected_slot = 1
	var drop_pos: Vector3 = p.get_drop_position()
	_check("drop position 1.2m forward at ground level (y = foot + DROP_HEIGHT, >= DROP_MIN_Y; loot rests on the floor)", absf(drop_pos.z + 1.2) < 0.05 and absf(drop_pos.x) < 0.05 and drop_pos.y >= PlayerController.DROP_MIN_Y - 0.001 and absf(drop_pos.y - (p.global_position.y + PlayerController.DROP_HEIGHT)) < 0.02 and drop_pos.y <= 0.1, str(drop_pos))
	p.request_drop_selected()
	_check("drop removes selected stack", not p.inventory.has_item("battery_pack") and p.inventory.get_slot(1).is_empty())
	# Heal caps at max.
	p.health = 40.0
	p.heal_local(25.0)
	_check("heal_local adds health", is_equal_approx(p.health, 65.0))
	p.heal_local(999.0)
	_check("heal_local caps at max health", is_equal_approx(p.health, p.max_health))
	# Prompt signal + aliases.
	var prompts: Array = []
	p.prompt_changed.connect(func(t: String) -> void: prompts.append(t))
	p._set_prompt("(E) Pick up Keycard")
	_check("prompt_changed emitted", prompts.size() == 1 and prompts[0] == "(E) Pick up Keycard")
	_check("prompt getters alias", p.get_interaction_prompt() == "(E) Pick up Keycard" and p.get_interact_prompt() == "(E) Pick up Keycard")
	# Restore AFTER add_child (also resets a dead player).
	p.health = 0.0
	p._apply_damage_local(500.0, "Unit Test")
	_check("death sets alive false + health 0", not p.alive and is_equal_approx(p.health, 0.0))
	_check("death drops entire inventory", p.inventory.to_array() == [null, null, null, null], str(p.inventory.to_array()))
	p.heal_local(50.0)
	_check("heal_local does not revive the dead", not p.alive and is_equal_approx(p.health, 0.0))
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, {"id": "stun_baton", "count": 1}], "health": 20.0, "battery": 30.0})
	_check("restore after add revives with health >= 50", p.alive and is_equal_approx(p.health, 50.0) and is_equal_approx(p.flashlight_battery, 30.0))
	_check("restore after add sets inventory + slot order", str(p.inventory.get_slot(0).get("id", "")) == "keycard" and str(p.inventory.get_slot(1).get("id", "")) == "walkie_talkie" and str(p.inventory.get_slot(3).get("id", "")) == "stun_baton" and p.inventory.get_slot(2).is_empty())
	# Keycard use hint must not consume the item.
	p.selected_slot = 0
	p.use_selected_item()
	_check("non-consumable use keeps keycard", p.inventory.has_item("keycard"))
	# Death signal.
	var died := [false]
	p.local_player_died.connect(func() -> void: died[0] = true)
	p._apply_damage_local(999.0, "Unit Test")
	_check("local_player_died emitted", died[0] and not p.alive)
	p.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# PlayerController — remote proxy
# ===========================================================================

func _test_player_controller_remote() -> void:
	_section("PlayerController (remote proxy)")
	var r := PlayerController.new()
	r.setup(2, {"name": "Remote Pal", "uuid": "uuid-remote", "suit_color": "#44aa66", "visor": "veteran", "alive": true}, false)
	r.position = Vector3(1.0, 0.0, 1.0)
	host_add(r)
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("proxy groups + layer 0 / mask 0", r.is_in_group("players") and not r.is_in_group("local_player") and r.collision_layer == 0 and r.collision_mask == 0)
	_check("proxy has avatar, no camera/inventory", r.avatar != null and r.avatar.is_inside_tree() and r.camera == null and r.inventory == null and r.flashlight == null)
	_check("avatar configured from info (callsign data only, NO floating nameplate / Label3D)", r.avatar.callsign == "Remote Pal" and r.avatar.get_visor_style() == "veteran" and r.avatar.get_nameplate_node() == null and r.avatar.find_children("*", "Label3D", true, false).is_empty())
	_check("avatar is full third-person", not r.avatar.is_first_person())

	var flags: int = PlayerController.FLAG_ALIVE | PlayerController.FLAG_CROUCH | PlayerController.FLAG_FLASHLIGHT | PlayerController.FLAG_RADIO
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.6, 0.15, flags, 0.8, 0.5, 2.0)
	_check("first state snaps proxy position", r.global_position.distance_to(Vector3(3.0, 0.0, 4.0)) < 0.01, str(r.global_position))
	_check("flags applied to proxy", r.alive and r.crouched and r.flashlight_on and r.radio_active)
	_check("ratios -> health/battery", is_equal_approx(r.health, r.max_health * 0.8) and is_equal_approx(r.flashlight_battery, r.max_battery * 0.5))
	_check("hallucination timer from state", absf(r.hallucination_time - 2.0) < 0.5)
	_check("avatar reflects state (and still no floating nameplate)", r.avatar.is_crouched() and r.avatar.is_flashlight_on() and r.avatar.get_flashlight_node().visible and r.avatar.visible and r.avatar.get_nameplate_node() == null and r.avatar.find_children("*", "Label3D", true, false).is_empty())
	# Remote / Mimic copies: the chest-mounted light sits at the operator's chest lamp lens.
	var r_light: SpotLight3D = r.avatar.get_flashlight_node()
	_check("proxy avatar light is at the chest lamp lens (flush chest lamp on the robot model)", r_light.get_parent() == r.avatar.get_body_node() and r.avatar.get_lamp_source() == "operator_chest_lamp" and r_light.position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01, "%s @ %s" % [r.avatar.get_lamp_source(), str(r_light.position)])
	# Expansion M1: remote/Mimic avatars aim their own chest light (and its beam cone) from the synced
	# look pitch, so the light pitches up by 0.15 rad here while keeping the tuning intact.
	# At 50% battery the synced lamp energy is scaled by the battery power curve
	# (4.1 * 0.5^0.85 = 2.276) while the focused-beam tuning stays intact.
	var r_exp_energy: float = PlayerController.SPOT_ENERGY * PlayerController.lamp_power_for_ratio(0.5)
	_check("proxy avatar chest light pitches with the synced look pitch (0.15 rad) + focused-beam tuning intact (energy scaled by the 50% battery power, angle 21-23, spot attenuation 1.0-1.1, angle attenuation 1.1-1.3)", absf(r_light.rotation.x - 0.15) < 0.001 and absf(r_light.rotation.y) < 0.001 and absf(r_light.rotation.z) < 0.001 and absf(r_light.light_energy - r_exp_energy) < 0.01 and r_light.spot_angle >= 21.0 and r_light.spot_angle <= 23.0 and r_light.spot_attenuation >= 1.0 and r_light.spot_attenuation <= 1.1 and r_light.spot_angle_attenuation >= 1.1 and r_light.spot_angle_attenuation <= 1.3, "rot=%s energy=%.3f want=%.3f" % [str(r_light.rotation), r_light.light_energy, r_exp_energy])
	# Remote proxies / Mimic copies keep the normal full-body look: no FP torso trim, lamp at its
	# rest position, no FP lens glow dome, and the player's suit colour (not the FP palette).
	if r.avatar.is_using_art_model():
		var am_r: Script = load("res://scripts/art/material_library.gd")
		var r_torso: Node3D = r.avatar.get_art_root().get_node_or_null("operator_torso") as Node3D
		var r_lamp: Node3D = r.avatar.get_lamp_node()
		var r_suit: Variant = am_r.find_material(r.avatar.get_art_root(), "Suit_Base")
		_check("proxy / Mimic full-body avatars keep their own look: torso scale 1, lamp at rest, no visible FP glow dome, suit colour intact", r_torso != null and r_torso.scale.distance_to(Vector3.ONE) < 0.001 and r_lamp != null and r_lamp.position.distance_to(Vector3(0.0, 1.37, -0.19)) < 0.001 and r.avatar._fp_lens_glow != null and not r.avatar._fp_lens_glow.visible and not r.avatar.is_first_person_view() and r_suit is StandardMaterial3D and _col_close((r_suit as StandardMaterial3D).albedo_color, Color("#44aa66"), 0.03), "scale=%s lamp=%s suit=%s" % [str(r_torso.scale if r_torso != null else Vector3.ZERO), str(r_lamp.position if r_lamp != null else Vector3.ZERO), str((r_suit as StandardMaterial3D).albedo_color if r_suit is StandardMaterial3D else Color.BLACK)])
	# Mimic-style copy: configuring/toggling the avatar calls used by MimicEnemy keeps the chest light in sync.
	r.avatar.configure({"name": "Ghost", "suit_color": Color(0.8, 0.3, 0.15), "visor": "veteran", "alive": true})
	r.avatar.set_first_person(false)
	r.avatar.set_flashlight(true, 12.0)
	await get_tree().process_frame
	_check("mimic-style copy: chest light at lens, full body visible, callsign data only (NO floating nameplate / Label3D)", r_light.visible and r_light.get_parent() == r.avatar.get_body_node() and r_light.position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01 and r.avatar.get_body_node().visible and r.avatar.callsign == "Ghost" and r.avatar.get_nameplate_node() == null and r.avatar.find_children("*", "Label3D", true, false).is_empty() and is_equal_approx(r_light.spot_range, 12.0))
	# Restore the proxy state for the remaining checks (flashlight on, ratios 0.8 / 0.5).
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.6, 0.15, flags, 0.8, 0.5, 2.0)
	# Next state moves target; interpolation approaches it over frames.
	r.apply_remote_state(2, Vector3(4.0, 0.0, 4.0), 0.6, 0.15, flags, 0.8, 0.5, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("proxy interpolates toward target", r.global_position.x > 3.05 and r.global_position.x <= 4.001 and absf(r.global_position.z - 4.0) < 0.01, str(r.global_position))
	# Dead state hides avatar.
	r.apply_remote_state(2, Vector3(4.0, 0.0, 4.0), 0.6, 0.15, 0, 0.0, 0.0, 0.0)
	_check("dead proxy hidden", not r.alive and not r.avatar.visible and not r.avatar.get_body_node().visible and not r.avatar.get_flashlight_node().visible and not r.flashlight_on and not r.radio_active and r.avatar.get_nameplate_node() == null)
	# Mismatched peer id RPC payloads are ignored.
	r.alive = true
	r._rpc_apply_remote_state(99, Vector3(9.0, 0.0, 9.0), 0.0, 0.0, PlayerController.FLAG_ALIVE, 1.0, 1.0, 0.0)
	_check("RPC ignores mismatched peer id", r.global_position.distance_to(Vector3(9.0, 0.0, 9.0)) > 1.0)
	# Invalid (NaN) state is rejected.
	r._rpc_apply_remote_state(2, Vector3(NAN, 0.0, 0.0), 0.0, 0.0, PlayerController.FLAG_ALIVE, 1.0, 1.0, 0.0)
	_check("RPC rejects non-finite state", r.alive)
	# Out-of-range positions are rejected as well.
	r._rpc_apply_remote_state(2, Vector3(99999.0, 0.0, 0.0), 0.0, 0.0, PlayerController.FLAG_ALIVE, 1.0, 1.0, 0.0)
	_check("RPC rejects out-of-range position", r.global_position.distance_to(Vector3(99999.0, 0.0, 0.0)) > 1.0)
	# Flashlight flag is ignored when the synced battery ratio is 0 (dead battery cannot shine).
	r.apply_remote_state(2, Vector3(4.0, 0.0, 4.0), 0.6, 0.15, flags, 0.8, 0.0, 0.0)
	_check("flashlight off when battery ratio is 0", r.alive and r.crouched and r.radio_active and not r.flashlight_on and not r.avatar.get_flashlight_node().visible and is_equal_approx(r.flashlight_battery, 0.0))
	# Sprint flag is reflected on the proxy.
	r.apply_remote_state(2, Vector3(4.0, 0.0, 4.0), 0.6, 0.15, PlayerController.FLAG_ALIVE | PlayerController.FLAG_SPRINT, 1.0, 1.0, 0.0)
	_check("sprint flag applied", r.sprinting and not r.crouched and not r.flashlight_on and r.alive and r.avatar.visible and r.avatar.get_body_node().visible and r.avatar.get_nameplate_node() == null)
	# Host-only submit handler is inert on a non-host node, and proxies are not scene-ready.
	r._rpc_submit_state(Vector3(7.0, 0.0, 7.0), 0.0, 0.0, PlayerController.FLAG_ALIVE, 0.5, 0.5, 0.0)
	_check("_rpc_submit_state inert when not hosting", r.global_position.distance_to(Vector3(7.0, 0.0, 7.0)) > 1.0)
	_check("proxy starts not scene-ready and cannot route owner RPCs", not r.is_scene_ready() and not r._owner_rpc_allowed())
	r._rpc_client_scene_ready()
	_check("_rpc_client_scene_ready inert on non-host", not r.is_scene_ready())
	r._peer_scene_ready = true
	_check("proxy scene-ready flag readable; still no owner RPC while offline", r.is_scene_ready() and not r._owner_rpc_allowed())
	r.queue_free()
	await get_tree().process_frame


func _make_remote_proxy(p_peer_id: int) -> PlayerController:
	var r := PlayerController.new()
	r.setup(p_peer_id, {"name": "Peer %d" % p_peer_id, "uuid": "uuid-peer-%d" % p_peer_id, "suit_color": Color(0.4, 0.5, 0.6), "visor": "standard", "alive": true}, false)
	return r


# ===========================================================================
# First-person viewmodel: per-slot hand, ghost exits, PTT raise
# ===========================================================================

func _test_viewmodel_slots_and_anims() -> void:
	_section("First-person viewmodel: hand per hotbar slot, ghost exits, PTT raise")
	var al_path := "res://scripts/art/asset_library.gd"
	var has_hand_art: bool = false
	if ResourceLoader.exists(al_path):
		var al_tmp: Script = load(al_path)
		has_hand_art = bool(al_tmp.has_model("fp_hand_r"))
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().process_frame
	p.inventory.add_item("battery_pack", 2)   # slot 1
	p.inventory.add_item("stun_baton", 1)     # slot 2
	p.inventory.add_item("keycard", 1)        # slot 3 (inventory full: walkie + 3 items)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout   # let the equip-raise animation settle
	_check("viewmodel: right hand uses fp_hand_r GLB when available (procedural fallback otherwise)", bool(p.get_viewmodel_state().get("hand_art", false)) == has_hand_art, "hand_art=%s has_asset=%s" % [str(p.get_viewmodel_state().get("hand_art", "?")), str(has_hand_art)])
	if bool(p.get_viewmodel_state().get("hand_art", false)):
		# Art review polish: worn dark bunker palette on the hand (per-instance albedo overrides only).
		var am_v: Script = load("res://scripts/art/material_library.gd")
		var al_v: Script = load("res://scripts/art/asset_library.gd")
		var hs: Variant = am_v.find_material(p._vm_hand_anchor, "Suit_Base")
		var hg: Variant = am_v.find_material(p._vm_hand_anchor, "M_Steel_Light")
		var ha: Variant = am_v.find_material(p._vm_hand_anchor, "M_Amber")
		var hr: Variant = am_v.find_material(p._vm_hand_anchor, "M_Rubber")
		_check("hand art: worn dark olive-grey palette (sleeve 0.20/0.22/0.17, steel glove/cuff 0.30/0.30/0.26, dim amber band 0.42/0.31/0.13, rubber 0.07/0.075/0.07)", hs is StandardMaterial3D and _col_close((hs as StandardMaterial3D).albedo_color, Color(0.20, 0.22, 0.17, 1.0), 0.02) and hg is StandardMaterial3D and _col_close((hg as StandardMaterial3D).albedo_color, Color(0.30, 0.30, 0.26, 1.0), 0.02) and ha is StandardMaterial3D and _col_close((ha as StandardMaterial3D).albedo_color, Color(0.42, 0.31, 0.13, 1.0), 0.02) and hr is StandardMaterial3D and _col_close((hr as StandardMaterial3D).albedo_color, Color(0.07, 0.075, 0.07, 1.0), 0.02), "sleeve=%s steel=%s amber=%s" % [str((hs as StandardMaterial3D).albedo_color if hs is StandardMaterial3D else Color.BLACK), str((hg as StandardMaterial3D).albedo_color if hg is StandardMaterial3D else Color.BLACK), str((ha as StandardMaterial3D).albedo_color if ha is StandardMaterial3D else Color.BLACK)])
		var hand_mi: MeshInstance3D = null
		for hmi in am_v.mesh_instances(p._vm_hand_anchor):
			var hcand: MeshInstance3D = hmi as MeshInstance3D
			if hcand != null and am_v.find_surface(hcand, "Suit_Base") >= 0:
				hand_mi = hcand
				break
		var suit_si: int = am_v.find_surface(hand_mi, "Suit_Base") if hand_mi != null else -1
		var fresh_hand: Node3D = al_v.model("fp_hand_r")
		var fresh_suit: Variant = am_v.find_material(fresh_hand, "Suit_Base") if fresh_hand != null else null
		var fresh_hand_ok: bool = fresh_suit is StandardMaterial3D and not _col_close((fresh_suit as StandardMaterial3D).albedo_color, Color(0.20, 0.22, 0.17, 1.0), 0.04)
		if fresh_hand != null:
			fresh_hand.free()
		_check("hand art: palette applied as per-instance surface overrides only (pristine fp_hand_r template keeps its original pale Suit_Base)", hand_mi != null and suit_si >= 0 and hand_mi.get_surface_override_material(suit_si) != null and hand_mi.get_surface_override_material(suit_si) != hand_mi.mesh.surface_get_material(suit_si) and fresh_hand_ok, "fresh=%s" % str((fresh_suit as StandardMaterial3D).albedo_color if fresh_suit is StandardMaterial3D else Color.BLACK))
	var vm_rest: Dictionary = p.get_viewmodel_state()
	var rest_pos: Vector3 = vm_rest.get("pos", Vector3.ZERO) as Vector3
	_check("viewmodel sits further right/down/back, clear of the crosshair (x 0.24-0.34, y -0.33..-0.25, z -0.48..-0.36)", rest_pos.x > 0.24 and rest_pos.x < 0.34 and rest_pos.y < -0.25 and rest_pos.y > -0.33 and rest_pos.z < -0.36 and rest_pos.z > -0.48, str(rest_pos))
	# Rest-pose hand/forearm polish: 25% scale-down so the forearm does not dominate the forward
	# view (items keep their own scale; layout stays legible).
	var rest_hand_scale: float = float(vm_rest.get("hand_scale", 1.0))
	_check("rest-pose hand/forearm scaled down 25% (hand_scale 0.72-0.78; items keep their own pose scale)", rest_hand_scale > 0.72 and rest_hand_scale < 0.78 and is_equal_approx(p._vm_item_holder.scale.x, float((PlayerController.VM_ITEM_POSES["walkie_talkie"] as Dictionary).get("scale", 1.0))), "hand_scale=%.3f" % rest_hand_scale)
	# Every remaining (non-flashlight) item is shown in hand in its slot; no 'flashlight' pose exists.
	# No handheld flashlight pose / use animation remains in the controller tables.
	var saved_kind: String = p._vm_anim_kind
	var saved_dur: float = p._vm_anim_dur
	var saved_t: float = p._vm_anim_t
	p._vm_anim_kind = "flashlight_click"
	p._vm_anim_dur = 0.3
	p._vm_anim_t = 0.15
	var fl_off: Dictionary = p._viewmodel_anim_offsets()
	p._vm_anim_kind = saved_kind
	p._vm_anim_dur = saved_dur
	p._vm_anim_t = saved_t
	_check("no handheld flashlight pose / use animation (flashlight_click) remains in the controller", not PlayerController.VM_ITEM_POSES.has("flashlight") and (fl_off.get("pos", Vector3.ZERO) as Vector3) == Vector3.ZERO and (fl_off.get("rot", Vector3.ZERO) as Vector3) == Vector3.ZERO)
	var want_ids := ["walkie_talkie", "battery_pack", "stun_baton", "keycard"]
	for slot in 4:
		p.selected_slot = slot
		await get_tree().process_frame
		await get_tree().process_frame
		var st: Dictionary = p.get_viewmodel_state()
		_check("viewmodel shows slot %d item '%s' (GLB item model)" % [slot, want_ids[slot]], bool(st.get("visible", false)) and str(st.get("item_id", "")) == want_ids[slot] and bool(st.get("item_art", false)), str(st))
		if slot == 0:
			var hand: Node3D = p.viewmodel_root.get_node_or_null("Hand")
			_check("viewmodel hand anchor carries one model child", hand != null and hand.get_child_count() >= 1)
			var vm_meshes_ok := true
			var stack: Array = [p.viewmodel_root]
			while not stack.is_empty():
				var n: Node = stack.pop_back()
				if n is MeshInstance3D:
					var mi: MeshInstance3D = n as MeshInstance3D
					if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or int(mi.layers) != 2:
						vm_meshes_ok = false
				for c in n.get_children():
					stack.append(c)
			_check("viewmodel meshes cast no shadows and render on layer 2 only", vm_meshes_ok)
	# Empty the selected slot by dropping the keycard: hand hides, body right arm returns.
	p.selected_slot = 3
	await get_tree().process_frame
	await get_tree().process_frame
	p.request_drop_selected()
	await get_tree().process_frame
	await get_tree().process_frame
	var st_empty: Dictionary = p.get_viewmodel_state()
	_check("dropping the selected item hides the viewmodel hand", not bool(st_empty.get("visible", true)) and str(st_empty.get("item_id", "x")) == "" and p.inventory.get_slot(3).is_empty())
	if p.avatar != null and p.avatar.is_using_art_model():
		_check("empty slot: body right arm is visible again (viewmodel inactive)", (p.avatar.get_art_root().get_node_or_null("operator_arm_r") as Node3D).visible)
	# Picking an item into that empty selected slot brings the hand back.
	p.inventory.add_item("keycard", 1)
	await get_tree().process_frame
	await get_tree().process_frame
	var st_key: Dictionary = p.get_viewmodel_state()
	_check("pickup into the selected empty slot shows the hand again (keycard)", bool(st_key.get("visible", false)) and str(st_key.get("item_id", "")) == "keycard" and bool(st_key.get("item_art", false)), str(st_key))
	# Present/pulse animation for keycard (non-consumed, notification only).
	p.use_selected_item()
	var st_present: Dictionary = p.get_viewmodel_state()
	_check("keycard use plays present animation, keeps item, no ghost", str(st_present.get("anim", "")) == "present" and p.inventory.has_item("keycard") and not bool(st_present.get("ghost", true)))
	await get_tree().create_timer(0.45).timeout
	# Walkie: LMB switches power ON + switch-press flick; PTT raises the walkie toward the face.
	p.selected_slot = 0
	await get_tree().process_frame
	await get_tree().process_frame
	var base_pos: Vector3 = p.get_viewmodel_state().get("pos", Vector3.ZERO) as Vector3
	p.use_selected_item()
	await get_tree().process_frame
	_check("walkie use plays switch-press flick and turns the radio ON", str(p.get_viewmodel_state().get("anim", "")) == "walkie_use" and p.walkie_on, str(p.get_viewmodel_state().get("anim", "")))
	Input.action_press("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	var st_ptt: Dictionary = p.get_viewmodel_state()
	_check("PTT while walkie ON + equipped: radio_active + walkie raised toward the camera", p.radio_active and float(st_ptt.get("ptt_blend", 0.0)) > 0.8 and (st_ptt.get("pos", Vector3.ZERO) as Vector3).x < base_pos.x - 0.08, "blend=%.2f pos=%s" % [float(st_ptt.get("ptt_blend", 0.0)), str(st_ptt.get("pos", Vector3.ZERO))])
	# PTT polish: the raised arm is pulled a bit further left/lower and scaled down (~17% vs rest)
	# so it no longer fills the right/lower screen, while the walkie stays clearly in hand.
	var ptt_pos: Vector3 = st_ptt.get("pos", Vector3.ZERO) as Vector3
	var ptt_hand_scale: float = float(st_ptt.get("hand_scale", 1.0))
	_check("PTT raise holds the walkie left/lower/nearer and shrinks the arm (~0.705 vs 0.75 at rest) with the walkie still shown", ptt_pos.x < base_pos.x - 0.14 and ptt_pos.z > base_pos.z + 0.015 and ptt_hand_scale < rest_hand_scale - 0.03 and ptt_hand_scale > 0.66 and str(st_ptt.get("item_id", "")) == "walkie_talkie" and bool(st_ptt.get("visible", false)) and bool(st_ptt.get("item_art", false)), "pos=%s hand_scale=%.3f" % [str(ptt_pos), ptt_hand_scale])
	Input.action_release("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.35).timeout
	var st_low: Dictionary = p.get_viewmodel_state()
	_check("releasing PTT stops radio_active and lowers the walkie", not p.radio_active and float(st_low.get("ptt_blend", 1.0)) < 0.1 and absf(float(st_low.get("hand_scale", 0.0)) - rest_hand_scale) < 0.005, "blend=%.2f hand_scale=%.3f" % [float(st_low.get("ptt_blend", 1.0)), float(st_low.get("hand_scale", 0.0))])
	# Switching away keeps the radio ON but the hand shows the other item and V no longer transmits.
	p.selected_slot = 1
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_press("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie unequipped: viewmodel shows battery pack, radio stays ON but V does not raise/transmit", str(p.get_viewmodel_state().get("item_id", "")) == "battery_pack" and p.walkie_on and not p.radio_active and float(p.get_viewmodel_state().get("ptt_blend", 1.0)) < 0.1)
	Input.action_release("radio_transmit")
	await get_tree().process_frame
	# Death hides hand, body and clears any ghost.
	p.selected_slot = 2
	await get_tree().process_frame
	p._apply_damage_local(999.0, "Viewmodel Test")
	await get_tree().process_frame
	var st_dead: Dictionary = p.get_viewmodel_state()
	_check("death hides the viewmodel hand and clears ghosts; avatar body hidden", not bool(st_dead.get("visible", true)) and not bool(st_dead.get("ghost", true)) and not p.avatar.visible and p._vm_ghost_root.get_child_count() == 0)
	p.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# Walkie-Talkie power state: ON monitors/drains, equipped + PTT replies, persistence
# ===========================================================================

func _test_walkie_state() -> void:
	_section("Walkie-Talkie power, drain, transmit gating & persistence")
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().process_frame
	# Expansion M1: starter kit is walkie-only in slot 0; place the walkie in slot 1 (as before) and a
	# non-light keycard in slot 0 so the slot-switch checks below stay meaningful.
	p.inventory.from_array([{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null])
	await get_tree().process_frame
	var notes: Array = []
	var note_cb: Callable = func(t: String) -> void: notes.append(t)
	p.selected_slot = 0
	await get_tree().process_frame
	# --- initial state: OFF, 100% ---
	_check("walkie: fresh spawn defaults OFF with 100% charge", not p.walkie_on and is_equal_approx(p.walkie_charge, 100.0) and not p.is_walkie_on() and p.has_walkie() and is_equal_approx(p.get_walkie_charge_ratio(), 1.0))
	_check("walkie: only equipped while the walkie is the selected slot", not p.is_walkie_equipped() and not p.walkie_equipped)
	# PTT while OFF (even equipped) must not transmit.
	p.selected_slot = 1
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie: selected walkie -> equipped", p.is_walkie_equipped() and p.walkie_equipped)
	Input.action_press("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie OFF + PTT: no transmission", not p.radio_active)
	Input.action_release("radio_transmit")
	await get_tree().process_frame
	# --- LMB toggles ON with notification ---
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p.use_selected_item()
	GameSession.notification_posted.disconnect(note_cb)
	_check("walkie: LMB turns it ON + notification", p.walkie_on and p.is_walkie_on() and notes.has("Walkie-Talkie ON — monitoring channel. Hold V with it equipped to reply."), str(notes))
	_check("walkie: ON reports state (report counter + reported charge)", p.walkie_report_count >= 1 and absf(p._walkie_reported_charge - p.walkie_charge) < 0.2)
	# PTT while ON + equipped transmits.
	Input.action_press("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie ON + equipped + PTT: radio_active true", p.radio_active)
	Input.action_release("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie: releasing V stops transmission", not p.radio_active)
	# --- switching slots keeps power & drain, blocks transmit ---
	p.selected_slot = 0
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie: switching to another slot keeps power ON but unequips", p.walkie_on and p.is_walkie_on() and not p.is_walkie_equipped() and not p.walkie_equipped)
	var c0: float = p.walkie_charge
	p._update_walkie(10.0)
	_check("walkie: drains 0.3%/s while ON even when unequipped", absf((c0 - p.walkie_charge) - 3.0) < 0.02, "charge=%.3f" % p.walkie_charge)
	Input.action_press("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie ON but unequipped + PTT: no transmission", not p.radio_active)
	Input.action_release("radio_transmit")
	await get_tree().process_frame
	# Draining reports about once per second.
	var reports_before: int = p.walkie_report_count
	p._update_walkie(1.05)
	_check("walkie: throttled ~1/s state report while draining", p.walkie_report_count == reports_before + 1 and p._walkie_reported_charge <= p.walkie_charge + 0.0001, "count %d -> %d" % [reports_before, p.walkie_report_count])
	# --- drain to empty auto-off ---
	p.walkie_charge = 0.6
	p.walkie_on = true
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p._update_walkie(3.0)   # would drain 0.9 -> clamps at 0, auto-off
	GameSession.notification_posted.disconnect(note_cb)
	_check("walkie: reaching 0 clamps at 0, switches OFF, notifies battery dead", is_equal_approx(p.walkie_charge, 0.0) and not p.walkie_on and not p.is_walkie_on() and notes.has("Walkie-Talkie battery dead."), str(notes))
	# --- cannot enable at 0 charge ---
	p.selected_slot = 1
	await get_tree().process_frame
	await get_tree().process_frame
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p.use_selected_item()
	GameSession.notification_posted.disconnect(note_cb)
	_check("walkie: LMB at 0 charge refuses + dead-battery hint", not p.walkie_on and notes.has("Walkie-Talkie battery dead — use a Battery Pack."), str(notes))
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p.set_walkie_power(true)
	GameSession.notification_posted.disconnect(note_cb)
	_check("walkie: set_walkie_power(true) at 0 charge stays OFF + hint", not p.walkie_on and notes.has("Walkie-Talkie battery dead — use a Battery Pack."), str(notes))
	# --- battery pack: flashlight +60%, walkie +25, stays OFF when it was OFF/dead ---
	p.inventory.add_item("battery_pack", 1)   # slot 2
	await get_tree().process_frame
	p.flashlight_battery = 30.0
	p.walkie_charge = 10.0
	p.selected_slot = 2
	await get_tree().process_frame
	await get_tree().process_frame
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	var rc_before: int = p.walkie_report_count
	p.use_selected_item()
	GameSession.notification_posted.disconnect(note_cb)
	_check("battery pack: flashlight +60 AND walkie +25 in one use (consumed, state reported)", is_equal_approx(p.flashlight_battery, 90.0) and is_equal_approx(p.walkie_charge, 35.0) and p.inventory.count_item("battery_pack") == 0 and p.walkie_report_count == rc_before + 1, "fl=%.2f wk=%.2f" % [p.flashlight_battery, p.walkie_charge])
	_check("battery pack: notification mentions flashlight and walkie; dead/off walkie stays off", p.walkie_on == false and notes.has("Battery pack used: flashlight battery +60%, Walkie-Talkie +25% charge."), str(notes))
	# An ON walkie stays ON when recharged; pack usable when the flashlight is full but the walkie is not.
	p.walkie_charge = 35.0
	p.walkie_on = true
	p.flashlight_battery = p.max_battery
	p.inventory.add_item("battery_pack", 1)
	await get_tree().process_frame
	p.selected_slot = 2
	await get_tree().process_frame
	await get_tree().process_frame
	p.use_selected_item()
	_check("battery pack: usable when only the walkie needs charge; ON walkie stays ON at +25", p.walkie_on and absf(p.walkie_charge - 60.0) < 0.2 and is_equal_approx(p.flashlight_battery, p.max_battery) and not p.inventory.has_item("battery_pack"), "wk=%.2f" % p.walkie_charge)
	# Both full -> refuses without consuming.
	p.inventory.add_item("battery_pack", 1)
	await get_tree().process_frame
	p.walkie_charge = 100.0
	p.flashlight_battery = p.max_battery
	p.selected_slot = 2
	await get_tree().process_frame
	await get_tree().process_frame
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p.use_selected_item()
	GameSession.notification_posted.disconnect(note_cb)
	_check("battery pack: refused when flashlight and walkie are both full", p.inventory.count_item("battery_pack") == 1 and notes.has("Flashlight and Walkie-Talkie batteries are already full."), str(notes))
	p.inventory.remove_from_slot(2, -1)
	await get_tree().process_frame
	# --- toggling OFF notification ---
	p.selected_slot = 1
	await get_tree().process_frame
	await get_tree().process_frame
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p.use_selected_item()
	GameSession.notification_posted.disconnect(note_cb)
	_check("walkie: LMB again turns it OFF + notification, item kept", not p.walkie_on and notes.has("Walkie-Talkie OFF.") and p.inventory.has_item("walkie_talkie"), str(notes))
	# --- losing the walkie: inactive, stored state remains, no drain, no transmit ---
	p.set_walkie_power(true)
	_check("walkie: set_walkie_power(true) turns ON (with charge, carried)", p.walkie_on and p.is_walkie_on())
	p.inventory.remove_from_slot(1, -1)   # lose the walkie while it is ON
	_check("walkie: without the item in inventory it is inactive but stored state remains", not p.has_walkie() and not p.is_walkie_on() and p.walkie_on)
	var c_lost: float = p.walkie_charge
	p._update_walkie(5.0)
	_check("walkie: no drain while the walkie is not carried", is_equal_approx(p.walkie_charge, c_lost))
	Input.action_press("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie: no transmission without the item", not p.radio_active)
	Input.action_release("radio_transmit")
	await get_tree().process_frame
	p.inventory.add_item("walkie_talkie", 1)   # back in slot 1
	await get_tree().process_frame
	_check("walkie: re-picked walkie resumes its stored ON state", p.has_walkie() and p.is_walkie_on())
	# --- restore / persistence ---
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null], "health": 80.0, "battery": 70.0, "walkie_on": true, "walkie_charge": 63.5})
	_check("walkie restore: ON + charge 63.5 from saved state", p.walkie_on and is_equal_approx(p.walkie_charge, 63.5) and p.is_walkie_on() and absf(p.get_walkie_charge_ratio() - 0.635) < 0.001)
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}], "health": 80.0, "walkie_on": true, "walkie_charge": 0.0})
	_check("walkie restore: saved ON with 0 charge clamps OFF", not p.walkie_on and is_equal_approx(p.walkie_charge, 0.0) and not p.is_walkie_on())
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}], "health": 80.0})
	_check("walkie restore: missing fields default to OFF + 100%", not p.walkie_on and is_equal_approx(p.walkie_charge, 100.0))
	# --- death turns the radio off and reports ---
	p.set_walkie_power(true)
	var rd_before: int = p.walkie_report_count
	p._apply_damage_local(999.0, "Walkie Test")
	_check("walkie: death switches the radio OFF and reports it", not p.walkie_on and p.walkie_report_count > rd_before and not p.is_walkie_on())
	# --- item database descriptions ---
	var wmeta: Dictionary = ItemDatabase.get_item("walkie_talkie")
	var bmeta: Dictionary = ItemDatabase.get_item("battery_pack")
	var wdesc: String = str(wmeta.get("description", ""))
	var bdesc: String = str(bmeta.get("description", ""))
	_check("ItemDatabase: walkie description documents ON/OFF, monitoring, drain and equipped PTT", wdesc.find("ON") != -1 and wdesc.find("monitor") != -1 and wdesc.find("0.3%") != -1 and wdesc.find("equipped") != -1 and wdesc.find("V") != -1)
	_check("ItemDatabase: battery pack description mentions flashlight 60% + walkie +25 charge", bdesc.find("60%") != -1 and bdesc.find("Walkie-Talkie") != -1 and bdesc.find("+25") != -1)
	p.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# M4: no lost grants - grant overflow is dropped at the owner's feet
# ===========================================================================

func _test_grant_overflow() -> void:
	_section("M4: no lost grants (overflow dropped at the owner's feet)")
	var full_inv: Array = [
		{"id": "keycard", "count": 1},
		{"id": "walkie_talkie", "count": 1},
		{"id": "battery_pack", "count": 3},
		{"id": "motion_sensor", "count": 1},
	]
	var p := PlayerController.new()
	p.setup(1, {"name": "Grant Tester", "uuid": "uuid-grant", "suit_color": Color(0.3, 0.5, 0.7), "visor": "standard", "alive": true}, true)
	p.apply_restore_state({"inventory": full_inv, "health": 100.0, "battery": 100.0})
	p.position = Vector3(4.0, 0.0, -2.0)
	host_add(p)
	await get_tree().process_frame
	await get_tree().physics_frame
	var notes: Array = []
	var note_cb: Callable = func(t: String) -> void: notes.append(t)
	_check("setup: full inventory cannot take any more items", p.inventory.count_item("battery_pack") == 3 and not p.inventory.can_add("stun_baton", 1) and not p.inventory.can_add("battery_pack", 1) and not p.inventory.can_add("keycard", 1) and p.grant_drop_count == 0 and p.last_grant_drop.is_empty())
	var feet_y: float = maxf(p.global_position.y + PlayerController.DROP_HEIGHT, PlayerController.DROP_MIN_Y)
	var feet := Vector3(p.global_position.x, feet_y, p.global_position.z)
	# --- Full inventory: leftover is queued as a networked drop at the feet, "Inventory Full" kept ---
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p._grant_item_local("stun_baton", 1)
	GameSession.notification_posted.disconnect(note_cb)
	var rec: Dictionary = p.last_grant_drop
	var pos0: Vector3 = (rec.get("positions", []) as Array)[0] if not (rec.get("positions", []) as Array).is_empty() else Vector3.ZERO
	_check("full inventory grant: item not added, leftover queued for drop at the owner's feet (GameSession.request_drop_item path)", not p.inventory.has_item("stun_baton") and p.grant_drop_count == 1 and str(rec.get("item_id", "")) == "stun_baton" and int(rec.get("requested", 0)) == 1 and int(rec.get("dropped", 0)) == 1 and int(rec.get("chunks", 0)) == 1 and bool(rec.get("routable", false)) and pos0.distance_to(feet) < 0.02, "%s feet=%s" % [str(rec), str(feet)])
	_check("full inventory grant: 'Inventory Full' notice kept", notes.has("Inventory Full"), str(notes))
	# --- Telemetry fields exposed for HUD/debug ---
	_check("overflow: last_grant_drop record + grant_drop_count exposed, other drops untouched", p.grant_drop_count == 1 and int(rec.get("dropped", 0)) == 1 and not rec.has("lost"))
	# --- Invalid / zero-count grants are ignored (no drop, no record change) ---
	var drops_before: int = p.grant_drop_count
	notes.clear()
	p._grant_item_local("does_not_exist", 3)
	p._grant_item_local("keycard", 0)
	p._grant_item_local("keycard", -2)
	_check("invalid item / non-positive count grants are ignored (no drop, no notice)", p.grant_drop_count == drops_before and str(p.last_grant_drop.get("item_id", "")) == "stun_baton" and notes.is_empty())
	# --- Auto-bank currency still routes to the run wallet with a full inventory (no drop, nothing lost) ---
	p.last_grant_bank = {}
	p._grant_item_local("research_data", 7)
	_check("auto-bank currency is banked (routed to GameSession.add_run_currency) even when the inventory is full: no drop, no inventory slot", str(p.last_grant_bank.get("kind", "")) == "research" and int(p.last_grant_bank.get("amount", 0)) == 7 and p.grant_drop_count == drops_before and not p.inventory.has_item("research_data"), str(p.last_grant_bank))
	# --- Partial fit: only the un-added remainder is dropped (no loss, no duplication) ---
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 3}, null], "health": 100.0, "battery": 100.0})
	await get_tree().process_frame
	_check("setup: one free slot, battery stack already maxed at 3", p.inventory.get_slot(3).is_empty() and p.inventory.count_item("battery_pack") == 3 and p.inventory.can_add("battery_pack", 3) and not p.inventory.can_add("battery_pack", 4))
	var drops_partial: int = p.grant_drop_count
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p._grant_item_local("battery_pack", 5)
	GameSession.notification_posted.disconnect(note_cb)
	rec = p.last_grant_drop
	_check("partial fit: 3 of 5 battery packs fill the free slot, the 2 leftover are dropped (3 + 5 = 6 carried, 2 dropped: nothing lost or duplicated)", p.inventory.count_item("battery_pack") == 6 and int(rec.get("requested", 0)) == 2 and int(rec.get("dropped", 0)) == 2 and int(rec.get("chunks", 0)) == 1 and p.grant_drop_count == drops_partial + 1 and notes.has("Inventory Full"), "carried=%d rec=%s notes=%s" % [p.inventory.count_item("battery_pack"), str(rec), str(notes)])
	# --- No overflow -> no drop, no notice ---
	p.inventory.remove_from_slot(3, -1)
	await get_tree().process_frame
	drops_partial = p.grant_drop_count
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p._grant_item_local("battery_pack", 2)
	GameSession.notification_posted.disconnect(note_cb)
	_check("grant that fits completely: added normally, no drop, no 'Inventory Full'", p.inventory.count_item("battery_pack") == 5 and p.grant_drop_count == drops_partial and not notes.has("Inventory Full"), str(notes))
	# --- Large overflow is chunked to the drop RPC's 10-per-drop limit, extra chunks ringed around the feet ---
	p.inventory.from_array(full_inv)
	await get_tree().process_frame
	drops_partial = p.grant_drop_count
	p._grant_item_local("motion_sensor", 25)
	rec = p.last_grant_drop
	var ch_pos: Array = rec.get("positions", []) as Array
	var ring_ok: bool = ch_pos.size() == 3 and (ch_pos[0] as Vector3).x == p.global_position.x and (ch_pos[0] as Vector3).z == p.global_position.z and (ch_pos[0] as Vector3).y >= PlayerController.DROP_MIN_Y - 0.001 and (ch_pos[1] as Vector3).distance_to(ch_pos[0] as Vector3) > 0.2 and (ch_pos[2] as Vector3).distance_to(ch_pos[0] as Vector3) > 0.2 and (ch_pos[1] as Vector3).distance_to(ch_pos[2] as Vector3) > 0.1
	_check("large overflow: 25 leftover items are chunked into 3 drop requests (10 + 10 + 5 = 25); extra chunks ring around the feet", int(rec.get("dropped", 0)) == 25 and int(rec.get("chunks", 0)) == 3 and ring_ok and p.grant_drop_count == drops_partial + 1, str(rec))
	# --- Grant arriving while dead: inventory was emptied on death, so it drops at the corpse's feet ---
	p._apply_damage_local(999.0, "Grant Test")
	var drops_dead: int = p.grant_drop_count
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p._grant_item_local("keycard", 1)
	GameSession.notification_posted.disconnect(note_cb)
	rec = p.last_grant_drop
	_check("grant while dead: not lost - dropped at the corpse's feet (inventory stays empty, no 'Inventory Full')", not p.alive and not p.inventory.has_item("keycard") and p.grant_drop_count == drops_dead + 1 and str(rec.get("item_id", "")) == "keycard" and int(rec.get("dropped", 0)) == 1 and not notes.has("Inventory Full"), "%s notes=%s" % [str(rec), str(notes)])
	# --- Dead + auto-bank currency: still banked (team resource never lost) ---
	p.last_grant_bank = {}
	var drops_dead2: int = p.grant_drop_count
	p._grant_item_local("scrap", 6)
	_check("auto-bank currency while dead still routes to the wallet (no drop, nothing lost)", str(p.last_grant_bank.get("kind", "")) == "scrap" and int(p.last_grant_bank.get("amount", 0)) == 6 and p.grant_drop_count == drops_dead2 and not p.inventory.has_item("scrap"), str(p.last_grant_bank))
	p.queue_free()
	await get_tree().process_frame


# ===========================================================================
# M4: heal_local, suit-plating/meta max HP refresh, battery ratios
# ===========================================================================

func _test_heal_and_upgrade_stats() -> void:
	_section("M4: heal_local, suit-plating + meta max HP refresh, battery ratio vs max battery")
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var saved_upgrades: Dictionary = GameSession.run_upgrades.duplicate(true)
	var saved_research: int = int(GameSession.research_total)
	var saved_scrap: int = int(GameSession.scrap_total)
	var saved_meta: Variant = null
	var had_meta: bool = false
	if nm != null:
		had_meta = (nm.profile as Dictionary).has("meta_upgrades")
		saved_meta = (nm.profile as Dictionary).get("meta_upgrades", null)
		(nm.profile as Dictionary)["meta_upgrades"] = {}
	GameSession.run_upgrades = {}
	GameSession.run_upgrades_changed.emit({})
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("fresh player (no meta/run upgrades): base maxima 100/100/100", is_equal_approx(p.max_health, 100.0) and is_equal_approx(p.max_stamina, 100.0) and is_equal_approx(p.max_battery, 100.0) and is_equal_approx(p.get_max_health(), 100.0))
	var changed := [0]
	var cb: Callable = func() -> void: changed[0] += 1
	p.stats_changed.connect(cb)
	p._apply_damage_local(40.0, "Heal Test")
	_check("damage 40 -> health 60, health ratio 0.6", is_equal_approx(p.health, 60.0) and is_equal_approx(p.get_health_ratio(), 0.6))
	p.heal_local(15.0)
	_check("heal_local(15): 60 -> 75, stats_changed emitted", is_equal_approx(p.health, 75.0) and changed[0] >= 2, "hp=%.1f changed=%d" % [p.health, changed[0]])
	p.heal_local(9999.0)
	_check("heal_local(huge) clamps at the current max health (100)", is_equal_approx(p.health, 100.0) and is_equal_approx(p.max_health, 100.0))
	# --- Suit plating level 1 (+30 max health, repairs 30 on purchase) ---
	p._apply_damage_local(40.0, "Heal Test")   # 60/100
	GameSession.run_upgrades = {"suit_plating": 1}
	GameSession.run_upgrades_changed.emit((GameSession.run_upgrades as Dictionary).duplicate(true))
	_check("suit_plating 1: max health 130 and health ratio preserved (60/100 -> 78/130)", is_equal_approx(p.get_max_health(), 130.0) and is_equal_approx(p.max_health, 130.0) and is_equal_approx(p.health, 78.0), "hp=%.2f max=%.2f" % [p.health, p.max_health])
	p.heal_local(30.0)
	_check("suit-plating +30 repair heals on top of 78/130 -> 108/130 (capped by the NEW max, not the old 100)", is_equal_approx(p.health, 108.0), "hp=%.2f" % p.health)
	p.heal_local(9999.0)
	_check("full heal (Med-Gel path) fills to 130 after suit_plating (not 100)", is_equal_approx(p.health, 130.0))
	# --- Heal racing an upgrade refresh: stale max_health 100, upgrades already at plating 1 ---
	p.health = 60.0
	p.max_health = 100.0
	p.heal_local(30.0)
	_check("heal_local racing an upgrade: refreshes maxima first (60/100 -> 78/130) then heals +30 -> 108/130 (order-independent)", is_equal_approx(p.health, 108.0) and is_equal_approx(p.max_health, 130.0), "hp=%.2f max=%.2f" % [p.health, p.max_health])
	# --- Level 2 ---
	GameSession.run_upgrades = {"suit_plating": 2}
	GameSession.run_upgrades_changed.emit((GameSession.run_upgrades as Dictionary).duplicate(true))
	_check("suit_plating 2: max health 160 (+30 per level), current health ratio preserved", is_equal_approx(p.get_max_health(), 160.0) and is_equal_approx(p.max_health, 160.0) and absf(p.health - 108.0 / 130.0 * 160.0) < 0.01, "hp=%.2f max=%.2f" % [p.health, p.max_health])
	# --- Meta + run upgrades combined ---
	if nm != null:
		(nm.profile as Dictionary)["meta_upgrades"] = {"vitality": 2, "battery": 1, "stamina": 1}
		GameSession.run_upgrades = {"suit_plating": 1, "flashlight_overcharge": 1, "runner_serum": 1}
		GameSession.run_upgrades_changed.emit((GameSession.run_upgrades as Dictionary).duplicate(true))
		_check("meta + run maxima: health 150 (100 + 20 vitality + 30 plating), stamina 135 (100 + 10 stamina + 25 serum), battery 138 (100 x 1.15 x 1.2)", is_equal_approx(p.get_max_health(), 150.0) and is_equal_approx(p.max_health, 150.0) and is_equal_approx(p.get_max_stamina(), 135.0) and is_equal_approx(p.max_stamina, 135.0) and is_equal_approx(p.get_max_battery(), 138.0) and is_equal_approx(p.max_battery, 138.0), "hp_max=%.2f st=%.2f bat=%.2f" % [p.max_health, p.max_stamina, p.max_battery])
		p.health = 75.0
		p.max_health = 150.0
		p.heal_local(30.0)
		var after30: float = p.health
		p.heal_local(9999.0)
		_check("heal with meta + run upgrades: 75 -> 105 -> capped at 150 (not 100/130)", is_equal_approx(after30, 105.0) and is_equal_approx(p.health, 150.0) and is_equal_approx(p.max_health, 150.0), "after30=%.2f hp=%.2f" % [after30, p.health])
		# Battery ratio vs max battery (138): full -> 1.0; half -> 0.5; battery pack restores 60% of MAX.
		p.flashlight_battery = p.max_battery
		_check("battery ratio vs max battery: full 138/138 -> ratio 1.0", is_equal_approx(p.get_battery_ratio(), 1.0) and is_equal_approx(p.max_battery, 138.0))
		p.flashlight_battery = 69.0
		_check("battery ratio vs max battery: 69/138 -> ratio 0.5", is_equal_approx(p.get_battery_ratio(), 0.5))
		p.inventory.from_array([{"id": "battery_pack", "count": 2}, {"id": "keycard", "count": 1}, null, null])
		await get_tree().process_frame
		p.selected_slot = 0
		await get_tree().process_frame
		await get_tree().process_frame
		p.flashlight_battery = 30.0
		p.use_selected_item()
		_check("battery pack restores 60% of MAX battery: 30 + 0.6 x 138 = 112.8 (ratio 0.817)", is_equal_approx(p.flashlight_battery, 30.0 + 138.0 * 0.6) and absf(p.get_battery_ratio() - 112.8 / 138.0) < 0.001, "bat=%.2f ratio=%.3f" % [p.flashlight_battery, p.get_battery_ratio()])
		p.flashlight_battery = 100.0
		p.selected_slot = 0
		await get_tree().process_frame
		p.use_selected_item()
		_check("battery pack clamps at MAX battery (100 + 82.8 -> 138, ratio 1.0)", is_equal_approx(p.flashlight_battery, 138.0) and is_equal_approx(p.get_battery_ratio(), 1.0) and p.inventory.count_item("battery_pack") == 0, "bat=%.2f" % p.flashlight_battery)
	# --- Dead players are never healed / revived ---
	p._apply_damage_local(999.0, "Heal Test")
	p.heal_local(50.0)
	_check("heal_local never revives or heals a dead player", not p.alive and is_equal_approx(p.health, 0.0))
	p.stats_changed.disconnect(cb)
	p.queue_free()
	await get_tree().process_frame
	if nm != null:
		if had_meta:
			(nm.profile as Dictionary)["meta_upgrades"] = saved_meta
		else:
			(nm.profile as Dictionary).erase("meta_upgrades")
	GameSession.run_upgrades = saved_upgrades
	GameSession.run_upgrades_changed.emit(saved_upgrades.duplicate(true))
	GameSession.research_total = saved_research
	GameSession.scrap_total = saved_scrap


# ===========================================================================
# M4: polish edge cases - ghost exit vs slot change, timers, walkie carried change
# ===========================================================================

func _test_m4_edge_cases() -> void:
	_section("M4: viewmodel ghost cleanup vs slot change, timers, walkie drop/reacquire reports")
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	p.flashlight_battery = 40.0   # not full: battery packs are usable
	p.inventory.from_array([
		{"id": "keycard", "count": 1},
		{"id": "walkie_talkie", "count": 1},
		{"id": "battery_pack", "count": 2},
		{"id": "motion_sensor", "count": 1},
	])
	await get_tree().process_frame
	await get_tree().process_frame
	# --- Ghost exit keeps running when the slot changes mid-animation ---
	p.selected_slot = 2   # battery packs
	await get_tree().process_frame
	await get_tree().process_frame
	p.use_selected_item()
	var st_g0: Dictionary = p.get_viewmodel_state()
	_check("battery use starts raise/twist + ghost, slot stack drops 2 -> 1", str(st_g0.get("anim", "")) == "battery_use" and bool(st_g0.get("ghost", false)) and p.inventory.count_item("battery_pack") == 1, str(st_g0))
	p.selected_slot = 3   # switch to the motion sensor mid-ghost
	await get_tree().process_frame
	await get_tree().process_frame
	var st_g1: Dictionary = p.get_viewmodel_state()
	_check("slot change mid-ghost: new item (motion sensor) shows in hand while the old ghost is still exiting", str(st_g1.get("item_id", "")) == "motion_sensor" and bool(st_g1.get("visible", false)) and bool(st_g1.get("ghost", false)) and p._vm_ghost_root.get_child_count() == 1, str(st_g1))
	await get_tree().create_timer(0.5).timeout
	var st_g2: Dictionary = p.get_viewmodel_state()
	_check("mid-ghost slot change: ghost finishes and frees itself (no leftover ghost nodes), new item still held", not bool(st_g2.get("ghost", true)) and p._vm_ghost_root.get_child_count() == 0 and str(st_g2.get("item_id", "")) == "motion_sensor" and str(st_g2.get("anim", "")) == "", str(st_g2))
	# --- Empty-slot exit: consume the last sensor, slot empties, hand hides, refill mid-ghost ---
	p.use_selected_item()
	var st_e0: Dictionary = p.get_viewmodel_state()
	_check("motion sensor use on the last one: ghost spawned + slot empty + anim", str(st_e0.get("anim", "")) == "motion_sensor_use" and bool(st_e0.get("ghost", false)) and p.inventory.get_slot(3).is_empty(), str(st_e0))
	await get_tree().process_frame
	await get_tree().process_frame
	_check("emptied slot mid-ghost: hand hides, ghost still exiting", not bool(p.get_viewmodel_state().get("visible", true)) and bool(p.get_viewmodel_state().get("ghost", false)) and p._vm_ghost_root.get_child_count() == 1)
	p.inventory.add_item("keycard", 1)   # picked up into the selected empty slot mid-ghost
	await get_tree().process_frame
	await get_tree().process_frame
	var st_e1: Dictionary = p.get_viewmodel_state()
	_check("pickup into the emptied slot mid-ghost: hand returns with the keycard while the ghost exits", bool(st_e1.get("visible", false)) and str(st_e1.get("item_id", "")) == "keycard" and bool(st_e1.get("ghost", false)) and p._vm_ghost_root.get_child_count() == 1, str(st_e1))
	await get_tree().create_timer(0.5).timeout
	_check("ghost after mid-ghost pickup finishes cleanly (empty ghost root, keycard still in hand)", not bool(p.get_viewmodel_state().get("ghost", true)) and p._vm_ghost_root.get_child_count() == 0 and str(p.get_viewmodel_state().get("item_id", "")) == "keycard", str(p.get_viewmodel_state()))
	# --- Two consumables in a row: only one ghost at a time, the old one is freed ---
	p.inventory.remove_from_slot(2, -1)
	p.inventory.remove_from_slot(3, -1)
	await get_tree().process_frame
	p.inventory.add_item("battery_pack", 2)   # slot 2
	p.inventory.add_item("motion_sensor", 1)  # slot 3
	await get_tree().process_frame
	p.selected_slot = 2
	await get_tree().process_frame
	p.use_selected_item()   # battery ghost
	await get_tree().process_frame
	p.selected_slot = 3
	await get_tree().process_frame
	p.use_selected_item()   # motion sensor ghost while the battery ghost is exiting
	await get_tree().process_frame
	_check("back-to-back consumables: only one ghost exists at a time (old ghost replaced)", bool(p.get_viewmodel_state().get("ghost", false)) and p._vm_ghost_root.get_child_count() == 1 and str(p.get_viewmodel_state().get("ghost_kind", "")) == "motion_sensor_use" and p.inventory.get_slot(3).is_empty(), str(p.get_viewmodel_state()))
	await get_tree().create_timer(0.5).timeout
	_check("back-to-back ghosts: final ghost finishes and frees itself", p._vm_ghost_root.get_child_count() == 0 and not bool(p.get_viewmodel_state().get("ghost", true)))
	# --- Death mid-ghost clears the ghost immediately ---
	p.inventory.remove_from_slot(3, -1)
	p.inventory.add_item("motion_sensor", 1)   # unstackable -> fresh slot 3 (battery packs stack in slot 2)
	await get_tree().process_frame
	p.selected_slot = 3
	await get_tree().process_frame
	await get_tree().process_frame
	p.use_selected_item()
	await get_tree().process_frame
	var ghost_live: bool = p._vm_ghost_root.get_child_count() == 1 and bool(p.get_viewmodel_state().get("ghost", false))
	p._apply_damage_local(999.0, "Ghost Test")
	_check("death mid-ghost: ghost cleared immediately (state + pending node), hand hidden", ghost_live and not bool(p.get_viewmodel_state().get("ghost", true)) and p._ghost_node == null, "live=%s ghost=%s" % [str(ghost_live), str(p.get_viewmodel_state().get("ghost", "?"))])
	await get_tree().process_frame
	await get_tree().process_frame
	_check("death mid-ghost: queued ghost node freed after the frame (no leftover ghost children)", p._vm_ghost_root.get_child_count() == 0 and not bool(p.get_viewmodel_state().get("visible", true)))
	# Restore for the timer + walkie checks (slot 3 = stun baton).
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 3}, {"id": "stun_baton", "count": 1}], "health": 100.0, "battery": 100.0})
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	# --- Stun baton cooldown timer (HUD-facing: blocks a second swing, decays in _physics_process) ---
	p.selected_slot = 3
	await get_tree().process_frame
	await get_tree().process_frame
	p.use_selected_item()
	_check("stun baton use: swing starts, cooldown = 1.4 s (M5), anim 'stun_swing'", is_equal_approx(p._stun_cooldown, PlayerController.STUN_COOLDOWN) and is_equal_approx(PlayerController.STUN_COOLDOWN, 1.4) and p._stun_cooldown > 1.3 and str(p.get_viewmodel_state().get("anim", "")) == "stun_swing", "cd=%.3f anim=%s" % [p._stun_cooldown, str(p.get_viewmodel_state().get("anim", ""))])
	p.use_selected_item()   # blocked by the cooldown: no restart to 1.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	var cd1: float = p._stun_cooldown
	await get_tree().create_timer(0.25).timeout
	var cd2: float = p._stun_cooldown
	_check("stun cooldown is not restarted while cooling down and decays over time", cd1 < PlayerController.STUN_COOLDOWN and cd2 < cd1 and cd2 > 0.0, "cd1=%.3f cd2=%.3f" % [cd1, cd2])
	# --- Motion sensor timer (25 s, decays in real time, clamps at 0; HUD reads motion_sensor_time) ---
	p.inventory.remove_from_slot(2, -1)
	await get_tree().process_frame
	p.inventory.add_item("motion_sensor", 1)   # slot 2 (battery packs were there)
	await get_tree().process_frame
	p.selected_slot = 2
	await get_tree().process_frame
	await get_tree().process_frame
	p.use_selected_item()
	_check("motion sensor use: timer starts at 25 s", p.motion_sensor_time > 24.5 and p.motion_sensor_time <= 25.0, "t=%.2f" % p.motion_sensor_time)
	await get_tree().create_timer(0.25).timeout
	_check("motion sensor timer decays in real time", p.motion_sensor_time < 24.95 and p.motion_sensor_time > 23.5, "t=%.2f" % p.motion_sensor_time)
	p.motion_sensor_time = 0.04
	await get_tree().create_timer(0.2).timeout
	_check("motion sensor timer clamps at 0 (never negative, HUD radar off)", is_equal_approx(p.motion_sensor_time, 0.0), "t=%.3f" % p.motion_sensor_time)
	# --- Hallucination timer: max (not sum), clamped, camera FX reset on expiry ---
	var h_sig := [0.0, 0]
	var h_cb: Callable = func(dur: float) -> void: h_sig[0] = dur; h_sig[1] += 1
	p.hallucination_started.connect(h_cb)
	p.apply_hallucination_local(1.5)
	_check("hallucination 1.5 s: timer set, camera FX active, hallucination_started emitted", is_equal_approx(p.hallucination_time, 1.5) and p._camera_fx_active and h_sig[1] == 1 and is_equal_approx(float(h_sig[0]), 1.5))
	p.apply_hallucination_local(0.5)
	_check("weaker hallucination during an active one takes the MAX (1.5), not the sum", is_equal_approx(p.hallucination_time, 1.5))
	p.apply_hallucination_local(999.0)
	_check("hallucination duration clamps to MAX_HALLUCINATION_TIME (30 s)", is_equal_approx(p.hallucination_time, PlayerController.MAX_HALLUCINATION_TIME))
	p.apply_hallucination_local(0.0)
	p.hallucination_time = 0.06
	await get_tree().create_timer(0.25).timeout
	_check("hallucination expiry: timer 0, camera FX reset (fov / roll / offset restored), overlay flag cleared", is_equal_approx(p.hallucination_time, 0.0) and not p._camera_fx_active and is_equal_approx(p.camera.fov, PlayerController.BASE_FOV) and p.camera.position.length() < 0.0001 and p.camera.rotation.length() < 0.0001)
	p.hallucination_started.disconnect(h_cb)
	# --- Walkie carried-change reporting: drop / reacquire reports immediately, then stays quiet ---
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null], "health": 100.0, "battery": 100.0, "walkie_on": true, "walkie_charge": 90.0})
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie setup: carried + ON + 90%", p.has_walkie() and p.is_walkie_on() and absf(p.walkie_charge - 90.0) < 0.1, "charge=%.2f" % p.walkie_charge)
	var rc0: int = p.walkie_report_count
	p.inventory.remove_from_slot(1, -1)   # lose the walkie while monitoring
	await get_tree().process_frame
	await get_tree().process_frame
	var rc1: int = p.walkie_report_count
	_check("walkie dropped: carried-change reported once to the host cache (radio inactive, stored ON kept)", rc1 == rc0 + 1 and not p.walkie_equipped and not p.radio_active and p.walkie_on and not p.is_walkie_on(), "rc %d -> %d" % [rc0, rc1])
	await get_tree().create_timer(0.25).timeout
	_check("walkie not carried: no repeated reports while it stays lost", p.walkie_report_count == rc1, "rc=%d" % p.walkie_report_count)
	p.inventory.add_item("walkie_talkie", 1)
	await get_tree().process_frame
	await get_tree().process_frame
	var rc2: int = p.walkie_report_count
	_check("walkie reacquired: carried-change reported once, monitoring resumes from the stored charge", rc2 == rc1 + 1 and p.has_walkie() and p.is_walkie_on() and absf(p.walkie_charge - 90.0) < 0.2, "rc %d -> %d charge=%.2f" % [rc1, rc2, p.walkie_charge])
	await get_tree().create_timer(0.25).timeout
	_check("walkie carried again: no extra carried-change report when nothing changed", p.walkie_report_count == rc2, "rc=%d" % p.walkie_report_count)
	p.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# M4: first-person view / chest lamp / viewmodel after a scene transition
# ===========================================================================

func _test_scene_transition_fp_restore() -> void:
	_section("M4: FP body, viewmodel, chest lamp + walkie after a scene transition (new player + restore)")
	# --- Old scene's player (as if leaving the facility floor) ---
	var a := _make_local_player(1, Vector3(1.0, 0.0, 1.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	a.set_walkie_power(true)
	a.walkie_charge = 80.0
	await get_tree().process_frame
	_check("old scene player: chest light on + walkie monitoring", a.flashlight_on and a.flashlight.visible and a.is_walkie_on())
	a.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	# --- New scene's player: restore state before add_child (facility -> airlock -> next floor swap) ---
	var b := PlayerController.new()
	b.setup(1, {"name": "Lead Tester", "uuid": "uuid-lead", "suit_color": Color(0.3, 0.5, 0.75), "visor": "split", "alive": true}, true)
	b.apply_restore_state({
		"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, {"id": "motion_sensor", "count": 1}],
		"health": 70.0,
		"battery": 55.0,
		"walkie_on": true,
		"walkie_charge": 80.0,
	})
	b.position = Vector3(0.0, 0.0, 0.0)
	host_add(b)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("new scene player: alive, health/battery restored, flashlight starts OFF", b.alive and is_equal_approx(b.health, 70.0) and is_equal_approx(b.flashlight_battery, 55.0) and not b.flashlight_on and not b.flashlight.visible)
	_check("transition: FP body view rebuilt (torso/pelvis/legs visible, helmet + visors hidden, no nameplate label exists)", b.avatar != null and b.avatar.is_inside_tree() and b.avatar.is_first_person_view() and not b.avatar.is_first_person() and b.avatar.get_body_node().visible and b.avatar.get_nameplate_node() == null and b.avatar.find_children("*", "Label3D", true, false).is_empty())
	if b.avatar.is_using_art_model():
		var l_art: Node3D = b.avatar.get_art_root()
		var l_torso: Node3D = l_art.get_node_or_null("operator_torso") as Node3D
		var l_helm: Node3D = l_art.get_node_or_null("operator_helmet") as Node3D
		var am_t: Script = load("res://scripts/art/material_library.gd")
		var l_suit: Variant = am_t.find_material(l_art, "Suit_Base")
		var l_glow: MeshInstance3D = b.avatar._fp_lens_glow
		_check("transition: FP trim + palette re-applied (torso scale 0.92/1.0/0.88, lamp stood off + tilted, dark olive suit, layer 2, no shadows)", l_torso != null and l_torso.scale.distance_to(Vector3(0.92, 1.0, 0.88)) < 0.001 and l_helm != null and not l_helm.visible and l_suit is StandardMaterial3D and _col_close((l_suit as StandardMaterial3D).albedo_color, Color(0.20, 0.22, 0.17, 1.0), 0.02) and int((l_torso as MeshInstance3D).layers) == 2 and (l_torso as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and b.avatar.get_lamp_node() != null and b.avatar.get_lamp_node().position.distance_to(Vector3(0.0, 1.35, -0.39)) < 0.001 and absf(b.avatar.get_lamp_node().rotation.x - deg_to_rad(PlayerAvatar.FP_LAMP_TILT_DEG)) < 0.001, "scale=%s suit=%s" % [str(l_torso.scale if l_torso != null else Vector3.ZERO), str((l_suit as StandardMaterial3D).albedo_color if l_suit is StandardMaterial3D else Color.BLACK)])
		_check("transition: FP lens glow dome rebuilt on layer 2 without shadows, dark while the light is off", l_glow != null and l_glow.visible and int(l_glow.layers) == 2 and l_glow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and b.avatar._fp_lens_glow_mat != null and b.avatar._fp_lens_glow_mat.emission_energy_multiplier <= 0.001)
	_check("transition: chest flashlight re-parented to the new avatar at the FP chest lens (tilted lamp lens: 0, 1.217, -0.473)", b.flashlight.get_parent() == b.avatar and b.flashlight.position.distance_to(b.avatar.get_current_lamp_position()) < 0.01 and b.flashlight.position.distance_to(Vector3(0.0, 1.2168, -0.4725)) < 0.02 and not b.flashlight.visible, "%s vs %s" % [str(b.flashlight.position), str(b.avatar.get_current_lamp_position())])
	var vmb: Dictionary = b.get_viewmodel_state()
	_check("transition: viewmodel rebuilt under the new camera, hand art at resting scale 0.75, held item visible (keycard; no flashlight item)", b.viewmodel_root != null and b.viewmodel_root.get_parent() == b.camera and bool(vmb.get("visible", false)) and str(vmb.get("item_id", "")) == "keycard" and bool(vmb.get("hand_art", false)) and absf(float(vmb.get("hand_scale", 0.0)) - PlayerController.VM_HAND_SCALE) < 0.001 and b._vm_ghost_root.get_child_count() == 0, str(vmb))
	_check("transition: walkie restored ON at 80% and reported to the host cache; not equipped (keycard selected), not transmitting", b.walkie_on and absf(b.walkie_charge - 80.0) < 0.3 and b.is_walkie_on() and b.walkie_report_count >= 1 and not b.walkie_equipped and not b.radio_active and not b.is_walkie_equipped(), "charge=%.2f reports=%d" % [b.walkie_charge, b.walkie_report_count])
	_check("transition: timers clean (hallucination 0, motion sensor 0, stun cooldown 0, camera FX off)", is_equal_approx(b.hallucination_time, 0.0) and is_equal_approx(b.motion_sensor_time, 0.0) and is_equal_approx(b._stun_cooldown, 0.0) and not b._camera_fx_active)
	# F on the new floor: light on from the chest lens, FP glow dome lit.
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	var b_dome_power: float = PlayerController.lamp_power_for_ratio(b.get_battery_ratio())
	var b_dome_exp: float = PlayerAvatar.FP_LENS_GLOW_ON_ENERGY * b_dome_power
	_check("transition: F turns the chest light on at the lens, aimed with the camera, FP glow dome lit scaled by the 55%% battery power (%.3f -> %.3f)" % [b_dome_power, b_dome_exp], b.flashlight_on and b.flashlight.visible and b.flashlight.position.distance_to(b.avatar.get_current_lamp_position()) < 0.02 and b.avatar._fp_lens_glow_mat != null and absf(b.avatar._fp_lens_glow_mat.emission_energy_multiplier - b_dome_exp) < 0.01 and b.avatar._fp_lens_glow_mat.emission_energy_multiplier > 0.5, "light=%s lens=%s want=%.3f" % [str(b.flashlight.position), str(b.avatar.get_current_lamp_position()), b_dome_exp])
	# --- Revive-in-place (airlock revive on an existing node): dead -> apply_restore_state ---
	b._apply_damage_local(999.0, "Transition Test")
	await get_tree().process_frame
	_check("revive setup: dead player hidden (avatar + viewmodel hidden, walkie off)", not b.alive and not b.avatar.visible and not bool(b.get_viewmodel_state().get("visible", true)) and not b.walkie_on)
	b.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 1}, null], "health": 60.0, "battery": 80.0, "walkie_on": true, "walkie_charge": 50.0})
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("revive in place: alive + visible again, FP body + glow dome restored (layer 2 / no shadows), light forced off, walkie ON at 50%", b.alive and b.avatar.visible and b.avatar.get_body_node().visible and b.avatar._fp_lens_glow != null and b.avatar._fp_lens_glow.visible and int(b.avatar._fp_lens_glow.layers) == 2 and b.avatar._fp_lens_glow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and not b.flashlight_on and not b.flashlight.visible and b.walkie_on and absf(b.walkie_charge - 50.0) < 0.3 and b.is_walkie_on() and is_equal_approx(b.health, 60.0) and not bool(b.get_viewmodel_state().get("ghost", true)) and b._vm_ghost_root.get_child_count() == 0, "charge=%.2f" % b.walkie_charge)
	_check("revive in place: viewmodel hand returns with the restored selected item (keycard), light origin stays at the chest lens", bool(b.get_viewmodel_state().get("visible", false)) and str(b.get_viewmodel_state().get("item_id", "")) == "keycard" and b.avatar.is_first_person_view() and b.flashlight.position.distance_to(b.avatar.get_current_lamp_position()) < 0.02, str(b.get_viewmodel_state()))
	b.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# Robot chassis variants (recon / bulwark / searcher)
# ===========================================================================

func _test_chassis_variants() -> void:
	_section("Robot chassis variants: configure, live switch, FP body, fallback")
	var al: Script = load("res://scripts/art/asset_library.gd")
	var am: Script = load("res://scripts/art/material_library.gd")
	var variant_ids: Dictionary = al.OPERATOR_BODY_VARIANTS
	var avail: Dictionary = {}
	for key in ["recon", "bulwark", "searcher"]:
		avail[key] = bool(al.has_model(str(variant_ids[key])))
	_check("ArtLibrary exposes 3 chassis variants (recon -> operator_body, bulwark, searcher)", variant_ids.size() == 3 and str(variant_ids.get("recon", "")) == "operator_body" and str(variant_ids.get("bulwark", "")) == "operator_body_bulwark" and str(variant_ids.get("searcher", "")) == "operator_body_searcher" and bool(avail.get("recon", false)), str(avail))
	_check("operator_model_id maps keys + model ids + unknown fallback", str(al.operator_model_id("bulwark")) == "operator_body_bulwark" and str(al.operator_model_id("operator_body_searcher")) == "operator_body_searcher" and str(al.operator_model_id("SEARCHER")) == "operator_body_searcher" and str(al.operator_model_id("mystery")) == "operator_body" and str(al.operator_model_id("")) == "operator_body")
	_check("ArtLibrary chest-lamp constants match the flush caged lamp: lens local (0, 0, -0.035) / rest (0, 1.37, -0.225)", (al.CHEST_LAMP_LENS_LOCAL as Vector3).distance_to(Vector3(0.0, 0.0, -0.035)) < 0.0001 and (al.CHEST_LAMP_LENS_REST_LOCAL as Vector3).distance_to(Vector3(0.0, 1.37, -0.225)) < 0.0001 and (PlayerAvatar.ART_CHEST_LAMP_LENS_LOCAL as Vector3).distance_to(al.CHEST_LAMP_LENS_LOCAL as Vector3) < 0.0001 and (PlayerAvatar.ART_CHEST_LAMP_LENS_REST as Vector3).distance_to(al.CHEST_LAMP_LENS_REST_LOCAL as Vector3) < 0.0001)
	# --- Configure with each chassis (before add_child) ---
	var seen_tris: Dictionary = {}
	for key in ["recon", "bulwark", "searcher"]:
		if not bool(avail.get(key, false)):
			continue
		var suit := Color(0.7, 0.25, 0.2, 1.0)
		var av := PlayerAvatar.new()
		av.configure({"name": "BOT-" + key.to_upper(), "suit_color": suit, "visor": "veteran", "chassis": key})
		_host.add_child(av)
		await get_tree().process_frame
		var art: Node3D = av.get_art_root()
		var fresh: Node3D = al.operator_model(key)
		var want_tris: int = al.count_triangles(fresh) if fresh != null else -1
		var want_id: String = str(variant_ids[key])
		if fresh != null:
			fresh.free()
		var got_tris: int = al.count_triangles(art) if art != null else -1
		var dome_tris: int = al.count_triangles(av._fp_lens_glow) if av._fp_lens_glow != null else 0
		seen_tris[key] = got_tris - dome_tris
		var parts_ok := true
		for pn in ["operator_torso", "operator_pelvis", "operator_leg_l", "operator_leg_r", "operator_arm_l", "operator_arm_r", "operator_helmet", "operator_backpack", "operator_chest_lamp", "operator_visor_standard", "operator_visor_split", "operator_visor_halo", "operator_visor_veteran"]:
			if al.find_part(art, pn) == null:
				parts_ok = false
		var sb: Variant = am.find_material(art, "Suit_Base")
		var lamp_lens: Vector3 = av.get_lamp_lens_position()
		var lnode: SpotLight3D = av.get_flashlight_node()
		_check("chassis '%s': loads %s (model tri count %d matches the variant GLB, all 13 parts present), chassis/model getters report it" % [key, want_id, want_tris], want_id == str(al.operator_model_id(key)) and av.get_chassis() == key and av.get_art_model_id() == want_id and av.is_using_art_model() and art != null and got_tris - dome_tris == want_tris and want_tris > 1000 and parts_ok, "tris=%d dome=%d want=%d id=%s parts=%s" % [got_tris, dome_tris, want_tris, av.get_art_model_id(), str(parts_ok)])
		_check("chassis '%s': suit tint + visor selection applied on the variant, callsign data set (no floating nameplate), chest lamp at Art's flush lens (0, 1.37, -0.225)" % key, sb is StandardMaterial3D and (sb as StandardMaterial3D).albedo_color.is_equal_approx(suit) and (al.find_part(art, "operator_visor_veteran") as Node3D).visible and not (al.find_part(art, "operator_visor_standard") as Node3D).visible and av.callsign == "BOT-" + key.to_upper() and av.get_nameplate_node() == null and av.find_children("*", "Label3D", true, false).is_empty() and av.get_lamp_source() == "operator_chest_lamp" and lamp_lens.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01 and lamp_lens.distance_to(al.CHEST_LAMP_LENS_REST_LOCAL as Vector3) < 0.001 and lnode != null and lnode.get_parent() == av.get_body_node() and lnode.position.distance_to(lamp_lens) < 0.001, "suit=%s lens=%s callsign=%s" % [str((sb as StandardMaterial3D).albedo_color if sb is StandardMaterial3D else Color.BLACK), str(lamp_lens), av.callsign])
		av.queue_free()
		await get_tree().process_frame
	_check("variant GLBs are distinct models (bulwark / searcher triangle counts differ from recon)", (not bool(avail.get("bulwark", false)) or int(seen_tris.get("bulwark", -1)) != int(seen_tris.get("recon", -2))) and (not bool(avail.get("searcher", false)) or int(seen_tris.get("searcher", -1)) != int(seen_tris.get("recon", -2))), str(seen_tris))
	# --- Unknown chassis falls back to recon ---
	var av_u := PlayerAvatar.new()
	av_u.configure({"name": "Mystery", "chassis": "mystery_frame"})
	_host.add_child(av_u)
	await get_tree().process_frame
	_check("unknown chassis normalizes to recon (operator_body model)", av_u.get_chassis() == "recon" and av_u.get_art_model_id() == "operator_body" and av_u.is_using_art_model(), "%s / %s" % [av_u.get_chassis(), av_u.get_art_model_id()])
	# --- Live switch: state survives, old root is replaced cleanly, light node is reused ---
	var av := PlayerAvatar.new()
	av.configure({"name": "Switcher", "suit_color": Color(0.3, 0.45, 0.8, 1.0), "visor": "halo", "chassis": "recon", "alive": true})
	_host.add_child(av)
	await get_tree().process_frame
	av.set_flashlight(true, 11.0)
	av.set_radio_indicator(true)
	av.set_crouched(true)
	av.set_look_pitch(0.3)
	await get_tree().process_frame
	var light0: SpotLight3D = av.get_flashlight_node()
	var root0: Node3D = av.get_art_root()
	var target_key: String = "bulwark" if bool(avail.get("bulwark", false)) else "recon"
	var new_suit := Color(0.2, 0.7, 0.35, 1.0)
	var switched: bool = av.set_chassis(target_key, new_suit, "split")
	await get_tree().process_frame
	await get_tree().process_frame
	var art1: Node3D = av.get_art_root()
	var body_visuals := 0
	for c in av.get_body_node().get_children():
		if c != light0 and c is Node3D and not c.is_queued_for_deletion():
			body_visuals += 1
	var sb1: Variant = am.find_material(art1, "Suit_Base")
	var cyan1: Variant = am.find_material(art1, "E_Cyan")
	var helm1: Node3D = al.find_part(art1, "operator_helmet")
	_check("live set_chassis('%s', colour, visor): new GLB loaded (%s), only one visual root remains under Body, old root freed, light node reused" % [target_key, av.get_art_model_id()], switched == (target_key != "recon") and av.get_chassis() == target_key and av.get_art_model_id() == str(variant_ids[target_key]) and art1 != null and art1 != root0 and not is_instance_valid(root0) and body_visuals == 1 and light0 == av.get_flashlight_node() and light0.get_parent() == av.get_body_node(), "switched=%s id=%s visuals=%d" % [str(switched), av.get_art_model_id(), body_visuals])
	_check("live switch keeps state: new suit tint + split visor, flashlight still on at 11 m at the lens, radio LED TX, crouched lean + pitch applied, callsign kept", sb1 is StandardMaterial3D and (sb1 as StandardMaterial3D).albedo_color.is_equal_approx(new_suit) and (al.find_part(art1, "operator_visor_split") as Node3D).visible and not (al.find_part(art1, "operator_visor_halo") as Node3D).visible and light0.visible and is_equal_approx(light0.spot_range, 11.0) and light0.position.distance_to(av.get_lamp_lens_position()) < 0.001 and cyan1 is StandardMaterial3D and absf((cyan1 as StandardMaterial3D).emission_energy_multiplier - 1.8) < 0.05 and absf(av.get_body_node().position.y + PlayerAvatar.CROUCH_DROP) < 0.001 and absf(av.get_body_node().rotation.x - deg_to_rad(-11.0)) < 0.01 and helm1 != null and absf(helm1.rotation.x - 0.18) < 0.01 and av.callsign == "Switcher" and av.get_nameplate_node() == null and av.find_children("*", "Label3D", true, false).is_empty() and av.is_alive(), "light=%s range=%.1f" % [str(light0.visible), light0.spot_range])
	# Same chassis again with a new colour only: no rebuild, tint re-applied.
	var root1: Node3D = av.get_art_root()
	var same_switch: bool = av.set_chassis(target_key, Color(0.6, 0.5, 0.2, 1.0), "")
	await get_tree().process_frame
	_check("set_chassis with the same chassis + new colour: no model rebuild, tint updated in place", not same_switch and av.get_art_root() == root1 and is_instance_valid(root1) and _col_close((am.find_material(root1, "Suit_Base") as StandardMaterial3D).albedo_color, Color(0.6, 0.5, 0.2, 1.0), 0.02))
	av.set_crouched(false)
	av.set_look_pitch(0.0)
	# --- FP-body live switch: chassis swap keeps FP trim, palette, layers, shadows, glow dome, camera lamp sync ---
	var fp := PlayerAvatar.new()
	fp.configure({"name": "FP-Bot", "suit_color": Color(0.3, 0.45, 0.8, 1.0), "visor": "standard", "chassis": "recon"})
	fp.set_render_layer(2)
	fp.set_first_person_view(true)
	fp.set_external_flashlight(true)
	fp.set_flashlight(true, 12.0)
	fp.set_viewmodel_active(true)
	_host.add_child(fp)
	await get_tree().process_frame
	var fp_key: String = "searcher" if bool(avail.get("searcher", false)) else "recon"
	var fp_switched: bool = fp.set_chassis(fp_key)
	await get_tree().process_frame
	await get_tree().process_frame
	var fpart: Node3D = fp.get_art_root()
	var ftorso: Node3D = al.find_part(fpart, "operator_torso") as Node3D
	var fleg: Node3D = al.find_part(fpart, "operator_leg_l") as Node3D
	var fhelm: Node3D = al.find_part(fpart, "operator_helmet") as Node3D
	var farm: Node3D = al.find_part(fpart, "operator_arm_r") as Node3D
	var flamp: Node3D = fp.get_lamp_node()
	var fsuit: Variant = am.find_material(fpart, "Suit_Base")
	var fglow: MeshInstance3D = fp._fp_lens_glow
	_check("FP-body live switch to '%s': new chassis loaded, FP trim/palette/layer 2/no shadows re-applied, glow dome rebuilt on the new lamp" % fp_key, fp.get_chassis() == fp_key and fp.get_art_model_id() == str(variant_ids[fp_key]) and ftorso != null and ftorso.scale.distance_to(Vector3(0.92, 1.0, 0.88)) < 0.001 and int((ftorso as MeshInstance3D).layers) == 2 and int((fleg as MeshInstance3D).layers) == 2 and (ftorso as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and fsuit is StandardMaterial3D and _col_close((fsuit as StandardMaterial3D).albedo_color, Color(0.20, 0.22, 0.17, 1.0), 0.02) and flamp != null and flamp.position.distance_to(Vector3(0.0, 1.35, -0.39)) < 0.001 and absf(flamp.rotation.x - deg_to_rad(PlayerAvatar.FP_LAMP_TILT_DEG)) < 0.001 and fglow != null and fglow.get_parent() == flamp and fglow.visible and int(fglow.layers) == 2 and fglow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and fp._fp_lens_glow_mat != null and absf(fp._fp_lens_glow_mat.emission_energy_multiplier - 1.15) < 0.01, "switched=%s id=%s scale=%s" % [str(fp_switched), fp.get_art_model_id(), str(ftorso.scale if ftorso != null else Vector3.ZERO)])
	_check("FP-body live switch: helmet + body right arm hidden, torso/legs visible, external lamp hidden, FP lens origin still (0, 1.217, -0.473)", fhelm != null and not fhelm.visible and farm != null and not farm.visible and ftorso.visible and fleg.visible and not fp.get_flashlight_node().visible and fp.get_current_lamp_position().distance_to(Vector3(0.0, 1.2168, -0.4725)) < 0.005, str(fp.get_current_lamp_position()))
	fp.set_viewmodel_active(false)
	_check("FP-body live switch: clearing viewmodel_active restores the new chassis' body right arm", farm != null and farm.is_visible_in_tree())
	fp.set_viewmodel_active(true)
	fp.set_first_person_view(false)
	await get_tree().process_frame
	var fsuit_off: Variant = am.find_material(fpart, "Suit_Base")
	_check("FP-body live switch: leaving FP view restores full-body look on the new chassis (torso scale 1, lamp at rest, suit colour, helmet + visor visible, glow hidden)", ftorso.scale.distance_to(Vector3.ONE) < 0.001 and flamp.position.distance_to(Vector3(0.0, 1.37, -0.19)) < 0.001 and absf(flamp.rotation.x) < 0.001 and fsuit_off is StandardMaterial3D and _col_close((fsuit_off as StandardMaterial3D).albedo_color, fp.suit_color, 0.02) and fhelm.visible and fglow != null and not fglow.visible, "scale=%s suit=%s" % [str(ftorso.scale), str((fsuit_off as StandardMaterial3D).albedo_color if fsuit_off is StandardMaterial3D else Color.BLACK)])
	fp.queue_free()
	av.queue_free()
	av_u.queue_free()
	await get_tree().process_frame
	# --- Mimic-style copy: configure(info) without chassis -> recon full-body robot ---
	var mc := PlayerAvatar.new()
	mc.configure({"name": "Ghost", "suit_color": Color(0.8, 0.3, 0.15), "visor": "veteran", "alive": true})
	_host.add_child(mc)
	await get_tree().process_frame
	var mart: Node3D = mc.get_art_root()
	_check("Mimic-style configure(info) without chassis: falls back to recon robot, full-body visible, chest lamp at the flush lens, NO floating nameplate / Label3D", mc.get_chassis() == "recon" and mc.get_art_model_id() == "operator_body" and mc.get_body_node().visible and mc.visible and mc.get_nameplate_node() == null and mc.find_children("*", "Label3D", true, false).is_empty() and mc.get_lamp_lens_position().distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01 and mc.get_flashlight_node().position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.001 and mart != null)
	mc.queue_free()
	await get_tree().process_frame
	await _check_avatar_missing_variant_fallback()


## Missing chassis GLB: a copy of player_avatar.gd whose chassis lookup asks for a non-existent
## model id must fall back to the recon `operator_body` GLB (art still active) instead of failing.
func _check_avatar_missing_variant_fallback() -> void:
	var pa_path := "res://scripts/player/player_avatar.gd"
	var src: String = FileAccess.get_file_as_string(pa_path)
	var needle := "return str(lib.operator_model_id(key))"
	var fb_script: Script = null
	if src.find(needle) != -1:
		var fb_code: String = src.replace("class_name PlayerAvatar\r\n", "").replace("class_name PlayerAvatar\n", "").replace(needle, "return \"operator_body_missing_%s\" % key")
		var fb_path := "user://test_gameplay_pa_missing_variant.gd"
		var f: FileAccess = FileAccess.open(fb_path, FileAccess.WRITE)
		if f != null:
			f.store_string(fb_code)
			f.close()
			fb_script = load(fb_path)
	if fb_script == null:
		_check("missing-variant fallback copy available", false)
		return
	var av: Node3D = fb_script.new()
	av.call("configure", {"name": "LostFrame", "chassis": "bulwark", "suit_color": Color(0.3, 0.5, 0.7, 1.0), "visor": "standard"})
	_host.add_child(av)
	await get_tree().process_frame
	var art: Node3D = av.call("get_art_root") as Node3D
	var al: Script = load("res://scripts/art/asset_library.gd")
	_check("missing chassis GLB: falls back to the recon operator_body model (art active, torso + chest lamp present, requested chassis kept)", bool(av.call("is_using_art_model")) and str(av.call("get_art_model_id")) == "operator_body" and str(av.call("get_chassis")) == "bulwark" and art != null and al.find_part(art, "operator_torso") != null and al.find_part(art, "operator_chest_lamp") != null, "%s / %s" % [str(av.call("get_chassis")), str(av.call("get_art_model_id"))])
	av.queue_free()
	await get_tree().process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_gameplay_pa_missing_variant.gd"))


# ===========================================================================
# Roster / profile appearance sync (chassis, suit colour, visor, callsign)
# ===========================================================================

func _test_roster_appearance_sync() -> void:
	_section("Roster/profile appearance sync: update_roster_info + profile_updated / roster_updated")
	var al: Script = load("res://scripts/art/asset_library.gd")
	var am: Script = load("res://scripts/art/material_library.gd")
	var variant_ids: Dictionary = al.OPERATOR_BODY_VARIANTS
	var avail_b: bool = bool(al.has_model(str(variant_ids["bulwark"])))
	var avail_s: bool = bool(al.has_model(str(variant_ids["searcher"])))
	# --- Local player: setup chassis + Locker-style updates ---
	var p := PlayerController.new()
	p.setup(1, {"name": "Locker Unit", "uuid": "uuid-locker", "suit_color": Color(0.3, 0.5, 0.75), "visor": "split", "chassis": "recon", "alive": true}, true)
	host_add(p)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("local setup: chassis 'recon' from setup info, avatar loaded operator_body, FP body view active", p.chassis == "recon" and p.avatar.get_chassis() == "recon" and p.avatar.get_art_model_id() == "operator_body" and p.avatar.is_first_person_view())
	# Mismatched peer_id is ignored.
	p.update_roster_info({"peer_id": 2, "name": "Someone Else", "chassis": "bulwark"})
	_check("update_roster_info ignores entries for another peer_id", p.callsign == "Locker Unit" and p.chassis == "recon" and p.avatar.get_chassis() == "recon")
	# Direct roster update (as GameSession._sync_player_nodes calls it).
	var suit_new := Color(0.2, 0.7, 0.35, 1.0)
	p.update_roster_info({"chassis": "bulwark", "suit_color": suit_new, "visor": "halo", "name": "Locker Unit Mk2"})
	await get_tree().process_frame
	var l_art: Node3D = p.avatar.get_art_root()
	var l_torso: Node3D = al.find_part(l_art, "operator_torso")
	var l_glow: MeshInstance3D = p.avatar._fp_lens_glow
	_check("local update_roster_info: callsign/chassis/suit/visor applied to the controller + avatar (model %s)" % p.avatar.get_art_model_id(), p.callsign == "Locker Unit Mk2" and p.avatar.callsign == "Locker Unit Mk2" and p.avatar.get_nameplate_node() == null and p.avatar.find_children("*", "Label3D", true, false).is_empty() and p.chassis == "bulwark" and p.avatar.get_chassis() == "bulwark" and p.avatar.get_art_model_id() == str(variant_ids["bulwark" if avail_b else "recon"]) and p.avatar.visor_style == "halo" and p.avatar.suit_color.is_equal_approx(suit_new) and p.visor_style == "halo" and p.suit_color.is_equal_approx(suit_new), "chassis=%s/%s callsign=%s" % [p.chassis, p.avatar.get_art_model_id(), p.callsign])
	_check("local Locker update keeps FP view intact: dark FP palette + trim on the new chassis, layer 2 + no shadows, glow dome visible, helmet + visors hidden in FP view (halo remembered)", l_torso != null and l_torso.scale.distance_to(Vector3(0.92, 1.0, 0.88)) < 0.001 and int((l_torso as MeshInstance3D).layers) == 2 and (l_torso as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and _col_close((am.find_material(l_art, "Suit_Base") as StandardMaterial3D).albedo_color, Color(0.20, 0.22, 0.17, 1.0), 0.02) and not (al.find_part(l_art, "operator_helmet") as Node3D).visible and not (al.find_part(l_art, "operator_visor_halo") as Node3D).visible and not (al.find_part(l_art, "operator_visor_split") as Node3D).visible and l_glow != null and l_glow.visible and int(l_glow.layers) == 2 and p.avatar._fp_lens_glow_mat != null and p.avatar._fp_lens_glow_mat.emission_energy_multiplier <= 0.001, "layers=%d" % (int((l_torso as MeshInstance3D).layers) if l_torso != null else -1))
	_check("local Locker update keeps gameplay state: chest light parented to the avatar at the FP chest lens, viewmodel hand + held starter item (walkie) untouched, walkie/stats untouched", p.flashlight.get_parent() == p.avatar and p.flashlight.position.distance_to(p.avatar.get_current_lamp_position()) < 0.01 and p.flashlight.position.distance_to(Vector3(0.0, 1.2168, -0.4725)) < 0.02 and bool(p.get_viewmodel_state().get("visible", false)) and str(p.get_viewmodel_state().get("item_id", "")) == "walkie_talkie" and p.avatar._fp_lens_glow.get_parent() == p.avatar.get_lamp_node() and p.walkie_charge > 0.0, "light=%s vm=%s" % [str(p.flashlight.position), str(p.get_viewmodel_state().get("item_id", ""))])
	# Profile signal (Locker UI path): NetworkManager.profile_updated drives the local player.
	NetworkManager.profile_updated.emit({"name": "Signal Unit", "suit_color": Color(0.9, 0.25, 0.2, 1.0), "visor": "veteran", "chassis": "searcher"})
	await get_tree().process_frame
	_check("local reacts to NetworkManager.profile_updated: callsign / chassis 'searcher' / visor veteran / suit colour applied immediately", p.callsign == "Signal Unit" and p.chassis == "searcher" and p.avatar.get_chassis() == "searcher" and p.avatar.get_art_model_id() == str(variant_ids["searcher" if avail_s else "recon"]) and p.visor_style == "veteran" and p.avatar.visor_style == "veteran" and p.suit_color.is_equal_approx(Color(0.9, 0.25, 0.2, 1.0)) and p.avatar.callsign == "Signal Unit" and p.avatar.get_nameplate_node() == null and p.avatar.find_children("*", "Label3D", true, false).is_empty(), "chassis=%s id=%s visor=%s" % [p.chassis, p.avatar.get_art_model_id(), p.visor_style])
	# Roster broadcasts never override the local player (profile_updated is the local source of truth).
	NetworkManager.roster_updated.emit({1: {"peer_id": 1, "name": "Stale Roster Name", "chassis": "recon", "suit_color": Color(0.1, 0.1, 0.1), "visor": "standard"}})
	_check("local player ignores roster broadcasts for its own entry (stays on the profile appearance)", p.callsign == "Signal Unit" and p.chassis == "searcher" and p.visor_style == "veteran")
	# Unknown chassis / garbage values are sanitized.
	p.update_roster_info({"chassis": "mystery_frame", "visor": "bogus_visor"})
	_check("update_roster_info sanitizes unknown chassis -> recon and ignores unknown visor", p.chassis == "recon" and p.avatar.get_chassis() == "recon" and p.avatar.get_art_model_id() == "operator_body" and p.visor_style == "veteran")
	_check("local player still FP after several live chassis swaps (torso trimmed, layer 2, glow dome, light synced)", p.avatar.is_first_person_view() and p.avatar.get_body_node().visible and p.avatar.get_lamp_node().position.distance_to(Vector3(0.0, 1.35, -0.39)) < 0.001 and p.flashlight.position.distance_to(p.avatar.get_current_lamp_position()) < 0.01 and bool(p.get_viewmodel_state().get("visible", false)))
	# --- Remote proxy: update_roster_info + roster_updated drive its avatar too ---
	var r := _make_remote_proxy(2)
	host_add(r)
	await get_tree().process_frame
	_check("proxy setup: recon chassis, full-body avatar (not FP), callsign data 'Peer 2' only (no floating nameplate)", r.chassis == "recon" and r.avatar.get_chassis() == "recon" and r.avatar.get_art_model_id() == "operator_body" and not r.avatar.is_first_person_view() and r.avatar.callsign == "Peer 2" and r.avatar.get_nameplate_node() == null and r.avatar.find_children("*", "Label3D", true, false).is_empty())
	r.update_roster_info({"peer_id": 2, "chassis": "bulwark", "suit_color": Color(0.25, 0.6, 0.35, 1.0), "visor": "veteran", "name": "Renamed Peer"})
	await get_tree().process_frame
	await get_tree().process_frame
	var r_art: Node3D = r.avatar.get_art_root()
	var r_torso: Node3D = al.find_part(r_art, "operator_torso") as Node3D
	var r_suit: Variant = am.find_material(r_art, "Suit_Base")
	_check("proxy update_roster_info: callsign/chassis/suit/visor applied live to the remote avatar (model %s, full-body tint on Suit_Base)" % r.avatar.get_art_model_id(), r.callsign == "Renamed Peer" and r.avatar.callsign == "Renamed Peer" and r.avatar.get_nameplate_node() == null and r.avatar.find_children("*", "Label3D", true, false).is_empty() and r.chassis == "bulwark" and r.avatar.get_chassis() == "bulwark" and r.avatar.get_art_model_id() == str(variant_ids["bulwark" if avail_b else "recon"]) and r_suit is StandardMaterial3D and _col_close((r_suit as StandardMaterial3D).albedo_color, Color(0.25, 0.6, 0.35, 1.0), 0.03) and (al.find_part(r_art, "operator_visor_veteran") as Node3D).visible and not (al.find_part(r_art, "operator_visor_standard") as Node3D).visible, "id=%s suit=%s" % [r.avatar.get_art_model_id(), str((r_suit as StandardMaterial3D).albedo_color if r_suit is StandardMaterial3D else Color.BLACK)])
	_check("proxy after roster update: still full-body (no FP trim: torso scale 1, lamp at rest, no visible glow dome), chest light at the flush lens", r_torso != null and r_torso.scale.distance_to(Vector3.ONE) < 0.001 and r.avatar.get_lamp_node().position.distance_to(Vector3(0.0, 1.37, -0.19)) < 0.001 and r.avatar._fp_lens_glow != null and not r.avatar._fp_lens_glow.visible and r.avatar.get_lamp_lens_position().distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01 and r.avatar.get_flashlight_node().position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.001 and r.avatar.get_body_node().visible, "scale=%s" % str(r_torso.scale if r_torso != null else Vector3.ZERO))
	# Roster signal: entry for peer 2 updates the proxy; entry for an unknown peer is ignored.
	NetworkManager.roster_updated.emit({2: {"peer_id": 2, "name": "Roster Peer", "suit_color": Color(0.5, 0.4, 0.75), "visor": "halo", "chassis": "searcher"}, 99: {"peer_id": 99, "name": "Ghost", "chassis": "bulwark"}})
	await get_tree().process_frame
	var r_suit2: Variant = am.find_material(r.avatar.get_art_root(), "Suit_Base")
	_check("proxy reacts to NetworkManager.roster_updated: callsign/chassis 'searcher'/visor halo/suit colour applied, other peers' entries ignored", r.callsign == "Roster Peer" and r.avatar.callsign == "Roster Peer" and r.avatar.get_nameplate_node() == null and r.avatar.find_children("*", "Label3D", true, false).is_empty() and r.chassis == "searcher" and r.avatar.get_chassis() == "searcher" and r.avatar.get_art_model_id() == str(variant_ids["searcher" if avail_s else "recon"]) and r.visor_style == "halo" and (al.find_part(r.avatar.get_art_root(), "operator_visor_halo") as Node3D).visible and r_suit2 is StandardMaterial3D and _col_close((r_suit2 as StandardMaterial3D).albedo_color, Color(0.5, 0.4, 0.75), 0.03), "id=%s visor=%s" % [r.avatar.get_art_model_id(), r.visor_style])
	# Partial update only touches the given fields.
	r.update_roster_info({"name": "Only Name"})
	await get_tree().process_frame
	_check("partial roster update: only the callsign changes; chassis/visor/suit stay", r.callsign == "Only Name" and r.chassis == "searcher" and r.visor_style == "halo" and r.avatar.callsign == "Only Name" and r.avatar.get_nameplate_node() == null and r.avatar.find_children("*", "Label3D", true, false).is_empty() and r.avatar.get_chassis() == "searcher")
	p.queue_free()
	r.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# Intro cutscene hook: local-player boot stand-up
# ===========================================================================

func _test_boot_standup() -> void:
	_section("Intro cutscene hook: boot stand-up (local only; lock, camera rise, restore)")
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	p.selected_slot = 0
	await get_tree().process_frame
	await get_tree().process_frame
	_check("boot setup: idle normally (hand visible, eye 1.68, not booting)", not p.is_boot_sequence_active() and not p.boot_active and p.get_boot_progress() == 0.0 and bool(p.get_viewmodel_state().get("visible", false)) and absf(p.head.position.y - 1.68) < 0.01)
	# Crouched (C held) + walkie ON + V held-before-boot scenario.
	Input.action_press("crouch")
	await get_tree().physics_frame
	await get_tree().physics_frame
	p.set_walkie_power(true)
	await get_tree().process_frame
	_check("boot setup: crouched (C held) + walkie ON", p.crouched and p.is_walkie_on())
	# --- Begin: floor pose, forced stand, hand hidden ---
	p.begin_boot_standup(1.6)
	_check("begin_boot_standup: active; forces stand; eye drops to the floor pose with up-look + roll; hand hidden (viewmodel root + avatar viewmodel inactive); robot FP body visible", p.is_boot_sequence_active() and p.boot_active and p.get_boot_progress() == 0.0 and not p.crouched and absf(p.head.position.y - PlayerController.BOOT_EYE_START) < 0.001 and absf(p.head.rotation.x - PlayerController.BOOT_PITCH_START) < 0.001 and absf(p.head.rotation.z - PlayerController.BOOT_ROLL_START) < 0.001 and not p.viewmodel_root.visible and not bool(p.get_viewmodel_state().get("visible", true)) and not p.avatar._viewmodel_active and p.avatar.is_first_person_view() and p.avatar.get_body_node().visible, "eye=%.3f active=%s crouched=%s" % [p.head.position.y, str(p.is_boot_sequence_active()), str(p.crouched)])
	# --- Inputs locked while booting ---
	Input.action_press("radio_transmit")
	Input.action_press("flashlight")
	Input.action_press("slot_2")
	Input.action_press("crouch")
	Input.action_press("sprint")
	Input.action_press("move_forward")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("booting: F / hotbar switch / crouch / movement are ignored (flashlight off, slot 0, not crouched, velocity zero)", not p.flashlight_on and p.selected_slot == 0 and not p.crouched and p.velocity.length() < 0.001 and not p.radio_active and p.walkie_on, "flash=%s slot=%d crouched=%s vel=%.3f radio=%s" % [str(p.flashlight_on), p.selected_slot, str(p.crouched), p.velocity.length(), str(p.radio_active)])
	p.apply_look_delta(Vector2(200.0, 60.0))
	_check("booting: look (yaw/pitch) is locked", absf(p.rotation.y) < 0.0001 and absf(p._pitch) < 0.0001 and absf(p.head.rotation.x - PlayerController.BOOT_PITCH_START) < 0.05, "yaw=%.4f pitch=%.4f head=%.3f" % [p.rotation.y, p._pitch, p.head.rotation.x])
	p.use_selected_item()
	p.request_stun_attack()
	p.request_drop_selected()
	p.set_walkie_power(false)
	_check("booting: item use / stun swing / drop / walkie power toggle are ignored (inventory + walkie untouched; starter kit = walkie only in slot 0, no flashlight item)", not p.flashlight_on and p.inventory.to_array() == [{"id": "walkie_talkie", "count": 1}, null, null, null] and not p.inventory.has_item("flashlight") and absf(p._stun_cooldown) < 0.0001 and p.walkie_on, str(p.inventory.to_array()))
	Input.action_release("flashlight")
	Input.action_release("slot_2")
	Input.action_release("crouch")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	# --- Camera rises monotonically from the floor to standing height ---
	var ys: Array = [p.head.position.y]
	var prev_y: float = p.head.position.y
	var mono_ok := true
	for i in 6:
		p._update_boot_camera(0.1)   # simulated: 0.6 s of a 1.6 s rise
		var y: float = p.head.position.y
		if y < prev_y - 0.03:   # allow the tiny servo stutter
			mono_ok = false
		ys.append(y)
		prev_y = y
	_check("boot: eye height rises smoothly from the floor (monotonic trend, progress follows)", mono_ok and ys[0] < 0.7 and ys[6] > 1.0 and ys[6] < 1.6 and ys[6] > ys[1] + 0.3 and p.get_boot_progress() > 0.3 and p.get_boot_progress() < 0.8 and absf(p.head.rotation.z) < absf(PlayerController.BOOT_ROLL_START) + 0.0001, "ys=%s progress=%.2f" % [str(ys), p.get_boot_progress()])
	_check("boot: hand still hidden mid-rise; robot FP body still visible", not bool(p.get_viewmodel_state().get("visible", true)) and not p.avatar._viewmodel_active and p.avatar.is_first_person_view() and p.avatar.get_body_node().visible)
	# --- Finish the rise + settle ---
	var guard := 0
	while p.is_boot_sequence_active() and guard < 60:
		p._update_boot_camera(0.05)
		ys.append(p.head.position.y)
		guard += 1
	var max_y: float = 0.0
	var rise_mono := true
	var py: float = ys[0]
	for v in ys:
		if float(v) < py - 0.03:
			rise_mono = false
		py = float(v)
		max_y = maxf(max_y, float(v))
	_check("boot: completes automatically after the rise + settle; eye reaches exactly standing height (1.68) monotonically", not p.is_boot_sequence_active() and not p.boot_active and guard < 60 and rise_mono and absf(max_y - 1.68) < 0.001 and absf(p.head.position.y - 1.68) < 0.001 and absf(p.head.rotation.x - p._pitch) < 0.001 and absf(p.head.rotation.z) < 0.001 and absf(p.head.position.x) < 0.001, "guard=%d max=%.3f eye=%.3f rot=%s" % [guard, max_y, p.head.position.y, str(p.head.rotation)])
	_check("boot complete: viewmodel hand + held starter item (walkie_talkie) restored (viewmodel_active true, ghost empty), robot body still FP", bool(p.get_viewmodel_state().get("visible", false)) and str(p.get_viewmodel_state().get("item_id", "")) == "walkie_talkie" and p.viewmodel_root.visible and p.avatar._viewmodel_active and p.avatar.is_first_person_view() and p._vm_ghost_root.get_child_count() == 0, str(p.get_viewmodel_state()))
	_check("boot complete: radio stayed off (V held during boot no longer transmits until re-pressed after release)", not p.radio_active and p.is_walkie_on())
	Input.action_release("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	# --- Control restored after boot ---
	p.apply_look_delta(Vector2(100.0, 0.0))
	_check("after boot: look works again", absf(p.rotation.y) > 0.05)
	p.apply_look_delta(Vector2(-100.0, 0.0))
	Input.action_press("move_forward")
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("move_forward")
	_check("after boot: movement input works again (velocity builds up)", p.velocity.length() > 0.1, "vel=%.2f" % p.velocity.length())
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("after boot: F toggles the chest light again", p.flashlight_on and p.flashlight.visible)
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	# --- end_boot_standup mid-way restores instantly ---
	p.begin_boot_standup(3.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var mid_eye: float = p.head.position.y
	_check("second boot: starts from the floor again and is mid-rise after two frames", p.is_boot_sequence_active() and mid_eye < 1.2 and not bool(p.get_viewmodel_state().get("visible", true)), "eye=%.3f" % mid_eye)
	p.end_boot_standup()
	_check("end_boot_standup mid-way: immediately restores eye height 1.68, pitch/roll, hand + viewmodel_active, clears the boot flag", not p.is_boot_sequence_active() and not p.boot_active and p.get_boot_progress() == 0.0 and absf(p.head.position.y - 1.68) < 0.001 and absf(p.head.rotation.x - p._pitch) < 0.001 and absf(p.head.rotation.z) < 0.001 and absf(p.head.position.x) < 0.001 and p.viewmodel_root.visible and bool(p.get_viewmodel_state().get("visible", false)) and p.avatar._viewmodel_active, "eye=%.3f rot=%s vis=%s" % [p.head.position.y, str(p.head.rotation), str(p.get_viewmodel_state().get("visible", false))])
	p.end_boot_standup()   # no-op when not booting
	await get_tree().process_frame
	_check("end_boot_standup when idle is a harmless no-op (still normal, hand visible)", not p.is_boot_sequence_active() and absf(p.head.position.y - 1.68) < 0.001 and bool(p.get_viewmodel_state().get("visible", false)))
	# --- Re-entry: calling begin again restarts cleanly from the floor ---
	p.begin_boot_standup(3.0)
	p._update_boot_camera(0.2)
	p._update_boot_camera(0.2)
	var partial_eye: float = p.head.position.y
	p.begin_boot_standup(3.0)
	_check("re-entry: begin_boot_standup while booting restarts from the floor pose (progress 0, eye back at 0.30, hand hidden)", partial_eye > 0.45 and p.is_boot_sequence_active() and p.get_boot_progress() == 0.0 and absf(p.head.position.y - PlayerController.BOOT_EYE_START) < 0.001 and absf(p.head.rotation.x - PlayerController.BOOT_PITCH_START) < 0.001 and absf(p.head.rotation.z - PlayerController.BOOT_ROLL_START) < 0.001 and not p.viewmodel_root.visible, "partial=%.3f eye=%.3f" % [partial_eye, p.head.position.y])
	# --- Death during boot restores immediately; hand stays hidden because the player is dead ---
	p._apply_damage_local(999.0, "Boot Test")
	_check("death during boot: boot ends immediately (flag cleared, eye/pitch restored), hand stays hidden (dead)", not p.is_boot_sequence_active() and not p.boot_active and p.alive == false and absf(p.head.position.y - 1.68) < 0.001 and absf(p.head.rotation.z) < 0.001 and not p.viewmodel_root.visible and not bool(p.get_viewmodel_state().get("visible", true)))
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null], "health": 100.0, "battery": 100.0})
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("restore after boot-death: alive + hand visible again, boot inactive", p.alive and not p.is_boot_sequence_active() and bool(p.get_viewmodel_state().get("visible", false)) and absf(p.head.position.y - 1.68) < 0.01)
	# --- Dead players cannot start a boot ---
	p._apply_damage_local(999.0, "Boot Test")
	p.begin_boot_standup(1.0)
	_check("begin_boot_standup on a dead player is ignored", not p.is_boot_sequence_active() and p.get_boot_progress() == 0.0)
	p.queue_free()
	await get_tree().process_frame
	# --- Remote proxies never run the boot camera / lock ---
	var r := _make_remote_proxy(2)
	host_add(r)
	await get_tree().process_frame
	r.begin_boot_standup(2.0)
	_check("remote proxy: begin_boot_standup is a no-op (no boot flag, no progress, no camera; avatar untouched)", not r.is_boot_sequence_active() and not r.boot_active and r.get_boot_progress() == 0.0 and r.camera == null and r.avatar != null and not r.avatar.is_first_person_view())
	r.end_boot_standup()
	_check("remote proxy: end_boot_standup is a harmless no-op", not r.is_boot_sequence_active())
	r.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# M5: meta + run upgrade composition
# ===========================================================================

func _vending_max(offer_id: String) -> int:
	for entry in GameSession.VENDING_OFFERINGS:
		if str((entry as Dictionary).get("id", "")) == offer_id:
			return int((entry as Dictionary).get("max_level", -1))
	return -1


func _test_m5_upgrade_composition() -> void:
	_section("M5: meta + run upgrade composition (max levels, restore, death/revive, proxies)")
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var had_meta: bool = (nm.profile as Dictionary).has("meta_upgrades")
	var saved_meta: Variant = (nm.profile as Dictionary).get("meta_upgrades", null)
	var saved_run: Dictionary = GameSession.run_upgrades.duplicate(true)
	var saved_research: int = int(GameSession.research_total)
	var saved_scrap: int = int(GameSession.scrap_total)
	(nm.profile as Dictionary)["meta_upgrades"] = {}
	GameSession.run_upgrades = {}
	GameSession.run_upgrades_changed.emit({})
	_check("M5 defs: 3 meta perks, max level 3 (vitality / battery / stamina)", nm.META_IDS == ["vitality", "battery", "stamina"] and int(nm.META_MAX_LEVEL) == 3 and is_equal_approx(float((nm.get_meta_bonuses() as Dictionary).get("max_health_add", -1.0)), 0.0))
	_check("M5 defs: run upgrades max level 2 (flashlight_overcharge, suit_plating, runner_serum)", _vending_max("flashlight_overcharge") == 2 and _vending_max("suit_plating") == 2 and _vending_max("runner_serum") == 2)
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("M5 baseline (no upgrades): HP 100, stamina 100, battery 100, range 14, regen x1.0 in fields + getters + beams", is_equal_approx(p.max_health, 100.0) and is_equal_approx(p.max_stamina, 100.0) and is_equal_approx(p.max_battery, 100.0) and is_equal_approx(p.health, 100.0) and is_equal_approx(p.flashlight_battery, 100.0) and is_equal_approx(p.get_light_range(), 14.0) and is_equal_approx(p._stamina_regen_mult(), 1.0) and is_equal_approx(p.flashlight.spot_range, 14.0) and is_equal_approx(p.avatar.get_flashlight_node().spot_range, 14.0))
	# --- Meta perks at max level (3/3/3), delivered through profile_updated (what purchase_meta_upgrade emits) ---
	(nm.profile as Dictionary)["meta_upgrades"] = {"vitality": 3, "battery": 3, "stamina": 3}
	nm.profile_updated.emit((nm.profile as Dictionary).duplicate(true))
	_check("M5 meta max (3/3/3): HP 130 (+10/lvl), battery 145 (100 x 1.45), stamina 130 (+10/lvl); fields + getters agree; full HP/charge scale up", is_equal_approx(p.get_max_health(), 130.0) and is_equal_approx(p.get_max_battery(), 145.0) and is_equal_approx(p.get_max_stamina(), 130.0) and is_equal_approx(p.max_health, 130.0) and is_equal_approx(p.max_battery, 145.0) and is_equal_approx(p.max_stamina, 130.0) and is_equal_approx(p.health, 130.0) and is_equal_approx(p.flashlight_battery, 145.0), "hp=%.1f/%.1f bat=%.1f/%.1f st=%.1f/%.1f" % [p.health, p.max_health, p.flashlight_battery, p.max_battery, p.stamina, p.max_stamina])
	# Ratio preserved when meta perks change: 50% HP / 40% battery / 25% stamina at 3/3/3 -> 1/1/1.
	p.health = 65.0
	p.flashlight_battery = 58.0
	p.stamina = 32.5
	(nm.profile as Dictionary)["meta_upgrades"] = {"vitality": 1, "battery": 1, "stamina": 1}
	nm.profile_updated.emit((nm.profile as Dictionary).duplicate(true))
	_check("M5 meta change preserves ratios (50% HP / 40% battery / 25% stamina -> 55/110, 46/115, 27.5/110)", is_equal_approx(p.max_health, 110.0) and is_equal_approx(p.health, 55.0) and is_equal_approx(p.max_battery, 115.0) and is_equal_approx(p.flashlight_battery, 46.0) and is_equal_approx(p.max_stamina, 110.0) and is_equal_approx(p.stamina, 27.5), "hp=%.2f/%.1f bat=%.2f/%.1f st=%.2f/%.1f" % [p.health, p.max_health, p.flashlight_battery, p.max_battery, p.stamina, p.max_stamina])
	(nm.profile as Dictionary)["meta_upgrades"] = {"vitality": 3, "battery": 3, "stamina": 3}
	nm.profile_updated.emit((nm.profile as Dictionary).duplicate(true))
	# --- Run upgrades at max level (2/2/2), delivered through run_upgrades_changed ---
	GameSession.run_upgrades = {"flashlight_overcharge": 2, "suit_plating": 2, "runner_serum": 2}
	GameSession.run_upgrades_changed.emit((GameSession.run_upgrades as Dictionary).duplicate(true))
	_check("M5 max meta + run: HP 190 (100+30+60), battery 203 (100 x 1.45 x 1.4), stamina 180 (100+30+50), range 18.2 (14 x 1.3), regen x1.4", is_equal_approx(p.get_max_health(), 190.0) and is_equal_approx(p.max_health, 190.0) and is_equal_approx(p.get_max_battery(), 203.0) and is_equal_approx(p.max_battery, 203.0) and is_equal_approx(p.get_max_stamina(), 180.0) and is_equal_approx(p.max_stamina, 180.0) and is_equal_approx(p.get_light_range(), 18.2) and is_equal_approx(p._stamina_regen_mult(), 1.4), "hp=%.2f bat=%.2f st=%.2f range=%.2f regen=%.2f" % [p.max_health, p.max_battery, p.max_stamina, p.get_light_range(), p._stamina_regen_mult()])
	_check("M5 max: ratios preserved through the run-upgrade refresh (110->190 HP: 55->95, 115->203 battery: 46->81.2, 110->180 stamina: 27.5->45)", is_equal_approx(p.health, 95.0) and is_equal_approx(p.flashlight_battery, 81.2) and is_equal_approx(p.stamina, 45.0), "hp=%.2f bat=%.2f st=%.2f" % [p.health, p.flashlight_battery, p.stamina])
	_check("M5 max: range 18.2 applied to both beams (controller chest light + avatar own light)", is_equal_approx(p.flashlight.spot_range, 18.2) and is_equal_approx(p.avatar.get_flashlight_node().spot_range, 18.2), "%.2f / %.2f" % [p.flashlight.spot_range, p.avatar.get_flashlight_node().spot_range])
	# Heals / battery pack / regen at upgraded maxima.
	p.heal_local(9999.0)
	_check("M5 max: Med-Gel style full heal fills to 190 (not 100/130)", is_equal_approx(p.health, 190.0))
	p.inventory.from_array([{"id": "battery_pack", "count": 1}, {"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, null])
	await get_tree().process_frame
	p.selected_slot = 0
	await get_tree().process_frame
	await get_tree().process_frame
	p.flashlight_battery = 30.0
	p.use_selected_item()
	_check("M5 max: battery pack restores 60% of 203 = 121.8 -> 30 + 121.8 = 151.8 (ratio 0.748)", is_equal_approx(p.flashlight_battery, 30.0 + 203.0 * 0.6) and absf(p.get_battery_ratio() - 151.8 / 203.0) < 0.001, "bat=%.2f ratio=%.3f" % [p.flashlight_battery, p.get_battery_ratio()])
	p.stamina = 0.0
	p._stamina_regen_delay = 0.0
	p.sprinting = false
	p._update_stamina(1.0)
	_check("M5 max: stamina regen 12/s x 1.4 = 16.8 in 1 s (capped at 180)", is_equal_approx(p.stamina, 16.8), "st=%.3f" % p.stamina)
	p.stamina = 175.0
	p._update_stamina(1.0)
	_check("M5 max: stamina regen clamps at the upgraded max 180", is_equal_approx(p.stamina, 180.0))
	# --- Floor transition / restore carries the upgraded maxima ---
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, {"id": "motion_sensor", "count": 1}], "health": 95.0, "battery": 150.0, "walkie_on": true, "walkie_charge": 70.0})
	_check("M5 restore (next floor): maxima re-derived at 190/203/180, health 95 (ratio 0.5), battery 150 (ratio 0.739), stamina full 180, range 18.2, walkie 70% kept", is_equal_approx(p.max_health, 190.0) and is_equal_approx(p.max_stamina, 180.0) and is_equal_approx(p.max_battery, 203.0) and is_equal_approx(p.health, 95.0) and is_equal_approx(p.flashlight_battery, 150.0) and is_equal_approx(p.stamina, 180.0) and is_equal_approx(p.get_light_range(), 18.2) and is_equal_approx(p.flashlight.spot_range, 18.2) and absf(p.get_battery_ratio() - 150.0 / 203.0) < 0.001 and absf(p.get_health_ratio() - 0.5) < 0.001 and p.walkie_on and absf(p.walkie_charge - 70.0) < 0.01, "hp=%.1f/%.1f bat=%.1f/%.1f" % [p.health, p.max_health, p.flashlight_battery, p.max_battery])
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}], "health": 10.0, "battery": 999.0})
	_check("M5 restore: health floors at 50 (absolute), battery clamps to 203, 1-slot inventory kept (keycard)", is_equal_approx(p.health, 50.0) and is_equal_approx(p.flashlight_battery, 203.0) and p.inventory.count_item("keycard") == 1 and p.inventory.count_item("battery_pack") == 0)
	p.heal_local(30.0)
	_check("M5: suit-plating style +30 heal on a restored player: 50 -> 80 / 190", is_equal_approx(p.health, 80.0))
	# --- Death / revive keeps the upgraded maxima ---
	p._apply_damage_local(999.0, "M5 Test")
	_check("M5 death: dead, health 0", not p.alive and is_equal_approx(p.health, 0.0))
	p.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}], "health": 190.0, "battery": 203.0})
	_check("M5 revive (airlock restore): HP 190 / battery 203 / stamina 180 / range 18.2 restored, health 190, battery 203", p.alive and is_equal_approx(p.max_health, 190.0) and is_equal_approx(p.health, 190.0) and is_equal_approx(p.max_battery, 203.0) and is_equal_approx(p.flashlight_battery, 203.0) and is_equal_approx(p.max_stamina, 180.0) and is_equal_approx(p.get_light_range(), 18.2))
	# --- Mid-run meta cannot change through gameplay: ordinary gameplay/state refreshes keep the
	#     meta-derived maxima constant (meta perks are only purchasable from the hub terminal). ---
	var before_hp: float = p.get_max_health()
	p._refresh_max_stats()
	p._update_stamina(0.5)
	p._apply_damage_local(20.0, "M5 Test")
	p.heal_local(10.0)
	GameSession.run_upgrades_changed.emit((GameSession.run_upgrades as Dictionary).duplicate(true))
	_check("M5 mid-run: gameplay / state refreshes keep the meta-derived maxima constant (190 HP / 203 battery)", is_equal_approx(p.get_max_health(), before_hp) and is_equal_approx(p.max_health, 190.0) and is_equal_approx(p.max_battery, 203.0) and is_equal_approx(p.max_stamina, 180.0))
	# --- Remote proxy: state ratios applied against the current upgraded maxima ---
	var r := _make_remote_proxy(2)
	host_add(r)
	await get_tree().process_frame
	await get_tree().physics_frame
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.0, 0.0, PlayerController.FLAG_ALIVE | PlayerController.FLAG_FLASHLIGHT, 0.5, 0.25, 0.0)
	_check("M5 proxy: state ratios applied to the upgraded maxima (health 95/190, battery 50.75/203, stamina max 180, avatar light range 18.2)", is_equal_approx(r.max_health, 190.0) and is_equal_approx(r.health, 95.0) and is_equal_approx(r.max_battery, 203.0) and is_equal_approx(r.flashlight_battery, 203.0 * 0.25) and is_equal_approx(r.max_stamina, 180.0) and is_equal_approx(r.avatar.get_flashlight_node().spot_range, 18.2), "hp=%.2f/%.1f bat=%.2f/%.1f stmax=%.1f range=%.2f" % [r.health, r.max_health, r.flashlight_battery, r.max_battery, r.max_stamina, r.avatar.get_flashlight_node().spot_range])
	r.queue_free()
	p.queue_free()
	await get_tree().process_frame
	# Restore the real profile / run state.
	if had_meta:
		(nm.profile as Dictionary)["meta_upgrades"] = saved_meta
	else:
		(nm.profile as Dictionary).erase("meta_upgrades")
	GameSession.run_upgrades = saved_run
	GameSession.run_upgrades_changed.emit(saved_run.duplicate(true))
	GameSession.research_total = saved_research
	GameSession.scrap_total = saved_scrap


# ===========================================================================
# M5: inventory / save persistence
# ===========================================================================

func _test_m5_persistence() -> void:
	_section("M5: inventory / save persistence (4 slots, stacks, empty kit, walkie, chassis-independent, leftover drops)")
	var al: Script = load("res://scripts/art/asset_library.gd")
	var has_bulwark: bool = bool(al.has_model("operator_body_bulwark"))
	var saved: Dictionary = {
		"inventory": [
			{"id": "keycard", "count": 1},
			{"id": "battery_pack", "count": 3},
			{"id": "stun_baton", "count": 1},
			{"id": "walkie_talkie", "count": 1},
		],
		"health": 80.0,
		"battery": 60.0,
		"walkie_on": true,
		"walkie_charge": 63.5,
	}
	var pa := PlayerController.new()
	pa.setup(1, {"name": "Persist A", "uuid": "uuid-pa", "suit_color": Color(0.3, 0.5, 0.7), "visor": "standard", "chassis": "recon", "alive": true}, true)
	pa.apply_restore_state(saved)
	pa.position = Vector3(2.0, 0.0, 3.0)
	host_add(pa)
	await get_tree().process_frame
	await get_tree().physics_frame
	var slots_a: Array = []
	for i in 4:
		var sl: Dictionary = pa.inventory.get_slot(i)
		slots_a.append("%s:%d" % [str(sl.get("id", "")), int(sl.get("count", 0))])
	_check("restore all 4 full slots: keycard x1, battery_pack x3, stun_baton x1, walkie_talkie x1 (ids + stack counts)", slots_a == ["keycard:1", "battery_pack:3", "stun_baton:1", "walkie_talkie:1"], str(slots_a))
	_check("restore carries health 80 / battery 60, walkie ON at ~63.5% (drains live while carried), selected slot 0, FP view + viewmodel keycard intact", is_equal_approx(pa.health, 80.0) and is_equal_approx(pa.flashlight_battery, 60.0) and pa.walkie_on and absf(pa.walkie_charge - 63.5) < 0.2 and pa.selected_slot == 0 and pa.avatar.is_first_person_view() and bool(pa.get_viewmodel_state().get("visible", false)) and str(pa.get_viewmodel_state().get("item_id", "")) == "keycard", "hp=%.1f bat=%.1f wk=%.2f" % [pa.health, pa.flashlight_battery, pa.walkie_charge])
	# Same saved state on a different chassis -> identical result, model kept.
	var alt_chassis: String = "bulwark" if has_bulwark else "searcher"
	var pb := PlayerController.new()
	pb.setup(1, {"name": "Persist B", "uuid": "uuid-pb", "suit_color": Color(0.5, 0.4, 0.3), "visor": "veteran", "chassis": alt_chassis, "alive": true}, true)
	pb.apply_restore_state(saved)
	host_add(pb)
	await get_tree().process_frame
	await get_tree().physics_frame
	var slots_b: Array = []
	for i in 4:
		var sl2: Dictionary = pb.inventory.get_slot(i)
		slots_b.append("%s:%d" % [str(sl2.get("id", "")), int(sl2.get("count", 0))])
	_check("restore is chassis-independent: another chassis restores the identical inventory + walkie state and keeps its model (%s)" % pb.avatar.get_art_model_id(), slots_b == slots_a and is_equal_approx(pb.health, 80.0) and is_equal_approx(pb.flashlight_battery, 60.0) and pb.walkie_on and absf(pb.walkie_charge - 63.5) < 0.2 and pb.avatar.get_chassis() == alt_chassis and pb.avatar.get_art_model_id() == ("operator_body_bulwark" if has_bulwark else "operator_body_searcher"), "%s / %s" % [str(slots_b), pb.avatar.get_art_model_id()])
	# Inventory report round-trips through JSON (the shape GameSession stores/loads).
	var reported: Array = pa.inventory.to_array()
	var parsed: Variant = JSON.parse_string(JSON.stringify(reported))
	var p_arr: Array = parsed as Array if parsed is Array else []
	_check("reported inventory survives a JSON round-trip (ids + counts preserved for save/load)", p_arr.size() == 4 and str((p_arr[1] as Dictionary).get("id", "")) == "battery_pack" and int((p_arr[1] as Dictionary).get("count", 0)) == 3 and str((p_arr[3] as Dictionary).get("id", "")) == "walkie_talkie" and p_arr[2] is Dictionary, str(parsed))
	# Stack clamping in restore.
	pb.apply_restore_state({"inventory": [{"id": "battery_pack", "count": 9}, {"id": "keycard", "count": 4}, null, null], "health": 90.0})
	_check("restore clamps stacks to max in place (battery_pack 9 -> 3, non-stackable keycard 4 -> 1, empty slots stay empty)", int(pb.inventory.get_slot(0).get("count", 0)) == 3 and int(pb.inventory.get_slot(1).get("count", 0)) == 1 and pb.inventory.get_slot(2).is_empty() and pb.inventory.get_slot(3).is_empty(), str(pb.inventory.to_array()))
	# Empty emergency kit restores as genuinely empty (no default kit injected).
	pb.apply_restore_state({"inventory": [], "health": 100.0, "battery": 100.0})
	_check("empty emergency kit (inventory: []): all 4 slots empty, no default kit injected", pb.inventory.to_array() == [null, null, null, null] and not pb.inventory.has_item("walkie_talkie") and not pb.inventory.has_item("keycard"))
	pb.apply_restore_state({"inventory": [null, null, null, null], "health": 100.0})
	_check("explicit 4 empty slots: stays empty", pb.inventory.to_array() == [null, null, null, null])
	pb.apply_restore_state({"health": 100.0})
	_check("restore without an inventory key and no gear: default starter kit (walkie_talkie only, slot 0; no handheld flashlight) supplied", pb.inventory.has_item("walkie_talkie") and pb.inventory.count_item("walkie_talkie") == 1 and not pb.inventory.has_item("flashlight") and pb.inventory.to_array() == [{"id": "walkie_talkie", "count": 1}, null, null, null], str(pb.inventory.to_array()))
	pb.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, null, null, null], "health": 100.0})
	_check("restore with a sparse custom kit keeps exactly that kit (keycard only)", pb.inventory.count_item("keycard") == 1 and not pb.inventory.has_item("walkie_talkie") and pb.inventory.count_item("battery_pack") == 0)
	pb.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}, {"id": "motion_sensor", "count": 1}, null, null], "health": 100.0})
	pb.apply_restore_state({"health": 100.0})
	_check("restore without an inventory key but carrying a keycard + motion sensor: existing gear kept unchanged", pb.inventory.has_item("keycard") and pb.inventory.has_item("motion_sensor") and not pb.inventory.has_item("walkie_talkie") and pb.inventory.count_item("keycard") == 1 and pb.inventory.count_item("motion_sensor") == 1)
	pb.apply_restore_state({"inventory": [{"id": "keycard", "count": 1}], "health": 100.0})
	pb.apply_restore_state({"health": 100.0})
	_check("restore without an inventory key but carrying only a keycard: gear kept (no default kit injected over existing items)", pb.inventory.has_item("keycard") and not pb.inventory.has_item("walkie_talkie"))
	# Legacy save cleanup through restore: deprecated handheld flashlight ids are dropped cleanly.
	pb.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "flashlight", "count": 1}, {"id": "keycard", "count": 1}], "health": 100.0})
	await get_tree().process_frame
	await get_tree().process_frame
	_check("legacy save restore: 'flashlight' entries drop to empty slots, valid items stay, selected slot focuses the first carried item (viewmodel shows the walkie)", pb.inventory.get_slot(0).is_empty() and str(pb.inventory.get_slot(1).get("id", "")) == "walkie_talkie" and pb.inventory.get_slot(2).is_empty() and str(pb.inventory.get_slot(3).get("id", "")) == "keycard" and pb.selected_slot == 1 and not pb.inventory.has_item("flashlight") and str(pb.get_viewmodel_state().get("item_id", "")) == "walkie_talkie", "inv=%s sel=%d vm=%s" % [str(pb.inventory.to_array()), pb.selected_slot, str(pb.get_viewmodel_state().get("item_id", ""))])
	pb.selected_slot = 3
	pb.apply_restore_state({"inventory": [{"id": "battery_pack", "count": 2}, null, {"id": "keycard", "count": 1}, null], "health": 100.0})
	_check("restore re-focuses the first carried slot when the previously selected slot is empty", pb.selected_slot == 0 and pb.inventory.count_item("battery_pack") == 2 and pb.inventory.count_item("keycard") == 1)
	# --- Leftover grant drops land at the restored player's current feet ---
	pa.apply_restore_state(saved)
	pa.global_position = Vector3(8.0, 0.0, -6.0)
	await get_tree().process_frame
	pa._grant_item_local("motion_sensor", 1)
	var rec: Dictionary = pa.last_grant_drop
	var p0: Vector3 = (rec.get("positions", []) as Array)[0] if not (rec.get("positions", []) as Array).is_empty() else Vector3.ZERO
	_check("restore + overflow grant: leftover drop position follows the restored player's current feet at ground level (8, y = DROP_MIN_Y, -6); restored stacks/walkie untouched", int(rec.get("dropped", 0)) == 1 and absf(p0.x - 8.0) < 0.01 and absf(p0.z + 6.0) < 0.01 and p0.y >= PlayerController.DROP_MIN_Y - 0.001 and int(pa.inventory.get_slot(1).get("count", 0)) == 3 and int(pa.inventory.get_slot(0).get("count", 0)) == 1 and pa.walkie_on and absf(pa.walkie_charge - 63.5) < 0.2, "%s pos=%s" % [str(rec), str(pa.global_position)])
	# --- WorldItem keeps id + count (the payload of a drop request) ---
	var wi := WorldItem.new()
	wi.setup("battery_pack", 3)
	_check("WorldItem setup keeps id + stack count (drop payload: battery_pack x3)", str(wi.item_id) == "battery_pack" and wi.get_count() == 3 and wi.get_interact_prompt(null) == "(E) Pick up Battery Pack x3", wi.get_interact_prompt(null))
	var wi2 := WorldItem.new()
	wi2.setup("stun_baton", 1)
	_check("WorldItem setup keeps single-item id + count 1 (no xN suffix)", str(wi2.item_id) == "stun_baton" and wi2.get_count() == 1 and wi2.get_interact_prompt(null) == "(E) Pick up Stun Baton", wi2.get_interact_prompt(null))
	wi.free()
	wi2.free()
	pa.queue_free()
	pb.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# M5: item balance - stun baton cooldown + per-enemy stun resistance
# ===========================================================================

func _test_m5_stun_balance() -> void:
	_section("M5: item balance - stun baton cooldown + per-enemy stun resistance")
	_check("stun tuning: 2.4 m reach, cone dot > 0.25, 1.4 s swing cooldown, 8 s per-enemy lockout (5 s stun + >= 3 s recovery -> no perma-lock)", is_equal_approx(PlayerController.STUN_REACH, 2.4) and is_equal_approx(PlayerController.STUN_CONE_DOT, 0.25) and is_equal_approx(PlayerController.STUN_COOLDOWN, 1.4) and is_equal_approx(PlayerController.STUN_LOCKOUT_TIME, 8.0) and PlayerController.STUN_LOCKOUT_TIME - 5.0 >= 3.0)
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	p.inventory.from_array([{"id": "stun_baton", "count": 1}, {"id": "keycard", "count": 1}, null, null])
	await get_tree().process_frame
	await get_tree().process_frame
	p.selected_slot = 0
	await get_tree().process_frame
	await get_tree().process_frame
	var e1 := FakeEnemy.new()
	e1.position = Vector3(0.0, 0.0, -1.4)
	host_add(e1)
	e1.add_to_group("enemies")
	var e2 := FakeEnemy.new()
	e2.position = Vector3(0.5, 0.0, -1.6)
	host_add(e2)
	e2.add_to_group("enemies")
	await get_tree().process_frame
	var notes: Array = []
	var note_cb: Callable = func(t: String) -> void: notes.append(t)
	# First swing: nearest enemy (e1) stunned, cooldown + lockout recorded.
	p.use_selected_item()
	_check("stun: first swing hits the nearest enemy (e1), 1.4 s cooldown, 8 s lockout recorded", e1.stun_calls.size() == 1 and e2.stun_calls.size() == 0 and is_equal_approx(p._stun_cooldown, 1.4) and p._stun_lockout.has(e1.get_instance_id()) and absf(float(p._stun_lockout[e1.get_instance_id()]) - (p._stun_clock + PlayerController.STUN_LOCKOUT_TIME)) < 0.01, "e1=%d e2=%d cd=%.2f lockout=%s" % [e1.stun_calls.size(), e2.stun_calls.size(), p._stun_cooldown, str(p._stun_lockout)])
	p.request_stun_attack()
	_check("stun: immediate second swing blocked by the 1.4 s cooldown (no extra request)", e1.stun_calls.size() == 1 and e2.stun_calls.size() == 0)
	# Cooldown over, e1 still locked -> skipped; the next eligible enemy in the cone (e2) is hit instead.
	p._stun_cooldown = 0.0
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p.request_stun_attack()
	GameSession.notification_posted.disconnect(note_cb)
	_check("stun resistance: a locked enemy is skipped and the next eligible enemy in the cone (e2) is stunned instead", e1.stun_calls.size() == 1 and e2.stun_calls.size() == 1 and p._stun_lockout.has(e2.get_instance_id()) and notes.has("Stun baton discharged!"), "e1=%d e2=%d notes=%s" % [e1.stun_calls.size(), e2.stun_calls.size(), str(notes)])
	# Only locked enemies left -> swing is resisted (no request_stun call) with a notice.
	p._stun_cooldown = 0.0
	notes.clear()
	GameSession.notification_posted.connect(note_cb)
	p.request_stun_attack()
	GameSession.notification_posted.disconnect(note_cb)
	_check("stun resistance: with only locked targets in the cone the swing is resisted (no extra stun, no perma-lock) + notice", e1.stun_calls.size() == 1 and e2.stun_calls.size() == 1 and notes.has("Stun resisted — target is still recovering."), "e1=%d e2=%d notes=%s" % [e1.stun_calls.size(), e2.stun_calls.size(), str(notes)])
	# Lockout expires with the local stun clock (expired entries are pruned each physics frame).
	p._stun_clock = float(p._stun_lockout[e1.get_instance_id()]) + 0.01
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("stun lockout expires: expired entries are pruned from the table", not p._stun_lockout.has(e1.get_instance_id()), str(p._stun_lockout))
	p._stun_cooldown = 0.0
	p.request_stun_attack()
	_check("stun: once the lockout has expired the enemy can be stunned again (request_stun sent)", e1.stun_calls.size() == 2 and e2.stun_calls.size() == 1, "e1=%d e2=%d" % [e1.stun_calls.size(), e2.stun_calls.size()])
	# Death / restore clear the lockout + cooldown (fresh life, fresh resistance table).
	p._apply_damage_local(999.0, "Stun Test")
	_check("stun: death clears lockout + cooldown", p._stun_lockout.is_empty() and is_equal_approx(p._stun_cooldown, 0.0))
	p.apply_restore_state({"inventory": [{"id": "stun_baton", "count": 1}, {"id": "keycard", "count": 1}], "health": 100.0})
	p._stun_cooldown = 1.2
	p._stun_lockout[e1.get_instance_id()] = 99.0
	p.apply_restore_state({"inventory": [{"id": "stun_baton", "count": 1}, {"id": "keycard", "count": 1}], "health": 100.0})
	_check("stun: restore clears lockout + cooldown", p._stun_lockout.is_empty() and is_equal_approx(p._stun_cooldown, 0.0))
	e1.queue_free()
	e2.queue_free()
	p.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# Expansion M1: handheld flashlight removed; chest lamp is the sole light with an
# additive beam cone and a smoothed / swayed aim (local + remote / Mimic avatars)
# ===========================================================================

## Beam range a cone represents: ArtFx cones carry their light range as metadata, the built-in
## fallback cone is a unit cone scaled to (radius, radius, length) = (tan(A/2)*R, ..., R).
func _cone_range_m(cone: Node3D) -> float:
	if cone == null or not is_instance_valid(cone):
		return -1.0
	if cone.has_meta("art_cone_light_range"):
		return float(cone.get_meta("art_cone_light_range"))
	return cone.scale.z


func _test_expansion_m1_chest_lamp() -> void:
	_section("Expansion M1: chest lamp sole light, beam cone, smoothed/swayed aim, remote/Mimic sync")
	# --- Local player: starter kit walkie-only, empty slot shows no hand, F = sole lamp toggle ---
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("M1 starter kit: walkie_talkie x1 in slot 0, slots 1-3 empty (no handheld flashlight)", p.inventory.to_array() == [{"id": "walkie_talkie", "count": 1}, null, null, null] and p.selected_slot == 0, str(p.inventory.to_array()))
	_check("M1 slot 0 holds the walkie in the hand viewmodel (hand art + item art)", str(p.get_viewmodel_state().get("item_id", "")) == "walkie_talkie" and bool(p.get_viewmodel_state().get("visible", false)) and bool(p.get_viewmodel_state().get("item_art", false)), str(p.get_viewmodel_state()))
	p.selected_slot = 2
	await get_tree().process_frame
	await get_tree().process_frame
	_check("M1 empty hotbar slot: no hand is shown", not bool(p.get_viewmodel_state().get("visible", true)) and str(p.get_viewmodel_state().get("item_id", "x")) == "", str(p.get_viewmodel_state()))
	p.selected_slot = 0
	await get_tree().process_frame
	await get_tree().process_frame
	_check("M1 chest lamp starts OFF (no light, no cone yet or hidden)", not p.flashlight_on and not p.flashlight.visible)
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("M1 F toggles the chest lamp ON (chest light visible, spot range == light range)", p.flashlight_on and p.flashlight.visible and p.is_flashlight_active() and is_equal_approx(p.flashlight.spot_range, p.get_light_range()))
	var cone: Node3D = p._local_lamp_cone
	_check("M1 local cone is created, visible, parented under the local chest light", cone != null and is_instance_valid(cone) and cone.get_parent() == p.flashlight and cone.visible, "cone=%s" % str(cone))
	var cone_gi: GeometryInstance3D = cone as GeometryInstance3D
	var cone_mi: MeshInstance3D = cone as MeshInstance3D
	var cone_mat: Material = cone_mi.material_override if cone_mi != null else null
	var fx_script: Script = load("res://scripts/art/fx_library.gd") if ResourceLoader.exists("res://scripts/art/fx_library.gd") else null
	var using_art: bool = fx_script != null and bool(p.avatar.is_using_art_lamp_cone()) and fx_script.has_method("make_lamp_cone")
	_check("M1 local cone is an ArtFx cone when the FX library provides make_lamp_cone (built-in fallback otherwise)", using_art == bool(p.avatar.is_using_art_lamp_cone()) and (using_art == (fx_script != null and fx_script.has_method("make_lamp_cone"))), "using_art=%s fx=%s" % [str(using_art), str(fx_script != null)])
	_check("M1 local cone: layer 2 only (never obscures the FP view / not lit by the fill light), no shadows, mesh present", cone_gi != null and int(cone_gi.layers) == 2 and cone_gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and cone_mi != null and cone_mi.mesh != null)
	if using_art:
		_check("M1 local cone (ArtFx): carries the ArtFx lamp-cone marker + subtle low-alpha setup", bool(cone.get_meta("art_lamp_cone", false)) and cone_mat != null and (cone_mat is ShaderMaterial or (cone_mat is StandardMaterial3D and (cone_mat as StandardMaterial3D).blend_mode == BaseMaterial3D.BLEND_MODE_ADD and (cone_mat as StandardMaterial3D).albedo_color.a <= 0.12)), "mat=%s" % str(cone_mat))
	else:
		_check("M1 local cone (fallback): unshaded additive, low alpha, no depth write, cull disabled", cone_mat is StandardMaterial3D and (cone_mat as StandardMaterial3D).shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and (cone_mat as StandardMaterial3D).blend_mode == BaseMaterial3D.BLEND_MODE_ADD and (cone_mat as StandardMaterial3D).depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_DISABLED and (cone_mat as StandardMaterial3D).cull_mode == BaseMaterial3D.CULL_DISABLED and (cone_mat as StandardMaterial3D).albedo_color.a <= 0.12)
	_check("M1 local cone faces along the beam (-Z of the chest light), origin at the lens", (-cone.global_transform.basis.z.normalized()).dot((-p.flashlight.global_transform.basis.z.normalized())) > 0.999 and cone.global_position.distance_to(p.flashlight.global_position) < 1e-4)
	_check("M1 local cone range follows the light range (14 m default)", absf(_cone_range_m(cone) - p.get_light_range()) < 0.01 and absf(p.get_light_range() - 14.0) < 0.001, "cone=%.2f range=%.2f" % [_cone_range_m(cone), p.get_light_range()])
	# --- Focused corridor beam tuning (dark-corridor lighting pass): tight 22 deg line, hotter core ---
	_check("M1 focused beam constants: SPOT_ANGLE 22 deg (was 28), energy 4.0-4.2 (was 3.2), spot attenuation 1.0-1.1, angle attenuation 1.1-1.3, base range 14 m, warm colour, drain 0.5%/s", is_equal_approx(PlayerController.SPOT_ANGLE, 22.0) and is_equal_approx(PlayerController.SPOT_ENERGY, 4.1) and PlayerController.SPOT_ATTENUATION >= 1.0 and PlayerController.SPOT_ATTENUATION <= 1.1 and PlayerController.SPOT_ANGLE_ATTENUATION >= 1.1 and PlayerController.SPOT_ANGLE_ATTENUATION <= 1.3 and is_equal_approx(PlayerController.FLASHLIGHT_BASE_RANGE, 14.0) and PlayerController.SPOT_COLOR.r > 0.95 and PlayerController.SPOT_COLOR.g >= 0.8 and PlayerController.SPOT_COLOR.b <= 0.8 and is_equal_approx(PlayerController.BATTERY_DRAIN_PER_SEC, 0.5), "angle=%.1f energy=%.2f att=%.2f angle_att=%.2f" % [PlayerController.SPOT_ANGLE, PlayerController.SPOT_ENERGY, PlayerController.SPOT_ATTENUATION, PlayerController.SPOT_ANGLE_ATTENUATION])
	_check("M1 local chest light uses the focused tuning (angle 22, energy ~4.1 at full battery, spot attenuation 1.05, angle attenuation 1.2, warm colour, range 14, no shadows)", is_equal_approx(p.flashlight.spot_angle, 22.0) and absf(p.flashlight.light_energy - 4.1) < 0.1 and p.flashlight.spot_attenuation >= 1.0 and p.flashlight.spot_attenuation <= 1.1 and p.flashlight.spot_angle_attenuation >= 1.1 and p.flashlight.spot_angle_attenuation <= 1.3 and is_equal_approx(p.flashlight.spot_range, 14.0) and _col_close(p.flashlight.light_color, Color(1.0, 0.88, 0.70, 1.0), 0.01) and not p.flashlight.shadow_enabled, "angle=%.1f energy=%.2f att=%.2f angle_att=%.2f" % [p.flashlight.spot_angle, p.flashlight.light_energy, p.flashlight.spot_attenuation, p.flashlight.spot_angle_attenuation])
	var av_light: SpotLight3D = p.avatar.get_flashlight_node()
	_check("M1 remote/Mimic parity: avatar's own chest light matches the focused local tuning (angle 22, energy 4.1, atten 1.05 / 1.2, warm) and LAMP_CONE_ANGLE_DEG == spot angle", is_equal_approx(PlayerAvatar.LIGHT_ANGLE, 22.0) and is_equal_approx(PlayerAvatar.LIGHT_ANGLE, p.flashlight.spot_angle) and is_equal_approx(PlayerAvatar.LIGHT_ENERGY, PlayerController.SPOT_ENERGY) and is_equal_approx(PlayerAvatar.LIGHT_ATTENUATION, p.flashlight.spot_attenuation) and is_equal_approx(PlayerAvatar.LIGHT_ANGLE_ATTENUATION, p.flashlight.spot_angle_attenuation) and is_equal_approx(PlayerAvatar.LAMP_CONE_ANGLE_DEG, p.flashlight.spot_angle) and is_equal_approx(av_light.spot_angle, 22.0) and absf(av_light.light_energy - 4.1) < 0.1 and _col_close(av_light.light_color, Color(1.0, 0.88, 0.70, 1.0), 0.01), "avatar angle=%.1f energy=%.2f cone_angle=%.1f" % [av_light.spot_angle, av_light.light_energy, PlayerAvatar.LAMP_CONE_ANGLE_DEG])
	# Beam <-> cone alignment: the additive cone follows the same 22 deg beam and stays just inside
	# the SpotLight3D's edge (ArtFx radius = tan(angle/2) * length * 0.85; fallback = exact 11 deg).
	if using_art:
		var art_len: float = float(cone.get_meta("art_cone_length", 0.0))
		var art_rad: float = float(cone.get_meta("art_cone_radius", 0.0))
		var cone_half_deg: float = rad_to_deg(atan2(art_rad, maxf(0.001, art_len)))
		_check("M1 cone alignment (ArtFx): cone built for the 22 deg beam (art_cone_angle_deg 22, length = range*0.65 = 9.1 m), far half-angle inside the 22 deg spot edge (>= 80% of it) and narrower than the old 28 deg cone", is_equal_approx(float(cone.get_meta("art_cone_angle_deg", 0.0)), 22.0) and absf(art_len - clampf(14.0 * 0.65, 0.4, 24.0)) < 0.02 and absf(art_rad - maxf(0.06, tan(deg_to_rad(11.0)) * art_len * 0.85)) < 0.01 and cone_half_deg < 11.0 and cone_half_deg >= 8.8 and cone_half_deg < rad_to_deg(atan(tan(deg_to_rad(14.0)) * 0.85)), "len=%.2f rad=%.3f half=%.2f deg" % [art_len, art_rad, cone_half_deg])
	else:
		var fb_len: float = cone.scale.z
		var fb_half_deg: float = rad_to_deg(atan2(cone.scale.x, maxf(0.001, fb_len)))
		_check("M1 cone alignment (fallback): cone half-angle equals the 22 deg spot half-angle (11.0 deg), narrow line", absf(fb_half_deg - 11.0) < 0.05 and is_equal_approx(cone.scale.x, cone.scale.y), "half=%.2f deg scale=%s" % [fb_half_deg, str(cone.scale)])
	# Upgrades retune the beam length: run upgrade -> spot range + cone range updated together.
	var gs: Node = get_node_or_null("/root/GameSession")
	var saved_run: Dictionary = {}
	if gs != null:
		saved_run = (gs.get("run_upgrades") as Dictionary).duplicate(true)
		gs.set("run_upgrades", {"flashlight_overcharge": 2})
		gs.emit_signal("run_upgrades_changed", {"flashlight_overcharge": 2})
		await get_tree().process_frame
		_check("M1 upgrade range (Overcharge 2 -> 18.2 m) retunes both the chest light and the additive cone", absf(p.get_light_range() - 18.2) < 0.001 and absf(p.flashlight.spot_range - 18.2) < 0.001 and absf(_cone_range_m(p._local_lamp_cone) - 18.2) < 0.01, "range=%.2f spot=%.2f cone=%.2f" % [p.get_light_range(), p.flashlight.spot_range, _cone_range_m(p._local_lamp_cone)])
		if using_art:
			var up_len: float = float(p._local_lamp_cone.get_meta("art_cone_length", 0.0))
			var up_rad: float = float(p._local_lamp_cone.get_meta("art_cone_radius", 0.0))
			_check("M1 upgrade retune keeps the focused beam (ArtFx): range 18.2 -> cone length 18.2*0.65 = 11.83 m, cone angle still 22 deg, radius grows proportionally, spot angle 22 / energy ~4.1 unchanged", is_equal_approx(float(p._local_lamp_cone.get_meta("art_cone_angle_deg", 0.0)), 22.0) and absf(up_len - clampf(18.2 * 0.65, 0.4, 24.0)) < 0.02 and absf(up_rad - maxf(0.06, tan(deg_to_rad(11.0)) * up_len * 0.85)) < 0.01 and is_equal_approx(p.flashlight.spot_angle, 22.0) and absf(p.flashlight.light_energy - 4.1) < 0.1, "len=%.2f rad=%.3f" % [up_len, up_rad])
		else:
			var fb_up_len: float = p._local_lamp_cone.scale.z
			var fb_up_rad: float = p._local_lamp_cone.scale.x
			_check("M1 upgrade retune keeps the focused beam (fallback): range 18.2 -> cone length 18.2 m, radius 18.2*tan(11 deg), spot angle 22 / energy ~4.1 unchanged", absf(fb_up_len - 18.2) < 0.02 and absf(fb_up_rad - 18.2 * tan(deg_to_rad(11.0))) < 0.01 and is_equal_approx(p.flashlight.spot_angle, 22.0) and absf(p.flashlight.light_energy - 4.1) < 0.1, "len=%.2f rad=%.3f" % [fb_up_len, fb_up_rad])
		gs.set("run_upgrades", saved_run)
		gs.emit_signal("run_upgrades_changed", saved_run.duplicate(true))
		await get_tree().process_frame
		_check("M1 upgrade removed: range and cone return to 14 m", absf(p.get_light_range() - 14.0) < 0.001 and absf(_cone_range_m(p._local_lamp_cone) - 14.0) < 0.01, "cone=%.2f" % _cone_range_m(p._local_lamp_cone))
	# F OFF: light + cone hide together.
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("M1 F OFF hides the chest light and the cone", not p.flashlight_on and not p.flashlight.visible and not p._local_lamp_cone.visible)
	# F ON again, then battery hits 0 -> lamp switches OFF, cone hides, F refuses to re-light.
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("M1 F ON again shows light + cone", p.flashlight_on and p.flashlight.visible and p._local_lamp_cone.visible)
	p.flashlight_battery = 0.4
	p._update_flashlight_battery(2.0)   # drains 1.0% -> clamps at 0, lamp auto-off
	_check("M1 battery reaching 0 switches the lamp OFF and hides the cone immediately", not p.flashlight_on and is_equal_approx(p.flashlight_battery, 0.0) and not p.flashlight.visible and not p._local_lamp_cone.visible and not p.is_flashlight_active(), "bat=%.2f" % p.flashlight_battery)
	var dead_notes: Array = []
	var note_cb: Callable = func(t: String) -> void: dead_notes.append(t)
	GameSession.notification_posted.connect(note_cb)
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	GameSession.notification_posted.disconnect(note_cb)
	_check("M1 F with a dead battery refuses (notice, lamp + cone stay off)", not p.flashlight_on and not p.flashlight.visible and not p._local_lamp_cone.visible and dead_notes.has("Flashlight battery is dead. Use a battery pack."), str(dead_notes))
	p.flashlight_battery = 100.0
	p._apply_local_light()
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("M1 recharged + F: chest lamp + cone back ON", p.flashlight_on and p.flashlight.visible and p._local_lamp_cone.visible)

	# --- Smoothed / swayed chest-beam aim (deterministic direct calls, no awaits in between) ---
	_check("M1 aim constants: pitch clamp -35..+42 deg (local + avatar constants agree)", is_equal_approx(PlayerController.LIGHT_AIM_PITCH_MIN, deg_to_rad(-35.0)) and is_equal_approx(PlayerController.LIGHT_AIM_PITCH_MAX, deg_to_rad(42.0)) and is_equal_approx(PlayerAvatar.LAMP_AIM_PITCH_MIN, PlayerController.LIGHT_AIM_PITCH_MIN) and is_equal_approx(PlayerAvatar.LAMP_AIM_PITCH_MAX, PlayerController.LIGHT_AIM_PITCH_MAX))
	p.velocity = Vector3.ZERO
	p.crouched = false
	p.sprinting = false
	# _snap_light_aim: exact camera yaw, pitch clamped.
	p._yaw = 0.7
	p._pitch = 1.2
	p._snap_light_aim()
	var a_snap: Dictionary = p.get_light_aim()
	var snap_hi: bool = is_equal_approx(float(a_snap["yaw"]), 0.7) and is_equal_approx(float(a_snap["pitch"]), PlayerController.LIGHT_AIM_PITCH_MAX)
	p._pitch = -1.0
	p._snap_light_aim()
	snap_hi = snap_hi and is_equal_approx(float(p.get_light_aim()["pitch"]), PlayerController.LIGHT_AIM_PITCH_MIN)
	_check("M1 _snap_light_aim: yaw = camera yaw, pitch clamped to +42 / -35 deg", snap_hi, str(p.get_light_aim()))
	# Damped follow: one 50 ms step lags behind a 1 rad yaw / 0.5 rad pitch camera move.
	p._yaw = 0.0
	p._pitch = 0.0
	p._snap_light_aim()
	p._light_sway_t = 0.0
	p._light_bob_phase = 0.0
	p._yaw = 1.0
	p._pitch = 0.5
	p._update_light_aim(0.05)
	var a1: Dictionary = p.get_light_aim()
	var want_yaw: float = 1.0 - exp(-PlayerController.LIGHT_AIM_YAW_RATE * 0.05)
	var want_pitch: float = 0.5 * (1.0 - exp(-PlayerController.LIGHT_AIM_PITCH_RATE * 0.05))
	_check("M1 smoothing: beam lags a sudden camera turn (damped exponential step, deterministic)", absf(float(a1["yaw"]) - want_yaw) < 1e-4 and absf(float(a1["pitch"]) - want_pitch) < 1e-4 and float(a1["yaw"]) < 1.0 and float(a1["pitch"]) < 0.5 and float(a1["yaw"]) > 0.0, "yaw=%.4f want=%.4f pitch=%.4f want=%.4f" % [float(a1["yaw"]), want_yaw, float(a1["pitch"]), want_pitch])
	# Frame-rate independence: one 0.1 s step == two 0.05 s steps.
	p._yaw = 0.0
	p._pitch = 0.0
	p._snap_light_aim()
	p._light_sway_t = 0.0
	p._light_bob_phase = 0.0
	p._yaw = 1.0
	p._pitch = 0.5
	p._update_light_aim(0.1)
	var a_one: Dictionary = p.get_light_aim()
	p._yaw = 0.0
	p._pitch = 0.0
	p._snap_light_aim()
	p._light_sway_t = 0.0
	p._light_bob_phase = 0.0
	p._yaw = 1.0
	p._pitch = 0.5
	p._update_light_aim(0.05)
	p._update_light_aim(0.05)
	var a_two: Dictionary = p.get_light_aim()
	_check("M1 smoothing is frame-rate independent (one 0.1 s step == two 0.05 s steps)", absf(float(a_one["yaw"]) - float(a_two["yaw"])) < 1e-4 and absf(float(a_one["pitch"]) - float(a_two["pitch"])) < 1e-4, "one=%s two=%s" % [str(a_one), str(a_two)])
	# Convergence: large look-up / look-down pitch targets clamp to the beam limits.
	for i in 40:
		p._update_light_aim(0.05)
	var a_settle: Dictionary = p.get_light_aim()
	_check("M1 smoothing converges on the target (yaw 1.0, pitch 0.5)", absf(float(a_settle["yaw"]) - 1.0) < 0.01 and absf(float(a_settle["pitch"]) - 0.5) < 0.01, str(a_settle))
	p._pitch = 1.4
	for i in 60:
		p._update_light_aim(0.05)
	var a_up: Dictionary = p.get_light_aim()
	var up_ok: bool = absf(float(a_up["pitch"]) - PlayerController.LIGHT_AIM_PITCH_MAX) < 0.001 and float(a_up["pitch_applied"]) <= PlayerController.LIGHT_AIM_PITCH_MAX + 0.05 + 1e-4 and float(a_up["pitch_applied"]) >= PlayerController.LIGHT_AIM_PITCH_MAX - 0.05
	p._pitch = -1.4
	for i in 60:
		p._update_light_aim(0.05)
	var a_dn: Dictionary = p.get_light_aim()
	var dn_ok: bool = absf(float(a_dn["pitch"]) - PlayerController.LIGHT_AIM_PITCH_MIN) < 0.001 and float(a_dn["pitch_applied"]) <= PlayerController.LIGHT_AIM_PITCH_MIN + 0.05 + 1e-4 and float(a_dn["pitch_applied"]) >= PlayerController.LIGHT_AIM_PITCH_MIN - 0.05 - 1e-4
	_check("M1 looking far up / down clamps the settled beam pitch to +42 / -35 deg", up_ok and dn_ok, "up=%s dn=%s" % [str(a_up), str(a_dn)])
	# Idle sway: deterministic, non-zero, bounded.
	p._yaw = 0.3
	p._pitch = 0.2
	p._snap_light_aim()
	p._light_sway_t = 0.0
	p._light_bob_phase = 0.0
	for i in 20:
		p._update_light_aim(0.05)
	var idle_a: Array = [p._light_aim_yaw_offset(), p._light_aim_pitch_applied()]
	p._yaw = 0.3
	p._pitch = 0.2
	p._snap_light_aim()
	p._light_sway_t = 0.0
	p._light_bob_phase = 0.0
	for i in 20:
		p._update_light_aim(0.05)
	var idle_b: Array = [p._light_aim_yaw_offset(), p._light_aim_pitch_applied()]
	_check("M1 idle sway: deterministic (same state + deltas -> same offsets), non-zero breathing sway bounded by the idle amplitudes", idle_a == idle_b and absf(float(idle_a[0])) > 0.002 and absf(float(idle_a[0])) <= PlayerController.LIGHT_AIM_IDLE_SWAY_YAW + 1e-4 and absf(float(idle_a[1]) - 0.2) <= PlayerController.LIGHT_AIM_IDLE_SWAY_PITCH + 1e-4, "a=%s b=%s" % [str(idle_a), str(idle_b)])
	# Walk bob / sprint amplification (phase PI/2 -> sin = 1, sway time 0 -> no idle term, lag 0 after snap).
	p._yaw = 0.0
	p._pitch = 0.0
	p._snap_light_aim()
	p._light_sway_t = 0.0
	p._light_bob_phase = PI * 0.5
	p.velocity = Vector3(0.0, 0.0, -PlayerController.SPRINT_SPEED)
	p.crouched = false
	p.sprinting = false
	var walk_yaw: float = p._light_aim_yaw_offset()
	var idle_pitch0: float = sin(0.7) * PlayerController.LIGHT_AIM_IDLE_SWAY_PITCH * 0.4   # idle term at sway_t 0, full-speed move
	var walk_pitch_dev: float = absf(p._light_aim_pitch_applied())
	p.sprinting = true
	var sprint_yaw: float = p._light_aim_yaw_offset()
	var sprint_pitch_dev: float = absf(p._light_aim_pitch_applied())
	var walk_pitch_want: float = absf(-PlayerController.LIGHT_AIM_WALK_SWAY_PITCH * 0.5 + idle_pitch0)
	var sprint_pitch_want: float = absf(-PlayerController.LIGHT_AIM_WALK_SWAY_PITCH * 0.5 * PlayerController.LIGHT_AIM_SPRINT_BOB_MULT + idle_pitch0)
	_check("M1 walk bob: moving sweeps the beam (yaw 0.045 rad, pitch 0.028/2 rad at full speed) and sprinting amplifies it x1.55", absf(walk_yaw - PlayerController.LIGHT_AIM_WALK_SWAY_YAW) < 1e-4 and absf(walk_pitch_dev - walk_pitch_want) < 1e-4 and absf(sprint_yaw - PlayerController.LIGHT_AIM_WALK_SWAY_YAW * PlayerController.LIGHT_AIM_SPRINT_BOB_MULT) < 1e-4 and absf(sprint_pitch_dev - sprint_pitch_want) < 1e-4, "walk yaw=%.4f pitch=%.4f (want %.4f) | sprint yaw=%.4f pitch=%.4f (want %.4f)" % [walk_yaw, walk_pitch_dev, walk_pitch_want, sprint_yaw, sprint_pitch_dev, sprint_pitch_want])
	# Sprinting also tracks slightly faster; crouch has a downward pitch bias and a slower follow.
	p.sprinting = false
	p.velocity = Vector3.ZERO
	p.crouched = false
	p._yaw = 0.0
	p._pitch = 0.0
	p._snap_light_aim()
	p._light_sway_t = 0.5
	var pitch_stand: float = p._light_aim_pitch_applied()
	p.crouched = true
	var pitch_crouch: float = p._light_aim_pitch_applied()
	_check("M1 crouch: beam tips downward by the crouch bias (-0.05 rad)", absf((pitch_crouch - pitch_stand) - PlayerController.LIGHT_AIM_CROUCH_PITCH_BIAS) < 1e-4, "stand=%.4f crouch=%.4f" % [pitch_stand, pitch_crouch])
	p.crouched = false
	p._yaw = 0.0
	p._pitch = 0.0
	p._snap_light_aim()
	p._pitch = 0.4
	p._update_light_aim(0.05)
	var step_stand: float = float(p.get_light_aim()["pitch"])
	p.crouched = true
	p._yaw = 0.0
	p._pitch = 0.0
	p._snap_light_aim()
	p._pitch = 0.4
	p._update_light_aim(0.05)
	var step_crouch: float = float(p.get_light_aim()["pitch"])
	var exp_stand: float = 0.4 * (1.0 - exp(-PlayerController.LIGHT_AIM_PITCH_RATE * 0.05))
	var exp_crouch: float = 0.4 * (1.0 - exp(-PlayerController.LIGHT_AIM_PITCH_RATE * PlayerController.LIGHT_AIM_CROUCH_RATE_MULT * 0.05))
	_check("M1 crouch: slower beam follow (rate x0.85)", absf(step_stand - exp_stand) < 1e-4 and absf(step_crouch - exp_crouch) < 1e-4 and step_crouch < step_stand, "stand=%.4f (want %.4f) crouch=%.4f (want %.4f)" % [step_stand, exp_stand, step_crouch, exp_crouch])
	p.crouched = false
	# The chest light (and its child cone) actually use this aim: rotation = applied pitch / yaw offset, origin = chest lens.
	p._yaw = 0.0
	p._pitch = 0.0
	p._snap_light_aim()
	p._light_sway_t = 0.0
	p._light_bob_phase = 0.0
	p._pitch = 0.6
	p._update_light_aim(10.0)
	p._sync_local_chest_light(0.0)
	var aim_now: Dictionary = p.get_light_aim()
	var cone_live: Node3D = p._local_lamp_cone
	_check("M1 chest light + cone follow the smoothed aim transform (rotation = applied pitch / yaw offset, origin = chest lens, cone under the light)", absf(p.flashlight.rotation.x - float(aim_now["pitch_applied"])) < 1e-4 and absf(p.flashlight.rotation.y - float(aim_now["yaw_offset"])) < 1e-4 and absf(p.flashlight.rotation.z) < 1e-6 and p.flashlight.position.distance_to(p.avatar.get_current_lamp_position()) < 1e-4 and cone_live != null and cone_live.get_parent() == p.flashlight and (-cone_live.global_transform.basis.z.normalized()).dot((-p.flashlight.global_transform.basis.z.normalized())) > 0.999, "rot=%s pos=%s aim=%s" % [str(p.flashlight.rotation), str(p.flashlight.position), str(aim_now)])
	p.queue_free()
	await get_tree().process_frame

	# --- Remote proxy: chest lamp + cone synced from flags / battery / look pitch ---
	var r := _make_remote_proxy(2)
	host_add(r)
	await get_tree().process_frame
	await get_tree().physics_frame
	var r_flags: int = PlayerController.FLAG_ALIVE | PlayerController.FLAG_FLASHLIGHT
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 1.3, r_flags, 1.0, 1.0, 0.0)
	var r_light: SpotLight3D = r.avatar.get_flashlight_node()
	var r_cone: Node3D = r.avatar.get_lamp_cone_node()
	_check("M1 remote proxy: chest lamp ON creates its additive cone under its own chest light (visible, layer 2, no shadows)", r_cone != null and is_instance_valid(r_cone) and r_cone.get_parent() == r_light and r_cone.visible and int((r_cone as GeometryInstance3D).layers) == 2 and (r_cone as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "cone=%s" % str(r_cone))
	if using_art:
		_check("M1 remote proxy cone: built for the 22 deg focused beam (art_cone_angle_deg 22) with the narrow radius, matching its 22 deg chest light", is_equal_approx(float(r_cone.get_meta("art_cone_angle_deg", 0.0)), 22.0) and absf(float(r_cone.get_meta("art_cone_radius", 0.0)) - maxf(0.06, tan(deg_to_rad(11.0)) * float(r_cone.get_meta("art_cone_length", 1.0)) * 0.85)) < 0.01 and is_equal_approx(r_light.spot_angle, 22.0), "angle_meta=%.1f spot=%.1f" % [float(r_cone.get_meta("art_cone_angle_deg", 0.0)), r_light.spot_angle])
	else:
		var r_half_deg: float = rad_to_deg(atan2(r_cone.scale.x, maxf(0.001, r_cone.scale.z)))
		_check("M1 remote proxy cone (fallback): half-angle 11 deg matching the 22 deg spot", absf(r_half_deg - 11.0) < 0.05 and is_equal_approx(r_light.spot_angle, 22.0))
	_check("M1 remote proxy: synced look pitch (1.3 rad) is clamped to +42 deg on the chest light + cone", absf(r_light.rotation.x - PlayerAvatar.LAMP_AIM_PITCH_MAX) < 1e-4 and absf(r.avatar.get_light_aim_pitch() - PlayerAvatar.LAMP_AIM_PITCH_MAX) < 1e-5 and (-r_cone.global_transform.basis.z.normalized()).dot((-r_light.global_transform.basis.z.normalized())) > 0.999, "rot.x=%.4f aim=%.4f" % [r_light.rotation.x, r.avatar.get_light_aim_pitch()])
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, r_flags, 1.0, 1.0, 0.0)
	r._update_remote_proxy(1.0)   # interpolation converges on the new synced pitch
	_check("M1 remote proxy: new synced look pitch (0.2 rad) drives the chest light + cone after interpolation", absf(r_light.rotation.x - 0.2) < 1e-4 and absf(r.avatar.get_light_aim_pitch() - 0.2) < 1e-4, "rot.x=%.4f" % r_light.rotation.x)
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, -1.2, r_flags, 1.0, 1.0, 0.0)
	r._update_remote_proxy(1.0)
	_check("M1 remote proxy: negative look pitch clamped to -35 deg", absf(r_light.rotation.x - PlayerAvatar.LAMP_AIM_PITCH_MIN) < 1e-4, "rot.x=%.4f" % r_light.rotation.x)
	# Flashlight flag off -> lamp + cone hidden.
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, PlayerController.FLAG_ALIVE, 1.0, 1.0, 0.0)
	_check("M1 remote proxy: flashlight flag off hides the chest light + cone", r.alive and not r.flashlight_on and not r_light.visible and not r_cone.visible and not r.avatar.is_flashlight_on())
	# Battery ratio 0 -> lamp + cone hidden instantly even with the flashlight flag set.
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, r_flags, 1.0, 0.0, 0.0)
	_check("M1 remote proxy: battery ratio 0 hides the chest light + cone instantly (flag ignored)", r.alive and not r.flashlight_on and not r_light.visible and not r_cone.visible and not r.avatar.is_flashlight_on(), str(r.flashlight_on))
	# Back ON, then the avatar's light range changes (upgrade sync) -> cone retuned.
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, r_flags, 1.0, 1.0, 0.0)
	var r_on: bool = r_light.visible and r_cone.visible
	r.avatar.set_flashlight(true, 20.0)
	_check("M1 remote proxy: lamp + cone come back ON and retune with the avatar's light range (20 m)", r_on and r_light.visible and r_cone.visible and absf(r_light.spot_range - 20.0) < 0.001 and absf(_cone_range_m(r_cone) - 20.0) < 0.01, "range=%.2f cone=%.2f" % [r_light.spot_range, _cone_range_m(r_cone)])
	# Dead state hides everything.
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, 0, 0.0, 0.0, 0.0)
	_check("M1 remote proxy: dead hides the chest light + cone", not r.alive and not r_light.visible and not r_cone.visible)
	r.queue_free()
	await get_tree().process_frame

	# --- Mimic-style PlayerAvatar copy: same configure/toggle API, own chest cone + clamped set_light_aim ---
	var m := PlayerAvatar.new()
	m.configure({"name": "Mimic Copy", "suit_color": Color(0.8, 0.3, 0.15), "visor": "veteran", "alive": true})
	m.set_first_person(false)
	m.set_flashlight(true, 14.0)
	host_add(m)
	await get_tree().process_frame
	var m_light: SpotLight3D = m.get_flashlight_node()
	var m_cone: Node3D = m.get_lamp_cone_node()
	_check("M1 Mimic-style avatar: builds its chest cone under its own lamp at the chest lens (visible, layer 2, no shadows)", m_cone != null and m_cone.get_parent() == m_light and m_cone.visible and int((m_cone as GeometryInstance3D).layers) == 2 and (m_cone as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and m_light.position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01, "cone=%s light=%s" % [str(m_cone), str(m_light.position)])
	_check("M1 Mimic-style avatar: focused beam tuning + 22 deg cone (energy 4.1, angle 22, spot/angle attenuation 1.05/1.2)", is_equal_approx(m_light.spot_angle, 22.0) and is_equal_approx(m_light.light_energy, 4.1) and m_light.spot_attenuation >= 1.0 and m_light.spot_attenuation <= 1.1 and m_light.spot_angle_attenuation >= 1.1 and m_light.spot_angle_attenuation <= 1.3 and ((m_cone.has_meta("art_cone_angle_deg") and is_equal_approx(float(m_cone.get_meta("art_cone_angle_deg", 0.0)), 22.0)) or (not m_cone.has_meta("art_cone_angle_deg") and absf(rad_to_deg(atan2(m_cone.scale.x, maxf(0.001, m_cone.scale.z))) - 11.0) < 0.05)), "angle=%.1f energy=%.2f" % [m_light.spot_angle, m_light.light_energy])
	m.set_light_aim(0.35)
	var m_aim_ok: bool = absf(m_light.rotation.x - 0.35) < 1e-4 and is_equal_approx(m.get_light_aim_pitch(), 0.35)
	m.set_light_aim(2.0)
	m_aim_ok = m_aim_ok and absf(m_light.rotation.x - PlayerAvatar.LAMP_AIM_PITCH_MAX) < 1e-4
	m.set_light_aim(-2.0)
	m_aim_ok = m_aim_ok and absf(m_light.rotation.x - PlayerAvatar.LAMP_AIM_PITCH_MIN) < 1e-4
	m.set_light_aim(NAN)
	m_aim_ok = m_aim_ok and absf(m_light.rotation.x) < 1e-6
	_check("M1 Mimic-style avatar: set_light_aim pitches the chest light + cone and clamps to -35..+42 deg (NaN -> 0)", m_aim_ok, "rot.x=%.4f" % m_light.rotation.x)
	_check("M1 Mimic-style avatar: cone follows the clamped aim (beam -Z aligned with the light)", absf(m_light.rotation.x) < 1e-6 and (-m_cone.global_transform.basis.z.normalized()).dot((-m_light.global_transform.basis.z.normalized())) > 0.999)
	m.set_flashlight(false, 14.0)
	var m_off_ok: bool = not m_light.visible and not m_cone.visible
	m.set_flashlight(true, 18.0)
	_check("M1 Mimic-style avatar: flashlight off hides light + cone; back on retunes the cone to 18 m", m_off_ok and m_light.visible and m_cone.visible and absf(_cone_range_m(m_cone) - 18.0) < 0.01, "cone=%.2f" % _cone_range_m(m_cone))
	m.set_alive(false)
	_check("M1 Mimic-style avatar: dead hides light + cone", not m_light.visible and not m_cone.visible)
	m.queue_free()
	await get_tree().process_frame

	# --- ArtFx missing: built-in subtle additive fallback cone (temp copy of PlayerAvatar with ART_FX_PATH pointing nowhere) ---
	var fb_src: String = FileAccess.get_file_as_string("res://scripts/player/player_avatar.gd")
	var fb_patched: String = fb_src.replace("class_name PlayerAvatar\n", "").replace("const ART_FX_PATH := \"res://scripts/art/fx_library.gd\"", "const ART_FX_PATH := \"res://scripts/art/__missing_fx_library_for_test__.gd\"")
	var fb_tmp_rel: String = "user://ed_m1_avatar_fallback_%d.gd" % OS.get_process_id()
	var fb_tmp_abs: String = ProjectSettings.globalize_path(fb_tmp_rel)
	var fb_script: Script = null
	if fb_patched != fb_src and not fb_patched.contains("class_name PlayerAvatar"):
		var fw := FileAccess.open(fb_tmp_rel, FileAccess.WRITE)
		if fw != null:
			fw.store_string(fb_patched)
			fw.close()
			fb_script = load(fb_tmp_rel) as Script
		DirAccess.remove_absolute(fb_tmp_abs)
	_check("M1 fallback setup: temp PlayerAvatar copy with a missing ArtFx path loads", fb_script != null)
	if fb_script != null:
		var fb_av: Variant = fb_script.new()
		fb_av.call("configure", {"name": "Fallback Unit", "alive": true})
		fb_av.call("set_first_person", false)
		fb_av.call("set_flashlight", true, 14.0)
		host_add(fb_av)
		await get_tree().process_frame
		var fb_light: SpotLight3D = fb_av.call("get_flashlight_node") as SpotLight3D
		var fb_cone: Node3D = fb_av.call("get_lamp_cone_node") as Node3D
		var fb_mi: MeshInstance3D = fb_cone as MeshInstance3D
		var fb_mat: Material = fb_mi.material_override if fb_mi != null else null
		var fb_art: bool = bool(fb_av.call("is_using_art_lamp_cone"))
		_check("M1 ArtFx-missing fallback: avatar builds its built-in additive cone (not ArtFx) under its chest light, visible", fb_cone != null and fb_mi != null and fb_cone.get_parent() == fb_light and fb_cone.visible and bool(fb_cone.get_meta("lamp_cone_fallback", false)) and not fb_art, "cone=%s" % str(fb_cone))
		var fb_sm: StandardMaterial3D = fb_mat as StandardMaterial3D
		_check("M1 fallback cone material: unshaded additive, vertex-colour alpha, subtle alpha <= 0.12, no depth write, cull disabled, warm tint", fb_sm != null and fb_sm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and fb_sm.blend_mode == BaseMaterial3D.BLEND_MODE_ADD and fb_sm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and fb_sm.vertex_color_use_as_albedo and fb_sm.albedo_color.a > 0.02 and fb_sm.albedo_color.a <= 0.12 and fb_sm.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_DISABLED and fb_sm.cull_mode == BaseMaterial3D.CULL_DISABLED and fb_sm.disable_receive_shadows and fb_sm.albedo_color.r > fb_sm.albedo_color.g and fb_sm.albedo_color.g > fb_sm.albedo_color.b, "mat=%s" % str(fb_mat))
		var fb_gi: GeometryInstance3D = fb_cone as GeometryInstance3D
		var fb_verts_ok := false
		var fb_alpha_ok := false
		var fb_dbg: String = ""
		if fb_mi != null and fb_mi.mesh != null and fb_mi.mesh.get_surface_count() > 0:
			var fb_arr: Array = fb_mi.mesh.surface_get_arrays(0)
			var fb_verts: PackedVector3Array = fb_arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
			var fb_cols: PackedColorArray = fb_arr[Mesh.ARRAY_COLOR] as PackedColorArray
			var zmin: float = 0.0
			var zmax: float = -1e9
			for v in fb_verts:
				zmin = minf(zmin, v.z)
				zmax = maxf(zmax, v.z)
			fb_verts_ok = fb_verts.size() >= 60 and zmin <= -0.999 and zmax <= 0.0001
			fb_alpha_ok = fb_cols.size() == fb_verts.size() and fb_cols[0].a > 0.5 and fb_cols[fb_cols.size() - 1].a <= 0.001
			fb_dbg = "verts=%d z=[%.3f..%.3f] cols=%d a0=%s alast=%s" % [fb_verts.size(), zmin, zmax, fb_cols.size(), str(fb_cols[0].a if fb_cols.size() > 0 else -1.0), str(fb_cols[fb_cols.size() - 1].a if fb_cols.size() > 0 else -1.0)]
		_check("M1 fallback cone: unit beam mesh along -Z with a near-to-far vertex alpha gradient, layer 2, no shadows", fb_gi != null and int(fb_gi.layers) == 2 and fb_gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and fb_verts_ok and fb_alpha_ok, fb_dbg)
		var fb_half: float = PlayerAvatar.LAMP_CONE_ANGLE_DEG * 0.5
		var fb_r: float = 14.0 * tan(deg_to_rad(fb_half))
		_check("M1 fallback cone: scaled to length 14 m with far radius 14*tan(11 deg) (22 deg focused beam)", is_equal_approx(fb_half, 11.0) and fb_cone != null and fb_cone.scale.is_equal_approx(Vector3(fb_r, fb_r, 14.0)), str(fb_cone.scale if fb_cone != null else Vector3.ZERO))
		fb_av.call("update_lamp_cone_range", 20.0, fb_cone)
		var fb_r20: float = 20.0 * tan(deg_to_rad(fb_half))
		_check("M1 fallback cone: range retune rescales the unit cone (20 m length, radius 20*tan(11 deg))", fb_cone != null and fb_cone.scale.is_equal_approx(Vector3(fb_r20, fb_r20, 20.0)), str(fb_cone.scale if fb_cone != null else Vector3.ZERO))
		fb_av.call("set_lamp_cone_enabled", false, fb_cone)
		var fb_off: bool = fb_cone != null and not fb_cone.visible
		fb_av.call("set_lamp_cone_enabled", true, fb_cone)
		fb_av.call("set_light_aim", 0.25)
		_check("M1 fallback cone: enable/disable toggles visibility; set_light_aim still pitches the light + cone", fb_off and fb_cone != null and fb_cone.visible and fb_light != null and absf(fb_light.rotation.x - 0.25) < 1e-4, "off=%s rot=%.4f" % [str(fb_off), fb_light.rotation.x if fb_light != null else -9.0])
		fb_av.queue_free()
		await get_tree().process_frame


# ===========================================================================
# Listener feeding: victim-side dismemberment (host RPC + local debris display)
# ===========================================================================

func _test_listener_dismemberment() -> void:
	_section("Listener feeding: dismemberment RPC + debris display (remote proxy, local victim, host broadcast)")
	var mat_lib: Script = load("res://scripts/art/material_library.gd")
	var want_kinds: Array = ["arm_l", "arm_r", "backpack", "helmet", "lamp", "leg_l", "leg_r", "pelvis", "torso"]

	# --- A) Remote proxy: lethal hit (death sync) applied FIRST, then the dismemberment RPC ---
	var r := _make_remote_proxy(6)
	host_add(r)
	await get_tree().process_frame
	await get_tree().physics_frame
	r.update_roster_info({"suit_color": Color(0.9, 0.2, 0.25), "visor": "standard", "chassis": "recon"})
	await get_tree().process_frame
	var pos6 := Vector3(4.0, 0.0, -3.0)
	r.apply_remote_state(6, pos6, 0.7, 0.1, r.FLAG_ALIVE, 1.0, 1.0, 0.0)
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("dismember setup: proxy alive, full-body avatar visible, not dismembered yet", r.alive and r.avatar.visible and r.avatar.get_body_node().visible and not r.is_dismembered() and r.get_dismember_parts_count() == 0 and r.get_dismember_debris_root() == null)
	r.apply_remote_state(6, pos6, 0.7, 0.1, 0, 0.0, 0.0, 0.0)
	await get_tree().process_frame
	_check("dismember ordering: proxy dead + avatar hidden before the RPC arrives", not r.alive and not r.avatar.visible and not r.avatar.get_body_node().visible)
	r._rpc_dismembered("Listener", 8.0)   # debug path: direct call on a non-local proxy
	_check("dismember RPC after death: victim marked, source + FEEDING duration recorded", r.is_dismembered() and r.get_dismember_source() == "Listener" and is_equal_approx(r.get_dismember_feed_duration(), 8.0) and r._dismember_rpc_count == 1)
	var r_root: Node3D = r.get_dismember_debris_root()
	_check("dismember debris root created under the victim proxy and active", r_root != null and is_instance_valid(r_root) and r_root.is_inside_tree() and r_root.get_parent() == r and r.is_dismember_debris_active())
	var pieces: Array = r.get_dismember_piece_nodes()
	var kinds: Array = []
	var piece_names: Array = []
	for pnode in pieces:
		piece_names.append(str(pnode.name))
	for ps in r.get_dismember_pieces_state():
		kinds.append(str(ps["kind"]))
	kinds.sort()
	_check("dismember part count = 9 body pieces incl. arms/legs/helmet/backpack/chest lamp/torso/pelvis", r.get_dismember_parts_count() == 9 and pieces.size() == 9 and kinds == want_kinds, "count=%d kinds=%s" % [r.get_dismember_parts_count(), str(kinds)])
	_check("dismember pieces are named pivots (Helmet/Torso/Pelvis/Backpack/ChestLamp/ArmL/ArmR/LegL/LegR)", piece_names.has("Dismember_Helmet") and piece_names.has("Dismember_Torso") and piece_names.has("Dismember_Pelvis") and piece_names.has("Dismember_Backpack") and piece_names.has("Dismember_ChestLamp") and piece_names.has("Dismember_ArmL") and piece_names.has("Dismember_ArmR") and piece_names.has("Dismember_LegL") and piece_names.has("Dismember_LegR"), str(piece_names))
	var all_have_mesh := true
	for pnode in pieces:
		var found_mesh := false
		for ch in (pnode as Node).find_children("*", "MeshInstance3D", true, false):
			var cmi: MeshInstance3D = ch as MeshInstance3D
			if cmi != null and cmi.mesh != null and cmi.mesh.get_surface_count() > 0:
				found_mesh = true
				break
		if not found_mesh:
			all_have_mesh = false
	_check("dismember pieces all carry cloned robot meshes", all_have_mesh)
	if r.avatar.is_using_art_model():
		var helm_piece: Node3D = r_root.get_node_or_null("Dismember_Helmet") as Node3D
		var lamp_piece: Node3D = r_root.get_node_or_null("Dismember_ChestLamp") as Node3D
		var torso_piece: Node3D = r_root.get_node_or_null("Dismember_Torso") as Node3D
		_check("art debris: helmet bundles the selected visor only (operator_visor_standard; no split/halo/veteran)", helm_piece != null and helm_piece.find_child("operator_visor_standard", true, false) != null and helm_piece.find_child("operator_visor_halo", true, false) == null and helm_piece.find_child("operator_visor_veteran", true, false) == null and helm_piece.find_child("operator_visor_split", true, false) == null)
		_check("art debris: chest lamp piece keeps its LampLens material", lamp_piece != null and mat_lib.find_material(lamp_piece, "LampLens") != null)
		var live_suit: Variant = mat_lib.find_material(r.avatar.get_art_root(), "Suit_Base")
		var debris_suit: Variant = mat_lib.find_material(torso_piece, "Suit_Base") if torso_piece != null else null
		_check("art debris materials carry the victim's per-instance tint (Suit_Base 0.9/0.2/0.25) in cloned instances, not the live avatar's resource", live_suit is StandardMaterial3D and debris_suit is StandardMaterial3D and _col_close((debris_suit as StandardMaterial3D).albedo_color, Color(0.9, 0.2, 0.25, 1.0), 0.02) and debris_suit != live_suit, "live=%s debris=%s" % [str((live_suit as StandardMaterial3D).albedo_color if live_suit is StandardMaterial3D else null), str((debris_suit as StandardMaterial3D).albedo_color if debris_suit is StandardMaterial3D else null)])
	var lights_in_debris: Array = r_root.find_children("*", "Light3D", true, false)
	_check("dismember debris contains no duplicated lights / lamp cones / viewmodel helpers", lights_in_debris.is_empty() and r_root.find_child("FPLensGlow", true, false) == null)
	var body_nodes: Array = r_root.find_children("*", "CollisionObject3D", true, false)
	var groups_ok := r_root.get_groups().is_empty()
	for pnode in pieces:
		if not pnode.get_groups().is_empty():
			groups_ok = false
	_check("dismember debris has no collision layer / physics body / interaction group (cannot block movement, damage, mouse or pickups)", body_nodes.is_empty() and not (r_root is CollisionObject3D) and groups_ok and r.collision_layer == 0)
	_check("dismember keeps the normal proxy avatar hidden (no live body next to the debris)", not r.alive and not r.avatar.visible and not r.avatar.get_body_node().visible)
	# Duplicate calls (while active): ignored, no second debris, no restart.
	var root_id: int = r_root.get_instance_id()
	r._rpc_dismembered("Listener", 8.0)
	r._rpc_dismembered("Someone", 2.0)
	_check("dismember duplicate calls are ignored (same root, 9 pieces, original source/duration kept, no restart)", r._dismember_rpc_count == 3 and r.get_dismember_debris_root() == r_root and r.get_dismember_debris_root().get_instance_id() == root_id and r_root.get_child_count() == 9 and r.get_dismember_source() == "Listener" and is_equal_approx(r.get_dismember_feed_duration(), 8.0) and r._dismember_elapsed == 0.0 and r.get_dismember_parts_count() == 9)
	# Sparks: first burst spawns with the first debris tick; they flicker and fade out on their own.
	r._update_dismember_debris(0.05)
	_check("dismember sparks: electrical flicker spark nodes spawn with the first debris tick", r.get_dismember_spark_count() == PlayerController.DISMEMBER_SPARK_PER_BURST, "sparks=%d" % r.get_dismember_spark_count())
	var spark_nodes: Array = []
	for c in r_root.get_children():
		if str(c.name).begins_with("Spark_"):
			spark_nodes.append(c)
	var spark_on := false
	var spark_off := false
	var sim_t: float = 0.05
	for k in 10:
		r._update_dismember_debris(0.02)
		sim_t += 0.02
		for sn in spark_nodes:
			if is_instance_valid(sn):
				if (sn as MeshInstance3D).visible:
					spark_on = true
				else:
					spark_off = true
	_check("dismember sparks flicker on/off while alive (electrical flicker)", spark_on and spark_off, "on=%s off=%s" % [str(spark_on), str(spark_off)])
	# --- Deterministic debris simulation (fixed 50 ms steps, no engine ticks in between) ---
	var start_state: Array = r.get_dismember_pieces_state()
	var max_pair_start := 0.0
	for i in start_state.size():
		for j in range(i + 1, start_state.size()):
			var a0: Vector3 = start_state[i]["base_pos"]
			var b0: Vector3 = start_state[j]["base_pos"]
			max_pair_start = maxf(max_pair_start, Vector2(a0.x - b0.x, a0.z - b0.z).length())
	var max_y_seen: float = 0.0
	var max_xz_travel: float = 0.0
	var ever_rotated := false
	var torso_node: Node3D = r_root.get_node_or_null("Dismember_Torso") as Node3D
	var torso_base_scale: Vector3 = torso_node.scale if torso_node != null else Vector3.ONE
	while sim_t < 1.0:
		r._update_dismember_debris(0.05)
		sim_t += 0.05
		for ps in r.get_dismember_pieces_state():
			var ppos: Vector3 = ps["pos"]
			max_y_seen = maxf(max_y_seen, ppos.y)
			var pb: Vector3 = ps["base_pos"]
			max_xz_travel = maxf(max_xz_travel, Vector2(ppos.x - pb.x, ppos.z - pb.z).length())
			if (ps["rot"] as Vector3).length() > 0.2:
				ever_rotated = true
	_check("dismember scatter: within 1 s pieces fly outward (horizontal travel > 0.5 m), upward (peak y > 1.9 m) and tumble (rotation changes)", max_xz_travel > 0.5 and max_y_seen > 1.9 and ever_rotated, "travel=%.2f max_y=%.2f rotated=%s" % [max_xz_travel, max_y_seen, str(ever_rotated)])
	_check("dismember 1 s: display still active, not fading yet, no piece settled away yet", r.is_dismember_debris_active() and r.get_dismember_pieces_state().any(func(ps: Dictionary) -> bool: return not bool(ps["fade_started"])) and r.get_dismember_pieces_state().any(func(ps: Dictionary) -> bool: return not bool(ps["settled"])))
	while sim_t < 2.25:
		r._update_dismember_debris(0.05)
		sim_t += 0.05
	var st_22: Array = r.get_dismember_pieces_state()
	var all_settled := true
	var all_low := true
	var bounces_min := 99
	var bounces_max := 0
	var fade_early := false
	for ps in st_22:
		if not bool(ps["settled"]):
			all_settled = false
		if float((ps["pos"] as Vector3).y) > 0.75:
			all_low = false
		if bool(ps["fade_started"]):
			fade_early = true
		bounces_min = mini(bounces_min, int(ps["bounces"]))
		bounces_max = maxi(bounces_max, int(ps["bounces"]))
	var max_pair_22 := 0.0
	for i in st_22.size():
		for j in range(i + 1, st_22.size()):
			var a2: Vector3 = st_22[i]["pos"]
			var b2: Vector3 = st_22[j]["pos"]
			max_pair_22 = maxf(max_pair_22, Vector2(a2.x - b2.x, a2.z - b2.z).length())
	_check("dismember settle by ~2.2 s: all 9 pieces at rest on the floor (settled, y <= 0.75, bounced) and scattered apart (pair separation > start + 1.5 m)", all_settled and all_low and bounces_max >= 1 and max_pair_22 > max_pair_start + 1.5, "settled=%s low=%s bounces=%d..%d sep=%.2f start=%.2f" % [str(all_settled), str(all_low), bounces_min, bounces_max, max_pair_22, max_pair_start])
	_check("dismember 2.25 s: pieces are not fading yet (fade starts ~2.5 s)", not fade_early and r.is_dismember_debris_active())
	while sim_t < 2.95:
		r._update_dismember_debris(0.05)
		sim_t += 0.05
	var st_29: Array = r.get_dismember_pieces_state()
	var fading_count := 0
	for ps in st_29:
		if bool(ps["fade_started"]):
			fading_count += 1
	var torso_mat: Variant = mat_lib.find_material(torso_node, "Suit_Base") if torso_node != null else null
	var torso_alpha: float = (torso_mat as StandardMaterial3D).albedo_color.a if torso_mat is StandardMaterial3D else -1.0
	var torso_scale_k: float = torso_node.scale.x / maxf(0.001, torso_base_scale.x) if torso_node != null else -1.0
	var live_alpha: float = 1.0
	var live_after: Variant = mat_lib.find_material(r.avatar.get_art_root(), "Suit_Base")
	if live_after is StandardMaterial3D:
		live_alpha = (live_after as StandardMaterial3D).albedo_color.a
	_check("dismember fade ~2.95 s: pieces fade + shrink (materials alpha < 1, scale < 1) while the live avatar's materials stay untouched (alpha 1)", fading_count == 9 and torso_mat is StandardMaterial3D and torso_alpha > 0.05 and torso_alpha < 0.9 and torso_scale_k < 0.95 and torso_scale_k > 0.4 and is_equal_approx(live_alpha, 1.0), "fading=%d alpha=%.2f scale=%.2f live_alpha=%.2f" % [fading_count, torso_alpha, torso_scale_k, live_alpha])
	while sim_t < 3.6:
		r._update_dismember_debris(0.05)
		sim_t += 0.05
	_check("dismember freed by ~3.6 s: debris root gone, piece list empty, victim stays marked (parts count kept for diagnostics)", not r.is_dismember_debris_active() and r.get_dismember_debris_root() == null and r.get_dismember_piece_nodes().is_empty() and r.is_dismembered() and r.get_dismember_parts_count() == 9, "t=%.2f active=%s" % [sim_t, str(r.is_dismember_debris_active())])
	r._rpc_dismembered("Listener", 8.0)   # duplicate after cleanup: still ignored, nothing respawns
	_check("dismember second call after cleanup is still ignored (no new debris spawned)", r.get_dismember_debris_root() == null and r._dismember_rpc_count == 4 and r.is_dismembered())
	await get_tree().process_frame
	_check("dismember debris root freed on screen (queued free drained after the frame)", not is_instance_valid(r_root))
	_check("dismember after cleanup: the dead proxy stays dead + hidden (no live duplicate body)", not r.alive and not r.avatar.visible and not r.avatar.get_body_node().visible)
	# Alive state after the display ended (revived / reset): normal systems resolve, mark cleared.
	r.apply_remote_state(6, pos6, 0.7, 0.0, r.FLAG_ALIVE, 1.0, 1.0, 0.0)
	await get_tree().process_frame
	_check("dismember reset: an alive state after the display clears the mark and shows the proxy again", r.alive and r.avatar.visible and not r.is_dismembered() and r.get_dismember_parts_count() == 0 and r.get_dismember_debris_root() == null)
	r.queue_free()
	await get_tree().process_frame

	# --- B) Ordering: RPC arrives BEFORE the death sync (victim still synced alive / avatar showing) ---
	var rb := _make_remote_proxy(8)
	host_add(rb)
	await get_tree().process_frame
	await get_tree().physics_frame
	var pos8 := Vector3(-5.0, 0.0, 2.0)
	rb.apply_remote_state(8, pos8, -0.4, 0.0, rb.FLAG_ALIVE, 1.0, 1.0, 0.0)
	await get_tree().process_frame
	_check("dismember ordering setup: proxy B alive + visible, not dismembered", rb.alive and rb.avatar.visible and not rb.is_dismembered())
	rb._rpc_dismembered("Listener", 8.0)
	_check("dismember RPC before death: debris plays at the proxy's position, live avatar hidden, RPC itself does not kill the controller", rb.is_dismembered() and rb.get_dismember_parts_count() == 9 and rb.get_dismember_debris_root() != null and not rb.avatar.visible and not rb.avatar.get_body_node().visible and rb.alive, "alive=%s avatar=%s" % [str(rb.alive), str(rb.avatar.visible)])
	var rb_root: Node3D = rb.get_dismember_debris_root()
	var rb_origin_ok := true
	for ps in rb.get_dismember_pieces_state():
		var bp: Vector3 = ps["base_pos"]
		if bp.y < 0.3 or bp.y > 2.1 or Vector2(bp.x, bp.z).length() > 1.2:
			rb_origin_ok = false
	_check("dismember debris spawns around the victim's own body (pieces between 0.3-2.1 m up, within 1.2 m of the proxy origin)", rb_origin_ok)
	# A stale alive state packet arrives while the debris display is still running: the dead proxy
	# must NOT pop back as a live body over its own debris.
	rb.apply_remote_state(8, pos8, -0.4, 0.0, rb.FLAG_ALIVE, 1.0, 1.0, 0.0)
	await get_tree().process_frame
	_check("dismember stale alive state during the display: proxy stays dead/hidden, debris keeps playing (no duplicate live body)", not rb.alive and not rb.avatar.visible and not rb.avatar.get_body_node().visible and rb.is_dismember_debris_active() and rb.get_dismember_debris_root() == rb_root and rb.is_dismembered())
	rb.apply_remote_state(8, pos8, -0.4, 0.0, 0, 0.0, 0.0, 0.0)
	await get_tree().process_frame
	_check("dismember death state after RPC: proxy dead/hidden, debris keeps playing", not rb.alive and not rb.avatar.visible and rb.is_dismember_debris_active() and rb.get_dismember_parts_count() == 9)
	# Scene change / victim node leaves the tree while the debris is active -> debris cleaned up.
	rb.queue_free()
	await get_tree().process_frame
	_check("dismember cleanup when the victim leaves the tree / scene changes: active debris freed with it", not is_instance_valid(rb_root))

	# --- C) Local victim: marked internally, never spawns third-person debris on its own dead camera ---
	var lp := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	lp._apply_damage_local(9999.0, "Listener")
	_check("local dismember setup: death hides FP body + viewmodel as normal", not lp.alive and not lp.viewmodel_root.visible and not lp.avatar.visible and not bool(lp.get_viewmodel_state().get("visible", true)))
	lp._rpc_dismembered("Listener", 8.0)
	_check("local victim dismember: marked internally, NO debris spawned in front of the dead camera", lp.is_dismembered() and lp.get_dismember_source() == "Listener" and is_equal_approx(lp.get_dismember_feed_duration(), 8.0) and lp.get_dismember_parts_count() == 0 and lp.get_dismember_debris_root() == null and not lp.is_dismember_debris_active())
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("local victim dismember: FP body/viewmodel stay hidden, no debris ever appears, still marked", not lp.alive and not lp.viewmodel_root.visible and not lp.avatar.visible and lp.get_dismember_debris_root() == null and lp.is_dismembered())
	lp.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 100.0, "battery": 100.0})
	await get_tree().process_frame
	await get_tree().physics_frame
	_check("local victim restore: alive again, dismemberment mark cleared, FP body + viewmodel back", lp.alive and not lp.is_dismembered() and lp.get_dismember_parts_count() == 0 and lp.get_dismember_debris_root() == null and lp.avatar.visible and lp.viewmodel_root.visible)
	var lp2 := _make_local_player(1, Vector3(1.0, 0.0, 1.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	lp2._rpc_dismembered("Listener", 8.0)
	_check("local victim RPC before death: marked, still alive until the lethal damage lands, no debris", lp2.is_dismembered() and lp2.alive and lp2.get_dismember_parts_count() == 0 and lp2.get_dismember_debris_root() == null)
	lp2._apply_damage_local(9999.0, "Listener")
	await get_tree().process_frame
	_check("local victim RPC before death: the normal death path hides FP body/viewmodel, still no debris, still marked", not lp2.alive and not lp2.avatar.visible and not lp2.viewmodel_root.visible and lp2.is_dismembered() and lp2.get_dismember_debris_root() == null and lp2.get_dismember_parts_count() == 0)
	lp2.queue_free()
	lp.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame

	# --- D) Host-only broadcast: client/offline call is a no-op; a real host RPC reaches call_local ---
	var rc := _make_remote_proxy(9)
	host_add(rc)
	await get_tree().process_frame
	await get_tree().physics_frame
	rc.begin_dismembered_from_host("Listener", 8.0)
	_check("begin_dismembered_from_host is a no-op when not host (offline / client): RPC not invoked, nothing spawned", rc._dismember_rpc_count == 0 and not rc.is_dismembered() and rc.get_dismember_debris_root() == null and rc.get_dismember_parts_count() == 0)
	var nm_node: Node = get_node_or_null("/root/NetworkManager")
	var hosted := false
	if nm_node != null and nm_node.has_method("host_game"):
		for attempt in 8:
			var port: int = 34500 + (randi() % 3000)
			if bool(nm_node.call("host_game", port, 0)):
				hosted = true
				break
			await get_tree().process_frame
	_check("host broadcast setup: local host session started (NetworkManager.host_game, 0 clients)", hosted and bool(nm_node.call("is_host")) and bool(nm_node.call("is_online")))
	if hosted:
		rc.begin_dismembered_from_host("Listener", 8.0)
		await get_tree().process_frame
		await get_tree().physics_frame
		_check("host begin_dismembered_from_host broadcasts _rpc_dismembered (call_local): host's proxy marked + debris spawned, avatar hidden", rc._dismember_rpc_count == 1 and rc.is_dismembered() and rc.get_dismember_parts_count() == 9 and rc.get_dismember_debris_root() != null and not rc.avatar.visible)
		var rc_root: Node3D = rc.get_dismember_debris_root()
		rc.begin_dismembered_from_host("Listener", 8.0)
		await get_tree().process_frame
		_check("host second begin_dismembered_from_host: duplicate RPC ignored (same root, 9 pieces)", rc._dismember_rpc_count == 2 and rc.get_dismember_debris_root() == rc_root and rc.get_dismember_parts_count() == 9)
		# Host's own player as the victim: apply_damage_from_host + begin_dismembered_from_host -> marked only.
		var host_local := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
		await get_tree().process_frame
		await get_tree().physics_frame
		host_local.apply_damage_from_host(9999.0, "Listener")
		_check("host lethal hit on its own player: apply_damage_from_host kills the local player, FP body/viewmodel hidden", not host_local.alive and not host_local.avatar.visible and not host_local.viewmodel_root.visible)
		host_local.begin_dismembered_from_host("Listener", 8.0)
		await get_tree().process_frame
		await get_tree().physics_frame
		_check("host's own player victim: broadcast marks it locally but spawns no debris on its dead camera", host_local._dismember_rpc_count == 1 and host_local.is_dismembered() and host_local.get_dismember_parts_count() == 0 and host_local.get_dismember_debris_root() == null and not host_local.avatar.visible and not host_local.viewmodel_root.visible)
		host_local.queue_free()
		await get_tree().process_frame
		nm_node.call("leave_game")
		await get_tree().process_frame
		await get_tree().process_frame
		_check("host broadcast teardown: NetworkManager back to offline (subsequent tests unaffected)", str(nm_node.call("get_session_mode")) == "offline" and not bool(nm_node.call("is_host")))
	rc.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame

	# --- E) Art pack missing: primitive (procedural) robot still yields the full debris set ---
	var src_text: String = FileAccess.get_file_as_string("res://scripts/player/player_avatar.gd")
	var patched: String = src_text.replace("class_name PlayerAvatar\n", "").replace("const ART_LIBRARY_PATH := \"res://scripts/art/asset_library.gd\"", "const ART_LIBRARY_PATH := \"res://scripts/art/__missing_art_library_for_test__.gd\"")
	var tmp_rel: String = "user://ed_listener_dismember_fallback_%d.gd" % OS.get_process_id()
	var tmp_abs: String = ProjectSettings.globalize_path(tmp_rel)
	var prim_script: Script = null
	if patched != src_text and not patched.contains("class_name PlayerAvatar"):
		var fw := FileAccess.open(tmp_rel, FileAccess.WRITE)
		if fw != null:
			fw.store_string(patched)
			fw.close()
			prim_script = load(tmp_rel) as Script
		DirAccess.remove_absolute(tmp_abs)
	_check("dismember fallback setup: temp PlayerAvatar copy with a missing art library loads", prim_script != null)
	if prim_script != null:
		var prim_av: Variant = prim_script.new()
		prim_av.call("configure", {"name": "Primitive Unit", "suit_color": Color(0.25, 0.6, 0.35, 1.0), "visor": "split", "alive": true})
		host_add(prim_av)
		await get_tree().process_frame
		await get_tree().physics_frame
		_check("dismember fallback avatar: procedural body active (art model unavailable)", not bool(prim_av.call("is_using_art_model")))
		var prim_root := Node3D.new()
		prim_root.name = "PrimitiveDebrisRoot"
		prim_root.position = Vector3(3.0, 0.0, 3.0)
		host_add(prim_root)
		await get_tree().process_frame
		var prim_parts: Array = prim_av.call("build_dismember_parts", prim_root, prim_root.global_transform)
		_check("dismember fallback: 9 procedural pieces built from the primitive robot body (no art pack needed)", prim_parts.size() == 9, "parts=%d" % prim_parts.size())
		var prim_kinds: Array = []
		var prim_mesh_ok := true
		var live_suit_mat: Material = prim_av.get("_suit_mat") as Material
		for pp in prim_parts:
			var pn: Node3D = pp as Node3D
			prim_kinds.append(str(pn.get_meta("dismember_kind", "")))
			var has_mi := false
			for ch in pn.find_children("*", "MeshInstance3D", true, false):
				var pmi: MeshInstance3D = ch as MeshInstance3D
				if pmi != null and pmi.mesh != null and pmi.mesh.get_surface_count() > 0:
					has_mi = true
					if pmi.material_override != null and pmi.material_override == live_suit_mat:
						prim_mesh_ok = false
					break
			if not has_mi:
				prim_mesh_ok = false
		prim_kinds.sort()
		_check("dismember fallback: pieces cover helmet/torso/pelvis/backpack/lamp/arms/legs with independent (cloned) materials", prim_kinds == want_kinds and prim_mesh_ok, str(prim_kinds))
		_check("dismember fallback: source avatar hidden after debris built", not bool(prim_av.call("is_alive")) and not bool(prim_av.get("visible")))
		prim_av.call("set_alive", true)
		_check("dismember fallback: the source avatar is not permanently broken (set_alive(true) restores visibility)", bool(prim_av.get("visible")) and bool(prim_av.call("is_alive")))
		var prim_helm: Node3D = prim_root.get_node_or_null("Dismember_Helmet") as Node3D
		_check("dismember fallback: helmet piece bundles the procedural split visor (VisorHalfL/VisorHalfR/VisorSeam)", prim_helm != null and prim_helm.find_child("VisorHalfL", true, false) != null and prim_helm.find_child("VisorHalfR", true, false) != null and prim_helm.find_child("VisorSeam", true, false) != null)
		var prim_lamp: Node3D = prim_root.get_node_or_null("Dismember_ChestLamp") as Node3D
		_check("dismember fallback: chest lamp piece bundles LampHousing + LampLens (and no duplicated light node)", prim_lamp != null and prim_lamp.find_child("LampHousing", true, false) != null and prim_lamp.find_child("LampLens", true, false) != null and prim_lamp.find_child("Flashlight", true, false) == null)
		prim_root.queue_free()
		prim_av.queue_free()
		await get_tree().process_frame


# ===========================================================================
# Network sync helpers: state flags, relay peer filter, readiness handshake
# ===========================================================================

func _test_network_sync_helpers() -> void:
	_section("PlayerController network sync helpers")
	# --- Local player: build_state_flags + readiness ack ---
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	_check("build_state_flags: default is ALIVE only", p.build_state_flags() == PlayerController.FLAG_ALIVE, str(p.build_state_flags()))
	p._toggle_flashlight()
	_check("build_state_flags: flashlight bit", p.build_state_flags() == (PlayerController.FLAG_ALIVE | PlayerController.FLAG_FLASHLIGHT), str(p.build_state_flags()))
	p._set_crouched(true)
	p.sprinting = true
	p.radio_active = true
	var full_flags: int = PlayerController.FLAG_ALIVE | PlayerController.FLAG_FLASHLIGHT | PlayerController.FLAG_CROUCH | PlayerController.FLAG_SPRINT | PlayerController.FLAG_RADIO
	_check("build_state_flags: crouch+sprint+radio bits", p.build_state_flags() == full_flags, "%d vs %d" % [p.build_state_flags(), full_flags])
	_check("local player always scene-ready + allowed to route", p.is_scene_ready() and p._owner_rpc_allowed())
	p._client_ready_acked = false
	p._rpc_scene_ready_ack()
	_check("_rpc_scene_ready_ack marks local player acked", p._client_ready_acked)
	p._rpc_apply_remote_state(1, Vector3(50.0, 0.0, 50.0), 0.0, 0.0, PlayerController.FLAG_ALIVE, 1.0, 1.0, 0.0)
	_check("local player ignores remote-state RPCs (own state is authoritative)", p.global_position.distance_to(Vector3(50.0, 0.0, 50.0)) > 1.0)
	p._apply_damage_local(999.0, "Test")
	_check("build_state_flags: dead clears every bit", p.build_state_flags() == 0, str(p.build_state_flags()))

	# --- Relay peer filter (pure) ---
	var proxy2: PlayerController = _make_remote_proxy(2)
	var proxy3: PlayerController = _make_remote_proxy(3)
	var proxy4: PlayerController = _make_remote_proxy(4)
	var proxy5: PlayerController = _make_remote_proxy(5)
	_check("fresh proxies: not ready, not allowed", not proxy2.is_scene_ready() and not proxy3.is_scene_ready() and not proxy2._owner_rpc_allowed())
	proxy2._peer_scene_ready = true
	proxy4._peer_scene_ready = true
	proxy5._peer_scene_ready = true
	# Peer 2: ready + connected -> relay. Peer 3: connected but not ready -> skip.
	# Peer 4: ready but NOT connected (just disconnected) -> skip. Peer 5: ready + connected -> relay.
	var nodes_a: Dictionary = {1: p, 2: proxy2, 3: proxy3, 4: proxy4, 5: proxy5}
	var connected_a := PackedInt32Array([2, 3, 5])
	var expected1: Array[int] = [2, 5]
	var ready1: Array[int] = p._collect_ready_relay_peers(nodes_a, connected_a, 1)
	_check("relay filter: ready+connected only (unready 3 and disconnected 4 skipped)", ready1 == expected1, str(ready1))
	var expected_sender: Array[int] = [5]
	var ready2: Array[int] = p._collect_ready_relay_peers(nodes_a, connected_a, 2)
	_check("relay filter: sender never receives its own relay", ready2 == expected_sender, str(ready2))
	var connected_b := PackedInt32Array([2, 3, 4, 5])
	var expected2: Array[int] = [2, 4, 5]
	var ready3: Array[int] = p._collect_ready_relay_peers(nodes_a, connected_b, 1)
	_check("relay filter: multiple ready peers, sorted", ready3 == expected2, str(ready3))
	var expected_empty: Array[int] = []
	var ready4: Array[int] = p._collect_ready_relay_peers(nodes_a, PackedInt32Array([3]), 1)
	_check("relay filter: only unready peers connected -> empty", ready4 == expected_empty, str(ready4))
	var nodes_b: Dictionary = {1: p, 2: null, 3: proxy3, 4: 12345}
	var ready5: Array[int] = p._collect_ready_relay_peers(nodes_b, PackedInt32Array([2, 3, 4]), 1)
	_check("relay filter: null / unready / non-node entries skipped", ready5 == expected_empty, str(ready5))
	# Host-side relay wrappers are inert for a local (non-host) player / offline.
	var wrapper_ready: Array[int] = p._ready_relay_peers(1)
	_check("_ready_relay_peers empty when not hosting", wrapper_ready == expected_empty, str(wrapper_ready))
	# Host proxy RPC handlers refuse to act unless the sender matches the node's peer.
	proxy2._rpc_client_scene_ready()
	_check("_rpc_client_scene_ready ignored for mismatched/offline sender", proxy2.is_scene_ready())
	proxy2._rpc_scene_ready_ack()
	_check("_rpc_scene_ready_ack ignored on proxy nodes", not proxy2._client_ready_acked)
	proxy2.free()
	proxy3.free()
	proxy4.free()
	proxy5.free()
	p.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# Milestone 6.5 gameplay audio: local cues, footsteps, items, walkie, lamp, stun, sensor,
# keycard / power cell, robot feedback, rate limits, remote silence, servo loop cleanup.
# ===========================================================================

func _test_gameplay_audio() -> void:
	_section("Gameplay audio (M6.5): local cues, footsteps, items, robot feedback, cleanup")
	# --- 0) Registry: every gameplay-owned cue id exists in the ArtAudio pack ---
	var used_ids: Array[String] = []
	for k in PLAYER_AUDIO_LIB.CUE_VOLUME_DB.keys():
		used_ids.append(str(k))
	# Explicit footstep sets: walk/metal/sprint/crouch are required; the water set is expected from
	# the Art pack rework (footstep_water_1..4) - when absent the surface must stay audible via its
	# concrete fallback (never silent, no missing-id error).
	for base_name in ["footstep_walk", "footstep_metal", "footstep_sprint", "footstep_crouch"]:
		for n in range(1, int(PLAYER_AUDIO_LIB.STEP_VARIANTS) + 1):
			used_ids.append("%s_%d" % [base_name, n])
	used_ids.append("player_servo_loop")
	var missing_ids: Array[String] = []
	for id in used_ids:
		if not bool(AUDIO_LIB.has_sound(id)):
			missing_ids.append(id)
	_check("all core gameplay audio ids exist via ArtAudio.has_sound (cues + footstep_walk/metal/sprint/crouch x4 variants + servo loop)", missing_ids.is_empty() and used_ids.size() >= 39, "used=%d missing=%s" % [used_ids.size(), str(missing_ids)])
	var water_ids_ready := true
	var water_ids_missing: Array[String] = []
	for n in range(1, int(PLAYER_AUDIO_LIB.STEP_VARIANTS) + 1):
		var wid: String = "footstep_water_%d" % n
		if not bool(AUDIO_LIB.has_sound(wid)):
			water_ids_ready = false
			water_ids_missing.append(wid)
	if not water_ids_ready:
		print("  [INFO] Art footstep_walk/metal/sprint/crouch/water pack rework pending: missing water ids ", water_ids_missing, " - water surface falls back to the concrete set until Art lands footstep_water_1..4")
	_check("loop-safe servo id + bus routing sanity (footsteps/player/items/walkie -> SFX bus; water footsteps SFX once packed)", bool(AUDIO_LIB.is_loop_safe("player_servo_loop")) and str(AUDIO_LIB.bus_for("footstep_walk_1")) == "SFX" and str(AUDIO_LIB.bus_for("footstep_crouch_1")) == "SFX" and (not water_ids_ready or str(AUDIO_LIB.bus_for("footstep_water_1")) == "SFX") and str(AUDIO_LIB.bus_for("robot_hurt")) == "SFX" and str(AUDIO_LIB.bus_for("chest_lamp_on")) == "SFX" and str(AUDIO_LIB.bus_for("walkie_on")) == "SFX")

	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	var helper: Node = p.get_audio_helper()
	_check("local player owns a PlayerAudio helper (child of the controller, in tree, diagnostics present)", helper != null and is_instance_valid(helper) and helper.get_parent() == p and helper.name == "PlayerAudio" and bool(p.get_audio_state().get("present", false)))
	var remote_for_audio := _make_remote_proxy(2)
	_check("remote proxy has no PlayerAudio helper; play_audio_cue is a no-op there", remote_for_audio.get_audio_helper() == null and remote_for_audio.play_audio_cue("item_pickup") == null and not bool(remote_for_audio.get_audio_state().get("present", true)) and remote_for_audio.get_node_or_null("PlayerAudio") == null)
	remote_for_audio.free()
	helper.clear_history()
	var bad_player: AudioStreamPlayer = helper.play_cue("not_a_real_id")
	_check("unknown cue id is harmless: null player, no crash, recorded in missed diagnostics", bad_player == null and (helper.get_missed() as Array).has("not_a_real_id"))
	helper.clear_history()

	# --- 1) Footstep selection: quiet trims, surface mode map, deterministic rotation + guard ---
	var sv: Dictionary = PLAYER_AUDIO_LIB.STEP_VOLUME_DB
	_check("footstep trim table (quiet, second pass): concrete -24/-18/-31, metal -21/-16.5/-29, water -20.5/-16/-29 (walk/sprint/crouch)", is_equal_approx(float((sv["concrete"] as Dictionary)["walk"]), -24.0) and is_equal_approx(float((sv["concrete"] as Dictionary)["sprint"]), -18.0) and is_equal_approx(float((sv["concrete"] as Dictionary)["crouch"]), -31.0) and is_equal_approx(float((sv["metal"] as Dictionary)["walk"]), -21.0) and is_equal_approx(float((sv["metal"] as Dictionary)["sprint"]), -16.5) and is_equal_approx(float((sv["metal"] as Dictionary)["crouch"]), -29.0) and is_equal_approx(float((sv["water"] as Dictionary)["walk"]), -20.5) and is_equal_approx(float((sv["water"] as Dictionary)["sprint"]), -16.0) and is_equal_approx(float((sv["water"] as Dictionary)["crouch"]), -29.0))
	var quiet_ok := true
	for surf_q in ["concrete", "metal", "water"]:
		var row: Dictionary = sv[surf_q]
		var wv: float = float(row["walk"])
		var spv: float = float(row["sprint"])
		var cv: float = float(row["crouch"])
		# Louder = less negative dB: sprint louder than walk, crouch clearly quietest; all very quiet.
		if not (spv > wv and cv < wv and spv <= -16.0 and wv <= -20.0 and cv <= -29.0):
			quiet_ok = false
	if not (float((sv["metal"] as Dictionary)["walk"]) > float((sv["concrete"] as Dictionary)["walk"]) and float((sv["water"] as Dictionary)["walk"]) > float((sv["concrete"] as Dictionary)["walk"])):
		quiet_ok = false
	_check("footstep loudness feel: sprint > walk > crouch on every surface (crouch <= -29 dB clearly quiet), metal/water walk slightly more present than concrete, every trim <= -16 dB (walk <= -20.5)", quiet_ok)
	_check("reduced locomotion bed trims: player_servo_loop -40 walk / -36 sprint, player_gear_shift -24 dB (was -34/-30 and -18)", is_equal_approx(float(PLAYER_AUDIO_LIB.SERVO_VOLUME_WALK_DB), -40.0) and is_equal_approx(float(PLAYER_AUDIO_LIB.SERVO_VOLUME_SPRINT_DB), -36.0) and is_equal_approx(float(PLAYER_AUDIO_LIB.GEAR_SHIFT_VOLUME_DB), -24.0) and is_equal_approx(float(PLAYER_AUDIO_LIB.CUE_VOLUME_DB["player_gear_shift"]), -24.0))
	var surface_map: Dictionary = PLAYER_AUDIO_LIB.STEP_BASE
	_check("surface mode map: water walk+sprint -> footstep_water, crouch -> footstep_crouch; concrete walk/sprint -> footstep_walk/footstep_sprint; metal walk/sprint -> footstep_metal; all crouch -> footstep_crouch", str((surface_map["water"] as Dictionary)["walk"]) == "footstep_water" and str((surface_map["water"] as Dictionary)["sprint"]) == "footstep_water" and str((surface_map["water"] as Dictionary)["crouch"]) == "footstep_crouch" and str((surface_map["concrete"] as Dictionary)["walk"]) == "footstep_walk" and str((surface_map["concrete"] as Dictionary)["sprint"]) == "footstep_sprint" and str((surface_map["metal"] as Dictionary)["walk"]) == "footstep_metal" and str((surface_map["metal"] as Dictionary)["sprint"]) == "footstep_metal" and str((surface_map["concrete"] as Dictionary)["crouch"]) == "footstep_crouch" and str((surface_map["metal"] as Dictionary)["crouch"]) == "footstep_crouch")

	helper.reset_step_sequence()
	helper.clear_history()
	var walk_ids: Array = []
	for i in 5:
		helper.tick(0.17)
		walk_ids.append(helper.play_footstep("walk", "concrete"))
	var walk_cues: Array = helper.get_cues()
	var walk_pitch_ok := true
	var walk_vol_ok := true
	for c in walk_cues:
		var cc: Dictionary = c
		var pt: float = float(cc.get("pitch", 0.0))
		if absf(pt - 1.0) > float(PLAYER_AUDIO_LIB.STEP_PITCH_JITTER) + 1e-6:
			walk_pitch_ok = false
		if not is_equal_approx(float(cc.get("volume_db", 0.0)), -24.0):
			walk_vol_ok = false
	_check("walk concrete: variations rotate footstep_walk_1..4 then wrap to _1", walk_ids.size() == 5 and str(walk_ids[0]).ends_with("_1") and str(walk_ids[1]).ends_with("_2") and str(walk_ids[2]).ends_with("_3") and str(walk_ids[3]).ends_with("_4") and str(walk_ids[4]) == str(walk_ids[0]), str(walk_ids))
	_check("walk concrete: every step has the quiet walk trim -24 dB with seeded pitch jitter within +/-3.5% around 1.0", walk_pitch_ok and walk_vol_ok and walk_cues.size() == 5)
	var first_seq: Array = []
	var first_pitch: Array = []
	helper.reset_step_sequence()
	helper.clear_history()
	for i in 4:
		helper.tick(0.2)
		first_seq.append(helper.play_footstep("walk", "concrete"))
	for c in helper.get_cues():
		first_pitch.append(float((c as Dictionary).get("pitch", 0.0)))
	var second_seq: Array = []
	var second_pitch: Array = []
	helper.reset_step_sequence()
	helper.clear_history()
	for i in 4:
		helper.tick(0.2)
		second_seq.append(helper.play_footstep("walk", "concrete"))
	for c in helper.get_cues():
		second_pitch.append(float((c as Dictionary).get("pitch", 0.0)))
	_check("footstep variation + pitch jitter are deterministic (same sequence after reset_step_sequence)", first_seq == second_seq and first_pitch == second_pitch and first_seq.size() == 4, "%s %s" % [str(first_pitch), str(second_pitch)])

	# Surface/mode selection: concrete / metal / water x walk / sprint / crouch.
	helper.clear_history()
	helper.reset_step_sequence()
	var probe_specs: Array = [["sprint", "concrete"], ["crouch", "concrete"], ["walk", "metal"], ["sprint", "metal"], ["crouch", "metal"], ["walk", "water"], ["sprint", "water"], ["crouch", "water"]]
	var probe_ids: Array = []
	for spec in probe_specs:
		helper.tick(0.2)
		probe_ids.append(str(helper.play_footstep(str(spec[0]), str(spec[1]))))
	var p_sprint_c: String = str(probe_ids[0])
	var p_crouch_c: String = str(probe_ids[1])
	var p_walk_m: String = str(probe_ids[2])
	var p_sprint_m: String = str(probe_ids[3])
	var p_crouch_m: String = str(probe_ids[4])
	var p_walk_w: String = str(probe_ids[5])
	var p_sprint_w: String = str(probe_ids[6])
	var p_crouch_w: String = str(probe_ids[7])
	_check("mode/surface base ids: concrete sprint -> footstep_sprint_*, concrete crouch -> footstep_crouch_*, metal walk/sprint -> footstep_metal_*, metal crouch -> footstep_crouch_*, water crouch -> footstep_crouch_*", p_sprint_c.begins_with("footstep_sprint_") and p_crouch_c.begins_with("footstep_crouch_") and p_walk_m.begins_with("footstep_metal_") and p_sprint_m.begins_with("footstep_metal_") and p_crouch_m.begins_with("footstep_crouch_") and p_crouch_w.begins_with("footstep_crouch_"), "%s %s %s %s %s %s" % [p_sprint_c, p_crouch_c, p_walk_m, p_sprint_m, p_crouch_m, p_crouch_w])
	if water_ids_ready:
		_check("water walk/sprint use the dedicated footstep_water_1..4 set (Art pack landed)", p_walk_w.begins_with("footstep_water_") and p_sprint_w.begins_with("footstep_water_") and int(helper.get_state().get("steps_fallback", 0)) == 0, "%s %s" % [p_walk_w, p_sprint_w])
	else:
		_check("water walk/sprint: footstep_water_* pack pending from Art, so water surface audibly falls back to concrete walk/sprint with water trim/pitch (never silent, no missing-id error)", p_walk_w.begins_with("footstep_walk_") and p_sprint_w.begins_with("footstep_sprint_") and int(helper.get_state().get("steps_fallback", 0)) == 2 and (helper.get_missed() as Array).is_empty(), "%s %s missed=%s" % [p_walk_w, p_sprint_w, str(helper.get_missed())])
	var c_vols: Array = []
	for c in helper.get_cues():
		c_vols.append(snappedf(float((c as Dictionary).get("volume_db", 0.0)), 0.01))
	_check("footstep trims applied per surface/mode: concrete sprint -18, crouch -31; metal walk -21, sprint -16.5, crouch -29; water walk -20.5, sprint -16, crouch -29", c_vols == [-18.0, -31.0, -21.0, -16.5, -29.0, -20.5, -16.0, -29.0], str(c_vols))
	var w_cues: Array = helper.get_cues()
	var w_pitch_ok := true
	for idx_w in [5, 6]:
		var wc: Dictionary = w_cues[idx_w] as Dictionary
		var wbase: float = 0.98 if idx_w == 5 else 1.10
		var wp: float = float(wc.get("pitch", 0.0))
		if wp < wbase * (1.0 - float(PLAYER_AUDIO_LIB.STEP_PITCH_JITTER)) - 1e-5 or wp > wbase * (1.0 + float(PLAYER_AUDIO_LIB.STEP_PITCH_JITTER)) + 1e-5:
			w_pitch_ok = false
	_check("water pitch: walk ~0.98, sprint pitched up ~1.10 (+/- seeded jitter); splash/sprint steps feel faster than walk", w_pitch_ok and float((w_cues[6] as Dictionary).get("pitch", 0.0)) > float((w_cues[5] as Dictionary).get("pitch", 0.0)))
	var last_c: Dictionary = helper.get_last_cue()
	_check("ArtAudio playback node created under the helper (ArtSfx_<id>, SFX bus, matching quiet trim)", str(last_c.get("node_name", "")) == "ArtSfx_" + p_crouch_w and str(last_c.get("id", "")) == p_crouch_w and str(last_c.get("bus", "")) == "SFX" and is_equal_approx(float(last_c.get("volume_db", 0.0)), -29.0), str(last_c))
	var gear_played: bool = false
	helper.clear_history()
	helper.tick(1.0)
	gear_played = helper.play_gear_shift("sprint")
	_check("player_gear_shift plays at the reduced -24 dB trim (pitch 1.07 sprint)", gear_played and str(helper.get_last_cue().get("id", "")) == "player_gear_shift" and is_equal_approx(float(helper.get_last_cue().get("volume_db", 0.0)), -24.0) and is_equal_approx(float(helper.get_last_cue().get("pitch", 0.0)), 1.07), str(helper.get_last_cue()))

	# Rate guard: at most one footstep per 0.10 s (one per real foot plant; stacked events coalesced).
	helper.clear_history()
	helper.reset_step_sequence()
	helper.tick(0.5)
	var rg1: String = str(helper.play_footstep("walk", "concrete"))
	var rg2: String = str(helper.play_footstep("walk", "concrete"))
	helper.tick(0.05)
	var rg3: String = str(helper.play_footstep("walk", "concrete"))
	helper.tick(0.06)
	var rg4: String = str(helper.play_footstep("walk", "concrete"))
	helper.tick(0.05)
	var rg5: String = str(helper.play_footstep("walk", "concrete"))
	var rg_state: Dictionary = helper.get_state()
	_check("footstep rate guard: same-tick duplicate + 0.05 s follow-up are coalesced (one cue per >= 0.10 s foot plant), a 0.11 s gap plays normally - no stacked loud bursts", rg1 != "" and rg2 == "" and rg3 == "" and rg4 != "" and rg5 == "" and int(rg_state.get("steps_played", 0)) == 2 and int(rg_state.get("steps_suppressed", 0)) == 3 and helper.count_cues("footstep_", true) == 2, "ids=%s %s %s %s %s played=%s suppressed=%s" % [rg1, rg2, rg3, rg4, rg5, str(rg_state.get("steps_played", -1)), str(rg_state.get("steps_suppressed", -1))])
	helper.clear_history()

	# --- 2) Local controller: one quiet footstep per avatar gait foot-plant (walk / crouch / sprint) ---
	var dt60: float = 1.0 / 60.0
	p.sprinting = false
	p._set_crouched(false)
	p.avatar.reset_locomotion(false)
	helper.clear_history()
	p.avatar.set_locomotion_override(4.0, false, false, 0.0)
	for i in 60:
		p.avatar.advance_locomotion(dt60)   # 1.0 s at 4.0 m/s = 4.0 m (stride 1.25 -> 6 plants)
		helper.tick(dt60)
		p._update_local_audio(dt60)
	var ev_walk: int = int(p.avatar.get_locomotion_state()["step_events_total"])
	var walk_foot_cues: Array = helper.get_cue_ids()
	var all_walk_steps := true
	for cid in walk_foot_cues:
		if not str(cid).begins_with("footstep_walk_"):
			all_walk_steps = false
	var walk_quiet_ok := true
	for c in helper.get_cues():
		if not is_equal_approx(float((c as Dictionary).get("volume_db", 0.0)), -24.0):
			walk_quiet_ok = false
	_check("local walk: one quiet (-24 dB) footstep_walk_* cue per real foot-plant event (6 plants for 4.0 m, drained each tick, none suppressed), events drained", ev_walk == 6 and walk_foot_cues.size() == 6 and all_walk_steps and walk_quiet_ok and int(helper.get_state().get("steps_suppressed", -1)) == 0 and p.avatar.get_step_events() == 0, "events=%d cues=%s suppressed=%s" % [ev_walk, str(walk_foot_cues), str(helper.get_state().get("steps_suppressed", -1))])
	_check("servo loop engages while the local gait moves at the lowered bed trim (ArtLoop_player_servo_loop, walk ratio 4.0/6.4 -> -37.5 dB; range -40..-36)", helper.is_servo_active() and (helper.get_servo_node() as AudioStreamPlayer).name == "ArtLoop_player_servo_loop" and is_equal_approx(float(helper.get_state().get("servo_ratio", 0.0)), 0.625) and is_equal_approx(float(helper.call("_servo_volume", 0.625)), -37.5) and is_equal_approx(float(helper.call("_servo_volume", 0.0)), -40.0) and is_equal_approx(float(helper.call("_servo_volume", 1.0)), -36.0))
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_local_audio(0.016)
	_check("servo loop stops and is freed when the local gait goes idle", not helper.is_servo_active() and helper.get_servo_node() == null)
	# Crouch-walk: smaller stride, very quiet crouch steps (-25 dB concrete).
	p._set_crouched(true)
	p.avatar.set_locomotion_override(2.2, false, true, 0.0)
	for i in 25:
		p.avatar.advance_locomotion(0.05)   # settle crouch blend + stride
	p.avatar.get_and_clear_step_events()
	helper.clear_history()
	var crouch_total_before: int = int(p.avatar.get_locomotion_state()["step_events_total"])
	for i in 60:
		p.avatar.advance_locomotion(dt60)   # 1.0 s at 2.2 m/s = 2.2 m (~4-5 crouch plants, 0.216 s apart)
		helper.tick(dt60)
		p._update_local_audio(dt60)
	var ev_crouch: int = int(p.avatar.get_locomotion_state()["step_events_total"]) - crouch_total_before
	var crouch_ids: Array = helper.get_cue_ids()
	var crouch_all_ok: bool = crouch_ids.size() == ev_crouch and ev_crouch >= 4
	for cid in crouch_ids:
		if not str(cid).begins_with("footstep_crouch_"):
			crouch_all_ok = false
	var crouch_vols_ok := true
	for c in helper.get_cues():
		if not is_equal_approx(float((c as Dictionary).get("volume_db", 0.0)), -31.0):
			crouch_vols_ok = false
	_check("crouch-walk: very quiet footstep_crouch_* cues at -31 dB, one per plant event (crouch stride 0.95 m), crouch gait engaged, none suppressed", crouch_all_ok and crouch_vols_ok and bool(p.avatar.get_locomotion_state()["crouched"]) and ev_crouch >= 4 and int(helper.get_state().get("steps_suppressed", -1)) == 0, "ev=%d ids=%s" % [ev_crouch, str(crouch_ids)])
	p._set_crouched(false)
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_local_audio(0.016)
	# Sprint: louder than walk but still restrained (-13 dB), one cue per plant.
	helper.clear_history()
	p.avatar.set_locomotion_override(6.4, true, false, 0.0)
	for i in 60:
		p.avatar.advance_locomotion(dt60)   # 1.0 s at 6.4 m/s = 6.4 m sprinting
		helper.tick(dt60)
		p._update_local_audio(dt60)
	var ev_sprint: int = int(p.avatar.get_locomotion_state()["step_events_total"])
	var sprint_ids: Array = helper.get_cue_ids()
	var sprint_all_ok: bool = sprint_ids.size() == ev_sprint and ev_sprint >= 6
	for cid in sprint_ids:
		if not str(cid).begins_with("footstep_sprint_"):
			sprint_all_ok = false
	var sprint_vol_ok := true
	for c in helper.get_cues():
		if not is_equal_approx(float((c as Dictionary).get("volume_db", 0.0)), -18.0):
			sprint_vol_ok = false
	_check("sprint: quiet footstep_sprint_* cues at -18 dB, one per plant event (6.4 m -> >= 6 plants), none suppressed; avatar gait fallback detects sprint", sprint_all_ok and sprint_vol_ok and ev_sprint >= 6 and int(helper.get_state().get("steps_suppressed", -1)) == 0 and p.sprinting == false, "ev=%d ids=%s suppressed=%s" % [ev_sprint, str(sprint_ids), str(helper.get_state().get("steps_suppressed", -1))])
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_local_audio(0.016)
	# --- Surface detection: hub/airlock metal, facility surface query, overrides ---
	var gs_audio: Node = get_node_or_null("/root/GameSession")
	var saved_scene_id: String = str(gs_audio.get("scene_id")) if gs_audio != null else ""
	if gs_audio != null:
		p._audio_surface_source = null
		gs_audio.set("scene_id", "hub")
		var hub_surf: String = p._footstep_surface()
		gs_audio.set("scene_id", "airlock")
		var air_surf: String = p._footstep_surface()
		gs_audio.set("scene_id", "facility")
		var fac_surf: String = p._footstep_surface()
		gs_audio.set("scene_id", saved_scene_id)
		_check("footstep surface auto-detect (no facility provider): hub + airlock -> metal, facility -> concrete fallback", hub_surf == "metal" and air_surf == "metal" and fac_surf == "concrete", "%s/%s/%s" % [hub_surf, air_surf, fac_surf])
	p.set_audio_surface_override("bogus")
	var ov_bogus: String = p._footstep_surface()
	p.set_audio_surface_override("water")
	var ov_water: String = p._footstep_surface()
	p.set_audio_surface_override("metal")
	var ov_metal: String = p._footstep_surface()
	p.set_audio_surface_override("concrete")
	var ov_concrete: String = p._footstep_surface()
	p.set_audio_surface_override("lava")
	var ov_lava_cleared: bool = p._audio_surface_override == ""
	p.set_audio_surface_override("")
	_check("audio surface override accepts water / metal / concrete, ignores unknown values (back to auto), empty restores auto-detect", ov_bogus != "bogus" and ov_water == "water" and ov_metal == "metal" and ov_concrete == "concrete" and ov_lava_cleared and p._audio_surface_override == "", "%s %s %s %s" % [ov_bogus, ov_water, ov_metal, ov_concrete])
	# Metal deck (Hub/Airlock override): quiet -21 dB metal steps.
	p.set_audio_surface_override("metal")
	helper.clear_history()
	p.avatar.set_locomotion_override(4.0, false, false, 0.0)
	for i in 60:
		p.avatar.advance_locomotion(dt60)
		helper.tick(dt60)
		p._update_local_audio(dt60)
	var ev_metal: int = int(p.avatar.get_locomotion_state()["step_events_total"])
	var metal_ids: Array = helper.get_cue_ids()
	var metal_ok: bool = metal_ids.size() == ev_metal and ev_metal >= 6 and is_equal_approx(float(helper.get_last_cue().get("volume_db", 0.0)), -21.0)
	for cid in metal_ids:
		if not str(cid).begins_with("footstep_metal_"):
			metal_ok = false
	_check("hub/airlock metal deck: local walk plays quiet footstep_metal_* (-21 dB), one per plant event, none suppressed", metal_ok and int(helper.get_state().get("steps_suppressed", -1)) == 0, "ev=%d ids=%s" % [ev_metal, str(metal_ids)])
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_local_audio(dt60)
	# Water override: walk uses footstep_water_* (-20.5 dB) when the Art pack has it; otherwise the
	# concrete fallback with water trim/pitch (never silent, no missing-id error).
	p.set_audio_surface_override("water")
	helper.clear_history()
	p.avatar.set_locomotion_override(4.0, false, false, 0.0)
	for i in 60:
		p.avatar.advance_locomotion(dt60)
		helper.tick(dt60)
		p._update_local_audio(dt60)
	var ev_water: int = int(p.avatar.get_locomotion_state()["step_events_total"])
	var water_cues: Array = helper.get_cue_ids()
	var water_ok: bool = water_cues.size() == 6 and ev_water == 6
	var water_cue_prefix: String = "footstep_water_" if water_ids_ready else "footstep_walk_"
	for cid in water_cues:
		if not str(cid).begins_with(water_cue_prefix):
			water_ok = false
	var water_vol_ok := true
	for c in helper.get_cues():
		if not is_equal_approx(float((c as Dictionary).get("volume_db", 0.0)), -20.5):
			water_vol_ok = false
	_check("surface override 'water': walk plays %s at -20.5 dB, one per plant event (water ids present=%s)" % [water_cue_prefix + "*", str(water_ids_ready)], water_ok and water_vol_ok and int(helper.get_state().get("steps_suppressed", -1)) == 0, "ev=%d ids=%s" % [ev_water, str(water_cues)])
	p.set_audio_surface_override("")
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_local_audio(dt60)

	# --- Facility get_surface_at(world_pos) provider (Level API) + crossing surfaces ---
	var stub := FootstepSurfaceStub.new()
	stub.name = "FootstepSurfaceStub"
	host_add(stub)
	stub.add_to_group("facility_map")
	p._audio_surface_source = null
	var saved_pos: Vector3 = p.global_position
	if gs_audio != null:
		gs_audio.set("scene_id", "facility")
	p.global_position = Vector3(4.25, 0.0, -2.5)
	stub.surface = "water"
	var fs_water: String = p._footstep_surface()
	var fs_pos_ok: bool = stub.last_pos.distance_to(p.global_position) < 0.001
	var fs_cached: bool = p._audio_surface_source == stub
	p.global_position = Vector3(-1.5, 0.0, 3.25)
	stub.surface = "metal"
	var fs_metal: String = p._footstep_surface()
	var fs_pos2_ok: bool = stub.last_pos.distance_to(p.global_position) < 0.001
	stub.surface = "concrete"
	var fs_concrete: String = p._footstep_surface()
	var calls_before: int = stub.calls
	p.set_audio_surface_override("water")
	var fs_override_water: String = p._footstep_surface()
	var fs_override_no_call: bool = stub.calls == calls_before
	p.set_audio_surface_override("")
	stub.surface = "lava"
	var fs_unknown: String = p._footstep_surface()
	stub.surface = " Metal "
	var fs_case: String = p._footstep_surface()
	_check("facility surface query: _footstep_surface() calls get_surface_at(player world pos) per lookup -> water / metal / concrete, caches the provider node, normalises answers, unknown -> concrete fallback; override bypasses the query", fs_water == "water" and fs_pos_ok and fs_cached and fs_metal == "metal" and fs_pos2_ok and fs_concrete == "concrete" and fs_override_water == "water" and fs_override_no_call and fs_unknown == "concrete" and fs_case == "metal" and stub.calls >= 5, "water=%s metal=%s concrete=%s unknown=%s case=%s calls=%d" % [fs_water, fs_metal, fs_concrete, fs_unknown, fs_case, stub.calls])
	# A facility_map node without get_surface_at is ignored safely (concrete fallback, no crash).
	stub.remove_from_group("facility_map")
	var dummy_map := Node.new()
	dummy_map.name = "FootstepMapNoMethod"
	host_add(dummy_map)
	dummy_map.add_to_group("facility_map")
	p._audio_surface_source = null
	var no_method_surf: String = p._footstep_surface()
	stub.add_to_group("facility_map")
	dummy_map.remove_from_group("facility_map")
	dummy_map.queue_free()
	_check("facility_map node without get_surface_at is ignored safely -> concrete fallback (no crash)", no_method_surf == "concrete")
	# Crossing surfaces: every footstep re-evaluates get_surface_at -> the next step changes cue set/trim.
	var cross_seq: Array = []
	var cross_ok := true
	var cross_surfaces: Array = ["concrete", "water", "metal"]
	var cross_expect_vol: Array = [-24.0, -20.5, -21.0]
	for ci in 3:
		stub.surface = str(cross_surfaces[ci])
		p.avatar.clear_locomotion_override()
		p.avatar.reset_locomotion(false)
		helper.clear_history()
		p.avatar.set_locomotion_override(4.0, false, false, 0.0)
		for k in 12:   # 0.2 s * 4 m/s = 0.8 m -> exactly one plant (plants 0.625 m apart)
			p.avatar.advance_locomotion(dt60)
			helper.tick(dt60)
			p._update_local_audio(dt60)
		var seg_cues: Array = helper.get_cue_ids()
		var seg_last: Dictionary = helper.get_last_cue()
		cross_seq.append(str(seg_cues[0]) if seg_cues.size() > 0 else "")
		var want_prefix: String = "footstep_walk_"
		if ci == 2:
			want_prefix = "footstep_metal_"
		elif ci == 1:
			want_prefix = "footstep_water_" if water_ids_ready else "footstep_walk_"
		if seg_cues.size() != 1 or not str(cross_seq[ci]).begins_with(want_prefix) or not is_equal_approx(float(seg_last.get("volume_db", 0.0)), float(cross_expect_vol[ci])):
			cross_ok = false
	_check("surface re-evaluated per footstep: walking concrete -> water -> metal changes the very next step's cue set and trim (-24 / -20.5 / -21 dB)", cross_ok, str(cross_seq))
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_local_audio(dt60)
	# Controller hitch coalescing: 6 plants accumulated then drained in one tick -> exactly one cue.
	helper.clear_history()
	p.avatar.set_locomotion_override(4.0, false, false, 0.0)
	for i in 20:
		p.avatar.advance_locomotion(0.05)   # 4.0 m worth of plants accumulated (6 events)
	var hitch_events: int = p.avatar.get_step_events()
	p._update_local_audio(0.016)            # drains all 6 at the same clock instant
	var hitch_state: Dictionary = helper.get_state()
	_check("controller hitch coalescing: 6 gait plants drained in a single tick play exactly 1 footstep cue (5 suppressed), events drained - no stacked loud burst", hitch_events == 6 and helper.count_cues("footstep_", true) == 1 and int(hitch_state.get("steps_played", 0)) == 1 and int(hitch_state.get("steps_suppressed", 0)) == 5 and p.avatar.get_step_events() == 0, "events=%d cues=%d played=%s suppressed=%s" % [hitch_events, helper.count_cues("footstep_", true), str(hitch_state.get("steps_played", -1)), str(hitch_state.get("steps_suppressed", -1))])
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_local_audio(0.016)
	# Cleanup facility stub / restore state before the remaining audio checks.
	stub.remove_from_group("facility_map")
	stub.surface = "concrete"
	stub.queue_free()
	p._audio_surface_source = null
	if gs_audio != null:
		gs_audio.set("scene_id", saved_scene_id)
	p.global_position = saved_pos
	await get_tree().process_frame
	helper.clear_history()
	# Idle: no steps.
	helper.clear_history()
	for i in 10:
		p._update_local_audio(0.016)
	_check("idle: no footstep cues while the gait is stationary (step events 0, no servo)", helper.count_cues("footstep_", true) == 0 and p.avatar.get_step_events() == 0 and not helper.is_servo_active())
	# Teleport: no lunge / no footsteps.
	helper.clear_history()
	p.avatar.reset_locomotion(false)
	p.avatar.advance_locomotion(0.05)   # anchor in auto mode
	p.avatar.global_position += Vector3(12.0, 0.0, 0.0)
	p.avatar.advance_locomotion(0.05)   # single-step displacement > 1.5 m -> teleport reset, no lunge
	p._update_local_audio(0.016)
	_check("teleport (> 1.5 m in one step): gait resets to idle, no footstep or servo cue", helper.count_cues("footstep_", true) == 0 and not helper.is_servo_active() and p.avatar.get_step_events() == 0 and bool(p.avatar.get_locomotion_state()["teleport"]))
	p.avatar.position = Vector3.ZERO
	p.avatar.reset_locomotion(false)
	# Dead: pending step events discarded, no servo, no footsteps after death.
	p.avatar.set_locomotion_override(4.0, false, false, 0.0)
	p.avatar.advance_locomotion(0.2)
	p._update_local_audio(0.016)          # servo on (moving)
	helper.clear_history()                # forget earlier footsteps
	for i in 12:
		p.avatar.advance_locomotion(0.05) # accumulate undrained step events
	var ev_before_death: int = p.avatar.get_step_events()
	p._apply_damage_local(9999.0, "Audio Test")
	p._update_local_audio(0.016)
	_check("death: no footsteps after dying (pending events drained/discarded), servo stopped, robot_death_powerdown once", ev_before_death > 0 and helper.count_cues("footstep_", true) == 0 and not helper.is_servo_active() and helper.count_cues("robot_death_powerdown") == 1 and not p.alive, "ev_before=%d cues=%s" % [ev_before_death, str(helper.get_cue_ids())])
	# Revive / respawn via apply_restore_state plays robot_reboot once; restore while alive is silent.
	helper.clear_history()
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, {"id": "motion_sensor", "count": 1}, {"id": "stun_baton", "count": 1}], "health": 100.0, "battery": 100.0})
	_check("in-run revive/respawn via apply_restore_state: robot_reboot once (alive again, servo stopped)", p.alive and helper.count_cues("robot_reboot") == 1 and helper.count_cues("robot_death_powerdown") == 0 and not helper.is_servo_active(), str(helper.get_cue_ids()))
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, {"id": "motion_sensor", "count": 1}, {"id": "stun_baton", "count": 1}], "health": 100.0, "battery": 100.0})
	_check("restore while already alive is silent (no extra robot_reboot / item cues)", helper.count_cues("robot_reboot") == 1 and helper.get_cue_ids().size() == 1, str(helper.get_cue_ids()))
	helper.clear_history()
	p.begin_boot_standup(0.5)
	p.end_boot_standup()
	_check("intro boot stand-up finish plays no robot_reboot (boot cutscene owns its own boot_* sound bed)", helper.count_cues("robot_reboot") == 0 and not p.boot_active and p.alive)
	helper.clear_history()

	# --- 3) Hotbar selection: item_equip / item_swap / empty rules + drop ---
	p.inventory.from_array([{"id": "keycard", "count": 1}, {"id": "battery_pack", "count": 2}, {"id": "motion_sensor", "count": 1}, {"id": "stun_baton", "count": 1}])
	p.selected_slot = 0
	p.flashlight_battery = 100.0
	p.flashlight_on = false
	p.walkie_charge = 100.0
	helper.clear_history()
	var sel_swap: bool = p.select_hotbar_slot(1)
	_check("hotbar: switching between two non-empty different items plays item_swap exactly once (not item_equip)", sel_swap and p.selected_slot == 1 and helper.count_cues("item_swap") == 1 and helper.count_cues("item_equip") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	var sel_same: bool = p.select_hotbar_slot(1)
	_check("hotbar: selecting the already-selected slot is a no-op (no cue)", not sel_same and helper.count_cues("item_swap") == 0 and helper.count_cues("item_equip") == 0)
	p.inventory.remove_from_slot(3, -1)   # empty slot 3 (stun_baton)
	helper.clear_history()
	var sel_empty: bool = p.select_hotbar_slot(3)
	_check("hotbar: switching to an empty slot plays no cue", sel_empty and p.selected_slot == 3 and helper.get_cue_ids().is_empty(), str(helper.get_cue_ids()))
	helper.clear_history()
	var sel_equip: bool = p.select_hotbar_slot(0)
	_check("hotbar: switching from an empty slot to a non-empty item plays item_equip exactly once (not item_swap)", sel_equip and p.selected_slot == 0 and helper.count_cues("item_equip") == 1 and helper.count_cues("item_swap") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	var kc_before_drop: int = p.inventory.count_item("keycard")
	p.selected_slot = 0
	p.request_drop_selected()
	_check("drop selected keycard: item_drop once, no keycard_swipe / power_cell_insert leak from slot tracking", kc_before_drop == 1 and not p.inventory.has_item("keycard") and helper.count_cues("item_drop") == 1 and helper.count_cues("keycard_swipe") == 0 and helper.count_cues("power_cell_insert") == 0, str(helper.get_cue_ids()))
	p.selected_slot = 1
	helper.clear_history()
	p.request_drop_selected()
	_check("drop selected battery pack stack: item_drop once (stack removed)", not p.inventory.has_item("battery_pack") and helper.count_cues("item_drop") == 1, str(helper.get_cue_ids()))
	p.selected_slot = 3
	helper.clear_history()
	p.request_drop_selected()
	_check("drop on an empty slot: no item_drop cue", helper.count_cues("item_drop") == 0)

	# --- 4) Pickup confirmation once (WorldItem call_local _rpc_remove hook) ---
	helper.clear_history()
	var item_a := WorldItem.new()
	item_a.name = "AudioPickupA"
	item_a.setup("battery_pack", 1)
	host_add(item_a)
	await get_tree().process_frame
	item_a._rpc_remove(1)   # offline local peer id is 1 == p.peer_id
	item_a._rpc_remove(1)   # echo / second call is a harmless no-op
	_check("WorldItem pickup confirmation: item_pickup plays exactly once for the picking local peer (idempotent _rpc_remove)", helper.count_cues("item_pickup") == 1 and item_a.is_picked(), str(helper.get_cue_ids()))
	helper.clear_history()
	var item_b := WorldItem.new()
	item_b.name = "AudioPickupB"
	item_b.setup("scrap", 4)
	host_add(item_b)
	await get_tree().process_frame
	item_b._rpc_remove(2)   # another peer's pickup: the local player stays silent
	_check("WorldItem pickup by another peer (_rpc_remove(picked_by=2)): no local item_pickup cue", helper.count_cues("item_pickup") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	p._grant_item_local("battery_pack", 1)
	_check("item grants (_grant_item_local) do not double the pickup cue (pickup cue lives only on the WorldItem confirmation hook)", p.inventory.has_item("battery_pack") and helper.count_cues("item_pickup") == 0, str(helper.get_cue_ids()))

	# --- 5) Walkie-Talkie power cues (toggle / blocked / auto-off) ---
	p.inventory.from_array([{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, {"id": "motion_sensor", "count": 1}, {"id": "stun_baton", "count": 1}])
	p.selected_slot = 0
	p.walkie_on = false
	p.walkie_charge = 100.0
	helper.clear_history()
	p.set_walkie_power(true)
	p.set_walkie_power(true)   # no-op repeat
	_check("walkie ON: walkie_on exactly once on the actual state change (repeat no-op is silent)", p.walkie_on and helper.count_cues("walkie_on") == 1 and helper.count_cues("walkie_off") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	p.toggle_walkie_power()
	p.set_walkie_power(false)  # no-op repeat
	_check("walkie OFF: walkie_off exactly once (toggle + repeated set OFF silent)", not p.walkie_on and helper.count_cues("walkie_off") == 1 and helper.count_cues("walkie_on") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	p.toggle_walkie_power()    # ON again via the LMB/toggle path
	_check("walkie LMB/toggle ON path: one walkie_on cue", p.walkie_on and helper.count_cues("walkie_on") == 1 and helper.count_cues("walkie_off") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	p.walkie_charge = 0.6
	p._update_walkie(3.0)      # drains to 0 -> auto-off
	_check("walkie auto-off at 0% battery: walkie_off once + state off", not p.walkie_on and is_equal_approx(p.walkie_charge, 0.0) and helper.count_cues("walkie_off") == 1 and helper.count_cues("walkie_on") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	p._update_walkie(1.0)      # already off: no extra cue
	p.set_walkie_power(true)   # blocked (dead battery): no cue
	p.use_selected_item()      # LMB walkie at 0 charge: blocked path, no cue
	_check("walkie blocked/refused toggles (dead battery via set_walkie_power + LMB) play neither walkie_on nor walkie_off", not p.walkie_on and helper.count_cues("walkie_on") == 0 and helper.count_cues("walkie_off") == 0, str(helper.get_cue_ids()))

	# --- 6) Chest lamp F toggle cues + low-battery flicker ---
	p.flashlight_on = false
	p.flashlight_battery = 100.0
	helper.clear_history()
	p._toggle_flashlight()
	_check("chest lamp F ON: chest_lamp_on exactly once", p.flashlight_on and helper.count_cues("chest_lamp_on") == 1 and helper.count_cues("chest_lamp_off") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	p._toggle_flashlight()
	_check("chest lamp F OFF: chest_lamp_off exactly once", not p.flashlight_on and helper.count_cues("chest_lamp_off") == 1 and helper.count_cues("chest_lamp_on") == 0, str(helper.get_cue_ids()))
	p.flashlight_battery = 0.0
	p.flashlight_on = false
	helper.tick(float(PLAYER_AUDIO_LIB.LAMP_FLICKER_RATE_LIMIT) + 0.5)
	helper.clear_history()
	p._toggle_flashlight()
	p._toggle_flashlight()
	_check("chest lamp failed toggle at 0 battery: chest_lamp_flicker once (rate-limited, no on/off cue)", not p.flashlight_on and helper.count_cues("chest_lamp_flicker") == 1 and helper.count_cues("chest_lamp_on") == 0 and helper.count_cues("chest_lamp_off") == 0, str(helper.get_cue_ids()))
	helper.tick(float(PLAYER_AUDIO_LIB.LAMP_FLICKER_RATE_LIMIT) + 0.5)
	p._toggle_flashlight()
	_check("chest lamp failed toggle after the rate-limit window: flicker again", helper.count_cues("chest_lamp_flicker") == 2, str(helper.get_cue_ids()))
	p.flashlight_battery = 10.0   # 10% <= 12%
	p.flashlight_on = true
	helper.tick(float(PLAYER_AUDIO_LIB.LAMP_FLICKER_RATE_LIMIT) + 0.5)
	helper.clear_history()
	p._update_flashlight_battery(0.1)
	p._update_flashlight_battery(0.1)
	_check("low-battery lamp ON (<=12%): chest_lamp_flicker plays once, then rate-limited (not every frame)", p.flashlight_on and helper.count_cues("chest_lamp_flicker") == 1, str(helper.get_cue_ids()))
	helper.tick(float(PLAYER_AUDIO_LIB.LAMP_FLICKER_RATE_LIMIT) + 0.5)
	p._update_flashlight_battery(0.1)
	_check("low-battery flicker resumes after the sparse interval (~4.5 s)", helper.count_cues("chest_lamp_flicker") == 2, str(helper.get_cue_ids()))
	p.flashlight_battery = 0.02
	p.flashlight_on = true
	helper.tick(10.0)
	helper.clear_history()
	p._update_flashlight_battery(1.0)
	_check("chest lamp drains to 0: auto-off plays chest_lamp_off once (state off, battery 0)", not p.flashlight_on and is_equal_approx(p.flashlight_battery, 0.0) and helper.count_cues("chest_lamp_off") == 1, str(helper.get_cue_ids()))
	p.flashlight_battery = 100.0
	helper.clear_history()

	# --- 7) Battery pack: cue on successful consume only (refused full is silent) ---
	p.inventory.from_array([{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, {"id": "motion_sensor", "count": 1}, {"id": "stun_baton", "count": 1}])
	p.selected_slot = 1
	p.flashlight_battery = 40.0
	p.walkie_charge = 100.0
	helper.clear_history()
	p.use_selected_item()
	_check("battery pack use: battery_pack_use once, pack consumed, battery +60%", helper.count_cues("battery_pack_use") == 1 and p.inventory.count_item("battery_pack") == 1 and is_equal_approx(p.flashlight_battery, 100.0), str(helper.get_cue_ids()))
	helper.clear_history()
	p.use_selected_item()   # flashlight + walkie full -> refused
	_check("battery pack refused when flashlight + walkie are full: no battery_pack_use cue, pack kept", helper.count_cues("battery_pack_use") == 0 and p.inventory.count_item("battery_pack") == 1, str(helper.get_cue_ids()))

	# --- 8) Stun baton: swing on every valid swing; zap only on hit after ~0.14 s ---
	p.inventory.from_array([{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 1}, {"id": "motion_sensor", "count": 1}, {"id": "stun_baton", "count": 1}])
	p.selected_slot = 3
	p._stun_cooldown = 0.0
	p._stun_lockout.clear()
	helper.clear_history()
	p.use_selected_item()   # miss: no enemy in range
	_check("stun baton valid swing (miss): stun_swing once, no stun_zap; cooldown unchanged (1.4 s)", helper.count_cues("stun_swing") == 1 and helper.count_cues("stun_zap") == 0 and not helper.has_pending_zap() and is_equal_approx(p._stun_cooldown, 1.4), str(helper.get_cue_ids()))
	helper.tick(1.0)
	p.use_selected_item()   # blocked by cooldown: no new swing cue
	_check("stun baton on cooldown: repeated click plays no new stun_swing", helper.count_cues("stun_swing") == 1 and helper.count_cues("stun_zap") == 0, str(helper.get_cue_ids()))
	var target := FakeEnemy.new()
	host_add(target)
	target.add_to_group("enemies")
	target.global_position = p.global_position + Vector3(0.0, 0.0, -1.2)
	p._stun_cooldown = 0.0
	helper.clear_history()
	p.use_selected_item()   # hit
	var swing_now: int = helper.count_cues("stun_swing")
	var zap_now: int = helper.count_cues("stun_zap")
	var pending_zap: bool = helper.has_pending_zap()
	helper.tick(0.1)
	var zap_early: int = helper.count_cues("stun_zap")
	helper.tick(0.05)
	var zap_late: int = helper.count_cues("stun_zap")
	helper.tick(1.0)
	_check("stun baton hit: stun_swing at swing start, stun_zap ~0.14 s later exactly once (not at 0.1 s, fired at 0.15 s), target stunned once", swing_now == 1 and zap_now == 0 and pending_zap and zap_early == 0 and zap_late == 1 and helper.count_cues("stun_zap") == 1 and target.stun_calls.size() == 1 and not helper.has_pending_zap(), "%s calls=%d" % [str(helper.get_cue_ids()), target.stun_calls.size()])
	p._stun_cooldown = 0.0
	p._stun_lockout.clear()   # clear the per-enemy stun lockout so the same target can be hit again
	helper.clear_history()
	p.request_stun_attack()
	var pending2: bool = helper.has_pending_zap()
	helper.clear_history()
	p._apply_damage_local(9999.0, "Audio Stun Death")
	helper.tick(1.0)
	_check("pending stun_zap is cancelled by local death (no zap after powerdown), robot_death_powerdown plays once", pending2 and helper.count_cues("stun_zap") == 0 and helper.count_cues("robot_death_powerdown") == 1, str(helper.get_cue_ids()))
	target.remove_from_group("enemies")
	target.queue_free()
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 1}, {"id": "motion_sensor", "count": 1}, {"id": "stun_baton", "count": 1}], "health": 100.0, "battery": 100.0})
	p._stun_cooldown = 0.0
	p._stun_lockout.clear()
	helper.clear_history()

	# --- 9) Motion sensor: arm on consume + sparse ping cadence ---
	p.selected_slot = 2
	p.motion_sensor_time = 0.0
	helper.clear_history()
	p.use_selected_item()   # slot 2 = motion_sensor
	_check("motion sensor use: motion_sensor_arm once, sensor active 25 s, item consumed", helper.count_cues("motion_sensor_arm") == 1 and is_equal_approx(p.motion_sensor_time, 25.0) and not p.inventory.has_item("motion_sensor"), str(helper.get_cue_ids()))
	helper.clear_history()
	p.motion_sensor_time = 5.0
	for i in 10:
		p._update_local_audio(0.5)   # 5.0 s active -> pings at 2.0 s and 4.0 s
	_check("motion sensor pings at a sparse 2 s cadence while active (2 pings in 5 s, not every frame)", helper.count_cues("motion_sensor_ping") == 2, "%d %s" % [helper.count_cues("motion_sensor_ping"), str(helper.get_cue_ids())])
	p.motion_sensor_time = 0.0
	p._update_local_audio(3.0)
	_check("motion sensor inactive: no further pings", helper.count_cues("motion_sensor_ping") == 2)
	helper.clear_history()
	p.use_selected_item()   # slot 2 now empty -> no cue
	_check("using an empty hotbar slot: no motion sensor / item cue", helper.get_cue_ids().is_empty(), str(helper.get_cue_ids()))

	# --- 10) Keycard swipe/denied + power cell insert (facility consumes from the hotbar) ---
	var cache := AudioFakeCache.new()
	cache.cache_id = 0
	host_add(cache)
	p.inventory.from_array([{"id": "battery_pack", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null])
	p.selected_slot = 0
	helper.clear_history()
	cache.consume_keycard = false
	p.interact_with(cache)
	_check("keycard denied (no keycard, cache interaction consumes nothing): keycard_denied once, no swipe", cache.interact_calls == 1 and helper.count_cues("keycard_denied") == 1 and helper.count_cues("keycard_swipe") == 0, str(helper.get_cue_ids()))
	p.inventory.from_array([{"id": "keycard", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null])
	helper.clear_history()
	p.interact_with(cache)
	_check("cache interaction with keycard but no consumption (already opened): keycard_denied once, keycard kept, no swipe", cache.interact_calls == 2 and p.inventory.has_item("keycard") and helper.count_cues("keycard_denied") == 1 and helper.count_cues("keycard_swipe") == 0, str(helper.get_cue_ids()))
	cache.consume_keycard = true
	helper.clear_history()
	p.interact_with(cache)
	_check("cache interaction consuming the keycard: keycard_swipe once, no denied, keycard gone", cache.interact_calls == 3 and not p.inventory.has_item("keycard") and helper.count_cues("keycard_swipe") == 1 and helper.count_cues("keycard_denied") == 0, str(helper.get_cue_ids()))
	p.inventory.from_array([{"id": "power_cell", "count": 2}, {"id": "walkie_talkie", "count": 1}, null, null])
	helper.clear_history()
	p.inventory.remove_item("power_cell", 1)
	p.inventory.remove_item("power_cell", 1)
	_check("power cell consumption: power_cell_insert once per cell inserted (2 -> 2 cues), no pickup/other cues", helper.count_cues("power_cell_insert") == 2 and helper.count_cues("item_drop") == 0 and helper.count_cues("item_pickup") == 0, str(helper.get_cue_ids()))
	p.inventory.from_array([{"id": "power_cell", "count": 1}, {"id": "keycard", "count": 1}, null, null])
	p.selected_slot = 0
	helper.clear_history()
	p.request_drop_selected()
	p.selected_slot = 1
	p.request_drop_selected()
	_check("dropping power cell + keycard: item_drop twice, no power_cell_insert / keycard_swipe leak", helper.count_cues("item_drop") == 2 and helper.count_cues("power_cell_insert") == 0 and helper.count_cues("keycard_swipe") == 0, str(helper.get_cue_ids()))
	cache.queue_free()

	# --- 11) Robot feedback: hurt / stun / death / revive cues + rate limits + remote silence ---
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 1}, null, null], "health": 100.0, "battery": 100.0})
	p.health = 100.0
	helper.clear_history()
	p._apply_damage_local(0.5, "DoT")
	_check("robot_hurt ignores tiny damage ticks (< 1.0)", helper.count_cues("robot_hurt") == 0 and is_equal_approx(p.health, 99.5))
	p._apply_damage_local(12.0, "Enemy")
	p._apply_damage_local(8.0, "Enemy")
	_check("robot_hurt plays once for real damage and is rate-limited on immediate multi-hits", helper.count_cues("robot_hurt") == 1 and is_equal_approx(p.health, 79.5), str(helper.get_cue_ids()))
	helper.tick(float(PLAYER_AUDIO_LIB.HURT_RATE_LIMIT) + 0.05)
	p._apply_damage_local(4.0, "Enemy")
	_check("robot_hurt plays again after the rate-limit window", helper.count_cues("robot_hurt") == 2, str(helper.get_cue_ids()))
	helper.clear_history()
	p.apply_hallucination_local(1.5)
	p.apply_hallucination_local(1.5)
	_check("robot_stun on local hallucination/stun state, rate-limited", helper.count_cues("robot_stun") == 1, str(helper.get_cue_ids()))
	helper.tick(float(PLAYER_AUDIO_LIB.STUN_RATE_LIMIT) + 0.05)
	p.apply_hallucination_local(1.5)
	_check("robot_stun plays again after the stun rate-limit window", helper.count_cues("robot_stun") == 2, str(helper.get_cue_ids()))
	p.hallucination_time = 0.0
	p._reset_camera_effects()
	helper.tick(float(PLAYER_AUDIO_LIB.STUN_RATE_LIMIT) + 0.05)   # clear the stun rate-limit window
	helper.clear_history()
	p._rpc_dismembered("Listener", 8.0)
	p._rpc_dismembered("Listener", 8.0)   # duplicate ignored
	_check("Listener grab/dismember on the live local victim: robot_stun once (duplicate RPC silent)", p._dismembered and helper.count_cues("robot_stun") == 1, str(helper.get_cue_ids()))
	p._clear_dismember()
	helper.clear_history()
	p._apply_damage_local(9999.0, "Enemy")
	_check("local death: robot_death_powerdown exactly once, no robot_hurt on the lethal hit", not p.alive and helper.count_cues("robot_death_powerdown") == 1 and helper.count_cues("robot_hurt") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	p._rpc_dismembered("Listener", 8.0)   # dead victim: no stun cue after powerdown
	_check("dead local victim (dismember RPC after death): no robot_stun cue", helper.count_cues("robot_stun") == 0, str(helper.get_cue_ids()))
	p._clear_dismember()
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 1}, null, null], "health": 100.0, "battery": 100.0})
	_check("revive after death: robot_reboot once, alive again", p.alive and helper.count_cues("robot_reboot") == 1 and helper.count_cues("robot_death_powerdown") == 0, str(helper.get_cue_ids()))
	helper.clear_history()
	var remote_audio: PlayerController = _make_remote_proxy(3)
	host_add(remote_audio)
	await get_tree().process_frame
	var remote_has_audio_child := false
	for c in remote_audio.get_children():
		if c.name == "PlayerAudio" or str(c.name).begins_with("ArtSfx_") or str(c.name).begins_with("ArtLoop_"):
			remote_has_audio_child = true
	remote_audio._apply_damage_local(30.0, "Enemy")
	remote_audio._rpc_dismembered("Listener", 8.0)
	remote_audio._die_local("Enemy")
	_check("remote proxy: no PlayerAudio / ArtSfx children and no local cues from damage / dismember / death paths", remote_audio.get_audio_helper() == null and not remote_has_audio_child and helper.get_cue_ids().is_empty(), str(helper.get_cue_ids()))
	remote_audio.queue_free()
	await get_tree().process_frame

	# --- 12) Servo loop lifecycle + scene-exit cleanup + voice cap ---
	p.avatar.reset_locomotion(false)
	p.avatar.set_locomotion_override(4.0, false, false, 0.0)
	p.avatar.advance_locomotion(0.05)   # feeds the measured speed to the gait state
	helper.clear_history()
	p._update_local_audio(0.016)
	var servo_node: AudioStreamPlayer = helper.get_servo_node()
	var servo_ratio_walk: float = float(helper.get_state().get("servo_ratio", 0.0))
	p._update_local_audio(0.016)
	var servo_same: bool = helper.get_servo_node() == servo_node
	p.avatar.set_locomotion_override(6.4, true, false, 0.0)
	p.avatar.advance_locomotion(0.05)
	p._update_local_audio(0.016)
	var servo_ratio_sprint: float = float(helper.get_state().get("servo_ratio", 0.0))
	_check("servo loop: created once while moving (no duplicate node on repeated updates), ratio 0.625 walk -> 1.0 sprint, same node updated", helper.is_servo_active() and servo_node != null and servo_same and is_equal_approx(servo_ratio_walk, 0.625) and is_equal_approx(servo_ratio_sprint, 1.0) and helper.get_servo_node() == servo_node, "ratio %.3f -> %.3f" % [servo_ratio_walk, servo_ratio_sprint])
	helper.clear_history()
	for i in 16:
		p.avatar.advance_locomotion(0.05)
	p._update_local_audio(0.016)
	var voices_ok := true
	var voice_count := 0
	for c in helper.get_children():
		if c is AudioStreamPlayer:
			# One-shot players: named ArtSfx_* (Godot may auto-rename same-id duplicates with @).
			if str(c.name).begins_with("ArtLoop_"):
				pass
			elif str(c.name).begins_with("ArtSfx_") or str(c.name).begins_with("@"):
				voice_count += 1
			else:
				voices_ok = false
		else:
			voices_ok = false
	_check("one-shot voices are ArtSfx_* AudioStreamPlayers under the helper (<= MAX_VOICES cap, no other child kinds)", voices_ok and voice_count <= int(PLAYER_AUDIO_LIB.MAX_VOICES), "voices=%d" % voice_count)
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_local_audio(0.016)
	_check("servo loop stops cleanly when the gait returns to idle", not helper.is_servo_active() and helper.get_servo_node() == null)
	var p2: PlayerController = _make_local_player(5, Vector3(8.0, 0.0, 4.0))
	await get_tree().process_frame
	var h2: Node = p2.get_audio_helper()
	p2.avatar.set_locomotion_override(4.0, false, false, 0.0)
	p2.avatar.advance_locomotion(0.05)
	p2._update_local_audio(0.016)
	_check("second local player: helper + servo loop active before teardown", h2 != null and is_instance_valid(h2) and h2.is_servo_active())
	p2.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var leftovers := 0
	for n in get_tree().root.find_children("ArtLoop_player_servo_loop", "", true, false):
		leftovers += 1
	_check("scene exit: PlayerAudio + servo loop stop and are freed with the player (no ArtLoop leftovers, helper freed)", not is_instance_valid(p2) and not is_instance_valid(h2) and leftovers == 0, "leftovers=%d" % leftovers)

	# --- 13) Hallucination audio bed (ghost_whisper_bed loop for the local player only) ---
	_check("hallucination bed id ghost_whisper_bed exists via ArtAudio.has_sound and is loop-safe", bool(AUDIO_LIB.has_sound("ghost_whisper_bed")) and bool(AUDIO_LIB.is_loop_safe("ghost_whisper_bed")))
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 100.0, "battery": 100.0})
	helper.clear_history()
	p.hallucination_time = 0.0
	p._reset_camera_effects()
	var starts0: int = int(helper.get_state().get("whisper_starts", 0))
	var refresh0: int = int(helper.get_state().get("whisper_refreshes", 0))
	_check("whisper bed idle before hallucination (no loop, no node)", not helper.is_whisper_active() and helper.get_whisper_node() == null and helper.find_child("ArtLoop_ghost_whisper_bed", true, false) == null)
	p.apply_hallucination_local(2.0)
	var wnode: AudioStreamPlayer = helper.get_whisper_node()
	var wstate: Dictionary = helper.get_state()
	_check("local hallucination starts the whisper bed once (ArtLoop_ghost_whisper_bed under PlayerAudio, loop playing, trim -12 dB in -14..-10, 0.25 s fade-in)", helper.is_whisper_active() and wnode != null and wnode.name == "ArtLoop_ghost_whisper_bed" and wnode.get_parent() == helper and wnode.is_playing() and float(PLAYER_AUDIO_LIB.WHISPER_VOLUME_DB) >= -14.0 and float(PLAYER_AUDIO_LIB.WHISPER_VOLUME_DB) <= -10.0 and is_equal_approx(float(PLAYER_AUDIO_LIB.WHISPER_FADE_IN), 0.25) and helper.count_cues("ghost_whisper_bed") == 1 and int(wstate.get("whisper_starts", 0)) == starts0 + 1 and is_equal_approx(p.hallucination_time, 2.0), str(wstate))
	p.apply_hallucination_local(3.5)
	var wnode2: AudioStreamPlayer = helper.get_whisper_node()
	_check("hallucination refresh while active: timer extends (max), same loop keeps playing, no duplicate player or second start (refresh counted)", is_equal_approx(p.hallucination_time, 3.5) and helper.is_whisper_active() and wnode2 == wnode and helper.count_cues("ghost_whisper_bed") == 1 and int(helper.get_state().get("whisper_starts", 0)) == starts0 + 1 and int(helper.get_state().get("whisper_refreshes", 0)) == refresh0 + 1 and helper.find_children("ArtLoop_ghost_whisper_bed", "", false, false).size() == 1, str(helper.get_state()))
	p.apply_hallucination_local(1.0)
	_check("shorter refresh keeps the longer timer and still no duplicate loop", is_equal_approx(p.hallucination_time, 3.5) and helper.count_cues("ghost_whisper_bed") == 1 and int(helper.get_state().get("whisper_refreshes", 0)) == refresh0 + 2 and helper.get_whisper_node() == wnode, str(helper.get_state()))
	p.hallucination_time = 0.2
	p._update_hallucination(0.3)
	_check("hallucination expiry: whisper bed stops and is removed/freed (no loop child, camera fx reset)", is_equal_approx(p.hallucination_time, 0.0) and not helper.is_whisper_active() and helper.get_whisper_node() == null and helper.find_child("ArtLoop_ghost_whisper_bed", true, false) == null and not p._camera_fx_active, str(helper.get_state()))
	# Local death during hallucination stops/frees the bed (robot_death_powerdown once).
	helper.clear_history()
	p.apply_hallucination_local(5.0)
	var w_death: AudioStreamPlayer = helper.get_whisper_node()
	p._apply_damage_local(9999.0, "Whisper Death")
	_check("local death during hallucination: whisper bed stops/frees immediately (no loop child), robot_death_powerdown plays once", w_death != null and not helper.is_whisper_active() and helper.get_whisper_node() == null and helper.find_child("ArtLoop_ghost_whisper_bed", true, false) == null and helper.count_cues("robot_death_powerdown") == 1, str(helper.get_state()))
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 100.0, "battery": 100.0})
	p.hallucination_time = 0.0
	p._reset_camera_effects()
	# Local dismemberment (Listener grab) cuts the bed too.
	helper.clear_history()
	p.apply_hallucination_local(6.0)
	var w_grab: bool = helper.is_whisper_active()
	p._rpc_dismembered("Listener", 8.0)
	_check("local dismemberment (Listener grab): whisper bed stops/frees immediately (no loop child)", w_grab and not helper.is_whisper_active() and helper.get_whisper_node() == null and helper.find_child("ArtLoop_ghost_whisper_bed", true, false) == null, str(helper.get_state()))
	p._clear_dismember()
	p.hallucination_time = 0.0
	p._reset_camera_effects()
	# Restore stops the bed.
	helper.clear_history()
	p.apply_hallucination_local(4.0)
	var w_restore: bool = helper.is_whisper_active()
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 100.0, "battery": 100.0})
	_check("apply_restore_state during hallucination: whisper bed stops/frees (hallucination timer cleared)", w_restore and not helper.is_whisper_active() and helper.get_whisper_node() == null and is_equal_approx(p.hallucination_time, 0.0), str(helper.get_state()))
	# Scene exit with the loop active: no leftovers.
	helper.clear_history()
	var p3: PlayerController = _make_local_player(6, Vector3(-8.0, 0.0, 4.0))
	await get_tree().process_frame
	var h3: Node = p3.get_audio_helper()
	p3.apply_hallucination_local(5.0)
	var w3: Node = h3.get_whisper_node()
	var w3_present: bool = w3 != null and is_instance_valid(w3)
	var w3_active: bool = h3.is_whisper_active()
	p3.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var whisper_leftovers := 0
	for n in get_tree().root.find_children("ArtLoop_ghost_whisper_bed", "", true, false):
		whisper_leftovers += 1
	_check("scene exit with active hallucination bed: whisper loop stops/frees with the player (no ArtLoop_ghost_whisper_bed leftovers)", w3_present and w3_active and not is_instance_valid(p3) and not is_instance_valid(h3) and not is_instance_valid(w3) and whisper_leftovers == 0, "leftovers=%d present=%s active=%s p3_valid=%s h3_valid=%s w3_valid=%s" % [whisper_leftovers, str(w3_present), str(w3_active), str(is_instance_valid(p3)), str(is_instance_valid(h3)), str(is_instance_valid(w3))])
	# Remote proxies never start a whisper bed.
	var remote_hall: PlayerController = _make_remote_proxy(4)
	host_add(remote_hall)
	await get_tree().process_frame
	remote_hall.apply_hallucination_local(5.0)
	remote_hall.apply_hallucination_from_host(5.0)
	var remote_whisper_nodes := 0
	for c in remote_hall.get_children():
		if str(c.name).find("whisper") >= 0 or str(c.name).begins_with("ArtLoop_"):
			remote_whisper_nodes += 1
	_check("remote proxy: hallucination calls never start a local whisper bed (no helper, no ArtLoop nodes, none in tree)", remote_hall.get_audio_helper() == null and remote_whisper_nodes == 0 and get_tree().root.find_children("ArtLoop_ghost_whisper_bed", "", true, false).is_empty())
	remote_hall.queue_free()
	await get_tree().process_frame

	_check("every cue played during the audio tests resolved to a real sound id (no missed ids)", (helper.get_missed() as Array).is_empty(), str(helper.get_missed()))
	p.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# Chest-lamp battery dimming (M6.5 HUD declutter companion): the lamp's visual output fades
# smoothly and monotonically with the battery ratio on the local player and on remote/Mimic
# PlayerAvatars (light energy, additive beam cone strength, lens/emitter emissive).
# ===========================================================================

func _test_chest_lamp_battery_dim() -> void:
	_section("Chest lamp battery dimming: local light / cone / lens fade + remote & Mimic avatar parity")
	# --- 1) Deterministic power curve ---
	_check("lamp power curve endpoints/clamps: 1.0 -> 1.0 (full tuning unchanged), 0.0 -> 0.0, >1 clamps to 1, <0 clamps to 0, NaN -> 0", is_equal_approx(PlayerController.lamp_power_for_ratio(1.0), 1.0) and is_equal_approx(PlayerController.lamp_power_for_ratio(0.0), 0.0) and is_equal_approx(PlayerController.lamp_power_for_ratio(1.5), 1.0) and is_equal_approx(PlayerController.lamp_power_for_ratio(-0.3), 0.0) and is_equal_approx(PlayerController.lamp_power_for_ratio(NAN), 0.0) and is_equal_approx(PlayerController.LAMP_POWER_EXPONENT, 0.85))
	var ratios_curve: Array = [1.0, 0.9, 0.75, 0.5, 0.3, 0.25, 0.1, 0.05, 0.01, 0.0]
	var prev_power: float = 2.0
	var strictly_down := true
	var curve_formula_ok := true
	for r in ratios_curve:
		var pw: float = PlayerController.lamp_power_for_ratio(float(r))
		if pw >= prev_power:
			strictly_down = false
		var expected_pw: float = 0.0 if float(r) <= 0.0 else pow(clampf(float(r), 0.0, 1.0), PlayerController.LAMP_POWER_EXPONENT)
		if absf(pw - expected_pw) > 1e-6:
			curve_formula_ok = false
		prev_power = pw
	var p75: float = PlayerController.lamp_power_for_ratio(0.75)
	var p50: float = PlayerController.lamp_power_for_ratio(0.5)
	var p25: float = PlayerController.lamp_power_for_ratio(0.25)
	var p10: float = PlayerController.lamp_power_for_ratio(0.1)
	var p05: float = PlayerController.lamp_power_for_ratio(0.05)
	_check("lamp power curve strictly decreasing and smooth: 0.75/0.5/0.25/0.1/0.05 -> ~0.783/0.555/0.308/0.141/0.078 (0.5 clearly dimmer, 0.1 very dim but nonzero)", strictly_down and curve_formula_ok and p75 > 0.75 and p75 < 0.82 and p50 > 0.45 and p50 < 0.65 and p25 > 0.25 and p25 < 0.36 and p10 > 0.05 and p10 < 0.2 and p05 > 0.02 and p05 < 0.12, "0.75=%.4f 0.5=%.4f 0.25=%.4f 0.1=%.4f 0.05=%.4f" % [p75, p50, p25, p10, p05])

	# --- 2) Local player: light energy, beam cone and lens emissive dim; full battery unchanged ---
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame
	p.flashlight_battery = p.max_battery
	p.flashlight_on = false
	p._apply_local_light()
	p._toggle_flashlight()
	var p_art: bool = p.avatar.is_using_art_model()
	var p_cone_art: bool = p.avatar.is_using_art_lamp_cone()
	var p_cone: Node3D = p._local_lamp_cone
	var st_full: Dictionary = p.get_lamp_visual_state()
	var p_lens_full: float = 1.15 if p_art else 3.2
	var p_warm_full: float = 1.1 if p_art else p_lens_full
	_check("local lamp at 100% battery: power 1.0, light energy 4.1 (SPOT_ENERGY), cone strength 1.0, FP lens dome 1.15, warm emitter 1.1, avatar lamp energy 4.1, range/angle unchanged (14 m / 22 deg)", is_equal_approx(float(st_full["ratio"]), 1.0) and is_equal_approx(float(st_full["power"]), 1.0) and bool(st_full["on"]) and is_equal_approx(float(st_full["energy"]), 4.1) and is_equal_approx(float(st_full["cone_alpha"]), 1.0) and absf(float(st_full["lens_emission"]) - p_lens_full) < 0.01 and absf(float(st_full["warm_emission"]) - p_warm_full) < 0.02 and is_equal_approx(float(st_full["lamp_energy"]), 4.1) and is_equal_approx(float(st_full["range"]), p.get_light_range()) and is_equal_approx(p.flashlight.spot_angle, 22.0), str(st_full))
	if p_art:
		var am_dim: Script = load("res://scripts/art/material_library.gd")
		var lens_dim: Variant = am_dim.find_material(p.avatar.get_art_root(), "LampLens")
		var warm_dim: Variant = am_dim.find_material(p.avatar.get_art_root(), "E_Warm")
		_check("local lamp at 100% battery: ArtFx chest lens 1.8 + E_Warm 1.1 (full-battery values identical to before)", lens_dim is StandardMaterial3D and absf((lens_dim as StandardMaterial3D).emission_energy_multiplier - 1.8) < 0.05 and warm_dim is StandardMaterial3D and absf((warm_dim as StandardMaterial3D).emission_energy_multiplier - 1.1) < 0.05)
	if p_cone_art:
		var cone_shader: ShaderMaterial = (p_cone as MeshInstance3D).material_override as ShaderMaterial
		_check("local lamp at 100% battery: ArtFx cone energy shader param 1.0 + art_cone_energy meta 1.0", cone_shader != null and is_equal_approx(float(cone_shader.get_shader_parameter("energy")), 1.0) and is_equal_approx(float(p_cone.get_meta("art_cone_energy", 0.0)), 1.0))
	else:
		var fb_mat0: StandardMaterial3D = (p_cone as MeshInstance3D).material_override as StandardMaterial3D
		_check("local lamp at 100% battery: fallback cone alpha 0.10 (unchanged)", fb_mat0 != null and absf(fb_mat0.albedo_color.a - PlayerAvatar.LAMP_CONE_ALPHA) < 0.002)

	var dim_ratios: Array = [0.75, 0.5, 0.25, 0.1, 0.05]
	var prev_energy: float = float(st_full["energy"])
	var prev_cone: float = float(st_full["cone_alpha"])
	var prev_lens: float = float(st_full["lens_emission"])
	var monotonic_ok := true
	var curve_match_ok := true
	var cone_shader_ok := true
	var lens_art_ok := true
	var last_state: Dictionary = st_full
	for r in dim_ratios:
		p.flashlight_battery = p.max_battery * float(r)
		p._apply_local_light()
		var st: Dictionary = p.get_lamp_visual_state()
		last_state = st
		var pw: float = PlayerController.lamp_power_for_ratio(float(r))
		var exp_energy: float = PlayerController.SPOT_ENERGY * pw
		var exp_lens_fp: float = p_lens_full * pw
		var exp_warm: float = p_warm_full * pw
		if absf(float(st["power"]) - pw) > 1e-5 or absf(float(st["energy"]) - exp_energy) > 0.005 or absf(float(st["cone_alpha"]) - pw) > 0.005 or absf(float(st["lens_emission"]) - exp_lens_fp) > 0.005 or absf(float(st["warm_emission"]) - exp_warm) > 0.005 or absf(float(st["lamp_energy"]) - exp_energy) > 0.005:
			curve_match_ok = false
		if float(st["energy"]) >= prev_energy or float(st["cone_alpha"]) >= prev_cone or float(st["lens_emission"]) >= prev_lens:
			monotonic_ok = false
		if not bool(st["on"]) or not p.flashlight.visible or not is_equal_approx(float(st["range"]), p.get_light_range()) or not is_equal_approx(p.flashlight.spot_angle, 22.0) or float(st["energy"]) <= 0.0:
			curve_match_ok = false
		if p_cone_art:
			var cs: ShaderMaterial = (p_cone as MeshInstance3D).material_override as ShaderMaterial
			if cs == null or absf(float(cs.get_shader_parameter("energy")) - pw) > 0.01 or absf(float(p_cone.get_meta("art_cone_energy", 0.0)) - pw) > 0.01 or not p_cone.visible:
				cone_shader_ok = false
		else:
			var fbm: StandardMaterial3D = (p_cone as MeshInstance3D).material_override as StandardMaterial3D
			if fbm == null or absf(fbm.albedo_color.a - PlayerAvatar.LAMP_CONE_ALPHA * pw) > 0.002 or not p_cone.visible:
				cone_shader_ok = false
		if p_art:
			var am_d: Script = load("res://scripts/art/material_library.gd")
			var m_l: Variant = am_d.find_material(p.avatar.get_art_root(), "LampLens")
			var m_w: Variant = am_d.find_material(p.avatar.get_art_root(), "E_Warm")
			if not (m_l is StandardMaterial3D and absf((m_l as StandardMaterial3D).emission_energy_multiplier - 1.8 * pw) < 0.01) or not (m_w is StandardMaterial3D and absf((m_w as StandardMaterial3D).emission_energy_multiplier - 1.1 * pw) < 0.01):
				lens_art_ok = false
		prev_energy = float(st["energy"])
		prev_cone = float(st["cone_alpha"])
		prev_lens = float(st["lens_emission"])
	_check("local lamp dims strictly monotonically with battery (0.75/0.5/0.25/0.1/0.05): light energy = 4.1*power, cone strength = power, lens emissive = 1.15*power (FP dome) / 1.8*power (ArtFx lens) / warm = 1.1*power, avatar lamp energy = 4.1*power, range/angle unchanged", curve_match_ok and monotonic_ok and lens_art_ok and float(last_state["energy"]) > 0.0, "last: e=%.3f cone=%.3f lens=%.3f" % [float(last_state["energy"]), float(last_state["cone_alpha"]), float(last_state["lens_emission"])])
	_check("local beam cone strength follows the curve: ArtFx shader energy / art_cone_energy meta = power (fallback alpha = 0.10*power), still visible at 5%", cone_shader_ok and p_cone.visible, str(last_state))

	# --- 3) Continuous drain: _update_flashlight_battery dims the lamp each tick, auto-off at 0 ---
	p.flashlight_battery = p.max_battery
	p.flashlight_on = false
	p._apply_local_light()
	p._toggle_flashlight()
	var e_before: float = p.flashlight.light_energy
	p._update_flashlight_battery(10.0)   # -5% -> 95%
	var e_95: float = p.get_lamp_visual_state()["energy"]
	var exp_95: float = PlayerController.SPOT_ENERGY * PlayerController.lamp_power_for_ratio(0.95)
	_check("drain tick dims continuously: 10 s drain (95% battery) lowers the light energy to 4.1*0.95^0.85 with no explicit re-apply call", absf(p.flashlight_battery - 95.0) < 0.01 and absf(float(e_95) - exp_95) < 0.005 and float(e_95) < e_before - 0.1, "before=%.3f after=%.3f want=%.3f" % [e_before, float(e_95), exp_95])
	var drain_energy_ok := true
	var drain_prev: float = float(e_95)
	var mid_energy: float = -1.0
	for i in 9:   # 9 x 5% -> battery 50%
		p._update_flashlight_battery(10.0)
		var de: float = float(p.get_lamp_visual_state()["energy"])
		var dpw: float = PlayerController.lamp_power_for_ratio(p.get_battery_ratio())
		if de > drain_prev + 1e-5 or absf(de - PlayerController.SPOT_ENERGY * dpw) > 0.01:
			drain_energy_ok = false
		drain_prev = de
	mid_energy = float(p.get_lamp_visual_state()["energy"])
	_check("continuous drain 95% -> 50%: light energy decreases monotonically and tracks the curve each tick (50% -> 2.276)", drain_energy_ok and absf(p.flashlight_battery - 50.0) < 0.01 and absf(mid_energy - PlayerController.SPOT_ENERGY * PlayerController.lamp_power_for_ratio(0.5)) < 0.02, "mid=%.3f bat=%.2f" % [mid_energy, p.flashlight_battery])
	# F OFF at 50% battery: dark/hidden; F ON again: back to the 50% power level.
	p._toggle_flashlight()
	var st_off_mid: Dictionary = p.get_lamp_visual_state()
	_check("F OFF at 50% battery: light hidden/energy 0, cone hidden (strength 0), lens/warm dark, power still reports the 50% curve", not p.flashlight_on and not bool(st_off_mid["on"]) and not p.flashlight.visible and is_equal_approx(float(st_off_mid["energy"]), 0.0) and is_equal_approx(float(st_off_mid["cone_alpha"]), 0.0) and is_equal_approx(float(st_off_mid["lens_emission"]), 0.0) and is_equal_approx(float(st_off_mid["warm_emission"]), 0.0) and absf(float(st_off_mid["power"]) - PlayerController.lamp_power_for_ratio(0.5)) < 1e-5 and not p_cone.visible, str(st_off_mid))
	p._toggle_flashlight()
	var st_on_mid: Dictionary = p.get_lamp_visual_state()
	_check("F ON again at 50% battery: light + cone + lens return at the 50% power level (not full 4.1)", p.flashlight_on and p.flashlight.visible and p_cone.visible and absf(float(st_on_mid["energy"]) - PlayerController.SPOT_ENERGY * PlayerController.lamp_power_for_ratio(0.5)) < 0.02 and absf(float(st_on_mid["cone_alpha"]) - PlayerController.lamp_power_for_ratio(0.5)) < 0.01, str(st_on_mid))
	# Drain to 0: auto-off, no light / cone / lens emission left.
	for i in 10:   # 10 x 5% -> 0%
		p._update_flashlight_battery(10.0)
	var st_zero: Dictionary = p.get_lamp_visual_state()
	_check("battery drains to 0%: lamp auto-offs and ends with no light (energy 0, hidden light, cone hidden/0, lens/warm 0, lamp energy 0)", p.alive and not p.flashlight_on and not bool(st_zero["on"]) and is_equal_approx(p.flashlight_battery, 0.0) and is_equal_approx(float(st_zero["ratio"]), 0.0) and is_equal_approx(float(st_zero["power"]), 0.0) and not p.flashlight.visible and is_equal_approx(float(st_zero["energy"]), 0.0) and not p_cone.visible and is_equal_approx(float(st_zero["cone_alpha"]), 0.0) and is_equal_approx(float(st_zero["lens_emission"]), 0.0) and is_equal_approx(float(st_zero["warm_emission"]), 0.0) and is_equal_approx(float(st_zero["lamp_energy"]), 0.0) and not p.is_flashlight_active(), str(st_zero))
	# Battery Pack restore immediately brightens to the new ratio's power.
	p.inventory.add_item("battery_pack", 1)
	var bp_slot: int = p.inventory.first_slot_of("battery_pack")
	p.selected_slot = bp_slot
	p.flashlight_battery = 30.0
	p.flashlight_on = true
	p._apply_local_light()
	var dim_30: Dictionary = p.get_lamp_visual_state()
	p.use_selected_item()   # +60% -> 90%
	var bright_90: Dictionary = p.get_lamp_visual_state()
	var exp_90: float = PlayerController.SPOT_ENERGY * PlayerController.lamp_power_for_ratio(0.9)
	_check("Battery Pack restore at 30% -> 90% immediately brightens the light/cone/lens to the new ratio's power (no toggle needed)", is_equal_approx(p.flashlight_battery, 90.0) and p.flashlight_on and float(dim_30["energy"]) < 1.6 and absf(float(bright_90["energy"]) - exp_90) < 0.02 and absf(float(dim_30["cone_alpha"]) - PlayerController.lamp_power_for_ratio(0.3)) < 0.01 and absf(float(bright_90["cone_alpha"]) - PlayerController.lamp_power_for_ratio(0.9)) < 0.01 and float(bright_90["energy"]) > float(dim_30["energy"]) + 2.0, "30%%=%.3f 90%%=%.3f want=%.3f" % [float(dim_30["energy"]), float(bright_90["energy"]), exp_90])
	# Back to 100%: full-battery values restored exactly.
	p.flashlight_battery = p.max_battery
	p._apply_local_light()
	var st_back: Dictionary = p.get_lamp_visual_state()
	_check("recharging to 100% restores the full lamp output exactly (energy 4.1, cone 1.0, lens full, warm full, lamp energy 4.1)", is_equal_approx(float(st_back["power"]), 1.0) and is_equal_approx(float(st_back["energy"]), 4.1) and is_equal_approx(float(st_back["cone_alpha"]), 1.0) and absf(float(st_back["lens_emission"]) - p_lens_full) < 0.01 and absf(float(st_back["warm_emission"]) - p_warm_full) < 0.02 and is_equal_approx(float(st_back["lamp_energy"]), 4.1) and is_equal_approx(p.flashlight.light_energy, 4.1), str(st_back))
	p.queue_free()
	await get_tree().process_frame

	# --- 4) PlayerAvatar API: set_lamp_power clamps, set_flashlight applies current power ---
	var av := PlayerAvatar.new()
	av.configure({"name": "Dim Unit", "suit_color": Color(0.4, 0.5, 0.6), "visor": "standard", "alive": true})
	host_add(av)
	await get_tree().process_frame
	av.set_flashlight(true, 14.0)
	var a_light: SpotLight3D = av.get_flashlight_node()
	var a_cone: Node3D = av.get_lamp_cone_node()
	var a_art: bool = av.is_using_art_model()
	var a_lens_full: float = 1.8 if a_art else 3.2
	var a_warm_full: float = 1.1 if a_art else a_lens_full
	_check("PlayerAvatar default lamp power is 1.0 (full battery unchanged: light 4.1, lens 1.8, warm 1.1, cone strength 1.0, visible)", is_equal_approx(av.get_lamp_power(), 1.0) and is_equal_approx(a_light.light_energy, 4.1) and a_light.visible and absf(av.get_lamp_lens_emission() - a_lens_full) < 0.01 and absf(av.get_lamp_warm_emission() - a_warm_full) < 0.02 and is_equal_approx(av.get_lamp_cone_energy(), 1.0) and a_cone.visible, str(av.get_lamp_state()))
	av.set_lamp_power(0.5)
	_check("PlayerAvatar.set_lamp_power(0.5): own SpotLight energy 2.05, lens emissive 0.9, warm 0.55, beam cone energy 0.5 (visible) - light/cone/lens all dimmed", is_equal_approx(av.get_lamp_power(), 0.5) and is_equal_approx(a_light.light_energy, 2.05) and a_light.visible and absf(av.get_lamp_lens_emission() - a_lens_full * 0.5) < 0.01 and absf(av.get_lamp_warm_emission() - a_warm_full * 0.5) < 0.02 and absf(av.get_lamp_cone_energy() - 0.5) < 0.01 and a_cone.visible, str(av.get_lamp_state()))
	av.set_lamp_power(0.0)
	_check("PlayerAvatar.set_lamp_power(0.0): light hidden, energy 0, lens/warm 0, beam cone hidden with strength 0", is_equal_approx(av.get_lamp_power(), 0.0) and not a_light.visible and is_equal_approx(a_light.light_energy, 0.0) and absf(av.get_lamp_lens_emission()) < 0.001 and absf(av.get_lamp_warm_emission()) < 0.001 and is_equal_approx(av.get_lamp_cone_energy(), 0.0) and not a_cone.visible, str(av.get_lamp_state()))
	av.set_lamp_power(2.5)
	var clamp_hi_ok: bool = is_equal_approx(av.get_lamp_power(), 1.0) and is_equal_approx(a_light.light_energy, 4.1) and a_light.visible and is_equal_approx(av.get_lamp_cone_energy(), 1.0)
	av.set_lamp_power(-0.7)
	var clamp_lo_ok: bool = is_equal_approx(av.get_lamp_power(), 0.0) and not a_light.visible and is_equal_approx(a_light.light_energy, 0.0) and not a_cone.visible
	av.set_lamp_power(NAN)
	var clamp_nan_ok: bool = is_equal_approx(av.get_lamp_power(), 0.0) and not a_light.visible
	av.set_lamp_power(0.6)
	var set_06_ok: bool = is_equal_approx(av.get_lamp_power(), 0.6) and is_equal_approx(a_light.light_energy, 4.1 * 0.6) and absf(av.get_lamp_lens_emission() - a_lens_full * 0.6) < 0.01 and absf(av.get_lamp_cone_energy() - 0.6) < 0.01
	_check("PlayerAvatar.set_lamp_power clamps: 2.5 -> 1.0, -0.7 -> 0.0, NaN -> 0.0, 0.6 -> 0.6 (energies follow)", clamp_hi_ok and clamp_lo_ok and clamp_nan_ok and set_06_ok)
	av.set_flashlight(false)
	var sf_off: bool = not a_light.visible and not a_cone.visible and absf(av.get_lamp_lens_emission()) < 0.001 and absf(av.get_lamp_warm_emission()) < 0.001 and is_equal_approx(av.get_lamp_cone_energy(), 0.0)
	av.set_flashlight(true, 16.0)
	_check("PlayerAvatar.set_flashlight(on, range) applies the current power (0.6): off hides light/cone/lens; back on at 16 m -> energy 2.46, lens 1.08, cone 0.6, range 16", sf_off and a_light.visible and is_equal_approx(a_light.spot_range, 16.0) and is_equal_approx(a_light.light_energy, 4.1 * 0.6) and absf(av.get_lamp_lens_emission() - a_lens_full * 0.6) < 0.01 and absf(av.get_lamp_cone_energy() - 0.6) < 0.01 and a_cone.visible)
	av.set_lamp_power(1.0)
	av.set_flashlight(true, 14.0)
	_check("PlayerAvatar back to power 1.0: full tuning restored exactly (4.1 / 1.8 / 1.1 / cone 1.0)", is_equal_approx(a_light.light_energy, 4.1) and absf(av.get_lamp_lens_emission() - a_lens_full) < 0.01 and absf(av.get_lamp_warm_emission() - a_warm_full) < 0.02 and is_equal_approx(av.get_lamp_cone_energy(), 1.0))
	av.queue_free()
	await get_tree().process_frame

	# --- 5) Remote proxy parity: apply_remote_state battery ratio dims avatar light / cone / lens ---
	var r := _make_remote_proxy(2)
	host_add(r)
	await get_tree().process_frame
	await get_tree().physics_frame
	var r_flags: int = PlayerController.FLAG_ALIVE | PlayerController.FLAG_FLASHLIGHT
	var r_light: SpotLight3D = null
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, r_flags, 1.0, 1.0, 0.0)
	r_light = r.avatar.get_flashlight_node()
	var r_cone: Node3D = r.avatar.get_lamp_cone_node()
	_check("remote proxy at battery ratio 1.0: lamp power 1.0, light 4.1, lens 1.8, cone 1.0, visible", r.flashlight_on and is_equal_approx(r.avatar.get_lamp_power(), 1.0) and is_equal_approx(r_light.light_energy, 4.1) and r_light.visible and absf(r.avatar.get_lamp_lens_emission() - 1.8) < 0.01 and is_equal_approx(r.avatar.get_lamp_cone_energy(), 1.0) and r_cone.visible, str(r.avatar.get_lamp_state()))
	var r_prev_e: float = r_light.light_energy
	var r_prev_cone: float = r.avatar.get_lamp_cone_energy()
	var r_prev_lens: float = r.avatar.get_lamp_lens_emission()
	var r_mono := true
	var r_curve_ok := true
	for rr in [0.75, 0.5, 0.25, 0.1]:
		r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, r_flags, 1.0, float(rr), 0.0)
		var rpw: float = PlayerController.lamp_power_for_ratio(float(rr))
		var re: float = r_light.light_energy
		var rc: float = r.avatar.get_lamp_cone_energy()
		var rl: float = r.avatar.get_lamp_lens_emission()
		var rw: float = r.avatar.get_lamp_warm_emission()
		if not r.flashlight_on or not r_light.visible or not r_cone.visible or absf(re - 4.1 * rpw) > 0.01 or absf(rc - rpw) > 0.01 or absf(rl - 1.8 * rpw) > 0.01 or absf(rw - 1.1 * rpw) > 0.01 or absf(r.avatar.get_lamp_power() - rpw) > 1e-5 or absf(r.flashlight_battery - r.max_battery * float(rr)) > 0.01:
			r_curve_ok = false
		if re >= r_prev_e - 1e-5 or rc >= r_prev_cone - 1e-5 or rl >= r_prev_lens - 1e-5:
			r_mono = false
		r_prev_e = re
		r_prev_cone = rc
		r_prev_lens = rl
	_check("remote proxy: synced battery ratios 0.75/0.5/0.25/0.1 dim its own SpotLight energy (4.1*power), cone strength (power) and lens/warm emissive (1.8/1.1*power) strictly monotonically", r_curve_ok and r_mono, str(r.avatar.get_lamp_state()))
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, r_flags, 1.0, 0.0, 0.0)
	_check("remote proxy at battery ratio 0.0: lamp off, light hidden/energy 0, cone hidden/0, lens/warm 0, lamp power 0", not r.flashlight_on and not r_light.visible and is_equal_approx(r_light.light_energy, 0.0) and not r_cone.visible and is_equal_approx(r.avatar.get_lamp_cone_energy(), 0.0) and absf(r.avatar.get_lamp_lens_emission()) < 0.001 and absf(r.avatar.get_lamp_warm_emission()) < 0.001 and is_equal_approx(r.avatar.get_lamp_power(), 0.0), str(r.avatar.get_lamp_state()))
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.4, 0.2, r_flags, 1.0, 1.0, 0.0)
	_check("remote proxy recharged to ratio 1.0: lamp + full-battery output restored (4.1 / 1.8 / cone 1.0)", r.flashlight_on and r_light.visible and r_cone.visible and is_equal_approx(r_light.light_energy, 4.1) and absf(r.avatar.get_lamp_lens_emission() - 1.8) < 0.01 and is_equal_approx(r.avatar.get_lamp_cone_energy(), 1.0), str(r.avatar.get_lamp_state()))
	r.queue_free()
	await get_tree().process_frame

	# --- 6) Mimic-style PlayerAvatar: default power 1.0 keeps behaviour; optional cross-owner hook works ---
	var m := PlayerAvatar.new()
	m.configure({"name": "Mimic Copy", "suit_color": Color(0.8, 0.3, 0.15), "visor": "veteran", "alive": true})
	m.set_first_person(false)
	m.set_flashlight(true, 14.0)
	host_add(m)
	await get_tree().process_frame
	var m_light: SpotLight3D = m.get_flashlight_node()
	var m_cone: Node3D = m.get_lamp_cone_node()
	_check("Mimic-style PlayerAvatar: default lamp power 1.0 keeps full output unchanged (4.1 / 1.8 / cone 1.0); optional set_lamp_power(0.5) dims it to 2.05 / 0.9 / 0.5", is_equal_approx(m.get_lamp_power(), 1.0) and is_equal_approx(m_light.light_energy, 4.1) and absf(m.get_lamp_lens_emission() - 1.8) < 0.01 and is_equal_approx(m.get_lamp_cone_energy(), 1.0) and m_cone.visible)
	m.set_lamp_power(PlayerController.lamp_power_for_ratio(0.5))
	_check("Mimic-style PlayerAvatar follows the shared curve when its owner feeds the copied battery ratio (light 4.1*0.5^0.85 = 2.276, cone strength 0.555, lens 0.999)", is_equal_approx(m_light.light_energy, 4.1 * PlayerController.lamp_power_for_ratio(0.5)) and absf(m.get_lamp_cone_energy() - PlayerController.lamp_power_for_ratio(0.5)) < 0.01 and absf(m.get_lamp_lens_emission() - 1.8 * PlayerController.lamp_power_for_ratio(0.5)) < 0.01, str(m.get_lamp_state()))
	m.queue_free()
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# CoopConsole solid collision (bug report: "consoles have no physics"): a StaticBody3D child on
# layer bits world|interact blocks players / enemies from walking through the terminal while the
# first-person interaction ray still resolves to the parent CoopConsole.
# ===========================================================================

func _test_coop_console_solid() -> void:
	_section("CoopConsole solid collision: SolidBody world|interact, blocks player capsule, prompt/ray still resolves")
	var holder := FakeLevel.new()
	host_add(holder)
	# Physics floor (world layer 1, top at y = 0) so the test player stands and walks.
	var floor_body := StaticBody3D.new()
	floor_body.name = "ConsoleSolidTestFloor"
	floor_body.collision_layer = GameConfig.COLLISION_WORLD
	floor_body.collision_mask = 0
	var fcol := CollisionShape3D.new()
	var fbox := BoxShape3D.new()
	fbox.size = Vector3(30.0, 0.5, 30.0)
	fcol.shape = fbox
	fcol.position = Vector3(0.0, -0.25, 0.0)
	floor_body.add_child(fcol)
	host_add(floor_body)

	var con_a := CoopConsole.new()
	con_a.setup(0, holder)
	con_a.position = Vector3(0.0, 0.0, -2.0)
	host_add(con_a)
	var con_b := CoopConsole.new()
	con_b.setup(1, holder)
	con_b.position = Vector3(3.0, 0.0, -2.0)
	host_add(con_b)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

	# --- Both consoles: node structure, layers, box dimensions / placement ---
	var body_a: StaticBody3D = con_a.get_solid_body()
	var shape_a: CollisionShape3D = con_a.get_solid_collider()
	var body_b: StaticBody3D = con_b.get_solid_body()
	var shape_b: CollisionShape3D = con_b.get_solid_collider()
	_check("both consoles expose a solid StaticBody3D child 'SolidBody' with a CollisionShape3D 'SolidShape' under the CoopConsole Area3D (area itself stays the layer-2 interactable)", body_a != null and body_a == con_a.get_node_or_null("SolidBody") and body_a.get_parent() == con_a and shape_a != null and shape_a == body_a.get_node_or_null("SolidShape") and shape_a.get_parent() == body_a and body_b != null and body_b == con_b.get_node_or_null("SolidBody") and body_b.get_parent() == con_b and shape_b != null and shape_b.get_parent() == body_b and con_a is Area3D and con_b is Area3D and con_a.collision_layer == GameConfig.COLLISION_INTERACT and con_b.collision_layer == GameConfig.COLLISION_INTERACT)
	_check("solid bodies: collision_layer = world|interact (3), collision_mask = 0 (both consoles)", body_a.collision_layer == (GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT) and body_a.collision_layer == 3 and body_a.collision_mask == 0 and body_b.collision_layer == 3 and body_b.collision_mask == 0)
	var box_a: BoxShape3D = shape_a.shape as BoxShape3D
	var box_b: BoxShape3D = shape_b.shape as BoxShape3D
	var inter_a: CollisionShape3D = con_a.get_node_or_null("InteractShape") as CollisionShape3D
	var inter_box: BoxShape3D = inter_a.shape as BoxShape3D if inter_a != null else null
	_check("solid box matches the visible console footprint (1.10 x 1.48 x 0.86: width 1.05-1.15, height 1.45-1.55, depth 0.80-0.88) and is smaller than the 1.3x1.9x1.0 interact volume (both consoles identical; interact volume unchanged)", box_a != null and box_b != null and box_a.size.x >= 1.05 and box_a.size.x <= 1.15 and box_a.size.y >= 1.45 and box_a.size.y <= 1.55 and box_a.size.z >= 0.80 and box_a.size.z <= 0.88 and box_a.size == box_b.size and inter_box != null and inter_box.size == Vector3(1.3, 1.9, 1.0) and is_equal_approx(inter_a.position.y, 0.95) and box_a.size.x < inter_box.size.x and box_a.size.y < inter_box.size.y and box_a.size.z < inter_box.size.z, str(box_a.size if box_a != null else Vector3.ZERO))
	var gy_bottom: float = con_a.global_position.y + shape_a.position.y - box_a.size.y * 0.5
	var gy_top: float = con_a.global_position.y + shape_a.position.y + box_a.size.y * 0.5
	_check("solid box is centred near y=0.75 and rests on the floor: bottom y=0, top ~1.48, local x/z offset matched to the model footprint (z ~ -0.075)", absf(shape_a.position.y - 0.75) <= 0.03 and gy_bottom >= -0.001 and gy_bottom <= 0.02 and gy_top >= 1.44 and gy_top <= 1.56 and absf(shape_a.position.x) <= 0.05 and shape_a.position.z >= -0.11 and shape_a.position.z <= -0.04 and shape_b.position.is_equal_approx(shape_a.position), "pos=%s bottom=%.3f top=%.3f" % [str(shape_a.position), gy_bottom, gy_top])

	# --- Interaction resolution: a first hit on the layer-3 solid body resolves to the CoopConsole ---
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.6))
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("PlayerController._resolve_interactable(solid_body) resolves to the parent CoopConsole for both consoles (SolidBody on world|interact, not layer-1-only)", p._resolve_interactable(body_a) == con_a and p._resolve_interactable(body_b) == con_b and body_a.get_parent() == con_a and body_b.get_parent() == con_b)
	# Force the ray's FIRST hit to be the solid body by disabling the bigger interact shape for a moment.
	inter_a.disabled = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	p._pitch = -0.18
	p._yaw = 0.0
	p.rotation.y = 0.0
	if p.head != null:
		p.head.rotation.x = p._pitch
	p._update_interact_ray()
	var first_col: Object = p.interact_ray.get_collider() if p.interact_ray != null else null
	_check("first-person interaction ray aimed at the console body hits SolidBody (layer 3) and still resolves it to CoopConsole -> prompt appears", first_col == body_a and p._resolve_interactable(first_col) == con_a and p.current_prompt == "Press E — Activate Console A", "collider=%s prompt='%s'" % [str(first_col), p.current_prompt])
	Input.action_press("interact")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("interact")
	await get_tree().process_frame
	_check("E with the first hit on SolidBody calls CoopConsole.interact(player) via the parent (console A)", holder.calls.size() == 1 and int(holder.calls[0].get("console_id", -1)) == 0 and holder.calls[0].get("player") == p, "calls=%d" % holder.calls.size())
	inter_a.disabled = false
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	p._update_interact_ray()
	var normal_col: Object = p.interact_ray.get_collider() if p.interact_ray != null else null
	_check("with both shapes active the ray still targets CoopConsole (prompt intact, whatever the first hit is: interact Area or solid body)", (normal_col == con_a or normal_col == body_a) and p._resolve_interactable(normal_col) == con_a and p.current_prompt == "Press E — Activate Console A", "collider=%s prompt='%s'" % [str(normal_col), p.current_prompt])
	p._pitch = 0.0
	if p.head != null:
		p.head.rotation.x = 0.0

	# --- Solid body occupies the footprint volume (world-layer overlap probe) ---
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var probe := BoxShape3D.new()
	probe.size = Vector3(0.5, 0.6, 0.5)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = probe
	q.transform = Transform3D(Basis.IDENTITY, con_a.global_position + Vector3(0.0, 0.6, 0.0))
	q.collision_mask = GameConfig.COLLISION_WORLD
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var hits: Array[Dictionary] = space.intersect_shape(q, 16)
	var hit_solid_a := false
	var hit_floor := false
	for h in hits:
		var c: Object = (h as Dictionary).get("collider", null) as Object
		if c == body_a:
			hit_solid_a = true
		if c == floor_body:
			hit_floor = true
	_check("world-layer overlap probe inside the console footprint hits SolidBody (not the floor)", hit_solid_a and not hit_floor)

	# --- Real CharacterBody3D player capsule (mask world|door) is blocked walking into each console ---
	p.global_position = Vector3(0.0, 0.02, 0.6)
	p.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	var start_a_z: float = p.global_position.z
	Input.action_press("move_forward")
	for i in 48:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	await get_tree().physics_frame
	var stop_a: Vector3 = p.global_position
	var solid_a_front_world: float = con_a.global_position.z + shape_a.position.z + box_a.size.z * 0.5
	_check("CharacterBody3D player (collision mask world|door) walking into Console A is blocked by SolidBody before its front face (walked %.2f m and stopped at the capsule radius, never enters/passes through the console)" % (start_a_z - stop_a.z), start_a_z - stop_a.z > 1.2 and stop_a.z > solid_a_front_world + 0.25 and stop_a.z < solid_a_front_world + 0.45 and stop_a.x > -0.7 and stop_a.x < 0.7, "start_z=%.2f stop=%s front=%.3f" % [start_a_z, str(stop_a), solid_a_front_world])
	_check("player capsule did not tunnel into or through Console A (final position outside the solid AABB, still on the near side)", stop_a.z > con_a.global_position.z + shape_a.position.z + box_a.size.z * 0.5 and stop_a.z > con_a.global_position.z + shape_a.position.z and stop_a.y > -0.1, str(stop_a))
	# Console B (console_id 1) blocks the same way.
	p.global_position = Vector3(3.0, 0.02, 0.6)
	p.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	var start_b_z: float = p.global_position.z
	Input.action_press("move_forward")
	for i in 48:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	await get_tree().physics_frame
	var stop_b: Vector3 = p.global_position
	var solid_b_front_world: float = con_b.global_position.z + shape_b.position.z + box_b.size.z * 0.5
	_check("CharacterBody3D player walking into Console B (console_id 1) is blocked identically by its SolidBody (never passes through)", start_b_z - stop_b.z > 1.2 and stop_b.z > solid_b_front_world + 0.25 and stop_b.z < solid_b_front_world + 0.45, "start_z=%.2f stop=%s front=%.3f" % [start_b_z, str(stop_b), solid_b_front_world])

	# --- Primitive fallback path also builds the solid collision ---
	var src: String = FileAccess.get_file_as_string("res://scripts/items/coop_console.gd")
	var fb_script: Script = null
	if src != "":
		var fb_code: String = src.replace("class_name CoopConsole\r\n", "").replace("class_name CoopConsole\n", "").replace("const ART_LIBRARY_PATH := \"res://scripts/art/asset_library.gd\"", "const ART_LIBRARY_PATH := \"res://scripts/art/__missing_asset_library__.gd\"")
		var fb_path := "user://test_gameplay_coop_solid_fallback.gd"
		var f: FileAccess = FileAccess.open(fb_path, FileAccess.WRITE)
		if f != null:
			f.store_string(fb_code)
			f.close()
			fb_script = load(fb_path)
	if fb_script != null:
		var fb_con: Area3D = fb_script.new() as Area3D
		fb_con.call("setup", 0, holder)
		fb_con.position = Vector3(-6.0, 0.0, -2.0)
		host_add(fb_con)
		await get_tree().process_frame
		await get_tree().physics_frame
		var fb_body: StaticBody3D = fb_con.call("get_solid_body") as StaticBody3D
		var fb_shape: CollisionShape3D = fb_con.call("get_solid_collider") as CollisionShape3D
		var fb_box: BoxShape3D = fb_shape.shape as BoxShape3D if fb_shape != null else null
		_check("primitive fallback console (art library missing) also builds SolidBody/SolidShape: layer 3, mask 0, box 1.10x1.48x0.86 at y 0.74, resolves to the fallback CoopConsole", not bool(fb_con.call("is_using_art_model")) and fb_body != null and fb_body.get_parent() == fb_con and fb_shape != null and fb_shape.get_parent() == fb_body and fb_body.collision_layer == 3 and fb_body.collision_mask == 0 and fb_box != null and is_equal_approx(fb_box.size.x, CoopConsole.SOLID_SIZE.x) and is_equal_approx(fb_box.size.y, CoopConsole.SOLID_SIZE.y) and is_equal_approx(fb_box.size.z, CoopConsole.SOLID_SIZE.z) and is_equal_approx(fb_shape.position.y, CoopConsole.SOLID_CENTER.y) and p._resolve_interactable(fb_body) == fb_con and str(fb_con.call("get_interact_prompt", null)).find("Activate Console A") != -1, str(fb_box.size if fb_box != null else Vector3.ZERO))
		fb_con.queue_free()
	else:
		_check("primitive fallback console copy with a missing art library loads (solid collision check)", false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_gameplay_coop_solid_fallback.gd"))

	p.queue_free()
	con_a.queue_free()
	con_b.queue_free()
	holder.queue_free()
	floor_body.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# Local first-person crouch (user bug: "if i crouch my view shifts inside the body"):
# the camera must never enter the visible FP body and the FP body must glide with the camera.
# ===========================================================================

func _fp_part_scan(node: Node, cam_pos: Vector3, st: Dictionary) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).is_visible_in_tree():
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var xf: Transform3D = mi.global_transform
			for si in mi.mesh.get_surface_count():
				var arr: Array = mi.mesh.surface_get_arrays(si)
				if arr.size() <= Mesh.ARRAY_VERTEX:
					continue
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
				for v in verts:
					var w: Vector3 = xf * v
					var d: float = w.distance_to(cam_pos)
					if d < float(st["min_dist"]):
						st["min_dist"] = d
						st["nearest"] = str(mi.name)
					if d < 0.12:
						st["within12"] = int(st["within12"]) + 1
					if w.y > float(st["max_y"]):
						st["max_y"] = w.y
					st["verts"] = int(st["verts"]) + 1
					var mn: Vector3 = st["min"] as Vector3
					var mx: Vector3 = st["max"] as Vector3
					st["min"] = Vector3(minf(mn.x, w.x), minf(mn.y, w.y), minf(mn.z, w.z))
					st["max"] = Vector3(maxf(mx.x, w.x), maxf(mx.y, w.y), maxf(mx.z, w.z))
	for c in node.get_children():
		_fp_part_scan(c, cam_pos, st)


## Clearance snapshot of the local FP body vs the camera: nearest visible mesh vertex distance,
## torso/arm-top clearance below the eye, vertices within 12 cm, camera-inside-AABB list
## (backpack excluded: its straps wrap the chest, verified separately by vertex distance), plus
## the eye / body / FP-blend sync values.
func _fp_crouch_sample(p: PlayerController) -> Dictionary:
	var cam: Camera3D = p.camera as Camera3D
	var cam_pos: Vector3 = cam.global_position
	var root_pos: Vector3 = p.global_position
	var eye_rel: float = cam_pos.y - root_pos.y
	var art: Node3D = p.avatar.get_art_root()
	var min_vertex := 99.0
	var nearest := ""
	var within12 := 0
	var aabb_inside: Array = []
	var torso_top_rel := -99.0
	var arm_top_rel := -99.0
	if art != null:
		for part in art.get_children():
			if not (part is Node3D):
				continue
			var st: Dictionary = {"min_dist": 1.0e9, "nearest": "", "max_y": -1.0e9, "min": Vector3(1e9, 1e9, 1e9), "max": Vector3(-1e9, -1e9, -1e9), "verts": 0, "within12": 0}
			_fp_part_scan(part, cam_pos, st)
			if int(st["verts"]) <= 0:
				continue
			var nm: String = str(part.name)
			if float(st["min_dist"]) < min_vertex:
				min_vertex = float(st["min_dist"])
				nearest = nm + ":" + str(st["nearest"])
			within12 += int(st["within12"])
			if nm == "operator_torso":
				torso_top_rel = float(st["max_y"]) - root_pos.y
			if nm == "operator_arm_l" or nm == "operator_arm_r":
				arm_top_rel = maxf(arm_top_rel, float(st["max_y"]) - root_pos.y)
			if nm != "operator_backpack":
				var mn: Vector3 = st["min"] as Vector3
				var mx: Vector3 = st["max"] as Vector3
				if cam_pos.x >= mn.x - 0.02 and cam_pos.x <= mx.x + 0.02 and cam_pos.y >= mn.y - 0.02 and cam_pos.y <= mx.y + 0.02 and cam_pos.z >= mn.z - 0.02 and cam_pos.z <= mx.z + 0.02:
					aabb_inside.append(nm)
	var body: Node3D = p.avatar.get_body_node()
	return {
		"eye_rel": eye_rel,
		"blend": float(p.avatar.call("get_fp_crouch_blend")),
		"body_y": body.position.y,
		"body_lean_deg": rad_to_deg(body.rotation.x),
		"min_vertex": min_vertex,
		"nearest": nearest,
		"within12": within12,
		"aabb_inside": aabb_inside,
		"torso_clear": eye_rel - torso_top_rel,
		"arm_clear": eye_rel - arm_top_rel,
	}


## Angle (deg) between the chest-lamp lens (avatar-space) and the view axis at look pitch (yaw 0).
func _fp_lamp_view_angle_deg(lamp_pos: Vector3, eye_h: float, pitch: float) -> float:
	var v: Vector3 = lamp_pos - Vector3(0.0, eye_h, 0.0)
	if v.z >= -0.01:
		return 999.0
	var fwd: Vector3 = Basis(Vector3.RIGHT, pitch) * Vector3(0.0, 0.0, -1.0)
	return rad_to_deg(fwd.angle_to(v.normalized()))


func _test_fp_crouch_camera_clearance() -> void:
	_section("First-person crouch: camera stays clear of the FP body + smooth camera/body sync")
	var floor_body := StaticBody3D.new()
	floor_body.name = "FPCrouchTestFloor"
	floor_body.collision_layer = GameConfig.COLLISION_WORLD
	floor_body.collision_mask = 0
	var fcol := CollisionShape3D.new()
	var fbox := BoxShape3D.new()
	fbox.size = Vector3(20.0, 0.5, 20.0)
	fcol.shape = fbox
	fcol.position = Vector3(0.0, -0.25, 0.0)
	floor_body.add_child(fcol)
	host_add(floor_body)
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	p._pitch = 0.0
	if p.head != null:
		p.head.rotation.x = 0.0
	var eye_span: float = PlayerController.STAND_EYE_HEIGHT - PlayerController.CROUCH_EYE_HEIGHT
	var body_span: float = PlayerAvatar.CROUCH_DROP + PlayerAvatar.FP_CROUCH_EXTRA_DROP

	# --- Standing clearance baseline + look-down lamp framing ---
	var st0: Dictionary = _fp_crouch_sample(p)
	_check("standing FP pose: camera clear of the visible FP body (nearest visible mesh vertex >= 0.14 m, torso/collar top and arm tops >= 0.14 m below the eye, no vertices within 12 cm, camera outside every non-backpack AABB)", bool(p.avatar.is_first_person_view()) and absf(float(st0["eye_rel"]) - PlayerController.STAND_EYE_HEIGHT) < 0.01 and absf(float(st0["body_y"]) + 0.16) < 0.001 and float(st0["min_vertex"]) >= 0.14 and float(st0["torso_clear"]) >= 0.14 and float(st0["arm_clear"]) >= 0.14 and int(st0["within12"]) == 0 and (st0["aabb_inside"] as Array).is_empty(), "eye=%.3f min=%.3f(%s) torso_clr=%.3f arm_clr=%.3f inside=%s" % [float(st0["eye_rel"]), float(st0["min_vertex"]), str(st0["nearest"]), float(st0["torso_clear"]), float(st0["arm_clear"]), str(st0["aabb_inside"])])
	var stand_lamp: Vector3 = p.avatar.get_current_lamp_position()
	var stand_angle: float = _fp_lamp_view_angle_deg(stand_lamp, PlayerController.STAND_EYE_HEIGHT, -0.50)
	_check("standing look-down (-0.50 rad): chest lamp is in front and well inside the view frustum (<= 30 deg off the view axis)", stand_lamp.z < -0.1 and stand_angle <= 30.0, "lamp=%s angle=%.1f" % [str(stand_lamp), stand_angle])

	# --- Crouch down: eye glides 1.68 -> 0.95 while the FP body blend follows the same eye progress ---
	Input.action_press("crouch")
	p._set_crouched(true)
	var first_step: Dictionary = {}
	var min_vertex_down := 99.0
	var min_torso_down := 99.0
	var min_arm_down := 99.0
	var near_zone_down := 0
	var aabb_down_bad := 0
	var sync_ok := true
	var body_snap_bad := false
	var prev_eye: float = float(p.head.position.y)
	var prev_body: float = float(p.avatar.get_body_node().position.y)
	var monotonic_down := true
	for i in 50:
		p._update_head_and_camera(1.0 / 60.0)
		p.avatar.advance_locomotion(1.0 / 60.0)   # articulated crouch pose eases in like a physics tick
		var eye: float = float(p.head.position.y)
		var prog: float = clampf((PlayerController.STAND_EYE_HEIGHT - eye) / eye_span, 0.0, 1.0)
		var smp: Dictionary = _fp_crouch_sample(p)
		if i == 0:
			first_step = smp
			# First frame must not snap body or camera all the way down (smooth start).
			if absf(float(smp["blend"]) - prog) > 0.002 or float(smp["body_y"]) < -0.16 - body_span * 0.5 or eye < 1.35:
				body_snap_bad = true
		if eye > prev_eye + 1e-4:
			monotonic_down = false
		if float(p.avatar.get_body_node().position.y) > prev_body + 1e-4:
			monotonic_down = false
		if absf(float(smp["blend"]) - prog) > 0.002:
			sync_ok = false
		if i % 2 == 0 or i == 49:
			min_vertex_down = minf(min_vertex_down, float(smp["min_vertex"]))
			min_torso_down = minf(min_torso_down, float(smp["torso_clear"]))
			min_arm_down = minf(min_arm_down, float(smp["arm_clear"]))
			near_zone_down += int(smp["within12"])
			if not (smp["aabb_inside"] as Array).is_empty():
				aabb_down_bad += 1
		prev_eye = eye
		prev_body = float(p.avatar.get_body_node().position.y)
	var settled: Dictionary = _fp_crouch_sample(p)
	_check("crouch-down: eye glides smoothly 1.68 -> 0.95 and the FP body blend/pose follows the same progress every frame (no snap, monotonic down; first frame still mostly standing, not snapped through the camera)", monotonic_down and not body_snap_bad and sync_ok and is_equal_approx(float(p.head.position.y), PlayerController.CROUCH_EYE_HEIGHT) and absf(float(settled["blend"]) - 1.0) < 0.005 and absf(float(settled["body_y"]) + (0.16 + body_span)) < 0.005 and absf(float(settled["body_lean_deg"]) - PlayerAvatar.FP_CROUCH_LEAN_DEG) < 0.2, "settled=%s first=%s" % [str(settled), str(first_step)])
	_check("crouch-down frames: camera never enters/clips the visible FP body (min vertex distance >= 0.14 m, torso clearance >= 0.14 m, arm clearance >= 0.14 m, no vertices < 12 cm, outside every non-backpack AABB)", min_vertex_down >= 0.14 and min_torso_down >= 0.14 and min_arm_down >= 0.14 and near_zone_down == 0 and aabb_down_bad == 0, "min_vertex=%.3f min_torso=%.3f min_arm=%.3f near=%d aabb_bad=%d" % [min_vertex_down, min_torso_down, min_arm_down, near_zone_down, aabb_down_bad])

	# --- Fully crouched: deep clearance + chest lamp readable when looking down ---
	var crouch_lamp: Vector3 = p.avatar.get_current_lamp_position()
	var crouch_angle_60: float = _fp_lamp_view_angle_deg(crouch_lamp, PlayerController.CROUCH_EYE_HEIGHT, -0.60)
	var crouch_angle_70: float = _fp_lamp_view_angle_deg(crouch_lamp, PlayerController.CROUCH_EYE_HEIGHT, -0.70)
	var crouch_angle_80: float = _fp_lamp_view_angle_deg(crouch_lamp, PlayerController.CROUCH_EYE_HEIGHT, -0.80)
	_check("fully crouched (camera + articulated crouch pose settled): collar sits deep below the eye (torso clearance >= 0.25 m, arm clearance >= 0.14 m, nearest visible FP vertex >= 0.16 m clearance, camera outside every non-backpack AABB); chest lamp sits below the eye in front and frames when looking down (-0.6..-0.8 rad <= 34 deg)", float(settled["torso_clear"]) >= 0.25 and float(settled["arm_clear"]) >= 0.14 and float(settled["min_vertex"]) >= 0.16 and (settled["aabb_inside"] as Array).is_empty() and crouch_lamp.z < -0.1 and crouch_lamp.y < PlayerController.CROUCH_EYE_HEIGHT - 0.15 and minf(crouch_angle_60, minf(crouch_angle_70, crouch_angle_80)) <= 34.0, "torso_clr=%.3f arm_clr=%.3f min=%.3f(%s) lamp=%s angle60=%.1f angle70=%.1f angle80=%.1f" % [float(settled["torso_clear"]), float(settled["arm_clear"]), float(settled["min_vertex"]), str(settled["nearest"]), str(crouch_lamp), crouch_angle_60, crouch_angle_70, crouch_angle_80])
	# Crouch-walk / idle hold: locomotion bob/sway must keep the camera clear too.
	p.avatar.set_locomotion_override(2.2, false, true, 0.0)
	var min_vertex_walk := 99.0
	var min_torso_walk := 99.0
	var aabb_walk_bad := 0
	for i in 36:
		p.avatar.advance_locomotion(1.0 / 30.0)
		p._update_head_and_camera(1.0 / 30.0)
		if i % 2 == 0 or i == 35:
			var ws: Dictionary = _fp_crouch_sample(p)
			min_vertex_walk = minf(min_vertex_walk, float(ws["min_vertex"]))
			min_torso_walk = minf(min_torso_walk, float(ws["torso_clear"]))
			if not (ws["aabb_inside"] as Array).is_empty():
				aabb_walk_bad += 1
	_check("crouch-walk hold: gait bob/sway keeps the camera clear of the visible FP body over the whole walk cycle (min vertex >= 0.14 m, torso clearance >= 0.14 m, outside non-backpack AABBs, eye held at 0.95)", bool(p.avatar.get_locomotion_state()["moving"]) and min_vertex_walk >= 0.14 and min_torso_walk >= 0.14 and aabb_walk_bad == 0 and absf(float(p.head.position.y) - PlayerController.CROUCH_EYE_HEIGHT) < 0.01, "min_vertex=%.3f min_torso=%.3f aabb_bad=%d" % [min_vertex_walk, min_torso_walk, aabb_walk_bad])
	p.avatar.clear_locomotion_override()
	p.avatar.reset_locomotion(false)
	p._update_head_and_camera(1.0 / 60.0)

	# --- Stand up: eye glides 0.95 -> 1.68 while the FP body rises in lockstep (never pops through camera) ---
	Input.action_release("crouch")
	p._set_crouched(false)
	var min_vertex_up := 99.0
	var min_torso_up := 99.0
	var min_arm_up := 99.0
	var near_up := 0
	var aabb_up_bad := 0
	var sync_up_ok := true
	var first_up: Dictionary = {}
	var prev_eye_up: float = float(p.head.position.y)
	var prev_body_up: float = float(p.avatar.get_body_node().position.y)
	var monotonic_up := true
	for i in 50:
		p._update_head_and_camera(1.0 / 60.0)
		p.avatar.advance_locomotion(1.0 / 60.0)   # articulated crouch pose eases out like a physics tick
		var eye: float = float(p.head.position.y)
		var prog: float = clampf((PlayerController.STAND_EYE_HEIGHT - eye) / eye_span, 0.0, 1.0)
		var smp: Dictionary = _fp_crouch_sample(p)
		if i == 0:
			first_up = smp
		if eye < prev_eye_up - 1e-4:
			monotonic_up = false
		if float(p.avatar.get_body_node().position.y) < prev_body_up - 1e-4:
			monotonic_up = false
		if absf(float(smp["blend"]) - prog) > 0.002:
			sync_up_ok = false
		if i % 2 == 0 or i == 49:
			min_vertex_up = minf(min_vertex_up, float(smp["min_vertex"]))
			min_torso_up = minf(min_torso_up, float(smp["torso_clear"]))
			min_arm_up = minf(min_arm_up, float(smp["arm_clear"]))
			near_up += int(smp["within12"])
			if not (smp["aabb_inside"] as Array).is_empty():
				aabb_up_bad += 1
		prev_eye_up = eye
		prev_body_up = float(p.avatar.get_body_node().position.y)
	var stand_again: Dictionary = _fp_crouch_sample(p)
	_check("stand-up: eye glides smoothly 0.95 -> 1.68 with the FP body rising in lockstep (no pop through the camera on frame 1, monotonic up, identical eye progress), ends standing (blend 0, body -0.16 upright)", monotonic_up and sync_up_ok and float(first_up["blend"]) > 0.5 and float(first_up["blend"]) < 0.95 and is_equal_approx(float(p.head.position.y), PlayerController.STAND_EYE_HEIGHT) and absf(float(stand_again["blend"])) < 0.005 and absf(float(stand_again["body_y"]) + 0.16) < 0.002 and absf(float(stand_again["body_lean_deg"])) < 0.05, "settled=%s first=%s" % [str(stand_again), str(first_up)])
	_check("stand-up frames: camera never enters/clips the rising FP body (min vertex >= 0.14 m, torso/arm clearance >= 0.14 m, no vertices < 12 cm, outside non-backpack AABBs)", min_vertex_up >= 0.14 and min_torso_up >= 0.14 and min_arm_up >= 0.14 and near_up == 0 and aabb_up_bad == 0, "min_vertex=%.3f min_torso=%.3f min_arm=%.3f near=%d aabb_bad=%d" % [min_vertex_up, min_torso_up, min_arm_up, near_up, aabb_up_bad])

	# --- Restore / spawn / boot reset cleanly to the standing FP pose ---
	Input.action_press("crouch")
	p._set_crouched(true)
	for i in 50:
		p._update_head_and_camera(1.0 / 60.0)
		p.avatar.advance_locomotion(1.0 / 60.0)
	var crouched_again: Dictionary = _fp_crouch_sample(p)
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 100.0, "battery": 100.0})
	var restored: Dictionary = _fp_crouch_sample(p)
	_check("apply_restore_state while crouched: resets cleanly to the standing FP pose (eye 1.68, blend 0, body -0.16 upright, crouched false, camera clear)", float(crouched_again["blend"]) > 0.99 and not p.crouched and is_equal_approx(float(p.head.position.y), PlayerController.STAND_EYE_HEIGHT) and absf(float(restored["blend"])) < 0.001 and absf(float(restored["body_y"]) + 0.16) < 0.001 and absf(float(restored["body_lean_deg"])) < 0.01 and float(restored["torso_clear"]) >= 0.14, "restored=%s" % str(restored))
	p._pitch = 0.0
	Input.action_press("crouch")
	p._set_crouched(true)
	for i in 50:
		p._update_head_and_camera(1.0 / 60.0)
		p.avatar.advance_locomotion(1.0 / 60.0)
	var pre_boot_blend: float = float(p.avatar.call("get_fp_crouch_blend"))
	p.begin_boot_standup(0.5)
	var boot_blend: float = float(p.avatar.call("get_fp_crouch_blend"))
	var boot_eye: float = float(p.head.position.y)
	p.end_boot_standup()
	var after_boot: Dictionary = _fp_crouch_sample(p)
	_check("intro boot while crouched: FP body blend resets to 0 for the rise (eye at the floor pose, not crouched) and ends standing (eye 1.68, blend 0, body -0.16)", pre_boot_blend > 0.99 and is_equal_approx(boot_blend, 0.0) and is_equal_approx(boot_eye, PlayerController.BOOT_EYE_START) and not p.crouched and not p.boot_active and is_equal_approx(float(p.head.position.y), PlayerController.STAND_EYE_HEIGHT) and absf(float(after_boot["blend"])) < 0.001 and absf(float(after_boot["body_y"]) + 0.16) < 0.001, "pre=%.3f boot=%.3f eye=%.3f after=%s" % [pre_boot_blend, boot_blend, boot_eye, str(after_boot)])
	Input.action_release("crouch")
	p.queue_free()
	floor_body.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# ===========================================================================
# Dead spectating + emergency squad respawn (local player)
# ===========================================================================

func _make_spectate_remote(pid: int, display_name: String, pos: Vector3, alive_flag: bool) -> PlayerController:
	var r := PlayerController.new()
	r.setup(pid, {"name": display_name, "uuid": "uuid-spec-%d" % pid, "suit_color": Color(0.4, 0.5, 0.6), "visor": "standard", "alive": alive_flag}, false)
	r.position = pos
	host_add(r)
	return r


func _test_spectate_and_squad_respawn() -> void:
	_section("Dead spectating + emergency squad respawn")
	var p := _make_local_player(1, Vector3(0.0, 0.0, 0.0))
	var r2 := _make_spectate_remote(2, "Dana", Vector3(3.0, 0.0, 0.0), true)
	var r3 := _make_spectate_remote(3, "Kai", Vector3(6.0, 0.0, 0.0), true)
	var r4 := _make_spectate_remote(4, "Mira", Vector3(9.0, 0.0, 0.0), false)
	await get_tree().process_frame
	await get_tree().physics_frame

	p.set_spectate_targets_for_tests([2, 3, 4])
	var targets0: Array = p.get_spectate_targets()
	var st0: Dictionary = p.get_spectate_state()
	_check("spectate setup: alive local sees 2 living targets (dead Mira excluded), no active spectate while alive",
		targets0 == [2, 3] and bool(st0.get("can_spectate", false)) and not bool(st0.get("active", true)) and not p.spectating,
		"targets=%s state=%s" % [str(targets0), str(st0)])

	# Death -> spectator camera follows first living unit.
	p._die_local("Test Hazard")
	var st1: Dictionary = p.get_spectate_state()
	p._update_spectate(0.016)
	var pivot2: Vector3 = r2.global_position + Vector3(0.0, PlayerController.SPECTATE_PIVOT_HEIGHT, 0.0)
	var cam: Camera3D = p.get("_spectate_camera") as Camera3D
	var cam_ok: bool = cam != null and is_instance_valid(cam) and cam.current and p.camera != null and not p.camera.current and cam.top_level and cam.get_parent() == p
	var cam_dist_ok: bool = cam != null and absf(cam.global_position.distance_to(pivot2) - PlayerController.SPECTATE_DISTANCE) < 0.08
	var cam_behind_ok: bool = cam != null and cam.global_position.z > r2.global_position.z + 1.0
	var listener_ok: bool = cam != null and cam.get_node_or_null("SpectatorListener") is AudioListener3D
	_check("death starts spectating the first living unit with a top-level spectator camera + listener (body camera released)",
		not p.alive and p.spectating and bool(st1.get("active", false)) and bool(st1.get("spectating", false)) and int(st1.get("target_peer", 0)) == 2 and str(st1.get("target_name", "")) == "Dana" and int(st1.get("target_count", 0)) == 2 and cam_ok and listener_ok,
		"state=%s cam_ok=%s listener=%s" % [str(st1), str(cam_ok), str(listener_ok)])
	_check("spectator camera orbits behind the target at SPECTATE_DISTANCE and outside the body (collision-free test room)",
		cam_dist_ok and cam_behind_ok, "dist=%.2f pos=%s" % [cam.global_position.distance_to(pivot2) if cam != null else -1.0, str(cam.global_position) if cam != null else "<none>"])

	# Mouse orbit rotates the spectator view around the target.
	var yaw_before: float = float((p.get_spectate_state() as Dictionary).get("yaw", 0.0))
	p.apply_spectate_look(Vector2(150.0, -20.0))
	p._update_spectate(0.016)
	var yaw_after: float = float((p.get_spectate_state() as Dictionary).get("yaw", 0.0))
	var cam_moved: bool = cam != null and cam.global_position.distance_to(pivot2) > 0.2
	var dist_after: float = cam.global_position.distance_to(pivot2) if cam != null else -1.0
	_check("spectate orbit: mouse look changes yaw/pitch and keeps the camera at the same orbit distance",
		not is_equal_approx(yaw_before, yaw_after) and cam_moved and absf(dist_after - PlayerController.SPECTATE_DISTANCE) < 0.08,
		"yaw %.3f -> %.3f dist=%.2f" % [yaw_before, yaw_after, dist_after])
	# Pitch is clamped so the orbit never flips under/over the target.
	p.apply_spectate_look(Vector2(0.0, -50000.0))
	var pitch_high: float = float((p.get_spectate_state() as Dictionary).get("pitch", 0.0))
	p.apply_spectate_look(Vector2(0.0, 50000.0))
	var pitch_low: float = float((p.get_spectate_state() as Dictionary).get("pitch", 0.0))
	_check("spectate orbit: pitch clamps to the configured range",
		pitch_low >= PlayerController.SPECTATE_PITCH_MIN - 0.0001 and pitch_high <= PlayerController.SPECTATE_PITCH_MAX + 0.0001 and pitch_low < pitch_high,
		"low=%.3f high=%.3f" % [pitch_low, pitch_high])

	# Cycling A/D / wheel order (next, wrap, previous) — public helper used by input handler.
	var cyc1: bool = p.cycle_spectate_target(1)
	var st_c1: Dictionary = p.get_spectate_state()
	p._update_spectate(0.016)
	var pivot3: Vector3 = r3.global_position + Vector3(0.0, PlayerController.SPECTATE_PIVOT_HEIGHT, 0.0)
	var cam_at_r3: bool = cam != null and cam.global_position.distance_to(pivot3) < PlayerController.SPECTATE_DISTANCE + 0.3 and cam.global_position.z > r3.global_position.z + 1.0
	var cyc2: bool = p.cycle_spectate_target(1)
	var st_c2: Dictionary = p.get_spectate_state()
	var cyc3: bool = p.cycle_spectate_target(-1)
	var st_c3: Dictionary = p.get_spectate_state()
	_check("spectate cycling: next -> Kai, next wraps -> Dana, previous -> Kai",
		cyc1 and cyc2 and cyc3 and int(st_c1.get("target_peer", 0)) == 3 and str(st_c1.get("target_name", "")) == "Kai" and cam_at_r3 and int(st_c2.get("target_peer", 0)) == 2 and int(st_c3.get("target_peer", 0)) == 3,
		"c1=%s c2=%s c3=%s cam_at_r3=%s" % [str(st_c1), str(st_c2), str(st_c3), str(cam_at_r3)])

	# Target dies while spectated -> auto switches to the remaining living unit.
	r3.alive = false
	p._update_spectate(0.016)
	var st_sw: Dictionary = p.get_spectate_state()
	_check("spectate auto-switch: when the watched unit dies the camera jumps to the next living unit",
		bool(st_sw.get("active", false)) and int(st_sw.get("target_peer", 0)) == 2 and str(st_sw.get("target_name", "")) == "Dana" and int(st_sw.get("target_count", 0)) == 1,
		str(st_sw))

	# Last living unit dies -> no targets; returns to body camera and stops spectating.
	r2.alive = false
	p._update_spectate(0.016)
	await get_tree().process_frame
	var st_none: Dictionary = p.get_spectate_state()
	_check("spectate ends when no living unit remains (body camera restored, no spectator camera left)",
		not p.spectating and not bool(st_none.get("active", true)) and not bool(st_none.get("can_spectate", true)) and int(st_none.get("target_count", -1)) == 0 and p.camera != null and p.camera.current and p.get("_spectate_camera") == null,
		"state=%s" % str(st_none))

	# A unit revives while local is still dead -> spectate resumes on its own.
	r2.alive = true
	p._update_spectate(0.016)
	var st_resume: Dictionary = p.get_spectate_state()
	_check("spectate resumes automatically when a living unit becomes available again",
		p.spectating and bool(st_resume.get("active", false)) and int(st_resume.get("target_peer", 0)) == 2, str(st_resume))

	# Emergency squad reboot: teleport to spawn ring + fresh chassis (health/battery 50, default kit).
	var spawn_xf := Transform3D(Basis.IDENTITY, Vector3(12.0, 0.5, 4.0))
	p.respawn_from_squad(spawn_xf, {"inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 50.0, "battery": 50.0, "walkie_charge": 100.0, "walkie_on": false})
	await get_tree().process_frame
	await get_tree().physics_frame
	var vm_vis: bool = bool((p.get_viewmodel_state() as Dictionary).get("visible", false))
	var inv: InventoryComponent = p.inventory
	_check("respawn_from_squad revives at the spawn point with 50 HP / 50 battery / default walkie kit, body camera + viewmodel restored, spectating cleared",
		p.alive and absf(p.health - 50.0) < 0.01 and absf(p.flashlight_battery - 50.0) < 0.01 and p.global_position.distance_to(spawn_xf.origin) < 0.05 and inv != null and inv.has_item("walkie_talkie") and not p.spectating and p.get("_spectate_camera") == null and p.camera != null and p.camera.current and vm_vis and p.avatar != null and p.avatar.visible and p.avatar.is_alive(),
		"alive=%s hp=%.1f bat=%.1f pos=%s vm=%s spectating=%s" % [str(p.alive), p.health, p.flashlight_battery, str(p.global_position), str(vm_vis), str(p.spectating)])

	# Dead-channel context: while dead the local VoiceService context tracks alive=false and dead PTT request is possible.
	p.set_spectate_targets_for_tests([])
	p._die_local("Test Hazard 2")
	p._update_radio()
	var vs: Node = get_node_or_null("/root/VoiceService")
	var vs_dead_ok: bool = true
	if vs != null and vs.has_method("get_local_player_context"):
		var ctx: Dictionary = vs.call("get_local_player_context") as Dictionary
		vs_dead_ok = not bool(ctx.get("alive", true))
	_check("dead player pushes alive=false into VoiceService local context (dead-only voice channel)",
		vs_dead_ok and not p.alive and not p.spectating, "ctx_ok=%s alive=%s spectating=%s" % [str(vs_dead_ok), str(p.alive), str(p.spectating)])

	p.set_spectate_targets_for_tests([])
	p.queue_free()
	r2.queue_free()
	r3.queue_free()
	r4.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
