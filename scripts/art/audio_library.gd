class_name ArtAudio
extends RefCounted
## Echo Descent - original sound pack registry + runtime helpers (headless-safe, no autoload).
##
## Milestone 6.5 Phase B (+ The Gloam, reworked + water footsteps): every sound in
## `res://assets/audio/` is an original synthesized WAV (16 kHz mono 16-bit PCM, stdlib Python
## generators in `tools/art/audio_*.py`, driven by `python tools/art/build_audio.py`). 133 ids:
## 10 boot + 20 footsteps (walk/metal/sprint/crouch/water x 4) + 6 player + 12 items + 7 radio +
## 23 world + 31 monsters (Mimic 5, Tympanum 9, Watcher 5, Lurker 6, Gloam 6) + 8 UI +
## 14 ambience + 2 music. 15 are loop-safe.
##
## Categories (`category(id)`): "boot" | "footsteps" | "player" | "items" | "radio" | "world" |
## "monsters" | "ui" | "ambience" | "music".
##
## Bus routing (`bus_for(id)`), matched to `default_bus_layout.tres`:
##   ui_*                                        -> "UI"
##   amb_chase_tension_loop, amb_airlock_relief_loop -> "Music"
##   amb_* (other), ghost_whisper_bed, gas_hiss_loop -> "Ambience"
##   radio_*                                     -> "Radio" (falls back to "SFX" when no Radio bus)
##   everything else                             -> "SFX"
## A target bus that does not exist falls back to "SFX"/"UI"/... only via the rules above, and
## finally to "Master". Nothing here depends on an audio device: missing ids return null and every
## play helper degrades silently for null/invalid/out-of-tree parents or headless runs.
##
## Loop-safe ids (click-free crossfaded loops, flagged in `LOOP_SAFE_IDS`):
##   boot_psu_hum, boot_static_bed, player_servo_loop, radio_static_loop, elevator_motor_loop,
##   tripwire_hum_loop, gas_hiss_loop, ghost_whisper_bed, amb_hub_hum_loop, amb_corridor_loop,
##   amb_hero_drone_loop, amb_airlock_hum_loop, amb_chase_tension_loop, amb_airlock_relief_loop,
##   amb_electrical_buzz_loop
##
## Examples:
##   ArtAudio.play_one_shot(self, "ui_click")                             # -> UI bus, -6 dB (caller may pass -8)
##   ArtAudio.play_one_shot(self, "footstep_walk_%d" % n, -7.0, 0.96)     # explicit trim / pitch
##   var hum := ArtAudio.play_loop(self, "amb_corridor_loop", -14.0, 1.5) # caller owns; queue_free() to stop
##   ArtAudio.play_spatial(self, "listener_sonar_pulse", global_position, -3.0, 1.0, 26.0, 5.0)
##   var v := ArtAudio.random_variation("footstep_metal", 4, rng)         # footstep_metal_1..4
##   ArtAudio.variation_id("footstep_water", 2)                           # "footstep_water_2" (puddles)
##   var s := ArtAudio.stream("boot_relay_click")                         # cached AudioStream or null
## IntroCutscene keeps using the same boot ids / short aliases (`relay_click`, `psu_hum`, ...) as before.

const AUDIO_DIR := "res://assets/audio/"

## Every sound id shipped in `assets/audio/` (133; boot sequence first, then gameplay families, then beds).
const SOUND_IDS: Array[String] = [
	# --- boot / intro (unchanged ids) ---
	"boot_relay_click", "boot_psu_hum", "boot_fan_spinup", "boot_drive_seek", "boot_tape_rewind",
	"boot_post_beep", "boot_crt_degauss", "boot_static_bed", "boot_uplink_chirp", "boot_servo_stand",
	# --- footsteps ---
	"footstep_walk_1", "footstep_walk_2", "footstep_walk_3", "footstep_walk_4",
	"footstep_metal_1", "footstep_metal_2", "footstep_metal_3", "footstep_metal_4",
	"footstep_sprint_1", "footstep_sprint_2", "footstep_sprint_3", "footstep_sprint_4",
	"footstep_crouch_1", "footstep_crouch_2", "footstep_crouch_3", "footstep_crouch_4",
	"footstep_water_1", "footstep_water_2", "footstep_water_3", "footstep_water_4",
	# --- player / robot ---
	"player_gear_shift", "player_servo_loop", "robot_hurt", "robot_stun", "robot_death_powerdown", "robot_reboot",
	# --- items / lamp / use ---
	"item_pickup", "item_equip", "item_swap", "item_drop", "chest_lamp_on", "chest_lamp_off",
	"chest_lamp_flicker", "battery_pack_use", "stun_swing", "stun_zap", "motion_sensor_arm", "motion_sensor_ping",
	# --- walkie / radio ---
	"walkie_on", "walkie_off", "walkie_ptt_down", "walkie_ptt_up", "radio_static_loop", "radio_squelch",
	"radio_hijack_surge",
	# --- world / interactables / traps ---
	"keycard_swipe", "keycard_denied", "power_cell_insert", "console_press", "console_sync_confirm",
	"console_error", "cache_latch", "cache_open", "elevator_arrive", "elevator_door_open",
	"elevator_motor_loop", "door_open", "door_close", "blast_door_slam", "blast_door_release",
	"blast_door_hack_progress", "blast_door_override_done", "tripwire_hum_loop", "tripwire_alarm",
	"tripwire_reset", "vent_open", "vent_gas_burst", "vent_close", "gas_hiss_loop", "ghost_whisper_bed",
	# --- monsters ---
	"mimic_creak", "mimic_lunge", "mimic_hurt", "mimic_stun", "mimic_death",
	"listener_gait_click_1", "listener_gait_click_2", "listener_sonar_pulse", "listener_ear_twitch",
	"listener_attack_swipe", "listener_hurt", "listener_stun", "listener_death", "listener_feed_rip",
	"watcher_stalk_growl", "watcher_attack_swipe", "watcher_hurt", "watcher_stun", "watcher_death",
	"lurker_skitter", "lurker_hiss", "lurker_attack_swipe", "lurker_hurt", "lurker_stun", "lurker_death",
	"gloam_wander_moan", "gloam_stalk_whisper", "gloam_attack", "gloam_hurt", "gloam_stun", "gloam_death",
	# --- UI ---
	"ui_hover", "ui_click", "ui_confirm", "ui_error", "ui_modal_open", "ui_modal_close", "ui_typing_tick",
	"ui_ready_confirm",
	# --- ambience / music beds ---
	"amb_hub_hum_loop", "amb_corridor_loop", "amb_hero_drone_loop", "amb_airlock_hum_loop",
	"amb_chase_tension_loop", "amb_airlock_relief_loop", "amb_beacon_tick",
	"amb_drip_1", "amb_drip_2", "amb_drip_3", "amb_metal_groan_1", "amb_metal_groan_2", "amb_metal_groan_3",
	"amb_electrical_buzz_loop",
]

## Ids whose WAVs are click-free crossfaded loops: safe for `play_loop` (LOOP_FORWARD) / AudioStreamPlayer3D.
const LOOP_SAFE_IDS: Array[String] = [
	"boot_psu_hum", "boot_static_bed", "player_servo_loop", "radio_static_loop", "elevator_motor_loop",
	"tripwire_hum_loop", "gas_hiss_loop", "ghost_whisper_bed", "amb_hub_hum_loop", "amb_corridor_loop",
	"amb_hero_drone_loop", "amb_airlock_hum_loop", "amb_chase_tension_loop", "amb_airlock_relief_loop",
	"amb_electrical_buzz_loop",
]

## Valid category names returned by `category(id)`.
const CATEGORIES: Array[String] = [
	"boot", "footsteps", "player", "items", "radio", "world", "monsters", "ui", "ambience", "music",
]

## Suggested per-category mix trim (dB) returned by `default_volume_db(id)`.
## UI -8, footsteps -7, ambience -14, music -10; SFX categories (player/items/radio/world/boot and
## monsters, which are normally positional AudioStreamPlayer3D at 0 dB) -5.
const CATEGORY_VOLUME_DB := {
	"boot": -5.0, "footsteps": -7.0, "player": -5.0, "items": -5.0, "radio": -5.0, "world": -5.0,
	"monsters": -5.0, "ui": -8.0, "ambience": -14.0, "music": -10.0,
}
const DEFAULT_VOLUME_DB := -6.0

## Lower-case ids of the IDs that may be looked up as short aliases (boot ids keep `relay_click` etc.).
const _BOOT_ALIAS_PREFIX := "boot_"

static var _stream_cache: Dictionary = {}
static var _missing_cache: Dictionary = {}
static var _loop_warned: Dictionary = {}
static var _rng: RandomNumberGenerator = null


# ---------------------------------------------------------------------------
# Ids / lookup
# ---------------------------------------------------------------------------

## Normalize a sound id: accepts full ids, the legacy `boot_` short aliases ("relay_click"),
## "boot_*.wav" and "res://assets/audio/*.wav" paths. Unknown -> "".
static func normalize_id(id: String) -> String:
	var s := id.strip_edges().to_lower()
	if s == "":
		return ""
	if s.begins_with("res://"):
		s = s.get_file().get_basename()
	elif s.ends_with(".wav"):
		s = s.get_basename()
	if SOUND_IDS.has(s):
		return s
	var pref := _BOOT_ALIAS_PREFIX + s
	if SOUND_IDS.has(pref):
		return pref
	return ""


## All full sound ids (133), in registry order (boot first).
static func ids() -> PackedStringArray:
	return PackedStringArray(SOUND_IDS)


## Ids that are loop-safe (15): click-free crossfaded loops intended for `play_loop`.
static func loop_safe_ids() -> PackedStringArray:
	return PackedStringArray(LOOP_SAFE_IDS)


static func is_loop_safe(id: String) -> bool:
	return LOOP_SAFE_IDS.has(normalize_id(id))


## Alias of `is_loop_safe` (loop-flagged ids).
static func is_loop(id: String) -> bool:
	return is_loop_safe(id)


## True when the WAV exists and loads as an AudioStream. Missing/unknown ids -> false (no errors).
static func has_sound(id: String) -> bool:
	var full := normalize_id(id)
	if full == "":
		return false
	if _stream_cache.has(full):
		return _stream_cache[full] != null
	if _missing_cache.has(full):
		return false
	return ResourceLoader.exists(AUDIO_DIR + full + ".wav")


## Cached AudioStream for a sound id (full id or legacy boot short alias). Missing/unknown -> null.
static func stream(id: String) -> AudioStream:
	var full := normalize_id(id)
	if full == "":
		return null
	if _stream_cache.has(full):
		var cached: Variant = _stream_cache[full]
		return cached as AudioStream if cached is AudioStream else null
	if _missing_cache.has(full):
		return null
	var path := AUDIO_DIR + full + ".wav"
	var res: Resource = null
	if ResourceLoader.exists(path):
		res = load(path)
	if res is AudioStream:
		_stream_cache[full] = res
		return res as AudioStream
	_missing_cache[full] = true
	return null


## Drop cached streams / warnings (used by tests; next calls reload from disk).
static func clear_cache() -> void:
	_stream_cache.clear()
	_missing_cache.clear()
	_loop_warned.clear()


# ---------------------------------------------------------------------------
# Metadata: category / bus / default trim
# ---------------------------------------------------------------------------

## Category of a sound id: "boot"|"footsteps"|"player"|"items"|"radio"|"world"|"monsters"|"ui"|
## "ambience"|"music". Unknown ids -> "".
static func category(id: String) -> String:
	var full := normalize_id(id)
	if full == "":
		return ""
	if full.begins_with("boot_"):
		return "boot"
	if full.begins_with("footstep_"):
		return "footsteps"
	if full.begins_with("player_") or full.begins_with("robot_"):
		return "player"
	if full.begins_with("item_") or full.begins_with("chest_lamp_") or full in [
			"battery_pack_use", "stun_swing", "stun_zap", "motion_sensor_arm", "motion_sensor_ping"]:
		return "items"
	if full.begins_with("walkie_") or full.begins_with("radio_"):
		return "radio"
	if full.begins_with("ui_"):
		return "ui"
	if full.begins_with("mimic_") or full.begins_with("listener_") or full.begins_with("watcher_") or full.begins_with("lurker_") or full.begins_with("gloam_"):
		return "monsters"
	if full == "amb_chase_tension_loop" or full == "amb_airlock_relief_loop":
		return "music"
	if full.begins_with("amb_") or full == "ghost_whisper_bed" or full == "gas_hiss_loop":
		return "ambience"
	return "world"


## All sound ids of one category (e.g. `category_ids("ui")`).
static func category_ids(cat: String) -> PackedStringArray:
	var out: Array[String] = []
	for s in SOUND_IDS:
		if category(s) == cat:
			out.append(s)
	return PackedStringArray(out)


static func _has_bus(bus_name: String) -> bool:
	if bus_name == "":
		return false
	return AudioServer.get_bus_index(bus_name) != -1


## Target bus for a sound id, following the project bus layout:
##   ui_* -> "UI"; amb_chase_tension_loop / amb_airlock_relief_loop -> "Music";
##   other amb_* + ghost_whisper_bed + gas_hiss_loop -> "Ambience";
##   radio_* -> "Radio" if that bus exists else "SFX"; everything else -> "SFX";
##   fallback "Master" when the chosen bus is not present in the AudioServer layout.
static func bus_for(id: String) -> String:
	var full := normalize_id(id)
	if full == "":
		return "Master"
	var target := "SFX"
	if full.begins_with("ui_"):
		target = "UI"
	elif full == "amb_chase_tension_loop" or full == "amb_airlock_relief_loop":
		target = "Music"
	elif full.begins_with("amb_") or full == "ghost_whisper_bed" or full == "gas_hiss_loop":
		target = "Ambience"
	elif full.begins_with("radio_"):
		target = "Radio" if _has_bus("Radio") else "SFX"
	if _has_bus(target):
		return target
	return "Master" if _has_bus("Master") else ""


## Final bus a play helper will assign: explicit `bus_override` when non-empty and present in the
## AudioServer layout, else `bus_for(id)`; falls back to "Master" when the bus is missing.
static func resolve_bus(id: String, bus_override: String = "") -> String:
	var target := bus_override.strip_edges()
	if target != "":
		if _has_bus(target):
			return target
		return "Master" if _has_bus("Master") else ""
	var tgt := bus_for(id)
	if _has_bus(tgt):
		return tgt
	return "Master" if _has_bus("Master") else ""


static func _apply_bus(player: Object, id: String, bus_override: String = "") -> String:
	var target := resolve_bus(id, bus_override)
	if target != "" and player != null:
		player.set("bus", StringName(target))
	return target


## Suggested mix trim (dB) for an id, by category: UI -8, footsteps -7, ambience -14, music -10,
## SFX categories (boot/player/items/radio/world/monsters) -5. Unknown -> -6. These are only
## suggestions: the play helpers apply whatever `volume_db` argument the caller passes.
static func default_volume_db(id: String) -> float:
	var cat := category(id)
	if cat == "":
		return DEFAULT_VOLUME_DB
	return float(CATEGORY_VOLUME_DB.get(cat, DEFAULT_VOLUME_DB))


# ---------------------------------------------------------------------------
# Variation helpers
# ---------------------------------------------------------------------------

static func _variation_stem(base_id: String) -> String:
	var s := base_id.strip_edges().to_lower()
	if s.begins_with("res://"):
		s = s.get_file().get_basename()
	elif s.ends_with(".wav"):
		s = s.get_basename()
	var cut := s.rfind("_")
	if cut > 0 and cut + 1 < s.length():
		var tail := s.substr(cut + 1)
		var all_digits := true
		for i in tail.length():
			var ch := tail.unicode_at(i)
			if ch < 48 or ch > 57:
				all_digits = false
				break
		if all_digits:
			s = s.substr(0, cut)
	return s


## Pick a numbered variant of a base id: `variation_id("footstep_walk", 2)` -> "footstep_walk_2".
## 1-based `index`, wrapped into 1..count. A variant id may be passed as base ("footstep_walk_2" ->
## stem "footstep_walk"). Falls back to the base id itself when it is a known non-variant sound
## (e.g. "boot_post_beep"); unknown base -> "".
static func variation_id(base_id: String, index: int, count: int = 4) -> String:
	var n := maxi(count, 1)
	var stem := _variation_stem(base_id)
	if stem == "":
		return ""
	# Effective cycle = the existing numbered variants 1..count (count is an upper bound).
	var avail := 0
	for k in range(1, n + 1):
		if SOUND_IDS.has("%s_%d" % [stem, k]):
			avail = k
		else:
			break
	if avail > 0:
		return "%s_%d" % [stem, posmod(index - 1, avail) + 1]
	if SOUND_IDS.has(stem):
		return stem
	return ""


## Random numbered variant using `rng` (deterministic sequence when an rng is supplied; otherwise a
## lazily-created module RNG).
static func random_variation(base_id: String, count: int = 4, rng: RandomNumberGenerator = null) -> String:
	var r := rng
	if r == null:
		if _rng == null:
			_rng = RandomNumberGenerator.new()
			_rng.randomize()
		r = _rng
	var n := maxi(count, 1)
	return variation_id(base_id, r.randi_range(1, n), n)


# ---------------------------------------------------------------------------
# Playback helpers
# ---------------------------------------------------------------------------

## Fire-and-forget 2D one-shot: child AudioStreamPlayer on `parent`, routed to
## `bus_override` (when non-empty and valid) or `bus_for(id)`, auto-freed on `finished`.
## Safe with null/invalid parent, unknown id, parent outside the tree (returns the configured
## player without starting it) or headless. `volume_db` is applied exactly as given.
static func play_one_shot(parent: Node, id: String, volume_db: float = -6.0, pitch_scale: float = 1.0, bus_override: String = "") -> AudioStreamPlayer:
	if parent == null or not is_instance_valid(parent):
		return null
	var stream_id := normalize_id(id)
	var s := stream(id)
	if s == null:
		return null
	var p := AudioStreamPlayer.new()
	p.name = "ArtSfx_" + stream_id
	p.stream = s
	_apply_bus(p, stream_id, bus_override)
	p.volume_db = volume_db
	p.pitch_scale = pitch_scale
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	if p.is_inside_tree():
		p.play()
	return p


## Looping 2D player (caller owns it; `queue_free()` to stop): duplicates the cached WAV so loop
## flags never leak to one-shots, sets LOOP_FORWARD over the whole file, optional linear fade-in
## (seconds, needs the parent in-tree), routed like `play_one_shot`. Any known id is accepted, but
## ids not flagged in `LOOP_SAFE_IDS` push a one-time warning (their edges are not crossfaded).
## Safe with null/invalid parent, unknown id, out-of-tree parent or headless.
static func play_loop(parent: Node, id: String, volume_db: float = -6.0, fade_in: float = 0.0, bus_override: String = "") -> AudioStreamPlayer:
	if parent == null or not is_instance_valid(parent):
		return null
	var full := normalize_id(id)
	var base := stream(id)
	if base == null:
		return null
	if not LOOP_SAFE_IDS.has(full) and not _loop_warned.has(full):
		_loop_warned[full] = true
		push_warning("ArtAudio.play_loop: '%s' is not loop-safe (see ArtAudio.LOOP_SAFE_IDS)" % full)
	var s: AudioStream = base
	if base is AudioStreamWAV:
		var w := base.duplicate() as AudioStreamWAV
		if w != null:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			var end_samples := int(round(w.get_length() * float(w.mix_rate)))
			if end_samples > 0:
				w.loop_end = end_samples
			s = w
	var p := AudioStreamPlayer.new()
	p.name = "ArtLoop_" + full
	p.stream = s
	_apply_bus(p, full, bus_override)
	p.volume_db = volume_db
	parent.add_child(p)
	if not p.is_inside_tree():
		return p
	if fade_in > 0.01:
		p.volume_db = -80.0
		p.play()
		var tw := p.create_tween()
		if tw != null:
			tw.tween_property(p, "volume_db", volume_db, fade_in)
	else:
		p.play()
	return p


## Positional one-shot (monsters / world / traps): child AudioStreamPlayer3D on `parent` routed via
## `bus_for(id)` (normally "SFX"), inverse-distance attenuation with `unit_size` / `max_distance`,
## placed at `world_pos` (global_position when `parent` is in the tree, local position otherwise),
## auto-freed on `finished`. `volume_db` is applied exactly as given (default 0 dB; position
## attenuates). Null/invalid parent, unknown id or out-of-tree parent are safe (configures without
## playing when outside the tree).
static func play_spatial(parent: Node3D, id: String, world_pos: Vector3, volume_db: float = 0.0, pitch_scale: float = 1.0, max_distance: float = 24.0, unit_size: float = 4.0) -> AudioStreamPlayer3D:
	if parent == null or not is_instance_valid(parent):
		return null
	var full := normalize_id(id)
	var s := stream(id)
	if s == null:
		return null
	var p := AudioStreamPlayer3D.new()
	p.name = "Art3D_" + full
	p.stream = s
	_apply_bus(p, full, "")
	p.volume_db = volume_db
	p.pitch_scale = pitch_scale
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.unit_size = maxf(unit_size, 0.01)
	p.max_distance = maxf(max_distance, p.unit_size + 0.01)
	parent.add_child(p)
	if parent.is_inside_tree():
		p.global_position = world_pos
	else:
		p.position = world_pos
	p.finished.connect(p.queue_free)
	if p.is_inside_tree():
		p.play()
	return p
