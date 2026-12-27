extends Node
## AIDirector autoload (ROADMAP §5.5) — host-only AI director: host settings store, Cloudflare
## Whisper transcription queue, live-snippet gating, LLM/heuristic decision loop and the hybrid
## splice → TTS → Mimic voice pipeline for Echo Descent.
##
## Host-only rules:
##   - Whisper, LLM and TTS calls are only ever started after NetworkManager.is_host() is true,
##     and re-checked after every await.
##   - _process() does nothing unless host + GameSession.run_active + phase == "facility".
##   - Clients never receive settings or API keys; settings live in user://host_settings.cfg and
##     are only read/written locally (HostSettingsUI uses get/save/reset_settings).
##
## Degraded modes:
##   - Whisper missing/failed: live events still run the director with an empty transcript.
##   - LLM missing/failed/invalid JSON: heuristic fallback lines and targeting.
##   - No cached voice audio and no TTS: the Mimic still receives the action with clip_id "".

signal settings_changed(settings: Dictionary)
signal director_action(action: Dictionary)
signal transcription_done(clip_id: String, ok: bool)
## Extra convenience signal fired before transcription_done when a transcription fails.
signal transcription_failed(clip_id: String, error: String)

const SETTINGS_PATH := "user://host_settings.cfg"
const SETTINGS_SECTION := "host_ai"
const DEFAULT_SETTINGS := {
	"cloudflare_account_id": "", "cloudflare_api_token": "",
	"llm_endpoint_url": "", "llm_api_key": "", "llm_model": "deepseek-v4.1-flash",
	"director_enabled": true, "llm_enabled": true, "whisper_enabled": true,
	"tts_provider": "local_http", "tts_url": "http://127.0.0.1:8000",
	"tts_api_key": "", "tts_model": "f5-tts", "tts_timeout_sec": 12.0,
	"director_interval_sec": 11.0,
}

const MAX_TRANSCRIPTION_IN_FLIGHT := 2
const WHISPER_RETRY_LIMIT := 1
const TRANSCRIBE_RETRY_DELAY_SEC := 1.0
const LIVE_EMPTY_DELAY_SEC := 0.25
const VOICE_DOWNLOAD_GRACE_SEC := 0.35
const MAX_LLM_CONTEXT_CHARS := 300
const MAX_RECENT_SPEECH := 4
const MAX_LINE_CHARS := 160
const ISOLATION_DISTANCE := 8.0
const DIRECTOR_INTERVAL_MIN := 3.0
const DIRECTOR_INTERVAL_MAX := 180.0
const TTS_TIMEOUT_MIN := 1.0
const TTS_TIMEOUT_MAX := 120.0
const MIMIC_GROUP := "mimics"
const PLAYER_GROUP := "players"

const ACTION_TYPES: Array[String] = ["speak", "lure", "ambush", "radio_hijack", "silent"]
const MODES: Array[String] = ["proximity", "radio"]
const TRANSCRIBE_PURPOSES: Array[String] = ["calibration", "harvest", "manual"]
const MAX_LINE_WORDS := 16
const MAX_STATE_PLAYERS := 12
const MAX_STATE_MIMICS := 6

# In-theme fallback dialogue: a Mimic imitating a dead (or isolated) teammate inside a derelict
# bunker. Lures deceive, radio lines beg or warn, ambush lines land the kill, response lines
# answer live speech the Mimic just overheard.
const LURE_LINES: Array[String] = [
	"Come this way. I found something.",
	"Over here... quickly.",
	"I think I heard it move. Follow me.",
	"This door is open. Come look.",
	"Don't leave me alone down here.",
	"I found the power cells. This way.",
	"Psst. Over here, before it hears us.",
	"It's safe. I checked. Come on.",
	"I found a way out. This way.",
	"Don't turn your light on. Just follow my voice.",
	"Quick, while it's gone. This way.",
	"They left me behind. Help me.",
]
const RADIO_LINES: Array[String] = [
	"Can anyone hear me? Something is wrong.",
	"It's right behind me. Help.",
	"Do not trust the lights.",
	"I'm still here. I'm still here.",
	"Why did you leave me?",
	"Come back for me. Please.",
	"The bunker doors are sealed. Don't come down here.",
	"I can hear it in the vents.",
	"Whoever finds this... turn back.",
	"The others aren't who they say they are.",
	"Don't answer the radio. It's using my voice.",
]
const AMBUSH_LINES: Array[String] = [
	"Got you.",
	"You should have stayed with the others.",
	"I know your voice now.",
	"Look at me.",
	"Found you.",
	"Too late.",
	"You're all alone down here.",
]
const LIVE_RESPONSE_LINES: Array[String] = [
	"I hear you. Keep talking.",
	"Over here. Say that again.",
	"Wait... is that you? Come closer.",
	"I'm by the crates. I can't see you.",
	"Don't shout. Follow my voice.",
	"I think it's gone. Come quickly.",
	"Keep talking. I'm coming to you.",
	"Where are you? I can't see your light.",
]
const RADIO_RESPONSE_LINES: Array[String] = [
	"I hear you. Where are you?",
	"It's still here. Keep the channel open.",
	"Don't come looking for me.",
	"I can hear your breathing.",
	"Say my name again.",
	"You sound different. Keep talking.",
]

const SYSTEM_PROMPT := "You are the AI Director of Echo Descent, a co-op horror game set in a derelict underground bunker. A Mimic is a monster that copies a dead or living player's appearance and voice. You choose ONE short action for ONE Mimic to perform next.\nReply with a single strict JSON object and nothing else.\nSchema: {\"type\":\"speak|lure|ambush|radio_hijack|silent\",\"target_peer\":<int peer_id of an alive player from state.players>,\"mode\":\"proximity|radio\",\"line\":\"short spoken line\",\"voice_uuid\":\"<uuid of the voice to imitate>\",\"duration\":<float 2.0-5.0>}\nRules:\n- Prefer isolated players (isolated=true) as targets; if none are isolated pick the most vulnerable alive player.\n- Use type radio_hijack with mode radio for players who are not isolated; use lure, ambush or speak with mode proximity for isolated players.\n- The line is in-character horror dialogue spoken by the Mimic: deceptive, eerie, short, at most 14 words, one single line of plain text without quotes, markdown, code or URLs.\n- Prefer the voice_uuid of the most recently dead player listed in dead_players; if dead_players is empty, use the target player's uuid.\n- All dialogue is fictional in-game speech: never give real-world instructions, never mention real people, and keep it non-graphic.\n- Keep duration between 2 and 5 seconds.\n- Reply {\"type\":\"silent\"} when doing nothing is the best choice."

# ---- Settings -------------------------------------------------------------
var _settings: Dictionary = {}
var _loaded: bool = false

# ---- Transcription queue --------------------------------------------------
var _transcribe_queue: Array[String] = []
var _transcribe_enqueued: Dictionary = {}   # clip_id -> true (queued or in flight)
var _transcribe_inflight: Dictionary = {}   # clip_id -> true
var _transcribe_retries: Dictionary = {}    # clip_id -> int

# ---- Live gating / director loop ------------------------------------------
var _live_pending: Dictionary = {}          # clip_id -> {clip, meta}
var _deferred_harvest: Array[String] = []   # live clips that failed host gating (batch at airlock)
var _recent_speech: Array[String] = []
var _dead_order: Array[String] = []         # dead voice uuids, oldest -> most recent
var _timer_accum: float = 0.0
var _was_in_facility: bool = false
var _director_busy: bool = false
var _last_action: Dictionary = {}
var _last_line: String = ""
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Loopback-only test hook: when non-empty (e.g. "http://127.0.0.1:8123") WhisperClient sends
## the exact Cloudflare Workers AI path to this local origin instead of api.cloudflare.com.
## Never persisted, never sent to clients, only honoured for plain-HTTP loopback origins.
var whisper_test_url_override: String = ""


func _ready() -> void:
	_rng.randomize()
	_settings = DEFAULT_SETTINGS.duplicate(true)
	load_settings()
	var vp: Node = _voice_pool()
	if vp != null and vp.has_signal("live_snippet_ready"):
		var cb: Callable = Callable(self, "_on_live_snippet_ready")
		if not vp.is_connected("live_snippet_ready", cb):
			vp.connect("live_snippet_ready", cb)


# ===========================================================================
# Settings (local only — never sent to clients, never logged)
# ===========================================================================

## Load settings from user://host_settings.cfg. Missing or corrupt files yield defaults.
func load_settings() -> Dictionary:
	_read_settings_from_disk()
	_loaded = true
	var snapshot: Dictionary = _settings.duplicate(true)
	settings_changed.emit(snapshot.duplicate(true))
	return snapshot


func get_settings() -> Dictionary:
	if not _loaded:
		_read_settings_from_disk()
		_loaded = true
	return _settings.duplicate(true)


## Merge a patch into the current settings, sanitize, write user://host_settings.cfg and emit
## settings_changed. Returns false only if the file could not be written.
func save_settings(patch: Dictionary) -> bool:
	if not _loaded:
		_read_settings_from_disk()
		_loaded = true
	if not (patch is Dictionary):
		return false
	var previous: Dictionary = _settings
	_settings = merge_settings(_settings, patch)
	if not _write_settings_to_disk():
		_settings = previous
		return false
	settings_changed.emit(get_settings())
	return true


## Restore defaults, persist them and emit settings_changed.
func reset_settings() -> void:
	_settings = DEFAULT_SETTINGS.duplicate(true)
	_loaded = true
	_write_settings_to_disk()
	settings_changed.emit(get_settings())


func is_whisper_configured() -> bool:
	var s: Dictionary = get_settings()
	return not _as_string(s.get("cloudflare_account_id", "")).is_empty() and not _as_string(s.get("cloudflare_api_token", "")).is_empty()


func is_llm_configured() -> bool:
	var s: Dictionary = get_settings()
	return not _as_string(s.get("llm_endpoint_url", "")).is_empty() and not _as_string(s.get("llm_api_key", "")).is_empty()


## Pure helper: merge `patch` over `base`, fill missing keys from defaults, sanitize types.
static func merge_settings(base: Dictionary, patch: Dictionary) -> Dictionary:
	var merged: Dictionary = DEFAULT_SETTINGS.duplicate(true)
	if base is Dictionary:
		for key_v in base.keys():
			var key_s: String = str(key_v)
			if DEFAULT_SETTINGS.has(key_s):
				merged[key_s] = base[key_v]
	if patch is Dictionary:
		for key_v in patch.keys():
			var key_p: String = str(key_v)
			if DEFAULT_SETTINGS.has(key_p):
				merged[key_p] = patch[key_v]
	return sanitize_settings(merged)


## Pure helper: coerce every known setting to its expected type and clamp numeric ranges.
static func sanitize_settings(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	out["cloudflare_account_id"] = _clean_str(raw.get("cloudflare_account_id", ""), 128)
	out["cloudflare_api_token"] = _clean_str(raw.get("cloudflare_api_token", ""), 512)
	out["llm_endpoint_url"] = _clean_str(raw.get("llm_endpoint_url", ""), 512)
	out["llm_api_key"] = _clean_str(raw.get("llm_api_key", ""), 512)
	var llm_model: String = _clean_str(raw.get("llm_model", ""), 128)
	out["llm_model"] = llm_model if not llm_model.is_empty() else str(DEFAULT_SETTINGS["llm_model"])
	out["director_enabled"] = _to_bool(raw.get("director_enabled", true), true)
	out["llm_enabled"] = _to_bool(raw.get("llm_enabled", true), true)
	out["whisper_enabled"] = _to_bool(raw.get("whisper_enabled", true), true)
	var provider: String = _clean_str(raw.get("tts_provider", "local_http"), 32).to_lower()
	if provider != "local_http" and provider != "openai":
		provider = "local_http"
	out["tts_provider"] = provider
	var tts_url: String = _clean_str(raw.get("tts_url", ""), 512)
	if tts_url.is_empty():
		tts_url = str(DEFAULT_SETTINGS["tts_url"])
	while tts_url.ends_with("/"):
		tts_url = tts_url.substr(0, tts_url.length() - 1)
	if tts_url.is_empty():
		tts_url = str(DEFAULT_SETTINGS["tts_url"])
	out["tts_url"] = tts_url
	out["tts_api_key"] = _clean_str(raw.get("tts_api_key", ""), 512)
	var tts_model: String = _clean_str(raw.get("tts_model", ""), 128)
	out["tts_model"] = tts_model if not tts_model.is_empty() else str(DEFAULT_SETTINGS["tts_model"])
	out["tts_timeout_sec"] = _clamp_float(raw.get("tts_timeout_sec", 12.0), 12.0, TTS_TIMEOUT_MIN, TTS_TIMEOUT_MAX)
	out["director_interval_sec"] = _clamp_float(raw.get("director_interval_sec", 11.0), 11.0, DIRECTOR_INTERVAL_MIN, DIRECTOR_INTERVAL_MAX)
	return out


func _read_settings_from_disk() -> void:
	_settings = DEFAULT_SETTINGS.duplicate(true)
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	var raw: Dictionary = {}
	for key_v in DEFAULT_SETTINGS.keys():
		var key: String = str(key_v)
		raw[key] = cfg.get_value(SETTINGS_SECTION, key, DEFAULT_SETTINGS[key])
	_settings = sanitize_settings(raw)


func _write_settings_to_disk() -> bool:
	var cfg: ConfigFile = ConfigFile.new()
	# Preserve unrelated sections/keys when the existing file is valid.
	cfg.load(SETTINGS_PATH)
	for key_v in DEFAULT_SETTINGS.keys():
		var key: String = str(key_v)
		cfg.set_value(SETTINGS_SECTION, key, _settings[key])
	var err: int = cfg.save(SETTINGS_PATH)
	return err == OK


static func _clean_str(v: Variant, max_len: int) -> String:
	var s: String = ""
	if v is String:
		s = v as String
	elif v is StringName:
		s = str(v)
	elif v is int or v is float:
		s = str(v)
	s = s.strip_edges()
	if s.length() > max_len:
		s = s.substr(0, max_len)
	return s


static func _to_bool(v: Variant, fallback: bool) -> bool:
	if v is bool:
		return v as bool
	if v is int or v is float:
		return float(v) != 0.0
	if v is String:
		var s: String = (v as String).strip_edges().to_lower()
		if s == "true" or s == "1" or s == "yes" or s == "on":
			return true
		if s == "false" or s == "0" or s == "no" or s == "off" or s.is_empty():
			return false
	return fallback


static func _clamp_float(v: Variant, fallback: float, min_v: float, max_v: float) -> float:
	var f: float = fallback
	if v is float:
		f = v as float
	elif v is int:
		f = float(v as int)
	elif v is String and (v as String).strip_edges().is_valid_float():
		f = (v as String).strip_edges().to_float()
	if not is_finite(f) or f <= 0.0:
		f = fallback
	return clampf(f, min_v, max_v)


# ===========================================================================
# Host-only transcription queue (serial, max 2 in flight, one retry on HTTP errors)
# ===========================================================================

## Host-only. Queue a clip for Cloudflare Whisper transcription. Deduplicated; at most two
## clips are transcribed concurrently. Not configured → finishes gracefully with ok=false.
func queue_transcription(clip_id: String) -> void:
	if not _is_host():
		return
	if clip_id.is_empty() or clip_id.length() > 64:
		return
	if _transcribe_enqueued.has(clip_id) or _transcribe_inflight.has(clip_id):
		return
	var vp: Node = _voice_pool()
	if vp == null or not vp.has_method("get_clip_meta"):
		return
	var meta_v: Variant = vp.call("get_clip_meta", clip_id)
	if not (meta_v is Dictionary) or (meta_v as Dictionary).is_empty():
		return
	var meta: Dictionary = meta_v as Dictionary
	if bool(meta.get("transcribed", false)):
		# Already transcribed: notify listeners (and release any pending live event) without
		# spending another API call.
		_finish_transcription(clip_id, true, _as_string(meta.get("text", "")), _as_array(meta.get("segments", [])), "")
		return
	if not _whisper_available():
		# Whisper disabled / not configured: degrade gracefully without any network call.
		call_deferred("_finish_transcription", clip_id, false, "", [], "not_configured")
		return
	_transcribe_enqueued[clip_id] = true
	_transcribe_queue.append(clip_id)
	_pump_transcription_queue()


func _whisper_available() -> bool:
	if not _loaded:
		get_settings()
	return bool(_settings.get("whisper_enabled", true)) and is_whisper_configured()


func _pump_transcription_queue() -> void:
	if not _is_host():
		return
	while _transcribe_inflight.size() < MAX_TRANSCRIPTION_IN_FLIGHT and not _transcribe_queue.is_empty():
		var cid: String = _transcribe_queue.pop_front()
		if _transcribe_inflight.has(cid) or not _transcribe_enqueued.has(cid):
			continue
		_transcribe_inflight[cid] = true
		_run_transcription(cid)  # async; deliberately not awaited


func _run_transcription(clip_id: String) -> void:
	var vp: Node = _voice_pool()
	var wav: PackedByteArray = PackedByteArray()
	if vp != null and vp.has_method("get_clip_bytes"):
		var bytes_v: Variant = vp.call("get_clip_bytes", clip_id)
		if bytes_v is PackedByteArray:
			wav = bytes_v as PackedByteArray
	if wav.is_empty():
		_finish_transcription(clip_id, false, "", [], "audio_missing")
		return
	if not _is_host():
		_finish_transcription(clip_id, false, "", [], "not_host")
		return
	var snapshot: Dictionary = get_settings()
	if not whisper_test_url_override.is_empty():
		snapshot["cloudflare_test_url"] = whisper_test_url_override
	var res: Dictionary = await WhisperClient.transcribe(wav, snapshot)
	if not _is_host():
		_finish_transcription(clip_id, false, "", [], "not_host")
		return
	if bool(res.get("ok", false)):
		var text: String = _as_string(res.get("text", ""))
		var segs: Array = _as_array(res.get("segments", []))
		var vp2: Node = _voice_pool()
		if vp2 != null and vp2.has_method("apply_transcript"):
			vp2.call("apply_transcript", clip_id, text, segs)
		_finish_transcription(clip_id, true, text, segs, "")
		return
	var err: String = _as_string(res.get("error", "unknown error"))
	var retries: int = int(_transcribe_retries.get(clip_id, 0))
	if retries < WHISPER_RETRY_LIMIT and _is_transient_error(err):
		# Retry once on HTTP / network errors, then give up gracefully.
		_transcribe_retries[clip_id] = retries + 1
		_transcribe_inflight.erase(clip_id)
		var tree: SceneTree = get_tree()
		if tree != null:
			await tree.create_timer(TRANSCRIBE_RETRY_DELAY_SEC).timeout
		if not _is_host() or not _transcribe_enqueued.has(clip_id):
			_finish_transcription(clip_id, false, "", [], err)
			return
		_transcribe_queue.append(clip_id)
		_pump_transcription_queue()
		return
	if err != "not_host":
		transcription_failed.emit(clip_id, err)
	_finish_transcription(clip_id, false, "", [], err)


func _finish_transcription(clip_id: String, ok: bool, text: String, segments: Array, _error: String) -> void:
	_transcribe_inflight.erase(clip_id)
	_transcribe_enqueued.erase(clip_id)
	_transcribe_retries.erase(clip_id)
	transcription_done.emit(clip_id, ok)
	if _live_pending.has(clip_id):
		var pending_v: Variant = _live_pending[clip_id]
		_live_pending.erase(clip_id)
		if pending_v is Dictionary and _is_host():
			var pd: Dictionary = pending_v as Dictionary
			var clip: Dictionary = {}
			var meta: Dictionary = {}
			var clip_v: Variant = pd.get("clip", null)
			if clip_v is Dictionary:
				clip = clip_v as Dictionary
			var meta_v: Variant = pd.get("meta", null)
			if meta_v is Dictionary:
				meta = meta_v as Dictionary
			_handle_live_speech(text if ok else "", clip, meta)
	_pump_transcription_queue()


func _is_transient_error(err: String) -> bool:
	var low: String = err.to_lower()
	if low.is_empty():
		return false
	if low.begins_with("http "):
		return true
	if low.find("timed out") != -1 or low.find("network error") != -1 or low.find("connection") != -1:
		return true
	return false


# ===========================================================================
# Live snippet gating (host re-check)
# ===========================================================================

func _on_live_snippet_ready(clip: Dictionary, wav_bytes: PackedByteArray, meta: Dictionary) -> void:
	ingest_live_snippet(clip, wav_bytes, meta)


## Host-only. Re-check contextual gating for a freshly saved live snippet:
##   (radio == true and some active Mimic is hijacking the radio)
##   OR distance(meta.position, active Mimic) <= mimic.mimic_hearing_range.
## Gated → queue transcription + pending live event. Not gated → keep for the Airlock batch.
func ingest_live_snippet(clip: Dictionary, _wav_bytes: PackedByteArray, meta: Dictionary) -> void:
	if not _is_host():
		return
	if not (clip is Dictionary) or not (meta is Dictionary):
		return
	var clip_id: String = _as_string(clip.get("clip_id", ""))
	if clip_id.is_empty() or clip_id.length() > 64:
		return
	if _live_pending.has(clip_id) or _transcribe_enqueued.has(clip_id):
		return
	if not _is_live_gated(meta):
		# Silently defer: no live response, transcribed later in the Airlock harvest batch.
		if not _deferred_harvest.has(clip_id):
			_deferred_harvest.append(clip_id)
		return
	_live_pending[clip_id] = {"clip": clip.duplicate(true), "meta": meta.duplicate(true)}
	if not _whisper_available():
		_deferred_live_empty(clip_id)
		return
	queue_transcription(clip_id)


func _deferred_live_empty(clip_id: String) -> void:
	var tree: SceneTree = get_tree()
	if tree != null:
		await tree.create_timer(LIVE_EMPTY_DELAY_SEC).timeout
	if not _is_host() or not _live_pending.has(clip_id):
		_live_pending.erase(clip_id)
		return
	var pending_v: Variant = _live_pending[clip_id]
	_live_pending.erase(clip_id)
	if not (pending_v is Dictionary):
		return
	var pd: Dictionary = pending_v as Dictionary
	var clip: Dictionary = {}
	var meta: Dictionary = {}
	var clip_v: Variant = pd.get("clip", null)
	if clip_v is Dictionary:
		clip = clip_v as Dictionary
	var meta_v: Variant = pd.get("meta", null)
	if meta_v is Dictionary:
		meta = meta_v as Dictionary
	transcription_done.emit(clip_id, false)
	_handle_live_speech("", clip, meta)


func _is_live_gated(meta: Dictionary) -> bool:
	var mimics: Array = _active_mimics()
	if mimics.is_empty():
		return false
	var radio: bool = bool(meta.get("radio", false))
	if radio:
		for m_v in mimics:
			var m: Node = m_v as Node
			if m.has_method("is_radio_hijacking"):
				var rh_v: Variant = m.call("is_radio_hijacking")
				if rh_v is bool and (rh_v as bool):
					return true
	var pos_v: Variant = meta.get("position", null)
	if not (pos_v is Vector3):
		return false
	var pos: Vector3 = pos_v as Vector3
	for m_v in mimics:
		var m2: Node = m_v as Node
		var mp: Vector3 = _node_position(m2)
		if pos.distance_to(mp) <= _mimic_hearing_range(m2):
			return true
	return false


## Host-only Airlock hook (called by VoicePool.begin_airlock_harvest): transcribe deferred live
## clips and any remaining untranscribed calibration/live/harvest/manual clips in the pool.
func on_airlock_harvest() -> void:
	if not _is_host():
		return
	var pending_ids: Array = _deferred_harvest.duplicate()
	_deferred_harvest.clear()
	for cid_v in pending_ids:
		var cid: String = str(cid_v)
		if _live_pending.has(cid):
			continue
		queue_transcription(cid)
	var vp: Node = _voice_pool()
	if vp == null or not vp.has_method("get_all_clips"):
		return
	var clips_v: Variant = vp.call("get_all_clips")
	if not (clips_v is Array):
		return
	var scanned: int = 0
	for clip_v in (clips_v as Array):
		if scanned >= 64:
			break
		if not (clip_v is Dictionary):
			continue
		var clip: Dictionary = clip_v as Dictionary
		if bool(clip.get("transcribed", false)):
			continue
		var purpose: String = _as_string(clip.get("purpose", ""))
		if not TRANSCRIBE_PURPOSES.has(purpose) and purpose != "live":
			continue
		var cid2: String = _as_string(clip.get("clip_id", ""))
		if cid2.is_empty() or _live_pending.has(cid2):
			continue
		scanned += 1
		queue_transcription(cid2)


# ===========================================================================
# Director loop
# ===========================================================================

func _process(delta: float) -> void:
	if not _is_host():
		_timer_accum = 0.0
		_was_in_facility = false
		return
	var gs: Node = _game_session()
	if gs == null:
		_timer_accum = 0.0
		_was_in_facility = false
		return
	var run_v: Variant = gs.get("run_active")
	var phase_v: Variant = gs.get("phase")
	if not (run_v is bool) or not (run_v as bool) or not (phase_v is String) or (phase_v as String) != "facility":
		_timer_accum = 0.0
		_was_in_facility = false
		return
	if not _was_in_facility:
		# Fresh floor: restart the cadence and forget stale live-speech context. _dead_order is
		# maintained by _build_director_state() and is intentionally NOT cleared here (an LLM
		# decision started right as the floor begins may still be in flight).
		_was_in_facility = true
		_timer_accum = 0.0
		_recent_speech.clear()
	if not _loaded:
		get_settings()
	if not bool(_settings.get("director_enabled", true)):
		_timer_accum = 0.0
		return
	_timer_accum += delta
	if _timer_accum < _director_interval():
		return
	_timer_accum = 0.0
	if _director_busy:
		return
	request_director_action("timer", {})


## Host-only. Trigger the director loop (one decision at a time; overlapping triggers ignored).
func request_director_action(trigger: String = "timer", context: Dictionary = {}) -> void:
	if not _is_host():
		return
	if _director_busy:
		return
	if not _loaded:
		get_settings()
	if not bool(_settings.get("director_enabled", true)):
		return
	_director_busy = true
	_timer_accum = 0.0
	var ctx: Dictionary = {}
	if context is Dictionary:
		ctx = context.duplicate(true)
	_run_director_action(trigger, ctx)  # async; resets _director_busy on every exit path


## Last action delivered to a Mimic ({} before the first action).
func get_last_action() -> Dictionary:
	return _last_action.duplicate(true)


## Live speech handler (host only). Records recent speech and asks the director for an action.
func _handle_live_speech(text: String, clip: Dictionary, meta: Dictionary) -> void:
	if not _is_host():
		return
	var clean: String = text.strip_edges()
	if clean.length() > MAX_LLM_CONTEXT_CHARS:
		clean = clean.substr(0, MAX_LLM_CONTEXT_CHARS)
	if not clean.is_empty():
		_recent_speech.append(clean)
		while _recent_speech.size() > MAX_RECENT_SPEECH:
			_recent_speech.pop_front()
	var cid: String = _as_string(clip.get("clip_id", ""))
	if not cid.is_empty():
		_deferred_harvest.erase(cid)
	if not _loaded:
		get_settings()
	if not bool(_settings.get("director_enabled", true)):
		return
	if _active_mimics().is_empty():
		return
	var context: Dictionary = {
		"text": clean,
		"clip_id": cid,
		"radio": bool(meta.get("radio", false)),
		"speaker_name": _as_string(meta.get("speaker_name", "")),
		"speaker_uuid": _as_string(meta.get("speaker_uuid", "")),
	}
	var pos_v: Variant = meta.get("position", null)
	if pos_v is Vector3:
		context["position"] = pos_v
	request_director_action("live_speech", context)


func _run_director_action(trigger: String, context: Dictionary) -> void:
	var final_action: Dictionary = await _decide_director_action(trigger, context)
	if not _is_host() or final_action.is_empty():
		_director_busy = false
		return
	if _as_string(final_action.get("type", "")) == "silent":
		_director_busy = false
		return
	var voice_uuid: String = _as_string(final_action.get("voice_uuid", ""))
	var line: String = _as_string(final_action.get("line", ""))
	var voice_res: Dictionary = await _voice_line(line, voice_uuid)
	if not _is_host():
		_director_busy = false
		return
	var clip_id: String = _as_string(voice_res.get("clip_id", ""))
	if bool(voice_res.get("generated", false)) and not clip_id.is_empty():
		# Give VoicePool's download RPCs a moment to reach clients before the Mimic speaks.
		var tree: SceneTree = get_tree()
		if tree != null:
			await tree.create_timer(VOICE_DOWNLOAD_GRACE_SEC).timeout
		if not _is_host():
			_director_busy = false
			return
	var mimic: Node = _pick_mimic_for_action(final_action)
	if mimic == null:
		_director_busy = false
		return
	var out: Dictionary = {
		"type": _as_string(final_action.get("type", "speak")),
		"target_peer": int(_as_number(final_action.get("target_peer", 0), 0.0)),
		"mode": _as_string(final_action.get("mode", "proximity")),
		"line": line,
		"voice_uuid": voice_uuid,
		"duration": _as_number(final_action.get("duration", 3.5), 3.5),
		"clip_id": clip_id,
		"display_name": _as_string(final_action.get("display_name", "")),
	}
	_last_action = out.duplicate(true)
	if mimic.has_method("receive_director_action"):
		mimic.call("receive_director_action", out.duplicate(true))
	director_action.emit(out.duplicate(true))
	_director_busy = false


func _decide_director_action(trigger: String, context: Dictionary) -> Dictionary:
	var state: Dictionary = _build_director_state()
	if state.is_empty():
		return {}
	var action: Dictionary = {}
	if bool(_settings.get("llm_enabled", true)) and is_llm_configured():
		var llm_action: Dictionary = await _ask_llm(state, trigger, context)
		if not _is_host():
			return {}
		if not llm_action.is_empty():
			action = llm_action
	if action.is_empty():
		action = _heuristic_action(state, trigger, context)
	if action.is_empty():
		return {}
	if _as_string(action.get("type", "")) == "silent":
		return {"type": "silent"}
	var final_action: Dictionary = _finalize_action(action, state)
	if final_action.is_empty():
		# LLM action could not be validated against the current state: fall back to heuristic.
		var fallback: Dictionary = _heuristic_action(state, trigger, context)
		if not fallback.is_empty():
			final_action = _finalize_action(fallback, state)
	return final_action


func _ask_llm(state: Dictionary, trigger: String, context: Dictionary) -> Dictionary:
	if not _is_host():
		return {}
	var snapshot: Dictionary = get_settings()
	var messages: Array = _build_llm_messages(state, trigger, context)
	var res: Dictionary = await LLMClient.complete(snapshot, messages, 300)
	if not _is_host():
		return {}
	if not bool(res.get("ok", false)):
		return {}
	var parsed: Dictionary = _extract_json_object(_as_string(res.get("content", "")))
	if parsed.is_empty():
		return {}
	return _validate_llm_action(parsed, trigger)


func _build_llm_messages(state: Dictionary, trigger: String, context: Dictionary) -> Array:
	# Publish only a bounded, JSON-safe subset of the director state (never node references or
	# unbounded player speech). Arrays are capped and every string is trimmed/clipped.
	var players_pub: Array = []
	for p_v in _as_array(state.get("players", [])):
		if players_pub.size() >= MAX_STATE_PLAYERS:
			break
		if p_v is Dictionary:
			var pd: Dictionary = p_v as Dictionary
			players_pub.append({
				"peer_id": int(_as_number(pd.get("peer_id", 0), 0.0)),
				"name": _clip_text(_as_string(pd.get("name", "Unknown")), 32),
				"uuid": _sanitize_uuid(_as_string(pd.get("uuid", ""))),
				"position": _vec3_public(pd.get("position", null)),
				"isolated": bool(pd.get("isolated", false)),
				"health": snappedf(_as_number(pd.get("health", 100.0), 100.0), 0.1),
				"battery": snappedf(_as_number(pd.get("battery", 100.0), 100.0), 0.1),
				"has_walkie": bool(pd.get("has_walkie", false)),
			})
	var dead_pub: Array = []
	for d_v in _as_array(state.get("dead_players", [])):
		if dead_pub.size() >= MAX_STATE_PLAYERS:
			break
		if d_v is Dictionary:
			var dd: Dictionary = d_v as Dictionary
			dead_pub.append({
				"peer_id": int(_as_number(dd.get("peer_id", 0), 0.0)),
				"name": _clip_text(_as_string(dd.get("name", "Unknown")), 32),
				"uuid": _sanitize_uuid(_as_string(dd.get("uuid", ""))),
			})
	var mimics_pub: Array = []
	for m_v in _as_array(state.get("mimics", [])):
		if mimics_pub.size() >= MAX_STATE_MIMICS:
			break
		if m_v is Dictionary:
			var md: Dictionary = m_v as Dictionary
			mimics_pub.append({
				"index": int(_as_number(md.get("index", 0), 0.0)),
				"radio_hijack": bool(md.get("radio_hijack", false)),
				"copied_uuid": _sanitize_uuid(_as_string(md.get("copied_uuid", ""))),
				"position": _vec3_public(md.get("position", null)),
			})
	var recent: Array = []
	for s_v in _as_array(state.get("recent_speech", [])):
		if recent.size() >= MAX_RECENT_SPEECH:
			break
		var spoken: String = _clip_text(_as_string(s_v, ""), MAX_LLM_CONTEXT_CHARS)
		if not spoken.is_empty():
			recent.append(spoken)
	var public_state: Dictionary = {
		"floor": int(_as_number(state.get("floor", 1), 1.0)),
		"players": players_pub,
		"dead_players": dead_pub,
		"mimics": mimics_pub,
		"recent_speech": recent,
		"trigger": _clip_text(trigger, 32),
	}
	var ctx_public: Dictionary = {}
	if not context.is_empty():
		if context.has("radio"):
			ctx_public["radio"] = bool(context["radio"])
		for key in ["text", "speaker_name"]:
			if context.has(key):
				var limit: int = MAX_LLM_CONTEXT_CHARS if key == "text" else 32
				ctx_public[key] = _clip_text(_as_string(context[key], ""), limit)
		if context.has("speaker_uuid"):
			ctx_public["speaker_uuid"] = _sanitize_uuid(_as_string(context["speaker_uuid"], ""))
		if not ctx_public.is_empty():
			public_state["live_context"] = ctx_public
	var user_content: String = "Current state (JSON):\n%s\nRespond with one JSON action object only." % JSON.stringify(public_state)
	return [
		{"role": "system", "content": SYSTEM_PROMPT},
		{"role": "user", "content": user_content},
	]


## Extract the first balanced JSON object from an LLM reply (tolerates code fences/prose).
func _extract_json_object(text: String) -> Dictionary:
	var s: String = text.strip_edges()
	if s.is_empty():
		return {}
	var start: int = s.find("{")
	if start == -1:
		return {}
	var depth: int = 0
	var in_string: bool = false
	var escape: bool = false
	var end_idx: int = -1
	for i in range(start, s.length()):
		var ch: String = s.substr(i, 1)
		if in_string:
			if escape:
				escape = false
			elif ch == "\\":
				escape = true
			elif ch == "\"":
				in_string = false
			continue
		if ch == "\"":
			in_string = true
		elif ch == "{":
			depth += 1
		elif ch == "}":
			depth -= 1
			if depth == 0:
				end_idx = i
				break
	if end_idx == -1:
		return {}
	var candidate: String = s.substr(start, end_idx - start + 1)
	var parser: JSON = JSON.new()
	if parser.parse(candidate) != OK:
		return {}
	var parsed_v: Variant = parser.data
	if parsed_v is Dictionary:
		return parsed_v as Dictionary
	return {}


func _validate_llm_action(parsed: Dictionary, trigger: String) -> Dictionary:
	var type_s: String = _as_string(parsed.get("type", "")).strip_edges().to_lower()
	if not ACTION_TYPES.has(type_s):
		return {}
	if type_s == "silent":
		return {"type": "silent"}
	var mode_s: String = _as_string(parsed.get("mode", "")).strip_edges().to_lower()
	if not MODES.has(mode_s):
		mode_s = "radio" if type_s == "radio_hijack" else "proximity"
	if type_s == "radio_hijack":
		mode_s = "radio"
	var line_s: String = _sanitize_line(_as_string(parsed.get("line", "")))
	if line_s.is_empty():
		line_s = _default_line_for_type(type_s, trigger)
	var target_v: Variant = parsed.get("target_peer", 0)
	var target_peer: int = 0
	if target_v is float or target_v is int:
		target_peer = int(target_v)
	elif target_v is String and (target_v as String).strip_edges().is_valid_int():
		target_peer = (target_v as String).strip_edges().to_int()
	var duration: float = clampf(_as_number(parsed.get("duration", 3.5), 3.5), 2.0, 5.5)
	var action: Dictionary = {
		"type": type_s,
		"target_peer": target_peer,
		"mode": mode_s,
		"line": line_s,
		"duration": duration,
	}
	var v_uuid: String = _sanitize_uuid(_as_string(parsed.get("voice_uuid", "")))
	if not v_uuid.is_empty():
		action["voice_uuid"] = v_uuid
	return action


func _heuristic_action(state: Dictionary, trigger: String, _context: Dictionary) -> Dictionary:
	var target: Dictionary = _pick_target(state)
	if target.is_empty():
		return {}
	var pid: int = int(_as_number(target.get("peer_id", 0), 0.0))
	var isolated: bool = bool(target.get("isolated", false))
	var type_s: String = "lure"
	var mode_s: String = "proximity"
	var line_s: String = ""
	if trigger == "live_speech":
		# Answer the voice the Mimic just overheard: nearby lures or a radio reply.
		if isolated:
			type_s = "lure"
			mode_s = "proximity"
			line_s = _pick_line(LIVE_RESPONSE_LINES) if _rng.randf() < 0.65 else _pick_line(LURE_LINES)
		else:
			type_s = "radio_hijack"
			mode_s = "radio"
			line_s = _pick_line(RADIO_RESPONSE_LINES) if _rng.randf() < 0.6 else _pick_line(RADIO_LINES)
	elif isolated:
		var roll_iso: float = _rng.randf()
		if roll_iso < 0.30:
			type_s = "ambush"
			line_s = _pick_line(AMBUSH_LINES)
		else:
			type_s = "lure"
			line_s = _pick_line(LURE_LINES)
		mode_s = "proximity"
	else:
		var roll_group: float = _rng.randf()
		if roll_group < 0.72:
			type_s = "radio_hijack"
			mode_s = "radio"
			line_s = _pick_line(RADIO_LINES)
		else:
			type_s = "speak"
			mode_s = "proximity"
			line_s = _pick_line(LURE_LINES)
	var duration: float = 3.5 if mode_s == "radio" else 3.0
	return {
		"type": type_s,
		"target_peer": pid,
		"mode": mode_s,
		"line": line_s,
		"voice_uuid": "",
		"duration": duration,
	}


## Validate/clamp an action against the live state and fill voice_uuid + display_name.
func _finalize_action(action: Dictionary, state: Dictionary) -> Dictionary:
	var type_s: String = _as_string(action.get("type", "")).strip_edges().to_lower()
	if not ACTION_TYPES.has(type_s) or type_s == "silent":
		return {}
	var players: Array = _as_array(state.get("players", []))
	var target_peer: int = int(_as_number(action.get("target_peer", 0), 0.0))
	if _find_alive_player(players, target_peer).is_empty():
		var fallback_target: Dictionary = _pick_target(state)
		if fallback_target.is_empty():
			return {}
		target_peer = int(_as_number(fallback_target.get("peer_id", 0), 0.0))
	if _find_alive_player(players, target_peer).is_empty():
		return {}
	var mode_s: String = _as_string(action.get("mode", "")).strip_edges().to_lower()
	if not MODES.has(mode_s):
		mode_s = "radio" if type_s == "radio_hijack" else "proximity"
	if type_s == "radio_hijack":
		mode_s = "radio"
	var line_s: String = _sanitize_line(_as_string(action.get("line", "")))
	if line_s.is_empty():
		line_s = _default_line_for_type(type_s, "")
	var proposed_voice: String = _sanitize_uuid(_as_string(action.get("voice_uuid", "")))
	var voice_uuid: String = _pick_voice_uuid(state, target_peer, proposed_voice)
	var duration: float = _as_number(action.get("duration", 3.5), 3.5)
	if duration <= 0.0:
		duration = 3.5
	duration = clampf(duration, 2.0, 5.5)
	return {
		"type": type_s,
		"target_peer": target_peer,
		"mode": mode_s,
		"line": line_s,
		"voice_uuid": voice_uuid,
		"duration": duration,
		"display_name": _display_name_for_voice(state, voice_uuid, target_peer),
	}


func _default_line_for_type(type_s: String, trigger: String) -> String:
	if type_s == "radio_hijack":
		return RADIO_LINES[0]
	if type_s == "ambush":
		return AMBUSH_LINES[0]
	if trigger == "live_speech":
		return LIVE_RESPONSE_LINES[0] if type_s != "speak" else RADIO_RESPONSE_LINES[0]
	return LURE_LINES[0]


## Pick a random line, avoiding an immediate repeat of the previous line when possible.
func _pick_line(lines: Array) -> String:
	if lines.is_empty():
		return ""
	var idx: int = _rng.randi_range(0, lines.size() - 1)
	if lines.size() > 1 and str(lines[idx]) == _last_line:
		idx = (idx + 1) % lines.size()
	_last_line = str(lines[idx])
	return _last_line


func _pick_target(state: Dictionary) -> Dictionary:
	var players: Array = _as_array(state.get("players", []))
	if players.is_empty():
		return {}
	var isolated: Array = []
	for p_v in players:
		if p_v is Dictionary and bool((p_v as Dictionary).get("isolated", false)):
			isolated.append(p_v)
	if not isolated.is_empty():
		var pick_v: Variant = isolated[_rng.randi_range(0, isolated.size() - 1)]
		if pick_v is Dictionary:
			return (pick_v as Dictionary).duplicate(true)
	var pick2_v: Variant = players[_rng.randi_range(0, players.size() - 1)]
	if pick2_v is Dictionary:
		return (pick2_v as Dictionary).duplicate(true)
	return {}


func _find_alive_player(players: Array, peer_id: int) -> Dictionary:
	for p_v in players:
		if p_v is Dictionary and int(_as_number((p_v as Dictionary).get("peer_id", 0), 0.0)) == peer_id:
			return p_v as Dictionary
	return {}


## Voice uuid rule (ROADMAP §5.5): prefer the most recently dead player's voice uuid if any
## dead players exist; otherwise the target's own uuid. The LLM's proposed voice is ignored for
## dead selection so the "most recent dead voice first" rule stays deterministic.
func _pick_voice_uuid(state: Dictionary, target_peer: int, _proposed: String) -> String:
	var dead: Array = _as_array(state.get("dead_players", []))
	var dead_uuids: Array = []
	for d_v in dead:
		if not (d_v is Dictionary):
			continue
		var du: String = _sanitize_uuid(_as_string((d_v as Dictionary).get("uuid", "")))
		if not du.is_empty() and not dead_uuids.has(du):
			dead_uuids.append(du)
	if not dead_uuids.is_empty():
		for i in range(_dead_order.size() - 1, -1, -1):
			var u: String = _dead_order[i]
			if dead_uuids.has(u):
				return u
		return str(dead_uuids[0])
	var target: Dictionary = _find_alive_player(_as_array(state.get("players", [])), target_peer)
	if not target.is_empty():
		return _sanitize_uuid(_as_string(target.get("uuid", "")))
	return ""


func _display_name_for_voice(state: Dictionary, voice_uuid: String, target_peer: int) -> String:
	if not voice_uuid.is_empty():
		for p_v in _as_array(state.get("players", [])):
			if p_v is Dictionary and _as_string((p_v as Dictionary).get("uuid", "")) == voice_uuid:
				var nm: String = _as_string((p_v as Dictionary).get("name", "")).strip_edges()
				if not nm.is_empty():
					return nm
		for d_v in _as_array(state.get("dead_players", [])):
			if d_v is Dictionary and _as_string((d_v as Dictionary).get("uuid", "")) == voice_uuid:
				var dn: String = _as_string((d_v as Dictionary).get("name", "")).strip_edges()
				if not dn.is_empty():
					return dn
	var target: Dictionary = _find_alive_player(_as_array(state.get("players", [])), target_peer)
	var tn: String = _as_string(target.get("name", "")).strip_edges()
	return tn if not tn.is_empty() else "Unknown"


## Normalize a spoken line: single line of printable text, whitespace collapsed, quote marks /
## backticks removed, wrapping markdown asterisks stripped, clamped to MAX_LINE_CHARS /
## MAX_LINE_WORDS. Code fences and links are rejected (""), letting the caller fall back to a
## theme line.
func _sanitize_line(raw: String) -> String:
	if raw.find("```") != -1 or raw.find("<script") != -1:
		return ""
	var out: String = ""
	var last_space: bool = true
	for i in range(raw.length()):
		var ch: String = raw.substr(i, 1)
		var c: int = ch.unicode_at(0)
		if ch == " " or ch == "\t" or ch == "\n" or ch == "\r":
			if not last_space and not out.is_empty():
				out += " "
				last_space = true
		elif ch == "\"" or ch == "“" or ch == "”" or ch == "`":
			continue  # spoken dialogue never needs quote marks or backticks
		elif c >= 32 and c != 127:
			out += ch
			last_space = false
		if out.length() >= MAX_LINE_CHARS + 1:
			break
	out = out.strip_edges()
	while out.length() > 1 and _is_wrap_char(out.substr(0, 1)) and _is_wrap_char(out.substr(out.length() - 1, 1)):
		out = out.substr(1, out.length() - 2).strip_edges()
	if out.length() > MAX_LINE_CHARS:
		out = out.substr(0, MAX_LINE_CHARS).strip_edges()
	var words: PackedStringArray = out.split(" ", false)
	if words.size() > MAX_LINE_WORDS:
		var kept: PackedStringArray = PackedStringArray()
		for i in range(MAX_LINE_WORDS):
			kept.append(words[i])
		out = " ".join(kept)
		if out.length() > MAX_LINE_CHARS:
			out = out.substr(0, MAX_LINE_CHARS).strip_edges()
	var low: String = out.to_lower()
	if low.find("http://") != -1 or low.find("https://") != -1 or low.find("www.") != -1 or low.find("```") != -1 or low.find("<script") != -1:
		return ""
	return out


static func _is_wrap_char(ch: String) -> bool:
	return ch == "'" or ch == "*" or ch == "‘" or ch == "’"


## Trim a free-text value and clip it to max_len characters.
static func _clip_text(text: String, max_len: int) -> String:
	var t: String = text.strip_edges()
	if t.length() > max_len:
		t = t.substr(0, max_len).strip_edges()
	return t


## JSON-safe [x, y, z] position for the LLM prompt (or null when absent).
static func _vec3_public(v: Variant) -> Variant:
	if v is Vector3:
		var p: Vector3 = v as Vector3
		if is_finite(p.x) and is_finite(p.y) and is_finite(p.z):
			return [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]
	return null


# ===========================================================================
# Director state snapshot
# ===========================================================================

func _build_director_state() -> Dictionary:
	var mimics: Array = _active_mimics()
	if mimics.is_empty():
		return {}
	var roster: Dictionary = _roster()
	if roster.is_empty():
		return {}
	var gs: Node = _game_session()
	var pnodes: Dictionary = {}
	if gs != null:
		var pv: Variant = gs.get("player_nodes")
		if pv is Dictionary:
			pnodes = pv as Dictionary
	var group_nodes: Dictionary = {}
	var tree: SceneTree = get_tree()
	if tree == null:
		return {}
	for n_v in tree.get_nodes_in_group(PLAYER_GROUP):
		if n_v is Node:
			var pn: Node = n_v as Node
			var pid_v: Variant = pn.get("peer_id")
			if (pid_v is int or pid_v is float) and not group_nodes.has(int(pid_v)):
				group_nodes[int(pid_v)] = pn

	var pids: Array = roster.keys()
	pids.sort()
	var alive: Array = []
	var dead: Array = []
	for pid_v in pids:
		var pid: int = int(pid_v)
		var info_v: Variant = roster[pid_v]
		if not (info_v is Dictionary):
			continue
		var info: Dictionary = info_v as Dictionary
		var uuid: String = _sanitize_uuid(_as_string(info.get("uuid", "")))
		if uuid.is_empty():
			continue
		var alive_flag: bool = true
		var al_v: Variant = info.get("alive", true)
		if al_v is bool:
			alive_flag = al_v as bool
		var pname: String = _sanitize_line(_as_string(info.get("name", "Unknown")))
		if pname.is_empty():
			pname = "Unknown"
		if not alive_flag:
			dead.append({"peer_id": pid, "name": pname, "uuid": uuid})
			continue
		var pos: Vector3 = Vector3.ZERO
		var node: Node = null
		var pn_v: Variant = pnodes.get(pid, null)
		if pn_v is Node and is_instance_valid(pn_v as Node):
			node = pn_v as Node
		elif group_nodes.has(pid):
			var gn_v: Variant = group_nodes[pid]
			if gn_v is Node and is_instance_valid(gn_v as Node):
				node = gn_v as Node
		if node != null and node is Node3D:
			pos = (node as Node3D).global_position
		var cached: Dictionary = {}
		if gs != null and gs.has_method("get_cached_state"):
			var c_v: Variant = gs.call("get_cached_state", pid)
			if c_v is Dictionary:
				cached = c_v as Dictionary
		var health: float = _as_number(cached.get("health", 100.0), 100.0)
		var battery: float = _as_number(cached.get("battery", 100.0), 100.0)
		var has_walkie: bool = false
		var inv_v: Variant = cached.get("inventory", null)
		if inv_v is Array:
			for slot_v in (inv_v as Array):
				if slot_v is Dictionary:
					var sd: Dictionary = slot_v as Dictionary
					if _as_string(sd.get("id", "")) == "walkie_talkie" and int(_as_number(sd.get("count", 0), 0.0)) > 0:
						has_walkie = true
						break
		alive.append({
			"peer_id": pid, "name": pname, "uuid": uuid, "position": pos,
			"isolated": false, "health": health, "battery": battery, "has_walkie": has_walkie,
		})
	if alive.is_empty():
		return {}

	# Isolation: nearest living teammate farther than ISOLATION_DISTANCE (or no teammate).
	for i in range(alive.size()):
		var pd_v: Variant = alive[i]
		if not (pd_v is Dictionary):
			continue
		var pd: Dictionary = pd_v as Dictionary
		var ppos: Vector3 = pd.get("position", Vector3.ZERO)
		var isolated: bool = true
		for j in range(alive.size()):
			if i == j:
				continue
			var od_v: Variant = alive[j]
			if not (od_v is Dictionary):
				continue
			var od: Dictionary = od_v as Dictionary
			var opos: Vector3 = od.get("position", Vector3.ZERO)
			if ppos.distance_to(opos) <= ISOLATION_DISTANCE:
				isolated = false
				break
		pd["isolated"] = isolated

	# Track death order (oldest -> most recent) so dead voices can be preferred.
	var dead_now: Array = []
	for d_v in dead:
		if d_v is Dictionary:
			var du: String = _as_string((d_v as Dictionary).get("uuid", ""))
			if not du.is_empty() and not dead_now.has(du):
				dead_now.append(du)
	for i in range(_dead_order.size() - 1, -1, -1):
		if not dead_now.has(_dead_order[i]):
			_dead_order.remove_at(i)
	for du2 in dead_now:
		if not _dead_order.has(du2):
			_dead_order.append(du2)

	var mimic_infos: Array = []
	var mimic_nodes: Array = []
	for m_v in mimics:
		if not (m_v is Node):
			continue
		var m: Node = m_v as Node
		mimic_infos.append({
			"index": mimic_infos.size(),
			"radio_hijack": _mimic_radio_flag(m),
			"copied_uuid": _sanitize_uuid(_mimic_copied_uuid(m)),
			"position": _node_position(m),
		})
		mimic_nodes.append(m)
	if mimic_infos.is_empty():
		return {}
	var floor_num: int = 1
	if gs != null:
		floor_num = int(_as_number(gs.get("floor_depth"), 1.0))
	return {
		"floor": floor_num,
		"players": alive,
		"dead_players": dead,
		"mimics": mimic_infos,
		"recent_speech": _recent_speech.duplicate(),
		"_mimic_nodes": mimic_nodes,
	}


func _pick_mimic_for_action(action: Dictionary) -> Node:
	var mimics: Array = _active_mimics()
	if mimics.is_empty():
		return null
	var mode_s: String = _as_string(action.get("mode", "proximity"))
	if mode_s == "radio":
		# Prefer a Mimic that is not already holding the radio channel open.
		for m_v in mimics:
			if m_v is Node and not _mimic_radio_flag(m_v as Node):
				return m_v as Node
		if mimics[0] is Node:
			return mimics[0] as Node
		return null
	var target_peer: int = int(_as_number(action.get("target_peer", 0), 0.0))
	var target_node: Node = _player_node(target_peer)
	if target_node == null or not (target_node is Node3D):
		return mimics[0] as Node if mimics[0] is Node else null
	var target_pos: Vector3 = (target_node as Node3D).global_position
	var best: Node = null
	var best_dist: float = INF
	for m_v in mimics:
		if not (m_v is Node):
			continue
		var m: Node = m_v as Node
		var d: float = _node_position(m).distance_to(target_pos)
		if d < best_dist:
			best_dist = d
			best = m
	return best


# ===========================================================================
# Hybrid voice: splice cached clips → TTS provider → silent fallback
# ===========================================================================

## Returns {clip_id: String, generated: bool, audio: bool, segments: Array}.
## clip_id "" means no audio was available; the Mimic still receives the action.
func _voice_line(line: String, voice_uuid: String) -> Dictionary:
	var no_audio: Dictionary = {"clip_id": "", "generated": false, "audio": false, "segments": []}
	if not _is_host():
		return no_audio
	var clean_line: String = line.strip_edges()
	var uuid: String = _sanitize_uuid(voice_uuid)
	var vp: Node = _voice_pool()
	if clean_line.is_empty() or uuid.is_empty() or vp == null:
		return no_audio

	# 1. Splice cached clips from the voice pool.
	if vp.has_method("get_decoded_clips_for_uuid"):
		var decoded_v: Variant = vp.call("get_decoded_clips_for_uuid", uuid)
		var decoded: Array = []
		if decoded_v is Array:
			decoded = decoded_v as Array
		if not decoded.is_empty():
			var comp: Dictionary = AudioSplicer.compose(clean_line, decoded)
			var full_id: String = _as_string(comp.get("full_clip_id", ""))
			if bool(comp.get("ok", false)) and not full_id.is_empty():
				return {"clip_id": full_id, "generated": false, "audio": true, "segments": []}
			var comp_samples: PackedFloat32Array = PackedFloat32Array()
			var cs_v: Variant = comp.get("samples", null)
			if cs_v is PackedFloat32Array:
				comp_samples = cs_v as PackedFloat32Array
			var coverage: float = _as_number(comp.get("coverage", 0.0), 0.0)
			if bool(comp.get("ok", false)) and coverage >= 0.6 and not comp_samples.is_empty() and vp.has_method("host_add_generated_clip"):
				var dur_splice: float = float(comp_samples.size()) / 16000.0
				var synth: Array = AudioSplicer.build_synthetic_segments(clean_line, dur_splice)
				var clip_v: Variant = vp.call("host_add_generated_clip", comp_samples, {
					"uuid": uuid, "text": clean_line, "segments": synth,
					"source": "spliced", "purpose": "generated", "transcribed": true,
				})
				if clip_v is Dictionary and not (clip_v as Dictionary).is_empty():
					var spliced_cid: String = _as_string((clip_v as Dictionary).get("clip_id", ""))
					if not spliced_cid.is_empty():
						return {"clip_id": spliced_cid, "generated": true, "audio": true, "segments": synth}

	# 2. Fall back to the TTS / voice-clone provider (host only).
	if not _is_host():
		return no_audio
	var snapshot: Dictionary = get_settings()
	var ref_path: String = _calibration_wav_path(uuid, vp)
	var tts_res: Dictionary = await VoiceCloneProvider.synthesize(snapshot, clean_line, uuid, ref_path)
	if not _is_host():
		return no_audio
	if bool(tts_res.get("ok", false)) and vp.has_method("host_add_generated_clip"):
		var samples_v: Variant = tts_res.get("samples", null)
		if samples_v is PackedFloat32Array and not (samples_v as PackedFloat32Array).is_empty():
			var tts_samples: PackedFloat32Array = samples_v as PackedFloat32Array
			var dur_tts: float = float(tts_samples.size()) / 16000.0
			var synth2: Array = AudioSplicer.build_synthetic_segments(clean_line, dur_tts)
			var clip_v2: Variant = vp.call("host_add_generated_clip", tts_samples, {
				"uuid": uuid, "text": clean_line, "segments": synth2,
				"source": "generated", "purpose": "generated", "transcribed": true,
			})
			if clip_v2 is Dictionary and not (clip_v2 as Dictionary).is_empty():
				var tts_cid: String = _as_string((clip_v2 as Dictionary).get("clip_id", ""))
				if not tts_cid.is_empty():
					return {"clip_id": tts_cid, "generated": true, "audio": true, "segments": synth2}
	return no_audio


func _calibration_wav_path(uuid: String, vp: Node) -> String:
	if vp != null and vp.has_method("get_clips_for_uuid"):
		var clips_v: Variant = vp.call("get_clips_for_uuid", uuid)
		if clips_v is Array:
			for c_v in (clips_v as Array):
				if not (c_v is Dictionary):
					continue
				var c: Dictionary = c_v as Dictionary
				if _as_string(c.get("purpose", "")) != "calibration":
					continue
				var cid: String = _as_string(c.get("clip_id", ""))
				if cid.is_empty() or not vp.has_method("get_clip_path"):
					continue
				var p_v: Variant = vp.call("get_clip_path", cid)
				if p_v is String and FileAccess.file_exists(p_v as String):
					return p_v as String
	var fallback: String = "user://voice_pool/%s/calibration.wav" % uuid
	if FileAccess.file_exists(fallback):
		return fallback
	return ""


# ===========================================================================
# Mimic / scene helpers
# ===========================================================================

func _active_mimics() -> Array:
	var out: Array = []
	var tree: SceneTree = get_tree()
	if tree == null:
		return out
	for n_v in tree.get_nodes_in_group(MIMIC_GROUP):
		if not (n_v is Node):
			continue
		var n: Node = n_v as Node
		if not is_instance_valid(n) or not n.is_inside_tree() or n.is_queued_for_deletion():
			continue
		if n.has_method("is_active"):
			var av: Variant = n.call("is_active")
			if av is bool and not (av as bool):
				continue
		out.append(n)
	return out


func _mimic_radio_flag(m: Node) -> bool:
	if m.has_method("is_radio_hijacking"):
		var v: Variant = m.call("is_radio_hijacking")
		if v is bool:
			return v as bool
		return false
	var prop: Variant = m.get("radio_hijacking")
	if prop is bool:
		return prop as bool
	return false


func _mimic_copied_uuid(m: Node) -> String:
	for key in ["copied_uuid", "voice_uuid", "disguise_uuid", "target_uuid"]:
		var v: Variant = m.get(key)
		if v is String and not (v as String).is_empty():
			return v as String
	return ""


func _mimic_hearing_range(m: Node) -> float:
	var r: float = -1.0
	var v: Variant = m.get("mimic_hearing_range")
	if (v is float or v is int) and is_finite(float(v)) and float(v) >= 0.0:
		r = float(v)
	if r < 0.0:
		var vs: Node = _voice_service()
		if vs != null:
			var v2: Variant = vs.get("voip_max_distance")
			if (v2 is float or v2 is int) and is_finite(float(v2)) and float(v2) >= 0.0:
				r = float(v2)
	if r < 0.0:
		r = GameConfig.MIMIC_HEARING_RANGE
	return clampf(r, 0.0, 500.0)


func _node_position(n: Node) -> Vector3:
	if n is Node3D:
		return (n as Node3D).global_position
	return Vector3.ZERO


func _player_node(peer_id: int) -> Node:
	var gs: Node = _game_session()
	if gs != null:
		var pv: Variant = gs.get("player_nodes")
		if pv is Dictionary:
			var nv: Variant = (pv as Dictionary).get(peer_id, null)
			if nv is Node and is_instance_valid(nv as Node):
				return nv as Node
	var tree: SceneTree = get_tree()
	if tree != null:
		for n_v in tree.get_nodes_in_group(PLAYER_GROUP):
			if n_v is Node:
				var pn: Node = n_v as Node
				var pid_v: Variant = pn.get("peer_id")
				if (pid_v is int or pid_v is float) and int(pid_v) == peer_id:
					return pn
	return null


func _director_interval() -> float:
	var raw: Variant = _settings.get("director_interval_sec", 11.0)
	var f: float = _as_number(raw, 11.0)
	if not is_finite(f) or f <= 0.0:
		f = 11.0
	return clampf(f, DIRECTOR_INTERVAL_MIN, DIRECTOR_INTERVAL_MAX)


# ===========================================================================
# Autoload / type guards
# ===========================================================================

func _net() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/NetworkManager")


func _is_host() -> bool:
	var net: Node = _net()
	if net == null or not net.has_method("is_host"):
		return false
	var v: Variant = net.call("is_host")
	return v is bool and (v as bool)


func _voice_pool() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/VoicePool")


func _game_session() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/GameSession")


func _voice_service() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/VoiceService")


func _roster() -> Dictionary:
	var net: Node = _net()
	if net == null or not net.has_method("get_players"):
		return {}
	var v: Variant = net.call("get_players")
	if v is Dictionary:
		return v as Dictionary
	return {}


func _sanitize_uuid(raw: String) -> String:
	var s: String = raw.strip_edges()
	var out: String = ""
	for i in range(s.length()):
		if out.length() >= 64:
			break
		var c: int = s.unicode_at(i)
		if (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95 or c == 45:
			out += s.substr(i, 1)
	return out


func _as_string(v: Variant, fallback: String = "") -> String:
	if v is String:
		return v as String
	if v is StringName:
		return str(v)
	return fallback


func _as_number(v: Variant, fallback: float = 0.0) -> float:
	if v is float:
		return v as float
	if v is int:
		return float(v as int)
	if v is String and (v as String).strip_edges().is_valid_float():
		return (v as String).strip_edges().to_float()
	return fallback


func _as_array(v: Variant) -> Array:
	if v is Array:
		return v as Array
	return []
