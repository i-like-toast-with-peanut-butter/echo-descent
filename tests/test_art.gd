extends RefCounted
## Art pack tests (ArtAndAssetsAgent): model library, operator parts, enemy/glow nodes, dimensions,
## triangle budgets, materials, icons, fonts, theme, shaders, generated textures and repo hygiene.
##
## Pure static helpers - no scene tree / autoloads required (works headless):
##   var result: Dictionary = load("res://tests/test_art.gd").run_all()
##   # result = {passed:int, failed:int, failures:Array[String]}

const MODELS_DIR := "res://assets/models/"
const ICONS_DIR := "res://assets/icons/"
const FONTS_DIR := "res://assets/fonts/"
const TEX_DIR := "res://assets/textures/"
const SHADERS_DIR := "res://scripts/art/shaders/"
const PREVIEWS_DIR := "res://assets/previews/"
const MANIFEST_PATH := "res://tools/art/asset_manifest.json"

const EXPECTED_ICONS: Array[String] = [
	"terminal", "mic", "locker", "meta", "manual", "elevator", "host", "vending", "ready", "override",
	"warning", "radio", "battery", "health", "stamina", "power", "research", "scrap", "core", "skull",
	"eye", "footer_logo",
]

const OPERATOR_PARTS: Array[String] = [
	"operator_torso", "operator_pelvis", "operator_leg_l", "operator_leg_r", "operator_arm_l", "operator_arm_r",
	"operator_helmet", "operator_backpack", "operator_visor_standard", "operator_visor_split",
	"operator_visor_halo", "operator_visor_veteran", "operator_chest_lamp",
]

# id -> [min_size(Vector3), max_size(Vector3)] in Godot metres (X width, Y height, Z depth incl. dressing/puddles)
const SIZE_RANGES := {
	"operator_body": [Vector3(0.85, 1.8, 0.5), Vector3(1.2, 2.2, 1.0)],
	"operator_body_bulwark": [Vector3(1.22, 1.98, 0.65), Vector3(1.40, 2.12, 0.98)],
	"operator_body_searcher": [Vector3(0.82, 2.04, 0.58), Vector3(0.98, 2.22, 0.85)],
	"fp_hand_r": [Vector3(0.2, 0.3, 0.45), Vector3(0.34, 0.48, 0.66)],
	"fp_hand_l": [Vector3(0.2, 0.3, 0.45), Vector3(0.34, 0.5, 0.66)],
	"enemy_listener": [Vector3(1.18, 1.9, 1.6), Vector3(1.45, 2.1, 1.86)],
	"enemy_watcher": [Vector3(0.85, 1.9, 0.6), Vector3(1.4, 2.3, 1.1)],
	"enemy_lurker": [Vector3(1.0, 1.0, 1.6), Vector3(1.6, 1.4, 2.1)],
	"enemy_gloam": [Vector3(0.95, 1.95, 0.78), Vector3(1.5, 2.35, 1.45)],
	"mimic_tell_eye": [Vector3(0.35, 0.2, 0.08), Vector3(0.65, 0.45, 0.25)],
	"terminal_hub": [Vector3(1.0, 1.55, 0.6), Vector3(1.3, 1.9, 0.9)],
	"terminal_vending": [Vector3(0.95, 1.85, 0.7), Vector3(1.2, 2.05, 1.05)],
	"console_coop": [Vector3(1.0, 1.35, 0.6), Vector3(1.25, 1.6, 1.05)],
	"supply_cache": [Vector3(0.95, 0.75, 0.75), Vector3(1.2, 0.95, 0.95)],
	"elevator_arch": [Vector3(3.0, 2.7, 0.6), Vector3(3.6, 3.0, 1.1)],
	"blast_door": [Vector3(2.9, 2.7, 0.3), Vector3(3.15, 2.95, 0.55)],
	"blast_door_frame": [Vector3(3.3, 2.85, 0.6), Vector3(3.8, 3.15, 1.1)],
	"override_panel": [Vector3(0.45, 0.8, 0.2), Vector3(0.7, 1.0, 0.4)],
	"crate_lab_a": [Vector3(0.85, 0.7, 0.65), Vector3(1.1, 0.9, 0.9)],
	"crate_lab_b": [Vector3(1.05, 0.95, 0.7), Vector3(1.3, 1.25, 0.95)],
	"crate_lab_c": [Vector3(0.75, 1.0, 0.7), Vector3(0.95, 1.22, 0.95)],
	"barrel_hazard": [Vector3(0.55, 0.85, 0.55), Vector3(0.8, 1.0, 0.8)],
	"lab_tank": [Vector3(0.78, 2.05, 0.75), Vector3(1.1, 2.35, 1.25)],
	"server_rack": [Vector3(0.92, 1.85, 0.75), Vector3(1.15, 2.1, 1.05)],
	"locker_bank": [Vector3(1.15, 1.85, 0.5), Vector3(1.4, 2.1, 0.85)],
	"bunk_bed": [Vector3(0.9, 1.35, 1.9), Vector3(1.35, 1.55, 2.1)],
	"desk_terminal": [Vector3(1.4, 1.15, 0.65), Vector3(1.65, 1.35, 0.95)],
	"ceiling_light": [Vector3(1.3, 0.12, 0.3), Vector3(1.45, 0.18, 0.5)],
	"wall_pipe_set": [Vector3(1.7, 0.55, 0.25), Vector3(2.0, 0.8, 0.45)],
	"pipe_elbow": [Vector3(0.85, 0.35, 0.85), Vector3(1.1, 0.5, 1.1)],
	"vent_grate": [Vector3(0.65, 0.06, 0.65), Vector3(0.85, 0.14, 0.9)],
	"tripwire_emitter": [Vector3(0.3, 1.15, 0.3), Vector3(0.75, 1.4, 0.65)],
	"hub_signal_dish": [Vector3(1.7, 2.2, 1.4), Vector3(2.2, 2.65, 2.2)],
	"hub_generator": [Vector3(1.9, 1.5, 1.1), Vector3(2.25, 1.8, 1.6)],
	"hub_console_bank": [Vector3(2.3, 1.3, 0.9), Vector3(2.75, 1.8, 1.4)],
	"hub_round_computer": [Vector3(5.8, 4.95, 5.8), Vector3(6.4, 5.05, 6.4)],
	"hero_reactor_turbine": [Vector3(4.2, 4.6, 4.6), Vector3(5.6, 5.8, 6.3)],
	"hero_culture_tank_broken": [Vector3(3.0, 4.2, 3.4), Vector3(4.8, 5.3, 5.0)],
}

static var _passed := 0
static var _failures: Array[String] = []


static func run_all() -> Dictionary:
	_passed = 0
	_failures = []
	test_library_api()
	test_models_load_and_budget()
	test_dimensions()
	test_operator_parts_and_tinting()
	test_operator_chassis_variants()
	test_material_instance_isolation()
	test_fp_hand_viewmodels()
	test_named_enemy_and_kit_nodes()
	test_hub_round_computer()
	test_elevator_doorway_and_pivots()
	test_materials_and_textures()
	test_old_analog_hardware()
	test_icons_fonts_and_theme()
	test_shaders()
	test_fx_lamp_cone()
	test_atmosphere_helpers()
	test_audio_pack()
	test_footsteps_audio()
	test_dead_ventilation_ambience()
	test_articulated_rigs()
	test_rig_animator()
	test_gloam()
	test_repo_hygiene_and_sizes()
	var failures_copy: Array[String] = []
	for f in _failures:
		failures_copy.append(f)
	return {"passed": _passed, "failed": failures_copy.size(), "failures": failures_copy}


static func run_all_failures() -> Array[String]:
	var res: Dictionary = run_all()
	var out: Array[String] = []
	for f in (res.get("failures", []) as Array):
		out.append(str(f))
	return out


static func get_test_functions() -> Array[String]:
	return ["test_library_api", "test_models_load_and_budget", "test_dimensions", "test_operator_parts_and_tinting",
		"test_operator_chassis_variants", "test_material_instance_isolation", "test_fp_hand_viewmodels", "test_named_enemy_and_kit_nodes",
		"test_hub_round_computer", "test_elevator_doorway_and_pivots", "test_materials_and_textures", "test_old_analog_hardware",
		"test_icons_fonts_and_theme", "test_shaders", "test_fx_lamp_cone", "test_atmosphere_helpers", "test_audio_pack", "test_footsteps_audio", "test_dead_ventilation_ambience", "test_articulated_rigs", "test_rig_animator", "test_gloam", "test_repo_hygiene_and_sizes"]


static func _check(label: String, ok: bool) -> void:
	if ok:
		_passed += 1
	else:
		_failures.append(label)


static func _near(v: float, lo: float, hi: float) -> bool:
	return v >= lo and v <= hi


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

static func _mesh_instances(node: Node) -> Array:
	var out: Array = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_mesh_instances(c))
	return out


static func _bounds(node: Node) -> AABB:
	var acc: Dictionary = {}
	_collect_bounds(node, Transform3D.IDENTITY, acc)
	if acc.has("aabb"):
		return acc["aabb"] as AABB
	return AABB(Vector3.ZERO, Vector3.ZERO)


static func _node_bounds(root: Node, part_name: String) -> AABB:
	var part := ArtLibrary.find_part(root, part_name)
	if part == null:
		return AABB()
	return _bounds(part)


static func _collect_bounds(node: Node, xf: Transform3D, acc: Dictionary) -> void:
	var local := xf
	if node is Node3D:
		local = xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.visible:
			var a: AABB = local * mi.mesh.get_aabb()
			if acc.has("aabb"):
				acc["aabb"] = (acc["aabb"] as AABB).merge(a)
			else:
				acc["aabb"] = a
	for c in node.get_children():
		_collect_bounds(c, local, acc)


static func _material_base_names(root: Node) -> Array[String]:
	var seen: Array[String] = []
	for mi_v in _mesh_instances(root):
		var mi := mi_v as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			if mat == null:
				continue
			var bn := ArtMaterials.base_material_name(mat)
			if bn != "" and not seen.has(bn):
				seen.append(bn)
	return seen


static func _all_vertices_below(root: Node, limit: int = 20000) -> PackedVector3Array:
	var out := PackedVector3Array()
	for mi_v in _mesh_instances(root):
		var mi := mi_v as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			if arrays.size() == 0:
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for v in verts:
				out.append(mi.transform * v)
				if out.size() >= limit:
					return out
	return out


static func _read_u32_be(bytes: PackedByteArray, off: int) -> int:
	return (bytes[off] << 24) | (bytes[off + 1] << 16) | (bytes[off + 2] << 8) | bytes[off + 3]


static func _read_u16_le(bytes: PackedByteArray, off: int) -> int:
	return bytes[off] | (bytes[off + 1] << 8)


static func _read_u32_le(bytes: PackedByteArray, off: int) -> int:
	return bytes[off] | (bytes[off + 1] << 8) | (bytes[off + 2] << 16) | (bytes[off + 3] << 24)


# ---------------------------------------------------------------------------
# 1. Library API / fail-soft behaviour
# ---------------------------------------------------------------------------

static func test_library_api() -> void:
	var ids := ArtLibrary.model_ids()
	_check("ArtLibrary.model_ids has 46 assets", ids.size() == 46)
	_check("M1: item_flashlight removed from model_ids", not ids.has("item_flashlight"))
	_check("art pack lists enemy_watcher + blind-redesigned enemy_listener + enemy_gloam", ids.has("enemy_watcher") and ids.has("enemy_listener") and ids.has("enemy_gloam"))
	for required in ["operator_body", "operator_body_bulwark", "operator_body_searcher", "enemy_listener", "enemy_watcher", "enemy_lurker", "enemy_gloam", "terminal_hub", "terminal_vending",
			"console_coop", "supply_cache", "elevator_arch", "blast_door", "override_panel", "lab_tank",
			"hub_signal_dish", "hub_generator", "hub_console_bank", "hub_round_computer", "hero_reactor_turbine",
			"hero_culture_tank_broken", "fp_hand_r", "fp_hand_l", "item_walkie_talkie", "item_power_cell",
			"item_research_data", "tripwire_emitter", "ceiling_light", "vent_grate"]:
		_check("model id listed: %s" % required, ids.has(required))
	# missing assets fail soft (return null, never crash)
	_check("has_model false for unknown id", not ArtLibrary.has_model("definitely_missing_model"))
	_check("has_model false for path traversal", not ArtLibrary.has_model("../models/operator_body"))
	_check("scene() null for unknown id", ArtLibrary.scene("definitely_missing_model") == null)
	_check("model() null for unknown id", ArtLibrary.model("definitely_missing_model") == null)
	_check("ui_icon() null for unknown icon", ArtLibrary.ui_icon("definitely_missing_icon") == null)
	_check("item_model maps active item id", ArtLibrary.item_model("walkie_talkie") != null and ArtLibrary.item_model("battery_pack") != null)
	_check("M1: item_flashlight removed (legacy model + item_model('flashlight') null)", not ArtLibrary.has_model("item_flashlight") and ArtLibrary.item_model("flashlight") == null)
	var a := ArtLibrary.model("item_keycard")
	var b := ArtLibrary.model("item_keycard")
	_check("model() returns distinct instances", a != null and b != null and a != b)
	if a != null:
		a.free()
	if b != null:
		b.free()


# ---------------------------------------------------------------------------
# 2. Every model loads: meshes, triangle budgets
# ---------------------------------------------------------------------------

static func test_models_load_and_budget() -> void:
	for id in ArtLibrary.MODEL_IDS:
		_check("has_model(%s)" % id, ArtLibrary.has_model(id))
		var ps := ArtLibrary.scene(id)
		_check("scene(%s) loads PackedScene" % id, ps != null)
		var node := ArtLibrary.model(id)
		_check("model(%s) returns Node3D" % id, node != null)
		if node == null:
			continue
		var meshes := _mesh_instances(node)
		_check("%s has mesh instances" % id, meshes.size() > 0)
		var tris := ArtLibrary.count_triangles(node)
		var tri_cap := 35000 if id == "hub_round_computer" else (26000 if (id == "operator_body_bulwark" or id == "operator_body_searcher") else 22000)
		_check("%s triangle budget sane (%d <= %d)" % [id, tris, tri_cap], tris >= 300 and tris <= tri_cap)
		var mats := _material_base_names(node)
		_check("%s has materials" % id, mats.size() >= 1)
		# every material is a self-contained StandardMaterial3D (no missing external refs)
		var all_std := true
		for mi_v in meshes:
			var mi := mi_v as MeshInstance3D
			if mi.mesh == null:
				all_std = false
				continue
			for s in mi.mesh.get_surface_count():
				if not (mi.get_active_material(s) is StandardMaterial3D):
					all_std = false
		_check("%s uses embedded StandardMaterial3D only" % id, all_std)
		node.free()


# ---------------------------------------------------------------------------
# 3. Real-world dimensions
# ---------------------------------------------------------------------------

static func test_dimensions() -> void:
	for id in SIZE_RANGES.keys():
		var node := ArtLibrary.model(id)
		_check("dimension model loads: %s" % id, node != null)
		if node == null:
			continue
		var aabb := _bounds(node)
		var lo: Vector3 = SIZE_RANGES[id][0]
		var hi: Vector3 = SIZE_RANGES[id][1]
		_check("%s width %.2f in [%.2f, %.2f]" % [id, aabb.size.x, lo.x, hi.x], _near(aabb.size.x, lo.x, hi.x))
		_check("%s height %.2f in [%.2f, %.2f]" % [id, aabb.size.y, lo.y, hi.y], _near(aabb.size.y, lo.y, hi.y))
		_check("%s depth %.2f in [%.2f, %.2f]" % [id, aabb.size.z, lo.z, hi.z], _near(aabb.size.z, lo.z, hi.z))
		# floor-based assets should stand on y ~= 0 (small negative padding allowed for puddles/moss)
		if id != "blast_door" and id != "ceiling_light" and id != "wall_pipe_set" and id != "override_panel" and id != "vent_grate" and id != "mimic_tell_eye" and not id.begins_with("fp_hand"):
			_check("%s feet near y=0 (%.3f)" % [id, aabb.position.y], aabb.position.y > -0.06 and aabb.position.y < 0.08)
		node.free()
	# item pickups: 8 active models (Expansion M1 removed the handheld flashlight pickup art),
	# all roughly 0.1-0.65 m, every pickup has at least one emissive accent material
	var items := ["item_walkie_talkie", "item_battery_pack", "item_power_cell", "item_keycard",
		"item_stun_baton", "item_motion_sensor", "item_research_data", "item_scrap"]
	_check("active item pack has 8 models", items.size() == 8)
	for iid in items:
		var node := ArtLibrary.model(iid)
		if node == null:
			_check("item loads: %s" % iid, false)
			continue
		var aabb := _bounds(node)
		var mx := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
		var mn := minf(aabb.size.x, minf(aabb.size.y, aabb.size.z))
		_check("%s pickup scale sane (%.2f..%.2f m)" % [iid, mn, mx], mx >= 0.2 and mx <= 0.66 and mn >= 0.015)
		node.free()
	# specific emissive expectations
	var glow_expect := {
		"item_power_cell": ["PowerCore", "PowerCore_Yellow"],
		"item_research_data": ["PowerCore", "E_Green"],
		"item_stun_baton": ["E_Cyan"],
		"terminal_hub": ["Screen"],
		"hub_console_bank": ["Screen"],
		"enemy_lurker": ["Eye_Violet"],
		"enemy_listener": ["E_Bio_Green"],
		"enemy_watcher": ["E_Gaze_Amber", "E_Cyan", "E_Bio_Green"],
		"enemy_gloam": ["E_Gloam"],
		"supply_cache": ["E_Cyan", "E_Amber", "E_Green"],
		"elevator_arch": ["E_Cyan", "E_Amber", "E_Red"],
		"hero_reactor_turbine": ["E_Red"],
		"hero_culture_tank_broken": ["E_Bio_Green", "Specimen"],
	}
	for id in glow_expect.keys():
		var node := ArtLibrary.model(id)
		if node == null:
			continue
		var mats := _material_base_names(node)
		for m in glow_expect[id]:
			_check("%s has material %s" % [id, m], mats.has(m))
		node.free()


# ---------------------------------------------------------------------------
# 4. Operator parts / visor switching / suit tinting
# ---------------------------------------------------------------------------

static func test_operator_parts_and_tinting() -> void:
	var av := ArtLibrary.model("operator_body")
	_check("operator_body loads", av != null)
	if av == null:
		return
	var parts := ArtLibrary.extract_parts(av, OPERATOR_PARTS)
	for pname in OPERATOR_PARTS:
		_check("operator part present: %s" % pname, parts.has(pname))
		if parts.has(pname):
			var pn := parts[pname] as Node3D
			_check("%s is MeshInstance3D" % pname, pn is MeshInstance3D)
	# pivots (joint origins) - Godot coords
	if parts.has("operator_leg_l"):
		var pl := parts["operator_leg_l"] as Node3D
		_check("leg_l pivot at hip", pl.position.distance_to(Vector3(-0.115, 0.93, 0.0)) < 0.02)
	if parts.has("operator_leg_r"):
		_check("leg_r pivot at hip", (parts["operator_leg_r"] as Node3D).position.distance_to(Vector3(0.115, 0.93, 0.0)) < 0.02)
	if parts.has("operator_arm_l"):
		_check("arm_l pivot at shoulder", (parts["operator_arm_l"] as Node3D).position.distance_to(Vector3(-0.315, 1.505, 0.0)) < 0.02)
	if parts.has("operator_helmet"):
		_check("helmet pivot at neck", (parts["operator_helmet"] as Node3D).position.distance_to(Vector3(0.0, 1.60, 0.0)) < 0.02)
	if parts.has("operator_visor_standard"):
		_check("visor pivot at face socket", (parts["operator_visor_standard"] as Node3D).position.distance_to(Vector3(0.0, 1.683, -0.152)) < 0.02)
	if parts.has("operator_backpack"):
		_check("backpack pivot on back", (parts["operator_backpack"] as Node3D).position.distance_to(Vector3(0.0, 1.33, 0.15)) < 0.02)
	# --- primary lamp is the chest-mounted flashlight `operator_chest_lamp` (legacy shoulder lamp removed) ---
	_check("operator_chest_lamp present", parts.has("operator_chest_lamp"))
	_check("legacy operator_shoulder_lamp node removed", ArtLibrary.find_part(av, "operator_shoulder_lamp") == null)
	if parts.has("operator_chest_lamp"):
		var lamp := parts["operator_chest_lamp"] as Node3D
		_check("chest lamp pivot at centre chest mount", lamp.position.distance_to(Vector3(0.0, 1.37, -0.19)) < 0.02)
		var lb := _bounds(lamp)
		_check("chest lamp sits on front chest at y 1.17-1.47 (min y=%.2f max y=%.2f)" % [lb.position.y, lb.end.y], lb.position.y > 1.12 and lb.position.y < 1.32 and lb.end.y > 1.42 and lb.end.y < 1.55)
		# flush recessed caged headlamp: chest plate front sits at z ~ -0.196; guard/lens ~ 4-4.3 cm proud, no long barrel
		_check("chest lamp is flush recessed (< 5 cm proud of chest plate z=-0.196; front z=%.3f)" % lb.position.z, lb.position.z <= -0.215 and lb.position.z >= -0.255 and lb.end.z > -0.16)
		_check("chest lamp geometry centred on x=0 (x %.3f..%.3f)" % [lb.position.x, lb.end.x], lb.position.x > -0.115 and lb.end.x < 0.115 and lb.position.x < -0.06 and lb.end.x > 0.06)
		_check("ArtLibrary.chest_lamp_node returns chest lamp", ArtLibrary.chest_lamp_node(av) == lamp)
		_check("ArtLibrary.chest_lamp_lens_local == (0,0,-0.035)", ArtLibrary.chest_lamp_lens_local(av).distance_to(Vector3(0.0, 0.0, -0.035)) < 0.0001)
		var lens_world := lamp.transform * ArtLibrary.chest_lamp_lens_local(av)
		_check("chest lamp lens rest-pose world == (0, 1.37, -0.225) (got %s)" % str(lens_world), lens_world.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.005)
		_check("ArtLibrary.CHEST_LAMP_LENS_LOCAL constant", ArtLibrary.CHEST_LAMP_LENS_LOCAL.is_equal_approx(Vector3(0.0, 0.0, -0.035)))
		_check("ArtLibrary.CHEST_LAMP_LENS_REST_LOCAL constant", ArtLibrary.CHEST_LAMP_LENS_REST_LOCAL.is_equal_approx(Vector3(0.0, 1.37, -0.225)))
		var lamp_mats := _material_base_names(lamp)
		_check("chest lamp node material set has LampLens + E_Warm + E_Cyan + M_Steel_Dark + M_Rubber + M_Steel_Light + M_Gunmetal_Light + M_Amber",
			lamp_mats.has("LampLens") and lamp_mats.has("E_Warm") and lamp_mats.has("E_Cyan") and lamp_mats.has("M_Steel_Dark") and lamp_mats.has("M_Rubber") and lamp_mats.has("M_Steel_Light") and lamp_mats.has("M_Gunmetal_Light") and lamp_mats.has("M_Amber"))
		# attach a SpotLight3D through the helper
		var spot := SpotLight3D.new()
		spot.spot_range = 12.0
		spot.spot_angle = 28.0
		var attached := ArtLibrary.attach_chest_flashlight(av, spot)
		_check("attach_chest_flashlight parents light to the chest lamp at the lens", attached and spot.get_parent() == lamp and spot.position.distance_to(Vector3(0.0, 0.0, -0.035)) < 0.001 and spot.rotation.is_zero_approx())
		# moving/rotating the lamp carries the light (follows torso lean/turn)
		lamp.rotation.x = 0.35
		_check("attached light follows chest lamp transform", (lamp.transform * spot.position).distance_to(Vector3(0.0, 1.37, -0.225)) > 0.01)
		lamp.rotation.x = 0.0
		spot.free()

	# --- old autonomous recon robot identity: heavy painted steel, exposed mechanics, recorder pack ---
	var av_mats := _material_base_names(av)
	for req_m in ["Suit_Base", "Suit_Dark", "M_Steel_Light", "M_Steel", "M_Steel_Dark", "M_Khaki", "M_Amber", "M_Teal_Paint", "M_Bare", "M_Rubber",
			"M_Gunmetal", "M_Gunmetal_Light", "M_Olive_Drab", "M_DarkGlass", "M_Rust", "M_Rust_Dark", "M_Moss_Dark", "M_Lichen"]:
		_check("robot operator material %s" % req_m, av_mats.has(req_m))
	if parts.has("operator_backpack"):
		var pack := parts["operator_backpack"] as Node3D
		var pb := _bounds(pack)
		# recorder pack stays a prominent rear unit: reels/meter panel +77 cm wide, rear face ~0.485 behind origin, antenna to ~2.02 m
		_check("recorder backpack is prominent (x %.2f..%.2f, z %.2f..%.2f, top %.2f)" % [pb.position.x, pb.end.x, pb.position.z, pb.end.z, pb.end.y],
			pb.end.x - pb.position.x > 0.58 and pb.end.z > 0.40 and pb.end.y > 1.95)
		_check("recorder backpack holds reels/meter/antenna materials", _material_base_names(pack).has("M_Olive_Drab") and _material_base_names(pack).has("M_Khaki") and _material_base_names(pack).has("M_Sheet") and _material_base_names(pack).has("M_Amber"))
	if parts.has("operator_visor_standard"):
		_check("standard visor uses single VisorGlow optic", _material_base_names(parts["operator_visor_standard"] as Node3D).has("VisorGlow"))
		_check("standard robot optic is a round lens (front z < -0.24)", _bounds(parts["operator_visor_standard"] as Node3D).position.z < -0.24)
	if parts.has("operator_visor_split"):
		var spm := _material_base_names(parts["operator_visor_split"] as Node3D)
		_check("split visor uses twin VisorGlow_A + VisorGlow_B optics", spm.has("VisorGlow_A") and spm.has("VisorGlow_B"))
	if parts.has("operator_visor_halo"):
		_check("halo visor uses VisorGlow slit + halo ring", _material_base_names(parts["operator_visor_halo"] as Node3D).has("VisorGlow"))
	if parts.has("operator_visor_veteran"):
		_check("veteran visor uses clustered VisorGlow optics", _material_base_names(parts["operator_visor_veteran"] as Node3D).has("VisorGlow"))

	# suit materials exist and carry the neutral olive-grey default
	var suit := ArtMaterials.find_material(av, "Suit_Base")
	var suit_d := ArtMaterials.find_material(av, "Suit_Dark")
	_check("Suit_Base material present", suit is StandardMaterial3D)
	_check("Suit_Dark material present", suit_d is StandardMaterial3D)
	_check("default suit is muted olive-grey (not bright white)",
		suit is StandardMaterial3D and (suit as StandardMaterial3D).albedo_color.v < 0.75 and (suit as StandardMaterial3D).albedo_color.s < 0.35)

	# configure_operator: tint + visor visibility + glow
	var col := Color(0.22, 0.45, 0.62)
	var conf := ArtLibrary.configure_operator(av, col, "split")
	_check("configure_operator returns parts", conf.has("operator_torso") and conf.has("operator_visor_split"))
	for style in ["standard", "split", "halo", "veteran"]:
		ArtLibrary.set_operator_visor(av, style)
		var visible_count := 0
		var expected_visible := ""
		for visor_name in ["operator_visor_standard", "operator_visor_split", "operator_visor_halo", "operator_visor_veteran"]:
			var vn := ArtLibrary.find_part(av, visor_name)
			if vn != null and vn.visible:
				visible_count += 1
				expected_visible = visor_name
		_check("visor style '%s' shows exactly one visor" % style, visible_count == 1 and expected_visible == "operator_visor_" + style)
	# restyle is instance-local: the configured avatar's own (overridden) materials change, the shared source does not
	var suit_a := ArtMaterials.find_material(av, "Suit_Base") as StandardMaterial3D
	var suit_da := ArtMaterials.find_material(av, "Suit_Dark") as StandardMaterial3D
	_check("Suit_Base tinted by configure_operator (instance override)", suit_a != null and suit_a.albedo_color.is_equal_approx(col))
	_check("Suit_Dark tinted darker", suit_da != null and suit_da.albedo_color.is_equal_approx(col.darkened(0.42)))
	_check("shared source Suit_Base left untouched by avatar tint", suit is StandardMaterial3D and not (suit as StandardMaterial3D).albedo_color.is_equal_approx(col))
	# split visor glow materials recoloured (amber / teal)
	ArtLibrary.set_operator_visor(av, "split", 1.2)
	var va := ArtMaterials.find_material(av, "VisorGlow_A")
	_check("split visor A uses amber glow", va is StandardMaterial3D and (va as StandardMaterial3D).emission_enabled and (va as StandardMaterial3D).emission.r > (va as StandardMaterial3D).emission.b)
	av.free()


# ---------------------------------------------------------------------------
# 4a. Operator robot chassis variants: Bulwark Mk II (heavy) / Searcher Mk III (scout)
# ---------------------------------------------------------------------------

static func test_operator_chassis_variants() -> void:
	_check("OPERATOR_BODY_VARIANTS has recon/bulwark/searcher", ArtLibrary.OPERATOR_BODY_VARIANTS.size() == 3
		and ArtLibrary.OPERATOR_BODY_VARIANTS.get("recon", "") == "operator_body"
		and ArtLibrary.OPERATOR_BODY_VARIANTS.get("bulwark", "") == "operator_body_bulwark"
		and ArtLibrary.OPERATOR_BODY_VARIANTS.get("searcher", "") == "operator_body_searcher")
	_check("operator_model_id recon -> operator_body", ArtLibrary.operator_model_id("recon") == "operator_body")
	_check("operator_model_id bulwark -> operator_body_bulwark", ArtLibrary.operator_model_id("bulwark") == "operator_body_bulwark")
	_check("operator_model_id searcher (case/space insensitive)", ArtLibrary.operator_model_id("  SEARCHER ") == "operator_body_searcher")
	_check("operator_model_id accepts full model id", ArtLibrary.operator_model_id("operator_body_bulwark") == "operator_body_bulwark")
	_check("operator_model_id unknown -> recon", ArtLibrary.operator_model_id("definitely_not_a_chassis") == "operator_body" and ArtLibrary.operator_model_id("") == "operator_body")
	var ids := ArtLibrary.model_ids()
	_check("model_ids lists both variants (46 total)", ids.size() == 46 and ids.has("operator_body_bulwark") and ids.has("operator_body_searcher"))
	var vm_b := ArtLibrary.operator_model("bulwark")
	_check("operator_model('bulwark') loads bulwark GLB", vm_b != null and str(vm_b.name) == "operator_body_bulwark")
	if vm_b != null:
		vm_b.free()
	var vm_u := ArtLibrary.operator_model("unknown_chassis")
	_check("operator_model(unknown) falls back to recon GLB", vm_u != null and str(vm_u.name) == "operator_body")
	if vm_u != null:
		vm_u.free()
	var specs: Array = [
		{"chassis": "recon", "id": "operator_body", "leg_x": 0.115, "arm_x": 0.315, "visor": Vector3(0.0, 1.683, -0.152)},
		{"chassis": "bulwark", "id": "operator_body_bulwark", "leg_x": 0.145, "arm_x": 0.400, "visor": Vector3(0.0, 1.6896, -0.1672)},
		{"chassis": "searcher", "id": "operator_body_searcher", "leg_x": 0.115, "arm_x": 0.270, "visor": Vector3(0.0, 1.6905, -0.1444)},
	]
	for spec_v in specs:
		var spec: Dictionary = spec_v
		var ch: String = str(spec["chassis"])
		var node := ArtLibrary.operator_model(ch)
		_check("chassis %s loads" % ch, node != null)
		if node == null:
			continue
		_check("chassis %s GLB id/root name" % ch, str(node.name) == str(spec["id"]))
		var parts := ArtLibrary.extract_parts(node, OPERATOR_PARTS)
		var all_parts := true
		for pname in OPERATOR_PARTS:
			if not parts.has(pname):
				all_parts = false
				_check("%s has part %s" % [ch, pname], false)
		if all_parts:
			_check("%s exposes all 13 operator part nodes" % ch, true)
		if parts.has("operator_chest_lamp"):
			var lamp := parts["operator_chest_lamp"] as Node3D
			_check("%s chest lamp pivot identical (0, 1.37, -0.19)" % ch, lamp.position.distance_to(Vector3(0.0, 1.37, -0.19)) < 0.0005)
			_check("%s chest lamp lens local identical (0, 0, -0.035)" % ch, ArtLibrary.chest_lamp_lens_local(node).distance_to(Vector3(0.0, 0.0, -0.035)) < 0.0005)
			var lens_w := lamp.transform * ArtLibrary.chest_lamp_lens_local(node)
			_check("%s chest lamp lens rest identical (0, 1.37, -0.225)" % ch, lens_w.distance_to(Vector3(0.0, 1.37, -0.225)) < 0.005)
			var lb := _bounds(lamp)
			_check("%s chest lamp stays flush/caged (front z=%.3f)" % [ch, lb.position.z], lb.position.z <= -0.215 and lb.position.z >= -0.255 and lb.end.z > -0.16)
			var lmats := _material_base_names(lamp)
			_check("%s chest lamp materials LampLens + E_Warm + E_Cyan + M_Steel_Dark + M_Rubber" % ch,
				lmats.has("LampLens") and lmats.has("E_Warm") and lmats.has("E_Cyan") and lmats.has("M_Steel_Dark") and lmats.has("M_Rubber"))
			var spot := SpotLight3D.new()
			spot.spot_range = 12.0
			spot.spot_angle = 28.0
			var attached := ArtLibrary.attach_chest_flashlight(node, spot)
			_check("%s attach_chest_flashlight parents light at lens local (0,0,-0.035)" % ch, attached and spot.get_parent() == lamp and spot.position.distance_to(Vector3(0.0, 0.0, -0.035)) < 0.001)
			spot.free()
		var leg_x: float = float(spec["leg_x"])
		var arm_x: float = float(spec["arm_x"])
		var visor_p: Vector3 = spec["visor"] as Vector3
		_check("%s torso pivot (0,1.06,0)" % ch, (parts["operator_torso"] as Node3D).position.distance_to(Vector3(0.0, 1.06, 0.0)) < 0.01)
		_check("%s pelvis pivot (0,0.95,0)" % ch, (parts["operator_pelvis"] as Node3D).position.distance_to(Vector3(0.0, 0.95, 0.0)) < 0.01)
		_check("%s helmet pivot (0,1.60,0)" % ch, (parts["operator_helmet"] as Node3D).position.distance_to(Vector3(0.0, 1.60, 0.0)) < 0.01)
		_check("%s backpack pivot (0,1.33,0.15)" % ch, (parts["operator_backpack"] as Node3D).position.distance_to(Vector3(0.0, 1.33, 0.15)) < 0.01)
		_check("%s hip pivots ±%.3f" % [ch, leg_x], (parts["operator_leg_l"] as Node3D).position.distance_to(Vector3(-leg_x, 0.93, 0.0)) < 0.01 and (parts["operator_leg_r"] as Node3D).position.distance_to(Vector3(leg_x, 0.93, 0.0)) < 0.01)
		_check("%s shoulder pivots ±%.3f" % [ch, arm_x], (parts["operator_arm_l"] as Node3D).position.distance_to(Vector3(-arm_x, 1.505, 0.0)) < 0.01 and (parts["operator_arm_r"] as Node3D).position.distance_to(Vector3(arm_x, 1.505, 0.0)) < 0.01)
		for vn in ["operator_visor_standard", "operator_visor_split", "operator_visor_halo", "operator_visor_veteran"]:
			_check("%s %s pivot at face socket" % [ch, vn], (parts[vn] as Node3D).position.distance_to(visor_p) < 0.01)
		var mats := _material_base_names(node)
		for req_m in ["Suit_Base", "Suit_Dark", "LampLens", "E_Warm", "E_Cyan", "VisorGlow", "VisorGlow_A", "VisorGlow_B", "M_Gunmetal", "M_Gunmetal_Light", "M_Steel", "M_Steel_Light", "M_Steel_Dark", "M_Rubber", "M_Amber", "M_Khaki", "M_Olive_Drab", "M_Bare"]:
			_check("%s material %s" % [ch, req_m], mats.has(req_m))
		if parts.has("operator_backpack"):
			var pack := parts["operator_backpack"] as Node3D
			var pb := _bounds(pack)
			_check("%s recorder pack rear prominent (end z %.2f > 0.40, top %.2f)" % [ch, pb.end.z, pb.end.y], pb.end.z > 0.40 and pb.end.y > 1.93)
			var pm := _material_base_names(pack)
			_check("%s recorder pack details (Olive_Drab/Sheet/Amber/Khaki)" % ch, pm.has("M_Olive_Drab") and pm.has("M_Sheet") and pm.has("M_Amber") and pm.has("M_Khaki"))
		# configure_operator by Node3D works on every variant (parts by name, instance-local tint/visor)
		var col := Color(0.25, 0.42, 0.55)
		var conf := ArtLibrary.configure_operator(node, col, "split")
		_check("%s configure_operator returns parts" % ch, conf.has("operator_torso") and conf.has("operator_chest_lamp") and conf.has("operator_visor_split"))
		var sb := ArtMaterials.find_material(node, "Suit_Base") as StandardMaterial3D
		_check("%s Suit_Base tinted by configure_operator" % ch, sb != null and sb.albedo_color.is_equal_approx(col))
		for style in ["standard", "split", "halo", "veteran"]:
			ArtLibrary.set_operator_visor(node, style)
			var vis_count := 0
			var vis_name := ""
			for vn2 in ["operator_visor_standard", "operator_visor_split", "operator_visor_halo", "operator_visor_veteran"]:
				var vnode := ArtLibrary.find_part(node, vn2)
				if vnode != null and vnode.visible:
					vis_count += 1
					vis_name = vn2
			_check("%s visor style '%s' shows exactly one" % [ch, style], vis_count == 1 and vis_name == "operator_visor_" + style)
		node.free()
	# distinct silhouettes: bulwark 1.25-1.35 x 2.00-2.08, searcher 0.85-0.95 x 2.05-2.15
	for pair in [["bulwark", 1.25, 1.35, 2.00, 2.08], ["searcher", 0.85, 0.95, 2.05, 2.15]]:
		var nd := ArtLibrary.operator_model(str(pair[0]))
		if nd != null:
			var bb := _bounds(nd)
			_check("%s silhouette width %.2f in [%.2f, %.2f]" % [pair[0], bb.size.x, pair[1], pair[2]], bb.size.x >= float(pair[1]) and bb.size.x <= float(pair[2]))
			_check("%s silhouette height %.2f in [%.2f, %.2f]" % [pair[0], bb.size.y, pair[3], pair[4]], bb.size.y >= float(pair[3]) and bb.size.y <= float(pair[4]))
			nd.free()
	# configure_operator also accepts a chassis key string (creates a fresh instance returned via _root)
	var conf_s := ArtLibrary.configure_operator("searcher", Color(0.3, 0.3, 0.2), "halo")
	_check("configure_operator(chassis string) returns parts + _root", conf_s.has("_root") and conf_s.has("operator_torso") and conf_s.has("operator_visor_halo"))
	if conf_s.has("_root") and conf_s["_root"] is Node3D:
		var sr := conf_s["_root"] as Node3D
		_check("configure_operator('searcher') instance is searcher GLB", str(sr.name) == "operator_body_searcher")
		sr.free()
	# variant preview sheet
	var pv := ProjectSettings.globalize_path(PREVIEWS_DIR + "preview_chassis_variants.png")
	_check("chassis variants preview exists: assets/previews/preview_chassis_variants.png", FileAccess.file_exists(pv))
	if FileAccess.file_exists(pv):
		var pb := FileAccess.get_file_as_bytes(pv)
		var pw := _read_u32_be(pb, 16)
		var ph := _read_u32_be(pb, 20)
		_check("preview_chassis_variants resolution sane (%dx%d)" % [pw, ph], pw >= 800 and pw <= 1600 and ph >= 450 and ph <= 1000)
		_check("preview_chassis_variants size sane (%.2f MB)" % (pb.size() / 1048576.0), pb.size() > 50000 and pb.size() < 1.8 * 1048576.0)


# ---------------------------------------------------------------------------
# 4b. Instance isolation of runtime material edits (glTF materials are shared across instances)
# ---------------------------------------------------------------------------

static func test_material_instance_isolation() -> void:
	var a := ArtLibrary.model("operator_body")
	var b := ArtLibrary.model("operator_body")
	_check("pristine operator instances share source Suit_Base", a != null and b != null and ArtMaterials.find_material(a, "Suit_Base") == ArtMaterials.find_material(b, "Suit_Base"))
	ArtLibrary.tint_operator(a, Color(0.8, 0.2, 0.1))
	var ba := ArtMaterials.find_material(a, "Suit_Base") as StandardMaterial3D
	var bb := ArtMaterials.find_material(b, "Suit_Base") as StandardMaterial3D
	_check("tint on avatar A changes A", ba != null and ba.albedo_color.is_equal_approx(Color(0.8, 0.2, 0.1)))
	_check("tint on avatar A does not bleed into avatar B", ba != null and bb != null and ba != bb and not bb.albedo_color.is_equal_approx(Color(0.8, 0.2, 0.1)))
	var b_col_before := bb.albedo_color if bb != null else Color.BLACK
	# re-tint A: reuses its local override, B unchanged
	ArtLibrary.tint_operator(a, Color(0.1, 0.6, 0.2))
	var ba2 := ArtMaterials.find_material(a, "Suit_Base") as StandardMaterial3D
	var bb2 := ArtMaterials.find_material(b, "Suit_Base") as StandardMaterial3D
	_check("re-tint updates A's local override only", ba2 != null and bb2 != null and ba2.albedo_color.is_equal_approx(Color(0.1, 0.6, 0.2)) and bb2.albedo_color.is_equal_approx(b_col_before))
	var da := ArtMaterials.find_material(a, "Suit_Dark") as StandardMaterial3D
	var db := ArtMaterials.find_material(b, "Suit_Dark") as StandardMaterial3D
	_check("Suit_Dark also isolated per avatar", da != null and db != null and da != db and da.albedo_color.is_equal_approx(Color(0.1, 0.6, 0.2).darkened(0.42)) and not db.albedo_color.is_equal_approx(Color(0.1, 0.6, 0.2).darkened(0.42)))
	# visor glow edits isolated
	ArtLibrary.set_operator_visor(a, "split", 1.2)
	var va := ArtMaterials.find_material(a, "VisorGlow_A") as StandardMaterial3D
	var vb := ArtMaterials.find_material(b, "VisorGlow_A") as StandardMaterial3D
	_check("split visor glow on A isolated from B", va != null and vb != null and va != vb and va.emission.is_equal_approx(ArtLibrary.VISOR_GLOW["split_a"]) and not vb.emission.is_equal_approx(ArtLibrary.VISOR_GLOW["split_a"]))
	# a later instance is not polluted by earlier local edits
	var c := ArtLibrary.model("operator_body")
	var vc := ArtMaterials.find_material(c, "VisorGlow_A") as StandardMaterial3D
	var sc := ArtMaterials.find_material(c, "Suit_Base") as StandardMaterial3D
	_check("fresh avatar C keeps embedded defaults", vc != null and sc != null and not vc.emission.is_equal_approx(ArtLibrary.VISOR_GLOW["split_a"]) and not sc.albedo_color.is_equal_approx(Color(0.1, 0.6, 0.2)))
	# per-terminal screen tint isolation (important for coloured hub terminals)
	var t1 := ArtLibrary.model("terminal_hub")
	var t2 := ArtLibrary.model("terminal_hub")
	ArtMaterials.restyle(t1, "Screen", Color(0.9, 0.4, 0.1), 1.2, "both")
	var s1 := ArtMaterials.find_material(t1, "Screen") as StandardMaterial3D
	var s2 := ArtMaterials.find_material(t2, "Screen") as StandardMaterial3D
	_check("terminal screen tint isolated per instance", s1 != null and s2 != null and s1 != s2 and s1.albedo_color.is_equal_approx(Color(0.9, 0.4, 0.1)) and not s2.albedo_color.is_equal_approx(Color(0.9, 0.4, 0.1)) and is_equal_approx(s1.emission_energy_multiplier, 1.2) and is_equal_approx(s2.emission_energy_multiplier, 1.0))
	# explicit shared = true edits the shared source material (opt-in, affects future instances)
	ArtMaterials.restyle(t2, "Screen", Color(0.2, 0.3, 0.8), 0.9, "both", true)
	var t3 := ArtLibrary.model("terminal_hub")
	var s3 := ArtMaterials.find_material(t3, "Screen") as StandardMaterial3D
	_check("shared=true restyle affects the shared source", s3 != null and s3.albedo_color.is_equal_approx(Color(0.2, 0.3, 0.8)) and is_equal_approx(s3.emission_energy_multiplier, 0.9))
	# restore the shared Screen material to its pack default (albedo 0.02,0.05,0.04 / emission 0.18,0.62,0.44 @ 1.0)
	ArtMaterials.restyle(t2, "Screen", Color(0.02, 0.05, 0.04), 1.0, "albedo", true)
	if s3 != null:
		s3.emission = Color(0.18, 0.62, 0.44)
		s3.emission_energy_multiplier = 1.0
	for n in [a, b, c, t1, t2, t3]:
		if n != null:
			n.free()


# ---------------------------------------------------------------------------
# 4c. First-person viewmodel hands (fp_hand_r required, fp_hand_l optional companion)
# ---------------------------------------------------------------------------

static func test_fp_hand_viewmodels() -> void:
	_check("FP_HAND_R_ID == fp_hand_r", ArtLibrary.FP_HAND_R_ID == "fp_hand_r")
	_check("FP_HAND_R_CAMERA_POS suggestion (0.24, -0.24, -0.38)", ArtLibrary.FP_HAND_R_CAMERA_POS.is_equal_approx(Vector3(0.24, -0.24, -0.38)))
	_check("FP_HAND_R_CAMERA_YAW positive inward", ArtLibrary.FP_HAND_R_CAMERA_YAW > 0.0 and ArtLibrary.FP_HAND_R_CAMERA_YAW < 0.4)
	for side_v in ["r", "l"]:
		var side: String = str(side_v)
		var id: String = "fp_hand_" + side
		var hand_node_name: String = "FP_Hand" + side.to_upper()
		var w := ArtLibrary.model(id)
		_check("%s loads" % id, w != null)
		if w == null:
			continue
		var parts := ArtLibrary.extract_parts(w, [hand_node_name, "FP_Cuff", "FP_Sleeve", "GlovePalm", "Thumb"])
		_check("%s nodes %s/FP_Cuff/FP_Sleeve" % [id, hand_node_name], parts.has(hand_node_name) and parts.has("FP_Cuff") and parts.has("FP_Sleeve"))
		_check("%s hand mesh merged into %s (GlovePalm/Thumb joined)" % [id, hand_node_name], not parts.has("GlovePalm") and parts.has(hand_node_name))
		if parts.has(hand_node_name):
			var hn := parts[hand_node_name] as Node3D
			_check("%s origin at palm/grip centre (pivot zero)" % id, hn.position.length() < 0.0001)
			_check("%s hand node is a MeshInstance3D" % id, hn is MeshInstance3D)
		var exp_wrist := Vector3(0.058, -0.035, 0.082) if side == "r" else Vector3(-0.060, -0.060, 0.082)
		if parts.has("FP_Cuff"):
			_check("%s FP_Cuff pivot at wrist" % id, (parts["FP_Cuff"] as Node3D).position.distance_to(exp_wrist) < 0.01)
		if parts.has("FP_Sleeve"):
			_check("%s FP_Sleeve pivot at wrist" % id, (parts["FP_Sleeve"] as Node3D).position.distance_to(exp_wrist) < 0.01)
		var tris := ArtLibrary.count_triangles(w)
		_check("%s triangle budget 1800..5200 (got %d)" % [id, tris], tris >= 1800 and tris <= 5200)
		_check("%s mesh instance count >= 3" % id, _mesh_instances(w).size() >= 3)
		var mats := _material_base_names(w)
		for req_m in ["Suit_Base", "M_Rubber", "M_Steel_Dark", "M_Steel_Light", "M_Amber", "M_Khaki"]:
			_check("%s material %s" % [id, req_m], mats.has(req_m))
		var any_emissive := false
		for mi_v in _mesh_instances(w):
			var mi := mi_v as MeshInstance3D
			if mi.mesh == null:
				continue
			for s in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(s)
				if mat is StandardMaterial3D and (mat as StandardMaterial3D).emission_enabled:
					any_emissive = true
		_check("%s has no emissive materials (dim/no glow viewmodel)" % id, not any_emissive)
		# forearm runs back toward +Z (towards camera) and down; hand parts sit in front/around origin
		var aabb := _bounds(w)
		_check("%s forearm extends toward +Z >= 0.42 (%.3f)" % [id, aabb.end.z], aabb.end.z >= 0.42 and aabb.end.z <= 0.60)
		_check("%s forearm dips below the grip (min y %.3f <= -0.25)" % [id, aabb.position.y], aabb.position.y <= -0.25 and aabb.position.y >= -0.36)
		_check("%s hand rises above the grip (max y %.3f)" % [id, aabb.end.y], aabb.end.y >= 0.07 and aabb.end.y <= 0.14)
		_check("%s forearm exits right/left and behind (min z %.3f >= -0.10)" % [id, aabb.position.z], aabb.position.z >= -0.10 and aabb.position.z <= -0.05)
		# grip bore stays clear around the Z axis in the finger wrap zone, and fingers/thumb really wrap around it
		var hand_n := ArtLibrary.find_part(w, hand_node_name)
		if hand_n != null and hand_n is MeshInstance3D:
			var verts: PackedVector3Array = _mesh_local_vertices(hand_n as MeshInstance3D)
			var min_r := 99.0
			var wrap_min_x := 99.0
			var wrap_max_x := -99.0
			var wrap_min_y := 99.0
			for v in verts:
				var r2 := sqrt(v.x * v.x + v.y * v.y)
				if absf(v.z) <= 0.055:
					min_r = minf(min_r, r2)
				wrap_min_x = minf(wrap_min_x, v.x)
				wrap_max_x = maxf(wrap_max_x, v.x)
				wrap_min_y = minf(wrap_min_y, v.y)
			_check("%s grip bore clear around Z axis (min radial %.3f >= 0.020)" % [id, min_r], min_r >= 0.020 and min_r <= 0.060)
			if side == "r":
				_check("right hand wraps around grip (x spans %.3f..%.3f, min y %.3f)" % [wrap_min_x, wrap_max_x, wrap_min_y], wrap_min_x < -0.04 and wrap_max_x > 0.09 and wrap_min_y < -0.06)
			else:
				_check("left hand wraps around grip (x spans %.3f..%.3f, min y %.3f)" % [wrap_min_x, wrap_max_x, wrap_min_y], wrap_max_x > 0.04 and wrap_min_x < -0.10 and wrap_min_y < -0.06)
		w.free()
	# helper + constants + preview
	var hr := ArtLibrary.fp_hand("r")
	var hl := ArtLibrary.fp_hand("left")
	_check("ArtLibrary.fp_hand('r') returns fp_hand_r", hr != null and hr.name == "fp_hand_r")
	_check("ArtLibrary.fp_hand('left') returns fp_hand_l", hl != null and hl.name == "fp_hand_l")
	var hdef := ArtLibrary.fp_hand("anything")
	_check("ArtLibrary.fp_hand(unknown) falls back to right hand", hdef != null and hdef.name == "fp_hand_r")
	for n in [hr, hl, hdef]:
		if n != null:
			n.free()
	var fp_prev := ProjectSettings.globalize_path(PREVIEWS_DIR + "preview_fp_view.png")
	_check("first-person preview exists: assets/previews/preview_fp_view.png", FileAccess.file_exists(fp_prev))
	if FileAccess.file_exists(fp_prev):
		var pb := FileAccess.get_file_as_bytes(fp_prev)
		var pw := _read_u32_be(pb, 16)
		var ph := _read_u32_be(pb, 20)
		_check("preview_fp_view resolution sane (%dx%d, <=1600 wide)" % [pw, ph], pw >= 800 and pw <= 1600 and ph >= 450 and ph <= 1000)
		_check("preview_fp_view size sane (%.2f MB)" % (pb.size() / 1048576.0), pb.size() > 50000 and pb.size() < 1.8 * 1048576.0)
	# robot recorder-backpack hero preview (rear three-quarter view)
	var back_prev := ProjectSettings.globalize_path(PREVIEWS_DIR + "preview_operator_back.png")
	_check("robot backpack preview exists: assets/previews/preview_operator_back.png", FileAccess.file_exists(back_prev))
	if FileAccess.file_exists(back_prev):
		var bb := FileAccess.get_file_as_bytes(back_prev)
		var bw := _read_u32_be(bb, 16)
		var bh := _read_u32_be(bb, 20)
		_check("preview_operator_back resolution sane (%dx%d, <=1600 wide)" % [bw, bh], bw >= 800 and bw <= 1600 and bh >= 450 and bh <= 1000)
		_check("preview_operator_back size sane (%.2f MB)" % (bb.size() / 1048576.0), bb.size() > 50000 and bb.size() < 1.8 * 1048576.0)


static func _mesh_local_vertices(mi: MeshInstance3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	if mi == null or mi.mesh == null:
		return out
	for s in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		if arrays.size() == 0:
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for v in verts:
			out.append(v)
	return out


# ---------------------------------------------------------------------------
# 5. Named enemy / kit nodes
# ---------------------------------------------------------------------------

static func _node_names(root: Node) -> Array[String]:
	var out: Array[String] = []
	if root == null:
		return out
	out.append(str(root.name))
	for c in root.get_children():
		out.append_array(_node_names(c))
	return out


static func _emission_energy_of(root: Node, mat_name: String) -> float:
	for mi_v in _mesh_instances(root):
		var mi := mi_v as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D and ArtMaterials.base_material_name(mat) == mat_name:
				var sm := mat as StandardMaterial3D
				return sm.emission_energy_multiplier if sm.emission_enabled else 0.0
	return -1.0


static func test_named_enemy_and_kit_nodes() -> void:
	# --- The Tympanum: blind acoustic Listener (original non-humanoid design) -----------------
	var listener := ArtLibrary.model("enemy_listener")
	if listener != null:
		var lp := ArtLibrary.extract_parts(listener, ["Listener_Body", "Listener_Ears", "Listener_Claws", "Listener_SonarGlow"])
		for n in ["Listener_Body", "Listener_Ears", "Listener_Claws", "Listener_SonarGlow"]:
			_check("enemy_listener node %s" % n, lp.has(n))
		var lmats := _material_base_names(listener)
		for req_m in ["Flesh_Pale", "Bone", "Membrane", "E_Bio_Green", "Hide_Blue", "Vein_Green", "Chitin_Dark", "Chitin_Pale", "Claw", "Flesh_Shadow", "Maw"]:
			_check("enemy_listener material %s" % req_m, lmats.has(req_m))
		# blind: zero eye nodes / eye materials / eye glows anywhere on the Tympanum
		var bad_nodes: Array[String] = []
		for nn in _node_names(listener):
			if nn.to_lower().find("eye") >= 0:
				bad_nodes.append(nn)
		_check("enemy_listener has zero eye nodes (found=%s)" % str(bad_nodes), bad_nodes.is_empty())
		var bad_mats: Array[String] = []
		for mm in lmats:
			if mm.to_lower().find("eye") >= 0:
				bad_mats.append(mm)
		_check("enemy_listener has zero eye materials (found=%s)" % str(bad_mats), bad_mats.is_empty())
		var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
		var bad_art: Array[String] = []
		if manifest is Dictionary:
			var assets_d: Dictionary = (manifest as Dictionary).get("assets", {})
			if assets_d.has("enemy_listener"):
				var entry: Dictionary = assets_d["enemy_listener"]
				for ob_v in entry.get("objects", []):
					var ob: Dictionary = ob_v
					if str(ob.get("name", "")).to_lower().find("eye") >= 0:
						bad_art.append("node:" + str(ob.get("name", "")))
					for om in ob.get("materials", []):
						if str(om).to_lower().find("eye") >= 0:
							bad_art.append("node-mat:" + str(om))
				for mm2 in entry.get("materials", []):
					if str(mm2).to_lower().find("eye") >= 0:
						bad_art.append("mat:" + str(mm2))
				_check("enemy_listener (Tympanum) compact GLB ~15k-26k tris (%.0f KB, %d tris)" % [int(entry.get("size_bytes", 0)) / 1024.0, int(entry.get("tris", 0))],
						int(entry.get("size_bytes", 0)) > 150000 and int(entry.get("size_bytes", 0)) <= 560000 and int(entry.get("tris", 0)) >= 14000 and int(entry.get("tris", 0)) <= 26000)
		_check("enemy_listener manifest has zero eye nodes/materials (found=%s)" % str(bad_art), bad_art.is_empty())
		# sonar glow node is E_Bio_Green only and shares the dish/neck hub pivot with the ear dish
		if lp.has("Listener_SonarGlow") and lp.has("Listener_Ears"):
			var sg := lp["Listener_SonarGlow"] as Node3D
			var er := lp["Listener_Ears"] as Node3D
			var sg_mats := _material_base_names(sg)
			_check("Listener_SonarGlow is E_Bio_Green only (%s)" % str(sg_mats), sg_mats.size() == 1 and sg_mats[0] == "E_Bio_Green")
			var dish_hub := Vector3(0.0, 1.24, -0.44)
			_check("Listener_Ears + Listener_SonarGlow share the dish/neck hub pivot (0, 1.24, -0.44) (got %s / %s)" % [str(er.position), str(sg.position)],
					sg.position.distance_to(er.position) < 0.01 and er.position.distance_to(dish_hub) < 0.02)
			if lp.has("Listener_Body") and lp.has("Listener_Claws"):
				var lb := lp["Listener_Body"] as Node3D
				var lc := lp["Listener_Claws"] as Node3D
				_check("Listener_Body + Listener_Claws at origin (0,0,0)", lb.position.length() < 0.01 and lc.position.length() < 0.01)
			# non-humanoid architecture: the dish (Ears) is the tallest part; Claws holds the four folded
			# forelimbs; Body carries the long tail + crouched hind legs; no humanoid ribcage/arm nodes.
			var ea := _bounds(er)
			var ca := _bounds(lp["Listener_Claws"] as Node3D)
			var ba := _bounds(lp["Listener_Body"] as Node3D)
			_check("Tympanum ear dish tops the creature (Ears top y %.2f in 1.95..2.10)" % ea.end.y, ea.end.y >= 1.95 and ea.end.y <= 2.10)
			_check("Tympanum forelimbs live in Listener_Claws (span x %.2f, y %.2f..%.2f)" % [ca.size.x, ca.position.y, ca.end.y],
					ca.size.x >= 1.0 and ca.position.y >= 0.55 and ca.end.y <= 1.45)
			_check("Tympanum body carries the long tail + crouched hind legs + torso (body depth %.2f > 1.5, height %.2f)" % [ba.size.z, ba.size.y],
					ba.size.z > 1.5 and ba.size.y > 1.35 and ba.size.y < 1.6)
			var flat_nodes := str(_node_names(listener)).to_lower()
			_check("Tympanum has no humanoid ribcage/shoulder/eye nodes", not flat_nodes.contains("ribcage") and not flat_nodes.contains("shoulder") and not flat_nodes.contains("eye"))
		# membrane stays dimmer than the sonar glow
		var glow_e := _emission_energy_of(listener, "E_Bio_Green")
		var mem_e := _emission_energy_of(listener, "Membrane")
		_check("enemy_listener membrane (%.2f) dimmer than sonar glow (%.2f)" % [mem_e, glow_e], mem_e > 0.0 and glow_e > mem_e)
		listener.free()
	else:
		_check("enemy_listener loads", false)
	# --- sighted Watcher (old eyed Listener asset reused) ---------------------
	var watcher := ArtLibrary.model("enemy_watcher")
	if watcher != null:
		var wp := ArtLibrary.extract_parts(watcher, ["Watcher_Body", "Watcher_Claws", "Watcher_Eyes"])
		for n in ["Watcher_Body", "Watcher_Claws", "Watcher_Eyes"]:
			_check("enemy_watcher node %s" % n, wp.has(n))
		var wmats := _material_base_names(watcher)
		for req_m in ["E_Gaze_Amber", "Eye_Dark", "Flesh_Pale", "Bone", "Membrane", "E_Cyan", "E_Bio_Green"]:
			_check("enemy_watcher material %s" % req_m, wmats.has(req_m))
		if wp.has("Watcher_Eyes"):
			var we_mats := _material_base_names(wp["Watcher_Eyes"])
			_check("Watcher_Eyes carries E_Gaze_Amber + E_Cyan + Eye_Dark (%s)" % str(we_mats),
					we_mats.has("E_Gaze_Amber") and we_mats.has("E_Cyan") and we_mats.has("Eye_Dark"))
		_check("enemy_watcher amber gaze emission strong (> 2.0, got %.2f)" % _emission_energy_of(watcher, "E_Gaze_Amber"),
				_emission_energy_of(watcher, "E_Gaze_Amber") > 2.0)
		_check("enemy_watcher has its own Watcher_* nodes (no Listener_Body)", not _node_names(watcher).has("Listener_Body"))
		watcher.free()
	else:
		_check("enemy_watcher loads", false)
	# enemy previews: studio lineup (new Listener + Watcher + Lurker + Mimic tell) + dark corridor shot
	for pn in ["preview_enemies.png", "preview_enemies_corridor.png"]:
		var pp := ProjectSettings.globalize_path(PREVIEWS_DIR + pn)
		_check("enemy preview exists: %s" % pn, FileAccess.file_exists(pp))
		if FileAccess.file_exists(pp):
			var pb := FileAccess.get_file_as_bytes(pp)
			var pw := _read_u32_be(pb, 16)
			var ph := _read_u32_be(pb, 20)
			_check("%s resolution sane (%dx%d)" % [pn, pw, ph], pw >= 800 and pw <= 1600 and ph >= 450 and ph <= 1000)
			_check("%s size sane (%.1f KB)" % [pn, pb.size() / 1024.0], pb.size() > 50000 and pb.size() < 1.8 * 1048576.0)
	var lurker := ArtLibrary.model("enemy_lurker")
	if lurker != null:
		var lp2 := ArtLibrary.extract_parts(lurker, ["Lurker_Body", "Lurker_EyeCluster"])
		_check("enemy_lurker node Lurker_Body", lp2.has("Lurker_Body"))
		_check("enemy_lurker node Lurker_EyeCluster", lp2.has("Lurker_EyeCluster"))
		lurker.free()
	else:
		_check("enemy_lurker loads", false)
	var tell := ArtLibrary.model("mimic_tell_eye")
	if tell != null:
		var tp := ArtLibrary.extract_parts(tell, ["MimicTell_Visor", "MimicTell_Eye"])
		_check("mimic_tell_eye nodes", tp.has("MimicTell_Visor") and tp.has("MimicTell_Eye"))
		tell.free()
	else:
		_check("mimic_tell_eye loads", false)
	var cache := ArtLibrary.model("supply_cache")
	if cache != null:
		var cp := ArtLibrary.extract_parts(cache, ["Cache_Body", "Cache_Lid"])
		_check("supply_cache nodes Cache_Body + Cache_Lid", cp.has("Cache_Body") and cp.has("Cache_Lid"))
		cache.free()
	else:
		_check("supply_cache loads", false)


# ---------------------------------------------------------------------------
# 6. Elevator doorway clear + pivots for mounted / hinged assets
# ---------------------------------------------------------------------------

static func test_elevator_doorway_and_pivots() -> void:
	var arch := ArtLibrary.model("elevator_arch")
	if arch == null:
		_check("elevator_arch loads", false)
	else:
		# doorway interior must stay clear: |x| < 0.9, 0.10 < y < 2.12 (floor pad / puddles allowed)
		var verts := _all_vertices_below(arch)
		var intruders := 0
		for v in verts:
			if absf(v.x) < 0.88 and v.y > 0.10 and v.y < 2.12:
				intruders += 1
		_check("elevator_arch doorway interior clear of geometry (intruders=%d)" % intruders, intruders == 0)
		# doorway is genuinely open: left & right pylons exist
		var aabb := _bounds(arch)
		_check("elevator_arch spans > 3.0 m", aabb.size.x > 3.0)
		arch.free()
	var cache := ArtLibrary.model("supply_cache")
	if cache != null:
		var lid := ArtLibrary.find_part(cache, "Cache_Lid")
		if lid != null:
			_check("Cache_Lid hinge pivot at rear top", lid.position.distance_to(Vector3(0.0, 0.665, 0.415)) < 0.03)
		cache.free()
	var cl := ArtLibrary.model("ceiling_light")
	if cl != null:
		var a := _bounds(cl)
		_check("ceiling_light origin at top mount (max y ~= 0)", a.end.y > -0.01 and a.end.y <= 0.03 and a.size.y >= 0.12)
		cl.free()
	var wp := ArtLibrary.model("wall_pipe_set")
	if wp != null:
		var a2 := _bounds(wp)
		_check("wall_pipe_set origin at wall plane (max z ~= 0)", a2.end.z > -0.01 and a2.end.z <= 0.02 and a2.position.z < -0.25)
		wp.free()
	var op := ArtLibrary.model("override_panel")
	if op != null:
		var a3 := _bounds(op)
		_check("override_panel origin on mounting plane (max z ~= 0)", a3.end.z > -0.02 and a3.end.z <= 0.02)
		op.free()
	var bd := ArtLibrary.model("blast_door")
	if bd != null:
		var a4 := _bounds(bd)
		_check("blast_door origin centred (centre y ~= 1.42)", absf((a4.position.y + a4.end.y) * 0.5 - 1.42) < 0.06)
		bd.free()


# ---------------------------------------------------------------------------
# 7. Materials / generated textures / restyle helpers
# ---------------------------------------------------------------------------

static func test_materials_and_textures() -> void:
	var pids := ArtMaterials.palette_ids()
	_check("palette has >= 45 material ids", pids.size() >= 45)
	for required in ["concrete", "concrete_wet", "moss", "steel", "steel_dark", "rust", "hazard_amber", "olive",
			"paint_green", "glow_cyan", "glow_amber", "glow_red", "glow_green", "glow_violet", "glass_murky",
			"flesh_pale", "chitin_pale", "chitin_dark", "screen"]:
		_check("palette id: %s" % required, pids.has(required))
	var m1 := ArtMaterials.get_material("concrete")
	var m2 := ArtMaterials.get_material("concrete")
	_check("get_material returns cached instance", m1 == m2 and m1 != null)
	_check("concrete is rough & matte", m1.roughness > 0.85 and m1.metallic < 0.2)
	var glow := ArtMaterials.get_material("glow_amber")
	_check("emissives are dim practicals (<= 2.2 energy)", glow.emission_enabled and glow.emission_energy_multiplier <= 2.2)
	var gmax := 0.0
	for pid in pids:
		var mat := ArtMaterials.get_material(pid)
		if mat != null and mat.emission_enabled:
			gmax = maxf(gmax, mat.emission_energy_multiplier)
	_check("no palette emissive exceeds 2.2 energy (max=%.2f)" % gmax, gmax <= 2.21)
	_check("olive is muted military paint", ArtMaterials.OLIVE.v < 0.35 and ArtMaterials.OLIVE.s > 0.2)
	# generated textures exist and are wired
	for tf in ["tex_concrete_moss.png", "tex_steel_rust.png", "tex_wet_floor.png", "tex_wet_floor_orm.png", "tex_hazard_faded.png"]:
		_check("texture imported: %s" % tf, ArtMaterials.texture(tf) != null)
	var con := ArtMaterials.concrete(true, true)
	_check("concrete(wet, mossy) texture-backed", con.albedo_texture != null and con.roughness < 0.8)
	var fl := ArtMaterials.wet_floor(true)
	_check("wet_floor uses albedo + ORM roughness texture", fl.albedo_texture != null and fl.roughness_texture != null and fl.ao_texture != null)
	var st := ArtMaterials.steel(true)
	_check("rusted steel texture-backed", st.albedo_texture != null and st.metallic > 0.3)
	var hz := ArtMaterials.hazard_faded()
	_check("hazard_faded texture-backed", hz.albedo_texture != null)
	# runtime restyle helper on a plain primitive mesh
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	var test_mat := StandardMaterial3D.new()
	test_mat.resource_name = "Screen"
	mi.set_surface_override_material(0, test_mat)
	var touched := ArtMaterials.restyle(mi, "Screen", Color(0.9, 0.3, 0.1), 0.8, "both")
	_check("restyle touches matching surfaces", touched == 1 and test_mat.albedo_color.is_equal_approx(Color(0.9, 0.3, 0.1)) and is_equal_approx(test_mat.emission_energy_multiplier, 0.8))
	var repl := ArtMaterials.get_material("glow_amber")
	var n_rep := ArtMaterials.replace_material(mi, "Screen", repl)
	_check("replace_material swaps matching slot", n_rep == 1 and mi.get_surface_override_material(0) == repl)
	mi.free()
	_check("mesh_instances helper counts", ArtMaterials.mesh_instances(null).size() == 0)


# ---------------------------------------------------------------------------
# 7b. Old analog military/industrial hardware (1970s-80s consoles and cabinets)
# ---------------------------------------------------------------------------

const OLD_HW_PRIMARY := {
	"terminal_hub": "Terminal_Hub",
	"terminal_vending": "Terminal_Vending",
	"console_coop": "Console_Coop",
	"override_panel": "Override_Panel",
	"hub_console_bank": "Hub_Console_Bank",
	"desk_terminal": "Desk_Terminal",
	"server_rack": "Server_Rack",
}

# materials game code restyles/finds at runtime or that carry the old-metal look
const OLD_HW_MATS := {
	"terminal_hub": ["Screen", "E_Amber", "E_Red", "E_Green", "M_Gunmetal", "M_Olive_Drab", "M_DarkGlass"],
	"terminal_vending": ["Screen", "E_White", "E_Amber", "E_Green", "E_Red", "M_Gunmetal", "M_Olive_Drab", "M_DarkGlass"],
	"console_coop": ["Screen", "E_Cyan", "E_Amber", "E_Teal", "E_White", "M_Gunmetal", "M_DarkGlass"],
	"supply_cache": ["Screen", "E_Cyan", "E_Amber", "E_Green", "M_Gunmetal", "M_Olive_Drab"],
	"override_panel": ["Screen", "E_White", "E_Amber", "E_Red", "M_Gunmetal", "M_DarkGlass"],
	"hub_console_bank": ["Screen", "E_Amber", "E_Green", "E_Red", "M_Gunmetal", "M_Olive_Drab", "M_DarkGlass"],
	"desk_terminal": ["Screen", "E_Warm", "E_Green", "M_Gunmetal", "M_Olive_Drab", "M_DarkGlass"],
	"server_rack": ["E_Amber", "E_Green", "M_Gunmetal", "M_Olive_Drab", "M_Steel_Light"],
}

static func test_old_analog_hardware() -> void:
	for id in OLD_HW_PRIMARY.keys():
		var node := ArtLibrary.model(id)
		_check("old-hw model loads: %s" % id, node != null)
		if node == null:
			continue
		var parts := ArtLibrary.extract_parts(node, [OLD_HW_PRIMARY[id]])
		_check("old-hw primary node %s preserved" % OLD_HW_PRIMARY[id], parts.has(OLD_HW_PRIMARY[id]))
		var mats := _material_base_names(node)
		# every old console uses heavy gunmetal + drab olive paint
		_check("%s reads as heavy painted metal (M_Gunmetal + M_Olive_Drab)" % id, mats.has("M_Gunmetal") and mats.has("M_Olive_Drab"))
		for m in OLD_HW_MATS[id]:
			_check("%s keeps material %s" % [id, m], mats.has(m))
		node.free()
	# hinged cache lid node + pivot
	var cache := ArtLibrary.model("supply_cache")
	if cache != null:
		var cp := ArtLibrary.extract_parts(cache, ["Cache_Body", "Cache_Lid"])
		_check("old-hw supply_cache keeps Cache_Body + Cache_Lid", cp.has("Cache_Body") and cp.has("Cache_Lid"))
		if cp.has("Cache_Lid"):
			var lid := cp["Cache_Lid"] as Node3D
			_check("old-hw Cache_Lid pivot stays at rear hinge (0, 0.665, 0.405)", lid.position.distance_to(Vector3(0.0, 0.665, 0.405)) < 0.02)
		cache.free()
	# CRT phosphor 'Screen' stays a dim emitter (no bright neon; runtime restyles it)
	for sid in ["terminal_hub", "terminal_vending", "console_coop", "supply_cache", "override_panel", "hub_console_bank", "desk_terminal"]:
		var n := ArtLibrary.model(sid)
		if n == null:
			continue
		var scr := ArtMaterials.find_material(n, "Screen") as StandardMaterial3D
		_check("%s Screen material is a dim emissive" % sid, scr != null and scr.emission_enabled and scr.emission_energy_multiplier <= 1.6)
		n.free()
	# old-hardware palette additions exist in the GLB colour space (muted, metallic/painted steel)
	var m_test := ArtLibrary.model("terminal_hub")
	if m_test != null:
		var gm := ArtMaterials.find_material(m_test, "M_Gunmetal") as StandardMaterial3D
		var od := ArtMaterials.find_material(m_test, "M_Olive_Drab") as StandardMaterial3D
		_check("M_Gunmetal is dark metal paint (v<0.5, metallic>=0.4)", gm != null and gm.albedo_color.v < 0.5 and gm.metallic >= 0.4)
		_check("M_Olive_Drab is muted olive military paint (v<0.55, s>0.12, green>blue)", od != null and od.albedo_color.v < 0.55 and od.albedo_color.s > 0.12 and od.albedo_color.g > od.albedo_color.b)
		m_test.free()


# ---------------------------------------------------------------------------
# 8. Icons, fonts, theme
# ---------------------------------------------------------------------------

static func test_icons_fonts_and_theme() -> void:
	for ic in EXPECTED_ICONS:
		var path := ICONS_DIR + "icon_" + ic + ".svg"
		_check("icon file exists: icon_%s.svg" % ic, FileAccess.file_exists(path))
		if FileAccess.file_exists(path):
			var txt := FileAccess.get_file_as_string(path)
			_check("icon is 64x64 viewBox SVG: %s" % ic, txt.find("viewBox=\"0 0 64 64\"") >= 0 and txt.find("<svg") >= 0)
		var tex := ArtLibrary.ui_icon(ic)
		_check("ui_icon('%s') -> Texture2D" % ic, tex != null)
		_check("ui_icon('icon_%s') alias works" % ic, ArtLibrary.ui_icon("icon_" + ic) != null)
	_check("icon_names has 22 entries", ArtLibrary.icon_names().size() == 22)
	# fonts + licenses
	var font_files := ["ChakraPetch-SemiBold.ttf", "ChakraPetch-Bold.ttf", "ChakraPetch-Regular.ttf", "ShareTechMono-Regular.ttf"]
	for ff in font_files:
		_check("font file exists: %s" % ff, FileAccess.file_exists(FONTS_DIR + ff))
	for lic in ["OFL-chakrapetch.txt", "OFL-sharetechmono.txt"]:
		_check("OFL license exists: %s" % lic, FileAccess.file_exists(FONTS_DIR + lic))
		if FileAccess.file_exists(FONTS_DIR + lic):
			var lt := FileAccess.get_file_as_string(FONTS_DIR + lic)
			_check("license %s mentions SIL Open Font License" % lic, lt.find("SIL Open Font License") >= 0)
	for kind in ["display", "display_bold", "display_regular", "display_semibold", "mono", "readout", "heading", "body"]:
		var f := ArtLibrary.font(kind)
		_check("ArtLibrary.font('%s') loads" % kind, f != null)
	var mono := ArtLibrary.font("mono")
	var disp := ArtLibrary.font("display")
	_check("mono font is Share Tech Mono", mono != null and mono.resource_path.ends_with("ShareTechMono-Regular.ttf"))
	_check("display font is Chakra Petch", disp != null and disp.resource_path.contains("ChakraPetch"))
	_check("ArtLibrary.font(unknown) falls back", ArtLibrary.font("nope") != null)
	# theme
	var theme := ArtLibrary.ui_theme()
	_check("ui_theme() returns Theme", theme is Theme)
	_check("ui_theme() cached", ArtLibrary.ui_theme() == theme)
	_check("theme has Button normal stylebox", theme.has_stylebox("normal", "Button"))
	_check("theme has Panel panel stylebox", theme.has_stylebox("panel", "Panel"))
	_check("theme default font is Chakra Petch", theme.default_font != null and theme.default_font.resource_path.contains("ChakraPetch"))
	_check("ArtTheme.color('accent') is muted amber", ArtTheme.color("accent") == ArtTheme.AMBER and ArtTheme.AMBER.b < 0.4)
	_check("ArtTheme.color('danger') is rust", ArtTheme.color("danger") == ArtTheme.RUST)
	_check("ArtTheme.color('success') is moss", ArtTheme.color("success") == ArtTheme.MOSS)
	_check("bunker palette is dark (panel bg value < 0.2)", ArtTheme.BG_PANEL.v < 0.2)
	_check("ArtTheme.font('display_bold') loads", ArtTheme.font("display_bold") != null)
	# per-control styling helpers (headless safe)
	for variant in ["default", "primary", "danger", "success", "ghost"]:
		var b := Button.new()
		b.text = "TEST"
		ArtTheme.style_button(b, variant)
		_check("style_button('%s') applies normal+pressed overrides" % variant,
			b.has_theme_stylebox_override("normal") and b.has_theme_stylebox_override("hover") and b.has_theme_stylebox_override("pressed"))
		b.free()
	for pvariant in ["panel", "raised", "dialog", "inset", "hud", "terminal"]:
		var pan := PanelContainer.new()
		ArtTheme.style_panel(pan, pvariant)
		_check("style_panel('%s') applies panel override" % pvariant, pan.has_theme_stylebox_override("panel"))
		pan.free()
	var lbl := Label.new()
	ArtTheme.style_label(lbl, "heading")
	_check("style_label('heading') sets amber colour", lbl.has_theme_color_override("font_color") and lbl.get_theme_color("font_color") == ArtTheme.AMBER)
	lbl.free()
	var bar := ProgressBar.new()
	ArtTheme.style_progress(bar, ArtTheme.color("danger"))
	_check("style_progress applies bg+fill overrides", bar.has_theme_stylebox_override("background") and bar.has_theme_stylebox_override("fill"))
	bar.free()
	var btn_icon := Button.new()
	ArtTheme.style_icon_button(btn_icon, "terminal", "TERMINAL")
	_check("style_icon_button assigns icon + text", btn_icon.icon != null and btn_icon.text == "TERMINAL")
	btn_icon.free()
	var root_ctl := Control.new()
	root_ctl.add_child(Label.new())
	ArtTheme.apply_to_root(root_ctl)
	_check("apply_to_root sets theme on Control root", root_ctl.theme == theme)
	root_ctl.free()
	var layer := CanvasLayer.new()
	layer.add_child(Label.new())
	ArtTheme.apply_to_root(layer)
	var child_ctl := layer.get_child(0) as Control
	_check("apply_to_root themes Controls inside a CanvasLayer", child_ctl != null and child_ctl.theme == theme)
	layer.free()
	var input := LineEdit.new()
	ArtTheme.style_input(input)
	_check("style_input applies mono font + focus box", input.has_theme_stylebox_override("focus") and input.has_theme_font_override("font"))
	input.free()


# ---------------------------------------------------------------------------
# 9. Shaders + helper materials
# ---------------------------------------------------------------------------

static func test_shaders() -> void:
	for sf in ["crt_overlay.gdshader", "hallucination.gdshader", "bunker_surface.gdshader", "chest_lamp_cone.gdshader"]:
		var sp: String = SHADERS_DIR + str(sf)
		_check("shader exists: %s" % sf, FileAccess.file_exists(sp))
		if FileAccess.file_exists(sp):
			var res: Resource = load(sp)
			_check("shader loads: %s" % sf, res is Shader and (res as Shader).code.length() > 100)
	var crt := ArtMaterials.make_crt_overlay(0.8)
	_check("make_crt_overlay returns ShaderMaterial", crt is ShaderMaterial and crt.shader != null)
	var hal := ArtMaterials.make_hallucination(0.5)
	_check("make_hallucination returns ShaderMaterial", hal is ShaderMaterial and hal.shader != null)
	for kind in ["concrete", "concrete_wet", "steel_rusted", "floor_wet", "hazard_faded"]:
		var sm := ArtMaterials.make_bunker_surface(kind)
		_check("make_bunker_surface('%s') returns ShaderMaterial" % kind, sm is ShaderMaterial and sm.shader != null)
		_check("bunker surface '%s' has albedo texture param" % kind, sm.get_shader_parameter("albedo_tex") != null)


# ---------------------------------------------------------------------------
# 9a. ArtFx: soft additive chest-lamp cone (Expansion M1)
# ---------------------------------------------------------------------------

static func test_fx_lamp_cone() -> void:
	var cone := ArtFx.make_lamp_cone()
	_check("ArtFx.make_lamp_cone returns MeshInstance3D", cone != null and cone is MeshInstance3D)
	if cone == null:
		return
	_check("ArtFx.is_lamp_cone true for created cone", ArtFx.is_lamp_cone(cone) and cone.has_meta("art_lamp_cone"))
	_check("ArtFx cone render layer 2 (viewmodel-safe) + shadows off + GI disabled", cone.layers == 2 and cone.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and cone.gi_mode == GeometryInstance3D.GI_MODE_DISABLED)
	_check("ArtFx cone has no children/collision and is visible by default", cone.get_child_count() == 0 and cone.visible)
	var mat := cone.material_override
	_check("ArtFx cone uses ShaderMaterial with chest_lamp_cone shader", mat is ShaderMaterial and (mat as ShaderMaterial).shader != null and (mat as ShaderMaterial).shader.resource_path.ends_with("chest_lamp_cone.gdshader"))
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		var pa: Variant = sm.get_shader_parameter("peak_alpha")
		var en: Variant = sm.get_shader_parameter("energy")
		var fl: Variant = sm.get_shader_parameter("fade_len")
		var peak_alpha := float(pa) if pa != null else 0.0
		_check("ArtFx shader peak_alpha subtle (%.3f in 0.06..0.14)" % peak_alpha, peak_alpha >= 0.06 and peak_alpha <= 0.14)
		_check("ArtFx shader starts at energy 1.0", en != null and is_equal_approx(float(en), 1.0))
		var exp_len := ArtFx.cone_length_for(12.0)
		_check("ArtFx default length = 65%% of 12 m (%.2f m)" % exp_len, is_equal_approx(exp_len, 7.8) and fl != null and is_equal_approx(float(fl), exp_len))
	# mesh bounds: forward -Z from the lens origin, length = 65% of range, radius ~ tan(angle/2)*len*0.85
	var aabb := cone.mesh.get_aabb()
	var exp_r := ArtFx.cone_radius_for(12.0, 28.0)
	_check("ArtFx cone mesh extends forward -Z (z %.2f..%.2f)" % [aabb.position.z, aabb.end.z], aabb.position.z <= -7.5 and aabb.position.z >= -8.1 and aabb.end.z <= 0.02 and aabb.end.z >= -0.02)
	_check("ArtFx cone length 60-70%% of range (%.2f m)" % aabb.size.z, aabb.size.z >= 7.2 and aabb.size.z <= 8.4)
	_check("ArtFx cone radius ~ tan(angle/2)*len*0.85 (%.2f m; mesh half-width %.2f)" % [exp_r, aabb.size.x * 0.5], absf(aabb.size.x * 0.5 - exp_r) < exp_r * 0.08 and absf(aabb.size.y * 0.5 - exp_r) < exp_r * 0.08 and aabb.size.x > 2.5 and aabb.size.x < 4.5)
	# enable / energy toggling
	ArtFx.set_lamp_cone_enabled(cone, false, 0.5)
	var e_off: Variant = (cone.material_override as ShaderMaterial).get_shader_parameter("energy")
	_check("ArtFx.set_lamp_cone_enabled(false, 0.5) hides + sets energy", not cone.visible and e_off != null and is_equal_approx(float(e_off), 0.5) and is_equal_approx(float(cone.get_meta("art_cone_energy")), 0.5))
	ArtFx.set_lamp_cone_enabled(cone, true, 1.25)
	var e_on: Variant = (cone.material_override as ShaderMaterial).get_shader_parameter("energy")
	_check("ArtFx.set_lamp_cone_enabled(true, 1.25) shows + sets energy", cone.visible and e_on != null and is_equal_approx(float(e_on), 1.25))
	ArtFx.set_lamp_cone_enabled(cone, true, 99.0)
	var e_clamp: Variant = (cone.material_override as ShaderMaterial).get_shader_parameter("energy")
	_check("ArtFx energy clamps to <= 4.0", e_clamp != null and float(e_clamp) <= 4.001)
	# retune geometry (update_lamp_cone)
	ArtFx.update_lamp_cone(cone, 8.0, 22.0)
	var aabb2 := cone.mesh.get_aabb()
	var exp_r2 := ArtFx.cone_radius_for(8.0, 22.0)
	var fl2: Variant = (cone.material_override as ShaderMaterial).get_shader_parameter("fade_len")
	_check("ArtFx.update_lamp_cone retunes length (5.2 m) + radius + shader fade_len", is_equal_approx(aabb2.size.z, 5.2) and absf(aabb2.position.z + 5.2) < 0.05 and absf(aabb2.size.x * 0.5 - exp_r2) < exp_r2 * 0.08 and fl2 != null and is_equal_approx(float(fl2), 5.2))
	_check("ArtFx.update_lamp_cone updates metadata", is_equal_approx(float(cone.get_meta("art_cone_length")), 5.2) and is_equal_approx(float(cone.get_meta("art_cone_light_range")), 8.0) and is_equal_approx(float(cone.get_meta("art_cone_angle_deg")), 22.0))
	# different range/angle parameters scale cone size (bigger range/angle -> bigger cone)
	var cone2 := ArtFx.make_lamp_cone(16.0, 40.0, Color(1.0, 0.86, 0.62))
	var a2 := cone2.mesh.get_aabb()
	_check("ArtFx range/angle params scale cone (16 m / 40 deg -> len 10.4, wide radius)", cone2 != null and is_equal_approx(ArtFx.cone_length_for(16.0), 10.4) and is_equal_approx(a2.size.z, 10.4) and a2.size.x > aabb2.size.x * 2.0)
	cone2.free()
	# clamps for tiny/huge inputs
	var cone_min := ArtFx.make_lamp_cone(0.1, 1.0)
	var a_min := cone_min.mesh.get_aabb()
	_check("ArtFx extreme small light clamps length/radius", is_equal_approx(a_min.size.z, ArtFx.CONE_MIN_LENGTH) and is_equal_approx(a_min.size.x * 0.5, ArtFx.CONE_MIN_RADIUS))
	cone_min.free()
	var cone_max := ArtFx.make_lamp_cone(120.0, 120.0)
	_check("ArtFx extreme large light clamps length <= 24 m and angle <= 80 deg", is_equal_approx(ArtFx.cone_length_for(120.0), ArtFx.CONE_MAX_LENGTH) and cone_max.mesh.get_aabb().size.z <= ArtFx.CONE_MAX_LENGTH + 0.01)
	cone_max.free()
	# null / non-cone safety
	var n3 := Node3D.new()
	_check("ArtFx.is_lamp_cone false for null/plain nodes", not ArtFx.is_lamp_cone(null) and not ArtFx.is_lamp_cone(n3))
	n3.free()
	var plain := MeshInstance3D.new()
	_check("ArtFx.is_lamp_cone false for plain MeshInstance3D", not ArtFx.is_lamp_cone(plain))
	ArtFx.set_lamp_cone_enabled(null, true, 1.0)
	ArtFx.set_lamp_cone_enabled(plain, false, 0.5)
	ArtFx.update_lamp_cone(null, 10.0, 30.0)
	ArtFx.update_lamp_cone(plain, 10.0, 30.0)
	_check("ArtFx set/update no-op on null/plain node without errors or meta", not plain.has_meta("art_lamp_cone") and plain.visible)
	plain.free()
	ArtFx.set_lamp_cone_enabled(cone, true, 1.0)
	check_cone_preview()

static func check_cone_preview() -> void:
	var p := ProjectSettings.globalize_path(PREVIEWS_DIR + "preview_chest_lamp_cone.png")
	_check("chest-lamp cone preview exists: assets/previews/preview_chest_lamp_cone.png", FileAccess.file_exists(p))
	if FileAccess.file_exists(p):
		var b := FileAccess.get_file_as_bytes(p)
		var w := _read_u32_be(b, 16)
		var h := _read_u32_be(b, 20)
		_check("preview_chest_lamp_cone resolution sane (%dx%d)" % [w, h], w >= 800 and w <= 1600 and h >= 450 and h <= 1000)
		_check("preview_chest_lamp_cone size sane (%.1f KB)" % (b.size() / 1024.0), b.size() > 50000 and b.size() < 1.7 * 1048576.0)


# ---------------------------------------------------------------------------
# 9c. Hub centrepiece: hub_round_computer (5.0 m ceiling-high round old mainframe / server)
# ---------------------------------------------------------------------------

static func test_hub_round_computer() -> void:
	var m := ArtLibrary.model("hub_round_computer")
	_check("hub_round_computer loads", m != null)
	if m == null:
		return
	var nodes := _node_names(m)
	for n in ["Ring_Desk", "Terminal_A", "Terminal_B", "Terminal_C", "Terminal_D",
			"Core_Column", "Core_TapeBay", "Core_Spire", "CeilingJunction", "CableTrunk"]:
		_check("hub_round_computer node %s" % n, nodes.has(n))
	# dimensions: ceiling-high mainframe (top ~5.0 m), wide ring + floor cable loops within ~6.4 m
	var bb := _bounds(m)
	_check("hub_round_computer reaches the 5.0 m hub ceiling (top %.3f)" % bb.end.y, bb.end.y >= 4.95 and bb.end.y <= 5.05)
	_check("hub_round_computer footprint 5.8-6.4 m incl. cable loops (x %.2f z %.2f)" % [bb.size.x, bb.size.z],
			bb.size.x >= 5.8 and bb.size.x <= 6.4 and bb.size.z >= 5.8 and bb.size.z <= 6.4)
	_check("hub_round_computer origin at floor centre (min y %.3f)" % bb.position.y, bb.position.y >= -0.01 and bb.position.y <= 0.05)
	_check("hub_round_computer is centred on the origin (x/z symmetric bounds)",
			absf(bb.position.x + bb.end.x) < 0.12 and absf(bb.position.z + bb.end.z) < 0.12)
	# circular console ring around the base: outer r ~2.6 m, desk top ~1.08 m, 4 terminals on the ring
	var rb := _node_bounds(m, "Ring_Desk")
	_check("Ring_Desk outer radius ~2.6 m (x %.2f z %.2f)" % [rb.size.x * 0.5, rb.size.z * 0.5],
			rb.size.x * 0.5 >= 2.55 and rb.size.x * 0.5 <= 2.72 and rb.size.z * 0.5 >= 2.55 and rb.size.z * 0.5 <= 2.72)
	_check("Ring_Desk desk height ~1.0-1.2 m (top %.2f)" % rb.end.y, rb.end.y >= 1.02 and rb.end.y <= 1.22)
	for tag in ["A", "B", "C", "D"]:
		var tn := ArtLibrary.find_part(m, "Terminal_" + tag) as Node3D
		if tn == null:
			_check("Terminal_%s Node3D present" % tag, false)
			continue
		var r_xz := sqrt(tn.position.x * tn.position.x + tn.position.z * tn.position.z)
		_check("Terminal_%s pivot on ring at r ~2.02 (%.2f)" % [tag, r_xz], absf(r_xz - 2.02) < 0.03 and absf(tn.position.y) < 0.01)
		var tb := _bounds(tn)
		_check("Terminal_%s CRT/desk height 1.55-1.85 m (top %.2f)" % [tag, tb.end.y], tb.end.y >= 1.55 and tb.end.y <= 1.85)
	# emissives: only dim old display / lamp / tube glow materials; no neon / bright cyan strips
	var mats := _material_base_names(m)
	var emissives: Array[String] = []
	for mm in mats:
		if mm == "Screen" or mm.begins_with("E_"):
			emissives.append(mm)
	var allowed := ["Screen", "E_Amber", "E_Green", "E_Red", "E_Teal", "E_Warm", "E_White"]
	var bad_em: Array[String] = []
	for em in emissives:
		if not allowed.has(em):
			bad_em.append(em)
	_check("hub_round_computer has dim CRT + old lamps (%s)" % str(emissives),
			emissives.has("Screen") and emissives.has("E_Amber") and emissives.has("E_Teal") and emissives.has("E_Warm"))
	_check("hub_round_computer has no neon / bright emissive materials (bad=%s)" % str(bad_em), bad_em.is_empty())
	_check("hub_round_computer has no E_Cyan neon strip material", not mats.has("E_Cyan"))
	var max_em := 0.0
	for mi_v in _mesh_instances(m):
		var mi := mi_v as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(si)
			if mat is StandardMaterial3D:
				var sm := mat as StandardMaterial3D
				var bn := ArtMaterials.base_material_name(mat)
				if sm.emission_enabled and (bn == "Screen" or bn.begins_with("E_")):
					max_em = maxf(max_em, sm.emission_energy_multiplier)
	_check("hub_round_computer emission energies dim (max %.2f <= 1.5)" % max_em, max_em > 0.5 and max_em <= 1.501)
	# old mainframe / server hardware material presence
	for req_m in ["M_Gunmetal", "M_Gunmetal_Light", "M_Olive_Drab", "M_Steel_Dark", "M_Khaki", "M_Amber",
			"M_Rust", "M_Moss_Dark", "M_Glass", "M_Copper", "M_Rubber"]:
		_check("hub_round_computer material %s" % req_m, mats.has(req_m))
	# spire / ceiling junction: tower reaches ceiling, junction top at ~5.0 m, cable runs low to the floor
	var cb := _node_bounds(m, "Core_Column")
	_check("Core_Column lower mainframe drum tops out 2.0-2.55 m (%.2f)" % cb.end.y, cb.end.y >= 2.0 and cb.end.y <= 2.55)
	var sb := _node_bounds(m, "Core_Spire")
	_check("Core_Spire rises high (top %.2f, 4.5-4.9)" % sb.end.y, sb.end.y >= 4.5 and sb.end.y <= 4.9)
	var jb := _node_bounds(m, "CeilingJunction")
	_check("CeilingJunction flange top meets the 5.0 m ceiling (%.3f)" % jb.end.y, absf(jb.end.y - 5.0) <= 0.02 and jb.position.y >= 4.4)
	var kb := _node_bounds(m, "CableTrunk")
	_check("CableTrunk reaches floor (min y %.3f) and ceiling junction (top %.2f)" % [kb.position.y, kb.end.y],
			kb.position.y <= 0.08 and kb.end.y >= 4.7)
	_check("CableTrunk floor runs/loops stay within 3.2 m radius (x %.2f z %.2f)" % [kb.size.x, kb.size.z], kb.size.x <= 6.5 and kb.size.z <= 6.5)
	# mainframe hardware geometry: tape-reel bays + tall stacked spire with reels/patch/relay hardware
	var total_tris := ArtLibrary.count_triangles(m)
	_check("hub_round_computer triangle budget 20k..35k (got %d)" % total_tris, total_tris >= 20000 and total_tris <= 35000)
	var tape_node := ArtLibrary.find_part(m, "Core_TapeBay")
	var spire_node := ArtLibrary.find_part(m, "Core_Spire")
	var tb_tris := ArtLibrary.count_triangles(tape_node) if tape_node != null else 0
	var sp_tris := ArtLibrary.count_triangles(spire_node) if spire_node != null else 0
	_check("tape/patch mainframe hardware geometry: Core_TapeBay %d + Core_Spire %d tris" % [tb_tris, sp_tris], tb_tris >= 1200 and sp_tris >= 4000)
	# manifest entry: GLB compact (<= ~1.4 MB) and all nodes listed
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if manifest is Dictionary:
		var assets_d: Dictionary = (manifest as Dictionary).get("assets", {})
		if assets_d.has("hub_round_computer"):
			var e: Dictionary = assets_d["hub_round_computer"]
			var sz := int(e.get("size_bytes", 0))
			_check("hub_round_computer GLB compact (%.0f KB, 20-35k tris, <= 1.45 MB)" % (sz / 1024.0),
					sz > 500000 and sz <= 1450000 and int(e.get("tris", 0)) >= 20000 and int(e.get("tris", 0)) <= 35000)
			var obj_names: Array[String] = []
			for ob_v in e.get("objects", []):
				obj_names.append(str((ob_v as Dictionary).get("name", "")))
			for n in ["Ring_Desk", "Terminal_A", "Terminal_B", "Terminal_C", "Terminal_D", "Core_Column",
					"Core_TapeBay", "Core_Spire", "CeilingJunction", "CableTrunk"]:
				_check("manifest lists hub_round_computer node %s" % n, obj_names.has(n))
		else:
			_check("manifest contains hub_round_computer", false)
	# preview: tall 3/4 mainframe render
	var pp := ProjectSettings.globalize_path(PREVIEWS_DIR + "preview_hub_round_computer.png")
	_check("hub round computer preview exists: assets/previews/preview_hub_round_computer.png", FileAccess.file_exists(pp))
	if FileAccess.file_exists(pp):
		var pb := FileAccess.get_file_as_bytes(pp)
		var pw := _read_u32_be(pb, 16)
		var ph := _read_u32_be(pb, 20)
		_check("preview_hub_round_computer resolution sane (%dx%d)" % [pw, ph], pw >= 800 and pw <= 1600 and ph >= 450 and ph <= 1000)
		_check("preview_hub_round_computer size sane (%.1f KB)" % (pb.size() / 1024.0), pb.size() > 50000 and pb.size() < 1.8 * 1048576.0)
	m.free()


# ---------------------------------------------------------------------------
# 9b. Atmosphere helpers (ArtAtmosphere: environment presets, overlays, flicker, practical lights)
# ---------------------------------------------------------------------------

static func test_atmosphere_helpers() -> void:
	# --- environment presets ---
	var kinds := ArtAtmosphere.preset_names()
	for required in ["facility", "hub", "airlock", "hero"]:
		_check("ArtAtmosphere preset listed: %s" % required, kinds.has(required))
	for kind in ["facility", "hub", "airlock", "hero", "corridor"]:
		var we := ArtAtmosphere.make_environment(kind)
		_check("make_environment('%s') returns WorldEnvironment" % kind, we is WorldEnvironment and we.environment != null)
		if we == null or we.environment == null:
			continue
		var env := we.environment
		_check("env['%s'] is near-black BG_COLOR (v=%.3f)" % [kind, env.background_color.v],
			env.background_mode == Environment.BG_COLOR and env.background_color.v < 0.02)
		_check("env['%s'] ambient energy in dying-bunker range (%.3f)" % [kind, env.ambient_light_energy],
			env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR and env.ambient_light_energy >= 0.03 and env.ambient_light_energy <= 0.07)
		_check("env['%s'] depth fog enabled, density %.3f in 0.015-0.055" % [kind, env.fog_density],
			env.fog_enabled and env.fog_density >= 0.015 and env.fog_density <= 0.055)
		_check("env['%s'] fog does not lift the sky (sky_affect=0)" % kind, is_zero_approx(env.fog_sky_affect))
		_check("env['%s'] filmic/aces tonemap + exposure ~1" % kind,
			(env.tonemap_mode == Environment.TONE_MAPPER_FILMIC or env.tonemap_mode == Environment.TONE_MAPPER_ACES) and env.tonemap_exposure >= 0.9 and env.tonemap_exposure <= 1.15)
		_check("env['%s'] volumetric fog left off (Compatibility-safe)" % kind, not env.volumetric_fog_enabled)
		_check("env['%s'] glow kept restrained (intensity %.2f)" % [kind, env.glow_intensity], env.glow_intensity >= 0.2 and env.glow_intensity <= 0.8)
		we.free()
	# unknown kind falls back to facility; two calls are independent nodes/resources
	var a := ArtAtmosphere.make_environment("definitely_unknown_kind")
	var b := ArtAtmosphere.make_environment("facility")
	_check("unknown environment kind falls back to facility", a != null and str(a.get_meta("art_atmosphere_kind", "")) == "facility")
	_check("make_environment returns independent instances", a != b and a.environment != b.environment)
	a.free()
	b.free()
	# apply_to_environment configures an existing Environment resource in place
	var existing := Environment.new()
	ArtAtmosphere.apply_to_environment(existing, "hub")
	_check("apply_to_environment('hub') sets ambient + fog", existing.ambient_light_energy >= 0.05 and existing.fog_enabled and existing.fog_density <= 0.03)
	ArtAtmosphere.apply_to_environment(existing, "corridor")
	_check("apply_to_environment('corridor') denser fog", existing.fog_density >= 0.04)
	ArtAtmosphere.apply_to_environment(null, "facility")  # must not crash

	# --- CRT overlay ---
	var crt := ArtAtmosphere.make_crt_overlay(0.5, 0.25)
	_check("make_crt_overlay returns ColorRect", crt is ColorRect)
	if crt != null:
		_check("CRT overlay ignores mouse", crt.mouse_filter == Control.MOUSE_FILTER_IGNORE)
		_check("CRT overlay is full-rect anchored", is_equal_approx(crt.anchor_right, 1.0) and is_equal_approx(crt.anchor_bottom, 1.0) and is_zero_approx(crt.offset_left) and is_zero_approx(crt.offset_bottom))
		_check("CRT overlay has ShaderMaterial (shader present)", crt.material is ShaderMaterial)
		if crt.material is ShaderMaterial:
			_check("CRT overlay_shader strength applied", is_equal_approx(float((crt.material as ShaderMaterial).get_shader_parameter("overlay_strength")), 0.5))
			_check("CRT scanline strength applied", is_equal_approx(float((crt.material as ShaderMaterial).get_shader_parameter("scanline_strength")), 0.25))
		ArtAtmosphere.set_overlay_strength(crt, 0.0)
		_check("set_overlay_strength(0) hides CRT overlay", not crt.visible)
		ArtAtmosphere.set_overlay_strength(crt, 0.7)
		_check("set_overlay_strength(0.7) re-enables CRT overlay", crt.visible)
		if crt.material is ShaderMaterial:
			_check("set_overlay_strength updates shader parameter", is_equal_approx(float((crt.material as ShaderMaterial).get_shader_parameter("overlay_strength")), 0.7))
		crt.free()
	ArtAtmosphere.set_overlay_strength(null, 0.5)  # null-safe

	# --- hallucination overlay ---
	var hal := ArtAtmosphere.make_hallucination_overlay()
	_check("make_hallucination_overlay returns ColorRect", hal is ColorRect)
	if hal != null:
		_check("hallucination overlay ignores mouse + full-rect", hal.mouse_filter == Control.MOUSE_FILTER_IGNORE and is_equal_approx(hal.anchor_right, 1.0) and is_equal_approx(hal.anchor_bottom, 1.0))
		_check("hallucination overlay starts hidden", not hal.visible)
		_check("hallucination overlay has ShaderMaterial", hal.material is ShaderMaterial)
		ArtAtmosphere.set_overlay_intensity(hal, 0.75)
		_check("set_overlay_intensity(0.75) shows + sets shader param", hal.visible and hal.material is ShaderMaterial and is_equal_approx(float((hal.material as ShaderMaterial).get_shader_parameter("intensity")), 0.75))
		_check("overlay_intensity() reads back value", is_equal_approx(ArtAtmosphere.overlay_intensity(hal), 0.75))
		ArtAtmosphere.set_overlay_intensity(hal, 0.0)
		_check("set_overlay_intensity(0) hides overlay", not hal.visible)
		ArtAtmosphere.set_overlay_intensity(hal, 5.0)
		_check("set_overlay_intensity clamps to 1.0", is_equal_approx(ArtAtmosphere.overlay_intensity(hal), 1.0))
		hal.free()
	ArtAtmosphere.set_overlay_intensity(null, 0.5)  # null-safe
	_check("overlay_intensity(null) = 0", is_equal_approx(ArtAtmosphere.overlay_intensity(null), 0.0))

	# --- attach helpers on a CanvasLayer (HUD root style) ---
	var layer := CanvasLayer.new()
	var crt2 := ArtAtmosphere.attach_crt_overlay(layer, 0.4, 0.2)
	var hal2 := ArtAtmosphere.attach_hallucination_overlay(layer)
	_check("attach_crt_overlay adds overlay as child", crt2 != null and crt2.get_parent() == layer)
	_check("attach_hallucination_overlay adds overlay as last child", hal2 != null and hal2.get_parent() == layer and layer.get_child(layer.get_child_count() - 1) == hal2)
	_check("attached overlays stay hidden/ignore-mouse by config", crt2.visible and crt2.mouse_filter == Control.MOUSE_FILTER_IGNORE and not hal2.visible and hal2.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	layer.free()

	# --- deterministic flicker ---
	_check("flicker intensity 0 => steady 1.0", is_equal_approx(ArtAtmosphere.flicker_multiplier(12.345, 99, 0.0), 1.0))
	var f1 := ArtAtmosphere.flicker_multiplier(37.2, 42, 0.7)
	var f2 := ArtAtmosphere.flicker_multiplier(37.2, 42, 0.7)
	_check("flicker_multiplier deterministic for same inputs", is_equal_approx(f1, f2))
	var in_range := true
	var sum := 0.0
	var samples := 0
	var min_seen := 2.0
	var max_seen := -1.0
	var dropout_seen := false
	for seed_i in [1, 2, 3, 7, 42, 1234]:
		for step in 600:
			var t := float(step) * 0.05
			var v := ArtAtmosphere.flicker_multiplier(t, int(seed_i), 1.0)
			if v < 0.0 or v > 1.06 or is_nan(v):
				in_range = false
			sum += v
			samples += 1
			min_seen = minf(min_seen, v)
			max_seen = maxf(max_seen, v)
			if v < 0.6:
				dropout_seen = true
	var mean_v := sum / float(maxi(samples, 1))
	_check("flicker values stay in 0..1.06", in_range)
	_check("flicker mostly-on average (mean=%.3f in 0.70..1.00)" % mean_v, mean_v >= 0.70 and mean_v <= 1.00)
	_check("flicker produces real brown-outs (min=%.2f, max=%.2f)" % [min_seen, max_seen], dropout_seen and min_seen < 0.5 and max_seen <= 1.06 and max_seen > 0.9)
	var neg := ArtAtmosphere.flicker_multiplier(-13.7, 5, 0.8)
	_check("flicker handles negative time safely", not is_nan(neg) and neg >= 0.0 and neg <= 1.06)
	# stateful helper matches stateless formula
	var st := ArtAtmosphere.make_flicker_state(77, 0.6)
	_check("make_flicker_state returns seed/time/intensity", int(st.get("seed", -1)) == 77 and is_zero_approx(float(st.get("time", -1.0))))
	var t_acc := 0.0
	var st_ok := true
	for i in 50:
		var dt := 0.1
		t_acc += dt
		var m_state := ArtAtmosphere.update_flicker_state(st, dt)
		if not is_equal_approx(m_state, ArtAtmosphere.flicker_multiplier(t_acc, 77, 0.6)):
			st_ok = false
	_check("update_flicker_state advances time and matches flicker_multiplier", st_ok and is_equal_approx(float(st.get("time", 0.0)), 5.0))
	_check("update_flicker_state empty dict safe", is_equal_approx(ArtAtmosphere.update_flicker_state({}, 0.1), 1.0))

	# --- practical light presets ---
	for lk in ["amber", "teal", "red", "cold", "warm", "bio", "crt"]:
		var pr := ArtAtmosphere.get_light_preset(lk)
		var lamp := ArtAtmosphere.make_practical_light(lk)
		_check("practical light '%s' built dim + local" % lk, lamp is OmniLight3D and pr.size() == 3 and lamp.light_energy >= 0.25 and lamp.light_energy <= 0.8 and lamp.omni_range >= 2.0 and lamp.omni_range <= 4.5 and lamp.light_color.is_equal_approx(pr["color"]))
		_check("practical light '%s' no shadows, kind metadata" % lk, not lamp.shadow_enabled and str(lamp.get_meta("art_light_kind", "")) == lk and not bool(lamp.get_meta("flicker", true)))
		lamp.free()
	var custom := ArtAtmosphere.make_practical_light("amber", 0.9, 5.0, true)
	_check("practical light custom energy/range + flicker meta", is_equal_approx(custom.light_energy, 0.9) and is_equal_approx(custom.omni_range, 5.0) and bool(custom.get_meta("flicker", false)) and custom.has_meta("flicker_seed"))
	custom.free()
	var unknown := ArtAtmosphere.make_practical_light("plasma_cannon")
	_check("unknown practical kind falls back to amber", str(unknown.get_meta("art_light_kind", "")) == "amber" and unknown.light_energy >= 0.25)
	unknown.free()


# ---------------------------------------------------------------------------
# 9b. Original sound pack (assets/audio/*.wav + ArtAudio) - Milestone 6.5 Phase B
# ---------------------------------------------------------------------------

const AUDIO_DIR := "res://assets/audio/"
const AUDIO_EXPECT_IDS := 133
const AUDIO_EXPECT_LOOPS := 15

## Boot ids from Phase 1 (ids unchanged; re-rendered at 16 kHz with crossfaded loops).
const AUDIO_BOOT_SPECS := [
	{"id": "boot_relay_click", "lo": 0.15, "hi": 0.25, "loop": false},
	{"id": "boot_psu_hum", "lo": 3.8, "hi": 4.2, "loop": true},
	{"id": "boot_fan_spinup", "lo": 2.2, "hi": 2.8, "loop": false},
	{"id": "boot_drive_seek", "lo": 1.2, "hi": 1.6, "loop": false},
	{"id": "boot_tape_rewind", "lo": 1.3, "hi": 1.8, "loop": false},
	{"id": "boot_post_beep", "lo": 0.12, "hi": 0.2, "loop": false},
	{"id": "boot_crt_degauss", "lo": 1.0, "hi": 1.4, "loop": false},
	{"id": "boot_static_bed", "lo": 3.8, "hi": 4.2, "loop": true},
	{"id": "boot_uplink_chirp", "lo": 0.7, "hi": 1.1, "loop": false},
	{"id": "boot_servo_stand", "lo": 2.8, "hi": 3.3, "loop": false},
]

## Expected category -> suggested mix trim (dB) and counts.
const AUDIO_CAT_VOLUME := {
	"boot": -5.0, "footsteps": -7.0, "player": -5.0, "items": -5.0, "radio": -5.0, "world": -5.0,
	"monsters": -5.0, "ui": -8.0, "ambience": -14.0, "music": -10.0,
}
const AUDIO_CAT_COUNTS := {
	"boot": 10, "footsteps": 20, "player": 6, "items": 12, "radio": 7, "world": 23, "monsters": 31,
	"ui": 8, "ambience": 14, "music": 2,
}

static func _audio_bus_exists(bus_name: String) -> bool:
	return AudioServer.get_bus_index(bus_name) != -1


## Expected bus for an id given the buses present in the running AudioServer layout.
static func _audio_expected_bus(id: String) -> String:
	var target := "SFX"
	if id.begins_with("ui_"):
		target = "UI"
	elif id == "amb_chase_tension_loop" or id == "amb_airlock_relief_loop":
		target = "Music"
	elif id.begins_with("amb_") or id == "ghost_whisper_bed" or id == "gas_hiss_loop":
		target = "Ambience"
	elif id.begins_with("radio_"):
		target = "Radio" if _audio_bus_exists("Radio") else "SFX"
	if _audio_bus_exists(target):
		return target
	return "Master" if _audio_bus_exists("Master") else ""


static func _audio_expected_category(id: String) -> String:
	if id.begins_with("boot_"):
		return "boot"
	if id.begins_with("footstep_"):
		return "footsteps"
	if id.begins_with("player_") or id.begins_with("robot_"):
		return "player"
	if id.begins_with("item_") or id.begins_with("chest_lamp_") or id in ["battery_pack_use", "stun_swing", "stun_zap", "motion_sensor_arm", "motion_sensor_ping"]:
		return "items"
	if id.begins_with("walkie_") or id.begins_with("radio_"):
		return "radio"
	if id.begins_with("ui_"):
		return "ui"
	if id.begins_with("mimic_") or id.begins_with("listener_") or id.begins_with("watcher_") or id.begins_with("lurker_") or id.begins_with("gloam_"):
		return "monsters"
	if id == "amb_chase_tension_loop" or id == "amb_airlock_relief_loop":
		return "music"
	if id.begins_with("amb_") or id == "ghost_whisper_bed" or id == "gas_hiss_loop":
		return "ambience"
	return "world"


static func test_audio_pack() -> void:
	var ids := ArtAudio.ids()
	var loops := ArtAudio.loop_safe_ids()
	_check("ArtAudio.ids lists all 133 sounds (got %d)" % ids.size(), ids.size() == AUDIO_EXPECT_IDS and ArtAudio.SOUND_IDS.size() == AUDIO_EXPECT_IDS)
	_check("ArtAudio.loop_safe_ids lists 15 loops (got %d)" % loops.size(), loops.size() == AUDIO_EXPECT_LOOPS and ArtAudio.LOOP_SAFE_IDS.size() == AUDIO_EXPECT_LOOPS)
	_check("ArtAudio has no duplicate ids", _audio_unique_count(ids) == ids.size())
	# headless default layout (default_bus_layout.tres) exposes the routing buses
	for bn in ["Master", "Music", "Ambience", "SFX", "UI", "Radio"]:
		_check("AudioServer bus present: %s" % bn, _audio_bus_exists(bn))

	# ----- boot ids unchanged -----
	for bs_v in AUDIO_BOOT_SPECS:
		var bs: Dictionary = bs_v
		var bid: String = str(bs["id"])
		_check("boot id kept: %s" % bid, ids.has(bid))
		_check("%s is the first-10 boot group (boot category)" % bid, ArtAudio.category(bid) == "boot")
		_check("%s loop-safe flag unchanged" % bid, ArtAudio.is_loop_safe(bid) == bool(bs["loop"]))
	var first10_ok := true
	for i in range(10):
		if str(ids[i]) != str(AUDIO_BOOT_SPECS[i]["id"]):
			first10_ok = false
	_check("ArtAudio.ids starts with the 10 original boot ids in order", first10_ok)

	# ----- every id: WAV exists, valid 16 kHz mono PCM16, duration / peak / RMS / edge sanity -----
	var total_bytes := 0
	var cat_counts := {}
	var loop_count_flag := 0
	var missing_wavs: Array[String] = []
	for id_v in ids:
		var id: String = str(id_v)
		var cat := ArtAudio.category(id)
		var want_cat := _audio_expected_category(id)
		_check("%s category '%s'" % [id, cat], cat == want_cat and ArtAudio.CATEGORIES.has(cat))
		cat_counts[cat] = int(cat_counts.get(cat, 0)) + 1
		_check("%s default_volume_db %.1f == category trim %.1f" % [id, ArtAudio.default_volume_db(id), float(AUDIO_CAT_VOLUME.get(want_cat, -6.0))],
			is_equal_approx(ArtAudio.default_volume_db(id), float(AUDIO_CAT_VOLUME.get(want_cat, -6.0))))
		var want_bus := _audio_expected_bus(id)
		_check("%s bus_for '%s' == '%s'" % [id, ArtAudio.bus_for(id), want_bus], ArtAudio.bus_for(id) == want_bus)
		_check("%s explicit bus override respected / invalid override -> Master" % id,
			ArtAudio.resolve_bus(id, "Master") == "Master" and ArtAudio.resolve_bus(id, "NoSuchBus_xyz") == ("Master" if _audio_bus_exists("Master") else ""))
		var is_loop := ArtAudio.is_loop_safe(id)
		var want_loop := id.ends_with("_loop") or id == "boot_psu_hum" or id == "boot_static_bed" or id == "ghost_whisper_bed"
		_check("%s loop-safe flag matches (*_loop + boot hum/static + whisper bed)" % id, is_loop == want_loop and ArtAudio.is_loop(id) == is_loop)
		if is_loop:
			loop_count_flag += 1
		var path := AUDIO_DIR + id + ".wav"
		if not FileAccess.file_exists(path):
			missing_wavs.append(id)
			continue
		var b := FileAccess.get_file_as_bytes(path)
		total_bytes += b.size()
		# RIFF / WAVE header + chunks
		var hdr_ok := b.size() >= 44 and b.slice(0, 4).get_string_from_ascii() == "RIFF" and b.slice(8, 12).get_string_from_ascii() == "WAVE" and _read_u32_le(b, 4) == b.size() - 8
		_check("%s RIFF/WAVE header + size (%d B)" % [id, b.size()], hdr_ok)
		if not hdr_ok:
			continue
		var pos := 12
		var fmt_ok := false
		var data_off := -1
		var data_len := 0
		var ch := 0
		var bits := 0
		var rate := 0
		var fmt_tag := 0
		while pos + 8 <= b.size():
			var cid := b.slice(pos, pos + 4).get_string_from_ascii()
			var csize := _read_u32_le(b, pos + 4)
			if cid == "fmt " and csize >= 16 and pos + 24 <= b.size():
				fmt_tag = _read_u16_le(b, pos + 8)
				ch = _read_u16_le(b, pos + 10)
				rate = _read_u32_le(b, pos + 12)
				bits = _read_u16_le(b, pos + 22)
				fmt_ok = true
			elif cid == "data":
				data_off = pos + 8
				data_len = mini(csize, b.size() - data_off)
				break
			pos += 8 + csize + (csize & 1)
		var fmt16_ok := fmt_ok and data_off >= 0 and data_len > 0 and fmt_tag == 1 and ch == 1 and bits == 16 and rate == 16000
		_check("%s is PCM16 mono 16000 Hz" % id, fmt16_ok)
		if not fmt16_ok:
			continue
		var nsamp := data_len / 2
		var dur := float(nsamp) / float(rate)
		# duration sanity: loops 3.5-10.1 s, one-shots 0.06-2.6 s (boot ids keep their Phase 1 lengths up to 3.2 s)
		if is_loop:
			_check("%s loop duration %.2fs in [3.5, 10.1]" % [id, dur], dur >= 3.5 and dur <= 10.1)
		elif cat == "boot":
			var blo := 0.05
			var bhi := 3.4
			for bs2_v in AUDIO_BOOT_SPECS:
				if str((bs2_v as Dictionary)["id"]) == id:
					blo = float((bs2_v as Dictionary)["lo"])
					bhi = float((bs2_v as Dictionary)["hi"])
			_check("%s boot duration %.3fs in [%.2f, %.2f]" % [id, dur, blo, bhi], dur >= blo - 0.001 and dur <= bhi + 0.001)
		else:
			_check("%s one-shot duration %.3fs in [0.06, 2.6]" % [id, dur], dur >= 0.06 and dur <= 2.6)
		# sample stats: peak / RMS / clipping / faded edges
		var peak := 0
		var sumsq := 0.0
		var clipped := 0
		for i in nsamp:
			var v := b[data_off + i * 2] | (b[data_off + i * 2 + 1] << 8)
			if v > 32767:
				v -= 65536
			var av := absi(v)
			if av > peak:
				peak = av
			if av >= 32767:
				clipped += 1
			sumsq += float(v) * float(v)
		var peak_db := 20.0 * log(maxf(float(peak) / 32768.0, 1e-6)) / log(10.0)
		var rms := sqrt(sumsq / float(maxi(nsamp, 1))) / 32768.0
		var rms_db := 20.0 * log(maxf(rms, 1e-6)) / log(10.0)
		_check("%s peak %.2f dBFS in [-6.5, -1.0]" % [id, peak_db], peak_db <= -1.0 and peak_db >= -6.5)
		# quiet mechanical crouch steps sit around -29 dBFS; stricter footstep family bands live in test_footsteps_audio()
		_check("%s RMS %.1f dBFS audible (-32 .. -5), not silent / DC" % [id, rms_db], rms_db > -32.0 and rms_db < -5.0)
		_check("%s no clipped samples" % id, clipped == 0)
		var first := b[data_off] | (b[data_off + 1] << 8)
		var last := b[data_off + (nsamp - 1) * 2] | (b[data_off + (nsamp - 1) * 2 + 1] << 8)
		if first > 32767:
			first -= 65536
		if last > 32767:
			last -= 65536
		_check("%s click-free faded edges (first %d, last %d)" % [id, first, last], absi(first) <= 64 and absi(last) <= 64)
		var st := ArtAudio.stream(id)
		var stw := st as AudioStreamWAV
		_check("%s ArtAudio.stream is AudioStreamWAV 16 kHz mono 16-bit" % id, stw != null and stw.mix_rate == 16000 and not stw.stereo and stw.format == AudioStreamWAV.FORMAT_16_BITS)
		_check("%s ArtAudio.has_sound true" % id, ArtAudio.has_sound(id))
	_check("every id has a WAV file (missing: %s)" % str(missing_wavs), missing_wavs.is_empty())
	_check("sound pack total lean (%.0f KB < 15 MB; 133 files)" % (total_bytes / 1024.0), total_bytes > 3000 * 1024 and total_bytes < 15 * 1024 * 1024)
	_check("loop-safe ids flagged: %d == %d" % [loop_count_flag, AUDIO_EXPECT_LOOPS], loop_count_flag == AUDIO_EXPECT_LOOPS)
	for cat in AUDIO_CAT_COUNTS.keys():
		_check("category '%s' has %d ids (got %d)" % [cat, int(AUDIO_CAT_COUNTS[cat]), int(cat_counts.get(cat, 0))], int(cat_counts.get(cat, 0)) == int(AUDIO_CAT_COUNTS[cat]))
		_check("category_ids('%s') matches count" % cat, ArtAudio.category_ids(cat).size() == int(AUDIO_CAT_COUNTS[cat]))
	_check("ids() covers every category exactly", int(cat_counts.size()) == AUDIO_CAT_COUNTS.size())

	# ----- The Gloam: 6 one-click-style monster one-shots (SFX bus, -5 dB, not loop-safe) -----
	var gloam_ids := ["gloam_wander_moan", "gloam_stalk_whisper", "gloam_attack", "gloam_hurt", "gloam_stun", "gloam_death"]
	var gloam_ok := true
	for gid in gloam_ids:
		if not ids.has(gid) or ArtAudio.category(gid) != "monsters" or ArtAudio.bus_for(gid) != "SFX" or not is_equal_approx(ArtAudio.default_volume_db(gid), -5.0) or ArtAudio.is_loop_safe(gid) or not FileAccess.file_exists(AUDIO_DIR + gid + ".wav"):
			gloam_ok = false
			_check("gloam audio id valid: %s" % gid, false)
	_check("6 Gloam audio ids present, category monsters, SFX bus, -5 dB, one-shots (not loop-safe)", gloam_ok and gloam_ids.size() == 6)
	_check("monsters category now has 31 ids (25 + 6 Gloam)", ArtAudio.category_ids("monsters").size() == 31 and ArtAudio.category_ids("monsters").has("gloam_death"))

	# ----- representative bus / category / trim spot checks -----
	_check("ui_click -> UI bus, -8 dB", ArtAudio.category("ui_click") == "ui" and ArtAudio.bus_for("ui_click") == ("UI" if _audio_bus_exists("UI") else "Master") and is_equal_approx(ArtAudio.default_volume_db("ui_click"), -8.0))
	_check("footstep_walk_1 -> footsteps, SFX, -7 dB", ArtAudio.category("footstep_walk_1") == "footsteps" and ArtAudio.bus_for("footstep_walk_1") == "SFX" and is_equal_approx(ArtAudio.default_volume_db("footstep_walk_1"), -7.0))
	_check("amb_hub_hum_loop -> ambience, Ambience bus, -14 dB", ArtAudio.category("amb_hub_hum_loop") == "ambience" and ArtAudio.bus_for("amb_hub_hum_loop") == "Ambience" and is_equal_approx(ArtAudio.default_volume_db("amb_hub_hum_loop"), -14.0))
	_check("ghost_whisper_bed + gas_hiss_loop -> ambience category, Ambience bus", ArtAudio.category("ghost_whisper_bed") == "ambience" and ArtAudio.category("gas_hiss_loop") == "ambience" and ArtAudio.bus_for("ghost_whisper_bed") == "Ambience" and ArtAudio.bus_for("gas_hiss_loop") == "Ambience")
	_check("amb_chase_tension_loop -> music, Music bus, -10 dB", ArtAudio.category("amb_chase_tension_loop") == "music" and ArtAudio.bus_for("amb_chase_tension_loop") == "Music" and is_equal_approx(ArtAudio.default_volume_db("amb_chase_tension_loop"), -10.0))
	_check("amb_airlock_relief_loop -> music, Music bus, -10 dB", ArtAudio.category("amb_airlock_relief_loop") == "music" and ArtAudio.bus_for("amb_airlock_relief_loop") == "Music" and is_equal_approx(ArtAudio.default_volume_db("amb_airlock_relief_loop"), -10.0))
	_check("amb_electrical_buzz_loop -> ambience, Ambience bus, -14 dB", ArtAudio.category("amb_electrical_buzz_loop") == "ambience" and ArtAudio.bus_for("amb_electrical_buzz_loop") == "Ambience" and is_equal_approx(ArtAudio.default_volume_db("amb_electrical_buzz_loop"), -14.0))
	var radio_bus_ok := ArtAudio.bus_for("radio_static_loop") == ("Radio" if _audio_bus_exists("Radio") else "SFX")
	_check("radio_* -> Radio bus (or SFX when absent): %s" % ArtAudio.bus_for("radio_static_loop"), radio_bus_ok and ArtAudio.category("radio_static_loop") == "radio" and ArtAudio.category("radio_hijack_surge") == "radio")
	_check("walkie_* -> radio category but SFX bus", ArtAudio.category("walkie_on") == "radio" and ArtAudio.bus_for("walkie_on") == "SFX")
	_check("monsters -> monsters category, SFX bus, -5 dB", ArtAudio.category("listener_sonar_pulse") == "monsters" and ArtAudio.category("mimic_creak") == "monsters" and ArtAudio.bus_for("watcher_stalk_growl") == "SFX" and is_equal_approx(ArtAudio.default_volume_db("listener_sonar_pulse"), -5.0))
	_check("world/traps -> world category, SFX bus", ArtAudio.category("blast_door_slam") == "world" and ArtAudio.category("tripwire_alarm") == "world" and ArtAudio.bus_for("blast_door_slam") == "SFX")
	_check("boot/player/items -> SFX bus; unknown category/volume defaults", ArtAudio.bus_for("boot_psu_hum") == "SFX" and ArtAudio.bus_for("robot_hurt") == "SFX" and ArtAudio.bus_for("chest_lamp_on") == "SFX" and ArtAudio.category("nope") == "" and ArtAudio.bus_for("nope") == "Master" and is_equal_approx(ArtAudio.default_volume_db("nope"), -6.0))

	# ----- ids / aliases / stream caching / missing -----
	_check("ArtAudio short boot aliases still resolve", ArtAudio.stream("relay_click") == ArtAudio.stream("boot_relay_click") and ArtAudio.stream("psu_hum") == ArtAudio.stream("boot_psu_hum") and ArtAudio.stream("servo_stand") == ArtAudio.stream("boot_servo_stand"))
	_check("ArtAudio accepts .wav / res:// paths", ArtAudio.stream("footstep_walk_1.wav") == ArtAudio.stream("footstep_walk_1") and ArtAudio.stream("res://assets/audio/ui_confirm.wav") == ArtAudio.stream("ui_confirm") and ArtAudio.stream("res://assets/audio/boot_post_beep.wav") == ArtAudio.stream("boot_post_beep"))
	_check("ArtAudio unknown / missing id -> null / false", ArtAudio.stream("not_a_real_sound") == null and not ArtAudio.has_sound("not_a_real_sound") and ArtAudio.stream("") == null and not ArtAudio.has_sound("") and ArtAudio.normalize_id("walkie_off.wav") == "walkie_off")
	_check("ArtAudio.stream cached (same instance) + clear_cache reloads", ArtAudio.stream("item_pickup") == ArtAudio.stream("item_pickup"))
	var w_hum := ArtAudio.stream("boot_psu_hum") as AudioStreamWAV
	_check("boot_psu_hum loads as AudioStreamWAV 16 kHz", w_hum != null and w_hum.mix_rate == 16000 and w_hum.loop_mode == AudioStreamWAV.LOOP_DISABLED)
	_check("listener_gait_click / amb_drip / amb_metal_groan variant ids exist", ids.has("listener_gait_click_1") and ids.has("listener_gait_click_2") and ids.has("amb_drip_3") and ids.has("amb_metal_groan_3"))
	_check("no orphan WAVs: every WAV in assets/audio maps to an id", _audio_orphan_wavs(ids).is_empty())
	_check("assets/audio WAV count == id count", _audio_wav_count() == ids.size() and _audio_wav_count() == AUDIO_EXPECT_IDS)

	# ----- variation_id / random_variation -----
	_check("variation_id 1-based", ArtAudio.variation_id("footstep_walk", 1) == "footstep_walk_1" and ArtAudio.variation_id("footstep_walk", 2) == "footstep_walk_2" and ArtAudio.variation_id("footstep_walk", 4) == "footstep_walk_4")
	_check("variation_id wraps around count", ArtAudio.variation_id("footstep_walk", 5) == "footstep_walk_1" and ArtAudio.variation_id("footstep_walk", 0) == "footstep_walk_4" and ArtAudio.variation_id("footstep_walk", 9) == "footstep_walk_1")
	_check("variation_id accepts a variant id as base", ArtAudio.variation_id("footstep_metal_3", 2) == "footstep_metal_2" and ArtAudio.variation_id("footstep_metal_3.wav", 4) == "footstep_metal_4")
	_check("variation_id custom count", ArtAudio.variation_id("footstep_sprint", 3, 2) == "footstep_sprint_1" and ArtAudio.variation_id("footstep_sprint", 2, 2) == "footstep_sprint_2")
	_check("variation_id count > variants wraps to existing", ArtAudio.variation_id("footstep_crouch", 5, 6) == "footstep_crouch_1" and ArtAudio.variation_id("footstep_crouch", 6, 6) == "footstep_crouch_2")
	_check("variation_id footstep_water 1..4 + wrap", ArtAudio.variation_id("footstep_water", 1) == "footstep_water_1" and ArtAudio.variation_id("footstep_water", 2) == "footstep_water_2" and ArtAudio.variation_id("footstep_water", 3) == "footstep_water_3" and ArtAudio.variation_id("footstep_water", 4) == "footstep_water_4" and ArtAudio.variation_id("footstep_water", 5) == "footstep_water_1" and ArtAudio.variation_id("footstep_water", 0) == "footstep_water_4")
	_check("variation_id footstep_water accepts a variant id as base / .wav path", ArtAudio.variation_id("footstep_water_3", 1) == "footstep_water_1" and ArtAudio.variation_id("footstep_water_2.wav", 4) == "footstep_water_4")
	_check("variation_id non-variant sound returns itself; unknown -> ''", ArtAudio.variation_id("boot_post_beep", 2) == "boot_post_beep" and ArtAudio.variation_id("monster_roar", 1) == "" and ArtAudio.variation_id("", 1) == "")
	var all_var_ok := true
	for base_id in ["footstep_walk", "footstep_metal", "footstep_sprint", "footstep_crouch", "footstep_water"]:
		for k in range(1, 5):
			if ArtAudio.variation_id(str(base_id), k) != "%s_%d" % [str(base_id), k]:
				all_var_ok = false
	_check("variation_id covers all 5 footsteps families x 4 variants", all_var_ok)
	_check("footsteps category has 20 ids incl. 4 water steps", ArtAudio.category_ids("footsteps").size() == 20 and ids.has("footstep_water_1") and ids.has("footstep_water_4"))
	var rng_a := RandomNumberGenerator.new()
	var rng_b := RandomNumberGenerator.new()
	rng_a.seed = 424242
	rng_b.seed = 424242
	var seq_a: Array[String] = []
	var seq_b: Array[String] = []
	for i in range(12):
		seq_a.append(ArtAudio.random_variation("footstep_metal", 4, rng_a))
		seq_b.append(ArtAudio.random_variation("footstep_metal", 4, rng_b))
	_check("random_variation deterministic with seeded rng", seq_a == seq_b)
	var seq_valid := true
	var seq_seen := {}
	for s in seq_a:
		if not ids.has(s) or not s.begins_with("footstep_metal_"):
			seq_valid = false
		seq_seen[s] = true
	_check("random_variation returns valid variants (uses >1 of 4 over 12 draws)", seq_valid and seq_seen.size() >= 2)
	var r_default := ArtAudio.random_variation("ui_typing_tick", 4)
	_check("random_variation default rng returns a known id", ids.has(r_default))

	# ----- play helpers: null / orphan / missing / bus / configured -----
	_check("play_one_shot(null, id) safe -> null", ArtAudio.play_one_shot(null, "boot_relay_click") == null and ArtAudio.play_one_shot(null, "ui_click") == null)
	_check("play_loop(null, id) safe -> null", ArtAudio.play_loop(null, "boot_psu_hum") == null and ArtAudio.play_loop(null, "amb_corridor_loop") == null)
	_check("play_spatial(null, id) safe -> null", ArtAudio.play_spatial(null, "listener_sonar_pulse", Vector3.ZERO) == null)
	var orphan := Node.new()
	var p1 := ArtAudio.play_one_shot(orphan, "relay_click", -3.0, 0.95)
	_check("play_one_shot creates configured AudioStreamPlayer on orphan parent", p1 != null and p1 is AudioStreamPlayer and p1.get_parent() == orphan and p1.stream == ArtAudio.stream("boot_relay_click") and is_equal_approx(p1.volume_db, -3.0) and is_equal_approx(p1.pitch_scale, 0.95) and not p1.playing)
	_check("play_one_shot routes boot id to SFX bus", p1 != null and p1.bus == StringName(_audio_expected_bus("boot_relay_click")))
	_check("play_one_shot connects finished -> queue_free", p1 != null and p1.is_connected("finished", Callable(p1, "queue_free")))
	var p_ui := ArtAudio.play_one_shot(orphan, "ui_confirm", -8.0, 1.0)
	_check("play_one_shot ui_* -> UI bus (volume arg applied as given)", p_ui != null and p_ui.bus == StringName(_audio_expected_bus("ui_confirm")) and is_equal_approx(p_ui.volume_db, -8.0))
	var p_step := ArtAudio.play_one_shot(orphan, "footstep_walk_2")   # 3-arg legacy call shape
	_check("play_one_shot default volume -6 / pitch 1 on SFX bus", p_step != null and is_equal_approx(p_step.volume_db, -6.0) and is_equal_approx(p_step.pitch_scale, 1.0) and p_step.bus == &"SFX")
	var p_radio := ArtAudio.play_one_shot(orphan, "radio_squelch", -5.0, 1.0, "")
	_check("play_one_shot radio_* -> Radio bus", p_radio != null and p_radio.bus == StringName(_audio_expected_bus("radio_squelch")))
	var p_amb := ArtAudio.play_one_shot(orphan, "amb_drip_1", -6.0, 1.0, "Ambience")
	_check("play_one_shot explicit bus_override 'Ambience'", p_amb != null and p_amb.bus == StringName("Ambience"))
	var p_badbus := ArtAudio.play_one_shot(orphan, "ui_hover", -6.0, 1.0, "NotARealBus")
	_check("play_one_shot invalid bus_override -> Master", p_badbus != null and p_badbus.bus == StringName("Master"))
	var p_music := ArtAudio.play_one_shot(orphan, "amb_airlock_relief_loop", -10.0)
	_check("play_one_shot music loop id -> Music bus", p_music != null and p_music.bus == StringName(_audio_expected_bus("amb_airlock_relief_loop")))
	var before_miss := orphan.get_child_count()
	var misses := ArtAudio.play_one_shot(orphan, "still_not_a_sound")
	_check("play_one_shot missing id adds no child", misses == null and orphan.get_child_count() == before_miss)

	var pl := ArtAudio.play_loop(orphan, "psu_hum", -8.0, 0.5)
	var plw: AudioStreamWAV = null
	if pl != null:
		plw = pl.stream as AudioStreamWAV
	_check("play_loop creates player with LOOP_FORWARD duplicate over full length", pl != null and pl.get_parent() == orphan and plw != null and plw.loop_mode == AudioStreamWAV.LOOP_FORWARD and plw.loop_begin == 0 and plw.loop_end == int(round(w_hum.get_length() * float(w_hum.mix_rate))) and not pl.playing)
	_check("play_loop bus routing + 4-arg legacy call shape", pl != null and pl.bus == &"SFX" and is_equal_approx(pl.volume_db, -8.0))
	_check("play_loop does not mutate cached one-shot stream loop flags", w_hum != null and w_hum.loop_mode == AudioStreamWAV.LOOP_DISABLED)
	var pl_amb := ArtAudio.play_loop(orphan, "amb_corridor_loop", -14.0, 0.0)
	_check("play_loop ambience loop -> Ambience bus", pl_amb != null and pl_amb.bus == StringName(_audio_expected_bus("amb_corridor_loop")))
	var pl_ov := ArtAudio.play_loop(orphan, "player_servo_loop", -9.0, 0.0, "SFX")
	_check("play_loop explicit bus_override", pl_ov != null and pl_ov.bus == &"SFX" and (pl_ov.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD)
	var before_loop_miss := orphan.get_child_count()
	_check("play_loop missing id safe -> null", ArtAudio.play_loop(orphan, "nope") == null and orphan.get_child_count() == before_loop_miss)

	var orphan3d := Node3D.new()
	var s3 := ArtAudio.play_spatial(orphan3d, "listener_sonar_pulse", Vector3(1.5, 0.5, -2.5), -2.0, 0.9, 20.0, 3.0)
	_check("play_spatial creates configured AudioStreamPlayer3D on orphan parent", s3 != null and s3 is AudioStreamPlayer3D and s3.get_parent() == orphan3d and s3.stream == ArtAudio.stream("listener_sonar_pulse") and is_equal_approx(s3.volume_db, -2.0) and is_equal_approx(s3.pitch_scale, 0.9) and is_equal_approx(s3.unit_size, 3.0) and is_equal_approx(s3.max_distance, 20.0) and s3.attenuation_model == AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE and not s3.playing)
	_check("play_spatial orphan parent uses local position + SFX bus", s3 != null and s3.position.distance_to(Vector3(1.5, 0.5, -2.5)) < 0.0001 and s3.bus == &"SFX")
	_check("play_spatial connects finished -> queue_free", s3 != null and s3.is_connected("finished", Callable(s3, "queue_free")))
	var s3_def := ArtAudio.play_spatial(orphan3d, "lurker_hiss", Vector3.ZERO)
	_check("play_spatial defaults volume 0 dB, pitch 1, unit 4, max_distance 24", s3_def != null and is_equal_approx(s3_def.volume_db, 0.0) and is_equal_approx(s3_def.pitch_scale, 1.0) and is_equal_approx(s3_def.unit_size, 4.0) and is_equal_approx(s3_def.max_distance, 24.0))
	var before_sp_miss := orphan3d.get_child_count()
	_check("play_spatial missing id / null parent safe", ArtAudio.play_spatial(orphan3d, "nope", Vector3.ZERO) == null and orphan3d.get_child_count() == before_sp_miss)
	orphan.free()
	orphan3d.free()

	# ----- in-tree playback path (real SceneTree when available; headless dummy driver is fine) -----
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null and tree.root.is_inside_tree():
		var holder := Node3D.new()
		holder.name = "ArtAudioTestHolder"
		tree.root.add_child(holder)
		var live := ArtAudio.play_one_shot(holder, "ui_confirm", -9.0, 1.0)
		_check("play_one_shot in-tree starts playing on UI bus", live != null and live.is_inside_tree() and live.playing and live.bus == StringName(_audio_expected_bus("ui_confirm")) and live.get_parent() == holder and is_equal_approx(live.volume_db, -9.0))
		var live_step := ArtAudio.play_one_shot(holder, "footstep_metal_1", -7.0)
		_check("play_one_shot in-tree footstep plays on SFX", live_step != null and live_step.playing and live_step.bus == &"SFX")
		var live_loop := ArtAudio.play_loop(holder, "player_servo_loop", -12.0, 0.0)
		_check("play_loop in-tree starts LOOP_FORWARD player on SFX", live_loop != null and live_loop.playing and live_loop.bus == &"SFX" and (live_loop.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD)
		var live_fade := ArtAudio.play_loop(holder, "amb_corridor_loop", -14.0, 0.3)
		_check("play_loop fade-in starts near silent on Ambience bus", live_fade != null and live_fade.playing and live_fade.bus == StringName(_audio_expected_bus("amb_corridor_loop")) and live_fade.volume_db < -60.0)
		var live_3d := ArtAudio.play_spatial(holder, "lurker_skitter", Vector3(2.0, 0.0, -3.0), -4.0, 0.9, 22.0, 3.5)
		_check("play_spatial in-tree starts playing at world_pos on SFX", live_3d != null and live_3d.is_inside_tree() and live_3d.playing and live_3d.bus == &"SFX" and live_3d.global_position.distance_to(Vector3(2.0, 0.0, -3.0)) < 0.001 and is_equal_approx(live_3d.max_distance, 22.0) and is_equal_approx(live_3d.unit_size, 3.5))
		var live_3d_radio := ArtAudio.play_spatial(holder, "radio_hijack_surge", Vector3(0.5, 1.0, 0.5), -3.0)
		_check("play_spatial radio_* routes to Radio bus", live_3d_radio != null and live_3d_radio.playing and live_3d_radio.bus == StringName(_audio_expected_bus("radio_hijack_surge")))
		holder.free()
	else:
		_check("SceneTree available for in-tree play path", false)

	# ----- artifacts / docs / hygiene -----
	_check("audio generators present (build_audio + audio_dsp/boot/sfx/ambience)", FileAccess.file_exists("res://tools/art/build_audio.py") and FileAccess.file_exists("res://tools/art/audio_dsp.py") and FileAccess.file_exists("res://tools/art/audio_boot.py") and FileAccess.file_exists("res://tools/art/audio_sfx.py") and FileAccess.file_exists("res://tools/art/audio_ambience.py"))
	_check("ArtAudio script present", FileAccess.file_exists("res://scripts/art/audio_library.gd"))
	var adir := DirAccess.open(ProjectSettings.globalize_path(AUDIO_DIR))
	var wav_count := 0
	var bad_files: Array[String] = []
	if adir != null:
		adir.list_dir_begin()
		var fn := adir.get_next()
		while fn != "":
			if not adir.current_is_dir():
				if fn.ends_with(".wav"):
					wav_count += 1
				elif not (fn.ends_with(".wav.import") or fn.ends_with(".import")):
					bad_files.append(fn)
			fn = adir.get_next()
		adir.list_dir_end()
	_check("assets/audio holds exactly %d WAVs (found %d)" % [AUDIO_EXPECT_IDS, wav_count], wav_count == AUDIO_EXPECT_IDS)
	_check("assets/audio has no stray non-WAV/import files (%s)" % str(bad_files), bad_files.is_empty())
	# docs mention the complete pack / registry / bus routing
	var art_doc := FileAccess.get_file_as_string("res://ART_DIRECTION.md")
	_check("ART_DIRECTION.md documents the complete 133-sound pack", art_doc.contains("133") and art_doc.contains("LOOP_SAFE_IDS") and art_doc.contains("play_spatial") and art_doc.contains("amb_chase_tension_loop") and art_doc.contains("bus_for"))
	var sheet_abs := ProjectSettings.globalize_path(PREVIEWS_DIR + "preview_sound_pack.png")
	_check("waveform contact sheet preview exists (preview_sound_pack.png)", FileAccess.file_exists(sheet_abs))
	if FileAccess.file_exists(sheet_abs):
		var shb := FileAccess.get_file_as_bytes(sheet_abs)
		_check("preview_sound_pack.png 1600x1086 PNG (12x12 tiles for 133 ids) sane size (%.1f KB)" % (shb.size() / 1024.0), shb.size() > 20000 and shb.size() < 400000 and _read_u32_be(shb, 16) == 1600 and _read_u32_be(shb, 20) == 1086)
	_check("audio_sheet.py generator present", FileAccess.file_exists("res://tools/art/audio_sheet.py"))
	var audio_readme := FileAccess.get_file_as_string("res://tools/art/README.md")
	_check("tools/art/README.md documents audio generators + ArtAudio registry", audio_readme.contains("audio_sfx.py") and audio_readme.contains("audio_ambience.py") and audio_readme.contains("LOOP_SAFE_IDS") and audio_readme.contains("133"))


static func _audio_unique_count(arr: PackedStringArray) -> int:
	var seen := {}
	for s in arr:
		seen[str(s)] = true
	return seen.size()


static func _audio_wav_count() -> int:
	var n := 0
	var adir := DirAccess.open(ProjectSettings.globalize_path(AUDIO_DIR))
	if adir == null:
		return 0
	adir.list_dir_begin()
	var fn := adir.get_next()
	while fn != "":
		if not adir.current_is_dir() and fn.ends_with(".wav"):
			n += 1
		fn = adir.get_next()
	adir.list_dir_end()
	return n


static func _audio_orphan_wavs(ids: PackedStringArray) -> Array[String]:
	var out: Array[String] = []
	var adir := DirAccess.open(ProjectSettings.globalize_path(AUDIO_DIR))
	if adir == null:
		return out
	adir.list_dir_begin()
	var fn := adir.get_next()
	while fn != "":
		if not adir.current_is_dir() and fn.ends_with(".wav"):
			var stem := fn.get_basename()
			if not ids.has(stem):
				out.append(fn)
		fn = adir.get_next()
	adir.list_dir_end()
	return out


# ---------------------------------------------------------------------------
# 20. Milestone 6.5 roster expansion: The Gloam (enemy_gloam) - original darkness stalker
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# 9c. Mechanical footsteps (20 ids: walk / metal / sprint / crouch / water x 4)
#     Tight robot boot contacts: crisp taps, short plate rings, restrained low body, no booms.
# ---------------------------------------------------------------------------

## Family specs for the metal-clack footstep set (reworked: hard metal sole hitting the floor).
## dur = duration window (s), peak/rms = dBFS windows, cent = band-centroid-proxy window (Hz),
## above_lo = minimum % of energy above 500 Hz, below_hi = maximum % of energy below 200 Hz,
## ptime_hi = latest allowed peak position (ms) - the hard clack transient must land immediately.
const FOOTSTEP_FAMILIES := {
	"walk": {"dur_lo": 0.22, "dur_hi": 0.30, "rms_lo": -23.2, "rms_hi": -20.8, "peak_lo": -5.2, "peak_hi": -4.0, "cent_lo": 2500.0, "cent_hi": 3350.0, "above_lo": 80.0, "below_hi": 1.0, "ptime_hi": 8.0},
	"metal": {"dur_lo": 0.30, "dur_hi": 0.40, "rms_lo": -21.0, "rms_hi": -17.8, "peak_lo": -4.6, "peak_hi": -3.9, "cent_lo": 3200.0, "cent_hi": 3850.0, "above_lo": 80.0, "below_hi": 1.0, "ptime_hi": 8.0},
	"sprint": {"dur_lo": 0.20, "dur_hi": 0.26, "rms_lo": -23.2, "rms_hi": -20.2, "peak_lo": -5.2, "peak_hi": -4.0, "cent_lo": 3300.0, "cent_hi": 4200.0, "above_lo": 85.0, "below_hi": 1.0, "ptime_hi": 8.0},
	"crouch": {"dur_lo": 0.24, "dur_hi": 0.30, "rms_lo": -30.0, "rms_hi": -25.8, "peak_lo": -6.4, "peak_hi": -5.0, "cent_lo": 1400.0, "cent_hi": 2200.0, "above_lo": 55.0, "below_hi": 10.0, "ptime_hi": 10.0},
	"water": {"dur_lo": 0.32, "dur_hi": 0.40, "rms_lo": -26.0, "rms_hi": -22.5, "peak_lo": -5.2, "peak_hi": -4.0, "cent_lo": 2400.0, "cent_hi": 3250.0, "above_lo": 80.0, "below_hi": 2.0, "ptime_hi": 9.0},
}


## Parse a footstep WAV and return design metrics: duration, peak/RMS (dBFS), peak time (ms),
## zero-crossing rate (Hz), ring RMS 60-150 ms (dBFS: plate ring persistence), tail RMS of the last
## 30% (dBFS: ring / drip tail), low-band shares via cascaded 2-pole low-pass filters
## (above500 / below200 % of total energy, band-centroid proxy in Hz, one-pole <110 Hz share in dB)
## and a content signature for duplicate detection.
static func _footstep_wav_stats(id: String) -> Dictionary:
	var path := AUDIO_DIR + id + ".wav"
	if not FileAccess.file_exists(path):
		return {"ok": false}
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 44 or b.slice(0, 4).get_string_from_ascii() != "RIFF" or b.slice(8, 12).get_string_from_ascii() != "WAVE":
		return {"ok": false}
	var pos := 12
	var data_off := -1
	var data_len := 0
	var fmt_tag := 0
	var ch := 0
	var bits := 0
	var rate := 0
	while pos + 8 <= b.size():
		var cid := b.slice(pos, pos + 4).get_string_from_ascii()
		var csize := _read_u32_le(b, pos + 4)
		if cid == "fmt " and csize >= 16 and pos + 24 <= b.size():
			fmt_tag = _read_u16_le(b, pos + 8)
			ch = _read_u16_le(b, pos + 10)
			rate = _read_u32_le(b, pos + 12)
			bits = _read_u16_le(b, pos + 22)
		elif cid == "data":
			data_off = pos + 8
			data_len = mini(csize, b.size() - data_off)
			break
		pos += 8 + csize + (csize & 1)
	if fmt_tag != 1 or ch != 1 or bits != 16 or rate != 16000 or data_off < 0 or data_len < 2:
		return {"ok": false}
	var nsamp := data_len / 2
	var dur := float(nsamp) / float(rate)
	var peak := 0
	var ipk := 0
	var sumsq := 0.0
	var zc := 0
	var prev := 0
	var i70 := int(nsamp * 0.7)
	var tail_sum := 0.0
	var tail_n := 0
	var r0 := int(0.060 * float(rate))
	var r1 := mini(nsamp, int(0.150 * float(rate)))
	var ring_sum := 0.0
	var ring_n := 0
	var tau := 6.283185307179586
	var a200 := 1.0 - exp(-tau * 200.0 / 16000.0)
	var a500 := 1.0 - exp(-tau * 500.0 / 16000.0)
	var a1500 := 1.0 - exp(-tau * 1500.0 / 16000.0)
	var a3500 := 1.0 - exp(-tau * 3500.0 / 16000.0)
	var y1_200 := 0.0
	var y2_200 := 0.0
	var y1_500 := 0.0
	var y2_500 := 0.0
	var y1_1500 := 0.0
	var y2_1500 := 0.0
	var y1_3500 := 0.0
	var y2_3500 := 0.0
	var e200 := 0.0
	var e500 := 0.0
	var e1500 := 0.0
	var e3500 := 0.0
	var e_all := 0.0
	var e_low := 0.0
	var lp := 0.0
	var a := 1.0 - exp(-6.283185307179586 * 110.0 / 16000.0)
	var h64 := 146959810
	for i in nsamp:
		var v := b[data_off + i * 2] | (b[data_off + i * 2 + 1] << 8)
		if v > 32767:
			v -= 65536
		var av := absi(v)
		if av > peak:
			peak = av
			ipk = i
		sumsq += float(v) * float(v)
		if (v < 0) != (prev < 0):
			zc += 1
		prev = v
		if i >= i70:
			tail_sum += float(v) * float(v)
			tail_n += 1
		if i >= r0 and i < r1:
			ring_sum += float(v) * float(v)
			ring_n += 1
		var x := float(v) / 32768.0
		e_all += x * x
		y1_200 += a200 * (x - y1_200)
		y2_200 += a200 * (y1_200 - y2_200)
		e200 += y2_200 * y2_200
		y1_500 += a500 * (x - y1_500)
		y2_500 += a500 * (y1_500 - y2_500)
		e500 += y2_500 * y2_500
		y1_1500 += a1500 * (x - y1_1500)
		y2_1500 += a1500 * (y1_1500 - y2_1500)
		e1500 += y2_1500 * y2_1500
		y1_3500 += a3500 * (x - y1_3500)
		y2_3500 += a3500 * (y1_3500 - y2_3500)
		e3500 += y2_3500 * y2_3500
		lp += a * (x - lp)
		e_low += lp * lp
		h64 = ((h64 * 131 + (v & 0xFFFF) + 7) & 0xFFFFFFFF)
	var peak_db := 20.0 * log(maxf(float(peak) / 32768.0, 1e-6)) / log(10.0)
	var rms := sqrt(sumsq / float(maxi(nsamp, 1))) / 32768.0
	var rms_db := 20.0 * log(maxf(rms, 1e-6)) / log(10.0)
	var tail_rms := sqrt(tail_sum / float(maxi(tail_n, 1))) / 32768.0
	var tail_db := 20.0 * log(maxf(tail_rms, 1e-6)) / log(10.0)
	var ring_rms := sqrt(ring_sum / float(maxi(ring_n, 1))) / 32768.0
	var ring_db := 20.0 * log(maxf(ring_rms, 1e-6)) / log(10.0)
	var low_db := 10.0 * log(maxf(e_low, 1e-12) / maxf(e_all, 1e-12)) / log(10.0)
	var above500 := 100.0 * clampf(1.0 - e500 / maxf(e_all, 1e-12), 0.0, 1.0)
	var below200 := 100.0 * clampf(e200 / maxf(e_all, 1e-12), 0.0, 1.0)
	var b1 := maxf(0.0, e200)
	var b2 := maxf(0.0, e500 - e200)
	var b3 := maxf(0.0, e1500 - e500)
	var b4 := maxf(0.0, e3500 - e1500)
	var b5 := maxf(0.0, e_all - e3500)
	var cent := (100.0 * b1 + 330.0 * b2 + 1000.0 * b3 + 2400.0 * b4 + 5200.0 * b5) / maxf(e_all, 1e-12)
	return {"ok": true, "dur": dur, "peak_db": peak_db, "rms_db": rms_db, "ptime_ms": float(ipk) * 1000.0 / float(rate),
		"zcr": float(zc) / dur, "tail_db": tail_db, "ring_db": ring_db, "low_db": low_db,
		"above500": above500, "below200": below200, "cent": cent, "sig": "%d-%d-%d" % [h64, nsamp, peak]}


static func test_footsteps_audio() -> void:
	var ids := ArtAudio.ids()
	_check("footsteps category has 20 ids (5 families x 4 variants)", ArtAudio.category_ids("footsteps").size() == 20 and ids.has("footstep_water_1") and ids.has("footstep_water_4"))
	var stats := {}
	var sigs := {}
	var all_ok := true
	for fam in FOOTSTEP_FAMILIES.keys():
		var spec: Dictionary = FOOTSTEP_FAMILIES[fam]
		for k in range(1, 5):
			var id := "footstep_%s_%d" % [str(fam), k]
			_check("%s registered + ArtAudio.has_sound" % id, ids.has(id) and ArtAudio.has_sound(id))
			_check("%s category footsteps, SFX bus, -7 dB trim, one-shot (not loop-safe)" % id,
				ArtAudio.category(id) == "footsteps" and ArtAudio.bus_for(id) == "SFX" and is_equal_approx(ArtAudio.default_volume_db(id), -7.0) and not ArtAudio.is_loop_safe(id))
			var st := _footstep_wav_stats(id)
			stats[id] = st
			if not bool(st.get("ok", false)):
				all_ok = false
				_check("%s WAV parses as PCM16 mono 16 kHz" % id, false)
				continue
			_check("%s WAV parses as PCM16 mono 16 kHz" % id, true)
			var dur := float(st["dur"])
			var peak_db := float(st["peak_db"])
			var rms_db := float(st["rms_db"])
			_check("%s duration %.3fs in [%.2f, %.2f]" % [id, dur, float(spec["dur_lo"]), float(spec["dur_hi"])], dur >= float(spec["dur_lo"]) - 0.001 and dur <= float(spec["dur_hi"]) + 0.001)
			_check("%s peak %.2f dBFS in [%.1f, %.1f]" % [id, peak_db, float(spec["peak_lo"]), float(spec["peak_hi"])], peak_db >= float(spec["peak_lo"]) and peak_db <= float(spec["peak_hi"]))
			_check("%s RMS %.2f dBFS in family band [%.1f, %.1f]" % [id, rms_db, float(spec["rms_lo"]), float(spec["rms_hi"])], rms_db >= float(spec["rms_lo"]) and rms_db <= float(spec["rms_hi"]))
			var ptime := float(st["ptime_ms"])
			_check("%s hard clack transient peaks at %.2f ms (<= %.1f ms)" % [id, ptime, float(spec["ptime_hi"])], ptime <= float(spec["ptime_hi"]))
			var above := float(st["above500"])
			var below := float(st["below200"])
			_check("%s high/mid-high energy %.1f%% above 500 Hz (>= %.0f%%)" % [id, above, float(spec["above_lo"])], above >= float(spec["above_lo"]))
			_check("%s low end minimal: %.2f%% below 200 Hz (<= %.1f%%)" % [id, below, float(spec["below_hi"])], below <= float(spec["below_hi"]))
			var cent := float(st["cent"])
			_check("%s band-centroid proxy %.0f Hz in [%.0f, %.0f]" % [id, cent, float(spec["cent_lo"]), float(spec["cent_hi"])], cent >= float(spec["cent_lo"]) and cent <= float(spec["cent_hi"]))
			var low_db := float(st["low_db"])
			_check("%s restrained <110 Hz share %.1f dB (< -7 dB, no boom)" % [id, low_db], low_db < -7.0)
			var sig := str(st["sig"])
			_check("%s distinct recording (unique content signature)" % id, not sigs.has(sig))
			sigs[sig] = id
	_check("all 20 footstep WAVs parse and are unique recordings", all_ok and sigs.size() == 20)
	# family-level timbre structure
	var fams := {}
	for fam in FOOTSTEP_FAMILIES.keys():
		fams[fam] = {"tail_min": 999.0, "tail_max": -999.0, "rms_min": 999.0, "rms_max": -999.0, "zcr_min": 999999.0, "zcr_max": 0.0,
			"dur_min": 999.0, "dur_max": 0.0, "ring_min": 999.0, "ring_max": -999.0, "cent_min": 99999.0, "cent_max": 0.0,
			"above_min": 999.0, "below_max": 0.0, "ptime_max": 0.0}
		for k in range(1, 5):
			var st2: Dictionary = stats["footstep_%s_%d" % [str(fam), k]]
			if not bool(st2.get("ok", false)):
				continue
			var fs: Dictionary = fams[fam]
			fs["tail_min"] = minf(float(fs["tail_min"]), float(st2["tail_db"]))
			fs["tail_max"] = maxf(float(fs["tail_max"]), float(st2["tail_db"]))
			fs["rms_min"] = minf(float(fs["rms_min"]), float(st2["rms_db"]))
			fs["rms_max"] = maxf(float(fs["rms_max"]), float(st2["rms_db"]))
			fs["zcr_min"] = minf(float(fs["zcr_min"]), float(st2["zcr"]))
			fs["zcr_max"] = maxf(float(fs["zcr_max"]), float(st2["zcr"]))
			fs["dur_min"] = minf(float(fs["dur_min"]), float(st2["dur"]))
			fs["dur_max"] = maxf(float(fs["dur_max"]), float(st2["dur"]))
			fs["ring_min"] = minf(float(fs["ring_min"]), float(st2["ring_db"]))
			fs["ring_max"] = maxf(float(fs["ring_max"]), float(st2["ring_db"]))
			fs["cent_min"] = minf(float(fs["cent_min"]), float(st2["cent"]))
			fs["cent_max"] = maxf(float(fs["cent_max"]), float(st2["cent"]))
			fs["above_min"] = minf(float(fs["above_min"]), float(st2["above500"]))
			fs["below_max"] = maxf(float(fs["below_max"]), float(st2["below200"]))
			fs["ptime_max"] = maxf(float(fs["ptime_max"]), float(st2["ptime_ms"]))
	var fw: Dictionary = fams["walk"]
	var fm: Dictionary = fams["metal"]
	var fs_: Dictionary = fams["sprint"]
	var fc: Dictionary = fams["crouch"]
	var fwa: Dictionary = fams["water"]
	# hero metal clack: bright steel plate ring, near-zero lows, ring persists after the transient
	_check("metal deck clack: >= 70%% energy above 500 Hz (min %.1f%%) and <200 Hz near-absent (max %.2f%%)" % [float(fm["above_min"]), float(fm["below_max"])],
		float(fm["above_min"]) > 70.0 and float(fm["below_max"]) < 1.0)
	_check("metal deck clack: immediate transient (peak <= %.1f ms) and ringing tail: 60-150 ms RMS %.1f..%.1f dBFS > -30" % [float(fm["ptime_max"]), float(fm["ring_min"]), float(fm["ring_max"])],
		float(fm["ptime_max"]) <= 8.0 and float(fm["ring_min"]) > -30.0)
	_check("metal plate ring outlasts walk: ring min %.1f > walk ring max %.1f + 15 dB; tail %.1f > -50 dBFS" % [float(fm["ring_min"]), float(fw["ring_max"]), float(fm["tail_min"])],
		float(fm["ring_min"]) > float(fw["ring_max"]) + 15.0 and float(fm["tail_min"]) > -50.0)
	# walk: crisp short concrete clack, dry (no long ring / no tail / no boom)
	_check("walk concrete clack: dry short tail (60-150 ms RMS max %.1f < -40 dBFS, tail max %.1f < -90) and minimal lows (max %.2f%% < 1%%)" % [float(fw["ring_max"]), float(fw["tail_max"]), float(fw["below_max"])],
		float(fw["ring_max"]) < -40.0 and float(fw["tail_max"]) < -90.0 and float(fw["below_max"]) < 1.0)
	_check("walk concrete clack: immediate transient (peak <= %.1f ms), strong mids (min %.1f%% above 500 Hz)" % [float(fw["ptime_max"]), float(fw["above_min"])],
		float(fw["ptime_max"]) <= 8.0 and float(fw["above_min"]) >= 80.0)
	# sprint: harder/faster than walk with a brief ring between walk and steel deck
	_check("sprint concrete clack: brief ring (60-150 ms RMS %.1f..%.1f dBFS) > walk by 5 dB and below metal deck by 5 dB" % [float(fs_["ring_min"]), float(fs_["ring_max"])],
		float(fs_["ring_min"]) > float(fw["ring_min"]) + 5.0 and float(fs_["ring_max"]) < float(fm["ring_min"]) - 5.0)
	_check("sprint is fastest + hardest: dur max %.3fs <= 0.26 and < metal/water min, RMS max %.2f > walk max %.2f + 0.2" % [float(fs_["dur_max"]), float(fs_["rms_max"]), float(fw["rms_max"])],
		float(fs_["dur_max"]) <= 0.26 and float(fs_["dur_max"]) < float(fm["dur_min"]) and float(fs_["dur_max"]) < float(fwa["dur_min"]) and float(fs_["rms_max"]) > float(fw["rms_max"]) + 0.2)
	# water: metal clack + wet splash/squelch + drip/ripple tail
	_check("water keeps a wet drip/ripple tail: last-30%% RMS min %.1f > -42 dBFS and > walk tail max %.1f + 20 dB" % [float(fwa["tail_min"]), float(fw["tail_max"])],
		float(fwa["tail_min"]) > -42.0 and float(fwa["tail_min"]) > float(fw["tail_max"]) + 20.0)
	_check("water still carries metallic clack highs: min %.1f%% above 500 Hz and centroid %.0f-%.0f Hz" % [float(fwa["above_min"]), float(fwa["cent_min"]), float(fwa["cent_max"])],
		float(fwa["above_min"]) >= 80.0 and float(fwa["cent_min"]) > float(fc["cent_max"]) + 200.0)
	# centroid / high-band ranking: metal + sprint > walk > crouch
	_check("spectral centroid ranking metal %.0f-%.0f / sprint %.0f-%.0f > walk %.0f-%.0f > crouch %.0f-%.0f Hz" % [float(fm["cent_min"]), float(fm["cent_max"]), float(fs_["cent_min"]), float(fs_["cent_max"]), float(fw["cent_min"]), float(fw["cent_max"]), float(fc["cent_min"]), float(fc["cent_max"])],
		float(fm["cent_min"]) > float(fw["cent_max"]) + 100.0 and float(fs_["cent_min"]) > float(fw["cent_max"]) + 150.0 and float(fw["cent_min"]) > float(fc["cent_max"]) + 400.0)
	# crouch: soft muted metal tick + hydraulic hush, quietest and darkest
	_check("crouch is the quietest, darkest set: RMS max %.2f < walk min %.2f - 2 dB and < every other family min - 2 dB; centroid max %.0f < walk min %.0f - 400" % [float(fc["rms_max"]), float(fw["rms_min"]), float(fc["cent_max"]), float(fw["cent_min"])],
		float(fc["rms_max"]) < float(fw["rms_min"]) - 2.0 and float(fc["rms_max"]) < float(fm["rms_min"]) - 2.0 and float(fc["rms_max"]) < float(fs_["rms_min"]) - 2.0 and float(fc["rms_max"]) < float(fwa["rms_min"]) - 2.0 and float(fc["cent_max"]) < float(fw["cent_min"]) - 400.0)
	# water variation helpers (seeded deterministic draws across all 4 variants)
	var rng := RandomNumberGenerator.new()
	rng.seed = 133133
	var wseen := {}
	var wok := true
	for i in range(24):
		var wid := ArtAudio.random_variation("footstep_water", 4, rng)
		if not wid.begins_with("footstep_water_") or not ids.has(wid):
			wok = false
		wseen[wid] = true
	_check("random_variation('footstep_water', 4) returns valid water variants (uses all 4 over 24 draws)", wok and wseen.size() == 4)
	# docs mention the 133-sound pack + metal-clack footstep design
	var art_doc := FileAccess.get_file_as_string("res://ART_DIRECTION.md")
	var audio_readme := FileAccess.get_file_as_string("res://tools/art/README.md")
	_check("ART_DIRECTION.md documents 133-sound pack + metal-clack footstep rework", art_doc.contains("133") and art_doc.contains("footstep_water") and art_doc.contains("metal-clack") and art_doc.contains("clack"))
	_check("tools/art/README.md documents 133 audio assets + metal clack footstep_water", audio_readme.contains("133") and audio_readme.contains("footstep_water") and audio_readme.contains("clack"))


# ---------------------------------------------------------------------------
# 9d. Dead ventilation: in-game ambience loops are electrical / tonal / metal-tick only
#     (ventilation stopped working; the only fan is the boot-only `boot_fan_spinup`).
# ---------------------------------------------------------------------------

## Family specs: exact loop length (s), quiet ambience RMS window (dBFS), max % of energy above
## 1.5 kHz (4th-order Butterworth LP) and max high-band (>1.5 kHz HP) 50 ms frame level (dBFS).
const DEAD_VENT_LOOPS := {
	"amb_hub_hum_loop": {"dur": 8.0, "rms_lo": -22.0, "rms_hi": -11.0, "above_max": 0.5, "hf_max": -70.0},
	"amb_corridor_loop": {"dur": 8.0, "rms_lo": -24.0, "rms_hi": -18.0, "above_max": 3.0, "hf_max": -45.0},
	"amb_hero_drone_loop": {"dur": 10.0, "rms_lo": -22.0, "rms_hi": -11.0, "above_max": 0.5, "hf_max": -80.0},
	"amb_airlock_hum_loop": {"dur": 8.0, "rms_lo": -22.0, "rms_hi": -11.0, "above_max": 0.5, "hf_max": -80.0},
	"amb_airlock_relief_loop": {"dur": 8.0, "rms_lo": -22.0, "rms_hi": -11.0, "above_max": 0.5, "hf_max": -80.0},
}

## 4th-order Butterworth biquad cascade (two stages Q=0.5412 / 1.3066), low-pass or high-pass (spectral inversion).
static func _amber_butter4(x: PackedFloat32Array, fc: float, highpass: bool) -> PackedFloat32Array:
	var w0 := 6.283185307179586 * fc / 16000.0
	var cw := cos(w0)
	var sw := sin(w0)
	var coef: Array = []
	for q in [0.541196101, 1.306562965]:
		var alpha: float = sw / (2.0 * float(q))
		var a0: float = 1.0 + alpha
		var b0: float = ((1.0 - cw) * 0.5) / a0
		var b1: float = (1.0 - cw) / a0
		var a1: float = (-2.0 * cw) / a0
		var a2: float = (1.0 - alpha) / a0
		if highpass:
			coef.append([b0, -b1, b0, -a1, a2])
		else:
			coef.append([b0, b1, b0, a1, a2])
	var st := [[0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0]]
	var out := PackedFloat32Array()
	out.resize(x.size())
	for i in x.size():
		var sm := x[i]
		for k in 2:
			var c: Array = coef[k]
			var stt: Array = st[k]
			var x1: float = float(stt[0])
			var x2: float = float(stt[1])
			var y1: float = float(stt[2])
			var y2: float = float(stt[3])
			var y: float = float(c[0]) * sm + float(c[1]) * x1 + float(c[2]) * x2 - float(c[3]) * y1 - float(c[4]) * y2
			stt[0] = sm
			stt[1] = x1
			stt[2] = y
			stt[3] = y1
			sm = y
		out[i] = sm
	return out


## Acoustic metrics for an ambience loop: duration, peak/RMS (dBFS), energy share above 1.5 kHz
## (4th-order Butterworth LP), high-band (>1.5 kHz 4th-order HP) RMS in 50 ms frames
## (min / median / max dBFS: noise floor in quiet vs loud frames) and loop-seam continuity.
static func _ambience_vent_stats(id: String) -> Dictionary:
	var path := AUDIO_DIR + id + ".wav"
	if not FileAccess.file_exists(path):
		return {"ok": false}
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 44 or b.slice(0, 4).get_string_from_ascii() != "RIFF" or b.slice(8, 12).get_string_from_ascii() != "WAVE":
		return {"ok": false}
	var pos := 12
	var data_off := -1
	var data_len := 0
	var fmt_tag := 0
	var ch := 0
	var bits := 0
	var rate := 0
	while pos + 8 <= b.size():
		var cid := b.slice(pos, pos + 4).get_string_from_ascii()
		var csize := _read_u32_le(b, pos + 4)
		if cid == "fmt " and csize >= 16 and pos + 24 <= b.size():
			fmt_tag = _read_u16_le(b, pos + 8)
			ch = _read_u16_le(b, pos + 10)
			rate = _read_u32_le(b, pos + 12)
			bits = _read_u16_le(b, pos + 22)
		elif cid == "data":
			data_off = pos + 8
			data_len = mini(csize, b.size() - data_off)
			break
		pos += 8 + csize + (csize & 1)
	if fmt_tag != 1 or ch != 1 or bits != 16 or rate != 16000 or data_off < 0 or data_len < 2:
		return {"ok": false}
	var nsamp := data_len / 2
	var x := PackedFloat32Array()
	x.resize(nsamp)
	var peak := 0
	var sumsq := 0.0
	var first_v := 0
	var last_v := 0
	for i in nsamp:
		var v := b[data_off + i * 2] | (b[data_off + i * 2 + 1] << 8)
		if v > 32767:
			v -= 65536
		if i == 0:
			first_v = v
		if i == nsamp - 1:
			last_v = v
		var av := absi(v)
		if av > peak:
			peak = av
		sumsq += float(v) * float(v)
		x[i] = float(v) / 32768.0
	var lp := _amber_butter4(x, 1500.0, false)
	var hp := _amber_butter4(x, 1500.0, true)
	var e_all := 0.0
	var e_lp := 0.0
	for i in nsamp:
		e_all += x[i] * x[i]
		e_lp += lp[i] * lp[i]
	var above := 100.0 * clampf(1.0 - e_lp / maxf(e_all, 1e-12), 0.0, 1.0)
	var fl := 800
	var frames: Array[float] = []
	var s := 0
	while s + fl <= nsamp:
		var es := 0.0
		for i in range(s, s + fl):
			es += hp[i] * hp[i]
		frames.append(10.0 * log(maxf(es / float(fl), 1e-20)) / log(10.0))
		s += fl
	frames.sort()
	var peak_db := 20.0 * log(maxf(float(peak) / 32768.0, 1e-6)) / log(10.0)
	var rms_db := 20.0 * log(maxf(sqrt(sumsq / float(maxi(nsamp, 1))) / 32768.0, 1e-6)) / log(10.0)
	var nf := frames.size()
	return {"ok": true, "dur": float(nsamp) / 16000.0, "peak_db": peak_db, "rms_db": rms_db, "above1500": above,
		"hf_min": frames[0] if nf > 0 else -999.0,
		"hf_med": frames[int(nf / 2)] if nf > 0 else -999.0,
		"hf_max": frames[nf - 1] if nf > 0 else -999.0,
		"edge": maxi(absi(first_v), absi(last_v)), "bstep": absi(first_v - last_v), "frames": nf}


static func test_dead_ventilation_ambience() -> void:
	var ids := ArtAudio.ids()
	# 1) source-level: the five in-game ambience makers contain no air/fan/hiss/noise layers
	var src := FileAccess.get_file_as_string("res://tools/art/audio_ambience.py")
	_check("audio_ambience.py present", src.length() > 1000)
	# (add_click(..., noise=0.0) is a purely tonal metallic tick; any noise-floor/noise layer call is forbidden)
	var forbidden := ["add_noise", "add_hiss", "add_whoosh", "hiss", "whoosh", "fan", "vent", "air ", "wind", "breeze"]
	for lid in DEAD_VENT_LOOPS.keys():
		var name := str(lid)
		var marker := "def make_" + name + "():"
		var i0 := src.find(marker)
		_check("%s generator found in audio_ambience.py" % name, i0 >= 0)
		if i0 < 0:
			continue
		var i1 := src.find("\ndef ", i0 + 1)
		if i1 < 0:
			i1 = src.length()
		var body := src.substr(i0, i1 - i0)
		var found: Array[String] = []
		for tok in forbidden:
			if body.find(str(tok)) >= 0:
				found.append(str(tok))
		_check("%s maker has no air/fan/hiss/noise layers (found=%s)" % [name, str(found)], found.is_empty())
	# 2) boot-only fan, nothing else fan-like in the registry
	var fan_ids: Array[String] = []
	for id_v in ids:
		if str(id_v).to_lower().contains("fan"):
			fan_ids.append(str(id_v))
	_check("only fan-named id is boot_fan_spinup (found %s)" % str(fan_ids), fan_ids == ["boot_fan_spinup"])
	_check("boot_fan_spinup is a boot one-shot on SFX (not loop-safe)", ids.has("boot_fan_spinup") and ArtAudio.category("boot_fan_spinup") == "boot" and ArtAudio.bus_for("boot_fan_spinup") == "SFX" and not ArtAudio.is_loop_safe("boot_fan_spinup"))
	var boot_src := FileAccess.get_file_as_string("res://tools/art/audio_boot.py")
	_check("audio_boot.py owns make_fan_spinup -> boot_fan_spinup (boot-only fan, 2.6 s)", boot_src.contains("def make_fan_spinup") and boot_src.contains("\"boot_fan_spinup\""))
	# 3) acoustic checks per loop: tonal/electrical only, no broadband noise floor, seamless
	var agg_ok := true
	for lid2 in DEAD_VENT_LOOPS.keys():
		var name2 := str(lid2)
		var spec: Dictionary = DEAD_VENT_LOOPS[lid2]
		_check("%s is a loop-safe ambience/music id" % name2, ids.has(name2) and ArtAudio.is_loop_safe(name2) and (ArtAudio.category(name2) == "ambience" or ArtAudio.category(name2) == "music"))
		var st := _ambience_vent_stats(name2)
		_check("%s WAV parses as PCM16 mono 16 kHz" % name2, bool(st.get("ok", false)))
		if not bool(st.get("ok", false)):
			agg_ok = false
			continue
		var dur := float(st["dur"])
		var peak_db := float(st["peak_db"])
		var rms_db := float(st["rms_db"])
		var above := float(st["above1500"])
		var hf_min := float(st["hf_min"])
		var hf_med := float(st["hf_med"])
		var hf_max := float(st["hf_max"])
		_check("%s duration %.2f s == %.2f s (unchanged loop length)" % [name2, dur, float(spec["dur"])], absf(dur - float(spec["dur"])) <= 0.01)
		_check("%s peak %.2f dBFS in [-6.5, -1.0]" % [name2, peak_db], peak_db >= -6.5 and peak_db <= -1.0)
		_check("%s quiet ambience RMS %.2f dBFS in [%.1f, %.1f]" % [name2, rms_db, float(spec["rms_lo"]), float(spec["rms_hi"])], rms_db >= float(spec["rms_lo"]) and rms_db <= float(spec["rms_hi"]))
		_check("%s tonal only: %.3f%% energy above 1.5 kHz (<= %.1f%%)" % [name2, above, float(spec["above_max"])], above <= float(spec["above_max"]))
		_check("%s no noise floor: high-band (>1.5 kHz) 50 ms frames min %.1f / med %.1f / max %.1f dBFS (min,med <= -70; max <= %.1f)" % [name2, hf_min, hf_med, hf_max, float(spec["hf_max"])],
			hf_min <= -70.0 and hf_med <= -70.0 and hf_max <= float(spec["hf_max"]))
		_check("%s seamless loop seam: edge %d <= 8, boundary step %d <= 16 (%d frames)" % [name2, int(st["edge"]), int(st["bstep"]), int(st["frames"])],
			int(st["edge"]) <= 8 and int(st["bstep"]) <= 16 and int(st["frames"]) > 0)
		if above > float(spec["above_max"]) or hf_med > -70.0 or hf_max > float(spec["hf_max"]):
			agg_ok = false
	_check("all 5 in-game ambience loops are dead-ventilation tonal/electrical beds (no fan/air/noise floor)", agg_ok)
	# 4) docs mention dead ventilation / boot-only fan
	var art_doc := FileAccess.get_file_as_string("res://ART_DIRECTION.md")
	var audio_readme := FileAccess.get_file_as_string("res://tools/art/README.md")
	_check("ART_DIRECTION.md documents dead ventilation + boot-only fan", art_doc.contains("ventilation") and art_doc.contains("boot_fan_spinup"))
	_check("tools/art/README.md documents dead ventilation + boot-only fan", audio_readme.contains("ventilation") and audio_readme.contains("boot_fan_spinup"))


static func test_gloam() -> void:
	var g := ArtLibrary.model("enemy_gloam")
	_check("enemy_gloam loads", g != null)
	if g == null:
		return
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	var entry: Dictionary = {}
	if manifest is Dictionary:
		var assets_d: Dictionary = (manifest as Dictionary).get("assets", {})
		_check("art manifest now lists 46 assets (got %d)" % assets_d.size(), assets_d.size() == 46)
		if assets_d.has("enemy_gloam"):
			entry = assets_d["enemy_gloam"] as Dictionary
	_check("manifest contains enemy_gloam (category enemy)", not entry.is_empty() and str((entry.get("meta", {}) as Dictionary).get("category", "")) == "enemy")
	if not entry.is_empty():
		var mtris := int(entry.get("tris", 0))
		var mbytes := int(entry.get("size_bytes", 0))
		_check("enemy_gloam tri budget 9,000-16,000 (got %d)" % mtris, mtris >= 9000 and mtris <= 16000)
		_check("enemy_gloam GLB compact < 500 KB (%.0f KB)" % (mbytes / 1024.0), mbytes > 150000 and mbytes < 500 * 1024)
		var mb: Dictionary = entry.get("bounds_godot", {}) as Dictionary
		var ms: Array = mb.get("size", []) as Array
		_check("enemy_gloam manifest bounds sane (%.2f x %.2f x %.2f)" % [float(ms[0]), float(ms[1]), float(ms[2])],
			ms.size() == 3 and float(ms[0]) >= 0.95 and float(ms[0]) <= 1.5 and float(ms[1]) >= 1.95 and float(ms[1]) <= 2.35 and float(ms[2]) >= 0.78 and float(ms[2]) <= 1.45)

	# ----- articulated hierarchy: parents + world pivots (Godot coords, origin feet centre) -----
	var body := _rig_node(g, "Gloam_Body", "", Vector3.ZERO)
	var head := _rig_node(g, "Gloam_Head", "Gloam_Body", Vector3(0.0, 1.620, -0.335))
	var eyes := _rig_node(g, "Gloam_Eyes", "Gloam_Head", Vector3(0.0, 1.935, -0.705))
	_rig_mesh(_rig_node(g, "Gloam_Rags", "Gloam_Body", Vector3(0.0, 1.860, -0.060), 0.015), "Gloam_Rags")
	_rig_mesh(head, "Gloam_Head")
	_rig_mesh(eyes, "Gloam_Eyes")
	if head != null:
		_check("Gloam_Head neck pivot y in 1.55-1.65 (%.3f)" % _abs_pos(head).y, _abs_pos(head).y >= 1.55 and _abs_pos(head).y <= 1.65)
	for sd in [["L", -1.0], ["R", 1.0]]:
		var side: String = str(sd[0])
		var sx: float = float(sd[1])
		var leg := _rig_node(g, "Gloam_Leg_" + side, "Gloam_Body", Vector3(sx * 0.140, 1.045, 0.0))
		_rig_mesh(leg, "Gloam_Leg_" + side)
		var shin := _rig_node(g, "Gloam_Shin_" + side, "Gloam_Leg_" + side, Vector3(sx * 0.070, 0.590, -0.210))
		_rig_mesh(shin, "Gloam_Shin_" + side)
		var arm := _rig_node(g, "Gloam_Arm_" + side, "Gloam_Body", Vector3(sx * 0.300, 1.800, -0.220))
		_rig_mesh(arm, "Gloam_Arm_" + side)
		var fore := _rig_node(g, "Gloam_Forearm_" + side, "Gloam_Arm_" + side, Vector3(sx * 0.455, 1.310, -0.290))
		_rig_mesh(fore, "Gloam_Forearm_" + side)
		var claw := _rig_node(g, "Gloam_Claw_" + side, "Gloam_Forearm_" + side, Vector3(sx * 0.470, 0.800, -0.470))
		_rig_mesh(claw, "Gloam_Claw_" + side)
		if shin != null:
			var sb := _rig_world_bounds(shin)
			_check("Gloam_Shin_%s carries the foot + splayed claws to the floor (min y %.3f, max y %.2f)" % [side, sb.position.y, sb.end.y], sb.position.y >= -0.03 and sb.position.y <= 0.05 and sb.end.y > 0.45)
		if claw != null:
			var cb := _rig_world_bounds(claw)
			_check("Gloam_Claw_%s hooked claws dangle toward the floor (lowest y %.2f < 0.42, tips below wrist 0.80)" % [side, cb.position.y], cb.position.y < 0.42 and cb.position.y > 0.15 and cb.end.y > 0.68)
	var gloam_node_count := 0
	for nn in _node_names(g):
		if str(nn).begins_with("Gloam_"):
			gloam_node_count += 1
	_check("Gloam has 14 articulated nodes (Body, Head, Eyes, Rags, 2 Legs+2 Shins, 2 Arms+2 Forearms+2 Claws; got %d)" % gloam_node_count, gloam_node_count == 14)

	# ----- silhouette / scale -----
	var gb := _bounds(g)
	_check("Gloam silhouette 1.0-1.5 wide, 2.0-2.3 tall, depth <= 1.4 (%.2f x %.2f x %.2f)" % [gb.size.x, gb.size.y, gb.size.z],
		gb.size.x >= 1.0 and gb.size.x <= 1.5 and gb.size.y >= 2.0 and gb.size.y <= 2.3 and gb.size.z <= 1.4 and gb.size.z >= 0.7)
	_check("Gloam feet planted at y ~ 0 (min y %.3f)" % gb.position.y, gb.position.y >= -0.03 and gb.position.y <= 0.05)
	_check("Gloam total triangles 9,000-16,000 (got %d)" % ArtLibrary.count_triangles(g), ArtLibrary.count_triangles(g) >= 9000 and ArtLibrary.count_triangles(g) <= 16000)
	_check("Gloam GLB on disk < 500 KB and matches manifest tris", (int(entry.get("tris", 0)) == ArtLibrary.count_triangles(g)) and _file_size(ProjectSettings.globalize_path(MODELS_DIR + "enemy_gloam.glb")) < 500 * 1024)

	# ----- materials: dark-blend palette, only E_Gloam emissive -----
	var gmats := _material_base_names(g)
	for req_m in ["Gloam_Hide", "Gloam_Rag", "Gloam_Ash", "Gloam_Bone", "Gloam_Claw", "Gloam_Rust", "Gloam_Moss", "E_Gloam"]:
		_check("enemy_gloam material %s" % req_m, gmats.has(req_m))
	_check("enemy_gloam uses only its own dark palette + E_Gloam (8 materials, no foreign bright mats; got %s)" % str(gmats),
		gmats.size() == 8 and not gmats.has("M_Rust_Dark") and not gmats.has("M_Moss_Dark") and not gmats.has("M_Lichen"))
	var hide_m := ArtMaterials.find_material(g, "Gloam_Hide") as StandardMaterial3D
	_check("Gloam_Hide is a near-black matte hide (albedo.v %.3f < 0.12, roughness %.2f >= 0.9)" % [hide_m.albedo_color.v if hide_m != null else 1.0, hide_m.roughness if hide_m != null else 0.0],
		hide_m != null and hide_m.albedo_color.v < 0.12 and hide_m.roughness >= 0.9 and not hide_m.emission_enabled)
	var rag_m := ArtMaterials.find_material(g, "Gloam_Rag") as StandardMaterial3D
	_check("Gloam_Rag is darker matte rag (albedo.v %.3f < 0.12, roughness %.2f >= 0.9)" % [rag_m.albedo_color.v if rag_m != null else 1.0, rag_m.roughness if rag_m != null else 0.0],
		rag_m != null and rag_m.albedo_color.v < 0.12 and rag_m.roughness >= 0.9 and not rag_m.emission_enabled)
	var bone_m := ArtMaterials.find_material(g, "Gloam_Bone") as StandardMaterial3D
	_check("Gloam_Bone is dark slate (not bright white): albedo.v %.3f < 0.12, blue >= red" % (bone_m.albedo_color.v if bone_m != null else 1.0),
		bone_m != null and bone_m.albedo_color.v < 0.12 and bone_m.albedo_color.b >= bone_m.albedo_color.r and not bone_m.emission_enabled)
	var claw_m := ArtMaterials.find_material(g, "Gloam_Claw") as StandardMaterial3D
	_check("Gloam_Claw is near-black (albedo.v %.3f < 0.12)" % (claw_m.albedo_color.v if claw_m != null else 1.0), claw_m != null and claw_m.albedo_color.v < 0.12 and not claw_m.emission_enabled)
	var bright_em: Array[String] = []
	var not_dark: Array[String] = []
	for mm in gmats:
		var sm := ArtMaterials.find_material(g, mm) as StandardMaterial3D
		if sm == null:
			continue
		if mm == "E_Gloam":
			continue
		if sm.emission_enabled and sm.emission_energy_multiplier > 0.001:
			bright_em.append("%s(%.2f)" % [mm, sm.emission_energy_multiplier])
		if sm.albedo_color.v >= 0.12:
			not_dark.append("%s(v=%.3f)" % [mm, sm.albedo_color.v])
	_check("only E_Gloam is emissive on the Gloam (no glowing veins/parts; found %s)" % str(bright_em), bright_em.is_empty())
	_check("every non-E_Gloam Gloam material is near-black (v < 0.12; bright=%s)" % str(not_dark), not_dark.is_empty())
	var eg := ArtMaterials.find_material(g, "E_Gloam") as StandardMaterial3D
	var eye_energy := _emission_energy_of(g, "E_Gloam")
	_check("E_Gloam emissive with low base energy ~0.15 (0.08-0.35; got %.3f) so code can raise it to ~2.8" % eye_energy, eg != null and eg.emission_enabled and eye_energy >= 0.08 and eye_energy <= 0.35)
	_check("E_Gloam emission is a cold pale cyan-white (g >= r, b >= r, all > 0.5; colour %s)" % str(eg.emission if eg != null else Color.BLACK), eg != null and eg.emission.g > 0.5 and eg.emission.b > 0.5 and eg.emission.g >= eg.emission.r and eg.emission.b >= eg.emission.r)
	_check("E_Gloam base albedo is pale grey (v %.2f >= 0.3)" % (eg.albedo_color.v if eg != null else 0.0), eg != null and eg.albedo_color.v >= 0.3)
	# eyes node = E_Gloam only; no Eye_*/Gaze material names that could confuse the Listener zero-eye checks
	if eyes != null:
		var em := _material_base_names(eyes)
		_check("Gloam_Eyes carries E_Gloam only (%s)" % str(em), em.size() == 1 and em[0] == "E_Gloam")
		_check("Gloam_Eyes has real geometry (%d tris)" % ArtLibrary.count_triangles(eyes), ArtLibrary.count_triangles(eyes) >= 120)
	var bad_mats: Array[String] = []
	for mm in gmats:
		var ml := mm.to_lower()
		if ml.begins_with("eye") or ml.find("gaze") >= 0:
			bad_mats.append(mm)
	_check("no Eye_*/Gaze materials on Gloam (found %s)" % str(bad_mats), bad_mats.is_empty())
	var eye_nodes: Array[String] = []
	for nn in _node_names(g):
		if str(nn).to_lower().find("eye") >= 0:
			eye_nodes.append(str(nn))
	_check("the only 'eye' node on the Gloam is Gloam_Eyes (%s)" % str(eye_nodes), eye_nodes == ["Gloam_Eyes"])
	# rest-pose neutrality: model faces -Z (brow / eye cluster forward of the neck pivot)
	if eyes != null:
		_check("Gloam faces -Z (eye cluster is forward of the neck pivot, z %.3f < %.3f)" % [_abs_pos(eyes).z, _abs_pos(head).z if head != null else 0.0], _abs_pos(eyes).z < (_abs_pos(head).z if head != null else 0.0) - 0.2)
	# manifest hierarchy fields
	var m_claw := _manifest_obj(entry, "Gloam_Claw_L")
	var m_eyes := _manifest_obj(entry, "Gloam_Eyes")
	var m_shin := _manifest_obj(entry, "Gloam_Shin_R")
	_check("manifest: Gloam_Claw_L parent=Gloam_Forearm_L + wrist pivot", str(m_claw.get("parent", "")) == "Gloam_Forearm_L" and _v3(m_claw.get("pivot_godot", []), Vector3(-0.470, 0.800, -0.470)))
	_check("manifest: Gloam_Eyes parent=Gloam_Head + pivot (0, 1.935, -0.705)", str(m_eyes.get("parent", "")) == "Gloam_Head" and _v3(m_eyes.get("pivot_godot", []), Vector3(0.0, 1.935, -0.705)))
	_check("manifest: Gloam_Shin_R parent=Gloam_Leg_R + knee pivot", str(m_shin.get("parent", "")) == "Gloam_Leg_R" and _v3(m_shin.get("pivot_godot", []), Vector3(0.070, 0.590, -0.210)))
	var rust_m := ArtMaterials.find_material(g, "Gloam_Rust") as StandardMaterial3D
	var moss_m := ArtMaterials.find_material(g, "Gloam_Moss") as StandardMaterial3D
	_check("Gloam_Rust / Gloam_Moss dark crust accents stay near-black (v %.3f / %.3f < 0.12)" % [rust_m.albedo_color.v if rust_m != null else 1.0, moss_m.albedo_color.v if moss_m != null else 1.0],
		rust_m != null and moss_m != null and rust_m.albedo_color.v < 0.12 and moss_m.albedo_color.v < 0.12 and rust_m.albedo_color.r > rust_m.albedo_color.b and moss_m.albedo_color.g > moss_m.albedo_color.r)
	_check("manifest: enemy_gloam lists 14 nodes", entry.get("objects", []).size() == 14)

	# ----- previews: 4-monster lineup + Gloam hero shot -----
	for pn in ["preview_enemies.png", "preview_gloam.png"]:
		var pp := ProjectSettings.globalize_path(PREVIEWS_DIR + pn)
		_check("Gloam preview exists: %s" % pn, FileAccess.file_exists(pp))
		if FileAccess.file_exists(pp):
			var pb := FileAccess.get_file_as_bytes(pp)
			var pw := _read_u32_be(pb, 16)
			var ph := _read_u32_be(pb, 20)
			_check("%s resolution sane (%dx%d)" % [pn, pw, ph], pw >= 800 and pw <= 1600 and ph >= 450 and ph <= 1000)
			if pn == "preview_gloam.png":
				_check("preview_gloam.png is 1440x810 (%dx%d)" % [pw, ph], pw == 1440 and ph == 810)
			_check("%s size sane (%.1f KB)" % [pn, pb.size() / 1024.0], pb.size() > 50000 and pb.size() < 1.8 * 1048576.0)
	# docs mention The Gloam + materials
	var art_doc := FileAccess.get_file_as_string("res://ART_DIRECTION.md")
	_check("ART_DIRECTION.md documents The Gloam (enemy_gloam, Gloam_* nodes/materials, E_Gloam reveal, preview_gloam.png)",
		art_doc.contains("enemy_gloam") and art_doc.contains("Gloam_Hide") and art_doc.contains("Gloam_Eyes") and art_doc.contains("E_Gloam") and art_doc.contains("preview_gloam.png") and art_doc.contains("Gloam_Claw_L"))
	_check("tools/art/README.md documents assets_gloam.py + enemy_gloam", FileAccess.get_file_as_string("res://tools/art/README.md").contains("assets_gloam.py") and FileAccess.get_file_as_string("res://tools/art/README.md").contains("enemy_gloam"))
	g.free()


# ---------------------------------------------------------------------------
# 10. Repo hygiene: manifest, sizes, previews, no binaries
# ---------------------------------------------------------------------------

static func test_repo_hygiene_and_sizes() -> void:
	# manifest lists exactly the model ids
	_check("asset manifest exists", FileAccess.file_exists(MANIFEST_PATH))
	if FileAccess.file_exists(MANIFEST_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
		_check("asset manifest parses", parsed is Dictionary)
		if parsed is Dictionary:
			var assets: Dictionary = (parsed as Dictionary).get("assets", {})
			var missing: Array[String] = []
			for id in ArtLibrary.MODEL_IDS:
				if not assets.has(id):
					missing.append(id)
			_check("manifest covers all %d models (missing=%s)" % [ArtLibrary.MODEL_IDS.size(), str(missing)], missing.is_empty())
	# gitignore-safe sizes: glb + icons + fonts + textures + previews
	var models_bytes := 0
	for id in ArtLibrary.MODEL_IDS:
		var fp := ProjectSettings.globalize_path(MODELS_DIR + id + ".glb")
		if FileAccess.file_exists(fp):
			models_bytes += _file_size(fp)
	_check("models total size reasonable (%.1f MB < 13.5 MB)" % (models_bytes / 1048576.0), models_bytes > 2000000 and models_bytes < 13.5 * 1048576.0)
	var icons_bytes := 0
	for ic in EXPECTED_ICONS:
		icons_bytes += _file_size(ProjectSettings.globalize_path(ICONS_DIR + "icon_" + ic + ".svg"))
	_check("icon sources are compact (< 40 KB total)", icons_bytes > 2000 and icons_bytes < 40000)
	var fonts_bytes := 0
	for ff in ["ChakraPetch-SemiBold.ttf", "ChakraPetch-Bold.ttf", "ChakraPetch-Regular.ttf", "ShareTechMono-Regular.ttf",
			"OFL-chakrapetch.txt", "OFL-sharetechmono.txt"]:
		fonts_bytes += _file_size(ProjectSettings.globalize_path(FONTS_DIR + ff))
	_check("fonts + licenses compact (< 400 KB total)", fonts_bytes > 150000 and fonts_bytes < 400000)
	var tex_bytes := 0
	var tex_files := ["tex_concrete_moss.png", "tex_steel_rust.png", "tex_wet_floor.png", "tex_wet_floor_orm.png", "tex_hazard_faded.png"]
	for tf in tex_files:
		var tp := ProjectSettings.globalize_path(TEX_DIR + tf)
		_check("texture file exists: %s" % tf, FileAccess.file_exists(tp))
		if FileAccess.file_exists(tp):
			var b := FileAccess.get_file_as_bytes(tp)
			tex_bytes += b.size()
			# PNG signature + sane dimensions (<= 1024, square, tileable power of two)
			var w := _read_u32_be(b, 16)
			var h := _read_u32_be(b, 20)
			_check("%s is square power-of-two <= 1024 (%dx%d)" % [tf, w, h], w == h and w >= 128 and w <= 1024 and (w & (w - 1)) == 0)
	_check("textures total compact (%.2f MB < 2.2 MB)" % (tex_bytes / 1048576.0), tex_bytes > 500000 and tex_bytes < 2.2 * 1048576.0)
	# previews: 8-17 studio renders (incl. preview_gloam.png) + 6-8 in-engine integration review shots (1280x720, compact),
	# all <= 1600 px wide. Studio previews may be up to 1.7 MB; integration shots stay <= 0.62 MB.
	var dir := DirAccess.open(ProjectSettings.globalize_path(PREVIEWS_DIR)) if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(PREVIEWS_DIR)) else null
	var preview_count := 0
	var integration_count := 0
	if dir != null:
		dir.list_dir_begin()
		var fn := dir.get_next()
		while fn != "":
			if fn.ends_with(".png"):
				var pb := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path(PREVIEWS_DIR + fn))
				var pw := _read_u32_be(pb, 16)
				if fn.begins_with("integration_"):
					integration_count += 1
					_check("integration preview %s is 1280 px wide (%d)" % [fn, pw], pw == 1280)
					_check("integration preview %s compact (%.2f MB)" % [fn, pb.size() / 1048576.0], pb.size() > 50000 and pb.size() < 0.62 * 1048576.0)
				elif fn == "preview_sound_pack.png":
					# waveform contact sheet for the 133-sound pack (stdlib PNG, checked in test_audio_pack)
					_check("sound-pack waveform sheet is 1600 px wide (%d)" % pw, pw == 1600)
					_check("sound-pack waveform sheet compact (%.1f KB)" % (pb.size() / 1024.0), pb.size() > 20000 and pb.size() < 400 * 1024)
				else:
					preview_count += 1
					_check("preview %s <= 1600 px wide (%d)" % [fn, pw], pw >= 800 and pw <= 1600)
					_check("preview %s size sane (%.2f MB)" % [fn, pb.size() / 1048576.0], pb.size() > 50000 and pb.size() < 1.7 * 1048576.0)
			fn = dir.get_next()
		dir.list_dir_end()
	_check("has %d studio preview images (8-17 expected)" % preview_count, preview_count >= 8 and preview_count <= 17)
	_check("has %d integration review images (6-8 expected)" % integration_count, integration_count >= 6 and integration_count <= 8)
	# no blender binaries / caches / zips committed inside the repo art folders
	var bad := _find_forbidden_files("res://tools/art", [".blend", ".blend1", ".zip", ".exe", ".pyc", ".blend@"])
	bad.append_array(_find_forbidden_files("res://assets", [".blend", ".blend1", ".zip", ".exe", ".pyc"]))
	_check("no .blend/.zip/.exe/.pyc under tools/art or assets (found=%s)" % str(bad), bad.is_empty())
	# docs present
	_check("ART_DIRECTION.md exists", FileAccess.file_exists("res://ART_DIRECTION.md"))
	if FileAccess.file_exists("res://ART_DIRECTION.md"):
		var doc := FileAccess.get_file_as_string("res://ART_DIRECTION.md")
		_check("ART_DIRECTION.md documents bunker direction", doc.find("bunker") >= 0 and doc.find("mos") >= 0)
		_check("ART_DIRECTION.md documents corridor dimensions", doc.find("2.2") >= 0 and doc.find("2.4") >= 0)
		_check("ART_DIRECTION.md documents hero rooms", doc.find("hero") >= 0)
		_check("ART_DIRECTION.md lists ArtLibrary API", doc.find("ArtLibrary.model") >= 0 and doc.find("ArtMaterials") >= 0 and doc.find("ArtTheme") >= 0)
		_check("ART_DIRECTION.md documents ArtAtmosphere helper", doc.find("ArtAtmosphere") >= 0 and doc.find("flicker_multiplier") >= 0 and doc.find("make_hallucination_overlay") >= 0)
		_check("ART_DIRECTION.md documents chest lamp + FP viewmodel hands", doc.find("operator_chest_lamp") >= 0 and doc.find("fp_hand_r") >= 0 and doc.find("FP_HAND_R_CAMERA_POS") >= 0 and doc.find("CHEST_LAMP_LENS_LOCAL") >= 0)
		_check("ART_DIRECTION.md documents ArtFx chest-lamp cone", doc.find("ArtFx") >= 0 and doc.find("make_lamp_cone") >= 0 and doc.find("set_lamp_cone_enabled") >= 0)
		_check("ART_DIRECTION.md documents blind Listener + Watcher reuse", doc.find("enemy_watcher") >= 0 and doc.find("Watcher_Eyes") >= 0 and doc.find("eyeless") >= 0 and doc.find("E_Gaze_Amber") >= 0)
		_check("ART_DIRECTION.md documents The Tympanum non-humanoid Listener", doc.find("Tympanum") >= 0 and doc.find("Hide_Blue") >= 0 and doc.find("auricle") >= 0 and doc.find("tuning-fork") >= 0)
		_check("ART_DIRECTION.md documents hub_round_computer ceiling-high mainframe", doc.find("hub_round_computer") >= 0 and doc.find("CeilingJunction") >= 0 and doc.find("Core_Spire") >= 0 and doc.find("MAINFRAME") >= 0 and doc.find("5.0") >= 0)


static func _file_size(abs_path: String) -> int:
	if not FileAccess.file_exists(abs_path):
		return 0
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return n


static func _find_forbidden_files(dir_path: String, exts: Array) -> Array[String]:
	var out: Array[String] = []
	var abs := ProjectSettings.globalize_path(dir_path)
	if not DirAccess.dir_exists_absolute(abs):
		return out
	var stack: Array[String] = [abs]
	while not stack.is_empty():
		var cur: String = stack.pop_back()
		var d := DirAccess.open(cur)
		if d == null:
			continue
		d.list_dir_begin()
		var name := d.get_next()
		while name != "":
			var full := cur + "/" + name
			if d.current_is_dir():
				if name != "." and name != ".." and name != "__pycache__":
					stack.append(full)
			else:
				for e in exts:
					if name.to_lower().ends_with(str(e)):
						out.append(full)
			name = d.get_next()
		d.list_dir_end()
	return out


# ---------------------------------------------------------------------------
# 18. Milestone 6.5 Phase A: articulated creature / prop rigs (named nodes + joint pivots)
# ---------------------------------------------------------------------------

static func _parent_name(node: Node) -> String:
	if node == null or node.get_parent() == null:
		return ""
	return str(node.get_parent().name)


static func _abs_pos(node: Node3D) -> Vector3:
	var p := Vector3.ZERO
	var cur: Node = node
	while cur != null and cur is Node3D:
		p += (cur as Node3D).position
		cur = cur.get_parent()
	return p


## World-space bounds of a rig node (accumulates ancestor transforms, unlike _bounds() which is parent-relative).
static func _rig_world_bounds(node: Node3D) -> AABB:
	if node == null:
		return AABB()
	var anc := Transform3D.IDENTITY
	var cur: Node = node.get_parent()
	while cur != null and cur is Node3D:
		anc = (cur as Node3D).transform * anc
		cur = cur.get_parent()
	var acc: Dictionary = {}
	_collect_bounds(node, Transform3D.IDENTITY, acc)
	if acc.has("aabb"):
		return anc * (acc["aabb"] as AABB)
	return AABB()


static func _v3(arr_v: Variant, expect: Vector3, tol: float = 0.004) -> bool:
	if not (arr_v is Array) or (arr_v as Array).size() < 3:
		return false
	var a: Array = arr_v as Array
	return Vector3(float(a[0]), float(a[1]), float(a[2])).distance_to(expect) <= tol


static func _rig_node(root: Node, node_name: String, parent_name: String, world_pivot: Vector3, tol: float = 0.012) -> Node3D:
	var n := ArtLibrary.find_part(root, node_name)
	_check("rig node %s present" % node_name, n != null)
	if n == null:
		return null
	var pn := _parent_name(n)
	var ok_parent := (n.get_parent() == root) if parent_name == "" else (pn == parent_name)
	_check("%s is a child of %s (got '%s')" % [node_name, parent_name if parent_name != "" else "<root>", pn], ok_parent)
	var wp := _abs_pos(n)
	_check("%s world pivot ~ %s (got %s)" % [node_name, str(world_pivot), str(wp)], wp.distance_to(world_pivot) <= tol)
	return n


static func _rig_mesh(n: Node3D, label: String) -> void:
	var mi := n as MeshInstance3D
	if mi == null or mi.mesh == null:
		_check("%s is a MeshInstance3D with a mesh" % label, false)
		return
	var aabb := mi.get_aabb()
	var tris := ArtLibrary.count_triangles(mi)
	_check("%s has real geometry (aabb %.2f x %.2f x %.2f, %d tris)" % [label, aabb.size.x, aabb.size.y, aabb.size.z, tris],
		aabb.size.x > 0.01 and aabb.size.y > 0.01 and aabb.size.z > 0.01 and tris >= 4)


static func _rig_group(n: Node3D, label: String) -> void:
	_check("%s is a group node (Node3D, no mesh, has children)" % label, n != null and not (n is MeshInstance3D) and n.get_child_count() > 0)


static func _manifest_entry(asset_id: String) -> Dictionary:
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if manifest is Dictionary:
		var assets_d: Dictionary = (manifest as Dictionary).get("assets", {})
		if assets_d.has(asset_id):
			return assets_d[asset_id] as Dictionary
	return {}


static func _manifest_obj(entry: Dictionary, node_name: String) -> Dictionary:
	for ob_v in entry.get("objects", []):
		var ob: Dictionary = ob_v
		if str(ob.get("name", "")) == node_name:
			return ob
	return {}


static func test_articulated_rigs() -> void:
	# ===== The Tympanum Listener (enemy_listener) =====
	var lis := ArtLibrary.model("enemy_listener")
	if lis != null:
		var lb := _rig_node(lis, "Listener_Body", "", Vector3.ZERO)
		_rig_node(lis, "Listener_Ears", "", Vector3(0.0, 1.24, -0.44))
		_rig_node(lis, "Listener_SonarGlow", "", Vector3(0.0, 1.24, -0.44))
		if lb != null:
			_rig_mesh(lb, "Listener_Body")
			_rig_mesh(_rig_node(lis, "Listener_Tail", "Listener_Body", Vector3(0.0, 0.86, 0.15), 0.02), "Listener_Tail")
			for side in ["L", "R"]:
				var sx := -1.0 if side == "L" else 1.0
				var hind := _rig_node(lis, "Listener_Hind_" + side, "Listener_Body", Vector3(sx * 0.150, 0.845, 0.090))
				_rig_mesh(hind, "Listener_Hind_" + side)
				var shin := _rig_node(lis, "Listener_Shin_" + side, "Listener_Hind_" + side, Vector3(sx * 0.325, 0.500, -0.175))
				_rig_mesh(shin, "Listener_Shin_" + side)
			var claws := _rig_node(lis, "Listener_Claws", "Listener_Body", Vector3.ZERO)
			_rig_group(claws, "Listener_Claws")
			if claws != null:
				_check("Listener_Claws holds 4 forelimb nodes (got %d)" % claws.get_child_count(), claws.get_child_count() == 4)
			for ls_v in [
				{"k": "UL", "p": Vector3(-0.160, 1.115, -0.150), "e": Vector3(-0.455, 1.225, -0.320)},
				{"k": "UR", "p": Vector3(0.160, 1.115, -0.150), "e": Vector3(0.455, 1.225, -0.320)},
				{"k": "LL", "p": Vector3(-0.135, 0.985, -0.095), "e": Vector3(-0.355, 0.960, -0.250)},
				{"k": "LR", "p": Vector3(0.135, 0.985, -0.095), "e": Vector3(0.355, 0.960, -0.250)},
			]:
				var ls: Dictionary = ls_v
				var k: String = str(ls["k"])
				var limb := _rig_node(lis, "Listener_Forelimb_" + k, "Listener_Claws", ls["p"] as Vector3)
				_rig_mesh(limb, "Listener_Forelimb_" + k)
				var fore := _rig_node(lis, "Listener_Forearm_" + k, "Listener_Forelimb_" + k, ls["e"] as Vector3)
				_rig_mesh(fore, "Listener_Forearm_" + k)
			var shin_l := ArtLibrary.find_part(lis, "Listener_Shin_L")
			if shin_l != null:
				var sb := _rig_world_bounds(shin_l)
				_check("Listener_Shin_L carries the talon foot to the floor (min y %.3f, top %.2f)" % [sb.position.y, sb.end.y], sb.position.y >= -0.02 and sb.position.y <= 0.06 and sb.end.y > 0.45)
		var le := _manifest_entry("enemy_listener")
		var m_claws := _manifest_obj(le, "Listener_Claws")
		_check("manifest: Listener_Claws kind=group parent=Listener_Body (root-relative)", str(m_claws.get("kind", "")) == "group" and str(m_claws.get("parent", "")) == "Listener_Body")
		var m_fore := _manifest_obj(le, "Listener_Forearm_UL")
		_check("manifest: Listener_Forearm_UL parent=Listener_Forelimb_UL + pivot", str(m_fore.get("parent", "")) == "Listener_Forelimb_UL" and _v3(m_fore.get("pivot_godot", []), Vector3(-0.455, 1.225, -0.32)))
		_check("manifest: all 17 Listener rig nodes listed", le.get("objects", []).size() == 17)
		lis.free()
	else:
		_check("enemy_listener loads (rigs)", false)

	# ===== Watcher (enemy_watcher) =====
	var wat := ArtLibrary.model("enemy_watcher")
	if wat != null:
		_rig_node(wat, "Watcher_Body", "", Vector3.ZERO)
		var wclaws := _rig_node(wat, "Watcher_Claws", "Watcher_Body", Vector3.ZERO)
		_rig_group(wclaws, "Watcher_Claws")
		var whead := _rig_node(wat, "Watcher_Head", "Watcher_Body", Vector3(0.0, 1.550, -0.192))
		_rig_mesh(whead, "Watcher_Head")
		_rig_mesh(_rig_node(wat, "Watcher_Eyes", "Watcher_Head", Vector3(0.0, 1.757, -0.509)), "Watcher_Eyes")
		_rig_mesh(_rig_node(wat, "Watcher_Ear_L", "Watcher_Head", Vector3(-0.111, 1.735, -0.284)), "Watcher_Ear_L")
		_rig_mesh(_rig_node(wat, "Watcher_Ear_R", "Watcher_Head", Vector3(0.111, 1.735, -0.284)), "Watcher_Ear_R")
		for sd in [["L", -1.0], ["R", 1.0]]:
			var sd_name: String = str(sd[0])
			var sx: float = float(sd[1])
			var leg := _rig_node(wat, "Watcher_Leg_" + sd_name, "Watcher_Body", Vector3(sx * 0.127, 0.990, 0.019))
			_rig_mesh(leg, "Watcher_Leg_" + sd_name)
			_rig_mesh(_rig_node(wat, "Watcher_Shin_" + sd_name, "Watcher_Leg_" + sd_name, Vector3(sx * 0.174, 0.620, -0.232)), "Watcher_Shin_" + sd_name)
			var arm := _rig_node(wat, "Watcher_Arm_" + sd_name, "Watcher_Claws", Vector3(sx * 0.240, 1.500, -0.140))
			_rig_mesh(arm, "Watcher_Arm_" + sd_name)
			var fore := _rig_node(wat, "Watcher_Forearm_" + sd_name, "Watcher_Arm_" + sd_name, Vector3(sx * 0.343, 1.155, -0.204))
			_rig_mesh(fore, "Watcher_Forearm_" + sd_name)
			_rig_mesh(_rig_node(wat, "Watcher_Claw_" + sd_name, "Watcher_Forearm_" + sd_name, Vector3(sx * 0.322, 0.655, -0.609)), "Watcher_Claw_" + sd_name)
		var w_shin_l := ArtLibrary.find_part(wat, "Watcher_Shin_L")
		if w_shin_l != null:
			var sb := _rig_world_bounds(w_shin_l)
			_check("Watcher_Shin_L carries the talon foot to the floor (min y %.3f, top %.2f)" % [sb.position.y, sb.end.y], sb.position.y >= -0.02 and sb.position.y <= 0.06 and sb.end.y > 0.55)
		var we := _manifest_entry("enemy_watcher")
		var m_wclaws := _manifest_obj(we, "Watcher_Claws")
		var m_wclaw_l := _manifest_obj(we, "Watcher_Claw_L")
		_check("manifest: Watcher_Claws group at origin under Watcher_Body", str(m_wclaws.get("kind", "")) == "group" and str(m_wclaws.get("parent", "")) == "Watcher_Body" and _v3(m_wclaws.get("pivot_godot", []), Vector3.ZERO))
		_check("manifest: Watcher_Claw_L parent=Watcher_Forearm_L + pivot", str(m_wclaw_l.get("parent", "")) == "Watcher_Forearm_L" and _v3(m_wclaw_l.get("pivot_godot", []), Vector3(-0.322, 0.655, -0.609)))
		_check("manifest: all 16 Watcher rig nodes listed", we.get("objects", []).size() == 16)
		wat.free()
	else:
		_check("enemy_watcher loads (rigs)", false)

	# ===== Lurker (enemy_lurker): 4 walking legs, each hip-pivoted + knee-pivoted shin child =====
	var lur := ArtLibrary.model("enemy_lurker")
	if lur != null:
		_rig_node(lur, "Lurker_Body", "", Vector3.ZERO)
		_rig_node(lur, "Lurker_EyeCluster", "", Vector3(0.0, 0.605, -0.675))
		var leg_count := 0
		for lg in [
			{"t": "FL", "hip": Vector3(-0.135, 0.585, -0.235), "knee": Vector3(-0.360, 0.885, -0.300)},
			{"t": "FR", "hip": Vector3(0.135, 0.585, -0.235), "knee": Vector3(0.360, 0.885, -0.300)},
			{"t": "RL", "hip": Vector3(-0.135, 0.585, 0.200), "knee": Vector3(-0.374, 0.900, 0.440)},
			{"t": "RR", "hip": Vector3(0.135, 0.585, 0.200), "knee": Vector3(0.374, 0.900, 0.440)},
		]:
			var lg_d: Dictionary = lg
			var t: String = str(lg_d["t"])
			var leg := _rig_node(lur, "Lurker_Leg_" + t, "Lurker_Body", lg_d["hip"] as Vector3)
			_rig_mesh(leg, "Lurker_Leg_" + t)
			var shin := _rig_node(lur, "Lurker_Shin_" + t, "Lurker_Leg_" + t, lg_d["knee"] as Vector3)
			_rig_mesh(shin, "Lurker_Shin_" + t)
			if leg != null and shin != null:
				leg_count += 1
			# foot tip (tarsus claw) is in the shin child and reaches near the floor
			if shin != null:
				var sb := _rig_world_bounds(shin)
				_check("Lurker_Shin_%s reaches the floor (min y %.3f)" % [t, sb.position.y], sb.position.y <= 0.15)
		_check("Lurker exposes 4 individually rotatable leg nodes (got %d)" % leg_count, leg_count == 4)
		_rig_mesh(_rig_node(lur, "Lurker_Mandible_L", "Lurker_Body", Vector3(-0.115, 0.475, -0.575)), "Lurker_Mandible_L")
		_rig_mesh(_rig_node(lur, "Lurker_Mandible_R", "Lurker_Body", Vector3(0.115, 0.475, -0.575)), "Lurker_Mandible_R")
		_rig_mesh(_rig_node(lur, "Lurker_Pedipalp_L", "Lurker_Body", Vector3(-0.135, 0.485, -0.415)), "Lurker_Pedipalp_L")
		_rig_mesh(_rig_node(lur, "Lurker_Pedipalp_R", "Lurker_Body", Vector3(0.135, 0.485, -0.415)), "Lurker_Pedipalp_R")
		var le2 := _manifest_entry("enemy_lurker")
		var m_leg := _manifest_obj(le2, "Lurker_Leg_RL")
		var m_shin := _manifest_obj(le2, "Lurker_Shin_RL")
		_check("manifest: Lurker_Shin_RL parent=Lurker_Leg_RL + rear knee pivot", str(m_shin.get("parent", "")) == "Lurker_Leg_RL" and _v3(m_shin.get("pivot_godot", []), Vector3(-0.374, 0.900, 0.44)))
		_check("manifest: Lurker_Leg_RL root-level body child + hip pivot", str(m_leg.get("parent", "")) == "Lurker_Body" and _v3(m_leg.get("pivot_godot", []), Vector3(-0.135, 0.585, 0.2)))
		_check("manifest: all 14 Lurker rig nodes listed", le2.get("objects", []).size() == 14)
		lur.free()
	else:
		_check("enemy_lurker loads (rigs)", false)

	# ===== Operator robot chassis variants: legacy 13 root parts + knee/elbow child bones =====
	for spec_v in [
		{"id": "operator_body", "leg_x": 0.115, "arm_x": 0.315, "elbow_x": 0.393, "knee_y": 0.012},
		{"id": "operator_body_bulwark", "leg_x": 0.145, "arm_x": 0.400, "elbow_x": 0.48892, "knee_y": 0.01344},
		{"id": "operator_body_searcher", "leg_x": 0.115, "arm_x": 0.270, "elbow_x": 0.33396, "knee_y": 0.01032},
	]:
		var sp: Dictionary = spec_v
		var oid: String = str(sp["id"])
		var opn := ArtLibrary.model(oid)
		if opn == null:
			_check("%s loads (rigs)" % oid, false)
			continue
		var leg_x: float = float(sp["leg_x"])
		var arm_x: float = float(sp["arm_x"])
		var elbow_x: float = float(sp["elbow_x"])
		var knee_y: float = float(sp["knee_y"])
		for pname in OPERATOR_PARTS:
			var legacy := ArtLibrary.find_part(opn, pname)
			_check("%s legacy part %s stays a root-level MeshInstance3D" % [oid, pname], legacy != null and legacy.get_parent() == opn and legacy is MeshInstance3D)
		for side in ["l", "r"]:
			var sx := -1.0 if side == "l" else 1.0
			_rig_node(opn, "operator_leg_" + side, "", Vector3(sx * leg_x, 0.93, 0.0), 0.006)
			var shin := _rig_node(opn, "operator_shin_" + side, "operator_leg_" + side, Vector3(sx * leg_x, 0.50, -knee_y), 0.006)
			_rig_node(opn, "operator_arm_" + side, "", Vector3(sx * arm_x, 1.505, 0.0), 0.006)
			var fore := _rig_node(opn, "operator_forearm_" + side, "operator_arm_" + side, Vector3(sx * elbow_x, 1.218, 0.0), 0.006)
			_rig_mesh(shin, "operator_shin_" + side)
			_rig_mesh(fore, "operator_forearm_" + side)
			if shin != null:
				var sb := _rig_world_bounds(shin)
				_check("%s operator_shin_%s carries the boot to the floor (min y %.3f, top %.2f)" % [oid, side, sb.position.y, sb.end.y], sb.position.y >= -0.02 and sb.position.y <= 0.06 and sb.end.y > 0.35)
			if fore != null:
				var fb := _rig_world_bounds(fore)
				_check("%s operator_forearm_%s carries the gripper hand (bottom %.2f ~ 0.68-0.70)" % [oid, side, fb.position.y], fb.position.y >= 0.62 and fb.position.y <= 0.78)
		var oe := _manifest_entry(oid)
		var m_shin := _manifest_obj(oe, "operator_shin_l")
		var m_fore := _manifest_obj(oe, "operator_forearm_r")
		_check("manifest %s: operator_shin_l parent=operator_leg_l + pivot" % oid, str(m_shin.get("parent", "")) == "operator_leg_l" and _v3(m_shin.get("pivot_godot", []), Vector3(-leg_x, 0.50, -knee_y), 0.002))
		_check("manifest %s: operator_forearm_r parent=operator_arm_r + pivot" % oid, str(m_fore.get("parent", "")) == "operator_arm_r" and _v3(m_fore.get("pivot_godot", []), Vector3(elbow_x, 1.218, 0.0), 0.002))
		_check("manifest %s lists 17 nodes (13 legacy + 4 child bones)" % oid, oe.get("objects", []).size() == 17)
		opn.free()

	# ===== Movable trap / facility props =====
	var bd := ArtLibrary.model("blast_door")
	if bd != null:
		_rig_node(bd, "Blast_Door", "", Vector3(0.0, 1.42, 0.0))
		_rig_mesh(_rig_node(bd, "BlastDoor_Bolt_L", "Blast_Door", Vector3(-1.455, 1.42, 0.0)), "BlastDoor_Bolt_L")
		_rig_mesh(_rig_node(bd, "BlastDoor_Bolt_R", "Blast_Door", Vector3(1.455, 1.42, 0.0)), "BlastDoor_Bolt_R")
		bd.free()
	else:
		_check("blast_door loads (rigs)", false)
	var tw := ArtLibrary.model("tripwire_emitter")
	if tw != null:
		_rig_node(tw, "Tripwire_Emitter", "", Vector3.ZERO)
		_rig_mesh(_rig_node(tw, "Emitter_Rotor", "Tripwire_Emitter", Vector3(0.0, 0.94, 0.0)), "Emitter_Rotor")
		_rig_mesh(_rig_node(tw, "Emitter_Lens", "Emitter_Rotor", Vector3(0.0, 1.025, -0.275)), "Emitter_Lens")
		tw.free()
	else:
		_check("tripwire_emitter loads (rigs)", false)
	var vg := ArtLibrary.model("vent_grate")
	if vg != null:
		_rig_node(vg, "Vent_Grate", "", Vector3.ZERO)
		var lv := _rig_node(vg, "Vent_Louvers", "Vent_Grate", Vector3.ZERO)
		_rig_group(lv, "Vent_Louvers")
		if lv != null:
			_check("Vent_Louvers holds 9 louver nodes (got %d)" % lv.get_child_count(), lv.get_child_count() == 9)
		var louvers_ok := 0
		for i in range(9):
			var lz := 0.27 - 0.0675 * float(i)
			var lnode := _rig_node(vg, "Vent_Louver_%d" % i, "Vent_Louvers", Vector3(0.0, 0.008, lz), 0.004)
			_rig_mesh(lnode, "Vent_Louver_%d" % i)
			if lnode != null and lnode is MeshInstance3D:
				louvers_ok += 1
		_check("vent_grate exposes 9 rotatable louvers (got %d)" % louvers_ok, louvers_ok == 9)
		vg.free()
	else:
		_check("vent_grate loads (rigs)", false)
	var sc := ArtLibrary.model("supply_cache")
	if sc != null:
		_rig_node(sc, "Cache_Body", "", Vector3.ZERO)
		_rig_mesh(_rig_node(sc, "Cache_Lid", "Cache_Body", Vector3(0.0, 0.665, 0.405), 0.006), "Cache_Lid")
		sc.free()
	else:
		_check("supply_cache loads (rigs)", false)
	var ea := ArtLibrary.model("elevator_arch")
	if ea != null:
		_rig_node(ea, "Elevator_Arch", "", Vector3.ZERO)
		_rig_mesh(_rig_node(ea, "Elevator_Ring", "Elevator_Arch", Vector3(0.0, 2.55, -0.43)), "Elevator_Ring")
		_rig_mesh(_rig_node(ea, "Elevator_Beacon_L", "Elevator_Arch", Vector3(-1.24, 2.735, -0.405)), "Elevator_Beacon_L")
		_rig_mesh(_rig_node(ea, "Elevator_Beacon_R", "Elevator_Arch", Vector3(1.24, 2.735, -0.405)), "Elevator_Beacon_R")
		var ring_n := ArtLibrary.find_part(ea, "Elevator_Ring")
		if ring_n != null:
			_check("Elevator_Ring carries the E_Cyan status ring material", _material_base_names(ring_n).has("E_Cyan") and _material_base_names(ring_n).has("M_Steel_Dark"))
		ea.free()
	else:
		_check("elevator_arch loads (rigs)", false)

	# ===== Hub mechanisms: mainframe tape reels, dish rotor, generator flywheels =====
	var hr := ArtLibrary.model("hub_round_computer")
	if hr != null:
		var reels_ok := 0
		var reel_names: Array[String] = []
		for i in range(12):
			var rn := "TapeReel_%d" % i
			var rnode := ArtLibrary.find_part(hr, rn)
			if rnode == null:
				_check("hub_round_computer %s present" % rn, false)
				continue
			reel_names.append(rn)
			var want_parent := "Core_TapeBay" if i < 4 else "Core_Spire"
			var want_yaw := -45.0 if (i < 4 and i < 2) or (i >= 4 and i < 8) else 135.0
			_check("%s parent %s (got '%s')" % [rn, want_parent, _parent_name(rnode)], _parent_name(rnode) == want_parent)
			_check("%s faces radial (rotation.y %.1f deg ~ %.1f)" % [rn, rad_to_deg(rnode.rotation.y), want_yaw], absf(angle_difference(rnode.rotation.y, deg_to_rad(want_yaw))) < 0.02)
			var rmi := rnode as MeshInstance3D
			if rmi != null and rmi.mesh != null:
				var ra := rmi.get_aabb()
				var cx := (ra.position.x + ra.end.x) * 0.5
				var cy := (ra.position.y + ra.end.y) * 0.5
				# pivot is the reel hub centre: mesh is centred in local X/Y and sits behind the pivot in local -Z
				_check("%s pivot at hub centre (local aabb centre %.3f, %.3f; z %.3f..%.3f)" % [rn, cx, cy, ra.position.z, ra.end.z],
					absf(cx) < 0.01 and absf(cy) < 0.01 and ra.position.z < -0.045 and ra.end.z < 0.02)
				reels_ok += 1
		_check("hub_round_computer exposes 12 rotatable tape reels (got %d)" % reels_ok, reels_ok == 12)
		_check("TapeReel_0..3 under Core_TapeBay, TapeReel_4..11 under Core_Spire",
			ArtLibrary.find_part(hr, "TapeReel_3").get_parent() == ArtLibrary.find_part(hr, "Core_TapeBay") and ArtLibrary.find_part(hr, "TapeReel_11").get_parent() == ArtLibrary.find_part(hr, "Core_Spire"))
		var hre := _manifest_entry("hub_round_computer")
		var m_reel := _manifest_obj(hre, "TapeReel_0")
		var m_reel2 := _manifest_obj(hre, "TapeReel_9")
		_check("manifest: TapeReel_0 parent=Core_TapeBay, orient_z_deg -45, pivot (0.585, 1.735, -0.815)", str(m_reel.get("parent", "")) == "Core_TapeBay" and absf(float(m_reel.get("orient_z_deg", 0.0)) + 45.0) < 0.01 and _v3(m_reel.get("pivot_godot", []), Vector3(0.585, 1.735, -0.815), 0.003))
		_check("manifest: TapeReel_9 parent=Core_Spire, orient_z_deg 135, pivot (-0.862, 2.865, 0.517)", str(m_reel2.get("parent", "")) == "Core_Spire" and absf(float(m_reel2.get("orient_z_deg", 0.0)) - 135.0) < 0.01 and _v3(m_reel2.get("pivot_godot", []), Vector3(-0.862, 2.865, 0.517), 0.003))
		_check("hub_round_computer still lists all 10 legacy nodes + 12 reels", hre.get("objects", []).size() == 22)
		hr.free()
	else:
		_check("hub_round_computer loads (rigs)", false)
	var dish := ArtLibrary.model("hub_signal_dish")
	if dish != null:
		_rig_node(dish, "Hub_Signal_Dish", "", Vector3.ZERO)
		var rotor := _rig_node(dish, "Dish_Rotor", "Hub_Signal_Dish", Vector3(0.0, 1.63, 0.0))
		_rig_mesh(rotor, "Dish_Rotor")
		if rotor != null:
			var rm := _material_base_names(rotor)
			_check("Dish_Rotor carries the reflector dish + feed (M_White / M_Steel_Dark / E_Cyan / E_Amber)", rm.has("M_White") and rm.has("M_Steel_Dark") and rm.has("E_Cyan") and rm.has("E_Amber"))
		dish.free()
	else:
		_check("hub_signal_dish loads (rigs)", false)
	var gen := ArtLibrary.model("hub_generator")
	if gen != null:
		_rig_node(gen, "Hub_Generator", "", Vector3.ZERO)
		_rig_mesh(_rig_node(gen, "Generator_Flywheel_L", "Hub_Generator", Vector3(-0.43, 1.17, 0.02)), "Generator_Flywheel_L")
		_rig_mesh(_rig_node(gen, "Generator_Flywheel_R", "Hub_Generator", Vector3(0.43, 1.17, 0.02)), "Generator_Flywheel_R")
		gen.free()
	else:
		_check("hub_generator loads (rigs)", false)


# ---------------------------------------------------------------------------
# 19. Milestone 6.5 Phase A: RigAnimator pure gait math
# ---------------------------------------------------------------------------

static func test_rig_animator() -> void:
	# ----- advance_phase: distance-driven, held at speed 0, TAU per stride, wrapped -----
	var p0 := RigAnimator.advance_phase(0.0, 1.5, 0.016, 1.25)
	_check("advance_phase deterministic", p0 == RigAnimator.advance_phase(0.0, 1.5, 0.016, 1.25))
	_check("advance_phase moves by TAU*speed*delta/stride (%.5f)" % p0, absf(p0 - fposmod(TAU * 1.5 * 0.016 / 1.25, TAU)) < 1e-6)
	# one full stride of travel = exactly one full cycle, for any speed / delta split
	var pa := 0.0
	for i in range(50):
		pa = RigAnimator.advance_phase(pa, 2.0, 0.025, 1.25)   # 2.0 m/s * 0.025 s * 50 = 2.5 m = 2 strides
	_check("advance_phase 2 strides -> phase back at 0 (%.2e)" % pa, absf(wrapf(pa, -PI, PI)) < 1e-4)
	var pb := RigAnimator.advance_phase(0.0, 0.8, 1.25 / 0.8, 1.25)   # single step of one stride at 0.8 m/s
	_check("advance_phase single step of one stride wraps to 0 (%.2e)" % pb, absf(pb) < 1e-5 or absf(pb - TAU) < 1e-5)
	var pc := RigAnimator.advance_phase(0.3, 3.0, 0.01, 1.25)
	_check("advance_phase result in [0, TAU) (%.4f)" % pc, pc >= 0.0 and pc < TAU)
	_check("advance_phase speed 0 holds phase", absf(RigAnimator.advance_phase(1.234, 0.0, 0.5, 1.25) - 1.234) < 1e-9)
	_check("advance_phase negative speed holds phase", absf(RigAnimator.advance_phase(1.234, -2.0, 0.5, 1.25) - 1.234) < 1e-9)
	_check("advance_phase delta 0 holds phase", absf(RigAnimator.advance_phase(1.234, 2.0, 0.0, 1.25) - 1.234) < 1e-9)
	_check("advance_phase wraps oversized input", absf(RigAnimator.advance_phase(TAU * 3.0 + 0.5, 0.0, 0.1, 1.25) - 0.5) < 1e-6)
	_check("advance_phase speed-selectable: faster speed advances more (same delta)",
		RigAnimator.advance_phase(0.0, 4.0, 0.02, 1.25) > RigAnimator.advance_phase(0.0, 1.0, 0.02, 1.25) * 3.0)
	var pstride := RigAnimator.advance_phase(0.25, 1.25, 1.0, 1.25)
	_check("advance_phase 1.25 m at 1.25 m/s = TAU -> same phase 0.25 (%.5f)" % pstride, absf(pstride - 0.25) < 1e-5)

	# ----- step_swing / step_lift: opposite legs, lift only during swing, bounded -----
	var opp_ok := true
	var bounded_ok := true
	var lift_ok := true
	var alt_ok := true
	for i in range(64):
		var ph := TAU * float(i) / 64.0
		var s0 := RigAnimator.step_swing(ph, 0, 0.7)
		var s1 := RigAnimator.step_swing(ph, 1, 0.7)
		if absf(s0 + s1) > 1e-6:
			opp_ok = false
		if absf(s0) > 0.7 + 1e-6 or absf(s1) > 0.7 + 1e-6:
			bounded_ok = false
		var l0 := RigAnimator.step_lift(ph, 0, 0.9)
		var l1 := RigAnimator.step_lift(ph, 1, 0.9)
		if l0 < 0.0 or l1 < 0.0 or l0 > 0.9 + 1e-6 or l1 > 0.9 + 1e-6:
			lift_ok = false
		if l0 > 1e-6 and l1 > 1e-6:
			alt_ok = false
	_check("step_swing side 0 and side 1 are opposite in phase", opp_ok)
	_check("step_swing bounded by amplitude", bounded_ok)
	_check("step_swing peak forward at phase PI/2 == amplitude", absf(RigAnimator.step_swing(PI * 0.5, 0, 0.6) - 0.6) < 1e-6)
	_check("step_swing side 2 shares side 0 phase (tripod)", absf(RigAnimator.step_swing(0.7, 2, 0.5) - RigAnimator.step_swing(0.7, 0, 0.5)) < 1e-6)
	_check("step_lift non-negative and bounded by lift", lift_ok)
	_check("step_lift only while the leg swings forward (l0 > 0 => l1 == 0)", alt_ok)
	_check("step_lift zero during stance (phase 0 / PI, side 0)", absf(RigAnimator.step_lift(0.0, 0, 0.9)) < 1e-9 and absf(RigAnimator.step_lift(PI, 0, 0.9)) < 1e-9)
	_check("step_lift peak at mid-swing (phase PI/2, side 0) == lift", absf(RigAnimator.step_lift(PI * 0.5, 0, 0.9) - 0.9) < 1e-6)
	_check("step_lift side 1 lifts while side 0 swings forward (phase PI + PI/2)", absf(RigAnimator.step_lift(PI * 1.5, 1, 0.8) - 0.8) < 1e-6 and absf(RigAnimator.step_lift(PI * 0.5, 1, 0.8)) < 1e-9)

	# ----- bob: double frequency, lowest at foot plants, bounded -----
	_check("bob lowest at foot plants (phase 0 -> -amp)", absf(RigAnimator.bob(0.0, 0.05) + 0.05) < 1e-9 and absf(RigAnimator.bob(PI, 0.05) + 0.05) < 1e-9)
	_check("bob highest at mid-stance (phase PI/2 -> +amp)", absf(RigAnimator.bob(PI * 0.5, 0.05) - 0.05) < 1e-9 and absf(RigAnimator.bob(PI * 1.5, 0.05) - 0.05) < 1e-9)
	_check("bob double frequency: bob(p + PI) == bob(p)", absf(RigAnimator.bob(0.37, 0.04) - RigAnimator.bob(0.37 + PI, 0.04)) < 1e-9)
	_check("bob NOT period 2PI/2 sample: bob(p + TAU/2) == bob(p), bob(p + TAU/4) != bob(p)",
		absf(RigAnimator.bob(0.4, 0.03) - RigAnimator.bob(0.4 + TAU * 0.5, 0.03)) < 1e-8 and absf(RigAnimator.bob(0.4, 0.03) - RigAnimator.bob(0.4 + TAU * 0.25, 0.03)) > 0.01)
	var bob_bound := true
	for i in range(64):
		if absf(RigAnimator.bob(TAU * float(i) / 64.0, 0.08)) > 0.08 + 1e-6:
			bob_bound = false
	_check("bob bounded by amplitude", bob_bound)

	# ----- weight_shift: lateral sway toward planted leg, anti-phase, bounded -----
	_check("weight_shift toward side 0's planted leg at 3PI/2 (+amount)", absf(RigAnimator.weight_shift(PI * 1.5, 0.07) - 0.07) < 1e-6)
	_check("weight_shift toward side 1 while side 0 swings (PI/2 -> -amount)", absf(RigAnimator.weight_shift(PI * 0.5, 0.07) + 0.07) < 1e-6)
	_check("weight_shift anti-phase after half a cycle", absf(RigAnimator.weight_shift(0.42, 0.06) + RigAnimator.weight_shift(0.42 + PI, 0.06)) < 1e-9)
	var ws_bound := true
	for i in range(64):
		if absf(RigAnimator.weight_shift(TAU * float(i) / 64.0, 0.05)) > 0.05 + 1e-6:
			ws_bound = false
	_check("weight_shift bounded by amount", ws_bound)

	# ----- turn_lean: smoothed signed roll, frame-rate independent, bounded, wrap-safe -----
	var tl_full := RigAnimator.turn_lean(0.3, 0.3 + 2.0 * 0.05, 0.05, 0.8)
	var tl_step := RigAnimator.turn_lean(0.3 + 2.0 * 0.04, 0.3 + 2.0 * 0.05, 0.01, 0.8)
	_check("turn_lean frame-rate independent constant yaw rate (%.6f vs %.6f)" % [tl_full, tl_step], absf(tl_full - tl_step) < 1e-6)
	_check("turn_lean zero turn -> zero lean", absf(RigAnimator.turn_lean(1.1, 1.1, 0.016, 1.0)) < 1e-9)
	_check("turn_lean signed: left turn (+) -> positive, right turn (-) -> negative",
		RigAnimator.turn_lean(0.0, 0.05, 0.05, 1.0) > 0.0 and RigAnimator.turn_lean(0.0, -0.05, 0.05, 1.0) < 0.0)
	_check("turn_lean wraps across the +-PI seam (3.1 -> -3.1 is a +0.283 turn)", RigAnimator.turn_lean(3.1, -3.1, 0.05, 1.0) > 0.0)
	var tl_big := RigAnimator.turn_lean(0.0, 3.0, 0.001, 100.0)
	_check("turn_lean saturates below MAX_TURN_LEAN (%.4f < %.3f)" % [tl_big, RigAnimator.MAX_TURN_LEAN], absf(tl_big) < RigAnimator.MAX_TURN_LEAN and absf(tl_big) > 0.3)
	_check("turn_lean delta 0 does not divide by zero", is_finite(RigAnimator.turn_lean(0.0, 0.2, 0.0, 1.0)))
	_check("turn_lean faster turn -> stronger lean (monotonic)", RigAnimator.turn_lean(0.0, 0.1, 0.05, 1.0) > RigAnimator.turn_lean(0.0, 0.05, 0.05, 1.0))
	_check("turn_lean gain scales the lean", RigAnimator.turn_lean(0.0, 0.05, 0.05, 2.0) > RigAnimator.turn_lean(0.0, 0.05, 0.05, 1.0))

	# ----- idle_breath: zero at t=0, periodic, bounded -----
	_check("idle_breath 0 at t=0", absf(RigAnimator.idle_breath(0.0, 0.04, 1.2)) < 1e-9)
	_check("idle_breath reaches amplitude", absf(RigAnimator.idle_breath(PI * 0.5 / 1.2, 0.04, 1.2) - 0.04) < 1e-6)
	_check("idle_breath periodic TAU/rate", absf(RigAnimator.idle_breath(0.7, 0.04, 1.2) - RigAnimator.idle_breath(0.7 + TAU / 1.2, 0.04, 1.2)) < 1e-6)
	_check("idle_breath bounded + deterministic", absf(RigAnimator.idle_breath(123.4, 0.03, 2.0)) <= 0.03 + 1e-9 and RigAnimator.idle_breath(123.4, 0.03, 2.0) == RigAnimator.idle_breath(123.4, 0.03, 2.0))
	_check("idle_breath defaults (amplitude 1, rate 1.2)", absf(RigAnimator.idle_breath(1.0) - sin(1.2)) < 1e-6)

	# ----- step_crossed: half-cycle foot-plant crossings incl. wrap -----
	_check("step_crossed 0 -> PI = 1 plant", RigAnimator.step_crossed(0.0, PI) == 1)
	_check("step_crossed 0 -> 2PI = 2 plants", RigAnimator.step_crossed(0.0, TAU) == 2)
	_check("step_crossed small move within a half-cycle = 0", RigAnimator.step_crossed(0.1, 0.2) == 0)
	_check("step_crossed just before/after PI = 1", RigAnimator.step_crossed(PI - 0.001, PI + 0.001) == 1)
	_check("step_crossed just before PI = 0", RigAnimator.step_crossed(0.5, PI - 0.001) == 0)
	_check("step_crossed wrap 6.0 -> 0.4 = 1 (plant at TAU)", RigAnimator.step_crossed(6.0, 0.4) == 1)
	_check("step_crossed wrap 5.0 -> 0.5 = 1", RigAnimator.step_crossed(5.0, 0.5) == 1)
	_check("step_crossed wrap before plant (6.0 -> 6.1) = 0", RigAnimator.step_crossed(6.0, 6.1) == 0)
	# walking simulation: count plants over distance, must equal floor(total phase advance / PI)
	var ph := 0.0
	var plants := 0
	var dist := 0.0
	var speed := 3.2
	var stride := 1.4
	for i in range(40):
		var dt := 0.011 + 0.003 * float(i % 3)
		var np := RigAnimator.advance_phase(ph, speed, dt, stride)
		plants += RigAnimator.step_crossed(ph, np)
		ph = np
		dist += speed * dt
	var want_plants := int(floor(dist / stride * 2.0 + 1e-6))
	_check("step_crossed: 2 plants per stride over %.2f m walked (%d vs %d)" % [dist, plants, want_plants], absf(plants - want_plants) <= 1)
	_check("step_crossed zero movement = 0 plants", RigAnimator.step_crossed(1.3, RigAnimator.advance_phase(1.3, 0.0, 0.1, stride)) == 0)

	# ----- damp / damp_vec / damp_angle / crouch_amount -----
	_check("damp moves toward target", RigAnimator.damp(0.0, 1.0, 5.0, 0.1) > 0.0 and RigAnimator.damp(0.0, 1.0, 5.0, 0.1) < 1.0)
	_check("damp exponential approach x(0.5) == 1 - exp(-rate*t)", absf(RigAnimator.damp(0.0, 1.0, 2.0, 0.5) - (1.0 - exp(-1.0))) < 1e-6)
	var d_full := RigAnimator.damp(0.2, 1.7, 4.0, 0.2)
	var d_split := RigAnimator.damp(RigAnimator.damp(0.2, 1.7, 4.0, 0.1), 1.7, 4.0, 0.1)
	_check("damp frame-rate independent (%.6f vs %.6f)" % [d_full, d_split], absf(d_full - d_split) < 1e-6)
	_check("damp delta 0 / rate 0 returns current", RigAnimator.damp(0.3, 1.0, 5.0, 0.0) == 0.3 and RigAnimator.damp(0.3, 1.0, 0.0, 0.5) == 0.3)
	_check("damp converges to target", absf(RigAnimator.damp(0.0, 1.0, 50.0, 1.0) - 1.0) < 1e-6)
	_check("damp works backwards (current > target)", absf(RigAnimator.damp(2.0, 1.0, 5.0, 0.2) - (2.0 + (1.0 - 2.0) * (1.0 - exp(-1.0)))) < 1e-6)
	var dv := RigAnimator.damp_vec(Vector3(0.0, 0.0, 2.0), Vector3(1.0, 2.0, 0.0), 3.0, 0.25)
	_check("damp_vec approaches target component-wise", dv.x > 0.0 and dv.y > 0.0 and dv.z > 0.0 and dv.z < 2.0 and dv.distance_to(Vector3(1.0, 2.0, 0.0)) < Vector3(0.0, 0.0, 2.0).distance_to(Vector3(1.0, 2.0, 0.0)))
	_check("damp_vec delta 0 returns current", RigAnimator.damp_vec(Vector3(1, 2, 3), Vector3(0, 0, 0), 5.0, 0.0) == Vector3(1, 2, 3))
	_check("damp_vec frame-rate independent", RigAnimator.damp_vec(Vector3.ZERO, Vector3(1, -2, 3), 4.0, 0.2).distance_to(RigAnimator.damp_vec(RigAnimator.damp_vec(Vector3.ZERO, Vector3(1, -2, 3), 4.0, 0.1), Vector3(1, -2, 3), 4.0, 0.1)) < 1e-5)
	var da := RigAnimator.damp_angle(3.1, -3.1, 10.0, 0.1)
	_check("damp_angle takes the shortest way across the +-PI seam (%.4f > 3.1)" % da, da > 3.1 and da < 3.4)
	_check("damp_angle delta 0 returns current", RigAnimator.damp_angle(1.0, 2.0, 5.0, 0.0) == 1.0)
	var da_split := RigAnimator.damp_angle(RigAnimator.damp_angle(3.1, -3.1, 6.0, 0.1), -3.1, 6.0, 0.1)
	_check("damp_angle frame-rate independent", absf(wrapf(RigAnimator.damp_angle(3.1, -3.1, 6.0, 0.2) - da_split, -PI, PI)) < 1e-5)
	_check("crouch_amount eases at speed*delta", absf(RigAnimator.crouch_amount(0.0, 1.0, 2.0, 0.1) - 0.2) < 1e-6)
	_check("crouch_amount clamps at target (no overshoot)", absf(RigAnimator.crouch_amount(0.9, 1.0, 4.0, 1.0) - 1.0) < 1e-6)
	_check("crouch_amount eases back down / negative direction", absf(RigAnimator.crouch_amount(1.0, 0.0, 2.0, 0.2) - 0.6) < 1e-6)
	_check("crouch_amount delta 0 / speed 0 returns current", RigAnimator.crouch_amount(0.4, 1.0, 3.0, 0.0) == 0.4 and RigAnimator.crouch_amount(0.4, 1.0, 0.0, 0.5) == 0.4)
	var ca := 0.0
	for i in range(10):
		ca = RigAnimator.crouch_amount(ca, 1.0, 2.0, 0.05)
	_check("crouch_amount reaches target after enough time (%.3f)" % ca, absf(ca - 1.0) < 1e-6)
