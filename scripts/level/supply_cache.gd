class_name SupplyCache
extends Area3D
## Keycard-locked supply cache (ROADMAP §5.11).
## Interactable Area3D on collision layer 2. Forwards interactions to the facility
## root (`cache_interact(cache_id, player)`), which owns the host-authoritative flow.
##
## Derelict-bunker look: olive-drab armoured crate from the art pack (`supply_cache` GLB)
## with a hinged `Cache_Lid` that swings open (-1.25 rad), a dim amber keycard reader that
## turns moss-green when opened, and a weak local amber/moss light. Primitive fallback.
##
## Physics: besides the layer-2 `InteractShape` Area3D (generous prompt volume), a solid
## `StaticBody3D` child (`SolidBody` / `SolidShape`) sits on layer bits world|interact (3) with
## mask 0 and a box matching the crate body footprint (the lid swing stays non-colliding). It
## blocks player/enemy movement while the interaction ray resolves a solid hit up one parent to
## this SupplyCache (`PlayerController._resolve_interactable`), keeping prompts/E working.

const ART_LIB_PATH := "res://scripts/art/asset_library.gd"
const WORLD_ANIM := preload("res://scripts/level/world_anim.gd")
const INTERACT_SOLID := preload("res://scripts/level/interact_solid.gd")
const CACHE_LATCH_VOLUME_DB := -5.0
const CACHE_OPEN_VOLUME_DB := -4.0
const CACHE_SFX_MAX_DISTANCE := 20.0
const CACHE_SFX_UNIT_SIZE := 3.5
const COL_AMBER := Color(0.95, 0.55, 0.20)
const COL_MOSS := Color(0.36, 0.82, 0.34)
const COL_READER := Color(0.20, 0.62, 0.56)

static var _art_lib: Script = null
static var _art_checked: bool = false

var cache_id: int = 0
var contents: Array = []
var opened: bool = false

var _built: bool = false
var _t: float = 0.0
var _beacon_mat: StandardMaterial3D = null
var _lock_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
var _lid_pivot: Node3D = null
var _glow_plate_mat: StandardMaterial3D = null
var _art_node: Node3D = null
var _lid_node: Node3D = null
var _solid_body: StaticBody3D = null
var _solid_shape: CollisionShape3D = null
var _art_led_mat: StandardMaterial3D = null
var _art_lid_opened_applied: bool = false
# M6.5 hinge animation: deterministic ease-out open over LID_OPEN_SECONDS (0.42 s).
var _lid_animating: bool = false
var _lid_anim_t: float = 0.0
# M6.5 audio: optional scene LevelAudio helper (facility) for deduplicated spatial cues.
var audio_helper: Variant = null
var _latch_sfx_played: bool = false
var _open_sfx_played: bool = false
var _sfx_latch_count: int = 0
var _sfx_open_count: int = 0


func setup(p_cache_id: int, p_contents: Array) -> void:
	cache_id = p_cache_id
	contents = p_contents.duplicate(true)


func _ready() -> void:
	collision_layer = GameConfig.COLLISION_INTERACT
	collision_mask = 0
	monitoring = false
	monitorable = true
	input_ray_pickable = false
	add_to_group("interactables")
	add_to_group("supply_caches")
	_build_visuals()
	_lid_animating = false
	_lid_anim_t = 0.0
	if opened:
		_apply_opened_visuals()
		# Already-open caches (late join sync / rebuilt scene) snap the lid open immediately and
		# stay silent: only a live closed -> open transition plays latch/open cues.
		_latch_sfx_played = true
		_open_sfx_played = true
		_snap_lid_open()
		set_process(false)
	else:
		_snap_lid_closed()
		set_process(true)


func _process(delta: float) -> void:
	_t += delta
	if not opened:
		var wave: float = sin(_t * 2.6 + float(cache_id) * 1.7)
		if _light != null:
			_light.light_energy = 0.50 + 0.06 * wave
		if _art_led_mat != null:
			_art_led_mat.emission_energy_multiplier = 1.0 + 0.3 * wave
		if _beacon_mat != null:
			_beacon_mat.emission_energy_multiplier = 1.0 + 0.3 * wave
		return
	if not _lid_animating:
		set_process(false)
		return
	# Hinge swing: eased open over ~0.42 s (art Cache_Lid + primitive fallback pivot alike).
	_lid_anim_t += maxf(0.0, delta)
	var prog: float = WORLD_ANIM.lid_open_progress(_lid_anim_t)
	if _lid_node != null and is_instance_valid(_lid_node):
		_lid_node.rotation.x = WORLD_ANIM.LID_OPEN_ANGLE * prog
	if _lid_pivot != null and is_instance_valid(_lid_pivot):
		_lid_pivot.rotation.x = WORLD_ANIM.PRIMITIVE_LID_OPEN_ANGLE * prog
	if _lid_anim_t >= WORLD_ANIM.LID_OPEN_SECONDS:
		_snap_lid_open()
		_lid_animating = false
		_play_cache_open_sfx()
		set_process(false)


func is_lid_animating() -> bool:
	return _lid_animating


## Solid world-collision body (StaticBody3D, layer world|interact = 3, mask 0) that blocks players
## and enemies walking through the crate. Child of this Area3D so an interaction ray hitting it
## resolves up one parent to this SupplyCache.
func get_solid_body() -> StaticBody3D:
	return _solid_body


## CollisionShape3D (BoxShape3D, crate-body footprint from InteractSolid) inside `SolidBody`.
func get_solid_collider() -> CollisionShape3D:
	return _solid_shape


func get_sfx_counts() -> Dictionary:
	return {"cache_latch": _sfx_latch_count, "cache_open": _sfx_open_count}


func _play_cache_sfx(id: String, volume_db: float) -> void:
	var pos: Vector3 = (global_position if is_inside_tree() else position) + Vector3(0.0, 0.75, 0.0)
	if audio_helper != null and is_instance_valid(audio_helper) and audio_helper.has_method("play_spatial_cue_once"):
		if audio_helper.has_method("is_shutdown") and bool(audio_helper.call("is_shutdown")):
			return
		audio_helper.call("play_spatial_cue_once", "cache:%d:%s" % [cache_id, id], id, pos, volume_db, 1.0, CACHE_SFX_MAX_DISTANCE, CACHE_SFX_UNIT_SIZE)
	elif is_inside_tree():
		ArtAudio.play_spatial(self, id, pos, volume_db, 1.0, CACHE_SFX_MAX_DISTANCE, CACHE_SFX_UNIT_SIZE)
	if id == "cache_latch":
		_sfx_latch_count += 1
	elif id == "cache_open":
		_sfx_open_count += 1


func _play_cache_open_sfx() -> void:
	if _open_sfx_played:
		return
	_open_sfx_played = true
	_play_cache_sfx("cache_open", CACHE_OPEN_VOLUME_DB)


func _snap_lid_open() -> void:
	if _lid_node != null and is_instance_valid(_lid_node):
		_lid_node.rotation.x = WORLD_ANIM.LID_OPEN_ANGLE
	if _lid_pivot != null and is_instance_valid(_lid_pivot):
		_lid_pivot.rotation.x = WORLD_ANIM.PRIMITIVE_LID_OPEN_ANGLE


func _snap_lid_closed() -> void:
	if _lid_node != null and is_instance_valid(_lid_node):
		_lid_node.rotation.x = 0.0
	if _lid_pivot != null and is_instance_valid(_lid_pivot):
		_lid_pivot.rotation.x = 0.0


func interact(player: Node = null) -> void:
	var fac := _find_facility()
	if fac != null and fac.has_method("cache_interact"):
		fac.cache_interact(cache_id, player)


func get_interact_prompt(_player: Node = null) -> String:
	if opened:
		return "Supply Cache (opened)"
	return "Press E — Open Supply Cache (needs Keycard)"


func set_opened() -> void:
	var was_opened: bool = opened
	opened = true
	if _built:
		_apply_opened_visuals()
		if not was_opened and is_inside_tree():
			# Live closed -> open transition only: latch click at lid start, open cue at swing end.
			if not _latch_sfx_played:
				_latch_sfx_played = true
				_play_cache_sfx("cache_latch", CACHE_LATCH_VOLUME_DB)
			if _lid_node != null or _lid_pivot != null:
				_lid_animating = true
				_lid_anim_t = 0.0
				set_process(true)
			else:
				_play_cache_open_sfx()


func _find_facility() -> Node:
	var root: Node = GameSession.current_scene_root
	if root != null and is_instance_valid(root) and root.has_method("cache_interact"):
		return root
	if is_inside_tree():
		var g: Node = get_tree().get_first_node_in_group("facility_map")
		if g != null and g.has_method("cache_interact"):
			return g
	return null


# ---------------------------------------------------------------------------
# Runtime visuals
# ---------------------------------------------------------------------------

static func _ensure_art() -> void:
	if _art_checked:
		return
	_art_checked = true
	if ResourceLoader.exists(ART_LIB_PATH):
		var res: Resource = load(ART_LIB_PATH)
		_art_lib = res as Script if res is Script else null


func _make_mat(color: Color, roughness: float, metallic: float, emission: Color = Color(0, 0, 0), energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _add_box(parent: Node3D, box_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = box_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _mat_base_name(mat: Material) -> String:
	if mat == null:
		return ""
	var n: String = mat.resource_name
	if n == "":
		return ""
	return n.split(".")[0]


func _replace_model_mat(root: Node, mat_name: String, replacement: Material) -> int:
	if root == null or replacement == null:
		return 0
	var touched := 0
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(i)
				if mat != null and _mat_base_name(mat) == mat_name:
					mi.set_surface_override_material(i, replacement)
					touched += 1
	for c in root.get_children():
		touched += _replace_model_mat(c, mat_name, replacement)
	return touched


func _find_node_by_name(root: Node, target_name: String) -> Node3D:
	if root == null:
		return null
	var base: String = str(root.name).split("@")[0]
	if base == target_name and root is Node3D:
		return root as Node3D
	for c in root.get_children():
		var found := _find_node_by_name(c, target_name)
		if found != null:
			return found
	return null


func _emit_mat(color: Color, energy: float, albedo: Color) -> StandardMaterial3D:
	return _make_mat(albedo, 0.35, 0.05, color, energy)


func _build_visuals() -> void:
	if _built:
		return
	_built = true
	_ensure_art()

	# Interact collider (layer 2 only). Kept 1.8 m tall so the player's horizontal eye-height
	# interact ray (1.62 m) hits the low art crate from a normal standing aim.
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.4, 1.8, 1.4)
	var col := CollisionShape3D.new()
	col.name = "InteractShape"
	col.shape = shape
	col.position = Vector3(0, 0.9, 0)
	add_child(col)

	# Solid crate-body collision: layer bits world|interact (1 + 2 = 3), mask 0; box fits the
	# visible crate body (not the generous layer-2 InteractShape; the lid swing stays non-colliding).
	# Child of this Area3D so an interaction-ray hit on SolidBody resolves up one parent to here.
	var solid_spec: Dictionary = INTERACT_SOLID.supply_cache_spec()
	_solid_body = INTERACT_SOLID.build_solid_body(self, solid_spec["size"] as Vector3, solid_spec["center"] as Vector3)
	_solid_shape = _solid_body.get_node_or_null("SolidShape") as CollisionShape3D

	var root := Node3D.new()
	root.name = "Visuals"
	add_child(root)

	var art: Node3D = null
	if _art_lib != null:
		var inst: Variant = _art_lib.call("model", "supply_cache")
		if inst is Node3D:
			art = inst as Node3D
		elif inst is Node:
			(inst as Node).free()
	if art != null:
		_art_node = art
		art.name = "ArtCache"
		art.scale = Vector3.ONE * 1.12
		root.add_child(art)
		_lid_node = _find_node_by_name(art, "Cache_Lid")
		# Per-instance emissive overrides: dim amber reader/LEDs (turn moss green when opened).
		_art_led_mat = _emit_mat(COL_AMBER, 1.0, Color(0.2, 0.11, 0.025))
		_replace_model_mat(art, "E_Amber", _art_led_mat)
		_beacon_mat = _emit_mat(COL_READER, 0.9, Color(0.03, 0.12, 0.11))
		_replace_model_mat(art, "E_Cyan", _beacon_mat)
		_glow_plate_mat = _emit_mat(COL_MOSS, 0.55, Color(0.05, 0.14, 0.06))
		_replace_model_mat(art, "E_Green", _glow_plate_mat)
	else:
		_build_primitive_crate(root)

	# No floating world tag: the crate, reader LEDs, lid and local glow identify the cache;
	# get_interact_prompt / set_opened carry its state text.

	# Weak amber keycard glow: small local glow (0.5 energy, 3.2 m) so the cache stays findable in
	# the darker facility without lighting the room.
	_light = OmniLight3D.new()
	_light.name = "CacheLight"
	_light.light_color = COL_AMBER
	_light.light_energy = 0.5
	_light.omni_range = 3.2
	_light.omni_attenuation = 1.8
	_light.shadow_enabled = false
	_light.position = Vector3(0, 1.0, -0.3)
	root.add_child(_light)


func _build_primitive_crate(root: Node3D) -> void:
	# Fallback primitive crate (used only when the art pack GLB is unavailable).
	var mat_body := _make_mat(Color(0.19, 0.2, 0.12), 0.72, 0.32)
	var mat_trim := _make_mat(Color(0.25, 0.27, 0.24), 0.5, 0.6)
	var mat_dark := _make_mat(Color(0.05, 0.06, 0.055), 0.6, 0.45)
	_beacon_mat = _emit_mat(COL_AMBER, 1.0, Color(0.2, 0.11, 0.025))
	_lock_mat = _emit_mat(COL_READER, 0.9, Color(0.03, 0.12, 0.11))
	_glow_plate_mat = _emit_mat(COL_MOSS, 0.55, Color(0.05, 0.14, 0.06))
	_add_box(root, "Body", Vector3(1.0, 0.72, 0.82), Vector3(0, 0.36, 0), mat_body)
	_add_box(root, "SkidPlate", Vector3(1.08, 0.08, 0.9), Vector3(0, 0.04, 0), mat_dark)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(root, "CornerPost", Vector3(0.07, 0.74, 0.07), Vector3(sx * 0.48, 0.37, sz * 0.39), mat_trim)
	_add_box(root, "BandLow", Vector3(1.03, 0.055, 0.85), Vector3(0, 0.18, 0), mat_dark)
	_add_box(root, "BandHigh", Vector3(1.03, 0.055, 0.85), Vector3(0, 0.6, 0), mat_dark)
	_add_box(root, "LockPanel", Vector3(0.34, 0.24, 0.05), Vector3(0, 0.42, -0.42), mat_dark)
	_add_box(root, "LockSlit", Vector3(0.24, 0.05, 0.03), Vector3(0, 0.45, -0.45), _lock_mat)
	_add_box(root, "InnerGlow", Vector3(0.74, 0.03, 0.56), Vector3(0, 0.7, 0), _glow_plate_mat)
	_lid_pivot = Node3D.new()
	_lid_pivot.name = "LidPivot"
	_lid_pivot.position = Vector3(0, 0.72, 0.41)
	root.add_child(_lid_pivot)
	_add_box(_lid_pivot, "Lid", Vector3(1.04, 0.14, 0.86), Vector3(0, 0.07, -0.41), mat_body)
	_add_box(_lid_pivot, "LidTrim", Vector3(1.07, 0.05, 0.89), Vector3(0, 0.03, -0.41), mat_trim)
	_add_box(_lid_pivot, "LidBeacon", Vector3(0.24, 0.06, 0.14), Vector3(0, 0.17, -0.64), _beacon_mat)


func _apply_opened_visuals() -> void:
	if not opened:
		return
	if _art_node != null:
		# Moss-green reader / dim amber LEDs + green inner plate; lid is swung open in _process.
		_art_lid_opened_applied = true
		var green_led := _emit_mat(COL_MOSS, 0.5, Color(0.05, 0.16, 0.07))
		_replace_model_mat(_art_node, "E_Amber", green_led)
		if _beacon_mat != null:
			_beacon_mat.emission = COL_MOSS
			_beacon_mat.emission_energy_multiplier = 0.25
			_beacon_mat.albedo_color = Color(0.05, 0.14, 0.08)
		if _glow_plate_mat != null:
			_glow_plate_mat.emission_energy_multiplier = 0.8
		if _light != null:
			_light.light_color = COL_MOSS
			_light.light_energy = 0.28
		# Lid swing is driven by _process (set_opened starts it; late-join _ready snaps open).
		return
	# Primitive fallback (lid pivot swing driven by _process / _snap_lid_open).
	if _beacon_mat != null:
		_beacon_mat.emission = COL_MOSS
		_beacon_mat.emission_energy_multiplier = 0.45
		_beacon_mat.albedo_color = Color(0.1, 0.25, 0.15)
	if _lock_mat != null:
		_lock_mat.emission_energy_multiplier = 0.2
		_lock_mat.albedo_color = Color(0.08, 0.2, 0.12)
	if _light != null:
		_light.light_color = COL_MOSS
		_light.light_energy = 0.28
	if _glow_plate_mat != null:
		_glow_plate_mat.emission_energy_multiplier = 0.8
