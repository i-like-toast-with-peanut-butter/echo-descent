extends Node
## VoicePool autoload (ROADMAP §5.4) — persistent voice clip store, pending harvest queue and
## chunked manifest/clip replication for Echo Descent.
##
## Storage layout (all under user://voice_pool/):
##   <uuid>/manifest.json            {uuid, clips: [clip meta...]}
##   <uuid>/<clip_id>.wav            16 kHz mono PCM16 WAV
##   <uuid>/pending/index.json       {uuid, clips: [clip meta...]}  (local pending harvest only)
##   <uuid>/pending/<clip_id>.wav
##
## Clip metadata schema (JSON-safe):
##   {clip_id, uuid, file, text, segments:[{start,end,text}], duration, source, purpose,
##    created_at, transcribed}
##   source:  "recorded" | "calibration" | "spliced" | "generated"
##   purpose: "calibration" | "live" | "harvest" | "generated" | "manual"
##
## Networking (only when NetworkManager.is_online() and an active multiplayer peer exists):
##   Uploads   client -> host (peer 1):  _upload_begin / _upload_chunk / _upload_end
##   Downloads host -> client:          _download_begin / _download_chunk / _download_end
##   Host -> clients:                   _manifest_sync, _clip_transcript
##   Client -> host:                    _request_clip
## All binary payloads travel in chunks <= GameConfig.RPC_CHUNK_BYTES over reliable RPCs.
## Every uuid / clip_id / xfer_id is strictly validated before it is ever used in a path or
## accepted from the network. Clients never call external AI services from this script.

signal manifests_updated(manifests: Dictionary)
signal clip_added(clip: Dictionary)
signal clip_transcribed(clip_id: String, text: String, segments: Array)
signal live_snippet_ready(clip: Dictionary, wav_bytes: PackedByteArray, meta: Dictionary)
signal harvest_progress(done: int, total: int)

const POOL_ROOT := "user://voice_pool"
const MANIFEST_FILE := "manifest.json"
const PENDING_DIR := "pending"
const PENDING_INDEX := "index.json"
const LOCAL_UUID_FILE := "local_uuid.txt"
const WAV_UTILS_PATH := "res://scripts/util/wav_utils.gd"

const SAMPLE_RATE := 16000
const MAX_CLIP_BYTES := 1000000
const MAX_TRANSFER_BYTES := 1000000
const CHUNK_BYTES_CAP := 16384
const MAX_META_TEXT := 4000
const MAX_SEGMENTS := 256
const MAX_ID_LEN := 64
const MAX_XFER_LEN := 96
const TRANSFER_TTL_SEC := 60.0
const MAX_ACTIVE_UPLOADS_PER_PEER := 4
const MAX_ACTIVE_UPLOADS := 32
const MAX_ACTIVE_DOWNLOADS := 32
const MAX_DECODED_CACHE := 64
const OUTBOX_TTL_SEC := 30.0
const CLIP_REQUEST_COOLDOWN_SEC := 2.0

## Storage retention (M5): keeps user://voice_pool bounded during endless multi-run play.
##   CLIP_CAP_PER_UUID  : at most this many clips per voice uuid (default 160).
##   TOTAL_CLIP_BYTES_CAP: at most this many total canonical WAV bytes across all manifests
##                         (default 64 MB; estimated as 44 + duration * 16000 * 2 bytes per clip).
## When either limit is exceeded the OLDEST non-calibration clips are pruned first (by
## created_at ascending, then clip_id). Never pruned: calibration clips, clips referenced by
## active director state (live pending events, deferred harvest, transcription queue, last
## delivered action), and the clip that has just been saved. Pruning removes the WAV file,
## the manifest entry and rewrites manifest.json; missing files are tolerated. Set the instance
## limits max_clips_per_uuid / max_total_clip_bytes to 0 to disable that dimension.
const CLIP_CAP_PER_UUID := 160
const TOTAL_CLIP_BYTES_CAP := 64 * 1024 * 1024
const WAV_HEADER_BYTES := 44

const VALID_SOURCES: Array[String] = ["recorded", "calibration", "spliced", "generated"]
const VALID_PURPOSES: Array[String] = ["calibration", "live", "harvest", "generated", "manual"]
const TRANSCRIBE_PURPOSES: Array[String] = ["calibration", "harvest", "manual"]

# uuid -> {uuid: String, clips: Array[Dictionary]}
var _manifests: Dictionary = {}
# clip_id -> {uuid: String, meta: Dictionary} (meta references the manifest dictionary)
var _clip_index: Dictionary = {}
# clip_id -> {clip_id, samples, sample_rate, text, segments}
var _decoded_cache: Dictionary = {}
# Host side: xfer_id -> {peer_id, uuid, clip_id, meta, total_bytes, data, purpose, created}
var _uploads: Dictionary = {}
# Client side: xfer_id -> {meta, total_bytes, data, created}
var _downloads: Dictionary = {}
# Local pending harvest: clip_id -> meta
var _pending: Dictionary = {}
var _pending_uuid: String = ""
# Client side optimistic clips awaiting host confirmation: clip_id -> {clip, expires}
var _outbox: Dictionary = {}
# Client side request throttling: clip_id -> last request time (seconds)
var _clip_requests: Dictionary = {}

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _xfer_seq: int = 0
var _fallback_uuid: String = ""
var _local_uuid_override: String = ""  # test hook; leave empty in production
# Retention limits are instance vars (defaults = constants above) so tests can lower them;
# 0 disables that dimension.
var max_clips_per_uuid: int = CLIP_CAP_PER_UUID
var max_total_clip_bytes: int = TOTAL_CLIP_BYTES_CAP

# Lightweight debug counters (read-only snapshot via get_debug_stats()).
var _stat_manifest_syncs_sent: int = 0
var _stat_manifest_syncs_received: int = 0
var _stat_upload_begins_accepted: int = 0
var _stat_upload_begins_rejected: int = 0
var _stat_upload_chunks: int = 0
var _stat_uploads_completed: int = 0
var _stat_uploads_dropped: int = 0
var _stat_download_chunks: int = 0
var _stat_downloads_completed: int = 0
var _stat_downloads_dropped: int = 0
var _stat_clips_streamed: int = 0
var _stat_clip_requests_served: int = 0
var _stat_transcripts_sent: int = 0
var _stat_transcripts_received: int = 0
var _stat_max_chunk_bytes: int = 0
var _stat_pruned_clips: int = 0
var _stat_pruned_bytes: int = 0
var _stat_orphan_files_removed: int = 0


func _init() -> void:
	_rng.randomize()


func _ready() -> void:
	_rng.randomize()
	_ensure_dir(POOL_ROOT)
	_load_manifests_from_disk()
	# Retention on startup: trim an oversized store before serving it (no live pending exists
	# yet during VoicePool's own _ready, so only calibration / explicit protections apply).
	if _prune_storage([], false) > 0:
		manifests_updated.emit(get_manifests())
	_connect_network_signals()


func _process(_delta: float) -> void:
	# Periodic pruning keeps transfer buffers bounded even if peers stall mid-transfer.
	if not _uploads.is_empty() or not _downloads.is_empty() or not _outbox.is_empty():
		_prune_transfers()
		_prune_outbox()


func _connect_network_signals() -> void:
	var net: Node = _net()
	if net == null:
		return
	if net.has_signal("player_registered"):
		var cb: Callable = Callable(self, "_on_player_registered")
		if not net.is_connected("player_registered", cb):
			net.connect("player_registered", cb)
	if net.has_signal("connection_closed"):
		var cb2: Callable = Callable(self, "_on_connection_closed")
		if not net.is_connected("connection_closed", cb2):
			net.connect("connection_closed", cb2)


# ===========================================================================
# Public storage API
# ===========================================================================

func get_local_uuid() -> String:
	if not _local_uuid_override.is_empty():
		return _sanitize_uuid(_local_uuid_override)
	var net: Node = _net()
	if net != null:
		if net.has_method("get_local_info"):
			var info_v: Variant = net.call("get_local_info")
			if info_v is Dictionary:
				var u: String = _sanitize_uuid(_as_string((info_v as Dictionary).get("uuid", "")))
				if not u.is_empty():
					return u
		var prof_v: Variant = net.get("profile")
		if prof_v is Dictionary:
			var u2: String = _sanitize_uuid(_as_string((prof_v as Dictionary).get("uuid", "")))
			if not u2.is_empty():
				return u2
	if _fallback_uuid.is_empty():
		_fallback_uuid = _load_or_create_fallback_uuid()
	return _fallback_uuid


func get_manifests() -> Dictionary:
	return _manifests.duplicate(true)


func get_all_clips() -> Array:
	var out: Array = []
	for uuid_v in _manifests.keys():
		var m_v: Variant = _manifests[uuid_v]
		if not (m_v is Dictionary):
			continue
		var clips_v: Variant = (m_v as Dictionary).get("clips", [])
		if not (clips_v is Array):
			continue
		for clip_v in (clips_v as Array):
			if clip_v is Dictionary:
				out.append((clip_v as Dictionary).duplicate(true))
	return out


func get_clips_for_uuid(uuid: String) -> Array:
	var u: String = _sanitize_uuid(uuid)
	if u.is_empty():
		return []
	var m_v: Variant = _manifests.get(u, null)
	if not (m_v is Dictionary):
		return []
	var clips_v: Variant = (m_v as Dictionary).get("clips", [])
	if not (clips_v is Array):
		return []
	return (clips_v as Array).duplicate(true)


func get_clip_meta(clip_id: String) -> Dictionary:
	var entry: Dictionary = _clip_entry(clip_id)
	if entry.is_empty():
		return {}
	var meta_v: Variant = entry.get("meta", null)
	if meta_v is Dictionary:
		return (meta_v as Dictionary).duplicate(true)
	return {}


func get_clip_path(clip_id: String) -> String:
	var entry: Dictionary = _clip_entry(clip_id)
	if entry.is_empty():
		return ""
	return _clip_path(_as_string(entry.get("uuid", "")), clip_id)


func get_clip_bytes(clip_id: String) -> PackedByteArray:
	var entry: Dictionary = _clip_entry(clip_id)
	if entry.is_empty():
		return PackedByteArray()
	var path: String = _clip_path(_as_string(entry.get("uuid", "")), clip_id)
	var bytes: PackedByteArray = _read_file_bytes(path)
	if bytes.is_empty() and _is_online_client():
		_maybe_request_clip(clip_id)
	return bytes


func get_clip_samples(clip_id: String) -> PackedFloat32Array:
	var decoded: Dictionary = _get_decoded_clip(clip_id)
	if decoded.is_empty():
		return PackedFloat32Array()
	var samples_v: Variant = decoded.get("samples", null)
	if samples_v is PackedFloat32Array:
		return samples_v as PackedFloat32Array
	return PackedFloat32Array()


## Decoded clips for a voice uuid in the shape AudioSplicer.compose() expects:
## [{clip_id, samples, sample_rate: 16000, text, segments}]. Clips whose audio file is missing
## or undecodable are skipped.
func get_decoded_clips_for_uuid(uuid: String) -> Array:
	var out: Array = []
	for clip_v in get_clips_for_uuid(uuid):
		if not (clip_v is Dictionary):
			continue
		var clip: Dictionary = clip_v as Dictionary
		var cid: String = _as_string(clip.get("clip_id", ""))
		if cid.is_empty():
			continue
		var decoded: Dictionary = _get_decoded_clip(cid)
		if decoded.is_empty():
			continue
		var text: String = _as_string(clip.get("text", ""))
		var duration: float = _as_float(clip.get("duration", 0.0), 0.0)
		var segs: Array = _normalize_segments(clip.get("segments", []), text, duration)
		out.append({
			"clip_id": cid,
			"samples": decoded.get("samples", PackedFloat32Array()),
			"sample_rate": SAMPLE_RATE,
			"text": text,
			"segments": segs,
		})
	return out


func is_host() -> bool:
	return _net_is_host()


## Debug snapshot of VoicePool transfer/sync counters and in-memory queue sizes (M3 diagnostics).
func get_debug_stats() -> Dictionary:
	return {
		"manifest_syncs_sent": _stat_manifest_syncs_sent,
		"manifest_syncs_received": _stat_manifest_syncs_received,
		"upload_begins_accepted": _stat_upload_begins_accepted,
		"upload_begins_rejected": _stat_upload_begins_rejected,
		"upload_chunks": _stat_upload_chunks,
		"uploads_completed": _stat_uploads_completed,
		"uploads_dropped": _stat_uploads_dropped,
		"download_chunks": _stat_download_chunks,
		"downloads_completed": _stat_downloads_completed,
		"downloads_dropped": _stat_downloads_dropped,
		"clips_streamed": _stat_clips_streamed,
		"clip_requests_served": _stat_clip_requests_served,
		"transcripts_sent": _stat_transcripts_sent,
		"transcripts_received": _stat_transcripts_received,
		"max_chunk_bytes": _stat_max_chunk_bytes,
		"chunk_cap_bytes": _chunk_bytes(),
		"active_uploads": _uploads.size(),
		"active_downloads": _downloads.size(),
		"outbox": _outbox.size(),
		"pending": _pending.size(),
		"manifests": _manifests.size(),
		"clips": _clip_index.size(),
		"total_clip_bytes": _total_clip_bytes(),
		"max_clips_per_uuid": max_clips_per_uuid,
		"max_total_clip_bytes": max_total_clip_bytes,
		"pruned_clips_total": _stat_pruned_clips,
		"pruned_bytes_total": _stat_pruned_bytes,
		"orphan_files_removed_total": _stat_orphan_files_removed,
	}


## Public retention entry point: enforce the storage caps now (see CLIP_CAP_PER_UUID /
## TOTAL_CLIP_BYTES_CAP). Returns the number of clips pruned. Also safe to call periodically.
func prune_storage() -> int:
	return _prune_storage([], true)


# ===========================================================================
# Recording / harvesting / calibration
# ===========================================================================

## Add a locally recorded clip.
## mode "immediate": host registers + transcribes; a client uploads immediately to the host;
##                   when offline/not connected it degrades to a local-only registration.
## mode "harvest":   saved under pending/ and uploaded/transcribed in a batch at the Airlock.
func add_local_clip(samples: PackedFloat32Array, meta: Dictionary = {}, mode: String = "immediate") -> Dictionary:
	if samples.is_empty():
		return {}
	# Canonical 16 kHz PCM16 WAV = 44-byte header + 2 bytes per sample. Reject clips that would
	# exceed the 1 MB storage/transfer cap before spending time encoding them.
	if samples.size() * 2 + 44 > MAX_CLIP_BYTES:
		return {}
	var uuid: String = get_local_uuid()
	if uuid.is_empty():
		return {}
	var raw: Dictionary = meta.duplicate(true) if meta is Dictionary else {}
	var purpose: String = _as_string(raw.get("purpose", ""), "").strip_edges().to_lower()
	var source: String = _as_string(raw.get("source", ""), "").strip_edges().to_lower()
	if purpose.is_empty():
		if mode == "harvest":
			purpose = "harvest"
		elif source == "calibration":
			purpose = "calibration"
		elif source == "spliced" or source == "generated":
			purpose = "generated"
		else:
			purpose = "manual"
	if not VALID_PURPOSES.has(purpose):
		purpose = "harvest" if mode == "harvest" else "manual"
	if source.is_empty():
		if purpose == "calibration":
			source = "calibration"
		elif purpose == "generated":
			source = "generated"
		else:
			source = "recorded"
	if not VALID_SOURCES.has(source):
		source = "recorded"
	if mode == "harvest":
		# Pending harvest clips are always recorded speech awaiting host transcription; a stray
		# caller-supplied purpose/source (e.g. "live") must not change how they are flushed.
		purpose = "harvest"
		source = "recorded"
	raw["purpose"] = purpose
	raw["source"] = source

	_ensure_pending_loaded()
	var clip_id: String = _as_string(raw.get("clip_id", ""), "").strip_edges()
	if not _is_valid_clip_id(clip_id) or _clip_index.has(clip_id) or _pending.has(clip_id):
		clip_id = _generate_clip_id()
	raw["clip_id"] = clip_id
	raw["uuid"] = uuid
	raw["duration"] = float(samples.size()) / float(SAMPLE_RATE)
	var clip_meta: Dictionary = _normalize_clip_meta(raw, clip_id, uuid, source, purpose)
	var wav_bytes: PackedByteArray = _encode_wav_16k(samples)
	if wav_bytes.is_empty() or wav_bytes.size() > MAX_CLIP_BYTES:
		return {}

	if mode == "harvest":
		return _save_pending(uuid, clip_meta, wav_bytes)

	if _is_online_client():
		# Client: optimistic local registration + chunked upload to the host.
		var saved: Dictionary = _save_clip_record(uuid, clip_id, clip_meta, wav_bytes)
		if saved.is_empty():
			return {}
		clip_added.emit(saved.duplicate(true))
		_outbox[clip_id] = {"clip": saved.duplicate(true), "expires": _now_sec() + OUTBOX_TTL_SEC}
		_prune_outbox()
		var upload_meta: Dictionary = saved.duplicate(true)
		if purpose == "live":
			var rt: Dictionary = _runtime_live_meta(raw)
			for key in rt.keys():
				upload_meta[key] = rt[key]
		_send_client_upload(uuid, clip_id, upload_meta, wav_bytes, purpose)
		return saved

	if _net_is_online() and not _net_is_host():
		return {}
	if _net_is_host():
		var runtime_meta: Dictionary = {}
		if purpose == "live":
			runtime_meta = _runtime_live_meta(raw)
		return _host_commit_clip(uuid, clip_id, clip_meta, wav_bytes, runtime_meta)
	# Offline local-only registration (menu / tests / solo without a network peer).
	return _local_only_commit(uuid, clip_id, clip_meta, wav_bytes)


## Calibration recording (10 s) for the local player's uuid. 16 kHz mono samples in.
func register_calibration_clip(samples: PackedFloat32Array) -> Dictionary:
	return add_local_clip(samples, {"purpose": "calibration", "source": "calibration"}, "immediate")


## Live speech snippet (WAV bytes) captured by VoiceService. Host saves, syncs and raises
## live_snippet_ready for AIDirector gating; a client uploads it to the host.
func submit_live_snippet(wav_bytes: PackedByteArray, meta: Dictionary) -> void:
	if wav_bytes.size() < 44 or wav_bytes.size() > MAX_CLIP_BYTES:
		return
	if not _has_riff_magic(wav_bytes):
		return
	var samples: PackedFloat32Array = _decode_wav_to_16k_mono(wav_bytes)
	if samples.is_empty():
		return
	var raw: Dictionary = meta.duplicate(true) if meta is Dictionary else {}
	raw["purpose"] = "live"
	if _as_string(raw.get("source", ""), "").is_empty():
		raw["source"] = "recorded"
	add_local_clip(samples, raw, "immediate")


## Save a harvest clip into the local pending queue (not yet visible to the host AI).
func stage_harvest_clip(samples: PackedFloat32Array, meta: Dictionary = {}) -> Dictionary:
	var raw: Dictionary = meta.duplicate(true) if meta is Dictionary else {}
	raw["purpose"] = "harvest"
	if _as_string(raw.get("source", ""), "").is_empty():
		raw["source"] = "recorded"
	return add_local_clip(samples, raw, "harvest")


## Upload/promote pending harvest clips. Host (and offline local play): promote into the pool
## and queue transcription. Client: chunk-upload each pending clip to the host and clear it
## locally. Returns the number of clips flushed.
func flush_pending_harvest() -> int:
	_ensure_pending_loaded()
	if _pending.is_empty():
		return 0
	var uuid: String = get_local_uuid()
	if uuid.is_empty():
		return 0
	var ids: Array = _pending.keys()
	ids.sort()
	var total: int = ids.size()
	var done: int = 0

	if _is_online_client():
		if not _is_rpc_available():
			return 0
		for cid_v in ids:
			var cid: String = str(cid_v)
			var meta_v: Variant = _pending.get(cid, null)
			if not (meta_v is Dictionary):
				continue
			var meta: Dictionary = _normalize_clip_meta(meta_v as Dictionary, cid, uuid, "recorded", "harvest")
			meta["purpose"] = "harvest"
			meta["source"] = "recorded"
			var bytes: PackedByteArray = _read_file_bytes(_pending_wav_path(uuid, cid))
			if bytes.is_empty() or bytes.size() > MAX_CLIP_BYTES or not _has_riff_magic(bytes):
				_erase_pending(cid)
				continue
			if not _send_client_upload(uuid, cid, meta, bytes, "harvest"):
				continue
			_erase_pending(cid)
			done += 1
			harvest_progress.emit(done, total)
		return done

	for cid_v in ids:
		var cid2: String = str(cid_v)
		var meta_v2: Variant = _pending.get(cid2, null)
		if not (meta_v2 is Dictionary):
			continue
		var cm: Dictionary = _normalize_clip_meta(meta_v2 as Dictionary, cid2, uuid, "recorded", "harvest")
		cm["purpose"] = "harvest"
		cm["source"] = "recorded"
		cm["transcribed"] = false
		cm["text"] = ""
		cm["segments"] = []
		var bytes2: PackedByteArray = _read_file_bytes(_pending_wav_path(uuid, cid2))
		if bytes2.is_empty() or bytes2.size() > MAX_CLIP_BYTES or not _has_riff_magic(bytes2):
			_erase_pending(cid2)
			continue
		var clip: Dictionary = {}
		if _net_is_host():
			clip = _host_commit_clip(uuid, cid2, cm, bytes2, {})
		elif not _net_is_online():
			clip = _local_only_commit(uuid, cid2, cm, bytes2)
		if clip.is_empty():
			continue
		_erase_pending(cid2)
		done += 1
		harvest_progress.emit(done, total)
	return done


## Called by every peer on entering the Airlock: flush pending harvest clips, then let the host
## director advance its own pending + transcription queue.
func begin_airlock_harvest() -> void:
	flush_pending_harvest()
	if _net_is_host():
		var d: Node = _director()
		if d != null and d.has_method("on_airlock_harvest"):
			d.call("on_airlock_harvest")


func get_pending_count() -> int:
	_ensure_pending_loaded()
	return _pending.size()


## Host-only: persist a generated / spliced clip (for a dead or living player's voice uuid),
## broadcast the manifest and immediately stream the clip to every connected client. When
## offline this stores the clip locally (useful for tests / solo tooling).
func host_add_generated_clip(samples: PackedFloat32Array, meta: Dictionary) -> Dictionary:
	if samples.is_empty():
		return {}
	if samples.size() * 2 + 44 > MAX_CLIP_BYTES:
		return {}
	if _net_is_online() and not _net_is_host():
		return {}
	var raw: Dictionary = meta.duplicate(true) if meta is Dictionary else {}
	var uuid: String = _sanitize_uuid(_as_string(raw.get("uuid", ""), ""))
	if uuid.is_empty():
		uuid = get_local_uuid()
	if uuid.is_empty():
		return {}
	var source: String = _as_string(raw.get("source", ""), "").strip_edges().to_lower()
	if not VALID_SOURCES.has(source):
		source = "generated"
	var purpose: String = _as_string(raw.get("purpose", ""), "").strip_edges().to_lower()
	if not VALID_PURPOSES.has(purpose):
		purpose = "generated"
	var clip_id: String = _as_string(raw.get("clip_id", ""), "").strip_edges()
	if not _is_valid_clip_id(clip_id) or _clip_index.has(clip_id):
		clip_id = _generate_clip_id()
	raw["clip_id"] = clip_id
	raw["uuid"] = uuid
	raw["source"] = source
	raw["purpose"] = purpose
	raw["duration"] = float(samples.size()) / float(SAMPLE_RATE)
	var text: String = _as_string(raw.get("text", ""), "").strip_edges()
	var tr_v: Variant = raw.get("transcribed", null)
	if not (tr_v is bool):
		raw["transcribed"] = not text.is_empty()
	var cm: Dictionary = _normalize_clip_meta(raw, clip_id, uuid, source, purpose)
	var wav_bytes: PackedByteArray = _encode_wav_16k(samples)
	if wav_bytes.is_empty() or wav_bytes.size() > MAX_CLIP_BYTES:
		return {}
	if _net_is_host():
		return _host_commit_clip(uuid, clip_id, cm, wav_bytes, {})
	return _local_only_commit(uuid, clip_id, cm, wav_bytes)


## Host-only: attach a finished transcript to a clip, persist the manifest and broadcast.
func apply_transcript(clip_id: String, text: String, segments: Array) -> void:
	if not _net_is_host():
		return
	_apply_transcript_local(clip_id, text, segments, true)


## Client helper: ask the host to stream a clip that is listed in the manifest but missing
## locally. Safe no-op when offline or hosting.
func request_clip(clip_id: String) -> void:
	if not _is_online_client():
		return
	if not _is_valid_clip_id(clip_id) or not _clip_index.has(clip_id):
		return
	_clip_requests[clip_id] = _now_sec()
	rpc_id(1, "_request_clip", clip_id)


# ===========================================================================
# Host-side commit / transcription plumbing
# ===========================================================================

func _host_commit_clip(uuid: String, clip_id: String, meta: Dictionary, wav_bytes: PackedByteArray, runtime_meta: Dictionary) -> Dictionary:
	if not _is_valid_uuid(uuid) or not _is_valid_clip_id(clip_id):
		return {}
	var clip: Dictionary = _save_clip_record(uuid, clip_id, meta, wav_bytes)
	if clip.is_empty():
		return {}
	if _am_online_host():
		_broadcast_manifest_sync()
		_stream_clip_to_all_clients(clip_id, clip, wav_bytes)
	clip_added.emit(clip.duplicate(true))
	var purpose: String = _as_string(clip.get("purpose", ""))
	if purpose == "live":
		var rt: Dictionary = runtime_meta.duplicate(true)
		live_snippet_ready.emit(clip.duplicate(true), wav_bytes, rt)
	elif TRANSCRIBE_PURPOSES.has(purpose) and not bool(clip.get("transcribed", false)):
		_request_transcription(clip_id)
	return clip


func _local_only_commit(uuid: String, clip_id: String, meta: Dictionary, wav_bytes: PackedByteArray) -> Dictionary:
	var clip: Dictionary = _save_clip_record(uuid, clip_id, meta, wav_bytes)
	if clip.is_empty():
		return {}
	clip_added.emit(clip.duplicate(true))
	return clip


func _request_transcription(clip_id: String) -> void:
	if not _net_is_host():
		return
	var d: Node = _director()
	if d != null and d.has_method("queue_transcription"):
		d.call("queue_transcription", clip_id)


func _apply_transcript_local(clip_id: String, text: String, segments: Array, broadcast: bool) -> bool:
	if not _is_valid_clip_id(clip_id):
		return false
	var entry: Dictionary = _clip_entry(clip_id)
	if entry.is_empty():
		return false
	var uuid: String = _as_string(entry.get("uuid", ""))
	var m_v: Variant = _manifests.get(uuid, null)
	if not (m_v is Dictionary):
		return false
	var manifest: Dictionary = m_v as Dictionary
	var clips_v: Variant = manifest.get("clips", [])
	if not (clips_v is Array):
		return false
	var clips: Array = clips_v as Array
	var clean_text: String = text.strip_edges()
	if clean_text.length() > MAX_META_TEXT:
		clean_text = clean_text.substr(0, MAX_META_TEXT)
	var duration: float = 0.0
	var target: Dictionary = {}
	for clip_v in clips:
		if clip_v is Dictionary and _as_string((clip_v as Dictionary).get("clip_id", "")) == clip_id:
			target = clip_v as Dictionary
			duration = _as_float(target.get("duration", 0.0), 0.0)
			break
	if target.is_empty():
		return false
	var segs_clean: Array = _normalize_segments(segments, clean_text, duration)
	target["text"] = clean_text
	target["segments"] = segs_clean
	target["transcribed"] = true
	_persist_manifest(uuid)
	if _decoded_cache.has(clip_id):
		var cached_v: Variant = _decoded_cache[clip_id]
		if cached_v is Dictionary:
			(cached_v as Dictionary)["text"] = clean_text
			(cached_v as Dictionary)["segments"] = segs_clean.duplicate(true)
	clip_transcribed.emit(clip_id, clean_text, segs_clean.duplicate(true))
	manifests_updated.emit(get_manifests())
	if broadcast and _am_online_host():
		var peers: Array = multiplayer.get_peers()
		if not peers.is_empty():
			rpc("_clip_transcript", clip_id, clean_text, segs_clean)
			_stat_transcripts_sent += peers.size()
	return true


# ===========================================================================
# RPCs — uploads (any peer -> host)
# ===========================================================================

@rpc("any_peer", "call_remote", "reliable")
func _upload_begin(xfer_id: String, uuid: String, clip_id: String, meta: Dictionary, total_bytes: int, purpose: String) -> void:
	if not _am_online_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1:
		return
	_prune_transfers()
	if not _is_valid_xfer_id(xfer_id) or _uploads.has(xfer_id):
		_stat_upload_begins_rejected += 1
		return
	if not _is_valid_uuid(uuid) or not _is_valid_clip_id(clip_id):
		_stat_upload_begins_rejected += 1
		return
	if total_bytes < 44 or total_bytes > MAX_TRANSFER_BYTES:
		_stat_upload_begins_rejected += 1
		return
	var roster: Dictionary = _roster()
	if not roster.has(sender):
		_stat_upload_begins_rejected += 1
		return
	var sender_uuid: String = _roster_uuid(roster, sender)
	if sender_uuid.is_empty() or uuid != sender_uuid:
		_stat_upload_begins_rejected += 1
		return
	var p: String = purpose.strip_edges().to_lower()
	if not VALID_PURPOSES.has(p):
		p = "manual"
	# A peer may not overwrite a clip id that belongs to a different voice uuid.
	var existing_v: Variant = _clip_index.get(clip_id, null)
	if existing_v is Dictionary and _as_string((existing_v as Dictionary).get("uuid", "")) != uuid:
		_stat_upload_begins_rejected += 1
		return
	var per_peer: int = 0
	for key_v in _uploads.keys():
		var t_v: Variant = _uploads[key_v]
		if t_v is Dictionary and int((t_v as Dictionary).get("peer_id", 0)) == sender:
			per_peer += 1
	if per_peer >= MAX_ACTIVE_UPLOADS_PER_PEER or _uploads.size() >= MAX_ACTIVE_UPLOADS:
		_stat_upload_begins_rejected += 1
		return
	# Keep only the bounded runtime fields the host cares about; ignore client text, segments,
	# timestamps, file names and other metadata (the host is authoritative for stored metadata).
	_uploads[xfer_id] = {
		"peer_id": sender,
		"uuid": uuid,
		"clip_id": clip_id,
		"meta": _sanitize_upload_meta(meta),
		"total_bytes": total_bytes,
		"data": PackedByteArray(),
		"purpose": p,
		"created": _now_sec(),
	}
	_stat_upload_begins_accepted += 1


@rpc("any_peer", "call_remote", "reliable")
func _upload_chunk(xfer_id: String, offset: int, data: PackedByteArray) -> void:
	if not _am_online_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _uploads.has(xfer_id):
		return
	var t_v: Variant = _uploads[xfer_id]
	if not (t_v is Dictionary):
		_uploads.erase(xfer_id)
		return
	var tr: Dictionary = t_v as Dictionary
	if int(tr.get("peer_id", 0)) != sender:
		return
	var acc_v: Variant = tr.get("data", null)
	var acc: PackedByteArray = PackedByteArray()
	if acc_v is PackedByteArray:
		acc = acc_v as PackedByteArray
	if data.is_empty() or data.size() > _chunk_bytes():
		_stat_uploads_dropped += 1
		_uploads.erase(xfer_id)
		return
	if offset != acc.size():
		_stat_uploads_dropped += 1
		_uploads.erase(xfer_id)
		return
	if acc.size() + data.size() > int(tr.get("total_bytes", 0)):
		_stat_uploads_dropped += 1
		_uploads.erase(xfer_id)
		return
	acc.append_array(data)
	tr["data"] = acc
	_stat_upload_chunks += 1
	if data.size() > _stat_max_chunk_bytes:
		_stat_max_chunk_bytes = data.size()


@rpc("any_peer", "call_remote", "reliable")
func _upload_end(xfer_id: String) -> void:
	if not _am_online_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _uploads.has(xfer_id):
		return
	var t_v: Variant = _uploads[xfer_id]
	if not (t_v is Dictionary):
		_uploads.erase(xfer_id)
		return
	var tr: Dictionary = t_v as Dictionary
	if int(tr.get("peer_id", 0)) != sender:
		return
	_uploads.erase(xfer_id)
	var data_v: Variant = tr.get("data", null)
	var data: PackedByteArray = PackedByteArray()
	if data_v is PackedByteArray:
		data = data_v as PackedByteArray
	if data.size() != int(tr.get("total_bytes", -1)):
		_stat_uploads_dropped += 1
		return
	if data.size() > MAX_CLIP_BYTES or data.size() < 44 or not _has_riff_magic(data):
		_stat_uploads_dropped += 1
		return
	if not _roster().has(sender):
		_stat_uploads_dropped += 1
		return
	var uuid: String = _as_string(tr.get("uuid", ""))
	var clip_id: String = _as_string(tr.get("clip_id", ""))
	if not _is_valid_uuid(uuid) or not _is_valid_clip_id(clip_id):
		_stat_uploads_dropped += 1
		return
	var purpose: String = _as_string(tr.get("purpose", "manual"))
	var raw_meta: Dictionary = {}
	var raw_meta_v: Variant = tr.get("meta", null)
	if raw_meta_v is Dictionary:
		raw_meta = raw_meta_v as Dictionary
	var source: String = _as_string(raw_meta.get("source", "recorded"), "recorded")
	if not VALID_SOURCES.has(source):
		source = "recorded"
	# A client upload is always fresh, untranscribed audio. Stored metadata (text, segments,
	# transcribed flag, created_at, file path, uuid) is rebuilt host-side and never trusted from
	# the uploading peer.
	var meta_in: Dictionary = {
		"clip_id": clip_id,
		"uuid": uuid,
		"source": source,
		"purpose": purpose,
		"duration": _wav_duration(data),
		"text": "",
		"segments": [],
		"transcribed": false,
		"created_at": int(Time.get_unix_time_from_system()),
	}
	var cm: Dictionary = _normalize_clip_meta(meta_in, clip_id, uuid, source, purpose)
	var runtime_meta: Dictionary = {}
	if purpose == "live":
		runtime_meta = _runtime_live_meta(raw_meta)
	var committed: Dictionary = _host_commit_clip(uuid, clip_id, cm, data, runtime_meta)
	if committed.is_empty():
		_stat_uploads_dropped += 1
	else:
		_stat_uploads_completed += 1


# ===========================================================================
# RPCs — downloads (host -> clients)
# ===========================================================================

@rpc("authority", "call_remote", "reliable")
func _download_begin(xfer_id: String, meta: Dictionary, total_bytes: int) -> void:
	if _net_is_host():
		return
	_prune_transfers()
	if not _is_valid_xfer_id(xfer_id):
		return
	if not (meta is Dictionary):
		return
	if total_bytes < 44 or total_bytes > MAX_TRANSFER_BYTES:
		return
	var cm: Dictionary = _normalize_transfer_meta(meta)
	if cm.is_empty():
		return
	while _downloads.size() >= MAX_ACTIVE_DOWNLOADS:
		if not _drop_oldest(_downloads):
			break
	_downloads[xfer_id] = {"meta": cm, "total_bytes": total_bytes, "data": PackedByteArray(), "created": _now_sec()}


@rpc("authority", "call_remote", "reliable")
func _download_chunk(xfer_id: String, offset: int, data: PackedByteArray) -> void:
	if _net_is_host():
		return
	if not _downloads.has(xfer_id):
		return
	var t_v: Variant = _downloads[xfer_id]
	if not (t_v is Dictionary):
		_downloads.erase(xfer_id)
		return
	var tr: Dictionary = t_v as Dictionary
	var acc_v: Variant = tr.get("data", null)
	var acc: PackedByteArray = PackedByteArray()
	if acc_v is PackedByteArray:
		acc = acc_v as PackedByteArray
	if data.is_empty() or data.size() > _chunk_bytes():
		_stat_downloads_dropped += 1
		_downloads.erase(xfer_id)
		return
	if offset != acc.size():
		_stat_downloads_dropped += 1
		_downloads.erase(xfer_id)
		return
	if acc.size() + data.size() > int(tr.get("total_bytes", 0)):
		_stat_downloads_dropped += 1
		_downloads.erase(xfer_id)
		return
	acc.append_array(data)
	tr["data"] = acc
	_stat_download_chunks += 1
	if data.size() > _stat_max_chunk_bytes:
		_stat_max_chunk_bytes = data.size()


@rpc("authority", "call_remote", "reliable")
func _download_end(xfer_id: String) -> void:
	if _net_is_host():
		return
	if not _downloads.has(xfer_id):
		return
	var t_v: Variant = _downloads[xfer_id]
	_downloads.erase(xfer_id)
	if not (t_v is Dictionary):
		return
	var tr: Dictionary = t_v as Dictionary
	var data_v: Variant = tr.get("data", null)
	var data: PackedByteArray = PackedByteArray()
	if data_v is PackedByteArray:
		data = data_v as PackedByteArray
	if data.size() != int(tr.get("total_bytes", -1)) or data.size() < 44 or data.size() > MAX_CLIP_BYTES:
		_stat_downloads_dropped += 1
		return
	if not _has_riff_magic(data):
		_stat_downloads_dropped += 1
		return
	var meta_v: Variant = tr.get("meta", null)
	if not (meta_v is Dictionary):
		_stat_downloads_dropped += 1
		return
	var cm: Dictionary = meta_v as Dictionary
	var uuid: String = _as_string(cm.get("uuid", ""))
	var cid: String = _as_string(cm.get("clip_id", ""))
	if not _is_valid_uuid(uuid) or not _is_valid_clip_id(cid):
		_stat_downloads_dropped += 1
		return
	var path: String = _clip_path(uuid, cid)
	var was_known: bool = _clip_index.has(cid) and FileAccess.file_exists(path)
	var saved: Dictionary = _save_clip_record(uuid, cid, cm, data)
	if saved.is_empty():
		_stat_downloads_dropped += 1
		return
	_stat_downloads_completed += 1
	_outbox.erase(cid)
	if not was_known:
		clip_added.emit(saved.duplicate(true))
	var text: String = _as_string(saved.get("text", ""))
	if bool(saved.get("transcribed", false)) and not text.is_empty():
		var segs_v: Variant = saved.get("segments", [])
		var segs: Array = (segs_v as Array).duplicate(true) if segs_v is Array else []
		clip_transcribed.emit(cid, text, segs)


# ===========================================================================
# RPCs — manifest / transcript sync / missing clip requests
# ===========================================================================

## Host -> clients. Accepts either the full snapshot {uuid: {uuid, clips}} or a single
## manifest {uuid, clips}.
@rpc("authority", "call_remote", "reliable")
func _manifest_sync(manifest: Dictionary) -> void:
	if _net_is_host():
		return
	if not (manifest is Dictionary):
		return
	_apply_manifest_snapshot(manifest, true)
	_stat_manifest_syncs_received += 1


@rpc("authority", "call_remote", "reliable")
func _clip_transcript(clip_id: String, text: String, segments: Array) -> void:
	if _net_is_host():
		return
	if _apply_transcript_local(clip_id, text, segments, false):
		_stat_transcripts_received += 1


## Any peer -> host: stream a clip the client is missing (e.g. manifest arrived before the
## file or an earlier stream was dropped).
@rpc("any_peer", "call_remote", "reliable")
func _request_clip(clip_id: String) -> void:
	if not _am_online_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1 or not _roster().has(sender):
		return
	if not _is_valid_clip_id(clip_id):
		return
	var entry: Dictionary = _clip_entry(clip_id)
	if entry.is_empty():
		return
	var uuid: String = _as_string(entry.get("uuid", ""))
	var meta_v: Variant = entry.get("meta", null)
	if not (meta_v is Dictionary):
		return
	var meta: Dictionary = (meta_v as Dictionary).duplicate(true)
	var bytes: PackedByteArray = _read_file_bytes(_clip_path(uuid, clip_id))
	if bytes.is_empty() or bytes.size() > MAX_CLIP_BYTES:
		return
	_stream_clip_to_peer(sender, clip_id, meta, bytes)
	_stat_clip_requests_served += 1


# ===========================================================================
# Transfer helpers
# ===========================================================================

func _chunk_bytes() -> int:
	return mini(GameConfig.RPC_CHUNK_BYTES, CHUNK_BYTES_CAP)


func _broadcast_manifest_sync() -> void:
	if not _am_online_host():
		return
	var peers: Array = multiplayer.get_peers()
	if peers.is_empty():
		return
	rpc("_manifest_sync", _manifests.duplicate(true))
	_stat_manifest_syncs_sent += peers.size()


func _stream_clip_to_all_clients(clip_id: String, meta: Dictionary, wav_bytes: PackedByteArray) -> void:
	if not _am_online_host():
		return
	# Only stream to peers that are actually connected AND registered in the roster.
	var roster: Dictionary = _roster()
	var connected: PackedInt32Array = multiplayer.get_peers()
	var pids: Array = []
	for pv in connected:
		var pid: int = int(pv)
		if pid != 1 and roster.has(pid):
			pids.append(pid)
	pids.sort()
	for pid_v in pids:
		_stream_clip_to_peer(int(pid_v), clip_id, meta, wav_bytes)


func _stream_clip_to_peer(peer_id: int, clip_id: String, meta: Dictionary, wav_bytes: PackedByteArray) -> void:
	if peer_id <= 1 or not _am_online_host():
		return
	if not _roster().has(peer_id):
		return
	if not multiplayer.get_peers().has(peer_id):
		return
	if wav_bytes.size() < 44 or wav_bytes.size() > MAX_CLIP_BYTES:
		return
	_xfer_seq += 1
	var xfer_id: String = "dl_%d_%d" % [int(Time.get_ticks_usec()) & 0xffffff, _xfer_seq]
	var total: int = wav_bytes.size()
	rpc_id(peer_id, "_download_begin", xfer_id, meta.duplicate(true), total)
	var chunk: int = _chunk_bytes()
	var offset: int = 0
	while offset < total:
		var end: int = mini(offset + chunk, total)
		rpc_id(peer_id, "_download_chunk", xfer_id, offset, wav_bytes.slice(offset, end))
		if end - offset > _stat_max_chunk_bytes:
			_stat_max_chunk_bytes = end - offset
		offset = end
	rpc_id(peer_id, "_download_end", xfer_id)
	_stat_clips_streamed += 1


func _send_client_upload(uuid: String, clip_id: String, upload_meta: Dictionary, wav_bytes: PackedByteArray, purpose: String) -> bool:
	if not _is_online_client():
		return false
	if wav_bytes.size() < 44 or wav_bytes.size() > MAX_CLIP_BYTES:
		return false
	_xfer_seq += 1
	var xfer_id: String = "ul_%d_%d" % [int(Time.get_ticks_usec()) & 0xffffff, _xfer_seq]
	rpc_id(1, "_upload_begin", xfer_id, uuid, clip_id, upload_meta.duplicate(true), wav_bytes.size(), purpose)
	var chunk: int = _chunk_bytes()
	var offset: int = 0
	while offset < wav_bytes.size():
		var end: int = mini(offset + chunk, wav_bytes.size())
		rpc_id(1, "_upload_chunk", xfer_id, offset, wav_bytes.slice(offset, end))
		_stat_upload_chunks += 1
		var sent_len: int = end - offset
		if sent_len > _stat_max_chunk_bytes:
			_stat_max_chunk_bytes = sent_len
		offset = end
	rpc_id(1, "_upload_end", xfer_id)
	return true


func _normalize_transfer_meta(meta: Dictionary) -> Dictionary:
	var uuid: String = _as_string(meta.get("uuid", ""))
	var cid: String = _as_string(meta.get("clip_id", ""))
	if not _is_valid_uuid(uuid) or not _is_valid_clip_id(cid):
		return {}
	var cm: Dictionary = _normalize_clip_meta(meta, cid, uuid, "recorded", "manual")
	cm["uuid"] = uuid
	cm["clip_id"] = cid
	cm["file"] = cid + ".wav"
	return cm


func _prune_transfers() -> void:
	var now: float = _now_sec()
	for key_v in _uploads.keys():
		var t_v: Variant = _uploads[key_v]
		if not (t_v is Dictionary) or now - float((t_v as Dictionary).get("created", 0.0)) > TRANSFER_TTL_SEC:
			_uploads.erase(key_v)
	for key_v in _downloads.keys():
		var t_v: Variant = _downloads[key_v]
		if not (t_v is Dictionary) or now - float((t_v as Dictionary).get("created", 0.0)) > TRANSFER_TTL_SEC:
			_downloads.erase(key_v)


func _drop_oldest(store: Dictionary) -> bool:
	var oldest_key: Variant = null
	var oldest_created: float = INF
	for key_v in store.keys():
		var t_v: Variant = store[key_v]
		if not (t_v is Dictionary):
			continue
		var created: float = float((t_v as Dictionary).get("created", 0.0))
		if created < oldest_created:
			oldest_created = created
			oldest_key = key_v
	if oldest_key == null:
		return false
	store.erase(oldest_key)
	return true


func _prune_outbox() -> void:
	var now: float = _now_sec()
	for cid_v in _outbox.keys():
		var ob_v: Variant = _outbox[cid_v]
		if not (ob_v is Dictionary) or now > float((ob_v as Dictionary).get("expires", 0.0)):
			_outbox.erase(cid_v)


func _maybe_request_clip(clip_id: String) -> void:
	if not _is_valid_clip_id(clip_id):
		return
	var now: float = _now_sec()
	var last: float = float(_clip_requests.get(clip_id, -1000.0))
	if now - last < CLIP_REQUEST_COOLDOWN_SEC:
		return
	request_clip(clip_id)


## NetworkManager.connection_closed: drop half-received downloads, unfinished uploads, pending
## clip requests and unconfirmed optimistic-outbox entries so nothing stale survives a peer
## leaving the lobby or losing the host.
func _on_connection_closed() -> void:
	_downloads.clear()
	_uploads.clear()
	_outbox.clear()
	_clip_requests.clear()


## Host: when a peer registers, send the full manifest snapshot and stream every stored clip.
func _on_player_registered(peer_id: int) -> void:
	if not _am_online_host():
		return
	if peer_id <= 1:
		# Host lobby just started: sweep orphaned WAVs left by retention pruning or old runs,
		# restricted to uuids we actually know manifests for (never sweeps unknown dirs).
		cleanup_orphan_files(_manifests.keys())
		return
	_sync_all_to_peer(peer_id)


func _sync_all_to_peer(peer_id: int) -> void:
	if not _am_online_host() or not _roster().has(peer_id):
		return
	rpc_id(peer_id, "_manifest_sync", _manifests.duplicate(true))
	_stat_manifest_syncs_sent += 1
	var tree: SceneTree = get_tree()
	if tree != null:
		await tree.process_frame
	if not is_inside_tree() or not _am_online_host() or not _roster().has(peer_id):
		return
	var clips: Array = get_all_clips()
	clips.sort_custom(_clip_less)
	var sent: int = 0
	for clip_v in clips:
		if not _am_online_host() or not _roster().has(peer_id):
			return
		if not (clip_v is Dictionary):
			continue
		var clip: Dictionary = clip_v as Dictionary
		var cid: String = _as_string(clip.get("clip_id", ""))
		var uuid: String = _sanitize_uuid(_as_string(clip.get("uuid", "")))
		if cid.is_empty() or uuid.is_empty():
			continue
		var bytes: PackedByteArray = _read_file_bytes(_clip_path(uuid, cid))
		if bytes.is_empty() or bytes.size() > MAX_CLIP_BYTES:
			continue
		_stream_clip_to_peer(peer_id, cid, clip, bytes)
		sent += 1
		if sent % 6 == 0 and tree != null:
			await tree.process_frame
			if not is_inside_tree():
				return


# ===========================================================================
# Manifest persistence / normalization
# ===========================================================================

func _apply_manifest_snapshot(snapshot: Dictionary, persist: bool) -> void:
	var normalized: Dictionary = _normalize_manifest_snapshot(snapshot)
	_prune_outbox()
	var local_uuid: String = get_local_uuid()
	# Keep optimistic local clips (uploads still awaiting host confirmation).
	for cid_v in _outbox.keys():
		var cid: String = str(cid_v)
		var ob_v: Variant = _outbox[cid]
		if not (ob_v is Dictionary):
			continue
		var clip_v: Variant = (ob_v as Dictionary).get("clip", null)
		if not (clip_v is Dictionary):
			continue
		var clip: Dictionary = clip_v as Dictionary
		var cu: String = _sanitize_uuid(_as_string(clip.get("uuid", local_uuid)))
		if cu.is_empty():
			cu = local_uuid
		if cu.is_empty():
			continue
		if normalized.has(cu) and normalized[cu] is Dictionary and _manifest_has_clip(normalized[cu] as Dictionary, cid):
			_outbox.erase(cid)  # host acknowledged this clip
			continue
		if not normalized.has(cu) or not (normalized[cu] is Dictionary):
			normalized[cu] = {"uuid": cu, "clips": []}
		var clips_v: Variant = (normalized[cu] as Dictionary).get("clips", [])
		if not (clips_v is Array):
			(normalized[cu] as Dictionary)["clips"] = []
			clips_v = (normalized[cu] as Dictionary)["clips"]
		(clips_v as Array).append(clip.duplicate(true))
	_manifests = normalized
	_rebuild_clip_index()
	for cid_v in _decoded_cache.keys():
		if not _clip_index.has(str(cid_v)):
			_decoded_cache.erase(cid_v)
	# Client cache hygiene: delete cached WAVs for clips the host no longer lists (pruned clips).
	cleanup_orphan_files(normalized.keys())
	if persist:
		for uuid_v in _manifests.keys():
			_persist_manifest(str(uuid_v))
	manifests_updated.emit(get_manifests())


func _manifest_has_clip(manifest: Dictionary, clip_id: String) -> bool:
	var clips_v: Variant = manifest.get("clips", null)
	if not (clips_v is Array):
		return false
	for c_v in (clips_v as Array):
		if c_v is Dictionary and _as_string((c_v as Dictionary).get("clip_id", "")) == clip_id:
			return true
	return false


## Validate + normalize a host manifest snapshot (or single manifest). Never trusts keys.
func _normalize_manifest_snapshot(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var candidates: Array = []
	var uuid_v: Variant = raw.get("uuid", null)
	var clips_v: Variant = raw.get("clips", null)
	if uuid_v is String and clips_v is Array:
		candidates.append(raw)  # single manifest {uuid, clips}
	else:
		for key_v in raw.keys():
			if not (key_v is String):
				continue
			var v: Variant = raw[key_v]
			if v is Dictionary and (v as Dictionary).has("clips"):
				candidates.append(v)
	for m_v in candidates:
		if not (m_v is Dictionary):
			continue
		var md: Dictionary = m_v as Dictionary
		var uuid: String = _as_string(md.get("uuid", "")).strip_edges()
		if uuid.is_empty() or not _is_valid_uuid(uuid):
			continue
		var clips_out: Array = []
		var seen: Dictionary = {}
		var raw_clips_v: Variant = md.get("clips", [])
		if raw_clips_v is Array:
			for clip_v in (raw_clips_v as Array):
				if not (clip_v is Dictionary):
					continue
				var cd: Dictionary = clip_v as Dictionary
				var cid: String = _as_string(cd.get("clip_id", "")).strip_edges()
				if not _is_valid_clip_id(cid) or seen.has(cid):
					continue
				seen[cid] = true
				var cm: Dictionary = _normalize_clip_meta(cd, cid, uuid, "recorded", "manual")
				clips_out.append(cm)
		clips_out.sort_custom(_clip_less)
		out[uuid] = {"uuid": uuid, "clips": clips_out}
	return out


func _clip_less(a: Dictionary, b: Dictionary) -> bool:
	var ca: int = int(_as_float(a.get("created_at", 0.0), 0.0))
	var cb: int = int(_as_float(b.get("created_at", 0.0), 0.0))
	if ca != cb:
		return ca < cb
	return _as_string(a.get("clip_id", "")) < _as_string(b.get("clip_id", ""))


func _upsert_manifest_clip(uuid: String, clip: Dictionary) -> void:
	var cid: String = _as_string(clip.get("clip_id", ""))
	# A clip id belongs to exactly one uuid: drop it from any other manifest.
	for other_v in _manifests.keys():
		var other_u: String = str(other_v)
		if other_u == uuid:
			continue
		var om_v: Variant = _manifests[other_v]
		if not (om_v is Dictionary):
			continue
		var oclips_v: Variant = (om_v as Dictionary).get("clips", [])
		if not (oclips_v is Array):
			continue
		var kept: Array = []
		var removed: bool = false
		for c_v in (oclips_v as Array):
			if c_v is Dictionary and _as_string((c_v as Dictionary).get("clip_id", "")) == cid:
				removed = true
				continue
			kept.append(c_v)
		if removed:
			(om_v as Dictionary)["clips"] = kept
			_persist_manifest(other_u)

	if not _manifests.has(uuid) or not (_manifests[uuid] is Dictionary):
		_manifests[uuid] = {"uuid": uuid, "clips": []}
	var m: Dictionary = _manifests[uuid] as Dictionary
	m["uuid"] = uuid
	var clips: Array = []
	var clips_v: Variant = m.get("clips", null)
	if clips_v is Array:
		clips = clips_v as Array
	var replaced: bool = false
	for i in range(clips.size()):
		var cv: Variant = clips[i]
		if cv is Dictionary and _as_string((cv as Dictionary).get("clip_id", "")) == cid:
			clips[i] = clip.duplicate(true)
			replaced = true
			break
	if not replaced:
		clips.append(clip.duplicate(true))
	m["clips"] = clips


func _rebuild_clip_index() -> void:
	_clip_index.clear()
	for uuid_v in _manifests.keys():
		var uuid: String = str(uuid_v)
		var m_v: Variant = _manifests[uuid_v]
		if not (m_v is Dictionary):
			continue
		var clips_v: Variant = (m_v as Dictionary).get("clips", [])
		if not (clips_v is Array):
			continue
		for clip_v in (clips_v as Array):
			if not (clip_v is Dictionary):
				continue
			var c: Dictionary = clip_v as Dictionary
			var cid: String = _as_string(c.get("clip_id", ""))
			if not _is_valid_clip_id(cid):
				continue
			_clip_index[cid] = {"uuid": uuid, "meta": c}


func _load_manifests_from_disk() -> void:
	_manifests.clear()
	_clip_index.clear()
	var root_abs: String = ProjectSettings.globalize_path(POOL_ROOT)
	var dir: DirAccess = DirAccess.open(root_abs)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry_name: String = dir.get_next()
	while not entry_name.is_empty():
		if dir.current_is_dir() and _is_valid_uuid(entry_name):
			var m: Dictionary = _read_manifest_file(entry_name)
			if not m.is_empty():
				_manifests[entry_name] = m
		entry_name = dir.get_next()
	dir.list_dir_end()
	_rebuild_clip_index()


func _read_manifest_file(uuid: String) -> Dictionary:
	if not _is_valid_uuid(uuid):
		return {}
	var path: String = "%s/%s/%s" % [POOL_ROOT, uuid, MANIFEST_FILE]
	if not FileAccess.file_exists(path):
		return {}
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed_v: Variant = _parse_json(txt)
	if not (parsed_v is Dictionary):
		return {}
	var normalized: Dictionary = _normalize_manifest_snapshot(parsed_v as Dictionary)
	if normalized.has(uuid) and normalized[uuid] is Dictionary:
		var m: Dictionary = normalized[uuid] as Dictionary
		m["uuid"] = uuid
		return m
	return {}


func _persist_manifest(uuid: String) -> bool:
	if not _is_valid_uuid(uuid):
		return false
	var m_v: Variant = _manifests.get(uuid, null)
	if not (m_v is Dictionary):
		return false
	var dir: String = "%s/%s" % [POOL_ROOT, uuid]
	if not _ensure_dir(dir):
		return false
	var txt: String = JSON.stringify(m_v, "\t")
	return _write_file_text("%s/%s" % [dir, MANIFEST_FILE], txt)


## Save a clip WAV + manifest entry locally and emit manifests_updated. Does not emit
## clip_added and does not broadcast (callers decide).
func _save_clip_record(uuid: String, clip_id: String, meta: Dictionary, wav_bytes: PackedByteArray) -> Dictionary:
	if not _is_valid_uuid(uuid) or not _is_valid_clip_id(clip_id):
		return {}
	if wav_bytes.size() < 44 or wav_bytes.size() > MAX_CLIP_BYTES or not _has_riff_magic(wav_bytes):
		return {}
	var dir: String = "%s/%s" % [POOL_ROOT, uuid]
	if not _ensure_dir(dir):
		return {}
	if not _write_file_bytes(_clip_path(uuid, clip_id), wav_bytes):
		return {}
	var clip: Dictionary = _normalize_clip_meta(meta, clip_id, uuid, "recorded", "manual")
	clip["clip_id"] = clip_id
	clip["uuid"] = uuid
	clip["file"] = clip_id + ".wav"
	_upsert_manifest_clip(uuid, clip)
	_persist_manifest(uuid)
	_rebuild_clip_index()
	_decoded_cache.erase(clip_id)
	# Retention (M5): the host (or an offline local-only store) prunes the oldest non-protected
	# clips once the caps are exceeded, never the clip just saved. Online clients mirror the
	# host's authoritative manifests and clean orphaned cache files on manifest sync instead.
	if not _is_online_client():
		_prune_storage([clip_id], false)
	manifests_updated.emit(get_manifests())
	return clip.duplicate(true)


# ===========================================================================
# Storage retention / orphan cleanup (M5)
# ===========================================================================

## Estimated canonical WAV size of a clip in bytes (16 kHz mono PCM16: 44 + samples * 2).
func _estimate_clip_bytes(clip: Dictionary) -> int:
	var duration: float = maxf(0.0, _as_float(clip.get("duration", 0.0), 0.0))
	return WAV_HEADER_BYTES + int(round(duration * float(SAMPLE_RATE))) * 2


func _total_clip_bytes() -> int:
	var total: int = 0
	for uuid_v in _manifests.keys():
		var m_v: Variant = _manifests[uuid_v]
		if not (m_v is Dictionary):
			continue
		var clips_v: Variant = (m_v as Dictionary).get("clips", [])
		if not (clips_v is Array):
			continue
		for clip_v in (clips_v as Array):
			if clip_v is Dictionary:
				total += _estimate_clip_bytes(clip_v as Dictionary)
	return total


## Clip ids currently referenced by live AI state: pending live events, deferred harvest clips,
## in-flight / queued transcriptions and the last delivered director action.
func _protected_clip_ids() -> Dictionary:
	var out: Dictionary = {}
	var d: Node = _director()
	if d == null:
		return out
	for dict_key in ["_live_pending", "_transcribe_enqueued", "_transcribe_inflight"]:
		var v: Variant = d.get(dict_key)
		if v is Dictionary:
			for k_v in (v as Dictionary).keys():
				out[str(k_v)] = true
	var def_v: Variant = d.get("_deferred_harvest")
	if def_v is Array:
		for k2_v in (def_v as Array):
			out[str(k2_v)] = true
	var last_v: Variant = d.get("_last_action")
	if last_v is Dictionary:
		var lcid: String = _as_string((last_v as Dictionary).get("clip_id", ""))
		if not lcid.is_empty():
			out[lcid] = true
	return out


func _is_prunable_clip(clip: Dictionary, protected: Dictionary) -> bool:
	if _as_string(clip.get("purpose", "")) == "calibration" or _as_string(clip.get("source", "")) == "calibration":
		return false
	var cid: String = _as_string(clip.get("clip_id", ""))
	return not cid.is_empty() and not protected.has(cid)


func _within_storage_limits(counts: Dictionary, total_bytes: int) -> bool:
	if max_total_clip_bytes > 0 and total_bytes > max_total_clip_bytes:
		return false
	if max_clips_per_uuid > 0:
		for uuid_v in counts.keys():
			if int(counts[uuid_v]) > max_clips_per_uuid:
				return false
	return true


func _prune_less(a: Dictionary, b: Dictionary) -> bool:
	var ca: int = int(a.get("created_at", 0))
	var cb: int = int(b.get("created_at", 0))
	if ca != cb:
		return ca < cb
	return str(a.get("clip_id", "")) < str(b.get("clip_id", ""))


func _remove_clip_from_manifest(uuid: String, clip_id: String) -> bool:
	var m_v: Variant = _manifests.get(uuid, null)
	if not (m_v is Dictionary):
		return false
	var clips_v: Variant = (m_v as Dictionary).get("clips", null)
	if not (clips_v is Array):
		return false
	var clips: Array = clips_v as Array
	for i in range(clips.size()):
		var c_v: Variant = clips[i]
		if c_v is Dictionary and _as_string((c_v as Dictionary).get("clip_id", "")) == clip_id:
			clips.remove_at(i)
			return true
	return false


## Enforce the retention caps (see CLIP_CAP_PER_UUID / TOTAL_CLIP_BYTES_CAP). Removes the oldest
## prunable clips (created_at ascending, clip_id tie-break) until every uuid is within its clip
## cap and the estimated total WAV bytes are within the byte cap. Returns the number removed.
func _prune_storage(protect_ids: Array = [], emit_change: bool = true) -> int:
	if max_clips_per_uuid <= 0 and max_total_clip_bytes <= 0:
		return 0
	var protected: Dictionary = _protected_clip_ids()
	for id_v in protect_ids:
		protected[str(id_v)] = true
	var counts: Dictionary = {}
	var total_bytes: int = 0
	var candidates: Array = []
	for uuid_v in _manifests.keys():
		var uuid: String = str(uuid_v)
		var m_v: Variant = _manifests[uuid_v]
		if not (m_v is Dictionary):
			continue
		var clips_v: Variant = (m_v as Dictionary).get("clips", [])
		if not (clips_v is Array):
			continue
		var clips: Array = clips_v as Array
		counts[uuid] = clips.size()
		for clip_v in clips:
			if not (clip_v is Dictionary):
				continue
			var clip: Dictionary = clip_v as Dictionary
			var est: int = _estimate_clip_bytes(clip)
			total_bytes += est
			if _is_prunable_clip(clip, protected):
				candidates.append({
					"clip_id": _as_string(clip.get("clip_id", "")), "uuid": uuid, "bytes": est,
					"created_at": int(_as_float(clip.get("created_at", 0.0), 0.0)),
				})
	if _within_storage_limits(counts, total_bytes):
		return 0
	candidates.sort_custom(_prune_less)
	var removed: int = 0
	var removed_bytes: int = 0
	var touched: Dictionary = {}
	for cand_v in candidates:
		if _within_storage_limits(counts, total_bytes):
			break
		var cand: Dictionary = cand_v as Dictionary
		var cid: String = str(cand.get("clip_id", ""))
		var uuid2: String = str(cand.get("uuid", ""))
		var est2: int = int(cand.get("bytes", 0))
		var uuid_over: bool = max_clips_per_uuid > 0 and int(counts.get(uuid2, 0)) > max_clips_per_uuid
		var bytes_over: bool = max_total_clip_bytes > 0 and total_bytes > max_total_clip_bytes
		if not uuid_over and not bytes_over:
			continue
		if not _remove_clip_from_manifest(uuid2, cid):
			continue
		counts[uuid2] = maxi(0, int(counts.get(uuid2, 0)) - 1)
		total_bytes = maxi(0, total_bytes - est2)
		# Missing files are fine: the manifest entry is still dropped.
		_remove_file(_clip_path(uuid2, cid))
		_decoded_cache.erase(cid)
		touched[uuid2] = true
		removed += 1
		removed_bytes += est2
	if removed <= 0:
		return 0
	for uuid_t in touched.keys():
		_persist_manifest(str(uuid_t))
	_rebuild_clip_index()
	_stat_pruned_clips += removed
	_stat_pruned_bytes += removed_bytes
	if emit_change:
		manifests_updated.emit(get_manifests())
	return removed


## Remove orphaned WAV files (top-level `<clip_id>.wav` under valid uuid dirs) that are no
## longer referenced by any manifest, optimistic outbox clip, or the legacy calibration.wav.
## `only_uuids` restricts the sweep to specific uuid directories (used on manifest sync).
## Pending harvest files under `pending/` and unrelated files are never touched.
func cleanup_orphan_files(only_uuids: Array = []) -> int:
	var root_abs: String = ProjectSettings.globalize_path(POOL_ROOT)
	var dir: DirAccess = DirAccess.open(root_abs)
	if dir == null:
		return 0
	var allowed: Dictionary = {}
	for u_v in only_uuids:
		allowed[_sanitize_uuid(str(u_v))] = true
	var dir_names: Array = []
	dir.list_dir_begin()
	var dname: String = dir.get_next()
	while not dname.is_empty():
		if dir.current_is_dir() and _is_valid_uuid(dname):
			if only_uuids.is_empty() or allowed.has(dname):
				dir_names.append(dname)
		dname = dir.get_next()
	dir.list_dir_end()
	var removed: int = 0
	for dn_v in dir_names:
		var dn: String = str(dn_v)
		var dabs: String = root_abs.path_join(dn)
		var sub: DirAccess = DirAccess.open(dabs)
		if sub == null:
			continue
		var wavs: Array = []
		sub.list_dir_begin()
		var fname: String = sub.get_next()
		while not fname.is_empty():
			if not sub.current_is_dir() and fname.ends_with(".wav") and fname != "calibration.wav":
				wavs.append(fname)
			fname = sub.get_next()
		sub.list_dir_end()
		for wv in wavs:
			var wname: String = str(wv)
			var cid: String = wname.substr(0, wname.length() - 4)
			if not _is_valid_clip_id(cid):
				continue
			if _clip_index.has(cid) or _outbox.has(cid):
				continue
			if DirAccess.remove_absolute(dabs.path_join(wname)) == OK:
				removed += 1
	if removed > 0:
		_stat_orphan_files_removed += removed
	return removed


# ===========================================================================
# Pending harvest queue (local only)
# ===========================================================================

func _ensure_pending_loaded() -> void:
	var uuid: String = get_local_uuid()
	if _pending_uuid == uuid:
		return
	_pending_uuid = uuid
	_pending.clear()
	if uuid.is_empty():
		return
	var idx_path: String = _pending_index_path(uuid)
	if not FileAccess.file_exists(idx_path):
		return
	var parsed_v: Variant = _parse_json(FileAccess.get_file_as_string(idx_path))
	var clips_raw: Array = []
	if parsed_v is Dictionary:
		var c_v: Variant = (parsed_v as Dictionary).get("clips", [])
		if c_v is Array:
			clips_raw = c_v as Array
	elif parsed_v is Array:
		clips_raw = parsed_v as Array
	else:
		return
	for clip_v in clips_raw:
		if not (clip_v is Dictionary):
			continue
		var cd: Dictionary = clip_v as Dictionary
		var cid: String = _as_string(cd.get("clip_id", "")).strip_edges()
		if not _is_valid_clip_id(cid) or _pending.has(cid):
			continue
		if not FileAccess.file_exists(_pending_wav_path(uuid, cid)):
			continue
		var cm: Dictionary = _normalize_clip_meta(cd, cid, uuid, "recorded", "harvest")
		cm["purpose"] = "harvest"
		cm["text"] = ""
		cm["segments"] = []
		cm["transcribed"] = false
		_pending[cid] = cm


func _save_pending(uuid: String, clip_meta: Dictionary, wav_bytes: PackedByteArray) -> Dictionary:
	if not _is_valid_uuid(uuid):
		return {}
	var dir: String = "%s/%s/%s" % [POOL_ROOT, uuid, PENDING_DIR]
	if not _ensure_dir(dir):
		return {}
	if _pending_uuid != uuid:
		_pending_uuid = uuid
		_pending.clear()
	var cid: String = _as_string(clip_meta.get("clip_id", ""))
	if not _is_valid_clip_id(cid):
		return {}
	if not _write_file_bytes(_pending_wav_path(uuid, cid), wav_bytes):
		return {}
	var cm: Dictionary = _normalize_clip_meta(clip_meta, cid, uuid, "recorded", "harvest")
	cm["purpose"] = "harvest"
	cm["transcribed"] = false
	_pending[cid] = cm
	_persist_pending_index()
	return cm.duplicate(true)


func _erase_pending(clip_id: String) -> void:
	var uuid: String = _pending_uuid
	if uuid.is_empty():
		uuid = get_local_uuid()
	_pending.erase(clip_id)
	if not uuid.is_empty() and _is_valid_clip_id(clip_id):
		_remove_file(_pending_wav_path(uuid, clip_id))
	_persist_pending_index()


func _persist_pending_index() -> void:
	var uuid: String = _pending_uuid
	if uuid.is_empty() or not _is_valid_uuid(uuid):
		return
	var dir: String = "%s/%s/%s" % [POOL_ROOT, uuid, PENDING_DIR]
	if not _ensure_dir(dir):
		return
	var clips: Array = []
	var ids: Array = _pending.keys()
	ids.sort()
	for cid_v in ids:
		var m_v: Variant = _pending[cid_v]
		if m_v is Dictionary:
			clips.append((m_v as Dictionary).duplicate(true))
	var index: Dictionary = {"uuid": uuid, "clips": clips}
	_write_file_text("%s/%s" % [dir, PENDING_INDEX], JSON.stringify(index, "\t"))


func _pending_dir(uuid: String) -> String:
	return "%s/%s/%s" % [POOL_ROOT, uuid, PENDING_DIR]


func _pending_index_path(uuid: String) -> String:
	return "%s/%s" % [_pending_dir(uuid), PENDING_INDEX]


func _pending_wav_path(uuid: String, clip_id: String) -> String:
	return "%s/%s.wav" % [_pending_dir(uuid), clip_id]


# ===========================================================================
# Clip metadata helpers
# ===========================================================================

func _normalize_clip_meta(raw: Dictionary, clip_id: String, uuid: String, default_source: String = "recorded", default_purpose: String = "manual") -> Dictionary:
	var text: String = _as_string(raw.get("text", ""), "").strip_edges()
	if text.length() > MAX_META_TEXT:
		text = text.substr(0, MAX_META_TEXT)
	var source: String = _as_string(raw.get("source", default_source), default_source).strip_edges().to_lower()
	if not VALID_SOURCES.has(source):
		source = default_source if VALID_SOURCES.has(default_source) else "recorded"
	var purpose: String = _as_string(raw.get("purpose", default_purpose), default_purpose).strip_edges().to_lower()
	if not VALID_PURPOSES.has(purpose):
		purpose = default_purpose if VALID_PURPOSES.has(default_purpose) else "manual"
	var duration: float = _as_float(raw.get("duration", 0.0), 0.0)
	if not is_finite(duration) or duration < 0.0:
		duration = 0.0
	duration = minf(duration, 3600.0)
	var created_at: int = int(_as_float(raw.get("created_at", 0.0), 0.0))
	if created_at <= 0:
		created_at = int(Time.get_unix_time_from_system())
	var transcribed: bool = false
	var tr_v: Variant = raw.get("transcribed", false)
	if tr_v is bool:
		transcribed = tr_v as bool
	var segments: Array = []
	if not text.is_empty():
		segments = _normalize_segments(raw.get("segments", []), text, duration)
		transcribed = true
	return {
		"clip_id": clip_id,
		"uuid": uuid,
		"file": clip_id + ".wav",
		"text": text,
		"segments": segments,
		"duration": snappedf(duration, 0.0001),
		"source": source,
		"purpose": purpose,
		"created_at": created_at,
		"transcribed": transcribed,
	}


func _normalize_segments(raw_segments: Variant, text: String, duration: float) -> Array:
	var out: Array = []
	if raw_segments is Array:
		for seg_v in (raw_segments as Array):
			if out.size() >= MAX_SEGMENTS:
				break
			if not (seg_v is Dictionary):
				continue
			var sd: Dictionary = seg_v as Dictionary
			var st: float = _as_float(sd.get("start", 0.0), 0.0)
			var en: float = _as_float(sd.get("end", st), st)
			var tx: String = _as_string(sd.get("text", ""), "").strip_edges()
			if tx.is_empty():
				continue
			if not is_finite(st):
				st = 0.0
			if not is_finite(en):
				en = st
			st = maxf(0.0, st)
			en = maxf(st, en)
			if duration > 0.0:
				if st >= duration:
					continue
				st = clampf(st, 0.0, duration)
				en = clampf(en, st, duration)
				if en <= st:
					continue
			elif en <= st:
				en = st + 0.05
			out.append({
				"start": snappedf(st, 0.0001),
				"end": snappedf(en, 0.0001),
				"text": tx,
			})
	if out.is_empty() and not text.is_empty() and duration > 0.0:
		out = AudioSplicer.build_synthetic_segments(text, duration)
	return out


func _runtime_live_meta(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {"purpose": "live", "source": _as_string(raw.get("source", "recorded"), "recorded")}
	var radio_v: Variant = raw.get("radio", false)
	if radio_v is bool:
		out["radio"] = radio_v as bool
	elif radio_v is int or radio_v is float:
		out["radio"] = float(radio_v) != 0.0
	else:
		out["radio"] = false
	var pos_v: Variant = raw.get("position", null)
	if pos_v is Vector3:
		var pos: Vector3 = pos_v as Vector3
		if is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z):
			out["position"] = pos
	for key in ["speaker_name", "speaker_uuid"]:
		var sv: Variant = raw.get(key, null)
		if sv is String:
			var s: String = (sv as String).strip_edges()
			if s.length() > 64:
				s = s.substr(0, 64)
			out[key] = s
	return out


## Reduce a client-supplied upload meta dictionary to the small set of bounded runtime fields the
## host actually consumes (gating/display + source). Everything else is discarded.
func _sanitize_upload_meta(raw: Dictionary) -> Dictionary:
	var out: Dictionary = _runtime_live_meta(raw)
	# Upload non-live transport metadata only needs the source hint; runtime keys are harmless.
	return out


# ===========================================================================
# Decoded cache / WAV helpers
# ===========================================================================

func _get_decoded_clip(clip_id: String) -> Dictionary:
	if not _is_valid_clip_id(clip_id):
		return {}
	var cached_v: Variant = _decoded_cache.get(clip_id, null)
	if cached_v is Dictionary:
		return cached_v as Dictionary
	var entry: Dictionary = _clip_entry(clip_id)
	if entry.is_empty():
		return {}
	var uuid: String = _as_string(entry.get("uuid", ""))
	var bytes: PackedByteArray = _read_file_bytes(_clip_path(uuid, clip_id))
	if bytes.size() < 44 or bytes.size() > MAX_CLIP_BYTES or not _has_riff_magic(bytes):
		return {}
	var samples: PackedFloat32Array = _decode_wav_to_16k_mono(bytes)
	if samples.is_empty():
		return {}
	var meta_v: Variant = entry.get("meta", null)
	var meta: Dictionary = {}
	if meta_v is Dictionary:
		meta = meta_v as Dictionary
	var text: String = _as_string(meta.get("text", ""))
	var obj: Dictionary = {
		"clip_id": clip_id,
		"samples": samples,
		"sample_rate": SAMPLE_RATE,
		"text": text,
		"segments": _normalize_segments(meta.get("segments", []), text, _as_float(meta.get("duration", 0.0), 0.0)),
	}
	if _decoded_cache.size() >= MAX_DECODED_CACHE:
		_decoded_cache.clear()
	_decoded_cache[clip_id] = obj
	return obj


func _wav_utils_script() -> Script:
	if not ResourceLoader.exists(WAV_UTILS_PATH):
		return null
	var res: Resource = load(WAV_UTILS_PATH)
	if res is Script:
		return res as Script
	return null


func _encode_wav_16k(samples: PackedFloat32Array) -> PackedByteArray:
	if samples.is_empty():
		return PackedByteArray()
	var wav_script: Script = _wav_utils_script()
	if wav_script != null and wav_script.has_method("encode_wav_16k_mono"):
		var out_v: Variant = wav_script.call("encode_wav_16k_mono", samples)
		if out_v is PackedByteArray and not (out_v as PackedByteArray).is_empty():
			return out_v as PackedByteArray
	return _fallback_encode_wav_16k(samples)


func _decode_wav_to_16k_mono(bytes: PackedByteArray) -> PackedFloat32Array:
	if bytes.size() < 12 or not _has_riff_magic(bytes):
		return PackedFloat32Array()
	var wav_script: Script = _wav_utils_script()
	if wav_script != null and wav_script.has_method("decode_wav_to_16k_mono"):
		var out_v: Variant = wav_script.call("decode_wav_to_16k_mono", bytes)
		if out_v is PackedFloat32Array:
			return out_v as PackedFloat32Array
		if out_v is Array:
			return PackedFloat32Array(out_v as Array)
	# WavUtils unavailable or failed: VoiceCloneProvider carries a compact safe PCM16 fallback.
	return VoiceCloneProvider.decode_wav_to_16k_mono(bytes)


## Canonical 44-byte RIFF/WAVE PCM16 mono 16 kHz fallback encoder (used only if WavUtils is
## unavailable so local clip storage never hard-fails).
func _fallback_encode_wav_16k(samples: PackedFloat32Array) -> PackedByteArray:
	var n: int = samples.size()
	if n <= 0:
		return PackedByteArray()
	var data_size: int = n * 2
	var out: PackedByteArray = PackedByteArray()
	out.resize(44 + data_size)
	out.encode_u32(0, 0x46464952)             # "RIFF"
	out.encode_u32(4, 36 + data_size)
	out.encode_u32(8, 0x45564157)             # "WAVE"
	out.encode_u32(12, 0x20746d66)            # "fmt "
	out.encode_u32(16, 16)
	out.encode_u16(20, 1)                     # PCM
	out.encode_u16(22, 1)                     # mono
	out.encode_u32(24, SAMPLE_RATE)
	out.encode_u32(28, SAMPLE_RATE * 2)       # byte rate
	out.encode_u16(32, 2)                     # block align
	out.encode_u16(34, 16)                    # bits per sample
	out.encode_u32(36, 0x61746164)            # "data"
	out.encode_u32(40, data_size)
	var off: int = 44
	for i in range(n):
		var v: float = samples[i]
		if is_nan(v):
			v = 0.0
		out.encode_s16(off, int(round(clampf(v, -1.0, 1.0) * 32767.0)))
		off += 2
	return out


func _wav_duration(bytes: PackedByteArray) -> float:
	if bytes.size() < 44:
		return 0.0
	var rate: int = SAMPLE_RATE
	var channels: int = 1
	var bits: int = 16
	if bytes.slice(12, 16).get_string_from_ascii() == "fmt ":
		channels = maxi(1, int(bytes.decode_u16(22)))
		rate = maxi(1, int(bytes.decode_u32(24)))
		bits = maxi(8, int(bytes.decode_u16(34)))
	var bps: float = float(rate * channels * (bits / 8))
	if bps <= 0.0:
		bps = 32000.0
	var data_bytes: int = maxi(0, bytes.size() - 44)
	return clampf(float(data_bytes) / bps, 0.0, 3600.0)


func _has_riff_magic(bytes: PackedByteArray) -> bool:
	return bytes.size() >= 12 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WAVE"


# ===========================================================================
# Network / autoload guards
# ===========================================================================

func _net() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/NetworkManager")


func _net_is_host() -> bool:
	var net: Node = _net()
	if net == null or not net.has_method("is_host"):
		return false
	var v: Variant = net.call("is_host")
	return v is bool and (v as bool)


func _net_is_online() -> bool:
	var net: Node = _net()
	if net == null or not net.has_method("is_online"):
		return false
	var v: Variant = net.call("is_online")
	if not (v is bool) or not (v as bool):
		return false
	return _is_rpc_available()


func _is_rpc_available() -> bool:
	if not is_inside_tree():
		return false
	var mp: MultiplayerAPI = multiplayer
	if mp == null:
		return false
	var peer: MultiplayerPeer = mp.multiplayer_peer
	if peer == null:
		return false
	if peer is OfflineMultiplayerPeer:
		return false
	return true


func _am_online_host() -> bool:
	if not _net_is_host():
		return false
	return _is_rpc_available()


func _is_online_client() -> bool:
	return _net_is_online() and not _net_is_host()


func _roster() -> Dictionary:
	var net: Node = _net()
	if net == null or not net.has_method("get_players"):
		return {}
	var v: Variant = net.call("get_players")
	if v is Dictionary:
		return v as Dictionary
	return {}


func _roster_uuid(roster: Dictionary, peer_id: int) -> String:
	var info_v: Variant = roster.get(peer_id, null)
	if info_v is Dictionary:
		return _sanitize_uuid(_as_string((info_v as Dictionary).get("uuid", "")))
	return ""


func _director() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/AIDirector")


# ===========================================================================
# Small utilities
# ===========================================================================

func _clip_entry(clip_id: String) -> Dictionary:
	if not _is_valid_clip_id(clip_id):
		return {}
	var entry_v: Variant = _clip_index.get(clip_id, null)
	if entry_v is Dictionary:
		return entry_v as Dictionary
	return {}


func _clip_path(uuid: String, clip_id: String) -> String:
	return "%s/%s/%s.wav" % [POOL_ROOT, uuid, clip_id]


func _as_string(v: Variant, fallback: String = "") -> String:
	if v is String:
		return v as String
	if v is StringName:
		return str(v)
	return fallback


func _as_float(v: Variant, fallback: float = 0.0) -> float:
	if v is float:
		return v as float
	if v is int:
		return float(v as int)
	if v is String and (v as String).strip_edges().is_valid_float():
		return (v as String).strip_edges().to_float()
	return fallback


## Silent JSON parse (corrupt manifests / pending indexes return null without log noise).
func _parse_json(text: String) -> Variant:
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK:
		return null
	return parser.data


func _is_valid_uuid(s: String) -> bool:
	if s.is_empty() or s.length() > MAX_ID_LEN:
		return false
	for i in range(s.length()):
		var c: int = s.unicode_at(i)
		var okc: bool = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95 or c == 45
		if not okc:
			return false
	return true


func _is_valid_clip_id(s: String) -> bool:
	if s.is_empty() or s.length() > MAX_ID_LEN:
		return false
	for i in range(s.length()):
		var c: int = s.unicode_at(i)
		var okc: bool = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95
		if not okc:
			return false
	return true


func _is_valid_xfer_id(s: String) -> bool:
	if s.is_empty() or s.length() > MAX_XFER_LEN:
		return false
	for i in range(s.length()):
		var c: int = s.unicode_at(i)
		var okc: bool = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95
		if not okc:
			return false
	return true


func _sanitize_uuid(raw: String) -> String:
	var s: String = raw.strip_edges()
	var out: String = ""
	for i in range(s.length()):
		if out.length() >= MAX_ID_LEN:
			break
		var c: int = s.unicode_at(i)
		if (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95 or c == 45:
			out += s.substr(i, 1)
	return out


func _generate_clip_id() -> String:
	for _i in range(32):
		var cid: String = "c_%d_%s" % [int(Time.get_unix_time_from_system() * 1000.0), _rand_hex(6)]
		if not _clip_index.has(cid) and not _pending.has(cid) and not _outbox.has(cid):
			return cid
	return "c_%d_%s" % [Time.get_ticks_usec(), _rand_hex(10)]


func _rand_hex(count: int) -> String:
	const HEX_CHARS := "0123456789abcdef"
	var out: String = ""
	for _i in range(maxi(1, count)):
		out += HEX_CHARS.substr(_rng.randi_range(0, 15), 1)
	return out


func _load_or_create_fallback_uuid() -> String:
	var path: String = "%s/%s" % [POOL_ROOT, LOCAL_UUID_FILE]
	if FileAccess.file_exists(path):
		var existing: String = _sanitize_uuid(FileAccess.get_file_as_string(path))
		if _is_valid_uuid(existing):
			return existing
	var generated: String = "local_%s" % _rand_hex(16)
	_ensure_dir(POOL_ROOT)
	_write_file_text(path, generated)
	return generated


func _now_sec() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func _ensure_dir(path: String) -> bool:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if DirAccess.dir_exists_absolute(abs_path):
		return true
	var err: int = DirAccess.make_dir_recursive_absolute(abs_path)
	return err == OK or DirAccess.dir_exists_absolute(abs_path)


func _write_file_bytes(path: String, bytes: PackedByteArray) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	return true


func _write_file_text(path: String, text: String) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


func _read_file_bytes(path: String) -> PackedByteArray:
	if path.is_empty() or not FileAccess.file_exists(path):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


func _remove_file(path: String) -> void:
	if path.is_empty():
		return
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
