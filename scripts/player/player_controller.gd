class_name PlayerController
extends CharacterBody3D
## Player character controller for Echo Descent (ROADMAP §5.10).
##
## The scene root is an empty CharacterBody3D; everything is built at runtime:
##   - local peer: collision capsule, Head, Camera3D, AudioListener3D, interact
##     RayCast3D, camera-mounted flashlight SpotLight3D and an InventoryComponent;
##   - remote peers: a procedural PlayerAvatar (no camera, no collision, no input).
##
## `setup(peer_id, info, is_local)` MUST be called by GameSession before add_child.
## `apply_restore_state(state)` supports being called before or after add_child.

signal prompt_changed(text: String)
signal stats_changed
signal hallucination_started(duration: float)
signal local_player_died

# ---- Gameplay audio (Milestone 6.5) --------------------------------------------------------
## Local-player audio cue helper (scripts/player/player_audio.gd). Created for local players only;
## remote proxies / Mimic copies never own one, so they never emit local cues.
const PLAYER_AUDIO_SCRIPT := preload("res://scripts/player/player_audio.gd")
const SENSOR_PING_INTERVAL := 2.0          # motion sensor scan ping cadence while active (s)
const ROBOT_HURT_MIN_DAMAGE := 1.0         # ignore tiny DoT ticks for robot_hurt
const LAMP_FLICKER_RATIO := 0.12           # chest-lamp low-battery flicker threshold
## Footstep ground surfaces: concrete facility floors, metal decks/drains, water puddles.
const AUDIO_SURFACES: Array[String] = ["concrete", "metal", "water"]

# ---- Movement / feel ------------------------------------------------------
const WALK_SPEED := 4.0
const SPRINT_SPEED := 6.4
const CROUCH_SPEED := 2.2
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.1
const CAPSULE_RADIUS := 0.35
const STAND_EYE_HEIGHT := 1.68   # just above the operator collar (first-person body must not clip the eye camera)
const CROUCH_EYE_HEIGHT := 0.95
const GRAVITY := 24.0
const GROUND_ACCEL := 38.0
const AIR_ACCEL := 12.0
const MOUSE_SENSITIVITY := 0.0022
const PITCH_LIMIT := 1.45
const BASE_FOV := 75.0

# ---- Dead spectating -------------------------------------------------------
## When the local chassis dies it leaves the body camera and follows a living squad
## member in a collision-safe third-person orbit. A/D (or Left/Right, mouse wheel)
## cycles living units; the mouse orbits; ESC opens the field terminal as usual.
## With no living unit left, the local camera stays at the body until the host's
## emergency squad reboot fires (GameSession).
const SPECTATE_DISTANCE := 3.4
const SPECTATE_PIVOT_HEIGHT := 1.45
const SPECTATE_MIN_DISTANCE := 0.55
const SPECTATE_PITCH_MIN := -1.15
const SPECTATE_PITCH_MAX := 1.05
const SPECTATE_DEFAULT_PITCH := -0.14
const SPECTATE_FOV := 70.0
const SPECTATE_WALL_MARGIN := 0.22

# ---- Stamina / battery / flashlight --------------------------------------
const STAMINA_DRAIN := 14.0
const STAMINA_REGEN := 12.0
const STAMINA_REGEN_DELAY := 1.0
const STAMINA_SPRINT_MIN := 1.0
const BATTERY_DRAIN_PER_SEC := 0.5
const BATTERY_RESTORE_PCT := 0.6
const FLASHLIGHT_BASE_RANGE := 14.0
## Focused chest-lamp beam (dark-corridor lighting pass): a tight ~22 deg line instead of the old
## wide 28 deg spread, with a brighter hot core so the narrow beam reads far down a dark corridor
## while its edges fall quickly into black. `spot_angle_attenuation` > 1 concentrates light in the
## centre; `spot_attenuation` >= 1 means the throw stays long but dies off faster far away.
const SPOT_ANGLE := 22.0
const SPOT_ENERGY := 4.1
const SPOT_ATTENUATION := 1.05
const SPOT_ANGLE_ATTENUATION := 1.2
const SPOT_COLOR := Color(1.0, 0.88, 0.70, 1.0)   # warm lamp colour (unchanged)
const LOW_BATTERY_FRACTION := 0.2
## ---- Battery-dependent chest-lamp power curve (HUD declutter companion) ------------------------
## Chest-lamp visual output fades smoothly and monotonically with the remaining battery ratio:
##   power = pow(clamp(ratio, 0, 1), LAMP_POWER_EXPONENT)
## ratio 1.0 -> 1.000 (full tuning unchanged: SPOT_ENERGY 4.1, 22 deg, 14 m)
##       0.75 -> 0.783, 0.5 -> 0.555, 0.25 -> 0.308, 0.1 -> 0.141, 0.05 -> 0.078, 0.0 -> 0.0 (off)
## The light energy, beam-cone strength and lamp lens / emitter emissive scale with power. The
## gameplay light range (`get_light_range()`, AI/detection/upgrade value) is NOT changed.
const LAMP_POWER_EXPONENT := 0.85
## Minimum power delta before a draining lamp re-applies the visuals (skips redundant work per tick).
const LAMP_POWER_APPLY_EPS := 0.0005

# ---- Walkie-Talkie power state --------------------------------------------
const WALKIE_MAX_CHARGE := 100.0
const WALKIE_DRAIN_PER_SEC := 0.3          # ≈5.5 min of monitoring from full
const BATTERY_PACK_WALKIE_RESTORE := 25.0
const WALKIE_STATE_REPORT_STEP := 1.0      # report while draining at most once per second

# ---- Interaction / items --------------------------------------------------
const INTERACT_RANGE := 2.8
const DROP_DISTANCE := 1.2
## Drops spawn just above the floor under the drop point; WorldItem settles onto the real floor
## surface below (ground-rest loot, no floating pickup height).
const DROP_HEIGHT := 0.05
const DROP_MIN_Y := 0.05
const GRANT_DROP_CHUNK := 10                # GameSession's drop RPC accepts at most 10 items per request
const GRANT_DROP_RING_RADIUS := 0.30        # extra overflow chunks ring around the owner's feet
## ---- Listener feeding / victim dismemberment ---------------------------------------------------
## When the Listener lands its lethal strike it feeds on the victim for a few seconds, leaving the
## other players time to escape. The host broadcasts `_rpc_dismembered` (call_local) and every
## peer's proxy for the victim plays a short, purely local debris display (no extra RPCs):
## violent scatter, tumbling bounces, sparks, then fade / shrink and free.
const DISMEMBER_FEED_DURATION := 8.0        # default Listener FEEDING window (s) reported with the RPC
const DISMEMBER_FLIGHT_TIME := 1.9          # scatter + tumbling / bouncing settles within this (s)
const DISMEMBER_FADE_START := 2.5           # fade + shrink of the settled debris begins (s)
const DISMEMBER_TOTAL_TIME := 3.4           # hard cap: all debris freed by this time (s, target 3.0-3.6)
const DISMEMBER_GRAVITY := 11.0
const DISMEMBER_LINEAR_DRAG := 0.35
const DISMEMBER_ANGULAR_DRAG := 0.7
const DISMEMBER_BOUNCE := 0.42
const DISMEMBER_MAX_BOUNCES := 4
const DISMEMBER_FLOOR_PAD := 0.05
const DISMEMBER_FLOOR_BOUNCE_MIN_SPEED := 0.7
const DISMEMBER_OUT_SPEED_MIN := 1.7
const DISMEMBER_OUT_SPEED_MAX := 3.5
const DISMEMBER_UP_SPEED_MIN := 2.6
const DISMEMBER_UP_SPEED_MAX := 4.4
const DISMEMBER_SPIN_MAX := 8.0
const DISMEMBER_SPARK_BURST_TIMES := [0.0, 0.24, 0.5]
const DISMEMBER_SPARK_PER_BURST := 5
const DISMEMBER_SPARK_LIFE_MIN := 0.25
const DISMEMBER_SPARK_LIFE_MAX := 0.6
const DISMEMBER_SPARK_SIZE := Vector3(0.035, 0.035, 0.09)
## Stun baton (M5 balance): 2.4 m reach, 5 s stun per enemy hit. The swing recovery is 1.4 s and
## each enemy can only be stunned once per STUN_LOCKOUT_TIME (5 s stun + >= 3 s to recover), so one
## enemy can never be permanently stun-locked by spamming the baton.
const STUN_REACH := 2.4
const STUN_CONE_DOT := 0.25
const STUN_COOLDOWN := 1.4
const STUN_LOCKOUT_TIME := 8.0
const MOTION_SENSOR_TIME := 25.0
const SPRINT_FOOTSTEP_INTERVAL := 0.42
const SPRINT_FOOTSTEP_LOUDNESS := 0.6
const MAX_HALLUCINATION_TIME := 30.0

# ---- Network --------------------------------------------------------------
const STATE_SEND_INTERVAL := 1.0 / 15.0
const REPORT_INTERVAL := 1.0
const REMOTE_INTERP_SPEED := 14.0
const REMOTE_SNAP_DISTANCE := 10.0
const FLAG_CROUCH := 1
const FLAG_SPRINT := 2
const FLAG_FLASHLIGHT := 4
const FLAG_ALIVE := 8
const FLAG_RADIO := 16
const FLAG_SPEAKING := 32
# Scene-ready handshake (M3): a client's local player announces itself to the host's proxy for
# the same peer; the host only starts streaming remote-state RPCs to peers that are ready and
# still connected, which removes "Node not found" noise while a client is loading a scene.
const READY_PING_INTERVAL := 0.4
const READY_PING_MAX_ATTEMPTS := 40

# ---- First-person viewmodel (hand + equipped item) & local body view -------------
const VM_RENDER_LAYER := 2                    # render layer bit 2: local FP body + viewmodel only
const VM_FILL_ENERGY := 0.30                  # subtle fill for the viewmodel / FP body (layer-2 only)
const VM_FILL_RANGE := 1.5
const VM_FILL_COLOR := Color(0.82, 0.84, 0.76, 1.0)   # tempered neutral-olive (no white blow-out)
const VM_BASE_POS := Vector3(0.29, -0.29, -0.42)          # camera-local right-hand hold, further right/down/back
const VM_BASE_ROT := Vector3(0.04, 0.16, -0.10)           # radians: pitch / inward yaw / roll
const VM_CROUCH_POS := Vector3(0.0, -0.035, 0.01)
const VM_SPRINT_POS := Vector3(0.0, -0.05, 0.02)
const VM_HAND_SCALE := 0.75                               # rest-pose hand/forearm scale-down (kept small in the corner)
const VM_RADIO_SCALE_REDUCE := 0.06                       # extra shrink while raised for PTT (0.75 * 0.94 = 0.705)
const VM_RADIO_RAISE_POS := Vector3(-0.17, 0.13, 0.03)    # walkie raised toward the face (PTT): left, lower, near the lens
const VM_RADIO_RAISE_ROT := Vector3(-0.28, 0.12, 0.17)
const VM_HAND_ART_ID := "fp_hand_r"
## Worn bunker palette for the first-person right hand (`fp_hand_r`), applied as per-instance albedo
## overrides only (ArtMaterials.restyle, shared = false): dark olive-grey sleeve, dark rubber/steel
## glove + cuff, dim amber band. Stops the sleeve/forearm reading near-white under the camera fill.
const VM_HAND_PALETTE := {
	"Suit_Base": Color(0.20, 0.22, 0.17, 1.0),
	"Suit_Dark": Color(0.11, 0.12, 0.10, 1.0),
	"M_Steel_Light": Color(0.30, 0.30, 0.26, 1.0),
	"M_Steel": Color(0.20, 0.21, 0.19, 1.0),
	"M_Steel_Dark": Color(0.10, 0.11, 0.10, 1.0),
	"M_Rubber": Color(0.07, 0.075, 0.07, 1.0),
	"M_Amber": Color(0.42, 0.31, 0.13, 1.0),
	"M_Khaki": Color(0.26, 0.25, 0.19, 1.0),
	"M_Bare": Color(0.38, 0.35, 0.30, 1.0),
	"M_Rust": Color(0.28, 0.18, 0.11, 1.0),
	"M_Rust_Dark": Color(0.16, 0.11, 0.08, 1.0),
}
const VM_GHOST_DURATION := 0.38
const VM_ANIM_BATTERY := 0.44
const VM_ANIM_STUN := 0.46
const VM_ANIM_SENSOR := 0.44
const VM_ANIM_WALKIE := 0.34
const VM_ANIM_PRESENT := 0.36
## Per-item hold pose on the hand's grip axis: offset from the grip origin (metres), euler
## rotation in degrees, uniform model scale. Grip axis is Godot Z; forward is -Z.
const VM_ITEM_POSES := {
	"walkie_talkie": {"pos": Vector3(-0.035, 0.09, -0.05), "rot": Vector3(-14.0, 180.0, 8.0), "scale": 0.95},
	"battery_pack": {"pos": Vector3(0.0, 0.055, -0.03), "rot": Vector3(-24.0, 180.0, 0.0), "scale": 1.15},
	"power_cell": {"pos": Vector3(0.0, 0.06, -0.04), "rot": Vector3(-30.0, 180.0, 0.0), "scale": 0.95},
	"keycard": {"pos": Vector3(0.0, 0.07, -0.02), "rot": Vector3(74.0, 0.0, -6.0), "scale": 1.15},
	"stun_baton": {"pos": Vector3(0.0, 0.0, -0.06), "rot": Vector3(16.0, 30.0, 15.0), "scale": 1.0},
	"motion_sensor": {"pos": Vector3(-0.01, 0.065, -0.02), "rot": Vector3(-20.0, 180.0, 0.0), "scale": 1.0},
	"research_data": {"pos": Vector3(0.0, 0.06, -0.02), "rot": Vector3(-16.0, 180.0, 0.0), "scale": 0.95},
	"scrap": {"pos": Vector3(0.0, 0.05, -0.02), "rot": Vector3(8.0, 28.0, 14.0), "scale": 1.0},
	"_default": {"pos": Vector3(0.0, 0.05, -0.03), "rot": Vector3(0.0, 0.0, 0.0), "scale": 1.0},
}

const DEFAULT_SUIT_COLOR := Color(0.34, 0.43, 0.49, 1.0)   # worn field grey-blue (matches PlayerAvatar)
## Robot chassis keys (mirrors ArtLibrary.OPERATOR_BODY_VARIANTS / NetworkManager.CHASSIS_IDS).
const CHASSIS_DEFAULT := "recon"
const CHASSIS_STYLES: Array[String] = ["recon", "bulwark", "searcher"]

# ---- Intro cutscene: local-player boot stand-up (first-launch reveal) ------------------------
const BOOT_DEFAULT_DURATION := 3.2           # stand-up rise (s); the cutscene overlay fades over ~2.5 s
const BOOT_SETTLE_TIME := 0.15               # short settle at standing height before control returns
const BOOT_EYE_START := 0.30                 # camera/eye height above the avatar origin at the start (m)
const BOOT_PITCH_START := 0.20               # rad: slight upward look while on the floor (settles to _pitch)
const BOOT_ROLL_START := -0.10               # rad: slightly off-line servo roll at the start (settles to 0)
const BOOT_SWAY_YAW := 0.03                  # servo sway (rad) during the rise, fading out at the top
const BOOT_SWAY_PITCH := 0.018
const BOOT_SWAY_FREQ := 2.6
const BOOT_SWAY_FADE_START := 0.55           # rise fraction where the sway/stutter starts fading out
const BOOT_STUTTER_AMP := 0.012              # tiny mechanical vertical stutter while rising (m)
const BOOT_STUTTER_FREQ := 9.0
const DEFAULT_KIT := [
	{"id": "walkie_talkie", "count": 1},
	null,
	null,
	null,
]

# ---- Public properties (HUD-facing) --------------------------------------
var peer_id: int = 1
var player_uuid: String = ""
var callsign: String = "Operator"
var is_local_player: bool = false
var alive: bool = true
## Local dead spectating state (read-only for HUD/tests; use get_spectate_state()).
var spectating: bool = false
var spectate_target_peer: int = 0
var health: float = 100.0
var max_health: float = 100.0
var stamina: float = 100.0
var max_stamina: float = 100.0
var flashlight_on: bool = false
var flashlight_battery: float = 100.0
var max_battery: float = 100.0
var inventory: InventoryComponent = null
var selected_slot: int = 0
var radio_active: bool = false
var victim: Node = null

# Walkie-Talkie: player-owned radio state (persists across slots/pickups while carried).
var walkie_on: bool = false
var walkie_charge: float = 100.0
var walkie_equipped: bool = false      # true only while the selected hotbar slot holds the walkie
var walkie_report_count: int = 0       # debug/test counter: report_walkie_state calls made
## Debug/test record of the last grant-overflow drop (empty until an overflow happens):
## {"item_id", "requested", "dropped", "chunks", "positions": Array[Vector3], "routable"}.
var last_grant_drop: Dictionary = {}
var grant_drop_count: int = 0
var last_grant_bank: Dictionary = {}   # last auto-banked currency grant {"kind", "amount"}

# Boot stand-up (intro cutscene) state
var _boot_t: float = 0.0
var _boot_dur: float = BOOT_DEFAULT_DURATION
var _boot_settle: float = 0.0

var current_prompt: String = ""
var motion_sensor_time: float = 0.0
var hallucination_time: float = 0.0
var crouched: bool = false
var sprinting: bool = false
var suit_color: Color = DEFAULT_SUIT_COLOR
var visor_style: String = "standard"
var chassis: String = CHASSIS_DEFAULT
## Intro cutscene hook state: true while the local player is playing the boot stand-up sequence
## (movement / look / items / radio locked, camera rising from the floor to standing eye height).
var boot_active: bool = false

# ---- Runtime nodes --------------------------------------------------------
var head: Node3D = null
var camera: Camera3D = null
var audio_listener: AudioListener3D = null
var interact_ray: RayCast3D = null
var flashlight: SpotLight3D = null
var avatar: PlayerAvatar = null

var _shape_node: CollisionShape3D = null
var _capsule: CapsuleShape3D = null

# ---- Internal state -------------------------------------------------------
var _setup_called: bool = false
var _info: Dictionary = {}
var _built: bool = false
var _yaw: float = 0.0
var _pitch: float = 0.0
var _pending_restore: Dictionary = {}
var _restored: bool = false

var _stamina_regen_delay: float = 0.0
var _sprint_exhausted: bool = false
var _step_timer: float = 0.0
var _stun_cooldown: float = 0.0
var _stun_clock: float = 0.0            # local monotonic seconds for stun lockout timing
var _stun_lockout: Dictionary = {}      # enemy instance id -> _stun_clock time the lockout expires
var _report_timer: float = 0.0
var _stats_poll_timer: float = 0.0
var _state_send_timer: float = 0.0
var _capture_frame: int = -1
var _interact_target: Node = null
var _low_battery_warned: bool = false
var _camera_fx_active: bool = false
var _halluc_sway_t: float = 0.0
var _walkie_reported_charge: float = -1.0
var _walkie_report_timer: float = 0.0
var _walkie_last_carried: bool = false  # last reported carried state (drop / reacquire triggers a report)
var _vm_walkie_led_on: int = -1

# ---- Chest-lamp beam aim (Expansion M1): smoothed / swayed chest-light aim ---------------------
## The chest lamp is the sole personal light. Its beam no longer follows the camera rigidly:
## yaw/pitch are damped toward the camera with a clamped pitch range plus subtle idle / walk bob
## sway (a touch more lag and a slight downward bias while crouched, stronger bob while sprinting).
const LIGHT_AIM_PITCH_MIN := deg_to_rad(-35.0)   # lowest the chest beam will aim (looking down)
const LIGHT_AIM_PITCH_MAX := deg_to_rad(42.0)    # highest the chest beam will aim (looking up)
const LIGHT_AIM_YAW_RATE := 9.0                  # yaw follow damping (1/s): beam lags body turns
const LIGHT_AIM_PITCH_RATE := 8.0                # pitch follow damping (1/s)
const LIGHT_AIM_IDLE_SWAY_YAW := 0.012           # slow breathing sway (rad)
const LIGHT_AIM_IDLE_SWAY_PITCH := 0.006
const LIGHT_AIM_IDLE_SWAY_FREQ := 0.9
const LIGHT_AIM_WALK_SWAY_YAW := 0.045           # walk bob yaw sweep (rad at full sprint speed)
const LIGHT_AIM_WALK_SWAY_PITCH := 0.028
const LIGHT_AIM_WALK_BOB_FREQ := 5.5
const LIGHT_AIM_SPRINT_BOB_MULT := 1.55          # sprinting amplifies the bob sway
const LIGHT_AIM_SPRINT_RATE_MULT := 1.12         # ...and tracks slightly faster
const LIGHT_AIM_CROUCH_PITCH_BIAS := -0.05       # beam tips a little downward while crouched (rad)
const LIGHT_AIM_CROUCH_RATE_MULT := 0.85         # ...with a touch more lag

var _light_aim_yaw: float = 0.0                 # damped world-space yaw of the chest beam
var _light_aim_pitch: float = 0.0               # damped pitch of the chest beam (clamped target)
var _light_sway_t: float = 0.0                  # idle sway clock
var _light_bob_phase: float = 0.0               # walk bob clock
var _local_lamp_cone: Node3D = null             # additive chest-lamp cone (child of `flashlight`)
var _local_lamp_cone_applied_range: float = -1.0  # last range the local cone was retuned for
var _lamp_applied_power: float = -1.0           # last lamp power applied to local light/cone/lens

# ---- Listener feeding / victim dismemberment (victim side) ----
var _dismembered: bool = false                  # victim marked dismembered (until restore / alive reset)
var _dismember_source: String = ""              # attacker name from the RPC ("Listener")
var _dismember_feed_duration: float = 0.0       # FEEDING window reported with the RPC (s)
var _dismember_part_count: int = 0              # body debris pieces spawned by the last dismemberment
var _dismember_root: Node3D = null              # debris container (child of this node) while active
var _dismember_pieces: Array[Dictionary] = []   # per-piece simulation state
var _dismember_sparks: Array[Dictionary] = []   # short-lived spark flickers
var _dismember_elapsed: float = 0.0
var _dismember_rng_seed: int = 0
var _dismember_spark_bursts_done: int = 0
var _dismember_rpc_count: int = 0               # diagnostics: RPC handler invocations (incl. duplicates)

# ---- Local gameplay audio state (PlayerAudio helper; local player only) ----
var _audio: PLAYER_AUDIO_SCRIPT = null
var _audio_slots: Array[Dictionary] = []   # last seen {id, count} per hotbar slot (consumption cues)
var _audio_suppress_slots: int = 0         # >0 while intentional removals must not cue swipe/insert
var _audio_keycard_swiped: bool = false    # set by slot tracking while a cache interaction resolves
var _audio_surface_override: String = ""   # tests: force "concrete" / "metal" / "water" footstep surface
var _audio_surface_source: Node = null     # cached facility root exposing get_surface_at(world_pos)
var _sensor_ping_timer: float = 0.0        # motion sensor periodic ping accumulator

# Remote proxy state
var _net_pos: Vector3 = Vector3.ZERO
var _net_yaw: float = 0.0
var _net_pitch: float = 0.0
var _net_flags: int = FLAG_ALIVE
var _net_health_ratio: float = 1.0
var _net_battery_ratio: float = 1.0
var _has_remote_state: bool = false
var _avatar_rot_y: float = 0.0
var _avatar_pitch: float = 0.0

# ---- Dead spectating (local only) -----------------------------------------
var _spectate_camera: Camera3D = null
var _spectate_listener: AudioListener3D = null
var _spectate_yaw: float = 0.0
var _spectate_pitch: float = SPECTATE_DEFAULT_PITCH
var _spectate_targets_override: Array[int] = []
var _spectate_override_active: bool = false
var _spectate_switch_cooldown: float = 0.0

# Scene-ready handshake state
var _peer_scene_ready: bool = false      # host proxy: this peer's local player node is live
var _client_ready_acked: bool = false    # client local: host proxy acknowledged our ping
var _ready_ping_timer: float = 0.0
var _ready_ping_attempts: int = 0

# First-person viewmodel nodes (children of the local camera) + animation state
var viewmodel_root: Node3D = null
var _vm_hand_anchor: Node3D = null
var _vm_item_holder: Node3D = null
var _vm_ghost_root: Node3D = null
var _vm_fill_light: OmniLight3D = null
var _vm_item_id: String = ""
var _vm_hand_is_art: bool = false
var _vm_item_is_art: bool = false
var _vm_anim_kind: String = ""
var _vm_anim_t: float = 0.0
var _vm_anim_dur: float = 0.0
var _vm_sway_t: float = 0.0
var _vm_bob_phase: float = 0.0
var _vm_look_lag: Vector2 = Vector2.ZERO
var _vm_radio_blend: float = 0.0
var _ghost_node: Node3D = null
var _ghost_kind: String = ""
var _ghost_t: float = 0.0
var _ghost_dur: float = 0.0
var _ghost_base_basis: Basis = Basis.IDENTITY
var _ghost_base_origin: Vector3 = Vector3.ZERO
var _ghost_base_scale: Vector3 = Vector3.ONE
static var _vm_art_lib_cache: Script = null
static var _vm_art_lib_checked: bool = false
static var _vm_art_mats_cache: Script = null
static var _vm_art_mats_checked: bool = false


# ===========================================================================
# Setup / lifecycle
# ===========================================================================

## Called by GameSession BEFORE add_child. `info` = {peer_id, uuid, name, suit_color, visor, alive}.
func setup(p_peer_id: int, info: Dictionary, p_is_local: bool) -> void:
	_setup_called = true
	peer_id = p_peer_id
	is_local_player = p_is_local
	_info = info.duplicate(true) if info != null else {}
	player_uuid = str(_info.get("uuid", ""))
	var nm := str(_info.get("name", "")).strip_edges()
	if nm == "":
		nm = "Operator %d" % peer_id
	callsign = nm
	suit_color = _to_color(_info.get("suit_color", DEFAULT_SUIT_COLOR), DEFAULT_SUIT_COLOR)
	visor_style = str(_info.get("visor", "standard"))
	chassis = _normalize_chassis(str(_info.get("chassis", CHASSIS_DEFAULT)))
	if not is_local_player:
		alive = bool(_info.get("alive", true))
	if _built and avatar != null and is_instance_valid(avatar):
		avatar.configure({"name": callsign, "suit_color": suit_color, "visor": visor_style, "chassis": chassis})


func _ready() -> void:
	if not _setup_called:
		# Running scenes/player.tscn directly (editor/F6): behave as the local player.
		_setup_called = true
		is_local_player = true
		peer_id = 1
		if has_node("/root/NetworkManager") and NetworkManager.has_method("get_local_info"):
			var li = NetworkManager.get_local_info()
			if li is Dictionary:
				_info = (li as Dictionary).duplicate(true)
		if _info.has("peer_id"):
			peer_id = int(_info.get("peer_id", 1))
		player_uuid = str(_info.get("uuid", ""))
		var nm := str(_info.get("name", "")).strip_edges()
		callsign = nm if nm != "" else "Operator"
		suit_color = _to_color(_info.get("suit_color", DEFAULT_SUIT_COLOR), DEFAULT_SUIT_COLOR)
		visor_style = str(_info.get("visor", "standard"))
		chassis = _normalize_chassis(str(_info.get("chassis", CHASSIS_DEFAULT)))
	_build_runtime()
	_built = true
	if is_local_player:
		_initialize_local()
	else:
		_initialize_remote()


func _exit_tree() -> void:
	_clear_dismember()
	if _audio != null and is_instance_valid(_audio):
		_audio.on_exit()
	if is_local_player:
		boot_active = false
		_boot_t = 0.0
		_boot_settle = 0.0
		_clear_viewmodel_ghost()
		if has_node("/root/VoiceService") and VoiceService.has_method("request_radio_transmit"):
			VoiceService.request_radio_transmit(false)


func _build_runtime() -> void:
	add_to_group("players")
	set_multiplayer_authority(1)
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.25
	up_direction = Vector3.UP

	# Collision capsule (height 1.8 standing, 1.1 crouched, radius 0.35).
	_capsule = CapsuleShape3D.new()
	_capsule.radius = CAPSULE_RADIUS
	_capsule.height = STAND_HEIGHT
	_shape_node = CollisionShape3D.new()
	_shape_node.name = "Collision"
	_shape_node.shape = _capsule
	_shape_node.position = Vector3(0.0, STAND_HEIGHT * 0.5, 0.0)
	add_child(_shape_node)

	# Head pivot (camera for local, look rotation for remote avatar).
	head = Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.0, STAND_EYE_HEIGHT, 0.0)
	add_child(head)

	if is_local_player:
		collision_layer = GameConfig.COLLISION_PLAYER
		collision_mask = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_DOOR
		add_to_group("local_player")
		_build_local_nodes()
	else:
		collision_layer = 0
		collision_mask = 0
		_shape_node.disabled = true
		_build_remote_avatar()


func _build_local_nodes() -> void:
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = BASE_FOV
	camera.near = 0.05
	camera.far = 160.0
	camera.current = true
	head.add_child(camera)

	audio_listener = AudioListener3D.new()
	audio_listener.name = "Listener"
	camera.add_child(audio_listener)
	audio_listener.make_current()

	interact_ray = RayCast3D.new()
	interact_ray.name = "InteractRay"
	interact_ray.target_position = Vector3(0.0, 0.0, -INTERACT_RANGE)
	interact_ray.collision_mask = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT
	interact_ray.collide_with_areas = true
	interact_ray.collide_with_bodies = true
	interact_ray.enabled = true
	camera.add_child(interact_ray)
	interact_ray.add_exception(self)

	# Local avatar: first-person body view. Torso / pelvis / legs / left arm stay visible (looking
	# down reveals the bunker suit and the chest lamp); helmet + visors + nameplate are hidden and
	# first-person body parts do not cast shadows. It also hosts the chest-mounted flashlight
	# origin: the beam itself is owned by this controller and aimed with the camera pitch.
	avatar = PlayerAvatar.new()
	avatar.name = "Avatar"
	avatar.configure({"name": callsign, "suit_color": suit_color, "visor": visor_style, "chassis": chassis, "alive": true})
	add_child(avatar)
	avatar.set_external_flashlight(true)
	avatar.set_first_person_view(true)
	avatar.set_alive(true)
	_prepare_local_body_rendering(avatar)

	# Chest-mounted flashlight: child of the avatar at the chest lamp lens, aimed with the camera.
	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.spot_range = FLASHLIGHT_BASE_RANGE
	flashlight.spot_angle = SPOT_ANGLE
	flashlight.spot_angle_attenuation = SPOT_ANGLE_ATTENUATION
	flashlight.spot_attenuation = SPOT_ATTENUATION
	flashlight.light_energy = SPOT_ENERGY
	flashlight.light_color = SPOT_COLOR
	flashlight.shadow_enabled = false
	flashlight.visible = false
	avatar.add_child(flashlight)
	flashlight.position = avatar.get_lamp_lens_position()
	flashlight.rotation = Vector3.ZERO

	inventory = InventoryComponent.new()
	inventory.name = "Inventory"
	add_child(inventory)
	inventory.changed.connect(_on_inventory_changed)
	inventory.slot_changed.connect(_on_inventory_slot_changed)

	# Local-only gameplay audio cue helper (children: ArtAudio one-shots / servo loop).
	_audio = PLAYER_AUDIO_SCRIPT.new()
	_audio.name = "PlayerAudio"
	add_child(_audio)
	_sync_audio_slot_snapshot()

	_build_viewmodel()


## Local first-person body: render on layer 2 (with the viewmodel) so the camera's subtle fill
## light illuminates it without brightening the world, and its meshes never block the camera.
func _prepare_local_body_rendering(body: PlayerAvatar) -> void:
	if body == null:
		return
	# PlayerAvatar stores the layer too, so live chassis rebuilds put the fresh meshes back on it.
	body.set_render_layer(VM_RENDER_LAYER)


func _build_remote_avatar() -> void:
	avatar = PlayerAvatar.new()
	avatar.name = "Avatar"
	avatar.configure({"name": callsign, "suit_color": suit_color, "visor": visor_style, "chassis": chassis, "alive": alive})
	add_child(avatar)
	avatar.set_first_person(false)
	avatar.set_alive(alive)


func _initialize_local() -> void:
	_yaw = rotation.y
	_pitch = 0.0
	max_health = get_max_health()
	max_stamina = get_max_stamina()
	max_battery = get_max_battery()
	health = max_health
	stamina = max_stamina
	flashlight_battery = max_battery
	alive = true
	flashlight_on = false
	radio_active = false
	walkie_on = false
	walkie_charge = WALKIE_MAX_CHARGE
	walkie_equipped = false
	_sensor_ping_timer = 0.0
	_snap_light_aim()
	_apply_light_range()
	_apply_local_light()

	# Default starter kit (walkie_talkie only) unless a restore state supplies one.
	if not _pending_restore.is_empty():
		var st: Dictionary = _pending_restore
		_pending_restore = {}
		_restored = false
		apply_restore_state(st)
	elif not _restored:
		inventory.from_array(_default_kit())
		_restored = true
	_sync_audio_slot_snapshot()

	# Refresh maxima when upgrades / meta progression change.
	if has_node("/root/GameSession") and GameSession.has_signal("run_upgrades_changed"):
		if not GameSession.run_upgrades_changed.is_connected(_on_upgrades_changed):
			GameSession.run_upgrades_changed.connect(_on_upgrades_changed)
	if has_node("/root/NetworkManager") and NetworkManager.has_signal("profile_updated"):
		if not NetworkManager.profile_updated.is_connected(_on_profile_updated):
			NetworkManager.profile_updated.connect(_on_profile_updated)
	if has_node("/root/NetworkManager") and NetworkManager.has_signal("roster_updated"):
		if not NetworkManager.roster_updated.is_connected(_on_roster_updated):
			NetworkManager.roster_updated.connect(_on_roster_updated)
	# Later Locker edits arrive through profile_updated; proxy roster edits through roster_updated /
	# update_roster_info. The setup info already carries the current profile appearance.

	if not _is_ui_blocked():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	_sync_local_chest_light()
	_update_viewmodel(0.0)
	_report_walkie_state()
	_update_radio()
	_report_now()
	stats_changed.emit()
	# Online client: tell the host's proxy for this peer that our scene node is live.
	if _net_online() and not _is_host():
		_send_scene_ready_ping()


func _initialize_remote() -> void:
	set_process(false)
	# Roster appearance changes (callsign / suit colour / visor / chassis) for this peer arrive via
	# NetworkManager.roster_updated (and GameSession may call update_roster_info directly).
	if has_node("/root/NetworkManager") and NetworkManager.has_signal("roster_updated"):
		if not NetworkManager.roster_updated.is_connected(_on_roster_updated):
			NetworkManager.roster_updated.connect(_on_roster_updated)
	if avatar != null and is_instance_valid(avatar):
		avatar.set_first_person(false)
		avatar.set_alive(alive)
		avatar.set_flashlight(false, get_light_range())
		avatar.set_radio_indicator(false)
		avatar.set_crouched(false)


# ===========================================================================
# Restore state
# ===========================================================================

## Restores saved run state. Local player: inventory / health (>= 50) / battery.
## Supported before or after add_child. Host proxies ignore the inventory.
func apply_restore_state(state: Dictionary) -> void:
	if state == null or state.is_empty():
		return
	if not is_local_player:
		return
	# A restored / revived victim is whole again: drop any feeding / dismemberment state.
	_clear_dismember()
	# Revive / restore always leaves the dead spectator camera and returns to the body camera.
	if spectating or _spectate_camera != null:
		_exit_spectate()
	if not _built or inventory == null:
		_pending_restore = state.duplicate(true)
		_restored = true
		return
	max_health = get_max_health()
	max_stamina = get_max_stamina()
	max_battery = get_max_battery()
	var was_dead: bool = not alive
	var raw_inv = state.get("inventory", null)
	_audio_suppress_slots += 1
	if raw_inv is Array:
		inventory.from_array(raw_inv as Array)
	elif inventory.get_slot(0).is_empty() and inventory.get_slot(1).is_empty() and inventory.get_slot(2).is_empty() and inventory.get_slot(3).is_empty():
		# No inventory in the saved state and nothing carried yet -> fresh-start default kit.
		# Any existing gear (even without a flashlight/walkie) is kept untouched.
		inventory.from_array(_default_kit())
	_audio_suppress_slots = maxi(0, _audio_suppress_slots - 1)
	_sync_audio_slot_snapshot()
	var raw_health: float = float(state.get("health", max_health))
	health = clampf(raw_health, 50.0, max_health)
	var raw_battery: float = float(state.get("battery", max_battery))
	flashlight_battery = clampf(raw_battery, 0.0, max_battery)
	stamina = max_stamina
	alive = true
	crouched = false
	sprinting = false
	_sprint_exhausted = false
	_stamina_regen_delay = 0.0
	flashlight_on = false
	radio_active = false
	motion_sensor_time = 0.0
	_stun_cooldown = 0.0
	_stun_lockout.clear()
	hallucination_time = 0.0
	_reset_camera_effects()
	_low_battery_warned = false
	# Walkie-Talkie state survives airlock / floor transitions (saved state carries both fields).
	walkie_charge = clampf(float(state.get("walkie_charge", WALKIE_MAX_CHARGE)), 0.0, WALKIE_MAX_CHARGE)
	walkie_on = bool(state.get("walkie_on", false)) and walkie_charge > 0.0
	_walkie_reported_charge = -1.0
	_restored = true
	# If the previously selected hotbar slot is empty after restoring, focus the first carried item.
	if inventory.get_slot(selected_slot).is_empty():
		for i in InventoryComponent.SLOT_COUNT:
			if not inventory.get_slot(i).is_empty():
				selected_slot = i
				break
	_apply_crouch_geometry(true)
	if avatar != null and is_instance_valid(avatar):
		avatar.set_alive(true)
		# Restored / revived: fresh idle gait (no leftover phase / lean / step events).
		if avatar.has_method("reset_locomotion"):
			avatar.call("reset_locomotion", false)
	_snap_light_aim()
	_apply_light_range()
	_apply_local_light()
	_sync_local_chest_light()
	if _net_online():
		if has_node("/root/GameSession") and GameSession.has_method("report_local_alive"):
			GameSession.report_local_alive(true)
	_report_now()
	_report_walkie_state()
	stats_changed.emit()
	_sensor_ping_timer = 0.0
	if _audio != null and is_instance_valid(_audio):
		_audio.on_exit()   # stop servo / cancel delayed cues cleanly on restore
		_audio.reset_step_sequence()
		if was_dead:
			# In-run revive / respawn: power-back-up cue once. (The intro boot cutscene has its
			# own boot_* sound bed, so _finish_boot_standup does not duplicate robot_reboot.)
			_audio.play_cue("robot_reboot")


# ===========================================================================
# Dead spectating + emergency squad respawn (local player)
# ===========================================================================

## Living squad members the dead local player may spectate, in ascending peer order.
## Real sessions use NetworkManager's roster (alive flag + live player node); tests can
## inject peer ids via set_spectate_targets_for_tests().
func get_spectate_targets() -> Array[int]:
	var out: Array[int] = []
	if not is_local_player:
		return out
	if _spectate_override_active:
		for v in _spectate_targets_override:
			var pid: int = int(v)
			if pid <= 0 or pid == peer_id or out.has(pid):
				continue
			if _spectate_node_alive(pid):
				out.append(pid)
		return out
	var roster: Dictionary = _get_roster()
	var keys: Array = roster.keys()
	keys.sort()
	for k in keys:
		var pid: int = int(k)
		if pid == peer_id or out.has(pid):
			continue
		var info_v: Variant = roster[k]
		if info_v is Dictionary and not bool((info_v as Dictionary).get("alive", true)):
			continue
		if _spectate_node_alive(pid):
			out.append(pid)
	return out


func _spectate_node_alive(pid: int) -> bool:
	var node: Node = _find_spectate_node(pid)
	if node == null or not (node is Node3D) or not (node as Node3D).is_inside_tree():
		return false
	var av: Variant = node.get("alive")
	if typeof(av) == TYPE_BOOL and not bool(av):
		return false
	return true


func _find_spectate_node(pid: int) -> Node:
	if is_inside_tree() and has_node("/root/GameSession"):
		var gs: Node = get_node_or_null("/root/GameSession")
		if gs != null:
			var nodes_v: Variant = gs.get("player_nodes")
			if nodes_v is Dictionary:
				var n_v: Variant = (nodes_v as Dictionary).get(pid, null)
				if n_v != null and n_v is Node and is_instance_valid(n_v):
					var n: Node = n_v as Node
					if n != self and n.is_inside_tree():
						return n
	if not is_inside_tree():
		return null
	for node in get_tree().get_nodes_in_group("players"):
		if node == null or not is_instance_valid(node) or node == self or not (node is Node3D):
			continue
		if not (node as Node3D).is_inside_tree():
			continue
		var pv: Variant = node.get("peer_id")
		if (pv is int or pv is float) and int(pv) == pid:
			return node
	return null


func get_spectate_target_name(pid: int) -> String:
	var node: Node = _find_spectate_node(pid)
	if node != null:
		var cs: Variant = node.get("callsign")
		if typeof(cs) == TYPE_STRING and str(cs).strip_edges() != "":
			return str(cs).strip_edges()
	var roster: Dictionary = _get_roster()
	if roster.has(pid):
		var info_v: Variant = roster[pid]
		if info_v is Dictionary:
			var nm_v: Variant = (info_v as Dictionary).get("name", "")
			if typeof(nm_v) == TYPE_STRING and str(nm_v).strip_edges() != "":
				return str(nm_v).strip_edges()
	return "Operator %d" % pid


## Snapshot for HUD / tests.
func get_spectate_state() -> Dictionary:
	var targets: Array[int] = get_spectate_targets()
	var active: bool = is_local_player and not alive and spectating and _spectate_camera != null and is_instance_valid(_spectate_camera)
	var tpid: int = spectate_target_peer if active else 0
	var tname: String = get_spectate_target_name(tpid) if tpid > 0 else ""
	return {
		"active": active,
		"spectating": active,
		"target_peer": tpid,
		"target_name": tname,
		"target_count": targets.size(),
		"can_spectate": not targets.is_empty(),
		"yaw": _spectate_yaw,
		"pitch": _spectate_pitch,
		"targets": targets.duplicate(),
	}


## Test hook: override spectatable peers (peer ids of nodes in group "players" / player_nodes).
## Empty clears the override and returns to the live roster.
func set_spectate_targets_for_tests(peers: Array = []) -> void:
	_spectate_targets_override.clear()
	_spectate_override_active = not peers.is_empty()
	for p in peers:
		_spectate_targets_override.append(int(p))


## Cycles to the next (>0) or previous (<0) living spectate target. Returns false when no
## living unit exists to spectate.
func cycle_spectate_target(dir: int = 1) -> bool:
	if not is_local_player:
		return false
	var targets: Array[int] = get_spectate_targets()
	if targets.is_empty():
		return false
	if not spectating:
		_enter_spectate()
		if not spectating:
			return false
	var idx: int = targets.find(spectate_target_peer)
	if idx < 0:
		_select_spectate_target(targets[0], true)
		return true
	var step: int = 1 if dir >= 0 else -1
	var next_idx: int = posmod(idx + step, targets.size())
	_select_spectate_target(targets[next_idx], true)
	return true


func _target_view_yaw(pid: int) -> float:
	var node: Node = _find_spectate_node(pid)
	if node == null:
		return 0.0
	var yaw: float = 0.0
	if node is Node3D:
		yaw = (node as Node3D).global_rotation.y
	var av_v: Variant = node.get("avatar")
	if av_v != null and av_v is Node3D and is_instance_valid(av_v) and (av_v as Node3D).is_inside_tree():
		yaw = (av_v as Node3D).global_rotation.y
	return wrapf(yaw, -PI, PI)


func _select_spectate_target(pid: int, snap_view: bool = true) -> void:
	var changed: bool = pid != spectate_target_peer
	spectate_target_peer = pid
	if snap_view or changed:
		_spectate_yaw = _target_view_yaw(pid)
		_spectate_pitch = SPECTATE_DEFAULT_PITCH


func _ensure_spectate_camera() -> void:
	if _spectate_camera != null and is_instance_valid(_spectate_camera):
		return
	var cam := Camera3D.new()
	cam.name = "SpectatorCamera"
	cam.fov = SPECTATE_FOV
	cam.near = 0.05
	cam.far = 160.0
	cam.current = false
	add_child(cam)
	cam.top_level = true
	cam.global_transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, SPECTATE_PIVOT_HEIGHT + 1.2, SPECTATE_DISTANCE))
	var listener := AudioListener3D.new()
	listener.name = "SpectatorListener"
	cam.add_child(listener)
	_spectate_camera = cam
	_spectate_listener = listener
	cam.current = true
	if _spectate_listener != null and is_instance_valid(_spectate_listener):
		_spectate_listener.make_current()
	if camera != null and is_instance_valid(camera):
		camera.current = false


func _enter_spectate() -> void:
	if not is_local_player or alive:
		return
	var targets: Array[int] = get_spectate_targets()
	if targets.is_empty():
		spectating = false
		spectate_target_peer = 0
		return
	_ensure_spectate_camera()
	if _spectate_camera == null or not is_instance_valid(_spectate_camera):
		spectating = false
		return
	spectating = true
	_select_spectate_target(targets[0], true)


## Leaves spectator mode and restores the body camera + body audio listener.
func _exit_spectate() -> void:
	spectating = false
	spectate_target_peer = 0
	if camera != null and is_instance_valid(camera):
		camera.current = true
	if audio_listener != null and is_instance_valid(audio_listener) and audio_listener.is_inside_tree():
		audio_listener.make_current()
	if _spectate_camera != null and is_instance_valid(_spectate_camera):
		_spectate_camera.queue_free()
	_spectate_camera = null
	_spectate_listener = null


func _spectate_view_dir() -> Vector3:
	var cp: float = cos(_spectate_pitch)
	return Vector3(-sin(_spectate_yaw) * cp, sin(_spectate_pitch), -cos(_spectate_yaw) * cp)


## Pulls the spectator camera in front of world geometry so it never sits inside walls.
func _spectate_safe_position(pivot: Vector3, desired: Vector3) -> Vector3:
	if not is_inside_tree():
		return desired
	var world: World3D = get_world_3d()
	if world == null:
		return desired
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return desired
	var query := PhysicsRayQueryParameters3D.create(pivot, desired, GameConfig.COLLISION_WORLD | GameConfig.COLLISION_DOOR)
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return desired
	var hit_pos: Vector3 = hit.get("position", pivot)
	var hit_normal: Vector3 = hit.get("normal", (pivot - desired).normalized())
	var safe: Vector3 = hit_pos + hit_normal * SPECTATE_WALL_MARGIN
	if safe.distance_to(pivot) < SPECTATE_MIN_DISTANCE:
		var away: Vector3 = safe - pivot
		if away.length() < 0.001:
			away = desired - pivot
		if away.length() < 0.001:
			away = Vector3(0.0, 0.0, 1.0)
		safe = pivot + away.normalized() * SPECTATE_MIN_DISTANCE
	return safe


func _update_spectate(_delta: float) -> void:
	if not is_local_player or alive:
		return
	var targets: Array[int] = get_spectate_targets()
	if targets.is_empty():
		if spectating or _spectate_camera != null:
			_exit_spectate()
		return
	if not spectating or _spectate_camera == null or not is_instance_valid(_spectate_camera):
		_enter_spectate()
		if not spectating:
			return
	if not targets.has(spectate_target_peer):
		_select_spectate_target(targets[0], true)
	var target_v: Node = _find_spectate_node(spectate_target_peer)
	if target_v == null or not (target_v is Node3D):
		_exit_spectate()
		return
	var target: Node3D = target_v as Node3D
	var pivot: Vector3 = target.global_position + Vector3(0.0, SPECTATE_PIVOT_HEIGHT, 0.0)
	var view_dir: Vector3 = _spectate_view_dir()
	var desired: Vector3 = pivot - view_dir * SPECTATE_DISTANCE
	var cam_pos: Vector3 = _spectate_safe_position(pivot, desired)
	_spectate_camera.global_transform = Transform3D(Basis.looking_at(view_dir, Vector3.UP), cam_pos)


## Host-ordered emergency squad reboot: teleport to the scene spawn point and revive with
## the supplied fresh-chassis state (never keeps dropped items / old battery).
func respawn_from_squad(spawn_xf: Transform3D, state: Dictionary) -> void:
	if not is_local_player:
		return
	_exit_spectate()
	velocity = Vector3.ZERO
	global_transform = spawn_xf
	_yaw = wrapf(spawn_xf.basis.get_euler().y, -PI, PI)
	_pitch = 0.0
	rotation = Vector3(0.0, _yaw, 0.0)
	if head != null and is_instance_valid(head):
		head.rotation.x = 0.0
		head.position.y = STAND_EYE_HEIGHT
	if is_inside_tree():
		reset_physics_interpolation()
	var st: Dictionary = state.duplicate(true) if state != null else {}
	if st.is_empty():
		st = {"inventory": _default_kit(), "health": 50.0, "battery": 50.0, "walkie_charge": 100.0, "walkie_on": false}
	apply_restore_state(st)
	_capture_frame = Engine.get_process_frames()
	_snap_light_aim()
	_apply_local_light()


# ===========================================================================
# Stats (meta + run upgrade aware)
# ===========================================================================

func get_max_health() -> float:
	var add := 0.0
	var meta: Dictionary = _meta_bonuses()
	add += float(meta.get("max_health_add", 0.0))
	var run: Dictionary = _run_bonuses()
	add += float(run.get("max_health_add", 0.0))
	return 100.0 + add


func get_max_stamina() -> float:
	var add := 0.0
	var meta: Dictionary = _meta_bonuses()
	add += float(meta.get("stamina_add", 0.0))
	var run: Dictionary = _run_bonuses()
	add += float(run.get("max_stamina_add", 0.0))
	return 100.0 + add


func get_max_battery() -> float:
	var mult := 1.0
	var meta: Dictionary = _meta_bonuses()
	mult *= float(meta.get("battery_mult", 1.0))
	var run: Dictionary = _run_bonuses()
	mult *= float(run.get("battery_mult", 1.0))
	return 100.0 * maxf(0.1, mult)


func get_light_range() -> float:
	var mult := 1.0
	var run: Dictionary = _run_bonuses()
	mult = float(run.get("flashlight_range_mult", 1.0))
	return FLASHLIGHT_BASE_RANGE * maxf(0.1, mult)


func _stamina_regen_mult() -> float:
	var run: Dictionary = _run_bonuses()
	return float(run.get("stamina_regen_mult", 1.0))


func _meta_bonuses() -> Dictionary:
	if is_inside_tree() and has_node("/root/NetworkManager") and NetworkManager.has_method("get_meta_bonuses"):
		var mb = NetworkManager.get_meta_bonuses()
		if mb is Dictionary:
			return mb as Dictionary
	return {}


func _run_bonuses() -> Dictionary:
	if is_inside_tree() and has_node("/root/GameSession") and GameSession.has_method("get_upgrade_bonuses"):
		var rb = GameSession.get_upgrade_bonuses()
		if rb is Dictionary:
			return rb as Dictionary
	return {}


func _on_upgrades_changed(_upgrades: Dictionary) -> void:
	_refresh_max_stats()


func _on_profile_updated(profile: Dictionary) -> void:
	_refresh_max_stats()
	# Locker appearance edits (name / suit colour / visor / chassis) apply to the local robot
	# immediately. Remote proxies are driven by roster_updated / update_roster_info instead.
	if not is_local_player or not _built or profile == null or profile.is_empty():
		return
	update_roster_info(profile)


func _on_roster_updated(roster: Dictionary) -> void:
	# Local appearance follows profile_updated (the profile is the source of truth for this peer);
	# roster broadcasts drive remote proxies only, so a lagging roster entry can never override a
	# fresh local Locker choice.
	if not _built or is_local_player or roster == null or roster.is_empty():
		return
	var entry: Variant = roster.get(peer_id, null)
	if entry is Dictionary:
		update_roster_info(entry as Dictionary)


## Normalizes a robot chassis key (or model id); unknown / empty input falls back to "recon".
func _normalize_chassis(raw: String) -> String:
	var s: String = raw.strip_edges().to_lower()
	if s.begins_with("operator_body"):
		s = s.substr("operator_body".length()).trim_prefix("_")
		if s == "":
			return CHASSIS_DEFAULT
	if CHASSIS_STYLES.has(s):
		return s
	return CHASSIS_DEFAULT


## Applies a roster / profile appearance update to this player node - local player or remote proxy
## - without touching gameplay state: `name`/`callsign`, `uuid`, `chassis`, `suit_color`, `visor`
## (only present keys are applied; `peer_id`, when given, must match this node). The avatar is
## reconfigured live (chassis swap rebuilds the robot model cleanly) and the nameplate/HUD refresh.
## Called by NetworkManager signal handlers and by GameSession roster sync when available.
func update_roster_info(info: Dictionary) -> void:
	if info == null or info.is_empty() or not _built:
		return
	if info.has("peer_id"):
		var pid: int = int(info.get("peer_id", peer_id))
		if pid > 0 and pid != peer_id:
			return   # roster entry for another peer
	var appearance_changed := false
	if info.has("uuid"):
		var u: String = str(info.get("uuid", ""))
		if u != "":
			player_uuid = u
	var nm_raw: Variant = info.get("name", info.get("callsign", null))
	if nm_raw != null:
		var nm: String = str(nm_raw).strip_edges()
		if nm != "":
			callsign = nm
	if info.has("chassis"):
		var c: String = _normalize_chassis(str(info.get("chassis", CHASSIS_DEFAULT)))
		if c != chassis:
			chassis = c
			appearance_changed = true
	if info.has("suit_color"):
		var sc: Color = _to_color(info.get("suit_color", suit_color), suit_color)
		if not sc.is_equal_approx(suit_color):
			suit_color = sc
			appearance_changed = true
	if info.has("visor"):
		var vs: String = str(info.get("visor", "standard")).strip_edges().to_lower()
		if PlayerAvatar.VISOR_STYLES.has(vs) and vs != visor_style:
			visor_style = vs
			appearance_changed = true
	# Keep `_info` in sync for anything that reads it later.
	_info["name"] = callsign
	_info["suit_color"] = suit_color
	_info["visor"] = visor_style
	_info["chassis"] = chassis
	if player_uuid != "":
		_info["uuid"] = player_uuid
	if avatar != null and is_instance_valid(avatar):
		avatar.apply_appearance({"name": callsign, "suit_color": suit_color, "visor": visor_style, "chassis": chassis})
		if is_local_player:
			# Live chassis rebuilds keep the FP layer / glow dome / lamp sync fresh.
			_sync_local_chest_light()
	stats_changed.emit()


## Recomputes maxima; preserves current ratios (so +max health at full HP heals the gain).
func _refresh_max_stats() -> void:
	if not is_local_player:
		return
	var new_hp: float = get_max_health()
	var new_st: float = get_max_stamina()
	var new_bat: float = get_max_battery()
	var changed := false
	if not is_equal_approx(new_hp, max_health):
		if max_health > 0.0:
			health = clampf(health / max_health * new_hp, 0.0, new_hp)
		max_health = new_hp
		changed = true
	if not is_equal_approx(new_st, max_stamina):
		if max_stamina > 0.0:
			stamina = clampf(stamina / max_stamina * new_st, 0.0, new_st)
		max_stamina = new_st
		changed = true
	if not is_equal_approx(new_bat, max_battery):
		if max_battery > 0.0:
			flashlight_battery = clampf(flashlight_battery / max_battery * new_bat, 0.0, new_bat)
		max_battery = new_bat
		changed = true
	if changed:
		_apply_light_range()
		_apply_local_light()
		stats_changed.emit()
		_report_now()


# ===========================================================================
# Frame updates
# ===========================================================================

func _process(delta: float) -> void:
	if not _built or not is_local_player:
		return
	if alive:
		if spectating or _spectate_camera != null:
			_exit_spectate()
		_update_head_and_camera(delta)
	else:
		_update_spectate(delta)
	_update_hallucination(delta)
	_stats_poll_timer += delta
	if _stats_poll_timer >= 0.3:
		_stats_poll_timer = 0.0
		_refresh_max_stats()
	_update_radio()
	_update_scene_ready_ping(delta)
	if alive and not _is_ui_blocked() and not boot_active:
		_handle_action_input()
	_sync_local_chest_light(delta)
	_update_viewmodel(delta)


func _physics_process(delta: float) -> void:
	if not _built:
		return
	if _dismember_root != null:
		_update_dismember_debris(delta)
	if is_local_player:
		_stun_clock += delta
		_stun_cooldown = maxf(0.0, _stun_cooldown - delta)
		if not _stun_lockout.is_empty():
			for key in _stun_lockout.keys():
				if float(_stun_lockout[key]) <= _stun_clock:
					_stun_lockout.erase(key)
		motion_sensor_time = maxf(0.0, motion_sensor_time - delta)
		_update_walkie(delta)
		if boot_active and alive:
			# Boot stand-up (intro cutscene): movement / jump / gravity input, interaction and
			# footsteps are locked; the body stays planted while the camera rises.
			velocity = Vector3.ZERO
			_interact_target = null
			_set_prompt("")
			_update_stamina(delta)
		elif alive:
			_update_stamina(delta)
			_update_movement(delta)
			_update_flashlight_battery(delta)
			_update_footsteps(delta)
			_update_interact_ray()
		else:
			velocity = Vector3.ZERO
			_interact_target = null
			_set_prompt("")
		_report_timer += delta
		if _report_timer >= REPORT_INTERVAL:
			_report_timer = 0.0
			_report_now()
		if _net_online():
			_state_send_timer += delta
			if _state_send_timer >= STATE_SEND_INTERVAL:
				_state_send_timer = 0.0
				_send_local_state()
		_update_local_audio(delta)
	else:
		_update_remote_proxy(delta)


func _handle_action_input() -> void:
	if boot_active:
		return
	# Hotbar 1-4
	var slot_actions: Array[String] = ["slot_1", "slot_2", "slot_3", "slot_4"]
	for i in slot_actions.size():
		if InputMap.has_action(slot_actions[i]) and Input.is_action_just_pressed(slot_actions[i]):
			select_hotbar_slot(i)
	# Flashlight toggle (F)
	if Input.is_action_just_pressed("flashlight"):
		_toggle_flashlight()
	# Use selected item (Left Click / use_item). Skip the click that only captured the mouse.
	if Input.is_action_just_pressed("use_item"):
		if _capture_frame != Engine.get_process_frames():
			use_selected_item()
	# Interact (E)
	if Input.is_action_just_pressed("interact"):
		_try_interact()
	# Drop (G)
	if Input.is_action_just_pressed("drop_item"):
		request_drop_selected()


func _unhandled_input(event: InputEvent) -> void:
	if not _built or not is_local_player:
		return
	if not alive:
		_handle_dead_input(event)
		return
	if event is InputEventMouseMotion:
		if _is_ui_blocked():
			return
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		var mm: InputEventMouseMotion = event
		apply_look_delta(mm.relative)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if _is_ui_blocked():
				return
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				_capture_frame = Engine.get_process_frames()
				get_viewport().set_input_as_handled()


## Dead-player input: orbit/cycle the spectator camera, or re-capture the mouse for look.
func _handle_dead_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if not spectating or _is_ui_blocked():
			return
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		apply_spectate_look((event as InputEventMouseMotion).relative)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if not mb.pressed:
			return
		if _is_ui_blocked():
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cycle_spectate_target(-1)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cycle_spectate_target(1)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not _is_ui_blocked():
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				_capture_frame = Engine.get_process_frames()
				get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var key_ev: InputEventKey = event
		if not key_ev.pressed or key_ev.echo or _is_ui_blocked():
			return
		var code: int = key_ev.physical_keycode if key_ev.physical_keycode != 0 else key_ev.keycode
		if code == KEY_A or code == KEY_LEFT:
			cycle_spectate_target(-1)
			get_viewport().set_input_as_handled()
		elif code == KEY_D or code == KEY_RIGHT:
			cycle_spectate_target(1)
			get_viewport().set_input_as_handled()


## Look sensitivity multiplier source (SettingsManager mouse sensitivity, default 1.0).
func _look_sensitivity() -> float:
	if is_inside_tree() and has_node("/root/SettingsManager"):
		var sm: Node = get_node_or_null("/root/SettingsManager")
		if sm != null and sm.has_method("get_mouse_sensitivity"):
			var v: Variant = sm.call("get_mouse_sensitivity")
			if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
				var s: float = float(v)
				if is_finite(s) and s > 0.0:
					return MOUSE_SENSITIVITY * clampf(s, 0.1, 5.0)
	return MOUSE_SENSITIVITY


## Applies a mouse-look delta (pixels). Public so tests/tools can drive look without OS mouse capture.
func apply_look_delta(relative: Vector2) -> void:
	if not is_local_player:
		return
	if boot_active:
		return   # look is locked during the boot stand-up
	var sens: float = _look_sensitivity()
	_yaw = wrapf(_yaw - relative.x * sens, -PI, PI)
	_pitch = clampf(_pitch - relative.y * sens, -PITCH_LIMIT, PITCH_LIMIT)
	rotation.y = _yaw
	if head != null and is_instance_valid(head):
		head.rotation.x = _pitch
	# Viewmodel look lag (decays back to zero in _update_viewmodel).
	_vm_look_lag += relative
	_vm_look_lag.x = clampf(_vm_look_lag.x, -260.0, 260.0)
	_vm_look_lag.y = clampf(_vm_look_lag.y, -260.0, 260.0)


## Applies a spectator orbit delta (pixels). Public for tests / automation.
func apply_spectate_look(relative: Vector2) -> void:
	if not is_local_player or alive:
		return
	var sens: float = _look_sensitivity()
	_spectate_yaw = wrapf(_spectate_yaw - relative.x * sens, -PI, PI)
	_spectate_pitch = clampf(_spectate_pitch - relative.y * sens, SPECTATE_PITCH_MIN, SPECTATE_PITCH_MAX)


func _update_head_and_camera(delta: float) -> void:
	if head == null or not is_instance_valid(head):
		return
	if boot_active and is_local_player:
		_update_boot_camera(delta)
		return
	var target_eye: float = CROUCH_EYE_HEIGHT if crouched else STAND_EYE_HEIGHT
	# Smooth eye-height glide (crouch down / stand up): the local FP body blend is synced to this
	# same eye progress right after, so the visible body drops/rises with the camera (no clipping).
	head.position.y = lerpf(head.position.y, target_eye, clampf(delta * 14.0, 0.0, 1.0))
	if absf(head.position.y - target_eye) < 0.0004:
		head.position.y = target_eye
	head.rotation.x = _pitch
	_sync_avatar_fp_crouch()


## Camera crouch progress 0..1 derived from the actual eye height: 0 = standing eye height,
## 1 = fully crouched eye height.
func _fp_eye_progress() -> float:
	if head == null or not is_instance_valid(head):
		return 1.0 if crouched else 0.0
	var span: float = STAND_EYE_HEIGHT - CROUCH_EYE_HEIGHT
	if span <= 0.0001:
		return 0.0
	return clampf((STAND_EYE_HEIGHT - head.position.y) / span, 0.0, 1.0)


## Keeps the local first-person body's crouch blend locked to the camera eye height (smooth
## crouch-down / stand-up: body and camera move together, camera never passes through the body).
func _sync_avatar_fp_crouch() -> void:
	if not is_local_player or avatar == null or not is_instance_valid(avatar):
		return
	if avatar.has_method("set_fp_crouch_blend"):
		avatar.call("set_fp_crouch_blend", _fp_eye_progress())


# ===========================================================================
# Intro cutscene: boot stand-up (local player only)
# ===========================================================================

## Intro-cutscene hook (local player only; a safe no-op for remote proxies and dead players).
## Starts the robot "boot stand-up": the eye/camera starts low near the floor (BOOT_EYE_START)
## with a slight upward look + rolled-offline tilt and rises smoothly to standing eye height
## (STAND_EYE_HEIGHT = 1.68 m relative) over `duration` seconds, plus a short settle
## (BOOT_SETTLE_TIME). While booting: movement / jump / gravity input, look, hotbar switching,
## flashlight F, item use / drop, interact and PTT/radio are locked, the interaction prompt is
## suppressed, velocity is zeroed, the viewmodel hand/item is hidden (viewmodel_active false +
## hand hidden) and the robot's first-person body stays visible. Normal control, viewmodel and
## lamp logic resume automatically at completion. Calling it again restarts cleanly; death,
## scene exit or `end_boot_standup()` restore everything immediately.
func begin_boot_standup(duration: float = 3.2) -> void:
	if not _built or not is_local_player or not alive:
		return
	if crouched:
		_set_crouched(false)   # force stand for the boot (crouch is ignored while booting)
	sprinting = false
	velocity = Vector3.ZERO
	# Boot stand-up: the robot settles to idle (no leftover gait / lean from before the cutscene).
	if avatar != null and is_instance_valid(avatar) and avatar.has_method("reset_locomotion"):
		avatar.call("reset_locomotion", false)
	_interact_target = null
	_set_prompt("")
	boot_active = true
	_boot_t = 0.0
	_boot_settle = 0.0
	var d: float = BOOT_DEFAULT_DURATION
	if is_finite(duration) and duration > 0.0:
		d = duration
	_boot_dur = clampf(d, 0.2, 30.0)
	# Start on the floor with the slight "systems offline" tilt, hand hidden. FP body stays in the
	# standing pose while the boot camera rises from the floor (blend reset to 0).
	if head != null and is_instance_valid(head):
		head.position.y = BOOT_EYE_START
		head.rotation.x = _pitch + BOOT_PITCH_START
		head.rotation.z = BOOT_ROLL_START
	if is_local_player and avatar != null and is_instance_valid(avatar) and avatar.has_method("set_fp_crouch_blend"):
		avatar.call("set_fp_crouch_blend", 0.0)
	radio_active = false
	_apply_boot_viewmodel_lock()
	stats_changed.emit()


## Ends the boot stand-up immediately (cutscene skip / abort): controls, eye height / pitch /
## roll and the viewmodel return to normal at once. No-op when not booting.
func end_boot_standup() -> void:
	if not boot_active and _boot_settle <= 0.0:
		return
	_finish_boot_standup()


## True while the local player is playing (or settling from) the boot stand-up sequence.
func is_boot_sequence_active() -> bool:
	return boot_active


## Rise progress 0..1 of the boot stand-up (1.0 during the settle); 0.0 when not booting.
func get_boot_progress() -> float:
	if not boot_active:
		return 0.0
	return clampf(_boot_t / maxf(0.05, _boot_dur), 0.0, 1.0)


func _apply_boot_viewmodel_lock() -> void:
	if viewmodel_root != null and is_instance_valid(viewmodel_root):
		viewmodel_root.visible = false
	if avatar != null and is_instance_valid(avatar):
		avatar.set_viewmodel_active(false)


func _update_boot_camera(delta: float) -> void:
	if head == null or not is_instance_valid(head):
		return
	_boot_t += delta
	var raw: float = clampf(_boot_t / maxf(0.05, _boot_dur), 0.0, 1.0)
	# Ease-out cubic rise from the floor to standing eye height.
	var rise: float = 1.0 - pow(1.0 - raw, 3.0)
	# Servo sway + faint mechanical stutter, fading out in the top part of the rise.
	var env: float = 1.0 - smoothstep(BOOT_SWAY_FADE_START, 1.0, raw)
	var sway_yaw: float = sin(_boot_t * BOOT_SWAY_FREQ) * BOOT_SWAY_YAW * env
	var sway_pitch: float = sin(_boot_t * BOOT_SWAY_FREQ * 1.7 + 0.8) * BOOT_SWAY_PITCH * env
	var stutter: float = absf(sin(_boot_t * BOOT_STUTTER_FREQ)) * BOOT_STUTTER_AMP * env
	var eye_y: float = lerpf(BOOT_EYE_START, STAND_EYE_HEIGHT, rise) - stutter
	var pitch_off: float = BOOT_PITCH_START * (1.0 - rise) + sway_pitch
	var roll_off: float = BOOT_ROLL_START * (1.0 - rise)
	head.position.y = clampf(eye_y, 0.05, STAND_EYE_HEIGHT)
	head.position.x = sway_yaw * 0.08
	head.rotation.x = _pitch + pitch_off
	head.rotation.z = roll_off
	head.rotation.y = sway_yaw
	if raw >= 1.0:
		# Rise finished: settle at the exact standing pose for BOOT_SETTLE_TIME, then release.
		head.position.y = STAND_EYE_HEIGHT
		head.position.x = 0.0
		head.rotation.x = _pitch
		head.rotation.z = 0.0
		head.rotation.y = 0.0
		_boot_settle += delta
		if _boot_settle >= BOOT_SETTLE_TIME:
			_finish_boot_standup()


## Restores the normal camera / eye pose and viewmodel immediately and clears the boot flag.
func _finish_boot_standup() -> void:
	boot_active = false
	_boot_t = 0.0
	_boot_settle = 0.0
	if head != null and is_instance_valid(head):
		head.position.x = 0.0
		head.position.y = CROUCH_EYE_HEIGHT if crouched else STAND_EYE_HEIGHT
		head.rotation = Vector3(_pitch, 0.0, 0.0)
	_sync_avatar_fp_crouch()
	if is_local_player:
		if viewmodel_root != null and is_instance_valid(viewmodel_root):
			# Re-evaluate visibility right away (alive + item selected -> hand shows again).
			_update_viewmodel(0.0)
		_snap_light_aim()
		_sync_local_chest_light()
	if avatar != null and is_instance_valid(avatar) and avatar.has_method("reset_locomotion"):
		avatar.call("reset_locomotion", true)


# ===========================================================================
# Movement / stamina / crouch
# ===========================================================================

func _update_stamina(delta: float) -> void:
	if sprinting:
		return
	if _stamina_regen_delay > 0.0:
		_stamina_regen_delay = maxf(0.0, _stamina_regen_delay - delta)
		return
	if stamina < max_stamina:
		var regen: float = STAMINA_REGEN * maxf(0.1, _stamina_regen_mult())
		stamina = minf(max_stamina, stamina + regen * delta)


func _update_movement(delta: float) -> void:
	var blocked: bool = _is_ui_blocked()
	var ix := 0.0
	var iy := 0.0
	if not blocked:
		ix = Input.get_axis("move_left", "move_right")
		iy = Input.get_axis("move_forward", "move_back")
		var want_crouch: bool = Input.is_action_pressed("crouch")
		if want_crouch and not crouched:
			_set_crouched(true)
		elif not want_crouch and crouched and _can_stand():
			_set_crouched(false)
	var input_vec := Vector2(ix, iy)
	if input_vec.length() > 1.0:
		input_vec = input_vec.normalized()
	var moving: bool = input_vec.length() > 0.05

	var sprint_held: bool = Input.is_action_pressed("sprint")
	if _sprint_exhausted:
		# Fully drained: wait for a 20% stamina buffer (or releasing Sprint) before sprinting again.
		if stamina >= max_stamina * 0.2 or not sprint_held:
			_sprint_exhausted = false
	var want_sprint: bool = (not blocked) and sprint_held and moving and (not crouched) and stamina > STAMINA_SPRINT_MIN and not _sprint_exhausted
	if want_sprint:
		stamina = maxf(0.0, stamina - STAMINA_DRAIN * delta)
		_stamina_regen_delay = STAMINA_REGEN_DELAY
		if stamina <= 0.0:
			_sprint_exhausted = true
	var now_sprinting: bool = want_sprint and stamina > 0.0 and not _sprint_exhausted
	if now_sprinting != sprinting:
		sprinting = now_sprinting
		stats_changed.emit()
		if now_sprinting and _audio != null and is_instance_valid(_audio) and alive and not boot_active:
			# Sparse servo gear-shift when breaking into a sprint.
			_audio.play_gear_shift("sprint")
	else:
		sprinting = now_sprinting

	var speed: float = WALK_SPEED
	if sprinting:
		speed = SPRINT_SPEED
	elif crouched:
		speed = CROUCH_SPEED
	var yaw_basis := Basis(Vector3.UP, _yaw)
	var move_dir: Vector3 = yaw_basis.x * input_vec.x + yaw_basis.z * input_vec.y
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	var target_h: Vector3 = move_dir * speed
	var accel: float = GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	velocity.x = move_toward(velocity.x, target_h.x, accel * delta)
	velocity.z = move_toward(velocity.z, target_h.z, accel * delta)
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()


func _update_footsteps(delta: float) -> void:
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if sprinting and is_on_floor() and horiz_speed > 0.8:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = SPRINT_FOOTSTEP_INTERVAL
			if has_node("/root/VoiceService") and VoiceService.has_method("report_noise"):
				VoiceService.report_noise(SPRINT_FOOTSTEP_LOUDNESS, global_position, "footstep")
	else:
		_step_timer = 0.0


func is_crouched() -> bool:
	return crouched


func _set_crouched(value: bool) -> void:
	if crouched == value:
		return
	crouched = value
	if is_local_player:
		_apply_crouch_geometry()
		if _audio != null and is_instance_valid(_audio) and alive and not boot_active:
			# Sparse servo gear-shift on stance change.
			_audio.play_gear_shift("crouch_in" if crouched else "crouch_out")
	elif avatar != null and is_instance_valid(avatar):
		avatar.set_crouched(crouched)
	stats_changed.emit()


func _apply_crouch_geometry(snap_eye: bool = false) -> void:
	if _capsule != null:
		_capsule.height = CROUCH_HEIGHT if crouched else STAND_HEIGHT
	if _shape_node != null:
		_shape_node.position.y = _capsule.height * 0.5 if _capsule != null else (CROUCH_HEIGHT if crouched else STAND_HEIGHT) * 0.5
	if head != null and is_instance_valid(head):
		# Toggling crouch glides the eye height in `_update_head_and_camera` (body blend follows);
		# spawn / restore / boot-finish pass snap_eye = true to reset the camera immediately.
		if snap_eye or not is_inside_tree():
			head.position.y = CROUCH_EYE_HEIGHT if crouched else STAND_EYE_HEIGHT
	# Local first-person body follows the crouch (avatar state + blended FP pose synchronized to
	# the current camera eye progress so the body never snaps up/down through the camera).
	if avatar != null and is_instance_valid(avatar):
		avatar.set_crouched(crouched)
		if is_local_player:
			_sync_avatar_fp_crouch()


## True when there is room to stand up (no world/door geometry above the crouched capsule).
func _can_stand() -> bool:
	if not is_inside_tree():
		return true
	var world: World3D = get_world_3d()
	if world == null:
		return true
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return true
	var test := CapsuleShape3D.new()
	test.radius = CAPSULE_RADIUS - 0.02
	test.height = STAND_HEIGHT - 0.06
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = test
	params.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, STAND_HEIGHT * 0.5 + 0.03, 0.0))
	params.collision_mask = GameConfig.COLLISION_WORLD | GameConfig.COLLISION_DOOR
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.exclude = [get_rid()]
	var hits: Array[Dictionary] = space.intersect_shape(params, 1)
	return hits.is_empty()


# ===========================================================================
# Flashlight / battery
# ===========================================================================

## Toggles the chest-mounted lamp - the sole personal light (Expansion M1 removed the handheld
## Flashlight item). F (InputMap action `flashlight`) is the only toggle; it works regardless of
## the selected hotbar slot while alive and not UI-blocked.
func _toggle_flashlight() -> void:
	if not is_local_player or not alive or boot_active:
		return   # F is locked during the boot stand-up
	if not flashlight_on:
		if flashlight_battery <= 0.0:
			if _audio != null and is_instance_valid(_audio):
				_audio.play_lamp_flicker()   # dead-cell click feedback (rate-limited)
			_notify("Flashlight battery is dead. Use a battery pack.")
			return
		flashlight_on = true
		if _audio != null and is_instance_valid(_audio):
			_audio.play_cue("chest_lamp_on")
	else:
		flashlight_on = false
		if _audio != null and is_instance_valid(_audio):
			_audio.play_cue("chest_lamp_off")
	_apply_local_light()
	stats_changed.emit()


## Deterministic battery -> lamp power curve (0..1). Non-finite / <= 0 -> 0, >= 1 -> 1;
## monotonic increasing in between: pow(clamped_ratio, LAMP_POWER_EXPONENT).
static func lamp_power_for_ratio(ratio: float) -> float:
	if not is_finite(ratio):
		return 0.0
	var r: float = clampf(ratio, 0.0, 1.0)
	if r <= 0.0:
		return 0.0
	if r >= 1.0:
		return 1.0
	return pow(r, LAMP_POWER_EXPONENT)


## Current battery-driven lamp power (0..1) for this player's chest-lamp battery ratio.
func get_lamp_power() -> float:
	return lamp_power_for_ratio(get_battery_ratio())


## Applies the local chest-lamp state + battery power in one place: `flashlight` (chest-origin
## SpotLight3D with the smoothed aim, energy = SPOT_ENERGY * power, hidden/0 when off or empty),
## the avatar's chest-lamp lens emissive + FP lens dome and the additive beam cone (strength =
## power). Gameplay light range (`get_light_range()`) is kept unchanged for detection / upgrades.
func _apply_local_light() -> void:
	_apply_local_lamp_visuals()


func _apply_light_range() -> void:
	_apply_local_lamp_visuals()


func _apply_local_lamp_visuals() -> void:
	var ratio: float = get_battery_ratio()
	var power: float = lamp_power_for_ratio(ratio)
	var on: bool = flashlight_on and alive and flashlight_battery > 0.0
	if avatar != null and is_instance_valid(avatar):
		avatar.set_lamp_power(power)
		avatar.set_flashlight(on, get_light_range())
	if flashlight != null and is_instance_valid(flashlight):
		flashlight.spot_range = get_light_range()
		flashlight.light_energy = (SPOT_ENERGY * power) if on else 0.0
		flashlight.visible = on
	_lamp_applied_power = power
	_sync_local_lamp_cone()


## Local chest-lamp cone: additive beam volume under the camera-aimed chest light, on render
## layer 2 (with the FP body), no shadows. Hidden with the lamp / at 0 battery, brightness scales
## with the lamp power (ArtFx energy shader param / fallback additive alpha), retuned to the
## current light range only when it changes (upgrades).
func _sync_local_lamp_cone() -> void:
	if avatar == null or not is_instance_valid(avatar) or flashlight == null or not is_instance_valid(flashlight):
		return
	if _local_lamp_cone == null or not is_instance_valid(_local_lamp_cone):
		_local_lamp_cone = avatar.get_lamp_cone(flashlight)
		_local_lamp_cone_applied_range = -1.0
		if _local_lamp_cone == null:
			return
		_set_cone_render_layer(_local_lamp_cone, VM_RENDER_LAYER)
		_local_lamp_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var on: bool = flashlight_on and alive and flashlight_battery > 0.0
	var range_m: float = get_light_range()
	if not is_equal_approx(range_m, _local_lamp_cone_applied_range):
		avatar.update_lamp_cone_range(range_m, _local_lamp_cone)
		_local_lamp_cone_applied_range = range_m
	avatar.set_lamp_cone_enabled(on, _local_lamp_cone)


## Diagnostics snapshot of the local chest-lamp visuals (tests / HUD-free debugging):
## {ratio, power, on, energy, range, cone_alpha, cone_energy, lens_emission, lamp_energy,
##  lens_glow, warm_emission, spot_energy}.
##  - energy: local SpotLight3D light_energy (SPOT_ENERGY * power while on, 0 off/empty)
##  - cone_alpha / cone_energy: normalized beam cone strength 0..1 (1 full, 0 hidden/empty)
##  - lens_emission: avatar active lens emissive energy (1.8 full ArtFx lens / 1.15 FP dome)
##  - lamp_energy: avatar's own chest SpotLight3D energy (remote / Mimic parity path)
func get_lamp_visual_state() -> Dictionary:
	var ratio: float = get_battery_ratio()
	var power: float = lamp_power_for_ratio(ratio)
	var on: bool = is_flashlight_active()
	var energy: float = 0.0
	var range_m: float = get_light_range()
	var cone_energy: float = 0.0
	var lens_emission: float = 0.0
	var lens_glow: float = 0.0
	var warm_emission: float = 0.0
	var lamp_energy: float = 0.0
	if flashlight != null and is_instance_valid(flashlight):
		energy = flashlight.light_energy
		range_m = flashlight.spot_range
	if _local_lamp_cone != null and is_instance_valid(_local_lamp_cone) and _local_lamp_cone.visible:
		cone_energy = avatar._cone_brightness(_local_lamp_cone) if avatar != null and is_instance_valid(avatar) else 0.0
	if avatar != null and is_instance_valid(avatar):
		lens_emission = avatar.get_lamp_lens_emission()
		warm_emission = avatar.get_lamp_warm_emission()
		lamp_energy = avatar.get_lamp_light_energy()
		if avatar._fp_lens_glow_mat != null:
			lens_glow = avatar._fp_lens_glow_mat.emission_energy_multiplier
	return {
		"ratio": ratio,
		"power": power,
		"on": on,
		"energy": energy,
		"range": range_m,
		"cone_alpha": cone_energy,
		"cone_energy": cone_energy,
		"lens_emission": lens_emission,
		"lens_glow": lens_glow,
		"warm_emission": warm_emission,
		"lamp_energy": lamp_energy,
		"spot_energy": SPOT_ENERGY,
	}


func _set_cone_render_layer(node: Node, layer_bit: int) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).layers = layer_bit
	for c in node.get_children():
		_set_cone_render_layer(c, layer_bit)


## Snaps the chest-beam aim exactly onto the camera (spawn / restore / after boot).
func _snap_light_aim() -> void:
	_light_aim_yaw = _yaw
	_light_aim_pitch = clampf(_pitch, LIGHT_AIM_PITCH_MIN, LIGHT_AIM_PITCH_MAX)


## Smoothed + swayed chest-beam aim (deterministic for a given delta and state):
##  - yaw / pitch follow the camera through frame-rate independent exponential damping (the beam
##    lags body turns and look changes); pitch target is clamped to LIGHT_AIM_PITCH_MIN..MAX so
##    looking straight down / up does not point the lamp absurdly into the floor or ceiling;
##  - subtle breathing sway when idle and a walk bob sweep while moving (stronger when sprinting),
##    a small downward bias + slower follow while crouched.
func _update_light_aim(delta: float) -> void:
	var speed: float = Vector2(velocity.x, velocity.z).length()
	var move_amt: float = clampf(speed / SPRINT_SPEED, 0.0, 1.0)
	var rate_mult: float = 1.0
	if crouched:
		rate_mult *= LIGHT_AIM_CROUCH_RATE_MULT
	if sprinting:
		rate_mult *= LIGHT_AIM_SPRINT_RATE_MULT
	if delta > 0.0:
		var ky: float = 1.0 - exp(-LIGHT_AIM_YAW_RATE * rate_mult * delta)
		var kp: float = 1.0 - exp(-LIGHT_AIM_PITCH_RATE * rate_mult * delta)
		var dyaw: float = wrapf(_yaw - _light_aim_yaw, -PI, PI)
		_light_aim_yaw = wrapf(_light_aim_yaw + dyaw * ky, -PI, PI)
		_light_aim_pitch = lerpf(_light_aim_pitch, clampf(_pitch, LIGHT_AIM_PITCH_MIN, LIGHT_AIM_PITCH_MAX), kp)
		_light_sway_t += delta
		_light_bob_phase += delta * (LIGHT_AIM_WALK_BOB_FREQ + 5.0 * move_amt)


## Camera-space yaw offset of the chest beam including sway (radians; add to _yaw for world yaw).
func _light_aim_yaw_offset() -> float:
	var speed: float = Vector2(velocity.x, velocity.z).length()
	var move_amt: float = clampf(speed / SPRINT_SPEED, 0.0, 1.0)
	var bob_mult: float = LIGHT_AIM_SPRINT_BOB_MULT if sprinting else 1.0
	var yaw_sway: float = sin(_light_bob_phase) * LIGHT_AIM_WALK_SWAY_YAW * move_amt * bob_mult
	yaw_sway += sin(_light_sway_t * LIGHT_AIM_IDLE_SWAY_FREQ) * LIGHT_AIM_IDLE_SWAY_YAW * (1.0 - 0.6 * move_amt)
	return wrapf(_light_aim_yaw - _yaw, -PI, PI) + yaw_sway


## Camera-space pitch of the chest beam including sway + crouch bias (radians, clamped).
func _light_aim_pitch_applied() -> float:
	var speed: float = Vector2(velocity.x, velocity.z).length()
	var move_amt: float = clampf(speed / SPRINT_SPEED, 0.0, 1.0)
	var bob_mult: float = LIGHT_AIM_SPRINT_BOB_MULT if sprinting else 1.0
	var pitch_sway: float = cos(_light_bob_phase * 2.0) * LIGHT_AIM_WALK_SWAY_PITCH * move_amt * bob_mult * 0.5
	pitch_sway += sin(_light_sway_t * LIGHT_AIM_IDLE_SWAY_FREQ * 1.4 + 0.7) * LIGHT_AIM_IDLE_SWAY_PITCH * (1.0 - 0.6 * move_amt)
	var p: float = _light_aim_pitch + pitch_sway
	if crouched:
		p += LIGHT_AIM_CROUCH_PITCH_BIAS
	return clampf(p, LIGHT_AIM_PITCH_MIN - 0.05, LIGHT_AIM_PITCH_MAX + 0.05)


## Debug/test snapshot of the chest-beam aim (radians): smoothed target + applied camera-space
## rotation and the world-space yaw.
func get_light_aim() -> Dictionary:
	return {
		"yaw": wrapf(_light_aim_yaw, -PI, PI),
		"pitch": _light_aim_pitch,
		"world_yaw": wrapf(_yaw + _light_aim_yaw_offset(), -PI, PI),
		"pitch_applied": _light_aim_pitch_applied(),
		"yaw_offset": _light_aim_yaw_offset(),
		"pitch_min": LIGHT_AIM_PITCH_MIN,
		"pitch_max": LIGHT_AIM_PITCH_MAX,
	}


## Local chest lamp: origin = live chest-lamp lens (follows crouch + FP body pose); aim = smoothed
## / swayed chest-beam aim (clamped pitch, damped follow, idle/walk sway) in avatar space. The
## additive cone is a child of `flashlight`, so it follows the same origin + aim.
func _sync_local_chest_light(delta: float = 0.0) -> void:
	if flashlight == null or not is_instance_valid(flashlight):
		return
	if avatar == null or not is_instance_valid(avatar):
		return
	if flashlight.get_parent() != avatar:
		return
	_update_light_aim(delta)
	flashlight.position = avatar.get_current_lamp_position()
	flashlight.rotation = Vector3(_light_aim_pitch_applied(), _light_aim_yaw_offset(), 0.0)


## True only when switched on, alive and battery remains. Also reflects the synced
## state on remote proxies (host AI checks clients' flashlights through proxies).
func is_flashlight_active() -> bool:
	return flashlight_on and flashlight_battery > 0.0 and alive


## HUD / network sync helper: health as a 0..1 ratio of the current max health.
func get_health_ratio() -> float:
	return clampf(health / maxf(1.0, max_health), 0.0, 1.0)


## HUD / network sync helper: flashlight charge as a 0..1 ratio of the current max battery
## (so meta Vitality-style / Halide Overcharge upgrades that change max_battery stay consistent).
func get_battery_ratio() -> float:
	return clampf(flashlight_battery / maxf(1.0, max_battery), 0.0, 1.0)


func _update_flashlight_battery(delta: float) -> void:
	if not is_local_player:
		return
	if not flashlight_on:
		return
	if flashlight_battery <= 0.0:
		flashlight_on = false
		if _audio != null and is_instance_valid(_audio):
			_audio.play_cue("chest_lamp_off")
		_apply_local_light()
		stats_changed.emit()
		_report_now()
		return
	flashlight_battery = maxf(0.0, flashlight_battery - BATTERY_DRAIN_PER_SEC * delta)
	var ratio: float = get_battery_ratio()
	if ratio <= LOW_BATTERY_FRACTION and not _low_battery_warned:
		_low_battery_warned = true
		_notify("Flashlight battery low.")
		_report_now()
	elif ratio > LOW_BATTERY_FRACTION + 0.1:
		_low_battery_warned = false
	if ratio <= LAMP_FLICKER_RATIO and _audio != null and is_instance_valid(_audio):
		# Sparse, rate-limited lamp flicker while the cell is nearly dead.
		_audio.play_lamp_flicker()
	if flashlight_battery <= 0.0:
		flashlight_battery = 0.0
		flashlight_on = false
		if _audio != null and is_instance_valid(_audio):
			_audio.play_cue("chest_lamp_off")
		_apply_local_light()
		stats_changed.emit()
		_report_now()
		_notify("Flashlight battery depleted.")
		return
	# Battery-driven dimming: re-apply the lamp visuals whenever the power curve moved enough
	# (light_energy / cone strength / lens emissive dim smoothly as the battery drains).
	var power: float = lamp_power_for_ratio(ratio)
	if absf(power - _lamp_applied_power) >= LAMP_POWER_APPLY_EPS:
		_apply_local_lamp_visuals()


# ===========================================================================
# Hotbar / item use
# ===========================================================================

## Switches the selected hotbar slot (input 1-4 / tests). Plays one cue on a real change:
## item_swap between two different non-empty items, item_equip from an empty slot to a
## non-empty one; nothing when the target is empty (or the same item).
func select_hotbar_slot(index: int) -> bool:
	if index < 0 or index >= InventoryComponent.SLOT_COUNT or index == selected_slot:
		return false
	var old_id: String = ""
	var new_id: String = ""
	if inventory != null:
		old_id = str(inventory.get_slot(selected_slot).get("id", ""))
		new_id = str(inventory.get_slot(index).get("id", ""))
	selected_slot = index
	stats_changed.emit()
	if _audio != null and is_instance_valid(_audio) and is_local_player and alive and not boot_active and new_id != "":
		if old_id != "" and old_id != new_id:
			_audio.play_cue("item_swap")
		elif old_id == "":
			_audio.play_cue("item_equip")
	return true


func _on_inventory_changed() -> void:
	stats_changed.emit()
	_report_now()


func _on_inventory_slot_changed(index: int, item: Dictionary) -> void:
	stats_changed.emit()
	_track_audio_slot_change(index, item)


func _slot_audio_sig(entry: Dictionary) -> Dictionary:
	if entry.is_empty():
		return {"id": "", "count": 0}
	return {"id": str(entry.get("id", "")), "count": int(entry.get("count", 0))}


## Re-reads the whole hotbar snapshot without emitting consumption cues (restore / init / grant).
func _sync_audio_slot_snapshot() -> void:
	_audio_slots.clear()
	if inventory == null:
		return
	for i in InventoryComponent.SLOT_COUNT:
		_audio_slots.append(_slot_audio_sig(inventory.get_slot(i)))


## Detects keycard / power-cell consumption from hotbar slot decreases (Level's facility consumes
## them directly) and emits the matching single cue on the local player only.
func _track_audio_slot_change(index: int, item: Dictionary) -> void:
	if index < 0 or index >= InventoryComponent.SLOT_COUNT:
		return
	while _audio_slots.size() <= index:
		_audio_slots.append({"id": "", "count": 0})
	var prev: Dictionary = _audio_slots[index]
	var cur: Dictionary = _slot_audio_sig(item)
	_audio_slots[index] = cur
	if _audio == null or not is_instance_valid(_audio) or _audio_suppress_slots > 0:
		return
	var pid: String = str(prev.get("id", ""))
	var pc: int = int(prev.get("count", 0))
	var nid: String = str(cur.get("id", ""))
	var nc: int = int(cur.get("count", 0))
	if pid == "" or pc <= 0 or nc >= pc or not (nid == pid or nc == 0):
		return
	if pid == "keycard":
		_audio_keycard_swiped = true
		_audio.play_cue("keycard_swipe")
	elif pid == "power_cell":
		_audio.play_cue("power_cell_insert")


# ===========================================================================
# Gameplay audio (local player only) - central helper: scripts/player/player_audio.gd
# ===========================================================================

## Local-only audio helper (null on remote proxies).
func get_audio_helper() -> Node:
	return _audio


## Compact audio diagnostics for tests / debugging.
func get_audio_state() -> Dictionary:
	if _audio == null or not is_instance_valid(_audio):
		return {"present": false, "cues": [], "counts": {}}
	var st: Dictionary = _audio.get_state()
	st["present"] = true
	st["cues"] = _audio.get_cue_ids()
	st["counts"] = _audio.get_counts()
	st["surface"] = _footstep_surface()
	return st


## Plays one local one-shot cue through the helper (used by external local-confirmation hooks,
## e.g. WorldItem pickup). No-op on remote proxies / dead players / missing helper.
func play_audio_cue(id: String, volume_db: float = NAN, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	if not is_local_player or _audio == null or not is_instance_valid(_audio):
		return null
	return _audio.play_cue(id, volume_db, pitch_scale)


## Tests: force the footstep surface ("concrete" / "metal" / "water"); empty string restores
## auto-detect from the current scene / facility surface query.
func set_audio_surface_override(surface: String) -> void:
	var s: String = surface.strip_edges().to_lower()
	_audio_surface_override = s if s in AUDIO_SURFACES else ""


## Queries the facility's ground surface at `world_pos` (Level's `get_surface_at(world_pos) ->
## "metal" | "water" | "concrete"` on the facility scene root / `facility_map` group /
## GameSession.current_scene_root). The source node is cached lightly and re-resolved when it
## leaves the tree; returns "" when no provider exists / the answer is unknown.
func _facility_surface_at(world_pos: Vector3) -> String:
	if not is_inside_tree():
		return ""
	var src: Node = null
	if _audio_surface_source != null and is_instance_valid(_audio_surface_source) and _audio_surface_source.is_inside_tree() and _audio_surface_source.has_method("get_surface_at"):
		src = _audio_surface_source
	else:
		_audio_surface_source = null
		var cs: Node = get_tree().current_scene
		if cs != null and is_instance_valid(cs) and cs.has_method("get_surface_at"):
			src = cs
		if src == null:
			var g: Node = get_tree().get_first_node_in_group("facility_map")
			if g != null and is_instance_valid(g) and g.has_method("get_surface_at"):
				src = g
		if src == null and has_node("/root/GameSession"):
			var gsr: Variant = GameSession.get("current_scene_root")
			if gsr is Node and is_instance_valid(gsr as Node) and (gsr as Node).has_method("get_surface_at"):
				src = gsr as Node
		if src != null:
			_audio_surface_source = src
	if src == null:
		return ""
	var raw: Variant = src.call("get_surface_at", world_pos)
	if raw == null:
		return ""
	var s: String = str(raw).strip_edges().to_lower()
	if s == "metal" or s == "water" or s == "concrete":
		return s
	return ""


## Footstep surface at the player's current position (evaluated per footstep so moving from
## concrete onto a drain grate / puddle changes the next step):
##  - Hub / Airlock decks -> "metal";
##  - Facility (GameSession.scene_id == "facility", or any scene exposing get_surface_at)
##    -> facility query at the player's world position; absent/unknown falls back to "concrete";
##  - other scenes -> existing fallback (scene name containing hub/airlock -> metal, else concrete).
func _footstep_surface() -> String:
	if _audio_surface_override != "":
		return _audio_surface_override
	var sid: String = ""
	if is_inside_tree() and has_node("/root/GameSession"):
		sid = str(GameSession.get("scene_id"))
	if sid == "hub" or sid == "airlock":
		return "metal"
	if sid == "facility" or sid == "" or sid == "main_menu":
		var surf: String = _facility_surface_at(global_position)
		if surf != "":
			return surf
		if sid == "facility":
			return "concrete"
	if is_inside_tree():
		var cs2: Node = get_tree().current_scene
		if cs2 != null:
			var nm: String = cs2.name.to_lower()
			if nm.find("hub") >= 0 or nm.find("airlock") >= 0:
				return "metal"
	return "concrete"


## Footstep sound mode for the local player, from controller state with the avatar gait as fallback.
func _footstep_audio_mode() -> String:
	if crouched:
		return "crouch"
	if sprinting:
		return "sprint"
	if avatar != null and is_instance_valid(avatar):
		var st: Dictionary = avatar.get_locomotion_state()
		if bool(st.get("crouched", false)) or float(st.get("crouch", 0.0)) >= 0.5:
			return "crouch"
		if bool(st.get("sprinting", false)):
			return "sprint"
	return "walk"


## Per-physics-tick local audio update: drains avatar gait foot-plant events -> one footstep each,
## motion sensor pings, and the quiet servo loop (stops on idle / death / boot).
func _update_local_audio(delta: float) -> void:
	if _audio == null or not is_instance_valid(_audio):
		return
	var can_play: bool = is_local_player and alive and not boot_active
	# --- Footsteps: one cue per foot-plant event raised by the local avatar's grounded gait ---
	var step_events: int = 0
	if avatar != null and is_instance_valid(avatar):
		step_events = int(avatar.get_and_clear_step_events())
	if not can_play:
		step_events = 0   # drained + discarded while dead / booting
	if step_events > 0:
		var mode: String = _footstep_audio_mode()
		var surface: String = _footstep_surface()
		for _i in step_events:
			_audio.play_footstep(mode, surface)
	# --- Motion sensor scan pings (rate-limited by the 2 s cadence while active) ---
	if can_play and motion_sensor_time > 0.0:
		_sensor_ping_timer -= delta
		if _sensor_ping_timer <= 0.0:
			_sensor_ping_timer = SENSOR_PING_INTERVAL
			_audio.play_cue("motion_sensor_ping")
	else:
		_sensor_ping_timer = 0.0
	# --- Quiet servo bed while the local gait is actually moving ---
	var servo_on: bool = false
	var speed_ratio: float = 0.0
	if can_play and avatar != null and is_instance_valid(avatar):
		var loco: Dictionary = avatar.get_locomotion_state()
		var spd: float = float(loco.get("speed", 0.0))
		if bool(loco.get("moving", false)) and spd >= 0.08:
			servo_on = true
			speed_ratio = clampf(spd / SPRINT_SPEED, 0.0, 1.0)
	_audio.set_servo(servo_on, speed_ratio)


## Uses the currently selected hotbar slot (Left Click / use_item).
func use_selected_item() -> void:
	if not is_local_player or not alive or _is_ui_blocked() or boot_active:
		return
	if inventory == null:
		return
	var entry: Dictionary = inventory.get_slot(selected_slot)
	if entry.is_empty():
		return
	var item_id := str(entry.get("id", ""))
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return
	var kind := str(meta.get("use_kind", ""))
	match kind:
		"battery":
			_use_battery_pack()
		"stun":
			if _stun_cooldown > 0.0:
				return
			request_stun_attack()
		"motion_sensor":
			_use_motion_sensor()
		"none_walkie":
			# Left Click on the selected Walkie-Talkie switches its power ON/OFF (switch-press flick).
			if has_walkie():
				_play_viewmodel_use("walkie_use", VM_ANIM_WALKIE, false)
			toggle_walkie_power()
		"none_power_cell":
			_notify("Power Cells are inserted at the Airlock Elevator.")
			_play_viewmodel_use("present", VM_ANIM_PRESENT, false)
		"none_keycard":
			_notify("Keycards open Supply Caches.")
			_play_viewmodel_use("present", VM_ANIM_PRESENT, false)
		_:
			return


func _use_battery_pack() -> void:
	var fl_full: bool = flashlight_battery >= max_battery - 0.5
	var has_w: bool = has_walkie()
	var w_needs: bool = has_w and walkie_charge < WALKIE_MAX_CHARGE - 0.5
	if fl_full and not w_needs:
		if has_w:
			_notify("Flashlight and Walkie-Talkie batteries are already full.")
		else:
			_notify("Flashlight battery is already full.")
		return
	if inventory == null:
		return
	if inventory.get_slot(selected_slot).is_empty():
		return
	# Raise / twist the pack at the chest; the consumed item exits as a short ghost viewmodel.
	_play_viewmodel_use("battery_use", VM_ANIM_BATTERY, true)
	var removed: Dictionary = inventory.remove_from_slot(selected_slot, 1)
	if removed.is_empty():
		return
	if _audio != null and is_instance_valid(_audio):
		_audio.play_cue("battery_pack_use")
	flashlight_battery = minf(max_battery, flashlight_battery + max_battery * BATTERY_RESTORE_PCT)
	if flashlight_battery / maxf(1.0, max_battery) > LOW_BATTERY_FRACTION + 0.1:
		_low_battery_warned = false
	if has_w:
		# A carried Walkie-Talkie also gets +25 charge. It stays off if it was off/dead until
		# switched ON again; a running walkie keeps running.
		walkie_charge = minf(WALKIE_MAX_CHARGE, walkie_charge + BATTERY_PACK_WALKIE_RESTORE)
		if walkie_charge <= 0.0:
			walkie_on = false
		_apply_local_light()
		_notify("Battery pack used: flashlight battery +60%%, Walkie-Talkie +%d%% charge." % int(BATTERY_PACK_WALKIE_RESTORE))
		_report_walkie_state()
	else:
		_apply_local_light()
		_notify("Battery pack used: flashlight battery +60%.")
	stats_changed.emit()
	_report_now()


func _use_motion_sensor() -> void:
	if inventory == null:
		return
	if inventory.get_slot(selected_slot).is_empty():
		return
	# Raise + thumb-press arm motion; the consumed sensor exits as a short ghost viewmodel.
	_play_viewmodel_use("motion_sensor_use", VM_ANIM_SENSOR, true)
	var removed: Dictionary = inventory.remove_from_slot(selected_slot, 1)
	if removed.is_empty():
		return
	motion_sensor_time = MOTION_SENSOR_TIME
	_sensor_ping_timer = SENSOR_PING_INTERVAL
	if _audio != null and is_instance_valid(_audio):
		_audio.play_cue("motion_sensor_arm")
	_notify("Motion sensor active: tracking enemy movement for 25s.")
	stats_changed.emit()


## Local use of the stun baton: stuns the nearest enemy in a 2.4 m forward cone
## (dot > 0.25) for 5 s. 1.0 s cooldown between swings.
func request_stun_attack() -> void:
	if not is_local_player or not alive or boot_active:
		return
	if _stun_cooldown > 0.0:
		return
	_stun_cooldown = STUN_COOLDOWN
	# Wind-up + fast diagonal swing of the baton in hand (cosmetic; the hit is resolved below).
	if _selected_item_id() == "stun_baton":
		_play_viewmodel_use("stun_swing", VM_ANIM_STUN, false)
	if _audio != null and is_instance_valid(_audio):
		_audio.play_cue("stun_swing")   # every valid swing (cooldown-gated above)
	var look_dir: Vector3 = get_look_direction()
	var fwd := Vector3(look_dir.x, 0.0, look_dir.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(0.0, 0.0, -1.0)
	fwd = fwd.normalized()
	var best: Node3D = null
	var best_dist := INF
	var blocked_target: Node3D = null    # nearest in-cone enemy still inside its stun lockout
	if is_inside_tree():
		var candidates: Array[Node] = get_tree().get_nodes_in_group("enemies")
		for node in candidates:
			if node == null or not is_instance_valid(node) or not (node is Node3D):
				continue
			var enemy: Node3D = node as Node3D
			var to: Vector3 = enemy.global_position - global_position
			var dist: float = to.length()
			if dist > STUN_REACH:
				continue
			var flat := Vector3(to.x, 0.0, to.z)
			var flat_len: float = flat.length()
			var dot := 1.0
			if flat_len > 0.001:
				dot = fwd.dot(flat / flat_len)
			if dot <= STUN_CONE_DOT:
				continue
			if float(_stun_lockout.get(enemy.get_instance_id(), -1.0)) > _stun_clock:
				# Per-enemy stun resistance: skip targets still inside their lockout window.
				if blocked_target == null or dist < best_dist:
					blocked_target = enemy
				continue
			if dist < best_dist:
				best_dist = dist
				best = enemy
	if best != null:
		_stun_lockout[best.get_instance_id()] = _stun_clock + STUN_LOCKOUT_TIME
		if best.has_method("request_stun"):
			best.call("request_stun", peer_id, global_position, look_dir, STUN_REACH)
		if _audio != null and is_instance_valid(_audio):
			_audio.schedule_zap()   # stun_zap impact ~0.14 s after the swing (hit only, never on miss)
		_notify("Stun baton discharged!")
	elif blocked_target != null:
		# Nothing else in the cone and the only target is still recovering: no re-stun (no perma-lock).
		_notify("Stun resisted — target is still recovering.")
	else:
		_notify("Stun baton missed: no enemy in range.")
	stats_changed.emit()


# ===========================================================================
# First-person viewmodel: right hand + equipped hotbar item (camera-space, visual only).
# Built under the local Camera3D; never touches gameplay collision, RPCs or item logic.
# ===========================================================================

static func _vm_art_lib() -> Script:
	if not _vm_art_lib_checked:
		_vm_art_lib_checked = true
		if ResourceLoader.exists("res://scripts/art/asset_library.gd"):
			var res: Resource = load("res://scripts/art/asset_library.gd")
			if res is Script:
				_vm_art_lib_cache = res as Script
	return _vm_art_lib_cache


static func _vm_art_mats() -> Script:
	if not _vm_art_mats_checked:
		_vm_art_mats_checked = true
		if ResourceLoader.exists("res://scripts/art/material_library.gd"):
			var res: Resource = load("res://scripts/art/material_library.gd")
			if res is Script:
				_vm_art_mats_cache = res as Script
	return _vm_art_mats_cache


static func _vm_ease(x: float) -> float:
	var t: float = clampf(x, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _build_viewmodel() -> void:
	if camera == null or not is_instance_valid(camera):
		return
	viewmodel_root = Node3D.new()
	viewmodel_root.name = "ViewmodelRoot"
	viewmodel_root.position = VM_BASE_POS
	viewmodel_root.rotation = VM_BASE_ROT
	viewmodel_root.visible = false
	camera.add_child(viewmodel_root)

	_vm_hand_anchor = Node3D.new()
	_vm_hand_anchor.name = "Hand"
	_vm_hand_anchor.scale = Vector3(VM_HAND_SCALE, VM_HAND_SCALE, VM_HAND_SCALE)
	viewmodel_root.add_child(_vm_hand_anchor)

	_vm_item_holder = Node3D.new()
	_vm_item_holder.name = "Item"
	viewmodel_root.add_child(_vm_item_holder)

	# Camera-child container for consumed-item exit ("ghost") animations. It lives in camera
	# space (not under viewmodel_root) so the ghost keeps animating even after the hand hides.
	_vm_ghost_root = Node3D.new()
	_vm_ghost_root.name = "ViewmodelGhosts"
	camera.add_child(_vm_ghost_root)

	# Subtle camera fill light, restricted to render layer 2 (local FP body + viewmodel) so the
	# hand/body stay readable in the dark without brightening the world.
	_vm_fill_light = OmniLight3D.new()
	_vm_fill_light.name = "ViewmodelFill"
	_vm_fill_light.position = Vector3(0.06, 0.10, 0.02)
	_vm_fill_light.omni_range = VM_FILL_RANGE
	_vm_fill_light.omni_attenuation = 1.4
	_vm_fill_light.light_energy = VM_FILL_ENERGY
	_vm_fill_light.light_color = VM_FILL_COLOR
	_vm_fill_light.light_specular = 0.25
	_vm_fill_light.shadow_enabled = false
	_vm_fill_light.light_cull_mask = VM_RENDER_LAYER
	camera.add_child(_vm_fill_light)

	_build_viewmodel_hand()


## Right-hand model: `fp_hand_r` GLB (origin = palm/grip centre, forearm trailing toward +Z)
## restyled to the worn dark bunker palette (per-instance albedo overrides); procedural
## glove/forearm fallback when the art pack is unavailable.
func _build_viewmodel_hand() -> void:
	_vm_hand_is_art = false
	var lib: Script = _vm_art_lib()
	if lib != null:
		var raw: Variant = lib.model(VM_HAND_ART_ID)
		if raw is Node3D:
			var art: Node3D = raw as Node3D
			art.name = "ArtHand"
			art.position = Vector3.ZERO
			art.rotation = Vector3.ZERO
			art.scale = Vector3.ONE
			_style_viewmodel_hand(art)
			_prepare_viewmodel_node(art)
			_vm_hand_anchor.add_child(art)
			_vm_hand_is_art = true
			return
	_build_procedural_viewmodel_hand(_vm_hand_anchor)


## Worn dark olive-grey hand palette (sleeve, glove/cuff steel, dim amber band). Per-instance
## albedo overrides only: `ArtMaterials.restyle` duplicates each imported GLB material and installs
## it on THIS hand's mesh, so the pristine template and other users keep their original materials.
func _style_viewmodel_hand(art: Node3D) -> void:
	var mats: Script = _vm_art_mats()
	if mats == null or art == null:
		return
	for mat_key in VM_HAND_PALETTE.keys():
		mats.restyle(art, str(mat_key), VM_HAND_PALETTE[mat_key] as Color)


## Primitive fallback glove + armoured forearm (only when `fp_hand_r.glb` is unavailable).
func _build_procedural_viewmodel_hand(parent: Node3D) -> void:
	var sleeve_mat := _make_vm_mat(VM_HAND_PALETTE["Suit_Base"] as Color, 0.86, 0.05)
	var glove_mat := _make_vm_mat(Color(0.075, 0.075, 0.085), 0.88, 0.08)
	var trim_mat := _make_vm_mat(VM_HAND_PALETTE["M_Amber"] as Color, 0.82, 0.1)
	var steel_mat := _make_vm_mat(VM_HAND_PALETTE["M_Steel_Light"] as Color, 0.5, 0.55)
	var wrist := Vector3(0.058, -0.035, 0.082)
	var elbow := Vector3(0.20, -0.30, 0.50)
	var d: Vector3 = elbow - wrist
	var dir: Vector3 = d.normalized()
	var along: Basis = Basis(Quaternion(Vector3.UP, dir))
	# Forearm sleeve trailing back-right-down toward the camera.
	var sleeve := CapsuleMesh.new()
	sleeve.radius = 0.050
	sleeve.height = d.length() + 0.06
	sleeve.radial_segments = 12
	sleeve.rings = 4
	var sleeve_mi := MeshInstance3D.new()
	sleeve_mi.name = "Sleeve"
	sleeve_mi.mesh = sleeve
	sleeve_mi.material_override = sleeve_mat
	sleeve_mi.transform = Transform3D(along, wrist + d * 0.5)
	parent.add_child(sleeve_mi)
	# Cuff ring at the wrist.
	var cuff := CylinderMesh.new()
	cuff.top_radius = 0.056
	cuff.bottom_radius = 0.064
	cuff.height = 0.055
	cuff.radial_segments = 12
	var cuff_mi := MeshInstance3D.new()
	cuff_mi.name = "Cuff"
	cuff_mi.mesh = cuff
	cuff_mi.material_override = trim_mat
	cuff_mi.transform = Transform3D(along, wrist + dir * 0.02)
	parent.add_child(cuff_mi)
	# Glove palm + steel knuckle guard at the grip origin.
	var palm := SphereMesh.new()
	palm.radius = 0.052
	palm.height = 0.104
	palm.radial_segments = 12
	palm.rings = 6
	var palm_mi := MeshInstance3D.new()
	palm_mi.name = "Palm"
	palm_mi.mesh = palm
	palm_mi.material_override = glove_mat
	palm_mi.position = Vector3(0.0, -0.005, 0.0)
	palm_mi.scale = Vector3(1.0, 0.95, 1.15)
	parent.add_child(palm_mi)
	var knuckle := BoxMesh.new()
	knuckle.size = Vector3(0.095, 0.03, 0.07)
	var knuckle_mi := MeshInstance3D.new()
	knuckle_mi.name = "KnuckleGuard"
	knuckle_mi.mesh = knuckle
	knuckle_mi.material_override = steel_mat
	knuckle_mi.position = Vector3(0.0, 0.045, -0.035)
	parent.add_child(knuckle_mi)
	# Four fingers wrapping the front of the grip bore + thumb on top.
	for i in 4:
		var finger := CapsuleMesh.new()
		finger.radius = 0.0135
		finger.height = 0.088
		finger.radial_segments = 8
		finger.rings = 3
		var f_mi := MeshInstance3D.new()
		f_mi.name = "Finger%d" % i
		f_mi.mesh = finger
		f_mi.material_override = glove_mat
		f_mi.transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(90.0)) * Basis(Vector3.UP, deg_to_rad(12.0)), Vector3(-0.008, 0.024 - float(i) * 0.019, -0.040))
		parent.add_child(f_mi)
	var thumb := CapsuleMesh.new()
	thumb.radius = 0.015
	thumb.height = 0.078
	thumb.radial_segments = 8
	thumb.rings = 3
	var t_mi := MeshInstance3D.new()
	t_mi.name = "Thumb"
	t_mi.mesh = thumb
	t_mi.material_override = glove_mat
	t_mi.transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(78.0)) * Basis(Vector3.UP, deg_to_rad(-24.0)), Vector3(-0.018, 0.040, -0.012))
	parent.add_child(t_mi)


func _prepare_viewmodel_node(node: Node) -> void:
	if node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gi.layers = VM_RENDER_LAYER
	for c in node.get_children():
		_prepare_viewmodel_node(c)


func _make_vm_mat(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


func _make_vm_emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.35
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _add_vm_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, nm: String) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_vm_cyl(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot: Vector3, nm: String) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _add_vm_sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, nm: String) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _selected_item_id() -> String:
	if inventory == null:
		return ""
	var entry: Dictionary = inventory.get_slot(selected_slot)
	if entry.is_empty():
		return ""
	return str(entry.get("id", ""))


func _viewmodel_pose(item_id: String) -> Dictionary:
	if VM_ITEM_POSES.has(item_id):
		return VM_ITEM_POSES[item_id] as Dictionary
	return VM_ITEM_POSES["_default"] as Dictionary


func _collect_local_aabb(node: Node, xform: Transform3D, state: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var a: AABB = xform * mi.get_aabb()
			if bool(state.get("has", false)):
				state["box"] = (state["box"] as AABB).merge(a)
			else:
				state["box"] = a
				state["has"] = true
	for c in node.get_children():
		if c is Node3D:
			_collect_local_aabb(c, xform * (c as Node3D).transform, state)


## Held-item model: `item_<id>` GLB centred on the grip origin (fallback: primitive stand-in).
func _build_viewmodel_item_model(item_id: String) -> Node3D:
	var lib: Script = _vm_art_lib()
	_vm_item_is_art = false
	if lib != null and item_id != "":
		var raw: Variant = lib.item_model(item_id)
		if raw is Node3D:
			var art: Node3D = raw as Node3D
			art.name = "ArtItem"
			var st: Dictionary = {"has": false, "box": AABB()}
			_collect_local_aabb(art, Transform3D.IDENTITY, st)
			if bool(st.get("has", false)):
				art.position = -(st["box"] as AABB).get_center()
			else:
				art.position = Vector3.ZERO
			art.rotation = Vector3.ZERO
			art.scale = Vector3.ONE
			_prepare_viewmodel_node(art)
			_vm_item_is_art = true
			return art
	return _build_primitive_viewmodel_item(item_id)


## Primitive stand-in used when the art pack is unavailable (Z-long along the grip axis).
func _build_primitive_viewmodel_item(item_id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "PrimitiveItem"
	var col := Color(0.7, 0.7, 0.72, 1.0)
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if not meta.is_empty():
		var c: Variant = meta.get("color", col)
		if c is Color:
			col = c as Color
	var body_mat := _make_vm_mat(col, 0.42, 0.2)
	var dark_mat := _make_vm_mat(col.darkened(0.55), 0.6, 0.4)
	var glow_mat := _make_vm_emissive(col.lightened(0.2), 1.4)
	var lay90 := Vector3(deg_to_rad(90.0), 0.0, 0.0)
	match item_id:
		"stun_baton":
			_add_vm_cyl(root, 0.018, 0.46, Vector3.ZERO, dark_mat, lay90, "Rod")
			_add_vm_sphere(root, 0.032, Vector3(0.0, 0.0, -0.24), glow_mat, "Tip")
		"keycard":
			_add_vm_box(root, Vector3(0.13, 0.085, 0.012), Vector3.ZERO, body_mat, "Card")
			_add_vm_box(root, Vector3(0.11, 0.02, 0.016), Vector3(0.0, 0.02, 0.0), glow_mat, "Stripe")
		"power_cell":
			_add_vm_cyl(root, 0.055, 0.22, Vector3.ZERO, body_mat, Vector3.ZERO, "Cell")
			_add_vm_cyl(root, 0.058, 0.04, Vector3(0.0, 0.03, 0.0), glow_mat, Vector3.ZERO, "Band")
		_:
			_add_vm_box(root, Vector3(0.11, 0.17, 0.07), Vector3.ZERO, body_mat, "Body")
			_add_vm_box(root, Vector3(0.06, 0.04, 0.02), Vector3(0.0, 0.05, 0.04), glow_mat, "Accent")
	_prepare_viewmodel_node(root)
	return root


## Swaps the displayed held item (called whenever the selected slot's item id changes).
func _set_viewmodel_item(item_id: String) -> void:
	_vm_item_id = item_id
	_vm_walkie_led_on = -1
	if _vm_item_holder == null or not is_instance_valid(_vm_item_holder):
		return
	for c in _vm_item_holder.get_children():
		if c is Node3D:
			(c as Node3D).visible = false
		c.queue_free()
	if item_id == "":
		return
	var model: Node3D = _build_viewmodel_item_model(item_id)
	if model == null:
		return
	_vm_item_holder.add_child(model)
	var pose: Dictionary = _viewmodel_pose(item_id)
	var off: Vector3 = pose.get("pos", Vector3.ZERO) as Vector3
	var rot_deg: Vector3 = pose.get("rot", Vector3.ZERO) as Vector3
	var scl: float = float(pose.get("scale", 1.0))
	_vm_item_holder.position = off
	_vm_item_holder.rotation = Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))
	_vm_item_holder.scale = Vector3(scl, scl, scl)
	_update_viewmodel_walkie_led()


## Walkie item LED in hand: dim when the radio is OFF, green/amber when ON.
func _update_viewmodel_walkie_led() -> void:
	if _vm_item_holder == null or not is_instance_valid(_vm_item_holder) or _vm_item_id != "walkie_talkie":
		return
	var want: int = 1 if (walkie_on and walkie_charge > 0.0) else 0
	if want == _vm_walkie_led_on:
		return
	_vm_walkie_led_on = want
	var mats: Script = _vm_art_mats()
	if mats != null:
		mats.restyle(_vm_item_holder, "E_Green", Color(0.36, 0.82, 0.34, 1.0), 1.6 if want == 1 else 0.08, "emission")
		mats.restyle(_vm_item_holder, "E_Amber", Color(0.95, 0.48, 0.11, 1.0), 1.15 if want == 1 else 0.08, "emission")


## Triggers a cosmetic use animation on the viewmodel (and optionally the consumed-item ghost).
func _play_viewmodel_use(kind: String, dur: float, ghost: bool = false) -> void:
	if not is_local_player:
		return
	if ghost:
		_spawn_viewmodel_ghost(kind)
	if _vm_item_id != "" or ghost:
		_vm_anim_kind = kind
		_vm_anim_t = 0.0
		_vm_anim_dur = maxf(0.05, dur)


## Detaches the held item model and lets it exit on its own (consume animations). The ghost lives
## under camera-space `_vm_ghost_root`, so it finishes even if the hand hides (slot now empty).
func _spawn_viewmodel_ghost(kind: String) -> void:
	if _vm_item_holder == null or not is_instance_valid(_vm_item_holder):
		return
	if viewmodel_root == null or not is_instance_valid(viewmodel_root):
		return
	if _vm_ghost_root == null or not is_instance_valid(_vm_ghost_root):
		return
	var holder_child: Node3D = null
	for c in _vm_item_holder.get_children():
		if c is Node3D and not c.is_queued_for_deletion():
			holder_child = c as Node3D
			break
	if holder_child == null:
		return
	_clear_viewmodel_ghost()
	var cam_xform: Transform3D = viewmodel_root.transform * _vm_item_holder.transform
	_vm_item_holder.remove_child(holder_child)
	_vm_ghost_root.add_child(holder_child)
	_ghost_base_basis = cam_xform.basis.orthonormalized()
	_ghost_base_origin = cam_xform.origin
	_ghost_base_scale = cam_xform.basis.get_scale()
	holder_child.transform = Transform3D(_ghost_base_basis, _ghost_base_origin)
	holder_child.scale = _ghost_base_scale
	_ghost_node = holder_child
	_ghost_kind = kind
	_ghost_t = 0.0
	_ghost_dur = VM_GHOST_DURATION
	# Holder no longer owns an item: force a rebuild on the next refresh.
	_vm_item_id = ""
	_vm_walkie_led_on = -1


func _update_viewmodel_ghost(delta: float) -> void:
	if _ghost_node == null:
		return
	if not is_instance_valid(_ghost_node):
		_ghost_node = null
		return
	_ghost_t += delta
	var p: float = clampf(_ghost_t / maxf(0.05, _ghost_dur), 0.0, 1.0)
	var off_pos := Vector3.ZERO
	var off_rot := Vector3.ZERO
	var scl: float = 1.0
	match _ghost_kind:
		"battery_use":
			var w: float = sin(minf(p / 0.62, 1.0) * PI * 0.5)
			var fall: float = clampf((p - 0.45) / 0.55, 0.0, 1.0)
			off_pos = Vector3(-0.07 * w - 0.04 * fall, 0.085 * w - 0.22 * fall * fall, 0.015 * w + 0.05 * fall)
			off_rot = Vector3(-0.22 * w - 0.35 * fall, -0.14 * w, 1.15 * w + 0.9 * fall)
			scl = 1.0 - 0.25 * fall
		"motion_sensor_use":
			var w2: float = sin(minf(p / 0.62, 1.0) * PI * 0.5)
			var fall2: float = clampf((p - 0.45) / 0.55, 0.0, 1.0)
			off_pos = Vector3(-0.06 * w2 - 0.04 * fall2, 0.075 * w2 - 0.22 * fall2 * fall2, 0.015 * w2 + 0.05 * fall2)
			off_rot = Vector3(-0.32 * w2 - 0.35 * fall2, 0.2 * w2, -0.1 * w2 + 0.35 * fall2)
			scl = 1.0 - 0.30 * fall2
		_:
			off_pos = Vector3(0.0, -0.26 * p * p, 0.05 * p)
			scl = 1.0 - 0.30 * p
	_ghost_node.transform = Transform3D(Basis.from_euler(off_rot) * _ghost_base_basis, _ghost_base_origin + off_pos)
	_ghost_node.scale = _ghost_base_scale * scl
	if p >= 1.0:
		_clear_viewmodel_ghost()


func _clear_viewmodel_ghost() -> void:
	if _ghost_node != null and is_instance_valid(_ghost_node):
		_ghost_node.queue_free()
	_ghost_node = null
	_ghost_kind = ""
	_ghost_t = 0.0
	_ghost_dur = 0.0


## Use-animation offsets (camera space, added to the hand's base pose). Deterministic curves.
func _viewmodel_anim_offsets() -> Dictionary:
	var zero: Dictionary = {"pos": Vector3.ZERO, "rot": Vector3.ZERO}
	if _vm_anim_kind == "" or _vm_anim_dur <= 0.0:
		return zero
	var p: float = clampf(_vm_anim_t / _vm_anim_dur, 0.0, 1.0)
	match _vm_anim_kind:
		"battery_use":
			var w2: float = sin(p * PI)
			return {"pos": Vector3(-0.07 * w2, 0.085 * w2, 0.015 * w2), "rot": Vector3(-0.22 * w2, -0.14 * w2, 1.15 * w2)}
		"stun_swing":
			var windup: float = _vm_ease(clampf(p / 0.26, 0.0, 1.0)) * (1.0 - _vm_ease(clampf((p - 0.24) / 0.16, 0.0, 1.0)))
			var swing: float = _vm_ease(clampf((p - 0.26) / 0.17, 0.0, 1.0)) * (1.0 - _vm_ease(clampf((p - 0.62) / 0.38, 0.0, 1.0)))
			return {
				"pos": Vector3(0.06 * windup - 0.22 * swing, 0.10 * windup + 0.02 * swing, 0.03 * windup - 0.10 * swing),
				"rot": Vector3(0.24 * windup - 0.42 * swing, 0.18 * windup + 0.55 * swing, 0.64 * windup - 1.45 * swing),
			}
		"motion_sensor_use":
			var w3: float = sin(p * PI)
			return {"pos": Vector3(-0.06 * w3, 0.075 * w3, 0.015 * w3), "rot": Vector3(-0.32 * w3, 0.2 * w3, -0.1 * w3)}
		"walkie_use":
			var w4: float = sin(p * PI)
			return {"pos": Vector3(-0.08 * w4, 0.07 * w4, 0.0), "rot": Vector3(0.24 * w4, 0.10 * w4, -0.10 * w4)}
		"present":
			var w5: float = sin(p * PI)
			return {"pos": Vector3(0.0, 0.06 * w5, -0.035 * w5), "rot": Vector3(-0.10 * w5, 0.14 * w5, 0.18 * w5)}
		"equip":
			var r: float = 1.0 - _vm_ease(p)
			return {"pos": Vector3(0.02 * r, -0.10 * r, 0.02 * r), "rot": Vector3(0.30 * r, -0.10 * r, 0.18 * r)}
	return zero


## Per-frame viewmodel update: slot sync, visibility, PTT raise, sway/bob/look-lag, use animation,
## consumed-item ghost, and LED feedback. Visual only; safe when headless.
func _update_viewmodel(delta: float) -> void:
	if not is_local_player or viewmodel_root == null or not is_instance_valid(viewmodel_root):
		return
	# 1) Keep the hand + item in sync with the selected hotbar slot and alive state.
	var want_id: String = ""
	if alive and inventory != null:
		var entry: Dictionary = inventory.get_slot(selected_slot)
		if not entry.is_empty():
			want_id = str(entry.get("id", ""))
	if want_id != _vm_item_id:
		var had_item: bool = _vm_item_id != ""
		_set_viewmodel_item(want_id)
		if not had_item and want_id != "":
			_vm_anim_kind = "equip"
			_vm_anim_t = 0.0
			_vm_anim_dur = 0.2
	# 2) Visibility: alive + an item equipped (never during the boot stand-up). The body right arm
	# is replaced while the hand shows.
	var show_vm: bool = alive and _vm_item_id != "" and not boot_active
	if viewmodel_root.visible != show_vm:
		viewmodel_root.visible = show_vm
	if avatar != null and is_instance_valid(avatar):
		avatar.set_viewmodel_active(show_vm)
	# 3) Radio PTT: walkie raised toward the face while transmitting, lowered on release.
	var ptt_target: float = 1.0 if (radio_active and _vm_item_id == "walkie_talkie") else 0.0
	_vm_radio_blend = move_toward(_vm_radio_blend, ptt_target, delta * 6.5)
	# 4) Idle breathing, movement bob, crouch/sprint lower, mouse-look lag.
	_vm_sway_t += delta
	var speed: float = Vector2(velocity.x, velocity.z).length()
	var move_amt: float = clampf(speed / SPRINT_SPEED, 0.0, 1.0)
	_vm_bob_phase += delta * (6.0 + 6.0 * move_amt)
	var bob_amp: float = 0.0018 + 0.011 * move_amt
	var bob_x: float = cos(_vm_bob_phase * 0.5) * bob_amp
	var bob_y: float = -absf(sin(_vm_bob_phase * 0.5)) * bob_amp * 1.7 + sin(_vm_sway_t * 1.45) * 0.003
	_vm_look_lag = _vm_look_lag.lerp(Vector2.ZERO, clampf(delta * 9.0, 0.0, 1.0))
	var lag_yaw: float = clampf(-_vm_look_lag.x * 0.0009, -0.07, 0.07)
	var lag_pitch: float = clampf(-_vm_look_lag.y * 0.0009, -0.05, 0.05)
	var pos: Vector3 = VM_BASE_POS + Vector3(bob_x + lag_yaw * 0.22, bob_y, 0.0)
	var rot: Vector3 = VM_BASE_ROT + Vector3(lag_pitch, lag_yaw, 0.0)
	if crouched:
		pos += VM_CROUCH_POS
	if sprinting:
		pos += VM_SPRINT_POS
		rot.z -= 0.06
	# 5) PTT raise: walkie lifted toward the face; the hand/forearm shrinks a bit extra so the
	# raised arm does not crowd the right/lower screen while the device stays clearly readable.
	if _vm_radio_blend > 0.0:
		pos += VM_RADIO_RAISE_POS * _vm_radio_blend
		rot += VM_RADIO_RAISE_ROT * _vm_radio_blend
	if _vm_hand_anchor != null and is_instance_valid(_vm_hand_anchor):
		var hand_scl: float = VM_HAND_SCALE * (1.0 - VM_RADIO_SCALE_REDUCE * _vm_radio_blend)
		_vm_hand_anchor.scale = Vector3(hand_scl, hand_scl, hand_scl)
	# 6) Use animation (wrist/arm motion of hand + held item).
	var anim: Dictionary = _viewmodel_anim_offsets()
	pos += anim.get("pos", Vector3.ZERO) as Vector3
	rot += anim.get("rot", Vector3.ZERO) as Vector3
	viewmodel_root.position = pos
	viewmodel_root.rotation = rot
	# 7) Advance the use-animation clock.
	if _vm_anim_kind != "":
		_vm_anim_t += delta
		if _vm_anim_t >= _vm_anim_dur:
			_vm_anim_kind = ""
			_vm_anim_t = 0.0
			_vm_anim_dur = 0.0
	# 8) Ghost exit + LED feedback.
	_update_viewmodel_ghost(delta)
	_update_viewmodel_walkie_led()


## The camera-space viewmodel root (child of the local Camera3D), or null on proxies.
func get_viewmodel_root() -> Node3D:
	return viewmodel_root


## Snapshot of the viewmodel state for tests / HUD debugging.
func get_viewmodel_state() -> Dictionary:
	var vis := viewmodel_root != null and is_instance_valid(viewmodel_root) and viewmodel_root.visible
	return {
		"visible": vis,
		"item_id": _vm_item_id,
		"anim": _vm_anim_kind,
		"anim_t": _vm_anim_t,
		"anim_dur": _vm_anim_dur,
		"ptt_blend": _vm_radio_blend,
		"hand_art": _vm_hand_is_art,
		"item_art": _vm_item_is_art,
		"ghost": _ghost_node != null and is_instance_valid(_ghost_node),
		"ghost_kind": _ghost_kind,
		"pos": viewmodel_root.position if viewmodel_root != null and is_instance_valid(viewmodel_root) else Vector3.ZERO,
		"rot": viewmodel_root.rotation if viewmodel_root != null and is_instance_valid(viewmodel_root) else Vector3.ZERO,
		"hand_scale": _vm_hand_anchor.scale.x if _vm_hand_anchor != null and is_instance_valid(_vm_hand_anchor) else 1.0,
	}


# ===========================================================================
# Drop
# ===========================================================================

## Position where a dropped item should spawn: 1.2 m ahead of the player at foot
## height + 0.5 m (never below y = 0.35).
func get_drop_position() -> Vector3:
	var dir: Vector3 = get_look_direction()
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		dir = Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z)
	if dir.length_squared() < 0.0001:
		dir = Vector3(0.0, 0.0, -1.0)
	dir = dir.normalized()
	var pos: Vector3 = global_position + dir * DROP_DISTANCE + Vector3(0.0, DROP_HEIGHT, 0.0)
	pos.y = maxf(pos.y, DROP_MIN_Y)
	return pos


## Drops the selected stack (G) as a networked WorldItem via GameSession (host spawns).
func request_drop_selected() -> void:
	if not is_local_player or not alive or _is_ui_blocked() or boot_active:
		return
	if inventory == null:
		return
	var entry: Dictionary = inventory.get_slot(selected_slot)
	if entry.is_empty():
		return
	var item_id := str(entry.get("id", ""))
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if meta.is_empty() or bool(meta.get("auto_bank", false)):
		return
	var count := int(entry.get("count", 0))
	if count <= 0:
		return
	_audio_suppress_slots += 1
	var removed: Dictionary = inventory.remove_from_slot(selected_slot, count)
	_audio_suppress_slots = maxi(0, _audio_suppress_slots - 1)
	if removed.is_empty():
		return
	if _audio != null and is_instance_valid(_audio):
		_audio.play_cue("item_drop")
	var removed_count := int(removed.get("count", 1))
	var pos: Vector3 = get_drop_position()
	if has_node("/root/GameSession") and GameSession.has_method("request_drop_item"):
		GameSession.request_drop_item(item_id, removed_count, pos)
	_notify("Dropped %s." % str(meta.get("name", item_id)))


# ===========================================================================
# Interact ray / prompt
# ===========================================================================

func _update_interact_ray() -> void:
	if interact_ray == null or not is_instance_valid(interact_ray):
		return
	if _is_ui_blocked():
		_interact_target = null
		_set_prompt("")
		return
	interact_ray.force_raycast_update()
	var target: Node = null
	if interact_ray.is_colliding():
		var collider: Object = interact_ray.get_collider()
		target = _resolve_interactable(collider)
	_interact_target = target
	if target != null:
		var text := ""
		if target.has_method("get_interact_prompt"):
			var raw = target.call("get_interact_prompt", self)
			if raw != null:
				text = str(raw)
		elif target.has_method("interact"):
			text = "(E) Interact"
		_set_prompt(text)
	else:
		_set_prompt("")


## First hit must be an interactable on layer 2 (world geometry blocks the ray);
## climbs up to 2 parents looking for a node with `interact`.
func _resolve_interactable(obj: Object) -> Node:
	if obj == null or not (obj is Node):
		return null
	if obj is CollisionObject3D:
		var co: CollisionObject3D = obj as CollisionObject3D
		if (co.collision_layer & GameConfig.COLLISION_INTERACT) == 0:
			return null
	var cur: Node = obj as Node
	for _depth in 3:
		if cur == null:
			break
		if cur.has_method("interact"):
			return cur
		cur = cur.get_parent()
	return null


func _set_prompt(text: String) -> void:
	if current_prompt == text:
		return
	current_prompt = text
	prompt_changed.emit(text)


func _try_interact() -> void:
	if not is_local_player or not alive or _is_ui_blocked() or boot_active:
		return
	if _interact_target == null or not is_instance_valid(_interact_target):
		return
	interact_with(_interact_target)


## Calls `interact(self)` on a world item / interactable. Supply caches consume a Keycard inside
## the facility flow (detected via the hotbar snapshot -> keycard_swipe); a cache interaction
## that consumes no keycard (missing keycard / already opened) gives the denied buzz instead.
func interact_with(target: Object) -> void:
	if target == null or not is_instance_valid(target):
		return
	if target is Node and (target as Node).has_method("interact"):
		var cache_like: bool = _is_cache_interactable(target)
		_audio_keycard_swiped = false
		(target as Node).call("interact", self)
		if cache_like and _audio != null and is_instance_valid(_audio) and not _audio_keycard_swiped:
			_audio.play_cue("keycard_denied")


func _is_cache_interactable(target: Object) -> bool:
	if not (target is Node):
		return false
	var n: Node = target as Node
	if n.is_in_group("supply_caches"):
		return true
	# SupplyCache exposes `cache_id`; avoid hard class-name coupling for lightweight test doubles.
	return n.get("cache_id") != null and n.has_method("interact")


func get_interaction_prompt() -> String:
	return current_prompt


func get_interact_prompt() -> String:
	return current_prompt


# ===========================================================================
# Look helpers
# ===========================================================================

func get_look_origin() -> Vector3:
	if camera != null and is_instance_valid(camera):
		return camera.global_position
	var eye_h: float = CROUCH_EYE_HEIGHT if crouched else STAND_EYE_HEIGHT
	return global_position + Vector3(0.0, eye_h, 0.0)


func get_look_direction() -> Vector3:
	if camera != null and is_instance_valid(camera):
		var d: Vector3 = -camera.global_transform.basis.z
		if d.length_squared() > 0.0001:
			return d.normalized()
	var yaw_val: float = _yaw
	var pitch_val: float = _pitch
	if not is_local_player:
		yaw_val = _avatar_rot_y
		pitch_val = _avatar_pitch
	var b: Basis = Basis(Vector3.UP, yaw_val) * Basis(Vector3.RIGHT, pitch_val)
	return (b * Vector3(0.0, 0.0, -1.0)).normalized()


# ===========================================================================
# Radio / voice context
# ===========================================================================

# ===========================================================================
# Walkie-Talkie power state (player-owned radio: ON monitors the channel, equipped + PTT replies)
# ===========================================================================

func has_walkie() -> bool:
	return inventory != null and inventory.has_item("walkie_talkie")


## True only while the radio is switched on, carried, charged and the player is alive.
func is_walkie_on() -> bool:
	return walkie_on and has_walkie() and walkie_charge > 0.0 and alive


## True only while the currently selected hotbar slot holds the Walkie-Talkie.
func is_walkie_equipped() -> bool:
	if inventory == null:
		return false
	var entry: Dictionary = inventory.get_slot(selected_slot)
	return str(entry.get("id", "")) == "walkie_talkie"


func get_walkie_charge_ratio() -> float:
	return clampf(walkie_charge / WALKIE_MAX_CHARGE, 0.0, 1.0)


## Left Click / use on the selected Walkie-Talkie: switches the radio ON or OFF.
func toggle_walkie_power() -> void:
	set_walkie_power(not walkie_on)


## Switches the player's radio ON/OFF. Turning it ON needs a carried Walkie-Talkie with charge.
## Notifications: ON -> monitoring hint; OFF -> "Walkie-Talkie OFF."; dead battery -> battery hint.
func set_walkie_power(on: bool) -> void:
	if not is_local_player or boot_active:
		return
	if on:
		if not alive or not has_walkie():
			return
		if walkie_on:
			return
		if walkie_charge <= 0.0:
			walkie_charge = 0.0
			_notify("Walkie-Talkie battery dead — use a Battery Pack.")
			_report_walkie_state()
			stats_changed.emit()
			return
		walkie_on = true
		if _audio != null and is_instance_valid(_audio):
			_audio.play_cue("walkie_on")
		_notify("Walkie-Talkie ON — monitoring channel. Hold V with it equipped to reply.")
	else:
		if not walkie_on:
			return
		walkie_on = false
		if _audio != null and is_instance_valid(_audio):
			_audio.play_cue("walkie_off")
		_notify("Walkie-Talkie OFF.")
	_report_walkie_state()
	stats_changed.emit()


## Drains charge while the player is alive, carries the walkie and the radio is switched on.
## Reaching 0 switches the radio OFF with a notification. Reports state about once per second.
func _update_walkie(delta: float) -> void:
	if not is_local_player:
		return
	if not alive or not walkie_on or not has_walkie():
		return
	if walkie_charge <= 0.0:
		walkie_charge = 0.0
		walkie_on = false
		if _audio != null and is_instance_valid(_audio):
			_audio.play_cue("walkie_off")   # auto-off on empty cell (once)
		_notify("Walkie-Talkie battery dead.")
		_report_walkie_state()
		stats_changed.emit()
		return
	walkie_charge = maxf(0.0, walkie_charge - WALKIE_DRAIN_PER_SEC * delta)
	if walkie_charge <= 0.0:
		walkie_charge = 0.0
		walkie_on = false
		if _audio != null and is_instance_valid(_audio):
			_audio.play_cue("walkie_off")   # auto-off on empty cell (once)
		_notify("Walkie-Talkie battery dead.")
		_report_walkie_state()
		stats_changed.emit()
		return
	_walkie_report_timer += delta
	if _walkie_report_timer >= WALKIE_STATE_REPORT_STEP or absf(walkie_charge - _walkie_reported_charge) >= WALKIE_STATE_REPORT_STEP:
		_report_walkie_state()


## Sends the radio state to the host cache/save state (throttled callers; immediate on events).
func _report_walkie_state() -> void:
	if not is_local_player:
		return
	_walkie_reported_charge = walkie_charge
	_walkie_report_timer = 0.0
	_walkie_last_carried = has_walkie()
	walkie_report_count += 1
	if not is_inside_tree():
		return
	if has_node("/root/GameSession") and GameSession.has_method("report_walkie_state"):
		GameSession.report_walkie_state(walkie_on and walkie_charge > 0.0, clampf(walkie_charge, 0.0, WALKIE_MAX_CHARGE))


## Per-frame radio/voice context. PTT (V) transmits ONLY while alive, carrying the walkie, the
## radio is ON and the walkie is the equipped (selected) hotbar item. Receiving needs it ON.
func _update_radio() -> void:
	if not is_local_player:
		return
	var has_w: bool = has_walkie()
	# Dropping / re-picking the Walkie-Talkie flips what the host cache should hold, even though
	# no charge drains while it is not carried -> report immediately on that transition.
	if has_w != _walkie_last_carried:
		_report_walkie_state()
	walkie_equipped = is_walkie_equipped()
	var want_radio: bool = false
	if alive and not boot_active and has_w and walkie_on and walkie_charge > 0.0 and walkie_equipped and not _is_ui_blocked():
		if InputMap.has_action("radio_transmit"):
			want_radio = Input.is_action_pressed("radio_transmit")
	if want_radio != radio_active:
		radio_active = want_radio
		stats_changed.emit()
	if has_node("/root/VoiceService"):
		if VoiceService.has_method("set_local_player_context"):
			VoiceService.set_local_player_context(peer_id, global_position, alive, has_w)
		if VoiceService.has_method("set_walkie_state"):
			VoiceService.set_walkie_state(is_walkie_on(), walkie_equipped)
		if VoiceService.has_method("request_radio_transmit"):
			VoiceService.request_radio_transmit(radio_active)
		if VoiceService.has_method("set_dead_ptt"):
			var want_dead_ptt: bool = (not alive) and not _is_ui_blocked() and InputMap.has_action("radio_transmit") and Input.is_action_pressed("radio_transmit")
			VoiceService.set_dead_ptt(want_dead_ptt)


# ===========================================================================
# Hallucination / camera effects
# ===========================================================================

## Host-routed hallucination (host only).
func apply_hallucination_from_host(duration: float) -> void:
	if not _is_host():
		return
	var d: float = clampf(duration, 0.0, MAX_HALLUCINATION_TIME)
	if d <= 0.0:
		return
	if is_local_player:
		apply_hallucination_local(d)
	elif _owner_rpc_allowed():
		rpc_id(peer_id, "_rpc_host_hallucinate", d)


@rpc("authority", "call_remote", "reliable")
func _rpc_host_hallucinate(duration: float) -> void:
	if not is_local_player:
		return
	apply_hallucination_local(duration)


## Owner-side hallucination: camera FOV/roll sway, HUD overlay and phantom whispers.
func apply_hallucination_local(duration: float) -> void:
	if not is_local_player or not alive:
		return
	var d: float = clampf(duration, 0.0, MAX_HALLUCINATION_TIME)
	if d <= 0.0:
		return
	hallucination_time = maxf(hallucination_time, d)
	_camera_fx_active = true
	_halluc_sway_t = 0.0
	hallucination_started.emit(hallucination_time)
	if _audio != null and is_instance_valid(_audio):
		_audio.play_stun()   # robot_stun servo glitch (rate-limited)
		# Local hallucination audio bed (loop-safe ghost_whisper_bed, 0.25 s fade-in); refreshing
		# while active extends the timer and refreshes the bed without starting a duplicate loop.
		_audio.set_whisper_bed(true)
	if is_inside_tree():
		var hud: Node = get_tree().get_first_node_in_group("hud")
		if hud != null and hud.has_method("apply_hallucination"):
			hud.call("apply_hallucination", hallucination_time)
	if has_node("/root/VoiceService") and VoiceService.has_method("play_phantom_whisper"):
		VoiceService.play_phantom_whisper(hallucination_time)


func _update_hallucination(delta: float) -> void:
	if hallucination_time > 0.0:
		hallucination_time = maxf(0.0, hallucination_time - delta)
		_halluc_sway_t += delta
		if camera != null and is_instance_valid(camera):
			var fade: float = clampf(hallucination_time / 0.6, 0.0, 1.0)
			camera.fov = BASE_FOV + sin(_halluc_sway_t * 3.3) * 5.5 * fade
			camera.rotation.z = sin(_halluc_sway_t * 4.1) * 0.045 * fade
			camera.rotation.x = sin(_halluc_sway_t * 2.6) * 0.018 * fade
			camera.position.y = sin(_halluc_sway_t * 5.3) * 0.03 * fade
		if hallucination_time <= 0.0:
			_reset_camera_effects()
	elif _camera_fx_active:
		_reset_camera_effects()


func _reset_camera_effects() -> void:
	_camera_fx_active = false
	if is_local_player and _audio != null and is_instance_valid(_audio):
		# Hallucination ended / local death / restore: stop and free the whisper bed.
		_audio.set_whisper_bed(false)
	if camera != null and is_instance_valid(camera):
		camera.fov = BASE_FOV
		camera.rotation = Vector3.ZERO
		camera.position = Vector3.ZERO


# ===========================================================================
# Damage / heal / death (host-routed, owner-applied)
# ===========================================================================

## Host only. Applies damage to the owner of this player node (RPC routed if remote).
func apply_damage_from_host(amount: float, source_name: String = "Unknown") -> void:
	if not _is_host():
		return
	if not alive:
		return
	var dmg: float = maxf(0.0, amount)
	if dmg <= 0.0:
		return
	if is_local_player:
		_apply_damage_local(dmg, source_name)
	elif _owner_rpc_allowed():
		rpc_id(peer_id, "_rpc_host_damage", dmg, source_name)


@rpc("authority", "call_remote", "reliable")
func _rpc_host_damage(amount: float, source_name: String) -> void:
	if not is_local_player:
		return
	_apply_damage_local(maxf(0.0, amount), source_name)


func _apply_damage_local(amount: float, source_name: String) -> void:
	if not is_local_player or not alive:
		return
	var dmg: float = maxf(0.0, amount)
	health = maxf(0.0, health - dmg)
	stats_changed.emit()
	if health <= 0.0:
		_die_local(source_name)
	else:
		if _audio != null and is_instance_valid(_audio) and dmg >= ROBOT_HURT_MIN_DAMAGE:
			_audio.play_hurt()   # robot_hurt (rate-limited; tiny DoT ticks ignored)
		_report_now()


## Host only. Routes healing to the owner; capped at max health. Never revives.
func heal_from_host(amount: float) -> void:
	if not _is_host():
		return
	var amt: float = maxf(0.0, amount)
	if amt <= 0.0:
		return
	if is_local_player:
		heal_local(amt)
	elif _owner_rpc_allowed():
		rpc_id(peer_id, "_rpc_host_heal", amt)


@rpc("authority", "call_remote", "reliable")
func _rpc_host_heal(amount: float) -> void:
	if not is_local_player:
		return
	heal_local(amount)


## Owner only. Adds health up to the current max; dead players stay dead until restored.
## Refreshes the maxima first (ratio-preserving) so a heal that races a suit-plating / meta
## upgrade is always capped by – and applied on top of – the up-to-date max health.
func heal_local(amount: float) -> void:
	if not is_local_player or not alive:
		return
	var amt: float = maxf(0.0, amount)
	if amt <= 0.0:
		return
	_refresh_max_stats()
	var cap: float = get_max_health()
	max_health = cap
	health = clampf(health + amt, 0.0, cap)
	stats_changed.emit()
	_report_now()


## Host only. Routes an item grant to the owner (inventory / currency).
func grant_item_from_host(item_id: String, count: int = 1) -> void:
	if not _is_host():
		return
	if item_id == "" or count <= 0:
		return
	if ItemDatabase.get_item(item_id).is_empty():
		return
	var c: int = mini(count, 999)
	if is_local_player:
		_grant_item_local(item_id, c)
	elif _owner_rpc_allowed():
		rpc_id(peer_id, "_rpc_grant_item", item_id, c)


@rpc("authority", "call_remote", "reliable")
func _rpc_grant_item(item_id: String, count: int) -> void:
	if not is_local_player:
		return
	_grant_item_local(item_id, count)


## Applies a host-routed item grant on the owner. Auto-bank currencies go straight to the run
## wallet (even if the receiver is down - team resources are never lost). Normal items go into the
## inventory; anything that does not fit (or arrives while dead) is dropped at the owner's feet as
## a networked WorldItem so no grant is ever silently lost. Only the un-added remainder is dropped,
## so grants can never duplicate items either. "Inventory Full" stays the notice for a full pack.
func _grant_item_local(item_id: String, count: int) -> void:
	if not is_local_player or count <= 0:
		return
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return
	if bool(meta.get("auto_bank", false)):
		var kind := ItemDatabase.get_currency_kind(item_id)
		if kind != "" and has_node("/root/GameSession"):
			last_grant_bank = {"kind": kind, "amount": count}
			GameSession.add_run_currency(kind, count)
		stats_changed.emit()
		return
	var leftover: int = count
	if alive and inventory != null:
		leftover = inventory.add_item(item_id, count)
	if leftover > 0:
		if alive and inventory != null:
			_notify("Inventory Full")
		_drop_grant_leftover(item_id, leftover)
	stats_changed.emit()


## Drops grant overflow as networked WorldItems at the owner's feet through the host-authoritative
## drop path (`GameSession.request_drop_item`: host spawns + replicates; an online client's request
## is validated and spawned by the host). Large leftovers are chunked to the RPC's 10-per-drop
## limit; extra chunks are spread on a small ring so they do not stack on one spot. Records the
## attempt in `last_grant_drop` / `grant_drop_count` (tests / debug). Returns items queued.
func _drop_grant_leftover(item_id: String, count: int) -> int:
	if item_id == "" or count <= 0:
		return 0
	var routable: bool = is_inside_tree() and has_node("/root/GameSession") and GameSession.has_method("request_drop_item")
	var positions: Array = []
	var dropped: int = 0
	var remaining: int = count
	var chunk_index: int = 0
	if routable:
		while remaining > 0:
			var chunk: int = mini(remaining, GRANT_DROP_CHUNK)
			var pos: Vector3 = _grant_drop_position(chunk_index)
			GameSession.request_drop_item(item_id, chunk, pos)
			positions.append(pos)
			dropped += chunk
			remaining -= chunk
			chunk_index += 1
	last_grant_drop = {
		"item_id": item_id,
		"requested": count,
		"dropped": dropped,
		"chunks": chunk_index,
		"positions": positions,
		"routable": routable,
	}
	grant_drop_count += 1
	return dropped


## Drop position for grant overflow chunk `chunk_index` (0 = directly at the owner's feet).
func _grant_drop_position(chunk_index: int = 0) -> Vector3:
	var ang: float = float(chunk_index) * (TAU / 5.0) + 0.6
	var radius: float = 0.0 if chunk_index <= 0 else GRANT_DROP_RING_RADIUS
	return Vector3(
		global_position.x + cos(ang) * radius,
		maxf(global_position.y + DROP_HEIGHT, DROP_MIN_Y),
		global_position.z + sin(ang) * radius
	)


func _die_local(source_name: String) -> void:
	if not alive:
		return
	# Local victims never spawn third-person debris; make sure no feeding display is left running.
	_clear_dismember_debris()
	end_boot_standup()   # death during the boot cutscene restores camera/control immediately
	alive = false
	health = 0.0
	flashlight_on = false
	radio_active = false
	walkie_on = false
	walkie_equipped = false
	sprinting = false
	crouched = false
	velocity = Vector3.ZERO
	_sensor_ping_timer = 0.0
	if _audio != null and is_instance_valid(_audio):
		_audio.on_death()   # cancel delayed cues, stop servo loop, robot_death_powerdown once
	if _capsule != null:
		_capsule.height = STAND_HEIGHT
	if _shape_node != null:
		_shape_node.position.y = STAND_HEIGHT * 0.5
	_interact_target = null
	_set_prompt("")
	hallucination_time = 0.0
	_stun_cooldown = 0.0
	_stun_lockout.clear()   # a fresh life starts with no per-enemy stun resistance
	_reset_camera_effects()
	# Hide the first-person body + viewmodel hand and drop any exiting ghost item.
	_clear_viewmodel_ghost()
	_vm_anim_kind = ""
	_vm_anim_t = 0.0
	_vm_radio_blend = 0.0
	if avatar != null and is_instance_valid(avatar):
		avatar.set_viewmodel_active(false)
		avatar.set_alive(false)
	if viewmodel_root != null and is_instance_valid(viewmodel_root):
		viewmodel_root.visible = false
	_apply_local_light()
	# Drop every carried stack as a world item (host spawns + replicates).
	_audio_suppress_slots += 1
	if inventory != null:
		for i in InventoryComponent.SLOT_COUNT:
			var entry: Dictionary = inventory.get_slot(i)
			if entry.is_empty():
				continue
			var item_id := str(entry.get("id", ""))
			if item_id == "":
				continue
			var removed: Dictionary = inventory.remove_from_slot(i, -1)
			if removed.is_empty():
				continue
			var ang: float = float(i) * (PI * 0.5) + 0.6
			var pos := Vector3(
				global_position.x + cos(ang) * 0.9,
				maxf(global_position.y + DROP_HEIGHT, DROP_MIN_Y),
				global_position.z + sin(ang) * 0.9
			)
			if has_node("/root/GameSession") and GameSession.has_method("request_drop_item"):
				GameSession.request_drop_item(item_id, int(removed.get("count", 1)), pos)
	_audio_suppress_slots = maxi(0, _audio_suppress_slots - 1)
	_sync_audio_slot_snapshot()
	if _net_online() and has_node("/root/GameSession") and GameSession.has_method("report_local_alive"):
		GameSession.report_local_alive(false)
	_report_now()
	_report_walkie_state()
	stats_changed.emit()
	if source_name != "":
		_notify("You were killed by %s." % source_name)
	local_player_died.emit()
	# Leave the dead body camera and follow a living squad member (if one remains).
	_enter_spectate()
	if has_node("/root/VoiceService"):
		if VoiceService.has_method("request_radio_transmit"):
			VoiceService.request_radio_transmit(false)
		if VoiceService.has_method("set_dead_ptt"):
			VoiceService.set_dead_ptt(false)


func _report_now() -> void:
	if not is_local_player or inventory == null:
		return
	if has_node("/root/GameSession") and GameSession.has_method("report_player_state"):
		_report_timer = 0.0
		GameSession.report_player_state(inventory.to_array(), health, flashlight_battery)


func _notify(text: String) -> void:
	if has_node("/root/GameSession") and GameSession.has_method("post_notification"):
		GameSession.post_notification(text)


# ===========================================================================
# Listener feeding: victim-side dismemberment (host broadcast + local debris)
# ===========================================================================

## Host only. The Listener has landed its lethal strike and started feeding on this victim:
## broadcasts `_rpc_dismembered` to every peer (call_local, so the host's own view updates too).
## Safe to call before or after the victim's damage / death has been applied on each peer: `alive`
## may already be false and the avatar already hidden. No-op on clients / offline (non-host).
func begin_dismembered_from_host(source_name: String = "Listener", duration: float = 8.0) -> void:
	if not _is_host():
		return
	_broadcast_dismembered(source_name, duration)


## Host broadcast core (kept separate so the RPC path can be exercised directly in tests).
func _broadcast_dismembered(source_name: String, duration: float) -> void:
	var src: String = source_name.strip_edges()
	if src == "":
		src = "Listener"
	var dur: float = duration if is_finite(duration) and duration > 0.0 else DISMEMBER_FEED_DURATION
	if is_inside_tree() and _net_online():
		rpc("_rpc_dismembered", src, dur)
	else:
		_rpc_dismembered(src, dur)


## Host-authoritative: "this victim is being torn apart by the Listener". Arrives on the victim's
## player node on every peer (host's own player, host's proxy for a remote victim, each client's
## copy). Robust to ordering with the damage / death sync: it never kills or revives the player
## itself, works when `alive` is already false and the avatar already hidden, and ignores
## duplicates (second call is a complete no-op).
@rpc("authority", "call_local", "reliable")
func _rpc_dismembered(source_name: String, duration: float) -> void:
	_dismember_rpc_count += 1
	if _dismembered:
		return   # duplicate: no second debris, no restart
	_dismembered = true
	var src: String = source_name.strip_edges()
	_dismember_source = src if src != "" else "Listener"
	_dismember_feed_duration = duration if is_finite(duration) and duration > 0.0 else DISMEMBER_FEED_DURATION
	_dismember_part_count = 0
	if is_local_player:
		# Local victim (incl. the host's own player): never spawn third-person debris in front of
		# their own dead camera - the death overlay covers it. Mark the state; if death already
		# ran, re-assert the normal hidden FP body / viewmodel (idempotent). If death has not been
		# applied yet, the normal death path hides them when it arrives.
		if alive and _audio != null and is_instance_valid(_audio):
			_audio.play_stun()   # grabbed / incapacitated (rate-limited; dead victims already powered down)
		if _audio != null and is_instance_valid(_audio):
			_audio.set_whisper_bed(false)   # being fed on: hallucination bed is cut off
		if not alive:
			if avatar != null and is_instance_valid(avatar):
				avatar.set_viewmodel_active(false)
				avatar.set_alive(false)
			if viewmodel_root != null and is_instance_valid(viewmodel_root):
				viewmodel_root.visible = false
		return
	# Remote proxy (incl. the host's proxy for a remote victim): play the short local debris
	# display at the victim's current position; no new RPCs, local-only visuals.
	if avatar != null and is_instance_valid(avatar):
		avatar.set_alive(false)   # keep the live proxy hidden even if the death sync arrives later
	_spawn_dismember_debris()


## True once this victim has been marked dismembered by the Listener (stays set while dead until
## a restore / alive reset clears it).
func is_dismembered() -> bool:
	return _dismembered


## Number of body debris pieces spawned for the (current / last) dismemberment (0 for local victims).
func get_dismember_parts_count() -> int:
	return _dismember_part_count


## The debris root node while the display is running (child of this player node); null otherwise.
func get_dismember_debris_root() -> Node3D:
	if _dismember_root != null and is_instance_valid(_dismember_root):
		return _dismember_root
	return null


## True while the debris display is on screen (between spawn and the DISMEMBER_TOTAL_TIME cap).
func is_dismember_debris_active() -> bool:
	return _dismember_root != null and is_instance_valid(_dismember_root)


func get_dismember_source() -> String:
	return _dismember_source


func get_dismember_feed_duration() -> float:
	return _dismember_feed_duration


## Live debris piece pivots (empty once freed).
func get_dismember_piece_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for piece in _dismember_pieces:
		var node: Node3D = piece.get("node", null) as Node3D
		if node != null and is_instance_valid(node):
			out.append(node)
	return out


## Read-only snapshot of the debris simulation for tests / debug (positions are local to the
## debris root / player node).
func get_dismember_pieces_state() -> Array:
	var out: Array = []
	for piece in _dismember_pieces:
		var node: Node3D = piece.get("node", null) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		out.append({
			"kind": str(piece.get("kind", "")),
			"name": str(node.name),
			"pos": node.position,
			"base_pos": piece.get("base_pos", Vector3.ZERO),
			"vel": piece.get("vel", Vector3.ZERO),
			"ang_vel": piece.get("ang_vel", Vector3.ZERO),
			"rot": node.rotation,
			"settled": bool(piece.get("settled", false)),
			"bounces": int(piece.get("bounces", 0)),
			"floor_y": float(piece.get("floor_y", 0.0)),
			"radius": float(piece.get("radius", 0.0)),
			"fade_started": bool(piece.get("fade_started", false)),
			"scale": node.scale,
			"base_scale": piece.get("base_scale", Vector3.ONE),
		})
	return out


## Spark flicker nodes currently parented under the debris root (for tests / debug).
func get_dismember_spark_count() -> int:
	var n := 0
	for sp in _dismember_sparks:
		var node: MeshInstance3D = sp.get("node", null) as MeshInstance3D
		if node != null and is_instance_valid(node):
			n += 1
	return n


## Spawns the local debris display at this proxy's current pose: duplicates the robot's body
## pieces through the avatar and gives each a deterministic (seeded per victim) outward + upward
## velocity and tumble spin, plus scheduled spark bursts.
func _spawn_dismember_debris() -> void:
	_clear_dismember_debris()
	_dismember_part_count = 0
	if not is_inside_tree() or avatar == null or not is_instance_valid(avatar):
		return
	var root := Node3D.new()
	root.name = "DismemberDebris"
	add_child(root)
	root.transform = Transform3D.IDENTITY
	_dismember_root = root
	_dismember_elapsed = 0.0
	_dismember_spark_bursts_done = 0
	var rng := RandomNumberGenerator.new()
	_dismember_rng_seed = (int(peer_id) * 7919 + 20261227) & 0x7fffffff
	rng.seed = _dismember_rng_seed
	var parts: Array[Node3D] = avatar.build_dismember_parts(root, root.global_transform)
	_dismember_part_count = parts.size()
	var centre := Vector3(0.0, 1.15, 0.0)
	for i in parts.size():
		var node: Node3D = parts[i]
		var base_pos: Vector3 = node.position
		var base_rot: Vector3 = node.rotation
		var base_scale: Vector3 = node.scale
		var radius: float = float(node.get_meta("dismember_radius", 0.25))
		var kind: String = str(node.get_meta("dismember_kind", "part"))
		# Outward = horizontal radial from the robot's centre (deterministic fan for core pieces).
		var radial := Vector3(base_pos.x - centre.x, 0.0, base_pos.z - centre.z)
		if radial.length() < 0.04:
			var ang: float = float(i) * (TAU / maxf(1.0, float(parts.size()))) + 0.35
			radial = Vector3(cos(ang), 0.0, sin(ang))
		radial = radial.normalized().rotated(Vector3.UP, rng.randf_range(-0.45, 0.45))
		var oomph: float = 1.15 if kind in ["lamp", "backpack", "helmet"] or kind.begins_with("arm") else 1.0
		var vel: Vector3 = radial * rng.randf_range(DISMEMBER_OUT_SPEED_MIN, DISMEMBER_OUT_SPEED_MAX) * oomph \
			+ Vector3.UP * rng.randf_range(DISMEMBER_UP_SPEED_MIN, DISMEMBER_UP_SPEED_MAX) * oomph \
			+ Vector3(rng.randf_range(-0.4, 0.4), 0.0, rng.randf_range(-0.4, 0.4))
		var ang_vel := Vector3(
			rng.randf_range(-DISMEMBER_SPIN_MAX, DISMEMBER_SPIN_MAX),
			rng.randf_range(-DISMEMBER_SPIN_MAX, DISMEMBER_SPIN_MAX),
			rng.randf_range(-DISMEMBER_SPIN_MAX, DISMEMBER_SPIN_MAX))
		var mats: Array = _collect_dismember_materials(node)
		for m in mats:
			var bm: BaseMaterial3D = m as BaseMaterial3D
			if bm != null:
				bm.set_meta("dismember_base_alpha", bm.albedo_color.a)
		_dismember_pieces.append({
			"node": node,
			"kind": kind,
			"radius": radius,
			"base_pos": base_pos,
			"base_rot": base_rot,
			"base_scale": base_scale,
			"vel": vel,
			"ang_vel": ang_vel,
			"rot": base_rot,
			"floor_y": DISMEMBER_FLOOR_PAD + radius * 0.55,
			"bounces": 0,
			"settled": false,
			"mats": mats,
			"fade_started": false,
		})
	# First spark burst at t = 0 happens on the first update tick (see _update_dismember_debris).


## Unique materials (may be BaseMaterial3D or others) on a debris piece, for the fade pass.
func _collect_dismember_materials(node: Node) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	var stack: Array = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.material_override != null:
				var om: Material = mi.material_override
				if not seen.has(om.get_instance_id()):
					seen[om.get_instance_id()] = true
					out.append(om)
			elif mi.mesh != null:
				for i in mi.mesh.get_surface_count():
					var m: Material = mi.get_active_material(i)
					if m != null and not seen.has(m.get_instance_id()):
						seen[m.get_instance_id()] = true
						out.append(m)
		for c in n.get_children():
			stack.append(c)
	return out


## Advances the debris display by `delta` seconds: scatter / tumble / gravity / floor bounces,
## spark flickers, then fade + shrink (from DISMEMBER_FADE_START) and free everything at
## DISMEMBER_TOTAL_TIME. Called every physics tick for live proxies; tests call it directly with
## fixed steps for deterministic checks.
func _update_dismember_debris(delta: float) -> void:
	if _dismember_root == null or not is_instance_valid(_dismember_root):
		_dismember_root = null
		_dismember_pieces.clear()
		_dismember_sparks.clear()
		return
	var dt: float = maxf(0.0, delta)
	_dismember_elapsed += dt
	var t: float = _dismember_elapsed
	# Scheduled electrical spark bursts around the torn chest / lamp.
	for bi in DISMEMBER_SPARK_BURST_TIMES.size():
		if t >= float(DISMEMBER_SPARK_BURST_TIMES[bi]) and _dismember_spark_bursts_done <= bi:
			_dismember_spark_bursts_done = bi + 1
			_spawn_dismember_spark_burst(bi)
	# Body pieces: ballistic flight with tumbling, gravity and a few bounces, then rest.
	for piece in _dismember_pieces:
		var node: Node3D = piece.get("node", null) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		if not bool(piece.get("settled", false)):
			if t <= DISMEMBER_FLIGHT_TIME:
				var vel: Vector3 = piece.get("vel", Vector3.ZERO) as Vector3
				vel.y -= DISMEMBER_GRAVITY * dt
				var drag: float = maxf(0.0, 1.0 - DISMEMBER_LINEAR_DRAG * dt)
				vel.x *= drag
				vel.z *= drag
				var pos: Vector3 = node.position + vel * dt
				var floor_y: float = float(piece.get("floor_y", 0.1))
				if pos.y <= floor_y:
					pos.y = floor_y
					var bounces: int = int(piece.get("bounces", 0))
					if vel.y < -DISMEMBER_FLOOR_BOUNCE_MIN_SPEED and bounces < DISMEMBER_MAX_BOUNCES:
						vel.y = -vel.y * DISMEMBER_BOUNCE
						vel.x *= 0.62
						vel.z *= 0.62
						piece["bounces"] = bounces + 1
						piece["ang_vel"] = (piece.get("ang_vel", Vector3.ZERO) as Vector3) * 0.72
					else:
						vel = Vector3.ZERO
						piece["settled"] = true
						piece["ang_vel"] = Vector3.ZERO
					# Scuffing friction while touching the floor.
					var scuff: float = maxf(0.0, 1.0 - 1.6 * dt)
					vel.x *= scuff
					vel.z *= scuff
				piece["vel"] = vel
				node.position = pos
				var ang: Vector3 = piece.get("ang_vel", Vector3.ZERO) as Vector3
				if ang.length_squared() > 1e-8:
					ang *= maxf(0.0, 1.0 - DISMEMBER_ANGULAR_DRAG * dt)
					piece["ang_vel"] = ang
					var rot: Vector3 = (piece.get("rot", Vector3.ZERO) as Vector3) + ang * dt
					piece["rot"] = rot
					node.rotation = rot
			else:
				# Flight window over: rest anything still airborne on the floor.
				var fy: float = float(piece.get("floor_y", 0.1))
				var p2: Vector3 = node.position
				p2.y = minf(p2.y, fy)
				node.position = p2
				piece["vel"] = Vector3.ZERO
				piece["ang_vel"] = Vector3.ZERO
				piece["settled"] = true
	var fade_k: float = clampf((t - DISMEMBER_FADE_START) / maxf(0.01, DISMEMBER_TOTAL_TIME - DISMEMBER_FADE_START), 0.0, 1.0)
	if t >= DISMEMBER_FADE_START and fade_k > 0.0:
		for piece in _dismember_pieces:
			_apply_dismember_fade(piece, fade_k)
	_update_dismember_sparks(dt)
	if t >= DISMEMBER_TOTAL_TIME:
		_clear_dismember_debris()


## Fade + shrink of one settled piece: materials (duplicated per debris, never the live avatar's)
## go alpha -> 0, the pivot shrinks to ~55 %.
func _apply_dismember_fade(piece: Dictionary, k: float) -> void:
	var node: Node3D = piece.get("node", null) as Node3D
	if node == null or not is_instance_valid(node):
		return
	var first: bool = not bool(piece.get("fade_started", false))
	var base_scale: Vector3 = piece.get("base_scale", Vector3.ONE) as Vector3
	node.scale = base_scale * lerpf(1.0, 0.55, clampf(k, 0.0, 1.0))
	for m in piece.get("mats", []) as Array:
		var bm: BaseMaterial3D = m as BaseMaterial3D
		if bm == null or not is_instance_valid(bm):
			continue
		if first:
			bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var base_a: float = float(bm.get_meta("dismember_base_alpha", bm.albedo_color.a))
		var c: Color = bm.albedo_color
		c.a = clampf(base_a * (1.0 - clampf(k, 0.0, 1.0)), 0.0, 1.0)
		bm.albedo_color = c
	if first:
		piece["fade_started"] = true


## Current chest / lamp-piece position (spark origin).
func _dismember_chest_origin() -> Vector3:
	var fallback := Vector3(0.0, 1.3, 0.0)
	for piece in _dismember_pieces:
		if str(piece.get("kind", "")) == "lamp":
			var lamp_node: Node3D = piece.get("node", null) as Node3D
			if lamp_node != null and is_instance_valid(lamp_node):
				return lamp_node.position
	for piece in _dismember_pieces:
		if str(piece.get("kind", "")) == "torso":
			var torso_node: Node3D = piece.get("node", null) as Node3D
			if torso_node != null and is_instance_valid(torso_node):
				return torso_node.position
	return fallback


## Small emissive spark flickers flying out of the torn chest (never counted as body pieces).
func _spawn_dismember_spark_burst(_burst_index: int) -> void:
	if _dismember_root == null or not is_instance_valid(_dismember_root):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = (_dismember_rng_seed + 977 * _dismember_spark_bursts_done + 13) & 0x7fffffff
	var origin: Vector3 = _dismember_chest_origin()
	var mat := StandardMaterial3D.new()
	mat.resource_name = "DismemberSpark"
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.84, 0.5, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.72, 0.32, 1.0)
	mat.emission_energy_multiplier = 5.0
	mat.disable_receive_shadows = true
	var box := BoxMesh.new()
	box.size = DISMEMBER_SPARK_SIZE
	for i in DISMEMBER_SPARK_PER_BURST:
		var mi := MeshInstance3D.new()
		mi.name = "Spark_%d_%d" % [_dismember_spark_bursts_done, i]
		mi.mesh = box
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang: float = rng.randf_range(0.0, TAU)
		var out_spd: float = rng.randf_range(0.9, 3.2)
		mi.position = origin + Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(-0.08, 0.12), rng.randf_range(-0.1, 0.1))
		mi.rotation = Vector3(rng.randf_range(-PI, PI), rng.randf_range(-PI, PI), rng.randf_range(-PI, PI))
		_dismember_root.add_child(mi)
		_dismember_sparks.append({
			"node": mi,
			"vel": Vector3(cos(ang) * out_spd, rng.randf_range(0.8, 2.6), sin(ang) * out_spd),
			"life": rng.randf_range(DISMEMBER_SPARK_LIFE_MIN, DISMEMBER_SPARK_LIFE_MAX),
			"age": 0.0,
		})


func _update_dismember_sparks(dt: float) -> void:
	for sp in _dismember_sparks:
		var node: MeshInstance3D = sp.get("node", null) as MeshInstance3D
		if node == null or not is_instance_valid(node):
			continue
		var age: float = float(sp.get("age", 0.0)) + dt
		sp["age"] = age
		var life: float = maxf(0.01, float(sp.get("life", 0.4)))
		if age >= life:
			node.visible = false
			continue
		var vel: Vector3 = sp.get("vel", Vector3.ZERO) as Vector3
		vel.y -= 9.8 * dt
		sp["vel"] = vel
		var pos: Vector3 = node.position + vel * dt
		if pos.y < 0.03:
			pos.y = 0.03
			vel.y = 0.0
			sp["vel"] = vel
		node.position = pos
		node.rotation = node.rotation + Vector3(6.0, 4.0, 8.0) * dt
		var k: float = clampf(age / life, 0.0, 1.0)
		node.scale = Vector3.ONE * maxf(0.05, 1.0 - k)
		# Electrical flicker: on/off strobe faster than the eye can settle.
		node.visible = fmod(age, 0.08) < 0.055


## Frees the debris display (pieces, sparks, root) and resets the simulation, keeping the
## dismembered mark. Safe to call at any time (no-op when nothing is active).
func _clear_dismember_debris() -> void:
	if _dismember_root != null and is_instance_valid(_dismember_root):
		_dismember_root.queue_free()
	_dismember_root = null
	_dismember_pieces.clear()
	_dismember_sparks.clear()
	_dismember_elapsed = 0.0
	_dismember_spark_bursts_done = 0


## Full reset: frees any debris and clears the dismembered mark (restore / revive / tree exit).
func _clear_dismember() -> void:
	_clear_dismember_debris()
	_dismembered = false
	_dismember_source = ""
	_dismember_feed_duration = 0.0
	_dismember_part_count = 0


# ===========================================================================
# Network state sync (15 Hz owner -> host -> clients)
# ===========================================================================

func build_state_flags() -> int:
	var f := 0
	if crouched:
		f |= FLAG_CROUCH
	if sprinting:
		f |= FLAG_SPRINT
	if is_flashlight_active():
		f |= FLAG_FLASHLIGHT
	if alive:
		f |= FLAG_ALIVE
	if radio_active and alive:
		f |= FLAG_RADIO
	return f


func _send_local_state() -> void:
	if not is_local_player or not _net_online():
		return
	var flags: int = build_state_flags()
	var hr: float = get_health_ratio()
	var br: float = get_battery_ratio()
	var pos: Vector3 = global_position
	var yaw_val: float = _yaw
	var pitch_val: float = _pitch
	var hl: float = hallucination_time
	if _is_host():
		# Host owns peer 1: send own state only to peers whose scene is loaded and ready.
		var targets: Array[int] = _ready_relay_peers(peer_id)
		for target_pid in targets:
			rpc_id(target_pid, "_rpc_apply_remote_state", peer_id, pos, yaw_val, pitch_val, flags, hr, br, hl)
	else:
		rpc_id(1, "_rpc_submit_state", pos, yaw_val, pitch_val, flags, hr, br, hl)


## Owner -> server (host). The node path identifies the sender; the payload is validated.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_submit_state(pos: Vector3, yaw_val: float, pitch_val: float, flags: int, health_ratio: float, battery_ratio: float, halluc: float) -> void:
	if not _is_host():
		return
	if is_local_player:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1 or sender != peer_id:
		return
	var roster: Dictionary = _get_roster()
	if not roster.is_empty() and not roster.has(sender):
		return
	if not _is_valid_state(pos, yaw_val, pitch_val, health_ratio, battery_ratio, halluc):
		return
	apply_remote_state(sender, pos, yaw_val, pitch_val, flags, health_ratio, battery_ratio, halluc)
	# Relay to every other client whose scene is ready (never back to the sender or unready peers).
	var targets: Array[int] = _ready_relay_peers(sender)
	for target_pid in targets:
		rpc_id(target_pid, "_rpc_apply_remote_state", sender, pos, yaw_val, pitch_val, flags, health_ratio, battery_ratio, halluc)


# ---- Scene-ready handshake -------------------------------------------------

## True when this node may receive/send relayed gameplay RPCs for its peer
## (always true for the local player; on host proxies only after the client's ping).
func is_scene_ready() -> bool:
	if is_local_player:
		return true
	return _peer_scene_ready


## Host proxy: true when the owning client is connected, in the roster, has acknowledged
## its scene node, and we are actually online. Used before routing reliable owner RPCs.
func _owner_rpc_allowed() -> bool:
	if is_local_player:
		return true
	if not is_inside_tree() or not _net_online() or not _is_host():
		return false
	if not _peer_scene_ready:
		return false
	return multiplayer.get_peers().has(peer_id)


## Client -> host: "my local player node for this scene is live". Arrives on the host's
## proxy for the same peer; the host flags the proxy ready and acks so the client stops pinging.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_scene_ready() -> void:
	if not _is_host() or is_local_player or peer_id == 1:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 1 or sender != peer_id:
		return
	if not _get_roster().has(sender):
		return
	_peer_scene_ready = true
	rpc_id(sender, "_rpc_scene_ready_ack")


## Host -> client: acknowledgement of `_rpc_client_scene_ready`.
@rpc("authority", "call_remote", "reliable")
func _rpc_scene_ready_ack() -> void:
	if not is_local_player:
		return
	_client_ready_acked = true


func _send_scene_ready_ping() -> void:
	if not _net_online() or _is_host():
		return
	_ready_ping_timer = READY_PING_INTERVAL
	_ready_ping_attempts += 1
	rpc_id(1, "_rpc_client_scene_ready")


func _update_scene_ready_ping(delta: float) -> void:
	if not is_local_player or _client_ready_acked:
		return
	if not _net_online() or _is_host():
		return
	if _ready_ping_attempts >= READY_PING_MAX_ATTEMPTS:
		return
	_ready_ping_timer -= delta
	if _ready_ping_timer <= 0.0:
		_send_scene_ready_ping()


## Pure peer filter (unit-testable): picks connected peers (> 1, != exclude) whose player
## node exists and reports `is_scene_ready()`.
func _collect_ready_relay_peers(nodes: Dictionary, connected: PackedInt32Array, exclude_peer: int) -> Array[int]:
	var out: Array[int] = []
	for pid_v in nodes.keys():
		var pid: int = int(pid_v)
		if pid <= 1 or pid == exclude_peer:
			continue
		if not connected.has(pid):
			continue
		var n = nodes[pid_v]
		if n == null or not is_instance_valid(n) or not (n is Node):
			continue
		var nn: Node = n as Node
		if nn == self:
			continue
		if nn.has_method("is_scene_ready") and bool(nn.call("is_scene_ready")):
			out.append(pid)
	out.sort()
	return out


## Host only: peers that are still connected and have finished loading the current scene.
func _ready_relay_peers(exclude_peer: int) -> Array[int]:
	if not is_inside_tree() or not _is_host():
		return []
	var nodes: Dictionary = {}
	if has_node("/root/GameSession"):
		var raw_nodes = GameSession.get("player_nodes")
		if raw_nodes is Dictionary:
			nodes = raw_nodes as Dictionary
	if nodes.is_empty():
		return []
	var connected: PackedInt32Array = multiplayer.get_peers()
	if connected.is_empty():
		return []
	return _collect_ready_relay_peers(nodes, connected, exclude_peer)


## Server -> clients. Arrives on the node whose path matches the sender's node.
@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_apply_remote_state(state_peer: int, pos: Vector3, yaw_val: float, pitch_val: float, flags: int, health_ratio: float, battery_ratio: float, halluc: float) -> void:
	if is_local_player:
		return
	if state_peer != peer_id:
		return
	if not _is_valid_state(pos, yaw_val, pitch_val, health_ratio, battery_ratio, halluc):
		return
	apply_remote_state(state_peer, pos, yaw_val, pitch_val, flags, health_ratio, battery_ratio, halluc)


## Applies a received state packet to a remote proxy (host relay and clients).
func apply_remote_state(_state_peer: int, pos: Vector3, yaw_val: float, pitch_val: float, flags: int, health_ratio: float, battery_ratio: float, halluc: float) -> void:
	if is_local_player:
		return
	var first: bool = not _has_remote_state
	_has_remote_state = true
	_net_pos = pos
	_net_yaw = wrapf(yaw_val, -PI, PI)
	_net_pitch = clampf(pitch_val, -PITCH_LIMIT, PITCH_LIMIT)
	_net_flags = flags
	_net_health_ratio = clampf(health_ratio, 0.0, 1.0)
	_net_battery_ratio = clampf(battery_ratio, 0.0, 1.0)
	hallucination_time = clampf(halluc, 0.0, MAX_HALLUCINATION_TIME)
	var now_alive: bool = (flags & FLAG_ALIVE) != 0
	var now_crouched: bool = (flags & FLAG_CROUCH) != 0
	var now_light: bool = ((flags & FLAG_FLASHLIGHT) != 0) and _net_battery_ratio > 0.0 and now_alive
	var now_radio: bool = ((flags & FLAG_RADIO) != 0) and now_alive
	# Listener feeding / dismemberment: while the debris display runs, the dead proxy must never
	# pop back as a live body from a stale alive state packet. Once the display has finished, an
	# alive state means the victim is genuinely back (revived / reset): clear the mark and let the
	# normal systems show the avatar again.
	if _dismembered:
		if is_dismember_debris_active():
			now_alive = false
			now_crouched = false
			now_light = false
			now_radio = false
		elif now_alive:
			_clear_dismember()
	alive = now_alive
	crouched = now_crouched
	sprinting = (flags & FLAG_SPRINT) != 0 and alive
	flashlight_on = now_light
	radio_active = now_radio
	max_health = get_max_health()
	max_stamina = get_max_stamina()
	max_battery = get_max_battery()
	health = max_health * _net_health_ratio
	flashlight_battery = max_battery * _net_battery_ratio
	if first:
		global_position = _net_pos
		_avatar_rot_y = _net_yaw
		_avatar_pitch = _net_pitch
	if avatar != null and is_instance_valid(avatar):
		avatar.set_alive(alive)
		avatar.set_crouched(crouched)
		# Battery-driven lamp dimming parity: remote proxies scale their own chest light energy,
		# cone strength and lens emissive with the synced battery ratio (full at 1.0 unchanged).
		avatar.set_lamp_power(lamp_power_for_ratio(_net_battery_ratio))
		avatar.set_flashlight(flashlight_on, get_light_range())
		avatar.set_radio_indicator(radio_active)
		if first:
			avatar.rotation.y = _avatar_rot_y
			avatar.set_look_pitch(_avatar_pitch)
	# Chest lamp + volumetric cone aim with the synced (clamped) look pitch on every state apply.
	if avatar.has_method("set_light_aim"):
		avatar.set_light_aim(_avatar_pitch)


func _update_remote_proxy(delta: float) -> void:
	if avatar == null or not is_instance_valid(avatar):
		return
	if not _has_remote_state:
		return
	var w: float = clampf(delta * REMOTE_INTERP_SPEED, 0.0, 1.0)
	if global_position.distance_to(_net_pos) > REMOTE_SNAP_DISTANCE:
		global_position = _net_pos
	else:
		global_position = global_position.lerp(_net_pos, w)
	_avatar_rot_y = lerp_angle(_avatar_rot_y, _net_yaw, w)
	_avatar_pitch = lerpf(_avatar_pitch, _net_pitch, w)
	avatar.rotation.y = _avatar_rot_y
	avatar.set_look_pitch(_avatar_pitch)
	# Keep the remote/Mimic chest lamp + beam cone aimed with the interpolated look pitch.
	if avatar.has_method("set_light_aim"):
		avatar.set_light_aim(_avatar_pitch)


func _is_valid_state(pos: Vector3, yaw_val: float, pitch_val: float, hr: float, br: float, halluc: float) -> bool:
	if not is_finite(pos.x) or not is_finite(pos.y) or not is_finite(pos.z):
		return false
	if absf(pos.x) > 5000.0 or absf(pos.z) > 5000.0 or absf(pos.y) > 2000.0:
		return false
	if not is_finite(yaw_val) or not is_finite(pitch_val):
		return false
	if not is_finite(hr) or not is_finite(br) or not is_finite(halluc):
		return false
	return true


# ===========================================================================
# Guarded service helpers
# ===========================================================================

func _is_host() -> bool:
	if not is_inside_tree():
		return false
	return has_node("/root/NetworkManager") and NetworkManager.has_method("is_host") and NetworkManager.is_host()


func _net_online() -> bool:
	if not is_inside_tree():
		return false
	return has_node("/root/NetworkManager") and NetworkManager.has_method("is_online") and NetworkManager.is_online()


func _is_ui_blocked() -> bool:
	if not is_inside_tree():
		return false
	return has_node("/root/GameSession") and GameSession.has_method("is_ui_blocked") and GameSession.is_ui_blocked()


func _get_roster() -> Dictionary:
	if not is_inside_tree():
		return {}
	if has_node("/root/NetworkManager") and NetworkManager.has_method("get_players"):
		var r = NetworkManager.get_players()
		if r is Dictionary:
			return r as Dictionary
	return {}


## Starter / emergency kit (Expansion M1: walkie_talkie only + empty slots). Prefers
## GameSession.DEFAULT_INVENTORY when it is a clean, still-valid kit (no removed ids such as the
## old handheld flashlight, no auto-bank currencies); otherwise falls back to the walkie-only kit.
func _default_kit() -> Array:
	if is_inside_tree() and has_node("/root/GameSession"):
		var kit = GameSession.get("DEFAULT_INVENTORY")
		if kit is Array and not (kit as Array).is_empty():
			var clean: Array = []
			var valid := true
			for i in 4:
				var raw: Variant = (kit as Array)[i] if i < (kit as Array).size() else null
				if raw is Dictionary:
					var id: String = str((raw as Dictionary).get("id", ""))
					var meta: Dictionary = ItemDatabase.get_item(id)
					if meta.is_empty() or bool(meta.get("auto_bank", false)):
						valid = false
						break
					clean.append({"id": id, "count": maxi(1, int((raw as Dictionary).get("count", 1)))})
				else:
					clean.append(null)
			if valid:
				return clean
	return DEFAULT_KIT.duplicate(true)


func _to_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String:
		var s: String = value
		if s != "" and Color.html_is_valid(s):
			return Color.html(s)
	return fallback
