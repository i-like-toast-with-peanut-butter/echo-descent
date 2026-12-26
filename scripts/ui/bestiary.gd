class_name Bestiary
extends RefCounted
## Bestiary — auto-discovers every BaseEnemy / BaseTrap subclass in the project.
## Contract: ROADMAP §5.13. Never references BaseEnemy/BaseTrap class names
## directly (only by string) so it stays safe to load early / in isolation.

const CATEGORY_ENEMY := "enemy"
const CATEGORY_TRAP := "trap"
const ENEMY_BASE_NAMES: Array[String] = ["BaseEnemy", "base_enemy"]
const TRAP_BASE_NAMES: Array[String] = ["BaseTrap", "base_trap"]
const SCAN_DIRS: Array[String] = ["res://scripts/enemies", "res://scripts/traps"]


## Returns every discovered entry sorted enemies-first, then alphabetical.
## Entry shape: {class, name, category, lore, survival_tips: Array[String],
## display_name, script_path}
static func scan_entries() -> Array[Dictionary]:
	var base_map: Dictionary = {}
	var path_map: Dictionary = {}
	var class_list: Array = []
	if ProjectSettings.has_method("get_global_class_list"):
		var raw_list: Variant = ProjectSettings.get_global_class_list()
		if typeof(raw_list) == TYPE_ARRAY:
			class_list = raw_list as Array
	for item in class_list:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = item as Dictionary
		var cname: String = str(rec.get("class", ""))
		if cname == "":
			continue
		base_map[cname] = str(rec.get("base", ""))
		path_map[cname] = str(rec.get("path", ""))

	# script path -> {class, path, category}
	var candidates: Dictionary = {}
	var ordered_paths: Array[String] = []

	# 1) Global class list resolution (works for classes nested to any depth).
	for cname_v in path_map.keys():
		var cname: String = str(cname_v)
		if cname == "BaseEnemy" or cname == "BaseTrap":
			continue
		var script_path: String = str(path_map.get(cname, ""))
		if script_path == "":
			continue
		var category: String = _chain_category(str(base_map.get(cname, "")), base_map)
		if category == "":
			continue
		if not candidates.has(script_path):
			candidates[script_path] = {"class": cname, "path": script_path, "category": category}
			ordered_paths.append(script_path)

	# 2) Directory fallback: covers a stale/missing global class cache.
	for dir_path in SCAN_DIRS:
		var dir: DirAccess = DirAccess.open(dir_path)
		if dir == null:
			continue
		var files: PackedStringArray = dir.get_files()
		for file_name_v in files:
			var file_name: String = str(file_name_v)
			if not file_name.ends_with(".gd"):
				continue
			var script_path: String = dir_path + "/" + file_name
			if candidates.has(script_path):
				continue
			var script: Script = _load_script(script_path)
			if script == null:
				continue
			var category: String = _category_from_script(script)
			if category == "":
				continue
			var cname: String = str(script.get_global_name())
			if cname == "":
				cname = file_name.trim_suffix(".gd").to_pascal_case()
			candidates[script_path] = {"class": cname, "path": script_path, "category": category}
			ordered_paths.append(script_path)

	var entries: Array[Dictionary] = []
	var seen_classes: Dictionary = {}
	for script_path in ordered_paths:
		var cand: Dictionary = candidates[script_path]
		var entry: Dictionary = _build_entry(cand)
		if entry.is_empty():
			continue
		var key: String = str(entry.get("class", ""))
		if seen_classes.has(key):
			continue
		seen_classes[key] = true
		entries.append(entry)

	entries.sort_custom(_compare_entries)
	return entries


## All entries belonging to one category ("enemy" or "trap"), sorted by name.
static func scan_by_category(category: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in scan_entries():
		if str(entry.get("category", "")) == category:
			out.append(entry)
	return out


## Convenience counts: {"enemy": n, "trap": n, "total": n}
static func count_entries() -> Dictionary:
	var counts: Dictionary = {"enemy": 0, "trap": 0, "total": 0}
	for entry in scan_entries():
		var cat: String = str(entry.get("category", ""))
		if counts.has(cat):
			counts[cat] = int(counts[cat]) + 1
		counts["total"] = int(counts["total"]) + 1
	return counts


static func category_rank(category: String) -> int:
	if category == CATEGORY_ENEMY:
		return 0
	if category == CATEGORY_TRAP:
		return 1
	return 2


static func _compare_entries(a: Dictionary, b: Dictionary) -> bool:
	var ra: int = category_rank(str(a.get("category", "")))
	var rb: int = category_rank(str(b.get("category", "")))
	if ra != rb:
		return ra < rb
	var na: String = str(a.get("name", "")).to_lower()
	var nb: String = str(b.get("name", "")).to_lower()
	if na != nb:
		return na < nb
	return str(a.get("class", "")) < str(b.get("class", ""))


static func _chain_category(base_name: String, base_map: Dictionary, max_depth: int = 24) -> String:
	var cur: String = base_name
	var depth: int = 0
	while cur != "" and depth < max_depth:
		if cur == "BaseEnemy":
			return CATEGORY_ENEMY
		if cur == "BaseTrap":
			return CATEGORY_TRAP
		if not base_map.has(cur):
			return ""
		cur = str(base_map[cur])
		depth += 1
	return ""


static func _category_from_script(script: Script) -> String:
	var cur: Script = script
	var depth: int = 0
	while cur != null and depth < 24:
		var base_script: Script = cur.get_base_script()
		if base_script == null:
			return ""
		var gname: String = str(base_script.get_global_name())
		if gname == "BaseEnemy":
			return CATEGORY_ENEMY
		if gname == "BaseTrap":
			return CATEGORY_TRAP
		if gname == "":
			var fname: String = base_script.resource_path.get_file().get_basename().to_lower()
			if ENEMY_BASE_NAMES.has(fname):
				return CATEGORY_ENEMY
			if TRAP_BASE_NAMES.has(fname):
				return CATEGORY_TRAP
		cur = base_script
		depth += 1
	return ""


static func _load_script(path: String) -> Script:
	if path == "" or not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	if res == null or not (res is Script):
		return null
	return res as Script


static func _build_entry(cand: Dictionary) -> Dictionary:
	var script_path: String = str(cand.get("path", ""))
	var cname: String = str(cand.get("class", ""))
	var category: String = str(cand.get("category", ""))
	var script: Script = _load_script(script_path)
	if script == null:
		return {}
	if not script.can_instantiate():
		return {}
	# Trust the loaded script's real inheritance chain over a possibly stale cache entry.
	var resolved_category: String = _category_from_script(script)
	if resolved_category != "":
		category = resolved_category
	if category != CATEGORY_ENEMY and category != CATEGORY_TRAP:
		return {}
	var inst: Variant = script.new()
	if inst == null:
		return {}
	var raw_entry: Dictionary = {}
	var inst_obj: Object = inst as Object
	if inst_obj != null and inst_obj.has_method("get_bestiary_entry"):
		var raw: Variant = inst_obj.call("get_bestiary_entry")
		if typeof(raw) == TYPE_DICTIONARY:
			raw_entry = raw as Dictionary
	# Free the probe instance (enemies/traps are Nodes, never left in the tree).
	if inst is Node:
		(inst as Node).free()
	elif inst is RefCounted:
		inst = null
	if raw_entry.is_empty():
		return {}

	var display_name: String = _to_text(raw_entry.get("name", ""))
	if display_name == "":
		display_name = _to_text(raw_entry.get("display_name", ""))
	if display_name == "":
		display_name = _humanize(cname)
	var lore: String = _to_text(raw_entry.get("lore", ""))
	if lore == "":
		lore = "No field notes on record yet. Survive it and the manual will remember."
	var tips: Array[String] = []
	var raw_tips: Variant = raw_entry.get("survival_tips", [])
	if typeof(raw_tips) == TYPE_ARRAY:
		for tip in (raw_tips as Array):
			var line: String = _to_text(tip)
			if line != "":
				tips.append(line)
	elif typeof(raw_tips) == TYPE_PACKED_STRING_ARRAY:
		var packed_tips: PackedStringArray = raw_tips
		for tip in packed_tips:
			var line2: String = str(tip)
			if line2 != "":
				tips.append(line2)
	elif typeof(raw_tips) == TYPE_STRING:
		var line3: String = str(raw_tips)
		if line3 != "":
			tips.append(line3)
	return {
		"class": cname,
		"name": display_name,
		"display_name": display_name,
		"category": category,
		"lore": lore,
		"survival_tips": tips,
		"script_path": script_path,
	}


static func _to_text(value: Variant) -> String:
	match typeof(value):
		TYPE_STRING, TYPE_STRING_NAME:
			return str(value).strip_edges()
	return ""


static func _humanize(cname: String) -> String:
	var out: String = ""
	for ch in cname:
		if ch == "_":
			out += " "
		else:
			out += ch
	return out.strip_edges()
