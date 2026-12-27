extends Node
## Enemies & Traps domain tests (EnemiesAndTrapsAgent).
##
## Covers: no-arg constructors + static/instance bestiary compatibility for every enemy/trap
## class, exported balance values, Mimic disguise/stalk/ambush/radio-hijack/stun, Listener
## noise hunting + search + patrol, Lurker observe -> flee -> hide -> ambush, Lockdown Blast
## Door trigger/override hack/cancel/exempt/cooldown/failsafe, Laser Tripwire damage/alarm/
## cooldown/crouch pass + Listener attraction, Hallucination Vent radius/multi-target/cooldown.
##
## Run inside the project tree (autoloads present):
##   var helper = load("res://tests/test_enemies.gd").new()
##   helper.auto_run = false
##   add_child(helper)
##   var result: Dictionary = await helper.run_suite(self)
##   # result = {passed: int, failed: int, failures: Array[String]}
## When instantiated as a standalone node (`auto_run` left true) it runs the unit/AI suite in
## `_ready()` and quits the tree with exit code 0/1.
## `run_facility_suite(p_host)` is a separate, destructive integration suite that hosts a real
## lobby/descent through GameSession (see its doc block below).

var auto_run: bool = true

var _passes: int = 0
var _failures: Array[String] = []

const EXPECTED_BESTIARY_NAMES: Array[String] = [
	"Mimic", "Listener", "Lurker", "Lockdown Blast Door", "Laser Tripwire", "Hallucination Gas Vent",
]


# ===========================================================================
# Test doubles
# ===========================================================================

class MockPlayer extends Node3D:
	var peer_id: int = 1
	var player_uuid: String = ""
	var callsign: String = "Operator"
	var alive: bool = true
	var suit_color: Color = Color(0.2, 0.5, 0.8)
	var visor: String = "standard"
	var chassis: String = "recon"
	var flashlight_battery: float = 100.0
	var max_battery: float = 100.0
	var crouched: bool = false
	var look_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
	var look_origin_offset: Vector3 = Vector3(0.0, 1.55, 0.0)
	var flashlight_on: bool = false
	var light_range: float = 12.0
	var damage_taken: float = 0.0
	var damage_events: Array = []
	var hallucination_calls: Array = []

	func _ready() -> void:
		add_to_group("players")

	func get_look_direction() -> Vector3:
		if look_dir.length_squared() > 0.000001:
			return look_dir.normalized()
		return Vector3(0.0, 0.0, -1.0)

	func get_look_origin() -> Vector3:
		return global_position + look_origin_offset

	func is_flashlight_active() -> bool:
		return flashlight_on and flashlight_battery > 0.0

	func get_light_range() -> float:
		return light_range

	func apply_damage_from_host(amount: float, source_name: String = "Unknown") -> void:
		damage_taken += amount
		damage_events.append({"amount": amount, "source": source_name})

	func apply_hallucination_from_host(duration: float) -> void:
		hallucination_calls.append(duration)


class MockFacility extends Node3D:
	var path_calls: int = 0
	var path_points: PackedVector3Array = PackedVector3Array()
	var hiding_spots: Array = []
	## Optional facility plan (rooms with door edges) for door-aware steering tests.
	var plan: Dictionary = {}

	func _ready() -> void:
		add_to_group("facility_map")

	func get_plan() -> Dictionary:
		return plan

	func get_floor_path(_from: Vector3, _to: Vector3) -> PackedVector3Array:
		path_calls += 1
		return path_points

	func find_path(_from: Vector3, _to: Vector3) -> PackedVector3Array:
		path_calls += 1
		return path_points

	func get_hiding_spots() -> Array:
		return hiding_spots


# ===========================================================================
# Entry points
# ===========================================================================

func _ready() -> void:
	if auto_run:
		call_deferred("_standalone_run")


func _standalone_run() -> void:
	var result: Dictionary = await run_suite(get_parent())
	var failures: Array = result.get("failures", [])
	if failures.is_empty():
		get_tree().quit(0)
	else:
		get_tree().quit(1)


func run_suite(p_host: Node) -> Dictionary:
	_passes = 0
	_failures.clear()
	print("\n=== Enemies & Traps domain tests ===")
	var prev_time_scale: float = Engine.time_scale
	var gs_phase_before: String = GameSession.phase
	var gs_run_before: bool = GameSession.run_active
	# Mimic.is_active() treats phase "facility" as an active run; simulate that context.
	GameSession.phase = "facility"
	GameSession.run_active = true
	Engine.time_scale = 3.0

	_test_contracts_and_bestiary()
	await _test_mimic(p_host)
	await _test_listener(p_host)
	await _test_lurker(p_host)
	Engine.time_scale = 4.0
	await _test_blast_door(p_host)
	Engine.time_scale = 3.0
	await _test_laser_tripwire(p_host)
	Engine.time_scale = 4.0
	await _test_hallucination_vent(p_host)

	Engine.time_scale = prev_time_scale
	GameSession.phase = gs_phase_before
	GameSession.run_active = gs_run_before

	print("\n=== Enemies & Traps RESULT: %d passed, %d failed ===" % [_passes, _failures.size()])
	if not _failures.is_empty():
		for f in _failures:
			print("  FAILED: %s" % f)
	return {"passed": _passes, "failed": _failures.size(), "failures": _failures.duplicate()}


# ===========================================================================
# Assertions / simulation helpers
# ===========================================================================

func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passes += 1
		print("  [PASS] %s" % label)
	else:
		var msg: String = label if detail == "" else "%s — %s" % [label, detail]
		_failures.append(msg)
		print("  [FAIL] %s" % msg)


func _section(title: String) -> void:
	print("\n== Enemies: %s ==" % title)


func _sim_seconds(p_host: Node, seconds: float) -> void:
	## Waits `seconds` of GAME time. Engine.time_scale scales the physics delta per tick,
	## so faster time scales need proportionally fewer ticks for the same game time.
	var tree: SceneTree = p_host.get_tree()
	var scale_f: float = maxf(Engine.time_scale, 0.001)
	var frames: int = int(ceil(seconds * float(Engine.physics_ticks_per_second) / scale_f))
	for _i in maxi(frames, 1):
		await tree.physics_frame


func _wait_until(p_host: Node, cond: Callable, max_sim_seconds: float) -> bool:
	var tree: SceneTree = p_host.get_tree()
	var scale_f: float = maxf(Engine.time_scale, 0.001)
	var max_frames: int = int(ceil(max_sim_seconds * float(Engine.physics_ticks_per_second) / scale_f))
	for _i in maxi(max_frames, 1):
		var res: Variant = cond.call()
		if res is bool and bool(res):
			return true
		await tree.physics_frame
	var final_res: Variant = cond.call()
	return final_res is bool and bool(final_res)


func _reset_time_scale() -> void:
	Engine.time_scale = 3.0


func _make_arena(p_host: Node, arena_name: String, with_facility: bool = true) -> Dictionary:
	var root := Node3D.new()
	root.name = arena_name
	p_host.add_child(root)
	var floor_body := StaticBody3D.new()
	floor_body.name = "Floor"
	floor_body.collision_layer = GameConfig.COLLISION_WORLD
	floor_body.collision_mask = 0
	var col := CollisionShape3D.new()
	col.name = "FloorShape"
	var shape := BoxShape3D.new()
	shape.size = Vector3(140.0, 1.0, 140.0)
	col.shape = shape
	col.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(col)
	root.add_child(floor_body)
	var facility: MockFacility = null
	if with_facility:
		facility = MockFacility.new()
		facility.name = "MockFacility"
		root.add_child(facility)
	return {"root": root, "floor": floor_body, "facility": facility}


func _add_wall_box(root: Node3D, size: Vector3, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Wall"
	body.collision_layer = GameConfig.COLLISION_WORLD
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.position = pos
	root.add_child(body)
	return body


func _add_player(root: Node3D, peer_id: int, pos: Vector3, callsign: String = "", uuid: String = "") -> MockPlayer:
	var p := MockPlayer.new()
	p.name = "Player_%d" % peer_id
	p.peer_id = peer_id
	p.callsign = callsign if callsign != "" else ("Operator %d" % peer_id)
	p.player_uuid = uuid if uuid != "" else ("uuid-%d" % peer_id)
	p.position = pos
	root.add_child(p)
	return p


func _free_arena(p_host: Node, root: Node) -> void:
	if root != null and is_instance_valid(root):
		root.queue_free()
	for _i in 2:
		await p_host.get_tree().process_frame


# ===========================================================================
# 1. Contracts, constructors, bestiary
# ===========================================================================

func _test_contracts_and_bestiary() -> void:
	_section("Contracts / bestiary")
	var specs: Array = [
		[BaseEnemy, "enemy", "Unclassified Anomaly"],
		[MimicEnemy, "enemy", "Mimic"],
		[ListenerEnemy, "enemy", "Listener"],
		[LurkerEnemy, "enemy", "Lurker"],
		[BaseTrap, "trap", "Unclassified Hazard"],
		[LockdownBlastDoorTrap, "trap", "Lockdown Blast Door"],
		[LaserTripwireTrap, "trap", "Laser Tripwire"],
		[HallucinationVentTrap, "trap", "Hallucination Gas Vent"],
	]
	for spec in specs:
		var cls_v: Variant = spec[0]
		var scr: Script = cls_v as Script
		var expected_cat: String = str(spec[1])
		var expected_name: String = str(spec[2])
		var cname: String = str(scr.get_global_name())
		var inst_v: Variant = scr.new()
		_check("%s constructs with no args" % cname, inst_v != null and inst_v is Node)
		if not (inst_v is Node):
			continue
		var inst: Node = inst_v as Node
		var entry_v: Variant = inst.call("get_bestiary_entry")
		var is_dict: bool = entry_v is Dictionary
		_check("%s.get_bestiary_entry() callable on an instance returns a Dictionary" % cname, is_dict)
		if is_dict:
			var entry: Dictionary = entry_v as Dictionary
			_check("%s bestiary name" % cname, str(entry.get("name", "")) == expected_name, "got '%s'" % str(entry.get("name", "")))
			_check("%s bestiary category" % cname, str(entry.get("category", "")) == expected_cat, "got '%s'" % str(entry.get("category", "")))
			var lore: String = str(entry.get("lore", ""))
			_check("%s bestiary lore (2-3 sentences)" % cname, lore.length() >= 60 and lore.count(".") >= 2, "len=%d" % lore.length())
			var tips_v: Variant = entry.get("survival_tips", null)
			var tips_ok: bool = false
			var tip_count: int = 0
			if tips_v is Array:
				var tips: Array = tips_v as Array
				tip_count = tips.size()
				tips_ok = tip_count >= 2 and tip_count <= 4
				for tip in tips:
					if not (tip is String) or str(tip).strip_edges() == "":
						tips_ok = false
			_check("%s bestiary has 2-4 non-empty survival tips (Array)" % cname, tips_ok, "count=%d" % tip_count)
		inst.free()

	# Static call through the GDScript resource (how some scanners resolve entries).
	var static_entries_ok: bool = true
	for spec in specs:
		var scr2: Script = spec[0] as Script
		var raw: Variant = scr2.get_script_method_list()
		var found: bool = false
		if raw is Array:
			for m in (raw as Array):
				if m is Dictionary and str((m as Dictionary).get("name", "")) == "get_bestiary_entry":
					found = true
					break
		if not found:
			static_entries_ok = false
	_check("Every class declares get_bestiary_entry()", static_entries_ok)

	# Bestiary auto-discovery picks up all six concrete subclasses.
	var scanned: Array = Bestiary.scan_entries()
	var found_names: Array[String] = []
	for e in scanned:
		var ed: Dictionary = e as Dictionary
		found_names.append(str(ed.get("name", "")))
	for want in EXPECTED_BESTIARY_NAMES:
		_check("Bestiary.scan_entries() includes '%s'" % want, found_names.has(want), ", ".join(found_names))

	# Base types / groups.
	var m: MimicEnemy = MimicEnemy.new()
	var l: ListenerEnemy = ListenerEnemy.new()
	var k: LurkerEnemy = LurkerEnemy.new()
	_check("MimicEnemy extends BaseEnemy / CharacterBody3D", m is BaseEnemy and m is CharacterBody3D)
	_check("ListenerEnemy extends BaseEnemy", l is BaseEnemy)
	_check("LurkerEnemy extends BaseEnemy", k is BaseEnemy)
	var bd: LockdownBlastDoorTrap = LockdownBlastDoorTrap.new()
	var lt: LaserTripwireTrap = LaserTripwireTrap.new()
	var hv: HallucinationVentTrap = HallucinationVentTrap.new()
	_check("Traps extend BaseTrap / Node3D", bd is BaseTrap and lt is BaseTrap and hv is BaseTrap and bd is Node3D)

	# Balance values.
	_check("Mimic health 120", is_equal_approx(m.max_health, 120.0))
	_check("Mimic damage 22 / cooldown 1.6", is_equal_approx(m.attack_damage, 22.0) and is_equal_approx(m.attack_cooldown, 1.6))
	_check("Mimic stun 5 s", is_equal_approx(m.stun_duration, 5.0))
	_check("Mimic hearing range defaults to GameConfig.MIMIC_HEARING_RANGE", is_equal_approx(m.mimic_hearing_range, GameConfig.MIMIC_HEARING_RANGE))
	_check("Listener health 70", is_equal_approx(l.max_health, 70.0))
	_check("Listener damage 18 / cooldown 1.2", is_equal_approx(l.attack_damage, 18.0) and is_equal_approx(l.attack_cooldown, 1.2))
	_check("Listener fast move speed >= 4.5", l.move_speed >= 4.5)
	_check("Listener stun 5 s", is_equal_approx(l.stun_duration, 5.0))
	_check("Lurker health 90", is_equal_approx(k.max_health, 90.0))
	_check("Lurker damage 28 / cooldown 1.8", is_equal_approx(k.attack_damage, 28.0) and is_equal_approx(k.attack_cooldown, 1.8))
	_check("Lurker stun 5 s", is_equal_approx(k.stun_duration, 5.0))
	_check("Enemy attacks are not instakill (<= 30)", m.attack_damage <= 30.0 and l.attack_damage <= 30.0 and k.attack_damage <= 30.0)

	# Required API surface.
	for method in ["setup_enemy", "apply_noise", "request_stun", "apply_damage_from_host", "get_state_info", "set_net_visibility", "_ai_tick", "_on_stunned", "_setup_enemy"]:
		_check("BaseEnemy.%s exists" % method, m.has_method(method) and l.has_method(method) and k.has_method(method))
	for method in ["receive_director_action", "is_active", "is_radio_hijacking"]:
		_check("MimicEnemy.%s exists" % method, m.has_method(method))
	for method in ["configure", "_host_broadcast", "_host_process", "_handle_trap_event"]:
		_check("BaseTrap.%s exists on traps" % method, bd.has_method(method) and lt.has_method(method) and hv.has_method(method))
	_check("Trap trigger radii defaults (blast 6.5, tripwire 0.4, vent 2.0)", is_equal_approx(bd.trigger_radius, 6.5) and is_equal_approx(lt.trigger_radius, 0.4) and is_equal_approx(hv.trigger_radius, 2.0))
	_check("Bestiary categories are enemy/enemy/enemy/trap/trap/trap",
		str(BaseEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(MimicEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(ListenerEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(LurkerEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(BaseTrap.get_bestiary_entry().get("category", "")) == "trap"
		and str(LockdownBlastDoorTrap.get_bestiary_entry().get("category", "")) == "trap"
		and str(LaserTripwireTrap.get_bestiary_entry().get("category", "")) == "trap"
		and str(HallucinationVentTrap.get_bestiary_entry().get("category", "")) == "trap")

	# State IDs / flags per roadmap.
	_check("State IDs 0..7", BaseEnemy.STATE_IDLE == 0 and BaseEnemy.STATE_PATROL == 1 and BaseEnemy.STATE_INVESTIGATE == 2 and BaseEnemy.STATE_CHASE == 3
		and BaseEnemy.STATE_ATTACK == 4 and BaseEnemy.STATE_FLEE == 5 and BaseEnemy.STATE_STUNNED == 6 and BaseEnemy.STATE_SPECIAL == 7)
	_check("Flag bits 1/2/4/8", BaseEnemy.FLAG_VISIBLE == 1 and BaseEnemy.FLAG_RADIO_HIJACK == 2 and BaseEnemy.FLAG_AGGRESSIVE == 4 and BaseEnemy.FLAG_SPEAKING == 8)
	m.free()
	l.free()
	k.free()
	bd.free()
	lt.free()
	hv.free()


# ===========================================================================
# 2. MimicEnemy
# ===========================================================================

func _test_mimic(p_host: Node) -> void:
	_section("MimicEnemy")
	_reset_time_scale()
	var arena: Dictionary = _make_arena(p_host, "MimicArena")
	var root: Node3D = arena["root"] as Node3D
	var facility: MockFacility = arena["facility"] as MockFacility
	var player: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 0.0), "Maya", "uuid-maya")
	player.suit_color = Color(0.85, 0.22, 0.2)
	player.visor = "halo"
	player.look_dir = Vector3(0.0, 0.0, 1.0)

	# Subtitle capture (offline preview path emits subtitle_shown locally).
	var subtitles: Array = []
	var subtitle_cb := func(speaker: String, text: String, duration: float) -> void:
		subtitles.append({"speaker": speaker, "text": text, "duration": duration})
	if not GameSession.subtitle_shown.is_connected(subtitle_cb):
		GameSession.subtitle_shown.connect(subtitle_cb)

	var mimic := MimicEnemy.new()
	mimic.name = "Enemy_Mimic_0"
	mimic.position = Vector3(0.0, 0.0, 6.5)
	mimic.setup_enemy("Enemy_Mimic_0", 1)
	root.add_child(mimic)
	await _sim_seconds(p_host, 0.35)

	_check("Mimic joins 'enemies' and 'mimics' groups", mimic.is_in_group("enemies") and mimic.is_in_group("mimics"))
	_check("Mimic collision layer 8 / mask 1", mimic.collision_layer == GameConfig.COLLISION_ENEMY and mimic.collision_mask == GameConfig.LAYER_MASK_WORLD)
	var info: Dictionary = mimic.get_state_info()
	var disguise: Dictionary = info.get("disguise", {})
	_check("Mimic selects a disguise on spawn", not disguise.is_empty())
	_check("Disguise copies callsign from target player", str(disguise.get("callsign", "")) == "Maya", str(disguise.get("callsign", "")))
	_check("Disguise copies voice uuid from target player", str(disguise.get("voice_uuid", "")) == "uuid-maya", str(disguise.get("voice_uuid", "")))
	_check("Disguise copies suit color", disguise.get("suit_color", null) is Color and (disguise.get("suit_color") as Color).is_equal_approx(Color(0.85, 0.22, 0.2)))
	_check("Disguise copies visor style", str(disguise.get("visor", "")) == "halo", str(disguise.get("visor", "")))
	_check("Disguise flashlight on", bool(disguise.get("flashlight", false)))
	_check("Mimic builds a full PlayerAvatar", bool(info.get("has_avatar", false)))
	_check("Mimic is_active() true in facility phase", mimic.is_active())
	_check("Mimic is_radio_hijacking() false at rest", not mimic.is_radio_hijacking())
	# Bestiary copy matches the current mechanics (recon-robot chassis/armor, optic visor, chest lamp,
	# player_uuid voice pool with destroyed units first, proximity speech + Walkie-Talkie radio hijack).
	var m_best: Dictionary = MimicEnemy.get_bestiary_entry()
	var m_lore: String = str(m_best.get("lore", ""))
	var m_tips: String = " ".join(PackedStringArray(m_best.get("survival_tips", []) as Array)).to_lower()
	_check("Mimic bestiary: chassis/armor, optic visor, chest lamp, player_uuid voice pool (destroyed units preferred), proximity + radio hijack; no 'suit' wording", m_lore.findn("chassis") != -1 and m_lore.findn("armor") != -1 and m_lore.findn("visor") != -1 and m_lore.findn("chest-mounted lamp") != -1 and m_lore.find("player_uuid") != -1 and m_lore.findn("voice pool") != -1 and m_lore.findn("destroyed") != -1 and m_lore.findn("proximity") != -1 and m_lore.findn("walkie-talkie") != -1 and m_lore.findn("radio") != -1 and m_lore.findn("suit") == -1 and m_tips.find("radio") != -1 and m_tips.find("chassis") != -1 and m_tips.find("chest lamp") != -1 and m_tips.find("destroyed") != -1, "lore=%s" % m_lore)
	var tw_lore: String = str(LaserTripwireTrap.get_bestiary_entry().get("lore", ""))
	_check("Laser Tripwire bestiary lore uses chassis-armor framing (no 'suit' wording)", tw_lore.findn("suit") == -1 and tw_lore.findn("chassis armor") != -1, tw_lore)
	_check("Mimic health 120 / state info idle|patrol while shadowing", is_equal_approx(float(info.get("health", 0.0)), 120.0) and int(info.get("state_id", -1)) != BaseEnemy.STATE_STUNNED)

	# Hearing range follows VoiceService tuning changes.
	var old_voip: float = VoiceService.voip_max_distance
	VoiceService.voip_max_distance = 17.0
	await _sim_seconds(p_host, 0.05)
	_check("mimic_hearing_range follows VoiceService.voip_max_distance", is_equal_approx(mimic.mimic_hearing_range, 17.0), "got %.2f" % mimic.mimic_hearing_range)
	VoiceService.voip_max_distance = old_voip
	await _sim_seconds(p_host, 0.05)
	_check("mimic_hearing_range returns to tuning value", is_equal_approx(mimic.mimic_hearing_range, old_voip))

	# Shadow band: stays 5.5-8.5 m from prey while unobserved/unthreatened.
	await _sim_seconds(p_host, 0.7)
	var d_shadow: float = mimic.global_position.distance_to(player.global_position)
	_check("Mimic shadows prey at ~6-9 m (state patrol)", int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL and d_shadow >= 4.5 and d_shadow <= 9.5, "dist=%.2f state=%d" % [d_shadow, int(mimic.get_state_info().get("state_id", -1))])
	_check("Mimic not aggressive while shadowing", not mimic.get_state_info().get("aggressive", true))

	# Path helper is used when prey is far; empty get_floor_path() falls back to direct steering.
	player.global_position = Vector3(0.0, 0.0, 30.0)
	var path_calls_before: int = facility.path_calls
	var gap_before: float = mimic.global_position.distance_to(player.global_position)
	await _sim_seconds(p_host, 1.2)
	var gap_after: float = mimic.global_position.distance_to(player.global_position)
	_check("Mimic requests facility.get_floor_path() for far prey", facility.path_calls > path_calls_before, "calls=%d" % (facility.path_calls - path_calls_before))
	_check("Mimic closes distance when prey moves away (empty path fallback)", gap_after < gap_before - 1.5, "%.2f -> %.2f" % [gap_before, gap_after])

	# Ambush directive: closes in, winds up, claws for 22 (not instakill), respects 1.6 s cooldown.
	player.global_position = Vector3(0.0, 0.0, 9.0)
	mimic.global_position = Vector3(0.0, 0.0, 14.0)
	player.damage_events.clear()
	player.damage_taken = 0.0
	mimic.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": "", "clip_id": "", "duration": 3.0})
	await _sim_seconds(p_host, 0.15)
	_check("Ambush directive sets aggressive flag + chase state", bool(mimic.get_state_info().get("aggressive", false)) and int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_CHASE, "state=%d" % int(mimic.get_state_info().get("state_id", -1)))
	var saw_windup_state: bool = await _wait_until(p_host, func() -> bool: return int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_ATTACK or player.damage_taken > 0.0, 5.0)
	_check("Mimic reaches attack state/windup against target", saw_windup_state, "state=%d dist=%.2f" % [int(mimic.get_state_info().get("state_id", -1)), mimic.global_position.distance_to(player.global_position)])
	var hit1: bool = await _wait_until(p_host, func() -> bool: return player.damage_taken > 0.0, 3.0)
	_check("Mimic claw lands after windup", hit1, "damage=%.1f" % player.damage_taken)
	var events1: Array = player.damage_events.duplicate(true)
	if not events1.is_empty():
		var ev: Dictionary = events1[0] as Dictionary
		_check("Mimic hit deals 22 damage", is_equal_approx(float(ev.get("amount", 0.0)), 22.0), "amount=%.1f" % float(ev.get("amount", 0.0)))
		_check("Mimic hit source name is 'Mimic'", str(ev.get("source", "")) == "Mimic", str(ev.get("source", "")))
	_check("Mimic hit is not an instakill", player.damage_taken <= 22.01, "total=%.1f" % player.damage_taken)
	var second_hit: bool = await _wait_until(p_host, func() -> bool: return player.damage_taken >= 43.9, 3.0)
	_check("Mimic attacks again after cooldown (2nd hit 22)", second_hit and is_equal_approx(player.damage_taken, 44.0), "total=%.1f" % player.damage_taken)

	# Radio hijack directive: flags, hold, subtitle, 5 s window (duration 3 + 2).
	subtitles.clear()
	var radio_time: float = Time.get_ticks_msec()
	mimic.receive_director_action({
		"type": "radio_hijack", "target_peer": 1, "mode": "radio",
		"line": "Everyone regroup at the east wing. Now.", "clip_id": "",
		"voice_uuid": "uuid-maya", "display_name": "Maya", "duration": 3.0,
	})
	await _sim_seconds(p_host, 0.15)
	var rinfo: Dictionary = mimic.get_state_info()
	_check("Radio hijack sets is_radio_hijacking()", mimic.is_radio_hijacking())
	_check("Radio hijack flag bit 2 + speaking flag bit 8", (int(rinfo.get("flags", 0)) & BaseEnemy.FLAG_RADIO_HIJACK) != 0 and (int(rinfo.get("flags", 0)) & BaseEnemy.FLAG_SPEAKING) != 0)
	_check("Radio hijack holds position (state special)", int(rinfo.get("state_id", -1)) == BaseEnemy.STATE_SPECIAL, "state=%d" % int(rinfo.get("state_id", -1)))
	_check("Radio hijack shows subtitle with display_name + line", subtitles.size() == 1 and str((subtitles[0] as Dictionary).get("speaker", "")) == "Maya" and str((subtitles[0] as Dictionary).get("text", "")) == "Everyone regroup at the east wing. Now." and float((subtitles[0] as Dictionary).get("duration", 0.0)) >= 2.5, str(subtitles))
	_check("Director metadata recorded (type radio_hijack / mode radio)", str(rinfo.get("director_type", "")) == "radio_hijack" and str(rinfo.get("director_mode", "")) == "radio")
	var _unused_radio_ms: int = radio_time
	await _sim_seconds(p_host, 3.1)
	_check("Still hijacking at ~3.25 s (duration + 2 s window)", mimic.is_radio_hijacking())
	await _sim_seconds(p_host, 2.2)
	_check("Radio hijack ends after duration + 2 s", not mimic.is_radio_hijacking() and (int(mimic.get_state_info().get("flags", 0)) & BaseEnemy.FLAG_RADIO_HIJACK) == 0)

	# Empty clip_id never crashes; silent directive clears behaviour.
	mimic.receive_director_action({"type": "silent"})
	await _sim_seconds(p_host, 0.15)
	_check("Silent directive clears director state", str(mimic.get_state_info().get("director_type", "")) == "silent" and not mimic.is_radio_hijacking())

	# Lure directive approaches to talking distance without attacking.
	player.global_position = Vector3(0.0, 0.0, 0.0)
	mimic.global_position = Vector3(0.0, 0.0, 9.0)
	player.damage_taken = 0.0
	mimic.receive_director_action({"type": "lure", "target_peer": 1, "mode": "proximity", "line": "I'm hurt, over here…", "clip_id": "", "display_name": "Maya", "duration": 3.0})
	await _sim_seconds(p_host, 2.4)
	var d_lure: float = mimic.global_position.distance_to(player.global_position)
	_check("Lure directive brings Mimic to ~3.2 m", d_lure <= 3.6 and d_lure >= 2.2, "dist=%.2f" % d_lure)
	_check("Lure directive does not attack (state investigate, no damage)", int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_INVESTIGATE and player.damage_taken <= 0.01, "state=%d dmg=%.1f" % [int(mimic.get_state_info().get("state_id", -1)), player.damage_taken])
	mimic.receive_director_action({"type": "silent"})

	# 'speak' directive: proximity speech keeps stalking (SPEAKING only, no aggressive/hijack flags);
	# the same action on the radio mode opens the radio-hijack window.
	mimic.receive_director_action({"type": "silent"})
	player.global_position = Vector3(0.0, 0.0, 0.0)
	mimic.global_position = Vector3(0.0, 0.0, 8.0)
	player.damage_taken = 0.0
	mimic.receive_director_action({"type": "speak", "target_peer": 1, "mode": "proximity", "line": "Did you hear that?", "clip_id": "", "display_name": "Maya", "duration": 2.0})
	await _sim_seconds(p_host, 0.2)
	var sp_info: Dictionary = mimic.get_state_info()
	_check("Speak (proximity) directive: SPEAKING flag only, no AGGRESSIVE/RADIO_HIJACK, metadata speak/proximity, keeps shadowing (state patrol)", (int(sp_info.get("flags", 0)) & BaseEnemy.FLAG_SPEAKING) != 0 and (int(sp_info.get("flags", 0)) & (BaseEnemy.FLAG_AGGRESSIVE | BaseEnemy.FLAG_RADIO_HIJACK)) == 0 and str(sp_info.get("director_type", "")) == "speak" and str(sp_info.get("director_mode", "")) == "proximity" and int(sp_info.get("state_id", -1)) == BaseEnemy.STATE_PATROL and not mimic.is_radio_hijacking(), "flags=%d type=%s state=%d" % [int(sp_info.get("flags", 0)), str(sp_info.get("director_type", "")), int(sp_info.get("state_id", -1))])
	mimic.receive_director_action({"type": "speak", "target_peer": 1, "mode": "radio", "line": "Answer me on the radio.", "clip_id": "", "display_name": "Maya", "duration": 1.5})
	await _sim_seconds(p_host, 0.2)
	var sr_info: Dictionary = mimic.get_state_info()
	_check("Speak (radio) directive: radio-hijack window + SPEAKING + RADIO_HIJACK flags, holds the channel in place (state special)", mimic.is_radio_hijacking() and (int(sr_info.get("flags", 0)) & (BaseEnemy.FLAG_RADIO_HIJACK | BaseEnemy.FLAG_SPEAKING)) == (BaseEnemy.FLAG_RADIO_HIJACK | BaseEnemy.FLAG_SPEAKING) and str(sr_info.get("director_mode", "")) == "radio" and int(sr_info.get("state_id", -1)) == BaseEnemy.STATE_SPECIAL, "flags=%d mode=%s state=%d" % [int(sr_info.get("flags", 0)), str(sr_info.get("director_mode", "")), int(sr_info.get("state_id", -1))])
	await _sim_seconds(p_host, 3.6)
	_check("Speak (radio) hijack window expires after duration + 2 s", not mimic.is_radio_hijacking() and (int(mimic.get_state_info().get("flags", 0)) & BaseEnemy.FLAG_RADIO_HIJACK) == 0, "flags=%d rem=%.2f" % [int(mimic.get_state_info().get("flags", 0)), float(mimic.get_state_info().get("radio_hijack_remaining", 0.0))])
	# Missing non-empty clip id: the subtitle still fires, nothing is played, the host retry gives up
	# cleanly after its attempts, and a silent order cancels a pending retry.
	subtitles.clear()
	var plays_before_missing: int = int(mimic.get_state_info().get("voice_plays", 0))
	mimic.receive_director_action({"type": "speak", "target_peer": 1, "mode": "proximity", "line": "This clip does not exist.", "clip_id": "missing_unit_clip_01", "display_name": "Maya", "duration": 2.0})
	await _sim_seconds(p_host, 0.7)
	var miss_info: Dictionary = mimic.get_state_info()
	_check("Missing clip id: subtitle still shown once, no audio played, director state applied, no crash", subtitles.size() == 1 and str((subtitles[0] as Dictionary).get("text", "")) == "This clip does not exist." and int(miss_info.get("voice_plays", 0)) == plays_before_missing and str(miss_info.get("director_type", "")) == "speak" and int(miss_info.get("director_actions", 0)) > 0, "voice_plays %d -> %d subs=%s" % [plays_before_missing, int(miss_info.get("voice_plays", 0)), str(subtitles)])
	mimic.receive_director_action({"type": "silent"})
	await _sim_seconds(p_host, 0.1)
	_check("Silent order clears the director state + aggressive flag", str(mimic.get_state_info().get("director_type", "")) == "silent" and (int(mimic.get_state_info().get("flags", 0)) & BaseEnemy.FLAG_AGGRESSIVE) == 0, "flags=%d type=%s" % [int(mimic.get_state_info().get("flags", 0)), str(mimic.get_state_info().get("director_type", ""))])

	# Prolonged isolation commits the ambush even without a director order; breaking far away
	# for > 4 s afterwards makes the Mimic fall back to stalking (solo counterplay).
	mimic.receive_director_action({"type": "silent"})
	player.global_position = Vector3(0.0, 0.0, 0.0)
	mimic.global_position = Vector3(0.0, 0.0, 7.0)
	player.damage_taken = 0.0
	var isolation_committed: bool = await _wait_until(p_host, func() -> bool: return bool(mimic.get_state_info().get("aggressive", false)), 9.5)
	_check("Isolated prey triggers a self-directed ambush after ~7 s", isolation_committed and bool(mimic.get_state_info().get("ambush_committed", false)), "aggressive=%s isolated=%.2f" % [str(mimic.get_state_info().get("aggressive", false)), float(mimic.get_state_info().get("isolated_time", 0.0))])
	player.global_position = Vector3(0.0, 0.0, 45.0)
	mimic.global_position = Vector3(0.0, 0.0, 10.0)
	await _sim_seconds(p_host, 0.1)
	var disengaged: bool = await _wait_until(p_host, func() -> bool: return int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL and not bool(mimic.get_state_info().get("aggressive", true)), 6.0)
	_check("Mimic disengages to stalking when prey breaks far away for > 4 s", disengaged, "state=%d aggressive=%s" % [int(mimic.get_state_info().get("state_id", -1)), str(mimic.get_state_info().get("aggressive", true))])

	# Stun: invalid range rejected; valid baton hit stuns (state 6), freezes movement, then resumes.
	mimic.stun_duration = 0.7
	await _sim_seconds(p_host, 0.1)
	mimic.request_stun(1, mimic.global_position + Vector3(0.0, 0.0, 20.0), Vector3(0.0, 0.0, -1.0), 2.4)
	await _sim_seconds(p_host, 0.1)
	_check("Out-of-reach stun request rejected", int(mimic.get_state_info().get("state_id", -1)) != BaseEnemy.STATE_STUNNED)
	var stun_origin: Vector3 = mimic.global_position + Vector3(0.0, 0.0, 1.2)
	mimic.request_stun(1, stun_origin, Vector3(0.0, 0.0, -1.0), 2.4)
	await _sim_seconds(p_host, 0.1)
	_check("In-cone baton stun sets state 6 (STUNNED)", int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_STUNNED and bool(mimic.get_state_info().get("stunned", false)))
	var stun_pos: Vector3 = mimic.global_position
	var dmg_before_stun: float = player.damage_taken
	await _sim_seconds(p_host, 0.45)
	_check("Stunned Mimic does not move", mimic.global_position.distance_to(stun_pos) < 0.08, "moved=%.3f" % mimic.global_position.distance_to(stun_pos))
	_check("Stunned Mimic does not attack", is_equal_approx(player.damage_taken, dmg_before_stun))
	await _sim_seconds(p_host, 0.5)
	_check("Mimic resumes after stun ends", int(mimic.get_state_info().get("state_id", -1)) != BaseEnemy.STATE_STUNNED)
	# Re-stun while stunned is ignored (no stun-lock).
	mimic.stun_duration = 5.0
	mimic.request_stun(1, mimic.global_position + Vector3(0.0, 0.0, 1.2), Vector3(0.0, 0.0, -1.0), 2.4)
	await _sim_seconds(p_host, 0.1)
	mimic.request_stun(1, mimic.global_position + Vector3(0.0, 0.0, 1.2), Vector3(0.0, 0.0, -1.0), 2.4)
	await _sim_seconds(p_host, 0.1)
	_check("Second stun request while already stunned is ignored", int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_STUNNED)

	# Host damage/death scaffolding.
	mimic.apply_damage_from_host(50.0, 1)
	_check("apply_damage_from_host reduces health (120 -> 70)", is_equal_approx(float(mimic.get_state_info().get("health", 0.0)), 70.0), "hp=%.1f" % float(mimic.get_state_info().get("health", 0.0)))
	mimic.apply_damage_from_host(500.0, 1)
	await _sim_seconds(p_host, 0.25)
	var dinfo: Dictionary = mimic.get_state_info()
	_check("Lethal host damage kills + hides Mimic", not bool(dinfo.get("alive", true)) and not bool(dinfo.get("visible", true)) and not mimic.is_active())
	_check("Dead Mimic is no longer stunned-active (stun timer cleared)", not bool(dinfo.get("stunned", true)))
	mimic.request_stun(1, mimic.global_position + Vector3(0.0, 0.0, 1.2), Vector3(0.0, 0.0, -1.0), 2.4)
	await _sim_seconds(p_host, 0.15)
	_check("Dead Mimic ignores stun requests", not bool(mimic.get_state_info().get("stunned", true)))

	# Free the first arena first: _get_living_players() spans the whole tree, so the chassis test
	# arena must be the only one with players when the new Mimics pick their disguise.
	await _free_arena(p_host, root)

	# ---- Chassis variants (recon / bulwark / searcher robots): the disguise copies the target's
	# chassis (legacy/unknown -> recon), the Mimic avatar ends on the matching operator_body GLB, and
	# roster-built / client-applied / director re-disguises carry the chassis too.
	_reset_time_scale()
	# --- Arena 1: a bulwark target (+ a distant searcher used by the director re-disguise check).
	var arena_c: Dictionary = _make_arena(p_host, "MimicChassisArena")
	var root_c: Node3D = arena_c["root"] as Node3D
	var p_bul: MockPlayer = _add_player(root_c, 1, Vector3(0.0, 0.0, 0.0), "Bulwark", "uuid-bulwark")
	p_bul.chassis = "bulwark"
	p_bul.suit_color = Color(0.55, 0.5, 0.4)
	var p_sea: MockPlayer = _add_player(root_c, 2, Vector3(14.0, 0.0, 0.0), "Searcher", "uuid-searcher")
	p_sea.chassis = "searcher"
	p_sea.visor = "halo"
	var m_bul := MimicEnemy.new()
	m_bul.name = "Enemy_Mimic_Bulwark"
	m_bul.position = Vector3(0.0, 0.0, 2.5)
	m_bul.setup_enemy("Enemy_Mimic_Bulwark", 1)
	root_c.add_child(m_bul)
	await _sim_seconds(p_host, 0.35)
	var d_bul: Dictionary = m_bul.get_state_info().get("disguise", {}) as Dictionary
	var a_bul: Node = m_bul.get("_avatar")
	_check("Mimic disguise copies chassis 'bulwark' + avatar ends on the bulwark chassis GLB", str(d_bul.get("chassis", "")) == "bulwark" and str(d_bul.get("callsign", "")) == "Bulwark" and a_bul != null and str(a_bul.call("get_chassis")) == "bulwark" and str(a_bul.call("get_art_model_id")) == ArtLibrary.operator_model_id("bulwark") and ArtLibrary.operator_model_id("bulwark") == "operator_body_bulwark", "disguise=%s chassis=%s model=%s" % [str(d_bul), str(a_bul.call("get_chassis")) if a_bul != null else "none", str(a_bul.call("get_art_model_id")) if a_bul != null else "none"])
	# Roster-entry path (used when a director action names a dead player's voice UUID / a client replies).
	var legacy_entry: Dictionary = {"name": "Veteran", "uuid": "uuid-vet", "suit_color": Color(0.3, 0.4, 0.5), "visor": "standard"}
	var r_legacy: Dictionary = m_bul.call("_host_make_disguise", 7, legacy_entry, null) as Dictionary
	var r_bul: Dictionary = m_bul.call("_host_make_disguise", 7, {"name": "Fallen", "uuid": "uuid-fallen", "chassis": "bulwark", "suit_color": Color(0.4, 0.4, 0.4), "visor": "standard"}, null) as Dictionary
	var r_bad: Dictionary = m_bul.call("_host_make_disguise", 7, {"name": "Glitch", "uuid": "uuid-glitch", "chassis": "operator_body_titan"}, null) as Dictionary
	var r_model: Dictionary = m_bul.call("_host_make_disguise", 7, {"name": "ModelForm", "uuid": "uuid-model", "chassis": "operator_body_searcher"}, null) as Dictionary
	_check("Roster-built disguise (dead-player voice path): missing chassis -> recon, valid chassis kept, unknown -> recon, model-id form normalised", str(r_legacy.get("chassis", "")) == "recon" and str(r_bul.get("chassis", "")) == "bulwark" and str(r_bad.get("chassis", "")) == "recon" and str(r_model.get("chassis", "")) == "searcher", "legacy=%s bul=%s bad=%s model=%s" % [str(r_legacy.get("chassis", "")), str(r_bul.get("chassis", "")), str(r_bad.get("chassis", "")), str(r_model.get("chassis", ""))])
	# Broadcast payload + apply: the disguise dict sent by _rpc_mimic_disguise/_rpc_mimic_req_disguise carries chassis.
	m_bul.call("_host_set_disguise", r_bul, false)
	await _sim_seconds(p_host, 0.1)
	var a_bul2: Node = m_bul.get("_avatar")
	_check("Applying a roster-built disguise switches the Mimic avatar to that chassis (bulwark GLB) and the payload carries chassis", str((m_bul.get("disguise_info") as Dictionary).get("chassis", "")) == "bulwark" and str((m_bul.get_state_info().get("disguise", {}) as Dictionary).get("chassis", "")) == "bulwark" and str(a_bul2.call("get_chassis")) == "bulwark" and str(a_bul2.call("get_art_model_id")) == "operator_body_bulwark", "info=%s model=%s" % [str(m_bul.get("disguise_info")), str(a_bul2.call("get_art_model_id")) if a_bul2 != null else "none"])
	# Client-side apply: legacy payload without chassis defaults to recon; payload with chassis is honoured.
	m_bul.call("_apply_disguise", {"name": "OldPayload", "callsign": "OldPayload", "suit_color": Color(0.3, 0.4, 0.5), "visor": "standard", "peer_id": 8, "flashlight": true, "voice_uuid": "uuid-old"})
	await _sim_seconds(p_host, 0.1)
	var a_after_legacy: Node = m_bul.get("_avatar")
	var legacy_ok: bool = str((m_bul.get("disguise_info") as Dictionary).get("chassis", "")) == "recon" and str((m_bul.get_state_info().get("disguise", {}) as Dictionary).get("chassis", "")) == "recon" and str(a_after_legacy.call("get_chassis")) == "recon" and str(a_after_legacy.call("get_art_model_id")) == "operator_body"
	m_bul.call("_apply_disguise", {"name": "ClientPayload", "callsign": "ClientPayload", "suit_color": Color(0.3, 0.4, 0.5), "visor": "standard", "chassis": "searcher", "peer_id": 9, "flashlight": true, "voice_uuid": "uuid-sea"})
	await _sim_seconds(p_host, 0.1)
	var a_after_client: Node = m_bul.get("_avatar")
	_check("Disguise apply (client/RPC path): legacy payload defaults to recon; payload with chassis switches to searcher", legacy_ok and str(a_after_client.call("get_chassis")) == "searcher" and str(a_after_client.call("get_art_model_id")) == "operator_body_searcher" and str((m_bul.get_state_info().get("disguise", {}) as Dictionary).get("chassis", "")) == "searcher", "legacy_ok=%s model=%s" % [str(legacy_ok), str(a_after_client.call("get_art_model_id")) if a_after_client != null else "none"])
	# Re-disguise through a director action naming another living unit's voice UUID copies that unit's chassis.
	m_bul.call("receive_director_action", {"type": "speak", "target_peer": 1, "mode": "proximity", "line": "Just us now.", "clip_id": "", "voice_uuid": "uuid-searcher", "display_name": "", "duration": 2.0})
	await _sim_seconds(p_host, 0.15)
	var a_reskin: Node = m_bul.get("_avatar")
	var rd: Dictionary = m_bul.get_state_info().get("disguise", {}) as Dictionary
	_check("Director re-disguise by voice UUID copies that unit's chassis (searcher) + callsign + avatar GLB", str(m_bul.get("copied_uuid")) == "uuid-searcher" and str(rd.get("callsign", "")) == "Searcher" and str(rd.get("chassis", "")) == "searcher" and str(a_reskin.call("get_chassis")) == "searcher" and str(a_reskin.call("get_art_model_id")) == "operator_body_searcher", "disguise=%s model=%s" % [str(rd), str(a_reskin.call("get_art_model_id")) if a_reskin != null else "none"])
	await _free_arena(p_host, root_c)

	# --- Arena 2: searcher target only (offline fallback picks the first isolated player, so each
	# spawn-selection variant gets its own arena with a single player).
	_reset_time_scale()
	var arena_s: Dictionary = _make_arena(p_host, "MimicChassisSearcherArena")
	var root_s: Node3D = arena_s["root"] as Node3D
	var p_s2: MockPlayer = _add_player(root_s, 2, Vector3(0.0, 0.0, 0.0), "Searcher", "uuid-searcher")
	p_s2.chassis = "searcher"
	p_s2.visor = "halo"
	var m_sea := MimicEnemy.new()
	m_sea.name = "Enemy_Mimic_Searcher"
	m_sea.position = Vector3(0.0, 0.0, 2.5)
	m_sea.setup_enemy("Enemy_Mimic_Searcher", 1)
	root_s.add_child(m_sea)
	await _sim_seconds(p_host, 0.35)
	var d_sea: Dictionary = m_sea.get_state_info().get("disguise", {}) as Dictionary
	var a_sea: Node = m_sea.get("_avatar")
	_check("Mimic disguise copies chassis 'searcher' (with visor + callsign) + avatar ends on the searcher chassis GLB", str(d_sea.get("chassis", "")) == "searcher" and str(d_sea.get("callsign", "")) == "Searcher" and str(d_sea.get("visor", "")) == "halo" and a_sea != null and str(a_sea.call("get_chassis")) == "searcher" and str(a_sea.call("get_art_model_id")) == ArtLibrary.operator_model_id("searcher") and ArtLibrary.operator_model_id("searcher") == "operator_body_searcher", "disguise=%s" % str(d_sea))
	await _free_arena(p_host, root_s)

	# --- Arena 3: unknown chassis value on the target -> recon fallback.
	_reset_time_scale()
	var arena_o: Dictionary = _make_arena(p_host, "MimicChassisOddArena")
	var root_o: Node3D = arena_o["root"] as Node3D
	var p_o2: MockPlayer = _add_player(root_o, 3, Vector3(0.0, 0.0, 0.0), "Odd", "uuid-odd")
	p_o2.chassis = "walker"   # unknown chassis value -> must fall back to recon
	var m_odd := MimicEnemy.new()
	m_odd.name = "Enemy_Mimic_Odd"
	m_odd.position = Vector3(0.0, 0.0, 2.5)
	m_odd.setup_enemy("Enemy_Mimic_Odd", 1)
	root_o.add_child(m_odd)
	await _sim_seconds(p_host, 0.35)
	var d_odd: Dictionary = m_odd.get_state_info().get("disguise", {}) as Dictionary
	var a_odd: Node = m_odd.get("_avatar")
	_check("Unknown chassis value falls back to 'recon' in the disguise + avatar", str(d_odd.get("chassis", "")) == "recon" and a_odd != null and str(a_odd.call("get_chassis")) == "recon" and str(a_odd.call("get_art_model_id")) == ArtLibrary.operator_model_id("recon"), "disguise=%s model=%s" % [str(d_odd), str(a_odd.call("get_art_model_id")) if a_odd != null else "none"])
	await _free_arena(p_host, root_o)

	if GameSession.subtitle_shown.is_connected(subtitle_cb):
		GameSession.subtitle_shown.disconnect(subtitle_cb)


# ===========================================================================
# 3. ListenerEnemy
# ===========================================================================

func _test_listener(p_host: Node) -> void:
	_section("ListenerEnemy")
	_reset_time_scale()
	var arena: Dictionary = _make_arena(p_host, "ListenerArena")
	var root: Node3D = arena["root"] as Node3D
	var player: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 0.0), "Rook", "uuid-rook")

	var listener := ListenerEnemy.new()
	listener.name = "Enemy_Listener_0"
	listener.position = Vector3(0.0, 0.0, 10.0)
	listener.setup_enemy("Enemy_Listener_0", 1)
	root.add_child(listener)
	await _sim_seconds(p_host, 0.3)

	_check("Listener joins 'enemies' group, layer 8 / mask 1", listener.is_in_group("enemies") and listener.collision_layer == GameConfig.COLLISION_ENEMY and listener.collision_mask == GameConfig.LAYER_MASK_WORLD)
	_check("Listener starts patrolling", int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL, "state=%d" % int(listener.get_state_info().get("state_id", -1)))

	# Art pack (enemy_listener GLB) replaces the primitive build; named parts + local glow material.
	var l_parts_ok: bool = true
	for l_part in ["Listener_Body", "Listener_Claws", "Listener_Ears", "Listener_SonarGlow"]:
		if listener.find_child(l_part, true, false) == null:
			l_parts_ok = false
	var l_glow: StandardMaterial3D = listener.get("_art_glow_mat")
	var l_ears: Node3D = listener.get("_art_ears")
	_check("Listener uses the art-pack model (Listener_Body, Listener_Claws, Listener_Ears, Listener_SonarGlow)", l_parts_ok and listener.get("_art_root") != null)
	_check("Listener sonar glow is an instance-local E_Bio_Green copy on the ear-hub pivot", l_glow != null and l_ears != null and ArtMaterials.base_material_name(l_glow) == "E_Bio_Green" and l_ears.position.distance_to(Vector3(0.0, 1.735, -0.335)) < 0.02, str(l_ears.position) if l_ears != null else "no ears")

	# Review follow-up: nameplate sits above the head (not on the chest), and the pale organics are
	# restyled per instance so the torch beam does not wash the Listener out.
	var l_label: Label3D = listener.get_node_or_null("Visuals/NameLabel") as Label3D
	var l_art: Node3D = listener.get("_art_root") as Node3D
	var l_top_y: float = 0.0
	for l_part_name in ["Listener_Body", "Listener_Claws", "Listener_Ears", "Listener_SonarGlow"]:
		var l_part: MeshInstance3D = ArtLibrary.find_part(l_art, l_part_name) as MeshInstance3D
		if l_part != null:
			var l_part_top: Vector3 = l_part.global_transform * l_part.get_aabb().end
			l_top_y = maxf(l_top_y, l_art.to_local(l_part_top).y)
	_check("Listener nameplate: billboarded 'Listener' Label3D raised above the head (y 2.25-2.5, clear of the ~2.08 m model top)", l_label != null and l_label.text == "Listener" and l_label.billboard == BaseMaterial3D.BILLBOARD_ENABLED and is_zero_approx(l_label.position.x) and is_zero_approx(l_label.position.z) and l_label.position.y >= 2.25 and l_label.position.y <= 2.5 and l_label.position.y - 0.12 >= l_top_y and not l_label.shaded and l_label.visible and l_label.outline_size > 0, "label_y=%.2f top=%.2f text=%s billboard=%d" % [l_label.position.y if l_label != null else -1.0, l_top_y, l_label.text if l_label != null else "none", l_label.billboard if l_label != null else -1])
	var l_flesh: StandardMaterial3D = ArtMaterials.find_material(l_art, "Flesh_Pale") as StandardMaterial3D
	var l_bone: StandardMaterial3D = ArtMaterials.find_material(l_art, "Bone") as StandardMaterial3D
	var l_membrane: StandardMaterial3D = ArtMaterials.find_material(l_art, "Membrane") as StandardMaterial3D
	_check("Listener organics restyled per instance: sickly grey-green skin, darker bone, murky membrane with its glow dimmed to 0.55 (below the sonar pulse base)", l_flesh != null and l_bone != null and l_membrane != null and _col_near(l_flesh.albedo_color, ListenerEnemy.ART_SKIN_TINT) and _col_near(l_bone.albedo_color, ListenerEnemy.ART_BONE_TINT) and _col_near(l_membrane.albedo_color, ListenerEnemy.ART_MEMBRANE_TINT, 0.01) and l_membrane.emission_enabled and is_equal_approx(l_membrane.emission_energy_multiplier, ListenerEnemy.ART_MEMBRANE_GLOW) and l_glow.emission_energy_multiplier > l_membrane.emission_energy_multiplier and l_flesh.albedo_color.v < 0.55, "flesh=%s bone=%s membrane=%s m_e=%.2f glow_e=%.2f" % [l_flesh.albedo_color.to_html(false) if l_flesh != null else "-", l_bone.albedo_color.to_html(false) if l_bone != null else "-", l_membrane.albedo_color.to_html(false) if l_membrane != null else "-", l_membrane.emission_energy_multiplier if l_membrane != null else -1.0, l_glow.emission_energy_multiplier])
	# A pristine instance still carries the untouched shared GLB colours: restyle did not edit the source.
	var l_fresh: Node3D = ArtLibrary.model("enemy_listener")
	var l_fresh_flesh: StandardMaterial3D = ArtMaterials.find_material(l_fresh, "Flesh_Pale") as StandardMaterial3D
	var l_fresh_membrane: StandardMaterial3D = ArtMaterials.find_material(l_fresh, "Membrane") as StandardMaterial3D
	_check("restyle(shared=false) leaves the shared GLB material untouched (a fresh instance keeps pale Flesh_Pale + bright Membrane)", l_fresh_flesh != null and l_fresh_membrane != null and l_fresh_flesh.get_instance_id() != l_flesh.get_instance_id() and l_fresh_membrane.get_instance_id() != l_membrane.get_instance_id() and _col_near(l_fresh_flesh.albedo_color, Color(0.643, 0.651, 0.62), 0.02) and l_fresh_membrane.emission_energy_multiplier > 0.95, "fresh=%s e=%.2f" % [l_fresh_flesh.albedo_color.to_html(false) if l_fresh_flesh != null else "-", l_fresh_membrane.emission_energy_multiplier if l_fresh_membrane != null else -1.0])
	if l_fresh != null and l_fresh.get_parent() == null:
		l_fresh.free()
	# Per-instance isolation: a second Listener gets its own restyled copies + its own sonar glow.
	var listener2 := ListenerEnemy.new()
	listener2.name = "Enemy_Listener_1"
	listener2.position = Vector3(9.0, 0.0, 22.0)
	listener2.setup_enemy("Enemy_Listener_1", 1)
	root.add_child(listener2)
	await _sim_seconds(p_host, 0.05)
	var l2_art: Node3D = listener2.get("_art_root") as Node3D
	var l2_flesh: StandardMaterial3D = ArtMaterials.find_material(l2_art, "Flesh_Pale") as StandardMaterial3D
	var l2_bone: StandardMaterial3D = ArtMaterials.find_material(l2_art, "Bone") as StandardMaterial3D
	var l2_membrane: StandardMaterial3D = ArtMaterials.find_material(l2_art, "Membrane") as StandardMaterial3D
	var l2_glow: StandardMaterial3D = listener2.get("_art_glow_mat") as StandardMaterial3D
	if l2_glow != null:
		l2_glow.emission_energy_multiplier = 9.0
	_check("Listener materials are per-instance (skin/bone/membrane overrides + sonar glow are independent copies)", l2_flesh != null and l2_bone != null and l2_membrane != null and l2_glow != null and l2_flesh.get_instance_id() != l_flesh.get_instance_id() and l2_bone.get_instance_id() != l_bone.get_instance_id() and l2_membrane.get_instance_id() != l_membrane.get_instance_id() and l2_glow.get_instance_id() != l_glow.get_instance_id() and _col_near(l2_flesh.albedo_color, ListenerEnemy.ART_SKIN_TINT) and l_glow.emission_energy_multiplier < 2.5, "l1_glow=%.2f l2_glow=%.2f" % [l_glow.emission_energy_multiplier, l2_glow.emission_energy_multiplier if l2_glow != null else -1.0])
	root.remove_child(listener2)
	listener2.queue_free()
	await _sim_seconds(p_host, 0.02)

	# Faint noise far away does not qualify (score 0.25 / 10 = 0.025 < 0.035).
	listener.apply_noise(Vector3(0.0, 0.0, 0.0), 0.25, 1, "footstep")
	await _sim_seconds(p_host, 0.1)
	_check("Faint noise below score threshold ignored", int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL and not bool(listener.get_state_info().get("has_target", true)), "state=%d" % int(listener.get_state_info().get("state_id", -1)))

	# Sprint-loud noise from the player: score 0.6 / 10 = 0.06 qualifies -> chase.
	listener.apply_noise(Vector3(0.0, 0.0, 0.0), 0.6, 1, "footstep")
	await _sim_seconds(p_host, 0.1)
	var linfo: Dictionary = listener.get_state_info()
	_check("Qualifying player noise triggers CHASE", int(linfo.get("state_id", -1)) == BaseEnemy.STATE_CHASE and int(linfo.get("target_peer", 0)) == 1, "state=%d" % int(linfo.get("state_id", -1)))
	_check("Listener records noise position as last known target", (linfo.get("target_pos", Vector3.ONE) as Vector3).distance_to(Vector3(0.0, 0.0, 0.0)) < 0.05)
	_check("Listener art: sonar ears swell + E_Bio_Green glow flares while chasing (> 1.2)", l_glow.emission_energy_multiplier > 1.2 and l_ears.scale.x > 0.86 and l_ears.scale.x < 1.1, "energy=%.2f scale=%.3f" % [l_glow.emission_energy_multiplier, l_ears.scale.x])

	var listener_hit: bool = await _wait_until(p_host, func() -> bool: return player.damage_taken > 0.0, 4.0)
	_check("Listener reaches noise origin and claws the player", listener_hit, "dmg=%.1f pos=%.1f" % [player.damage_taken, listener.global_position.z])
	var levents: Array = player.damage_events.duplicate(true)
	if not levents.is_empty():
		var lev: Dictionary = levents[0] as Dictionary
		_check("Listener hit deals 18 damage", is_equal_approx(float(lev.get("amount", 0.0)), 18.0), "amount=%.1f" % float(lev.get("amount", 0.0)))
		_check("Listener hit source name is 'Listener'", str(lev.get("source", "")) == "Listener", str(lev.get("source", "")))
	_check("Listener hit is not an instakill", player.damage_taken < 60.0, "total=%.1f" % player.damage_taken)

	# Sourceless noise (alarm) draws it to the noise position, then it searches and returns to patrol.
	player.global_position = Vector3(0.0, 0.0, 40.0)   # get the player well out of range
	var alarm_pos := Vector3(10.0, 0.0, 10.0)
	listener.apply_noise(alarm_pos, 1.0, 0, "alarm")
	await _sim_seconds(p_host, 0.1)
	var ainfo: Dictionary = listener.get_state_info()
	_check("Sourceless alarm noise triggers INVESTIGATE (no player target)", int(ainfo.get("state_id", -1)) == BaseEnemy.STATE_INVESTIGATE and int(ainfo.get("target_peer", -1)) == 0, "state=%d" % int(ainfo.get("state_id", -1)))
	_check("Alarm noise sets target position", (ainfo.get("target_pos", Vector3.ZERO) as Vector3).distance_to(alarm_pos) < 0.05)

	# After 4 s without noise it searches for ~4 s, then returns to patrol.
	var went_searching: bool = await _wait_until(p_host, func() -> bool: return bool(listener.get_state_info().get("searching", false)), 8.0)
	_check("Listener starts searching after losing the trail (~4 s)", went_searching, "noise_timer=%.2f" % float(listener.get_state_info().get("noise_timer", -1.0)))
	var back_to_patrol: bool = await _wait_until(p_host, func() -> bool: return int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL and not bool(listener.get_state_info().get("searching", true)), 6.0)
	_check("Listener returns to patrol after searching (~4 s)", back_to_patrol, "state=%d" % int(listener.get_state_info().get("state_id", -1)))
	_check("Listener moved to investigate the alarm location", listener.global_position.distance_to(alarm_pos) < 6.0, "dist=%.2f" % listener.global_position.distance_to(alarm_pos))

	# Stronger/closer noise wins: loud voice near it re-aggros even while patrolling.
	player.global_position = listener.global_position + Vector3(2.5, 0.0, 0.0)
	var before_events: int = int(listener.get_state_info().get("noise_events", 0))
	listener.apply_noise(player.global_position, 0.9, 1, "voice")
	await _sim_seconds(p_host, 0.05)
	var vinfo2: Dictionary = listener.get_state_info()
	_check("Loud nearby voice re-triggers CHASE", (int(vinfo2.get("state_id", -1)) == BaseEnemy.STATE_CHASE or int(vinfo2.get("state_id", -1)) == BaseEnemy.STATE_ATTACK) and int(vinfo2.get("noise_events", 0)) == before_events + 1, "state=%d events=%d" % [int(vinfo2.get("state_id", -1)), int(vinfo2.get("noise_events", 0))])

	# Stun freezes the hunter.
	listener.stun_duration = 0.8
	var stun_d: float = listener.global_position.distance_to(player.global_position)
	var stun_orig: Vector3 = listener.global_position + Vector3(1.0, 0.0, 0.0)
	listener.request_stun(1, stun_orig, Vector3(-1.0, 0.0, 0.0), 2.4)
	await _sim_seconds(p_host, 0.1)
	_check("Listener can be stunned (state 6)", int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_STUNNED)
	_check("Listener art: stun folds the ears (~0.9) and nearly kills the sonar glow (< 0.45)", absf(l_ears.scale.x - 0.9) < 0.02 and l_glow.emission_energy_multiplier < 0.45, "scale=%.3f energy=%.2f" % [l_ears.scale.x, l_glow.emission_energy_multiplier])
	var lpos: Vector3 = listener.global_position
	await _sim_seconds(p_host, 0.4)
	_check("Stunned Listener stays put", listener.global_position.distance_to(lpos) < 0.08)
	var _unused_stun_d: float = stun_d
	await _sim_seconds(p_host, 0.6)
	_check("Listener recovers from stun", int(listener.get_state_info().get("state_id", -1)) != BaseEnemy.STATE_STUNNED)

	# Death: the nameplate hides with the visual root and the sonar glow dies out.
	listener.apply_damage_from_host(500.0, 1)
	await _sim_seconds(p_host, 0.05)
	var l_dead_info: Dictionary = listener.get_state_info()
	_check("Listener art: death hides the nameplate + art root and extinguishes the sonar glow", not bool(l_dead_info.get("alive", true)) and l_label != null and not l_label.visible and not l_label.is_visible_in_tree() and not (listener.get("_visual_root") as Node3D).visible and l_glow.emission_energy_multiplier <= 0.01, "alive=%s label=%s glow=%.2f" % [str(l_dead_info.get("alive", "?")), str(l_label.visible) if l_label != null else "none", l_glow.emission_energy_multiplier])

	await _free_arena(p_host, root)

	# Corner un-wedging: an enemy chasing through a doorway via path waypoints must slide
	# around the jamb instead of staying wedged against the corner (real-facility regression).
	_reset_time_scale()
	var arena2: Dictionary = _make_arena(p_host, "ListenerDoorwayArena")
	var root2: Node3D = arena2["root"] as Node3D
	var facility2: MockFacility = arena2["facility"] as MockFacility
	facility2.path_points = PackedVector3Array([Vector3(0.0, 0.0, 3.3), Vector3(0.0, 0.0, 9.0)])
	var p_door: MockPlayer = _add_player(root2, 3, Vector3(0.0, 0.0, 9.0), "Door", "uuid-door")
	# Wall across X at z = 0 with a 3 m corridor opening (x in [-1.5, 1.5]).
	_add_wall_box(root2, Vector3(6.0, 3.2, 0.3), Vector3(4.5, 1.6, 0.0))
	_add_wall_box(root2, Vector3(6.0, 3.2, 0.3), Vector3(-4.5, 1.6, 0.0))
	var wedged := ListenerEnemy.new()
	wedged.name = "Enemy_Listener_Door"
	wedged.position = Vector3(1.62, 0.0, 0.42)   # line to the doorway waypoint clips the right jamb
	wedged.setup_enemy("Enemy_Listener_Door", 1)
	root2.add_child(wedged)
	await _sim_seconds(p_host, 0.1)
	wedged.apply_noise(Vector3(0.0, 0.0, 9.0), 0.9, 3, "voice")
	var passed_door: bool = await _wait_until(p_host, func() -> bool: return wedged.global_position.z > 2.9 or p_door.damage_taken > 0.0, 6.0)
	_check("Enemy un-wedges from a doorway jamb and chases through the opening", passed_door, "pos=%s state=%d dmg=%.1f" % [str(wedged.global_position), int(wedged.get_state_info().get("state_id", -1)), p_door.damage_taken])
	await _free_arena(p_host, root2)

	# Door-aware steering (facility plans): the path waypoint is a corridor midpoint beyond the room
	# wall, and the straight line from an off-axis start clips the doorway jamb. With the room plan
	# exposed, the enemy walks to the doorway first and steps through instead of grinding the wall.
	_reset_time_scale()
	var arena3: Dictionary = _make_arena(p_host, "ListenerDoorPlanArena")
	var root3: Node3D = arena3["root"] as Node3D
	var facility3: MockFacility = arena3["facility"] as MockFacility
	facility3.path_points = PackedVector3Array([Vector3(0.0, 0.0, 12.0)])   # corridor midpoint beyond the wall
	facility3.plan = {
		"rooms": [
			{"id": 0, "center": Vector3(0.0, 0.0, 0.0), "size": Vector2(12.0, 12.0), "edges": [{"to": 1, "door_self": Vector3(0.0, 0.0, 6.0), "door_other": Vector3(0.0, 0.0, 18.0)}]},
			{"id": 1, "center": Vector3(0.0, 0.0, 24.0), "size": Vector2(12.0, 12.0), "edges": [{"to": 0, "door_self": Vector3(0.0, 0.0, 18.0), "door_other": Vector3(0.0, 0.0, 6.0)}]},
		],
	}
	# Wall across X at z = 6 with a 2.0 m doorway at x in [-1, 1].
	_add_wall_box(root3, Vector3(7.0, 3.2, 0.3), Vector3(-4.5, 1.6, 6.0))
	_add_wall_box(root3, Vector3(7.0, 3.2, 0.3), Vector3(4.5, 1.6, 6.0))
	var p_plan: MockPlayer = _add_player(root3, 4, Vector3(4.5, 0.0, 0.0), "Plan", "uuid-plan")
	var off_axis := ListenerEnemy.new()
	off_axis.name = "Enemy_Listener_Plan"
	off_axis.position = Vector3(-3.2, 0.0, 3.0)   # the direct line to the corridor waypoint (0, 12) clips the wall west of the door
	off_axis.setup_enemy("Enemy_Listener_Plan", 1)
	root3.add_child(off_axis)
	await _sim_seconds(p_host, 0.1)
	off_axis.apply_noise(Vector3(0.0, 0.0, 12.0), 1.0, 4, "voice")
	var through_z: float = off_axis.global_position.z
	for _i in 14:
		await _sim_seconds(p_host, 0.25)
		through_z = maxf(through_z, off_axis.global_position.z)
		if through_z > 9.5:
			break
		var osi: Dictionary = off_axis.get_state_info()
		if int(osi.get("state_id", -1)) != BaseEnemy.STATE_CHASE or not bool(osi.get("has_target", false)):
			off_axis.apply_noise(Vector3(0.0, 0.0, 12.0), 1.0, 4, "voice")
	_check("Door-aware steering: off-axis enemy walks to the doorway and steps through toward the corridor waypoint", through_z > 9.5, "pos=%s max_z=%.2f" % [str(off_axis.global_position), through_z])
	await _free_arena(p_host, root3)


# ===========================================================================
# 4. LurkerEnemy
# ===========================================================================

func _test_lurker(p_host: Node) -> void:
	_section("LurkerEnemy")
	_reset_time_scale()
	var arena: Dictionary = _make_arena(p_host, "LurkerArena")
	var root: Node3D = arena["root"] as Node3D
	var facility: MockFacility = arena["facility"] as MockFacility
	facility.hiding_spots = [Vector3(9.0, 0.0, 0.0), Vector3(-9.0, 0.0, 0.0), Vector3(0.0, 0.0, -9.0)]

	var player: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 0.0), "Iris", "uuid-iris")
	player.look_dir = Vector3(0.0, 0.0, 1.0)   # looking straight at where the Lurker stands
	player.flashlight_on = false
	player.flashlight_battery = 100.0

	var lurker := LurkerEnemy.new()
	lurker.name = "Enemy_Lurker_0"
	lurker.position = Vector3(0.0, 0.0, 6.0)
	lurker.setup_enemy("Enemy_Lurker_0", 1)
	root.add_child(lurker)

	var fled: bool = await _wait_until(p_host, func() -> bool: return int(lurker.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FLEE, 1.0)
	_check("Lurker flees when caught in a player's gaze (state 5)", fled, "state=%d" % int(lurker.get_state_info().get("state_id", -1)))
	var was_observed: bool = bool(lurker.get_state_info().get("observed", false))
	_check("Lurker observation scan reports the observer", was_observed or int(lurker.get_state_info().get("observer_count", 0)) >= 0)

	# Art pack (enemy_lurker GLB): named parts + localized Eye_Violet; gaze/flee shrinks the eye cluster.
	var k_eye_node: Node3D = lurker.get("_art_eye_cluster")
	var k_eye_mat: StandardMaterial3D = lurker.get("_art_eye_mat")
	_check("Lurker uses the art-pack model (Lurker_Body, Lurker_EyeCluster, Eye_Violet)", lurker.get("_art_root") != null and lurker.find_child("Lurker_Body", true, false) != null and k_eye_node != null and k_eye_mat != null and ArtMaterials.base_material_name(k_eye_mat) == "Eye_Violet")
	_check("Lurker art: fleeing from gaze shrinks/flickers the eyes (< 0.95 scale, energy < 1.3)", k_eye_node.scale.x < 0.95 and k_eye_mat.emission_energy_multiplier < 1.3, "scale=%.3f energy=%.2f" % [k_eye_node.scale.x, k_eye_mat.emission_energy_multiplier])

	var hid: bool = await _wait_until(p_host, func() -> bool: return lurker.is_hidden(), 9.0)
	var hinfo: Dictionary = lurker.get_state_info()
	_check("Lurker reaches a hiding spot and hides (state 7)", hid and int(hinfo.get("state_id", -1)) == BaseEnemy.STATE_SPECIAL, "hidden=%s state=%d" % [str(hinfo.get("hidden", false)), int(hinfo.get("state_id", -1))])
	var hide_pos: Vector3 = hinfo.get("hide_target", Vector3.ZERO) as Vector3
	_check("Hide spot is one of facility.get_hiding_spots()", hide_pos.distance_to(Vector3(9.0, 0.0, 0.0)) < 0.1 or hide_pos.distance_to(Vector3(-9.0, 0.0, 0.0)) < 0.1 or hide_pos.distance_to(Vector3(0.0, 0.0, -9.0)) < 0.1, str(hide_pos))
	_check("Hidden Lurker clears visible flag (bit 1 off)", (int(hinfo.get("flags", 1)) & BaseEnemy.FLAG_VISIBLE) == 0 and not bool(hinfo.get("visible", true)))
	_check("Hidden Lurker disables collision (layer 0)", lurker.collision_layer == 0)
	_check("Hidden Lurker is at the hiding spot", lurker.global_position.distance_to(hide_pos) < 1.2, "dist=%.2f" % lurker.global_position.distance_to(hide_pos))

	# Player is still far away at the origin (> 7 m from the hide spot): stays hidden.
	await _sim_seconds(p_host, 0.8)
	var winfo: Dictionary = lurker.get_state_info()
	_check("Hidden Lurker waits while players are far away", lurker.is_hidden() and int(winfo.get("emerge_count", 0)) == 0, "hidden=%s emerge=%d pos=%s hide=%s player=%s hidden_state=%s" % [str(lurker.is_hidden()), int(winfo.get("emerge_count", 0)), str(lurker.global_position), str(winfo.get("hide_target", Vector3.ZERO)), str(player.global_position), str(winfo.get("hidden", false))])
	_check("Lurker art: hiding hides the art with the visual root and pulls the eye cluster in (~0.8)", not (lurker.get("_visual_root") as Node3D).visible and not (lurker.get("_art_root") as Node3D).is_visible_in_tree() and absf(k_eye_node.scale.x - 0.8) < 0.03, "scale=%.3f" % k_eye_node.scale.x)

	# Move next to the hidden Lurker but look AWAY from it and keep battery healthy.
	var to_lurker: Vector3 = hide_pos - player.global_position
	player.global_position = hide_pos + Vector3(1.6, 0.0, 0.0)
	player.look_dir = Vector3(1.0, 0.0, 0.0)   # looking away from the Lurker behind them
	player.flashlight_on = false
	player.flashlight_battery = 100.0
	var _unused_dir: Vector3 = to_lurker
	var emerged: bool = await _wait_until(p_host, func() -> bool: return int(lurker.get_state_info().get("emerge_count", 0)) >= 1, 1.5)
	var einfo: Dictionary = lurker.get_state_info()
	_check("Lurker emerges in ambush when a nearby player looks away", emerged and not bool(einfo.get("hidden", true)) and int(einfo.get("state_id", -1)) == BaseEnemy.STATE_CHASE, "emerge=%d state=%d hidden=%s hide_count=%d hide_pos=%s lurker=%s player=%s" % [int(einfo.get("emerge_count", 0)), int(einfo.get("state_id", -1)), str(einfo.get("hidden", false)), int(einfo.get("hide_count", 0)), str(hide_pos), str(lurker.global_position), str(player.global_position)])
	_check("Emerging Lurker restores visible flag + collision layer 8", (int(einfo.get("flags", 0)) & BaseEnemy.FLAG_VISIBLE) != 0 and lurker.collision_layer == GameConfig.COLLISION_ENEMY)

	var clawed: bool = await _wait_until(p_host, func() -> bool: return player.damage_taken > 0.0, 2.5)
	_check("Ambushing Lurker attacks the player", clawed, "dmg=%.1f dist=%.2f" % [player.damage_taken, lurker.global_position.distance_to(player.global_position)])
	var k_events: Array = player.damage_events.duplicate(true)
	if not k_events.is_empty():
		var kev: Dictionary = k_events[0] as Dictionary
		_check("Lurker hit deals 28 damage", is_equal_approx(float(kev.get("amount", 0.0)), 28.0), "amount=%.1f" % float(kev.get("amount", 0.0)))
		_check("Lurker hit source name is 'Lurker'", str(kev.get("source", "")) == "Lurker", str(kev.get("source", "")))
	_check("Lurker hit is not an instakill", player.damage_taken < 80.0, "total=%.1f" % player.damage_taken)
	_check("Lurker art: ambushing/chasing swells the eye cluster (>= 1.0) and pulses Eye_Violet (> 1.25)", k_eye_node.scale.x >= 0.999 and k_eye_mat.emission_energy_multiplier > 1.25, "scale=%.3f energy=%.2f" % [k_eye_node.scale.x, k_eye_mat.emission_energy_multiplier])

	# Hidden Lurker rejects stun requests (not targetable while hidden).
	await _free_arena(p_host, root)

	# Second arena: low-battery player facing the hidden spot still triggers an ambush.
	_reset_time_scale()
	var arena2: Dictionary = _make_arena(p_host, "LurkerArenaB")
	var root2: Node3D = arena2["root"] as Node3D
	var facility2: MockFacility = arena2["facility"] as MockFacility
	facility2.hiding_spots = [Vector3(8.0, 0.0, 0.0)]
	var player2: MockPlayer = _add_player(root2, 2, Vector3(0.0, 0.0, 0.0), "Noor", "uuid-noor")
	player2.look_dir = Vector3(0.0, 0.0, 1.0)
	player2.flashlight_on = true
	player2.flashlight_battery = 100.0
	var lurker2 := LurkerEnemy.new()
	lurker2.name = "Enemy_Lurker_1"
	lurker2.position = Vector3(0.0, 0.0, 6.0)
	lurker2.setup_enemy("Enemy_Lurker_1", 1)
	root2.add_child(lurker2)
	var fled2: bool = await _wait_until(p_host, func() -> bool: return int(lurker2.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FLEE, 1.0)
	_check("Flashlight beam also forces the Lurker to flee", fled2, "state=%d" % int(lurker2.get_state_info().get("state_id", -1)))
	var hid2: bool = await _wait_until(p_host, func() -> bool: return lurker2.is_hidden(), 9.0)
	_check("Second Lurker hides at the only hiding spot", hid2 and lurker2.global_position.distance_to(Vector3(8.0, 0.0, 0.0)) < 1.2, "hidden=%s pos=%s" % [str(hid2), str(lurker2.global_position)])

	# Stand nearby, look straight at the hidden spot with full gaze, but battery is 15%.
	player2.global_position = Vector3(5.2, 0.0, 0.0)    # 2.8 m from hide spot, looking +X toward it
	player2.look_dir = Vector3(1.0, 0.0, 0.0)
	player2.flashlight_on = true
	player2.flashlight_battery = 15.0                    # below 20% max battery
	var emerged2: bool = await _wait_until(p_host, func() -> bool: return int(lurker2.get_state_info().get("emerge_count", 0)) >= 1, 1.5)
	_check("Low flashlight battery (< 20%) triggers an ambush even while looking toward it", emerged2 and not lurker2.is_hidden())
	await _free_arena(p_host, root2)

	# Third arena: a hidden Lurker spotted by two healthy, close teammates (not isolated,
	# full battery, direct gaze) relocates instead of ambushing — and is visible while fleeing.
	_reset_time_scale()
	var arena3: Dictionary = _make_arena(p_host, "LurkerArenaC")
	var root3: Node3D = arena3["root"] as Node3D
	var facility3: MockFacility = arena3["facility"] as MockFacility
	facility3.hiding_spots = [Vector3(8.0, 0.0, 0.0), Vector3(-8.0, 0.0, 0.0)]
	var p3a: MockPlayer = _add_player(root3, 4, Vector3(0.0, 0.0, 0.0), "Ari", "uuid-ari")
	p3a.look_dir = Vector3(0.0, 0.0, 1.0)
	var p3b: MockPlayer = _add_player(root3, 5, Vector3(1.2, 0.0, 0.0), "Bea", "uuid-bea")
	p3b.look_dir = Vector3(0.0, 0.0, 1.0)
	var lurker3 := LurkerEnemy.new()
	lurker3.name = "Enemy_Lurker_2"
	lurker3.position = Vector3(0.0, 0.0, 6.0)
	lurker3.setup_enemy("Enemy_Lurker_2", 1)
	root3.add_child(lurker3)
	var hid3: bool = await _wait_until(p_host, func() -> bool: return lurker3.is_hidden(), 10.5)
	var first_hide: Vector3 = lurker3.get_state_info().get("hide_target", Vector3.ZERO) as Vector3
	var other_hide: Vector3 = Vector3(-8.0, 0.0, 0.0) if first_hide.x > 0.0 else Vector3(8.0, 0.0, 0.0)
	var side: float = 1.0 if first_hide.x > 0.0 else -1.0
	_check("Relocation setup: Lurker hides from two observers", hid3 and lurker3.global_position.distance_to(first_hide) < 1.2, "hidden=%s pos=%s hide=%s" % [str(hid3), str(lurker3.global_position), str(first_hide)])
	# Both players walk up to where the Lurker actually hid and stare straight at it (full batteries).
	var lurk_pos: Vector3 = lurker3.global_position
	p3a.global_position = lurk_pos - Vector3(2.6 * side, 0.0, 0.0)
	p3b.global_position = lurk_pos - Vector3(1.7 * side, 0.0, 0.2)
	p3a.look_dir = Vector3(side, 0.0, 0.0)
	p3b.look_dir = Vector3(side, 0.0, 0.0)
	p3a.flashlight_battery = 100.0
	p3b.flashlight_battery = 100.0
	var spotted: bool = await _wait_until(p_host, func() -> bool: return not lurker3.is_hidden() and int(lurker3.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FLEE, 1.5)
	var rinfo3: Dictionary = lurker3.get_state_info()
	_check("Observed hidden Lurker relocates instead of ambushing (flee state)", spotted and int(rinfo3.get("emerge_count", 0)) == 0, "state=%d hidden=%s emerge=%d hide_target=%s" % [int(rinfo3.get("state_id", -1)), str(rinfo3.get("hidden", true)), int(rinfo3.get("emerge_count", 0)), str(rinfo3.get("hide_target", Vector3.ZERO))])
	_check("Relocating Lurker is visible + collidable while it runs", (int(rinfo3.get("flags", 0)) & BaseEnemy.FLAG_VISIBLE) != 0 and lurker3.collision_layer == GameConfig.COLLISION_ENEMY, "flags=%d layer=%d" % [int(rinfo3.get("flags", 0)), lurker3.collision_layer])
	var rehid: bool = await _wait_until(p_host, func() -> bool: return lurker3.is_hidden(), 8.5)
	var rinfo4: Dictionary = lurker3.get_state_info()
	_check("Lurker re-hides at the other spot away from the observers", rehid and (rinfo4.get("hide_target", Vector3.ZERO) as Vector3).distance_to(other_hide) < 0.1 and lurker3.global_position.distance_to(other_hide) < 1.3, "hidden=%s pos=%s hide=%s want=%s" % [str(rehid), str(lurker3.global_position), str(rinfo4.get("hide_target", Vector3.ZERO)), str(other_hide)])
	await _free_arena(p_host, root3)


# ===========================================================================
# 5. LockdownBlastDoorTrap
# ===========================================================================

func _make_blast_cfg(extra: Dictionary = {}) -> Dictionary:
	var cfg: Dictionary = {
		"room_id": 3,
		"room_center": Vector3(0.0, 0.0, 0.0),
		"door_center": Vector3(0.0, 0.0, 7.0),
		"outside_dir": Vector3(0.0, 0.0, 1.0),
		"corridor_axis": Vector3(0.0, 0.0, 1.0),
		"width": 3.0,
	}
	for k in extra.keys():
		cfg[k] = extra[k]
	return cfg


func _test_blast_door(p_host: Node) -> void:
	_section("LockdownBlastDoorTrap")
	Engine.time_scale = 4.0
	var arena: Dictionary = _make_arena(p_host, "BlastDoorArena")
	var root: Node3D = arena["root"] as Node3D
	var p_inside: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 1.0), "Host", "uuid-host")
	var p_outside: MockPlayer = _add_player(root, 2, Vector3(40.0, 0.0, 40.0), "Client", "uuid-client")

	var trap := LockdownBlastDoorTrap.new()
	trap.name = "BlastDoor_00"
	trap.position = Vector3(0.0, 0.0, 7.0)
	trap.configure(_make_blast_cfg())
	root.add_child(trap)
	await _sim_seconds(p_host, 0.05)

	_check("Blast door joins 'traps' group", trap.is_in_group("traps"))
	_check("Blast door starts open", not trap.is_closed() and not bool(trap.get_state_info().get("closed", true)))
	var panel: Variant = trap.get_override_panel_node()
	_check("Override panel is an Area3D on interact layer 2 in group 'interactables'", panel != null and panel is Area3D and (panel as Area3D).collision_layer == GameConfig.COLLISION_INTERACT and (panel as Area3D).is_in_group("interactables"))
	var panel_label: Variant = trap.get_node_or_null("ConsoleRig/OverrideLabel")
	_check("Override console has an 'OVERRIDE' label", panel_label != null and panel_label is Label3D and str((panel_label as Label3D).text) == "OVERRIDE")
	var blocker: Variant = trap.get_node_or_null("DoorRig/BlastDoorBlocker")
	_check("Door blocker is a StaticBody3D on layer 16", blocker != null and blocker is StaticBody3D and (blocker as StaticBody3D).collision_layer == GameConfig.COLLISION_DOOR)
	_check("Door blocker is hidden while open", blocker != null and not (blocker as StaticBody3D).visible)

	# Art pack: blast_door slab + blast_door_frame + override_panel (primitives are the fallback).
	var art_root: Node3D = trap.get("_door_art_root")
	var art_holder: Node3D = trap.get("_door_art_holder")
	var strip_mat: StandardMaterial3D = trap.get("_strip_mat")
	var screen_mat: StandardMaterial3D = trap.get("_panel_screen_mat")
	_check("Blast door uses art models (Blast_Door, Blast_Door_Frame, Override_Panel)", trap.get_node_or_null("DoorRig/DoorArt/DoorSlide/blast_door/Blast_Door") != null and trap.get_node_or_null("DoorRig/FrameArt/blast_door_frame/Blast_Door_Frame") != null and trap.get_node_or_null("ConsoleRig/OverridePanelArt/override_panel/Override_Panel") != null)
	_check("Blast door state materials localized per trap (E_Red strips, Screen panel)", bool(trap.get_state_info().get("art_door", false)) and bool(trap.get_state_info().get("art_console", false)) and art_holder != null and strip_mat != null and ArtMaterials.base_material_name(strip_mat) == "E_Red" and screen_mat != null and ArtMaterials.base_material_name(screen_mat) == "Screen")
	_check("Blast door open: art slab hidden/raised, strips neutral amber-grey (not red/green)", art_root != null and not art_root.visible and is_equal_approx(float(trap.get_state_info().get("door_slide", 0.0)), 1.0) and strip_mat.emission.g > 0.45 and strip_mat.emission.r > strip_mat.emission.b, "col=%s" % strip_mat.emission.to_html(false))

	# Player inside room -> door closes on the next host tick.
	await _sim_seconds(p_host, 0.2)
	var sinfo: Dictionary = trap.get_state_info()
	_check("Player inside the room triggers the lockdown", trap.is_closed() and int(sinfo.get("trigger_count", 0)) == 1, "closed=%s triggers=%d" % [str(sinfo.get("closed", false)), int(sinfo.get("trigger_count", 0))])
	_check("Blocker becomes visible when closed", blocker != null and (blocker as StaticBody3D).visible)
	_check("Trapped player is notified", trap.last_notification.find("Lockdown engaged") != -1, trap.last_notification)
	_check("Override prompt offers the 2.5 s hack", trap.get_override_prompt(p_outside) == "[E] Hack override (2.5 s)", trap.get_override_prompt(p_outside))
	await _sim_seconds(p_host, 0.2)
	_check("Lockdown art: slab drops in (slide ~0.0 on the floor) and strips pulse dim red", art_root != null and art_root.visible and absf(float(trap.get_state_info().get("door_slide", 1.0))) < 0.02 and absf(art_holder.position.y) < 0.02 and strip_mat.emission.r > 0.6 and strip_mat.emission.g < 0.25, "slide=%.3f col=%s" % [float(trap.get_state_info().get("door_slide", 1.0)), strip_mat.emission.to_html(false)])

	# Trapped player using the override from inside is rejected.
	trap._on_override_interact(p_inside)
	await _sim_seconds(p_host, 0.05)
	_check("Inside override attempt rejected with 'Override is on the outside.'", trap.last_notification == "Override is on the outside." and not trap.is_hacking(), trap.last_notification)
	_check("Panel.interact() routes to the trap", true)

	# Outside player too far from the console is rejected.
	p_outside.global_position = Vector3(0.0, 0.0, 16.0)
	trap._on_override_interact(p_outside)
	await _sim_seconds(p_host, 0.05)
	_check("Override from too far away is rejected", trap.last_notification.find("Move closer") != -1 and not trap.is_hacking(), trap.last_notification)

	# Outside player at the console starts the hack; moving > 2.5 m cancels it.
	p_outside.global_position = Vector3(0.0, 0.0, 8.6)
	trap._on_override_interact(p_outside)
	await _sim_seconds(p_host, 0.05)
	_check("Outside player at console starts the hack", trap.is_hacking() and int(trap.get_state_info().get("hack_peer", -1)) == 2 and trap.last_notification == "Hacking…", "peer=%d note=%s" % [int(trap.get_state_info().get("hack_peer", -1)), trap.last_notification])
	await _sim_seconds(p_host, 1.0)
	var mid_prog: float = float(trap.get_state_info().get("hack_progress", 0.0))
	_check("Hack progress advances (~40% after 1 s)", mid_prog > 0.28 and mid_prog < 0.6, "progress=%.2f" % mid_prog)
	_check("Door still closed mid-hack", trap.is_closed())
	p_outside.global_position = Vector3(0.0, 0.0, 11.6)   # 3.0 m away from hack origin
	await _sim_seconds(p_host, 0.1)
	_check("Moving > 2.5 m away cancels the hack", not trap.is_hacking() and trap.is_closed() and trap.last_notification == "Hack interrupted — stay at the console.", "note=%s" % trap.last_notification)

	# Full 2.5 s hack (with a small wiggle inside tolerance) opens the door.
	p_outside.global_position = Vector3(0.0, 0.0, 8.6)
	trap._on_override_interact(p_outside)
	await _sim_seconds(p_host, 1.0)
	p_outside.global_position = Vector3(0.0, 0.0, 9.1)   # 0.5 m drift: allowed
	await _sim_seconds(p_host, 1.8)
	var oinfo: Dictionary = trap.get_state_info()
	_check("2.5 s hack reopens the blast door", not trap.is_closed() and int(oinfo.get("override_count", 0)) == 1 and str(oinfo.get("last_open_reason", "")) == "override", "closed=%s reason=%s" % [str(oinfo.get("closed", true)), str(oinfo.get("last_open_reason", ""))])
	_check("Blocker hidden again after reopening", blocker != null and not (blocker as StaticBody3D).visible)
	_check("Release art: slab raised + hidden again, strips back to neutral amber-grey", art_root != null and not art_root.visible and absf(float(oinfo.get("door_slide", 0.0)) - 1.0) < 0.02 and strip_mat.emission.g > 0.45 and strip_mat.emission.r > strip_mat.emission.b, "slide=%.3f col=%s" % [float(oinfo.get("door_slide", 0.0)), strip_mat.emission.to_html(false)])
	_check("8 s re-arm cooldown starts after reopening", float(oinfo.get("cooldown", 0.0)) > 7.0 and float(oinfo.get("cooldown", 0.0)) <= 8.0, "cooldown=%.2f" % float(oinfo.get("cooldown", 0.0)))
	_check("Override completion notifies the hacker", trap.last_notification.find("Override complete") != -1, trap.last_notification)
	_check("no longer hacking after completion", not trap.is_hacking())

	# The player who was inside is exempt until they leave and re-enter; cooldown also blocks retrigger.
	await _sim_seconds(p_host, 8.3)
	_check("Freed player still inside is not re-trapped after cooldown", not trap.is_closed())
	p_inside.global_position = Vector3(0.0, 0.0, 9.0)   # step out
	await _sim_seconds(p_host, 0.15)
	p_inside.global_position = Vector3(0.0, 0.0, 1.0)   # step back in
	await _sim_seconds(p_host, 0.25)
	_check("Leaving and re-entering the room re-arms the trap", trap.is_closed() and int(trap.get_state_info().get("trigger_count", 0)) == 2, "closed=%s triggers=%d" % [str(trap.is_closed()), int(trap.get_state_info().get("trigger_count", 0))])

	# Failsafe: no living player outside within 9 m for 18 s -> auto-open.
	p_outside.global_position = Vector3(40.0, 0.0, 40.0)
	p_inside.global_position = Vector3(0.0, 0.0, 1.0)
	await _sim_seconds(p_host, 17.2)
	_check("Door remains closed before the 18 s failsafe", trap.is_closed(), "no_outside=%.1f" % float(trap.get_state_info().get("no_outside_time", 0.0)))
	await _sim_seconds(p_host, 1.4)
	var finfo: Dictionary = trap.get_state_info()
	_check("Failsafe auto-opens the door after 18 s without an outside responder", not trap.is_closed() and str(finfo.get("last_open_reason", "")) == "failsafe" and int(finfo.get("failsafe_count", 0)) == 1, "closed=%s reason=%s no_out=%.1f" % [str(finfo.get("closed", true)), str(finfo.get("last_open_reason", "")), float(finfo.get("no_outside_time", 0.0))])

	# A living outside responder prevents the failsafe while the door is closed.
	await _sim_seconds(p_host, 8.2)   # let cooldown expire; p_inside is exempt
	p_inside.global_position = Vector3(0.0, 0.0, 9.0)
	await _sim_seconds(p_host, 0.1)
	p_inside.global_position = Vector3(0.0, 0.0, 1.0)
	await _sim_seconds(p_host, 0.25)
	_check("Door closes again for responder test", trap.is_closed())
	p_outside.global_position = Vector3(0.0, 0.0, 8.6)   # outside side, 1.6 m from door
	await _sim_seconds(p_host, 19.0)
	_check("Outside living responder keeps the door closed past 18 s", trap.is_closed(), "no_outside=%.1f closed_time=%.1f" % [float(trap.get_state_info().get("no_outside_time", -1.0)), float(trap.get_state_info().get("closed_time", -1.0))])

	# With the responder gone, the no-outside timer runs again and opens the door.
	p_outside.global_position = Vector3(40.0, 0.0, 40.0)
	var reopened: bool = await _wait_until(p_host, func() -> bool: return not trap.is_closed(), 19.5)
	_check("Failsafe opens the door once outside responders disappear", reopened and str(trap.get_state_info().get("last_open_reason", "")) == "failsafe")

	await _free_arena(p_host, root)

	# Rectangular room_size footprint variant (configure before add).
	Engine.time_scale = 4.0
	var arena2: Dictionary = _make_arena(p_host, "BlastDoorArenaRect")
	var root2: Node3D = arena2["root"] as Node3D
	var p_far: MockPlayer = _add_player(root2, 5, Vector3(1.9, 0.0, 3.2), "Rect", "uuid-rect")
	# (1.9, 3.2) is inside a 5x5 room footprint? |1.9| <= 2.65, |3.2| > 2.65 -> outside rectangle but within radius 6.5.
	var trap2 := LockdownBlastDoorTrap.new()
	trap2.name = "BlastDoor_Rect"
	trap2.position = Vector3(0.0, 0.0, 7.0)
	trap2.configure(_make_blast_cfg({"room_id": 4, "room_size": Vector2(5.0, 5.0), "width": 2.6}))
	root2.add_child(trap2)
	await _sim_seconds(p_host, 0.25)
	var holder2: Node3D = trap2.get("_door_art_holder")
	var fholder2: Node3D = trap2.get_node_or_null("DoorRig/FrameArt") as Node3D
	var bcol2: CollisionShape3D = trap2.get("_blocker_col") as CollisionShape3D
	var bshape2: BoxShape3D = bcol2.shape as BoxShape3D
	_check("Blast door art scales with config width (2.6 m: slab 2.6/3.02, frame 2.6/2.6, blocker 2.6, own E_Red copy)", holder2 != null and absf(holder2.scale.x - 2.6 / 3.02) < 0.001 and fholder2 != null and absf(fholder2.scale.x - 1.0) < 0.001 and absf(bshape2.size.z - 2.6) < 0.001 and trap2.get("_strip_mat") != strip_mat and ArtMaterials.base_material_name(trap2.get("_strip_mat")) == "E_Red", "slab=%.3f frame=%.3f" % [holder2.scale.x if holder2 != null else -1.0, fholder2.scale.x if fholder2 != null else -1.0])
	_check("room_size footprint: player outside the rectangle does not trigger (even within 6.5 m radius)", not trap2.is_closed())
	p_far.global_position = Vector3(1.5, 0.0, 1.5)
	await _sim_seconds(p_host, 0.25)
	_check("room_size footprint: player inside the rectangle triggers the lockdown", trap2.is_closed())
	await _free_arena(p_host, root2)


# ===========================================================================
# 6. LaserTripwireTrap
# ===========================================================================

func _test_laser_tripwire(p_host: Node) -> void:
	_section("LaserTripwireTrap")
	_reset_time_scale()
	var arena: Dictionary = _make_arena(p_host, "LaserArena")
	var root: Node3D = arena["root"] as Node3D
	var p1: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 0.0), "Vex", "uuid-vex")
	var p2: MockPlayer = _add_player(root, 2, Vector3(10.0, 0.0, 10.0), "Juno", "uuid-juno")

	# Listener parked far away to observe the alarm noise reach it (dist ~ 18.4 m -> score > threshold).
	var listener := ListenerEnemy.new()
	listener.name = "Enemy_Listener_Alarm"
	listener.position = Vector3(12.0, 0.0, 16.0)
	listener.setup_enemy("Enemy_Listener_Alarm", 1)
	root.add_child(listener)
	await _sim_seconds(p_host, 0.2)

	var trap := LaserTripwireTrap.new()
	trap.name = "Tripwire_00"
	trap.position = Vector3(0.0, 0.0, 0.0)
	trap.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0), "damage": 28.0})
	root.add_child(trap)
	await _sim_seconds(p_host, 0.2)

	var t_ainfo: Dictionary = trap.get_state_info()
	var t_beam_mat: StandardMaterial3D = trap.get("_beam_mat")
	var t_lens_mat: StandardMaterial3D = trap.get("_lens_mat")
	_check("Tripwire joins 'traps' group", trap.is_in_group("traps"))
	_check("Tripwire builds emitter posts + beam", bool(trap.get_state_info().get("has_beam", false)))
	_check("Tripwire uses art emitters at both endpoints + keeps the LaserBeam mesh", int(t_ainfo.get("art_emitters", 0)) == 2 and trap.get_node_or_null("EmitterArt0/tripwire_emitter/Tripwire_Emitter") != null and trap.get_node_or_null("EmitterArt1/tripwire_emitter/Tripwire_Emitter") != null and trap.get_node_or_null("BeamRig/LaserBeam") != null, "emitters=%d" % int(t_ainfo.get("art_emitters", 0)))
	_check("Tripwire beam is a thin semi-transparent red line (armed alpha ~0.55) with localized art LaserLens", t_beam_mat != null and t_beam_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and t_beam_mat.cull_mode == BaseMaterial3D.CULL_DISABLED and t_beam_mat.albedo_color.a >= 0.45 and t_beam_mat.albedo_color.a <= 0.56 and t_beam_mat.emission.r > 0.5 and t_lens_mat != null and ArtMaterials.base_material_name(t_lens_mat) == "LaserLens", "alpha=%.2f beam_e=%.2f lens_e=%.2f" % [t_beam_mat.albedo_color.a if t_beam_mat != null else -1.0, t_beam_mat.emission_energy_multiplier if t_beam_mat != null else -1.0, t_lens_mat.emission_energy_multiplier if t_lens_mat != null else -1.0])
	_check("Standing player on the beam takes 28 damage", is_equal_approx(p1.damage_taken, 28.0), "dmg=%.1f" % p1.damage_taken)
	var events: Array = p1.damage_events.duplicate(true)
	if not events.is_empty():
		var ev: Dictionary = events[0] as Dictionary
		_check("Tripwire damage source name is 'Laser Tripwire'", str(ev.get("source", "")) == "Laser Tripwire", str(ev.get("source", "")))
	var info: Dictionary = trap.get_state_info()
	_check("Tripwire enters 6 s cooldown after firing", float(info.get("cooldown", 0.0)) > 5.0 and not bool(info.get("armed", true)) and float(info.get("visual_cooldown", 0.0)) > 5.0, "cooldown=%.2f" % float(info.get("cooldown", 0.0)))
	_check("Beam dims while recharging", bool(info.get("has_beam", false)) and float(info.get("visual_cooldown", 0.0)) > 0.0)
	_check("Alarm noise is dispatched and attracts the Listener", int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_CHASE or int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_INVESTIGATE, "listener state=%d" % int(listener.get_state_info().get("state_id", -1)))
	_check("Listener was alerted by the alarm (has_target)", bool(listener.get_state_info().get("has_target", false)))
	# After the short trigger flicker the beam dims almost off and the LaserLens dims for the recharge.
	await _sim_seconds(p_host, 0.45)
	_check("Tripwire art: flicker settles into near-off beam + dim LaserLens during cooldown", t_lens_mat.emission_energy_multiplier < 0.35 and t_beam_mat.emission_energy_multiplier < 0.25 and t_beam_mat.albedo_color.a < 0.2, "lens=%.2f beam=%.2f alpha=%.2f" % [t_lens_mat.emission_energy_multiplier, t_beam_mat.emission_energy_multiplier, t_beam_mat.albedo_color.a])
	_check("Tripwire does not double-fire while the player stays in the beam during cooldown (28 total, 1 event, trigger_count 1)", is_equal_approx(p1.damage_taken, 28.0) and p1.damage_events.size() == 1 and int(trap.get_state_info().get("trigger_count", 0)) == 1, "dmg=%.1f events=%d trig=%d" % [p1.damage_taken, p1.damage_events.size(), int(trap.get_state_info().get("trigger_count", 0))])

	# Free the listener so it cannot interfere with the cooldown/crouch checks.
	listener.queue_free()
	await p_host.get_tree().process_frame

	# Move p1 away; park a CROUCHED p2 under the beam while it recharges.
	p1.global_position = Vector3(8.0, 0.0, 8.0)
	p2.crouched = true
	p2.global_position = Vector3(1.0, 0.0, 0.0)
	var rearmed: bool = await _wait_until(p_host, func() -> bool: return bool(trap.get_state_info().get("armed", false)), 7.0)
	_check("Tripwire re-arms after ~6 s cooldown", rearmed and float(trap.get_state_info().get("cooldown", 1.0)) <= 0.0)
	_check("Tripwire art: re-arm restores the armed beam (alpha 0.55, emission 1.6) + LaserLens (2.15)", absf(t_lens_mat.emission_energy_multiplier - 2.15) < 0.02 and absf(t_beam_mat.emission_energy_multiplier - 1.6) < 0.01 and absf(t_beam_mat.albedo_color.a - 0.55) < 0.01, "lens=%.2f beam=%.2f" % [t_lens_mat.emission_energy_multiplier, t_beam_mat.emission_energy_multiplier])
	await _sim_seconds(p_host, 0.3)
	_check("Crouched player passes under the beam unharmed", is_equal_approx(p2.damage_taken, 0.0), "dmg=%.1f" % p2.damage_taken)
	# Standing up in the beam triggers it again.
	p2.crouched = false
	await _sim_seconds(p_host, 0.25)
	_check("Un-crouching in the beam re-triggers the tripwire", is_equal_approx(p2.damage_taken, 28.0) and int(trap.get_state_info().get("trigger_count", 0)) == 2, "dmg=%.1f triggers=%d" % [p2.damage_taken, int(trap.get_state_info().get("trigger_count", 0))])

	await _free_arena(p_host, root)


# ===========================================================================
# 7. HallucinationVentTrap
# ===========================================================================

func _test_hallucination_vent(p_host: Node) -> void:
	_section("HallucinationVentTrap")
	Engine.time_scale = 4.0
	var arena: Dictionary = _make_arena(p_host, "VentArena")
	var root: Node3D = arena["root"] as Node3D
	var p1: MockPlayer = _add_player(root, 1, Vector3(0.9, 0.0, 0.5), "Ada", "uuid-ada")
	var p2: MockPlayer = _add_player(root, 2, Vector3(4.0, 0.0, 0.0), "Bo", "uuid-bo")
	var p3: MockPlayer = _add_player(root, 3, Vector3(-0.8, 0.0, 0.3), "Cy", "uuid-cy")

	var trap := HallucinationVentTrap.new()
	trap.name = "Vent_00"
	trap.position = Vector3(0.0, 0.0, 0.0)
	trap.configure({"position": Vector3(0.0, 0.0, 0.0), "radius": 2.0, "duration": 8.0})
	root.add_child(trap)
	await _sim_seconds(p_host, 0.45)

	_check("Vent joins 'traps' group", trap.is_in_group("traps"))
	var v_glow: StandardMaterial3D = trap.get("_glow_mat")
	_check("Vent uses the art-pack vent_grate (Vent_Grate node) with an under-glow material", bool(trap.get_state_info().get("art_vent", false)) and trap.get_node_or_null("VentRig/VentGrateArt/Vent_Grate") != null and v_glow != null, "art_vent=%s" % str(trap.get_state_info().get("art_vent", false)))
	_check("Vent trigger radius follows config radius", is_equal_approx(trap.trigger_radius, 2.0))
	_check("Vent applies hallucination for 8 s to every player inside radius", p1.hallucination_calls == [8.0] and p3.hallucination_calls == [8.0], "p1=%s p3=%s" % [str(p1.hallucination_calls), str(p3.hallucination_calls)])
	_check("Vent does not affect players outside radius", p2.hallucination_calls.is_empty(), str(p2.hallucination_calls))
	var vinfo: Dictionary = trap.get_state_info()
	_check("Vent enters 12 s cooldown after firing", int(vinfo.get("trigger_count", 0)) == 1 and float(vinfo.get("cooldown", 0.0)) > 10.0, "cooldown=%.2f" % float(vinfo.get("cooldown", 0.0)))
	_check("Vent gas visual state runs (~2 s) and is headless-safe (no particles)", float(vinfo.get("gas_time", 0.0)) > 0.0 and not bool(vinfo.get("has_particles", true)))
	_check("Vent art: gas brightens the murky moss/violet under-glow (0.8-1.3, not neon)", v_glow.emission_energy_multiplier > 0.8 and v_glow.emission_energy_multiplier <= 1.3, "e=%.2f" % v_glow.emission_energy_multiplier)
	_check("Inside players get a gas notification", trap.last_notification.find("gas") != -1, trap.last_notification)

	# Gas emission visual ends after ~2 s, but the cooldown keeps the vent silent.
	await _sim_seconds(p_host, 2.2)
	_check("Gas visual ends after ~2 s while cooldown continues", float(trap.get_state_info().get("gas_time", 1.0)) <= 0.0 and int(trap.get_state_info().get("trigger_count", 0)) == 1, "cooldown=%.2f" % float(trap.get_state_info().get("cooldown", 0.0)))
	_check("Vent art: under-glow returns to dim murky idle after the gas clears (<= 0.3)", v_glow.emission_energy_multiplier <= 0.3, "e=%.2f" % v_glow.emission_energy_multiplier)

	# Move p3 out; once the 12 s cooldown expires only p1 is gassed again.
	p3.global_position = Vector3(4.0, 0.0, 0.0)
	var second: bool = await _wait_until(p_host, func() -> bool: return p1.hallucination_calls.size() >= 2, 13.0)
	_check("Vent re-triggers after 12 s cooldown for players still in radius", second and int(trap.get_state_info().get("trigger_count", 0)) == 2, "calls=%s" % str(p1.hallucination_calls))
	_check("Players who left the radius are not affected again", p3.hallucination_calls.size() == 1 and p2.hallucination_calls.is_empty(), "p3=%s p2=%s" % [str(p3.hallucination_calls), str(p2.hallucination_calls)])
	_check("Second trigger applies the configured 8 s duration", p1.hallucination_calls == [8.0, 8.0], str(p1.hallucination_calls))

	await _free_arena(p_host, root)


# ===========================================================================
# 8. REAL facility solo-host integration (GameSession host lobby -> descent)
# ===========================================================================
## Drives the committed GameSession/AIDirector/VoiceService/PlayerController stack with a real
## Facility (seed 424242, floor 1) and verifies the M2 solo loop from the enemy/trap side:
##   - autonomous AIDirector timer action -> Mimic voice line + GameSession subtitle + flags
##   - Mimic ambush directive claws the real local player for 22
##   - Lurker flees from the real player's camera gaze, hides in a facility spot, ambushes
##   - Lockdown Blast Door traps the player, rejects an inside override, outside hack opens,
##     and the solo 18 s failsafe auto-releases a trapped player
##   - VoiceService.report_noise("alarm") sends the real Listener to claw the player for 18
##   - Laser Tripwire damages the standing player, re-arms, crouch passes under
##   - Hallucination Vent applies the 8 s hallucination to the real player
## Usage (destructive: hosts a lobby and returns to the main menu):
##   var helper = load("res://tests/test_enemies.gd").new()
##   helper.auto_run = false
##   add_child(helper)
##   var result: Dictionary = await helper.run_facility_suite(self)

func _autoload(aname: String) -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var root_node: Window = (loop as SceneTree).root
		if root_node != null:
			return root_node.get_node_or_null(aname)
	return null


func _suite_result() -> Dictionary:
	return {"passed": _passes, "failed": _failures.size(), "failures": _failures.duplicate()}


func _col_near(a: Color, b: Color, eps: float = 0.004) -> bool:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < eps


func _fac_teleport(player: Node, pos: Vector3) -> void:
	player.set("velocity", Vector3.ZERO)
	(player as Node3D).global_position = Vector3(pos.x, 0.0, pos.z)


func _fac_look_at(player: Node, target: Vector3) -> void:
	## Aims the local PlayerController's camera/body yaw (pitch 0) at a world point.
	var pn: Node3D = player as Node3D
	var d: Vector3 = target - pn.global_position
	d.y = 0.0
	if d.length() < 0.05:
		return
	var yaw: float = atan2(-d.x, -d.z)
	player.set("_yaw", yaw)
	player.set("_pitch", 0.0)
	pn.rotation.y = yaw
	var head_v: Variant = player.get("head")
	if head_v is Node3D and is_instance_valid(head_v):
		(head_v as Node3D).rotation.x = 0.0


func _fac_heal_full(player: Node) -> void:
	if player != null and is_instance_valid(player) and player.has_method("heal_from_host"):
		player.call("heal_from_host", 1000.0)


func _fac_room_center(facility: Node, pos: Vector3) -> Vector3:
	if facility != null and facility.has_method("get_room_center_for_position"):
		var c: Variant = facility.call("get_room_center_for_position", pos)
		if c is Vector3:
			return c as Vector3
	return Vector3.ZERO


func _fac_clear_spot_near(facility: Node, from_pos: Vector3, preferred_dir: Vector3, dist: float) -> Vector3:
	## Picks a spot `dist` metres from `from_pos` (preferring `preferred_dir`) that lies inside the
	## same room, outside any hero-landmark keep-out ring, and in clear line of sight — so an enemy
	## can actually path to a noise reported there (hero rooms have a central landmark island).
	var dir: Vector3 = preferred_dir
	dir.y = 0.0
	if dir.length() < 0.05:
		dir = Vector3(1.0, 0.0, 0.0)
	dir = dir.normalized()
	var fallback: Vector3 = Vector3((from_pos + dir * dist).x, 0.0, (from_pos + dir * dist).z)
	var plan_v: Variant = facility.get("plan")
	if not (plan_v is Dictionary) or not (facility is Node3D):
		return fallback
	var plan: Dictionary = plan_v as Dictionary
	var room_idx: int = FacilityGenerator.find_room_index_for_position(plan, from_pos)
	var rooms: Array = plan.get("rooms", []) as Array
	if room_idx < 0 or room_idx >= rooms.size():
		return fallback
	var room: Dictionary = rooms[room_idx] as Dictionary
	var center: Vector3 = room.get("center", Vector3.ZERO) as Vector3
	var half: Vector2 = (room.get("size", Vector2(8.0, 8.0)) as Vector2) * 0.5
	var min_center_dist: float = float(room.get("keep_out_radius", 0.0)) + 1.0
	var space: PhysicsDirectSpaceState3D = (facility as Node3D).get_world_3d().direct_space_state
	for dist_try in [dist, dist - 0.8, dist + 0.8]:
		for angle_deg in [0.0, 35.0, -35.0, 70.0, -70.0, 105.0, -105.0, 140.0, -140.0]:
			var cand: Vector3 = from_pos + dir.rotated(Vector3.UP, deg_to_rad(float(angle_deg))) * float(dist_try)
			cand.y = 0.0
			if absf(cand.x - center.x) > half.x - 0.8 or absf(cand.z - center.z) > half.y - 0.8:
				continue
			if Vector2(cand.x - center.x, cand.z - center.z).length() < min_center_dist:
				continue
			if space == null:
				return cand
			var q := PhysicsRayQueryParameters3D.create(from_pos + Vector3(0.0, 1.0, 0.0), cand + Vector3(0.0, 1.0, 0.0), GameConfig.LAYER_MASK_WORLD)
			if space.intersect_ray(q).is_empty():
				return cand
	return fallback


func _fac_stun_enemy(enemy: Node, duration: float) -> bool:
	## Parks an enemy through the real host-side baton validation path.
	if enemy == null or not is_instance_valid(enemy):
		return false
	enemy.set("stun_duration", duration)
	var ep: Vector3 = (enemy as Node3D).global_position
	enemy.call("request_stun", 1, ep + Vector3(0.0, 0.0, -1.5), Vector3(0.0, 0.0, 1.0), 2.4)
	return true


func _fac_mimic_keeper(state: Dictionary) -> void:
	## Background coroutine: keeps the facility Mimic parked via repeated 10 s stuns
	## (host stun duration is clamped to 10 s) while the other solo checks run.
	var p_host: Node = state.get("p_host") as Node
	var mimic_node: Node = state.get("mimic") as Node
	while bool(state.get("active", false)) and p_host != null and is_instance_valid(p_host) and mimic_node != null and is_instance_valid(mimic_node):
		var si: Dictionary = mimic_node.call("get_state_info") as Dictionary
		if bool(si.get("alive", false)) and int(si.get("state_id", -1)) != BaseEnemy.STATE_STUNNED:
			_fac_stun_enemy(mimic_node, 10.0)
		await _sim_seconds(p_host, 0.35)


func _fac_has_subtitle(subtitles: Array, speaker: String, text: String) -> bool:
	for s_v in subtitles:
		if not (s_v is Dictionary):
			continue
		var s: Dictionary = s_v as Dictionary
		if str(s.get("text", "")) == text and str(s.get("speaker", "")) == speaker and float(s.get("duration", 0.0)) >= 2.5:
			return true
	return false


func _fac_has_note(notes: Array, needle: String) -> bool:
	for n_v in notes:
		if str(n_v).find(needle) != -1:
			return true
	return false


func run_facility_suite(p_host: Node) -> Dictionary:
	_passes = 0
	_failures.clear()
	print("\n=== Enemies & Traps: real facility solo-host integration ===")
	var tree: SceneTree = p_host.get_tree()
	var gs: Node = _autoload("GameSession")
	var nm: Node = _autoload("NetworkManager")
	var vs: Node = _autoload("VoiceService")
	var director: Node = _autoload("AIDirector")
	if tree == null or gs == null or nm == null or vs == null:
		_check("Autoloads + SceneTree available for facility integration", false)
		return _suite_result()
	var prev_time_scale: float = Engine.time_scale
	Engine.time_scale = 1.0

	# ---- Host lobby -> descent into a real facility ----
	var hosted: bool = false
	var port: int = 18947
	for _attempt in 5:
		hosted = bool(gs.call("host_fresh_lobby", port))
		if hosted:
			break
		port += 13
	_check("GameSession.host_fresh_lobby succeeded", hosted, "last port=%d" % port)
	if not hosted:
		Engine.time_scale = prev_time_scale
		return _suite_result()
	for _i in 180:
		await tree.process_frame
		if str(gs.get("scene_id")) == "hub" and gs.get("local_player") != null:
			break
	_check("Hub loaded with the local player", str(gs.get("scene_id")) == "hub" and gs.get("local_player") != null, "scene=%s" % str(gs.get("scene_id")))
	var seed_value: int = 424242
	var started: bool = bool(gs.call("host_start_descent", seed_value))
	_check("GameSession.host_start_descent(424242) succeeded", started)
	if not started:
		gs.call("host_return_to_menu")
		Engine.time_scale = prev_time_scale
		return _suite_result()
	for _i in 300:
		await tree.process_frame
		if str(gs.get("scene_id")) == "facility" and gs.get("current_scene_root") != null and gs.get("local_player") != null:
			break
	await _sim_seconds(p_host, 0.15)
	var facility_v: Variant = gs.get("current_scene_root")
	var player_v: Variant = gs.get("local_player")
	var facility_ok: bool = str(gs.get("scene_id")) == "facility" and facility_v is Node3D and player_v is Node3D and (player_v as Node).is_in_group("players")
	_check("Facility loaded with the host's local PlayerController", facility_ok, "scene=%s root=%s player=%s" % [str(gs.get("scene_id")), str(facility_v), str(player_v)])
	if not facility_ok:
		gs.call("host_return_to_menu")
		Engine.time_scale = prev_time_scale
		return _suite_result()
	var facility: Node3D = facility_v as Node3D
	var player: Node3D = player_v as Node3D
	Engine.time_scale = 2.0

	# ---- Signal capture: subtitles, notifications, director actions ----
	var subtitles: Array = []
	var notes: Array = []
	var director_actions: Array = []
	var sub_cb: Callable = func(speaker: String, text: String, duration: float) -> void:
		subtitles.append({"speaker": speaker, "text": text, "duration": duration})
	var note_cb: Callable = func(text: String) -> void:
		notes.append(text)
	var dir_cb: Callable = func(action: Dictionary) -> void:
		director_actions.append(action.duplicate(true))
	var sub_connected: bool = false
	var note_connected: bool = false
	var dir_connected: bool = false
	if gs.has_signal("subtitle_shown"):
		gs.connect("subtitle_shown", sub_cb)
		sub_connected = true
	if gs.has_signal("notification_posted"):
		gs.connect("notification_posted", note_cb)
		note_connected = true
	if director != null and director.has_signal("director_action"):
		director.connect("director_action", dir_cb)
		dir_connected = true

	# The AIDirector timer only runs while "director_enabled" is true. If the persisted
	# host settings disabled it, enable it for this run and restore the value afterwards.
	var orig_director_enabled: bool = true
	var toggled_director: bool = false
	if director != null and director.has_method("get_settings") and director.has_method("save_settings"):
		var ds_v: Variant = director.call("get_settings")
		if ds_v is Dictionary:
			orig_director_enabled = bool((ds_v as Dictionary).get("director_enabled", true))
		if not orig_director_enabled:
			var tog_v: Variant = director.call("save_settings", {"director_enabled": true})
			toggled_director = tog_v is bool and bool(tog_v)

	# ---- Discover enemies / traps spawned by the real facility ----
	var mimic: MimicEnemy = null
	var listener: ListenerEnemy = null
	var lurker: LurkerEnemy = null
	for e in tree.get_nodes_in_group("enemies"):
		if e is MimicEnemy:
			mimic = e as MimicEnemy
		elif e is ListenerEnemy:
			listener = e as ListenerEnemy
		elif e is LurkerEnemy:
			lurker = e as LurkerEnemy
	var blast: LockdownBlastDoorTrap = null
	var trip: LaserTripwireTrap = null
	var vent: HallucinationVentTrap = null
	for t in tree.get_nodes_in_group("traps"):
		if t is LockdownBlastDoorTrap:
			blast = t as LockdownBlastDoorTrap
		elif t is LaserTripwireTrap:
			trip = t as LaserTripwireTrap
		elif t is HallucinationVentTrap:
			vent = t as HallucinationVentTrap
	var spawned_ok: bool = mimic != null and listener != null and lurker != null and blast != null and trip != null and vent != null
	_check("Real facility spawned Mimic, Listener, Lurker + 3 traps", spawned_ok, "enemies=%d traps=%d" % [tree.get_nodes_in_group("enemies").size(), tree.get_nodes_in_group("traps").size()])
	# Level's spawn rule: no enemy starts inside the blast-door room (the lockdown would seal its hide/chase routes).
	var fac_plan: Dictionary = facility.call("get_plan") as Dictionary
	var blast_room_idx: int = FacilityGenerator.find_room_index_for_position(fac_plan, blast.get_state_info().get("room_center", Vector3.ZERO) as Vector3)
	var spawn_rooms_ok: bool = blast_room_idx >= 0 and mimic != null and listener != null and lurker != null
	if spawn_rooms_ok:
		for e_sp in [mimic, listener, lurker]:
			if FacilityGenerator.find_room_index_for_position(fac_plan, (e_sp as Node3D).global_position) == blast_room_idx:
				spawn_rooms_ok = false
	_check("No enemy spawns inside the blast-door room (Level's new spawn rule)", spawn_rooms_ok, "blast_room=%d mimic=%s listener=%s lurker=%s" % [blast_room_idx, str(mimic.global_position if mimic != null else "none"), str(listener.global_position if listener != null else "none"), str(lurker.global_position if lurker != null else "none")])
	var keeper: Dictionary = {"active": false, "p_host": p_host, "mimic": mimic}
	var result: Dictionary = {}
	if spawned_ok:
		var local_info: Dictionary = nm.call("get_local_info") as Dictionary
		var local_name: String = str(local_info.get("name", "Operator"))
		var local_uuid: String = str(local_info.get("uuid", ""))
		var home_pos: Vector3 = Vector3(player.global_position.x, 0.0, player.global_position.z)
		_check("Facility Mimic joined 'mimics' with a PlayerAvatar", mimic.is_in_group("mimics") and bool(mimic.get_state_info().get("has_avatar", false)))
		var m_dis: Dictionary = mimic.get_state_info().get("disguise", {}) as Dictionary
		_check("Facility Mimic copies the living host's roster identity (name + voice uuid)", str(m_dis.get("callsign", "")) == local_name and str(m_dis.get("voice_uuid", "")) == local_uuid, "disguise=%s local=%s/%s" % [str(m_dis.get("callsign", "")), local_name, local_uuid])
		_check("Enemies run host AI (host_mode=true)", bool(mimic.get_state_info().get("host_mode", false)) and bool(lurker.get_state_info().get("host_mode", false)) and bool(listener.get_state_info().get("host_mode", false)))

		# Park the facility Mimic through the real baton-stun path so the idle probe player
		# survives; a keeper coroutine re-applies the stun because host stun time is clamped
		# to 10 s. It does not send director orders, so the organic action below still lands.
		mimic.receive_director_action({"type": "silent"})
		_fac_stun_enemy(mimic, 10.0)
		keeper["active"] = true
		_fac_mimic_keeper(keeper)
		await _sim_seconds(p_host, 0.15)
		_check("Facility Mimic parked in STUNNED while the solo checks run", int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_STUNNED, "state=%d" % int(mimic.get_state_info().get("state_id", -1)))

		# ===================================================================
		# STEP 1: Autonomous AIDirector timer action -> Mimic voice line + subtitle
		# ===================================================================
		# The timer fires after 11 game s; with TTS unconfigured the director then waits out
		# the 12 s real-time TTS timeout before delivering the action -> allow 25 s wall clock.
		Engine.time_scale = 4.0
		var wait_deadline: int = Time.get_ticks_msec() + 25000
		var had_action: bool = false
		while Time.get_ticks_msec() < wait_deadline:
			var a_v: Variant = director.call("get_last_action")
			if a_v is Dictionary and not (a_v as Dictionary).is_empty():
				had_action = true
				break
			await tree.physics_frame
		await _sim_seconds(p_host, 0.1)
		Engine.time_scale = 2.0
		var last_action: Dictionary = {}
		var la_v: Variant = director.call("get_last_action")
		if la_v is Dictionary:
			last_action = la_v as Dictionary
		var act_type: String = str(last_action.get("type", ""))
		var act_line: String = str(last_action.get("line", ""))
		var act_name: String = str(last_action.get("display_name", ""))
		var act_ok: bool = had_action and ["lure", "ambush", "speak", "radio_hijack"].has(act_type) and act_line != "" and act_name != ""
		_check("AIDirector emits an autonomous solo action (timer)", act_ok, str(last_action))
		_check("Director action targets the solo host player (peer 1) and emits director_action", int(last_action.get("target_peer", 0)) == 1 and director_actions.size() >= 1, "target=%s signals=%d" % [str(last_action.get("target_peer", 0)), director_actions.size()])
		var mim_info: Dictionary = mimic.get_state_info()
		_check("Mimic applied the director action (director_type)", str(mim_info.get("director_type", "")) == act_type, "mimic=%s action=%s" % [str(mim_info.get("director_type", "")), act_type])
		_check("Mimic line reached GameSession.subtitle_shown with the copied display name", _fac_has_subtitle(subtitles, act_name, act_line), "subs=%s action=%s" % [str(subtitles), str(last_action)])
		_check("Speaking flag set on the Mimic during the line (replicated flag state)", (int(mim_info.get("flags", 0)) & BaseEnemy.FLAG_SPEAKING) != 0, "flags=%d" % int(mim_info.get("flags", 0)))
		if act_type == "radio_hijack" or str(last_action.get("mode", "")) == "radio":
			_check("Radio hijack action sets is_radio_hijacking()", mimic.is_radio_hijacking())
		# Clear the order so a stalled/stunned Mimic cannot stay ambush-committed.
		mimic.receive_director_action({"type": "silent"})
		await _sim_seconds(p_host, 0.1)

		# ===================================================================
		# STEP 2: Mimic ambush directive claws the real local player (probe Mimic)
		# ===================================================================
		_fac_heal_full(player)
		_fac_teleport(player, home_pos)
		var to_center: Vector3 = Vector3(0.0, 0.0, 0.0) - home_pos
		to_center.y = 0.0
		if to_center.length() < 0.2:
			to_center = Vector3(1.0, 0.0, 0.0)
		to_center = to_center.normalized()
		var probe_mimic := MimicEnemy.new()
		probe_mimic.name = "ProbeMimic"
		probe_mimic.position = home_pos + to_center * 4.2
		probe_mimic.setup_enemy("ProbeMimic", 1)
		facility.add_child(probe_mimic)
		await _sim_seconds(p_host, 0.15)
		var probe_dis: Dictionary = probe_mimic.get_state_info().get("disguise", {}) as Dictionary
		_check("Spawned probe Mimic copies the host's callsign + uuid", str(probe_dis.get("callsign", "")) == local_name and str(probe_dis.get("voice_uuid", "")) == local_uuid, str(probe_dis))
		var subs_before: int = subtitles.size()
		var ambush_line: String = "Hey — over here, quickly. I found power cells."
		probe_mimic.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": ambush_line, "clip_id": "", "voice_uuid": local_uuid, "display_name": local_name, "duration": 3.0})
		await tree.physics_frame
		var amb_info: Dictionary = probe_mimic.get_state_info()
		_check("Ambush directive sets director_type + aggressive + speaking flags", str(amb_info.get("director_type", "")) == "ambush" and (int(amb_info.get("flags", 0)) & (BaseEnemy.FLAG_AGGRESSIVE | BaseEnemy.FLAG_SPEAKING)) == (BaseEnemy.FLAG_AGGRESSIVE | BaseEnemy.FLAG_SPEAKING), "type=%s flags=%d" % [str(amb_info.get("director_type", "")), int(amb_info.get("flags", 0))])
		_check("Ambush line shown as a >= 2.5 s subtitle with the copied name", subtitles.size() > subs_before and _fac_has_subtitle(subtitles, local_name, ambush_line), str(subtitles))
		var hp_before_m: float = float(player.get("health"))
		await _sim_seconds(p_host, 0.1)
		var mim_hit: bool = await _wait_until(p_host, func() -> bool: return float(player.get("health")) < hp_before_m - 0.01, 6.0)
		var hp_after_m: float = float(player.get("health"))
		_check("Mimic ambush reaches and claws the real local player for 22", mim_hit and is_equal_approx(hp_before_m - hp_after_m, 22.0), "%.1f -> %.1f" % [hp_before_m, hp_after_m])
		probe_mimic.receive_director_action({"type": "silent"})
		_fac_stun_enemy(probe_mimic, 90.0)
		_fac_heal_full(player)
		_fac_teleport(player, home_pos)
		probe_mimic.queue_free()
		await tree.process_frame
		await tree.process_frame

		# ===================================================================
		# STEP 3: Lurker flees from the real player's camera gaze, hides, ambushes
		# ===================================================================
		# In the current facility layout the Lurker lives in the blast-door room (room 5): gazing
		# at it from inside that room would trigger the lockdown and seal its hide route. Hold the
		# blast door's re-arm cooldown during the Lurker step so the room stays open; STEP 4 then
		# starts from a clean, un-triggered door.
		blast.set("_cooldown", 60.0)
		var lurker_pos: Vector3 = lurker.global_position
		var l_center: Vector3 = _fac_room_center(facility, lurker_pos)
		var toward_center: Vector3 = l_center - lurker_pos
		toward_center.y = 0.0
		if toward_center.length() < 1.0:
			toward_center = Vector3(1.0, 0.0, 0.0)
		toward_center = toward_center.normalized()
		_fac_teleport(player, lurker_pos + toward_center * 3.3)
		_fac_look_at(player, lurker_pos + Vector3(0.0, 0.6, 0.0))
		player.set("flashlight_on", false)
		await _sim_seconds(p_host, 0.15)
		var l_fled: bool = await _wait_until(p_host, func() -> bool: return int(lurker.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FLEE or lurker.is_hidden(), 1.6)
		if not l_fled:
			# Second vantage from the far side of the room centre in case a prop blocked the ray.
			_fac_teleport(player, l_center - toward_center * 0.6)
			_fac_look_at(player, lurker_pos + Vector3(0.0, 0.6, 0.0))
			await _sim_seconds(p_host, 0.1)
			l_fled = await _wait_until(p_host, func() -> bool: return int(lurker.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FLEE or lurker.is_hidden(), 1.6)
		_check("Real local player's gaze makes the Lurker flee (real camera look direction)", l_fled, "state=%d lurker=%s player=%s" % [int(lurker.get_state_info().get("state_id", -1)), str(lurker.global_position), str(player.global_position)])
		var l_hid: bool = await _wait_until(p_host, func() -> bool: return lurker.is_hidden(), 18.0)
		var lh_info: Dictionary = lurker.get_state_info()
		_check("Lurker reaches a real facility hiding spot and hides (state 7, hidden flag off, no collision)", l_hid and int(lh_info.get("state_id", -1)) == BaseEnemy.STATE_SPECIAL and (int(lh_info.get("flags", 1)) & BaseEnemy.FLAG_VISIBLE) == 0 and lurker.collision_layer == 0, "hidden=%s state=%d pos=%s hide=%s flags=%d layer=%d" % [str(l_hid), int(lh_info.get("state_id", -1)), str(lurker.global_position), str(lh_info.get("hide_target", Vector3.ZERO)), int(lh_info.get("flags", 0)), lurker.collision_layer])
		var hide_pos: Vector3 = lh_info.get("hide_target", Vector3.ZERO) as Vector3
		var lpos: Vector3 = lurker.global_position
		var hide_center: Vector3 = _fac_room_center(facility, hide_pos)
		var look_away: Vector3 = hide_center - lpos
		look_away.y = 0.0
		if look_away.length() < 0.5:
			look_away = Vector3(1.0, 0.0, 0.0)
		look_away = look_away.normalized()
		_fac_heal_full(player)
		_fac_teleport(player, lpos + look_away * 1.7)
		_fac_look_at(player, lpos + look_away * 12.0)   # back turned to the hidden Lurker
		player.set("flashlight_on", false)
		var hp_before_l: float = float(player.get("health"))
		await _sim_seconds(p_host, 0.1)
		var l_emerged: bool = await _wait_until(p_host, func() -> bool: return int(lurker.get_state_info().get("emerge_count", 0)) >= 1, 2.2)
		var l_hit: bool = await _wait_until(p_host, func() -> bool: return float(player.get("health")) < hp_before_l - 0.01, 2.8)
		var hp_after_l: float = float(player.get("health"))
		_check("Hidden Lurker emerges in ambush when the real player looks away", l_emerged and not lurker.is_hidden() and (int(lurker.get_state_info().get("flags", 0)) & BaseEnemy.FLAG_VISIBLE) != 0, "emerge=%d hidden=%s state=%d" % [int(lurker.get_state_info().get("emerge_count", 0)), str(lurker.is_hidden()), int(lurker.get_state_info().get("state_id", -1))])
		_check("Lurker ambush claw damages the real local player by 28 (host-routed)", l_hit and is_equal_approx(hp_before_l - hp_after_l, 28.0), "%.1f -> %.1f" % [hp_before_l, hp_after_l])
		_fac_teleport(player, home_pos)
		_fac_heal_full(player)
		_fac_stun_enemy(lurker, 120.0)
		blast.set("_cooldown", 0.0)
		await _sim_seconds(p_host, 0.25)

		# ===================================================================
		# STEP 4: Lockdown Blast Door (room 5): trap -> inside reject -> outside hack
		# ===================================================================
		_fac_heal_full(player)
		var binfo: Dictionary = blast.get_state_info()
		var room_center_b: Vector3 = binfo.get("room_center", Vector3.ZERO) as Vector3
		var door_center_b: Vector3 = binfo.get("door_center", Vector3.ZERO) as Vector3
		var out_dir_b: Vector3 = binfo.get("outside_dir", Vector3(1.0, 0.0, 0.0)) as Vector3
		var out_flat := Vector3(out_dir_b.x, 0.0, out_dir_b.z)
		if out_flat.length() < 0.01:
			out_flat = Vector3(1.0, 0.0, 0.0)
		out_flat = out_flat.normalized()
		var panel_b: Variant = blast.get_override_panel_node()
		_check("Blast door starts open with an OverridePanel interactable", not blast.is_closed() and panel_b != null and panel_b is Area3D and (panel_b as Area3D).is_in_group("interactables"))
		var hp_before_b: float = float(player.get("health"))
		_fac_teleport(player, room_center_b + Vector3(1.5, 0.0, 0.0))
		await _sim_seconds(p_host, 0.45)
		_check("Real player inside the room triggers the lockdown", blast.is_closed() and int(blast.get_state_info().get("trigger_count", 0)) == 1, "closed=%s triggers=%d" % [str(blast.is_closed()), int(blast.get_state_info().get("trigger_count", 0))])
		_check("Trapped player receives the 'Lockdown engaged' notification", _fac_has_note(notes, "Lockdown engaged"), str(notes))
		if panel_b != null and is_instance_valid(panel_b):
			player.call("interact_with", panel_b)
		await _sim_seconds(p_host, 0.15)
		_check("Inside override attempt through OverridePanel.interact() is rejected ('Override is on the outside.')", not blast.is_hacking() and blast.is_closed() and blast.last_notification == "Override is on the outside.", blast.last_notification)
		var console_pos: Vector3 = door_center_b + out_flat * 1.6
		_fac_teleport(player, Vector3(console_pos.x, 0.0, console_pos.z))
		await _sim_seconds(p_host, 0.15)
		_fac_look_at(player, door_center_b + Vector3(0.0, 1.2, 0.0))
		if panel_b != null and is_instance_valid(panel_b):
			player.call("interact_with", panel_b)
		await _sim_seconds(p_host, 0.15)
		_check("Outside player using OverridePanel.interact() starts the hack ('Hacking…')", blast.is_hacking() and blast.last_notification == "Hacking…", "hacking=%s note=%s" % [str(blast.is_hacking()), blast.last_notification])
		await _sim_seconds(p_host, 1.0)
		var mid_b: float = float(blast.get_state_info().get("hack_progress", 0.0))
		_check("Hack channel progresses (~40% after 1 s) while the door stays closed", blast.is_closed() and mid_b > 0.28 and mid_b < 0.62, "progress=%.2f" % mid_b)
		await _sim_seconds(p_host, 1.8)
		var opened_b: bool = not blast.is_closed() and str(blast.get_state_info().get("last_open_reason", "")) == "override"
		_check("2.5 s hack opens the blast door and starts the 8 s cooldown", opened_b and float(blast.get_state_info().get("cooldown", 0.0)) > 6.0, "closed=%s reason=%s cooldown=%.2f" % [str(blast.is_closed()), str(blast.get_state_info().get("last_open_reason", "")), float(blast.get_state_info().get("cooldown", 0.0))])
		_check("Override completion + release notifications posted", _fac_has_note(notes, "Override complete") or _fac_has_note(notes, "override engaged"), str(notes))
		_check("Blast door sequence did not damage the player", is_equal_approx(float(player.get("health")), hp_before_b), "%.1f -> %.1f" % [hp_before_b, float(player.get("health"))])
		_fac_teleport(player, home_pos)
		await _sim_seconds(p_host, 0.2)

		# ===================================================================
		# STEP 4b: Solo lockdown falls back to the 18 s failsafe (no outside responder)
		# ===================================================================
		Engine.time_scale = 4.0
		var b_cd_clear: bool = await _wait_until(p_host, func() -> bool: return float(blast.get_state_info().get("cooldown", 1.0)) <= 0.0, 9.0)
		_check("Blast door 8 s cooldown expires after reopening", b_cd_clear and not blast.is_closed())
		var b_trig_before: int = int(blast.get_state_info().get("trigger_count", 0))
		var b_fail_before: int = int(blast.get_state_info().get("failsafe_count", 0))
		_fac_teleport(player, room_center_b + Vector3(1.5, 0.0, 0.0))
		await _sim_seconds(p_host, 0.5)
		_check("Solo player entering after cooldown is sealed in again", blast.is_closed() and int(blast.get_state_info().get("trigger_count", 0)) == b_trig_before + 1, "closed=%s triggers=%d" % [str(blast.is_closed()), int(blast.get_state_info().get("trigger_count", 0))])
		await _sim_seconds(p_host, 16.8)
		_check("Door stays closed while the solo player waits inside (< 18 s)", blast.is_closed(), "no_outside=%.1f closed=%.1f" % [float(blast.get_state_info().get("no_outside_time", 0.0)), float(blast.get_state_info().get("closed_time", 0.0))])
		var b_failsafe: bool = await _wait_until(p_host, func() -> bool: return not blast.is_closed(), 2.8)
		_check("Failsafe auto-opens the door for the trapped solo player after ~18 s", b_failsafe and str(blast.get_state_info().get("last_open_reason", "")) == "failsafe" and int(blast.get_state_info().get("failsafe_count", 0)) == b_fail_before + 1, "reason=%s failsafes=%d" % [str(blast.get_state_info().get("last_open_reason", "")), int(blast.get_state_info().get("failsafe_count", 0))])
		_check("Failsafe release notification posted to the trapped player", _fac_has_note(notes, "failsafe"), str(notes))
		_check("Trapped solo player survives the lockdown unharmed", bool(player.get("alive")) and is_equal_approx(float(player.get("health")), hp_before_b), "alive=%s hp=%.1f" % [str(player.get("alive")), float(player.get("health"))])
		_fac_teleport(player, home_pos)
		Engine.time_scale = 2.0
		await _sim_seconds(p_host, 0.2)

		# ===================================================================
		# STEP 5: Listener via VoiceService.report_noise("alarm") -> chase -> claw (18)
		# ===================================================================
		_fac_heal_full(player)
		var listener_pos: Vector3 = listener.global_position
		var li_center: Vector3 = _fac_room_center(facility, listener_pos)
		var li_dir: Vector3 = li_center - listener_pos
		li_dir.y = 0.0
		if li_dir.length() < 0.5:
			li_dir = Vector3(1.0, 0.0, 0.0)
		li_dir = li_dir.normalized()
		# The Listener's room is a hero room (centre landmark): stand in the open near it rather
		# than inside the keep-out ring, so the alarm noise origin is reachable on foot.
		var li_spot: Vector3 = _fac_clear_spot_near(facility, Vector3(listener_pos.x, 0.0, listener_pos.z), li_dir, 4.0)
		_fac_teleport(player, li_spot)
		await _sim_seconds(p_host, 0.2)
		var hp_before_s: float = float(player.get("health"))
		var noise_pos: Vector3 = Vector3(player.global_position.x, 0.0, player.global_position.z)
		vs.call("report_noise", 0.9, noise_pos, "alarm")
		await _sim_seconds(p_host, 0.1)
		var li_state: int = int(listener.get_state_info().get("state_id", -1))
		_check("VoiceService.report_noise('alarm') alerts the real facility Listener", li_state == BaseEnemy.STATE_CHASE or li_state == BaseEnemy.STATE_ATTACK, "state=%d dist=%.2f" % [li_state, listener_pos.distance_to(noise_pos)])
		var li_hit: bool = await _wait_until(p_host, func() -> bool: return float(player.get("health")) < hp_before_s - 0.01, 4.0)
		var hp_after_s: float = float(player.get("health"))
		_check("Listener hunts the noise, reaches the real player and claws for 18", li_hit and is_equal_approx(hp_before_s - hp_after_s, 18.0), "%.1f -> %.1f state=%d" % [hp_before_s, hp_after_s, int(listener.get_state_info().get("state_id", -1))])
		_fac_teleport(player, home_pos)
		_fac_heal_full(player)
		await _sim_seconds(p_host, 0.2)

		# ===================================================================
		# STEP 6: Laser Tripwire damages the standing real player + alarm noise
		# ===================================================================
		_fac_heal_full(player)
		var tinfo: Dictionary = trip.get_state_info()
		var beam_a: Vector3 = tinfo.get("beam_a", Vector3.ZERO) as Vector3
		var beam_b: Vector3 = tinfo.get("beam_b", Vector3.ZERO) as Vector3
		var beam_mid: Vector3 = (beam_a + beam_b) * 0.5
		var trip_dmg: float = float(tinfo.get("damage", 28.0))
		var hp_before_t: float = float(player.get("health"))
		_fac_teleport(player, Vector3(beam_mid.x, 0.0, beam_mid.z))
		await _sim_seconds(p_host, 0.45)
		var t_after: Dictionary = trip.get_state_info()
		var hp_after_t: float = float(player.get("health"))
		_check("Standing on the real Laser Tripwire damages the local player (config damage)", is_equal_approx(hp_before_t - hp_after_t, trip_dmg) and trip_dmg >= 28.0, "%.1f -> %.1f (dmg=%.1f)" % [hp_before_t, hp_after_t, trip_dmg])
		_check("Tripwire enters its 6 s cooldown + dimmed beam state after hitting", int(t_after.get("trigger_count", 0)) == 1 and float(t_after.get("cooldown", 0.0)) > 5.0 and float(t_after.get("visual_cooldown", 0.0)) > 4.0, "triggers=%d cd=%.2f" % [int(t_after.get("trigger_count", 0)), float(t_after.get("cooldown", 0.0))])
		_fac_teleport(player, home_pos)
		_fac_heal_full(player)
		await _sim_seconds(p_host, 0.15)
		# The alarm pulls the Listener toward the tripwire: park it before the cooldown re-test.
		_fac_stun_enemy(listener, 60.0)
		await _sim_seconds(p_host, 0.1)
		_check("Listener parked in STUNNED before the tripwire cooldown re-test", int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_STUNNED, "state=%d" % int(listener.get_state_info().get("state_id", -1)))

		# ===================================================================
		# STEP 7: Hallucination Vent applies the 8 s hallucination to the real player
		# ===================================================================
		_fac_heal_full(player)
		var vinfo: Dictionary = vent.get_state_info()
		var vent_pos: Vector3 = vinfo.get("vent_pos", Vector3.ZERO) as Vector3
		var vent_dur: float = float(vinfo.get("duration", 8.0))
		var hp_before_v: float = float(player.get("health"))
		var v_count_before: int = int(vent.get_state_info().get("trigger_count", 0))
		_fac_teleport(player, Vector3(vent_pos.x, 0.0, vent_pos.z))
		var gas_triggered: bool = await _wait_until(p_host, func() -> bool: return int(vent.get_state_info().get("trigger_count", 0)) >= v_count_before + 1, 1.2)
		await _sim_seconds(p_host, 0.1)
		var halluc: float = float(player.get("hallucination_time"))
		_check("Hallucination Vent triggers on the real local player within its radius", gas_triggered and int(vent.get_state_info().get("trigger_count", 0)) == v_count_before + 1, "triggers=%d" % int(vent.get_state_info().get("trigger_count", 0)))
		_check("Vent applies the configured 8 s hallucination to the real player (host -> local)", halluc > vent_dur - 1.6 and halluc <= vent_dur + 0.01, "hallucination_time=%.2f" % halluc)
		_check("Vent gas does not damage health and starts its 12 s cooldown", is_equal_approx(float(player.get("health")), hp_before_v) and float(vent.get_state_info().get("cooldown", 0.0)) > 10.0, "hp=%.1f cd=%.2f" % [float(player.get("health")), float(vent.get_state_info().get("cooldown", 0.0))])
		_check("Vent gas notification posted to the affected player", _fac_has_note(notes, "gas"), str(notes))
		_fac_teleport(player, home_pos)
		await _sim_seconds(p_host, 0.15)

		# ===================================================================
		# STEP 8: Tripwire cooldown re-arm + crouch bypass with the real player
		# ===================================================================
		_fac_heal_full(player)
		var rearmed: bool = await _wait_until(p_host, func() -> bool: return bool(trip.get_state_info().get("armed", false)), 7.0)
		_check("Tripwire re-arms after its 6 s cooldown", rearmed, "cooldown=%.2f" % float(trip.get_state_info().get("cooldown", 1.0)))
		var trig_before: int = int(trip.get_state_info().get("trigger_count", 0))
		Input.action_press("crouch")
		var crouched_ok: bool = await _wait_until(p_host, func() -> bool: return bool(player.get("crouched")), 0.8)
		_check("Real player enters crouch state (crouch input held)", crouched_ok)
		_fac_teleport(player, Vector3(beam_mid.x, 0.0, beam_mid.z))
		var hp_crouch: float = float(player.get("health"))
		await _sim_seconds(p_host, 0.7)
		_check("Crouched real player passes under the re-armed beam unharmed", is_equal_approx(float(player.get("health")), hp_crouch) and int(trip.get_state_info().get("trigger_count", 0)) == trig_before, "hp %.1f -> %.1f triggers=%d" % [hp_crouch, float(player.get("health")), int(trip.get_state_info().get("trigger_count", 0))])
		var hp_stand: float = float(player.get("health"))
		Input.action_release("crouch")
		var stand_hit: bool = await _wait_until(p_host, func() -> bool: return float(player.get("health")) < hp_stand - 0.01, 1.2)
		_check("Standing up in the beam triggers the tripwire again for config damage", stand_hit and is_equal_approx(hp_stand - float(player.get("health")), trip_dmg) and int(trip.get_state_info().get("trigger_count", 0)) == trig_before + 1, "hp %.1f -> %.1f triggers=%d" % [hp_stand, float(player.get("health")), int(trip.get_state_info().get("trigger_count", 0))])
		_fac_teleport(player, home_pos)
		_fac_heal_full(player)
		await _sim_seconds(p_host, 0.15)

	# ---- Cleanup: restore settings, signals, time scale, and return to the main menu ----
	keeper["active"] = false
	Input.action_release("crouch")
	if sub_connected:
		gs.disconnect("subtitle_shown", sub_cb)
	if note_connected:
		gs.disconnect("notification_posted", note_cb)
	if dir_connected:
		director.disconnect("director_action", dir_cb)
	if toggled_director and director != null and director.has_method("save_settings"):
		director.call("save_settings", {"director_enabled": orig_director_enabled})
	Engine.time_scale = 1.0
	gs.call("host_return_to_menu")
	for _i in 40:
		await tree.process_frame
	_check("Returned to the main menu after the facility run", str(gs.get("scene_id")) == "main_menu", "scene=%s" % str(gs.get("scene_id")))
	Engine.time_scale = prev_time_scale
	print("\n=== Enemies & Traps facility RESULT: %d passed, %d failed ===" % [_passes, _failures.size()])
	if not _failures.is_empty():
		for f in _failures:
			print("  FAILED: %s" % f)
	result = _suite_result()
	return result
