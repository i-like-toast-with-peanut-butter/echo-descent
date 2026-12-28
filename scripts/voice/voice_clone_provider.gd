class_name VoiceCloneProvider
extends RefCounted
## Pluggable host-only TTS / voice-clone provider (ROADMAP §5.5).
##
## Host-only by contract: callers (AIDirector) must verify NetworkManager.is_host() before
## calling synthesize(). Settings are passed explicitly; this class never reads or persists
## host settings and never logs API keys.
##
## Providers:
##   "local_http" (default): POST <tts_url>/synthesize
##        JSON {text, voice_id, format:"wav", reference_audio_base64?: <calibration wav>}
##   "openai": POST <tts_url>/audio/speech
##        JSON {model, input, voice, response_format:"wav"}   (Bearer tts_api_key)
##   "cloudflare": Cloudflare Workers AI TTS (Deepgram Aura-2 by default)
##        POST https://api.cloudflare.com/client/v4/accounts/<id>/ai/run/<model>
##        JSON {text, speaker, encoding:"linear16", container:"wav", sample_rate:16000}
##        Bearer cloudflare_api_token (same account/token as Whisper); no local server needed.
## Adding a provider = new branch in synthesize().
##
## synthesize(settings, text, voice_uuid, reference_wav_path = "") ->
##   {ok: bool, samples: PackedFloat32Array (16 kHz mono), wav_bytes: PackedByteArray, error: String}
##
## Fast-fail: before issuing the HTTP request the endpoint's host:port is probed with a bounded
## non-blocking TCP handshake (<= PREFLIGHT_TIMEOUT_SEC, polled across frames). If nothing is
## accepting connections (e.g. no local TTS server on 127.0.0.1:8000) synthesize returns
## {ok:false, error:"TTS endpoint unreachable"} quickly instead of waiting out tts_timeout_sec.

const DEFAULT_TTS_URL := "http://127.0.0.1:8000"
const DEFAULT_TIMEOUT_SEC := 12.0
const MIN_TIMEOUT_SEC := 1.0
const MAX_TIMEOUT_SEC := 120.0
const DEFAULT_OPENAI_VOICE := "alloy"
const DEFAULT_OPENAI_MODEL := "tts-1"
const MAX_REFERENCE_BYTES := 1000000
const MAX_RESPONSE_BYTES := 4000000
const WAV_UTILS_PATH := "res://scripts/util/wav_utils.gd"
## Bounded TCP preflight before the HTTP request: a missing local TTS server (connection refused
## or an unroutable address) is reported within ~0.45 s instead of waiting for the HTTP timeout.
const PREFLIGHT_TIMEOUT_SEC := 0.45
const UNREACHABLE_ERROR := "TTS endpoint unreachable"
const CLOUDFLARE_TTS_HOST := "https://api.cloudflare.com"
const CLOUDFLARE_TTS_MODEL_DEFAULT := "@cf/deepgram/aura-2-en"
## Aura-2 English speakers; a voice_uuid maps deterministically to one so each unit/player
## keeps a consistent synthetic voice even without a cloned reference.
const CLOUDFLARE_TTS_SPEAKERS: Array[String] = ["amalthea", "andromeda", "apollo", "arcas", "aries", "asteria", "athena", "atlas", "aurora", "callista", "cora", "cordelia", "delia", "draco", "electra", "harmonia", "helena", "hera", "hermes", "hyperion", "iris", "janus", "juno", "jupiter", "luna", "mars", "minerva", "neptune", "odysseus", "ophelia", "orion", "orpheus", "pandora", "phoebe", "pluto", "saturn", "thalia", "theia", "vesta", "zeus"]
const CLOUDFLARE_TTS_MAX_TEXT := 2000


## Synthesize `text` with the configured provider. Never throws; failures return ok=false.
static func synthesize(settings: Dictionary, text: String, voice_uuid: String, reference_wav_path: String = "") -> Dictionary:
	var clean_text: String = text.strip_edges()
	if clean_text.is_empty():
		return _failure("Empty text")
	var provider: String = _setting_string(settings, "tts_provider", "local_http").to_lower()
	if provider.is_empty():
		provider = "local_http"
	var base_url: String = _base_url(settings)
	var timeout_sec: float = _timeout(settings)

	var url: String = ""
	var headers: PackedStringArray = PackedStringArray(["Content-Type: application/json", "Accept: application/json, audio/wav, */*"])
	var payload: Dictionary = {}
	var needs_preflight: bool = true
	match provider:
		"cloudflare":
			needs_preflight = false
			var account_id: String = _setting_string(settings, "cloudflare_account_id", "")
			var cf_token: String = _setting_string(settings, "cloudflare_api_token", "")
			if account_id.is_empty() or cf_token.is_empty():
				return _failure("Cloudflare TTS not configured")
			url = cloudflare_tts_url(settings, account_id)
			if url.is_empty():
				return _failure("Cloudflare TTS not configured")
			if clean_text.length() > CLOUDFLARE_TTS_MAX_TEXT:
				clean_text = clean_text.substr(0, CLOUDFLARE_TTS_MAX_TEXT)
			var speaker: String = cloudflare_tts_speaker(voice_uuid, _setting_string(settings, "tts_voice", ""))
			payload = {
				"text": clean_text,
				"speaker": speaker,
				"encoding": "linear16",
				"container": "wav",
				"sample_rate": 16000,
			}
			headers.append("Authorization: Bearer %s" % cf_token)
		"local_http":
			url = base_url if base_url.ends_with("/synthesize") else base_url + "/synthesize"
			payload = {
				"text": clean_text,
				"voice_id": voice_uuid,
				"format": "wav",
			}
			var ref_b64: String = _reference_audio_base64(reference_wav_path)
			if not ref_b64.is_empty():
				payload["reference_audio_base64"] = ref_b64
			var tts_key: String = _setting_string(settings, "tts_api_key", "")
			if not tts_key.is_empty():
				headers.append("Authorization: Bearer %s" % tts_key)
		"openai":
			url = base_url if base_url.ends_with("/audio/speech") else base_url + "/audio/speech"
			var model: String = _setting_string(settings, "tts_model", "")
			if model.is_empty():
				model = DEFAULT_OPENAI_MODEL
			var voice: String = voice_uuid.strip_edges()
			if voice.is_empty():
				voice = DEFAULT_OPENAI_VOICE
			payload = {
				"model": model,
				"input": clean_text,
				"voice": voice,
				"response_format": "wav",
			}
			var key: String = _setting_string(settings, "tts_api_key", "")
			if not key.is_empty():
				headers.append("Authorization: Bearer %s" % key)
		_:
			return _failure("Unknown TTS provider: %s" % provider)

	var tree: SceneTree = _scene_tree()
	if tree == null or tree.root == null:
		return _failure("Scene tree unavailable")
	# Fast-fail preflight: probe the endpoint's TCP port for at most ~0.45 s across frames so an
	# unconfigured local TTS server (refused / unreachable) returns immediately instead of
	# stalling the director for the full HTTP timeout. Public Cloudflare Workers AI skips this.
	if needs_preflight:
		var endpoint: Dictionary = parse_endpoint(url)
		if bool(endpoint.get("ok", false)):
			var host: String = str(endpoint.get("host", ""))
			var port: int = int(endpoint.get("port", 0))
			var reachable: bool = await _preflight_tcp(tree, host, port, PREFLIGHT_TIMEOUT_SEC)
			if not reachable:
				return _failure(UNREACHABLE_ERROR)
	var body: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()
	var http: Dictionary = await _http_post(tree, url, headers, body, timeout_sec)
	if not bool(http.get("ok", false)):
		return _failure(str(http.get("error", "Network error")))
	var status: int = int(http.get("status", 0))
	var resp_body: PackedByteArray = http.get("body", PackedByteArray()) as PackedByteArray
	if status < 200 or status >= 300:
		return _failure(_http_error(status, resp_body))
	var wav_res: Dictionary = extract_wav_bytes(resp_body)
	if not bool(wav_res.get("ok", false)):
		return _failure(str(wav_res.get("error", "Invalid audio payload")))
	var wav_bytes: PackedByteArray = wav_res.get("wav_bytes", PackedByteArray()) as PackedByteArray
	var samples: PackedFloat32Array = decode_wav_to_16k_mono(wav_bytes)
	if samples.is_empty():
		return _failure("Failed to decode synthesized WAV")
	return {"ok": true, "samples": samples, "wav_bytes": wav_bytes, "error": ""}


## Parse a provider URL into {ok, scheme, host, port, reachable_probe}. Only http/https URLs
## with an explicit valid host and port are probed; anything unusual skips the preflight and
## lets HTTPRequest report the error (reachable_probe=false).
static func parse_endpoint(url: String) -> Dictionary:
	var out: Dictionary = {"ok": false, "scheme": "", "host": "", "port": 0, "reachable_probe": false}
	var u: String = url.strip_edges()
	var sep: int = u.find("://")
	if sep <= 0:
		return out
	var scheme: String = u.substr(0, sep).to_lower()
	var default_port: int = 0
	if scheme == "http":
		default_port = 80
	elif scheme == "https":
		default_port = 443
	else:
		return out
	var rest: String = u.substr(sep + 3)
	var slash: int = rest.find("/")
	var authority: String = rest if slash == -1 else rest.substr(0, slash)
	var q: int = authority.find("?")
	if q != -1:
		authority = authority.substr(0, q)
	var hash_i: int = authority.find("#")
	if hash_i != -1:
		authority = authority.substr(0, hash_i)
	var at: int = authority.rfind("@")
	if at != -1:
		authority = authority.substr(at + 1)
	var host: String = ""
	var port_s: String = ""
	if authority.begins_with("["):
		var close_i: int = authority.find("]")
		if close_i == -1:
			return out
		host = authority.substr(1, close_i - 1)
		if close_i + 1 < authority.length():
			if authority.substr(close_i + 1, 1) != ":":
				return out
			port_s = authority.substr(close_i + 2)
	else:
		var colon: int = authority.rfind(":")
		if colon != -1:
			host = authority.substr(0, colon)
			port_s = authority.substr(colon + 1)
		else:
			host = authority
	host = host.strip_edges()
	if host.is_empty():
		return out
	var port: int = default_port
	if not port_s.is_empty():
		if not port_s.is_valid_int():
			return out
		port = port_s.to_int()
	if port < 1 or port > 65535:
		return out
	return {"ok": true, "scheme": scheme, "host": host, "port": port, "reachable_probe": true}


## Non-blocking TCP handshake probe bounded to timeout_sec. StreamPeerTCP is polled across
## engine frames; returns true only when the port is accepting connections within the budget.
static func _preflight_tcp(tree: SceneTree, host: String, port: int, timeout_sec: float) -> bool:
	if host.is_empty() or port < 1 or port > 65535:
		return false
	var peer: StreamPeerTCP = StreamPeerTCP.new()
	var start_ms: int = Time.get_ticks_msec()
	var err: int = peer.connect_to_host(host, port)
	if err != OK:
		return false
	var deadline_ms: int = start_ms + int(ceil(maxf(0.01, timeout_sec) * 1000.0))
	while true:
		peer.poll()
		var st: int = peer.get_status()
		if st == StreamPeerTCP.STATUS_CONNECTED:
			peer.disconnect_from_host()
			return true
		if st == StreamPeerTCP.STATUS_ERROR:
			return false
		if Time.get_ticks_msec() >= deadline_ms:
			break
		if tree != null and tree.root != null:
			await tree.process_frame
		else:
			OS.delay_msec(5)
	# Refused (Windows reports refusal slowly), blackholed or DNS-stalled: bounded fail.
	var end_st: int = peer.get_status()
	if end_st == StreamPeerTCP.STATUS_CONNECTING or end_st == StreamPeerTCP.STATUS_CONNECTED:
		peer.disconnect_from_host()
	return false


## Accept either raw RIFF WAV bytes or JSON containing audio_base64 / audio / wav_base64.
## Returns {ok, wav_bytes, error}.
static func extract_wav_bytes(resp_body: PackedByteArray) -> Dictionary:
	if resp_body.size() < 12:
		return {"ok": false, "wav_bytes": PackedByteArray(), "error": "Empty TTS response"}
	if _has_riff_magic(resp_body):
		return {"ok": true, "wav_bytes": resp_body, "error": ""}
	var txt: String = resp_body.get_string_from_utf8().strip_edges()
	if txt.is_empty():
		return {"ok": false, "wav_bytes": PackedByteArray(), "error": "Empty TTS response"}
	var parsed_v: Variant = _parse_json(txt)
	if not (parsed_v is Dictionary):
		return {"ok": false, "wav_bytes": PackedByteArray(), "error": "Unrecognized TTS response (expected WAV or JSON)"}
	var parsed: Dictionary = parsed_v as Dictionary
	var containers: Array = [parsed]
	for nested_key in ["result", "data", "output"]:
		var nested_v: Variant = parsed.get(nested_key, null)
		if nested_v is Dictionary:
			containers.append(nested_v)
	for container_v in containers:
		var container: Dictionary = container_v as Dictionary
		for key in ["audio_base64", "audio", "wav_base64", "audio_b64", "wav"]:
			var val_v: Variant = container.get(key, null)
			if not (val_v is String):
				continue
			var encoded: String = _clean_base64(val_v as String)
			if encoded.is_empty():
				continue
			var decoded: PackedByteArray = Marshalls.base64_to_raw(encoded)
			if decoded.size() >= 12 and _has_riff_magic(decoded):
				return {"ok": true, "wav_bytes": decoded, "error": ""}
	# Surface a server-side error message when present (incl. Cloudflare `errors` arrays).
	var cf_err: String = _errors_array_text(parsed)
	if not cf_err.is_empty():
		return {"ok": false, "wav_bytes": PackedByteArray(), "error": cf_err}
	var err_v: Variant = parsed.get("error", null)
	if err_v is String and not (err_v as String).strip_edges().is_empty():
		return {"ok": false, "wav_bytes": PackedByteArray(), "error": (err_v as String).strip_edges()}
	if err_v is Dictionary:
		var msg_v: Variant = (err_v as Dictionary).get("message", "")
		if msg_v is String and not (msg_v as String).strip_edges().is_empty():
			return {"ok": false, "wav_bytes": PackedByteArray(), "error": (msg_v as String).strip_edges()}
	return {"ok": false, "wav_bytes": PackedByteArray(), "error": "TTS response contained no WAV audio"}


static func _errors_array_text(parsed: Dictionary) -> String:
	var errs_v: Variant = parsed.get("errors", null)
	if errs_v is Array:
		var parts: PackedStringArray = PackedStringArray()
		for e_v in (errs_v as Array):
			if e_v is Dictionary:
				var m_v: Variant = (e_v as Dictionary).get("message", "")
				if m_v is String and not (m_v as String).strip_edges().is_empty():
					parts.append((m_v as String).strip_edges())
			elif e_v is String and not (e_v as String).strip_edges().is_empty():
				parts.append((e_v as String).strip_edges())
		if not parts.is_empty():
			return ", ".join(parts)
	return ""


## Decode RIFF WAV bytes into 16 kHz mono float samples using WavUtils when available
## (with a compact local PCM16 fallback so the provider degrades gracefully in isolation).
static func decode_wav_to_16k_mono(wav_bytes: PackedByteArray) -> PackedFloat32Array:
	if wav_bytes.size() < 12 or not _has_riff_magic(wav_bytes):
		return PackedFloat32Array()
	if ResourceLoader.exists(WAV_UTILS_PATH):
		var res: Resource = load(WAV_UTILS_PATH)
		if res is Script:
			var wav_script: Script = res as Script
			if wav_script.has_method("decode_wav_to_16k_mono"):
				var out_v: Variant = wav_script.call("decode_wav_to_16k_mono", wav_bytes)
				if out_v is PackedFloat32Array:
					return out_v as PackedFloat32Array
	return _fallback_decode_16k(wav_bytes)


# ---------------------------------------------------------------------------
# Cloudflare Workers AI TTS helpers (host-only; token never logged/persisted here)
# ---------------------------------------------------------------------------

## Workers AI run URL for the configured TTS model (default @cf/deepgram/aura-2-en).
## Account ids are alphanumeric; model ids allow @ / . - _ and alphanumerics only.
static func cloudflare_tts_url(settings: Dictionary, account_id: String = "") -> String:
	var acc: String = account_id.strip_edges()
	if acc.is_empty():
		acc = _setting_string(settings, "cloudflare_account_id", "")
	var clean_acc: String = ""
	for i in range(acc.length()):
		var ch: String = acc.substr(i, 1)
		if not ((ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9")):
			return ""
		clean_acc += ch
	if clean_acc.is_empty() or clean_acc.length() > 64:
		return ""
	var model: String = _setting_string(settings, "tts_model", "")
	if model.is_empty() or not model.begins_with("@cf/"):
		model = CLOUDFLARE_TTS_MODEL_DEFAULT
	var clean_model: String = ""
	for i in range(model.length()):
		var ch2: String = model.substr(i, 1)
		if (ch2 >= "a" and ch2 <= "z") or (ch2 >= "A" and ch2 <= "Z") or (ch2 >= "0" and ch2 <= "9") or ch2 == "@" or ch2 == "/" or ch2 == "." or ch2 == "-" or ch2 == "_":
			clean_model += ch2
	if clean_model.is_empty() or not clean_model.begins_with("@cf/") or clean_model.find("..") != -1:
		clean_model = CLOUDFLARE_TTS_MODEL_DEFAULT
	return "%s/client/v4/accounts/%s/ai/run/%s" % [CLOUDFLARE_TTS_HOST, clean_acc, clean_model]


## Deterministic Aura-2 speaker for a voice uuid (override with settings["tts_voice"] if valid).
static func cloudflare_tts_speaker(voice_uuid: String, override: String = "") -> String:
	var want: String = override.strip_edges().to_lower()
	if not want.is_empty() and CLOUDFLARE_TTS_SPEAKERS.has(want):
		return want
	var acc: int = 0
	var v: String = voice_uuid.strip_edges()
	for i in range(v.length()):
		acc = (acc * 31 + v.unicode_at(i)) % 1000003
	return CLOUDFLARE_TTS_SPEAKERS[acc % CLOUDFLARE_TTS_SPEAKERS.size()]


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "samples": PackedFloat32Array(), "wav_bytes": PackedByteArray(), "error": message}


## Silent JSON parse (avoids engine log noise on malformed provider responses).
static func _parse_json(text: String) -> Variant:
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK:
		return null
	return parser.data


static func _setting_string(settings: Dictionary, key: String, fallback: String = "") -> String:
	var v: Variant = settings.get(key, fallback)
	if v is String:
		return (v as String).strip_edges()
	if v is StringName:
		return str(v).strip_edges()
	return fallback


static func _base_url(settings: Dictionary) -> String:
	var url: String = _setting_string(settings, "tts_url", DEFAULT_TTS_URL)
	if url.is_empty():
		url = DEFAULT_TTS_URL
	while url.ends_with("/"):
		url = url.substr(0, url.length() - 1)
	if url.is_empty():
		url = DEFAULT_TTS_URL
	return url


static func _timeout(settings: Dictionary) -> float:
	var v: Variant = settings.get("tts_timeout_sec", DEFAULT_TIMEOUT_SEC)
	var t: float = DEFAULT_TIMEOUT_SEC
	if v is float:
		t = v as float
	elif v is int:
		t = float(v as int)
	elif v is String and (v as String).strip_edges().is_valid_float():
		t = (v as String).strip_edges().to_float()
	if not is_finite(t) or t <= 0.0:
		t = DEFAULT_TIMEOUT_SEC
	return clampf(t, MIN_TIMEOUT_SEC, MAX_TIMEOUT_SEC)


static func _reference_audio_base64(reference_wav_path: String) -> String:
	var path: String = reference_wav_path.strip_edges()
	if path.is_empty():
		return ""
	if not FileAccess.file_exists(path):
		return ""
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty() or bytes.size() > MAX_REFERENCE_BYTES or not _has_riff_magic(bytes):
		return ""
	return Marshalls.raw_to_base64(bytes)


static func _clean_base64(raw: String) -> String:
	var s: String = raw.strip_edges()
	var comma: int = s.find(",")
	if s.begins_with("data:") and comma != -1:
		s = s.substr(comma + 1)
	# Strip whitespace / line breaks that some servers insert in base64 payloads.
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		if ch != " " and ch != "\n" and ch != "\r" and ch != "\t":
			out += ch
	return out


static func _has_riff_magic(bytes: PackedByteArray) -> bool:
	return bytes.size() >= 12 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WAVE"


static func _scene_tree() -> SceneTree:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return main_loop as SceneTree
	return null


static func _http_post(tree: SceneTree, url: String, headers: PackedStringArray, body: PackedByteArray, timeout_sec: float) -> Dictionary:
	var req: HTTPRequest = HTTPRequest.new()
	req.timeout = timeout_sec
	tree.root.add_child(req)
	var err: int = req.request_raw(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		req.queue_free()
		return {"ok": false, "status": 0, "body": PackedByteArray(), "error": "Network error: request failed to start (%d)" % err}
	var resp: Array = await req.request_completed
	var result_code: int = HTTPRequest.RESULT_CANT_CONNECT
	var status: int = 0
	var resp_body: PackedByteArray = PackedByteArray()
	if resp.size() > 0:
		result_code = int(resp[0])
	if resp.size() > 1:
		status = int(resp[1])
	if resp.size() > 3 and resp[3] is PackedByteArray:
		resp_body = resp[3] as PackedByteArray
	if is_instance_valid(req):
		req.queue_free()
	if result_code != HTTPRequest.RESULT_SUCCESS:
		var reason: String = "request failed (%d)" % result_code
		if result_code == HTTPRequest.RESULT_TIMEOUT:
			reason = "request timed out"
		elif result_code == HTTPRequest.RESULT_CANT_CONNECT:
			reason = "cannot connect"
		elif result_code == HTTPRequest.RESULT_CANT_RESOLVE:
			reason = "cannot resolve host"
		elif result_code == HTTPRequest.RESULT_CONNECTION_ERROR:
			reason = "connection error"
		elif result_code == HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			reason = "TLS handshake error"
		elif result_code == HTTPRequest.RESULT_NO_RESPONSE:
			reason = "no response"
		return {"ok": false, "status": status, "body": resp_body, "error": "Network error: %s" % reason}
	return {"ok": true, "status": status, "body": resp_body, "error": ""}


static func _http_error(status: int, resp_body: PackedByteArray) -> String:
	var txt: String = resp_body.get_string_from_utf8().strip_edges()
	if txt.is_empty():
		return "TTS HTTP %d" % status
	var parsed_v: Variant = _parse_json(txt)
	if parsed_v is Dictionary:
		var parsed: Dictionary = parsed_v as Dictionary
		var errs_txt: String = _errors_array_text(parsed)
		if not errs_txt.is_empty():
			return "TTS HTTP %d: %s" % [status, errs_txt]
		for key in ["error", "message", "detail"]:
			var v: Variant = parsed.get(key, null)
			if v is String and not (v as String).strip_edges().is_empty():
				return "TTS HTTP %d: %s" % [status, (v as String).strip_edges()]
			if v is Dictionary:
				var msg_v: Variant = (v as Dictionary).get("message", "")
				if msg_v is String and not (msg_v as String).strip_edges().is_empty():
					return "TTS HTTP %d: %s" % [status, (msg_v as String).strip_edges()]
	if txt.length() > 160:
		txt = txt.substr(0, 160)
	return "TTS HTTP %d: %s" % [status, txt]


## Compact fallback PCM16 (8/16/24/32-bit, mono/stereo) WAV decoder with linear resample to 16 kHz.
static func _fallback_decode_16k(bytes: PackedByteArray) -> PackedFloat32Array:
	if bytes.size() < 44:
		return PackedFloat32Array()
	var pos: int = 12
	var channels: int = 0
	var rate: int = 0
	var bits: int = 0
	var audio_format: int = 0
	var data_offset: int = -1
	var data_size: int = 0
	while pos + 8 <= bytes.size():
		var chunk_id: String = bytes.slice(pos, pos + 4).get_string_from_ascii()
		var chunk_size: int = int(bytes.decode_u32(pos + 4))
		var body_pos: int = pos + 8
		if chunk_id == "fmt " and chunk_size >= 16 and body_pos + 16 <= bytes.size():
			audio_format = int(bytes.decode_u16(body_pos))
			channels = int(bytes.decode_u16(body_pos + 2))
			rate = int(bytes.decode_u32(body_pos + 4))
			bits = int(bytes.decode_u16(body_pos + 14))
		elif chunk_id == "data":
			data_offset = body_pos
			data_size = mini(chunk_size, bytes.size() - body_pos)
			break
		pos = body_pos + chunk_size + (chunk_size & 1)
	if data_offset < 0 or audio_format != 1 or channels < 1 or channels > 2 or rate <= 0 or (bits != 8 and bits != 16 and bits != 24 and bits != 32):
		return PackedFloat32Array()
	var bytes_per_sample: int = bits / 8
	var frame_bytes: int = bytes_per_sample * channels
	if frame_bytes <= 0:
		return PackedFloat32Array()
	var frames: int = data_size / frame_bytes
	if frames <= 0:
		return PackedFloat32Array()
	var mono: PackedFloat32Array = PackedFloat32Array()
	mono.resize(frames)
	for f in range(frames):
		var off: int = data_offset + f * frame_bytes
		var value: float = 0.0
		match bits:
			8:
				value = (float(bytes[off]) - 128.0) / 128.0
			16:
				value = float(bytes.decode_s16(off)) / 32768.0
			24:
				var raw24: int = int(bytes[off]) | (int(bytes[off + 1]) << 8) | (int(bytes[off + 2]) << 16)
				if raw24 >= 0x800000:
					raw24 -= 0x1000000
				value = float(raw24) / 8388608.0
			_:
				value = float(bytes.decode_s32(off)) / 2147483648.0
		mono[f] = clampf(value, -1.0, 1.0)
	if rate == 16000:
		return mono
	var out_count: int = int(round(float(frames) * 16000.0 / float(rate)))
	if out_count <= 0:
		return PackedFloat32Array()
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(out_count)
	var ratio: float = float(rate) / 16000.0
	for i in range(out_count):
		var src_pos: float = float(i) * ratio
		var i0: int = clampi(int(floor(src_pos)), 0, frames - 1)
		var i1: int = mini(i0 + 1, frames - 1)
		var frac: float = src_pos - float(i0)
		out[i] = clampf(mono[i0] * (1.0 - frac) + mono[i1] * frac, -1.0, 1.0)
	return out
