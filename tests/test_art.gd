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
	"operator_visor_halo", "operator_visor_veteran", "operator_shoulder_lamp",
]

# id -> [min_size(Vector3), max_size(Vector3)] in Godot metres (X width, Y height, Z depth incl. dressing/puddles)
const SIZE_RANGES := {
	"operator_body": [Vector3(0.85, 1.8, 0.5), Vector3(1.2, 2.2, 0.85)],
	"enemy_listener": [Vector3(0.85, 1.9, 0.6), Vector3(1.4, 2.3, 1.1)],
	"enemy_lurker": [Vector3(1.0, 1.0, 1.6), Vector3(1.6, 1.4, 2.1)],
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
	test_named_enemy_and_kit_nodes()
	test_elevator_doorway_and_pivots()
	test_materials_and_textures()
	test_icons_fonts_and_theme()
	test_shaders()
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
		"test_named_enemy_and_kit_nodes", "test_elevator_doorway_and_pivots", "test_materials_and_textures",
		"test_icons_fonts_and_theme", "test_shaders", "test_repo_hygiene_and_sizes"]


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


# ---------------------------------------------------------------------------
# 1. Library API / fail-soft behaviour
# ---------------------------------------------------------------------------

static func test_library_api() -> void:
	var ids := ArtLibrary.model_ids()
	_check("ArtLibrary.model_ids has 40 assets", ids.size() == 40)
	for required in ["operator_body", "enemy_listener", "enemy_lurker", "terminal_hub", "terminal_vending",
			"console_coop", "supply_cache", "elevator_arch", "blast_door", "override_panel", "lab_tank",
			"hub_signal_dish", "hub_generator", "hub_console_bank", "item_flashlight", "item_power_cell",
			"item_research_data", "tripwire_emitter", "ceiling_light", "vent_grate"]:
		_check("model id listed: %s" % required, ids.has(required))
	# missing assets fail soft (return null, never crash)
	_check("has_model false for unknown id", not ArtLibrary.has_model("definitely_missing_model"))
	_check("has_model false for path traversal", not ArtLibrary.has_model("../models/operator_body"))
	_check("scene() null for unknown id", ArtLibrary.scene("definitely_missing_model") == null)
	_check("model() null for unknown id", ArtLibrary.model("definitely_missing_model") == null)
	_check("ui_icon() null for unknown icon", ArtLibrary.ui_icon("definitely_missing_icon") == null)
	_check("item_model maps item id", ArtLibrary.item_model("flashlight") != null)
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
		_check("%s triangle budget sane (%d)" % [id, tris], tris >= 300 and tris <= 22000)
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
		if id != "blast_door" and id != "ceiling_light" and id != "wall_pipe_set" and id != "override_panel" and id != "vent_grate" and id != "mimic_tell_eye":
			_check("%s feet near y=0 (%.3f)" % [id, aabb.position.y], aabb.position.y > -0.06 and aabb.position.y < 0.08)
		node.free()
	# item pickups: all roughly 0.1-0.65 m, every pickup has at least one emissive accent material
	var items := ["item_flashlight", "item_walkie_talkie", "item_battery_pack", "item_power_cell", "item_keycard",
		"item_stun_baton", "item_motion_sensor", "item_research_data", "item_scrap"]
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
		"item_flashlight": ["LampLens"],
		"item_research_data": ["PowerCore", "E_Green"],
		"item_stun_baton": ["E_Cyan"],
		"terminal_hub": ["Screen"],
		"hub_console_bank": ["Screen"],
		"enemy_lurker": ["Eye_Violet"],
		"enemy_listener": ["E_Bio_Green"],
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
	if suit is StandardMaterial3D:
		_check("Suit_Base tinted by configure_operator", (suit as StandardMaterial3D).albedo_color.is_equal_approx(col))
	if suit_d is StandardMaterial3D:
		_check("Suit_Dark tinted darker", (suit_d as StandardMaterial3D).albedo_color.is_equal_approx(col.darkened(0.42)))
	# split visor glow materials recoloured (amber / teal)
	ArtLibrary.set_operator_visor(av, "split", 1.2)
	var va := ArtMaterials.find_material(av, "VisorGlow_A")
	_check("split visor A uses amber glow", va is StandardMaterial3D and (va as StandardMaterial3D).emission_enabled and (va as StandardMaterial3D).emission.r > (va as StandardMaterial3D).emission.b)
	av.free()


# ---------------------------------------------------------------------------
# 5. Named enemy / kit nodes
# ---------------------------------------------------------------------------

static func test_named_enemy_and_kit_nodes() -> void:
	var listener := ArtLibrary.model("enemy_listener")
	if listener != null:
		var lp := ArtLibrary.extract_parts(listener, ["Listener_Body", "Listener_Ears", "Listener_Claws", "Listener_SonarGlow"])
		for n in ["Listener_Body", "Listener_Ears", "Listener_Claws", "Listener_SonarGlow"]:
			_check("enemy_listener node %s" % n, lp.has(n))
		listener.free()
	else:
		_check("enemy_listener loads", false)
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
	for sf in ["crt_overlay.gdshader", "hallucination.gdshader", "bunker_surface.gdshader"]:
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
	_check("models total size reasonable (%.1f MB < 8.5 MB)" % (models_bytes / 1048576.0), models_bytes > 2000000 and models_bytes < 8.5 * 1048576.0)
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
	# previews: 6-10 PNGs, <= 1600 px wide, each <= 1.6 MB
	var dir := DirAccess.open(ProjectSettings.globalize_path(PREVIEWS_DIR)) if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(PREVIEWS_DIR)) else null
	var preview_count := 0
	if dir != null:
		dir.list_dir_begin()
		var fn := dir.get_next()
		while fn != "":
			if fn.ends_with(".png"):
				preview_count += 1
				var pb := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path(PREVIEWS_DIR + fn))
				var pw := _read_u32_be(pb, 16)
				_check("preview %s <= 1600 px wide (%d)" % [fn, pw], pw >= 800 and pw <= 1600)
				_check("preview %s size sane (%.2f MB)" % [fn, pb.size() / 1048576.0], pb.size() > 50000 and pb.size() < 1.7 * 1048576.0)
			fn = dir.get_next()
		dir.list_dir_end()
	_check("has %d preview images (6-10 expected)" % preview_count, preview_count >= 6 and preview_count <= 10)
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
