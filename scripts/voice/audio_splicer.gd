class_name AudioSplicer
extends RefCounted
## Word-level voice splicer for the hybrid Echo Descent voice engine (ROADMAP §5.5).
##
## Pure static helpers (no Node / autoload dependencies) so the splicer is unit-testable in
## isolation. All audio is 16 kHz mono float PCM.
##
## compose(line, voice_clips):
##   1. If any clip's transcript (or a segment's transcript) contains the whole normalized line,
##      reuse that clip: {ok:true, full_clip_id, samples:[], coverage:1.0, missing_words:[]}.
##   2. Otherwise splice word by word from matching segment words. Each word is cut from its
##      segment proportionally by character position, length clamped to 0.06–0.5 s, faded
##      (8 ms in/out), separated by 40 ms of silence and peak-normalized to ~0.85.
##      Returns {ok: coverage >= 0.6 and samples.size() > 0, full_clip_id:"", samples, coverage,
##      missing_words}.
##
## Expected clip shape: {clip_id: String, samples: PackedFloat32Array, sample_rate: int (16000),
## text: String, segments: [{start: float, end: float, text: String}]}. Malformed entries are
## skipped, never fatal.

const SAMPLE_RATE := 16000
const SAMPLE_RATE_FALLBACK := 16000
const FADE_SEC := 0.008
const GAP_SEC := 0.040
const MIN_WORD_SEC := 0.06
const MAX_WORD_SEC := 0.5
const TARGET_PEAK := 0.85
const MIN_COVERAGE := 0.6
const MAX_OUTPUT_SECONDS := 30.0

const FADE_SAMPLES := int(FADE_SEC * SAMPLE_RATE)          # 128
const GAP_SAMPLES := int(GAP_SEC * SAMPLE_RATE)            # 640
const MIN_WORD_SAMPLES := int(MIN_WORD_SEC * SAMPLE_RATE)  # 960
const MAX_WORD_SAMPLES := int(MAX_WORD_SEC * SAMPLE_RATE)  # 8000
const MAX_OUTPUT_SAMPLES := int(MAX_OUTPUT_SECONDS * SAMPLE_RATE)


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Compose a spoken line from cached voice clips. Never raises on malformed input.
static func compose(line: String, voice_clips: Array) -> Dictionary:
	var default_missing: Array = []
	var target_words: PackedStringArray = normalize_words(line)
	for w in target_words:
		default_missing.append(w)
	var result: Dictionary = {
		"ok": false,
		"full_clip_id": "",
		"samples": PackedFloat32Array(),
		"coverage": 0.0,
		"missing_words": default_missing,
	}
	if target_words.is_empty():
		return result

	var parsed_clips: Array = []
	var clip_index: int = 0
	for clip_v in voice_clips:
		clip_index += 1
		if not (clip_v is Dictionary):
			continue
		var parsed: Dictionary = _parse_clip(clip_v as Dictionary, clip_index)
		if not parsed.is_empty():
			parsed_clips.append(parsed)
	if parsed_clips.is_empty():
		return result

	var joined_line: String = " ".join(target_words)

	# --- 1. Full-line reuse (exact line or substring of clip/segment transcript) ------------
	for clip_v in parsed_clips:
		var clip: Dictionary = clip_v
		var full_id: String = str(clip["clip_id"])
		if _contains_line(str(clip["text_norm"]), joined_line):
			return {
				"ok": true,
				"full_clip_id": full_id,
				"samples": PackedFloat32Array(),
				"coverage": 1.0,
				"missing_words": [],
			}
		var segs: Array = clip["segments"]
		for seg_v in segs:
			var seg: Dictionary = seg_v
			if _contains_line(str(seg["norm"]), joined_line):
				return {
					"ok": true,
					"full_clip_id": full_id,
					"samples": PackedFloat32Array(),
					"coverage": 1.0,
					"missing_words": [],
				}

	# --- 2. Word-by-word splice ------------------------------------------------------------
	var out: PackedFloat32Array = PackedFloat32Array()
	var missing: Array = []
	var matched: int = 0
	var have_any: bool = false

	for word_v in target_words:
		var word: String = str(word_v)
		var pick: Dictionary = _find_word(parsed_clips, word)
		if pick.is_empty():
			missing.append(word)
			continue
		var src: PackedFloat32Array = pick["samples"]
		var seg_start: int = int(pick["seg_start"])
		var seg_end: int = int(pick["seg_end"])
		var text_len: int = int(pick["text_len"])
		var char_idx: int = int(pick["char_idx"])
		var char_len: int = int(pick["char_len"])
		var bounds: Vector2i = _word_slice_bounds(seg_start, seg_end, text_len, char_idx, char_len)
		var slice: PackedFloat32Array = _extract_faded_slice(src, bounds.x, bounds.y)
		if slice.is_empty():
			missing.append(word)
			continue
		if have_any and not out.is_empty():
			out.append_array(_silence(GAP_SAMPLES))
		out.append_array(slice)
		have_any = true
		matched += 1
		if out.size() >= MAX_OUTPUT_SAMPLES:
			break

	var total: int = target_words.size()
	var coverage: float = float(matched) / float(total) if total > 0 else 0.0
	if out.size() > MAX_OUTPUT_SAMPLES:
		out.resize(MAX_OUTPUT_SAMPLES)
	var ok: bool = coverage >= MIN_COVERAGE and out.size() > 0
	if ok:
		_peak_normalize(out, TARGET_PEAK)
	return {
		"ok": ok,
		"full_clip_id": "",
		"samples": out,
		"coverage": coverage,
		"missing_words": missing,
	}


## Normalize text into lowercase alphanumeric word tokens (punctuation/whitespace separate).
static func normalize_words(text: String) -> PackedStringArray:
	var words: PackedStringArray = PackedStringArray()
	if text.is_empty():
		return words
	var lower: String = text.to_lower()
	var current: String = ""
	for i in range(lower.length()):
		var ch: String = lower.substr(i, 1)
		if _is_alnum(ch):
			current += ch
		elif current != "":
			words.append(current)
			current = ""
	if current != "":
		words.append(current)
	return words


## Normalized text with single spaces between words ("" when there are no words).
static func normalize_text(text: String) -> String:
	return " ".join(normalize_words(text))


## Build proportional segments (one per word) for a line / duration in seconds. Used whenever a
## clip has text but no usable timing segments (generated clips, Whisper without segments, ...).
static func build_synthetic_segments(text: String, duration: float) -> Array:
	var segments: Array = []
	var cleaned: String = text.strip_edges()
	if cleaned.is_empty() or not is_finite(duration) or duration <= 0.0:
		return segments
	var tokens: Array = _tokenize(cleaned)
	if tokens.is_empty():
		return segments
	var total_chars: int = maxi(1, cleaned.length())
	for tok_v in tokens:
		var tok: Dictionary = tok_v
		var start_idx: int = int(tok["start"])
		var length: int = int(tok["length"])
		var start_t: float = duration * float(start_idx) / float(total_chars)
		var end_t: float = duration * float(start_idx + length) / float(total_chars)
		segments.append({
			"start": snappedf(clampf(start_t, 0.0, duration), 0.0001),
			"end": snappedf(clampf(end_t, start_t, duration), 0.0001),
			"text": str(tok["word"]),
		})
	return segments


# ---------------------------------------------------------------------------
# Parsing / matching internals
# ---------------------------------------------------------------------------

static func _is_alnum(ch: String) -> bool:
	if ch.is_empty():
		return false
	var c: int = ch.unicode_at(0)
	return (c >= 48 and c <= 57) or (c >= 97 and c <= 122)


static func _tokenize(text: String) -> Array:
	# Returns [{word, start, length}] where start/length are character offsets into `text`.
	var tokens: Array = []
	if text.is_empty():
		return tokens
	var lower: String = text.to_lower()
	var current: String = ""
	var start_idx: int = -1
	for i in range(lower.length()):
		var ch: String = lower.substr(i, 1)
		if _is_alnum(ch):
			if start_idx < 0:
				start_idx = i
			current += ch
		elif current != "":
			tokens.append({"word": current, "start": start_idx, "length": i - start_idx})
			current = ""
			start_idx = -1
	if current != "":
		tokens.append({"word": current, "start": start_idx, "length": lower.length() - start_idx})
	return tokens


static func _contains_line(haystack_norm: String, line_norm: String) -> bool:
	if haystack_norm.is_empty() or line_norm.is_empty():
		return false
	if haystack_norm == line_norm:
		return true
	# Pad so the match respects word boundaries ("me" does not match inside "come here").
	return (" " + haystack_norm + " ").find(" " + line_norm + " ") != -1


static func _as_float(v: Variant, fallback: float = 0.0) -> float:
	if v is float:
		return v as float
	if v is int:
		return float(v as int)
	if v is String and (v as String).is_valid_float():
		return (v as String).to_float()
	return fallback


static func _as_text(v: Variant) -> String:
	if v is String:
		return v as String
	if v is StringName:
		return str(v)
	return ""


static func _parse_samples(v: Variant) -> PackedFloat32Array:
	if v is PackedFloat32Array:
		return v as PackedFloat32Array
	if v is Array:
		var out: PackedFloat32Array = PackedFloat32Array()
		var arr: Array = v as Array
		for item in arr:
			if item is float or item is int:
				out.append(float(item))
			else:
				out.append(0.0)
		return out
	return PackedFloat32Array()


## Validate + prepare a single input clip for matching. Returns {} when unusable.
static func _parse_clip(raw: Dictionary, index: int) -> Dictionary:
	var rate_v: Variant = raw.get("sample_rate", SAMPLE_RATE)
	var rate: float = _as_float(rate_v, float(SAMPLE_RATE))
	if rate > 0.0 and int(round(rate)) != SAMPLE_RATE:
		return {}  # only 16 kHz clips are spliced (no resampling in the splicer)
	var samples: PackedFloat32Array = _parse_samples(raw.get("samples", null))
	if samples.is_empty():
		return {}
	var clip_id: String = _as_text(raw.get("clip_id", "")).strip_edges()
	if clip_id.is_empty():
		clip_id = "clip_%d" % index
	var text: String = _as_text(raw.get("text", ""))
	var text_norm: String = normalize_text(text)

	var segments: Array = []
	var raw_segments: Variant = raw.get("segments", null)
	if raw_segments is Array:
		for seg_v in (raw_segments as Array):
			if not (seg_v is Dictionary):
				continue
			var seg_raw: Dictionary = seg_v as Dictionary
			var seg_text: String = _as_text(seg_raw.get("text", "")).strip_edges()
			if seg_text.is_empty():
				continue
			var start_t: float = _as_float(seg_raw.get("start", 0.0), 0.0)
			var end_t: float = _as_float(seg_raw.get("end", 0.0), 0.0)
			if not is_finite(start_t) or not is_finite(end_t):
				continue
			start_t = maxf(0.0, start_t)
			var seg_start: int = clampi(int(round(start_t * SAMPLE_RATE)), 0, samples.size())
			var seg_end: int = clampi(int(round(end_t * SAMPLE_RATE)), 0, samples.size())
			if seg_end - seg_start < 2:
				continue
			var tokens: Array = _tokenize(seg_text)
			if tokens.is_empty():
				continue
			segments.append({
				"start": seg_start,
				"end": seg_end,
				"text": seg_text,
				"norm": normalize_text(seg_text),
				"text_len": maxi(1, seg_text.length()),
				"tokens": tokens,
				"used": false,
			})

	# Fallback: no usable timed segments -> treat whole transcript as spanning the clip.
	if segments.is_empty() and not text.is_empty() and samples.size() >= 2:
		var tokens2: Array = _tokenize(text)
		if not tokens2.is_empty():
			segments.append({
				"start": 0,
				"end": samples.size(),
				"text": text,
				"norm": text_norm,
				"text_len": maxi(1, text.length()),
				"tokens": tokens2,
				"used": false,
			})

	return {
		"clip_id": clip_id,
		"samples": samples,
		"text": text,
		"text_norm": text_norm,
		"segments": segments,
	}


## Find the word inside any segment of any clip. First unused occurrence wins; if every
## occurrence was already consumed by an earlier word, the first occurrence is reused.
static func _find_word(clips: Array, word: String) -> Dictionary:
	for allow_used in [false, true]:
		for clip_v in clips:
			var clip: Dictionary = clip_v
			var segs: Array = clip["segments"]
			for seg_v in segs:
				var seg: Dictionary = seg_v
				var tokens: Array = seg["tokens"]
				for tok_v in tokens:
					var tok: Dictionary = tok_v
					if str(tok["word"]) != word:
						continue
					if bool(seg["used"]) and not bool(allow_used):
						continue
					seg["used"] = true
					return {
						"samples": clip["samples"],
						"seg_start": int(seg["start"]),
						"seg_end": int(seg["end"]),
						"text_len": int(seg["text_len"]),
						"char_idx": int(tok["start"]),
						"char_len": int(tok["length"]),
					}
	return {}


## Proportional time slice for a word within its segment, clamped to 0.06–0.5 s and to the
## segment's sample bounds.
static func _word_slice_bounds(seg_start: int, seg_end: int, text_len: int, char_idx: int, char_len: int) -> Vector2i:
	var seg_len: int = seg_end - seg_start
	if seg_len <= 0:
		return Vector2i(seg_start, seg_start)
	var tl: float = float(maxi(text_len, 1))
	var start_ratio: float = clampf(float(char_idx) / tl, 0.0, 1.0)
	var end_ratio: float = clampf(float(char_idx + char_len) / tl, 0.0, 1.0)
	if end_ratio <= start_ratio:
		end_ratio = minf(1.0, start_ratio + 0.05)
	var w_start: int = seg_start + int(floor(float(seg_len) * start_ratio))
	var w_end: int = seg_start + int(ceil(float(seg_len) * end_ratio))
	w_start = clampi(w_start, seg_start, seg_end)
	w_end = clampi(w_end, seg_start, seg_end)

	var min_len: int = mini(MIN_WORD_SAMPLES, seg_len)
	var max_len: int = mini(MAX_WORD_SAMPLES, seg_len)
	if w_end - w_start < min_len:
		w_end = mini(seg_end, w_start + min_len)
		w_start = maxi(seg_start, w_end - min_len)
		if w_end - w_start < min_len:
			# Segment is shorter than min_len: take the whole segment.
			w_start = seg_start
			w_end = seg_end
	if w_end - w_start > max_len:
		w_end = w_start + max_len
	w_start = clampi(w_start, seg_start, seg_end)
	w_end = clampi(w_end, w_start, seg_end)
	return Vector2i(w_start, w_end)


## Copy [start, end) from src with linear 8 ms fade-in / fade-out.
static func _extract_faded_slice(src: PackedFloat32Array, start: int, end: int) -> PackedFloat32Array:
	var a: int = clampi(start, 0, src.size())
	var b: int = clampi(end, 0, src.size())
	var n: int = b - a
	var slice: PackedFloat32Array = PackedFloat32Array()
	if n <= 0:
		return slice
	slice.resize(n)
	for i in range(n):
		slice[i] = src[a + i]
	if n >= 2:
		var fade: int = mini(FADE_SAMPLES if n >= FADE_SAMPLES * 2 else n / 2, n / 2)
		if fade > 0:
			for i in range(fade):
				var g: float = float(i) / float(fade)
				slice[i] = slice[i] * g
				slice[n - 1 - i] = slice[n - 1 - i] * g
	return slice


static func _silence(count: int) -> PackedFloat32Array:
	var sil: PackedFloat32Array = PackedFloat32Array()
	if count <= 0:
		return sil
	sil.resize(count)
	sil.fill(0.0)
	return sil


static func _peak_normalize(samples: PackedFloat32Array, target_peak: float) -> void:
	var peak: float = 0.0
	for i in range(samples.size()):
		var v: float = absf(samples[i])
		if v > peak:
			peak = v
	if peak < 0.0001:
		return
	var scale: float = target_peak / peak
	for i in range(samples.size()):
		samples[i] = clampf(samples[i] * scale, -1.0, 1.0)
