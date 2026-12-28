class_name PlayerAudio
extends Node
## Echo Descent - local-player audio cue helper (Milestone 6.5 Gameplay audio phase).
##
## Owned by the LOCAL PlayerController only, parented under it and freed with the player/scene.
## Centralizes gameplay cue selection, deterministic footsteps (variant rotation + seeded pitch
## jitter), rate limits, the short stun-zap delay and diagnostics so every owned sound id is
## played exactly once from one place. All playback goes through `ArtAudio`
## (res://scripts/art/audio_library.gd), which is headless / out-of-tree / missing-id safe.
##
## Remote proxies and Mimic copies never create a PlayerAudio -> remote actions make no local
## sound. The helper itself never touches gameplay state; the controller decides WHEN to call.
##
## Diagnostics (tests): `get_cues()`, `get_last_cue()`, `get_counts()`, `count_cues()`,
## `clear_history()`, `get_state()`, `tick(delta)` (clock + pending cues, also driven by
## `_process`). `tick(delta)` advances the internal clock so rate limits are deterministic
## without waiting real time.

const AUDIO_LIB := preload("res://scripts/art/audio_library.gd")

# ---- Footsteps -----------------------------------------------------------------------------
## Surface -> mode -> ArtAudio base id (numbered _1.._4 variants). Hub/Airlock are metal decks:
## walk and sprint use the metal set (sprint played a touch louder/faster); facility floors are
## concrete; water (puddles / flooded drains) uses the dedicated water set for walk + sprint
## (sprint faster/louder/pitch up). Crouch is always the dedicated quiet crouch set.
const STEP_BASE := {
	"concrete": {"walk": "footstep_walk", "sprint": "footstep_sprint", "crouch": "footstep_crouch"},
	"metal": {"walk": "footstep_metal", "sprint": "footstep_metal", "crouch": "footstep_crouch"},
	"water": {"walk": "footstep_water", "sprint": "footstep_water", "crouch": "footstep_crouch"},
}
const STEP_VARIANTS := 4
## Trim per surface/mode (dB). Quiet, tight mechanical taps: concrete is softest, metal panels
## slightly more present, water splashes a little brighter, sprint steps up in loudness, crouch is
## clearly quiet. Second quietness pass (user: walking still too loud): concrete -24/-18/-31,
## metal -21/-16.5/-29, water -20.5/-16/-29 (was -18/-13/-25, -15.5/-12/-23, -15/-11.5/-23).
const STEP_VOLUME_DB := {
	"concrete": {"walk": -24.0, "sprint": -18.0, "crouch": -31.0},
	"metal": {"walk": -21.0, "sprint": -16.5, "crouch": -29.0},
	"water": {"walk": -20.5, "sprint": -16.0, "crouch": -29.0},
}
const STEP_PITCH := {
	"concrete": {"walk": 1.0, "sprint": 1.05, "crouch": 0.93},
	"metal": {"walk": 1.0, "sprint": 1.04, "crouch": 0.94},
	"water": {"walk": 0.98, "sprint": 1.10, "crouch": 0.92},
}
const STEP_PITCH_JITTER := 0.035          # +/- 3.5 % deterministic seeded jitter
const STEP_JITTER_SEED := 0xED6501
## Concrete fallback base per mode when a surface pack is not present in the audio registry yet
## (e.g. `footstep_water_*` pending in the sound pack): the step still uses the surface's trim /
## pitch but plays the concrete set instead of going silent / logging a missing id.
const STEP_FALLBACK_BASE := {"walk": "footstep_walk", "sprint": "footstep_sprint", "crouch": "footstep_crouch"}
## Minimum spacing (s) between two footstep cues: gait plants at walk/sprint/crouch cadence are
## >= ~0.14 s apart, so a shorter gap means stacked/duplicate events from one tick or a frame
## hitch (coalesced to one cue so footsteps never pile up into a loud burst).
const STEP_MIN_INTERVAL := 0.10

# ---- One-shot cue trims (dB) ---------------------------------------------------------------
## Every gameplay-owned cue id with its fixed volume trim. Any id not listed falls back to
## `ArtAudio.default_volume_db(id)`.
const CUE_VOLUME_DB := {
	"player_gear_shift": -24.0,
	"robot_hurt": -5.0,
	"robot_stun": -5.5,
	"robot_death_powerdown": -3.5,
	"robot_reboot": -4.5,
	"item_pickup": -6.0,
	"item_equip": -7.0,
	"item_swap": -7.0,
	"item_drop": -7.5,
	"walkie_on": -5.0,
	"walkie_off": -5.0,
	"chest_lamp_on": -6.0,
	"chest_lamp_off": -6.0,
	"chest_lamp_flicker": -11.0,
	"battery_pack_use": -4.5,
	"stun_swing": -5.0,
	"stun_zap": -3.5,
	"motion_sensor_arm": -5.0,
	"motion_sensor_ping": -9.0,
	"keycard_swipe": -5.5,
	"keycard_denied": -5.0,
	"power_cell_insert": -4.5,
}

# ---- Gear shift (sprint / crouch transitions, sparse) --------------------------------------
const GEAR_SHIFT_VOLUME_DB := -24.0
const GEAR_SHIFT_RATE_LIMIT := 0.6        # seconds between stance/shift servo cues
const GEAR_SHIFT_PITCH := {"sprint": 1.07, "crouch_in": 0.94, "crouch_out": 1.0}

# ---- Rate limits / timings -----------------------------------------------------------------
const HURT_RATE_LIMIT := 0.35             # multi-hit / DoT guard for robot_hurt
const STUN_RATE_LIMIT := 0.6              # hallucination re-apply / grab guard for robot_stun
const LAMP_FLICKER_RATE_LIMIT := 4.5      # sparse low-battery chest-lamp flicker
const ZAP_DELAY := 0.14                   # stun swing -> zap impact delay (s)

# ---- Servo loop (optional, subtle) ---------------------------------------------------------
const SERVO_VOLUME_WALK_DB := -40.0
const SERVO_VOLUME_SPRINT_DB := -36.0
const SERVO_PITCH_WALK := 0.92
const SERVO_PITCH_SPRINT := 1.12
const SERVO_FADE_IN := 0.18

# ---- Hallucination whisper bed (local player, loop-safe) ----------------------------------
const WHISPER_ID := "ghost_whisper_bed"
const WHISPER_VOLUME_DB := -12.0          # -14..-10 range, sits under SFX and HUD cues
const WHISPER_FADE_IN := 0.25

const MAX_VOICES := 24                    # cap concurrent one-shot players under this helper
const HISTORY_LIMIT := 128                # retained cue history entries for diagnostics

var _clock: float = 0.0
var _history: Array[Dictionary] = []
var _counts: Dictionary = {}
var _missed: Array[String] = []
var _last_cue: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _step_seq: Dictionary = {}            # base id -> number of steps already played
var _last_step_t: float = -1.0e9          # clock of the last played footstep (rate guard)
var _steps_played: int = 0
var _steps_suppressed: int = 0
var _steps_fallback: int = 0

var _last_hurt_t: float = -1000.0
var _last_stun_t: float = -1000.0
var _last_lamp_t: float = -1000.0
var _last_gear_t: float = -1000.0
var _pending_zap: float = -1.0

var _servo: AudioStreamPlayer = null
var _servo_on: bool = false
var _servo_ratio: float = 0.0

var _whisper: AudioStreamPlayer = null
var _whisper_on: bool = false
var _whisper_starts: int = 0
var _whisper_refreshes: int = 0

var _voices: Array = []


func _ready() -> void:
	_rng.seed = STEP_JITTER_SEED
	set_process(true)


func _process(delta: float) -> void:
	tick(delta)


func _exit_tree() -> void:
	cancel_pending()
	_stop_servo()
	_stop_whisper()


# ===========================================================================
# Clock / pending cues
# ===========================================================================

## Advances the helper clock (rate limits) and any delayed cues (stun_zap). Driven by
## `_process` in game; tests may call it directly for deterministic timing.
func tick(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	_clock += delta
	if _pending_zap >= 0.0:
		_pending_zap -= delta
		if _pending_zap <= 0.0:
			_pending_zap = -1.0
			play_cue("stun_zap")


# ===========================================================================
# Core one-shot playback
# ===========================================================================

## Default trim for a cue id (dB): fixed map first, then ArtAudio category trim.
static func cue_volume_db(id: String) -> float:
	var full: String = str(AUDIO_LIB.normalize_id(id))
	if full == "":
		return float(AUDIO_LIB.DEFAULT_VOLUME_DB)
	if CUE_VOLUME_DB.has(full):
		return float(CUE_VOLUME_DB[full])
	return float(AUDIO_LIB.default_volume_db(full))


## Plays one local one-shot cue through ArtAudio and records it for diagnostics. Unknown /
## missing ids are recorded in `missed` and return null (no error). `volume_db` NaN = default trim.
func play_cue(id: String, volume_db: float = NAN, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	var full: String = str(AUDIO_LIB.normalize_id(id))
	if full == "" or not bool(AUDIO_LIB.has_sound(full)):
		_missed.append(str(id))
		return null
	var vol: float = cue_volume_db(full) if not is_finite(volume_db) else volume_db
	var pitch: float = pitch_scale if is_finite(pitch_scale) and pitch_scale > 0.0 else 1.0
	_prune_voices()
	var player: AudioStreamPlayer = AUDIO_LIB.play_one_shot(self, full, vol, pitch)
	if player != null:
		_voices.append(player)
	_record(full, vol, pitch, player)
	return player


func _prune_voices() -> void:
	var alive: Array = []
	for v in _voices:
		if v != null and is_instance_valid(v):
			alive.append(v)
	_voices = alive
	while _voices.size() >= MAX_VOICES:
		var oldest: Variant = _voices.pop_front()
		if oldest != null and is_instance_valid(oldest):
			# Detach immediately (stops the voice and drops the child count now), free deferred.
			var old_node: Node = oldest as Node
			if old_node.get_parent() == self:
				remove_child(old_node)
			old_node.queue_free()


func _record(id: String, vol: float, pitch: float, player: AudioStreamPlayer) -> void:
	var bus_name: String = str(AUDIO_LIB.bus_for(id))
	_last_cue = {
		"id": id,
		"volume_db": vol,
		"pitch": pitch,
		"bus": bus_name,
		"t": _clock,
		"node_name": player.name if player != null else "",
		"playing": player != null and player.is_playing(),
		"node": player,
	}
	_history.append(_last_cue)
	if _history.size() > HISTORY_LIMIT:
		_history.pop_front()
	_counts[id] = int(_counts.get(id, 0)) + 1


# ===========================================================================
# Footsteps (one cue per gait foot-plant event; deterministic variation)
# ===========================================================================

## Plays one footstep for `mode` ("walk" | "sprint" | "crouch") on `surface` ("concrete" |
## "metal" | "water"; unknown -> concrete). Variations rotate 1..4 per base id and pitch gets a
## seeded deterministic jitter. Events closer than STEP_MIN_INTERVAL (~0.10 s) are coalesced
## (counted in `steps_suppressed`, return "") so stacked plants from one tick never pile up.
## Returns the sound id played ("" when suppressed or the id is missing from the pack).
func play_footstep(mode: String = "walk", surface: String = "concrete") -> String:
	if _clock - _last_step_t < STEP_MIN_INTERVAL:
		_steps_suppressed += 1
		return ""
	_last_step_t = _clock
	var m: String = mode if (STEP_BASE["concrete"] as Dictionary).has(mode) else "walk"
	var s: String = surface if STEP_BASE.has(surface) else "concrete"
	var base: String = str((STEP_BASE[s] as Dictionary)[m])
	var n: int = int(_step_seq.get(base, 0)) + 1
	_step_seq[base] = n
	var id: String = str(AUDIO_LIB.variation_id(base, ((n - 1) % STEP_VARIANTS) + 1, STEP_VARIANTS))
	if id == "" or not bool(AUDIO_LIB.has_sound(id)):
		# Surface set missing from the sound pack / not loadable yet (e.g. footstep_water_*
		# registry ids without audio yet): fall back to the concrete set for this mode, keeping
		# the surface trim/pitch, so footsteps never go silent or log missing-id errors.
		var fb_base: String = str(STEP_FALLBACK_BASE.get(m, "footstep_walk"))
		_steps_fallback += 1
		var fn: int = int(_step_seq.get(fb_base, 0)) + 1
		_step_seq[fb_base] = fn
		id = str(AUDIO_LIB.variation_id(fb_base, ((fn - 1) % STEP_VARIANTS) + 1, STEP_VARIANTS))
	var jitter: float = _rng.randf_range(-STEP_PITCH_JITTER, STEP_PITCH_JITTER)
	var pitch: float = float((STEP_PITCH[s] as Dictionary)[m]) * (1.0 + jitter)
	var vol: float = float((STEP_VOLUME_DB[s] as Dictionary)[m])
	_steps_played += 1
	play_cue(id, vol, pitch)
	return id


# ===========================================================================
# Rate-limited cues
# ===========================================================================

## Sparse stance/servo gear-shift cue on sprint / crouch transitions.
func play_gear_shift(kind: String = "") -> bool:
	if _clock - _last_gear_t < GEAR_SHIFT_RATE_LIMIT:
		return false
	_last_gear_t = _clock
	var pitch: float = float(GEAR_SHIFT_PITCH.get(kind, 1.0))
	play_cue("player_gear_shift", GEAR_SHIFT_VOLUME_DB, pitch)
	return true


## Robot damage grunt/feedback (rate-limited so multi-hits and DoT ticks never spam).
func play_hurt() -> bool:
	if _clock - _last_hurt_t < HURT_RATE_LIMIT:
		return false
	_last_hurt_t = _clock
	play_cue("robot_hurt")
	return true


## Robot stun / incapacitation servo glitch (rate-limited).
func play_stun() -> bool:
	if _clock - _last_stun_t < STUN_RATE_LIMIT:
		return false
	_last_stun_t = _clock
	play_cue("robot_stun")
	return true


## Low-battery chest-lamp flicker (sparse, rate-limited).
func play_lamp_flicker() -> bool:
	if _clock - _last_lamp_t < LAMP_FLICKER_RATE_LIMIT:
		return false
	_last_lamp_t = _clock
	play_cue("chest_lamp_flicker")
	return true


## Schedules the stun-zap impact cue `delay` seconds after a successful baton swing/hit.
func schedule_zap(delay: float = ZAP_DELAY) -> void:
	_pending_zap = maxf(0.01, delay if is_finite(delay) else ZAP_DELAY)


func has_pending_zap() -> bool:
	return _pending_zap >= 0.0


func cancel_pending() -> void:
	_pending_zap = -1.0


# ===========================================================================
# Looping servo bed (optional; stops cleanly on idle / death / scene exit)
# ===========================================================================

func _servo_volume(ratio: float) -> float:
	return lerpf(SERVO_VOLUME_WALK_DB, SERVO_VOLUME_SPRINT_DB, clampf(ratio, 0.0, 1.0))


func _servo_pitch(ratio: float) -> float:
	return lerpf(SERVO_PITCH_WALK, SERVO_PITCH_SPRINT, clampf(ratio, 0.0, 1.0))


## Starts / updates / stops the quiet locomotion servo loop. `active=false` stops + frees it.
func set_servo(active: bool, speed_ratio: float = 0.0) -> void:
	var ratio: float = clampf(speed_ratio, 0.0, 1.0) if is_finite(speed_ratio) else 0.0
	if not active:
		_servo_ratio = 0.0
		if _servo_on or (_servo != null and is_instance_valid(_servo)):
			_stop_servo()
		return
	_servo_ratio = ratio
	if _servo == null or not is_instance_valid(_servo):
		_servo = AUDIO_LIB.play_loop(self, "player_servo_loop", _servo_volume(ratio), SERVO_FADE_IN)
		_servo_on = _servo != null
		if _servo != null:
			_servo.pitch_scale = _servo_pitch(ratio)
		return
	_servo.volume_db = _servo_volume(ratio)
	_servo.pitch_scale = _servo_pitch(ratio)


func _stop_servo() -> void:
	_servo_on = false
	if _servo != null:
		if is_instance_valid(_servo):
			_servo.stop()
			_servo.queue_free()
		_servo = null


func is_servo_active() -> bool:
	return _servo_on and _servo != null and is_instance_valid(_servo)


func get_servo_node() -> AudioStreamPlayer:
	return _servo if _servo != null and is_instance_valid(_servo) else null


## Local death: cancels delayed cues, stops the servo + whisper loops and plays the power-down once.
func on_death() -> void:
	cancel_pending()
	_stop_servo()
	_stop_whisper()
	play_cue("robot_death_powerdown")


## Scene exit / player teardown: cancels delayed cues and stops all loops.
func on_exit() -> void:
	cancel_pending()
	_stop_servo()
	_stop_whisper()


# ===========================================================================
# Hallucination whisper bed (local player only; loop-safe, fades in)
# ===========================================================================

## Starts / refreshes / stops the local hallucination audio bed (`ghost_whisper_bed`).
## `active=true`: starts the loop once with a ~0.25 s fade-in; repeated calls while it is already
## playing only refresh the envelope (no duplicate player, count in `whisper_refreshes`).
## `active=false`: stops and frees the loop immediately. Returns true when a new loop was started.
func set_whisper_bed(active: bool) -> bool:
	if not active:
		_stop_whisper()
		return false
	if _whisper != null and is_instance_valid(_whisper):
		_whisper_refreshes += 1
		_whisper_on = true
		_whisper.volume_db = WHISPER_VOLUME_DB   # refresh envelope target (fade tween lands here too)
		return false
	_whisper = AUDIO_LIB.play_loop(self, WHISPER_ID, WHISPER_VOLUME_DB, WHISPER_FADE_IN)
	_whisper_on = _whisper != null
	if _whisper != null:
		_whisper_starts += 1
		_record(WHISPER_ID, WHISPER_VOLUME_DB, 1.0, _whisper)
	return _whisper != null


func _stop_whisper() -> void:
	_whisper_on = false
	if _whisper != null:
		if is_instance_valid(_whisper):
			_whisper.stop()
			if _whisper.get_parent() == self:
				remove_child(_whisper)
			_whisper.queue_free()
		_whisper = null


func is_whisper_active() -> bool:
	return _whisper_on and _whisper != null and is_instance_valid(_whisper)


func get_whisper_node() -> AudioStreamPlayer:
	return _whisper if _whisper != null and is_instance_valid(_whisper) else null


# ===========================================================================
# Diagnostics
# ===========================================================================

func get_clock() -> float:
	return _clock


## Copy of the retained cue history (oldest first). Each entry: {id, volume_db, pitch, bus, t,
## node_name, playing, node}.
func get_cues() -> Array:
	var out: Array = []
	for e in _history:
		out.append((e as Dictionary).duplicate())
	return out


func get_cue_ids() -> Array:
	var out: Array = []
	for e in _history:
		out.append(str((e as Dictionary).get("id", "")))
	return out


func get_last_cue() -> Dictionary:
	return _last_cue.duplicate()


func get_last_id() -> String:
	return str(_last_cue.get("id", ""))


func get_counts() -> Dictionary:
	return _counts.duplicate()


## Count recorded cues: exact id by default, or every id starting with `id_or_prefix` when
## `as_prefix` is true.
func count_cues(id_or_prefix: String, as_prefix: bool = false) -> int:
	if id_or_prefix == "":
		return 0
	if not as_prefix:
		return int(_counts.get(id_or_prefix, 0))
	var total: int = 0
	for k in _counts.keys():
		if str(k).begins_with(id_or_prefix):
			total += int(_counts[k])
	return total


func get_missed() -> Array:
	return _missed.duplicate()


## Clears history / counters / missed ids and re-arms the footstep rate guard (rate-limit timers,
## clock and step rotation are kept).
func clear_history() -> void:
	_history.clear()
	_counts.clear()
	_missed.clear()
	_last_cue = {}
	_last_step_t = -1.0e9
	_steps_played = 0
	_steps_suppressed = 0
	_steps_fallback = 0


## Restarts the numbered footstep variation rotation (tests).
func reset_step_sequence() -> void:
	_step_seq.clear()
	_rng.seed = STEP_JITTER_SEED


func get_state() -> Dictionary:
	return {
		"clock": _clock,
		"pending_zap": _pending_zap,
		"has_pending_zap": has_pending_zap(),
		"servo_on": _servo_on,
		"servo_active": is_servo_active(),
		"servo_ratio": _servo_ratio,
		"whisper_on": _whisper_on,
		"whisper_active": is_whisper_active(),
		"whisper_starts": _whisper_starts,
		"whisper_refreshes": _whisper_refreshes,
		"whisper_volume_db": WHISPER_VOLUME_DB,
		"steps_played": _steps_played,
		"steps_suppressed": _steps_suppressed,
		"steps_fallback": _steps_fallback,
		"last_step_t": _last_step_t,
		"last_id": get_last_id(),
		"history_size": _history.size(),
		"counts": _counts.duplicate(),
		"missed": _missed.duplicate(),
		"gear_shift_last_t": _last_gear_t,
		"hurt_last_t": _last_hurt_t,
		"stun_last_t": _last_stun_t,
		"lamp_last_t": _last_lamp_t,
	}
