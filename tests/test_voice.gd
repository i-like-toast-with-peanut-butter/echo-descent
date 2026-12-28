extends SceneTree
## Voice / AI Director domain tests (VoicePoolAndDirectorAgent).
## Standalone:  godot --headless --path . -s res://tests/test_voice.gd
## Callable:    load("res://tests/test_voice.gd").new().run_all()   (sync suite)
##
## Standalone adds an async section that runs the real AIDirector / VoicePool / WhisperClient /
## LLMClient / VoiceCloneProvider / AudioSplicer code paths against an in-process loopback
## mock HTTP server (Whisper transcription + queue, LLM decision + validation, hybrid
## splice/reuse/TTS/subtitle-only voice pipeline, live gating recheck, Airlock deferred harvest,
## timer gating and host-only no-network guards). No external network is ever contacted; the
## mock test uses loopback sockets only and skips cleanly when no loopback port is available.
##
## Covers: AudioSplicer (full match, substring match, word splice, clamps, malformed input),
## WavUtils roundtrip (when available), VoiceCloneProvider payload/WAV decoding helpers and
## fast-fail preflight, WhisperClient / LLMClient offline error paths + response parsers,
## AIDirector settings merge/sanitize/persist/corrupt-file handling, AIDirector prompt /
## validation / heuristic logic, VoicePool local storage, manifest persistence/reload, pending
## harvest, generated clips, transcripts and transfer cleanup.
## Real host_settings.cfg / existing voice_pool data are backed up and restored.

const SETTINGS_PATH := "user://host_settings.cfg"
const POOL_ROOT := "user://voice_pool"

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _extra_nodes: Array[Node] = []
var _suite_markers: int = 0
var _suite_expected: int = 5


class Probe extends RefCounted:
	var count: int = 0
	var last_args: Array = []

	func on_sig(a = null, b = null, c = null) -> void:
		count += 1
		last_args = [a, b, c]


class HistoryProbe extends RefCounted:
	var calls: Array = []

	func on_sig(a = null, b = null, c = null) -> void:
		calls.append([a, b, c])


## Minimal non-blocking loopback HTTP server for the committed mock tests. Requests are parsed
## into {method, path, headers: {lower-case name: value}, body}; routes match by path substring.
class MockWebServer extends Node:
	var server: TCPServer = TCPServer.new()
	var port: int = 0
	var routes: Array = []
	var requests: Array = []
	var conns: Array = []
	var held: int = 0
	var max_held: int = 0
	var total_requests: int = 0

	func start(first_port: int, span: int = 140) -> bool:
		for p in range(first_port, first_port + span):
			if server.listen(p, "127.0.0.1") == OK:
				port = p
				return true
		return false

	func stop() -> void:
		server.stop()
		for c_v in conns:
			var c: Dictionary = c_v as Dictionary
			var conn: StreamPeerTCP = c["conn"] as StreamPeerTCP
			if conn != null:
				conn.disconnect_from_host()
		conns.clear()

	func set_route(match: String, status: int, content_type: String, body: PackedByteArray, delay_ms: int = 0) -> void:
		for r_v in routes:
			var r: Dictionary = r_v as Dictionary
			if str(r.get("match", "")) == match:
				r["status"] = status
				r["content_type"] = content_type
				r["body"] = body
				r["delay_ms"] = delay_ms
				return
		routes.append({"match": match, "status": status, "content_type": content_type, "body": body, "delay_ms": delay_ms})

	func requests_for(match: String) -> Array:
		var out: Array = []
		for r_v in requests:
			var r: Dictionary = r_v as Dictionary
			if str(r.get("path", "")).find(match) != -1:
				out.append(r)
		return out

	func count(match: String) -> int:
		return requests_for(match).size()

	func last(match: String) -> Dictionary:
		var rs: Array = requests_for(match)
		if rs.is_empty():
			return {}
		return rs[rs.size() - 1] as Dictionary

	func _pick(path: String) -> Dictionary:
		for r_v in routes:
			var r: Dictionary = r_v as Dictionary
			if path.find(str(r.get("match", ""))) != -1:
				return r
		return {}

	func _parse_request(data: PackedByteArray) -> Dictionary:
		var head_end: int = _find_seq(data, "\r\n\r\n".to_utf8_buffer(), 0)
		if head_end == -1:
			return {}
		var head: String = data.slice(0, head_end).get_string_from_utf8()
		var lines: PackedStringArray = head.split("\r\n")
		if lines.is_empty():
			return {}
		var first: PackedStringArray = lines[0].split(" ")
		var method: String = str(first[0]) if first.size() > 0 else ""
		var path: String = str(first[1]) if first.size() > 1 else ""
		var headers: Dictionary = {}
		for i in range(1, lines.size()):
			var line: String = lines[i]
			var colon: int = line.find(":")
			if colon > 0:
				headers[line.substr(0, colon).strip_edges().to_lower()] = line.substr(colon + 1).strip_edges()
		var body: PackedByteArray = PackedByteArray()
		var body_start: int = head_end + 4
		if body_start < data.size():
			body = data.slice(body_start, data.size())
		return {"method": method, "path": path, "headers": headers, "body": body}

	func _complete(data: PackedByteArray) -> bool:
		var he: int = _find_seq(data, "\r\n\r\n".to_utf8_buffer(), 0)
		if he == -1:
			return false
		var head: String = data.slice(0, he).get_string_from_utf8()
		var cl: int = 0
		for line in head.split("\r\n"):
			if line.to_lower().begins_with("content-length:"):
				cl = int(line.substr(15).strip_edges())
		return data.size() >= he + 4 + cl

	func _find_seq(data: PackedByteArray, needle: PackedByteArray, from: int) -> int:
		if needle.is_empty() or data.size() < needle.size():
			return -1
		var first: int = needle[0]
		var last_i: int = data.size() - needle.size()
		for i in range(maxi(0, from), last_i + 1):
			if data[i] == first:
				var ok: bool = true
				for j in range(1, needle.size()):
					if data[i + j] != needle[j]:
						ok = false
						break
				if ok:
					return i
		return -1

	func _process(_delta: float) -> void:
		var now: int = Time.get_ticks_msec()
		while server.is_connection_available():
			var nc: StreamPeerTCP = server.take_connection()
			if nc != null:
				conns.append({"conn": nc, "data": PackedByteArray(), "complete": false, "out": PackedByteArray(), "sent": false, "respond_at": 0, "sent_at": 0, "dead": false})
		for c_v in conns:
			var c: Dictionary = c_v as Dictionary
			if bool(c["dead"]):
				continue
			var conn: StreamPeerTCP = c["conn"] as StreamPeerTCP
			conn.poll()
			if conn.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				# Preflight probes connect and disconnect immediately without sending a request.
				if not bool(c["complete"]):
					c["dead"] = true
				continue
			var avail: int = conn.get_available_bytes()
			if avail > 0:
				var chunk: Array = conn.get_partial_data(avail)
				if int(chunk[0]) == OK:
					var d: PackedByteArray = c["data"] as PackedByteArray
					d.append_array(chunk[1] as PackedByteArray)
					c["data"] = d
			if not bool(c["complete"]):
				var cur: PackedByteArray = c["data"] as PackedByteArray
				if _complete(cur):
					var req: Dictionary = _parse_request(cur)
					requests.append(req)
					total_requests += 1
					var route: Dictionary = _pick(str(req.get("path", "")))
					var status: int = int(route.get("status", 404))
					var body: PackedByteArray = route.get("body", PackedByteArray()) as PackedByteArray
					var ctype: String = str(route.get("content_type", "application/json"))
					var head_out: String = "HTTP/1.1 %d X\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, ctype, body.size()]
					var out: PackedByteArray = head_out.to_utf8_buffer()
					out.append_array(body)
					c["out"] = out
					c["complete"] = true
					c["respond_at"] = now + int(route.get("delay_ms", 0))
					held += 1
					if held > max_held:
						max_held = held
			if bool(c["complete"]) and not bool(c["sent"]) and now >= int(c["respond_at"]):
				# Response is only written once the simulated provider delay elapsed; `held`
				# therefore tracks concurrently open provider requests.
				conn.put_data(c["out"] as PackedByteArray)
				c["sent"] = true
				c["sent_at"] = now
				held = maxi(0, held - 1)
			elif bool(c["sent"]) and now >= int(c["sent_at"]) + 30:
				conn.disconnect_from_host()
				c["dead"] = true
				c["data"] = PackedByteArray()
				c["out"] = PackedByteArray()
		var kept: Array = []
		for c_v in conns:
			if not bool((c_v as Dictionary)["dead"]):
				kept.append(c_v)
		conns = kept


## Counts HTTPRequest nodes under /root on every frame (host-only no-network assertions).
class NetWatch extends Node:
	var max_http: int = 0
	var total_http: int = 0

	func reset() -> void:
		max_http = 0
		total_http = 0

	func _process(_delta: float) -> void:
		var n: int = 0
		for c in get_tree().root.get_children():
			if c is HTTPRequest:
				n += 1
		if n > max_http:
			max_http = n
		total_http += n


class TestMimic extends Node3D:
	var mimic_hearing_range: float = 10.0
	var radio_hijack: bool = false
	var active: bool = true
	var copied_uuid: String = ""
	var actions: Array = []

	func is_active() -> bool:
		return active

	func is_radio_hijacking() -> bool:
		return radio_hijack

	func receive_director_action(action: Dictionary) -> void:
		actions.append({"t": Time.get_ticks_msec(), "action": action.duplicate(true)})


class TestPlayer extends Node3D:
	var peer_id: int = 0


## Minimal Mimic stand-in for the M6.5 audio cue hijack-edge tests (group "mimics").
class CueFakeMimic extends Node3D:
	var active: bool = true
	var hijacking: bool = false

	func is_active() -> bool:
		return active

	func is_radio_hijacking() -> bool:
		return hijacking


## Minimal NetworkManager / GameSession doubles for isolated VoiceService tests
## (dead voice channel + microphone input gain).
class FakeDeadVoiceNet extends Node:
	var hosting: bool = true
	var online: bool = true
	var local_peer: int = 1
	var roster: Dictionary = {2: {"peer_id": 2}}

	func is_host() -> bool:
		return hosting

	func is_online() -> bool:
		return online

	func get_local_peer_id() -> int:
		return local_peer

	func get_players() -> Dictionary:
		return roster.duplicate(true)


class FakeDeadVoiceSession extends Node:
	var current_scene_root: Node = null
	var player_nodes: Dictionary = {}


func _initialize() -> void:
	_reset_counts()
	_suite_expected = 11
	_test_audio_splicer()
	await _test_voice_clients_async()
	_test_director_logic_pure()
	_test_settings()
	_test_voice_pool()
	_test_storage_retention()
	await _test_voice_cues_async()
	_test_radio_bus_coloration()
	_test_dead_voice_and_mic_gain()
	await _test_director_mock_async()
	_cleanup_extra_nodes()
	if _suite_markers < _suite_expected:
		# A runtime script error inside a section aborts that function silently; never let that
		# look like a green run.
		_check(false, "all test sections completed without aborting", "markers=%d/%d" % [_suite_markers, _suite_expected])
	print("")
	print("test_voice: %d passed, %d failed" % [_passed, _failed])
	for msg in _failures:
		print("  FAILED: %s" % msg)
	quit(0 if _failed == 0 else 1)


## Synchronous suite (safe to call from tests/test_runner.gd). The awaited offline checks of
## WhisperClient.transcribe / LLMClient.complete / VoiceCloneProvider.synthesize and the async
## mock-HTTP director section run only in the standalone _initialize() pass.
func run_all() -> bool:
	_reset_counts()
	_suite_expected = 10
	_test_audio_splicer()
	_test_voice_clients_sync()
	_test_director_logic_pure()
	_test_settings()
	_test_voice_pool()
	_test_storage_retention()
	_test_voice_cues()
	_test_audio_layering()
	_test_radio_bus_coloration()
	_test_dead_voice_and_mic_gain()
	_cleanup_extra_nodes()
	if _suite_markers < _suite_expected:
		_check(false, "all test sections completed without aborting", "markers=%d/%d" % [_suite_markers, _suite_expected])
	return _failed == 0


func _reset_counts() -> void:
	_passed = 0
	_failed = 0
	_failures.clear()
	_suite_markers = 0
	_suite_expected = 8


func get_failures() -> Array[String]:
	return _failures.duplicate()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _section(title: String) -> void:
	print("\n== %s ==" % title)


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % label)
	else:
		_failed += 1
		var msg: String = label if detail == "" else "%s — %s" % [label, detail]
		_failures.append(msg)
		print("  [FAIL] %s" % msg)


func _make_samples(seconds: float, freq: float = 220.0, amp: float = 0.4) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	var count: int = int(round(seconds * 16000.0))
	out.resize(count)
	for i in range(count):
		out[i] = sin(TAU * freq * float(i) / 16000.0) * amp
	return out


func _max_abs(samples: PackedFloat32Array) -> float:
	var peak: float = 0.0
	for i in range(samples.size()):
		var v: float = absf(samples[i])
		if v > peak:
			peak = v
	return peak


func _get_or_make_autoload(node_name: String, script_path: String) -> Node:
	# Prefer the real autoloads on the main loop's root: in standalone `-s` mode this tree is
	# the main loop, and when run_all() is driven from an external harness the harness's tree
	# is the main loop (so VoicePool / AIDirector share one tree, as in production).
	var main_root: Window = root
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree and (loop as SceneTree).root != null:
		main_root = (loop as SceneTree).root
	var existing: Node = main_root.get_node_or_null(node_name)
	if existing != null:
		return existing
	if main_root != root:
		return null
	var res: Resource = load(script_path)
	if res is Script:
		var inst: Node = (res as Script).new() as Node
		inst.name = "_Test_" + node_name
		root.add_child(inst)
		_extra_nodes.append(inst)
		return inst
	return null


func _cleanup_extra_nodes() -> void:
	for n in _extra_nodes:
		if is_instance_valid(n):
			var parent: Node = n.get_parent()
			if parent != null:
				parent.remove_child(n)
			n.free()
	_extra_nodes.clear()


## Autoload identifiers are not available at compile time in standalone `-s` mode, so tests
## reach NetworkManager through the tree instead.
func _net_is_host() -> bool:
	var nm: Node = root.get_node_or_null("NetworkManager")
	if nm != null and nm.has_method("is_host"):
		var v: Variant = nm.call("is_host")
		return v is bool and (v as bool)
	return false


# ===========================================================================
# AudioSplicer
# ===========================================================================

func _test_audio_splicer() -> void:
	var samples: PackedFloat32Array = _make_samples(1.0)
	var clips: Array = [{
		"clip_id": "clip_1",
		"uuid": "u1",
		"sample_rate": 16000,
		"samples": samples,
		"text": "help me i found the power cells come here",
		"segments": [{"start": 0.0, "end": 1.0, "text": "help me i found the power cells come here"}],
	}]

	# --- normalization -----------------------------------------------------------------
	var words: PackedStringArray = AudioSplicer.normalize_words("  Hello, WORLD!! 123 -- ok? ")
	_check(words.size() == 4 and words[0] == "hello" and words[1] == "world" and words[2] == "123" and words[3] == "ok", "normalize_words strips punctuation / lowercases", str(words))
	_check(AudioSplicer.normalize_text("Don't -- STOP!") == "don t stop", "normalize_text joins normalized words")

	# --- full-line match ---------------------------------------------------------------
	var exact: Dictionary = AudioSplicer.compose("Help me, I found the power cells! Come here.", clips)
	_check(bool(exact.get("ok", false)), "exact full-line match ok")
	_check(str(exact.get("full_clip_id", "")) == "clip_1", "exact full-line reuses clip id")
	_check(float(exact.get("coverage", 0.0)) == 1.0, "exact full-line coverage 1.0")
	_check((exact.get("samples", PackedFloat32Array()) as PackedFloat32Array).is_empty(), "exact full-line returns empty samples (reuse)")
	var sub: Dictionary = AudioSplicer.compose("found the power cells", clips)
	_check(bool(sub.get("ok", false)) and str(sub.get("full_clip_id", "")) == "clip_1", "substring of clip transcript reuses clip")
	var seg_only_clips: Array = [{
		"clip_id": "clip_seg", "sample_rate": 16000, "samples": samples, "text": "",
		"segments": [{"start": 0.0, "end": 0.5, "text": "alpha beta gamma"}, {"start": 0.5, "end": 1.0, "text": "delta epsilon"}],
	}]
	var seg_match: Dictionary = AudioSplicer.compose("beta gamma", seg_only_clips)
	_check(bool(seg_match.get("ok", false)) and str(seg_match.get("full_clip_id", "")) == "clip_seg", "substring inside a segment transcript reuses clip")
	var no_partial_word: Dictionary = AudioSplicer.compose("come her", clips)
	# "come her" must be spliced word-by-word: 'come' found, 'her' missing → coverage 0.5 → not ok.
	_check(not bool(no_partial_word.get("ok", true)) and str(no_partial_word.get("full_clip_id", "")) == "", "word-boundary respected for full-line substring")

	# --- word splice -------------------------------------------------------------------
	var spliced: Dictionary = AudioSplicer.compose("help me come here", clips)
	_check(bool(spliced.get("ok", false)), "word splice ok")
	_check(str(spliced.get("full_clip_id", "")) == "", "word splice has empty full_clip_id")
	_check(is_equal_approx(float(spliced.get("coverage", 0.0)), 1.0), "word splice coverage 1.0")
	var out: PackedFloat32Array = spliced.get("samples", PackedFloat32Array()) as PackedFloat32Array
	_check(out.size() > 1000, "word splice produces samples", "len=%d" % out.size())
	_check((spliced.get("missing_words", []) as Array).is_empty(), "word splice has no missing words")
	var peak: float = _max_abs(out)
	_check(peak > 0.80 and peak <= 0.86, "word splice peak normalized to ~0.85", "peak=%.3f" % peak)
	# 4 words → at least 3 gaps of 640 samples; each slice at least 960 → >= 4*960 + 3*640 = 5760
	_check(out.size() >= 5760, "word splice includes per-word minimum length + 40 ms gaps", "len=%d" % out.size())

	var partial: Dictionary = AudioSplicer.compose("help me banana", clips)
	_check(bool(partial.get("ok", false)), "partial splice with coverage 2/3 still ok")
	_check(absf(float(partial.get("coverage", 0.0)) - (2.0 / 3.0)) < 0.001, "partial coverage = 2/3", "coverage=%.3f" % float(partial.get("coverage", 0.0)))
	var partial_missing: Array = partial.get("missing_words", []) as Array
	_check(partial_missing.size() == 1 and str(partial_missing[0]) == "banana", "missing_words lists unmatched words")

	var miss: Dictionary = AudioSplicer.compose("xylophone zebra", clips)
	_check(not bool(miss.get("ok", true)), "unmatched line not ok")
	_check(float(miss.get("coverage", 1.0)) == 0.0, "unmatched line coverage 0")
	_check(((miss.get("samples", PackedFloat32Array()) as PackedFloat32Array)).is_empty(), "unmatched line has no samples")
	_check((miss.get("missing_words", []) as Array).size() == 2, "unmatched line lists both missing words")

	var low_cov: Dictionary = AudioSplicer.compose("help me banana zebra", clips)
	_check(not bool(low_cov.get("ok", true)), "coverage 0.5 below 0.6 threshold rejected")
	_check(absf(float(low_cov.get("coverage", 0.0)) - 0.5) < 0.001, "low coverage value reported")
	_check(not ((low_cov.get("samples", PackedFloat32Array()) as PackedFloat32Array)).is_empty(), "partial audio still returned with ok=false")

	# --- empty / malformed -------------------------------------------------------------
	var empty_line: Dictionary = AudioSplicer.compose("   ...  ", clips)
	_check(not bool(empty_line.get("ok", true)) and float(empty_line.get("coverage", 1.0)) == 0.0, "empty line gracefully not ok")
	var no_clips: Dictionary = AudioSplicer.compose("help me", [])
	_check(not bool(no_clips.get("ok", true)), "no clips → not ok")
	_check((no_clips.get("missing_words", []) as Array).size() == 2, "no clips → all words missing")
	var bad_inputs: Array = [
		null, 42, "nope", {"clip_id": "x"},
		{"clip_id": "bad_samples", "samples": "not samples", "text": "help me"},
		{"clip_id": "empty_samples", "samples": PackedFloat32Array(), "text": "help me"},
		{"clip_id": "bad_segments", "samples": samples, "text": "", "segments": "oops"},
		{"clip_id": "bad_seg_entry", "samples": samples, "text": "", "segments": [null, 5, {"start": "x", "end": "y", "text": 3}, {"start": 0.9, "end": 0.1, "text": "help me"}]},
	]
	var bad_res: Dictionary = AudioSplicer.compose("help me", bad_inputs)
	_check(not bool(bad_res.get("ok", true)), "malformed clips handled without error")
	var bad_with_good: Array = [null, {"clip_id": "nope", "samples": "bad"}, {"clip_id": "good", "samples": samples, "text": "help me now"}]
	var recovered: Dictionary = AudioSplicer.compose("help me", bad_with_good)
	_check(bool(recovered.get("ok", false)) and str(recovered.get("full_clip_id", "")) == "good", "valid clip still usable alongside malformed entries")

	# --- sample-rate guard -------------------------------------------------------------
	var wrong_rate: Array = [{"clip_id": "rate48", "sample_rate": 48000, "samples": PackedFloat32Array([0.5, 0.5, 0.5, 0.5]), "text": "help me come here"}]
	var wrong_res: Dictionary = AudioSplicer.compose("help me", wrong_rate)
	_check(not bool(wrong_res.get("ok", true)), "non-16k clip is skipped")
	var mixed_rate: Array = wrong_rate.duplicate()
	mixed_rate.append({"clip_id": "ok16", "samples": samples, "text": "help"})
	var mixed_res: Dictionary = AudioSplicer.compose("help", mixed_rate)
	_check(str(mixed_res.get("full_clip_id", "")) == "ok16", "16k clip used when mixed with skipped 48k clip")

	# --- word length clamps ------------------------------------------------------------
	# A single word that appears in the transcript is a substring → full-line reuse. To exercise
	# the splice clamps we therefore repeat the word so the phrase is not a transcript substring.
	var long_clip: Array = [{
		"clip_id": "long", "sample_rate": 16000, "samples": _make_samples(5.0), "text": "hello there",
		"segments": [{"start": 0.0, "end": 5.0, "text": "hello there"}],
	}]
	var long_res: Dictionary = AudioSplicer.compose("hello hello", long_clip)
	var long_samples: PackedFloat32Array = long_res.get("samples", PackedFloat32Array()) as PackedFloat32Array
	# Each "hello" is 5/11 of 5 s → clamped to 0.5 s (8000 samples); two slices + one 640 gap.
	_check(bool(long_res.get("ok", false)) and long_samples.size() == 8000 * 2 + 640, "word slices clamped to max 0.5 s (8000 samples each) + 40 ms gap", "len=%d" % long_samples.size())

	var tiny_clip: Array = [{
		"clip_id": "tiny", "sample_rate": 16000, "samples": _make_samples(1.0), "text": "target " + "la ".repeat(100),
		"segments": [{"start": 0.0, "end": 1.0, "text": "target " + "la ".repeat(100)}],
	}]
	var tiny_res: Dictionary = AudioSplicer.compose("target target", tiny_clip)
	var tiny_samples: PackedFloat32Array = tiny_res.get("samples", PackedFloat32Array()) as PackedFloat32Array
	_check(bool(tiny_res.get("ok", false)) and tiny_samples.size() == 960 * 2 + 640, "short word slices expanded to min 0.06 s (960 samples each)", "len=%d" % tiny_samples.size())

	# --- repeated word reuse / multi-clip ----------------------------------------------
	var single_word_clip: Array = [{
		"clip_id": "one", "sample_rate": 16000, "samples": samples, "text": "echo",
		"segments": [{"start": 0.0, "end": 0.5, "text": "echo"}],
	}]
	var repeat_res: Dictionary = AudioSplicer.compose("echo echo echo", single_word_clip)
	var repeat_samples: PackedFloat32Array = repeat_res.get("samples", PackedFloat32Array()) as PackedFloat32Array
	_check(bool(repeat_res.get("ok", false)) and is_equal_approx(float(repeat_res.get("coverage", 0.0)), 1.0), "repeated word can reuse the same occurrence")
	_check(repeat_samples.size() >= 3 * 960 + 2 * 640, "repeated word splice keeps gaps", "len=%d" % repeat_samples.size())

	var multi_clips: Array = [
		{"clip_id": "a", "sample_rate": 16000, "samples": samples, "text": "alpha", "segments": [{"start": 0.0, "end": 0.5, "text": "alpha"}]},
		{"clip_id": "b", "sample_rate": 16000, "samples": samples, "text": "omega", "segments": [{"start": 0.0, "end": 0.5, "text": "omega"}]},
	]
	var multi_res: Dictionary = AudioSplicer.compose("alpha omega", multi_clips)
	_check(bool(multi_res.get("ok", false)) and is_equal_approx(float(multi_res.get("coverage", 0.0)), 1.0), "words spliced across multiple clips")
	var flat_clip: Array = [{"clip_id": "flat", "sample_rate": 16000, "samples": samples, "text": "alpha omega"}]
	var flat_res: Dictionary = AudioSplicer.compose("omega omega", flat_clip)
	_check(bool(flat_res.get("ok", false)) and str(flat_res.get("full_clip_id", "")) == "", "clip with no segments falls back to full-transcript segment and splices repeated word")
	var flat_single: Dictionary = AudioSplicer.compose("omega", flat_clip)
	_check(bool(flat_single.get("ok", false)) and str(flat_single.get("full_clip_id", "")) == "flat", "single transcript word is a substring full-line match")

	# --- synthetic segments ------------------------------------------------------------
	var synth: Array = AudioSplicer.build_synthetic_segments("hello world again", 3.0)
	_check(synth.size() == 3, "build_synthetic_segments one segment per word")
	if synth.size() == 3:
		var s0: Dictionary = synth[0] as Dictionary
		var s2: Dictionary = synth[2] as Dictionary
		_check(is_equal_approx(float(s0.get("start", -1.0)), 0.0) and str(s0.get("text", "")) == "hello", "synthetic first segment starts at 0")
		_check(is_equal_approx(float(s2.get("end", -1.0)), 3.0) and str(s2.get("text", "")) == "again", "synthetic last segment ends at duration")
		_check(float(s0.get("end", 0.0)) > float(s0.get("start", 0.0)) and float(s2.get("start", 0.0)) >= float((synth[1] as Dictionary).get("end", 0.0)) - 0.0002, "synthetic segments are monotonic")
	_check(AudioSplicer.build_synthetic_segments("", 2.0).is_empty(), "synthetic segments empty for empty text")
	_check(AudioSplicer.build_synthetic_segments("hello", 0.0).is_empty(), "synthetic segments empty for zero duration")
	_suite_markers += 1


# ===========================================================================
# Voice clients: offline paths, payload builders, parsers (NO network calls)
# ===========================================================================

## Offline immediate-error checks for coroutine client calls (all return before any HTTP).
func _test_voice_clients_async() -> void:
	_section("Voice clients — coroutine offline paths (no network)")
	# --- WhisperClient ----------------------------------------------------------------
	var w1: Dictionary = await WhisperClient.transcribe(PackedByteArray([1, 2, 3]), {})
	_check(not bool(w1.get("ok", true)), "Whisper without credentials → ok=false")
	_check(str(w1.get("error", "")) == "Cloudflare Whisper not configured", "Whisper empty credentials error text", str(w1.get("error", "")))
	_check(w1.has("text") and w1.has("segments") and (w1.get("segments", null) is Array), "Whisper result always has text/segments")
	var w2: Dictionary = await WhisperClient.transcribe(PackedByteArray([1, 2, 3]), {"cloudflare_account_id": "acc_only", "cloudflare_api_token": ""})
	_check(not bool(w2.get("ok", true)) and str(w2.get("error", "")) == "Cloudflare Whisper not configured", "Whisper partial credentials reject immediately")
	var w3: Dictionary = await WhisperClient.transcribe(PackedByteArray(), {"cloudflare_account_id": "a", "cloudflare_api_token": "t"})
	_check(not bool(w3.get("ok", true)) and str(w3.get("error", "")) == "Empty audio", "Whisper empty audio rejected without network")

	# --- LLMClient ---------------------------------------------------------------------
	var l1: Dictionary = await LLMClient.complete({}, [{"role": "user", "content": "hi"}], 100)
	_check(not bool(l1.get("ok", true)) and str(l1.get("error", "")) == "LLM not configured", "LLM empty settings → immediate not configured")
	var l2: Dictionary = await LLMClient.complete({"llm_endpoint_url": "https://example.invalid/v1", "llm_api_key": ""}, [{"role": "user", "content": "hi"}], 100)
	_check(not bool(l2.get("ok", true)) and str(l2.get("error", "")) == "LLM not configured", "LLM empty key → immediate not configured")
	var l3: Dictionary = await LLMClient.complete({"llm_endpoint_url": "https://example.invalid/v1", "llm_api_key": "k"}, [], 100)
	_check(not bool(l3.get("ok", true)) and str(l3.get("error", "")) == "No messages", "LLM empty messages rejected before network")
	_check(l1.has("content") and l1.has("error"), "LLM failure result has content/error keys")

	# --- VoiceCloneProvider ------------------------------------------------------------
	var v1: Dictionary = await VoiceCloneProvider.synthesize({}, "   ", "u1")
	_check(not bool(v1.get("ok", true)) and str(v1.get("error", "")) == "Empty text", "TTS empty text rejected immediately")
	_check(v1.has("samples") and v1.has("wav_bytes") and v1.has("error"), "TTS failure result has schema keys")
	var v2: Dictionary = await VoiceCloneProvider.synthesize({"tts_provider": "bogus_provider"}, "hello", "u1")
	_check(not bool(v2.get("ok", true)) and str(v2.get("error", "")).find("Unknown TTS provider") != -1, "TTS unknown provider rejected without network")

	# Fast-fail preflight: an unconfigured local TTS server (closed loopback port) must fail with
	# "TTS endpoint unreachable" in well under the configured HTTP timeout (no ~12 s stall).
	var closed_port: int = _reserve_then_close_port()
	_check(closed_port > 0, "reserved a closed loopback port for TTS preflight test", str(closed_port))
	if closed_port > 0:
		var t0: int = Time.get_ticks_msec()
		var u1: Dictionary = await VoiceCloneProvider.synthesize({"tts_provider": "local_http", "tts_url": "http://127.0.0.1:%d" % closed_port, "tts_timeout_sec": 12.0}, "hello there", "uuid-1")
		var dt1: int = Time.get_ticks_msec() - t0
		_check(not bool(u1.get("ok", true)) and str(u1.get("error", "")) == "TTS endpoint unreachable", "TTS refused local_http endpoint → 'TTS endpoint unreachable'", str(u1.get("error", "")))
		_check(dt1 < 1500, "TTS refused local_http endpoint fast-fails (< 1.5 s, not the 12 s timeout)", "%d ms" % dt1)
		_check((u1.get("samples", PackedFloat32Array()) as PackedFloat32Array).is_empty() and (u1.get("wav_bytes", PackedByteArray()) as PackedByteArray).is_empty(), "TTS fast-fail result has empty samples/wav_bytes")
		var t1: int = Time.get_ticks_msec()
		var u2: Dictionary = await VoiceCloneProvider.synthesize({"tts_provider": "openai", "tts_url": "http://127.0.0.1:%d/v1" % closed_port, "tts_timeout_sec": 12.0, "tts_api_key": "k"}, "hello there", "")
		var dt2: int = Time.get_ticks_msec() - t1
		_check(not bool(u2.get("ok", true)) and str(u2.get("error", "")) == "TTS endpoint unreachable" and dt2 < 1500, "TTS refused openai endpoint fast-fails (< 1.5 s)", "%d ms / %s" % [dt2, str(u2.get("error", ""))])
		var t2: int = Time.get_ticks_msec()
		var u3: Dictionary = await VoiceCloneProvider.synthesize({"tts_provider": "local_http", "tts_url": "http://127.0.0.1:%d" % closed_port}, "default timeout", "u")
		var dt3: int = Time.get_ticks_msec() - t2
		_check(not bool(u3.get("ok", true)) and str(u3.get("error", "")) == "TTS endpoint unreachable" and dt3 < 1500, "TTS default 12 s timeout does not stall on refused port", "%d ms" % dt3)
		print("  [INFO] TTS fast-fail elapsed: local_http=%d ms, openai=%d ms, default=%d ms" % [dt1, dt2, dt3])

	_section("Voice clients — payload builders, parsers, WAV helpers (no network)")
	_test_voice_clients_sync()


## Bind an ephemeral loopback port and close it again so tests have a port that refuses quickly.
func _reserve_then_close_port() -> int:
	var srv: TCPServer = TCPServer.new()
	for _i in range(8):
		if srv.listen(0, "127.0.0.1") != OK:
			return 0
		var p: int = srv.get_local_port()
		srv.stop()
		if p > 0:
			return p
	return 0


func _test_voice_clients_sync() -> void:
	var cf_ok: String = JSON.stringify({
		"success": true,
		"result": {"text": "  Hello there, survivor.  ", "segments": [
			{"start": 0.0, "end": 1.25, "text": " Hello there,"},
			{"start": 1.3, "end": 2.5, "text": " survivor."},
			{"start": 2.6, "end": 2.7, "text": "   "},
			"garbage",
		]},
		"errors": [], "messages": [],
	})
	var parsed: Dictionary = WhisperClient.parse_response(cf_ok.to_utf8_buffer(), PackedByteArray())
	_check(bool(parsed.get("ok", false)), "Whisper parses Cloudflare JSON")
	_check(str(parsed.get("text", "")) == "Hello there, survivor.", "Whisper text trimmed")
	var segs: Array = parsed.get("segments", []) as Array
	_check(segs.size() == 2, "Whisper normalizes segments (skips blank/malformed)", "n=%d" % segs.size())
	if segs.size() == 2:
		var sg: Dictionary = segs[0] as Dictionary
		_check(sg.has("start") and sg.has("end") and sg.has("text"), "Whisper segment has start/end/text")
		_check(sg.get("start", null) is float and sg.get("end", null) is float and str(sg.get("text", "")) == "Hello there,", "Whisper segment types normalized")

	var cf_no_segs: String = JSON.stringify({"success": true, "result": {"text": "only text"}})
	var parsed2: Dictionary = WhisperClient.parse_response(cf_no_segs.to_utf8_buffer(), PackedByteArray())
	var segs2: Array = parsed2.get("segments", []) as Array
	_check(bool(parsed2.get("ok", false)) and segs2.size() == 1, "Whisper without segments → single segment")
	if segs2.size() == 1:
		var sg2: Dictionary = segs2[0] as Dictionary
		_check(is_equal_approx(float(sg2.get("start", -1.0)), 0.0) and float(sg2.get("end", 0.0)) > 0.0 and str(sg2.get("text", "")) == "only text", "single fallback segment has 0..duration_guess")

	var cf_fail: String = JSON.stringify({"success": false, "errors": [{"code": 10000, "message": "Authentication error"}], "result": null})
	var parsed3: Dictionary = WhisperClient.parse_response(cf_fail.to_utf8_buffer(), PackedByteArray())
	_check(not bool(parsed3.get("ok", true)) and str(parsed3.get("error", "")).find("Authentication error") != -1, "Whisper success=false surfaces error message", str(parsed3.get("error", "")))
	var parsed4: Dictionary = WhisperClient.parse_response("not json at all".to_utf8_buffer(), PackedByteArray())
	_check(not bool(parsed4.get("ok", true)) and str(parsed4.get("error", "")) == "Malformed Whisper response", "Whisper malformed JSON graceful")
	var parsed5: Dictionary = WhisperClient.parse_response("{}".to_utf8_buffer(), PackedByteArray())
	_check(not bool(parsed5.get("ok", true)), "Whisper empty JSON object graceful")

	var fake_wav: PackedByteArray = "RIFF_ASCII_TEST_WAV_PAYLOAD_FOR_MULTIPART".to_utf8_buffer()
	var boundary: String = "TESTBOUNDARY123"
	var body: PackedByteArray = WhisperClient.build_multipart_body(fake_wav, boundary)
	var body_text: String = body.get_string_from_utf8()
	_check(body_text.find("filename=\"clip.wav\"") != -1, "Whisper multipart includes file field clip.wav")
	# Endpoint construction: exact Cloudflare URL by default; only plain-HTTP loopback overrides
	# (used by the mock tests) may redirect the same path.
	_check(WhisperClient.build_request_url("acc123", {}) == "https://api.cloudflare.com/client/v4/accounts/acc123/ai/run/@cf/openai/whisper-large-v3-turbo", "Whisper production endpoint is exactly the Cloudflare Workers AI URL")
	_check(WhisperClient.build_request_url("acc123", {"cloudflare_test_url": "http://127.0.0.1:9000"}) == "http://127.0.0.1:9000/client/v4/accounts/acc123/ai/run/@cf/openai/whisper-large-v3-turbo", "Whisper loopback test override keeps the exact Cloudflare path")
	_check(WhisperClient.build_request_url("acc123", {"cloudflare_test_url": "http://10.0.0.5:9000"}) == "https://api.cloudflare.com/client/v4/accounts/acc123/ai/run/@cf/openai/whisper-large-v3-turbo" and WhisperClient.build_request_url("acc123", {"cloudflare_test_url": "https://evil.example"}) == "https://api.cloudflare.com/client/v4/accounts/acc123/ai/run/@cf/openai/whisper-large-v3-turbo", "Whisper test override ignores non-loopback / https URLs")
	_check(body_text.find("Content-Type: audio/wav") != -1, "Whisper multipart file content type audio/wav")
	_check(body_text.find("name=\"task\"\r\n\r\ntranscribe") != -1, "Whisper multipart includes task=transcribe")
	_check(body_text.find("name=\"vad_filter\"\r\n\r\ntrue") != -1, "Whisper multipart includes vad_filter=true")
	_check(body_text.find("--" + boundary + "--\r\n") != -1, "Whisper multipart has closing boundary")
	var wav_pos: int = body_text.find("RIFF_ASCII_TEST_WAV_PAYLOAD_FOR_MULTIPART")
	_check(wav_pos > 0 and body.size() >= fake_wav.size(), "Whisper multipart embeds raw WAV bytes")

	# --- LLMClient ---------------------------------------------------------------------
	_check(LLMClient.normalize_endpoint("https://api.example.com/v1") == "https://api.example.com/v1/chat/completions", "LLM endpoint appends /chat/completions")
	_check(LLMClient.normalize_endpoint("https://api.example.com/v1/") == "https://api.example.com/v1/chat/completions", "LLM endpoint trims trailing slash")
	_check(LLMClient.normalize_endpoint("https://api.example.com/v1///") == "https://api.example.com/v1/chat/completions", "LLM endpoint trims multiple trailing slashes")
	_check(LLMClient.normalize_endpoint("http://127.0.0.1:11434/v1/chat/completions") == "http://127.0.0.1:11434/v1/chat/completions", "LLM endpoint already containing /chat/completions kept as-is")
	_check(LLMClient.normalize_endpoint("  https://x.test/chat/completions  ") == "https://x.test/chat/completions", "LLM endpoint trimmed")
	_check(LLMClient.normalize_endpoint("") == "" and LLMClient.normalize_endpoint("   ") == "", "LLM endpoint empty stays empty")
	# OpenCode inference routing header (required for opencode-go/* subscription models).
	_check(LLMClient.is_opencode_endpoint("https://opencode.ai/inference/openai/v1") and LLMClient.is_opencode_endpoint("https://api.opencode.ai/x") and LLMClient.is_opencode_endpoint("HTTPS://OpenCode.ai/inference"), "OpenCode endpoint host detection accepts opencode.ai + subdomains")
	_check(not LLMClient.is_opencode_endpoint("https://notopencode.ai/v1") and not LLMClient.is_opencode_endpoint("https://opencode.ai.evil.test/v1") and not LLMClient.is_opencode_endpoint("https://example.com/opencode.ai"), "OpenCode endpoint detection rejects lookalike hosts")
	var h_op: PackedStringArray = LLMClient.build_headers({"llm_session_id": "ses_test_123"}, "https://opencode.ai/inference/openai/v1/chat/completions", "tok")
	var h_other: PackedStringArray = LLMClient.build_headers({}, "https://llm.example.test/v1/chat/completions", "tok")
	var has_auth: bool = false
	var has_sess: bool = false
	var other_sess: bool = false
	for h in h_op:
		if h == "Authorization: Bearer tok": has_auth = true
		if h == "x-opencode-session: ses_test_123": has_sess = true
	for h in h_other:
		if h.to_lower().begins_with("x-opencode-session:"): other_sess = true
	_check(has_auth and has_sess and not other_sess, "LLM headers add x-opencode-session only for OpenCode hosts and keep Bearer auth")
	var sid1: String = LLMClient.opencode_session_id({})
	var sid2: String = LLMClient.opencode_session_id({})
	_check(sid1.begins_with("ses_") and sid1 == sid2 and sid1.length() <= 40, "OpenCode session id is a stable per-process ses_ token")
	_check(LLMClient.opencode_session_id({"llm_session_id": "bad id!"}) == "badid" and LLMClient.opencode_session_id({"llm_session_id": "  "}) == sid1, "OpenCode session id sanitizes an explicit llm_session_id and falls back when blank")

	var llm_ok: String = JSON.stringify({"choices": [{"index": 0, "message": {"role": "assistant", "content": "{\"type\":\"silent\"}"}}]})
	var lp: Dictionary = LLMClient.parse_response(llm_ok.to_utf8_buffer())
	_check(bool(lp.get("ok", false)) and str(lp.get("content", "")) == "{\"type\":\"silent\"}", "LLM parses choices[0].message.content")
	var lp2: Dictionary = LLMClient.parse_response("garbage".to_utf8_buffer())
	_check(not bool(lp2.get("ok", true)), "LLM malformed JSON graceful")
	var lp3: Dictionary = LLMClient.parse_response(JSON.stringify({"choices": []}).to_utf8_buffer())
	_check(not bool(lp3.get("ok", true)), "LLM empty choices graceful")
	var lp4: Dictionary = LLMClient.parse_response(JSON.stringify({"error": {"message": "rate limited"}}).to_utf8_buffer())
	_check(not bool(lp4.get("ok", true)) and str(lp4.get("error", "")).find("rate limited") != -1, "LLM embedded error surfaced")

	# --- VoiceCloneProvider ------------------------------------------------------------
	# Endpoint parsing for the bounded TCP preflight.
	var ep1: Dictionary = VoiceCloneProvider.parse_endpoint("http://127.0.0.1:8000/synthesize")
	_check(bool(ep1.get("ok", false)) and str(ep1.get("host", "")) == "127.0.0.1" and int(ep1.get("port", 0)) == 8000 and str(ep1.get("scheme", "")) == "http", "parse_endpoint http ip:port")
	var ep2: Dictionary = VoiceCloneProvider.parse_endpoint("https://api.example.com/v1/audio/speech")
	_check(bool(ep2.get("ok", false)) and str(ep2.get("host", "")) == "api.example.com" and int(ep2.get("port", 0)) == 443 and str(ep2.get("scheme", "")) == "https", "parse_endpoint https defaults to port 443")
	var ep3: Dictionary = VoiceCloneProvider.parse_endpoint("http://localhost/synthesize")
	_check(bool(ep3.get("ok", false)) and str(ep3.get("host", "")) == "localhost" and int(ep3.get("port", 0)) == 80, "parse_endpoint http defaults to port 80")
	var ep4: Dictionary = VoiceCloneProvider.parse_endpoint("http://[::1]:8000/synthesize")
	_check(bool(ep4.get("ok", false)) and str(ep4.get("host", "")) == "::1" and int(ep4.get("port", 0)) == 8000, "parse_endpoint brackets IPv6 host")
	var ep5: Dictionary = VoiceCloneProvider.parse_endpoint("http://user:pw@127.0.0.1:9000/x?y=1")
	_check(bool(ep5.get("ok", false)) and str(ep5.get("host", "")) == "127.0.0.1" and int(ep5.get("port", 0)) == 9000, "parse_endpoint strips userinfo/query")
	var bad_eps: Array = ["", "not a url", "ftp://host:21", "http://:8000", "http://host:abc", "http://host:99999", "http://[::1:8000", "http://host:0"]
	for bad_ep_v in bad_eps:
		var epb: Dictionary = VoiceCloneProvider.parse_endpoint(str(bad_ep_v))
		_check(not bool(epb.get("ok", true)), "parse_endpoint rejects '%s'" % str(bad_ep_v), str(epb))
	_check(is_equal_approx(VoiceCloneProvider.PREFLIGHT_TIMEOUT_SEC, 0.45), "TTS preflight budget is 0.45 s (within 0.35–0.5 s)")
	var wav_bytes: PackedByteArray = _make_wav_bytes(0.25)
	var ex_raw: Dictionary = VoiceCloneProvider.extract_wav_bytes(wav_bytes)
	_check(bool(ex_raw.get("ok", false)) and (ex_raw.get("wav_bytes", PackedByteArray()) as PackedByteArray) == wav_bytes, "TTS accepts raw RIFF WAV response")
	var b64: String = Marshalls.raw_to_base64(wav_bytes)
	var ex_a: Dictionary = VoiceCloneProvider.extract_wav_bytes(JSON.stringify({"audio_base64": b64}).to_utf8_buffer())
	_check(bool(ex_a.get("ok", false)) and (ex_a.get("wav_bytes", PackedByteArray()) as PackedByteArray) == wav_bytes, "TTS accepts JSON audio_base64")
	var ex_b: Dictionary = VoiceCloneProvider.extract_wav_bytes(JSON.stringify({"audio": "data:audio/wav;base64," + b64}).to_utf8_buffer())
	_check(bool(ex_b.get("ok", false)) and (ex_b.get("wav_bytes", PackedByteArray()) as PackedByteArray) == wav_bytes, "TTS accepts JSON audio data-URI")
	var ex_c: Dictionary = VoiceCloneProvider.extract_wav_bytes(JSON.stringify({"wav_base64": b64}).to_utf8_buffer())
	_check(bool(ex_c.get("ok", false)), "TTS accepts JSON wav_base64")
	var ex_d: Dictionary = VoiceCloneProvider.extract_wav_bytes(JSON.stringify({"result": {"audio_base64": b64}}).to_utf8_buffer())
	_check(bool(ex_d.get("ok", false)), "TTS accepts nested result.audio_base64")
	var ex_bad: Dictionary = VoiceCloneProvider.extract_wav_bytes(JSON.stringify({"error": "voice not found"}).to_utf8_buffer())
	_check(not bool(ex_bad.get("ok", true)) and str(ex_bad.get("error", "")).find("voice not found") != -1, "TTS JSON error surfaced gracefully")
	var ex_bad2: Dictionary = VoiceCloneProvider.extract_wav_bytes("plain text".to_utf8_buffer())
	_check(not bool(ex_bad2.get("ok", true)), "TTS non-JSON non-RIFF response graceful")
	var ex_bad3: Dictionary = VoiceCloneProvider.extract_wav_bytes(PackedByteArray())
	_check(not bool(ex_bad3.get("ok", true)), "TTS empty response graceful")
	# Cloudflare Workers AI TTS helpers (Aura-2): URL shape, speaker mapping, envelopes.
	var cf_url: String = VoiceCloneProvider.cloudflare_tts_url({"cloudflare_account_id": "acc123", "tts_model": "@cf/deepgram/aura-2-en"}, "")
	_check(cf_url == "https://api.cloudflare.com/client/v4/accounts/acc123/ai/run/@cf/deepgram/aura-2-en", "Cloudflare TTS endpoint uses the Workers AI run URL for the configured model", cf_url)
	_check(VoiceCloneProvider.cloudflare_tts_url({}, "") == "" and VoiceCloneProvider.cloudflare_tts_url({"cloudflare_account_id": "bad/acc"}, "") == "", "Cloudflare TTS URL rejects missing/unsafe account ids")
	_check(VoiceCloneProvider.cloudflare_tts_url({"cloudflare_account_id": "acc123", "tts_model": "f5-tts"}, "") == "https://api.cloudflare.com/client/v4/accounts/acc123/ai/run/@cf/deepgram/aura-2-en", "Cloudflare TTS falls back to Aura-2 when tts_model is not a @cf model")
	var spk_a: String = VoiceCloneProvider.cloudflare_tts_speaker("uuid-player-1", "")
	var spk_b: String = VoiceCloneProvider.cloudflare_tts_speaker("uuid-player-1", "")
	var spk_c: String = VoiceCloneProvider.cloudflare_tts_speaker("uuid-player-2", "")
	_check(VoiceCloneProvider.CLOUDFLARE_TTS_SPEAKERS.has(spk_a) and spk_a == spk_b and VoiceCloneProvider.CLOUDFLARE_TTS_SPEAKERS.has(spk_c), "Cloudflare TTS speaker mapping is deterministic and bounded to Aura-2 speakers")
	_check(VoiceCloneProvider.cloudflare_tts_speaker("u", "asteria") == "asteria" and VoiceCloneProvider.cloudflare_tts_speaker("u", "not-a-speaker") == VoiceCloneProvider.cloudflare_tts_speaker("u", "") and VoiceCloneProvider.cloudflare_tts_speaker("u", "bad voice") == VoiceCloneProvider.cloudflare_tts_speaker("u", ""), "Cloudflare TTS speaker accepts valid overrides and ignores invalid ones")
	var cf_env: Dictionary = VoiceCloneProvider.extract_wav_bytes(JSON.stringify({"success": true, "result": {"audio": b64}}).to_utf8_buffer())
	_check(bool(cf_env.get("ok", false)) and (cf_env.get("wav_bytes", PackedByteArray()) as PackedByteArray) == wav_bytes, "Cloudflare TTS JSON envelope {success, result:{audio(base64 wav)}} decoded")
	var cf_err_env: Dictionary = VoiceCloneProvider.extract_wav_bytes(JSON.stringify({"success": false, "errors": [{"code": 5006, "message": "model quota exceeded"}]}).to_utf8_buffer())
	_check(not bool(cf_err_env.get("ok", true)) and str(cf_err_env.get("error", "")).find("model quota exceeded") != -1, "Cloudflare TTS error envelope surfaces the model error message", str(cf_err_env))

	# --- WAV roundtrip (WavUtils when available, provider decoder in all cases) --------
	if ResourceLoader.exists("res://scripts/util/wav_utils.gd"):
		var utils_res: Resource = load("res://scripts/util/wav_utils.gd")
		if utils_res is Script:
			var utils_script: Script = utils_res as Script
			var sine: PackedFloat32Array = _make_samples(0.25, 330.0, 0.5)
			var enc_v: Variant = utils_script.call("encode_wav_16k_mono", sine)
			if enc_v is PackedByteArray:
				var enc: PackedByteArray = enc_v as PackedByteArray
				_check(enc.size() >= 44 + sine.size() * 2, "WavUtils encode roundtrip size (WAV available)")
				var dec_v: Variant = utils_script.call("decode_wav", enc)
				if dec_v is Dictionary:
					var dec: Dictionary = dec_v as Dictionary
					var ds: PackedFloat32Array = dec.get("samples", PackedFloat32Array()) as PackedFloat32Array
					_check(bool(dec.get("ok", false)) and ds.size() == sine.size() and int(dec.get("sample_rate", 0)) == 16000, "WavUtils decode roundtrip preserves 16k mono samples")
				else:
					_check(false, "WavUtils decode_wav returned a dictionary")
			else:
				_check(false, "WavUtils encode returned bytes")
	var dec2: PackedFloat32Array = VoiceCloneProvider.decode_wav_to_16k_mono(_make_wav_bytes(0.2))
	_check(dec2.size() == 3200, "VoiceCloneProvider decodes 16k WAV to expected sample count", "len=%d" % dec2.size())
	var dec_bad: PackedFloat32Array = VoiceCloneProvider.decode_wav_to_16k_mono(PackedByteArray([1, 2, 3, 4]))
	_check(dec_bad.is_empty(), "VoiceCloneProvider rejects malformed WAV")
	# Fallback PCM16 decoder (used only if WavUtils is unavailable) decodes the canonical format.
	var wav_200ms: PackedByteArray = _make_wav_bytes(0.2)
	var vc_script: Script = load("res://scripts/voice/voice_clone_provider.gd") as Script
	var fb_v: Variant = vc_script.call("_fallback_decode_16k", wav_200ms)
	_check(fb_v is PackedFloat32Array and (fb_v as PackedFloat32Array).size() == 3200, "fallback WAV decoder decodes canonical 16 kHz WAV", str((fb_v as PackedFloat32Array).size() if fb_v is PackedFloat32Array else -1))
	# Whisper fallback segment end uses the WAV header duration guess.
	var wav_1s: PackedByteArray = _make_wav_bytes(1.0)
	var wc_script: Script = load("res://scripts/voice/whisper_client.gd") as Script
	var guess_v: Variant = wc_script.call("_duration_guess", wav_1s)
	_check(guess_v is float and absf(float(guess_v) - 1.0) < 0.05, "Whisper duration guess from WAV header ≈ 1.0 s", str(guess_v))
	var parsed_solo: Dictionary = WhisperClient.parse_response(JSON.stringify({"success": true, "result": {"text": "solo"}}).to_utf8_buffer(), wav_1s)
	var solo_segs: Array = parsed_solo.get("segments", []) as Array
	_check(solo_segs.size() == 1 and absf(float((solo_segs[0] as Dictionary).get("end", 0.0)) - 1.0) < 0.05, "Whisper single fallback segment spans audio duration", str(solo_segs))
	_suite_markers += 1


func _make_wav_bytes(seconds: float) -> PackedByteArray:
	var samples: PackedFloat32Array = _make_samples(seconds)
	if ResourceLoader.exists("res://scripts/util/wav_utils.gd"):
		var res: Resource = load("res://scripts/util/wav_utils.gd")
		if res is Script:
			var s: Script = res as Script
			if s.has_method("encode_wav_16k_mono"):
				var v: Variant = s.call("encode_wav_16k_mono", samples)
				if v is PackedByteArray and not (v as PackedByteArray).is_empty():
					return v as PackedByteArray
	# Local canonical fallback (mirrors WavUtils' documented format).
	var n: int = samples.size()
	var data_size: int = n * 2
	var out: PackedByteArray = PackedByteArray()
	out.resize(44 + data_size)
	out.encode_u32(0, 0x46464952)
	out.encode_u32(4, 36 + data_size)
	out.encode_u32(8, 0x45564157)
	out.encode_u32(12, 0x20746d66)
	out.encode_u32(16, 16)
	out.encode_u16(20, 1)
	out.encode_u16(22, 1)
	out.encode_u32(24, 16000)
	out.encode_u32(28, 32000)
	out.encode_u16(32, 2)
	out.encode_u16(34, 16)
	out.encode_u32(36, 0x61746164)
	out.encode_u32(40, data_size)
	for i in range(n):
		out.encode_s16(44 + i * 2, int(round(clampf(samples[i], -1.0, 1.0) * 32767.0)))
	return out


# ===========================================================================
# AIDirector settings
# ===========================================================================

func _test_settings() -> void:
	var ai: Node = _get_or_make_autoload("AIDirector", "res://scripts/autoload/ai_director.gd")
	_check(ai != null, "AIDirector available")
	if ai == null:
		return
	var ai_script: Script = load("res://scripts/autoload/ai_director.gd") as Script
	var defaults_v: Variant = ai_script.call("merge_settings", {}, {})
	var defaults: Dictionary = {}
	if defaults_v is Dictionary:
		defaults = defaults_v as Dictionary
	_check(defaults.size() == 14, "DEFAULT_SETTINGS has all 14 keys", str(defaults.size()))
	_check(str(defaults.get("tts_url", "")) == "http://127.0.0.1:8000", "default tts_url is local 8000")
	_check(str(defaults.get("llm_model", "")) == "deepseek-v4.1-flash", "default llm_model")
	_check(str(defaults.get("tts_provider", "")) == "local_http" and str(defaults.get("tts_model", "")) == "f5-tts", "default TTS provider/model")
	_check(is_equal_approx(float(defaults.get("tts_timeout_sec", 0.0)), 12.0) and is_equal_approx(float(defaults.get("director_interval_sec", 0.0)), 11.0), "default timeouts/intervals")
	_check(bool(defaults.get("director_enabled", false)) and bool(defaults.get("llm_enabled", false)) and bool(defaults.get("whisper_enabled", false)), "default feature toggles true")

	# Pure merge + sanitize checks.
	var merged_v: Variant = ai_script.call("merge_settings", {}, {"director_interval_sec": 25.0, "whisper_enabled": false, "bogus_key": "ignored", "llm_model": "m2"})
	_check(merged_v is Dictionary, "merge_settings returns Dictionary")
	if merged_v is Dictionary:
		var merged: Dictionary = merged_v as Dictionary
		_check(is_equal_approx(float(merged.get("director_interval_sec", 0.0)), 25.0), "merge applies patch numeric")
		_check(bool(merged.get("whisper_enabled", true)) == false, "merge applies patch bool")
		_check(str(merged.get("llm_model", "")) == "m2", "merge applies patch string")
		_check(not merged.has("bogus_key"), "merge drops unknown keys")
		_check(str(merged.get("tts_url", "")) == "http://127.0.0.1:8000", "merge keeps unspecified defaults")
		_check(str(merged.get("cloudflare_api_token", "x")) == "", "merge does not invent secrets")
	var sanitized_v: Variant = ai_script.call("merge_settings", {}, {
		"director_interval_sec": 9999, "tts_timeout_sec": -4, "whisper_enabled": "false",
		"director_enabled": 0, "llm_enabled": "off", "tts_provider": "SOMETHING", "tts_url": "",
		"llm_model": "   ", "tts_model": "", "cloudflare_account_id": "  acc  ", "cloudflare_api_token": 12345,
	})
	if sanitized_v is Dictionary:
		var san: Dictionary = sanitized_v as Dictionary
		_check(is_equal_approx(float(san.get("director_interval_sec", 0.0)), 180.0), "interval clamped to 180 max", str(san.get("director_interval_sec", null)))
		_check(bool(san.get("whisper_enabled", true)) == false, "string 'false' coerced to bool false")
		_check(bool(san.get("director_enabled", true)) == false and bool(san.get("llm_enabled", true)) == false, "numeric/string bool coercion")
		_check(str(san.get("tts_provider", "")) == "local_http", "invalid tts_provider falls back to local_http")
		_check(str(san.get("tts_url", "")) == "http://127.0.0.1:8000", "empty tts_url falls back to default")
		_check(str(san.get("llm_model", "")) == "deepseek-v4.1-flash" and str(san.get("tts_model", "")) == "f5-tts", "empty model names fall back to defaults")
		_check(str(san.get("cloudflare_account_id", "")) == "acc", "string fields trimmed")
		_check(str(san.get("cloudflare_api_token", "")) == "12345", "numeric token coerced to string (locally only)")
		_check(is_equal_approx(float(san.get("tts_timeout_sec", 0.0)), 12.0), "non-positive tts_timeout falls back to 12 s")

	# Disk persistence round-trip with backup/restore of any real host settings.
	var abs_path: String = ProjectSettings.globalize_path(SETTINGS_PATH)
	var had_file: bool = FileAccess.file_exists(SETTINGS_PATH)
	var backup: String = ""
	if had_file:
		backup = FileAccess.get_file_as_string(SETTINGS_PATH)
	if FileAccess.file_exists(SETTINGS_PATH):
		DirAccess.remove_absolute(abs_path)

	var loaded_v: Variant = ai.call("load_settings")
	_check(loaded_v is Dictionary, "load_settings returns Dictionary")
	var fresh: Dictionary = ai.call("get_settings") as Dictionary
	_check(str(fresh.get("tts_url", "")) == "http://127.0.0.1:8000" and str(fresh.get("cloudflare_api_token", "x")) == "", "missing cfg → defaults")
	_check(bool(ai.call("is_whisper_configured")) == false and bool(ai.call("is_llm_configured")) == false, "default settings report not configured")

	var probe: Probe = Probe.new()
	var sig_cb: Callable = Callable(probe, "on_sig")
	if not ai.is_connected("settings_changed", sig_cb):
		ai.connect("settings_changed", sig_cb)
	var patch: Dictionary = {
		"cloudflare_account_id": "acc_123", "cloudflare_api_token": "cf_tok_secret",
		"llm_endpoint_url": "https://llm.example.test/v1", "llm_api_key": "llm_key_secret",
		"llm_model": "custom-model", "director_enabled": false, "whisper_enabled": "false",
		"llm_enabled": 0, "tts_provider": "OPENAI", "tts_url": "http://127.0.0.1:9000/",
		"tts_api_key": "tts_key_secret", "tts_model": "tts-model-x", "tts_timeout_sec": 7,
		"director_interval_sec": 15, "unknown_key": "ignored_value",
	}
	var saved: Variant = ai.call("save_settings", patch)
	_check(saved is bool and (saved as bool), "save_settings returns true")
	_check(probe.count == 1, "save_settings emits settings_changed once", "count=%d" % probe.count)
	_check(FileAccess.file_exists(SETTINGS_PATH), "host_settings.cfg written")
	var after: Dictionary = ai.call("get_settings") as Dictionary
	_check(str(after.get("cloudflare_account_id", "")) == "acc_123" and str(after.get("llm_endpoint_url", "")) == "https://llm.example.test/v1", "saved string values persisted")
	_check(bool(after.get("director_enabled", true)) == false and bool(after.get("whisper_enabled", true)) == false and bool(after.get("llm_enabled", true)) == false, "saved bool coercion (string/int)")
	_check(str(after.get("tts_provider", "")) == "openai", "tts_provider lowercased/validated")
	_check(str(after.get("tts_url", "")) == "http://127.0.0.1:9000", "tts_url trailing slash trimmed")
	_check(is_equal_approx(float(after.get("tts_timeout_sec", 0.0)), 7.0) and is_equal_approx(float(after.get("director_interval_sec", 0.0)), 15.0), "numeric settings persisted")
	_check(not after.has("unknown_key"), "unknown patch key not stored")
	_check(bool(ai.call("is_whisper_configured")) == true and bool(ai.call("is_llm_configured")) == true, "configured helpers true after credentials saved")
	var raw_cfg: String = FileAccess.get_file_as_string(SETTINGS_PATH)
	_check(raw_cfg.find("cf_tok_secret") != -1 and raw_cfg.find("ignored_value") == -1, "cfg stores known values only")

	# Partial patch keeps other values.
	var partial_ok: Variant = ai.call("save_settings", {"director_interval_sec": 30.0})
	_check(partial_ok is bool and (partial_ok as bool), "partial save_settings ok")
	var after_partial: Dictionary = ai.call("get_settings") as Dictionary
	_check(is_equal_approx(float(after_partial.get("director_interval_sec", 0.0)), 30.0) and str(after_partial.get("cloudflare_account_id", "")) == "acc_123", "partial patch merges and keeps existing values")

	# Clamp on save.
	ai.call("save_settings", {"director_interval_sec": 9999.0, "tts_timeout_sec": -5.0})
	var after_clamp: Dictionary = ai.call("get_settings") as Dictionary
	_check(is_equal_approx(float(after_clamp.get("director_interval_sec", 0.0)), 180.0) and is_equal_approx(float(after_clamp.get("tts_timeout_sec", 0.0)), 12.0), "out-of-range values clamped / defaulted on save")

	# Reload from disk.
	var fresh_load: Dictionary = ai.call("load_settings") as Dictionary
	_check(str(fresh_load.get("llm_model", "")) == "custom-model" and bool(fresh_load.get("director_enabled", true)) == false, "load_settings reloads persisted values")

	# Corrupt config → defaults, no crash, no overwrite until next save.
	var cf: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if cf != null:
		cf.store_string("[host_ai\nbroken === [[[ not a config")
		cf.close()
	var corrupt_load: Dictionary = ai.call("load_settings") as Dictionary
	_check(str(corrupt_load.get("tts_url", "")) == "http://127.0.0.1:8000" and str(corrupt_load.get("cloudflare_api_token", "x")) == "", "corrupt cfg → defaults without crash")
	_check(str(FileAccess.get_file_as_string(SETTINGS_PATH)).find("broken") != -1, "corrupt cfg not silently overwritten by load")

	# Reset.
	var count_before_reset: int = probe.count
	ai.call("reset_settings")
	_check(probe.count == count_before_reset + 1, "reset_settings emits settings_changed")
	var after_reset: Dictionary = ai.call("get_settings") as Dictionary
	_check(str(after_reset.get("tts_url", "")) == "http://127.0.0.1:8000" and str(after_reset.get("cloudflare_account_id", "x")) == "" and bool(after_reset.get("director_enabled", false)) == true, "reset_settings restores defaults")
	_check(bool(ai.call("is_whisper_configured")) == false and bool(ai.call("is_llm_configured")) == false, "reset settings not configured")
	var cfg_after_reset: ConfigFile = ConfigFile.new()
	_check(cfg_after_reset.load(SETTINGS_PATH) == OK, "reset persists a valid cfg file")
	if ai.is_connected("settings_changed", sig_cb):
		ai.disconnect("settings_changed", sig_cb)

	# Restore the pre-test file (or remove it) and reload memory state.
	if had_file:
		var rf: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
		if rf != null:
			rf.store_string(backup)
			rf.close()
	else:
		if FileAccess.file_exists(SETTINGS_PATH):
			DirAccess.remove_absolute(abs_path)
	ai.call("load_settings")
	_suite_markers += 1


# ===========================================================================
# VoicePool local store / pending harvest
# ===========================================================================

func _test_voice_pool() -> void:
	var vp: Node = _get_or_make_autoload("VoicePool", "res://scripts/autoload/voice_pool_manager.gd")
	_check(vp != null, "VoicePool available")
	if vp == null:
		return
	var test_uuid: String = "tvp_%d" % (int(Time.get_ticks_usec()) & 0x7fffffff)
	var prev_override: Variant = vp.get("_local_uuid_override")
	vp.set("_local_uuid_override", test_uuid)
	_check(vp.call("get_local_uuid") == test_uuid, "get_local_uuid honours override/roster uuid")

	var clip_added_probe: Probe = Probe.new()
	var transcribed_probe: Probe = Probe.new()
	var harvest_probe: Probe = Probe.new()
	vp.connect("clip_added", Callable(clip_added_probe, "on_sig"))
	vp.connect("clip_transcribed", Callable(transcribed_probe, "on_sig"))
	vp.connect("harvest_progress", Callable(harvest_probe, "on_sig"))

	# Make sure pending state for the test uuid starts empty.
	vp.call("_ensure_pending_loaded")
	_check(int(vp.call("get_pending_count")) == 0, "fresh test uuid has empty pending queue")
	_check(not bool(vp.call("is_host")) or _net_is_host(), "VoicePool.is_host mirrors NetworkManager.is_host")

	# --- add_local_clip (immediate, offline local-only) --------------------------------
	var samples: PackedFloat32Array = _make_samples(0.5)
	var meta: Dictionary = vp.call("add_local_clip", samples, {}, "immediate") as Dictionary
	_check(not meta.is_empty(), "add_local_clip returns clip meta")
	if meta.is_empty():
		_cleanup_voice_pool(vp, test_uuid, prev_override)
		return
	var clip_id: String = str(meta.get("clip_id", ""))
	_check(clip_id.begins_with("c_") and clip_id.length() <= 64, "generated clip id safe (c_<unixms>_<rand>)", clip_id)
	for key in ["clip_id", "uuid", "file", "text", "segments", "duration", "source", "purpose", "created_at", "transcribed"]:
		_check(meta.has(key), "clip meta has key '%s'" % key)
	_check(str(meta.get("file", "")) == clip_id + ".wav", "meta.file is <clip_id>.wav")
	_check(str(meta.get("uuid", "")) == test_uuid, "meta.uuid is speaker uuid")
	_check(str(meta.get("purpose", "")) == "manual" and str(meta.get("source", "")) == "recorded", "default purpose/source for add_local_clip")
	_check(bool(meta.get("transcribed", true)) == false and (meta.get("segments", null) as Array).is_empty(), "untranscribed clip has empty segments")
	_check(is_equal_approx(float(meta.get("duration", 0.0)), 0.5), "duration derived from samples", str(meta.get("duration", null)))
	var path: String = str(vp.call("get_clip_path", clip_id))
	_check(path == "user://voice_pool/%s/%s.wav" % [test_uuid, clip_id], "clip path under sanitized uuid dir", path)
	_check(FileAccess.file_exists(path), "clip WAV written to disk")
	var bytes: PackedByteArray = vp.call("get_clip_bytes", clip_id) as PackedByteArray
	_check(bytes.size() == 44 + samples.size() * 2, "get_clip_bytes size matches canonical WAV", "size=%d" % bytes.size())
	_check(bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WAVE", "stored WAV has RIFF/WAVE header")
	_check(clip_added_probe.count == 1, "clip_added emitted once for local clip")
	var meta_again: Dictionary = vp.call("get_clip_meta", clip_id) as Dictionary
	_check(str(meta_again.get("clip_id", "")) == clip_id, "get_clip_meta returns stored clip")
	_check((vp.call("get_clips_for_uuid", test_uuid) as Array).size() == 1, "get_clips_for_uuid lists clip")
	_check((vp.call("get_all_clips") as Array).size() >= 1, "get_all_clips includes clip")
	var manifests: Dictionary = vp.call("get_manifests") as Dictionary
	_check(manifests.has(test_uuid), "get_manifests contains uuid manifest")
	var decoded_samples: PackedFloat32Array = vp.call("get_clip_samples", clip_id) as PackedFloat32Array
	_check(decoded_samples.size() == samples.size(), "get_clip_samples decodes stored WAV", "len=%d" % decoded_samples.size())
	_check((vp.call("get_clip_samples", clip_id) as PackedFloat32Array).size() == samples.size(), "get_clip_samples second call (cached) works")
	_check((vp.call("get_clip_samples", "../bad") as PackedFloat32Array).is_empty(), "get_clip_samples rejects invalid id")
	_check(str(vp.call("get_clip_path", "../evil")) == "" and (vp.call("get_clip_meta", "../evil") as Dictionary).is_empty(), "path/meta lookups reject traversal ids")
	_check((vp.call("get_clip_bytes", "c_does_not_exist") as PackedByteArray).is_empty(), "missing clip bytes empty")

	# Mutating returned copies must not corrupt the store.
	var meta_copy: Dictionary = vp.call("get_clip_meta", clip_id) as Dictionary
	meta_copy["purpose"] = "hacked"
	_check(str((vp.call("get_clip_meta", clip_id) as Dictionary).get("purpose", "")) == "manual", "get_clip_meta returns a copy")

	# --- manifest.json on disk + reload in a second instance ---------------------------
	var manifest_path: String = "user://voice_pool/%s/manifest.json" % test_uuid
	_check(FileAccess.file_exists(manifest_path), "manifest.json written")
	var on_disk_v: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if on_disk_v is Dictionary:
		var on_disk: Dictionary = on_disk_v as Dictionary
		_check(str(on_disk.get("uuid", "")) == test_uuid, "manifest.json uuid on disk")
		var on_disk_clips: Array = on_disk.get("clips", []) as Array
		_check(on_disk_clips.size() == 1 and str((on_disk_clips[0] as Dictionary).get("clip_id", "")) == clip_id, "manifest.json lists clip on disk")
	else:
		_check(false, "manifest.json parses as JSON object")

	var second_res: Resource = load("res://scripts/autoload/voice_pool_manager.gd")
	if second_res is Script:
		var second: Node = (second_res as Script).new() as Node
		second.name = "_Test_VoicePoolReload"
		second.set("_local_uuid_override", test_uuid)
		root.add_child(second)
		# In standalone `-s` mode root is not "ready" during _initialize, so _ready() has not
		# fired on freshly added children yet; invoke the disk loader explicitly.
		second.call("_load_manifests_from_disk")
		var reloaded: Dictionary = second.call("get_clip_meta", clip_id) as Dictionary
		_check(str(reloaded.get("clip_id", "")) == clip_id and str(reloaded.get("uuid", "")) == test_uuid, "fresh VoicePool instance loads persisted manifest from disk")
		var reloaded_decoded: Array = second.call("get_decoded_clips_for_uuid", test_uuid) as Array
		_check(reloaded_decoded.size() == 1, "reloaded pool exposes decoded clips for uuid")
		if reloaded_decoded.size() == 1:
			var rd: Dictionary = reloaded_decoded[0] as Dictionary
			_check(rd.has("clip_id") and rd.has("samples") and rd.has("sample_rate") and rd.has("text") and rd.has("segments"), "decoded clip schema {clip_id,samples,sample_rate,text,segments}")
			_check(int(rd.get("sample_rate", 0)) == 16000, "decoded clip sample_rate 16000")
		root.remove_child(second)
		second.free()

	# --- register_calibration_clip -----------------------------------------------------
	var cal: Dictionary = vp.call("register_calibration_clip", _make_samples(0.5, 180.0)) as Dictionary
	_check(not cal.is_empty() and str(cal.get("purpose", "")) == "calibration" and str(cal.get("source", "")) == "calibration", "register_calibration_clip sets purpose/source calibration")
	var cal_id: String = str(cal.get("clip_id", ""))
	_check(FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [test_uuid, cal_id]), "calibration clip saved under uuid dir")

	# --- meta sanitization / hostile metadata ------------------------------------------
	var hostile: Dictionary = vp.call("add_local_clip", _make_samples(0.2), {
		"purpose": "../../evil", "source": "nope", "clip_id": "../bad id/../x", "created_at": "not-a-number", "text": 12345, "duration": "NaN",
	}, "immediate") as Dictionary
	_check(not hostile.is_empty(), "hostile meta still yields a sanitized clip")
	if not hostile.is_empty():
		var h_id: String = str(hostile.get("clip_id", ""))
		_check(h_id.begins_with("c_") and h_id.find("/") == -1 and h_id.find(".") == -1, "hostile clip_id replaced with safe generated id", h_id)
		_check(str(hostile.get("purpose", "")) == "manual" and str(hostile.get("source", "")) == "recorded", "invalid purpose/source fall back to safe defaults")
		_check(str(hostile.get("text", "")) == "" and bool(hostile.get("transcribed", true)) == false, "non-string text ignored")
		_check(int(hostile.get("created_at", 0)) > 0 and is_equal_approx(float(hostile.get("duration", 0.0)), 0.2), "invalid created_at/duration sanitized")
		var h_path: String = str(vp.call("get_clip_path", h_id))
		_check(h_path.begins_with("user://voice_pool/%s/" % test_uuid) and not h_path.contains(".."), "sanitized clip path stays inside uuid dir", h_path)

	# --- host_add_generated_clip (offline host fallback) -------------------------------
	var gen_text: String = "hello there friend"
	var gen: Dictionary = vp.call("host_add_generated_clip", _make_samples(0.6, 260.0), {
		"uuid": test_uuid, "text": gen_text, "source": "spliced", "purpose": "generated", "transcribed": true,
	}) as Dictionary
	_check(not gen.is_empty(), "host_add_generated_clip works offline")
	var gen_id: String = str(gen.get("clip_id", ""))
	_check(str(gen.get("source", "")) == "spliced" and str(gen.get("purpose", "")) == "generated", "generated clip keeps source/purpose")
	_check(bool(gen.get("transcribed", true)) == true, "generated clip transcribed true")
	var gen_segs: Array = gen.get("segments", []) as Array
	_check(gen_segs.size() == 3, "generated clip gets synthetic segments when missing", "n=%d" % gen_segs.size())
	if gen_segs.size() == 3:
		var gs_last: Dictionary = gen_segs[2] as Dictionary
		_check(is_equal_approx(float(gs_last.get("end", -1.0)), float(gen.get("duration", 0.0))), "synthetic segments span generated duration")
	var gen_bad: Dictionary = vp.call("host_add_generated_clip", PackedFloat32Array(), {"uuid": test_uuid}) as Dictionary
	_check(gen_bad.is_empty(), "host_add_generated_clip rejects empty samples")
	var gen_default: Dictionary = vp.call("host_add_generated_clip", _make_samples(0.2), {"text": ""}) as Dictionary
	_check(not gen_default.is_empty() and str(gen_default.get("source", "")) == "generated" and str(gen_default.get("purpose", "")) == "generated" and str(gen_default.get("uuid", "")) == test_uuid, "generated clip defaults source/purpose/uuid")

	# Text-bearing clip + AudioSplicer integration against the real decoded pool.
	var line_clip: Dictionary = vp.call("add_local_clip", _make_samples(0.8, 200.0), {
		"text": "Help me, I found the power cells!", "purpose": "manual",
	}, "immediate") as Dictionary
	_check(not line_clip.is_empty() and bool(line_clip.get("transcribed", false)) == true, "clip with text is marked transcribed")
	var line_segs: Array = line_clip.get("segments", []) as Array
	_check(line_segs.size() == 7, "clip text without segments gets synthetic segments (7 words)", "n=%d" % line_segs.size())
	var decoded_list: Array = vp.call("get_decoded_clips_for_uuid", test_uuid) as Array
	_check(decoded_list.size() >= 5, "get_decoded_clips_for_uuid returns all decoded clips", "n=%d" % decoded_list.size())
	var line_id: String = str(line_clip.get("clip_id", ""))
	var full_comp: Dictionary = AudioSplicer.compose("help me i found the power cells", decoded_list)
	_check(bool(full_comp.get("ok", false)) and str(full_comp.get("full_clip_id", "")) == line_id, "AudioSplicer reuses clip from VoicePool decoded clips")
	var spliced_comp: Dictionary = AudioSplicer.compose("help me friend", decoded_list)
	_check(bool(spliced_comp.get("ok", false)) and str(spliced_comp.get("full_clip_id", "")) == "", "AudioSplicer splices words across pool clips ('help me' + 'friend' from generated clip)")

	# --- apply_transcript --------------------------------------------------------------
	var before_count: int = transcribed_probe.count
	vp.call("apply_transcript", cal_id, "should be ignored offline", [])
	if not _net_is_host():
		_check(transcribed_probe.count == before_count and str((vp.call("get_clip_meta", cal_id) as Dictionary).get("text", "")) == "", "apply_transcript is host-only")
	var applied_ok: bool = bool(vp.call("_apply_transcript_local", cal_id, "  Calibration phrase here  ", [], false))
	_check(applied_ok, "_apply_transcript_local updates clip")
	var cal_after: Dictionary = vp.call("get_clip_meta", cal_id) as Dictionary
	_check(str(cal_after.get("text", "")) == "Calibration phrase here", "transcript text stored trimmed")
	_check(bool(cal_after.get("transcribed", false)) == true, "apply transcript marks transcribed")
	var cal_segs: Array = cal_after.get("segments", []) as Array
	_check(cal_segs.size() == 3, "transcript without segments gets synthetic segments", "n=%d" % cal_segs.size())
	_check(transcribed_probe.count == before_count + 1, "clip_transcribed emitted")
	_check(str(FileAccess.get_file_as_string(manifest_path)).find("Calibration phrase here") != -1, "transcript persisted to manifest.json")
	var explicit_segs: Array = [{"start": 0.0, "end": 0.3, "text": "hello"}, {"start": 0.3, "end": 0.5, "text": "world"}]
	vp.call("_apply_transcript_local", gen_id, "hello world", explicit_segs, false)
	var gen_after: Dictionary = vp.call("get_clip_meta", gen_id) as Dictionary
	var gen_after_segs: Array = gen_after.get("segments", []) as Array
	_check(gen_after_segs.size() == 2 and is_equal_approx(float((gen_after_segs[0] as Dictionary).get("end", 0.0)), 0.3), "explicit transcript segments normalized & stored")
	_check(bool(vp.call("_apply_transcript_local", "no_such_clip", "x", [], false)) == false, "apply transcript on unknown clip is harmless")

	# Transcripts + generated/spliced clips survive a manifest reload from disk ("restart").
	vp.call("_load_manifests_from_disk")
	var cal_reloaded: Dictionary = vp.call("get_clip_meta", cal_id) as Dictionary
	_check(str(cal_reloaded.get("text", "")) == "Calibration phrase here" and bool(cal_reloaded.get("transcribed", false)) and (cal_reloaded.get("segments", []) as Array).size() == 3, "transcript + segments survive manifest reload from disk")
	var gen_reloaded: Dictionary = vp.call("get_clip_meta", gen_id) as Dictionary
	_check(str(gen_reloaded.get("source", "")) == "spliced" and bool(gen_reloaded.get("transcribed", false)) and str(gen_reloaded.get("text", "")) == "hello world", "generated/spliced clip metadata survives manifest reload")
	_check(FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [test_uuid, gen_id]) and (vp.call("get_clip_samples", gen_id) as PackedFloat32Array).size() == 9600, "generated clip WAV still decodes after reload")
	_check((vp.call("get_decoded_clips_for_uuid", test_uuid) as Array).size() >= 5, "decoded clips for uuid rebuilt after reload")

	# --- pending harvest ---------------------------------------------------------------
	var pend1: Dictionary = vp.call("stage_harvest_clip", _make_samples(0.4, 210.0), {"radio": true}) as Dictionary
	var pend2: Dictionary = vp.call("stage_harvest_clip", _make_samples(0.3, 240.0), {}) as Dictionary
	var pend3: Dictionary = vp.call("add_local_clip", _make_samples(0.2, 270.0), {}, "harvest") as Dictionary
	_check(not pend1.is_empty() and str(pend1.get("purpose", "")) == "harvest", "stage_harvest_clip returns harvest meta")
	_check(int(vp.call("get_pending_count")) == 3, "staged harvest clips counted in pending queue", "count=%d" % int(vp.call("get_pending_count")))
	var p1_id: String = str(pend1.get("clip_id", ""))
	_check((vp.call("get_clip_meta", p1_id) as Dictionary).is_empty(), "pending harvest clip not in manifest yet")
	var pending_wav: String = "user://voice_pool/%s/pending/%s.wav" % [test_uuid, p1_id]
	_check(FileAccess.file_exists(pending_wav), "pending harvest WAV saved under pending/")
	_check(FileAccess.file_exists("user://voice_pool/%s/pending/index.json" % test_uuid), "pending/index.json written")
	_check(not (pend3.is_empty()) and int(vp.call("get_pending_count")) == 3, "add_local_clip mode 'harvest' queues pending")
	var manifest_before_flush: Dictionary = vp.call("get_manifests") as Dictionary
	var clips_before_flush: int = ((manifest_before_flush.get(test_uuid, {}) as Dictionary).get("clips", []) as Array).size()

	var flushed_v: Variant = vp.call("flush_pending_harvest")
	var flushed: int = int(flushed_v) if (flushed_v is int or flushed_v is float) else -1
	_check(flushed == 3, "flush_pending_harvest promotes all offline pending clips", "flushed=%d" % flushed)
	_check(int(vp.call("get_pending_count")) == 0, "pending queue empty after flush")
	_check(harvest_probe.count == 3, "harvest_progress emitted per flushed clip", "count=%d" % harvest_probe.count)
	if harvest_probe.count > 0:
		_check(int(harvest_probe.last_args[0]) == 3 and int(harvest_probe.last_args[1]) == 3, "harvest_progress done/total args", str(harvest_probe.last_args))
	_check(not FileAccess.file_exists(pending_wav), "pending WAV removed after flush")
	var p1_after: Dictionary = vp.call("get_clip_meta", p1_id) as Dictionary
	_check(str(p1_after.get("purpose", "")) == "harvest" and bool(p1_after.get("transcribed", true)) == false and str(p1_after.get("text", "")) == "", "flushed harvest clip lands untranscribed in pool")
	_check(FileAccess.file_exists(str(vp.call("get_clip_path", p1_id))), "flushed harvest WAV in uuid directory")
	_check(((vp.call("get_manifests") as Dictionary).get(test_uuid, {}) as Dictionary).get("clips", []).size() == clips_before_flush + 3, "flushed harvest clips added to manifest")
	_check(int(vp.call("flush_pending_harvest")) == 0, "flush with empty pending returns 0")
	# begin_airlock_harvest is safe offline and flushes staged clips.
	var pend4: Dictionary = vp.call("stage_harvest_clip", _make_samples(0.2), {}) as Dictionary
	_check(not pend4.is_empty() and int(vp.call("get_pending_count")) == 1, "staged one more clip before airlock")
	vp.call("begin_airlock_harvest")
	_check(int(vp.call("get_pending_count")) == 0 and not (vp.call("get_clip_meta", str(pend4.get("clip_id", ""))) as Dictionary).is_empty(), "begin_airlock_harvest flushes pending offline")

	# Garbage harvest inputs are harmless.
	var empty_stage: Dictionary = vp.call("stage_harvest_clip", PackedFloat32Array(), {}) as Dictionary
	_check(empty_stage.is_empty() and int(vp.call("get_pending_count")) == 0, "stage_harvest_clip rejects empty samples")

	# begin_airlock_harvest is idempotent when nothing is pending (GameSession may call it on re-entry).
	var hp_before_second: int = harvest_probe.count
	var clips_before_second: int = (vp.call("get_clips_for_uuid", test_uuid) as Array).size()
	vp.call("begin_airlock_harvest")
	_check(int(vp.call("get_pending_count")) == 0 and harvest_probe.count == hp_before_second and (vp.call("get_clips_for_uuid", test_uuid) as Array).size() == clips_before_second, "second begin_airlock_harvest with empty pending is a no-op")

	# Pending harvest survives a reload from disk (pending/index.json + pending/<clip_id>.wav).
	var reload_a: Dictionary = vp.call("stage_harvest_clip", _make_samples(0.25, 170.0), {"radio": false}) as Dictionary
	var reload_b: Dictionary = vp.call("add_local_clip", _make_samples(0.35, 190.0), {}, "harvest") as Dictionary
	var reload_a_id: String = str(reload_a.get("clip_id", ""))
	var reload_b_id: String = str(reload_b.get("clip_id", ""))
	_check(reload_a_id != "" and reload_b_id != "" and reload_a_id != reload_b_id and int(vp.call("get_pending_count")) == 2, "two harvest clips staged for restart test")
	var pend_dict: Dictionary = vp.get("_pending") as Dictionary
	pend_dict.clear()
	vp.set("_pending_uuid", "__simulated_restart__")
	_check(int(vp.call("get_pending_count")) == 2, "pending queue reloads from pending/index.json after simulated restart", str(int(vp.call("get_pending_count"))))
	_check(FileAccess.file_exists("user://voice_pool/%s/pending/%s.wav" % [test_uuid, reload_a_id]) and FileAccess.file_exists("user://voice_pool/%s/pending/%s.wav" % [test_uuid, reload_b_id]), "pending WAVs remain under pending/ before reload flush")
	_check((vp.call("get_clip_meta", reload_a_id) as Dictionary).is_empty() and (vp.call("get_clip_meta", reload_b_id) as Dictionary).is_empty(), "reloaded pending clips still absent from manifest")
	var hp_before_reload_flush: int = harvest_probe.count
	vp.call("begin_airlock_harvest")
	var reload_flush_ok: bool = int(vp.call("get_pending_count")) == 0 and harvest_probe.count == hp_before_reload_flush + 2
	_check(reload_flush_ok, "reloaded pending clips flushed by begin_airlock_harvest", "progress_calls=%d" % (harvest_probe.count - hp_before_reload_flush))
	var last_hp: Array = harvest_probe.last_args
	_check(int(last_hp[0]) == 2 and int(last_hp[1]) == 2, "reload flush reports harvest_progress 2 of 2", str(last_hp))
	var reload_a_after: Dictionary = vp.call("get_clip_meta", reload_a_id) as Dictionary
	var reload_b_after: Dictionary = vp.call("get_clip_meta", reload_b_id) as Dictionary
	_check(str(reload_a_after.get("purpose", "")) == "harvest" and str(reload_b_after.get("purpose", "")) == "harvest" and FileAccess.file_exists(str(vp.call("get_clip_path", reload_a_id))) and FileAccess.file_exists(str(vp.call("get_clip_path", reload_b_id))), "reloaded pending clips promoted to manifest + uuid dir WAVs")
	_check(not FileAccess.file_exists("user://voice_pool/%s/pending/%s.wav" % [test_uuid, reload_a_id]) and not FileAccess.file_exists("user://voice_pool/%s/pending/%s.wav" % [test_uuid, reload_b_id]), "reloaded pending WAVs removed from pending/ after flush")

	# --- harvest staging ignores stray purpose/source; meta may omit purpose/uuid ----------
	var hp_before_stray: int = harvest_probe.count
	var stray_harvest: Dictionary = vp.call("add_local_clip", _make_samples(0.2, 150.0), {"purpose": "live", "source": "spliced", "radio": true, "speaker_name": "X"}, "harvest") as Dictionary
	_check(not stray_harvest.is_empty() and str(stray_harvest.get("purpose", "")) == "harvest" and str(stray_harvest.get("source", "")) == "recorded" and str(stray_harvest.get("uuid", "")) == test_uuid, "add_local_clip(...,'harvest') forces purpose harvest/source recorded, ignores stray purpose/source", str(stray_harvest.get("purpose", "")))
	_check(not stray_harvest.has("radio") and not stray_harvest.has("speaker_name"), "staged harvest meta has no runtime keys")
	var stray_stage: Dictionary = vp.call("stage_harvest_clip", _make_samples(0.15, 160.0), {"speaker_name": "X", "position": Vector3(1, 2, 3), "radio": false}) as Dictionary
	_check(not stray_stage.is_empty() and str(stray_stage.get("purpose", "")) == "harvest" and str(stray_stage.get("uuid", "")) == test_uuid and not stray_stage.has("position"), "stage_harvest_clip works without purpose/uuid meta and strips runtime keys")
	_check(int(vp.call("get_pending_count")) == 2, "two special harvest clips pending", str(int(vp.call("get_pending_count"))))
	vp.call("begin_airlock_harvest")
	var stray_meta: Dictionary = vp.call("get_clip_meta", str(stray_harvest.get("clip_id", ""))) as Dictionary
	_check(int(vp.call("get_pending_count")) == 0 and str(stray_meta.get("purpose", "")) == "harvest" and str(stray_meta.get("source", "")) == "recorded" and harvest_probe.count == hp_before_stray + 2, "stray-purpose harvest clip promotes as harvest (not live/calibration)", str(stray_meta.get("purpose", "")))
	# Oversized input is rejected before encoding / storing (1 MB cap on the canonical WAV).
	var big_samples: PackedFloat32Array = PackedFloat32Array()
	big_samples.resize(500001)  # 44 + 2 * 500001 = 1,000,046 bytes > 1,000,000 cap
	var big_clip: Dictionary = vp.call("add_local_clip", big_samples, {}, "immediate") as Dictionary
	var big_gen: Dictionary = vp.call("host_add_generated_clip", big_samples, {}) as Dictionary
	var big_harvest: Dictionary = vp.call("stage_harvest_clip", big_samples, {}) as Dictionary
	_check(big_clip.is_empty() and big_gen.is_empty() and big_harvest.is_empty() and int(vp.call("get_pending_count")) == 0, "clips over 1 MB cap rejected before encoding (immediate/generated/harvest)")

	# --- submit_live_snippet (offline local-only) --------------------------------------
	var live_wav: PackedByteArray = _make_wav_bytes(0.3)
	var clips_before_live: int = (vp.call("get_clips_for_uuid", test_uuid) as Array).size()
	# Exact VoiceService meta shape (§5.2): {speaker_uuid, speaker_name, radio, position, purpose}
	var live_meta_in: Dictionary = {"speaker_uuid": "other_speaker_uuid", "speaker_name": "Dana", "radio": true, "position": Vector3(1.5, 2.0, 3.0), "purpose": "live"}
	vp.call("submit_live_snippet", live_wav, live_meta_in)
	var clips_after_live: Array = vp.call("get_clips_for_uuid", test_uuid) as Array
	_check(clips_after_live.size() == clips_before_live + 1, "submit_live_snippet accepts VoiceService meta shape and adds live clip offline")
	var live_meta: Dictionary = {}
	for c_v in clips_after_live:
		if c_v is Dictionary and str((c_v as Dictionary).get("purpose", "")) == "live":
			live_meta = c_v as Dictionary
			break
	_check(not live_meta.is_empty() and str(live_meta.get("source", "")) == "recorded" and str(live_meta.get("uuid", "")) == test_uuid, "live clip stored with purpose live/source recorded/local uuid")
	_check(not live_meta.is_empty() and is_equal_approx(float(live_meta.get("duration", 0.0)), 0.3), "live clip duration derived from WAV")
	_check((vp.call("get_clip_samples", str(live_meta.get("clip_id", ""))) as PackedFloat32Array).size() == 4800, "live clip decodes to 16k mono samples")
	var live_runtime_leaked: bool = false
	for runtime_key in ["radio", "position", "speaker_name", "speaker_uuid"]:
		if live_meta.has(runtime_key):
			live_runtime_leaked = true
	_check(not live_meta.is_empty() and not live_runtime_leaked, "persisted live clip meta strips runtime gating keys", str(live_meta.keys()))
	var rt_meta: Dictionary = vp.call("_runtime_live_meta", live_meta_in) as Dictionary
	var rt_pos_v: Variant = rt_meta.get("position", null)
	_check(bool(rt_meta.get("radio", false)) == true and rt_pos_v is Vector3 and (rt_pos_v as Vector3).is_equal_approx(Vector3(1.5, 2.0, 3.0)), "_runtime_live_meta carries radio + Vector3 position")
	_check(str(rt_meta.get("speaker_name", "")) == "Dana" and str(rt_meta.get("speaker_uuid", "")) == "other_speaker_uuid" and str(rt_meta.get("purpose", "")) == "live", "_runtime_live_meta carries speaker_name/speaker_uuid/purpose")
	# Sanitized upload meta (what the host keeps from a client's `_upload_begin` meta).
	var dirty_upload_meta: Dictionary = {
		"clip_id": "c_evil", "uuid": "evil_uuid", "file": "../../evil.wav", "text": "injected transcript",
		"segments": [{"start": 0.0, "end": 1.0, "text": "fake"}], "transcribed": true, "created_at": 1,
		"radio": 1, "position": Vector3(1.0, 2.0, 3.0), "speaker_name": "N".repeat(200),
		"speaker_uuid": "speaker_" + "x".repeat(100), "source": "spliced", "extra": "drop me",
	}
	var clean_upload: Dictionary = vp.call("_sanitize_upload_meta", dirty_upload_meta) as Dictionary
	var dropped_all: bool = true
	for forbidden in ["clip_id", "uuid", "file", "text", "segments", "transcribed", "created_at", "extra"]:
		if clean_upload.has(forbidden):
			dropped_all = false
	_check(dropped_all, "upload meta sanitizer drops client ids/paths/text/transcript fields", str(clean_upload.keys()))
	_check(bool(clean_upload.get("radio", false)) == true and clean_upload.get("position", null) is Vector3 and str(clean_upload.get("source", "")) == "spliced", "upload meta sanitizer keeps bounded radio/position/source")
	_check(str(clean_upload.get("speaker_name", "")).length() == 64 and str(clean_upload.get("speaker_uuid", "")).length() == 64, "upload meta sanitizer truncates long speaker fields to 64 chars")
	vp.call("submit_live_snippet", PackedByteArray([1, 2, 3]), {"radio": true})
	vp.call("submit_live_snippet", PackedByteArray(), {})
	_check((vp.call("get_clips_for_uuid", test_uuid) as Array).size() == clips_after_live.size(), "malformed live snippets ignored")

	# --- unknown ids / bad manifest handling -------------------------------------------
	_check((vp.call("get_clips_for_uuid", "../evil") as Array).is_empty(), "get_clips_for_uuid rejects unsafe uuid")
	_check((vp.call("_normalize_manifest_snapshot", {"../evil": {"uuid": "../evil", "clips": []}}) as Dictionary).is_empty(), "manifest snapshot rejects unsafe uuid keys")
	var dirty_snap: Dictionary = vp.call("_normalize_manifest_snapshot", {
		"good_uuid": {"uuid": "good_uuid", "clips": [
			{"clip_id": "../evil", "text": "x"},
			{"clip_id": "ok_clip", "uuid": "good_uuid", "file": "../../etc/passwd", "text": " hi ", "segments": [{"start": -5, "end": 999, "text": "hi"}], "duration": 1.0, "source": "nope", "purpose": "nope", "transcribed": "yes", "extra": "dropped"},
			{"clip_id": "ok_clip", "text": "duplicate"},
		]},
		"bad key!": {"uuid": "bad key!", "clips": []},
	}) as Dictionary
	_check(dirty_snap.size() == 1 and dirty_snap.has("good_uuid"), "manifest snapshot keeps only valid uuids")
	if dirty_snap.has("good_uuid"):
		var m_good: Dictionary = dirty_snap["good_uuid"] as Dictionary
		var c_good: Array = m_good.get("clips", []) as Array
		_check(c_good.size() == 1, "manifest snapshot drops invalid/duplicate clips")
		if c_good.size() == 1:
			var cg: Dictionary = c_good[0] as Dictionary
			_check(str(cg.get("file", "")) == "ok_clip.wav" and not cg.has("extra"), "manifest snapshot rewrites file name / drops unknown keys")
			_check(str(cg.get("text", "")) == "hi" and str(cg.get("source", "")) == "recorded" and str(cg.get("purpose", "")) == "manual", "manifest snapshot sanitizes text/source/purpose")
			var cg_segs: Array = cg.get("segments", []) as Array
			_check(cg_segs.size() == 1, "manifest snapshot returns segments array")
			if cg_segs.size() == 1:
				var sg: Dictionary = cg_segs[0] as Dictionary
				_check(float(sg.get("start", -1.0)) >= 0.0 and float(sg.get("end", 0.0)) <= 1.0, "manifest segment times clamped to duration")
			_check(bool(cg.get("transcribed", false)) == true, "text-bearing clip normalized to transcribed=true")

	# --- transfer TTL, expired outbox, connection_closed cleanup, debug stats -------------
	var now_s: float = float(Time.get_ticks_msec()) / 1000.0
	var uploads_ref: Dictionary = vp.get("_uploads") as Dictionary
	var downloads_ref: Dictionary = vp.get("_downloads") as Dictionary
	var outbox_ref: Dictionary = vp.get("_outbox") as Dictionary
	uploads_ref["ul_old"] = {"peer_id": 2, "created": now_s - 120.0, "data": PackedByteArray(), "total_bytes": 100}
	uploads_ref["ul_new"] = {"peer_id": 2, "created": now_s, "data": PackedByteArray(), "total_bytes": 100}
	downloads_ref["dl_old"] = {"created": now_s - 120.0, "data": PackedByteArray(), "total_bytes": 100, "meta": {}}
	downloads_ref["dl_new"] = {"created": now_s, "data": PackedByteArray(), "total_bytes": 100, "meta": {}}
	vp.call("_prune_transfers")
	_check(not uploads_ref.has("ul_old") and uploads_ref.has("ul_new") and not downloads_ref.has("dl_old") and downloads_ref.has("dl_new"), "transfer TTL prune drops stale uploads/downloads only", "%s / %s" % [str(uploads_ref.keys()), str(downloads_ref.keys())])
	outbox_ref["c_expired"] = {"clip": {}, "expires": now_s - 5.0}
	outbox_ref["c_fresh"] = {"clip": {}, "expires": now_s + 30.0}
	vp.call("_prune_outbox")
	_check(not outbox_ref.has("c_expired") and outbox_ref.has("c_fresh"), "expired optimistic outbox entries pruned")
	uploads_ref["ul_x"] = {"peer_id": 2, "created": now_s, "data": PackedByteArray(), "total_bytes": 100}
	downloads_ref["dl_x"] = {"created": now_s, "data": PackedByteArray(), "total_bytes": 100, "meta": {}}
	var reqs_ref: Dictionary = vp.get("_clip_requests") as Dictionary
	reqs_ref["c_some"] = now_s
	vp.call("_on_connection_closed")
	_check(uploads_ref.is_empty() and downloads_ref.is_empty() and outbox_ref.is_empty() and reqs_ref.is_empty(), "connection_closed clears uploads/downloads/outbox/clip requests")
	var stats: Dictionary = vp.call("get_debug_stats") as Dictionary
	_check(stats.has("upload_chunks") and stats.has("download_chunks") and stats.has("max_chunk_bytes") and stats.has("uploads_completed") and stats.has("manifest_syncs_sent"), "get_debug_stats exposes transfer/sync counters")
	_check(int(stats.get("chunk_cap_bytes", 99999)) == mini(GameConfig.RPC_CHUNK_BYTES, 16384) and int(stats.get("chunk_cap_bytes", 99999)) <= 16384, "VoicePool chunk cap <= 16 KB", str(stats.get("chunk_cap_bytes", -1)))

	# --- corrupt manifest on disk is skipped without breaking valid data -------------------
	var corrupt_uuid: String = "bad_manifest_%d" % (int(Time.get_ticks_usec()) & 0xffff)
	var corrupt_dir: String = "user://voice_pool/%s" % corrupt_uuid
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(corrupt_dir))
	var cf: FileAccess = FileAccess.open("%s/manifest.json" % corrupt_dir, FileAccess.WRITE)
	if cf != null:
		cf.store_string("{ this is not valid json !!! ")
		cf.close()
	vp.call("_load_manifests_from_disk")
	var manifests_after_reload: Dictionary = vp.call("get_manifests") as Dictionary
	_check(manifests_after_reload.has(test_uuid) and not manifests_after_reload.has(corrupt_uuid), "corrupt manifest.json skipped on restart; valid manifests still load", str(manifests_after_reload.keys()))
	var reloaded_clip_count: int = 0
	if manifests_after_reload.has(test_uuid):
		reloaded_clip_count = ((manifests_after_reload[test_uuid] as Dictionary).get("clips", []) as Array).size()
	_check(reloaded_clip_count >= 12 and not (vp.call("get_clip_meta", reload_a_id) as Dictionary).is_empty() and FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [test_uuid, reload_a_id]), "manifest reload restores clips + WAV paths", str(reloaded_clip_count))
	_delete_dir_abs(ProjectSettings.globalize_path(corrupt_dir))

	# --- cleanup -----------------------------------------------------------------------
	if vp.is_connected("clip_added", Callable(clip_added_probe, "on_sig")):
		vp.disconnect("clip_added", Callable(clip_added_probe, "on_sig"))
	if vp.is_connected("clip_transcribed", Callable(transcribed_probe, "on_sig")):
		vp.disconnect("clip_transcribed", Callable(transcribed_probe, "on_sig"))
	if vp.is_connected("harvest_progress", Callable(harvest_probe, "on_sig")):
		vp.disconnect("harvest_progress", Callable(harvest_probe, "on_sig"))
	_cleanup_voice_pool(vp, test_uuid, prev_override)
	_suite_markers += 1


func _cleanup_voice_pool(vp: Node, test_uuid: String, prev_override: Variant) -> void:
	_delete_dir_abs(ProjectSettings.globalize_path("user://voice_pool/%s" % test_uuid))
	vp.set("_local_uuid_override", prev_override if prev_override is String else "")
	# Re-read real state from disk so the autoload is not left with stale test data.
	vp.call("_load_manifests_from_disk")
	var cache_v: Variant = vp.get("_decoded_cache")
	if cache_v is Dictionary:
		(cache_v as Dictionary).clear()
	var outbox_v: Variant = vp.get("_outbox")
	if outbox_v is Dictionary:
		(outbox_v as Dictionary).clear()
	vp.set("_pending_uuid", "__reset__")
	vp.call("_ensure_pending_loaded")


func _delete_dir_abs(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var entries: Array = []
	var dir: DirAccess = DirAccess.open(abs_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		entries.append([entry, dir.current_is_dir()])
		entry = dir.get_next()
	dir.list_dir_end()
	for item_v in entries:
		var item: Array = item_v as Array
		var child_abs: String = abs_path.path_join(str(item[0]))
		if bool(item[1]):
			_delete_dir_abs(child_abs)
		else:
			DirAccess.remove_absolute(child_abs)
	DirAccess.remove_absolute(abs_path)


# ===========================================================================
# VoicePool storage retention / orphan cleanup (M5)
# ===========================================================================

func _prune_add(vp: Node, seconds: float, meta: Dictionary) -> Dictionary:
	return vp.call("add_local_clip", _make_samples(seconds, 200.0), meta, "immediate") as Dictionary


func _write_test_file(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path).get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(bytes)
		f.close()


func _reset_prune_store(vp: Node, uuids: Array) -> void:
	(vp.get("_manifests") as Dictionary).clear()
	(vp.get("_clip_index") as Dictionary).clear()
	var dc_v: Variant = vp.get("_decoded_cache")
	if dc_v is Dictionary:
		(dc_v as Dictionary).clear()
	for u_v in uuids:
		_delete_dir_abs(ProjectSettings.globalize_path("user://voice_pool/%s" % str(u_v)))


func _test_storage_retention() -> void:
	_section("VoicePool storage retention — caps, ordering, protections, orphan cleanup")
	var vp: Node = _get_or_make_autoload("VoicePool", "res://scripts/autoload/voice_pool_manager.gd")
	var ai: Node = _get_or_make_autoload("AIDirector", "res://scripts/autoload/ai_director.gd")
	_check(vp != null and ai != null, "VoicePool + AIDirector available for retention tests")
	if vp == null or ai == null:
		_suite_markers += 1
		return
	var ticks: int = int(Time.get_ticks_usec()) & 0xffffff
	var u1: String = "tvpprune_%d" % ticks
	var u2: String = "tvpprune2_%d" % ticks
	var prev_override_v: Variant = vp.get("_local_uuid_override")
	var prev_override: String = prev_override_v if prev_override_v is String else ""
	var prev_live_copy: Dictionary = {}
	var prev_live_v: Variant = ai.get("_live_pending")
	if prev_live_v is Dictionary:
		prev_live_copy = (prev_live_v as Dictionary).duplicate(true)
	# Isolate in-memory manifests for this test (teardown reloads the real ones from disk).
	_reset_prune_store(vp, [u1, u2])
	vp.set("_local_uuid_override", u1)
	var defaults: Dictionary = vp.call("get_debug_stats") as Dictionary
	_check(int(defaults.get("max_clips_per_uuid", -1)) == 160 and int(defaults.get("max_total_clip_bytes", -1)) == 64 * 1024 * 1024, "default retention limits: 160 clips per uuid, 64 MB total", "%s / %s" % [str(defaults.get("max_clips_per_uuid", -1)), str(defaults.get("max_total_clip_bytes", -1))])
	_check(defaults.has("total_clip_bytes") and defaults.has("pruned_clips_total") and defaults.has("pruned_bytes_total") and defaults.has("orphan_files_removed_total"), "get_debug_stats exposes retention counters + limits")

	# ---- 1. Per-uuid clip cap: oldest non-calibration clips pruned first -----------------
	vp.set("max_clips_per_uuid", 5)
	vp.set("max_total_clip_bytes", 0)
	var cal: Dictionary = _prune_add(vp, 0.2, {"purpose": "calibration", "source": "calibration", "created_at": 1})
	var h1: Dictionary = _prune_add(vp, 0.2, {"purpose": "harvest", "created_at": 100})
	var l1: Dictionary = _prune_add(vp, 0.2, {"purpose": "live", "created_at": 200})
	var l1_id: String = str(l1.get("clip_id", ""))
	(ai.get("_live_pending") as Dictionary)[l1_id] = {"clip": {}, "meta": {}}
	var g1: Dictionary = _prune_add(vp, 0.2, {"purpose": "generated", "source": "generated", "created_at": 300})
	var m1: Dictionary = _prune_add(vp, 0.2, {"purpose": "manual", "created_at": 400})
	var cal_id: String = str(cal.get("clip_id", ""))
	var h1_id: String = str(h1.get("clip_id", ""))
	var g1_id: String = str(g1.get("clip_id", ""))
	var m1_id: String = str(m1.get("clip_id", ""))
	_check(_vp_clip_count(vp, u1) == 5 and not (vp.call("get_clip_meta", h1_id) as Dictionary).is_empty(), "5 clips at the cap → nothing pruned yet")
	var pruned0: int = int((vp.call("get_debug_stats") as Dictionary).get("pruned_clips_total", 0))
	var m2: Dictionary = _prune_add(vp, 0.2, {"purpose": "manual", "created_at": 500})
	var m2_id: String = str(m2.get("clip_id", ""))
	_check(_vp_clip_count(vp, u1) == 5 and (vp.call("get_clip_meta", h1_id) as Dictionary).is_empty(), "6th clip prunes the oldest non-calibration clip (harvest @100)")
	_check(not FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [u1, h1_id]), "pruned clip WAV file removed from disk")
	_check(not (vp.call("get_clip_meta", cal_id) as Dictionary).is_empty() and FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [u1, cal_id]), "calibration clip protected even though it is the oldest clip")
	_check(not (vp.call("get_clip_meta", l1_id) as Dictionary).is_empty() and FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [u1, l1_id]), "clip referenced by an active live pending event is protected")
	_check(not (vp.call("get_clip_meta", g1_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", m1_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", m2_id) as Dictionary).is_empty(), "newer clips + just-saved clip kept")
	_check(int((vp.call("get_debug_stats") as Dictionary).get("pruned_clips_total", 0)) == pruned0 + 1, "pruned_clips_total incremented")
	var man1_text: String = FileAccess.get_file_as_string("user://voice_pool/%s/manifest.json" % u1)
	_check(man1_text.find(h1_id) == -1 and man1_text.find(cal_id) != -1 and man1_text.find(m2_id) != -1, "manifest.json rewritten without the pruned clip")
	var m3: Dictionary = _prune_add(vp, 0.2, {"purpose": "manual", "created_at": 600})
	var m3_id: String = str(m3.get("clip_id", ""))
	_check((vp.call("get_clip_meta", g1_id) as Dictionary).is_empty() and not FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [u1, g1_id]) and not (vp.call("get_clip_meta", m3_id) as Dictionary).is_empty(), "next prune removes the next oldest prunable clip (generated @300)")
	_check(not (vp.call("get_clip_meta", cal_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", l1_id) as Dictionary).is_empty() and _vp_clip_count(vp, u1) == 5, "calibration + protected live clip survive repeated pruning")
	var m4: Dictionary = _prune_add(vp, 0.2, {"purpose": "manual", "created_at": 700})
	var m4_id: String = str(m4.get("clip_id", ""))
	_check((vp.call("get_clip_meta", m1_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", m4_id) as Dictionary).is_empty() and _vp_clip_count(vp, u1) == 5, "subsequent prune walks chronological order (manual @400 removed)")
	# Same-second tie: the clip being saved is never pruned, the older clip with equal created_at is.
	var m5: Dictionary = _prune_add(vp, 0.2, {"purpose": "manual", "created_at": 500})
	var m5_id: String = str(m5.get("clip_id", ""))
	_check(not (vp.call("get_clip_meta", m5_id) as Dictionary).is_empty() and (vp.call("get_clip_meta", m2_id) as Dictionary).is_empty() and _vp_clip_count(vp, u1) == 5, "just-saved clip protected on created_at tie; older clip with equal timestamp pruned")
	(ai.get("_live_pending") as Dictionary).clear()
	var m6: Dictionary = _prune_add(vp, 0.2, {"purpose": "manual", "created_at": 800})
	var m6_id: String = str(m6.get("clip_id", ""))
	_check((vp.call("get_clip_meta", l1_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", m6_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", cal_id) as Dictionary).is_empty(), "previously protected clip is pruned once unreferenced; calibration still kept")

	# ---- 2. Total byte cap across uuids + manifest rewrite + missing files ---------------
	_reset_prune_store(vp, [u1, u2])
	vp.set("_local_uuid_override", u1)
	vp.set("max_clips_per_uuid", 0)
	vp.set("max_total_clip_bytes", 0)
	var cal2: Dictionary = _prune_add(vp, 0.3, {"purpose": "calibration", "source": "calibration", "created_at": 1})
	var b1: Dictionary = _prune_add(vp, 0.25, {"purpose": "manual", "created_at": 100})
	var b2: Dictionary = _prune_add(vp, 0.25, {"purpose": "manual", "created_at": 200})
	var b3: Dictionary = _prune_add(vp, 0.25, {"purpose": "manual", "created_at": 300})
	var b4: Dictionary = _prune_add(vp, 0.25, {"purpose": "manual", "created_at": 400})
	var other: Dictionary = vp.call("host_add_generated_clip", _make_samples(0.25, 200.0), {"uuid": u2, "text": "", "source": "generated", "purpose": "generated", "transcribed": false, "created_at": 50}) as Dictionary
	var cal2_id: String = str(cal2.get("clip_id", ""))
	var b1_id: String = str(b1.get("clip_id", ""))
	var b2_id: String = str(b2.get("clip_id", ""))
	var b3_id: String = str(b3.get("clip_id", ""))
	var b4_id: String = str(b4.get("clip_id", ""))
	var other_id: String = str(other.get("clip_id", ""))
	_check(int((vp.call("get_debug_stats") as Dictionary).get("total_clip_bytes", -1)) == 9644 + 5 * 8044, "total_clip_bytes estimate matches canonical WAV sizes (9644 + 5 × 8044)", str((vp.call("get_debug_stats") as Dictionary).get("total_clip_bytes", -1)))
	vp.set("max_total_clip_bytes", 40000)
	var pruned_before_2: int = int((vp.call("get_debug_stats") as Dictionary).get("pruned_clips_total", 0))
	var bytes_before_2: int = int((vp.call("get_debug_stats") as Dictionary).get("pruned_bytes_total", 0))
	var nb: Dictionary = _prune_add(vp, 0.25, {"purpose": "manual", "created_at": 500})
	var nb_id: String = str(nb.get("clip_id", ""))
	var stats2: Dictionary = vp.call("get_debug_stats") as Dictionary
	_check(int(stats2.get("total_clip_bytes", -1)) == 9644 + 3 * 8044 and int(stats2.get("total_clip_bytes", 999999)) <= 40000, "byte-cap pruning stops as soon as the total is within the cap (33776 ≤ 40000)", str(stats2.get("total_clip_bytes", -1)))
	_check((vp.call("get_clip_meta", other_id) as Dictionary).is_empty() and (vp.call("get_clip_meta", b1_id) as Dictionary).is_empty() and (vp.call("get_clip_meta", b2_id) as Dictionary).is_empty(), "byte cap prunes oldest clips across uuids (other-uuid generated @50, manual @100, manual @200)")
	_check(not (vp.call("get_clip_meta", cal2_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", b3_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", b4_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", nb_id) as Dictionary).is_empty(), "calibration, newer clips and the just-saved clip survive byte-cap pruning")
	_check(int(stats2.get("pruned_clips_total", 0)) == pruned_before_2 + 3 and int(stats2.get("pruned_bytes_total", 0)) == bytes_before_2 + 3 * 8044, "pruned clip/byte counters track byte-cap pruning", "%d clips / %d bytes" % [int(stats2.get("pruned_clips_total", 0)) - pruned_before_2, int(stats2.get("pruned_bytes_total", 0)) - bytes_before_2])
	_check(not FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [u2, other_id]) and (vp.call("get_clips_for_uuid", u2) as Array).is_empty(), "pruned cross-uuid clip file removed and its manifest entry cleared")
	_check(FileAccess.file_exists("user://voice_pool/%s/manifest.json" % u2) and FileAccess.get_file_as_string("user://voice_pool/%s/manifest.json" % u2).find(other_id) == -1, "other uuid manifest.json rewritten without the pruned clip")
	_check(not FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [u1, b1_id]) and FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [u1, nb_id]) and FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [u1, cal2_id]), "kept WAVs remain on disk, pruned ones are deleted")
	# Missing files are tolerated: delete a kept clip's WAV, then prune past it.
	var cal2_meta: Dictionary = (vp.call("get_clip_meta", cal2_id) as Dictionary).duplicate(true)
	var nb_meta: Dictionary = (vp.call("get_clip_meta", nb_id) as Dictionary).duplicate(true)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://voice_pool/%s/%s.wav" % [u1, b4_id]))
	_check((vp.call("get_clip_bytes", b4_id) as PackedByteArray).is_empty() and _vp_samples(vp, b4_id).is_empty(), "missing clip WAV handled gracefully (empty bytes/samples)")
	_check(int(vp.call("prune_storage")) == 0 and not (vp.call("get_clip_meta", b4_id) as Dictionary).is_empty(), "prune_storage is a no-op while within limits (missing-file entry kept until needed)")
	vp.set("max_total_clip_bytes", 25000)
	var pruned_missing: int = int(vp.call("prune_storage"))
	_check(pruned_missing == 2 and (vp.call("get_clip_meta", b3_id) as Dictionary).is_empty() and (vp.call("get_clip_meta", b4_id) as Dictionary).is_empty(), "prune removes a clip whose WAV is already missing without errors", str(pruned_missing))
	_check(not (vp.call("get_clip_meta", cal2_id) as Dictionary).is_empty() and not (vp.call("get_clip_meta", nb_id) as Dictionary).is_empty() and _vp_clip_count(vp, u1) == 2, "calibration + newest clip kept after pruning past a missing file")
	vp.set("max_clips_per_uuid", 0)
	vp.set("max_total_clip_bytes", 0)
	var extra_before: int = _vp_clip_count(vp, u1)
	_prune_add(vp, 0.25, {"purpose": "manual", "created_at": 900})
	_check(int(vp.call("prune_storage")) == 0 and _vp_clip_count(vp, u1) == extra_before + 1, "limits set to 0 disable pruning")

	# ---- 3. Orphan WAV cleanup (keeps manifests, outbox, calibration.wav, pending/) -------
	var dir_u1: String = "user://voice_pool/%s" % u1
	var orphan_path: String = "%s/c_orphan_deadbeef.wav" % dir_u1
	var outbox_name: String = "c_outboxkeep_01"
	var outbox_path: String = "%s/%s.wav" % [dir_u1, outbox_name]
	_write_test_file(orphan_path, _make_wav_bytes(0.1))
	_write_test_file(outbox_path, _make_wav_bytes(0.1))
	_write_test_file("%s/calibration.wav" % dir_u1, _make_wav_bytes(0.1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("%s/pending" % dir_u1))
	_write_test_file("%s/pending/c_pendingkeep_01.wav" % dir_u1, _make_wav_bytes(0.1))
	(vp.get("_outbox") as Dictionary)[outbox_name] = {"clip": {}, "expires": float(Time.get_ticks_msec()) / 1000.0 + 60.0}
	var orphans_before: int = int((vp.call("get_debug_stats") as Dictionary).get("orphan_files_removed_total", 0))
	var removed_orphans: int = int(vp.call("cleanup_orphan_files", [u1]))
	_check(removed_orphans == 1 and not FileAccess.file_exists(orphan_path), "orphan cleanup removes an unreferenced WAV only", str(removed_orphans))
	_check(FileAccess.file_exists(outbox_path) and FileAccess.file_exists("%s/calibration.wav" % dir_u1) and FileAccess.file_exists("%s/pending/c_pendingkeep_01.wav" % dir_u1), "orphan cleanup keeps optimistic outbox clips, legacy calibration.wav and pending/ files")
	_check(int((vp.call("get_debug_stats") as Dictionary).get("orphan_files_removed_total", 0)) == orphans_before + 1, "orphan_files_removed_total counter incremented")
	(vp.get("_outbox") as Dictionary).erase(outbox_name)
	_check(int(vp.call("cleanup_orphan_files", [u1])) == 1 and not FileAccess.file_exists(outbox_path), "orphan cleanup removes the file once its outbox entry is gone")
	# Client-side manifest snapshot: drops pruned entries and cleans stale cached WAVs.
	(vp.get("_manifests") as Dictionary).clear()
	(vp.get("_clip_index") as Dictionary).clear()
	var stale_path: String = "%s/c_stalecached_01.wav" % dir_u1
	_write_test_file(stale_path, _make_wav_bytes(0.1))
	vp.call("_apply_manifest_snapshot", {u1: {"uuid": u1, "clips": [cal2_meta, nb_meta]}}, false)
	_check(_vp_clip_count(vp, u1) == 2 and not FileAccess.file_exists(stale_path) and not (vp.call("get_clip_meta", nb_id) as Dictionary).is_empty(), "manifest snapshot replaces client cache and removes stale cached WAVs")
	_check(FileAccess.file_exists("%s/calibration.wav" % dir_u1) and FileAccess.file_exists("%s/pending/c_pendingkeep_01.wav" % dir_u1), "snapshot cleanup still preserves calibration.wav and pending/ files")

	# ---- teardown ------------------------------------------------------------------------
	_delete_dir_abs(ProjectSettings.globalize_path("user://voice_pool/%s" % u1))
	_delete_dir_abs(ProjectSettings.globalize_path("user://voice_pool/%s" % u2))
	vp.set("max_clips_per_uuid", 160)
	vp.set("max_total_clip_bytes", 64 * 1024 * 1024)
	vp.set("_local_uuid_override", prev_override)
	for k in ["_uploads", "_downloads", "_outbox", "_clip_requests"]:
		var dk: Variant = vp.get(k)
		if dk is Dictionary:
			(dk as Dictionary).clear()
	vp.call("_load_manifests_from_disk")
	var cache_v: Variant = vp.get("_decoded_cache")
	if cache_v is Dictionary:
		(cache_v as Dictionary).clear()
	vp.set("_pending_uuid", "__retention_reset__")
	vp.call("_ensure_pending_loaded")
	ai.set("_live_pending", prev_live_copy)
	_suite_markers += 1


# ===========================================================================
# AIDirector prompt / validation / heuristic logic (pure, no network)
# ===========================================================================

func _mock_director_state() -> Dictionary:
	return {
		"floor": 4,
		"players": [
			{"peer_id": 1, "name": "Host", "uuid": "tvpm_host", "position": Vector3(0, 0, 0), "isolated": false, "health": 80.0, "battery": 60.0, "has_walkie": true},
			{"peer_id": 2, "name": "Dana", "uuid": "tvpm_alive_dana", "position": Vector3(1, 0, 0), "isolated": false, "health": 100.0, "battery": 90.0, "has_walkie": true},
			{"peer_id": 5, "name": "Kai", "uuid": "tvpm_alive_kai", "position": Vector3(40, 0, 0), "isolated": true, "health": 55.0, "battery": 20.0, "has_walkie": false},
		],
		"dead_players": [
			{"peer_id": 3, "name": "Mira", "uuid": "tvpm_dead_mira"},
			{"peer_id": 4, "name": "Cole", "uuid": "tvpm_dead_cole"},
		],
		"mimics": [{"index": 0, "radio_hijack": false, "copied_uuid": "tvpm_dead_mira", "position": Vector3(0, 0, 0)}],
		"recent_speech": ["hello from the dark"],
	}


func _test_director_logic_pure() -> void:
	_section("AIDirector logic — prompt, validation, heuristics, dead-voice rule")
	var ai: Node = _get_or_make_autoload("AIDirector", "res://scripts/autoload/ai_director.gd")
	_check(ai != null, "AIDirector available for logic tests")
	if ai == null:
		_suite_markers += 1
		return
	var ai_script: Script = load("res://scripts/autoload/ai_director.gd") as Script
	var consts: Dictionary = {}
	var raw_consts: Dictionary = ai_script.get_script_constant_map()
	for k_v in raw_consts.keys():
		consts[str(k_v)] = raw_consts[k_v]
	var lure_lines: Array = consts.get("LURE_LINES", []) as Array
	var radio_lines: Array = consts.get("RADIO_LINES", []) as Array
	var ambush_lines: Array = consts.get("AMBUSH_LINES", []) as Array
	var live_lines: Array = consts.get("LIVE_RESPONSE_LINES", []) as Array
	var radio_resp_lines: Array = consts.get("RADIO_RESPONSE_LINES", []) as Array
	_check(lure_lines.size() >= 12 and radio_lines.size() >= 11 and ambush_lines.size() >= 7 and live_lines.size() >= 8 and radio_resp_lines.size() >= 6, "fallback line pools expanded (lure/radio/ambush/live/radio-response)", "%d/%d/%d/%d/%d" % [lure_lines.size(), radio_lines.size(), ambush_lines.size(), live_lines.size(), radio_resp_lines.size()])
	var sys_prompt: String = str(consts.get("SYSTEM_PROMPT", ""))
	_check(sys_prompt.find("strict JSON") != -1 and sys_prompt.find("fictional") != -1 and sys_prompt.find("most recently dead") != -1 and sys_prompt.find("never give real-world instructions") != -1, "system prompt: strict JSON, most-recently-dead voice rule, fictional/real-world limits")

	# --- _sanitize_line -----------------------------------------------------------------
	_check(str(ai.call("_sanitize_line", "  Over here...   quickly.  ")) == "Over here... quickly.", "line sanitizer collapses whitespace")
	_check(str(ai.call("_sanitize_line", "line one\nline two\t\tthree")) == "line one line two three", "line sanitizer flattens newlines/tabs")
	_check(str(ai.call("_sanitize_line", "\"Come this way.\"")) == "Come this way.", "line sanitizer strips wrapping double quotes")
	_check(str(ai.call("_sanitize_line", "**Over here**")) == "Over here", "line sanitizer strips wrapping markdown asterisks")
	_check(str(ai.call("_sanitize_line", "`Look at me`")) == "Look at me", "line sanitizer strips wrapping backticks")
	_check(str(ai.call("_sanitize_line", "Visit https://example.com now")) == "", "line sanitizer rejects URLs")
	_check(str(ai.call("_sanitize_line", "```json {}```")) == "", "line sanitizer rejects code fences")
	_check(str(ai.call("_sanitize_line", "I found the way out. This way.")) == "I found the way out. This way.", "line sanitizer keeps a normal in-theme line")
	var many_words: PackedStringArray = PackedStringArray()
	for i in range(40):
		many_words.append("word%d" % i)
	var capped: String = str(ai.call("_sanitize_line", " ".join(many_words)))
	var capped_words: PackedStringArray = capped.split(" ", false)
	_check(capped_words.size() == 16 and capped.length() <= 160, "line sanitizer clamps to 16 words / 160 chars", "%d words, %d chars" % [capped_words.size(), capped.length()])
	var control: String = str(ai.call("_sanitize_line", "Hello\u0007 there\u0000 friend"))
	_check(control == "Hello there friend", "line sanitizer strips control characters", control)

	# --- _extract_json_object -----------------------------------------------------------
	var j1: Dictionary = ai.call("_extract_json_object", "{\"type\":\"silent\"}") as Dictionary
	_check(str(j1.get("type", "")) == "silent", "extract JSON plain object")
	var j2: Dictionary = ai.call("_extract_json_object", "Sure! Here is my choice:\n```json\n{\"type\":\"lure\",\"line\":\"a } brace in string\"}\n```\nThanks") as Dictionary
	_check(str(j2.get("type", "")) == "lure" and str(j2.get("line", "")) == "a } brace in string", "extract JSON from fenced prose with braces inside strings", str(j2))
	_check((ai.call("_extract_json_object", "no json here") as Dictionary).is_empty(), "extract JSON returns {} when no object present")
	_check((ai.call("_extract_json_object", "{\"type\":\"lure\"") as Dictionary).is_empty(), "extract JSON returns {} for unbalanced object")

	# --- _validate_llm_action -----------------------------------------------------------
	var v1: Dictionary = ai.call("_validate_llm_action", {"type": "lure", "target_peer": "5", "mode": "warp", "line": "  \"Come here\"  \n now ", "duration": "4.5", "voice_uuid": "tvpm_dead_cole", "extra": "ignored"}, "timer") as Dictionary
	_check(str(v1.get("type", "")) == "lure" and int(v1.get("target_peer", 0)) == 5 and str(v1.get("mode", "")) == "proximity", "validate action: string target parsed, invalid mode defaulted to proximity", str(v1))
	_check(str(v1.get("line", "")) == "Come here now" and is_equal_approx(float(v1.get("duration", 0.0)), 4.5), "validate action: line sanitized, string duration parsed", str(v1.get("line", "")))
	_check(str(v1.get("voice_uuid", "")) == "tvpm_dead_cole" and not v1.has("extra"), "validate action: voice_uuid kept, unknown keys dropped")
	var v2: Dictionary = ai.call("_validate_llm_action", {"type": "radio_hijack", "target_peer": 2, "mode": "proximity", "line": "Do not trust the lights.", "duration": 99}, "timer") as Dictionary
	_check(str(v2.get("mode", "")) == "radio" and is_equal_approx(float(v2.get("duration", 0.0)), 5.5), "validate action: radio_hijack forces radio mode, duration clamped to 5.5")
	var v3: Dictionary = ai.call("_validate_llm_action", {"type": "ambush", "target_peer": 2, "mode": "radio", "duration": 0.1}, "timer") as Dictionary
	_check(is_equal_approx(float(v3.get("duration", 0.0)), 2.0) and ambush_lines.has(str(v3.get("line", ""))), "validate action: duration clamped to 2.0 and empty line gets a theme default", str(v3))
	_check(str((ai.call("_validate_llm_action", {"type": "silent"}, "timer") as Dictionary).get("type", "")) == "silent", "validate action: silent accepted")
	_check((ai.call("_validate_llm_action", {"type": "dance", "line": "x"}, "timer") as Dictionary).is_empty(), "validate action: unknown type rejected")
	_check(str((ai.call("_validate_llm_action", {"type": "speak", "line": "Visit https://evil.example"}, "timer") as Dictionary).get("line", "")) != "Visit https://evil.example", "validate action: URL line replaced by theme default")
	_check(str((ai.call("_validate_llm_action", {"type": "speak", "line": "x".repeat(400)}, "timer") as Dictionary).get("line", "")).length() <= 160, "validate action: overlong line clamped to 160 chars")

	# --- _pick_target / heuristic pools -------------------------------------------------
	var state: Dictionary = _mock_director_state()
	var pick_counts: Dictionary = {}
	for _i in range(25):
		var t: Dictionary = ai.call("_pick_target", state) as Dictionary
		var pid: int = int(t.get("peer_id", 0))
		pick_counts[pid] = int(pick_counts.get(pid, 0)) + 1
	_check(int(pick_counts.get(5, 0)) == 25, "_pick_target always prefers the isolated alive player", str(pick_counts))

	var saved_dead_order: Variant = ai.get("_dead_order")
	ai.set("_dead_order", ["tvpm_dead_cole", "tvpm_dead_mira"])
	var h_types_iso: Dictionary = {}
	var h_lines_iso: Dictionary = {}
	var h_ok_iso: bool = true
	var prev_line: String = ""
	var repeat_ok: bool = true
	for _i in range(60):
		var ha: Dictionary = ai.call("_heuristic_action", state, "timer", {}) as Dictionary
		var t_s: String = str(ha.get("type", ""))
		var m_s: String = str(ha.get("mode", ""))
		var l_s: String = str(ha.get("line", ""))
		h_types_iso[t_s] = true
		h_lines_iso[l_s] = true
		if int(ha.get("target_peer", 0)) != 5 or m_s != "proximity":
			h_ok_iso = false
		if t_s == "ambush":
			if not ambush_lines.has(l_s):
				h_ok_iso = false
		elif t_s == "lure":
			if not lure_lines.has(l_s):
				h_ok_iso = false
		else:
			h_ok_iso = false
		if l_s == prev_line:
			repeat_ok = false
		prev_line = l_s
	_check(h_ok_iso, "heuristic (isolated): only lure/ambush in proximity with theme lines, target = isolated player")
	_check(h_types_iso.has("lure") and h_types_iso.has("ambush"), "heuristic mixes lure and ambush for isolated targets", str(h_types_iso.keys()))
	_check(h_lines_iso.size() >= 6, "heuristic lines vary (>= 6 distinct over 60 picks)", str(h_lines_iso.size()))
	_check(repeat_ok, "heuristic avoids immediate line repeats")

	var state_group: Dictionary = state.duplicate(true)
	for p_v in (state_group.get("players", []) as Array):
		(p_v as Dictionary)["isolated"] = false
	var h_ok_group: bool = true
	var seen_modes: Dictionary = {}
	for _i in range(80):
		var ha2: Dictionary = ai.call("_heuristic_action", state_group, "timer", {}) as Dictionary
		var t2: String = str(ha2.get("type", ""))
		var m2: String = str(ha2.get("mode", ""))
		var l2: String = str(ha2.get("line", ""))
		seen_modes[m2] = int(seen_modes.get(m2, 0)) + 1
		if t2 == "radio_hijack":
			if m2 != "radio" or not radio_lines.has(l2):
				h_ok_group = false
		elif t2 == "speak":
			if m2 != "proximity" or not lure_lines.has(l2):
				h_ok_group = false
		else:
			h_ok_group = false
	_check(h_ok_group and int(seen_modes.get("radio", 0)) > 0 and int(seen_modes.get("proximity", 0)) > 0, "heuristic (grouped): radio_hijack/radio or speak/proximity with themed lines", str(seen_modes))

	var live_iso_ok: bool = true
	var live_iso_lines: Dictionary = {}
	for _i in range(40):
		var hl: Dictionary = ai.call("_heuristic_action", state, "live_speech", {"text": "hello"}) as Dictionary
		var tl: String = str(hl.get("type", ""))
		var ll: String = str(hl.get("line", ""))
		live_iso_lines[ll] = true
		if tl != "lure" or str(hl.get("mode", "")) != "proximity" or not (live_lines.has(ll) or lure_lines.has(ll)):
			live_iso_ok = false
	_check(live_iso_ok and live_iso_lines.size() >= 5, "live_speech heuristic (isolated): lure/proximity answering with live-response or lure lines", str(live_iso_lines.size()))
	var live_grp_ok: bool = true
	var live_grp_lines: Dictionary = {}
	for _i in range(40):
		var hl2: Dictionary = ai.call("_heuristic_action", state_group, "live_speech", {"text": "hello"}) as Dictionary
		var tl2: String = str(hl2.get("type", ""))
		var ll2: String = str(hl2.get("line", ""))
		live_grp_lines[ll2] = true
		if tl2 != "radio_hijack" or str(hl2.get("mode", "")) != "radio" or not (radio_resp_lines.has(ll2) or radio_lines.has(ll2)):
			live_grp_ok = false
	_check(live_grp_ok and live_grp_lines.size() >= 5, "live_speech heuristic (grouped): radio_hijack/radio answering with radio-response or radio lines", str(live_grp_lines.size()))

	# --- _finalize_action: dead-voice preference (most recent), target/mode/duration clamps
	var state_no_dead: Dictionary = state.duplicate(true)
	state_no_dead["dead_players"] = []
	var fin_old_dead: Dictionary = ai.call("_finalize_action", {"type": "lure", "target_peer": 5, "mode": "proximity", "line": "Over here.", "voice_uuid": "tvpm_dead_cole", "duration": 3.0}, state) as Dictionary
	_check(str(fin_old_dead.get("voice_uuid", "")) == "tvpm_dead_mira", "finalize: most recently dead voice (Mira) wins over LLM-proposed older dead voice", str(fin_old_dead.get("voice_uuid", "")))
	_check(str(fin_old_dead.get("display_name", "")) == "Mira", "finalize: display_name follows the chosen dead voice owner")
	var fin_no_dead: Dictionary = ai.call("_finalize_action", {"type": "speak", "target_peer": 5, "mode": "proximity", "line": "Where are you?", "voice_uuid": "tvpm_dead_cole", "duration": 3.0}, state_no_dead) as Dictionary
	_check(str(fin_no_dead.get("voice_uuid", "")) == "tvpm_alive_kai" and str(fin_no_dead.get("display_name", "")) == "Kai", "finalize: no dead players → voice_uuid/display_name from target")
	var fin_bad: Dictionary = ai.call("_finalize_action", {"type": "ambush", "target_peer": 999, "mode": "proximity", "line": "Got you.", "duration": 99.0}, state) as Dictionary
	_check(int(fin_bad.get("target_peer", 0)) == 5 and is_equal_approx(float(fin_bad.get("duration", 0.0)), 5.5), "finalize: invalid target falls back to isolated alive player; duration clamped 5.5", str(fin_bad))
	_check((ai.call("_finalize_action", {"type": "dance", "target_peer": 5}, state) as Dictionary).is_empty(), "finalize: invalid type rejected")
	_check((ai.call("_finalize_action", {"type": "silent"}, state) as Dictionary).is_empty(), "finalize: silent is not finalized into a Mimic action")
	var fin_safe: Dictionary = ai.call("_finalize_action", {"type": "speak", "target_peer": 2, "mode": "weird", "line": "Visit https://x.test", "duration": 0.0}, state) as Dictionary
	_check(str(fin_safe.get("mode", "")) == "proximity" and str(fin_safe.get("line", "")) == str(lure_lines[0]) and is_equal_approx(float(fin_safe.get("duration", 0.0)), 3.5), "finalize: invalid mode / URL line / zero duration fall back safely", str(fin_safe))
	ai.set("_dead_order", saved_dead_order)

	# --- _build_llm_messages: bounded, JSON-safe prompt ---------------------------------
	var big_state: Dictionary = state.duplicate(true)
	var extra_recent: Array = []
	for i in range(10):
		extra_recent.append("spoken words %d %s" % [i, "x".repeat(500)])
	big_state["recent_speech"] = extra_recent
	var many_players: Array = []
	for i in range(20):
		many_players.append({"peer_id": i + 1, "name": "Name%d" % i, "uuid": "u%d" % i, "position": Vector3(i, 0, 0), "isolated": false, "health": 1.0, "battery": 1.0, "has_walkie": false, "_internal": "drop"})
	big_state["players"] = many_players
	var long_ctx: Dictionary = {"text": "z".repeat(2000), "speaker_name": "N".repeat(100), "speaker_uuid": "uuid_x", "radio": true, "position": Vector3(1, 2, 3)}
	var msgs: Array = ai.call("_build_llm_messages", big_state, "live_speech", long_ctx) as Array
	_check(msgs.size() == 2 and str((msgs[0] as Dictionary).get("role", "")) == "system" and str((msgs[1] as Dictionary).get("role", "")) == "user", "_build_llm_messages returns system + user messages")
	var sys_text: String = str((msgs[0] as Dictionary).get("content", ""))
	var usr_text: String = str((msgs[1] as Dictionary).get("content", ""))
	_check(sys_text == sys_prompt and sys_text.find("JSON") != -1, "system message uses the strict JSON director prompt")
	_check(usr_text.find("_mimic_nodes") == -1 and usr_text.find("_internal") == -1, "user message excludes internal node/state keys")
	var st: Dictionary = _m_state_from_user_content(usr_text)
	_check(not st.is_empty(), "user message embeds parseable state JSON")
	var st_players: Array = st.get("players", []) as Array
	var st_recent: Array = st.get("recent_speech", []) as Array
	var st_ctx: Dictionary = st.get("live_context", {}) as Dictionary
	_check(st_players.size() == 12 and (st.get("dead_players", []) as Array).size() == 2 and (st.get("mimics", []) as Array).size() == 1, "prompt bounds players (12) and keeps dead players + mimics", "%d/%d/%d" % [st_players.size(), (st.get("dead_players", []) as Array).size(), (st.get("mimics", []) as Array).size()])
	_check(st_recent.size() == 4 and str(st_recent[0]).length() <= 300 and str(st_recent[3]).length() <= 300, "prompt bounds recent_speech to 4 entries x 300 chars", "%d / %d" % [st_recent.size(), str(st_recent[0]).length() if st_recent.size() > 0 else -1])
	_check(str(st_ctx.get("text", "")).length() == 300 and str(st_ctx.get("speaker_name", "")).length() == 32 and bool(st_ctx.get("radio", false)) == true, "prompt bounds live_context text/speaker_name and keeps radio flag", "%d/%d" % [str(st_ctx.get("text", "")).length(), str(st_ctx.get("speaker_name", "")).length()])
	_check(usr_text.length() < 6000, "prompt user message stays compact", str(usr_text.length()))
	_suite_markers += 1


# ===========================================================================
# AIDirector mock-HTTP end-to-end (loopback mock server, no external network)
# ===========================================================================

func _mock_pump(pred: Callable, timeout_sec: float) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await process_frame
	return bool(pred.call())


func _mock_wait(sec: float) -> void:
	var deadline: int = Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await process_frame


func _mock_bytes_contain(hay: PackedByteArray, needle_text: String) -> bool:
	var nd: PackedByteArray = needle_text.to_utf8_buffer()
	if nd.is_empty() or hay.size() < nd.size():
		return false
	var first: int = nd[0]
	var limit: int = hay.size() - nd.size()
	for i in range(limit + 1):
		if hay[i] == first:
			var ok: bool = true
			for j in range(1, nd.size()):
				if hay[i + j] != nd[j]:
					ok = false
					break
			if ok:
				return true
	return false


func _mock_llm_raw(content: String) -> PackedByteArray:
	return JSON.stringify({"id": "mock-chatcmpl", "object": "chat.completion", "choices": [{"index": 0, "message": {"role": "assistant", "content": content}}]}).to_utf8_buffer()


func _mock_llm_action(action: Dictionary) -> PackedByteArray:
	return _mock_llm_raw(JSON.stringify(action))


func _mock_whisper_body(text: String, segments: Array = []) -> PackedByteArray:
	var result: Dictionary = {"text": text}
	if not segments.is_empty():
		result["segments"] = segments
	return JSON.stringify({"success": true, "result": result, "errors": [], "messages": []}).to_utf8_buffer()


func _mock_parse_json(text: String) -> Variant:
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK:
		return null
	return parser.data


func _m_state_from_user_content(content: String) -> Dictionary:
	var first_nl: int = content.find("\n")
	var last_mark: int = content.rfind("\nRespond")
	if first_nl == -1 or last_mark == -1 or last_mark <= first_nl:
		return {}
	var parsed_v: Variant = _mock_parse_json(content.substr(first_nl + 1, last_mark - first_nl - 1))
	if parsed_v is Dictionary:
		return parsed_v as Dictionary
	return {}


func _mock_req_json(req: Dictionary) -> Dictionary:
	var body_v: Variant = req.get("body", null)
	if not (body_v is PackedByteArray):
		return {}
	var parsed_v: Variant = _mock_parse_json((body_v as PackedByteArray).get_string_from_utf8())
	if parsed_v is Dictionary:
		return parsed_v as Dictionary
	return {}


func _mock_count_http_requests() -> int:
	var n: int = 0
	for c in root.get_children():
		if c is HTTPRequest:
			n += 1
	return n


func _has_call(probe: HistoryProbe, arg_index: int, value: Variant) -> bool:
	for c_v in probe.calls:
		var c: Array = c_v as Array
		if arg_index < c.size() and c[arg_index] == value:
			return true
	return false


func _mock_all_transcribed(vp: Node, ids: Array) -> bool:
	for id_v in ids:
		var m: Dictionary = vp.call("get_clip_meta", str(id_v)) as Dictionary
		if m.is_empty() or not bool(m.get("transcribed", false)):
			return false
	return true


func _vp_samples(vp: Node, clip_id: String) -> PackedFloat32Array:
	var v: Variant = vp.call("get_clip_samples", clip_id)
	if v is PackedFloat32Array:
		return v as PackedFloat32Array
	return PackedFloat32Array()


func _vp_clip_count(vp: Node, uuid: String) -> int:
	return (vp.call("get_clips_for_uuid", uuid) as Array).size()


func _submit_live_and_find(vp: Node, uuid: String, seen: Dictionary, wav: PackedByteArray, meta: Dictionary) -> Dictionary:
	vp.call("submit_live_snippet", wav, meta)
	var found: Dictionary = {}
	for c_v in (vp.call("get_clips_for_uuid", uuid) as Array):
		var c: Dictionary = c_v as Dictionary
		var cid: String = str(c.get("clip_id", ""))
		if str(c.get("purpose", "")) == "live" and not seen.has(cid):
			found = c
			seen[cid] = true
	return found


func _mock_teardown(ctx: Dictionary) -> void:
	var ai: Node = ctx.get("ai", null)
	var vp: Node = ctx.get("vp", null)
	var nm: Node = ctx.get("nm", null)
	var gs: Node = ctx.get("gs", null)
	var mock: MockWebServer = ctx.get("mock", null)
	var watch: NetWatch = ctx.get("watch", null)
	if vp != null:
		for pair_v in (ctx.get("vp_connections", []) as Array):
			var pair: Array = pair_v as Array
			var cb: Callable = Callable(pair[0], str(pair[1]))
			if vp.is_connected(str(pair[2]), cb):
				vp.disconnect(str(pair[2]), cb)
	if ai != null:
		for pair_v in (ctx.get("ai_connections", []) as Array):
			var pair2: Array = pair_v as Array
			var cb2: Callable = Callable(pair2[0], str(pair2[1]))
			if ai.is_connected(str(pair2[2]), cb2):
				ai.disconnect(str(pair2[2]), cb2)
	for n_v in (ctx.get("nodes", []) as Array):
		if n_v is Node and is_instance_valid(n_v as Node):
			var nd: Node = n_v as Node
			if nd.get_parent() != null:
				nd.get_parent().remove_child(nd)
			nd.free()
	if gs != null:
		gs.set("phase", ctx.get("gs_phase", "menu"))
		gs.set("run_active", ctx.get("gs_run", false))
		gs.set("floor_depth", ctx.get("gs_floor", 0))
		gs.set("scene_id", ctx.get("gs_scene", "main_menu"))
		gs.set("player_nodes", ctx.get("gs_pnodes", {}))
	if nm != null:
		if bool(nm.call("is_online")):
			nm.call("leave_game")
		await process_frame
		nm.set("_players", ctx.get("players_before", {}))
	if vp != null:
		for uuid_v in (ctx.get("cleanup_uuids", []) as Array):
			_delete_dir_abs(ProjectSettings.globalize_path("user://voice_pool/%s" % str(uuid_v)))
		vp.set("_local_uuid_override", ctx.get("prev_override", ""))
		vp.call("_load_manifests_from_disk")
		var cache_v: Variant = vp.get("_decoded_cache")
		if cache_v is Dictionary:
			(cache_v as Dictionary).clear()
		for k in ["_uploads", "_downloads", "_outbox", "_clip_requests"]:
			var d_v: Variant = vp.get(k)
			if d_v is Dictionary:
				(d_v as Dictionary).clear()
		vp.set("_pending_uuid", "__mock_reset__")
		vp.call("_ensure_pending_loaded")
	if ai != null:
		(ai.get("_transcribe_queue") as Array).clear()
		for k2 in ["_transcribe_enqueued", "_transcribe_inflight", "_transcribe_retries", "_live_pending"]:
			var d2: Variant = ai.get(k2)
			if d2 is Dictionary:
				(d2 as Dictionary).clear()
		(ai.get("_deferred_harvest") as Array).clear()
		(ai.get("_recent_speech") as Array).clear()
		(ai.get("_dead_order") as Array).clear()
		ai.set("_last_action", {})
		ai.set("_last_line", "")
		ai.set("_timer_accum", 0.0)
		ai.set("_was_in_facility", false)
		ai.set("_director_busy", false)
		ai.set("whisper_test_url_override", ctx.get("prev_whisper_override", ""))
		var cfg_abs: String = ProjectSettings.globalize_path(SETTINGS_PATH)
		if bool(ctx.get("had_cfg", false)):
			var f: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
			if f != null:
				f.store_string(str(ctx.get("cfg_backup", "")))
				f.close()
		elif FileAccess.file_exists(SETTINGS_PATH):
			DirAccess.remove_absolute(cfg_abs)
		ai.call("load_settings")
	if mock != null and is_instance_valid(mock):
		mock.stop()
		if mock.get_parent() != null:
			mock.get_parent().remove_child(mock)
		mock.free()
	if watch != null and is_instance_valid(watch):
		if watch.get_parent() != null:
			watch.get_parent().remove_child(watch)
		watch.free()


func _test_director_mock_async() -> void:
	_section("AIDirector mock-HTTP end-to-end (loopback mock server, no external network)")
	var nm: Node = _get_or_make_autoload("NetworkManager", "res://scripts/autoload/network_manager.gd")
	var vp: Node = _get_or_make_autoload("VoicePool", "res://scripts/autoload/voice_pool_manager.gd")
	var ai: Node = _get_or_make_autoload("AIDirector", "res://scripts/autoload/ai_director.gd")
	var gs: Node = _get_or_make_autoload("GameSession", "res://scripts/core/game_session.gd")
	if nm == null or vp == null or ai == null or gs == null:
		print("  [SKIP] AIDirector mock test: autoloads unavailable in this context")
		_suite_markers += 1
		return
	var mock: MockWebServer = MockWebServer.new()
	mock.name = "_MockWebServer"
	root.add_child(mock)
	if not mock.start(18650):
		print("  [SKIP] AIDirector mock test: no loopback TCP port available for the mock server")
		root.remove_child(mock)
		mock.free()
		_suite_markers += 1
		return
	var watch: NetWatch = NetWatch.new()
	watch.name = "_NetWatch"
	root.add_child(watch)
	var ticks: int = int(Time.get_ticks_usec()) & 0xffffff
	var host_uuid: String = "tvpm_host_%d" % ticks
	var dead_recent: String = "tvpm_mira_%d" % ticks
	var dead_older: String = "tvpm_cole_%d" % ticks
	var alive_dana: String = "tvpm_dana_%d" % ticks
	var alive_kai: String = "tvpm_kai_%d" % ticks
	var had_cfg: bool = FileAccess.file_exists(SETTINGS_PATH)
	var prev_override_v: Variant = vp.get("_local_uuid_override")
	var prev_whisper_v: Variant = ai.get("whisper_test_url_override")
	var players_before_v: Variant = nm.get("_players")
	var ctx: Dictionary = {
		"nm": nm, "vp": vp, "ai": ai, "gs": gs, "mock": mock, "watch": watch,
		"had_cfg": had_cfg,
		"cfg_backup": FileAccess.get_file_as_string(SETTINGS_PATH) if had_cfg else "",
		"prev_override": prev_override_v if prev_override_v is String else "",
		"prev_whisper_override": prev_whisper_v if prev_whisper_v is String else "",
		"players_before": (players_before_v as Dictionary).duplicate(true) if players_before_v is Dictionary else {},
		"gs_phase": gs.get("phase"), "gs_run": gs.get("run_active"), "gs_floor": gs.get("floor_depth"), "gs_scene": gs.get("scene_id"), "gs_pnodes": gs.get("player_nodes"),
		"cleanup_uuids": [host_uuid, dead_recent, dead_older, alive_dana, alive_kai],
		"nodes": [], "vp_connections": [], "ai_connections": [],
	}
	# --- world + mock routes + host lobby ------------------------------------------------
	vp.set("_local_uuid_override", host_uuid)
	# Isolate in-memory manifests for this test: only the clips created below exist until
	# _mock_teardown() reloads the user's real manifests from disk again.
	(vp.get("_manifests") as Dictionary).clear()
	(vp.get("_clip_index") as Dictionary).clear()
	var dc_v: Variant = vp.get("_decoded_cache")
	if dc_v is Dictionary:
		(dc_v as Dictionary).clear()
	var hosted: bool = false
	for p in range(28790, 28840):
		var hv: Variant = nm.call("host_game", p)
		if hv is bool and (hv as bool):
			hosted = true
			print("  [INFO] mock director test: host port=%d, mock HTTP port=%d" % [p, mock.port])
			break
		await process_frame
	if not hosted:
		print("  [SKIP] AIDirector mock test: no loopback port available for a local host")
		await _mock_teardown(ctx)
		_suite_markers += 1
		return
	_check(bool(nm.call("is_host")) and bool(vp.call("is_host")), "host_game started a local host (no clients) for host-only director paths")
	await process_frame
	var roster: Dictionary = nm.get("_players") as Dictionary
	roster[1] = {"peer_id": 1, "uuid": host_uuid, "name": "Host", "suit_color": Color(0.3, 0.5, 0.8), "visor": "standard", "alive": true}
	roster[2] = {"peer_id": 2, "uuid": alive_dana, "name": "Dana", "suit_color": Color(0.8, 0.4, 0.3), "visor": "standard", "alive": true}
	roster[3] = {"peer_id": 3, "uuid": dead_recent, "name": "Mira", "suit_color": Color(0.4, 0.7, 0.4), "visor": "split", "alive": true}
	roster[4] = {"peer_id": 4, "uuid": dead_older, "name": "Cole", "suit_color": Color(0.6, 0.6, 0.2), "visor": "halo", "alive": true}
	roster[5] = {"peer_id": 5, "uuid": alive_kai, "name": "Kai", "suit_color": Color(0.5, 0.3, 0.7), "visor": "standard", "alive": true}
	nm.set("_players", roster)
	var p1: TestPlayer = TestPlayer.new()
	p1.name = "_MockP1"
	p1.peer_id = 1
	root.add_child(p1)
	p1.global_position = Vector3(0, 0, 0)
	var p2: TestPlayer = TestPlayer.new()
	p2.name = "_MockP2"
	p2.peer_id = 2
	root.add_child(p2)
	p2.global_position = Vector3(1, 0, 0)
	var p5: TestPlayer = TestPlayer.new()
	p5.name = "_MockP5"
	p5.peer_id = 5
	root.add_child(p5)
	p5.global_position = Vector3(40, 0, 0)
	var mimic: TestMimic = TestMimic.new()
	mimic.name = "_MockMimic"
	mimic.add_to_group("mimics")
	mimic.mimic_hearing_range = 10.0
	mimic.copied_uuid = dead_recent
	mimic.radio_hijack = false
	mimic.active = true
	root.add_child(mimic)
	mimic.global_position = Vector3(0, 0, 0)
	(ctx["nodes"] as Array).append_array([p1, p2, p5, mimic])
	gs.set("player_nodes", {1: p1, 2: p2, 5: p5})
	gs.set("phase", "facility")
	gs.set("scene_id", "facility")
	gs.set("floor_depth", 3)
	gs.set("run_active", false)
	# Death order: Cole dies first, then Mira (most recent).
	ai.call("_build_director_state")
	(roster[4] as Dictionary)["alive"] = false
	ai.call("_build_director_state")
	(roster[3] as Dictionary)["alive"] = false
	var st_dead: Dictionary = ai.call("_build_director_state") as Dictionary
	_check((ai.get("_dead_order") as Array) == [dead_older, dead_recent], "death order tracked oldest→most recent (Cole then Mira)", str(ai.get("_dead_order")))
	var st_players: Array = st_dead.get("players", []) as Array
	_check(st_players.size() == 3 and (st_dead.get("dead_players", []) as Array).size() == 2 and (st_dead.get("mimics", []) as Array).size() == 1, "director state: 3 alive, 2 dead, 1 active Mimic", "%d/%d/%d" % [st_players.size(), (st_dead.get("dead_players", []) as Array).size(), (st_dead.get("mimics", []) as Array).size()])
	var iso_ok: bool = false
	for p_v in st_players:
		if int((p_v as Dictionary).get("peer_id", 0)) == 5:
			iso_ok = bool((p_v as Dictionary).get("isolated", false))
	_check(iso_ok, "state marks Kai (40 m away from the others) as isolated")

	var whisper_match: String = "/ai/run/@cf/openai/whisper-large-v3-turbo"
	mock.set_route(whisper_match, 200, "application/json", _mock_whisper_body("help me i found the power cells", [{"start": 0.0, "end": 0.45, "text": "help me"}, {"start": 0.45, "end": 1.0, "text": "i found the power cells"}]), 250)
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "silent"}), 0)
	mock.set_route("/synthesize", 200, "audio/wav", _make_wav_bytes(0.4), 0)
	var tdone_probe: HistoryProbe = HistoryProbe.new()
	var tfail_probe: HistoryProbe = HistoryProbe.new()
	var tprobe: HistoryProbe = HistoryProbe.new()
	ai.connect("transcription_done", Callable(tdone_probe, "on_sig"))
	ai.connect("transcription_failed", Callable(tfail_probe, "on_sig"))
	vp.connect("clip_transcribed", Callable(tprobe, "on_sig"))
	(ctx["ai_connections"] as Array).append_array([[tdone_probe, "on_sig", "transcription_done"], [tfail_probe, "on_sig", "transcription_failed"]])
	(ctx["vp_connections"] as Array).append([tprobe, "on_sig", "clip_transcribed"])
	ai.set("whisper_test_url_override", "http://127.0.0.1:%d" % mock.port)
	var saved_ok: bool = bool(ai.call("save_settings", {
		"cloudflare_account_id": "acc_mock_1", "cloudflare_api_token": "tok_mock_1", "whisper_enabled": true,
		"llm_endpoint_url": "http://127.0.0.1:%d/v1" % mock.port, "llm_api_key": "llm_key_mock", "llm_model": "mock-model", "llm_enabled": true,
		"tts_provider": "local_http", "tts_url": "http://127.0.0.1:%d" % mock.port, "tts_api_key": "", "tts_model": "f5-tts", "tts_timeout_sec": 12.0,
		"director_enabled": true, "director_interval_sec": 3.0,
	}))
	_check(saved_ok and bool(ai.call("is_whisper_configured")) and bool(ai.call("is_llm_configured")), "mock director settings saved (Whisper + LLM + TTS endpoints on loopback mock)")

	# ======================= U. Unconfigured host degrades gracefully (no HTTP) ==========
	var closed_cfg: int = _reserve_then_close_port()
	var req_before_u: int = mock.total_requests
	var acts_before_u: int = mimic.actions.size()
	ai.call("save_settings", {"cloudflare_account_id": "", "cloudflare_api_token": "", "llm_endpoint_url": "", "llm_api_key": "", "tts_url": "http://127.0.0.1:%d" % closed_cfg})
	_check(not bool(ai.call("is_whisper_configured")) and not bool(ai.call("is_llm_configured")), "unconfigured host settings report whisper/llm not configured")
	var unconf_cal: Dictionary = vp.call("register_calibration_clip", _make_samples(0.3, 170.0)) as Dictionary
	var unconf_id: String = str(unconf_cal.get("clip_id", ""))
	var unconf_done_false: bool = await _mock_pump(func() -> bool: return _has_call(tdone_probe, 0, unconf_id), 1.5)
	var tu0: int = Time.get_ticks_msec()
	ai.call("request_director_action", "timer", {})
	var unconf_action: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_before_u + 1 and not bool(ai.get("_director_busy")), 3.0)
	var dt_unconf: int = Time.get_ticks_msec() - tu0
	var act_u: Dictionary = (mimic.actions[acts_before_u] as Dictionary).get("action", {}) as Dictionary if unconf_action else {}
	_check(unconf_done_false and _has_call(tdone_probe, 1, false), "unconfigured host: queued transcription finishes gracefully (done=false) without HTTP")
	_check(unconf_action and str(act_u.get("clip_id", "")) == "" and str(act_u.get("line", "")) != "" and int(act_u.get("target_peer", 0)) == 5 and str(act_u.get("voice_uuid", "")) == dead_recent, "unconfigured host: heuristic action delivered subtitle-only (isolated target + most recent dead voice)")
	_check(dt_unconf < 1500, "unconfigured host: refused local TTS fast-fails the action (< 1.5 s)", "%d ms" % dt_unconf)
	_check(mock.total_requests == req_before_u, "unconfigured host: zero HTTP requests (Whisper/LLM/TTS mock endpoints untouched)", "delta=%d" % (mock.total_requests - req_before_u))
	ai.call("save_settings", {"cloudflare_account_id": "acc_mock_1", "cloudflare_api_token": "tok_mock_1", "llm_endpoint_url": "http://127.0.0.1:%d/v1" % mock.port, "llm_api_key": "llm_key_mock", "tts_url": "http://127.0.0.1:%d" % mock.port})
	ai.call("queue_transcription", unconf_id)
	var unconf_tx: bool = await _mock_pump(func() -> bool: return bool((vp.call("get_clip_meta", unconf_id) as Dictionary).get("transcribed", false)), 3.0)
	_check(unconf_tx, "clip queued while unconfigured transcribes once Whisper settings are restored")

	# ======================= A. Whisper transcription + queue ============================
	var cal: Dictionary = vp.call("register_calibration_clip", _make_samples(0.5, 190.0)) as Dictionary
	var cal_id: String = str(cal.get("clip_id", ""))
	var cal_done: bool = await _mock_pump(func() -> bool: return bool((vp.call("get_clip_meta", cal_id) as Dictionary).get("transcribed", false)), 4.0)
	var cal_meta: Dictionary = vp.call("get_clip_meta", cal_id) as Dictionary
	_check(cal_done and str(cal_meta.get("text", "")) == "help me i found the power cells" and (cal_meta.get("segments", []) as Array).size() == 2 and bool(cal_meta.get("transcribed", false)), "calibration clip queued → transcribed through mock Whisper with segments", str(cal_meta.get("text", "")))
	var cal_segs: Array = cal_meta.get("segments", []) as Array
	if cal_segs.size() == 2:
		var s0: Dictionary = cal_segs[0] as Dictionary
		var s1: Dictionary = cal_segs[1] as Dictionary
		_check(is_equal_approx(float(s0.get("start", -1.0)), 0.0) and is_equal_approx(float(s0.get("end", -1.0)), 0.45) and str(s1.get("text", "")) == "i found the power cells", "Whisper segment timing/text preserved (start/end/text)", str(cal_segs))
	_check(FileAccess.file_exists("user://voice_pool/%s/manifest.json" % host_uuid) and FileAccess.get_file_as_string("user://voice_pool/%s/manifest.json" % host_uuid).find("help me i found the power cells") != -1, "transcript persisted to manifest.json on disk")
	_check(_has_call(tdone_probe, 0, cal_id) and _has_call(tdone_probe, 1, true), "transcription_done(cal_id, true) emitted")
	_check(_has_call(tprobe, 0, cal_id) and _has_call(tprobe, 1, "help me i found the power cells"), "clip_transcribed carries clip id + transcript text")
	var wreq: Dictionary = mock.last(whisper_match)
	var wheaders: Dictionary = wreq.get("headers", {}) as Dictionary
	_check(str(wreq.get("method", "")) == "POST" and str(wreq.get("path", "")) == "/client/v4/accounts/acc_mock_1/ai/run/@cf/openai/whisper-large-v3-turbo", "Whisper POST hits the exact Cloudflare account path (mock origin)", str(wreq.get("path", "")))
	_check(str(wheaders.get("authorization", "")) == "Bearer tok_mock_1", "Whisper Authorization: Bearer <token> header sent", str(wheaders.get("authorization", "")))
	var wct: String = str(wheaders.get("content-type", ""))
	_check(wct.begins_with("multipart/form-data; boundary=") and wct.length() > 40, "Whisper multipart Content-Type with boundary", wct)
	var wbody: PackedByteArray = wreq.get("body", PackedByteArray()) as PackedByteArray
	var wboundary: String = wct.substr(wct.find("boundary=") + 9)
	_check(_mock_bytes_contain(wbody, "--" + wboundary + "\r\n") and _mock_bytes_contain(wbody, "--" + wboundary + "--\r\n"), "Whisper multipart body uses the declared boundary")
	_check(_mock_bytes_contain(wbody, "Content-Disposition: form-data; name=\"file\"; filename=\"clip.wav\"\r\nContent-Type: audio/wav\r\n\r\nRIFF"), "Whisper multipart file field clip.wav (audio/wav) with raw WAV bytes")
	_check(_mock_bytes_contain(wbody, "Content-Disposition: form-data; name=\"task\"\r\n\r\ntranscribe\r\n") and _mock_bytes_contain(wbody, "Content-Disposition: form-data; name=\"vad_filter\"\r\n\r\ntrue\r\n"), "Whisper multipart includes task=transcribe and vad_filter=true")

	# Queue: 3 clips created in one frame → at most 2 Whisper requests in flight.
	mock.set_route(whisper_match, 200, "application/json", _mock_whisper_body("help me i found the power cells", [{"start": 0.0, "end": 0.45, "text": "help me"}, {"start": 0.45, "end": 0.5, "text": "i found the power cells"}]), 400)
	await _mock_pump(func() -> bool: return mock.held == 0, 1.0)
	mock.max_held = 0
	var whisper_before: int = mock.count(whisper_match)
	var qids: Array = []
	for i in range(3):
		var qm: Dictionary = vp.call("add_local_clip", _make_samples(0.3, 180.0 + float(i) * 15.0), {"purpose": "manual"}, "immediate") as Dictionary
		qids.append(str(qm.get("clip_id", "")))
	ai.call("queue_transcription", str(qids[0]))  # duplicate while queued/in-flight → must be ignored
	var q_done: bool = await _mock_pump(Callable(self, "_mock_all_transcribed").bind(vp, qids), 5.0)
	_check(q_done, "3 clips queued in one frame all transcribed by mock Whisper", str(qids))
	_check(mock.max_held == 2, "transcription queue keeps at most 2 Whisper requests in flight", str(mock.max_held))
	_check(mock.count(whisper_match) == whisper_before + 3, "duplicate queue_transcription ignored (exactly 3 Whisper requests)", "%d → %d" % [whisper_before, mock.count(whisper_match)])
	_check((ai.get("_transcribe_inflight") as Dictionary).is_empty() and (ai.get("_transcribe_queue") as Array).is_empty() and (ai.get("_transcribe_enqueued") as Dictionary).is_empty(), "transcription queue drained after batch")

	# Whisper HTTP 500: retried once after ~1 s, then graceful failure.
	mock.set_route(whisper_match, 500, "application/json", JSON.stringify({"success": false, "errors": [{"message": "mock upstream error"}]}).to_utf8_buffer(), 0)
	var whisper_before_500: int = mock.count(whisper_match)
	var tfail_before: int = tfail_probe.calls.size()
	var fail_clip: Dictionary = vp.call("add_local_clip", _make_samples(0.3, 210.0), {"purpose": "manual"}, "immediate") as Dictionary
	var fail_id: String = str(fail_clip.get("clip_id", ""))
	var failed_seen: bool = await _mock_pump(func() -> bool: return _has_call(tfail_probe, 0, fail_id), 4.0)
	var fail_meta: Dictionary = vp.call("get_clip_meta", fail_id) as Dictionary
	_check(failed_seen and tfail_probe.calls.size() == tfail_before + 1 and not bool(fail_meta.get("transcribed", true)), "Whisper HTTP 500 → transcription_failed emitted, clip stays untranscribed")
	_check(mock.count(whisper_match) == whisper_before_500 + 2, "Whisper HTTP error retried exactly once (2 requests total)", "%d → %d" % [whisper_before_500, mock.count(whisper_match)])
	_check(_has_call(tdone_probe, 0, fail_id) and _has_call(tdone_probe, 1, false), "transcription_done(clip_id, false) emitted after retry exhaustion")
	_check(not (ai.get("_transcribe_enqueued") as Dictionary).has(fail_id) and (ai.get("_transcribe_inflight") as Dictionary).is_empty(), "queue clean after retry exhaustion")
	mock.set_route(whisper_match, 200, "application/json", _mock_whisper_body("come out come out", [{"start": 0.0, "end": 0.5, "text": "come out"}, {"start": 0.5, "end": 1.0, "text": "come out"}]), 0)

	# ======================= B. LLM decision + hybrid voice pipeline ======================
	# B1: LLM action with a new line → coverage 0 → TTS mock WAV → generated clip (+0.35 s grace).
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "lure", "target_peer": 5, "mode": "proximity", "line": "the lights are lying to you", "voice_uuid": dead_older, "duration": 3.0, "extra_hint": "ignore me"}), 0)
	var llm_before_1: int = mock.count("/chat/completions")
	var tts_before_1: int = mock.count("/synthesize")
	var acts_b1: int = mimic.actions.size()
	var t1: int = Time.get_ticks_msec()
	ai.call("request_director_action", "timer", {})
	var b1_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_b1 + 1 and not bool(ai.get("_director_busy")), 5.0)
	var dt_tts: int = Time.get_ticks_msec() - t1
	_check(b1_done and mimic.actions.size() == acts_b1 + 1, "LLM action delivered to Mimic (TTS success path)", str(mimic.actions.size()))
	var act1: Dictionary = (mimic.actions[acts_b1] as Dictionary).get("action", {}) as Dictionary if b1_done else {}
	var clip1: String = str(act1.get("clip_id", ""))
	_check(str(act1.get("type", "")) == "lure" and int(act1.get("target_peer", 0)) == 5 and str(act1.get("mode", "")) == "proximity" and is_equal_approx(float(act1.get("duration", 0.0)), 3.0), "LLM action validated/forwarded (type/target/mode/duration)", str(act1))
	_check(str(act1.get("line", "")) == "the lights are lying to you" and str(act1.get("voice_uuid", "")) == dead_recent and str(act1.get("display_name", "")) == "Mira", "LLM line kept; voice overridden to most recent dead voice (Mira) + display_name", str(act1.get("voice_uuid", "")))
	_check(not act1.has("extra_hint"), "unknown LLM keys are not forwarded to the Mimic")
	_check(dt_tts >= 340 and dt_tts < 2500, "generated clip waits ~0.35 s grace before Mimic delivery", "%d ms" % dt_tts)
	_check(mock.count("/chat/completions") == llm_before_1 + 1 and mock.count("/synthesize") == tts_before_1 + 1, "one LLM request + one TTS request for B1")
	var llm_req: Dictionary = mock.last("/chat/completions")
	var llm_headers: Dictionary = llm_req.get("headers", {}) as Dictionary
	_check(str(llm_req.get("method", "")) == "POST" and str(llm_req.get("path", "")) == "/v1/chat/completions" and str(llm_headers.get("authorization", "")) == "Bearer llm_key_mock", "LLM POST /v1/chat/completions with Bearer key", str(llm_req.get("path", "")))
	var llm_body: Dictionary = _mock_req_json(llm_req)
	_check(str(llm_body.get("model", "")) == "mock-model" and is_equal_approx(float(llm_body.get("temperature", 0.0)), 0.8) and int(llm_body.get("max_tokens", 0)) == 300, "LLM body model/temperature 0.8/max_tokens 300", str(llm_body.keys()))
	var llm_msgs: Array = llm_body.get("messages", []) as Array
	_check(llm_msgs.size() == 2 and str((llm_msgs[0] as Dictionary).get("role", "")) == "system" and str((llm_msgs[1] as Dictionary).get("role", "")) == "user", "LLM request carries system + user messages")
	var llm_user: String = str((llm_msgs[1] as Dictionary).get("content", "")) if llm_msgs.size() >= 2 else ""
	var llm_state: Dictionary = _m_state_from_user_content(llm_user)
	_check((llm_state.get("players", []) as Array).size() == 3 and (llm_state.get("dead_players", []) as Array).size() == 2 and (llm_state.get("mimics", []) as Array).size() == 1 and int(llm_state.get("floor", 0)) == 3, "LLM user state: floor 3, 3 alive, 2 dead, 1 mimic", str(llm_state.keys()))
	_check(llm_user.find("Kai") != -1 and llm_user.find("Mira") != -1 and llm_user.find("_mimic_nodes") == -1, "LLM prompt includes roster names and excludes internal keys")
	var tts_req: Dictionary = mock.last("/synthesize")
	_check(str(tts_req.get("path", "")) == "/synthesize" and not (tts_req.get("headers", {}) as Dictionary).has("authorization"), "local_http TTS POST /synthesize without Authorization when key empty")
	var tts_body: Dictionary = _mock_req_json(tts_req)
	_check(str(tts_body.get("text", "")) == "the lights are lying to you" and str(tts_body.get("voice_id", "")) == dead_recent and str(tts_body.get("format", "")) == "wav", "TTS request body: text, voice_id = dead voice, format wav", str(tts_body.keys()))
	var clip1_meta: Dictionary = vp.call("get_clip_meta", clip1) as Dictionary
	_check(clip1 != "" and str(clip1_meta.get("uuid", "")) == dead_recent and str(clip1_meta.get("source", "")) == "generated" and str(clip1_meta.get("purpose", "")) == "generated" and str(clip1_meta.get("text", "")) == "the lights are lying to you" and bool(clip1_meta.get("transcribed", false)), "TTS clip persisted permanently (source generated, purpose generated, text, dead uuid)", str(clip1_meta.get("source", "")))
	_check((clip1_meta.get("segments", []) as Array).size() == 6 and is_equal_approx(float(clip1_meta.get("duration", 0.0)), 0.4), "generated clip has 6 synthetic word segments over 0.4 s", "%d segs / %.2f s" % [(clip1_meta.get("segments", []) as Array).size(), float(clip1_meta.get("duration", 0.0))])
	_check(FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [dead_recent, clip1]) and _vp_samples(vp, clip1).size() == 6400, "generated TTS clip WAV stored + decodes to 6400 samples", str(_vp_samples(vp, clip1).size()))
	_check(FileAccess.file_exists("user://voice_pool/%s/manifest.json" % dead_recent) and FileAccess.get_file_as_string("user://voice_pool/%s/manifest.json" % dead_recent).find(clip1) != -1, "generated clip listed in dead-voice manifest.json")
	var last_a1: Dictionary = ai.call("get_last_action") as Dictionary
	_check(str(last_a1.get("clip_id", "")) == clip1 and int(last_a1.get("target_peer", 0)) == 5, "get_last_action returns the delivered action")

	# B2: exact pooled transcript → full_clip_id reuse, no TTS, no grace delay.
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "lure", "target_peer": 5, "mode": "proximity", "line": "The lights are lying to you!", "voice_uuid": alive_kai, "duration": 3.0}), 0)
	var acts_b2: int = mimic.actions.size()
	var tts_before_2: int = mock.count("/synthesize")
	var t2: int = Time.get_ticks_msec()
	ai.call("request_director_action", "timer", {})
	var b2_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_b2 + 1 and not bool(ai.get("_director_busy")), 4.0)
	var dt_reuse: int = Time.get_ticks_msec() - t2
	var act2: Dictionary = (mimic.actions[acts_b2] as Dictionary).get("action", {}) as Dictionary if b2_done else {}
	_check(b2_done and str(act2.get("clip_id", "")) == clip1 and dt_reuse < 300, "pooled transcript exact match reuses existing clip instantly (no grace delay)", "clip=%s dt=%d ms" % [str(act2.get("clip_id", "")), dt_reuse])
	_check(mock.count("/synthesize") == tts_before_2 and _vp_clip_count(vp, dead_recent) == 1, "full-clip reuse makes no TTS call and creates no new clip")
	_check(str(act2.get("voice_uuid", "")) == dead_recent and str(act2.get("display_name", "")) == "Mira", "full-clip reuse keeps most recent dead voice (not target/LLM voice)")

	# B3: reordered words (not a transcript substring) → AudioSplicer word splice creates a clip.
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "ambush", "target_peer": 5, "mode": "proximity", "line": "lying lights are the", "voice_uuid": dead_recent, "duration": 2.5}), 0)
	var acts_b3: int = mimic.actions.size()
	var tts_before_3: int = mock.count("/synthesize")
	var t3: int = Time.get_ticks_msec()
	ai.call("request_director_action", "timer", {})
	var b3_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_b3 + 1 and not bool(ai.get("_director_busy")), 5.0)
	var dt_splice: int = Time.get_ticks_msec() - t3
	var act3: Dictionary = (mimic.actions[acts_b3] as Dictionary).get("action", {}) as Dictionary if b3_done else {}
	var clip2: String = str(act3.get("clip_id", ""))
	var clip2_meta: Dictionary = vp.call("get_clip_meta", clip2) as Dictionary
	_check(b3_done and clip2 != "" and clip2 != clip1 and mock.count("/synthesize") == tts_before_3, "word splice creates a new clip without TTS", "clip=%s tts_delta=%d" % [clip2, mock.count("/synthesize") - tts_before_3])
	_check(str(clip2_meta.get("source", "")) == "spliced" and str(clip2_meta.get("purpose", "")) == "generated" and str(clip2_meta.get("uuid", "")) == dead_recent and str(clip2_meta.get("text", "")) == "lying lights are the" and (clip2_meta.get("segments", []) as Array).size() == 4, "spliced clip metadata: source spliced, purpose generated, text, 4 synthetic segments", str(clip2_meta.get("source", "")))
	_check(dt_splice >= 340 and dt_splice < 2500, "spliced clip also waits ~0.35 s grace before Mimic delivery", "%d ms" % dt_splice)
	_check(str(act3.get("type", "")) == "ambush" and is_equal_approx(float(act3.get("duration", 0.0)), 2.5) and _vp_samples(vp, clip2).size() >= 4 * 960 + 3 * 640, "spliced clip audio has >= 4 min-length words + 3 gaps", str(_vp_samples(vp, clip2).size()))

	# B4: coverage 0 → TTS fallback creates another generated clip.
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "speak", "target_peer": 2, "mode": "proximity", "line": "xylophone zebra quantum", "duration": 3.0}), 0)
	var acts_b4: int = mimic.actions.size()
	var tts_before_4: int = mock.count("/synthesize")
	ai.call("request_director_action", "timer", {})
	var b4_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_b4 + 1 and not bool(ai.get("_director_busy")), 5.0)
	var act4: Dictionary = (mimic.actions[acts_b4] as Dictionary).get("action", {}) as Dictionary if b4_done else {}
	var clip3: String = str(act4.get("clip_id", ""))
	var clip3_meta: Dictionary = vp.call("get_clip_meta", clip3) as Dictionary
	_check(b4_done and clip3 != "" and clip3 != clip1 and clip3 != clip2 and mock.count("/synthesize") == tts_before_4 + 1, "coverage < 0.6 falls back to TTS and persists a new clip")
	_check(str(clip3_meta.get("source", "")) == "generated" and str(clip3_meta.get("text", "")) == "xylophone zebra quantum" and str(clip3_meta.get("uuid", "")) == dead_recent, "TTS fallback clip stored as generated with line text under dead voice uuid")

	# B5: TTS endpoint refused → fast-fail → subtitle-only action (clip_id "") well under timeout.
	var closed_tts: int = _reserve_then_close_port()
	_check(closed_tts > 0, "reserved closed loopback port for the refused-TTS action", str(closed_tts))
	ai.call("save_settings", {"tts_url": "http://127.0.0.1:%d" % closed_tts})
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "radio_hijack", "target_peer": 2, "mode": "radio", "line": "midnight corridor whispers", "duration": 3.5}), 0)
	var acts_b5: int = mimic.actions.size()
	var tts_before_5: int = mock.count("/synthesize")
	var clips_before_5: int = _vp_clip_count(vp, dead_recent)
	var t5: int = Time.get_ticks_msec()
	ai.call("request_director_action", "timer", {})
	var b5_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_b5 + 1 and not bool(ai.get("_director_busy")), 5.0)
	var dt_refused: int = Time.get_ticks_msec() - t5
	var act5: Dictionary = (mimic.actions[acts_b5] as Dictionary).get("action", {}) as Dictionary if b5_done else {}
	_check(b5_done and str(act5.get("clip_id", "")) == "" and str(act5.get("line", "")) == "midnight corridor whispers", "refused TTS → subtitle-only action with clip_id \"\" and full line", str(act5.get("clip_id", "")))
	_check(dt_refused < 1500, "refused TTS fast-fails the whole director action (< 1.5 s, not the 12 s timeout)", "%d ms" % dt_refused)
	_check(mock.count("/synthesize") == tts_before_5 and _vp_clip_count(vp, dead_recent) == clips_before_5, "refused TTS creates no clip and hits the mock TTS zero times")
	_check(str(act5.get("mode", "")) == "radio" and str(act5.get("type", "")) == "radio_hijack" and str(act5.get("display_name", "")) == "Mira", "subtitle-only action keeps type/mode/display_name")
	ai.call("save_settings", {"tts_url": "http://127.0.0.1:%d" % mock.port})

	# B6: overlapping triggers → one LLM request at a time; LLM "silent" → no Mimic action.
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_raw(JSON.stringify({"type": "silent"})), 300)
	var llm_before_6: int = mock.count("/chat/completions")
	var acts_b6: int = mimic.actions.size()
	ai.call("request_director_action", "timer", {})
	ai.call("request_director_action", "timer", {})
	ai.call("request_director_action", "live_speech", {"text": "overlap"})
	var b6_done: bool = await _mock_pump(func() -> bool: return not bool(ai.get("_director_busy")) and mock.count("/chat/completions") > llm_before_6, 4.0)
	await _mock_wait(0.15)
	_check(b6_done and mock.count("/chat/completions") == llm_before_6 + 1, "overlapping triggers issue exactly one LLM request (no overlap)", "%d → %d" % [llm_before_6, mock.count("/chat/completions")])
	_check(mimic.actions.size() == acts_b6, "LLM {\"type\":\"silent\"} produces no Mimic action")
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_raw(JSON.stringify({"type": "silent"})), 0)

	# B7: LLM returns non-JSON prose → heuristic fallback.
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_raw("I cannot output JSON right now, sorry!"), 0)
	var llm_before_7: int = mock.count("/chat/completions")
	var acts_b7: int = mimic.actions.size()
	ai.call("request_director_action", "timer", {})
	var b7_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_b7 + 1 and not bool(ai.get("_director_busy")), 5.0)
	var act7: Dictionary = (mimic.actions[acts_b7] as Dictionary).get("action", {}) as Dictionary if b7_done else {}
	_check(b7_done and mock.count("/chat/completions") == llm_before_7 + 1, "invalid LLM reply still yields a delivered fallback action")
	_check(["speak", "lure", "ambush", "radio_hijack"].has(str(act7.get("type", ""))) and int(act7.get("target_peer", 0)) == 5 and str(act7.get("voice_uuid", "")) == dead_recent and str(act7.get("display_name", "")) == "Mira", "heuristic fallback picks isolated player (Kai) + most recent dead voice (Mira)", str(act7))
	var act7_line: String = str(act7.get("line", ""))
	_check(act7_line != "" and act7_line.split(" ", false).size() <= 16 and act7_line.length() <= 160, "heuristic fallback line is a bounded in-theme line", act7_line)

	# B8: LLM HTTP 500 → heuristic fallback.
	mock.set_route("/chat/completions", 500, "application/json", JSON.stringify({"error": {"message": "mock upstream failure"}}).to_utf8_buffer(), 0)
	var llm_before_8: int = mock.count("/chat/completions")
	var acts_b8: int = mimic.actions.size()
	ai.call("request_director_action", "timer", {})
	var b8_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_b8 + 1 and not bool(ai.get("_director_busy")), 5.0)
	var act8: Dictionary = (mimic.actions[acts_b8] as Dictionary).get("action", {}) as Dictionary if b8_done else {}
	_check(b8_done and mock.count("/chat/completions") == llm_before_8 + 1 and int(act8.get("target_peer", 0)) == 5 and str(act8.get("voice_uuid", "")) == dead_recent, "LLM HTTP 500 → heuristic fallback delivered (isolated target + dead voice)", str(act8))
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "silent"}), 0)

	# ======================= C. Live gating recheck =====================================
	var live_gate_action: Dictionary = {"type": "radio_hijack", "target_peer": 2, "mode": "radio", "line": "the lights are lying to you", "duration": 3.0}
	mock.set_route(whisper_match, 200, "application/json", _mock_whisper_body("come out come out", [{"start": 0.0, "end": 0.15, "text": "come out"}, {"start": 0.15, "end": 0.3, "text": "come out"}]), 0)
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action(live_gate_action), 0)
	var live_seen: Dictionary = {}
	# C1: far snippet, radio=false, no hijack → not gated → deferred, no live response.
	var whisper_before_c1: int = mock.count(whisper_match)
	var live1: Dictionary = _submit_live_and_find(vp, host_uuid, live_seen, _make_wav_bytes(0.3), {"purpose": "live", "speaker_uuid": host_uuid, "speaker_name": "Host", "radio": false, "position": Vector3(30, 0, 30)})
	var c1_id: String = str(live1.get("clip_id", ""))
	_check(c1_id != "" and str(live1.get("purpose", "")) == "live" and str(live1.get("text", "")) == "" and not bool(live1.get("transcribed", true)), "live snippet saved as untranscribed live clip", c1_id)
	var c1_leak: bool = false
	for rk in ["radio", "position", "speaker_name", "speaker_uuid"]:
		if live1.has(rk):
			c1_leak = true
	_check(not c1_leak, "host strips runtime gating meta before persisting live clip", str(live1.keys()))
	var llm_before_c1: int = mock.count("/chat/completions")
	var acts_before_c1: int = mimic.actions.size()
	await _mock_wait(0.5)
	_check(mimic.actions.size() == acts_before_c1 and mock.count("/chat/completions") == llm_before_c1 and mock.count(whisper_match) == whisper_before_c1, "far snippet (30,30) from a Mimic with 10 m hearing → no live response, no transcription")
	_check((ai.get("_deferred_harvest") as Array).has(c1_id) and not (ai.get("_live_pending") as Dictionary).has(c1_id), "non-gated live clip deferred to Airlock harvest", str(ai.get("_deferred_harvest")))

	# C2: near snippet (3 m) → gated live → Whisper → live director action.
	var whisper_before_c2: int = mock.count(whisper_match)
	var llm_before_c2: int = mock.count("/chat/completions")
	var acts_before_c2: int = mimic.actions.size()
	var live2: Dictionary = _submit_live_and_find(vp, host_uuid, live_seen, _make_wav_bytes(0.3), {"purpose": "live", "speaker_uuid": host_uuid, "speaker_name": "Host", "radio": false, "position": Vector3(3, 0, 0)})
	var c2_id: String = str(live2.get("clip_id", ""))
	var c2_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_before_c2 + 1 and not bool(ai.get("_director_busy")), 5.0)
	var c2_meta: Dictionary = vp.call("get_clip_meta", c2_id) as Dictionary
	_check(c2_done and c2_id != "" and c2_id != c1_id, "near snippet (3 m from active Mimic) is gated live and drives a director action")
	_check(str(c2_meta.get("text", "")) == "come out come out" and bool(c2_meta.get("transcribed", false)) and (c2_meta.get("segments", []) as Array).size() == 2, "gated live clip transcribed through mock Whisper (2 segments)", str(c2_meta.get("text", "")))
	_check(mock.count(whisper_match) == whisper_before_c2 + 1 and mock.count("/chat/completions") == llm_before_c2 + 1, "one Whisper request + one LLM request for the gated live snippet")
	_check(not (ai.get("_deferred_harvest") as Array).has(c2_id) and not (ai.get("_live_pending") as Dictionary).has(c2_id), "gated live clip leaves pending/deferred state after handling")
	var llm_body_c2: Dictionary = _mock_req_json(mock.last("/chat/completions"))
	var msgs_c2: Array = llm_body_c2.get("messages", []) as Array
	var state_c2: Dictionary = _m_state_from_user_content(str((msgs_c2[1] as Dictionary).get("content", ""))) if msgs_c2.size() >= 2 else {}
	var ctx_c2: Dictionary = state_c2.get("live_context", {}) as Dictionary
	var recent_c2: Array = state_c2.get("recent_speech", []) as Array
	_check(str(state_c2.get("trigger", "")) == "live_speech" and str(ctx_c2.get("text", "")) == "come out come out" and bool(ctx_c2.get("radio", false)) == false and str(ctx_c2.get("speaker_name", "")) == "Host", "LLM live context carries transcript, radio=false, speaker name, trigger=live_speech", str(ctx_c2))
	_check(recent_c2.size() >= 1 and str(recent_c2[recent_c2.size() - 1]) == "come out come out", "recent_speech records the live transcript", str(recent_c2))
	var act_c2: Dictionary = (mimic.actions[acts_before_c2] as Dictionary).get("action", {}) as Dictionary
	_check(str(act_c2.get("clip_id", "")) == clip1 and str(act_c2.get("voice_uuid", "")) == dead_recent, "live-driven action reuses pooled clip + most recent dead voice", str(act_c2.get("clip_id", "")))

	# C3: radio PTT + hijacking Mimic → gated live regardless of distance.
	mimic.radio_hijack = true
	mock.set_route(whisper_match, 200, "application/json", _mock_whisper_body("anyone out there", [{"start": 0.0, "end": 1.0, "text": "anyone out there"}]), 0)
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "radio_hijack", "target_peer": 2, "mode": "radio", "line": "the lights are lying to you", "duration": 3.5}), 0)
	var whisper_before_c3: int = mock.count(whisper_match)
	var llm_before_c3: int = mock.count("/chat/completions")
	var acts_before_c3: int = mimic.actions.size()
	var live3: Dictionary = _submit_live_and_find(vp, host_uuid, live_seen, _make_wav_bytes(0.3), {"purpose": "live", "speaker_uuid": host_uuid, "speaker_name": "Host", "radio": true, "position": Vector3(500, 0, 500)})
	var c3_id: String = str(live3.get("clip_id", ""))
	var c3_done: bool = await _mock_pump(func() -> bool: return mimic.actions.size() >= acts_before_c3 + 1 and not bool(ai.get("_director_busy")), 5.0)
	var c3_meta: Dictionary = vp.call("get_clip_meta", c3_id) as Dictionary
	var llm_body_c3: Dictionary = _mock_req_json(mock.last("/chat/completions"))
	var msgs_c3: Array = llm_body_c3.get("messages", []) as Array
	var state_c3: Dictionary = _m_state_from_user_content(str((msgs_c3[1] as Dictionary).get("content", ""))) if msgs_c3.size() >= 2 else {}
	var ctx_c3: Dictionary = state_c3.get("live_context", {}) as Dictionary
	_check(c3_done and mock.count(whisper_match) == whisper_before_c3 + 1 and mock.count("/chat/completions") == llm_before_c3 + 1 and str(c3_meta.get("text", "")) == "anyone out there", "radio snippet + hijacking Mimic is gated live even 700 m away (transcribed)")
	_check(bool(ctx_c3.get("radio", false)) == true and str(ctx_c3.get("text", "")) == "anyone out there" and str(state_c3.get("trigger", "")) == "live_speech", "LLM live context marks radio=true with the radio transcript", str(ctx_c3))
	var act_c3: Dictionary = (mimic.actions[acts_before_c3] as Dictionary).get("action", {}) as Dictionary
	_check(str(act_c3.get("mode", "")) == "radio" and str(act_c3.get("voice_uuid", "")) == dead_recent and str(act_c3.get("display_name", "")) == "Mira", "radio-hijack action delivered with dead voice + radio mode", str(act_c3))

	# C4: radio=false (walkie off / no PTT) far snippet is NOT gated even while a Mimic hijacks.
	var whisper_before_c4: int = mock.count(whisper_match)
	var llm_before_c4: int = mock.count("/chat/completions")
	var acts_before_c4: int = mimic.actions.size()
	var live4: Dictionary = _submit_live_and_find(vp, host_uuid, live_seen, _make_wav_bytes(0.3), {"purpose": "live", "speaker_uuid": host_uuid, "speaker_name": "Host", "radio": false, "position": Vector3(500, 0, 500)})
	var c4_id: String = str(live4.get("clip_id", ""))
	await _mock_wait(0.5)
	_check(mimic.actions.size() == acts_before_c4 and mock.count("/chat/completions") == llm_before_c4 and mock.count(whisper_match) == whisper_before_c4, "radio=false (walkie off / no PTT) far snippet is not gated even while a Mimic hijacks the radio")
	_check((ai.get("_deferred_harvest") as Array).has(c4_id) and not bool((vp.call("get_clip_meta", c4_id) as Dictionary).get("transcribed", true)), "radio=false far snippet stays untranscribed and deferred")

	# C5: inactive Mimic gates nothing; restore mimic, check deferred set.
	mimic.active = false
	var whisper_before_c5: int = mock.count(whisper_match)
	var acts_before_c5: int = mimic.actions.size()
	var live5: Dictionary = _submit_live_and_find(vp, host_uuid, live_seen, _make_wav_bytes(0.3), {"purpose": "live", "speaker_uuid": host_uuid, "speaker_name": "Host", "radio": true, "position": Vector3(1, 0, 0)})
	var c5_id: String = str(live5.get("clip_id", ""))
	await _mock_wait(0.5)
	_check(mimic.actions.size() == acts_before_c5 and mock.count(whisper_match) == whisper_before_c5 and (ai.get("_deferred_harvest") as Array).has(c5_id), "inactive Mimic gates nothing (radio=true, 1 m away) → deferred")
	mimic.active = true
	mimic.radio_hijack = false
	var deferred_now: Array = ai.get("_deferred_harvest") as Array
	_check(deferred_now.size() == 3 and deferred_now.has(c1_id) and deferred_now.has(c4_id) and deferred_now.has(c5_id) and not deferred_now.has(c2_id) and not deferred_now.has(c3_id), "deferred harvest holds exactly the 3 non-gated live clips", str(deferred_now))

	# ======================= D. Airlock deferred-harvest batch transcription ===========
	mock.set_route(whisper_match, 200, "application/json", _mock_whisper_body("airlock batch transcript", [{"start": 0.0, "end": 0.5, "text": "airlock batch transcript"}]), 0)
	var pend: Dictionary = vp.call("stage_harvest_clip", _make_samples(0.3, 150.0), {"speaker_name": "Host"}) as Dictionary
	var pend_id: String = str(pend.get("clip_id", ""))
	_check(pend_id != "" and int(vp.call("get_pending_count")) == 1, "pending harvest clip staged before the Airlock")
	var eligible_ids: Array = []
	for c_v in (vp.call("get_all_clips") as Array):
		var c: Dictionary = c_v as Dictionary
		if not bool(c.get("transcribed", false)) and ["calibration", "live", "harvest", "manual"].has(str(c.get("purpose", ""))):
			eligible_ids.append(str(c.get("clip_id", "")))
	_check(eligible_ids.size() == 4, "4 untranscribed eligible clips before Airlock (3 deferred live + 1 failed-Whisper clip)", str(eligible_ids.size()))
	var whisper_before_air: int = mock.count(whisper_match)
	var acts_before_air: int = mimic.actions.size()
	var llm_before_air: int = mock.count("/chat/completions")
	vp.call("begin_airlock_harvest")
	var all_to_check: Array = eligible_ids.duplicate()
	all_to_check.append(pend_id)
	var air_done: bool = await _mock_pump(Callable(self, "_mock_all_transcribed").bind(vp, all_to_check), 8.0)
	_check(air_done and int(vp.call("get_pending_count")) == 0, "begin_airlock_harvest transcribed deferred live clips + staged pending harvest clip", str(air_done))
	_check(mock.count(whisper_match) == whisper_before_air + eligible_ids.size() + 1, "Airlock batch issued one Whisper request per eligible clip", "%d → %d (expected +%d)" % [whisper_before_air, mock.count(whisper_match), eligible_ids.size() + 1])
	var air_ok: bool = true
	for cid_v in all_to_check:
		var m: Dictionary = vp.call("get_clip_meta", str(cid_v)) as Dictionary
		if str(m.get("text", "")) != "airlock batch transcript" or not bool(m.get("transcribed", false)):
			air_ok = false
	_check(air_ok, "all deferred/pending clips now carry the Airlock transcript")
	_check((ai.get("_deferred_harvest") as Array).is_empty() and (ai.get("_live_pending") as Dictionary).is_empty() and (ai.get("_transcribe_queue") as Array).is_empty() and (ai.get("_transcribe_inflight") as Dictionary).is_empty(), "AIDirector deferred/queue state empty after the Airlock batch")
	_check(mimic.actions.size() == acts_before_air and mock.count("/chat/completions") == llm_before_air, "Airlock batch transcription does not trigger live Mimic speech")
	var pend_meta: Dictionary = vp.call("get_clip_meta", pend_id) as Dictionary
	_check(str(pend_meta.get("purpose", "")) == "harvest" and str(pend_meta.get("uuid", "")) == host_uuid and FileAccess.file_exists("user://voice_pool/%s/%s.wav" % [host_uuid, pend_id]) and FileAccess.get_file_as_string("user://voice_pool/%s/manifest.json" % host_uuid).find("airlock batch transcript") != -1, "pending harvest clip promoted to host manifest with WAV + transcript on disk")
	_check(tprobe.calls.size() >= 4, "clip_transcribed emitted for Airlock batch clips", str(tprobe.calls.size()))

	# ======================= E. Timer gating =============================================
	mock.set_route("/chat/completions", 200, "application/json", _mock_llm_action({"type": "silent"}), 0)
	var llm_before_t: int = mock.count("/chat/completions")
	ai.call("_process", 10.0)
	await _mock_wait(0.2)
	_check(mock.count("/chat/completions") == llm_before_t, "director timer inactive while GameSession.run_active is false")
	gs.set("run_active", true)
	ai.call("_process", 1.0)
	await _mock_wait(0.15)
	_check(mock.count("/chat/completions") == llm_before_t, "director timer below director_interval_sec does not fire")
	ai.call("_process", 2.5)
	var timer_fired: bool = await _mock_pump(func() -> bool: return mock.count("/chat/completions") == llm_before_t + 1, 3.0)
	_check(timer_fired, "director timer fires once the interval is reached in facility (host + run_active)")
	await _mock_pump(func() -> bool: return not bool(ai.get("_director_busy")), 2.0)
	var llm_after_t: int = mock.count("/chat/completions")
	gs.set("phase", "hub")
	ai.call("_process", 10.0)
	await _mock_wait(0.25)
	_check(mock.count("/chat/completions") == llm_after_t, "director timer does not run outside phase == facility")
	gs.set("phase", "facility")
	gs.set("run_active", false)
	ai.call("_process", 10.0)
	await _mock_wait(0.2)
	_check(mock.count("/chat/completions") == llm_after_t, "director timer stops again when run_active becomes false")

	# ======================= F. Host-only guard (non-host does nothing) =================
	gs.set("phase", "menu")
	gs.set("scene_id", "main_menu")
	gs.set("run_active", false)
	nm.call("leave_game")
	await process_frame
	await process_frame
	_check(not bool(nm.call("is_host")) and not bool(nm.call("is_online")), "host lobby left → NetworkManager reports non-host")
	watch.reset()
	var req_before_h: int = mock.total_requests
	var llm_h: int = mock.count("/chat/completions")
	var whisper_h: int = mock.count(whisper_match)
	var tts_h: int = mock.count("/synthesize")
	var acts_h: int = mimic.actions.size()
	var last_h: String = JSON.stringify(ai.call("get_last_action"))
	var cfg_h: String = FileAccess.get_file_as_string(SETTINGS_PATH) if FileAccess.file_exists(SETTINGS_PATH) else ""
	var local_clip: Dictionary = vp.call("add_local_clip", _make_samples(0.25, 170.0), {"purpose": "manual"}, "immediate") as Dictionary
	var local_id: String = str(local_clip.get("clip_id", ""))
	_check(local_id != "" and bool(ai.call("is_whisper_configured")) and bool(ai.call("is_llm_configured")), "non-host still reads local settings (configured=true) and stores local clips")
	ai.call("load_settings")
	ai.call("get_settings")
	ai.call("is_whisper_configured")
	ai.call("is_llm_configured")
	ai.call("queue_transcription", local_id)
	ai.call("request_director_action", "timer", {})
	ai.call("ingest_live_snippet", {"clip_id": "c_nonhost_probe"}, _make_wav_bytes(0.2), {"radio": true, "position": Vector3(0, 0, 0)})
	gs.set("phase", "facility")
	gs.set("run_active", true)
	ai.call("_process", 50.0)
	await _mock_wait(0.8)
	gs.set("run_active", false)
	_check(mock.total_requests == req_before_h and mock.count("/chat/completions") == llm_h and mock.count(whisper_match) == whisper_h and mock.count("/synthesize") == tts_h, "non-host: zero HTTP requests to the Whisper / LLM / TTS mocks", "request delta=%d" % (mock.total_requests - req_before_h))
	_check(watch.max_http == 0 and watch.total_http == 0 and _mock_count_http_requests() == 0, "non-host: no HTTPRequest node created on any frame", "max=%d total=%d" % [watch.max_http, watch.total_http])
	_check(mimic.actions.size() == acts_h and JSON.stringify(ai.call("get_last_action")) == last_h, "non-host: no director action / Mimic delivery")
	_check(not bool((vp.call("get_clip_meta", local_id) as Dictionary).get("transcribed", true)), "non-host: local clip stays untranscribed (queue_transcription ignored)")
	_check((ai.get("_transcribe_enqueued") as Dictionary).is_empty() and (ai.get("_transcribe_inflight") as Dictionary).is_empty() and (ai.get("_transcribe_queue") as Array).is_empty() and (ai.get("_live_pending") as Dictionary).is_empty() and not bool(ai.get("_director_busy")), "non-host: AIDirector queues / pending / busy untouched")
	_check((FileAccess.get_file_as_string(SETTINGS_PATH) if FileAccess.file_exists(SETTINGS_PATH) else "") == cfg_h, "non-host: settings reads never rewrite host_settings.cfg")
	_check(ai.find_children("*", "AudioStreamPlayer", true, false).is_empty() and ai.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "layering: AIDirector still owns no audio players after producing/delivering clips")

	await _mock_teardown(ctx)
	_suite_markers += 1


# ===========================================================================
# M6.5 Network/audio phase - VoiceService radio / walkie / VOIP audio cues
# ===========================================================================

## Standalone wrapper: runs the sync cue section, then waits past the longest
## one-shot cue (radio_hijack_surge, 1.2 s) so the headless dummy driver fires
## `finished` and the ArtAudio players free themselves (no leaked cue players).
func _test_voice_cues_async() -> void:
	_test_voice_cues()
	_test_audio_layering()
	await _mock_wait(1.6)
	var vs: Node = root.get_node_or_null("VoiceService")
	if vs == null or not vs.has_method("get_audio_cue_stats"):
		_check(false, "cue cleanup: VoiceService.get_audio_cue_stats available after await")
		return
	var cs: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(cs.get("cue_players_alive", -1)) == 0, "cue cleanup: PTT one-shots auto-free on finished", "alive=%d" % int(cs.get("cue_players_alive", -1)))
	_check(int(cs.get("static_players_alive", -1)) == 0, "cue cleanup: no owned static loop remains", "static=%d" % int(cs.get("static_players_alive", -1)))


## Drives the real VoiceService autoload (headless-safe, offline) through the M6.5
## cue hooks: local PTT clicks, radio squelch + owned static bed, hijack surge, and
## cleanup on walkie-off / voice reset. Restores the autoload's prior walkie state.
func _test_voice_cues() -> void:
	_section("VoiceService radio / walkie audio cues (M6.5)")
	var vs: Node = _get_or_make_autoload("VoiceService", "res://scripts/autoload/voice_service.gd")
	_check(vs != null and vs.is_inside_tree(), "VoiceService available for cue tests")
	if vs == null or not vs.is_inside_tree():
		_suite_markers += 1
		return
	for m in ["get_audio_cue_stats", "reset_audio_cue_stats", "set_walkie_state", "request_radio_transmit", "play_radio_clip"]:
		_check(vs.has_method(m), "VoiceService.%s present for cue wiring" % m)
	var old_ctx: Dictionary = vs.call("get_local_player_context")
	var old_walkie: Dictionary = vs.call("get_walkie_state")
	vs.call("request_radio_transmit", false)
	vs.call("set_walkie_state", true, true)
	vs.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	vs.call("_update_scene_state")
	vs.call("reset_voip_stats")
	vs.call("reset_audio_cue_stats")

	# --- PTT clicks: one walkie_ptt_down / walkie_ptt_up per real transition ----------
	vs.call("request_radio_transmit", true)
	var c1: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(c1.get("ptt_down", 0)) == 1 and int(c1.get("ptt_up", 0)) == 0 and str(c1.get("last_cue", "")) == "walkie_ptt_down", "PTT press plays walkie_ptt_down once", str(c1))
	_check(int((c1.get("cue_counts", {}) as Dictionary).get("walkie_ptt_down", 0)) == 1, "cue_counts records walkie_ptt_down", str(c1.get("cue_counts", {})))
	vs.call("request_radio_transmit", true)
	vs.call("request_radio_transmit", true)
	_check(int((vs.call("get_audio_cue_stats") as Dictionary).get("ptt_down", 0)) == 1, "holding PTT does not repeat walkie_ptt_down")
	vs.call("request_radio_transmit", false)
	vs.call("request_radio_transmit", false)
	var c2: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(c2.get("ptt_down", 0)) == 1 and int(c2.get("ptt_up", 0)) == 1 and str(c2.get("last_cue", "")) == "walkie_ptt_up", "PTT release plays walkie_ptt_up once", str(c2))
	# Blocked attempts: walkie OFF, unequipped, dead -> no cue at all.
	vs.call("set_walkie_state", false, true)
	vs.call("request_radio_transmit", true)
	vs.call("request_radio_transmit", false)
	vs.call("set_walkie_state", true, false)
	vs.call("request_radio_transmit", true)
	vs.call("set_local_player_context", 1, Vector3.ZERO, false, true)
	vs.call("set_walkie_state", true, true)
	var c3: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(c3.get("ptt_down", 0)) == 1 and int(c3.get("ptt_up", 0)) == 1 and not bool(vs.call("is_radio_transmitting")), "blocked PTT attempts (walkie OFF/unequipped/dead) play no cue", str(c3))
	# Unblocking while PTT is still held starts transmission once -> one down cue.
	vs.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	var c4: Dictionary = vs.call("get_audio_cue_stats")
	_check(bool(vs.call("is_radio_transmitting")) and int(c4.get("ptt_down", 0)) == 2 and int(c4.get("ptt_up", 0)) == 1, "unblocking held PTT plays one walkie_ptt_down", str(c4))
	vs.call("set_walkie_state", false, true)
	vs.call("request_radio_transmit", false)
	var c5: Dictionary = vs.call("get_audio_cue_stats")
	_check(not bool(vs.call("is_radio_transmitting")) and int(c5.get("ptt_down", 0)) == 2 and int(c5.get("ptt_up", 0)) == 2, "walkie OFF mid-PTT plays one walkie_ptt_up", str(c5))

	# --- Radio receive cues: squelch + owned static bed, idle end, no stacking --------
	vs.call("set_walkie_state", true, true)
	var clip: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_samples(0.015, 440.0, 0.3), 16000)
	vs.call("play_radio_clip", clip, 900)
	var r1: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(r1.get("squelch_start", 0)) == 1 and bool(r1.get("static_active", false)) and int(r1.get("static_players_alive", -1)) == 1 and int(r1.get("static_starts", 0)) == 1, "first radio clip opens a burst: 1 squelch + 1 static loop", str(r1))
	_check(is_equal_approx(float(r1.get("static_volume_db", 0.0)), -20.0), "static bed sits at the quiet -20 dB level", str(r1.get("static_volume_db", null)))
	vs.call("play_radio_clip", clip, 900)
	vs.call("play_radio_clip", clip, 900)
	var r2: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(r2.get("squelch_start", 0)) == 1 and int(r2.get("static_starts", 0)) == 1 and int(r2.get("static_players_alive", -1)) == 1, "more clips in the burst do not repeat squelch or stack loops", str(r2))
	vs.call("_update_audio_cues", 0.4)
	_check(bool((vs.call("get_audio_cue_stats") as Dictionary).get("static_active", false)), "static bed survives a 0.4 s gap (< 0.75 s idle timeout)")
	vs.call("_update_audio_cues", 0.5)
	var r3: Dictionary = vs.call("get_audio_cue_stats")
	_check(not bool(r3.get("static_active", true)) and int(r3.get("static_players_alive", -1)) == 0 and int(r3.get("squelch_end", 0)) == 1 and int(r3.get("static_stops", 0)) == 1, "idle timeout frees the static bed and plays a quiet end squelch", str(r3))
	_check(vs.get_node_or_null("RadioStaticBed") == null, "owned static loop player removed after idle")
	# Walkie OFF: no radio cue, gating unchanged.
	var gated0: int = int((vs.call("get_voip_stats") as Dictionary).get("radio_clips_gated", 0))
	vs.call("set_walkie_state", false, true)
	vs.call("play_radio_clip", clip, 900)
	var r4: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(r4.get("squelch_start", 0)) == 1 and int(r4.get("static_starts", 0)) == 1 and not bool(r4.get("static_active", true)) and int(r4.get("static_players_alive", -1)) == 0, "walkie OFF plays no radio squelch/static", str(r4))
	_check(int((vs.call("get_voip_stats") as Dictionary).get("radio_clips_gated", 0)) == gated0 + 1, "walkie OFF still gates play_radio_clip (radio_clips_gated +1)")
	# Walkie ON again: cues work again.
	vs.call("set_walkie_state", true, true)
	vs.call("play_radio_clip", clip, 900)
	var r5: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(r5.get("squelch_start", 0)) == 2 and int(r5.get("static_starts", 0)) == 2 and bool(r5.get("static_active", false)) and int(r5.get("static_players_alive", -1)) == 1, "radio cues resume after turning the walkie ON again", str(r5))
	# Voice reset frees the bed and clears flags.
	vs.call("reset_voip_stats")
	var r6: Dictionary = vs.call("get_audio_cue_stats")
	_check(not bool(r6.get("static_active", true)) and int(r6.get("static_players_alive", -1)) == 0 and not bool(r6.get("radio_traffic_active", true)), "reset_voip_stats frees the static bed and clears cue flags", str(r6))

	# --- Hijack surge: once per hijack start, only while the walkie can hear ----------
	# Attach the fake mimic to the *active* main-loop root (in sync mode `root` may be
	# this instance's inactive SceneTree, not the tree VoiceService lives in).
	vs.call("reset_audio_cue_stats")
	var main_loop: MainLoop = Engine.get_main_loop()
	var host_root: Window = null
	if main_loop is SceneTree and (main_loop as SceneTree).root != null:
		host_root = (main_loop as SceneTree).root
	if host_root == null:
		host_root = root
	var holder := Node3D.new()
	holder.name = "CueTestHolder"
	host_root.add_child(holder)
	var mimic := CueFakeMimic.new()
	mimic.name = "CueTestMimic"
	holder.add_child(mimic)
	mimic.add_to_group("mimics")
	vs.call("_update_audio_cues", 0.0)
	vs.call("_update_audio_cues", 0.0)
	_check(int((vs.call("get_audio_cue_stats") as Dictionary).get("hijack_surge", 0)) == 0, "no hijack surge before a hijack starts")
	mimic.hijacking = true
	vs.call("_update_audio_cues", 0.0)
	vs.call("_update_audio_cues", 0.0)
	vs.call("_update_audio_cues", 0.0)
	var h1: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(h1.get("hijack_surge", 0)) == 1 and bool(h1.get("hijack_active", false)) and str(h1.get("last_cue", "")) == "radio_hijack_surge", "hijack start plays radio_hijack_surge once (no per-frame retrigger)", str(h1))
	_check(is_equal_approx(float(h1.get("static_target_db", 0.0)), -12.0), "hijack sets the static swell target to -12 dB", str(h1.get("static_target_db", null)))
	vs.call("play_radio_clip", clip, 900)
	vs.call("_update_audio_cues", 0.0)
	var h2: Dictionary = vs.call("get_audio_cue_stats")
	_check(bool(h2.get("static_active", false)) and is_equal_approx(float(h2.get("static_volume_db", 0.0)), -12.0) and int(h2.get("static_players_alive", -1)) == 1 and int(h2.get("hijack_surge", 0)) == 1, "static bed swells to -12 dB during hijack traffic (one loop, one surge)", str(h2))
	mimic.hijacking = false
	vs.call("_update_audio_cues", 0.0)
	var h3: Dictionary = vs.call("get_audio_cue_stats")
	_check(not bool(h3.get("hijack_active", true)) and is_equal_approx(float(h3.get("static_volume_db", -99.0)), -20.0) and int(h3.get("hijack_surge", 0)) == 1, "hijack end returns the bed to -20 dB without a new surge", str(h3))
	# Walkie OFF: no surge while the hijack starts; re-enabling mid-hijack does not replay.
	vs.call("set_walkie_state", false, true)
	vs.call("_update_audio_cues", 0.0)
	mimic.hijacking = true
	vs.call("_update_audio_cues", 0.0)
	vs.call("_update_audio_cues", 0.0)
	var h4: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(h4.get("hijack_surge", 0)) == 1 and bool(h4.get("hijack_active", false)) and int(h4.get("static_players_alive", -1)) == 0, "hijack start with the walkie OFF plays no surge and no static", str(h4))
	vs.call("set_walkie_state", true, true)
	vs.call("_update_audio_cues", 0.0)
	_check(int((vs.call("get_audio_cue_stats") as Dictionary).get("hijack_surge", 0)) == 1, "re-enabling the walkie mid-hijack does not replay radio_hijack_surge")
	# Fresh hijack after ending: surges once more; inactive mimic ignored.
	mimic.hijacking = false
	vs.call("_update_audio_cues", 0.0)
	mimic.hijacking = true
	vs.call("_update_audio_cues", 0.0)
	vs.call("_update_audio_cues", 0.0)
	var h5: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(h5.get("hijack_surge", 0)) == 2, "a new hijack start plays radio_hijack_surge again (once)", str(h5))
	mimic.hijacking = false
	vs.call("_update_audio_cues", 0.0)
	mimic.active = false
	mimic.hijacking = true
	vs.call("_update_audio_cues", 0.0)
	mimic.active = true
	var h6: Dictionary = vs.call("get_audio_cue_stats")
	_check(int(h6.get("hijack_surge", 0)) == 2 and not bool(h6.get("hijack_active", true)), "an inactive hijacking mimic is ignored", str(h6))
	# Cleanup + restore the autoload's prior state.
	mimic.remove_from_group("mimics")
	holder.remove_child(mimic)
	mimic.free()
	if holder.get_parent() != null:
		holder.get_parent().remove_child(holder)
	holder.free()
	vs.call("set_walkie_state", false, false)
	vs.call("request_radio_transmit", false)
	vs.call("reset_voip_stats")
	vs.call("reset_audio_cue_stats")
	vs.call("set_local_player_context", int(old_ctx.get("peer_id", 1)), old_ctx.get("position", Vector3.ZERO), bool(old_ctx.get("alive", true)), bool(old_ctx.get("has_walkie", true)))
	vs.call("set_walkie_state", bool(old_walkie.get("walkie_on", true)), bool(old_walkie.get("walkie_equipped", true)))
	_suite_markers += 1


# ===========================================================================
# M6.5 layering audit: Director/VoicePool speech vs SFX/ambience/music/radio
# ===========================================================================

## Verifies speech playback layering through public autoload hooks only (no private
## fields of other owners): bus topology + Master limiter, AIDirector/VoicePool own no
## audio players, Director-style generated clips keep manifest/transcript semantics,
## radio hijack speech opens one cue burst + one surge with the walkie ON, proximity
## speech never touches radio cues, and walkie-OFF gating is unchanged.
func _test_audio_layering() -> void:
	_section("M6.5 layering audit — Director/VoicePool speech vs SFX/radio buses")
	var vs: Node = _get_or_make_autoload("VoiceService", "res://scripts/autoload/voice_service.gd")
	var vp: Node = _get_or_make_autoload("VoicePool", "res://scripts/autoload/voice_pool_manager.gd")
	var ai: Node = _get_or_make_autoload("AIDirector", "res://scripts/autoload/ai_director.gd")
	_check(vs != null and vp != null and ai != null, "VoiceService + VoicePool + AIDirector available for layering audit")
	if vs == null or vp == null or ai == null:
		_suite_markers += 1
		return

	# --- 1. Bus topology: speech (VOIP/Radio) -> Voice -> Master limiter ----------------
	var i_master: int = AudioServer.get_bus_index("Master")
	var i_voice: int = AudioServer.get_bus_index("Voice")
	var i_voip: int = AudioServer.get_bus_index("VOIP")
	var i_radio: int = AudioServer.get_bus_index("Radio")
	_check(i_master >= 0 and i_voice >= 0 and i_voip >= 0 and i_radio >= 0, "bus layout exposes Master/Voice/VOIP/Radio", "%d/%d/%d/%d" % [i_master, i_voice, i_voip, i_radio])
	if i_master >= 0 and i_voice >= 0 and i_voip >= 0 and i_radio >= 0:
		_check(str(AudioServer.get_bus_send(i_voip)) == "Voice" and str(AudioServer.get_bus_send(i_radio)) == "Voice" and str(AudioServer.get_bus_send(i_voice)) == "Master", "VOIP/Radio speech routes through Voice into Master (never bypasses the limiter)")
		var limiter_ok: bool = false
		for ei in range(AudioServer.get_bus_effect_count(i_master)):
			var eff: AudioEffect = AudioServer.get_bus_effect(i_master, ei)
			if eff is AudioEffectLimiter and AudioServer.is_bus_effect_enabled(i_master, ei):
				var lim: AudioEffectLimiter = eff as AudioEffectLimiter
				limiter_ok = lim.ceiling_db <= -0.1 and lim.threshold_db <= -0.5
		_check(limiter_ok, "Master limiter (AudioEffectLimiter, ceiling below 0 dB) is present and enabled")
		_check(AudioServer.get_bus_volume_db(i_voice) <= 0.01 and AudioServer.get_bus_volume_db(i_voip) <= 0.01 and AudioServer.get_bus_volume_db(i_radio) <= 0.01, "Voice/VOIP/Radio bus gains are not boosted above 0 dB")
	var beds_to_master: bool = true
	for bus_name in ["Music", "Ambience", "SFX", "UI"]:
		var bi: int = AudioServer.get_bus_index(str(bus_name))
		if bi < 0 or str(AudioServer.get_bus_send(bi)) != "Master":
			beds_to_master = false
	_check(beds_to_master, "Music/Ambience/SFX/UI beds send to the same Master limiter")
	_check(str(ArtAudio.resolve_bus("radio_static_loop")) == "Radio" and str(ArtAudio.resolve_bus("radio_squelch")) == "Radio" and str(ArtAudio.resolve_bus("radio_hijack_surge")) == "Radio", "radio cue ids resolve to the Radio bus")

	# --- 2. Ownership: Director and VoicePool never own audio players --------------------
	_check(ai.find_children("*", "AudioStreamPlayer", true, false).is_empty() and ai.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "AIDirector owns no AudioStreamPlayer/3D (playback stays in Mimic -> VoiceService)")
	_check(vp.find_children("*", "AudioStreamPlayer", true, false).is_empty() and vp.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "VoicePool owns no audio players (clips are data only)")

	# --- 3. Director-style generated clip: data + manifest/transcript retry semantics ---
	# Isolate in-memory manifests while adding the probe clip (teardown reloads from disk,
	# same pattern as the retention section; avoids touching real stored manifests).
	(vp.get("_manifests") as Dictionary).clear()
	(vp.get("_clip_index") as Dictionary).clear()
	var dc_v: Variant = vp.get("_decoded_cache")
	if dc_v is Dictionary:
		(dc_v as Dictionary).clear()
	var ticks: int = int(Time.get_ticks_usec()) & 0xffffff
	var audit_uuid: String = "tvaudit_%d" % ticks
	var gen: Dictionary = vp.call("host_add_generated_clip", _make_samples(0.15, 300.0), {"uuid": audit_uuid, "text": "stay on the line", "source": "generated", "purpose": "generated", "transcribed": true}) as Dictionary
	var cid: String = str(gen.get("clip_id", ""))
	var bytes: PackedByteArray = vp.call("get_clip_bytes", cid) as PackedByteArray
	_check(not cid.is_empty() and bytes.size() > 44 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF", "generated clip stored as canonical RIFF WAV (data only)", "id=%s bytes=%d" % [cid, bytes.size()])
	_check((vp.call("get_decoded_clips_for_uuid", audit_uuid) as Array).size() == 1 and not (vp.call("get_clip_meta", cid) as Dictionary).is_empty(), "generated clip decodes and is indexed for its voice uuid")
	var tr1: bool = bool(vp.call("_apply_transcript_local", cid, "stay on the line", [{"start": 0.0, "end": 0.15, "text": "stay on the line"}], false))
	var tr2: bool = bool(vp.call("_apply_transcript_local", cid, "stay on the line", [{"start": 0.0, "end": 0.15, "text": "stay on the line"}], false))
	var man_u: Dictionary = (vp.call("get_manifests") as Dictionary).get(audit_uuid, {}) as Dictionary
	var mclips: Array = man_u.get("clips", []) as Array
	var m0: Dictionary = vp.call("get_clip_meta", cid) as Dictionary
	_check(tr1 and tr2 and mclips.size() == 1 and str(m0.get("text", "")) == "stay on the line" and (m0.get("segments", []) as Array).size() == 1 and bool(m0.get("transcribed", false)), "transcript retry is idempotent (one manifest entry, transcript + segments kept)")

	# --- 4. Radio hijack speech: one surge, one squelch/static burst, walkie ON ---------
	var old_ctx: Dictionary = vs.call("get_local_player_context") as Dictionary
	var old_walkie: Dictionary = vs.call("get_walkie_state") as Dictionary
	vs.call("request_radio_transmit", false)
	vs.call("set_walkie_state", true, true)
	vs.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	vs.call("_update_scene_state")
	vs.call("reset_voip_stats")
	vs.call("reset_audio_cue_stats")
	var main_loop: MainLoop = Engine.get_main_loop()
	var host_root: Window = root
	if main_loop is SceneTree and (main_loop as SceneTree).root != null:
		host_root = (main_loop as SceneTree).root
	var holder := Node3D.new()
	holder.name = "AuditHolder"
	host_root.add_child(holder)
	var mimic := CueFakeMimic.new()
	mimic.name = "AuditHijackMimic"
	holder.add_child(mimic)
	mimic.add_to_group("mimics")
	var c0: Dictionary = vs.call("get_audio_cue_stats") as Dictionary
	var vs0: Dictionary = vs.call("get_voip_stats") as Dictionary
	mimic.hijacking = true
	vs.call("_update_audio_cues", 0.0)
	vs.call("_update_audio_cues", 0.0)
	var h1: Dictionary = vs.call("get_audio_cue_stats") as Dictionary
	_check(int(h1.get("hijack_surge", 0)) == int(c0.get("hijack_surge", 0)) + 1 and bool(h1.get("hijack_active", false)), "hijack flag drives radio_hijack_surge once on the rising edge")
	# Same call Mimic._play_voice_bytes makes for a radio-director action: one clip, walkie ON.
	vs.call("play_radio_clip", bytes, 900)
	var st: Dictionary = vs.call("get_voip_stats") as Dictionary
	var h2: Dictionary = vs.call("get_audio_cue_stats") as Dictionary
	_check(int(st.get("radio_clips_gated", -1)) == int(vs0.get("radio_clips_gated", -2)), "walkie ON: radio speech clip plays un-gated (radio_clips_gated unchanged)")
	_check(int(st.get("chunks_played_radio", -1)) == int(vs0.get("chunks_played_radio", -2)), "clip playback is not duplicated as a VOIP radio chunk")
	_check(int(h2.get("squelch_start", 0)) == int(c0.get("squelch_start", 0)) + 1 and bool(h2.get("static_active", false)) and int(h2.get("static_players_alive", -1)) == 1 and int(h2.get("hijack_surge", 0)) == int(c0.get("hijack_surge", 0)) + 1, "hijack speech opens exactly one burst (1 squelch, 1 static bed, 1 surge)")
	_check(is_equal_approx(float(h2.get("static_volume_db", 0.0)), -12.0), "static bed sits at the -12 dB hijack swell during radio speech", str(h2.get("static_volume_db", null)))
	var bed_v: Variant = vs.get_node_or_null("RadioStaticBed")
	_check(bed_v is AudioStreamPlayer and str((bed_v as AudioStreamPlayer).bus) == "Radio", "owned static bed is parented to VoiceService on the Radio bus (-> Voice -> Master)")
	_check(vs.get_node_or_null("RadioClip") == null and vs.get_node_or_null("SpatialClip") == null, "headless: playback hooks create no clip players (no duplicate/leaked AudioStreamPlayer)")
	mimic.hijacking = false
	vs.call("_update_audio_cues", 0.0)
	var h3: Dictionary = vs.call("get_audio_cue_stats") as Dictionary
	_check(not bool(h3.get("hijack_active", true)) and is_equal_approx(float(h3.get("static_volume_db", 0.0)), -20.0) and int(h3.get("hijack_surge", 0)) == int(c0.get("hijack_surge", 0)) + 1, "hijack end restores the -20 dB bed without replaying the surge")

	# --- 5. Proximity speech (VOIP) never touches radio cues or creates players --------
	var anchor := Node3D.new()
	anchor.name = "AuditAnchor"
	host_root.add_child(anchor)
	var h_before_prox: Dictionary = vs.call("get_audio_cue_stats") as Dictionary
	vs.call("play_spatial_clip_from_node", anchor, bytes)
	var h_after_prox: Dictionary = vs.call("get_audio_cue_stats") as Dictionary
	_check(int(h_after_prox.get("squelch_start", -1)) == int(h_before_prox.get("squelch_start", -2)) and int(h_after_prox.get("hijack_surge", -1)) == int(h_before_prox.get("hijack_surge", -2)) and str(h_after_prox.get("last_cue", "")) == str(h_before_prox.get("last_cue", "")) and vs.get_node_or_null("SpatialClip") == null and anchor.get_child_count() == 0, "proximity speech hook adds no radio cue and creates no player in headless")

	# --- 6. Walkie OFF: radio speech gated, no cue, no surge --------------------------
	vs.call("set_walkie_state", false, true)
	var h_before_gate: Dictionary = vs.call("get_audio_cue_stats") as Dictionary
	var g_before: int = int((vs.call("get_voip_stats") as Dictionary).get("radio_clips_gated", 0))
	vs.call("play_radio_clip", bytes, 900)
	var h_after_gate: Dictionary = vs.call("get_audio_cue_stats") as Dictionary
	_check(int((vs.call("get_voip_stats") as Dictionary).get("radio_clips_gated", 0)) == g_before + 1 and int(h_after_gate.get("squelch_start", -1)) == int(h_before_gate.get("squelch_start", -2)) and str(h_after_gate.get("last_cue", "")) == str(h_before_gate.get("last_cue", "")), "walkie OFF gates radio speech (radio_clips_gated +1) with no new cue")

	# --- cleanup: restore VoiceService + VoicePool state --------------------------------
	mimic.remove_from_group("mimics")
	holder.remove_child(mimic)
	mimic.free()
	if holder.get_parent() != null:
		holder.get_parent().remove_child(holder)
	holder.free()
	if anchor.get_parent() != null:
		anchor.get_parent().remove_child(anchor)
	anchor.free()
	vs.call("set_walkie_state", false, false)
	vs.call("request_radio_transmit", false)
	vs.call("reset_voip_stats")
	vs.call("reset_audio_cue_stats")
	vs.call("set_local_player_context", int(old_ctx.get("peer_id", 1)), old_ctx.get("position", Vector3.ZERO), bool(old_ctx.get("alive", true)), bool(old_ctx.get("has_walkie", true)))
	vs.call("set_walkie_state", bool(old_walkie.get("walkie_on", true)), bool(old_walkie.get("walkie_equipped", true)))
	_delete_dir_abs(ProjectSettings.globalize_path("user://voice_pool/%s" % audit_uuid))
	vp.call("_load_manifests_from_disk")
	var cache_v: Variant = vp.get("_decoded_cache")
	if cache_v is Dictionary:
		(cache_v as Dictionary).erase(cid)
	_suite_markers += 1


# ===========================================================================
# M6.5 Radio bus coloration - pre-defined layout bus (0 effects) -> 3 effects
# ===========================================================================

## True when the Radio bus at `idx` carries, in order: HighPass (420 Hz / res 0.5),
## Distortion (MODE_CLIP, drive 0.22, pre -2 dB, post -4 dB, keep_hf 2200 Hz) and
## LowPass (3000 Hz / res 0.5).
func _radio_effects_match(idx: int) -> bool:
	if idx < 0 or AudioServer.get_bus_effect_count(idx) != 3:
		return false
	var e0: AudioEffect = AudioServer.get_bus_effect(idx, 0)
	var e1: AudioEffect = AudioServer.get_bus_effect(idx, 1)
	var e2: AudioEffect = AudioServer.get_bus_effect(idx, 2)
	if not (e0 is AudioEffectHighPassFilter) or not (e1 is AudioEffectDistortion) or not (e2 is AudioEffectLowPassFilter):
		return false
	var hp: AudioEffectHighPassFilter = e0 as AudioEffectHighPassFilter
	var dist: AudioEffectDistortion = e1 as AudioEffectDistortion
	var lp: AudioEffectLowPassFilter = e2 as AudioEffectLowPassFilter
	return is_equal_approx(hp.cutoff_hz, 420.0) and is_equal_approx(hp.resonance, 0.5) \
		and dist.mode == AudioEffectDistortion.MODE_CLIP and is_equal_approx(dist.drive, 0.22) \
		and is_equal_approx(dist.pre_gain, -2.0) and is_equal_approx(dist.post_gain, -4.0) \
		and is_equal_approx(dist.keep_hf_hz, 2200.0) \
		and is_equal_approx(lp.cutoff_hz, 3000.0) and is_equal_approx(lp.resonance, 0.5)


func _radio_effects_desc(idx: int) -> String:
	if idx < 0:
		return "bus missing"
	var parts: Array[String] = []
	for e in range(AudioServer.get_bus_effect_count(idx)):
		var eff: AudioEffect = AudioServer.get_bus_effect(idx, e)
		if eff is AudioEffectHighPassFilter:
			var hp: AudioEffectHighPassFilter = eff as AudioEffectHighPassFilter
			parts.append("HP(%.1f/%.2f)" % [hp.cutoff_hz, hp.resonance])
		elif eff is AudioEffectDistortion:
			var d: AudioEffectDistortion = eff as AudioEffectDistortion
			parts.append("Dist(mode=%d,drive=%.2f,pre=%.1f,post=%.1f,keep_hf=%.1f)" % [d.mode, d.drive, d.pre_gain, d.post_gain, d.keep_hf_hz])
		elif eff is AudioEffectLowPassFilter:
			var lp: AudioEffectLowPassFilter = eff as AudioEffectLowPassFilter
			parts.append("LP(%.1f/%.2f)" % [lp.cutoff_hz, lp.resonance])
		else:
			parts.append(eff.get_class())
	return "count=%d [%s]" % [AudioServer.get_bus_effect_count(idx), ", ".join(parts)]


## Verifies _setup_audio_buses()/_ensure_radio_bus() apply the walkie-talkie
## coloration to the pre-defined "Radio" bus (0 effects in default_bus_layout.tres),
## are idempotent when effects already exist, keep VOIP dry and routing intact, and
## that the radio playback/cue path resolves to the Radio bus with drains restored.
func _test_radio_bus_coloration() -> void:
	_section("M6.5 Radio bus coloration (pre-defined layout bus 0 -> 3 effects)")
	var vs: Node = _get_or_make_autoload("VoiceService", "res://scripts/autoload/voice_service.gd")
	_check(vs != null and vs.has_method("_ensure_radio_bus") and vs.has_method("_setup_audio_buses") and vs.has_method("_get_playback_bus"), "VoiceService exposes _ensure_radio_bus/_setup_audio_buses/_get_playback_bus")
	if vs == null:
		_suite_markers += 1
		return
	var old_ctx: Dictionary = vs.call("get_local_player_context")
	var old_walkie: Dictionary = vs.call("get_walkie_state")
	var idx: int = AudioServer.get_bus_index("Radio")
	_check(idx >= 0, "default bus layout predefines the Radio bus", "idx=%d" % idx)
	if idx < 0:
		_suite_markers += 1
		return

	# 1) After service start-up the Radio bus is no longer an effects-less pass-through.
	_check(AudioServer.get_bus_effect_count(idx) == 3, "Radio bus has exactly 3 effects after VoiceService start-up", _radio_effects_desc(idx))
	_check(_radio_effects_match(idx), "Radio effects are HighPass(420/.5) -> Distortion(MODE_CLIP .22/-2/-4/2200) -> LowPass(3000/.5)", _radio_effects_desc(idx))
	var fx_before: Array = []
	for e in range(AudioServer.get_bus_effect_count(idx)):
		fx_before.append(AudioServer.get_bus_effect(idx, e))

	# 2) Idempotent: repeated calls keep the same effect instances, no duplicates.
	var r1: int = int(vs.call("_ensure_radio_bus"))
	var r2: int = int(vs.call("_ensure_radio_bus"))
	vs.call("_setup_audio_buses")
	var same_instances: bool = AudioServer.get_bus_effect_count(idx) == fx_before.size()
	if same_instances:
		for e in range(fx_before.size()):
			if not is_same(fx_before[e], AudioServer.get_bus_effect(idx, e)):
				same_instances = false
	_check(r1 == idx and r2 == idx and AudioServer.get_bus_effect_count(idx) == 3 and same_instances, "_ensure_radio_bus()/_setup_audio_buses() are idempotent (same 3 effects, no duplicates)", "idx=%d/%d %s" % [r1, r2, _radio_effects_desc(idx)])

	# 3) Simulate the pre-defined layout state (existing bus, 0 effects): the fix adds 3.
	for e in range(AudioServer.get_bus_effect_count(idx) - 1, -1, -1):
		AudioServer.remove_bus_effect(idx, e)
	_check(AudioServer.get_bus_effect_count(idx) == 0, "fixture: pre-defined Radio bus starts with 0 effects")
	var added_idx: int = int(vs.call("_ensure_radio_bus"))
	_check(added_idx == idx and AudioServer.get_bus_effect_count(idx) == 3, "_ensure_radio_bus() adds 3 effects to the existing 0-effect Radio bus", "idx=%d %s" % [added_idx, _radio_effects_desc(idx)])
	_check(_radio_effects_match(idx), "effects added to the pre-defined bus match the walkie coloration spec", _radio_effects_desc(idx))
	var fx_after: Array = []
	for e in range(AudioServer.get_bus_effect_count(idx)):
		fx_after.append(AudioServer.get_bus_effect(idx, e))
	vs.call("_ensure_radio_bus")
	vs.call("_setup_audio_buses")
	var same_after: bool = AudioServer.get_bus_effect_count(idx) == 3
	if same_after:
		for e in range(fx_after.size()):
			if not is_same(fx_after[e], AudioServer.get_bus_effect(idx, e)):
				same_after = false
	_check(same_after, "further _ensure_radio_bus()/_setup_audio_buses() calls keep the same 3 effect instances", _radio_effects_desc(idx))

	# 4) Playback-bus resolution restores missing effects (radio playback/cue path).
	_check(str(vs.call("_get_playback_bus", "Radio")) == "Radio" and str(vs.call("_get_playback_bus", "VOIP")) == "VOIP", "_get_playback_bus() resolves Radio/VOIP to the layout buses")
	for e in range(AudioServer.get_bus_effect_count(idx) - 1, -1, -1):
		AudioServer.remove_bus_effect(idx, e)
	var resolved: String = str(vs.call("_get_playback_bus", "Radio"))
	_check(resolved == "Radio" and AudioServer.get_bus_effect_count(idx) == 3 and _radio_effects_match(idx), "_get_playback_bus('Radio') re-applies the 3 effects when they are missing", "resolved=%s %s" % [resolved, _radio_effects_desc(idx)])

	# 5) Radio cue/clip playback lands on the Radio bus while the effects are active.
	vs.call("request_radio_transmit", false)
	vs.call("set_walkie_state", true, true)
	vs.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	vs.call("_update_scene_state")
	vs.call("reset_voip_stats")
	var clip: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_samples(0.015, 440.0, 0.3), 16000)
	vs.call("play_radio_clip", clip, 900)
	var bed: Node = vs.get_node_or_null("RadioStaticBed")
	var bed_on_radio: bool = bed is AudioStreamPlayer and str((bed as AudioStreamPlayer).bus) == "Radio" and (bed as AudioStreamPlayer).stream != null
	_check(bed_on_radio, "radio cue static bed player routes to the Radio bus (with effects applied)", str(bed))
	_check(str(ArtAudio.resolve_bus("radio_squelch")) == "Radio" and str(ArtAudio.resolve_bus("radio_hijack_surge")) == "Radio" and str(ArtAudio.resolve_bus("radio_static_loop")) == "Radio", "radio one-shot cue ids resolve to the Radio bus")
	_check(AudioServer.get_bus_effect_count(idx) == 3 and _radio_effects_match(idx), "Radio bus still carries its 3 effects after cue playback", _radio_effects_desc(idx))

	# 6) VOIP stays dry and the Radio -> Voice -> Master routing is unchanged.
	var voip_idx: int = AudioServer.get_bus_index("VOIP")
	var voice_idx: int = AudioServer.get_bus_index("Voice")
	_check(voip_idx >= 0 and AudioServer.get_bus_effect_count(voip_idx) == 0, "VOIP bus stays dry (0 effects)", "count=%d" % (AudioServer.get_bus_effect_count(voip_idx) if voip_idx >= 0 else -1))
	_check(voice_idx >= 0 and str(AudioServer.get_bus_send(idx)) == "Voice" and str(AudioServer.get_bus_send(voice_idx)) == "Master", "Radio -> Voice -> Master routing is unchanged")

	# Cleanup: stop the cue bed and restore the autoload's prior walkie/context state.
	vs.call("set_walkie_state", false, false)
	vs.call("request_radio_transmit", false)
	vs.call("reset_voip_stats")
	vs.call("reset_audio_cue_stats")
	vs.call("set_local_player_context", int(old_ctx.get("peer_id", 1)), old_ctx.get("position", Vector3.ZERO), bool(old_ctx.get("alive", true)), bool(old_ctx.get("has_walkie", true)))
	vs.call("set_walkie_state", bool(old_walkie.get("walkie_on", true)), bool(old_walkie.get("walkie_equipped", true)))
	_suite_markers += 1


# ===========================================================================
# Dead voice channel (CHANNEL_DEAD) + microphone input gain
# ===========================================================================

func _reset_isolated_voice(svc: Node) -> void:
	svc.call("set_dead_ptt", false)
	svc.call("_on_left_gameplay_scene")
	(svc.get("_tx_queue") as Array).clear()
	svc.set("mic_input_gain_db", 0.0)
	svc.call("reset_voip_stats")


## Isolated VoiceService instance (own fake NetworkManager/GameSession overrides, never
## touched by other tests): microphone input gain clamp/application, 0 dB regression,
## dead context routing (CHANNEL_DEAD only, no noise/segmenter), dead PTT, dead-channel
## delivery gating (alive unheard / dead played), and host relay validation.
func _test_dead_voice_and_mic_gain() -> void:
	_section("Dead voice channel (CHANNEL_DEAD) + microphone input gain")
	var main_root: Window = root
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree and (loop as SceneTree).root != null:
		main_root = (loop as SceneTree).root
	var script: Script = load("res://scripts/autoload/voice_service.gd") as Script
	_check(script != null and main_root != null, "VoiceService script + main root available for isolated dead-voice tests")
	if script == null or main_root == null:
		_suite_markers += 1
		return
	var net := FakeDeadVoiceNet.new()
	net.name = "_Test_DeadVoiceNet"
	var gs := FakeDeadVoiceSession.new()
	gs.name = "_Test_DeadVoiceSession"
	main_root.add_child(net)
	main_root.add_child(gs)
	var svc: Node = script.new() as Node
	svc.name = "_Test_DeadVoiceSvc"
	svc.set("network_manager_override", net)
	svc.set("game_session_override", gs)
	main_root.add_child(svc)
	_extra_nodes.append(svc)
	_extra_nodes.append(net)
	_extra_nodes.append(gs)
	_check(svc.is_inside_tree() and svc.has_method("set_dead_ptt") and svc.has_method("get_dead_voice_state") and svc.has_method("get_mic_input_gain_db"), "isolated VoiceService exposes dead-voice + mic gain contract")

	# --- 1. Defaults, stats keys, 0 dB pipeline regression -----------------------------
	var st_def: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(is_equal_approx(float(svc.get("mic_input_gain_db")), 0.0) and is_equal_approx(float(svc.call("get_mic_input_gain_db")), 0.0) and st_def.has("mic_input_gain_db") and is_equal_approx(float(st_def.get("mic_input_gain_db", 999.0)), 0.0), "mic input gain defaults to 0 dB and is exposed via get_mic_input_gain_db()/get_voip_stats()")
	var missing_keys: Array[String] = []
	for k in ["dead_chunks_sent", "dead_chunks_played", "dead_chunks_unheard", "dead_ptt", "dead_channel_active", "mic_input_gain_db", "prox_chunks_sent", "radio_chunks_sent", "chunks_sent"]:
		if not st_def.has(k):
			missing_keys.append(str(k))
	_check(missing_keys.is_empty(), "get_voip_stats() keeps existing keys and adds dead-channel/gain keys", str(missing_keys))
	var ds_def: Dictionary = svc.call("get_dead_voice_state") as Dictionary
	_check(not bool(ds_def.get("dead", true)) and not bool(ds_def.get("ptt", true)) and not bool(ds_def.get("transmitting", true)) and not bool(ds_def.get("active", true)) and not bool(ds_def.get("vad_active", true)) and int(ds_def.get("chunks_sent", -1)) == 0 and int(ds_def.get("chunks_played", -1)) == 0 and int(ds_def.get("chunks_unheard", -1)) == 0, "get_dead_voice_state() default (context unset = alive): all flags false, counts zero", str(ds_def))
	_check(not bool(st_def.get("dead_channel_active", true)) and not bool(st_def.get("dead_ptt", true)) and int(st_def.get("dead_chunks_sent", -1)) == 0 and int(st_def.get("dead_chunks_played", -1)) == 0 and int(st_def.get("dead_chunks_unheard", -1)) == 0, "dead stats default to inactive/zero")

	svc.call("reset_voip_stats")
	var speech_200: PackedFloat32Array = _make_samples(0.2, 220.0, 0.4)
	svc.call("simulate_capture_16k", _make_samples(0.2, 220.0, 0.4), false)
	var st_b: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_b.get("frames_ingested", 0)) == 10 and int(st_b.get("vad_active_frames", 0)) == 10 and int(st_b.get("chunks_mic", 0)) == 0 and int(st_b.get("chunks_sim", 0)) == 10, "0 dB: 10 simulated frames ingested, all VAD-active")
	_check(int(st_b.get("prox_chunks_sent", 0)) == 10 and int(st_b.get("radio_chunks_sent", 0)) == 0 and int(st_b.get("dead_chunks_sent", 0)) == 0 and int(st_b.get("chunks_vad_skipped", 0)) == 0, "0 dB: 10 speech frames send 10 proximity chunks (no radio/dead/skips)")
	var q0_data: PackedByteArray = PackedByteArray()
	var q0_channel: int = -1
	var q0: Array = svc.get("_tx_queue") as Array
	if q0.size() > 0:
		q0_channel = int((q0[0] as Dictionary).get("channel", -1))
		q0_data = (q0[0] as Dictionary).get("data", PackedByteArray()) as PackedByteArray
	_check(q0.size() == 10 and q0_channel == 0 and q0_data == WavUtils.float_to_s16(speech_200.slice(0, 320)), "0 dB: queued proximity PCM is bit-identical to raw frame float_to_s16()")
	_reset_isolated_voice(svc)
	svc.call("simulate_capture_16k", _make_samples(0.2, 220.0, 0.002), false)
	var st_q0: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_q0.get("vad_active_frames", -1)) == 0 and int(st_q0.get("prox_chunks_sent", -1)) == 0 and int(st_q0.get("chunks_vad_skipped", -1)) == 10, "0 dB: quiet sine (~-57 dBFS) stays below VAD (10 skipped, 0 sent)")

	# --- 2. Gain setter clamps + amplification / attenuation / sample clamping ---------
	svc.set("mic_input_gain_db", 99.0)
	_check(is_equal_approx(float(svc.call("get_mic_input_gain_db")), 24.0) and is_equal_approx(float((svc.call("get_voip_stats") as Dictionary).get("mic_input_gain_db", 0.0)), 24.0), "mic_input_gain_db setter clamps above +24 dB and stats reflect the gain")
	svc.set("mic_input_gain_db", -99.0)
	_check(is_equal_approx(float(svc.call("get_mic_input_gain_db")), -24.0), "mic_input_gain_db setter clamps below -24 dB")
	svc.set("mic_input_gain_db", 12.0)
	_check(is_equal_approx(float(svc.call("get_mic_input_gain_db")), 12.0), "mic_input_gain_db accepts an in-range value")

	_reset_isolated_voice(svc)
	svc.set("mic_input_gain_db", 24.0)
	var quiet: PackedFloat32Array = _make_samples(0.2, 220.0, 0.002)
	svc.call("simulate_capture_16k", quiet, false)
	var st_pos: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_pos.get("vad_active_frames", 0)) == 10 and int(st_pos.get("prox_chunks_sent", 0)) == 10 and int(st_pos.get("chunks_vad_skipped", 0)) == 0, "+24 dB gain lifts a quiet sine above VAD (10 VAD frames, 10 prox chunks sent)")
	var q1: Array = svc.get("_tx_queue") as Array
	var d1: PackedByteArray = PackedByteArray()
	if q1.size() > 0:
		d1 = (q1[0] as Dictionary).get("data", PackedByteArray()) as PackedByteArray
	var gained_frame := PackedFloat32Array()
	gained_frame.resize(320)
	var gain_lin: float = db_to_linear(24.0)
	for i in 320:
		gained_frame[i] = clampf(quiet[i] * gain_lin, -1.0, 1.0)
	_check(d1 == WavUtils.float_to_s16(gained_frame), "+24 dB gain is applied to the 16 kHz samples before chunk encoding")
	q1.clear()

	_reset_isolated_voice(svc)
	svc.set("mic_input_gain_db", 24.0)
	svc.call("_ingest_16k", _make_samples(0.2, 220.0, 0.4), "mic", false)
	var st_mic: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_mic.get("chunks_mic", 0)) == 10 and int(st_mic.get("vad_active_frames", 0)) == 10 and int(st_mic.get("prox_chunks_sent", 0)) == 10, "+24 dB gain applies to real 'mic' origin frames too (10 mic chunks, VAD active)")
	var q2: Array = svc.get("_tx_queue") as Array
	var d2: PackedByteArray = PackedByteArray()
	if q2.size() > 0:
		d2 = (q2[0] as Dictionary).get("data", PackedByteArray()) as PackedByteArray
	var lo_v: int = 0
	var hi_v: int = 0
	for i in d2.size() >> 1:
		var v: int = d2.decode_s16(i * 2)
		if v < lo_v:
			lo_v = v
		if v > hi_v:
			hi_v = v
	_check(hi_v == 32767 and lo_v == -32767, "+24 dB overdriven samples clamp to [-1, 1] on both positive and negative peaks", "min=%d max=%d" % [lo_v, hi_v])
	q2.clear()

	_reset_isolated_voice(svc)
	svc.set("mic_input_gain_db", -24.0)
	svc.call("simulate_capture_16k", _make_samples(0.2, 220.0, 0.2), false)
	var st_neg: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_neg.get("vad_active_frames", -1)) == 0 and int(st_neg.get("prox_chunks_sent", -1)) == 0 and int(st_neg.get("chunks_vad_skipped", -1)) == 10, "-24 dB gain pushes speech-level audio below VAD (10 skipped, 0 sent)")

	# --- 3. Dead context: CHANNEL_DEAD only, no noise / segments / harvest -------------
	_reset_isolated_voice(svc)
	svc.call("set_walkie_state", false, false)
	svc.call("set_local_player_context", 1, Vector3.ZERO, false, false)   # dead, no walkie
	var dead_ev := Probe.new()
	var dead_cb: Callable = Callable(dead_ev, "on_sig")
	svc.connect("speech_segment_captured", dead_cb)
	svc.call("simulate_capture_16k", _make_samples(0.2, 220.0, 0.4), false)
	var st_dead: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_dead.get("dead_chunks_sent", -1)) == 10 and int(st_dead.get("prox_chunks_sent", -1)) == 0 and int(st_dead.get("radio_chunks_sent", -1)) == 0, "dead speech sends 10 chunks on CHANNEL_DEAD only (prox/radio unchanged, no walkie/inventory needed)")
	_check(int(st_dead.get("voice_noise_events", -1)) == 0 and int(st_dead.get("noise_reports", -1)) == 0 and int(st_dead.get("segments", -1)) == 0 and int(st_dead.get("live_segments", -1)) == 0 and int(st_dead.get("harvest_segments", -1)) == 0 and dead_ev.count == 0, "dead speech emits no voice noise, creates no segments/harvest and no speech_segment_captured")
	_check((svc.get("_gating_history") as Array).is_empty() and not bool(svc.get("_seg_active")) and (svc.get("_preroll_frames") as Array).is_empty(), "dead speech leaves the segmenter reset (no active segment/preroll/gating history)")
	var ds1: Dictionary = svc.call("get_dead_voice_state") as Dictionary
	_check(bool(ds1.get("dead", false)) and not bool(ds1.get("ptt", true)) and bool(ds1.get("transmitting", false)) and bool(ds1.get("active", false)) and bool(ds1.get("vad_active", false)) and int(ds1.get("chunks_sent", -1)) == 10 and int(ds1.get("chunks_played", -1)) == 0 and int(ds1.get("chunks_unheard", -1)) == 0, "get_dead_voice_state(): dead + VAD hangover => transmitting/active with chunks_sent=10", str(ds1))
	_check(bool(st_dead.get("dead_channel_active", false)) and not bool(st_dead.get("dead_ptt", true)), "stats dead_channel_active=true during dead VAD hangover, dead_ptt=false")
	svc.call("simulate_capture_16k", _make_samples(0.2, 220.0, 0.0), false)   # 10 silent frames
	var st_dh: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_dh.get("dead_chunks_sent", 0)) == 18 and int(st_dh.get("chunks_vad_skipped", -1)) == 2 and dead_ev.count == 0, "dead VAD hangover sends 8 tail chunks on CHANNEL_DEAD then skips 2 silent frames (still no segments)", "sent=%d skipped=%d" % [int(st_dh.get("dead_chunks_sent", -1)), int(st_dh.get("chunks_vad_skipped", -1))])
	var ds2: Dictionary = svc.call("get_dead_voice_state") as Dictionary
	_check(not bool(ds2.get("transmitting", true)) and not bool(ds2.get("active", true)) and not bool(ds2.get("vad_active", true)) and not bool((svc.call("get_voip_stats") as Dictionary).get("dead_channel_active", true)), "get_dead_voice_state(): hangover exhausted => not transmitting/active")
	if svc.is_connected("speech_segment_captured", dead_cb):
		svc.disconnect("speech_segment_captured", dead_cb)

	# --- 4. Dead PTT: continuous dead chunks, no PTT cues, reset on revive/leave --------
	_reset_isolated_voice(svc)
	svc.call("set_walkie_state", false, false)
	svc.call("set_local_player_context", 1, Vector3.ZERO, false, false)
	var cues0: Dictionary = svc.call("get_audio_cue_stats") as Dictionary
	var radio_ev := Probe.new()
	var radio_cb: Callable = Callable(radio_ev, "on_sig")
	svc.connect("radio_state_changed", radio_cb)
	svc.call("set_dead_ptt", true)
	var cues1: Dictionary = svc.call("get_audio_cue_stats") as Dictionary
	var ds_p0: Dictionary = svc.call("get_dead_voice_state") as Dictionary
	_check(int(cues1.get("ptt_down", -1)) == int(cues0.get("ptt_down", -2)) and int(cues1.get("ptt_up", -1)) == int(cues0.get("ptt_up", -2)) and radio_ev.count == 0, "dead PTT plays no radio PTT down/up cue and emits no radio_state_changed")
	_check(bool(ds_p0.get("dead", false)) and bool(ds_p0.get("ptt", false)) and bool(ds_p0.get("transmitting", false)) and bool(ds_p0.get("active", false)), "get_dead_voice_state(): dead PTT requested => ptt/transmitting/active")
	var st_p0: Dictionary = svc.call("get_voip_stats") as Dictionary
	svc.call("simulate_capture_16k", _make_samples(0.1, 220.0, 0.0001), false)   # 5 near-silence frames
	var st_p1: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_p1.get("dead_chunks_sent", 0)) - int(st_p0.get("dead_chunks_sent", 0)) == 5 and int(st_p1.get("prox_chunks_sent", 0)) == int(st_p0.get("prox_chunks_sent", 0)) and int(st_p1.get("radio_chunks_sent", 0)) == int(st_p0.get("radio_chunks_sent", 0)) and bool(st_p1.get("dead_ptt", false)) and bool(st_p1.get("dead_channel_active", false)), "dead PTT sends 5 near-silence chunks continuously on CHANNEL_DEAD (no prox/radio, dead_ptt+active)")
	svc.call("set_dead_ptt", false)
	svc.call("simulate_capture_16k", _make_samples(0.1, 220.0, 0.0001), false)
	var st_p2: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_p2.get("dead_chunks_sent", 0)) == int(st_p1.get("dead_chunks_sent", 0)) and int(st_p2.get("chunks_vad_skipped", 0)) - int(st_p1.get("chunks_vad_skipped", 0)) == 5 and not bool(st_p2.get("dead_ptt", true)) and not bool(st_p2.get("dead_channel_active", true)), "dead PTT release: near-silence is VAD-skipped (no dead chunks, dead_ptt/active false)")
	if svc.is_connected("radio_state_changed", radio_cb):
		svc.disconnect("radio_state_changed", radio_cb)

	_reset_isolated_voice(svc)
	svc.call("set_walkie_state", true, true)
	svc.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	svc.call("request_radio_transmit", true)
	_check(bool(svc.call("is_radio_transmitting")), "fixture: alive + walkie ON/equipped + radio PTT transmits")
	svc.call("set_dead_ptt", true)   # request while alive is cleared by the next alive context
	svc.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	_check(not bool((svc.call("get_voip_stats") as Dictionary).get("dead_ptt", true)), "set_local_player_context(alive) clears the dead PTT request")
	svc.call("set_local_player_context", 1, Vector3.ZERO, false, true)
	_check(not bool(svc.call("is_radio_transmitting")), "dying disables existing radio transmission")
	svc.call("set_dead_ptt", true)
	svc.call("request_radio_transmit", true)
	svc.call("reset_voip_stats")
	svc.call("simulate_capture_16k", _make_samples(0.1, 220.0, 0.0001), false)
	var st_r: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_r.get("dead_chunks_sent", 0)) == 5 and int(st_r.get("radio_chunks_sent", -1)) == 0 and int(st_r.get("prox_chunks_sent", -1)) == 0, "dead + held radio PTT still sends only CHANNEL_DEAD (never radio/proximity)")
	svc.call("_on_left_gameplay_scene")
	var st_l: Dictionary = svc.call("get_voip_stats") as Dictionary
	var ds_l: Dictionary = svc.call("get_dead_voice_state") as Dictionary
	_check(not bool(st_l.get("dead_ptt", true)) and not bool(ds_l.get("ptt", true)) and not bool(ds_l.get("dead", true)), "_on_left_gameplay_scene() clears dead PTT and returns to alive/default context")

	# --- 5. Receive-side gating: alive drops dead chunks, dead plays, revive drops -----
	_reset_isolated_voice(svc)
	var chunk: PackedByteArray = WavUtils.float_to_s16(_make_samples(0.02, 300.0, 0.4))
	_check(bool(svc.call("_is_valid_voice_chunk", 0, chunk)) and bool(svc.call("_is_valid_voice_chunk", 1, chunk)) and bool(svc.call("_is_valid_voice_chunk", 2, chunk)) and not bool(svc.call("_is_valid_voice_chunk", 3, chunk)), "_is_valid_voice_chunk accepts channels 0/1/2 and rejects channel 3")
	var st_u0: Dictionary = svc.call("get_voip_stats") as Dictionary
	svc.call("_handle_voice_delivery_from", 2, 2, chunk)   # context unset => alive
	var st_u1: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_u1.get("chunks_received", 0)) - int(st_u0.get("chunks_received", 0)) == 1 and int(st_u1.get("dead_chunks_unheard", 0)) - int(st_u0.get("dead_chunks_unheard", 0)) == 1 and int(st_u1.get("chunks_dropped", 0)) - int(st_u0.get("chunks_dropped", 0)) == 1 and int(st_u1.get("dead_chunks_played", 0)) == int(st_u0.get("dead_chunks_played", 0)) and int(st_u1.get("chunks_played_prox", 0)) == int(st_u0.get("chunks_played_prox", 0)) and int(st_u1.get("chunks_played_radio", 0)) == int(st_u0.get("chunks_played_radio", 0)), "context-unset (alive) receiver drops dead chunk: dead_chunks_unheard+1, chunks_dropped+1, no playback")
	svc.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	var st_a0: Dictionary = svc.call("get_voip_stats") as Dictionary
	svc.call("_handle_voice_delivery_from", 2, 2, chunk)
	var st_a1: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_a1.get("dead_chunks_unheard", 0)) - int(st_a0.get("dead_chunks_unheard", 0)) == 1 and int(st_a1.get("dead_chunks_played", 0)) == int(st_a0.get("dead_chunks_played", 0)) and int(st_a1.get("chunks_played_prox", 0)) == int(st_a0.get("chunks_played_prox", 0)) and int(st_a1.get("chunks_played_radio", 0)) == int(st_a0.get("chunks_played_radio", 0)), "alive receiver drops dead chunk: dead_chunks_unheard+1, played counts unchanged")

	svc.call("set_local_player_context", 1, Vector3.ZERO, false, true)
	var speaker := Node3D.new()
	speaker.name = "_Test_DeadVoiceSpeaker"
	main_root.add_child(speaker)
	gs.set("player_nodes", {2: speaker})
	_extra_nodes.append(speaker)
	var st_d0: Dictionary = svc.call("get_voip_stats") as Dictionary
	svc.call("_handle_voice_delivery_from", 2, 2, chunk)
	var st_d1: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_d1.get("dead_chunks_played", 0)) - int(st_d0.get("dead_chunks_played", 0)) == 1 and int(st_d1.get("dead_chunks_unheard", 0)) == int(st_d0.get("dead_chunks_unheard", 0)) and int(st_d1.get("chunks_dropped", 0)) == int(st_d0.get("chunks_dropped", 0)) and int(st_d1.get("chunks_played_prox", 0)) == int(st_d0.get("chunks_played_prox", 0)) and int(st_d1.get("chunks_played_radio", 0)) == int(st_d0.get("chunks_played_radio", 0)), "dead receiver (headless) plays dead chunk: dead_chunks_played+1, no drop/unheard")
	var ds_d0: Dictionary = svc.call("get_dead_voice_state") as Dictionary
	_check(int(ds_d0.get("chunks_played", -1)) == int(st_d1.get("dead_chunks_played", -2)) and int(ds_d0.get("chunks_sent", -1)) == int(st_d1.get("dead_chunks_sent", -2)) and int(ds_d0.get("chunks_unheard", -1)) == int(st_d1.get("dead_chunks_unheard", -2)), "get_dead_voice_state() counts mirror dead_chunks_* stats")
	svc.call("_handle_voice_delivery_from", 2, 0, chunk)
	var st_d2: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_d2.get("chunks_played_prox", 0)) - int(st_d1.get("chunks_played_prox", 0)) == 1, "dead spectator still hears alive proximity chunks (unchanged)")
	(svc.get("_rx_dead") as Dictionary)[2] = {"player": null, "playback": null, "root": null, "spatial": false}
	svc.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	_check((svc.get("_rx_dead") as Dictionary).is_empty(), "set_local_player_context(alive) frees _rx_dead receivers")
	var st_r0: Dictionary = svc.call("get_voip_stats") as Dictionary
	svc.call("_handle_voice_delivery_from", 2, 2, chunk)
	var st_r1: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_r1.get("dead_chunks_unheard", 0)) - int(st_r0.get("dead_chunks_unheard", 0)) == 1 and int(st_r1.get("dead_chunks_played", 0)) == int(st_r0.get("dead_chunks_played", 0)), "after switching alive, a new dead chunk is unheard (dead_chunks_unheard+1, played unchanged)")
	svc.call("set_local_player_context", 1, Vector3.ZERO, false, true)
	(svc.get("_rx_dead") as Dictionary)[3] = {"player": null, "playback": null, "root": null, "spatial": false}
	svc.call("_cleanup_receivers")
	_check((svc.get("_rx_dead") as Dictionary).is_empty(), "_cleanup_receivers() frees _rx_dead receivers")

	# --- 6. Host relay: CHANNEL_DEAD accepted + relayed; channel 3 rejected ------------
	_reset_isolated_voice(svc)
	net.hosting = true
	net.online = true
	net.local_peer = 1
	net.roster = {2: {"peer_id": 2}}
	svc.call("set_local_player_context", 1, Vector3.ZERO, false, true)
	svc.call("reset_voip_stats")
	var st_h0: Dictionary = svc.call("get_voip_stats") as Dictionary
	svc.call("_handle_voice_chunk_from", 2, 2, chunk)
	var st_h1: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_h1.get("chunks_received", 0)) - int(st_h0.get("chunks_received", 0)) == 1 and int(st_h1.get("chunks_relayed", 0)) - int(st_h0.get("chunks_relayed", 0)) == 1 and int(st_h1.get("chunks_rejected", 0)) == int(st_h0.get("chunks_rejected", 0)) and int(st_h1.get("dead_chunks_played", 0)) - int(st_h0.get("dead_chunks_played", 0)) == 1, "host _handle_voice_chunk_from accepts + relays CHANNEL_DEAD and plays it locally for a dead host")
	svc.call("_handle_voice_chunk_from", 2, 3, chunk)
	var st_h2: Dictionary = svc.call("get_voip_stats") as Dictionary
	_check(int(st_h2.get("chunks_rejected", 0)) - int(st_h1.get("chunks_rejected", 0)) == 1 and int(st_h2.get("chunks_received", 0)) == int(st_h1.get("chunks_received", 0)) and int(st_h2.get("chunks_relayed", 0)) == int(st_h1.get("chunks_relayed", 0)), "host rejects invalid channel 3 (chunks_rejected+1, no receive/relay)")

	# Self-contained cleanup: detach/free this section's isolated nodes immediately.
	for n in [speaker, svc, gs, net]:
		if is_instance_valid(n):
			var parent_n: Node = (n as Node).get_parent()
			if parent_n != null:
				parent_n.remove_child(n as Node)
			(n as Node).free()
	_suite_markers += 1
