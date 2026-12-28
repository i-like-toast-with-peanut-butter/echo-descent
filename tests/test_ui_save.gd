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
	create_timer(300.0).timeout.connect(func() -> void:
		if not _suite_done:
			print("test_ui_save: WATCHDOG TIMEOUT — aborting")
			quit(4)
	)
	_run_sync_suite()
	await _run_scene_smoke()
	await _run_m2_probes()
	await _probe_art_theme_m35()
	await _probe_crt_blend()
	await _probe_recon_story_ui()
	await _probe_subtitle_ux()
	await _probe_host_settings_m4()
	await _probe_walkie_chip_states()
	await _probe_hud_declutter()
	await _probe_host_join_panel()
	await _probe_tailnet_host()
	await _probe_death_spectate_ui()
	await _probe_intro_cutscene()
	await _probe_m5_saves_rewards_vending()
	await _probe_motion_polish()
	await _probe_ui_audio()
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
	_test_three_slot_states()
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
				"inventory": [{"id": "stun_baton", "count": 1}, null, {"id": "battery_pack", "count": 2}, null],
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


func _test_three_slot_states() -> void:
	print("[test_ui_save] list_saves() mixed three-slot states (valid / empty / corrupt / incomplete)")
	var sm = _autoload_node("SaveManager")
	if sm == null:
		return
	# Snapshot every slot so nothing outside this test is ever left changed.
	var snap: Array = []
	for slot in [1, 2, 3]:
		var p: String = sm.slot_path(slot)
		var had: bool = FileAccess.file_exists(p)
		snap.append({"slot": slot, "path": p, "had": had, "text": FileAccess.get_file_as_string(p) if had else ""})
	# Slot 1: valid save with 2 survivors, upgrades, economy and per-player walkie state.
	var s1: Dictionary = {
		"version": 1, "seed": 424242, "floor_depth": 4, "active_slot": 1,
		"research": 140, "scrap": 22, "upgrades": {"suit_plating": 1, "flashlight_overcharge": 2},
		"saved_at": "2026-12-26T12:00:00",
		"players": {
			"alpha": {"peer_id": 1, "name": "Probe A", "health": 90.0, "battery": 120.0, "walkie_on": true, "walkie_charge": 64.0},
			"beta": {"peer_id": 2, "name": "Probe B", "health": 60.0, "battery": 80.0, "walkie_on": false, "walkie_charge": 100.0},
		},
	}
	sm.save_run(1, s1)
	sm.delete_save(2)         # slot 2 empty
	_write_raw(sm.slot_path(3), "{ \"seed\": 99, \"floor_depth\": ")  # slot 3 truncated/corrupt
	var listed: Array = sm.list_saves() as Array
	_check(listed.size() == 3, "mixed slots: list_saves() still returns 3 entries")
	if listed.size() == 3:
		var e1: Dictionary = listed[0] as Dictionary
		var e2: Dictionary = listed[1] as Dictionary
		var e3: Dictionary = listed[2] as Dictionary
		_check(bool(e1.get("exists", false)) and bool(e1.get("valid", false)) and not bool(e1.get("incomplete", true)), "mixed slots: slot 1 is a valid save")
		_check(int(e1.get("floor_depth", 0)) == 4 and int(e1.get("seed", 0)) == 424242 and int(e1.get("players", 0)) == 2 and int(e1.get("research", 0)) == 140 and int(e1.get("scrap", 0)) == 22 and str(e1.get("saved_at", "")) == "2026-12-26T12:00:00", "mixed slots: slot 1 metadata lists floor 4 / seed 424242 / 2 survivors / 140 Research / 22 Scrap / saved_at")
		_check(bool(e1.get("has_walkie_state", false)) and not e1.has("error"), "mixed slots: slot 1 metadata reports stored walkie state (walkie_on / walkie_charge) and no error")
		_check(not bool(e2.get("exists", true)) and not bool(e2.get("valid", true)) and not e2.has("error") and int(e2.get("floor_depth", -1)) == 0 and int(e2.get("seed", -1)) == 0 and int(e2.get("players", -1)) == 0, "mixed slots: slot 2 (empty) reports exists=false, valid=false, no error and a zeroed summary")
		_check(not bool(e3.get("exists", true)) and not bool(e3.get("valid", true)) and str(e3.get("error", "")) == "corrupt" and int(e3.get("slot", 0)) == 3, "mixed slots: slot 3 (corrupt) reports exists=false, valid=false, error='corrupt' while neighbouring slots are still listed")
	# Incomplete save: parseable JSON missing a usable seed -> exists but not valid, no 'corrupt' error.
	_write_raw(sm.slot_path(2), "{\"version\": 1, \"floor_depth\": 2, \"saved_at\": \"2026-12-26T12:00:00\", \"research\": 30}")
	listed = sm.list_saves() as Array
	if listed.size() == 3:
		var i2: Dictionary = listed[1] as Dictionary
		_check(bool(i2.get("exists", false)) and not bool(i2.get("valid", true)) and bool(i2.get("incomplete", false)) and not i2.has("error") and int(i2.get("floor_depth", 0)) == 2 and int(i2.get("seed", -1)) == 0 and int(i2.get("research", 0)) == 30, "mixed slots: incomplete JSON (floor 2, seed 0) is exists=true / valid=false / incomplete=true with no 'corrupt' error")
	# Noisy JSON: numeric strings coerce, negatives clamp to 0, array players are counted.
	_write_raw(sm.slot_path(2), "{\"seed\": \"777\", \"floor_depth\": -3, \"research\": -50, \"scrap\": \"oops\", \"players\": [{\"walkie_charge\": 40.0}]}")
	listed = sm.list_saves() as Array
	if listed.size() == 3:
		var w2: Dictionary = listed[1] as Dictionary
		_check(int(w2.get("seed", 0)) == 777 and int(w2.get("floor_depth", -1)) == 0 and int(w2.get("research", -1)) == 0 and int(w2.get("scrap", -1)) == 0 and int(w2.get("players", -1)) == 1 and bool(w2.get("has_walkie_state", false)), "mixed slots: string/array noise is coerced safely (seed '777'->777, floor -3->0, research -50->0, scrap 'oops'->0, array players counted)")
	var raw2: Dictionary = sm.load_run(2)
	_check(int(raw2.get("seed", 0)) == 777 and str(raw2.get("scrap", "")) == "oops", "mixed slots: load_run returns the stored JSON object verbatim for GameSession to validate")
	# Restore every snapshot.
	for s in snap:
		var d: Dictionary = s as Dictionary
		var sp: String = str(d.get("path", ""))
		if bool(d.get("had", false)):
			_write_raw(sp, str(d.get("text", "")))
		elif FileAccess.file_exists(sp):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(sp))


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
					var hs_frame: Control = _find(modal, "SettingsFrame") as Control
					var hs_save: Button = _find(modal, "SaveButton") as Button
					var hs_head_icon: TextureRect = _find(modal, "HostSettingsIcon") as TextureRect
					_check(hs_frame != null and _sb_bg(hs_frame, "panel").is_equal_approx(UIArt.BG_RAISED), "M3.5 settings: SettingsFrame uses the raised bunker dialog plate")
					_check(hs_save != null and hs_save.icon != null and _sb_bg(hs_save, "normal").is_equal_approx(UIArt.AMBER_BG) and hs_head_icon != null and hs_head_icon.texture != null, "M3.5 settings: host icon in the header and amber primary Save button")
					var hs_osd: Label = _find(modal, "HostSettingsOsd") as Label
					var hs_glass: ColorRect = _glass_of(hs_frame)
					var hs_crt: ColorRect = _find(modal, "CrtOverlay") as ColorRect
					_check(hs_osd != null and hs_osd.text == "● CH 09  ·  CONFIG" and hs_glass != null and hs_glass.visible and hs_glass.get_index() == 0 and hs_crt != null and hs_crt.mouse_filter == Control.MOUSE_FILTER_IGNORE, "CRT blend: HostSettings has an OSD tag, inner CRT glass behind the form and a mouse-transparent overlay")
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
			_check(sub_v is VBoxContainer and (sub_v as VBoxContainer).visible, "subtitle panel is a borderless VBox that becomes visible after show_subtitle()")
			var notif_v: Variant = hud.get_node_or_null("HUDRoot/Notifications")
			var notif_lbl: Label = _find(hud, "NotificationText") as Label
			var notif_pre: Label = _find(hud, "NotificationPrefix") as Label
			_check(notif_v is VBoxContainer and (notif_v as VBoxContainer).get_child_count() == 1 and notif_lbl != null and notif_lbl.visible and notif_pre != null, "borderless notification feed shows the active toast (prefix + body labels, no per-message plate)")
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


## Real-time polling helper (headless frames can be very short, so never count frames
## for timed animations): returns true as soon as pred() is true or the timeout hits.
func _poll_until(pred: Callable, timeout: float = 8.0, step: float = 0.02) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await create_timer(step).timeout
	return bool(pred.call())


## Fast-forwards the HUD typewriter on the active subtitle so timed tests stay short.
func _advance_sub_typing(thud: Node) -> void:
	var st: Dictionary = thud.call("get_subtitle_state") as Dictionary
	if str(st.get("phase", "")) == "typing":
		thud.set("_sub_typed", float(int(st.get("total", 0))) + 1.0)
	await _frames(2)


func _sub_speaker_is(thud: Node, speaker: String) -> bool:
	var st: Dictionary = thud.call("get_subtitle_state") as Dictionary
	return str(st.get("speaker", "")) == speaker


func _sub_is_cleared(thud: Node) -> bool:
	var st: Dictionary = thud.call("get_subtitle_state") as Dictionary
	return bool(st.get("visible", true)) == false and int(st.get("queued", -1)) == 0


func _notif_phase_is(thud: Node, phase: String) -> bool:
	var st: Dictionary = thud.call("get_notification_state") as Dictionary
	return bool(st.get("active", false)) and str(st.get("phase", "")) == phase


func _notif_body_is(thud: Node, body: String) -> bool:
	var st: Dictionary = thud.call("get_notification_state") as Dictionary
	return bool(st.get("active", false)) and str(st.get("body", "")) == body


func _notif_is_long(thud: Node) -> bool:
	var st: Dictionary = thud.call("get_notification_state") as Dictionary
	return bool(st.get("active", false)) and str(st.get("body", "")).length() > 191 or (bool(st.get("active", false)) and str(st.get("body", "")).ends_with("…"))


func _notif_is_idle(thud: Node) -> bool:
	var st: Dictionary = thud.call("get_notification_state") as Dictionary
	return bool(st.get("active", true)) == false and str(st.get("phase", "")) == "idle"


## Counts box-like controls (panels / plates / rect backgrounds) under a node.
func _count_plates(node: Node) -> int:
	var n: int = 0
	if node == null:
		return 0
	for ch in node.get_children():
		if ch is Panel or ch is PanelContainer or ch is ColorRect or ch is NinePatchRect:
			n += 1
		n += _count_plates(ch)
	return n


## Moves the pointer off any hovered control, then hides leftover tooltip windows, so a
## stale hover tooltip from an earlier probe cannot swallow the next keyboard event.
func _clear_stray_tooltips() -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(-64, -64)
	mm.global_position = Vector2(-64, -64)
	root.push_input(mm)
	await _frames(2)
	root.gui_release_focus()
	for tip in root.find_children("*", "PopupPanel", true, false):
		if tip is Window and (tip as Window).visible:
			(tip as Window).hide()
	await _frames(1)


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


## Background colour of the StyleBoxFlat a control resolves for `state` (e.g. "normal", "panel",
## "fill"); returns an impossible colour when the box is missing or not flat.
func _sb_bg(ctrl: Control, state: String) -> Color:
	if ctrl == null:
		return Color(-1.0, -1.0, -1.0, -1.0)
	var sb: StyleBox = ctrl.get_theme_stylebox(state)
	if sb is StyleBoxFlat:
		return (sb as StyleBoxFlat).bg_color
	return Color(-1.0, -1.0, -1.0, -1.0)


## The direct "CrtGlass" backing layer attached to a CRT panel (or null).
func _glass_of(panel: Control) -> ColorRect:
	if panel == null or not is_instance_valid(panel):
		return null
	return panel.find_child("CrtGlass", false, false) as ColorRect


## True when the CRT overlay material carries every uniform of the named UIArt preset.
func _crt_param_ok(mat: ShaderMaterial, preset: String) -> bool:
	if mat == null:
		return false
	var want: Dictionary = UIArt.crt_preset(preset)
	if want.is_empty():
		return false
	var pairs: Array = [
		["overlay", "overlay_strength"], ["scanline", "scanline_strength"], ["grain", "grain_strength"],
		["vignette", "vignette_strength"], ["flicker", "flicker_strength"],
	]
	for pv in pairs:
		var pr: Array = pv as Array
		var got: Variant = mat.get_shader_parameter(str(pr[1]))
		if typeof(got) != TYPE_FLOAT and typeof(got) != TYPE_INT:
			return false
		if not is_equal_approx(float(got), float(want.get(str(pr[0]), -99.0))):
			return false
	return true


# Minimal player/inventory doubles for the HUD hotbar icon probe (M3.5).
class _FakeInventory:
	extends RefCounted
	var slots: Array = []


class _FakePlayer:
	extends Node
	var selected_slot: int = 0
	var inventory: _FakeInventory = null
	var alive: bool = true
	var walkie_on: bool = false
	var walkie_charge: float = 100.0
	var walkie_equipped: bool = false
	var radio_active: bool = false
	var current_prompt: String = ""


## Player double WITHOUT any walkie_* properties (guarded-read fallback check).
class _LegacyPlayer:
	extends Node
	var selected_slot: int = 0
	var inventory: _FakeInventory = null
	var alive: bool = true


## Player double with a scripted spectate snapshot for the dead-overlay HUD probe.
class _FakeSpectatePlayer:
	extends Node
	var selected_slot: int = 0
	var inventory: _FakeInventory = null
	var alive: bool = true
	var walkie_on: bool = false
	var walkie_charge: float = 100.0
	var walkie_equipped: bool = false
	var radio_active: bool = false
	var current_prompt: String = ""
	var spectate_state_override: Dictionary = {"active": false, "spectating": false, "target_peer": 0, "target_name": "", "target_count": 0, "targets": []}

	func get_spectate_state() -> Dictionary:
		return spectate_state_override.duplicate(true)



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
	# Expansion M1 live starter kit: Walkie-Talkie in slot 0, slots 1-3 empty (no handheld flashlight item),
	# and the HUD hotbar renders exactly that.
	if hud != null:
		await _frames(2)
		var lp0: Node = gs.get("local_player") as Node
		var starter_slots: Array = []
		if lp0 != null:
			var inv0: Variant = lp0.get("inventory")
			if inv0 != null and inv0 is Object:
				var slv: Variant = (inv0 as Object).get("slots")
				if typeof(slv) == TYPE_ARRAY:
					starter_slots = slv as Array
		var s0_id: String = str((starter_slots[0] as Dictionary).get("id", "")) if starter_slots.size() > 0 and typeof(starter_slots[0]) == TYPE_DICTIONARY else ""
		var s1_empty: bool = starter_slots.size() == 4 and starter_slots[1] == null and starter_slots[2] == null and starter_slots[3] == null
		_check(s0_id == "walkie_talkie" and s1_empty, "Expansion M1 starter kit: live unit spawns with Walkie-Talkie in slot 0 and slots 1-3 empty (no handheld flashlight) (slot0='%s' size=%d)" % [s0_id, starter_slots.size()])
		var hn: Array = hud.get("_slot_name_labels") as Array
		var hi: Array = hud.get("_slot_icons") as Array
		var hsub1: Label = _find(hud, "SlotSub1") as Label
		var hotbar_start_ok: bool = hn.size() == 4 and hi.size() == 4
		if hotbar_start_ok:
			hotbar_start_ok = (hn[0] as Label).text == "WALKIE-TALKIE" and (hn[1] as Label).text == "EMPTY" and (hn[2] as Label).text == "EMPTY" and (hn[3] as Label).text == "EMPTY" and (hi[0] as TextureRect).visible and (hi[0] as TextureRect).texture == UIArt.icon("radio") and not (hi[1] as TextureRect).visible and not (hi[2] as TextureRect).visible and not (hi[3] as TextureRect).visible and hsub1 != null and hsub1.text.begins_with("PWR ")
		_check(hotbar_start_ok, "Expansion M1 starter kit: HUD hotbar shows WALKIE-TALKIE + PWR read-out in slot 1, EMPTY in slots 2-4, radio icon only, and no flashlight icon")
	var hub_notif_box: Node = _find(hud, "Notifications") if hud != null else null
	var hub_notif_state: Dictionary = (hud.call("get_notification_state") as Dictionary) if hud != null else {}
	var hub_notif_txt: String = str(hub_notif_state.get("text", ""))
	_check(hub_notif_box != null and bool(hub_notif_state.get("is_command", false)) and hub_notif_txt.contains("SURFACE COMMAND:") and hub_notif_txt.contains("online") and hub_notif_txt.contains("descend"), "M5 live: hub entry queues a Surface Command instruction notification on the HUD ('%s')" % hub_notif_txt.substr(0, 180))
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
	# --- M3: HUD radio chip (walkie power/equip/charge states, PTT gating, traffic) ---
	await _probe_hud_radio(hud, gs, vs)
	# --- M4: live subtitle delivery from GameSession.net_show_subtitle (incl. Mimic hijack with walkie OFF) ---
	await _probe_subtitle_live(hud, gs)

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
	UIArt.reset_ui_sfx_stats()
	await _press(ui, "StartDescentButton")
	var in_facility: bool = await _wait_for_scene(gs, "facility", "", 8.0)
	await _frames(3)
	_check(UIArt.ui_sfx_count("ui_confirm") == 1 and UIArt.ui_sfx_count("ui_click") == 0 and UIArt.ui_sfx_count("ui_error") == 0, "M6.5 audio live: Start New Descent plays ui_confirm once on the persistent root as the scene swaps (click=%d confirm=%d error=%d)" % [UIArt.ui_sfx_count("ui_click"), UIArt.ui_sfx_count("ui_confirm"), UIArt.ui_sfx_count("ui_error")])
	_check(in_facility, "M2 loop: Start New Descent enters the facility")
	_check(str(gs.get("phase")) == "facility" and int(gs.get("floor_depth")) == 1, "M2 loop: facility floor 1 active (phase=%s floor=%d)" % [str(gs.get("phase")), int(gs.get("floor_depth"))])
	_check(int(gs.get("active_slot")) == 3, "M2 loop: active_slot stays 3 so the Airlock autosave targets slot 3")
	_check(_block_count(gs) == 0, "M2 loop: UI block count is 0 after the elevator transition (count=%d)" % _block_count(gs))
	_check(gs.get_node_or_null("SceneUI") == null, "M2 loop: HubUI freed after the transition")
	var hud_f: Node = gs.get_node_or_null("HUD")
	_check(hud_f != null and hud_f.is_in_group("hud"), "M2 loop: fresh HUD created for the facility")
	hud_f.call("_poll_state")
	var hud_f_body: Dictionary = hud_f.call("get_damage_state") as Dictionary
	_check(hud_f.get_node_or_null("HUDRoot/ZonePanel") == null and hud_f.get_node_or_null("HUDRoot/BodyStatus") != null and bool(hud_f.call("is_body_diagram_visible")) and str(hud_f_body.get("state", "")) == "intact", "M2 loop: facility HUD has no zone plate; the top-left body diagram replaces it and shows intact (state=%s visible=%s)" % [str(hud_f_body.get("state", "")), str(hud_f_body.get("visible", false))])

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

func _walkie_find_slot(lp: Node, item_id: String) -> int:
	if lp == null:
		return -1
	var inv: Variant = lp.get("inventory")
	if inv == null or not (inv is Object):
		return -1
	var sl: Variant = (inv as Object).get("slots")
	if typeof(sl) == TYPE_ARRAY:
		var arr: Array = sl as Array
		for i in range(arr.size()):
			if typeof(arr[i]) == TYPE_DICTIONARY and str((arr[i] as Dictionary).get("id", "")) == item_id:
				return i
	return -1


func _walkie_select_slot(lp: Node, index: int) -> void:
	if lp == null:
		return
	lp.set("selected_slot", clampi(index, 0, 3))


func _probe_hud_radio(hud: Node, gs: Node, vs: Node) -> void:
	print("[test_ui_save] M3+ HUD walkie / radio chip probe")
	var lp: Node = gs.get("local_player")
	_check(hud.has_method("get_radio_indicator_state") and hud.has_method("get_radio_indicator_text"), "M3 radio: HUD exposes get_radio_indicator_state()/text()")
	await _frames(2)
	var panel: PanelContainer = hud.get_node_or_null("HUDRoot/BottomCenter/RadioPanel") as PanelContainer
	_check(panel != null, "M3 radio: RadioPanel present in the HUD")
	if panel == null or lp == null:
		_check(false, "M3 radio: probe requires the live HUD and local player")
		return
	# Normalise: inputs released, traffic cleared.
	if Input.is_action_pressed("radio_transmit"):
		Input.action_release("radio_transmit")
	hud.call("_on_voice_radio_activity", false)
	var walkie_idx: int = _walkie_find_slot(lp, "walkie_talkie")
	var other_idx: int = _walkie_find_slot(lp, "stun_baton")
	if other_idx < 0 or other_idx == walkie_idx:
		other_idx = 1 if walkie_idx == 0 else 0
	_check(walkie_idx >= 0 and lp.has_method("set_walkie_power") and lp.get("walkie_on") != null, "M3 radio: live player carries a Walkie-Talkie with the walkie power API (walkie_on / set_walkie_power)")
	if walkie_idx < 0 or not lp.has_method("set_walkie_power"):
		return
	# Reset to the fresh-spawn state: walkie OFF, full charge, non-walkie slot selected.
	_walkie_select_slot(lp, other_idx)
	if bool(lp.get("walkie_on")):
		lp.call("set_walkie_power", false)
	lp.set("walkie_charge", 100.0)
	await _wait(0.35)
	await _frames(2)

	# --- (1) Walkie OFF (default): dim/rust OFF chip with charge, no RX/TX ---
	var st0: String = str(hud.call("get_radio_indicator_state"))
	var txt0: String = str(hud.call("get_radio_indicator_text"))
	_check(st0 == "off" and txt0 == "WALKIE OFF  ·  100%  ·  USE TO POWER ON", "M3 radio: powered-off walkie shows the OFF chip with charge ('%s' / '%s')" % [st0, txt0])
	_check(panel != null and panel.visible, "M3 radio: RadioPanel visible in the OFF state")
	_check(hud.get_node_or_null("HUDRoot/BottomCenter/RadioPanel/RadioRow/RadioBars") != null, "M3 radio: animated level bars present in the chip")
	# OFF while V is held: no TX, no hint state override; traffic is not shown while OFF.
	Input.action_press("radio_transmit")
	await _wait(0.25)
	hud.call("_on_voice_radio_activity", true, 0.5)
	await _frames(1)
	_check(str(hud.call("get_radio_indicator_state")) == "off" and not bool(lp.get("radio_active")), "M3 radio: holding V while OFF does not transmit or show RX (state=%s)" % str(hud.call("get_radio_indicator_state")))
	Input.action_release("radio_transmit")
	hud.call("_on_voice_radio_activity", false)
	await _wait(0.2)

	# --- (2) Walkie ON, NOT equipped: monitoring chip ---
	lp.call("set_walkie_power", true)
	await _wait(0.35)
	await _frames(2)
	var st1: String = str(hud.call("get_radio_indicator_state"))
	var txt1: String = str(hud.call("get_radio_indicator_text"))
	_check(bool(lp.get("walkie_on")) and not bool(lp.get("walkie_equipped")), "M3 radio: walkie stays ON across the other slot while unequipped (on=%s equipped=%s)" % [str(lp.get("walkie_on")), str(lp.get("walkie_equipped"))])
	_check(st1 == "monitoring" and txt1.begins_with("RADIO MONITORING  ·  ") and txt1.ends_with("%  ·  EQUIP + HOLD V TO REPLY"), "M3 radio: ON + unequipped shows the monitoring chip with charge ('%s' / '%s')" % [st1, txt1])

	# --- (3) RX traffic while unequipped: receiving chip with charge ---
	hud.call("_on_voice_radio_activity", true, 0.6)
	await _frames(1)
	var st_rx: String = str(hud.call("get_radio_indicator_state"))
	var txt_rx: String = str(hud.call("get_radio_indicator_text"))
	_check(st_rx == "rx" and txt_rx.begins_with("RADIO TRAFFIC  ·  RECEIVING  ·  ") and txt_rx.ends_with("%"), "M3 radio: remote traffic while monitoring shows RX chip with charge ('%s' / '%s')" % [st_rx, txt_rx])
	hud.call("_on_voice_radio_activity", false)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "monitoring", "M3 radio: activity off returns the chip to monitoring")

	# --- (4) PTT while unequipped: hint instead of TX, prioritised over RX ---
	Input.action_press("radio_transmit")
	await _wait(0.25)
	hud.call("_on_voice_radio_activity", true, 0.6)
	await _frames(1)
	var st_hint: String = str(hud.call("get_radio_indicator_state"))
	var txt_hint: String = str(hud.call("get_radio_indicator_text"))
	_check(st_hint == "hint_equip" and txt_hint == "EQUIP WALKIE + HOLD V TO REPLY", "M3 radio: holding V while unequipped shows the equip hint instead of transmitting ('%s' / '%s')" % [st_hint, txt_hint])
	_check(not bool(lp.get("radio_active")), "M3 radio: player.radio_active stays false while the walkie is not equipped")
	Input.action_release("radio_transmit")
	hud.call("_on_voice_radio_activity", false)
	await _wait(0.25)

	# --- (5) Walkie ON + equipped: ready chip ---
	_walkie_select_slot(lp, walkie_idx)
	await _wait(0.35)
	await _frames(2)
	_check(bool(lp.get("walkie_equipped")), "M3 radio: selecting the walkie slot marks it equipped")
	var st2: String = str(hud.call("get_radio_indicator_state"))
	var txt2: String = str(hud.call("get_radio_indicator_text"))
	_check(st2 == "ready" and txt2.begins_with("RADIO READY  ·  ") and txt2.ends_with("%  ·  HOLD V TO TALK"), "M3 radio: ON + equipped shows RADIO READY with charge ('%s' / '%s')" % [st2, txt2])

	# --- (6) Local PTT while equipped + ON: TX with PTT priority over RX ---
	Input.action_press("radio_transmit")
	await _wait(0.35)
	_check(bool(lp.get("radio_active")) == true, "M3 radio: holding V with the walkie equipped + ON sets local player.radio_active")
	_check(str(hud.call("get_radio_indicator_state")) == "tx", "M3 radio: chip switches to transmitting while PTT is held (state=%s)" % str(hud.call("get_radio_indicator_state")))
	var tx_txt: String = str(hud.call("get_radio_indicator_text"))
	var mic_ok: bool = bool(vs.get("mic_available"))
	if mic_ok:
		_check(tx_txt == "RADIO TRANSMITTING  ·  LIVE CHANNEL", "M3 radio: transmitting text with a microphone ('%s')" % tx_txt)
	else:
		_check(tx_txt == "RADIO KEYED  ·  NO MICROPHONE", "M3 radio: keyed-without-mic text in headless/no-mic mode ('%s')" % tx_txt)
	hud.call("_on_voice_radio_activity", true, 0.6)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "tx", "M3 radio: local PTT takes priority over incoming traffic")
	Input.action_release("radio_transmit")
	hud.call("_on_voice_radio_activity", false)
	await _wait(0.35)
	await _frames(2)
	_check(bool(lp.get("radio_active")) == false, "M3 radio: releasing V clears local player.radio_active")
	_check(str(hud.call("get_radio_indicator_state")) == "ready", "M3 radio: chip returns to ready after releasing PTT (state=%s)" % str(hud.call("get_radio_indicator_state")))

	# --- (7) Optional remote / Mimic radio traffic hooks (ON + equipped: rx -> ready) ---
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
	hud.call("_on_voice_radio_activity", true, 0.6)
	await _frames(1)
	_check(str(hud.call("get_radio_indicator_state")) == "rx" and str(hud.call("get_radio_indicator_text")).begins_with("RADIO TRAFFIC  ·  RECEIVING  ·  "), "M3 radio: activity pulse shows the RX chip with charge (state=%s text='%s')" % [str(hud.call("get_radio_indicator_state")), str(hud.call("get_radio_indicator_text"))])
	hud.call("_on_voice_radio_activity", false)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "ready", "M3 radio: activity off returns the chip to ready")
	hud.call("_on_voice_radio_activity", 0.8)
	await _frames(1)
	_check(str(hud.call("get_radio_indicator_state")) == "rx", "M3 radio: 0..1 level payload counts as active traffic")
	hud.call("_on_voice_radio_activity", {"active": false})
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "ready", "M3 radio: {active: false} clears traffic")
	hud.call("_on_voice_radio_activity")
	await _frames(1)
	_check(str(hud.call("get_radio_indicator_state")) == "rx", "M3 radio: payload-less activity signal starts a short pulse")
	await _wait(0.8)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "ready", "M3 radio: payload-less pulse expires back to ready")
	if not activity_signals.is_empty():
		var sig_name: String = str(activity_signals[0])
		_emit_voice_activity(vs, sig_name, true)
		await _frames(2)
		_check(str(hud.call("get_radio_indicator_state")) == "rx", "M3 radio: VoiceService.%s drives the traffic hint" % sig_name)
		_emit_voice_activity(vs, sig_name, false)
		await _frames(2)
		_check(str(hud.call("get_radio_indicator_state")) == "ready", "M3 radio: VoiceService.%s clears the traffic hint" % sig_name)

	# --- (8) Low charge warning (<= 20%): text includes the percentage ---
	lp.set("walkie_charge", 14.0)
	await _wait(0.25)
	await _frames(2)
	var st_low: String = str(hud.call("get_radio_indicator_state"))
	var txt_low: String = str(hud.call("get_radio_indicator_text"))
	_check(st_low == "low" and txt_low.begins_with("WALKIE LOW  ·  ") and txt_low.contains("%  ·  CHARGE WITH BATTERY PACK"), "M3 radio: low walkie charge shows the LOW warning with percentage ('%s' / '%s')" % [st_low, txt_low])
	# TX keeps priority while low and appends the charge percentage.
	Input.action_press("radio_transmit")
	await _wait(0.3)
	var txt_txlow: String = str(hud.call("get_radio_indicator_text"))
	var tx_low_ok: bool = str(hud.call("get_radio_indicator_state")) == "tx" and txt_txlow.ends_with("%") and (txt_txlow.begins_with("RADIO TRANSMITTING  ·  LIVE CHANNEL") or txt_txlow.begins_with("RADIO KEYED  ·  NO MICROPHONE"))
	_check(tx_low_ok, "M3 radio: transmitting on a low walkie keeps TX and appends the charge percentage ('%s')" % txt_txlow)
	Input.action_release("radio_transmit")
	await _wait(0.25)
	# Low warning also shows while the walkie is not equipped (monitoring suppressed).
	_walkie_select_slot(lp, other_idx)
	await _wait(0.25)
	lp.set("walkie_charge", 8.0)
	await _wait(0.25)
	await _frames(2)
	var st_low2: String = str(hud.call("get_radio_indicator_state"))
	var txt_low2: String = str(hud.call("get_radio_indicator_text"))
	_check(st_low2 == "low" and txt_low2.begins_with("WALKIE LOW  ·  ") and txt_low2.ends_with("%  ·  CHARGE WITH BATTERY PACK"), "M3 radio: low charge while unequipped still shows the LOW warning ('%s')" % txt_low2)

	# --- (9) Dead battery (0%): gameplay auto-off + DEAD chip, cannot power ON ---
	lp.set("walkie_charge", 0.0)
	await _wait(0.3)
	await _frames(2)
	var st_dead: String = str(hud.call("get_radio_indicator_state"))
	var txt_dead: String = str(hud.call("get_radio_indicator_text"))
	_check(not bool(lp.get("walkie_on")), "M3 radio: draining to 0% switches the gameplay walkie OFF")
	_check(st_dead == "dead" and txt_dead == "WALKIE DEAD  ·  USE BATTERY PACK + USE TO POWER ON", "M3 radio: 0% charge shows the DEAD chip ('%s' / '%s')" % [st_dead, txt_dead])
	_check(panel != null and panel.visible, "M3 radio: DEAD chip stays visible while the player is alive")
	Input.action_press("radio_transmit")
	await _wait(0.2)
	_check(str(hud.call("get_radio_indicator_state")) == "dead" and not bool(lp.get("radio_active")), "M3 radio: holding V on a dead walkie stays DEAD and does not transmit")
	Input.action_release("radio_transmit")
	lp.call("set_walkie_power", true)
	await _wait(0.2)
	_check(not bool(lp.get("walkie_on")) and str(hud.call("get_radio_indicator_state")) == "dead", "M3 radio: dead walkie cannot be powered ON before recharging")

	# --- (10) Dead player hides the chip; revive with the walkie left OFF -> OFF chip ---
	lp.set("walkie_charge", 100.0)
	await _wait(0.25)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "off", "M3 radio: restoring charge leaves the walkie OFF until powered on (state=%s)" % str(hud.call("get_radio_indicator_state")))
	lp.set("alive", false)
	await _wait(0.3)
	_check(str(hud.call("get_radio_indicator_state")) == "hidden" and panel != null and not panel.visible, "M3 radio: chip hides while the local player is dead")
	hud.call("_on_voice_radio_activity", true, 0.5)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "hidden", "M3 radio: incoming traffic does not unhide the chip while dead")
	hud.call("_on_voice_radio_activity", false)
	lp.set("alive", true)
	await _wait(0.35)
	await _frames(2)
	_check(str(hud.call("get_radio_indicator_state")) == "off" and panel != null and panel.visible, "M3 radio: chip returns to OFF when alive again (walkie left powered off)")
	# Leave the local player on the walkie slot with the walkie OFF for subsequent probes.
	_walkie_select_slot(lp, walkie_idx)
	await _wait(0.2)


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
	_check(fresh_status != null and fresh_status.text != "" and (fresh_status.get_theme_color("font_color") as Color).is_equal_approx(UIArt.WARNING), "M3 menu: disconnect message uses the warning colour")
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
	# Put a non-default chassis in the in-memory profile so profile loading is exercised
	# (the outer probe restores the profile snapshot afterwards).
	var pv0: Variant = nm.get("profile")
	var prof_inj_ok: bool = false
	if typeof(pv0) == TYPE_DICTIONARY:
		(pv0 as Dictionary)["chassis"] = "searcher"
		prof_inj_ok = true
	ui.call("open_terminal", "locker")
	await _frames(2)
	var locker_txt: String = _collect_labels(ui)
	var lock_title: String = _label_text(ui, "ModalTitle")
	_check(lock_title == "CHASSIS & OPTIC LOCKER", "M5 locker: modal title reads CHASSIS & OPTIC LOCKER ('%s')" % lock_title)
	_check(locker_txt.contains("Autonomous recon unit customization — every choice is copied by Mimics."), "M5 locker: intro frames customization as copied recon-unit choices")
	_check(locker_txt.contains("CHASSIS / BODY") and locker_txt.contains("FACE / OPTICS") and locker_txt.contains("PAINT JOB"), "M5 locker: three labeled sections present (CHASSIS / BODY, FACE / OPTICS, PAINT JOB)")
	# Chassis selector: 3 styles from NetworkManager.get_chassis_styles() (local fallback otherwise).
	var styles_ok: bool = false
	if nm.has_method("get_chassis_styles"):
		var cs_v: Variant = nm.call("get_chassis_styles")
		if typeof(cs_v) == TYPE_ARRAY:
			var cs_ids: Array = []
			for it in (cs_v as Array):
				if typeof(it) == TYPE_DICTIONARY:
					cs_ids.append(str((it as Dictionary).get("id", "")))
			styles_ok = cs_ids.has("recon") and cs_ids.has("bulwark") and cs_ids.has("searcher")
	_check(styles_ok, "M5 locker: NetworkManager.get_chassis_styles() exposes recon / bulwark / searcher")
	var b_recon: Button = _find(ui, "ChassisButton_recon") as Button
	var b_bulwark: Button = _find(ui, "ChassisButton_bulwark") as Button
	var b_searcher: Button = _find(ui, "ChassisButton_searcher") as Button
	_check(b_recon != null and b_bulwark != null and b_searcher != null, "M5 locker: three chassis selector buttons built (Recon / Bulwark / Searcher)")
	var preview: Control = _find(ui, "SuitPreview") as Control
	var cur_txt0: String = _label_text(ui, "LockerCurrentLabel")
	_check(prof_inj_ok and cur_txt0.contains("CHASSIS SEARCHER") and cur_txt0.contains("FACE ") and cur_txt0.contains("PAINT #"), "M5 locker: current chassis loaded from profile ('%s')" % cur_txt0)
	_check(preview != null and str(preview.get("chassis")) == "searcher" and b_searcher != null and _sb_bg(b_searcher, "normal").is_equal_approx(UIArt.AMBER_BG) and b_recon != null and not _sb_bg(b_recon, "normal").is_equal_approx(UIArt.AMBER_BG), "M5 locker: saved chassis button is selected (amber) and the preview shows that chassis")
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
	# Switching chassis updates the preview silhouette field, description and caption.
	var desc_before: String = _label_text(ui, "ChassisDescLabel")
	_check(desc_before != "" and not desc_before.begins_with("<missing"), "M5 locker: selected chassis description shown ('%s')" % desc_before)
	await _press(ui, "ChassisButton_bulwark")
	await _frames(1)
	_check(preview != null and str(preview.get("chassis")) == "bulwark" and _label_text(ui, "ChassisDescLabel") != desc_before and _label_text(ui, "SuitPreviewCaption").contains("BULWARK"), "M5 locker: selecting Bulwark updates preview chassis, description and caption ('%s')" % _label_text(ui, "ChassisDescLabel"))
	_check(b_bulwark != null and _sb_bg(b_bulwark, "normal").is_equal_approx(UIArt.AMBER_BG) and b_searcher != null and not _sb_bg(b_searcher, "normal").is_equal_approx(UIArt.AMBER_BG), "M5 locker: selected chassis button restyles (amber primary vs steel)")
	await _press(ui, "ChassisButton_searcher")
	await _frames(1)
	_check(preview != null and str(preview.get("chassis")) == "searcher", "M5 locker: switching to Searcher updates the preview chassis")
	await _press(ui, "ChassisButton_bulwark")
	await _frames(1)
	# Start from preset 1 (Signal Cyan) so the change to preset 2 (Hazard Orange) is always visible,
	# even when the saved profile already uses the Hazard Orange paint.
	await _press(ui, "SuitPreset1")
	await _frames(1)
	var cap_before: String = _label_text(ui, "SuitPreviewCaption")
	await _press(ui, "SuitPreset2")
	await _frames(1)
	var cap_after: String = _label_text(ui, "SuitPreviewCaption")
	_check(cap_before != cap_after and cap_after.contains("LIVE PREVIEW"), "M2 locker: selecting a preset updates the live preview ('%s' -> '%s')" % [cap_before, cap_after])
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
	var patch_v: Variant = ui.call("get_last_customization_patch")
	var patch: Dictionary = patch_v as Dictionary if typeof(patch_v) == TYPE_DICTIONARY else {}
	var pcol_v: Variant = patch.get("suit_color", null)
	var pcol_ok: bool = typeof(pcol_v) == TYPE_COLOR and absf((pcol_v as Color).r - 0.92) < 0.02 and absf((pcol_v as Color).g - 0.48) < 0.02
	_check(str(patch.get("chassis", "")) == "bulwark" and str(patch.get("visor", "")) == "split" and pcol_ok, "M5 locker: Apply sends {chassis, suit_color, visor} to NetworkManager.update_profile (%s)" % str(patch))
	var prof_now: Dictionary = nm.call("get_profile") as Dictionary
	_check(str(prof_now.get("visor", "")) == "split", "M2 locker: Apply writes visor 'split' to the profile")
	var col_v: Variant = prof_now.get("suit_color", null)
	var col_ok: bool = typeof(col_v) == TYPE_COLOR and absf((col_v as Color).r - 0.92) < 0.02 and absf((col_v as Color).g - 0.48) < 0.02 and absf((col_v as Color).b - 0.18) < 0.02
	_check(col_ok, "M2 locker: Apply writes the selected preset colour to the profile")
	_check(str(prof_now.get("chassis", "")) == "bulwark", "M5 locker: Apply persists chassis 'bulwark' to the profile (chassis=%s)" % str(prof_now.get("chassis", "<missing>")))
	_check(_label_text(ui, "LockerFeedbackLabel").begins_with("Applied"), "M2 locker: success feedback shown ('%s')" % _label_text(ui, "LockerFeedbackLabel"))
	_check(_label_text(ui, "LockerCurrentLabel").contains("FACE SPLIT") and _label_text(ui, "LockerCurrentLabel").contains("PAINT #") and _label_text(ui, "LockerCurrentLabel").contains("CHASSIS BULWARK"), "M2 locker: current look label refreshed after Apply ('%s')" % _label_text(ui, "LockerCurrentLabel"))
	# External profile_updated (roster sync / other terminal) refreshes chassis, face, paint + preview.
	ui.call("_on_profile_updated", {"chassis": "searcher", "suit_color": Color(0.2, 0.72, 0.65, 1.0), "visor": "halo"})
	await _frames(2)
	_check(_label_text(ui, "LockerCurrentLabel").contains("CHASSIS SEARCHER") and _label_text(ui, "LockerCurrentLabel").contains("FACE HALO") and preview != null and str(preview.get("chassis")) == "searcher", "M5 locker: profile_updated refreshes chassis/face/paint preview and current label")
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
	_check(battery_row.contains("NEXT LEVEL  +15% lamp battery capacity"), "M2 meta: battery row shows +15% per level for the chest lamp battery ('%s')" % battery_row.replace("\n", " "))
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
	var el_start_b: Button = _find(ui, "StartDescentButton") as Button
	var el_load_b: Button = _find(ui, "LoadSavedButton") as Button
	var el_head_icon: TextureRect = _find(ui, "ModalIcon") as TextureRect
	_check(el_start_b != null and el_start_b.icon == UIArt.icon("elevator") and el_load_b != null and el_load_b.icon == UIArt.icon("terminal"), "M3.5 hub: elevator Start / Load buttons carry elevator / terminal icons")
	_check(_sb_bg(el_start_b, "normal").is_equal_approx(UIArt.AMBER_BG) and _sb_bg(el_load_b, "normal").is_equal_approx(Color(0.145, 0.163, 0.137, 1.0)), "M3.5 hub: Start uses the amber primary plate, Load the steel default plate")
	_check(el_head_icon != null and el_head_icon.texture == UIArt.icon("elevator"), "M3.5 hub: elevator modal header shows the elevator icon")
	_check(_label_text(ui, "ModalHeaderNote").contains("AUTOSAVE AT EVERY AIRLOCK"), "M2 elevator: header notes autosave at Airlocks")
	_check(_btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 1", "M2 elevator: start button reflects GameSession.active_slot ('%s')" % _btn_text(ui, "StartDescentButton"))
	var el_click0: int = UIArt.ui_sfx_count("ui_click")
	var el_err0: int = UIArt.ui_sfx_count("ui_error")
	await _press(ui, "SlotButton3")
	await _frames(2)
	_check(UIArt.ui_sfx_count("ui_click") == el_click0 + 1 and UIArt.ui_sfx_count("ui_error") == el_err0, "M6.5 audio live: elevator save-slot plates play ui_click once (no error cue)")
	_check(int(gs.get("active_slot")) == 3, "M2 elevator: selecting slot 3 updates GameSession.active_slot")
	_check(_btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 3", "M2 elevator: start button text follows the selected slot ('%s')" % _btn_text(ui, "StartDescentButton"))
	_check(_btn_text(ui, "LoadSavedButton") == "LOAD SAVED RUN  ·  SLOT 3", "M2 elevator: load button text follows the selected slot ('%s')" % _btn_text(ui, "LoadSavedButton"))
	# Slot 3 is clean at this point (the sync suite deleted it).
	_check(_btn_disabled(ui, "LoadSavedButton"), "M2 elevator: Load disabled for an empty slot")
	_check(_btn_text(ui, "SlotButton3").contains("EMPTY"), "M2 elevator: empty slot button labelled EMPTY ('%s')" % _btn_text(ui, "SlotButton3"))
	var detail_empty: String = _collect_labels(_find(ui, "ElevatorDetailBox"))
	_check(detail_empty.contains("EMPTY SLOT"), "M2 elevator: detail panel explains the empty slot")
	_check(_label_text(ui, "ElevatorFeedbackLabel").contains("Slot 3 selected"), "M2 elevator: feedback line reflects the selection ('%s')" % _label_text(ui, "ElevatorFeedbackLabel"))
	# Even if a load press arrives for an empty/invalid slot, the handler answers with ui_error.
	UIArt.reset_ui_sfx_stats()
	await _press(ui, "LoadSavedButton")
	await _frames(1)
	_check(UIArt.ui_sfx_count("ui_error") == 1 and UIArt.ui_sfx_count("ui_click") == 0 and UIArt.ui_sfx_count("ui_confirm") == 0 and bool(ui.call("is_modal_open")), "M6.5 audio live: loading an empty slot plays ui_error once (no click/confirm) and keeps the elevator open")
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
	# M3.5: bunker art-pack styling (icons, plates, header icon).
	var vend_icons_ok: bool = true
	for oid2 in ["flashlight_overcharge", "suit_plating", "runner_serum", "med_gel", "convert_scrap"]:
		var buy_b: Button = _find(aui, "Buy_" + oid2) as Button
		if buy_b == null or buy_b.icon == null:
			vend_icons_ok = false
	_check(vend_icons_ok, "M3.5 airlock: every vending Buy button carries its item / currency icon")
	var buy_sp: Button = _find(aui, "Buy_suit_plating") as Button
	_check(_sb_bg(buy_sp, "normal").is_equal_approx(Color(0.145, 0.163, 0.137, 1.0)), "M3.5 airlock: unaffordable Buy button uses the neutral steel plate")
	var vend_head_icon: TextureRect = _find(aui, "ModalIcon") as TextureRect
	_check(vend_head_icon != null and vend_head_icon.texture == UIArt.icon("vending") and (_find(aui, "VendingResearchLabel") as Label).get_theme_font("font") == UIArt.font("mono"), "M3.5 airlock: vending header icon and mono balance read-out")
	var card_txt: String = _collect_labels(_find(aui, "OfferCard_suit_plating"))
	_check(card_txt.contains("LEVEL 0 / 2"), "M2 vending: upgrade card shows level pips text ('%s')" % card_txt.replace("\n", " "))
	# Grant run currency (host-local; broadcasts economy_changed / run_upgrades_changed).
	gs.call("add_run_currency", "research", 200)
	gs.call("add_run_currency", "scrap", 20)
	await _frames(3)
	_check(_label_text(aui, "VendingResearchLabel") == "200" and _label_text(aui, "VendingScrapLabel") == "20", "M2 vending: economy_changed refreshes the header (%s / %s)" % [_label_text(aui, "VendingResearchLabel"), _label_text(aui, "VendingScrapLabel")])
	_check(not _btn_disabled(aui, "Buy_suit_plating") and _btn_text(aui, "Buy_suit_plating") == "BUY  ·  50", "M2 vending: Suit Plating enabled once affordable")
	_check(not _btn_disabled(aui, "Buy_convert_scrap") and _btn_text(aui, "Buy_convert_scrap") == "RECYCLE 5 SCRAP", "M2 vending: Recycle Scrap enabled with >= 5 Scrap")
	var buy_sp_aff: Button = _find(aui, "Buy_suit_plating") as Button
	_check(buy_sp_aff != null and buy_sp_aff.icon != null and _sb_bg(buy_sp_aff, "normal").is_equal_approx(UIArt.AMBER_BG), "M3.5 airlock: affordable Buy button switches to the amber primary plate")
	# Buy Suit Plating (50)
	var sfx_conf0: int = UIArt.ui_sfx_count("ui_confirm")
	var sfx_click0: int = UIArt.ui_sfx_count("ui_click")
	await _press(aui, "Buy_suit_plating")
	await _frames(3)
	_check(UIArt.ui_sfx_count("ui_confirm") == sfx_conf0 + 1 and UIArt.ui_sfx_count("ui_click") == sfx_click0, "M6.5 audio live: a successful vending purchase plays ui_confirm once (no generic click cue)")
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
	var rdy_btn: Button = _find(aui, "ReadyToggleButton") as Button
	var rdy_head_icon: TextureRect = _find(aui, "ModalIcon") as TextureRect
	_check(rdy_btn != null and rdy_btn.icon == UIArt.icon("ready") and _sb_bg(rdy_btn, "normal").is_equal_approx(UIArt.MOSS_BG), "M3.5 airlock: Ready toggle is a moss success plate with the ready icon while not ready")
	_check(rdy_head_icon != null and rdy_head_icon.texture == UIArt.icon("ready"), "M3.5 airlock: ready-check modal header shows the ready icon")
	var banner: String = _label_text(aui, "ReadyBannerLabel")
	_check(banner.begins_with("READY CHECK") and banner.contains("0 / 1") and banner.contains("WAITING ON 1"), "M2 ready: banner shows the waiting state ('%s')" % banner)
	_check(_label_text(aui, "ReadyBannerSub").contains("Doors stay sealed until every survivor is ready. Host override is available."), "M2 ready: required note shown in the banner")
	var rows: Node = _find(aui, "ReadyList")
	var row_txt: String = _collect_labels(rows)
	_check(rows != null and rows.get_child_count() == 1 and row_txt.contains("WAITING"), "M2 ready: survivor list shows the local survivor waiting ('%s')" % row_txt)
	_check(not bool(gs.call("is_local_ready")), "M2 ready: local survivor starts not ready")
	var rdy_conf0: int = UIArt.ui_sfx_count("ui_ready_confirm")
	var rdy_click0: int = UIArt.ui_sfx_count("ui_click")
	await _press(aui, "ReadyToggleButton")
	await _frames(4)
	_check(UIArt.ui_sfx_count("ui_ready_confirm") == rdy_conf0 + 1 and UIArt.ui_sfx_count("ui_click") == rdy_click0, "M6.5 audio live: toggling ready ON plays ui_ready_confirm once (no generic click cue)")
	_check(bool(gs.call("is_local_ready")), "M2 ready: toggle calls GameSession.request_ready_toggle (now ready)")
	_check(_btn_text(aui, "ReadyToggleButton").begins_with("CANCEL READY"), "M2 ready: toggle flips to CANCEL READY ('%s')" % _btn_text(aui, "ReadyToggleButton"))
	var rdy_btn2: Button = _find(aui, "ReadyToggleButton") as Button
	_check(rdy_btn2 != null and rdy_btn2.icon == UIArt.icon("ready") and _sb_bg(rdy_btn2, "normal").is_equal_approx(UIArt.AMBER_BG), "M3.5 airlock: Ready toggle flips to the amber cancel plate once ready")
	banner = _label_text(aui, "ReadyBannerLabel")
	_check(banner.begins_with("ALL SURVIVORS READY") and banner.contains("DESCENDING IN"), "M2 ready: banner shows the all-ready countdown ('%s')" % banner)
	var row_txt2: String = _collect_labels(_find(aui, "ReadyList"))
	_check(row_txt2.contains("READY ✓"), "M2 ready: survivor row flips to READY ✓ ('%s')" % row_txt2)
	var st_count: Dictionary = gs.call("get_airlock_status") as Dictionary
	var cd: float = float(st_count.get("countdown", 0.0))
	_check(cd > 0.0 and cd <= 3.0, "M2 ready: 3-second countdown is running (%.2f s)" % cd)
	# Cancel before the countdown expires.
	var rdy_cancel_click0: int = UIArt.ui_sfx_count("ui_click")
	var rdy_conf1: int = UIArt.ui_sfx_count("ui_ready_confirm")
	await _press(aui, "ReadyToggleButton")
	await _frames(4)
	_check(UIArt.ui_sfx_count("ui_click") == rdy_cancel_click0 + 1 and UIArt.ui_sfx_count("ui_ready_confirm") == rdy_conf1, "M6.5 audio live: cancelling ready plays ui_click (no ready_confirm)")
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
	var ov_confirm: Button = _find(aui, "OverrideConfirmButton") as Button
	var ov_cancel: Button = _find(aui, "OverrideCancelButton") as Button
	var ov_head_icon: TextureRect = _find(aui, "ModalIcon") as TextureRect
	_check(ov_confirm != null and ov_confirm.icon == UIArt.icon("warning") and _sb_bg(ov_confirm, "normal").is_equal_approx(UIArt.RUST_BG), "M3.5 airlock: Confirm Override is a rust danger plate with a warning icon")
	_check(ov_cancel != null and _sb_bg(ov_cancel, "normal").a < 0.2 and ov_head_icon != null and ov_head_icon.texture == UIArt.icon("override"), "M3.5 airlock: override Cancel is a ghost button and the header shows the override icon")
	_check(_label_text(aui, "OverrideInfoLabel").contains("Ready-Check: 0 / 1 ready"), "M2 override: info line shows the ready count ('%s')" % _label_text(aui, "OverrideInfoLabel"))
	await _press(aui, "OverrideCancelButton")
	await _frames(2)
	_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0 and str(gs.get("scene_id")) == "airlock", "M2 override: Cancel closes the modal without descending")
	aui.call("open_terminal", "host_override")
	await _frames(2)
	UIArt.reset_ui_sfx_stats()
	await _press(aui, "OverrideConfirmButton")
	var descended: bool = await _wait_for_scene(gs, "facility", "", 8.0)
	await _frames(3)
	_check(UIArt.ui_sfx_count("ui_confirm") == 1 and UIArt.ui_sfx_count("ui_click") == 0 and UIArt.ui_sfx_count("ui_error") == 0, "M6.5 audio live: Confirm Override plays ui_confirm once on the persistent root as the airlock descends (click=%d confirm=%d error=%d)" % [UIArt.ui_sfx_count("ui_click"), UIArt.ui_sfx_count("ui_confirm"), UIArt.ui_sfx_count("ui_error")])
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
	var pframe: Control = _find(pm, "PauseFrame") as Control
	var ptitle: Label = _find(pm, "PauseTitle") as Label
	var pres: Button = _find(pm, "ResumeButton") as Button
	var pstatus: Label = _find(pm, "PauseStatusLabel") as Label
	_check(pframe != null and _sb_bg(pframe, "panel").is_equal_approx(UIArt.BG_RAISED), "M3.5 pause: PauseFrame uses the raised bunker dialog plate")
	_check(ptitle != null and ptitle.get_theme_font("font") == UIArt.font("display_bold") and (ptitle.get_theme_color("font_color") as Color).is_equal_approx(UIArt.AMBER), "M3.5 pause: PAUSED title uses the amber display_bold heading")
	_check(pres != null and _sb_bg(pres, "normal").is_equal_approx(UIArt.AMBER_BG) and pstatus != null and pstatus.get_theme_font("font") == UIArt.font("mono"), "M3.5 pause: Resume is the amber primary plate and the role line uses the mono read-out font")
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
		"players": {"probe_uuid": {"peer_id": 1, "name": "Probe", "inventory": [{"id": "walkie_talkie", "count": 1}, {"id": "stun_baton", "count": 1}, null, null], "health": 80.0, "battery": 70.0}},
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
	UIArt.reset_ui_sfx_stats()
	await _press(ui, "LoadSavedButton")
	var loaded: bool = await _wait_for_scene(gs, "airlock", "airlock_ui", 8.0)
	await _frames(3)
	_check(UIArt.ui_sfx_count("ui_confirm") == 1 and UIArt.ui_sfx_count("ui_click") == 0 and UIArt.ui_sfx_count("ui_error") == 0, "M6.5 audio live: Load Saved Run plays ui_confirm once on the persistent root as the scene swaps (click=%d confirm=%d error=%d)" % [UIArt.ui_sfx_count("ui_click"), UIArt.ui_sfx_count("ui_confirm"), UIArt.ui_sfx_count("ui_error")])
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


# ===========================================================================
# M3.5 probe: bunker art-pack theming (UIArt / ArtTheme, icons, CRT, hallucination)
# ===========================================================================

func _probe_art_theme_m35() -> void:
	print("[test_ui_save] M3.5 art & atmosphere probe (UIArt / theme / icons / CRT / hallucination)")
	var gs: Node = _autoload_node("GameSession")
	await _frames(2)
	_check(_autoload_node("GameSession") == gs and _block_count(gs) == 0, "M3.5 probe starts with 0 UI blocks")

	# --- Palette mirror of ART_DIRECTION §2.4 / ArtTheme ---
	_check(UIArt.AMBER.is_equal_approx(Color(0.820, 0.604, 0.263, 1.0)) and UIArt.RUST.is_equal_approx(Color(0.710, 0.384, 0.235, 1.0)) and UIArt.MOSS.is_equal_approx(Color(0.576, 0.631, 0.373, 1.0)) and UIArt.TEAL.is_equal_approx(Color(0.498, 0.639, 0.572, 1.0)), "M3.5 palette: UIArt mirrors the bunker accents (amber / rust / moss / CRT teal)")
	_check(UIArt.BG_PANEL.is_equal_approx(Color(0.094, 0.106, 0.090, 0.95)) and UIArt.BORDER.is_equal_approx(Color(0.290, 0.306, 0.267, 1.0)) and UIArt.TEXT.is_equal_approx(Color(0.847, 0.824, 0.753, 1.0)) and UIArt.WARNING.is_equal_approx(Color(0.851, 0.643, 0.255, 1.0)), "M3.5 palette: panels, borders, bone text and warning mirror ArtTheme")
	var art_theme_script: Script = null
	if ResourceLoader.exists("res://scripts/art/ui_theme.gd"):
		art_theme_script = load("res://scripts/art/ui_theme.gd") as Script
	if art_theme_script != null:
		var consts: Dictionary = art_theme_script.get_script_constant_map()
		var pairs: Array = [
			["BG_DEEP", UIArt.BG_DEEP], ["BG_PANEL", UIArt.BG_PANEL], ["BG_RAISED", UIArt.BG_RAISED],
			["BG_INSET", UIArt.BG_INSET], ["BORDER", UIArt.BORDER], ["BORDER_LIGHT", UIArt.BORDER_LIGHT],
			["TEXT", UIArt.TEXT], ["TEXT_DIM", UIArt.TEXT_DIM], ["TEXT_FAINT", UIArt.TEXT_FAINT],
			["DISABLED", UIArt.DISABLED], ["AMBER", UIArt.AMBER], ["AMBER_DIM", UIArt.AMBER_DIM],
			["AMBER_BG", UIArt.AMBER_BG], ["RUST", UIArt.RUST], ["RUST_BG", UIArt.RUST_BG],
			["MOSS", UIArt.MOSS], ["MOSS_BG", UIArt.MOSS_BG], ["TEAL", UIArt.TEAL], ["WARNING", UIArt.WARNING],
		]
		var mirror_ok: bool = true
		for pv in pairs:
			var pr: Array = pv as Array
			var cv: Variant = consts.get(str(pr[0]), null)
			if typeof(cv) != TYPE_COLOR or not (cv as Color).is_equal_approx(pr[1] as Color):
				mirror_ok = false
				print("  [info] UIArt palette drift on %s" % str(pr[0]))
		_check(mirror_ok, "M3.5 palette: all 19 UIArt constants match ArtTheme's palette")
		_check(UIArt.has_art_theme() and UIArt.theme() != null, "M3.5 art pack: ArtTheme builds and loads through UIArt")
	else:
		print("  [info] scripts/art/ui_theme.gd absent — built-in fallback palette in use")
	_check(UIArt.has_art_materials() and UIArt.crt_material(0.5) != null and UIArt.hallucination_material() != null, "M3.5 art pack: CRT + hallucination shader materials build through ArtMaterials")

	# --- Icons (ART_DIRECTION §11.4) ---
	var icon_names: Array[String] = ["footer_logo", "terminal", "host", "mic", "locker", "meta", "manual", "elevator", "vending", "ready", "override", "warning", "skull", "eye", "radio", "research", "scrap", "core", "health", "stamina", "battery", "power"]
	var icons_ok: bool = true
	for n in icon_names:
		if UIArt.icon(n) == null:
			icons_ok = false
			print("  [info] missing icon: %s" % n)
	_check(icons_ok, "M3.5 icons: all 22 SVG icons resolve through UIArt.icon()")
	var icon_map_ok: bool = UIArt.item_icon("walkie_talkie") == UIArt.icon("radio") and UIArt.item_icon("battery_pack") == UIArt.icon("battery") and UIArt.item_icon("power_cell") == UIArt.icon("power") and UIArt.item_icon("keycard") == UIArt.icon("override") and UIArt.item_icon("stun_baton") == UIArt.icon("warning") and UIArt.item_icon("motion_sensor") == UIArt.icon("eye") and UIArt.item_icon("research_data") == UIArt.icon("research") and UIArt.item_icon("scrap") == UIArt.icon("scrap")
	var icon_map_nonnull: bool = UIArt.item_icon("walkie_talkie") != null and UIArt.item_icon("battery_pack") != null and UIArt.item_icon("power_cell") != null and UIArt.item_icon("keycard") != null and UIArt.item_icon("stun_baton") != null and UIArt.item_icon("motion_sensor") != null and UIArt.item_icon("research_data") != null and UIArt.item_icon("scrap") != null
	_check(icon_map_ok and icon_map_nonnull and UIArt.ITEM_ICONS.size() == 8, "M3.5 icons: the 8 remaining inventory item ids map to the §11.4 icon set (walkie/battery/power/keycard/baton/sensor/research/scrap)")
	_check(not UIArt.ITEM_ICONS.has("flashlight") and UIArt.item_icon("flashlight") == null and UIArt.item_icon("") == null and UIArt.item_icon("no_such_item") == null, "Expansion M1 icons: removed handheld 'flashlight' is not an item icon key and item_icon() returns null for it / unknown ids")
	_check(UIArt.item_icon("not_a_real_item") == null and UIArt.icon("no_such_icon") == null and UIArt.button_variant("warn") == "primary", "M3.5 fallback: unknown items/icons return null and kinds map safely")

	# --- Main menu ---
	var menu_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	var menu_v: Variant = menu_script.new() if menu_script != null else null
	if menu_v is Control:
		var menu: Control = menu_v as Control
		menu.name = "M35MainMenu"
		root.add_child(menu)
		await _frames(2)
		_check(menu.theme != null and (not UIArt.has_art_theme() or menu.theme == UIArt.theme()), "M3.5 menu: bunker theme applied to the MainMenu root")
		var title: Label = _find(menu, "Title") as Label
		var tcol: Color = title.get_theme_color("font_color") if title != null else Color(0.0, 1.0, 1.0, 1.0)
		_check(title != null and title.get_theme_font("font") == UIArt.font("display_bold") and tcol.r >= tcol.b and not tcol.is_equal_approx(Color(0.9, 0.98, 1.0, 1.0)), "M3.5 menu: title uses the display_bold heading font and bone text (no cyan)")
		var logo: TextureRect = _find(menu, "TitleLogo") as TextureRect
		_check(logo != null and logo.texture == UIArt.icon("footer_logo"), "M3.5 menu: footer_logo crest icon in the title block")
		var host_btn: Button = _find(menu, "HostButton") as Button
		var join_btn: Button = _find(menu, "JoinButton") as Button
		var set_btn: Button = _find(menu, "HostSettingsButton") as Button
		_check(host_btn != null and host_btn.icon == UIArt.icon("host") and _sb_bg(host_btn, "normal").is_equal_approx(UIArt.AMBER_BG) and host_btn.text == "HOST GAME", "M3.5 menu: HOST GAME is the amber primary plate with a host icon")
		_check(join_btn != null and join_btn.icon == UIArt.icon("radio") and _sb_bg(join_btn, "normal").is_equal_approx(UIArt.MOSS_BG) and join_btn.text == "JOIN GAME", "M3.5 menu: JOIN GAME is the moss success plate with a radio icon")
		_check(set_btn != null and set_btn.icon == UIArt.icon("terminal") and _sb_bg(set_btn, "normal").a < 0.2, "M3.5 menu: HOST SETTINGS is a ghost button with a terminal icon")
		var m_crt: ColorRect = _find(menu, "CrtOverlay") as ColorRect
		_check(m_crt != null and m_crt.mouse_filter == Control.MOUSE_FILTER_IGNORE and m_crt.material is ShaderMaterial, "M3.5 menu: CRT overlay present, shader-backed and mouse-transparent")
		var m_crt_mat: ShaderMaterial = null
		if m_crt != null and m_crt.material is ShaderMaterial:
			m_crt_mat = m_crt.material as ShaderMaterial
		var menu_want: Dictionary = UIArt.crt_preset("menu")
		_check(m_crt != null and str(m_crt.get_meta("uiart_crt_preset", "")) == "menu" and _crt_param_ok(m_crt_mat, "menu") and float(menu_want.get("overlay", 0.0)) >= 0.40 and float(menu_want.get("overlay", 0.0)) <= 0.50, "CRT blend: menu overlay uses the tuned 'menu' preset (overlay 0.46, scanlines 0.19, light grain, gentle vignette)")
		var op_panel: Control = _find(menu, "OperatorPanel") as Control
		var op_glass: ColorRect = _glass_of(op_panel)
		var foot_panel: Control = _find(menu, "StatusFooter") as Control
		var foot_glass: ColorRect = _glass_of(foot_panel)
		var op_sb: StyleBox = op_panel.get_theme_stylebox("panel") if op_panel != null else null
		var op_round_ok: bool = op_sb is StyleBoxFlat and (op_sb as StyleBoxFlat).corner_radius_top_left == 4
		_check(op_glass != null and op_glass.material is ShaderMaterial and op_glass.mouse_filter == Control.MOUSE_FILTER_IGNORE and op_glass.get_index() == 0 and foot_glass != null and op_round_ok, "CRT blend: menu panels have slight CRT-rounded bezels with a glass layer behind their content")
		root.remove_child(menu)
		menu.free()
	else:
		_check(false, "M3.5 menu: main_menu.gd instantiable")
		await _frames(1)

	# --- HUD (icons, bars, hallucination shader, CRT overlay, hotbar) ---
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var hud_v: Variant = hud_script.new() if hud_script != null else null
	if hud_v is CanvasLayer:
		var thud: CanvasLayer = hud_v as CanvasLayer
		thud.name = "M35HUD"
		root.add_child(thud)
		await _frames(2)
		var hroot: Control = thud.get_node_or_null("HUDRoot") as Control
		_check(hroot != null and (not UIArt.has_art_theme() or hroot.theme == UIArt.theme()), "M3.5 HUD: bunker theme applied to HUDRoot")
		var t_panel: Control = thud.get_node_or_null("HUDRoot/TeamPanel") as Control
		_check(t_panel != null and _glass_of(t_panel) != null and (_glass_of(t_panel) as ColorRect).material is ShaderMaterial and thud.get_node_or_null("HUDRoot/Trim_TeamPanel") != null, "CRT blend: the kept squad plate carries CRT glass backing + old-equipment rivet trim")
		var t_osd: Label = _find(thud, "TeamOsdLabel") as Label
		_check(t_osd != null and t_osd.text == "SIG" and t_osd.get_theme_font("font") == UIArt.font("mono") and (t_osd.get_theme_color("font_color") as Color).a < 0.8, "CRT blend: tiny low-opacity mono OSD tag ('SIG') stays on the squad plate")
		var body_node: Control = thud.get_node_or_null("HUDRoot/BodyStatus") as Control
		var stamina_node: Control = thud.get_node_or_null("HUDRoot/BottomCenter/StaminaBar") as Control
		_check(body_node != null and stamina_node != null and thud.get_node_or_null("HUDRoot/ZonePanel") == null and thud.get_node_or_null("HUDRoot/ResourcesPanel") == null and thud.get_node_or_null("HUDRoot/VitalsPanel") == null and thud.get_node_or_null("HUDRoot/Trim_ZonePanel") == null and thud.get_node_or_null("HUDRoot/Trim_VitalsPanel") == null and thud.get_node_or_null("HUDRoot/Trim_ResourcesPanel") == null and _find(thud, "ControlsHint") == null, "HUD declutter: old ZonePanel / ResourcesPanel / VitalsPanel (+ trims, ControlsHint) are gone; BodyStatus + StaminaBar exist")
		var hall: ColorRect = thud.get_node_or_null("HUDRoot/HallucinationOverlay") as ColorRect
		var hall_mat: ShaderMaterial = null
		if hall != null and hall.material is ShaderMaterial:
			hall_mat = hall.material as ShaderMaterial
		_check(hall != null and hall.mouse_filter == Control.MOUSE_FILTER_IGNORE and (not UIArt.has_art_materials() or (hall_mat != null and hall_mat.shader != null)), "M3.5 HUD: hallucination overlay ignores the mouse and uses the ArtMaterials shader")
		thud.call("apply_hallucination", 2.0)
		await _frames(3)
		if hall_mat != null:
			var inten: float = float(hall_mat.get_shader_parameter("intensity"))
			_check(hall != null and hall.visible and inten > 0.01 and inten <= 0.8501, "M3.5 HUD: hallucination shader intensity ramps in under the 0.85 peak (%.3f)" % inten)
		else:
			_check(hall != null and hall.visible and hall.color.a > 0.0, "M3.5 HUD: hallucination fallback tint pulses when the shader is unavailable")
		var h_crt: ColorRect = thud.get_node_or_null("HUDRoot/CrtOverlay") as ColorRect
		_check(h_crt != null and h_crt.mouse_filter == Control.MOUSE_FILTER_IGNORE and h_crt.material is ShaderMaterial, "M3.5 HUD: subtle CRT overlay present, shader-backed and mouse-transparent")
		var h_crt_mat: ShaderMaterial = null
		if h_crt != null and h_crt.material is ShaderMaterial:
			h_crt_mat = h_crt.material as ShaderMaterial
		var hud_want: Dictionary = UIArt.crt_preset("hud")
		var hud_overlay_v: float = float(hud_want.get("overlay", 0.0))
		var hud_scan_v: float = float(hud_want.get("scanline", 0.0))
		_check(h_crt != null and str(h_crt.get_meta("uiart_crt_preset", "")) == "hud" and _crt_param_ok(h_crt_mat, "hud") and hud_overlay_v >= 0.28 and hud_overlay_v <= 0.36 and hud_scan_v >= 0.15 and hud_scan_v <= 0.24, "CRT blend: HUD overlay uses the restrained 'hud' preset (overlay 0.33, scanlines 0.18, light grain, never murky)")
		var removed_icons_ok: bool = true
		for rn in ["ResearchIcon", "ScrapIcon", "CoreIcon", "VitalIcon_health", "VitalIcon_stamina", "VitalIcon_battery"]:
			if _find(thud, rn) != null:
				removed_icons_ok = false
		_check(removed_icons_ok and thud.get("_bar_health") == null and thud.get("_bar_stamina") == null and thud.get("_bar_battery") == null and thud.get("_val_health") == null and thud.get("_val_stamina") == null and thud.get("_val_battery") == null and thud.get("_research_label") == null and thud.get("_scrap_label") == null and thud.get("_core_label") == null, "HUD declutter: no resource icons / vitals icons / health-stamina-battery bars / value labels / resource labels exist any more")
		# Hotbar item icons + mono names via a minimal fake inventory (no handheld flashlight item).
		var inv := _FakeInventory.new()
		inv.slots = [
			{"id": "stun_baton", "count": 1},
			{"id": "walkie_talkie", "count": 1},
			{"id": "battery_pack", "count": 2},
			null,
		]
		var fp := _FakePlayer.new()
		fp.inventory = inv
		# Drive the hotbar directly here; freeze the HUD's own 10 Hz poll so the (null)
		# GameSession.local_player of this standalone probe cannot overwrite the fake slots.
		thud.set_process(false)
		thud.call("_update_hotbar", fp)
		await _frames(1)
		var ic1: TextureRect = _find(thud, "SlotIcon1") as TextureRect
		var ic2: TextureRect = _find(thud, "SlotIcon2") as TextureRect
		var ic3: TextureRect = _find(thud, "SlotIcon3") as TextureRect
		var ic4: TextureRect = _find(thud, "SlotIcon4") as TextureRect
		_check(ic1 != null and ic1.visible and ic1.texture != null and ic1.texture == UIArt.icon("warning"), "M3.5 HUD: hotbar slot 1 shows the stun-baton warning icon (no flashlight icon exists any more)")
		_check(ic2 != null and ic2.visible and ic2.texture == UIArt.icon("radio"), "M3.5 HUD: hotbar slot 2 shows the walkie-talkie radio icon")
		_check(ic3 != null and ic3.visible and ic3.texture == UIArt.icon("battery") and ic4 != null and not ic4.visible, "M3.5 HUD: hotbar slot 3 shows the battery icon and the empty slot hides its icon")
		var names: Array = thud.get("_slot_name_labels") as Array
		var name1: Label = names[0] as Label if names.size() > 0 else null
		var name2: Label = names[1] as Label if names.size() > 1 else null
		_check(name1 != null and name1.text == "STUN BATON" and name2 != null and name2.text == "WALKIE-TALKIE" and name2.get_theme_font("font") == UIArt.font("mono"), "M3.5 HUD: hotbar item names stay intact in the mono read-out font ('%s' / '%s')" % [name1.text if name1 != null else "<missing>", name2.text if name2 != null else "<missing>"])
		var sub2: Label = _find(thud, "SlotSub2") as Label
		_check(sub2 != null and sub2.text == "PWR 100%  ·  OFF", "M3.5 HUD: hotbar walkie slot carries the charge/power read-out ('%s')" % (sub2.text if sub2 != null else "<missing>"))
		# Starter kit layout: Walkie-Talkie in slot 0, slots 1-3 empty.
		inv.slots = [{"id": "walkie_talkie", "count": 1}, null, null, null]
		fp.selected_slot = 0
		fp.walkie_on = false
		fp.walkie_charge = 100.0
		thud.call("_update_hotbar", fp)
		await _frames(1)
		var ic1b: TextureRect = _find(thud, "SlotIcon1") as TextureRect
		var ic2b: TextureRect = _find(thud, "SlotIcon2") as TextureRect
		var ic3b: TextureRect = _find(thud, "SlotIcon3") as TextureRect
		var ic4b: TextureRect = _find(thud, "SlotIcon4") as TextureRect
		var n1b: Label = (thud.get("_slot_name_labels") as Array)[0] as Label
		var n2b: Label = (thud.get("_slot_name_labels") as Array)[1] as Label
		var n3b: Label = (thud.get("_slot_name_labels") as Array)[2] as Label
		var n4b: Label = (thud.get("_slot_name_labels") as Array)[3] as Label
		var sub1b: Label = _find(thud, "SlotSub1") as Label
		var sub2b: Label = _find(thud, "SlotSub2") as Label
		_check(n1b.text == "WALKIE-TALKIE" and n2b.text == "EMPTY" and n3b.text == "EMPTY" and n4b.text == "EMPTY" and ic1b.visible and ic1b.texture == UIArt.icon("radio") and not ic2b.visible and not ic3b.visible and not ic4b.visible and sub1b.text == "PWR 100%  ·  OFF" and sub2b.text == "", "Expansion M1 hotbar: starter kit renders Walkie-Talkie + PWR read-out in slot 1 and EMPTY slots 2-4 with icons hidden ('%s' | '%s' | '%s' | '%s')" % [n1b.text, n2b.text, n3b.text, n4b.text])
		# All four slots empty: every slot renders EMPTY with its icon hidden, no charge sub-line.
		inv.slots = [null, null, null, null]
		thud.call("_update_hotbar", fp)
		await _frames(1)
		var empty_ok: bool = true
		for i in range(4):
			if ((thud.get("_slot_name_labels") as Array)[i] as Label).text != "EMPTY":
				empty_ok = false
			if ((thud.get("_slot_sub_labels") as Array)[i] as Label).text != "":
				empty_ok = false
			var eic: TextureRect = _find(thud, "SlotIcon%d" % (i + 1)) as TextureRect
			if eic == null or eic.visible or eic.texture != null:
				empty_ok = false
		_check(empty_ok, "Expansion M1 hotbar: all four empty slots render EMPTY with hidden icons and blank charge sub-lines (no stale item/icon or leftover walkie read-out)")
		# Restore the mixed layout for the glass check below.
		inv.slots = [{"id": "stun_baton", "count": 1}, {"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, null]
		fp.selected_slot = 0
		thud.call("_update_hotbar", fp)
		await _frames(1)
		var slot_panels: Array = thud.get("_slot_panels") as Array
		var slot0_glass: ColorRect = null
		if slot_panels.size() > 0:
			slot0_glass = _glass_of(slot_panels[0] as Control)
		_check(slot0_glass != null and slot0_glass.material is ShaderMaterial and slot0_glass.get_index() == 0, "CRT blend: hotbar slot plates carry a faint glass backing behind the slot read-out")
		fp.free()
		thud.queue_free()
		await _frames(1)
	else:
		_check(false, "M3.5 HUD: hud.gd instantiable")
		await _frames(1)

	# --- FieldManualPanel (standalone) ---
	var fm_script: Script = load("res://scripts/ui/field_manual.gd") as Script
	var fm_v: Variant = fm_script.new() if fm_script != null else null
	if fm_v is Control:
		var fm: Control = fm_v as Control
		fm.name = "M35FieldManual"
		root.add_child(fm)
		await _frames(2)
		var fm_frame: Control = _find(fm, "ManualFrame") as Control
		var fm_icon: TextureRect = _find(fm, "ManualIcon") as TextureRect
		var fm_rescan: Button = _find(fm, "RescanButton") as Button
		var fm_tab: Button = _find(fm, "Tab_all") as Button
		_check(fm_frame != null and _sb_bg(fm_frame, "panel").is_equal_approx(UIArt.BG_PANEL), "M3.5 manual: FieldManualPanel frame uses the bunker 'panel' plate")
		_check(fm_icon != null and fm_icon.texture == UIArt.icon("manual") and fm_rescan != null and fm_rescan.icon == UIArt.icon("eye") and fm_tab != null and fm_tab.icon != null, "M3.5 manual: header, tabs and RESCAN carry their §11.4 icons")
		_check(fm_tab != null and _sb_bg(fm_tab, "normal").is_equal_approx(UIArt.AMBER_BG), "M3.5 manual: the active tab uses the amber primary plate")
		var fm_glass: ColorRect = _glass_of(fm_frame)
		var fm_osd: Label = _find(fm, "ManualOsdLabel") as Label
		_check(fm_glass != null and fm_glass.visible and fm_glass.material is ShaderMaterial and fm_osd != null and fm_osd.text == "● CH 04  ·  ARCHIVE", "CRT blend: standalone FieldManual frame has inner CRT glass and an OSD channel tag")
		# M4: all 6 starter entries render as readable, scrollable dossier cards.
		var fm_entries: Array = fm.call("get_entries") as Array
		_check(fm_entries.size() >= 6, "M4 manual: Bestiary exposes all 6 starter entries (%d discovered)" % fm_entries.size())
		var fm_cards: int = _count_entry_cards(fm)
		_check(fm_cards >= 6 and fm_cards == fm_entries.size(), "M4 manual: every discovered entry renders as a dossier card (%d cards / %d entries)" % [fm_cards, fm_entries.size()])
		var fm_lore: Label = _find(fm, "Lore") as Label
		var lore_col: Color = fm_lore.get_theme_color("font_color") if fm_lore != null else Color(0, 0, 0, 1)
		_check(fm_lore != null and fm_lore.autowrap_mode != TextServer.AUTOWRAP_OFF and fm_lore.get_theme_font_size("font_size") >= 13 and lore_col.r >= 0.6 and lore_col.g >= 0.6, "M4 manual: card lore copy wraps at readable size/contrast")
		var fm_scroll: ScrollContainer = _find(fm, "EntryScroll") as ScrollContainer
		if fm_scroll != null:
			var vsb: VScrollBar = fm_scroll.get_v_scroll_bar()
			var scrollable: bool = vsb.max_value > vsb.page
			fm_scroll.scroll_vertical = 140
			await _frames(2)
			_check(scrollable and fm_scroll.scroll_vertical > 0, "M4 manual: entry list overflows the viewport and scrolls (max=%.0f page=%.0f scroll=%d)" % [vsb.max_value, vsb.page, fm_scroll.scroll_vertical])
			fm_scroll.scroll_vertical = 0
			await _frames(1)
		fm.call("set_filter", "trap")
		await _frames(1)
		var trap_cards: int = _count_entry_cards(fm)
		fm.call("set_filter", "enemy")
		await _frames(1)
		var enemy_cards: int = _count_entry_cards(fm)
		fm.call("set_filter", "all")
		await _frames(1)
		_check(trap_cards >= 1 and enemy_cards >= 1 and trap_cards + enemy_cards == fm_entries.size(), "M4 manual: trap/enemy tabs show disjoint subsets summing to all entries (%d trap + %d enemy = %d)" % [trap_cards, enemy_cards, fm_entries.size()])
		# Soft mechanics audit (lore/tips live in enemy/trap files, not owned by UI): printed for the report.
		var lore_all: String = ""
		for e_v in fm_entries:
			var e: Dictionary = e_v as Dictionary
			lore_all += " " + str(e.get("lore", "")) + " " + " ".join(e.get("survival_tips", []))
		var lc: String = lore_all.to_lower()
		print("  [info] Bestiary mechanics audit: mimic_lamp=%s mimic_voice=%s lurker_gaze=%s lurker_light=%s listener_noise=%s blast_failsafe=%s tripwire_crouch=%s vent_hallucination=%s" % [str(lc.contains("lamp")), str(lc.contains("voice")), str(lc.contains("gaze") or lc.contains("seen")), str(lc.contains("flashlight") or lc.contains("light")), str(lc.contains("noise") or lc.contains("sound")), str(lc.contains("failsafe")), str(lc.contains("crouch")), str(lc.contains("hallucination") or lc.contains("whisper"))])
		fm.call("set_compact", true)
		_check(fm_glass != null and not fm_glass.visible and fm_osd != null and not fm_osd.is_visible_in_tree(), "CRT blend: compact FieldManual (inside a host modal) drops its own glass layer and OSD tag")
		root.remove_child(fm)
		fm.free()
	else:
		_check(false, "M3.5 manual: field_manual.gd instantiable")
		await _frames(1)

	# --- HubUI terminal chrome (locker / meta / mic / elevator header) ---
	var hub_script: Script = load("res://scripts/ui/hub_ui.gd") as Script
	var hub_v: Variant = hub_script.new() if hub_script != null else null
	if hub_v is CanvasLayer:
		var thub: CanvasLayer = hub_v as CanvasLayer
		thub.name = "M35HubUI"
		root.add_child(thub)
		await _frames(2)
		var hub_root: Control = thub.get_node_or_null("HubUIRoot") as Control
		_check(hub_root != null and (not UIArt.has_art_theme() or hub_root.theme == UIArt.theme()), "M3.5 hub: bunker theme applied to the HubUI root")
		thub.call("open_terminal", "locker")
		await _frames(2)
		var h_frame: Control = _find(thub, "ModalFrame") as Control
		var h_icon: TextureRect = _find(thub, "ModalIcon") as TextureRect
		var h_title: Label = _find(thub, "ModalTitle") as Label
		_check(h_frame != null and _sb_bg(h_frame, "panel").is_equal_approx(UIArt.BG_RAISED), "M3.5 hub: modal frame uses the raised bunker dialog plate")
		var hub_glass: ColorRect = _glass_of(h_frame)
		var hub_sb: StyleBox = h_frame.get_theme_stylebox("panel") if h_frame != null else null
		var hub_radius_ok: bool = hub_sb is StyleBoxFlat and (hub_sb as StyleBoxFlat).corner_radius_top_left >= 5
		var hub_osd: Label = _find(thub, "ModalOsd") as Label
		var hub_crt: ColorRect = thub.get_node_or_null("HubUIRoot/CrtOverlay") as ColorRect
		var hub_crt_mat: ShaderMaterial = null
		if hub_crt != null and hub_crt.material is ShaderMaterial:
			hub_crt_mat = hub_crt.material as ShaderMaterial
		_check(hub_glass != null and hub_glass.visible and hub_glass.get_index() == 0 and hub_glass.material is ShaderMaterial and hub_glass.mouse_filter == Control.MOUSE_FILTER_IGNORE and hub_radius_ok, "CRT blend: hub modal frame has a rounded CRT bezel with a glass layer behind the content")
		_check(hub_osd != null and hub_osd.text == "● CH 02  ·  PLAY" and hub_crt != null and hub_crt.mouse_filter == Control.MOUSE_FILTER_IGNORE and str(hub_crt.get_meta("uiart_crt_preset", "")) == "modal" and _crt_param_ok(hub_crt_mat, "modal"), "CRT blend: hub modal shows a channel OSD tag and a restrained mouse-transparent CRT overlay above it")
		_check(h_icon != null and h_icon.texture == UIArt.icon("locker"), "M3.5 hub: locker modal header shows the locker icon")
		var hub_title_txt: String = _label_text(thub, "ModalTitle")
		var hub_body_txt: String = _collect_labels(thub)
		_check(hub_title_txt == "CHASSIS & OPTIC LOCKER" and hub_body_txt.contains("Autonomous recon unit customization — every choice is copied by Mimics."), "M5 hub: locker modal uses CHASSIS & OPTIC LOCKER title and recon-unit customization copy")
		_check(h_title != null and h_title.get_theme_font("font") == UIArt.font("display_bold") and (h_title.get_theme_color("font_color") as Color).is_equal_approx(UIArt.AMBER), "M3.5 hub: modal title uses the amber display_bold heading")
		var apply_btn: Button = _find(thub, "LockerApplyButton") as Button
		_check(apply_btn != null and apply_btn.icon == UIArt.icon("locker") and _sb_bg(apply_btn, "normal").is_equal_approx(UIArt.MOSS_BG), "M3.5 hub: APPLY TO PROFILE is a moss success plate with a locker icon")
		thub.call("close_modal")
		await _frames(2)
		thub.call("open_terminal", "meta_progression")
		await _frames(2)
		var m_icon: TextureRect = _find(thub, "ModalIcon") as TextureRect
		var meta_osd: Label = _find(thub, "ModalOsd") as Label
		var buy_btn: Button = _find(thub, "MetaBuy_vitality") as Button
		_check(m_icon != null and m_icon.texture == UIArt.icon("meta") and meta_osd != null and meta_osd.text == "● CH 03  ·  PLAY", "M3.5 hub: meta-progression modal header shows the meta icon and its CH 03 OSD tag")
		_check(buy_btn != null and (buy_btn.text == "MAXED" or buy_btn.icon == UIArt.icon("core")), "M3.5 hub: meta Buy button carries the core icon while purchasable")
		thub.call("close_modal")
		await _frames(2)
		thub.call("open_terminal", "mic_calibration")
		await _frames(2)
		var rec_btn: Button = _find(thub, "RecordButton") as Button
		var mic_icon: TextureRect = _find(thub, "ModalIcon") as TextureRect
		_check(rec_btn != null and rec_btn.icon == UIArt.icon("mic") and _sb_bg(rec_btn, "normal").is_equal_approx(UIArt.AMBER_BG) and mic_icon != null and mic_icon.texture == UIArt.icon("mic"), "M3.5 hub: mic-calibration header + RECORD button carry the mic icon on an amber plate")
		var mic_copy_txt: String = _collect_labels(thub)
		_check(mic_copy_txt.contains("voiceprint reference for this recon unit's recorder"), "M5 hub: mic calibration copy frames the sample as the recon unit's voiceprint recorder reference")
		thub.call("close_modal")
		await _frames(2)
		# M4: non-host (offline/menu) never instantiates HostSettingsUI — info modal only.
		var opened_hs_info: bool = bool(thub.call("open_terminal", "host_settings"))
		await _frames(2)
		_check(opened_hs_info and bool(thub.call("is_modal_open")) and not bool(thub.call("has_host_settings_open")) and _find(thub, "HostSettingsUI") == null, "M4 hub: non-host 'host_settings' opens the info modal and never instantiates HostSettingsUI")
		var client_info_txt: String = _collect_labels(thub)
		_check(client_info_txt.contains("Host only") and client_info_txt.contains("API keys never leave the host machine"), "M4 hub: client info modal explains that API keys stay on the host machine")
		thub.call("close_modal")
		await _frames(2)
		_check(not bool(thub.call("is_modal_open")) and _block_count(gs) == 0, "M3.5 hub: standalone HubUI modal probes leave 0 UI blocks")
		root.remove_child(thub)
		thub.free()
	else:
		_check(false, "M3.5 hub: hub_ui.gd instantiable")
		await _frames(1)

	# --- AirlockUI terminal chrome (vending header / offer icons) ---
	var aui_script: Script = load("res://scripts/ui/airlock_ui.gd") as Script
	var aui_v: Variant = aui_script.new() if aui_script != null else null
	if aui_v is CanvasLayer:
		var taui: CanvasLayer = aui_v as CanvasLayer
		taui.name = "M35AirlockUI"
		root.add_child(taui)
		await _frames(2)
		var aui_root: Control = taui.get_node_or_null("AirlockUIRoot") as Control
		_check(aui_root != null and (not UIArt.has_art_theme() or aui_root.theme == UIArt.theme()), "M3.5 airlock: bunker theme applied to the AirlockUI root")
		taui.call("open_terminal", "vending")
		await _frames(2)
		var a_icon: TextureRect = _find(taui, "ModalIcon") as TextureRect
		var r_label: Label = _find(taui, "VendingResearchLabel") as Label
		var b_med: Button = _find(taui, "Buy_med_gel") as Button
		_check(a_icon != null and a_icon.texture == UIArt.icon("vending"), "M3.5 airlock: vending modal header shows the vending icon")
		var a_frame: Control = _find(taui, "ModalFrame") as Control
		var a_glass: ColorRect = _glass_of(a_frame)
		var a_osd: Label = _find(taui, "ModalOsd") as Label
		var a_crt: ColorRect = taui.get_node_or_null("AirlockUIRoot/CrtOverlay") as ColorRect
		_check(a_glass != null and a_glass.visible and a_glass.get_index() == 0 and a_glass.material is ShaderMaterial and a_osd != null and a_osd.text == "● CH 06  ·  PLAY" and a_crt != null and a_crt.mouse_filter == Control.MOUSE_FILTER_IGNORE and str(a_crt.get_meta("uiart_crt_preset", "")) == "modal", "CRT blend: airlock vending modal has CRT glass backing, a CH 06 OSD tag and a mouse-transparent overlay")
		var vend_copy_txt: String = _collect_labels(taui)
		_check(vend_copy_txt.contains("supply fabricator upgrades for the whole squad of recon units"), "M5 airlock: vending copy frames the terminal as the squad's supply fabricator")
		_check(r_label != null and r_label.get_theme_font("font") == UIArt.font("mono"), "M3.5 airlock: vending balances use the mono read-out font")
		_check(b_med != null and b_med.icon == UIArt.icon("health") and b_med.text == "HEAL TEAM", "M3.5 airlock: Med-Gel Buy button keeps HEAL TEAM and carries the health icon")
		taui.call("close_modal")
		await _frames(2)
		_check(not bool(taui.call("is_modal_open")) and _block_count(gs) == 0, "M3.5 airlock: standalone AirlockUI modal probes leave 0 UI blocks")
		root.remove_child(taui)
		taui.free()
	else:
		_check(false, "M3.5 airlock: airlock_ui.gd instantiable")
		await _frames(1)

	# --- PauseMenu (standalone): raised dialog, amber title, primary resume, armed danger plate ---
	var pause_script: Script = load("res://scripts/ui/pause_menu.gd") as Script
	var pause_v: Variant = pause_script.new() if pause_script != null else null
	if pause_v is CanvasLayer:
		var pm: CanvasLayer = pause_v as CanvasLayer
		pm.name = "M35PauseMenu"
		root.add_child(pm)
		await _frames(2)
		var p_root: Control = pm.get_node_or_null("PauseRoot") as Control
		_check(p_root != null and (not UIArt.has_art_theme() or p_root.theme == UIArt.theme()), "M3.5 pause: bunker theme applied to the PauseMenu root")
		var p_frame: Control = _find(pm, "PauseFrame") as Control
		var p_title: Label = _find(pm, "PauseTitle") as Label
		var p_resume: Button = _find(pm, "ResumeButton") as Button
		var p_controls: Button = _find(pm, "ControlsButton") as Button
		var p_leave: Button = _find(pm, "LeaveButton") as Button
		var p_status: Label = _find(pm, "PauseStatusLabel") as Label
		var p_ctl_panel: Control = _find(pm, "ControlsPanel") as Control
		_check(p_frame != null and _sb_bg(p_frame, "panel").is_equal_approx(UIArt.BG_RAISED), "M3.5 pause: PauseFrame uses the raised bunker dialog plate")
		var p_glass: ColorRect = _glass_of(p_frame)
		var p_osd: Label = _find(pm, "PauseOsdLabel") as Label
		var p_crt: ColorRect = pm.get_node_or_null("PauseRoot/CrtOverlay") as ColorRect
		var p_crt_mat: ShaderMaterial = null
		if p_crt != null and p_crt.material is ShaderMaterial:
			p_crt_mat = p_crt.material as ShaderMaterial
		_check(p_glass != null and p_glass.visible and p_glass.get_index() == 0 and p_glass.material is ShaderMaterial and p_osd != null and p_osd.text == "● CH 00  ·  PAUSE", "CRT blend: pause frame has CRT glass backing and a PAUSE OSD tag")
		_check(p_crt != null and p_crt.mouse_filter == Control.MOUSE_FILTER_IGNORE and str(p_crt.get_meta("uiart_crt_preset", "")) == "pause" and _crt_param_ok(p_crt_mat, "pause"), "CRT blend: pause menu carries its own restrained CRT overlay (preset 'pause')")
		_check(p_title != null and p_title.get_theme_font("font") == UIArt.font("display_bold") and (p_title.get_theme_color("font_color") as Color).is_equal_approx(UIArt.AMBER), "M3.5 pause: PAUSED title uses the amber display_bold heading")
		_check(p_resume != null and _sb_bg(p_resume, "normal").is_equal_approx(UIArt.AMBER_BG) and p_status != null and p_status.get_theme_font("font") == UIArt.font("mono"), "M3.5 pause: Resume is the amber primary plate and the status line uses mono")
		_check(p_ctl_panel != null and _sb_bg(p_ctl_panel, "panel").is_equal_approx(UIArt.BG_INSET), "M3.5 pause: the control reference sits on a recessed inset plate")
		pm.call("open_menu")
		await _frames(1)
		await _press(pm, "LeaveButton")
		await _frames(1)
		_check(p_leave != null and p_leave.text == "CONFIRM LEAVE" and _sb_bg(p_leave, "normal").is_equal_approx(UIArt.RUST_BG), "M3.5 pause: arming Leave flips it to the rust danger plate")
		pm.call("close_menu")
		await _frames(1)
		_check(_block_count(gs) == 0, "M3.5 pause: standalone PauseMenu open/close leaves 0 UI blocks")
		root.remove_child(pm)
		pm.free()
	else:
		_check(false, "M3.5 pause: pause_menu.gd instantiable")
		await _frames(1)

	# --- Graceful fallback when the art pack is unavailable (temporarily unload UIArt's handles) ---
	var saved_checked: bool = UIArt._checked
	var saved_theme: Script = UIArt._theme_script
	var saved_lib: Script = UIArt._library_script
	var saved_mat: Script = UIArt._materials_script
	UIArt._checked = true
	UIArt._theme_script = null
	UIArt._library_script = null
	UIArt._materials_script = null
	var fb_btn := Button.new()
	UIArt.style_button(fb_btn, "warn")
	var fb_bg: Color = _sb_bg(fb_btn, "normal")
	var fb_font_ok: bool = fb_btn.get_theme_font("font") != null
	fb_btn.free()
	var fb_ctrl := Control.new()
	var fb_no_theme: bool = not UIArt.apply_theme(fb_ctrl)
	fb_ctrl.free()
	var fb_ok: bool = fb_bg.is_equal_approx(UIArt.AMBER_BG) and fb_font_ok and fb_no_theme and UIArt.crt_material(0.5) == null and UIArt.hallucination_material() == null
	UIArt._checked = saved_checked
	UIArt._theme_script = saved_theme
	UIArt._library_script = saved_lib
	UIArt._materials_script = saved_mat
	UIArt.reset_cache()
	_check(fb_ok and UIArt.has_art_theme() and UIArt.theme() != null, "M3.5 fallback: without the art pack, UIArt applies built-in bunker styleboxes, skips shaders and recovers cleanly")
	await _frames(1)


# ===========================================================================
# Walkie-Talkie HUD state-matrix probe (fake player doubles; deterministic)
# ===========================================================================

## Drives a standalone HUD with a fake local player and checks every walkie / radio
## chip state + the hotbar charge read-out. Synchronous while GameSession.local_player
## is swapped to the fake so the live tree is never affected.
func _probe_walkie_chip_states() -> void:
	print("[test_ui_save] Walkie HUD state matrix probe (fake player doubles)")
	var gs: Node = _autoload_node("GameSession")
	var vs: Node = _autoload_node("VoiceService")
	if gs == null:
		_check(false, "Walkie HUD: GameSession autoload required")
		return
	var saved_lp: Node = gs.get("local_player") as Node
	_check(saved_lp == null, "Walkie HUD: probe starts with no live local player in the main menu")
	if Input.is_action_pressed("radio_transmit"):
		Input.action_release("radio_transmit")
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var thud: CanvasLayer = hud_script.new() as CanvasLayer
	thud.name = "WalkieMatrixHUD"
	root.add_child(thud)
	await _frames(2)
	var fp := _FakePlayer.new()
	fp.name = "WalkieMatrixPlayer"
	var inv := _FakeInventory.new()
	inv.slots = [{"id": "stun_baton", "count": 1}, null, null, null]
	fp.inventory = inv
	root.add_child(fp)
	gs.set("local_player", fp)
	var panel: PanelContainer = thud.get_node_or_null("HUDRoot/BottomCenter/RadioPanel") as PanelContainer
	var names: Array = thud.get("_slot_name_labels") as Array
	var slot2_name: Label = null
	if names.size() > 1:
		slot2_name = names[1] as Label
	var sub2: Label = thud.find_child("SlotSub2", true, false) as Label
	var sub1: Label = thud.find_child("SlotSub1", true, false) as Label

	# (a) No Walkie-Talkie in the inventory -> chip hidden.
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "hidden" and panel != null and not panel.visible, "Walkie HUD: chip hidden when the player has no Walkie-Talkie")

	# (b) Walkie carried, powered OFF, 100% -> OFF chip.
	inv.slots = [{"id": "stun_baton", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null]
	fp.selected_slot = 0
	fp.walkie_on = false
	fp.walkie_charge = 100.0
	fp.walkie_equipped = false
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "off" and str(thud.call("get_radio_indicator_text")) == "WALKIE OFF  ·  100%  ·  USE TO POWER ON" and panel != null and panel.visible, "Walkie HUD: walkie carried but OFF -> OFF chip with 100%% ('%s')" % str(thud.call("get_radio_indicator_text")))
	# OFF with a custom charge value.
	fp.walkie_charge = 84.0
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "off" and str(thud.call("get_radio_indicator_text")) == "WALKIE OFF  ·  84%  ·  USE TO POWER ON", "Walkie HUD: OFF chip shows the current charge percentage ('%s')" % str(thud.call("get_radio_indicator_text")))
	# Incoming traffic is NOT shown while the walkie is OFF.
	thud.call("_on_voice_radio_activity", true, 0.6)
	_check(str(thud.call("get_radio_indicator_state")) == "off" and str(thud.call("get_radio_indicator_text")).begins_with("WALKIE OFF"), "Walkie HUD: incoming traffic does not show RX while the walkie is OFF")
	thud.call("_on_voice_radio_activity", false)
	# Holding V while OFF: no hint state, no TX.
	Input.action_press("radio_transmit")
	fp.radio_active = true
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "off", "Walkie HUD: V held while OFF stays on the OFF chip (state=%s)" % str(thud.call("get_radio_indicator_state")))
	fp.radio_active = false
	Input.action_release("radio_transmit")
	thud.call("_poll_state")

	# (c) ON + NOT equipped -> monitoring chip.
	fp.walkie_on = true
	fp.walkie_charge = 82.0
	fp.walkie_equipped = false
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "monitoring" and str(thud.call("get_radio_indicator_text")) == "RADIO MONITORING  ·  82%  ·  EQUIP + HOLD V TO REPLY", "Walkie HUD: ON + unequipped -> monitoring chip with charge ('%s')" % str(thud.call("get_radio_indicator_text")))
	# RX while unequipped.
	thud.call("_on_voice_radio_activity", true, 0.6)
	_check(str(thud.call("get_radio_indicator_state")) == "rx" and str(thud.call("get_radio_indicator_text")) == "RADIO TRAFFIC  ·  RECEIVING  ·  82%", "Walkie HUD: traffic while ON + unequipped -> RX chip with charge ('%s')" % str(thud.call("get_radio_indicator_text")))
	thud.call("_on_voice_radio_activity", false)
	_check(str(thud.call("get_radio_indicator_state")) == "monitoring", "Walkie HUD: traffic cleared -> back to monitoring")
	# PTT held while unequipped -> equip hint, prioritised over RX.
	Input.action_press("radio_transmit")
	thud.call("_poll_state")
	thud.call("_on_voice_radio_activity", true, 0.6)
	_check(str(thud.call("get_radio_indicator_state")) == "hint_equip" and str(thud.call("get_radio_indicator_text")) == "EQUIP WALKIE + HOLD V TO REPLY", "Walkie HUD: V held while unequipped -> equip hint, prioritised over RX ('%s')" % str(thud.call("get_radio_indicator_text")))
	thud.call("_on_voice_radio_activity", false)
	Input.action_release("radio_transmit")
	# Stale radio_active while unequipped is gated out.
	fp.radio_active = true
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "monitoring", "Walkie HUD: stale radio_active while unequipped is gated out (state=%s)" % str(thud.call("get_radio_indicator_state")))
	fp.radio_active = false
	thud.call("_poll_state")

	# (d) ON + equipped -> ready chip.
	fp.walkie_equipped = true
	fp.selected_slot = 1
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "ready" and str(thud.call("get_radio_indicator_text")) == "RADIO READY  ·  82%  ·  HOLD V TO TALK", "Walkie HUD: ON + equipped -> RADIO READY with charge ('%s')" % str(thud.call("get_radio_indicator_text")))
	# RX while equipped.
	thud.call("_on_voice_radio_activity", true, 0.6)
	_check(str(thud.call("get_radio_indicator_state")) == "rx" and str(thud.call("get_radio_indicator_text")) == "RADIO TRAFFIC  ·  RECEIVING  ·  82%", "Walkie HUD: traffic while ON + equipped -> RX chip with charge")
	thud.call("_on_voice_radio_activity", false)
	_check(str(thud.call("get_radio_indicator_state")) == "ready", "Walkie HUD: traffic cleared while equipped -> back to ready")

	# (e) ON + equipped + keyed -> TX chip, priority over RX.
	Input.action_press("radio_transmit")
	fp.radio_active = true
	thud.call("_poll_state")
	thud.call("_on_voice_radio_activity", true, 0.6)
	var mic_ok: bool = false
	if vs != null:
		var mv: Variant = vs.get("mic_available")
		mic_ok = typeof(mv) == TYPE_BOOL and bool(mv)
	var want_tx: String = "RADIO TRANSMITTING  ·  LIVE CHANNEL" if mic_ok else "RADIO KEYED  ·  NO MICROPHONE"
	_check(str(thud.call("get_radio_indicator_state")) == "tx" and str(thud.call("get_radio_indicator_text")) == want_tx, "Walkie HUD: ON + equipped + keyed -> TX chip with priority over RX ('%s')" % str(thud.call("get_radio_indicator_text")))
	thud.call("_on_voice_radio_activity", false)
	fp.radio_active = false
	Input.action_release("radio_transmit")
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "ready", "Walkie HUD: releasing PTT returns to ready")

	# (f) Low charge (<= 20%) while ON -> LOW warning with %.
	fp.walkie_equipped = false
	fp.selected_slot = 0
	fp.walkie_charge = 14.0
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "low" and str(thud.call("get_radio_indicator_text")) == "WALKIE LOW  ·  14%  ·  CHARGE WITH BATTERY PACK", "Walkie HUD: ON at 14%% (unequipped) -> LOW warning chip ('%s')" % str(thud.call("get_radio_indicator_text")))
	# Low + equipped + keyed: TX text is kept and the charge % is appended.
	fp.walkie_equipped = true
	fp.radio_active = true
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "tx" and str(thud.call("get_radio_indicator_text")) == (want_tx + "  ·  14%"), "Walkie HUD: low-charge TX keeps the TX text and appends the charge %% ('%s')" % str(thud.call("get_radio_indicator_text")))
	fp.radio_active = false
	fp.walkie_equipped = false
	fp.selected_slot = 0
	thud.call("_poll_state")

	# (g) 0% charge -> DEAD chip (even if walkie_on lingers true).
	fp.walkie_charge = 0.0
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "dead" and str(thud.call("get_radio_indicator_text")) == "WALKIE DEAD  ·  USE BATTERY PACK + USE TO POWER ON", "Walkie HUD: 0%% charge -> DEAD chip ('%s')" % str(thud.call("get_radio_indicator_text")))

	# (h) Dead player -> hidden; revive with the walkie OFF -> OFF chip.
	fp.alive = false
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "hidden" and panel != null and not panel.visible, "Walkie HUD: dead player hides the chip")
	fp.alive = true
	fp.walkie_charge = 100.0
	fp.walkie_on = false
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "off", "Walkie HUD: alive again with the walkie OFF -> OFF chip")

	# (i) Hotbar walkie slot read-out: % + OFF/ON; non-walkie slots stay clean.
	fp.selected_slot = 0
	fp.walkie_on = false
	fp.walkie_charge = 84.0
	fp.walkie_equipped = false
	thud.call("_poll_state")
	_check(sub2 != null and sub2.text == "PWR 84%  ·  OFF", "Walkie HUD: hotbar walkie slot shows 'PWR 84%%  ·  OFF' when OFF ('%s')" % (sub2.text if sub2 != null else "<missing>"))
	fp.walkie_on = true
	fp.walkie_charge = 82.0
	fp.selected_slot = 1
	fp.walkie_equipped = true
	thud.call("_poll_state")
	_check(sub2 != null and sub2.text == "PWR 82%  ·  ON" and slot2_name != null and slot2_name.text == "WALKIE-TALKIE", "Walkie HUD: hotbar walkie slot shows 'PWR 82%%  ·  ON' with the unchanged item name ('%s' / '%s')" % [(sub2.text if sub2 != null else "<missing>"), (slot2_name.text if slot2_name != null else "<missing>")])
	fp.walkie_charge = 14.0
	thud.call("_poll_state")
	_check(sub2 != null and sub2.text == "PWR 14%  ·  ON", "Walkie HUD: hotbar charge read-out follows the draining battery ('%s')" % (sub2.text if sub2 != null else "<missing>"))
	fp.walkie_charge = 0.0
	fp.walkie_on = false
	thud.call("_poll_state")
	_check(sub2 != null and sub2.text == "PWR 0%  ·  OFF", "Walkie HUD: hotbar walkie slot shows 'PWR 0%%  ·  OFF' on a dead battery ('%s')" % (sub2.text if sub2 != null else "<missing>"))
	_check(sub1 != null and sub1.text == "", "Walkie HUD: non-walkie hotbar slots keep an empty charge sub-line")

	# (j) Guarded reads: a player double without walkie_* properties defaults to OFF / 100%.
	var legacy := _LegacyPlayer.new()
	legacy.inventory = _FakeInventory.new()
	legacy.inventory.slots = [{"id": "walkie_talkie", "count": 1}, null, null, null]
	root.add_child(legacy)
	gs.set("local_player", legacy)
	thud.call("_poll_state")
	_check(str(thud.call("get_radio_indicator_state")) == "off" and str(thud.call("get_radio_indicator_text")) == "WALKIE OFF  ·  100%  ·  USE TO POWER ON", "Walkie HUD: missing walkie_* player properties fall back safely to OFF / 100%% ('%s')" % str(thud.call("get_radio_indicator_text")))

	# Restore the tree state.
	gs.set("local_player", saved_lp)
	if Input.is_action_pressed("radio_transmit"):
		Input.action_release("radio_transmit")
	root.remove_child(legacy)
	legacy.free()
	root.remove_child(fp)
	fp.free()
	thud.queue_free()
	await _frames(2)
	_check(gs.get("local_player") == saved_lp, "Walkie HUD: probe restored GameSession.local_player")


# ===========================================================================
# CRT / old-camera blend probe (presets, inline glass layer, fallback safety)
# ===========================================================================

func _probe_crt_blend() -> void:
	print("[test_ui_save] CRT / old-camera blend probe (presets, glass layer, fallback)")
	# --- Tuned presets live within the "old camera + modern readability" window ---
	var menu_p: Dictionary = UIArt.crt_preset("menu")
	var hud_p: Dictionary = UIArt.crt_preset("hud")
	var modal_p: Dictionary = UIArt.crt_preset("modal")
	var pause_p: Dictionary = UIArt.crt_preset("pause")
	var ranges_ok: bool = true
	var checks: Array = [
		[menu_p, 0.40, 0.50, 0.16, 0.22], [hud_p, 0.28, 0.36, 0.15, 0.22],
		[modal_p, 0.30, 0.38, 0.15, 0.20], [pause_p, 0.36, 0.44, 0.15, 0.20],
	]
	for cv in checks:
		var arr: Array = cv as Array
		var d: Dictionary = arr[0] as Dictionary
		var ov: float = float(d.get("overlay", -1.0))
		var sl: float = float(d.get("scanline", -1.0))
		var gr: float = float(d.get("grain", 1.0))
		var vg: float = float(d.get("vignette", 1.0))
		var fl: float = float(d.get("flicker", 0.0))
		if ov < float(arr[1]) or ov > float(arr[2]) or sl < float(arr[3]) or sl > float(arr[4]) or gr <= 0.0 or gr > 0.06 or vg > 0.60 or fl <= 0.0 or fl > 0.05:
			ranges_ok = false
	_check(ranges_ok, "CRT blend: menu / hud / modal / pause presets stay in the restrained range (overlay 0.28-0.50, scanline 0.15-0.22, light grain, gentle vignette, faint flicker)")
	_check(UIArt.crt_preset("bogus").is_empty() and int(menu_p.get("scanline_count", 0)) == 360 and int(hud_p.get("scanline_count", 0)) == 360, "CRT blend: unknown preset returns empty; presets pin the scanline count")

	# --- tune_crt_material applies preset + per-call overrides ---
	var mat: ShaderMaterial = UIArt.crt_material(0.5)
	_check(mat != null, "CRT blend: ArtMaterials CRT material loads")
	if mat != null:
		UIArt.tune_crt_material(mat, "hud", {"scanline": 0.21})
		var ov_v: Variant = mat.get_shader_parameter("overlay_strength")
		var sl_v: Variant = mat.get_shader_parameter("scanline_strength")
		var gr_v: Variant = mat.get_shader_parameter("grain_strength")
		var vg_v: Variant = mat.get_shader_parameter("vignette_strength")
		var fl_v: Variant = mat.get_shader_parameter("flicker_strength")
		_check(is_equal_approx(float(ov_v), 0.33) and is_equal_approx(float(sl_v), 0.21) and is_equal_approx(float(gr_v), 0.035) and is_equal_approx(float(vg_v), 0.45) and is_equal_approx(float(fl_v), 0.02), "CRT blend: tune_crt_material applies preset values plus explicit overrides (hud + scanline 0.21)")
		UIArt.tune_crt_material(mat, "menu")
		_check(is_equal_approx(float(mat.get_shader_parameter("overlay_strength")), 0.46) and is_equal_approx(float(mat.get_shader_parameter("scanline_strength")), 0.19), "CRT blend: tune_crt_material switches presets cleanly (menu)")

	# --- apply_crt_glass: reusable inner glass layer behind panel content ---
	var panel := PanelContainer.new()
	var glass: ColorRect = UIArt.apply_crt_glass(panel, 0.08)
	_check(glass != null and glass.name == "CrtGlass" and glass.mouse_filter == Control.MOUSE_FILTER_IGNORE and glass.material is ShaderMaterial and glass.get_index() == 0, "CRT blend: apply_crt_glass adds a mouse-transparent shader-backed 'CrtGlass' at index 0")
	var content := Label.new()
	content.name = "Content"
	panel.add_child(content)
	var again: ColorRect = UIArt.apply_crt_glass(panel, 0.05)
	var gm: ShaderMaterial = null
	if glass != null and glass.material is ShaderMaterial:
		gm = glass.material as ShaderMaterial
	_check(again == glass and glass != null and glass.get_index() == 0 and content.get_index() == 1 and panel.get_child_count() == 2 and gm != null and is_equal_approx(float(gm.get_shader_parameter("glass_strength")), 0.05), "CRT blend: apply_crt_glass is idempotent, updates strength and keeps the glass behind content")
	_check(UIArt.crt_glass_for(panel) == glass and UIArt.crt_glass_for(content) == null, "CRT blend: crt_glass_for returns the attached layer only for its panel")
	panel.free()
	_check(UIArt.apply_crt_glass(null, 0.08) == null, "CRT blend: apply_crt_glass(null) is a safe no-op")

	# --- style_crt_screen: rounded bezel + glass, background preserved ---
	var dlg := PanelContainer.new()
	var dlg_glass: ColorRect = UIArt.style_crt_screen(dlg, "dialog", 0.08, 5)
	var dlg_sb: StyleBox = dlg.get_theme_stylebox("panel")
	var dlg_round: bool = dlg_sb is StyleBoxFlat and (dlg_sb as StyleBoxFlat).corner_radius_top_left == 5 and (dlg_sb as StyleBoxFlat).corner_radius_bottom_right == 5
	_check(dlg_glass != null and dlg_round and _sb_bg(dlg, "panel").is_equal_approx(UIArt.BG_RAISED), "CRT blend: style_crt_screen keeps the bunker plate colour, rounds the CRT corners (radius 5) and attaches the glass layer")
	dlg.free()

	# --- Fallback: without the art pack, the screen overlay is skipped but the UI-owned glass shader still works ---
	var saved_checked: bool = UIArt._checked
	var saved_mat: Script = UIArt._materials_script
	UIArt._checked = true
	UIArt._materials_script = null
	var no_crt: ColorRect = UIArt.crt_overlay_rect(0.4, "CrtOverlay", "menu")
	var fb_panel := PanelContainer.new()
	var fb_glass: ColorRect = UIArt.apply_crt_glass(fb_panel, 0.06)
	var fb_ok: bool = no_crt == null and fb_glass != null and fb_glass.material is ShaderMaterial
	UIArt._checked = saved_checked
	UIArt._materials_script = saved_mat
	UIArt.reset_cache()
	_check(fb_ok and UIArt.crt_material(0.5) != null, "CRT blend: without the art pack the screen overlay is skipped safely while the UI-owned glass layer still works (and recovers)")
	fb_panel.free()
	await _frames(1)


# ===========================================================================
# M4: subtitle / Director UX probes
# ===========================================================================

## Live host probe: GameSession.net_show_subtitle -> HUD queue, including a Mimic radio-hijack
## line while the local Walkie-Talkie is OFF (subtitle shows, radio chip stays OFF/gated).
func _probe_subtitle_live(hud: Node, gs: Node) -> void:
	print("[test_ui_save] M4 subtitle + radio-hijack wiring probe (live host)")
	var lp: Node = gs.get("local_player")
	var panel: Control = hud.get_node_or_null("HUDRoot/BottomCenter/SubtitlePanel") as Control
	var sub_text: Label = _find(hud, "SubtitleText") as Label
	var sub_speaker: Label = _find(hud, "SubtitleSpeaker") as Label
	if lp == null or panel == null or sub_text == null or sub_speaker == null or not gs.has_method("net_show_subtitle"):
		_check(false, "M4 subtitles: live probe requires local player, subtitle widgets and GameSession.net_show_subtitle")
		return
	var walkie_idx: int = _walkie_find_slot(lp, "walkie_talkie")
	var other_idx: int = _walkie_find_slot(lp, "stun_baton")
	if other_idx < 0 or other_idx == walkie_idx:
		other_idx = 1 if walkie_idx == 0 else 0
	# Walkie OFF, sitting in the pocket: all radio output is gated.
	if Input.is_action_pressed("radio_transmit"):
		Input.action_release("radio_transmit")
	hud.call("_on_voice_radio_activity", false)
	_walkie_select_slot(lp, other_idx)
	if bool(lp.get("walkie_on")):
		lp.call("set_walkie_power", false)
	await _wait(0.3)
	await _frames(2)
	hud.call("_clear_all_subtitles")
	# (1) Mimic radio-hijack line through GameSession.net_show_subtitle while the walkie is OFF.
	gs.call("net_show_subtitle", "Mimic", "Operator? Is that you? Come toward the lift.", 0.85)
	await _wait(0.12)
	var st_t: Dictionary = hud.call("get_subtitle_state") as Dictionary
	var st_t_typed: int = int(st_t.get("typed", 0))
	var st_t_total: int = int(st_t.get("total", 0))
	var st_t_vis: String = str(st_t.get("visible_text", "?"))
	_check(panel.visible and str(st_t.get("speaker", "")) == "Mimic" and str(st_t.get("text", "")) == "Operator? Is that you? Come toward the lift." and str(st_t.get("phase", "")) == "typing" and sub_speaker.text == "MIMIC //" and st_t_typed > 0 and st_t_typed < st_t_total and sub_text.text.begins_with(st_t_vis), "M4 subtitles: net_show_subtitle() delivers a borderless Mimic line typing out while the walkie is OFF (typed=%d/%d text='%s' speaker='%s')" % [st_t_typed, st_t_total, sub_text.text, sub_speaker.text])
	_check(str(hud.call("get_radio_indicator_state")) == "off" and str(hud.call("get_radio_indicator_text")).begins_with("WALKIE OFF"), "M4 subtitles: radio chip stays OFF/gated while the Mimic line is shown (state=%s text='%s')" % [str(hud.call("get_radio_indicator_state")), str(hud.call("get_radio_indicator_text"))])
	# Hijack radio-audio activity must not un-gate the chip while the walkie is OFF.
	hud.call("_on_voice_radio_activity", true, 0.5)
	await _frames(1)
	_check(str(hud.call("get_radio_indicator_state")) == "off" and panel.visible, "M4 subtitles: traffic hint does not override the OFF chip and the subtitle stays visible")
	hud.call("_on_voice_radio_activity", false)
	# (2) A second speaker queues behind the active caption, then takes over.
	gs.call("net_show_subtitle", "Director", "It is learning your voice.", 0.8)
	await _frames(1)
	var st_q: Dictionary = hud.call("get_subtitle_state") as Dictionary
	_check(str(st_q.get("speaker", "")) == "Mimic" and int(st_q.get("queued", -1)) == 1, "M4 subtitles: a second speaker queues behind the active Mimic line (state=%s)" % str(st_q))
	var saw_hold: bool = false
	var saw_fade: bool = false
	var st_next: Dictionary = {}
	var deadline: int = Time.get_ticks_msec() + 6000
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.02).timeout
		var s: Dictionary = hud.call("get_subtitle_state") as Dictionary
		if str(s.get("speaker", "")) == "Mimic":
			if str(s.get("phase", "")) == "holding":
				saw_hold = true
			elif str(s.get("phase", "")) == "fading":
				saw_fade = true
		elif str(s.get("speaker", "")) == "Director":
			st_next = s
			break
	_check(saw_hold and saw_fade and str(st_next.get("text", "")) == "It is learning your voice.", "M4 subtitles: Mimic line types, holds and fades before the queued Director line takes over (hold=%s fade=%s director_typed=%d/%d)" % [str(saw_hold), str(saw_fade), int(st_next.get("typed", 0)), int(st_next.get("total", 0))])
	var st_end: Dictionary = {}
	var deadline2: int = Time.get_ticks_msec() + 6000
	while Time.get_ticks_msec() < deadline2:
		await create_timer(0.02).timeout
		var s2: Dictionary = hud.call("get_subtitle_state") as Dictionary
		if bool(s2.get("visible", true)) == false and int(s2.get("queued", -1)) == 0:
			st_end = s2
			break
	_check(not st_end.is_empty() and st_end.get("visible", true) == false and not panel.visible and int(st_end.get("queued", -1)) == 0, "M4 subtitles: caption hides once the queue drains")
	# Leave the walkie OFF on the walkie slot for the probes that follow.
	_walkie_select_slot(lp, walkie_idx)
	await _wait(0.2)


## Standalone HUD subtitle probe: multi-speaker FIFO queue, duration clamps, overflow,
## long-line trim/wrap bounds above prompt+hotbar, and clear on death / scene / phase.
func _probe_subtitle_ux() -> void:
	print("[test_ui_save] Subtitle UX probe (borderless green letters, typewriter, queue, wrap bounds, clear)")
	var gs: Node = _autoload_node("GameSession")
	if gs == null:
		_check(false, "Subtitle UX: GameSession autoload required")
		return
	var saved_lp: Node = gs.get("local_player") as Node
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var thud: CanvasLayer = hud_script.new() as CanvasLayer
	thud.name = "SubtitleUxHUD"
	root.add_child(thud)
	await _frames(2)
	var sub_panel: Control = thud.get_node_or_null("HUDRoot/BottomCenter/SubtitlePanel") as Control
	var sub_text: Label = _find(thud, "SubtitleText") as Label
	var sub_speaker: Label = _find(thud, "SubtitleSpeaker") as Label
	# --- Borderless CRT style: plain green mono letters, no plate/box anywhere behind them ---
	var sub_txt_col: Color = sub_text.get_theme_color("font_color") if sub_text != null else Color.BLACK
	var sub_mat: ShaderMaterial = (sub_text.material as ShaderMaterial) if sub_text != null else null
	var sub_scan: float = float(sub_mat.get_shader_parameter("scan_dark")) if sub_mat != null else -1.0
	var sub_shader_ok: bool = sub_mat != null and sub_mat.shader != null and sub_mat.shader.code.contains("scan_dark") and sub_mat.shader.code.contains("FRAGCOORD") and sub_scan >= 0.06 and sub_scan <= 0.2
	_check(sub_panel is VBoxContainer and sub_text != null and sub_speaker != null, "Subtitle UX: SubtitlePanel (borderless VBox) / SubtitleText / SubtitleSpeaker exist")
	_check(sub_panel is VBoxContainer and _count_plates(sub_panel) == 0 and sub_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE and sub_text.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Subtitle UX: borderless caption - no panel/plate/background/ColorRect behind the letters, mouse ignored")
	_check(sub_txt_col.g > 0.75 and sub_txt_col.g > sub_txt_col.r * 1.4 and sub_txt_col.g > sub_txt_col.b * 1.2, "Subtitle UX: body is bright phosphor-green mono text (#%s)" % sub_txt_col.to_html(false))
	_check(sub_text.get_theme_font("font") == UIArt.font("mono") and sub_text.get_theme_constant("outline_size") >= 3 and sub_text.get_theme_color("font_outline_color").a > 0.8, "Subtitle UX: mono font + dark outline/shadow for legibility over the 3D scene (no box)")
	_check(sub_shader_ok, "Subtitle UX: glyph material applies the old-TV scanline shader (scan_dark=%.2f flicker=%.3f)" % [sub_scan, float(sub_mat.get_shader_parameter("flicker")) if sub_mat != null else -1.0])
	# (a) First line: appears immediately, types out one-by-one with a blinking cursor.
	thud.call("show_subtitle", "Mimic", "Operator? Is that you? Come toward the light.", 0.85)
	var st0: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(st0.get("visible", false) == true and str(st0.get("text", "")) == "Operator? Is that you? Come toward the light." and str(st0.get("speaker", "")) == "Mimic" and int(st0.get("queued", -1)) == 0 and str(st0.get("phase", "")) == "typing" and int(st0.get("typed", -1)) == 0, "Subtitle UX: first show_subtitle() line starts typing immediately (state=%s)" % str(st0))
	_check(sub_panel != null and sub_panel.visible and sub_speaker != null and sub_speaker.visible and sub_speaker.text == "MIMIC //" and sub_text != null and sub_text.text == "_", "Subtitle UX: speaker prefix renders dim ('MIMIC //') and the typing line starts with a block cursor")
	await _wait(0.12)
	var st_a: Dictionary = thud.call("get_subtitle_state") as Dictionary
	var typed_a: int = int(st_a.get("typed", 0))
	var vis_a: String = str(st_a.get("visible_text", ""))
	_check(str(st_a.get("phase", "")) == "typing" and typed_a > 0 and typed_a < int(st_a.get("total", 0)) and sub_text.text == vis_a + ("_" if bool(st_a.get("cursor", false)) else ""), "Subtitle UX: text reveals character-by-character with a blinking cursor ('%s')" % sub_text.text)
	_check(bool(st_a.get("cursor", false)) == sub_text.text.ends_with("_"), "Subtitle UX: get_subtitle_state().cursor mirrors the visible cursor")
	await _wait(0.14)
	var st_b: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(int(st_b.get("typed", 0)) > typed_a, "Subtitle UX: typing progresses over time (%d -> %d chars)" % [typed_a, int(st_b.get("typed", 0))])
	# (b) Multiple speakers queue FIFO; blank lines are dropped; nothing replaces the active line.
	thud.call("show_subtitle", "Director", "It is learning your voice.", 0.8)
	thud.call("show_subtitle", "Radio", "Static clears for a second.", 0.85)
	thud.call("show_subtitle", "Mimic", "   ", 1.0)
	thud.call("show_subtitle", "Listener", "Something heavy drags across the corridor.", 0.8)
	var st1: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(str(st1.get("text", "")) == "Operator? Is that you? Come toward the light." and int(st1.get("queued", -1)) == 3 and str(st1.get("speaker", "")) == "Mimic", "Subtitle UX: queued lines wait behind the active one; blank lines are dropped (queued=%d)" % int(st1.get("queued", -1)))
	# Finish the active line: typing -> holding (full text, no cursor) -> fading (alpha drops) -> next.
	await _advance_sub_typing(thud)
	var st_hold: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(str(st_hold.get("phase", "")) == "holding" and int(st_hold.get("typed", -1)) == int(st_hold.get("total", -2)) and not bool(st_hold.get("cursor", true)) and sub_text.text == "Operator? Is that you? Come toward the light." and float(st_hold.get("remaining", 0.0)) > 0.1, "Subtitle UX: after typing completes the full line holds with no cursor (hold=%.2fs)" % float(st_hold.get("remaining", 0.0)))
	var fade_alpha: float = -1.0
	var deadline: int = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.02).timeout
		var sf: Dictionary = thud.call("get_subtitle_state") as Dictionary
		if str(sf.get("phase", "")) == "fading":
			# Alpha is applied on the frame after entering "fading"; sample one tick later.
			await create_timer(0.02).timeout
			if str((thud.call("get_subtitle_state") as Dictionary).get("phase", "")) == "fading":
				fade_alpha = sub_text.modulate.a
			break
	_check(fade_alpha > 0.0 and fade_alpha < 1.0, "Subtitle UX: line fades out over ~0.3 s before the next one starts (alpha=%.2f)" % fade_alpha)
	var got_dir: bool = await _poll_until(_sub_speaker_is.bind(thud, "Director"), 6.0)
	var st2: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(got_dir and str(st2.get("text", "")) == "It is learning your voice." and int(st2.get("queued", -1)) == 2 and str(st2.get("phase", "")) == "typing", "Subtitle UX: second speaker (Director) takes over after the first line fades (state=%s)" % str(st2))
	await _advance_sub_typing(thud)
	var got_radio: bool = await _poll_until(_sub_speaker_is.bind(thud, "Radio"), 6.0)
	var st3: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(got_radio and str(st3.get("text", "")) == "Static clears for a second.", "Subtitle UX: queued Radio line follows in order (state=%s)" % str(st3))
	await _advance_sub_typing(thud)
	var got_listener: bool = await _poll_until(_sub_speaker_is.bind(thud, "Listener"), 6.0)
	var st4: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(got_listener and str(st4.get("text", "")) == "Something heavy drags across the corridor." and int(st4.get("queued", -1)) == 0, "Subtitle UX: final queued Listener line becomes active last (state=%s)" % str(st4))
	await _advance_sub_typing(thud)
	var cleared: bool = await _poll_until(_sub_is_cleared.bind(thud), 6.0)
	var st5: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(cleared and st5.get("visible", true) == false and sub_panel != null and not sub_panel.visible and str(st5.get("text", "x")) == "", "Subtitle UX: caption clears after the last queued line expires")
	# (c) Duration handling: long -> 20 s max; tiny -> 0.8 s; non-positive -> default 3.5 s.
	thud.call("show_subtitle", "Mimic", "Long line.", 999.0)
	var cur_long: Dictionary = thud.get("_sub_current") as Dictionary
	var d_long: float = float(cur_long.get("duration", 0.0))
	_check(is_equal_approx(d_long, 20.0), "Subtitle UX: duration is clamped to 20 s max (%.2f)" % d_long)
	thud.call("show_subtitle", "Radio", "Tiny duration.", 0.01)
	thud.call("show_subtitle", "Radio", "Negative duration.", -4.0)
	var q: Array = thud.get("_sub_queue") as Array
	var d_short: float = float((q[0] as Dictionary).get("duration", 0.0)) if q.size() > 0 else -1.0
	var d_neg: float = float((q[1] as Dictionary).get("duration", 0.0)) if q.size() > 1 else -1.0
	_check(is_equal_approx(d_short, 0.8) and is_equal_approx(d_neg, 3.5), "Subtitle UX: tiny durations clamp to 0.8 s and non-positive durations default to 3.5 s (%.2f / %.2f)" % [d_short, d_neg])
	thud.call("clear_subtitle_queue")
	var st_cq: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(int(st_cq.get("queued", -1)) == 0 and str(st_cq.get("text", "")) == "Long line." and sub_panel != null and sub_panel.visible, "Subtitle UX: clear_subtitle_queue() empties the queue without touching the active caption")
	# (d) Queue overflow keeps the newest 8 waiting lines.
	thud.call("_clear_all_subtitles")
	for i in range(12):
		thud.call("show_subtitle", "Radio", "Overflow line %d" % i, 0.8)
	var st_ov: Dictionary = thud.call("get_subtitle_state") as Dictionary
	var q2: Array = thud.get("_sub_queue") as Array
	var first_q: String = str((q2[0] as Dictionary).get("text", "")) if q2.size() > 0 else ""
	var last_q: String = str((q2[q2.size() - 1] as Dictionary).get("text", "")) if q2.size() > 0 else ""
	_check(str(st_ov.get("text", "")) == "Overflow line 0" and int(st_ov.get("queued", -1)) == 8 and first_q == "Overflow line 4" and last_q == "Overflow line 11", "Subtitle UX: queue caps at 8 waiting lines and drops the oldest (queued=%d first='%s' last='%s')" % [int(st_ov.get("queued", -1)), first_q, last_q])
	# (e) Long line trimmed at a word boundary; label wraps with a 4-line guard.
	thud.call("_clear_all_subtitles")
	var long_raw: String = ""
	for i in range(18):
		long_raw += "The corridor breathes behind you while the mimic practices your name; "
	thud.call("show_subtitle", "Mimic", long_raw, 1.5)
	var st_trim: Dictionary = thud.call("get_subtitle_state") as Dictionary
	var trimmed: String = str(st_trim.get("text", ""))
	_check(trimmed.length() <= 241 and trimmed.ends_with("…") and not trimmed.contains("  "), "Subtitle UX: overlong line is trimmed to <= 240 chars at a word boundary with an ellipsis (len=%d)" % trimmed.length())
	_check(sub_text != null and sub_text.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART and sub_text.max_lines_visible <= 0 and sub_text.size_flags_horizontal == Control.SIZE_EXPAND_FILL, "Subtitle UX: caption label wraps the trimmed line (word-smart wrap, no max-lines clipping that would hide the body)")
	await _advance_sub_typing(thud)
	var st_trim2: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(sub_text != null and sub_text.text == trimmed and str(st_trim2.get("visible_text", "")) == trimmed and str(st_trim2.get("phase", "")) == "holding", "Subtitle UX: full trimmed line renders after typing completes (no truncation)")
	thud.call("_clear_all_subtitles")
	# (f) Fake player: prompt + long subtitle layout, death clear, scene/spawn clear.
	var fp := _FakePlayer.new()
	fp.name = "SubtitleUxPlayer"
	fp.inventory = _FakeInventory.new()
	fp.inventory.slots = [{"id": "stun_baton", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null]
	fp.current_prompt = "[E] Use the terminal"
	root.add_child(fp)
	gs.set("local_player", fp)
	thud.call("_poll_state")
	thud.call("show_subtitle", "Mimic", long_raw, 2.5)
	await _advance_sub_typing(thud)
	await _frames(2)
	var prompt_panel: Control = _find(thud, "PromptPanel") as Control
	var hotbar: Control = _find(thud, "Hotbar") as Control
	var box_ok: bool = false
	if sub_panel != null and prompt_panel != null and hotbar != null:
		var sub_top: float = sub_panel.global_position.y
		var sub_bottom: float = sub_top + sub_panel.size.y
		var prompt_top: float = prompt_panel.global_position.y
		var prompt_bottom: float = prompt_top + prompt_panel.size.y
		var hot_top: float = hotbar.global_position.y
		box_ok = sub_panel.visible and prompt_panel.visible and sub_top >= -0.5 and sub_bottom <= prompt_top + 1.0 and prompt_bottom <= hot_top + 1.0
	_check(box_ok, "Subtitle UX: wrapped subtitle stays above the interaction prompt and hotbar without overlap (sub_y=%.0f sub_h=%.0f prompt_y=%.0f hotbar_y=%.0f)" % [sub_panel.global_position.y if sub_panel != null else -1.0, sub_panel.size.y if sub_panel != null else -1.0, prompt_panel.global_position.y if prompt_panel != null else -1.0, hotbar.global_position.y if hotbar != null else -1.0])
	# Death clears the active caption + queue immediately.
	thud.call("_clear_all_subtitles")
	thud.call("show_subtitle", "Mimic", "Last words before the lights go out.", 5.0)
	thud.call("show_subtitle", "Director", "Signal lost.", 5.0)
	thud.call("_poll_state")
	await _frames(1)
	var st_predeath: Dictionary = thud.call("get_subtitle_state") as Dictionary
	fp.alive = false
	thud.call("_poll_state")
	var st_dead: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(st_predeath.get("visible", false) == true and int(st_predeath.get("queued", -1)) == 1 and st_dead.get("visible", true) == false and str(st_dead.get("text", "x")) == "" and int(st_dead.get("queued", -1)) == 0 and sub_panel != null and not sub_panel.visible, "Subtitle UX: death clears the active caption and the queue immediately")
	fp.alive = true
	thud.call("_poll_state")
	thud.call("show_subtitle", "Director", "Back on your feet.", 5.0)
	# Local player spawn / scene change clears captions.
	thud.call("show_subtitle", "Radio", "Queued line in the old scene.", 5.0)
	thud.call("_on_local_player_spawned", fp)
	await _frames(1)
	var st_spawn: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(st_spawn.get("visible", true) == false and int(st_spawn.get("queued", -1)) == 0 and str(st_spawn.get("text", "x")) == "", "Subtitle UX: local player spawn / scene change clears the active caption and queue")
	# Polled scene_id change clears too (simulate a stale previous scene id).
	thud.call("_poll_state")
	thud.call("show_subtitle", "Mimic", "Old floor taunt.", 5.0)
	thud.set("_last_scene_id", "hub")
	thud.call("_poll_state")
	await _frames(1)
	var st_scene: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(st_scene.get("visible", true) == false and str(thud.get("_last_scene_id")) == str(gs.get("scene_id")), "Subtitle UX: a scene_id change detected by the poll clears stale captions ('hub' -> '%s')" % str(gs.get("scene_id")))
	# Phase change handler clears before the next scene's HUD takes over.
	thud.call("show_subtitle", "Mimic", "Phase bleed line.", 5.0)
	thud.call("_on_phase_changed", "airlock")
	await _frames(1)
	var st_phase: Dictionary = thud.call("get_subtitle_state") as Dictionary
	_check(st_phase.get("visible", true) == false and int(st_phase.get("queued", -1)) == 0, "Subtitle UX: phase change clears captions before the next scene")
	# Restore tree.
	gs.set("local_player", saved_lp)
	root.remove_child(fp)
	fp.free()
	thud.queue_free()
	await _frames(2)
	_check(gs.get("local_player") == saved_lp, "Subtitle UX: probe restored GameSession.local_player")


# ===========================================================================
# M4: HostSettings degraded-mode messaging, badge flags, secret handling
# ===========================================================================

func _probe_host_settings_m4() -> void:
	print("[test_ui_save] M4 HostSettings degraded-mode / badge / secret-handling probe")
	var gs: Node = _autoload_node("GameSession")
	var ai: Node = _autoload_node("AIDirector")
	if gs == null or ai == null:
		_check(false, "M4 settings: GameSession + AIDirector autoloads required")
		return
	var cfg_path: String = "user://host_settings.cfg"
	var cfg_had: bool = FileAccess.file_exists(cfg_path)
	var cfg_backup: String = FileAccess.get_file_as_string(cfg_path) if cfg_had else ""
	var orig_settings: Dictionary = (ai.call("get_settings") as Dictionary).duplicate(true)
	var script: Script = load("res://scripts/ui/host_settings_ui.gd") as Script
	var hs: Control = script.new() as Control
	hs.name = "M4HostSettings"
	root.add_child(hs)
	await _frames(2)
	hs.call("open_panel")
	await _frames(2)
	# (1) Degraded-mode messaging: info banner, section captions, active-mode summary.
	var info: Label = _find(hs, "InfoBanner") as Label
	var info_txt: String = info.text if info != null else ""
	_check(info_txt.contains("never sent to clients") and info_txt.contains("heuristic") and info_txt.to_lower().contains("subtitle"), "M4 settings: info banner explains host-only keys and that heuristic Director + subtitles work without keys")
	var all_labels: String = _collect_labels(hs)
	_check(all_labels.contains("Without keys") and all_labels.contains("falls back to subtitles") and all_labels.contains("fails fast"), "M4 settings: section captions explain degraded mode (no Whisper upload, heuristic LLM fallback, TTS fast-fail to subtitles)")
	var summary_lbl: Label = _find(hs, "ModeSummaryLabel") as Label
	_check(summary_lbl != null and summary_lbl.text == str(hs.call("get_mode_summary")) and summary_lbl.text.begins_with("ACTIVE  ·  ") and summary_lbl.text.contains("MIMIC VOICE ONLY") and not summary_lbl.text.contains("SUBTITLES"), "M4 settings: active-mode summary line matches get_mode_summary() and says MIMIC VOICE ONLY ('%s')" % (summary_lbl.text if summary_lbl != null else "<missing>"))
	# Secret fields are masked.
	var acc_edit: LineEdit = _find(hs, "CloudflareAccountEdit") as LineEdit
	var cf_edit: LineEdit = _find(hs, "CloudflareTokenEdit") as LineEdit
	var llm_key_edit: LineEdit = _find(hs, "LlmKeyEdit") as LineEdit
	var tts_key_edit: LineEdit = _find(hs, "TtsKeyEdit") as LineEdit
	_check(cf_edit != null and cf_edit.secret and llm_key_edit != null and llm_key_edit.secret and tts_key_edit != null and tts_key_edit.secret and acc_edit != null and not acc_edit.secret, "M4 settings: Cloudflare token / LLM key / TTS key fields are masked (secret=true)")
	# (2) Degraded badges: no keys + flags on -> heuristic Director, no transcription, local TTS.
	var patch_empty: Dictionary = {
		"cloudflare_account_id": "", "cloudflare_api_token": "",
		"llm_endpoint_url": "", "llm_api_key": "",
		"director_enabled": true, "llm_enabled": true, "whisper_enabled": true,
		"tts_provider": "local_http", "tts_url": "http://127.0.0.1:8000", "tts_api_key": "",
	}
	_check(bool(ai.call("save_settings", patch_empty)), "M4 settings: AIDirector accepts the no-keys test configuration")
	await _frames(1)
	var wl: Label = _find(hs, "WhisperStatusLabel") as Label
	var ll: Label = _find(hs, "LlmStatusLabel") as Label
	var tl: Label = _find(hs, "TtsStatusLabel") as Label
	_check(wl != null and ll != null and tl != null and wl.text == "WHISPER NOT CONFIGURED" and ll.text == "LLM NOT CONFIGURED · HEURISTIC" and tl.text == "TTS LOCAL HTTP", "M4 settings: no-keys badges show Whisper off, heuristic LLM and local TTS ('%s' / '%s' / '%s')" % [wl.text if wl != null else "<missing>", ll.text if ll != null else "<missing>", tl.text if tl != null else "<missing>"])
	var sum0: String = str(hs.call("get_mode_summary"))
	_check(sum0.contains("DIRECTOR: HEURISTIC") and sum0.contains("TRANSCRIPTION: OFF") and sum0.contains("TTS: LOCAL HTTP") and sum0.contains("MIMIC VOICE ONLY") and summary_lbl != null and summary_lbl.text == sum0, "M4 settings: no-keys summary reads heuristic Director + transcription off + voice-only Mimic ('%s')" % sum0)
	var wb: PanelContainer = _find(hs, "WhisperStatusBadge") as PanelContainer
	var lb: PanelContainer = _find(hs, "LlmStatusBadge") as PanelContainer
	var tb: PanelContainer = _find(hs, "TtsStatusBadge") as PanelContainer
	_check(wb != null and wb.tooltip_text.contains("subtitle") and lb != null and lb.tooltip_text.contains("subtitle") and tb != null and tb.tooltip_text.contains("fails fast"), "M4 settings: degraded badges explain the fallback (subtitles / heuristic / TTS fast-fail) in tooltips")
	# (3) Fully configured + enabled badges + summary, and no secret leakage.
	var SENT_CF: String = "cf-SENTINEL-111111"
	var SENT_LLM: String = "llm-SENTINEL-222222"
	var SENT_TTS: String = "tts-SENTINEL-333333"
	var patch_keys: Dictionary = {
		"cloudflare_account_id": "acct-demo", "cloudflare_api_token": SENT_CF,
		"llm_endpoint_url": "https://llm.example.invalid/v1", "llm_api_key": SENT_LLM,
		"llm_model": "deepseek-v4.1-flash",
		"director_enabled": true, "llm_enabled": true, "whisper_enabled": true,
		"tts_provider": "openai", "tts_url": "https://tts.example.invalid/v1", "tts_api_key": SENT_TTS,
	}
	_check(bool(ai.call("save_settings", patch_keys)), "M4 settings: AIDirector accepts the fully-configured test configuration")
	await _frames(1)
	hs.call("open_panel")
	await _frames(1)
	_check(wl != null and ll != null and tl != null and wl.text == "WHISPER CONFIGURED" and ll.text == "LLM CONFIGURED" and tl.text == "TTS OPENAI CONFIGURED", "M4 settings: configured badges show Whisper + LLM + OpenAI TTS active ('%s' / '%s' / '%s')" % [wl.text if wl != null else "<missing>", ll.text if ll != null else "<missing>", tl.text if tl != null else "<missing>"])
	var sum1: String = str(hs.call("get_mode_summary"))
	_check(sum1.contains("DIRECTOR: LLM") and sum1.contains("TRANSCRIPTION: WHISPER") and sum1.contains("TTS: OPENAI"), "M4 settings: configured summary reads LLM Director + Whisper + OpenAI TTS ('%s')" % sum1)
	_check(summary_lbl != null and summary_lbl.text == sum1, "M4 settings: summary label refreshes with the saved configuration")
	var leak: bool = false
	var ltxt: String = _collect_labels(hs)
	for sentinel in ["SENTINEL", SENT_CF, SENT_LLM, SENT_TTS]:
		if ltxt.contains(str(sentinel)):
			leak = true
	for n in hs.find_children("*", "Control", true, false):
		var c: Control = n as Control
		if c != null and c.tooltip_text.contains("SENTINEL"):
			leak = true
	var status_lbl: Label = _find(hs, "StatusLabel") as Label
	if status_lbl != null and status_lbl.text.contains("SENTINEL"):
		leak = true
	_check(not leak, "M4 settings: configured secret values never appear in labels, tooltips or the mode summary")
	_check(acc_edit != null and acc_edit.text == "acct-demo" and cf_edit != null and cf_edit.text == SENT_CF and llm_key_edit != null and llm_key_edit.text == SENT_LLM and tts_key_edit != null and tts_key_edit.text == SENT_TTS, "M4 settings: fields are loaded from saved settings (masked inputs still hold values for save)")
	var hs_conf0: int = UIArt.ui_sfx_count("ui_confirm")
	var hs_click0: int = UIArt.ui_sfx_count("ui_click")
	await _press(hs, "SaveButton")
	await _frames(2)
	_check(UIArt.ui_sfx_count("ui_confirm") == hs_conf0 + 1 and UIArt.ui_sfx_count("ui_click") == hs_click0, "M6.5 audio live: HostSettings Save plays ui_confirm once (no generic click)")
	var status_txt: String = status_lbl.text if status_lbl != null else ""
	_check(status_txt.begins_with("Settings saved to user://host_settings.cfg") and not status_txt.contains("SENTINEL"), "M4 settings: Save status message confirms persistence without echoing any secret ('%s')" % status_txt)
	# (4) Enabled flags off with keys saved -> badges + summary reflect the flags.
	_check(bool(ai.call("save_settings", {"director_enabled": false, "llm_enabled": false, "whisper_enabled": false})), "M4 settings: flags-off patch saved")
	await _frames(1)
	_check(wl != null and ll != null and tl != null and wl.text == "WHISPER SAVED · DISABLED" and ll.text == "DIRECTOR DISABLED" and tl.text == "TTS OPENAI CONFIGURED", "M4 settings: disabled flags show saved-but-disabled Whisper, Director off, TTS still configured ('%s' / '%s' / '%s')" % [wl.text if wl != null else "<missing>", ll.text if ll != null else "<missing>", tl.text if tl != null else "<missing>"])
	var sum2: String = str(hs.call("get_mode_summary"))
	_check(sum2.contains("DIRECTOR: OFF") and sum2.contains("TRANSCRIPTION: OFF (SAVED)") and sum2.contains("MIMIC VOICE ONLY") and not sum2.contains("SUBTITLES"), "M4 settings: flags-off summary reflects disabled Director/Whisper while Mimic stays voice-only ('%s')" % sum2)
	_check(bool(ai.call("save_settings", {"director_enabled": true, "llm_enabled": false, "whisper_enabled": true})), "M4 settings: heuristic-mode patch saved")
	await _frames(1)
	_check(wl != null and ll != null and wl.text == "WHISPER CONFIGURED" and ll.text == "LLM SAVED · HEURISTIC MODE", "M4 settings: LLM saved but disabled shows heuristic mode ('%s' / '%s')" % [wl.text if wl != null else "<missing>", ll.text if ll != null else "<missing>"])
	var sum3: String = str(hs.call("get_mode_summary"))
	_check(sum3.contains("DIRECTOR: HEURISTIC") and sum3.contains("TRANSCRIPTION: WHISPER"), "M4 settings: heuristic-mode summary despite saved LLM key ('%s')" % sum3)
	_check(bool(ai.call("save_settings", {"llm_enabled": true, "tts_provider": "openai", "tts_api_key": ""})), "M4 settings: openai-without-key patch saved")
	await _frames(1)
	_check(tl != null and tl.text == "TTS OPENAI · KEY NEEDED" and str(hs.call("get_mode_summary")).contains("TTS: OPENAI (KEY NEEDED)"), "M4 settings: OpenAI TTS without key warns KEY NEEDED ('%s' / '%s')" % [tl.text if tl != null else "<missing>", str(hs.call("get_mode_summary"))])
	# Restore original settings + cfg file byte-for-byte.
	ai.call("save_settings", orig_settings)
	if cfg_had:
		var f: FileAccess = FileAccess.open(cfg_path, FileAccess.WRITE)
		if f != null:
			f.store_string(cfg_backup)
			f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))
	ai.call("load_settings")
	await _frames(1)
	var cfg_now_ok: bool = FileAccess.file_exists(cfg_path) == cfg_had
	if cfg_now_ok and cfg_had:
		cfg_now_ok = FileAccess.get_file_as_string(cfg_path) == cfg_backup
	hs.call("close_panel")
	await _frames(1)
	_check(cfg_now_ok and int(_block_count(gs)) == 0, "M4 settings: probe restored host_settings.cfg and released its UI block")
	root.remove_child(hs)
	hs.free()
	await _frames(1)


# ===========================================================================
# M5: Recon-robot story framing (main menu / HUD directive feed / notifications / death)
# ===========================================================================

func _probe_recon_story_ui() -> void:
	print("[test_ui_save] M5 recon-unit story framing probe (menu, directive feed, notifications)")
	var gs: Node = _autoload_node("GameSession")
	var nm: Node = _autoload_node("NetworkManager")
	if gs == null:
		_check(false, "M5 story: GameSession autoload required")
		return
	# --- Main menu framing ---
	var menu_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	var menu_v: Variant = menu_script.new() if menu_script != null else null
	if menu_v is Control:
		var menu: Control = menu_v as Control
		menu.name = "M5MainMenu"
		root.add_child(menu)
		await _frames(2)
		var sub_lbl: Label = _find(menu, "Subtitle") as Label
		_check(sub_lbl != null and sub_lbl.text == "AUTONOMOUS RECON UNITS  ·  8-UNIT CO-OP HORROR ROGUELITE", "M5 menu: tagline reframed for autonomous recon units ('%s')" % (sub_lbl.text if sub_lbl != null else "<missing>"))
		var menu_txt: String = _collect_labels(menu)
		_check(menu_txt.contains("RECON UNIT") and menu_txt.contains("UNIT DESIGNATION") and menu_txt.contains("SURFACE COMMAND UPLINK"), "M5 menu: operator panel reframed as RECON UNIT with UNIT DESIGNATION and uplink tag")
		var chassis_now: String = "recon"
		if nm != null:
			var pv: Variant = nm.get("profile")
			if typeof(pv) == TYPE_DICTIONARY:
				chassis_now = str((pv as Dictionary).get("chassis", "recon"))
		var suit_lbl: Label = _find(menu, "SuitLabel") as Label
		var suit_txt: String = suit_lbl.text if suit_lbl != null else "<missing>"
		_check(suit_lbl != null and suit_txt.contains("CHASSIS %s" % chassis_now.to_upper()) and suit_txt.contains("FACE ") and suit_txt.contains("PAINT #"), "M5 menu: unit panel summarises chassis / face / paint ('%s')" % suit_txt)
		_check(menu_txt.contains("Autonomous recon robot under Surface Command") and menu_txt.contains("Dead recon units still have a voice") and menu_txt.contains("Trust the chest lamp"), "M5 menu: recon-robot story copy in unit hint, field notes and tagline")
		var host_b: Button = _find(menu, "HostButton") as Button
		var join_b: Button = _find(menu, "JoinButton") as Button
		_check(host_b != null and host_b.text == "HOST GAME" and join_b != null and join_b.text == "JOIN GAME" and menu_txt.contains("Surface Command uplink"), "M5 menu: HOST GAME / JOIN GAME labels stay intact; helper copy mentions the Surface Command uplink")
		root.remove_child(menu)
		menu.free()
	else:
		_check(false, "M5 menu: main_menu.gd instantiable")
		await _frames(1)
	# --- HUD directive feed, command notifications, unit OSD tag, death overlay ---
	var saved_lp: Node = gs.get("local_player") as Node
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var thud: CanvasLayer = hud_script.new() as CanvasLayer
	thud.name = "M5StoryHUD"
	root.add_child(thud)
	await _frames(2)
	thud.call("_poll_state")
	var removed_ok: bool = thud.get_node_or_null("HUDRoot/ZonePanel") == null and thud.get_node_or_null("HUDRoot/ResourcesPanel") == null and thud.get_node_or_null("HUDRoot/VitalsPanel") == null
	for gone_name in ["DirectiveKicker", "ZoneOsdLabel", "UnitOsdLabel", "ObjectiveLabel", "DirectiveStripe", "ZoneLabel", "ControlsHint"]:
		if _find(thud, gone_name) != null:
			removed_ok = false
	_check(removed_ok, "M5 HUD declutter: instruction-feed zone plate, top-right resources + bottom-left vitals/controls hint are gone (no ZoneLabel / ObjectiveLabel / DirectiveStripe / OSD labels / ControlsHint nodes)")
	# Legacy update APIs stay safe internal no-ops: callers never crash, nothing renders.
	thud.call("_update_objective", "hub")
	var hub_obj: String = str(thud.get("_last_objective_text"))
	thud.call("_update_objective", "facility")
	var fac_obj: String = str(thud.get("_last_objective_text"))
	thud.call("_update_objective", "airlock")
	var air_obj: String = str(thud.get("_last_objective_text"))
	thud.call("_update_objective", "main_menu")
	var menu_obj: String = str(thud.get("_last_objective_text"))
	thud.call("_update_zone", "facility")
	var zone_txt: String = str(thud.get("_last_zone_text"))
	thud.call("_update_unit_osd")
	var osd_txt: String = str(thud.get("_unit_osd_text"))
	var labels_now: String = _collect_labels(thud)
	_check(hub_obj == "Prepare at the terminals, then ride the Descent Elevator to begin a run." and fac_obj == "Restore power, sync both consoles and reach the Airlock Elevator." and air_obj == "Spend Research at the Vending Terminal, Ready up at the Ready Console, then descend." and menu_obj == "" and zone_txt.begins_with("DESCENT") and osd_txt.begins_with("UNIT ") and osd_txt.ends_with("AUTONOMOUS"), "M5 HUD: objective / zone / unit-OSD update APIs stay safe and keep their text internally only (hub/facility/airlock phrases intact, cleared on menu)")
	_check(not labels_now.contains("Descent Elevator to begin") and not labels_now.contains("Restore power") and not labels_now.contains("VENDING TERMINAL") and not labels_now.contains("SURFACE COMMAND // INSTRUCTION FEED") and _find(thud, "ObjectiveLabel") == null, "M5 HUD: no objective / zone / OSD / directive text is rendered on the HUD (objective lives on the Hub/Airlock world screens)")
	# Notifications: borderless phosphor-green CRT letters (no plate), typed out one-by-one,
	# queued sequentially so a directive arriving mid-type waits its turn.
	var notif_box: Node = _find(thud, "Notifications")
	var feed: Node = _find(thud, "NotificationFeed")
	var n_pre: Label = _find(thud, "NotificationPrefix") as Label
	var n_body: Label = _find(thud, "NotificationText") as Label
	var cmd_body_txt: String = "Recover 3 Power Cells, sync both consoles, and reach the Airlock. Transmit all findings before unit loss."
	thud.call("post_notification", "SURFACE COMMAND: " + cmd_body_txt)
	thud.call("post_notification", "Walkie-Talkie ON — monitoring channel.")
	await _wait(0.15)
	await _frames(1)
	var ns0: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(notif_box != null and feed is VBoxContainer and _count_plates(feed) == 0 and feed.mouse_filter == Control.MOUSE_FILTER_IGNORE and n_pre != null and n_body != null and n_pre.mouse_filter == Control.MOUSE_FILTER_IGNORE and n_body.mouse_filter == Control.MOUSE_FILTER_IGNORE, "M5 HUD: notification feed is borderless (no panel/plate/ColorRect behind the letters), mouse ignored")
	_check(bool(ns0.get("active", false)) and bool(ns0.get("is_command", false)) and str(ns0.get("body", "")) == cmd_body_txt and str(ns0.get("text", "")) == "SURFACE COMMAND: " + cmd_body_txt and str(ns0.get("prefix", "")) == "SURFACE COMMAND //" and int(ns0.get("queued", -1)) == 1, "M5 HUD: Surface Command directive is the active borderless notification and the plain toast waits in the queue (active=%s queued=%d)" % [str(ns0.get("active", false)), int(ns0.get("queued", -1))])
	_check(n_pre != null and n_pre.visible and n_pre.text == "SURFACE COMMAND //" and n_body != null and n_body.visible and str(ns0.get("phase", "")) == "typing" and int(ns0.get("typed", 0)) > 0 and int(ns0.get("typed", 0)) < int(ns0.get("total", 0)) and n_body.text == str(ns0.get("visible_text", "?")) + ("_" if bool(ns0.get("cursor", false)) else ""), "M5 HUD: command text types out one-by-one under the amber-green prefix with a blinking cursor ('%s')" % (n_body.text if n_body != null else "<missing>"))
	var n_col: Color = n_body.get_theme_color("font_color") if n_body != null else Color.BLACK
	var n_mat: ShaderMaterial = (n_body.material as ShaderMaterial) if n_body != null else null
	var n_scan: float = float(n_mat.get_shader_parameter("scan_dark")) if n_mat != null else -1.0
	_check(n_col.g > 0.8 and n_col.g > n_col.r * 1.25 and n_body.get_theme_font("font") == UIArt.font("mono") and n_mat != null and n_mat.shader != null and n_mat.shader.code.contains("scan_dark") and n_mat.shader.code.contains("FRAGCOORD") and n_scan >= 0.06 and n_scan <= 0.2 and n_body.get_theme_constant("outline_size") >= 3, "M5 HUD: message letters are bright phosphor-green mono with the subtle old-TV glyph shader + dark outline (color=#%s scan_dark=%.2f)" % [n_col.to_html(false), n_scan])
	var vp_n: Vector2 = root.get_visible_rect().size
	var body_n: Control = thud.get_node_or_null("HUDRoot/BodyStatus") as Control
	var body_right: float = body_n.global_position.x + body_n.size.x if body_n != null else 0.0
	_check(n_body != null and n_body.autowrap_mode != TextServer.AUTOWRAP_OFF and notif_box != null and notif_box.size.x <= 690.0 and absf((notif_box.global_position.x + notif_box.size.x * 0.5) - vp_n.x * 0.5) < 2.0 and notif_box.global_position.y >= 60.0 and notif_box.global_position.y <= 96.0 and notif_box.global_position.y < vp_n.y * 0.4 and notif_box.global_position.x >= body_right, "M5 HUD: notification column moved up to top-centre (y=%.0f, was 128), clear of the top-left body diagram, ~680 px wide with word wrap (x=%.0f w=%.0f vp=%.0fx%.0f)" % [notif_box.global_position.y if notif_box != null else -1.0, notif_box.global_position.x if notif_box != null else -1.0, notif_box.size.x if notif_box != null else -1.0, vp_n.x, vp_n.y])
	var cmd_hold: bool = await _poll_until(_notif_phase_is.bind(thud, "holding"), 8.0, 0.02)
	var ns1: Dictionary = thud.call("get_notification_state") as Dictionary
	var cmd_rem: float = float(ns1.get("remaining", 0.0))
	_check(cmd_hold and bool(ns1.get("is_command", false)) and n_body.text == cmd_body_txt and not bool(ns1.get("cursor", true)) and str(ns1.get("phase", "")) == "holding" and cmd_rem > 4.6 and cmd_rem <= 5.6 and n_body.get_line_count() >= 1 and n_body.get_line_count() <= 3, "M5 HUD: typed command holds ~5.4 s before fading, wrapped to <= 3 lines with no cursor (hold=%.2fs lines=%d)" % [cmd_rem, n_body.get_line_count()])
	# Fast-forward the hold: fade (~0.3 s) then the queued plain toast starts.
	thud.set("_notif_timer", 0.04)
	var fade_a: float = -1.0
	var fade_deadline: int = Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < fade_deadline:
		await create_timer(0.02).timeout
		var sf: Dictionary = thud.call("get_notification_state") as Dictionary
		if str(sf.get("phase", "")) == "fading":
			# Alpha is applied on the frame after entering "fading"; sample one tick later.
			await create_timer(0.02).timeout
			if str((thud.call("get_notification_state") as Dictionary).get("phase", "")) == "fading":
				fade_a = n_body.modulate.a
			break
	_check(fade_a > 0.0 and fade_a < 1.0, "M5 HUD: command notification fades out over ~0.3 s before the next queued message starts (alpha=%.2f)" % fade_a)
	var toast_on: bool = await _poll_until(_notif_body_is.bind(thud, "Walkie-Talkie ON — monitoring channel."), 3.0, 0.02)
	var ns2: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(toast_on and not bool(ns2.get("is_command", true)) and not n_pre.visible and n_body.visible and n_body.get_theme_color("font_color").is_equal_approx(UIArt.PHOSPHOR) and n_body.get_theme_font_size("font_size") == 13 and int(ns2.get("queued", -1)) == 0 and str(ns2.get("phase", "")) == "typing", "M5 HUD: queued plain toast starts only after the command fades, green mono with no prefix (state phase=%s typed=%d/%d)" % [str(ns2.get("phase", "")), int(ns2.get("typed", 0)), int(ns2.get("total", 0))])
	thud.set("_notif_typed", 999.0)
	await _frames(2)
	var ns3: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(str(ns3.get("phase", "")) == "holding" and float(ns3.get("remaining", 0.0)) > 3.0 and float(ns3.get("remaining", 0.0)) <= 3.65 and n_body.text == "Walkie-Talkie ON — monitoring channel.", "M5 HUD: plain toast holds ~3.6 s after typing completes (hold=%.2fs)" % float(ns3.get("remaining", 0.0)))
	# Overlong generic notification is word-trimmed + wrapped, never clipped.
	var huge: String = ""
	for i in range(14):
		huge += "Telemetry packet archived on this unit; "
	thud.call("post_notification", huge)
	thud.set("_notif_timer", 0.03)
	var huge_active: bool = await _poll_until(_notif_is_long.bind(thud), 3.0, 0.02)
	thud.set("_notif_typed", 999.0)
	await _frames(2)
	var ns4: Dictionary = thud.call("get_notification_state") as Dictionary
	var huge_txt: String = n_body.text
	_check(huge_active and huge_txt.length() <= 191 and huge_txt.ends_with("…") and n_body.autowrap_mode != TextServer.AUTOWRAP_OFF and n_body.get_line_count() >= 1 and n_body.get_line_count() <= 4 and notif_box.size.x <= 690.0, "M5 HUD: overlong notifications are word-trimmed at a word boundary and wrapped inside the top column (len=%d lines=%d)" % [huge_txt.length(), n_body.get_line_count()])
	thud.set("_notif_timer", 0.01)
	await _poll_until(_notif_is_idle.bind(thud), 3.0, 0.02)
	# Queue cap: one active + at most 6 waiting; oldest waiting lines drop first.
	for i in range(9):
		thud.call("post_notification", "Queued packet %d" % i)
	await _frames(2)
	var ns5: Dictionary = thud.call("get_notification_state") as Dictionary
	var nq: Array = thud.get("_notif_queue") as Array
	var nq_first: String = str((nq[0] as Dictionary).get("body", "")) if nq.size() > 0 else ""
	var nq_last: String = str((nq[nq.size() - 1] as Dictionary).get("body", "")) if nq.size() > 0 else ""
	_check(str(ns5.get("body", "")) == "Queued packet 0" and int(ns5.get("queued", -1)) == 6 and nq_first == "Queued packet 3" and nq_last == "Queued packet 8", "M5 HUD: notification queue caps at 6 waiting messages and drops the oldest (queued=%d first='%s' last='%s')" % [int(ns5.get("queued", -1)), nq_first, nq_last])
	# Phase change (scene transition) clears the active message and the queue.
	thud.call("_on_phase_changed", "airlock")
	await _frames(1)
	var ns6: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(bool(ns6.get("active", true)) == false and int(ns6.get("queued", -1)) == 0 and not n_body.visible and not n_pre.visible, "M5 HUD: phase change clears active + queued notifications (no bleed into the next scene)")
	# Death overlay reframed for destroyed recon units.
	var fp := _FakePlayer.new()
	fp.name = "M5StoryPlayer"
	fp.inventory = _FakeInventory.new()
	fp.inventory.slots = [{"id": "stun_baton", "count": 1}, {"id": "walkie_talkie", "count": 1}, null, null]
	root.add_child(fp)
	gs.set("local_player", fp)
	thud.call("_poll_state")
	await _frames(2)
	var death_v: Variant = thud.get_node_or_null("HUDRoot/DeathOverlay")
	var death_hidden_ok: bool = not (death_v is Control) or not (death_v as Control).visible
	fp.alive = false
	thud.call("_poll_state")
	await _frames(1)
	var death_txt: String = _collect_labels(thud.get_node_or_null("HUDRoot/DeathOverlay"))
	_check(death_hidden_ok and death_v is Control and (death_v as Control).visible and death_txt.contains("UNIT LOST") and death_txt.contains("CHASSIS OFFLINE") and death_txt.contains("TELEMETRY ARCHIVED") and death_txt.contains("AWAITING RECOVERY AT AIRLOCK") and death_txt.contains("recorders still hear"), "M5 HUD: death overlay reframed as UNIT LOST / CHASSIS OFFLINE / telemetry archived / recovery at Airlock")
	fp.alive = true
	thud.call("_poll_state")
	await _frames(1)
	# Restore tree.
	gs.set("local_player", saved_lp)
	root.remove_child(fp)
	fp.free()
	thud.queue_free()
	await _frames(2)
	_check(gs.get("local_player") == saved_lp, "M5 story: probe restored GameSession.local_player")


# ===========================================================================
# HUD declutter probe (removed plates, body damage diagram, contextual stamina bar)
# ===========================================================================

## Player double for the declutter probe: carries the stat fields the HUD reads
## (health / max_health / stamina / max_stamina / sprinting) plus the usual hotbar fields.
class _HudStatPlayer:
	extends Node
	var selected_slot: int = 0
	var inventory: _FakeInventory = null
	var alive: bool = true
	var health: float = 100.0
	var max_health: float = 100.0
	var stamina: float = 100.0
	var max_stamina: float = 100.0
	var sprinting: bool = false
	var current_prompt: String = ""


func _probe_hud_declutter() -> void:
	print("[test_ui_save] HUD declutter probe (removed plates, body damage diagram, contextual stamina bar)")
	var gs: Node = _autoload_node("GameSession")
	if gs == null:
		_check(false, "HUD declutter: GameSession autoload required")
		return
	var saved_lp: Node = gs.get("local_player") as Node
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var hud_consts: Dictionary = hud_script.get_script_constant_map() if hud_script != null else {}
	var fade_delay: float = float(hud_consts.get("STAMINA_FADE_DELAY", -1.0))
	var fade_dur: float = float(hud_consts.get("STAMINA_FADE_DURATION", -1.0))
	var thud: CanvasLayer = hud_script.new() as CanvasLayer
	thud.name = "HudDeclutterHUD"
	root.add_child(thud)
	await _frames(2)
	var hroot: Control = thud.get_node_or_null("HUDRoot") as Control
	var fp := _HudStatPlayer.new()
	fp.name = "HudDeclutterPlayer"
	fp.inventory = _FakeInventory.new()
	fp.inventory.slots = [{"id": "walkie_talkie", "count": 1}, null, null, null]
	root.add_child(fp)
	gs.set("local_player", fp)
	thud.set_process(false)
	thud.call("_poll_state")
	await _frames(2)
	_check(_block_count(gs) == 0 and hroot != null, "HUD declutter: probe starts with 0 UI blocks and a HUDRoot")

	# --- (a) Obsolete HUD clutter is gone; kept widgets remain ---
	var removed_ok: bool = hroot != null
	for gone in ["ZonePanel", "ResourcesPanel", "VitalsPanel", "ControlsHint", "ZoneLabel", "ObjectiveLabel", "ObjectiveRow", "DirectiveStripe", "DirectiveKicker", "ZoneOsdLabel", "UnitOsdLabel", "ResearchIcon", "ScrapIcon", "CoreIcon", "VitalIcon_health", "VitalIcon_stamina", "VitalIcon_battery"]:
		if thud.find_child(gone, true, false) != null:
			removed_ok = false
	var no_old_fields: bool = thud.get("_bar_health") == null and thud.get("_bar_stamina") == null and thud.get("_bar_battery") == null and thud.get("_val_health") == null and thud.get("_val_stamina") == null and thud.get("_val_battery") == null and thud.get("_research_label") == null and thud.get("_scrap_label") == null and thud.get("_core_label") == null and thud.get("_zone_label") == null and thud.get("_objective_label") == null and thud.get("_objective_row") == null and thud.get("_unit_osd_label") == null and thud.get("_bar_value_labels") == null and thud.get("_battery_flash") == null
	_check(removed_ok and no_old_fields, "HUD declutter: ZonePanel / ResourcesPanel / VitalsPanel / ControlsHint and every old bar, value-label, resource, objective and OSD field are gone")
	var labels_all: String = _collect_labels(thud)
	_check(not labels_all.contains("HEALTH") and not labels_all.contains("STAMINA") and not labels_all.contains("BATTERY") and not labels_all.contains("RESEARCH") and not labels_all.contains("SCRAP") and not labels_all.contains("CORE DATA") and not labels_all.contains("Shift sprint") and not labels_all.contains("WASD move") and not labels_all.contains("SURFACE COMMAND HUB"), "HUD declutter: no numeric health / stamina / battery / resource read-out and no controls hint or zone text remains in any HUD label")
	var kept_ok: bool = _find(thud, "Hotbar") != null and _find(thud, "SlotSub1") != null and _find(thud, "RadioPanel") != null and _find(thud, "PromptPanel") != null and _find(thud, "SubtitlePanel") != null and _find(thud, "Notifications") != null and _find(thud, "TeamPanel") != null and _find(thud, "MotionSensorRadar") != null and _find(thud, "Crosshair") != null and _find(thud, "AirlockBanner") != null and _find(thud, "AutosaveStatusLabel") != null and _find(thud, "DeathOverlay") != null and _find(thud, "HallucinationOverlay") != null and _find(thud, "DamageVignette") != null and _find(thud, "PauseFallbackOverlay") != null
	_check(kept_ok, "HUD declutter: hotbar + walkie PWR read-out, radio chip, interaction prompt, subtitles, notifications, squad panel, motion sensor, crosshair, airlock banner / autosave, damage vignette, hallucination + death + pause overlays are all kept")
	# Old update APIs stay callable and safe (internal mirror only; nothing renders).
	thud.call("_on_economy_changed", 321, 45)
	var econ_mirror_ok: bool = int(thud.get("_last_research")) == 321 and int(thud.get("_last_scrap")) == 45
	thud.call("_on_profile_updated_hud", {})
	thud.call("_update_zone", "hub")
	thud.call("_update_objective", "hub")
	thud.call("_update_unit_osd")
	thud.call("_update_resources")
	var mirror_ok: bool = econ_mirror_ok and int(thud.get("_last_research")) == int(gs.get("research_total")) and int(thud.get("_last_scrap")) == int(gs.get("scrap_total")) and int(thud.get("_last_core")) >= 0 and str(thud.get("_last_zone_text")) == "SURFACE COMMAND HUB" and str(thud.get("_last_objective_text")).begins_with("Prepare at the terminals") and str(thud.get("_unit_osd_text")).begins_with("UNIT ")
	_check(mirror_ok and not _collect_labels(thud).contains("Prepare at the terminals") and not _collect_labels(thud).contains("321"), "HUD declutter: legacy economy / profile / zone / objective / OSD APIs remain safe no-ops that only update internal mirrors")
	# No bulky reserved layout: BodyStatus is compact top-left, notifications moved up clear of it.
	var body: Control = _find(thud, "BodyStatus") as Control
	var notif: Control = _find(thud, "Notifications") as Control
	var vp: Vector2 = root.get_visible_rect().size
	_check(body != null and body.visible and body.mouse_filter == Control.MOUSE_FILTER_IGNORE and body.global_position.x >= 8.0 and body.global_position.x <= 24.0 and body.global_position.y >= 8.0 and body.global_position.y <= 24.0 and body.size.x >= 120.0 and body.size.x <= 190.0 and body.size.y >= 120.0 and body.size.y <= 190.0, "HUD declutter: BodyStatus sits top-left (%.0f,%.0f) and is compact at %.0fx%.0f px (about %.1f%% of a %dx%d view)" % [body.global_position.x if body != null else -1.0, body.global_position.y if body != null else -1.0, body.size.x if body != null else -1.0, body.size.y if body != null else -1.0, ((body.size.x * body.size.y) / maxf(1.0, vp.x * vp.y) * 100.0) if body != null else -1.0, int(vp.x), int(vp.y)])
	var notif_ok: bool = notif != null and notif.global_position.y >= 60.0 and notif.global_position.y <= 96.0 and notif.global_position.y < vp.y * 0.4 and body != null and notif.global_position.x >= body.global_position.x + body.size.x and absf((notif.global_position.x + notif.size.x * 0.5) - vp.x * 0.5) < 2.0
	_check(notif_ok, "HUD declutter: notification column moved up to y=%.0f (was 128), horizontally centred and clear of the top-left body diagram" % (notif.global_position.y if notif != null else -1.0))

	# --- (b) Top-left body damage diagram: pure visual health read-out ---
	var has_api: bool = thud.has_method("get_damage_state") and thud.has_method("is_body_diagram_visible") and thud.has_method("set_health_ratio") and thud.has_method("_update_chassis_damage") and body != null and body.has_method("get_damage_state")
	_check(has_api, "HUD body: diagnostics / drivers exist (HUD.get_damage_state / is_body_diagram_visible / set_health_ratio / _update_chassis_damage + BodyStatus.get_damage_state)")
	var st0: Dictionary = thud.call("get_damage_state") as Dictionary
	_check(str(st0.get("state", "")) == "intact" and absf(float(st0.get("ratio", 0.0)) - 1.0) < 0.001 and bool(st0.get("visible", false)) and bool(thud.call("is_body_diagram_visible")) and (st0.get("parts_damaged", [1]) as Array).is_empty() and str(st0.get("label", "")) == "CHASSIS 100%", "HUD body: full health reads intact (ratio 1.0, no damaged parts, label 'CHASSIS 100%') and the top-left diagram is visible")
	var map_rows: Array = [[0.90, "intact", 0], [0.85, "intact", 0], [0.84, "light", 2], [0.70, "light", 2], [0.60, "light", 2], [0.59, "heavy", 4], [0.40, "heavy", 4], [0.30, "heavy", 4], [0.29, "critical", 7], [0.05, "critical", 7], [0.0, "dead", 7]]
	var map_ok: bool = true
	var colors_by_state: Dictionary = {}
	var parts_by_state: Dictionary = {}
	var labels_ok: bool = true
	for row_v in map_rows:
		var row: Array = row_v as Array
		thud.call("set_health_ratio", float(row[0]))
		var ds: Dictionary = thud.call("get_damage_state") as Dictionary
		var st_name: String = str(row[1])
		colors_by_state[st_name] = ds.get("color", Color.BLACK)
		parts_by_state[st_name] = ds.get("parts_damaged", [])
		if str(ds.get("state", "")) != st_name or absf(float(ds.get("ratio", -1.0)) - float(row[0])) > 0.001 or (ds.get("parts_damaged", []) as Array).size() != int(row[2]):
			map_ok = false
		if str(ds.get("label", "")) != "CHASSIS %d%%" % int(round(float(row[0]) * 100.0)):
			labels_ok = false
	_check(map_ok and labels_ok, "HUD body: 0.90/0.85/0.84/0.70/0.60/0.59/0.40/0.30/0.29/0.05/0.00 map to intact / light / heavy / critical / dead with progressively more damaged parts (0 / 2 / 4 / 7 / 7) and a matching CHASSIS % text")
	var c_intact: Color = colors_by_state.get("intact", Color.BLACK) as Color
	var c_light: Color = colors_by_state.get("light", Color.BLACK) as Color
	var c_heavy: Color = colors_by_state.get("heavy", Color.BLACK) as Color
	var c_crit: Color = colors_by_state.get("critical", Color.BLACK) as Color
	var c_dead: Color = colors_by_state.get("dead", Color.BLACK) as Color
	_check(not c_intact.is_equal_approx(c_light) and not c_light.is_equal_approx(c_heavy) and not c_heavy.is_equal_approx(c_crit) and not c_intact.is_equal_approx(c_dead) and not c_crit.is_equal_approx(c_dead) and c_light.r > c_light.b and c_crit.r > c_crit.g and c_crit.r > 0.75 and c_dead.v < 0.45, "HUD body: distinct state colours - cool bone intact (%s), amber light (%s), rust/orange heavy (%s), red critical (%s), dark dead (%s)" % [c_intact.to_html(false), c_light.to_html(false), c_heavy.to_html(false), c_crit.to_html(false), c_dead.to_html(false)])
	var p_light: Array = parts_by_state.get("light", []) as Array
	var p_heavy: Array = parts_by_state.get("heavy", []) as Array
	var p_crit: Array = parts_by_state.get("critical", []) as Array
	var parts_ok: bool = p_light.has("left_arm") and p_light.has("right_arm") and not p_light.has("torso") and not p_light.has("head") and p_heavy.has("left_arm") and p_heavy.has("right_arm") and p_heavy.has("torso") and p_heavy.has("head") and not p_heavy.has("left_leg") and p_crit.has("head") and p_crit.has("torso") and p_crit.has("pelvis") and p_crit.has("left_leg") and p_crit.has("right_leg")
	_check(parts_ok, "HUD body: limbs tint first at light (arms), torso + head join at heavy, every segment (incl. pelvis + legs) is damaged at critical")
	# Critical pulse/spark clock is deterministic and only advances while the HUD updates.
	thud.set("_damage_clock", 0.0)
	thud.call("set_health_ratio", 0.2)
	thud.call("_update_chassis_motion", 0.25)
	var d_clock1: float = float(thud.get("_damage_clock"))
	var pulse1: float = float((thud.call("get_damage_state") as Dictionary).get("pulse", -1.0))
	thud.call("_update_chassis_motion", 0.25)
	var pulse2: float = float((thud.call("get_damage_state") as Dictionary).get("pulse", -1.0))
	thud.call("set_health_ratio", 1.0)
	thud.call("_update_chassis_motion", 0.25)
	var d_clock_intact: float = float(thud.get("_damage_clock"))
	_check(absf(d_clock1 - 0.25) < 0.001 and absf(pulse1 - (0.5 + 0.5 * sin(0.25 * 7.0))) < 0.001 and absf(pulse2 - (0.5 + 0.5 * sin(0.5 * 7.0))) < 0.001 and absf(d_clock_intact - 0.5) < 0.001 and absf(float((thud.call("get_damage_state") as Dictionary).get("pulse", -1.0))) < 0.001, "HUD body: critical pulse / sparks are clock-driven and deterministic (pulse %.3f -> %.3f at 0.25 s / 0.50 s); intact has no pulse" % [pulse1, pulse2])
	thud.set("_damage_clock", 0.0)

	# Follows live player health / max_health, death overlay and revive - never writes health.
	thud.call("set_health_ratio", 1.0)
	fp.health = 50.0
	thud.call("_poll_state")
	var st_half: Dictionary = thud.call("get_damage_state") as Dictionary
	fp.max_health = 110.0
	fp.health = 22.0
	thud.call("_poll_state")
	var st_crit: Dictionary = thud.call("get_damage_state") as Dictionary
	var health_untouched: bool = absf(float(fp.health) - 22.0) < 0.001 and absf(float(fp.max_health) - 110.0) < 0.001
	fp.alive = false
	thud.call("_poll_state")
	var st_dead: Dictionary = thud.call("get_damage_state") as Dictionary
	var death_ov: Control = _find(thud, "DeathOverlay") as Control
	var dead_visible: bool = bool(st_dead.get("visible", false)) and death_ov != null and death_ov.visible and body != null and body.visible
	fp.alive = true
	fp.health = 110.0
	thud.call("_poll_state")
	var st_revive: Dictionary = thud.call("get_damage_state") as Dictionary
	var healed_ok: bool = absf(float(fp.health) - 110.0) < 0.001
	_check(absf(float(st_half.get("ratio", -1.0)) - 0.5) < 0.001 and str(st_half.get("state", "")) == "heavy" and absf(float(st_crit.get("ratio", -1.0)) - 0.2) < 0.001 and str(st_crit.get("state", "")) == "critical" and str(st_dead.get("state", "")) == "dead" and dead_visible and str(st_revive.get("state", "")) == "intact" and absf(float(st_revive.get("ratio", -1.0)) - 1.0) < 0.001 and not death_ov.visible, "HUD body: follows health / max_health (50/100 -> heavy 0.5, 22/110 = 0.20 -> critical), shows dead while remaining visible over the death overlay, and returns to intact on revive")
	_check(health_untouched and healed_ok, "HUD body: purely visual - polling the HUD never changes player.health or player.max_health")
	# Hidden when there is no bound player (menu / scene teardown).
	gs.set("local_player", null)
	thud.call("_poll_state")
	var no_player_state: Dictionary = thud.call("get_damage_state") as Dictionary
	_check(not bool(thud.call("is_body_diagram_visible")) and not bool(no_player_state.get("visible", true)) and body != null and not body.visible, "HUD body: diagram hides when there is no local player (scene change / menu)")
	gs.set("local_player", fp)
	fp.alive = true
	fp.health = 110.0
	thud.call("_poll_state")
	_check(bool(thud.call("is_body_diagram_visible")) and str((thud.call("get_damage_state") as Dictionary).get("state", "")) == "intact", "HUD body: diagram returns intact when a full-health player is bound again")

	# --- (c) Contextual stamina bar ---
	var sbar: Control = _find(thud, "StaminaBar") as Control
	var sv0: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(sbar != null and sbar.mouse_filter == Control.MOUSE_FILTER_IGNORE and sbar.find_children("*", "Label", true, false).is_empty() and _find(thud, "StaminaLabel") == null and _find(thud, "StaminaValue") == null, "HUD stamina: slim custom-drawn bar exists with no numeric / text label children")
	_check(not bool(sv0.get("visible", true)) and absf(float(sv0.get("alpha", 1.0))) < 0.0001 and not bool(sv0.get("active", true)) and not bool(sv0.get("fading", true)) and absf(float(sv0.get("timer", -1.0))) < 0.001 and absf(float(sv0.get("ratio", 0.0)) - 1.0) < 0.001 and sbar != null and not sbar.visible and is_equal_approx(fade_delay, 3.0) and fade_dur >= 0.45 and fade_dur <= 0.6, "HUD stamina: hidden (alpha 0, inactive) by default when full + unused; STAMINA_FADE_DELAY=%.1f s, fade %.2f s" % [fade_delay, fade_dur])
	# Stamina drop + sprint -> visible immediately with timer reset.
	fp.sprinting = true
	fp.stamina = 86.0
	thud.call("_update_stamina_context", 0.016)
	var sv1: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(bool(sv1.get("visible", false)) and absf(float(sv1.get("alpha", 0.0)) - 1.0) < 0.001 and bool(sv1.get("active", false)) and not bool(sv1.get("fading", true)) and absf(float(sv1.get("ratio", 0.0)) - 0.86) < 0.001 and is_equal_approx(float(sv1.get("timer", 0.0)), fade_delay) and sbar != null and sbar.visible, "HUD stamina: sprinting / a stamina drop shows the bar at once (ratio 0.86, alpha 1, timer %.1f s)" % fade_delay)
	# Stays visible while below max even after long idle (timer keeps resetting).
	fp.sprinting = false
	fp.stamina = 60.0
	for _i in range(12):
		thud.call("_update_stamina_context", 0.5)
	var sv2: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(bool(sv2.get("visible", false)) and absf(float(sv2.get("alpha", 0.0)) - 1.0) < 0.001 and not bool(sv2.get("fading", true)) and absf(float(sv2.get("timer", 0.0)) - fade_delay) < 0.001 and absf(float(sv2.get("ratio", 0.0)) - 0.6) < 0.001, "HUD stamina: stays fully visible while stamina is below max even after 6 s idle (timer held at %.1f s)" % fade_delay)
	# Ratio / colour zones: moss normally, amber below 0.35, red below 0.15.
	fp.stamina = 80.0
	thud.call("_update_stamina_context", 0.0)
	var c_mid: Color = (thud.call("get_stamina_visibility") as Dictionary).get("color", Color.BLACK) as Color
	fp.stamina = 25.0
	thud.call("_update_stamina_context", 0.0)
	var sv_low: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	var c_low: Color = sv_low.get("color", Color.BLACK) as Color
	fp.stamina = 10.0
	thud.call("_update_stamina_context", 0.0)
	var sv_crit: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	var c_crit_s: Color = sv_crit.get("color", Color.BLACK) as Color
	_check(c_mid.g >= c_mid.r and c_low.r > c_low.g and c_crit_s.r > c_crit_s.g and c_crit_s.g < c_low.g and not c_low.is_equal_approx(c_crit_s) and sbar != null and absf(float(sbar.get("ratio")) - 0.1) < 0.001 and absf(float(sv_crit.get("ratio", 0.0)) - 0.1) < 0.001, "HUD stamina: bar ratio tracks stamina and the fill turns amber below 35%% then red below 15%% (moss %s -> amber %s -> red %s)" % [c_mid.to_html(false), c_low.to_html(false), c_crit_s.to_html(false)])
	# Full -> visible through a 3 s grace window, then fades over ~0.5 s to alpha 0 / hidden.
	fp.stamina = 100.0
	thud.call("_update_stamina_context", 0.0)
	var sv_full: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	for _i in range(29):
		thud.call("_update_stamina_context", 0.1)
	var sv_grace: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(bool(sv_full.get("visible", false)) and bool(sv_grace.get("visible", false)) and absf(float(sv_grace.get("alpha", 0.0)) - 1.0) < 0.001 and not bool(sv_grace.get("fading", true)) and absf(float(sv_grace.get("timer", -1.0)) - 0.1) < 0.02, "HUD stamina: back at full it stays visible through the 3 s grace window (alpha 1, timer %.2f s left at 2.9 s)" % float(sv_grace.get("timer", -1.0)))
	thud.call("_update_stamina_context", 0.2)
	var sv_fade1: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	thud.call("_update_stamina_context", 0.2)
	var sv_fade2: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	thud.call("_update_stamina_context", 0.3)
	var sv_done: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(bool(sv_fade1.get("fading", false)) and float(sv_fade1.get("alpha", 1.0)) < 1.0 and float(sv_fade1.get("alpha", 0.0)) > 0.0 and bool(sv_fade1.get("visible", false)) and float(sv_fade2.get("alpha", 1.0)) < float(sv_fade1.get("alpha", 1.0)) and float(sv_fade2.get("alpha", 0.0)) > 0.0, "HUD stamina: after 3.0 s it fades smoothly over ~0.5 s (alpha %.2f -> %.2f) and stays visible mid-fade" % [float(sv_fade1.get("alpha", -1.0)), float(sv_fade2.get("alpha", -1.0))])
	_check(not bool(sv_done.get("visible", true)) and absf(float(sv_done.get("alpha", 1.0))) < 0.0001 and not bool(sv_done.get("active", true)) and not bool(sv_done.get("fading", true)) and absf(float(sv_done.get("timer", -1.0))) < 0.001 and sbar != null and not sbar.visible, "HUD stamina: fade completes to alpha 0, hides the bar and deactivates it (stops drawing)")
	# New use during the fade snaps the bar fully visible again and restarts the delay.
	fp.stamina = 50.0
	thud.call("_update_stamina_context", 0.0)
	fp.stamina = 100.0
	thud.call("_update_stamina_context", 0.0)
	thud.call("_update_stamina_context", 3.1)
	var sv_pre_interrupt: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	fp.stamina = 50.0
	thud.call("_update_stamina_context", 0.016)
	var sv_interrupted: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(bool(sv_pre_interrupt.get("fading", false)) and float(sv_pre_interrupt.get("alpha", 1.0)) < 1.0 and bool(sv_interrupted.get("visible", false)) and absf(float(sv_interrupted.get("alpha", 0.0)) - 1.0) < 0.001 and not bool(sv_interrupted.get("fading", true)) and bool(sv_interrupted.get("active", false)) and is_equal_approx(float(sv_interrupted.get("timer", 0.0)), fade_delay) and absf(float(sv_interrupted.get("ratio", 0.0)) - 0.5) < 0.001, "HUD stamina: new use during the fade snaps alpha back to 1, cancels the fade and restarts the %.1f s delay (alpha %.2f -> %.2f)" % [fade_delay, float(sv_pre_interrupt.get("alpha", -1.0)), float(sv_interrupted.get("alpha", -1.0))])
	# Geometry: slim 200x5 bar, centred just above the hotbar, mouse-transparent.
	await _frames(2)
	var hb: Control = _find(thud, "Hotbar") as Control
	var geo_ok: bool = sbar != null and hb != null and sbar.visible and sbar.size.x >= 180.0 and sbar.size.x <= 220.0 and sbar.size.y >= 4.0 and sbar.size.y <= 6.0 and sbar.global_position.y + sbar.size.y <= hb.global_position.y + 0.5 and sbar.global_position.y >= 0.0 and absf((sbar.global_position.x + sbar.size.x * 0.5) - (hb.global_position.x + hb.size.x * 0.5)) <= 2.0
	_check(geo_ok, "HUD stamina: slim %.0fx%.0f bar is horizontally centred just above the hotbar with no overlap (bar bottom %.0f <= hotbar top %.0f)" % [sbar.size.x if sbar != null else -1.0, sbar.size.y if sbar != null else -1.0, (sbar.global_position.y + sbar.size.y) if sbar != null else -1.0, hb.global_position.y if hb != null else -1.0])
	# Pause freezes the timer / fade (calling the updater while paused changes nothing).
	fp.sprinting = false
	fp.stamina = 100.0
	thud.call("_update_stamina_context", 0.0)
	thud.call("_update_stamina_context", 1.0)
	thud.call("_handle_pause_pressed")
	var paused_open: bool = bool(thud.call("is_pause_open"))
	var sv_p0: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	for _i in range(8):
		thud.call("_update_stamina_context", 0.5)
	var sv_p1: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	thud.call("_handle_pause_pressed")
	await _frames(2)
	var sv_p2: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(paused_open and not bool(thud.call("is_pause_open")) and _block_count(gs) == 0 and absf(float(sv_p0.get("timer", -1.0)) - float(sv_p1.get("timer", -2.0))) < 0.0001 and absf(float(sv_p0.get("alpha", -1.0)) - float(sv_p1.get("alpha", -2.0))) < 0.0001 and not bool(sv_p1.get("fading", false)) and bool(sv_p2.get("visible", false)) and absf(float(sv_p2.get("timer", -1.0)) - float(sv_p0.get("timer", -2.0))) < 0.001, "HUD stamina: pause freezes the timer and fade (timer %.2f s unchanged across 4 s of paused calls), and the bar resumes after resume" % float(sv_p0.get("timer", -1.0)))
	thud.call("_update_stamina_context", 4.0)
	var sv_after_resume: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(not bool(sv_after_resume.get("visible", true)) and absf(float(sv_after_resume.get("alpha", 1.0))) < 0.0001, "HUD stamina: once resumed the remaining timer + fade complete normally to hidden")
	# Death hides immediately; revive at full resets to hidden.
	fp.stamina = 55.0
	thud.call("_update_stamina_context", 0.0)
	var sv_alive_vis: bool = bool((thud.call("get_stamina_visibility") as Dictionary).get("visible", false))
	fp.alive = false
	thud.call("_poll_state")
	var sv_dead: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(sv_alive_vis and not bool(sv_dead.get("visible", true)) and absf(float(sv_dead.get("alpha", 1.0))) < 0.0001 and not bool(sv_dead.get("active", true)) and sbar != null and not sbar.visible, "HUD stamina: death hides the bar immediately (no lingering alpha/timer)")
	fp.alive = true
	fp.stamina = 100.0
	thud.call("_poll_state")
	var sv_rev: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(not bool(sv_rev.get("visible", true)) and absf(float(sv_rev.get("alpha", 1.0))) < 0.0001 and absf(float(sv_rev.get("ratio", 0.0)) - 1.0) < 0.001, "HUD stamina: reviving at full resets to hidden (no stale fade/timer)")
	# Unbind / rebind resets the context to hidden.
	fp.stamina = 40.0
	thud.call("_update_stamina_context", 0.0)
	gs.set("local_player", null)
	thud.call("_poll_state")
	var sv_unbind: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	gs.set("local_player", fp)
	fp.stamina = 100.0
	thud.call("_poll_state")
	var sv_rebind: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	_check(not bool(sv_unbind.get("visible", true)) and absf(float(sv_unbind.get("alpha", 1.0))) < 0.0001 and not bool(sv_rebind.get("visible", true)) and absf(float(sv_rebind.get("alpha", 1.0))) < 0.0001, "HUD stamina: player unbind / rebind resets the stamina bar to hidden")
	# _process drives the bar automatically (fake player double, real frames).
	fp.stamina = 70.0
	thud.set_process(true)
	await _wait(0.18)
	var sv_proc: Dictionary = thud.call("get_stamina_visibility") as Dictionary
	thud.set_process(false)
	fp.stamina = 100.0
	thud.call("_update_stamina_context", 0.0)
	_check(bool(sv_proc.get("visible", false)) and absf(float(sv_proc.get("ratio", 0.0)) - 0.7) < 0.001 and absf(float(sv_proc.get("alpha", 0.0)) - 1.0) < 0.001 and bool(sv_proc.get("active", false)), "HUD stamina: HUD _process polling drives the contextual bar with a fake player double (ratio 0.70 visible after frames)")

	# Restore tree.
	gs.set("local_player", saved_lp)
	root.remove_child(fp)
	fp.free()
	thud.queue_free()
	await _frames(2)
	_check(gs.get("local_player") == saved_lp and _block_count(gs) == 0, "HUD declutter: probe restored GameSession.local_player and left 0 UI blocks")

# ===========================================================================
# Host join-address panel probe (automatic UPnP; top-right, host only)
# ===========================================================================

func _probe_host_join_panel() -> void:
	print("[test_ui_save] Host join UPnP panel probe (pending / ready / failed / CGNAT, copy, announcements, main menu copy)")
	var gs: Node = _autoload_node("GameSession")
	var nm: Node = _autoload_node("NetworkManager")
	if gs == null or nm == null:
		_check(false, "HostJoinPanel: GameSession + NetworkManager autoloads required")
		return
	# These checks cover the plain (no private tailnet host) behavior: clear any tailnet hook.
	if nm.has_method("set_tailnet_for_tests"):
		nm.call("set_tailnet_for_tests", "", 8910)
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var hud_consts: Dictionary = hud_script.get_script_constant_map() if hud_script != null else {}
	var poll_interval: float = float(hud_consts.get("HOST_JOIN_POLL_INTERVAL", -1.0))
	var copied_hold: float = float(hud_consts.get("HOST_JOIN_COPIED_HOLD", -1.0))
	var thud: CanvasLayer = hud_script.new() as CanvasLayer
	thud.name = "HostJoinHUD"
	root.add_child(thud)
	await _frames(2)
	thud.set_process(false)
	var panel: PanelContainer = _find(thud, "HostJoinPanel") as PanelContainer
	var title_l: Label = _find(thud, "HostJoinTitle") as Label
	var addr_l: Label = _find(thud, "HostJoinAddress") as Label
	var status_l: Label = _find(thud, "HostJoinStatus") as Label
	var fallback_l: Label = _find(thud, "HostJoinFallback") as Label
	var lan_l: Label = _find(thud, "HostJoinLan") as Label
	var hint_l: Label = _find(thud, "HostJoinHint") as Label
	var copy_b: Button = _find(thud, "HostJoinCopyButton") as Button
	_check(panel != null and thud.get_node_or_null("HUDRoot/HostJoinPanel") == panel and title_l != null and addr_l != null and status_l != null and fallback_l != null and lan_l != null and hint_l != null and copy_b != null, "HostJoinPanel: HUDRoot/HostJoinPanel built with HostJoinTitle / Address / Status / Fallback / Lan / Hint / CopyButton")
	_check(panel != null and not panel.visible and poll_interval >= 0.1 and poll_interval <= 0.5 and copied_hold >= 1.0 and copied_hold <= 1.5 and thud.has_method("get_host_join_info_state") and thud.has_method("_apply_host_join_info") and thud.has_method("_copy_to_clipboard") and thud.has_method("_on_upnp_status_changed") and thud.has_method("_poll_host_join"), "HostJoinPanel: hidden by default; HOST_JOIN_POLL_INTERVAL=%.2f s, HOST_JOIN_COPIED_HOLD=%.2f s; diagnostics / driver API present" % [poll_interval, copied_hold])
	var has_sig: bool = nm.has_signal("upnp_status_changed")
	var sig_wired: bool = not has_sig or nm.is_connected("upnp_status_changed", Callable(thud, "_on_upnp_status_changed"))
	_check(sig_wired, "HostJoinPanel: upnp_status_changed is connected when NetworkManager exposes the signal (signal present=%s)" % str(has_sig))

	# Non-host / idle stays hidden: offline NetworkManager is not hosting.
	thud.call("_clear_host_join_forced")
	thud.call("_poll_host_join", true)
	var st_real: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(not bool(st_real.get("visible", true)) and panel != null and not panel.visible and not bool(nm.call("is_host")), "HostJoinPanel: hidden when NetworkManager is not hosting (poll reads idle, panel stays hidden)")
	thud.call("_apply_host_join_info", {"state": "ready", "mode": "hosting", "port": 8910, "mapped": true, "external_ip": "203.0.113.5", "join_address": "203.0.113.5:8910", "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:8910"}, false)
	var st_nf: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(panel != null and not panel.visible and not bool(st_nf.get("visible", true)) and int(st_nf.get("announce_count", -1)) == 0, "HostJoinPanel: a non-forced ready payload still stays hidden while is_host() is false (clients / menu, no notification)")

	# --- pending ---
	thud.call("_apply_host_join_info", {"state": "pending", "mode": "hosting", "port": 8910, "mapped": false, "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:8910"}, true)
	var sp: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(panel != null and panel.visible and bool(sp.get("visible", false)) and str(sp.get("title", "")) == "HOSTING UDP 8910" and str(sp.get("status", "")) == "REQUESTING ROUTER PORT (UPnP)..." and not addr_l.visible and str(sp.get("lan", "")) == "LAN 192.168.1.20:8910" and lan_l.visible and not copy_b.visible and str(sp.get("state", "")) == "pending" and int(sp.get("announce_count", -1)) == 0, "HostJoinPanel pending: title 'HOSTING UDP 8910', line 'REQUESTING ROUTER PORT (UPnP)...', small LAN line, no COPY button, no notification")
	thud.call("_apply_host_join_info", {"state": "pending", "mode": "hosting", "port": 8910}, true)
	var sp2: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(not lan_l.visible and str(sp2.get("title", "")) == "HOSTING UDP 8910" and not addr_l.visible and not copy_b.visible and not bool(fallback_l.visible) and int(sp2.get("announce_count", -1)) == 0, "HostJoinPanel pending: LAN line hidden when no LAN address is known yet")

	# --- ready ---
	thud.call("clear_transient_messages")
	var ready_info: Dictionary = {"state": "ready", "mode": "hosting", "port": 8910, "mapped": true, "external_ip": "203.0.113.5", "join_address": "203.0.113.5:8910", "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:8910"}
	thud.call("_apply_host_join_info", ready_info, true)
	var sr: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	var n_ready: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(bool(sr.get("visible", false)) and str(sr.get("title", "")) == "FRIEND JOINS" and str(sr.get("address", "")) == "PUBLIC 203.0.113.5:8910" and addr_l.visible and str(sr.get("status", "")) == "UPnP PORT MAPPED · UDP 8910" and str(sr.get("lan", "")) == "LAN 192.168.1.20:8910" and lan_l.visible and copy_b.visible and str(sr.get("copy_label", "")) == "COPY IP" and str(sr.get("copy_text", "")) == "203.0.113.5" and not bool(fallback_l.visible) and hint_l.visible and str(sr.get("hint", "")).contains("COPY IP or F9") and int(sr.get("announce_count", 0)) == 1, "HostJoinPanel ready: 'FRIEND JOINS', big 'PUBLIC 203.0.113.5:8910', 'UPnP PORT MAPPED · UDP 8910', differing LAN line, COPY IP button + 'COPY IP or F9' hint, one announcement")
	_check(str(n_ready.get("text", "")) == "UPnP ready - friends join at 203.0.113.5:8910" and str(n_ready.get("phase", "")) == "typing" and int(sr.get("announce_count", 0)) == 1, "HostJoinPanel: the transition to ready posts ONE green notification 'UPnP ready - friends join at 203.0.113.5:8910'")

	# COPY IP -> COPIED + clipboard spy + ui_click cue; same-state polls do not wipe it.
	UIArt.reset_ui_sfx_stats()
	var pressed_ok: bool = await _press(thud, "HostJoinCopyButton")
	var sc: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(pressed_ok and str(sc.get("last_copied", "")) == "203.0.113.5" and str(sc.get("copy_label", "")) == "COPIED" and float(sc.get("copied_remaining", 0.0)) > 0.0 and bool(sc.get("copied_ok", false)) and UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_last_parent() == thud, "HostJoinPanel: COPY IP copies the public IP '203.0.113.5' (clipboard spy), flips the button to COPIED and plays one ui_click cue on the HUD layer")
	thud.call("_update_overlays", 0.5)
	thud.call("_apply_host_join_info", ready_info, true)
	thud.call("_apply_host_join_info", ready_info, true)
	var sc2: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(str(sc2.get("copy_label", "")) == "COPIED" and absf(float(sc2.get("copied_remaining", 0.0)) - (copied_hold - 0.5)) < 0.06 and int(sc2.get("announce_count", 0)) == 1 and str((thud.call("get_notification_state") as Dictionary).get("text", "")) == "UPnP ready - friends join at 203.0.113.5:8910", "HostJoinPanel: same-state polls keep COPIED visible (remaining %.2f s) and never re-post the notification (announcements still 1)" % float(sc2.get("copied_remaining", 0.0)))
	thud.call("_update_overlays", 0.9)
	var sc3: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(str(sc3.get("copy_label", "")) == "COPY IP" and absf(float(sc3.get("copied_remaining", 0.0))) < 0.001 and copy_b != null and str(copy_b.text) == "COPY IP" and (copy_b.modulate as Color).is_equal_approx(Color.WHITE) and int(sc3.get("announce_count", 0)) == 1, "HostJoinPanel: COPIED reverts to COPY IP after ~1.2 s and clears the button tint")
	# Same state, new public address: labels + copy target refresh, LAN line hides when identical, no re-announce.
	thud.call("_apply_host_join_info", {"state": "ready", "mode": "hosting", "port": 8910, "mapped": true, "external_ip": "198.51.100.7", "join_address": "198.51.100.7:8910", "lan_ip": "198.51.100.7", "lan_address": "198.51.100.7:8910"}, true)
	var su: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(str(su.get("address", "")) == "PUBLIC 198.51.100.7:8910" and not lan_l.visible and str(su.get("copy_text", "")) == "198.51.100.7" and str(su.get("copy_label", "")) == "COPY IP" and int(su.get("announce_count", 0)) == 1, "HostJoinPanel ready: address update refreshes labels + copy target, hides the LAN line when it matches the public address and does not re-announce")
	# F9 hotkey copies the displayed join IP while the panel is visible (no cursor needed).
	UIArt.reset_ui_sfx_stats()
	await _clear_stray_tooltips()
	var ev_f9 := InputEventKey.new()
	ev_f9.keycode = KEY_F9
	ev_f9.physical_keycode = KEY_F9
	ev_f9.pressed = true
	root.push_input(ev_f9)
	await _frames(2)
	var f9a: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(str(f9a.get("last_copied", "")) == "198.51.100.7" and str(f9a.get("copy_label", "")) == "COPIED" and UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_last_parent() == thud, "HostJoinPanel: F9 copies the displayed join IP even without the cursor (COPIED feedback + one ui_click cue)")
	thud.call("_update_overlays", 1.3)

	# --- failed (no LAN, error detail) ---
	thud.call("clear_transient_messages")
	thud.call("_apply_host_join_info", {"state": "failed", "mode": "hosting", "port": 8910, "mapped": false, "error": "timeout", "result": "no router"}, true)
	var sf: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	var n_fail1: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(bool(sf.get("visible", false)) and str(sf.get("title", "")) == "HOSTING UDP 8910" and str(sf.get("status", "")) == "UPnP UNAVAILABLE" and str(sf.get("fallback", "")) == "USE VPN OR PORT FORWARD" and fallback_l.visible and not lan_l.visible and not copy_b.visible and str(sf.get("copy_text", "")) == "" and str(sf.get("hint", "")) == "Friends: Join Game -> enter address + UDP 8910" and hint_l.visible and panel != null and panel.tooltip_text.contains("timeout") and str(n_fail1.get("text", "")) == "UPnP unavailable - use VPN or port forward (UDP 8910)" and int(sf.get("announce_count", 0)) == 2, "HostJoinPanel failed: 'HOSTING UDP 8910' + 'UPnP UNAVAILABLE' + 'USE VPN OR PORT FORWARD' + join hint, no COPY button, error detail in tooltip, one failure notification")

	# --- idle hides + resets, then failed + CGNAT with LAN ---
	thud.call("_apply_host_join_info", {"state": "idle", "mode": ""}, true)
	var sidle: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(panel != null and not panel.visible and not bool(sidle.get("visible", true)) and str(sidle.get("state", "")) == "idle", "HostJoinPanel: returning to idle (host left) hides the panel and resets the transition tracking")
	await _clear_stray_tooltips()
	root.push_input(ev_f9)
	await _frames(2)
	_check(str((thud.call("get_host_join_info_state") as Dictionary).get("last_copied", "")) == "198.51.100.7" and str((thud.call("get_host_join_info_state") as Dictionary).get("copy_label", "")) != "COPIED" and not bool(thud.call("_host_join_copy_hotkey")), "HostJoinPanel: F9 does nothing while the panel is hidden (idle / non-host)")
	thud.call("clear_transient_messages")
	thud.call("_apply_host_join_info", {"state": "failed", "mode": "hosting", "port": 9000, "mapped": false, "cgnat": true, "lan_ip": "10.0.0.42", "lan_address": "10.0.0.42:9000", "error": "cgnat"}, true)
	var sg: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	var n_fail2: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(panel != null and panel.visible and str(sg.get("title", "")) == "HOSTING UDP 9000" and str(sg.get("status", "")) == "UPnP UNAVAILABLE" and str(sg.get("fallback", "")) == "ISP NAT DETECTED · VPN OR PORT FORWARD NEEDED" and fallback_l.visible and str(sg.get("lan", "")) == "LAN 10.0.0.42:9000" and lan_l.visible and copy_b.visible and str(sg.get("copy_label", "")) == "COPY LAN IP" and str(sg.get("copy_text", "")) == "10.0.0.42" and bool(sg.get("cgnat", false)) and str(sg.get("hint", "")) == "Friends: Join Game -> enter address + UDP 9000" and str(n_fail2.get("text", "")) == "UPnP unavailable (ISP NAT) - use VPN or port forward (UDP 9000)" and int(sg.get("announce_count", 0)) == 3, "HostJoinPanel failed + CGNAT: 'ISP NAT DETECTED · VPN OR PORT FORWARD NEEDED', LAN line + 'COPY LAN IP' button, UDP 9000 hint + CGNAT notification")
	var cp_lan: bool = await _press(thud, "HostJoinCopyButton")
	var sg2: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(cp_lan and str(sg2.get("last_copied", "")) == "10.0.0.42" and str(sg2.get("copy_label", "")) == "COPIED" and str(sg2.get("copy_text", "")) == "10.0.0.42", "HostJoinPanel: COPY LAN IP copies the LAN IP '10.0.0.42' and shows COPIED")

	# --- layout + mouse filters ---
	await _frames(2)
	var vp: Vector2 = root.get_visible_rect().size
	var body: Control = _find(thud, "BodyStatus") as Control
	var prect: Rect2 = panel.get_global_rect() if panel != null else Rect2()
	_check(panel != null and panel.visible and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE and prect.position.x > vp.x - 340.0 and prect.end.x <= vp.x - 8.0 and prect.position.y >= 8.0 and prect.position.y <= 24.0 and prect.end.y < vp.y * 0.45 and (body == null or not prect.intersects(body.get_global_rect())), "HostJoinPanel layout: compact panel fits the top-right of the screen (%s of %s, x>vw-340) and does not overlap the top-left BodyStatus" % [str(prect), str(vp)])
	var mouse_ok: bool = copy_b != null and copy_b.mouse_filter == Control.MOUSE_FILTER_STOP and panel != null and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE and title_l.mouse_filter == Control.MOUSE_FILTER_IGNORE and addr_l.mouse_filter == Control.MOUSE_FILTER_IGNORE and status_l.mouse_filter == Control.MOUSE_FILTER_IGNORE and fallback_l.mouse_filter == Control.MOUSE_FILTER_IGNORE and lan_l.mouse_filter == Control.MOUSE_FILTER_IGNORE and hint_l.mouse_filter == Control.MOUSE_FILTER_IGNORE
	_check(mouse_ok, "HostJoinPanel mouse: the panel and every label ignore the mouse; only HostJoinCopyButton captures it (MOUSE_FILTER_STOP)")
	var copy_helper_ok: bool = not bool(thud.call("_copy_to_clipboard", "")) and bool(thud.call("_copy_to_clipboard", "203.0.113.9")) and str(thud.call("get_last_copied_text")) == "203.0.113.9"
	_check(copy_helper_ok, "HostJoinPanel: _copy_to_clipboard() helper is headless-safe (empty text -> false, valid text records the clipboard spy + returns true)")
	# Clear the forced state -> next poll reads NetworkManager again (offline -> hidden).
	thud.call("_clear_host_join_forced")
	thud.call("_poll_host_join", true)
	_check(panel != null and not panel.visible and not bool((thud.call("get_host_join_info_state") as Dictionary).get("visible", true)), "HostJoinPanel: clearing the forced test state + polling returns to hidden while not hosting")

	# Fresh HUD instance (scene change hub -> facility -> airlock): a ready/failed snapshot seen
	# at spawn renders the panel but does NOT re-post the notification.
	var thud2: CanvasLayer = hud_script.new() as CanvasLayer
	thud2.name = "HostJoinHUDScene2"
	root.add_child(thud2)
	await _frames(2)
	thud2.set_process(false)
	thud2.call("_apply_host_join_info", ready_info, true)
	await _frames(1)
	var s2a: Dictionary = thud2.call("get_host_join_info_state") as Dictionary
	var p2: Control = _find(thud2, "HostJoinPanel") as Control
	_check(p2 != null and p2.visible and bool(s2a.get("visible", false)) and str(s2a.get("title", "")) == "FRIEND JOINS" and str(s2a.get("address", "")) == "PUBLIC 203.0.113.5:8910" and int(s2a.get("announce_count", -1)) == 0 and not bool((thud2.call("get_notification_state") as Dictionary).get("active", false)), "HostJoinPanel: a new HUD instance (scene change) renders a ready snapshot without re-posting the notification")
	thud2.call("_apply_host_join_info", {"state": "pending", "mode": "hosting", "port": 8910}, true)
	thud2.call("_apply_host_join_info", ready_info, true)
	var s2b: Dictionary = thud2.call("get_host_join_info_state") as Dictionary
	var n2b: Dictionary = thud2.call("get_notification_state") as Dictionary
	_check(int(s2b.get("announce_count", 0)) == 1 and bool(n2b.get("active", false)) and str(n2b.get("text", "")) == "UPnP ready - friends join at 203.0.113.5:8910", "HostJoinPanel: live pending -> ready transitions on the new HUD instance still post exactly one notification")
	thud2.call("clear_transient_messages")
	root.remove_child(thud2)
	thud2.free()
	await _frames(1)

	# --- MainMenu host hint + host status copy ---
	var menu_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	var menu: Control = menu_script.new() as Control
	menu.name = "HostJoinMenuProbe"
	root.add_child(menu)
	await _frames(2)
	var host_hint: Label = _find(menu, "HostHintLabel") as Label
	var hint_txt: String = host_hint.text if host_hint != null else "<missing>"
	_check(host_hint != null and hint_txt.contains("UPnP") and hint_txt.contains("automatically") and hint_txt.contains("public IP shown in the Hub") and not hint_txt.contains("Forward UDP"), "Main menu: host panel hint explains automatic UPnP port mapping and the public IP shown in the Hub ('%s')" % hint_txt)
	var menu_src: String = FileAccess.get_file_as_string("res://scripts/ui/main_menu.gd")
	_check(menu_src.contains("Opening UDP %d + requesting UPnP port mapping"), "Main menu: Host Game status announces port open + UPnP request (non-blocking; host_fresh_lobby stays synchronous)")
	root.remove_child(menu)
	menu.free()
	await _frames(2)

	# Restore tree.
	thud.call("clear_transient_messages")
	UIArt.reset_ui_sfx_stats()
	root.remove_child(thud)
	thud.free()
	await _frames(2)
	_check(_block_count(gs) == 0, "HostJoinPanel: probe finished with 0 UI blocks and cleaned up the HUD")

# ===========================================================================
# Private Tailscale host config probe (launcher args via NetworkManager; placeholders only)
# ===========================================================================

func _probe_tailnet_host() -> void:
	print("[test_ui_save] Tailnet host config probe (MainMenu prefill + HUD HostJoinPanel tailnet line / copy)")
	var gs: Node = _autoload_node("GameSession")
	var nm: Node = _autoload_node("NetworkManager")
	if gs == null or nm == null:
		_check(false, "Tailnet UI: GameSession + NetworkManager autoloads required")
		return
	var has_api: bool = nm.has_method("get_tailnet_host") and nm.has_method("get_tailnet_port") and nm.has_method("get_tailnet_address") and nm.has_method("is_tailnet_configured") and nm.has_method("set_tailnet_for_tests")
	_check(has_api, "Tailnet UI: NetworkManager exposes get_tailnet_host / get_tailnet_port / get_tailnet_address / is_tailnet_configured / set_tailnet_for_tests")
	if not has_api:
		return
	# Clean baseline (whatever ran before).
	nm.call("set_tailnet_for_tests", "", 8910)
	_check(not bool(nm.call("is_tailnet_configured")) and str(nm.call("get_tailnet_host")) == "" and str(nm.call("get_tailnet_address")) == "" and int(nm.call("get_tailnet_port")) == 8910, "Tailnet UI: cleared test hook reads unconfigured (host '', address '', port 8910)")
	var snap_off: Dictionary = UIArt.tailnet_snapshot(nm)
	nm.call("set_tailnet_for_tests", "host.tailnet.ts.net", 8912)
	var snap_on: Dictionary = UIArt.tailnet_snapshot(nm)
	_check(not bool(snap_off.get("configured", true)) and bool(snap_on.get("configured", false)) and str(snap_on.get("host", "")) == "host.tailnet.ts.net" and int(snap_on.get("port", 0)) == 8912 and str(snap_on.get("address", "")) == "host.tailnet.ts.net:8912", "Tailnet UI: UIArt.tailnet_snapshot() mirrors the NetworkManager tailnet getters (off -> configured false; on -> host/port/address)")
	nm.call("set_tailnet_for_tests", "", 8910)

	# --- MainMenu default (no tailnet): fields unchanged, hint hidden ---
	var menu_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	var menu0: Control = menu_script.new() as Control
	menu0.name = "TailnetMenuDefault"
	root.add_child(menu0)
	await _frames(2)
	var ip0: LineEdit = _find(menu0, "JoinIpEdit") as LineEdit
	var port0: LineEdit = _find(menu0, "JoinPortEdit") as LineEdit
	var hspin0: SpinBox = _find(menu0, "HostPortSpin") as SpinBox
	var thint0: Label = _find(menu0, "TailnetHintLabel") as Label
	_check(ip0 != null and ip0.text == "127.0.0.1" and port0 != null and port0.text == "8910" and hspin0 != null and int(hspin0.value) == 8910 and thint0 != null and not thint0.visible and thint0.text == "", "Tailnet MainMenu default: no tailnet config keeps Join IP 127.0.0.1 / port 8910 / Host port 8910 and hides TailnetHintLabel")
	root.remove_child(menu0)
	menu0.free()
	await _frames(1)

	# --- MainMenu with tailnet configured: prefill join fields + host port + hint line ---
	nm.call("set_tailnet_for_tests", "100.64.1.2", 8910)
	var menu1: Control = menu_script.new() as Control
	menu1.name = "TailnetMenuOn"
	root.add_child(menu1)
	await _frames(2)
	var ip1: LineEdit = _find(menu1, "JoinIpEdit") as LineEdit
	var port1: LineEdit = _find(menu1, "JoinPortEdit") as LineEdit
	var hspin1: SpinBox = _find(menu1, "HostPortSpin") as SpinBox
	var thint1: Label = _find(menu1, "TailnetHintLabel") as Label
	var thint_txt: String = thint1.text if thint1 != null else "<missing>"
	_check(ip1 != null and ip1.text == "100.64.1.2" and port1 != null and port1.text == "8910" and hspin1 != null and int(hspin1.value) == 8910 and thint1 != null and thint1.visible and thint_txt.contains("Tailnet host preconfigured") and thint_txt.contains("100.64.1.2:8910") and thint_txt.contains("JOIN GAME"), "Tailnet MainMenu: configured hook prefills JoinIpEdit '100.64.1.2', JoinPortEdit '8910', HostPortSpin 8910 and shows TailnetHintLabel ('%s')" % thint_txt)
	root.remove_child(menu1)
	menu1.free()
	await _frames(1)
	nm.call("set_tailnet_for_tests", "host.tailnet.ts.net", 9123)
	var menu2: Control = menu_script.new() as Control
	menu2.name = "TailnetMenuPort"
	root.add_child(menu2)
	await _frames(2)
	var ip2: LineEdit = _find(menu2, "JoinIpEdit") as LineEdit
	var port2: LineEdit = _find(menu2, "JoinPortEdit") as LineEdit
	var hspin2: SpinBox = _find(menu2, "HostPortSpin") as SpinBox
	var thint2: Label = _find(menu2, "TailnetHintLabel") as Label
	_check(ip2 != null and ip2.text == "host.tailnet.ts.net" and port2 != null and port2.text == "9123" and hspin2 != null and int(hspin2.value) == 9123 and thint2 != null and thint2.visible and thint2.text.contains("host.tailnet.ts.net:9123"), "Tailnet MainMenu: hostname + custom port prefills JoinIpEdit 'host.tailnet.ts.net', JoinPortEdit '9123', HostPortSpin 9123 and the hint names 'host.tailnet.ts.net:9123'")
	root.remove_child(menu2)
	menu2.free()
	await _frames(1)
	nm.call("set_tailnet_for_tests", "100.64.1.2", 80)
	var menu3: Control = menu_script.new() as Control
	menu3.name = "TailnetMenuLowPort"
	root.add_child(menu3)
	await _frames(2)
	var ip3: LineEdit = _find(menu3, "JoinIpEdit") as LineEdit
	var port3: LineEdit = _find(menu3, "JoinPortEdit") as LineEdit
	var hspin3: SpinBox = _find(menu3, "HostPortSpin") as SpinBox
	_check(ip3 != null and ip3.text == "100.64.1.2" and port3 != null and port3.text == "80" and hspin3 != null and int(hspin3.value) >= 1024 and int(hspin3.value) <= 65535 and int(hspin3.value) != 80, "Tailnet MainMenu: a tailnet port below 1024 still prefills Join IP/port ('100.64.1.2' / '80') while HostPortSpin stays in its valid 1024..65535 range (%d)" % (int(hspin3.value) if hspin3 != null else -1))
	root.remove_child(menu3)
	menu3.free()
	await _frames(1)
	nm.call("set_tailnet_for_tests", "", 8910)

	# --- HUD HostJoinPanel with tailnet configured ---
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var thud: CanvasLayer = hud_script.new() as CanvasLayer
	thud.name = "TailnetHUD"
	root.add_child(thud)
	await _frames(2)
	thud.set_process(false)
	var panel: PanelContainer = _find(thud, "HostJoinPanel") as PanelContainer
	var tn_label: Label = _find(thud, "HostJoinTailnet") as Label
	var addr_l: Label = _find(thud, "HostJoinAddress") as Label
	var fallback_l: Label = _find(thud, "HostJoinFallback") as Label
	var lan_l: Label = _find(thud, "HostJoinLan") as Label
	var hint_l: Label = _find(thud, "HostJoinHint") as Label
	var copy_b: Button = _find(thud, "HostJoinCopyButton") as Button
	_check(tn_label != null and panel != null and panel.find_child("HostJoinTailnet", true, false) == tn_label and not tn_label.visible, "Tailnet HUD: HostJoinPanel has a dedicated HostJoinTailnet line (hidden when no tailnet config)")
	nm.call("set_tailnet_for_tests", "100.64.1.2", 8910)
	var tnet_host: String = str(nm.call("get_tailnet_host"))
	var tnet_addr: String = str(nm.call("get_tailnet_address"))
	_check(tnet_host == "100.64.1.2" and tnet_addr == "100.64.1.2:8910", "Tailnet HUD: test hook reads host '100.64.1.2' / address '100.64.1.2:8910'")

	# pending + tailnet: tailnet line visible, COPY TAILNET IP copies the tailnet host.
	thud.call("clear_transient_messages")
	thud.call("_apply_host_join_info", {"state": "pending", "mode": "hosting", "port": 8910, "mapped": false, "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:8910"}, true)
	var tp: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(bool(tp.get("tailnet", false)) and str(tp.get("tailnet_address", "")) == "100.64.1.2:8910" and str(tp.get("tailnet_text", "")) == "TAILNET 100.64.1.2:8910" and tn_label.visible and str(tp.get("title", "")) == "HOSTING UDP 8910" and str(tp.get("status", "")) == "REQUESTING ROUTER PORT (UPnP)..." and copy_b.visible and str(tp.get("copy_label", "")) == "COPY TAILNET IP" and str(tp.get("copy_text", "")) == "100.64.1.2" and bool(tp.get("copy_is_tailnet", false)) and int(tp.get("announce_count", -1)) == 0, "Tailnet HUD pending: 'TAILNET 100.64.1.2:8910' line visible, COPY TAILNET IP targets tailnet host '100.64.1.2', no notification yet")
	var p_copy: bool = await _press(thud, "HostJoinCopyButton")
	var tp2: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(p_copy and str(tp2.get("last_copied", "")) == "100.64.1.2" and str(tp2.get("copy_label", "")) == "COPIED" and str(tp2.get("copy_text", "")) == "100.64.1.2" and bool(tp2.get("copy_is_tailnet", false)) and copy_b != null and copy_b.tooltip_text.contains("Tailscale"), "Tailnet HUD: COPY TAILNET IP copies the tailnet host '100.64.1.2' (not the LAN IP) and the tooltip explains Tailscale friends / pre-filled host")
	thud.call("_update_overlays", 1.3)

	# ready + tailnet: public join line still shown, tailnet line visible, COPY targets tailnet host.
	thud.call("clear_transient_messages")
	thud.call("_apply_host_join_info", {"state": "ready", "mode": "hosting", "port": 8910, "mapped": true, "external_ip": "203.0.113.5", "join_address": "203.0.113.5:8910", "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:8910"}, true)
	var tr: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	var n_ready: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(tn_label.visible and str(tr.get("tailnet_text", "")) == "TAILNET 100.64.1.2:8910" and str(tr.get("title", "")) == "FRIEND JOINS" and str(tr.get("address", "")) == "PUBLIC 203.0.113.5:8910" and addr_l.visible and str(tr.get("status", "")) == "UPnP PORT MAPPED · UDP 8910" and str(tr.get("copy_label", "")) == "COPY TAILNET IP" and str(tr.get("copy_text", "")) == "100.64.1.2" and bool(tr.get("copy_is_tailnet", false)) and str(tr.get("hint", "")).contains("Tailscale friends: JOIN GAME (host pre-filled)") and str(tr.get("hint", "")).contains("public/LAN") and str(n_ready.get("text", "")) == "UPnP ready - friends join at 203.0.113.5:8910" and int(tr.get("announce_count", 0)) == 1, "Tailnet HUD ready: shows PUBLIC 203.0.113.5:8910 + UPnP mapped + 'TAILNET 100.64.1.2:8910', hint names Tailscale friends / public/LAN, COPY targets tailnet host, public-ready toast still posted once")

	# Hook change refreshes via signature on the same UPnP state; F9 copies the new tailnet host.
	nm.call("set_tailnet_for_tests", "host.tailnet.ts.net", 8910)
	thud.call("_apply_host_join_info", {"state": "ready", "mode": "hosting", "port": 8910, "mapped": true, "external_ip": "203.0.113.5", "join_address": "203.0.113.5:8910", "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:8910"}, true)
	var tr2: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(tn_label.visible and str(tr2.get("tailnet_text", "")) == "TAILNET host.tailnet.ts.net:8910" and str(tr2.get("copy_text", "")) == "host.tailnet.ts.net" and str(tr2.get("copy_label", "")) == "COPY TAILNET IP" and int(tr2.get("announce_count", 0)) == 1 and str(tr2.get("address", "")) == "PUBLIC 203.0.113.5:8910", "Tailnet HUD: changing the tailnet hook refreshes the tailnet line + copy target on the same UPnP state (no re-announce; public address unchanged)")
	UIArt.reset_ui_sfx_stats()
	await _clear_stray_tooltips()
	var ev_f9 := InputEventKey.new()
	ev_f9.keycode = KEY_F9
	ev_f9.physical_keycode = KEY_F9
	ev_f9.pressed = true
	root.push_input(ev_f9)
	await _frames(2)
	var tf9: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(str(tf9.get("last_copied", "")) == "host.tailnet.ts.net" and str(tf9.get("copy_label", "")) == "COPIED" and UIArt.ui_sfx_count("ui_click") == 1, "Tailnet HUD: F9 copies the current tailnet host 'host.tailnet.ts.net' (COPIED feedback + one ui_click cue)")
	thud.call("_update_overlays", 1.3)

	# failed (non-CGNAT) + tailnet: calm fallback, no VPN/port-forward scare, neutral toast.
	nm.call("set_tailnet_for_tests", "100.64.1.2", 8910)
	thud.call("clear_transient_messages")
	thud.call("_apply_host_join_info", {"state": "failed", "mode": "hosting", "port": 8910, "mapped": false, "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:8910", "error": "No valid UPnP gateway"}, true)
	var tf: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	var n_f: Dictionary = thud.call("get_notification_state") as Dictionary
	var fb_fail: String = str(tf.get("fallback", ""))
	_check(tn_label.visible and str(tf.get("title", "")) == "HOSTING UDP 8910" and str(tf.get("status", "")) == "UPnP UNAVAILABLE" and fb_fail == "UPnP unavailable · use TAILNET address above (Tailscale friends)" and fallback_l.visible and not fb_fail.contains("VPN") and not fb_fail.contains("PORT FORWARD") and fb_fail.to_lower().contains("tailnet") and copy_b.visible and str(tf.get("copy_label", "")) == "COPY TAILNET IP" and str(tf.get("copy_text", "")) == "100.64.1.2" and bool(tf.get("copy_is_tailnet", false)) and lan_l.visible and str(tf.get("hint", "")).contains("Tailscale friends: JOIN GAME (host pre-filled)") and str(n_f.get("text", "")) == "UPnP unavailable - Tailscale friends can still join (host pre-filled)" and int(tf.get("announce_count", 0)) == 2, "Tailnet HUD failed: non-alarming 'UPnP unavailable · use TAILNET address above (Tailscale friends)' fallback (no VPN/port-forward scare), tailnet line + COPY TAILNET IP, neutral one-shot toast, LAN + join hint kept")
	var fail_copy: bool = await _press(thud, "HostJoinCopyButton")
	var tf_copy: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(fail_copy and str(tf_copy.get("last_copied", "")) == "100.64.1.2" and str(tf_copy.get("copy_label", "")) == "COPIED" and str(tf_copy.get("copy_text", "")) == "100.64.1.2", "Tailnet HUD failed: COPY TAILNET IP copies the tailnet host '100.64.1.2' (not the LAN IP '192.168.1.20') and shows COPIED")
	thud.call("_update_overlays", 1.3)

	# CGNAT + tailnet on a fresh failure transition: calm CGNAT text + neutral toast once.
	thud.call("_apply_host_join_info", {"state": "idle", "mode": ""}, true)
	thud.call("clear_transient_messages")
	thud.call("_apply_host_join_info", {"state": "pending", "mode": "hosting", "port": 9000}, true)
	thud.call("_apply_host_join_info", {"state": "failed", "mode": "hosting", "port": 9000, "mapped": false, "cgnat": true, "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:9000"}, true)
	var tg: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	var n_g: Dictionary = thud.call("get_notification_state") as Dictionary
	_check(tn_label.visible and str(tg.get("fallback", "")) == "ISP NAT detected · TAILNET address works (Tailscale)" and not str(tg.get("fallback", "")).contains("PORT FORWARD") and fallback_l.visible and str(tg.get("title", "")) == "HOSTING UDP 9000" and str(tg.get("copy_label", "")) == "COPY TAILNET IP" and str(tg.get("copy_text", "")) == "100.64.1.2" and bool(tg.get("copy_is_tailnet", false)) and str(tg.get("hint", "")).contains("Tailscale friends: JOIN GAME (host pre-filled)") and str(n_g.get("text", "")) == "UPnP unavailable - Tailscale friends can still join (host pre-filled)" and int(tg.get("announce_count", 0)) == 3, "Tailnet HUD failed + CGNAT: calm 'ISP NAT detected · TAILNET address works (Tailscale)' fallback, tailnet line + COPY TAILNET IP, neutral CGNAT toast once")

	# Clearing the hook reverts the SAME state: no tailnet line, old CGNAT fallback, LAN copy target.
	nm.call("set_tailnet_for_tests", "", 8910)
	thud.call("_apply_host_join_info", {"state": "failed", "mode": "hosting", "port": 9000, "mapped": false, "cgnat": true, "lan_ip": "192.168.1.20", "lan_address": "192.168.1.20:9000"}, true)
	var tc: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(not bool(tc.get("tailnet", true)) and not tn_label.visible and str(tc.get("tailnet_text", "")) == "" and str(tc.get("fallback", "")) == "ISP NAT DETECTED · VPN OR PORT FORWARD NEEDED" and fallback_l.visible and str(tc.get("copy_label", "")) == "COPY LAN IP" and str(tc.get("copy_text", "")) == "192.168.1.20" and not bool(tc.get("copy_is_tailnet", true)) and int(tc.get("announce_count", 0)) == 3, "Tailnet HUD: clearing the hook reverts the same state to the old behavior - no TAILNET line, CGNAT 'VPN OR PORT FORWARD NEEDED' fallback, COPY LAN IP / LAN IP copy target, no extra toast")

	# Tailnet configured does NOT show the panel for a non-host / client.
	nm.call("set_tailnet_for_tests", "100.64.1.2", 8910)
	thud.call("_clear_host_join_forced")
	thud.call("_poll_host_join", true)
	var th: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	var hide_ok: bool = panel != null and not panel.visible and not bool(th.get("visible", true))
	thud.call("_apply_host_join_info", {"state": "ready", "mode": "hosting", "port": 8910, "mapped": true, "external_ip": "203.0.113.5", "join_address": "203.0.113.5:8910"}, false)
	var th2: Dictionary = thud.call("get_host_join_info_state") as Dictionary
	_check(hide_ok and panel != null and not panel.visible and not bool(th2.get("visible", true)) and int(th2.get("announce_count", -1)) == int(tg.get("announce_count", -2)), "Tailnet HUD: panel stays hidden when not hosting even though a tailnet host is configured (non-forced ready payload ignored, no extra toast)")

	# Cleanup: always restore the tailnet hook and free the HUD.
	nm.call("set_tailnet_for_tests", "", 8910)
	thud.call("clear_transient_messages")
	root.remove_child(thud)
	thud.free()
	await _frames(2)
	_check(not bool(nm.call("is_tailnet_configured")) and str(nm.call("get_tailnet_host")) == "" and _block_count(gs) == 0, "Tailnet UI: probe cleared the tailnet hook and left 0 UI blocks")

# ===========================================================================
# M5: IntroCutscene prologue (autostart rules, phases, audio, skip, fallback, replay)
# ===========================================================================

func _set_intro_flag(nm: Node, flag: bool) -> void:
	var pv: Variant = nm.get("profile")
	var p: Dictionary = (pv as Dictionary).duplicate(true) if typeof(pv) == TYPE_DICTIONARY else {}
	p["intro_seen"] = flag
	nm.set("profile", p)


func _intro_phase_is(cut: Node, phase: String) -> bool:
	return str(cut.call("get_phase")) == phase


func _intro_not_playing(cut: Node) -> bool:
	return not bool(cut.call("is_playing")) and str(cut.call("get_phase")) == "finished"


func _record_phase(p: String, arr: Array) -> void:
	arr.append(p)


func _record_intro_finished(entered: bool, arr: Array) -> void:
	arr.append(entered)


func _on_probe_intro_phase(p: String, gs: Node, cap: Dictionary) -> void:
	if p != "messages":
		return
	var h: Node = gs.get_node_or_null("HUD")
	var hui: Node = gs.get_node_or_null("SceneUI")
	cap["hud_hidden"] = 1 if (h is CanvasLayer and not (h as CanvasLayer).visible) else 0
	cap["hub_hidden"] = 1 if (hui is CanvasLayer and not (hui as CanvasLayer).visible) else 0


func _notification_matches_on_hud(hud: Node, full_text: String) -> int:
	if hud == null:
		return 0
	var st: Dictionary = hud.call("get_notification_state") as Dictionary
	var body_want: String = full_text.substr("SURFACE COMMAND:".length()).strip_edges()
	var n: int = 0
	if str(st.get("text", "")) == full_text:
		n += 1
	var q: Array = hud.get("_notif_queue") as Array
	for item_v in q:
		var item: Dictionary = item_v as Dictionary
		if bool(item.get("is_command", false)) and str(item.get("body", "")) == body_want:
			n += 1
	return n


func _probe_intro_cutscene() -> void:
	print("[test_ui_save] M5 IntroCutscene prologue probe (auto-start guard, phases, audio, skip, fallback, replay)")
	var gs: Node = _autoload_node("GameSession")
	var nm: Node = _autoload_node("NetworkManager")
	if gs == null or nm == null or not gs.has_method("host_fresh_lobby"):
		_check(false, "Intro: GameSession + NetworkManager autoloads required")
		return
	# Snapshot profile.cfg + in-memory profile (mark_intro_seen persists the flag).
	var prof_path: String = "user://profile.cfg"
	var prof_had: bool = FileAccess.file_exists(prof_path)
	var prof_backup: String = FileAccess.get_file_as_string(prof_path) if prof_had else ""
	nm.call("get_profile")
	var prof_mem: Dictionary = {}
	var pv: Variant = nm.get("profile")
	if typeof(pv) == TYPE_DICTIONARY:
		prof_mem = (pv as Dictionary).duplicate(true)
	var script_res: Script = load("res://scripts/ui/intro_cutscene.gd") as Script
	_check(script_res != null, "Intro: scripts/ui/intro_cutscene.gd loads as a Script")
	if script_res == null:
		return
	var cs: String = str((nm.call("get_local_info") as Dictionary).get("name", "R-07")) if nm.has_method("get_local_info") else str(prof_mem.get("name", "R-07"))

	# --- (A) Auto-start rules: never headless; only windowed + unseen + main menu + no --no-intro ---
	var blocked_ok: bool = not bool(script_res.call("is_auto_start_allowed", "headless", PackedStringArray(), false, "res://scenes/main_menu.tscn"))
	blocked_ok = blocked_ok and not bool(script_res.call("is_auto_start_allowed", "windows", PackedStringArray(["--no-intro"]), false, "res://scenes/main_menu.tscn"))
	blocked_ok = blocked_ok and not bool(script_res.call("is_auto_start_allowed", "windows", PackedStringArray(["user://x"]), false, "res://scenes/main_menu.tscn", true))
	blocked_ok = blocked_ok and not bool(script_res.call("is_auto_start_allowed", "windows", PackedStringArray(), true, "res://scenes/main_menu.tscn"))
	blocked_ok = blocked_ok and not bool(script_res.call("is_auto_start_allowed", "windows", PackedStringArray(), false, "res://scenes/hub.tscn"))
	blocked_ok = blocked_ok and not bool(script_res.call("is_auto_start_allowed", "windows", PackedStringArray(), false, ""))
	var allowed_ok: bool = bool(script_res.call("is_auto_start_allowed", "windows", PackedStringArray(), false, "res://scenes/main_menu.tscn"))
	_check(blocked_ok and allowed_ok, "Intro auto-start: only windowed + unseen + main_menu + no --no-intro (headless / seen / other scene / --no-intro all blocked)")

	# --- (B) Standalone instance: layer 120, always-processing, inert in headless tests ---
	_set_intro_flag(nm, false)
	var cut: CanvasLayer = script_res.new() as CanvasLayer
	cut.name = "IntroProbeCutscene"
	root.add_child(cut)
	await _frames(3)
	var intro_root: Control = _find(cut, "IntroRoot") as Control
	_check(cut.layer == 120 and cut.process_mode == Node.PROCESS_MODE_ALWAYS and not bool(cut.call("is_playing")) and str(cut.call("get_phase")) == "idle" and intro_root != null and not intro_root.visible, "Intro: CanvasLayer is layer 120 / PROCESS_MODE_ALWAYS and stays idle (no auto-start) in headless tests")
	_check(not bool(cut.call("can_auto_start")), "Intro: can_auto_start() is false under the headless test runner")
	cut.call("skip")
	_check(not bool(cut.call("is_playing")), "Intro: skip() while idle is a safe no-op")
	# Borderless style helpers: no plates in the boot/message text columns.
	var boot_box: Node = _find(cut, "BootLog")
	var msg_feed: Node = _find(cut, "MessageFeed")
	_check(boot_box is VBoxContainer and msg_feed is VBoxContainer and _count_plates(boot_box) == 0 and _count_plates(msg_feed) == 0, "Intro: boot log and recovery-team feed are borderless VBox columns (no panels/boxes)")
	# Progress bar format: 10 blocks, e.g. 40% -> [####------]  40%.
	var p40: String = str(cut.call("_progress_text", 0.4))
	var p0: String = str(cut.call("_progress_text", 0.0))
	var p100: String = str(cut.call("_progress_text", 1.0))
	_check(p40 == "[####------]  40%" and p0 == "[----------]   0%" and p100 == "[##########] 100%", "Intro: boot progress renders blocks + percent ('%s' / '%s' / '%s')" % [p0, p40, p100])

	# --- (C) Full fast-mode run over the menu (auto_host=false): phases, text beats, audio ---
	var phases: Array = []
	var finished_calls: Array = []
	cut.connect("phase_changed", Callable(self, "_record_phase").bind(phases))
	cut.connect("intro_finished", Callable(self, "_record_intro_finished").bind(finished_calls))
	cut.set("fast_mode", true)
	cut.set("force_host_failure", false)
	_check(bool(cut.call("is_audio_library_available")), "Intro: ArtAudio library (scripts/art/audio_library.gd) is detected")
	cut.call("play_intro", false, true)
	_check(bool(cut.call("is_playing")) and str(cut.call("get_phase")) == "black" and not bool(nm.call("has_seen_intro")), "Intro: play_intro(false, true) starts in the black phase even when the intro was already seen (force)")
	# Black phase starts the old-computer boot bed: relay click, PSU hum + static loops, fan spin-up.
	var loop_ids_black: Array = cut.call("get_active_loop_ids") as Array
	var players_black: int = int(cut.call("get_audio_player_count"))
	var played_black: Array = cut.call("get_played_sound_ids") as Array
	_check(loop_ids_black.has("boot_psu_hum") and loop_ids_black.has("boot_static_bed") and played_black.has("boot_relay_click") and players_black >= 2, "Intro: black phase starts looping boot_psu_hum + boot_static_bed plus the relay click (%d players, loops=%s)" % [players_black, str(loop_ids_black)])
	# Missing-audio fallback mid-flight: a second run with the audio library disabled must still complete cleanly.
	var done_c: bool = await _poll_until(_intro_not_playing.bind(cut), 6.0, 0.01)
	var played: Array = cut.call("get_played_sound_ids") as Array
	var missing_ids: Array = []
	for want_id in ["boot_relay_click", "boot_psu_hum", "boot_fan_spinup", "boot_drive_seek", "boot_tape_rewind", "boot_post_beep", "boot_crt_degauss", "boot_static_bed", "boot_uplink_chirp"]:
		if not played.has(want_id):
			missing_ids.append(want_id)
	_check(done_c and finished_calls == [false] and phases == ["black", "boot_commands", "vision_return", "messages", "finishing", "finished"], "Intro: fast standalone run signals black -> boot_commands -> vision_return -> messages -> finishing -> finished and intro_finished(false) (phases=%s finished=%s)" % [str(phases), str(finished_calls)])
	_check(missing_ids.is_empty(), "Intro: boot audio ids registered during the run (relay/psu/fan/drive/tape/beep/degauss/static/uplink; missing=%s)" % str(missing_ids))
	var blog: String = str(cut.call("get_boot_log_text"))
	var beats_ok: bool = blog.contains("SURFACE COMMAND // EMERGENCY RECOVERY UPLINK") and blog.contains("BUNKER 07 — SEALED") and blog.contains("DEGRADED") and blog.contains("waking unit %s" % cs.to_upper()) and blog.contains("chassis bus ..... OK") and blog.contains("recorder pack .. OK") and blog.contains("chest lamp ..... OK") and blog.contains("optic feed ..... NO SIGNAL") and blog.contains("restoring optical feed") and blog.contains("[##########] 100%") and blog.contains("optical link ..... ONLINE")
	_check(beats_ok, "Intro: boot log types the uplink header, Bunker 07 sealed, degraded relay, callsign wake, chassis/recorder/chest-lamp checks, NO SIGNAL optic feed, restore + 100%% progress")
	var mtext: String = str(cut.call("get_messages_text"))
	var header_lbl: Label = _find(cut, "IntroMessageHeader") as Label
	var msg_beats_ok: bool = mtext.contains("%s, can you read us" % cs) and mtext.contains("Bunker 07 sealed") and mtext.contains("left behind") and mtext.contains("optics back") and mtext.contains("recorder pack keeps transmitting")
	_check(msg_beats_ok and header_lbl != null and header_lbl.text == "SURFACE COMMAND // RECOVERY TEAM — LIVE LINK", "Intro: recovery-team transcript uses the callsign, 'left behind', 'optics back', 'recorder' beats under SURFACE COMMAND // RECOVERY TEAM — LIVE LINK")
	var msg_lbl: Label = _find(cut, "WakeMessage") as Label
	var boot_last: Label = null
	if boot_box != null and boot_box.get_child_count() > 0:
		boot_last = boot_box.get_child(boot_box.get_child_count() - 1) as Label
	var boot_lbl: Label = boot_last
	var msg_mat: ShaderMaterial = (msg_lbl.material as ShaderMaterial) if msg_lbl != null else null
	var boot_mat: ShaderMaterial = (boot_lbl.material as ShaderMaterial) if boot_lbl != null else null
	var mcol: Color = msg_lbl.get_theme_color("font_color") if msg_lbl != null else Color.BLACK
	var bcol: Color = boot_lbl.get_theme_color("font_color") if boot_lbl != null else Color.BLACK
	_check(msg_lbl != null and boot_lbl != null and msg_lbl.mouse_filter == Control.MOUSE_FILTER_IGNORE and boot_lbl.mouse_filter == Control.MOUSE_FILTER_IGNORE and mcol.g > 0.75 and mcol.g > mcol.r * 1.3 and bcol.g > 0.7 and bcol.g > bcol.r * 1.2 and msg_mat != null and boot_mat != null and msg_mat.shader != null and msg_mat.shader.code.contains("scan_dark") and boot_mat.shader != null and boot_mat.shader.code.contains("scan_dark") and msg_lbl.get_theme_constant("outline_size") >= 3 and boot_lbl.get_theme_constant("outline_size") >= 3 and boot_lbl.custom_minimum_size.x >= 600.0 and boot_lbl.autowrap_mode == TextServer.AUTOWRAP_OFF, "Intro: boot + recovery-team letters are borderless phosphor green with the old-TV glyph shader and dark outline (boot rows stay single-line in a fixed 660 px column)")
	_check(bool(nm.call("has_seen_intro")) and FileAccess.file_exists(prof_path) and FileAccess.get_file_as_string(prof_path).contains("intro_seen=true"), "Intro: finishing marks the intro seen in NetworkManager and persists intro_seen=true to user://profile.cfg")
	_check(intro_root != null and not intro_root.visible and intro_root.mouse_filter == Control.MOUSE_FILTER_IGNORE and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Intro: overlay root is hidden and click-through after finishing (mouse free)")
	await _frames(4)
	_check((cut.call("get_active_loop_ids") as Array).is_empty() and int(cut.call("get_audio_player_count")) == 0, "Intro: all boot audio loops/one-shots are stopped and freed after finishing (loops=%d players=%d)" % [(cut.call("get_active_loop_ids") as Array).size(), int(cut.call("get_audio_player_count"))])
	# Text layout of the message feed: full transcript fits in the lower-centre of the view.
	var feed_rect: Rect2 = msg_feed.get_global_rect() if msg_feed is Control else Rect2()
	var vp: Vector2 = root.get_visible_rect().size
	_check(msg_feed is Control and feed_rect.size.x > 200.0 and feed_rect.size.x <= 940.5 and feed_rect.position.y >= vp.y * 0.25 and (feed_rect.position.y + feed_rect.size.y) <= vp.y + 0.5 and absf((feed_rect.position.x + feed_rect.size.x * 0.5) - vp.x * 0.5) < 2.0, "Intro: recovery-team transcript sits lower-centre over the live view without overflowing the viewport (x=%.0f y=%.0f w=%.0f h=%.0f vp=%.0fx%.0f)" % [feed_rect.position.x, feed_rect.position.y, feed_rect.size.x, feed_rect.size.y, vp.x, vp.y])
	# play_intro without force is refused once seen.
	phases.clear()
	finished_calls.clear()
	cut.call("play_intro", false, false)
	await _frames(2)
	_check(not bool(cut.call("is_playing")) and phases.is_empty(), "Intro: play_intro(false, false) is ignored once the intro has been seen")

	# --- (D) Missing audio degrades gracefully (ids recorded, no players created, run completes) ---
	var saved_checked: bool = bool(cut.get("_audio_checked"))
	var saved_audio: Variant = cut.get("_audio_script")
	cut.set("_audio_checked", true)
	cut.set("_audio_script", null)
	_set_intro_flag(nm, false)
	phases.clear()
	finished_calls.clear()
	cut.call("play_intro", false, true)
	_check(int(cut.call("get_audio_player_count")) == 0, "Intro: missing audio library creates no AudioStreamPlayers")
	var done_noaudio: bool = await _poll_until(_intro_not_playing.bind(cut), 6.0, 0.01)
	await _frames(2)
	_check(done_noaudio and finished_calls == [false] and int(cut.call("get_audio_player_count")) == 0 and str(cut.call("get_boot_log_text")).contains("optical link ..... ONLINE") and str(cut.call("get_messages_text")).contains("recorder pack keeps transmitting"), "Intro: without ArtAudio the cutscene still completes with the same text and zero audio players")
	cut.set("_audio_checked", saved_checked)
	cut.set("_audio_script", saved_audio)

	# --- (E) Skip keys/click: Space, Enter, Esc and left click each skip cleanly ---
	var skip_events: Array = []
	var ev_space := InputEventKey.new()
	ev_space.keycode = KEY_SPACE
	ev_space.pressed = true
	skip_events.append(["Space", ev_space])
	var ev_enter := InputEventKey.new()
	ev_enter.keycode = KEY_ENTER
	ev_enter.pressed = true
	skip_events.append(["Enter", ev_enter])
	var ev_esc := InputEventKey.new()
	ev_esc.keycode = KEY_ESCAPE
	ev_esc.pressed = true
	skip_events.append(["Esc", ev_esc])
	var ev_click := InputEventMouseButton.new()
	ev_click.button_index = MOUSE_BUTTON_LEFT
	ev_click.pressed = true
	skip_events.append(["Click", ev_click])
	var skip_inputs_ok: bool = true
	for pair_v in skip_events:
		var pair: Array = pair_v as Array
		cut.set("fast_mode", false)
		finished_calls.clear()
		cut.call("play_intro", false, true)
		await _frames(1)
		if not bool(cut.call("is_playing")):
			skip_inputs_ok = false
			continue
		cut.call("_input", pair[1])
		var sk_done: bool = await _poll_until(_intro_not_playing.bind(cut), 3.0, 0.01)
		var loops_after: Array = cut.call("get_active_loop_ids") as Array
		await _frames(3)
		if not (sk_done and finished_calls == [false] and loops_after.is_empty() and int(cut.call("get_audio_player_count")) == 0 and not bool(cut.call("is_playing"))):
			skip_inputs_ok = false
			print("  [info] skip input %s failed (done=%s finished=%s loops=%s players=%d)" % [str(pair[0]), str(sk_done), str(finished_calls), str(loops_after), int(cut.call("get_audio_player_count"))])
	_check(skip_inputs_ok, "Intro: Space / Enter / Esc / left click each skip immediately, stop+fade all boot audio and finish cleanly (no lingering loops or players)")

	# --- (F) Host failure: UPLINK BLOCKED notice, menu fallback, intro still marked seen ---
	cut.set("fast_mode", true)
	cut.set("force_host_failure", true)
	_set_intro_flag(nm, false)
	phases.clear()
	finished_calls.clear()
	cut.call("play_intro", true, true)
	var done_f: bool = await _poll_until(_intro_not_playing.bind(cut), 5.0, 0.01)
	await _frames(4)
	var blocked_label: Label = _find(cut, "BlockedLabel") as Label
	var want_blocked: String = "UPLINK BLOCKED — PORT %d UNAVAILABLE" % int(GameConfig.DEFAULT_PORT)
	_check(done_f and str(cut.call("get_last_blocked_text")) == want_blocked and blocked_label != null and not blocked_label.visible, "Intro: host failure shows the amber 'UPLINK BLOCKED — PORT 8910 UNAVAILABLE' notice then hides it ('%s')" % str(cut.call("get_last_blocked_text")))
	_check(finished_calls == [false] and phases.has("vision_return") and phases.has("finishing") and phases.has("finished") and bool(nm.call("has_seen_intro")) and not bool(nm.call("is_online")) and str(gs.get("phase")) == "menu", "Intro: host failure falls back to the menu with intro_finished(false), marks the intro seen and leaves networking offline (phases=%s)" % str(phases))
	_check((cut.call("get_active_loop_ids") as Array).is_empty() and int(cut.call("get_audio_player_count")) == 0 and intro_root != null and not intro_root.visible, "Intro: host failure stops/frees all boot audio and hides the overlay")
	cut.set("force_host_failure", false)

	# --- (G) Host success: auto-host default port, vision return over the Hub, HUD hidden then restored ---
	_set_intro_flag(nm, false)
	phases.clear()
	finished_calls.clear()
	var cap: Dictionary = {"hud_hidden": -1, "hub_hidden": -1}
	var cap_cb: Callable = Callable(self, "_on_probe_intro_phase").bind(gs, cap)
	cut.connect("phase_changed", cap_cb)
	cut.call("play_intro", true, true)
	var done_g: bool = await _poll_until(_intro_not_playing.bind(cut), 12.0, 0.02)
	if cut.is_connected("phase_changed", cap_cb):
		cut.disconnect("phase_changed", cap_cb)
	var hud_node: Node = gs.get_node_or_null("HUD")
	var hub_ui: Node = gs.get_node_or_null("SceneUI")
	var lp: Node = gs.get("local_player") as Node
	var played_g: Array = cut.call("get_played_sound_ids") as Array
	_check(done_g and finished_calls == [true] and phases.has("messages") and str(gs.get("phase")) == "hub" and bool(nm.call("is_online")), "Intro: auto-host starts the default-port lobby, returns vision over the Hub and finishes with intro_finished(true) (phases=%s finished=%s)" % [str(phases), str(finished_calls)])
	_check(int(cap.get("hud_hidden", -1)) == 1 and int(cap.get("hub_hidden", -1)) == 1, "Intro: HUD + HubUI are hidden while the recovery-team messages play over the Hub (hud_hidden=%d hub_hidden=%d)" % [int(cap.get("hud_hidden", -1)), int(cap.get("hub_hidden", -1))])
	_check(hud_node is CanvasLayer and (hud_node as CanvasLayer).visible and hub_ui is CanvasLayer and (hub_ui as CanvasLayer).visible and not bool(gs.call("is_ui_blocked")), "Intro: finish restores HUD and HubUI visibility and leaves no UI block behind")
	var boot_active: bool = false
	if lp != null and lp.has_method("is_boot_sequence_active"):
		boot_active = bool(lp.call("is_boot_sequence_active"))
	_check(lp != null and not boot_active and played_g.has("boot_servo_stand") and played_g.has("boot_crt_degauss") and played_g.has("boot_uplink_chirp"), "Intro: vision return plays degauss + uplink chirp and the stand-up servo cue, and the player boot sequence is ended (servo=%s rear_ok=%s)" % [str(played_g.has("boot_servo_stand")), str(lp != null and not boot_active)])
	await _frames(2)
	var want_full: String = "SURFACE COMMAND: Recon unit %s online. Prepare at the terminals, then descend." % cs
	var ncount: int = _notification_matches_on_hud(hud_node, want_full)
	_check(ncount == 1, "Intro: finishing posts the Surface Command 'Recon unit <callsign> online…' directive to the HUD exactly once (matches=%d)" % ncount)
	await _frames(4)
	_check((cut.call("get_active_loop_ids") as Array).is_empty() and int(cut.call("get_audio_player_count")) == 0, "Intro: no audio players leak after the Hub finish (loops=%d players=%d)" % [(cut.call("get_active_loop_ids") as Array).size(), int(cut.call("get_audio_player_count"))])
	# Leave the Hub cleanly (same as the pause-menu Leave path).
	cut.set("fast_mode", false)
	gs.call("host_return_to_menu")
	var back_menu: bool = await _wait_for_scene(gs, "main_menu", "", 8.0)
	await _frames(3)
	_check(back_menu and not bool(nm.call("is_online")) and str(gs.get("phase")) == "menu", "Intro: probe returned from the Hub to the main menu")

	# --- (H) Skip during the live host flow: Space during black boots straight into the Hub ---
	cut.set("fast_mode", false)
	_set_intro_flag(nm, false)
	phases.clear()
	finished_calls.clear()
	cut.call("play_intro", true, true)
	await _wait(0.1)
	var pre_skip_phase: String = str(cut.call("get_phase"))
	var loops_before_skip: Array = cut.call("get_active_loop_ids") as Array
	cut.call("_input", ev_space)
	_check(pre_skip_phase == "black" and loops_before_skip.has("boot_psu_hum") and str(cut.call("get_phase")) == "black", "Intro: live auto-host intro is in the black phase with the PSU hum loop before the skip")
	var done_h: bool = await _poll_until(_intro_not_playing.bind(cut), 12.0, 0.02)
	await _frames(3)
	var hud_h: Node = gs.get_node_or_null("HUD")
	var hub_h: Node = gs.get_node_or_null("SceneUI")
	var lp_h: Node = gs.get("local_player") as Node
	_check(done_h and finished_calls == [true] and str(gs.get("phase")) == "hub" and lp_h != null, "Intro: skipping during the black phase still hosts the uplink and lands in the Hub (finished=%s phase=%s)" % [str(finished_calls), str(gs.get("phase"))])
	_check(str(cut.call("get_boot_log_text")) == "" and str(cut.call("get_messages_text")) == "" and phases.has("finished"), "Intro: skip aborts the command typing and recovery-team messages (no partial transcript)")
	_check(hud_h is CanvasLayer and (hud_h as CanvasLayer).visible and hub_h is CanvasLayer and (hub_h as CanvasLayer).visible and not bool(gs.call("is_ui_blocked")) and intro_root != null and not intro_root.visible and intro_root.mouse_filter == Control.MOUSE_FILTER_IGNORE and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Intro: skip restores HUD/HubUI, releases the overlay mouse filter and leaves no UI block (blocked=%s)" % str(gs.call("is_ui_blocked")))
	await _frames(4)
	_check((cut.call("get_active_loop_ids") as Array).is_empty() and int(cut.call("get_audio_player_count")) == 0 and bool(nm.call("has_seen_intro")), "Intro: skip immediately stops/frees all boot audio (no lingering hum/static) and marks the intro seen")
	gs.call("host_return_to_menu")
	var back_menu2: bool = await _wait_for_scene(gs, "main_menu", "", 8.0)
	await _frames(2)
	_check(back_menu2, "Intro: probe returned to the main menu after the skip test")

	# --- (I) MainMenu REPLAY INTRO ghost button ---
	# Use the registered /root/IntroCutscene autoload when present (Lead registers it); otherwise
	# promote the probe instance to that name. The menu only talks to /root/IntroCutscene.
	var existing: Node = root.get_node_or_null("IntroCutscene")
	var intro_node: Node = existing
	if intro_node == null:
		root.remove_child(cut)
		cut.name = "IntroCutscene"
		root.add_child(cut)
		await _frames(2)
		intro_node = cut
	else:
		root.remove_child(cut)
		cut.free()
		cut = null
		await _frames(2)
		if intro_node.has_method("is_playing") and bool(intro_node.call("is_playing")):
			intro_node.call("skip")
			await _poll_until(_intro_not_playing.bind(intro_node), 5.0, 0.01)
		phases.clear()
		finished_calls.clear()
		intro_node.connect("phase_changed", Callable(self, "_record_phase").bind(phases))
		intro_node.connect("intro_finished", Callable(self, "_record_intro_finished").bind(finished_calls))
	_set_intro_flag(nm, false)
	var menu_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	var menu: Control = menu_script.new() as Control
	menu.name = "IntroReplayMenu"
	root.add_child(menu)
	await _frames(3)
	var replay_btn: Button = _find(menu, "ReplayIntroButton") as Button
	var status_lbl: Label = _find(menu, "StatusLabel") as Label
	var footer: Control = _find(menu, "StatusFooter") as Control
	_check(replay_btn != null and replay_btn.text == "REPLAY INTRO" and not replay_btn.visible, "Replay intro: footer button exists ('REPLAY INTRO') and is hidden before the intro has been seen")
	_set_intro_flag(nm, true)
	menu.call("_refresh_profile")
	await _frames(2)
	_check(replay_btn != null and replay_btn.visible and not replay_btn.disabled and footer != null and status_lbl != null and replay_btn.get_parent() == status_lbl.get_parent(), "Replay intro: visible as a subtle ghost button in the status footer once has_seen_intro() is true")
	var btn_rect: Rect2 = replay_btn.get_global_rect() if replay_btn != null else Rect2()
	var foot_rect: Rect2 = footer.get_global_rect() if footer != null else Rect2()
	var screen_w: float = float(root.get_visible_rect().size.x)
	var screen_h: float = float(root.get_visible_rect().size.y)
	_check(replay_btn != null and footer != null and btn_rect.position.x >= 0.0 and btn_rect.position.y >= 0.0 and btn_rect.position.x + btn_rect.size.x <= screen_w + 0.5 and btn_rect.position.y + btn_rect.size.y <= screen_h + 0.5 and btn_rect.position.y + btn_rect.size.y <= foot_rect.position.y + foot_rect.size.y + 0.5 and (status_lbl == null or not btn_rect.intersects(status_lbl.get_global_rect())) and _find(menu, "HostSettingsButton") != null, "Replay intro: footer button fits inside 1280x720 without overlapping the status line or host settings (btn=%.0f,%.0f %.0fx%.0f)" % [btn_rect.position.x, btn_rect.position.y, btn_rect.size.x, btn_rect.size.y])
	menu.call("_set_busy", "host")
	_check(replay_btn != null and not replay_btn.visible, "Replay intro: hidden while the menu is busy (host/join in progress)")
	menu.call("_set_busy", "")
	_check(replay_btn != null and replay_btn.visible, "Replay intro: visible again when the menu is idle")
	# Autoload absent -> hidden gracefully.
	root.remove_child(intro_node)
	menu.call("_refresh_replay_button")
	await _frames(1)
	var hidden_no_auto: bool = replay_btn != null and not replay_btn.visible
	root.add_child(intro_node)
	menu.call("_refresh_replay_button")
	await _frames(2)
	_check(hidden_no_auto and replay_btn != null and replay_btn.visible, "Replay intro: hidden gracefully when /root/IntroCutscene is absent and reappears when it returns")
	# Click -> IntroCutscene.play_intro(true, true): simulate the host-failure fallback so no port is bound.
	intro_node.set("fast_mode", true)
	intro_node.set("force_host_failure", true)
	finished_calls.clear()
	replay_btn.pressed.emit()
	await _frames(1)
	var click_started: bool = bool(intro_node.call("is_playing")) and str(intro_node.call("get_phase")) == "black"
	var click_done: bool = await _poll_until(_intro_not_playing.bind(intro_node), 6.0, 0.01)
	_check(click_started and click_done and finished_calls == [false] and str(intro_node.call("get_last_blocked_text")) == want_blocked and replay_btn != null and replay_btn.visible, "Replay intro: clicking REPLAY INTRO calls play_intro(true, true) (force + auto-host), falls back to the menu on host failure and the button returns")
	intro_node.set("fast_mode", false)
	intro_node.set("force_host_failure", false)
	root.remove_child(menu)
	menu.free()
	await _frames(2)

	# --- Cleanup: remove the test cutscene node (if added) and restore the profile snapshot ---
	if intro_node == cut and cut != null:
		root.remove_child(cut)
		cut.free()
		cut = null
	await _frames(2)
	if prof_had:
		var pf: FileAccess = FileAccess.open(prof_path, FileAccess.WRITE)
		if pf != null:
			pf.store_string(prof_backup)
			pf.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prof_path))
	if not prof_mem.is_empty():
		nm.set("profile", prof_mem.duplicate(true))
	_check(nm.get("profile") != null and str(gs.get("phase")) == "menu" and not bool(nm.call("is_online")), "Intro: probe restored the profile snapshot and left the game offline on the menu")
	_check(str(nm.call("has_seen_intro")) == str(bool(prof_mem.get("intro_seen", false))).to_lower(), "Intro: has_seen_intro() restored to its original value (%s)" % str(nm.call("has_seen_intro")))


# ===========================================================================
# M5: save-slot UX / Core Data feedback / endless-upgrade / load roundtrip UI probe
# ===========================================================================

func _autosave_state_is(hud: Node, state: String) -> bool:
	if hud == null or not is_instance_valid(hud) or not hud.has_method("get_autosave_status"):
		return false
	var st: Dictionary = hud.call("get_autosave_status") as Dictionary
	return str(st.get("state", "")) == state


func _hud_has_notification(hud: Node, text: String) -> bool:
	if hud == null or not is_instance_valid(hud) or not hud.has_method("get_notification_state"):
		return false
	var st: Dictionary = hud.call("get_notification_state") as Dictionary
	if str(st.get("text", "")) == text or str(st.get("body", "")) == text:
		return true
	var q: Array = hud.get("_notif_queue") as Array
	for item_v in q:
		if typeof(item_v) == TYPE_DICTIONARY:
			var item: Dictionary = item_v as Dictionary
			var body: String = str(item.get("body", ""))
			if body == text or ("SURFACE COMMAND: " + body) == text:
				return true
	return false


func _hud_no_resource_labels(hud: Node) -> bool:
	if hud == null or not is_instance_valid(hud):
		return false
	return hud.get_node_or_null("HUDRoot/ResourcesPanel") == null and hud.get("_core_label") == null and hud.get("_research_label") == null and hud.get("_scrap_label") == null and hud.find_child("ResourcesPanel", true, false) == null


func _hud_no_vitals_plate(hud: Node) -> bool:
	if hud == null or not is_instance_valid(hud):
		return false
	return hud.get_node_or_null("HUDRoot/VitalsPanel") == null and hud.get("_bar_health") == null and hud.get("_bar_stamina") == null and hud.get("_bar_battery") == null and hud.get("_val_health") == null and hud.get("_val_stamina") == null and hud.get("_val_battery") == null and hud.find_child("VitalsPanel", true, false) == null

func _slot_file_text(sm: Node, slot: int) -> String:
	if sm == null:
		return ""
	var pv: Variant = sm.call("slot_path", slot)
	var p: String = str(pv) if typeof(pv) == TYPE_STRING else ""
	if p == "" or not FileAccess.file_exists(p):
		return ""
	return FileAccess.get_file_as_string(p)


func _slot_save_safe(sm: Node, slot: int) -> Dictionary:
	if sm == null or not sm.has_method("load_run"):
		return {}
	var v: Variant = sm.call("load_run", slot)
	if typeof(v) == TYPE_DICTIONARY:
		return v as Dictionary
	return {}


func _saved_run_matches(sm: Node, slot: int, floor_depth: int, research: int, upgrades: Dictionary) -> bool:
	if sm == null or not sm.has_method("load_run"):
		return false
	var sv: Variant = sm.call("load_run", slot)
	if typeof(sv) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = sv as Dictionary
	if int(d.get("floor_depth", -1)) != floor_depth or int(d.get("research", -1)) != research:
		return false
	if int(d.get("active_slot", -1)) != slot:
		return false
	var up_v: Variant = d.get("upgrades", {})
	if typeof(up_v) != TYPE_DICTIONARY:
		return false
	var up: Dictionary = up_v as Dictionary
	if up.size() != upgrades.size():
		return false
	for k in upgrades.keys():
		if int(up.get(k, -1)) != int(upgrades[k]):
			return false
	return true


func _probe_m5_saves_rewards_vending() -> void:
	print("[test_ui_save] M5 saves / Core Data / endless-upgrade / load-roundtrip probe")
	var gs: Node = _autoload_node("GameSession")
	var nm: Node = _autoload_node("NetworkManager")
	var sm: Node = _autoload_node("SaveManager")
	if gs == null or nm == null or sm == null:
		_check(false, "M5 saves: GameSession + NetworkManager + SaveManager autoloads required")
		return
	# --- Snapshot profile + every save slot (all restored at the end) ---
	var prof_path: String = "user://profile.cfg"
	var prof_had: bool = FileAccess.file_exists(prof_path)
	var prof_backup: String = FileAccess.get_file_as_string(prof_path) if prof_had else ""
	nm.call("get_profile")
	var prof_mem: Dictionary = {}
	var pv: Variant = nm.get("profile")
	if typeof(pv) == TYPE_DICTIONARY:
		prof_mem = (pv as Dictionary).duplicate(true)
	var core_start: int = int(nm.call("get_core_data"))
	var slot_snap: Array = []
	for slot in [1, 2, 3]:
		var sp: String = str(sm.call("slot_path", slot))
		var shad: bool = FileAccess.file_exists(sp)
		slot_snap.append({"slot": slot, "path": sp, "had": shad, "text": FileAccess.get_file_as_string(sp) if shad else ""})

	# --- Seed three mixed slots: 1 valid (2 survivors + walkie state), 2 corrupt, 3 empty ---
	var s1: Dictionary = {
		"version": 1, "seed": 777001, "floor_depth": 3, "active_slot": 1,
		"research": 99, "scrap": 12, "upgrades": {"flashlight_overcharge": 1, "suit_plating": 1},
		"core_awarded_floor": 3, "saved_at": "2026-12-26T12:00:00",
		"players": {
			"probe_a": {"peer_id": 1, "name": "Probe A", "inventory": [{"id": "walkie_talkie", "count": 1}, {"id": "stun_baton", "count": 1}, null, null], "health": 80.0, "battery": 70.0, "walkie_on": true, "walkie_charge": 82.0},
			"probe_b": {"peer_id": 2, "name": "Probe B", "inventory": [{"id": "battery_pack", "count": 1}, null, null, null], "health": 65.0, "battery": 100.0, "walkie_on": false, "walkie_charge": 100.0},
		},
	}
	_check(bool(sm.call("save_run", 1, s1)), "M5 saves: seeded slot 1 with a 2-survivor save (upgrades, economy, walkie state)")
	_write_raw(str(sm.call("slot_path", 2)), "{ corrupt json")
	_check(bool(sm.call("delete_save", 3)), "M5 saves: slot 3 cleared for the fresh-run checks")
	var slot1_sentinel: String = _slot_file_text(sm, 1)
	var slot2_sentinel: String = _slot_file_text(sm, 2)

	# =====================================================================
	# Phase A: Hub Descent modal — mixed slots, corrupt/incomplete guards, wrong-slot safety
	# =====================================================================
	_check(bool(gs.call("host_fresh_lobby", 18934)), "M5 saves: host_fresh_lobby(18934) starts the lobby")
	var hub_ok: bool = await _wait_for_scene(gs, "hub", "hub_ui")
	await _frames(3)
	_check(hub_ok, "M5 saves: back in the Surface Hub")
	var ui: Node = gs.get_node_or_null("SceneUI")
	var hud: Node = gs.get_node_or_null("HUD")
	_check(ui != null and hud != null, "M5 saves: HubUI and HUD present")
	if ui == null or hud == null:
		return
	gs.call("request_terminal", "descent_elevator", gs.get("local_player"))
	await _frames(3)
	_check(_btn_text(ui, "SlotButton1") == "SLOT 1  ·  FLOOR 3 SAVE" and _btn_text(ui, "SlotButton2") == "SLOT 2  ·  DAMAGED FILE" and _btn_text(ui, "SlotButton3") == "SLOT 3  ·  EMPTY", "M5 saves: slot buttons label mixed states ('%s' / '%s' / '%s')" % [_btn_text(ui, "SlotButton1"), _btn_text(ui, "SlotButton2"), _btn_text(ui, "SlotButton3")])
	_check(_btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 1" and _btn_text(ui, "LoadSavedButton") == "LOAD SAVED RUN  ·  SLOT 1" and not _btn_disabled(ui, "LoadSavedButton") and int(gs.get("active_slot")) == 1, "M5 saves: modal opens on GameSession.active_slot (slot 1) with Load enabled for the valid save")
	var d1: String = _collect_labels(_find(ui, "ElevatorDetailBox"))
	_check(d1.contains("SAVED RUN — FLOOR 3") and d1.contains("777001") and d1.contains("SURVIVORS") and d1.contains("2") and d1.contains("99") and d1.contains("12") and d1.contains("2026-12-26 12:00 UTC") and d1.contains("ACTIVE SLOT") and d1.contains("1"), "M5 saves: slot 1 summary lists floor 3 / seed 777001 / 2 survivors / 99 Research / 12 Scrap / saved-at / active slot")
	await _press(ui, "SlotButton2")
	await _frames(2)
	_check(int(gs.get("active_slot")) == 2 and _btn_disabled(ui, "LoadSavedButton") and _btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 2", "M5 saves: selecting corrupt slot 2 sets active_slot 2, disables Load and retargets Start to slot 2")
	var d2: String = _collect_labels(_find(ui, "ElevatorDetailBox"))
	_check(d2.contains("DAMAGED SAVE FILE — SLOT 2") and d2.contains("cannot load it") and _label_text(ui, "ElevatorFeedbackLabel").contains("no valid save"), "M5 saves: corrupt slot shows DAMAGED SAVE FILE detail and 'no valid save' feedback")
	ui.call("_on_elevator_load_pressed")
	await _frames(2)
	_check(_label_text(ui, "ElevatorFeedbackLabel") == "Slot 2 has no valid saved run to load." and str(gs.get("phase")) == "hub" and str(gs.get("scene_id")) == "hub" and bool(ui.call("is_modal_open")) and _block_count(gs) == 1, "M5 saves: Load on a damaged slot refuses, keeps the modal open and never leaves the Hub")
	await _press(ui, "SlotButton3")
	await _frames(2)
	_check(int(gs.get("active_slot")) == 3 and _btn_disabled(ui, "LoadSavedButton") and _btn_text(ui, "StartDescentButton") == "START NEW DESCENT  ·  SLOT 3" and _collect_labels(_find(ui, "ElevatorDetailBox")).contains("EMPTY SLOT — SLOT 3"), "M5 saves: empty slot 3 disables Load and is explained as EMPTY SLOT")
	# Incomplete save (valid JSON, seed 0) -> not loadable, never loaded.
	_write_raw(str(sm.call("slot_path", 3)), "{\"version\": 1, \"seed\": 0, \"floor_depth\": 2, \"saved_at\": \"2026-12-26T12:00:00\"}")
	await _push_escape()
	await _frames(2)
	gs.call("request_terminal", "descent_elevator", gs.get("local_player"))
	await _frames(3)
	await _press(ui, "SlotButton3")
	await _frames(2)
	var inc_listed: Array = sm.call("list_saves") as Array
	var inc_meta: Dictionary = inc_listed[2] as Dictionary if inc_listed.size() >= 3 else {}
	_check(_btn_text(ui, "SlotButton3") == "SLOT 3  ·  INCOMPLETE SAVE" and _btn_disabled(ui, "LoadSavedButton") and _collect_labels(_find(ui, "ElevatorDetailBox")).contains("INCOMPLETE SAVE — SLOT 3") and bool(inc_meta.get("incomplete", false)) and not bool(inc_meta.get("valid", true)), "M5 saves: incomplete save (seed 0) is labelled INCOMPLETE SAVE / incomplete=true and Load stays disabled")
	ui.call("_on_elevator_load_pressed")
	await _frames(2)
	var guard_fb: String = _label_text(ui, "ElevatorFeedbackLabel")
	var direct_load: Variant = gs.call("host_load_saved_run", 3)
	await _frames(2)
	_check(guard_fb == "Slot 3 has no valid saved run to load." and typeof(direct_load) == TYPE_BOOL and not bool(direct_load) and str(gs.get("phase")) == "hub" and str(gs.get("scene_id")) == "hub", "M5 saves: incomplete slot is rejected by both the modal handler and GameSession.host_load_saved_run (no transition)")
	await _push_escape()
	await _frames(2)
	# Fresh run on slot 3 must never touch the sentinel saves in slots 1 / 2.
	_check(bool(sm.call("delete_save", 3)), "M5 saves: slot 3 cleared again for the fresh descent")
	gs.call("request_terminal", "descent_elevator", gs.get("local_player"))
	await _frames(3)
	await _press(ui, "SlotButton3")
	await _frames(2)
	await _press(ui, "StartDescentButton")
	var in_fac: bool = await _wait_for_scene(gs, "facility", "", 8.0)
	await _frames(3)
	_check(in_fac and int(gs.get("floor_depth")) == 1 and int(gs.get("active_slot")) == 3 and str(gs.get("phase")) == "facility", "M5 saves: START NEW DESCENT on slot 3 enters facility floor 1 with active_slot 3")
	_check(_slot_file_text(sm, 1) == slot1_sentinel and _slot_file_text(sm, 2) == slot2_sentinel and not bool(sm.call("has_save", 3)), "M5 saves: starting a new run on slot 3 leaves slots 1 and 2 byte-identical and writes nothing before the first Airlock")

	# =====================================================================
	# Phase B: Airlock floor 1 — autosave indicator, Core Data award, vending upgrades
	# =====================================================================
	gs.call("facility_request_airlock")
	var in_air1: bool = await _wait_for_scene(gs, "airlock", "airlock_ui", 8.0)
	await _frames(3)
	_check(in_air1 and int(gs.get("floor_depth")) == 1, "M5 autosave: from_facility entry reaches the floor 1 Airlock")
	var aui: Node = gs.get_node_or_null("SceneUI")
	var hud1: Node = gs.get_node_or_null("HUD")
	var lp: Node = gs.get("local_player") as Node
	if aui == null or hud1 == null or lp == null:
		_check(false, "M5 autosave: AirlockUI, HUD and local player present")
		return
	hud1.call("_poll_state")
	var as0: Dictionary = hud1.call("get_autosave_status") as Dictionary
	var banner_lbl: Label = _find(hud1, "AirlockBannerLabel") as Label
	var autosave_lbl: Label = _find(hud1, "AutosaveStatusLabel") as Label
	_check(as0.get("label_visible", false) == true and str(as0.get("state", "")) == "pending" and str(as0.get("text", "")) == "AUTOSAVE // SLOT 3 STANDING BY" and int(as0.get("slot", 0)) == 3, "M5 autosave: Airlock HUD shows 'AUTOSAVE // SLOT 3 STANDING BY' on arrival (state=%s text='%s')" % [str(as0.get("state", "")), str(as0.get("text", ""))])
	_check(banner_lbl != null and banner_lbl.text.contains("AIRLOCK") and banner_lbl.text.contains("READY CHECK") and autosave_lbl != null and autosave_lbl.get_theme_font("font") == UIArt.font("mono"), "M5 autosave: autosave line sits in the Airlock banner as a mono CRT read-out under the airlock status ('%s')" % (banner_lbl.text if banner_lbl != null else "<missing>"))
	# Core Data extracted notification + award (+30 for floor 1) and resource row refresh.
	var core1: int = core_start + 30
	var cd_notif: bool = await _poll_until(_hud_has_notification.bind(hud1, "Core Data extracted: +30"), 3.0, 0.05)
	await _frames(1)
	var nst1: Dictionary = hud1.call("get_notification_state") as Dictionary
	_check(cd_notif and str(nst1.get("text", "")) == "Core Data extracted: +30" and str(nst1.get("phase", "")) == "typing", "M5 core: Airlock entry types the 'Core Data extracted: +30' notification first (state=%s)" % str(nst1.get("phase", "")))
	_check(int(nm.call("get_core_data")) == core1 and _hud_no_resource_labels(hud1), "M5 core: Core Data award lands in the profile (%d) and the HUD keeps no top-right resource plate (resources live on Hub/Airlock wall screens)" % core1)
	# Standard GameSession autosave lands ~0.8 s after arrival -> banner flips to ARCHIVED.
	var arch_ok: bool = await _poll_until(_autosave_state_is.bind(hud1, "archived"), 4.0, 0.05)
	await _frames(2)
	var as1: Dictionary = hud1.call("get_autosave_status") as Dictionary
	var as_text1: String = str(as1.get("text", ""))
	_check(arch_ok and bool(as1.get("archived", false)) and int(as1.get("slot", 0)) == 3 and as_text1.begins_with("AUTOSAVE // SLOT 3 ARCHIVED") and as_text1.contains("UTC") and str(as1.get("saved_at", "")).ends_with("UTC") and autosave_lbl != null and autosave_lbl.get_theme_color("font_color").is_equal_approx(UIArt.PHOSPHOR), "M5 autosave: banner flips to green '%s' once the slot file changes on disk" % as_text1)
	var s3: Dictionary = _slot_save_safe(sm, 3)
	var s3_players: Dictionary = {}
	if typeof(s3.get("players", null)) == TYPE_DICTIONARY:
		s3_players = s3.get("players", {}) as Dictionary
	var walkie_saved: bool = false
	for pk in s3_players.keys():
		var pe: Variant = s3_players[pk]
		if typeof(pe) == TYPE_DICTIONARY and (pe as Dictionary).has("walkie_on") and (pe as Dictionary).has("walkie_charge"):
			walkie_saved = true
	_check(int(s3.get("floor_depth", -1)) == 1 and int(s3.get("active_slot", -1)) == 3 and int(s3.get("research", -1)) == 0 and s3_players.size() == 1 and walkie_saved, "M5 saves: slot 3 autosave written for the new run (floor 1, active_slot 3, 1 survivor with walkie_on/walkie_charge)")
	_check(_slot_file_text(sm, 1) == slot1_sentinel and _slot_file_text(sm, 2) == slot2_sentinel, "M5 saves: the Airlock autosave only wrote the active slot (slots 1 and 2 untouched)")

	# --- Vending floor 1: pips/costs, maxed, Med-Gel repeat, scrap conversion, no stale affordability ---
	gs.call("add_run_currency", "research", 115)
	gs.call("add_run_currency", "scrap", 20)
	await _frames(3)
	_check(int(gs.get("research_total")) == 115 and int(gs.get("scrap_total")) == 20 and _hud_no_resource_labels(hud1), "M5 vending: economy follows add_run_currency (Research 115 / Scrap 20 on GameSession) and the HUD has no resource plate")
	gs.call("request_terminal", "vending", gs.get("local_player"))
	await _frames(3)
	_check(bool(aui.call("is_modal_open")) and str(aui.call("get_open_terminal_type")) == "vending" and _block_count(gs) == 1, "M5 vending: Vending Terminal opens with one UI block")
	_check(_label_text(aui, "VendingResearchLabel") == "115" and _label_text(aui, "VendingScrapLabel") == "20" and _label_text(aui, "VendingCoreLabel") == str(core1), "M5 vending: balance header shows Research 115 / Scrap 20 / Core Data %d" % core1)
	var offers_ok: bool = _btn_text(aui, "Buy_flashlight_overcharge") == "BUY  ·  55" and not _btn_disabled(aui, "Buy_flashlight_overcharge") and _btn_text(aui, "Buy_suit_plating") == "BUY  ·  50" and not _btn_disabled(aui, "Buy_suit_plating") and _btn_text(aui, "Buy_runner_serum") == "BUY  ·  45" and not _btn_disabled(aui, "Buy_runner_serum") and _btn_text(aui, "Buy_med_gel") == "HEAL TEAM" and not _btn_disabled(aui, "Buy_med_gel") and _btn_text(aui, "Buy_convert_scrap") == "RECYCLE 5 SCRAP" and not _btn_disabled(aui, "Buy_convert_scrap")
	_check(offers_ok, "M5 vending: all five offers enabled and priced at level 0 (55 / 50 / 45 / HEAL TEAM 25 / RECYCLE 5 SCRAP)")
	var cards0: String = _collect_labels(_find(aui, "OfferCard_flashlight_overcharge")) + "|" + _collect_labels(_find(aui, "OfferCard_suit_plating")) + "|" + _collect_labels(_find(aui, "OfferCard_runner_serum")) + "|" + _collect_labels(_find(aui, "OfferCard_med_gel")) + "|" + _collect_labels(_find(aui, "OfferCard_convert_scrap"))
	_check(cards0.contains("LEVEL 0 / 2") and cards0.contains("REPEATABLE") and cards0.contains("CONVERSION  ·  5 SCRAP → 12 RESEARCH"), "M5 vending: upgrade cards show level pips text LEVEL 0 / 2; Med-Gel is badged REPEATABLE and Scrap conversion badged 5 SCRAP → 12 RESEARCH")
	# Buy Halide Overcharge (55) -> 60 left; the next level (90) must not stay affordable.
	await _press(aui, "Buy_flashlight_overcharge")
	await _frames(3)
	var oc_btn1: Button = _find(aui, "Buy_flashlight_overcharge") as Button
	var oc_card1: String = _collect_labels(_find(aui, "OfferCard_flashlight_overcharge"))
	_check(int(gs.get("research_total")) == 60 and int((gs.get("run_upgrades") as Dictionary).get("flashlight_overcharge", 0)) == 1 and _label_text(aui, "VendingResearchLabel") == "60", "M5 vending: Halide Overcharge bought for 55 -> level 1, Research 60, header refreshed")
	_check(_btn_text(aui, "Buy_flashlight_overcharge") == "BUY  ·  90" and _btn_disabled(aui, "Buy_flashlight_overcharge") and oc_btn1 != null and not _sb_bg(oc_btn1, "normal").is_equal_approx(UIArt.AMBER_BG) and oc_card1.contains("LEVEL 1 / 2") and oc_card1.contains("90 Research  ·  have 60"), "M5 vending: after the purchase the 90-cost level 2 is immediately disabled (no stale affordability) and shows 'have 60' with LEVEL 1 / 2 pips ('%s')" % oc_card1.replace("\n", " "))
	# Buy Suit Plating (50) -> 10 left: Med-Gel flips to disabled, Recycle Scrap stays enabled.
	await _press(aui, "Buy_suit_plating")
	await _frames(3)
	var mg_card1: String = _collect_labels(_find(aui, "OfferCard_med_gel"))
	_check(int(gs.get("research_total")) == 10 and int((gs.get("run_upgrades") as Dictionary).get("suit_plating", 0)) == 1 and _btn_text(aui, "Buy_suit_plating") == "BUY  ·  85" and _btn_disabled(aui, "Buy_suit_plating") and _collect_labels(_find(aui, "OfferCard_suit_plating")).contains("LEVEL 1 / 2") and _btn_disabled(aui, "Buy_med_gel") and mg_card1.contains("25 Research  ·  have 10") and not _btn_disabled(aui, "Buy_convert_scrap"), "M5 vending: after Suit Plating (Research 10) Med-Gel flips to disabled with 'have 10' while Scrap conversion stays enabled")
	# Scrap conversion: 5 Scrap -> 12 Research.
	await _press(aui, "Buy_convert_scrap")
	await _frames(3)
	_check(int(gs.get("scrap_total")) == 15 and int(gs.get("research_total")) == 22 and _label_text(aui, "VendingScrapLabel") == "15" and _label_text(aui, "VendingResearchLabel") == "22" and not _btn_disabled(aui, "Buy_convert_scrap") and _btn_disabled(aui, "Buy_med_gel") and _btn_disabled(aui, "Buy_flashlight_overcharge"), "M5 vending: Recycle Scrap converts 5 -> 12 (15 Scrap / 22 Research) and disabled offers stay disabled")
	# Grant 200 -> offers affordable again; max out overcharge + plating; serum to level 1.
	gs.call("add_run_currency", "research", 200)
	await _frames(3)
	_check(_label_text(aui, "VendingResearchLabel") == "222" and not _btn_disabled(aui, "Buy_flashlight_overcharge") and _btn_text(aui, "Buy_flashlight_overcharge") == "BUY  ·  90" and _sb_bg(_find(aui, "Buy_flashlight_overcharge") as Button, "normal").is_equal_approx(UIArt.AMBER_BG) and not _btn_disabled(aui, "Buy_med_gel"), "M5 vending: after adding 200 Research the level 2 offer and Med-Gel flip back to amber/enabled")
	await _press(aui, "Buy_flashlight_overcharge")
	await _frames(3)
	_check(int((gs.get("run_upgrades") as Dictionary).get("flashlight_overcharge", 0)) == 2 and _btn_text(aui, "Buy_flashlight_overcharge") == "MAXED" and _btn_disabled(aui, "Buy_flashlight_overcharge") and _collect_labels(_find(aui, "OfferCard_flashlight_overcharge")).contains("LEVEL 2 / 2") and _collect_labels(_find(aui, "OfferCard_flashlight_overcharge")).contains("MAXED"), "M5 vending: Halide Overcharge reaches level 2 -> MAXED, disabled, LEVEL 2 / 2 pips (Research %d)" % int(gs.get("research_total")))
	await _press(aui, "Buy_suit_plating")
	await _frames(3)
	_check(int((gs.get("run_upgrades") as Dictionary).get("suit_plating", 0)) == 2 and _btn_text(aui, "Buy_suit_plating") == "MAXED" and _btn_disabled(aui, "Buy_suit_plating") and int(gs.get("research_total")) == 47, "M5 vending: Suit Plating reaches level 2 -> MAXED (Research 47)")
	await _press(aui, "Buy_runner_serum")
	await _frames(3)
	_check(int((gs.get("run_upgrades") as Dictionary).get("runner_serum", 0)) == 1 and _btn_text(aui, "Buy_runner_serum") == "BUY  ·  75" and _btn_disabled(aui, "Buy_runner_serum") and _collect_labels(_find(aui, "OfferCard_runner_serum")).contains("LEVEL 1 / 2") and int(gs.get("research_total")) == 2, "M5 vending: Runner's Serum level 1 -> next cost 75 disabled at Research 2 with LEVEL 1 / 2 pips")
	# Med-Gel is repeatable (and heals the squad) while Research lasts.
	gs.call("add_run_currency", "research", 30)
	await _frames(3)
	lp.set("health", 40.0)
	await _frames(1)
	await _press(aui, "Buy_med_gel")
	await _frames(3)
	var heal_ok1: bool = float(lp.get("health")) >= float(lp.call("get_max_health")) - 0.01
	_check(heal_ok1 and int(gs.get("research_total")) == 7 and _label_text(aui, "VendingFeedbackLabel").begins_with("Purchased: Med-Gel Infusion"), "M5 vending: Med-Gel heals the damaged player to full for 25 Research (health %.0f / %.0f, Research 7)" % [float(lp.get("health")), float(lp.call("get_max_health"))])
	gs.call("add_run_currency", "research", 25)
	await _frames(3)
	_check(not _btn_disabled(aui, "Buy_med_gel") and _btn_text(aui, "Buy_med_gel") == "HEAL TEAM", "M5 vending: Med-Gel is offered again once 25 Research is available (repeatable)")
	await _press(aui, "Buy_med_gel")
	await _frames(3)
	_check(int(gs.get("research_total")) == 7 and _label_text(aui, "VendingFeedbackLabel").begins_with("Purchased: Med-Gel Infusion") and _btn_disabled(aui, "Buy_med_gel"), "M5 vending: second Med-Gel purchase succeeds (Research 7 left) and the button disables again")
	# Purchases re-schedule the Airlock autosave: slot 3 refreshes with the new build and the banner stays archived.
	var rearch_ok: bool = await _poll_until(_saved_run_matches.bind(sm, 3, 1, 7, {"flashlight_overcharge": 2, "suit_plating": 2, "runner_serum": 1}), 4.0, 0.05)
	await _frames(3)
	var as2: Dictionary = hud1.call("get_autosave_status") as Dictionary
	_check(rearch_ok and str(as2.get("state", "")) == "archived" and str(as2.get("text", "")).begins_with("AUTOSAVE // SLOT 3 ARCHIVED"), "M5 autosave: purchases trigger a fresh autosave - slot 3 now stores floor 1 with overcharge 2 / plating 2 / serum 1 and Research 7; banner stays ARCHIVED ('%s')" % str(as2.get("text", "")))
	_check(_slot_file_text(sm, 1) == slot1_sentinel and _slot_file_text(sm, 2) == slot2_sentinel, "M5 saves: repeated autosaves after purchases still only write slot 3")
	await _push_escape()
	await _frames(2)
	_check(not bool(aui.call("is_modal_open")) and _block_count(gs) == 0, "M5 vending: Esc closes vending and releases the UI block")

	# =====================================================================
	# Phase C: endless run — economy/upgrades persist between floors, HUD reflects them
	# =====================================================================
	gs.call("add_run_currency", "research", 100)
	gs.call("add_run_currency", "scrap", 10)
	await _frames(2)
	gs.call("request_terminal", "host_override", gs.get("local_player"))
	await _frames(3)
	await _press(aui, "OverrideConfirmButton")
	var in_fac2: bool = await _wait_for_scene(gs, "facility", "", 8.0)
	await _frames(3)
	var hud1b: Node = gs.get_node_or_null("HUD")
	_check(in_fac2 and int(gs.get("floor_depth")) == 2 and int(gs.get("research_total")) == 107 and int(gs.get("scrap_total")) == 25 and int((gs.get("run_upgrades") as Dictionary).get("runner_serum", 0)) == 1 and int((gs.get("run_upgrades") as Dictionary).get("flashlight_overcharge", 0)) == 2, "M5 endless: descending to floor 2 keeps run economy and upgrades (Research 107, Scrap 25, overcharge 2 / plating 2 / serum 1)")
	_check(hud1b != null and _hud_no_resource_labels(hud1b) and int(gs.get("research_total")) == 107 and int(gs.get("scrap_total")) == 25, "M5 endless: floor 2 keeps the carried Research 107 / Scrap 25 on GameSession; the HUD carries no resource plate")
	gs.call("facility_request_airlock")
	var in_air2: bool = await _wait_for_scene(gs, "airlock", "airlock_ui", 8.0)
	await _frames(3)
	var aui2: Node = gs.get_node_or_null("SceneUI")
	var hud2: Node = gs.get_node_or_null("HUD")
	_check(in_air2 and int(gs.get("floor_depth")) == 2 and aui2 != null and hud2 != null, "M5 endless: floor 2 Airlock reached with AirlockUI and HUD")
	if aui2 == null or hud2 == null:
		return
	var core2: int = core_start + 30 + 40   # floor 1 award 30; floor 2 award 20 + 10 x 2 = 40
	var cd2: bool = await _poll_until(_hud_has_notification.bind(hud2, "Core Data extracted: +40"), 3.0, 0.05)
	var core2_ok: bool = int(nm.call("get_core_data")) == core2 and _hud_no_resource_labels(hud2)
	_check(cd2 and core2_ok, "M5 core: floor 2 Airlock awards +40 (20 + 10 x 2) -> Core Data %d, notification typed; no HUD resource row remains" % core2)
	gs.call("request_terminal", "vending", gs.get("local_player"))
	await _frames(3)
	_check(_label_text(aui2, "VendingResearchLabel") == "107" and _label_text(aui2, "VendingScrapLabel") == "25", "M5 endless: floor 2 vending header shows the carried economy (107 Research / 25 Scrap)")
	var serum2_card: String = _collect_labels(_find(aui2, "OfferCard_runner_serum"))
	_check(_btn_text(aui2, "Buy_flashlight_overcharge") == "MAXED" and _btn_disabled(aui2, "Buy_flashlight_overcharge") and _btn_text(aui2, "Buy_suit_plating") == "MAXED" and _btn_disabled(aui2, "Buy_suit_plating") and _btn_text(aui2, "Buy_runner_serum") == "BUY  ·  75" and not _btn_disabled(aui2, "Buy_runner_serum") and serum2_card.contains("LEVEL 1 / 2"), "M5 endless: floor 2 vending keeps purchased levels (overcharge/plating MAXED, serum LEVEL 1 / 2 priced 75 and affordable)")
	await _press(aui2, "Buy_runner_serum")
	await _frames(3)
	_check(int((gs.get("run_upgrades") as Dictionary).get("runner_serum", 0)) == 2 and _btn_text(aui2, "Buy_runner_serum") == "MAXED" and _btn_disabled(aui2, "Buy_runner_serum") and int(gs.get("research_total")) == 32, "M5 endless: buying Runner's Serum level 2 on floor 2 spends 75 (Research 32) and maxes it")
	await _push_escape()
	await _frames(2)
	# Floor 2 autosave: the next floor overwrites only slot 3; the HUD indicator re-arms per airlock.
	var arch2: bool = await _poll_until(_autosave_state_is.bind(hud2, "archived"), 4.0, 0.05)
	var arch2b: bool = await _poll_until(_saved_run_matches.bind(sm, 3, 2, 32, {"flashlight_overcharge": 2, "suit_plating": 2, "runner_serum": 2}), 4.0, 0.05)
	var as_f2: Dictionary = hud2.call("get_autosave_status") as Dictionary
	_check(arch2 and arch2b and str(as_f2.get("text", "")).begins_with("AUTOSAVE // SLOT 3 ARCHIVED") and _slot_file_text(sm, 1) == slot1_sentinel and _slot_file_text(sm, 2) == slot2_sentinel, "M5 autosave: floor 2 Airlock archives floor 2 + finished upgrades to slot 3 only; HUD indicator shows '%s'" % str(as_f2.get("text", "")))

	# =====================================================================
	# Phase D: back to hub — meta terminal enough/insufficient/newly-affordable + next-spawn bonuses
	# =====================================================================
	gs.call("host_return_to_menu")
	var menu_ok: bool = await _wait_for_scene(gs, "main_menu", "", 8.0)
	await _frames(3)
	_check(menu_ok and not bool(nm.call("is_online")) and _slot_file_text(sm, 1) == slot1_sentinel and _slot_file_text(sm, 2) == slot2_sentinel, "M5 saves: leaving the run returns to the main menu and leaves sentinel slots 1 / 2 intact")
	# Deterministic Core Data / meta values for the archive terminal checks (profile restored at the end).
	var prof_now: Dictionary = nm.get("profile") as Dictionary
	prof_now["core_data"] = 0
	prof_now["meta_upgrades"] = {"vitality": 0, "battery": 0, "stamina": 0}
	nm.emit_signal("profile_updated", nm.call("get_profile"))
	_check(bool(gs.call("host_fresh_lobby", 18934)), "M5 meta: lobby restarted for the Core Data archive checks")
	var hub2_ok: bool = await _wait_for_scene(gs, "hub", "hub_ui")
	await _frames(3)
	var ui2: Node = gs.get_node_or_null("SceneUI")
	var hudm: Node = gs.get_node_or_null("HUD")
	_check(hub2_ok and ui2 != null and hudm != null, "M5 meta: back in the Hub with HubUI and HUD")
	if ui2 == null or hudm == null:
		return
	gs.call("request_terminal", "meta_progression", gs.get("local_player"))
	await _frames(3)
	_check(_label_text(ui2, "MetaBalanceLabel") == "0" and _label_text(ui2, "MetaState_vitality") == "NEED 40 MORE CORE DATA" and _label_text(ui2, "MetaState_battery") == "NEED 40 MORE CORE DATA" and _label_text(ui2, "MetaState_stamina") == "NEED 40 MORE CORE DATA", "M5 meta: insufficient state reads NEED 40 MORE CORE DATA on every row at 0 Core Data ('%s')" % _label_text(ui2, "MetaState_vitality"))
	_check(_btn_text(ui2, "MetaBuy_vitality") == "BUY  ·  40" and not _sb_bg(_find(ui2, "MetaBuy_vitality") as Button, "normal").is_equal_approx(UIArt.AMBER_BG) and not _btn_disabled(ui2, "MetaBuy_vitality"), "M5 meta: unaffordable Buy stays clickable for feedback in the neutral steel style")
	# Award Core Data while the terminal is open (Airlock-style profile_updated): rows rebuild live.
	prof_now = nm.get("profile") as Dictionary
	prof_now["core_data"] = 40
	nm.emit_signal("profile_updated", nm.call("get_profile"))
	await _frames(3)
	var vit_btn1: Button = _find(ui2, "MetaBuy_vitality") as Button
	_check(_label_text(ui2, "MetaBalanceLabel") == "40" and _label_text(ui2, "MetaState_vitality") == "NEWLY AFFORDABLE  ·  READY TO BUY" and _label_text(ui2, "MetaState_battery") == "NEWLY AFFORDABLE  ·  READY TO BUY" and _label_text(ui2, "MetaState_stamina") == "NEWLY AFFORDABLE  ·  READY TO BUY", "M5 meta: profile_updated rebuilds the open archive live - all three 40-cost rows flip to 'NEWLY AFFORDABLE  ·  READY TO BUY'")
	_check(vit_btn1 != null and _sb_bg(vit_btn1, "normal").is_equal_approx(UIArt.AMBER_BG) and int(nm.call("get_core_data")) == 40 and _hud_no_resource_labels(hudm), "M5 core: profile_updated refreshes the archive (40 Core Data) and the affordable Buy uses the amber plate; the HUD has no resource row to refresh any more")
	var vit_state_lbl: Label = _find(ui2, "MetaState_vitality") as Label
	var vit_state_col: Color = vit_state_lbl.get_theme_color("font_color") if vit_state_lbl != null else Color.BLACK
	_check(vit_state_col.is_equal_approx(UIArt.MOSS), "M5 meta: newly affordable state is highlighted in moss green (#%s)" % vit_state_col.to_html(false))
	await _press(ui2, "MetaBuy_vitality")
	await _frames(3)
	var fb_v: String = _label_text(ui2, "MetaFeedbackLabel")
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("vitality", 0)) == 1 and int(nm.call("get_core_data")) == 0 and _label_text(ui2, "MetaBalanceLabel") == "0" and _btn_text(ui2, "MetaBuy_vitality") == "BUY  ·  80" and _label_text(ui2, "MetaState_vitality") == "NEED 80 MORE CORE DATA" and fb_v.contains("Vitality upgraded to level 1") and fb_v.contains("next spawn"), "M5 meta: buying Vitality deducts 40 -> 0, moves to next cost 80 / NEED 80 MORE and shows 'applies from your next spawn' feedback ('%s')" % fb_v)
	_check(int(nm.call("get_core_data")) == 0 and _hud_no_resource_labels(hudm) and _label_text(ui2, "MetaState_battery") == "NEED 40 MORE CORE DATA", "M5 core: Core Data drops to 0 after the purchase, sibling rows refresh affordability and the HUD stays free of resource read-outs")
	prof_now = nm.get("profile") as Dictionary
	prof_now["core_data"] = 45
	nm.emit_signal("profile_updated", nm.call("get_profile"))
	await _frames(3)
	_check(_label_text(ui2, "MetaState_battery") == "NEWLY AFFORDABLE  ·  READY TO BUY" and _label_text(ui2, "MetaState_stamina") == "NEWLY AFFORDABLE  ·  READY TO BUY" and _btn_text(ui2, "MetaBuy_stamina") == "BUY  ·  40", "M5 meta: a second award to 45 Core Data marks Battery + Stamina newly affordable")
	# A repeat profile refresh (no state change) clears the "NEWLY" highlight back to the steady enough state.
	nm.emit_signal("profile_updated", nm.call("get_profile"))
	await _frames(3)
	_check(_label_text(ui2, "MetaState_battery") == "ENOUGH CORE DATA  ·  READY TO BUY" and _label_text(ui2, "MetaState_stamina") == "ENOUGH CORE DATA  ·  READY TO BUY", "M5 meta: once acknowledged, rows settle to 'ENOUGH CORE DATA  ·  READY TO BUY' (steady enough state)")
	await _press(ui2, "MetaBuy_battery")
	await _frames(3)
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("battery", 0)) == 1 and int(nm.call("get_core_data")) == 5 and _label_text(ui2, "MetaState_stamina") == "NEED 35 MORE CORE DATA" and _hud_no_resource_labels(hudm), "M5 meta: Battery level 1 bought for 40 (5 Core Data left); Stamina now shows NEED 35 MORE CORE DATA and the HUD has no resource plate")
	await _push_escape()
	await _frames(2)
	# Meta bonuses apply on the next spawn: new lobby -> new local player has the upgraded caps.
	gs.call("host_return_to_menu")
	var m2: bool = await _wait_for_scene(gs, "main_menu", "", 8.0)
	await _frames(2)
	_check(m2 and bool(gs.call("host_fresh_lobby", 18934)), "M5 meta: lobby restarted to verify next-spawn bonuses")
	var hub3_ok: bool = await _wait_for_scene(gs, "hub", "hub_ui")
	await _frames(3)
	var hud3: Node = gs.get_node_or_null("HUD")
	var lp3: Node = gs.get("local_player") as Node
	var max_hp3: float = float(lp3.call("get_max_health")) if lp3 != null and lp3.has_method("get_max_health") else -1.0
	var max_bat3: float = float(lp3.call("get_max_battery")) if lp3 != null and lp3.has_method("get_max_battery") else -1.0
	var lp3_maxbat_var: float = float(lp3.get("max_battery")) if lp3 != null else -1.0
	var lp3_bat_var: float = float(lp3.get("flashlight_battery")) if lp3 != null else -1.0
	_check(hub3_ok and lp3 != null and lp3.has_method("get_battery_ratio") and absf(max_hp3 - 110.0) < 0.01 and absf(max_bat3 - 115.0) < 0.01 and absf(lp3_maxbat_var - 115.0) < 0.01 and absf(lp3_bat_var - 115.0) < 0.01, "M5 meta: next spawn carries the perks - max health %.1f (Vitality 1), max battery %.1f (Battery 1) with a full 115 charge (player vars %.1f / %.1f)" % [max_hp3, max_bat3, lp3_maxbat_var, lp3_bat_var])
	var spawn_bat_ratio: float = float(lp3.call("get_battery_ratio")) if lp3 != null and lp3.has_method("get_battery_ratio") else -1.0
	_check(hud3 != null and _hud_no_vitals_plate(hud3) and absf(spawn_bat_ratio - 1.0) < 0.01, "M5 battery: spawns with a full 115 / 115 upgraded capacity (get_battery_ratio() stays 1.0 on the player for gameplay lamp dimming) and the HUD shows no battery bar / vitals plate any more")

	# =====================================================================
	# Phase E: multi-survivor save summary + Load roundtrip (host_load_saved_run)
	# =====================================================================
	var s3_mp: Dictionary = {
		"version": 1, "seed": 888002, "floor_depth": 4, "active_slot": 3,
		"research": 130, "scrap": 21, "upgrades": {"flashlight_overcharge": 1, "suit_plating": 1},
		"core_awarded_floor": 4, "saved_at": "2026-12-26T12:00:00",
		"players": {
			"probe_a": {"peer_id": 1, "name": "Probe A", "inventory": [{"id": "walkie_talkie", "count": 1}, {"id": "stun_baton", "count": 1}, null, null], "health": 90.0, "battery": 80.0, "walkie_on": true, "walkie_charge": 76.0},
			"probe_b": {"peer_id": 2, "name": "Probe B", "inventory": [{"id": "battery_pack", "count": 1}, null, null, null], "health": 70.0, "battery": 100.0, "walkie_on": false, "walkie_charge": 100.0},
		},
	}
	_check(bool(sm.call("save_run", 3, s3_mp)), "M5 load: wrote a 2-survivor slot 3 save (floor 4, seed 888002, upgrades + economy)")
	var ui3: Node = gs.get_node_or_null("SceneUI")
	gs.call("request_terminal", "descent_elevator", gs.get("local_player"))
	await _frames(3)
	if ui3 == null:
		ui3 = gs.get_node_or_null("SceneUI")
	_check(ui3 != null, "M5 load: Descent Elevator modal reopened in the Hub")
	if ui3 == null:
		return
	await _press(ui3, "SlotButton3")
	await _frames(2)
	var d3: String = _collect_labels(_find(ui3, "ElevatorDetailBox"))
	_check(_btn_text(ui3, "SlotButton3") == "SLOT 3  ·  FLOOR 4 SAVE" and _btn_text(ui3, "LoadSavedButton") == "LOAD SAVED RUN  ·  SLOT 3" and not _btn_disabled(ui3, "LoadSavedButton") and int(gs.get("active_slot")) == 3, "M5 load: slot 3 (multi-survivor save) shows FLOOR 4 SAVE and enables Load with active_slot 3")
	_check(d3.contains("SAVED RUN — FLOOR 4") and d3.contains("888002") and d3.contains("SURVIVORS") and d3.contains("2") and d3.contains("130") and d3.contains("21") and d3.contains("2026-12-26 12:00 UTC"), "M5 load: Descent modal summary lists floor 4 / seed 888002 / 2 survivors / Research 130 / Scrap 21 / saved-at")
	await _press(ui3, "LoadSavedButton")
	var in_air_load: bool = await _wait_for_scene(gs, "airlock", "airlock_ui", 8.0)
	await _frames(3)
	var aui3: Node = gs.get_node_or_null("SceneUI")
	var hud4: Node = gs.get_node_or_null("HUD")
	_check(in_air_load and str(gs.get("phase")) == "airlock" and int(gs.get("floor_depth")) == 4 and int(gs.get("run_seed")) == 888002 and int(gs.get("active_slot")) == 3, "M5 load: Load Saved Run triggers host_load_saved_run(3) -> floor 4 / seed 888002 in the Airlock with active_slot 3")
	_check(int(gs.get("research_total")) == 130 and int(gs.get("scrap_total")) == 21 and int((gs.get("run_upgrades") as Dictionary).get("flashlight_overcharge", 0)) == 1 and int((gs.get("run_upgrades") as Dictionary).get("suit_plating", 0)) == 1, "M5 load: restored economy and upgrades match the slot summary (130 Research / 21 Scrap / overcharge 1 / plating 1)")
	_check(aui3 != null and hud4 != null and _hud_no_resource_labels(hud4) and int(gs.get("research_total")) == 130 and int(gs.get("scrap_total")) == 21 and _block_count(gs) == 0, "M5 load: restored economy (Research 130 / Scrap 21) lives on GameSession, the HUD carries no resource plate and the modal released its UI block")
	if aui3 != null:
		gs.call("request_terminal", "vending", gs.get("local_player"))
		await _frames(3)
		var oc_card_load: String = _collect_labels(_find(aui3, "OfferCard_flashlight_overcharge"))
		_check(_label_text(aui3, "VendingResearchLabel") == "130" and _label_text(aui3, "VendingScrapLabel") == "21" and _btn_text(aui3, "Buy_flashlight_overcharge") == "BUY  ·  90" and oc_card_load.contains("LEVEL 1 / 2") and _btn_text(aui3, "Buy_suit_plating") == "BUY  ·  85", "M5 load: loaded vending shows level 1 upgrades at their next prices (overcharge 90, plating 85) and the restored balances")
		await _push_escape()
		await _frames(2)
	# Loaded run keeps archiving into the same slot: file updated ~0.8 s after the Airlock appears.
	var load_arch: bool = await _poll_until(_autosave_state_is.bind(hud4, "archived"), 4.0, 0.05)
	var as_load: Dictionary = {} if hud4 == null else (hud4.call("get_autosave_status") as Dictionary)
	_check(load_arch and str(as_load.get("text", "")).begins_with("AUTOSAVE // SLOT 3 ARCHIVED"), "M5 autosave: loaded run's Airlock autosave flips the HUD indicator to '%s'" % str(as_load.get("text", "")))

	# =====================================================================
	# Cleanup: menu, slots, profile
	# =====================================================================
	if bool(nm.call("is_online")):
		gs.call("host_return_to_menu")
		await _wait_for_scene(gs, "main_menu", "", 8.0)
		await _frames(2)
	for s_v in slot_snap:
		var sd: Dictionary = s_v as Dictionary
		var sp2: String = str(sd.get("path", ""))
		if bool(sd.get("had", false)):
			_write_raw(sp2, str(sd.get("text", "")))
		elif FileAccess.file_exists(sp2):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(sp2))
	if prof_had:
		var pf: FileAccess = FileAccess.open(prof_path, FileAccess.WRITE)
		if pf != null:
			pf.store_string(prof_backup)
			pf.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prof_path))
	if not prof_mem.is_empty():
		nm.set("profile", prof_mem.duplicate(true))
	await _frames(2)
	_check(str(gs.get("phase")) == "menu" and not bool(nm.call("is_online")) and int(nm.call("get_core_data")) == int(prof_mem.get("core_data", -1)), "M5 cleanup: offline on the menu with Core Data restored (%d)" % int(nm.call("get_core_data")))
	var mu_after: Dictionary = nm.call("get_meta_upgrades") as Dictionary
	var mu_orig: Dictionary = prof_mem.get("meta_upgrades", {}) as Dictionary if typeof(prof_mem.get("meta_upgrades", {})) == TYPE_DICTIONARY else {}
	var mu_ok: bool = true
	for mk in ["vitality", "battery", "stamina"]:
		if int(mu_after.get(mk, 0)) != int(mu_orig.get(mk, 0)):
			mu_ok = false
	_check(mu_ok and _slot_file_text(sm, 1) == str((slot_snap[0] as Dictionary).get("text", "")) and _slot_file_text(sm, 2) == str((slot_snap[1] as Dictionary).get("text", "")) and _slot_file_text(sm, 3) == str((slot_snap[2] as Dictionary).get("text", "")), "M5 cleanup: meta upgrades and all three save slots restored to their original values")


# ===========================================================================
# M6.5: motion / micro-feedback polish probe (deterministic, headless-safe, no Tweens)
# ===========================================================================

func _probe_motion_polish() -> void:
	print("[test_ui_save] M6.5 motion polish probe (modal CRT settle, hotbar pulses, chip flashes, cursor blink, pause reset)")
	var gs: Node = _autoload_node("GameSession")
	if gs == null:
		_check(false, "M6.5 motion: GameSession autoload required")
		return
	var saved_lp: Node = gs.get("local_player") as Node
	_check(_block_count(gs) == 0, "M6.5 motion: probe starts with 0 UI blocks")

	# --- 0) Placeholder / stale-copy audit (source checks over the owned UI scripts) ---
	var ui_files: Array[String] = ["hud.gd", "hub_ui.gd", "airlock_ui.gd", "main_menu.gd", "pause_menu.gd", "host_settings_ui.gd", "field_manual.gd", "bestiary.gd", "intro_cutscene.gd", "ui_art.gd"]
	var ui_all: String = ""
	for fn in ui_files:
		ui_all += FileAccess.get_file_as_string("res://scripts/ui/" + fn)
	var hud_src: String = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	var hub_src: String = FileAccess.get_file_as_string("res://scripts/ui/hub_ui.gd")
	var pause_src: String = FileAccess.get_file_as_string("res://scripts/ui/pause_menu.gd")
	var menu_src: String = FileAccess.get_file_as_string("res://scripts/ui/main_menu.gd")
	var copy_audit_ok: bool = not ui_all.contains("repaint your suit") and not ui_all.contains("[\"F\", \"Flashlight\"]") and not ui_all.contains("\"flashlight\": \"power\"") and not ui_all.contains("F lamp") and hub_src.contains("repaint your chassis") and not hud_src.contains("ControlsHint") and not hud_src.contains("Shift sprint") and hud_src.contains("[\"F\", \"Toggle chest lamp\"]") and pause_src.contains("[\"F\", \"Toggle chest lamp\"]") and menu_src.contains("[\"F\", \"Toggle chest lamp\"]")
	_check(copy_audit_ok, "M6.5 copy audit: no stale handheld-flashlight item icon/copy or 'repaint your suit' text; chest-lamp control copy stays consistent (Toggle chest lamp) and the HUD controls hint stays removed")
	var ui_low: String = ui_all.to_lower()
	_check(not ui_low.contains("coming soon") and not ui_low.contains("lorem ipsum") and not ui_low.contains("placeholder visual") and not ui_low.contains("todo:") and not ui_low.contains("fixme"), "M6.5 placeholder audit: owned UI scripts contain no TODO/FIXME markers, lorem ipsum or 'coming soon' filler copy")

	# --- 1) Shared pure helpers (UIArt) ---
	var blink_seq: Array = [UIArt.cursor_blink_on(0.0), UIArt.cursor_blink_on(0.2), UIArt.cursor_blink_on(0.549), UIArt.cursor_blink_on(0.551), UIArt.cursor_blink_on(0.899), UIArt.cursor_blink_on(0.9), UIArt.cursor_blink_on(1.45), UIArt.cursor_blink_on(1.46)]
	_check(blink_seq == [true, true, true, false, false, true, true, false], "M6.5 cursor: UIArt.cursor_blink_on() is steady/deterministic - on for 0..0.55 s, off 0.55..0.9 s, repeating every 0.9 s (%s)" % str(blink_seq))
	var o0: Dictionary = UIArt.modal_fx_sample(0.0, UIArt.MODAL_FX_DURATION, false)
	var o_mid: Dictionary = UIArt.modal_fx_sample(UIArt.MODAL_FX_DURATION * 0.5, UIArt.MODAL_FX_DURATION, false)
	var o_end: Dictionary = UIArt.modal_fx_sample(UIArt.MODAL_FX_DURATION, UIArt.MODAL_FX_DURATION, false)
	var c0: Dictionary = UIArt.modal_fx_sample(0.0, UIArt.MODAL_FX_DURATION, true)
	var c_end: Dictionary = UIArt.modal_fx_sample(UIArt.MODAL_FX_DURATION, UIArt.MODAL_FX_DURATION, true)
	var fx_dur_ok: bool = UIArt.MODAL_FX_DURATION >= 0.12 and UIArt.MODAL_FX_DURATION <= 0.18
	var open_curve_ok: bool = float(o0.get("scale_y", 1.0)) < 0.95 and float(o0.get("alpha", 1.0)) < 0.5 and float(o0.get("brightness", 1.0)) < 0.8 and float(o_mid.get("scale_y", 0.0)) > float(o0.get("scale_y", 0.0)) and float(o_mid.get("scale_y", 0.0)) < 1.0 and float(o_mid.get("brightness", 0.0)) >= 1.0 and absf(float(o_end.get("scale_y", 0.0)) - 1.0) < 0.0001 and absf(float(o_end.get("alpha", 0.0)) - 1.0) < 0.0001 and bool(o_end.get("finished", false))
	var close_curve_ok: bool = float(c0.get("scale_y", 0.0)) >= 0.999 and float(c0.get("alpha", 0.0)) >= 0.999 and float(c_end.get("scale_y", 1.0)) < 0.92 and bool(c_end.get("finished", false))
	_check(fx_dur_ok and open_curve_ok and close_curve_ok, "M6.5 modal fx: open eases scale_y %.2f -> %.2f -> 1.00 with a brief CRT tint/flare, close collapses 1.00 -> %.2f; duration %.2f s (within 0.12-0.18 s)" % [float(o0.get("scale_y", 0.0)), float(o_mid.get("scale_y", 0.0)), float(c_end.get("scale_y", 0.0)), UIArt.MODAL_FX_DURATION])
	var dummy := Control.new()
	dummy.size = Vector2(400, 200)
	var running0: bool = UIArt.apply_modal_fx(dummy, 0.05, UIArt.MODAL_FX_DURATION, false)
	var mid_changed: bool = running0 and dummy.scale.y < 1.0 and dummy.scale.y > float(o0.get("scale_y", 0.0)) and dummy.modulate != Color.WHITE
	var running_end: bool = UIArt.apply_modal_fx(dummy, UIArt.MODAL_FX_DURATION + 0.01, UIArt.MODAL_FX_DURATION, false)
	_check(mid_changed and not running_end and dummy.scale == Vector2.ONE and dummy.modulate == Color.WHITE, "M6.5 modal fx: apply_modal_fx() animates frame scale/modulate then resets exactly to (1,1) / white (no drift)")
	UIArt.reset_modal_fx(dummy)
	UIArt.reset_modal_fx(null)
	dummy.free()
	# Click-through helper: blocks a whole subtree then restores every original mouse_filter exactly.
	var blk_root := Control.new()
	blk_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var blk_child := Button.new()
	blk_child.mouse_filter = Control.MOUSE_FILTER_STOP
	var blk_ignore := Label.new()
	blk_ignore.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blk_root.add_child(blk_child)
	blk_root.add_child(blk_ignore)
	UIArt.set_subtree_mouse_blocked(blk_root, true)
	var blk_on: bool = blk_root.mouse_filter == Control.MOUSE_FILTER_IGNORE and blk_child.mouse_filter == Control.MOUSE_FILTER_IGNORE and blk_ignore.mouse_filter == Control.MOUSE_FILTER_IGNORE
	UIArt.set_subtree_mouse_blocked(blk_root, false)
	var blk_off: bool = blk_root.mouse_filter == Control.MOUSE_FILTER_STOP and blk_child.mouse_filter == Control.MOUSE_FILTER_STOP and blk_ignore.mouse_filter == Control.MOUSE_FILTER_IGNORE and not blk_root.has_meta("m65_mf") and not blk_child.has_meta("m65_mf")
	UIArt.set_subtree_mouse_blocked(null, true)
	_check(blk_on and blk_off, "M6.5 click-through: UIArt.set_subtree_mouse_blocked() ignores a whole control subtree then restores each original mouse_filter (STOP/IGNORE) with no leftover metadata")
	blk_root.free()

	# --- 2) HubUI modal open/close settle ---
	var hub_script: Script = load("res://scripts/ui/hub_ui.gd") as Script
	var hub: CanvasLayer = hub_script.new() as CanvasLayer if hub_script != null else null
	if hub == null:
		_check(false, "M6.5 hub modal: hub_ui.gd instantiable")
	else:
		hub.name = "M65HubUI"
		root.add_child(hub)
		await _frames(2)
		var h_idle: Dictionary = hub.call("get_motion_state") as Dictionary
		_check(str(h_idle.get("fx", "")) == "idle" and not bool(h_idle.get("processing", true)), "M6.5 hub modal: starts idle with the transition processor off")
		var opened_h: bool = bool(hub.call("open_terminal", "locker"))
		var st_o: Dictionary = hub.call("get_motion_state") as Dictionary
		var frame_h: Control = hub.call("get_modal_frame") as Control
		var open_sync_ok: bool = opened_h and bool(hub.call("is_modal_open")) and _block_count(gs) == 1 and str(st_o.get("fx", "")) == "opening" and bool(st_o.get("processing", false)) and bool(st_o.get("frame_visible", false)) and frame_h != null and frame_h.visible and frame_h.scale.y < 1.0 and frame_h.modulate != Color.WHITE
		_check(open_sync_ok, "M6.5 hub modal: open is synchronous + visible immediately (open=true, 1 UI block) while the frame starts the CRT power settle (scale_y=%.2f alpha=%.2f)" % [frame_h.scale.y if frame_h != null else -1.0, frame_h.modulate.a if frame_h != null else -1.0])
		hub.set_process(false)
		hub.call("_step_modal_fx", UIArt.MODAL_FX_DURATION * 0.5)
		var st_m: Dictionary = hub.call("get_motion_state") as Dictionary
		var mid_scale_h: float = (st_m.get("frame_scale", Vector2.ZERO) as Vector2).y
		hub.call("_step_modal_fx", UIArt.MODAL_FX_DURATION)
		var st_done: Dictionary = hub.call("get_motion_state") as Dictionary
		var frame_h2: Control = hub.call("get_modal_frame") as Control
		_check(mid_scale_h > float(o0.get("scale_y", 0.0)) and mid_scale_h < 1.0 and str(st_done.get("fx", "")) == "idle" and not bool(st_done.get("processing", true)) and frame_h2 != null and frame_h2.scale == Vector2.ONE and frame_h2.modulate == Color.WHITE and bool(hub.call("is_modal_open")) and _block_count(gs) == 1, "M6.5 hub modal: settle reaches idle at %.2f s, resets the frame to (1,1)/white and stops processing (no tween/leak)" % UIArt.MODAL_FX_DURATION)
		hub.call("close_modal")
		var st_c0: Dictionary = hub.call("get_motion_state") as Dictionary
		_check(not bool(hub.call("is_modal_open")) and _block_count(gs) == 0 and str(st_c0.get("fx", "")) == "closing" and bool(st_c0.get("frame_visible", false)) and bool(st_c0.get("layer_visible", false)) and bool(st_c0.get("root_visible", false)), "M6.5 hub modal: close_modal() flips is_modal_open=false and pops the block synchronously while the CRT power-off starts (frame still visible)")
		var hub_close_btn: Button = _find(hub, "ModalCloseButton") as Button
		var hub_layer: Control = hub.get("_modal_layer") as Control
		var hub_frame_c: Control = hub.call("get_modal_frame") as Control
		_check(hub_close_btn != null and hub_layer != null and hub_layer.mouse_filter == Control.MOUSE_FILTER_IGNORE and hub_frame_c != null and hub_frame_c.mouse_filter == Control.MOUSE_FILTER_IGNORE and hub_close_btn.mouse_filter == Control.MOUSE_FILTER_IGNORE, "M6.5 hub modal: the fading power-off frame is click-through immediately (layer/frame/buttons ignore the mouse) so closing never blocks input or re-fires buttons")
		hub.set_process(false)
		hub.call("_step_modal_fx", UIArt.MODAL_FX_DURATION * 0.5)
		var st_cm: Dictionary = hub.call("get_motion_state") as Dictionary
		var c_scale_h: float = (st_cm.get("frame_scale", Vector2.ONE) as Vector2).y
		hub.call("_step_modal_fx", UIArt.MODAL_FX_DURATION)
		var st_cd: Dictionary = hub.call("get_motion_state") as Dictionary
		var close_done_ok: bool = c_scale_h < 1.0 and c_scale_h > 0.9 and str(st_cd.get("fx", "")) == "idle" and not bool(st_cd.get("processing", true)) and not bool(st_cd.get("layer_visible", true)) and not bool(st_cd.get("root_visible", true)) and int(st_cd.get("content_children", -1)) == 0 and (st_cd.get("frame_scale", Vector2.ZERO) as Vector2) == Vector2.ONE and (st_cd.get("frame_modulate", Color.BLACK) as Color) == Color.WHITE
		_check(close_done_ok, "M6.5 hub modal: power-off collapses (scale_y=%.2f mid) then hides the layer, clears content and resets transform/tint (children=0)" % c_scale_h)
		# Re-open during an in-flight close: cancels cleanly, no stale content/transform.
		hub.call("open_terminal", "meta_progression")
		hub.set_process(false)
		hub.call("close_modal")
		var reopened: bool = bool(hub.call("open_terminal", "locker"))
		var st_re: Dictionary = hub.call("get_motion_state") as Dictionary
		var frame_h3: Control = hub.call("get_modal_frame") as Control
		_check(reopened and bool(hub.call("is_modal_open")) and str(st_re.get("fx", "")) == "opening" and bool(st_re.get("layer_visible", false)) and _block_count(gs) == 1 and _find(hub, "LockerApplyButton") != null and frame_h3 != null and frame_h3.modulate.a < 1.0, "M6.5 hub modal: opening another terminal during a close fade cancels the fade, rebuilds content and keeps exactly 1 UI block")
		_check(frame_h3 != null and frame_h3.mouse_filter == Control.MOUSE_FILTER_STOP and hub_layer != null and hub_layer.mouse_filter == Control.MOUSE_FILTER_STOP and (_find(hub, "ModalCloseButton") as Button) != null and (_find(hub, "ModalCloseButton") as Button).mouse_filter == Control.MOUSE_FILTER_STOP, "M6.5 hub modal: reopening restores input blocking (layer + frame + close button STOP) after the cancelled close fade")
		hub.set_process(false)
		hub.call("_step_modal_fx", 0.5)
		hub.call("close_modal")
		hub.set_process(false)
		hub.call("_step_modal_fx", 0.5)
		root.remove_child(hub)
		hub.free()
		await _frames(1)
		_check(_block_count(gs) == 0, "M6.5 hub modal: standalone probes leave 0 UI blocks")

	# --- 3) AirlockUI modal open/close settle ---
	var aui_script: Script = load("res://scripts/ui/airlock_ui.gd") as Script
	var a_ui: CanvasLayer = aui_script.new() as CanvasLayer if aui_script != null else null
	if a_ui == null:
		_check(false, "M6.5 airlock modal: airlock_ui.gd instantiable")
	else:
		a_ui.name = "M65AirlockUI"
		root.add_child(a_ui)
		await _frames(2)
		var a_opened: bool = bool(a_ui.call("open_terminal", "vending"))
		var a_st0: Dictionary = a_ui.call("get_motion_state") as Dictionary
		var a_frame: Control = a_ui.call("get_modal_frame") as Control
		_check(a_opened and bool(a_ui.call("is_modal_open")) and str(a_st0.get("fx", "")) == "opening" and a_frame != null and a_frame.scale.y < 1.0 and _block_count(gs) == 1, "M6.5 airlock modal: vending opens synchronously with the CRT power settle (1 UI block, scale_y=%.2f)" % (a_frame.scale.y if a_frame != null else -1.0))
		a_ui.set_process(false)
		a_ui.call("_step_modal_fx", 0.5)
		var a_st1: Dictionary = a_ui.call("get_motion_state") as Dictionary
		_check(str(a_st1.get("fx", "")) == "idle" and not bool(a_st1.get("processing", true)) and (a_st1.get("frame_scale", Vector2.ZERO) as Vector2) == Vector2.ONE and (a_st1.get("frame_modulate", Color.BLACK) as Color) == Color.WHITE and bool(a_ui.call("is_modal_open")), "M6.5 airlock modal: open settle completes cleanly and stays open/testable")
		a_ui.call("close_modal")
		var a_c0: Dictionary = a_ui.call("get_motion_state") as Dictionary
		var a_btn: Button = _find(a_ui, "Buy_med_gel") as Button
		var a_layer: Control = a_ui.get("_modal_layer") as Control
		var a_frame_c: Control = a_ui.call("get_modal_frame") as Control
		_check(a_layer != null and a_layer.mouse_filter == Control.MOUSE_FILTER_IGNORE and a_frame_c != null and a_frame_c.mouse_filter == Control.MOUSE_FILTER_IGNORE and a_btn != null and a_btn.mouse_filter == Control.MOUSE_FILTER_IGNORE, "M6.5 airlock modal: the fading power-off vending frame is click-through immediately (buttons disabled for clicks while fading)")
		a_ui.set_process(false)
		a_ui.call("_step_modal_fx", 0.5)
		var a_c1: Dictionary = a_ui.call("get_motion_state") as Dictionary
		var a_close_ok: bool = not bool(a_ui.call("is_modal_open")) and _block_count(gs) == 0 and str(a_c0.get("fx", "")) == "closing" and bool(a_c0.get("frame_visible", false)) and str(a_c1.get("fx", "")) == "idle" and not bool(a_c1.get("layer_visible", true)) and not bool(a_c1.get("root_visible", true)) and int(a_c1.get("content_children", -1)) == 0 and not bool(a_c1.get("processing", true)) and (a_c1.get("frame_scale", Vector2.ZERO) as Vector2) == Vector2.ONE and (a_c1.get("frame_modulate", Color.BLACK) as Color) == Color.WHITE
		_check(a_close_ok, "M6.5 airlock modal: close pops the block synchronously, plays the power-off settle, hides the layer, clears content and resets (no drift)")
		root.remove_child(a_ui)
		a_ui.free()
		await _frames(1)
		_check(_block_count(gs) == 0, "M6.5 airlock modal: standalone probe leaves 0 UI blocks")

	# --- 4) PauseMenu open/close settle ---
	var pm_script: Script = load("res://scripts/ui/pause_menu.gd") as Script
	var pm: CanvasLayer = pm_script.new() as CanvasLayer if pm_script != null else null
	if pm == null:
		_check(false, "M6.5 pause: pause_menu.gd instantiable")
	else:
		pm.name = "M65PauseMenu"
		root.add_child(pm)
		await _frames(2)
		pm.call("open_menu")
		var p_o: Dictionary = pm.call("get_motion_state") as Dictionary
		var p_frame: Control = _find(pm, "PauseFrame") as Control
		_check(bool(pm.call("is_open")) and _block_count(gs) == 1 and str(p_o.get("fx", "")) == "opening" and bool(p_o.get("root_visible", false)) and p_frame != null and p_frame.scale.y < 1.0 and p_frame.modulate != Color.WHITE, "M6.5 pause: open_menu() shows the root + takes 1 UI block synchronously and starts the CRT settle (scale_y=%.2f)" % (p_frame.scale.y if p_frame != null else -1.0))
		pm.set_process(false)
		pm.call("_step_panel_fx", 0.5)
		var p_d: Dictionary = pm.call("get_motion_state") as Dictionary
		_check(str(p_d.get("fx", "")) == "idle" and not bool(p_d.get("processing", true)) and (p_d.get("frame_scale", Vector2.ZERO) as Vector2) == Vector2.ONE and (p_d.get("frame_modulate", Color.BLACK) as Color) == Color.WHITE, "M6.5 pause: settle reaches idle and resets the frame exactly")
		pm.call("close_menu")
		var p_c0: Dictionary = pm.call("get_motion_state") as Dictionary
		_check(not bool(pm.call("is_open")) and _block_count(gs) == 0 and str(p_c0.get("fx", "")) == "closing" and bool(p_c0.get("root_visible", false)), "M6.5 pause: close_menu() releases the UI block immediately while the panel fades out")
		var p_resume: Button = _find(pm, "ResumeButton") as Button
		var p_root_c: Control = pm.get_node_or_null("PauseRoot") as Control
		var p_frame_c: Control = _find(pm, "PauseFrame") as Control
		_check(p_root_c != null and p_root_c.mouse_filter == Control.MOUSE_FILTER_IGNORE and p_frame_c != null and p_frame_c.mouse_filter == Control.MOUSE_FILTER_IGNORE and p_resume != null and p_resume.mouse_filter == Control.MOUSE_FILTER_IGNORE, "M6.5 pause: the fading pause panel is click-through immediately (root/frame/Resume ignore the mouse) so resuming never eats the next click")
		pm.set_process(false)
		pm.call("_step_panel_fx", 0.5)
		var p_c1: Dictionary = pm.call("get_motion_state") as Dictionary
		_check(str(p_c1.get("fx", "")) == "idle" and not bool(p_c1.get("processing", true)) and not bool(p_c1.get("root_visible", true)) and (p_c1.get("frame_scale", Vector2.ZERO) as Vector2) == Vector2.ONE and (p_c1.get("frame_modulate", Color.BLACK) as Color) == Color.WHITE, "M6.5 pause: power-off finishes with root hidden, frame reset and processing stopped")
		pm.call("open_menu")
		pm.set_process(false)
		pm.call("close_menu")
		pm.call("open_menu")
		var p_r: Dictionary = pm.call("get_motion_state") as Dictionary
		_check(bool(pm.call("is_open")) and _block_count(gs) == 1 and str(p_r.get("fx", "")) == "opening" and bool(p_r.get("root_visible", false)), "M6.5 pause: reopening during the close fade cancels it and restores 1 UI block")
		_check(p_root_c != null and p_root_c.mouse_filter == Control.MOUSE_FILTER_STOP and p_frame_c != null and p_frame_c.mouse_filter == Control.MOUSE_FILTER_STOP and p_resume != null and p_resume.mouse_filter == Control.MOUSE_FILTER_STOP and not p_resume.disabled, "M6.5 pause: reopening restores interactive mouse filters on the root, frame and Resume button")
		pm.set_process(false)
		pm.call("_step_panel_fx", 0.5)
		pm.call("close_menu")
		pm.set_process(false)
		pm.call("_step_panel_fx", 0.5)
		root.remove_child(pm)
		pm.free()
		await _frames(1)
		_check(_block_count(gs) == 0, "M6.5 pause: standalone probe leaves 0 UI blocks")

	# --- 5) HostSettingsUI open settle (close hides synchronously) ---
	var hs_script: Script = load("res://scripts/ui/host_settings_ui.gd") as Script
	var hs: Control = hs_script.new() as Control if hs_script != null else null
	if hs == null:
		_check(false, "M6.5 host settings: host_settings_ui.gd instantiable")
	else:
		hs.name = "M65HostSettings"
		root.add_child(hs)
		await _frames(2)
		hs.call("open_panel")
		var h_o: Dictionary = hs.call("get_motion_state") as Dictionary
		var hs_frame: Control = _find(hs, "SettingsFrame") as Control
		_check(bool(hs.call("is_open")) and hs.visible and _block_count(gs) == 1 and str(h_o.get("fx", "")) == "opening" and hs_frame != null and hs_frame.scale.y < 1.0 and hs_frame.modulate != Color.WHITE, "M6.5 host settings: open_panel() is visible + takes 1 UI block immediately and settles in (scale_y=%.2f)" % (hs_frame.scale.y if hs_frame != null else -1.0))
		hs.set_process(false)
		hs.call("_step_panel_fx", 0.5)
		var h_d: Dictionary = hs.call("get_motion_state") as Dictionary
		_check(str(h_d.get("fx", "")) == "idle" and not bool(h_d.get("processing", true)) and (h_d.get("frame_scale", Vector2.ZERO) as Vector2) == Vector2.ONE and (h_d.get("frame_modulate", Color.BLACK) as Color) == Color.WHITE, "M6.5 host settings: settle resets the frame to (1,1)/white and stops processing")
		# Close mid-settle: hidden immediately, transform reset, block popped, no drift.
		hs.call("open_panel")
		hs.set_process(false)
		hs.call("close_panel")
		var h_c: Dictionary = hs.call("get_motion_state") as Dictionary
		_check(not bool(hs.call("is_open")) and not hs.visible and _block_count(gs) == 0 and str(h_c.get("fx", "")) == "idle" and not bool(h_c.get("processing", true)) and (h_c.get("frame_scale", Vector2.ZERO) as Vector2) == Vector2.ONE and (h_c.get("frame_modulate", Color.BLACK) as Color) == Color.WHITE, "M6.5 host settings: close_panel() hides immediately (compatible with has_host_settings_open) and resets any in-flight settle")
		root.remove_child(hs)
		hs.free()
		await _frames(1)
		_check(_block_count(gs) == 0, "M6.5 host settings: standalone probe leaves 0 UI blocks")

	# --- 6) Intro cutscene cursor uses the shared blink helper ---
	var ic_script: Script = load("res://scripts/ui/intro_cutscene.gd") as Script
	var ic: CanvasLayer = ic_script.new() as CanvasLayer if ic_script != null else null
	if ic == null:
		_check(false, "M6.5 cursor: intro_cutscene.gd instantiable")
	else:
		ic.name = "M65IntroCursorProbe"
		root.add_child(ic)
		await _frames(2)
		ic.set_process(false)
		ic.set("_cursor_clock", 0.0)
		var ic0: bool = absf(float(ic.call("get_cursor_clock"))) < 0.0001 and bool(ic.call("is_cursor_blink_on"))
		ic.call("_process", 0.6)
		var ic1: bool = not bool(ic.call("is_cursor_blink_on"))
		ic.call("_process", 0.35)
		var ic2: bool = bool(ic.call("is_cursor_blink_on")) and absf(float(ic.call("get_cursor_clock")) - 0.95) < 0.001
		_check(ic0 and ic1 and ic2, "M6.5 cursor: intro cutscene cursor uses the shared blink helper (on at 0.0 s, off at 0.6 s, on again after the 0.9 s period at 0.95 s)")
		root.remove_child(ic)
		ic.free()
		await _frames(1)

	# --- 7) HUD micro-feedback (standalone HUD + fake player doubles) ---
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var thud: CanvasLayer = hud_script.new() as CanvasLayer if hud_script != null else null
	if thud == null:
		_check(false, "M6.5 HUD motion: hud.gd instantiable")
	else:
		thud.name = "M65MotionHUD"
		root.add_child(thud)
		await _frames(2)
		var fp := _FakePlayer.new()
		fp.name = "M65MotionPlayer"
		var inv := _FakeInventory.new()
		inv.slots = [{"id": "walkie_talkie", "count": 1}, null, null, null]
		fp.inventory = inv
		fp.walkie_on = false
		fp.walkie_charge = 100.0
		root.add_child(fp)
		gs.set("local_player", fp)
		thud.set_process(false)
		thud.call("_poll_state")
		var m0: Dictionary = thud.call("get_motion_state") as Dictionary
		_check(bool(m0.get("hotbar_primed", false)) and (m0.get("slot_pulse", []) as Array) == [0.0, 0.0, 0.0, 0.0] and float(m0.get("radio_flash", 9.0)) == 0.0 and not m0.has("battery_flash") and not m0.has("battery_modulate") and absf(float((thud.call("get_stamina_visibility") as Dictionary).get("alpha", 1.0))) < 0.0001, "M6.5 HUD motion: first bind/poll primes the trackers without pulsing or flashing (no spawn flicker; battery-flash keys removed, stamina bar stays hidden)")
		# Select/equip slot 2 (empty) -> pulse on slot 2 only.
		fp.selected_slot = 1
		thud.call("_update_hotbar", fp)
		var ms1: Dictionary = thud.call("get_motion_state") as Dictionary
		var p1: Array = ms1.get("slot_pulse", []) as Array
		_check(float(p1[0]) == 0.0 and float(p1[1]) == UIArt.SLOT_PULSE_DURATION and float(p1[2]) == 0.0 and float(p1[3]) == 0.0, "M6.5 HUD motion: selecting/equipping slot 2 starts a %.2f s pulse on that slot only (%s)" % [UIArt.SLOT_PULSE_DURATION, str(p1)])
		thud.call("_update_motion_fx", 0.11)
		var ms2: Dictionary = thud.call("get_motion_state") as Dictionary
		var sc2: Array = ms2.get("slot_scales", []) as Array
		var md2: Array = ms2.get("slot_modulates", []) as Array
		var s2: Vector2 = sc2[1] as Vector2
		var c2: Color = md2[1] as Color
		_check(s2.x > 1.0 and s2.y > 1.0 and s2.x <= 1.05 and c2.r > 1.0 and c2.g > 1.0 and c2.b > 1.0 and (sc2[0] as Vector2) == Vector2.ONE and (md2[0] as Color) == Color.WHITE, "M6.5 HUD motion: mid-pulse slot 2 is slightly scaled (%.3f) and brightened (modulate %.2f/%.2f/%.2f) while other slots stay untouched" % [s2.x, c2.r, c2.g, c2.b])
		thud.call("_update_motion_fx", 0.12)
		var ms3: Dictionary = thud.call("get_motion_state") as Dictionary
		var sc3: Array = ms3.get("slot_scales", []) as Array
		var md3: Array = ms3.get("slot_modulates", []) as Array
		_check(float((ms3.get("slot_pulse", []) as Array)[1]) == 0.0 and (sc3[1] as Vector2) == Vector2.ONE and (md3[1] as Color) == Color.WHITE, "M6.5 HUD motion: the pulse ends exactly at scale (1,1) / white with the timer at 0 (no drift)")
		# Pickup / use pulse the affected slot even when the selection is unchanged.
		inv.slots = [{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, null, null]
		thud.call("_update_hotbar", fp)
		var p2: Array = (thud.call("get_motion_state") as Dictionary).get("slot_pulse", []) as Array
		_check(float(p2[1]) == UIArt.SLOT_PULSE_DURATION and float(p2[0]) == 0.0, "M6.5 HUD motion: picking up an item pulses its slot (slot 2)")
		thud.call("_update_motion_fx", 0.5)
		inv.slots = [{"id": "walkie_talkie", "count": 1}, null, null, null]
		thud.call("_update_hotbar", fp)
		var p3: Array = (thud.call("get_motion_state") as Dictionary).get("slot_pulse", []) as Array
		_check(float(p3[1]) == UIArt.SLOT_PULSE_DURATION and float(p3[0]) == 0.0, "M6.5 HUD motion: using the last item in a slot pulses it as the slot empties")
		thud.call("_update_motion_fx", 0.5)
		thud.call("_update_hotbar", fp)
		var p4: Array = (thud.call("get_motion_state") as Dictionary).get("slot_pulse", []) as Array
		_check(float(p4[1]) == 0.0, "M6.5 HUD motion: unchanged inventory/selection does not retrigger pulses")
		# Battery-bar flash / numeric battery read-out were removed with the vitals plate:
		# the motion snapshot no longer carries battery-flash keys and no battery value exists.
		var uiart_consts: Dictionary = (load("res://scripts/ui/ui_art.gd") as Script).get_script_constant_map()
		_check(not (thud.call("get_motion_state") as Dictionary).has("battery_flash") and not (thud.call("get_motion_state") as Dictionary).has("battery_modulate") and thud.get("_val_battery") == null and thud.get("_bar_battery") == null and not uiart_consts.has("BATTERY_FLASH_DURATION"), "M6.5 HUD motion: battery-bar flash state is gone (no battery_flash / battery_modulate keys, no _val_battery / _bar_battery, no UIArt.BATTERY_FLASH_DURATION)")
		# Walkie chip flash on power/charge change (rebind first so the trackers re-prime).
		gs.set("local_player", null)
		thud.call("_poll_state")
		gs.set("local_player", fp)
		fp.selected_slot = 0
		fp.walkie_on = true
		fp.walkie_charge = 100.0
		thud.call("_poll_state")
		var r0: Dictionary = thud.call("get_motion_state") as Dictionary
		var radio_idle: bool = float(r0.get("radio_flash", 9.0)) == 0.0
		fp.walkie_charge = 64.0
		thud.call("_poll_state")
		var r1: Dictionary = thud.call("get_motion_state") as Dictionary
		thud.call("_update_overlays", 0.10)
		var r2: Dictionary = thud.call("get_motion_state") as Dictionary
		var rm_p: Color = r2.get("radio_panel_modulate", Color.BLACK) as Color
		var rm_l: Color = r2.get("radio_label_modulate", Color.BLACK) as Color
		thud.call("_update_overlays", 0.3)
		var r3: Dictionary = thud.call("get_motion_state") as Dictionary
		var rm3_p: Color = r3.get("radio_panel_modulate", Color.BLACK) as Color
		var r_state: String = str(thud.call("get_radio_indicator_state"))
		_check(radio_idle and float(r1.get("radio_flash", 0.0)) > 0.0 and rm_p.r > 1.0 and rm_p.g > 1.0 and rm_l.r > 1.0 and float(r3.get("radio_flash", 1.0)) == 0.0 and absf(rm3_p.r - 1.0) < 0.0001 and absf(rm3_p.g - 1.0) < 0.0001 and absf(rm3_p.b - 1.0) < 0.0001 and (r_state == "ready" or r_state == "monitoring"), "M6.5 HUD motion: walkie charge change (100%% -> 64%%) flashes the chip briefly then clears the tint exactly (state=%s mid modulate %.2f)" % [r_state, rm_p.r])

		# --- HUD interaction prompt still works alongside the motion pass ---
		fp.current_prompt = "[E] Use the terminal"
		thud.call("_poll_state")
		var pp: Control = thud.get("_prompt_panel") as Control
		var pl: Label = thud.get("_prompt_label") as Label
		var prompt_on: bool = pp != null and pp.visible and pl != null and pl.text.to_lower().contains("terminal")
		fp.current_prompt = ""
		thud.call("_poll_state")
		var prompt_off: bool = pp != null and not pp.visible
		fp.current_prompt = "[E] Use the terminal"
		thud.call("_poll_state")
		_check(prompt_on and prompt_off, "M6.5 HUD prompt: interaction prompt strip shows the formatted prompt and hides again when cleared ('%s')" % (pl.text if pl != null else "<missing>"))

		# --- Typewriter cursor blink (subtitle + notification) ---
		thud.call("show_subtitle", "Mimic", "Cursor blink test line.", 5.0)
		thud.call("_update_subtitles", 0.0)
		var c_a: Dictionary = thud.call("get_subtitle_state") as Dictionary
		var sub_text_l: Label = _find(thud, "SubtitleText") as Label
		thud.set("_sub_blink", 0.30)
		thud.call("_update_subtitles", 0.0)
		var c_on: Dictionary = thud.call("get_subtitle_state") as Dictionary
		var txt_on: String = sub_text_l.text
		thud.set("_sub_blink", 0.60)
		thud.call("_update_subtitles", 0.0)
		var c_off: Dictionary = thud.call("get_subtitle_state") as Dictionary
		var txt_off: String = sub_text_l.text
		thud.set("_sub_blink", 0.92)
		thud.call("_update_subtitles", 0.0)
		var c_on2: Dictionary = thud.call("get_subtitle_state") as Dictionary
		_check(bool(c_a.get("cursor", false)) and absf(float(c_a.get("cursor_clock", -1.0))) < 0.0001 and bool(c_on.get("cursor", false)) and txt_on.ends_with("_") and not bool(c_off.get("cursor", true)) and not txt_off.ends_with("_") and txt_off == str(c_off.get("visible_text", "?")) and bool(c_on2.get("cursor", false)) and sub_text_l.text.ends_with("_"), "M6.5 cursor: subtitle cursor blinks on 0..0.55 s / off 0.55..0.9 s / on again at 0.9 s, matching the rendered text ('%s' / '%s')" % [txt_on, txt_off])
		thud.call("clear_transient_messages")
		thud.call("post_notification", "Cursor blink check.")
		thud.call("_update_notifications", 0.0)
		thud.set("_notif_clock", 0.30)
		thud.call("_render_notification_text")
		var n_on: Dictionary = thud.call("get_notification_state") as Dictionary
		var n_lbl: Label = _find(thud, "NotificationText") as Label
		var n_txt_on: String = n_lbl.text
		thud.set("_notif_clock", 0.60)
		thud.call("_render_notification_text")
		var n_off: Dictionary = thud.call("get_notification_state") as Dictionary
		var n_txt_off: String = n_lbl.text
		_check(bool(n_on.get("cursor", false)) and n_txt_on.ends_with("_") and absf(float(n_on.get("cursor_clock", -1.0)) - 0.3) < 0.0001 and not bool(n_off.get("cursor", true)) and not n_txt_off.ends_with("_") and n_txt_off == str(n_off.get("visible_text", "?")), "M6.5 cursor: notification typing cursor uses the same deterministic blink phases and clock ('%s' / '%s')" % [n_txt_on, n_txt_off])

		# --- Pause overlay: motion reset + typewriter freeze + clean resume ---
		thud.call("clear_transient_messages")
		thud.call("show_subtitle", "Mimic", "Paused while typing this line stays frozen.", 6.0)
		thud.call("_update_subtitles", 0.05)
		var typed_before_pause: int = int((thud.call("get_subtitle_state") as Dictionary).get("typed", -1))
		thud.call("_trigger_slot_pulse", 0)
		thud.call("_trigger_slot_pulse", 1)
		thud.call("_update_motion_fx", 0.05)
		var mid_sc: Vector2 = (((thud.call("get_motion_state") as Dictionary).get("slot_scales", []) as Array)[0] as Vector2)
		thud.call("_handle_pause_pressed")
		var paused_state: bool = bool(thud.call("is_pause_open")) and bool((thud.call("get_motion_state") as Dictionary).get("paused", false))
		thud.set_process(true)
		await _wait(0.16)
		var m_paused: Dictionary = thud.call("get_motion_state") as Dictionary
		var st_paused: Dictionary = thud.call("get_subtitle_state") as Dictionary
		var pulse_zero: bool = true
		for pv in (m_paused.get("slot_pulse", []) as Array):
			if float(pv) > 0.0:
				pulse_zero = false
		var scales_reset: bool = true
		for sv in (m_paused.get("slot_scales", []) as Array):
			if (sv as Vector2) != Vector2.ONE:
				scales_reset = false
		_check(paused_state and pulse_zero and scales_reset and float(m_paused.get("radio_flash", 1.0)) == 0.0, "M6.5 pause reset: opening the pause overlay zeroes slot pulses/chip flashes and resets every slot to scale (1,1)/white (mid-pulse scale was %.3f)" % mid_sc.x)
		_check(int(st_paused.get("typed", -2)) == typed_before_pause and not bool(st_paused.get("cursor", true)) and str(st_paused.get("phase", "")) == "typing", "M6.5 pause reset: the typewriter freezes (typed stays %d) and the cursor stops while paused" % typed_before_pause)
		thud.set_process(false)
		thud.call("_handle_pause_pressed")
		await _frames(2)
		var resumed: bool = not bool(thud.call("is_pause_open"))
		thud.call("_update_subtitles", 0.05)
		var st_resumed: Dictionary = thud.call("get_subtitle_state") as Dictionary
		_check(resumed and _block_count(gs) == 0 and int(st_resumed.get("typed", -2)) > typed_before_pause and bool(st_resumed.get("cursor", false)) and absf(float(st_resumed.get("cursor_clock", -1.0)) - 0.05) < 0.001, "M6.5 pause reset: resuming releases the block, resumes typing (%d -> %d) and restarts the cursor visible (clock %.2f)" % [typed_before_pause, int(st_resumed.get("typed", -2)), float(st_resumed.get("cursor_clock", -1.0))])
		thud.call("clear_transient_messages")

		# Restore tree.
		gs.set("local_player", saved_lp)
		root.remove_child(fp)
		fp.free()
		thud.queue_free()
		await _frames(2)
		_check(gs.get("local_player") == saved_lp and _block_count(gs) == 0, "M6.5 motion: probe restored GameSession.local_player and left 0 UI blocks")


# ===========================================================================
# M6.5 audio phase: UI SFX probe (ArtAudio routing, modal chirps, button cues,
# typewriter ticks, pause/skip stops, no gameplay-cue duplication, cleanup)
# ===========================================================================

func _count_audio_players_under(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var n: int = 0
	for ch in node.find_children("*", "AudioStreamPlayer", true, false):
		if ch is AudioStreamPlayer:
			n += 1
	return n


## Deterministic cleanup / leak check: every AudioStreamPlayer under `node` must have its
## auto-free `finished` signal wired; emitting it frees the player (headless-safe).
## Returns the player count, or a negative number when a player lacks the auto-free hook.
func _drain_sfx_under(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var players: Array[Node] = node.find_children("*", "AudioStreamPlayer", true, false)
	var bad: int = 0
	for ch in players:
		var p: AudioStreamPlayer = ch as AudioStreamPlayer
		if p == null:
			continue
		if p.finished.get_connections().size() <= 0:
			bad += 1
			continue
		p.finished.emit()
	if bad > 0:
		return -bad
	return players.size()


func _probe_ui_audio() -> void:
	print("[test_ui_save] M6.5 UI audio probe (ArtAudio routing, modal chirps, button cues, typewriter ticks, cleanup)")
	var gs: Node = _autoload_node("GameSession")
	var nm: Node = _autoload_node("NetworkManager")
	if gs == null or nm == null:
		_check(false, "M6.5 audio: GameSession + NetworkManager autoloads required")
		return
	var saved_lp: Node = gs.get("local_player") as Node
	# Snapshot profile.cfg + in-memory profile (meta purchase / locker Apply semantic checks mutate it).
	var prof_path: String = "user://profile.cfg"
	var prof_had: bool = FileAccess.file_exists(prof_path)
	var prof_backup: String = FileAccess.get_file_as_string(prof_path) if prof_had else ""
	nm.call("get_profile")
	var prof_mem: Dictionary = {}
	var pv: Dictionary = nm.get("profile") as Dictionary
	prof_mem = pv.duplicate(true)
	UIArt.reset_ui_sfx_stats()
	_check(_block_count(gs) == 0, "M6.5 audio: probe starts with 0 UI blocks")

	# --- 1) Registry / helpers (8 UI ids, UI bus, mix trims) ---
	var want_ids: Array[String] = ["ui_hover", "ui_click", "ui_confirm", "ui_error", "ui_modal_open", "ui_modal_close", "ui_typing_tick", "ui_ready_confirm"]
	var ids_ok: bool = UIArt.ui_sfx_ids().size() == 8
	for wid in want_ids:
		if not UIArt.ui_sfx_ids().has(wid) or not UIArt.is_ui_sfx_id(wid) or not UIArt.has_ui_sfx(wid) or ArtAudio.category(wid) != "ui" or ArtAudio.bus_for(wid) != "UI" or ArtAudio.resolve_bus(wid, "UI") != "UI" or not is_equal_approx(ArtAudio.default_volume_db(wid), -8.0):
			ids_ok = false
	var ui_cat: PackedStringArray = ArtAudio.category_ids("ui")
	_check(ids_ok and ui_cat.size() == 8, "M6.5 audio: the 8 UI ids exist in ArtAudio (category 'ui', bus 'UI', default -8 dB) and match ArtAudio.category_ids('ui') (%d)" % ui_cat.size())
	var db_ok: bool = UIArt.ui_sfx_db("ui_hover") <= -14.0 and UIArt.ui_sfx_db("ui_typing_tick") >= -20.0 and UIArt.ui_sfx_db("ui_typing_tick") <= -16.0 and UIArt.ui_sfx_db("ui_click") <= -7.0 and UIArt.ui_sfx_db("ui_click") >= -10.0 and UIArt.ui_sfx_db("ui_confirm") <= -5.0 and UIArt.ui_sfx_db("ui_confirm") >= -8.0 and UIArt.ui_sfx_db("ui_ready_confirm") <= -5.0 and UIArt.ui_sfx_db("ui_ready_confirm") >= -8.0 and UIArt.ui_sfx_db("ui_modal_open") <= -7.0 and UIArt.ui_sfx_db("ui_modal_open") >= -10.0 and UIArt.ui_sfx_db("ui_modal_close") == UIArt.ui_sfx_db("ui_modal_open") and UIArt.ui_sfx_db("ui_error") <= -6.0 and UIArt.ui_sfx_db("ui_error") >= -9.0
	_check(db_ok, "M6.5 audio: mix trims are quiet and balanced (hover %.0f / click %.1f / confirm %.1f / error %.1f / modal %.1f / tick %.0f / ready %.1f dB)" % [UIArt.ui_sfx_db("ui_hover"), UIArt.ui_sfx_db("ui_click"), UIArt.ui_sfx_db("ui_confirm"), UIArt.ui_sfx_db("ui_error"), UIArt.ui_sfx_db("ui_modal_open"), UIArt.ui_sfx_db("ui_typing_tick"), UIArt.ui_sfx_db("ui_ready_confirm")])

	var host := CanvasLayer.new()
	host.name = "M65AudioHost"
	root.add_child(host)
	await _frames(1)
	UIArt.reset_ui_sfx_stats()
	var p_click: AudioStreamPlayer = UIArt.play_ui_sfx(host, "ui_click")
	var click_ok: bool = p_click != null and p_click.get_parent() == host and p_click.bus == "UI" and is_equal_approx(p_click.volume_db, UIArt.ui_sfx_db("ui_click")) and p_click.finished.get_connections().size() >= 1 and UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_last() == "ui_click" and UIArt.ui_sfx_last_parent() == host
	_check(click_ok, "M6.5 audio: play_ui_sfx() parents ArtSfx_<id> under the given UI layer, routes it to the UI bus at the cue trim (-8 dB for ui_click) and wires auto-free on finished")
	var p_conf: AudioStreamPlayer = UIArt.play_ui_sfx(host, "ui_confirm", 1.5, 1.1)
	_check(p_conf != null and is_equal_approx(p_conf.volume_db, UIArt.ui_sfx_db("ui_confirm") + 1.5) and is_equal_approx(p_conf.pitch_scale, 1.1) and p_conf.bus == "UI" and UIArt.ui_sfx_count("ui_confirm") == 1, "M6.5 audio: play_ui_sfx() applies extra dB trim + pitch and counts the cue")
	var rejected: Array = []
	for bad_id in ["item_pickup", "item_equip", "item_drop", "item_swap", "walkie_on", "walkie_off", "chest_lamp_on", "robot_hurt", "no_such_sound", ""]:
		if UIArt.play_ui_sfx(host, str(bad_id)) != null:
			rejected.append(bad_id)
	_check(rejected.is_empty() and UIArt.ui_sfx_count("item_pickup") == 0 and UIArt.ui_sfx_count("walkie_on") == 0 and UIArt.ui_sfx_count("item_equip") == 0 and UIArt.ui_sfx_last() == "ui_confirm", "M6.5 audio: play_ui_sfx() rejects gameplay / unknown ids (item_pickup, item_equip, item_drop, walkie_on/off, chest_lamp_on, robots...) so the UI never duplicates pickup / equip / walkie cues")
	var det := Control.new()
	_check(UIArt.play_ui_sfx(null, "ui_click") == null and UIArt.play_ui_sfx(det, "ui_click") == null, "M6.5 audio: play_ui_sfx() is safe for null / out-of-tree parents (returns null, no player created)")
	det.free()
	var drained0: int = _drain_sfx_under(host)
	await _frames(2)
	_check(drained0 == 2 and _count_audio_players_under(host) == 0, "M6.5 audio: helper players auto-free on finished (drained %d, %d left)" % [drained0, _count_audio_players_under(host)])

	# --- Hover: per-button (140 ms) + global (50 ms) rate limit, deterministic clock ---
	UIArt.reset_ui_sfx_stats()
	var hb_a := Button.new()
	hb_a.name = "HoverA"
	var hb_b := Button.new()
	hb_b.name = "HoverB"
	host.add_child(hb_a)
	host.add_child(hb_b)
	var h1: AudioStreamPlayer = UIArt.play_ui_hover(host, hb_a, 1000)
	var h2: AudioStreamPlayer = UIArt.play_ui_hover(host, hb_b, 1040)
	var h3: AudioStreamPlayer = UIArt.play_ui_hover(host, hb_a, 1070)
	var h4: AudioStreamPlayer = UIArt.play_ui_hover(host, hb_b, 1070)
	var h5: AudioStreamPlayer = UIArt.play_ui_hover(host, hb_b, 1120)
	var h6: AudioStreamPlayer = UIArt.play_ui_hover(host, hb_b, 1220)
	var h7: AudioStreamPlayer = UIArt.play_ui_hover(host, hb_a, 1225)
	var h8: AudioStreamPlayer = UIArt.play_ui_hover(host, hb_a, 1280)
	_check(h1 != null and h2 == null and h3 == null and h4 != null and h5 == null and h6 != null and h7 == null and h8 != null and UIArt.ui_sfx_count("ui_hover") == 4 and is_equal_approx(h1.volume_db, UIArt.ui_sfx_db("ui_hover")) and h1.bus == "UI", "M6.5 audio: hover is rate-limited per button (140 ms) and globally (50 ms) - 4 of 8 calls allowed, quiet %.0f dB on the UI bus" % UIArt.ui_sfx_db("ui_hover"))
	var drained1: int = _drain_sfx_under(host)
	await _frames(2)

	# --- Button wiring: style_button() auto attach, modes, hover opt-out, ui_audio_parent ---
	UIArt.reset_ui_sfx_stats()
	var b_host := Control.new()
	b_host.name = "M65ButtonHost"
	b_host.size = Vector2(320, 120)
	root.add_child(b_host)
	await _frames(1)
	var btn := Button.new()
	btn.name = "WiredButton"
	btn.text = "GO"
	b_host.add_child(btn)
	UIArt.style_button(btn, "primary")
	_check(btn.has_meta("ui_sfx_wired"), "M6.5 audio: style_button() wires button cues once (ui_sfx_wired)")
	btn.mouse_entered.emit()
	var hv1: int = UIArt.ui_sfx_count("ui_hover")
	btn.mouse_entered.emit()
	var hv2: int = UIArt.ui_sfx_count("ui_hover")
	_check(hv1 == 1 and hv2 == 1, "M6.5 audio: button hover plays ui_hover once and suppresses immediate repeats (count %d -> %d)" % [hv1, hv2])
	btn.pressed.emit()
	_check(UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_last() == "ui_click" and UIArt.ui_sfx_last_parent() == b_host, "M6.5 audio: default button press plays ui_click, parented to the top-level UI control")
	UIArt.set_button_sfx(btn, "none")
	btn.pressed.emit()
	_check(UIArt.ui_sfx_count("ui_click") == 1, "M6.5 audio: set_button_sfx(btn, 'none') suppresses the generic click so handlers can play the outcome cue")
	UIArt.set_button_sfx(btn, "confirm")
	btn.pressed.emit()
	UIArt.set_button_sfx(btn, "error")
	btn.pressed.emit()
	UIArt.set_button_sfx(btn, "ready_confirm")
	btn.pressed.emit()
	var modes_ok: bool = UIArt.ui_sfx_count("ui_confirm") == 1 and UIArt.ui_sfx_count("ui_error") == 1 and UIArt.ui_sfx_count("ui_ready_confirm") == 1 and UIArt.ui_sfx_count("ui_click") == 1
	_check(modes_ok, "M6.5 audio: set_button_sfx() maps confirm / error / ready_confirm modes to ui_confirm / ui_error / ui_ready_confirm without extra clicks")
	btn.disabled = true
	UIArt.set_button_sfx(btn, "click")
	btn.pressed.emit()
	_check(UIArt.ui_sfx_count("ui_click") == 1, "M6.5 audio: a disabled button never emits a click cue")
	btn.disabled = false
	UIArt.reset_ui_sfx_stats()
	var btn2 := Button.new()
	btn2.name = "QuietHover"
	b_host.add_child(btn2)
	UIArt.style_button(btn2, "default")
	UIArt.set_button_sfx(btn2, "click", false)
	btn2.mouse_entered.emit()
	_check(UIArt.ui_sfx_count("ui_hover") == 0, "M6.5 audio: set_button_sfx(btn, mode, false) disables hover only (0 hover cues)")
	var cl := CanvasLayer.new()
	b_host.add_child(cl)
	var inner := Button.new()
	cl.add_child(inner)
	var par_ok: bool = UIArt.ui_audio_parent(inner) == cl and UIArt.ui_audio_parent(btn) == b_host and UIArt.ui_audio_parent(null) == null
	_check(par_ok, "M6.5 audio: ui_audio_parent() prefers the enclosing CanvasLayer and falls back to the top-level scene control")
	var dr_b: int = _drain_sfx_under(b_host)
	await _frames(2)
	_check(dr_b >= 0 and _count_audio_players_under(b_host) == 0, "M6.5 audio: button cue players are freed deterministically on finished (%d drained, %d left)" % [dr_b, _count_audio_players_under(b_host)])
	root.remove_child(b_host)
	b_host.free()
	await _frames(1)

	# --- 2) HubUI modal chirps, silent terminal switches, cancel-on-reopen, Esc/scrim clicks ---
	var hub_script: Script = load("res://scripts/ui/hub_ui.gd") as Script
	var hub: CanvasLayer = hub_script.new() as CanvasLayer
	hub.name = "M65AudioHubUI"
	root.add_child(hub)
	await _frames(2)
	UIArt.reset_ui_sfx_stats()
	hub.call("open_terminal", "locker")
	var hub_open_ok: bool = UIArt.ui_sfx_count("ui_modal_open") == 1 and UIArt.ui_sfx_count("ui_modal_close") == 0 and UIArt.ui_sfx_last() == "ui_modal_open" and UIArt.ui_sfx_last_parent() == hub and _count_audio_players_under(hub) >= 1
	_check(hub_open_ok, "M6.5 audio: HubUI modal open plays ui_modal_open once, parented to the HubUI layer")
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	hub.call("close_modal")
	var hub_close_ok: bool = UIArt.ui_sfx_count("ui_modal_close") == 1 and UIArt.ui_sfx_count("ui_modal_open") == 1 and UIArt.ui_sfx_last() == "ui_modal_close" and UIArt.ui_sfx_last_parent() == hub
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	var hub_dr: int = _drain_sfx_under(hub)
	await _frames(2)
	_check(hub_close_ok and hub_dr >= 0 and _count_audio_players_under(hub) == 0 and not bool(hub.call("is_modal_open")) and _block_count(gs) == 0, "M6.5 audio: HubUI modal close plays ui_modal_close once and leaves no orphan AudioStreamPlayer after the fade (%d drained)" % hub_dr)
	# Switching terminals while open: silent close + open chirp for the new terminal.
	UIArt.reset_ui_sfx_stats()
	hub.call("open_terminal", "locker")
	hub.call("open_terminal", "meta_progression")
	_check(UIArt.ui_sfx_count("ui_modal_open") == 2 and UIArt.ui_sfx_count("ui_modal_close") == 0, "M6.5 audio: switching hub terminals while a modal is open plays only open chirps (silent close, no double cue)")
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	# Cancel-on-reopen: close cue once, reopening during the fade adds only the open cue.
	UIArt.reset_ui_sfx_stats()
	hub.call("close_modal")
	hub.call("open_terminal", "locker")
	_check(UIArt.ui_sfx_count("ui_modal_close") == 1 and UIArt.ui_sfx_count("ui_modal_open") == 1 and bool(hub.call("is_modal_open")) and _block_count(gs) == 1, "M6.5 audio: cancelling a close fade by reopening another terminal keeps exactly one close cue + one open cue (no double-close)")
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	# Esc close = ui_click + one ui_modal_close.
	UIArt.reset_ui_sfx_stats()
	# Harness isolation: an earlier probe can leave a hover tooltip PopupPanel visible (in the
	# real game tooltips auto-hide as soon as the mouse moves; the first Esc dismisses a visible
	# tooltip before it reaches the modal). Move the pointer off any button, clear stale
	# tooltips + GUI focus, then send Esc so it reaches the modal's unhandled-input handler.
	await _clear_stray_tooltips()
	await _push_escape()
	_check(UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_count("ui_modal_close") == 1 and UIArt.ui_sfx_count("ui_modal_open") == 0 and not bool(hub.call("is_modal_open")) and _block_count(gs) == 0, "M6.5 audio: Esc-closing a hub modal plays ui_click + one ui_modal_close (click=%d close=%d open=%d modal=%s blocks=%d)" % [UIArt.ui_sfx_count("ui_click"), UIArt.ui_sfx_count("ui_modal_close"), UIArt.ui_sfx_count("ui_modal_open"), str(hub.call("is_modal_open")), _block_count(gs)])
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	# Scrim click close = ui_click + one ui_modal_close.
	hub.call("open_terminal", "locker")
	UIArt.reset_ui_sfx_stats()
	var scrim: Control = hub.find_child("Scrim", true, false) as Control
	if scrim != null:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = true
		scrim.gui_input.emit(mb)
	await _frames(1)
	_check(scrim != null and UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_count("ui_modal_close") == 1 and not bool(hub.call("is_modal_open")), "M6.5 audio: clicking the scrim plays ui_click + ui_modal_close and closes the modal")
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)

	# Semantic cues: meta archive error + confirm, locker Apply confirm, preset/chassis clicks.
	UIArt.reset_ui_sfx_stats()
	var prof_now: Dictionary = nm.get("profile") as Dictionary
	prof_now["core_data"] = 0
	prof_now["meta_upgrades"] = {"vitality": 0, "battery": 0, "stamina": 0}
	nm.emit_signal("profile_updated", nm.call("get_profile"))
	hub.call("open_terminal", "meta_progression")
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	UIArt.reset_ui_sfx_stats()
	await _press(hub, "MetaBuy_vitality")
	await _frames(2)
	_check(UIArt.ui_sfx_count("ui_error") == 1 and UIArt.ui_sfx_count("ui_confirm") == 0 and UIArt.ui_sfx_count("ui_click") == 0, "M6.5 audio: insufficient Core Data on a meta purchase plays ui_error only (no generic click)")
	prof_now = nm.get("profile") as Dictionary
	prof_now["core_data"] = 100
	nm.emit_signal("profile_updated", nm.call("get_profile"))
	await _frames(2)
	UIArt.reset_ui_sfx_stats()
	await _press(hub, "MetaBuy_vitality")
	await _frames(2)
	_check(UIArt.ui_sfx_count("ui_confirm") == 1 and UIArt.ui_sfx_count("ui_error") == 0 and UIArt.ui_sfx_count("ui_click") == 0 and int((nm.call("get_meta_upgrades") as Dictionary).get("vitality", 0)) == 1, "M6.5 audio: a successful meta purchase plays ui_confirm only (no click/error) and upgrades the profile")
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	hub.call("open_terminal", "locker")
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	UIArt.reset_ui_sfx_stats()
	await _press(hub, "LockerApplyButton")
	await _frames(2)
	_check(UIArt.ui_sfx_count("ui_confirm") == 1 and UIArt.ui_sfx_count("ui_click") == 0 and UIArt.ui_sfx_count("ui_error") == 0, "M6.5 audio: applying the locker look plays ui_confirm only (no generic click)")
	UIArt.reset_ui_sfx_stats()
	await _press(hub, "ChassisButton_bulwark")
	await _press(hub, "SuitPreset1")
	await _frames(1)
	_check(UIArt.ui_sfx_count("ui_click") == 2 and UIArt.ui_sfx_count("ui_confirm") == 0 and UIArt.ui_sfx_count("ui_error") == 0, "M6.5 audio: locker chassis / paint preset buttons play ordinary ui_click cues (click=%d confirm=%d error=%d)" % [UIArt.ui_sfx_count("ui_click"), UIArt.ui_sfx_count("ui_confirm"), UIArt.ui_sfx_count("ui_error")])
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	hub.call("close_modal")
	hub.set_process(false)
	hub.call("_step_modal_fx", 0.5)
	var hub_dr2: int = _drain_sfx_under(hub)
	await _frames(2)
	root.remove_child(hub)
	hub.free()
	await _frames(1)
	_check(hub_dr2 >= 0 and _block_count(gs) == 0, "M6.5 audio: hub semantic / modal audio probe left no players and 0 UI blocks")

	# --- 3) AirlockUI modal chirps: open / silent switch / Esc / scrim close ---
	var aui_script: Script = load("res://scripts/ui/airlock_ui.gd") as Script
	var aui: CanvasLayer = aui_script.new() as CanvasLayer
	aui.name = "M65AudioAirlockUI"
	root.add_child(aui)
	await _frames(2)
	UIArt.reset_ui_sfx_stats()
	aui.call("open_terminal", "vending")
	var a_open_ok: bool = UIArt.ui_sfx_count("ui_modal_open") == 1 and UIArt.ui_sfx_last_parent() == aui
	aui.call("open_terminal", "ready_check")
	var a_switch_ok: bool = UIArt.ui_sfx_count("ui_modal_open") == 2 and UIArt.ui_sfx_count("ui_modal_close") == 0
	aui.set_process(false)
	aui.call("_step_modal_fx", 0.5)
	# Esc close = ui_click + one ui_modal_close.
	UIArt.reset_ui_sfx_stats()
	await _clear_stray_tooltips()
	await _push_escape()
	var a_esc_ok: bool = UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_count("ui_modal_close") == 1 and UIArt.ui_sfx_count("ui_modal_open") == 0 and UIArt.ui_sfx_last_parent() == aui and not bool(aui.call("is_modal_open")) and _block_count(gs) == 0
	aui.set_process(false)
	aui.call("_step_modal_fx", 0.5)
	# Scrim click close = ui_click + one ui_modal_close.
	aui.call("open_terminal", "vending")
	aui.set_process(false)
	aui.call("_step_modal_fx", 0.5)
	UIArt.reset_ui_sfx_stats()
	var a_scrim: Control = aui.find_child("Scrim", true, false) as Control
	if a_scrim != null:
		var amb := InputEventMouseButton.new()
		amb.button_index = MOUSE_BUTTON_LEFT
		amb.pressed = true
		a_scrim.gui_input.emit(amb)
	await _frames(1)
	var a_scrim_ok: bool = a_scrim != null and UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_count("ui_modal_close") == 1 and not bool(aui.call("is_modal_open"))
	aui.set_process(false)
	aui.call("_step_modal_fx", 0.5)
	# Client request flow (offline = non-host): Buy -> soft ui_click + pending; host confirmation
	# arriving through economy_changed -> ui_confirm (never both on the same action).
	aui.call("open_terminal", "vending")
	aui.set_process(false)
	aui.call("_step_modal_fx", 0.5)
	UIArt.reset_ui_sfx_stats()
	aui.call("_on_vending_buy_pressed", "suit_plating")
	var a_req_ok: bool = UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_count("ui_confirm") == 0 and UIArt.ui_sfx_count("ui_error") == 0 and str(aui.get("_vend_pending_offer")) == "suit_plating"
	UIArt.reset_ui_sfx_stats()
	aui.call("_on_economy_changed", 0, 0)
	var a_confirm_ok: bool = UIArt.ui_sfx_count("ui_confirm") == 1 and UIArt.ui_sfx_count("ui_click") == 0 and UIArt.ui_sfx_count("ui_error") == 0 and str(aui.get("_vend_pending_offer")) == ""
	aui.set_process(false)
	aui.call("_step_modal_fx", 0.5)
	aui.call("close_modal")
	aui.set_process(false)
	aui.call("_step_modal_fx", 0.5)
	var a_dr: int = _drain_sfx_under(aui)
	await _frames(2)
	_check(a_open_ok and a_switch_ok and a_esc_ok and a_scrim_ok and a_dr >= 0 and _count_audio_players_under(aui) == 0 and _block_count(gs) == 0, "M6.5 audio: AirlockUI plays ui_modal_open on open / silent switch and ui_click + ui_modal_close once on Esc / scrim close, leaving no orphan players (open=%s switch=%s esc=%s scrim=%s drained=%d)" % [str(a_open_ok), str(a_switch_ok), str(a_esc_ok), str(a_scrim_ok), a_dr])
	_check(a_req_ok and a_confirm_ok, "M6.5 audio: client vending request plays ui_click while pending and ui_confirm when the host confirms (no double cue) (req=%s confirm=%s)" % [str(a_req_ok), str(a_confirm_ok)])
	root.remove_child(aui)
	aui.free()
	await _frames(1)

	# --- 4) PauseMenu chirps + click; HostSettings open/close (explicit only) ---
	var pm_script: Script = load("res://scripts/ui/pause_menu.gd") as Script
	var pm: CanvasLayer = pm_script.new() as CanvasLayer
	pm.name = "M65AudioPause"
	root.add_child(pm)
	await _frames(2)
	UIArt.reset_ui_sfx_stats()
	pm.call("open_menu")
	var pm_open_ok: bool = UIArt.ui_sfx_count("ui_modal_open") == 1 and UIArt.ui_sfx_last_parent() == pm
	pm.set_process(false)
	pm.call("_step_panel_fx", 0.5)
	UIArt.reset_ui_sfx_stats()
	await _press(pm, "ControlsButton")
	var pm_click_ok: bool = UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_count("ui_modal_close") == 0
	pm.call("close_menu")
	var pm_close_ok: bool = UIArt.ui_sfx_count("ui_modal_close") == 1 and UIArt.ui_sfx_last_parent() == pm
	pm.set_process(false)
	pm.call("_step_panel_fx", 0.5)
	UIArt.reset_ui_sfx_stats()
	pm.call("open_menu")
	pm.set_process(false)
	pm.call("_step_panel_fx", 0.5)
	pm.call("close_menu")
	pm.call("open_menu")
	_check(UIArt.ui_sfx_count("ui_modal_close") == 1 and UIArt.ui_sfx_count("ui_modal_open") == 2 and bool(pm.call("is_open")) and _block_count(gs) == 1, "M6.5 audio: pause close/reopen keeps one close cue + one open cue per transition (no double-close)")
	pm.set_process(false)
	pm.call("_step_panel_fx", 0.5)
	pm.call("close_menu")
	pm.set_process(false)
	pm.call("_step_panel_fx", 0.5)
	var pm_dr: int = _drain_sfx_under(pm)
	await _frames(2)
	_check(pm_open_ok and pm_click_ok and pm_close_ok and pm_dr >= 0 and _count_audio_players_under(pm) == 0 and _block_count(gs) == 0, "M6.5 audio: PauseMenu plays ui_modal_open / ui_click / ui_modal_close on its own layer with no orphan players (open=%s click=%s close=%s drained=%d left=%d blocks=%d)" % [str(pm_open_ok), str(pm_click_ok), str(pm_close_ok), pm_dr, _count_audio_players_under(pm), _block_count(gs)])
	root.remove_child(pm)
	pm.free()
	await _frames(1)

	var hs_script: Script = load("res://scripts/ui/host_settings_ui.gd") as Script
	var hs: Control = hs_script.new() as Control
	hs.name = "M65AudioHostSettings"
	root.add_child(hs)
	await _frames(2)
	UIArt.reset_ui_sfx_stats()
	hs.call("open_panel")
	var hs_o1: int = UIArt.ui_sfx_count("ui_modal_open")
	hs.call("open_panel")
	var hs_o2: int = UIArt.ui_sfx_count("ui_modal_open")
	var hs_parent_ok: bool = UIArt.ui_sfx_last_parent() == hs
	hs.call("close_panel")
	var hs_c1: int = UIArt.ui_sfx_count("ui_modal_close")
	hs.call("open_panel")
	hs.call("close_panel", true)
	var hs_c2: int = UIArt.ui_sfx_count("ui_modal_close")
	var hs_dr: int = _drain_sfx_under(hs)
	await _frames(2)
	_check(hs_o1 == 1 and hs_o2 == 1 and hs_parent_ok and hs_c1 == 1 and hs_c2 == 1 and hs_dr >= 0 and _count_audio_players_under(hs) == 0 and not hs.visible and _block_count(gs) == 0, "M6.5 audio: HostSettingsUI plays one open chirp (duplicate open_panel is silent) and one close chirp (silent switch close stays quiet); no orphan players")
	root.remove_child(hs)
	hs.free()
	await _frames(1)

	# --- 4b) MainMenu: join validation error + cancel-connection click (no connect attempted) ---
	var mm_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	var mm: Control = mm_script.new() as Control
	mm.name = "M65AudioMainMenu"
	root.add_child(mm)
	await _frames(2)
	UIArt.reset_ui_sfx_stats()
	var join_port: LineEdit = _find(mm, "JoinPortEdit") as LineEdit
	if join_port != null:
		join_port.text = "not-a-port"
	await _press(mm, "JoinButton")
	await _frames(1)
	var mm_join_err: bool = join_port != null and UIArt.ui_sfx_count("ui_error") == 1 and UIArt.ui_sfx_count("ui_click") == 0 and UIArt.ui_sfx_count("ui_confirm") == 0 and str(mm.get("_busy")) == ""
	# Pending connection (busy = join): the Join/CANCEL button cancels with a plain click.
	UIArt.reset_ui_sfx_stats()
	mm.call("_set_busy", "join")
	await _press(mm, "JoinButton")
	await _frames(1)
	var mm_cancel_ok: bool = UIArt.ui_sfx_count("ui_click") == 1 and UIArt.ui_sfx_count("ui_confirm") == 0 and UIArt.ui_sfx_count("ui_error") == 0 and str(mm.get("_busy")) == ""
	_check(mm_join_err, "M6.5 audio: MainMenu join with an invalid port plays ui_error only (no click/confirm, no connection started)")
	_check(mm_cancel_ok, "M6.5 audio: cancelling a pending join from the Join/CANCEL button plays ui_click once (no confirm/error) and returns the menu to idle")
	var mm_dr: int = _drain_sfx_under(mm)
	await _frames(2)
	root.remove_child(mm)
	mm.free()
	await _frames(2)
	_check(mm_dr >= 0 and not bool(nm.call("is_online")), "M6.5 audio: MainMenu audio probe left no orphan players and networking offline (%d drained)" % mm_dr)

	# --- 5) HUD typewriter ticks: subtitles + notifications, pause freeze, stop on completion ---
	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var thud: CanvasLayer = hud_script.new() as CanvasLayer
	thud.name = "M65AudioHUD"
	root.add_child(thud)
	await _frames(2)
	var fp := _FakePlayer.new()
	fp.name = "M65AudioPlayer"
	var inv := _FakeInventory.new()
	inv.slots = [{"id": "walkie_talkie", "count": 1}, null, null, null]
	fp.inventory = inv
	fp.walkie_on = false
	fp.walkie_charge = 100.0
	root.add_child(fp)
	gs.set("local_player", fp)
	thud.set_process(false)
	thud.call("_poll_state")
	UIArt.reset_ui_sfx_stats()
	thud.call("show_subtitle", "Mimic", "The corridor breathes behind you while the mimic practices your name again and again.", 6.0)
	thud.call("_update_subtitles", 0.0)
	var tick0: int = UIArt.ui_sfx_count("ui_typing_tick")
	for i in range(10):
		thud.call("_update_subtitles", 0.0)
	var tick_cursor_only: int = UIArt.ui_sfx_count("ui_typing_tick")
	for i in range(16):
		thud.call("_update_subtitles", 0.05)
	var tick_typing: int = UIArt.ui_sfx_count("ui_typing_tick")
	var st_t: Dictionary = thud.call("get_subtitle_state") as Dictionary
	var typed_t: int = int(st_t.get("typed", 0))
	_check(tick0 == 0 and tick_cursor_only == 0 and tick_typing >= 6 and tick_typing <= int(typed_t / 4) + 1, "M6.5 audio: HUD subtitle typing ticks only for newly revealed characters (0 during cursor-only frames, %d ticks after %d chars = 1 per ~4 chars)" % [tick_typing, typed_t])
	var tick_player_ok: bool = false
	var last_p: AudioStreamPlayer = null
	for ch in thud.find_children("*", "AudioStreamPlayer", true, false):
		last_p = ch as AudioStreamPlayer
	if last_p != null:
		tick_player_ok = last_p.volume_db <= -16.0 and last_p.volume_db >= -20.0 and last_p.bus == "UI" and last_p.pitch_scale >= 0.96 and last_p.pitch_scale <= 1.04 and last_p.finished.get_connections().size() >= 1
	_check(tick_player_ok or _count_audio_players_under(thud) == 0, "M6.5 audio: subtitle ticks are quiet (-19 dB, UI bus, deterministic pitch 0.97-1.03) with auto-free wired")
	thud.set("_sub_typed", float(int(st_t.get("total", 0))) + 1.0)
	thud.call("_update_subtitles", 0.0)
	thud.call("_update_subtitles", 0.0)
	var tick_after_complete: int = UIArt.ui_sfx_count("ui_typing_tick")
	for i in range(8):
		thud.call("_update_subtitles", 0.05)
	var tick_hold: int = UIArt.ui_sfx_count("ui_typing_tick")
	_check(tick_hold == tick_after_complete and tick_hold <= tick_typing + 1 and str((thud.call("get_subtitle_state") as Dictionary).get("phase", "")) == "holding", "M6.5 audio: subtitle ticks stop as soon as the line completes (typing %d -> complete %d -> holding %d)" % [tick_typing, tick_after_complete, tick_hold])
	thud.call("clear_transient_messages")
	UIArt.reset_ui_sfx_stats()
	thud.call("post_notification", "Recorder pack at 82% — telemetry archived and still transmitting.")
	thud.call("_update_notifications", 0.0)
	var nt0: int = UIArt.ui_sfx_count("ui_typing_tick")
	for i in range(14):
		thud.call("_update_notifications", 0.04)
	var nt1: int = UIArt.ui_sfx_count("ui_typing_tick")
	thud.set("_notif_typed", 999.0)
	thud.call("_update_notifications", 0.0)
	var nt2: int = UIArt.ui_sfx_count("ui_typing_tick")
	for i in range(8):
		thud.call("_update_notifications", 0.05)
	var nt3: int = UIArt.ui_sfx_count("ui_typing_tick")
	_check(nt0 == 0 and nt1 >= 6 and nt3 == nt2 and str((thud.call("get_notification_state") as Dictionary).get("phase", "")) == "holding", "M6.5 audio: HUD notification typing ticks with the same cadence (%d ticks) and stops at completion (hold %d -> %d)" % [nt1, nt2, nt3])
	thud.call("clear_transient_messages")
	# Pause: no ticks while paused; ticking resumes after resume.
	UIArt.reset_ui_sfx_stats()
	thud.call("show_subtitle", "Radio", "Paused while typing stays frozen on screen until resumed.", 6.0)
	for i in range(8):
		thud.call("_update_subtitles", 0.05)
	var tick_before_pause: int = UIArt.ui_sfx_count("ui_typing_tick")
	thud.call("_handle_pause_pressed")
	thud.set_process(true)
	await _wait(0.16)
	var tick_paused: int = UIArt.ui_sfx_count("ui_typing_tick")
	var st_paused: Dictionary = thud.call("get_subtitle_state") as Dictionary
	thud.set_process(false)
	thud.call("_handle_pause_pressed")
	await _frames(2)
	for i in range(6):
		thud.call("_update_subtitles", 0.05)
	var tick_resumed: int = UIArt.ui_sfx_count("ui_typing_tick")
	_check(tick_before_pause >= 1 and tick_paused == tick_before_pause and not bool(st_paused.get("cursor", true)) and str(st_paused.get("phase", "")) == "typing" and tick_resumed > tick_before_pause, "M6.5 audio: no typewriter ticks (and cursor stops) while paused; ticking resumes after the pause closes (before %d -> paused %d -> resumed %d)" % [tick_before_pause, tick_paused, tick_resumed])
	thud.call("clear_transient_messages")
	# Hotbar pulse / walkie flash stay visual-only: no gameplay cue ids from the UI.
	UIArt.reset_ui_sfx_stats()
	inv.slots = [{"id": "walkie_talkie", "count": 1}, {"id": "battery_pack", "count": 2}, null, null]
	fp.selected_slot = 1
	thud.call("_update_hotbar", fp)
	fp.walkie_charge = 64.0
	fp.walkie_on = true
	thud.call("_poll_state")
	await _frames(1)
	var keys_after: Dictionary = (UIArt.get_ui_sfx_stats() as Dictionary).get("counts", {}) as Dictionary
	var dup_ok: bool = keys_after.is_empty()
	for dup_id in ["item_pickup", "item_equip", "item_drop", "item_swap", "walkie_on", "walkie_off", "chest_lamp_on"]:
		if UIArt.ui_sfx_count(dup_id) != 0 or keys_after.has(dup_id):
			dup_ok = false
	for ch in thud.find_children("*", "AudioStreamPlayer", true, false):
		var nm_s: String = str(ch.name)
		if nm_s.contains("item_") or nm_s.contains("walkie_") or nm_s.contains("chest_lamp"):
			dup_ok = false
	_check(dup_ok, "M6.5 audio: HUD hotbar pulse / walkie chip flash triggers play no gameplay cues (item_pickup, item_equip, item_drop, walkie_on/off, chest_lamp_on stay at 0 and no such players exist)")
	var thud_dr: int = _drain_sfx_under(thud)
	await _frames(2)
	var thud_left: int = _count_audio_players_under(thud)
	gs.set("local_player", saved_lp)
	root.remove_child(fp)
	fp.free()
	root.remove_child(thud)
	thud.free()
	await _frames(2)
	_check(thud_dr >= 0 and thud_left == 0 and _block_count(gs) == 0, "M6.5 audio: HUD probe leaves 0 UI blocks and no orphan SFX players (%d drained)" % thud_dr)

	# --- 6) IntroCutscene typed lines: ui_typing_tick cadence + skip stops ticks immediately ---
	var ic_script: Script = load("res://scripts/ui/intro_cutscene.gd") as Script
	var ic: CanvasLayer = ic_script.new() as CanvasLayer
	ic.name = "M65AudioIntro"
	root.add_child(ic)
	await _frames(2)
	UIArt.reset_ui_sfx_stats()
	ic.set("fast_mode", false)
	ic.call("play_intro", false, true)
	var boot_wait: bool = await _poll_until(_intro_phase_is.bind(ic, "boot_commands"), 3.0, 0.02)
	await _wait(0.55)
	var ic_ticks1: int = UIArt.ui_sfx_count("ui_typing_tick")
	var ic_played1: Array = ic.call("get_played_sound_ids") as Array
	var ic_boot_ok: bool = ic_ticks1 >= 4 and ic_played1.has("boot_relay_click") and ic_played1.has("boot_fan_spinup") and not ic_played1.has("ui_typing_tick")
	_check(boot_wait and ic_boot_ok, "M6.5 audio: IntroCutscene typed boot commands tick through ui_typing_tick (%d ticks in 0.55 s) while the boot sound ids stay unchanged" % ic_ticks1)
	ic.call("skip")
	var ic_done: bool = await _poll_until(_intro_not_playing.bind(ic), 3.0, 0.02)
	var ic_ticks_after_skip: int = UIArt.ui_sfx_count("ui_typing_tick")
	await _wait(0.3)
	var ic_ticks_later: int = UIArt.ui_sfx_count("ui_typing_tick")
	_check(ic_done and ic_ticks_later == ic_ticks_after_skip and _count_audio_players_under(ic) == 0, "M6.5 audio: skipping the intro stops typewriter ticks immediately and frees every boot/UI player (%d -> %d ticks after 0.3 s, %d players left)" % [ic_ticks_after_skip, ic_ticks_later, _count_audio_players_under(ic)])
	root.remove_child(ic)
	ic.free()
	await _frames(2)

	# --- Cleanup: restore the profile snapshot ---
	if prof_had:
		var pf: FileAccess = FileAccess.open(prof_path, FileAccess.WRITE)
		if pf != null:
			pf.store_string(prof_backup)
			pf.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prof_path))
	if not prof_mem.is_empty():
		nm.set("profile", prof_mem.duplicate(true))
	UIArt.reset_ui_sfx_stats()
	await _frames(2)
	_check(_block_count(gs) == 0 and str(gs.get("phase")) == "menu" and not bool(nm.call("is_online")), "M6.5 audio: probe finished cleanly on the menu with 0 UI blocks and networking offline")


# ===========================================================================
# Dead spectate / squad reboot / dead-channel HUD overlay probe
# ===========================================================================

func _probe_death_spectate_ui() -> void:
	print("[test_ui_save] dead spectate + squad reboot + dead-channel HUD probe")
	var gs: Node = _autoload_node("GameSession")
	var vs: Node = _autoload_node("VoiceService")
	if gs == null:
		_check(false, "dead HUD: GameSession autoload required")
		return
	var saved_lp: Node = gs.get("local_player") as Node
	var saved_pending: bool = bool(gs.get("squad_respawn_pending")) if gs.get("squad_respawn_pending") != null else false
	var saved_remaining: float = float(gs.get("squad_respawn_remaining")) if gs.get("squad_respawn_remaining") != null else 0.0
	var old_ctx: Dictionary = {}
	if vs != null and vs.has_method("get_local_player_context"):
		old_ctx = (vs.call("get_local_player_context") as Dictionary).duplicate(true)

	var hud_script: Script = load("res://scripts/ui/hud.gd") as Script
	var thud: CanvasLayer = hud_script.new() as CanvasLayer
	thud.name = "DeadSpectateHUD"
	root.add_child(thud)
	await _frames(2)

	var fp := _FakeSpectatePlayer.new()
	fp.name = "DeadSpectatePlayer"
	fp.inventory = _FakeInventory.new()
	fp.inventory.slots = [{"id": "walkie_talkie", "count": 1}, null, null, null]
	fp.alive = true
	root.add_child(fp)
	gs.set("local_player", fp)
	thud.call("_poll_state")
	await _frames(1)

	var ov: Control = thud.get_node_or_null("HUDRoot/DeathOverlay") as Control
	var base_ui: Dictionary = thud.call("get_spectate_ui_state") as Dictionary
	_check(ov != null and not ov.visible and not bool(base_ui.get("visible", true)) and not bool(base_ui.get("spectating", true)), "dead HUD: overlay hidden + baseline diagnostics while alive (%s)" % str(base_ui))

	# Dead, spectating a living teammate.
	fp.alive = false
	fp.spectate_state_override = {"active": true, "spectating": true, "target_peer": 2, "target_name": "Dana", "target_count": 2, "targets": [2, 3]}
	thud.call("_poll_state")
	await _frames(1)
	var spec: Dictionary = thud.call("get_spectate_ui_state") as Dictionary
	var spec_txt: String = str(spec.get("spectate_text", ""))
	var sub_txt: String = str(spec.get("spectate_sub", ""))
	var chan_txt: String = str(spec.get("dead_channel_text", ""))
	var ov_txt: String = _collect_labels(ov)
	_check(bool(spec.get("visible", false)) and bool(spec.get("spectating", false)) and spec_txt == "SPECTATING  DANA  ·  UNIT 1 / 2" and sub_txt.contains("A / D or MOUSE WHEEL") and sub_txt.contains("MOUSE look") and sub_txt.contains("ESC field terminal") and ov_txt.contains("SPECTATING  DANA  ·  UNIT 1 / 2"),
		"dead HUD: overlay visible with SPECTATING <name> · UNIT 1 / 2 and clear controls (A/D or wheel switch, mouse look, Esc) (state=%s sub='%s')" % [str(spec), sub_txt])
	_check(chan_txt.contains("DEAD CHANNEL") and chan_txt.contains("SPEAK OR HOLD V") and chan_txt.contains("ONLY DEAD UNITS HEAR YOU") and ov_txt.contains("DEAD CHANNEL"),
		"dead HUD: dead-only voice channel line shown (speak or hold V; only dead units hear you) ('%s')" % chan_txt)
	_check(ov_txt.contains("UNIT LOST") and ov_txt.contains("CHASSIS OFFLINE") and ov_txt.contains("TELEMETRY ARCHIVED") and ov_txt.contains("AWAITING RECOVERY AT AIRLOCK") and ov_txt.contains("recorders still hear") and ov_txt.contains("Dead units' voices can still be used by the Mimic"),
		"dead HUD: unit-lost framing kept (UNIT LOST / CHASSIS OFFLINE / TELEMETRY ARCHIVED / AWAITING RECOVERY AT AIRLOCK / recorders still hear) (%s)" % ov_txt.substr(0, 180))
	var resp_off: Dictionary = thud.call("get_spectate_ui_state") as Dictionary
	_check(not bool(resp_off.get("respawn_visible", true)) and str(resp_off.get("respawn_text", "x")) == "", "dead HUD: emergency reboot line hidden when no squad reboot is pending (%s)" % str(resp_off))

	# Text formatting without an index: 3 targets, unknown current peer -> unit count suffix.
	fp.spectate_state_override = {"active": true, "spectating": true, "target_peer": 99, "target_name": "Kai", "target_count": 3, "targets": [2, 3, 4]}
	thud.call("_poll_state")
	await _frames(1)
	var spec_many: Dictionary = thud.call("get_spectate_ui_state") as Dictionary
	_check(str(spec_many.get("spectate_text", "")) == "SPECTATING  KAI  ·  3 UNITS", "dead HUD: spectate banner falls back to '<n> UNITS' when the current peer index is unknown (%s)" % str(spec_many.get("spectate_text", "")))

	# No living units left (all dead) -> waiting for squad reboot.
	fp.spectate_state_override = {"active": false, "spectating": false, "target_peer": 0, "target_name": "", "target_count": 0, "targets": []}
	thud.call("_poll_state")
	await _frames(1)
	var none: Dictionary = thud.call("get_spectate_ui_state") as Dictionary
	_check(str(none.get("spectate_text", "")) == "NO LIVING UNITS  ·  AWAITING EMERGENCY REBOOT" and str(none.get("spectate_sub", "")).contains("ESC field terminal") and not bool(none.get("spectating", true)),
		"dead HUD: all units dead -> NO LIVING UNITS · AWAITING EMERGENCY REBOOT with Esc-only hint (%s)" % str(none))

	# Squad reboot pending -> countdown line visible, formatting seconds.
	gs.set("squad_respawn_pending", true)
	gs.set("squad_respawn_remaining", 4.2)
	thud.call("_refresh_death_overlay_runtime", fp)
	await _frames(1)
	var resp: Dictionary = thud.call("get_spectate_ui_state") as Dictionary
	_check(bool(resp.get("respawn_visible", false)) and str(resp.get("respawn_text", "")) == "EMERGENCY REBOOT IN 5 s  ·  ALL UNITS REDEPLOY AT ENTRY",
		"dead HUD: pending emergency reboot shows countdown 'EMERGENCY REBOOT IN 5 s · ALL UNITS REDEPLOY AT ENTRY' (%s)" % str(resp))

	# Dead channel transmitting via VoiceService (dead context + dead PTT) changes the line colour/text.
	var dead_voice_ok: bool = true
	if vs != null and vs.has_method("set_local_player_context") and vs.has_method("set_dead_ptt") and vs.has_method("get_dead_voice_state"):
		vs.call("set_local_player_context", 1, Vector3.ZERO, false, false)
		vs.call("set_dead_ptt", true)
		thud.call("_refresh_death_overlay_runtime", fp)
		var tx: Dictionary = thud.call("get_spectate_ui_state") as Dictionary
		dead_voice_ok = bool(tx.get("dead_channel_transmitting", false)) and str(tx.get("dead_channel_text", "")) == "DEAD CHANNEL  ·  TRANSMITTING  ·  ONLY DEAD UNITS HEAR YOU"
		vs.call("set_dead_ptt", false)
		vs.call("set_local_player_context", int(old_ctx.get("peer_id", 1)), old_ctx.get("position", Vector3.ZERO), bool(old_ctx.get("alive", true)), bool(old_ctx.get("has_walkie", true)))
	_check(dead_voice_ok, "dead HUD: dead-channel line switches to TRANSMITTING while dead PTT / voice is active")

	# Revive -> overlay hides again, diagnostics cleared of visible state.
	gs.set("squad_respawn_pending", saved_pending)
	gs.set("squad_respawn_remaining", saved_remaining)
	fp.alive = true
	fp.spectate_state_override = {"active": false, "spectating": false, "target_peer": 0, "target_name": "", "target_count": 0, "targets": []}
	thud.call("_poll_state")
	await _frames(1)
	var revived: Dictionary = thud.call("get_spectate_ui_state") as Dictionary
	_check(ov != null and not ov.visible and not bool(revived.get("visible", true)) and not bool(revived.get("spectating", true)), "dead HUD: revive hides the overlay and clears spectating state (%s)" % str(revived))

	# Restore tree state.
	gs.set("squad_respawn_pending", saved_pending)
	gs.set("squad_respawn_remaining", saved_remaining)
	gs.set("local_player", saved_lp)
	root.remove_child(fp)
	fp.free()
	thud.queue_free()
	await _frames(2)
