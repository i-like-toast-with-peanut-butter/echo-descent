extends Node
## SaveManager — autoload (UIAndSaveSystemAgent).
## JSON run slots 1..3 stored under user://saves/run_slot_<slot>.json.
## Contract: ROADMAP §5.7. Corrupt or missing files never crash; they surface
## as {} from load_run() and as exists=false (+ error) from list_saves().

const SAVE_VERSION := 1
const SAVE_DIR := "user://saves"
const SAVE_SLOT_MIN := 1
const SAVE_SLOT_MAX := 3


func _valid_slot(slot: int) -> bool:
	return slot >= SAVE_SLOT_MIN and slot <= SAVE_SLOT_MAX


func slot_path(slot: int) -> String:
	return "%s/run_slot_%d.json" % [SAVE_DIR, slot]


func ensure_save_dir() -> bool:
	var abs_dir: String = ProjectSettings.globalize_path(SAVE_DIR)
	if DirAccess.dir_exists_absolute(abs_dir):
		return true
	var err: int = DirAccess.make_dir_recursive_absolute(abs_dir)
	if err != OK and not DirAccess.dir_exists_absolute(abs_dir):
		push_warning("SaveManager: could not create save directory (%d)" % err)
		return false
	return true


func has_save(slot: int) -> bool:
	if not _valid_slot(slot):
		return false
	return FileAccess.file_exists(slot_path(slot))


func save_run(slot: int, state: Dictionary) -> bool:
	if not _valid_slot(slot):
		return false
	if not ensure_save_dir():
		return false
	# Store verbatim, only adding metadata the caller did not supply.
	var data: Dictionary = state.duplicate(true)
	if not data.has("version"):
		data["version"] = SAVE_VERSION
	if not data.has("saved_at") or str(data.get("saved_at", "")) == "":
		data["saved_at"] = Time.get_datetime_string_from_system(true)
	var text: String = JSON.stringify(data, "\t", false)
	if text == "":
		return false
	var target_path: String = slot_path(slot)
	var tmp_path: String = target_path + ".tmp"
	var target_abs: String = ProjectSettings.globalize_path(target_path)
	var tmp_abs: String = ProjectSettings.globalize_path(tmp_path)
	if not _write_text(tmp_path, text):
		# Last-ditch: write straight to the target.
		return _write_text(target_path, text)
	# Remove any previous file first (Windows rename fails on an existing target).
	if FileAccess.file_exists(target_path):
		DirAccess.remove_absolute(target_abs)
	var err: int = DirAccess.rename_absolute(tmp_abs, target_abs)
	if err != OK:
		# Fallback for filesystems where rename fails: direct write.
		DirAccess.remove_absolute(tmp_abs)
		return _write_text(target_path, text)
	return true


func load_run(slot: int) -> Dictionary:
	if not _valid_slot(slot):
		return {}
	var path: String = slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = _read_json(path)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return (parsed as Dictionary)


func list_saves() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot in range(SAVE_SLOT_MIN, SAVE_SLOT_MAX + 1):
		out.append(_describe_slot(slot))
	return out


func delete_save(slot: int) -> bool:
	if not _valid_slot(slot):
		return false
	var path: String = slot_path(slot)
	var abs_path: String = ProjectSettings.globalize_path(path)
	var tmp_abs: String = ProjectSettings.globalize_path(path + ".tmp")
	if FileAccess.file_exists(path + ".tmp"):
		DirAccess.remove_absolute(tmp_abs)
	if not FileAccess.file_exists(path):
		return true
	var err: int = DirAccess.remove_absolute(abs_path)
	return err == OK and not FileAccess.file_exists(path)


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _describe_slot(slot: int) -> Dictionary:
	var base: Dictionary = {
		"slot": slot,
		"exists": false,
		"floor_depth": 0,
		"seed": 0,
		"saved_at": "",
		"players": 0,
		"research": 0,
		"scrap": 0,
		"version": 0,
	}
	var path: String = slot_path(slot)
	if not FileAccess.file_exists(path):
		return base
	var parsed: Variant = _read_json(path)
	if typeof(parsed) != TYPE_DICTIONARY:
		base["error"] = "corrupt"
		return base
	var data: Dictionary = parsed as Dictionary
	base["exists"] = true
	base["floor_depth"] = _as_int(data.get("floor_depth", 0), 0)
	base["seed"] = _as_int(data.get("seed", 0), 0)
	base["saved_at"] = _as_str(data.get("saved_at", ""))
	base["research"] = _as_int(data.get("research", 0), 0)
	base["scrap"] = _as_int(data.get("scrap", 0), 0)
	base["version"] = _as_int(data.get("version", 0), 0)
	var players_v: Variant = data.get("players", null)
	if typeof(players_v) == TYPE_DICTIONARY:
		base["players"] = (players_v as Dictionary).size()
	elif typeof(players_v) == TYPE_ARRAY:
		base["players"] = (players_v as Array).size()
	else:
		base["players"] = 0
	return base


func _read_json(path: String) -> Variant:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text: String = f.get_as_text()
	f.close()
	if text.strip_edges() == "":
		return null
	var json := JSON.new()
	var err: int = json.parse(text)
	if err != OK:
		return null
	return json.data


func _write_text(path: String, text: String) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("SaveManager: could not open %s for writing (%d)" % [path, FileAccess.get_open_error()])
		return false
	f.store_string(text)
	f.flush()
	f.close()
	return true


func _as_int(value: Variant, default_value: int) -> int:
	match typeof(value):
		TYPE_INT:
			return int(value)
		TYPE_FLOAT:
			return int(round(float(value)))
		TYPE_BOOL:
			return 1 if bool(value) else 0
		TYPE_STRING, TYPE_STRING_NAME:
			var s: String = str(value).strip_edges()
			if s.is_valid_int():
				return s.to_int()
			if s.is_valid_float():
				return int(round(s.to_float()))
			return default_value
	return default_value


func _as_str(value: Variant) -> String:
	match typeof(value):
		TYPE_NIL:
			return ""
		TYPE_STRING, TYPE_STRING_NAME:
			return str(value)
		TYPE_INT, TYPE_FLOAT, TYPE_BOOL:
			return str(value)
	return ""
