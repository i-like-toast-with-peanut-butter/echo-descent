class_name ArtAudio
extends RefCounted
## Echo Descent - procedural boot / intro audio pack runtime helpers (headless-safe, no autoload).
##
## WAVs live in `res://assets/audio/` (16-bit PCM mono 22,050 Hz, synthesized by
## `tools/art/build_audio.py`). Nothing here depends on an AudioServer device, the scene tree or
## an autoload: missing files return null, and the play helpers degrade silently when the parent
## is null, invalid, outside the tree or when audio is running headless.
##
## Sound ids (full ids; short aliases without the `boot_` prefix are accepted everywhere):
##   boot_relay_click  boot_psu_hum*  boot_fan_spinup  boot_drive_seek  boot_tape_rewind
##   boot_post_beep    boot_crt_degauss  boot_static_bed*  boot_uplink_chirp  boot_servo_stand
##   (* = loop-safe: quiet faded edges, intended for `play_loop()` / LOOP_FORWARD; all others are
##    one-shots, though they can still be looped if a caller wants.)
##
## IntroCutscene usage example:
##   ArtAudio.play_one_shot(self, "boot_relay_click", -4.0)          # power switch clunk
##   var hum := ArtAudio.play_loop(self, "boot_psu_hum", -8.0, 1.2)  # fades in over 1.2 s
##   ArtAudio.play_one_shot(self, "boot_fan_spinup", -7.0)
##   ArtAudio.play_one_shot(self, "boot_post_beep", -5.0)
##   ArtAudio.play_one_shot(self, "boot_servo_stand", -4.0)
##   if hum != null: hum.queue_free()                                # fade out / stop when done

const AUDIO_DIR := "res://assets/audio/"
const SOUND_IDS: Array[String] = [
	"boot_relay_click",
	"boot_psu_hum",
	"boot_fan_spinup",
	"boot_drive_seek",
	"boot_tape_rewind",
	"boot_post_beep",
	"boot_crt_degauss",
	"boot_static_bed",
	"boot_uplink_chirp",
	"boot_servo_stand",
]
## Ids whose WAVs start/end on quiet faded edges: safe to loop with `play_loop` (LOOP_FORWARD).
const LOOP_SAFE_IDS: Array[String] = ["boot_psu_hum", "boot_static_bed"]

static var _stream_cache: Dictionary = {}
static var _missing_cache: Dictionary = {}


## Normalize a sound id to its full `boot_*` id: accepts full ids, short aliases ("relay_click"),
## "boot_*.wav" and "res://assets/audio/boot_*.wav" paths. Unknown -> "".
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
	var pref := "boot_" + s
	if SOUND_IDS.has(pref):
		return pref
	return ""


## All full sound ids (10), in boot-sequence order.
static func ids() -> PackedStringArray:
	return PackedStringArray(SOUND_IDS)


## Ids that are loop-safe (currently `boot_psu_hum`, `boot_static_bed`).
static func loop_safe_ids() -> PackedStringArray:
	return PackedStringArray(LOOP_SAFE_IDS)


static func is_loop_safe(id: String) -> bool:
	return LOOP_SAFE_IDS.has(normalize_id(id))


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


## Cached AudioStream for a sound id (full id or short alias). Missing/unknown -> null.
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


## Fire-and-forget one-shot: creates an AudioStreamPlayer child on `parent`, sets stream/volume/pitch,
## plays it and frees it automatically on `finished`. Safe with null/invalid parent, unknown id,
## parent outside the tree (returns the configured player without starting it) or headless.
static func play_one_shot(parent: Node, id: String, volume_db: float = -6.0, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	if parent == null or not is_instance_valid(parent):
		return null
	var s := stream(id)
	if s == null:
		return null
	var p := AudioStreamPlayer.new()
	p.name = "ArtSfx_" + normalize_id(id)
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch_scale
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	if p.is_inside_tree():
		p.play()
	return p


## Looping player (duplicates the cached WAV so loop flags never leak to one-shots): sets
## LOOP_FORWARD over the whole file, optional linear fade-in (seconds, needs the parent in-tree).
## Safe with null/invalid parent, unknown id or headless. Caller owns the returned player
## (queue_free() it to stop; no auto-free).
static func play_loop(parent: Node, id: String, volume_db: float = -6.0, fade_in: float = 0.0) -> AudioStreamPlayer:
	if parent == null or not is_instance_valid(parent):
		return null
	var full := normalize_id(id)
	var base := stream(id)
	if base == null:
		return null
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
