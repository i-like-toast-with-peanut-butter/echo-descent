class_name WavUtils
extends RefCounted
## Echo Descent — WAV encoding/decoding and PCM16 helpers (ROADMAP §5.3).
##
## Canonical format: RIFF/WAVE, PCM 16-bit, 16 kHz, mono. Every function is pure,
## static and safe to call with malformed/hostile input: `decode_wav` never crashes
## and reports failures through `{ok = false, error = "..."}`.
##
## `decode_wav(bytes)` returns:
##     {ok, error, sample_rate, channels, bits, samples: PackedFloat32Array, duration}
## `samples` is the raw first channel at the file's native sample rate (never resampled).

const WAV_HEADER_SIZE := 44
const PCM_FORMAT := 1
const EXTENSIBLE_FORMAT := 0xFFFE
const BITS_PER_SAMPLE := 16
const MAX_CHANNELS := 8
const MIN_SAMPLE_RATE := 1
const MAX_SAMPLE_RATE := 384000
const S16_ENCODE_SCALE := 32767.0
const S16_DECODE_SCALE := 1.0 / 32768.0


# ===========================================================================
# Encoding
# ===========================================================================

## Encodes mono float samples in [-1, 1] as a complete RIFF/WAVE PCM16 file.
## `sample_rate` defaults to 16 kHz (the project's canonical voice/calibration rate).
static func encode_wav_16k_mono(samples: PackedFloat32Array, sample_rate: int = 16000) -> PackedByteArray:
	var rate: int = sample_rate
	if rate <= 0:
		rate = 16000
	var pcm: PackedByteArray = float_to_s16(samples)
	var data_size: int = pcm.size()
	var header := PackedByteArray()
	header.resize(WAV_HEADER_SIZE)
	_write_ascii(header, 0, "RIFF")
	header.encode_u32(4, 36 + data_size)       # size of everything after this field
	_write_ascii(header, 8, "WAVE")
	_write_ascii(header, 12, "fmt ")
	header.encode_u32(16, 16)                  # fmt chunk size (PCM)
	header.encode_u16(20, PCM_FORMAT)          # audio format: PCM
	header.encode_u16(22, 1)                   # channels: mono
	header.encode_u32(24, rate)                # sample rate
	header.encode_u32(28, rate * 2)            # byte rate (rate * channels * bytes/sample)
	header.encode_u16(32, 2)                   # block align (channels * bytes/sample)
	header.encode_u16(34, BITS_PER_SAMPLE)     # bits per sample
	_write_ascii(header, 36, "data")
	header.encode_u32(40, data_size)
	if data_size > 0:
		header.append_array(pcm)
	return header


## Converts float samples in [-1, 1] to little-endian signed 16-bit PCM bytes.
## Out-of-range values are clamped; NaN is treated as silence.
static func float_to_s16(samples: PackedFloat32Array) -> PackedByteArray:
	var count: int = samples.size()
	var out := PackedByteArray()
	out.resize(count * 2)
	for i in count:
		var s: float = samples[i]
		if is_nan(s):
			s = 0.0
		elif s > 1.0:
			s = 1.0
		elif s < -1.0:
			s = -1.0
		var v: int = int(roundf(s * S16_ENCODE_SCALE))
		if v > 32767:
			v = 32767
		elif v < -32768:
			v = -32768
		out.encode_s16(i * 2, v)
	return out


## Converts little-endian signed 16-bit PCM bytes to float samples in [-1, 1).
## A trailing odd byte is ignored.
static func s16_to_float(data: PackedByteArray) -> PackedFloat32Array:
	var count: int = data.size() >> 1
	var out := PackedFloat32Array()
	out.resize(count)
	for i in count:
		var v: int = data.decode_s16(i * 2)
		out[i] = clampf(float(v) * S16_DECODE_SCALE, -1.0, 1.0)
	return out


# ===========================================================================
# Decoding
# ===========================================================================

## Decodes a RIFF/WAVE PCM16 file. Accepts mono or multichannel (first channel is
## returned) at any sample rate. Malformed input returns `{ok = false, error = ...}`.
static func decode_wav(bytes: PackedByteArray) -> Dictionary:
	var total: int = bytes.size()
	if total < 12:
		return _fail("Data too short to be a WAV file.")
	if not _matches_ascii(bytes, 0, "RIFF"):
		return _fail("Missing RIFF header.")
	if not _matches_ascii(bytes, 8, "WAVE"):
		return _fail("Missing WAVE identifier.")

	var have_fmt: bool = false
	var have_data: bool = false
	var audio_format: int = 0
	var channels: int = 0
	var sample_rate: int = 0
	var bits: int = 0
	var data_offset: int = 0
	var data_size: int = 0

	var offset: int = 12
	while offset + 8 <= total:
		var chunk_id: String = _read_ascii(bytes, offset, 4)
		var chunk_size: int = bytes.decode_u32(offset + 4)
		var chunk_data: int = offset + 8
		if chunk_id == "fmt ":
			if chunk_size < 16 or chunk_data + 16 > total:
				return _fail("Invalid fmt chunk (truncated or too small).")
			audio_format = bytes.decode_u16(chunk_data)
			channels = bytes.decode_u16(chunk_data + 2)
			sample_rate = bytes.decode_u32(chunk_data + 4)
			bits = bytes.decode_u16(chunk_data + 14)
			if audio_format == EXTENSIBLE_FORMAT:
				# WAVE_FORMAT_EXTENSIBLE stores the real format tag in the first
				# two bytes of the SubFormat GUID at offset 24 of the fmt chunk.
				if chunk_size < 40 or chunk_data + 26 > total:
					return _fail("Invalid extensible fmt chunk.")
				audio_format = bytes.decode_u16(chunk_data + 24)
			have_fmt = true
		elif chunk_id == "data":
			if not have_fmt:
				return _fail("data chunk appears before fmt chunk.")
			var available: int = total - chunk_data
			if chunk_size <= 0:
				# Some writers leave the size at 0 for streamed payloads; use what is there.
				chunk_size = available
			elif chunk_size > available:
				# An oversized size field (e.g. 0xFFFFFFFF) is clamped to the real payload,
				# but a declared non-empty chunk with zero bytes present means truncation.
				if available <= 0:
					return _fail("data chunk is truncated (no audio payload).")
				chunk_size = available
			data_offset = chunk_data
			data_size = chunk_size
			have_data = true
			break
		# Chunks are word-aligned: an odd-sized chunk is followed by one pad byte.
		var advance: int = chunk_size + (chunk_size & 1)
		if chunk_size < 0 or advance <= 0:
			break
		var next_offset: int = chunk_data + advance
		if next_offset <= offset:
			break
		offset = next_offset

	if not have_fmt:
		return _fail("Missing fmt chunk.")
	if not have_data:
		return _fail("Missing data chunk.")
	if audio_format != PCM_FORMAT:
		return _fail("Unsupported WAV encoding (format %d); PCM16 is required." % audio_format)
	if bits != BITS_PER_SAMPLE:
		return _fail("Unsupported bit depth %d; PCM16 is required." % bits)
	if channels < 1 or channels > MAX_CHANNELS:
		return _fail("Unsupported channel count %d." % channels)
	if sample_rate < MIN_SAMPLE_RATE or sample_rate > MAX_SAMPLE_RATE:
		return _fail("Unsupported sample rate %d." % sample_rate)

	# PCM16: each sample is 2 bytes, frames are interleaved channels. Trust the
	# channel count rather than block_align (some writers leave block_align wrong).
	var frame_size: int = channels * 2
	var frame_count: int = data_size / frame_size
	var samples := PackedFloat32Array()
	samples.resize(frame_count)
	for i in frame_count:
		var raw: int = bytes.decode_s16(data_offset + i * frame_size)
		samples[i] = clampf(float(raw) * S16_DECODE_SCALE, -1.0, 1.0)
	return {
		"ok": true,
		"error": "",
		"sample_rate": sample_rate,
		"channels": channels,
		"bits": bits,
		"samples": samples,
		"duration": float(frame_count) / float(sample_rate),
	}


## Decodes any supported WAV and returns mono samples at 16 kHz. Returns an empty
## array for malformed or empty input.
static func decode_wav_to_16k_mono(bytes: PackedByteArray) -> PackedFloat32Array:
	var info: Dictionary = decode_wav(bytes)
	if not bool(info.get("ok", false)):
		return PackedFloat32Array()
	var samples: PackedFloat32Array = info.get("samples", PackedFloat32Array())
	var rate: int = int(info.get("sample_rate", 16000))
	if rate == 16000 or samples.is_empty():
		return samples
	return resample_mono(samples, rate, 16000)


# ===========================================================================
# Resampling
# ===========================================================================

## Linear-interpolation resampler for mono float audio. Returns an empty array
## when inputs are empty or rates are invalid; same-rate calls return a copy.
static func resample_mono(samples: PackedFloat32Array, from_rate: int, to_rate: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var count: int = samples.size()
	if count == 0 or from_rate <= 0 or to_rate <= 0:
		return out
	if from_rate == to_rate:
		out = samples.duplicate()
		return out
	var out_count: int = int(round(float(count) * float(to_rate) / float(from_rate)))
	if out_count <= 0:
		return out
	out.resize(out_count)
	var last_index: int = count - 1
	var ratio: float = float(from_rate) / float(to_rate)
	for i in out_count:
		var src_pos: float = float(i) * ratio
		var idx: int = int(floor(src_pos))
		if idx >= last_index:
			out[i] = samples[last_index]
			continue
		if idx < 0:
			out[i] = samples[0]
			continue
		var frac: float = src_pos - float(idx)
		var s0: float = samples[idx]
		var s1: float = samples[idx + 1]
		out[i] = clampf(s0 + (s1 - s0) * frac, -1.0, 1.0)
	return out


# ===========================================================================
# File helpers
# ===========================================================================

## Reads a WAV file from a `res://`, `user://` or absolute path. Returns an empty
## array when the file does not exist or cannot be read.
static func read_wav_file(path: String) -> PackedByteArray:
	if path.is_empty() or not FileAccess.file_exists(path):
		return PackedByteArray()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return PackedByteArray()
	var length: int = file.get_length()
	if length <= 0:
		file.close()
		return PackedByteArray()
	var data: PackedByteArray = file.get_buffer(length)
	file.close()
	return data


## Encodes `samples` as PCM16 WAV and writes it to `path`, creating parent
## directories as needed. Returns true on success.
static func write_wav_file(path: String, samples: PackedFloat32Array, sample_rate: int = 16000) -> bool:
	if path.is_empty():
		return false
	var dir_path: String = path.get_base_dir()
	if not dir_path.is_empty():
		var global_dir: String = ProjectSettings.globalize_path(dir_path)
		if not DirAccess.dir_exists_absolute(global_dir):
			var mk_err: int = DirAccess.make_dir_recursive_absolute(global_dir)
			if mk_err != OK and not DirAccess.dir_exists_absolute(global_dir):
				return false
	var bytes: PackedByteArray = encode_wav_16k_mono(samples, sample_rate)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	var err: int = file.get_error()
	file.close()
	return err == OK


# ===========================================================================
# Internal helpers
# ===========================================================================

static func _fail(message: String) -> Dictionary:
	return {
		"ok": false,
		"error": message,
		"sample_rate": 0,
		"channels": 0,
		"bits": 0,
		"samples": PackedFloat32Array(),
		"duration": 0.0,
	}


static func _write_ascii(buf: PackedByteArray, offset: int, text: String) -> void:
	var raw: PackedByteArray = text.to_ascii_buffer()
	for i in raw.size():
		buf[offset + i] = raw[i]


static func _matches_ascii(bytes: PackedByteArray, offset: int, text: String) -> bool:
	var raw: PackedByteArray = text.to_ascii_buffer()
	if offset < 0 or offset + raw.size() > bytes.size():
		return false
	for i in raw.size():
		if bytes[offset + i] != raw[i]:
			return false
	return true


static func _read_ascii(bytes: PackedByteArray, offset: int, length: int) -> String:
	var raw := PackedByteArray()
	raw.resize(length)
	for i in length:
		raw[i] = bytes[offset + i]
	return raw.get_string_from_ascii()
