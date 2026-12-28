extends RefCounted
## Echo Descent — tests for WavUtils, transports, NetworkManager profile/meta logic and
## the VoiceService foundation (ROADMAP §5.1-§5.3). Owned by NetworkAndVOIPAgent.
##
## Usage from the Lead test runner (works with `godot -s`, where autoloads are absent):
##     var TestNet: Script = load("res://tests/test_net.gd")
##     var errors: Array[String] = TestNet.run_all()
## `run_all()` prints a summary and returns an empty array when every check passes.
## When called inside a normally booted project (autoloads present, offline), it also
## runs live host/roster/leave checks against the real NetworkManager autoload and
## VoiceService foundation checks. Do not call it from an active multiplayer session.

const NETWORK_MANAGER_SCRIPT := "res://scripts/autoload/network_manager.gd"


static func run_all() -> Array[String]:
	var errors: Array[String] = []
	errors.append_array(run_wav_tests())
	errors.append_array(run_profile_tests())
	errors.append_array(run_transport_tests())
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null:
		var root: Window = tree.root
		var nm: Node = root.get_node_or_null("NetworkManager")
		# In `godot -s` scripts autoloads exist under root but only join the tree after
		# the first frame; only run live checks once they are really usable.
		var nm_ready: bool = nm != null and nm.is_inside_tree() and nm.has_method("host_game")
		var offline: bool = nm == null or not nm.has_method("is_online") or not bool(nm.call("is_online"))
		if nm_ready and offline:
			errors.append_array(run_live_tests(nm))
		var vs: Node = root.get_node_or_null("VoiceService")
		if vs != null and vs.is_inside_tree() and vs.has_method("report_noise") and offline:
			errors.append_array(run_voice_tests(vs))
			errors.append_array(run_voice_pipeline_tests())
	if errors.is_empty():
		print("[test_net] OK - all checks passed")
	else:
		for e in errors:
			print("[test_net] FAIL: %s" % e)
		print("[test_net] %d check(s) failed" % errors.size())
	return errors


static func _check(condition: bool, label: String, errors: Array[String]) -> void:
	if not condition:
		errors.append(label)


static func _make_sine(count: int, frequency: float, rate: int, amplitude: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(count)
	if rate <= 0:
		return out
	var step: float = TAU * frequency / float(rate)
	for i in count:
		out[i] = amplitude * sin(step * float(i))
	return out


static func _remove_file(path: String) -> void:
	if path.is_empty():
		return
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func _u32_bytes(value: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, value)
	return b


## Builds a WAV with full control over fields so malformed / non-canonical inputs can be
## produced (stereo, odd chunks, bogus sizes, wrong bit depth, etc.).
static func _build_wav_bytes(channels: int, rate: int, bits: int, format_tag: int, data: PackedByteArray, prefix_chunks: PackedByteArray = PackedByteArray(), block_align: int = -1, data_size_field: int = -1, extra_fmt_bytes: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var fmt_payload := PackedByteArray()
	fmt_payload.resize(16)
	fmt_payload.encode_u16(0, format_tag)
	fmt_payload.encode_u16(2, channels)
	fmt_payload.encode_u32(4, rate)
	fmt_payload.encode_u32(8, rate * channels * (bits / 8))
	var align: int = block_align if block_align >= 0 else channels * (bits / 8)
	fmt_payload.encode_u16(12, align)
	fmt_payload.encode_u16(14, bits)
	if not extra_fmt_bytes.is_empty():
		fmt_payload.append_array(extra_fmt_bytes)
	var body := PackedByteArray()
	body.append_array(prefix_chunks)
	body.append_array("fmt ".to_ascii_buffer())
	body.append_array(_u32_bytes(fmt_payload.size()))
	body.append_array(fmt_payload)
	if fmt_payload.size() % 2 == 1:
		body.append(0)
	body.append_array("data".to_ascii_buffer())
	var declared_size: int = data_size_field if data_size_field >= 0 else data.size()
	body.append_array(_u32_bytes(declared_size))
	body.append_array(data)
	var out := PackedByteArray()
	out.append_array("RIFF".to_ascii_buffer())
	out.append_array(_u32_bytes(4 + body.size()))
	out.append_array("WAVE".to_ascii_buffer())
	out.append_array(body)
	return out


# ===========================================================================
# WAV tests
# ===========================================================================

static func run_wav_tests() -> Array[String]:
	var errors: Array[String] = []
	_test_wav_roundtrip(errors)
	_test_wav_stereo_and_chunks(errors)
	_test_wav_malformed(errors)
	_test_resample(errors)
	_test_pcm_helpers(errors)
	_test_wav_files(errors)
	return errors


static func _test_wav_roundtrip(errors: Array[String]) -> void:
	var n: int = 1600
	var samples := _make_sine(n, 440.0, 16000, 0.8)
	var wav: PackedByteArray = WavUtils.encode_wav_16k_mono(samples)
	_check(wav.size() == 44 + n * 2, "wav: encoded size %d != %d" % [wav.size(), 44 + n * 2], errors)
	_check(wav.slice(0, 4).get_string_from_ascii() == "RIFF", "wav: missing RIFF magic", errors)
	_check(wav.slice(8, 12).get_string_from_ascii() == "WAVE", "wav: missing WAVE magic", errors)
	_check(wav.decode_u16(20) == 1, "wav: fmt audio format should be PCM (1)", errors)
	_check(wav.decode_u16(22) == 1, "wav: fmt channels should be 1", errors)
	_check(wav.decode_u32(24) == 16000, "wav: fmt sample rate should be 16000", errors)
	_check(wav.decode_u32(28) == 32000, "wav: fmt byte rate should be 32000", errors)
	_check(wav.decode_u16(32) == 2, "wav: fmt block align should be 2", errors)
	_check(wav.decode_u16(34) == 16, "wav: fmt bits per sample should be 16", errors)
	_check(wav.decode_u32(40) == n * 2, "wav: data chunk size mismatch", errors)
	_check(wav.decode_u32(4) == 36 + n * 2, "wav: RIFF chunk size mismatch", errors)

	var info: Dictionary = WavUtils.decode_wav(wav)
	_check(bool(info.get("ok", false)), "wav: roundtrip decode failed: %s" % str(info.get("error", "")), errors)
	_check(int(info.get("sample_rate", 0)) == 16000, "wav: decoded sample rate should be 16000", errors)
	_check(int(info.get("channels", 0)) == 1, "wav: decoded channels should be 1", errors)
	_check(int(info.get("bits", 0)) == 16, "wav: decoded bits should be 16", errors)
	var out: PackedFloat32Array = info.get("samples", PackedFloat32Array())
	_check(out.size() == n, "wav: decoded sample count %d != %d" % [out.size(), n], errors)
	var max_err: float = 0.0
	for i in mini(out.size(), n):
		max_err = maxf(max_err, absf(out[i] - samples[i]))
	_check(max_err < 0.001, "wav: roundtrip max sample error %.5f exceeds 0.001" % max_err, errors)
	_check(absf(float(info.get("duration", 0.0)) - float(n) / 16000.0) < 0.0001, "wav: duration mismatch", errors)

	# Empty sample list still encodes to a valid 44-byte WAV.
	var empty_wav: PackedByteArray = WavUtils.encode_wav_16k_mono(PackedFloat32Array())
	var empty_info: Dictionary = WavUtils.decode_wav(empty_wav)
	var empty_samples: PackedFloat32Array = empty_info.get("samples", PackedFloat32Array())
	_check(empty_wav.size() == 44, "wav: empty encode should be 44 bytes (got %d)" % empty_wav.size(), errors)
	_check(bool(empty_info.get("ok", false)) and empty_samples.is_empty(), "wav: empty encode/decode should be valid and empty", errors)

	# Custom sample rate (8 kHz) roundtrips and converts through decode_wav_to_16k_mono.
	var wav8: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_sine(800, 300.0, 8000, 0.5), 8000)
	var info8: Dictionary = WavUtils.decode_wav(wav8)
	_check(bool(info8.get("ok", false)) and int(info8.get("sample_rate", 0)) == 8000, "wav: 8 kHz sample rate should roundtrip", errors)
	_check(absf(float(info8.get("duration", 0.0)) - 0.1) < 0.0001, "wav: 800 samples @ 8 kHz should be 0.1 s", errors)
	var up: PackedFloat32Array = WavUtils.decode_wav_to_16k_mono(wav8)
	_check(up.size() == 1600, "wav: decode_wav_to_16k_mono should upsample 800 -> 1600 samples (got %d)" % up.size(), errors)
	var wav32: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_sine(1600, 300.0, 32000, 0.5), 32000)
	var down: PackedFloat32Array = WavUtils.decode_wav_to_16k_mono(wav32)
	_check(down.size() == 800, "wav: decode_wav_to_16k_mono should downsample 1600 -> 800 samples (got %d)" % down.size(), errors)
	var direct16: PackedFloat32Array = WavUtils.decode_wav_to_16k_mono(wav)
	_check(direct16.size() == n, "wav: decode_wav_to_16k_mono should pass 16 kHz audio through unchanged", errors)
	_check(WavUtils.decode_wav_to_16k_mono(PackedByteArray()).is_empty(), "wav: decode_wav_to_16k_mono on empty input should be empty", errors)
	_check(WavUtils.decode_wav_to_16k_mono("garbage".to_ascii_buffer()).is_empty(), "wav: decode_wav_to_16k_mono on garbage should be empty", errors)


static func _test_wav_stereo_and_chunks(errors: Array[String]) -> void:
	# Interleaved stereo PCM16 @ 44.1 kHz, 4 frames, plus an odd-sized JUNK chunk before fmt.
	var frame_count: int = 4
	var left: Array[int] = [1000, -2000, 3000, -4000]
	var right: Array[int] = [111, -222, 333, -444]
	var stereo_data := PackedByteArray()
	stereo_data.resize(frame_count * 4)
	for i in frame_count:
		stereo_data.encode_s16(i * 4, left[i])
		stereo_data.encode_s16(i * 4 + 2, right[i])
	var prefix := PackedByteArray()
	prefix.append_array("JUNK".to_ascii_buffer())
	prefix.append_array(_u32_bytes(3))
	prefix.append_array(PackedByteArray([1, 2, 3, 0]))   # odd chunk data + pad byte
	var stereo_bytes: PackedByteArray = _build_wav_bytes(2, 44100, 16, 1, stereo_data, prefix)
	var stereo: Dictionary = WavUtils.decode_wav(stereo_bytes)
	_check(bool(stereo.get("ok", false)), "wav: stereo decode failed: %s" % str(stereo.get("error", "")), errors)
	_check(int(stereo.get("channels", 0)) == 2, "wav: stereo channels should be 2", errors)
	_check(int(stereo.get("sample_rate", 0)) == 44100, "wav: stereo sample rate should be 44100", errors)
	var stereo_samples: PackedFloat32Array = stereo.get("samples", PackedFloat32Array())
	_check(stereo_samples.size() == frame_count, "wav: stereo should return %d first-channel frames (got %d)" % [frame_count, stereo_samples.size()], errors)
	if stereo_samples.size() == frame_count:
		_check(absf(stereo_samples[0] - 1000.0 / 32768.0) < 0.0001, "wav: stereo first-channel frame 0 mismatch", errors)
		_check(absf(stereo_samples[1] + 2000.0 / 32768.0) < 0.0001, "wav: stereo first-channel frame 1 mismatch", errors)
		_check(absf(stereo_samples[2] - 3000.0 / 32768.0) < 0.0001, "wav: stereo first-channel frame 2 mismatch", errors)
		_check(absf(stereo_samples[3] + 4000.0 / 32768.0) < 0.0001, "wav: stereo first-channel frame 3 mismatch", errors)
	_check(absf(float(stereo.get("duration", 0.0)) - float(frame_count) / 44100.0) < 0.00001, "wav: stereo duration mismatch", errors)
	var stereo_16k: PackedFloat32Array = WavUtils.decode_wav_to_16k_mono(stereo_bytes)
	_check(stereo_16k.size() == int(round(float(frame_count) * 16000.0 / 44100.0)), "wav: stereo decode_wav_to_16k_mono size mismatch (got %d)" % stereo_16k.size(), errors)

	# Mono @ 16 kHz, 8 frames of data (16 bytes) used for size-field robustness checks.
	var mono_data := PackedByteArray()
	mono_data.resize(16)
	for i in 8:
		mono_data.encode_s16(i * 2, (i + 1) * 100)

	# data size field 0 (streamed writer) -> clamp to available bytes.
	var zero_size_bytes: PackedByteArray = _build_wav_bytes(1, 16000, 16, 1, mono_data, PackedByteArray(), -1, 0)
	var zero_size: Dictionary = WavUtils.decode_wav(zero_size_bytes)
	var zero_samples: PackedFloat32Array = zero_size.get("samples", PackedFloat32Array())
	_check(bool(zero_size.get("ok", false)) and zero_samples.size() == 8, "wav: data size 0 should clamp to available payload (got %d samples)" % zero_samples.size(), errors)

	# data size field 0xFFFFFFFF (oversized) -> clamp to available bytes.
	var huge_size_bytes: PackedByteArray = _build_wav_bytes(1, 16000, 16, 1, mono_data, PackedByteArray(), -1, 0x7FFFFFFF)
	var huge_size: Dictionary = WavUtils.decode_wav(huge_size_bytes)
	var huge_samples: PackedFloat32Array = huge_size.get("samples", PackedFloat32Array())
	_check(bool(huge_size.get("ok", false)) and huge_samples.size() == 8, "wav: oversized data size should clamp to available payload (got %d samples)" % huge_samples.size(), errors)

	# WAVE_FORMAT_EXTENSIBLE (0xFFFE) with PCM sub-format and 22 extra fmt bytes.
	var ext_fmt := PackedByteArray()
	ext_fmt.resize(24)
	ext_fmt.encode_u16(0, 22)          # cbSize
	ext_fmt.encode_u16(2, 16)          # valid bits
	ext_fmt.encode_u32(4, 3)           # channel mask
	ext_fmt.encode_u16(8, 1)           # sub-format: PCM
	ext_fmt.encode_u16(10, 0)
	ext_fmt.encode_u32(12, 0)
	ext_fmt.encode_u32(16, 0x00100000) # trailing GUID bytes
	ext_fmt.encode_u16(20, 0xAA)
	ext_fmt.encode_u16(22, 0x38)
	var ext_bytes: PackedByteArray = _build_wav_bytes(1, 16000, 16, 0xFFFE, mono_data, PackedByteArray(), -1, -1, ext_fmt)
	var ext_info: Dictionary = WavUtils.decode_wav(ext_bytes)
	var ext_samples: PackedFloat32Array = ext_info.get("samples", PackedFloat32Array())
	_check(bool(ext_info.get("ok", false)) and ext_samples.size() == 8, "wav: WAVE_FORMAT_EXTENSIBLE PCM16 should decode (%s)" % str(ext_info.get("error", "")), errors)

	# Wrong block_align (some writers leave it 0) must not break decoding.
	var bad_align: Dictionary = WavUtils.decode_wav(_build_wav_bytes(1, 16000, 16, 1, mono_data, PackedByteArray(), 0))
	var bad_align_samples: PackedFloat32Array = bad_align.get("samples", PackedFloat32Array())
	_check(bool(bad_align.get("ok", false)) and bad_align_samples.size() == 8, "wav: block_align 0 should be tolerated", errors)

	# Trailing partial frame is ignored.
	var odd_payload := mono_data.duplicate()
	odd_payload.append(0x7F)
	var odd_info: Dictionary = WavUtils.decode_wav(_build_wav_bytes(1, 16000, 16, 1, odd_payload))
	var odd_samples: PackedFloat32Array = odd_info.get("samples", PackedFloat32Array())
	_check(bool(odd_info.get("ok", false)) and odd_samples.size() == 8, "wav: trailing partial frame should be ignored (got %d samples)" % odd_samples.size(), errors)


static func _expect_decode_fail(bytes: PackedByteArray, label: String, errors: Array[String]) -> void:
	var info: Dictionary = WavUtils.decode_wav(bytes)
	_check(not bool(info.get("ok", true)), "wav malformed: %s should be rejected" % label, errors)
	_check(not str(info.get("error", "")).is_empty(), "wav malformed: %s should report an error message" % label, errors)
	_check(info.has("samples") and info.has("duration") and info.has("channels") and info.has("bits") and info.has("sample_rate"), "wav malformed: %s should still return the full result shape" % label, errors)
	_check(WavUtils.decode_wav_to_16k_mono(bytes).is_empty(), "wav malformed: %s decode_wav_to_16k_mono should be empty" % label, errors)


static func _test_wav_malformed(errors: Array[String]) -> void:
	var good_data := PackedByteArray()
	good_data.resize(16)
	good_data.encode_s16(0, 1234)
	_expect_decode_fail(PackedByteArray(), "empty input", errors)
	_expect_decode_fail("not a wav file at all, just some text".to_ascii_buffer(), "random text", errors)
	_expect_decode_fail("RIFF".to_ascii_buffer(), "truncated RIFF", errors)
	var rifx := "RIFX".to_ascii_buffer()
	rifx.append_array(_u32_bytes(36))
	rifx.append_array("WAVE".to_ascii_buffer())
	_expect_decode_fail(rifx, "wrong RIFF magic", errors)
	var no_chunks := PackedByteArray()
	no_chunks.append_array("RIFF".to_ascii_buffer())
	no_chunks.append_array(_u32_bytes(4))
	no_chunks.append_array("WAVE".to_ascii_buffer())
	_expect_decode_fail(no_chunks, "RIFF/WAVE without chunks", errors)

	# fmt chunk only, no data chunk.
	var fmt_only := PackedByteArray()
	fmt_only.append_array("RIFF".to_ascii_buffer())
	fmt_only.append_array(_u32_bytes(28))
	fmt_only.append_array("WAVE".to_ascii_buffer())
	fmt_only.append_array("fmt ".to_ascii_buffer())
	fmt_only.append_array(_u32_bytes(16))
	fmt_only.append_array(_build_wav_bytes(1, 16000, 16, 1, PackedByteArray()).slice(20, 36))
	_expect_decode_fail(fmt_only, "missing data chunk", errors)

	# data chunk before fmt chunk.
	var data_first := PackedByteArray()
	data_first.append_array("RIFF".to_ascii_buffer())
	data_first.append_array(_u32_bytes(4 + 8 + 4 + 24))
	data_first.append_array("WAVE".to_ascii_buffer())
	data_first.append_array("data".to_ascii_buffer())
	data_first.append_array(_u32_bytes(4))
	data_first.append_array(PackedByteArray([1, 2, 3, 4]))
	data_first.append_array("fmt ".to_ascii_buffer())
	data_first.append_array(_u32_bytes(16))
	data_first.append_array(_build_wav_bytes(1, 16000, 16, 1, PackedByteArray()).slice(20, 36))
	_expect_decode_fail(data_first, "data chunk before fmt chunk", errors)

	var valid: PackedByteArray = _build_wav_bytes(1, 16000, 16, 1, good_data)
	_expect_decode_fail(valid.slice(0, 30), "truncated fmt chunk", errors)
	_expect_decode_fail(valid.slice(0, 44), "truncated data chunk (header only)", errors)
	_expect_decode_fail("RIFF".to_ascii_buffer() + _u32_bytes(1000) + "WAVE".to_ascii_buffer() + "fmt ".to_ascii_buffer() + _u32_bytes(16) + PackedByteArray([0, 0, 1, 0, 0x80, 0x3E]), "fmt chunk shorter than 16 bytes", errors)
	_expect_decode_fail(_build_wav_bytes(1, 16000, 8, 1, good_data), "8-bit PCM", errors)
	_expect_decode_fail(_build_wav_bytes(1, 16000, 24, 1, good_data), "24-bit PCM", errors)
	_expect_decode_fail(_build_wav_bytes(1, 16000, 32, 1, good_data), "32-bit PCM", errors)
	_expect_decode_fail(_build_wav_bytes(1, 16000, 16, 3, good_data), "IEEE float format tag", errors)
	_expect_decode_fail(_build_wav_bytes(1, 16000, 16, 6, good_data), "A-law format tag", errors)
	_expect_decode_fail(_build_wav_bytes(0, 16000, 16, 1, good_data), "zero channels", errors)
	_expect_decode_fail(_build_wav_bytes(1, 0, 16, 1, good_data), "zero sample rate", errors)
	_expect_decode_fail(_build_wav_bytes(1, 500000, 16, 1, good_data), "absurd sample rate", errors)
	_expect_decode_fail(_build_wav_bytes(99, 16000, 16, 1, good_data), "absurd channel count", errors)
	# fmt chunk claiming a huge size must not hang or crash the parser.
	_expect_decode_fail("RIFF".to_ascii_buffer() + _u32_bytes(64) + "WAVE".to_ascii_buffer() + "fmt ".to_ascii_buffer() + _u32_bytes(0x7FFFFFFF) + _build_wav_bytes(1, 16000, 16, 1, PackedByteArray()).slice(20, 36), "fmt chunk size 0x7FFFFFFF", errors)
	# Chunk with a bogus huge size before a valid fmt/data pair must fail cleanly.
	_expect_decode_fail("RIFF".to_ascii_buffer() + _u32_bytes(100) + "WAVE".to_ascii_buffer() + "LIST".to_ascii_buffer() + _u32_bytes(0x7FFFFFFF) + PackedByteArray([0, 0, 0, 0]) + "fmt ".to_ascii_buffer() + _u32_bytes(16) + _build_wav_bytes(1, 16000, 16, 1, good_data).slice(20, 44), "bogus chunk size before fmt", errors)


static func _test_resample(errors: Array[String]) -> void:
	var sine := _make_sine(1600, 440.0, 16000, 0.9)
	var same: PackedFloat32Array = WavUtils.resample_mono(sine, 16000, 16000)
	_check(same.size() == sine.size(), "resample: same-rate output size mismatch", errors)
	var same_diff: float = 0.0
	for i in mini(same.size(), sine.size()):
		same_diff = maxf(same_diff, absf(same[i] - sine[i]))
	_check(same_diff == 0.0, "resample: same-rate output must equal input", errors)
	same[0] = 123.0
	_check(absf(sine[0] - 0.0) < 0.0001, "resample: same-rate must return a copy, not alias the input", errors)

	var half: PackedFloat32Array = WavUtils.resample_mono(sine, 16000, 8000)
	_check(half.size() == 800, "resample: 16k -> 8k should halve the sample count (got %d)" % half.size(), errors)
	var up: PackedFloat32Array = WavUtils.resample_mono(sine, 8000, 16000)
	_check(up.size() == 3200, "resample: 8k -> 16k should double the sample count (got %d)" % up.size(), errors)
	var x3: PackedFloat32Array = WavUtils.resample_mono(sine, 16000, 48000)
	_check(x3.size() == 4800, "resample: 16k -> 48k should triple the sample count (got %d)" % x3.size(), errors)
	var to_441: PackedFloat32Array = WavUtils.resample_mono(sine, 16000, 44100)
	_check(to_441.size() == int(round(1600.0 * 44100.0 / 16000.0)), "resample: 16k -> 44.1k size mismatch (got %d)" % to_441.size(), errors)

	var dc := PackedFloat32Array()
	dc.resize(480)
	dc.fill(0.5)
	var dc_out: PackedFloat32Array = WavUtils.resample_mono(dc, 48000, 16000)
	_check(dc_out.size() == 160, "resample: 48k -> 16k size mismatch (got %d)" % dc_out.size(), errors)
	var dc_bad: int = 0
	for i in dc_out.size():
		if absf(dc_out[i] - 0.5) > 0.00001:
			dc_bad += 1
	_check(dc_bad == 0, "resample: constant signal should stay constant (%d deviations)" % dc_bad, errors)

	var peak: float = 0.0
	var non_finite: int = 0
	for i in half.size():
		var v: float = half[i]
		if is_nan(v) or is_inf(v):
			non_finite += 1
			continue
		peak = maxf(peak, absf(v))
	_check(non_finite == 0, "resample: output must not contain NaN/Inf", errors)
	_check(peak > 0.6 and peak <= 1.0, "resample: sine peak %.3f out of expected range" % peak, errors)

	_check(WavUtils.resample_mono(PackedFloat32Array(), 16000, 8000).is_empty(), "resample: empty input should return empty", errors)
	_check(WavUtils.resample_mono(sine, 0, 8000).is_empty(), "resample: zero source rate should return empty", errors)
	_check(WavUtils.resample_mono(sine, 16000, 0).is_empty(), "resample: zero target rate should return empty", errors)
	_check(WavUtils.resample_mono(sine, -16000, 8000).is_empty(), "resample: negative rate should return empty", errors)
	var tiny: PackedFloat32Array = WavUtils.resample_mono(PackedFloat32Array([0.25]), 16000, 8000)
	_check(tiny.size() >= 1 and tiny.size() == 1, "resample: single sample should not crash", errors)


static func _test_pcm_helpers(errors: Array[String]) -> void:
	var bytes: PackedByteArray = WavUtils.float_to_s16(PackedFloat32Array([1.0, -1.0, 0.0, 0.5, 2.0, -3.0]))
	_check(bytes.size() == 12, "pcm: 6 samples should encode to 12 bytes (got %d)" % bytes.size(), errors)
	if bytes.size() == 12:
		_check(bytes[0] == 0xFF and bytes[1] == 0x7F, "pcm: +1.0 should encode to 0x7FFF little-endian", errors)
		_check(bytes[2] == 0x01 and bytes[3] == 0x80, "pcm: -1.0 should encode to -32767 (0x8001 little-endian, got %02X %02X)" % [bytes[2], bytes[3]], errors)
		_check(bytes[4] == 0x00 and bytes[5] == 0x00, "pcm: 0.0 should encode to 0x0000", errors)
		_check(bytes[6] == 0x00 and bytes[7] == 0x40, "pcm: 0.5 should encode to 0x4000 little-endian (got %02X %02X)" % [bytes[6], bytes[7]], errors)
		_check(bytes[8] == 0xFF and bytes[9] == 0x7F, "pcm: > 1.0 should clamp to 0x7FFF", errors)
		_check(bytes[10] == 0x01 and bytes[11] == 0x80, "pcm: < -1.0 should clamp to -32767 (0x8001 little-endian, got %02X %02X)" % [bytes[10], bytes[11]], errors)
	var back: PackedFloat32Array = WavUtils.s16_to_float(bytes)
	_check(back.size() == 6, "pcm: decoding 12 bytes should give 6 samples (got %d)" % back.size(), errors)
	if back.size() == 6:
		_check(absf(back[0] - 1.0) < 0.0001, "pcm: +1.0 roundtrip mismatch", errors)
		_check(absf(back[1] + 1.0) < 0.0001, "pcm: -1.0 roundtrip mismatch", errors)
		_check(absf(back[2]) < 0.0001, "pcm: 0.0 roundtrip mismatch", errors)
		_check(absf(back[3] - 0.5) < 0.001, "pcm: 0.5 roundtrip mismatch", errors)
	var odd: PackedFloat32Array = WavUtils.s16_to_float(PackedByteArray([0x00, 0x40, 0x7F]))
	_check(odd.size() == 1 and absf(odd[0] - 0.5) < 0.001, "pcm: odd trailing byte should be ignored", errors)
	_check(WavUtils.float_to_s16(PackedFloat32Array()).is_empty(), "pcm: empty float input should give empty bytes", errors)
	_check(WavUtils.s16_to_float(PackedByteArray()).is_empty(), "pcm: empty bytes should give empty samples", errors)
	var nan_bytes: PackedByteArray = WavUtils.float_to_s16(PackedFloat32Array([NAN]))
	_check(nan_bytes.size() == 2 and nan_bytes[0] == 0 and nan_bytes[1] == 0, "pcm: NaN should encode as silence", errors)
	# Full-range sweep must stay finite and in range.
	var sweep := PackedFloat32Array()
	sweep.resize(256)
	for i in 256:
		sweep[i] = -1.1 + 2.2 * float(i) / 255.0
	var sweep_back: PackedFloat32Array = WavUtils.s16_to_float(WavUtils.float_to_s16(sweep))
	var sweep_bad: int = 0
	for i in sweep_back.size():
		if is_nan(sweep_back[i]) or sweep_back[i] < -1.0 or sweep_back[i] > 1.0:
			sweep_bad += 1
	_check(sweep_back.size() == 256 and sweep_bad == 0, "pcm: full-range sweep should stay finite and in [-1, 1]", errors)


static func _test_wav_files(errors: Array[String]) -> void:
	var suffix: String = "%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	var path: String = "user://test_net_wav_%s.wav" % suffix
	var samples := _make_sine(800, 220.0, 16000, 0.6)
	var wrote: bool = WavUtils.write_wav_file(path, samples, 16000)
	_check(wrote, "wav file: write_wav_file should succeed", errors)
	_check(FileAccess.file_exists(path), "wav file: written file should exist", errors)
	var read_bytes: PackedByteArray = WavUtils.read_wav_file(path)
	var expected: PackedByteArray = WavUtils.encode_wav_16k_mono(samples, 16000)
	_check(read_bytes == expected, "wav file: read_wav_file should return the encoded bytes", errors)
	var info: Dictionary = WavUtils.decode_wav(read_bytes)
	var decoded: PackedFloat32Array = info.get("samples", PackedFloat32Array())
	_check(bool(info.get("ok", false)) and decoded.size() == 800, "wav file: written file should decode back to 800 samples", errors)
	_remove_file(path)
	_check(not FileAccess.file_exists(path), "wav file: temp file should be cleaned up", errors)

	# Parent directories are created automatically.
	var dir_path: String = "user://test_net_%s" % suffix
	var nested_path: String = "%s/nested/cal.wav" % dir_path
	var nested_ok: bool = WavUtils.write_wav_file(nested_path, _make_sine(160, 300.0, 16000, 0.4), 16000)
	_check(nested_ok and FileAccess.file_exists(nested_path), "wav file: write_wav_file should create missing parent directories", errors)
	_remove_file(nested_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("%s/nested" % dir_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir_path))

	_check(WavUtils.read_wav_file("user://definitely_missing_%s.wav" % suffix).is_empty(), "wav file: reading a missing file should return empty", errors)
	_check(WavUtils.read_wav_file("").is_empty(), "wav file: reading an empty path should return empty", errors)
	_check(WavUtils.read_wav_file("%s/missing.wav" % dir_path).is_empty(), "wav file: reading from a missing directory should return empty", errors)
	_check(not WavUtils.write_wav_file("", samples), "wav file: writing an empty path should fail", errors)


# ===========================================================================
# Profile / meta-progression tests (NetworkManager script instantiated detached)
# ===========================================================================

static func run_profile_tests() -> Array[String]:
	var errors: Array[String] = []
	var nm_script: Script = load(NETWORK_MANAGER_SCRIPT)
	if nm_script == null:
		errors.append("profile: could not load %s" % NETWORK_MANAGER_SCRIPT)
		return errors
	var suffix: String = "%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	var temp_path: String = "user://test_net_profile_%s.cfg" % suffix
	var abs_path: String = ProjectSettings.globalize_path(temp_path)
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(abs_path)

	var nm: Node = nm_script.new()
	nm.set("profile_path", temp_path)

	# --- Fresh profile creation ------------------------------------------------
	nm.call("_load_or_create_profile")
	var prof: Dictionary = nm.get("profile")
	var uuid: String = str(prof.get("uuid", ""))
	_check(_is_valid_uuid(uuid), "profile: generated uuid '%s' is invalid" % uuid, errors)
	_check(uuid.length() >= 16, "profile: uuid should look like a UUID (got '%s')" % uuid, errors)
	_check(str(prof.get("name", "")) != "", "profile: default name should be non-empty", errors)
	_check(prof.get("suit_color", null) is Color, "profile: suit_color should be a Color", errors)
	_check(["standard", "split", "halo", "veteran"].has(str(prof.get("visor", ""))), "profile: default visor should be a valid style", errors)
	_check(str(prof.get("chassis", "")) == "recon", "profile: default chassis should be 'recon' (got '%s')" % str(prof.get("chassis", "")), errors)
	_check(not bool(nm.call("has_seen_intro")), "profile: has_seen_intro() should default to false on a fresh profile", errors)
	_check(prof.get("intro_seen", null) is bool and bool(prof.get("intro_seen", true)) == false, "profile: default intro_seen should be boolean false (got %s)" % str(prof.get("intro_seen", null)), errors)
	_check(int(prof.get("core_data", -1)) == 0, "profile: new profile core_data should be 0", errors)
	var meta: Dictionary = prof.get("meta_upgrades", {})
	_check(meta.size() == 3 and int(meta.get("vitality", -1)) == 0 and int(meta.get("battery", -1)) == 0 and int(meta.get("stamina", -1)) == 0, "profile: new meta_upgrades should be {vitality:0, battery:0, stamina:0}", errors)
	_check(FileAccess.file_exists(temp_path), "profile: user profile file should be created", errors)

	var cfg := ConfigFile.new()
	var load_err: int = cfg.load(temp_path)
	_check(load_err == OK and cfg.has_section("profile"), "profile: cfg file should contain [profile]", errors)
	for key in ["uuid", "name", "suit_color", "visor", "chassis", "intro_seen", "core_data", "meta_vitality", "meta_battery", "meta_stamina"]:
		_check(cfg.has_section_key("profile", key), "profile: cfg missing key '%s'" % key, errors)
	_check(str(cfg.get_value("profile", "chassis", "")) == "recon", "profile: cfg chassis should be saved as 'recon' by default (got '%s')" % str(cfg.get_value("profile", "chassis", "")), errors)
	var cfg_intro: Variant = cfg.get_value("profile", "intro_seen", null)
	_check(cfg_intro is bool and bool(cfg_intro) == false, "profile: cfg intro_seen should be saved as boolean false by default (got %s)" % str(cfg_intro), errors)
	var cfg_color: Variant = cfg.get_value("profile", "suit_color", "")
	_check(cfg_color is String and (cfg_color as String).length() == 8, "profile: suit_color should be stored as 8-digit html rgba (got '%s')" % str(cfg_color), errors)

	# --- UUID persists across instances ---------------------------------------
	var nm_persist: Node = nm_script.new()
	nm_persist.set("profile_path", temp_path)
	nm_persist.call("_load_or_create_profile")
	var prof_persist: Dictionary = nm_persist.get("profile")
	_check(str(prof_persist.get("uuid", "")) == uuid, "profile: uuid should persist across loads", errors)
	nm_persist.free()

	# --- update_profile --------------------------------------------------------
	var updated_count: Array[int] = [0]
	var on_profile_updated: Callable = func(_p: Dictionary) -> void:
		updated_count[0] += 1
	nm.connect("profile_updated", on_profile_updated)

	var long_name: String = "  Commander\n\t" + "X".repeat(40) + "  "
	nm.call("update_profile", {"name": long_name, "visor": "halo", "suit_color": Color(0.8, 0.2, 0.1, 1.0)})
	prof = nm.get("profile")
	var stored_name: String = str(prof.get("name", ""))
	_check(stored_name.length() <= 20 and stored_name.length() > 0, "profile: name should be sanitized to <= 20 chars (got '%s')" % stored_name, errors)
	_check(not stored_name.contains("\n") and not stored_name.contains("\t"), "profile: name should not contain control characters", errors)
	_check(stored_name.begins_with("Commander"), "profile: sanitized name should keep the readable prefix (got '%s')" % stored_name, errors)
	_check(str(prof.get("visor", "")) == "halo", "profile: visor update should apply", errors)
	var updated_color: Color = prof.get("suit_color", Color.BLACK)
	_check(absf(updated_color.r - 0.8) < 0.01 and absf(updated_color.g - 0.2) < 0.01 and absf(updated_color.b - 0.1) < 0.01 and is_equal_approx(updated_color.a, 1.0), "profile: suit_color update should apply", errors)
	_check(updated_count[0] == 1, "profile: update_profile should emit profile_updated once (got %d)" % updated_count[0], errors)

	# Invalid / empty fields are ignored and emit nothing.
	nm.call("update_profile", {"name": "", "visor": "bogus", "chassis": "tank", "suit_color": "not-a-color", "uuid": "hacked", "core_data": 999999, "meta_upgrades": {"vitality": 3}})
	prof = nm.get("profile")
	_check(str(prof.get("visor", "")) == "halo", "profile: invalid visor should be ignored", errors)
	_check(str(prof.get("chassis", "")) == "recon", "profile: invalid chassis should be ignored (current 'recon' kept, got '%s')" % str(prof.get("chassis", "")), errors)
	_check(str(prof.get("name", "")) == stored_name, "profile: empty name should be ignored", errors)
	_check(str(prof.get("uuid", "")) == uuid, "profile: update_profile must not change uuid", errors)
	_check(int(prof.get("core_data", -1)) == 0, "profile: update_profile must not change core_data", errors)
	_check(int((prof.get("meta_upgrades", {}) as Dictionary).get("vitality", -1)) == 0, "profile: update_profile must not change meta upgrades", errors)
	_check(updated_count[0] == 1, "profile: ignored-only patch should not emit profile_updated", errors)

	# Color accepted as an html string; alpha is normalized to 1.
	nm.call("update_profile", {"suit_color": "336699ff"})
	var html_color: Color = (nm.get("profile") as Dictionary).get("suit_color", Color.BLACK)
	_check(absf(html_color.r - 0.2) < 0.01 and absf(html_color.g - 0.4) < 0.01 and absf(html_color.b - 0.6) < 0.01, "profile: html string suit_color should be accepted", errors)
	nm.call("update_profile", {"name": "Nova", "visor": "veteran", "chassis": "searcher", "suit_color": Color(0.2, 0.4, 0.6, 1.0)})
	_check(updated_count[0] == 3, "profile: valid patches should each emit profile_updated (got %d)" % updated_count[0], errors)
	_check(str((nm.get("profile") as Dictionary).get("chassis", "")) == "searcher", "profile: chassis update should apply (got '%s')" % str((nm.get("profile") as Dictionary).get("chassis", "")), errors)
	# Non-string / mixed-case / wrong-type chassis values are rejected by the patch sanitizer.
	var bad_chassis_mixed: Dictionary = nm.call("_sanitize_profile_patch", {"chassis": "Bulwark"})
	_check(bad_chassis_mixed.is_empty(), "profile: chassis id is case-sensitive and must be an exact allowed id (got %s)" % str(bad_chassis_mixed), errors)
	var bad_chassis_int: Dictionary = nm.call("_sanitize_profile_patch", {"chassis": 7})
	_check(bad_chassis_int.is_empty(), "profile: non-string chassis must be ignored", errors)
	_check(nm.call("_sanitize_profile_patch", {"chassis": "bulwark"}) == {"chassis": "bulwark"}, "profile: valid chassis patch should pass through sanitizer", errors)

	# Persistence of the updated profile.
	var nm_reload: Node = nm_script.new()
	nm_reload.set("profile_path", temp_path)
	nm_reload.call("_load_or_create_profile")
	var reloaded: Dictionary = nm_reload.get("profile")
	_check(str(reloaded.get("uuid", "")) == uuid, "profile: uuid should persist after updates", errors)
	_check(str(reloaded.get("name", "")) == "Nova", "profile: updated name should persist (got '%s')" % str(reloaded.get("name", "")), errors)
	_check(str(reloaded.get("visor", "")) == "veteran", "profile: updated visor should persist", errors)
	_check(str(reloaded.get("chassis", "")) == "searcher", "profile: updated chassis should persist (got '%s')" % str(reloaded.get("chassis", "")), errors)
	var reloaded_color: Color = reloaded.get("suit_color", Color.BLACK)
	_check(absf(reloaded_color.r - 0.2) < 0.01 and absf(reloaded_color.g - 0.4) < 0.01 and absf(reloaded_color.b - 0.6) < 0.01, "profile: updated suit_color should persist", errors)
	var persisted_cfg := ConfigFile.new()
	_check(persisted_cfg.load(temp_path) == OK and str(persisted_cfg.get_value("profile", "chassis", "")) == "searcher", "profile: cfg [profile] chassis should hold the persisted id", errors)
	nm_reload.free()

	# --- First-launch intro flag (intro_seen) ----------------------------------
	_check(not bool(nm.call("has_seen_intro")), "intro: has_seen_intro() should still be false before marking", errors)
	_check(nm.get("profile").get("intro_seen", null) is bool and bool(nm.get("profile").get("intro_seen", true)) == false, "intro: profile.intro_seen should be false before marking", errors)
	var intro_updates: Array = []
	var on_intro_profile: Callable = func(p: Dictionary) -> void: intro_updates.append(p.duplicate(true))
	nm.connect("profile_updated", on_intro_profile)
	nm.call("mark_intro_seen")
	_check(bool(nm.call("has_seen_intro")), "intro: mark_intro_seen() should flip has_seen_intro() to true", errors)
	_check(intro_updates.size() == 1, "intro: mark_intro_seen() should emit profile_updated exactly once on change (got %d)" % intro_updates.size(), errors)
	if intro_updates.size() >= 1:
		_check(bool((intro_updates[0] as Dictionary).get("intro_seen", false)), "intro: profile_updated payload should carry intro_seen=true", errors)
	var intro_cfg := ConfigFile.new()
	_check(intro_cfg.load(temp_path) == OK and intro_cfg.get_value("profile", "intro_seen", null) is bool and bool(intro_cfg.get_value("profile", "intro_seen", false)) == true, "intro: mark_intro_seen() should persist intro_seen=true to cfg", errors)
	_check(intro_cfg.load(temp_path) == OK and str(intro_cfg.get_value("profile", "chassis", "")) == "searcher" and int(intro_cfg.get_value("profile", "core_data", -1)) == 0, "intro: marking intro must preserve other persisted profile fields", errors)
	# Idempotent: a second call neither changes state nor emits profile_updated.
	nm.call("mark_intro_seen")
	nm.call("mark_intro_seen")
	_check(intro_updates.size() == 1, "intro: repeated mark_intro_seen() must not emit profile_updated again (got %d)" % intro_updates.size(), errors)
	_check(bool(nm.call("has_seen_intro")), "intro: has_seen_intro() should stay true after repeated calls", errors)
	# Roundtrip: a new instance loading the same cfg reports intro seen.
	var nm_intro: Node = nm_script.new()
	nm_intro.set("profile_path", temp_path)
	_check(bool(nm_intro.call("has_seen_intro")), "intro: new instance should lazily load intro_seen=true", errors)
	_check(str((nm_intro.call("get_profile") as Dictionary).get("chassis", "")) == "searcher" and str((nm_intro.call("get_profile") as Dictionary).get("name", "")) == "Nova", "intro: reloaded profile should keep chassis/name", errors)
	nm_intro.call("_load_or_create_profile")
	_check(bool(nm_intro.call("has_seen_intro")), "intro: explicit reload should keep intro_seen=true", errors)
	nm_intro.free()
	# Other profile updates (color/name/visor/chassis) must not reset intro_seen.
	nm.call("update_profile", {"suit_color": Color(0.1, 0.2, 0.3, 1.0), "chassis": "bulwark", "name": "IntroKeeper"})
	_check(bool(nm.call("has_seen_intro")), "intro: update_profile(color/chassis/name) must not reset intro_seen", errors)
	var intro_cfg2 := ConfigFile.new()
	_check(intro_cfg2.load(temp_path) == OK and bool(intro_cfg2.get_value("profile", "intro_seen", false)) and str(intro_cfg2.get_value("profile", "chassis", "")) == "bulwark" and str(intro_cfg2.get_value("profile", "name", "")) == "IntroKeeper", "intro: update_profile should persist changes while keeping intro_seen=true", errors)
	_check((nm.call("get_profile") as Dictionary).get("intro_seen", false) == true, "intro: get_profile() should include intro_seen=true", errors)
	var intro_copy: Dictionary = nm.call("get_profile")
	intro_copy["intro_seen"] = false
	_check(bool(nm.call("has_seen_intro")), "intro: mutating get_profile() copy must not reset intro_seen", errors)
	# Invalid-only patch emits nothing and does not touch intro_seen.
	var intro_ev_before: int = intro_updates.size()
	nm.call("update_profile", {"chassis": "nope"})
	_check(intro_updates.size() == intro_ev_before and bool(nm.call("has_seen_intro")), "intro: invalid profile patch should leave intro_seen and signal count unchanged", errors)
	# Roster entries do not expose the local-only intro flag.
	var intro_roster_entry: Dictionary = nm.call("_make_roster_entry", 1, uuid, "Nova", Color(0.2, 0.4, 0.6, 1.0), "veteran", true, "searcher")
	_check(not intro_roster_entry.has("intro_seen"), "intro: roster entries must not include local-only intro_seen", errors)
	_check(not (nm.call("get_local_info") as Dictionary).has("intro_seen"), "intro: get_local_info()/register payload must not include local-only intro_seen", errors)
	# External bad type in the profile dict is normalized back to false on save/load.
	(nm.get("profile") as Dictionary)["intro_seen"] = "yes"
	_check(not bool(nm.call("has_seen_intro")), "intro: non-bool intro_seen should read as false", errors)
	nm.call("_save_profile")
	var intro_cfg3 := ConfigFile.new()
	_check(intro_cfg3.load(temp_path) == OK and intro_cfg3.get_value("profile", "intro_seen", null) is bool and bool(intro_cfg3.get_value("profile", "intro_seen", true)) == false, "intro: non-bool intro_seen should be normalized to boolean false in cfg", errors)
	nm.call("mark_intro_seen")
	_check(bool(nm.call("has_seen_intro")) and intro_updates.size() == intro_ev_before + 1, "intro: mark_intro_seen() after normalization should flip false->true and emit once", errors)
	nm.disconnect("profile_updated", on_intro_profile)
	# Restore the main test profile to the expected state for later sections.
	nm.call("update_profile", {"name": "Nova", "suit_color": Color(0.2, 0.4, 0.6, 1.0), "visor": "veteran", "chassis": "searcher"})

	# --- Offline API surface ---------------------------------------------------
	_check(not bool(nm.call("is_host")), "profile: detached NetworkManager is_host() should be false", errors)
	_check(not bool(nm.call("is_online")), "profile: detached NetworkManager is_online() should be false", errors)
	_check(int(nm.call("get_local_peer_id")) == 1, "profile: offline get_local_peer_id() should be 1", errors)
	var local_info: Dictionary = nm.call("get_local_info")
	_check(int(local_info.get("peer_id", 0)) == 1 and str(local_info.get("uuid", "")) == uuid and str(local_info.get("name", "")) == "Nova" and bool(local_info.get("alive", false)) and local_info.get("suit_color", null) is Color and str(local_info.get("visor", "")) == "veteran" and str(local_info.get("chassis", "")) == "searcher", "profile: get_local_info() shape/content mismatch", errors)
	_check((nm.call("get_players") as Dictionary).is_empty(), "profile: offline get_players() should be empty", errors)
	_check((nm.call("get_player", 1) as Dictionary).is_empty(), "profile: offline get_player(1) should be empty", errors)
	_check(nm.call("get_visor_styles") == ["standard", "split", "halo", "veteran"], "profile: get_visor_styles() mismatch", errors)
	var prof_copy: Dictionary = nm.call("get_profile")
	_check(str(prof_copy.get("chassis", "")) == "searcher", "profile: get_profile() should include chassis", errors)
	prof_copy["chassis"] = "recon"
	_check(str((nm.get("profile") as Dictionary).get("chassis", "")) == "searcher", "profile: mutating get_profile() copy must not change the live profile chassis", errors)

	# --- Chassis catalog API -----------------------------------------------------
	var consts: Dictionary = nm_script.get_script_constant_map()
	_check(str(consts.get("DEFAULT_CHASSIS", "")) == "recon", "chassis: DEFAULT_CHASSIS constant should be 'recon' (got '%s')" % str(consts.get("DEFAULT_CHASSIS", "")), errors)
	var const_ids: Variant = consts.get("CHASSIS_IDS", [])
	_check(const_ids == ["recon", "bulwark", "searcher"], "chassis: CHASSIS_IDS constant should be ['recon','bulwark','searcher'] (got %s)" % str(const_ids), errors)
	var styles: Array = nm.call("get_chassis_styles")
	_check(styles.size() == 3, "chassis: get_chassis_styles() should return 3 entries (got %d)" % styles.size(), errors)
	var expected_styles: Array = [
		{"id": "recon", "name": "Recon Mk I", "desc": "Standard autonomous recon frame — balanced armor, recorder pack and optics."},
		{"id": "bulwark", "name": "Bulwark Mk II", "desc": "Heavy siege-frame chassis — thicker armor plating and a reinforced recorder pack."},
		{"id": "searcher", "name": "Searcher Mk III", "desc": "Long-range scout frame — lighter limbs, tall antenna array and extended optics."},
	]
	for i in mini(styles.size(), expected_styles.size()):
		var st_entry: Dictionary = styles[i]
		var exp_entry: Dictionary = expected_styles[i]
		_check(str(st_entry.get("id", "")) == str(exp_entry.get("id", "")), "chassis: style[%d] id mismatch (got '%s')" % [i, str(st_entry.get("id", ""))], errors)
		_check(str(st_entry.get("name", "")) == str(exp_entry.get("name", "")), "chassis: style[%d] name mismatch (got '%s')" % [i, str(st_entry.get("name", ""))], errors)
		_check(str(st_entry.get("desc", "")) == str(exp_entry.get("desc", "")), "chassis: style[%d] desc mismatch (got '%s')" % [i, str(st_entry.get("desc", ""))], errors)
		_check(st_entry.keys().size() == 3, "chassis: style[%d] should have exactly id/name/desc keys (got %s)" % [i, str(st_entry.keys())], errors)
	var bulwark_def: Dictionary = nm.call("get_chassis_def", "bulwark")
	_check(str(bulwark_def.get("id", "")) == "bulwark" and str(bulwark_def.get("name", "")) == "Bulwark Mk II" and str(bulwark_def.get("desc", "")).begins_with("Heavy siege-frame chassis"), "chassis: get_chassis_def('bulwark') mismatch (%s)" % str(bulwark_def), errors)
	_check((nm.call("get_chassis_def", "nope") as Dictionary).is_empty(), "chassis: get_chassis_def(unknown) should be {}", errors)
	# Returned catalog entries are fresh copies.
	styles[0]["name"] = "Hacked"
	styles.clear()
	bulwark_def["name"] = "Hacked"
	var styles_again: Array = nm.call("get_chassis_styles")
	_check(styles_again.size() == 3 and str((styles_again[0] as Dictionary).get("name", "")) == "Recon Mk I", "chassis: get_chassis_styles() must return fresh copies", errors)
	_check(str((nm.call("get_chassis_def", "bulwark") as Dictionary).get("name", "")) == "Bulwark Mk II", "chassis: get_chassis_def() must return a fresh copy", errors)

	# --- Roster entries: chassis sanitize/default (old rosters without chassis) --
	var raw_roster: Dictionary = {
		1: {"peer_id": 1, "uuid": "u1", "name": "One", "suit_color": Color(0.2, 0.4, 0.6, 1.0), "visor": "halo", "chassis": "bulwark", "alive": true},
		2: {"peer_id": 2, "uuid": "u2", "name": "Two", "suit_color": Color(0.5, 0.5, 0.5, 1.0), "visor": "standard", "alive": true},
		3: {"peer_id": 3, "uuid": "u3", "name": "Three", "suit_color": Color(0.5, 0.5, 0.5, 1.0), "visor": "split", "chassis": "mech", "alive": false},
		4: {"peer_id": 4, "uuid": "u4", "name": "Four", "suit_color": Color(0.5, 0.5, 0.5, 1.0), "visor": "veteran", "chassis": 99, "alive": true},
		5: {"peer_id": 5, "uuid": "u5", "name": "Five", "suit_color": Color(0.5, 0.5, 0.5, 1.0), "visor": "standard", "chassis": "searcher", "alive": true},
	}
	var clean_roster: Dictionary = nm.call("_sanitize_roster", raw_roster)
	_check(clean_roster.size() == 5, "roster: _sanitize_roster should keep all 5 valid entries (got %d)" % clean_roster.size(), errors)
	if clean_roster.has(1):
		var r1: Dictionary = clean_roster[1]
		_check(str(r1.get("chassis", "")) == "bulwark" and str(r1.get("visor", "")) == "halo", "roster: valid chassis 'bulwark' should be preserved through sanitize", errors)
		_check(r1.keys().size() == 7 and r1.has("chassis") and r1.has("visor"), "roster: sanitized entry should have 7 keys incl. chassis (got %s)" % str(r1.keys()), errors)
	if clean_roster.has(2):
		var r2: Dictionary = clean_roster[2]
		_check(str(r2.get("chassis", "")) == "recon", "roster: missing chassis (legacy roster) should default to 'recon' (got '%s')" % str(r2.get("chassis", "")), errors)
	if clean_roster.has(3):
		var r3: Dictionary = clean_roster[3]
		_check(str(r3.get("chassis", "")) == "recon" and bool(r3.get("alive", true)) == false, "roster: invalid chassis 'mech' should fall back to 'recon' and keep alive flag", errors)
	if clean_roster.has(4):
		var r4: Dictionary = clean_roster[4]
		_check(str(r4.get("chassis", "")) == "recon", "roster: non-string chassis should fall back to 'recon'", errors)
	if clean_roster.has(5):
		var r5: Dictionary = clean_roster[5]
		_check(str(r5.get("chassis", "")) == "searcher", "roster: valid chassis 'searcher' should be preserved", errors)
	var made_default: Dictionary = nm.call("_make_roster_entry", 6, "u6", "Six", Color(0.3, 0.3, 0.3, 1.0), "split", true)
	_check(str(made_default.get("chassis", "")) == "recon" and made_default.keys().size() == 7, "roster: _make_roster_entry default chassis should be 'recon'", errors)
	var made_bulwark: Dictionary = nm.call("_make_roster_entry", 7, "u7", "Seven", Color(0.3, 0.3, 0.3, 1.0), "split", true, "bulwark")
	_check(str(made_bulwark.get("chassis", "")) == "bulwark", "roster: _make_roster_entry should keep a valid chassis argument", errors)
	var made_invalid: Dictionary = nm.call("_make_roster_entry", 8, "u8", "Eight", Color(0.3, 0.3, 0.3, 1.0), "split", true, "tank")
	_check(str(made_invalid.get("chassis", "")) == "recon", "roster: _make_roster_entry should sanitize an invalid chassis argument to 'recon'", errors)

	# Roster cap: sanitize never yields more than MAX_PLAYERS (8) entries, and drops
	# invalid keys/values (non-int keys, peer ids <= 0, non-dictionary entries).
	var big_roster: Dictionary = {}
	for pid in range(1, 13):
		big_roster[pid] = {"peer_id": pid, "uuid": "u%d" % pid, "name": "P%d" % pid, "suit_color": Color(0.3, 0.3, 0.3, 1.0), "visor": "standard", "chassis": "recon", "alive": true}
	big_roster["strkey"] = {"peer_id": 99, "uuid": "u99", "name": "Bad", "alive": true}
	big_roster[0] = {"peer_id": 0, "uuid": "u0", "name": "Zero", "alive": true}
	big_roster[-3] = {"peer_id": -3, "uuid": "uneg", "name": "Neg", "alive": true}
	big_roster[50] = "not-a-dictionary"
	var capped_roster: Dictionary = nm.call("_sanitize_roster", big_roster)
	_check(capped_roster.size() == 8, "roster: _sanitize_roster should cap at 8 entries (got %d)" % capped_roster.size(), errors)
	_check(not capped_roster.has("strkey") and not capped_roster.has(0) and not capped_roster.has(-3) and not capped_roster.has(50), "roster: _sanitize_roster must drop non-int keys, peer ids <= 0 and non-dict entries", errors)
	for pid_kept in capped_roster.keys():
		var kept_entry: Dictionary = capped_roster[pid_kept]
		_check(int(pid_kept) >= 1 and kept_entry.keys().size() == 7 and kept_entry.has("chassis"), "roster: capped entry %s should be a full 7-key sanitized entry" % str(pid_kept), errors)

	# RPC guard: handlers ignore calls with no remote sender (sender <= 1) / detached host.
	var guard_roster_events: Array[int] = [0]
	var on_guard_roster: Callable = func(_r: Dictionary) -> void: guard_roster_events[0] += 1
	nm.connect("roster_updated", on_guard_roster)
	nm.call("_register_player", {"name": "Intruder", "uuid": "u-intruder", "suit_color": Color(0.9, 0.1, 0.1, 1.0), "visor": "halo", "chassis": "bulwark", "alive": true})
	_check((nm.call("get_players") as Dictionary).is_empty() and guard_roster_events[0] == 0, "roster: _register_player without a remote host/sender must be ignored", errors)
	nm.call("_request_profile_update", {"name": "Hijack", "chassis": "bulwark"})
	_check(str((nm.get("profile") as Dictionary).get("name", "")) == "Nova" and str((nm.get("profile") as Dictionary).get("chassis", "")) == "searcher", "roster: _request_profile_update without a registered remote sender must be ignored", errors)
	nm.call("_sync_roster", raw_roster)
	_check((nm.call("get_players") as Dictionary).is_empty(), "roster: _sync_roster must be ignored outside client mode", errors)
	nm.disconnect("roster_updated", on_guard_roster)

	# --- Meta upgrade definitions ----------------------------------------------
	var defs: Array = nm.call("get_meta_upgrade_defs")
	_check(defs.size() == 3, "meta: expected 3 upgrade defs (got %d)" % defs.size(), errors)
	var def_ids: Array = []
	for d in defs:
		var def_dict: Dictionary = d
		var def_id: String = str(def_dict.get("id", ""))
		def_ids.append(def_id)
		_check(str(def_dict.get("name", "")) != "" and str(def_dict.get("desc", "")) != "", "meta: def '%s' should have name and desc" % def_id, errors)
		_check(int(def_dict.get("max_level", 0)) == 3, "meta: def '%s' max_level should be 3" % def_id, errors)
		_check(def_dict.get("costs", []) == [40, 80, 140], "meta: def '%s' costs should be [40, 80, 140]" % def_id, errors)
		_check(float(def_dict.get("per_level", 0.0)) > 0.0, "meta: def '%s' per_level should be > 0" % def_id, errors)
	_check(def_ids == ["vitality", "battery", "stamina"], "meta: def order should be vitality, battery, stamina (got %s)" % str(def_ids), errors)
	_check((nm.call("get_meta_upgrade_def", "nope") as Dictionary).is_empty(), "meta: unknown upgrade def should be {}", errors)
	var vitality_def: Dictionary = nm.call("get_meta_upgrade_def", "vitality")
	_check(is_equal_approx(float(vitality_def.get("per_level", 0.0)), 10.0), "meta: vitality per_level should be 10", errors)
	_check(is_equal_approx(float((nm.call("get_meta_upgrade_def", "battery") as Dictionary).get("per_level", 0.0)), 0.15), "meta: battery per_level should be 0.15", errors)
	_check(is_equal_approx(float((nm.call("get_meta_upgrade_def", "stamina") as Dictionary).get("per_level", 0.0)), 10.0), "meta: stamina per_level should be 10", errors)
	# Returned defs must be copies (mutating them must not corrupt future calls).
	var costs_ref: Array = vitality_def.get("costs", [])
	costs_ref.append(999)
	var vitality_def_again: Dictionary = nm.call("get_meta_upgrade_def", "vitality")
	_check(vitality_def_again.get("costs", []) == [40, 80, 140], "meta: get_meta_upgrade_def should return a fresh copy", errors)

	# --- Core Data + purchases --------------------------------------------------
	var bonuses0: Dictionary = nm.call("get_meta_bonuses")
	_check(is_zero_approx(float(bonuses0.get("max_health_add", -1.0))) and is_equal_approx(float(bonuses0.get("battery_mult", -1.0)), 1.0) and is_zero_approx(float(bonuses0.get("stamina_add", -1.0))), "meta: base bonuses should be {0, 1.0, 0} (got %s)" % str(bonuses0), errors)

	var count_before: int = updated_count[0]
	nm.call("add_core_data", -25)
	nm.call("add_core_data", 0)
	_check(int(nm.call("get_core_data")) == 0, "meta: add_core_data must never make Core Data negative", errors)
	_check(updated_count[0] == count_before, "meta: non-positive add_core_data should not emit profile_updated", errors)
	nm.call("add_core_data", 100)
	_check(int(nm.call("get_core_data")) == 100, "meta: add_core_data(100) should yield 100", errors)
	_check(updated_count[0] == count_before + 1, "meta: add_core_data should emit profile_updated", errors)

	# Vitality: level 1 costs 40, level 2 costs 80, level 3 costs 140.
	_check(bool(nm.call("purchase_meta_upgrade", "vitality")), "meta: first vitality purchase should succeed", errors)
	_check(int(nm.call("get_core_data")) == 60, "meta: vitality level 1 should cost 40 (core should be 60, got %d)" % int(nm.call("get_core_data")), errors)
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("vitality", 0)) == 1, "meta: vitality should be level 1", errors)
	_check(is_equal_approx(float((nm.call("get_meta_bonuses") as Dictionary).get("max_health_add", 0.0)), 10.0), "meta: vitality level 1 should give +10 max health", errors)

	var second_buy: bool = bool(nm.call("purchase_meta_upgrade", "vitality"))   # costs 80, only 60 left
	_check(not second_buy, "meta: second vitality purchase with 60 Core Data should fail", errors)
	_check(int(nm.call("get_core_data")) == 60, "meta: failed purchase must not deduct Core Data", errors)
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("vitality", 0)) == 1, "meta: failed purchase must not raise the level", errors)

	nm.call("add_core_data", 20)   # -> 80
	updated_count[0] = 0
	_check(bool(nm.call("purchase_meta_upgrade", "vitality")), "meta: second vitality purchase (cost 80) should succeed", errors)
	_check(updated_count[0] == 1, "meta: a successful purchase_meta_upgrade should emit profile_updated exactly once (got %d)" % updated_count[0], errors)
	_check(int(nm.call("get_core_data")) == 0 and int((nm.call("get_meta_upgrades") as Dictionary).get("vitality", 0)) == 2, "meta: vitality level 2 should leave 0 Core Data", errors)
	_check(is_equal_approx(float((nm.call("get_meta_bonuses") as Dictionary).get("max_health_add", 0.0)), 20.0), "meta: vitality level 2 should give +20 max health", errors)

	# Insufficient funds / unknown ids.
	_check(not bool(nm.call("purchase_meta_upgrade", "battery")), "meta: purchase with 0 Core Data should fail", errors)
	_check(not bool(nm.call("purchase_meta_upgrade", "stamina")), "meta: stamina purchase with 0 Core Data should fail", errors)
	_check(not bool(nm.call("purchase_meta_upgrade", "does_not_exist")), "meta: unknown upgrade id should fail", errors)
	_check(not bool(nm.call("spend_core_data", 1)), "meta: spend_core_data above balance should fail", errors)
	_check(not bool(nm.call("spend_core_data", 0)), "meta: spend_core_data(0) should fail", errors)
	_check(not bool(nm.call("spend_core_data", -5)), "meta: spend_core_data(negative) should fail", errors)

	# Battery level 1 costs 40; spend_core_data success path.
	nm.call("add_core_data", 50)   # -> 50
	_check(bool(nm.call("purchase_meta_upgrade", "battery")), "meta: battery level 1 purchase should succeed", errors)
	_check(int(nm.call("get_core_data")) == 10 and int((nm.call("get_meta_upgrades") as Dictionary).get("battery", 0)) == 1, "meta: battery level 1 should cost 40 (core should be 10)", errors)
	_check(is_equal_approx(float((nm.call("get_meta_bonuses") as Dictionary).get("battery_mult", 0.0)), 1.15), "meta: battery level 1 should give x1.15 capacity", errors)
	_check(not bool(nm.call("spend_core_data", 11)), "meta: spend_core_data above balance (11 > 10) should fail", errors)
	_check(bool(nm.call("spend_core_data", 4)), "meta: spend_core_data(4) with 10 Core Data should succeed", errors)
	_check(int(nm.call("get_core_data")) == 6, "meta: spend_core_data(4) should leave 6 Core Data", errors)

	# Fund generously, then walk battery to max level (costs 80 + 140 after level 1).
	nm.call("add_core_data", 1000)   # -> 1006
	var battery_buys: int = 0
	for _i in 6:
		if bool(nm.call("purchase_meta_upgrade", "battery")):
			battery_buys += 1
	_check(battery_buys == 2, "meta: battery should accept exactly 2 more levels (got %d)" % battery_buys, errors)
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("battery", 0)) == 3, "meta: battery should be max level 3", errors)
	_check(int(nm.call("get_core_data")) == 1006 - 80 - 140, "meta: battery levels 2+3 should cost 80+140 (core should be 786, got %d)" % int(nm.call("get_core_data")), errors)
	_check(is_equal_approx(float((nm.call("get_meta_bonuses") as Dictionary).get("battery_mult", 0.0)), 1.45), "meta: battery level 3 should give x1.45 capacity", errors)

	# Vitality level 3 costs 140; further purchases are rejected at max level.
	_check(bool(nm.call("purchase_meta_upgrade", "vitality")), "meta: vitality level 3 purchase should succeed", errors)
	_check(int(nm.call("get_core_data")) == 786 - 140, "meta: vitality level 3 should cost 140 (core should be 646)", errors)
	_check(not bool(nm.call("purchase_meta_upgrade", "vitality")), "meta: vitality past max level should fail", errors)
	_check(int(nm.call("get_core_data")) == 646, "meta: rejected max-level purchase must not deduct Core Data", errors)
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("vitality", 0)) == 3, "meta: vitality should be max level 3", errors)

	# Stamina: 3 levels cost 40 + 80 + 140 = 260 -> core 386.
	var stamina_buys: int = 0
	for _i in 5:
		if bool(nm.call("purchase_meta_upgrade", "stamina")):
			stamina_buys += 1
	_check(stamina_buys == 3, "meta: stamina should accept exactly 3 levels (got %d)" % stamina_buys, errors)
	_check(int(nm.call("get_core_data")) == 646 - 260, "meta: stamina 3 levels should cost 40+80+140 (core should be 386, got %d)" % int(nm.call("get_core_data")), errors)
	_check(int((nm.call("get_meta_upgrades") as Dictionary).get("stamina", 0)) == 3, "meta: stamina should be max level 3", errors)

	var bonuses: Dictionary = nm.call("get_meta_bonuses")
	_check(is_equal_approx(float(bonuses.get("max_health_add", 0.0)), 30.0), "meta: vitality 3 should give +30 max health (got %s)" % str(bonuses.get("max_health_add", null)), errors)
	_check(is_equal_approx(float(bonuses.get("battery_mult", 0.0)), 1.45), "meta: battery 3 should give x1.45 capacity (got %s)" % str(bonuses.get("battery_mult", null)), errors)
	_check(is_equal_approx(float(bonuses.get("stamina_add", 0.0)), 30.0), "meta: stamina 3 should give +30 max stamina (got %s)" % str(bonuses.get("stamina_add", null)), errors)

	# --- Getter results are copies: mutating them must never corrupt live state ---
	bonuses["battery_mult"] = 9.0
	bonuses["max_health_add"] = 999.0
	var bonuses_again: Dictionary = nm.call("get_meta_bonuses")
	_check(is_equal_approx(float(bonuses_again.get("battery_mult", 0.0)), 1.45) and is_equal_approx(float(bonuses_again.get("max_health_add", 0.0)), 30.0), "meta: mutating get_meta_bonuses() result must not affect later calls", errors)
	var ups_copy: Dictionary = nm.call("get_meta_upgrades")
	ups_copy["vitality"] = 0
	ups_copy["bogus"] = 5
	var ups_again: Dictionary = nm.call("get_meta_upgrades")
	_check(int(ups_again.get("vitality", 0)) == 3 and not ups_again.has("bogus"), "meta: mutating get_meta_upgrades() result must not affect later calls", errors)
	var defs_copy: Array = nm.call("get_meta_upgrade_defs")
	_check(defs_copy.size() == 3, "meta: get_meta_upgrade_defs should return 3 defs", errors)
	var first_def_copy: Dictionary = defs_copy[0]
	first_def_copy["name"] = "Hacked"
	var first_costs_copy: Array = first_def_copy.get("costs", [])
	first_costs_copy.append(12345)
	defs_copy.clear()
	var defs_again: Array = nm.call("get_meta_upgrade_defs")
	_check(defs_again.size() == 3, "meta: clearing the defs array must not affect get_meta_upgrade_defs()", errors)
	var first_def_again: Dictionary = defs_again[0]
	_check(str(first_def_again.get("name", "")) == "Vitality" and first_def_again.get("costs", []) == [40, 80, 140], "meta: mutating a returned def/costs must not affect later get_meta_upgrade_defs() calls", errors)

	# --- Signals: only successful mutations emit profile_updated -----------------
	updated_count[0] = 0
	_check(not bool(nm.call("purchase_meta_upgrade", "vitality")), "meta: purchasing a maxed upgrade should fail", errors)
	_check(not bool(nm.call("purchase_meta_upgrade", "unknown_upgrade")), "meta: purchasing an unknown upgrade should fail", errors)
	_check(not bool(nm.call("spend_core_data", 999999)), "meta: overspending should fail", errors)
	_check(not bool(nm.call("spend_core_data", 0)), "meta: spending 0 should fail", errors)
	nm.call("add_core_data", -10)
	_check(updated_count[0] == 0, "meta: failed purchases/spends and negative rewards must not emit profile_updated (got %d)" % updated_count[0], errors)
	_check(bool(nm.call("spend_core_data", 86)), "meta: spend_core_data(86) should succeed", errors)
	nm.call("add_core_data", 86)
	_check(updated_count[0] == 2, "meta: successful spend/add should each emit profile_updated (got %d, expected 2)" % updated_count[0], errors)
	_check(int(nm.call("get_core_data")) == 386, "meta: balance should be back to 386 after spend(86)+add(86) (got %d)" % int(nm.call("get_core_data")), errors)
	# Buying one more level from a fresh mid-level profile emits exactly one profile_updated.
	var nm_buy: Node = nm_script.new()
	var buy_path: String = "user://test_net_profile_buy_%s.cfg" % suffix
	nm_buy.set("profile_path", buy_path)
	nm_buy.call("_load_or_create_profile")
	var buy_updates: Array[int] = [0]
	var on_buy_update: Callable = func(_p: Dictionary) -> void:
		buy_updates[0] += 1
	nm_buy.connect("profile_updated", on_buy_update)
	nm_buy.call("add_core_data", 120)
	_check(buy_updates[0] == 1, "meta: add_core_data on a fresh profile should emit profile_updated once", errors)
	buy_updates[0] = 0
	_check(bool(nm_buy.call("purchase_meta_upgrade", "battery")), "meta: battery level 1 on a fresh profile should succeed", errors)
	_check(buy_updates[0] == 1 and int(nm_buy.call("get_core_data")) == 80, "meta: a successful purchase_meta_upgrade should emit profile_updated once and deduct 40 (got %d emits, core %d)" % [buy_updates[0], int(nm_buy.call("get_core_data"))], errors)
	buy_updates[0] = 0
	_check(bool(nm_buy.call("purchase_meta_upgrade", "battery")), "meta: battery level 2 on a fresh profile should succeed", errors)
	_check(buy_updates[0] == 1 and int(nm_buy.call("get_core_data")) == 0, "meta: battery level 2 should cost 80 and emit once (got %d emits, core %d)" % [buy_updates[0], int(nm_buy.call("get_core_data"))], errors)
	buy_updates[0] = 0
	_check(not bool(nm_buy.call("purchase_meta_upgrade", "battery")), "meta: battery level 3 without funds should fail", errors)
	_check(buy_updates[0] == 0, "meta: a failed purchase must not emit profile_updated (got %d)" % buy_updates[0], errors)
	_remove_file(buy_path)
	nm_buy.free()

	# --- Every perk: 3 levels, exact costs [40, 80, 140], max-level no-ops ------
	# Also verifies intro_seen/chassis/visor/name survive add/spend/purchase/save.
	var expected_costs: Array = [40, 80, 140]
	for perk_id in ["vitality", "battery", "stamina"]:
		var perk_path: String = "user://test_net_profile_perk_%s_%s.cfg" % [perk_id, suffix]
		var nm_perk: Node = nm_script.new()
		nm_perk.set("profile_path", perk_path)
		nm_perk.call("_load_or_create_profile")
		nm_perk.call("update_profile", {"chassis": "bulwark", "visor": "halo", "name": "PerkTester"})
		nm_perk.call("mark_intro_seen")
		var perk_events: Array = []
		var on_perk_profile: Callable = func(p: Dictionary) -> void: perk_events.append(p)
		nm_perk.connect("profile_updated", on_perk_profile)
		nm_perk.call("add_core_data", 260)
		_check(perk_events.size() == 1 and int((perk_events[0] as Dictionary).get("core_data", -1)) == 260, "meta[%s]: add_core_data payload should report core_data=260" % perk_id, errors)
		var spent_total: int = 0
		for lvl in 3:
			var before_ev: int = perk_events.size()
			var bought: bool = bool(nm_perk.call("purchase_meta_upgrade", perk_id))
			var cost: int = int(expected_costs[lvl])
			spent_total += cost
			_check(bought, "meta[%s]: level %d purchase should succeed" % [perk_id, lvl + 1], errors)
			_check(int(nm_perk.call("get_core_data")) == 260 - spent_total, "meta[%s]: level %d should cost %d (core %d, expected %d)" % [perk_id, lvl + 1, cost, int(nm_perk.call("get_core_data")), 260 - spent_total], errors)
			_check(int((nm_perk.call("get_meta_upgrades") as Dictionary).get(perk_id, 0)) == lvl + 1, "meta[%s]: level should be %d after purchase" % [perk_id, lvl + 1], errors)
			_check(perk_events.size() == before_ev + 1, "meta[%s]: level %d purchase should emit profile_updated once (got %d)" % [perk_id, lvl + 1, perk_events.size() - before_ev], errors)
			if perk_events.size() == before_ev + 1:
				var payload: Dictionary = perk_events[perk_events.size() - 1]
				_check(bool(payload.get("intro_seen", false)) and str(payload.get("chassis", "")) == "bulwark" and str(payload.get("visor", "")) == "halo" and str(payload.get("name", "")) == "PerkTester", "meta[%s]: purchase profile_updated payload should preserve intro_seen/chassis/visor/name" % perk_id, errors)
			_check(bool(nm_perk.call("has_seen_intro")) and str((nm_perk.get("profile") as Dictionary).get("chassis", "")) == "bulwark", "meta[%s]: purchase must not reset intro_seen/chassis" % perk_id, errors)
		# Max level: extra purchases are no-ops (no Core Data change, no signal).
		var before_add: int = perk_events.size()
		nm_perk.call("add_core_data", 500)
		_check(perk_events.size() == before_add + 1, "meta[%s]: add_core_data(500) should emit profile_updated once" % perk_id, errors)
		var max_ev_before: int = perk_events.size()
		for _extra in 3:
			_check(not bool(nm_perk.call("purchase_meta_upgrade", perk_id)), "meta[%s]: purchase beyond max level 3 should fail" % perk_id, errors)
		_check(int(nm_perk.call("get_core_data")) == 500 and int((nm_perk.call("get_meta_upgrades") as Dictionary).get(perk_id, 0)) == 3, "meta[%s]: max-level attempts must not deduct Core Data or raise level" % perk_id, errors)
		_check(perk_events.size() == max_ev_before, "meta[%s]: failed max-level purchases must not emit profile_updated" % perk_id, errors)
		# Emitted payloads are deep copies: mutating one must not corrupt the live profile.
		if perk_events.size() > 0:
			(perk_events[perk_events.size() - 1] as Dictionary)["chassis"] = "hacked"
			(perk_events[perk_events.size() - 1] as Dictionary)["intro_seen"] = false
		_check(str((nm_perk.get("profile") as Dictionary).get("chassis", "")) == "bulwark" and bool(nm_perk.call("has_seen_intro")), "meta[%s]: mutating profile_updated payload must not corrupt the live profile" % perk_id, errors)
		# spend_core_data + add_core_data keep intro_seen/chassis/name/visor on disk.
		_check(bool(nm_perk.call("spend_core_data", 100)), "meta[%s]: spend_core_data(100) should succeed" % perk_id, errors)
		nm_perk.call("add_core_data", 10)
		var perk_cfg := ConfigFile.new()
		_check(perk_cfg.load(perk_path) == OK and bool(perk_cfg.get_value("profile", "intro_seen", false)) and str(perk_cfg.get_value("profile", "chassis", "")) == "bulwark" and int(perk_cfg.get_value("profile", "core_data", -1)) == 410 and int(perk_cfg.get_value("profile", "meta_" + perk_id, -1)) == 3, "meta[%s]: cfg should hold intro_seen=true, chassis=bulwark, core=410, level=3" % perk_id, errors)
		_check(str(perk_cfg.get_value("profile", "name", "")) == "PerkTester" and str(perk_cfg.get_value("profile", "visor", "")) == "halo", "meta[%s]: cfg should keep name/visor after purchases" % perk_id, errors)
		# Reload in a brand-new instance: everything survives.
		var nm_perk_reload: Node = nm_script.new()
		nm_perk_reload.set("profile_path", perk_path)
		_check(bool(nm_perk_reload.call("has_seen_intro")), "meta[%s]: reloaded instance should keep intro_seen=true" % perk_id, errors)
		var perk_reloaded: Dictionary = nm_perk_reload.call("get_profile")
		_check(str(perk_reloaded.get("chassis", "")) == "bulwark" and str(perk_reloaded.get("visor", "")) == "halo" and str(perk_reloaded.get("name", "")) == "PerkTester" and int(perk_reloaded.get("core_data", -1)) == 410 and int((perk_reloaded.get("meta_upgrades", {}) as Dictionary).get(perk_id, 0)) == 3, "meta[%s]: reloaded profile should keep chassis/visor/name/core/meta" % perk_id, errors)
		var perk_bonus: Dictionary = nm_perk_reload.call("get_meta_bonuses")
		if perk_id == "vitality":
			_check(is_equal_approx(float(perk_bonus.get("max_health_add", 0.0)), 30.0), "meta[vitality]: level 3 bonus should be +30 max health", errors)
		elif perk_id == "battery":
			_check(is_equal_approx(float(perk_bonus.get("battery_mult", 0.0)), 1.45), "meta[battery]: level 3 bonus should be x1.45 capacity", errors)
		else:
			_check(is_equal_approx(float(perk_bonus.get("stamina_add", 0.0)), 30.0), "meta[stamina]: level 3 bonus should be +30 max stamina", errors)
		nm_perk_reload.free()
		nm_perk.disconnect("profile_updated", on_perk_profile)
		nm_perk.free()
		_remove_file(perk_path)

	# --- Persistence of meta progression ---------------------------------------
	var core_final: int = int(nm.call("get_core_data"))
	_check(core_final == 386, "meta: expected 386 Core Data after purchases (got %d)" % core_final, errors)
	var nm_check: Node = nm_script.new()
	nm_check.set("profile_path", temp_path)
	_check(str(nm_check.get("profile_path")) == temp_path, "profile: profile_path override should stick", errors)
	nm_check.call("_load_or_create_profile")
	_check(int(nm_check.call("get_core_data")) == core_final, "meta: core_data should persist (expected %d, got %d)" % [core_final, int(nm_check.call("get_core_data"))], errors)
	var persisted_ups: Dictionary = nm_check.call("get_meta_upgrades")
	_check(int(persisted_ups.get("vitality", 0)) == 3 and int(persisted_ups.get("battery", 0)) == 3 and int(persisted_ups.get("stamina", 0)) == 3, "meta: upgrade levels should persist (got %s)" % str(persisted_ups), errors)
	var persisted_bonuses: Dictionary = nm_check.call("get_meta_bonuses")
	_check(is_equal_approx(float(persisted_bonuses.get("max_health_add", 0.0)), 30.0) and is_equal_approx(float(persisted_bonuses.get("battery_mult", 0.0)), 1.45) and is_equal_approx(float(persisted_bonuses.get("stamina_add", 0.0)), 30.0), "meta: persisted bonuses mismatch", errors)
	_check(cfg.load(temp_path) == OK and int(cfg.get_value("profile", "meta_vitality", -1)) == 3 and int(cfg.get_value("profile", "meta_battery", -1)) == 3 and int(cfg.get_value("profile", "meta_stamina", -1)) == 3, "meta: cfg keys meta_vitality/meta_battery/meta_stamina should hold levels", errors)
	_check(int(cfg.get_value("profile", "core_data", -1)) == core_final, "meta: cfg core_data should match", errors)
	_check(bool(nm_check.call("has_seen_intro")), "meta: reloading after purchases/spends should keep intro_seen=true", errors)
	var check_prof: Dictionary = nm_check.get("profile")
	_check(str(check_prof.get("chassis", "")) == "searcher" and str(check_prof.get("visor", "")) == "veteran" and str(check_prof.get("name", "")) == "Nova", "meta: reloading after purchases/spends should keep chassis/visor/name (got %s)" % str(check_prof), errors)
	_check(cfg.load(temp_path) == OK and cfg.get_value("profile", "intro_seen", null) is bool and bool(cfg.get_value("profile", "intro_seen", false)) == true and str(cfg.get_value("profile", "chassis", "")) == "searcher", "meta: cfg intro_seen=true and chassis='searcher' should survive all purchases/saves", errors)
	nm_check.free()

	# A fresh instance auto-loads the persisted profile lazily on the first API call.
	var nm_lazy: Node = nm_script.new()
	nm_lazy.set("profile_path", temp_path)
	_check(int(nm_lazy.call("get_core_data")) == core_final, "profile: first get_core_data() on a fresh instance should lazily load the persisted profile (got %d, expected %d)" % [int(nm_lazy.call("get_core_data")), core_final], errors)
	var lazy_info: Dictionary = nm_lazy.call("get_local_info")
	_check(str(lazy_info.get("name", "")) == "Nova" and str(lazy_info.get("visor", "")) == "veteran" and str(lazy_info.get("chassis", "")) == "searcher", "profile: lazily loaded profile should keep persisted name/visor/chassis (got '%s'/'%s'/'%s')" % [str(lazy_info.get("name", "")), str(lazy_info.get("visor", "")), str(lazy_info.get("chassis", ""))], errors)
	var lazy_defs: Array = nm_lazy.call("get_meta_upgrade_defs")
	var lazy_def0: Dictionary = lazy_defs[0]
	_check(str(lazy_def0.get("id", "")) == "vitality", "profile: meta defs should be available after lazy load", errors)
	nm_lazy.free()

	# spend_core_data drains the balance and persists; further spending fails.
	_check(bool(nm.call("spend_core_data", core_final)), "meta: spend_core_data of the full balance should succeed", errors)
	_check(int(nm.call("get_core_data")) == 0, "meta: spend_core_data should deduct the cost", errors)
	_check(not bool(nm.call("spend_core_data", 1)), "meta: spend_core_data with an empty balance should fail", errors)
	var nm_after_spend: Node = nm_script.new()
	nm_after_spend.set("profile_path", temp_path)
	nm_after_spend.call("_load_or_create_profile")
	_check(int(nm_after_spend.call("get_core_data")) == 0, "meta: spend_core_data should persist", errors)
	_check(int((nm_after_spend.call("get_meta_upgrades") as Dictionary).get("battery", 0)) == 3, "meta: spending Core Data must not reset upgrade levels", errors)
	nm_after_spend.free()

	# Legacy profile written before chassis customization: no [profile] chassis key.
	# Loading migrates it to default "recon" and persists the new key on save.
	var legacy_path: String = "user://test_net_profile_legacy_%s.cfg" % suffix
	var legacy_cfg := ConfigFile.new()
	legacy_cfg.set_value("profile", "uuid", uuid)
	legacy_cfg.set_value("profile", "name", "Legacy")
	legacy_cfg.set_value("profile", "suit_color", Color(0.3, 0.5, 0.7, 1.0).to_html(true))
	legacy_cfg.set_value("profile", "visor", "halo")
	legacy_cfg.set_value("profile", "core_data", 42)
	legacy_cfg.set_value("profile", "meta_vitality", 1)
	legacy_cfg.set_value("profile", "meta_battery", 2)
	legacy_cfg.set_value("profile", "meta_stamina", 0)
	_check(not legacy_cfg.has_section_key("profile", "chassis"), "chassis: legacy fixture should not contain a chassis key", errors)
	_check(not legacy_cfg.has_section_key("profile", "intro_seen"), "intro: legacy fixture should not contain an intro_seen key", errors)
	legacy_cfg.save(legacy_path)
	var nm_legacy: Node = nm_script.new()
	nm_legacy.set("profile_path", legacy_path)
	nm_legacy.call("_load_or_create_profile")
	var legacy_prof: Dictionary = nm_legacy.get("profile")
	_check(legacy_prof.has("chassis") and str(legacy_prof.get("chassis", "")) == "recon", "profile: legacy profile without chassis must migrate to default 'recon' (got %s)" % str(legacy_prof.get("chassis", "<missing>")), errors)
	_check(str(legacy_prof.get("uuid", "")) == uuid and str(legacy_prof.get("name", "")) == "Legacy" and str(legacy_prof.get("visor", "")) == "halo" and int(legacy_prof.get("core_data", -1)) == 42, "profile: legacy migration should preserve other fields", errors)
	_check(str(legacy_prof.get("chassis", "")) == str((nm_legacy.call("get_local_info") as Dictionary).get("chassis", "")), "profile: get_local_info after legacy migration should report 'recon'", errors)
	_check(str((nm_legacy.call("get_profile") as Dictionary).get("chassis", "")) == "recon", "profile: get_profile after legacy migration should include chassis='recon'", errors)
	var legacy_cfg_after := ConfigFile.new()
	_check(legacy_cfg_after.load(legacy_path) == OK and str(legacy_cfg_after.get_value("profile", "chassis", "")) == "recon", "profile: legacy migration should persist chassis='recon' back to cfg", errors)
	_check(not bool(nm_legacy.call("has_seen_intro")), "intro: legacy profile without intro_seen must migrate to has_seen_intro()=false", errors)
	_check(legacy_prof.get("intro_seen", null) is bool and bool(legacy_prof.get("intro_seen", true)) == false, "intro: legacy profile should load intro_seen=false (got %s)" % str(legacy_prof.get("intro_seen", null)), errors)
	_check(legacy_cfg_after.get_value("profile", "intro_seen", null) is bool and bool(legacy_cfg_after.get_value("profile", "intro_seen", true)) == false, "intro: legacy migration should persist intro_seen=false back to cfg", errors)
	_check(str(legacy_prof.get("uuid", "")) == uuid and str(legacy_prof.get("name", "")) == "Legacy" and int(legacy_prof.get("core_data", -1)) == 42 and int((legacy_prof.get("meta_upgrades", {}) as Dictionary).get("battery", -1)) == 2, "intro: migration should preserve other legacy profile fields", errors)
	nm_legacy.free()
	_remove_file(legacy_path)

	# Manually corrupted / out-of-range cfg values are clamped on load.
	var clamp_path: String = "user://test_net_profile_clamp_%s.cfg" % suffix
	var clamp_cfg := ConfigFile.new()
	clamp_cfg.set_value("profile", "uuid", "bad uuid!! with spaces")
	clamp_cfg.set_value("profile", "name", "   ")
	clamp_cfg.set_value("profile", "suit_color", "not-a-color")
	clamp_cfg.set_value("profile", "visor", "bogus")
	clamp_cfg.set_value("profile", "chassis", "mech")
	clamp_cfg.set_value("profile", "intro_seen", "yes")
	clamp_cfg.set_value("profile", "core_data", -500)
	clamp_cfg.set_value("profile", "meta_vitality", 99)
	clamp_cfg.set_value("profile", "meta_battery", -3)
	clamp_cfg.set_value("profile", "meta_stamina", "abc")
	clamp_cfg.save(clamp_path)
	var nm_clamp: Node = nm_script.new()
	nm_clamp.set("profile_path", clamp_path)
	nm_clamp.call("_load_or_create_profile")
	var clamp_prof: Dictionary = nm_clamp.get("profile")
	var clamp_ups: Dictionary = nm_clamp.call("get_meta_upgrades")
	_check(_is_valid_uuid(str(clamp_prof.get("uuid", ""))), "profile: invalid cfg uuid should be sanitized", errors)
	_check(str(clamp_prof.get("name", "")) != "", "profile: blank cfg name should fall back to a default", errors)
	_check(str(clamp_prof.get("visor", "")) == "standard", "profile: bogus cfg visor should fall back to standard", errors)
	_check(str(clamp_prof.get("chassis", "")) == "recon", "profile: bogus cfg chassis ('mech') should fall back to 'recon' (got '%s')" % str(clamp_prof.get("chassis", "")), errors)
	_check(clamp_prof.get("intro_seen", null) is bool and bool(clamp_prof.get("intro_seen", true)) == false and not bool(nm_clamp.call("has_seen_intro")), "intro: non-bool cfg intro_seen ('yes') should fall back to false", errors)
	_check(int(clamp_prof.get("core_data", -1)) == 0, "profile: negative cfg core_data should clamp to 0", errors)
	_check(int(clamp_ups.get("vitality", 0)) == 3 and int(clamp_ups.get("battery", 0)) == 0 and int(clamp_ups.get("stamina", 0)) == 0, "profile: out-of-range cfg meta levels should clamp (got %s)" % str(clamp_ups), errors)
	nm_clamp.free()
	_remove_file(clamp_path)

	# NOTE: A syntactically corrupt profile file is repaired by _load_or_create_profile()
	# (cfg.load() != OK -> fresh UUID/profile, then saved). Not exercised here because
	# ConfigFile.load() prints an engine-level parse error that would pollute test logs.

	# Cleanup.
	if nm.is_connected("profile_updated", on_profile_updated):
		nm.disconnect("profile_updated", on_profile_updated)
	nm.free()
	_remove_file(temp_path)
	return errors


static func _is_valid_uuid(u: String) -> bool:
	if u.length() < 1 or u.length() > 64:
		return false
	for i in u.length():
		var c: int = u.unicode_at(i)
		var ok_char: bool = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95 or c == 45
		if not ok_char:
			return false
	return true


# ===========================================================================
# Transport tests
# ===========================================================================

static func run_transport_tests() -> Array[String]:
	var errors: Array[String] = []

	# Abstract base: interface only, no sessions.
	var base := NetworkTransport.new()
	_check(not base.create_server(0, 7), "transport: abstract create_server should fail", errors)
	_check(not base.create_client("127.0.0.1", 8910), "transport: abstract create_client should fail", errors)
	_check(base.get_peer() == null, "transport: abstract get_peer should be null", errors)
	_check(not base.is_server(), "transport: abstract is_server should be false", errors)
	_check(not base.get_transport_name().is_empty(), "transport: abstract needs a transport name", errors)
	base.close()

	# Steam stub: documents the swap and always fails cleanly.
	var steam := SteamTransportStub.new()
	_check(SteamTransportStub.STEAM_APP_ID == 480, "transport: SteamTransportStub App ID should be 480", errors)
	_check(not steam.is_available(), "transport: SteamTransportStub should report unavailable", errors)
	_check(not steam.create_server(8910, 7), "transport: steam stub create_server should fail", errors)
	var steam_reason: String = steam.get_last_error()
	_check(steam_reason.to_lower().contains("steam") and steam_reason.length() > 20, "transport: steam stub error should explain the missing Steam integration (got '%s')" % steam_reason, errors)
	_check(not steam.create_client("127.0.0.1", 8910), "transport: steam stub create_client should fail", errors)
	_check(steam.get_peer() == null and not steam.is_server(), "transport: steam stub must not expose a peer", errors)
	steam.close()

	# ENet transport: validation + real ephemeral server.
	var enet := EnetTransport.new()
	_check(not enet.create_server(-1, 7), "transport: enet should reject port -1", errors)
	_check(not str(enet.get_last_error()).is_empty(), "transport: enet failure should set last_error", errors)
	_check(not enet.create_server(70000, 7), "transport: enet should reject port 70000", errors)
	_check(enet.get_peer() == null and not enet.is_server(), "transport: failed enet server must not expose a peer", errors)

	var ok: bool = enet.create_server(0, 7)
	_check(ok, "transport: enet create_server(0, 7) should succeed (%s)" % enet.get_last_error(), errors)
	if ok:
		var peer: MultiplayerPeer = enet.get_peer()
		_check(peer is ENetMultiplayerPeer, "transport: enet get_peer should be an ENetMultiplayerPeer", errors)
		_check(enet.is_server(), "transport: enet is_server should be true after create_server", errors)
		_check(enet.is_active(), "transport: enet is_active should be true after create_server", errors)
		_check(peer != null and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, "transport: enet server peer should report CONNECTED", errors)
		_check(peer != null and peer.get_unique_id() == 1, "transport: enet server unique id should be 1", errors)
		# Re-creating on the same instance must close the previous server cleanly.
		var ok_again: bool = enet.create_server(0, 2)
		_check(ok_again and enet.is_server(), "transport: enet should recreate a server on the same instance", errors)
		enet.close()
		_check(enet.get_peer() == null, "transport: close() should drop the peer", errors)
		_check(not enet.is_server(), "transport: close() should clear is_server", errors)
		_check(not enet.is_active(), "transport: close() should clear is_active", errors)

	# Client argument validation (no real connection attempt needed).
	_check(not enet.create_client("", 8910), "transport: enet should reject an empty IP", errors)
	_check(not enet.create_client("127.0.0.1", 0), "transport: enet should reject client port 0", errors)
	_check(not enet.create_client("127.0.0.1", 70000), "transport: enet should reject client port 70000", errors)
	_check(enet.get_peer() == null and not enet.is_server(), "transport: failed enet client must not expose a peer", errors)

	# Starting a client to a closed localhost port is a valid "attempt started" (true);
	# we immediately close it again so no background connection lingers.
	var started: bool = enet.create_client("127.0.0.1", 1)
	_check(started, "transport: enet create_client should accept a valid IP/port", errors)
	_check(enet.get_peer() is ENetMultiplayerPeer, "transport: enet client should expose an ENetMultiplayerPeer", errors)
	_check(not enet.is_server(), "transport: enet client must not report is_server", errors)
	enet.close()
	_check(enet.get_peer() == null, "transport: enet client close() should drop the peer", errors)
	return errors


# ===========================================================================
# Live autoload tests (only when the project is booted and NetworkManager is offline)
# ===========================================================================

static func run_live_tests(nm: Node) -> Array[String]:
	var errors: Array[String] = []
	if nm == null or not nm.has_method("host_game"):
		return errors
	if not nm.is_inside_tree():
		errors.append("live: NetworkManager is not inside the scene tree yet (await a frame before calling live tests)")
		return errors
	if bool(nm.call("is_online")):
		errors.append("live: skipped because NetworkManager is already online")
		return errors
	errors.append_array(run_solo_host_tests(nm))
	errors.append_array(run_join_validation_tests(nm))
	errors.append_array(run_upnp_tests(nm))
	errors.append_array(run_tailnet_tests(nm))
	return errors


static func _disconnect_live(nm: Node, signal_names: Array, callables: Array) -> void:
	for i in mini(signal_names.size(), callables.size()):
		var sig_name: String = str(signal_names[i])
		var cb: Callable = callables[i]
		if nm.is_connected(sig_name, cb):
			nm.disconnect(sig_name, cb)


static func _random_user_port() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi_range(20000, 60000)


## Hosts a solo lobby on a random free user port (1024-65535). Returns the port used,
## or 0 when no free port could be found after a few attempts. `nm` must be offline.
static func _host_on_free_port(nm: Node, max_clients: int) -> int:
	for _attempt in 6:
		var port: int = _random_user_port()
		if bool(nm.call("host_game", port, max_clients)):
			return port
		nm.call("leave_game")   # a failed host attempt must not leave residue
	return 0


## Solo-host lobby lifecycle against the live NetworkManager autoload:
## port validation (1024-65535, matching MainMenu) -> host_game -> roster has peer 1 ->
## profile/meta under host -> re-host -> leave_game -> stale state cleared -> re-host.
## Always leaves NetworkManager offline and the on-disk Core Data balance unchanged.
static func run_solo_host_tests(nm: Node) -> Array[String]:
	var errors: Array[String] = []
	if nm == null or not nm.has_method("host_game"):
		return errors
	if not nm.is_inside_tree():
		errors.append("live: NetworkManager is not inside the scene tree yet (await a frame before calling run_solo_host_tests)")
		return errors
	if bool(nm.call("is_online")):
		errors.append("live: skipped because NetworkManager is already online")
		return errors

	var started_count: Array[int] = [0]
	var roster_count: Array[int] = [0]
	var closed_count: Array[int] = [0]
	var failed_reasons: Array[String] = []
	var registered_ids: Array[int] = []
	var on_started: Callable = func() -> void:
		started_count[0] += 1
	var on_roster: Callable = func(_r: Dictionary) -> void:
		roster_count[0] += 1
	var on_closed: Callable = func() -> void:
		closed_count[0] += 1
	var on_failed: Callable = func(reason: String) -> void:
		failed_reasons.append(reason)
	var on_registered: Callable = func(peer_id: int) -> void:
		registered_ids.append(peer_id)
	var sig_names: Array = ["host_started", "roster_updated", "connection_closed", "host_failed", "player_registered"]
	var cbs: Array = [on_started, on_roster, on_closed, on_failed, on_registered]
	nm.connect("host_started", on_started)
	nm.connect("roster_updated", on_roster)
	nm.connect("connection_closed", on_closed)
	nm.connect("host_failed", on_failed)
	nm.connect("player_registered", on_registered)

	# --- Offline baseline + transport selection --------------------------------
	_check(not bool(nm.call("is_host")) and not bool(nm.call("is_online")), "live: NetworkManager should start offline", errors)
	_check(str(nm.call("get_session_mode")) == "offline", "live: session mode should start 'offline'", errors)
	_check(str(nm.call("get_transport_name")) == "enet", "live: NetworkManager should default to the ENet transport", errors)
	_check(nm.call("get_transport") == null, "live: no transport should be retained while offline", errors)
	_check((nm.call("get_players") as Dictionary).is_empty(), "live: roster should be empty while offline", errors)
	_check(str(nm.get("profile_path")) == "user://profile.cfg", "live: production profile path should be user://profile.cfg", errors)

	# --- Host port validation matches MainMenu (1024-65535) --------------------
	var bad_ports: Array[int] = [-1, 0, 80, 1023, 65536, 70000]
	for bad_port in bad_ports:
		var bad_ok: bool = bool(nm.call("host_game", bad_port, 7))
		_check(not bad_ok, "live: host_game(%d) should be rejected (valid host ports are 1024-65535)" % bad_port, errors)
		_check(not str(nm.call("get_last_error")).is_empty(), "live: host_game(%d) failure should set get_last_error()" % bad_port, errors)
	_check(failed_reasons.size() == bad_ports.size(), "live: each invalid host_game should emit host_failed once (got %d, expected %d)" % [failed_reasons.size(), bad_ports.size()], errors)
	for reason in failed_reasons:
		_check(not reason.is_empty(), "live: host_failed reason should be non-empty", errors)
	_check(not bool(nm.call("is_host")) and not bool(nm.call("is_online")), "live: rejected host_game calls must leave NetworkManager offline", errors)
	_check(str(nm.call("get_session_mode")) == "offline", "live: session mode should stay 'offline' after rejected host calls", errors)
	_check((nm.call("get_players") as Dictionary).is_empty(), "live: rejected host_game calls must leave the roster empty", errors)
	_check(started_count[0] == 0 and registered_ids.is_empty(), "live: rejected host_game calls must not emit host_started/player_registered", errors)

	# --- Solo host: host_game -> roster has peer 1 ------------------------------
	failed_reasons.clear()
	started_count[0] = 0
	closed_count[0] = 0
	roster_count[0] = 0
	registered_ids.clear()
	var port: int = _host_on_free_port(nm, 50)
	_check(port >= 1024 and port <= 65535, "live: host_game on a free user port should succeed", errors)
	if port == 0:
		_disconnect_live(nm, sig_names, cbs)
		return errors
	_check(bool(nm.call("is_host")) and bool(nm.call("is_online")), "live: is_host()/is_online() should be true after host_game", errors)
	_check(str(nm.call("get_session_mode")) == "hosting", "live: session mode should be 'hosting'", errors)
	_check(str(nm.call("get_last_error")) == "", "live: get_last_error should be cleared by a successful host_game", errors)
	_check(started_count[0] == 1, "live: host_started should be emitted once on host_game (got %d)" % started_count[0], errors)
	_check(roster_count[0] >= 1, "live: roster_updated should be emitted on host_game", errors)
	_check(registered_ids.size() == 1 and registered_ids[0] == 1, "live: player_registered(1) should be emitted on host_game (got %s)" % str(registered_ids), errors)
	_check(nm.call("get_transport") is EnetTransport, "live: host_game should install an EnetTransport", errors)
	# max_clients 50 clamps to 7 (8 total players).
	_check(int(nm.call("get_max_players")) == 8, "live: max_clients 50 should clamp to 8 total players (got %d)" % int(nm.call("get_max_players")), errors)
	_check(int(nm.call("get_max_clients")) == 7, "live: max_clients should clamp to 7 (got %d)" % int(nm.call("get_max_clients")), errors)
	_check(int(nm.call("get_local_peer_id")) == 1, "live: host peer id should be 1", errors)

	var players: Dictionary = nm.call("get_players")
	_check(players.size() == 1 and players.has(1), "live: solo host roster should contain exactly peer 1 (got %s)" % str(players.keys()), errors)
	var me: Dictionary = nm.call("get_player", 1)
	_check(not me.is_empty() and int(me.get("peer_id", 0)) == 1, "live: get_player(1) should return the host entry", errors)
	for key in ["peer_id", "uuid", "name", "suit_color", "visor", "chassis", "alive"]:
		_check(me.has(key), "live: host roster entry missing key '%s'" % key, errors)
	_check(me.keys().size() == 7, "live: host roster entry should have exactly the 7 contract keys incl. chassis (got %s)" % str(me.keys()), errors)
	_check(bool(me.get("alive", false)), "live: host should be alive on registration", errors)
	var prof: Dictionary = nm.get("profile")
	_check(str(me.get("uuid", "")) == str(prof.get("uuid", "")), "live: host roster uuid should match the profile uuid", errors)
	_check(str(me.get("name", "")) == str(prof.get("name", "")), "live: host roster name should match the profile name", errors)
	_check(str(me.get("visor", "")) == str(prof.get("visor", "")), "live: host roster visor should match the profile visor", errors)
	_check(str(me.get("chassis", "")) == str(prof.get("chassis", "")), "live: host roster chassis should match the profile chassis", errors)
	_check(["recon", "bulwark", "searcher"].has(str(me.get("chassis", ""))), "live: host roster chassis should be a valid id (got '%s')" % str(me.get("chassis", "")), errors)
	_check(me.get("suit_color", null) is Color and prof.get("suit_color", null) is Color, "live: host roster/profile suit_color should be Colors", errors)

	var local_info: Dictionary = nm.call("get_local_info")
	_check(int(local_info.get("peer_id", 0)) == 1 and bool(local_info.get("alive", false)), "live: get_local_info should report peer 1 alive", errors)
	_check(str(local_info.get("uuid", "")) == str(me.get("uuid", "")), "live: get_local_info uuid should match the roster", errors)
	_check(str(local_info.get("name", "")) == str(me.get("name", "")), "live: get_local_info name should match the roster", errors)
	_check(str(local_info.get("chassis", "")) == str(me.get("chassis", "")), "live: get_local_info chassis should match the roster", errors)
	_check(local_info.keys().size() == 7, "live: get_local_info should have exactly the 7 contract keys incl. chassis (got %s)" % str(local_info.keys()), errors)
	_check((nm.call("get_player", 99) as Dictionary).is_empty(), "live: get_player(unknown) should be {}", errors)

	# --- set_player_alive on the solo host --------------------------------------
	var roster_before: int = roster_count[0]
	nm.call("set_player_alive", 1, false)
	_check(not bool((nm.call("get_player", 1) as Dictionary).get("alive", true)), "live: set_player_alive(1, false) should mark the host dead", errors)
	_check(not bool((nm.call("get_local_info") as Dictionary).get("alive", true)), "live: get_local_info should reflect alive=false", errors)
	_check(roster_count[0] > roster_before, "live: set_player_alive should emit roster_updated", errors)
	nm.call("set_player_alive", 1, true)
	_check(bool((nm.call("get_player", 1) as Dictionary).get("alive", false)), "live: set_player_alive(1, true) should revive the host", errors)
	_check(bool((nm.call("get_local_info") as Dictionary).get("alive", false)), "live: get_local_info should reflect alive=true again", errors)
	var before_unknown: int = roster_count[0]
	nm.call("set_player_alive", 99, false)   # unknown peer: ignored, no signal
	_check(roster_count[0] == before_unknown, "live: set_player_alive for an unknown peer should be ignored", errors)

	# get_players returns a deep copy.
	var roster_copy: Dictionary = nm.call("get_players")
	roster_copy.clear()
	_check((nm.call("get_players") as Dictionary).size() == 1, "live: mutating get_players() result must not affect the roster", errors)

	# --- update_profile while hosting -> host roster entry updated, then restored ---
	# Capture original strings first: update_profile mutates the profile dict in place.
	var original_name: String = str(local_info.get("name", "Survivor"))
	var original_visor: String = str(local_info.get("visor", "standard"))
	var original_chassis: String = str(local_info.get("chassis", "recon"))
	var original_color: Color = prof.get("suit_color", Color(0.22, 0.5, 0.66, 1.0))
	var temp_name: String = "TestPilot" if original_name != "TestPilot" else "TestPilot2"
	var temp_visor: String = "halo" if original_visor != "halo" else "split"
	var temp_chassis: String = "bulwark" if original_chassis != "bulwark" else "searcher"
	var roster_events: Array = []
	var on_live_roster: Callable = func(r: Dictionary) -> void: roster_events.append(r)
	nm.connect("roster_updated", on_live_roster)
	nm.call("update_profile", {"name": temp_name, "visor": temp_visor, "chassis": temp_chassis})
	var edited: Dictionary = nm.call("get_player", 1)
	_check(str(edited.get("name", "")) == temp_name and str(edited.get("visor", "")) == temp_visor and str(edited.get("chassis", "")) == temp_chassis, "live: update_profile while hosting should update the host roster entry (incl. chassis)", errors)
	_check(str((nm.get("profile") as Dictionary).get("name", "")) == temp_name and str((nm.get("profile") as Dictionary).get("chassis", "")) == temp_chassis, "live: update_profile should update the local profile (incl. chassis)", errors)
	_check(roster_events.size() >= 1, "live: update_profile while hosting should emit roster_updated (host broadcast path)", errors)
	if roster_events.size() >= 1:
		var last_roster: Dictionary = roster_events[roster_events.size() - 1]
		var broadcast_me: Dictionary = last_roster.get(1, {})
		_check(str(broadcast_me.get("chassis", "")) == temp_chassis, "live: roster_updated broadcast should carry the updated chassis (got '%s')" % str(broadcast_me.get("chassis", "")), errors)
	_check((nm.call("get_players") as Dictionary).size() == 1, "live: update_profile must not alter the roster size", errors)
	_check(str(edited.get("uuid", "")) == str(me.get("uuid", "")), "live: update_profile must not alter the roster uuid", errors)
	# Invalid chassis id through update_profile is ignored (roster/profile keep temp_chassis).
	var ev_before_bad: int = roster_events.size()
	nm.call("update_profile", {"chassis": "mech"})
	_check(str((nm.call("get_player", 1) as Dictionary).get("chassis", "")) == temp_chassis and str((nm.get("profile") as Dictionary).get("chassis", "")) == temp_chassis, "live: invalid chassis update should be ignored", errors)
	_check(roster_events.size() == ev_before_bad, "live: invalid-only update_profile should not emit roster_updated", errors)
	# Chassis path persists to cfg.
	var live_cfg := ConfigFile.new()
	_check(live_cfg.load(str(nm.get("profile_path"))) == OK and str(live_cfg.get_value("profile", "chassis", "")) == temp_chassis, "live: update_profile chassis should persist to profile.cfg", errors)
	nm.call("update_profile", {"name": original_name, "visor": original_visor, "chassis": original_chassis, "suit_color": original_color})
	var restored: Dictionary = nm.call("get_player", 1)
	_check(str(restored.get("name", "")) == original_name and str(restored.get("visor", "")) == original_visor and str(restored.get("chassis", "")) == original_chassis, "live: restoring the profile should restore the host roster entry (incl. chassis)", errors)
	var cfg_restored := ConfigFile.new()
	_check(cfg_restored.load(str(nm.get("profile_path"))) == OK and str(cfg_restored.get_value("profile", "chassis", "")) == original_chassis, "live: restored chassis should persist to profile.cfg", errors)
	nm.disconnect("roster_updated", on_live_roster)

	# --- First-launch intro flag while hosting: local-only, no roster broadcast ---
	# The live section uses the real autoload profile; restore the original flag afterwards.
	var intro_was_seen: bool = bool(nm.call("has_seen_intro"))
	var live_cfg_path: String = str(nm.get("profile_path"))
	_check(not (nm.call("get_player", 1) as Dictionary).has("intro_seen"), "live: host roster entry must not expose local-only intro_seen", errors)
	var live_intro_events: Array = []
	var on_live_intro: Callable = func(p: Dictionary) -> void: live_intro_events.append(p.get("intro_seen", null))
	nm.connect("profile_updated", on_live_intro)
	var live_roster_before: int = roster_count[0]
	nm.call("mark_intro_seen")
	_check(bool(nm.call("has_seen_intro")), "live: mark_intro_seen() should work while hosting", errors)
	if intro_was_seen:
		_check(live_intro_events.is_empty(), "live: mark_intro_seen() when already seen must not emit profile_updated", errors)
	else:
		_check(live_intro_events.size() == 1 and live_intro_events[0] == true, "live: mark_intro_seen() should emit profile_updated once with intro_seen=true when it changes", errors)
	nm.call("mark_intro_seen")
	_check(live_intro_events.size() == (0 if intro_was_seen else 1), "live: repeated mark_intro_seen() must not emit profile_updated again", errors)
	_check(roster_count[0] == live_roster_before, "live: mark_intro_seen() must not emit roster_updated (no roster broadcast)", errors)
	_check(not (nm.call("get_player", 1) as Dictionary).has("intro_seen"), "live: mark_intro_seen() must not add intro_seen to the host roster entry", errors)
	_check((nm.call("get_players") as Dictionary).size() == 1, "live: mark_intro_seen() must not alter the roster", errors)
	var live_intro_cfg := ConfigFile.new()
	_check(live_intro_cfg.load(live_cfg_path) == OK and bool(live_intro_cfg.get_value("profile", "intro_seen", false)) == true, "live: mark_intro_seen() should persist intro_seen=true to cfg while hosting", errors)
	nm.disconnect("profile_updated", on_live_intro)
	if not intro_was_seen:
		var restore_intro_cfg := ConfigFile.new()
		if restore_intro_cfg.load(live_cfg_path) == OK:
			restore_intro_cfg.set_value("profile", "intro_seen", false)
			restore_intro_cfg.save(live_cfg_path)
		nm.call("_load_or_create_profile")
	_check(bool(nm.call("has_seen_intro")) == intro_was_seen, "live: original intro_seen state should be restored after the live check", errors)

	# --- Meta API under the solo host: persisted immediately, balance restored ---
	var core_before: int = int(nm.call("get_core_data"))
	var cfg_path: String = str(nm.get("profile_path"))
	var live_meta_events: Array = []
	var on_live_meta: Callable = func(p: Dictionary) -> void: live_meta_events.append(p.duplicate(true))
	nm.connect("profile_updated", on_live_meta)
	var live_roster_ev_before: int = roster_count[0]
	var live_roster_snapshot: String = str(nm.call("get_players"))
	var live_me_chassis: String = str((nm.call("get_player", 1) as Dictionary).get("chassis", ""))
	var live_intro_flag: bool = bool(nm.call("has_seen_intro"))
	nm.call("add_core_data", 25)
	_check(int(nm.call("get_core_data")) == core_before + 25, "live: add_core_data should work while solo-hosting", errors)
	_check(live_meta_events.size() == 1 and int((live_meta_events[0] as Dictionary).get("core_data", -1)) == core_before + 25, "live: add_core_data should emit profile_updated once with the new balance (got %d events)" % live_meta_events.size(), errors)
	_check(roster_count[0] == live_roster_ev_before, "live: local add_core_data must not emit roster_updated / broadcast the roster (got %d new)" % (roster_count[0] - live_roster_ev_before), errors)
	var cfg_mid := ConfigFile.new()
	_check(cfg_mid.load(cfg_path) == OK and int(cfg_mid.get_value("profile", "core_data", -1)) == core_before + 25, "live: add_core_data should persist immediately to profile.cfg", errors)
	_check(bool(cfg_mid.get_value("profile", "intro_seen", false)) == live_intro_flag and str(cfg_mid.get_value("profile", "chassis", "")) == live_me_chassis, "live: add_core_data save should preserve intro_seen and chassis in cfg", errors)
	_check(bool(nm.call("spend_core_data", 25)), "live: spend_core_data should work while solo-hosting", errors)
	_check(int(nm.call("get_core_data")) == core_before, "live: spending the reward should restore the original Core Data balance", errors)
	_check(live_meta_events.size() == 2 and roster_count[0] == live_roster_ev_before, "live: spend_core_data should emit profile_updated only, no roster_updated (got %d profile events, %d roster events)" % [live_meta_events.size(), roster_count[0] - live_roster_ev_before], errors)
	_check(str(nm.call("get_players")) == live_roster_snapshot, "live: local core changes must leave the roster content untouched", errors)
	var cfg_after := ConfigFile.new()
	_check(cfg_after.load(cfg_path) == OK and int(cfg_after.get_value("profile", "core_data", -1)) == core_before, "live: spend_core_data should persist to profile.cfg", errors)
	_check(bool(cfg_after.get_value("profile", "intro_seen", false)) == live_intro_flag and str(cfg_after.get_value("profile", "chassis", "")) == live_me_chassis, "live: spend_core_data save should preserve intro_seen and chassis in cfg", errors)
	# Purchase while hosting: persists + emits profile_updated only (no roster broadcast),
	# then restore the original profile.cfg bytes so real meta progress is untouched.
	var purchase_perk: String = ""
	var original_ups: Dictionary = nm.call("get_meta_upgrades")
	for perk_candidate in ["vitality", "battery", "stamina"]:
		if int(original_ups.get(perk_candidate, 0)) < 3:
			purchase_perk = perk_candidate
			break
	if purchase_perk != "":
		var cfg_backup_text := ""
		var backup_reader := FileAccess.open(cfg_path, FileAccess.READ)
		if backup_reader != null:
			cfg_backup_text = backup_reader.get_as_text()
			backup_reader.close()
		var perk_level: int = int(original_ups.get(purchase_perk, 0))
		var perk_costs: Array = [40, 80, 140]
		var perk_cost: int = int(perk_costs[perk_level])
		nm.call("add_core_data", perk_cost)
		var purchase_ev_before: int = live_meta_events.size()
		var purchase_roster_before: int = roster_count[0]
		var purchase_roster_snap: String = str(nm.call("get_players"))
		_check(bool(nm.call("purchase_meta_upgrade", purchase_perk)), "live: purchase_meta_upgrade(%s) should work while solo-hosting" % purchase_perk, errors)
		_check(int((nm.call("get_meta_upgrades") as Dictionary).get(purchase_perk, 0)) == perk_level + 1, "live: purchase_meta_upgrade should raise %s to level %d" % [purchase_perk, perk_level + 1], errors)
		_check(live_meta_events.size() == purchase_ev_before + 1, "live: purchase_meta_upgrade should emit profile_updated once (got %d)" % (live_meta_events.size() - purchase_ev_before), errors)
		_check(roster_count[0] == purchase_roster_before, "live: local purchase_meta_upgrade must not emit roster_updated / broadcast the roster", errors)
		_check(str(nm.call("get_players")) == purchase_roster_snap, "live: purchase_meta_upgrade must leave the roster content untouched", errors)
		if cfg_backup_text != "":
			var backup_writer := FileAccess.open(cfg_path, FileAccess.WRITE)
			if backup_writer != null:
				backup_writer.store_string(cfg_backup_text)
				backup_writer.close()
			nm.call("_load_or_create_profile")
		var ups_restored: Dictionary = nm.call("get_meta_upgrades")
		_check(int(nm.call("get_core_data")) == core_before and int(ups_restored.get(purchase_perk, 0)) == perk_level, "live: original Core Data / upgrade level should be restored after the live purchase check (core %d vs %d, level %d vs %d)" % [int(nm.call("get_core_data")), core_before, int(ups_restored.get(purchase_perk, 0)), perk_level], errors)
		_check(bool(nm.call("has_seen_intro")) == live_intro_flag and str((nm.call("get_player", 1) as Dictionary).get("chassis", "")) == live_me_chassis, "live: cfg restore should keep intro_seen/chassis", errors)
	nm.disconnect("profile_updated", on_live_meta)
	var live_defs: Array = nm.call("get_meta_upgrade_defs")
	_check(live_defs.size() == 3, "live: get_meta_upgrade_defs should return 3 defs while hosting", errors)
	_check((nm.call("get_meta_bonuses") as Dictionary).has("battery_mult"), "live: get_meta_bonuses should be queryable while hosting", errors)
	_check((nm.call("get_players") as Dictionary).size() == 1, "live: meta operations must not alter the roster", errors)

	# --- join_game while hosting is rejected without disturbing the lobby --------
	var join_fail_reasons: Array[String] = []
	var on_join_failed: Callable = func(reason: String) -> void:
		join_fail_reasons.append(reason)
	nm.connect("join_failed", on_join_failed)
	_check(not bool(nm.call("join_game", "127.0.0.1", 8910)), "live: join_game while hosting should return false", errors)
	_check(join_fail_reasons.size() == 1 and not str(join_fail_reasons[0]).is_empty(), "live: join_game while hosting should emit join_failed with a reason", errors)
	_check(bool(nm.call("is_host")) and bool(nm.call("is_online")), "live: failed join must not disturb the active host session", errors)
	_check(str(nm.call("get_session_mode")) == "hosting", "live: session mode should remain 'hosting' after a rejected join", errors)
	_check((nm.call("get_players") as Dictionary).size() == 1 and bool((nm.call("get_player", 1) as Dictionary).get("alive", false)), "live: failed join must not alter the solo roster", errors)
	_check(closed_count[0] == 0, "live: failed join must not emit connection_closed", errors)
	if nm.is_connected("join_failed", on_join_failed):
		nm.disconnect("join_failed", on_join_failed)

	# --- Invalid host_game while hosting keeps the current lobby intact ----------
	var fail_before: int = failed_reasons.size()
	_check(not bool(nm.call("host_game", 80, 7)), "live: invalid host_game while hosting should be rejected", errors)
	_check(failed_reasons.size() == fail_before + 1, "live: rejected host_game while hosting should emit host_failed", errors)
	_check(bool(nm.call("is_host")) and (nm.call("get_players") as Dictionary).size() == 1, "live: invalid host_game while hosting must keep the current lobby intact", errors)
	_check(closed_count[0] == 0, "live: rejected host_game while hosting must not emit connection_closed", errors)

	# --- Re-host while already hosting: quiet reset, fresh solo lobby -----------
	started_count[0] = 0
	registered_ids.clear()
	var rehost_ok: bool = bool(nm.call("host_game", port, 7))
	_check(rehost_ok and bool(nm.call("is_host")), "live: host_game while hosting should re-host cleanly on the same port", errors)
	_check(closed_count[0] == 0, "live: re-hosting an active lobby should not emit connection_closed", errors)
	_check(started_count[0] == 1, "live: re-hosting should emit host_started once (got %d)" % started_count[0], errors)
	_check(registered_ids.size() == 1 and registered_ids[0] == 1, "live: re-hosting should register the fresh host at peer 1 (got %s)" % str(registered_ids), errors)
	_check(int(nm.call("get_max_players")) == 8, "live: re-host with max_clients 7 should allow 8 total players", errors)
	var rehosted: Dictionary = nm.call("get_players")
	_check(rehosted.size() == 1 and rehosted.has(1), "live: re-hosted roster should contain only peer 1 (got %s)" % str(rehosted.keys()), errors)
	_check(bool((nm.call("get_player", 1) as Dictionary).get("alive", false)), "live: re-hosted peer 1 should be alive even if a previous lobby ended dead", errors)
	_check(str((nm.call("get_player", 1) as Dictionary).get("name", "")) == original_name, "live: re-hosted lobby should use the restored profile name", errors)

	# --- leave_game clears everything; repeated leave is a silent no-op --------
	roster_count[0] = 0
	nm.call("leave_game")
	_check(not bool(nm.call("is_host")) and not bool(nm.call("is_online")), "live: leave_game should return to offline", errors)
	_check(str(nm.call("get_session_mode")) == "offline", "live: session mode should be 'offline' after leave", errors)
	_check((nm.call("get_players") as Dictionary).is_empty(), "live: leave_game should clear the roster", errors)
	_check((nm.call("get_player", 1) as Dictionary).is_empty(), "live: leave_game should drop the host entry from get_player", errors)
	_check(int(nm.call("get_local_peer_id")) == 1, "live: get_local_peer_id should be 1 offline", errors)
	_check(nm.call("get_transport") == null, "live: leave_game should release the transport", errors)
	_check(int(nm.call("get_max_players")) == 8, "live: max player capacity should reset to 8 after leaving", errors)
	_check(closed_count[0] == 1, "live: leaving the re-hosted lobby should emit connection_closed once in total (got %d)" % closed_count[0], errors)
	_check(roster_count[0] >= 1, "live: leave_game should emit roster_updated({})", errors)
	_check(bool((nm.call("get_local_info") as Dictionary).get("alive", false)) and int((nm.call("get_local_info") as Dictionary).get("peer_id", 0)) == 1, "live: offline get_local_info should report peer 1 alive", errors)
	var closed_before: int = closed_count[0]
	var roster_before_noop: int = roster_count[0]
	nm.call("leave_game")
	_check(closed_count[0] == closed_before, "live: leave_game while offline should not emit connection_closed", errors)
	_check(roster_count[0] == roster_before_noop, "live: leave_game while offline should not emit roster_updated", errors)

	# --- Re-host after leaving proves the multiplayer peer was reset cleanly ---
	started_count[0] = 0
	registered_ids.clear()
	failed_reasons.clear()
	var port2: int = _host_on_free_port(nm, 7)
	_check(port2 >= 1024 and port2 <= 65535, "live: host_game should work again immediately after leave_game", errors)
	if port2 > 0:
		_check(closed_count[0] == 1, "live: entering a new lobby after leaving should not emit extra connection_closed (got %d)" % closed_count[0], errors)
		_check(started_count[0] == 1 and registered_ids.size() == 1 and registered_ids[0] == 1, "live: second lobby should start cleanly with host_started + player_registered(1)", errors)
		_check(int(nm.call("get_max_players")) == 8, "live: second lobby with max_clients 7 should allow 8 total players", errors)
		var second_roster: Dictionary = nm.call("get_players")
		_check(second_roster.size() == 1 and second_roster.has(1), "live: second lobby roster should contain only peer 1 (got %s)" % str(second_roster.keys()), errors)
		_check(str((nm.call("get_player", 1) as Dictionary).get("name", "")) == original_name, "live: second lobby should use the persisted profile name", errors)
		_check(int(nm.call("get_core_data")) == core_before, "live: Core Data balance should be unchanged across lobby lifecycles", errors)
		nm.call("leave_game")
		_check(not bool(nm.call("is_online")) and (nm.call("get_players") as Dictionary).is_empty(), "live: final leave_game should return to a clean offline state", errors)
		_check(closed_count[0] == 2, "live: each established lobby leave should emit connection_closed once (got %d, expected 2)" % closed_count[0], errors)

	_disconnect_live(nm, sig_names, cbs)
	if bool(nm.call("is_online")):
		nm.call("leave_game")
	return errors


## join_game argument validation against the live NetworkManager autoload (offline).
static func run_join_validation_tests(nm: Node) -> Array[String]:
	var errors: Array[String] = []
	if nm == null or not nm.has_method("join_game"):
		return errors
	if not nm.is_inside_tree():
		errors.append("live: NetworkManager is not inside the scene tree yet (await a frame before calling run_join_validation_tests)")
		return errors
	if bool(nm.call("is_online")):
		errors.append("live: skipped because NetworkManager is already online")
		return errors

	var reasons: Array[String] = []
	var on_join_failed: Callable = func(reason: String) -> void:
		reasons.append(reason)
	nm.connect("join_failed", on_join_failed)
	var bad_ips: Array[String] = ["", "   "]
	for ip in bad_ips:
		_check(not bool(nm.call("join_game", ip, 8910)), "live: join_game('%s', 8910) should be rejected" % ip, errors)
		_check(not str(nm.call("get_last_error")).is_empty(), "live: rejected join_game('%s') should set get_last_error()" % ip, errors)
		_check(not bool(nm.call("is_online")) and str(nm.call("get_session_mode")) == "offline", "live: rejected join_game('%s') must leave NetworkManager offline" % ip, errors)
	var bad_ports: Array[int] = [-1, 0, 65536, 70000]
	for bad_port in bad_ports:
		_check(not bool(nm.call("join_game", "127.0.0.1", bad_port)), "live: join_game('127.0.0.1', %d) should be rejected" % bad_port, errors)
		_check(not str(nm.call("get_last_error")).is_empty(), "live: rejected join_game with port %d should set get_last_error()" % bad_port, errors)
		_check(not bool(nm.call("is_online")) and str(nm.call("get_session_mode")) == "offline", "live: rejected join_game with port %d must leave NetworkManager offline" % bad_port, errors)
	var expected_rejects: int = bad_ips.size() + bad_ports.size()
	_check(reasons.size() == expected_rejects, "live: each rejected join_game should emit join_failed once (got %d, expected %d)" % [reasons.size(), expected_rejects], errors)
	for reason in reasons:
		_check(not reason.is_empty(), "live: join_failed reason should be non-empty", errors)
	_check((nm.call("get_players") as Dictionary).is_empty(), "live: rejected join_game must leave the roster empty", errors)
	_check(nm.call("get_transport") == null, "live: rejected join_game must not retain a transport", errors)
	if nm.is_connected("join_failed", on_join_failed):
		nm.disconnect("join_failed", on_join_failed)
	if bool(nm.call("is_online")):
		nm.call("leave_game")
	return errors


# ===========================================================================
# VoiceService foundation tests (autoload only; headless-safe)
# ===========================================================================

static func run_voice_tests(vs: Node) -> Array[String]:
	var errors: Array[String] = []
	if vs == null or not vs.has_method("report_noise"):
		return errors
	if not vs.is_inside_tree():
		errors.append("voice: VoiceService is not inside the scene tree yet (await a frame before calling run_voice_tests)")
		return errors

	for method_name in [
		"refresh_input_devices", "set_input_device", "is_radio_transmitting",
		"set_local_player_context", "get_local_player_context", "start_calibration",
		"cancel_calibration", "report_calibration_finished", "report_noise", "set_walkie_state", "get_walkie_state", "_radio_receive_allowed",
		"request_radio_transmit", "set_radio_transmit", "play_radio_clip",
		"get_audio_cue_stats", "reset_audio_cue_stats",
		"play_spatial_clip_from_node", "play_phantom_whisper", "_host_dispatch_alarm",
		"_rpc_voice_chunk", "_rpc_voice_delivery", "_rpc_report_noise",
	]:
		_check(vs.has_method(method_name), "voice: missing method %s" % method_name, errors)
	for signal_name in [
		"mic_status_changed", "calibration_progress", "calibration_finished",
		"audio_tuning_changed", "radio_state_changed", "speech_segment_captured",
	]:
		_check(vs.has_signal(signal_name), "voice: missing signal %s" % signal_name, errors)

	# Device list is always safe (headless returns at least "Default").
	var devices: Array = vs.call("refresh_input_devices")
	_check(devices.size() >= 1 and str(devices[0]) == "Default", "voice: refresh_input_devices should start with 'Default' (got %s)" % str(devices), errors)
	vs.call("set_input_device", "")
	_check(str(vs.get("input_device_name")) == "Default", "voice: set_input_device('') should keep 'Default'", errors)

	# Tuning change emits audio_tuning_changed with the new value exactly once.
	var tuning_events: Array[float] = []
	var on_tuning: Callable = func(max_distance: float) -> void:
		tuning_events.append(max_distance)
	vs.connect("audio_tuning_changed", on_tuning)
	var old_max: float = float(vs.get("voip_max_distance"))
	var probe_distance: float = 32.0 if not is_equal_approx(old_max, 32.0) else 30.0
	vs.set("voip_max_distance", probe_distance)
	vs.set("voip_max_distance", probe_distance)
	_check(tuning_events.size() == 1 and is_equal_approx(tuning_events[0], probe_distance), "voice: voip_max_distance change should emit audio_tuning_changed once with %.1f (got %s)" % [probe_distance, str(tuning_events)], errors)
	vs.set("voip_max_distance", old_max)
	_check(tuning_events.size() == 2 and is_equal_approx(tuning_events[1], old_max), "voice: restoring voip_max_distance should emit audio_tuning_changed", errors)
	vs.set("voip_max_distance", 99999.0)
	_check(float(vs.get("voip_max_distance")) <= 200.0, "voice: voip_max_distance should be clamped to a sane maximum", errors)
	vs.set("voip_max_distance", old_max)
	if vs.is_connected("audio_tuning_changed", on_tuning):
		vs.disconnect("audio_tuning_changed", on_tuning)

	# Radio PTT state machine.
	var radio_events: Array[bool] = []
	var on_radio: Callable = func(is_tx: bool) -> void:
		radio_events.append(is_tx)
	vs.connect("radio_state_changed", on_radio)
	vs.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	vs.call("request_radio_transmit", false)
	_check(not bool(vs.call("is_radio_transmitting")) and radio_events.is_empty(), "voice: request_radio_transmit(false) from idle should not emit", errors)
	vs.call("request_radio_transmit", true)
	_check(bool(vs.call("is_radio_transmitting")), "voice: request_radio_transmit(true) with walkie should transmit", errors)
	vs.call("request_radio_transmit", true)
	_check(radio_events.size() == 1 and radio_events[0], "voice: radio_state_changed(true) should be emitted once (got %d events)" % radio_events.size(), errors)
	vs.call("set_local_player_context", 1, Vector3.ZERO, true, false)
	_check(not bool(vs.call("is_radio_transmitting")), "voice: dropping the walkie should stop radio transmission", errors)
	_check(radio_events.size() == 2 and not radio_events[1], "voice: radio_state_changed(false) should be emitted when the walkie is lost", errors)
	vs.call("request_radio_transmit", true)
	_check(not bool(vs.call("is_radio_transmitting")), "voice: radio must stay off without a walkie", errors)
	vs.call("set_local_player_context", 1, Vector3.ZERO, false, true)
	vs.call("request_radio_transmit", true)
	_check(not bool(vs.call("is_radio_transmitting")), "voice: radio must stay off while dead", errors)
	vs.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	vs.call("set_radio_transmit", true)
	_check(bool(vs.call("is_radio_transmitting")), "voice: set_radio_transmit(true) should start transmitting", errors)
	vs.call("set_radio_transmit", false)
	_check(not bool(vs.call("is_radio_transmitting")), "voice: set_radio_transmit(false) should stop transmitting", errors)
	if vs.is_connected("radio_state_changed", on_radio):
		vs.disconnect("radio_state_changed", on_radio)

	# Calibration: invalid durations and missing microphone fail gracefully with signals.
	var calib_events: Array[Dictionary] = []
	var on_calib: Callable = func(ok: bool, path: String, message: String) -> void:
		calib_events.append({"ok": ok, "path": path, "message": message})
	vs.connect("calibration_finished", on_calib)
	var is_headless: bool = DisplayServer.get_name() == "headless"
	var has_mic: bool = bool(vs.get("mic_available"))
	_check(not bool(vs.call("start_calibration", -1.0)), "voice: negative calibration duration should be rejected", errors)
	_check(not bool(vs.call("start_calibration", 999.0)), "voice: oversized calibration duration should be rejected", errors)
	_check(not bool(vs.call("start_calibration", NAN)), "voice: NaN calibration duration should be rejected", errors)
	_check(calib_events.size() == 3 and not bool(calib_events[0]["ok"]) and not str(calib_events[0]["message"]).is_empty(), "voice: rejected calibration should emit calibration_finished(false, ..., message)", errors)
	calib_events.clear()
	if is_headless or not has_mic:
		var started_no_mic: bool = bool(vs.call("start_calibration", 1.0))
		_check(not started_no_mic, "voice: start_calibration should fail without a microphone (headless: %s, mic_available: %s)" % [str(is_headless), str(has_mic)], errors)
		_check(calib_events.size() == 1 and not bool(calib_events[0]["ok"]) and str(calib_events[0]["message"]).length() > 0, "voice: failed calibration should emit calibration_finished(false, '', message)", errors)
	else:
		var started_real: bool = bool(vs.call("start_calibration", 1.0))
		_check(started_real, "voice: start_calibration(1.0) should start when a microphone is available", errors)
		if started_real:
			vs.call("cancel_calibration")
			_check(calib_events.size() == 1 and not bool(calib_events[0]["ok"]), "voice: cancel_calibration should emit calibration_finished(false, ...)", errors)
			vs.call("cancel_calibration")
			_check(calib_events.size() == 1, "voice: cancel_calibration without an active recording should not emit", errors)
	if vs.is_connected("calibration_finished", on_calib):
		vs.disconnect("calibration_finished", on_calib)

	# Noise reporting and clip playback placeholders must never crash in any context.
	vs.call("report_noise", 0.5, Vector3(1.0, 0.0, 2.0), "voice")
	vs.call("report_noise", 1.0, Vector3.ZERO, "alarm")
	vs.call("report_noise", 0.6, Vector3.ZERO, "footstep")
	vs.call("report_noise", 0.8, Vector3.ZERO, "combat")
	vs.call("report_noise", 0.0, Vector3.ZERO, "footstep")
	vs.call("report_noise", NAN, Vector3.ZERO, "footstep")
	vs.call("report_noise", 2.5, Vector3.ZERO, "unknown_kind")
	vs.call("report_noise", 0.4, Vector3.ZERO)
	vs.call("_host_dispatch_alarm", Vector3(1.0, 0.0, 1.0))
	var clip: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_sine(320, 440.0, 16000, 0.3))
	vs.call("play_radio_clip", clip, 900)
	vs.call("play_radio_clip", PackedByteArray(), 900)
	vs.call("play_radio_clip", "garbage".to_ascii_buffer(), 900)
	vs.call("play_spatial_clip_from_node", null, clip)
	var detached_anchor := Node3D.new()
	vs.call("play_spatial_clip_from_node", detached_anchor, clip)   # not in tree: rejected without crashing
	detached_anchor.free()
	vs.call("play_phantom_whisper", 2.0)
	vs.call("play_phantom_whisper", -1.0)
	vs.call("play_phantom_whisper", 0.0)
	vs.call("_rpc_voice_chunk", 0, clip.slice(0, 640))
	vs.call("_rpc_voice_delivery", 2, 0, clip.slice(0, 640))
	vs.call("_rpc_voice_delivery", 2, 5, PackedByteArray())   # invalid channel: ignored

	# Leave the service in a clean, neutral context.
	vs.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	vs.call("request_radio_transmit", false)
	return errors


# ===========================================================================
# VoiceService M3 pipeline unit tests (in-tree, fake overrides, no real mic/network)
# ===========================================================================

const VOICE_SERVICE_SCRIPT := "res://scripts/autoload/voice_service.gd"
const FRAME_SAMPLES_TEST := 320
const FRAME_BYTES_TEST := 640
const TONE_FREQ_TEST := 440.0
const TONE_AMP_TEST := 0.5


static func _free_test_node(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent: Node = node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


static func _make_test_voice_service(root: Node, nm: Node, vp: Node, gs: Node) -> Node:
	var script: Script = load(VOICE_SERVICE_SCRIPT)
	if script == null:
		return null
	var svc: Node = script.new()
	svc.name = "VoiceServiceUnitTest"
	svc.set("network_manager_override", nm)
	svc.set("voice_pool_override", vp)
	svc.set("game_session_override", gs)
	root.add_child(svc)
	return svc


static func _tone_frames(frames: int) -> PackedFloat32Array:
	return _make_sine(frames * FRAME_SAMPLES_TEST, TONE_FREQ_TEST, 16000, TONE_AMP_TEST)


static func _silence_frames(frames: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(frames * FRAME_SAMPLES_TEST)
	return out


## Pure/unit checks for the M3 VoiceService pipeline:
##  - classify_speech_gate() with fake mimic nodes (inactive/near/far/hijack/custom range)
##  - simulate_capture_16k(): VAD gating + hangover chunk counts, radio-continuous chunks,
##    segment pre-roll/silence-close lengths, gating history, harvest/live VoicePool calls
##    and meta keys (via fake VoicePool/NetworkManager/GameSession overrides)
##  - host relay validation, client delivery, walkie gating, echo/invalid drops
##  - calibration save path and clip WAV rate conversion with fakes
## Runs only when the scene tree is active; skipped silently otherwise.
static func run_voice_pipeline_tests() -> Array[String]:
	var errors: Array[String] = []
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null or not tree.root.is_inside_tree():
		return errors
	var root: Window = tree.root
	var real_vs: Node = root.get_node_or_null("VoiceService")
	if real_vs == null or not real_vs.is_inside_tree():
		return errors
	_test_gate_classification(real_vs, root, errors)
	_test_voice_simulation(root, errors)
	_test_resampler_streaming(root, errors)
	_test_walkie_gating(root, errors)
	_test_radio_audio_cues(root, errors)
	_test_radio_bus_effects(real_vs, root, errors)
	return errors


static func _test_gate_classification(real_vs: Node, root: Window, errors: Array[String]) -> void:
	var old_max: float = float(real_vs.get("voip_max_distance"))
	real_vs.set("voip_max_distance", 24.0)
	var holder := Node3D.new()
	holder.name = "GateTestHolder"
	root.add_child(holder)
	var mimic := FakeMimic.new()
	mimic.name = "GateTestMimic"
	mimic.mimic_hearing_range = 24.0
	holder.add_child(mimic)
	mimic.global_position = Vector3(10, 0, 0)
	mimic.add_to_group("mimics")

	mimic.active = false
	_check(str(real_vs.call("classify_speech_gate", false, Vector3.ZERO)) == "harvest", "gate: inactive mimic must not count (got %s)" % str(real_vs.call("classify_speech_gate", false, Vector3.ZERO)), errors)
	mimic.hijacking = true
	_check(str(real_vs.call("classify_speech_gate", true, Vector3.ZERO)) == "harvest", "gate: inactive hijacking mimic must not count", errors)

	mimic.active = true
	mimic.hijacking = false
	_check(str(real_vs.call("classify_speech_gate", false, Vector3.ZERO)) == "live:earshot", "gate: active mimic within range should give live:earshot (got %s)" % str(real_vs.call("classify_speech_gate", false, Vector3.ZERO)), errors)
	_check(str(real_vs.call("classify_speech_gate", true, Vector3.ZERO)) == "live:earshot", "gate: radio active without hijack + mimic in range -> live:earshot", errors)
	_check(str(real_vs.call("classify_speech_gate", false, Vector3(40, 0, 0))) == "harvest", "gate: mimic out of range -> harvest", errors)

	mimic.hijacking = true
	_check(str(real_vs.call("classify_speech_gate", true, Vector3(40, 0, 0))) == "live:radio", "gate: radio active + active hijacking mimic -> live:radio (got %s)" % str(real_vs.call("classify_speech_gate", true, Vector3(40, 0, 0))), errors)
	_check(str(real_vs.call("classify_speech_gate", false, Vector3(40, 0, 0))) == "harvest", "gate: hijack without radio active does not count as live:radio", errors)
	_check(str(real_vs.call("classify_speech_gate", false, Vector3.ZERO)) == "live:earshot", "gate: radio inactive + hijacking mimic in range -> live:earshot", errors)
	mimic.active = false
	_check(str(real_vs.call("classify_speech_gate", true, Vector3(40, 0, 0))) == "harvest", "gate: inactive hijacking mimic must be ignored for live:radio", errors)

	# Custom mimic_hearing_range is honoured (and must not follow the global distance blindly).
	mimic.active = true
	mimic.hijacking = false
	mimic.mimic_hearing_range = 5.0
	_check(str(real_vs.call("classify_speech_gate", false, Vector3.ZERO)) == "harvest", "gate: mimic_hearing_range should narrow earshot (5 m range, 10 m away)", errors)
	_check(str(real_vs.call("classify_speech_gate", false, Vector3(7, 0, 0))) == "live:earshot", "gate: 3 m from mimic within 5 m range -> live:earshot", errors)
	# Boundary: exactly at range counts (<=).
	_check(str(real_vs.call("classify_speech_gate", false, Vector3(5, 0, 0))) == "live:earshot", "gate: distance == mimic_hearing_range should count as earshot", errors)

	# Nodes in group "mimics" without is_active() are ignored.
	mimic.mimic_hearing_range = 24.0
	var plain := Node3D.new()
	plain.name = "GateTestPlain"
	holder.add_child(plain)
	plain.global_position = Vector3(40, 0, 1)
	plain.add_to_group("mimics")
	_check(str(real_vs.call("classify_speech_gate", false, Vector3(40, 0, 0))) == "harvest", "gate: group member without is_active() must be ignored", errors)
	_check(str(real_vs.call("classify_speech_gate", false, Vector3(20, 0, 6))) == "live:earshot", "gate: only the active mimic counts (11.7 m from the 10 m mimic -> earshot, plain group node ignored)", errors)

	plain.remove_from_group("mimics")
	mimic.remove_from_group("mimics")
	holder.remove_child(plain)
	plain.free()
	holder.remove_child(mimic)
	mimic.free()
	root.remove_child(holder)
	holder.free()
	real_vs.set("voip_max_distance", old_max)


static func _test_voice_simulation(root: Window, errors: Array[String]) -> void:
	var nm := FakeNetworkManager.new()
	nm.name = "FakeNetForVoice"
	nm.online = false
	nm.host = false
	nm.local_id = 1
	nm.roster = {1: {"peer_id": 1, "uuid": "unit-test-uuid", "name": "UnitTester", "alive": true}}
	var vp := FakeVoicePool.new()
	vp.name = "FakeVoicePoolForVoice"
	var gs := FakeGameSession.new()
	gs.name = "FakeGameSessionForVoice"
	root.add_child(nm)
	root.add_child(vp)
	root.add_child(gs)
	var svc: Node = _make_test_voice_service(root, nm, vp, gs)
	if svc == null:
		errors.append("voice pipeline: could not instantiate %s" % VOICE_SERVICE_SCRIPT)
		root.remove_child(nm); nm.free()
		root.remove_child(vp); vp.free()
		root.remove_child(gs); gs.free()
		return

	svc.set("vad_threshold_db", -38.0)
	svc.call("reset_voip_stats")
	svc.call("set_local_player_context", 1, Vector3(2, 0, 3), true, true)
	svc.call("request_radio_transmit", false)
	svc.call("_reset_segmenter")

	var gate_events: Array[String] = []
	var on_gate: Callable = func(gating: String) -> void:
		gate_events.append(gating)
	svc.connect("speech_segment_captured", on_gate)

	# --- (a) 5 silence frames: nothing sent, no segment -------------------------
	svc.call("simulate_capture_16k", _silence_frames(5), false)
	var st: Dictionary = svc.call("get_voip_stats")
	_check(int(st.get("frames_ingested", -1)) == 5, "sim: 5 frames ingested (got %d)" % int(st.get("frames_ingested", -1)), errors)
	_check(int(st.get("chunks_sim", -1)) == 5 and int(st.get("chunks_mic", -1)) == 0, "sim: frames counted as simulated, not mic", errors)
	_check(int(st.get("chunks_sent", -1)) == 0 and int(st.get("prox_chunks_sent", -1)) == 0, "sim: silence must not send chunks", errors)
	_check(int(st.get("chunks_vad_skipped", -1)) == 5, "sim: 5 silence frames VAD-skipped (got %d)" % int(st.get("chunks_vad_skipped", -1)), errors)
	_check(int(st.get("segments", -1)) == 0, "sim: silence must not open a segment", errors)

	# --- (b) 30 speech frames + 25 silence frames, no mimics -> harvest ---------
	var tones30: PackedFloat32Array = _tone_frames(30)
	svc.call("simulate_capture_16k", tones30, false)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	st = svc.call("get_voip_stats")
	_check(int(st.get("chunks_sent", -1)) == 38, "sim: 30 speech + 8 hangover proximity chunks sent (got %d)" % int(st.get("chunks_sent", -1)), errors)
	_check(int(st.get("prox_chunks_sent", -1)) == 38 and int(st.get("radio_chunks_sent", -1)) == 0, "sim: proximity channel used, radio idle", errors)
	_check(int(st.get("chunks_vad_skipped", -1)) == 22, "sim: 5 + 17 silence frames VAD-skipped (got %d)" % int(st.get("chunks_vad_skipped", -1)), errors)
	_check(int(st.get("vad_active_frames", -1)) == 30, "sim: 30 VAD-active frames (got %d)" % int(st.get("vad_active_frames", -1)), errors)
	_check(int(st.get("chunks_sent_rpc", -1)) == 0, "sim: offline pipeline must not dispatch RPCs", errors)
	_check(int(st.get("segments", -1)) == 1 and int(st.get("harvest_segments", -1)) == 1 and int(st.get("live_segments", -1)) == 0, "sim: no mimics -> 1 harvest segment (got %s)" % str(st.get("gating_history", [])), errors)
	_check(str(st.get("last_gate", "")) == "harvest", "sim: last_gate should be harvest (got '%s')" % str(st.get("last_gate", "")), errors)
	_check(vp.harvest_calls.size() == 1, "sim: harvest segment should call VoicePool.stage_harvest_clip once (got %d)" % vp.harvest_calls.size(), errors)
	_check(vp.live_calls.is_empty(), "sim: harvest segment must not call VoicePool.submit_live_snippet", errors)
	_check(int(st.get("voice_noise_events", -1)) == 3, "sim: 30 VAD frames should emit 3 live voice-noise events (got %d)" % int(st.get("voice_noise_events", -1)), errors)
	_check(int(st.get("noise_reports", -1)) == 3, "sim: voice noise should go through report_noise (got %d reports)" % int(st.get("noise_reports", -1)), errors)
	if vp.harvest_calls.size() == 1:
		var hcall: Dictionary = vp.harvest_calls[0]
		var hmeta: Dictionary = hcall.get("meta", {})
		var hsamples: PackedFloat32Array = hcall.get("samples", PackedFloat32Array())
		# pre-roll 5 + speech 30 + silence until close 23 = 58 frames = 18560 samples.
		_check(hsamples.size() == 58 * FRAME_SAMPLES_TEST, "sim: harvest segment should be pre-roll(5)+speech(30)+close silence(23)=18560 samples (got %d)" % hsamples.size(), errors)
		_check(str(hmeta.get("speaker_uuid", "")) == "unit-test-uuid" and str(hmeta.get("speaker_name", "")) == "UnitTester", "sim: harvest meta should carry speaker uuid/name (got %s)" % str(hmeta), errors)
		_check(bool(hmeta.get("radio", true)) == false, "sim: harvest meta radio should be false for proximity speech", errors)
		_check(hmeta.get("position", null) is Vector3 and (hmeta.get("position", Vector3.ZERO) as Vector3).is_equal_approx(Vector3(2, 0, 3)), "sim: harvest meta should carry local position Vector3(2,0,3)", errors)
		if hsamples.size() >= 30 * FRAME_SAMPLES_TEST + 1600:
			var preregion_ok: bool = true
			for i in 1600:
				if absf(hsamples[i]) > 0.00001:
					preregion_ok = false
					break
			_check(preregion_ok, "sim: harvest segment pre-roll (first 0.2 s) should be the preceding silence", errors)
			var tone_diff: float = 0.0
			for i in 320:
				tone_diff = maxf(tone_diff, absf(hsamples[1600 + i] - tones30[i]))
			_check(tone_diff < 0.00001, "sim: speech starts right after the pre-roll (max diff %.6f)" % tone_diff, errors)

	# --- (c) active Mimic near speaker -> live:earshot --------------------------
	var holder := Node3D.new()
	holder.name = "SimMimicHolder"
	root.add_child(holder)
	var mimic := FakeMimic.new()
	mimic.name = "SimMimic"
	mimic.mimic_hearing_range = 24.0
	mimic.active = true
	mimic.hijacking = false
	holder.add_child(mimic)
	mimic.global_position = Vector3(4, 0, 3)   # 2 m from the speaker at (2, 0, 3)
	mimic.add_to_group("mimics")
	svc.call("_reset_segmenter")
	var tones10: PackedFloat32Array = _tone_frames(10)
	svc.call("simulate_capture_16k", tones10, false)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	st = svc.call("get_voip_stats")
	_check(int(st.get("segments", -1)) == 2 and int(st.get("live_segments", -1)) == 1 and int(st.get("harvest_segments", -1)) == 1, "sim: earshot segment should count as live (got %s)" % str(st.get("gating_history", [])), errors)
	_check(str(st.get("last_gate", "")) == "live:earshot", "sim: near active mimic -> live:earshot (got '%s')" % str(st.get("last_gate", "")), errors)
	_check(vp.live_calls.size() == 1 and vp.harvest_calls.size() == 1, "sim: live:earshot should call submit_live_snippet, not stage_harvest_clip", errors)
	_check(int(st.get("chunks_sent", -1)) == 56, "sim: cumulative sent chunks should be 38 + 18 = 56 (got %d)" % int(st.get("chunks_sent", -1)), errors)
	if vp.live_calls.size() == 1:
		var lcall: Dictionary = vp.live_calls[0]
		var lmeta: Dictionary = lcall.get("meta", {})
		var wav_bytes: PackedByteArray = lcall.get("bytes", PackedByteArray())
		_check(str(lmeta.get("purpose", "")) == "live", "sim: live meta purpose must be 'live'", errors)
		_check(str(lmeta.get("speaker_uuid", "")) == "unit-test-uuid" and str(lmeta.get("speaker_name", "")) == "UnitTester", "sim: live meta speaker uuid/name mismatch", errors)
		_check(bool(lmeta.get("radio", true)) == false, "sim: proximity live meta radio should be false", errors)
		_check(lmeta.get("position", null) is Vector3 and (lmeta.get("position", Vector3.ZERO) as Vector3).is_equal_approx(Vector3(2, 0, 3)), "sim: live meta position mismatch", errors)
		var dec: Dictionary = WavUtils.decode_wav(wav_bytes)
		var dec_samples: PackedFloat32Array = dec.get("samples", PackedFloat32Array())
		# No pre-roll (segmenter was reset) + 10 speech + 23 close-silence = 33 frames = 10560 samples.
		_check(bool(dec.get("ok", false)) and int(dec.get("sample_rate", 0)) == 16000 and int(dec.get("channels", 0)) == 1 and int(dec.get("bits", 0)) == 16, "sim: live WAV should be 16 kHz mono PCM16", errors)
		_check(dec_samples.size() == 33 * FRAME_SAMPLES_TEST, "sim: live WAV should contain 10560 samples (got %d)" % dec_samples.size(), errors)
		_check(wav_bytes.size() == 44 + dec_samples.size() * 2, "sim: live WAV byte size should be 44 + 2*samples (got %d)" % wav_bytes.size(), errors)

	# --- (d) simulated radio + active radio-hijacking mimic (far away) -> live:radio
	mimic.hijacking = true
	mimic.global_position = Vector3(500, 0, 0)   # far out of earshot: only the hijack path can fire
	svc.call("set_local_player_context", 1, Vector3(2, 0, 3), true, false)   # no walkie: sim override must still work
	svc.call("_reset_segmenter")
	svc.call("simulate_capture_16k", tones10, true)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	st = svc.call("get_voip_stats")
	_check(int(st.get("radio_chunks_sent", -1)) == 10, "sim: simulated radio should send 10 radio chunks continuously (got %d)" % int(st.get("radio_chunks_sent", -1)), errors)
	_check(int(st.get("prox_chunks_sent", -1)) == 56, "sim: radio frames must not also be sent as proximity (got %d prox)" % int(st.get("prox_chunks_sent", -1)), errors)
	_check(str(st.get("last_gate", "")) == "live:radio", "sim: radio + hijacking mimic -> live:radio (got '%s')" % str(st.get("last_gate", "")), errors)
	_check(vp.live_calls.size() == 2 and vp.harvest_calls.size() == 1, "sim: live:radio should submit a live snippet (live calls %d)" % vp.live_calls.size(), errors)
	if vp.live_calls.size() == 2:
		var rmeta: Dictionary = vp.live_calls[1].get("meta", {})
		_check(bool(rmeta.get("radio", false)) == true, "sim: live:radio meta radio should be true", errors)
		_check(str(rmeta.get("purpose", "")) == "live", "sim: live:radio meta purpose should be 'live'", errors)

	# --- (e) simulated radio, no hijack, mimic inside earshot -> live:earshot ---
	mimic.hijacking = false
	mimic.global_position = Vector3(4, 0, 3)
	svc.call("_reset_segmenter")
	svc.call("simulate_capture_16k", tones10, true)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	st = svc.call("get_voip_stats")
	_check(str(st.get("last_gate", "")) == "live:earshot", "sim: radio + near mimic (no hijack) -> live:earshot (got '%s')" % str(st.get("last_gate", "")), errors)
	_check(vp.live_calls.size() == 3, "sim: live:earshot over radio should submit a live snippet (live calls %d)" % vp.live_calls.size(), errors)
	if vp.live_calls.size() == 3:
		var emeta: Dictionary = vp.live_calls[2].get("meta", {})
		_check(bool(emeta.get("radio", false)) == true, "sim: live:earshot over radio should keep meta radio=true", errors)

	# --- (f) simulated radio, no hijack, mimic far -> harvest -------------------
	mimic.global_position = Vector3(500, 0, 0)
	svc.call("_reset_segmenter")
	svc.call("simulate_capture_16k", tones10, true)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	st = svc.call("get_voip_stats")
	_check(str(st.get("last_gate", "")) == "harvest", "sim: radio far from mimics -> harvest (got '%s')" % str(st.get("last_gate", "")), errors)
	_check(vp.harvest_calls.size() == 2 and vp.live_calls.size() == 3, "sim: radio harvest should stage a harvest clip", errors)
	if vp.harvest_calls.size() == 2:
		var hmeta2: Dictionary = vp.harvest_calls[1].get("meta", {})
		_check(bool(hmeta2.get("radio", false)) == true, "sim: harvest-over-radio meta radio should be true", errors)
		var hsamples2: PackedFloat32Array = vp.harvest_calls[1].get("samples", PackedFloat32Array())
		_check(hsamples2.size() == 33 * FRAME_SAMPLES_TEST, "sim: radio harvest segment length should be 33 frames (got %d)" % hsamples2.size(), errors)

	# --- Aggregate pipeline counters (a..f) -------------------------------------
	st = svc.call("get_voip_stats")
	_check(int(st.get("frames_ingested", -1)) == 200, "sim: total frames ingested should be 200 (got %d)" % int(st.get("frames_ingested", -1)), errors)
	_check(int(st.get("chunks_sim", -1)) == 200, "sim: chunks_sim should be 200 (got %d)" % int(st.get("chunks_sim", -1)), errors)
	_check(int(st.get("chunks_sent", -1)) == 86, "sim: total chunks sent should be 86 (got %d)" % int(st.get("chunks_sent", -1)), errors)
	_check(int(st.get("prox_chunks_sent", -1)) == 56 and int(st.get("radio_chunks_sent", -1)) == 30, "sim: 56 prox + 30 radio chunks (got %d + %d)" % [int(st.get("prox_chunks_sent", -1)), int(st.get("radio_chunks_sent", -1))], errors)
	_check(int(st.get("chunks_vad_skipped", -1)) == 114, "sim: 114 VAD-skipped frames (got %d)" % int(st.get("chunks_vad_skipped", -1)), errors)
	_check(int(st.get("vad_active_frames", -1)) == 70, "sim: 70 VAD-active frames (got %d)" % int(st.get("vad_active_frames", -1)), errors)
	_check(int(st.get("segments", -1)) == 5 and int(st.get("live_segments", -1)) == 3 and int(st.get("harvest_segments", -1)) == 2, "sim: 5 segments = 3 live + 2 harvest (got %d/%d/%d)" % [int(st.get("segments", -1)), int(st.get("live_segments", -1)), int(st.get("harvest_segments", -1))], errors)
	_check(int(st.get("voice_noise_events", -1)) == 7 and int(st.get("noise_reports", -1)) == 7, "sim: 7 voice-noise events/reports across 30+10+10+10+10 VAD frames (got %d/%d)" % [int(st.get("voice_noise_events", -1)), int(st.get("noise_reports", -1))], errors)
	_check(int(st.get("chunks_received", -1)) == 0 and int(st.get("chunks_played_prox", -1)) == 0, "sim: offline simulation must not count received/played chunks", errors)
	var hist: Array = st.get("gating_history", [])
	_check(hist == ["harvest", "live:earshot", "live:radio", "live:earshot", "harvest"], "sim: gating_history mismatch (got %s)" % str(hist), errors)
	_check(gate_events == ["harvest", "live:earshot", "live:radio", "live:earshot", "harvest"], "sim: speech_segment_captured signal order mismatch (got %s)" % str(gate_events), errors)
	# Mutating the returned stats copy must not affect the service.
	hist.append("tampered")
	var st_again: Dictionary = svc.call("get_voip_stats")
	var hist_again: Array = st_again.get("gating_history", [])
	_check(hist_again.size() == 5, "sim: get_voip_stats must return copies (gating_history)", errors)

	# --- (g) relay / delivery validation with fake online host & client ---------
	svc.call("reset_voip_stats")
	st = svc.call("get_voip_stats")
	var hist_reset: Array = st.get("gating_history", [])
	_check(int(st.get("segments", -1)) == 0 and str(st.get("last_gate", "x")) == "" and hist_reset.is_empty() and int(st.get("chunks_sent", -1)) == 0, "sim: reset_voip_stats should clear counters and gating history", errors)

	nm.online = true
	nm.host = true
	nm.local_id = 1
	nm.roster = {
		1: {"peer_id": 1, "uuid": "unit-test-uuid", "name": "UnitTester", "alive": true},
		2: {"peer_id": 2, "uuid": "unit-peer-two", "name": "PeerTwo", "alive": true},
		3: {"peer_id": 3, "uuid": "unit-peer-three", "name": "PeerThree", "alive": true},
	}
	var scene_root := Node3D.new()
	scene_root.name = "FakeSceneRoot"
	gs.add_child(scene_root)
	gs.set("current_scene_root", scene_root)
	var p1 := Node3D.new(); p1.name = "Player_1"; gs.add_child(p1)
	var p2 := Node3D.new(); p2.name = "Player_2"; gs.add_child(p2)
	var p3 := Node3D.new(); p3.name = "Player_3"; gs.add_child(p3)
	gs.set("player_nodes", {1: p1, 2: p2, 3: p3})
	svc.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	var chunk: PackedByteArray = WavUtils.float_to_s16(_make_sine(FRAME_SAMPLES_TEST, 300.0, 16000, 0.4))
	_check(chunk.size() == FRAME_BYTES_TEST, "relay: test chunk should be 640 bytes", errors)

	# Host: client 2 proximity chunk -> received + relayed + played locally (headless logical).
	svc.call("_handle_voice_chunk_from", 2, 0, chunk)
	# Host: client 2 radio chunk with walkie -> received + relayed + played radio.
	svc.call("_handle_voice_chunk_from", 2, 1, chunk)
	# Host without walkie: radio chunk still received/relayed but not played.
	svc.call("set_local_player_context", 1, Vector3.ZERO, true, false)
	svc.call("_handle_voice_chunk_from", 2, 1, chunk)
	svc.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	st = svc.call("get_voip_stats")
	_check(int(st.get("chunks_received", -1)) == 3, "relay: host should count 3 received chunks (got %d)" % int(st.get("chunks_received", -1)), errors)
	_check(int(st.get("chunks_relayed", -1)) == 3, "relay: host should count 3 relayed chunks (got %d)" % int(st.get("chunks_relayed", -1)), errors)
	_check(int(st.get("chunks_relay_deliveries", -1)) == 0, "relay: no other peers connected -> 0 relay deliveries (got %d)" % int(st.get("chunks_relay_deliveries", -1)), errors)
	_check(int(st.get("chunks_played_prox", -1)) == 1, "relay: host should play the proximity chunk locally (got %d)" % int(st.get("chunks_played_prox", -1)), errors)
	_check(int(st.get("chunks_played_radio", -1)) == 1 and int(st.get("chunks_dropped", -1)) == 1, "relay: host radio with/without walkie -> 1 played, 1 dropped (got %d/%d)" % [int(st.get("chunks_played_radio", -1)), int(st.get("chunks_dropped", -1))], errors)

	# Invalid chunks are rejected and never received/relayed/played.
	var oversized := chunk.duplicate()
	oversized.append(0)
	oversized.append(0)
	var odd := chunk.slice(0, 639)
	svc.call("_handle_voice_chunk_from", 2, 0, PackedByteArray())
	svc.call("_handle_voice_chunk_from", 2, 5, chunk)
	svc.call("_handle_voice_chunk_from", 2, 0, oversized)
	svc.call("_handle_voice_chunk_from", 2, 0, odd)
	svc.call("_handle_voice_chunk_from", 99, 0, chunk)   # unregistered sender
	svc.call("_handle_voice_chunk_from", 1, 0, chunk)    # host id is never a remote sender
	st = svc.call("get_voip_stats")
	_check(int(st.get("chunks_rejected", -1)) == 6, "relay: 6 invalid host-side chunks should be rejected (got %d)" % int(st.get("chunks_rejected", -1)), errors)
	_check(int(st.get("chunks_received", -1)) == 3 and int(st.get("chunks_relayed", -1)) == 3, "relay: rejected chunks must not count as received/relayed", errors)

	# Non-host peer calling the host relay path: rejected.
	nm.host = false
	svc.call("_handle_voice_chunk_from", 2, 0, chunk)
	nm.host = true
	st = svc.call("get_voip_stats")
	_check(int(st.get("chunks_rejected", -1)) == 7 and int(st.get("chunks_received", -1)) == 3, "relay: non-host must reject _handle_voice_chunk_from", errors)

	# Host with no speaker node for the sender: still relayed, local playback dropped.
	gs.set("player_nodes", {1: p1, 3: p3})
	svc.call("_handle_voice_chunk_from", 2, 0, chunk)
	st = svc.call("get_voip_stats")
	_check(int(st.get("chunks_received", -1)) == 4 and int(st.get("chunks_relayed", -1)) == 4 and int(st.get("chunks_played_prox", -1)) == 1 and int(st.get("chunks_dropped", -1)) == 2, "relay: missing speaker node should drop local playback only (got recv %d relayed %d played %d dropped %d)" % [int(st.get("chunks_received", -1)), int(st.get("chunks_relayed", -1)), int(st.get("chunks_played_prox", -1)), int(st.get("chunks_dropped", -1))], errors)
	gs.set("player_nodes", {1: p1, 2: p2, 3: p3})

	# Client (local id 3): deliveries from host (1) and peer 2.
	nm.host = false
	nm.local_id = 3
	svc.call("set_local_player_context", 3, Vector3.ZERO, true, true)
	svc.call("_handle_voice_delivery_from", 1, 0, chunk)   # play prox
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)   # play radio (walkie)
	svc.call("set_local_player_context", 3, Vector3.ZERO, true, false)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)   # no walkie -> dropped
	svc.call("set_local_player_context", 3, Vector3.ZERO, true, true)
	svc.call("_handle_voice_delivery_from", 3, 0, chunk)   # own echo -> dropped
	svc.call("_handle_voice_delivery_from", 2, 0, PackedByteArray())
	svc.call("_handle_voice_delivery_from", 2, 9, chunk)
	svc.call("_handle_voice_delivery_from", 2, 0, odd)
	svc.call("_handle_voice_delivery_from", 77, 0, chunk)  # unknown speaker node
	svc.call("_handle_voice_delivery_from", 1, 1, chunk)   # host radio -> play radio
	st = svc.call("get_voip_stats")
	_check(int(st.get("chunks_received", -1)) == 9, "delivery: total received should be 9 (got %d)" % int(st.get("chunks_received", -1)), errors)
	_check(int(st.get("chunks_played_prox", -1)) == 2, "delivery: total played_prox should be 2 (got %d)" % int(st.get("chunks_played_prox", -1)), errors)
	_check(int(st.get("chunks_played_radio", -1)) == 3, "delivery: total played_radio should be 3 (got %d)" % int(st.get("chunks_played_radio", -1)), errors)
	_check(int(st.get("chunks_dropped", -1)) == 4, "delivery: total dropped should be 4 (got %d)" % int(st.get("chunks_dropped", -1)), errors)
	_check(int(st.get("chunks_echo_dropped", -1)) == 1, "delivery: own-sender echo should be dropped once (got %d)" % int(st.get("chunks_echo_dropped", -1)), errors)
	_check(int(st.get("chunks_rejected", -1)) == 10, "delivery: total rejected should be 10 (got %d)" % int(st.get("chunks_rejected", -1)), errors)
	_check(int(st.get("chunks_relayed", -1)) == 4 and int(st.get("chunks_relay_deliveries", -1)) == 0, "delivery: relay counters unchanged by client deliveries", errors)
	_check(int(st.get("chunks_audio_pushed", -1)) == 0 and int(st.get("audio_frames_pushed", -1)) == 0, "delivery: headless must not push audio frames (got %d/%d)" % [int(st.get("chunks_audio_pushed", -1)), int(st.get("audio_frames_pushed", -1))], errors)

	# --- (h) calibration save path with fakes (no real microphone needed) -------
	var unique_uuid: String = "unittest-%d-%d" % [Time.get_ticks_usec(), randi() % 100000]
	nm.host = true
	nm.online = false
	nm.local_id = 1
	nm.profile = {"uuid": unique_uuid, "name": "UnitTester"}
	svc.call("set_local_player_context", 1, Vector3.ZERO, true, true)
	var cal_samples := _make_sine(16000, 220.0, 16000, 0.4)
	var cal_res: Dictionary = svc.call("_save_calibration", cal_samples)
	var cal_file: String = "user://voice_pool/%s/calibration.wav" % unique_uuid
	_check(bool(cal_res.get("ok", false)), "calibration: _save_calibration should succeed (got %s)" % str(cal_res), errors)
	_check(str(cal_res.get("path", "")) == "user://voice_pool/%s/fake_cal.wav" % unique_uuid, "calibration: reported path should use the VoicePool clip id (got '%s')" % str(cal_res.get("path", "")), errors)
	_check(vp.calibration_calls == 1, "calibration: should call VoicePool.register_calibration_clip once (got %d)" % vp.calibration_calls, errors)
	_check(FileAccess.file_exists(cal_file), "calibration: should write calibration.wav under the profile uuid", errors)
	if FileAccess.file_exists(cal_file):
		var cal_info: Dictionary = WavUtils.decode_wav(WavUtils.read_wav_file(cal_file))
		var cal_dec: PackedFloat32Array = cal_info.get("samples", PackedFloat32Array())
		_check(bool(cal_info.get("ok", false)) and cal_dec.size() == 16000 and int(cal_info.get("sample_rate", 0)) == 16000 and int(cal_info.get("channels", 0)) == 1, "calibration: saved WAV should be 16 kHz mono with 16000 samples", errors)
		_remove_file(cal_file)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://voice_pool/%s" % unique_uuid))

	# --- (i) clip WAV stream conversion (rate conversion + garbage safety) ------
	var wav8: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_sine(800, 300.0, 8000, 0.5), 8000)
	var stream8: Variant = svc.call("_make_wav_stream", wav8)
	_check(stream8 is AudioStreamWAV, "clips: _make_wav_stream should decode 8 kHz WAV into an AudioStreamWAV", errors)
	if stream8 is AudioStreamWAV:
		var s8: AudioStreamWAV = stream8
		_check(int(s8.mix_rate) == 16000 and s8.format == AudioStreamWAV.FORMAT_16_BITS and not s8.stereo, "clips: 8 kHz WAV should be resampled to 16 kHz mono PCM16 stream (rate %d)" % s8.mix_rate, errors)
		_check(s8.data.size() == 3200, "clips: 800 samples @ 8 kHz should become 1600 samples = 3200 bytes @ 16 kHz (got %d)" % s8.data.size(), errors)
	var wav16: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_sine(320, 440.0, 16000, 0.5), 16000)
	var stream16: Variant = svc.call("_make_wav_stream", wav16)
	_check(stream16 is AudioStreamWAV and (stream16 as AudioStreamWAV).data.size() == 640 and int((stream16 as AudioStreamWAV).mix_rate) == 16000, "clips: 16 kHz WAV should pass through as 640 bytes @ 16 kHz", errors)
	_check(svc.call("_make_wav_stream", "not a wav".to_ascii_buffer()) == null, "clips: garbage bytes should yield a null stream", errors)
	_check(svc.call("_make_wav_stream", PackedByteArray()) == null, "clips: empty bytes should yield a null stream", errors)

	if svc.is_connected("speech_segment_captured", on_gate):
		svc.disconnect("speech_segment_captured", on_gate)

	# --- Cleanup ---------------------------------------------------------------
	_free_test_node(svc)
	_free_test_node(mimic)
	_free_test_node(holder)
	_free_test_node(p1)
	_free_test_node(p2)
	_free_test_node(p3)
	_free_test_node(scene_root)
	_free_test_node(gs)
	_free_test_node(vp)
	_free_test_node(nm)


static func _test_resampler_streaming(root: Window, errors: Array[String]) -> void:
	var nm := FakeNetworkManager.new()
	var vp := FakeVoicePool.new()
	var gs := FakeGameSession.new()
	var svc: Node = _make_test_voice_service(root, nm, vp, gs)
	if svc == null:
		errors.append("resampler: could not instantiate %s" % VOICE_SERVICE_SCRIPT)
		nm.free()
		vp.free()
		gs.free()
		return

	# --- 48 kHz, large multi-buffer input: 1 s buffer (48000 frames -> 16000 outputs,
	#     far beyond the old 8192-iteration guard) followed by smaller / odd buffers.
	svc.call("_reset_resampler")
	var all_ok: bool = true
	var concat := PackedFloat32Array()
	var full48k := _make_sine(48000, 300.0, 48000, 0.5)
	var buffers: Array = [full48k, full48k.slice(0, 800), full48k.slice(0, 24000), full48k.slice(0, 1), full48k.slice(0, 48000)]
	for b in buffers:
		var buf: PackedFloat32Array = b
		var res_v: Variant = svc.call("_resample_stream", buf, 48000.0)
		if not (res_v is PackedFloat32Array):
			all_ok = false
			break
		var res48: PackedFloat32Array = res_v
		var rs_pos: float = float(svc.get("_rs_pos"))
		_check(rs_pos >= -1.001 and rs_pos <= 2.001, "resampler: _rs_pos should stay in [-1, ratio-1] after a %d-frame 48 kHz buffer (got %.4f)" % [buf.size(), rs_pos], errors)
		concat.append_array(res48)
	_check(all_ok, "resampler: large 48 kHz buffers must not raise out-of-bounds/script errors (call returned non-array)", errors)
	_check(concat.size() == 40267, "resampler: 48 kHz multi-buffer run should produce 40267 outputs (got %d)" % concat.size(), errors)
	var global_in := PackedFloat32Array()
	for b2 in buffers:
		var buf2: PackedFloat32Array = b2
		global_in.append_array(buf2)
	var expected := PackedFloat32Array()
	var k: int = 0
	while 3 * k < global_in.size() - 1:
		expected.append(global_in[3 * k])
		k += 1
	_check(concat.size() == expected.size(), "resampler: 48 kHz streaming output count %d should match reference %d" % [concat.size(), expected.size()], errors)
	var max_diff: float = 0.0
	for i in mini(concat.size(), expected.size()):
		max_diff = maxf(max_diff, absf(concat[i] - expected[i]))
	_check(max_diff < 0.0001, "resampler: 48 kHz output should equal input[3k] across all buffer boundaries (max diff %.6f)" % max_diff, errors)

	# --- 44.1 kHz fractional ratio across uneven buffers vs the analytic sine ------
	svc.call("_reset_resampler")
	var rate44: float = 44100.0
	var freq: float = 300.0
	var in44 := _make_sine(44100, freq, 44100, 0.5)
	var chunk_sizes: Array[int] = [735, 4410, 17, 12345, 22050, 1, 5432]
	var outs := PackedFloat32Array()
	var off: int = 0
	var ci: int = 0
	var ok44: bool = true
	var ratio44: float = rate44 / 16000.0
	while off < in44.size():
		var take: int = mini(chunk_sizes[ci % chunk_sizes.size()], in44.size() - off)
		ci += 1
		var piece: PackedFloat32Array = in44.slice(off, off + take)
		off += take
		var rv: Variant = svc.call("_resample_stream", piece, rate44)
		if not (rv is PackedFloat32Array):
			ok44 = false
			break
		var rr: PackedFloat32Array = rv
		outs.append_array(rr)
		var rp: float = float(svc.get("_rs_pos"))
		if rp < -1.001 or rp > ratio44 + 0.001:
			ok44 = false
			break
	_check(ok44, "resampler: 44.1 kHz uneven buffers should never fail or leave _rs_pos outside [-1, ratio-1]", errors)
	_check(absf(float(outs.size()) - 16000.0) <= 2.0, "resampler: 1 s @ 44.1 kHz should yield ~16000 samples (got %d)" % outs.size(), errors)
	var max_sine_err: float = 0.0
	var checked: int = 0
	for i in mini(outs.size(), 16000):
		var expected_v: float = 0.5 * sin(TAU * freq * float(i) / 16000.0)
		max_sine_err = maxf(max_sine_err, absf(outs[i] - expected_v))
		checked += 1
	_check(checked >= 15990 and max_sine_err < 0.01, "resampler: 44.1 kHz output should track the 300 Hz sine across buffers (max err %.5f over %d samples)" % [max_sine_err, checked], errors)

	# --- Edge cases: empty buffer, repeated 1-sample buffers, bad mix rate ---------
	svc.call("_reset_resampler")
	var e_v: Variant = svc.call("_resample_stream", PackedFloat32Array(), 48000.0)
	var e_empty: bool = false
	if e_v is PackedFloat32Array:
		var e_arr: PackedFloat32Array = e_v
		e_empty = e_arr.is_empty()
	_check(e_empty, "resampler: empty buffer should return an empty array", errors)
	var one := PackedFloat32Array([0.25])
	var one_ok: bool = true
	for _i in 200:
		var r1: Variant = svc.call("_resample_stream", one, 48000.0)
		if not (r1 is PackedFloat32Array):
			one_ok = false
			break
	_check(one_ok, "resampler: repeated single-sample buffers should stay safe (no out-of-bounds)", errors)
	var b_v: Variant = svc.call("_resample_stream", one, 0.0)
	var b_empty: bool = false
	if b_v is PackedFloat32Array:
		var b_arr: PackedFloat32Array = b_v
		b_empty = b_arr.is_empty()
	_check(b_empty, "resampler: zero mix rate should return empty", errors)

	_free_test_node(svc)
	nm.free()
	vp.free()
	gs.free()

## Walkie-Talkie ON/OFF/equipped gating (VoiceService walkie rules):
##   hear radio  = alive AND has_walkie AND walkie ON (any hotbar slot)
##   transmit    = PTT requested AND alive AND has_walkie AND walkie ON AND walkie equipped
## Also covers the no-context compatibility default (walkie ON + equipped, receive allowed).
static func _test_walkie_gating(root: Window, errors: Array[String]) -> void:
	var nm := FakeNetworkManager.new()
	nm.online = false
	nm.host = false
	nm.local_id = 7
	nm.profile = {"uuid": "walkie-test-uuid", "name": "WalkieTester"}
	var vp := FakeVoicePool.new()
	var gs := FakeGameSession.new()
	root.add_child(nm)
	root.add_child(vp)
	root.add_child(gs)
	var svc: Node = _make_test_voice_service(root, nm, vp, gs)
	if svc == null:
		errors.append("walkie: could not instantiate %s" % VOICE_SERVICE_SCRIPT)
		root.remove_child(nm); nm.free()
		root.remove_child(vp); vp.free()
		root.remove_child(gs); gs.free()
		return
	for m in ["set_walkie_state", "get_walkie_state", "_radio_receive_allowed"]:
		_check(svc.has_method(m), "walkie: VoiceService missing method %s" % m, errors)

	# --- No-context compatibility: receive allowed, walkie defaults ON + equipped ------
	_check(bool(svc.call("_radio_receive_allowed")), "walkie: receive should be allowed before any context is set (compat)", errors)
	var ws0: Dictionary = svc.call("get_walkie_state")
	_check(bool(ws0.get("walkie_on", false)) and bool(ws0.get("walkie_equipped", false)) and not bool(ws0.get("context_set", true)), "walkie: defaults should be ON+equipped with context_set=false before context", errors)
	svc.call("set_walkie_state", false, false)
	_check(bool(svc.call("_radio_receive_allowed")), "walkie: receive compat stays true without a local context", errors)
	svc.call("set_walkie_state", true, true)

	var events: Array[bool] = []
	var on_radio: Callable = func(is_tx: bool) -> void:
		events.append(is_tx)
	svc.connect("radio_state_changed", on_radio)
	var chunk: PackedByteArray = WavUtils.float_to_s16(_make_sine(FRAME_SAMPLES_TEST, 300.0, 16000, 0.4))
	var clip: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_sine(160, 440.0, 16000, 0.3), 16000)
	var scene_root := Node3D.new()
	scene_root.name = "WalkieFakeSceneRoot"
	gs.add_child(scene_root)
	gs.set("current_scene_root", scene_root)
	var p1 := Node3D.new()
	p1.name = "Player_1"
	gs.add_child(p1)
	var p2_w := Node3D.new()
	p2_w.name = "Player_2"
	gs.add_child(p2_w)
	gs.set("player_nodes", {1: p1, 2: p2_w})
	svc.call("reset_voip_stats")
	svc.call("set_local_player_context", 7, Vector3.ZERO, true, true)
	svc.call("set_walkie_state", true, true)
	svc.call("request_radio_transmit", false)
	events.clear()
	_check(bool(svc.call("_radio_receive_allowed")), "walkie: ON + walkie + alive should allow receive", errors)
	var st0: Dictionary = svc.call("get_voip_stats")
	_check(bool(st0.get("walkie_on", false)) and bool(st0.get("walkie_equipped", false)) and bool(st0.get("radio_receive_allowed", false)), "walkie: stats should expose walkie_on/walkie_equipped/radio_receive_allowed", errors)

	# --- OFF + unequipped: hear nothing, transmit nothing, proximity unaffected --------
	svc.call("set_walkie_state", false, false)
	_check(not bool(svc.call("_radio_receive_allowed")), "walkie: OFF should disallow receive", errors)
	svc.call("_handle_voice_delivery_from", 1, 1, chunk)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	svc.call("play_radio_clip", clip, 900)
	svc.call("_handle_voice_delivery_from", 2, 0, chunk)   # proximity unaffected
	var st1: Dictionary = svc.call("get_voip_stats")
	_check(int(st1.get("chunks_received", 0)) - int(st0.get("chunks_received", 0)) == 3, "walkie: OFF should still count received radio frames (got +%d)" % (int(st1.get("chunks_received", 0)) - int(st0.get("chunks_received", 0))), errors)
	_check(int(st1.get("chunks_played_radio", -1)) == int(st0.get("chunks_played_radio", 0)), "walkie: OFF must not play radio frames (%d -> %d)" % [int(st0.get("chunks_played_radio", 0)), int(st1.get("chunks_played_radio", -1))], errors)
	_check(int(st1.get("radio_unheard", 0)) - int(st0.get("radio_unheard", 0)) == 2, "walkie: OFF should count 2 radio_unheard frames (got +%d)" % (int(st1.get("radio_unheard", 0)) - int(st0.get("radio_unheard", 0))), errors)
	_check(int(st1.get("chunks_dropped", 0)) - int(st0.get("chunks_dropped", 0)) == 2, "walkie: OFF radio frames should also count in chunks_dropped (got +%d)" % (int(st1.get("chunks_dropped", 0)) - int(st0.get("chunks_dropped", 0))), errors)
	_check(int(st1.get("radio_clips_gated", 0)) - int(st0.get("radio_clips_gated", 0)) == 1, "walkie: OFF play_radio_clip should be gated once (got +%d)" % (int(st1.get("radio_clips_gated", 0)) - int(st0.get("radio_clips_gated", 0))), errors)
	_check(int(st1.get("chunks_played_prox", 0)) - int(st0.get("chunks_played_prox", 0)) == 1, "walkie: OFF proximity playback should be unaffected (got +%d)" % (int(st1.get("chunks_played_prox", 0)) - int(st0.get("chunks_played_prox", 0))), errors)
	_check(int(st1.get("chunks_audio_pushed", -1)) == 0 and svc.get_node_or_null("RadioClip") == null, "walkie: OFF must not create a RadioClip player or push audio", errors)
	svc.call("request_radio_transmit", true)
	_check(not bool(svc.call("is_radio_transmitting")) and events.is_empty(), "walkie: OFF + PTT requested must not transmit or emit radio_state_changed (events %s)" % str(events), errors)
	svc.call("simulate_capture_16k", _silence_frames(10), false)
	var st2: Dictionary = svc.call("get_voip_stats")
	_check(int(st2.get("radio_chunks_sent", 0)) == 0 and int(st2.get("chunks_sent", 0)) == 0, "walkie: OFF + PTT requested must not queue chunks (radio %d, sent %d)" % [int(st2.get("radio_chunks_sent", -1)), int(st2.get("chunks_sent", -1))], errors)
	_check(bool(st2.get("radio_requested", false)) and not bool(st2.get("radio_transmitting", true)), "walkie: stats should show radio_requested=true, radio_transmitting=false when OFF", errors)
	# Proximity still works while the walkie is OFF: VAD speech goes out on channel 0.
	svc.call("request_radio_transmit", false)
	svc.call("_reset_segmenter")
	svc.call("simulate_capture_16k", _tone_frames(10), false)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	var st3: Dictionary = svc.call("get_voip_stats")
	_check(int(st3.get("prox_chunks_sent", 0)) - int(st2.get("prox_chunks_sent", 0)) == 18 and int(st3.get("radio_chunks_sent", 0)) == 0, "walkie: OFF proximity speech should send 18 prox chunks and 0 radio chunks (got prox +%d radio +%d)" % [int(st3.get("prox_chunks_sent", 0)) - int(st2.get("prox_chunks_sent", 0)), int(st3.get("radio_chunks_sent", 0)) - int(st2.get("radio_chunks_sent", 0))], errors)

	# --- ON + unequipped: hears radio, still cannot transmit --------------------------
	events.clear()
	svc.call("request_radio_transmit", true)   # PTT held while unequipped
	svc.call("set_walkie_state", true, false)
	_check(bool(svc.call("_radio_receive_allowed")), "walkie: ON + unequipped should allow receive", errors)
	_check(not bool(svc.call("is_radio_transmitting")) and events.is_empty(), "walkie: ON + unequipped + PTT must not transmit or emit state (events %s)" % str(events), errors)
	var st4: Dictionary = svc.call("get_voip_stats")
	svc.call("_handle_voice_delivery_from", 1, 1, chunk)
	svc.call("play_radio_clip", clip, 900)
	svc.call("simulate_capture_16k", _silence_frames(10), false)
	var st5: Dictionary = svc.call("get_voip_stats")
	_check(int(st5.get("chunks_played_radio", 0)) - int(st4.get("chunks_played_radio", 0)) == 1 and int(st5.get("radio_unheard", 0)) == int(st4.get("radio_unheard", 0)), "walkie: ON + unequipped should play radio deliveries without unheard (played +%d)" % (int(st5.get("chunks_played_radio", 0)) - int(st4.get("chunks_played_radio", 0))), errors)
	_check(int(st5.get("radio_clips_gated", 0)) == int(st4.get("radio_clips_gated", 0)), "walkie: ON + unequipped play_radio_clip should not be gated", errors)
	_check(int(st5.get("radio_chunks_sent", 0)) == int(st4.get("radio_chunks_sent", 0)) and int(st5.get("chunks_sent", 0)) == int(st4.get("chunks_sent", 0)), "walkie: ON + unequipped + PTT must not send chunks", errors)

	# --- ON + equipped with PTT held: resumes; OFF / unequip stops at once ------------
	svc.call("set_walkie_state", true, true)
	_check(bool(svc.call("is_radio_transmitting")), "walkie: ON + equipped with PTT held should resume transmitting", errors)
	_check(events == [true], "walkie: enabling walkie while PTT held should emit radio_state_changed(true) once (events %s)" % str(events), errors)
	svc.call("request_radio_transmit", true)
	svc.call("set_walkie_state", true, true)
	_check(events == [true], "walkie: repeated request/set_walkie_state must not re-emit radio_state_changed (events %s)" % str(events), errors)
	var st6: Dictionary = svc.call("get_voip_stats")
	svc.call("simulate_capture_16k", _silence_frames(10), false)   # radio is continuous: silence still goes out
	var st7: Dictionary = svc.call("get_voip_stats")
	_check(int(st7.get("radio_chunks_sent", 0)) - int(st6.get("radio_chunks_sent", 0)) == 10 and int(st7.get("chunks_sent", 0)) - int(st6.get("chunks_sent", 0)) == 10, "walkie: transmitting radio should send 10 silence chunks continuously (got radio +%d)" % (int(st7.get("radio_chunks_sent", 0)) - int(st6.get("radio_chunks_sent", 0))), errors)
	svc.call("set_walkie_state", false, true)
	_check(not bool(svc.call("is_radio_transmitting")) and events == [true, false], "walkie: turning OFF while transmitting should stop and emit radio_state_changed(false) once (events %s)" % str(events), errors)
	svc.call("simulate_capture_16k", _silence_frames(10), false)
	var st8: Dictionary = svc.call("get_voip_stats")
	_check(int(st8.get("radio_chunks_sent", 0)) == int(st7.get("radio_chunks_sent", 0)) and int(st8.get("chunks_sent", 0)) == int(st7.get("chunks_sent", 0)), "walkie: OFF while PTT held must stop sending chunks immediately", errors)
	_check(int(st8.get("radio_chunks_purged", -1)) == 10 and int(st8.get("tx_queue", -1)) == 18, "walkie: turning OFF while transmitting should purge 10 queued radio chunks and keep 18 queued proximity chunks (got purged %d, queue %d)" % [int(st8.get("radio_chunks_purged", -1)), int(st8.get("tx_queue", -1))], errors)
	svc.call("set_walkie_state", true, true)
	_check(bool(svc.call("is_radio_transmitting")) and events == [true, false, true], "walkie: turning back ON while PTT held should resume and emit radio_state_changed(true) (events %s)" % str(events), errors)
	svc.call("simulate_capture_16k", _silence_frames(5), false)
	var st9: Dictionary = svc.call("get_voip_stats")
	_check(int(st9.get("radio_chunks_sent", 0)) - int(st8.get("radio_chunks_sent", 0)) == 5, "walkie: resumed PTT should send 5 more radio chunks (got +%d)" % (int(st9.get("radio_chunks_sent", 0)) - int(st8.get("radio_chunks_sent", 0))), errors)
	svc.call("set_walkie_state", true, false)
	_check(not bool(svc.call("is_radio_transmitting")) and events == [true, false, true, false], "walkie: unequipping while transmitting should stop and emit radio_state_changed(false) (events %s)" % str(events), errors)
	svc.call("simulate_capture_16k", _silence_frames(5), false)
	svc.call("set_walkie_state", true, false)
	svc.call("request_radio_transmit", true)
	var st10: Dictionary = svc.call("get_voip_stats")
	_check(int(st10.get("radio_chunks_sent", 0)) == int(st9.get("radio_chunks_sent", 0)) and events == [true, false, true, false], "walkie: unequipped PTT must not send chunks or re-emit state (events %s)" % str(events), errors)
	svc.call("set_walkie_state", true, true)
	_check(bool(svc.call("is_radio_transmitting")) and events == [true, false, true, false, true], "walkie: re-equipping with PTT held should resume transmission (events %s)" % str(events), errors)
	svc.call("request_radio_transmit", false)
	svc.call("request_radio_transmit", false)
	_check(not bool(svc.call("is_radio_transmitting")) and events == [true, false, true, false, true, false], "walkie: releasing PTT should stop and emit once (events %s)" % str(events), errors)
	var st_rel: Dictionary = svc.call("get_voip_stats")
	_check(not bool(st_rel.get("radio_transmitting", true)), "walkie: stats radio_transmitting should be false after releasing PTT", errors)

	# --- Death mid-PTT: stops at once, purges queued radio chunks, gates receive ------
	events.clear()
	svc.call("request_radio_transmit", true)   # ON + equipped + alive -> transmitting
	_check(bool(svc.call("is_radio_transmitting")) and events == [true], "walkie: PTT on ON+equipped should transmit again (events %s)" % str(events), errors)
	svc.call("simulate_capture_16k", _silence_frames(5), false)   # queue 5 radio chunks while transmitting
	var st_dead0: Dictionary = svc.call("get_voip_stats")
	_check(int(st_dead0.get("radio_chunks_sent", -1)) == 20 and int(st_dead0.get("tx_queue", -1)) == 23 and int(st_dead0.get("radio_chunks_purged", -1)) == 15, "walkie: pre-death state should be radio_sent=20, queue=23 (18 prox + 5 radio), purged=15 (got %d/%d/%d)" % [int(st_dead0.get("radio_chunks_sent", -1)), int(st_dead0.get("tx_queue", -1)), int(st_dead0.get("radio_chunks_purged", -1))], errors)
	svc.call("set_local_player_context", 7, Vector3.ZERO, false, true)   # dies while PTT is held
	_check(not bool(svc.call("is_radio_transmitting")) and events == [true, false], "walkie: dying mid-PTT should stop transmitting and emit radio_state_changed(false) once (events %s)" % str(events), errors)
	var st11: Dictionary = svc.call("get_voip_stats")
	_check(int(st11.get("radio_chunks_purged", -1)) == 20 and int(st11.get("tx_queue", -1)) == 18 and bool(st11.get("radio_requested", false)), "walkie: dying mid-PTT should purge 5 queued radio chunks (total 20), keep 18 proximity chunks and keep the request flag (got purged %d, queue %d, requested %s)" % [int(st11.get("radio_chunks_purged", -1)), int(st11.get("tx_queue", -1)), str(st11.get("radio_requested", null))], errors)
	_check(int(st11.get("radio_chunks_sent", -1)) == 20, "walkie: radio_chunks_sent should stay 20 after the death purge (got %d)" % int(st11.get("radio_chunks_sent", -1)), errors)
	_check(not bool(svc.call("_radio_receive_allowed")), "walkie: dead local context should disallow receive", errors)
	svc.call("_handle_voice_delivery_from", 1, 1, chunk)
	svc.call("play_radio_clip", clip, 900)
	svc.call("request_radio_transmit", true)   # dead + PTT: must not transmit or emit
	svc.call("simulate_capture_16k", _silence_frames(5), false)
	var st12: Dictionary = svc.call("get_voip_stats")
	_check(int(st12.get("radio_unheard", 0)) - int(st11.get("radio_unheard", 0)) == 1 and int(st12.get("radio_clips_gated", 0)) - int(st11.get("radio_clips_gated", 0)) == 1, "walkie: dead context should gate radio delivery + play_radio_clip", errors)
	_check(not bool(st12.get("radio_transmitting", true)) and int(st12.get("radio_chunks_sent", 0)) == int(st11.get("radio_chunks_sent", 0)) and events == [true, false], "walkie: dead context must not transmit or emit radio_state_changed while PTT is held (events %s)" % str(events), errors)

	# --- Final tallies (before the scene-leave test) ------------------------------------
	var stf: Dictionary = svc.call("get_voip_stats")
	_check(int(stf.get("radio_unheard", -1)) == 3, "walkie: total radio_unheard should be 3 (got %d)" % int(stf.get("radio_unheard", -1)), errors)
	_check(int(stf.get("radio_clips_gated", -1)) == 2, "walkie: total radio_clips_gated should be 2 (got %d)" % int(stf.get("radio_clips_gated", -1)), errors)
	_check(int(stf.get("chunks_played_radio", -1)) == 1, "walkie: total chunks_played_radio should be 1 (got %d)" % int(stf.get("chunks_played_radio", -1)), errors)
	_check(int(stf.get("chunks_played_prox", -1)) == 1, "walkie: total chunks_played_prox should be 1 (got %d)" % int(stf.get("chunks_played_prox", -1)), errors)
	_check(int(stf.get("chunks_audio_pushed", -1)) == 0, "walkie: headless run must not push audio frames", errors)
	_check(int(stf.get("radio_chunks_purged", -1)) == 20, "walkie: total radio_chunks_purged should be 20 (got %d)" % int(stf.get("radio_chunks_purged", -1)), errors)
	_check(int(stf.get("radio_chunks_sent", -1)) == 20 and int(stf.get("prox_chunks_sent", -1)) == 18, "walkie: total radio/prox chunks sent should be 20/18 (got %d/%d)" % [int(stf.get("radio_chunks_sent", -1)), int(stf.get("prox_chunks_sent", -1))], errors)

	# --- Scene leave while transmitting: stops, purges queues, clears context/receivers --
	svc.call("request_radio_transmit", false)
	svc.call("set_local_player_context", 7, Vector3.ZERO, true, true)   # revive
	svc.call("request_radio_transmit", true)                            # transmitting again (alive, ON, equipped)
	events.clear()
	_check(bool(svc.call("is_radio_transmitting")), "walkie: revived player on ON+equipped should transmit again", errors)
	svc.call("simulate_capture_16k", _silence_frames(3), false)         # 3 radio chunks queued (queue 18 prox + 3 radio = 21)
	var st_sc0: Dictionary = svc.call("get_voip_stats")
	_check(int(st_sc0.get("tx_queue", -1)) == 21, "walkie: scene-leave setup should queue 21 chunks (got %d)" % int(st_sc0.get("tx_queue", -1)), errors)
	gs.set("current_scene_root", null)                                  # gameplay scene unloaded (transition/menu)
	svc.call("_update_scene_state")
	var st_sc1: Dictionary = svc.call("get_voip_stats")
	_check(not bool(svc.call("is_radio_transmitting")) and events == [false], "walkie: leaving the gameplay scene while transmitting should stop and emit radio_state_changed(false) once (events %s)" % str(events), errors)
	_check(int(st_sc1.get("tx_queue", -1)) == 0, "walkie: leaving the gameplay scene should clear the outgoing queue (got %d)" % int(st_sc1.get("tx_queue", -1)), errors)
	_check(int(st_sc1.get("radio_chunks_purged", -1)) == 23, "walkie: leaving the scene should purge the 3 queued radio chunks (total 23, got %d)" % int(st_sc1.get("radio_chunks_purged", -1)), errors)
	_check(int(st_sc1.get("chunks_tx_dropped", -1)) - int(st_sc0.get("chunks_tx_dropped", -1)) == 18, "walkie: leaving the scene should drop the 18 queued proximity chunks via chunks_tx_dropped (got +%d)" % (int(st_sc1.get("chunks_tx_dropped", -1)) - int(st_sc0.get("chunks_tx_dropped", -1))), errors)
	_check(not bool(st_sc1.get("radio_requested", true)) and not bool(st_sc1.get("radio_transmitting", true)), "walkie: scene leave should clear radio_requested/radio_transmitting stats", errors)
	var ws_sc: Dictionary = svc.call("get_walkie_state")
	_check(not bool(ws_sc.get("context_set", true)) and bool(svc.call("_radio_receive_allowed")), "walkie: scene leave should clear the local context (receive falls back to compat true)", errors)
	var rx_prox_left: Dictionary = svc.get("_rx_prox")
	var rx_radio_left: Dictionary = svc.get("_rx_radio")
	_check(rx_prox_left.is_empty() and rx_radio_left.is_empty(), "walkie: scene leave should leave no receivers behind", errors)
	events.clear()
	svc.call("_update_scene_state")
	_check(events.is_empty(), "walkie: repeated _update_scene_state without a scene should not emit again", errors)

	# Restore a live ON+equipped context and confirm gating lifts again.
	gs.set("current_scene_root", scene_root)
	svc.call("set_walkie_state", true, true)
	svc.call("set_local_player_context", 7, Vector3.ZERO, true, true)
	var ws_end: Dictionary = svc.call("get_walkie_state")
	_check(bool(svc.call("_radio_receive_allowed")) and bool(ws_end.get("receive_allowed", false)), "walkie: restored ON + alive context should allow receive again", errors)

	# --- Radio gating follows effective walkie transmit (ON + equipped + PTT) ----------
	var holder := Node3D.new()
	holder.name = "WalkieMimicHolder"
	root.add_child(holder)
	var mimic := FakeMimic.new()
	mimic.name = "WalkieMimic"
	mimic.mimic_hearing_range = 24.0
	mimic.active = true
	mimic.hijacking = true
	holder.add_child(mimic)
	mimic.global_position = Vector3(500, 0, 0)   # far out of earshot: only the hijack path can give live:radio
	mimic.add_to_group("mimics")
	svc.call("request_radio_transmit", true)
	svc.call("set_walkie_state", true, true)
	svc.call("_reset_segmenter")
	svc.call("simulate_capture_16k", _tone_frames(10), false)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	var st_g0: Dictionary = svc.call("get_voip_stats")
	_check(str(st_g0.get("last_gate", "")) == "live:radio" and vp.live_calls.size() == 1, "walkie: ON+equipped PTT + hijacking mimic should gate live:radio (gate %s, live calls %d)" % [str(st_g0.get("last_gate", "")), vp.live_calls.size()], errors)
	var lmeta0: Dictionary = {}
	if vp.live_calls.size() == 1:
		lmeta0 = vp.live_calls[0].get("meta", {})
	_check(vp.live_calls.size() == 1 and bool(lmeta0.get("radio", false)), "walkie: live:radio meta should carry radio=true", errors)
	# Walkie OFF while PTT is still requested: speech is proximity only -> not radio-gated.
	svc.call("set_walkie_state", false, true)
	svc.call("_reset_segmenter")
	var st_g1: Dictionary = svc.call("get_voip_stats")
	svc.call("simulate_capture_16k", _tone_frames(10), false)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	var st_g2: Dictionary = svc.call("get_voip_stats")
	_check(str(st_g2.get("last_gate", "")) == "harvest" and vp.live_calls.size() == 1 and vp.harvest_calls.size() == 2, "walkie: OFF + PTT requested + hijacking mimic must NOT gate live:radio (gate %s, live %d, harvest %d)" % [str(st_g2.get("last_gate", "")), vp.live_calls.size(), vp.harvest_calls.size()], errors)
	_check(int(st_g2.get("radio_chunks_sent", 0)) == int(st_g1.get("radio_chunks_sent", 0)) and int(st_g2.get("prox_chunks_sent", 0)) - int(st_g1.get("prox_chunks_sent", 0)) == 18, "walkie: OFF radio-gating block should still send 18 proximity chunks (got +%d, radio +%d)" % [int(st_g2.get("prox_chunks_sent", 0)) - int(st_g1.get("prox_chunks_sent", 0)), int(st_g2.get("radio_chunks_sent", 0)) - int(st_g1.get("radio_chunks_sent", 0))], errors)
	# ON but unequipped + PTT requested: same (no radio transmit, no live:radio).
	svc.call("set_walkie_state", true, false)
	svc.call("_reset_segmenter")
	svc.call("simulate_capture_16k", _tone_frames(10), false)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	var st_g3: Dictionary = svc.call("get_voip_stats")
	_check(str(st_g3.get("last_gate", "")) == "harvest" and vp.live_calls.size() == 1 and vp.harvest_calls.size() == 3, "walkie: ON+unequipped + PTT requested + hijacking mimic must NOT gate live:radio (gate %s, live %d, harvest %d)" % [str(st_g3.get("last_gate", "")), vp.live_calls.size(), vp.harvest_calls.size()], errors)
	# simulate_capture_16k(as_radio=true) bypasses walkie gating even when OFF + unequipped.
	svc.call("set_walkie_state", false, false)
	svc.call("request_radio_transmit", false)
	svc.call("_reset_segmenter")
	var st_g4: Dictionary = svc.call("get_voip_stats")
	svc.call("simulate_capture_16k", _tone_frames(10), true)
	svc.call("simulate_capture_16k", _silence_frames(25), false)
	var st_g5: Dictionary = svc.call("get_voip_stats")
	_check(str(st_g5.get("last_gate", "")) == "live:radio" and vp.live_calls.size() == 2 and int(st_g5.get("radio_chunks_sent", 0)) - int(st_g4.get("radio_chunks_sent", 0)) == 10, "walkie: simulate as_radio=true must bypass walkie gating (gate %s, live calls %d, radio +%d)" % [str(st_g5.get("last_gate", "")), vp.live_calls.size(), int(st_g5.get("radio_chunks_sent", 0)) - int(st_g4.get("radio_chunks_sent", 0))], errors)
	mimic.remove_from_group("mimics")
	_free_test_node(mimic)
	_free_test_node(holder)

	if svc.is_connected("radio_state_changed", on_radio):
		svc.disconnect("radio_state_changed", on_radio)
	_free_test_node(svc)
	_free_test_node(p1)
	_free_test_node(p2_w)
	_free_test_node(scene_root)
	_free_test_node(gs)
	_free_test_node(vp)
	_free_test_node(nm)


## M6.5 radio/cue wiring: local PTT clicks (walkie_ptt_down/up), radio squelch + owned
## static loop bed, hijack surge + static swell, and cleanup on walkie-off / scene leave /
## disconnect / voice reset. Uses the same fake overrides as the other pipeline tests.
static func _test_radio_audio_cues(root: Window, errors: Array[String]) -> void:
	var nm := FakeNetworkManager.new()
	nm.online = true
	nm.host = false
	nm.local_id = 7
	nm.profile = {"uuid": "cue-test-uuid", "name": "CueTester"}
	var vp := FakeVoicePool.new()
	var gs := FakeGameSession.new()
	root.add_child(nm)
	root.add_child(vp)
	root.add_child(gs)
	var svc: Node = _make_test_voice_service(root, nm, vp, gs)
	if svc == null:
		errors.append("cues: could not instantiate %s" % VOICE_SERVICE_SCRIPT)
		_free_test_node(nm)
		_free_test_node(vp)
		_free_test_node(gs)
		return
	for m in ["get_audio_cue_stats", "reset_audio_cue_stats", "_update_audio_cues"]:
		_check(svc.has_method(m), "cues: VoiceService missing method %s" % m, errors)

	var chunk: PackedByteArray = WavUtils.float_to_s16(_make_sine(FRAME_SAMPLES_TEST, 300.0, 16000, 0.4))
	var clip: PackedByteArray = WavUtils.encode_wav_16k_mono(_make_sine(160, 440.0, 16000, 0.3), 16000)
	var scene_root := Node3D.new()
	scene_root.name = "CueFakeSceneRoot"
	gs.add_child(scene_root)
	gs.set("current_scene_root", scene_root)
	var p1 := Node3D.new()
	p1.name = "Player_1"
	gs.add_child(p1)
	var p2 := Node3D.new()
	p2.name = "Player_2"
	gs.add_child(p2)
	gs.set("player_nodes", {1: p1, 2: p2})
	svc.call("set_local_player_context", 7, Vector3.ZERO, true, true)
	svc.call("set_walkie_state", true, true)
	svc.call("request_radio_transmit", false)
	svc.call("_update_scene_state")
	svc.call("reset_voip_stats")
	svc.call("reset_audio_cue_stats")

	# --- PTT clicks: one down/up per real effective transition ------------------------
	var cs0: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(cs0.get("ptt_down", -1)) == 0 and int(cs0.get("ptt_up", -1)) == 0 and str(cs0.get("last_cue", "x")) == "", "cues: PTT counters should start at zero after reset (got down %d up %d last '%s')" % [int(cs0.get("ptt_down", -1)), int(cs0.get("ptt_up", -1)), str(cs0.get("last_cue", ""))], errors)
	svc.call("request_radio_transmit", true)
	var cs1: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(cs1.get("ptt_down", 0)) == 1 and int(cs1.get("ptt_up", 0)) == 0, "cues: starting PTT should play walkie_ptt_down exactly once (got down %d up %d)" % [int(cs1.get("ptt_down", 0)), int(cs1.get("ptt_up", 0))], errors)
	_check(str(cs1.get("last_cue", "")) == "walkie_ptt_down" and int((cs1.get("cue_counts", {}) as Dictionary).get("walkie_ptt_down", 0)) == 1, "cues: last_cue/cue_counts should record walkie_ptt_down (%s)" % str(cs1.get("cue_counts", {})), errors)
	_check(int(cs1.get("cue_players_alive", 0)) >= 1, "cues: PTT down should spawn a local ArtAudio one-shot player (alive %d)" % int(cs1.get("cue_players_alive", 0)), errors)
	svc.call("request_radio_transmit", true)
	svc.call("request_radio_transmit", true)
	svc.call("set_local_player_context", 7, Vector3.ZERO, true, true)
	var cs1b: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(cs1b.get("ptt_down", 0)) == 1 and int(cs1b.get("ptt_up", 0)) == 0, "cues: re-requesting PTT while held must not repeat walkie_ptt_down (got %d)" % int(cs1b.get("ptt_down", 0)), errors)
	svc.call("request_radio_transmit", false)
	svc.call("request_radio_transmit", false)
	var cs2: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(cs2.get("ptt_down", 0)) == 1 and int(cs2.get("ptt_up", 0)) == 1 and str(cs2.get("last_cue", "")) == "walkie_ptt_up", "cues: releasing PTT should play walkie_ptt_up exactly once (got down %d up %d last '%s')" % [int(cs2.get("ptt_down", 0)), int(cs2.get("ptt_up", 0)), str(cs2.get("last_cue", ""))], errors)
	# Blocked attempts: walkie OFF, unequipped, no walkie, dead -> no cue at all.
	svc.call("set_walkie_state", false, true)
	svc.call("request_radio_transmit", true)   # requested but blocked (walkie OFF)
	svc.call("request_radio_transmit", false)
	svc.call("request_radio_transmit", true)   # held while blocked
	svc.call("set_walkie_state", true, false)  # ON but unequipped: still blocked
	svc.call("set_local_player_context", 7, Vector3.ZERO, true, false)  # no walkie
	svc.call("set_walkie_state", true, true)
	svc.call("set_local_player_context", 7, Vector3.ZERO, false, true)  # dead
	var cs3: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(cs3.get("ptt_down", -1)) == 1 and int(cs3.get("ptt_up", -1)) == 1, "cues: blocked PTT attempts (walkie OFF/unequipped/no walkie/dead) must not play any PTT cue (down %d up %d)" % [int(cs3.get("ptt_down", -1)), int(cs3.get("ptt_up", -1))], errors)
	_check(not bool(svc.call("is_radio_transmitting")), "cues: PTT stays blocked through those states", errors)
	# Unblocking while PTT is still held starts transmission once -> one down cue.
	svc.call("set_local_player_context", 7, Vector3.ZERO, true, true)
	_check(bool(svc.call("is_radio_transmitting")), "cues: restoring alive + walkie while PTT is held should start transmitting", errors)
	var cs4: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(cs4.get("ptt_down", 0)) == 2 and int(cs4.get("ptt_up", 0)) == 1, "cues: unblocking a held PTT should play exactly one walkie_ptt_down (down %d up %d)" % [int(cs4.get("ptt_down", 0)), int(cs4.get("ptt_up", 0))], errors)
	svc.call("set_walkie_state", false, true)   # walkie OFF mid-transmit
	_check(not bool(svc.call("is_radio_transmitting")), "cues: turning the walkie OFF while transmitting stops transmission", errors)
	svc.call("request_radio_transmit", false)
	var cs5: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(cs5.get("ptt_down", 0)) == 2 and int(cs5.get("ptt_up", 0)) == 2, "cues: walkie OFF mid-transmit should play exactly one walkie_ptt_up (down %d up %d)" % [int(cs5.get("ptt_down", 0)), int(cs5.get("ptt_up", 0))], errors)
	svc.call("set_walkie_state", true, true)
	# Remote radio delivery must never play a local PTT cue (and opens the first burst).
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	var cs6: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(cs6.get("ptt_down", 0)) == 2 and int(cs6.get("ptt_up", 0)) == 2, "cues: remote radio chunks must not trigger local PTT cues", errors)

	# --- Radio receive cues: squelch + owned static bed, no stacking -----------------
	var rs1: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs1.get("squelch_start", -1)) == 1 and int(rs1.get("squelch_end", -1)) == 0 and bool(rs1.get("radio_traffic_active", false)), "cues: first radio chunk after idle should open a burst with one squelch (start %d end %d active %s)" % [int(rs1.get("squelch_start", -1)), int(rs1.get("squelch_end", -1)), str(rs1.get("radio_traffic_active", false))], errors)
	_check(bool(rs1.get("static_active", false)) and int(rs1.get("static_players_alive", -1)) == 1 and int(rs1.get("static_starts", -1)) == 1, "cues: first radio chunk should start exactly one static bed (active %s players %d starts %d)" % [str(rs1.get("static_active", false)), int(rs1.get("static_players_alive", -1)), int(rs1.get("static_starts", -1))], errors)
	_check(is_equal_approx(float(rs1.get("static_volume_db", 0.0)), -20.0) and is_equal_approx(float(rs1.get("static_target_db", 0.0)), -20.0), "cues: static bed should sit at the quiet -20 dB bed level (got %.1f, target %.1f)" % [float(rs1.get("static_volume_db", 0.0)), float(rs1.get("static_target_db", 0.0))], errors)
	var static_node: AudioStreamPlayer = svc.get_node_or_null("RadioStaticBed") as AudioStreamPlayer
	_check(static_node != null and static_node.is_inside_tree() and static_node.stream != null, "cues: owned RadioStaticBed player should exist with a looping stream", errors)
	if static_node != null:
		_check(static_node.bus == StringName(ArtAudio.resolve_bus("radio_static_loop", "")), "cues: static bed should be routed like ArtAudio radio_* (%s, got %s)" % [ArtAudio.resolve_bus("radio_static_loop", ""), str(static_node.bus)], errors)
	_check(str(rs1.get("last_cue", "")) == "radio_squelch" and int((rs1.get("cue_counts", {}) as Dictionary).get("radio_squelch", 0)) == 1, "cues: radio_squelch should be recorded for the burst start (counts %s)" % str(rs1.get("cue_counts", {})), errors)
	var st_cue0: Dictionary = svc.call("get_voip_stats")
	_check(int(st_cue0.get("chunks_played_radio", -1)) == 1 and not st_cue0.has("ptt_down") and not st_cue0.has("hijack_surge"), "cues: radio delivery still counts chunks_played_radio and get_voip_stats keys stay VOIP-only", errors)
	# More chunks in the same burst: no extra squelch, no extra/stacked loop.
	for _i in 5:
		svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	var rs2: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs2.get("squelch_start", 0)) == 1 and int(rs2.get("squelch_end", 0)) == 0 and int(rs2.get("static_starts", 0)) == 1 and int(rs2.get("static_players_alive", -1)) == 1, "cues: more chunks in one burst must not repeat squelch or stack static loops (start %d starts %d players %d)" % [int(rs2.get("squelch_start", 0)), int(rs2.get("static_starts", 0)), int(rs2.get("static_players_alive", -1))], errors)
	# Idle: 0.5 s is not enough; another chunk resets it; then +0.5 +0.3 ends the burst.
	svc.call("_update_audio_cues", 0.5)
	var rs3: Dictionary = svc.call("get_audio_cue_stats")
	_check(bool(rs3.get("radio_traffic_active", false)) and int(rs3.get("squelch_end", 0)) == 0, "cues: radio traffic should survive a 0.5 s gap (< 0.75 s idle timeout)", errors)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	svc.call("_update_audio_cues", 0.5)
	svc.call("_update_audio_cues", 0.3)
	var rs4: Dictionary = svc.call("get_audio_cue_stats")
	_check(not bool(rs4.get("radio_traffic_active", true)) and not bool(rs4.get("static_active", true)) and int(rs4.get("static_players_alive", -1)) == 0, "cues: idle timeout should end traffic and stop/free the static bed (active %s static %s players %d)" % [str(rs4.get("radio_traffic_active", true)), str(rs4.get("static_active", true)), int(rs4.get("static_players_alive", -1))], errors)
	_check(int(rs4.get("squelch_end", -1)) == 1 and int(rs4.get("static_stops", -1)) == 1 and str(rs4.get("last_cue", "")) == "radio_squelch" and svc.get_node_or_null("RadioStaticBed") == null, "cues: radio end should play one quiet end squelch and remove the static player (end %d stops %d node %s)" % [int(rs4.get("squelch_end", -1)), int(rs4.get("static_stops", -1)), str(svc.get_node_or_null("RadioStaticBed"))], errors)
	# Next chunk after idle -> new burst with a fresh loop.
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	var rs5: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs5.get("squelch_start", 0)) == 2 and int(rs5.get("static_starts", 0)) == 2 and bool(rs5.get("static_active", false)) and int(rs5.get("static_players_alive", -1)) == 1, "cues: traffic after idle should open a new burst once (start %d starts %d players %d)" % [int(rs5.get("squelch_start", 0)), int(rs5.get("static_starts", 0)), int(rs5.get("static_players_alive", -1))], errors)
	# A radio clip inside the active burst shares it (no extra squelch/loop).
	svc.call("play_radio_clip", clip, 900)
	var rs6: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs6.get("squelch_start", 0)) == 2 and int(rs6.get("static_starts", 0)) == 2 and int(rs6.get("static_players_alive", -1)) == 1, "cues: play_radio_clip during active traffic must not restart squelch/static (start %d starts %d players %d)" % [int(rs6.get("squelch_start", 0)), int(rs6.get("static_starts", 0)), int(rs6.get("static_players_alive", -1))], errors)
	_check(svc.get_node_or_null("RadioClip") == null, "cues: headless play_radio_clip still creates no RadioClip player", errors)
	# Idle out, then a clip alone opens the next burst.
	svc.call("_update_audio_cues", 1.0)
	svc.call("play_radio_clip", clip, 900)
	var rs7: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs7.get("squelch_start", 0)) == 3 and int(rs7.get("static_starts", 0)) == 3 and int(rs7.get("squelch_end", 0)) == 2 and bool(rs7.get("static_active", false)), "cues: a radio clip after idle should open a burst (start %d end %d starts %d)" % [int(rs7.get("squelch_start", 0)), int(rs7.get("squelch_end", 0)), int(rs7.get("static_starts", 0))], errors)
	# Walkie OFF: static stops/frees at once, no radio cues while OFF, gating unchanged.
	var unheard_before: int = int((svc.call("get_voip_stats") as Dictionary).get("radio_unheard", 0))
	var gated_before: int = int((svc.call("get_voip_stats") as Dictionary).get("radio_clips_gated", 0))
	var played_before_off: int = int((svc.call("get_voip_stats") as Dictionary).get("chunks_played_radio", 0))
	svc.call("set_walkie_state", false, true)
	var rs8: Dictionary = svc.call("get_audio_cue_stats")
	_check(not bool(rs8.get("static_active", true)) and int(rs8.get("static_players_alive", -1)) == 0 and not bool(rs8.get("radio_traffic_active", true)) and int(rs8.get("static_stops", -1)) == 3, "cues: walkie OFF should stop/free the static bed and clear traffic (active %s players %d stops %d)" % [str(rs8.get("static_active", true)), int(rs8.get("static_players_alive", -1)), int(rs8.get("static_stops", -1))], errors)
	_check(int(rs8.get("squelch_end", -1)) == 2, "cues: walkie OFF should not play an end squelch (end %d)" % int(rs8.get("squelch_end", -1)), errors)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	svc.call("play_radio_clip", clip, 900)
	var rs9: Dictionary = svc.call("get_audio_cue_stats")
	var st_off: Dictionary = svc.call("get_voip_stats")
	_check(int(rs9.get("squelch_start", 0)) == 3 and int(rs9.get("static_starts", 0)) == 3 and not bool(rs9.get("static_active", true)) and int(rs9.get("static_players_alive", -1)) == 0, "cues: walkie OFF radio traffic/clips must not play squelch or static (start %d starts %d)" % [int(rs9.get("squelch_start", 0)), int(rs9.get("static_starts", 0))], errors)
	_check(int(st_off.get("radio_unheard", 0)) == unheard_before + 1 and int(st_off.get("radio_clips_gated", 0)) == gated_before + 1 and int(st_off.get("chunks_played_radio", 0)) == played_before_off, "cues: walkie OFF gating unchanged (unheard +%d, clips gated +%d, played delta %d)" % [int(st_off.get("radio_unheard", 0)) - unheard_before, int(st_off.get("radio_clips_gated", 0)) - gated_before, int(st_off.get("chunks_played_radio", 0)) - played_before_off], errors)
	# Walkie ON again: traffic cues work again.
	svc.call("set_walkie_state", true, true)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	var rs10: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs10.get("squelch_start", 0)) == 4 and int(rs10.get("static_starts", 0)) == 4 and bool(rs10.get("static_active", false)) and int(rs10.get("static_players_alive", -1)) == 1, "cues: walkie ON again should resume squelch + static bed (start %d starts %d players %d)" % [int(rs10.get("squelch_start", 0)), int(rs10.get("static_starts", 0)), int(rs10.get("static_players_alive", -1))], errors)
	# Scene leave: cleanup frees the static loop and clears flags; works in the next scene.
	svc.call("request_radio_transmit", true)   # transmitting + traffic -> leave should also play ptt_up
	var rs11_pre: Dictionary = svc.call("get_audio_cue_stats")
	gs.set("current_scene_root", null)
	svc.call("_update_scene_state")
	var rs11: Dictionary = svc.call("get_audio_cue_stats")
	_check(not bool(rs11.get("static_active", true)) and int(rs11.get("static_players_alive", -1)) == 0 and not bool(rs11.get("radio_traffic_active", true)) and svc.get_node_or_null("RadioStaticBed") == null, "cues: scene leave should stop/free the static bed and clear traffic flags (active %s players %d)" % [str(rs11.get("static_active", true)), int(rs11.get("static_players_alive", -1))], errors)
	_check(int(rs11.get("ptt_up", 0)) == int(rs11_pre.get("ptt_up", 0)) + 1 and int(rs11.get("static_stops", -1)) == 4 and not bool(svc.call("is_radio_transmitting")), "cues: scene leave while transmitting should play one walkie_ptt_up and stop transmitting (up %d -> %d, stops %d)" % [int(rs11_pre.get("ptt_up", 0)), int(rs11.get("ptt_up", 0)), int(rs11.get("static_stops", -1))], errors)
	gs.set("current_scene_root", scene_root)
	svc.call("set_local_player_context", 7, Vector3.ZERO, true, true)
	svc.call("set_walkie_state", true, true)
	svc.call("_update_scene_state")
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	svc.call("_update_audio_cues", 0.0)
	var rs12: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs12.get("squelch_start", 0)) == 5 and int(rs12.get("static_starts", 0)) == 5 and bool(rs12.get("static_active", false)) and int(rs12.get("static_players_alive", -1)) == 1, "cues: radio cues should work again after re-entering a scene (start %d starts %d)" % [int(rs12.get("squelch_start", 0)), int(rs12.get("static_starts", 0))], errors)
	# Disconnect transition (online -> offline) clears the bed/flags.
	svc.call("_update_audio_cues", 0.0)
	nm.online = false
	svc.call("_update_audio_cues", 0.0)
	var rs13: Dictionary = svc.call("get_audio_cue_stats")
	_check(not bool(rs13.get("static_active", true)) and int(rs13.get("static_players_alive", -1)) == 0 and not bool(rs13.get("radio_traffic_active", true)) and int(rs13.get("static_stops", -1)) == 5, "cues: disconnect (online -> offline) should stop/free the static bed and clear flags (active %s players %d stops %d)" % [str(rs13.get("static_active", true)), int(rs13.get("static_players_alive", -1)), int(rs13.get("static_stops", -1))], errors)
	nm.online = true
	svc.call("_update_audio_cues", 0.0)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	var rs14: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs14.get("squelch_start", 0)) == 6 and int(rs14.get("static_starts", 0)) == 6 and bool(rs14.get("static_active", false)), "cues: radio cues should work again after reconnect (start %d starts %d)" % [int(rs14.get("squelch_start", 0)), int(rs14.get("static_starts", 0))], errors)
	# Voice reset (reset_voip_stats) also frees the static bed and clears flags.
	svc.call("reset_voip_stats")
	var rs15: Dictionary = svc.call("get_audio_cue_stats")
	_check(not bool(rs15.get("static_active", true)) and int(rs15.get("static_players_alive", -1)) == 0 and not bool(rs15.get("radio_traffic_active", true)) and int(rs15.get("static_stops", -1)) == 6, "cues: reset_voip_stats should stop/free the static bed and clear flags (active %s players %d stops %d)" % [str(rs15.get("static_active", true)), int(rs15.get("static_players_alive", -1)), int(rs15.get("static_stops", -1))], errors)
	svc.call("_update_audio_cues", 0.0)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	var rs16: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(rs16.get("squelch_start", 0)) == 7 and int(rs16.get("static_starts", 0)) == 7 and bool(rs16.get("static_active", false)), "cues: radio cues should work again after voice reset (start %d starts %d)" % [int(rs16.get("squelch_start", 0)), int(rs16.get("static_starts", 0))], errors)

	# --- Hijack surge: once per hijack start, only while the walkie can hear radio ---
	svc.call("reset_voip_stats")
	svc.call("reset_audio_cue_stats")
	nm.online = true
	svc.call("_update_audio_cues", 0.0)
	var holder := Node3D.new()
	holder.name = "CueMimicHolder"
	root.add_child(holder)
	var mimic := FakeMimic.new()
	mimic.name = "CueMimic"
	mimic.mimic_hearing_range = 24.0
	mimic.active = true
	mimic.hijacking = false
	holder.add_child(mimic)
	mimic.add_to_group("mimics")
	svc.call("_update_audio_cues", 0.0)
	var hc0: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(hc0.get("hijack_surge", -1)) == 0 and not bool(hc0.get("hijack_active", true)), "cues: no surge before a hijack starts (surge %d active %s)" % [int(hc0.get("hijack_surge", -1)), str(hc0.get("hijack_active", true))], errors)
	mimic.hijacking = true
	svc.call("_update_audio_cues", 0.0)
	var hc1: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(hc1.get("hijack_surge", 0)) == 1 and bool(hc1.get("hijack_active", false)) and str(hc1.get("last_cue", "")) == "radio_hijack_surge", "cues: hijack start while walkie ON should play radio_hijack_surge once (surge %d last '%s')" % [int(hc1.get("hijack_surge", 0)), str(hc1.get("last_cue", ""))], errors)
	_check(is_equal_approx(float(hc1.get("static_target_db", 0.0)), -12.0), "cues: hijack should set the static swell target to -12 dB (got %.1f)" % float(hc1.get("static_target_db", 0.0)), errors)
	for _i in 5:
		svc.call("_update_audio_cues", 0.0)
	_check(int((svc.call("get_audio_cue_stats") as Dictionary).get("hijack_surge", 0)) == 1, "cues: hijack must not retrigger radio_hijack_surge every frame (got %d)" % int((svc.call("get_audio_cue_stats") as Dictionary).get("hijack_surge", 0)), errors)
	# Traffic during hijack: bed starts swelled; more lines/chunks keep one surge + one loop.
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	svc.call("play_radio_clip", clip, 900)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	svc.call("_update_audio_cues", 0.0)
	var hc2: Dictionary = svc.call("get_audio_cue_stats")
	_check(bool(hc2.get("static_active", false)) and int(hc2.get("static_players_alive", -1)) == 1 and is_equal_approx(float(hc2.get("static_volume_db", 0.0)), -12.0) and int(hc2.get("hijack_surge", 0)) == 1, "cues: hijack static bed should swell to -12 dB with one surge/loop (active %s vol %.1f surge %d)" % [str(hc2.get("static_active", false)), float(hc2.get("static_volume_db", 0.0)), int(hc2.get("hijack_surge", 0))], errors)
	# Hijack ends: bed returns to the quiet -20 dB level, no extra surge.
	mimic.hijacking = false
	svc.call("_update_audio_cues", 0.0)
	var hc3: Dictionary = svc.call("get_audio_cue_stats")
	_check(not bool(hc3.get("hijack_active", true)) and is_equal_approx(float(hc3.get("static_volume_db", -99.0)), -20.0) and int(hc3.get("hijack_surge", 0)) == 1, "cues: hijack end should drop the static bed back to -20 dB without a new surge (active %s vol %.1f surge %d)" % [str(hc3.get("hijack_active", true)), float(hc3.get("static_volume_db", -99.0)), int(hc3.get("hijack_surge", 0))], errors)
	# A second hijack start surges again once.
	mimic.hijacking = true
	svc.call("_update_audio_cues", 0.0)
	svc.call("_update_audio_cues", 0.0)
	var hc4: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(hc4.get("hijack_surge", 0)) == 2 and is_equal_approx(float(hc4.get("static_volume_db", 0.0)), -12.0), "cues: a new hijack start should surge once more and swell the bed (surge %d vol %.1f)" % [int(hc4.get("hijack_surge", 0)), float(hc4.get("static_volume_db", 0.0))], errors)
	# Walkie OFF during the hijack: no surge cue, bed stops; toggling ON mid-hijack does not re-surge.
	svc.call("set_walkie_state", false, true)
	svc.call("_update_audio_cues", 0.0)
	var hc5: Dictionary = svc.call("get_audio_cue_stats")
	_check(not bool(hc5.get("static_active", true)) and int(hc5.get("static_players_alive", -1)) == 0 and int(hc5.get("hijack_surge", 0)) == 2, "cues: walkie OFF during hijack should stop the static bed without playing a surge (surge %d active %s)" % [int(hc5.get("hijack_surge", 0)), str(hc5.get("static_active", true))], errors)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)   # unheard while OFF
	svc.call("set_walkie_state", true, true)
	svc.call("_update_audio_cues", 0.0)
	svc.call("_update_audio_cues", 0.0)
	_check(int((svc.call("get_audio_cue_stats") as Dictionary).get("hijack_surge", 0)) == 2, "cues: re-enabling the walkie mid-hijack must not replay radio_hijack_surge (surge %d)" % int((svc.call("get_audio_cue_stats") as Dictionary).get("hijack_surge", 0)), errors)
	svc.call("_handle_voice_delivery_from", 2, 1, chunk)
	var hc6: Dictionary = svc.call("get_audio_cue_stats")
	_check(bool(hc6.get("static_active", false)) and is_equal_approx(float(hc6.get("static_volume_db", 0.0)), -12.0), "cues: traffic after walkie ON mid-hijack starts at the swelled bed volume (vol %.1f)" % float(hc6.get("static_volume_db", 0.0)), errors)
	# Hijack start while walkie OFF: no surge; fresh hijack later (walkie ON) surges once.
	mimic.hijacking = false
	svc.call("_update_audio_cues", 0.0)
	svc.call("set_walkie_state", false, true)
	svc.call("_update_audio_cues", 0.0)
	mimic.hijacking = true
	svc.call("_update_audio_cues", 0.0)
	var hc7: Dictionary = svc.call("get_audio_cue_stats")
	_check(bool(hc7.get("hijack_active", false)) and int(hc7.get("hijack_surge", 0)) == 2, "cues: hijack start while walkie OFF must not play radio_hijack_surge (active %s surge %d)" % [str(hc7.get("hijack_active", false)), int(hc7.get("hijack_surge", 0))], errors)
	svc.call("set_walkie_state", true, true)
	svc.call("_update_audio_cues", 0.0)
	_check(int((svc.call("get_audio_cue_stats") as Dictionary).get("hijack_surge", 0)) == 2, "cues: turning the walkie ON mid-hijack still does not surge (surge %d)" % int((svc.call("get_audio_cue_stats") as Dictionary).get("hijack_surge", 0)), errors)
	# Inactive (dead) Mimic is ignored: an inactive hijacking mimic never surges.
	mimic.hijacking = false
	svc.call("_update_audio_cues", 0.0)
	mimic.active = false
	mimic.hijacking = true
	svc.call("_update_audio_cues", 0.0)
	var hc8: Dictionary = svc.call("get_audio_cue_stats")
	_check(not bool(hc8.get("hijack_active", true)) and int(hc8.get("hijack_surge", 0)) == 2, "cues: an inactive hijacking mimic must be ignored (active %s surge %d)" % [str(hc8.get("hijack_active", true)), int(hc8.get("hijack_surge", 0))], errors)
	mimic.active = true
	svc.call("_update_audio_cues", 0.0)
	svc.call("_update_audio_cues", 0.0)
	var hc9: Dictionary = svc.call("get_audio_cue_stats")
	_check(int(hc9.get("hijack_surge", 0)) == 3 and bool(hc9.get("hijack_active", false)), "cues: active hijack after an ignored inactive mimic should surge once (surge %d active %s)" % [int(hc9.get("hijack_surge", 0)), str(hc9.get("hijack_active", false))], errors)
	var st_fin: Dictionary = svc.call("get_voip_stats")
	_check(not st_fin.has("ptt_down") and not st_fin.has("hijack_surge") and st_fin.has("radio_chunks_purged") and st_fin.has("chunks_played_radio"), "cues: get_voip_stats key set stays VOIP-only (cue stats live in get_audio_cue_stats)", errors)

	mimic.remove_from_group("mimics")
	_free_test_node(mimic)
	_free_test_node(holder)
	svc.call("request_radio_transmit", false)
	svc.call("set_walkie_state", false, false)
	svc.call("reset_voip_stats")
	_free_test_node(svc)
	_free_test_node(p1)
	_free_test_node(p2)
	_free_test_node(scene_root)
	_free_test_node(gs)
	_free_test_node(vp)
	_free_test_node(nm)


# ===========================================================================
# Private Tailscale/tailnet host config (friend-only launcher user args)
# ===========================================================================

## Tailnet host override parsing/getters/test hook. Uses only placeholder addresses
## (100.64.1.2 / host.example.ts.net); nothing is persisted or networked.
static func run_tailnet_tests(nm: Node) -> Array[String]:
	var errors: Array[String] = []
	if nm == null or not nm.has_method("get_tailnet_host"):
		return errors
	if bool(nm.call("is_online")):
		errors.append("tailnet: skipped because NetworkManager is already online")
		return errors
	for m in ["get_tailnet_host", "get_tailnet_port", "get_tailnet_address", "is_tailnet_configured", "set_tailnet_for_tests", "parse_tailnet_args"]:
		_check(nm.has_method(m), "tailnet: NetworkManager missing method %s" % m, errors)
	if not errors.is_empty():
		return errors

	# --- parse_tailnet_args: defaults / inline & space-separated / validation ---------
	var empty: Dictionary = nm.call("parse_tailnet_args", PackedStringArray())
	_check(empty.size() == 2 and str(empty.get("host", "x")) == "" and int(empty.get("port", -1)) == 8910, "tailnet: empty args -> {host:'', port:8910} (got %s)" % str(empty), errors)
	var inline: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=100.64.1.2"]))
	_check(str(inline.get("host", "")) == "100.64.1.2" and int(inline.get("port", -1)) == 8910, "tailnet: --tailnet-host=100.64.1.2 -> host set, default port 8910 (got %s)" % str(inline), errors)
	var dns: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=host.example.ts.net"]))
	_check(str(dns.get("host", "")) == "host.example.ts.net" and int(dns.get("port", -1)) == 8910, "tailnet: MagicDNS hostname accepted (got %s)" % str(dns), errors)
	var spaced: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host", "100.64.1.2", "--tailnet-port", "9100"]))
	_check(str(spaced.get("host", "")) == "100.64.1.2" and int(spaced.get("port", -1)) == 9100, "tailnet: space-separated --tailnet-host <host> / --tailnet-port <port> (got %s)" % str(spaced), errors)
	var mixed: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-port=9200", "--other=1", "--tailnet-host", "host.example.ts.net"]))
	_check(str(mixed.get("host", "")) == "host.example.ts.net" and int(mixed.get("port", -1)) == 9200, "tailnet: mixed inline/space flags with unknown args ignored (got %s)" % str(mixed), errors)
	var custom_port: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=100.64.1.2", "--tailnet-port=9123"]))
	_check(str(custom_port.get("host", "")) == "100.64.1.2" and int(custom_port.get("port", -1)) == 9123, "tailnet: custom port parsed (got %s)" % str(custom_port), errors)
	# Port validation: 1..65535 accepted, everything else -> 8910.
	var port_cases: Dictionary = {
		"1": 1, "65535": 65535, "0": 8910, "65536": 8910, "-1": 8910, "abc": 8910, "12.5": 8910, "": 8910, " 9000 ": 9000, "999999": 8910,
	}
	for raw_port in port_cases.keys():
		var pr: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=100.64.1.2", "--tailnet-port=%s" % str(raw_port)]))
		_check(int(pr.get("port", -1)) == int(port_cases[raw_port]), "tailnet: --tailnet-port=%s -> %d (got %d)" % [str(raw_port), int(port_cases[raw_port]), int(pr.get("port", -1))], errors)
	# Host validation: invalid/empty -> no host (port still parsed/default).
	var host_cases: Dictionary = {
		"": "", "   ": "", "bad host": "", "100.64.1.2/24": "", "host\\name": "", "host\tname": "", "user@host": "",
		"host?x=1": "", "--tailnet-host=nested": "",
	}
	for raw_host in host_cases.keys():
		var hr: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=%s" % str(raw_host)]))
		_check(str(hr.get("host", "x")) == str(host_cases[raw_host]), "tailnet: invalid host '%s' -> '' (got '%s')" % [str(raw_host), str(hr.get("host", "x"))], errors)
	var too_long: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=%s" % ("a".repeat(129))]))
	_check(str(too_long.get("host", "x")) == "", "tailnet: 129-char host rejected", errors)
	var max_len: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=%s" % ("a".repeat(128))]))
	_check(str(max_len.get("host", "")) == "a".repeat(128), "tailnet: 128-char host accepted", errors)
	var dotted: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=host.example.ts.net."]))
	_check(str(dotted.get("host", "")) == "host.example.ts.net", "tailnet: trailing dot stripped (got '%s')" % str(dotted.get("host", "")), errors)
	var padded: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=  100.64.1.2  "]))
	_check(str(padded.get("host", "")) == "100.64.1.2", "tailnet: surrounding spaces trimmed before validation (got '%s')" % str(padded.get("host", "")), errors)
	# Missing values: flag without a value clears host / resets port (last wins).
	var miss_host: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host"]))
	_check(str(miss_host.get("host", "x")) == "" and int(miss_host.get("port", -1)) == 8910, "tailnet: missing --tailnet-host value -> host '' (got %s)" % str(miss_host), errors)
	var miss_pair: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host", "--tailnet-port=9000"]))
	_check(str(miss_pair.get("host", "x")) == "" and int(miss_pair.get("port", -1)) == 9000, "tailnet: --tailnet-host followed by a flag has no value; port still parsed (got %s)" % str(miss_pair), errors)
	var miss_port: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=100.64.1.2", "--tailnet-port"]))
	_check(str(miss_port.get("host", "")) == "100.64.1.2" and int(miss_port.get("port", -1)) == 8910, "tailnet: missing --tailnet-port value -> default 8910 (got %s)" % str(miss_port), errors)
	# Duplicates: last occurrence wins (valid or invalid).
	var dup_host: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=100.64.1.1", "--tailnet-host=host.example.ts.net"]))
	_check(str(dup_host.get("host", "")) == "host.example.ts.net", "tailnet: duplicate host flags last wins (got %s)" % str(dup_host), errors)
	var dup_host_invalid: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=100.64.1.1", "--tailnet-host=bad/host"]))
	_check(str(dup_host_invalid.get("host", "x")) == "", "tailnet: a later invalid host clears the earlier valid one (got %s)" % str(dup_host_invalid), errors)
	var dup_port: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-port=9000", "--tailnet-port=9200"]))
	_check(int(dup_port.get("port", -1)) == 9200, "tailnet: duplicate port flags last wins (got %s)" % str(dup_port), errors)
	var dup_port_invalid: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-port=9000", "--tailnet-port=99999"]))
	_check(int(dup_port_invalid.get("port", -1)) == 8910, "tailnet: a later invalid port resets to default 8910 (got %s)" % str(dup_port_invalid), errors)
	var dup_space: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--tailnet-host=100.64.1.1", "--tailnet-host", "100.64.1.2", "--tailnet-port", "9100", "--tailnet-port=9300"]))
	_check(str(dup_space.get("host", "")) == "100.64.1.2" and int(dup_space.get("port", -1)) == 9300, "tailnet: duplicates across inline/space forms last wins (got %s)" % str(dup_space), errors)
	var unknown_only: Dictionary = nm.call("parse_tailnet_args", PackedStringArray(["--seed=42", "positional", "--tailnet=1"]))
	_check(str(unknown_only.get("host", "x")) == "" and int(unknown_only.get("port", -1)) == 8910, "tailnet: unrelated args are ignored (got %s)" % str(unknown_only), errors)

	# --- Getters + test hook -----------------------------------------------------------
	nm.call("set_tailnet_for_tests", "")
	_check(str(nm.call("get_tailnet_host")) == "" and int(nm.call("get_tailnet_port")) == 8910 and str(nm.call("get_tailnet_address")) == "" and not bool(nm.call("is_tailnet_configured")), "tailnet: no args / cleared hook -> unconfigured defaults (host '', port 8910, address '')", errors)
	nm.call("set_tailnet_for_tests", "100.64.1.2", 9000)
	_check(str(nm.call("get_tailnet_host")) == "100.64.1.2" and int(nm.call("get_tailnet_port")) == 9000 and str(nm.call("get_tailnet_address")) == "100.64.1.2:9000" and bool(nm.call("is_tailnet_configured")), "tailnet: hook sets IPv4 host + custom port and formats host:port", errors)
	nm.call("set_tailnet_for_tests", "host.example.ts.net", 8910)
	_check(str(nm.call("get_tailnet_host")) == "host.example.ts.net" and int(nm.call("get_tailnet_port")) == 8910 and str(nm.call("get_tailnet_address")) == "host.example.ts.net:8910" and bool(nm.call("is_tailnet_configured")), "tailnet: MagicDNS host formatting host:port", errors)
	nm.call("set_tailnet_for_tests", "100.64.1.2")
	_check(int(nm.call("get_tailnet_port")) == 8910 and str(nm.call("get_tailnet_address")) == "100.64.1.2:8910", "tailnet: hook default port is 8910", errors)
	nm.call("set_tailnet_for_tests", "100.64.1.2", 0)
	_check(int(nm.call("get_tailnet_port")) == 8910 and str(nm.call("get_tailnet_address")) == "100.64.1.2:8910", "tailnet: hook invalid port falls back to 8910", errors)
	nm.call("set_tailnet_for_tests", "bad host", 9000)
	_check(str(nm.call("get_tailnet_host")) == "" and str(nm.call("get_tailnet_address")) == "" and not bool(nm.call("is_tailnet_configured")), "tailnet: hook invalid host clears the config", errors)
	nm.call("set_tailnet_for_tests", "host.example.ts.net.", 9000)
	_check(str(nm.call("get_tailnet_host")) == "host.example.ts.net" and str(nm.call("get_tailnet_address")) == "host.example.ts.net:9000", "tailnet: hook strips a trailing dot", errors)
	nm.call("set_tailnet_for_tests", "")
	_check(str(nm.call("get_tailnet_host")) == "" and int(nm.call("get_tailnet_port")) == 8910 and not bool(nm.call("is_tailnet_configured")), "tailnet: empty hook host clears (reset)", errors)
	# UPnP status contract untouched by tailnet config.
	nm.call("set_tailnet_for_tests", "100.64.1.2", 9123)
	var upnp_st: Dictionary = nm.call("get_upnp_status")
	_check(upnp_st.size() == 12 and str(upnp_st.get("state", "")) == "idle" and not upnp_st.has("tailnet_host") and not upnp_st.has("tailnet_address"), "tailnet: get_upnp_status() keeps its 12-key shape and is unaffected", errors)
	_check(not str(nm.call("get_profile")).to_lower().contains("tailnet"), "tailnet: host override is not stored in the profile", errors)
	_check(not OS.get_cmdline_user_args().has("--tailnet-host") or str(nm.call("get_tailnet_host")) != "100.64.1.2", "tailnet: override comes only from user args/hook, never tracked data", errors)
	nm.call("set_tailnet_for_tests", "")
	_check(not bool(nm.call("is_tailnet_configured")), "tailnet: test cleanup resets the override", errors)
	return errors


# ===========================================================================
# M6.5+ Automatic UPnP/NAT-PMP port mapping when hosting (fake mapper tests)
# ===========================================================================

static func _upnp_public_result(ip: String, gateway: String = "Test Router") -> Dictionary:
	return {"ok": true, "mapped": true, "external_ip": ip, "gateway": gateway, "error": "", "code": 0, "result_name": "SUCCESS", "cgnat": false}


static func _upnp_fail_result(result_name: String, code: int, error_text: String, mapped: bool = false, external_ip: String = "", gateway: String = "Test Router", cgnat_flag: bool = false) -> Dictionary:
	return {"ok": false, "mapped": mapped, "external_ip": external_ip, "gateway": gateway, "error": error_text, "code": code, "result_name": result_name, "cgnat": cgnat_flag}


static func _is_private_lan_ipv4(ip: String) -> bool:
	var parts: PackedStringArray = ip.split(".", true)
	if parts.size() != 4:
		return false
	for p in parts:
		if p.length() == 0 or p.length() > 3:
			return false
		for ci in p.length():
			var c: int = p.unicode_at(ci)
			if c < 48 or c > 57:
				return false
		if int(p) < 0 or int(p) > 255:
			return false
	var a: int = int(parts[0])
	var b: int = int(parts[1])
	if a == 192 and b == 168:
		return true
	if a == 10:
		return true
	if a == 172 and b >= 16 and b <= 31:
		return true
	return false


static func _check_upnp_shape(st: Dictionary, label: String, errors: Array[String]) -> void:
	var keys: Array = st.keys()
	keys.sort()
	var expected: Array = ["cgnat", "error", "external_ip", "gateway", "join_address", "lan_address", "lan_ip", "mapped", "mode", "port", "result", "state"]
	expected.sort()
	_check(keys == expected, "%s has exactly the 12 contract keys (got %s)" % [label, str(st.keys())], errors)
	_check(str(st.get("state", "")) in ["idle", "pending", "ready", "failed"], "%s state is idle/pending/ready/failed (got '%s')" % [label, str(st.get("state", ""))], errors)
	_check(st.get("port", null) is int or st.get("port", null) is float, "%s port is an int" % label, errors)
	_check(str(st.get("mode", "")) in ["", "hosting"], "%s mode is 'hosting' or '' (got '%s')" % [label, str(st.get("mode", ""))], errors)
	for bkey in ["mapped", "cgnat"]:
		_check(st.get(bkey, null) is bool, "%s %s is a bool" % [label, bkey], errors)
	for skey in ["external_ip", "lan_ip", "join_address", "lan_address", "gateway", "error", "result"]:
		_check(st.get(skey, null) is String, "%s %s is a String" % [label, skey], errors)


## UPnP/NAT-PMP hosting tests against the live NetworkManager autoload using injected
## deterministic fake mappers (no real discovery/network/threads; headless-safe).
## Leaves NetworkManager offline with the test hooks reset at the end.
static func run_upnp_tests(nm: Node) -> Array[String]:
	var errors: Array[String] = []
	if nm == null or not nm.has_method("get_upnp_status") or not nm.has_method("host_game"):
		return errors
	if bool(nm.call("is_online")):
		errors.append("upnp: skipped because NetworkManager is already online")
		return errors
	for m in ["get_upnp_status", "get_host_join_info", "get_lan_ip", "is_upnp_busy", "set_upnp_mapper_for_tests", "set_upnp_enabled_for_tests", "reset_upnp_test_hooks", "is_hosting"]:
		_check(nm.has_method(m), "upnp: NetworkManager missing method %s" % m, errors)
	_check(nm.has_signal("upnp_status_changed"), "upnp: NetworkManager missing upnp_status_changed signal", errors)
	if not errors.is_empty():
		return errors
	var mapper_scr: Script = load("res://scripts/net/upnp_mapper.gd") as Script
	_check(mapper_scr != null, "upnp: scripts/net/upnp_mapper.gd loads", errors)
	if mapper_scr == null:
		return errors

	# --- UpnpMapper pure helpers (classify / result names / safe no-gateway API) -----
	var cases: Dictionary = {
		"": "invalid", "   ": "invalid", "8.8.8.8": "public", "203.0.113.7": "public", "1.1.1.1": "public",
		"100.64.0.1": "cgnat", "100.100.1.2": "cgnat", "100.127.255.254": "cgnat", "100.63.255.255": "public", "100.128.0.1": "public",
		"10.0.0.1": "private", "10.255.255.255": "private", "172.16.0.1": "private", "172.31.255.255": "private", "172.15.255.255": "public", "172.32.0.1": "public",
		"192.168.0.1": "private", "192.168.255.255": "private", "192.169.0.1": "public", "127.0.0.1": "private", "169.254.1.1": "private",
		"999.1.1.1": "invalid", "1.2.3": "invalid", "1.2.3.4.5": "invalid", "abc.def.ghi.jkl": "invalid", "1.2.-3.4": "invalid",
		"224.0.0.1": "invalid", "0.0.0.0": "invalid",
	}
	for ip in cases.keys():
		var got: String = str(mapper_scr.call("classify_external_ip", ip))
		_check(got == str(cases[ip]), "upnp: classify_external_ip('%s') should be '%s' (got '%s')" % [str(ip), str(cases[ip]), got], errors)
	_check(bool(mapper_scr.call("is_cgnat_or_private", "")) and bool(mapper_scr.call("is_cgnat_or_private", "100.64.0.1")) and bool(mapper_scr.call("is_cgnat_or_private", "192.168.1.1")) and bool(mapper_scr.call("is_cgnat_or_private", "127.0.0.1")) and not bool(mapper_scr.call("is_cgnat_or_private", "8.8.8.8")), "upnp: is_cgnat_or_private() covers empty/CGNAT/private/loopback but not public", errors)
	_check(str(mapper_scr.call("result_name_for", 0)) == "SUCCESS" and str(mapper_scr.call("result_name_for", 5)) == "ACTION_FAILED" and str(mapper_scr.call("result_name_for", 11)) == "NO_PORT_MAPS_AVAILABLE" and str(mapper_scr.call("result_name_for", 23)) == "HTTP_ERROR" and str(mapper_scr.call("result_name_for", -3)) == "NO_GATEWAY", "upnp: result_name_for() maps UPNP results and internal codes", errors)
	var real_mapper_v: Variant = mapper_scr.new()
	_check(real_mapper_v is Object and (real_mapper_v as Object).has_method("discover_and_map") and (real_mapper_v as Object).has_method("remove_mapping") and (real_mapper_v as Object).has_method("get_last_upnp"), "upnp: UpnpMapper exposes discover_and_map/remove_mapping/get_last_upnp", errors)
	if real_mapper_v is Object:
		var real_mapper: Object = real_mapper_v as Object
		_check(real_mapper.call("get_last_upnp") == null and not bool(real_mapper.call("remove_mapping", 8910)), "upnp: remove_mapping() without a discovered gateway returns false immediately (no rediscovery)", errors)
		var bad_port_res: Dictionary = real_mapper.call("discover_and_map", 0, 50)
		_check(bad_port_res.size() == 8 and not bool(bad_port_res.get("ok", true)) and not bool(bad_port_res.get("mapped", true)) and bad_port_res.has("external_ip") and bad_port_res.has("gateway") and bad_port_res.has("error") and bad_port_res.has("code") and bad_port_res.has("result_name") and bad_port_res.has("cgnat"), "upnp: UpnpMapper returns the 8-key result for an invalid port (no discovery): %s" % str(bad_port_res), errors)

	# --- Idle default + copy semantics + LAN IP ---------------------------------------
	nm.call("leave_game")
	nm.call("reset_upnp_test_hooks")
	var idle: Dictionary = nm.call("get_upnp_status")
	_check_upnp_shape(idle, "upnp: idle status", errors)
	_check(str(idle.get("state", "")) == "idle" and int(idle.get("port", -1)) == 0 and str(idle.get("mode", "x")) == "" and not bool(idle.get("mapped", true)) and str(idle.get("external_ip", "x")) == "" and str(idle.get("lan_ip", "x")) == "" and str(idle.get("join_address", "x")) == "" and str(idle.get("lan_address", "x")) == "" and not bool(idle.get("cgnat", true)) and str(idle.get("gateway", "x")) == "" and str(idle.get("error", "x")) == "" and str(idle.get("result", "x")) == "", "upnp: idle default status fields: %s" % str(idle), errors)
	_check(str(nm.call("get_host_join_info")) == str(idle), "upnp: get_host_join_info() equals get_upnp_status() when idle", errors)
	idle["state"] = "mutated"
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle", "upnp: get_upnp_status() returns a copy (mutation does not leak)", errors)
	var lan: String = str(nm.call("get_lan_ip"))
	_check(lan == "" or _is_private_lan_ipv4(lan), "upnp: get_lan_ip() returns '' or a private IPv4 192.168/10/172.16-31 (got '%s')" % lan, errors)
	if lan != "":
		_check(IP.get_local_addresses().has(lan) and not lan.begins_with("127.") and not lan.begins_with("169.254."), "upnp: get_lan_ip() is a local address, never loopback/link-local (got '%s')" % lan, errors)

	var events: Array = []
	var on_upnp: Callable = func(info: Dictionary) -> void: events.append(info.duplicate(true))
	nm.connect("upnp_status_changed", on_upnp)
	var fake := FakeUpnpMapper.new()
	nm.call("set_upnp_mapper_for_tests", fake)

	# --- Ready flow: pending immediately, then ready on the next _process tick -------
	fake.result = _upnp_public_result("203.0.113.7", "Test Router")
	var port_a: int = _host_on_free_port(nm, 2)
	_check(port_a != 0 and bool(nm.call("is_hosting")) and bool(nm.call("is_host")), "upnp: host_game succeeds with a fake mapper injected (port %d)" % port_a, errors)
	var pending: Dictionary = nm.call("get_upnp_status")
	_check_upnp_shape(pending, "upnp: pending status", errors)
	_check(str(pending.get("state", "")) == "pending" and str(pending.get("mode", "")) == "hosting" and int(pending.get("port", -1)) == port_a, "upnp: host_game sets pending with mode hosting + port (got %s)" % str(pending), errors)
	_check(not bool(pending.get("mapped", true)) and str(pending.get("external_ip", "x")) == "" and str(pending.get("join_address", "x")) == "" and str(pending.get("error", "x")) == "" and str(pending.get("result", "")) == "UPnP discovery in progress", "upnp: pending has no mapped/join_address yet and a progress result label: %s" % str(pending), errors)
	var expected_lan_addr: String = ("%s:%d" % [lan, port_a]) if lan != "" else ""
	_check(str(pending.get("lan_ip", "x")) == lan and str(pending.get("lan_address", "")) == expected_lan_addr, "upnp: pending carries lan_ip/lan_address (got '%s' / '%s', expected '%s' / '%s')" % [str(pending.get("lan_ip", "")), str(pending.get("lan_address", "")), lan, expected_lan_addr], errors)
	_check(bool(nm.call("is_upnp_busy")) and str(nm.call("get_host_join_info")) == str(pending), "upnp: is_upnp_busy() is true while pending and get_host_join_info() matches", errors)
	_check(events.size() == 1 and str((events[0] as Dictionary).get("state", "")) == "pending", "upnp: pending status emitted once on host_game (got %d)" % events.size(), errors)
	_check(fake.discover_calls.is_empty(), "upnp: injected fake mapper is deferred until the next _process tick (calls %s)" % str(fake.discover_calls), errors)
	nm.call("_process", 0.016)
	var ready: Dictionary = nm.call("get_upnp_status")
	_check_upnp_shape(ready, "upnp: ready status", errors)
	_check(fake.discover_calls.size() == 1 and int((fake.discover_calls[0] as Array)[0]) == port_a and int((fake.discover_calls[0] as Array)[1]) == 1500, "upnp: mapper called once with (port, 1500 ms) (got %s)" % str(fake.discover_calls), errors)
	_check(str(ready.get("state", "")) == "ready" and bool(ready.get("mapped", false)) and str(ready.get("external_ip", "")) == "203.0.113.7" and str(ready.get("join_address", "")) == "203.0.113.7:%d" % port_a, "upnp: ready exposes external_ip + join_address ip:port (got %s)" % str(ready), errors)
	_check(str(ready.get("mode", "")) == "hosting" and int(ready.get("port", -1)) == port_a and str(ready.get("lan_ip", "x")) == lan and str(ready.get("lan_address", "")) == expected_lan_addr and str(ready.get("gateway", "")) == "Test Router" and not bool(ready.get("cgnat", true)) and str(ready.get("error", "x")) == "" and str(ready.get("result", "")) == "UPnP OK", "upnp: ready fields (gateway/result 'UPnP OK'/no error/lan kept) (got %s)" % str(ready), errors)
	_check(not bool(nm.call("is_upnp_busy")), "upnp: is_upnp_busy() is false after ready", errors)
	_check(events.size() == 2 and str((events[0] as Dictionary).get("state", "")) == "pending" and str((events[1] as Dictionary).get("state", "")) == "ready", "upnp: upnp_status_changed emitted pending then ready (got %d: %s)" % [events.size(), str(events)], errors)
	_check(str(nm.call("get_host_join_info")) == str(ready), "upnp: get_host_join_info() shows the ready join address", errors)
	nm.call("_process", 0.016)
	nm.call("_process", 0.016)
	_check(fake.discover_calls.size() == 1 and events.size() == 2, "upnp: idle _process ticks do not re-run discovery or re-emit", errors)
	_check(bool(nm.call("is_host")) and (nm.call("get_players") as Dictionary).has(1), "upnp: host session stays active after UPnP ready", errors)
	# Leave: remove_mapping(port) + idle emitted.
	nm.call("leave_game")
	var idle_leave: Dictionary = nm.call("get_upnp_status")
	_check(fake.remove_calls.size() == 1 and int(fake.remove_calls[0]) == port_a, "upnp: leave_game calls mapper.remove_mapping(port) for a mapped host (got %s)" % str(fake.remove_calls), errors)
	_check(str(idle_leave.get("state", "")) == "idle" and int(idle_leave.get("port", -1)) == 0 and not bool(idle_leave.get("mapped", true)) and str(idle_leave.get("join_address", "x")) == "", "upnp: leave_game resets status to idle", errors)
	_check(events.size() == 3 and str((events[2] as Dictionary).get("state", "")) == "idle", "upnp: leave_game emits idle (got %d events)" % events.size(), errors)

	# --- _exit_tree cleanup: removes the mapping and resets idle ----------------------
	events.clear()
	fake.discover_calls.clear()
	fake.remove_calls.clear()
	fake.result = _upnp_public_result("203.0.113.30", "Exit Router")
	var port_x: int = _host_on_free_port(nm, 2)
	nm.call("_process", 0.016)
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "ready", "upnp: exit-cleanup host ready (port %d)" % port_x, errors)
	nm.call("_exit_tree")
	_check(fake.remove_calls == [port_x], "upnp: _exit_tree calls mapper.remove_mapping(port) for a mapped host (got %s)" % str(fake.remove_calls), errors)
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle" and events.size() >= 1 and str((events[events.size() - 1] as Dictionary).get("state", "")) == "idle", "upnp: _exit_tree resets status to idle and emits idle", errors)
	nm.call("leave_game")

	# --- New host while hosting: old mapping removed, then new pending/ready ---------
	events.clear()
	fake.discover_calls.clear()
	fake.remove_calls.clear()
	fake.result = _upnp_public_result("198.51.100.9", "Router One")
	var port_b: int = _host_on_free_port(nm, 2)
	nm.call("_process", 0.016)
	_check(port_b != 0 and str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "ready" and str((nm.call("get_upnp_status") as Dictionary).get("join_address", "")) == "198.51.100.9:%d" % port_b, "upnp: first host ready on port %d" % port_b, errors)
	fake.result = _upnp_public_result("198.51.100.10", "Router Two")
	var port_c: int = _host_on_free_port(nm, 2)
	_check(port_c != 0 and port_c != port_b and fake.remove_calls.size() == 1 and int(fake.remove_calls[0]) == port_b, "upnp: hosting a new lobby removes the previous mapping first (new port %d, remove calls %s, old port %d)" % [port_c, str(fake.remove_calls), port_b], errors)
	var pending_c: Dictionary = nm.call("get_upnp_status")
	_check(str(pending_c.get("state", "")) == "pending" and int(pending_c.get("port", -1)) == port_c and str(pending_c.get("join_address", "x")) == "", "upnp: new host starts pending on the new port (got %s)" % str(pending_c), errors)
	_check(events.size() >= 4 and str((events[events.size() - 2] as Dictionary).get("state", "")) == "idle" and str((events[events.size() - 1] as Dictionary).get("state", "")) == "pending", "upnp: replacing a host emits idle then pending (states %s)" % str(events.map(func(e): return e.get("state"))), errors)
	nm.call("_process", 0.016)
	var ready_c: Dictionary = nm.call("get_upnp_status")
	_check(str(ready_c.get("state", "")) == "ready" and str(ready_c.get("join_address", "")) == "198.51.100.10:%d" % port_c, "upnp: new host becomes ready on its own port (got %s)" % str(ready_c), errors)
	nm.call("leave_game")
	_check(fake.remove_calls.size() == 2 and int(fake.remove_calls[1]) == port_c and str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle", "upnp: leaving after re-host removes the new mapping and resets idle (%s)" % str(fake.remove_calls), errors)

	# --- New host while previous mapping is still pending: pending result cancelled ---
	events.clear()
	fake.discover_calls.clear()
	fake.remove_calls.clear()
	fake.result = _upnp_public_result("203.0.113.20")
	var port_d: int = _host_on_free_port(nm, 2)
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "pending", "upnp: host pending before replacement", errors)
	var port_e: int = _host_on_free_port(nm, 2)
	nm.call("_process", 0.016)
	_check(fake.discover_calls.size() == 1 and int((fake.discover_calls[0] as Array)[0]) == port_e, "upnp: replacing a pending host must not run the stale mapper call (calls %s, new port %d)" % [str(fake.discover_calls), port_e], errors)
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "ready" and int((nm.call("get_upnp_status") as Dictionary).get("port", -1)) == port_e, "upnp: replacement host ready on its own port only", errors)
	_check(fake.remove_calls.is_empty(), "upnp: cancelling an unmapped pending host calls no remove_mapping (got %s)" % str(fake.remove_calls), errors)
	nm.call("leave_game")
	_check(fake.remove_calls == [port_e], "upnp: leaving after the replacement host removes its mapped port (got %s)" % str(fake.remove_calls), errors)

	# --- CGNAT external IP: failed + mapped + cgnat flag, no join address -----------
	for cgnat_ip in ["100.70.1.2", "192.168.1.50"]:
		fake.remove_calls.clear()
		events.clear()
		fake.result = _upnp_public_result(str(cgnat_ip), "CGNAT Router")
		var port_g: int = _host_on_free_port(nm, 2)
		_check(port_g != 0, "upnp: host_game works for CGNAT case %s" % str(cgnat_ip), errors)
		nm.call("_process", 0.016)
		var st_g: Dictionary = nm.call("get_upnp_status")
		_check(str(st_g.get("state", "")) == "failed" and bool(st_g.get("mapped", false)) and bool(st_g.get("cgnat", false)) and str(st_g.get("external_ip", "")) == str(cgnat_ip) and str(st_g.get("join_address", "x")) == "" and str(st_g.get("error", "")) == "ISP CGNAT detected — UPnP mapping is not reachable from the internet" and str(st_g.get("result", "")) == "CGNAT" and str(st_g.get("gateway", "")) == "CGNAT Router", "upnp: CGNAT/private external IP (%s) -> failed, mapped true, cgnat true, informative error, no join address (got %s)" % [str(cgnat_ip), str(st_g)], errors)
		_check(str(st_g.get("lan_address", "")) == expected_lan_addr_for(lan, port_g), "upnp: CGNAT failure keeps lan_address as fallback (%s)" % str(st_g.get("lan_address", "")), errors)
		nm.call("leave_game")
		_check(fake.remove_calls == [port_g], "upnp: CGNAT mapped host still removes its mapping on leave (got %s)" % str(fake.remove_calls), errors)
		_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle", "upnp: idle after CGNAT leave", errors)
	# Explicit cgnat flag from mapper with a public-looking IP is still respected only when classified cgnat/private OR flag set? Our contract: cgnat flag true on mapper forces failed.
	fake.remove_calls.clear()
	fake.result = {"ok": false, "mapped": true, "external_ip": "203.0.113.99", "gateway": "Router", "error": "ISP CGNAT detected — UPnP mapping is not reachable from the internet", "code": -5, "result_name": "CGNAT", "cgnat": true}
	var port_h: int = _host_on_free_port(nm, 2)
	nm.call("_process", 0.016)
	var st_h: Dictionary = nm.call("get_upnp_status")
	_check(str(st_h.get("state", "")) == "failed" and bool(st_h.get("cgnat", false)) and bool(st_h.get("mapped", false)) and str(st_h.get("join_address", "x")) == "" and str(st_h.get("result", "")) == "CGNAT", "upnp: mapper cgnat=true + ok=false -> failed/cgnat, no join address (got %s)" % str(st_h), errors)
	nm.call("leave_game")

	# --- Mapping error: failed, mapped false, remove_mapping NOT called --------------
	fake.remove_calls.clear()
	events.clear()
	fake.result = _upnp_fail_result("ACTION_FAILED", 5, "UPnP port mapping failed: ACTION_FAILED (5)", false, "", "Test Router")
	var port_i: int = _host_on_free_port(nm, 2)
	nm.call("_process", 0.016)
	var st_i: Dictionary = nm.call("get_upnp_status")
	_check_upnp_shape(st_i, "upnp: mapping-error status", errors)
	_check(str(st_i.get("state", "")) == "failed" and not bool(st_i.get("mapped", true)) and str(st_i.get("gateway", "")) == "Test Router" and str(st_i.get("error", "")) == "UPnP port mapping failed: ACTION_FAILED (5)" and str(st_i.get("result", "")) == "ACTION_FAILED" and str(st_i.get("join_address", "x")) == "" and not bool(st_i.get("cgnat", true)), "upnp: mapping error -> failed with error label/result ACTION_FAILED (got %s)" % str(st_i), errors)
	_check(str(st_i.get("lan_address", "")) == expected_lan_addr_for(lan, port_i), "upnp: mapping failure keeps lan_address (%s)" % str(st_i.get("lan_address", "")), errors)
	nm.call("leave_game")
	_check(fake.remove_calls.is_empty(), "upnp: unmapped failed host calls no remove_mapping on leave (got %s)" % str(fake.remove_calls), errors)

	# --- Mapped but no readable external IP: failed, mapped true, cgnat false --------
	fake.remove_calls.clear()
	fake.result = _upnp_fail_result("NO_EXTERNAL_IP", -4, "UPnP mapped port but could not read external IP", true, "", "Router", false)
	var port_j: int = _host_on_free_port(nm, 2)
	nm.call("_process", 0.016)
	var st_j: Dictionary = nm.call("get_upnp_status")
	_check(str(st_j.get("state", "")) == "failed" and bool(st_j.get("mapped", false)) and not bool(st_j.get("cgnat", true)) and str(st_j.get("join_address", "x")) == "" and str(st_j.get("error", "")) == "UPnP mapped port but could not read external IP" and str(st_j.get("result", "")) == "NO_EXTERNAL_IP", "upnp: mapped without external IP -> failed/mapped true/cgnat false (got %s)" % str(st_j), errors)
	nm.call("leave_game")
	_check(fake.remove_calls == [port_j], "upnp: mapped-but-no-external-IP host removes mapping on leave (got %s)" % str(fake.remove_calls), errors)

	# --- Malformed / invalid mapper results fail gracefully ---------------------------
	for bad_v in [null, "boom", 42, [], {}]:
		fake.result = bad_v
		var port_k: int = _host_on_free_port(nm, 2)
		_check(port_k != 0 and bool(nm.call("is_host")), "upnp: host still succeeds with malformed mapper result %s" % str(bad_v), errors)
		nm.call("_process", 0.016)
		var st_k: Dictionary = nm.call("get_upnp_status")
		_check_upnp_shape(st_k, "upnp: malformed-result status", errors)
		_check(str(st_k.get("state", "")) == "failed" and not bool(st_k.get("mapped", true)) and str(st_k.get("join_address", "x")) == "" and str(st_k.get("error", "")) != "" and str(st_k.get("result", "")) != "", "upnp: malformed mapper result %s -> graceful failed status (got %s)" % [str(bad_v), str(st_k)], errors)
		nm.call("leave_game")
	# Invalid IP from mapper with mapped=true -> failed/no-external-IP style error.
	fake.result = {"ok": true, "mapped": true, "external_ip": "not-an-ip", "gateway": "Router", "error": "", "code": 0, "result_name": "SUCCESS", "cgnat": false}
	fake.remove_calls.clear()
	var port_l: int = _host_on_free_port(nm, 2)
	nm.call("_process", 0.016)
	var st_l: Dictionary = nm.call("get_upnp_status")
	_check(str(st_l.get("state", "")) == "failed" and bool(st_l.get("mapped", false)) and str(st_l.get("join_address", "x")) == "" and str(st_l.get("external_ip", "")) == "not-an-ip", "upnp: mapped with invalid external IP -> failed, mapped true, no join address (got %s)" % str(st_l), errors)
	nm.call("leave_game")
	_check(fake.remove_calls == [port_l], "upnp: mapped invalid-IP host removes mapping on leave", errors)
	# Mapper object without discover_and_map -> failed gracefully; host still works.
	var bad_mapper := BadUpnpMapper.new()
	nm.call("set_upnp_mapper_for_tests", bad_mapper)
	var port_m: int = _host_on_free_port(nm, 2)
	_check(port_m != 0 and bool(nm.call("is_host")), "upnp: host_game works when the mapped object has no discover_and_map", errors)
	nm.call("_process", 0.016)
	var st_m: Dictionary = nm.call("get_upnp_status")
	_check(str(st_m.get("state", "")) == "failed" and str(st_m.get("error", "")) != "" and str(st_m.get("result", "")) == "UNAVAILABLE" and not bool(nm.call("is_upnp_busy")), "upnp: mapper without discover_and_map -> failed UNAVAILABLE (got %s)" % str(st_m), errors)
	nm.call("leave_game")
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle", "upnp: idle after unavailable-mapper leave", errors)

	# --- Disabled via test hook: failed 'UPnP disabled', mapper never called ----------
	nm.call("set_upnp_mapper_for_tests", fake)
	nm.call("set_upnp_enabled_for_tests", false)
	fake.discover_calls.clear()
	var port_n: int = _host_on_free_port(nm, 2)
	nm.call("_process", 0.016)
	var st_n: Dictionary = nm.call("get_upnp_status")
	_check(str(st_n.get("state", "")) == "failed" and str(st_n.get("error", "")) == "UPnP disabled" and str(st_n.get("join_address", "x")) == "" and fake.discover_calls.is_empty() and not bool(nm.call("is_upnp_busy")), "upnp: set_upnp_enabled_for_tests(false) -> failed 'UPnP disabled', mapper not called (got %s, calls %s)" % [str(st_n), str(fake.discover_calls)], errors)
	nm.call("leave_game")

	# --- Headless default (no hooks): skip real discovery, host still works ----------
	nm.call("reset_upnp_test_hooks")
	events.clear()
	var port_o: int = _host_on_free_port(nm, 2)
	_check(port_o != 0 and bool(nm.call("is_host")), "upnp: host_game works with UPnP unavailable (headless default)", errors)
	var st_o: Dictionary = nm.call("get_upnp_status")
	_check_upnp_shape(st_o, "upnp: headless-skip status", errors)
	_check(str(st_o.get("state", "")) == "failed" and str(st_o.get("error", "")) == "UPnP unavailable in headless mode" and str(st_o.get("join_address", "x")) == "" and not bool(st_o.get("mapped", true)) and str(st_o.get("lan_address", "")) == expected_lan_addr_for(lan, port_o) and not bool(nm.call("is_upnp_busy")), "upnp: headless default skips real discovery with a clear failed status (got %s)" % str(st_o), errors)
	nm.call("_process", 0.016)
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "failed" and events.size() == 1, "upnp: headless skip emits once and never starts discovery", errors)
	nm.call("leave_game")
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle" and events.size() == 2, "upnp: headless-skip host resets to idle on leave", errors)

	# --- Non-host paths never start mapping -------------------------------------------
	nm.call("reset_upnp_test_hooks")
	nm.call("set_upnp_mapper_for_tests", fake)
	events.clear()
	fake.discover_calls.clear()
	var roster_before: int = (nm.call("get_players") as Dictionary).size()
	_check(not bool(nm.call("host_game", 80, 2)), "upnp: invalid host port is rejected", errors)
	_check(not bool(nm.call("join_game", "", 8910)), "upnp: invalid join address is rejected", errors)
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle" and fake.discover_calls.is_empty() and events.is_empty() and roster_before == 0, "upnp: failed host / join attempts never start mapping (status idle, no calls)", errors)
	nm.call("_process", 0.016)
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle" and fake.discover_calls.is_empty(), "upnp: idle process ticks never start mapping", errors)

	# --- Cleanup ----------------------------------------------------------------------
	nm.call("leave_game")
	nm.call("reset_upnp_test_hooks")
	if nm.is_connected("upnp_status_changed", on_upnp):
		nm.disconnect("upnp_status_changed", on_upnp)
	_check(str((nm.call("get_upnp_status") as Dictionary).get("state", "")) == "idle" and not bool(nm.call("is_upnp_busy")), "upnp: tests leave NetworkManager idle with hooks reset", errors)
	return errors


static func expected_lan_addr_for(lan: String, port: int) -> String:
	if lan == "":
		return ""
	return "%s:%d" % [lan, port]


## Radio bus coloration: default_bus_layout.tres predefines "Radio" with 0 effects;
## _ensure_radio_bus() must add HighPass(420/.5) -> Distortion(MODE_CLIP .22/-2/-4/2200)
## -> LowPass(3000/.5) to that existing bus, stay idempotent when effects already
## exist, keep VOIP dry and Radio routing intact, and the radio playback path
## (_get_playback_bus) must re-apply missing effects.
static func _test_radio_bus_effects(real_vs: Node, _root: Window, errors: Array[String]) -> void:
	if real_vs == null or not real_vs.has_method("_ensure_radio_bus"):
		errors.append("radio_bus: VoiceService missing _ensure_radio_bus")
		return
	var idx: int = AudioServer.get_bus_index("Radio")
	_check(idx >= 0, "radio_bus: default bus layout predefines the Radio bus", errors)
	if idx < 0:
		return
	var before_fx: int = AudioServer.get_bus_effect_count(idx)
	_check(before_fx == 3, "radio_bus: Radio bus has 3 effects after VoiceService start-up (got %d)" % before_fx, errors)
	# Fixture: the pre-defined layout state is an existing Radio bus with 0 effects.
	for e in range(AudioServer.get_bus_effect_count(idx) - 1, -1, -1):
		AudioServer.remove_bus_effect(idx, e)
	_check(AudioServer.get_bus_effect_count(idx) == 0, "radio_bus: fixture Radio bus starts with 0 effects", errors)
	var added: int = int(real_vs.call("_ensure_radio_bus"))
	_check(added == idx and AudioServer.get_bus_effect_count(idx) == 3, "radio_bus: _ensure_radio_bus() adds 3 effects to the existing 0-effect Radio bus (idx %d, count %d)" % [added, AudioServer.get_bus_effect_count(idx)], errors)
	var hp_ok := false
	var dist_ok := false
	var lp_ok := false
	if AudioServer.get_bus_effect_count(idx) == 3:
		var e0: AudioEffect = AudioServer.get_bus_effect(idx, 0)
		var e1: AudioEffect = AudioServer.get_bus_effect(idx, 1)
		var e2: AudioEffect = AudioServer.get_bus_effect(idx, 2)
		if e0 is AudioEffectHighPassFilter:
			var hp: AudioEffectHighPassFilter = e0 as AudioEffectHighPassFilter
			hp_ok = is_equal_approx(hp.cutoff_hz, 420.0) and is_equal_approx(hp.resonance, 0.5)
		if e1 is AudioEffectDistortion:
			var d: AudioEffectDistortion = e1 as AudioEffectDistortion
			dist_ok = d.mode == AudioEffectDistortion.MODE_CLIP and is_equal_approx(d.drive, 0.22) and is_equal_approx(d.pre_gain, -2.0) and is_equal_approx(d.post_gain, -4.0) and is_equal_approx(d.keep_hf_hz, 2200.0)
		if e2 is AudioEffectLowPassFilter:
			var lp: AudioEffectLowPassFilter = e2 as AudioEffectLowPassFilter
			lp_ok = is_equal_approx(lp.cutoff_hz, 3000.0) and is_equal_approx(lp.resonance, 0.5)
	_check(hp_ok and dist_ok and lp_ok, "radio_bus: effects are HighPass(420/0.5)->Distortion(MODE_CLIP .22/-2/-4/2200)->LowPass(3000/0.5) (hp=%s dist=%s lp=%s)" % [str(hp_ok), str(dist_ok), str(lp_ok)], errors)
	# Idempotent: same 3 instances, no duplicates on repeated calls.
	var inst0: AudioEffect = AudioServer.get_bus_effect(idx, 0) if AudioServer.get_bus_effect_count(idx) > 0 else null
	var idx2: int = int(real_vs.call("_ensure_radio_bus"))
	real_vs.call("_setup_audio_buses")
	real_vs.call("_ensure_radio_bus")
	var same_first: bool = inst0 != null and AudioServer.get_bus_effect_count(idx) > 0 and is_same(inst0, AudioServer.get_bus_effect(idx, 0))
	_check(idx2 == idx and AudioServer.get_bus_effect_count(idx) == 3 and same_first, "radio_bus: repeated _ensure_radio_bus()/_setup_audio_buses() keep the same 3 effects (count %d, same_first %s)" % [AudioServer.get_bus_effect_count(idx), str(same_first)], errors)
	# Playback-bus resolution for radio players re-applies missing effects.
	for e in range(AudioServer.get_bus_effect_count(idx) - 1, -1, -1):
		AudioServer.remove_bus_effect(idx, e)
	var resolved: String = str(real_vs.call("_get_playback_bus", "Radio"))
	_check(resolved == "Radio" and AudioServer.get_bus_effect_count(idx) == 3, "radio_bus: _get_playback_bus('Radio') restores the 3 effects when missing (resolved '%s', count %d)" % [resolved, AudioServer.get_bus_effect_count(idx)], errors)
	# VOIP stays dry and bus routing is untouched.
	var voip_idx: int = AudioServer.get_bus_index("VOIP")
	var voice_idx: int = AudioServer.get_bus_index("Voice")
	_check(voip_idx >= 0 and AudioServer.get_bus_effect_count(voip_idx) == 0, "radio_bus: VOIP bus stays dry (0 effects)", errors)
	_check(str(AudioServer.get_bus_send(idx)) == "Voice" and voice_idx >= 0 and str(AudioServer.get_bus_send(voice_idx)) == "Master", "radio_bus: Radio -> Voice -> Master routing unchanged", errors)
	_check(str(ArtAudio.resolve_bus("radio_squelch")) == "Radio" and str(ArtAudio.resolve_bus("radio_static_loop")) == "Radio", "radio_bus: radio cue ids resolve to the Radio bus", errors)
	# Leave the bus fully configured (3 effects) for any later checks.
	real_vs.call("_ensure_radio_bus")
	_check(AudioServer.get_bus_effect_count(idx) == 3, "radio_bus: Radio bus left with 3 effects after the check (got %d)" % AudioServer.get_bus_effect_count(idx), errors)


# --- Fake nodes injected through VoiceService's override hooks (unit tests only) ---

class FakeVoicePool extends Node:
	var live_calls: Array[Dictionary] = []
	var harvest_calls: Array[Dictionary] = []
	var calibration_calls: int = 0

	func submit_live_snippet(wav_bytes: PackedByteArray, meta: Dictionary) -> void:
		live_calls.append({"bytes": wav_bytes, "meta": meta.duplicate(true)})

	func stage_harvest_clip(samples: PackedFloat32Array, meta: Dictionary = {}) -> Dictionary:
		harvest_calls.append({"samples": samples, "meta": meta.duplicate(true)})
		return {"clip_id": "fake_harvest_%d" % harvest_calls.size()}

	func register_calibration_clip(_samples: PackedFloat32Array) -> Dictionary:
		calibration_calls += 1
		return {"clip_id": "fake_cal"}


class FakeNetworkManager extends Node:
	var online: bool = false
	var host: bool = false
	var local_id: int = 1
	var roster: Dictionary = {}
	var profile: Dictionary = {"uuid": "unit-test-uuid", "name": "UnitTester"}

	func is_host() -> bool:
		return host

	func is_online() -> bool:
		return online

	func get_local_peer_id() -> int:
		return local_id

	func get_players() -> Dictionary:
		return roster.duplicate(true)


## Deterministic UPnP mapper double for NetworkManager tests (no network/threads).
class FakeUpnpMapper extends RefCounted:
	var result: Variant = {}
	var discover_calls: Array = []          # [[port, timeout_ms], ...]
	var remove_calls: Array[int] = []
	var remove_result: bool = true

	func discover_and_map(port: int, timeout_ms: int = 1500) -> Variant:
		discover_calls.append([port, timeout_ms])
		return result

	func remove_mapping(port: int) -> bool:
		remove_calls.append(port)
		return remove_result


## Mapper double lacking discover_and_map (simulates an unusable/broken mapper).
class BadUpnpMapper extends RefCounted:
	func remove_mapping(_port: int) -> bool:
		return false


class FakeGameSession extends Node:
	var current_scene_root: Node = null
	var player_nodes: Dictionary = {}


class FakeMimic extends Node3D:
	var active: bool = true
	var hijacking: bool = false
	var mimic_hearing_range: float = 24.0

	func is_active() -> bool:
		return active

	func is_radio_hijacking() -> bool:
		return hijacking
