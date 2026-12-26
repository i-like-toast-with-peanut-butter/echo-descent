extends SceneTree
## Voice / AI Director domain tests (VoicePoolAndDirectorAgent).
## Standalone:  godot --headless --path . -s res://tests/test_voice.gd
## Callable:    load("res://tests/test_voice.gd").new().run_all()   (sync suite)
##
## Covers: AudioSplicer (full match, substring match, word splice, clamps, malformed input),
## WavUtils roundtrip (when available), VoiceCloneProvider payload/WAV decoding helpers,
## WhisperClient / LLMClient offline error paths + response parsers (no network calls),
## AIDirector settings merge/sanitize/persist/corrupt-file handling, VoicePool local storage,
## manifest persistence/reload, pending harvest, generated clips, transcripts.
## Real host_settings.cfg / existing voice_pool data are backed up and restored.

const SETTINGS_PATH := "user://host_settings.cfg"
const POOL_ROOT := "user://voice_pool"

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _extra_nodes: Array[Node] = []
var _suite_markers: int = 0
const SUITE_SECTIONS := 4


class Probe extends RefCounted:
	var count: int = 0
	var last_args: Array = []

	func on_sig(a = null, b = null, c = null) -> void:
		count += 1
		last_args = [a, b, c]


func _initialize() -> void:
	_reset_counts()
	_test_audio_splicer()
	await _test_voice_clients_async()
	_test_settings()
	_test_voice_pool()
	_cleanup_extra_nodes()
	if _suite_markers < SUITE_SECTIONS:
		# A runtime script error inside a section aborts that function silently; never let that
		# look like a green run.
		_check(false, "all test sections completed without aborting", "markers=%d/%d" % [_suite_markers, SUITE_SECTIONS])
	print("")
	print("test_voice: %d passed, %d failed" % [_passed, _failed])
	for msg in _failures:
		print("  FAILED: %s" % msg)
	quit(0 if _failed == 0 else 1)


## Synchronous suite (safe to call from tests/test_runner.gd). The awaited offline checks of
## WhisperClient.transcribe / LLMClient.complete / VoiceCloneProvider.synthesize (which are
## coroutines) run only in the standalone _initialize() pass.
func run_all() -> bool:
	_reset_counts()
	_test_audio_splicer()
	_test_voice_clients_sync()
	_test_settings()
	_test_voice_pool()
	_cleanup_extra_nodes()
	if _suite_markers < SUITE_SECTIONS:
		_check(false, "all test sections completed without aborting", "markers=%d/%d" % [_suite_markers, SUITE_SECTIONS])
	return _failed == 0


func _reset_counts() -> void:
	_passed = 0
	_failed = 0
	_failures.clear()
	_suite_markers = 0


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
	var existing: Node = root.get_node_or_null(node_name)
	if existing != null:
		return existing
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
