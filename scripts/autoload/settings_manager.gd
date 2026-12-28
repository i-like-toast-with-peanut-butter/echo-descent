extends Node
## SettingsManager — persistent audio + input preferences (autoload, runs after VoiceService).
##
## Owns the player-facing mixer levels (Master / Music / Ambience / SFX / Voice / UI), the
## microphone capture gain + VAD sensitivity (mirrored into VoiceService) and the first-person
## mouse look sensitivity. Values are clamped, applied live (AudioServer + VoiceService) and
## saved to user://settings.cfg ([audio] + [input]); every setter emits settings_changed().
## Headless-safe: missing buses / a missing VoiceService are skipped silently.

signal settings_changed(key: String, value: Variant)

const SETTINGS_PATH := "user://settings.cfg"
const AUDIO_BUSES := ["Master", "Music", "Ambience", "SFX", "Voice", "UI"]

const VOLUME_MIN := 0.0
const VOLUME_MAX := 1.0
const VOLUME_DEFAULT := 1.0
const MIC_INPUT_GAIN_MIN_DB := -24.0
const MIC_INPUT_GAIN_MAX_DB := 24.0
const MIC_INPUT_GAIN_DEFAULT_DB := 0.0
const MIC_SENSITIVITY_MIN_DB := -70.0
const MIC_SENSITIVITY_MAX_DB := -20.0
const MIC_SENSITIVITY_DEFAULT_DB := -38.0
const MOUSE_SENSITIVITY_MIN := 0.25
const MOUSE_SENSITIVITY_MAX := 3.0
const MOUSE_SENSITIVITY_DEFAULT := 1.0
## Linear volume treated as silence (-80 dB) so a 0 % slider never hits -inf.
const SILENCE_LINEAR := 0.0001

const BUS_KEYS := {
	"Master": "master_volume",
	"Music": "music_volume",
	"Ambience": "ambience_volume",
	"SFX": "sfx_volume",
	"Voice": "voice_volume",
	"UI": "ui_volume",
}
const SETTING_KEYS := [
	"master_volume", "music_volume", "ambience_volume", "sfx_volume", "voice_volume", "ui_volume",
	"mic_input_gain_db", "mic_sensitivity_db", "mouse_sensitivity",
]

## Persisted file (tests point this at a temp file before mutating anything).
var settings_path: String = SETTINGS_PATH

var _suspend_side_effects: bool = false

# ===========================================================================
# Persisted values (setters clamp, apply live, emit and save)
# ===========================================================================

var master_volume: float = VOLUME_DEFAULT:
	set(value):
		var v: float = clampf(value, VOLUME_MIN, VOLUME_MAX)
		var prev: float = master_volume
		master_volume = v
		_after_change("master_volume", prev, v)

var music_volume: float = VOLUME_DEFAULT:
	set(value):
		var v: float = clampf(value, VOLUME_MIN, VOLUME_MAX)
		var prev: float = music_volume
		music_volume = v
		_after_change("music_volume", prev, v)

var ambience_volume: float = VOLUME_DEFAULT:
	set(value):
		var v: float = clampf(value, VOLUME_MIN, VOLUME_MAX)
		var prev: float = ambience_volume
		ambience_volume = v
		_after_change("ambience_volume", prev, v)

var sfx_volume: float = VOLUME_DEFAULT:
	set(value):
		var v: float = clampf(value, VOLUME_MIN, VOLUME_MAX)
		var prev: float = sfx_volume
		sfx_volume = v
		_after_change("sfx_volume", prev, v)

var voice_volume: float = VOLUME_DEFAULT:
	set(value):
		var v: float = clampf(value, VOLUME_MIN, VOLUME_MAX)
		var prev: float = voice_volume
		voice_volume = v
		_after_change("voice_volume", prev, v)

var ui_volume: float = VOLUME_DEFAULT:
	set(value):
		var v: float = clampf(value, VOLUME_MIN, VOLUME_MAX)
		var prev: float = ui_volume
		ui_volume = v
		_after_change("ui_volume", prev, v)

## Microphone input gain in dB applied before VAD (pre-VAD boost, -24..+24).
var mic_input_gain_db: float = MIC_INPUT_GAIN_DEFAULT_DB:
	set(value):
		var v: float = clampf(value, MIC_INPUT_GAIN_MIN_DB, MIC_INPUT_GAIN_MAX_DB)
		var prev: float = mic_input_gain_db
		mic_input_gain_db = v
		_after_change("mic_input_gain_db", prev, v)

## VAD threshold in dBFS (-70..-20, default -38); lower = more sensitive.
var mic_sensitivity_db: float = MIC_SENSITIVITY_DEFAULT_DB:
	set(value):
		var v: float = clampf(value, MIC_SENSITIVITY_MIN_DB, MIC_SENSITIVITY_MAX_DB)
		var prev: float = mic_sensitivity_db
		mic_sensitivity_db = v
		_after_change("mic_sensitivity_db", prev, v)

## First-person mouse look multiplier (0.25..3.0, default 1.0).
var mouse_sensitivity: float = MOUSE_SENSITIVITY_DEFAULT:
	set(value):
		var v: float = clampf(value, MOUSE_SENSITIVITY_MIN, MOUSE_SENSITIVITY_MAX)
		var prev: float = mouse_sensitivity
		mouse_sensitivity = v
		_after_change("mouse_sensitivity", prev, v)


# ===========================================================================
# Lifecycle
# ===========================================================================

func _ready() -> void:
	# Default file only; a fresh install (no settings.cfg) starts from the defaults.
	load_settings()
	apply_all()


# ===========================================================================
# Getters / setters (bus-oriented helpers)
# ===========================================================================

func set_volume(bus_name: String, linear: float) -> void:
	match bus_name:
		"Master":
			master_volume = linear
		"Music":
			music_volume = linear
		"Ambience":
			ambience_volume = linear
		"SFX":
			sfx_volume = linear
		"Voice":
			voice_volume = linear
		"UI":
			ui_volume = linear
		_:
			pass


func get_volume(bus_name: String) -> float:
	match bus_name:
		"Master":
			return master_volume
		"Music":
			return music_volume
		"Ambience":
			return ambience_volume
		"SFX":
			return sfx_volume
		"Voice":
			return voice_volume
		"UI":
			return ui_volume
	return 0.0


func set_mic_input_gain_db(db: float) -> void:
	mic_input_gain_db = db


func get_mic_input_gain_db() -> float:
	return mic_input_gain_db


func set_mic_sensitivity_db(db: float) -> void:
	mic_sensitivity_db = db


func get_mic_sensitivity_db() -> float:
	return mic_sensitivity_db


func set_mouse_sensitivity(value: float) -> void:
	mouse_sensitivity = value


func get_mouse_sensitivity() -> float:
	return mouse_sensitivity


# ===========================================================================
# Apply / reset / snapshot
# ===========================================================================

## Re-applies every mixer bus and pushes the microphone settings into VoiceService.
func apply_all() -> void:
	for bus_name in AUDIO_BUSES:
		_apply_bus_volume(str(bus_name), get_volume(str(bus_name)))
	_sync_voice_service()


## Restores every setting to its default, applies it live and saves.
func reset_defaults() -> void:
	_set_all_values({
		"master_volume": VOLUME_DEFAULT,
		"music_volume": VOLUME_DEFAULT,
		"ambience_volume": VOLUME_DEFAULT,
		"sfx_volume": VOLUME_DEFAULT,
		"voice_volume": VOLUME_DEFAULT,
		"ui_volume": VOLUME_DEFAULT,
		"mic_input_gain_db": MIC_INPUT_GAIN_DEFAULT_DB,
		"mic_sensitivity_db": MIC_SENSITIVITY_DEFAULT_DB,
		"mouse_sensitivity": MOUSE_SENSITIVITY_DEFAULT,
	})
	apply_all()
	for key in SETTING_KEYS:
		settings_changed.emit(str(key), get(str(key)))
	save_settings()


## Diagnostics / tests: every setting value plus the live mixer bus dB read-out.
func get_settings_snapshot() -> Dictionary:
	var bus_db: Dictionary = {}
	for bus_name_v in AUDIO_BUSES:
		var bus_name: String = str(bus_name_v)
		var idx: int = AudioServer.get_bus_index(bus_name)
		bus_db[bus_name] = AudioServer.get_bus_volume_db(idx) if idx >= 0 else 0.0
	return {
		"master_volume": master_volume,
		"music_volume": music_volume,
		"ambience_volume": ambience_volume,
		"sfx_volume": sfx_volume,
		"voice_volume": voice_volume,
		"ui_volume": ui_volume,
		"mic_input_gain_db": mic_input_gain_db,
		"mic_sensitivity_db": mic_sensitivity_db,
		"mouse_sensitivity": mouse_sensitivity,
		"bus_db": bus_db,
		"settings_path": settings_path,
	}


# ===========================================================================
# Persistence
# ===========================================================================

## Loads settings from `path_override` (or settings_path). A missing/corrupt file falls back to
## defaults; invalid or out-of-range values are clamped. Applies live, never saves here.
## Returns true only when an existing file was parsed (even if some values needed clamping).
func load_settings(path_override: String = "") -> bool:
	var path: String = path_override if path_override != "" else settings_path
	var values: Dictionary = _default_values()
	var ok: bool = false
	if FileAccess.file_exists(path):
		var cfg := ConfigFile.new()
		var err: int = cfg.load(path)
		if err == OK:
			ok = true
			for bus_name_v in AUDIO_BUSES:
				var bus_name: String = str(bus_name_v)
				var key: String = str(BUS_KEYS[bus_name])
				values[key] = _read_float(cfg, "audio", key, float(values[key]), VOLUME_MIN, VOLUME_MAX)
			values["mic_input_gain_db"] = _read_float(cfg, "input", "mic_input_gain_db", MIC_INPUT_GAIN_DEFAULT_DB, MIC_INPUT_GAIN_MIN_DB, MIC_INPUT_GAIN_MAX_DB)
			values["mic_sensitivity_db"] = _read_float(cfg, "input", "mic_sensitivity_db", MIC_SENSITIVITY_DEFAULT_DB, MIC_SENSITIVITY_MIN_DB, MIC_SENSITIVITY_MAX_DB)
			values["mouse_sensitivity"] = _read_float(cfg, "input", "mouse_sensitivity", MOUSE_SENSITIVITY_DEFAULT, MOUSE_SENSITIVITY_MIN, MOUSE_SENSITIVITY_MAX)
	_set_all_values(values)
	apply_all()
	return ok


## Writes settings to `path_override` (or settings_path), creating parent directories.
func save_settings(path_override: String = "") -> bool:
	var path: String = path_override if path_override != "" else settings_path
	var dir_path: String = path.get_base_dir()
	if dir_path != "" and dir_path != "user://" and dir_path != "res://" and not DirAccess.dir_exists_absolute(dir_path):
		DirAccess.make_dir_recursive_absolute(dir_path)
	var cfg := ConfigFile.new()
	for bus_name_v in AUDIO_BUSES:
		var key: String = str(BUS_KEYS[str(bus_name_v)])
		cfg.set_value("audio", key, get(key))
	cfg.set_value("input", "mic_input_gain_db", mic_input_gain_db)
	cfg.set_value("input", "mic_sensitivity_db", mic_sensitivity_db)
	cfg.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	return cfg.save(path) == OK


# ===========================================================================
# Internals
# ===========================================================================

func _default_values() -> Dictionary:
	return {
		"master_volume": VOLUME_DEFAULT,
		"music_volume": VOLUME_DEFAULT,
		"ambience_volume": VOLUME_DEFAULT,
		"sfx_volume": VOLUME_DEFAULT,
		"voice_volume": VOLUME_DEFAULT,
		"ui_volume": VOLUME_DEFAULT,
		"mic_input_gain_db": MIC_INPUT_GAIN_DEFAULT_DB,
		"mic_sensitivity_db": MIC_SENSITIVITY_DEFAULT_DB,
		"mouse_sensitivity": MOUSE_SENSITIVITY_DEFAULT,
	}


## Assigns every persisted value with side effects suspended (callers apply/save explicitly).
func _set_all_values(values: Dictionary) -> void:
	_suspend_side_effects = true
	master_volume = float(values.get("master_volume", VOLUME_DEFAULT))
	music_volume = float(values.get("music_volume", VOLUME_DEFAULT))
	ambience_volume = float(values.get("ambience_volume", VOLUME_DEFAULT))
	sfx_volume = float(values.get("sfx_volume", VOLUME_DEFAULT))
	voice_volume = float(values.get("voice_volume", VOLUME_DEFAULT))
	ui_volume = float(values.get("ui_volume", VOLUME_DEFAULT))
	mic_input_gain_db = float(values.get("mic_input_gain_db", MIC_INPUT_GAIN_DEFAULT_DB))
	mic_sensitivity_db = float(values.get("mic_sensitivity_db", MIC_SENSITIVITY_DEFAULT_DB))
	mouse_sensitivity = float(values.get("mouse_sensitivity", MOUSE_SENSITIVITY_DEFAULT))
	_suspend_side_effects = false


## Property setter tail: applies live, emits and saves only on a real change.
func _after_change(key: String, prev: float, value: float) -> void:
	if _suspend_side_effects:
		return
	if is_equal_approx(prev, value):
		return
	_apply_key(key)
	settings_changed.emit(key, value)
	save_settings()


func _apply_key(key: String) -> void:
	if BUS_KEYS.values().has(key):
		for bus_name_v in BUS_KEYS.keys():
			if str(BUS_KEYS[bus_name_v]) == key:
				_apply_bus_volume(str(bus_name_v), get_volume(str(bus_name_v)))
				return
	elif key == "mic_input_gain_db" or key == "mic_sensitivity_db":
		_sync_voice_service()


## Linear 0..1 -> dB on the named bus; 0 maps to -80 dB. Unknown buses are skipped.
func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var db: float = linear_to_db(maxf(clampf(linear, VOLUME_MIN, VOLUME_MAX), SILENCE_LINEAR))
	AudioServer.set_bus_volume_db(idx, db)


## Mirrors microphone gain + VAD threshold into VoiceService when it exposes those properties.
func _sync_voice_service() -> void:
	var vs: Node = _find_autoload("VoiceService")
	if vs == null:
		return
	if _has_property(vs, "mic_input_gain_db"):
		vs.set("mic_input_gain_db", mic_input_gain_db)
	if _has_property(vs, "vad_threshold_db"):
		vs.set("vad_threshold_db", mic_sensitivity_db)


## Looks up an autoload through the active SceneTree root. Works even before this node has
## entered the tree (standalone `-s` startup), where absolute get_node() paths are rejected.
func _find_autoload(autoload_name: String) -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var tree_root: Window = (loop as SceneTree).root
		if tree_root != null:
			var n: Node = tree_root.get_node_or_null(autoload_name)
			if n != null:
				return n
	return null


func _has_property(obj: Object, prop_name: String) -> bool:
	if obj == null:
		return false
	for p in obj.get_property_list():
		if typeof(p) == TYPE_DICTIONARY and str((p as Dictionary).get("name", "")) == prop_name:
			return true
	return false


func _read_float(cfg: ConfigFile, section: String, key: String, fallback: float, lo: float, hi: float) -> float:
	var raw: Variant = cfg.get_value(section, key, fallback)
	var num: float = fallback
	match typeof(raw):
		TYPE_FLOAT, TYPE_INT:
			num = float(raw)
		TYPE_STRING:
			var s: String = (raw as String).strip_edges()
			if s.is_valid_float():
				num = s.to_float()
	if is_nan(num) or is_inf(num):
		num = fallback
	return clampf(num, lo, hi)
