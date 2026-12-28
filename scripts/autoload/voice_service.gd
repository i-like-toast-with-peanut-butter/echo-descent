extends Node
## Echo Descent — VoiceService autoload (ROADMAP §5.2 / §1.5). Owned by NetworkAndVOIPAgent.
##
## Full Milestone 3 voice pipeline:
##  - Microphone capture (non-headless): VoiceCapture bus (muted, AudioEffectCapture) +
##    AudioStreamMicrophone player, stereo->mono, streaming linear resample to 16 kHz.
##  - 20 ms / 320-sample / 640-byte PCM16 frames. Proximity frames are sent only while
##    VAD passes (RMS dB > vad_threshold_db, ~160 ms hangover); radio PTT frames are sent
##    continuously while effective PTT is active (walkie + alive + PTT requested).
##  - Relay: clients -> host via rpc_id(1, "_rpc_voice_chunk"); the host plays them
##    locally and relays to every peer except the sender. The host's own frames go
##    straight to clients via rpc("_rpc_voice_delivery", host_id, ...). Receivers drop
##    any delivery whose sender equals the local peer.
##  - Playback (non-headless): per-speaker AudioStreamGenerator receivers at 16 kHz.
##    Proximity: spatial AudioStreamPlayer3D under GameSession.current_scene_root,
##    repositioned every frame at the speaker player node + 1.5 m. Radio: non-spatial
##    AudioStreamPlayer on the Radio bus with low-level static mixed into the samples;
##    only played while the local player carries a Walkie-Talkie.
##  - VAD speech segmentation (0.2 s pre-roll, closes after 0.45 s silence or 8 s max),
##    contextual gating (live:radio / live:earshot / harvest) and VoicePool submission.
##  - Calibration recording (16 kHz mono WAV -> VoicePool.register_calibration_clip)
##    reuses the same capture bus / mic player as live capture (no double players).
##  - Noise reporting to group "enemies" via apply_noise(world_pos, loudness, sender, kind).
##  - Clip playback helpers for Mimic/AIDirector and phantom whispers for hallucinations.
##  - M6.5 audio cue wiring through the ArtAudio registry (local SFX only; never alters
##    VOIP playback, gating, walkie rules or RPCs):
##      * PTT clicks: walkie_ptt_down / walkie_ptt_up on effective local transmit
##        transitions (one per real transition; blocked attempts stay silent).
##      * Radio channel cues: radio_squelch + a quiet owned radio_static_loop bed while
##        radio traffic (first chunk / clip after idle) is received with the walkie ON;
##        quiet end squelch + loop stop after RADIO_CUE_IDLE_SECONDS of idle.
##      * Hijack surge: radio_hijack_surge once per hijack rising edge (active mimic in
##        group "mimics" with is_radio_hijacking()) while the walkie can hear radio; the
##        static bed swells softly during the hijack.
##      * Diagnostics: get_audio_cue_stats(), reset_audio_cue_stats(), _last_cue.
##
## Everything is headless-safe: without audio hardware no bus/effect/player is ever
## created, mic_available stays false, and all methods remain callable. Automated tests
## can drive the exact same chunking/VAD/radio/gating pipeline with
## simulate_capture_16k(), inspect counters with get_voip_stats(), and evaluate gating
## with classify_speech_gate(). Optional override nodes (voice_pool_override, ...) let
## unit tests inject fakes instead of the real autoloads.

signal mic_status_changed(available: bool, message: String)
signal calibration_progress(elapsed: float, total: float, rms_db: float)
signal calibration_finished(ok: bool, path: String, message: String)
signal audio_tuning_changed(max_distance: float)
signal radio_state_changed(is_transmitting: bool)
## Emitted when a VAD speech segment closes: "live:earshot" | "live:radio" | "harvest".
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
const VOIP_SAMPLE_RATE := GameConfig.VOIP_SAMPLE_RATE
const FRAME_SAMPLES := GameConfig.VOIP_FRAME_SAMPLES           # 320 samples = 20 ms @ 16 kHz
const VOICE_CHUNK_MAX_BYTES := GameConfig.VOIP_FRAME_SAMPLES * 2   # 640 bytes PCM16 mono
const CHANNEL_PROXIMITY := 0
const CHANNEL_RADIO := 1
const CHANNEL_DEAD := 2
const DB_FLOOR := -80.0
const CALIBRATION_GRACE_SECONDS := 5.0
const VAD_HANGOVER_FRAMES := 8                                 # ~160 ms tail hangover for proximity chunks
const VOICE_NOISE_INTERVAL_FRAMES := 13                        # ~0.25 s between live "voice" noise events
const VOICE_NOISE_MIN_LOUDNESS := 0.35
const PREROLL_FRAMES := 10                                     # 0.2 s pre-roll ring for the segmenter
const SILENCE_CLOSE_SAMPLES := 7200                            # 0.45 s of silence closes a segment
const MAX_SEGMENT_SAMPLES := 128000                            # 8 s maximum segment
const MAX_ACCUMULATED_SAMPLES := 32000                         # 2 s safety cap for the 16 kHz frame buffer
const RX_BUFFER_SECONDS := 0.2                                 # AudioStreamGenerator jitter buffer
const RADIO_STATIC_LEVEL := 0.018                              # low-level hiss mixed into radio playback
const VOICE_HEIGHT_OFFSET := Vector3(0.0, 1.5, 0.0)
const GATING_HISTORY_LIMIT := 64
const TX_QUEUE_LIMIT := 96                                     # max queued outgoing chunks (drops oldest)
const TX_DRAIN_CATCHUP_THRESHOLD := 12                         # queue length that enables 2 sends/frame
# M6.5 audio cue ids (ArtAudio registry) + mix / timing constants.
const CUE_PTT_DOWN := "walkie_ptt_down"
const CUE_PTT_UP := "walkie_ptt_up"
const CUE_RADIO_SQUELCH := "radio_squelch"
const CUE_RADIO_STATIC := "radio_static_loop"
const CUE_RADIO_HIJACK := "radio_hijack_surge"
const CUE_PTT_VOLUME_DB := -6.0                                # local PTT click trim (SFX bus)
const CUE_SQUELCH_START_DB := -5.0                             # squelch opening a radio burst
const CUE_SQUELCH_END_DB := -14.0                              # quiet squelch closing a burst
const CUE_HIJACK_SURGE_DB := -6.0                              # one-shot hijack onset
const CUE_STATIC_BED_DB := -20.0                               # quiet static bed under radio speech
const CUE_STATIC_HIJACK_DB := -12.0                            # soft swell while a hijack is active
const RADIO_CUE_IDLE_SECONDS := 0.75                           # radio traffic idle timeout
# Radio bus walkie-talkie coloration (HighPass -> soft-clip Distortion -> LowPass).
const RADIO_HP_CUTOFF_HZ := 420.0
const RADIO_HP_RESONANCE := 0.5
const RADIO_DISTORTION_DRIVE := 0.22
const RADIO_DISTORTION_PRE_GAIN := -2.0
const RADIO_DISTORTION_POST_GAIN := -4.0
const RADIO_DISTORTION_KEEP_HF_HZ := 2200.0
const RADIO_LP_CUTOFF_HZ := 3000.0
const RADIO_LP_RESONANCE := 0.5

## Max audible distance for proximity VOIP (metres). Mimics mirror this value via
## `audio_tuning_changed`. Changing it emits `audio_tuning_changed(value)`.
@export var voip_max_distance: float = GameConfig.VOIP_MAX_DISTANCE:
	set(value):
		var clamped: float = clampf(value, 1.0, 200.0)
		if is_equal_approx(voip_max_distance, clamped):
			return
		voip_max_distance = clamped
		audio_tuning_changed.emit(voip_max_distance)

## VAD threshold in dBFS (frames quieter than this count as silence). Runtime-adjustable
## from HubUI; takes effect on the very next 20 ms frame.
@export var vad_threshold_db: float = -38.0:
	set(value):
		vad_threshold_db = clampf(value, -90.0, 0.0)

## Microphone input gain in dB (-24..+24). Applied as a linear gain (db_to_linear) to
## every 16 kHz sample of each frame before RMS/VAD, transmission and segmentation.
## 0 dB (default) leaves the frame pipeline untouched.
@export var mic_input_gain_db: float = 0.0:
	set(value):
		mic_input_gain_db = clampf(value, -24.0, 24.0)

## User-facing microphone toggle.
@export var mic_enabled: bool = true:
	set(value):
		if mic_enabled == value:
			return
		mic_enabled = value
		if is_node_ready():
			_refresh_mic_availability(true)

## True when a microphone/capture path is usable on this machine (never in headless).
var mic_available: bool = false
## Selected input device name ("Default" or an entry from refresh_input_devices()).
var input_device_name: String = "Default"
## Last device list returned by refresh_input_devices().
var input_devices: Array[String] = ["Default"]

## Optional test injection hooks: when set (and valid), these nodes are used instead of
## the /root autoloads. Leave null in production.
var voice_pool_override: Node = null
var network_manager_override: Node = null
var game_session_override: Node = null

# Local player context (pushed every frame by PlayerController via set_local_player_context).
var _local_peer_id: int = 1
var _local_world_pos: Vector3 = Vector3.ZERO
var _local_alive: bool = true
var _local_has_walkie: bool = true
var _local_context_set: bool = false
# Walkie-Talkie state (separate from the inventory context above, pushed by
# PlayerController via set_walkie_state). Defaults are ON + equipped so tests, menus and
# standalone injections that never toggle the walkie keep the pre-toggle behavior.
var _ctx_walkie_on: bool = true
var _ctx_walkie_equipped: bool = true
var _radio_transmitting: bool = false
var _radio_requested: bool = false
var _dead_ptt_requested: bool = false
var _dead_vad_active: bool = false

# Audio buses / capture state.
var _capture: AudioEffectCapture = null
var _capture_bus_index: int = -1
var _mic_player: AudioStreamPlayer = null
var _mic_player_started: bool = false
var _live_capture_active: bool = false
var _scene_root_was_active: bool = false

# Streaming mono resampler (capture mix rate -> 16 kHz).
var _rs_pos: float = 0.0
var _rs_prev: float = 0.0
var _rs_rate: float = 0.0

# 16 kHz frame accumulator (shared by real capture and simulate_capture_16k).
var _acc16k: PackedFloat32Array = PackedFloat32Array()

# Calibration recording state.
var _calibrating: bool = false
var _calib_seconds: float = 0.0
var _calib_capture_rate: float = 0.0
var _calib_target_frames: int = 0
var _calib_total_frames: int = 0
var _calib_chunks: Array[PackedFloat32Array] = []
var _calib_last_emit_elapsed: float = -1.0
var _calib_start_msec: int = 0

# Live VAD / segmenter state.
var _vad_hangover_frames: int = 0
var _voice_noise_counter: int = VOICE_NOISE_INTERVAL_FRAMES
var _seg_active: bool = false
var _seg_frames: Array[PackedFloat32Array] = []
var _seg_len: int = 0
var _seg_silence_samples: int = 0
var _seg_radio_active: bool = false
var _preroll_frames: Array[PackedFloat32Array] = []

# Receive-side playback state.
var _rx_prox: Dictionary = {}          # peer_id -> {player, playback, root, spatial}
var _rx_radio: Dictionary = {}         # peer_id -> {player, playback, root, spatial}
var _rx_dead: Dictionary = {}          # peer_id -> {player, playback, root, spatial}
var _receiver_scene_root: Node = null
var _applied_max_distance: float = 0.0
var _radio_rng := RandomNumberGenerator.new()

# Status / diagnostics.
var _mic_status_emitted: bool = false
var _last_mic_available: bool = false
var _last_mic_message: String = ""
var _device_poll_accum: float = 0.0

# Test-simulation state + outgoing chunk pacing queue.
var _sim_radio_override: bool = false
var _tx_queue: Array[Dictionary] = []

# M6.5 audio cue state (local SFX only; diagnostics via get_audio_cue_stats()).
var _radio_static_player: AudioStreamPlayer = null   # owned radio_static_loop bed (one max)
var _radio_traffic_active: bool = false
var _radio_idle_elapsed: float = 0.0
var _hijack_active: bool = false
var _cue_was_online: bool = false
var _last_cue: String = ""
var _cue_counts: Dictionary = {}                      # sound id -> times triggered
var _cue_squelch_start: int = 0
var _cue_squelch_end: int = 0
var _cue_static_starts: int = 0
var _cue_static_stops: int = 0

# VOIP statistics (see get_voip_stats()).
var _stat_chunks_sent: int = 0
var _stat_chunks_sent_rpc: int = 0
var _stat_chunks_tx_dropped: int = 0
var _stat_prox_chunks_sent: int = 0
var _stat_radio_chunks_sent: int = 0
var _stat_dead_chunks_sent: int = 0
var _stat_chunks_vad_skipped: int = 0
var _stat_chunks_mic: int = 0
var _stat_chunks_sim: int = 0
var _stat_frames_ingested: int = 0
var _stat_vad_active_frames: int = 0
var _stat_mic_chunks_dropped: int = 0
var _stat_chunks_received: int = 0
var _stat_chunks_relayed: int = 0
var _stat_chunks_relay_deliveries: int = 0
var _stat_chunks_rejected: int = 0
var _stat_chunks_dropped: int = 0
var _stat_chunks_echo_dropped: int = 0
var _stat_chunks_played_prox: int = 0
var _stat_chunks_played_radio: int = 0
var _stat_dead_chunks_played: int = 0
var _stat_radio_unheard: int = 0
var _stat_dead_chunks_unheard: int = 0
var _stat_radio_clips_gated: int = 0
var _stat_radio_chunks_purged: int = 0
var _stat_chunks_audio_pushed: int = 0
var _stat_audio_frames_pushed: int = 0
var _stat_audio_frames_dropped: int = 0
var _stat_segments: int = 0
var _stat_live_segments: int = 0
var _stat_harvest_segments: int = 0
var _stat_voice_noise_events: int = 0
var _stat_noise_reports: int = 0
var _last_gate: String = ""
var _gating_history: Array[String] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	_radio_rng.randomize()
	_applied_max_distance = voip_max_distance
	_refresh_input_devices_internal()
	_setup_audio_buses()
	_refresh_mic_availability(true)
	_cue_was_online = _is_online()
	# Disconnect drop: stop/free the owned radio static bed and clear cue flags.
	var cue_nm: Node = _network_manager()
	if cue_nm != null and cue_nm.has_signal("connection_closed") and not cue_nm.is_connected("connection_closed", _on_network_connection_closed):
		cue_nm.connect("connection_closed", _on_network_connection_closed)


func _exit_tree() -> void:
	_calibrating = false
	_calib_chunks.clear()
	_stop_mic_player()
	_stop_radio_static_bed()
	_radio_traffic_active = false
	_hijack_active = false
	_cleanup_receivers()
	_seg_frames.clear()
	_preroll_frames.clear()
	_acc16k = PackedFloat32Array()
	_tx_queue.clear()
	_live_capture_active = false


func _process(delta: float) -> void:
	# Leaving gameplay (main menu / scene transition) first drops stale capture, radio and
	# receiver state so nothing leaks across scenes before any queued chunk is dispatched.
	_update_scene_state()
	# Pace outgoing voice chunks (1 per frame, 2 when catching up) so bursts never
	# flood ENet's unreliable channel; real capture is ~1 chunk per frame at 50+ fps.
	_drain_tx_queue()
	_device_poll_accum += delta
	if _device_poll_accum >= MIC_POLL_INTERVAL:
		_device_poll_accum = 0.0
		_refresh_input_devices_internal(false)
		_refresh_mic_availability(false)
	if _calibrating:
		_sync_mic_player()
		_process_calibration_frames()
		_live_capture_active = false
	elif _should_run_live_capture():
		_sync_mic_player()
		_process_live_capture()
		_live_capture_active = true
	else:
		if _mic_player != null and is_instance_valid(_mic_player):
			_stop_mic_player()
		if _live_capture_active:
			# Left the gameplay scene / session: drop in-flight capture state so a partial
			# segment never leaks into the next scene.
			_live_capture_active = false
			_reset_resampler()
			_acc16k = PackedFloat32Array()
			_reset_segmenter()
			_vad_hangover_frames = 0
			_voice_noise_counter = VOICE_NOISE_INTERVAL_FRAMES
	_update_audio_cues(delta)
	_update_receivers()


# ===========================================================================
# Audio hardware / buses / dependency helpers (headless-safe)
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


## Ensures the dry VOIP bus and the Radio bus (walkie coloration) exist. The bus
## layout already predefines VOIP and Radio, so this normally only applies the
## Radio effects; it stays safe when there is no audio hardware (headless dummy
## AudioServer still hosts the bus layout and effects — no hardware gate here).
func _setup_audio_buses() -> void:
	if AudioServer.get_bus_index("Master") == -1 and AudioServer.bus_count == 0:
		return
	if _can_use_audio_hardware():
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


## Returns the "Radio" bus index with its walkie-talkie coloration applied:
## HighPass (420 Hz / res 0.5) -> Distortion (MODE_CLIP, drive 0.22, pre -2 dB,
## post -4 dB, keep_hf 2200 Hz) -> LowPass (3000 Hz / res 0.5). If the bus already
## has effects (pre-configured layout or an earlier call) they are left untouched,
## so the function is idempotent. Works with the pre-defined layout bus (index 6,
## 0 effects) as well as a bus created on demand, in headless and hardware runs.
func _ensure_radio_bus() -> int:
	if AudioServer.get_bus_index("Master") == -1 and AudioServer.bus_count == 0:
		return -1
	var idx: int = AudioServer.get_bus_index(RADIO_BUS)
	if idx == -1:
		idx = _ensure_bus(RADIO_BUS)
	if idx < 0:
		return -1
	if AudioServer.get_bus_effect_count(idx) > 0:
		return idx
	# Approximate walkie-talkie static: band-limit, soft clip/distort, then roll off hiss.
	var high_pass := AudioEffectHighPassFilter.new()
	high_pass.cutoff_hz = RADIO_HP_CUTOFF_HZ
	high_pass.resonance = RADIO_HP_RESONANCE
	AudioServer.add_bus_effect(idx, high_pass)
	var distortion := AudioEffectDistortion.new()
	distortion.mode = AudioEffectDistortion.MODE_CLIP
	distortion.drive = RADIO_DISTORTION_DRIVE
	distortion.pre_gain = RADIO_DISTORTION_PRE_GAIN
	distortion.post_gain = RADIO_DISTORTION_POST_GAIN
	distortion.keep_hf_hz = RADIO_DISTORTION_KEEP_HF_HZ
	AudioServer.add_bus_effect(idx, distortion)
	var low_pass := AudioEffectLowPassFilter.new()
	low_pass.cutoff_hz = RADIO_LP_CUTOFF_HZ
	low_pass.resonance = RADIO_LP_RESONANCE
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
## audio hardware became usable after _ready(). Radio playback/cue paths always run
## _ensure_radio_bus() first so the walkie coloration effects are present even when
## the bus was pre-defined by the layout without effects. Falls back to "Master".
func _get_playback_bus(bus_name: String) -> String:
	if bus_name == RADIO_BUS:
		_ensure_radio_bus()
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


func _network_manager() -> Node:
	if network_manager_override != null and is_instance_valid(network_manager_override):
		return network_manager_override
	return _autoload_node("NetworkManager")


func _voice_pool() -> Node:
	if voice_pool_override != null and is_instance_valid(voice_pool_override):
		return voice_pool_override
	return _autoload_node("VoicePool")


func _game_session() -> Node:
	if game_session_override != null and is_instance_valid(game_session_override):
		return game_session_override
	return _autoload_node("GameSession")


func _is_online() -> bool:
	var nm: Node = _network_manager()
	if nm == null or not nm.has_method("is_online"):
		return false
	return bool(nm.call("is_online"))


func _current_scene_root() -> Node:
	var gs: Node = _game_session()
	if gs == null:
		return null
	var root_v: Variant = gs.get("current_scene_root")
	if root_v is Node and is_instance_valid(root_v) and (root_v as Node).is_inside_tree():
		return root_v as Node
	return null


func _effective_local_peer_id() -> int:
	if _local_peer_id > 1:
		return _local_peer_id
	var nm: Node = _network_manager()
	if nm != null and nm.has_method("get_local_peer_id"):
		var id: int = int(nm.call("get_local_peer_id"))
		if id > 1:
			return id
	return _local_peer_id


# ===========================================================================
# Input devices / microphone availability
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


## Selects a microphone input device. Unknown names are ignored. Recreates the capture
## player/effect state so the new device is used; cancels a running calibration.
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
	_restart_capture()
	_refresh_mic_availability(true)


## Stops the capture player, resets the streaming resampler/frame accumulator and
## capture buffer, then restarts capture if live capture should be running.
func _restart_capture() -> void:
	_stop_mic_player()
	_reset_resampler()
	_acc16k = PackedFloat32Array()
	if _capture != null:
		_capture.clear_buffer()
	_sync_mic_player()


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
	_sync_mic_player()
	if force_emit or not _mic_status_emitted or available != _last_mic_available or message != _last_mic_message:
		_mic_status_emitted = true
		_last_mic_available = available
		_last_mic_message = message
		mic_status_changed.emit(available, message)


## True when the live capture pipeline should consume the microphone: usable mic plus a
## loaded gameplay scene (GameSession.current_scene_root). No capture in the main menu,
## while a client waits for the hub, or between scenes.
func _should_run_live_capture() -> bool:
	if _is_headless() or not mic_available or not mic_enabled or _calibrating:
		return false
	return _current_scene_root() != null


## Tracks gameplay-scene presence. When the scene root disappears (return to menu or a
## scene transition), _on_left_gameplay_scene() stops transmission, purges queued chunks,
## frees receivers and resets the capture/segmenter state so nothing carries over.
func _update_scene_state() -> void:
	var root: Node = _current_scene_root()
	if root != null:
		_scene_root_was_active = true
		return
	if _scene_root_was_active or _radio_transmitting or _radio_requested or _dead_ptt_requested or not _tx_queue.is_empty() or _live_capture_active:
		_on_left_gameplay_scene()
	_scene_root_was_active = false


## Drops every piece of per-scene voice state: local player context, effective/requested
## radio transmit (emitting radio_state_changed(false) if it was active), queued chunks,
## radio/proximity receivers, resampler, frame accumulator, segmenter and mic stream.
func _on_left_gameplay_scene() -> void:
	_local_context_set = false
	_radio_requested = false
	_dead_ptt_requested = false
	_dead_vad_active = false
	if _radio_transmitting:
		_radio_transmitting = false
		_play_audio_cue(CUE_PTT_UP, CUE_PTT_VOLUME_DB, "SFX")
		radio_state_changed.emit(false)
	_purge_queued_radio()
	if not _tx_queue.is_empty():
		_stat_chunks_tx_dropped += _tx_queue.size()
		_tx_queue.clear()
	_cleanup_radio_audio_cues()
	_cleanup_receivers()
	_reset_resampler()
	_acc16k = PackedFloat32Array()
	_reset_segmenter()
	_vad_hangover_frames = 0
	_voice_noise_counter = VOICE_NOISE_INTERVAL_FRAMES
	_live_capture_active = false
	if _mic_player != null and is_instance_valid(_mic_player):
		_stop_mic_player()


## Removes not-yet-dispatched radio chunks from the outgoing pacing queue (effective PTT
## stopped: walkie OFF/unequipped, death, or released key). Queued proximity chunks of
## the same speaker keep flowing. Counts radio_chunks_purged.
func _purge_queued_radio() -> void:
	if _tx_queue.is_empty():
		return
	var kept: Array[Dictionary] = []
	var purged: int = 0
	for item in _tx_queue:
		var ch: int = int(item.get("channel", CHANNEL_PROXIMITY))
		if ch == CHANNEL_RADIO:
			purged += 1
		else:
			kept.append(item)
	if purged > 0:
		_tx_queue = kept
		_stat_radio_chunks_purged += purged


## Keeps the single shared microphone player in sync with the desired capture state.
## The same player/effect serves both live VOIP and calibration (never two players).
func _sync_mic_player() -> void:
	if not is_inside_tree() or _is_headless() or not mic_available or not mic_enabled:
		_stop_mic_player()
		return
	if not _calibrating and not _should_run_live_capture():
		_stop_mic_player()
		return
	if _capture == null:
		_capture = _ensure_capture_effect()
	if _capture == null:
		_stop_mic_player()
		return
	if not _ensure_mic_player():
		_stop_mic_player()
		return
	if _mic_player != null and is_instance_valid(_mic_player) and not _mic_player_started:
		# Start once per player instance. Retrying play() every frame spams
		# audio_stream.cpp "start" errors when the stream cannot start (e.g. project
		# setting audio/driver/enable_input is off or no input device is present).
		_mic_player_started = true
		_mic_player.play()
		if _capture != null:
			# Drop whatever silence accumulated in the capture ring before playback began.
			_capture.clear_buffer()


func _ensure_mic_player() -> bool:
	if _mic_player != null and is_instance_valid(_mic_player):
		return true
	if _capture_bus_index < 0 or _is_headless():
		return false
	var player := AudioStreamPlayer.new()
	player.name = "MicCapture"
	player.stream = AudioStreamMicrophone.new()
	player.bus = CAPTURE_BUS
	player.volume_db = 0.0
	add_child(player)
	_mic_player = player
	_mic_player_started = false
	return true


func _stop_mic_player() -> void:
	if _mic_player != null and is_instance_valid(_mic_player):
		_mic_player.stop()
		if _mic_player.get_parent() == self:
			remove_child(_mic_player)
		_mic_player.queue_free()
	_mic_player = null
	_mic_player_started = false


# ===========================================================================
# Local player context / radio PTT
# ===========================================================================

## Called every frame by PlayerController with the local player's state. Cheap: no
## allocations, no RPCs, signals only when the effective radio state changes.
## Walkie power/equip state is tracked separately via set_walkie_state().
func set_local_player_context(peer_id: int, world_pos: Vector3, alive: bool, has_walkie: bool) -> void:
	var was_dead: bool = _is_dead_context()
	_local_context_set = true
	_local_peer_id = peer_id
	_local_world_pos = world_pos
	_local_alive = alive
	_local_has_walkie = has_walkie
	if not _is_dead_context():
		# Alive (or context unset): dead PTT is released and dead receivers are freed.
		_dead_ptt_requested = false
		_dead_vad_active = false
		if was_dead or not _rx_dead.is_empty():
			_cleanup_dead_receivers()
	elif not was_dead:
		# Entering dead context: drop any open alive segment/hangover so nothing leaks
		# onto the dead channel or into the segmenter.
		_reset_segmenter()
		_vad_hangover_frames = 0
		_dead_vad_active = false
	_apply_radio_state()


## Snapshot of the last context passed to set_local_player_context().
func get_local_player_context() -> Dictionary:
	return {
		"peer_id": _local_peer_id,
		"position": _local_world_pos,
		"alive": _local_alive,
		"has_walkie": _local_has_walkie,
		"walkie_on": _ctx_walkie_on,
		"walkie_equipped": _ctx_walkie_equipped,
		"radio_receive_allowed": _radio_receive_allowed(),
	}


## Local Walkie-Talkie state, pushed every frame by PlayerController. Kept separate from
## set_local_player_context() so it survives position/context updates and can be called
## in any order:
##   powered_on - walkie toggle ON: the local player HEARS radio (any hotbar slot)
##   equipped   - the Walkie-Talkie is the active hotbar slot: required to TRANSMIT
## Rules: hear radio = alive AND has_walkie AND powered_on; transmit = PTT requested AND
## alive AND has_walkie AND powered_on AND equipped. Both default to true until changed
## so existing tests/probes that never toggle remain valid. Cheap: early-outs when the
## pair is unchanged, recomputes/emits radio_state_changed only on an actual change, and
## stops live radio playback when the walkie becomes unable to receive.
func set_walkie_state(powered_on: bool, equipped: bool) -> void:
	if _ctx_walkie_on == powered_on and _ctx_walkie_equipped == equipped:
		return
	_ctx_walkie_on = powered_on
	_ctx_walkie_equipped = equipped
	_apply_radio_state()
	if not _radio_receive_allowed():
		_cleanup_radio_receivers()
		_stop_radio_audio_traffic()


## True when the local player can hear radio audio: radio delivery, radio receiver
## playback and play_radio_clip() all gate on this. Compatibility: until
## set_local_player_context() has been called (menus, unit tests, standalone injections)
## returning true preserves the pre-walkie-toggle behavior.
func _radio_receive_allowed() -> bool:
	if not _local_context_set:
		return true
	return _local_alive and _local_has_walkie and _ctx_walkie_on


## Current walkie flags (diagnostics / tests): {walkie_on, walkie_equipped, receive_allowed}.
func get_walkie_state() -> Dictionary:
	return {
		"walkie_on": _ctx_walkie_on,
		"walkie_equipped": _ctx_walkie_equipped,
		"receive_allowed": _radio_receive_allowed(),
		"context_set": _local_context_set,
	}


## PlayerController-facing radio PTT entry point. `enabled` is the PTT request; effective
## transmission additionally requires the local player to be alive, carrying a
## Walkie-Talkie, having the walkie powered ON, and having it equipped (active hotbar
## slot). Emits radio_state_changed only when the effective state changes.
func request_radio_transmit(enabled: bool) -> void:
	_radio_requested = enabled
	_apply_radio_state()


## Roadmap-named alias for request_radio_transmit().
func set_radio_transmit(enabled: bool) -> void:
	request_radio_transmit(enabled)


func is_radio_transmitting() -> bool:
	return _radio_transmitting


## True when the local context has been set and the local player is dead. Before any
## context is set (menus, standalone tests) the default is alive.
func _is_dead_context() -> bool:
	return _local_context_set and not _local_alive


## Dead-player PTT request (PlayerController calls this while dead and V is held). Only
## effective while dead; dead transmission is continuous on CHANNEL_DEAD with no VAD,
## walkie or inventory requirements and never plays radio PTT cues. Reset on scene leave
## and when the local context becomes alive again.
func set_dead_ptt(enabled: bool) -> void:
	_dead_ptt_requested = enabled


func _dead_voice_transmitting() -> bool:
	return _is_dead_context() and (_dead_ptt_requested or _vad_hangover_frames > 0 or _dead_vad_active)


## Snapshot of the dead-voice channel (HUD / diagnostics): {dead, ptt, transmitting,
## active, vad_active, chunks_sent, chunks_played, chunks_unheard}.
func get_dead_voice_state() -> Dictionary:
	var dead: bool = _is_dead_context()
	var vad_active: bool = _vad_hangover_frames > 0 or _dead_vad_active
	var transmitting: bool = dead and (_dead_ptt_requested or vad_active)
	return {
		"dead": dead,
		"ptt": _dead_ptt_requested,
		"transmitting": transmitting,
		"active": transmitting,
		"vad_active": vad_active,
		"chunks_sent": _stat_dead_chunks_sent,
		"chunks_played": _stat_dead_chunks_played,
		"chunks_unheard": _stat_dead_chunks_unheard,
	}


## Current microphone input gain in dB (clamped -24..+24).
func get_mic_input_gain_db() -> float:
	return mic_input_gain_db


## Recomputes effective PTT from request + alive + has_walkie + walkie ON + equipped.
## Signals only when the effective transmit state changes (so re-enabling the walkie
## while PTT is still held resumes transmission and emits radio_state_changed(true)).
func _apply_radio_state() -> void:
	var want: bool = _radio_requested and _local_alive and _local_has_walkie and _ctx_walkie_on and _ctx_walkie_equipped
	if _radio_transmitting == want:
		return
	_radio_transmitting = want
	if not want:
		# Stop sending immediately: drop radio chunks still waiting in the pacing queue.
		_purge_queued_radio()
	# Local PTT click: exactly one cue per real effective-transmit transition (blocked
	# attempts never reach this point; remote chunks never call _apply_radio_state).
	if want:
		_play_audio_cue(CUE_PTT_DOWN, CUE_PTT_VOLUME_DB, "SFX")
	else:
		_play_audio_cue(CUE_PTT_UP, CUE_PTT_VOLUME_DB, "SFX")
	radio_state_changed.emit(_radio_transmitting)


# ===========================================================================
# Calibration recording (16 kHz mono WAV saved through VoicePool)
# ===========================================================================

## Starts recording `seconds` of microphone audio at 16 kHz mono. Returns true when
## recording started; emits calibration_progress while recording and
## calibration_finished(ok, path, message) when done/failed. Without a microphone
## (headless, disabled, no device) or with an invalid duration it emits
## calibration_finished with ok=false and returns false immediately.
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
	_calibrating = true
	_sync_mic_player()
	if _mic_player == null or not is_instance_valid(_mic_player) or not _mic_player.playing:
		_calibrating = false
		_calib_chunks.clear()
		report_calibration_finished(false, "", "Microphone stream could not be started.")
		return false
	if _capture != null:
		_capture.clear_buffer()
	calibration_progress.emit(0.0, seconds, DB_FLOOR)
	return true


## Cancels a running calibration recording, emitting calibration_finished(false, ...).
func cancel_calibration() -> void:
	if not _calibrating:
		return
	report_calibration_finished(false, "", "Calibration cancelled.")


## Internal completion helper: clears calibration state, keeps the shared capture
## stream alive for live VOIP when appropriate, and emits calibration_finished.
func report_calibration_finished(ok: bool, path: String, message: String) -> void:
	_calibrating = false
	_calib_chunks.clear()
	_calib_total_frames = 0
	if _capture != null:
		_capture.clear_buffer()
	_sync_mic_player()
	calibration_finished.emit(ok, path, message)


func _process_calibration_frames() -> void:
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
	if capture_rate != VOIP_SAMPLE_RATE:
		samples = WavUtils.resample_mono(raw, capture_rate, VOIP_SAMPLE_RATE)
	# Guarantee an exact 16 kHz duration (trim/pad the rounding difference of a frame or two).
	var target_count: int = int(round(_calib_seconds * float(VOIP_SAMPLE_RATE)))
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
	var nm: Node = _network_manager()
	if nm != null:
		var prof: Variant = nm.get("profile")
		if prof is Dictionary:
			var clean_uuid: String = _safe_path_segment(str((prof as Dictionary).get("uuid", "")))
			if not clean_uuid.is_empty():
				uuid = clean_uuid
	var dir_path: String = "user://voice_pool/%s" % uuid
	var wav_path: String = "%s/calibration.wav" % dir_path
	if not WavUtils.write_wav_file(wav_path, samples, VOIP_SAMPLE_RATE):
		return {"ok": false, "path": "", "message": "Could not write calibration file to %s." % wav_path}
	var reported_path: String = wav_path
	var vp: Node = _voice_pool()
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
		"message": "Calibration saved (%d samples @ %d Hz)." % [samples.size(), VOIP_SAMPLE_RATE],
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
# Live capture -> 16 kHz mono -> 20 ms frames
# ===========================================================================

func _reset_resampler() -> void:
	_rs_pos = 0.0
	_rs_prev = 0.0
	_rs_rate = 0.0


## Streaming linear resampler: capture-rate mono frames -> 16 kHz mono. Keeps the
## fractional phase (_rs_pos) across buffers so frame boundaries stay seamless. Every
## array access is index-clamped and the loop is bounded by the buffer length, so a
## very large or very short buffer can never read out of bounds. The output lags one
## input sample (the right neighbour is needed for interpolation), which is negligible.
func _resample_stream(mono: PackedFloat32Array, mix_rate: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n: int = mono.size()
	if n <= 0 or mix_rate <= 0.0 or is_nan(mix_rate):
		return out
	# Lower-bound the ratio so even an absurdly low mix rate terminates quickly; real
	# hardware mix rates (8 kHz .. 192 kHz) are unaffected.
	var ratio: float = maxf(mix_rate, 160.0) / float(VOIP_SAMPLE_RATE)
	var pos: float = _rs_pos
	# Defensive resync if the carried phase ever falls outside its valid band (one
	# sample of interpolation lag up to one output step beyond the buffer).
	if is_nan(pos) or pos < -1.0001 or pos > ratio + 1.0001:
		pos = 0.0
	var last: int = n - 1
	# Positions are relative to mono[0]. Both neighbours (idx and idx+1) are read through
	# clampi: idx == -1 legitimately uses the previous buffer's last sample (_rs_prev) as
	# the left neighbour and mono[0] as the right neighbour. pos strictly increases by
	# `ratio` > 0, so the loop always terminates with pos in [last, last + ratio), which
	# leaves _rs_pos = pos - n in [-1, ratio - 1) for the next buffer.
	while pos < float(last):
		var idx: int = int(floor(pos))
		var frac: float = pos - float(idx)
		var i0: int = clampi(idx, 0, last)
		var i1: int = clampi(idx + 1, 0, last)
		var s0: float = _rs_prev if idx < 0 else mono[i0]
		var s1: float = mono[i1]
		out.append(clampf(s0 + (s1 - s0) * frac, -1.0, 1.0))
		pos += ratio
	_rs_prev = mono[last]
	_rs_pos = pos - float(n)
	return out


## Pulls stereo frames from the shared VoiceCapture effect, downmixes to mono,
## resamples to 16 kHz and feeds the frame pipeline.
func _process_live_capture() -> void:
	if _capture == null:
		return
	if _mic_player == null or not is_instance_valid(_mic_player) or not _mic_player.playing:
		# The microphone stream never actually started (e.g. audio/driver/enable_input
		# is disabled or the input device failed); do not consume bus silence.
		return
	var frames_available: int = _capture.get_frames_available()
	if frames_available <= 0:
		return
	var mix_rate: float = AudioServer.get_mix_rate()
	if mix_rate <= 0.0 or is_nan(mix_rate):
		return
	var buffer: PackedVector2Array = _capture.get_buffer(frames_available)
	var count: int = buffer.size()
	if count <= 0:
		return
	var mono := PackedFloat32Array()
	mono.resize(count)
	for i in count:
		var frame: Vector2 = buffer[i]
		mono[i] = (frame.x + frame.y) * 0.5
	if not is_equal_approx(_rs_rate, mix_rate):
		_reset_resampler()
		_rs_rate = mix_rate
	var samples16k: PackedFloat32Array
	if is_equal_approx(mix_rate, float(VOIP_SAMPLE_RATE)):
		samples16k = mono
	else:
		samples16k = _resample_stream(mono, mix_rate)
	if not samples16k.is_empty():
		_ingest_16k(samples16k, "mic", false)


## Appends 16 kHz mono samples to the frame accumulator, enforces the memory cap and
## processes every complete 320-sample frame. Shared by real capture and simulation.
func _ingest_16k(samples: PackedFloat32Array, origin: String, radio_override: bool) -> void:
	if samples.is_empty():
		return
	_acc16k.append_array(samples)
	if _acc16k.size() > MAX_ACCUMULATED_SAMPLES:
		var excess: int = _acc16k.size() - MAX_ACCUMULATED_SAMPLES
		var dropped_frames: int = int(ceil(float(excess) / float(FRAME_SAMPLES)))
		_stat_mic_chunks_dropped += dropped_frames
		_acc16k = _acc16k.slice(_acc16k.size() - MAX_ACCUMULATED_SAMPLES)
	_process_accumulated_frames(origin, radio_override)


func _process_accumulated_frames(origin: String, radio_override: bool) -> void:
	if _acc16k.size() < FRAME_SAMPLES:
		return
	var total: int = _acc16k.size()
	var offset: int = 0
	while total - offset >= FRAME_SAMPLES:
		var frame: PackedFloat32Array = _acc16k.slice(offset, offset + FRAME_SAMPLES)
		offset += FRAME_SAMPLES
		_process_frame(frame, origin, radio_override)
	if offset > 0:
		_acc16k = _acc16k.slice(offset, total)


## One 20 ms / 320-sample 16 kHz mono frame: VAD, chunk transmission (+hangover),
## live voice noise for Listeners and the speech segmenter.
func _process_frame(frame: PackedFloat32Array, origin: String, radio_override: bool) -> void:
	_stat_frames_ingested += 1
	if origin == "mic":
		_stat_chunks_mic += 1
	else:
		_stat_chunks_sim += 1
	# Microphone input gain: linear gain applied to every 16 kHz sample of the frame
	# BEFORE RMS/VAD, transmission/segmentation, clamped to [-1, 1]. At the default
	# 0 dB the frame is left untouched (bit-identical legacy pipeline).
	if mic_input_gain_db != 0.0:
		var gain_linear: float = db_to_linear(mic_input_gain_db)
		var gained := PackedFloat32Array()
		gained.resize(FRAME_SAMPLES)
		for i in FRAME_SAMPLES:
			gained[i] = clampf(frame[i] * gain_linear, -1.0, 1.0)
		frame = gained
	var sum_sq: float = 0.0
	for i in FRAME_SAMPLES:
		var s: float = frame[i]
		sum_sq += s * s
	var rms: float = sqrt(sum_sq / float(FRAME_SAMPLES))
	var db: float = linear_to_db(maxf(rms, 0.00001))
	var vad_now: bool = db > vad_threshold_db
	if vad_now:
		_stat_vad_active_frames += 1
	var radio_on: bool = _radio_transmitting or _sim_radio_override or radio_override
	var dead_ctx: bool = _is_dead_context()
	if not dead_ctx:
		_dead_vad_active = false

	# --- Chunk transmission ---------------------------------------------------
	# Radio PTT is exclusive: while transmitting, frames go on the radio channel
	# continuously (intentional PTT, no VAD gate, no proximity duplicate). Chunks are
	# queued and paced out by _drain_tx_queue() (one per frame, two when catching up).
	# Dead players send only on CHANNEL_DEAD (dead PTT continuous, or VAD + hangover);
	# dead speech never emits noise or feeds the segmenter.
	if radio_on:
		_vad_hangover_frames = 0
		_enqueue_chunk(CHANNEL_RADIO, _frame_to_pcm16(frame))
	elif dead_ctx:
		_dead_vad_active = vad_now
		if _dead_ptt_requested or vad_now:
			if vad_now:
				_vad_hangover_frames = VAD_HANGOVER_FRAMES
			_enqueue_chunk(CHANNEL_DEAD, _frame_to_pcm16(frame))
		elif _vad_hangover_frames > 0:
			_vad_hangover_frames -= 1
			_enqueue_chunk(CHANNEL_DEAD, _frame_to_pcm16(frame))
		else:
			_stat_chunks_vad_skipped += 1
		_reset_segmenter()
		_voice_noise_counter = VOICE_NOISE_INTERVAL_FRAMES
		return
	elif vad_now:
		_vad_hangover_frames = VAD_HANGOVER_FRAMES
		_enqueue_chunk(CHANNEL_PROXIMITY, _frame_to_pcm16(frame))
	elif _vad_hangover_frames > 0:
		_vad_hangover_frames -= 1
		_enqueue_chunk(CHANNEL_PROXIMITY, _frame_to_pcm16(frame))
	else:
		_stat_chunks_vad_skipped += 1
	if dead_ctx:
		# Dead speech (even under a test radio override) never attracts Listeners,
		# feeds Mimic/AIDirector or creates harvest/live segments.
		_dead_vad_active = false
		_reset_segmenter()
		_voice_noise_counter = VOICE_NOISE_INTERVAL_FRAMES
		return

	# --- Live speech noise for Listeners (every ~0.25 s while VAD is active) ---
	if vad_now:
		_voice_noise_counter += 1
		if _voice_noise_counter >= VOICE_NOISE_INTERVAL_FRAMES:
			_voice_noise_counter = 0
			_emit_voice_noise(db)
	else:
		_voice_noise_counter = VOICE_NOISE_INTERVAL_FRAMES

	# --- Speech segmentation --------------------------------------------------
	_feed_segmenter(frame, vad_now, radio_on)


static func _frame_to_pcm16(frame: PackedFloat32Array) -> PackedByteArray:
	return WavUtils.float_to_s16(frame)


## Maps dBFS to a 0..1 loudness (0 dB -> 1.0, -60 dB -> 0.0).
static func _loudness_from_db(db: float) -> float:
	return clampf((db + 60.0) / 60.0, 0.0, 1.0)


func _emit_voice_noise(db: float) -> void:
	if _is_headless() and not is_inside_tree():
		return
	var loudness: float = clampf(_loudness_from_db(db), VOICE_NOISE_MIN_LOUDNESS, 1.0)
	_stat_voice_noise_events += 1
	report_noise(loudness, _local_world_pos, "voice")


# ===========================================================================
# Speech segmentation + contextual gating + VoicePool submission
# ===========================================================================

## Buffers 20 ms frames; opens a segment on VAD speech (with 0.2 s pre-roll), closes it
## after 0.45 s of silence or at 8 s max, then gates and dispatches it.
func _feed_segmenter(frame: PackedFloat32Array, vad_now: bool, radio_frame: bool) -> void:
	if not _seg_active:
		if vad_now:
			_seg_active = true
			_seg_frames.clear()
			_seg_len = 0
			for pre in _preroll_frames:
				_seg_frames.append(pre)
				_seg_len += pre.size()
			_preroll_frames.clear()
			_seg_frames.append(frame)
			_seg_len += frame.size()
			_seg_silence_samples = 0
			_seg_radio_active = radio_frame
		else:
			_preroll_frames.append(frame)
			if _preroll_frames.size() > PREROLL_FRAMES:
				_preroll_frames.pop_front()
		return
	_seg_frames.append(frame)
	_seg_len += frame.size()
	if radio_frame:
		_seg_radio_active = true
	if vad_now:
		_seg_silence_samples = 0
	else:
		_seg_silence_samples += frame.size()
	if _seg_silence_samples >= SILENCE_CLOSE_SAMPLES or _seg_len >= MAX_SEGMENT_SAMPLES:
		_close_segment()


func _reset_segmenter() -> void:
	_seg_active = false
	_seg_frames.clear()
	_seg_len = 0
	_seg_silence_samples = 0
	_seg_radio_active = false
	_preroll_frames.clear()


func _close_segment() -> void:
	var total: int = _seg_len
	if total <= 0:
		_reset_segmenter()
		return
	var samples := PackedFloat32Array()
	samples.resize(total)
	var offset: int = 0
	for f in _seg_frames:
		var fs: int = f.size()
		for i in fs:
			samples[offset + i] = f[i]
		offset += fs
	var radio_was_active: bool = _seg_radio_active
	_reset_segmenter()
	if samples.is_empty():
		return
	var gating: String = classify_speech_gate(radio_was_active, _local_world_pos)
	_stat_segments += 1
	_last_gate = gating
	if gating == "harvest":
		_stat_harvest_segments += 1
	else:
		_stat_live_segments += 1
	if _gating_history.size() >= GATING_HISTORY_LIMIT:
		_gating_history.pop_front()
	_gating_history.append(gating)
	_dispatch_segment(gating, samples, radio_was_active)
	speech_segment_captured.emit(gating)


## Classifies a closed speech segment using live scene state:
##  - "live:radio"    radio active during the segment AND an active Mimic is hijacking radio
##  - "live:earshot"  an active Mimic is within its mimic_hearing_range of the speaker
##  - "harvest"       everything else (stored locally, uploaded in a batch at the Airlock)
## Only nodes in group "mimics" for which is_active() returns true count. Safe to call
## from tests; returns "harvest" when not inside the scene tree.
func classify_speech_gate(radio_active: bool, speaker_pos: Vector3) -> String:
	if not is_inside_tree():
		return "harvest"
	var any_hijack: bool = false
	var any_earshot: bool = false
	for node in get_tree().get_nodes_in_group("mimics"):
		if node == null or not is_instance_valid(node) or not node.has_method("is_active"):
			continue
		var active_v: Variant = node.call("is_active")
		if not (active_v is bool) or not bool(active_v):
			continue
		if radio_active and node.has_method("is_radio_hijacking"):
			var hijack_v: Variant = node.call("is_radio_hijacking")
			if hijack_v is bool and bool(hijack_v):
				any_hijack = true
				break
		if not (node is Node3D):
			continue
		var hearing_range: float = voip_max_distance
		var range_v: Variant = node.get("mimic_hearing_range")
		if range_v is float or range_v is int:
			var r: float = float(range_v)
			if is_finite(r) and r > 0.0:
				hearing_range = r
		var mimic_pos: Vector3 = (node as Node3D).global_position
		if speaker_pos.distance_to(mimic_pos) <= hearing_range:
			any_earshot = true
	if radio_active and any_hijack:
		return "live:radio"
	if any_earshot:
		return "live:earshot"
	return "harvest"


func _local_speaker_identity() -> Array:
	var speaker_uuid: String = "local"
	var speaker_name: String = "Survivor"
	var nm: Node = _network_manager()
	if nm != null:
		var prof_v: Variant = nm.get("profile")
		if prof_v is Dictionary:
			var prof: Dictionary = prof_v
			var u: String = str(prof.get("uuid", ""))
			if not u.is_empty():
				speaker_uuid = u
			var n: String = str(prof.get("name", ""))
			if not n.is_empty():
				speaker_name = n
	return [speaker_uuid, speaker_name]


func _dispatch_segment(gating: String, samples: PackedFloat32Array, radio_was_active: bool) -> void:
	var identity: Array = _local_speaker_identity()
	var speaker_uuid: String = str(identity[0])
	var speaker_name: String = str(identity[1])
	var vp: Node = _voice_pool()
	if gating == "harvest":
		var harvest_meta: Dictionary = {
			"speaker_uuid": speaker_uuid,
			"speaker_name": speaker_name,
			"radio": radio_was_active,
			"position": _local_world_pos,
		}
		if vp != null and vp.has_method("stage_harvest_clip"):
			vp.call("stage_harvest_clip", samples, harvest_meta)
		return
	var live_meta: Dictionary = {
		"purpose": "live",
		"speaker_uuid": speaker_uuid,
		"speaker_name": speaker_name,
		"radio": radio_was_active,
		"position": _local_world_pos,
	}
	if vp == null or not vp.has_method("submit_live_snippet"):
		return
	var wav_bytes: PackedByteArray = WavUtils.encode_wav_16k_mono(samples, VOIP_SAMPLE_RATE)
	vp.call("submit_live_snippet", wav_bytes, live_meta)


# ===========================================================================
# Simulation hook + VOIP statistics (for tests / automated multiplayer probes)
# ===========================================================================

## Pushes synthesized 16 kHz mono float samples through the exact same pipeline as the
## microphone: frame accumulator -> 20 ms PCM16 chunks (proximity via VAD+hangover or
## radio) -> live voice noise -> speech segmenter -> gating -> VoicePool. Works even
## when mic_available is false (headless / no microphone).
##
## `as_radio`: when true, the samples are transmitted on the radio channel for the
## duration of this call and the segment(s) they belong to are treated as "radio PTT
## was active" for gating, completely bypassing the local walkie rules (walkie OFF,
## unequipped, no walkie, dead or no PTT request) — a test override so synthetic radio
## audio can be injected without touching the walkie state. When false, radio is used
## only if the real effective PTT is active (requested + alive + walkie + ON + equipped).
## Samples should be a multiple of 320 for deterministic framing; a trailing partial
## frame stays buffered for the next call. Frames are processed synchronously.
func simulate_capture_16k(samples: PackedFloat32Array, as_radio: bool = false) -> void:
	if samples.is_empty():
		return
	var prev_override: bool = _sim_radio_override
	_sim_radio_override = as_radio
	_ingest_16k(samples, "sim", as_radio)
	_sim_radio_override = prev_override


## Snapshot of the VOIP counters (deep copy; gating_history is an Array of Strings).
## Counter semantics:
##  chunks_sent            local pipeline frames the sender queued for transmission
##  chunks_sent_rpc        of those, frames actually dispatched over the network (paced 1-2/frame)
##  chunks_tx_dropped      frames dropped because the outgoing pacing queue hit its cap
##  tx_queue               frames still waiting in the outgoing pacing queue (0 = all dispatched)
##  prox_chunks_sent       proximity-channel frames sent (VAD + hangover)
##  radio_chunks_sent      radio-channel frames sent (effective PTT / simulated radio)
##  dead_chunks_sent       dead-channel (channel 2) frames sent (dead PTT / VAD + hangover)
##  dead_chunks_played     dead-channel frames accepted for dead-listener playback
##  dead_chunks_unheard    dead-channel frames dropped because the listener is alive
##  dead_ptt               raw dead-player PTT request flag
##  dead_channel_active    dead context AND (dead PTT or VAD hangover/activity)
##  mic_input_gain_db      microphone input gain in dB (-24..+24)
##  chunks_vad_skipped     frames not sent because VAD+hangover was below threshold
##  chunks_mic             frames produced by the real microphone capture
##  chunks_sim             frames injected through simulate_capture_16k()
##  frames_ingested        chunks_mic + chunks_sim
##  vad_active_frames      frames whose RMS dB exceeded vad_threshold_db
##  mic_chunks_dropped     frames dropped by the accumulator overflow guard
##  chunks_received        valid voice frames accepted from the network on this peer
##  chunks_relayed         host: remote frames accepted and relayed to other peers
##  chunks_relay_deliveries host: individual rpc_id deliveries sent to other peers
##  chunks_rejected        frames rejected by validation (size/channel/sender/roster)
##  chunks_dropped         valid frames not played (no speaker node, no walkie, no scene)
##  chunks_echo_dropped    deliveries dropped because the sender is the local peer
##  chunks_played_prox     proximity frames accepted for local playback (headless: logical)
##  chunks_played_radio    radio frames accepted for local playback (needs walkie ON, carried
##                         and alive; headless: logical)
##  radio_unheard          radio frames dropped unheard because the walkie cannot receive
##                         (OFF / not carried / dead); also counted in chunks_dropped
##  radio_clips_gated      play_radio_clip() calls skipped because the walkie cannot receive
##  radio_chunks_purged    queued radio chunks discarded when effective PTT stopped (walkie
##                         OFF/unequipped, death, released key) before they reached the network
##  chunks_audio_pushed    non-headless: chunks that pushed at least one frame into a generator
##  audio_frames_pushed    non-headless: PCM frames pushed into generators
##  audio_frames_dropped   non-headless: PCM frames dropped because the generator buffer was full
##  segments               closed VAD speech segments
##  live_segments          closed segments gated live:earshot or live:radio
##  harvest_segments       closed segments gated harvest
##  voice_noise_events     VAD-driven report_noise(..., "voice") calls
##  noise_reports          all report_noise() calls that passed validation
##  last_gate              most recent gating result ("" before the first segment)
##  gating_history         up to the last 64 gating results, oldest first
##  radio_transmitting     effective PTT: requested AND alive AND has_walkie AND walkie ON
##                         AND walkie equipped (simulate_capture_16k(as_radio=true) bypasses)
##  radio_requested        raw PTT request flag (last value passed to request_radio_transmit)
##  walkie_on              local walkie power flag (default true until set_walkie_state)
##  walkie_equipped        local walkie is the active hotbar slot (default true)
##  radio_receive_allowed  _radio_receive_allowed(): alive + has_walkie + walkie ON (true
##                         before any local context was set, for compatibility)
func get_voip_stats() -> Dictionary:
	return {
		"chunks_sent": _stat_chunks_sent,
		"chunks_sent_rpc": _stat_chunks_sent_rpc,
		"chunks_tx_dropped": _stat_chunks_tx_dropped,
		"tx_queue": _tx_queue.size(),
		"prox_chunks_sent": _stat_prox_chunks_sent,
		"radio_chunks_sent": _stat_radio_chunks_sent,
		"dead_chunks_sent": _stat_dead_chunks_sent,
		"dead_chunks_played": _stat_dead_chunks_played,
		"dead_chunks_unheard": _stat_dead_chunks_unheard,
		"dead_ptt": _dead_ptt_requested,
		"dead_channel_active": _dead_voice_transmitting(),
		"mic_input_gain_db": mic_input_gain_db,
		"chunks_vad_skipped": _stat_chunks_vad_skipped,
		"chunks_mic": _stat_chunks_mic,
		"chunks_sim": _stat_chunks_sim,
		"frames_ingested": _stat_frames_ingested,
		"vad_active_frames": _stat_vad_active_frames,
		"mic_chunks_dropped": _stat_mic_chunks_dropped,
		"chunks_received": _stat_chunks_received,
		"chunks_relayed": _stat_chunks_relayed,
		"chunks_relay_deliveries": _stat_chunks_relay_deliveries,
		"chunks_rejected": _stat_chunks_rejected,
		"chunks_dropped": _stat_chunks_dropped,
		"chunks_echo_dropped": _stat_chunks_echo_dropped,
		"chunks_played_prox": _stat_chunks_played_prox,
		"chunks_played_radio": _stat_chunks_played_radio,
		"radio_unheard": _stat_radio_unheard,
		"radio_clips_gated": _stat_radio_clips_gated,
		"radio_chunks_purged": _stat_radio_chunks_purged,
		"chunks_audio_pushed": _stat_chunks_audio_pushed,
		"audio_frames_pushed": _stat_audio_frames_pushed,
		"audio_frames_dropped": _stat_audio_frames_dropped,
		"segments": _stat_segments,
		"live_segments": _stat_live_segments,
		"harvest_segments": _stat_harvest_segments,
		"voice_noise_events": _stat_voice_noise_events,
		"noise_reports": _stat_noise_reports,
		"last_gate": _last_gate,
		"gating_history": _gating_history.duplicate(),
		"online": _is_online(),
		"radio_transmitting": _radio_transmitting,
		"radio_requested": _radio_requested,
		"walkie_on": _ctx_walkie_on,
		"walkie_equipped": _ctx_walkie_equipped,
		"radio_receive_allowed": _radio_receive_allowed(),
		"sim_radio_override": _sim_radio_override,
		"mic_available": mic_available,
	}


## Resets every VOIP counter and the gating history (does not touch live capture,
## pending segments or VoicePool data).
func reset_voip_stats() -> void:
	_stat_chunks_sent = 0
	_stat_chunks_sent_rpc = 0
	_stat_chunks_tx_dropped = 0
	_stat_prox_chunks_sent = 0
	_stat_radio_chunks_sent = 0
	_stat_dead_chunks_sent = 0
	_stat_chunks_vad_skipped = 0
	_stat_chunks_mic = 0
	_stat_chunks_sim = 0
	_stat_frames_ingested = 0
	_stat_vad_active_frames = 0
	_stat_mic_chunks_dropped = 0
	_stat_chunks_received = 0
	_stat_chunks_relayed = 0
	_stat_chunks_relay_deliveries = 0
	_stat_chunks_rejected = 0
	_stat_chunks_dropped = 0
	_stat_chunks_echo_dropped = 0
	_stat_chunks_played_prox = 0
	_stat_chunks_played_radio = 0
	_stat_dead_chunks_played = 0
	_stat_radio_unheard = 0
	_stat_dead_chunks_unheard = 0
	_stat_radio_clips_gated = 0
	_stat_radio_chunks_purged = 0
	_stat_chunks_audio_pushed = 0
	_stat_audio_frames_pushed = 0
	_stat_audio_frames_dropped = 0
	_stat_segments = 0
	_stat_live_segments = 0
	_stat_harvest_segments = 0
	_stat_voice_noise_events = 0
	_stat_noise_reports = 0
	_last_gate = ""
	_gating_history.clear()
	# Voice reset also drops any radio cue bed/flags (owned static loop is freed).
	_cleanup_radio_audio_cues()


# ===========================================================================
# Noise reporting (Listeners / AI)
# ===========================================================================

## Reports a noise event. Kinds: "footstep" (sprint), "voice" (mic dB), "alarm"
## (trap), "combat". Host/offline dispatches directly to group "enemies" via
## apply_noise(world_pos, loudness, sender_peer, kind); clients route to the host.
## Host-local noise uses the host's own peer id; remote noise keeps the sender id.
func report_noise(loudness: float, world_pos: Vector3, kind: String = "footstep") -> void:
	if is_nan(loudness):
		return
	var level: float = clampf(loudness, 0.0, 1.0)
	if level <= 0.0:
		return
	var noise_kind: String = _normalize_noise_kind(kind)
	_stat_noise_reports += 1
	var nm: Node = _network_manager()
	var dispatch_locally: bool = true
	if nm != null and nm.has_method("is_host") and nm.has_method("is_online"):
		dispatch_locally = bool(nm.call("is_host")) or not bool(nm.call("is_online"))
	if dispatch_locally:
		var sender_peer: int = 1
		if nm != null and nm.has_method("get_local_peer_id"):
			sender_peer = int(nm.call("get_local_peer_id"))
		elif _local_peer_id > 0:
			sender_peer = _local_peer_id
		_dispatch_noise_local(level, world_pos, sender_peer, noise_kind)
	elif is_inside_tree():
		rpc_id(1, "_rpc_report_noise", level, world_pos, noise_kind)


## Host-local alarm helper for traps (LaserTripwireTrap etc.): dispatches loudness
## 1.0 with kind "alarm" to Listeners without a network round trip.
func _host_dispatch_alarm(world_pos: Vector3) -> void:
	var nm: Node = _network_manager()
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
	var nm: Node = _network_manager()
	if nm == null or not bool(nm.call("is_host")):
		return
	if not is_inside_tree():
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
# Voice chunk send / relay / receive
# ===========================================================================

func _is_valid_voice_chunk(channel: int, data: PackedByteArray) -> bool:
	if channel != CHANNEL_PROXIMITY and channel != CHANNEL_RADIO and channel != CHANNEL_DEAD:
		return false
	if data.is_empty() or data.size() > VOICE_CHUNK_MAX_BYTES:
		return false
	if (data.size() % 2) != 0:
		return false
	return true


## Local capture -> outgoing queue. Counters update immediately; the paced network
## dispatch happens in _drain_tx_queue() during _process.
func _enqueue_chunk(channel: int, data: PackedByteArray) -> void:
	if not _is_valid_voice_chunk(channel, data):
		return
	_stat_chunks_sent += 1
	if channel == CHANNEL_RADIO:
		_stat_radio_chunks_sent += 1
	elif channel == CHANNEL_DEAD:
		_stat_dead_chunks_sent += 1
	else:
		_stat_prox_chunks_sent += 1
	if _tx_queue.size() >= TX_QUEUE_LIMIT:
		_tx_queue.pop_front()
		_stat_chunks_tx_dropped += 1
	_tx_queue.append({"channel": channel, "data": data})


## Sends at most one queued chunk per frame (two when the queue is catching up after a
## burst or frame hitch). Offline or with no connected peers the chunk is simply
## consumed without an RPC, so the queue always drains.
func _drain_tx_queue() -> void:
	if _tx_queue.is_empty():
		return
	var budget: int = 1 + (1 if _tx_queue.size() >= TX_DRAIN_CATCHUP_THRESHOLD else 0)
	var sent_now: int = 0
	while sent_now < budget and not _tx_queue.is_empty():
		var item: Dictionary = _tx_queue.pop_front()
		sent_now += 1
		var channel: int = int(item.get("channel", CHANNEL_PROXIMITY))
		var data_v: Variant = item.get("data", null)
		if data_v is PackedByteArray:
			_dispatch_chunk_rpc(channel, data_v)


## Network dispatch for one local chunk. Client: rpc_id(1, "_rpc_voice_chunk"). Host:
## broadcast its own frame directly to clients via rpc("_rpc_voice_delivery", host_id).
## No RPC is attempted when offline or (for the host) when no clients are connected.
func _dispatch_chunk_rpc(channel: int, data: PackedByteArray) -> void:
	var nm: Node = _network_manager()
	if nm == null or not nm.has_method("is_online") or not bool(nm.call("is_online")):
		return
	if not is_inside_tree():
		return
	var api: MultiplayerAPI = multiplayer
	if api == null or api.multiplayer_peer == null:
		return
	if nm.has_method("is_host") and bool(nm.call("is_host")):
		if api.get_peers().is_empty():
			return
		_stat_chunks_sent_rpc += 1
		rpc("_rpc_voice_delivery", _effective_local_peer_id(), channel, data)
	else:
		_stat_chunks_sent_rpc += 1
		rpc_id(1, "_rpc_voice_chunk", channel, data)


## Any peer -> server. The host validates the sender (registered peer, valid channel,
## even payload <= 640 bytes), plays the chunk locally through the shared delivery
## path, then relays it to every other peer except the sender.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_voice_chunk(channel: int, data: PackedByteArray) -> void:
	if not is_inside_tree():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1:
		_stat_chunks_rejected += 1
		return
	_handle_voice_chunk_from(sender, channel, data)


## Host-side handler for a chunk received from `sender_peer` (also callable directly by
## unit tests). Validates, plays locally and relays to all other connected peers.
func _handle_voice_chunk_from(sender_peer: int, channel: int, data: PackedByteArray) -> void:
	var nm: Node = _network_manager()
	if nm == null or not nm.has_method("is_host") or not bool(nm.call("is_host")):
		_stat_chunks_rejected += 1
		return
	if sender_peer <= 1 or not _is_valid_voice_chunk(channel, data):
		_stat_chunks_rejected += 1
		return
	if nm.has_method("get_players"):
		var roster_v: Variant = nm.call("get_players")
		if not (roster_v is Dictionary) or not (roster_v as Dictionary).has(sender_peer):
			_stat_chunks_rejected += 1
			return
	_stat_chunks_received += 1
	# (a) The host hears the speaker through the same local delivery path as clients.
	_deliver_to_local(sender_peer, channel, data)
	# (b) Relay to every peer except the sender (never echo the chunk back to its source).
	_stat_chunks_relayed += 1
	if not is_inside_tree():
		return
	var api: MultiplayerAPI = multiplayer
	if api == null:
		return
	for pid in api.get_peers():
		var peer_id: int = int(pid)
		if peer_id == sender_peer:
			continue
		_stat_chunks_relay_deliveries += 1
		rpc_id(peer_id, "_rpc_voice_delivery", sender_peer, channel, data)


## Server -> client voice delivery (unreliable_ordered). Validates the payload and
## plays it unless the sender is the local peer.
@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_voice_delivery(sender_peer: int, channel: int, data: PackedByteArray) -> void:
	_handle_voice_delivery_from(sender_peer, channel, data)


## Receiver-side validation + local delivery (also callable directly by unit tests).
func _handle_voice_delivery_from(sender_peer: int, channel: int, data: PackedByteArray) -> void:
	if not _is_valid_voice_chunk(channel, data):
		_stat_chunks_rejected += 1
		return
	if sender_peer <= 0 or sender_peer == _effective_local_peer_id():
		# call_remote already prevents self-delivery; this guards broadcasts / bad relays.
		_stat_chunks_echo_dropped += 1
		return
	_stat_chunks_received += 1
	_deliver_to_local(sender_peer, channel, data)


## Plays (or in headless mode, accounts for) one received chunk locally.
func _deliver_to_local(sender_peer: int, channel: int, data: PackedByteArray) -> void:
	if channel == CHANNEL_PROXIMITY:
		_deliver_proximity(sender_peer, data)
	elif channel == CHANNEL_RADIO:
		_deliver_radio(sender_peer, data)
	elif channel == CHANNEL_DEAD:
		_deliver_dead(sender_peer, data)


func _deliver_proximity(sender_peer: int, data: PackedByteArray) -> void:
	var speaker: Node3D = _find_speaker_node(sender_peer)
	if speaker == null:
		_stat_chunks_dropped += 1
		return
	if _is_headless():
		_stat_chunks_played_prox += 1
		return
	var root: Node = _current_scene_root()
	if root == null:
		_stat_chunks_dropped += 1
		return
	var rx: Dictionary = _ensure_receiver(_rx_prox, sender_peer, true, root)
	if rx.is_empty():
		_stat_chunks_dropped += 1
		return
	_stat_chunks_played_prox += 1
	var player_v: Variant = rx.get("player", null)
	if player_v is AudioStreamPlayer3D and is_instance_valid(player_v):
		(player_v as AudioStreamPlayer3D).global_position = speaker.global_position + VOICE_HEIGHT_OFFSET
	_push_chunk(rx, data, false)


## Radio frames are dropped without playback when the local player cannot hear radio
## (walkie OFF / not carried / dead). Network receipt is already counted in
## chunks_received; these gated frames increment radio_unheard (and chunks_dropped) and
## never touch chunks_played_radio or push audio frames.
func _deliver_radio(sender_peer: int, data: PackedByteArray) -> void:
	if not _radio_receive_allowed():
		_stat_chunks_dropped += 1
		_stat_radio_unheard += 1
		return
	# Walkie can hear radio: first chunk after idle opens the radio cue burst
	# (squelch + quiet static bed); later chunks just refresh the idle timer.
	if _is_headless():
		_stat_chunks_played_radio += 1
		_note_radio_rx()
		return
	var root: Node = _current_scene_root()
	if root == null:
		_stat_chunks_dropped += 1
		return
	var rx: Dictionary = _ensure_receiver(_rx_radio, sender_peer, false, root)
	if rx.is_empty():
		_stat_chunks_dropped += 1
		return
	_stat_chunks_played_radio += 1
	_note_radio_rx()
	_push_chunk(rx, data, true)


## Dead-channel frames are only heard by dead players (dead spectators): alive players
## (or unset context) drop them unheard. Dead playback is non-spatial and dry on the
## VOIP bus (no Radio coloration/static/squelch) via a per-speaker generator receiver.
func _deliver_dead(sender_peer: int, data: PackedByteArray) -> void:
	if not _is_dead_context():
		_stat_chunks_dropped += 1
		_stat_dead_chunks_unheard += 1
		return
	if _is_headless():
		_stat_dead_chunks_played += 1
		return
	var root: Node = _current_scene_root()
	if root == null:
		_stat_chunks_dropped += 1
		return
	var rx: Dictionary = _ensure_receiver(_rx_dead, sender_peer, false, root, true)
	if rx.is_empty():
		_stat_chunks_dropped += 1
		return
	_stat_dead_chunks_played += 1
	_push_chunk(rx, data, false)


## Resolves the speaker's player node: GameSession.player_nodes[peer_id] first, then
## any node in group "players" whose `peer_id` property matches. Null when absent.
func _find_speaker_node(peer_id: int) -> Node3D:
	var gs: Node = _game_session()
	if gs != null:
		var nodes_v: Variant = gs.get("player_nodes")
		if nodes_v is Dictionary:
			var nodes: Dictionary = nodes_v
			if nodes.has(peer_id):
				var n_v: Variant = nodes[peer_id]
				if n_v is Node3D and is_instance_valid(n_v) and (n_v as Node3D).is_inside_tree():
					return n_v as Node3D
	if not is_inside_tree():
		return null
	for node in get_tree().get_nodes_in_group("players"):
		if node == null or not is_instance_valid(node) or not (node is Node3D):
			continue
		if not (node as Node3D).is_inside_tree():
			continue
		var pid_v: Variant = node.get("peer_id")
		if (pid_v is int or pid_v is float) and int(pid_v) == peer_id:
			return node as Node3D
	return null


## Returns a live receiver for `peer_id` in `table`, creating one under `root` when
## missing/stale. Cleans up all receivers first if the gameplay scene root changed.
func _ensure_receiver(table: Dictionary, peer_id: int, spatial: bool, root: Node, dead: bool = false) -> Dictionary:
	if _is_headless() or root == null or not is_instance_valid(root) or not root.is_inside_tree():
		return {}
	if _receiver_scene_root != null and _receiver_scene_root != root:
		_cleanup_receivers()
	_receiver_scene_root = root
	if table.has(peer_id):
		var existing_v: Variant = table[peer_id]
		if existing_v is Dictionary:
			var existing: Dictionary = existing_v
			var ex_player: Variant = existing.get("player", null)
			var ex_pb: Variant = existing.get("playback", null)
			var ex_root: Variant = existing.get("root", null)
			if ex_player != null and is_instance_valid(ex_player) and (ex_player is Node) and (ex_player as Node).is_inside_tree() and (ex_player as Node).get_parent() == root and ex_pb != null and is_instance_valid(ex_pb) and ex_root == root:
				return existing
			_free_receiver(existing)
		table.erase(peer_id)
	var created: Dictionary = _create_receiver(peer_id, spatial, root, dead)
	if not created.is_empty():
		table[peer_id] = created
	return created


## Creates a per-speaker AudioStreamGenerator receiver (spatial proximity player,
## non-spatial radio player, or dry non-spatial dead-channel player on the VOIP bus)
## parented under the current gameplay scene root.
func _create_receiver(peer_id: int, spatial: bool, root: Node, dead: bool = false) -> Dictionary:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = float(VOIP_SAMPLE_RATE)
	generator.buffer_length = RX_BUFFER_SECONDS
	if spatial:
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "VoiceRx3D_%d" % peer_id
		p3.stream = generator
		p3.bus = _get_playback_bus(VOIP_BUS)
		p3.unit_size = 5.0
		p3.max_distance = voip_max_distance
		p3.max_db = 3.0
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		root.add_child(p3)
		p3.play()
		var pb3: AudioStreamPlayback = p3.get_stream_playback()
		if pb3 is AudioStreamGeneratorPlayback:
			return {"player": p3, "playback": pb3 as AudioStreamGeneratorPlayback, "root": root, "spatial": true}
		p3.queue_free()
		return {}
	var p := AudioStreamPlayer.new()
	p.name = "VoiceRxDead_%d" % peer_id if dead else "VoiceRxRadio_%d" % peer_id
	p.stream = generator
	p.bus = _get_playback_bus(VOIP_BUS if dead else RADIO_BUS)
	p.volume_db = -1.0
	root.add_child(p)
	p.play()
	var pb: AudioStreamPlayback = p.get_stream_playback()
	if pb is AudioStreamGeneratorPlayback:
		return {"player": p, "playback": pb as AudioStreamGeneratorPlayback, "root": root, "spatial": false}
	p.queue_free()
	return {}


## Pushes PCM16 mono bytes into a receiver's generator, optionally mixing low-level
## radio static. Returns the number of frames pushed. Guards null playback/buffer full.
func _push_chunk(rx: Dictionary, data: PackedByteArray, add_static: bool) -> int:
	var total_frames: int = data.size() >> 1
	if total_frames <= 0:
		return 0
	var pb_v: Variant = rx.get("playback", null)
	if pb_v == null or not is_instance_valid(pb_v) or not (pb_v is AudioStreamGeneratorPlayback):
		_stat_audio_frames_dropped += total_frames
		return 0
	var playback: AudioStreamGeneratorPlayback = pb_v
	var avail: int = playback.get_frames_available()
	if avail <= 0:
		_stat_audio_frames_dropped += total_frames
		return 0
	var to_push: int = mini(total_frames, avail)
	var pushed: int = 0
	for i in to_push:
		var raw_v: int = data.decode_s16(i * 2)
		var sample: float = float(raw_v) / 32768.0
		if add_static:
			sample += (_radio_rng.randf() * 2.0 - 1.0) * RADIO_STATIC_LEVEL
		sample = clampf(sample, -1.0, 1.0)
		if not playback.push_frame(Vector2(sample, sample)):
			break
		pushed += 1
	if pushed < total_frames:
		_stat_audio_frames_dropped += total_frames - pushed
	if pushed > 0:
		_stat_chunks_audio_pushed += 1
		_stat_audio_frames_pushed += pushed
	return pushed


func _free_receiver(rx: Variant) -> void:
	if not (rx is Dictionary):
		return
	var rx_dict: Dictionary = rx
	var player_v: Variant = rx_dict.get("player", null)
	if player_v != null and player_v is Node and is_instance_valid(player_v):
		var node: Node = player_v
		if node.get_parent() != null:
			node.queue_free()
	rx_dict["player"] = null
	rx_dict["playback"] = null


func _cleanup_receivers() -> void:
	for pid in _rx_prox.keys():
		_free_receiver(_rx_prox[pid])
	_rx_prox.clear()
	for pid in _rx_radio.keys():
		_free_receiver(_rx_radio[pid])
	_rx_radio.clear()
	_cleanup_dead_receivers()
	_receiver_scene_root = null


## Frees every non-spatial dead-channel receiver player (context revived / scene end).
func _cleanup_dead_receivers() -> void:
	for pid in _rx_dead.keys():
		_free_receiver(_rx_dead[pid])
	_rx_dead.clear()


## Per-frame receiver upkeep: drops receivers when the session ends or the gameplay
## scene changes, frees receivers whose speaker node vanished, and keeps spatial
## receivers at speaker position + 1.5 m with the current max_distance.
func _update_receivers() -> void:
	if _rx_prox.is_empty() and _rx_radio.is_empty() and _rx_dead.is_empty():
		_receiver_scene_root = null
		return
	if not _is_online():
		_cleanup_receivers()
		return
	var root: Node = _current_scene_root()
	if root == null or root != _receiver_scene_root or not is_instance_valid(root):
		_cleanup_receivers()
		return
	if not is_equal_approx(_applied_max_distance, voip_max_distance):
		_applied_max_distance = voip_max_distance
		for pid in _rx_prox.keys():
			var rx_m: Dictionary = _rx_prox[pid]
			var pm: Variant = rx_m.get("player", null)
			if pm is AudioStreamPlayer3D and is_instance_valid(pm):
				(pm as AudioStreamPlayer3D).max_distance = voip_max_distance
	for pid in _rx_prox.keys():
		var rx: Dictionary = _rx_prox[pid]
		var player_v: Variant = rx.get("player", null)
		var rx_root: Variant = rx.get("root", null)
		if player_v == null or not is_instance_valid(player_v) or rx_root != root or not (player_v is Node) or not (player_v as Node).is_inside_tree():
			_free_receiver(rx)
			_rx_prox.erase(pid)
			continue
		var speaker: Node3D = _find_speaker_node(int(pid))
		if speaker == null:
			_free_receiver(rx)
			_rx_prox.erase(pid)
			continue
		if player_v is AudioStreamPlayer3D:
			(player_v as AudioStreamPlayer3D).global_position = speaker.global_position + VOICE_HEIGHT_OFFSET
	for pid in _rx_radio.keys():
		var rx_r: Dictionary = _rx_radio[pid]
		var r_player: Variant = rx_r.get("player", null)
		var r_root: Variant = rx_r.get("root", null)
		if r_player == null or not is_instance_valid(r_player) or r_root != root or not (r_player is Node) or not (r_player as Node).is_inside_tree():
			_free_receiver(rx_r)
			_rx_radio.erase(pid)
	for pid in _rx_dead.keys():
		var rx_d: Dictionary = _rx_dead[pid]
		var d_player: Variant = rx_d.get("player", null)
		var d_root: Variant = rx_d.get("root", null)
		if d_player == null or not is_instance_valid(d_player) or d_root != root or not (d_player is Node) or not (d_player as Node).is_inside_tree():
			_free_receiver(rx_d)
			_rx_dead.erase(pid)
	# Radio audio is only audible while the local player can hear radio (walkie ON,
	# carried, alive); free radio receivers as soon as that stops being true.
	if not _radio_receive_allowed() and not _rx_radio.is_empty():
		_cleanup_radio_receivers()
	# Dead-channel audio is only audible while the local player is dead.
	if not _is_dead_context() and not _rx_dead.is_empty():
		_cleanup_dead_receivers()


## Frees every non-spatial radio receiver player (walkie turned off / lost / scene end).
func _cleanup_radio_receivers() -> void:
	for pid in _rx_radio.keys():
		_free_receiver(_rx_radio[pid])
	_rx_radio.clear()


# ===========================================================================
# Clip playback (Mimic / AIDirector hooks + hallucination whispers)
# ===========================================================================

## Local one-shot non-spatial playback on the Radio bus (Mimic radio hijack /
## AIDirector). Only audible while the local player can hear radio (_radio_receive_allowed:
## alive + walkie carried + walkie ON; equip slot is irrelevant for hearing). When gated
## this returns before decoding/creating any AudioStreamPlayer and increments
## radio_clips_gated (subtitles are handled separately by Mimic/GameSession). WAV data is
## decoded via WavUtils and resampled to 16 kHz if it is not already. Safe with
## empty/invalid bytes, missing Radio bus or in headless mode (silently ignored).
func play_radio_clip(wav_bytes: PackedByteArray, speaker_id: int = -1) -> void:
	if wav_bytes.is_empty():
		return
	if not _radio_receive_allowed():
		_stat_radio_clips_gated += 1
		return
	var stream: AudioStreamWAV = _make_wav_stream(wav_bytes)
	if stream == null:
		return
	# A valid, audible radio clip counts as radio traffic for the channel cues
	# (squelch + static bed), including in headless runs where audio is skipped.
	_note_radio_rx()
	if _is_headless() or not is_inside_tree():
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


## Local one-shot spatial playback anchored at `anchor`'s global position (Mimic
## proximity speech / AIDirector). The player is parented to `anchor` at local zero,
## sits on the VOIP bus with max_distance = voip_max_distance, unit_size 5 and inverse
## distance attenuation, and frees itself when the clip finishes. Safe with
## null/invalid anchors, empty bytes or in headless mode (silently ignored).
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
	player.position = Vector3.ZERO
	player.play()
	player.finished.connect(_free_clip_player.bind(player))


## Decodes WAV bytes (any supported PCM16 rate) into a 16 kHz mono AudioStreamWAV.
func _make_wav_stream(wav_bytes: PackedByteArray) -> AudioStreamWAV:
	var decoded: Dictionary = WavUtils.decode_wav(wav_bytes)
	if not bool(decoded.get("ok", false)):
		return null
	var samples: PackedFloat32Array = decoded.get("samples", PackedFloat32Array())
	if samples.is_empty():
		return null
	var rate: int = int(decoded.get("sample_rate", VOIP_SAMPLE_RATE))
	if rate <= 0:
		rate = VOIP_SAMPLE_RATE
	if rate != VOIP_SAMPLE_RATE:
		samples = WavUtils.resample_mono(samples, rate, VOIP_SAMPLE_RATE)
	if samples.is_empty():
		return null
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = VOIP_SAMPLE_RATE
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
	var rate: int = VOIP_SAMPLE_RATE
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
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = WavUtils.float_to_s16(samples)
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
# M6.5 audio cues: PTT clicks, radio squelch / static bed, hijack surge
# ===========================================================================
# Local SFX cues only (ArtAudio registry): they never send RPCs, never alter VOIP
# playback/gating or walkie power/equip rules, and are safe in headless runs
# (ArtAudio players work against the dummy driver and free themselves on finished).

## Records and plays one local one-shot cue through ArtAudio (parented to self,
## auto-freed on `finished`). Returns the player, or null when out-of-tree.
func _play_audio_cue(cue_id: String, volume_db: float, bus_override: String = "") -> AudioStreamPlayer:
	_last_cue = cue_id
	_cue_counts[cue_id] = int(_cue_counts.get(cue_id, 0)) + 1
	if not is_inside_tree():
		return null
	var player: AudioStreamPlayer = ArtAudio.play_one_shot(self, cue_id, volume_db, 1.0, bus_override)
	if player != null:
		player.name = "Cue_" + cue_id
	return player


## Marks incoming radio traffic for the channel cues: the first audible radio chunk
## or clip after idle opens a burst (radio_squelch + quiet static bed); further
## traffic only refreshes the idle timer (no extra squelch, no extra loop).
func _note_radio_rx() -> void:
	if not _radio_receive_allowed():
		return
	if _radio_traffic_active:
		_radio_idle_elapsed = 0.0
		return
	_radio_traffic_active = true
	_radio_idle_elapsed = 0.0
	_cue_squelch_start += 1
	_play_audio_cue(CUE_RADIO_SQUELCH, CUE_SQUELCH_START_DB)
	_start_radio_static_bed()


## Target volume of the static bed: quiet by default, softly swelled during a hijack.
func _radio_static_target_db() -> float:
	if _hijack_active:
		return CUE_STATIC_HIJACK_DB
	return CUE_STATIC_BED_DB


## Owns at most one radio_static_loop player: reuses/refreshes an existing one (never
## stacks loops) and only creates it while the local listener can hear radio.
func _start_radio_static_bed() -> void:
	if not _radio_receive_allowed():
		return
	if _radio_static_player != null and is_instance_valid(_radio_static_player):
		_refresh_radio_static_volume()
		return
	if not is_inside_tree():
		return
	var player: AudioStreamPlayer = ArtAudio.play_loop(self, CUE_RADIO_STATIC, _radio_static_target_db(), 0.0, "")
	if player == null:
		return
	player.name = "RadioStaticBed"
	_radio_static_player = player
	_cue_static_starts += 1


func _refresh_radio_static_volume() -> void:
	if _radio_static_player != null and is_instance_valid(_radio_static_player):
		_radio_static_player.volume_db = _radio_static_target_db()


## Stops and frees the owned static bed immediately (detached from the tree so it can
## neither linger nor be counted twice).
func _stop_radio_static_bed() -> void:
	if _radio_static_player == null:
		return
	var player: Variant = _radio_static_player
	_radio_static_player = null
	_cue_static_stops += 1
	if player != null and is_instance_valid(player) and player is Node:
		var node: Node = player
		if node.get_parent() == self:
			remove_child(node)
		node.queue_free()


## Natural end of a radio burst: stop/free the static bed, then play a quiet squelch.
func _end_radio_traffic_cue() -> void:
	var was_active: bool = _radio_traffic_active
	_radio_traffic_active = false
	_radio_idle_elapsed = 0.0
	_stop_radio_static_bed()
	if was_active:
		_cue_squelch_end += 1
		_play_audio_cue(CUE_RADIO_SQUELCH, CUE_SQUELCH_END_DB)


## Walkie can no longer hear radio (OFF / not carried / dead): stop the static bed and
## clear traffic state; keeps the hijack latch so an ongoing hijack cannot re-surge.
func _stop_radio_audio_traffic() -> void:
	_radio_traffic_active = false
	_radio_idle_elapsed = 0.0
	_stop_radio_static_bed()


## Full radio cue reset (scene leave, disconnect, voice reset, exit): stops/frees the
## owned static loop and clears the traffic + hijack flags.
func _cleanup_radio_audio_cues() -> void:
	_radio_traffic_active = false
	_radio_idle_elapsed = 0.0
	_hijack_active = false
	_stop_radio_static_bed()


func _on_network_connection_closed() -> void:
	_cleanup_radio_audio_cues()


## True when any node in group "mimics" is currently active and radio-hijacking
## (same mimic hooks classify_speech_gate() uses: is_active() / is_radio_hijacking()).
func _detect_radio_hijack() -> bool:
	if not is_inside_tree():
		return false
	for node in get_tree().get_nodes_in_group("mimics"):
		if node == null or not is_instance_valid(node) or not (node is Node):
			continue
		if node.has_method("is_active"):
			var active_v: Variant = node.call("is_active")
			if active_v is bool and not bool(active_v):
				continue
		if node.has_method("is_radio_hijacking"):
			var hijack_v: Variant = node.call("is_radio_hijacking")
			if hijack_v is bool and bool(hijack_v):
				return true
	return false


## Hijack edge tracking: on a rising edge of (active && hijacking) while the local
## listener can hear radio, play radio_hijack_surge once and swell the static bed;
## on the falling edge restore the quiet bed volume.
func _update_hijack_cue_state() -> void:
	var hijack_now: bool = _detect_radio_hijack()
	if hijack_now and not _hijack_active:
		_hijack_active = true
		if _radio_receive_allowed():
			_play_audio_cue(CUE_RADIO_HIJACK, CUE_HIJACK_SURGE_DB)
			_refresh_radio_static_volume()
	elif not hijack_now and _hijack_active:
		_hijack_active = false
		_refresh_radio_static_volume()


## Per-frame cue upkeep (called from _process; unit tests may call it directly):
## hijack edge detection, disconnect transition cleanup and radio idle timeout.
func _update_audio_cues(delta: float) -> void:
	if not is_inside_tree():
		return
	_update_hijack_cue_state()
	var online_now: bool = _is_online()
	if _cue_was_online and not online_now:
		_cleanup_radio_audio_cues()
	_cue_was_online = online_now
	if _radio_traffic_active:
		_radio_idle_elapsed += maxf(delta, 0.0)
		if _radio_idle_elapsed >= RADIO_CUE_IDLE_SECONDS:
			_end_radio_traffic_cue()


## Diagnostics for the M6.5 audio cue hooks (read-only snapshot): per-cue trigger
## counts, static-bed lifecycle/state and the current radio/hijack flags.
func get_audio_cue_stats() -> Dictionary:
	var static_alive: bool = _radio_static_player != null and is_instance_valid(_radio_static_player)
	var static_vol: float = 0.0
	if static_alive:
		static_vol = _radio_static_player.volume_db
	return {
		"ptt_down": int(_cue_counts.get(CUE_PTT_DOWN, 0)),
		"ptt_up": int(_cue_counts.get(CUE_PTT_UP, 0)),
		"squelch_start": _cue_squelch_start,
		"squelch_end": _cue_squelch_end,
		"squelch_total": int(_cue_counts.get(CUE_RADIO_SQUELCH, 0)),
		"hijack_surge": int(_cue_counts.get(CUE_RADIO_HIJACK, 0)),
		"static_starts": _cue_static_starts,
		"static_stops": _cue_static_stops,
		"static_active": static_alive,
		"static_volume_db": static_vol,
		"static_target_db": _radio_static_target_db(),
		"static_players_alive": _count_children_named("RadioStaticBed"),
		"cue_players_alive": _count_children_named("Cue_"),
		"radio_traffic_active": _radio_traffic_active,
		"radio_idle_elapsed": _radio_idle_elapsed,
		"hijack_active": _hijack_active,
		"cue_counts": _cue_counts.duplicate(true),
		"last_cue": _last_cue,
	}


## Counts direct children whose name begins with `prefix` (or equals it).
func _count_children_named(prefix: String) -> int:
	var n: int = 0
	for ch in get_children():
		if ch is Node and ((ch as Node).name == prefix or str((ch as Node).name).begins_with(prefix)):
			if ch is AudioStreamPlayer:
				n += 1
	return n


## Clears the cue diagnostics counters and `_last_cue` (does not stop audio; use
## reset_voip_stats() / scene leave to stop the static bed).
func reset_audio_cue_stats() -> void:
	_cue_counts.clear()
	_cue_squelch_start = 0
	_cue_squelch_end = 0
	_cue_static_starts = 0
	_cue_static_stops = 0
	_last_cue = ""
