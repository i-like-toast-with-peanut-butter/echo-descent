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


class FakeEnemy extends Node3D:
	var stun_calls: Array = []

	func request_stun(source_peer: int, origin: Vector3, direction: Vector3, reach: float) -> void:
		stun_calls.append({"peer": source_peer, "origin": origin, "dir": direction, "reach": reach})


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
	await _test_coop_console()
	await _test_interact_ray()
	await _test_world_item()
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
	await _test_network_sync_helpers()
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
		"flashlight": {"stackable": false, "max_stack": 1, "usable": true, "auto_bank": false, "use_kind": "toggle_flashlight"},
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
	_check("9 item ids", ids.size() == 9, "got %d" % ids.size())
	var all: Array[Dictionary] = ItemDatabase.all_items()
	_check("all_items returns 9 entries", all.size() == 9)
	var colors := {}
	for id in expected.keys():
		_check("defined: %s" % id, ids.has(id) and not ItemDatabase.get_item(id).is_empty())
		var meta: Dictionary = ItemDatabase.get_item(id)
		var exp: Dictionary = expected[id]
		_check("%s use_kind == %s" % [id, str(exp["use_kind"])], str(meta.get("use_kind", "")) == str(exp["use_kind"]), "got %s" % str(meta.get("use_kind", "")))
		_check("%s stack rules" % id, bool(meta.get("stackable", not bool(exp["stackable"]))) == bool(exp["stackable"]) and int(meta.get("max_stack", 0)) == int(exp["max_stack"]))
		_check("%s usable/auto_bank" % id, bool(meta.get("usable", not bool(exp["usable"]))) == bool(exp["usable"]) and bool(meta.get("auto_bank", not bool(exp["auto_bank"]))) == bool(exp["auto_bank"]))
		_check("%s name + rich description + color + priority" % id, str(meta.get("name", "")).length() >= 3 and str(meta.get("description", "")).length() >= 40 and typeof(meta.get("color")) == TYPE_COLOR and typeof(meta.get("slot_priority")) == TYPE_INT)
		var c: Color = meta.get("color", Color.BLACK)
		colors[c.to_html()] = true
	_check("all 9 item colors are distinct", colors.size() == 9, "unique=%d" % colors.size())
	# get_item returns a defensive copy.
	var fl: Dictionary = ItemDatabase.get_item("flashlight")
	fl["name"] = "Hacked"
	_check("get_item returns a copy", str(ItemDatabase.get_item("flashlight").get("name", "")) == "Flashlight")
	_check("unknown item returns {}", ItemDatabase.get_item("does_not_exist").is_empty())
	_check("currency kind mapping", ItemDatabase.get_currency_kind("research_data") == "research" and ItemDatabase.get_currency_kind("scrap") == "scrap" and ItemDatabase.get_currency_kind("flashlight") == "")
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
	_check("add flashlight -> 0 leftover", inv.add_item("flashlight", 1) == 0)
	_check("flashlight in slot 0", str(inv.get_slot(0).get("id", "")) == "flashlight" and int(inv.get_slot(0).get("count", 0)) == 1)
	_check("second unstackable flashlight -> slot 1", inv.add_item("flashlight", 1) == 0 and inv.count_item("flashlight") == 2 and inv.first_slot_of("flashlight") == 0)
	_check("battery_pack x2 stacks into slot 2", inv.add_item("battery_pack", 2) == 0 and str(inv.get_slot(2).get("id", "")) == "battery_pack" and int(inv.get_slot(2).get("count", 0)) == 2)
	_check("battery_pack +2 tops up to 3, overflow 1 into slot 3", inv.add_item("battery_pack", 2) == 0 and int(inv.get_slot(2).get("count", 0)) == 3 and int(inv.get_slot(3).get("count", 0)) == 1)
	_check("full inventory leaves power_cell x2 as leftover 2", inv.add_item("power_cell", 2) == 2 and not inv.has_item("power_cell"))
	_check("can_add false when full", not inv.can_add("power_cell", 1) and not inv.can_add("flashlight", 1))
	_check("can_add true for topping up a partial battery stack", inv.can_add("battery_pack", 2) and not inv.can_add("battery_pack", 3))
	# get_slot returns a copy.
	var copy: Dictionary = inv.get_slot(2)
	copy["count"] = 99
	_check("get_slot returns a copy", int(inv.get_slot(2).get("count", 0)) == 3)
	_check("get_slot invalid index -> {}", inv.get_slot(-1).is_empty() and inv.get_slot(7).is_empty())
	# Auto-bank currency never occupies slots.
	_check("power_cell not addable to slots", not inv.can_add("power_cell", 1) and inv.add_item("power_cell", 2) == 2)
	_check("scrap not addable to slots", not inv.can_add("scrap", 1) and inv.add_item("scrap", 3) == 3)
	_check("unknown item returns leftover", inv.add_item("mystery_box", 2) == 2 and not inv.can_add("mystery_box", 1))
	# remove_item drains stacks in slot order (slot 2 holds 3, slot 3 holds 1).
	_check("remove battery_pack x2", inv.remove_item("battery_pack", 2) == 2)
	_check("battery_pack left after remove", inv.count_item("battery_pack") == 2 and int(inv.get_slot(2).get("count", 0)) == 1 and int(inv.get_slot(3).get("count", 0)) == 1)
	_check("remove more than carried returns carried amount", inv.remove_item("flashlight", 10) == 2 and not inv.has_item("flashlight"))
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
	sparse.from_array([null, {"id": "flashlight", "count": 1.0}, null, {"id": "keycard", "count": 1.0}])
	_check("from_array preserves empty slot positions", sparse.get_slot(0).is_empty() and str(sparse.get_slot(1).get("id", "")) == "flashlight" and sparse.get_slot(2).is_empty() and str(sparse.get_slot(3).get("id", "")) == "keycard")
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
	var zero_ok: bool = inv3.add_item("flashlight", 0) == 0 and inv3.remove_item("flashlight", 0) == 0 and inv3.remove_from_slot(0, 0).is_empty()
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
	_check("built at runtime", av.get_child_count() >= 2 and av.get_nameplate_node() != null and av.get_flashlight_node() != null)
	_check("callsign applied before add", av.get_nameplate_node().text == "Nova")
	_check("visor style halo", av.get_visor_style() == "halo")
	_check("flashlight on + range", av.get_flashlight_node().visible and is_equal_approx(av.get_flashlight_node().spot_range, 13.5))
	_check("crouch + radio stored", av.is_crouched() and av.is_alive())
	_check("nameplate visible while alive", av.get_nameplate_node().visible)
	# All four visor styles build cleanly and swap at runtime.
	for style in ["standard", "split", "halo", "veteran"]:
		av.set_suit_color(Color(0.2, 0.7, 0.5, 1.0), style)
		_check("visor style applies: %s" % style, av.get_visor_style() == style)
		await get_tree().process_frame
	av.set_visor_style("bogus")
	_check("unknown visor falls back to standard", av.get_visor_style() == "standard")
	# HTML color + visor via configure.
	av.configure({"name": "Echo-7", "suit_color": "#4488cc", "visor": "veteran"})
	_check("configure html color + callsign", av.get_nameplate_node().text == "Echo-7" and av.get_visor_style() == "veteran")
	av.set_callsign("Changed")
	_check("set_callsign", av.get_nameplate_node().text == "Changed")
	# First-person hiding keeps the node but hides body, nameplate and light.
	av.set_first_person(true)
	_check("first person hides nameplate + flashlight", not av.get_nameplate_node().visible and not av.get_flashlight_node().visible and av.is_first_person())
	av.set_first_person(false)
	_check("third person shows nameplate + flashlight again", av.get_nameplate_node().visible and av.get_flashlight_node().visible)
	# Dead avatars hide everything.
	av.set_alive(false)
	_check("dead avatar hidden", not av.get_nameplate_node().visible and not av.get_flashlight_node().visible)
	av.set_alive(true)
	av.set_flashlight(false)
	av.set_crouched(false)
	av.set_radio_indicator(false)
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
	_check("art path: chest-lamp light tuned (energy 2.6-3.4, angle 26-29, range 13, warm)", fl.light_energy >= 2.6 and fl.light_energy <= 3.4 and fl.spot_angle >= 26.0 and fl.spot_angle <= 29.0 and is_equal_approx(fl.spot_range, 13.0) and fl.spot_attenuation >= 0.8 and fl.spot_attenuation <= 1.0 and fl.light_color.r > 0.9 and fl.light_color.b < 0.8)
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
	_check("fp body view: helmet + all four visors + nameplate hidden", helmet3 != null and not helmet3.visible and not (al.find_part(art3, "operator_visor_standard") as Node3D).visible and not (al.find_part(art3, "operator_visor_split") as Node3D).visible and not (al.find_part(art3, "operator_visor_halo") as Node3D).visible and not (al.find_part(art3, "operator_visor_veteran") as Node3D).visible and not av3.get_nameplate_node().visible and av3.is_first_person_view() and not av3.is_first_person())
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
	_check("fp body view: crouch drops + leans the body further (camera stays clear above the torso)", absf(av3.get_body_node().position.y + (0.16 + 0.42 + 0.06)) < 0.001 and absf(av3.get_body_node().rotation.x - deg_to_rad(-11.0)) < 0.01 and av3.get_current_lamp_position().y < 0.95, "y=%.3f" % av3.get_body_node().position.y)
	av3.set_crouched(false)
	# Viewmodel hand replaces the body's right arm only.
	av3.set_viewmodel_active(true)
	_check("fp body view: active viewmodel hides body right arm, left arm stays", arm_r3 != null and not arm_r3.visible and arm_l3.visible)
	av3.set_viewmodel_active(false)
	_check("fp body view: empty slot restores the natural right arm", arm_r3 != null and arm_r3.visible)
	# Leaving first-person body view restores head, selected visor, nameplate, shadows and light.
	av3.set_first_person_view(false)
	await get_tree().process_frame
	_check("fp body view off: helmet, selected halo visor, nameplate + shadows restored (external light stays hidden)", helmet3.visible and (al.find_part(art3, "operator_visor_halo") as Node3D).visible and not (al.find_part(art3, "operator_visor_standard") as Node3D).visible and av3.get_nameplate_node().visible and (torso3 as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and not ext_light.visible)
	# FP-only trim is reverted for the full-body look: suit colour + pale steel restored, torso scale 1,
	# lamp back at rest, glow dome hidden.
	var suit_off3: Variant = am.find_material(art3, "Suit_Base")
	var steel_off3: Variant = am.find_material(art3, "M_Steel_Light")
	_check("fp body view off: FP trim reverted (suit colour + GLB steel restored, torso scale 1, lamp at rest, glow dome hidden)", suit_off3 is StandardMaterial3D and _col_close((suit_off3 as StandardMaterial3D).albedo_color, av3.suit_color, 0.02) and steel_off3 is StandardMaterial3D and _col_close((steel_off3 as StandardMaterial3D).albedo_color, fresh_steel_col3, 0.02) and torso3.scale.distance_to(Vector3.ONE) < 0.001 and lamp3.position.distance_to(Vector3(0.0, 1.37, -0.19)) < 0.001 and absf(lamp3.rotation.x) < 0.001 and absf(lamp3.rotation.y) < 0.001 and glow3 != null and not glow3.visible and av3.get_current_lamp_position().distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01, "suit=%s steel=%s scale=%s lamp=%s rot=%.3f" % [str((suit_off3 as StandardMaterial3D).albedo_color if suit_off3 is StandardMaterial3D else Color.BLACK), str((steel_off3 as StandardMaterial3D).albedo_color if steel_off3 is StandardMaterial3D else Color.BLACK), str(torso3.scale), str(lamp3.position), lamp3.rotation.x])
	# Legacy set_first_person(true) still hides the whole body.
	av3.set_first_person(true)
	_check("legacy set_first_person(true) still hides whole body + nameplate + light", not av3.get_body_node().visible and not av3.get_nameplate_node().visible and not ext_light.visible and av3.is_first_person())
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
	_check("art swap keeps the layer-2 interact collider (1.3 x 1.9 x 1.0 at y 0.95) and the floating labels", shape_node != null and shape_node.shape is BoxShape3D and (shape_node.shape as BoxShape3D).size.distance_to(Vector3(1.3, 1.9, 1.0)) < 0.001 and shape_node.position.distance_to(Vector3(0.0, 0.95, 0.0)) < 0.001 and visuals != null and visuals.get_node_or_null("ConsoleLabel") is Label3D and visuals.get_node_or_null("HintLabel") is Label3D)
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
		_check("online state changes prompt + labels; subtle green accent light", con.get_interact_prompt(null).find("Online") != -1 and (visuals.get_node("ConsoleLabel") as Label3D).text == "CONSOLE B  ONLINE" and (visuals.get_node("HintLabel") as Label3D).text == "SYNC COMPLETE" and _col_close(off_light.light_color, CoopConsole.ACCENT_ONLINE.lightened(0.25), 0.05) and off_light.light_energy >= 0.3 and off_light.light_energy <= 0.7)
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
		_check("art console OFFLINE again: pads dim in accent colours, prompt/labels revert", _col_close(pad_a.emission, CoopConsole.ACCENT_A, 0.02) and _col_close(pad_b.emission, CoopConsole.ACCENT_B, 0.02) and pad_a.emission_energy_multiplier < 0.6 + 0.0001 and pad_b.emission_energy_multiplier < 0.6 + 0.0001 and con.get_interact_prompt(null).find("Activate Console B") != -1 and (visuals.get_node("ConsoleLabel") as Label3D).text == "CONSOLE B" and (visuals.get_node("HintLabel") as Label3D).text.find("ACTIVATE SYNC") != -1)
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
	_check("primitive fallback console: art path inactive, pedestal/deck/screen/beacon meshes built", not bool(con.call("is_using_art_model")) and con.call("get_art_root") == null and visuals != null and visuals.get_node_or_null("Pedestal") != null and visuals.get_node_or_null("LeftPad") != null and visuals.get_node_or_null("Screen") != null and visuals.get_node_or_null("BeaconDome") != null and visuals.get_node_or_null("ConsoleLabel") is Label3D and visuals.get_node_or_null("HintLabel") is Label3D and visuals.get_node_or_null("AccentLight") is OmniLight3D, "art=%s" % str(con.call("is_using_art_model")))
	_check("primitive fallback console: layer-2 collider + groups kept", con.collision_layer == 2 and con.is_in_group("interactables") and con.is_in_group("coop_consoles") and con.get_node_or_null("InteractShape") != null)
	_check("primitive fallback console: prompt + holder wiring intact, no art emissive refs", str(con.call("get_interact_prompt", null)).find("Activate Console B") != -1 and em.get("pad_a") == null and em.get("screen") == null and em.get("orb") == null)
	con.call("interact", null)
	_check("primitive fallback console: interact forwards to holder", holder.calls.size() == 1 and int(holder.calls[0].get("console_id", -1)) == 1)
	con.call("set_online", true)
	await get_tree().process_frame
	_check("primitive fallback console: online prompt + hint label", str(con.call("get_interact_prompt", null)).find("Online") != -1 and (visuals.get_node("HintLabel") as Label3D).text == "SYNC COMPLETE" and (visuals.get_node("ConsoleLabel") as Label3D).text == "CONSOLE B  ONLINE")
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
	_check("local player ready with default kit", player.inventory != null and player.inventory.has_item("flashlight") and player.inventory.has_item("walkie_talkie"))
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
	player.inventory.add_item("flashlight", 1)      # slot 2
	player.inventory.add_item("stun_baton", 1)      # slot 3 -> full
	_check("setup: player inventory full", player.inventory.first_slot_of("battery_pack") == -1 and not player.inventory.can_add("battery_pack", 1))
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
	# Spawn velocity setter is safe and does not rename.
	pack.set_spawn_velocity(Vector3(1.0, 2.0, 0.0))
	await get_tree().physics_frame
	_check("set_spawn_velocity keeps name and node", is_instance_valid(pack) and pack.get_item_id() == "battery_pack" and pack.get_count() == 2)
	# Art pack pickup model (item_battery_pack GLB) replaces the primitive icon + halo ring.
	var pack_art: Node3D = pack.get_art_model()
	if pack.is_using_art_model() and pack_art != null:
		var spinner_node: Node = pack.get("_spinner")
		_check("art pickup: battery_pack GLB inside Spinner, primitive icon + halo removed", pack_art.get_parent() == spinner_node and spinner_node.get_node_or_null("GlowRing") == null and spinner_node.get_node_or_null("Cell") == null)
		_check("art pickup: model scaled up for legibility (>1x) and centred on the spinner axis", pack_art.scale.x > 1.0 and pack_art.scale.x <= 2.2 and pack_art.position.length() > 0.001, "scale=%.2f pos=%s" % [pack_art.scale.x, str(pack_art.position)])
		var pack_label: Label3D = pack.get("_label")
		_check("art pickup: label + layer-2 collider kept", pack_label != null and pack_label.text.find("Battery Pack") != -1 and pack.collision_layer == 2 and pack.get("_shape") != null and pack.get("_visual_root") != null)
	else:
		_check("primitive pickup icon + halo used when art model is unavailable", pack.get_art_model() == null and (pack.get("_spinner") as Node).get_node_or_null("GlowRing") != null)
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
# PlayerController — local
# ===========================================================================

func _test_player_controller_local() -> void:
	_section("PlayerController (local)")
	var p := PlayerController.new()
	p.setup(1, {"name": "Lead Tester", "uuid": "uuid-lead", "suit_color": Color(0.3, 0.5, 0.75), "visor": "split", "alive": true}, true)
	# Restore BEFORE add_child must be honoured.
	p.apply_restore_state({
		"inventory": [
			{"id": "flashlight", "count": 1},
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
	_check("inventory restored from state", p.inventory.count_item("battery_pack") == 2 and p.inventory.has_item("motion_sensor") and p.inventory.has_item("stun_baton") and p.inventory.has_item("flashlight"))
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
		_check("local fp body: torso/legs visible, helmet + visors + nameplate hidden", l_torso != null and l_torso.visible and l_helm != null and not l_helm.visible and l_visors_hidden and not p.avatar.get_nameplate_node().visible and (art_l.find_part(l_art, "operator_leg_l") as Node3D).visible)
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
	_check("viewmodel starts visible with the flashlight in hand (GLB hand + item)", bool(vm0.get("visible", false)) and str(vm0.get("item_id", "")) == "flashlight" and bool(vm0.get("hand_art", false)) and bool(vm0.get("item_art", false)), str(vm0))

	# Look helpers.
	var dir0: Vector3 = p.get_look_direction()
	_check("default look direction is -Z", dir0.distance_to(Vector3(0, 0, -1)) < 0.01, str(dir0))
	_check("look origin ~ eye height (1.68, above collar)", absf(p.head.position.y - 1.68) < 0.01 and absf(p.get_look_origin().y - 1.68) < 0.06, "head=%.3f origin=%.3f" % [p.head.position.y, p.get_look_origin().y])
	p.apply_look_delta(Vector2(100.0, 0.0))
	_check("look delta turns yaw", absf(p.rotation.y) > 0.01 and absf(p.get_look_direction().length() - 1.0) < 0.001)
	p.apply_look_delta(Vector2(-100.0, 0.0))
	_check("look delta returns to -Z", p.get_look_direction().distance_to(Vector3(0, 0, -1)) < 0.01)

	# Selected item: flashlight toggle (Left Click) — chest beam, chest lens + viewmodel flick.
	p.selected_slot = 0
	await get_tree().process_frame
	p.use_selected_item()
	_check("use flashlight toggles light", p.flashlight_on and p.is_flashlight_active() and p.flashlight.visible)
	_check("flashlight spot range == light range", is_equal_approx(p.flashlight.spot_range, p.get_light_range()))
	_check("flashlight on: light stays at the chest lens (not camera) and aims along the camera", p.flashlight.get_parent() == p.avatar and p.flashlight.position.distance_to(p.avatar.get_current_lamp_position()) < 0.02 and absf(p.flashlight.rotation.x - p._pitch) < 0.01)
	_check("flashlight item use triggers wrist-flick (flashlight_click) animation", str(p.get_viewmodel_state().get("anim", "")) == "flashlight_click")
	# Let the flick animation finish before the F-key checks (F must not replay it for other items).
	await get_tree().create_timer(0.34).timeout
	await get_tree().process_frame   # resume at frame start so Input.action_press is seen as just-pressed
	_check("flashlight_click animation ends after ~0.28s", str(p.get_viewmodel_state().get("anim", "")) == "")
	if p.avatar.is_using_art_model():
		var am_l: Script = load("res://scripts/art/material_library.gd")
		var lens_l: Variant = am_l.find_material(p.avatar.get_art_root(), "LampLens")
		var vm_lens_l: Variant = am_l.find_material(p.viewmodel_root, "LampLens")
		_check("flashlight on: avatar chest lens 1.8 + viewmodel flashlight lens lit", lens_l is StandardMaterial3D and absf((lens_l as StandardMaterial3D).emission_energy_multiplier - 1.8) < 0.05 and vm_lens_l is StandardMaterial3D and (vm_lens_l as StandardMaterial3D).emission_energy_multiplier > 1.0)
		_check("flashlight on: FP chest lens glow dome lit warm (1.15) so the lamp reads when looking down", p.avatar._fp_lens_glow_mat != null and p.avatar._fp_lens_glow != null and p.avatar._fp_lens_glow.visible and absf(p.avatar._fp_lens_glow_mat.emission_energy_multiplier - 1.15) < 0.01 and p.avatar._fp_lens_glow_mat.emission_energy_multiplier > 0.5)
	# Battery drain 0.5%/s.
	var bat_before_drain: float = p.flashlight_battery
	p._update_flashlight_battery(10.0)
	_check("battery drains 0.5%/s", absf((bat_before_drain - p.flashlight_battery) - 5.0) < 0.01, "battery=%s" % str(p.flashlight_battery))
	# F (InputMap action `flashlight`) toggles the chest light regardless of the selected slot.
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("F toggles chest light OFF (slot 0)", not p.flashlight_on and not p.flashlight.visible and not p.is_flashlight_active())
	_check("F while the flashlight is the selected item plays its wrist-flick", str(p.get_viewmodel_state().get("anim", "")) == "flashlight_click")
	await get_tree().create_timer(0.32).timeout
	await get_tree().process_frame
	p.selected_slot = 1
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("F toggles chest light ON while another slot (battery pack) is selected", p.flashlight_on and p.flashlight.visible and p.is_flashlight_active())
	_check("F with a non-flashlight item selected does not play the flashlight item flick", str(p.get_viewmodel_state().get("anim", "")) != "flashlight_click")
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("F again turns the chest light OFF (and the chest lens dims)", not p.flashlight_on and not p.flashlight.visible)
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
	_check("drop position 1.2m forward, y = foot+0.5 (>= 0.35)", absf(drop_pos.z + 1.2) < 0.05 and absf(drop_pos.x) < 0.05 and drop_pos.y >= 0.35 and absf(drop_pos.y - (p.global_position.y + 0.5)) < 0.02, str(drop_pos))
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
	p.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, {"id": "keycard", "count": 1}], "health": 20.0, "battery": 30.0})
	_check("restore after add revives with health >= 50", p.alive and is_equal_approx(p.health, 50.0) and is_equal_approx(p.flashlight_battery, 30.0))
	_check("restore after add sets inventory + slot order", str(p.inventory.get_slot(0).get("id", "")) == "flashlight" and str(p.inventory.get_slot(3).get("id", "")) == "keycard" and p.inventory.get_slot(2).is_empty())
	# Keycard / power cell / walkie use hints must not consume the item.
	p.selected_slot = 3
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
	_check("avatar configured from info", r.avatar.get_nameplate_node().text == "Remote Pal" and r.avatar.get_visor_style() == "veteran")
	_check("avatar is full third-person", not r.avatar.is_first_person())

	var flags: int = PlayerController.FLAG_ALIVE | PlayerController.FLAG_CROUCH | PlayerController.FLAG_FLASHLIGHT | PlayerController.FLAG_RADIO
	r.apply_remote_state(2, Vector3(3.0, 0.0, 4.0), 0.6, 0.15, flags, 0.8, 0.5, 2.0)
	_check("first state snaps proxy position", r.global_position.distance_to(Vector3(3.0, 0.0, 4.0)) < 0.01, str(r.global_position))
	_check("flags applied to proxy", r.alive and r.crouched and r.flashlight_on and r.radio_active)
	_check("ratios -> health/battery", is_equal_approx(r.health, r.max_health * 0.8) and is_equal_approx(r.flashlight_battery, r.max_battery * 0.5))
	_check("hallucination timer from state", absf(r.hallucination_time - 2.0) < 0.5)
	_check("avatar reflects state", r.avatar.is_crouched() and r.avatar.is_flashlight_on() and r.avatar.get_flashlight_node().visible and r.avatar.get_nameplate_node().visible)
	# Remote / Mimic copies: the chest-mounted light sits at the operator's chest lamp lens.
	var r_light: SpotLight3D = r.avatar.get_flashlight_node()
	_check("proxy avatar light is at the chest lamp lens (flush chest lamp on the robot model)", r_light.get_parent() == r.avatar.get_body_node() and r.avatar.get_lamp_source() == "operator_chest_lamp" and r_light.position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01, "%s @ %s" % [r.avatar.get_lamp_source(), str(r_light.position)])
	_check("proxy avatar chest light points forward (-Z) with tuning intact", r_light.rotation.length() < 0.001 and r_light.light_energy >= 2.6 and r_light.light_energy <= 3.4 and r_light.spot_angle >= 26.0 and r_light.spot_angle <= 29.0 and r_light.spot_attenuation >= 0.8 and r_light.spot_attenuation <= 1.0)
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
	_check("mimic-style copy: chest light at lens, full body + nameplate visible", r_light.visible and r_light.get_parent() == r.avatar.get_body_node() and r_light.position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01 and r.avatar.get_body_node().visible and r.avatar.get_nameplate_node().text == "Ghost" and is_equal_approx(r_light.spot_range, 12.0))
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
	_check("dead proxy hidden", not r.alive and not r.avatar.get_nameplate_node().visible and not r.avatar.get_flashlight_node().visible and not r.flashlight_on and not r.radio_active)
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
	_check("sprint flag applied", r.sprinting and not r.crouched and not r.flashlight_on and r.alive and r.avatar.get_nameplate_node().visible)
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
	p.inventory.add_item("battery_pack", 2)   # slot 2
	p.inventory.add_item("stun_baton", 1)     # slot 3 (inventory full)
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
	_check("rest-pose hand/forearm scaled down 25% (hand_scale 0.72-0.78; items keep their own pose scale)", rest_hand_scale > 0.72 and rest_hand_scale < 0.78 and is_equal_approx(p._vm_item_holder.scale.x, float((PlayerController.VM_ITEM_POSES["flashlight"] as Dictionary).get("scale", 1.0))), "hand_scale=%.3f" % rest_hand_scale)
	# Every item is shown in hand in its slot.
	var want_ids := ["flashlight", "walkie_talkie", "battery_pack", "stun_baton"]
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
	# Empty the selected slot by dropping the stun baton: hand hides, body right arm returns.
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
	p.selected_slot = 1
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
	p.selected_slot = 0
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_press("radio_transmit")
	await get_tree().process_frame
	await get_tree().process_frame
	_check("walkie unequipped: viewmodel shows flashlight, radio stays ON but V does not raise/transmit", str(p.get_viewmodel_state().get("item_id", "")) == "flashlight" and p.walkie_on and not p.radio_active and float(p.get_viewmodel_state().get("ptt_blend", 1.0)) < 0.1)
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
	_check("walkie: switching to flashlight keeps power ON but unequips", p.walkie_on and p.is_walkie_on() and not p.is_walkie_equipped() and not p.walkie_equipped)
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
	p.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null], "health": 80.0, "battery": 70.0, "walkie_on": true, "walkie_charge": 63.5})
	_check("walkie restore: ON + charge 63.5 from saved state", p.walkie_on and is_equal_approx(p.walkie_charge, 63.5) and p.is_walkie_on() and absf(p.get_walkie_charge_ratio() - 0.635) < 0.001)
	p.apply_restore_state({"inventory": [{"id": "walkie_talkie", "count": 1}], "health": 80.0, "walkie_on": true, "walkie_charge": 0.0})
	_check("walkie restore: saved ON with 0 charge clamps OFF", not p.walkie_on and is_equal_approx(p.walkie_charge, 0.0) and not p.is_walkie_on())
	p.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}], "health": 80.0})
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
		{"id": "flashlight", "count": 1},
		{"id": "walkie_talkie", "count": 1},
		{"id": "battery_pack", "count": 3},
		{"id": "keycard", "count": 1},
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
	p.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 3}, null], "health": 100.0, "battery": 100.0})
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
		p.inventory.from_array([{"id": "battery_pack", "count": 2}, {"id": "flashlight", "count": 1}, null, null])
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
		{"id": "flashlight", "count": 1},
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
	p.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 3}, {"id": "stun_baton", "count": 1}], "health": 100.0, "battery": 100.0})
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	# --- Stun baton cooldown timer (HUD-facing: blocks a second swing, decays in _physics_process) ---
	p.selected_slot = 3
	await get_tree().process_frame
	await get_tree().process_frame
	p.use_selected_item()
	_check("stun baton use: swing starts, cooldown = 1.0 s, anim 'stun_swing'", is_equal_approx(p._stun_cooldown, PlayerController.STUN_COOLDOWN) and p._stun_cooldown > 0.9 and str(p.get_viewmodel_state().get("anim", "")) == "stun_swing", "cd=%.3f anim=%s" % [p._stun_cooldown, str(p.get_viewmodel_state().get("anim", ""))])
	p.use_selected_item()   # blocked by the cooldown: no restart to 1.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	var cd1: float = p._stun_cooldown
	await get_tree().create_timer(0.25).timeout
	var cd2: float = p._stun_cooldown
	_check("stun cooldown is not restarted while cooling down and decays over time", cd1 < 1.0 and cd2 < cd1 and cd2 > 0.0, "cd1=%.3f cd2=%.3f" % [cd1, cd2])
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
	p.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null], "health": 100.0, "battery": 100.0, "walkie_on": true, "walkie_charge": 90.0})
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
		"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, {"id": "keycard", "count": 1}],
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
	_check("transition: FP body view rebuilt (torso/pelvis/legs visible, helmet + visors + nameplate hidden)", b.avatar != null and b.avatar.is_inside_tree() and b.avatar.is_first_person_view() and not b.avatar.is_first_person() and b.avatar.get_body_node().visible and not b.avatar.get_nameplate_node().visible)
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
	_check("transition: viewmodel rebuilt under the new camera, hand art at resting scale 0.75, held item visible (flashlight)", b.viewmodel_root != null and b.viewmodel_root.get_parent() == b.camera and bool(vmb.get("visible", false)) and str(vmb.get("item_id", "")) == "flashlight" and bool(vmb.get("hand_art", false)) and absf(float(vmb.get("hand_scale", 0.0)) - PlayerController.VM_HAND_SCALE) < 0.001 and b._vm_ghost_root.get_child_count() == 0, str(vmb))
	_check("transition: walkie restored ON at 80% and reported to the host cache; not equipped (flashlight selected), not transmitting", b.walkie_on and absf(b.walkie_charge - 80.0) < 0.3 and b.is_walkie_on() and b.walkie_report_count >= 1 and not b.walkie_equipped and not b.radio_active and not b.is_walkie_equipped(), "charge=%.2f reports=%d" % [b.walkie_charge, b.walkie_report_count])
	_check("transition: timers clean (hallucination 0, motion sensor 0, stun cooldown 0, camera FX off)", is_equal_approx(b.hallucination_time, 0.0) and is_equal_approx(b.motion_sensor_time, 0.0) and is_equal_approx(b._stun_cooldown, 0.0) and not b._camera_fx_active)
	# F on the new floor: light on from the chest lens, FP glow dome lit.
	Input.action_press("flashlight")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("flashlight")
	await get_tree().process_frame
	_check("transition: F turns the chest light on at the lens, aimed with the camera, FP glow dome lit (1.15)", b.flashlight_on and b.flashlight.visible and b.flashlight.position.distance_to(b.avatar.get_current_lamp_position()) < 0.02 and b.avatar._fp_lens_glow_mat != null and absf(b.avatar._fp_lens_glow_mat.emission_energy_multiplier - 1.15) < 0.01, "light=%s lens=%s" % [str(b.flashlight.position), str(b.avatar.get_current_lamp_position())])
	# --- Revive-in-place (airlock revive on an existing node): dead -> apply_restore_state ---
	b._apply_damage_local(999.0, "Transition Test")
	await get_tree().process_frame
	_check("revive setup: dead player hidden (avatar + viewmodel hidden, walkie off)", not b.alive and not b.avatar.visible and not bool(b.get_viewmodel_state().get("visible", true)) and not b.walkie_on)
	b.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 1}, null], "health": 60.0, "battery": 80.0, "walkie_on": true, "walkie_charge": 50.0})
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_check("revive in place: alive + visible again, FP body + glow dome restored (layer 2 / no shadows), light forced off, walkie ON at 50%", b.alive and b.avatar.visible and b.avatar.get_body_node().visible and b.avatar._fp_lens_glow != null and b.avatar._fp_lens_glow.visible and int(b.avatar._fp_lens_glow.layers) == 2 and b.avatar._fp_lens_glow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and not b.flashlight_on and not b.flashlight.visible and b.walkie_on and absf(b.walkie_charge - 50.0) < 0.3 and b.is_walkie_on() and is_equal_approx(b.health, 60.0) and not bool(b.get_viewmodel_state().get("ghost", true)) and b._vm_ghost_root.get_child_count() == 0, "charge=%.2f" % b.walkie_charge)
	_check("revive in place: viewmodel hand returns with the restored selected item, light origin stays at the chest lens", bool(b.get_viewmodel_state().get("visible", false)) and str(b.get_viewmodel_state().get("item_id", "")) == "flashlight" and b.avatar.is_first_person_view() and b.flashlight.position.distance_to(b.avatar.get_current_lamp_position()) < 0.02, str(b.get_viewmodel_state()))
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
		_check("chassis '%s': suit tint + visor selection applied on the variant, nameplate set, chest lamp at Art's flush lens (0, 1.37, -0.225)" % key, sb is StandardMaterial3D and (sb as StandardMaterial3D).albedo_color.is_equal_approx(suit) and (al.find_part(art, "operator_visor_veteran") as Node3D).visible and not (al.find_part(art, "operator_visor_standard") as Node3D).visible and av.get_nameplate_node().text == "BOT-" + key.to_upper() and av.get_lamp_source() == "operator_chest_lamp" and lamp_lens.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01 and lamp_lens.distance_to(al.CHEST_LAMP_LENS_REST_LOCAL as Vector3) < 0.001 and lnode != null and lnode.get_parent() == av.get_body_node() and lnode.position.distance_to(lamp_lens) < 0.001, "suit=%s lens=%s" % [str((sb as StandardMaterial3D).albedo_color if sb is StandardMaterial3D else Color.BLACK), str(lamp_lens)])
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
	_check("live switch keeps state: new suit tint + split visor, flashlight still on at 11 m at the lens, radio LED TX, crouched lean + pitch applied, callsign kept", sb1 is StandardMaterial3D and (sb1 as StandardMaterial3D).albedo_color.is_equal_approx(new_suit) and (al.find_part(art1, "operator_visor_split") as Node3D).visible and not (al.find_part(art1, "operator_visor_halo") as Node3D).visible and light0.visible and is_equal_approx(light0.spot_range, 11.0) and light0.position.distance_to(av.get_lamp_lens_position()) < 0.001 and cyan1 is StandardMaterial3D and absf((cyan1 as StandardMaterial3D).emission_energy_multiplier - 1.8) < 0.05 and absf(av.get_body_node().position.y + PlayerAvatar.CROUCH_DROP) < 0.001 and absf(av.get_body_node().rotation.x - deg_to_rad(-11.0)) < 0.01 and helm1 != null and absf(helm1.rotation.x - 0.18) < 0.01 and av.get_nameplate_node().text == "Switcher" and av.is_alive(), "light=%s range=%.1f" % [str(light0.visible), light0.spot_range])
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
	_check("Mimic-style configure(info) without chassis: falls back to recon robot, full-body visible, chest lamp at the flush lens", mc.get_chassis() == "recon" and mc.get_art_model_id() == "operator_body" and mc.get_body_node().visible and mc.get_nameplate_node().visible and mc.get_lamp_lens_position().distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01 and mc.get_flashlight_node().position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.001 and mart != null)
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
	_check("local update_roster_info: callsign/chassis/suit/visor applied to the controller + avatar (model %s)" % p.avatar.get_art_model_id(), p.callsign == "Locker Unit Mk2" and p.avatar.callsign == "Locker Unit Mk2" and p.avatar.get_nameplate_node().text == "Locker Unit Mk2" and p.chassis == "bulwark" and p.avatar.get_chassis() == "bulwark" and p.avatar.get_art_model_id() == str(variant_ids["bulwark" if avail_b else "recon"]) and p.avatar.visor_style == "halo" and p.avatar.suit_color.is_equal_approx(suit_new) and p.visor_style == "halo" and p.suit_color.is_equal_approx(suit_new), "chassis=%s/%s callsign=%s" % [p.chassis, p.avatar.get_art_model_id(), p.callsign])
	_check("local Locker update keeps FP view intact: dark FP palette + trim on the new chassis, layer 2 + no shadows, glow dome visible, helmet + visors hidden in FP view (halo remembered)", l_torso != null and l_torso.scale.distance_to(Vector3(0.92, 1.0, 0.88)) < 0.001 and int((l_torso as MeshInstance3D).layers) == 2 and (l_torso as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and _col_close((am.find_material(l_art, "Suit_Base") as StandardMaterial3D).albedo_color, Color(0.20, 0.22, 0.17, 1.0), 0.02) and not (al.find_part(l_art, "operator_helmet") as Node3D).visible and not (al.find_part(l_art, "operator_visor_halo") as Node3D).visible and not (al.find_part(l_art, "operator_visor_split") as Node3D).visible and l_glow != null and l_glow.visible and int(l_glow.layers) == 2 and p.avatar._fp_lens_glow_mat != null and p.avatar._fp_lens_glow_mat.emission_energy_multiplier <= 0.001, "layers=%d" % (int((l_torso as MeshInstance3D).layers) if l_torso != null else -1))
	_check("local Locker update keeps gameplay state: chest light parented to the avatar at the FP chest lens, viewmodel hand + flashlight untouched, walkie/stats untouched", p.flashlight.get_parent() == p.avatar and p.flashlight.position.distance_to(p.avatar.get_current_lamp_position()) < 0.01 and p.flashlight.position.distance_to(Vector3(0.0, 1.2168, -0.4725)) < 0.02 and bool(p.get_viewmodel_state().get("visible", false)) and str(p.get_viewmodel_state().get("item_id", "")) == "flashlight" and p.avatar._fp_lens_glow.get_parent() == p.avatar.get_lamp_node() and p.walkie_charge > 0.0, "light=%s" % str(p.flashlight.position))
	# Profile signal (Locker UI path): NetworkManager.profile_updated drives the local player.
	NetworkManager.profile_updated.emit({"name": "Signal Unit", "suit_color": Color(0.9, 0.25, 0.2, 1.0), "visor": "veteran", "chassis": "searcher"})
	await get_tree().process_frame
	_check("local reacts to NetworkManager.profile_updated: callsign / chassis 'searcher' / visor veteran / suit colour applied immediately", p.callsign == "Signal Unit" and p.chassis == "searcher" and p.avatar.get_chassis() == "searcher" and p.avatar.get_art_model_id() == str(variant_ids["searcher" if avail_s else "recon"]) and p.visor_style == "veteran" and p.avatar.visor_style == "veteran" and p.suit_color.is_equal_approx(Color(0.9, 0.25, 0.2, 1.0)) and p.avatar.get_nameplate_node().text == "Signal Unit", "chassis=%s id=%s visor=%s" % [p.chassis, p.avatar.get_art_model_id(), p.visor_style])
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
	_check("proxy setup: recon chassis, full-body avatar (not FP), nameplate 'Peer 2'", r.chassis == "recon" and r.avatar.get_chassis() == "recon" and r.avatar.get_art_model_id() == "operator_body" and not r.avatar.is_first_person_view() and r.avatar.get_nameplate_node().text == "Peer 2")
	r.update_roster_info({"peer_id": 2, "chassis": "bulwark", "suit_color": Color(0.25, 0.6, 0.35, 1.0), "visor": "veteran", "name": "Renamed Peer"})
	await get_tree().process_frame
	await get_tree().process_frame
	var r_art: Node3D = r.avatar.get_art_root()
	var r_torso: Node3D = al.find_part(r_art, "operator_torso") as Node3D
	var r_suit: Variant = am.find_material(r_art, "Suit_Base")
	_check("proxy update_roster_info: callsign/chassis/suit/visor applied live to the remote avatar (model %s, full-body tint on Suit_Base)" % r.avatar.get_art_model_id(), r.callsign == "Renamed Peer" and r.avatar.callsign == "Renamed Peer" and r.avatar.get_nameplate_node().text == "Renamed Peer" and r.chassis == "bulwark" and r.avatar.get_chassis() == "bulwark" and r.avatar.get_art_model_id() == str(variant_ids["bulwark" if avail_b else "recon"]) and r_suit is StandardMaterial3D and _col_close((r_suit as StandardMaterial3D).albedo_color, Color(0.25, 0.6, 0.35, 1.0), 0.03) and (al.find_part(r_art, "operator_visor_veteran") as Node3D).visible and not (al.find_part(r_art, "operator_visor_standard") as Node3D).visible, "id=%s suit=%s" % [r.avatar.get_art_model_id(), str((r_suit as StandardMaterial3D).albedo_color if r_suit is StandardMaterial3D else Color.BLACK)])
	_check("proxy after roster update: still full-body (no FP trim: torso scale 1, lamp at rest, no visible glow dome), chest light at the flush lens", r_torso != null and r_torso.scale.distance_to(Vector3.ONE) < 0.001 and r.avatar.get_lamp_node().position.distance_to(Vector3(0.0, 1.37, -0.19)) < 0.001 and r.avatar._fp_lens_glow != null and not r.avatar._fp_lens_glow.visible and r.avatar.get_lamp_lens_position().distance_to(Vector3(0.0, 1.37, -0.225)) < 0.01 and r.avatar.get_flashlight_node().position.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.001 and r.avatar.get_body_node().visible, "scale=%s" % str(r_torso.scale if r_torso != null else Vector3.ZERO))
	# Roster signal: entry for peer 2 updates the proxy; entry for an unknown peer is ignored.
	NetworkManager.roster_updated.emit({2: {"peer_id": 2, "name": "Roster Peer", "suit_color": Color(0.5, 0.4, 0.75), "visor": "halo", "chassis": "searcher"}, 99: {"peer_id": 99, "name": "Ghost", "chassis": "bulwark"}})
	await get_tree().process_frame
	var r_suit2: Variant = am.find_material(r.avatar.get_art_root(), "Suit_Base")
	_check("proxy reacts to NetworkManager.roster_updated: callsign/chassis 'searcher'/visor halo/suit colour applied, other peers' entries ignored", r.callsign == "Roster Peer" and r.avatar.get_nameplate_node().text == "Roster Peer" and r.chassis == "searcher" and r.avatar.get_chassis() == "searcher" and r.avatar.get_art_model_id() == str(variant_ids["searcher" if avail_s else "recon"]) and r.visor_style == "halo" and (al.find_part(r.avatar.get_art_root(), "operator_visor_halo") as Node3D).visible and r_suit2 is StandardMaterial3D and _col_close((r_suit2 as StandardMaterial3D).albedo_color, Color(0.5, 0.4, 0.75), 0.03), "id=%s visor=%s" % [r.avatar.get_art_model_id(), r.visor_style])
	# Partial update only touches the given fields.
	r.update_roster_info({"name": "Only Name"})
	await get_tree().process_frame
	_check("partial roster update: only the callsign changes; chassis/visor/suit stay", r.callsign == "Only Name" and r.chassis == "searcher" and r.visor_style == "halo" and r.avatar.get_nameplate_node().text == "Only Name" and r.avatar.get_chassis() == "searcher")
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
	_check("booting: item use / stun swing / drop / walkie power toggle are ignored (inventory + walkie untouched)", not p.flashlight_on and p.inventory.has_item("flashlight") and str(p.inventory.get_slot(0).get("id", "")) == "flashlight" and p.inventory.has_item("walkie_talkie") and absf(p._stun_cooldown) < 0.0001 and p.walkie_on)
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
	_check("boot complete: viewmodel hand + held flashlight restored (viewmodel_active true, ghost empty), robot body still FP", bool(p.get_viewmodel_state().get("visible", false)) and str(p.get_viewmodel_state().get("item_id", "")) == "flashlight" and p.viewmodel_root.visible and p.avatar._viewmodel_active and p.avatar.is_first_person_view() and p._vm_ghost_root.get_child_count() == 0, str(p.get_viewmodel_state()))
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
	p.apply_restore_state({"inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null], "health": 100.0, "battery": 100.0})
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
