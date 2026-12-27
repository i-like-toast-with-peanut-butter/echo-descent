class_name LevelAudio
extends RefCounted
## Echo Descent — Milestone 6.5 Level / Hub / Airlock audio helper.
##
## Owns the scene-local ambience loops, deduplicated transition cues and deterministic seeded
## ambience timers. Headless / dummy-audio safe: all playback goes through ArtAudio (which
## degrades silently for missing ids / out-of-tree parents). Parent the players under the scene
## root via `attach(scene_root)` so they are freed automatically on scene change; scenes also call
## `shutdown()` from `_exit_tree()` for an explicit stop/free + leak check.
##
## No autoload, no gameplay RNG use: the ambience schedule derives its own seeded RNGs from the
## floor plan seed + tag, so facility generation stays bit-identical.
##
## Cue map (all ids verified against ArtAudio.SOUND_IDS):
##   loops : amb_hub_hum_loop, amb_electrical_buzz_loop, amb_corridor_loop, amb_hero_drone_loop,
##           amb_airlock_hum_loop, amb_airlock_relief_loop, elevator_motor_loop
##   cues  : console_press, console_sync_confirm, cache_latch, cache_open, elevator_arrive,
##           elevator_door_open, amb_beacon_tick, amb_drip_1..3, amb_metal_groan_1..3

const HISTORY_MAX := 128
const AMBIENT_HISTORY_MAX := 64
const AMBIENT_FIRST_GAP_MIN_SCALE := 0.45
const AMBIENT_FIRST_GAP_MAX_SCALE := 0.85

## Loop ids + mix trims used by the level scenes (volumes in dB; all ids are loop-safe in ArtAudio).
##   hub     : amb_hub_hum_loop (-14, 1.5 s fade) + amb_electrical_buzz_loop (-24, 2.0 s fade)
##   facility: amb_corridor_loop (-16, 1.5 s) + amb_hero_drone_loop (-17, 2.0 s)
##   airlock : amb_airlock_hum_loop (-15, 1.8 s) + amb_airlock_relief_loop (-18, 2.0 s, Music bus)
##   lift    : elevator_motor_loop (-8, 0.2 s) at departure
const LOOPS := {
	"amb_hub_hum_loop": {"volume_db": -14.0, "fade_in": 1.5, "bus_override": ""},
	"amb_electrical_buzz_loop": {"volume_db": -24.0, "fade_in": 2.0, "bus_override": ""},
	"amb_corridor_loop": {"volume_db": -16.0, "fade_in": 1.5, "bus_override": ""},
	"amb_hero_drone_loop": {"volume_db": -17.0, "fade_in": 2.0, "bus_override": ""},
	"amb_airlock_hum_loop": {"volume_db": -15.0, "fade_in": 1.8, "bus_override": ""},
	"amb_airlock_relief_loop": {"volume_db": -18.0, "fade_in": 2.0, "bus_override": ""},
	"elevator_motor_loop": {"volume_db": -8.0, "fade_in": 0.2, "bus_override": ""},
}

const USED_LOOP_IDS: Array[String] = [
	"amb_hub_hum_loop", "amb_electrical_buzz_loop", "amb_corridor_loop", "amb_hero_drone_loop",
	"amb_airlock_hum_loop", "amb_airlock_relief_loop", "elevator_motor_loop",
]

const USED_CUE_IDS: Array[String] = [
	"console_press", "console_sync_confirm", "cache_latch", "cache_open", "elevator_arrive",
	"elevator_door_open", "amb_beacon_tick",
	"amb_drip_1", "amb_drip_2", "amb_drip_3",
	"amb_metal_groan_1", "amb_metal_groan_2", "amb_metal_groan_3",
]

var _owner: Node = null
var _loops: Dictionary = {}       # id -> AudioStreamPlayer
var _loop_meta: Dictionary = {}   # id -> {volume_db, fade_in, bus_override, parent}
var _loop_start_history: Array[String] = []   # loop ids requested (survives shutdown for diagnostics)
var _loose_players: Array = []    # out-of-tree cue players kept for deterministic test cleanup
var _cue_counts: Dictionary = {}  # id -> count
var _cue_history: Array = []      # [{id, key, spatial, position, volume_db, pitch_scale}]
var _once_keys: Dictionary = {}   # key -> true
var _shutdown: bool = false

# Deterministic seeded ambience timer state (independent gap/pick RNGs).
var _amb_active: bool = false
var _amb_min_gap: float = 4.0
var _amb_max_gap: float = 8.0
var _amb_elapsed: float = 0.0
var _amb_next_at: float = 0.0
var _amb_gap_rng: RandomNumberGenerator = null
var _amb_pick_rng: RandomNumberGenerator = null
var _amb_event_times: Array[float] = []
var _amb_events_fired: int = 0


# ---------------------------------------------------------------------------
# Static registry / deterministic seed helpers
# ---------------------------------------------------------------------------

static func all_used_ids() -> Array[String]:
	var out: Array[String] = []
	out.append_array(USED_LOOP_IDS)
	out.append_array(USED_CUE_IDS)
	return out


static func all_loop_safe() -> bool:
	for id in USED_LOOP_IDS:
		if not ArtAudio.is_loop_safe(id):
			return false
	return true


static func _seed_for(seed_value: int, floor_num: int, tag: String, salt: String) -> int:
	var h: int = hash("level_audio|%s|%s|%d|%d" % [tag, salt, seed_value, floor_num])
	return posmod(absi(h), 2147483646) + 1


static func ambient_gap_rng(seed_value: int, floor_num: int, tag: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = _seed_for(seed_value, floor_num, tag, "gap")
	return r


static func ambient_pick_rng(seed_value: int, floor_num: int, tag: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = _seed_for(seed_value, floor_num, tag, "pick")
	return r


static func _first_gap(rng: RandomNumberGenerator, min_gap: float, max_gap: float) -> float:
	return rng.randf_range(min_gap * AMBIENT_FIRST_GAP_MIN_SCALE, min_gap * AMBIENT_FIRST_GAP_MAX_SCALE)


static func _next_gap(rng: RandomNumberGenerator, min_gap: float, max_gap: float) -> float:
	return rng.randf_range(min_gap, max_gap)


## Pure deterministic event-time schedule for a seeded ambient timer:
## first event at [0.45..0.85] * min_gap, later gaps in [min_gap..max_gap], ascending, capped.
static func ambient_schedule_times(seed_value: int, floor_num: int, tag: String, min_gap: float, max_gap: float, duration: float) -> Array[float]:
	var out: Array[float] = []
	if duration <= 0.0 or min_gap <= 0.0:
		return out
	var lo: float = min_gap
	var hi: float = maxf(max_gap, min_gap)
	var rng := ambient_gap_rng(seed_value, floor_num, tag)
	var t: float = _first_gap(rng, lo, hi)
	while t <= duration + 0.000001 and out.size() < AMBIENT_HISTORY_MAX:
		out.append(t)
		t += _next_gap(rng, lo, hi)
	return out


# ---------------------------------------------------------------------------
# Lifecycle / diagnostics
# ---------------------------------------------------------------------------

func attach(scene_root: Node) -> void:
	_owner = scene_root


func is_shutdown() -> bool:
	return _shutdown


func get_loop_count() -> int:
	return _loops.size()


func get_loop_ids() -> Array:
	return _loops.keys()


func get_loop_player(id: String) -> AudioStreamPlayer:
	var p: Variant = _loops.get(id, null)
	if p == null or not is_instance_valid(p):
		return null
	return p as AudioStreamPlayer


func get_loop_meta(id: String) -> Dictionary:
	var m: Variant = _loop_meta.get(id, null)
	return (m as Dictionary).duplicate() if m is Dictionary else {}


func get_loop_start_history() -> Array[String]:
	return _loop_start_history.duplicate()


## True when a loop with this id was started at least once (diagnostic; survives shutdown so
## tests can verify a loop started before an immediate scene change cleaned it up).
func was_loop_started(id: String) -> bool:
	return _loop_start_history.has(id)


func get_cue_count(id: String) -> int:
	return int(_cue_counts.get(id, 0))


func get_total_cue_count() -> int:
	var n := 0
	for k in _cue_counts.keys():
		n += int(_cue_counts[k])
	return n


func get_cue_history() -> Array:
	return _cue_history.duplicate(true)


func get_history_ids() -> Array[String]:
	var out: Array[String] = []
	for h_v in _cue_history:
		var h: Dictionary = h_v
		out.append(str(h.get("id", "")))
	return out


func has_cue_key(key: String) -> bool:
	return key != "" and _once_keys.has(key)


func was_cue_played(id: String) -> bool:
	return get_cue_count(id) > 0


func get_loose_player_count() -> int:
	var n := 0
	for p in _loose_players:
		if p != null and is_instance_valid(p):
			n += 1
	return n


func get_ambient_events_fired() -> int:
	return _amb_events_fired


func get_ambient_event_times() -> Array[float]:
	var out: Array[float] = []
	out.assign(_amb_event_times)
	return out


func get_next_ambient_time() -> float:
	return _amb_next_at


func is_ambience_active() -> bool:
	return _amb_active


# ---------------------------------------------------------------------------
# Loops
# ---------------------------------------------------------------------------

func _resolve_parent(parent_override: Node = null) -> Node:
	if parent_override != null and is_instance_valid(parent_override):
		return parent_override
	if _owner != null and is_instance_valid(_owner):
		return _owner
	return null


func start_loop(id: String, volume_db: float, fade_in: float = 0.0, bus_override: String = "", parent_override: Node = null) -> AudioStreamPlayer:
	if _shutdown:
		return null
	if _loops.has(id):
		var existing: Variant = _loops[id]
		if existing != null and is_instance_valid(existing):
			return existing as AudioStreamPlayer
		_loops.erase(id)
		_loop_meta.erase(id)
	var par: Node = _resolve_parent(parent_override)
	if par == null:
		return null
	var p: AudioStreamPlayer = ArtAudio.play_loop(par, id, volume_db, fade_in, bus_override)
	if p == null:
		return null
	_loops[id] = p
	_loop_meta[id] = {"volume_db": volume_db, "fade_in": fade_in, "bus_override": bus_override, "parent": par}
	if not _loop_start_history.has(id):
		_loop_start_history.append(id)
	return p


## Start one of the standard scene loops with the mix trim/timing in `LOOPS`.
func start_default_loop(id: String, parent_override: Node = null) -> AudioStreamPlayer:
	if not LOOPS.has(id):
		return null
	var spec: Dictionary = LOOPS[id]
	return start_loop(id, float(spec["volume_db"]), float(spec["fade_in"]), str(spec.get("bus_override", "")), parent_override)


func stop_loop(id: String) -> void:
	if not _loops.has(id):
		return
	var p_v: Variant = _loops[id]
	_loops.erase(id)
	_loop_meta.erase(id)
	_release_player(p_v)


func _release_player(p_v: Variant) -> void:
	if p_v == null or not is_instance_valid(p_v):
		return
	var p: Node = p_v as Node
	if p is AudioStreamPlayer:
		(p as AudioStreamPlayer).stop()
	elif p is AudioStreamPlayer3D:
		(p as AudioStreamPlayer3D).stop()
	if p.is_inside_tree():
		p.queue_free()
	else:
		p.free()


## Stop + free every loop/cue player owned by this helper and block future play calls.
## Safe to call from scene `_exit_tree` and repeatedly.
func shutdown() -> void:
	_shutdown = true
	_amb_active = false
	for id in _loops.keys():
		_release_player(_loops[id])
	_loops.clear()
	_loop_meta.clear()
	for p_v in _loose_players:
		if p_v != null and is_instance_valid(p_v):
			var p: Node = p_v as Node
			if p != null and not p.is_inside_tree():
				p.free()
	_loose_players.clear()


# ---------------------------------------------------------------------------
# One-shot cues
# ---------------------------------------------------------------------------

func _record_cue(id: String, volume_db: float, pitch_scale: float, spatial: bool, pos: Vector3, key: String) -> void:
	_cue_counts[id] = int(_cue_counts.get(id, 0)) + 1
	_cue_history.append({
		"id": id,
		"key": key,
		"spatial": spatial,
		"position": pos,
		"volume_db": volume_db,
		"pitch_scale": pitch_scale,
	})
	while _cue_history.size() > HISTORY_MAX:
		_cue_history.pop_front()


func _track_loose(p: Node) -> void:
	if p != null and is_instance_valid(p) and not p.is_inside_tree():
		_loose_players.append(p)


func play_cue(id: String, volume_db: float = -6.0, pitch_scale: float = 1.0, key: String = "") -> AudioStreamPlayer:
	if _shutdown:
		return null
	var par: Node = _resolve_parent()
	if par == null:
		return null
	var p: AudioStreamPlayer = ArtAudio.play_one_shot(par, id, volume_db, pitch_scale)
	if p == null:
		return null
	_record_cue(id, volume_db, pitch_scale, false, Vector3.ZERO, key)
	_track_loose(p)
	return p


func play_spatial_cue(id: String, world_pos: Vector3, volume_db: float = -5.0, pitch_scale: float = 1.0, max_distance: float = 22.0, unit_size: float = 4.0, key: String = "") -> AudioStreamPlayer3D:
	if _shutdown:
		return null
	if _owner == null or not is_instance_valid(_owner) or not (_owner is Node3D):
		return null
	var par: Node3D = _owner as Node3D
	var p: AudioStreamPlayer3D = ArtAudio.play_spatial(par, id, world_pos, volume_db, pitch_scale, max_distance, unit_size)
	if p == null:
		return null
	_record_cue(id, volume_db, pitch_scale, true, world_pos, key)
	_track_loose(p)
	return p


## Fire a cue at most once for `key` (duplicate calls return null and do not double-play).
func play_cue_once(key: String, id: String, volume_db: float = -6.0, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	if key == "" or _shutdown or _once_keys.has(key):
		return null
	_once_keys[key] = true
	return play_cue(id, volume_db, pitch_scale, key)


## Fire a spatial cue at most once for `key`.
func play_spatial_cue_once(key: String, id: String, world_pos: Vector3, volume_db: float = -5.0, pitch_scale: float = 1.0, max_distance: float = 22.0, unit_size: float = 4.0) -> AudioStreamPlayer3D:
	if key == "" or _shutdown or _once_keys.has(key):
		return null
	_once_keys[key] = true
	return play_spatial_cue(id, world_pos, volume_db, pitch_scale, max_distance, unit_size, key)


# ---------------------------------------------------------------------------
# Deterministic seeded ambience timer
# ---------------------------------------------------------------------------

## Arm the timer: the schedule uses its own seeded gap RNG (fixed by seed/floor/tag) and a
## separate pick RNG for deterministic variant/position choices. Does not touch plan RNGs.
func arm_ambience(seed_value: int, floor_num: int, tag: String, min_gap: float, max_gap: float) -> void:
	_amb_active = true
	_amb_min_gap = maxf(0.1, min_gap)
	_amb_max_gap = maxf(_amb_min_gap, max_gap)
	_amb_elapsed = 0.0
	_amb_events_fired = 0
	_amb_event_times.clear()
	_amb_gap_rng = ambient_gap_rng(seed_value, floor_num, tag)
	_amb_pick_rng = ambient_pick_rng(seed_value, floor_num, tag)
	_amb_next_at = _first_gap(_amb_gap_rng, _amb_min_gap, _amb_max_gap)


func stop_ambience() -> void:
	_amb_active = false


## Advance the ambience timer by `delta` seconds; returns how many scheduled events became due
## (0..8 per call). Event times are computed on an absolute local timeline so they match
## `ambient_schedule_times()` regardless of frame slicing.
func tick_ambience(delta: float) -> int:
	if not _amb_active or _shutdown or delta <= 0.0 or _amb_gap_rng == null:
		return 0
	_amb_elapsed += delta
	var due := 0
	while _amb_next_at <= _amb_elapsed + 0.000001 and due < 8:
		_amb_events_fired += 1
		if _amb_event_times.size() < AMBIENT_HISTORY_MAX:
			_amb_event_times.append(_amb_next_at)
		_amb_next_at += _next_gap(_amb_gap_rng, _amb_min_gap, _amb_max_gap)
		due += 1
	return due


func next_ambient_int(max_exclusive: int) -> int:
	if _amb_pick_rng == null or max_exclusive <= 0:
		return 0
	return _amb_pick_rng.randi_range(0, max_exclusive - 1)


func next_ambient_float() -> float:
	if _amb_pick_rng == null:
		return 0.5
	return _amb_pick_rng.randf()


func next_ambient_range(from_val: float, to_val: float) -> float:
	if _amb_pick_rng == null:
		return from_val
	return _amb_pick_rng.randf_range(from_val, to_val)


func next_ambient_variant(base_id: String, count: int = 4) -> String:
	if _amb_pick_rng == null:
		return ArtAudio.variation_id(base_id, 1, count)
	return ArtAudio.variation_id(base_id, _amb_pick_rng.randi_range(1, maxi(1, count)), maxi(1, count))
