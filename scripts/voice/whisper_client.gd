class_name WhisperClient
extends RefCounted
## Cloudflare Workers AI Whisper transcription client (ROADMAP §5.5).
##
## Host-only by contract: callers (AIDirector) must verify NetworkManager.is_host() before
## calling transcribe(). Settings are passed in explicitly; this class never reads or persists
## host settings and never logs API tokens.
##
## transcribe(wav_bytes, settings) -> {ok: bool, text: String, segments: Array, error: String}
##   segments: [{start: float, end: float, text: String}]

const API_HOST := "https://api.cloudflare.com"
const API_PATH_TEMPLATE := "/client/v4/accounts/%s/ai/run/@cf/openai/whisper-large-v3-turbo"
const API_URL_TEMPLATE := API_HOST + API_PATH_TEMPLATE
const TIMEOUT_SEC := 15.0
const MAX_RESPONSE_CHARS := 200000


## Build the request URL. Production always uses the exact Cloudflare Workers AI endpoint
## (https://api.cloudflare.com/client/v4/accounts/<id>/ai/run/@cf/openai/whisper-large-v3-turbo).
## Tests may pass settings["cloudflare_test_url"] = "http://127.0.0.1:<port>" (plain-HTTP
## loopback origin ONLY) to redirect the same path at a local mock server.
static func build_request_url(account_id: String, settings: Dictionary) -> String:
	var path: String = API_PATH_TEMPLATE % account_id.uri_encode()
	var origin: String = _loopback_origin(_setting_string(settings, "cloudflare_test_url"))
	if not origin.is_empty():
		return origin + path
	return API_HOST + path


## Returns "http://host[:port]" when raw is a plain-HTTP loopback origin, else "".
static func _loopback_origin(raw: String) -> String:
	var u: String = raw.strip_edges()
	if not u.begins_with("http://"):
		return ""
	var rest: String = u.substr(7)
	var slash: int = rest.find("/")
	var authority: String = rest if slash == -1 else rest.substr(0, slash)
	if authority.is_empty():
		return ""
	if authority.find("@") != -1 or authority.find("?") != -1 or authority.find("#") != -1:
		return ""
	var host: String = authority
	if not authority.begins_with("["):
		var colon: int = authority.rfind(":")
		if colon != -1:
			host = authority.substr(0, colon)
	var host_l: String = host.to_lower()
	if host_l != "127.0.0.1" and host_l != "localhost" and host_l != "[::1]":
		return ""
	return "http://" + authority


## POST a 16 kHz mono WAV to Cloudflare Whisper. Always returns the full result dictionary.
static func transcribe(wav_bytes: PackedByteArray, settings: Dictionary) -> Dictionary:
	var account_id: String = _setting_string(settings, "cloudflare_account_id")
	var token: String = _setting_string(settings, "cloudflare_api_token")
	if account_id.is_empty() or token.is_empty():
		return _failure("Cloudflare Whisper not configured")
	if wav_bytes.is_empty():
		return _failure("Empty audio")
	var tree: SceneTree = _scene_tree()
	if tree == null or tree.root == null:
		return _failure("Scene tree unavailable")

	var url: String = build_request_url(account_id, settings)
	var boundary: String = "----EchoDescentWhisperBoundary%d" % (int(Time.get_ticks_usec()) & 0x7fffffff)
	var body: PackedByteArray = build_multipart_body(wav_bytes, boundary)
	var headers: PackedStringArray = PackedStringArray([
		"Authorization: Bearer %s" % token,
		"Content-Type: multipart/form-data; boundary=%s" % boundary,
		"Accept: application/json",
	])
	var http: Dictionary = await _http_post(tree, url, headers, body, TIMEOUT_SEC)
	if not bool(http.get("ok", false)):
		return _failure(str(http.get("error", "Network error")))
	var status: int = int(http.get("status", 0))
	var resp_body: PackedByteArray = http.get("body", PackedByteArray()) as PackedByteArray
	if status < 200 or status >= 300:
		var detail: String = _extract_error_text(resp_body)
		if detail.is_empty():
			return _failure("HTTP %d" % status)
		return _failure("HTTP %d: %s" % [status, detail])
	return parse_response(resp_body, wav_bytes)


## Parse a Cloudflare Workers AI Whisper response body (exposed for unit tests).
static func parse_response(resp_body: PackedByteArray, wav_bytes: PackedByteArray = PackedByteArray()) -> Dictionary:
	var raw_text: String = resp_body.get_string_from_utf8()
	if raw_text.length() > MAX_RESPONSE_CHARS:
		raw_text = raw_text.substr(0, MAX_RESPONSE_CHARS)
	var parsed_v: Variant = _parse_json(raw_text)
	if not (parsed_v is Dictionary):
		return _failure("Malformed Whisper response")
	var parsed: Dictionary = parsed_v as Dictionary

	var success_v: Variant = parsed.get("success", true)
	if success_v is bool and not (success_v as bool):
		var detail: String = _extract_error_from_dict(parsed)
		return _failure(detail if not detail.is_empty() else "Whisper request failed")

	var result_v: Variant = parsed.get("result", null)
	var result: Dictionary = {}
	if result_v is Dictionary:
		result = result_v as Dictionary
	elif parsed.has("text") or parsed.has("segments"):
		result = parsed
	else:
		return _failure("Malformed Whisper response")

	var text: String = ""
	var text_v: Variant = result.get("text", "")
	if text_v is String:
		text = (text_v as String).strip_edges()

	var segments: Array = _normalize_segments(result.get("segments", null), text, wav_bytes)
	if text.is_empty() and not segments.is_empty():
		var parts: PackedStringArray = PackedStringArray()
		for seg_v in segments:
			var seg: Dictionary = seg_v
			var st: String = str(seg.get("text", "")).strip_edges()
			if not st.is_empty():
				parts.append(st)
		text = " ".join(parts).strip_edges()
	return {"ok": true, "text": text, "segments": segments, "error": ""}


## Build the multipart/form-data body: file=clip.wav (audio/wav), task=transcribe, vad_filter=true.
static func build_multipart_body(wav_bytes: PackedByteArray, boundary: String) -> PackedByteArray:
	var body: PackedByteArray = PackedByteArray()
	var dash_boundary: String = "--" + boundary
	body.append_array((dash_boundary + "\r\n").to_utf8_buffer())
	body.append_array("Content-Disposition: form-data; name=\"file\"; filename=\"clip.wav\"\r\n".to_utf8_buffer())
	body.append_array("Content-Type: audio/wav\r\n\r\n".to_utf8_buffer())
	body.append_array(wav_bytes)
	body.append_array("\r\n".to_utf8_buffer())
	body.append_array((dash_boundary + "\r\n").to_utf8_buffer())
	body.append_array("Content-Disposition: form-data; name=\"task\"\r\n\r\ntranscribe\r\n".to_utf8_buffer())
	body.append_array((dash_boundary + "\r\n").to_utf8_buffer())
	body.append_array("Content-Disposition: form-data; name=\"vad_filter\"\r\n\r\ntrue\r\n".to_utf8_buffer())
	body.append_array((dash_boundary + "--\r\n").to_utf8_buffer())
	return body


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "text": "", "segments": [], "error": message}


static func _setting_string(settings: Dictionary, key: String) -> String:
	var v: Variant = settings.get(key, "")
	if v is String:
		return (v as String).strip_edges()
	if v is StringName:
		return str(v).strip_edges()
	return ""


static func _scene_tree() -> SceneTree:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return main_loop as SceneTree
	return null


## Shared HTTP POST helper. Returns {ok (transport), status, body, error}.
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
		return {"ok": false, "status": status, "body": resp_body, "error": "Network error: %s" % _result_name(result_code)}
	return {"ok": true, "status": status, "body": resp_body, "error": ""}


static func _result_name(code: int) -> String:
	match code:
		HTTPRequest.RESULT_SUCCESS:
			return "success"
		HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH:
			return "chunked body size mismatch"
		HTTPRequest.RESULT_CANT_CONNECT:
			return "cannot connect"
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "cannot resolve host"
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "connection error"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS handshake error"
		HTTPRequest.RESULT_NO_RESPONSE:
			return "no response"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "body size limit exceeded"
		HTTPRequest.RESULT_REQUEST_FAILED:
			return "request failed"
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN:
			return "download file cannot open"
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "redirect limit reached"
		HTTPRequest.RESULT_TIMEOUT:
			return "request timed out"
	return "error %d" % code


static func _extract_error_text(resp_body: PackedByteArray) -> String:
	var txt: String = resp_body.get_string_from_utf8().strip_edges()
	if txt.is_empty():
		return ""
	var parsed_v: Variant = _parse_json(txt)
	if parsed_v is Dictionary:
		var msg: String = _extract_error_from_dict(parsed_v as Dictionary)
		if not msg.is_empty():
			return msg
	if txt.length() > 160:
		txt = txt.substr(0, 160)
	return txt


## Silent JSON parse (avoids engine log noise on malformed API responses).
static func _parse_json(text: String) -> Variant:
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK:
		return null
	return parser.data


static func _extract_error_from_dict(parsed: Dictionary) -> String:
	var errs_v: Variant = parsed.get("errors", null)
	if errs_v is Array:
		var parts: PackedStringArray = PackedStringArray()
		for e in (errs_v as Array):
			if e is Dictionary:
				var m_v: Variant = (e as Dictionary).get("message", "")
				if m_v is String and not (m_v as String).strip_edges().is_empty():
					parts.append((m_v as String).strip_edges())
			elif e is String and not (e as String).strip_edges().is_empty():
				parts.append((e as String).strip_edges())
		if not parts.is_empty():
			return ", ".join(parts)
	for key in ["error", "message"]:
		var v: Variant = parsed.get(key, null)
		if v is String and not (v as String).strip_edges().is_empty():
			return (v as String).strip_edges()
		if v is Dictionary:
			var sub_v: Variant = (v as Dictionary).get("message", "")
			if sub_v is String and not (sub_v as String).strip_edges().is_empty():
				return (sub_v as String).strip_edges()
	return ""


static func _normalize_segments(raw_segments: Variant, text: String, wav_bytes: PackedByteArray) -> Array:
	var out: Array = []
	if raw_segments is Array:
		for seg_v in (raw_segments as Array):
			if not (seg_v is Dictionary):
				continue
			var seg: Dictionary = seg_v as Dictionary
			var start_t: float = _number(seg.get("start", 0.0), 0.0)
			var end_t: float = _number(seg.get("end", start_t), start_t)
			var seg_text: String = ""
			var text_v: Variant = seg.get("text", "")
			if text_v is String:
				seg_text = (text_v as String).strip_edges()
			if seg_text.is_empty():
				continue
			if not is_finite(start_t):
				start_t = 0.0
			if not is_finite(end_t):
				end_t = start_t
			start_t = maxf(0.0, start_t)
			if end_t <= start_t:
				end_t = start_t + 0.05
			out.append({"start": start_t, "end": end_t, "text": seg_text})
	if out.is_empty():
		out.append({"start": 0.0, "end": _duration_guess(wav_bytes), "text": text})
	return out


static func _number(v: Variant, fallback: float) -> float:
	if v is float:
		return v as float
	if v is int:
		return float(v as int)
	if v is String and (v as String).strip_edges().is_valid_float():
		return (v as String).strip_edges().to_float()
	return fallback


## Estimate WAV duration from the header (falls back to the canonical 32 KB/s 16k mono rate).
static func _duration_guess(wav_bytes: PackedByteArray) -> float:
	if wav_bytes.is_empty():
		return 0.5
	var bytes_per_sec: float = 32000.0
	var data_bytes: int = maxi(0, wav_bytes.size() - 44)
	if wav_bytes.size() >= 36 and wav_bytes.slice(12, 16).get_string_from_ascii() == "fmt ":
		var channels: int = maxi(1, int(wav_bytes.decode_u16(22)))
		var rate: int = maxi(1, int(wav_bytes.decode_u32(24)))
		var bits: int = maxi(8, int(wav_bytes.decode_u16(34)))
		bytes_per_sec = float(rate * channels * (bits / 8))
	if bytes_per_sec <= 0.0:
		bytes_per_sec = 32000.0
	var dur: float = float(data_bytes) / bytes_per_sec
	return clampf(snappedf(dur, 0.001), 0.5, 300.0)
