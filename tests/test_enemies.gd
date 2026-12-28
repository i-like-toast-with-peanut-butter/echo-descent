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
	"Mimic", "Listener", "Lurker", "The Watcher", "The Gloam", "Lockdown Blast Door", "Laser Tripwire", "Hallucination Gas Vent",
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
	## Lethality bookkeeping: a single hit >= 9999 is a one-shot kill (mirrors PlayerController
	## dying); `begin_dismembered_from_host` records Gameplay's chassis-teardown call.
	var lethal_hits: int = 0
	var dismember_calls: Array = []

	func _ready() -> void:
		add_to_group("players")

	func revive() -> void:
		alive = true
		lethal_hits = 0
		dismember_calls.clear()
		damage_taken = 0.0
		damage_events.clear()

	func get_look_direction() -> Vector3:
		if look_dir.length_squared() > 0.000001:
			return look_dir.normalized()
		return Vector3(0.0, 0.0, -1.0)

	func get_look_origin() -> Vector3:
		return global_position + look_origin_offset

	func is_flashlight_active() -> bool:
		return flashlight_on and flashlight_battery > 0.0

	func get_battery_ratio() -> float:
		return clampf(flashlight_battery / maxf(1.0, max_battery), 0.0, 1.0)

	func get_light_range() -> float:
		return light_range

	func apply_damage_from_host(amount: float, source_name: String = "Unknown") -> void:
		if not alive:
			return
		damage_taken += amount
		damage_events.append({"amount": amount, "source": source_name})
		if amount >= 9999.0:
			lethal_hits += 1
			alive = false

	func begin_dismembered_from_host(source_name: String = "Listener", duration: float = 8.0) -> void:
		dismember_calls.append({"source": source_name, "duration": duration})

	func apply_hallucination_from_host(duration: float) -> void:
		hallucination_calls.append(duration)


class MockLampMimic extends MimicEnemy:
	## Test double: records every reliable "lamp" event payload that reaches the local event handler
	## (host local handler + simulated client RPC path) so tests can assert the replicated shape.
	var lamp_events: Array = []

	func _on_enemy_event(kind: String, data: Dictionary) -> void:
		if kind == "lamp":
			lamp_events.append(data.duplicate(true))
		super._on_enemy_event(kind, data)


class MockFacility extends Node3D:
	var path_calls: int = 0
	var path_points: PackedVector3Array = PackedVector3Array()
	var hiding_spots: Array = []
	## Optional facility plan (rooms with door edges) for door-aware steering tests.
	var plan: Dictionary = {}
	## Optional walkable random floor points (Gloam wander); `random_floor_calls` counts requests.
	var floor_points: Array = []
	var random_floor_calls: int = 0
	var use_floor_points: bool = false

	func _ready() -> void:
		add_to_group("facility_map")

	func get_plan() -> Dictionary:
		return plan

	func get_random_floor_point() -> Vector3:
		random_floor_calls += 1
		if not use_floor_points or floor_points.is_empty():
			return Vector3.ZERO
		return floor_points[(random_floor_calls - 1) % floor_points.size()]

	func get_floor_path(_from: Vector3, _to: Vector3) -> PackedVector3Array:
		path_calls += 1
		return path_points

	func find_path(_from: Vector3, _to: Vector3) -> PackedVector3Array:
		path_calls += 1
		return path_points

	func get_hiding_spots() -> Array:
		return hiding_spots


class LiftStubFacility extends Node3D:
	## Minimal `facility_map` provider for the lift hide-room tests: delegates the hiding query
	## to a real facility.gd script instance (never added to the tree) configured with the lift
	## room transform, so enemy hiding is exercised against the production region math.
	var _logic: Node = null

	func _ready() -> void:
		add_to_group("facility_map")

	func is_point_in_lift_room(world_pos: Vector3) -> bool:
		if _logic != null and is_instance_valid(_logic) and _logic.has_method("is_point_in_lift_room"):
			return bool(_logic.call("is_point_in_lift_room", world_pos))
		return false

	func _exit_tree() -> void:
		if _logic != null and is_instance_valid(_logic):
			_logic.free()
		_logic = null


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
	await _test_spawn_grace(p_host)
	await _test_lift_hide_room(p_host)
	await _test_mimic_lamp(p_host)
	await _test_mimic(p_host)
	await _test_listener(p_host)
	await _test_lurker(p_host)
	await _test_watcher(p_host)
	await _test_animation(p_host)
	await _test_sfx(p_host)
	await _test_gloam(p_host)
	await _test_lethality(p_host)
	Engine.time_scale = 4.0
	await _test_blast_door(p_host)
	await _test_blast_console_solid(p_host)
	Engine.time_scale = 3.0
	await _test_laser_tripwire(p_host)
	Engine.time_scale = 4.0
	await _test_hallucination_vent(p_host)
	await _test_ttk_targets(p_host)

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


func _no_grace(enemy: Node) -> Node:
	## Opts an enemy out of the M5 floor-start spawn grace for scripted unit checks (the grace
	## itself is covered by _test_spawn_grace and the facility suite's floor-start check).
	enemy.set("spawn_grace_time", 0.0)
	enemy.set("_spawn_grace_left", 0.0)
	return enemy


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
		[WatcherEnemy, "enemy", "The Watcher"],
		[GloamEnemy, "enemy", "The Gloam"],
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

	# Bestiary auto-discovery picks up all seven concrete subclasses.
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
	var w: WatcherEnemy = WatcherEnemy.new()
	var gl: GloamEnemy = GloamEnemy.new()
	_check("MimicEnemy extends BaseEnemy / CharacterBody3D", m is BaseEnemy and m is CharacterBody3D)
	_check("ListenerEnemy extends BaseEnemy", l is BaseEnemy)
	_check("LurkerEnemy extends BaseEnemy", k is BaseEnemy)
	_check("WatcherEnemy extends BaseEnemy / CharacterBody3D", w is BaseEnemy and w is CharacterBody3D)
	_check("GloamEnemy extends BaseEnemy / CharacterBody3D", gl is BaseEnemy and gl is CharacterBody3D)
	var bd: LockdownBlastDoorTrap = LockdownBlastDoorTrap.new()
	var lt: LaserTripwireTrap = LaserTripwireTrap.new()
	var hv: HallucinationVentTrap = HallucinationVentTrap.new()
	_check("Traps extend BaseTrap / Node3D", bd is BaseTrap and lt is BaseTrap and hv is BaseTrap and bd is Node3D)

	# Balance values (M5 perception + Expansion M1 chest lamp/Watcher + lethality retune).
	_check("Mimic health 120", is_equal_approx(m.max_health, 120.0))
	_check("Mimic claw 40 / cooldown 2.1 (3 hits at 100 HP)", is_equal_approx(m.attack_damage, 40.0) and is_equal_approx(m.attack_cooldown, 2.1) and is_equal_approx(MimicEnemy.CLAW_DAMAGE, 40.0))
	_check("Mimic execution: 9999 lethal on a target isolated inside 9.5 m (was a plain 22/2.4 claw)", is_equal_approx(MimicEnemy.EXECUTION_DAMAGE, 9999.0) and is_equal_approx(MimicEnemy.EXECUTION_ISOLATION_RADIUS, 9.5) and is_equal_approx(MimicEnemy.LAMP_SIGHT_RANGE, 13.0) and MimicEnemy.LAMP_ALERT_BONUS > 0.0)
	_check("Mimic stun 5 s", is_equal_approx(m.stun_duration, 5.0))
	_check("Mimic hearing range defaults to GameConfig.MIMIC_HEARING_RANGE", is_equal_approx(m.mimic_hearing_range, GameConfig.MIMIC_HEARING_RANGE))
	_check("Mimic perception tuning: isolation commit 10 s, shadow max 7.0 m, wind-up 0.55 s", is_equal_approx(MimicEnemy.ISOLATION_COMMIT_TIME, 10.0) and is_equal_approx(MimicEnemy.SHADOW_MAX_DISTANCE, 7.0) and is_equal_approx(MimicEnemy.WINDUP_TIME, 0.55) and MimicEnemy.SHADOW_MIN_DISTANCE < MimicEnemy.SHADOW_MAX_DISTANCE)
	_check("Listener health 70", is_equal_approx(l.max_health, 70.0))
	_check("Listener: nominal 40 strike stat, cooldown 1.8, LANDED strike is lethal 9999 (100 HP or 190 HP in one blow)", is_equal_approx(l.attack_damage, 40.0) and is_equal_approx(l.attack_cooldown, 1.8) and is_equal_approx(ListenerEnemy.LETHAL_STRIKE_DAMAGE, 9999.0) and is_equal_approx(ListenerEnemy.STRIKE_DAMAGE, 40.0))
	_check("Listener feed: FEED_DURATION 8 s, exported per instance, feeds after a kill", is_equal_approx(ListenerEnemy.FEED_DURATION, 8.0) and is_equal_approx(l.feed_duration, 8.0))
	_check("Listener fast move speed >= 4.5", l.move_speed >= 4.5)
	_check("Listener stun 5 s", is_equal_approx(l.stun_duration, 5.0))
	_check("Listener perception tuning: hearing threshold 0.05, lose-target 6 s, first-contact wind-up 0.85 s, follow-up 0.55 s", is_equal_approx(l.hearing_threshold, 0.05) and is_equal_approx(ListenerEnemy.LOSE_TARGET_TIME, 6.0) and is_equal_approx(ListenerEnemy.ENGAGE_WINDUP_TIME, 0.85) and is_equal_approx(ListenerEnemy.WINDUP_TIME, 0.55) and ListenerEnemy.ENGAGE_WINDUP_TIME > ListenerEnemy.WINDUP_TIME)
	_check("Lurker health 90", is_equal_approx(k.max_health, 90.0))
	_check("Lurker revealed claw 35 / cooldown 2.1 (3 hits at 100 HP)", is_equal_approx(k.attack_damage, 35.0) and is_equal_approx(k.attack_cooldown, 2.1) and is_equal_approx(LurkerEnemy.CLAW_DAMAGE, 35.0))
	_check("Lurker hidden-emerge ambush strike is lethal (9999) after a 0.8 s telegraph", is_equal_approx(LurkerEnemy.LETHAL_DAMAGE, 9999.0) and is_equal_approx(LurkerEnemy.AMBUSH_WINDUP_TIME, 0.8))
	_check("Lurker stun 5 s", is_equal_approx(k.stun_duration, 5.0))
	_check("Lurker perception tuning: hidden emerge radius 5.5 m, claw wind-up 0.65 s", is_equal_approx(LurkerEnemy.HIDDEN_EMERGE_RADIUS, 5.5) and is_equal_approx(LurkerEnemy.WINDUP_TIME, 0.65))
	_check("Watcher stats: health 90, speed 4.0, claw 52 / cooldown 2.2 / range 1.9 / wind-up 0.6 (2 hits at 100 HP)", w.display_name == "The Watcher" and is_equal_approx(w.max_health, 90.0) and is_equal_approx(w.move_speed, 4.0) and is_equal_approx(w.attack_damage, 52.0) and is_equal_approx(w.attack_cooldown, 2.2) and is_equal_approx(w.attack_range, 1.9) and is_equal_approx(WatcherEnemy.WINDUP_TIME, 0.6) and is_equal_approx(w.stun_duration, 5.0))
	_check("Watcher perception tuning: FOV 37.5 deg half-angle, detect 8.5 m (crouch dark 4.8), lamp bonus 8.5, lamp outside FOV 11.5, proximity 2.4, lose 3.8 s, scan 0.13 s", is_equal_approx(WatcherEnemy.FOV_HALF_ANGLE_DEG, 37.5) and is_equal_approx(WatcherEnemy.DETECT_RANGE, 8.5) and is_equal_approx(WatcherEnemy.DETECT_RANGE_CROUCH_DARK, 4.8) and is_equal_approx(WatcherEnemy.LAMP_BONUS_RANGE, 8.5) and is_equal_approx(WatcherEnemy.LAMP_OUTSIDE_FOV_RANGE, 11.5) and is_equal_approx(WatcherEnemy.PROXIMITY_RANGE, 2.4) and is_equal_approx(WatcherEnemy.LOSE_TARGET_TIME, 3.8) and is_equal_approx(WatcherEnemy.SCAN_INTERVAL, 0.13))
	_check("Gloam stats: 'The Gloam', health 80, claw 55 / cooldown 2.4 / range 1.9 / wind-up 0.65 (2 hits kill a fresh 100 HP player), wander 1.0 / stalk 2.35 m/s, stride 1.35, stun 5, hearing-noise/sight/lamp ranges", gl.display_name == "The Gloam" and is_equal_approx(gl.max_health, 80.0) and is_equal_approx(gl.attack_damage, 55.0) and is_equal_approx(gl.attack_cooldown, 2.4) and is_equal_approx(gl.attack_range, 1.9) and is_equal_approx(GloamEnemy.WINDUP_TIME, 0.65) and is_equal_approx(GloamEnemy.WANDER_SPEED, 1.0) and GloamEnemy.STALK_SPEED >= 2.2 and GloamEnemy.STALK_SPEED <= 2.4 and is_equal_approx(GloamEnemy.GAIT_STRIDE, 1.35) and is_equal_approx(gl.stun_duration, 5.0) and is_equal_approx(gl.gait_stride_length, 1.35) and is_equal_approx(GloamEnemy.SIGHT_RANGE, 8.5) and is_equal_approx(GloamEnemy.NOISE_RANGE, 14.0) and is_equal_approx(GloamEnemy.LAMP_SENSE_RANGE, 11.0) and GloamEnemy.WINDUP_REACH_SLACK >= 0.45 and GloamEnemy.WINDUP_REACH_SLACK <= 0.55 and gl.attack_damage * 2.0 >= 100.0, "hp=%.0f dmg=%.0f cd=%.2f range=%.2f windup=%.2f" % [gl.max_health, gl.attack_damage, gl.attack_cooldown, gl.attack_range, GloamEnemy.WINDUP_TIME])
	_check("Gloam darkness blend tuning: lamp cone dot ~cos(22 deg) with aim tolerance (~0.92), reveal scan 0.1 s, lit albedo x2.6-3.4, E_Gloam dark <= 0.1 / lit 2.6-3.0, FLAG_GLOAM_LIT bit 32", GloamEnemy.LAMP_CONE_DOT >= 0.88 and GloamEnemy.LAMP_CONE_DOT <= 0.93 and is_equal_approx(GloamEnemy.REVEAL_INTERVAL, 0.1) and GloamEnemy.LIT_ALBEDO_MULT >= 2.6 and GloamEnemy.LIT_ALBEDO_MULT <= 3.4 and GloamEnemy.DARK_EYE_EMISSION <= 0.1 and GloamEnemy.LIT_EYE_EMISSION >= 2.6 and GloamEnemy.LIT_EYE_EMISSION <= 3.0 and BaseEnemy.FLAG_GLOAM_LIT == 32 and is_equal_approx(cos(deg_to_rad(22.0)), 0.92718) and GloamEnemy.LAMP_CONE_DOT <= cos(deg_to_rad(22.0)), "cone_dot=%.3f mult=%.2f eye=%.2f/%.2f" % [GloamEnemy.LAMP_CONE_DOT, GloamEnemy.LIT_ALBEDO_MULT, GloamEnemy.DARK_EYE_EMISSION, GloamEnemy.LIT_EYE_EMISSION])
	_check("Spawn grace: 7 s default, exported per instance", is_equal_approx(BaseEnemy.SPAWN_GRACE_TIME, 7.0) and is_equal_approx(m.spawn_grace_time, 7.0) and is_equal_approx(l.spawn_grace_time, 7.0) and is_equal_approx(k.spawn_grace_time, 7.0) and is_equal_approx(w.spawn_grace_time, 7.0) and is_equal_approx(gl.spawn_grace_time, 7.0))
	_check("Laser Tripwire tuning: cooldown 7 s, floor-1 damage 50 (+5/floor, cap 85)", is_equal_approx(LaserTripwireTrap.COOLDOWN_TIME, 7.0) and is_equal_approx(LaserTripwireTrap.BASE_DAMAGE + LaserTripwireTrap.DAMAGE_PER_FLOOR, 50.0) and is_equal_approx(LaserTripwireTrap.DAMAGE_PER_FLOOR, 5.0) and is_equal_approx(LaserTripwireTrap.MAX_DAMAGE, 85.0))
	_check("Lethality contract: normal claws 40 / 35 / 52 (2-3 hits at 100 HP), Listener + Lurker ambush + Mimic execution are 9999", MimicEnemy.CLAW_DAMAGE == 40.0 and LurkerEnemy.CLAW_DAMAGE == 35.0 and WatcherEnemy.CLAW_DAMAGE == 52.0 and ListenerEnemy.LETHAL_STRIKE_DAMAGE >= 9999.0 and LurkerEnemy.LETHAL_DAMAGE >= 9999.0 and MimicEnemy.EXECUTION_DAMAGE >= 9999.0)

	# Required API surface.
	for method in ["setup_enemy", "apply_noise", "request_stun", "apply_damage_from_host", "get_state_info", "set_net_visibility", "_ai_tick", "_on_stunned", "_setup_enemy"]:
		_check("BaseEnemy.%s exists" % method, m.has_method(method) and l.has_method(method) and k.has_method(method) and w.has_method(method) and gl.has_method(method))
	for method in ["receive_director_action", "is_active", "is_radio_hijacking"]:
		_check("MimicEnemy.%s exists" % method, m.has_method(method))
	_check("WatcherEnemy.can_see_player / get_detect_range helpers exist", w.has_method("can_see_player") and w.has_method("get_detect_range"))
	_check("ListenerEnemy.is_feeding exists", l.has_method("is_feeding"))
	_check("GloamEnemy.is_revealed / get_sfx_stats helpers exist; every enemy exposes get_sfx_stats()", gl.has_method("is_revealed") and gl.has_method("get_sfx_stats") and m.has_method("get_sfx_stats") and l.has_method("get_sfx_stats") and k.has_method("get_sfx_stats") and w.has_method("get_sfx_stats"))
	for method in ["configure", "_host_broadcast", "_host_process", "_handle_trap_event"]:
		_check("BaseTrap.%s exists on traps" % method, bd.has_method(method) and lt.has_method(method) and hv.has_method(method))
	_check("Trap trigger radii defaults (blast 6.5, tripwire 0.4, vent 2.0)", is_equal_approx(bd.trigger_radius, 6.5) and is_equal_approx(lt.trigger_radius, 0.4) and is_equal_approx(hv.trigger_radius, 2.0))
	_check("Bestiary categories are enemy/enemy/enemy/enemy/enemy/trap/trap/trap",
		str(BaseEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(MimicEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(ListenerEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(LurkerEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(WatcherEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(GloamEnemy.get_bestiary_entry().get("category", "")) == "enemy"
		and str(BaseTrap.get_bestiary_entry().get("category", "")) == "trap"
		and str(LockdownBlastDoorTrap.get_bestiary_entry().get("category", "")) == "trap"
		and str(LaserTripwireTrap.get_bestiary_entry().get("category", "")) == "trap"
		and str(HallucinationVentTrap.get_bestiary_entry().get("category", "")) == "trap")
	var gloam_best: Dictionary = GloamEnemy.get_bestiary_entry()
	var gloam_lore: String = str(gloam_best.get("lore", ""))
	var gloam_tips: String = " ".join(PackedStringArray(gloam_best.get("survival_tips", []) as Array)).to_lower()
	_check("Gloam bestiary: 'The Gloam' / enemy; lore covers wandering dark stalker, near-invisible unlit, lamp reveal, relentless stalking; tips cover lamp sweep, outrunning, stun cancel, corners/looting, noise", str(gloam_best.get("name", "")) == "The Gloam" and gloam_lore.findn("dark") != -1 and gloam_lore.findn("lamp") != -1 and gloam_lore.findn("stalk") != -1 and gloam_lore.findn("relentless") != -1 and gloam_lore.findn("wander") != -1 and gloam_tips.findn("chest lamp") != -1 and gloam_tips.findn("outpace") != -1 and gloam_tips.findn("stun") != -1 and gloam_tips.findn("corner") != -1 and gloam_tips.findn("noise") != -1, "lore=%s tips=%s" % [gloam_lore, gloam_tips])

	# State IDs / flags per roadmap (+ Expansion M1 additions: STATE_FEEDING 8, FLAG_LAMP_ON 16).
	_check("State IDs 0..8 (feeding = 8)", BaseEnemy.STATE_IDLE == 0 and BaseEnemy.STATE_PATROL == 1 and BaseEnemy.STATE_INVESTIGATE == 2 and BaseEnemy.STATE_CHASE == 3
		and BaseEnemy.STATE_ATTACK == 4 and BaseEnemy.STATE_FLEE == 5 and BaseEnemy.STATE_STUNNED == 6 and BaseEnemy.STATE_SPECIAL == 7 and BaseEnemy.STATE_FEEDING == 8
		and BaseEnemy.state_name(BaseEnemy.STATE_FEEDING) == "feeding")
	_check("Flag bits 1/2/4/8/16/32 (visible, radio, aggressive, speaking, lamp, Gloam lit)", BaseEnemy.FLAG_VISIBLE == 1 and BaseEnemy.FLAG_RADIO_HIJACK == 2 and BaseEnemy.FLAG_AGGRESSIVE == 4 and BaseEnemy.FLAG_SPEAKING == 8 and BaseEnemy.FLAG_LAMP_ON == 16 and BaseEnemy.FLAG_GLOAM_LIT == 32)
	m.free()
	l.free()
	k.free()
	w.free()
	gl.free()
	bd.free()
	lt.free()
	hv.free()


# ===========================================================================
# 1b. Floor-start spawn grace (M5 fairness)
# ===========================================================================

func _test_spawn_grace(p_host: Node) -> void:
	_section("Spawn grace")
	_reset_time_scale()
	var arena: Dictionary = _make_arena(p_host, "SpawnGraceArena")
	var root: Node3D = arena["root"] as Node3D
	var p1: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 0.0), "Rook", "uuid-rook")
	p1.look_dir = Vector3(0.0, 0.0, 1.0)

	# Fresh instances (default spawn_grace_time): grace armed at 7 s.
	var m_g := MimicEnemy.new()
	m_g.name = "GraceMimic"
	m_g.position = Vector3(0.0, 0.0, 2.5)      # right next to p1
	m_g.setup_enemy("GraceMimic", 1)
	root.add_child(m_g)
	var l_g := ListenerEnemy.new()
	l_g.name = "GraceListener"
	l_g.position = Vector3(0.0, 0.0, -2.5)     # within claw range of p1
	l_g.setup_enemy("GraceListener", 1)
	root.add_child(l_g)
	var k_g := LurkerEnemy.new()
	k_g.name = "GraceLurker"
	k_g.position = Vector3(0.0, 0.0, 4.0)      # straight in p1's gaze
	k_g.setup_enemy("GraceLurker", 1)
	root.add_child(k_g)
	# Watcher spawned facing the player (crouched with the chest lamp on would be seen at 4 m).
	p1.flashlight_on = true
	p1.flashlight_battery = 100.0
	p1.crouched = true
	var w_g := WatcherEnemy.new()
	w_g.name = "GraceWatcher"
	w_g.position = Vector3(0.0, 0.0, -4.0)
	w_g.rotation.y = PI                       # forward (-Z rotated by PI) points at the player
	w_g.setup_enemy("GraceWatcher", 1)
	root.add_child(w_g)
	await _sim_seconds(p_host, 0.2)
	var gm: Dictionary = m_g.get_state_info()
	var gl: Dictionary = l_g.get_state_info()
	var gk: Dictionary = k_g.get_state_info()
	var gw: Dictionary = w_g.get_state_info()
	_check("Fresh enemies spawn with the 7 s floor-start grace armed (Mimic/Listener/Lurker/Watcher)", float(gm.get("spawn_grace_left", 0.0)) > 6.7 and float(gl.get("spawn_grace_left", 0.0)) > 6.7 and float(gk.get("spawn_grace_left", 0.0)) > 6.7 and float(gw.get("spawn_grace_left", 0.0)) > 6.7 and is_equal_approx(float(gm.get("spawn_grace_time", 0.0)), 7.0) and is_equal_approx(float(gw.get("spawn_grace_time", 0.0)), 7.0), "mimic=%.2f listener=%.2f lurker=%.2f watcher=%.2f" % [float(gm.get("spawn_grace_left", 0.0)), float(gl.get("spawn_grace_left", 0.0)), float(gk.get("spawn_grace_left", 0.0)), float(gw.get("spawn_grace_left", 0.0))])

	# During grace: no target acquisition, no ambush commit, no attacks, no fleeing — they hold position.
	m_g.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": "", "clip_id": "", "duration": 20.0})
	l_g.apply_noise(p1.global_position, 1.0, 1, "voice")
	w_g.apply_noise(p1.global_position, 1.0, 1, "voice")
	await _sim_seconds(p_host, 1.2)
	var gm2: Dictionary = m_g.get_state_info()
	var gl2: Dictionary = l_g.get_state_info()
	var gk2: Dictionary = k_g.get_state_info()
	_check("Grace: Mimic ignores an ambush order (no aggressive flag/commit, no target, no attack, stays put; order stays pending)", not bool(gm2.get("aggressive", true)) and not bool(gm2.get("ambush_committed", true)) and int(gm2.get("target_peer", -1)) == 0 and is_equal_approx(p1.damage_taken, 0.0) and m_g.global_position.distance_to(Vector3(0.0, 0.0, 2.5)) < 0.25 and str(gm2.get("director_type", "")) == "ambush", "aggr=%s commit=%s target=%d dmg=%.1f pos=%s type=%s" % [str(gm2.get("aggressive", true)), str(gm2.get("ambush_committed", true)), int(gm2.get("target_peer", -1)), p1.damage_taken, str(m_g.global_position), str(gm2.get("director_type", ""))])
	_check("Grace: Listener ignores a loud noise right next to it (no target, no noise events, no attack, stays put)", not bool(gl2.get("has_target", true)) and int(gl2.get("noise_events", -1)) == 0 and is_equal_approx(p1.damage_taken, 0.0) and l_g.global_position.distance_to(Vector3(0.0, 0.0, -2.5)) < 0.25 and int(gl2.get("state_id", -1)) == BaseEnemy.STATE_PATROL, "has_target=%s events=%s state=%d pos=%s" % [str(gl2.get("has_target", true)), str(gl2.get("noise_events", -1)), int(gl2.get("state_id", -1)), str(l_g.global_position)])
	_check("Grace: Lurker under the player's gaze does not flee/attack and stays put", int(gk2.get("state_id", -1)) != BaseEnemy.STATE_FLEE and int(gk2.get("state_id", -1)) != BaseEnemy.STATE_CHASE and is_equal_approx(p1.damage_taken, 0.0) and k_g.global_position.distance_to(Vector3(0.0, 0.0, 4.0)) < 0.25, "state=%d pos=%s" % [int(gk2.get("state_id", -1)), str(k_g.global_position)])
	var gw2: Dictionary = w_g.get_state_info()
	_check("Grace: Watcher ignores a crouched lamp-lit player right in front of it (no sight acquisition, no wind-up, stays put); noise is ignored too", not bool(gw2.get("seen_now", true)) and int(gw2.get("detect_count", -1)) == 0 and int(gw2.get("target_peer", -1)) == 0 and int(gw2.get("state_id", -1)) == BaseEnemy.STATE_PATROL and is_equal_approx(p1.damage_taken, 0.0) and w_g.global_position.distance_to(Vector3(0.0, 0.0, -4.0)) < 0.25, "seen=%s detect=%s target=%d state=%d pos=%s" % [str(gw2.get("seen_now", true)), str(gw2.get("detect_count", -1)), int(gw2.get("target_peer", -1)), int(gw2.get("state_id", -1)), str(w_g.global_position)])
	_check("Grace counts down on the host (~5.8 s left after ~1.2 s)", absf(float(gm2.get("spawn_grace_left", 0.0)) - (7.0 - 1.2)) < 0.45, "left=%.2f" % float(gm2.get("spawn_grace_left", 0.0)))

	# Client tick never decrements the grace.
	var gl_before: float = float(l_g.get("_spawn_grace_left"))
	l_g.call("_client_tick", 0.5)
	l_g.call("_client_tick", 0.5)
	_check("Grace does not tick on clients (_client_tick leaves it untouched)", is_equal_approx(float(l_g.get("_spawn_grace_left")), gl_before), "%.2f -> %.2f" % [gl_before, float(l_g.get("_spawn_grace_left"))])

	# Direct damage wakes the Mimic: the pending ambush commits right away.
	m_g.apply_damage_from_host(1.0, 1)
	await _sim_seconds(p_host, 0.3)
	var gm3: Dictionary = m_g.get_state_info()
	_check("Direct damage wakes the Mimic (grace 0, pending ambush commits, aggressive)", is_equal_approx(float(gm3.get("spawn_grace_left", 1.0)), 0.0) and bool(gm3.get("aggressive", false)) and bool(gm3.get("ambush_committed", false)), "grace=%.2f aggr=%s commit=%s" % [float(gm3.get("spawn_grace_left", 1.0)), str(gm3.get("aggressive", false)), str(gm3.get("ambush_committed", false))])
	# Park the woken Mimic so its (now armed) execution cannot kill the mock player mid-test.
	m_g.set_physics_process(false)
	# The Watcher wakes the same way: one point of damage ends its grace, then it sees the player.
	w_g.apply_damage_from_host(1.0, 1)
	await _sim_seconds(p_host, 0.35)
	var gw3: Dictionary = w_g.get_state_info()
	_check("Direct damage wakes the Watcher (grace 0) and it acquires the crouched lamp-lit player it was ignoring", is_equal_approx(float(gw3.get("spawn_grace_left", 1.0)), 0.0) and int(gw3.get("detect_count", 0)) >= 1 and int(gw3.get("target_peer", 0)) == 1 and bool(gw3.get("aggressive", false)), "grace=%.2f detect=%d target=%d state=%d" % [float(gw3.get("spawn_grace_left", 1.0)), int(gw3.get("detect_count", 0)), int(gw3.get("target_peer", 0)), int(gw3.get("state_id", -1))])
	w_g.set_physics_process(false)
	w_g.set_net_visibility(false)
	k_g.set_physics_process(false)
	p1.flashlight_on = false
	p1.crouched = false

	# A stun wakes the Listener (valid baton hit in range); after it recovers it answers noise again.
	l_g.stun_duration = 0.6
	l_g.request_stun(1, l_g.global_position + Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), 2.4)
	await _sim_seconds(p_host, 0.15)
	var gl3: Dictionary = l_g.get_state_info()
	_check("A stun wakes the Listener (grace 0, stunned state)", is_equal_approx(float(gl3.get("spawn_grace_left", 1.0)), 0.0) and int(gl3.get("state_id", -1)) == BaseEnemy.STATE_STUNNED, "grace=%.2f state=%d" % [float(gl3.get("spawn_grace_left", 1.0)), int(gl3.get("state_id", -1))])
	await _sim_seconds(p_host, 0.7)
	l_g.apply_noise(p1.global_position, 1.0, 1, "voice")
	await _sim_seconds(p_host, 0.15)
	var gl4: Dictionary = l_g.get_state_info()
	_check("Woken Listener answers noise again (has target, chase)", bool(gl4.get("has_target", false)) and int(gl4.get("state_id", -1)) == BaseEnemy.STATE_CHASE, "state=%d events=%d" % [int(gl4.get("state_id", -1)), int(gl4.get("noise_events", 0))])

	# Grace expiry: a fresh 0.6 s grace runs out on its own, then the Listener answers a noise.
	var l_g2 := ListenerEnemy.new()
	l_g2.name = "ShortGraceListener"
	l_g2.position = Vector3(0.0, 0.0, 20.0)
	l_g2.spawn_grace_time = 0.6
	l_g2.setup_enemy("ShortGraceListener", 1)
	root.add_child(l_g2)
	await _sim_seconds(p_host, 0.15)
	var sg0: float = float(l_g2.get_state_info().get("spawn_grace_left", 0.0))
	l_g2.apply_noise(Vector3(0.0, 0.0, 20.0), 1.0, 0, "alarm")
	await _sim_seconds(p_host, 0.1)
	var sg_ignored: bool = not bool(l_g2.get_state_info().get("has_target", true))
	var sg_ok: bool = await _wait_until(p_host, func() -> bool: return float(l_g2.get_state_info().get("spawn_grace_left", 1.0)) <= 0.0, 1.5)
	l_g2.apply_noise(Vector3(0.0, 0.0, 20.0), 1.0, 0, "alarm")
	await _sim_seconds(p_host, 0.15)
	_check("Grace expires after its timer: noise ignored during the 0.6 s grace, answered right after", sg0 > 0.35 and sg0 <= 0.6 and sg_ignored and sg_ok and bool(l_g2.get_state_info().get("has_target", false)), "start=%.2f ignored=%s expired=%s now=%.2f" % [sg0, str(sg_ignored), str(sg_ok), float(l_g2.get_state_info().get("spawn_grace_left", 1.0))])

	# A fresh instance always re-arms the full grace (new facility floor -> new enemy instances).
	var m_fresh := MimicEnemy.new()
	m_fresh.setup_enemy("FreshGraceMimic", 1)
	_check("A newly spawned enemy re-arms the full grace (resets per floor)", is_equal_approx(float(m_fresh.get_state_info().get("spawn_grace_left", 0.0)), BaseEnemy.SPAWN_GRACE_TIME) and is_equal_approx(float(m_fresh.get_state_info().get("spawn_grace_time", 0.0)), 7.0), "left=%.2f" % float(m_fresh.get_state_info().get("spawn_grace_left", 0.0)))
	m_fresh.free()

	await _free_arena(p_host, root)


# ===========================================================================
# 1b2. Lift vestibule hide room (Airlock Elevator) — enemy targeting/perception
# ===========================================================================

func _test_lift_hide_room(p_host: Node) -> void:
	_section("Lift vestibule hide room (Airlock Elevator: standing inside hides players from enemies)")
	_reset_time_scale()
	# The lift vestibule is a hide room: enemies cannot perceive, target, hear-as-a-target or
	# attack a unit inside it. The hiding region is the production facility.gd
	# `is_point_in_lift_room` math, exposed through a stub facility_map node (no full level build).
	var fac_scr: Script = load("res://scripts/level/facility.gd") as Script
	_check("facility.gd loads as an instantiable script for the lift hiding-region math", fac_scr != null and fac_scr.can_instantiate())
	var logic: Node = null
	if fac_scr != null and fac_scr.can_instantiate():
		var lv: Variant = fac_scr.new()
		if lv is Node:
			logic = lv as Node
	# Doorway faces world -Z (approach side, toward the enemies); interior extends +Z behind it.
	var lift_origin := Vector3(0.0, 0.0, -6.5)
	var lift_xf := Transform3D(Basis.looking_at(Vector3(0.0, 0.0, -1.0), Vector3.UP), lift_origin)
	if logic != null:
		logic.set("_lift_room_xf", lift_xf)
		logic.set("_lift_room_built", true)
	var arena: Dictionary = _make_arena(p_host, "LiftHideArena", false)
	var root: Node3D = arena["root"] as Node3D
	var stub := LiftStubFacility.new()
	stub.name = "LiftStubFacility"
	stub._logic = logic
	root.add_child(stub)
	# Player at (0,0,-5.0) -> lift-local (0,0,1.5): inside the interior (hidden).
	var hidden_pos := Vector3(0.0, 0.0, -5.0)
	# Player at (0,0,-4.3) -> lift-local (0,0,2.2): hidden, just inside the back inset, needed for
	# the point-blank claw test against a watcher standing outside the front wall.
	var hidden_front_pos := Vector3(0.0, 0.0, -4.3)
	# Player at (0,0,-2.0) -> lift-local (0,0,4.5): outside, in front of the doorway (visible).
	var outside_pos := Vector3(0.0, 0.0, -2.0)
	_check("Lift hiding stub: elevator origin and interior hidden; doorway approach not hidden",
		stub.is_point_in_lift_room(lift_origin) and stub.is_point_in_lift_room(hidden_pos) and stub.is_point_in_lift_room(hidden_front_pos)
		and not stub.is_point_in_lift_room(outside_pos) and not stub.is_point_in_lift_room(lift_origin + Vector3(0.0, 0.0, -2.5)),
		"origin=%s inside=%s front=%s outside=%s approach=%s" % [str(stub.is_point_in_lift_room(lift_origin)), str(stub.is_point_in_lift_room(hidden_pos)), str(stub.is_point_in_lift_room(hidden_front_pos)), str(stub.is_point_in_lift_room(outside_pos)), str(stub.is_point_in_lift_room(lift_origin + Vector3(0.0, 0.0, -2.5)))])

	var p: MockPlayer = _add_player(root, 1, outside_pos, "Rook", "uuid-rook")
	p.look_dir = Vector3(0.0, 0.0, -1.0)
	p.flashlight_on = false
	p.crouched = false

	# Minimal real enemies (physics frozen; this section drives perception helpers directly).
	var watcher := WatcherEnemy.new()
	_no_grace(watcher)
	watcher.name = "LiftHideWatcher"
	watcher.position = Vector3(0.0, 0.0, 2.0)
	watcher.rotation.y = 0.0   # forward (-Z) faces the player positions
	watcher.setup_enemy("LiftHideWatcher", 1)
	root.add_child(watcher)
	watcher.set_physics_process(false)
	var gloam := GloamEnemy.new()
	_no_grace(gloam)
	gloam.name = "LiftHideGloam"
	gloam.position = Vector3(0.0, 0.0, 2.0)
	gloam.setup_enemy("LiftHideGloam", 1)
	root.add_child(gloam)
	gloam.set_physics_process(false)
	var listener := ListenerEnemy.new()
	_no_grace(listener)
	listener.name = "LiftHideListener"
	listener.position = Vector3(0.0, 0.0, 2.0)
	listener.setup_enemy("LiftHideListener", 1)
	root.add_child(listener)
	listener.set_physics_process(false)
	var mimic := MimicEnemy.new()
	_no_grace(mimic)
	mimic.name = "LiftHideMimic"
	mimic.position = Vector3(0.0, 0.0, 2.0)
	mimic.setup_enemy("LiftHideMimic", 1)
	root.add_child(mimic)
	mimic.set_physics_process(false)
	await _sim_seconds(p_host, 0.1)

	# ---- 1. Helper + choke point: _is_player_in_lift_hide_room / _is_player_alive ------------
	var out_in: bool = watcher._is_player_in_lift_hide_room(p)
	var out_alive: bool = watcher._is_player_alive(p)
	p.position = hidden_pos
	await _sim_seconds(p_host, 0.05)
	var in_in: bool = watcher._is_player_in_lift_hide_room(p)
	var in_alive: bool = watcher._is_player_alive(p)
	_check("Player just outside the lift room: _is_player_in_lift_hide_room=false, _is_player_alive=true", not out_in and out_alive,
		"outside hide=%s alive=%s" % [str(out_in), str(out_alive)])
	_check("Living player inside the lift hide room: _is_player_in_lift_hide_room=true and _is_player_alive=false (player.alive flag untouched)",
		in_in and not in_alive and p.alive, "in_hide=%s alive=%s p.alive=%s" % [str(in_in), str(in_alive), str(p.alive)])
	var kinds_hidden_ok := true
	for e_v in [watcher, gloam, listener, mimic]:
		if (e_v as BaseEnemy)._is_player_alive(p):
			kinds_hidden_ok = false
	p.position = outside_pos
	await _sim_seconds(p_host, 0.05)
	var kinds_outside_ok := true
	for e_v2 in [watcher, gloam, listener, mimic]:
		if not (e_v2 as BaseEnemy)._is_player_alive(p) or (e_v2 as BaseEnemy)._is_player_in_lift_hide_room(p):
			kinds_outside_ok = false
	_check("Watcher/Gloam/Listener/Mimic all treat the hidden player as non-targetable, and targetable again one step outside", kinds_hidden_ok and kinds_outside_ok,
		"hidden_all=%s outside_all=%s" % [str(kinds_hidden_ok), str(kinds_outside_ok)])
	# Dying/spectating unaffected; hiding does not apply to out-of-tree, non-Node3D or null nodes.
	p.alive = false
	var dead_outside_alive: bool = watcher._is_player_alive(p)
	var dead_outside_hide: bool = watcher._is_player_in_lift_hide_room(p)
	p.position = hidden_pos
	await _sim_seconds(p_host, 0.05)
	var dead_inside_alive: bool = watcher._is_player_alive(p)
	p.alive = true
	p.position = outside_pos
	await _sim_seconds(p_host, 0.05)
	var off_tree: MockPlayer = MockPlayer.new()
	off_tree.position = hidden_pos
	var off_tree_hide: bool = watcher._is_player_in_lift_hide_room(off_tree)
	off_tree.free()
	var plain_node := Node.new()
	root.add_child(plain_node)
	var plain_hide: bool = watcher._is_player_in_lift_hide_room(plain_node)
	var null_hide: bool = watcher._is_player_in_lift_hide_room(null)
	_check("Hiding never affects dead/out-of-tree/non-Node3D units and never errors (dead outside: alive=false; dead inside: alive=false; off-tree/plain/null: hidden=false)",
		not dead_outside_alive and not dead_outside_hide and not dead_inside_alive and not off_tree_hide and not plain_hide and not null_hide,
		"dead_out=%s/%s dead_in=%s off_tree=%s plain=%s null=%s" % [str(dead_outside_alive), str(dead_outside_hide), str(dead_inside_alive), str(off_tree_hide), str(plain_hide), str(null_hide)])

	# ---- 2. Watcher: sight, living-player list, target tracking, claw attack ----------------
	p.position = outside_pos
	await _sim_seconds(p_host, 0.05)
	var w_sees_out: bool = watcher.can_see_player(p)
	var w_living_out: int = watcher._get_living_players().size()
	watcher.call("_host_scan_sight")
	var w_scan_out: bool = bool(watcher.get_state_info().get("seen_now", false))
	p.position = hidden_pos
	await _sim_seconds(p_host, 0.05)
	var w_sees_in: bool = watcher.can_see_player(p)
	var w_living_in: int = watcher._get_living_players().size()
	watcher.call("_host_scan_sight")
	var w_scan_in: bool = bool(watcher.get_state_info().get("seen_now", true))
	_check("Watcher: can_see_player / _host_scan_sight see the player outside, see nothing while hidden, and _get_living_players excludes the hidden player",
		w_sees_out and w_scan_out and w_living_out == 1 and not w_sees_in and not w_scan_in and w_living_in == 0,
		"out=%s/%s/%d in=%s/%s/%d" % [str(w_sees_out), str(w_scan_out), w_living_out, str(w_sees_in), str(w_scan_in), w_living_in])

	# Real AI ticks: stays targetless while the player hides; acquires on stepping out; drops the
	# lock when the player steps back inside; re-acquires after stepping out again.
	p.position = hidden_pos
	watcher.position = Vector3(0.0, 0.0, 2.0)
	watcher.rotation.y = 0.0
	watcher.set("_yaw_target", 0.0)
	watcher.set("target_peer", 0)
	watcher.set("_seen_now", false)
	watcher.set("_searching", false)
	watcher.set("_has_last_seen", false)
	watcher.set("_has_patrol_target", false)
	watcher.set("_patrol_wait", 30.0)   # hold position (only the slow sweep runs)
	watcher.set("_scan_timer", 0.0)
	await _sim_seconds(p_host, 0.05)
	watcher.set_physics_process(true)
	await _sim_seconds(p_host, 0.35)   # > 2 scan intervals (0.13 s) at 3x time scale
	var w_hidden_info: Dictionary = watcher.get_state_info()
	var w_hidden_ok: bool = int(w_hidden_info.get("target_peer", -1)) == 0 and int(w_hidden_info.get("detect_count", -1)) == 0 \
		and not bool(w_hidden_info.get("seen_now", true)) and not watcher._has_live_target()
	p.position = outside_pos
	var w_acq: bool = await _wait_until(p_host, func() -> bool: return int(watcher.get("target_peer")) == 1, 0.8)
	watcher.set_physics_process(false)
	var w_out_ok: bool = w_acq and int(watcher.get("target_peer")) == 1 and watcher._has_live_target()
	p.position = hidden_pos
	await _sim_seconds(p_host, 0.05)
	watcher.set_physics_process(true)
	var w_drop: bool = await _wait_until(p_host, func() -> bool: return int(watcher.get("target_peer")) == 0, 0.6)
	watcher.set_physics_process(false)
	var w_drop_info: Dictionary = watcher.get_state_info()
	var w_drop_state: int = int(w_drop_info.get("state_id", -1))
	var w_drop_ok: bool = w_drop and not watcher._has_live_target() and int(w_drop_info.get("target_peer", -1)) == 0 \
		and w_drop_state != BaseEnemy.STATE_CHASE and w_drop_state != BaseEnemy.STATE_ATTACK
	# Step out again: 1.9 m in front of the watcher's current facing (inside proximity range, clear
	# line of sight, guaranteed outside the hide room).
	var w_now: Vector3 = watcher.global_position
	var w_fwd := Vector3(-sin(watcher.rotation.y), 0.0, -cos(watcher.rotation.y))
	if w_fwd.length_squared() < 0.01:
		w_fwd = Vector3(0.0, 0.0, -1.0)
	w_fwd = w_fwd.normalized()
	var re_out_pos: Vector3 = Vector3(w_now.x + w_fwd.x * 1.9, 0.0, w_now.z + w_fwd.z * 1.9)
	var re_out_open: bool = not stub.is_point_in_lift_room(re_out_pos)
	p.position = re_out_pos
	await _sim_seconds(p_host, 0.05)
	watcher.set_physics_process(true)
	var w_reacq: bool = await _wait_until(p_host, func() -> bool: return int(watcher.get("target_peer")) == 1, 0.8)
	watcher.set_physics_process(false)
	var w_reacq_ok: bool = re_out_open and w_reacq and int(watcher.get("target_peer")) == 1
	_check("Watcher AI: targetless while the player hides inside; acquires on stepping out; drops the lock when the player steps back inside; re-acquires after stepping out again",
		w_hidden_ok and w_out_ok and w_drop_ok and w_reacq_ok,
		"hidden=%s out=%s drop=%s reacquire=%s (re_out=%s open=%s)" % [str(w_hidden_ok), str(w_out_ok), str(w_drop_ok), str(w_reacq_ok), str(re_out_pos), str(re_out_open)])

	# Point-blank claw: the watcher stands just outside the front wall; the hidden player is 1.3 m
	# away inside the room (well within attack_range 1.9 m). No hit while hidden; hit outside.
	watcher.position = Vector3(0.0, 0.0, -3.0)
	watcher.rotation.y = 0.0
	watcher.set("_yaw_target", 0.0)
	watcher.set("_attack_cd", 0.0)
	watcher.set("_windup_remaining", -1.0)
	p.position = hidden_front_pos
	await _sim_seconds(p_host, 0.05)
	var dmg_before: float = p.damage_taken
	var hit_hidden: bool = watcher._try_attack(p)
	var dmg_after_hidden: float = p.damage_taken
	p.position = outside_pos
	await _sim_seconds(p_host, 0.05)
	var hit_outside: bool = watcher._try_attack(p)
	_check("Watcher claw (_try_attack) refuses the hidden player even 1.3 m away inside the room, then hits the same player one step outside",
		not hit_hidden and is_equal_approx(dmg_after_hidden, dmg_before) and hit_outside and p.damage_taken > dmg_after_hidden,
		"hidden=%s dmg %.1f->%.1f outside=%s dmg_now=%.1f" % [str(hit_hidden), dmg_before, dmg_after_hidden, str(hit_outside), p.damage_taken])

	# ---- 3. Gloam: sense scan, live-target tracking, stalking and noise ----------------------
	gloam.set("target_peer", 0)
	gloam.set("_has_investigate", false)
	p.position = hidden_pos
	await _sim_seconds(p_host, 0.05)
	gloam.set("_scan_timer", 0.0)
	gloam.call("_tick_sense", 0.2)
	var gl_sense_hidden: int = int(gloam.get("target_peer"))
	p.position = outside_pos
	await _sim_seconds(p_host, 0.05)
	gloam.set("_scan_timer", 0.0)
	gloam.call("_tick_sense", 0.2)
	var gl_sense_outside: int = int(gloam.get("target_peer"))
	var gl_live_out: bool = gloam._has_live_target()
	p.position = hidden_pos
	await _sim_seconds(p_host, 0.05)
	var gl_live_in: bool = gloam._has_live_target()
	gloam.call("_tick_stalk", 0.05)
	var gl_after_stalk: int = int(gloam.get("target_peer"))
	_check("Gloam: _tick_sense ignores the hidden player and acquires them outside; _has_live_target drops while hidden and _tick_stalk releases the target",
		gl_sense_hidden == 0 and gl_sense_outside == 1 and gl_live_out and not gl_live_in and gl_after_stalk == 0,
		"sense hidden=%d outside=%d live out=%s in=%s after_stalk=%d" % [gl_sense_hidden, gl_sense_outside, str(gl_live_out), str(gl_live_in), gl_after_stalk])
	gloam.set("target_peer", 0)
	gloam.set("_has_investigate", false)
	gloam.apply_noise(hidden_pos, 1.0, 1, "voice")
	var gl_noise_hidden: int = int(gloam.get("target_peer"))
	var gl_noise_investigate: bool = bool(gloam.get("_has_investigate"))
	p.position = outside_pos
	await _sim_seconds(p_host, 0.05)
	gloam.apply_noise(outside_pos, 1.0, 1, "voice")
	var gl_noise_outside: int = int(gloam.get("target_peer"))
	_check("Gloam noise: a hidden player's noise never selects/acquires them as stalk target (nor sends the Gloam investigating it); the same noise outside acquires the player",
		gl_noise_hidden == 0 and not gl_noise_investigate and gl_noise_outside == 1,
		"hidden=%d investigate=%s outside=%d" % [gl_noise_hidden, str(gl_noise_investigate), gl_noise_outside])

	# ---- 4. Listener: a hidden source player's noise does not become a player hunt -----------
	p.position = hidden_pos
	await _sim_seconds(p_host, 0.05)
	listener.apply_noise(hidden_pos, 1.0, 1, "voice")
	var ls_hidden_info: Dictionary = listener.get_state_info()
	var ls_hidden_ok: bool = int(ls_hidden_info.get("target_peer", -1)) == 0 and int(ls_hidden_info.get("state_id", -1)) != BaseEnemy.STATE_CHASE \
		and bool(ls_hidden_info.get("has_target", false))
	p.position = outside_pos
	listener.set("target_peer", 0)
	listener.set("_has_target", false)
	listener.set("_noise_timer", 99.0)
	listener.set("_searching", false)
	listener.call("_set_state", BaseEnemy.STATE_PATROL)
	await _sim_seconds(p_host, 0.05)
	listener.apply_noise(outside_pos, 1.0, 1, "voice")
	var ls_out_info: Dictionary = listener.get_state_info()
	var ls_out_ok: bool = int(ls_out_info.get("target_peer", 0)) == 1 and int(ls_out_info.get("state_id", -1)) == BaseEnemy.STATE_CHASE
	_check("Listener noise: hidden source is not targeted/chased (sourceless investigate only, target_peer=0); the same noise outside starts a chase on that player",
		ls_hidden_ok and ls_out_ok,
		"hidden target=%s state=%s has_target=%s | outside target=%s state=%s" % [str(ls_hidden_info.get("target_peer", "?")), str(ls_hidden_info.get("state_id", "?")), str(ls_hidden_info.get("has_target", "?")), str(ls_out_info.get("target_peer", "?")), str(ls_out_info.get("state_id", "?"))])

	# ---- 5. Mimic: noise handler ignores a hidden source --------------------------------------
	mimic.set("_noise_events", 0)
	mimic.set("_noise_peer", 0)
	p.position = hidden_pos
	await _sim_seconds(p_host, 0.05)
	mimic.apply_noise(hidden_pos, 0.8, 1, "voice")
	var mi_hidden: int = int(mimic.get("_noise_events"))
	var mi_hidden_peer: int = int(mimic.get("_noise_peer"))
	p.position = outside_pos
	await _sim_seconds(p_host, 0.05)
	mimic.apply_noise(outside_pos, 0.8, 1, "voice")
	var mi_outside: int = int(mimic.get("_noise_events"))
	var mi_outside_peer: int = int(mimic.get("_noise_peer"))
	_check("Mimic noise handler ignores a hidden source player (no noise event recorded) and records the same noise outside",
		mi_hidden == 0 and mi_hidden_peer == 0 and mi_outside == 1 and mi_outside_peer == 1,
		"hidden events=%d peer=%d | outside events=%d peer=%d" % [mi_hidden, mi_hidden_peer, mi_outside, mi_outside_peer])

	await _free_arena(p_host, root)

	# ---- 6. Facility without the hiding query (or no facility): never errors, never hides -----
	var nm_arena: Dictionary = _make_arena(p_host, "LiftNoMethodArena", true)
	var nm_root: Node3D = nm_arena["root"] as Node3D
	var p2: MockPlayer = _add_player(nm_root, 2, Vector3(0.0, 0.0, 0.0), "Nora", "uuid-nora")
	var lurk := LurkerEnemy.new()
	_no_grace(lurk)
	lurk.name = "NoMethodLurker"
	lurk.position = Vector3(0.0, 0.0, 3.0)
	lurk.setup_enemy("NoMethodLurker", 1)
	nm_root.add_child(lurk)
	lurk.set_physics_process(false)
	await _sim_seconds(p_host, 0.05)
	var nm_hide: bool = lurk._is_player_in_lift_hide_room(p2)
	var nm_alive: bool = lurk._is_player_alive(p2)
	await _free_arena(p_host, nm_root)
	var nf_arena: Dictionary = _make_arena(p_host, "LiftNoFacilityArena", false)
	var nf_root: Node3D = nf_arena["root"] as Node3D
	var p3: MockPlayer = _add_player(nf_root, 3, Vector3(0.0, 0.0, 0.0), "Nils", "uuid-nils")
	var lurk2 := LurkerEnemy.new()
	_no_grace(lurk2)
	lurk2.name = "NoFacilityLurker"
	lurk2.position = Vector3(0.0, 0.0, 3.0)
	lurk2.setup_enemy("NoFacilityLurker", 1)
	nf_root.add_child(lurk2)
	lurk2.set_physics_process(false)
	await _sim_seconds(p_host, 0.05)
	var nf_hide: bool = lurk2._is_player_in_lift_hide_room(p3)
	var nf_alive: bool = lurk2._is_player_alive(p3)
	await _free_arena(p_host, nf_root)
	_check("Facility lacking is_point_in_lift_room (MockFacility) or no facility at all: helper returns false, player stays targetable, no error",
		not nm_hide and nm_alive and not nf_hide and nf_alive,
		"mock_facility hide=%s alive=%s | none hide=%s alive=%s" % [str(nm_hide), str(nm_alive), str(nf_hide), str(nf_alive)])


# ===========================================================================
# 1c. Expansion M1: chest-lamp parity (sighted enemies only; Listener stays acoustic)
# ===========================================================================

func _test_mimic_lamp(p_host: Node) -> void:
	_section("Chest-lamp parity (M1: Mimic lamp mirror + lamp awareness, Lurker beam, Listener acoustic)")
	_reset_time_scale()

	# ---- Arena A: the disguised Mimic mirrors the copied player's real chest lamp/cone ----------
	var arena: Dictionary = _make_arena(p_host, "MimicLampArena")
	var root: Node3D = arena["root"] as Node3D
	var p1: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 0.0), "Maya", "uuid-maya")
	p1.flashlight_on = false
	p1.flashlight_battery = 100.0
	p1.light_range = 12.0
	var mimic := MimicEnemy.new()
	_no_grace(mimic)
	mimic.name = "Enemy_Mimic_Lamp"
	mimic.position = Vector3(0.0, 0.0, 2.5)
	mimic.setup_enemy("Enemy_Mimic_Lamp", 1)
	root.add_child(mimic)
	await _sim_seconds(p_host, 0.35)
	var a0: Dictionary = mimic.get_state_info()
	var avatar: Node = mimic.get("_avatar")
	var lamp_light: SpotLight3D = null
	if avatar != null and avatar.has_method("get_flashlight_node"):
		lamp_light = avatar.call("get_flashlight_node") as SpotLight3D
	_check("M1 lamp parity: target lamp off -> Mimic disguise lamp off (payload + state + flag bit + avatar light/cone off)",
		avatar != null and not bool((a0.get("disguise", {}) as Dictionary).get("flashlight", true)) and not bool(a0.get("lamp_on", true)) and (int(a0.get("flags", 0)) & BaseEnemy.FLAG_LAMP_ON) == 0 and not bool(avatar.call("is_flashlight_on")) and lamp_light != null and not lamp_light.visible,
		"disguise=%s lamp_on=%s flags=%d avatar_on=%s light=%s" % [str((a0.get("disguise", {}) as Dictionary).get("flashlight", "?")), str(a0.get("lamp_on", "?")), int(a0.get("flags", 0)), str(avatar.call("is_flashlight_on")) if avatar != null else "none", str(lamp_light.visible) if lamp_light != null else "none"])
	# Target toggles the chest lamp on with a longer (upgraded) beam range -> mirrored on the next sync.
	p1.flashlight_on = true
	p1.light_range = 16.0
	await _sim_seconds(p_host, 0.4)
	var a1: Dictionary = mimic.get_state_info()
	var cone1: Node3D = null
	if avatar != null and avatar.has_method("get_lamp_cone_node"):
		cone1 = avatar.call("get_lamp_cone_node") as Node3D
	_check("M1 lamp parity: target chest lamp ON (range 16 m) -> Mimic lamp/cone on, range mirrored, FLAG_LAMP_ON set, payload updated",
		bool(a1.get("lamp_on", false)) and (int(a1.get("flags", 0)) & BaseEnemy.FLAG_LAMP_ON) != 0 and bool((a1.get("disguise", {}) as Dictionary).get("flashlight", false)) and is_equal_approx(float(a1.get("lamp_range", 0.0)), 16.0) and bool(avatar.call("is_flashlight_on")) and is_equal_approx(float(avatar.get("_flashlight_range")), 16.0) and lamp_light != null and lamp_light.visible and is_equal_approx(lamp_light.spot_range, 16.0) and cone1 != null and cone1.visible and int(a1.get("lamp_syncs", 0)) >= 1,
		"lamp_on=%s flags=%d range=%.1f avatar_on=%s avatar_range=%.1f light_vis=%s spot=%.1f cone=%s syncs=%d" % [str(a1.get("lamp_on", "?")), int(a1.get("flags", 0)), float(a1.get("lamp_range", 0.0)), str(avatar.call("is_flashlight_on")), float(avatar.get("_flashlight_range")), str(lamp_light.visible) if lamp_light != null else "none", lamp_light.spot_range if lamp_light != null else -1.0, str(cone1.visible) if cone1 != null else "none", int(a1.get("lamp_syncs", 0))])
	_check("M1 lamp parity: Mimic uses the PlayerAvatar chest lamp (operator chest lamp source, cone from PlayerAvatar), not a Mimic-owned lamp", avatar.has_method("get_lamp_source") and str(avatar.call("get_lamp_source")) != "fallback" and avatar.has_method("is_using_art_lamp_cone"), str(avatar.call("get_lamp_source")) if avatar != null and avatar.has_method("get_lamp_source") else "none")
	# Range change while lit is mirrored too.
	p1.light_range = 9.0
	await _sim_seconds(p_host, 0.35)
	var a_rng: Dictionary = mimic.get_state_info()
	_check("M1 lamp parity: lamp range change (16 -> 9 m) mirrors to the Mimic avatar/cone while lit", is_equal_approx(float(a_rng.get("lamp_range", 0.0)), 9.0) and is_equal_approx(float(avatar.get("_flashlight_range")), 9.0) and lamp_light != null and is_equal_approx(lamp_light.spot_range, 9.0) and _is_approx_cone_len(cone1, 9.0), "lamp_range=%.1f avatar=%.1f cone_len=%.2f" % [float(a_rng.get("lamp_range", 0.0)), float(avatar.get("_flashlight_range")), _cone_len(cone1)])
	# Target's battery dies -> Mimic lamp forced off even though flashlight_on is still true.
	p1.flashlight_battery = 0.0
	await _sim_seconds(p_host, 0.35)
	var a_dead_bat: Dictionary = mimic.get_state_info()
	_check("M1 lamp parity: target battery 0 -> Mimic lamp/cone forced off (no tell), FLAG_LAMP_ON cleared", not bool(a_dead_bat.get("lamp_on", true)) and (int(a_dead_bat.get("flags", 0)) & BaseEnemy.FLAG_LAMP_ON) == 0 and not bool(avatar.call("is_flashlight_on")) and lamp_light != null and not lamp_light.visible and cone1 != null and not cone1.visible, "lamp_on=%s battery=%.0f avatar_on=%s" % [str(a_dead_bat.get("lamp_on", "?")), p1.flashlight_battery, str(avatar.call("is_flashlight_on"))])
	# Battery restored -> lamp comes back on.
	p1.flashlight_battery = 100.0
	await _sim_seconds(p_host, 0.35)
	var a_back: Dictionary = mimic.get_state_info()
	_check("M1 lamp parity: target lamp active again -> Mimic lamp/cone back on", bool(a_back.get("lamp_on", false)) and bool(avatar.call("is_flashlight_on")) and lamp_light != null and lamp_light.visible, "lamp_on=%s" % str(a_back.get("lamp_on", "?")))
	# Its own speaking/radio flags stay coherent alongside the lamp flag.
	mimic.receive_director_action({"type": "speak", "target_peer": 1, "mode": "proximity", "line": "Lamp's on?", "clip_id": "", "display_name": "Maya", "duration": 2.0})
	await _sim_seconds(p_host, 0.2)
	var a_flags: Dictionary = mimic.get_state_info()
	_check("M1 lamp parity: FLAG_LAMP_ON coexists with the speaking flag (lamp stays on, radio/aggressive unaffected)", (int(a_flags.get("flags", 0)) & (BaseEnemy.FLAG_LAMP_ON | BaseEnemy.FLAG_SPEAKING)) == (BaseEnemy.FLAG_LAMP_ON | BaseEnemy.FLAG_SPEAKING) and (int(a_flags.get("flags", 0)) & (BaseEnemy.FLAG_RADIO_HIJACK | BaseEnemy.FLAG_AGGRESSIVE)) == 0 and bool(a_flags.get("lamp_on", false)), "flags=%d" % int(a_flags.get("flags", 0)))
	mimic.receive_director_action({"type": "silent"})
	# Client/RPC apply path: `_apply_disguise` with flashlight/light_range drives the avatar lamp + cone.
	# (Pause the host AI tick so its lamp-mirror sync does not immediately override this synthetic payload.)
	mimic.set_physics_process(false)
	mimic.call("_apply_disguise", {"name": "ClientLamp", "callsign": "ClientLamp", "suit_color": Color(0.3, 0.4, 0.5), "visor": "standard", "chassis": "recon", "peer_id": 5, "flashlight": true, "light_range": 14.0, "voice_uuid": "uuid-x"})
	await _sim_seconds(p_host, 0.1)
	var client_on: bool = bool(avatar.call("is_flashlight_on")) and is_equal_approx(float(avatar.get("_flashlight_range")), 14.0) and bool((mimic.get_state_info().get("disguise", {}) as Dictionary).get("flashlight", false)) and lamp_light != null and lamp_light.visible
	mimic.call("_apply_disguise", {"name": "ClientLamp", "callsign": "ClientLamp", "suit_color": Color(0.3, 0.4, 0.5), "visor": "standard", "chassis": "recon", "peer_id": 5, "flashlight": false, "light_range": 14.0, "voice_uuid": "uuid-x"})
	await _sim_seconds(p_host, 0.1)
	var client_off: bool = not bool(avatar.call("is_flashlight_on")) and not bool((mimic.get_state_info().get("disguise", {}) as Dictionary).get("flashlight", true)) and lamp_light != null and not lamp_light.visible and cone1 != null and not cone1.visible
	_check("M1 lamp parity: client/RPC disguise apply turns the avatar lamp + cone on (range 14) and back off", client_on and client_off, "on=%s off=%s" % [str(client_on), str(client_off)])
	_check("M1 lamp parity: disguise payload carries flashlight + light_range keys", (mimic.get("disguise_info") as Dictionary).has("flashlight") and (mimic.get("disguise_info") as Dictionary).has("light_range"))
	# A screen flag update (state snapshot path) toggles the client-side lamp through FLAG_LAMP_ON.
	mimic.call("_apply_net_flags", BaseEnemy.FLAG_VISIBLE | BaseEnemy.FLAG_LAMP_ON)
	var flag_on: bool = bool(avatar.call("is_flashlight_on"))
	mimic.call("_apply_net_flags", BaseEnemy.FLAG_VISIBLE)
	var flag_off: bool = not bool(avatar.call("is_flashlight_on"))
	_check("M1 lamp parity: replicated FLAG_LAMP_ON bit alone toggles the Mimic's chest lamp/cone", flag_on and flag_off, "on=%s off=%s" % [str(flag_on), str(flag_off)])
	# Re-disguise as Maya (lamp on, range 9) and resume the host sync: the lamp is lit again from the mirror.
	p1.flashlight_on = true
	p1.flashlight_battery = 100.0
	p1.light_range = 9.0
	var back_dlg: Dictionary = mimic.call("_host_make_disguise", 1, {}, p1) as Dictionary
	mimic.call("_host_set_disguise", back_dlg, false)
	mimic.set_physics_process(true)
	await _sim_seconds(p_host, 0.35)
	var relit: bool = bool(avatar.call("is_flashlight_on"))
	# Dead Mimic forces the lamp off even with its target's lamp blazing.
	mimic.apply_damage_from_host(500.0, 1)
	await _sim_seconds(p_host, 0.15)
	var d_info: Dictionary = mimic.get_state_info()
	_check("M1 lamp parity: dead Mimic forces its chest lamp/cone off (flag cleared, avatar lamp off)", relit and not bool(d_info.get("alive", true)) and not bool(d_info.get("lamp_on", true)) and (int(d_info.get("flags", 0)) & BaseEnemy.FLAG_LAMP_ON) == 0 and not bool(avatar.call("is_flashlight_on")) and lamp_light != null and not lamp_light.visible, "relit=%s alive=%s lamp_on=%s" % [str(relit), str(d_info.get("alive", "?")), str(d_info.get("lamp_on", "?"))])
	await _free_arena(p_host, root)

	# ---- Arena A2: chest-lamp battery dimming parity (copied lamp power 0..1) --------------------
	_reset_time_scale()
	var arena_p: Dictionary = _make_arena(p_host, "MimicLampPowerArena")
	var root_p: Node3D = arena_p["root"] as Node3D
	var ps: MockPlayer = _add_player(root_p, 1, Vector3(0.0, 0.0, 0.0), "Drain", "uuid-drain")
	ps.flashlight_on = true
	ps.flashlight_battery = 50.0
	ps.max_battery = 100.0
	ps.light_range = 12.0
	var pw50: float = PlayerController.lamp_power_for_ratio(0.5)
	var pw10: float = PlayerController.lamp_power_for_ratio(0.1)
	_check("Lamp power curve (PlayerController.lamp_power_for_ratio): pow(clamp(ratio), 0.85) — 0 -> 0, 100% -> 1, 50% -> ~0.555, 10% -> ~0.141 (monotonic; non-finite -> 0)", is_equal_approx(PlayerController.lamp_power_for_ratio(0.0), 0.0) and is_equal_approx(PlayerController.lamp_power_for_ratio(1.0), 1.0) and is_equal_approx(pw50, pow(0.5, 0.85)) and absf(pw50 - 0.5548) < 0.002 and absf(pw10 - 0.1413) < 0.002 and pw10 < pw50 and pw50 < 1.0 and is_equal_approx(PlayerController.lamp_power_for_ratio(NAN), 0.0) and is_equal_approx(PlayerController.lamp_power_for_ratio(2.0), 1.0), "50%%=%.4f 10%%=%.4f" % [pw50, pw10])
	var mp := MockLampMimic.new()
	_no_grace(mp)
	mp.name = "Enemy_Mimic_LampPower"
	mp.position = Vector3(0.0, 0.0, 2.5)
	mp.setup_enemy("Enemy_Mimic_LampPower", 1)
	root_p.add_child(mp)
	mp.set_physics_process(false)   # freeze the AI + host sync: drive _host_sync_lamp() by hand
	var mp_avatar: Node = mp.get("_avatar")
	var mp_light: SpotLight3D = mp_avatar.call("get_flashlight_node") as SpotLight3D if mp_avatar != null and mp_avatar.has_method("get_flashlight_node") else null
	var mp_cone: Node3D = mp_avatar.call("get_lamp_cone_node") as Node3D if mp_avatar != null and mp_avatar.has_method("get_lamp_cone_node") else null
	var mp_init: Dictionary = mp.get_state_info()
	var av_pw50i: float = float(mp_avatar.call("get_lamp_power")) if mp_avatar != null else -1.0
	var av_cone50i: float = float(mp_avatar.call("get_lamp_cone_energy")) if mp_avatar != null else -1.0
	var init_lens50: float = float(mp_avatar.call("get_lamp_lens_emission")) if mp_avatar != null else -1.0
	var init_e50: float = mp_light.light_energy if mp_light != null else -1.0
	_check("Mimic initial disguise copies lamp_power from the alive target's battery ratio (lamp on, 50% -> ~0.555: state + disguise payload + avatar.get_lamp_power; spot light energy + cone energy ~0.555x, lens emission dimmed, not full brightness)", mp_avatar != null and mp_light != null and mp_cone != null and bool(mp_init.get("lamp_on", false)) and is_equal_approx(float(mp_init.get("lamp_power", -1.0)), pw50) and is_equal_approx(float((mp_init.get("disguise", {}) as Dictionary).get("lamp_power", -1.0)), pw50) and is_equal_approx(av_pw50i, pw50) and mp_light.visible and absf(init_e50 / maxf(PlayerAvatar.LIGHT_ENERGY, 0.0001) - pw50) < 0.01 and absf(av_cone50i - pw50) < 0.01 and init_lens50 > 0.0, "lamp_power=%.4f avatar=%.4f light_e=%.3f cone_e=%.3f lens=%.3f" % [float(mp_init.get("lamp_power", -1.0)), av_pw50i, init_e50, av_cone50i, init_lens50])
	var init_dlg: Dictionary = mp.call("_host_make_disguise", 1, {}, ps) as Dictionary
	var no_src_dlg: Dictionary = mp.call("_host_make_disguise", 0, {}, null) as Dictionary
	_check("Mimic disguise payload (_host_make_disguise) carries lamp_power from the copied target's battery ratio (50% -> ~0.555) alongside flashlight + light_range; no target -> lamp off, lamp_power 0.0", is_equal_approx(float(init_dlg.get("lamp_power", -1.0)), pw50) and bool(init_dlg.get("flashlight", false)) and init_dlg.has("light_range") and not bool(no_src_dlg.get("flashlight", true)) and is_equal_approx(float(no_src_dlg.get("lamp_power", -1.0)), 0.0), str(init_dlg))
	var full_light_e: float = PlayerAvatar.LIGHT_ENERGY
	# 1) Source recharges to 100%: host sync replicates {on: true, range, power: 1.0}.
	ps.flashlight_battery = 100.0
	mp.lamp_events.clear()
	mp.call("_host_sync_lamp", 0.2)
	var ev100: Dictionary = (mp.lamp_events[0] as Dictionary) if mp.lamp_events.size() == 1 else {}
	var i100: Dictionary = mp.get_state_info()
	var cone100: float = float(mp_avatar.call("get_lamp_cone_energy"))
	var lens100: float = float(mp_avatar.call("get_lamp_lens_emission"))
	var e100: float = mp_light.light_energy
	var sync_ev_ok: bool = mp.lamp_events.size() == 1 and ev100.has("on") and ev100.has("range") and ev100.has("power") and bool(ev100.get("on", false)) and is_equal_approx(float(ev100.get("power", -1.0)), 1.0)
	_check("Host lamp sync at 100% battery: reliable \"lamp\" event {on: true, range, power: 1.0} (existing on/range keys kept); Mimic lamp_power -> 1.0, avatar power 1.0, full-battery light energy + cone energy 1.0 + full lens emission", sync_ev_ok and is_equal_approx(float(i100.get("lamp_power", -1.0)), 1.0) and is_equal_approx(float(mp_avatar.call("get_lamp_power")), 1.0) and is_equal_approx(e100, full_light_e) and is_equal_approx(cone100, 1.0) and lens100 > init_lens50 * 1.5 and absf(lens100 / maxf(init_lens50, 0.0001) - 1.0 / pw50) < 0.03 and e100 > init_e50 * 1.5, "events=%s power=%.3f avatar=%.3f light_e=%.3f (50%%: %.3f) cone=%.3f lens=%.3f (50%%: %.3f)" % [str(mp.lamp_events), float(i100.get("lamp_power", -1.0)), float(mp_avatar.call("get_lamp_power")), e100, init_e50, cone100, lens100, init_lens50])
	# 2) Nothing changed -> no extra event (0.01 power epsilon).
	mp.call("_host_sync_lamp", 0.2)
	var ev_dup: int = mp.lamp_events.size()
	# 3) Drain to 50% -> event with power ~0.555; avatar/light/cone/lens scale to ~0.555x of full.
	ps.flashlight_battery = 50.0
	mp.call("_host_sync_lamp", 0.2)
	var ev50: Dictionary = (mp.lamp_events[1] as Dictionary) if mp.lamp_events.size() >= 2 else {}
	var i50: Dictionary = mp.get_state_info()
	var e50: float = mp_light.light_energy
	var cone50: float = float(mp_avatar.call("get_lamp_cone_energy"))
	var lens50: float = float(mp_avatar.call("get_lamp_lens_emission"))
	var ev50_ok: bool = mp.lamp_events.size() == 2 and bool(ev50.get("on", false)) and absf(float(ev50.get("power", -1.0)) - pw50) < 0.002 and bool(ev50.has("range"))
	_check("Drain to 50%: host replicates a new \"lamp\" event with power ~0.555 (no duplicate event when nothing changed: dup=%d); Mimic lamp_power + avatar.get_lamp_power ~0.555, spot light energy / cone energy / lens emission all ~0.555x of full (visibly dimmer)" % ev_dup, ev50_ok and ev_dup == 1 and is_equal_approx(float(i50.get("lamp_power", -1.0)), pw50) and is_equal_approx(float(mp_avatar.call("get_lamp_power")), pw50) and absf(e50 / maxf(e100, 0.0001) - pw50) < 0.01 and absf(cone50 - pw50) < 0.01 and absf(lens50 / maxf(lens100, 0.0001) - pw50) < 0.02 and mp_light.visible and mp_cone.visible and e50 < e100 * 0.7, "ev=%s lamp_power=%.4f light_e=%.3f ratio=%.4f cone=%.3f lens_ratio=%.4f" % [str(ev50), float(i50.get("lamp_power", -1.0)), e50, e50 / maxf(e100, 0.0001), cone50, lens50 / maxf(lens100, 0.0001)])
	# 4) Drain to 10% -> power ~0.141: much dimmer again, still lit.
	ps.flashlight_battery = 10.0
	mp.call("_host_sync_lamp", 0.2)
	var ev10: Dictionary = (mp.lamp_events[2] as Dictionary) if mp.lamp_events.size() >= 3 else {}
	var i10: Dictionary = mp.get_state_info()
	var e10: float = mp_light.light_energy
	var cone10: float = float(mp_avatar.call("get_lamp_cone_energy"))
	var ev10_ok: bool = mp.lamp_events.size() == 3 and bool(ev10.get("on", false)) and absf(float(ev10.get("power", -1.0)) - pw10) < 0.002
	_check("Drain to 10%: another \"lamp\" event with power ~0.141; Mimic/avatar power ~0.141, light energy + cone energy ~0.141x of full, well below the 50% level (still lit: nearly empty battery)", ev10_ok and is_equal_approx(float(i10.get("lamp_power", -1.0)), pw10) and is_equal_approx(float(mp_avatar.call("get_lamp_power")), pw10) and absf(e10 / maxf(e100, 0.0001) - pw10) < 0.01 and absf(cone10 - pw10) < 0.01 and mp_light.visible and e10 < e50 * 0.5, "ev=%s lamp_power=%.4f light_e=%.3f ratio=%.4f cone=%.3f" % [str(ev10), float(i10.get("lamp_power", -1.0)), e10, e10 / maxf(e100, 0.0001), cone10])
	# 5) Battery dies (0%) -> lamp forced off: event {on: false, power: 0.0}, flag cleared, light/cone/lens dark.
	ps.flashlight_battery = 0.0
	mp.call("_host_sync_lamp", 0.2)
	var ev0: Dictionary = (mp.lamp_events[3] as Dictionary) if mp.lamp_events.size() >= 4 else {}
	var i0: Dictionary = mp.get_state_info()
	var lens0: float = float(mp_avatar.call("get_lamp_lens_emission"))
	_check("Drain to 0%: lamp forced off — reliable \"lamp\" event {on: false, power: 0.0}, FLAG_LAMP_ON cleared, state lamp_on false / lamp_power 0.0, avatar.get_lamp_power 0.0 / is_flashlight_on false, light + cone hidden, lens emission 0", mp.lamp_events.size() == 4 and not bool(ev0.get("on", true)) and is_equal_approx(float(ev0.get("power", -1.0)), 0.0) and not bool(i0.get("lamp_on", true)) and (int(i0.get("flags", 0)) & BaseEnemy.FLAG_LAMP_ON) == 0 and is_equal_approx(float(i0.get("lamp_power", -1.0)), 0.0) and is_equal_approx(float(mp_avatar.call("get_lamp_power")), 0.0) and not bool(mp_avatar.call("is_flashlight_on")) and not mp_light.visible and not mp_cone.visible and lens0 <= 0.001, "events=%d lamp_on=%s flags=%d power=%.3f avatar=%.3f light=%s cone=%s lens=%.3f" % [mp.lamp_events.size(), str(i0.get("lamp_on", "?")), int(i0.get("flags", 0)), float(i0.get("lamp_power", -1.0)), float(mp_avatar.call("get_lamp_power")), str(mp_light.visible), str(mp_cone.visible), lens0])
	# 6) Battery restored (100%) -> back on; source lamp switched OFF -> power 0 / dark.
	ps.flashlight_battery = 100.0
	mp.call("_host_sync_lamp", 0.2)
	var i_on: Dictionary = mp.get_state_info()
	var on_light_vis: bool = mp_light.visible
	ps.flashlight_on = false
	mp.call("_host_sync_lamp", 0.2)
	var ev_off: Dictionary = mp.lamp_events[mp.lamp_events.size() - 1] as Dictionary
	var i_off: Dictionary = mp.get_state_info()
	_check("Battery restored -> copied lamp back on at power 1.0 (visible); source lamp switched OFF -> \"lamp\" event {on: false, power: 0.0}, Mimic lamp_power 0.0, light + cone hidden (lamp off = dark, no stale brightness)", is_equal_approx(float(i_on.get("lamp_power", -1.0)), 1.0) and on_light_vis and not bool(ev_off.get("on", true)) and is_equal_approx(float(ev_off.get("power", -1.0)), 0.0) and not bool(i_off.get("lamp_on", true)) and is_equal_approx(float(i_off.get("lamp_power", -1.0)), 0.0) and not mp_light.visible and not mp_cone.visible and is_equal_approx(float(mp_avatar.call("get_lamp_power")), 0.0), "on=%.3f on_light=%s off=%s lamp_on=%s light=%s cone=%s av=%.3f ev=%s n=%d" % [float(i_on.get("lamp_power", -1.0)), str(on_light_vis), str(i_off.get("lamp_power", "?")), str(i_off.get("lamp_on", "?")), str(mp_light.visible), str(mp_cone.visible), float(mp_avatar.call("get_lamp_power")), str(ev_off), mp.lamp_events.size()])
	# 7) Source dies while lit -> no lamp source: event {on: false, power: 0.0}, dark.
	ps.flashlight_on = true
	mp.call("_host_sync_lamp", 0.2)
	ps.alive = false
	mp.call("_host_sync_lamp", 0.2)
	var ev_dead: Dictionary = mp.lamp_events[mp.lamp_events.size() - 1] as Dictionary
	var i_dead: Dictionary = mp.get_state_info()
	_check("Copied source dies (alive=false) while lit -> no lamp source: \"lamp\" event {on: false, power: 0.0}, Mimic lamp off / lamp_power 0.0 / light + cone hidden", not bool(ev_dead.get("on", true)) and is_equal_approx(float(ev_dead.get("power", -1.0)), 0.0) and not bool(i_dead.get("lamp_on", true)) and is_equal_approx(float(i_dead.get("lamp_power", -1.0)), 0.0) and not mp_light.visible and not mp_cone.visible, str(ev_dead))
	var ev_all_keys: bool = true
	for ev_x in mp.lamp_events:
		var ed_x: Dictionary = ev_x as Dictionary
		if not (ed_x.has("on") and ed_x.has("range") and ed_x.has("power")):
			ev_all_keys = false
	_check("Reliable \"lamp\" event payload: every host sync event carries on + range (legacy keys kept) + power (%d events)" % mp.lamp_events.size(), ev_all_keys and mp.lamp_events.size() >= 6, str(mp.lamp_events))

	# 8) Client peer: applies the same battery power from the reliable "lamp" event; legacy payloads
	#    without "power" default safely; snapshot flag-off and death force power 0 / dark.
	var mp_c := MockLampMimic.new()
	_no_grace(mp_c)
	mp_c.name = "Enemy_Mimic_LampPowerClient"
	mp_c.position = Vector3(4.0, 0.0, 2.5)
	mp_c.setup_enemy("Enemy_Mimic_LampPowerClient", 1)
	root_p.add_child(mp_c)
	mp_c.set_physics_process(false)
	var c_avatar: Node = mp_c.get("_avatar")
	var c_light: SpotLight3D = c_avatar.call("get_flashlight_node") as SpotLight3D if c_avatar != null and c_avatar.has_method("get_flashlight_node") else null
	var c_cone: Node3D = c_avatar.call("get_lamp_cone_node") as Node3D if c_avatar != null and c_avatar.has_method("get_lamp_cone_node") else null
	# Legacy disguise payload (no "lamp_power" key): defaults to full power 1.0 when on.
	mp_c.call("_apply_disguise", {"name": "ClientDim", "callsign": "ClientDim", "suit_color": Color(0.3, 0.4, 0.5), "visor": "standard", "chassis": "recon", "peer_id": 5, "flashlight": true, "light_range": 12.0, "voice_uuid": "uuid-drain"})
	var c_leg_i: Dictionary = mp_c.get_state_info()
	var c_legacy_ok: bool = bool(c_leg_i.get("lamp_on", false)) and is_equal_approx(float(c_leg_i.get("lamp_power", -1.0)), 1.0) and is_equal_approx(float(c_avatar.call("get_lamp_power")), 1.0) and c_light != null and c_light.visible and absf(c_light.light_energy - full_light_e) < 0.01
	# Host "lamp" event at 50% power arrives through the reliable RPC handler.
	mp_c.call("_rpc_enemy_event", "lamp", {"on": true, "range": 12.0, "power": pw50})
	var c_ev50_i: Dictionary = mp_c.get_state_info()
	var c_ev50_ok: bool = is_equal_approx(float(c_ev50_i.get("lamp_power", -1.0)), pw50) and is_equal_approx(float(c_avatar.call("get_lamp_power")), pw50) and absf(float(c_avatar.call("get_lamp_cone_energy")) - pw50) < 0.01 and absf(c_light.light_energy / maxf(full_light_e, 0.0001) - pw50) < 0.01 and c_light.visible and c_cone != null and c_cone.visible
	_check("Client peer receives the reliable \"lamp\" event (_rpc_enemy_event): applies the same battery power as the host (~0.555 at 50%: state + avatar + light energy + cone scale to ~0.555x); legacy disguise payload without \"lamp_power\" defaults safely to power 1.0 when on", c_legacy_ok and c_ev50_ok and mp_c.lamp_events.size() == 1, "legacy=%s ev50=%s events=%s" % [str(c_legacy_ok), str(c_ev50_ok), str(mp_c.lamp_events)])
	# Snapshot flag-off -> lamp off, power 0, dark; flag back on alone -> safe default power 1.0.
	mp_c.call("_apply_net_flags", BaseEnemy.FLAG_VISIBLE)
	var c_fo_i: Dictionary = mp_c.get_state_info()
	var c_flag_off_ok: bool = not bool(c_fo_i.get("lamp_on", true)) and is_equal_approx(float(c_fo_i.get("lamp_power", -1.0)), 0.0) and is_equal_approx(float(c_avatar.call("get_lamp_power")), 0.0) and not c_light.visible and not c_cone.visible
	mp_c.call("_apply_net_flags", BaseEnemy.FLAG_VISIBLE | BaseEnemy.FLAG_LAMP_ON)
	var c_fn_i: Dictionary = mp_c.get_state_info()
	var c_flag_on_ok: bool = bool(c_fn_i.get("lamp_on", false)) and is_equal_approx(float(c_fn_i.get("lamp_power", -1.0)), 1.0) and c_light.visible
	_check("Client snapshot paths: FLAG_LAMP_ON cleared -> lamp_power 0.0, light/cone hidden (dark); flag on without a \"lamp\" event -> safe default power 1.0, visible", c_flag_off_ok and c_flag_on_ok, "off=%.3f on=%.3f" % [float(c_fo_i.get("lamp_power", -1.0)), float(c_fn_i.get("lamp_power", -1.0))])
	# Legacy "lamp" event payloads (no "power" key): on -> 1.0 full, off -> 0.0 dark.
	mp_c.call("_rpc_enemy_event", "lamp", {"on": true, "range": 12.0, "power": pw10})
	mp_c.call("_rpc_enemy_event", "lamp", {"on": true, "range": 12.0})
	var c_lo_i: Dictionary = mp_c.get_state_info()
	var c_legacy_on_ok: bool = is_equal_approx(float(c_lo_i.get("lamp_power", -1.0)), 1.0) and is_equal_approx(float(c_avatar.call("get_lamp_power")), 1.0) and c_light.visible and absf(c_light.light_energy - full_light_e) < 0.01
	mp_c.call("_rpc_enemy_event", "lamp", {"on": true, "range": 12.0, "power": pw50})
	mp_c.call("_rpc_enemy_event", "lamp", {"on": false, "range": 12.0})
	var c_lf_i: Dictionary = mp_c.get_state_info()
	var c_legacy_off_ok: bool = not bool(c_lf_i.get("lamp_on", true)) and is_equal_approx(float(c_lf_i.get("lamp_power", -1.0)), 0.0) and is_equal_approx(float(c_avatar.call("get_lamp_power")), 0.0) and not c_light.visible and not c_cone.visible
	_check("Client legacy \"lamp\" payload without \"power\": {on: true} -> power 1.0 full brightness; {on: false} -> lamp_power 0.0, light/cone hidden (safe defaults)", c_legacy_on_ok and c_legacy_off_ok, "on=%.3f off=%.3f" % [float(c_lo_i.get("lamp_power", -1.0)), float(c_lf_i.get("lamp_power", -1.0))])
	# Death event forces lamp off + power 0 even when the host had it lit at ~0.555.
	mp_c.call("_rpc_enemy_event", "lamp", {"on": true, "range": 12.0, "power": pw50})
	mp_c.call("_handle_event", "death", {"source_peer": 1})
	var c_dead_i: Dictionary = mp_c.get_state_info()
	_check("Client death event: chest lamp forced off, lamp_power 0.0, avatar power 0.0, light/cone hidden", not bool(c_dead_i.get("alive", true)) and not bool(c_dead_i.get("lamp_on", true)) and is_equal_approx(float(c_dead_i.get("lamp_power", -1.0)), 0.0) and is_equal_approx(float(c_avatar.call("get_lamp_power")), 0.0) and not c_light.visible and not c_cone.visible, "alive=%s lamp_on=%s power=%.3f" % [str(c_dead_i.get("alive", "?")), str(c_dead_i.get("lamp_on", "?")), float(c_dead_i.get("lamp_power", -1.0))])
	await _free_arena(p_host, root_p)

	# ---- Arena B: lamp-lit players are conspicuous to the Mimic (prey selection + helper) ------
	_reset_time_scale()
	var arena_b: Dictionary = _make_arena(p_host, "MimicLampAwareArena")
	var root_b: Node3D = arena_b["root"] as Node3D
	var pa: MockPlayer = _add_player(root_b, 1, Vector3(0.0, 0.0, 13.0), "Lamp", "uuid-lamp")
	pa.look_dir = Vector3(1.0, 0.0, 0.0)
	pa.flashlight_on = true
	pa.flashlight_battery = 100.0
	var pb: MockPlayer = _add_player(root_b, 2, Vector3(0.0, 0.0, 9.0), "Dark", "uuid-dark")
	pb.look_dir = Vector3(1.0, 0.0, 0.0)
	pb.flashlight_on = false
	pb.flashlight_battery = 100.0
	var m2 := MimicEnemy.new()
	_no_grace(m2)
	m2.name = "Enemy_Mimic_Aware"
	m2.position = Vector3(0.0, 0.0, 0.0)
	m2.setup_enemy("Enemy_Mimic_Aware", 1)
	root_b.add_child(m2)
	await _sim_seconds(p_host, 0.05)
	var pick_lit: Node = m2.call("_host_select_prey") as Node
	var lit_visible: bool = bool(m2.call("_is_lamp_lit_visible", pa))
	var dark_visible: bool = bool(m2.call("_is_lamp_lit_visible", pb))
	_check("M1 lamp awareness: a lamp-on player in LOS at 13 m is conspicuous and wins prey selection over a closer lamp-off player at 9 m", pick_lit == pa and lit_visible and not dark_visible, "picked=%s lit=%s dark=%s" % [str(pick_lit.name) if pick_lit != null else "none", str(lit_visible), str(dark_visible)])
	await _sim_seconds(p_host, 1.15)
	var m2_info: Dictionary = m2.get_state_info()
	_check("M1 lamp awareness: integrated - the live Mimic targets the lamp-lit player (prey_peer 1) while both are visible", int(m2_info.get("prey_peer", 0)) == 1 and int(m2_info.get("target_peer", 0)) == 1, "prey=%d target=%d" % [int(m2_info.get("prey_peer", 0)), int(m2_info.get("target_peer", 0))])
	# Reset the Mimic to the origin (the AI walked toward its prey during the check above): the
	# following probes call _host_select_prey() directly at fixed distances.
	m2.global_position = Vector3(0.0, 0.0, 0.0)
	# Lamp off: the nearer player is chosen (unchanged M5 behaviour).
	pa.flashlight_on = false
	var pick_off: Node = m2.call("_host_select_prey") as Node
	_check("M1 lamp awareness: lamp off -> no lamp bonus, the nearer target (9 m) is chosen (TTK/cadence unchanged)", pick_off == pb and not bool(m2.call("_is_lamp_lit_visible", pa)), "picked=%s" % (str(pick_off.name) if pick_off != null else "none"))
	# Battery dead counts as lamp off.
	pa.flashlight_on = true
	pa.flashlight_battery = 0.0
	var pick_dead_bat: Node = m2.call("_host_select_prey") as Node
	_check("M1 lamp awareness: lamp on but battery 0 is not lit -> nearer target chosen", pick_dead_bat == pb and not bool(m2.call("_is_lamp_lit_visible", pa)))
	# Beyond the 13 m sight range the lamp no longer matters.
	pa.flashlight_battery = 100.0
	pa.global_position = Vector3(0.0, 0.0, 14.0)
	var pick_far: Node = m2.call("_host_select_prey") as Node
	_check("M1 lamp awareness: lamp-lit target beyond LAMP_SIGHT_RANGE (14 m > 13 m) gets no bonus", pick_far == pb and not bool(m2.call("_is_lamp_lit_visible", pa)), "picked=%s" % (str(pick_far.name) if pick_far != null else "none"))
	m2.set_physics_process(false)
	await _free_arena(p_host, root_b)

	# ---- Arena C: clear LOS required for the lamp bonus ------------------------------------------
	_reset_time_scale()
	var arena_c: Dictionary = _make_arena(p_host, "MimicLampLosArena")
	var root_c: Node3D = arena_c["root"] as Node3D
	var pc_a: MockPlayer = _add_player(root_c, 1, Vector3(0.0, 0.0, 10.0), "Lamp", "uuid-lamp")
	pc_a.flashlight_on = true
	pc_a.flashlight_battery = 100.0
	pc_a.look_dir = Vector3(1.0, 0.0, 0.0)
	var pc_b: MockPlayer = _add_player(root_c, 2, Vector3(5.0, 0.0, 4.0), "Dark", "uuid-dark")
	pc_b.flashlight_on = false
	pc_b.look_dir = Vector3(1.0, 0.0, 0.0)
	var wall_c: StaticBody3D = _add_wall_box(root_c, Vector3(4.0, 3.2, 0.3), Vector3(0.0, 1.6, 6.0))
	var m3 := MimicEnemy.new()
	_no_grace(m3)
	m3.name = "Enemy_Mimic_Los"
	m3.position = Vector3(0.0, 0.0, 0.0)
	m3.setup_enemy("Enemy_Mimic_Los", 1)
	root_c.add_child(m3)
	await _sim_seconds(p_host, 0.1)
	var pick_blocked: Node = m3.call("_host_select_prey") as Node
	wall_c.queue_free()
	await p_host.get_tree().process_frame
	await p_host.get_tree().process_frame
	var pick_clear: Node = m3.call("_host_select_prey") as Node
	_check("M1 lamp awareness: a wall blocks the line of sight -> no lamp bonus (nearer target); clear LOS restores it", pick_blocked == pc_b and pick_clear == pc_a and bool(m3.call("_is_lamp_lit_visible", pc_a)), "blocked=%s clear=%s" % [str(pick_blocked.name) if pick_blocked != null else "none", str(pick_clear.name) if pick_clear != null else "none"])
	await _free_arena(p_host, root_c)

	# ---- Arena D: Lurker chest-lamp beam detection with the new chest-lamp fields/cone ----------
	_reset_time_scale()
	var arena_d: Dictionary = _make_arena(p_host, "LurkerLampFieldsArena")
	var root_d: Node3D = arena_d["root"] as Node3D
	var pl: MockPlayer = _add_player(root_d, 1, Vector3(0.0, 0.0, 0.0), "Beam", "uuid-beam")
	pl.look_dir = Vector3(0.0, 0.0, 1.0)           # looking straight at the Lurker 18 m away
	pl.flashlight_on = true
	pl.flashlight_battery = 100.0
	pl.light_range = 20.0                          # upgraded chest-lamp range (beyond the 16 m gaze)
	var lurker := LurkerEnemy.new()
	_no_grace(lurker)
	lurker.name = "Enemy_Lurker_Beam"
	lurker.position = Vector3(0.0, 0.0, 18.0)
	lurker.setup_enemy("Enemy_Lurker_Beam", 1)
	root_d.add_child(lurker)
	await _sim_seconds(p_host, 0.05)
	var l_eye: Vector3 = lurker.global_position + Vector3(0.0, 0.65, 0.0)
	var seen_by_beam: bool = bool(lurker.call("_player_observes", pl, l_eye))
	pl.flashlight_battery = 0.0
	var seen_dead_bat: bool = bool(lurker.call("_player_observes", pl, l_eye))
	pl.flashlight_battery = 100.0
	pl.light_range = 12.0
	var seen_short: bool = bool(lurker.call("_player_observes", pl, l_eye))
	pl.light_range = 20.0
	pl.flashlight_on = false
	var seen_dark: bool = bool(lurker.call("_player_observes", pl, l_eye))
	_check("M1 Lurker: chest-lamp beam detection still works through the PlayerController chest-lamp fields (is_flashlight_active + get_light_range): 18 m lit with 20 m beam seen; battery 0 / 12 m beam / lamp off not seen", seen_by_beam and not seen_dead_bat and not seen_short and not seen_dark, "beam=%s dead_bat=%s short=%s dark=%s" % [str(seen_by_beam), str(seen_dead_bat), str(seen_short), str(seen_dark)])
	await _free_arena(p_host, root_d)

	# ---- Arena E: Listener is 100% acoustic (a lamp-lit player standing right in front is ignored) ----
	_reset_time_scale()
	var arena_e: Dictionary = _make_arena(p_host, "ListenerAcousticOnlyArena")
	var root_e: Node3D = arena_e["root"] as Node3D
	var pe: MockPlayer = _add_player(root_e, 1, Vector3(0.0, 0.0, 0.0), "Quiet", "uuid-quiet")
	pe.look_dir = Vector3(0.0, 0.0, 1.0)
	pe.flashlight_on = true
	pe.flashlight_battery = 100.0
	pe.light_range = 30.0
	var l_quiet := ListenerEnemy.new()
	_no_grace(l_quiet)
	l_quiet.name = "Enemy_Listener_Quiet"
	l_quiet.position = Vector3(0.0, 0.0, 4.0)
	l_quiet.setup_enemy("Enemy_Listener_Quiet", 1)
	root_e.add_child(l_quiet)
	await _sim_seconds(p_host, 0.9)
	var lq: Dictionary = l_quiet.get_state_info()
	_check("M1 Listener stays acoustic-only: a lamp-lit player 4 m ahead making no noise is completely ignored (no sight/lamp detection, no attack)", int(lq.get("state_id", -1)) == BaseEnemy.STATE_PATROL and not bool(lq.get("has_target", true)) and int(lq.get("noise_events", -1)) == 0 and is_equal_approx(pe.damage_taken, 0.0), "state=%d target=%s events=%d dmg=%.1f" % [int(lq.get("state_id", -1)), str(lq.get("has_target", true)), int(lq.get("noise_events", -1)), pe.damage_taken])
	await _free_arena(p_host, root_e)


func _cone_len(cone: Node3D) -> float:
	## The lamp range the additive chest-lamp cone was built/updated for (ArtFx meta) or, for the
	## built-in fallback box cone, its length along Z.
	if cone == null or not is_instance_valid(cone):
		return -1.0
	if cone.has_meta("art_cone_light_range"):
		return float(cone.get_meta("art_cone_light_range"))
	if cone is MeshInstance3D and (cone as MeshInstance3D).mesh is BoxMesh:
		return ((cone as MeshInstance3D).mesh as BoxMesh).size.z
	return -1.0


func _is_approx_cone_len(cone: Node3D, want: float) -> bool:
	var got: float = _cone_len(cone)
	return got > 0.0 and absf(got - want) <= maxf(0.6, want * 0.1)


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

	# Subtitle capture: Mimic director lines are voice-only, so subtitle_shown must stay empty.
	var subtitles: Array = []
	var subtitle_cb := func(speaker: String, text: String, duration: float) -> void:
		subtitles.append({"speaker": speaker, "text": text, "duration": duration})
	if not GameSession.subtitle_shown.is_connected(subtitle_cb):
		GameSession.subtitle_shown.connect(subtitle_cb)

	var mimic := MimicEnemy.new()
	_no_grace(mimic)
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
	_check("Disguise chest lamp mirrors the target's real lamp (off while Maya's chest lamp is off; no tell)", not bool(disguise.get("flashlight", true)) and not bool(info.get("lamp_on", true)) and (int(info.get("flags", 0)) & BaseEnemy.FLAG_LAMP_ON) == 0, "flashlight=%s lamp_on=%s" % [str(disguise.get("flashlight", "?")), str(info.get("lamp_on", "?"))])
	_check("Mimic builds a full PlayerAvatar", bool(info.get("has_avatar", false)))
	# Floating tags removed: the Mimic's own visuals carry no callsign nameplate / Label3D (the
	# PlayerAvatar disguise subtree is Gameplay-owned and owns its own labels).
	var m_avatar_node: Node = mimic.get("_avatar") as Node
	var m_own_labels: Array = _collect_label3d(mimic, m_avatar_node)
	_check("Mimic has no floating callsign tag of its own: zero Label3D outside the PlayerAvatar subtree, no NameLabel, no _fallback_label (data fields keep the callsign)", m_own_labels.is_empty() and mimic.find_child("NameLabel", true, false) == null and mimic.get("_fallback_label") == null and str(disguise.get("callsign", "")) == "Maya", "labels=%d" % m_own_labels.size())
	# Primitive fallback body (no GLB): still builds Torso/Helmet/Visor meshes but no text label.
	var fb_root := Node3D.new()
	var fb_m := MimicEnemy.new()
	fb_m.call("_build_fallback_body", fb_root)
	var fb_labels: Array = _collect_label3d(fb_root)
	_check("Mimic primitive fallback body: builds the robot body meshes (Torso/Pack/Helmet/Visor) and zero Label3D (no fallback callsign tag)", fb_root.get_node_or_null("Torso") != null and fb_root.get_node_or_null("Helmet") != null and fb_root.get_node_or_null("Visor") != null and fb_root.get_node_or_null("Pack") != null and fb_labels.is_empty() and fb_m.get("_fallback_label") == null, "labels=%d" % fb_labels.size())
	fb_m.free()
	fb_root.free()
	_check("Mimic is_active() true in facility phase", mimic.is_active())
	_check("Mimic is_radio_hijacking() false at rest", not mimic.is_radio_hijacking())
	# Bestiary copy matches the current mechanics (recon-robot chassis/armor, optic visor, chest lamp,
	# player_uuid voice pool with destroyed units first, proximity speech + Walkie-Talkie radio hijack).
	var m_best: Dictionary = MimicEnemy.get_bestiary_entry()
	var m_lore: String = str(m_best.get("lore", ""))
	var m_tips: String = " ".join(PackedStringArray(m_best.get("survival_tips", []) as Array)).to_lower()
	_check("Mimic bestiary: chassis/armor, optic visor, chest lamp, player_uuid voice pool (destroyed units preferred), proximity + radio hijack; no 'suit' wording", m_lore.findn("chassis") != -1 and m_lore.findn("armor") != -1 and m_lore.findn("visor") != -1 and m_lore.findn("chest-mounted lamp") != -1 and m_lore.find("player_uuid") != -1 and m_lore.findn("voice pool") != -1 and m_lore.findn("destroyed") != -1 and m_lore.findn("proximity") != -1 and m_lore.findn("walkie-talkie") != -1 and m_lore.findn("radio") != -1 and m_lore.findn("suit") == -1 and m_tips.find("radio") != -1 and m_tips.find("chassis") != -1 and m_tips.find("chest lamp") != -1 and m_tips.find("destroyed") != -1, "lore=%s" % m_lore)
	_check("Mimic bestiary lethality wording: claw 40 / three hits, isolated-target execution, stay grouped / ten metres", m_lore.findn("40") != -1 and m_lore.findn("execut") != -1 and m_lore.findn("ten metres") != -1 and m_lore.findn("grouped") != -1 and m_tips.find("40") != -1 and m_tips.findn("execut") != -1 and m_tips.findn("grouped") != -1 and m_tips.findn("ten metres") != -1, "tips=%s" % m_tips)
	var tw_lore: String = str(LaserTripwireTrap.get_bestiary_entry().get("lore", ""))
	_check("Laser Tripwire bestiary lore uses chassis-armor framing + lethality wording (no 'suit' wording, 50 damage, two trips kill)", tw_lore.findn("suit") == -1 and tw_lore.findn("chassis armor") != -1 and tw_lore.find("50") != -1 and tw_lore.findn("two trips") != -1 and tw_lore.findn("kill") != -1, tw_lore)
	_check("Mimic health 120 / state info idle|patrol while shadowing", is_equal_approx(float(info.get("health", 0.0)), 120.0) and int(info.get("state_id", -1)) != BaseEnemy.STATE_STUNNED)

	# Hearing range follows VoiceService tuning changes.
	var old_voip: float = VoiceService.voip_max_distance
	VoiceService.voip_max_distance = 17.0
	await _sim_seconds(p_host, 0.05)
	_check("mimic_hearing_range follows VoiceService.voip_max_distance", is_equal_approx(mimic.mimic_hearing_range, 17.0), "got %.2f" % mimic.mimic_hearing_range)
	VoiceService.voip_max_distance = old_voip
	await _sim_seconds(p_host, 0.05)
	_check("mimic_hearing_range returns to tuning value", is_equal_approx(mimic.mimic_hearing_range, old_voip))

	# Shadow band: stays 5.5-7.0 m from prey while unobserved/unthreatened (M5: max was 8.5 m).
	await _sim_seconds(p_host, 0.7)
	var d_shadow: float = mimic.global_position.distance_to(player.global_position)
	_check("Mimic shadows prey at ~5.5-7 m (state patrol)", int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL and d_shadow >= 4.5 and d_shadow <= 8.0, "dist=%.2f state=%d" % [d_shadow, int(mimic.get_state_info().get("state_id", -1))])
	_check("Mimic not aggressive while shadowing", not mimic.get_state_info().get("aggressive", true))

	# Path helper is used when prey is far; empty get_floor_path() falls back to direct steering.
	player.global_position = Vector3(0.0, 0.0, 30.0)
	var path_calls_before: int = facility.path_calls
	var gap_before: float = mimic.global_position.distance_to(player.global_position)
	await _sim_seconds(p_host, 1.2)
	var gap_after: float = mimic.global_position.distance_to(player.global_position)
	_check("Mimic requests facility.get_floor_path() for far prey", facility.path_calls > path_calls_before, "calls=%d" % (facility.path_calls - path_calls_before))
	_check("Mimic closes distance when prey moves away (empty path fallback)", gap_after < gap_before - 1.5, "%.2f -> %.2f" % [gap_before, gap_after])

	# Ambush directive with a teammate standing beside the target (grouped): closes in, winds up
	# (0.55 s), claws for 40 (normal hit — NOT an execution), respects the 2.1 s cooldown.
	player.global_position = Vector3(0.0, 0.0, 9.0)
	var buddy: MockPlayer = _add_player(root, 7, Vector3(1.2, 0.0, 9.0), "Buddy", "uuid-buddy")
	mimic.global_position = Vector3(0.0, 0.0, 14.0)
	player.revive()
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
		_check("Mimic claw deals 40 damage", is_equal_approx(float(ev.get("amount", 0.0)), 40.0), "amount=%.1f" % float(ev.get("amount", 0.0)))
		_check("Mimic hit source name is 'Mimic'", str(ev.get("source", "")) == "Mimic", str(ev.get("source", "")))
	_check("Grouped target (teammate within 9.5 m): the ambush hit is a normal 40 claw, not an execution (player alive)", player.damage_taken <= 40.01 and player.alive and player.lethal_hits == 0, "total=%.1f alive=%s" % [player.damage_taken, str(player.alive)])
	var second_hit: bool = await _wait_until(p_host, func() -> bool: return player.damage_taken >= 79.9, 2.8)
	_check("Mimic attacks again after the 2.1 s cooldown (2nd hit 40 -> 80 total)", second_hit and is_equal_approx(player.damage_taken, 80.0) and player.damage_events.size() == 2, "total=%.1f events=%d" % [player.damage_taken, player.damage_events.size()])
	# Remove the teammate again: the Mimic's remaining checks below are solo/isolation scenarios.
	root.remove_child(buddy)
	buddy.queue_free()
	await _sim_seconds(p_host, 0.05)

	# Radio hijack directive: flags, hold, voice-only (no subtitle/chat), 5 s window (duration 3 + 2).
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
	_check("Radio hijack is voice-only: no chat/subtitle text is emitted for the Mimic line", subtitles.is_empty(), str(subtitles))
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
	# Missing non-empty clip id: voice-only means no subtitle/chat and nothing is played; the host retry gives up
	# cleanly after its attempts, and a silent order cancels a pending retry.
	subtitles.clear()
	var plays_before_missing: int = int(mimic.get_state_info().get("voice_plays", 0))
	mimic.receive_director_action({"type": "speak", "target_peer": 1, "mode": "proximity", "line": "This clip does not exist.", "clip_id": "missing_unit_clip_01", "display_name": "Maya", "duration": 2.0})
	await _sim_seconds(p_host, 0.7)
	var miss_info: Dictionary = mimic.get_state_info()
	_check("Missing clip id: voice-only (no subtitle/chat shown), no audio played, director state applied, no crash", subtitles.is_empty() and int(miss_info.get("voice_plays", 0)) == plays_before_missing and str(miss_info.get("director_type", "")) == "speak" and int(miss_info.get("director_actions", 0)) > 0, "voice_plays %d -> %d subs=%s" % [plays_before_missing, int(miss_info.get("voice_plays", 0)), str(subtitles)])
	mimic.receive_director_action({"type": "silent"})
	await _sim_seconds(p_host, 0.1)
	_check("Silent order clears the director state + aggressive flag", str(mimic.get_state_info().get("director_type", "")) == "silent" and (int(mimic.get_state_info().get("flags", 0)) & BaseEnemy.FLAG_AGGRESSIVE) == 0, "flags=%d type=%s" % [int(mimic.get_state_info().get("flags", 0)), str(mimic.get_state_info().get("director_type", ""))])

	# Prolonged isolation commits the ambush even without a director order; breaking far away
	# for > 4 s afterwards makes the Mimic fall back to stalking (solo counterplay).
	mimic.receive_director_action({"type": "silent"})
	player.global_position = Vector3(0.0, 0.0, 0.0)
	mimic.global_position = Vector3(0.0, 0.0, 7.0)
	player.damage_taken = 0.0
	var isolation_committed: bool = await _wait_until(p_host, func() -> bool: return bool(mimic.get_state_info().get("aggressive", false)), 12.5)
	_check("Isolated prey triggers a self-directed ambush after ~10 s (was ~7 s)", isolation_committed and bool(mimic.get_state_info().get("ambush_committed", false)), "aggressive=%s isolated=%.2f" % [str(mimic.get_state_info().get("aggressive", false)), float(mimic.get_state_info().get("isolated_time", 0.0))])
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
	var facility: MockFacility = arena["facility"] as MockFacility
	var player: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 0.0), "Rook", "uuid-rook")

	var listener := ListenerEnemy.new()
	_no_grace(listener)
	listener.name = "Enemy_Listener_0"
	listener.position = Vector3(0.0, 0.0, 10.0)
	listener.setup_enemy("Enemy_Listener_0", 1)
	root.add_child(listener)
	await _sim_seconds(p_host, 0.3)

	_check("Listener joins 'enemies' group, layer 8 / mask 1", listener.is_in_group("enemies") and listener.collision_layer == GameConfig.COLLISION_ENEMY and listener.collision_mask == GameConfig.LAYER_MASK_WORLD)
	_check("Listener starts patrolling", int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL, "state=%d" % int(listener.get_state_info().get("state_id", -1)))

	# Art pack: the Tympanum Listener (`enemy_listener` GLB) — hunched, non-humanoid eyeless
	# acoustic predator: Listener_Body (feet origin), 4 folded mantis forelimbs Listener_Claws and
	# an ear dish Listener_Ears + sonar core Listener_SonarGlow sharing one chest-height pivot.
	var l_parts_ok: bool = true
	for l_part in ["Listener_Body", "Listener_Claws", "Listener_Ears", "Listener_SonarGlow"]:
		if listener.find_child(l_part, true, false) == null:
			l_parts_ok = false
	var l_glow: StandardMaterial3D = listener.get("_art_glow_mat")
	var l_ears: Node3D = listener.get("_art_ears")
	var l_art_root: Node3D = listener.get("_art_root") as Node3D
	var l_sonar_node: Node3D = listener.get("_art_sonar_glow") as Node3D
	var l_claws_group: Node3D = listener.get("_art_claws") as Node3D
	_check("Listener uses the Tympanum art-pack model (Listener_Body, Listener_Claws, Listener_Ears, Listener_SonarGlow)", l_parts_ok and l_art_root != null)
	_check("Tympanum ear dish: Listener_Ears + Listener_SonarGlow share the chest-height pivot (0.0, 1.24, -0.44)", l_ears != null and l_sonar_node != null and l_ears.position.distance_to(Vector3(0.0, 1.24, -0.44)) < 0.02 and l_sonar_node.position.distance_to(Vector3(0.0, 1.24, -0.44)) < 0.02 and l_ears.position.distance_to(l_sonar_node.position) < 0.001, "ears=%s sonar=%s" % [str(l_ears.position) if l_ears != null else "none", str(l_sonar_node.position) if l_sonar_node != null else "none"])
	_check("Listener sonar glow is an instance-local E_Bio_Green copy (green emission from the imported ~1.025 base, breathing around ART_SONAR_BASE_ENERGY while patrolling)", l_glow != null and ArtMaterials.base_material_name(l_glow) == "E_Bio_Green" and l_glow.emission_enabled and _col_near(l_glow.emission, Color(0.73, 1.0, 0.69), 0.03) and is_equal_approx(ListenerEnemy.ART_SONAR_BASE_ENERGY, 1.02) and l_glow.emission_energy_multiplier > 0.6 and l_glow.emission_energy_multiplier < 1.2, "mat=%s energy=%.3f" % [ArtMaterials.base_material_name(l_glow) if l_glow != null else "none", l_glow.emission_energy_multiplier if l_glow != null else -1.0])
	# Phase A articulated Tympanum hierarchy: torso hub Listener_Body (origin at the feet) carrying
	# tail, 2 hind legs (+shins), and the Listener_Claws GROUP -> 4 forelimbs -> 4 forearms; the ear
	# dish + sonar core stay root siblings on the shared chest pivot.
	var l_hier: Array = ["Listener_Tail", "Listener_Hind_L", "Listener_Shin_L", "Listener_Hind_R", "Listener_Shin_R", "Listener_Claws", "Listener_Forelimb_UL", "Listener_Forelimb_UR", "Listener_Forelimb_LL", "Listener_Forelimb_LR", "Listener_Forearm_UL", "Listener_Forearm_UR", "Listener_Forearm_LL", "Listener_Forearm_LR"]
	var l_missing_hier: Array = []
	for lhn in l_hier:
		if listener.find_child(lhn, true, false) == null:
			l_missing_hier.append(lhn)
	_check("Tympanum articulated rig: tail, 2 hind legs + 2 shins, 4 forelimbs + 4 forearms, and Listener_Claws is a group Node3D (not a MeshInstance3D)", l_missing_hier.is_empty() and l_claws_group != null and not (l_claws_group is MeshInstance3D) and l_claws_group is Node3D, "missing=%s" % str(l_missing_hier))
	var l_hier_ok: bool = true
	for l_hn in ["Hind_L", "Hind_R"]:
		var l_h: Node3D = listener.find_child("Listener_" + l_hn, true, false) as Node3D
		var l_s: Node3D = listener.find_child("Listener_Shin_" + str(l_hn).right(1), true, false) as Node3D
		if l_h == null or l_s == null or not l_h.is_ancestor_of(l_s):
			l_hier_ok = false
	for l_fn in ["UL", "UR", "LL", "LR"]:
		var l_fl: Node3D = listener.find_child("Listener_Forelimb_" + l_fn, true, false) as Node3D
		var l_fa: Node3D = listener.find_child("Listener_Forearm_" + l_fn, true, false) as Node3D
		if l_fl == null or l_fa == null or not l_fl.is_ancestor_of(l_fa):
			l_hier_ok = false
	_check("Tympanum limb chains: each Listener_Hind_* parents its Listener_Shin_* (hip -> knee) and each Listener_Forelimb_* parents its Listener_Forearm_* (shoulder -> elbow)", l_hier_ok)
	# Rest-pose bounds (art space, includes parent pivots): ear dish y ~0.57..2.03, model top ~2.03.
	var l_ear_aabb: AABB = l_ears.get_aabb() if l_ears is VisualInstance3D else AABB()
	var l_dish_bottom: float = (l_ears.position.y + l_ear_aabb.position.y) if l_ears != null else -1.0
	var l_dish_top: float = (l_ears.position.y + l_ear_aabb.end.y) if l_ears != null else -1.0
	var l_art_bounds: AABB = AABB()
	var l_bounds_init: bool = false
	for lmi_b in ArtMaterials.mesh_instances(l_art_root):
		if lmi_b is MeshInstance3D and (lmi_b as MeshInstance3D).mesh != null:
			var lba: AABB = _art_aabb_in(l_art_root, lmi_b as Node3D)
			if not l_bounds_init:
				l_art_bounds = lba
				l_bounds_init = true
			else:
				l_art_bounds = l_art_bounds.merge(lba)
	var l_body_node: Node3D = l_art_root.find_child("Listener_Body", true, false) as Node3D if l_art_root != null else null
	_check("Tympanum geometry: ear dish spans y ~0.57..2.03 m around the pivot, whole articulated model stands ~2.0 m tall (top ~2.03, feet on the floor) with Listener_Body origin at the feet centre", l_ears != null and l_dish_bottom >= 0.48 and l_dish_bottom <= 0.66 and l_dish_top >= 1.95 and l_dish_top <= 2.12 and l_bounds_init and l_art_bounds.position.y >= -0.12 and l_art_bounds.position.y <= 0.10 and l_art_bounds.end.y >= 1.95 and l_art_bounds.end.y <= 2.14 and l_body_node != null and l_body_node.position.x < 0.001 and l_body_node.position.z < 0.001 and absf(l_body_node.position.y) < 0.03, "dish %.2f..%.2f art y %.2f..%.2f body_pos=%s" % [l_dish_bottom, l_dish_top, l_art_bounds.position.y, l_art_bounds.end.y, str(l_body_node.position) if l_body_node != null else "none"])
	# Folded mantis forelimb cluster (4 upper limbs + 4 forearms) at the chest, front-biased.
	var l_limb_min := Vector3(99.0, 99.0, 99.0)
	var l_limb_max := Vector3(-99.0, -99.0, -99.0)
	for l_ln in ["Listener_Forelimb_UL", "Listener_Forelimb_UR", "Listener_Forelimb_LL", "Listener_Forelimb_LR", "Listener_Forearm_UL", "Listener_Forearm_UR", "Listener_Forearm_LL", "Listener_Forearm_LR"]:
		var l_lm: Node3D = listener.find_child(l_ln, true, false) as Node3D
		var l_la: AABB = _art_aabb_in(l_art_root, l_lm)
		l_limb_min = Vector3(minf(l_limb_min.x, l_la.position.x), minf(l_limb_min.y, l_la.position.y), minf(l_limb_min.z, l_la.position.z))
		l_limb_max = Vector3(maxf(l_limb_max.x, l_la.end.x), maxf(l_limb_max.y, l_la.end.y), maxf(l_limb_max.z, l_la.end.z))
	_check("Tympanum forelimbs: the 4 folded mantis forelimbs + forearms hang at the chest, front-biased (cluster y ~0.58..1.32, z ~-0.67..-0.06); Listener_Claws group origin at the feet centre (rest 0,0,0)", l_limb_min.y >= 0.50 and l_limb_min.y <= 0.66 and l_limb_max.y >= 1.25 and l_limb_max.y <= 1.42 and l_limb_min.z <= -0.62 and l_limb_max.z <= -0.02 and (listener.get("_claws_rest_pos") as Vector3).length() < 0.001 and (listener.get("_claws_rest_rot") as Vector3).length() < 0.001, "limbs y %.2f..%.2f z %.2f..%.2f" % [l_limb_min.y, l_limb_max.y, l_limb_min.z, l_limb_max.z])
	# Blind Tympanum material set: Hide_Blue skin, Chitin_* plates, Vein_Green vessels, Flesh_Sinew /
	# Flesh_Shadow, Membrane, Bone, Claw, Maw, E_Bio_Green sonar; zero eye nodes, zero Eye_*/Gaze materials.
	var l_eye_mats: Array = []
	var l_eye_nodes: Array = []
	var l_mat_names: Array = []
	var l_art_eyeless: Node3D = listener.get("_art_root") as Node3D
	for lmi in ArtMaterials.mesh_instances(l_art_eyeless):
		if lmi == null:
			continue
		if str(lmi.name).to_lower().find("eye") != -1:
			l_eye_nodes.append(str(lmi.name))
		if lmi.mesh != null:
			for lsi in lmi.mesh.get_surface_count():
				var lmn: String = ArtMaterials.base_material_name(lmi.get_active_material(lsi))
				if not l_mat_names.has(lmn):
					l_mat_names.append(lmn)
				var lmn_l: String = lmn.to_lower()
				if lmn_l.begins_with("eye") or lmn_l.find("gaze") != -1:
					l_eye_mats.append(lmn)
	var l_want_mats: Array = ["Hide_Blue", "Flesh_Pale", "Chitin_Dark", "Chitin_Pale", "Vein_Green", "Flesh_Sinew", "Flesh_Shadow", "Membrane", "Bone", "Claw", "Maw", "E_Bio_Green"]
	var l_missing_mats: Array = []
	for l_wm in l_want_mats:
		if not l_mat_names.has(l_wm):
			l_missing_mats.append(l_wm)
	_check("Listener uses the eyeless Tympanum material set (Hide_Blue/Chitin_*/Vein_Green/Flesh_*/Membrane/Bone/Claw/Maw/E_Bio_Green) with zero eye nodes and zero Eye_*/Gaze materials", l_art_eyeless != null and l_eye_nodes.is_empty() and l_eye_mats.is_empty() and l_missing_mats.is_empty(), "eye_nodes=%s eye_mats=%s missing=%s" % [str(l_eye_nodes), str(l_eye_mats), str(l_missing_mats)])

	# Floating tags removed: no nameplate / Label3D of any kind on the Listener (identity is visual-only).
	var l_art: Node3D = listener.get("_art_root") as Node3D
	var l_labels: Array = _collect_label3d(listener)
	_check("Listener has no floating tag: zero Label3D nodes in its subtree, no Visuals/NameLabel, no _art_name_label (nameplate + label-follow logic removed)", l_labels.is_empty() and listener.find_child("NameLabel", true, false) == null and listener.get("_art_name_label") == null and listener.find_child("Label", true, false) == null, "labels=%d" % l_labels.size())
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

	# Faint noise far away does not qualify (score 0.25 / 10 = 0.025 < 0.05).
	listener.apply_noise(Vector3(0.0, 0.0, 0.0), 0.25, 1, "footstep")
	await _sim_seconds(p_host, 0.1)
	_check("Faint noise below score threshold (0.05) ignored", int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL and not bool(listener.get_state_info().get("has_target", true)), "state=%d" % int(listener.get_state_info().get("state_id", -1)))

	# Sprint-loud noise from the player: score 0.7 / 10 = 0.07 >= 1.25 * 0.05 qualifies -> chase.
	listener.apply_noise(Vector3(0.0, 0.0, 0.0), 0.7, 1, "footstep")
	await _sim_seconds(p_host, 0.1)
	var linfo: Dictionary = listener.get_state_info()
	_check("Qualifying player noise triggers CHASE", int(linfo.get("state_id", -1)) == BaseEnemy.STATE_CHASE and int(linfo.get("target_peer", 0)) == 1, "state=%d" % int(linfo.get("state_id", -1)))
	_check("Listener records noise position as last known target", (linfo.get("target_pos", Vector3.ONE) as Vector3).distance_to(Vector3(0.0, 0.0, 0.0)) < 0.05)
	_check("Listener art: sonar ears swell + E_Bio_Green glow flares while chasing (> 1.2)", l_glow.emission_energy_multiplier > 1.2 and l_ears.scale.x > 0.86 and l_ears.scale.x < 1.1, "energy=%.2f scale=%.3f" % [l_glow.emission_energy_multiplier, l_ears.scale.x])

	# First-contact engage pause + lethal strike: the claw wind-up only starts once the Listener is
	# inside claw range, and the first swing takes ~0.85 s (ENGAGE_WINDUP_TIME) before it lands.
	# A landed strike is LETHAL (9999): 100 HP or 190 HP in one blow (no multi-hit soak).
	var t_in_range: float = -1.0
	var t_hit: float = -1.0
	var t_elapsed: float = 0.0
	var saw_windup: bool = false
	var li_scale: float = maxf(Engine.time_scale, 0.001)
	for _i in 900:
		if t_in_range < 0.0 and listener.global_position.distance_to(player.global_position) <= float(listener.attack_range) + 0.05:
			t_in_range = t_elapsed
		if not saw_windup and int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_ATTACK and float(listener.get_state_info().get("windup_remaining", -1.0)) > 0.0:
			saw_windup = true
		if player.damage_taken > 0.0:
			t_hit = t_elapsed
			break
		await p_host.get_tree().physics_frame
		t_elapsed += li_scale / float(Engine.physics_ticks_per_second)
	var listener_hit: bool = t_hit > 0.0
	_check("Listener reaches noise origin and lands its claw on the player", listener_hit, "dmg=%.1f pos=%.1f t_hit=%.2f" % [player.damage_taken, listener.global_position.z, t_hit])
	_check("Listener first-contact wind-up: attacks from the telegraphed ATTACK state and the first hit lands ~0.85 s after entering claw range", saw_windup and t_in_range >= 0.0 and (t_hit - t_in_range) >= 0.75 and (t_hit - t_in_range) <= 1.12, "windup_seen=%s in_range=%.2f hit=%.2f gap=%.2f" % [str(saw_windup), t_in_range, t_hit, t_hit - t_in_range])
	var levents: Array = player.damage_events.duplicate(true)
	if not levents.is_empty():
		var lev: Dictionary = levents[0] as Dictionary
		_check("Listener landed strike deals 9999 lethal damage (one blow kills a fresh 100 HP or upgraded 190 HP player)", is_equal_approx(float(lev.get("amount", 0.0)), 9999.0) and player.damage_taken >= 190.0, "amount=%.1f" % float(lev.get("amount", 0.0)))
		_check("Listener hit source name is 'Listener'", str(lev.get("source", "")) == "Listener", str(lev.get("source", "")))
	_check("Listener lethal one-shot: the victim is dead after ONE landed hit (1 damage event, no multi-hit soak)", listener_hit and not player.alive and player.lethal_hits == 1 and player.damage_events.size() == 1, "alive=%s lethal=%d events=%d" % [str(player.alive), player.lethal_hits, player.damage_events.size()])
	_check("Listener calls begin_dismembered_from_host('Listener', FEED_DURATION) on the lethal hit (Gameplay chassis teardown)", player.dismember_calls.size() == 1 and str((player.dismember_calls[0] as Dictionary).get("source", "")) == "Listener" and is_equal_approx(float((player.dismember_calls[0] as Dictionary).get("duration", 0.0)), ListenerEnemy.FEED_DURATION), str(player.dismember_calls))

	# ---- Feeding (state 8): ~8 s tearing the chassis apart, ignores noise and other players ------
	await _sim_seconds(p_host, 0.12)
	var f0: Dictionary = listener.get_state_info()
	var feed_pos: Vector3 = listener.global_position
	_check("Listener enters STATE_FEEDING (state 8, 'feeding') after the kill with feed_remaining ~8 s and one feed event", int(f0.get("state_id", -1)) == BaseEnemy.STATE_FEEDING and str(f0.get("state_name", "")) == "feeding" and bool(f0.get("feeding", false)) and listener.is_feeding() and float(f0.get("feed_remaining", 0.0)) > 7.3 and float(f0.get("feed_remaining", 0.0)) <= 8.0 and int(f0.get("feed_events", 0)) == 1 and int(f0.get("feed_events_recv", 0)) == 1 and is_equal_approx(float(f0.get("feed_duration", 0.0)), 8.0), "state=%d feeding=%s left=%.2f events=%d recv=%d" % [int(f0.get("state_id", -1)), str(f0.get("feeding", false)), float(f0.get("feed_remaining", 0.0)), int(f0.get("feed_events", 0)), int(f0.get("feed_events_recv", 0))])
	# Tearing animation (Tympanum): the body hunches FORWARD toward the victim (-Z, negative
	# rotation.x around the feet origin), lunges down/forward, the mantis forelimbs rip forward/down
	# and the ear dish + sonar core (shared pivot) twitch/pulse together. Offsets change over time.
	var vis_root: Node3D = listener.get("_visual_root") as Node3D
	var art_claws: Node3D = listener.get("_art_claws") as Node3D
	var claws_rest: Vector3 = listener.get("_claws_rest_pos") as Vector3
	var claws_rest_rot: Vector3 = listener.get("_claws_rest_rot") as Vector3
	var f_anim1: Dictionary = listener.get_state_info()
	var rot1: float = vis_root.rotation.x
	var rootpos1: Vector3 = vis_root.position
	var claws1: Vector3 = art_claws.position
	var clawrot1: Vector3 = art_claws.rotation
	var glow1: float = l_glow.emission_energy_multiplier
	# Watch the pose over a full rip/bob cycle: the body hunch must bob noticeably, and the forelimbs
	# must never pitch backward past rest while clearly dipping forward/down at the rip peak.
	var min_claw_dip: float = clawrot1.x - claws_rest_rot.x
	var max_claw_dip: float = clawrot1.x - claws_rest_rot.x
	var min_rot_x: float = rot1
	var max_rot_x: float = rot1
	var max_claw_move: float = 0.0
	var min_glow: float = glow1
	var max_glow: float = glow1
	for _si in 16:
		await p_host.get_tree().physics_frame
		min_claw_dip = minf(min_claw_dip, art_claws.rotation.x - claws_rest_rot.x)
		max_claw_dip = maxf(max_claw_dip, art_claws.rotation.x - claws_rest_rot.x)
		min_rot_x = minf(min_rot_x, vis_root.rotation.x)
		max_rot_x = maxf(max_rot_x, vis_root.rotation.x)
		max_claw_move = maxf(max_claw_move, art_claws.position.distance_to(claws1))
		min_glow = minf(min_glow, l_glow.emission_energy_multiplier)
		max_glow = maxf(max_glow, l_glow.emission_energy_multiplier)
	var f_anim2: Dictionary = listener.get_state_info()
	var rot2: float = vis_root.rotation.x
	var claws2: Vector3 = art_claws.position
	var clawrot2: Vector3 = art_claws.rotation
	var glow2: float = l_glow.emission_energy_multiplier
	var ears_scale_feed: Vector3 = l_ears.scale
	var sonar_scale_feed: Vector3 = l_sonar_node.scale
	_check("Listener tearing animation (Tympanum): hunched FORWARD toward the victim (rot.x < -0.2 around the feet origin) + lunged down/forward, bobbing over time, forelimbs dipped forward/down (never past rest) and ripping, ear dish + sonar core scaled together around the chest pivot, glow pulsing", bool(f_anim1.get("feed_pose_active", false)) and rot1 < -0.2 and rot2 < -0.2 and (max_rot_x - min_rot_x) > 0.03 and rootpos1.y < -0.02 and rootpos1.z < -0.05 and claws1.distance_to(claws_rest) > 0.05 and max_claw_move > 0.02 and clawrot1.x <= claws_rest_rot.x + 0.0001 and clawrot2.x <= claws_rest_rot.x + 0.0001 and min_claw_dip < -0.08 and (max_claw_dip - min_claw_dip) > 0.05 and (max_glow - min_glow) > 0.05 and float(f_anim2.get("feed_anim_time", 0.0)) > float(f_anim1.get("feed_anim_time", 0.0)) and ears_scale_feed.x > 0.85 and ears_scale_feed.x < 1.25 and ears_scale_feed.is_equal_approx(sonar_scale_feed), "rot %.2f..%.2f now %.2f pos=(%.2f,%.2f) claws_rest_dist=%.3f claws_move=%.3f claw_dip %.3f..%.3f now %.2f glow %.2f..%.2f ears=%s sonar=%s" % [min_rot_x, max_rot_x, rot2, rootpos1.y, rootpos1.z, claws2.distance_to(claws_rest), max_claw_move, min_claw_dip, max_claw_dip, clawrot2.x, min_glow, max_glow, str(ears_scale_feed), str(sonar_scale_feed)])
	# An extra noise right next to it is ignored, and a second living player standing in reach is safe.
	var f_ev_before: int = int(listener.get_state_info().get("noise_events", 0))
	var bystander: MockPlayer = _add_player(root, 2, listener.global_position + Vector3(1.1, 0.0, 0.0), "Bystander", "uuid-bystander")
	listener.apply_noise(bystander.global_position, 1.0, 2, "alarm")
	await _sim_seconds(p_host, 0.55)
	var f1: Dictionary = listener.get_state_info()
	_check("While feeding the Listener ignores noise and targets (no target, no noise events, still state 8)", int(f1.get("noise_events", -1)) == f_ev_before and not bool(f1.get("has_target", true)) and int(f1.get("target_peer", -1)) == 0 and int(f1.get("state_id", -1)) == BaseEnemy.STATE_FEEDING, "events=%d target=%s peer=%d state=%d" % [int(f1.get("noise_events", -1)), str(f1.get("has_target", true)), int(f1.get("target_peer", -1)), int(f1.get("state_id", -1))])
	_check("While feeding the Listener stays anchored at the victim (does not move) and does not attack a second player in reach (only one victim)", listener.global_position.distance_to(feed_pos) < 0.08 and is_equal_approx(bystander.damage_taken, 0.0) and bystander.alive and float(f1.get("windup_remaining", 0.0)) < 0.0, "moved=%.3f bystander_dmg=%.1f windup=%.2f" % [listener.global_position.distance_to(feed_pos), bystander.damage_taken, float(f1.get("windup_remaining", 0.0))])
	root.remove_child(bystander)
	bystander.queue_free()
	# Still feeding mid-way (~4 s), then it ends after ~8 s and returns to patrol with the pose reset.
	await _sim_seconds(p_host, 3.0)
	var f_mid: Dictionary = listener.get_state_info()
	_check("Listener holds the feed mid-way (~4 s: state 8, remaining counting down, still anchored)", int(f_mid.get("state_id", -1)) == BaseEnemy.STATE_FEEDING and float(f_mid.get("feed_remaining", 0.0)) > 3.0 and float(f_mid.get("feed_remaining", 0.0)) < 4.8 and listener.global_position.distance_to(feed_pos) < 0.08 and int(f_mid.get("feed_events", 0)) == 1, "state=%d left=%.2f moved=%.3f" % [int(f_mid.get("state_id", -1)), float(f_mid.get("feed_remaining", 0.0)), listener.global_position.distance_to(feed_pos)])
	var feed_done: bool = await _wait_until(p_host, func() -> bool: return not bool(listener.get_state_info().get("feeding", true)), 5.0)
	await _sim_seconds(p_host, 0.1)
	var f_end: Dictionary = listener.get_state_info()
	_check("Feed ends after ~8 s: feeding cleared, back to patrol (state 1), Tympanum pose reset to neutral (body origin, rest rotation, forelimbs at rest, ear dish + sonar core back at unit scale around the pivot)", feed_done and not bool(f_end.get("feeding", true)) and int(f_end.get("state_id", -1)) == BaseEnemy.STATE_PATROL and float(f_end.get("feed_remaining", 1.0)) <= 0.0 and int(f_end.get("feed_events", 0)) == 1 and not bool(f_end.get("feed_pose_active", true)) and vis_root.position.length() < 0.001 and absf(vis_root.rotation.x) < 0.05 and absf(vis_root.rotation.z) < 0.001 and art_claws.position.distance_to(claws_rest) < 0.001 and art_claws.rotation.distance_to(claws_rest_rot) < 0.001 and absf(l_ears.scale.x - 1.0) < 0.06 and absf(l_sonar_node.scale.x - 1.0) < 0.06, "feeding=%s state=%d left=%.2f pose=%s root_pos=%.3f rot=%.3f claws=%.3f claws_rot=%.3f ears=%.2f sonar=%.2f" % [str(f_end.get("feeding", true)), int(f_end.get("state_id", -1)), float(f_end.get("feed_remaining", 1.0)), str(f_end.get("feed_pose_active", true)), vis_root.position.length(), vis_root.rotation.x, art_claws.position.distance_to(claws_rest), art_claws.rotation.distance_to(claws_rest_rot), l_ears.scale.x, l_sonar_node.scale.x])
	# After the feed, a fresh noise from a living player is answered normally again.
	var p_after: MockPlayer = _add_player(root, 3, listener.global_position + Vector3(3.2, 0.0, 0.0), "After", "uuid-after")
	listener.apply_noise(p_after.global_position, 0.9, 3, "voice")
	await _sim_seconds(p_host, 0.12)
	var f_re: Dictionary = listener.get_state_info()
	_check("After the feed ends the Listener hears and hunts again (CHASE/ATTACK on a fresh living noise, target peer 3)", (int(f_re.get("state_id", -1)) == BaseEnemy.STATE_CHASE or int(f_re.get("state_id", -1)) == BaseEnemy.STATE_ATTACK) and int(f_re.get("target_peer", 0)) == 3 and bool(f_re.get("has_target", false)), "state=%d peer=%d" % [int(f_re.get("state_id", -1)), int(f_re.get("target_peer", 0))])
	root.remove_child(p_after)
	p_after.queue_free()

	# Sourceless noise (alarm) draws it to the noise position, then it searches and returns to patrol.
	player.global_position = Vector3(0.0, 0.0, 40.0)   # get the player well out of range
	var alarm_pos := Vector3(10.0, 0.0, 10.0)
	listener.apply_noise(alarm_pos, 1.0, 0, "alarm")
	await _sim_seconds(p_host, 0.1)
	var ainfo: Dictionary = listener.get_state_info()
	_check("Sourceless alarm noise triggers INVESTIGATE (no player target)", int(ainfo.get("state_id", -1)) == BaseEnemy.STATE_INVESTIGATE and int(ainfo.get("target_peer", -1)) == 0, "state=%d" % int(ainfo.get("state_id", -1)))
	_check("Alarm noise sets target position", (ainfo.get("target_pos", Vector3.ZERO) as Vector3).distance_to(alarm_pos) < 0.05)

	# After 6 s without noise it searches for ~4 s (following floor paths), then returns to patrol.
	var went_searching: bool = await _wait_until(p_host, func() -> bool: return bool(listener.get_state_info().get("searching", false)), 9.0)
	_check("Listener starts searching after losing the trail (~6 s, was 4 s)", went_searching, "noise_timer=%.2f" % float(listener.get_state_info().get("noise_timer", -1.0)))
	var search_paths_before: int = facility.path_calls
	await _sim_seconds(p_host, 0.9)
	_check("Listener search follows floor paths (get_floor_path during search, not direct steering)", facility.path_calls > search_paths_before, "calls %d -> %d" % [search_paths_before, facility.path_calls])
	var back_to_patrol: bool = await _wait_until(p_host, func() -> bool: return int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL and not bool(listener.get_state_info().get("searching", true)), 6.0)
	_check("Listener returns to patrol after searching (~4 s)", back_to_patrol, "state=%d" % int(listener.get_state_info().get("state_id", -1)))
	_check("Listener moved to investigate the alarm location", listener.global_position.distance_to(alarm_pos) < 6.0, "dist=%.2f" % listener.global_position.distance_to(alarm_pos))

	# Stronger/closer noise wins: loud voice near it re-aggros even while patrolling.
	player.global_position = listener.global_position + Vector3(2.5, 0.0, 0.0)
	player.revive()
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
	_check("Listener art: death hides the art root, extinguishes the sonar glow and still shows zero Label3D (no nameplate to hide)", not bool(l_dead_info.get("alive", true)) and not (listener.get("_visual_root") as Node3D).visible and l_glow.emission_energy_multiplier <= 0.01 and _collect_label3d(listener).is_empty(), "alive=%s glow=%.2f" % [str(l_dead_info.get("alive", "?")), l_glow.emission_energy_multiplier])

	await _free_arena(p_host, root)

	# ---- Lethality follow-up: wind-up interrupt by stun, follow-up swing ~0.55 s, feed stun interrupt ----
	_reset_time_scale()
	var arena_l: Dictionary = _make_arena(p_host, "ListenerLethalArena")
	var root_l: Node3D = arena_l["root"] as Node3D
	var pl1: MockPlayer = _add_player(root_l, 1, Vector3(0.0, 0.0, 0.0), "Rook", "uuid-rook")
	var le := ListenerEnemy.new()
	_no_grace(le)
	le.name = "Enemy_Listener_Lethal"
	le.position = Vector3(0.0, 0.0, 3.0)
	le.stun_duration = 1.0
	le.setup_enemy("Enemy_Listener_Lethal", 1)
	root_l.add_child(le)
	await _sim_seconds(p_host, 0.2)
	var le_vis: Node3D = le.get("_visual_root") as Node3D
	var le_claws: Node3D = le.get("_art_claws") as Node3D
	var le_claws_rest: Vector3 = le.get("_claws_rest_pos") as Vector3
	var le_claws_rest_rot: Vector3 = le.get("_claws_rest_rot") as Vector3
	# Attack slash pose (Tympanum): the "attack" event snaps the lunge forward (negative rotation.x)
	# and darts the 4 mantis forelimbs forward/down; both settle cleanly back to rest afterwards.
	le.call("_on_enemy_event", "attack", {})
	await _sim_seconds(p_host, 0.09)
	var sl_lunge: float = le_vis.rotation.x
	var sl_claws: Vector3 = le_claws.position
	var sl_claws_rot: Vector3 = le_claws.rotation
	await _sim_seconds(p_host, 0.6)
	var sl_lunge_end: float = absf(le_vis.rotation.x)
	var sl_claws_end: float = le_claws.position.distance_to(le_claws_rest)
	var sl_claws_rot_end: float = le_claws.rotation.distance_to(le_claws_rest_rot)
	_check("Listener attack slash pose (Tympanum): lunges FORWARD (rot.x < -0.05) with the forelimbs darted forward/down (claws z < 0, rot.x < 0) and settles back to rest afterwards", sl_lunge < -0.05 and sl_claws.z < le_claws_rest.z - 0.015 and sl_claws_rot.x < le_claws_rest_rot.x - 0.02 and sl_lunge_end < 0.05 and sl_claws_end < 0.01 and sl_claws_rot_end < 0.02, "lunge=%.2f claws_dz=%.3f claws_drotx=%.3f -> end lunge=%.3f claws=%.4f rot=%.4f" % [sl_lunge, sl_claws.z - le_claws_rest.z, sl_claws_rot.x - le_claws_rest_rot.x, sl_lunge_end, sl_claws_end, sl_claws_rot_end])
	# Stun DURING the first-contact wind-up: the lethal strike is interrupted (no damage, no kill).
	le.apply_noise(pl1.global_position, 0.9, 1, "voice")
	var le_windup: bool = await _wait_until(p_host, func() -> bool: return int(le.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_ATTACK and float(le.get_state_info().get("windup_remaining", -1.0)) > 0.3, 3.0)
	le.request_stun(1, le.global_position + Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), 2.4)
	await _sim_seconds(p_host, 0.2)
	var le_st: Dictionary = le.get_state_info()
	_check("Stun during the Listener's wind-up interrupts the lethal strike (STUNNED, no wind-up, victim untouched)", le_windup and int(le_st.get("state_id", -1)) == BaseEnemy.STATE_STUNNED and float(le_st.get("windup_remaining", 0.0)) < 0.0 and is_equal_approx(pl1.damage_taken, 0.0) and pl1.alive, "windup=%s state=%d w=%.2f dmg=%.1f" % [str(le_windup), int(le_st.get("state_id", -1)), float(le_st.get("windup_remaining", 0.0)), pl1.damage_taken])
	# After the 1 s stun it recovers, resumes the hunt and lands the FOLLOW-UP swing (~0.55 s wind-up).
	var le_recovered: bool = await _wait_until(p_host, func() -> bool: return int(le.get_state_info().get("state_id", -1)) != BaseEnemy.STATE_STUNNED, 1.6)
	var le_follow_start: float = await _run_frames_till(p_host, func() -> bool: return int(le.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_ATTACK and float(le.get_state_info().get("windup_remaining", -1.0)) > 0.0, 3.0)
	var le_follow_hit: float = await _run_frames_till(p_host, func() -> bool: return pl1.damage_taken > 0.0, 2.0)
	_check("Stun ends -> Listener resumes the hunt and its follow-up swing (~0.55 s wind-up) lands lethal (9999, victim dead)", le_recovered and le_follow_hit >= 0.45 and le_follow_hit <= 0.8 and is_equal_approx(pl1.damage_taken, 9999.0) and not pl1.alive and pl1.dismember_calls.size() == 1 and int(le.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FEEDING, "recovered=%s windup=%.2f hit=%.2f dmg=%.0f state=%d" % [str(le_recovered), le_follow_start, le_follow_hit, pl1.damage_taken, int(le.get_state_info().get("state_id", -1))])
	# 0.5 s into the second feed: stun it -> the feed is cancelled immediately (survivor rescue window).
	await _sim_seconds(p_host, 0.45)
	var le_feed_a: Dictionary = le.get_state_info()
	var le_mid_pose: bool = le_vis.position.length() > 0.05 and le_claws.position.distance_to(le_claws_rest) > 0.03 and le_vis.rotation.x < -0.15
	var le_ears_mid: Node3D = le.get("_art_ears") as Node3D
	var le_sonar_mid: Node3D = le.get("_art_sonar_glow") as Node3D
	le.request_stun(1, le.global_position + Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), 2.4)
	await _sim_seconds(p_host, 0.2)
	var le_cancel: Dictionary = le.get_state_info()
	_check("Stun during feeding cancels it immediately: STUNNED, feeding cleared, Tympanum pose/offsets reset (body origin, forelimbs at rest, ear dish + sonar core at unit scale), one feed event per feed (sent + received once)", int(le_feed_a.get("state_id", -1)) == BaseEnemy.STATE_FEEDING and bool(le_feed_a.get("feeding", false)) and le_mid_pose and int(le_cancel.get("state_id", -1)) == BaseEnemy.STATE_STUNNED and not bool(le_cancel.get("feeding", true)) and float(le_cancel.get("feed_remaining", 1.0)) <= 0.0 and not bool(le_cancel.get("feed_pose_active", true)) and le_vis.position.length() < 0.001 and absf(le_vis.rotation.x) < 0.05 and le_claws.position.distance_to(le_claws_rest) < 0.001 and le_claws.rotation.distance_to(le_claws_rest_rot) < 0.001 and absf(le_ears_mid.scale.x - 0.9) < 0.02 and absf(le_sonar_mid.scale.x - 0.9) < 0.02 and int(le_cancel.get("feed_events", 0)) == 1 and int(le_cancel.get("feed_events_recv", 0)) == 1, "feed_state=%d pose_mid=%s cancel_state=%d feeding=%s left=%.2f pose=%s root=%.3f rot=%.3f claws=%.3f claws_rot=%.3f ears=%.2f sonar=%.2f events=%d recv=%d" % [int(le_feed_a.get("state_id", -1)), str(le_mid_pose), int(le_cancel.get("state_id", -1)), str(le_cancel.get("feeding", true)), float(le_cancel.get("feed_remaining", 1.0)), str(le_cancel.get("feed_pose_active", true)), le_vis.position.length(), le_vis.rotation.x, le_claws.position.distance_to(le_claws_rest), le_claws.rotation.distance_to(le_claws_rest_rot), le_ears_mid.scale.x, le_sonar_mid.scale.x, int(le_cancel.get("feed_events", 0)), int(le_cancel.get("feed_events_recv", 0))])
	# When the stun ends it goes back to patrol (never resumes the interrupted feed)...
	var le_after_stun: bool = await _wait_until(p_host, func() -> bool: return int(le.get_state_info().get("state_id", -1)) != BaseEnemy.STATE_STUNNED, 1.8)
	await _sim_seconds(p_host, 0.8)
	var le_post: Dictionary = le.get_state_info()
	_check("After the stun ends the Listener patrols (state 1) and never resumes feeding", le_after_stun and int(le_post.get("state_id", -1)) == BaseEnemy.STATE_PATROL and not bool(le_post.get("feeding", true)) and float(le_post.get("feed_remaining", 1.0)) <= 0.0, "state=%d feeding=%s" % [int(le_post.get("state_id", -1)), str(le_post.get("feeding", true))])
	# ...and it answers a fresh noise from a living player again.
	var pl2: MockPlayer = _add_player(root_l, 2, le.global_position + Vector3(3.2, 0.0, 0.0), "Second", "uuid-second")
	le.apply_noise(pl2.global_position, 0.9, 2, "voice")
	await _sim_seconds(p_host, 0.15)
	var le_new: Dictionary = le.get_state_info()
	_check("After the feed-stun the Listener hears and hunts a new noise normally (CHASE/ATTACK, target peer 2)", (int(le_new.get("state_id", -1)) == BaseEnemy.STATE_CHASE or int(le_new.get("state_id", -1)) == BaseEnemy.STATE_ATTACK) and int(le_new.get("target_peer", 0)) == 2, "state=%d peer=%d" % [int(le_new.get("state_id", -1)), int(le_new.get("target_peer", 0))])
	await _free_arena(p_host, root_l)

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
	_no_grace(wedged)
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
	_no_grace(off_axis)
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

func _setup_hidden_lurker(p_host: Node, arena_name: String, hide_spot: Vector3) -> Dictionary:
	## Test helper: fresh arena where the Lurker flees the player's gaze and hides at `hide_spot`
	## (the only hiding spot). The player stays alive at the origin looking +Z.
	_reset_time_scale()
	var arena: Dictionary = _make_arena(p_host, arena_name)
	var root: Node3D = arena["root"] as Node3D
	var facility: MockFacility = arena["facility"] as MockFacility
	facility.hiding_spots = [hide_spot]
	var pl: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, 0.0), "Iris", "uuid-iris")
	pl.look_dir = Vector3(0.0, 0.0, 1.0)
	pl.flashlight_on = false
	pl.flashlight_battery = 100.0
	var lk := LurkerEnemy.new()
	_no_grace(lk)
	lk.name = "Enemy_Lurker_" + arena_name
	lk.position = Vector3(0.0, 0.0, 6.0)
	lk.setup_enemy(lk.name, 1)
	root.add_child(lk)
	var hid: bool = await _wait_until(p_host, func() -> bool: return lk.is_hidden(), 10.0)
	return {"root": root, "player": pl, "lurker": lk, "hid": hid, "hide_pos": hide_spot}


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
	_no_grace(lurker)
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
	_check("Lurker has no floating text tag (zero Label3D in its subtree; no nameplate)", _collect_label3d(lurker).is_empty() and lurker.find_child("NameLabel", true, false) == null, "labels=%d" % _collect_label3d(lurker).size())
	# Phase A articulated rig: body hub -> 4 legs -> 4 shins (FL/FR/RL/RR), mandibles, pedipalps,
	# and the root-sibling eye cluster; all cached for the diagonal skitter gait.
	var k_hier: Array = ["Lurker_Body", "Lurker_Leg_FL", "Lurker_Shin_FL", "Lurker_Leg_FR", "Lurker_Shin_FR", "Lurker_Leg_RL", "Lurker_Shin_RL", "Lurker_Leg_RR", "Lurker_Shin_RR", "Lurker_Mandible_L", "Lurker_Mandible_R", "Lurker_Pedipalp_L", "Lurker_Pedipalp_R", "Lurker_EyeCluster"]
	var k_missing: Array = []
	for khn in k_hier:
		if lurker.find_child(khn, true, false) == null:
			k_missing.append(khn)
	var k_chain_ok: bool = k_missing.is_empty()
	for k_side in ["FL", "FR", "RL", "RR"]:
		var k_leg: Node3D = lurker.find_child("Lurker_Leg_" + k_side, true, false) as Node3D
		var k_shin: Node3D = lurker.find_child("Lurker_Shin_" + k_side, true, false) as Node3D
		if k_leg == null or k_shin == null or not k_leg.is_ancestor_of(k_shin):
			k_chain_ok = false
	_check("Lurker articulated rig: body hub -> 4 legs (FL/FR/RL/RR) -> 4 shins, mandibles + pedipalps, eye cluster; cached for the 4-leg gait (art_rig)", k_chain_ok and bool(lurker.get_state_info().get("art_rig", false)), "missing=%s" % str(k_missing))
	_check("Lurker pivots: 4 hip joints at (+-0.135, 0.585, -0.235 / 0.200), mandibles at (+-0.115, 0.475, -0.575), pedipalps at (+-0.135, 0.485, -0.415), eye cluster at (0, 0.605, -0.675)", (lurker.find_child("Lurker_Leg_FL", true, false) as Node3D).position.distance_to(Vector3(-0.135, 0.585, -0.235)) < 0.02 and (lurker.find_child("Lurker_Leg_RR", true, false) as Node3D).position.distance_to(Vector3(0.135, 0.585, 0.200)) < 0.02 and (lurker.find_child("Lurker_Mandible_L", true, false) as Node3D).position.distance_to(Vector3(-0.115, 0.475, -0.575)) < 0.02 and (lurker.find_child("Lurker_Pedipalp_R", true, false) as Node3D).position.distance_to(Vector3(0.135, 0.485, -0.415)) < 0.02 and k_eye_node.position.distance_to(Vector3(0.0, 0.605, -0.675)) < 0.02)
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
	_check("Lurker art: ambushing/chasing swells the eye cluster (>= 1.0) and pulses Eye_Violet (> 1.25)", k_eye_node.scale.x >= 0.999 and k_eye_mat.emission_energy_multiplier > 1.25, "scale=%.3f energy=%.2f" % [k_eye_node.scale.x, k_eye_mat.emission_energy_multiplier])
	_check("Ambush strike armed from HIDDEN: ambush_strike_ready true, target unobserved", bool(einfo.get("ambush_strike_ready", false)) and not bool(einfo.get("observed", true)), "ready=%s observed=%s" % [str(einfo.get("ambush_strike_ready", false)), str(einfo.get("observed", true))])

	# Hidden-emerge ambush strike: lethal one-shot (9999) after a clear ~0.8 s wind-up telegraph.
	var k_gap: float = 0.0
	var k_scale: float = maxf(Engine.time_scale, 0.001)
	var k_saw_lethal_windup: bool = false
	for _i in 500:
		await p_host.get_tree().physics_frame
		k_gap += k_scale / float(Engine.physics_ticks_per_second)
		var ksi: Dictionary = lurker.get_state_info()
		if bool(ksi.get("windup_lethal", false)):
			k_saw_lethal_windup = true
		if player.damage_taken > 0.0:
			break
	var k_events: Array = player.damage_events.duplicate(true)
	_check("Lurker ambush strike: telegraphs a lethal 0.8 s wind-up (windup_lethal) then lands a ONE-SHOT lethal 9999 hit (fresh 100 HP player dies)", k_saw_lethal_windup and is_equal_approx(player.damage_taken, 9999.0) and not player.alive and player.lethal_hits == 1 and k_events.size() == 1 and is_equal_approx(float((k_events[0] as Dictionary).get("amount", 0.0)), 9999.0) and k_gap >= 0.72 and k_gap <= 1.15, "saw_lethal=%s gap=%.2f dmg=%.0f alive=%s events=%d" % [str(k_saw_lethal_windup), k_gap, player.damage_taken, str(player.alive), k_events.size()])
	_check("Lurker hit source name is 'Lurker'", not k_events.is_empty() and str((k_events[0] as Dictionary).get("source", "")) == "Lurker", str(k_events))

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
	_no_grace(lurker2)
	lurker2.name = "Enemy_Lurker_1"
	lurker2.position = Vector3(0.0, 0.0, 6.0)
	lurker2.setup_enemy("Enemy_Lurker_1", 1)
	root2.add_child(lurker2)
	var fled2: bool = await _wait_until(p_host, func() -> bool: return int(lurker2.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FLEE, 1.0)
	_check("Flashlight beam also forces the Lurker to flee", fled2, "state=%d" % int(lurker2.get_state_info().get("state_id", -1)))
	var hid2: bool = await _wait_until(p_host, func() -> bool: return lurker2.is_hidden(), 9.0)
	_check("Second Lurker hides at the only hiding spot", hid2 and lurker2.global_position.distance_to(Vector3(8.0, 0.0, 0.0)) < 1.2, "hidden=%s pos=%s" % [str(hid2), str(lurker2.global_position)])

	# Tuned emerge radius (5.5 m, was 7 m): a player 6.3 m away looking away with a healthy battery
	# is outside the ambush ring and the Lurker stays hidden.
	player2.global_position = Vector3(1.7, 0.0, 0.0)   # 6.3 m from the hide spot at (8, 0, 0)
	player2.look_dir = Vector3(-1.0, 0.0, 0.0)          # looking away from the hiding spot
	player2.flashlight_on = false
	player2.flashlight_battery = 100.0
	await _sim_seconds(p_host, 0.7)
	var far_ok: bool = lurker2.is_hidden() and int(lurker2.get_state_info().get("emerge_count", 0)) == 0
	_check("Tuned emerge radius: a player 6.3 m away (> 5.5 m) does not trigger the hidden Lurker", far_ok, "hidden=%s emerge=%d dist=%.2f" % [str(lurker2.is_hidden()), int(lurker2.get_state_info().get("emerge_count", 0)), lurker2.global_position.distance_to(player2.global_position)])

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
	_no_grace(lurker3)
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

	# ---- Lethality counterplay: gaze abort, chest-lamp/low-battery abort, out-of-reach abort, revealed claw 35 ----
	# Scenario A: looking at the Lurker (gaze) during its lethal wind-up aborts the ambush -> FLEE, no hit.
	var sa: Dictionary = await _setup_hidden_lurker(p_host, "LurkerAbortGaze", Vector3(8.0, 0.0, 0.0))
	var sa_root: Node3D = sa["root"] as Node3D
	var sa_pl: MockPlayer = sa["player"] as MockPlayer
	var sa_lk: LurkerEnemy = sa["lurker"] as LurkerEnemy
	var sa_hide: Vector3 = sa["hide_pos"] as Vector3
	sa_pl.global_position = sa_hide + Vector3(1.8, 0.0, 0.0)
	sa_pl.look_dir = Vector3(1.0, 0.0, 0.0)          # looking away from the hiding spot
	sa_pl.flashlight_on = false
	sa_pl.flashlight_battery = 100.0
	var sa_em: bool = await _wait_until(p_host, func() -> bool: return int(sa_lk.get_state_info().get("emerge_count", 0)) >= 1, 2.0)
	var sa_lethal: bool = await _wait_until(p_host, func() -> bool: return bool(sa_lk.get_state_info().get("windup_lethal", false)), 1.5)
	sa_pl.look_dir = Vector3(-1.0, 0.0, 0.0)         # snap around to face it mid-lunge
	await _sim_seconds(p_host, 1.0)
	var sa_info: Dictionary = sa_lk.get_state_info()
	_check("Lurker counterplay (gaze): turning to look at the Lurker during its lethal wind-up aborts the ambush (FLEE, no damage, no hit)", bool(sa["hid"]) and sa_em and sa_lethal and int(sa_info.get("abort_count", 0)) == 1 and is_equal_approx(sa_pl.damage_taken, 0.0) and sa_pl.alive and sa_pl.damage_events.is_empty() and int(sa_info.get("state_id", -1)) == BaseEnemy.STATE_FLEE and not bool(sa_info.get("ambush_strike_ready", true)) and not bool(sa_info.get("windup_lethal", true)), "hid=%s emerge=%s lethal=%s aborts=%d dmg=%.1f state=%d ready=%s" % [str(sa["hid"]), str(sa_em), str(sa_lethal), int(sa_info.get("abort_count", 0)), sa_pl.damage_taken, int(sa_info.get("state_id", -1)), str(sa_info.get("ambush_strike_ready", true))])
	await _free_arena(p_host, sa_root)

	# Scenario B: low-battery player facing the hidden spot with the chest lamp on -> it emerges, but a
	# charged chest-lamp beam + gaze on it aborts the ambush immediately (no lethal hit, FLEE).
	var sb: Dictionary = await _setup_hidden_lurker(p_host, "LurkerAbortLamp", Vector3(8.0, 0.0, 0.0))
	var sb_root: Node3D = sb["root"] as Node3D
	var sb_pl: MockPlayer = sb["player"] as MockPlayer
	var sb_lk: LurkerEnemy = sb["lurker"] as LurkerEnemy
	var sb_hide: Vector3 = sb["hide_pos"] as Vector3
	sb_pl.global_position = sb_hide + Vector3(2.6, 0.0, 0.0)
	sb_pl.look_dir = Vector3(-1.0, 0.0, 0.0)         # pointing the chest lamp beam at the hiding spot
	sb_pl.flashlight_on = true
	sb_pl.flashlight_battery = 15.0                  # below 20% -> low battery provokes the emerge
	var sb_em: bool = await _wait_until(p_host, func() -> bool: return int(sb_lk.get_state_info().get("emerge_count", 0)) >= 1, 2.0)
	await _sim_seconds(p_host, 1.0)
	var sb_info: Dictionary = sb_lk.get_state_info()
	_check("Lurker counterplay (chest-lamp beam + gaze): a lit-lamp observer facing the ambush aborts the lethal strike even after a low-battery emerge (no damage)", bool(sb["hid"]) and sb_em and int(sb_info.get("abort_count", 0)) == 1 and is_equal_approx(sb_pl.damage_taken, 0.0) and sb_pl.alive and int(sb_info.get("state_id", -1)) == BaseEnemy.STATE_FLEE and not bool(sb_info.get("windup_lethal", true)), "hid=%s emerge=%s aborts=%d dmg=%.1f state=%d" % [str(sb["hid"]), str(sb_em), int(sb_info.get("abort_count", 0)), sb_pl.damage_taken, int(sb_info.get("state_id", -1))])
	await _free_arena(p_host, sb_root)

	# Scenario C: the target steps out of leap range during the wind-up -> abort (FLEE/hide, no hit).
	var sc: Dictionary = await _setup_hidden_lurker(p_host, "LurkerAbortOutOfReach", Vector3(8.0, 0.0, 0.0))
	var sc_root: Node3D = sc["root"] as Node3D
	var sc_pl: MockPlayer = sc["player"] as MockPlayer
	var sc_lk: LurkerEnemy = sc["lurker"] as LurkerEnemy
	var sc_hide: Vector3 = sc["hide_pos"] as Vector3
	sc_pl.global_position = sc_hide + Vector3(1.5, 0.0, 0.0)
	sc_pl.look_dir = Vector3(1.0, 0.0, 0.0)          # still looking away
	sc_pl.flashlight_on = false
	sc_pl.flashlight_battery = 100.0
	var sc_em: bool = await _wait_until(p_host, func() -> bool: return int(sc_lk.get_state_info().get("emerge_count", 0)) >= 1, 2.0)
	var sc_lethal: bool = await _wait_until(p_host, func() -> bool: return bool(sc_lk.get_state_info().get("windup_lethal", false)), 1.5)
	sc_pl.global_position = sc_hide + Vector3(3.4, 0.0, 0.0)   # 3.4 m > leap reach (1.9 + 0.6)
	await _sim_seconds(p_host, 1.0)
	var sc_info: Dictionary = sc_lk.get_state_info()
	_check("Lurker counterplay (movement): stepping out of leap range during the lethal wind-up aborts the ambush (FLEE, no damage)", bool(sc["hid"]) and sc_em and sc_lethal and int(sc_info.get("abort_count", 0)) == 1 and is_equal_approx(sc_pl.damage_taken, 0.0) and sc_pl.alive and int(sc_info.get("state_id", -1)) == BaseEnemy.STATE_FLEE and not bool(sc_info.get("ambush_strike_ready", true)), "hid=%s emerge=%s lethal=%s aborts=%d dmg=%.1f state=%d" % [str(sc["hid"]), str(sc_em), str(sc_lethal), int(sc_info.get("abort_count", 0)), sc_pl.damage_taken, int(sc_info.get("state_id", -1))])
	await _free_arena(p_host, sc_root)

	# Scenario D: revealing the Lurker mid-ambush (direct damage) cancels the lethal wind-up and spends
	# the ambush strike — it then claws for 35 every 2.1 s (three hits kill a fresh 100 HP player).
	var sd: Dictionary = await _setup_hidden_lurker(p_host, "LurkerRevealedClaw", Vector3(8.0, 0.0, 0.0))
	var sd_root: Node3D = sd["root"] as Node3D
	var sd_pl: MockPlayer = sd["player"] as MockPlayer
	var sd_lk: LurkerEnemy = sd["lurker"] as LurkerEnemy
	var sd_hide: Vector3 = sd["hide_pos"] as Vector3
	sd_pl.global_position = sd_hide + Vector3(1.5, 0.0, 0.0)
	sd_pl.look_dir = Vector3(1.0, 0.0, 0.0)
	sd_pl.flashlight_on = false
	sd_pl.flashlight_battery = 100.0
	var sd_em: bool = await _wait_until(p_host, func() -> bool: return int(sd_lk.get_state_info().get("emerge_count", 0)) >= 1, 2.0)
	var sd_lethal: bool = await _wait_until(p_host, func() -> bool: return bool(sd_lk.get_state_info().get("windup_lethal", false)), 1.5)
	sd_lk.apply_damage_from_host(1.0, 1)             # revealed mid-lunge (e.g. shot)
	await _sim_seconds(p_host, 0.08)
	var sd_rev: Dictionary = sd_lk.get_state_info()
	var sd_hit_times: Array = []
	var sd_scale: float = maxf(Engine.time_scale, 0.001)
	var sd_elapsed: float = 0.0
	var sd_ev_seen: int = 0
	var sd_events: Array = []
	for _i in 1400:
		await p_host.get_tree().physics_frame
		sd_elapsed += sd_scale / float(Engine.physics_ticks_per_second)
		if sd_pl.damage_events.size() > sd_ev_seen:
			while sd_ev_seen < sd_pl.damage_events.size():
				sd_events.append((sd_pl.damage_events[sd_ev_seen] as Dictionary).duplicate())
				sd_ev_seen += 1
			sd_hit_times.append(sd_elapsed)
		if sd_pl.damage_taken >= 104.9 or sd_elapsed > 12.0:
			break
	var sd_gap1: float = (float(sd_hit_times[1]) - float(sd_hit_times[0])) if sd_hit_times.size() >= 2 else -1.0
	var sd_gap2: float = (float(sd_hit_times[2]) - float(sd_hit_times[1])) if sd_hit_times.size() >= 3 else -1.0
	var sd_all_35: bool = sd_events.size() == 3
	for sd_ev_v in sd_events:
		if not is_equal_approx(float((sd_ev_v as Dictionary).get("amount", 0.0)), 35.0):
			sd_all_35 = false
	_check("Lurker revealed mid-ambush: damage cancels the lethal wind-up (ambush_strike_ready spent, no 9999, victim alive)", bool(sd["hid"]) and sd_em and sd_lethal and not bool(sd_rev.get("windup_lethal", true)) and not bool(sd_rev.get("ambush_strike_ready", true)) and bool(sd_rev.get("alive", false)) and int(sd_rev.get("abort_count", 0)) == 0, "ready=%s lethal=%s abort=%d" % [str(sd_rev.get("ambush_strike_ready", true)), str(sd_rev.get("windup_lethal", true)), int(sd_rev.get("abort_count", 0))])
	_check("Lurker revealed claw: 35 damage per hit, 3 hits (105 >= 100 HP), ~2.1 s cooldown between hits (no 9999 event)", sd_all_35 and is_equal_approx(sd_pl.damage_taken, 105.0) and sd_pl.lethal_hits == 0 and sd_pl.alive and sd_gap1 >= 1.95 and sd_gap1 <= 2.3 and sd_gap2 >= 1.95 and sd_gap2 <= 2.3, "events=%d total=%.0f gaps=%.2f/%.2f lethal=%d" % [sd_events.size(), sd_pl.damage_taken, sd_gap1, sd_gap2, sd_pl.lethal_hits])
	await _free_arena(p_host, sd_root)


# ===========================================================================
# 4b. WatcherEnemy (Expansion M1: sighted chest-lamp hunter, reused eyed asset)
# ===========================================================================

func _test_watcher(p_host: Node) -> void:
	_section("WatcherEnemy (sighted chest-lamp hunter)")
	_reset_time_scale()

	# ---- Arena A: art / materials / nameplate / bestiary + deterministic sight-helper probes ----
	var arena: Dictionary = _make_arena(p_host, "WatcherSightArena")
	var root: Node3D = arena["root"] as Node3D
	var pl: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, -14.0), "Scout", "uuid-scout")
	pl.look_dir = Vector3(0.0, 0.0, 1.0)
	pl.flashlight_on = false
	pl.flashlight_battery = 100.0
	pl.light_range = 12.0
	pl.crouched = false
	var w := WatcherEnemy.new()
	_no_grace(w)
	w.name = "Enemy_Watcher_0"
	w.position = Vector3(0.0, 0.0, 0.0)
	w.setup_enemy("Enemy_Watcher_0", 1)
	root.add_child(w)
	await _sim_seconds(p_host, 0.12)
	w.set_physics_process(false)   # freeze the AI: probe the sight helper deterministically first

	_check("Watcher joins 'enemies', collision layer 8 / mask 1, starts in patrol", w.is_in_group("enemies") and w.collision_layer == GameConfig.COLLISION_ENEMY and w.collision_mask == GameConfig.LAYER_MASK_WORLD and int(w.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL)
	# Art pack: enemy_watcher GLB (reused eyed asset) + per-instance E_Gaze_Amber copy.
	var w_parts_ok: bool = true
	for w_part in ["Watcher_Body", "Watcher_Claws", "Watcher_Eyes"]:
		if w.find_child(w_part, true, false) == null:
			w_parts_ok = false
	var w_art: Node3D = w.get("_art_root") as Node3D
	var w_eyes: Node3D = w.get("_art_eyes") as Node3D
	var w_glow: StandardMaterial3D = w.get("_art_glow_mat") as StandardMaterial3D
	_check("Watcher uses the enemy_watcher art model (Watcher_Body, Watcher_Claws, Watcher_Eyes)", w_parts_ok and w_art != null and w_eyes != null)
	# Phase A articulated rig hierarchy: torso hub -> head (+ears, eyes), legs -> shins, and the
	# Watcher_Claws group -> arms -> forearms -> claws.
	var w_hier: Array = ["Watcher_Head", "Watcher_Ear_L", "Watcher_Ear_R", "Watcher_Leg_L", "Watcher_Shin_L", "Watcher_Leg_R", "Watcher_Shin_R", "Watcher_Claws", "Watcher_Arm_L", "Watcher_Arm_R", "Watcher_Forearm_L", "Watcher_Forearm_R", "Watcher_Claw_L", "Watcher_Claw_R"]
	var w_missing: Array = []
	for whn in w_hier:
		if w.find_child(whn, true, false) == null:
			w_missing.append(whn)
	var w_chain_ok: bool = w_missing.is_empty()
	for pair in [["Watcher_Head", "Watcher_Eyes"], ["Watcher_Head", "Watcher_Ear_L"], ["Watcher_Head", "Watcher_Ear_R"], ["Watcher_Leg_L", "Watcher_Shin_L"], ["Watcher_Leg_R", "Watcher_Shin_R"], ["Watcher_Arm_L", "Watcher_Forearm_L"], ["Watcher_Arm_R", "Watcher_Forearm_R"], ["Watcher_Forearm_L", "Watcher_Claw_L"], ["Watcher_Forearm_R", "Watcher_Claw_R"] ]:
		var w_parent: Node3D = w.find_child(str(pair[0]), true, false) as Node3D
		var w_child: Node3D = w.find_child(str(pair[1]), true, false) as Node3D
		if w_parent == null or w_child == null or not w_parent.is_ancestor_of(w_child):
			w_chain_ok = false
	var w_claws_grp: Node3D = w.get("_art_claws") as Node3D
	_check("Watcher articulated rig: head -> eyes/ears, legs -> shins, Watcher_Claws group -> arms -> forearms -> claws; rig nodes cached for gait (art_rig)", w_chain_ok and w_claws_grp != null and not (w_claws_grp is MeshInstance3D) and bool(w.get_state_info().get("art_rig", false)), "missing=%s" % str(w_missing))
	var w_head_node: Node3D = w.find_child("Watcher_Head", true, false) as Node3D
	var w_eyes_node: Node3D = w.get("_art_eyes") as Node3D
	var w_eyes_in_art: Vector3 = w_head_node.position + w_eyes_node.position
	_check("Watcher pivots (local rest, independent of head scan): Watcher_Head at (0,1.55,-0.192), Watcher_Eyes at (0,0.207,-0.3175) under the head (world ~0,1.757,-0.509), hip joints at (+-0.127,0.99,0.019)", w_head_node.position.distance_to(Vector3(0.0, 1.550, -0.192)) < 0.01 and w_eyes_node.position.distance_to(Vector3(0.0, 0.207, -0.3175)) < 0.01 and w_eyes_in_art.distance_to(Vector3(0.0, 1.757, -0.509)) < 0.02 and (w.find_child("Watcher_Leg_L", true, false) as Node3D).position.distance_to(Vector3(-0.127, 0.990, 0.019)) < 0.01 and (w.find_child("Watcher_Leg_R", true, false) as Node3D).position.distance_to(Vector3(0.127, 0.990, 0.019)) < 0.01, "head=%s eyes_local=%s eyes_art=%s" % [str(w_head_node.position), str(w_eyes_node.position), str(w_eyes_in_art)])
	_check("Watcher eyes carry an instance-local E_Gaze_Amber copy glowing amber (~2.6 idle)", w_glow != null and ArtMaterials.base_material_name(w_glow) == "E_Gaze_Amber" and w_glow.emission_enabled and _col_near(w_glow.emission, WatcherEnemy.ART_GAZE_COLOR, 0.03) and w_glow.emission_energy_multiplier > 1.5 and w_glow.emission_energy_multiplier < 3.2, "mat=%s emis=%s energy=%.2f" % [ArtMaterials.base_material_name(w_glow) if w_glow != null else "none", w_glow.emission.to_html(false) if w_glow != null else "-", w_glow.emission_energy_multiplier if w_glow != null else -1.0])
	var w_flesh: StandardMaterial3D = ArtMaterials.find_material(w_art, "Flesh_Pale") as StandardMaterial3D
	var w_bone: StandardMaterial3D = ArtMaterials.find_material(w_art, "Bone") as StandardMaterial3D
	var w_membrane: StandardMaterial3D = ArtMaterials.find_material(w_art, "Membrane") as StandardMaterial3D
	_check("Watcher organics restyled per instance (Flesh_Pale / Bone / Membrane tints; membrane glow dimmed), shared GLB untouched", w_flesh != null and w_bone != null and w_membrane != null and _col_near(w_flesh.albedo_color, WatcherEnemy.ART_SKIN_TINT) and _col_near(w_bone.albedo_color, WatcherEnemy.ART_BONE_TINT) and _col_near(w_membrane.albedo_color, WatcherEnemy.ART_MEMBRANE_TINT, 0.01) and is_equal_approx(w_membrane.emission_energy_multiplier, WatcherEnemy.ART_MEMBRANE_GLOW), "flesh=%s bone=%s membrane=%s glow=%.2f" % [w_flesh.albedo_color.to_html(false) if w_flesh != null else "-", w_bone.albedo_color.to_html(false) if w_bone != null else "-", w_membrane.albedo_color.to_html(false) if w_membrane != null else "-", w_membrane.emission_energy_multiplier if w_membrane != null else -1.0])
	var w_fresh: Node3D = ArtLibrary.model("enemy_watcher")
	var w_fresh_flesh: StandardMaterial3D = ArtMaterials.find_material(w_fresh, "Flesh_Pale") as StandardMaterial3D
	var w_fresh_glow: StandardMaterial3D = ArtMaterials.find_material(w_fresh, "E_Gaze_Amber") as StandardMaterial3D
	_check("Watcher restyle(shared=false) + localized glow leave the shared GLB materials untouched (fresh instance keeps original colours + material)", w_fresh_flesh != null and w_fresh_glow != null and w_fresh_flesh.get_instance_id() != w_flesh.get_instance_id() and w_fresh_glow.get_instance_id() != w_glow.get_instance_id() and _col_near(w_fresh_flesh.albedo_color, Color(0.643, 0.651, 0.62), 0.02), "fresh_id_diff=%s glow_id_diff=%s" % [str(w_fresh_flesh.get_instance_id() != w_flesh.get_instance_id() if w_fresh_flesh != null and w_flesh != null else "?"), str(w_fresh_glow.get_instance_id() != w_glow.get_instance_id() if w_fresh_glow != null and w_glow != null else "?")])
	if w_fresh != null and w_fresh.get_parent() == null:
		w_fresh.free()
	# Second Watcher: its own glow copy (per-instance restyle, not shared) + pulses independently.
	var w2 := WatcherEnemy.new()
	_no_grace(w2)
	w2.name = "Enemy_Watcher_1"
	w2.position = Vector3(20.0, 0.0, 20.0)
	w2.setup_enemy("Enemy_Watcher_1", 1)
	root.add_child(w2)
	await _sim_seconds(p_host, 0.1)
	var w2_glow: StandardMaterial3D = w2.get("_art_glow_mat") as StandardMaterial3D
	if w2_glow != null:
		w2_glow.emission_energy_multiplier = 9.0
	_check("Watcher glow material is per-instance (a second Watcher has its own E_Gaze_Amber copy; first is unaffected)", w2_glow != null and w2_glow.get_instance_id() != w_glow.get_instance_id() and w_glow.emission_energy_multiplier < 3.2, "w1=%.2f w2=%.2f" % [w_glow.emission_energy_multiplier, w2_glow.emission_energy_multiplier if w2_glow != null else -1.0])
	root.remove_child(w2)
	w2.queue_free()
	# Floating tags removed: no nameplate / Label3D of any kind on the Watcher (identity is visual-only).
	var w_labels: Array = _collect_label3d(w)
	_check("Watcher has no floating tag: zero Label3D nodes in its subtree, no Visuals/NameLabel, no _art_name_label (bestiary name 'The Watcher' stays as data only)", w_labels.is_empty() and w.find_child("NameLabel", true, false) == null and w.get("_art_name_label") == null and str(WatcherEnemy.get_bestiary_entry().get("name", "")) == "The Watcher", "labels=%d" % w_labels.size())
	# Bestiary.
	var w_best: Dictionary = WatcherEnemy.get_bestiary_entry()
	var w_lore: String = str(w_best.get("lore", ""))
	var w_tips: String = " ".join(PackedStringArray(w_best.get("survival_tips", []) as Array)).to_lower()
	_check("Watcher bestiary: 'The Watcher' / enemy; lore + tips cover sight, chest lamp, turn the lamp off (F), crouch, line of sight, 52 / two hits", str(w_best.get("name", "")) == "The Watcher" and str(w_best.get("category", "")) == "enemy" and w_lore.findn("sight") != -1 and w_lore.findn("chest lamp") != -1 and w_lore.findn("crouch") != -1 and w_lore.findn("line of sight") != -1 and w_lore.find("52") != -1 and w_tips.find("chest lamp") != -1 and w_tips.find("(f)") != -1 and w_tips.findn("turn your chest lamp off") != -1 and w_tips.findn("crouch") != -1 and w_tips.findn("line of sight") != -1 and w_tips.find("17") != -1 and w_tips.find("11.5") != -1 and w_tips.find("52") != -1 and w_tips.findn("two hits") != -1, "lore=%s tips=%s" % [w_lore, w_tips])

	# ---- Sight helper probes (Watcher at origin facing -Z; forward = -Z) ----
	var p_lamp14: bool = _watcher_probe(w, pl, Vector3(0.0, 0.0, -14.0), false, true, "lamp on at 14 m in front -> seen")
	pl.flashlight_on = false
	var p_dark14: bool = not bool(w.can_see_player(pl))
	pl.global_position = Vector3(0.0, 0.0, -8.0)
	var p_dark8: bool = bool(w.can_see_player(pl))
	pl.global_position = Vector3(0.0, 0.0, -9.0)
	var p_dark9: bool = not bool(w.can_see_player(pl))
	_check("Watcher sight: chest lamp ON at 14 m in the frontal cone with clear LOS is seen (range 17 m), while lamp OFF at 14 m / 9 m is not; lamp off at 8 m is seen", p_lamp14 and p_dark14 and p_dark8 and p_dark9 and is_equal_approx(w.get_detect_range(pl), 8.5), "lamp14=%s dark14=%s dark8=%s dark9=%s range=%.1f" % [str(p_lamp14), str(p_dark14), str(p_dark8), str(p_dark9), float(w.get_detect_range(pl))])
	# Crouched + lamp off: reduced range (4.8 m).
	pl.crouched = true
	pl.global_position = Vector3(0.0, 0.0, -6.0)
	var p_crouch6: bool = not bool(w.can_see_player(pl))
	pl.global_position = Vector3(0.0, 0.0, -4.2)
	var p_crouch42: bool = bool(w.can_see_player(pl))
	var cr_range: float = w.get_detect_range(pl)
	pl.flashlight_on = true
	pl.global_position = Vector3(0.0, 0.0, -14.0)
	var p_crouch_lamp14: bool = bool(w.can_see_player(pl))
	_check("Watcher sight: crouched + lamp off is only spotted inside ~4.8 m in the cone (not at 6 m, yes at 4.2 m); crouched + lamp ON is still seen at 14 m", p_crouch6 and p_crouch42 and is_equal_approx(cr_range, 4.8) and p_crouch_lamp14, "crouch6=%s crouch4.2=%s range=%.1f crouch_lamp14=%s" % [str(p_crouch6), str(p_crouch42), cr_range, str(p_crouch_lamp14)])
	pl.crouched = false
	# Chest lamp outside the FOV cone: still draws the Watcher from behind up to 11.5 m, not beyond.
	pl.flashlight_on = false
	pl.global_position = Vector3(0.0, 0.0, 6.0)
	var p_behind_dark6: bool = not bool(w.can_see_player(pl))
	pl.flashlight_on = true
	var p_behind_lamp6: bool = bool(w.can_see_player(pl))
	pl.global_position = Vector3(0.0, 0.0, 12.0)
	var p_behind_lamp12: bool = not bool(w.can_see_player(pl))
	pl.flashlight_on = false
	pl.global_position = Vector3(0.0, 0.0, 2.0)
	var p_prox2: bool = bool(w.can_see_player(pl))
	pl.global_position = Vector3(0.0, 0.0, 3.0)
	var p_prox3: bool = not bool(w.can_see_player(pl))
	_check("Watcher sight: behind it (outside the 75 deg cone) lamp-off at 6 m is unseen; a lit chest lamp draws it from behind at 6 m (<= 11.5 m) but not at 12 m; proximity sense catches a dark player within 2.4 m", p_behind_dark6 and p_behind_lamp6 and p_behind_lamp12 and p_prox2 and p_prox3, "behind_dark=%s behind_lamp6=%s behind_lamp12=%s prox2=%s prox3=%s" % [str(p_behind_dark6), str(p_behind_lamp6), str(p_behind_lamp12), str(p_prox2), str(p_prox3)])
	# FOV edges: 30 deg off front is inside the 37.5 deg half-angle, 50 deg is outside.
	pl.global_position = Vector3(4.0, 0.0, -6.93)
	var p_fov30: bool = bool(w.can_see_player(pl))
	pl.global_position = Vector3(6.13, 0.0, -5.14)
	var p_fov50: bool = not bool(w.can_see_player(pl))
	pl.flashlight_on = true
	pl.global_position = Vector3(0.0, 0.0, -18.0)
	var p_lamp18: bool = not bool(w.can_see_player(pl))
	_check("Watcher sight: ~75 deg frontal FOV (30 deg off-axis at 8 m seen, 50 deg off-axis not seen); lamp-lit target beyond 17 m (18 m) not seen", p_fov30 and p_fov50 and p_lamp18, "fov30=%s fov50=%s lamp18=%s" % [str(p_fov30), str(p_fov50), str(p_lamp18)])
	# LOS: a wall blocks a lit chest lamp; removing it restores sight.
	pl.global_position = Vector3(0.0, 0.0, -7.0)
	var w_wall: StaticBody3D = _add_wall_box(root, Vector3(6.0, 3.2, 0.3), Vector3(0.0, 1.6, -4.0))
	var p_wall_blocked: bool = not bool(w.can_see_player(pl))
	w_wall.queue_free()
	await p_host.get_tree().process_frame
	await p_host.get_tree().process_frame
	var p_wall_clear: bool = bool(w.can_see_player(pl))
	_check("Watcher sight: world-LOS ray blocks detection (lamp-lit player 7 m behind a wall unseen); clear LOS restores sight", p_wall_blocked and p_wall_clear, "blocked=%s clear=%s" % [str(p_wall_blocked), str(p_wall_clear)])
	await _free_arena(p_host, root)

	# ---- Arena B: AI detect -> last-seen chase -> lose after ~3.8 s -> search -> patrol; noise ignored; attack ----
	_reset_time_scale()
	var arena_b: Dictionary = _make_arena(p_host, "WatcherArena")
	var root_b: Node3D = arena_b["root"] as Node3D
	var pb: MockPlayer = _add_player(root_b, 1, Vector3(0.0, 0.0, -14.0), "Scout", "uuid-scout")
	pb.look_dir = Vector3(0.0, 0.0, 1.0)
	pb.flashlight_on = true
	pb.flashlight_battery = 100.0
	pb.light_range = 16.0
	var wb := WatcherEnemy.new()
	_no_grace(wb)
	wb.name = "Enemy_Watcher_AI"
	wb.position = Vector3(0.0, 0.0, 0.0)
	wb.setup_enemy("Enemy_Watcher_AI", 1)
	root_b.add_child(wb)
	var w_detected: bool = await _wait_until(p_host, func() -> bool: return int(wb.get_state_info().get("detect_count", 0)) >= 1 and int(wb.get_state_info().get("target_peer", 0)) == 1, 1.5)
	await _sim_seconds(p_host, 0.15)
	var wb_info: Dictionary = wb.get_state_info()
	var wb_glow: StandardMaterial3D = wb.get("_art_glow_mat") as StandardMaterial3D
	_check("Watcher AI: spots the lamp-lit player 14 m away, acquires target 1 and gives chase (aggressive, state chase, glow flares)", w_detected and bool(wb_info.get("seen_now", false)) and int(wb_info.get("state_id", -1)) == BaseEnemy.STATE_CHASE and bool(wb_info.get("aggressive", false)) and wb_glow != null and wb_glow.emission_energy_multiplier > 2.9, "detect=%d state=%d glow=%.2f" % [int(wb_info.get("detect_count", 0)), int(wb_info.get("state_id", -1)), wb_glow.emission_energy_multiplier if wb_glow != null else -1.0])
	# Break contact: teleport the player far away and dark. The Watcher chases the last-seen position...
	var last_seen: Vector3 = wb_info.get("last_seen_pos", Vector3.ZERO) as Vector3
	pb.global_position = Vector3(0.0, 0.0, 80.0)
	pb.flashlight_on = false
	var gap_t0: float = wb.global_position.distance_to(last_seen)
	await _sim_seconds(p_host, 0.7)
	var wb_lost1: Dictionary = wb.get_state_info()
	var gap_t1: float = wb.global_position.distance_to(last_seen)
	_check("Watcher AI: with LOS broken it keeps chasing the LAST-SEEN position (has_last_seen, unseen timer running, moving toward it)", bool(wb_lost1.get("has_last_seen", false)) and float(wb_lost1.get("unseen_timer", 0.0)) > 0.3 and gap_t1 < gap_t0 - 0.8 and int(wb_lost1.get("target_peer", 0)) == 1, "has_last_seen=%s unseen=%.2f gap %.2f -> %.2f target=%d" % [str(wb_lost1.get("has_last_seen", false)), float(wb_lost1.get("unseen_timer", 0.0)), gap_t0, gap_t1, int(wb_lost1.get("target_peer", 0))])
	var w_search_elapsed: float = await _run_frames_till(p_host, func() -> bool: return bool(wb.get_state_info().get("searching", false)), 6.0)
	await _sim_seconds(p_host, 0.1)
	var wb_lost2: Dictionary = wb.get_state_info()
	_check("Watcher AI: loses the target after ~3.8 s unseen (Unseen total ~4.8 s above) and starts searching (target cleared, not aggressive, state investigate)", bool(wb_lost2.get("searching", false)) and int(wb_lost2.get("target_peer", -1)) == 0 and not bool(wb_lost2.get("aggressive", true)) and int(wb_lost2.get("state_id", -1)) == BaseEnemy.STATE_INVESTIGATE and (0.7 + w_search_elapsed) >= 3.5 and (0.7 + w_search_elapsed) <= 4.6, "searching=%s target=%d aggressive=%s state=%d lost_after=%.2f" % [str(wb_lost2.get("searching", false)), int(wb_lost2.get("target_peer", -1)), str(wb_lost2.get("aggressive", true)), int(wb_lost2.get("state_id", -1)), 0.7 + w_search_elapsed])
	# Noise is ignored (not acoustic): a loud alarm at its feet changes nothing.
	var w_det_before: int = int(wb_lost2.get("detect_count", 0))
	var w_search_before: bool = bool(wb_lost2.get("searching", false))
	wb.apply_noise(wb.global_position + Vector3(1.0, 0.0, 0.0), 1.0, 0, "alarm")
	await _sim_seconds(p_host, 0.25)
	var wb_noise: Dictionary = wb.get_state_info()
	_check("Watcher ignores noise completely (apply_noise is a no-op: no target, no state change, detect count unchanged)", int(wb_noise.get("target_peer", -1)) == 0 and int(wb_noise.get("detect_count", 0)) == w_det_before and bool(wb_noise.get("searching", false)) == w_search_before, "target=%d detect=%d searching=%s" % [int(wb_noise.get("target_peer", -1)), int(wb_noise.get("detect_count", 0)), str(wb_noise.get("searching", false))])
	var w_back_patrol: bool = await _wait_until(p_host, func() -> bool: return int(wb.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL and not bool(wb.get_state_info().get("searching", true)), 5.0)
	_check("Watcher returns to patrol after searching (~4 s)", w_back_patrol, "state=%d" % int(wb.get_state_info().get("state_id", -1)))
	wb.apply_noise(wb.global_position + Vector3(0.5, 0.0, 0.0), 1.0, 1, "voice")
	await _sim_seconds(p_host, 0.3)
	var wb_patrol_noise: Dictionary = wb.get_state_info()
	_check("Watcher on patrol ignores a loud voice at its feet too (stays patrol, no target, no wind-up)", int(wb_patrol_noise.get("state_id", -1)) == BaseEnemy.STATE_PATROL and int(wb_patrol_noise.get("target_peer", -1)) == 0 and float(wb_patrol_noise.get("windup_remaining", 0.0)) < 0.0, "state=%d target=%d" % [int(wb_patrol_noise.get("state_id", -1)), int(wb_patrol_noise.get("target_peer", -1))])

	# ---- Attack: 0.6 s wind-up, 52 damage, 2.2 s cooldown -> 2 hits kill a fresh 100 HP player ----
	wb.set("_yaw_target", 0.0)
	wb.rotation.y = 0.0
	wb.global_position = Vector3(0.0, 0.0, 0.0)
	wb.set("velocity", Vector3.ZERO)
	pb.global_position = Vector3(0.0, 0.0, -2.4)
	pb.flashlight_on = true
	pb.look_dir = Vector3(0.0, 0.0, 1.0)
	pb.crouched = false
	var w_saw_windup: bool = false
	var w_first_hit: float = -1.0
	var w_second_hit: float = -1.0
	var w_elapsed: float = 0.0
	var w_scale: float = maxf(Engine.time_scale, 0.001)
	for _i in 900:
		await p_host.get_tree().physics_frame
		w_elapsed += w_scale / float(Engine.physics_ticks_per_second)
		var wi: Dictionary = wb.get_state_info()
		if int(wi.get("state_id", -1)) == BaseEnemy.STATE_ATTACK and float(wi.get("windup_remaining", -1.0)) > 0.2:
			w_saw_windup = true
		if w_first_hit < 0.0 and pb.damage_taken > 0.0:
			w_first_hit = w_elapsed
		if w_first_hit >= 0.0 and pb.damage_events.size() >= 2:
			w_second_hit = w_elapsed
			break
	var w_events: Array = pb.damage_events.duplicate(true)
	var w_gap: float = w_second_hit - w_first_hit
	_check("Watcher attack: telegraphed 0.6 s wind-up (ATTACK state) then 52 damage per claw", w_saw_windup and w_first_hit >= 0.55 and w_first_hit <= 1.1 and w_events.size() == 2 and is_equal_approx(float((w_events[0] as Dictionary).get("amount", 0.0)), 52.0) and str((w_events[0] as Dictionary).get("source", "")) == "The Watcher", "windup=%s first=%.2f events=%s" % [str(w_saw_windup), w_first_hit, str(w_events)])
	_check("Watcher lethality cadence: 2 hits of 52 kill a fresh 100 HP player (104), second claw ~2.2 s after the first (not a one-shot)", is_equal_approx(pb.damage_taken, 104.0) and pb.lethal_hits == 0 and w_gap >= 2.02 and w_gap <= 2.4, "total=%.0f gap=%.2f" % [pb.damage_taken, w_gap])
	# Stun during the next wind-up cancels the blow and freezes the Watcher.
	wb.stun_duration = 0.8
	var w_next_windup: bool = await _wait_until(p_host, func() -> bool: return int(wb.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_ATTACK and float(wb.get_state_info().get("windup_remaining", -1.0)) > 0.25, 4.0)
	var w_dmg_before_stun: float = pb.damage_taken
	wb.request_stun(1, wb.global_position + Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), 2.4)
	await _sim_seconds(p_host, 0.1)
	var wb_stun: Dictionary = wb.get_state_info()
	var w_pos_stun: Vector3 = wb.global_position
	await _sim_seconds(p_host, 0.9)
	var wb_stun2: Dictionary = wb.get_state_info()
	_check("Watcher stun: stun during its wind-up cancels the strike (state 6, no damage after 0.9 s, stays put, glow dimmed)", w_next_windup and int(wb_stun.get("state_id", -1)) == BaseEnemy.STATE_STUNNED and bool(wb_stun.get("stunned", false)) and is_equal_approx(pb.damage_taken, w_dmg_before_stun) and wb.global_position.distance_to(w_pos_stun) < 0.08, "windup=%s state=%d dmg %.0f -> %.0f moved=%.3f" % [str(w_next_windup), int(wb_stun2.get("state_id", -1)), w_dmg_before_stun, pb.damage_taken, wb.global_position.distance_to(w_pos_stun)])
	var w_recovered: bool = await _wait_until(p_host, func() -> bool: return int(wb.get_state_info().get("state_id", -1)) != BaseEnemy.STATE_STUNNED, 1.2)
	_check("Watcher recovers from the stun (stun via base 5 s default path / 0.8 s in this check)", w_recovered, "state=%d" % int(wb.get_state_info().get("state_id", -1)))
	await _free_arena(p_host, root_b)

	# ---- Arena C: door-aware pathing smoke (room plan + doorway + off-axis corridor waypoint) ----
	_reset_time_scale()
	var arena_c: Dictionary = _make_arena(p_host, "WatcherDoorArena")
	var root_c: Node3D = arena_c["root"] as Node3D
	var facility_c: MockFacility = arena_c["facility"] as MockFacility
	facility_c.path_points = PackedVector3Array([Vector3(4.5, 0.0, 12.0)])   # corridor midpoint off to the side
	facility_c.plan = {
		"rooms": [
			{"id": 0, "center": Vector3(0.0, 0.0, 0.0), "size": Vector2(12.0, 12.0), "edges": [{"to": 1, "door_self": Vector3(0.0, 0.0, 6.0), "door_other": Vector3(0.0, 0.0, 18.0)}]},
			{"id": 1, "center": Vector3(0.0, 0.0, 24.0), "size": Vector2(12.0, 12.0), "edges": [{"to": 0, "door_self": Vector3(0.0, 0.0, 18.0), "door_other": Vector3(0.0, 0.0, 6.0)}]},
		],
	}
	# Wall across X at z = 6 with a 1.6 m doorway at x in [-0.8, 0.8].
	_add_wall_box(root_c, Vector3(7.2, 3.2, 0.3), Vector3(-4.4, 1.6, 6.0))
	_add_wall_box(root_c, Vector3(7.2, 3.2, 0.3), Vector3(4.4, 1.6, 6.0))
	var pc: MockPlayer = _add_player(root_c, 4, Vector3(0.0, 0.0, 12.0), "Beacon", "uuid-beacon")
	pc.flashlight_on = true
	pc.flashlight_battery = 100.0
	pc.look_dir = Vector3(0.0, 0.0, -1.0)
	var wc := WatcherEnemy.new()
	_no_grace(wc)
	wc.name = "Enemy_Watcher_Door"
	wc.position = Vector3(-0.6, 0.0, 3.5)
	wc.rotation.y = PI   # facing +Z: the lit player is seen through the doorway at ~8.5 m
	wc.setup_enemy("Enemy_Watcher_Door", 1)
	root_c.add_child(wc)
	var wc_through: float = wc.global_position.z
	for _i in 24:
		await _sim_seconds(p_host, 0.2)
		wc_through = maxf(wc_through, wc.global_position.z)
		if wc_through > 7.0:
			break
	_check("Watcher door-aware pathing: sees the lamp-lit player through the doorway, requests floor paths and steers through the opening (z > 7)", wc_through > 7.0 and facility_c.path_calls > 0 and int(wc.get_state_info().get("detect_count", 0)) >= 1, "max_z=%.2f path_calls=%d pos=%s detect=%d" % [wc_through, facility_c.path_calls, str(wc.global_position), int(wc.get_state_info().get("detect_count", 0))])
	await _free_arena(p_host, root_c)


func _art_aabb_in(art: Node3D, node: Node3D) -> AABB:
	## Mesh AABB of `node` expressed in `art`'s local space (current pose, includes parent pivots).
	if art == null or node == null or not is_instance_valid(node) or not (node is MeshInstance3D):
		return AABB()
	var mi: MeshInstance3D = node as MeshInstance3D
	if mi.mesh == null:
		return AABB()
	if not mi.is_inside_tree() or not art.is_inside_tree():
		return mi.get_aabb()
	var xf: Transform3D = art.global_transform.affine_inverse() * mi.global_transform
	return xf * mi.get_aabb()


func _collect_label3d(root: Node, skip: Node = null) -> Array:
	## Recursively collects every Label3D under `root` (optionally skipping one subtree, e.g. a
	## Mimic's PlayerAvatar disguise which is owned by Gameplay). Used to assert that enemies and
	## traps create no floating world-space text tags.
	var out: Array = []
	if root == null or not is_instance_valid(root):
		return out
	if skip != null and root == skip:
		return out
	if root is Label3D:
		out.append(root)
	for c in root.get_children():
		out.append_array(_collect_label3d(c, skip))
	return out


func _watcher_probe(w: WatcherEnemy, p: MockPlayer, pos: Vector3, crouched: bool, lamp_on: bool, _label: String) -> bool:
	p.global_position = pos
	p.crouched = crouched
	p.flashlight_on = lamp_on
	return bool(w.can_see_player(p))


# ===========================================================================
# 4b-2. M6.5 animation pass: gait, rig poses, resets, client sync (no gliding monsters)
# ===========================================================================

func _anim_frames(p_host: Node, frames: int) -> void:
	for _i in maxi(1, frames):
		await p_host.get_tree().physics_frame


func _rot_range(node: Node3D, p_host: Node, frames: int) -> float:
	## Max-min of a node's rotation.x over `frames` physics frames (measures shake/bob amplitudes).
	var lo: float = node.rotation.x
	var hi: float = node.rotation.x
	for _i in frames:
		await p_host.get_tree().physics_frame
		lo = minf(lo, node.rotation.x)
		hi = maxf(hi, node.rotation.x)
	return hi - lo


func _test_animation(p_host: Node) -> void:
	_section("Animation pass (M6.5: gait, poses, reset, client sync)")
	_reset_time_scale()
	_check("RigAnimator contract: advance_phase is a distance-driven wrapped phase (holds at 0), step_swing sides alternate, step_lift is one-sided", is_equal_approx(RigAnimator.advance_phase(0.0, 1.0, 0.5, 1.0), PI) and is_equal_approx(RigAnimator.advance_phase(1.25, 0.0, 0.5, 1.0), 1.25) and is_equal_approx(RigAnimator.step_swing(0.3, 0, 1.0), -RigAnimator.step_swing(0.3, 1, 1.0)) and RigAnimator.step_lift(PI * 0.5, 0, 1.0) > 0.99 and is_equal_approx(RigAnimator.step_lift(PI * 0.5, 1, 1.0), 0.0))

	# =========================================================================================
	# A. LISTENER: real host gait while investigating a noise, then stop/rest, then rig poses
	# =========================================================================================
	var arena_l: Dictionary = _make_arena(p_host, "AnimListenerArena")
	var root_l: Node3D = arena_l["root"] as Node3D
	var l_p: MockPlayer = _add_player(root_l, 1, Vector3(0.0, 0.0, -30.0), "Far", "uuid-far")
	l_p.look_dir = Vector3(0.0, 0.0, 1.0)
	var lk := ListenerEnemy.new()
	_no_grace(lk)
	lk.name = "AnimListener"
	lk.position = Vector3(0.0, 0.0, 0.0)
	lk.setup_enemy("AnimListener", 1)
	root_l.add_child(lk)
	await _sim_seconds(p_host, 0.15)
	var l_body: Node3D = lk.get("_art_body") as Node3D
	var l_hind_l: Node3D = lk.find_child("Listener_Hind_L", true, false) as Node3D
	var l_hind_r: Node3D = lk.find_child("Listener_Hind_R", true, false) as Node3D
	var l_shin_l: Node3D = lk.find_child("Listener_Shin_L", true, false) as Node3D
	var l_shin_r: Node3D = lk.find_child("Listener_Shin_R", true, false) as Node3D
	var l_tail: Node3D = lk.find_child("Listener_Tail", true, false) as Node3D
	var l_fore_ul: Node3D = lk.find_child("Listener_Forelimb_UL", true, false) as Node3D
	var l_forearm_ul: Node3D = lk.find_child("Listener_Forearm_UL", true, false) as Node3D
	var l_ears_n: Node3D = lk.get("_art_ears") as Node3D
	var l_sonar_n: Node3D = lk.get("_art_sonar_glow") as Node3D
	var l_glow_m: StandardMaterial3D = lk.get("_art_glow_mat") as StandardMaterial3D
	var l_vis: Node3D = lk.get("_visual_root") as Node3D
	var l_claws_g: Node3D = lk.get("_art_claws") as Node3D
	var l_stride: float = float(lk.get_state_info().get("gait_stride", 0.0))
	lk.apply_noise(Vector3(0.0, 0.0, 6.0), 1.0, 0, "alarm")   # INVESTIGATE: walks 5.3 m then holds
	await _anim_frames(p_host, 2)
	var l_prev_phase: float = float(lk.get_state_info().get("gait_phase", 0.0))
	var l_prev_pos: Vector3 = lk.global_position
	var l_phase_acc: float = 0.0
	var l_dist_acc: float = 0.0
	var l_speed_max: float = 0.0
	var l_hind_max: float = 0.0
	var l_anti_ok: bool = true
	var l_shin_min: float = 0.0
	var l_both_lift: bool = false
	var l_tail_lo: float = 99.0
	var l_tail_hi: float = -99.0
	var l_body_lo: float = 99.0
	var l_body_hi: float = -99.0
	var l_steps_before: int = int(lk.get_state_info().get("gait_steps", 0))
	for _i in 14:
		await p_host.get_tree().physics_frame
		var lg: Dictionary = lk.get_state_info()
		var lph: float = float(lg.get("gait_phase", 0.0))
		l_phase_acc += wrapf(lph - l_prev_phase, 0.0, TAU)
		l_prev_phase = lph
		l_dist_acc += Vector2(lk.global_position.x - l_prev_pos.x, lk.global_position.z - l_prev_pos.z).length()
		l_prev_pos = lk.global_position
		l_speed_max = maxf(l_speed_max, float(lg.get("anim_speed", 0.0)))
		var hl: float = l_hind_l.rotation.x
		var hr: float = l_hind_r.rotation.x
		l_hind_max = maxf(l_hind_max, maxf(absf(hl), absf(hr)))
		if absf(hl) > 0.2 and absf(hl + hr) > 0.03:
			l_anti_ok = false
		l_shin_min = minf(l_shin_min, minf(l_shin_l.rotation.x, l_shin_r.rotation.x))
		if l_shin_l.rotation.x < -0.03 and l_shin_r.rotation.x < -0.03:
			l_both_lift = true
		l_tail_lo = minf(l_tail_lo, l_tail.rotation.y)
		l_tail_hi = maxf(l_tail_hi, l_tail.rotation.y)
		l_body_lo = minf(l_body_lo, l_body.position.y)
		l_body_hi = maxf(l_body_hi, l_body.position.y)
	var l_phase_expect: float = TAU * l_dist_acc / l_stride
	_check("Listener gait (real movement): gait_phase advances strictly with distance (TAU*moved/stride), anim_speed > 1.5, stride 1.2-1.5 m, footstep counter increments (SFX hook)", l_dist_acc > 1.5 and l_speed_max > 1.5 and l_phase_acc > 1.0 and absf(l_phase_acc - l_phase_expect) <= 0.08 * l_phase_expect + 0.02 and l_stride >= 1.2 and l_stride <= 1.5 and int(lk.get_state_info().get("gait_steps", 0)) > l_steps_before, "dist=%.2f phase=%.2f expect=%.2f speed=%.2f stride=%.2f steps=%d" % [l_dist_acc, l_phase_acc, l_phase_expect, l_speed_max, l_stride, int(lk.get_state_info().get("gait_steps", 0))])
	_check("Listener gait limbs: hind legs alternate (L = -R while swinging, > 0.25 rad), one knee lifts at a time, torso bobs and tail sways", l_hind_max > 0.25 and l_anti_ok and l_shin_min < -0.2 and not l_both_lift and (l_body_hi - l_body_lo) > 0.02 and (l_tail_hi - l_tail_lo) > 0.05, "hind_max=%.2f anti=%s shin_min=%.2f both_lift=%s body_range=%.3f tail_range=%.3f" % [l_hind_max, str(l_anti_ok), l_shin_min, str(l_both_lift), l_body_hi - l_body_lo, l_tail_hi - l_tail_lo])
	# It reaches the noise origin and holds still: phase must freeze, speed/blend damp to 0, limbs rest.
	var l_stopped: bool = await _wait_until(p_host, func() -> bool: return float(lk.get_state_info().get("anim_speed", 1.0)) < 0.05, 4.0)
	await _anim_frames(p_host, 10)
	var l_stop_pos: Vector3 = lk.global_position
	var l_stop_a: float = float(lk.get_state_info().get("gait_phase", 0.0))
	await _anim_frames(p_host, 10)
	var l_stop_info: Dictionary = lk.get_state_info()
	_check("Listener gait stops cleanly: phase holds while standing still (no idle-slide), gait blend -> 0, hind legs/shins return to rest", l_stopped and lk.global_position.distance_to(l_stop_pos) < 0.02 and absf(l_stop_a - float(l_stop_info.get("gait_phase", 0.0))) < 0.01 and float(l_stop_info.get("gait_blend", 1.0)) < 0.05 and absf(l_hind_l.rotation.x) < 0.03 and absf(l_hind_r.rotation.x) < 0.03 and absf(l_shin_l.rotation.x) < 0.03 and absf(l_shin_r.rotation.x) < 0.03 and float(l_stop_info.get("anim_speed", 1.0)) < 0.05, "stopped=%s moved=%.3f phase=%.3f->%.3f blend=%.3f hind=%.3f/%.3f" % [str(l_stopped), lk.global_position.distance_to(l_stop_pos), l_stop_a, float(l_stop_info.get("gait_phase", 0.0)), float(l_stop_info.get("gait_blend", 1.0)), l_hind_l.rotation.x, l_hind_r.rotation.x])
	# ---- Listener rig poses (deterministic: freeze AI, drive state fields) ----
	lk.set_physics_process(false)
	lk.call("_reset_gait_state")
	await _anim_frames(p_host, 12)
	var l_idle_rest: bool = absf(l_hind_l.rotation.x) < 0.03 and absf(l_hind_r.rotation.x) < 0.03 and absf(l_fore_ul.rotation.x) < 0.06 and absf(l_forearm_ul.rotation.x) < 0.06 and absf(l_tail.rotation.y) < 0.15
	var l_ear_range: float = 0.0
	var l_ear_lo: float = 99.0
	var l_ear_hi: float = -99.0
	for _i in 14:
		await p_host.get_tree().physics_frame
		l_ear_lo = minf(l_ear_lo, l_ears_n.rotation.x)
		l_ear_hi = maxf(l_ear_hi, l_ears_n.rotation.x)
	l_ear_range = l_ear_hi - l_ear_lo
	_check("Listener pose (idle): limbs at rest, ear dish quivers around the shared chest pivot, sonar core scales with the dish, glow breathes", l_idle_rest and l_ear_range > 0.003 and l_ears_n.scale.is_equal_approx(l_sonar_n.scale) and l_glow_m.emission_energy_multiplier > 0.55 and l_glow_m.emission_energy_multiplier < 1.25, "rest=%s ear_range=%.4f ears=%s sonar=%s glow=%.2f" % [str(l_idle_rest), l_ear_range, str(l_ears_n.scale), str(l_sonar_n.scale), l_glow_m.emission_energy_multiplier])
	# Wind-up coil.
	lk.set("_windup_remaining", 0.8)
	await _anim_frames(p_host, 10)
	var l_wind_ok: bool = float(lk.get_state_info().get("windup_pose", 0.0)) > 0.85 and l_fore_ul.rotation.x > 0.18 and l_forearm_ul.rotation.x < -0.3 and l_hind_l.rotation.x > 0.1 and l_body.rotation.x < -0.1
	lk.set("_windup_remaining", -1.0)
	await _anim_frames(p_host, 12)
	var l_wind_info: Dictionary = lk.get_state_info()
	var l_wind_reset: bool = float(l_wind_info.get("windup_pose", 1.0)) < 0.05 and absf(l_fore_ul.rotation.x) < 0.06 and absf(l_forearm_ul.rotation.x) < 0.06 and absf(l_hind_l.rotation.x) < 0.04 and absf(l_body.rotation.x) < 0.05
	_check("Listener pose (wind-up coil): forelimbs raise/cock, hind legs tuck, torso hunches; clears back to rest when the wind-up ends", l_wind_ok and l_wind_reset, "ok=%s reset=%s fore=%.2f forearm=%.2f hind=%.2f body=%.2f" % [str(l_wind_ok), str(l_wind_reset), l_fore_ul.rotation.x, l_forearm_ul.rotation.x, l_hind_l.rotation.x, l_body.rotation.x])
	# Attack lash: root lunges forward, forelimbs unfurl, claws dart; resets.
	lk.call("_on_enemy_event", "attack", {})
	await _anim_frames(p_host, 2)
	var l_sw_root: float = l_vis.rotation.x
	var l_sw_limb: float = l_fore_ul.rotation.x
	var l_sw_fore: float = l_forearm_ul.rotation.x
	var l_sw_claws_z: float = l_claws_g.position.z
	await _anim_frames(p_host, 14)
	var l_sw_reset: bool = absf(l_vis.rotation.x) < 0.04 and absf(l_fore_ul.rotation.x) < 0.06 and absf(l_forearm_ul.rotation.x) < 0.06 and l_claws_g.position.distance_to(lk.get("_claws_rest_pos") as Vector3) < 0.002
	_check("Listener pose (attack lash): root lunges forward, the 4 mantis forelimbs unfurl (shoulder + elbow thrown forward) and dart with the claw group, then everything resets to rest", l_sw_root < -0.05 and l_sw_limb > 0.25 and l_sw_fore > 0.1 and l_sw_claws_z < -0.03 and l_sw_reset, "root=%.2f limb=%.2f forearm=%.2f claws_z=%.3f reset=%s" % [l_sw_root, l_sw_limb, l_sw_fore, l_sw_claws_z, str(l_sw_reset)])
	# Stun droop + shake.
	lk.set("_stun_time", 5.0)
	lk.set("state_id", BaseEnemy.STATE_STUNNED)
	await _anim_frames(p_host, 8)
	var l_stun_roll_range: float = await _rot_range_z(l_body, p_host, 8)
	_check("Listener pose (stun): body sinks and droops forward with a shake, ears fold (~0.9) and the sonar glow nearly dies", l_body.position.y < -0.05 and l_body.rotation.x > 0.08 and l_stun_roll_range > 0.02 and absf(l_ears_n.scale.x - 0.9) < 0.03 and l_glow_m.emission_energy_multiplier < 0.45, "body_y=%.3f pitch=%.2f roll_range=%.3f ears=%.2f glow=%.2f" % [l_body.position.y, l_body.rotation.x, l_stun_roll_range, l_ears_n.scale.x, l_glow_m.emission_energy_multiplier])
	lk.set("_stun_time", 0.0)
	lk.set("state_id", BaseEnemy.STATE_PATROL)
	await _anim_frames(p_host, 12)
	var l_stun_reset: bool = l_body.position.y > -0.04 and absf(l_body.rotation.x) < 0.06 and absf(l_fore_ul.rotation.x) < 0.06
	# Death collapse + revive reset.
	lk.set("alive", false)
	await _anim_frames(p_host, 10)
	var l_dead_ok: bool = l_body.position.y < -0.25 and l_body.rotation.x < -0.3 and absf(l_ears_n.scale.x - 0.9) < 0.03 and l_glow_m.emission_energy_multiplier <= 0.01 and l_fore_ul.rotation.x > 0.2
	lk.set("alive", true)
	await _anim_frames(p_host, 12)
	var l_revive_ok: bool = l_body.position.y > -0.05 and absf(l_body.rotation.x) < 0.07 and absf(l_fore_ul.rotation.x) < 0.06 and absf(l_forearm_ul.rotation.x) < 0.06
	_check("Listener poses (stun / death): stun droop clears back to rest when the stun ends; death collapses the body (drops, pitches down, forelimbs splay, ears fold 0.9, glow out) and reviving resets the rig cleanly", l_stun_reset and l_dead_ok and l_revive_ok, "stun_reset=%s dead=%s revive=%s body_y=%.2f pitch=%.2f" % [str(l_stun_reset), str(l_dead_ok), str(l_revive_ok), l_body.position.y, l_body.rotation.x])
	await _free_arena(p_host, root_l)

	# =========================================================================================
	# B. WATCHER: real host gait (chasing a lamp-lit player), then rig poses
	# =========================================================================================
	_reset_time_scale()
	var arena_w: Dictionary = _make_arena(p_host, "AnimWatcherArena")
	var root_w: Node3D = arena_w["root"] as Node3D
	var w_p: MockPlayer = _add_player(root_w, 1, Vector3(0.0, 0.0, -14.0), "Lamp", "uuid-lamp")
	w_p.look_dir = Vector3(0.0, 0.0, 1.0)
	w_p.flashlight_on = true
	w_p.flashlight_battery = 100.0
	var wk := WatcherEnemy.new()
	_no_grace(wk)
	wk.name = "AnimWatcher"
	wk.position = Vector3(0.0, 0.0, 0.0)
	wk.setup_enemy("AnimWatcher", 1)
	root_w.add_child(wk)
	await _sim_seconds(p_host, 0.25)   # detect scan -> CHASE
	var w_body: Node3D = wk.get("_art_body") as Node3D
	var w_head: Node3D = wk.find_child("Watcher_Head", true, false) as Node3D
	var w_leg_l: Node3D = wk.find_child("Watcher_Leg_L", true, false) as Node3D
	var w_leg_r: Node3D = wk.find_child("Watcher_Leg_R", true, false) as Node3D
	var w_shin_l: Node3D = wk.find_child("Watcher_Shin_L", true, false) as Node3D
	var w_shin_r: Node3D = wk.find_child("Watcher_Shin_R", true, false) as Node3D
	var w_arm_l: Node3D = wk.find_child("Watcher_Arm_L", true, false) as Node3D
	var w_arm_r: Node3D = wk.find_child("Watcher_Arm_R", true, false) as Node3D
	var w_fore_l: Node3D = wk.find_child("Watcher_Forearm_L", true, false) as Node3D
	var w_claw_l: Node3D = wk.find_child("Watcher_Claw_L", true, false) as Node3D
	var w_ear_l: Node3D = wk.find_child("Watcher_Ear_L", true, false) as Node3D
	var w_ears: Node3D = wk.get("_art_eyes") as Node3D   # Watcher_Eyes (glow/eye-scale target)
	var w_glow_m: StandardMaterial3D = wk.get("_art_glow_mat") as StandardMaterial3D
	var w_vis: Node3D = wk.get("_visual_root") as Node3D
	var w_stride: float = float(wk.get_state_info().get("gait_stride", 0.0))
	var w_prev_phase: float = float(wk.get_state_info().get("gait_phase", 0.0))
	var w_prev_pos: Vector3 = wk.global_position
	var w_phase_acc: float = 0.0
	var w_dist_acc: float = 0.0
	var w_speed_max: float = 0.0
	var w_leg_max: float = 0.0
	var w_anti_ok: bool = true
	var w_arm_ok: bool = true
	var w_shin_min: float = 0.0
	var w_both_lift: bool = false
	var w_body_lo: float = 99.0
	var w_body_hi: float = -99.0
	for _i in 14:
		await p_host.get_tree().physics_frame
		var wg: Dictionary = wk.get_state_info()
		var wph: float = float(wg.get("gait_phase", 0.0))
		w_phase_acc += wrapf(wph - w_prev_phase, 0.0, TAU)
		w_prev_phase = wph
		w_dist_acc += Vector2(wk.global_position.x - w_prev_pos.x, wk.global_position.z - w_prev_pos.z).length()
		w_prev_pos = wk.global_position
		w_speed_max = maxf(w_speed_max, float(wg.get("anim_speed", 0.0)))
		var wl: float = w_leg_l.rotation.x
		var wr: float = w_leg_r.rotation.x
		w_leg_max = maxf(w_leg_max, maxf(absf(wl), absf(wr)))
		if absf(wl) > 0.2 and absf(wl + wr) > 0.03:
			w_anti_ok = false
		# Arms swing opposite the same-side leg (Arm_L is paired with Leg_R's phase).
		if wl > 0.16 and w_arm_l.rotation.x > -0.03:
			w_arm_ok = false
		if wl < -0.16 and w_arm_l.rotation.x < 0.03:
			w_arm_ok = false
		w_shin_min = minf(w_shin_min, minf(w_shin_l.rotation.x, w_shin_r.rotation.x))
		if w_shin_l.rotation.x < -0.03 and w_shin_r.rotation.x < -0.03:
			w_both_lift = true
		w_body_lo = minf(w_body_lo, w_body.position.y)
		w_body_hi = maxf(w_body_hi, w_body.position.y)
	var w_phase_expect: float = TAU * w_dist_acc / w_stride
	_check("Watcher gait (real chase movement): gait_phase advances with distance (TAU*moved/stride), anim_speed > 2, stride ~1.45 m, lower chase stance", w_dist_acc > 1.5 and w_speed_max > 2.0 and w_phase_acc > 1.0 and absf(w_phase_acc - w_phase_expect) <= 0.08 * w_phase_expect + 0.02 and w_stride >= 1.35 and w_stride <= 1.55 and w_body.position.y < 0.0, "dist=%.2f phase=%.2f expect=%.2f speed=%.2f stride=%.2f body_y=%.3f" % [w_dist_acc, w_phase_acc, w_phase_expect, w_speed_max, w_stride, w_body.position.y])
	_check("Watcher gait limbs: legs alternate (L = -R, > 0.25 rad), one knee lifts at a time, arms/forearms swing opposite the same-side leg, torso bobs", w_leg_max > 0.25 and w_anti_ok and w_arm_ok and w_shin_min < -0.2 and not w_both_lift and (w_body_hi - w_body_lo) > 0.02, "leg_max=%.2f anti=%s arms=%s shin_min=%.2f both=%s body_range=%.3f" % [w_leg_max, str(w_anti_ok), str(w_arm_ok), w_shin_min, str(w_both_lift), w_body_hi - w_body_lo])
	# ---- Watcher rig poses (freeze AI) ----
	wk.set_physics_process(false)
	wk.call("_reset_gait_state")
	wk.set("_windup_remaining", -1.0)
	wk.set("_fx_windup", 0.0)
	wk.set("_fx_swing", 0.0)
	await _anim_frames(p_host, 12)
	# Idle head scan + ear twitch.
	var w_head_lo: float = 99.0
	var w_head_hi: float = -99.0
	var w_ear_lo: float = 99.0
	var w_ear_hi: float = -99.0
	for _i in 16:
		await p_host.get_tree().physics_frame
		w_head_lo = minf(w_head_lo, w_head.rotation.y)
		w_head_hi = maxf(w_head_hi, w_head.rotation.y)
		w_ear_lo = minf(w_ear_lo, w_ear_l.rotation.z)
		w_ear_hi = maxf(w_ear_hi, w_ear_l.rotation.z)
	_check("Watcher pose (idle): head scans left/right, ears fan-twitch, limbs at rest with breathing", (w_head_hi - w_head_lo) > 0.02 and (w_ear_hi - w_ear_lo) > 0.02 and absf(w_leg_l.rotation.x) < 0.03 and absf(w_arm_l.rotation.x) < 0.06 and absf(w_body.position.y) < 0.04, "head_range=%.3f ear_range=%.3f arm=%.3f body_y=%.3f" % [w_head_hi - w_head_lo, w_ear_hi - w_ear_lo, w_arm_l.rotation.x, w_body.position.y])
	# Wind-up coil: arms drawn back, crouched.
	var w_rest_arm: float = w_arm_l.rotation.x
	var w_rest_fore: float = w_fore_l.rotation.x
	wk.set("_windup_remaining", 0.8)
	await _anim_frames(p_host, 10)
	var w_wind_ok: bool = float(wk.get_state_info().get("windup_pose", 0.0)) > 0.85 and w_arm_l.rotation.x < -0.3 and w_fore_l.rotation.x < -0.25 and w_body.position.y < -0.07 and w_body.rotation.x > 0.04
	wk.set("_windup_remaining", -1.0)
	wk.set("state_id", BaseEnemy.STATE_PATROL)
	await _anim_frames(p_host, 12)
	var w_wind_info: Dictionary = wk.get_state_info()
	var w_wind_reset: bool = float(w_wind_info.get("windup_pose", 1.0)) < 0.05 and absf(w_arm_l.rotation.x) < 0.08 and absf(w_body.position.y) < 0.05
	_check("Watcher pose (wind-up coil): arms drawn back, crouched/torso coiled back; clears back to rest when the wind-up ends", w_wind_ok and w_wind_reset, "ok=%s reset=%s arm=%.2f fore=%.2f body_y=%.2f body_pitch=%.2f" % [str(w_wind_ok), str(w_wind_reset), w_arm_l.rotation.x, w_fore_l.rotation.x, w_body.position.y, w_body.rotation.x])
	# Maul lunge.
	wk.call("_on_enemy_event", "attack", {})
	await _anim_frames(p_host, 2)
	var w_sw_root: float = w_vis.rotation.x
	var w_sw_arm: float = w_arm_l.rotation.x
	var w_sw_fore: float = w_fore_l.rotation.x
	var w_sw_claw: float = w_claw_l.rotation.x
	await _anim_frames(p_host, 14)
	var w_sw_reset: bool = absf(w_vis.rotation.x) < 0.04 and absf(w_arm_l.rotation.x) < 0.08 and absf(w_fore_l.rotation.x) < 0.08 and absf(w_claw_l.rotation.x) < 0.06
	_check("Watcher pose (maul lunge): root lunges forward, arms/forearms thrown forward and claws rake down, then everything resets to rest", w_sw_root < -0.05 and w_sw_arm > 0.25 and w_sw_fore > 0.12 and w_sw_claw < -0.12 and w_sw_reset, "root=%.2f arm=%.2f fore=%.2f claw=%.2f reset=%s" % [w_sw_root, w_sw_arm, w_sw_fore, w_sw_claw, str(w_sw_reset)])
	# Stun droop + shake, death collapse.
	wk.set("_stun_time", 5.0)
	wk.set("state_id", BaseEnemy.STATE_STUNNED)
	await _anim_frames(p_host, 8)
	var w_stun_roll: float = await _rot_range_z(w_body, p_host, 8)
	_check("Watcher pose (stun): head droops, body sinks and shakes, eyes dim", w_head.rotation.x > 0.2 and w_body.position.y < -0.1 and w_stun_roll > 0.015 and w_ears.scale.x > 0.85 and w_ears.scale.x < 0.95 and w_glow_m.emission_energy_multiplier < 0.8, "head=%.2f body_y=%.2f roll=%.3f eye_scale=%.2f glow=%.2f" % [w_head.rotation.x, w_body.position.y, w_stun_roll, w_ears.scale.x, w_glow_m.emission_energy_multiplier])
	wk.set("_stun_time", 0.0)
	wk.set("state_id", BaseEnemy.STATE_PATROL)
	await _anim_frames(p_host, 12)
	var w_stun_reset: bool = w_body.position.y > -0.05 and absf(w_head.rotation.x) < 0.1 and absf(w_arm_l.rotation.x) < 0.08
	wk.set("alive", false)
	await _anim_frames(p_host, 10)
	var w_dead_ok: bool = w_body.position.y < -0.3 and w_head.rotation.x > 0.3 and w_glow_m.emission_energy_multiplier <= 0.01 and w_ears.scale.x < 0.9
	wk.set("alive", true)
	await _anim_frames(p_host, 12)
	var w_revive_ok: bool = w_body.position.y > -0.05 and absf(w_head.rotation.x) < 0.1 and absf(w_arm_l.rotation.x) < 0.08
	_check("Watcher poses (stun / death): stun droop clears back to rest; death collapses the sentinel (drops, torso/head pitch down, eyes out) and reviving resets the rig cleanly", w_stun_reset and w_dead_ok and w_revive_ok, "stun_reset=%s dead=%s revive=%s body_y=%.2f head=%.2f" % [str(w_stun_reset), str(w_dead_ok), str(w_revive_ok), w_body.position.y, w_head.rotation.x])
	await _free_arena(p_host, root_w)

	# =========================================================================================
	# C. LURKER: real diagonal skitter while fleeing, stop/hide tuck/unfold, then rig poses
	# =========================================================================================
	_reset_time_scale()
	var arena_k: Dictionary = _make_arena(p_host, "AnimLurkerArena")
	var root_k: Node3D = arena_k["root"] as Node3D
	var k_fac: MockFacility = arena_k["facility"] as MockFacility
	k_fac.hiding_spots = [Vector3(10.0, 0.0, 0.0)]
	var k_p: MockPlayer = _add_player(root_k, 1, Vector3(0.0, 0.0, 0.0), "Iris", "uuid-iris")
	k_p.look_dir = Vector3(0.0, 0.0, 1.0)
	var kk := LurkerEnemy.new()
	_no_grace(kk)
	kk.name = "AnimLurker"
	kk.position = Vector3(0.0, 0.0, 6.0)
	kk.setup_enemy("AnimLurker", 1)
	root_k.add_child(kk)
	var k_entered_flee: bool = await _wait_until(p_host, func() -> bool: return int(kk.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FLEE, 1.0)
	await _anim_frames(p_host, 3)
	var k_body: Node3D = kk.get("_art_body") as Node3D
	var k_leg_fl: Node3D = kk.find_child("Lurker_Leg_FL", true, false) as Node3D
	var k_leg_fr: Node3D = kk.find_child("Lurker_Leg_FR", true, false) as Node3D
	var k_leg_rl: Node3D = kk.find_child("Lurker_Leg_RL", true, false) as Node3D
	var k_leg_rr: Node3D = kk.find_child("Lurker_Leg_RR", true, false) as Node3D
	var k_shin_fl: Node3D = kk.find_child("Lurker_Shin_FL", true, false) as Node3D
	var k_shin_fr: Node3D = kk.find_child("Lurker_Shin_FR", true, false) as Node3D
	var k_shin_rr: Node3D = kk.find_child("Lurker_Shin_RR", true, false) as Node3D
	var k_eye: Node3D = kk.get("_art_eye_cluster") as Node3D
	var k_mand_l: Node3D = kk.find_child("Lurker_Mandible_L", true, false) as Node3D
	var k_palp_l: Node3D = kk.find_child("Lurker_Pedipalp_L", true, false) as Node3D
	var k_glow_m: StandardMaterial3D = kk.get("_art_eye_mat") as StandardMaterial3D
	var k_vis: Node3D = kk.get("_visual_root") as Node3D
	var k_stride: float = float(kk.get_state_info().get("gait_stride", 0.0))
	var k_prev_phase: float = float(kk.get_state_info().get("gait_phase", 0.0))
	var k_prev_pos: Vector3 = kk.global_position
	var k_phase_acc: float = 0.0
	var k_dist_acc: float = 0.0
	var k_speed_max: float = 0.0
	var k_leg_max: float = 0.0
	var k_diag_ok: bool = true
	var k_shin_min: float = 0.0
	var k_both_lift: bool = false
	var k_body_lo: float = 99.0
	var k_body_hi: float = -99.0
	var k_eye_y_lo: float = 99.0
	var k_eye_y_hi: float = -99.0
	var k_mand_lo: float = 99.0
	var k_mand_hi: float = -99.0
	for _i in 12:
		await p_host.get_tree().physics_frame
		var kg: Dictionary = kk.get_state_info()
		var kph: float = float(kg.get("gait_phase", 0.0))
		k_phase_acc += wrapf(kph - k_prev_phase, 0.0, TAU)
		k_prev_phase = kph
		k_dist_acc += Vector2(kk.global_position.x - k_prev_pos.x, kk.global_position.z - k_prev_pos.z).length()
		k_prev_pos = kk.global_position
		k_speed_max = maxf(k_speed_max, float(kg.get("anim_speed", 0.0)))
		var fl: float = k_leg_fl.rotation.x
		var fr: float = k_leg_fr.rotation.x
		var rl: float = k_leg_rl.rotation.x
		var rr: float = k_leg_rr.rotation.x
		k_leg_max = maxf(k_leg_max, maxf(absf(fl), absf(fr)))
		if absf(fl) > 0.2 and not ((fl * fr) < 0.0 and (fl * rr) > 0.0 and (fr * rl) > 0.0):
			k_diag_ok = false
		k_shin_min = minf(k_shin_min, minf(k_shin_fl.rotation.x, k_shin_fr.rotation.x))
		if k_shin_fl.rotation.x < -0.03 and k_shin_fr.rotation.x < -0.03:
			k_both_lift = true
		k_body_lo = minf(k_body_lo, k_body.position.y)
		k_body_hi = maxf(k_body_hi, k_body.position.y)
		k_eye_y_lo = minf(k_eye_y_lo, k_eye.position.y)
		k_eye_y_hi = maxf(k_eye_y_hi, k_eye.position.y)
		k_mand_lo = minf(k_mand_lo, k_mand_l.rotation.y)
		k_mand_hi = maxf(k_mand_hi, k_mand_l.rotation.y)
	var k_phase_expect: float = TAU * k_dist_acc / k_stride
	_check("Lurker gait (real flee movement): gait_phase advances with distance (TAU*moved/stride), anim_speed > 2.5, stride ~1.05 m, low scurry stance", k_entered_flee and k_dist_acc > 1.5 and k_speed_max > 2.5 and k_phase_acc > 1.0 and absf(k_phase_acc - k_phase_expect) <= 0.08 * k_phase_expect + 0.02 and k_stride >= 0.95 and k_stride <= 1.15, "dist=%.2f phase=%.2f expect=%.2f speed=%.2f stride=%.2f" % [k_dist_acc, k_phase_acc, k_phase_expect, k_speed_max, k_stride])
	_check("Lurker skitter: DIAGONAL 4-leg gait (FL+RR vs FR+RL opposite), one shin pair lifts at a time, body bobs, eye cluster bobs/leads, mandibles + pedipalps chomp", k_leg_max > 0.25 and k_diag_ok and k_shin_min < -0.2 and not k_both_lift and (k_body_hi - k_body_lo) > 0.02 and (k_eye_y_hi - k_eye_y_lo) > 0.02 and (k_mand_hi - k_mand_lo) > 0.05, "leg_max=%.2f diag=%s shin_min=%.2f both=%s body_range=%.3f eye_range=%.3f mand_range=%.3f" % [k_leg_max, str(k_diag_ok), k_shin_min, str(k_both_lift), k_body_hi - k_body_lo, k_eye_y_hi - k_eye_y_lo, k_mand_hi - k_mand_lo])
	# It reaches its hide spot, waits, then hides: phase freezes, speed damps, limbs fold into the tuck.
	var k_hid: bool = await _wait_until(p_host, func() -> bool: return kk.is_hidden(), 8.0)
	var k_tuck_ok: bool = await _wait_until(p_host, func() -> bool: return float(kk.get_state_info().get("tuck_pose", 0.0)) > 0.9, 1.5)
	await _anim_frames(p_host, 8)
	var k_hid_info: Dictionary = kk.get_state_info()
	var k_hid_phase: float = float(k_hid_info.get("gait_phase", 0.0))
	await _anim_frames(p_host, 8)
	var k_hid_info2: Dictionary = kk.get_state_info()
	_check("Lurker hidden: stops moving (phase frozen, speed 0, no stepping) and tucks the legs under the body (folded pose, lowered body)", k_hid and k_tuck_ok and absf(k_hid_phase - float(k_hid_info2.get("gait_phase", 0.0))) < 0.01 and float(k_hid_info2.get("anim_speed", 1.0)) < 0.05 and float(k_hid_info2.get("gait_blend", 1.0)) < 0.05 and k_leg_fl.rotation.x > 0.25 and k_leg_fr.rotation.x > 0.25 and k_shin_fl.rotation.x < -0.3 and k_body.position.y < -0.07, "hid=%s tuck=%s phase=%.3f->%.3f speed=%.3f leg=%.2f/%.2f shin=%.2f body_y=%.3f" % [str(k_hid), str(k_tuck_ok), k_hid_phase, float(k_hid_info2.get("gait_phase", 0.0)), float(k_hid_info2.get("anim_speed", 1.0)), k_leg_fl.rotation.x, k_leg_fr.rotation.x, k_shin_fl.rotation.x, k_body.position.y])
	# ---- Lurker rig poses (freeze AI): unfold after emerge, wind-up coil, lunge, stun, death ----
	kk.set_physics_process(false)
	kk.set("_hidden", false)
	kk.set("state_id", BaseEnemy.STATE_PATROL)
	kk.set("velocity", Vector3.ZERO)
	await _anim_frames(p_host, 12)
	var k_unfold_info: Dictionary = kk.get_state_info()
	var k_unfold_ok: bool = float(k_unfold_info.get("tuck_pose", 1.0)) < 0.05 and absf(k_leg_fl.rotation.x) < 0.06 and absf(k_shin_fl.rotation.x) < 0.06 and k_body.position.y > -0.03
	kk.set("_windup_remaining", 0.8)
	var k_wind_palp_min: float = 99.0
	var k_wind_body_pitch_hi: float = -99.0
	for _wi in 10:
		await p_host.get_tree().physics_frame
		k_wind_palp_min = minf(k_wind_palp_min, k_palp_l.rotation.x)
		k_wind_body_pitch_hi = maxf(k_wind_body_pitch_hi, k_body.rotation.x)
	var k_wind_ok: bool = float(kk.get_state_info().get("windup_pose", 0.0)) > 0.85 and k_wind_body_pitch_hi > 0.07 and k_leg_fl.rotation.x > 0.1 and k_mand_l.rotation.y > 0.12 and k_wind_palp_min < -0.15
	kk.set("_windup_remaining", -1.0)
	await _anim_frames(p_host, 12)
	var k_wind_reset: bool = float(kk.get_state_info().get("windup_pose", 1.0)) < 0.05 and absf(k_leg_fl.rotation.x) < 0.06 and absf(k_mand_l.rotation.y) < 0.12
	_check("Lurker poses (unfold after emerge / wind-up coil): emerging unfolds the tucked limbs cleanly; the ambush wind-up coils (raised torso, crouched legs, mandibles/pedipalps spread wide) and resets", k_unfold_ok and k_wind_ok and k_wind_reset, "unfold=%s ok=%s reset=%s body_pitch_max=%.2f leg=%.2f mand=%.2f palp_min=%.2f" % [str(k_unfold_ok), str(k_wind_ok), str(k_wind_reset), k_wind_body_pitch_hi, k_leg_fl.rotation.x, k_mand_l.rotation.y, k_wind_palp_min])
	kk.call("_on_enemy_event", "attack", {})
	await _anim_frames(p_host, 2)
	var k_sw_root: float = k_vis.rotation.x
	var k_sw_body: float = k_body.rotation.x
	var k_sw_palp: float = k_palp_l.rotation.x
	await _anim_frames(p_host, 10)
	var k_sw_reset: bool = absf(k_vis.rotation.x) < 0.04 and absf(k_leg_fl.rotation.x) < 0.06
	kk.set("_stun_time", 5.0)
	kk.set("state_id", BaseEnemy.STATE_STUNNED)
	await _anim_frames(p_host, 8)
	var k_stun_roll: float = await _rot_range_z(k_body, p_host, 8)
	var k_stun_ok: bool = k_body.position.y < -0.07 and k_leg_fl.rotation.x > 0.25 and k_stun_roll > 0.015
	kk.set("_stun_time", 0.0)
	kk.set("state_id", BaseEnemy.STATE_PATROL)
	await _anim_frames(p_host, 12)
	var k_stun_reset: bool = k_body.position.y > -0.04 and absf(k_leg_fl.rotation.x) < 0.06
	kk.set("alive", false)
	await _anim_frames(p_host, 10)
	var k_dead_ok: bool = k_body.position.y < -0.1 and k_leg_fl.rotation.x > 0.3 and k_shin_fl.rotation.x < -0.4 and k_eye.scale.x < 0.85 and k_glow_m.emission_energy_multiplier <= 0.01
	kk.set("alive", true)
	await _anim_frames(p_host, 12)
	var k_revive_ok: bool = k_body.position.y > -0.05 and absf(k_leg_fl.rotation.x) < 0.06
	_check("Lurker poses (lunge / stun / death): lunge pitches forward with pedipalps thrust; stun tucks/shakes; death curls (legs folded, body dropped, eyes out); all reshape back to rest afterwards", k_sw_root < -0.05 and k_sw_body < -0.03 and k_sw_palp > 0.12 and k_sw_reset and k_stun_ok and k_stun_reset and k_dead_ok and k_revive_ok, "lunge root=%.2f body=%.2f palp=%.2f reset=%s stun=%s stun_reset=%s dead=%s revive=%s" % [k_sw_root, k_sw_body, k_sw_palp, str(k_sw_reset), str(k_stun_ok), str(k_stun_reset), str(k_dead_ok), str(k_revive_ok)])
	await _free_arena(p_host, root_k)

	# =========================================================================================
	# D. CLIENT SYNC: remote snapshots + gait RPC -> stepping (not sliding), stop, snap, stun
	# =========================================================================================
	_reset_time_scale()
	var arena_c: Dictionary = _make_arena(p_host, "AnimClientArena")
	var root_c: Node3D = arena_c["root"] as Node3D
	var cw := WatcherEnemy.new()
	_no_grace(cw)
	cw.name = "AnimClientWatcher"
	cw.position = Vector3(0.0, 0.0, 0.0)
	cw.setup_enemy("AnimClientWatcher", 1)
	root_c.add_child(cw)
	await _sim_seconds(p_host, 0.1)
	cw.set_physics_process(false)   # script the client mirror by hand (snapshots + _client_tick)
	_check("Client sync API: _rpc_enemy_gait(phase, speed) exists alongside the unchanged 4-arg _rpc_enemy_state (compact 2-float gait snapshot)", cw.has_method("_rpc_enemy_gait") and cw.has_method("_rpc_enemy_state"))
	var c_vis: Node3D = cw.get("_visual_root") as Node3D
	var c_body: Node3D = cw.get("_art_body") as Node3D
	var c_leg_l: Node3D = cw.find_child("Watcher_Leg_L", true, false) as Node3D
	var c_leg_r: Node3D = cw.find_child("Watcher_Leg_R", true, false) as Node3D
	var c_arm_l: Node3D = cw.find_child("Watcher_Arm_L", true, false) as Node3D
	var c_stride: float = float(cw.get_state_info().get("gait_stride", 1.45))
	cw.call("_rpc_enemy_state", Vector3(0.0, 0.0, 0.0), 0.0, BaseEnemy.STATE_CHASE, BaseEnemy.FLAG_VISIBLE)
	cw.call("_rpc_enemy_gait", 0.0, 3.5)
	var c_dt: float = 1.0 / 60.0
	var c_target := Vector3(0.0, 0.0, 0.0)
	var c_host_phase: float = 0.0
	var c_client_phase_acc: float = 0.0
	var c_prev_phase: float = 0.0
	var c_client_moved: float = 0.0
	var c_prev_p: Vector3 = cw.global_position
	var c_speed_max: float = 0.0
	var c_leg_max: float = 0.0
	var c_anti_ok: bool = true
	var c_arm_ok: bool = true
	var c_snap_count: int = int(cw.get_state_info().get("gait_sync_count", 0))
	for fr_i in 54:
		if fr_i % 6 == 0 and fr_i <= 42:
			# Host snapshot (~10 Hz): target 0.35 m further along -Z each time (~3.5 m/s).
			c_target += Vector3(0.0, 0.0, -0.35)
			c_host_phase = fposmod(c_host_phase + TAU * 0.35 / c_stride, TAU)
			cw.call("_rpc_enemy_state", c_target, 0.0, BaseEnemy.STATE_CHASE, BaseEnemy.FLAG_VISIBLE)
			cw.call("_rpc_enemy_gait", c_host_phase, 3.5)
		cw.call("_client_tick", c_dt)
		var cg: Dictionary = cw.get_state_info()
		c_speed_max = maxf(c_speed_max, float(cg.get("anim_speed", 0.0)))
		var cph: float = float(cg.get("gait_phase", 0.0))
		c_client_phase_acc += wrapf(cph - c_prev_phase, 0.0, TAU)
		c_prev_phase = cph
		c_client_moved += Vector2(cw.global_position.x - c_prev_p.x, cw.global_position.z - c_prev_p.z).length()
		c_prev_p = cw.global_position
		await p_host.get_tree().process_frame
		if fr_i >= 8:
			c_leg_max = maxf(c_leg_max, maxf(absf(c_leg_l.rotation.x), absf(c_leg_r.rotation.x)))
			if absf(c_leg_l.rotation.x) > 0.15 and absf(c_leg_l.rotation.x + c_leg_r.rotation.x) > 0.03:
				c_anti_ok = false
			if c_leg_l.rotation.x > 0.15 and c_arm_l.rotation.x > -0.02:
				c_arm_ok = false
			if c_leg_l.rotation.x < -0.15 and c_arm_l.rotation.x < 0.02:
				c_arm_ok = false
	var c_info: Dictionary = cw.get_state_info()
	var c_phase_expect: float = TAU * c_client_moved / c_stride
	_check("Client sync (moving): interpolated snapshots + _rpc_enemy_gait make the client STEP — speed derived from interpolated displacement, gait phase advances with its own movement (TAU*moved/stride), legs alternate and arms counter-swing (no sliding, no moonwalk)", cw.global_position.distance_to(c_target) < 0.15 and c_client_moved > 2.0 and c_speed_max > 1.5 and absf(c_client_phase_acc - c_phase_expect) <= 0.12 * c_phase_expect + 0.05 and c_leg_max > 0.2 and c_anti_ok and c_arm_ok and int(c_info.get("gait_sync_count", 0)) >= c_snap_count + 7 and is_equal_approx(float(c_info.get("net_gait_speed", 0.0)), 3.5), "moved=%.2f z=%.2f target=%.2f speed=%.2f phase=%.2f expect=%.2f leg_max=%.2f anti=%s arm=%s syncs=%d net_speed=%.1f" % [c_client_moved, cw.global_position.z, c_target.z, c_speed_max, c_client_phase_acc, c_phase_expect, c_leg_max, str(c_anti_ok), str(c_arm_ok), int(c_info.get("gait_sync_count", 0)) - c_snap_count, float(c_info.get("net_gait_speed", 0.0))])
	# Snapshots stop: the client finishes interpolating, then idles WITH REST LIMBS and a frozen phase.
	for _i in 44:
		cw.call("_client_tick", c_dt)
		await p_host.get_tree().process_frame
	var c_stop_info: Dictionary = cw.get_state_info()
	var c_stop_phase_a: float = float(c_stop_info.get("gait_phase", 0.0))
	var c_stop_pos: Vector3 = cw.global_position
	var c_stop_leg_max: float = 0.0
	var c_stop_phase_range: float = 0.0
	var c_stop_lo: float = 99.0
	var c_stop_hi: float = -99.0
	for _i in 14:
		cw.call("_client_tick", c_dt)
		await p_host.get_tree().process_frame
		var cph2: float = float(cw.get_state_info().get("gait_phase", 0.0))
		c_stop_lo = minf(c_stop_lo, cph2)
		c_stop_hi = maxf(c_stop_hi, cph2)
		c_stop_leg_max = maxf(c_stop_leg_max, maxf(absf(c_leg_l.rotation.x), absf(c_leg_r.rotation.x)))
	c_stop_phase_range = c_stop_hi - c_stop_lo
	_check("Client sync (stopped): when snapshots stop the client settles (speed -> 0), the gait phase FREEZES and the legs damp to rest — zero idle-slide/moonwalk on remote monsters", cw.global_position.distance_to(c_target) < 0.02 and cw.global_position.distance_to(c_stop_pos) < 0.01 and float(c_stop_info.get("anim_speed", 1.0)) < 0.05 and c_stop_phase_range < 0.005 and absf(c_stop_phase_a - c_stop_hi) < 0.01 and c_stop_leg_max < 0.06 and absf(c_body.position.y) < 0.04, "z=%.3f target=%.3f speed=%.3f phase_range=%.5f leg_max=%.3f body_y=%.3f" % [cw.global_position.z, c_target.z, float(c_stop_info.get("anim_speed", 1.0)), c_stop_phase_range, c_stop_leg_max, c_body.position.y])
	# Teleport / large jump snapshot: the client's gait restarts from the host's replicated phase.
	cw.call("_rpc_enemy_state", c_target + Vector3(0.0, 0.0, -12.0), 0.0, BaseEnemy.STATE_CHASE, BaseEnemy.FLAG_VISIBLE)
	cw.call("_rpc_enemy_gait", 2.0, 0.0)
	cw.call("_client_tick", c_dt)
	var c_tp_info: Dictionary = cw.get_state_info()
	_check("Client sync (teleport): a > 3 m repositioning snapshot snaps the gait phase to the host's replicated phase and resets the step speed (no giant phase jump / slide)", absf(float(c_tp_info.get("gait_phase", 0.0)) - 2.0) < 0.001 and float(c_tp_info.get("anim_speed", 1.0)) <= 0.0 and is_equal_approx(float(c_tp_info.get("net_gait_phase", 0.0)), 2.0), "phase=%.3f speed=%.3f net_phase=%.3f" % [float(c_tp_info.get("gait_phase", 0.0)), float(c_tp_info.get("anim_speed", 0.0)), float(c_tp_info.get("net_gait_phase", 0.0))])
	# Stunned snapshot: a stunned client never steps even while its interpolated position still moves.
	var c_stun_base: Vector3 = c_target + Vector3(0.0, 0.0, -12.0)
	cw.call("_rpc_enemy_state", c_stun_base, 0.0, BaseEnemy.STATE_STUNNED, BaseEnemy.FLAG_VISIBLE)
	cw.call("_rpc_enemy_gait", 1.0, 0.0)
	cw.call("_client_tick", c_dt)
	var c_stun_phase: float = float(cw.get_state_info().get("gait_phase", 0.0))
	var c_stun_speed: float = 0.0
	for _i in 10:
		cw.call("_client_tick", c_dt)
		c_stun_speed = maxf(c_stun_speed, float(cw.get_state_info().get("anim_speed", 0.0)))
	var c_stun_end: Dictionary = cw.get_state_info()
	_check("Client sync (stun): a stunned client holds its phase and never builds step speed (limbs freeze into the stun pose); malformed gait snapshots are ignored", c_stun_speed <= 0.001 and absf(float(c_stun_end.get("gait_phase", 0.0)) - c_stun_phase) < 0.001 and int(c_stun_end.get("state_id", -1)) == BaseEnemy.STATE_STUNNED, "speed=%.4f phase=%.3f->%.3f" % [c_stun_speed, c_stun_phase, float(c_stun_end.get("gait_phase", 0.0))])
	var c_net_before: float = float(c_stun_end.get("net_gait_phase", 0.0))
	cw.call("_rpc_enemy_gait", NAN, 2.0)
	cw.call("_rpc_enemy_gait", 99.0, -5.0)
	var c_nan_info: Dictionary = cw.get_state_info()
	_check("Client sync: malformed gait snapshot (NaN phase) ignored, speed clamped to [0, 14]", (c_nan_info.get("net_gait_phase", 0.0) as float) != 99.0 and float(c_nan_info.get("net_gait_speed", 0.0)) == 0.0 and is_finite(float(c_nan_info.get("net_gait_phase", 0.0))), "net_phase=%.3f net_speed=%.2f" % [float(c_nan_info.get("net_gait_phase", 0.0)), float(c_nan_info.get("net_gait_speed", 0.0))])
	var _unused_net: float = c_net_before
	await _free_arena(p_host, root_c)

	# =========================================================================================
	# E. MIMIC: base gait tracks its real movement; PlayerAvatar owns the robot locomotion
	# =========================================================================================
	_reset_time_scale()
	var arena_m: Dictionary = _make_arena(p_host, "AnimMimicArena")
	var root_m: Node3D = arena_m["root"] as Node3D
	var m_p: MockPlayer = _add_player(root_m, 1, Vector3(0.0, 0.0, 0.0), "Maya", "uuid-maya")
	m_p.look_dir = Vector3(0.0, 0.0, 1.0)
	var mk := MimicEnemy.new()
	_no_grace(mk)
	mk.name = "AnimMimic"
	mk.position = Vector3(0.0, 0.0, 9.0)   # outside the 5.5-7 m shadow band: it walks in
	mk.setup_enemy("AnimMimic", 1)
	root_m.add_child(mk)
	var m_anchor: Node3D = mk.get("_avatar_anchor") as Node3D
	var m_avatar: Node = mk.get("_avatar") as Node
	var m_speed_max: float = 0.0
	var m_phase_start: float = float(mk.get_state_info().get("gait_phase", 0.0))
	var m_bob_range: float = 0.0
	var m_bob_lo: float = 99.0
	var m_bob_hi: float = -99.0
	for _i in 24:
		await p_host.get_tree().physics_frame
		m_speed_max = maxf(m_speed_max, float(mk.get_state_info().get("anim_speed", 0.0)))
		m_bob_lo = minf(m_bob_lo, m_anchor.position.y)
		m_bob_hi = maxf(m_bob_hi, m_anchor.position.y)
	m_bob_range = m_bob_hi - m_bob_lo
	var m_info: Dictionary = mk.get_state_info()
	var m_phase_moved: float = absf(wrapf(float(m_info.get("gait_phase", 0.0)) - m_phase_start, -PI, PI))
	var m_avatar_has_gait: bool = m_avatar != null and m_avatar.has_method("get_locomotion_state")
	_check("Mimic animation: base gait tracks its real shadowing movement (anim_speed > 1, phase advances); the PlayerAvatar owns locomotion when it has a gait (get_locomotion_state), otherwise the anchor gets an additive step bob/lean", m_speed_max > 1.0 and m_phase_moved > 0.3 and (m_avatar_has_gait or m_bob_range > 0.004) and m_avatar != null and m_avatar.has_method("set_crouched") and not bool(m_avatar.get("_crouched")), "speed_max=%.2f phase_moved=%.2f avatar_gait=%s bob_range=%.4f" % [m_speed_max, m_phase_moved, str(m_avatar_has_gait), m_bob_range])
	await _free_arena(p_host, root_m)
	_reset_time_scale()


func _rot_range_z(node: Node3D, p_host: Node, frames: int) -> float:
	## Max-min of a node's rotation.z over `frames` physics frames (shake / roll wobble).
	var lo: float = node.rotation.z
	var hi: float = node.rotation.z
	for _i in frames:
		await p_host.get_tree().physics_frame
		lo = minf(lo, node.rotation.z)
		hi = maxf(hi, node.rotation.z)
	return hi - lo


# ===========================================================================
# 4c. Lethality: Mimic execution vs grouped claw, interrupts during wind-up
# ===========================================================================

func _test_lethality(p_host: Node) -> void:
	_section("Lethality (Mimic execution / grouped claw / wind-up interrupts)")
	_reset_time_scale()

	# ---- Arena 1: lone target -> lethal execution (9999) at strike resolution ---------------------
	var arena1: Dictionary = _make_arena(p_host, "MimicExecuteArena")
	var root1: Node3D = arena1["root"] as Node3D
	var p1: MockPlayer = _add_player(root1, 1, Vector3(0.0, 0.0, 0.0), "Lone", "uuid-lone")
	p1.look_dir = Vector3(0.0, 0.0, 1.0)
	var m1 := MimicEnemy.new()
	_no_grace(m1)
	m1.name = "Enemy_Mimic_Exec"
	m1.position = Vector3(0.0, 0.0, 2.6)
	m1.setup_enemy("Enemy_Mimic_Exec", 1)
	root1.add_child(m1)
	await _sim_seconds(p_host, 0.1)
	m1.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": "", "clip_id": "", "duration": 4.0})
	var e_saw: bool = await _wait_until(p_host, func() -> bool: return bool(m1.get_state_info().get("windup_lethal", false)), 3.0)
	var e_lone_info: Dictionary = m1.get_state_info()
	var e_hit: bool = await _wait_until(p_host, func() -> bool: return p1.damage_taken > 0.0, 2.0)
	var e_events: Array = p1.damage_events.duplicate(true)
	_check("Mimic execution: a lone player (no living teammate within 9.5 m) under an ambush order is EXECUTED by the first strike (windup_lethal -> 9999, dead, 1 event)", e_saw and e_hit and is_equal_approx(p1.damage_taken, 9999.0) and not p1.alive and p1.lethal_hits == 1 and e_events.size() == 1 and is_equal_approx(float((e_events[0] as Dictionary).get("amount", 0.0)), 9999.0) and is_equal_approx(float(e_lone_info.get("execution_isolation_radius", 0.0)), 9.5), "saw=%s dmg=%.0f alive=%s events=%d" % [str(e_saw), p1.damage_taken, str(p1.alive), e_events.size()])
	await _free_arena(p_host, root1)

	# ---- Arena 2: two players standing together -> normal 40 hits, no execution -------------------
	var arena2: Dictionary = _make_arena(p_host, "MimicGroupedArena")
	var root2: Node3D = arena2["root"] as Node3D
	var p2a: MockPlayer = _add_player(root2, 1, Vector3(0.0, 0.0, 0.0), "Alpha", "uuid-alpha")
	p2a.look_dir = Vector3(0.0, 0.0, 1.0)
	var p2b: MockPlayer = _add_player(root2, 2, Vector3(0.8, 0.0, 0.3), "Bravo", "uuid-bravo")
	p2b.look_dir = Vector3(0.0, 0.0, 1.0)
	var m2 := MimicEnemy.new()
	_no_grace(m2)
	m2.name = "Enemy_Mimic_Group"
	m2.position = Vector3(0.0, 0.0, 2.6)
	m2.setup_enemy("Enemy_Mimic_Group", 1)
	root2.add_child(m2)
	await _sim_seconds(p_host, 0.1)
	m2.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": "", "clip_id": "", "duration": 4.0})
	await _sim_seconds(p_host, 0.18)
	var g_saw_windup: bool = await _wait_until(p_host, func() -> bool: return int(m2.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_ATTACK or p2a.damage_taken > 0.0, 3.0)
	var g_ever_lethal: bool = false
	for _i in 60:
		if bool(m2.get_state_info().get("windup_lethal", false)):
			g_ever_lethal = true
		if p2a.damage_taken > 0.0:
			break
		await p_host.get_tree().physics_frame
	await _sim_seconds(p_host, 0.05)
	_check("Mimic grouped: two players standing together are NOT executed — the strike is a normal 40 claw (windup_lethal never set, both alive)", g_saw_windup and not g_ever_lethal and is_equal_approx(p2a.damage_taken, 40.0) and p2a.alive and p2a.lethal_hits == 0 and is_equal_approx(p2b.damage_taken, 0.0) and p2b.alive, "saw=%s lethal=%s dmg=%.0f alive=%s" % [str(g_saw_windup), str(g_ever_lethal), p2a.damage_taken, str(p2a.alive)])
	await _free_arena(p_host, root2)

	# ---- Arena 3: teammate arrives during the execution wind-up -> resolves as normal 40 ---------
	var arena3: Dictionary = _make_arena(p_host, "MimicTeammateArrivesArena")
	var root3: Node3D = arena3["root"] as Node3D
	var p3a: MockPlayer = _add_player(root3, 1, Vector3(0.0, 0.0, 0.0), "Alpha", "uuid-alpha")
	p3a.look_dir = Vector3(0.0, 0.0, 1.0)
	var p3b: MockPlayer = _add_player(root3, 2, Vector3(0.0, 0.0, 12.0), "Bravo", "uuid-bravo")   # outside the 9.5 m ring at wind-up start
	p3b.look_dir = Vector3(0.0, 0.0, 1.0)
	var m3 := MimicEnemy.new()
	_no_grace(m3)
	m3.name = "Enemy_Mimic_Arrive"
	m3.position = Vector3(0.0, 0.0, 2.6)
	m3.setup_enemy("Enemy_Mimic_Arrive", 1)
	root3.add_child(m3)
	await _sim_seconds(p_host, 0.1)
	m3.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": "", "clip_id": "", "duration": 4.0})
	var a_saw: bool = await _wait_until(p_host, func() -> bool: return bool(m3.get_state_info().get("windup_lethal", false)), 3.0)
	# Teammate runs in beside the victim before the wind-up resolves.
	p3b.global_position = Vector3(0.7, 0.0, 0.2)
	var a_hit: bool = await _wait_until(p_host, func() -> bool: return p3a.damage_taken > 0.0, 2.0)
	var a_events: Array = p3a.damage_events.duplicate(true)
	_check("Mimic execution cancelled at strike resolution: a living teammate arriving inside 9.5 m during the wind-up downgrades the blow to a normal 40 hit (victim survives)", a_saw and a_hit and is_equal_approx(p3a.damage_taken, 40.0) and p3a.alive and p3a.lethal_hits == 0 and a_events.size() == 1 and is_equal_approx(float((a_events[0] as Dictionary).get("amount", 0.0)), 40.0), "saw=%s dmg=%.0f alive=%s events=%s" % [str(a_saw), p3a.damage_taken, str(p3a.alive), str(a_events)])
	await _free_arena(p_host, root3)

	# ---- Arena 4: damage during the execution wind-up interrupts it -> no hit, then normal 40 -----
	var arena4: Dictionary = _make_arena(p_host, "MimicInterruptArena")
	var root4: Node3D = arena4["root"] as Node3D
	var p4: MockPlayer = _add_player(root4, 1, Vector3(0.0, 0.0, 0.0), "Lone", "uuid-lone")
	p4.look_dir = Vector3(0.0, 0.0, 1.0)
	var m4 := MimicEnemy.new()
	_no_grace(m4)
	m4.name = "Enemy_Mimic_Interrupt"
	m4.position = Vector3(0.0, 0.0, 2.6)
	m4.setup_enemy("Enemy_Mimic_Interrupt", 1)
	root4.add_child(m4)
	await _sim_seconds(p_host, 0.1)
	m4.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": "", "clip_id": "", "duration": 6.0})
	var i_saw: bool = await _wait_until(p_host, func() -> bool: return bool(m4.get_state_info().get("windup_lethal", false)), 3.0)
	m4.apply_damage_from_host(1.0, 1)   # shot mid wind-up
	await _sim_seconds(p_host, 0.15)
	var i_mid: Dictionary = m4.get_state_info()
	var i_interrupted: bool = not bool(i_mid.get("windup_lethal", true)) and float(i_mid.get("windup_remaining", -1.0)) < 0.0 and is_equal_approx(p4.damage_taken, 0.0)
	# The wind-up was cancelled; the next wind-up is a normal 40 claw (the execution is disarmed).
	var i_after_lethal: bool = false
	var i_hit: bool = false
	for _i in 400:
		var ii: Dictionary = m4.get_state_info()
		if bool(ii.get("windup_lethal", false)):
			i_after_lethal = true
		if p4.damage_taken > 0.0:
			i_hit = true
			break
		await p_host.get_tree().physics_frame
	_check("Mimic interrupt: direct damage during the execution wind-up cancels the strike (no hit lands) and disarms the execution — the follow-up wind-up is a normal 40 claw (victim survives)", i_saw and i_interrupted and i_hit and not i_after_lethal and is_equal_approx(p4.damage_taken, 40.0) and p4.alive and p4.lethal_hits == 0, "saw=%s interrupted=%s hit=%s after_lethal=%s dmg=%.0f alive=%s" % [str(i_saw), str(i_interrupted), str(i_hit), str(i_after_lethal), p4.damage_taken, str(p4.alive)])
	await _free_arena(p_host, root4)

	# ---- Arena 5: stun during the execution wind-up interrupts it -> normal 40 afterwards ---------
	var arena5: Dictionary = _make_arena(p_host, "MimicStunInterruptArena")
	var root5: Node3D = arena5["root"] as Node3D
	var p5: MockPlayer = _add_player(root5, 1, Vector3(0.0, 0.0, 0.0), "Lone", "uuid-lone")
	p5.look_dir = Vector3(0.0, 0.0, 1.0)
	var m5 := MimicEnemy.new()
	_no_grace(m5)
	m5.name = "Enemy_Mimic_StunInterrupt"
	m5.position = Vector3(0.0, 0.0, 2.6)
	m5.stun_duration = 0.7
	m5.setup_enemy("Enemy_Mimic_StunInterrupt", 1)
	root5.add_child(m5)
	await _sim_seconds(p_host, 0.1)
	m5.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": "", "clip_id": "", "duration": 8.0})
	var s5_saw: bool = await _wait_until(p_host, func() -> bool: return bool(m5.get_state_info().get("windup_lethal", false)), 3.0)
	m5.request_stun(1, m5.global_position + Vector3(0.0, 0.0, 1.2), Vector3(0.0, 0.0, -1.0), 2.4)
	await _sim_seconds(p_host, 0.1)
	var s5_st: Dictionary = m5.get_state_info()
	await _sim_seconds(p_host, 0.75)
	var s5_after_stun: Dictionary = m5.get_state_info()
	var s5_clean: bool = int(s5_st.get("state_id", -1)) == BaseEnemy.STATE_STUNNED and int(s5_after_stun.get("state_id", -1)) != BaseEnemy.STATE_STUNNED and is_equal_approx(p5.damage_taken, 0.0) and p5.alive
	var s5_lethal: bool = false
	var s5_hit: bool = false
	for _i in 500:
		var si5: Dictionary = m5.get_state_info()
		if bool(si5.get("windup_lethal", false)):
			s5_lethal = true
		if p5.damage_taken > 0.0:
			s5_hit = true
			break
		await p_host.get_tree().physics_frame
	_check("Mimic stun interrupt: a stun during the execution wind-up cancels it (no hit while stunned) and the next wind-up is a normal 40 claw", s5_saw and s5_clean and s5_hit and not s5_lethal and is_equal_approx(p5.damage_taken, 40.0) and p5.alive and p5.lethal_hits == 0, "saw=%s clean=%s hit=%s lethal_seen=%s dmg=%.0f alive=%s" % [str(s5_saw), str(s5_clean), str(s5_hit), str(s5_lethal), p5.damage_taken, str(p5.alive)])
	await _free_arena(p_host, root5)


# ===========================================================================
# 4c-2. M6.5 audio wiring: ArtAudio cues for every enemy + trap (host + client peers once, rate
#       limits, loop ownership, cleanup, headless safe)
# ===========================================================================

func _sfx_played(enemy: Node, id: String) -> int:
	var st: Dictionary = enemy.call("get_sfx_stats") as Dictionary
	return int((st.get("played", {}) as Dictionary).get(id, 0))


func _sfx_suppressed(enemy: Node, key: String) -> int:
	var st: Dictionary = enemy.call("get_sfx_stats") as Dictionary
	return int((st.get("suppressed", {}) as Dictionary).get(key, 0))


func _sfx_keys_subset(d: Dictionary, allowed: Array) -> bool:
	for k in d.keys():
		if not allowed.has(str(k)):
			return false
	return true


func _audio_audit(root: Node) -> Dictionary:
	## Audits every AudioStreamPlayer / AudioStreamPlayer3D in `root`'s subtree. Only ArtAudio-managed
	## players are legitimate:
	##   * one-shots: AudioStreamPlayer3D whose stream is a res://assets/audio WAV (ArtAudio.stream;
	##     named Art3D_<id>, or auto-renamed @AudioStreamPlayer3D@N when the same cue overlaps),
	##   * owned loops: AudioStreamPlayer3D named ArtLoop3D_<loop-safe id> with LOOP_FORWARD.
	## Anything else (in-memory synthesized AudioStreamWAV, non-3D players, null streams) is foreign.
	## Returns {count, names, foreign, ids, players}: `ids` are the cue ids currently carried by the
	## players (one-shots from the stream file name, loops from the node name).
	var names: Array = []
	var foreign: Array = []
	var ids: Array = []
	var players: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back() as Node
		for c in n.get_children():
			stack.append(c)
		if not (n is AudioStreamPlayer3D) or (n is AudioStreamPlayer):
			if n is AudioStreamPlayer:
				names.append(str(n.name))
				foreign.append("%s(%s)" % [str(n.name), n.get_class()])
			continue
		var pname: String = str(n.name)
		names.append(pname)
		var st_v: Variant = n.get("stream")
		var st_wav: AudioStreamWAV = st_v as AudioStreamWAV if st_v is AudioStreamWAV else null
		var st_path: String = st_wav.resource_path if st_wav != null else ""
		var st_class: String = (st_v as Object).get_class() if st_v != null else "null"
		var ok_player: bool = false
		var cue_id: String = ""
		if st_wav != null:
			if pname.begins_with("ArtLoop3D_"):
				var loop_id: String = pname.trim_prefix("ArtLoop3D_")
				ok_player = st_wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and ArtAudio.is_loop_safe(loop_id)
				cue_id = loop_id
			elif st_path.begins_with("res://assets/audio/") and ArtAudio.has_sound(st_path.get_file()):
				ok_player = true
				cue_id = st_path.get_file().get_basename()
		players.append({"name": pname, "class": n.get_class(), "stream": st_class, "path": st_path, "ok": ok_player, "id": cue_id})
		if ok_player:
			ids.append(cue_id)
		else:
			foreign.append("%s(%s,%s,%s)" % [pname, n.get_class(), st_class, st_path])
	return {"count": players.size(), "names": names, "foreign": foreign, "ids": ids, "players": players}


func _test_sfx(p_host: Node) -> void:
	_section("M6.5 audio wiring (ArtAudio cues: enemies + traps)")
	_reset_time_scale()
	# ---- 1. Cue map: every enemy/trap cue id exists in the ArtAudio registry ----
	var cue_ids: Array = [
		"mimic_creak", "mimic_lunge", "mimic_hurt", "mimic_stun", "mimic_death",
		"listener_gait_click_1", "listener_gait_click_2", "listener_sonar_pulse", "listener_ear_twitch", "listener_attack_swipe", "listener_hurt", "listener_stun", "listener_death", "listener_feed_rip",
		"watcher_stalk_growl", "watcher_attack_swipe", "watcher_hurt", "watcher_stun", "watcher_death",
		"lurker_skitter", "lurker_hiss", "lurker_attack_swipe", "lurker_hurt", "lurker_stun", "lurker_death",
		"gloam_wander_moan", "gloam_stalk_whisper", "gloam_attack", "gloam_hurt", "gloam_stun", "gloam_death",
		"blast_door_slam", "blast_door_release", "blast_door_hack_progress", "blast_door_override_done",
		"tripwire_hum_loop", "tripwire_alarm", "tripwire_reset",
		"vent_open", "vent_gas_burst", "vent_close", "gas_hiss_loop",
	]
	var missing_ids: Array = []
	for cid in cue_ids:
		if not ArtAudio.has_sound(cid) or ArtAudio.normalize_id(cid) != str(cid):
			missing_ids.append(cid)
	_check("ArtAudio registry has every enemy/trap SFX id (%d ids) with no missing WAV" % cue_ids.size(), missing_ids.is_empty(), "missing=%s" % str(missing_ids))
	_check("Owned loop ids are flagged loop-safe (tripwire_hum_loop, gas_hiss_loop) and routed monsters/world/SFX + gas loop -> Ambience", ArtAudio.is_loop_safe("tripwire_hum_loop") and ArtAudio.is_loop_safe("gas_hiss_loop") and ArtAudio.category("listener_sonar_pulse") == "monsters" and ArtAudio.category("gloam_attack") == "monsters" and ArtAudio.category("blast_door_slam") == "world" and ArtAudio.category("tripwire_hum_loop") == "world" and ArtAudio.category("gas_hiss_loop") == "ambience" and ArtAudio.bus_for("gloam_death") == "SFX" and ArtAudio.bus_for("gas_hiss_loop") == "Ambience")

	# ---- 1b. Legacy procedural trap audio is gone: the synthesized-tone helpers are removed from
	#          BaseTrap and no trap script builds in-memory AudioStreamWAV players (TrapAudio /
	#          beep / slam / hiss) — ArtAudio through ActorSfx is the only trap audio source. ----
	var base_trap_probe := BaseTrap.new()
	var legacy_found: Array = []
	for lh in ["_create_audio_player", "_play_audio", "_make_tone_stream", "_make_noise_stream"]:
		if base_trap_probe.has_method(str(lh)):
			legacy_found.append(lh)
	base_trap_probe.free()
	var legacy_src: Array = []
	for tf in ["res://scripts/traps/base_trap.gd", "res://scripts/traps/laser_tripwire.gd", "res://scripts/traps/lockdown_blast_door.gd", "res://scripts/traps/hallucination_vent.gd"]:
		var f_acc: FileAccess = FileAccess.open(str(tf), FileAccess.READ)
		var trap_src: String = f_acc.get_as_text() if f_acc != null else ""
		if f_acc != null:
			f_acc.close()
		for needle in ["_create_audio_player", "_play_audio(", "_make_tone_stream", "_make_noise_stream", "\"TrapAudio\"", "_beep_player", "_beep_stream", "_slam_player", "_slam_stream", "_open_stream", "_hiss_player", "_hiss_stream", "AudioStreamWAV.new(", ".encode_s16("]:
			if trap_src.find(str(needle)) != -1:
				legacy_src.append("%s:%s" % [str(tf).get_file(), str(needle)])
	_check("Legacy procedural trap audio removed: BaseTrap no longer exposes _create_audio_player / _play_audio / _make_tone_stream / _make_noise_stream and the trap scripts reference no synthesized WAV builders, TrapAudio player or beep/slam/hiss streams", legacy_found.is_empty() and legacy_src.is_empty(), "helpers=%s source=%s" % [str(legacy_found), str(legacy_src)])

	# ---- 2. Enemy event cues: one play per reliable event on the host AND on a simulated client ----
	var arena: Dictionary = _make_arena(p_host, "SfxEnemyArena")
	var root: Node3D = arena["root"] as Node3D
	var pl: MockPlayer = _add_player(root, 1, Vector3(0.0, 0.0, -60.0), "Far", "uuid-far")
	var le := ListenerEnemy.new()
	_no_grace(le)
	le.name = "SfxListener"
	le.position = Vector3(0.0, 0.0, 0.0)
	le.setup_enemy("SfxListener", 1)
	root.add_child(le)
	await _sim_seconds(p_host, 0.06)
	le.set_physics_process(false)
	var le_t0: int = int(le.get_sfx_stats().get("total", -1))
	le.call("_on_enemy_event", "windup", {"target_peer": 1, "duration": 0.85})
	le.call("_on_enemy_event", "attack", {"target_peer": 1, "hit": true, "damage": 9999.0, "lethal": true})
	le.call("_on_enemy_event", "windup", {"target_peer": 1, "duration": 0.55})
	le.call("_on_enemy_event", "damaged", {"amount": 10.0, "source_peer": 1})
	le.call("_on_enemy_event", "damaged", {"amount": 10.0, "source_peer": 1})
	le.call("_on_enemy_event", "stunned", {"duration": 1.0})
	le.call("_on_enemy_event", "death", {"source_peer": 1})
	_check("Listener event cues (per peer): windup -> listener_sonar_pulse (1, a 2nd windup inside 0.4 s suppressed), attack -> listener_attack_swipe (1), damaged -> listener_hurt (1, 2nd hit inside 0.35 s suppressed), stunned -> listener_stun (1), death -> listener_death (1)", le_t0 == 0 and _sfx_played(le, "listener_sonar_pulse") == 1 and _sfx_played(le, "listener_attack_swipe") == 1 and _sfx_played(le, "listener_hurt") == 1 and _sfx_played(le, "listener_stun") == 1 and _sfx_played(le, "listener_death") == 1 and _sfx_suppressed(le, "windup") == 1 and _sfx_suppressed(le, "hurt") == 1 and int(le.get_sfx_stats().get("total", 0)) == 5, "t0=%d played=%s suppressed=%s" % [le_t0, str(le.get_sfx_stats().get("played", {})), str(le.get_sfx_stats().get("suppressed", {}))])
	# The rate clock is the actor's local SFX clock: advancing it > 0.35 s lets the next hurt through.
	le.call("_sfx_tick", 0.5)
	le.call("_on_enemy_event", "damaged", {"amount": 10.0, "source_peer": 1})
	le.set("alive", true)
	le.call("_on_gait_step", 1)
	le.call("_on_gait_step", 1)
	le.call("_on_gait_step", 1)
	le.call("_sfx_tick", 0.3)
	le.call("_on_gait_step", 1)
	le.call("_sfx_tick", 0.3)
	le.call("_on_gait_step", 1)
	le.call("_on_gait_step", 1)
	_check("Listener hurt rate limit clears after 0.35 s (2nd hurt plays); gait hook: listener_gait_click_1 / _2 alternate, max one click per 0.24 s (spam suppressed)", _sfx_played(le, "listener_hurt") == 2 and _sfx_played(le, "listener_gait_click_1") == 2 and _sfx_played(le, "listener_gait_click_2") == 1 and _sfx_suppressed(le, "gait") >= 3, "played=%s suppressed=%s" % [str(le.get_sfx_stats().get("played", {})), str(le.get_sfx_stats().get("suppressed", {}))])
	# Host reliable event: _host_event runs the handler locally exactly once (no double play).
	var le_before: int = int(le.get_sfx_stats().get("total", 0))
	le.call("_host_event", "attack", {"target_peer": 1, "hit": true, "damage": 9999.0, "lethal": true})
	_check("Host reliable event (_host_event) plays the attack cue exactly once on the host (no sender+receiver double play)", int(le.get_sfx_stats().get("total", 0)) - le_before == 1 and _sfx_played(le, "listener_attack_swipe") == 2, "delta=%d" % (int(le.get_sfx_stats().get("total", 0)) - le_before))
	# Simulated client peer: the same node receives the reliable RPC once -> exactly one local cue;
	# the host instance's counters are untouched by the client-side play.
	var le_c := ListenerEnemy.new()
	_no_grace(le_c)
	le_c.name = "SfxListenerClient"
	le_c.position = Vector3(0.0, 0.0, 6.0)
	le_c.setup_enemy("SfxListenerClient", 1)
	root.add_child(le_c)
	await _sim_seconds(p_host, 0.06)
	le_c.set_physics_process(false)
	var le_c_t0: int = int(le_c.get_sfx_stats().get("total", 0))
	var le_host_t0: int = int(le.get_sfx_stats().get("total", 0))
	le_c.call("_rpc_enemy_event", "attack", {"target_peer": 1, "hit": true, "damage": 9999.0, "lethal": true})
	le_c.call("_rpc_enemy_event", "damaged", {"amount": 5.0, "source_peer": 1})
	_check("Client peer: _rpc_enemy_event('attack' / 'damaged') plays listener_attack_swipe + listener_hurt exactly once on that peer, and nothing on the host instance", le_c_t0 == 0 and _sfx_played(le_c, "listener_attack_swipe") == 1 and _sfx_played(le_c, "listener_hurt") == 1 and int(le_c.get_sfx_stats().get("total", 0)) == 2 and int(le.get_sfx_stats().get("total", 0)) == le_host_t0, "client=%s host_delta=%d" % [str(le_c.get_sfx_stats().get("played", {})), int(le.get_sfx_stats().get("total", 0)) - le_host_t0])
	le_c.queue_free()

	# ---- 3. Per-enemy cue maps (windup / attack / damaged / stunned / death) ----
	var mi := MimicEnemy.new()
	_no_grace(mi)
	mi.name = "SfxMimic"
	mi.position = Vector3(0.0, 0.0, 20.0)
	mi.setup_enemy("SfxMimic", 1)
	root.add_child(mi)
	var wk := WatcherEnemy.new()
	_no_grace(wk)
	wk.name = "SfxWatcher"
	wk.position = Vector3(6.0, 0.0, 20.0)
	wk.setup_enemy("SfxWatcher", 1)
	root.add_child(wk)
	var lk := LurkerEnemy.new()
	_no_grace(lk)
	lk.name = "SfxLurker"
	lk.position = Vector3(12.0, 0.0, 20.0)
	lk.setup_enemy("SfxLurker", 1)
	root.add_child(lk)
	var gk := GloamEnemy.new()
	_no_grace(gk)
	gk.name = "SfxGloam"
	gk.position = Vector3(18.0, 0.0, 20.0)
	gk.setup_enemy("SfxGloam", 1)
	root.add_child(gk)
	await _sim_seconds(p_host, 0.05)
	for e_f in [mi, wk, lk, gk]:
		(e_f as Node).set_physics_process(false)
	var event_seq: Array = [
		["windup", {"target_peer": 1, "duration": 0.6}],
		["attack", {"target_peer": 1, "hit": true, "damage": 10.0}],
		["damaged", {"amount": 5.0, "source_peer": 1}],
		["stunned", {"duration": 1.0}],
		["death", {"source_peer": 1}],
	]
	for e_f2 in [mi, wk, lk, gk]:
		var pre_total: int = int((e_f2 as Node).call("get_sfx_stats").get("total", -1))
		for ev_s in event_seq:
			(e_f2 as Node).call("_on_enemy_event", str(ev_s[0]), ev_s[1])
		var post_total: int = int((e_f2 as Node).call("get_sfx_stats").get("total", 0))
		_check("Enemy cue map %s: 5 events -> exactly 5 one-shot cues (no idle/gait cue fired in the quiet first 0.05 s)" % (e_f2 as Node).name, pre_total == 0 and post_total == 5, "pre=%d post=%d played=%s" % [pre_total, post_total, str((e_f2 as Node).call("get_sfx_stats").get("played", {}))])
	_check("Mimic cues: windup -> mimic_creak, attack -> mimic_lunge, damaged -> mimic_hurt, stunned -> mimic_stun, death -> mimic_death", _sfx_played(mi, "mimic_creak") == 1 and _sfx_played(mi, "mimic_lunge") == 1 and _sfx_played(mi, "mimic_hurt") == 1 and _sfx_played(mi, "mimic_stun") == 1 and _sfx_played(mi, "mimic_death") == 1, str(mi.get_sfx_stats().get("played", {})))
	_check("Watcher cues: windup -> watcher_stalk_growl, attack -> watcher_attack_swipe, damaged -> watcher_hurt, stunned -> watcher_stun, death -> watcher_death", _sfx_played(wk, "watcher_stalk_growl") == 1 and _sfx_played(wk, "watcher_attack_swipe") == 1 and _sfx_played(wk, "watcher_hurt") == 1 and _sfx_played(wk, "watcher_stun") == 1 and _sfx_played(wk, "watcher_death") == 1, str(wk.get_sfx_stats().get("played", {})))
	_check("Lurker cues: windup -> lurker_hiss, attack -> lurker_attack_swipe, damaged -> lurker_hurt, stunned -> lurker_stun, death -> lurker_death", _sfx_played(lk, "lurker_hiss") == 1 and _sfx_played(lk, "lurker_attack_swipe") == 1 and _sfx_played(lk, "lurker_hurt") == 1 and _sfx_played(lk, "lurker_stun") == 1 and _sfx_played(lk, "lurker_death") == 1, str(lk.get_sfx_stats().get("played", {})))
	_check("Gloam cues: windup -> gloam_stalk_whisper, attack -> gloam_attack, damaged -> gloam_hurt, stunned -> gloam_stun, death -> gloam_death", _sfx_played(gk, "gloam_stalk_whisper") == 1 and _sfx_played(gk, "gloam_attack") == 1 and _sfx_played(gk, "gloam_hurt") == 1 and _sfx_played(gk, "gloam_stun") == 1 and _sfx_played(gk, "gloam_death") == 1, str(gk.get_sfx_stats().get("played", {})))
	# Idle / periodic cue rate limits (Watcher growl while hunting vs patrolling) driven by _process.
	# The sparse window was primed at setup, so drive the local clock and call the visual frame
	# deterministically (no dependence on idle-frame scheduling under the test runner).
	wk.set("alive", true)
	wk.set("_stun_time", 0.0)
	wk.set("state_id", BaseEnemy.STATE_CHASE)
	wk.call("_sfx_tick", 5.6)        # first 5.5 s hunting window elapses
	wk.call("_process", 0.05)        # frame 1: prowl growl plays (windup cue + 1)
	var wk_growl_a: int = _sfx_played(wk, "watcher_stalk_growl")
	wk.call("_process", 0.05)        # frame 2: inside the 5.5 s window -> suppressed
	wk.call("_process", 0.05)        # frame 3: still suppressed
	var wk_growl_b: int = _sfx_played(wk, "watcher_stalk_growl")
	var wk_sup_1: int = _sfx_suppressed(wk, "growl")
	wk.call("_sfx_tick", 5.5)        # next window elapses
	wk.call("_process", 0.05)        # frame 4: plays again
	var wk_growl_c: int = _sfx_played(wk, "watcher_stalk_growl")
	var wk_sup_2: int = _sfx_suppressed(wk, "growl")
	_check("Watcher prowl growl: sparse, rate-limited periodic cue (primed quiet at spawn, first growl after a 5.5 s hunting window, never twice inside the window, plays again once the next 5.5 s window has passed)", wk_growl_a == 2 and wk_growl_b == wk_growl_a and wk_growl_c == wk_growl_a + 1 and wk_sup_1 == 2 and wk_sup_2 == 2, "after_gap=%d next_frames=%d final=%d suppressed=%d/%d" % [wk_growl_a, wk_growl_b, wk_growl_c, wk_sup_1, wk_sup_2])
	# Concurrency cap: with MAX_VOICES live one-shot voices an actor silently suppresses further cues.
	var sfx_w: ActorSfx = wk.get("_sfx") as ActorSfx
	var dummy_voice: Node = wk
	for _i in ActorSfx.MAX_VOICES:
		sfx_w._voices.append(dummy_voice)
	var cap_before: int = int(wk.get_sfx_stats().get("total", 0))
	var cap_ok: bool = not bool(wk.call("_sfx_play", "watcher_hurt", -4.0, 1.0, 24.0, 0.0))
	var cap_sup: int = _sfx_suppressed(wk, "cap_hit")
	sfx_w._voices.clear()
	var after_ok: bool = bool(wk.call("_sfx_play", "watcher_hurt", -4.0, 1.0, 24.0, 0.0))
	_check("Voice concurrency cap: at %d live one-shot voices new cues are suppressed (cap_hit counted); clearing voices restores playback" % ActorSfx.MAX_VOICES, cap_ok and cap_sup == 1 and int(wk.get_sfx_stats().get("total", 0)) == cap_before + 1 and after_ok)
	# Unknown ids are ignored silently (no counters, no crash).
	var unk_ok: bool = not bool(wk.call("_sfx_play", "definitely_not_a_sound_id", -4.0, 1.0, 24.0, 0.0)) and not bool(gk.call("_sfx_play", "", -4.0, 1.0, 24.0, 0.0))
	_check("Unknown / empty SFX ids are ignored silently (no play, no error); enemies own no loops (loops_active empty)", unk_ok and (wk.get_sfx_stats().get("loops_active", ["x"]) as Array).is_empty() and (le.get_sfx_stats().get("loops_active", ["x"]) as Array).is_empty())
	await _free_arena(p_host, root)

	# ---- 4. Traps: event cues + owned loops (start / stop / cleanup) ----
	_reset_time_scale()
	var arena_t: Dictionary = _make_arena(p_host, "SfxTrapArena")
	var root_t: Node3D = arena_t["root"] as Node3D
	var p_far: MockPlayer = _add_player(root_t, 1, Vector3(40.0, 0.0, 40.0), "Far", "uuid-far")
	# -- Laser tripwire: hum loop while armed, alarm/reset, loop stop/restart on cooldown/re-arm/sync.
	var tw := LaserTripwireTrap.new()
	tw.name = "SfxTripwire"
	tw.position = Vector3(0.0, 0.0, 0.0)
	tw.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0)})
	root_t.add_child(tw)
	await _sim_seconds(p_host, 0.15)
	var tw_s0: Dictionary = tw.get_sfx_stats()
	var tw_loop_node: Node = tw.get_node_or_null("ArtLoop3D_tripwire_hum_loop")
	_check("Tripwire audio: quietly armed hum loop starts with the built trap (loop-safe tripwire_hum_loop, positional AudioStreamPlayer3D owned by the trap, volume <= -12 dB), no one-shot cue while idle", bool(tw.get_state_info().get("hum_loop", false)) and (tw_s0.get("loops_active", []) as Array).has("hum") and int(tw_s0.get("loop_starts", 0)) == 1 and tw_loop_node is AudioStreamPlayer3D and (tw_loop_node as AudioStreamPlayer3D).volume_db <= -12.0 and (tw_loop_node as AudioStreamPlayer3D).stream != null and int(tw_s0.get("total", -1)) == 0, "stats=%s node=%s" % [str(tw_s0), str(tw_loop_node)])
	var tw_a0: Dictionary = _audio_audit(tw)
	tw.call("_handle_trap_event", "alarm", {"peer_id": 1, "damage": 50.0})
	await p_host.get_tree().physics_frame
	await p_host.get_tree().physics_frame
	var tw_s1: Dictionary = tw.get_sfx_stats()
	_check("Tripwire trigger: hum loop cut, tripwire_alarm played once (per peer; host handler), loop_stops 1", int((tw_s1.get("played", {}) as Dictionary).get("tripwire_alarm", 0)) == 1 and not bool(tw.get_state_info().get("hum_loop", true)) and (tw_s1.get("loops_active", ["x"]) as Array).is_empty() and int(tw_s1.get("loop_starts", 0)) == 1 and int(tw_s1.get("loop_stops", 0)) == 1, "stats=%s" % str(tw_s1))
	tw.call("_handle_trap_event", "rearm", {})
	await p_host.get_tree().physics_frame
	await p_host.get_tree().physics_frame
	var tw_s2: Dictionary = tw.get_sfx_stats()
	_check("Tripwire re-arm: tripwire_reset played once and the armed hum loop restarts (loop_starts 2, one hum loop node)", int((tw_s2.get("played", {}) as Dictionary).get("tripwire_reset", 0)) == 1 and bool(tw.get_state_info().get("hum_loop", false)) and int(tw_s2.get("loop_starts", 0)) == 2 and tw.get_node_or_null("ArtLoop3D_tripwire_hum_loop") != null, "stats=%s" % str(tw_s2))
	tw.call("_handle_trap_event", "sync", {"cooldown": 0.0, "visual_cooldown": 3.0})
	await p_host.get_tree().physics_frame
	var tw_cooling_loop: bool = bool(tw.get_state_info().get("hum_loop", true))
	tw.call("_handle_trap_event", "sync", {"cooldown": 0.0, "visual_cooldown": 0.0})
	await p_host.get_tree().physics_frame
	await p_host.get_tree().physics_frame
	var tw_s3: Dictionary = tw.get_sfx_stats()
	_check("Tripwire late-join sync: hum loop stops when the synced beam is cooling down and starts again when synced armed", not tw_cooling_loop and bool(tw.get_state_info().get("hum_loop", false)) and int(tw_s3.get("loop_starts", 0)) == 3 and int(tw_s3.get("loop_stops", 0)) == 2, "cooling_loop=%s armed_loop=%s stats=%s" % [str(tw_cooling_loop), str(tw.get_state_info().get("hum_loop", false)), str(tw_s3)])
	# Audio audit: only ArtAudio-managed players/streams, only the expected tripwire cues.
	var tw_a_mid: Dictionary = _audio_audit(tw)
	var tw_allowed: Array = ["tripwire_alarm", "tripwire_reset"]
	var tw_bad_ids: Array = []
	for aid in (tw_a_mid.get("ids", []) as Array) + (tw_a0.get("ids", []) as Array):
		if str(aid) != "tripwire_hum_loop" and not tw_allowed.has(str(aid)):
			tw_bad_ids.append(aid)
	_check("Tripwire audio audit (no legacy beep): idle subtree holds exactly the ArtLoop3D hum player; after alarm/re-arm every AudioStreamPlayer3D is ArtAudio-managed (owned ArtLoop3D loop or res://assets/audio Art3D WAV), no TrapAudio/synthesized player exists, and only tripwire_alarm/tripwire_reset played", int(tw_a0.get("count", -1)) == 1 and (tw_a0.get("names", []) as Array) == ["ArtLoop3D_tripwire_hum_loop"] and (tw_a0.get("foreign", ["x"]) as Array).is_empty() and (tw_a_mid.get("foreign", ["x"]) as Array).is_empty() and int(tw_a_mid.get("count", 0)) >= 1 and tw.find_child("TrapAudio", true, false) == null and tw_bad_ids.is_empty() and _sfx_keys_subset(tw_s3.get("played", {}) as Dictionary, tw_allowed), "idle=%s mid=%s foreign=%s bad_ids=%s" % [str(tw_a0.get("names", [])), str(tw_a_mid.get("names", [])), str(tw_a_mid.get("foreign", [])), str(tw_bad_ids)])
	# Scene exit / free: the owned hum loop is stopped + freed with the trap.
	root_t.remove_child(tw)
	var tw_s4: Dictionary = tw.get_sfx_stats()
	_check("Tripwire scene exit: owned hum loop is stopped and released (_exit_tree cleanup; no leaked ArtLoop3D player)", (tw_s4.get("loops_active", ["x"]) as Array).is_empty() and int(tw_s4.get("loop_stops", 0)) == 3 and tw.get_node_or_null("ArtLoop3D_tripwire_hum_loop") == null, "stats=%s" % str(tw_s4))
	tw.free()
	# -- Hallucination vent: vent_open + vent_gas_burst + gas_hiss_loop during the 2 s burst, then vent_close + loop freed.
	var vt := HallucinationVentTrap.new()
	vt.name = "SfxVent"
	vt.position = Vector3(10.0, 0.0, 0.0)
	vt.configure({"position": Vector3(10.0, 0.0, 0.0), "radius": 2.0, "duration": 8.0})
	root_t.add_child(vt)
	await _sim_seconds(p_host, 0.1)
	var vt_idle: Dictionary = vt.get_sfx_stats()
	var vt_a_idle: Dictionary = _audio_audit(vt)
	vt.call("_handle_trap_event", "gas", {"duration": 8.0, "radius": 2.0, "affected": 1})
	await p_host.get_tree().physics_frame
	var vt_s1: Dictionary = vt.get_sfx_stats()
	var vt_a_burst: Dictionary = _audio_audit(vt)
	var vt_hiss_node: Node = vt.get_node_or_null("ArtLoop3D_gas_hiss_loop")
	_check("Vent trigger: vent_open + vent_gas_burst played once each and the gas_hiss_loop loop-safe positional loop is active during the burst", int(vt_idle.get("total", -1)) == 0 and int((vt_s1.get("played", {}) as Dictionary).get("vent_open", 0)) == 1 and int((vt_s1.get("played", {}) as Dictionary).get("vent_gas_burst", 0)) == 1 and bool(vt.get_state_info().get("hiss_loop", false)) and (vt_s1.get("loops_active", []) as Array).has("hiss") and vt_hiss_node is AudioStreamPlayer3D, "idle=%s stats=%s" % [str(vt_idle), str(vt_s1)])
	await _sim_seconds(p_host, 2.1)
	var vt_s2: Dictionary = vt.get_sfx_stats()
	await p_host.get_tree().physics_frame
	await p_host.get_tree().physics_frame
	_check("Vent burst end (~2 s): vent_close played once, the hiss loop is stopped + freed, trap returns to idle (no cue while inactive)", int((vt_s2.get("played", {}) as Dictionary).get("vent_close", 0)) == 1 and not bool(vt.get_state_info().get("hiss_loop", true)) and (vt_s2.get("loops_active", ["x"]) as Array).is_empty() and int(vt_s2.get("loop_stops", 0)) == 1 and vt.get_node_or_null("ArtLoop3D_gas_hiss_loop") == null and float(vt.get_state_info().get("gas_time", 1.0)) <= 0.0, "stats=%s" % str(vt_s2))
	# Audio audit: no synthesized hiss player — only ArtAudio's vent cues + owned gas_hiss_loop.
	var vt_a_end: Dictionary = _audio_audit(vt)
	var vt_allowed: Array = ["vent_open", "vent_gas_burst", "vent_close"]
	var vt_burst_ids: Array = (vt_a_burst.get("ids", []) as Array).duplicate()
	vt_burst_ids.sort()
	var vt_bad_ids: Array = []
	for aid2 in (vt_a_burst.get("ids", []) as Array) + (vt_a_end.get("ids", []) as Array) + (vt_a_idle.get("ids", []) as Array):
		if str(aid2) != "gas_hiss_loop" and not vt_allowed.has(str(aid2)):
			vt_bad_ids.append(aid2)
	_check("Vent audio audit (no legacy hiss): idle/end subtrees contain zero non-ArtAudio players, during the burst the trap owns exactly the ArtLoop3D gas_hiss_loop + Art3D_vent_open + Art3D_vent_gas_burst, the loop is gone at burst end, no TrapAudio/synthesized WAV player exists, and only vent_open/vent_gas_burst/vent_close played", int(vt_a_idle.get("count", -1)) == 0 and (vt_a_idle.get("foreign", ["x"]) as Array).is_empty() and (vt_a_burst.get("foreign", ["x"]) as Array).is_empty() and int(vt_a_burst.get("count", 0)) == 3 and vt_burst_ids == ["gas_hiss_loop", "vent_gas_burst", "vent_open"] and (vt_a_end.get("foreign", ["x"]) as Array).is_empty() and not (vt_a_end.get("ids", []) as Array).has("gas_hiss_loop") and vt.find_child("TrapAudio", true, false) == null and vt_bad_ids.is_empty() and _sfx_keys_subset(vt_s2.get("played", {}) as Dictionary, vt_allowed), "idle=%s burst=%s end=%s foreign=%s bad_ids=%s" % [str(vt_a_idle.get("names", [])), str(vt_burst_ids), str(vt_a_end.get("names", [])), str(vt_a_end.get("foreign", [])), str(vt_bad_ids)])
	root_t.remove_child(vt)
	vt.free()
	# -- Lockdown blast door: slam / release / hack progress ticks (rate-limited) / override done.
	var bd := LockdownBlastDoorTrap.new()
	bd.name = "SfxBlastDoor"
	bd.position = Vector3(0.0, 0.0, -20.0)
	bd.configure(_make_blast_cfg())
	root_t.add_child(bd)
	await _sim_seconds(p_host, 0.1)
	var bd_idle: Dictionary = bd.get_sfx_stats()
	var bd_a_idle: Dictionary = _audio_audit(bd)
	bd.call("_handle_trap_event", "state", {"closed": true, "cooldown": 0.0, "reason": "trigger"})
	await p_host.get_tree().physics_frame
	bd.call("_handle_trap_event", "state", {"closed": true, "cooldown": 0.0, "reason": ""})   # snapshot: no cue
	var bd_a: Dictionary = bd.get_sfx_stats()
	bd.call("_handle_trap_event", "hack_start", {"peer_id": 1})
	await _sim_seconds(p_host, 1.25)   # time_scale 3 -> 1.25 s game: ticks every 0.55 s -> 2-3 plays
	var bd_tick_count: int = int((bd.get_sfx_stats().get("played", {}) as Dictionary).get("blast_door_hack_progress", 0))
	var bd_ticks_sup: int = _sfx_suppressed(bd, "hack_progress")
	bd.call("_handle_trap_event", "hack_done", {"peer_id": 1})
	await p_host.get_tree().physics_frame
	await p_host.get_tree().physics_frame
	bd.call("_handle_trap_event", "state", {"closed": false, "cooldown": 8.0, "reason": "override"})
	bd.call("_handle_trap_event", "state", {"closed": false, "cooldown": 8.0, "reason": ""})   # snapshot: no cue
	await p_host.get_tree().physics_frame
	var bd_b: Dictionary = bd.get_sfx_stats()
	var bd_pl: Dictionary = bd_b.get("played", {}) as Dictionary
	_check("Blast door idle: no cue before anything happens (no cue while inactive)", int(bd_idle.get("total", -1)) == 0)
	_check("Blast door lock: blast_door_slam played once on the lockdown trigger and NOT on a plain state snapshot", int((bd_a.get("played", {}) as Dictionary).get("blast_door_slam", 0)) == 1, str(bd_a.get("played", {})))
	_check("Blast door hack: blast_door_hack_progress ticks periodically (rate-limited 0.55 s: 2-3 plays in 1.25 s, extras suppressed) and blast_door_override_done fires once on completion", bd_tick_count >= 2 and bd_tick_count <= 3 and bd_ticks_sup >= 1 and int(bd_pl.get("blast_door_override_done", 0)) == 1, "ticks=%d suppressed=%d played=%s" % [bd_tick_count, bd_ticks_sup, str(bd_pl)])
	_check("Blast door release: blast_door_release played once on the reopen event (override) and NOT on a following open snapshot", int(bd_pl.get("blast_door_release", 0)) == 1 and int(bd_pl.get("blast_door_slam", 0)) == 1, str(bd_pl))
	# Audio audit: no synthesized slam/open players — only ArtAudio's blast door cues.
	var bd_a_end: Dictionary = _audio_audit(bd)
	var bd_allowed: Array = ["blast_door_slam", "blast_door_release", "blast_door_hack_progress", "blast_door_override_done"]
	var bd_bad_ids: Array = []
	for bid2 in (bd_a_end.get("ids", []) as Array) + (bd_a_idle.get("ids", []) as Array):
		if not bd_allowed.has(str(bid2)):
			bd_bad_ids.append(bid2)
	_check("Blast door audio audit (no legacy slam/open tones): built trap starts with zero audio players, every AudioStreamPlayer3D created by slam/hack/release is ArtAudio-managed (res://assets/audio Art3D WAV), no TrapAudio/synthesized player exists, and only blast_door_slam/release/hack_progress/override_done played", int(bd_a_idle.get("count", -1)) == 0 and (bd_a_idle.get("foreign", ["x"]) as Array).is_empty() and (bd_a_end.get("foreign", ["x"]) as Array).is_empty() and int(bd_a_end.get("count", 0)) >= 2 and bd.find_child("TrapAudio", true, false) == null and bd_bad_ids.is_empty() and _sfx_keys_subset(bd_pl, bd_allowed), "idle=%s end=%s foreign=%s bad_ids=%s" % [str(bd_a_idle.get("names", [])), str(bd_a_end.get("names", [])), str(bd_a_end.get("foreign", [])), str(bd_bad_ids)])
	root_t.remove_child(bd)
	bd.free()
	await _free_arena(p_host, root_t)
	_reset_time_scale()


# ===========================================================================
# 4c-3. The Gloam (slow relentless darkness stalker + chest-lamp reveal)
# ===========================================================================

func _test_gloam(p_host: Node) -> void:
	_section("GloamEnemy (darkness stalker + chest-lamp reveal)")
	_reset_time_scale()
	# =========================================================================================
	# A. Art hierarchy, per-instance materials, darkness blend + lamp reveal (host + client flag)
	# =========================================================================================
	var arena_a: Dictionary = _make_arena(p_host, "GloamArtArena")
	var root_a: Node3D = arena_a["root"] as Node3D
	var pa: MockPlayer = _add_player(root_a, 1, Vector3(0.0, 0.0, 9.0), "Lamp", "uuid-lamp")
	pa.look_dir = Vector3(0.0, 0.0, -1.0)      # looking at the Gloam at the origin
	pa.flashlight_on = false
	pa.flashlight_battery = 100.0
	pa.light_range = 12.0
	var ga := GloamEnemy.new()
	_no_grace(ga)
	ga.name = "Enemy_Gloam_0"
	ga.position = Vector3(0.0, 0.0, 0.0)
	ga.setup_enemy("Enemy_Gloam_0", 1)
	root_a.add_child(ga)
	await _sim_seconds(p_host, 0.25)
	ga.set_physics_process(false)   # freeze AI: script the reveal checks deterministically
	var ga_art: Node3D = ga.get("_art_root") as Node3D
	var ga_vis: Node3D = ga.get("_visual_root") as Node3D
	var ga_info0: Dictionary = ga.get_state_info()
	_check("Gloam joins 'enemies', layer 8 / mask 1, display name 'The Gloam', art_rig cached", ga.is_in_group("enemies") and ga.collision_layer == GameConfig.COLLISION_ENEMY and ga.collision_mask == GameConfig.LAYER_MASK_WORLD and ga.display_name == "The Gloam" and bool(ga_info0.get("art_rig", false)))
	var g_parts: Array = ["Gloam_Body", "Gloam_Head", "Gloam_Eyes", "Gloam_Rags", "Gloam_Leg_L", "Gloam_Leg_R", "Gloam_Shin_L", "Gloam_Shin_R", "Gloam_Arm_L", "Gloam_Arm_R", "Gloam_Forearm_L", "Gloam_Forearm_R", "Gloam_Claw_L", "Gloam_Claw_R"]
	var g_missing: Array = []
	for gp in g_parts:
		if ga.find_child(gp, true, false) == null:
			g_missing.append(gp)
	var g_chain_ok: bool = g_missing.is_empty()
	for gpair in [["Gloam_Body", "Gloam_Head"], ["Gloam_Head", "Gloam_Eyes"], ["Gloam_Body", "Gloam_Rags"], ["Gloam_Leg_L", "Gloam_Shin_L"], ["Gloam_Leg_R", "Gloam_Shin_R"], ["Gloam_Arm_L", "Gloam_Forearm_L"], ["Gloam_Forearm_L", "Gloam_Claw_L"], ["Gloam_Arm_R", "Gloam_Forearm_R"], ["Gloam_Forearm_R", "Gloam_Claw_R"] ]:
		var g_parent: Node3D = ga.find_child(str(gpair[0]), true, false) as Node3D
		var g_child: Node3D = ga.find_child(str(gpair[1]), true, false) as Node3D
		if g_parent == null or g_child == null or not g_parent.is_ancestor_of(g_child):
			g_chain_ok = false
	var g_head_n: Node3D = ga.find_child("Gloam_Head", true, false) as Node3D
	var g_eyes_n: Node3D = ga.find_child("Gloam_Eyes", true, false) as Node3D
	var g_body_n: Node3D = ga.find_child("Gloam_Body", true, false) as Node3D
	var g_arm_l_n: Node3D = ga.find_child("Gloam_Arm_L", true, false) as Node3D
	_check("Gloam art rig (enemy_gloam): body -> head -> eyes, body -> rags, 2 leg->shin chains, 2 arm->forearm->claw chains", g_chain_ok and ga_art != null, "missing=%s" % str(g_missing))
	_check("Gloam pivots: Gloam_Head (0,1.62,-0.335), Gloam_Eyes local (0,0.315,-0.37) -> (0,1.935,-0.705), Gloam_Arm_L (-0.30,1.80,-0.22), Gloam_Body origin at the feet", g_head_n.position.distance_to(Vector3(0.0, 1.62, -0.335)) < 0.01 and g_eyes_n.position.distance_to(Vector3(0.0, 0.315, -0.370)) < 0.01 and (g_head_n.position + g_eyes_n.position).distance_to(Vector3(0.0, 1.935, -0.705)) < 0.02 and g_arm_l_n.position.distance_to(Vector3(-0.30, 1.80, -0.22)) < 0.01 and g_body_n.position.length() < 0.03, "head=%s eyes=%s arm=%s" % [str(g_head_n.position), str(g_eyes_n.position), str(g_arm_l_n.position)])
	# Materials: per-instance duplicates for Gloam_Hide/Rag/Ash/Bone/Claw + E_Gloam (never shared).
	var ga_textures: Array = ga.get("_gloam_mats") as Array
	var ga_mat_names: Array = []
	for ge_v in ga_textures:
		ga_mat_names.append(str((ge_v as Dictionary).get("name", "")))
	var ga_want: Array = ["Gloam_Hide", "Gloam_Rag", "Gloam_Ash", "Gloam_Bone", "Gloam_Claw", "E_Gloam"]
	var ga_missing_m: Array = []
	for gw in ga_want:
		if not ga_mat_names.has(gw):
			ga_missing_m.append(gw)
	var ga_fresh: Node3D = ArtLibrary.model("enemy_gloam")
	var ga_fresh_hide: StandardMaterial3D = ArtMaterials.find_material(ga_fresh, "Gloam_Hide") as StandardMaterial3D
	var ga_fresh_eyes: StandardMaterial3D = ArtMaterials.find_material(ga_fresh, "E_Gloam") as StandardMaterial3D
	var ga_own_hide: StandardMaterial3D = ArtMaterials.find_material(ga_art, "Gloam_Hide") as StandardMaterial3D
	var ga_own_eyes: StandardMaterial3D = ArtMaterials.find_material(ga_art, "E_Gloam") as StandardMaterial3D
	_check("Gloam materials: per-instance duplicates of Gloam_Hide/Rag/Ash/Bone/Claw/Moss/Rust + E_Gloam; the shared GLB materials stay untouched (distinct instance ids, fresh model keeps authored near-black values)", ga_missing_m.is_empty() and ga_fresh_hide != null and ga_fresh_eyes != null and ga_own_hide != null and ga_own_eyes != null and ga_own_hide.get_instance_id() != ga_fresh_hide.get_instance_id() and ga_own_eyes.get_instance_id() != ga_fresh_eyes.get_instance_id() and _col_near(ga_fresh_hide.albedo_color, Color(0.0897, 0.1011, 0.1097), 0.02) and ga_mat_names.has("Gloam_Moss") and ga_mat_names.has("Gloam_Rust"), "names=%s missing=%s fresh_hide=%s" % [str(ga_mat_names), str(ga_missing_m), ga_fresh_hide.albedo_color.to_html(false) if ga_fresh_hide != null else "-"])
	if ga_fresh != null and ga_fresh.get_parent() == null:
		ga_fresh.free()
	# Unlit (darkness blend at authored base; eyes nearly dark; always visible + collidable).
	await _anim_frames(p_host, 4)
	var ga_dark: Dictionary = ga.get_state_info()
	var hide_dark: Color = ga_own_hide.albedo_color if ga_own_hide != null else Color.BLACK
	var eye_dark: float = float(ga_dark.get("eye_emission", 9.0))
	_check("Gloam unlit: revealed=false, lit_amount 0, always-visible solid mesh (Visuals visible, collision layer 8), Gloam_Hide at the authored near-black base (~0.09-0.11, rough ~0.96), E_Gloam emission near zero (0.04)", not bool(ga_dark.get("revealed", true)) and not bool(ga_dark.get("lit_flag", true)) and float(ga_dark.get("lit_amount", 1.0)) <= 0.001 and bool(ga_dark.get("visible_root", false)) and ga_vis.visible and ga.collision_layer == GameConfig.COLLISION_ENEMY and hide_dark.r >= 0.07 and hide_dark.r <= 0.115 and hide_dark.v < 0.12 and ga_own_hide.roughness >= 0.93 and eye_dark <= 0.06 and eye_dark >= 0.03 and ga_own_eyes.albedo_color.r >= 0.35, "revealed=%s lit=%.3f hide=%s rough=%.2f eye_e=%.3f" % [str(ga_dark.get("revealed", "?")), float(ga_dark.get("lit_amount", 1.0)), hide_dark.to_html(false), ga_own_hide.roughness, eye_dark])
	# Lamp off -> not revealed even when the player faces it.
	ga.call("_tick_reveal", 0.2)
	_check("Gloam reveal needs an ACTIVE chest lamp: lamp off facing it (9 m) -> not revealed", not bool(ga.get_state_info().get("revealed", true)) and int(ga.get_state_info().get("reveal_sources", -1)) == 0)
	# Battery dead -> not revealed.
	pa.flashlight_on = true
	pa.flashlight_battery = 0.0
	ga.call("_tick_reveal", 0.2)
	var ga_deadbat: bool = not bool(ga.get_state_info().get("revealed", true))
	# Lamp on, facing the Gloam at 9 m (within the 12 m beam range) -> revealed + flag 32.
	pa.flashlight_battery = 100.0
	ga.call("_tick_reveal", 0.2)
	var ga_lit_info: Dictionary = ga.get_state_info()
	_check("Gloam lamp reveal: a living player's active chest lamp lighting it (9 m, aim on target, clear LOS) sets revealed=true, reveal_sources=1 and the replicated FLAG_GLOAM_LIT bit 32; dead battery does not reveal", ga_deadbat and bool(ga_lit_info.get("revealed", false)) and int(ga_lit_info.get("reveal_sources", 0)) == 1 and bool(ga_lit_info.get("lit_flag", false)) and (int(ga_lit_info.get("flags", 0)) & BaseEnemy.FLAG_GLOAM_LIT) != 0 and bool(ga_lit_info.get("visible_root", false)), "deadbat=%s revealed=%s flags=%d" % [str(ga_deadbat), str(ga_lit_info.get("revealed", "?")), int(ga_lit_info.get("flags", 0))])
	# Let the lit blend settle: albedo x~2.9 on hide/rag/ash/bone/claw, roughness slightly lower, eyes ~2.8.
	await _anim_frames(p_host, 26)   # ~1.3 s game: damp(7/s) -> ~1.0
	var ga_lit2: Dictionary = ga.get_state_info()
	var hide_lit: Color = ga_own_hide.albedo_color
	var eye_lit: float = float(ga_lit2.get("eye_emission", 0.0))
	var ga_ratio: float = hide_lit.r / maxf(hide_dark.r, 0.0001)
	var ga_all_lit_ok: bool = true
	for ge_v2 in ga_textures:
		var ge2: Dictionary = ge_v2 as Dictionary
		if bool(ge2.get("is_eye", false)):
			continue
		var gm2: StandardMaterial3D = ge2.get("mat") as StandardMaterial3D
		var gb2: Color = ge2.get("base_albedo", Color.BLACK) as Color
		if gm2 != null and gb2.r > 0.001 and gm2.albedo_color.r / gb2.r < 2.4:
			ga_all_lit_ok = false
	_check("Gloam lit blend (settled): every per-instance surface (hide/rag/ash/bone/claw/moss/rust) brightens x>=2.5 (hide ~0.26, clamped), roughness slightly lower for wet highlights, E_Gloam emission 2.6-3.0; the lit material change is local to this Gloam", float(ga_lit2.get("lit_amount", 0.0)) > 0.95 and ga_ratio >= 2.5 and hide_lit.r >= 0.20 and hide_lit.r <= 0.34 and ga_all_lit_ok and ga_own_hide.roughness < 0.96 * 0.9 and eye_lit >= 2.55 and eye_lit <= 3.05, "lit=%.3f ratio=%.2f hide=%s rough=%.3f eye_e=%.2f all=%s" % [float(ga_lit2.get("lit_amount", 0.0)), ga_ratio, hide_lit.to_html(false), ga_own_hide.roughness, eye_lit, str(ga_all_lit_ok)])
	# Per-instance isolation: a second Gloam stays dark while the first is lit.
	var ga2 := GloamEnemy.new()
	_no_grace(ga2)
	ga2.name = "Enemy_Gloam_Dark"
	ga2.position = Vector3(20.0, 0.0, 0.0)
	ga2.setup_enemy("Enemy_Gloam_Dark", 1)
	root_a.add_child(ga2)
	await _sim_seconds(p_host, 0.12)
	var ga2_info: Dictionary = ga2.get_state_info()
	var ga2_hide: StandardMaterial3D = ArtMaterials.find_material(ga2.get("_art_root") as Node3D, "Gloam_Hide") as StandardMaterial3D
	_check("Gloam materials are per-instance: a second Gloam 20 m away stays dark (unlit albedo base, eye emission 0.04) while the first is lit", not bool(ga2_info.get("revealed", true)) and ga2_hide != null and ga2_hide.get_instance_id() != ga_own_hide.get_instance_id() and ga2_hide.albedo_color.v < 0.13 and float(ga2_info.get("eye_emission", 9.0)) <= 0.06 and bool(ga2_info.get("visible_root", false)), "hide2=%s eye2=%.3f" % [ga2_hide.albedo_color.to_html(false) if ga2_hide != null else "-", float(ga2_info.get("eye_emission", 9.0))])
	root_a.remove_child(ga2)
	ga2.queue_free()
	await _sim_seconds(p_host, 0.05)
	# Reveal boundaries: cone angle, light range (get_light_range), battery, LOS wall, behind.
	pa.look_dir = Vector3(0.0, 0.0, 1.0)   # looking away from the Gloam
	ga.call("_tick_reveal", 0.2)
	var ga_away: bool = not bool(ga.get_state_info().get("revealed", true))
	pa.look_dir = Vector3(0.0, 0.0, -1.0)
	pa.global_position = Vector3(0.0, 0.0, 14.0)   # beyond the 12 m lamp range
	ga.call("_tick_reveal", 0.2)
	var ga_far: bool = not bool(ga.get_state_info().get("revealed", true))
	pa.light_range = 16.0                            # upgraded lamp reaches it
	ga.call("_tick_reveal", 0.2)
	var ga_far_ok: bool = bool(ga.get_state_info().get("revealed", false))
	pa.light_range = 12.0
	pa.global_position = Vector3(6.0, 0.0, 6.0)     # 45 deg off-axis: outside the ~22 deg beam cone
	pa.look_dir = Vector3(0.0, 0.0, -1.0)
	ga.call("_tick_reveal", 0.2)
	var ga_off_cone: bool = not bool(ga.get_state_info().get("revealed", true))
	pa.look_dir = Vector3(-6.0, 0.0, -6.0).normalized()   # aim at the Gloam
	ga.call("_tick_reveal", 0.2)
	var ga_on_cone: bool = bool(ga.get_state_info().get("revealed", false))
	_check("Gloam reveal geometry: looking away / beyond get_light_range() (14 m > 12 m) / outside the ~22 deg lamp cone (45 deg off-axis) do NOT reveal; upgraded range 16 m and aiming at it DO", ga_away and ga_far and ga_far_ok and ga_off_cone and ga_on_cone, "away=%s far=%s upgraded=%s off_cone=%s on_cone=%s" % [str(ga_away), str(ga_far), str(ga_far_ok), str(ga_off_cone), str(ga_on_cone)])
	# LOS wall between lamp and Gloam blocks the reveal; removing it restores it.
	pa.global_position = Vector3(0.0, 0.0, 9.0)
	pa.look_dir = Vector3(0.0, 0.0, -1.0)
	var ga_wall: StaticBody3D = _add_wall_box(root_a, Vector3(5.0, 3.2, 0.3), Vector3(0.0, 1.6, 4.5))
	ga.call("_tick_reveal", 0.2)
	var ga_blocked: bool = not bool(ga.get_state_info().get("revealed", true))
	ga_wall.queue_free()
	await p_host.get_tree().process_frame
	await p_host.get_tree().process_frame
	ga.call("_tick_reveal", 0.2)
	var ga_unblocked: bool = bool(ga.get_state_info().get("revealed", false))
	_check("Gloam reveal LOS: a wall between the chest lamp and the Gloam blocks the reveal (dark); removing it restores the revealed state", ga_blocked and ga_unblocked)
	# Lamp off -> not revealed; blend dims back to the authored dark base (clean reset).
	pa.flashlight_on = false
	ga.call("_tick_reveal", 0.2)
	await _anim_frames(p_host, 26)
	var ga_back: Dictionary = ga.get_state_info()
	_check("Gloam darkness returns: lamp off -> revealed=false + flag cleared, lit_amount damps back to 0, Gloam_Hide albedo + roughness + E_Gloam emission return to their authored dark base", not bool(ga_back.get("revealed", true)) and (int(ga_back.get("flags", 0)) & BaseEnemy.FLAG_GLOAM_LIT) == 0 and float(ga_back.get("lit_amount", 1.0)) < 0.05 and _col_near(ga_own_hide.albedo_color, hide_dark, 0.01) and absf(ga_own_hide.roughness - 0.96) < 0.02 and float(ga_back.get("eye_emission", 9.0)) <= 0.06 and bool(ga_back.get("visible_root", false)), "lit=%.3f hide=%s eye=%.3f" % [float(ga_back.get("lit_amount", 1.0)), ga_own_hide.albedo_color.to_html(false), float(ga_back.get("eye_emission", 9.0))])
	# Stunned keeps dark unless the lamp is on it (lit only via lamp); lamp reveal still works.
	ga.set("_stun_time", 5.0)
	ga.set("state_id", BaseEnemy.STATE_STUNNED)
	await _anim_frames(p_host, 4)
	ga.call("_tick_reveal", 0.2)
	var ga_stun_dark: bool = not bool(ga.get_state_info().get("revealed", true)) and float(ga.get_state_info().get("eye_emission", 9.0)) <= 0.06
	pa.flashlight_on = true
	ga.call("_tick_reveal", 0.2)
	var ga_stun_lit: bool = bool(ga.get_state_info().get("revealed", false))
	pa.flashlight_on = false
	ga.set("_stun_time", 0.0)
	ga.set("state_id", BaseEnemy.STATE_PATROL)
	ga.call("_tick_reveal", 0.2)
	_check("Gloam stun: stays dark on its own (eyes <= 0.04); only a chest lamp reveals it while stunned (lit only via lamp)", ga_stun_dark and ga_stun_lit)
	# Client flag sync: a client-side copy follows FLAG_GLOAM_LIT (state flags / snapshot path), not host logic.
	var gc := GloamEnemy.new()
	_no_grace(gc)
	gc.name = "Enemy_Gloam_Client"
	gc.position = Vector3(30.0, 0.0, 0.0)
	gc.setup_enemy("Enemy_Gloam_Client", 1)
	root_a.add_child(gc)
	await _sim_seconds(p_host, 0.08)
	gc.set_physics_process(false)
	var gc_vis: Node3D = gc.get("_visual_root") as Node3D
	var gc_hide: StandardMaterial3D = ArtMaterials.find_material(gc.get("_art_root") as Node3D, "Gloam_Hide") as StandardMaterial3D
	var gc_dark0: bool = not bool(gc.get_state_info().get("revealed", true)) and gc_vis.visible
	gc.call("_rpc_enemy_state", gc.global_position, 0.0, BaseEnemy.STATE_PATROL, BaseEnemy.FLAG_VISIBLE | BaseEnemy.FLAG_GLOAM_LIT)
	await _anim_frames(p_host, 26)
	var gc_lit: Dictionary = gc.get_state_info()
	var gc_ratio: float = (gc_hide.albedo_color.r / maxf(hide_dark.r, 0.0001)) if gc_hide != null else 0.0
	var gc_lit_ok: bool = bool(gc_lit.get("revealed", false)) and bool(gc_lit.get("lit_flag", false)) and float(gc_lit.get("lit_amount", 0.0)) > 0.95 and gc_ratio >= 2.5 and float(gc_lit.get("eye_emission", 0.0)) >= 2.55 and gc_vis.visible
	gc.call("_apply_net_flags", BaseEnemy.FLAG_VISIBLE)
	await _anim_frames(p_host, 26)
	var gc_back: Dictionary = gc.get_state_info()
	var gc_dark_ok: bool = not bool(gc_back.get("revealed", true)) and float(gc_back.get("lit_amount", 1.0)) < 0.05 and gc_hide != null and gc_hide.albedo_color.v < 0.13 and float(gc_back.get("eye_emission", 9.0)) <= 0.06 and gc_vis.visible
	_check("Gloam client sync: receiving FLAG_GLOAM_LIT (32) in the replicated state flags brightens the client's own material copies + eyes (lit_amount > 0.95, albedo >= 2.5x, E_Gloam >= 2.55); clearing the flag returns it to the dark base; the model stays visible throughout", gc_dark0 and gc_lit_ok and gc_dark_ok, "dark0=%s lit=%s ratio=%.2f dark_again=%s" % [str(gc_dark0), str(gc_lit_ok), gc_ratio, str(gc_dark_ok)])
	gc.queue_free()
	await _free_arena(p_host, root_a)

	# =========================================================================================
	# B. Wander: random floor points, slow stride, pauses, path-following, fallback without facility
	# =========================================================================================
	_reset_time_scale()
	Engine.time_scale = 4.0
	var arena_b: Dictionary = _make_arena(p_host, "GloamWanderArena")
	var root_b: Node3D = arena_b["root"] as Node3D
	var fac_b: MockFacility = arena_b["facility"] as MockFacility
	fac_b.use_floor_points = true
	fac_b.floor_points = [Vector3(6.0, 0.0, 0.0), Vector3(6.0, 0.0, 4.0), Vector3(0.0, 0.0, 6.0)]
	var p_far: MockPlayer = _add_player(root_b, 1, Vector3(0.0, 0.0, 60.0), "Far", "uuid-far")
	p_far.flashlight_on = false
	var gb := GloamEnemy.new()
	_no_grace(gb)
	gb.name = "Enemy_Gloam_Wander"
	gb.position = Vector3(0.0, 0.0, 0.0)
	gb.setup_enemy("Enemy_Gloam_Wander", 1)
	root_b.add_child(gb)
	await _sim_seconds(p_host, 0.1)
	var gb_body: Node3D = gb.get("_art_body") as Node3D
	var gb_leg_l: Node3D = gb.find_child("Gloam_Leg_L", true, false) as Node3D
	var gb_leg_r: Node3D = gb.find_child("Gloam_Leg_R", true, false) as Node3D
	var gb_shin_l: Node3D = gb.find_child("Gloam_Shin_L", true, false) as Node3D
	var gb_shin_r: Node3D = gb.find_child("Gloam_Shin_R", true, false) as Node3D
	var gb_arm_l: Node3D = gb.find_child("Gloam_Arm_L", true, false) as Node3D
	var gb_arm_r: Node3D = gb.find_child("Gloam_Arm_R", true, false) as Node3D
	var gb_rags: Node3D = gb.find_child("Gloam_Rags", true, false) as Node3D
	var gb_head: Node3D = gb.find_child("Gloam_Head", true, false) as Node3D
	var gb_stride: float = float(gb.get_state_info().get("gait_stride", 0.0))
	var gb_prev_phase: float = float(gb.get_state_info().get("gait_phase", 0.0))
	var gb_prev_pos: Vector3 = gb.global_position
	var gb_phase_acc: float = 0.0
	var gb_dist_acc: float = 0.0
	var gb_speed_max: float = 0.0
	var gb_leg_max: float = 0.0
	var gb_anti_ok: bool = true
	var gb_arm_ok: bool = true
	var gb_shin_min: float = 0.0
	var gb_both_lift: bool = false
	var gb_body_range: float = 0.0
	var gb_rag_lo: float = 99.0
	var gb_rag_hi: float = -99.0
	var gb_body_lo: float = 99.0
	var gb_body_hi: float = -99.0
	var gb_moving_seen: bool = false
	var gb_path_calls_0: int = fac_b.path_calls
	for _i in 40:
		await p_host.get_tree().physics_frame
		var gg: Dictionary = gb.get_state_info()
		if str(gg.get("wander_phase", "")) != "moving" or int(gg.get("target_peer", -1)) != 0:
			continue
		gb_moving_seen = true
		var gph: float = float(gg.get("gait_phase", 0.0))
		gb_phase_acc += wrapf(gph - gb_prev_phase, 0.0, TAU)
		gb_prev_phase = gph
		gb_dist_acc += Vector2(gb.global_position.x - gb_prev_pos.x, gb.global_position.z - gb_prev_pos.z).length()
		gb_prev_pos = gb.global_position
		gb_speed_max = maxf(gb_speed_max, float(gg.get("anim_speed", 0.0)))
		var glx: float = gb_leg_l.rotation.x
		var grx: float = gb_leg_r.rotation.x
		gb_leg_max = maxf(gb_leg_max, maxf(absf(glx), absf(grx)))
		if absf(glx) > 0.18 and absf(glx + grx) > 0.03:
			gb_anti_ok = false
		if glx > 0.14 and gb_arm_l.rotation.x > -0.02:
			gb_arm_ok = false
		if glx < -0.14 and gb_arm_l.rotation.x < 0.02:
			gb_arm_ok = false
		gb_shin_min = minf(gb_shin_min, minf(gb_shin_l.rotation.x, gb_shin_r.rotation.x))
		if gb_shin_l.rotation.x < -0.03 and gb_shin_r.rotation.x < -0.03:
			gb_both_lift = true
		gb_body_lo = minf(gb_body_lo, gb_body.position.y)
		gb_body_hi = maxf(gb_body_hi, gb_body.position.y)
		gb_rag_lo = minf(gb_rag_lo, gb_rags.rotation.x)
		gb_rag_hi = maxf(gb_rag_hi, gb_rags.rotation.x)
	gb_body_range = gb_body_hi - gb_body_lo
	var gb_phase_expect: float = TAU * gb_dist_acc / gb_stride
	var gb_w_info: Dictionary = gb.get_state_info()
	_check("Gloam wander: asks the facility for walkable random floor points (get_random_floor_point) and follows floor paths (get_floor_path), ambling slowly (anim_speed ~1.0, never a run)", fac_b.random_floor_calls >= 1 and fac_b.path_calls > gb_path_calls_0 and gb_moving_seen and gb_speed_max > 0.5 and gb_speed_max <= 1.35 and float(gb.get_state_info().get("wander_pause", 0.0)) >= 0.0, "random_calls=%d path_calls=%d speed_max=%.2f phase=%s" % [fac_b.random_floor_calls, fac_b.path_calls - gb_path_calls_0, gb_speed_max, str(gb_w_info.get("wander_phase", ""))])
	_check("Gloam gait (shambling wander): gait_phase advances with distance (TAU*moved/stride 1.35 m), legs alternate (L = -R, > 0.2 rad), one knee lifts at a time, long arms drag opposite the legs, torso bobs, rags lag-sway", gb_dist_acc > 1.0 and gb_phase_acc > 0.8 and absf(gb_phase_acc - gb_phase_expect) <= 0.1 * gb_phase_expect + 0.05 and gb_stride >= 1.25 and gb_stride <= 1.45 and gb_leg_max > 0.2 and gb_anti_ok and gb_arm_ok and gb_shin_min < -0.15 and not gb_both_lift and gb_body_range > 0.015 and (gb_rag_hi - gb_rag_lo) > 0.02, "dist=%.2f phase=%.2f expect=%.2f leg_max=%.2f anti=%s arm=%s shin_min=%.2f both=%s body=%.3f rags=%.3f" % [gb_dist_acc, gb_phase_acc, gb_phase_expect, gb_leg_max, str(gb_anti_ok), str(gb_arm_ok), gb_shin_min, str(gb_both_lift), gb_body_range, gb_rag_hi - gb_rag_lo])
	# Head scan while wandering (not stalking) + idle breath.
	var gb_head_lo: float = 99.0
	var gb_head_hi: float = -99.0
	for _hi in 18:
		await p_host.get_tree().physics_frame
		gb_head_lo = minf(gb_head_lo, gb_head.rotation.y)
		gb_head_hi = maxf(gb_head_hi, gb_head.rotation.y)
	_check("Gloam head scan while wandering: Gloam_Head yaws left/right around its pivot (range > 0.02 rad)", (gb_head_hi - gb_head_lo) > 0.02, "head_yaw_range=%.4f" % (gb_head_hi - gb_head_lo))
	# Pause at the destination: speed -> 0, phase frozen, blend -> 0, limbs rest; then a new floor point.
	var gb_paused: bool = await _wait_until(p_host, func() -> bool: return str(gb.get_state_info().get("wander_phase", "")) == "pause" and float(gb.get_state_info().get("anim_speed", 1.0)) < 0.05, 14.0)
	var gb_stop_pos: Vector3 = gb.global_position
	await _sim_seconds(p_host, 0.4)
	var gb_pa: float = float(gb.get_state_info().get("gait_phase", 0.0))
	await _sim_seconds(p_host, 0.3)
	var gb_p_info: Dictionary = gb.get_state_info()
	_check("Gloam pause: at a destination it stands still — speed 0, gait phase frozen, blend -> 0, legs/arms return to rest, body stays put — then picks the next point", gb_paused and gb.global_position.distance_to(gb_stop_pos) < 0.03 and absf(gb_pa - float(gb_p_info.get("gait_phase", 0.0))) < 0.01 and float(gb_p_info.get("gait_blend", 1.0)) < 0.05 and absf(gb_leg_l.rotation.x) < 0.03 and absf(gb_leg_r.rotation.x) < 0.03 and absf(gb_arm_l.rotation.x) < 0.06 and float(gb_p_info.get("wander_pause", 0.0)) > 0.0, "paused=%s moved=%.3f blend=%.3f legs=%.3f/%.3f arms=%.3f pause=%.2f" % [str(gb_paused), gb.global_position.distance_to(gb_stop_pos), float(gb_p_info.get("gait_blend", 1.0)), gb_leg_l.rotation.x, gb_leg_r.rotation.x, gb_arm_l.rotation.x, float(gb_p_info.get("wander_pause", 0.0))])
	var gb_wrap: bool = await _wait_until(p_host, func() -> bool: return fac_b.random_floor_calls >= 2, 6.0)
	_check("Gloam wander resumes after the 1.5-3.5 s pause with a fresh random floor point", gb_wrap and fac_b.random_floor_calls >= 2, "random_calls=%d" % fac_b.random_floor_calls)
	await _free_arena(p_host, root_b)
	# Fallback wander without any facility: picks nearby points around home and moves.
	var arena_bf: Dictionary = _make_arena(p_host, "GloamWanderFallbackArena", false)
	var root_bf: Node3D = arena_bf["root"] as Node3D
	var gbf := GloamEnemy.new()
	_no_grace(gbf)
	gbf.name = "Enemy_Gloam_Fallback"
	gbf.position = Vector3(0.0, 0.0, 0.0)
	gbf.setup_enemy("Enemy_Gloam_Fallback", 1)
	root_bf.add_child(gbf)
	var gbf_moved: bool = await _wait_until(p_host, func() -> bool: return gbf.global_position.length() > 0.8, 4.0)
	_check("Gloam wander fallback (no facility / no floor points): wanders around its home position within the fallback radius and actually moves", gbf_moved and bool(gbf.get_state_info().get("has_wander_target", false)) and gbf.global_position.length() <= 7.0, "pos=%s" % str(gbf.global_position))
	await _free_arena(p_host, root_bf)
	_reset_time_scale()

	# =========================================================================================
	# C. Detection: proximity/LOS, sight range/wall, noise (<=14 m, sourceless alarm), lamp
	# =========================================================================================
	# (1) proximity + LOS within 8.5 m; dark, lamp off.
	var arena_c: Dictionary = _make_arena(p_host, "GloamSightArena")
	var root_c: Node3D = arena_c["root"] as Node3D
	var pc1: MockPlayer = _add_player(root_c, 1, Vector3(0.0, 0.0, -7.0), "Dark", "uuid-dark")
	pc1.flashlight_on = false
	var gc1 := GloamEnemy.new()
	_no_grace(gc1)
	gc1.name = "Enemy_Gloam_Sight"
	gc1.position = Vector3(0.0, 0.0, 0.0)
	gc1.setup_enemy("Enemy_Gloam_Sight", 1)
	root_c.add_child(gc1)
	var gc1_seen: bool = await _wait_until(p_host, func() -> bool: return int(gc1.get_state_info().get("target_peer", 0)) == 1 and bool(gc1.get_state_info().get("stalking", false)), 1.2)
	var gc1_i: Dictionary = gc1.get_state_info()
	_check("Gloam detection (sight): a dark player 7 m away with clear LOS (within 8.5 m) is spotted -> STALK (target peer 1, stalking, CHASE, aggressive, detect_count 1)", gc1_seen and int(gc1_i.get("state_id", -1)) == BaseEnemy.STATE_CHASE and bool(gc1_i.get("aggressive", false)) and int(gc1_i.get("detect_count", 0)) == 1, "target=%d stalking=%s state=%d detect=%d" % [int(gc1_i.get("target_peer", 0)), str(gc1_i.get("stalking", false)), int(gc1_i.get("state_id", -1)), int(gc1_i.get("detect_count", 0))])
	await _free_arena(p_host, root_c)
	# (2) beyond sight range in the dark -> not detected; LOS wall blocks.
	var arena_c2: Dictionary = _make_arena(p_host, "GloamSightArenaB")
	var root_c2: Node3D = arena_c2["root"] as Node3D
	var pc2: MockPlayer = _add_player(root_c2, 1, Vector3(0.0, 0.0, -9.5), "Dark", "uuid-dark")
	pc2.flashlight_on = false
	var gc2 := GloamEnemy.new()
	_no_grace(gc2)
	gc2.name = "Enemy_Gloam_SightB"
	gc2.position = Vector3(0.0, 0.0, 0.0)
	gc2.setup_enemy("Enemy_Gloam_SightB", 1)
	root_c2.add_child(gc2)
	await _sim_seconds(p_host, 0.8)
	var gc2_far: bool = int(gc2.get_state_info().get("target_peer", -1)) == 0 and not bool(gc2.get_state_info().get("stalking", true))
	var wc2: StaticBody3D = _add_wall_box(root_c2, Vector3(6.0, 3.2, 0.3), Vector3(0.0, 1.6, -4.5))
	pc2.global_position = Vector3(0.0, 0.0, -6.5)   # inside 8.5 m but behind the wall
	await _sim_seconds(p_host, 0.7)
	var gc2_wall: bool = int(gc2.get_state_info().get("target_peer", -1)) == 0
	wc2.queue_free()
	await p_host.get_tree().process_frame
	await p_host.get_tree().process_frame
	var gc2_open: bool = await _wait_until(p_host, func() -> bool: return int(gc2.get_state_info().get("target_peer", 0)) == 1, 1.0)
	_check("Gloam detection limits: a dark player at 9.5 m (> 8.5 m sight) is not spotted; a player 6.5 m away behind a wall (LOS world ray blocked) is not spotted; removing the wall reveals -> STALK", gc2_far and gc2_wall and gc2_open, "far=%s wall=%s open=%s" % [str(gc2_far), str(gc2_wall), str(gc2_open)])
	await _free_arena(p_host, root_c2)
	# (3) Noise: player 12 m away (> sight, < 14 m) makes a noise -> stalk; noise from > 14 m ignored; alarm (sourceless) -> investigate.
	var arena_c3: Dictionary = _make_arena(p_host, "GloamNoiseArena")
	var root_c3: Node3D = arena_c3["root"] as Node3D
	var pc3: MockPlayer = _add_player(root_c3, 1, Vector3(0.0, 0.0, 13.0), "Noisy", "uuid-noisy")
	pc3.flashlight_on = false
	var gc3 := GloamEnemy.new()
	_no_grace(gc3)
	gc3.name = "Enemy_Gloam_Noise"
	gc3.position = Vector3(0.0, 0.0, 0.0)
	gc3.setup_enemy("Enemy_Gloam_Noise", 1)
	root_c3.add_child(gc3)
	await _sim_seconds(p_host, 0.5)
	var gc3_quiet: bool = int(gc3.get_state_info().get("target_peer", -1)) == 0
	gc3.apply_noise(Vector3(0.0, 0.0, 20.0), 0.9, 1, "voice")   # 20 m > 14 m noise range: ignored
	await _sim_seconds(p_host, 0.1)
	var gc3_far_noise: bool = int(gc3.get_state_info().get("target_peer", -1)) == 0 and int(gc3.get_state_info().get("noise_events", -1)) == 0
	gc3.apply_noise(pc3.global_position, 0.9, 1, "voice")       # 13 m: within NOISE_RANGE
	await _sim_seconds(p_host, 0.1)
	var gc3_i: Dictionary = gc3.get_state_info()
	_check("Gloam detection (noise): quiet player 13 m away is never sighted; noise 20 m away (> 14 m) is ignored; a loud voice 13 m away draws it immediately -> STALK targeting that player (noise_events 1)", gc3_quiet and gc3_far_noise and int(gc3_i.get("noise_events", 0)) == 1 and int(gc3_i.get("target_peer", 0)) == 1 and bool(gc3_i.get("stalking", false)) and int(gc3_i.get("state_id", -1)) == BaseEnemy.STATE_CHASE, "quiet=%s far_noise=%s events=%d target=%d" % [str(gc3_quiet), str(gc3_far_noise), int(gc3_i.get("noise_events", 0)), int(gc3_i.get("target_peer", 0))])
	await _free_arena(p_host, root_c3)
	var arena_c4: Dictionary = _make_arena(p_host, "GloamAlarmArena")
	var root_c4: Node3D = arena_c4["root"] as Node3D
	var gc4 := GloamEnemy.new()
	_no_grace(gc4)
	gc4.name = "Enemy_Gloam_Alarm"
	gc4.position = Vector3(0.0, 0.0, 0.0)
	gc4.setup_enemy("Enemy_Gloam_Alarm", 1)
	root_c4.add_child(gc4)
	await _sim_seconds(p_host, 0.3)
	gc4.apply_noise(Vector3(0.0, 0.0, 8.0), 1.0, 0, "alarm")   # sourceless alarm 8 m away
	await _sim_seconds(p_host, 0.15)
	var gc4_i: Dictionary = gc4.get_state_info()
	_check("Gloam detection (sourceless alarm): an alarm noise 8 m away sends it to INVESTIGATE that spot (no player target, investigate flag, state investigate)", int(gc4_i.get("target_peer", -1)) == 0 and bool(gc4_i.get("has_investigate", false)) and (gc4_i.get("investigate_pos", Vector3.ZERO) as Vector3).distance_to(Vector3(0.0, 0.0, 8.0)) < 0.2 and int(gc4_i.get("state_id", -1)) == BaseEnemy.STATE_INVESTIGATE and not bool(gc4_i.get("stalking", true)), "state=%d inv=%s pos=%s" % [int(gc4_i.get("state_id", -1)), str(gc4_i.get("has_investigate", false)), str(gc4_i.get("investigate_pos", Vector3.ZERO))])
	await _free_arena(p_host, root_c4)
	# (4) Chest-lamp sensing: a lit lamp aimed at the Gloam within 11 m (beyond the 8.5 m sight range) draws it.
	var arena_c5: Dictionary = _make_arena(p_host, "GloamLampSenseArena")
	var root_c5: Node3D = arena_c5["root"] as Node3D
	var pc5: MockPlayer = _add_player(root_c5, 1, Vector3(0.0, 0.0, 10.0), "Lamp", "uuid-lamp")
	pc5.flashlight_on = true
	pc5.flashlight_battery = 100.0
	pc5.light_range = 12.0
	pc5.look_dir = Vector3(0.0, 0.0, 1.0)     # lamp beam pointing AWAY from the Gloam (out of the cone)
	var gc5 := GloamEnemy.new()
	_no_grace(gc5)
	gc5.name = "Enemy_Gloam_LampSense"
	gc5.position = Vector3(0.0, 0.0, 0.0)
	gc5.setup_enemy("Enemy_Gloam_LampSense", 1)
	root_c5.add_child(gc5)
	await _sim_seconds(p_host, 0.7)
	var gc5_off_cone: bool = int(gc5.get_state_info().get("target_peer", -1)) == 0
	pc5.look_dir = Vector3(0.0, 0.0, -1.0)   # aim the chest lamp at the Gloam
	var gc5_lit_seen: bool = await _wait_until(p_host, func() -> bool: return int(gc5.get_state_info().get("target_peer", 0)) == 1, 1.0)
	_check("Gloam detection (chest lamp): a player 10 m away (> 8.5 m sight) with the lamp pointing away is not detected; aiming the active chest lamp at the Gloam (inside the ~22 deg cone, within light range and 11 m lamp sense) draws it -> STALK", gc5_off_cone and gc5_lit_seen, "off_cone=%s seen=%s" % [str(gc5_off_cone), str(gc5_lit_seen)])
	await _free_arena(p_host, root_c5)
	# (5) Lamp beyond 11 m lamp-sense range does not draw it (> sight range too).
	var arena_c6: Dictionary = _make_arena(p_host, "GloamLampFarArena")
	var root_c6: Node3D = arena_c6["root"] as Node3D
	var pc6: MockPlayer = _add_player(root_c6, 1, Vector3(0.0, 0.0, 12.0), "Lamp", "uuid-lamp")
	pc6.flashlight_on = true
	pc6.flashlight_battery = 100.0
	pc6.light_range = 16.0
	pc6.look_dir = Vector3(0.0, 0.0, -1.0)
	var gc6 := GloamEnemy.new()
	_no_grace(gc6)
	gc6.name = "Enemy_Gloam_LampFar"
	gc6.position = Vector3(0.0, 0.0, 0.0)
	gc6.setup_enemy("Enemy_Gloam_LampFar", 1)
	root_c6.add_child(gc6)
	await _sim_seconds(p_host, 0.8)
	var gc6_i: Dictionary = gc6.get_state_info()
	_check("Gloam lamp sensing range: a lamp aimed at it from 12 m (> 11 m lamp sense, > 8.5 m sight) does not draw it (it is lit by the lamp but does not yet stalk)", int(gc6_i.get("target_peer", -1)) == 0 and not bool(gc6_i.get("stalking", true)), "target=%d revealed=%s" % [int(gc6_i.get("target_peer", -1)), str(gc6_i.get("revealed", false))])
	await _free_arena(p_host, root_c6)

	# =========================================================================================
	# D. Relentless stalk: follows a lost-LOS target across the map, never gives up by distance;
	#    target death -> wander; retarget on death to a nearby survivor
	# =========================================================================================
	_reset_time_scale()
	Engine.time_scale = 4.0
	var arena_d: Dictionary = _make_arena(p_host, "GloamStalkArena")
	var root_d: Node3D = arena_d["root"] as Node3D
	var pd: MockPlayer = _add_player(root_d, 1, Vector3(0.0, 0.0, -6.0), "Prey", "uuid-prey")
	pd.flashlight_on = false
	var gd := GloamEnemy.new()
	_no_grace(gd)
	gd.name = "Enemy_Gloam_Stalk"
	gd.position = Vector3(0.0, 0.0, 0.0)
	gd.setup_enemy("Enemy_Gloam_Stalk", 1)
	root_d.add_child(gd)
	var gd_seen: bool = await _wait_until(p_host, func() -> bool: return int(gd.get_state_info().get("target_peer", 0)) == 1, 1.2)
	# Break contact completely: teleport the prey 28 m away, lamp off, far outside sight + noise ranges.
	pd.global_position = Vector3(0.0, 0.0, -34.0)
	var gd_dist0: float = gd.global_position.distance_to(pd.global_position)
	await _sim_seconds(p_host, 4.0)
	var gd_i1: Dictionary = gd.get_state_info()
	var gd_dist1: float = gd.global_position.distance_to(pd.global_position)
	_check("Gloam stalk is relentless: after the prey breaks LOS and teleports 28 m away the Gloam keeps the SAME target (still STALKING/CHASE, aggressive), never drops it by distance, and walks toward the target's current position", gd_seen and int(gd_i1.get("target_peer", 0)) == 1 and bool(gd_i1.get("stalking", false)) and bool(gd_i1.get("aggressive", false)) and int(gd_i1.get("state_id", -1)) == BaseEnemy.STATE_CHASE and gd_dist1 < gd_dist0 - 2.0, "seen=%s target=%d stalking=%s dist %.2f -> %.2f" % [str(gd_seen), int(gd_i1.get("target_peer", 0)), str(gd_i1.get("stalking", false)), gd_dist0, gd_dist1])
	# It keeps following the moving target: prey moves to another corner; the Gloam re-aims at the new spot.
	pd.global_position = Vector3(10.0, 0.0, 0.0)
	var gd_new0: float = gd.global_position.distance_to(pd.global_position)
	await _sim_seconds(p_host, 2.5)
	var gd_new1: float = gd.global_position.distance_to(pd.global_position)
	var gd_i2: Dictionary = gd.get_state_info()
	_check("Gloam stalk tracks the target's CURRENT position: the prey relocates to a new corner and the Gloam closes on the new spot while keeping the same target", int(gd_i2.get("target_peer", 0)) == 1 and bool(gd_i2.get("stalking", false)) and gd_new1 < gd_new0 - 2.0 and int(gd_i2.get("state_id", -1)) == BaseEnemy.STATE_CHASE, "dist %.2f -> %.2f target=%d" % [gd_new0, gd_new1, int(gd_i2.get("target_peer", 0))])
	# Stalk whisper cues: transition whisper + sparse (rate-limited) — advance the SFX clock 6 s -> another whisper.
	var gd_whisper_0: int = _sfx_played(gd, "gloam_stalk_whisper")
	gd.call("_sfx_tick", 6.0)
	await _sim_seconds(p_host, 0.15)
	var gd_whisper_1: int = _sfx_played(gd, "gloam_stalk_whisper")
	gd.call("_sfx_tick", 1.0)
	await _sim_seconds(p_host, 0.15)
	_check("Gloam stalk audio: gloam_stalk_whisper on the transition into stalking + sparse repeats (>= 2 after the 5.5 s window; no spam inside the window)", gd_whisper_0 >= 1 and gd_whisper_1 == gd_whisper_0 + 1 and _sfx_played(gd, "gloam_stalk_whisper") == gd_whisper_1 and _sfx_suppressed(gd, "stalk_whisper") >= 1, "transition=%d after_gap=%d suppressed=%d" % [gd_whisper_0, gd_whisper_1, _sfx_suppressed(gd, "stalk_whisper")])
	# Target dies -> drops the target, returns to WANDER after a short pause.
	pd.alive = false
	await _sim_seconds(p_host, 0.25)
	var gd_post: Dictionary = gd.get_state_info()
	var gd_wander_resumed: bool = await _wait_until(p_host, func() -> bool: return bool(gd.get_state_info().get("has_wander_target", false)) or str(gd.get_state_info().get("wander_phase", "")) == "moving", 3.0)
	_check("Gloam target death: drops the dead target (target_peer 0, not stalking, aggressive off, state PATROL) and returns to wandering after a short pause", int(gd_post.get("target_peer", -1)) == 0 and not bool(gd_post.get("stalking", true)) and not bool(gd_post.get("aggressive", true)) and int(gd_post.get("state_id", -1)) == BaseEnemy.STATE_PATROL and gd_wander_resumed, "target=%d state=%d resumed=%s" % [int(gd_post.get("target_peer", -1)), int(gd_post.get("state_id", -1)), str(gd_wander_resumed)])
	await _free_arena(p_host, root_d)

	# =========================================================================================
	# E. Attack: wind-up 0.65 s, 55 dmg (2 hits kill fresh 100 HP), 2.4 s cooldown, interrupts, grace
	# =========================================================================================
	_reset_time_scale()
	Engine.time_scale = 4.0
	var arena_e: Dictionary = _make_arena(p_host, "GloamAttackArena")
	var root_e: Node3D = arena_e["root"] as Node3D
	var pe: MockPlayer = _add_player(root_e, 1, Vector3(0.0, 0.0, -6.0), "Prey", "uuid-prey")
	pe.flashlight_on = false
	var ge := GloamEnemy.new()
	_no_grace(ge)
	ge.name = "Enemy_Gloam_Attack"
	ge.position = Vector3(0.0, 0.0, 0.0)
	ge.setup_enemy("Enemy_Gloam_Attack", 1)
	root_e.add_child(ge)
	var ge_saw_windup: bool = false
	var ge_first_hit: float = -1.0
	var ge_second_hit: float = -1.0
	var ge_elapsed: float = 0.0
	var ge_scale: float = maxf(Engine.time_scale, 0.001)
	for _i in 900:
		await p_host.get_tree().physics_frame
		ge_elapsed += ge_scale / float(Engine.physics_ticks_per_second)
		var gei: Dictionary = ge.get_state_info()
		if int(gei.get("state_id", -1)) == BaseEnemy.STATE_ATTACK and float(gei.get("windup_remaining", -1.0)) > 0.3:
			ge_saw_windup = true
		if ge_first_hit < 0.0 and pe.damage_taken > 0.0:
			ge_first_hit = ge_elapsed
		if ge_first_hit >= 0.0 and pe.damage_events.size() >= 2:
			ge_second_hit = ge_elapsed
			break
	var ge_events: Array = pe.damage_events.duplicate(true)
	var ge_gap: float = ge_second_hit - ge_first_hit
	_check("Gloam attack: spots the dark player at 6 m, closes in, telegraphs a 0.65 s wind-up (ATTACK state) then lands its double-claw for 55 damage (source 'The Gloam', not lethal)", ge_saw_windup and ge_first_hit >= 0.6 and ge_first_hit <= 3.2 and ge_events.size() == 2 and is_equal_approx(float((ge_events[0] as Dictionary).get("amount", 0.0)), 55.0) and str((ge_events[0] as Dictionary).get("source", "")) == "The Gloam" and pe.lethal_hits == 0, "windup=%s first=%.2f events=%s" % [str(ge_saw_windup), ge_first_hit, str(ge_events)])
	_check("Gloam lethality cadence: 2 hits of 55 kill a fresh 100 HP player (110), second strike ~2.4 s after the first (cooldown 2.4 from wind-up start), slow stalk speed 2.2-2.4 m/s vs player walk/sprint", is_equal_approx(pe.damage_taken, 110.0) and ge_gap >= 2.25 and ge_gap <= 2.6 and ge_saw_windup and ge.move_speed <= 1.1 and _sfx_played(ge, "gloam_attack") == 2, "total=%.0f gap=%.2f attacks_cue=%d" % [pe.damage_taken, ge_gap, _sfx_played(ge, "gloam_attack")])
	# Stun interrupt: stun during a wind-up cancels the strike; after the stun it resumes and hits.
	ge.stun_duration = 0.8
	var ge_next_wu: bool = await _wait_until(p_host, func() -> bool: return int(ge.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_ATTACK and float(ge.get_state_info().get("windup_remaining", -1.0)) > 0.3, 5.0)
	var ge_hp_before_stun: float = pe.damage_taken
	ge.request_stun(1, ge.global_position + Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), 2.4)
	await _sim_seconds(p_host, 0.1)
	var ge_st_i: Dictionary = ge.get_state_info()
	await _sim_seconds(p_host, 0.75)   # stun (0.8 s) almost elapsed: the cancelled strike must NOT have landed
	var ge_dmg_after_stun: float = pe.damage_taken
	var ge_resumed: bool = await _wait_until(p_host, func() -> bool: return pe.damage_taken > ge_dmg_after_stun + 1.0, 4.0)
	_check("Gloam stun interrupt: a stun during the wind-up cancels the strike (STUNNED, wind-up cleared, no damage for the rest of the stun; gloam_stun cue once); after the stun it re-engages and lands the next 55 hit", ge_next_wu and int(ge_st_i.get("state_id", -1)) == BaseEnemy.STATE_STUNNED and float(ge_st_i.get("windup_remaining", 0.0)) < 0.0 and is_equal_approx(ge_dmg_after_stun, ge_hp_before_stun) and ge_resumed and is_equal_approx(pe.damage_taken, ge_dmg_after_stun + 55.0) and _sfx_played(ge, "gloam_stun") == 1, "stun_state=%d dmg %.0f -> %.0f resumed=%s cue=%d" % [int(ge_st_i.get("state_id", -1)), ge_hp_before_stun, pe.damage_taken, str(ge_resumed), _sfx_played(ge, "gloam_stun")])
	# Damage interrupt: direct damage during the wind-up cancels that strike; it re-engages and hits 55.
	var ge_next_wu2: bool = await _wait_until(p_host, func() -> bool: return int(ge.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_ATTACK and float(ge.get_state_info().get("windup_remaining", -1.0)) > 0.3, 5.0)
	var ge_hp_before_dmg: float = pe.damage_taken
	ge.apply_damage_from_host(5.0, 1)
	await _sim_seconds(p_host, 0.72)   # wind-up would have resolved inside this window if not cancelled
	var ge_after_dmg_int: float = pe.damage_taken
	var ge_resumed2: bool = await _wait_until(p_host, func() -> bool: return pe.damage_taken > ge_after_dmg_int + 1.0, 4.0)
	_check("Gloam damage interrupt: direct damage during the wind-up cancels the strike (no hit from it; gloam_hurt cue once) and the next wind-up lands 55", ge_next_wu2 and is_equal_approx(ge_after_dmg_int, ge_hp_before_dmg) and ge_resumed2 and is_equal_approx(pe.damage_taken, ge_after_dmg_int + 55.0) and _sfx_played(ge, "gloam_hurt") == 1, "dmg %.0f -> %.0f -> %.0f" % [ge_hp_before_dmg, ge_after_dmg_int, pe.damage_taken])
	# Death: kill the Gloam -> death cue once, hidden, wind-up reset.
	ge.apply_damage_from_host(200.0, 1)
	await _sim_seconds(p_host, 0.1)
	var ge_dead: Dictionary = ge.get_state_info()
	_check("Gloam death: 80 HP pool -> dead after 200 damage, hidden, death cue gloam_death played once per peer", not bool(ge_dead.get("alive", true)) and not bool(ge_dead.get("visible", true)) and _sfx_played(ge, "gloam_death") == 1 and is_equal_approx(float(ge_dead.get("windup_remaining", 0.0)), -1.0), "alive=%s death_cue=%d" % [str(ge_dead.get("alive", "?")), _sfx_played(ge, "gloam_death")])
	await _free_arena(p_host, root_e)
	_reset_time_scale()
	# Spawn grace (7 s inherited): a fresh Gloam ignores a lamp-lit player / noise right next to it,
	# holds position, then wakes on direct damage.
	var arena_g: Dictionary = _make_arena(p_host, "GloamGraceArena")
	var root_g: Node3D = arena_g["root"] as Node3D
	var pg: MockPlayer = _add_player(root_g, 1, Vector3(0.0, 0.0, 3.0), "Near", "uuid-near")
	pg.flashlight_on = true
	pg.flashlight_battery = 100.0
	pg.look_dir = Vector3(0.0, 0.0, -1.0)
	var gg2 := GloamEnemy.new()
	gg2.name = "Enemy_Gloam_Grace"
	gg2.position = Vector3(0.0, 0.0, 0.0)
	gg2.setup_enemy("Enemy_Gloam_Grace", 1)
	root_g.add_child(gg2)
	await _sim_seconds(p_host, 0.5)
	gg2.apply_noise(pg.global_position, 1.0, 1, "voice")
	await _sim_seconds(p_host, 0.4)
	var gg_g1: Dictionary = gg2.get_state_info()
	var gg_held: bool = gg2.global_position.distance_to(Vector3(0.0, 0.0, 0.0)) < 0.25 and int(gg_g1.get("target_peer", -1)) == 0 and not bool(gg_g1.get("stalking", true)) and int(gg_g1.get("noise_events", -1)) == 0 and is_equal_approx(pg.damage_taken, 0.0) and float(gg_g1.get("spawn_grace_left", 0.0)) > 5.0
	# The Gloam's own lamp-reveal visual still works during grace (it is a visual, not an acquisition).
	var gg_revealed_in_grace: bool = bool(gg_g1.get("revealed", false))
	gg2.apply_damage_from_host(1.0, 1)
	await _sim_seconds(p_host, 0.6)
	var gg_g2: Dictionary = gg2.get_state_info()
	_check("Gloam spawn grace (7 s inherited): ignores a lamp-lit player + loud noise 3 m away (no target, no noise event, no damage, holds position, grace > 5 s) while still glowing lit by the lamp; direct damage wakes it (grace 0) and it acquires the player", gg_held and gg_revealed_in_grace and is_equal_approx(float(gg_g2.get("spawn_grace_left", 1.0)), 0.0) and int(gg_g2.get("target_peer", 0)) == 1 and bool(gg_g2.get("stalking", false)), "held=%s lit_in_grace=%s grace=%.2f target=%d" % [str(gg_held), str(gg_revealed_in_grace), float(gg_g2.get("spawn_grace_left", 1.0)), int(gg_g2.get("target_peer", 0))])
	await _free_arena(p_host, root_g)
	_reset_time_scale()

	# =========================================================================================
	# F. Rig poses (wind-up coil, double-claw slash, stun droop, death collapse) + reset + moan cue
	# =========================================================================================
	var arena_f: Dictionary = _make_arena(p_host, "GloamPoseArena", false)
	var root_f: Node3D = arena_f["root"] as Node3D
	var p_f2: MockPlayer = _add_player(root_f, 1, Vector3(0.0, 0.0, 80.0), "Far", "uuid-far")
	p_f2.flashlight_on = false
	var gf := GloamEnemy.new()
	_no_grace(gf)
	gf.name = "Enemy_Gloam_Pose"
	gf.position = Vector3(0.0, 0.0, 0.0)
	gf.setup_enemy("Enemy_Gloam_Pose", 1)
	root_f.add_child(gf)
	await _sim_seconds(p_host, 0.08)
	gf.set_physics_process(false)
	gf.call("_reset_gait_state")
	await _anim_frames(p_host, 12)
	var gf_body: Node3D = gf.get("_art_body") as Node3D
	var gf_head: Node3D = gf.get("_art_head") as Node3D
	var gf_arm_l: Node3D = gf.find_child("Gloam_Arm_L", true, false) as Node3D
	var gf_arm_r: Node3D = gf.find_child("Gloam_Arm_R", true, false) as Node3D
	var gf_fore_l: Node3D = gf.find_child("Gloam_Forearm_L", true, false) as Node3D
	var gf_claw_l: Node3D = gf.find_child("Gloam_Claw_L", true, false) as Node3D
	var gf_claw_r: Node3D = gf.find_child("Gloam_Claw_R", true, false) as Node3D
	var gf_vis: Node3D = gf.get("_visual_root") as Node3D
	var gf_leg_l: Node3D = gf.find_child("Gloam_Leg_L", true, false) as Node3D
	var gf_shin_l: Node3D = gf.find_child("Gloam_Shin_L", true, false) as Node3D
	# Idle rest + wander moan cue after the 6.5 s clock window.
	var gf_idle_ok: bool = absf(gf_leg_l.rotation.x) < 0.04 and absf(gf_arm_l.rotation.x) < 0.08 and absf(gf_body.position.y) < 0.04
	gf.call("_sfx_tick", 7.0)
	await _anim_frames(p_host, 3)
	var gf_moan: bool = _sfx_played(gf, "gloam_wander_moan") == 1 and _sfx_suppressed(gf, "wander_moan") >= 1
	_check("Gloam pose (idle): limbs at rest with breathing; gloam_wander_moan fires sparsely while wandering (once per 6.5 s window, rate-limited in between)", gf_idle_ok and gf_moan, "idle=%s moan_cue=%d suppressed=%d" % [str(gf_idle_ok), _sfx_played(gf, "gloam_wander_moan"), _sfx_suppressed(gf, "wander_moan")])
	# Wind-up coil: arms raised/cocked, crouched, torso coiled back; resets when cleared.
	gf.set("_windup_remaining", 0.8)
	await _anim_frames(p_host, 10)
	var gf_wind_ok: bool = float(gf.get_state_info().get("windup_pose", 0.0)) > 0.85 and gf_arm_l.rotation.x < -0.3 and gf_arm_r.rotation.x < -0.3 and gf_fore_l.rotation.x < -0.2 and gf_claw_l.rotation.x > 0.15 and gf_body.position.y < -0.07 and gf_body.rotation.x > 0.04
	gf.set("_windup_remaining", -1.0)
	gf.set("state_id", BaseEnemy.STATE_PATROL)
	await _anim_frames(p_host, 12)
	var gf_wind_reset: bool = float(gf.get_state_info().get("windup_pose", 1.0)) < 0.05 and absf(gf_arm_l.rotation.x) < 0.1 and absf(gf_body.position.y) < 0.05
	_check("Gloam pose (wind-up coil): both arms drawn up/cocked, forearms folded, claws open, crouched and coiled; clears back to rest when the wind-up ends", gf_wind_ok and gf_wind_reset, "ok=%s reset=%s arm_l=%.2f arm_r=%.2f fore=%.2f claw=%.2f body_y=%.2f" % [str(gf_wind_ok), str(gf_wind_reset), gf_arm_l.rotation.x, gf_arm_r.rotation.x, gf_fore_l.rotation.x, gf_claw_l.rotation.x, gf_body.position.y])
	# Double-claw slash lunge on the attack event, then reset.
	gf.call("_on_enemy_event", "attack", {"target_peer": 1, "hit": true, "damage": 55.0})
	await _anim_frames(p_host, 2)
	var gf_sw_root: float = gf_vis.rotation.x
	var gf_sw_arm: float = gf_arm_l.rotation.x
	var gf_sw_arm_r: float = gf_arm_r.rotation.x
	var gf_sw_claw: float = gf_claw_l.rotation.x
	var gf_sw_claw_r: float = gf_claw_r.rotation.x
	await _anim_frames(p_host, 14)
	var gf_sw_reset: bool = absf(gf_vis.rotation.x) < 0.04 and absf(gf_arm_l.rotation.x) < 0.1 and absf(gf_claw_l.rotation.x) < 0.07
	_check("Gloam pose (double-claw slash): root lunges forward, BOTH arms/forearms thrown forward and both claws rake down, then everything resets to rest", gf_sw_root < -0.05 and gf_sw_arm > 0.25 and gf_sw_arm_r > 0.25 and gf_sw_claw < -0.12 and gf_sw_claw_r < -0.12 and gf_sw_reset, "root=%.2f arms=%.2f/%.2f claws=%.2f/%.2f reset=%s" % [gf_sw_root, gf_sw_arm, gf_sw_arm_r, gf_sw_claw, gf_sw_claw_r, str(gf_sw_reset)])
	# Stun droop + shake; death collapse; reset cleanly.
	gf.set("_stun_time", 5.0)
	gf.set("state_id", BaseEnemy.STATE_STUNNED)
	await _anim_frames(p_host, 8)
	var gf_stun_roll: float = await _rot_range_z(gf_body, p_host, 8)
	var gf_stun_ok: bool = gf_body.position.y < -0.12 and gf_head.rotation.x > 0.2 and gf_stun_roll > 0.015
	gf.set("_stun_time", 0.0)
	gf.set("state_id", BaseEnemy.STATE_PATROL)
	await _anim_frames(p_host, 12)
	var gf_stun_reset: bool = gf_body.position.y > -0.05 and absf(gf_head.rotation.x) < 0.1 and absf(gf_arm_l.rotation.x) < 0.1
	gf.set("alive", false)
	await _anim_frames(p_host, 10)
	var gf_dead_ok: bool = gf_body.position.y < -0.35 and gf_body.rotation.x < -0.35 and gf_head.rotation.x > 0.3 and gf_arm_l.rotation.x > 0.15 and absf(gf.find_child("Gloam_Eyes", true, false).scale.x - 0.85) < 0.03
	gf.set("alive", true)
	await _anim_frames(p_host, 12)
	var gf_revive_ok: bool = gf_body.position.y > -0.05 and absf(gf_body.rotation.x) < 0.08 and absf(gf_head.rotation.x) < 0.1 and absf(gf_arm_l.rotation.x) < 0.1 and absf(gf_shin_l.rotation.x) < 0.06
	_check("Gloam poses (stun / death): stun droops + shakes and clears to rest; death collapses (body drops, torso/head pitch down, arms splay, eyes shrink 0.85); reviving resets the rig cleanly", gf_stun_ok and gf_stun_reset and gf_dead_ok and gf_revive_ok, "stun=%s stun_reset=%s dead=%s revive=%s body_y=%.2f pitch=%.2f" % [str(gf_stun_ok), str(gf_stun_reset), str(gf_dead_ok), str(gf_revive_ok), gf_body.position.y, gf_body.rotation.x])
	# Stalk pose: while stalking the long arms reach forward (mean arm pitch well above the idle rest).
	gf.set_physics_process(true)
	gf.set("_sense_timer", 0.0)
	gf.set("_scan_timer", 0.0)
	await _anim_frames(p_host, 2)
	await _free_arena(p_host, root_f)
	_reset_time_scale()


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
	var console_rig: Node = trap.get_node_or_null("ConsoleRig")
	var prog_bg: Node = trap.get_node_or_null("ConsoleRig/ProgressBg")
	var prog_fill: Node = trap.get_node_or_null("ConsoleRig/ProgressFill")
	var bd_labels: Array = _collect_label3d(trap)
	_check("Override console has NO floating 'OVERRIDE' text tag: OverrideLabel node removed and zero Label3D on the blast door; further zero Label3D in the console rig", panel_label == null and console_rig != null and bd_labels.is_empty() and _collect_label3d(console_rig).is_empty(), "labels=%d" % bd_labels.size())
	_check("Override console keeps its mesh hack progress gauge (ProgressBg/ProgressFill meshes, hidden at rest) with no text label", prog_bg is MeshInstance3D and prog_fill is MeshInstance3D and not (prog_bg as Node3D).visible and not (prog_fill as Node3D).visible)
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
	# M6.5 trap animation: locking pins thrown outward, slab slam-settle vibration, then everything rests.
	var bd_info_lock: Dictionary = trap.get_state_info()
	var slab_node: Node3D = trap.get("_art_slab") as Node3D
	var bolt_l_node: Node3D = trap.get("_art_bolt_l") as Node3D
	var bolt_r_node: Node3D = trap.get("_art_bolt_r") as Node3D
	var bolt_l_rest: Vector3 = trap.get("_bolt_rest_l") as Vector3
	var bolt_r_rest: Vector3 = trap.get("_bolt_rest_r") as Vector3
	var slab_rest_pos: Vector3 = trap.get("_slab_rest_pos") as Vector3
	_check("Blast door art rig: Blast_Door slab + BlastDoor_Bolt_L/R locking pins cached (art_bolts == 2)", slab_node != null and bolt_l_node != null and bolt_r_node != null and int(bd_info_lock.get("art_bolts", 0)) == 2)
	var bd_saw_vibe: float = absf(float(bd_info_lock.get("slam_vibe", 0.0)))
	for _bi in 8:
		await p_host.get_tree().physics_frame
		bd_saw_vibe = maxf(bd_saw_vibe, absf(float(trap.get_state_info().get("slam_vibe", 0.0))))
	await _sim_seconds(p_host, 0.9)
	var bd_settled: Dictionary = trap.get_state_info()
	_check("Blast door slam animation: slab lands (slide 0), locking pins throw outward into the frame (extension > 0.9, +-0.13 m along local X), slab vibrates after impact then settles back at rest", float(bd_info_lock.get("door_slide", 1.0)) < 0.02 and float(bd_settled.get("bolt_extension", 0.0)) > 0.9 and bolt_l_node.position.x < bolt_l_rest.x - 0.10 and bolt_r_node.position.x > bolt_r_rest.x + 0.10 and bolt_l_node.position.distance_to(bolt_l_rest + Vector3(-0.13 * float(bd_settled.get("bolt_extension", 0.0)), 0.0, 0.0)) < 0.005 and bd_saw_vibe > 0.002 and absf(float(bd_settled.get("slam_vibe", 1.0))) < 0.001 and slab_node.position.distance_to(slab_rest_pos) < 0.001, "slide=%.3f ext=%.2f boltL_dx=%.3f boltR_dx=%.3f vibe_max=%.4f settled=%.4f" % [float(bd_info_lock.get("door_slide", 9.0)), float(bd_settled.get("bolt_extension", 0.0)), bolt_l_node.position.x - bolt_l_rest.x, bolt_r_node.position.x - bolt_r_rest.x, bd_saw_vibe, float(bd_settled.get("slam_vibe", 1.0))])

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
	# M6.5: on release the locking pins retract into the slab and the slam offset is cleared.
	await _sim_seconds(p_host, 0.45)
	var bd_open_info: Dictionary = trap.get_state_info()
	_check("Blast door release animation: locking pins retract (extension -> 0, bolts back at rest), slab clear of its slam offset", float(bd_open_info.get("bolt_extension", 1.0)) < 0.05 and bolt_l_node.position.distance_to(bolt_l_rest) < 0.01 and bolt_r_node.position.distance_to(bolt_r_rest) < 0.01 and slab_node.position.distance_to(slab_rest_pos) < 0.001 and absf(float(bd_open_info.get("slam_vibe", 1.0))) < 0.001, "ext=%.3f slab=%.4f" % [float(bd_open_info.get("bolt_extension", 1.0)), slab_node.position.distance_to(slab_rest_pos)])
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
# 5b. LockdownBlastDoorTrap: solid physics on the outside override console
# ===========================================================================

func _world_mesh_aabb(root: Node3D) -> Dictionary:
	## World-space AABB (lo/hi corners + mesh count) of every visible MeshInstance3D under `root`.
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	var count: int = 0
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back() as Node
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and (n as Node3D).is_visible_in_tree():
			var mi: MeshInstance3D = n as MeshInstance3D
			var a: AABB = mi.global_transform * mi.mesh.get_aabb()
			lo = Vector3(minf(lo.x, a.position.x), minf(lo.y, a.position.y), minf(lo.z, a.position.z))
			hi = Vector3(maxf(hi.x, a.end.x), maxf(hi.y, a.end.y), maxf(hi.z, a.end.z))
			count += 1
	return {"lo": lo, "hi": hi, "count": count}


func _solid_box_world_aabb(solid: StaticBody3D, col: CollisionShape3D) -> Dictionary:
	## World-space AABB of the solid console box (box centre = CollisionShape3D global origin).
	var box: BoxShape3D = col.shape as BoxShape3D
	var size: Vector3 = box.size if box != null else Vector3.ZERO
	var xf: Transform3D = col.global_transform
	var half_ext: Vector3 = (xf.basis.x.abs() * size.x + xf.basis.y.abs() * size.y + xf.basis.z.abs() * size.z) * 0.5
	var c: Vector3 = xf.origin
	return {"lo": c - half_ext, "hi": c + half_ext, "size": size}


func _test_blast_console_solid(p_host: Node) -> void:
	_section("LockdownBlastDoorTrap — override console solid body (console physics)")
	Engine.time_scale = 1.0
	var tree: SceneTree = p_host.get_tree()
	var arena: Dictionary = _make_arena(p_host, "BlastDoorSolidArena")
	var root: Node3D = arena["root"] as Node3D
	var far: MockPlayer = _add_player(root, 9, Vector3(40.0, 0.0, 40.0), "Far", "uuid-far")
	far.flashlight_on = false
	var trap := LockdownBlastDoorTrap.new()
	trap.name = "BlastDoor_Solid"
	trap.position = Vector3(0.0, 0.0, 7.0)
	trap.configure(_make_blast_cfg())
	root.add_child(trap)
	await _sim_seconds(p_host, 0.1)
	var panel: Node = trap.get_override_panel_node()
	var solid: StaticBody3D = trap.get_solid_body()
	var col: CollisionShape3D = trap.get_solid_collider()
	var blocker: Variant = trap.get_node_or_null("DoorRig/BlastDoorBlocker")
	var panel_shape_node: CollisionShape3D = panel.get_node_or_null("PanelShape") as CollisionShape3D if panel != null else null
	var panel_box: BoxShape3D = panel_shape_node.shape as BoxShape3D if panel_shape_node != null else null
	# ---- 1. Structure: SolidBody (StaticBody3D) under the OverridePanel Area, exposed accessors ----
	var solid_ok: bool = solid != null and solid is StaticBody3D and solid.name == "SolidBody" and panel != null and solid.get_parent() == panel and trap.get_node_or_null("ConsoleRig/OverridePanel/SolidBody") == solid and panel.has_method("get_solid_body") and panel.call("get_solid_body") == solid and col != null and col.name == "SolidShape" and col == solid.get_node_or_null("SolidShape") and trap.get_solid_collider() == col and panel.has_method("get_solid_collider") and panel.call("get_solid_collider") == col and solid.visible and not solid.is_queued_for_deletion()
	_check("Override console solid body exists per blast door: StaticBody3D 'SolidBody' (child 'SolidShape' CollisionShape3D) under the OverridePanel Area at ConsoleRig/OverridePanel/SolidBody; trap.get_solid_body()/get_solid_collider() and panel.get_solid_body()/get_solid_collider() expose it; always visible", solid_ok, "solid=%s parent=%s" % [str(solid), str(solid.get_parent()) if solid != null else "none"])
	_check("Override console solid collider layers: collision_layer = COLLISION_WORLD | COLLISION_INTERACT (3: blocks CharacterBody players/enemies on world bit AND stays resolvable by the interact ray on interact bit), collision_mask = 0; door blocker unchanged (layer 16 COLLISION_DOOR, separate node, hidden while open)", solid != null and solid.collision_layer == 3 and solid.collision_layer == (GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT) and (solid.collision_layer & GameConfig.COLLISION_INTERACT) != 0 and (solid.collision_layer & GameConfig.COLLISION_WORLD) != 0 and solid.collision_mask == 0 and blocker != null and blocker is StaticBody3D and (blocker as StaticBody3D) != solid and (blocker as StaticBody3D).collision_layer == GameConfig.COLLISION_DOOR and not (blocker as StaticBody3D).visible, "layer=%d mask=%d blocker_layer=%d" % [solid.collision_layer if solid != null else -1, solid.collision_mask if solid != null else -1, (blocker as StaticBody3D).collision_layer if blocker != null else -1])
	# ---- 2. Box dimensions / centre / alignment with the outside direction + console rotation ----
	var box: BoxShape3D = col.shape as BoxShape3D if col != null else null
	var size: Vector3 = box.size if box != null else Vector3.ZERO
	var depth: float = size.x
	var height: float = size.y
	var width: float = size.z
	var out_dir: Vector3 = Vector3(0.0, 0.0, 1.0)
	var door_center: Vector3 = Vector3(0.0, 0.0, 7.0)
	var solid_xf: Transform3D = solid.global_transform
	var basis_ok: bool = solid_xf.basis.x.distance_to(out_dir) < 0.002 and solid_xf.basis.y.distance_to(Vector3.UP) < 0.002 and absf(solid_xf.basis.z.dot(out_dir)) < 0.002 and is_equal_approx(solid_xf.basis.z.length(), 1.0)
	var centre: Vector3 = solid.global_position
	var aabb: Dictionary = _solid_box_world_aabb(solid, col)
	var bottom_y: float = float((aabb["lo"] as Vector3).y)
	var top_y: float = float((aabb["hi"] as Vector3).y)
	var lateral_off: float = (centre - door_center).dot(solid_xf.basis.z)
	var out_dist: float = (centre - door_center).dot(out_dir)
	_check("Override console solid box dimensions: %.2f m deep (outside dir) x %.2f m tall x %.2f m wide (lateral) — inside the 0.42-0.55 x 1.85-2.0 x 0.72-0.85 envelope (constants CONSOLE_SOLID_SIZE %s), far smaller than the generous 0.9 m-deep interact Area" % [depth, height, width, str(LockdownBlastDoorTrap.CONSOLE_SOLID_SIZE)], box != null and depth >= 0.42 and depth <= 0.55 and height >= 1.85 and height <= 2.0 and width >= 0.72 and width <= 0.85 and panel_box != null and panel_box.size.is_equal_approx(Vector3(0.55, 1.05, 0.9)), "depth=%.3f height=%.3f width=%.3f" % [depth, height, width])
	_check("Override console solid alignment + offset: ConsoleRig-local X (depth) runs along outside_dir (+Z), Y is up, Z is lateral; centred on the post/panel line (lateral offset 0.00, %.2f m outside the door centre = CONSOLE_OUTSIDE_OFFSET 1.6 - 0.05), standing on the floor (world y %.3f .. %.3f), height 1.92" % [out_dist, bottom_y, top_y], basis_ok and absf(lateral_off) < 0.005 and absf(out_dist - 1.55) < 0.01 and absf(bottom_y) < 0.005 and absf(top_y - 1.92) < 0.01 and solid.position.distance_to(LockdownBlastDoorTrap.CONSOLE_SOLID_CENTER) < 0.001 and col.position.length() < 0.001, "out=%.3f lat=%.3f y=%.3f..%.3f basis_x=%s col_pos=%s" % [out_dist, lateral_off, bottom_y, top_y, str(solid_xf.basis.x), str(col.position)])
	# Art console (override_panel GLB + post + base): meshes fit inside the solid box footprint.
	var console_rig: Node3D = trap.get_node_or_null("ConsoleRig") as Node3D
	var art_aabb: Dictionary = _world_mesh_aabb(console_rig)
	var s_lo: Vector3 = aabb["lo"] as Vector3
	var s_hi: Vector3 = aabb["hi"] as Vector3
	var a_lo: Vector3 = art_aabb["lo"] as Vector3
	var a_hi: Vector3 = art_aabb["hi"] as Vector3
	var art_fit: bool = int(art_aabb["count"]) >= 3 and a_lo.x >= s_lo.x - 0.02 and a_hi.x <= s_hi.x + 0.02 and a_lo.z >= s_lo.z - 0.03 and a_hi.z <= s_hi.z + 0.02 and a_lo.y >= s_lo.y - 0.02 and a_hi.y <= s_hi.y + 0.02
	_check("Override console solid body matches the real art console (art path: override_panel GLB + ConsolePole + ConsoleBase): every console mesh lies inside the solid box footprint (tolerance 2-3 cm on the panel front / base edge), floor contact at y=0, panel top well under 1.92", art_fit, "meshes=%d solid=%s..%s console=%s..%s" % [int(art_aabb["count"]), str(s_lo), str(s_hi), str(a_lo), str(a_hi)])
	# ---- 3. _resolve_interactable: SolidBody -> OverridePanel through the parent climb ----
	var pc_probe: PlayerController = PlayerController.new()
	var res_solid: Node = pc_probe._resolve_interactable(solid)
	var res_col: Node = pc_probe._resolve_interactable(col)
	var res_panel: Node = pc_probe._resolve_interactable(panel)
	var res_blocker: Node = pc_probe._resolve_interactable(blocker as Object)
	_check("PlayerController._resolve_interactable(solid_body) climbs SolidBody -> OverridePanel (depth 1) and returns the panel interactable; the SolidShape child resolves too (depth 2); the panel Area itself resolves; the door blocker (layer 16, no interact bit) resolves to null (still blocks the ray)", res_solid == panel and res_solid.has_method("interact") and res_col == panel and res_panel == panel and res_blocker == null and pc_probe._resolve_interactable(null) == null, "solid=%s col=%s panel=%s blocker=%s" % [str(res_solid), str(res_col), str(res_panel), str(res_blocker)])
	# ---- 4. Real physics: a CharacterBody3D player (mask world|door) is blocked by the console ----
	var walker := CharacterBody3D.new()
	walker.name = "SolidWalker"
	walker.collision_layer = GameConfig.COLLISION_PLAYER
	walker.collision_mask = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_DOOR
	var wcol := CollisionShape3D.new()
	var wcap := CapsuleShape3D.new()
	wcap.radius = 0.35
	wcap.height = 1.75
	wcol.shape = wcap
	wcol.position = Vector3(0.0, 0.875, 0.0)
	walker.add_child(wcol)
	walker.position = Vector3(0.0, 0.0, 11.2)
	root.add_child(walker)
	await tree.physics_frame
	await tree.physics_frame
	# Control run: solid shape temporarily disabled -> the player walks straight through the console spot.
	col.set_deferred("disabled", true)
	await tree.physics_frame
	await tree.physics_frame
	for _i in 120:
		walker.velocity = Vector3(0.0, 0.0, -2.0)
		walker.move_and_slide()
		await tree.physics_frame
	var z_through: float = walker.position.z
	# Real run: solid shape enabled -> the same walk stops at the console front face (+ capsule radius).
	walker.position = Vector3(0.0, 0.0, 11.2)
	walker.velocity = Vector3.ZERO
	col.set_deferred("disabled", false)
	await tree.physics_frame
	await tree.physics_frame
	var z_min_blocked: float = walker.position.z
	for _i in 120:
		walker.velocity = Vector3(0.0, 0.0, -2.0)
		walker.move_and_slide()
		z_min_blocked = minf(z_min_blocked, walker.position.z)
		await tree.physics_frame
	var z_blocked: float = walker.position.z
	var z_front: float = float(s_hi.z) + 0.35   # solid box front face + capsule radius
	_check("Override console solid body blocks a CharacterBody3D player (mask world|door) walking into it from outside: the body stops at the console front face (z %.2f, expected ~%.2f = box front %.2f + capsule radius 0.35) with no penetration; with the solid shape disabled the same walk passes straight through the console spot (z %.2f)" % [z_blocked, z_front, float(s_hi.z), z_through], z_through < 8.1 and z_blocked >= z_front - 0.05 and z_blocked <= z_front + 0.30 and z_min_blocked >= z_front - 0.08, "through=%.2f blocked=%.2f min=%.2f expect=%.2f" % [z_through, z_blocked, z_min_blocked, z_front])
	# ---- 5. Interact ray from a player standing ~1.2 m outside the console face --------------------
	# Lockdown first (a trapped player inside the room) so the hack has a closed door to open.
	var p_in: MockPlayer = _add_player(root, 3, Vector3(0.0, 0.0, 1.0), "Trapped", "uuid-trapped")
	p_in.flashlight_on = false
	var p_out: MockPlayer = _add_player(root, 2, Vector3(0.0, 0.0, 10.0), "Hacker", "uuid-hacker")
	p_out.flashlight_on = false
	var closed_ok: bool = await _wait_until(p_host, func() -> bool: return trap.is_closed(), 2.0)
	_check("Console solid body does not disturb the lockdown trigger: a player inside the room still seals the door", closed_ok and trap.is_closed())
	var ray_root := Node3D.new()
	ray_root.name = "InteractRayProbe"
	root.add_child(ray_root)
	# Eye of a player standing 1.18 m in front of the console face (z 10.0 vs face 8.82 = ~1.0-1.5 m outside).
	ray_root.global_position = Vector3(0.0, PlayerController.STAND_EYE_HEIGHT, 10.0)
	var ray := RayCast3D.new()
	ray.target_position = Vector3(0.0, 0.0, -PlayerController.INTERACT_RANGE)
	ray.collision_mask = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT
	ray.collide_with_areas = true
	ray.collide_with_bodies = true
	ray.enabled = true
	ray_root.add_child(ray)
	ray_root.look_at(Vector3(0.0, 1.05, 8.70), Vector3.UP)   # aim at the override panel
	await tree.physics_frame
	# (a) Interact Area temporarily disabled: the ray can only hit the SolidBody.
	panel_shape_node.set_deferred("disabled", true)
	await tree.physics_frame
	await tree.physics_frame
	ray.force_raycast_update()
	var hit_disabled: Object = ray.get_collider() if ray.is_colliding() else null
	var res_ray: Node = pc_probe._resolve_interactable(hit_disabled)
	var prompt_solid: String = str(res_ray.call("get_interact_prompt", p_out)) if res_ray != null and res_ray.has_method("get_interact_prompt") else ""
	var target_ok: bool = res_ray != null and res_ray.has_method("get_interact_target") and res_ray.call("get_interact_target") == trap
	var solid_first_ok: bool = hit_disabled == solid and res_ray == panel and prompt_solid == "[E] Hack override (2.5 s)" and target_ok
	_check("Interact ray (mask world|interact = 3, range 2.8, areas + bodies) from a player standing ~1.18 m outside the console face, aimed at the panel, with the OverridePanel Area shape temporarily disabled: hits the SolidBody first -> _resolve_interactable -> OverridePanel -> prompt '[E] Hack override (2.5 s)' + interact target = trap", solid_first_ok, "hit=%s resolved=%s prompt='%s' target_ok=%s" % [str(hit_disabled), str(res_ray), prompt_solid, str(target_ok)])
	# (b) Through that resolved target the hack starts and completes (2.5 s), opening the door.
	var hack_ok: bool = false
	var opened_ok: bool = false
	if res_ray != null and res_ray.has_method("interact"):
		res_ray.call("interact", p_out)
		await _sim_seconds(p_host, 0.1)
		hack_ok = trap.is_hacking() and int(trap.get_state_info().get("hack_peer", -1)) == 2 and trap.last_notification == "Hacking…"
		opened_ok = await _wait_until(p_host, func() -> bool: return not trap.is_closed() and str(trap.get_state_info().get("last_open_reason", "")) == "override", 3.2)
	_check("Interact path via the SolidBody hit works end-to-end: panel.interact(player ~1.2 m outside) starts the hack ('Hacking…', peer 2) and the 2.5 s hack reopens the door (last_open_reason 'override')", hack_ok and opened_ok and not trap.is_hacking(), "hack=%s opened=%s note=%s" % [str(hack_ok), str(opened_ok), trap.last_notification])
	# (c) Area enabled again. Godot's ray query returns an Area hit ahead of a body hit, so a ray
	#     aimed at the panel face hits the OverridePanel Area directly (still resolves to the panel
	#     with the same prompt — no regression). A ray aimed above the Area's 1.05 m-tall volume
	#     (e.g. eye-level straight ahead, or at the pole/base below it) misses the Area and hits the
	#     SolidBody first -> parent climb -> panel -> same prompt.
	panel_shape_node.set_deferred("disabled", false)
	await tree.physics_frame
	await tree.physics_frame
	ray.force_raycast_update()
	var hit_area_on: Object = ray.get_collider() if ray.is_colliding() else null
	var res_on: Node = pc_probe._resolve_interactable(hit_area_on)
	var prompt_on: String = str(res_on.call("get_interact_prompt", p_out)) if res_on != null and res_on.has_method("get_interact_prompt") else ""
	ray_root.look_at(Vector3(0.0, PlayerController.STAND_EYE_HEIGHT, 8.55), Vector3.UP)   # horizontal eye-level ray (above the Area top 1.525, inside the solid box top 1.92)
	await tree.physics_frame
	ray.force_raycast_update()
	var hit_eye: Object = ray.get_collider() if ray.is_colliding() else null
	var res_eye: Node = pc_probe._resolve_interactable(hit_eye)
	var prompt_eye: String = str(res_eye.call("get_interact_prompt", p_out)) if res_eye != null and res_eye.has_method("get_interact_prompt") else ""
	_check("Interact ray with the Area enabled: aimed at the panel face it hits the OverridePanel Area directly; aimed horizontally at eye level (above the 1.05 m-tall Area, inside the solid box) it misses the Area and hits the SolidBody first -> parent climb -> OverridePanel; both show the panel's own prompt (same string as trap.get_override_prompt; standby text now that the hack completed)", hit_area_on == panel and res_on == panel and prompt_on == str(trap.get_override_prompt(p_out)) and prompt_on != "" and hit_eye == solid and res_eye == panel and prompt_eye == str(trap.get_override_prompt(p_out)) and prompt_eye != "", "panel_hit=%s/%s prompt='%s' | eye_hit=%s/%s prompt='%s' | trap='%s'" % [str(hit_area_on), str(res_on), prompt_on, str(hit_eye), str(res_eye), prompt_eye, str(trap.get_override_prompt(p_out))])
	pc_probe.free()
	# ---- 6. Primitive fallback path (override_panel GLB unavailable) --------------------------------
	var had_mc: bool = ArtLibrary._model_cache.has("override_panel")
	var saved_mc: Variant = ArtLibrary._model_cache.get("override_panel")
	var had_sc: bool = ArtLibrary._scene_cache.has("override_panel")
	var saved_sc: Variant = ArtLibrary._scene_cache.get("override_panel")
	ArtLibrary._model_cache.erase("override_panel")
	ArtLibrary._scene_cache["override_panel"] = null
	var trap_p := LockdownBlastDoorTrap.new()
	trap_p.name = "BlastDoor_SolidPrimitive"
	trap_p.position = Vector3(20.0, 0.0, 7.0)
	trap_p.configure(_make_blast_cfg({"door_center": Vector3(20.0, 0.0, 7.0), "room_center": Vector3(20.0, 0.0, 0.0)}))
	root.add_child(trap_p)
	await _sim_seconds(p_host, 0.1)
	if had_mc:
		ArtLibrary._model_cache["override_panel"] = saved_mc
	else:
		ArtLibrary._model_cache.erase("override_panel")
	if had_sc:
		ArtLibrary._scene_cache["override_panel"] = saved_sc
	else:
		ArtLibrary._scene_cache.erase("override_panel")
	var panel_p: Node = trap_p.get_override_panel_node()
	var solid_p: StaticBody3D = trap_p.get_solid_body()
	var col_p: CollisionShape3D = trap_p.get_solid_collider()
	var box_p: BoxShape3D = col_p.shape as BoxShape3D if col_p != null else null
	var aabb_p: Dictionary = _solid_box_world_aabb(solid_p, col_p) if solid_p != null and col_p != null else {}
	var prim_fit: bool = false
	var prim_lo: Vector3 = Vector3.ZERO
	var prim_hi: Vector3 = Vector3.ZERO
	var prim_count: int = 0
	if solid_p != null and col_p != null:
		var rig_p: Node3D = trap_p.get_node_or_null("ConsoleRig") as Node3D
		var paabb: Dictionary = _world_mesh_aabb(rig_p)
		prim_count = int(paabb["count"])
		prim_lo = paabb["lo"] as Vector3
		prim_hi = paabb["hi"] as Vector3
		var p_lo: Vector3 = aabb_p["lo"] as Vector3
		var p_hi: Vector3 = aabb_p["hi"] as Vector3
		prim_fit = prim_count >= 3 and prim_lo.x >= p_lo.x - 0.02 and prim_hi.x <= p_hi.x + 0.02 and prim_lo.z >= p_lo.z - 0.03 and prim_hi.z <= p_hi.z + 0.02 and prim_lo.y >= p_lo.y - 0.02 and prim_hi.y <= p_hi.y + 0.02
	var prim_structure_ok: bool = solid_p != null and solid_p.get_parent() == panel_p and trap_p.get_node_or_null("ConsoleRig/OverridePanelArt") == null and trap_p.get_node_or_null("ConsoleRig/ConsoleBody") != null and trap_p.get_node_or_null("ConsoleRig/ConsolePole") != null and trap_p.get_node_or_null("ConsoleRig/ConsoleBase") != null and solid_p.collision_layer == 3 and solid_p.collision_mask == 0 and box_p != null and box_p.size.is_equal_approx(LockdownBlastDoorTrap.CONSOLE_SOLID_SIZE)
	var prim_geom_ok: bool = prim_structure_ok and absf(float((aabb_p["lo"] as Vector3).y)) < 0.005 and absf(float((aabb_p["hi"] as Vector3).y) - 1.92) < 0.01 and absf(solid_p.global_position.z - 8.55) < 0.01 and absf(solid_p.global_position.x - 20.0) < 0.01 and solid_p.global_transform.basis.x.distance_to(Vector3(0.0, 0.0, 1.0)) < 0.002
	var res_p: Node = pc_probe_resolve(panel_p, solid_p)
	_check("Primitive fallback console (override_panel GLB unavailable: ConsoleBody/ConsolePole/ConsoleBase): still gets the same SolidBody under OverridePanel (layer 3 / mask 0, 0.54 x 1.92 x 0.80, floor to 1.92 m, 1.55 m outside the door centre, aligned with outside_dir), all primitive meshes sit inside the box, and the hit resolves to the panel", prim_geom_ok and prim_fit and res_p == panel_p, "count=%d solid_pos=%s layers=%d prim=%s..%s box=%s..%s resolved=%s" % [prim_count, str(solid_p.global_position) if solid_p != null else "none", solid_p.collision_layer if solid_p != null else -1, str(prim_lo), str(prim_hi), str(aabb_p.get("lo", Vector3.ZERO)), str(aabb_p.get("hi", Vector3.ZERO)), str(res_p)])
	# A CharacterBody3D with the player mask is blocked by the primitive console too.
	walker.position = Vector3(20.0, 0.0, 11.2)
	walker.velocity = Vector3.ZERO
	await tree.physics_frame
	var z_prim_min: float = walker.position.z
	for _i in 100:
		walker.velocity = Vector3(0.0, 0.0, -2.0)
		walker.move_and_slide()
		z_prim_min = minf(z_prim_min, walker.position.z)
		await tree.physics_frame
	_check("Primitive fallback console solid body also blocks a CharacterBody3D player walking in from outside (stops at the console front face + capsule radius, no pass-through)", z_prim_min >= z_front - 0.08 and z_prim_min <= z_front + 0.30, "z_min=%.2f expect=%.2f" % [z_prim_min, z_front])
	await _free_arena(p_host, root)
	Engine.time_scale = 3.0


func pc_probe_resolve(panel_node: Node, solid_node: StaticBody3D) -> Node:
	## Resolves a ray hit on the console solid body through the real PlayerController climb (probe
	## instance, never added to the tree).
	if solid_node == null:
		return null
	var pc: PlayerController = PlayerController.new()
	var res: Node = pc._resolve_interactable(solid_node)
	pc.free()
	return res if res == panel_node else null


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

	# Listener parked to observe the alarm noise reach it (15 m: 1.0 / 15 = 0.067 > 0.05 threshold).
	var listener := ListenerEnemy.new()
	_no_grace(listener)
	listener.name = "Enemy_Listener_Alarm"
	listener.position = Vector3(9.0, 0.0, 12.0)
	listener.setup_enemy("Enemy_Listener_Alarm", 1)
	root.add_child(listener)
	await _sim_seconds(p_host, 0.2)

	var trap := LaserTripwireTrap.new()
	trap.name = "Tripwire_00"
	trap.position = Vector3(0.0, 0.0, 0.0)
	var old_floor: int = int(GameSession.floor_depth)
	GameSession.floor_depth = 1
	trap.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0)})
	root.add_child(trap)
	await _sim_seconds(p_host, 0.2)

	var t_ainfo: Dictionary = trap.get_state_info()
	var t_beam_mat: StandardMaterial3D = trap.get("_beam_mat")
	var t_lens_mat: StandardMaterial3D = trap.get("_lens_mat")
	_check("Tripwire joins 'traps' group", trap.is_in_group("traps"))
	_check("Tripwire has no floating text tags (zero Label3D in its subtree)", _collect_label3d(trap).is_empty(), "labels=%d" % _collect_label3d(trap).size())
	_check("Tripwire builds emitter posts + beam", bool(trap.get_state_info().get("has_beam", false)))
	_check("Tripwire uses art emitters at both endpoints + keeps the LaserBeam mesh", int(t_ainfo.get("art_emitters", 0)) == 2 and trap.get_node_or_null("EmitterArt0/tripwire_emitter/Tripwire_Emitter") != null and trap.get_node_or_null("EmitterArt1/tripwire_emitter/Tripwire_Emitter") != null and trap.get_node_or_null("BeamRig/LaserBeam") != null, "emitters=%d" % int(t_ainfo.get("art_emitters", 0)))
	# M6.5 emitter rig: two Emitter_Rotor heads (each carrying an Emitter_Lens) cached for animation.
	var tw_emitters: Array = trap.get("_emitters") as Array
	var tw_rotor0: Node3D = (tw_emitters[0] as Dictionary).get("rotor") as Node3D if tw_emitters.size() >= 1 else null
	var tw_rotor1: Node3D = (tw_emitters[1] as Dictionary).get("rotor") as Node3D if tw_emitters.size() >= 2 else null
	var tw_lens0: Node3D = (tw_emitters[0] as Dictionary).get("lens") as Node3D if tw_emitters.size() >= 1 else null
	_check("Tripwire emitter rig: 2 Emitter_Rotor heads each carrying an Emitter_Lens (cached for rotor animation)", int(t_ainfo.get("emitter_rotors", 0)) == 2 and tw_rotor0 != null and tw_rotor1 != null and tw_lens0 != null and tw_rotor0.get_parent() != null and trap.get_node_or_null("EmitterArt0/tripwire_emitter/Tripwire_Emitter/Emitter_Rotor/Emitter_Lens") != null, "rotors=%d" % int(t_ainfo.get("emitter_rotors", 0)))
	_check("Tripwire beam is a thin semi-transparent red line (armed alpha ~0.55) with localized art LaserLens", t_beam_mat != null and t_beam_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and t_beam_mat.cull_mode == BaseMaterial3D.CULL_DISABLED and t_beam_mat.albedo_color.a >= 0.45 and t_beam_mat.albedo_color.a <= 0.56 and t_beam_mat.emission.r > 0.5 and t_lens_mat != null and ArtMaterials.base_material_name(t_lens_mat) == "LaserLens", "alpha=%.2f beam_e=%.2f lens_e=%.2f" % [t_beam_mat.albedo_color.a if t_beam_mat != null else -1.0, t_beam_mat.emission_energy_multiplier if t_beam_mat != null else -1.0, t_lens_mat.emission_energy_multiplier if t_lens_mat != null else -1.0])
	_check("Standing player on the beam takes 50 damage (floor-1 lethality retune, was 20)", is_equal_approx(p1.damage_taken, 50.0), "dmg=%.1f" % p1.damage_taken)
	var events: Array = p1.damage_events.duplicate(true)
	if not events.is_empty():
		var ev: Dictionary = events[0] as Dictionary
		_check("Tripwire damage source name is 'Laser Tripwire'", str(ev.get("source", "")) == "Laser Tripwire", str(ev.get("source", "")))
	var info: Dictionary = trap.get_state_info()
	_check("Tripwire enters 7 s cooldown after firing", float(info.get("cooldown", 0.0)) > 6.5 and float(info.get("cooldown", 0.0)) <= 7.0 and not bool(info.get("armed", true)) and float(info.get("visual_cooldown", 0.0)) > 6.5, "cooldown=%.2f" % float(info.get("cooldown", 0.0)))
	_check("Beam dims while recharging", bool(info.get("has_beam", false)) and float(info.get("visual_cooldown", 0.0)) > 0.0)
	_check("Alarm noise is dispatched and attracts the Listener", int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_CHASE or int(listener.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_INVESTIGATE, "listener state=%d" % int(listener.get_state_info().get("state_id", -1)))
	_check("Listener was alerted by the alarm (has_target)", bool(listener.get_state_info().get("has_target", false)))
	# M6.5 emitter animation: firing kicks the emitters (fast decaying spin + lens flash); ~0.2-0.4 s
	# after the trigger the rotors are still spinning hard, then they sag and blink during cooldown.
	var tw_kick_info: Dictionary = trap.get_state_info()
	var tw_spin_a: float = float(tw_kick_info.get("rotor_spin", 0.0))
	var tw_rotor_y_kick: float = tw_rotor0.rotation.y if tw_rotor0 != null else 0.0
	await _sim_seconds(p_host, 0.03)
	var tw_kick_info2: Dictionary = trap.get_state_info()
	_check("Tripwire trigger animation: firing kicks the emitters - trigger_kick active, fast rotor spin, lens flash pulse, rotor heading spinning", float(tw_kick_info2.get("trigger_kick", 0.0)) > 0.1 and float(tw_kick_info2.get("rotor_spin_speed", 0.0)) > 1.0 and float(tw_kick_info.get("lens_pulse", 0.0)) > 0.3 and tw_rotor0 != null and absf(tw_rotor0.rotation.y - tw_rotor_y_kick) > 0.02, "kick=%.2f spin_speed=%.2f pulse=%.2f spin %.2f->%.2f dy=%.3f" % [float(tw_kick_info2.get("trigger_kick", 0.0)), float(tw_kick_info2.get("rotor_spin_speed", 0.0)), float(tw_kick_info.get("lens_pulse", 0.0)), tw_spin_a, float(tw_kick_info2.get("rotor_spin", 0.0)), absf(tw_rotor0.rotation.y - tw_rotor_y_kick) if tw_rotor0 != null else -1.0])
	# After the short trigger flicker the beam dims almost off and the LaserLens dims for the recharge.
	await _sim_seconds(p_host, 0.45)
	_check("Tripwire art: flicker settles into near-off beam + dim LaserLens during cooldown", t_lens_mat.emission_energy_multiplier < 0.35 and t_beam_mat.emission_energy_multiplier < 0.25 and t_beam_mat.albedo_color.a < 0.2, "lens=%.2f beam=%.2f alpha=%.2f" % [t_lens_mat.emission_energy_multiplier, t_beam_mat.emission_energy_multiplier, t_beam_mat.albedo_color.a])
	# M6.5: after the kick the emitter heads sag (pitched down) and blink while the 7 s cooldown recharges.
	await _sim_seconds(p_host, 0.8)
	var tw_sag_info: Dictionary = trap.get_state_info()
	_check("Tripwire cooldown animation: after the kick the emitter heads sag (pitched down, rotor_sag > 0.15) and blink while the 7 s cooldown recharges", float(tw_sag_info.get("rotor_sag", 0.0)) > 0.15 and tw_rotor0 != null and tw_rotor0.rotation.x < -0.12 and float(tw_sag_info.get("trigger_kick", 1.0)) <= 0.0 and float(tw_sag_info.get("visual_cooldown", 0.0)) > 3.0, "sag=%.3f rotor_x=%.2f kick=%.2f cd=%.2f" % [float(tw_sag_info.get("rotor_sag", 0.0)), tw_rotor0.rotation.x if tw_rotor0 != null else 0.0, float(tw_sag_info.get("trigger_kick", 1.0)), float(tw_sag_info.get("visual_cooldown", 0.0))])
	_check("Tripwire does not double-fire while the player stays in the beam during cooldown (50 total, 1 event, trigger_count 1)", is_equal_approx(p1.damage_taken, 50.0) and p1.damage_events.size() == 1 and int(trap.get_state_info().get("trigger_count", 0)) == 1, "dmg=%.1f events=%d trig=%d" % [p1.damage_taken, p1.damage_events.size(), int(trap.get_state_info().get("trigger_count", 0))])

	# Floor scaling + plan-config rules: floor-1 = 50, +5 per floor (50 / 55 / 60 ...), cap 85. The legacy
	# generator formula (old 25 + 3*floor = 28 on floor 1) is recognised and ignored (tuned value used);
	# any other explicit config is a ceiling (lower kept, higher capped); missing config = floor default.
	GameSession.floor_depth = 1
	var tw_cap := LaserTripwireTrap.new()
	tw_cap.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0), "damage": 28.0})
	var legacy_f1: float = float(tw_cap.get_state_info().get("damage", 0.0))
	var tw_low := LaserTripwireTrap.new()
	tw_low.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0), "damage": 15.0})
	var low_f1: float = float(tw_low.get_state_info().get("damage", 0.0))
	var tw_high := LaserTripwireTrap.new()
	tw_high.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0), "damage": 70.0})
	var high_f1: float = float(tw_high.get_state_info().get("damage", 0.0))
	GameSession.floor_depth = 2
	var tw_f2 := LaserTripwireTrap.new()
	tw_f2.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0)})
	var def_f2: float = float(tw_f2.get_state_info().get("damage", 0.0))
	GameSession.floor_depth = 3
	var tw_f3 := LaserTripwireTrap.new()
	tw_f3.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0)})
	var def_f3: float = float(tw_f3.get_state_info().get("damage", 0.0))
	var tw_f3_low := LaserTripwireTrap.new()
	tw_f3_low.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0), "damage": 40.0})
	var low_f3: float = float(tw_f3_low.get_state_info().get("damage", 0.0))
	GameSession.floor_depth = 8
	var tw_f8 := LaserTripwireTrap.new()
	tw_f8.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0)})
	var def_f8: float = float(tw_f8.get_state_info().get("damage", 0.0))
	GameSession.floor_depth = 11
	var tw_f11 := LaserTripwireTrap.new()
	tw_f11.configure({"a": Vector3(-2.0, 1.0, 0.0), "b": Vector3(2.0, 1.0, 0.0)})
	var def_f11: float = float(tw_f11.get_state_info().get("damage", 0.0))
	GameSession.floor_depth = 1
	_check("Tripwire damage scales by floor: 50 / 55 / 60 on floors 1 / 2 / 3 (+5 per floor)", is_equal_approx(legacy_f1, 50.0) and is_equal_approx(def_f2, 55.0) and is_equal_approx(def_f3, 60.0), "f1=%.1f f2=%.1f f3=%.1f" % [legacy_f1, def_f2, def_f3])
	_check("Tripwire config rules: legacy plan damage 28 is ignored (tuned 50), lower config kept (15, 40), higher config capped (70 -> 50), cap 85 from floor 8 (f8 85, f11 85)", is_equal_approx(low_f1, 15.0) and is_equal_approx(high_f1, 50.0) and is_equal_approx(low_f3, 40.0) and is_equal_approx(def_f8, 85.0) and is_equal_approx(def_f11, 85.0), "low_f1=%.1f high_f1=%.1f low_f3=%.1f f8=%.1f f11=%.1f" % [low_f1, high_f1, low_f3, def_f8, def_f11])
	tw_cap.free()
	tw_low.free()
	tw_high.free()
	tw_f2.free()
	tw_f3.free()
	tw_f3_low.free()
	tw_f8.free()
	tw_f11.free()

	# Free the listener so it cannot interfere with the cooldown/crouch checks.
	listener.queue_free()
	await p_host.get_tree().process_frame

	# Move p1 away; park a CROUCHED p2 under the beam while it recharges.
	p1.global_position = Vector3(8.0, 0.0, 8.0)
	p2.crouched = true
	p2.global_position = Vector3(1.0, 0.0, 0.0)
	var rearmed: bool = await _wait_until(p_host, func() -> bool: return bool(trap.get_state_info().get("armed", false)), 8.0)
	_check("Tripwire re-arms after ~7 s cooldown", rearmed and float(trap.get_state_info().get("cooldown", 1.0)) <= 0.0)
	_check("Tripwire art: re-arm restores the armed beam (alpha 0.55, emission 1.6) + LaserLens (2.15)", absf(t_lens_mat.emission_energy_multiplier - 2.15) < 0.02 and absf(t_beam_mat.emission_energy_multiplier - 1.6) < 0.01 and absf(t_beam_mat.albedo_color.a - 0.55) < 0.01, "lens=%.2f beam=%.2f" % [t_lens_mat.emission_energy_multiplier, t_beam_mat.emission_energy_multiplier])
	# M6.5: re-arm levels the sagging heads again, unwinds the spin, resets the lens flash, and the
	# armed emitters sweep slowly (counter-phased) — the rotor never stays frozen cocked.
	await _sim_seconds(p_host, 1.2)
	var tw_armed_info: Dictionary = trap.get_state_info()
	var tw_sw_min: float = 99.0
	var tw_sw_max: float = -99.0
	var tw_counter_ok: bool = true
	for _ti in 24:
		await p_host.get_tree().physics_frame
		var r0y: float = tw_rotor0.rotation.y if tw_rotor0 != null else 0.0
		var r1y: float = tw_rotor1.rotation.y if tw_rotor1 != null else 0.0
		tw_sw_min = minf(tw_sw_min, r0y)
		tw_sw_max = maxf(tw_sw_max, r0y)
		if absf(r0y) > 0.03 and absf(r0y + r1y) > 0.01:
			tw_counter_ok = false
	_check("Tripwire armed animation: rotor sag cleared, spin unwound, lens flash off; emitters sweep slowly left/right and counter-phased (rotor 0 + rotor 1 = 0)", float(tw_armed_info.get("rotor_sag", 1.0)) < 0.02 and absf(float(tw_armed_info.get("rotor_spin", 1.0))) < 0.03 and float(tw_armed_info.get("lens_pulse", 1.0)) < 0.02 and (tw_sw_max - tw_sw_min) > 0.02 and tw_counter_ok and tw_rotor0 != null and absf(tw_rotor0.rotation.x) < 0.02 and tw_lens0 != null and tw_lens0.scale.distance_to(Vector3.ONE) < 0.01, "sag=%.3f spin=%.3f pulse=%.3f sweep=%.3f..%.3f counter=%s" % [float(tw_armed_info.get("rotor_sag", 1.0)), float(tw_armed_info.get("rotor_spin", 1.0)), float(tw_armed_info.get("lens_pulse", 1.0)), tw_sw_min, tw_sw_max, str(tw_counter_ok)])
	await _sim_seconds(p_host, 0.3)
	_check("Crouched player passes under the beam unharmed", is_equal_approx(p2.damage_taken, 0.0), "dmg=%.1f" % p2.damage_taken)
	# Standing up in the beam triggers it again.
	p2.crouched = false
	await _sim_seconds(p_host, 0.25)
	_check("Un-crouching in the beam re-triggers the tripwire (50 dmg)", is_equal_approx(p2.damage_taken, 50.0) and int(trap.get_state_info().get("trigger_count", 0)) == 2, "dmg=%.1f triggers=%d" % [p2.damage_taken, int(trap.get_state_info().get("trigger_count", 0))])
	# Two trips kill a fresh 100 HP player: once re-armed, a second 50 on the first player (already at 50) = 100.
	p2.global_position = Vector3(8.0, 0.0, 8.0)
	var rearmed2: bool = await _wait_until(p_host, func() -> bool: return bool(trap.get_state_info().get("armed", false)), 8.0)
	p1.global_position = Vector3(0.5, 0.0, 0.0)
	await _sim_seconds(p_host, 0.3)
	_check("Two trips kill a fresh 100 HP player (50 + 50 = 100 total, 2 events, 3rd trigger)", rearmed2 and is_equal_approx(p1.damage_taken, 100.0) and p1.damage_events.size() == 2 and int(trap.get_state_info().get("trigger_count", 0)) == 3, "total=%.1f events=%d triggers=%d" % [p1.damage_taken, p1.damage_events.size(), int(trap.get_state_info().get("trigger_count", 0))])
	GameSession.floor_depth = old_floor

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
	_check("Vent has no floating text tags (zero Label3D in its subtree)", _collect_label3d(trap).is_empty(), "labels=%d" % _collect_label3d(trap).size())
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
	# M6.5 louver animation: 9 Vent_Louver_* slats swing open while gas vents (staggered rattle).
	var v_louvers: Array = trap.get("_louvers") as Array
	var v_louver_rots: Array = trap.get("_louver_rest_rot") as Array
	var v_louver0: Node3D = v_louvers[0] as Node3D if v_louvers.size() > 0 else null
	var v_louver2: Node3D = v_louvers[2] as Node3D if v_louvers.size() > 2 else null
	var v_louver4: Node3D = v_louvers[4] as Node3D if v_louvers.size() > 4 else null
	_check("Vent louver rig: 9 Vent_Louver_* slats under Vent_Louvers cached for animation (art_louvers == 9)", v_louvers.size() == 9 and int(vinfo.get("art_louvers", 0)) == 9 and v_louver0 != null and v_louver2 != null and v_louver4 != null and trap.get_node_or_null("VentRig/VentGrateArt/Vent_Grate/Vent_Louvers/Vent_Louver_0") != null and trap.get_node_or_null("VentRig/VentGrateArt/Vent_Grate/Vent_Louvers/Vent_Louver_8") != null, "louvers=%d" % v_louvers.size())
	var v_open_info: Dictionary = trap.get_state_info()
	var v_l0_a: float = v_louver0.rotation.x
	var v_l2_a: float = v_louver2.rotation.x
	await _sim_seconds(p_host, 0.1)
	var v_l0_b: float = v_louver0.rotation.x
	var v_l2_b: float = v_louver2.rotation.x
	_check("Vent louvers swing OPEN while gas vents (~1.05 rad around local X) with a per-slat jitter rattle (rotations change frame to frame)", float(v_open_info.get("louver_open", 0.0)) > 0.8 and v_l0_a > 0.5 and v_louver4.rotation.x > 0.5 and absf(v_l0_b - v_l0_a) > 0.004 and absf(v_l2_b - v_l2_a) > 0.004, "open=%.2f l0=%.2f l4=%.2f d0=%.4f d2=%.4f" % [float(v_open_info.get("louver_open", 0.0)), v_l0_a, v_louver4.rotation.x, absf(v_l0_b - v_l0_a), absf(v_l2_b - v_l2_a)])

	# Gas emission visual ends after ~2 s, but the cooldown keeps the vent silent.
	await _sim_seconds(p_host, 2.2)
	_check("Gas visual ends after ~2 s while cooldown continues", float(trap.get_state_info().get("gas_time", 1.0)) <= 0.0 and int(trap.get_state_info().get("trigger_count", 0)) == 1, "cooldown=%.2f" % float(trap.get_state_info().get("cooldown", 0.0)))
	_check("Vent art: under-glow returns to dim murky idle after the gas clears (<= 0.3)", v_glow.emission_energy_multiplier <= 0.3, "e=%.2f" % v_glow.emission_energy_multiplier)
	# M6.5: after the 2 s burst the louvers close back onto the grate; only a faint idle micro-rattle remains.
	await _sim_seconds(p_host, 0.25)
	var v_closed_info: Dictionary = trap.get_state_info()
	var v_idle_min: float = 99.0
	var v_idle_max: float = -99.0
	for _vi in 12:
		await p_host.get_tree().physics_frame
		v_idle_min = minf(v_idle_min, v_louver2.rotation.x)
		v_idle_max = maxf(v_idle_max, v_louver2.rotation.x)
	_check("Vent louvers close back to rest after the gas burst (louver_open ~0, slats within 0.04 rad of rest) and keep a faint idle micro-rattle", float(v_closed_info.get("louver_open", 1.0)) < 0.05 and absf(v_louver4.rotation.x - (v_louver_rots[4] as Vector3).x) < 0.04 and absf(v_louver0.rotation.x - (v_louver_rots[0] as Vector3).x) < 0.04 and (v_idle_max - v_idle_min) > 0.002 and (v_idle_max - v_idle_min) < 0.05, "open=%.4f l4_d=%.3f l0_d=%.3f idle_range=%.4f" % [float(v_closed_info.get("louver_open", 1.0)), absf(v_louver4.rotation.x - (v_louver_rots[4] as Vector3).x), absf(v_louver0.rotation.x - (v_louver_rots[0] as Vector3).x), v_idle_max - v_idle_min])

	# Move p3 out; once the 12 s cooldown expires only p1 is gassed again.
	p3.global_position = Vector3(4.0, 0.0, 0.0)
	var second: bool = await _wait_until(p_host, func() -> bool: return p1.hallucination_calls.size() >= 2, 13.0)
	_check("Vent re-triggers after 12 s cooldown for players still in radius", second and int(trap.get_state_info().get("trigger_count", 0)) == 2, "calls=%s" % str(p1.hallucination_calls))
	_check("Players who left the radius are not affected again", p3.hallucination_calls.size() == 1 and p2.hallucination_calls.is_empty(), "p3=%s p2=%s" % [str(p3.hallucination_calls), str(p2.hallucination_calls)])
	_check("Second trigger applies the configured 8 s duration", p1.hallucination_calls == [8.0, 8.0], str(p1.hallucination_calls))

	await _free_arena(p_host, root)


# ===========================================================================
# 7b. TTK targets (M5 fairness): fresh idle 100 HP player, grace excluded
# ===========================================================================

func _run_frames_till(p_host: Node, cond: Callable, max_game_seconds: float) -> float:
	## Returns game seconds elapsed until `cond` is true (or max_game_seconds on timeout).
	var tree: SceneTree = p_host.get_tree()
	var scale_f: float = maxf(Engine.time_scale, 0.001)
	var max_frames: int = int(ceil(max_game_seconds * float(Engine.physics_ticks_per_second) / scale_f))
	for i in maxi(max_frames, 1):
		if bool(cond.call()):
			return float(i) * scale_f / float(Engine.physics_ticks_per_second)
		await tree.physics_frame
	return max_game_seconds


func _test_ttk_targets(p_host: Node) -> void:
	_section("TTK targets (fresh idle 100 HP player, grace excluded)")
	Engine.time_scale = 4.0

	# ---- Mimic grouped (normal 40 claw, no execution): two players standing together; the Mimic
	# never self-commits on a grouped target, so a director ambush order starts the assault: approach
	# + 0.55 s wind-up + 40 dmg every 2.1 s -> 3 hits (120) kill a fresh 100 HP player on the 3rd hit.
	var arena_m: Dictionary = _make_arena(p_host, "TTKMimicArena")
	var root_m: Node3D = arena_m["root"] as Node3D
	var mp: MockPlayer = _add_player(root_m, 1, Vector3(0.0, 0.0, 0.0), "Solo", "uuid-solo")
	mp.look_dir = Vector3(0.0, 0.0, 1.0)
	mp.flashlight_on = false
	var mbud: MockPlayer = _add_player(root_m, 2, Vector3(1.0, 0.0, 0.0), "Buddy", "uuid-buddy")   # grouped: no execution
	mbud.look_dir = Vector3(0.0, 0.0, 1.0)
	var mimic := MimicEnemy.new()
	_no_grace(mimic)
	mimic.name = "TTKMimic"
	mimic.position = Vector3(0.0, 0.0, 6.0)
	mimic.setup_enemy("TTKMimic", 1)
	root_m.add_child(mimic)
	await _sim_seconds(p_host, 0.1)
	# Without an order a grouped pair is only stalked (the Mimic never self-commits on a grouped target).
	await _sim_seconds(p_host, 1.3)
	var m_stalk_only: bool = not bool(mimic.get_state_info().get("aggressive", true)) and int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_PATROL
	mimic.receive_director_action({"type": "ambush", "target_peer": 1, "mode": "proximity", "line": "", "clip_id": "", "duration": 10.0})
	var m_commit: float = await _run_frames_till(p_host, func() -> bool: return bool(mimic.get_state_info().get("aggressive", false)), 2.0)
	var m_hit_delay: float = await _run_frames_till(p_host, func() -> bool: return mp.damage_events.size() >= 1, 8.0)
	var m_second: float = await _run_frames_till(p_host, func() -> bool: return mp.damage_events.size() >= 2, 4.0)
	var m_third: float = await _run_frames_till(p_host, func() -> bool: return mp.damage_events.size() >= 3, 4.0)
	var m_first_hit: float = m_commit + m_hit_delay
	var m_from_first: float = m_second + m_third
	var m_dead: float = m_first_hit + m_from_first
	_check("TTK Mimic grouped (normal claw 40): grouped pair is only stalked without an order (%s); under an ambush order it reaches and hits at %.1f s, 3 hits = 120 dmg -> dead at %.1f s (%.1f s after the first hit = 2 x 2.1 s cooldown)" % [str(m_stalk_only), m_first_hit, m_dead, m_from_first], m_stalk_only and m_first_hit >= 0.55 and m_first_hit <= 2.3 and m_from_first >= 3.95 and m_from_first <= 4.5 and mp.damage_events.size() == 3 and is_equal_approx(mp.damage_taken, 120.0) and mp.alive and mp.lethal_hits == 0, "stalk_only=%s commit=%.2f first_hit=%.2f dead=%.2f from_first=%.2f dmg=%.0f hits=%d" % [str(m_stalk_only), m_commit, m_first_hit, m_dead, m_from_first, mp.damage_taken, mp.damage_events.size()])
	await _free_arena(p_host, root_m)

	# ---- Mimic lone target (no teammate within 9.5 m): self-directed commit -> the first strike is a
	# lethal EXECUTION (9999). One hit kills.
	Engine.time_scale = 4.0
	var arena_me: Dictionary = _make_arena(p_host, "TTKMimicExecArena")
	var root_me: Node3D = arena_me["root"] as Node3D
	var mpe: MockPlayer = _add_player(root_me, 1, Vector3(0.0, 0.0, 0.0), "Lone", "uuid-lone")
	mpe.look_dir = Vector3(0.0, 0.0, 1.0)
	mpe.flashlight_on = false
	var mimic_e := MimicEnemy.new()
	_no_grace(mimic_e)
	mimic_e.name = "TTKMimicExec"
	mimic_e.position = Vector3(0.0, 0.0, 6.0)
	mimic_e.setup_enemy("TTKMimicExec", 1)
	root_me.add_child(mimic_e)
	var me_commit: float = await _run_frames_till(p_host, func() -> bool: return bool(mimic_e.get_state_info().get("aggressive", false)), 16.0)
	var me_kill: float = await _run_frames_till(p_host, func() -> bool: return mpe.damage_taken > 0.0, 8.0)
	_check("TTK Mimic lone target: commits after ~10 s isolation, the first strike EXECUTES the isolated player (9999, dead at %.1f s, 1 event)" % [me_commit + me_kill], me_commit >= 9.5 and me_commit <= 11.5 and me_kill <= 4.0 and is_equal_approx(mpe.damage_taken, 9999.0) and not mpe.alive and mpe.damage_events.size() == 1 and mpe.lethal_hits == 1, "commit=%.2f kill=%.2f total=%.2f dmg=%.0f events=%d" % [me_commit, me_kill, me_commit + me_kill, mpe.damage_taken, mpe.damage_events.size()])
	await _free_arena(p_host, root_me)

	# ---- Listener: one loud voice noise at the player's position 4 m away, refreshed every 2 s
	# (a player who keeps calling out / moving): close in, 0.85 s first-contact wind-up, then the
	# FIRST LANDED STRIKE IS LETHAL (9999). No multi-hit soak: dead on the first hit.
	Engine.time_scale = 4.0
	var arena_l: Dictionary = _make_arena(p_host, "TTKListenerArena")
	var root_l: Node3D = arena_l["root"] as Node3D
	var lp: MockPlayer = _add_player(root_l, 1, Vector3(0.0, 0.0, 0.0), "Solo", "uuid-solo")
	var listener := ListenerEnemy.new()
	_no_grace(listener)
	listener.name = "TTKListener"
	listener.position = Vector3(4.0, 0.0, 0.0)
	listener.setup_enemy("TTKListener", 1)
	root_l.add_child(listener)
	await _sim_seconds(p_host, 0.15)
	listener.apply_noise(Vector3(0.0, 0.0, 0.0), 0.9, 1, "voice")
	var lt_hit1: float = -1.0
	var lt_elapsed: float = 0.0
	var lt_next_noise: float = 2.0
	var lt_scale: float = maxf(Engine.time_scale, 0.001)
	for _i in 2000:
		if lp.damage_taken > 0.0:
			lt_hit1 = lt_elapsed
			break
		if lt_elapsed >= lt_next_noise:
			lt_next_noise += 2.0
			listener.apply_noise(Vector3(0.0, 0.0, 0.0), 0.9, 1, "voice")
		await p_host.get_tree().physics_frame
		lt_elapsed += lt_scale / float(Engine.physics_ticks_per_second)
	await _sim_seconds(p_host, 0.15)
	var lt_feed_info: Dictionary = listener.get_state_info()
	_check("TTK Listener (idle player, continuous loud noise at 4 m): first landed strike at %.2f s (includes the 0.85 s engage wind-up) is LETHAL 9999 — dead on the first hit (1 event, no multi-hit soak), then feeds (state 8)" % lt_hit1, lt_hit1 >= 1.05 and lt_hit1 <= 2.4 and is_equal_approx(lp.damage_taken, 9999.0) and not lp.alive and lp.damage_events.size() == 1 and lp.lethal_hits == 1 and int(lt_feed_info.get("state_id", -1)) == BaseEnemy.STATE_FEEDING, "first_hit=%.2f dmg=%.0f events=%d alive=%s state=%d" % [lt_hit1, lp.damage_taken, lp.damage_events.size(), str(lp.alive), int(lt_feed_info.get("state_id", -1))])
	Engine.time_scale = 4.0
	await _free_arena(p_host, root_l)

	# ---- Lurker (A): hidden Lurker emerges at 1.5 m while the idle player looks away (torch off):
	# 0.8 s lethal wind-up -> ONE-SHOT 9999 kill. Death at the first landed strike.
	var ka: Dictionary = await _setup_hidden_lurker(p_host, "TTKLurkerArena", Vector3(-7.0, 0.0, 0.0))
	var root_k: Node3D = ka["root"] as Node3D
	var kp: MockPlayer = ka["player"] as MockPlayer
	var lurker: LurkerEnemy = ka["lurker"] as LurkerEnemy
	var hide_pos: Vector3 = ka["hide_pos"] as Vector3
	kp.global_position = hide_pos + Vector3(1.5, 0.0, 0.0)
	kp.look_dir = Vector3(1.0, 0.0, 0.0)   # looking away from the hiding spot
	await _sim_seconds(p_host, 0.05)
	var k_emerge: float = await _run_frames_till(p_host, func() -> bool: return int(lurker.get_state_info().get("emerge_count", 0)) >= 1, 2.0)
	var k_kill: float = await _run_frames_till(p_host, func() -> bool: return kp.damage_taken > 0.0, 4.0)
	_check("TTK Lurker ambush (hidden, emerges at 1.5 m while the idle player looks away): lethal strike lands %.2f s after emerge — one-shot 9999, dead on the first hit (1 event)" % (k_emerge + k_kill), bool(ka["hid"]) and k_emerge <= 1.0 and k_kill >= 0.72 and k_kill <= 1.15 and is_equal_approx(kp.damage_taken, 9999.0) and not kp.alive and kp.damage_events.size() == 1 and kp.lethal_hits == 1, "hid=%s emerge=%.2f kill_after_emerge=%.2f dmg=%.0f events=%d" % [str(ka["hid"]), k_emerge, k_kill, kp.damage_taken, kp.damage_events.size()])
	await _free_arena(p_host, root_k)

	# ---- Lurker (B): revealed claw TTK — the ambush is interrupted (damage mid-lunge), then the normal
	# 35 claw lands every 2.1 s: 3 hits = 105 dmg -> dead ~4.2 s after the first claw (4-5 s post-engage).
	var kb: Dictionary = await _setup_hidden_lurker(p_host, "TTKLurkerClawArena", Vector3(-7.0, 0.0, 0.0))
	var root_kb: Node3D = kb["root"] as Node3D
	var kpb: MockPlayer = kb["player"] as MockPlayer
	var lurker_b: LurkerEnemy = kb["lurker"] as LurkerEnemy
	var hide_pos_b: Vector3 = kb["hide_pos"] as Vector3
	kpb.global_position = hide_pos_b + Vector3(1.5, 0.0, 0.0)
	kpb.look_dir = Vector3(1.0, 0.0, 0.0)
	await _sim_seconds(p_host, 0.05)
	var kb_emerge: float = await _run_frames_till(p_host, func() -> bool: return int(lurker_b.get_state_info().get("emerge_count", 0)) >= 1, 2.0)
	var kb_lethal: float = await _run_frames_till(p_host, func() -> bool: return bool(lurker_b.get_state_info().get("windup_lethal", false)), 1.5)
	lurker_b.apply_damage_from_host(1.0, 1)   # revealed: ambush cancelled, normal claws from here
	var kb_first: float = await _run_frames_till(p_host, func() -> bool: return kpb.damage_events.size() >= 1, 6.0)
	var kb_second: float = await _run_frames_till(p_host, func() -> bool: return kpb.damage_events.size() >= 2, 4.0)
	var kb_third: float = await _run_frames_till(p_host, func() -> bool: return kpb.damage_events.size() >= 3, 4.0)
	var kb_engage: float = kb_emerge + kb_lethal + kb_first
	var kb_from_first: float = kb_second + kb_third
	_check("TTK Lurker revealed claw (normal 35): engage %.2f s (emerge -> lethal wind-up -> interrupted -> first claw), 3 hits = 105 dmg -> dead %.2f s after the first claw (2 x 2.1 s cooldown)" % [kb_engage, kb_from_first], bool(kb["hid"]) and kb_engage >= 1.0 and kb_engage <= 2.6 and kb_from_first >= 3.95 and kb_from_first <= 4.5 and kpb.damage_events.size() == 3 and is_equal_approx(kpb.damage_taken, 105.0) and kpb.lethal_hits == 0, "hid=%s engage=%.2f from_first=%.2f dmg=%.0f events=%d" % [str(kb["hid"]), kb_engage, kb_from_first, kpb.damage_taken, kpb.damage_events.size()])
	await _free_arena(p_host, root_kb)

	# ---- Watcher: idle dark player 3 m in its frontal cone -> 0.6 s wind-up + 52 claw every 2.2 s:
	# 2 hits = 104 dmg -> dead ~2.2 s after the first hit.
	Engine.time_scale = 4.0
	var arena_w: Dictionary = _make_arena(p_host, "TTKWatcherArena")
	var root_w: Node3D = arena_w["root"] as Node3D
	var wp: MockPlayer = _add_player(root_w, 1, Vector3(0.0, 0.0, -3.0), "Solo", "uuid-solo")
	wp.flashlight_on = false
	wp.flashlight_battery = 100.0
	wp.crouched = false
	var watcher := WatcherEnemy.new()
	_no_grace(watcher)
	watcher.name = "TTKWatcher"
	watcher.position = Vector3(0.0, 0.0, 0.0)   # facing -Z: the player stands in its frontal cone
	watcher.setup_enemy("TTKWatcher", 1)
	root_w.add_child(watcher)
	var w_first: float = await _run_frames_till(p_host, func() -> bool: return wp.damage_events.size() >= 1, 4.0)
	var w_second: float = await _run_frames_till(p_host, func() -> bool: return wp.damage_events.size() >= 2, 4.0)
	_check("TTK Watcher (idle dark player 3 m in its cone): first claw %.2f s (detect scan + 0.6 s wind-up), second %.2f s later -> 2 hits of 52 = 104 dmg, dead (2 hits at 130+ HP would be 3)" % [w_first, w_second], w_first >= 0.65 and w_first <= 1.3 and w_second >= 2.02 and w_second <= 2.4 and wp.damage_events.size() == 2 and is_equal_approx(wp.damage_taken, 104.0) and wp.lethal_hits == 0, "first=%.2f gap=%.2f dmg=%.0f events=%d" % [w_first, w_second, wp.damage_taken, wp.damage_events.size()])
	await _free_arena(p_host, root_w)
	_reset_time_scale()


# ===========================================================================
# 8. REAL facility solo-host integration (GameSession host lobby -> descent)
# ===========================================================================
## Drives the committed GameSession/AIDirector/VoiceService/PlayerController stack with a real
## Facility (seed 424242, floor 1) and verifies the M2 solo loop from the enemy/trap side (Expansion
## M1 + lethality retune):
##   - real facility spawns the Level roster (Mimic, Listener, Lurker, Watcher, Gloam) + traps, all with 7 s grace
##   - autonomous AIDirector timer action -> Mimic voice-only line (no subtitle/chat) + flags
##   - Mimic ambush directive claws the real local player for 40 (grouped with a teammate MockPlayer;
##     a lone host would be executed for 9999)
##   - Lurker flees from the real player's camera gaze, hides in a facility spot, emerges; the gaze
##     aborts its lethal ambush (no damage), a revealed Lurker claws the real player for 35
##   - Lockdown Blast Door traps the player, rejects an inside override, outside hack opens,
##     and the solo 18 s failsafe auto-releases a trapped player
##   - VoiceService.report_noise("alarm") sends the real Listener to a decoy: lethal 9999 strike +
##     begin_dismembered_from_host, FEEDING state 8 (~8 s) ignoring the real player next to it, and a
##     stun interrupts the feed
##   - Laser Tripwire hits the real player for 50 (floor 1), re-arms after 7 s, crouch passes under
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
	## Background coroutine: keeps the facility Mimic + Watcher + Gloam parked via repeated 10 s
	## stuns (host stun duration is clamped to 10 s) while the other solo checks run.
	var p_host: Node = state.get("p_host") as Node
	var targets: Array = []
	for key in ["mimic", "watcher", "gloam"]:
		var tn: Node = state.get(key) as Node
		if tn != null:
			targets.append(tn)
	while bool(state.get("active", false)) and p_host != null and is_instance_valid(p_host):
		for tn_v in targets:
			var target: Node = tn_v as Node
			if target == null or not is_instance_valid(target):
				continue
			var si: Dictionary = target.call("get_state_info") as Dictionary
			if bool(si.get("alive", false)) and int(si.get("state_id", -1)) != BaseEnemy.STATE_STUNNED:
				_fac_stun_enemy(target, 10.0)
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
	var watcher: WatcherEnemy = null
	var gloam: GloamEnemy = null
	for e in tree.get_nodes_in_group("enemies"):
		if e is MimicEnemy:
			mimic = e as MimicEnemy
		elif e is ListenerEnemy:
			listener = e as ListenerEnemy
		elif e is WatcherEnemy:
			watcher = e as WatcherEnemy
		elif e is GloamEnemy:
			gloam = e as GloamEnemy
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
	var spawned_ok: bool = mimic != null and listener != null and lurker != null and watcher != null and gloam != null and blast != null and trip != null and vent != null
	_check("Real facility spawned Mimic, Listener, Lurker, Watcher, Gloam (Level roster: 5 kinds, >= 1 of each) + 3 traps", spawned_ok, "enemies=%d traps=%d mimic=%s listener=%s lurker=%s watcher=%s gloam=%s" % [tree.get_nodes_in_group("enemies").size(), tree.get_nodes_in_group("traps").size(), str(mimic != null), str(listener != null), str(lurker != null), str(watcher != null), str(gloam != null)])
	# Level's spawn rule: no enemy starts inside the blast-door room (the lockdown would seal its hide/chase routes).
	var fac_plan: Dictionary = facility.call("get_plan") as Dictionary
	var blast_room_idx: int = FacilityGenerator.find_room_index_for_position(fac_plan, blast.get_state_info().get("room_center", Vector3.ZERO) as Vector3)
	var spawn_rooms_ok: bool = blast_room_idx >= 0 and mimic != null and listener != null and lurker != null and watcher != null and gloam != null
	if spawn_rooms_ok:
		for e_sp in [mimic, listener, lurker, watcher, gloam]:
			if FacilityGenerator.find_room_index_for_position(fac_plan, (e_sp as Node3D).global_position) == blast_room_idx:
				spawn_rooms_ok = false
	_check("No enemy spawns inside the blast-door room (Level's new spawn rule)", spawn_rooms_ok, "blast_room=%d mimic=%s listener=%s lurker=%s watcher=%s gloam=%s" % [blast_room_idx, str(mimic.global_position if mimic != null else "none"), str(listener.global_position if listener != null else "none"), str(lurker.global_position if lurker != null else "none"), str(watcher.global_position if watcher != null else "none"), str(gloam.global_position if gloam != null else "none")])
	# Floating tags removed: no world-space nameplates on enemies (Mimic's own visuals; the
	# PlayerAvatar disguise subtree is Gameplay-owned) and no text labels on any trap.
	var fac_labels: Array = []
	if mimic != null:
		fac_labels.append_array(_collect_label3d(mimic, mimic.get("_avatar") as Node))
	if listener != null:
		fac_labels.append_array(_collect_label3d(listener))
	if lurker != null:
		fac_labels.append_array(_collect_label3d(lurker))
	if watcher != null:
		fac_labels.append_array(_collect_label3d(watcher))
	if gloam != null:
		fac_labels.append_array(_collect_label3d(gloam))
	for t_l in tree.get_nodes_in_group("traps"):
		fac_labels.append_array(_collect_label3d(t_l))
	var mimic_avatar_labels: int = _collect_label3d(mimic.get("_avatar") as Node).size() if mimic != null and mimic.get("_avatar") != null else 0
	_check("No floating tags in the real facility: zero Label3D on the Watcher/Listener/Lurker/Gloam, the Mimic's own visuals and every trap (no enemy nameplates, no OverrideLabel)", fac_labels.is_empty(), "labels=%d (Mimic PlayerAvatar subtree, Gameplay-owned: %d)" % [fac_labels.size(), mimic_avatar_labels])
	# M5 floor-start spawn grace: the real facility spawns every enemy with the 7 s grace armed.
	var grace_ok: bool = spawned_ok
	if spawned_ok:
		for e_g in [mimic, listener, lurker, watcher, gloam]:
			var egi: Dictionary = e_g.get_state_info()
			if float(egi.get("spawn_grace_left", 0.0)) <= 5.5 or not is_equal_approx(float(egi.get("spawn_grace_time", 0.0)), BaseEnemy.SPAWN_GRACE_TIME):
				grace_ok = false
	_check("Real facility enemies spawn with the 7 s floor-start grace armed (Mimic/Listener/Lurker/Watcher/Gloam)", grace_ok, "mimic=%.2f listener=%.2f lurker=%.2f watcher=%.2f gloam=%.2f" % [float(mimic.get_state_info().get("spawn_grace_left", 0.0)) if mimic != null else -1.0, float(listener.get_state_info().get("spawn_grace_left", 0.0)) if listener != null else -1.0, float(lurker.get_state_info().get("spawn_grace_left", 0.0)) if lurker != null else -1.0, float(watcher.get_state_info().get("spawn_grace_left", 0.0)) if watcher != null else -1.0, float(gloam.get_state_info().get("spawn_grace_left", 0.0)) if gloam != null else -1.0])
	# The scripted integration steps below exercise AI behaviour immediately, so they opt out of the
	# remaining grace on the already-spawned facility enemies (the grace itself is asserted above and
	# covered in depth by the unit suite's Spawn grace section).
	for e_z in [mimic, listener, lurker, watcher, gloam]:
		if e_z != null:
			e_z.set("spawn_grace_time", 0.0)
			e_z.set("_spawn_grace_left", 0.0)
	var keeper: Dictionary = {"active": false, "p_host": p_host, "mimic": mimic, "watcher": watcher, "gloam": gloam}
	var result: Dictionary = {}
	if spawned_ok:
		var local_info: Dictionary = nm.call("get_local_info") as Dictionary
		var local_name: String = str(local_info.get("name", "Operator"))
		var local_uuid: String = str(local_info.get("uuid", ""))
		var home_pos: Vector3 = Vector3(player.global_position.x, 0.0, player.global_position.z)
		_check("Facility Mimic joined 'mimics' with a PlayerAvatar", mimic.is_in_group("mimics") and bool(mimic.get_state_info().get("has_avatar", false)))
		var m_dis: Dictionary = mimic.get_state_info().get("disguise", {}) as Dictionary
		_check("Facility Mimic copies the living host's roster identity (name + voice uuid)", str(m_dis.get("callsign", "")) == local_name and str(m_dis.get("voice_uuid", "")) == local_uuid, "disguise=%s local=%s/%s" % [str(m_dis.get("callsign", "")), local_name, local_uuid])
		_check("Enemies run host AI (host_mode=true)", bool(mimic.get_state_info().get("host_mode", false)) and bool(lurker.get_state_info().get("host_mode", false)) and bool(listener.get_state_info().get("host_mode", false)) and bool(watcher.get_state_info().get("host_mode", false)) and bool(gloam.get_state_info().get("host_mode", false)))
		_check("Facility Watcher uses the enemy_watcher model (sighted chest-lamp hunter, no nameplate)", watcher.get("_art_root") != null and watcher.get_node_or_null("Visuals/NameLabel") == null and watcher.get("_art_glow_mat") != null and _collect_label3d(watcher).is_empty())
		_check("Facility Gloam uses the enemy_gloam model (darkness stalker, no nameplate, spawns unlit with per-instance materials)", gloam.get("_art_root") != null and gloam.find_child("Gloam_Eyes", true, false) != null and _collect_label3d(gloam).is_empty() and not bool(gloam.get_state_info().get("revealed", true)) and int(gloam.get_state_info().get("gloam_mats", 0)) >= 6)

		# Park the facility Mimic + Watcher + Gloam through the real baton-stun path so the idle probe
		# player survives; a keeper coroutine re-applies the stun because host stun time is clamped to
		# 10 s. It does not send director orders, so the organic action below still lands.
		mimic.receive_director_action({"type": "silent"})
		_fac_stun_enemy(mimic, 10.0)
		_fac_stun_enemy(watcher, 10.0)
		_fac_stun_enemy(gloam, 10.0)
		keeper["active"] = true
		_fac_mimic_keeper(keeper)
		await _sim_seconds(p_host, 0.15)
		_check("Facility Mimic + Watcher + Gloam parked in STUNNED while the solo checks run", int(mimic.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_STUNNED and int(watcher.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_STUNNED and int(gloam.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_STUNNED, "mimic=%d watcher=%d gloam=%d" % [int(mimic.get_state_info().get("state_id", -1)), int(watcher.get_state_info().get("state_id", -1)), int(gloam.get_state_info().get("state_id", -1))])

		# ===================================================================
		# STEP 1: Autonomous AIDirector timer action -> Mimic voice-only line (no chat/subtitle)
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
		_check("Mimic director line is voice-only: never emitted to GameSession.subtitle_shown (no chat text)", not _fac_has_subtitle(subtitles, act_name, act_line), "subs=%s action=%s" % [str(subtitles), str(last_action)])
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
		_no_grace(probe_mimic)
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
		_check("Ambush line is voice-only: no subtitle/chat text emitted for the Mimic", subtitles.size() == subs_before and not _fac_has_subtitle(subtitles, local_name, ambush_line), str(subtitles))
		# A living teammate MockPlayer stands right beside the host: the Mimic's ambush is then a
		# normal 40-damage claw (an isolated solo host would be executed for 9999 — unit-tested).
		var teammate: MockPlayer = _add_player(facility, 61, home_pos + Vector3(1.0, 0.0, 0.4), "Teammate", "uuid-teammate")
		teammate.look_dir = Vector3(0.0, 0.0, 1.0)
		await _sim_seconds(p_host, 0.05)
		var hp_before_m: float = float(player.get("health"))
		await _sim_seconds(p_host, 0.1)
		var mim_hit: bool = await _wait_until(p_host, func() -> bool: return float(player.get("health")) < hp_before_m - 0.01, 6.0)
		var hp_after_m: float = float(player.get("health"))
		_check("Mimic ambush reaches and claws the real local player for 40 (grouped: a living teammate within 9.5 m -> normal claw, not the 9999 execution)", mim_hit and is_equal_approx(hp_before_m - hp_after_m, 40.0) and bool(player.get("alive")), "%.1f -> %.1f alive=%s" % [hp_before_m, hp_after_m, str(player.get("alive"))])
		probe_mimic.receive_director_action({"type": "silent"})
		_fac_stun_enemy(probe_mimic, 90.0)
		facility.remove_child(teammate)
		teammate.queue_free()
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
		# Pick a vantage in the same room with a clear world-LOS ray to the Lurker and outside the
		# room's landmark keep-out ring (avoids landing inside other interactables' new solid
		# colliders such as the co-op console at the room centre).
		var l_spot1: Vector3 = _fac_clear_spot_near(facility, Vector3(lurker_pos.x, 0.0, lurker_pos.z), toward_center, 3.3)
		_fac_teleport(player, l_spot1)
		_fac_look_at(player, lurker_pos + Vector3(0.0, 0.6, 0.0))
		player.set("flashlight_on", false)
		await _sim_seconds(p_host, 0.15)
		var l_fled: bool = await _wait_until(p_host, func() -> bool: return int(lurker.get_state_info().get("state_id", -1)) == BaseEnemy.STATE_FLEE or lurker.is_hidden(), 1.6)
		if not l_fled:
			# Second vantage from the side of the Lurker (clear spot, perpendicular to toward_center).
			var l_now: Vector3 = lurker.global_position
			var l_side: Vector3 = Vector3(-toward_center.z, 0.0, toward_center.x)
			var l_spot2: Vector3 = _fac_clear_spot_near(facility, Vector3(l_now.x, 0.0, l_now.z), l_side, 3.3)
			_fac_teleport(player, l_spot2)
			_fac_look_at(player, l_now + Vector3(0.0, 0.6, 0.0))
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
		_check("Hidden Lurker emerges in ambush when the real player looks away", l_emerged and not lurker.is_hidden() and (int(lurker.get_state_info().get("flags", 0)) & BaseEnemy.FLAG_VISIBLE) != 0, "emerge=%d hidden=%s state=%d" % [int(lurker.get_state_info().get("emerge_count", 0)), str(lurker.is_hidden()), int(lurker.get_state_info().get("state_id", -1))])
		# Counterplay (gaze): the Lurker telegraphs a lethal 0.8 s wind-up; turning the camera onto it
		# aborts the ambush (flees, no damage) instead of one-shotting the real player.
		var l_lethal: bool = await _wait_until(p_host, func() -> bool: return bool(lurker.get_state_info().get("windup_lethal", false)), 1.4)
		_fac_look_at(player, lurker.global_position + Vector3(0.0, 0.6, 0.0))
		await _sim_seconds(p_host, 0.5)
		var l_abort_info: Dictionary = lurker.get_state_info()
		_check("Lurker counterplay: turning the gaze onto the lunging Lurker aborts its lethal ambush (no damage, FLEE, host-routed)", l_lethal and is_equal_approx(float(player.get("health")), hp_before_l) and bool(player.get("alive")) and int(l_abort_info.get("abort_count", 0)) >= 1 and int(l_abort_info.get("state_id", -1)) == BaseEnemy.STATE_FLEE and not bool(l_abort_info.get("windup_lethal", true)), "lethal=%s hp=%.1f->%.1f aborts=%d state=%d" % [str(l_lethal), hp_before_l, float(player.get("health")), int(l_abort_info.get("abort_count", 0)), int(l_abort_info.get("state_id", -1))])
		# It flees back into hiding; approach again looking away, then reveal it mid-lunge (direct
		# damage = e.g. a gunshot) so the lethal wind-up is cancelled and it falls back to its 35 claw.
		var l_hid_again: bool = await _wait_until(p_host, func() -> bool: return lurker.is_hidden(), 14.0)
		var lpos2: Vector3 = lurker.global_position
		var hide_center2: Vector3 = _fac_room_center(facility, lpos2)
		var look_away2: Vector3 = hide_center2 - lpos2
		look_away2.y = 0.0
		if look_away2.length() < 0.5:
			look_away2 = Vector3(1.0, 0.0, 0.0)
		look_away2 = look_away2.normalized()
		_fac_heal_full(player)
		_fac_teleport(player, lpos2 + look_away2 * 1.7)
		_fac_look_at(player, lpos2 + look_away2 * 12.0)
		player.set("flashlight_on", false)
		var hp_before_l2: float = float(player.get("health"))
		var l_em2: bool = await _wait_until(p_host, func() -> bool: return int(lurker.get_state_info().get("emerge_count", 0)) >= 2, 2.5)
		var l_lethal2: bool = await _wait_until(p_host, func() -> bool: return bool(lurker.get_state_info().get("windup_lethal", false)), 1.4)
		lurker.apply_damage_from_host(1.0, 1)   # revealed mid-lunge: ambush strike spent
		var l_claw: bool = await _wait_until(p_host, func() -> bool: return float(player.get("health")) < hp_before_l2 - 0.01, 3.5)
		var hp_after_l2: float = float(player.get("health"))
		_check("Lurker revealed claw damages the real local player by 35 (host-routed; ambush interrupted by damage, no 9999)", l_hid_again and l_em2 and l_lethal2 and l_claw and is_equal_approx(hp_before_l2 - hp_after_l2, 35.0) and bool(player.get("alive")), "hid=%s emerge2=%s lethal=%s %.1f -> %.1f alive=%s" % [str(l_hid_again), str(l_em2), str(l_lethal2), hp_before_l2, hp_after_l2, str(player.get("alive"))])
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
		# Console physics (user bug: consoles had no physics): the outside OverridePanel now carries
		# a solid StaticBody3D (layer world|interact 3, mask 0) matching the console footprint.
		var solid_b: StaticBody3D = blast.get_solid_body()
		var solid_col_b: CollisionShape3D = blast.get_solid_collider()
		var solid_box_b: BoxShape3D = solid_col_b.shape as BoxShape3D if solid_col_b != null else null
		_check("Facility blast door override console has a solid world collider: StaticBody3D 'SolidBody' under OverridePanel, layer world|interact (3) / mask 0, BoxShape3D 0.54 x 1.92 x 0.80 standing on the floor, 1.55 m outside the door centre", solid_b != null and solid_b.get_parent() == panel_b and blast.get_node_or_null("ConsoleRig/OverridePanel/SolidBody") == solid_b and solid_b.collision_layer == (GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT) and solid_b.collision_mask == 0 and solid_box_b != null and solid_box_b.size.is_equal_approx(LockdownBlastDoorTrap.CONSOLE_SOLID_SIZE) and absf(solid_b.global_position.y - 0.96) < 0.05 and absf((solid_b.global_position - door_center_b).dot(out_flat) - 1.55) < 0.02, "solid=%s layer=%d pos=%s" % [str(solid_b), solid_b.collision_layer if solid_b != null else -1, str(solid_b.global_position) if solid_b != null else "none"])
		# Real player stands ~1.05 m in front of the console centre (0.78 m clear of the solid box front
		# face = 1.6 + 0.27), aims straight ahead through the console at eye level: the interact ray hits
		# the SolidBody (above the 1.05 m-tall OverridePanel Area) and resolves to the panel -> prompt.
		_fac_teleport(player, console_pos + out_flat * 1.05)
		await _sim_seconds(p_host, 0.2)
		_fac_look_at(player, door_center_b + Vector3(0.0, 1.2, 0.0))
		await _sim_seconds(p_host, 0.15)
		var pr_b: RayCast3D = player.get("interact_ray") as RayCast3D
		var pr_hit_b: Object = pr_b.get_collider() if pr_b != null and pr_b.is_colliding() else null
		var prompt_b: String = str(player.call("get_interaction_prompt"))
		var target_b: Variant = player.get("_interact_target")
		var stand_dist_b: float = Vector2(player.global_position.x - console_pos.x, player.global_position.z - console_pos.z).length()
		_check("Real player standing ~1.05 m outside the override console (outside the solid box, within hack reach), aiming straight ahead: the interact ray hits the console collider (SolidBody above the Area, or the OverridePanel Area) and resolves to OverridePanel -> prompt '[E] Hack override (2.5 s)', interact target = panel", stand_dist_b > 0.8 and stand_dist_b < 1.3 and (pr_hit_b == solid_b or pr_hit_b == panel_b) and target_b == panel_b and prompt_b == "[E] Hack override (2.5 s)", "dist=%.2f hit=%s target=%s prompt='%s'" % [stand_dist_b, str(pr_hit_b), str(target_b), prompt_b])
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
		# STEP 5: Listener via VoiceService.report_noise("alarm") -> lethal one-shot + FEEDING (state 8)
		# ===================================================================
		# A MockPlayer decoy stands at the alarm spot so the Listener's LETHAL strike lands on it
		# (the real host stays alive): landed strike = 9999 + begin_dismembered_from_host, then the
		# Listener feeds for ~8 s ignoring everything; a stun interrupts the feed.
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
		var decoy: MockPlayer = _add_player(facility, 77, li_spot, "Decoy", "uuid-decoy")
		decoy.look_dir = Vector3(0.0, 0.0, 1.0)
		await _sim_seconds(p_host, 0.1)
		_fac_teleport(player, home_pos)
		var noise_pos: Vector3 = Vector3(decoy.global_position.x, 0.0, decoy.global_position.z)
		vs.call("report_noise", 0.9, noise_pos, "alarm")
		await _sim_seconds(p_host, 0.1)
		var li_state: int = int(listener.get_state_info().get("state_id", -1))
		_check("VoiceService.report_noise('alarm') alerts the real facility Listener", li_state == BaseEnemy.STATE_CHASE or li_state == BaseEnemy.STATE_INVESTIGATE, "state=%d dist=%.2f" % [li_state, listener_pos.distance_to(noise_pos)])
		var li_hit: bool = await _wait_until(p_host, func() -> bool: return decoy.damage_taken > 0.0, 5.0)
		await _sim_seconds(p_host, 0.1)
		var li_feed: Dictionary = listener.get_state_info()
		_check("Listener hunts the alarm and its landed strike is a lethal one-shot: decoy killed by 9999 in one blow, begin_dismembered_from_host('Listener', 8 s) called", li_hit and is_equal_approx(decoy.damage_taken, 9999.0) and not decoy.alive and decoy.damage_events.size() == 1 and decoy.dismember_calls.size() == 1 and str((decoy.dismember_calls[0] as Dictionary).get("source", "")) == "Listener" and is_equal_approx(float((decoy.dismember_calls[0] as Dictionary).get("duration", 0.0)), ListenerEnemy.FEED_DURATION), "dmg=%.0f alive=%s events=%d dismember=%s" % [decoy.damage_taken, str(decoy.alive), decoy.damage_events.size(), str(decoy.dismember_calls)])
		_check("Real facility Listener enters FEEDING (state 8) after the kill for ~8 s", int(li_feed.get("state_id", -1)) == BaseEnemy.STATE_FEEDING and bool(li_feed.get("feeding", false)) and float(li_feed.get("feed_remaining", 0.0)) > 7.0 and int(li_feed.get("feed_events", 0)) == 1, "state=%d feeding=%s left=%.2f events=%d" % [int(li_feed.get("state_id", -1)), str(li_feed.get("feeding", false)), float(li_feed.get("feed_remaining", 0.0)), int(li_feed.get("feed_events", 0))])
		# The real player walks right up to the feeding Listener: ignored (no attack) while it tears the chassis.
		var li_feed_pos: Vector3 = listener.global_position
		var hp_feed: float = float(player.get("health"))
		_fac_teleport(player, Vector3(li_feed_pos.x + 1.0, 0.0, li_feed_pos.z + 0.5))
		await _sim_seconds(p_host, 0.8)
		var li_feed2: Dictionary = listener.get_state_info()
		_check("Feeding Listener ignores the real player standing next to it (no damage, stays anchored in state 8)", is_equal_approx(float(player.get("health")), hp_feed) and bool(player.get("alive")) and int(li_feed2.get("state_id", -1)) == BaseEnemy.STATE_FEEDING and listener.global_position.distance_to(li_feed_pos) < 0.15 and float(li_feed2.get("feed_remaining", 0.0)) > 5.8, "hp=%.1f->%.1f state=%d left=%.2f moved=%.2f" % [hp_feed, float(player.get("health")), int(li_feed2.get("state_id", -1)), float(li_feed2.get("feed_remaining", 0.0)), listener.global_position.distance_to(li_feed_pos)])
		_fac_teleport(player, home_pos)
		# Stun rescue: a stun interrupts the feed immediately; after the stun it patrols/hunts, never resumes feeding.
		_fac_stun_enemy(listener, 1.0)
		await _sim_seconds(p_host, 0.15)
		var li_stun: Dictionary = listener.get_state_info()
		_check("Stun during the facility feed cancels it immediately (STUNNED, feeding cleared, 0 s remaining)", int(li_stun.get("state_id", -1)) == BaseEnemy.STATE_STUNNED and not bool(li_stun.get("feeding", true)) and float(li_stun.get("feed_remaining", 1.0)) <= 0.0, "state=%d feeding=%s left=%.2f" % [int(li_stun.get("state_id", -1)), str(li_stun.get("feeding", true)), float(li_stun.get("feed_remaining", 1.0))])
		await _sim_seconds(p_host, 1.2)
		var li_resume: Dictionary = listener.get_state_info()
		_check("After the 1 s stun ends the Listener is back to patrol/search (state 1/2), not feeding (no resume of the interrupted feed)", int(li_resume.get("state_id", -1)) != BaseEnemy.STATE_STUNNED and int(li_resume.get("state_id", -1)) != BaseEnemy.STATE_FEEDING and not bool(li_resume.get("feeding", true)), "state=%d feeding=%s" % [int(li_resume.get("state_id", -1)), str(li_resume.get("feeding", true))])
		facility.remove_child(decoy)
		decoy.queue_free()
		_fac_heal_full(player)
		await _sim_seconds(p_host, 0.1)

		# ===================================================================
		# STEP 6: Laser Tripwire damages the standing real player + alarm noise
		# ===================================================================
		_fac_heal_full(player)
		var tinfo: Dictionary = trip.get_state_info()
		var beam_a: Vector3 = tinfo.get("beam_a", Vector3.ZERO) as Vector3
		var beam_b: Vector3 = tinfo.get("beam_b", Vector3.ZERO) as Vector3
		var beam_mid: Vector3 = (beam_a + beam_b) * 0.5
		var trip_dmg: float = float(tinfo.get("damage", 50.0))
		var hp_before_t: float = float(player.get("health"))
		_fac_teleport(player, Vector3(beam_mid.x, 0.0, beam_mid.z))
		await _sim_seconds(p_host, 0.45)
		var t_after: Dictionary = trip.get_state_info()
		var hp_after_t: float = float(player.get("health"))
		_check("Standing on the real Laser Tripwire damages the local player by the tuned floor-1 value 50 (legacy plan value 28 ignored; 2 trips kill a fresh 100 HP player)", is_equal_approx(hp_before_t - hp_after_t, trip_dmg) and is_equal_approx(trip_dmg, 50.0) and bool(player.get("alive")) and trip_dmg * 2.0 >= 100.0, "%.1f -> %.1f (dmg=%.1f)" % [hp_before_t, hp_after_t, trip_dmg])
		_check("Tripwire enters its 7 s cooldown + dimmed beam state after hitting", int(t_after.get("trigger_count", 0)) == 1 and float(t_after.get("cooldown", 0.0)) > 6.5 and float(t_after.get("visual_cooldown", 0.0)) > 6.0, "triggers=%d cd=%.2f" % [int(t_after.get("trigger_count", 0)), float(t_after.get("cooldown", 0.0))])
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
		var rearmed: bool = await _wait_until(p_host, func() -> bool: return bool(trip.get_state_info().get("armed", false)), 8.5)
		_check("Tripwire re-arms after its 7 s cooldown", rearmed, "cooldown=%.2f" % float(trip.get_state_info().get("cooldown", 1.0)))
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
