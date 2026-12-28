extends SceneTree
## Settings / audio-mixer / input preferences tests.
## Standalone:  godot --headless --path . -s res://tests/test_settings.gd
## Callable:    load("res://tests/test_settings.gd").new().run_all() -> bool   (sync suite)
##
## Covers SettingsManager (contract, defaults, clamping, live bus dB application, VoiceService
## microphone sync, persistence, corrupt/out-of-range config handling, directory creation),
## SettingsMenu (sliders, value labels, live apply + save, refresh without feedback, reset,
## close signal, close-button visibility, missing-manager fallback), PauseMenu (SETTINGS inset
## toggle, mutual exclusion with CONTROLS, open_menu reset, UI blocks) and MainMenu (AUDIO &
## INPUT SETTINGS overlay, z-order, mouse capture, CLOSE/Esc, busy-state safety).
##
## The user's real settings.cfg, SettingsManager values and VoiceService mic properties are
## snapshotted and restored afterwards; every test write goes to temp user:// files that are
## removed at the end.

const VOLUME_BUSES := ["Master", "Music", "Ambience", "SFX", "Voice", "UI"]
const BUS_KEYS := {
	"Master": "master_volume", "Music": "music_volume", "Ambience": "ambience_volume",
	"SFX": "sfx_volume", "Voice": "voice_volume", "UI": "ui_volume",
}
const SLIDER_NAMES := [
	"MasterSlider", "MusicSlider", "AmbienceSlider", "SfxSlider", "VoiceSlider", "UiSlider",
	"MicLevelSlider", "MicSensitivitySlider", "MouseSensitivitySlider",
]
const VALUE_LABEL_NAMES := [
	"MasterValueLabel", "MusicValueLabel", "AmbienceValueLabel", "SfxValueLabel", "VoiceValueLabel",
	"UiValueLabel", "MicLevelValueLabel", "MicSensitivityValueLabel", "MouseSensitivityValueLabel",
]

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []

var _root: Window = null
var _sm: Node = null
var _vs: Node = null
var _gs: Node = null
var _sm_was_autoload: bool = false
var _tmp_prefix: String = ""
var _events: Array = []
var _events_connected: bool = false
var _orig_path: String = ""
var _orig_values: Dictionary = {}
var _orig_vad: float = -38.0
var _orig_had_gain: bool = false
var _orig_gain: Variant = null
var _cleanup_paths: Array[String] = []
var _cleanup_dirs: Array[String] = []


func _initialize() -> void:
	# In standalone `-s` mode the root window enters the tree on the first frame; wait for it
	# so added nodes receive _ready() and autoload children can resolve each other.
	await process_frame
	var ok: bool = run_all()
	# Let UI click one-shots finish and free before quitting (avoids exit leak warnings).
	await process_frame
	await create_timer(0.25).timeout
	await process_frame
	print("")
	print("test_settings: %d passed, %d failed" % [_passed, _failed])
	for msg in _failures:
		print("  FAILED: %s" % msg)
	quit(0 if ok else 1)


## Synchronous suite; safe to call from tests/test_runner.gd (uses the active SceneTree root).
func run_all() -> bool:
	_passed = 0
	_failed = 0
	_failures.clear()
	_events.clear()
	_cleanup_paths.clear()
	_cleanup_dirs.clear()
	if not _setup():
		_teardown()
		return false
	_test_contract()
	_test_defaults_and_bus_apply()
	_test_clamping_and_signals()
	_test_voice_service_sync()
	_test_persistence()
	_test_settings_menu()
	_test_pause_menu()
	_test_main_menu()
	_teardown()
	print("[test_settings] %d passed, %d failed" % [_passed, _failed])
	return _failed == 0


func get_failures() -> Array[String]:
	return _failures.duplicate()


# ===========================================================================
# Harness
# ===========================================================================

func _section(title: String) -> void:
	print("\n== %s ==" % title)


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % label)
	else:
		_failed += 1
		_failures.append(label)
		print("  [FAIL] %s" % label)


func _tree_root() -> Window:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root
	return null


func _tmp(tag: String) -> String:
	return "%s_%s.cfg" % [_tmp_prefix, tag]


func _track(path: String) -> void:
	if not _cleanup_paths.has(path):
		_cleanup_paths.append(path)


func _remove_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _has_prop(obj: Object, prop_name: String) -> bool:
	if obj == null:
		return false
	for p in obj.get_property_list():
		if typeof(p) == TYPE_DICTIONARY and str((p as Dictionary).get("name", "")) == prop_name:
			return true
	return false


func _on_setting_changed(key: String, value: Variant) -> void:
	_events.append([key, value])


func _setup() -> bool:
	_root = _tree_root()
	if _root == null:
		_check(false, "SceneTree root available")
		return false
	_gs = _root.get_node_or_null("GameSession")
	_vs = _root.get_node_or_null("VoiceService")
	var existing: Node = _root.get_node_or_null("SettingsManager")
	_sm_was_autoload = existing != null
	_sm = existing
	if _sm == null:
		var mgr_script: Script = load("res://scripts/autoload/settings_manager.gd") as Script
		if mgr_script == null:
			_check(false, "settings_manager.gd loads")
			return false
		_sm = mgr_script.new() as Node
		_sm.name = "SettingsManager"
		_root.add_child(_sm)
	if _sm == null:
		_check(false, "SettingsManager instance available")
		return false
	if not _sm.has_method("get_settings_snapshot"):
		_check(false, "SettingsManager exposes the settings API")
		return false
	_orig_path = str(_sm.get("settings_path"))
	_orig_values = _read_values()
	if _vs != null:
		if _has_prop(_vs, "vad_threshold_db"):
			_orig_vad = float(_vs.get("vad_threshold_db"))
		_orig_had_gain = _has_prop(_vs, "mic_input_gain_db")
		if _orig_had_gain:
			_orig_gain = _vs.get("mic_input_gain_db")
	if not _sm.is_connected("settings_changed", Callable(self, "_on_setting_changed")):
		_sm.connect("settings_changed", Callable(self, "_on_setting_changed"))
		_events_connected = true
	_tmp_prefix = "user://_test_settings_%d" % OS.get_process_id()
	for tag in ["defaults", "roundtrip", "copy", "missing", "bad", "corrupt", "menu", "pause", "main"]:
		_remove_if_exists(_tmp(tag))
	_remove_if_exists(_tmp_prefix + "_nested/sub/settings.cfg")
	return true


func _teardown() -> void:
	if _sm != null and is_instance_valid(_sm):
		# Restore original values while settings_path still points at a temp file, then put
		# the original path back and re-apply (never writes the user's real settings.cfg).
		if not _orig_values.is_empty():
			_restore_values(_orig_values)
		_sm.set("settings_path", _orig_path)
		_sm.call("apply_all")
		if _events_connected and _sm.is_connected("settings_changed", Callable(self, "_on_setting_changed")):
			_sm.disconnect("settings_changed", Callable(self, "_on_setting_changed"))
			_events_connected = false
		if not _sm_was_autoload:
			var parent: Node = _sm.get_parent()
			if parent != null:
				parent.remove_child(_sm)
			_sm.free()
		_sm = null
	if _vs != null and is_instance_valid(_vs):
		if _has_prop(_vs, "vad_threshold_db"):
			_vs.set("vad_threshold_db", _orig_vad)
		if _orig_had_gain and _has_prop(_vs, "mic_input_gain_db"):
			_vs.set("mic_input_gain_db", _orig_gain)
	for path in _cleanup_paths:
		_remove_if_exists(path)
		_remove_if_exists(path + ".tmp")
	for tag in ["defaults", "roundtrip", "copy", "missing", "bad", "corrupt", "menu", "pause", "main"]:
		_remove_if_exists(_tmp(tag))
	if _tmp_prefix != "":
		_remove_if_exists(_tmp_prefix + "_nested/sub/settings.cfg")
		var dirs: Array[String] = _cleanup_dirs.duplicate()
		dirs.append(_tmp_prefix + "_nested/sub")
		dirs.append(_tmp_prefix + "_nested")
		dirs.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
		var removed: Dictionary = {}
		for d in dirs:
			if removed.has(d):
				continue
			removed[d] = true
			var gp: String = ProjectSettings.globalize_path(d)
			if DirAccess.dir_exists_absolute(gp):
				DirAccess.remove_absolute(gp)
	_cleanup_paths.clear()
	_cleanup_dirs.clear()
	_events.clear()


func _read_values() -> Dictionary:
	var v: Dictionary = {}
	for bus_v in VOLUME_BUSES:
		var bus: String = str(bus_v)
		v[BUS_KEYS[bus]] = float(_sm.call("get_volume", bus))
	v["mic_input_gain_db"] = float(_sm.call("get_mic_input_gain_db"))
	v["mic_sensitivity_db"] = float(_sm.call("get_mic_sensitivity_db"))
	v["mouse_sensitivity"] = float(_sm.call("get_mouse_sensitivity"))
	return v


func _restore_values(vals: Dictionary) -> void:
	for bus_v in VOLUME_BUSES:
		var bus: String = str(bus_v)
		var key: String = str(BUS_KEYS[bus])
		if vals.has(key):
			_sm.call("set_volume", bus, float(vals[key]))
	if vals.has("mic_input_gain_db"):
		_sm.call("set_mic_input_gain_db", float(vals["mic_input_gain_db"]))
	if vals.has("mic_sensitivity_db"):
		_sm.call("set_mic_sensitivity_db", float(vals["mic_sensitivity_db"]))
	if vals.has("mouse_sensitivity"):
		_sm.call("set_mouse_sensitivity", float(vals["mouse_sensitivity"]))


func _ui_block_count() -> int:
	if _gs == null or not is_instance_valid(_gs):
		return -1
	var v: Variant = _gs.get("_ui_block_count")
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return int(v)
	return -1


func _label_text(ui: Node, label_name: String) -> String:
	var l: Label = ui.find_child(label_name, true, false) as Label
	return l.text if l != null else "<missing>"


func _close_enough(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps


# ===========================================================================
# SettingsManager
# ===========================================================================

func _test_contract() -> void:
	_section("SettingsManager contract & autoload")
	_check(_sm_was_autoload, "SettingsManager autoload is registered under /root")
	var proj: String = FileAccess.get_file_as_string("res://project.godot")
	var vs_line: String = "VoiceService=\"*res://scripts/autoload/voice_service.gd\""
	var sm_line: String = "SettingsManager=\"*res://scripts/autoload/settings_manager.gd\""
	var vs_pos: int = proj.find(vs_line)
	var sm_pos: int = proj.find(sm_line)
	var between: String = ""
	if vs_pos >= 0 and sm_pos > vs_pos:
		between = proj.substr(vs_pos + vs_line.length(), sm_pos - (vs_pos + vs_line.length())).strip_edges()
	_check(sm_pos >= 0 and vs_pos >= 0 and sm_pos > vs_pos and between == "", "project.godot registers SettingsManager directly after VoiceService")

	var methods := [
		"set_volume", "get_volume", "set_mic_input_gain_db", "get_mic_input_gain_db",
		"set_mic_sensitivity_db", "get_mic_sensitivity_db", "set_mouse_sensitivity",
		"get_mouse_sensitivity", "apply_all", "reset_defaults", "get_settings_snapshot",
		"load_settings", "save_settings",
	]
	for m_v in methods:
		var m: String = str(m_v)
		_check(_sm.has_method(m), "SettingsManager.%s() exists" % m)
	_check(_sm.has_signal("settings_changed"), "SettingsManager has the settings_changed signal")

	var script: Script = _sm.get_script() as Script
	var consts: Dictionary = script.get_script_constant_map() if script != null else {}
	_check(str(consts.get("SETTINGS_PATH", "")) == "user://settings.cfg", "SETTINGS_PATH is user://settings.cfg")
	_check(consts.get("AUDIO_BUSES", []) == VOLUME_BUSES, "AUDIO_BUSES = Master/Music/Ambience/SFX/Voice/UI")
	_check(float(consts.get("VOLUME_MIN", -1.0)) == 0.0 and float(consts.get("VOLUME_MAX", -1.0)) == 1.0 and float(consts.get("VOLUME_DEFAULT", -1.0)) == 1.0, "volume range 0.0..1.0, default 1.0")
	_check(float(consts.get("MIC_INPUT_GAIN_MIN_DB", 0.0)) == -24.0 and float(consts.get("MIC_INPUT_GAIN_MAX_DB", 0.0)) == 24.0 and float(consts.get("MIC_INPUT_GAIN_DEFAULT_DB", -1.0)) == 0.0, "mic input gain range -24..+24 dB, default 0.0")
	_check(float(consts.get("MIC_SENSITIVITY_MIN_DB", 0.0)) == -70.0 and float(consts.get("MIC_SENSITIVITY_MAX_DB", 0.0)) == -20.0 and float(consts.get("MIC_SENSITIVITY_DEFAULT_DB", 0.0)) == -38.0, "mic sensitivity range -70..-20 dB, default -38.0")
	_check(float(consts.get("MOUSE_SENSITIVITY_MIN", 0.0)) == 0.25 and float(consts.get("MOUSE_SENSITIVITY_MAX", 0.0)) == 3.0 and float(consts.get("MOUSE_SENSITIVITY_DEFAULT", 0.0)) == 1.0, "mouse sensitivity range 0.25..3.0, default 1.0")
	for bus_v in VOLUME_BUSES:
		var bus: String = str(bus_v)
		_check(AudioServer.get_bus_index(bus) >= 0, "AudioServer bus exists: %s" % bus)


func _test_defaults_and_bus_apply() -> void:
	_section("Defaults, live bus dB application, snapshot")
	var p: String = _tmp("defaults")
	_track(p)
	_remove_if_exists(p)
	_sm.set("settings_path", p)
	_events.clear()
	_sm.call("reset_defaults")
	_check(FileAccess.file_exists(p), "reset_defaults() saves to settings_path")
	_check(_events.size() == 9, "reset_defaults() emits settings_changed for all 9 keys (%d)" % _events.size())
	var defaults: Dictionary = _read_values()
	var defaults_ok: bool = true
	for bus_v in VOLUME_BUSES:
		if not is_equal_approx(float(defaults.get(str(BUS_KEYS[str(bus_v)]), -1.0)), 1.0):
			defaults_ok = false
	_check(defaults_ok, "default volume for every bus is 1.0")
	_check(is_equal_approx(float(defaults.get("mic_input_gain_db", -1.0)), 0.0), "default mic_input_gain_db is 0.0")
	_check(is_equal_approx(float(defaults.get("mic_sensitivity_db", 0.0)), -38.0), "default mic_sensitivity_db is -38.0")
	_check(is_equal_approx(float(defaults.get("mouse_sensitivity", 0.0)), 1.0), "default mouse_sensitivity is 1.0")
	var all_zero_db: bool = true
	for bus_v in VOLUME_BUSES:
		var idx: int = AudioServer.get_bus_index(str(bus_v))
		if idx < 0 or not is_equal_approx(AudioServer.get_bus_volume_db(idx), 0.0):
			all_zero_db = false
	_check(all_zero_db, "defaults apply 0 dB to every mixer bus")

	var snap: Dictionary = _sm.call("get_settings_snapshot") as Dictionary
	var snap_keys_ok: bool = true
	for key in ["master_volume", "music_volume", "ambience_volume", "sfx_volume", "voice_volume", "ui_volume", "mic_input_gain_db", "mic_sensitivity_db", "mouse_sensitivity", "bus_db"]:
		if not snap.has(key):
			snap_keys_ok = false
	_check(snap_keys_ok, "get_settings_snapshot() includes every setting key + bus_db")
	var snap_bus: Dictionary = snap.get("bus_db", {}) as Dictionary
	_check(snap_bus.size() == 6 and snap_bus.has("Master") and snap_bus.has("UI"), "snapshot bus_db maps the 6 mixer buses")

	# Distinct linear levels -> expected dB per bus.
	_events.clear()
	var levels := {"Master": 0.5, "Music": 0.25, "Ambience": 0.8, "SFX": 0.6, "Voice": 0.7, "UI": 0.4}
	for bus_v in levels.keys():
		_sm.call("set_volume", str(bus_v), float(levels[bus_v]))
	var applied_ok: bool = true
	for bus_v in levels.keys():
		var bus: String = str(bus_v)
		var want_lin: float = float(levels[bus])
		var want_db: float = linear_to_db(want_lin)
		var idx: int = AudioServer.get_bus_index(bus)
		var got_lin: float = float(_sm.call("get_volume", bus))
		var got_db: float = AudioServer.get_bus_volume_db(idx) if idx >= 0 else 999.0
		var snap_now: Dictionary = _sm.call("get_settings_snapshot") as Dictionary
		var snap_val: float = float(snap_now.get(str(BUS_KEYS[bus]), -1.0))
		var snap_db_map: Dictionary = snap_now.get("bus_db", {}) as Dictionary
		var snap_db: float = float(snap_db_map.get(bus, 999.0))
		var ok_one: bool = _close_enough(got_lin, want_lin) and _close_enough(got_db, want_db) and _close_enough(snap_val, want_lin) and _close_enough(snap_db, want_db)
		if not ok_one:
			applied_ok = false
		_check(ok_one, "bus %s: linear %.2f -> %.3f dB (actual %.3f dB)" % [bus, want_lin, want_db, got_db])
	_check(_events.size() == 6, "six volume changes emit six settings_changed events (%d)" % _events.size())
	var music_event_ok: bool = false
	for ev_v in _events:
		var ev: Array = ev_v as Array
		if str(ev[0]) == "music_volume" and _close_enough(float(ev[1]), 0.25):
			music_event_ok = true
	_check(music_event_ok, "settings_changed carries ('music_volume', 0.25)")

	# apply_all() re-asserts the stored values over the live AudioServer.
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), -37.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), -37.0)
	_sm.call("apply_all")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")), linear_to_db(0.5)), "apply_all() restores Master bus dB")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")), linear_to_db(0.25)), "apply_all() restores Music bus dB")


func _test_clamping_and_signals() -> void:
	_section("Clamping & change signals")
	_sm.call("set_volume", "Master", 2.5)
	_check(is_equal_approx(float(_sm.call("get_volume", "Master")), 1.0), "Master 2.5 clamps to 1.0")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")), 0.0), "Master at 1.0 -> 0 dB")
	_sm.call("set_volume", "Music", -0.5)
	_check(is_equal_approx(float(_sm.call("get_volume", "Music")), 0.0), "Music -0.5 clamps to 0.0")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")), linear_to_db(0.0001)), "Music at 0.0 -> -80 dB floor (%.2f dB)" % AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")))
	_sm.call("set_volume", "SFX", 0.0)
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), linear_to_db(0.0001)), "SFX at 0.0 -> -80 dB floor")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), -80.0, 0.01), "0.0 maps to -80 dB")
	var amb_before: float = float(_sm.call("get_volume", "Ambience"))
	_sm.call("set_volume", "NoSuchBus", 0.5)
	_check(is_equal_approx(float(_sm.call("get_volume", "NoSuchBus")), 0.0) and is_equal_approx(float(_sm.call("get_volume", "Ambience")), amb_before), "unknown bus is ignored safely")

	_sm.set("ambience_volume", 1.5)
	_check(is_equal_approx(float(_sm.call("get_volume", "Ambience")), 1.0), "ambience_volume property setter clamps to 1.0")
	_sm.set("voice_volume", -2.0)
	_check(is_equal_approx(float(_sm.call("get_volume", "Voice")), 0.0), "voice_volume property setter clamps to 0.0")
	_sm.set("ui_volume", 0.333)
	_check(is_equal_approx(float(_sm.call("get_volume", "UI")), 0.333), "ui_volume keeps an in-range value (0.333)")

	_sm.call("set_mic_input_gain_db", 12.0)
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 12.0), "mic gain +12 dB accepted")
	_sm.call("set_mic_input_gain_db", 6.5)
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 6.5), "mic gain 6.5 dB accepted")
	_sm.call("set_mic_input_gain_db", 99.0)
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 24.0), "mic gain clamps high to +24 dB")
	_sm.call("set_mic_input_gain_db", -99.0)
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), -24.0), "mic gain clamps low to -24 dB")
	_sm.call("set_mic_input_gain_db", 0.0)
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 0.0), "mic gain 0 dB accepted")

	_sm.call("set_mic_sensitivity_db", -55.0)
	_check(is_equal_approx(float(_sm.call("get_mic_sensitivity_db")), -55.0), "mic sensitivity -55 dB accepted")
	_sm.call("set_mic_sensitivity_db", -200.0)
	_check(is_equal_approx(float(_sm.call("get_mic_sensitivity_db")), -70.0), "mic sensitivity clamps low to -70 dB")
	_sm.call("set_mic_sensitivity_db", 5.0)
	_check(is_equal_approx(float(_sm.call("get_mic_sensitivity_db")), -20.0), "mic sensitivity clamps high to -20 dB")
	_sm.call("set_mic_sensitivity_db", -38.0)
	_check(is_equal_approx(float(_sm.call("get_mic_sensitivity_db")), -38.0), "mic sensitivity default -38 dB accepted")

	_sm.call("set_mouse_sensitivity", 2.0)
	_check(is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 2.0), "mouse sensitivity 2.0x accepted")
	_sm.call("set_mouse_sensitivity", 0.01)
	_check(is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 0.25), "mouse sensitivity clamps low to 0.25x")
	_sm.call("set_mouse_sensitivity", 10.0)
	_check(is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 3.0), "mouse sensitivity clamps high to 3.0x")
	_sm.call("set_mouse_sensitivity", 1.25)
	_check(is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 1.25), "mouse sensitivity 1.25x accepted")

	# Unchanged values are silent no-ops.
	_events.clear()
	_sm.call("set_volume", "Master", 1.0)
	_sm.call("set_mouse_sensitivity", 1.25)
	_sm.call("set_mic_input_gain_db", 0.0)
	_sm.call("set_volume", "Music", -4.0)
	_check(_events.is_empty(), "setting unchanged values emits no settings_changed")

	_events.clear()
	_sm.call("set_volume", "Music", 0.3)
	_check(_events.size() == 1 and str(_events[0][0]) == "music_volume" and _close_enough(float(_events[0][1]), 0.3), "music change emits one ('music_volume', 0.3) event")
	_events.clear()
	_sm.call("set_mic_input_gain_db", 7.0)
	_check(_events.size() == 1 and str(_events[0][0]) == "mic_input_gain_db" and _close_enough(float(_events[0][1]), 7.0), "mic gain change emits ('mic_input_gain_db', 7.0)")
	_events.clear()
	_sm.call("set_mouse_sensitivity", 1.5)
	_check(_events.size() == 1 and str(_events[0][0]) == "mouse_sensitivity" and _close_enough(float(_events[0][1]), 1.5), "mouse change emits ('mouse_sensitivity', 1.5)")


func _test_voice_service_sync() -> void:
	_section("VoiceService microphone sync")
	if _vs == null:
		print("  [info] VoiceService autoload absent — VoiceService sync checks skipped")
		return
	_check(_has_prop(_vs, "vad_threshold_db"), "VoiceService exposes vad_threshold_db")
	var has_gain: bool = _has_prop(_vs, "mic_input_gain_db")
	if not has_gain:
		print("  [info] VoiceService.mic_input_gain_db property not present — gain sync check skipped")
	_sm.call("set_mic_sensitivity_db", -47.0)
	_check(_close_enough(float(_vs.get("vad_threshold_db")), -47.0), "mic sensitivity synced live to VoiceService.vad_threshold_db")
	_sm.call("set_mic_input_gain_db", 9.0)
	if has_gain:
		_check(_close_enough(float(_vs.get("mic_input_gain_db")), 9.0), "mic input gain synced live to VoiceService.mic_input_gain_db")
	# Scribble on VoiceService, then apply_all() must re-assert the settings.
	_vs.set("vad_threshold_db", -60.0)
	if has_gain:
		_vs.set("mic_input_gain_db", -12.0)
	_sm.call("apply_all")
	_check(_close_enough(float(_vs.get("vad_threshold_db")), -47.0), "apply_all() re-syncs vad_threshold_db")
	if has_gain:
		_check(_close_enough(float(_vs.get("mic_input_gain_db")), 9.0), "apply_all() re-syncs mic_input_gain_db")
	# Clamped manager value is what VoiceService receives.
	_sm.call("set_mic_sensitivity_db", -5.0)
	_check(_close_enough(float(_vs.get("vad_threshold_db")), -20.0), "clamped sensitivity (-20 dB) reaches VoiceService")


func _test_persistence() -> void:
	_section("Persistence (save / load / clamp / corrupt / dirs)")
	var p: String = _tmp("roundtrip")
	_track(p)
	_remove_if_exists(p)
	_sm.set("settings_path", p)
	var vals := {
		"master_volume": 0.42, "music_volume": 0.35, "ambience_volume": 0.55,
		"sfx_volume": 0.65, "voice_volume": 0.75, "ui_volume": 0.85,
		"mic_input_gain_db": 9.0, "mic_sensitivity_db": -44.0, "mouse_sensitivity": 1.75,
	}
	_restore_values(vals)
	_check(FileAccess.file_exists(p), "setters persist to settings_path")
	var cfg := ConfigFile.new()
	_check(cfg.load(p) == OK, "saved file parses as a ConfigFile")
	var file_ok: bool = true
	for bus_v in VOLUME_BUSES:
		var key: String = str(BUS_KEYS[str(bus_v)])
		if not _close_enough(float(cfg.get_value("audio", key, -1.0)), float(vals[key])):
			file_ok = false
	for key in ["mic_input_gain_db", "mic_sensitivity_db", "mouse_sensitivity"]:
		if not _close_enough(float(cfg.get_value("input", str(key), -999.0)), float(vals[key])):
			file_ok = false
	_check(file_ok, "[audio] and [input] sections hold every saved value")

	# Round-trip through an explicit path: save copy -> reset -> load copy.
	var copy_path: String = _tmp("copy")
	_track(copy_path)
	_remove_if_exists(copy_path)
	_check(bool(_sm.call("save_settings", copy_path)), "save_settings(override) returns true")
	_check(FileAccess.file_exists(copy_path), "save_settings(override) writes the override file")
	_sm.call("reset_defaults")
	_check(is_equal_approx(float(_sm.call("get_volume", "Master")), 1.0), "reset_defaults() replaces in-memory values")
	var loaded_ok: bool = bool(_sm.call("load_settings", copy_path))
	_check(loaded_ok, "load_settings(override) returns true for a valid file")
	var restored_ok: bool = true
	for bus_v in VOLUME_BUSES:
		var bus: String = str(bus_v)
		if not _close_enough(float(_sm.call("get_volume", bus)), float(vals[BUS_KEYS[bus]])):
			restored_ok = false
	_check(restored_ok, "load_settings() restores all six volumes")
	_check(_close_enough(float(_sm.call("get_mic_input_gain_db")), 9.0) and _close_enough(float(_sm.call("get_mic_sensitivity_db")), -44.0) and _close_enough(float(_sm.call("get_mouse_sensitivity")), 1.75), "load_settings() restores mic gain, sensitivity and mouse sensitivity")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")), linear_to_db(0.42)) and _close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("UI")), linear_to_db(0.85)), "load_settings() applies bus dB immediately")
	if _vs != null:
		_check(_close_enough(float(_vs.get("vad_threshold_db")), -44.0), "load_settings() syncs VoiceService.vad_threshold_db")
	# Default-path load uses settings_path (which still holds the defaults written by reset_defaults).
	var ok_default_path: bool = bool(_sm.call("load_settings"))
	_check(ok_default_path and is_equal_approx(float(_sm.call("get_volume", "Master")), 1.0), "load_settings() with no override reads settings_path (defaults file -> 1.0)")
	# Back to the saved copy for the next checks.
	_sm.call("load_settings", copy_path)

	# Missing file -> defaults, returns false, never creates the file.
	var missing: String = _tmp("missing")
	_track(missing)
	_remove_if_exists(missing)
	_restore_values({"master_volume": 0.42, "mouse_sensitivity": 1.75, "mic_input_gain_db": 9.0})
	var ok_missing: bool = bool(_sm.call("load_settings", missing))
	_check(not ok_missing, "load_settings() returns false for a missing file")
	_check(is_equal_approx(float(_sm.call("get_volume", "Master")), 1.0) and is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 1.0) and is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 0.0), "missing file falls back to defaults")
	_check(not FileAccess.file_exists(missing), "load_settings() does not create a missing file")

	# Out-of-range / wrong-type / sparse values are clamped or fall back to defaults.
	var bad: String = _tmp("bad")
	_track(bad)
	var bcfg := ConfigFile.new()
	bcfg.set_value("audio", "master_volume", 2.5)
	bcfg.set_value("audio", "music_volume", -0.75)
	bcfg.set_value("audio", "ambience_volume", "loud")
	bcfg.set_value("audio", "sfx_volume", 0.35)
	bcfg.set_value("audio", "voice_volume", "0.5")
	bcfg.save(bad)  # ui_volume missing; [input] section missing entirely
	var ok_bad: bool = bool(_sm.call("load_settings", bad))
	_check(ok_bad, "load_settings() returns true for a parseable file with clamped values")
	_check(is_equal_approx(float(_sm.call("get_volume", "Master")), 1.0), "master_volume 2.5 clamps to 1.0 on load")
	_check(is_equal_approx(float(_sm.call("get_volume", "Music")), 0.0), "music_volume -0.75 clamps to 0.0 on load")
	_check(is_equal_approx(float(_sm.call("get_volume", "Ambience")), 1.0), "non-numeric ambience_volume ('loud') falls back to default 1.0")
	_check(is_equal_approx(float(_sm.call("get_volume", "SFX")), 0.35), "in-range sfx_volume 0.35 loads as-is")
	_check(is_equal_approx(float(_sm.call("get_volume", "Voice")), 0.5), "numeric string voice_volume '0.5' coerces to 0.5")
	_check(is_equal_approx(float(_sm.call("get_volume", "UI")), 1.0), "missing ui_volume falls back to default 1.0")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")), -80.0, 0.01), "clamped 0.0 bus lands on the -80 dB floor")
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 0.0) and is_equal_approx(float(_sm.call("get_mic_sensitivity_db")), -38.0) and is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 1.0), "missing [input] section falls back to mic/mouse defaults")
	if _vs != null:
		_check(_close_enough(float(_vs.get("vad_threshold_db")), -38.0), "missing [input] section re-syncs VoiceService to -38 dB")

	var bad2: String = _tmp("bad")
	var b2 := ConfigFile.new()
	b2.set_value("input", "mic_input_gain_db", 100.0)
	b2.set_value("input", "mic_sensitivity_db", -999.0)
	b2.set_value("input", "mouse_sensitivity", 99.0)
	b2.save(bad2)
	var ok_bad2: bool = bool(_sm.call("load_settings", bad2))
	_check(ok_bad2, "load_settings() parses out-of-range mic/mouse values")
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 24.0), "mic_input_gain_db 100 clamps to +24")
	_check(is_equal_approx(float(_sm.call("get_mic_sensitivity_db")), -70.0), "mic_sensitivity_db -999 clamps to -70")
	_check(is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 3.0), "mouse_sensitivity 99 clamps to 3.0")
	if _vs != null:
		_check(_close_enough(float(_vs.get("vad_threshold_db")), -70.0), "clamped sensitivity -70 dB is synced to VoiceService")

	# Corrupt file -> defaults, returns false.
	var corrupt: String = _tmp("corrupt")
	_track(corrupt)
	var cf: FileAccess = FileAccess.open(corrupt, FileAccess.WRITE)
	if cf != null:
		cf.store_string("[[[ this is not a config file ===\n%%%\n")
		cf.close()
	_restore_values({"master_volume": 0.42, "mouse_sensitivity": 1.75, "mic_input_gain_db": 9.0})
	var ok_corrupt: bool = bool(_sm.call("load_settings", corrupt))
	_check(not ok_corrupt, "load_settings() returns false for a corrupt file")
	_check(is_equal_approx(float(_sm.call("get_volume", "Master")), 1.0) and is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 1.0) and is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 0.0), "corrupt file falls back to defaults")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")), 0.0), "corrupt-file default re-applies 0 dB to Master")

	# save_settings() creates missing parent directories.
	var nested: String = _tmp_prefix + "_nested/sub/settings.cfg"
	_track(nested)
	_cleanup_dirs.append(_tmp_prefix + "_nested/sub")
	_cleanup_dirs.append(_tmp_prefix + "_nested")
	var nested_parent: String = ProjectSettings.globalize_path(_tmp_prefix + "_nested")
	if DirAccess.dir_exists_absolute(nested_parent):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_tmp_prefix + "_nested/sub"))
		DirAccess.remove_absolute(nested_parent)
	_restore_values({"master_volume": 0.2, "mouse_sensitivity": 0.5})
	_check(bool(_sm.call("save_settings", nested)), "save_settings() creates missing parent directories")
	_check(FileAccess.file_exists(nested), "nested settings file exists after save")
	var ncfg := ConfigFile.new()
	_check(ncfg.load(nested) == OK and _close_enough(float(ncfg.get_value("audio", "master_volume", -1.0)), 0.2) and _close_enough(float(ncfg.get_value("input", "mouse_sensitivity", -1.0)), 0.5), "nested settings file round-trips values")


# ===========================================================================
# SettingsMenu
# ===========================================================================

func _test_settings_menu() -> void:
	_section("SettingsMenu (sliders, labels, live apply, refresh, reset, close)")
	var p: String = _tmp("menu")
	_track(p)
	_remove_if_exists(p)
	_sm.set("settings_path", p)
	_sm.call("reset_defaults")

	var menu: SettingsMenu = SettingsMenu.new()
	_check(menu is VBoxContainer, "SettingsMenu extends VBoxContainer")
	menu.name = "TestSettingsMenu"
	_root.add_child(menu)
	_check(menu.is_inside_tree(), "SettingsMenu enters the SceneTree")

	var sliders_ok: bool = true
	for n_v in SLIDER_NAMES:
		var n: String = str(n_v)
		var node: Node = menu.find_child(n, true, false)
		if not (node is HSlider) or menu.get_slider(n) != node:
			sliders_ok = false
	_check(sliders_ok, "all 9 sliders exist with stable names (Master/Music/Ambience/Sfx/Voice/Ui/MicLevel/MicSensitivity/MouseSensitivity)")
	var labels_ok: bool = true
	for n_v in VALUE_LABEL_NAMES:
		var n: String = str(n_v)
		var node: Node = menu.find_child(n, true, false)
		if not (node is Label) or menu.get_value_label(n) != node:
			labels_ok = false
	_check(labels_ok, "all 9 value labels exist with stable names")
	_check(_label_text(menu, "SoundSectionLabel") == "SOUND LEVELS" and _label_text(menu, "MicSectionLabel") == "MICROPHONE" and _label_text(menu, "InputSectionLabel") == "INPUT", "section captions read SOUND LEVELS / MICROPHONE / INPUT")

	var ms: HSlider = menu.get_slider("MasterSlider")
	_check(ms.min_value == 0.0 and ms.max_value == 100.0 and ms.step == 1.0 and is_equal_approx(ms.value, 100.0), "MasterSlider range 0..100 step 1, default 100")
	var sound_ranges_ok: bool = true
	for n in ["MusicSlider", "AmbienceSlider", "SfxSlider", "VoiceSlider", "UiSlider"]:
		var s: HSlider = menu.get_slider(n)
		if s == null or s.min_value != 0.0 or s.max_value != 100.0 or s.step != 1.0 or not is_equal_approx(s.value, 100.0):
			sound_ranges_ok = false
	_check(sound_ranges_ok, "Music/Ambience/Sfx/Voice/Ui sliders are 0..100 step 1 at default 100")
	_check(_label_text(menu, "MasterValueLabel") == "100%" and _label_text(menu, "UiValueLabel") == "100%", "default volume labels read 100%")
	var mic_level: HSlider = menu.get_slider("MicLevelSlider")
	_check(mic_level.min_value == -24.0 and mic_level.max_value == 24.0 and mic_level.step == 1.0 and is_equal_approx(mic_level.value, 0.0), "MicLevelSlider range -24..+24 step 1, default 0")
	_check(_label_text(menu, "MicLevelValueLabel") == "0 dB", "default mic level label reads '0 dB'")
	var mic_sens: HSlider = menu.get_slider("MicSensitivitySlider")
	_check(mic_sens.min_value == -70.0 and mic_sens.max_value == -20.0 and mic_sens.step == 1.0 and is_equal_approx(mic_sens.value, -38.0), "MicSensitivitySlider range -70..-20 step 1, default -38")
	_check(_label_text(menu, "MicSensitivityValueLabel") == "-38 dB", "default mic sensitivity label reads '-38 dB'")
	var mouse_s: HSlider = menu.get_slider("MouseSensitivitySlider")
	_check(is_equal_approx(mouse_s.min_value, 0.25) and is_equal_approx(mouse_s.max_value, 3.0) and is_equal_approx(mouse_s.step, 0.05) and is_equal_approx(mouse_s.value, 1.0), "MouseSensitivitySlider range 0.25..3.0 step 0.05, default 1.0")
	_check(_label_text(menu, "MouseSensitivityValueLabel") == "1.00x", "default mouse sensitivity label reads '1.00x'")
	_check(mic_level.tooltip_text.to_lower().contains("gain") and mic_level.tooltip_text.to_lower().contains("pre-vad"), "MicLevelSlider tooltip explains microphone input gain (pre-VAD boost)")
	_check(mic_sens.tooltip_text.to_lower().contains("more sensitive"), "MicSensitivitySlider tooltip explains lower = more sensitive")
	_check(mouse_s.tooltip_text.to_lower().contains("sensitivity") and mouse_s.tooltip_text.to_lower().contains("look"), "MouseSensitivitySlider tooltip explains first-person look sensitivity")
	var filters_ok: bool = true
	for n_v in SLIDER_NAMES:
		var s: HSlider = menu.get_slider(str(n_v))
		if s == null or s.mouse_filter != Control.MOUSE_FILTER_STOP or not s.editable:
			filters_ok = false
	_check(filters_ok, "sliders capture the mouse (STOP) and are editable while SettingsManager exists")

	# Live slider changes -> SettingsManager -> AudioServer + config file.
	_events.clear()
	ms.value = 80.0
	_check(is_equal_approx(float(_sm.call("get_volume", "Master")), 0.8), "MasterSlider 80 -> master_volume 0.8")
	_check(_label_text(menu, "MasterValueLabel") == "80%", "MasterSlider 80 -> label '80%'")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")), linear_to_db(0.8)), "MasterSlider 80 -> Master bus at %.2f dB" % linear_to_db(0.8))
	_check(_events.size() == 1 and str(_events[0][0]) == "master_volume" and _close_enough(float(_events[0][1]), 0.8), "MasterSlider change emits one settings_changed('master_volume', 0.8)")
	var cfg := ConfigFile.new()
	_check(cfg.load(p) == OK and _close_enough(float(cfg.get_value("audio", "master_volume", -1.0)), 0.8), "MasterSlider change persists to settings_path")
	_check(menu.get_slider("MasterSlider") == ms and is_equal_approx(ms.value, 80.0), "slider keeps its value (no feedback loop)")

	var sound_cases := [
		["MusicSlider", "Music", "music_volume", 0.0, "0%", "MusicValueLabel"],
		["AmbienceSlider", "Ambience", "ambience_volume", 0.55, "55%", "AmbienceValueLabel"],
		["SfxSlider", "SFX", "sfx_volume", 0.4, "40%", "SfxValueLabel"],
		["VoiceSlider", "Voice", "voice_volume", 0.65, "65%", "VoiceValueLabel"],
		["UiSlider", "UI", "ui_volume", 0.75, "75%", "UiValueLabel"],
	]
	for case_v in sound_cases:
		var c: Array = case_v as Array
		var s: HSlider = menu.get_slider(str(c[0]))
		s.value = float(c[3]) * 100.0
		var key: String = str(c[2])
		var lev: float = float(c[3])
		var bus_db: float = AudioServer.get_bus_volume_db(AudioServer.get_bus_index(str(c[1])))
		var want_db: float = linear_to_db(maxf(lev, 0.0001))
		_check(_close_enough(float(_sm.call("get_volume", str(c[1]))), lev) and _label_text(menu, str(c[5])) == str(c[4]) and _close_enough(bus_db, want_db), "%s -> %s = %.2f, label '%s', bus %.2f dB" % [str(c[0]), key, lev, str(c[4]), bus_db])

	mic_level.value = 6.0
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 6.0) and _label_text(menu, "MicLevelValueLabel") == "+6 dB", "MicLevelSlider +6 -> mic_input_gain_db 6.0, label '+6 dB'")
	mic_level.value = -3.0
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), -3.0) and _label_text(menu, "MicLevelValueLabel") == "-3 dB", "MicLevelSlider -3 -> -3.0, label '-3 dB'")
	mic_level.value = 0.0
	_check(is_equal_approx(float(_sm.call("get_mic_input_gain_db")), 0.0) and _label_text(menu, "MicLevelValueLabel") == "0 dB", "MicLevelSlider 0 -> 0.0, label '0 dB'")
	mic_sens.value = -50.0
	_check(is_equal_approx(float(_sm.call("get_mic_sensitivity_db")), -50.0) and _label_text(menu, "MicSensitivityValueLabel") == "-50 dB", "MicSensitivitySlider -50 -> mic_sensitivity_db -50.0, label '-50 dB'")
	if _vs != null and _has_prop(_vs, "vad_threshold_db"):
		_check(_close_enough(float(_vs.get("vad_threshold_db")), -50.0), "MicSensitivitySlider syncs VoiceService.vad_threshold_db to -50")
	mouse_s.value = 2.0
	_check(is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 2.0) and _label_text(menu, "MouseSensitivityValueLabel") == "2.00x", "MouseSensitivitySlider 2.0 -> mouse_sensitivity 2.0, label '2.00x'")
	mouse_s.value = 0.5
	_check(is_equal_approx(float(_sm.call("get_mouse_sensitivity")), 0.5) and _label_text(menu, "MouseSensitivityValueLabel") == "0.50x", "MouseSensitivitySlider 0.5 -> 0.5, label '0.50x'")

	var state: Dictionary = menu.call("get_state_snapshot") as Dictionary
	var state_vals: Dictionary = state.get("values", {}) as Dictionary
	var state_labels: Dictionary = state.get("labels", {}) as Dictionary
	_check(_close_enough(float(state_vals.get("MasterSlider", -1.0)), 80.0) and _close_enough(float(state_vals.get("MicLevelSlider", 99.0)), 0.0) and _close_enough(float(state_vals.get("MouseSensitivitySlider", -1.0)), 0.5), "get_state_snapshot().values matches live slider values")
	_check(str(state_labels.get("MasterValueLabel", "")) == "80%" and str(state_labels.get("MicSensitivityValueLabel", "")) == "-50 dB" and str(state_labels.get("MouseSensitivityValueLabel", "")) == "0.50x", "get_state_snapshot().labels matches formatted labels")

	# refresh_from_manager() pulls external changes without emitting slider signals or writing back.
	_sm.call("set_volume", "Master", 0.25)
	_sm.call("set_volume", "Music", 0.4)
	_sm.call("set_mic_input_gain_db", 12.0)
	_sm.call("set_mic_sensitivity_db", -33.0)
	_sm.call("set_mouse_sensitivity", 1.25)
	var slider_emits := [0]
	ms.value_changed.connect(func(_v: float) -> void: slider_emits[0] += 1)
	_events.clear()
	menu.call("refresh_from_manager")
	_check(is_equal_approx(ms.value, 25.0) and _label_text(menu, "MasterValueLabel") == "25%", "refresh_from_manager() updates Master slider + label (25%)")
	_check(is_equal_approx(menu.get_slider("MusicSlider").value, 40.0) and _label_text(menu, "MusicValueLabel") == "40%", "refresh_from_manager() updates Music slider + label (40%)")
	_check(is_equal_approx(mic_level.value, 12.0) and _label_text(menu, "MicLevelValueLabel") == "+12 dB", "refresh_from_manager() updates MicLevel slider + label (+12 dB)")
	_check(is_equal_approx(mic_sens.value, -33.0) and _label_text(menu, "MicSensitivityValueLabel") == "-33 dB", "refresh_from_manager() updates MicSensitivity slider + label (-33 dB)")
	_check(is_equal_approx(mouse_s.value, 1.25) and _label_text(menu, "MouseSensitivityValueLabel") == "1.25x", "refresh_from_manager() updates MouseSensitivity slider + label (1.25x)")
	_check(slider_emits[0] == 0, "refresh_from_manager() uses set_value_no_signal (no value_changed emitted)")
	_check(_events.is_empty(), "refresh_from_manager() does not write back to SettingsManager")

	# RESET DEFAULTS restores manager, sliders, labels, buses and the file.
	var reset_btn: Button = menu.find_child("ResetDefaultsButton", true, false) as Button
	_check(reset_btn != null and reset_btn.text == "RESET DEFAULTS", "ResetDefaultsButton exists ('RESET DEFAULTS')")
	if reset_btn != null:
		reset_btn.pressed.emit()
	var reset_vals: Dictionary = _read_values()
	var reset_ok: bool = true
	for bus_v in VOLUME_BUSES:
		if not is_equal_approx(float(reset_vals.get(str(BUS_KEYS[str(bus_v)]), -1.0)), 1.0):
			reset_ok = false
	_check(reset_ok and is_equal_approx(float(reset_vals.get("mic_input_gain_db", -1.0)), 0.0) and is_equal_approx(float(reset_vals.get("mic_sensitivity_db", 0.0)), -38.0) and is_equal_approx(float(reset_vals.get("mouse_sensitivity", 0.0)), 1.0), "ResetDefaultsButton restores every SettingsManager value")
	_check(is_equal_approx(ms.value, 100.0) and _label_text(menu, "MasterValueLabel") == "100%" and is_equal_approx(mic_level.value, 0.0) and _label_text(menu, "MicLevelValueLabel") == "0 dB" and is_equal_approx(mic_sens.value, -38.0) and _label_text(menu, "MicSensitivityValueLabel") == "-38 dB" and is_equal_approx(mouse_s.value, 1.0) and _label_text(menu, "MouseSensitivityValueLabel") == "1.00x", "ResetDefaultsButton refreshes sliders and labels to defaults")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")), 0.0), "ResetDefaultsButton re-applies 0 dB to the Master bus")
	var rcfg := ConfigFile.new()
	_check(rcfg.load(p) == OK and _close_enough(float(rcfg.get_value("audio", "master_volume", -1.0)), 1.0) and _close_enough(float(rcfg.get_value("input", "mouse_sensitivity", 0.0)), 1.0), "ResetDefaultsButton persists defaults to settings_path")

	# Close button + closed signal.
	var close_btn: Button = menu.find_child("CloseButton", true, false) as Button
	_check(close_btn != null and close_btn.visible and close_btn.text == "CLOSE", "CloseButton exists, is visible by default and reads CLOSE")
	var closed_count := [0]
	menu.closed.connect(func() -> void: closed_count[0] += 1)
	if close_btn != null:
		close_btn.pressed.emit()
	_check(closed_count[0] == 1, "CloseButton press emits closed exactly once")

	# show_close_button = false hides the CLOSE button (PauseMenu toggles the inset itself).
	var menu2: SettingsMenu = SettingsMenu.new()
	menu2.name = "TestSettingsMenuNoClose"
	menu2.show_close_button = false
	_root.add_child(menu2)
	var close2: Button = menu2.find_child("CloseButton", true, false) as Button
	_check(close2 != null and not close2.visible, "show_close_button=false hides CloseButton")
	menu2.show_close_button = true
	_check(close2 != null and close2.visible, "toggling show_close_button after build shows CloseButton")
	_root.remove_child(menu2)
	menu2.free()

	# Missing SettingsManager (off-tree -> no /root/SettingsManager reachable): disabled, no crash.
	var detached := Control.new()
	var menu3: SettingsMenu = SettingsMenu.new()
	menu3.show_close_button = false
	detached.add_child(menu3)
	menu3.call("refresh_from_manager")
	var s_master3: HSlider = menu3.get_slider("MasterSlider")
	var reset3: Button = menu3.find_child("ResetDefaultsButton", true, false) as Button
	var close3: Button = menu3.find_child("CloseButton", true, false) as Button
	_check(s_master3 != null and not s_master3.editable and reset3 != null and reset3.disabled and close3 != null and not close3.disabled, "without SettingsManager: sliders read-only, Reset disabled, Close still enabled")
	# Off-tree sliders do not emit value_changed, so drive the handler directly (the
	# in-tree slider path is covered above): with no manager the label still updates.
	if s_master3 != null:
		s_master3.value = 55.0
	menu3.call("_on_slider_changed", 55.0, "MasterSlider")
	_check(menu3.get_value_label("MasterValueLabel") != null and menu3.get_value_label("MasterValueLabel").text == "55%", "without SettingsManager: slider handler still updates its local label without crashing")
	if reset3 != null:
		reset3.pressed.emit()
	_check(true, "without SettingsManager: ResetDefaultsButton press is a safe no-op")
	detached.free()

	_root.remove_child(menu)
	menu.free()


# ===========================================================================
# PauseMenu integration
# ===========================================================================

func _test_pause_menu() -> void:
	_section("PauseMenu SETTINGS inset")
	if _gs == null:
		_check(false, "PauseMenu tests require the GameSession autoload")
		return
	var p: String = _tmp("pause")
	_track(p)
	_remove_if_exists(p)
	_sm.set("settings_path", p)
	_sm.call("reset_defaults")
	var pause_script: Script = load("res://scripts/ui/pause_menu.gd") as Script
	_check(pause_script != null, "pause_menu.gd loads")
	if pause_script == null:
		return
	var pm_v: Variant = pause_script.new()
	if not (pm_v is CanvasLayer):
		_check(false, "PauseMenu instance is a CanvasLayer")
		if pm_v is Node:
			(pm_v as Node).free()
		return
	var pm: CanvasLayer = pm_v as CanvasLayer
	pm.name = "TestSettingsPauseMenu"
	_root.add_child(pm)
	var base_blocks: int = _ui_block_count()
	var btn: Button = pm.find_child("SettingsButton", true, false) as Button
	var cbtn: Button = pm.find_child("ControlsButton", true, false) as Button
	var leave: Button = pm.find_child("LeaveButton", true, false) as Button
	var sp: Control = pm.find_child("SettingsPanel", true, false) as Control
	var cp: Control = pm.find_child("ControlsPanel", true, false) as Control
	var sm2: SettingsMenu = pm.call("get_settings_menu") as SettingsMenu
	_check(btn != null and btn.text == "SETTINGS", "PauseMenu has SettingsButton ('SETTINGS')")
	_check(cbtn != null and leave != null and btn != null and cbtn.get_parent() == btn.get_parent() and btn.get_parent() == leave.get_parent() and btn.get_index() == cbtn.get_index() + 1 and leave.get_index() == btn.get_index() + 1, "SettingsButton sits between CONTROLS and LEAVE LOBBY in the button row")
	_check(sp != null and sp is PanelContainer and not sp.visible and cp != null and not cp.visible, "SettingsPanel (PanelContainer) and ControlsPanel start hidden")
	_check(sm2 != null and sm2 == (pm.find_child("SettingsMenu", true, false) as SettingsMenu) and sm2.get_parent() == sp, "SettingsMenu is the child of SettingsPanel")
	_check(sm2 != null and sm2.show_close_button == false, "embedded SettingsMenu has show_close_button=false")
	var inner_close: Button = sm2.find_child("CloseButton", true, false) as Button if sm2 != null else null
	_check(inner_close != null and not inner_close.visible, "embedded SettingsMenu's own CLOSE button is hidden")
	_check(not bool(pm.call("is_settings_open")), "is_settings_open() is false before opening")

	pm.call("open_menu")
	_check(_ui_block_count() == base_blocks + 1 and bool(pm.call("is_open")), "open_menu() takes exactly one UI block")
	_check(not sp.visible and not cp.visible and btn.text == "SETTINGS" and cbtn.text == "CONTROLS" and not bool(pm.call("is_settings_open")), "open_menu() starts with both insets hidden and default captions")

	# External change before opening: toggling SETTINGS refreshes the embedded menu.
	_sm.call("set_volume", "Master", 0.6)
	btn.pressed.emit()
	_check(sp.visible and bool(pm.call("is_settings_open")), "SettingsButton opens SettingsPanel (is_settings_open true)")
	_check(btn.text == "HIDE SETTINGS", "SettingsButton caption flips to HIDE SETTINGS")
	_check(not cp.visible and cbtn.text == "CONTROLS", "opening settings keeps ControlsPanel collapsed")
	_check(sm2 != null and is_equal_approx(sm2.get_slider("MasterSlider").value, 60.0) and _label_text(sm2, "MasterValueLabel") == "60%", "opening settings refreshes sliders from SettingsManager (Master 60%)")

	var sfx_slider: HSlider = sm2.get_slider("SfxSlider")
	sfx_slider.value = 35.0
	_check(is_equal_approx(float(_sm.call("get_volume", "SFX")), 0.35) and _label_text(sm2, "SfxValueLabel") == "35%", "embedded slider applies live via SettingsManager (SFX 0.35)")
	_check(_close_enough(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), linear_to_db(0.35)), "embedded slider updates the SFX bus dB")
	var pcfg := ConfigFile.new()
	var pload: bool = pcfg.load(p) == OK
	_check(pload and _close_enough(float(pcfg.get_value("audio", "sfx_volume", -1.0)), 0.35), "embedded slider change is saved to settings_path")

	# Mutual exclusion between ControlsPanel and SettingsPanel.
	cbtn.pressed.emit()
	_check(cp.visible and not sp.visible and not bool(pm.call("is_settings_open")), "opening CONTROLS closes SettingsPanel (mutual exclusion)")
	_check(cbtn.text == "HIDE CONTROLS" and btn.text == "SETTINGS", "CONTROLS caption flips while SETTINGS caption resets")
	btn.pressed.emit()
	_check(sp.visible and not cp.visible and btn.text == "HIDE SETTINGS" and cbtn.text == "CONTROLS", "opening SETTINGS closes ControlsPanel (mutual exclusion)")
	btn.pressed.emit()
	_check(not sp.visible and not bool(pm.call("is_settings_open")) and btn.text == "SETTINGS", "SettingsButton toggles SettingsPanel closed again")

	# Re-entry: open settings, then close and reopen the pause menu -> reset.
	btn.pressed.emit()
	_check(sp.visible, "settings opened before the close/reopen reset check")
	pm.call("close_menu")
	_check(not bool(pm.call("is_open")) and _ui_block_count() == base_blocks and not bool(pm.call("is_settings_open")), "close_menu() releases the UI block and is_settings_open() is false")
	pm.call("open_menu")
	_check(not sp.visible and not cp.visible and btn.text == "SETTINGS" and cbtn.text == "CONTROLS" and not bool(pm.call("is_settings_open")) and _ui_block_count() == base_blocks + 1, "reopening via open_menu() resets both insets and captions")
	pm.call("close_menu")
	_root.remove_child(pm)
	pm.free()
	_check(_ui_block_count() == base_blocks, "PauseMenu cleanup leaves the UI block count unchanged")


# ===========================================================================
# MainMenu overlay
# ===========================================================================

func _test_main_menu() -> void:
	_section("MainMenu AUDIO & INPUT SETTINGS overlay")
	var p: String = _tmp("main")
	_track(p)
	_remove_if_exists(p)
	_sm.set("settings_path", p)
	_sm.call("reset_defaults")
	var menu_script: Script = load("res://scripts/ui/main_menu.gd") as Script
	_check(menu_script != null, "main_menu.gd loads")
	if menu_script == null:
		return
	var menu_v: Variant = menu_script.new()
	if not (menu_v is Control):
		_check(false, "MainMenu instance is a Control")
		if menu_v is Node:
			(menu_v as Node).free()
		return
	var menu: Control = menu_v as Control
	menu.name = "TestSettingsMainMenu"
	_root.add_child(menu)

	var audio_btn: Button = menu.find_child("AudioSettingsButton", true, false) as Button
	var host_btn: Button = menu.find_child("HostSettingsButton", true, false) as Button
	var join_btn: Button = menu.find_child("JoinButton", true, false) as Button
	var overlay: Control = menu.find_child("SettingsOverlay", true, false) as Control
	var dim: ColorRect = menu.find_child("SettingsDim", true, false) as ColorRect
	var sframe: Control = menu.find_child("SettingsFrame", true, false) as Control
	var smenu: SettingsMenu = menu.call("get_settings_menu") as SettingsMenu
	_check(audio_btn != null and audio_btn.text == "AUDIO & INPUT SETTINGS", "MainMenu has AudioSettingsButton ('AUDIO & INPUT SETTINGS')")
	_check(audio_btn != null and host_btn != null and audio_btn.get_parent() == host_btn.get_parent() and audio_btn.get_index() == host_btn.get_index() + 1, "AudioSettingsButton sits beside HostSettingsButton in the right column")
	_check(host_btn != null and host_btn.text == "HOST SETTINGS  ·  AI DIRECTOR / WHISPER / TTS" and host_btn.icon == UIArt.icon("terminal"), "HostSettingsButton keeps its text and terminal icon")
	_check(overlay != null and not overlay.visible and not bool(menu.call("is_settings_open")), "SettingsOverlay exists and is hidden after _ready()")
	_check(smenu != null and smenu == (menu.find_child("SettingsMenu", true, false) as SettingsMenu) and smenu.show_close_button == true, "overlay embeds a SettingsMenu with its own CLOSE button")
	_check(overlay != null and overlay.get_index() == menu.get_child_count() - 1, "SettingsOverlay is the last child of MainMenu (top z-order)")
	_check(dim != null and dim.mouse_filter == Control.MOUSE_FILTER_STOP and overlay != null and overlay.mouse_filter == Control.MOUSE_FILTER_STOP and sframe != null and sframe.mouse_filter == Control.MOUSE_FILTER_STOP, "overlay, dim backdrop and frame all capture the mouse (STOP)")
	_check(_label_text(menu, "SettingsTitle") == "AUDIO & INPUT SETTINGS", "overlay header reads AUDIO & INPUT SETTINGS")
	_check(sframe != null and sframe.find_child("CrtGlass", false, false) is ColorRect, "overlay frame carries the CRT glass backing")

	# Open via the button; menu refreshes from SettingsManager.
	_sm.call("set_volume", "Master", 0.45)
	audio_btn.pressed.emit()
	_check(bool(menu.call("is_settings_open")) and overlay.visible, "AudioSettingsButton opens SettingsOverlay (is_settings_open true)")
	_check(smenu != null and is_equal_approx(smenu.get_slider("MasterSlider").value, 45.0) and _label_text(smenu, "MasterValueLabel") == "45%", "opening the overlay refreshes the menu from SettingsManager (Master 45%)")
	var overlay_rect: Rect2 = overlay.get_global_rect()
	var root_size: Vector2 = _root.get_visible_rect().size
	_check(overlay.anchor_right >= 0.999 and overlay.anchor_bottom >= 0.999 and overlay_rect.size.x >= root_size.x - 0.5 and overlay_rect.size.y >= root_size.y - 0.5, "overlay covers the whole viewport (%.0fx%.0f of %.0fx%.0f)" % [overlay_rect.size.x, overlay_rect.size.y, root_size.x, root_size.y])

	var amb: HSlider = smenu.get_slider("AmbienceSlider")
	amb.value = 20.0
	_check(is_equal_approx(float(_sm.call("get_volume", "Ambience")), 0.2) and _label_text(smenu, "AmbienceValueLabel") == "20%", "overlay slider applies live via SettingsManager (Ambience 0.2)")
	var mcfg := ConfigFile.new()
	var mload: bool = mcfg.load(p) == OK
	_check(mload and _close_enough(float(mcfg.get_value("audio", "ambience_volume", -1.0)), 0.2), "overlay slider change is saved to settings_path")

	var ov_close: Button = smenu.find_child("CloseButton", true, false) as Button
	_check(ov_close != null and ov_close.visible and ov_close.text == "CLOSE", "overlay CLOSE button is visible")
	if ov_close != null:
		ov_close.pressed.emit()
	_check(not bool(menu.call("is_settings_open")) and not overlay.visible, "CLOSE button emits closed and hides the overlay")

	# Reopen via public API; a later child must not cover the overlay after opening.
	var dummy := Control.new()
	dummy.name = "TestLaterChild"
	menu.add_child(dummy)
	menu.call("open_settings")
	_check(bool(menu.call("is_settings_open")) and overlay.visible, "open_settings() shows the overlay")
	_check(overlay.get_index() == menu.get_child_count() - 1, "open_settings() re-raises the overlay above children added later")
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	menu.call("_unhandled_input", esc)
	_check(not bool(menu.call("is_settings_open")) and not overlay.visible, "Esc (ui_cancel) closes the overlay")
	menu.remove_child(dummy)
	dummy.free()

	# Busy states: overlay opens/closes safely and never breaks _set_busy().
	menu.call("_set_busy", "join")
	_check(join_btn != null and join_btn.text == "CANCEL CONNECTION" and host_btn != null and host_btn.disabled, "_set_busy('join') keeps its existing button states")
	_check(audio_btn != null and not audio_btn.disabled, "AudioSettingsButton stays clickable while connecting")
	audio_btn.pressed.emit()
	_check(bool(menu.call("is_settings_open")), "overlay opens while a connection attempt is pending")
	menu.call("_unhandled_input", esc)
	_check(not bool(menu.call("is_settings_open")) and join_btn.text == "CANCEL CONNECTION" and host_btn.disabled, "Esc closes the overlay first and leaves the pending join untouched")
	audio_btn.pressed.emit()
	_check(bool(menu.call("is_settings_open")), "overlay reopens while a connection attempt is pending")
	audio_btn.pressed.emit()
	_check(not bool(menu.call("is_settings_open")), "AudioSettingsButton toggles the overlay closed")
	menu.call("_set_busy", "")
	_check(not host_btn.disabled and join_btn.text == "JOIN GAME" and not audio_btn.disabled, "_set_busy('') restores the menu buttons")

	menu.call("_set_busy", "host")
	menu.call("open_settings")
	_check(bool(menu.call("is_settings_open")) and host_btn.disabled, "overlay opens safely while the hosting state is set")
	menu.call("close_settings")
	_check(not bool(menu.call("is_settings_open")) and not overlay.visible, "close_settings() hides the overlay")
	menu.call("_set_busy", "")
	_check(not host_btn.disabled and join_btn.text == "JOIN GAME", "menu returns to idle after the busy host state")
	_check(not bool(menu.call("is_settings_open")) and not overlay.visible, "overlay stays hidden after the busy-state checks")

	_root.remove_child(menu)
	menu.free()
