extends Node
## Echo Descent — VoiceService autoload (ROADMAP §5.2). Owned by NetworkAndVOIPAgent.
##
## Milestone 1 foundation: full public API surface, tuning exports, headless-safe
## bus/effect setup, input-device helpers, radio PTT state, noise reporting to the
## "enemies" group, placeholder-safe radio/spatial clip playback and real 16 kHz
## calibration recording when a microphone/capture effect is available.
##
## Full VOIP capture/streaming/radio-relay/harvest (VAD segmentation, 20 ms chunks,
## 3D receivers, gating) lands in Milestone 3. Every method below is safe to call in
## headless mode, before any session exists, and with no audio hardware present.

signal mic_status_changed(available: bool, message: String)
signal calibration_progress(elapsed: float, total: float, rms_db: float)
signal calibration_finished(ok: bool, path: String, message: String)
signal audio_tuning_changed(max_distance: float)
signal radio_state_changed(is_transmitting: bool)
## Emitted by the Milestone 3 VAD pipeline: "live:earshot" | "live:radio" | "harvest".
signal speech_segment_captured(gating: String)

const CAPTURE_BUS := "VoiceCapture"
const VOIP_BUS := "VOIP"
const RADIO_BUS := "Radio"
const DEFAULT_INPUT_DEVICE := "Default"
const CALIBRATION_MIN_SECONDS := 0.5
const CALIBRATION_MAX_SECONDS := 30.0
const NOISE_KINDS: Array[String] = ["footstep", "voice", "alarm", "combat"]
const CAPTURE_BUFFER_SECONDS := 0.5
const MIC_POLL_INTERVAL := 2.0
const VOICE_CHUNK_MAX_BYTES := GameConfig.VOIP_FRAME_SAMPLES * 2   # 640 bytes = 20 ms PCM16 mono
const CHANNEL_PROXIMITY := 0
const CHANNEL_RADIO := 1
const DB_FLOOR := -80.0
const CALIBRATION_GRACE_SECONDS := 5.0

## Max audible distance for proximity VOIP (metres). Mimics mirror this value via
## `audio_tuning_changed`. Changing it emits `audio_tuning_changed(value)`.
@export var voip_max_distance: float = GameConfig.VOIP_MAX_DISTANCE:
	set(value):
		var clamped: float = clampf(value, 1.0, 200.0)
		if is_equal_approx(voip_max_distance, clamped):
			return
		voip_max_distance = clamped
		audio_tuning_changed.emit(voip_max_distance)

## VAD threshold in dBFS (segments quieter than this count as silence).
@export var vad_threshold_db: float = -38.0:
	set(value):
		vad_threshold_db = clampf(value, -90.0, 0.0)

## User-facing microphone toggle.
@export var mic_enabled: bool = true:
	set(value):
		if mic_enabled == value:
			return
		mic_enabled = value
		if is_node_ready():
			_refresh_mic_availability(true)

## True when a microphone/capture path is usable on this machine.
var mic_available: bool = false
## Selected input device name ("Default" or an entry from refresh_input_devices()).
var input_device_name: String = "Default"
## Last device list returned by refresh_input_devices().
var input_devices: Array[String] = ["Default"]

# Local player context (pushed every frame by PlayerController via set_local_player_context).
var _local_peer_id: int = 1
var _local_world_pos: Vector3 = Vector3.ZERO
var _local_alive: bool = true
var _local_has_walkie: bool = true
var _radio_transmitting: bool = false

# Audio buses / capture state.
var _capture: AudioEffectCapture = null
var _capture_bus_index: int = -1
var _mic_player: AudioStreamPlayer = null

# Calibration recording state.
var _calibrating: bool = false
var _calib_seconds: float = 0.0
var _calib_capture_rate: float = 0.0
var _calib_target_frames: int = 0
var _calib_total_frames: int = 0
var _calib_chunks: Array[PackedFloat32Array] = []
var _calib_last_emit_elapsed: float = -1.0
var _calib_start_msec: int = 0

# Status/diagnostic state.
var _mic_status_emitted: bool = false
var _last_mic_available: bool = false
var _last_mic_message: String = ""
var _device_poll_accum: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	_refresh_input_devices_internal()
	_setup_audio_buses()
	_refresh_mic_availability(true)


func _exit_tree() -> void:
	_calibrating = false
	_calib_chunks.clear()
	_stop_mic_player()


func _process(delta: float) -> void:
	if _mic_player != null and is_instance_valid(_mic_player) and not _calibrating:
		# Safety net: the microphone stream never stays open outside calibration.
		_stop_mic_player()
	_device_poll_accum += delta
	if _device_poll_accum >= MIC_POLL_INTERVAL:
		_device_poll_accum = 0.0
		if not _calibrating:
			_refresh_mic_availability(false)
		_refresh_input_devices_internal(false)
	if _calibrating:
		_process_calibration()


# ===========================================================================
# Audio hardware / bus setup (headless-safe)
# ===========================================================================

func _is_headless() -> bool:
	return GameConfig.is_headless() or DisplayServer.get_name() == "headless"


func _can_use_audio_hardware() -> bool:
	if _is_headless():
		return false
	var outputs: PackedStringArray = AudioServer.get_output_device_list()
	if outputs.is_empty():
		return false
	if AudioServer.has_method("get_input_device_list"):
		var inputs: PackedStringArray = AudioServer.get_input_device_list()
		if inputs.is_empty():
			return false
	return true


func _get_raw_input_devices() -> PackedStringArray:
	if not _can_use_audio_hardware():
		return PackedStringArray()
	if AudioServer.has_method("get_input_device_list"):
		return AudioServer.get_input_device_list()
	return AudioServer.get_output_device_list()


## Creates VOIP (dry) and Radio (high-pass + distortion + low-pass static
## approximation) buses on demand. No-op in headless / without audio hardware.
func _setup_audio_buses() -> void:
	if not _can_use_audio_hardware():
		return
	_ensure_bus(VOIP_BUS)
	_ensure_radio_bus()


func _ensure_bus(bus_name: String) -> int:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx != -1:
		return idx
	idx = AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")
	return idx


func _ensure_radio_bus() -> int:
	var existing: int = AudioServer.get_bus_index(RADIO_BUS)
	if existing != -1:
		return existing
	var idx: int = _ensure_bus(RADIO_BUS)
	if AudioServer.get_bus_effect_count(idx) > 0:
		return idx
	# Approximate walkie-talkie static: band-limit, then clip/distort, then roll off hiss.
	var high_pass := AudioEffectHighPassFilter.new()
	high_pass.cutoff_hz = 420.0
	high_pass.resonance = 0.5
	AudioServer.add_bus_effect(idx, high_pass)
	var distortion := AudioEffectDistortion.new()
	distortion.mode = AudioEffectDistortion.MODE_CLIP
	distortion.drive = 0.25
	distortion.pre_gain = 0.0
	distortion.post_gain = -3.0
	distortion.keep_hf_hz = 2200.0
	AudioServer.add_bus_effect(idx, distortion)
	var low_pass := AudioEffectLowPassFilter.new()
	low_pass.cutoff_hz = 3000.0
	low_pass.resonance = 0.5
	AudioServer.add_bus_effect(idx, low_pass)
	return idx


## Lazily creates the VoiceCapture bus with an AudioEffectCapture. The bus is muted
## so captured microphone audio never loops back through the speakers.
func _ensure_capture_effect() -> AudioEffectCapture:
	if not _can_use_audio_hardware():
		return null
	var idx: int = AudioServer.get_bus_index(CAPTURE_BUS)
	if idx == -1:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, CAPTURE_BUS)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_mute(idx, true)
	_capture_bus_index = idx
	for e in AudioServer.get_bus_effect_count(idx):
		var effect: AudioEffect = AudioServer.get_bus_effect(idx, e)
		if effect is AudioEffectCapture:
			AudioServer.set_bus_mute(idx, true)
			return effect
	var capture := AudioEffectCapture.new()
	capture.buffer_length = CAPTURE_BUFFER_SECONDS
	AudioServer.add_bus_effect(idx, capture)
	AudioServer.set_bus_mute(idx, true)
	return capture


## Returns the playback bus for a clip, creating the VOIP/Radio buses lazily if the
## audio hardware became usable after _ready(). Falls back to "Master".
func _get_playback_bus(bus_name: String) -> String:
	if AudioServer.get_bus_index(bus_name) != -1:
		return bus_name
	if _can_use_audio_hardware():
		_setup_audio_buses()
		if AudioServer.get_bus_index(bus_name) != -1:
			return bus_name
	return "Master"


## Safe autoload lookup: returns null (instead of an engine error) when this node is
## not inside the scene tree, e.g. during shutdown or in detached unit tests.
func _autoload_node(node_name: String) -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/%s" % node_name)


# ===========================================================================
# Input devices
# ===========================================================================

## Refreshes and returns the selectable input device names (always starts with
## "Default"; headless returns ["Default"]).
func refresh_input_devices() -> Array[String]:
	_refresh_input_devices_internal(true)
	return _copy_input_devices()


func _refresh_input_devices_internal(refresh_mic: bool = true) -> void:
	var devices: Array[String] = [DEFAULT_INPUT_DEVICE]
	for d in _get_raw_input_devices():
		var device_str: String = str(d).strip_edges()
		if device_str.is_empty() or device_str == DEFAULT_INPUT_DEVICE:
			continue
		if not devices.has(device_str):
			devices.append(device_str)
	input_devices = devices
	if not input_devices.has(input_device_name):
		input_device_name = DEFAULT_INPUT_DEVICE
	if refresh_mic and is_node_ready():
		_refresh_mic_availability(false)


func _copy_input_devices() -> Array[String]:
	var out: Array[String] = []
	for d in input_devices:
		out.append(d)
	return out


## Selects a microphone input device. Unknown names are ignored. If a calibration is
## running it is cancelled so the new device is used next time.
func set_input_device(device_name: String) -> void:
	var wanted: String = device_name.strip_edges()
	if wanted.is_empty():
		wanted = DEFAULT_INPUT_DEVICE
	_refresh_input_devices_internal(false)
	if wanted != DEFAULT_INPUT_DEVICE and not input_devices.has(wanted):
		return
	if wanted == input_device_name:
		return
	input_device_name = wanted
	if _can_use_audio_hardware():
		AudioServer.set_input_device(input_device_name)
	if _calibrating:
		report_calibration_finished(false, "", "Input device changed; calibration cancelled.")
	_refresh_mic_availability(true)


func _refresh_mic_availability(force_emit: bool = false) -> void:
	var available: bool = false
	var message: String = ""
	if not mic_enabled:
		message = "Microphone is disabled in audio settings."
	elif _is_headless():
		message = "No audio hardware detected (headless mode); microphone capture is disabled."
	elif AudioServer.get_output_device_list().is_empty():
		message = "No audio output devices found; microphone capture is disabled."
	elif _get_raw_input_devices().is_empty():
		message = "No microphone input devices found."
	else:
		available = true
		message = "Microphone ready (%s)." % input_device_name
	if available and _capture == null:
		_capture = _ensure_capture_effect()
		if _capture == null:
			available = false
			message = "Microphone capture effect could not be created."
	mic_available = available
	if not available and _calibrating:
		report_calibration_finished(false, "", "Microphone became unavailable: %s" % message)
	if force_emit or not _mic_status_emitted or available != _last_mic_available or message != _last_mic_message:
		_mic_status_emitted = true
		_last_mic_available = available
		_last_mic_message = message
		mic_status_changed.emit(available, message)


# ===========================================================================
# Local player context / radio PTT
# ===========================================================================

## Called every frame by PlayerController with the local player's state.
func set_local_player_context(peer_id: int, world_pos: Vector3, alive: bool, has_walkie: bool) -> void:
	_local_peer_id = peer_id
	_local_world_pos = world_pos
	_local_alive = alive
	_local_has_walkie = has_walkie
	if _radio_transmitting and (not alive or not has_walkie):
		_set_radio_transmitting(false)


## Snapshot of the last context passed to set_local_player_context().
func get_local_player_context() -> Dictionary:
	return {
		"peer_id": _local_peer_id,
		"position": _local_world_pos,
		"alive": _local_alive,
		"has_walkie": _local_has_walkie,
	}


## PlayerController-facing radio PTT entry point. `enabled` should be the PTT state;
## the service additionally requires the local player to be alive and carrying a
## Walkie-Talkie. Emits radio_state_changed only when the state actually changes.
func request_radio_transmit(enabled: bool) -> void:
	var want: bool = enabled and _local_alive and _local_has_walkie
	_set_radio_transmitting(want)


## Roadmap-named alias for request_radio_transmit().
func set_radio_transmit(enabled: bool) -> void:
	request_radio_transmit(enabled)


func is_radio_transmitting() -> bool:
	return _radio_transmitting


func _set_radio_transmitting(transmitting: bool) -> void:
	if _radio_transmitting == transmitting:
		return
	_radio_transmitting = transmitting
	radio_state_changed.emit(_radio_transmitting)


# ===========================================================================
# Calibration recording (10 s default, 16 kHz mono, saved through VoicePool)
# ===========================================================================

## Starts recording `seconds` of microphone audio at 16 kHz mono. Returns true when
## recording started; emits calibration_progress while recording and
## calibration_finished(ok, path, message) when done. Without a microphone (headless,
## disabled, no device) or with an invalid duration it emits calibration_finished
## with ok=false and returns false immediately.
func start_calibration(seconds: float = 10.0) -> bool:
	if _calibrating:
		report_calibration_finished(false, "", "Calibration is already in progress.")
		return false
	if is_nan(seconds) or seconds < CALIBRATION_MIN_SECONDS or seconds > CALIBRATION_MAX_SECONDS:
		report_calibration_finished(false, "", "Invalid calibration duration %.2f s (allowed %.1f-%.1f s)." % [seconds, CALIBRATION_MIN_SECONDS, CALIBRATION_MAX_SECONDS])
		return false
	_refresh_mic_availability(true)
	if not mic_available:
		var reason: String = _last_mic_message
		if reason.is_empty():
			reason = "Microphone is not available."
		report_calibration_finished(false, "", reason)
		return false
	if _capture == null:
		_capture = _ensure_capture_effect()
	if _capture == null or not _ensure_mic_player():
		mic_available = false
		_last_mic_available = false
		_last_mic_message = "Microphone capture could not be started."
		_mic_status_emitted = true
		mic_status_changed.emit(false, _last_mic_message)
		report_calibration_finished(false, "", _last_mic_message)
		return false
	var mix_rate: float = AudioServer.get_mix_rate()
	if mix_rate <= 0.0 or is_nan(mix_rate):
		report_calibration_finished(false, "", "Invalid audio mix rate; calibration failed.")
		return false
	_calib_seconds = seconds
	_calib_capture_rate = mix_rate
	_calib_target_frames = int(round(seconds * mix_rate))
	_calib_total_frames = 0
	_calib_chunks.clear()
	_calib_last_emit_elapsed = -1.0
	_calib_start_msec = Time.get_ticks_msec()
	_capture.clear_buffer()
	_mic_player.play()
	if not _mic_player.playing:
		report_calibration_finished(false, "", "Microphone stream could not be started.")
		return false
	_calibrating = true
	calibration_progress.emit(0.0, seconds, DB_FLOOR)
	return true


## Cancels a running calibration recording, emitting calibration_finished(false, ...).
func cancel_calibration() -> void:
	if not _calibrating:
		return
	report_calibration_finished(false, "", "Calibration cancelled.")


## Internal completion helper: stops recording and emits calibration_finished.
func report_calibration_finished(ok: bool, path: String, message: String) -> void:
	_calibrating = false
	_calib_chunks.clear()
	_calib_total_frames = 0
	_stop_mic_player()
	if _capture != null:
		_capture.clear_buffer()
	calibration_finished.emit(ok, path, message)


func _ensure_mic_player() -> bool:
	if _mic_player != null and is_instance_valid(_mic_player):
		return true
	if _capture_bus_index < 0:
		return false
	var player := AudioStreamPlayer.new()
	player.name = "MicCapture"
	player.stream = AudioStreamMicrophone.new()
	player.bus = CAPTURE_BUS
	player.volume_db = 0.0
	add_child(player)
	_mic_player = player
	return true


func _stop_mic_player() -> void:
	if _mic_player != null and is_instance_valid(_mic_player):
		_mic_player.stop()
		if _mic_player.get_parent() == self:
			remove_child(_mic_player)
		_mic_player.queue_free()
	_mic_player = null


func _process_calibration() -> void:
	if _capture == null or _calib_capture_rate <= 0.0:
		report_calibration_finished(false, "", "Microphone capture was lost.")
		return
	var frames_available: int = _capture.get_frames_available()
	if frames_available > 0:
		var buffer: PackedVector2Array = _capture.get_buffer(frames_available)
		var count: int = buffer.size()
		if count > 0:
			var chunk := PackedFloat32Array()
			chunk.resize(count)
			var sum_sq: float = 0.0
			for i in count:
				var frame: Vector2 = buffer[i]
				var mono: float = (frame.x + frame.y) * 0.5
				chunk[i] = mono
				sum_sq += mono * mono
			_calib_chunks.append(chunk)
			_calib_total_frames += count
			var rms: float = sqrt(sum_sq / float(count))
			var rms_db: float = clampf(linear_to_db(maxf(rms, 0.00001)), DB_FLOOR, 0.0)
			var elapsed: float = float(_calib_total_frames) / _calib_capture_rate
			if _calib_last_emit_elapsed < 0.0 or elapsed - _calib_last_emit_elapsed >= 0.1 or _calib_total_frames >= _calib_target_frames:
				_calib_last_emit_elapsed = elapsed
				calibration_progress.emit(minf(elapsed, _calib_seconds), _calib_seconds, rms_db)
	if _calib_total_frames >= _calib_target_frames:
		_finish_calibration_capture()
		return
	var wall_elapsed: float = float(Time.get_ticks_msec() - _calib_start_msec) / 1000.0
	if wall_elapsed > _calib_seconds + CALIBRATION_GRACE_SECONDS:
		report_calibration_finished(false, "", "Microphone stopped delivering audio; calibration failed.")


func _finish_calibration_capture() -> void:
	var capture_rate: int = int(round(_calib_capture_rate))
	var raw := PackedFloat32Array()
	raw.resize(_calib_target_frames)
	var offset: int = 0
	for chunk in _calib_chunks:
		if offset >= _calib_target_frames:
			break
		var take: int = mini(chunk.size(), _calib_target_frames - offset)
		for i in take:
			raw[offset + i] = chunk[i]
		offset += take
	var samples: PackedFloat32Array = raw
	if capture_rate != GameConfig.VOIP_SAMPLE_RATE:
		samples = WavUtils.resample_mono(raw, capture_rate, GameConfig.VOIP_SAMPLE_RATE)
	# Guarantee an exact 16 kHz duration (trim/pad the rounding difference of a frame or two).
	var target_count: int = int(round(_calib_seconds * float(GameConfig.VOIP_SAMPLE_RATE)))
	if samples.size() > target_count:
		samples.resize(target_count)
	elif samples.size() < target_count:
		samples.resize(target_count)
	var result: Dictionary = _save_calibration(samples)
	var ok: bool = bool(result.get("ok", false))
	var path: String = str(result.get("path", ""))
	var message: String = str(result.get("message", ""))
	if message.is_empty():
		message = "Calibration saved." if ok else "Calibration failed."
	report_calibration_finished(ok, path, message)


func _save_calibration(samples: PackedFloat32Array) -> Dictionary:
	var uuid: String = "local"
	var nm: Node = _autoload_node("NetworkManager")
	if nm != null:
		var prof: Variant = nm.get("profile")
		if prof is Dictionary:
			var clean_uuid: String = _safe_path_segment(str((prof as Dictionary).get("uuid", "")))
			if not clean_uuid.is_empty():
				uuid = clean_uuid
	var dir_path: String = "user://voice_pool/%s" % uuid
	var wav_path: String = "%s/calibration.wav" % dir_path
	if not WavUtils.write_wav_file(wav_path, samples, GameConfig.VOIP_SAMPLE_RATE):
		return {"ok": false, "path": "", "message": "Could not write calibration file to %s." % wav_path}
	var reported_path: String = wav_path
	var vp: Node = _autoload_node("VoicePool")
	if vp != null and vp.has_method("register_calibration_clip"):
		var registered: Variant = vp.call("register_calibration_clip", samples)
		if registered is Dictionary:
			var reg_dict: Dictionary = registered
			var clip_id: String = str(reg_dict.get("clip_id", ""))
			if not clip_id.is_empty():
				reported_path = "%s/%s.wav" % [dir_path, clip_id]
	return {
		"ok": true,
		"path": reported_path,
		"message": "Calibration saved (%d samples @ %d Hz)." % [samples.size(), GameConfig.VOIP_SAMPLE_RATE],
	}


static func _safe_path_segment(raw: String) -> String:
	var out: String = ""
	for i in raw.length():
		if out.length() >= 64:
			break
		var c: int = raw.unicode_at(i)
		var ok_char: bool = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95 or c == 45
		if ok_char:
			out += raw[i]
	return out


# ===========================================================================
# Noise reporting (Listeners / AI)
# ===========================================================================

## Reports a noise event. Kinds: "footstep" (sprint), "voice" (mic dB), "alarm"
## (trap), "combat". Host/offline dispatches directly to group "enemies" via
## apply_noise(world_pos, loudness, sender_peer, kind); clients route to the host.
func report_noise(loudness: float, world_pos: Vector3, kind: String = "footstep") -> void:
	if is_nan(loudness):
		return
	var level: float = clampf(loudness, 0.0, 1.0)
	if level <= 0.0:
		return
	var noise_kind: String = _normalize_noise_kind(kind)
	var nm: Node = _autoload_node("NetworkManager")
	var dispatch_locally: bool = true
	if nm != null and nm.has_method("is_host") and nm.has_method("is_online"):
		dispatch_locally = bool(nm.call("is_host")) or not bool(nm.call("is_online"))
	if dispatch_locally:
		var sender_peer: int = 1
		if nm != null and nm.has_method("get_local_peer_id"):
			sender_peer = int(nm.call("get_local_peer_id"))
		_dispatch_noise_local(level, world_pos, sender_peer, noise_kind)
	elif is_inside_tree():
		rpc_id(1, "_rpc_report_noise", level, world_pos, noise_kind)


## Host-local alarm helper for traps (LaserTripwireTrap etc.): dispatches loudness
## 1.0 with kind "alarm" to Listeners without a network round trip.
func _host_dispatch_alarm(world_pos: Vector3) -> void:
	var nm: Node = _autoload_node("NetworkManager")
	if nm != null and nm.has_method("is_host") and nm.has_method("is_online"):
		if not bool(nm.call("is_host")):
			return
	var sender_peer: int = 1
	if nm != null and nm.has_method("get_local_peer_id"):
		sender_peer = int(nm.call("get_local_peer_id"))
	_dispatch_noise_local(1.0, world_pos, sender_peer, "alarm")


## Server-side noise RPC: clients report noise here and the host fans it out to AI.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_report_noise(loudness: float, world_pos: Vector3, kind: String) -> void:
	var nm: Node = _autoload_node("NetworkManager")
	if nm == null or not bool(nm.call("is_host")):
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1:
		return
	var roster: Variant = nm.call("get_players")
	if not (roster is Dictionary) or not (roster as Dictionary).has(sender):
		return
	if is_nan(loudness):
		return
	var level: float = clampf(loudness, 0.0, 1.0)
	if level <= 0.0:
		return
	_dispatch_noise_local(level, world_pos, sender, _normalize_noise_kind(kind))


func _dispatch_noise_local(loudness: float, world_pos: Vector3, sender_peer: int, kind: String) -> void:
	if not is_inside_tree():
		return
	for node in get_tree().get_nodes_in_group("enemies"):
		if node == null or not is_instance_valid(node):
			continue
		if node.has_method("apply_noise"):
			node.call("apply_noise", world_pos, loudness, sender_peer, kind)


static func _normalize_noise_kind(kind: String) -> String:
	if NOISE_KINDS.has(kind):
		return kind
	return "noise"


# ===========================================================================
# Clip playback (Mimic / AIDirector hooks)
# ===========================================================================

## Local non-spatial playback on the Radio bus (Mimic radio hijack / AIDirector).
## Only audible while the local player carries a Walkie-Talkie; safe to call with
## empty/invalid bytes or in headless mode (silently ignored).
func play_radio_clip(wav_bytes: PackedByteArray, speaker_id: int = -1) -> void:
	if wav_bytes.is_empty() or not _local_has_walkie:
		return
	if _is_headless() or not is_inside_tree():
		return
	var stream: AudioStreamWAV = _make_wav_stream(wav_bytes)
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.name = "RadioClip"
	if speaker_id >= 0:
		player.set_meta("speaker_id", speaker_id)
	player.stream = stream
	player.bus = _get_playback_bus(RADIO_BUS)
	player.volume_db = 0.0
	add_child(player)
	player.play()
	player.finished.connect(_free_clip_player.bind(player))


## Local 3D playback anchored to a node (Mimic speech). If `anchor` is not a
## Marker3D it is treated as a body root and the clip plays 1.5 m above its origin.
## Safe to call with null/invalid anchors, empty bytes or in headless mode.
func play_spatial_clip_from_node(anchor: Node3D, wav_bytes: PackedByteArray) -> void:
	if anchor == null or not is_instance_valid(anchor):
		return
	if not anchor.is_inside_tree():
		return
	if wav_bytes.is_empty() or _is_headless():
		return
	var stream: AudioStreamWAV = _make_wav_stream(wav_bytes)
	if stream == null:
		return
	var player := AudioStreamPlayer3D.new()
	player.name = "SpatialClip"
	player.stream = stream
	player.bus = _get_playback_bus(VOIP_BUS)
	player.unit_size = 5.0
	player.max_distance = voip_max_distance
	player.max_db = 3.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	anchor.add_child(player)
	if not (anchor is Marker3D):
		player.position = Vector3(0.0, 1.5, 0.0)
	player.play()
	player.finished.connect(_free_clip_player.bind(player))


func _make_wav_stream(wav_bytes: PackedByteArray) -> AudioStreamWAV:
	var decoded: Dictionary = WavUtils.decode_wav(wav_bytes)
	if not bool(decoded.get("ok", false)):
		return null
	var samples: PackedFloat32Array = decoded.get("samples", PackedFloat32Array())
	if samples.is_empty():
		return null
	var rate: int = int(decoded.get("sample_rate", GameConfig.VOIP_SAMPLE_RATE))
	if rate <= 0:
		rate = GameConfig.VOIP_SAMPLE_RATE
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = WavUtils.float_to_s16(samples)
	return stream


func _free_clip_player(player: Node) -> void:
	if player != null and is_instance_valid(player):
		player.queue_free()


## Hallucination helper called by PlayerController: plays a quiet, non-spatial burst of
## procedural whisper-like noise for `duration` seconds. Safe in headless mode.
func play_phantom_whisper(duration: float = 4.0) -> void:
	if is_nan(duration) or duration <= 0.0 or _is_headless() or not is_inside_tree():
		return
	var seconds: float = clampf(duration, 0.25, 10.0)
	var rate: int = GameConfig.VOIP_SAMPLE_RATE
	var count: int = int(round(seconds * float(rate)))
	if count <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(Time.get_ticks_usec()) ^ randi()
	var samples := PackedFloat32Array()
	samples.resize(count)
	var filtered: float = 0.0
	var phase: float = 0.0
	for i in count:
		var t: float = float(i) / float(rate)
		# Bursty "sshh" envelope: overlapping slow lobes with silent gaps.
		var lobe: float = pow(maxf(0.0, sin(t * TAU * 2.3 + 0.6)), 3.0)
		var gate: float = 1.0 if fmod(t, 1.7) < 1.15 else 0.0
		phase += (rng.randf() * 2.0 - 1.0) * 0.22
		filtered = lerpf(filtered, rng.randf() * 2.0 - 1.0, 0.35)
		var whisper: float = (filtered * 0.7 + sin(phase * TAU) * 0.3) * lobe * gate
		samples[i] = clampf(whisper * 0.35, -0.6, 0.6)
	var pcm: PackedByteArray = WavUtils.float_to_s16(samples)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = pcm
	var player := AudioStreamPlayer.new()
	player.name = "PhantomWhisper"
	player.stream = stream
	player.bus = _get_playback_bus(VOIP_BUS)
	player.volume_db = -10.0
	add_child(player)
	player.play()
	player.finished.connect(_free_clip_player.bind(player))


func _emit_speech_segment_captured(gating: String) -> void:
	speech_segment_captured.emit(gating)


# ===========================================================================
# Voice relay RPCs (Milestone 3 fills in capture/receivers; relay is safe now)
# ===========================================================================

## Any peer -> server. Validates the sender and rebroadcasts the 20 ms chunk to every
## other registered peer. Channel 0 = proximity, 1 = radio.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_voice_chunk(channel: int, data: PackedByteArray) -> void:
	var nm: Node = _autoload_node("NetworkManager")
	if nm == null or not bool(nm.call("is_host")):
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1:
		return
	var roster: Variant = nm.call("get_players")
	if not (roster is Dictionary) or not (roster as Dictionary).has(sender):
		return
	if channel != CHANNEL_PROXIMITY and channel != CHANNEL_RADIO:
		return
	if data.is_empty() or data.size() > VOICE_CHUNK_MAX_BYTES:
		return
	for pid in multiplayer.get_peers():
		var peer_id: int = int(pid)
		if peer_id == sender:
			continue
		rpc_id(peer_id, "_rpc_voice_delivery", sender, channel, data)


## Server -> client voice delivery. Milestone 3 connects this to the jitter buffers
## and 3D receivers; kept as a validated no-op foundation until then.
@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_voice_delivery(sender_peer: int, channel: int, data: PackedByteArray) -> void:
	if sender_peer <= 1:
		return
	if channel != CHANNEL_PROXIMITY and channel != CHANNEL_RADIO:
		return
	if data.is_empty() or data.size() > VOICE_CHUNK_MAX_BYTES:
		return
