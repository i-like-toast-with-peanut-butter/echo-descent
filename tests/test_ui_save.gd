extends SceneTree
## UI / save-system tests (UIAndSaveSystemAgent).
## Standalone:  godot --headless --path . -s res://tests/test_ui_save.gd
## Callable:    load("res://tests/test_ui_save.gd").new().run_all()  (sync suite)
## The sync suite only touches save slot 3 (slots 1 and 2 are never modified).
## Scene smoke tests instantiate MainMenu / HostSettingsUI / HUD / FieldManualPanel
## and never write host settings.

const TEST_SLOT := 3

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run_sync_suite()
	await _run_scene_smoke()
	print("")
	print("test_ui_save: %d passed, %d failed" % [_passed, _failed])
	for msg in _failures:
		print("  FAILED: %s" % msg)
	quit(0 if _failed == 0 else 1)


## Synchronous suite (save manager + bestiary + field manual logic).
func run_all() -> bool:
	_run_sync_suite()
	return _failed == 0


func get_failures() -> Array[String]:
	return _failures.duplicate()


func _run_sync_suite() -> void:
	_passed = 0
	_failed = 0
	_failures.clear()
	_test_save_manager_exists()
	_test_slot_paths()
	_test_invalid_slots()
	_test_save_round_trip()
	_test_overwrite()
	_test_list_saves()
	_test_corrupt_and_non_dict()
	_test_delete_and_cleanup()
	_test_bestiary_scan()
	_test_field_manual_panel()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _autoload_node(autoload_name: String) -> Node:
	return root.get_node_or_null(autoload_name)


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % label)
	else:
		_failed += 1
		_failures.append(label)
		print("  [FAIL] %s" % label)


func _write_raw(path: String, text: String) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func _sample_state() -> Dictionary:
	return {
		"seed": 123456789,
		"floor_depth": 2,
		"active_slot": TEST_SLOT,
		"research": 140,
		"scrap": 22,
		"upgrades": {"suit_plating": 1, "flashlight_overcharge": 2},
		"core_awarded_floor": 2,
		"players": {
			"uuid_alpha": {
				"peer_id": 1,
				"name": "Operator One",
				"inventory": [{"id": "flashlight", "count": 1}, null, {"id": "battery_pack", "count": 2}, null],
				"health": 87.5,
				"battery": 61.25,
			},
			"uuid_beta": {
				"peer_id": 2,
				"name": "Operator Two",
				"inventory": [null, null, null, null],
				"health": 50.0,
				"battery": 100.0,
			},
		},
	}


# ---------------------------------------------------------------------------
# SaveManager
# ---------------------------------------------------------------------------

func _test_save_manager_exists() -> void:
	print("[test_ui_save] SaveManager basics")
	var sm = _autoload_node("SaveManager")
	_check(sm != null, "SaveManager autoload exists")
	if sm == null:
		return
	var sm_script: Script = sm.get_script() as Script
	var consts: Dictionary = sm_script.get_script_constant_map() if sm_script != null else {}
	_check(int(consts.get("SAVE_VERSION", -1)) == 1, "SAVE_VERSION == 1")
	_check(sm.ensure_save_dir(), "ensure_save_dir() creates user://saves")


func _test_slot_paths() -> void:
	print("[test_ui_save] slot_path")
	var sm = _autoload_node("SaveManager")
	if sm == null:
		_check(false, "slot_path checks skipped (no SaveManager)")
		return
	_check(sm.slot_path(1) == "user://saves/run_slot_1.json", "slot_path(1) = user://saves/run_slot_1.json")
	_check(sm.slot_path(2) == "user://saves/run_slot_2.json", "slot_path(2) = user://saves/run_slot_2.json")
	_check(sm.slot_path(TEST_SLOT) == "user://saves/run_slot_3.json", "slot_path(3) = user://saves/run_slot_3.json")


func _test_invalid_slots() -> void:
	print("[test_ui_save] invalid slots")
	var sm = _autoload_node("SaveManager")
	if sm == null:
		return
	_check(sm.save_run(0, {"seed": 1}) == false, "save_run(0) rejected")
	_check(sm.save_run(4, {"seed": 1}) == false, "save_run(4) rejected")
	_check(sm.save_run(-2, {"seed": 1}) == false, "save_run(-2) rejected")
	_check(sm.load_run(0) == {}, "load_run(0) returns {}")
	_check(sm.load_run(4) == {}, "load_run(4) returns {}")
	_check(sm.has_save(0) == false, "has_save(0) is false")
	_check(sm.has_save(9) == false, "has_save(9) is false")
	_check(sm.delete_save(0) == false, "delete_save(0) refused")
	_check(sm.delete_save(5) == false, "delete_save(5) refused")


func _test_save_round_trip() -> void:
	print("[test_ui_save] save / load round-trip (slot 3)")
	var sm = _autoload_node("SaveManager")
	if sm == null:
		return
	sm.delete_save(TEST_SLOT)
	_check(sm.has_save(TEST_SLOT) == false, "slot 3 clean before test")
	var sample: Dictionary = _sample_state()
	var ok: bool = sm.save_run(TEST_SLOT, sample)
	_check(ok == true, "save_run(3, state) returns true")
	_check(sample.has("version") == false, "caller's dictionary is not mutated")
	_check(sm.has_save(TEST_SLOT) == true, "has_save(3) is true after save")
	_check(FileAccess.file_exists(sm.slot_path(TEST_SLOT)), "slot file exists on disk")
	_check(not FileAccess.file_exists(sm.slot_path(TEST_SLOT) + ".tmp"), "temp file was renamed away")

	var loaded: Dictionary = sm.load_run(TEST_SLOT)
	_check(not loaded.is_empty(), "load_run(3) returns a non-empty dictionary")
	_check(int(loaded.get("version", 0)) == 1, "missing version auto-filled with SAVE_VERSION")
	var saved_at: Variant = loaded.get("saved_at", "")
	_check(typeof(saved_at) == TYPE_STRING and str(saved_at) != "", "missing saved_at auto-filled")
	_check(int(loaded.get("seed", 0)) == 123456789, "seed round-trips")
	_check(int(loaded.get("floor_depth", 0)) == 2, "floor_depth round-trips")
	_check(int(loaded.get("active_slot", 0)) == TEST_SLOT, "active_slot round-trips")
	_check(int(loaded.get("research", 0)) == 140, "research round-trips")
	_check(int(loaded.get("scrap", 0)) == 22, "scrap round-trips")
	_check(int(loaded.get("core_awarded_floor", 0)) == 2, "core_awarded_floor round-trips")
	var ups: Variant = loaded.get("upgrades", {})
	_check(typeof(ups) == TYPE_DICTIONARY, "upgrades is a dictionary")
	if typeof(ups) == TYPE_DICTIONARY:
		var ups_d: Dictionary = ups as Dictionary
		_check(int(ups_d.get("suit_plating", 0)) == 1, "upgrades.suit_plating == 1")
		_check(int(ups_d.get("flashlight_overcharge", 0)) == 2, "upgrades.flashlight_overcharge == 2")
	var players: Variant = loaded.get("players", {})
	_check(typeof(players) == TYPE_DICTIONARY, "players is a dictionary")
	if typeof(players) == TYPE_DICTIONARY:
		var players_d: Dictionary = players as Dictionary
		_check(players_d.size() == 2, "two players restored")
		var pa_v: Variant = players_d.get("uuid_alpha", {})
		_check(typeof(pa_v) == TYPE_DICTIONARY, "players.uuid_alpha is a dictionary")
		if typeof(pa_v) == TYPE_DICTIONARY:
			var pa: Dictionary = pa_v as Dictionary
			_check(str(pa.get("name", "")) == "Operator One", "player name round-trips")
			_check(absf(float(pa.get("health", 0.0)) - 87.5) < 0.01, "player health round-trips")
			_check(absf(float(pa.get("battery", 0.0)) - 61.25) < 0.01, "player battery round-trips")
			var inv_v: Variant = pa.get("inventory", [])
			_check(typeof(inv_v) == TYPE_ARRAY, "player inventory is an array")
			if typeof(inv_v) == TYPE_ARRAY:
				var inv: Array = inv_v as Array
				_check(inv.size() == 4, "inventory keeps 4 slots")
				if inv.size() == 4:
					_check(inv[1] == null, "empty inventory slot stays null")
					_check(typeof(inv[2]) == TYPE_DICTIONARY, "inventory[2] is a dictionary")
					if typeof(inv[2]) == TYPE_DICTIONARY:
						var slot2: Dictionary = inv[2] as Dictionary
						_check(str(slot2.get("id", "")) == "battery_pack", "inventory[2].id round-trips")
						_check(int(slot2.get("count", 0)) == 2, "inventory[2].count round-trips")

	# Pretty-printed JSON check.
	var f: FileAccess = FileAccess.open(sm.slot_path(TEST_SLOT), FileAccess.READ)
	if f != null:
		var raw: String = f.get_as_text()
		f.close()
		_check(raw.contains("\n") and raw.contains("\t"), "file is pretty-printed JSON (newlines + tabs)")
	else:
		_check(false, "could not reopen slot file for raw check")


func _test_overwrite() -> void:
	print("[test_ui_save] overwrite existing slot")
	var sm = _autoload_node("SaveManager")
	if sm == null:
		return
	var second: Dictionary = {
		"seed": 42,
		"floor_depth": 5,
		"research": 7,
		"scrap": 3,
		"saved_at": "2026-01-01T00:00:00",
		"players": {"u1": {"peer_id": 1, "name": "Solo", "inventory": [null, null, null, null], "health": 50.0, "battery": 100.0}},
	}
	_check(sm.save_run(TEST_SLOT, second) == true, "second save_run(3) overwrites existing file")
	var loaded: Dictionary = sm.load_run(TEST_SLOT)
	_check(int(loaded.get("seed", 0)) == 42, "overwritten seed == 42")
	_check(int(loaded.get("floor_depth", 0)) == 5, "overwritten floor_depth == 5")
	_check(int(loaded.get("research", 0)) == 7, "overwritten research == 7")
	_check(str(loaded.get("saved_at", "")) == "2026-01-01T00:00:00", "caller-supplied saved_at preserved")
	_check(int(loaded.get("version", 0)) == 1, "version still added on overwrite")
	_check(not FileAccess.file_exists(sm.slot_path(TEST_SLOT) + ".tmp"), "no .tmp file left after overwrite")


func _test_list_saves() -> void:
	print("[test_ui_save] list_saves")
	var sm = _autoload_node("SaveManager")
	if sm == null:
		return
	var state: Dictionary = {
		"seed": 777,
		"floor_depth": 3,
		"research": 99,
		"scrap": 12,
		"saved_at": "2026-12-26T12:00:00",
		"players": {
			"a": {"peer_id": 1, "name": "A", "inventory": [], "health": 100.0, "battery": 100.0},
			"b": {"peer_id": 2, "name": "B", "inventory": [], "health": 80.0, "battery": 70.0},
		},
	}
	sm.save_run(TEST_SLOT, state)
	var listed = sm.list_saves()
	_check(typeof(listed) == TYPE_ARRAY, "list_saves() returns an Array")
	if typeof(listed) != TYPE_ARRAY:
		return
	var arr: Array = listed as Array
	_check(arr.size() == 3, "list_saves() returns 3 entries")
	var expected_slots: Array[int] = [1, 2, 3]
	for i in range(mini(arr.size(), 3)):
		_check(typeof(arr[i]) == TYPE_DICTIONARY, "list_saves()[%d] is a dictionary" % i)
		if typeof(arr[i]) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = arr[i] as Dictionary
		_check(int(entry.get("slot", -1)) == expected_slots[i], "entry %d has slot == %d" % [i, expected_slots[i]])
		for key in ["slot", "exists", "floor_depth", "seed", "saved_at", "players", "research"]:
			_check(entry.has(key), "entry %d has key '%s'" % [i, key])
	var s3_v: Variant = arr[2] if arr.size() >= 3 else null
	if typeof(s3_v) == TYPE_DICTIONARY:
		var s3: Dictionary = s3_v as Dictionary
		_check(bool(s3.get("exists", false)) == true, "slot 3 entry exists == true")
		_check(int(s3.get("floor_depth", 0)) == 3, "slot 3 floor_depth == 3")
		_check(int(s3.get("seed", 0)) == 777, "slot 3 seed == 777")
		_check(int(s3.get("players", 0)) == 2, "slot 3 players == 2")
		_check(int(s3.get("research", 0)) == 99, "slot 3 research == 99")
		_check(str(s3.get("saved_at", "")) == "2026-12-26T12:00:00", "slot 3 saved_at matches")
		_check(not s3.has("error"), "slot 3 entry has no error key")
	else:
		_check(false, "slot 3 entry present in list_saves()")


func _test_corrupt_and_non_dict() -> void:
	print("[test_ui_save] corrupt files never crash")
	var sm = _autoload_node("SaveManager")
	if sm == null:
		return
	var path: String = sm.slot_path(TEST_SLOT)

	# Truncated garbage JSON.
	_write_raw(path, "{ this is not valid json !!")
	var loaded: Dictionary = sm.load_run(TEST_SLOT)
	_check(loaded.is_empty(), "load_run(3) == {} on invalid JSON")
	var listed = sm.list_saves()
	if typeof(listed) == TYPE_ARRAY and (listed as Array).size() >= 3:
		var e3: Dictionary = (listed as Array)[2] as Dictionary
		_check(bool(e3.get("exists", true)) == false, "list_saves(): corrupt slot reports exists == false")
		_check(e3.has("error"), "list_saves(): corrupt slot reports an error")
		_check(int(e3.get("slot", 0)) == TEST_SLOT, "list_saves(): corrupt entry keeps its slot number")
	else:
		_check(false, "list_saves() still returns 3 entries with corrupt slot")

	# Empty file.
	_write_raw(path, "")
	_check(sm.load_run(TEST_SLOT).is_empty(), "load_run(3) == {} on empty file")

	# Valid JSON, wrong root type.
	_write_raw(path, "[1, 2, 3]")
	_check(sm.load_run(TEST_SLOT).is_empty(), "load_run(3) == {} on JSON array root")
	listed = sm.list_saves()
	if typeof(listed) == TYPE_ARRAY and (listed as Array).size() >= 3:
		var e3b: Dictionary = (listed as Array)[2] as Dictionary
		_check(bool(e3b.get("exists", true)) == false, "list_saves(): non-dict root reports exists == false")
		_check(e3b.has("error"), "list_saves(): non-dict root reports an error")
	_write_raw(path, "null")
	_check(sm.load_run(TEST_SLOT).is_empty(), "load_run(3) == {} on JSON null root")
	_write_raw(path, "\"just a string\"")
	_check(sm.load_run(TEST_SLOT).is_empty(), "load_run(3) == {} on JSON string root")

	# Valid JSON object with missing fields still loads and lists with defaults.
	_write_raw(path, "{\"seed\": 5}")
	loaded = sm.load_run(TEST_SLOT)
	_check(int(loaded.get("seed", 0)) == 5, "sparse JSON object still loads")
	listed = sm.list_saves()
	if typeof(listed) == TYPE_ARRAY and (listed as Array).size() >= 3:
		var e3c: Dictionary = (listed as Array)[2] as Dictionary
		_check(bool(e3c.get("exists", false)) == true, "list_saves(): sparse valid object exists == true")
		_check(int(e3c.get("floor_depth", -1)) == 0, "list_saves(): missing floor_depth defaults to 0")
		_check(int(e3c.get("players", -1)) == 0, "list_saves(): missing players defaults to 0")
		_check(str(e3c.get("saved_at", "x")) == "", "list_saves(): missing saved_at defaults to empty string")

	# A corrupt file can be replaced by a valid save (temp + rename recovery).
	_check(sm.save_run(TEST_SLOT, _sample_state()) == true, "save_run(3) recovers a corrupt slot")
	var recovered: Dictionary = sm.load_run(TEST_SLOT)
	_check(int(recovered.get("seed", 0)) == 123456789, "recovered save loads correctly")


func _test_delete_and_cleanup() -> void:
	print("[test_ui_save] delete_save + cleanup")
	var sm = _autoload_node("SaveManager")
	if sm == null:
		return
	_check(sm.has_save(TEST_SLOT) == true, "slot 3 exists before delete")
	_check(sm.delete_save(TEST_SLOT) == true, "delete_save(3) returns true")
	_check(sm.has_save(TEST_SLOT) == false, "has_save(3) is false after delete")
	_check(sm.load_run(TEST_SLOT).is_empty(), "load_run(3) == {} after delete")
	var listed = sm.list_saves()
	if typeof(listed) == TYPE_ARRAY and (listed as Array).size() >= 3:
		var e3: Dictionary = (listed as Array)[2] as Dictionary
		_check(bool(e3.get("exists", true)) == false, "list_saves(): slot 3 exists == false after delete")
		_check(not e3.has("error"), "list_saves(): deleted slot is not flagged as an error")
	_check(sm.delete_save(TEST_SLOT) == true, "delete_save(3) on missing slot is a harmless no-op")
	# Final cleanup: make sure the test slot file and any temp file are gone.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(sm.slot_path(TEST_SLOT) + ".tmp"))
	sm.delete_save(TEST_SLOT)
	_check(not FileAccess.file_exists(sm.slot_path(TEST_SLOT)), "slot 3 file cleaned up after tests")


# ---------------------------------------------------------------------------
# Bestiary + Field Manual
# ---------------------------------------------------------------------------

func _test_bestiary_scan() -> void:
	print("[test_ui_save] Bestiary auto-discovery")
	var bestiary_script: Script = load("res://scripts/ui/bestiary.gd") as Script
	_check(bestiary_script != null, "bestiary.gd loads")
	if bestiary_script == null:
		return
	_check(bestiary_script.has_method("scan_entries"), "Bestiary.scan_entries is callable")
	var entries_v: Variant = bestiary_script.call("scan_entries")
	_check(typeof(entries_v) == TYPE_ARRAY, "scan_entries() returns an Array")
	if typeof(entries_v) != TYPE_ARRAY:
		return
	var entries: Array = entries_v as Array
	print("  [info] Bestiary discovered %d entries" % entries.size())
	var last_rank: int = -1
	var last_name: String = ""
	var seen_classes: Dictionary = {}
	var order_ok: bool = true
	var sorted_ok: bool = true
	var shape_ok: bool = true
	var dup_ok: bool = true
	for e_v in entries:
		if typeof(e_v) != TYPE_DICTIONARY:
			shape_ok = false
			continue
		var e: Dictionary = e_v as Dictionary
		var cat: String = str(e.get("category", ""))
		var rank: int = 0 if cat == "enemy" else (1 if cat == "trap" else 99)
		if rank == 99:
			shape_ok = false
		if rank < last_rank:
			order_ok = false
		var nm: String = str(e.get("name", ""))
		var lname: String = nm.to_lower()
		if nm == "":
			shape_ok = false
		if rank == last_rank and lname < last_name:
			sorted_ok = false
		last_rank = rank
		last_name = lname
		var lore_v: Variant = e.get("lore", null)
		if typeof(lore_v) != TYPE_STRING or str(lore_v) == "":
			shape_ok = false
		var tips_v: Variant = e.get("survival_tips", null)
		if typeof(tips_v) != TYPE_ARRAY:
			shape_ok = false
		else:
			for tip in (tips_v as Array):
				if typeof(tip) != TYPE_STRING or str(tip) == "":
					shape_ok = false
		var cls: String = str(e.get("class", ""))
		if cls == "" or seen_classes.has(cls):
			dup_ok = false
		seen_classes[cls] = true
		var sp: String = str(e.get("script_path", ""))
		if sp == "" or not ResourceLoader.exists(sp):
			shape_ok = false
	_check(shape_ok, "every entry has category/name/lore/survival_tips/class/script_path")
	_check(dup_ok, "no duplicate class entries")
	_check(order_ok, "entries sorted enemies first, then traps")
	_check(sorted_ok, "entries alphabetical within each category")

	# Determinism: a second scan returns the same class list.
	var entries2_v: Variant = bestiary_script.call("scan_entries")
	var same: bool = typeof(entries2_v) == TYPE_ARRAY and (entries2_v as Array).size() == entries.size()
	if same and typeof(entries2_v) == TYPE_ARRAY:
		var e2: Array = entries2_v as Array
		for i in range(entries.size()):
			var a: Dictionary = entries[i] as Dictionary
			var b: Dictionary = e2[i] as Dictionary
			if str(a.get("class", "")) != str(b.get("class", "")):
				same = false
				break
	_check(same, "scan_entries() is deterministic across calls")

	# count_entries / scan_by_category helpers agree with scan_entries.
	if bestiary_script.has_method("count_entries"):
		var counts_v: Variant = bestiary_script.call("count_entries")
		if typeof(counts_v) == TYPE_DICTIONARY:
			var counts: Dictionary = counts_v as Dictionary
			_check(int(counts.get("total", -1)) == entries.size(), "count_entries().total matches scan_entries().size()")
			var enemies: int = 0
			var traps: int = 0
			for e_v in entries:
				var cat_c: String = str((e_v as Dictionary).get("category", ""))
				if cat_c == "enemy":
					enemies += 1
				elif cat_c == "trap":
					traps += 1
			_check(int(counts.get("enemy", -1)) == enemies, "count_entries().enemy matches")
			_check(int(counts.get("trap", -1)) == traps, "count_entries().trap matches")


func _test_field_manual_panel() -> void:
	print("[test_ui_save] FieldManualPanel")
	var panel_script: Script = load("res://scripts/ui/field_manual.gd") as Script
	_check(panel_script != null, "field_manual.gd loads")
	if panel_script == null:
		return
	var inst: Variant = panel_script.new()
	_check(inst is Control, "FieldManualPanel extends Control")
	if not (inst is Control):
		return
	var panel: Control = inst as Control
	# Built and refreshed off-tree first (works without entering the SceneTree).
	panel.call("refresh")
	_check(panel.has_method("refresh"), "FieldManualPanel.refresh exists")
	_check(panel.has_method("set_filter"), "FieldManualPanel.set_filter exists")
	panel.call("set_filter", "enemy")
	_check(str(panel.call("get_filter")) == "enemy", "filter switched to enemy")
	panel.call("set_filter", "trap")
	_check(str(panel.call("get_filter")) == "trap", "filter switched to trap")
	panel.call("set_filter", "all")
	_check(str(panel.call("get_filter")) == "all", "filter switched back to all")
	panel.call("set_filter", "bogus_filter")
	_check(str(panel.call("get_filter")) == "all", "unknown filter falls back to all")
	var entries_v: Variant = panel.call("get_entries")
	_check(typeof(entries_v) == TYPE_ARRAY, "get_entries() returns the scanned entries")
	var card_count: int = _count_entry_cards(panel)
	var entry_count: int = (entries_v as Array).size()
	_check(card_count == entry_count, "FieldManualPanel built one card per discovered entry (%d cards / %d entries)" % [card_count, entry_count])
	panel.free()


func _count_entry_cards(panel: Control) -> int:
	# Entry cards are direct PanelContainer children of EntryList that hold a Label named "Lore".
	var list: Node = panel.find_child("EntryList", true, false)
	if list == null:
		return 0
	var count: int = 0
	for ch in list.get_children():
		if ch is PanelContainer and ch.find_child("Lore", true, false) != null:
			count += 1
	return count


# ---------------------------------------------------------------------------
# Scene smoke tests (async): MainMenu, HostSettingsUI, HUD
# ---------------------------------------------------------------------------

func _run_scene_smoke() -> void:
	print("[test_ui_save] Scene smoke (MainMenu / HostSettingsUI / HUD)")
	var gs: Node = _autoload_node("GameSession")
	_check(gs != null, "GameSession autoload exists")

	# --- Main menu ---
	var menu_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	_check(menu_script != null, "main_menu.gd loads")
	if menu_script != null:
		var menu_v: Variant = menu_script.new()
		if menu_v is Control:
			var menu: Control = menu_v as Control
			menu.name = "TestMainMenu"
			root.add_child(menu)
			await process_frame
			_check(menu.is_inside_tree(), "MainMenu runs _ready() without errors")
			var callsign: LineEdit = menu.find_child("CallsignEdit", true, false) as LineEdit
			_check(callsign != null, "MainMenu has CallsignEdit")
			if callsign != null:
				_check(callsign.text != "", "callsign is prefilled (non-empty)")
				_check(callsign.max_length == 20, "callsign max_length is 20")
			var host_btn: Button = menu.find_child("HostButton", true, false) as Button
			var join_btn: Button = menu.find_child("JoinButton", true, false) as Button
			var settings_btn: Button = menu.find_child("HostSettingsButton", true, false) as Button
			_check(host_btn != null, "MainMenu has HostButton")
			_check(join_btn != null, "MainMenu has JoinButton")
			_check(settings_btn != null, "MainMenu has HostSettingsButton")
			var ip_edit: LineEdit = menu.find_child("JoinIpEdit", true, false) as LineEdit
			var port_edit: LineEdit = menu.find_child("JoinPortEdit", true, false) as LineEdit
			_check(ip_edit != null and ip_edit.text == "127.0.0.1", "Join IP defaults to 127.0.0.1")
			_check(port_edit != null and port_edit.text == "8910", "Join port defaults to 8910")
			var host_port: SpinBox = menu.find_child("HostPortSpin", true, false) as SpinBox
			_check(host_port != null and int(host_port.value) == 8910, "Host port defaults to 8910")

			# Host settings modal open/close (does not save).
			if settings_btn != null:
				settings_btn.pressed.emit()
				await process_frame
				var modal_v: Variant = menu.find_child("HostSettingsUI", true, false)
				_check(modal_v != null and modal_v is Control, "HostSettingsButton lazily creates HostSettingsUI")
				if modal_v != null and modal_v is Control:
					var modal: Control = modal_v as Control
					_check(modal.visible, "HostSettingsUI is visible after open")
					_check(str(modal.call("is_open")) == "true" or bool(modal.call("is_open")) == true, "HostSettingsUI.is_open() is true")
					if gs != null:
						var blocked_v: Variant = gs.call("is_ui_blocked")
						_check(typeof(blocked_v) == TYPE_BOOL and bool(blocked_v), "opening HostSettingsUI pushes a UI block")
					var modal_script: Script = modal.get_script() as Script
					var modal_consts: Dictionary = modal_script.get_script_constant_map() if modal_script != null else {}
					var defaults_v: Variant = modal_consts.get("DEFAULT_SETTINGS", null)
					_check(typeof(defaults_v) == TYPE_DICTIONARY, "HostSettingsUI declares DEFAULT_SETTINGS")
					if typeof(defaults_v) == TYPE_DICTIONARY:
						_check(_ui_defaults_match(defaults_v as Dictionary), "HostSettingsUI defaults match the AIDirector contract (model, local_http, 127.0.0.1:8000, toggles, 11 s)")
					var patch_v: Variant = modal.call("collect_patch")
					_check(typeof(patch_v) == TYPE_DICTIONARY, "HostSettingsUI.collect_patch() returns a dictionary")
					if typeof(patch_v) == TYPE_DICTIONARY and typeof(defaults_v) == TYPE_DICTIONARY:
						_check(_fields_reflect_live_settings(patch_v as Dictionary, defaults_v as Dictionary), "HostSettingsUI fields reflect AIDirector.get_settings() (independent of saved config)")
					modal.call("close_panel")
					await process_frame
					_check(not modal.visible, "HostSettingsUI hidden after close_panel()")
					if gs != null:
						var blocked2_v: Variant = gs.call("is_ui_blocked")
						_check(typeof(blocked2_v) == TYPE_BOOL and not bool(blocked2_v), "closing HostSettingsUI pops its UI block")
					# Re-open + close twice to confirm block counting stays balanced.
					modal.call("open_panel")
					await process_frame
					modal.call("open_panel")
					await process_frame
					modal.call("close_panel")
					await process_frame
					if gs != null:
						var blocked3_v: Variant = gs.call("is_ui_blocked")
						_check(typeof(blocked3_v) == TYPE_BOOL and not bool(blocked3_v), "duplicate open_panel() does not leak UI blocks")
			root.remove_child(menu)
			menu.free()
		else:
			_check(false, "main_menu.gd instance is a Control")
			if menu_v is Node:
				(menu_v as Node).free()

	# --- FieldManualPanel in the live tree ---
	var panel_script: Script = load("res://scripts/ui/field_manual.gd") as Script
	if panel_script != null:
		var panel_v: Variant = panel_script.new()
		if panel_v is Control:
			var panel: Control = panel_v as Control
			panel.name = "TestFieldManual"
			root.add_child(panel)
			await process_frame
			_check(panel.is_inside_tree(), "FieldManualPanel runs _ready() inside the SceneTree")
			var intro_v: Variant = panel.find_child("EntryList", true, false)
			_check(intro_v is VBoxContainer, "FieldManualPanel builds its scrollable entry list")
			panel.queue_free()
			await process_frame
		elif panel_v is Node:
			(panel_v as Node).free()

	# --- HUD ---
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	_check(hud_script != null, "hud.gd loads")
	if hud_script != null:
		var hud_v: Variant = hud_script.new()
		if hud_v is CanvasLayer:
			var hud: CanvasLayer = hud_v as CanvasLayer
			hud.name = "TestHUD"
			root.add_child(hud)
			await process_frame
			await process_frame
			_check(hud.is_inside_tree(), "HUD runs _ready() without errors")
			_check(hud.is_in_group("hud"), "HUD joins group 'hud'")
			_check(hud.has_method("apply_hallucination"), "HUD.apply_hallucination exists")
			_check(hud.has_method("show_subtitle"), "HUD.show_subtitle exists")
			_check(hud.has_method("post_notification"), "HUD.post_notification exists")
			_check(hud.has_method("flash_damage"), "HUD.flash_damage exists")
			hud.call("apply_hallucination", 2.0)
			hud.call("show_subtitle", "Mimic", "Operator? Is that you?", 1.5)
			hud.call("show_subtitle", "Radio", "Static clears for a second.", 1.0)
			hud.call("post_notification", "Test notification")
			hud.call("flash_damage")
			await process_frame
			await process_frame
			var hall_v: Variant = hud.get_node_or_null("HUDRoot/HallucinationOverlay")
			_check(hall_v is ColorRect and (hall_v as ColorRect).visible, "hallucination overlay becomes visible after apply_hallucination()")
			var sub_v: Variant = hud.get_node_or_null("HUDRoot/BottomCenter/SubtitlePanel")
			_check(sub_v is PanelContainer and (sub_v as PanelContainer).visible, "subtitle panel visible after show_subtitle()")
			var notif_v: Variant = hud.get_node_or_null("HUDRoot/Notifications")
			_check(notif_v is VBoxContainer and (notif_v as VBoxContainer).get_child_count() == 1, "notification added to stack")
			var hotbar_v: Variant = hud.get_node_or_null("HUDRoot/BottomCenter/Hotbar")
			_check(hotbar_v is HBoxContainer and (hotbar_v as HBoxContainer).get_child_count() == 4, "hotbar has 4 slots")
			_check(bool(hud.call("is_pause_open")) == false, "pause overlay starts closed")
			hud.queue_free()
			await process_frame
		else:
			_check(false, "hud.gd instance is a CanvasLayer")
			if hud_v is Node:
				(hud_v as Node).free()


func _ui_defaults_match(defaults: Dictionary) -> bool:
	if str(defaults.get("llm_model", "")) != "deepseek-v4.1-flash":
		return false
	if str(defaults.get("tts_provider", "")) != "local_http":
		return false
	if str(defaults.get("tts_url", "")) != "http://127.0.0.1:8000":
		return false
	if str(defaults.get("tts_model", "")) != "f5-tts":
		return false
	if bool(defaults.get("director_enabled", false)) != true:
		return false
	if bool(defaults.get("whisper_enabled", false)) != true:
		return false
	if bool(defaults.get("llm_enabled", false)) != true:
		return false
	if absf(float(defaults.get("director_interval_sec", 0.0)) - 11.0) > 0.001:
		return false
	return true


## Compares the modal's collected fields with AIDirector.get_settings() merged over
## the UI defaults, so the check passes regardless of any saved user://host_settings.cfg.
func _fields_reflect_live_settings(patch: Dictionary, defaults: Dictionary) -> bool:
	var merged: Dictionary = defaults.duplicate(true)
	var ai: Node = _autoload_node("AIDirector")
	if ai != null and ai.has_method("get_settings"):
		var live_v: Variant = ai.call("get_settings")
		if typeof(live_v) == TYPE_DICTIONARY:
			var live: Dictionary = live_v as Dictionary
			for key_v in live.keys():
				merged[str(key_v)] = live[key_v]
	var string_keys: Array[String] = [
		"cloudflare_account_id", "cloudflare_api_token", "llm_endpoint_url", "llm_api_key",
		"llm_model", "tts_url", "tts_api_key", "tts_model", "tts_provider",
	]
	for key in string_keys:
		if str(patch.get(key, "<missing>")) != str(merged.get(key, "<none>")).strip_edges():
			print("  [info] field mismatch for %s: modal='%s' live='%s'" % [key, str(patch.get(key, "")), str(merged.get(key, ""))])
			return false
	for key in ["director_enabled", "whisper_enabled", "llm_enabled"]:
		if bool(patch.get(key, not bool(merged.get(key, false)))) != bool(merged.get(key, false)):
			print("  [info] toggle mismatch for %s" % key)
			return false
	if absf(float(patch.get("director_interval_sec", -1.0)) - clampf(float(merged.get("director_interval_sec", 0.0)), 3.0, 180.0)) > 0.001:
		return false
	return true
