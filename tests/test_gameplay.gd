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
	_test_item_database()
	await _test_inventory()
	await _test_player_avatar()
	await _test_coop_console()
	await _test_interact_ray()
	await _test_world_item()
	await _test_player_controller_local()
	await _test_player_controller_remote()
	await _test_network_sync_helpers()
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
	av.set_look_pitch(0.3)
	await get_tree().process_frame
	av.queue_free()
	await get_tree().process_frame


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
	_check("layer 2 interactable area", con.collision_layer == 2 and con.collision_mask == 0 and not con.monitoring and con.monitorable and not con.input_ray_pickable)
	_check("in interactables group", con.is_in_group("interactables"))
	_check("console_id 1 -> Console B", con.console_id == 1 and con.get_display_name() == "Console B")
	_check("prompt mentions Activate Console B", con.get_interact_prompt(null).find("Activate Console B") != -1 and con.get_interact_prompt(null).begins_with("Press E"), con.get_interact_prompt(null))
	con.interact(null)
	_check("interact forwards console_id to holder", holder.calls.size() == 1 and int(holder.calls[0].get("console_id", -1)) == 1)
	con.set_online(true)
	_check("online state changes prompt", con.get_interact_prompt(null).find("Online") != -1)
	con.setup(0, holder)
	_check("console_id 0 -> Console A", con.get_display_name() == "Console A")
	con.queue_free()
	holder.queue_free()
	await get_tree().process_frame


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
	_check("runtime nodes built", p.camera != null and p.audio_listener != null and p.interact_ray != null and p.flashlight != null and p.head != null and p.avatar == null)
	_check("camera is current", p.camera.current)
	_check("interact ray 2.8m mask 1|2 with areas", is_equal_approx(absf(p.interact_ray.target_position.z), 2.8) and p.interact_ray.collision_mask == 3 and p.interact_ray.collide_with_areas)
	_check("inventory restored from state", p.inventory.count_item("battery_pack") == 2 and p.inventory.has_item("motion_sensor") and p.inventory.has_item("stun_baton") and p.inventory.has_item("flashlight"))
	_check("health clamped to >= 50 on restore", is_equal_approx(p.health, 50.0), "health=%s" % str(p.health))
	_check("battery restored", is_equal_approx(p.flashlight_battery, 40.0), "battery=%s" % str(p.flashlight_battery))
	_check("alive after restore", p.alive)
	_check("max stats base 100", is_equal_approx(p.get_max_health(), 100.0) and is_equal_approx(p.max_health, 100.0) and is_equal_approx(p.max_stamina, 100.0) and is_equal_approx(p.max_battery, 100.0))
	_check("light range base 14", is_equal_approx(p.get_light_range(), 14.0))
	_check("flashlight starts off", not p.flashlight_on and not p.is_flashlight_active() and not p.flashlight.visible)

	# Look helpers.
	var dir0: Vector3 = p.get_look_direction()
	_check("default look direction is -Z", dir0.distance_to(Vector3(0, 0, -1)) < 0.01, str(dir0))
	_check("look origin ~ eye height", absf(p.get_look_origin().y - 1.62) < 0.05)
	p.apply_look_delta(Vector2(100.0, 0.0))
	_check("look delta turns yaw", absf(p.rotation.y) > 0.01 and absf(p.get_look_direction().length() - 1.0) < 0.001)
	p.apply_look_delta(Vector2(-100.0, 0.0))
	_check("look delta returns to -Z", p.get_look_direction().distance_to(Vector3(0, 0, -1)) < 0.01)

	# Selected item: flashlight toggle.
	p.selected_slot = 0
	p.use_selected_item()
	_check("use flashlight toggles light", p.flashlight_on and p.is_flashlight_active() and p.flashlight.visible)
	_check("flashlight spot range == light range", is_equal_approx(p.flashlight.spot_range, p.get_light_range()))
	# Battery drain 0.5%/s.
	p._update_flashlight_battery(10.0)
	_check("battery drains 0.5%/s", absf(p.flashlight_battery - 35.0) < 0.01, "battery=%s" % str(p.flashlight_battery))
	# Battery pack restores 60% and consumes one.
	p.selected_slot = 1
	p.use_selected_item()
	_check("battery pack consumed one", p.inventory.count_item("battery_pack") == 1)
	_check("battery pack restores 60%", absf(p.flashlight_battery - 95.0) < 0.01, "battery=%s" % str(p.flashlight_battery))
	# Motion sensor.
	p.selected_slot = 2
	p.use_selected_item()
	_check("motion sensor consumed + timer 25s", p.motion_sensor_time > 24.9 and not p.inventory.has_item("motion_sensor"))
	# Stun baton.
	p.selected_slot = 3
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
	if enemy_front.stun_calls.size() == 1:
		var call_info: Dictionary = enemy_front.stun_calls[0]
		_check("request_stun args (peer, origin, dir, 2.4)", int(call_info.get("peer", -1)) == 1 and is_equal_approx(float(call_info.get("reach", 0.0)), 2.4) and (call_info.get("dir", Vector3.ZERO) as Vector3).distance_to(Vector3(0, 0, -1)) < 0.05)
	p.request_stun_attack()
	_check("stun cooldown blocks immediate second swing", enemy_front.stun_calls.size() == 1)
	enemy_front.queue_free()
	enemy_back.queue_free()
	# Drop flow.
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
