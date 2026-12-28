class_name LLMClient
extends RefCounted
## OpenAI-compatible chat-completions client for the host-only AI Director (ROADMAP §5.5).
##
## Host-only by contract: callers (AIDirector) must verify NetworkManager.is_host() before
## calling complete(). Settings are passed explicitly; this class never reads or persists host
## settings and never logs API keys.
##
## complete(settings, messages, max_tokens) -> {ok: bool, content: String, error: String}

const TIMEOUT_SEC := 20.0
const DEFAULT_MODEL := "deepseek-v4.1-flash"
const TEMPERATURE := 0.8
const MAX_RESPONSE_BYTES := 512000
## OpenCode's inference API requires an x-opencode-session header for `opencode-go/*` models
## (OpenCode Go subscription models; OAuth login tokens from the OpenCode app work as Bearer).
## One stable random session id is generated per process unless settings provides `llm_session_id`.
static var _opencode_session_id: String = ""


## Normalize an OpenAI-compatible endpoint to its chat completions URL.
static func normalize_endpoint(url: String) -> String:
	var u: String = url.strip_edges()
	if u.is_empty():
		return ""
	if u.find("/chat/completions") != -1:
		return u
	while u.ends_with("/"):
		u = u.substr(0, u.length() - 1)
	if u.is_empty():
		return ""
	return u + "/chat/completions"


## POST a chat completion request. Always returns {ok, content, error}; never throws.
static func complete(settings: Dictionary, messages: Array, max_tokens: int = 300) -> Dictionary:
	var endpoint: String = normalize_endpoint(_setting_string(settings, "llm_endpoint_url"))
	var api_key: String = _setting_string(settings, "llm_api_key")
	if endpoint.is_empty() or api_key.is_empty():
		return _failure("LLM not configured")
	if messages.is_empty():
		return _failure("No messages")
	var tree: SceneTree = _scene_tree()
	if tree == null or tree.root == null:
		return _failure("Scene tree unavailable")

	var model: String = _setting_string(settings, "llm_model")
	if model.is_empty():
		model = DEFAULT_MODEL
	var tokens: int = clampi(max_tokens, 16, 4096)
	var payload: Dictionary = {
		"model": model,
		"messages": messages.duplicate(true),
		"temperature": TEMPERATURE,
		"max_tokens": tokens,
	}
	var body: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()
	var headers: PackedStringArray = build_headers(settings, endpoint, api_key)
	var http: Dictionary = await _http_post(tree, endpoint, headers, body, TIMEOUT_SEC)
	if not bool(http.get("ok", false)):
		return _failure(str(http.get("error", "Network error")))
	var status: int = int(http.get("status", 0))
	var resp_body: PackedByteArray = http.get("body", PackedByteArray()) as PackedByteArray
	if status < 200 or status >= 300:
		return _failure(_http_error(status, resp_body))
	return parse_response(resp_body)


## Parse an OpenAI-compatible chat completions response body (exposed for unit tests).
static func parse_response(resp_body: PackedByteArray) -> Dictionary:
	var raw_text: String = resp_body.get_string_from_utf8()
	if raw_text.length() > MAX_RESPONSE_BYTES:
		raw_text = raw_text.substr(0, MAX_RESPONSE_BYTES)
	var parsed_v: Variant = _parse_json(raw_text)
	if not (parsed_v is Dictionary):
		return _failure("Malformed LLM response")
	var parsed: Dictionary = parsed_v as Dictionary
	var choices_v: Variant = parsed.get("choices", null)
	if not (choices_v is Array) or (choices_v as Array).is_empty():
		var embedded: String = _extract_embedded_error(parsed)
		return _failure(embedded if not embedded.is_empty() else "Malformed LLM response: missing choices")
	var first_v: Variant = (choices_v as Array)[0]
	if not (first_v is Dictionary):
		return _failure("Malformed LLM response: bad choice")
	var message_v: Variant = (first_v as Dictionary).get("message", null)
	if not (message_v is Dictionary):
		return _failure("Malformed LLM response: missing message")
	var content_v: Variant = (message_v as Dictionary).get("content", null)
	if content_v is String:
		return {"ok": true, "content": content_v as String, "error": ""}
	# Some OpenAI-compatible servers return content as an array of typed parts.
	if content_v is Array:
		var parts: PackedStringArray = PackedStringArray()
		for part_v in (content_v as Array):
			if part_v is String:
				parts.append(part_v as String)
			elif part_v is Dictionary:
				var t_v: Variant = (part_v as Dictionary).get("text", null)
				if t_v is String:
					parts.append(t_v as String)
		if not parts.is_empty():
			return {"ok": true, "content": "".join(parts), "error": ""}
	return _failure("Malformed LLM response: missing content")


# ---------------------------------------------------------------------------
# Headers (incl. OpenCode inference session routing)
# ---------------------------------------------------------------------------

## True when the endpoint host is opencode.ai (or a subdomain). Path/query are ignored.
static func is_opencode_endpoint(url: String) -> bool:
	var u: String = url.strip_edges()
	var sep: int = u.find("://")
	if sep < 0:
		return false
	var rest: String = u.substr(sep + 3)
	var slash: int = rest.find("/")
	var authority: String = rest if slash < 0 else rest.substr(0, slash)
	var at: int = authority.rfind("@")
	if at >= 0:
		authority = authority.substr(at + 1)
	var host: String = authority
	if authority.begins_with("["):
		var close_i: int = authority.find("]")
		if close_i < 0:
			return false
		host = authority.substr(1, close_i - 1)
	else:
		var colon: int = authority.find(":")
		if colon >= 0:
			host = authority.substr(0, colon)
	host = host.strip_edges().to_lower()
	while host.ends_with("."):
		host = host.substr(0, host.length() - 1)
	return host == "opencode.ai" or host.ends_with(".opencode.ai")


## Stable per-process session id used only for OpenCode's x-opencode-session routing header.
static func opencode_session_id(settings: Dictionary = {}) -> String:
	var supplied: String = _setting_string(settings, "llm_session_id")
	if not supplied.is_empty():
		var clean: String = ""
		for i in range(supplied.length()):
			var ch: String = supplied.substr(i, 1)
			if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
				clean += ch
		if not clean.is_empty() and clean.length() <= 96:
			return clean
	if _opencode_session_id.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		_opencode_session_id = "ses_%08x%08x%08x%08x" % [rng.randi(), rng.randi(), rng.randi(), rng.randi()]
	return _opencode_session_id


## Request headers for a chat-completions call. OpenCode hosts get the x-opencode-session
## header automatically (required for opencode-go/* models).
static func build_headers(settings: Dictionary, endpoint: String, api_key: String) -> PackedStringArray:
	var headers: PackedStringArray = PackedStringArray([
		"Content-Type: application/json",
		"Accept: application/json",
		"Authorization: Bearer %s" % api_key,
	])
	if is_opencode_endpoint(endpoint):
		headers.append("x-opencode-session: %s" % opencode_session_id(settings))
	return headers


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "content": "", "error": message}


## Silent JSON parse (avoids engine log noise on malformed API responses).
static func _parse_json(text: String) -> Variant:
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK:
		return null
	return parser.data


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
		return "HTTP %d" % status
	if txt.length() > 400:
		txt = txt.substr(0, 400)
	var parsed_v: Variant = _parse_json(txt)
	if parsed_v is Dictionary:
		var embedded: String = _extract_embedded_error(parsed_v as Dictionary)
		if not embedded.is_empty():
			return "HTTP %d: %s" % [status, embedded]
	return "HTTP %d" % status


static func _extract_embedded_error(parsed: Dictionary) -> String:
	var err_v: Variant = parsed.get("error", null)
	if err_v is String and not (err_v as String).strip_edges().is_empty():
		return (err_v as String).strip_edges()
	if err_v is Dictionary:
		var msg_v: Variant = (err_v as Dictionary).get("message", "")
		if msg_v is String and not (msg_v as String).strip_edges().is_empty():
			return (msg_v as String).strip_edges()
	var msg2_v: Variant = parsed.get("message", null)
	if msg2_v is String and not (msg2_v as String).strip_edges().is_empty():
		return (msg2_v as String).strip_edges()
	return ""
