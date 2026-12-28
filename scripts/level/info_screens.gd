class_name InfoScreens
extends RefCounted
## Echo Descent — in-world analog CRT information screens for Hub / Airlock (M6.5 HUD-declutter).
## Pure runtime builders (no autoload / scene-tree dependency at build time) for:
##   * HubBriefingScreen — big wall briefing CRT (controls + mission/objective)
##   * HubResourceBoard / AirlockResourceScreen — live economy CRTs (Research / Scrap / Core Data)
## Screens are old-metal CRT assemblies (frame, hood, bezels, dark phosphor screen panel, Label3D
## text mounted flat in front of the panel). No lights, colliders or floating labels are added;
## the dim emissive phosphor screen supplies the only local glow. `ResourceLink` binds the live
## economy_changed / profile_updated signals + exposes refresh() for the scene poll fallback.

const BRIEFING_HEADER := "SURFACE COMMAND // FIELD BRIEFING"
const BRIEFING_CONTROLS_1 := "WASD MOVE · SHIFT SPRINT · CTRL/C CROUCH · F CHEST LAMP"
const BRIEFING_CONTROLS_2 := "E INTERACT · LMB USE · G DROP · 1–4 HOTBAR · V RADIO PTT · ESC PAUSE"
const BRIEFING_MISSION_HEADER := "DESCENT PROTOCOL"
const BRIEFING_MISSION_1 := "RECOVER POWER CELLS · SYNC BOTH CONSOLES · REACH THE AIRLOCK ELEVATOR"
const BRIEFING_MISSION_2 := "PREPARE AT TERMINALS, THEN RIDE THE DESCENT LIFT"

const COLOR_HEADER := Color(1.0, 0.72, 0.36, 1.0)
const COLOR_BODY := Color(0.82, 0.94, 0.82, 1.0)
const COLOR_MISSION := Color(0.98, 0.82, 0.48, 1.0)
const COLOR_RESOURCE := Color(0.72, 0.95, 0.78, 1.0)
const COLOR_OUTLINE := Color(0.012, 0.016, 0.014, 1.0)
const SCREEN_EMISSION_COLOR := Color(0.20, 0.38, 0.30, 1.0)
const SCREEN_EMISSION_ENERGY := 0.42
const BRIEFING_W := 7.0
const BRIEFING_H := 1.84

const BRIEFING_LABEL_NAMES: Array[String] = [
	"BriefingHeader", "BriefingControls1", "BriefingControls2",
	"BriefingMissionHeader", "BriefingMission1", "BriefingMission2",
]
const RESOURCE_LABEL_NAMES: Array[String] = [
	"ResourceHeader", "ResourceResearch", "ResourceScrap", "ResourceCore",
]


static func _mat(color: Color, roughness: float, metallic: float, emission_color: Color = Color(0, 0, 0), energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission_color
		m.emission_energy_multiplier = energy
	return m


static func _pick_mat(mats: Dictionary, key: String, fallback_color: Color, roughness: float, metallic: float) -> Material:
	if mats.has(key):
		var mv: Variant = mats[key]
		if mv is Material:
			return mv as Material
	return _mat(fallback_color, roughness, metallic)


static func _box(parent: Node3D, mesh_name: String, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	mi.mesh = BoxMesh.new()
	(mi.mesh as BoxMesh).size = size
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _label(parent: Node3D, label_name: String, text: String, pos: Vector3, font_size: int, pixel_size: float, color: Color, outline_size: int = 10, halign: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label3D:
	var lb := Label3D.new()
	lb.name = label_name
	lb.text = text
	lb.font_size = font_size
	lb.pixel_size = pixel_size
	lb.modulate = color
	lb.outline_size = outline_size
	lb.outline_modulate = COLOR_OUTLINE
	lb.shaded = false
	lb.double_sided = false
	lb.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lb.no_depth_test = false
	lb.horizontal_alignment = halign
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.position = pos
	lb.rotation = Vector3.ZERO
	parent.add_child(lb)
	return lb


## Shared old-metal CRT housing + dark phosphor screen panel (local +Z faces the viewer).
## Returns the screen MeshInstance3D (named ScreenPanel, material name InfoScreenPhosphor).
static func _build_crt_shell(root: Node3D, width: float, height: float, mats: Dictionary) -> MeshInstance3D:
	var frame_mat: Material = _pick_mat(mats, "steel_dark", Color(0.07, 0.074, 0.07), 0.62, 0.45)
	var trim_mat: Material = _pick_mat(mats, "steel_rust", Color(0.20, 0.16, 0.12), 0.66, 0.45)
	var copper_mat: Material = _pick_mat(mats, "copper", Color(0.31, 0.20, 0.12), 0.58, 0.55)
	var rubber_mat: Material = _pick_mat(mats, "rubber", Color(0.038, 0.04, 0.036), 0.94, 0.0)
	var screen_w: float = maxf(0.4, width - 0.34)
	var screen_h: float = maxf(0.3, height - 0.30)
	var screen_y: float = 0.01
	var screen_z: float = 0.095
	# Chunky CRT back box / face plate.
	_box(root, "CRTHousing", Vector3(0.0, 0.0, 0.0), Vector3(width, height, 0.18), frame_mat)
	# Top hood / sun-shade lip.
	_box(root, "CRTHood", Vector3(0.0, height * 0.5 + 0.04, 0.05), Vector3(width * 0.88, 0.09, 0.24), trim_mat)
	# Riveted frame bezels around the glass.
	_box(root, "CRTFrameTop", Vector3(0.0, height * 0.5 - 0.075, 0.115), Vector3(width - 0.10, 0.08, 0.055), trim_mat)
	_box(root, "CRTFrameBottom", Vector3(0.0, -height * 0.5 + 0.085, 0.12), Vector3(width - 0.10, 0.10, 0.06), trim_mat)
	_box(root, "CRTFrameLeft", Vector3(-width * 0.5 + 0.075, 0.0, 0.115), Vector3(0.08, height - 0.06, 0.055), trim_mat)
	_box(root, "CRTFrameRight", Vector3(width * 0.5 - 0.075, 0.0, 0.115), Vector3(0.08, height - 0.06, 0.055), trim_mat)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_box(root, "CRTRivet", Vector3(sx * (width * 0.5 - 0.075), sy * (height * 0.5 - 0.075), 0.148), Vector3(0.045, 0.045, 0.02), _mat(Color(0.24, 0.22, 0.19), 0.5, 0.6))
	# Dark phosphor screen glass (dim emissive only - no live light nodes).
	var screen_mat := _mat(Color(0.025, 0.052, 0.042), 0.30, 0.08, SCREEN_EMISSION_COLOR, SCREEN_EMISSION_ENERGY)
	screen_mat.resource_name = "InfoScreenPhosphor"
	var screen_mi := _box(root, "ScreenPanel", Vector3(0.0, screen_y, screen_z), Vector3(screen_w, screen_h, 0.022), screen_mat)
	screen_mi.set_meta("screen_kind", "crt_phosphor")
	# Faint dark CRT scanline bars over the phosphor (behind the labels) so the glass reads as an
	# old tube, not a flat neon panel.
	var scan_mat := _mat(Color(0.012, 0.022, 0.017), 0.9, 0.0)
	for si in 5:
		var sy: float = screen_y - screen_h * 0.5 + screen_h * (float(si) + 1.0) / 6.0
		_box(root, "CRTScanline", Vector3(0.0, sy, screen_z + 0.012), Vector3(screen_w - 0.04, 0.012, 0.006), scan_mat)
	# Old control lip below the glass: small knobs + non-emissive indicator caps.
	var lip_y: float = -height * 0.5 + 0.075
	for kx in [-0.42, -0.30, 0.30]:
		_box(root, "CRTKnob", Vector3(width * kx, lip_y, 0.155), Vector3(0.055, 0.045, 0.035), _mat(Color(0.13, 0.13, 0.12), 0.55, 0.5))
	_box(root, "CRTKnobCap", Vector3(width * 0.40, lip_y, 0.156), Vector3(0.085, 0.035, 0.025), _mat(Color(0.16, 0.14, 0.10), 0.75, 0.15))
	# Side mounting brackets, cooling vents and a copper cable conduit running to the wall.
	for sy2 in [-1.0, 1.0]:
		_box(root, "CRTBracket", Vector3(0.0, sy2 * (height * 0.5 - 0.28), 0.11), Vector3(width + 0.12, 0.06, 0.04), frame_mat)
	_box(root, "CRTConduit", Vector3(width * 0.5 + 0.035, 0.0, 0.0), Vector3(0.075, height * 0.72, 0.11), copper_mat)
	_box(root, "CRTConduitBoot", Vector3(width * 0.5 + 0.035, -height * 0.5 + 0.05, 0.03), Vector3(0.11, 0.10, 0.16), rubber_mat)
	for vi in 4:
		_box(root, "CRTVent", Vector3(-width * 0.5 + 0.24 + float(vi) * 0.11, height * 0.5 + 0.085, 0.05), Vector3(0.055, 0.012, 0.16), rubber_mat)
	return screen_mi


## Big wall-mounted CRT briefing screen (controls + mission/objective).
static func build_briefing(parent: Node3D, pos: Vector3, rot_y: float = PI, mats: Dictionary = {}, node_name: String = "HubBriefingScreen") -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	root.position = pos
	root.rotation.y = rot_y
	root.set_meta("info_screen_kind", "briefing")
	root.set_meta("label_names", BRIEFING_LABEL_NAMES)
	if parent != null:
		parent.add_child(root)
	_build_crt_shell(root, BRIEFING_W, BRIEFING_H, mats)
	var text_z: float = 0.145
	var left_x: float = -3.05
	_label(root, "BriefingHeader", BRIEFING_HEADER, Vector3(0.0, 0.62, text_z), 48, 0.0042, COLOR_HEADER, 12, HORIZONTAL_ALIGNMENT_CENTER)
	_label(root, "BriefingControls1", BRIEFING_CONTROLS_1, Vector3(left_x, 0.30, text_z), 38, 0.0038, COLOR_BODY, 10, HORIZONTAL_ALIGNMENT_LEFT)
	_label(root, "BriefingControls2", BRIEFING_CONTROLS_2, Vector3(left_x, 0.08, text_z), 38, 0.0038, COLOR_BODY, 10, HORIZONTAL_ALIGNMENT_LEFT)
	_label(root, "BriefingMissionHeader", BRIEFING_MISSION_HEADER, Vector3(left_x, -0.17, text_z), 40, 0.0038, COLOR_HEADER, 10, HORIZONTAL_ALIGNMENT_LEFT)
	_label(root, "BriefingMission1", BRIEFING_MISSION_1, Vector3(left_x, -0.39, text_z), 35, 0.0035, COLOR_MISSION, 10, HORIZONTAL_ALIGNMENT_LEFT)
	_label(root, "BriefingMission2", BRIEFING_MISSION_2, Vector3(left_x, -0.59, text_z), 33, 0.0035, COLOR_BODY, 10, HORIZONTAL_ALIGNMENT_LEFT)
	return root


static func resource_lines(research: int, scrap: int, core_data: int) -> Array[String]:
	return [
		"RESEARCH DATA   %d" % maxi(0, research),
		"SCRAP           %d" % maxi(0, scrap),
		"CORE DATA       %d" % maxi(0, core_data),
	]


## Wall-mounted resource ledger CRT (Research / Scrap / Core Data). `node_name` is e.g.
## HubResourceBoard or AirlockResourceScreen. Initial labels show zeros until refreshed.
static func build_resource_board(parent: Node3D, node_name: String, pos: Vector3, rot_y: float = PI, board_width: float = 3.4, board_height: float = 1.84, header: String = "RECON LEDGER", mats: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	root.position = pos
	root.rotation.y = rot_y
	root.set_meta("info_screen_kind", "resources")
	root.set_meta("label_names", RESOURCE_LABEL_NAMES)
	if parent != null:
		parent.add_child(root)
	_build_crt_shell(root, board_width, board_height, mats)
	var row_font: int = clampi(int(round(board_width * 15.5)), 26, 48)
	var header_font: int = maxi(24, row_font - 8)
	var text_z: float = 0.145
	var left_x: float = -(board_width - 0.44) * 0.5
	_label(root, "ResourceHeader", header, Vector3(0.0, board_height * 0.5 - 0.27, text_z), header_font, 0.0038, COLOR_HEADER, 10, HORIZONTAL_ALIGNMENT_CENTER)
	var lines: Array[String] = resource_lines(0, 0, 0)
	var row_names: Array[String] = ["ResourceResearch", "ResourceScrap", "ResourceCore"]
	var row_y0: float = board_height * 0.5 - 0.55
	var row_gap: float = (board_height - 0.50) / 4.0
	for i in 3:
		_label(root, row_names[i], lines[i], Vector3(left_x, row_y0 - float(i) * row_gap, text_z), row_font, 0.0038, COLOR_RESOURCE, 10, HORIZONTAL_ALIGNMENT_LEFT)
	root.set_meta("resource_research", 0)
	root.set_meta("resource_scrap", 0)
	root.set_meta("resource_core", 0)
	return root


## Update the three live resource lines on a resource board (safe no-op if board/labels missing).
static func update_resources(board: Node3D, research: int, scrap: int, core_data: int) -> bool:
	if board == null or not is_instance_valid(board):
		return false
	var r: int = maxi(0, research)
	var s: int = maxi(0, scrap)
	var c: int = maxi(0, core_data)
	var lines: Array[String] = resource_lines(r, s, c)
	var ok := true
	var names: Array[String] = ["ResourceResearch", "ResourceScrap", "ResourceCore"]
	for i in 3:
		var lb: Label3D = board.get_node_or_null(names[i]) as Label3D
		if lb == null:
			ok = false
			continue
		if lb.text != lines[i]:
			lb.text = lines[i]
	board.set_meta("resource_research", r)
	board.set_meta("resource_scrap", s)
	board.set_meta("resource_core", c)
	return ok


static func _read_int_property(obj: Object, prop: String, fallback: int = 0) -> int:
	if obj == null or not is_instance_valid(obj):
		return fallback
	for p_v in obj.get_property_list():
		var p: Dictionary = p_v
		if str(p.get("name", "")) == prop:
			var v: Variant = obj.get(prop)
			if v is int or v is float:
				return maxi(0, int(v))
			return fallback
	return fallback


## Read GameSession.research_total / scrap_total + NetworkManager.get_core_data() (guarded; safe
## with missing/out-of-tree sources -> zeros) and update the board labels.
static func update_resources_from_sources(board: Node3D, gs_node: Object, nm_node: Object) -> Dictionary:
	var research: int = _read_int_property(gs_node, "research_total", 0)
	var scrap: int = _read_int_property(gs_node, "scrap_total", 0)
	var core_data := 0
	if nm_node != null and is_instance_valid(nm_node) and nm_node.has_method("get_core_data"):
		var cv: Variant = nm_node.call("get_core_data")
		if cv is int or cv is float:
			core_data = maxi(0, int(cv))
	update_resources(board, research, scrap, core_data)
	return {"research": research, "scrap": scrap, "core": core_data}
