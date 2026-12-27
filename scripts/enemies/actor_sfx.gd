class_name ActorSfx
extends RefCounted
## Echo Descent — enemy / trap sound router (M6.5 Phase B, backed by the static ArtAudio helpers).
##
## Wraps `ArtAudio.play_spatial` / `ArtAudio.stream` with per-actor bookkeeping shared by every
## enemy and trap:
##   * deterministic pitch jitter per actor (RNG seeded from the actor key),
##   * per-cue rate limiting on a local clock (sparse idle / gait cues never spam every frame),
##   * a concurrency cap for one-shot 3D voices,
##   * owned positional loops (start / stop / stop-all + cleanup on exit / hide / death),
##   * counters (`stats()`) for tests and diagnostics.
##
## Every cue is played locally on each peer: reliable gameplay events run once per peer through
## `BaseEnemy._on_enemy_event` / `BaseTrap._handle_trap_event` (host local handler + RPC clients),
## while gait / idle cues are deterministic local hooks driven by replicated state. ArtAudio
## degrades silently for missing ids / headless runs, so this router is headless-safe too.

## Maximum simultaneously alive one-shot 3D voices owned by one actor.
const MAX_VOICES := 12
## Extra slack (seconds) kept on a one-shot voice before it is considered expired (covers
## headless runs where the audio driver never emits `finished`).
const VOICE_TAIL := 0.25

var owner_node: Node3D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _last_time: Dictionary = {}      # cue key -> local clock seconds of the last played cue
var _played: Dictionary = {}         # one-shot sound id -> play count
var _suppressed: Dictionary = {}     # cue key (or "cap_hit") -> suppressed count
var _voices: Array = []              # one-shot players (pruned lazily)
var _voice_until: Dictionary = {}    # voice instance id -> local clock when the clip has ended
var _loops: Dictionary = {}          # loop key -> AudioStreamPlayer3D
var _clock: float = 0.0
var _total: int = 0
var _loop_starts: int = 0
var _loop_stops: int = 0


func _init(p_owner: Node3D = null, seed_key: String = "") -> void:
	owner_node = p_owner
	_rng.seed = hash(seed_key) + 0x5F3759DF


func set_owner(p_owner: Node3D) -> void:
	owner_node = p_owner


## Advance the local rate-limit clock (called every frame from the actor's _process).
func tick(delta: float) -> void:
	if delta > 0.0 and is_finite(delta):
		_clock += delta


func _valid_owner() -> bool:
	return owner_node != null and is_instance_valid(owner_node) and owner_node.is_inside_tree()


func _prune_voices() -> void:
	## Drops finished / freed one-shot voices. A voice is also expired once the local clock has
	## passed the end of its clip (deterministic even when `finished` never fires, e.g. headless),
	## so the concurrency cap only counts voices that are actually still sounding.
	var alive_v: Array = []
	for v in _voices:
		if v == null or not is_instance_valid(v):
			continue
		var n: Node = v as Node
		if not n.is_inside_tree() or n.is_queued_for_deletion():
			continue
		var vid: int = v.get_instance_id()
		if _voice_until.has(vid) and _clock >= float(_voice_until[vid]):
			_voice_until.erase(vid)
			var par: Node = n.get_parent()
			if par != null:
				par.remove_child(n)
			n.queue_free()
			continue
		alive_v.append(v)
	_voices = alive_v


func _prune_loops() -> void:
	for k in _loops.keys():
		var p: Variant = _loops[k]
		if p == null or not is_instance_valid(p) or not (p as Node).is_inside_tree() or (p as Node).is_queued_for_deletion():
			_loops.erase(k)


func _record(id: String) -> void:
	_played[id] = int(_played.get(id, 0)) + 1
	_total += 1


func _jitter(pitch_jitter: float) -> float:
	if pitch_jitter <= 0.0:
		return 1.0
	return 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)


func stats() -> Dictionary:
	_prune_loops()
	return {
		"played": _played.duplicate(),
		"suppressed": _suppressed.duplicate(),
		"total": _total,
		"loops_active": _loops.keys(),
		"loop_starts": _loop_starts,
		"loop_stops": _loop_stops,
		"clock": _clock,
	}


func count(id: String) -> int:
	return int(_played.get(id, 0))


func suppressed_count(key: String) -> int:
	return int(_suppressed.get(key, 0))


## One-shot positional cue at `world_pos`. Returns false (silently) when the actor is out of the
## tree, the id is unknown, or the concurrency cap is reached (counted as "cap_hit").
func play(id: String, world_pos: Vector3, volume_db: float = -5.0, pitch: float = 1.0, max_distance: float = 24.0, pitch_jitter: float = 0.0, unit_size: float = 4.0) -> bool:
	if not _valid_owner():
		return false
	var full: String = ArtAudio.normalize_id(id)
	if full == "":
		return false
	_prune_voices()
	if _voices.size() >= MAX_VOICES:
		_suppressed["cap_hit"] = int(_suppressed.get("cap_hit", 0)) + 1
		return false
	var use_pitch: float = maxf(0.05, pitch * _jitter(pitch_jitter))
	var p: AudioStreamPlayer3D = ArtAudio.play_spatial(owner_node, full, world_pos, volume_db, use_pitch, max_distance, unit_size)
	if p == null:
		return false
	_record(full)
	_voices.append(p)
	var clip_len: float = 0.0
	if p.stream != null:
		clip_len = p.stream.get_length()
	if clip_len > 0.0:
		_voice_until[p.get_instance_id()] = _clock + clip_len / use_pitch + VOICE_TAIL
	return true


## Primes a rate-limit key as if it had just played at the current clock: the first play through
## `rate(key, ...)` is then deferred by a full `min_interval` (used for sparse idle cues so a
## freshly spawned actor stays quiet for its first window instead of firing on frame one).
func prime(key: String) -> void:
	_last_time[key] = _clock


## Rate-limited one-shot: at most one play per `min_interval` seconds of local clock for `key`.
## Suppressed attempts are counted under `key` in `stats()["suppressed"]`.
func rate(key: String, id: String, min_interval: float, world_pos: Vector3, volume_db: float = -5.0, pitch: float = 1.0, max_distance: float = 24.0, pitch_jitter: float = 0.0, unit_size: float = 4.0) -> bool:
	if _last_time.has(key) and _clock - float(_last_time[key]) < min_interval:
		_suppressed[key] = int(_suppressed.get(key, 0)) + 1
		return false
	var ok: bool = play(id, world_pos, volume_db, pitch, max_distance, pitch_jitter, unit_size)
	if ok:
		_last_time[key] = _clock
	else:
		_suppressed[key] = int(_suppressed.get(key, 0)) + 1
	return ok


func loops_active() -> Array:
	_prune_loops()
	return _loops.keys()


func is_loop_active(key: String) -> bool:
	_prune_loops()
	return _loops.has(key)


## Starts (or keeps) an owned positional loop-safe player for `key` (created as a child of the
## actor). Only ids flagged loop-safe by ArtAudio may loop. Returns true when a loop is active.
func start_loop(key: String, id: String, world_pos: Vector3, volume_db: float = -14.0, max_distance: float = 16.0, unit_size: float = 2.5) -> bool:
	_prune_loops()
	if _loops.has(key):
		return true
	if not _valid_owner():
		return false
	var full: String = ArtAudio.normalize_id(id)
	if full == "" or not ArtAudio.is_loop_safe(full):
		return false
	var base: AudioStream = ArtAudio.stream(full)
	if base == null:
		return false
	var s: AudioStream = base
	if base is AudioStreamWAV:
		var w: AudioStreamWAV = (base as AudioStreamWAV).duplicate() as AudioStreamWAV
		if w != null:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			var end_samples: int = int(round(w.get_length() * float(w.mix_rate)))
			if end_samples > 0:
				w.loop_end = end_samples
			s = w
	var p := AudioStreamPlayer3D.new()
	p.name = "ArtLoop3D_" + full
	p.stream = s
	var bus: String = ArtAudio.resolve_bus(full)
	if bus != "":
		p.bus = StringName(bus)
	p.volume_db = volume_db
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.unit_size = maxf(unit_size, 0.01)
	p.max_distance = maxf(max_distance, p.unit_size + 0.01)
	owner_node.add_child(p)
	if owner_node.is_inside_tree():
		p.global_position = world_pos
	else:
		p.position = world_pos
	if p.is_inside_tree():
		p.play()
	_loops[key] = p
	_loop_starts += 1
	return true


## Stops, detaches and frees the loop owned under `key` (no-op when none is active). Detaching
## right away keeps the `ArtLoop3D_<id>` child name free for an immediate restart and guarantees
## no stale player is left under the actor.
func stop_loop(key: String) -> bool:
	if not _loops.has(key):
		_prune_loops()
		return false
	var p: Variant = _loops[key]
	_loops.erase(key)
	_loop_stops += 1
	if p != null and is_instance_valid(p):
		if p is AudioStreamPlayer3D:
			(p as AudioStreamPlayer3D).stop()
		var pn: Node = p as Node
		var par: Node = pn.get_parent()
		if par != null:
			par.remove_child(pn)
		pn.queue_free()
	return true


func stop_all_loops() -> void:
	for k in _loops.keys():
		stop_loop(str(k))


func update_loop_pos(key: String, world_pos: Vector3) -> void:
	if not _loops.has(key):
		return
	var p: Variant = _loops[key]
	if p != null and is_instance_valid(p) and (p as Node).is_inside_tree():
		(p as AudioStreamPlayer3D).global_position = world_pos
