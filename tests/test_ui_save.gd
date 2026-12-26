extends SceneTree
## UI / save-system tests (UIAndSaveSystemAgent).
## Standalone:  godot --headless --path . -s res://tests/test_ui_save.gd
## Callable:    load("res://tests/test_ui_save.gd").new().run_all()  (sync suite)
## The sync suite only touches save slot 3 (slots 1 and 2 are never modified).
## Scene smoke tests instantiate MainMenu / HostSettingsUI / HUD / FieldManualPanel
## and never write host settings.
##
## Milestone 2 probes (async, part of the standalone run) exercise the real HubUI /
## AirlockUI / PauseMenu against a live host session: every hub terminal, every
## airlock terminal, the UI-block accounting, Esc handling, a full solo loop
## (hub -> descent -> facility_request_airlock -> ready countdown -> host override
## -> pause leave) and Load Saved Run from slot 3. Profile, save slot 3 and audio
## preferences are snapshotted and restored afterwards; slots 1 and 2 are never written.

const TEST_SLOT := 3

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _suite_done: bool = false


func _initialize() -> void:
	# Watchdog: a runtime error inside an awaited probe would otherwise leave the tree running.
	create_timer(95.0).timeout.connect(func() -> void:
		if not _suite_done:
			print("test_ui_save: WATCHDOG TIMEOUT — aborting")
			quit(4)
	)
	_run_sync_suite()
	await _run_scene_smoke()
	await _run_m2_probes()
	_suite_done = true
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
					# M3: saved-configuration status badges (pure local reads, no network requests).
					var wl: Label = _find(modal, "WhisperStatusLabel") as Label
					var ll: Label = _find(modal, "LlmStatusLabel") as Label
					var tl: Label = _find(modal, "TtsStatusLabel") as Label
					_check(wl != null and ll != null and tl != null, "M3 settings: Whisper / LLM / TTS status badges present")
					if wl != null and ll != null and tl != null:
						var ai_node: Node = _autoload_node("AIDirector")
						var whisper_live: bool = false
						var llm_live: bool = false
						if ai_node != null and ai_node.has_method("is_whisper_configured"):
							whisper_live = bool(ai_node.call("is_whisper_configured"))
						if ai_node != null and ai_node.has_method("is_llm_configured"):
							llm_live = bool(ai_node.call("is_llm_configured"))
						var whisper_expect: String = "WHISPER CONFIGURED" if whisper_live else "WHISPER NOT CONFIGURED"
						_check(wl.text == whisper_expect or wl.text == "WHISPER SAVED · DISABLED", "M3 settings: Whisper badge matches AIDirector.is_whisper_configured() ('%s')" % wl.text)
						var llm_match: bool = (ll.text == "LLM CONFIGURED") if llm_live else (ll.text == "LLM NOT CONFIGURED · HEURISTIC")
						_check(llm_match or ll.text == "DIRECTOR DISABLED" or ll.text == "LLM SAVED · HEURISTIC MODE", "M3 settings: LLM badge matches AIDirector.is_llm_configured() ('%s')" % ll.text)
						_check(tl.text.begins_with("TTS "), "M3 settings: TTS badge populated ('%s')" % tl.text)
						_check(_find(modal, "WhisperStatusBadge") is PanelContainer and _find(modal, "LlmStatusBadge") is PanelContainer and _find(modal, "TtsStatusBadge") is PanelContainer, "M3 settings: status badges are styled panels")
						_check(_label_text(modal, "StatusNote") == "SAVED CONFIGURATION", "M3 settings: badges labelled as saved configuration")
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


# ===========================================================================
# Milestone 2 probes: HubUI / AirlockUI / PauseMenu + real host solo loop
# ===========================================================================

func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _frames(count: int = 2) -> void:
	for _i in range(count):
		await process_frame


## Pushes a real Escape key press through the viewport (matches both ui_cancel and pause).
func _push_escape() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	root.push_input(ev)
	await _frames(2)


func _find(ui: Node, node_name: String) -> Node:
	if ui == null or not is_instance_valid(ui):
		return null
	return ui.find_child(node_name, true, false)


func _press(ui: Node, button_name: String) -> bool:
	var b: Button = _find(ui, button_name) as Button
	if b == null:
		return false
	b.pressed.emit()
	return true


func _label_text(ui: Node, label_name: String) -> String:
	var l: Label = _find(ui, label_name) as Label
	if l == null:
		return "<missing:%s>" % label_name
	return l.text


func _btn_text(ui: Node, button_name: String) -> String:
	var b: Button = _find(ui, button_name) as Button
	if b == null:
		return "<missing:%s>" % button_name
	return b.text


func _btn_disabled(ui: Node, button_name: String) -> bool:
	var b: Button = _find(ui, button_name) as Button
	if b == null:
		return true
	return b.disabled


func _collect_labels(node: Node) -> String:
	if node == null or not is_instance_valid(node):
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for l in node.find_children("*", "Label", true, false):
		parts.append((l as Label).text)
	return " | ".join(parts)


func _block_count(gs: Node) -> int:
	return int(gs.get("_ui_block_count"))


func _frame_height_limit() -> float:
	# Headless builds use enlarged fallback-font metrics (roughly 2.2x line height), so wrapped
	# text measures taller than in the real 1280x720 window. A windowed run measures every modal
	# at 361-650 px tall; allow for the headless inflation only when running headless.
	return 2200.0 if DisplayServer.get_name() == "headless" else 720.0


func _wait_for_scene(gs: Node, scene_id: String, ui_group: String = "", timeout: float = 8.0) -> bool:
	var waited: float = 0.0
	while waited < timeout:
		var ok: bool = str(gs.get("scene_id")) == scene_id
		if ok and scene_id == "main_menu":
			ok = current_scene != null
		elif ok:
			ok = gs.get("local_player") != null and gs.get("current_scene_root") != null
			if ok and ui_group != "":
				var ui: Node = gs.get_node_or_null("SceneUI")
				ok = ui != null and ui.is_in_group(ui_group)
		if ok:
			return true
		await create_timer(0.1).timeout
		waited += 0.1
	return false


func _run_m2_probes() -> void:
	print("[test_ui_save] M2 probes (HubUI / AirlockUI / PauseMenu / host solo loop)")
	var gs: Node = _autoload_node("GameSession")
	var nm: Node = _autoload_node("NetworkManager")
	var vs: Node = _autoload_node("VoiceService")
	var sm: Node = _autoload_node("SaveManager")
	if gs == null or nm == null or vs == null or sm == null:
		_check(false, "M2 probes require the GameSession / NetworkManager / VoiceService / SaveManager autoloads")
		return
	_check(ResourceLoader.exists("res://scripts/ui/hub_ui.gd"), "M2: scripts/ui/hub_ui.gd exists")
	_check(ResourceLoader.exists("res://scripts/ui/airlock_ui.gd"), "M2: scripts/ui/airlock_ui.gd exists")
	_check(ResourceLoader.exists("res://scripts/ui/pause_menu.gd"), "M2: scripts/ui/pause_menu.gd exists")

	# --- Snapshot everything the probes may mutate (profile, save slot 3, audio prefs) ---
	var slot_path: String = str(sm.call("slot_path", TEST_SLOT))
	var slot_had: bool = FileAccess.file_exists(slot_path)
	var slot_backup: String = FileAccess.get_file_as_string(slot_path) if slot_had else ""
	var prof_path: String = "user://profile.cfg"
	var prof_had: bool = FileAccess.file_exists(prof_path)
	var prof_backup: String = FileAccess.get_file_as_string(prof_path) if prof_had else ""
	nm.call("get_profile")
	var prof_mem: Dictionary = {}
	var pv: Variant = nm.get("profile")
	if typeof(pv) == TYPE_DICTIONARY:
		prof_mem = (pv as Dictionary).duplicate(true)
	var vad_orig: float = float(vs.get("vad_threshold_db"))
	var dev_orig: String = str(vs.get("input_device_name"))
	# Start from a clean test slot even if an earlier interrupted run left something behind.
	sm.call("delete_save", TEST_SLOT)

	# =====================================================================
	# Phase A: fresh lobby -> hub terminals -> start descent -> airlock -> override -> pause leave
	# =====================================================================
	var ok_host: bool = bool(gs.call("host_fresh_lobby", 18931))
	_check(ok_host, "M2: host_fresh_lobby(18931) starts the lobby")
	var hub_ready: bool = await _wait_for_scene(gs, "hub", "hub_ui")
	await _frames(3)
	_check(hub_ready, "M2: hub scene loaded with HubUI (group 'hub_ui') and local player")
	var ui: Node = gs.get_node_or_null("SceneUI")
	_check(ui != null and ui is CanvasLayer and (ui as CanvasLayer).layer == 20, "M2: HubUI is a CanvasLayer on layer 20")
	if ui == null:
		return
	var hud: Node = gs.get_node_or_null("HUD")
	_check(hud != null and hud.is_in_group("hud"), "M2: HUD present alongside HubUI")
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2: HubUI starts closed with 0 UI blocks")
	_check(not bool(ui.call("open_terminal", "warp_core")), "M2: open_terminal('warp_core') returns false")
	await _frames(1)
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2: unknown terminal opens nothing and adds no UI block")
	var notif_box: Node = _find(hud, "Notifications")
	_check(notif_box != null and notif_box.get_child_count() >= 1, "M2: unknown terminal posts a notification")

	# --- Every hub terminal: open via GameSession.request_terminal, check block, close via Esc ---
	var hub_terminals: Array[String] = ["mic_calibration", "locker", "meta_progression", "field_manual", "descent_elevator"]
	for t in hub_terminals:
		gs.call("request_terminal", t, gs.get("local_player"))
		await _frames(2)
		var is_open: bool = bool(ui.call("is_modal_open"))
		var t_open: String = str(ui.call("get_open_terminal_type"))
		_check(is_open and t_open == t, "M2 hub: request_terminal('%s') opens the HubUI modal" % t)
		_check(_block_count(gs) == 1 and bool(gs.call("is_ui_blocked")), "M2 hub: '%s' holds exactly one UI block (count=%d)" % [t, _block_count(gs)])
		var title_txt: String = _label_text(ui, "ModalTitle")
		_check(title_txt != "" and not title_txt.begins_with("<missing"), "M2 hub: '%s' modal has a title ('%s')" % [t, title_txt])
		var frame: Control = ui.call("get_modal_frame") as Control
		if frame != null:
			var fs: Vector2 = frame.size
			_check(frame.visible and fs.x > 600.0 and fs.x <= 1280.0 and fs.y > 100.0 and fs.y <= _frame_height_limit(), "M2 hub: '%s' modal frame is laid out and fits the 1280 screen (%.0fx%.0f)" % [t, fs.x, fs.y])
		await _push_escape()
		_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2 hub: Esc closes '%s'; UI block count returns to 0 (count=%d)" % [t, _block_count(gs)])
		_check(not bool(hud.call("is_pause_open")), "M2 hub: the Esc that closed '%s' did not open the pause menu" % t)

	# --- Double-open / switching / Close button / scrim click ---
	ui.call("open_terminal", "locker")
	await _frames(1)
	var second_open: bool = bool(ui.call("open_terminal", "locker"))
	await _frames(1)
	_check(second_open and _block_count(gs) == 1, "M2 hub: repeated open_terminal('locker') keeps exactly one UI block (count=%d)" % _block_count(gs))
	ui.call("open_terminal", "meta_progression")
	await _frames(2)
	_check(str(ui.call("get_open_terminal_type")) == "meta_progression" and _block_count(gs) == 1, "M2 hub: switching terminals keeps exactly one UI block (count=%d)" % _block_count(gs))
	await _press(ui, "ModalCloseButton")
	await _frames(2)
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2 hub: Close button closes the modal and pops the block")
	ui.call("open_terminal", "locker")
	await _frames(2)
	var scrim: Node = _find(ui, "Scrim")
	if scrim != null:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = true
		mb.position = Vector2(6.0, 6.0)
		mb.global_position = Vector2(6.0, 6.0)
		(scrim as Control).gui_input.emit(mb)
	await _frames(2)
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2 hub: clicking the scrim closes the modal and pops the block")

	# --- Mic calibration ---
	await _probe_mic(ui, gs, vs)
	# --- Suit locker ---
	await _probe_locker(ui, gs, nm)
	# --- Meta progression ---
	await _probe_meta(ui, gs, nm)
	# --- Field manual ---
	await _probe_manual(ui, gs)
	# --- Descent elevator modal (slot selection / saved-run listing) ---
	await _probe_elevator(ui, gs, sm)
	# --- M3: HUD radio chip (idle / transmitting / receiving traffic / hidden while dead) ---
	await _probe_hud_radio(hud, gs, vs)

	# --- Host settings embedded from the hub ---
	gs.call("request_terminal", "host_settings", gs.get("local_player"))
	await _frames(3)
	_check(bool(ui.call("has_host_settings_open")), "M2 hub: host terminal embeds HostSettingsUI for the host")
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 1, "M2 hub: HostSettingsUI replaces the HubUI modal block (exactly one block, count=%d)" % _block_count(gs))
	var hs_panel: Node = ui.call("get_host_settings_panel") as Node
	_check(hs_panel != null and hs_panel.visible and _block_count(gs) == 1, "M2 hub: embedded HostSettingsUI is visible with one shared UI block")
	await _push_escape()
	await _frames(2)
	_check(not bool(ui.call("has_host_settings_open")) and _block_count(gs) == 0, "M2 hub: Esc closes the embedded HostSettingsUI and returns block count to 0 (count=%d)" % _block_count(gs))
	# Re-open + close via its Close button.
	gs.call("request_terminal", "host_settings", gs.get("local_player"))
	await _frames(3)
	var hs2: Node = ui.call("get_host_settings_panel") as Node
	_check(hs2 != null and _block_count(gs) == 1, "M2 hub: host settings reopens cleanly")
	if hs2 != null:
		await _press(hs2, "CloseButton")
		await _frames(3)
	_check(not bool(ui.call("has_host_settings_open")) and _block_count(gs) == 0, "M2 hub: Close button on embedded HostSettingsUI returns block count to 0")

	# --- Start New Descent (Slot 3) from the elevator modal ---
	ui.call("open_terminal", "descent_elevator")
	await _frames(2)
	await _press(ui, "SlotButton3")
	await _frames(2)
	_check(int(gs.get("active_slot")) == 3, "M2 loop: elevator selection sets GameSession.active_slot = 3")
	_check(_btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 3", "M2 loop: start button names slot 3 ('%s')" % _btn_text(ui, "StartDescentButton"))
	await _press(ui, "StartDescentButton")
	var in_facility: bool = await _wait_for_scene(gs, "facility", "", 8.0)
	await _frames(3)
	_check(in_facility, "M2 loop: Start New Descent enters the facility")
	_check(str(gs.get("phase")) == "facility" and int(gs.get("floor_depth")) == 1, "M2 loop: facility floor 1 active (phase=%s floor=%d)" % [str(gs.get("phase")), int(gs.get("floor_depth"))])
	_check(int(gs.get("active_slot")) == 3, "M2 loop: active_slot stays 3 so the Airlock autosave targets slot 3")
	_check(_block_count(gs) == 0, "M2 loop: UI block count is 0 after the elevator transition (count=%d)" % _block_count(gs))
	_check(gs.get_node_or_null("SceneUI") == null, "M2 loop: HubUI freed after the transition")
	var hud_f: Node = gs.get_node_or_null("HUD")
	_check(hud_f != null and hud_f.is_in_group("hud"), "M2 loop: fresh HUD created for the facility")
	_check(_label_text(hud_f, "ZoneLabel") == "DESCENT — FLOOR 1", "M2 loop: HUD zone label shows DESCENT — FLOOR 1 ('%s')" % _label_text(hud_f, "ZoneLabel"))

	# --- Force the airlock via GameSession.facility_request_airlock() ---
	gs.call("facility_request_airlock")
	var in_airlock: bool = await _wait_for_scene(gs, "airlock", "airlock_ui", 8.0)
	await _frames(3)
	_check(in_airlock, "M2 loop: facility_request_airlock() enters the Airlock with AirlockUI")
	_check(str(gs.get("phase")) == "airlock" and int(gs.get("floor_depth")) == 1, "M2 loop: airlock floor 1 active")
	var aui: Node = gs.get_node_or_null("SceneUI")
	_check(aui != null and aui is CanvasLayer and (aui as CanvasLayer).layer == 20, "M2 airlock: AirlockUI is a CanvasLayer on layer 20")
	if aui == null:
		return
	var ahud: Node = gs.get_node_or_null("HUD")
	_check(ahud != null and ahud.is_in_group("hud"), "M2 airlock: HUD present alongside AirlockUI")
	_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0, "M2 airlock: no modal open on arrival, block count 0")

	for t2 in ["vending", "ready_check", "host_override"]:
		gs.call("request_terminal", t2, gs.get("local_player"))
		await _frames(2)
		_check(bool(aui.call("is_modal_open")) and str(aui.call("get_open_terminal_type")) == t2, "M2 airlock: request_terminal('%s') opens the AirlockUI modal" % t2)
		_check(_block_count(gs) == 1 and bool(gs.call("is_ui_blocked")), "M2 airlock: '%s' holds exactly one UI block (count=%d)" % [t2, _block_count(gs)])
		var aframe: Control = aui.call("get_modal_frame") as Control
		if aframe != null:
			var afs: Vector2 = aframe.size
			_check(aframe.visible and afs.x > 600.0 and afs.x <= 1280.0 and afs.y > 100.0 and afs.y <= _frame_height_limit(), "M2 airlock: '%s' modal frame is laid out and fits the 1280 screen (%.0fx%.0f)" % [t2, afs.x, afs.y])
		await _push_escape()
		_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0, "M2 airlock: Esc closes '%s'; UI block count returns to 0 (count=%d)" % [t2, _block_count(gs)])
		_check(not bool(ahud.call("is_pause_open")), "M2 airlock: the Esc that closed '%s' did not open the pause menu" % t2)
	_check(not bool(aui.call("open_terminal", "airlock_self_destruct")), "M2 airlock: unknown terminal returns false")
	await _frames(1)
	_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0, "M2 airlock: unknown terminal opens nothing and adds no UI block")

	await _probe_vending(aui, gs)
	await _probe_ready_check(aui, gs)
	await _probe_host_override(aui, gs)

	# --- Pause menu on the new floor, then leave to the main menu ---
	var floor2_ok: bool = str(gs.get("scene_id")) == "facility" and int(gs.get("floor_depth")) == 2 and gs.get("local_player") != null
	_check(floor2_ok, "M2 override: forced descent lands on facility floor 2 with a local player")
	var hud2: Node = gs.get_node_or_null("HUD")
	if hud2 != null and floor2_ok:
		await _probe_pause_menu(hud2, gs, nm)

	# =====================================================================
	# Phase B: second lobby -> Load Saved Run from the elevator (slot 3)
	# =====================================================================
	await _probe_load_saved(gs, nm, sm)

	# =====================================================================
	# Cleanup: restore profile, save slot 3 and audio preferences
	# =====================================================================
	if prof_had:
		var pf: FileAccess = FileAccess.open(prof_path, FileAccess.WRITE)
		if pf != null:
			pf.store_string(prof_backup)
			pf.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prof_path))
	if not prof_mem.is_empty():
		nm.set("profile", prof_mem.duplicate(true))
	if slot_had:
		var sf: FileAccess = FileAccess.open(slot_path, FileAccess.WRITE)
		if sf != null:
			sf.store_string(slot_backup)
			sf.close()
	else:
		sm.call("delete_save", TEST_SLOT)
	vs.set("vad_threshold_db", vad_orig)
	if vs.has_method("set_input_device"):
		vs.call("set_input_device", dev_orig)
	_check(FileAccess.file_exists(slot_path) == slot_had, "M2 cleanup: save slot 3 restored to its pre-probe state")
	var prof_after_v: Variant = nm.get("profile")
	var prof_after: Dictionary = prof_after_v as Dictionary if typeof(prof_after_v) == TYPE_DICTIONARY else {}
	_check(int(prof_after.get("core_data", -1)) == int(prof_mem.get("core_data", -2)), "M2 cleanup: profile Core Data restored (%d)" % int(prof_after.get("core_data", -1)))
	_check(absf(float(vs.get("vad_threshold_db")) - vad_orig) < 0.001, "M2 cleanup: VoiceService.vad_threshold_db restored")

	# =====================================================================
	# Phase C: main menu connection cancel + disconnect message (offline, no state touched)
	# =====================================================================
	await _probe_main_menu_m3(gs, nm)


# ===========================================================================
# M3 probes: HUD radio chip + main menu connection handling
# ===========================================================================

func _probe_hud_radio(hud: Node, gs: Node, vs: Node) -> void:
	print("[test_ui_save] M3 HUD radio chip probe")
	var lp: Node = gs.get("local_player")
	_check(hud.has_method("get_radio_indicator_state") and hud.has_method("get_radio_indicator_text"), "M3 radio: HUD exposes get_radio_indicator_state()/text()")
	await _frames(2)
	# --- Idle "listening" state: local player starts with a Walkie-Talkie ---
	_check(str(hud.call("get_radio_indicator_state")) == "idle", "M3 radio: idle listening chip shown while carrying a Walkie-Talkie (state=%s)" % str(hud.call("get_radio_indicator_state")))
	_check(str(hud.call("get_radio_indicator_text")) == "RADIO READY  ·  HOLD V TO TALK", "M3 radio: idle chip text ('%s')" % str(hud.call("get_radio_indicator_text")))
	var panel: PanelContainer = hud.get_node_or_null("HUDRoot/BottomCenter/RadioPanel") as PanelContainer
	_check(panel != null and panel.visible, "M3 radio: RadioPanel visible in the idle state")
	_check(hud.get_node_or_null("HUDRoot/BottomCenter/RadioPanel/RadioRow/RadioBars") != null, "M3 radio: animated level bars present in the chip")
	# --- Local PTT through the real input action: PlayerController -> VoiceService -> HUD ---
	Input.action_press("radio_transmit")
	await _wait(0.35)
	_check(bool(lp.get("radio_active")) == true, "M3 radio: holding V sets local player.radio_active")
	_check(str(hud.call("get_radio_indicator_state")) == "tx", "M3 radio: chip switches to transmitting while PTT is held (state=%s)" % str(hud.call("get_radio_indicator_state")))
	var tx_txt: String = str(hud.call("get_radio_indicator_text"))
	var mic_ok: bool = bool(vs.get("mic_available"))
	if mic_ok:
		_check(tx_txt == "RADIO TRANSMITTING  ·  LIVE CHANNEL", "M3 radio: transmitting text with a microphone ('%s')" % tx_txt)
	else:
		_check(tx_txt == "RADIO KEYED  ·  NO MICROPHONE", "M3 radio: keyed-without-mic text in headless/no-mic mode ('%s')" % tx_txt)
	Input.action_release("radio_transmit")
	await _wait(0.35)
	_check(bool(lp.get("radio_active")) == false, "M3 radio: releasing V clears local player.radio_active")
	_check(str(hud.call("get_radio_indicator_state")) == "idle", "M3 radio: chip returns to idle/listening after release (state=%s)" % str(hud.call("get_radio_indicator_state")))
	# --- Optional remote / Mimic radio traffic hooks ---
	var activity_signals: Array = hud.get("_radio_activity_signals") as Array
	var activity_methods: Array = hud.get("_radio_activity_methods") as Array
	var activity_props: Array = hud.get("_radio_activity_props") as Array
	var hooks_ok: bool = typeof(hud.get("_radio_activity_signals")) == TYPE_ARRAY and typeof(hud.get("_radio_activity_methods")) == TYPE_ARRAY and typeof(hud.get("_radio_activity_props")) == TYPE_ARRAY
	_check(hooks_ok, "M3 radio: optional VoiceService hook detection ran without errors")
	var stats_hook: bool = bool(hud.get("_radio_has_stats"))
	if vs.has_method("get_voip_stats"):
		_check(stats_hook, "M3 radio: VoiceService.get_voip_stats() counter hook detected for remote radio traffic")
	else:
		_check(not stats_hook, "M3 radio: stats hook absent when VoiceService exposes no get_voip_stats()")
	print("  [info] VoiceService radio-activity hooks: signals=%s methods=%s props=%s stats=%s" % [str(activity_signals), str(activity_methods), str(activity_props), str(stats_hook)])
	# Activity sink accepts the payload shapes an M3 VoiceService might emit.
	hud.call("_on_voice_radio_activity", true, 0.6)
	await _frames(1)
	_check(str(hud.call("get_radio_indicator_state")) == "rx" and str(hud.call("get_radio_indicator_text")) == "RADIO TRAFFIC  ·  RECEIVING", "M3 radio: activity pulse shows 'RADIO TRAFFIC · RECEIVING' (state=%s text='%s')" % [str(hud.call("get_radio_indicator_state")), str(hud.call("get_radio_indicator_text"))])
	hud.call("_on_voice_radio_activity", false)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "idle", "M3 radio: activity off returns the chip to idle")
	hud.call("_on_voice_radio_activity", 0.8)
	await _frames(1)
	_check(str(hud.call("get_radio_indicator_state")) == "rx", "M3 radio: 0..1 level payload counts as active traffic")
	hud.call("_on_voice_radio_activity", {"active": false})
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "idle", "M3 radio: {active: false} clears traffic")
	hud.call("_on_voice_radio_activity")
	await _frames(1)
	_check(str(hud.call("get_radio_indicator_state")) == "rx", "M3 radio: payload-less activity signal starts a short pulse")
	await _wait(0.8)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "idle", "M3 radio: payload-less pulse expires back to idle")
	# Real VoiceService activity signal, if the VOIP pipeline exposes one.
	if not activity_signals.is_empty():
		var sig_name: String = str(activity_signals[0])
		_emit_voice_activity(vs, sig_name, true)
		await _frames(2)
		_check(str(hud.call("get_radio_indicator_state")) == "rx", "M3 radio: VoiceService.%s drives the traffic hint" % sig_name)
		_emit_voice_activity(vs, sig_name, false)
		await _frames(2)
		_check(str(hud.call("get_radio_indicator_state")) == "idle", "M3 radio: VoiceService.%s clears the traffic hint" % sig_name)
	# --- Priority: local PTT wins over incoming traffic; dead players hide the chip ---
	Input.action_press("radio_transmit")
	await _wait(0.3)
	hud.call("_on_voice_radio_activity", true, 0.6)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "tx", "M3 radio: local PTT takes priority over incoming traffic")
	Input.action_release("radio_transmit")
	hud.call("_on_voice_radio_activity", false)
	await _wait(0.35)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "idle", "M3 radio: back to idle after releasing PTT")
	lp.set("alive", false)
	await _wait(0.3)
	_check(str(hud.call("get_radio_indicator_state")) == "hidden" and panel != null and not panel.visible, "M3 radio: chip hides while the local player is dead")
	lp.set("alive", true)
	await _wait(0.35)
	_check(str(hud.call("get_radio_indicator_state")) == "idle", "M3 radio: chip returns to idle when alive again")


## Emits an optional VoiceService radio-activity signal with arguments matching its declaration.
func _emit_voice_activity(vs: Node, sig_name: String, active: bool) -> void:
	var arg_types: Array = []
	for s in vs.get_signal_list():
		if typeof(s) == TYPE_DICTIONARY and str((s as Dictionary).get("name", "")) == sig_name:
			var args_v: Variant = (s as Dictionary).get("args", [])
			if typeof(args_v) == TYPE_ARRAY:
				for a in (args_v as Array):
					if typeof(a) == TYPE_DICTIONARY:
						arg_types.append(int((a as Dictionary).get("type", TYPE_NIL)))
			break
	var call_args: Array = []
	if arg_types.size() == 1:
		var t: int = int(arg_types[0])
		if t == TYPE_FLOAT or t == TYPE_INT:
			call_args.append(1.0 if active else 0.0)
		elif t == TYPE_DICTIONARY:
			call_args.append({"active": active, "duration": 0.5})
		else:
			call_args.append(active)
	elif arg_types.size() >= 2:
		call_args.append(active)
		var t2: int = int(arg_types[1])
		if t2 == TYPE_FLOAT or t2 == TYPE_INT:
			call_args.append(0.5 if active else 0.0)
		elif t2 == TYPE_STRING or t2 == TYPE_STRING_NAME:
			call_args.append("probe")
		else:
			call_args.append(active)
	var call_payload: Array = [sig_name]
	for ca in call_args:
		call_payload.append(ca)
	if arg_types.is_empty():
		vs.call("emit_signal", sig_name)
	else:
		vs.callv("emit_signal", call_payload)


func _probe_main_menu_m3(gs: Node, nm: Node) -> void:
	print("[test_ui_save] M3 main menu connection handling probe")
	# --- Cancel an in-flight connection (Join button doubles as CANCEL CONNECTION) ---
	await _frames(3)
	var menu: Node = current_scene
	if menu == null or _find(menu, "JoinButton") == null:
		var menu_script: Script = load("res://scripts/ui/main_menu.gd") as Script
		if menu_script == null:
			_check(false, "M3 menu: main_menu.gd loadable")
			return
		menu = menu_script.new() as Node
		root.add_child(menu)
		await _frames(2)
	_check(not bool(nm.call("is_online")), "M3 menu: NetworkManager offline before the cancel test")
	var ip_edit: LineEdit = _find(menu, "JoinIpEdit") as LineEdit
	var port_edit: LineEdit = _find(menu, "JoinPortEdit") as LineEdit
	var join_btn: Button = _find(menu, "JoinButton") as Button
	var host_btn: Button = _find(menu, "HostButton") as Button
	var status: Label = _find(menu, "StatusLabel") as Label
	_check(ip_edit != null and port_edit != null and join_btn != null and host_btn != null and status != null, "M3 menu: join widgets present on the main menu")
	if ip_edit == null or port_edit == null or join_btn == null or host_btn == null or status == null:
		return
	ip_edit.text = "127.0.0.1"
	port_edit.text = "18997"
	# Press Join, inspect the in-flight state, then press again (CANCEL) before any frame runs.
	join_btn.pressed.emit()
	var connecting_status: String = status.text
	var cancel_label: String = join_btn.text
	var host_disabled: bool = host_btn.disabled
	var join_disabled: bool = join_btn.disabled
	var ip_locked: bool = not ip_edit.editable
	join_btn.pressed.emit()
	await _frames(3)
	_check(connecting_status == "Connecting to 127.0.0.1:18997…", "M3 menu: Join shows an immediate connecting status ('%s')" % connecting_status)
	_check(cancel_label == "CANCEL CONNECTION" and not join_disabled, "M3 menu: Join button becomes CANCEL CONNECTION while connecting ('%s')" % cancel_label)
	_check(host_disabled and ip_locked, "M3 menu: Host button and address fields locked while connecting")
	_check(status.text.begins_with("Connection cancelled"), "M3 menu: cancelling the connection explains the abort ('%s')" % status.text)
	_check(join_btn.text == "JOIN GAME" and not join_btn.disabled and not host_btn.disabled and ip_edit.editable, "M3 menu: buttons and fields re-enabled after cancelling")
	_check(not bool(nm.call("is_online")) and str(nm.call("get_session_mode")) == "offline", "M3 menu: NetworkManager cleanly offline after cancelling (mode=%s)" % str(nm.call("get_session_mode")))
	_check(_block_count(gs) == 0, "M3 menu: cancelling adds no UI block")
	# --- A fresh main menu surfaces the last disconnect reason ---
	var prev_err: String = str(nm.call("get_last_error")) if nm.has_method("get_last_error") else ""
	nm.set("_last_error", "The host closed the connection.")
	var fresh_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	var fresh: Control = fresh_script.new() as Control
	root.add_child(fresh)
	await _frames(2)
	var fresh_status: Label = _find(fresh, "StatusLabel") as Label
	_check(fresh_status != null and fresh_status.text == "Disconnected — The host closed the connection.", "M3 menu: fresh main menu surfaces the disconnect reason ('%s')" % (fresh_status.text if fresh_status != null else "<missing>"))
	_check(fresh_status != null and fresh_status.text != "" and (fresh_status.get_theme_color("font_color") as Color).is_equal_approx(Color(1.0, 0.78, 0.35, 1.0)), "M3 menu: disconnect message uses the warning colour")
	root.remove_child(fresh)
	fresh.free()
	nm.set("_last_error", prev_err)
	var fresh2: Control = fresh_script.new() as Control
	root.add_child(fresh2)
	await _frames(2)
	var fresh2_status: Label = _find(fresh2, "StatusLabel") as Label
	_check(fresh2_status != null and fresh2_status.text.begins_with("Ready."), "M3 menu: fresh main menu shows the ready status when there was no disconnect ('%s')" % (fresh2_status.text if fresh2_status != null else "<missing>"))
	root.remove_child(fresh2)
	fresh2.free()


func _probe_mic(ui: Node, gs: Node, vs: Node) -> void:
	ui.call("open_terminal", "mic_calibration")
	await _frames(2)
	var mic_av: bool = bool(vs.get("mic_available"))
	var orig_msg: String = str(vs.get("_last_mic_message"))
	_check(_label_text(ui, "MicStatusLabel") == ("● MICROPHONE READY" if mic_av else "● MICROPHONE UNAVAILABLE"), "M2 mic: status label reflects VoiceService.mic_available ('%s')" % _label_text(ui, "MicStatusLabel"))
	_check(_btn_disabled(ui, "RecordButton") == (not mic_av), "M2 mic: Record disabled exactly when the microphone is unavailable")
	_check(_btn_disabled(ui, "CancelRecordButton"), "M2 mic: Cancel disabled while not recording")
	var dev_opt: OptionButton = _find(ui, "MicDeviceOption") as OptionButton
	_check(dev_opt != null and dev_opt.item_count >= 1 and dev_opt.get_item_text(0) == "Default", "M2 mic: device OptionButton populated from VoiceService.refresh_input_devices()")
	var slider: HSlider = _find(ui, "VadThresholdSlider") as HSlider
	_check(slider != null and absf(float(slider.min_value) - (-60.0)) < 0.01 and absf(float(slider.max_value) - (-20.0)) < 0.01, "M2 mic: VAD slider spans -60..-20 dB")
	_check(slider != null and absf(float(slider.value) - float(vs.get("vad_threshold_db"))) < 0.51, "M2 mic: VAD slider initialised from VoiceService.vad_threshold_db")
	if slider != null:
		slider.value = -45.0
		await _frames(1)
		_check(absf(float(vs.get("vad_threshold_db")) - (-45.0)) < 0.01, "M2 mic: moving the VAD slider writes VoiceService.vad_threshold_db (%.1f)" % float(vs.get("vad_threshold_db")))
		_check(_label_text(ui, "VadValueLabel") == "-45.0 dB", "M2 mic: VAD value label updates ('%s')" % _label_text(ui, "VadValueLabel"))
		slider.value = -38.0
	vs.emit_signal("calibration_progress", 2.5, 10.0, -22.3)
	await _frames(1)
	_check(_label_text(ui, "CalibProgressLabel") == "2.5 / 10.0 s", "M2 mic: progress label follows calibration_progress ('%s')" % _label_text(ui, "CalibProgressLabel"))
	_check(_label_text(ui, "CalibDbLabel") == "LEVEL  -22.3 dB", "M2 mic: live dB label follows calibration_progress ('%s')" % _label_text(ui, "CalibDbLabel"))
	var bar: ProgressBar = _find(ui, "CalibProgressBar") as ProgressBar
	_check(bar != null and absf(float(bar.value) - 2.5) < 0.01 and absf(float(bar.max_value) - 10.0) < 0.01, "M2 mic: progress bar tracks elapsed / total")
	vs.emit_signal("calibration_progress", 10.0, 10.0, -90.0)
	await _frames(1)
	_check(_label_text(ui, "CalibDbLabel") == "LEVEL  SILENCE", "M2 mic: silent input shows SILENCE ('%s')" % _label_text(ui, "CalibDbLabel"))
	vs.emit_signal("calibration_finished", true, "user://voice_pool/probe/calibration.wav", "Calibration saved.")
	await _frames(1)
	var res_txt: String = _label_text(ui, "CalibResultLabel")
	_check(res_txt.begins_with("Calibration saved"), "M2 mic: calibration_finished(ok) updates the result label ('%s')" % res_txt)
	_check(_label_text(ui, "CalibPathLabel") == "SAVED FILE  user://voice_pool/probe/calibration.wav", "M2 mic: last calibration path shown ('%s')" % _label_text(ui, "CalibPathLabel"))
	if not mic_av:
		# Real headless failure path: clicking Record without a microphone must fail gracefully.
		await _press(ui, "RecordButton")
		await _frames(2)
		var res_txt2: String = _label_text(ui, "CalibResultLabel")
		_check(res_txt2.begins_with("Calibration not saved"), "M2 mic: Record with no microphone reports failure gracefully ('%s')" % res_txt2)
		_check(_btn_disabled(ui, "CancelRecordButton") and _btn_disabled(ui, "RecordButton") and _block_count(gs) == 1, "M2 mic: failed Record leaves the modal open with Record/Cancel disabled")
		_check(_label_text(ui, "MicHelpLabel").contains("No usable microphone?"), "M2 mic: helpful no-mic guidance shown")
	vs.emit_signal("mic_status_changed", not mic_av, "Probe status message")
	await _frames(1)
	_check(_label_text(ui, "MicStatusLabel") == ("● MICROPHONE READY" if not mic_av else "● MICROPHONE UNAVAILABLE"), "M2 mic: mic_status_changed updates the status label live")
	vs.emit_signal("mic_status_changed", mic_av, orig_msg)
	await _push_escape()
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2 mic: Esc closes the mic modal and returns block count to 0")


func _probe_locker(ui: Node, gs: Node, nm: Node) -> void:
	ui.call("open_terminal", "locker")
	await _frames(2)
	_check(_label_text(ui, "LockerCurrentLabel").begins_with("CURRENT LOOK"), "M2 locker: current look label shown ('%s')" % _label_text(ui, "LockerCurrentLabel"))
	_check(_find(ui, "SuitPreview") != null, "M2 locker: suit preview control built")
	var presets: int = 0
	for i in range(8):
		if _find(ui, "SuitPreset%d" % (i + 1)) != null:
			presets += 1
	_check(presets == 8, "M2 locker: 8 suit colour presets built (found %d)" % presets)
	_check(_find(ui, "SuitColorPicker") != null, "M2 locker: custom ColorPickerButton present")
	var visor_opt: OptionButton = _find(ui, "VisorOption") as OptionButton
	_check(visor_opt != null and visor_opt.item_count >= 4, "M2 locker: visor OptionButton lists the visor styles (count=%d)" % (visor_opt.item_count if visor_opt != null else -1))
	var cap_before: String = _label_text(ui, "SuitPreviewCaption")
	await _press(ui, "SuitPreset2")
	await _frames(1)
	var cap_after: String = _label_text(ui, "SuitPreviewCaption")
	_check(cap_before != cap_after and cap_after.contains("LIVE PREVIEW"), "M2 locker: selecting a preset updates the live preview ('%s')" % cap_after)
	_check(_label_text(ui, "LockerFeedbackLabel").contains("UNSAVED CHANGES"), "M2 locker: unapplied change hint shown ('%s')" % _label_text(ui, "LockerFeedbackLabel"))
	var split_idx: int = -1
	if visor_opt != null:
		for i in range(visor_opt.item_count):
			if visor_opt.get_item_text(i) == "SPLIT":
				split_idx = i
				break
	if visor_opt != null and split_idx >= 0:
		visor_opt.select(split_idx)
		visor_opt.item_selected.emit(split_idx)
		await _frames(1)
	_check(_label_text(ui, "VisorDescLabel").contains("Split"), "M2 locker: visor description follows the selection ('%s')" % _label_text(ui, "VisorDescLabel"))
	await _press(ui, "LockerApplyButton")
	await _frames(3)
	var prof_now: Dictionary = nm.call("get_profile") as Dictionary
	_check(str(prof_now.get("visor", "")) == "split", "M2 locker: Apply writes visor 'split' to the profile")
	var col_v: Variant = prof_now.get("suit_color", null)
	var col_ok: bool = typeof(col_v) == TYPE_COLOR and absf((col_v as Color).r - 0.92) < 0.02 and absf((col_v as Color).g - 0.48) < 0.02 and absf((col_v as Color).b - 0.18) < 0.02
	_check(col_ok, "M2 locker: Apply writes the selected preset colour to the profile")
	_check(_label_text(ui, "LockerFeedbackLabel").begins_with("Applied"), "M2 locker: success feedback shown ('%s')" % _label_text(ui, "LockerFeedbackLabel"))
	_check(_label_text(ui, "LockerCurrentLabel").contains("VISOR SPLIT") and _label_text(ui, "LockerCurrentLabel").contains("SUIT #"), "M2 locker: current look label refreshed after Apply")
	await _push_escape()
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2 locker: Esc closes the locker and returns block count to 0")


func _probe_meta(ui: Node, gs: Node, nm: Node) -> void:
	# Work on in-memory Core Data only; the caller restores the profile afterwards.
	var pv: Variant = nm.get("profile")
	if typeof(pv) != TYPE_DICTIONARY:
		_check(false, "M2 meta: NetworkManager.profile dictionary available")
		return
	var profile: Dictionary = pv as Dictionary
	profile["core_data"] = 0
	profile["meta_upgrades"] = {"vitality": 0, "battery": 0, "stamina": 0}
	ui.call("open_terminal", "meta_progression")
	await _frames(2)
	_check(_find(ui, "MetaRow_vitality") != null and _find(ui, "MetaRow_battery") != null and _find(ui, "MetaRow_stamina") != null, "M2 meta: three upgrade rows built (vitality / battery / stamina)")
	_check(_label_text(ui, "MetaBalanceLabel") == "0", "M2 meta: Core Data balance label shows 0 ('%s')" % _label_text(ui, "MetaBalanceLabel"))
	_check(_btn_text(ui, "MetaBuy_vitality") == "BUY  ·  40", "M2 meta: Buy button shows the 40 Core Data cost ('%s')" % _btn_text(ui, "MetaBuy_vitality"))
	var battery_row: String = _collect_labels(_find(ui, "MetaRow_battery"))
	_check(battery_row.contains("NEXT LEVEL  +15% flashlight battery capacity"), "M2 meta: battery row shows +15% per level ('%s')" % battery_row.replace("\n", " "))
	var vitality_row: String = _collect_labels(_find(ui, "MetaRow_vitality"))
	_check(vitality_row.contains("NEXT LEVEL  +10 max health"), "M2 meta: vitality row shows +10 max health per level")
	_check(not _btn_disabled(ui, "MetaBuy_vitality"), "M2 meta: Buy button clickable when unaffordable (so the player gets feedback)")
	await _press(ui, "MetaBuy_vitality")
	await _frames(2)
	var fb: String = _label_text(ui, "MetaFeedbackLabel")
	_check(fb.begins_with("Not enough Core Data"), "M2 meta: buying with insufficient Core Data gives feedback ('%s')" % fb)
	_check(int(nm.call("get_core_data")) == 0 and int((nm.call("get_meta_upgrades") as Dictionary).get("vitality", -1)) == 0, "M2 meta: failed purchase changes neither Core Data nor level")
	profile["core_data"] = 100
	nm.emit_signal("profile_updated", nm.call("get_profile"))
	await _frames(2)
	_check(_label_text(ui, "MetaBalanceLabel") == "100", "M2 meta: profile_updated refreshes the balance label ('%s')" % _label_text(ui, "MetaBalanceLabel"))
	await _press(ui, "MetaBuy_vitality")
	await _frames(3)
	var lvls: Dictionary = nm.call("get_meta_upgrades") as Dictionary
	_check(int(lvls.get("vitality", 0)) == 1, "M2 meta: Buy calls purchase_meta_upgrade (vitality -> 1)")
	_check(int(nm.call("get_core_data")) == 60, "M2 meta: Core Data deducted 100 -> 60 (got %d)" % int(nm.call("get_core_data")))
	_check(_label_text(ui, "MetaBalanceLabel") == "60", "M2 meta: rows rebuilt after purchase (balance='%s')" % _label_text(ui, "MetaBalanceLabel"))
	fb = _label_text(ui, "MetaFeedbackLabel")
	_check(fb.begins_with("Vitality upgraded to level 1"), "M2 meta: success feedback shown ('%s')" % fb)
	_check(_btn_text(ui, "MetaBuy_vitality") == "BUY  ·  80", "M2 meta: next level cost shown after purchase ('%s')" % _btn_text(ui, "MetaBuy_vitality"))
	_check(_btn_text(ui, "MetaBuy_battery") == "BUY  ·  40" and _btn_text(ui, "MetaBuy_stamina") == "BUY  ·  40", "M2 meta: other rows keep their own price")
	# Buy battery twice -> level 2 then check remaining Core Data (60 - 40 - 80 = -60 -> second fails, level stays 1)
	await _press(ui, "MetaBuy_battery")
	await _frames(3)
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("battery", 0)) == 1 and int(nm.call("get_core_data")) == 20, "M2 meta: Battery level 1 bought for 40 (Core Data 20 left)")
	await _press(ui, "MetaBuy_battery")
	await _frames(3)
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("battery", 0)) == 1 and int(nm.call("get_core_data")) == 20, "M2 meta: second Battery level rejected at 20 Core Data (needs 80)")
	fb = _label_text(ui, "MetaFeedbackLabel")
	_check(fb.begins_with("Not enough Core Data"), "M2 meta: insufficient feedback after a failed second purchase ('%s')" % fb)
	await _push_escape()
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2 meta: Esc closes the archive and returns block count to 0")


func _probe_manual(ui: Node, gs: Node) -> void:
	ui.call("open_terminal", "field_manual")
	await _frames(3)
	var panel: Node = ui.call("get_field_manual_panel") as Node
	_check(panel != null and panel.is_inside_tree(), "M2 manual: FieldManualPanel embedded inside the modal")
	_check(_find(ui, "ManualHolder") != null, "M2 manual: fixed-size holder control present")
	if panel != null:
		var entries: Array = panel.call("get_entries") as Array
		_check(entries.size() >= 6, "M2 manual: embedded panel discovered >= 6 bestiary entries (found %d)" % entries.size())
		var list: Node = panel.find_child("EntryList", true, false)
		_check(list != null and list.get_child_count() >= 2, "M2 manual: entry cards rendered (%d children)" % (list.get_child_count() if list != null else -1))
		var hdr: Variant = panel.find_child("ManualHeader", true, false)
		_check(hdr is Control and not (hdr as Control).visible, "M2 manual: compact mode hides the panel's own title header")
	_check(_label_text(ui, "ModalHeaderNote").contains("RECORD"), "M2 manual: modal header note shows the record count ('%s')" % _label_text(ui, "ModalHeaderNote"))
	var action: Button = _find(ui, "ModalHeaderAction") as Button
	_check(action != null and action.visible, "M2 manual: RESCAN action shown in the modal header")
	await _press(ui, "ModalHeaderAction")
	await _frames(2)
	_check(bool(ui.call("is_modal_open")) and _block_count(gs) == 1, "M2 manual: RESCAN keeps the modal open with one UI block")
	await _push_escape()
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2 manual: Esc closes the manual and returns block count to 0")


func _probe_elevator(ui: Node, gs: Node, sm: Node) -> void:
	ui.call("open_terminal", "descent_elevator")
	await _frames(2)
	_check(_find(ui, "SlotButton1") != null and _find(ui, "SlotButton2") != null and _find(ui, "SlotButton3") != null, "M2 elevator: three save-slot buttons built")
	_check(_find(ui, "StartDescentButton") != null and _find(ui, "LoadSavedButton") != null, "M2 elevator: Start and Load buttons present")
	_check(_label_text(ui, "ModalHeaderNote").contains("AUTOSAVE AT EVERY AIRLOCK"), "M2 elevator: header notes autosave at Airlocks")
	_check(_btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 1", "M2 elevator: start button reflects GameSession.active_slot ('%s')" % _btn_text(ui, "StartDescentButton"))
	await _press(ui, "SlotButton3")
	await _frames(2)
	_check(int(gs.get("active_slot")) == 3, "M2 elevator: selecting slot 3 updates GameSession.active_slot")
	_check(_btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 3", "M2 elevator: start button text follows the selected slot ('%s')" % _btn_text(ui, "StartDescentButton"))
	_check(_btn_text(ui, "LoadSavedButton") == "LOAD SAVED RUN  ·  SLOT 3", "M2 elevator: load button text follows the selected slot ('%s')" % _btn_text(ui, "LoadSavedButton"))
	# Slot 3 is clean at this point (the sync suite deleted it).
	_check(_btn_disabled(ui, "LoadSavedButton"), "M2 elevator: Load disabled for an empty slot")
	_check(_btn_text(ui, "SlotButton3").contains("EMPTY"), "M2 elevator: empty slot button labelled EMPTY ('%s')" % _btn_text(ui, "SlotButton3"))
	var detail_empty: String = _collect_labels(_find(ui, "ElevatorDetailBox"))
	_check(detail_empty.contains("EMPTY SLOT"), "M2 elevator: detail panel explains the empty slot")
	_check(_label_text(ui, "ElevatorFeedbackLabel").contains("Slot 3 selected"), "M2 elevator: feedback line reflects the selection ('%s')" % _label_text(ui, "ElevatorFeedbackLabel"))
	# Write a temporary valid save in slot 3, reopen the elevator, verify listing + Load enabled.
	var temp_state: Dictionary = {
		"version": 1, "seed": 777001, "floor_depth": 3, "active_slot": 3,
		"research": 99, "scrap": 12, "upgrades": {"suit_plating": 1},
		"core_awarded_floor": 3, "saved_at": "2026-12-26T12:00:00",
		"players": {"probe_a": {"peer_id": 1, "name": "Probe A", "inventory": [null, null, null, null], "health": 100.0, "battery": 100.0}},
	}
	_check(bool(sm.call("save_run", TEST_SLOT, temp_state)), "M2 elevator: temporary save written to slot 3")
	ui.call("close_modal")
	await _frames(2)
	ui.call("open_terminal", "descent_elevator")
	await _frames(2)
	await _press(ui, "SlotButton3")
	await _frames(2)
	_check(_btn_text(ui, "SlotButton3").contains("FLOOR 3 SAVE"), "M2 elevator: saved slot button shows FLOOR 3 SAVE ('%s')" % _btn_text(ui, "SlotButton3"))
	_check(not _btn_disabled(ui, "LoadSavedButton"), "M2 elevator: Load enabled for slot 3 with a valid save")
	var detail: String = _collect_labels(_find(ui, "ElevatorDetailBox"))
	print("  [info] elevator detail: ", detail.replace("\n", " "))
	_check(detail.contains("SAVED RUN — FLOOR 3"), "M2 elevator: detail panel shows SAVED RUN — FLOOR 3")
	_check(detail.contains("777001") and detail.contains("99") and detail.contains("12") and detail.contains("2026-12-26 12:00 UTC"), "M2 elevator: detail panel lists seed, research, scrap and saved_at")
	_check(_label_text(ui, "ElevatorFeedbackLabel").contains("ready to load or overwrite"), "M2 elevator: feedback notes the slot is loadable/overwritable ('%s')" % _label_text(ui, "ElevatorFeedbackLabel"))
	await _push_escape()
	_check(not bool(ui.call("is_modal_open")) and _block_count(gs) == 0, "M2 elevator: Esc closes the elevator modal and returns block count to 0")


func _probe_vending(aui: Node, gs: Node) -> void:
	aui.call("open_terminal", "vending")
	await _frames(2)
	_check(int(gs.get("research_total")) == 0 and int(gs.get("scrap_total")) == 0, "M2 vending: fresh run starts with 0 Research / 0 Scrap")
	_check(_label_text(aui, "VendingResearchLabel") == "0" and _label_text(aui, "VendingScrapLabel") == "0", "M2 vending: balance header reflects Research / Scrap")
	for oid in ["flashlight_overcharge", "suit_plating", "runner_serum", "med_gel", "convert_scrap"]:
		_check(_find(aui, "OfferCard_" + oid) != null, "M2 vending: offer card '%s' rendered" % oid)
		_check(_btn_disabled(aui, "Buy_" + oid), "M2 vending: Buy_%s disabled when unaffordable" % oid)
	_check(_btn_text(aui, "Buy_med_gel") == "HEAL TEAM", "M2 vending: Med-Gel button labelled HEAL TEAM ('%s')" % _btn_text(aui, "Buy_med_gel"))
	_check(_btn_text(aui, "Buy_convert_scrap") == "RECYCLE 5 SCRAP", "M2 vending: Convert-Scrap button labelled RECYCLE 5 SCRAP ('%s')" % _btn_text(aui, "Buy_convert_scrap"))
	_check(_btn_text(aui, "Buy_suit_plating") == "BUY  ·  50", "M2 vending: upgrade button shows its Research cost ('%s')" % _btn_text(aui, "Buy_suit_plating"))
	_check(_btn_text(aui, "Buy_flashlight_overcharge") == "BUY  ·  55", "M2 vending: Halide Overcharge costs 55 ('%s')" % _btn_text(aui, "Buy_flashlight_overcharge"))
	var card_txt: String = _collect_labels(_find(aui, "OfferCard_suit_plating"))
	_check(card_txt.contains("LEVEL 0 / 2"), "M2 vending: upgrade card shows level pips text ('%s')" % card_txt.replace("\n", " "))
	# Grant run currency (host-local; broadcasts economy_changed / run_upgrades_changed).
	gs.call("add_run_currency", "research", 200)
	gs.call("add_run_currency", "scrap", 20)
	await _frames(3)
	_check(_label_text(aui, "VendingResearchLabel") == "200" and _label_text(aui, "VendingScrapLabel") == "20", "M2 vending: economy_changed refreshes the header (%s / %s)" % [_label_text(aui, "VendingResearchLabel"), _label_text(aui, "VendingScrapLabel")])
	_check(not _btn_disabled(aui, "Buy_suit_plating") and _btn_text(aui, "Buy_suit_plating") == "BUY  ·  50", "M2 vending: Suit Plating enabled once affordable")
	_check(not _btn_disabled(aui, "Buy_convert_scrap") and _btn_text(aui, "Buy_convert_scrap") == "RECYCLE 5 SCRAP", "M2 vending: Recycle Scrap enabled with >= 5 Scrap")
	# Buy Suit Plating (50)
	await _press(aui, "Buy_suit_plating")
	await _frames(3)
	var ups: Dictionary = gs.get("run_upgrades") as Dictionary
	_check(int(ups.get("suit_plating", 0)) == 1, "M2 vending: buying Suit Plating raises run_upgrades.suit_plating to 1")
	_check(int(gs.get("research_total")) == 150, "M2 vending: Research deducted 200 -> 150 (got %d)" % int(gs.get("research_total")))
	_check(_label_text(aui, "VendingResearchLabel") == "150", "M2 vending: header refreshed after purchase ('%s')" % _label_text(aui, "VendingResearchLabel"))
	_check(_label_text(aui, "VendingFeedbackLabel").begins_with("Purchased: Suit Plating"), "M2 vending: purchase feedback shown ('%s')" % _label_text(aui, "VendingFeedbackLabel"))
	_check(_btn_text(aui, "Buy_suit_plating") == "BUY  ·  85", "M2 vending: next level price shown after purchase ('%s')" % _btn_text(aui, "Buy_suit_plating"))
	_check(_collect_labels(_find(aui, "OfferCard_suit_plating")).contains("LEVEL 1 / 2"), "M2 vending: card pips/label refreshed to LEVEL 1 / 2")
	# Recycle Scrap (5 Scrap -> 12 Research)
	await _press(aui, "Buy_convert_scrap")
	await _frames(3)
	_check(int(gs.get("scrap_total")) == 15 and int(gs.get("research_total")) == 162, "M2 vending: Recycle Scrap converts 5 Scrap -> 12 Research (scrap=%d research=%d)" % [int(gs.get("scrap_total")), int(gs.get("research_total"))])
	_check(_label_text(aui, "VendingFeedbackLabel").begins_with("Purchased: Recycle Scrap"), "M2 vending: Recycle Scrap feedback ('%s')" % _label_text(aui, "VendingFeedbackLabel"))
	# Med-Gel (25 Research)
	await _press(aui, "Buy_med_gel")
	await _frames(3)
	_check(int(gs.get("research_total")) == 137, "M2 vending: Med-Gel costs 25 Research (137 left, got %d)" % int(gs.get("research_total")))
	_check(_label_text(aui, "VendingFeedbackLabel").begins_with("Purchased: Med-Gel Infusion"), "M2 vending: Med-Gel feedback ('%s')" % _label_text(aui, "VendingFeedbackLabel"))
	# Max out Suit Plating (85) -> MAXED
	await _press(aui, "Buy_suit_plating")
	await _frames(3)
	_check(int((gs.get("run_upgrades") as Dictionary).get("suit_plating", 0)) == 2, "M2 vending: Suit Plating reaches level 2")
	_check(_btn_text(aui, "Buy_suit_plating") == "MAXED" and _btn_disabled(aui, "Buy_suit_plating"), "M2 vending: maxed upgrade shows MAXED and disables Buy")
	_check(int(gs.get("research_total")) == 52, "M2 vending: Research now 52 (got %d)" % int(gs.get("research_total")))
	_check(_label_text(aui, "VendingFeedbackLabel").begins_with("Purchased: Suit Plating"), "M2 vending: max-level purchase feedback ('%s')" % _label_text(aui, "VendingFeedbackLabel"))
	await _push_escape()
	_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0, "M2 vending: Esc closes the vending terminal and returns block count to 0")


func _probe_ready_check(aui: Node, gs: Node) -> void:
	aui.call("open_terminal", "ready_check")
	await _frames(2)
	_check(_find(aui, "ReadyToggleButton") != null, "M2 ready: big toggle button built")
	_check(_btn_text(aui, "ReadyToggleButton").begins_with("I'M READY"), "M2 ready: toggle starts as I'M READY ('%s')" % _btn_text(aui, "ReadyToggleButton"))
	var banner: String = _label_text(aui, "ReadyBannerLabel")
	_check(banner.begins_with("READY CHECK") and banner.contains("0 / 1") and banner.contains("WAITING ON 1"), "M2 ready: banner shows the waiting state ('%s')" % banner)
	_check(_label_text(aui, "ReadyBannerSub").contains("Doors stay sealed until every survivor is ready. Host override is available."), "M2 ready: required note shown in the banner")
	var rows: Node = _find(aui, "ReadyList")
	var row_txt: String = _collect_labels(rows)
	_check(rows != null and rows.get_child_count() == 1 and row_txt.contains("WAITING"), "M2 ready: survivor list shows the local survivor waiting ('%s')" % row_txt)
	_check(not bool(gs.call("is_local_ready")), "M2 ready: local survivor starts not ready")
	await _press(aui, "ReadyToggleButton")
	await _frames(4)
	_check(bool(gs.call("is_local_ready")), "M2 ready: toggle calls GameSession.request_ready_toggle (now ready)")
	_check(_btn_text(aui, "ReadyToggleButton").begins_with("CANCEL READY"), "M2 ready: toggle flips to CANCEL READY ('%s')" % _btn_text(aui, "ReadyToggleButton"))
	banner = _label_text(aui, "ReadyBannerLabel")
	_check(banner.begins_with("ALL SURVIVORS READY") and banner.contains("DESCENDING IN"), "M2 ready: banner shows the all-ready countdown ('%s')" % banner)
	var row_txt2: String = _collect_labels(_find(aui, "ReadyList"))
	_check(row_txt2.contains("READY ✓"), "M2 ready: survivor row flips to READY ✓ ('%s')" % row_txt2)
	var st_count: Dictionary = gs.call("get_airlock_status") as Dictionary
	var cd: float = float(st_count.get("countdown", 0.0))
	_check(cd > 0.0 and cd <= 3.0, "M2 ready: 3-second countdown is running (%.2f s)" % cd)
	# Cancel before the countdown expires.
	await _press(aui, "ReadyToggleButton")
	await _frames(4)
	_check(not bool(gs.call("is_local_ready")), "M2 ready: toggling again cancels ready")
	_check(float((gs.call("get_airlock_status") as Dictionary).get("countdown", 0.0)) == 0.0, "M2 ready: cancelling stops the countdown")
	banner = _label_text(aui, "ReadyBannerLabel")
	_check(banner.begins_with("READY CHECK"), "M2 ready: banner returns to the waiting state ('%s')" % banner)
	_check(_btn_text(aui, "ReadyToggleButton").begins_with("I'M READY"), "M2 ready: toggle returns to I'M READY ('%s')" % _btn_text(aui, "ReadyToggleButton"))
	await _push_escape()
	_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0, "M2 ready: Esc closes the ready-check and returns block count to 0")


func _probe_host_override(aui: Node, gs: Node) -> void:
	aui.call("open_terminal", "host_override")
	await _frames(2)
	_check(_label_text(aui, "OverrideQuestion") == "Force the Airlock doors open and descend now?", "M2 override: confirmation question shown ('%s')" % _label_text(aui, "OverrideQuestion"))
	_check(_find(aui, "OverrideConfirmButton") != null and _find(aui, "OverrideCancelButton") != null, "M2 override: Confirm and Cancel buttons present")
	_check(_label_text(aui, "OverrideInfoLabel").contains("Ready-Check: 0 / 1 ready"), "M2 override: info line shows the ready count ('%s')" % _label_text(aui, "OverrideInfoLabel"))
	await _press(aui, "OverrideCancelButton")
	await _frames(2)
	_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0 and str(gs.get("scene_id")) == "airlock", "M2 override: Cancel closes the modal without descending")
	aui.call("open_terminal", "host_override")
	await _frames(2)
	await _press(aui, "OverrideConfirmButton")
	var descended: bool = await _wait_for_scene(gs, "facility", "", 8.0)
	await _frames(3)
	_check(descended, "M2 override: Confirm forces the airlock and descends to the next floor")
	_check(str(gs.get("phase")) == "facility" and int(gs.get("floor_depth")) == 2, "M2 override: now on facility floor 2 (phase=%s floor=%d)" % [str(gs.get("phase")), int(gs.get("floor_depth"))])
	_check(_block_count(gs) == 0, "M2 override: UI block count is 0 after the forced descent (count=%d)" % _block_count(gs))
	_check(gs.get_node_or_null("SceneUI") == null, "M2 override: the airlock UI (and its modal) was freed by the scene change")


func _probe_pause_menu(hud: Node, gs: Node, nm: Node) -> void:
	_check(_block_count(gs) == 0, "M2 pause: block count is 0 before pausing")
	await _push_escape()
	_check(bool(hud.call("is_pause_open")), "M2 pause: Esc opens the pause menu")
	var pm: Node = hud.call("get_pause_menu") as Node
	_check(pm != null and pm.is_in_group("pause_menu") and pm is CanvasLayer and (pm as CanvasLayer).layer == 30, "M2 pause: pause_menu.gd instantiated as PauseMenu CanvasLayer 30")
	if pm == null:
		return
	_check(_find(pm, "PauseFrame") != null and (_find(pm, "PauseFrame") as Control).is_visible_in_tree(), "M2 pause: pause frame visible")
	_check(_block_count(gs) == 1 and bool(gs.call("is_ui_blocked")), "M2 pause: pause menu holds exactly one UI block (count=%d)" % _block_count(gs))
	_check(_label_text(pm, "PauseTitle") == "PAUSED", "M2 pause: title reads PAUSED")
	_check(_label_text(pm, "PauseStatusLabel").begins_with("HOST"), "M2 pause: role line shows HOST ('%s')" % _label_text(pm, "PauseStatusLabel"))
	_check(_label_text(pm, "PauseStatusLabel").contains("DESCENT — FLOOR 2"), "M2 pause: status line shows the current floor ('%s')" % _label_text(pm, "PauseStatusLabel"))
	_check(_btn_text(pm, "LeaveButton") == "LEAVE LOBBY", "M2 pause: host leave button reads LEAVE LOBBY ('%s')" % _btn_text(pm, "LeaveButton"))
	var cpanel: Control = _find(pm, "ControlsPanel") as Control
	_check(cpanel != null and not cpanel.visible, "M2 pause: controls list collapsed by default")
	await _press(pm, "ControlsButton")
	await _frames(2)
	_check(cpanel != null and cpanel.visible, "M2 pause: CONTROLS expands the control list")
	_check(_btn_text(pm, "ControlsButton") == "HIDE CONTROLS", "M2 pause: CONTROLS button text flips ('%s')" % _btn_text(pm, "ControlsButton"))
	# Esc closes the pause menu (toggle) and pops the block.
	await _push_escape()
	_check(not bool(hud.call("is_pause_open")) and _block_count(gs) == 0, "M2 pause: Esc closes the pause menu and pops the block (count=%d)" % _block_count(gs))
	_check(str(gs.get("scene_id")) == "facility", "M2 pause: closing pause keeps the player in the facility")
	# Reopen; Resume button closes.
	await _push_escape()
	_check(bool(hud.call("is_pause_open")) and _block_count(gs) == 1, "M2 pause: Esc reopens the pause menu with one block")
	await _press(pm, "ResumeButton")
	await _frames(2)
	_check(not bool(hud.call("is_pause_open")) and _block_count(gs) == 0, "M2 pause: Resume closes the pause menu and pops the block")
	_check(str(gs.get("scene_id")) == "facility", "M2 pause: Resume returns to the game")
	# Reopen; two-click Leave -> host_return_to_menu.
	await _push_escape()
	_check(bool(hud.call("is_pause_open")), "M2 pause: pause open before leaving")
	await _press(pm, "LeaveButton")
	await _frames(2)
	_check(bool(hud.call("is_pause_open")) and str(gs.get("scene_id")) == "facility", "M2 pause: first Leave click only arms the confirmation")
	_check(_btn_text(pm, "LeaveButton") == "CONFIRM LEAVE", "M2 pause: leave button switches to CONFIRM LEAVE ('%s')" % _btn_text(pm, "LeaveButton"))
	var confirm_label: Label = _find(pm, "ConfirmLabel") as Label
	_check(confirm_label != null and confirm_label.visible and confirm_label.text.contains("again"), "M2 pause: confirmation prompt visible ('%s')" % (confirm_label.text if confirm_label != null else "<missing>"))
	await _press(pm, "LeaveButton")
	var left_ok: bool = await _wait_for_scene(gs, "main_menu", "", 6.0)
	await _frames(3)
	_check(left_ok, "M2 pause: confirming Leave returns to the main menu")
	_check(str(gs.get("phase")) == "menu" and not bool(nm.call("is_online")), "M2 pause: lobby closed and NetworkManager offline")
	_check(_block_count(gs) == 0, "M2 pause: no lingering UI block on the main menu (count=%d)" % _block_count(gs))
	var old_hud_alive: bool = is_instance_valid(hud)
	_check(not old_hud_alive, "M2 pause: the old HUD and its PauseMenu were freed by the scene change")


func _probe_load_saved(gs: Node, nm: Node, sm: Node) -> void:
	var restored_state: Dictionary = {
		"version": 1, "seed": 424242, "floor_depth": 3, "active_slot": 3,
		"research": 55, "scrap": 9, "upgrades": {"flashlight_overcharge": 1, "suit_plating": 1},
		"core_awarded_floor": 3, "saved_at": "2026-12-26T12:00:00",
		"players": {"probe_uuid": {"peer_id": 1, "name": "Probe", "inventory": [{"id": "flashlight", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null], "health": 80.0, "battery": 70.0}},
	}
	_check(bool(sm.call("save_run", TEST_SLOT, restored_state)), "M2 load: saved run written to slot 3 for the load test")
	_check(bool(gs.call("host_fresh_lobby", 18932)), "M2 load: second host lobby started")
	var hub_ok: bool = await _wait_for_scene(gs, "hub", "hub_ui")
	await _frames(3)
	_check(hub_ok, "M2 load: back in the hub with HubUI and local player")
	var ui: Node = gs.get_node_or_null("SceneUI")
	if ui == null:
		return
	_check(int(gs.get("active_slot")) == 1, "M2 load: fresh lobby resets active_slot to 1")
	gs.call("request_terminal", "descent_elevator", gs.get("local_player"))
	await _frames(2)
	# Slot 1 may legitimately hold a save; Load must follow the slot list, not assume it is empty.
	var slot1_valid: bool = false
	var listing: Variant = sm.call("list_saves")
	if typeof(listing) == TYPE_ARRAY:
		for item in (listing as Array):
			if typeof(item) == TYPE_DICTIONARY:
				var d: Dictionary = item as Dictionary
				if int(d.get("slot", -1)) == 1:
					slot1_valid = bool(d.get("exists", false)) and not d.has("error") and int(d.get("seed", 0)) != 0 and int(d.get("floor_depth", 0)) >= 1
	_check(_btn_disabled(ui, "LoadSavedButton") == (not slot1_valid), "M2 load: Load button for slot 1 matches its save validity (slot1_valid=%s)" % str(slot1_valid))
	await _press(ui, "SlotButton3")
	await _frames(2)
	_check(int(gs.get("active_slot")) == 3, "M2 load: selecting slot 3 sets GameSession.active_slot")
	_check(not _btn_disabled(ui, "LoadSavedButton"), "M2 load: Load enabled for slot 3 with a valid save")
	_check(_btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 3" and _btn_text(ui, "LoadSavedButton") == "LOAD SAVED RUN  ·  SLOT 3", "M2 load: action buttons name the selected slot")
	var detail: String = _collect_labels(_find(ui, "ElevatorDetailBox"))
	_check(detail.contains("SAVED RUN — FLOOR 3") and detail.contains("424242") and detail.contains("55") and detail.contains("9"), "M2 load: detail panel lists floor, seed, research and scrap")
	await _press(ui, "LoadSavedButton")
	var loaded: bool = await _wait_for_scene(gs, "airlock", "airlock_ui", 8.0)
	await _frames(3)
	_check(loaded, "M2 load: Load Saved Slot 3 resumes in the Airlock with AirlockUI")
	_check(int(gs.get("floor_depth")) == 3 and int(gs.get("run_seed")) == 424242, "M2 load: restored floor 3 / seed 424242 (floor=%d seed=%d)" % [int(gs.get("floor_depth")), int(gs.get("run_seed"))])
	_check(int(gs.get("research_total")) == 55 and int(gs.get("scrap_total")) == 9, "M2 load: restored Research 55 / Scrap 9 (research=%d scrap=%d)" % [int(gs.get("research_total")), int(gs.get("scrap_total"))])
	var ups: Dictionary = gs.get("run_upgrades") as Dictionary
	_check(int(ups.get("flashlight_overcharge", 0)) == 1 and int(ups.get("suit_plating", 0)) == 1, "M2 load: restored run upgrades (flashlight_overcharge=1, suit_plating=1)")
	_check(_block_count(gs) == 0, "M2 load: UI block count is 0 after loading (count=%d)" % _block_count(gs))
	var aui: Node = gs.get_node_or_null("SceneUI")
	if aui == null:
		return
	gs.call("request_terminal", "vending", gs.get("local_player"))
	await _frames(3)
	_check(_label_text(aui, "VendingResearchLabel") == "55" and _label_text(aui, "VendingScrapLabel") == "9", "M2 load: vending header shows the restored economy (55 / 9)")
	# With 55 Research and the restored upgrades, next-level prices are 90 / 85, Runner's Serum is 45, Med-Gel 25.
	_check(_btn_text(aui, "Buy_flashlight_overcharge") == "BUY  ·  90" and _btn_disabled(aui, "Buy_flashlight_overcharge"), "M2 load: Halide Overcharge level 1 prices the next level at 90 (unaffordable)")
	_check(_btn_disabled(aui, "Buy_suit_plating"), "M2 load: Suit Plating level 1 next level costs 85 (unaffordable at 55)")
	_check(not _btn_disabled(aui, "Buy_runner_serum") and _btn_text(aui, "Buy_runner_serum") == "BUY  ·  45", "M2 load: Runner's Serum affordable at 45")
	_check(not _btn_disabled(aui, "Buy_convert_scrap"), "M2 load: Recycle Scrap affordable with 9 Scrap")
	await _press(aui, "Buy_runner_serum")
	await _frames(3)
	_check(int((gs.get("run_upgrades") as Dictionary).get("runner_serum", 0)) == 1 and int(gs.get("research_total")) == 10, "M2 load: Runner's Serum bought with restored Research (level 1, 10 Research left)")
	_check(_btn_disabled(aui, "Buy_med_gel") and _btn_disabled(aui, "Buy_runner_serum") and _btn_disabled(aui, "Buy_flashlight_overcharge"), "M2 load: Research offers disable at 10 Research (Med-Gel needs 25)")
	_check(not _btn_disabled(aui, "Buy_convert_scrap"), "M2 load: Scrap conversion stays available at 0 Research")
	await _press(aui, "Buy_convert_scrap")
	await _frames(3)
	_check(int(gs.get("scrap_total")) == 4 and int(gs.get("research_total")) == 22, "M2 load: Recycle Scrap adds 12 Research from restored Scrap (research=22, scrap=4)")
	_check(_btn_disabled(aui, "Buy_convert_scrap") and _btn_disabled(aui, "Buy_med_gel"), "M2 load: after recycling, Scrap 4 (< 5) and Research 22 (< 25) both disable their buttons")
	await _push_escape()
	await _frames(2)
	_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0, "M2 load: Esc closes vending in the loaded airlock")
	await _push_escape()
	await _frames(2)
	var hud: Node = gs.get_node_or_null("HUD")
	_check(hud != null and bool(hud.call("is_pause_open")), "M2 load: Esc opens the pause menu in the airlock once the modal is closed")
	if hud != null and bool(hud.call("is_pause_open")):
		await _press(hud, "LeaveButton")
		await _frames(2)
		await _press(hud, "LeaveButton")
	var back: bool = await _wait_for_scene(gs, "main_menu", "", 6.0)
	await _frames(3)
	_check(back and not bool(nm.call("is_online")) and _block_count(gs) == 0, "M2 load: leaving returns to the main menu offline with no UI block")
	_check(int(gs.get("floor_depth")) == 0 and int(gs.get("run_seed")) == 0 and not bool(gs.get("run_active")), "M2 load: run state reset on return to the menu")
