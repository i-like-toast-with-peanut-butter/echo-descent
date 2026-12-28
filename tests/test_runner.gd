extends Node
## Headless verification runner. Runs inside the real project tree so autoloads work.
## Usage: godot --headless --path . res://tests/test_runner.tscn

var _passes: int = 0
var _failures: Array[String] = []
var _skip_network_tests: bool = false


func _ready() -> void:
	call_deferred("_run_all")


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passes += 1
		print("  [PASS] %s" % label)
	else:
		var msg := label if detail == "" else "%s — %s" % [label, detail]
		_failures.append(msg)
		print("  [FAIL] %s" % msg)


func _section(title: String) -> void:
	print("\n== %s ==" % title)


func _run_all() -> void:
	print("=== Echo Descent test runner ===")
	await get_tree().process_frame
	_test_guardrails()
	_test_scripts_load()
	_test_wav_utils()
	_test_audio_bus_layout()
	_test_items_and_inventory()
	_test_audio_splicer()
	_test_facility_generator()
	_test_bestiary()
	_test_art_pack()
	_test_save_manager()
	_test_autoload_contracts()
	_test_domain_helpers()
	_test_settings_suite()
	print("\n=== RESULT: %d passed, %d failed ===" % [_passes, _failures.size()])
	if not _failures.is_empty():
		for f in _failures:
			print("  FAILED: %s" % f)
		print("TESTS FAILED")
		get_tree().quit(1)
	else:
		print("ALL TESTS PASSED")
		get_tree().quit(0)


# ---------------------------------------------------------------------------

func _test_guardrails() -> void:
	_section("Guardrails / project")
	_check("GameConfig.RPC_CHUNK_BYTES <= 16384", GameConfig.RPC_CHUNK_BYTES <= 16384)
	_check("Max players is 8", GameConfig.MAX_PLAYERS == 8)
	_check("VOIP sample rate 16000", GameConfig.VOIP_SAMPLE_RATE == 16000)
	_check("VOIP frame = 320 samples (20 ms)", GameConfig.VOIP_FRAME_SAMPLES == 320)
	_check("VOIP max distance shared default", is_equal_approx(VoiceService.voip_max_distance, GameConfig.VOIP_MAX_DISTANCE))
	var scenes := ["res://scenes/main_menu.tscn", "res://scenes/hub.tscn", "res://scenes/facility.tscn", "res://scenes/airlock.tscn", "res://scenes/player.tscn"]
	for path in scenes:
		_check("Scene exists: %s" % path.get_file(), FileAccess.file_exists(path))
		if FileAccess.file_exists(path):
			var text := FileAccess.get_file_as_string(path)
			_check("Scene minimal/no uid: %s" % path.get_file(), text.find("uid=") == -1 and text.find("format=3") != -1)
	var required_inputs := ["move_forward", "move_back", "move_left", "move_right", "sprint", "crouch", "flashlight", "interact", "use_item", "drop_item", "slot_1", "slot_2", "slot_3", "slot_4", "radio_transmit", "pause"]
	for action in required_inputs:
		_check("InputMap action: %s" % action, InputMap.has_action(action) and InputMap.action_get_events(action).size() > 0)


func _collect_gd_files(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir() and name.ends_with(".gd"):
			out.append(dir_path.path_join(name))
		elif dir.current_is_dir() and not name.begins_with("."):
			_collect_gd_files(dir_path.path_join(name), out)
		name = dir.get_next()
	dir.list_dir_end()


func _test_scripts_load() -> void:
	_section("Script loading (project scripts)")
	var files: Array[String] = []
	_collect_gd_files("res://scripts", files)
	files.sort()
	_check("scripts directory has >= 20 scripts", files.size() >= 20, "found %d" % files.size())
	for path in files:
		var res = load(path)
		_check("loads: %s" % path.trim_prefix("res://"), res != null)


func _test_wav_utils() -> void:
	_section("WavUtils")
	if not ResourceLoader.exists("res://scripts/util/wav_utils.gd"):
		_check("WavUtils exists", false)
		return
	var rate := 16000
	var samples := PackedFloat32Array()
	for i in range(rate / 2):
		samples.append(sin(TAU * 440.0 * float(i) / float(rate)) * 0.5)
	var wav: PackedByteArray = WavUtils.encode_wav_16k_mono(samples)
	_check("WAV RIFF header", wav.size() > 44 and wav.slice(0, 4).get_string_from_ascii() == "RIFF")
	_check("WAV size ≈ 0.5 s @ 32 KB/s", wav.size() >= 16000 - 100 and wav.size() <= 16100, "size=%d" % wav.size())
	var dec: Dictionary = WavUtils.decode_wav(wav)
	_check("Decode ok", bool(dec.get("ok", false)))
	_check("Decode sample rate 16000", int(dec.get("sample_rate", 0)) == 16000)
	var decoded_samples: PackedFloat32Array = dec.get("samples", PackedFloat32Array())
	_check("Decode length 8000", decoded_samples.size() == 8000, "len=%d" % decoded_samples.size())
	var bad: Dictionary = WavUtils.decode_wav(PackedByteArray([1, 2, 3, 4, 5]))
	_check("Malformed WAV rejected safely", not bool(bad.get("ok", true)))
	var short_data: PackedFloat32Array = WavUtils.resample_mono(PackedFloat32Array([0.0, 1.0, 0.0, -1.0]), 8000, 16000)
	_check("Resample 8k->16k doubles length", short_data.size() == 8, "len=%d" % short_data.size())
	var s16: PackedByteArray = WavUtils.float_to_s16(PackedFloat32Array([0.0, 0.5, -0.5, 1.0, -1.0]))
	var back: PackedFloat32Array = WavUtils.s16_to_float(s16)
	_check("PCM16 roundtrip length", back.size() == 5)
	_check("PCM16 roundtrip values", absf(back[1] - 0.5) < 0.001 and absf(back[3] - 0.999) < 0.01)


func _test_audio_bus_layout() -> void:
	_section("Audio bus layout (default_bus_layout.tres)")
	_check("default_bus_layout.tres exists", ResourceLoader.exists("res://default_bus_layout.tres"))
	var layout: Resource = load("res://default_bus_layout.tres") if ResourceLoader.exists("res://default_bus_layout.tres") else null
	_check("default bus layout loads as AudioBusLayout", layout is AudioBusLayout)
	_check("project setting points at the bus layout", str(ProjectSettings.get_setting("audio/buses/default_bus_layout", "")) == "res://default_bus_layout.tres")
	var limiter_ok := false
	for e in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, e) is AudioEffectLimiter:
			limiter_ok = true
	_check("Master bus carries a limiter", limiter_ok)
	_check("Master bus index 0", AudioServer.get_bus_index("Master") == 0)
	var expected_sends := {
		"Music": "Master", "Ambience": "Master", "SFX": "Master", "UI": "Master",
		"Voice": "Master", "VOIP": "Voice", "Radio": "Voice",
	}
	for bus_name in expected_sends.keys():
		var idx: int = AudioServer.get_bus_index(str(bus_name))
		_check("audio bus exists: %s" % str(bus_name), idx != -1)
		if idx != -1:
			_check("audio bus %s routes to %s" % [str(bus_name), str(expected_sends[bus_name])], AudioServer.get_bus_send(idx) == str(expected_sends[bus_name]), "send=%s" % AudioServer.get_bus_send(idx))


func _test_items_and_inventory() -> void:
	_section("ItemDatabase / InventoryComponent")
	if not ResourceLoader.exists("res://scripts/items/item_database.gd") or not ResourceLoader.exists("res://scripts/player/inventory_component.gd"):
		_check("Gameplay item scripts exist", false)
		return
	var ids: PackedStringArray = ItemDatabase.item_ids()
	_check("Handheld flashlight item removed", not ids.has("flashlight"))
	for id in ["walkie_talkie", "battery_pack", "power_cell", "keycard", "stun_baton", "motion_sensor", "research_data", "scrap"]:
		_check("Item defined: %s" % id, ids.has(id))
		var item: Dictionary = ItemDatabase.get_item(id)
		_check("Item fields: %s" % id, item.has("name") and item.has("description") and item.has("color") and item.has("usable"))
	_check("ItemDatabase has 8 active items", ids.size() == 8, "count=%d" % ids.size())
	var inv: InventoryComponent = InventoryComponent.new()
	add_child(inv)
	_check("Empty inventory can add stun baton", inv.add_item("stun_baton", 1) == 0)
	_check("Second unstackable stun baton takes next slot", inv.add_item("stun_baton", 1) == 0 and inv.count_item("stun_baton") == 2)
	_check("Battery packs overflow into both free slots", inv.add_item("battery_pack", 5) == 0 and inv.count_item("battery_pack") == 5, "leftover should be 0, count 5")
	_check("Inventory full rejects power cell", inv.add_item("power_cell", 1) == 1)
	var snapshot: Array = inv.to_array()
	_check("Snapshot has 4 slots", snapshot.size() == 4)
	var inv2: InventoryComponent = InventoryComponent.new()
	add_child(inv2)
	inv2.from_array(snapshot)
	_check("Inventory restore roundtrip", inv2.count_item("stun_baton") == 2 and inv2.count_item("battery_pack") == 5)
	_check("Remove stack item", inv2.remove_item("battery_pack", 2) == 2 and inv2.count_item("battery_pack") == 3)
	inv.queue_free()
	inv2.queue_free()


func _test_audio_splicer() -> void:
	_section("AudioSplicer")
	if not ResourceLoader.exists("res://scripts/voice/audio_splicer.gd"):
		_check("AudioSplicer exists", false)
		return
	var samples := PackedFloat32Array()
	for i in range(16000):
		samples.append(sin(TAU * 220.0 * float(i) / 16000.0) * 0.4)
	var clips: Array = [{
		"clip_id": "clip_test_1",
		"uuid": "u1",
		"sample_rate": 16000,
		"samples": samples,
		"text": "help me i found the power cells come here",
		"segments": [{"start": 0.0, "end": 1.0, "text": "help me i found the power cells come here"}],
	}]
	var exact: Dictionary = AudioSplicer.compose("Help me, I found the power cells! Come here.", clips)
	_check("Full-line match reuses clip", bool(exact.get("ok", false)) and str(exact.get("full_clip_id", "")) == "clip_test_1")
	var spliced: Dictionary = AudioSplicer.compose("help me come here", clips)
	_check("Word splice succeeds", bool(spliced.get("ok", false)))
	var out_samples: PackedFloat32Array = spliced.get("samples", PackedFloat32Array())
	_check("Word splice produces samples", out_samples.size() > 1000, "len=%d" % out_samples.size())
	var coverage: float = float(spliced.get("coverage", 0.0))
	_check("Word splice coverage 1.0", coverage >= 0.99, "coverage=%.2f" % coverage)
	var miss: Dictionary = AudioSplicer.compose("xylophone zebra", clips)
	_check("No match yields low coverage", not bool(miss.get("ok", true)))


func _test_facility_generator() -> void:
	_section("FacilityGenerator determinism & scaling")
	if not ResourceLoader.exists("res://scripts/level/facility_generator.gd"):
		_check("FacilityGenerator exists", false)
		return
	var gen = load("res://scripts/level/facility_generator.gd").new()
	var plan_a: Dictionary = gen.generate(4242, 3)
	var plan_b: Dictionary = gen.generate(4242, 3)
	_check("Deterministic plan for same seed/floor", JSON.stringify(plan_a) == JSON.stringify(plan_b))
	var plan_c: Dictionary = gen.generate(4243, 3)
	_check("Different seed changes plan", JSON.stringify(plan_a) != JSON.stringify(plan_c))
	for floor_num in [1, 2, 5, 10, 20]:
		var plan: Dictionary = gen.generate(1337 + floor_num, floor_num)
		var rooms: Array = plan.get("rooms", [])
		var expected_rooms: int = clampi(6 + floor_num * 2, 6, 20)
		_check("Floor %d room count = %d" % [floor_num, expected_rooms], rooms.size() == expected_rooms, "got %d" % rooms.size())
		var required: int = int(plan.get("power_cells_required", 0))
		_check("Floor %d power cells required in 2..4" % floor_num, required >= 2 and required <= 4, "got %d" % required)
		var power_cells := 0
		var loot: Array = plan.get("loot", [])
		for l in loot:
			var ld: Dictionary = l
			if str(ld.get("item_id", "")) == "power_cell":
				power_cells += 1
		_check("Floor %d spawns exactly %d power cells" % [floor_num, required], power_cells == required, "got %d" % power_cells)
		var enemies: Array = plan.get("enemies", [])
		var kinds := {}
		for e in enemies:
			var ed: Dictionary = e
			kinds[str(ed.get("kind", ""))] = true
		_check("Floor %d has Mimic/Listener/Lurker/Watcher/Gloam" % floor_num, kinds.has("mimic") and kinds.has("listener") and kinds.has("lurker") and kinds.has("watcher") and kinds.has("gloam"))
		var expected_enemies: int = clampi(5 + floor_num / 2, 5, 10)
		_check("Floor %d enemy count = %d" % [floor_num, expected_enemies], enemies.size() == expected_enemies, "got %d" % enemies.size())
		var traps: Array = plan.get("traps", [])
		var trap_kinds := {}
		for t in traps:
			var td: Dictionary = t
			trap_kinds[str(td.get("kind", ""))] = int(trap_kinds.get(str(td.get("kind", "")), 0)) + 1
		_check("Floor %d has all three trap kinds" % floor_num, trap_kinds.has("blast_door") and trap_kinds.has("tripwire") and trap_kinds.has("vent"))
		_check("Floor %d blast doors <= 2, tripwires <= 4, vents <= 4" % floor_num, int(trap_kinds.get("blast_door", 0)) <= 2 and int(trap_kinds.get("tripwire", 0)) <= 4 and int(trap_kinds.get("vent", 0)) <= 4)
		var consoles: Array = plan.get("console_rooms", [])
		_check("Floor %d two distinct console rooms" % floor_num, consoles.size() == 2 and int(consoles[0]) != int(consoles[1]))


func _test_bestiary() -> void:
	_section("Bestiary auto-discovery")
	if not ResourceLoader.exists("res://scripts/ui/bestiary.gd"):
		_check("Bestiary exists", false)
		return
	var entries: Array = Bestiary.scan_entries()
	_check("Bestiary finds >= 8 entries", entries.size() >= 8, "found %d" % entries.size())
	var names: Array[String] = []
	var enemy_count := 0
	var trap_count := 0
	for e in entries:
		var ed: Dictionary = e
		names.append(str(ed.get("name", "")))
		if str(ed.get("category", "")) == "enemy":
			enemy_count += 1
		elif str(ed.get("category", "")) == "trap":
			trap_count += 1
		_check("Entry '%s' has lore + tips" % str(ed.get("name", "?")), str(ed.get("lore", "")).length() > 20 and (ed.get("survival_tips", []) as Array).size() >= 1)
	_check("Bestiary covers 5 enemies", enemy_count >= 5, "count=%d" % enemy_count)
	_check("Bestiary covers 3 traps", trap_count >= 3, "count=%d" % trap_count)
	var joined := ", ".join(names)
	_check("Bestiary contains Mimic/Listener/Lurker/Watcher/Gloam/Tripwire/Vent/Blast", joined.find("Mimic") != -1 and joined.find("Listener") != -1 and joined.find("Lurker") != -1 and joined.find("Watcher") != -1 and joined.find("Gloam") != -1 and joined.find("Laser") != -1 and joined.find("Gas") != -1 and joined.find("Blast") != -1, joined)


func _test_art_pack() -> void:
	_section("Blender art pack (tests/test_art.gd)")
	if not ResourceLoader.exists("res://tests/test_art.gd"):
		_check("tests/test_art.gd exists", false)
		return
	var helper = load("res://tests/test_art.gd")
	var result: Dictionary = helper.run_all()
	var art_passed: int = int(result.get("passed", 0))
	var art_failed: int = int(result.get("failed", 0))
	_check("Art pack test suite executed", art_passed > 0, "passed=%d failed=%d" % [art_passed, art_failed])
	_check("Art pack test suite has zero failures", art_failed == 0, "passed=%d failed=%d" % [art_passed, art_failed])
	if art_failed > 0:
		var fails: Array = helper.run_all_failures()
		for i in range(mini(fails.size(), 12)):
			print("    art failure: %s" % str(fails[i]))


func _test_save_manager() -> void:
	_section("SaveManager")
	var path: String = SaveManager.slot_path(3)
	var backup := ""
	var had_backup := FileAccess.file_exists(path)
	if had_backup:
		backup = FileAccess.get_file_as_string(path)
	var state := {
		"version": 1, "seed": 98765, "floor_depth": 4, "active_slot": 3,
		"research": 123, "scrap": 17, "upgrades": {"suit_plating": 1},
		"core_awarded_floor": 4, "saved_at": "2026-01-01T00:00:00",
		"players": {"uuid-test": {"peer_id": 1, "name": "Tester", "inventory": [{"id": "walkie_talkie", "count": 1}, null, null, null], "health": 75.0, "battery": 40.0}},
	}
	_check("Save slot 3", SaveManager.save_run(3, state))
	_check("has_save(3)", SaveManager.has_save(3))
	var loaded: Dictionary = SaveManager.load_run(3)
	_check("Loaded seed matches", int(loaded.get("seed", 0)) == 98765)
	_check("Loaded nested inventory preserved", str(loaded.get("players", {}).get("uuid-test", {}).get("name", "")) == "Tester")
	var listing: Array = SaveManager.list_saves()
	var found_slot3 := false
	for item in listing:
		var d: Dictionary = item
		if int(d.get("slot", 0)) == 3 and bool(d.get("exists", false)):
			found_slot3 = true
			_check("Save listing metadata floor", int(d.get("floor_depth", 0)) == 4)
	_check("list_saves includes slot 3", found_slot3)
	_check("Reject invalid slot 0", not SaveManager.save_run(0, state))
	_check("Reject invalid slot 9", not SaveManager.save_run(9, state))
	# Corrupt file is handled safely.
	var abs_path := ProjectSettings.globalize_path(path)
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f != null:
		f.store_string("{ not valid json !!")
		f.close()
	var corrupt: Dictionary = SaveManager.load_run(3)
	_check("Corrupt save returns empty dict", corrupt.is_empty())
	_check("delete_save(3)", SaveManager.delete_save(3))
	_check("Slot 3 gone after delete", not SaveManager.has_save(3))
	# Restore any pre-existing backup.
	if had_backup:
		var f2 := FileAccess.open(abs_path, FileAccess.WRITE)
		if f2 != null:
			f2.store_string(backup)
			f2.close()
	else:
		DirAccess.remove_absolute(abs_path)


func _test_autoload_contracts() -> void:
	_section("Autoload API contracts")
	var nm_methods := ["host_game", "join_game", "leave_game", "is_host", "is_online", "get_local_peer_id", "get_local_info", "get_players", "get_player", "update_profile", "set_player_alive", "get_core_data", "add_core_data", "spend_core_data", "get_meta_upgrades", "get_meta_upgrade_def", "get_meta_upgrade_defs", "purchase_meta_upgrade", "get_meta_bonuses"]
	for m in nm_methods:
		_check("NetworkManager.%s" % m, NetworkManager.has_method(m))
	_check("NetworkManager has profile dict", typeof(NetworkManager.profile) == TYPE_DICTIONARY)
	if typeof(NetworkManager.profile) == TYPE_DICTIONARY:
		var prof: Dictionary = NetworkManager.profile
		_check("Profile has persistent uuid", str(prof.get("uuid", "")).length() >= 8)
		_check("Profile has suit/visor", prof.has("suit_color") and prof.has("visor"))
	var vs_methods := ["refresh_input_devices", "set_input_device", "is_radio_transmitting", "set_local_player_context", "start_calibration", "cancel_calibration", "report_noise", "request_radio_transmit", "play_radio_clip", "play_spatial_clip_from_node"]
	for m in vs_methods:
		_check("VoiceService.%s" % m, VoiceService.has_method(m))
	var vp_methods := ["get_local_uuid", "get_manifests", "get_all_clips", "get_clips_for_uuid", "get_clip_meta", "get_clip_path", "get_clip_bytes", "get_clip_samples", "get_decoded_clips_for_uuid", "is_host", "add_local_clip", "register_calibration_clip", "submit_live_snippet", "stage_harvest_clip", "flush_pending_harvest", "begin_airlock_harvest", "get_pending_count", "host_add_generated_clip", "apply_transcript"]
	for m in vp_methods:
		_check("VoicePool.%s" % m, VoicePool.has_method(m))
	var ai_methods := ["load_settings", "get_settings", "save_settings", "reset_settings", "is_whisper_configured", "is_llm_configured", "queue_transcription", "ingest_live_snippet", "request_director_action", "get_last_action"]
	for m in ai_methods:
		_check("AIDirector.%s" % m, AIDirector.has_method(m))
	var settings: Dictionary = AIDirector.get_settings()
	_check("AIDirector default tts_url local 8000", str(AIDirector.DEFAULT_SETTINGS.get("tts_url", "")) == "http://127.0.0.1:8000")
	_check("AIDirector default llm_model configured", str(settings.get("llm_model", "")) != "")
	var gs_methods := ["host_fresh_lobby", "host_start_descent", "host_load_saved_run", "host_return_to_menu", "client_return_to_menu", "facility_request_airlock", "host_next_floor", "host_force_descent", "request_ready_toggle", "request_host_override", "get_airlock_status", "is_local_ready", "add_run_currency", "get_vending_offerings", "request_purchase", "get_upgrade_bonuses", "register_scene", "grant_item_to_peer", "report_player_state", "get_cached_state", "notify_all", "net_show_subtitle", "push_ui_block", "pop_ui_block", "is_ui_blocked", "post_notification"]
	for m in gs_methods:
		_check("GameSession.%s" % m, GameSession.has_method(m))
	_check("Vending has 5 offers", GameSession.get_vending_offerings().size() == 5)
	# Economy local helpers
	var upg_before: Dictionary = GameSession.get_upgrade_bonuses()
	_check("Upgrade bonuses keys", upg_before.has("max_health_add") and upg_before.has("battery_mult"))
	# Headless audio safety
	_check("VoiceService headless-safe state", typeof(VoiceService.mic_available) == TYPE_BOOL)


func _test_domain_helpers() -> void:
	_section("Domain helper tests (tests/test_*.gd)")
	var helper_paths := ["res://tests/test_net.gd", "res://tests/test_gameplay.gd", "res://tests/test_level.gd", "res://tests/test_enemies.gd", "res://tests/test_voice.gd", "res://tests/test_ui_save.gd", "res://tests/test_art.gd"]
	for path in helper_paths:
		_check("Domain helper exists: %s" % path.get_file(), FileAccess.file_exists(path))


func _test_settings_suite() -> void:
	_section("Settings manager / menu suite (tests/test_settings.gd)")
	if not ResourceLoader.exists("res://tests/test_settings.gd"):
		_check("tests/test_settings.gd exists", false)
		return
	var helper: Variant = load("res://tests/test_settings.gd").new()
	var ok: bool = bool(helper.call("run_all"))
	var failures: Array = helper.call("get_failures") as Array if helper.has_method("get_failures") else []
	if helper is Object:
		(helper as Object).free()
	_check("Settings suite executed", true)
	_check("Settings suite has zero failures", ok and failures.is_empty(), "failures=%d" % failures.size())
	if not failures.is_empty():
		for i in range(mini(failures.size(), 12)):
			print("    settings failure: %s" % str(failures[i]))
