class_name PlayerAvatar
extends Node3D
## Third-person / first-person-body player avatar (ROADMAP §5.10, ART_DIRECTION §11.1, §6.3).
##
## Visual: the Blender-art-pack `operator_body` GLB (worn olive-grey hazmat operator with
## tintable Suit_Base / Suit_Dark panels, four swappable visor meshes, chest-mounted lamp,
## pack LEDs) when available, otherwise the procedural primitive humanoid.
##
## Common to both paths: chest-lamp `SpotLight3D` flashlight (`operator_chest_lamp` lens; legacy
## `operator_shoulder_lamp` fallback), radio LED feedback, `_body` wrapper for crouch lean /
## first-person hiding. No world-space floating tags: there is NO callsign nameplate above the
## avatar (players, remote proxies and Mimic copies are identified purely by chassis / paint /
## visor / chest lamp / backpack and the HUD squad list). `callsign` stays as data only and
## `get_nameplate_node()` always returns null (legacy, null-safe).
##
## Views:
##  - remote proxy / Mimic: full third-person avatar with its own chest light (`set_first_person(false)`);
##  - local player: `set_first_person_view(true)` + `set_external_flashlight(true)` keeps the
##    torso / pelvis / legs / left arm visible as a first-person body (helmet and visors hidden,
##    shadows off) while PlayerController owns the camera-aimed chest beam;
##    `set_viewmodel_active(true)` hides the body right arm when the viewmodel hand holds an item;
##  - legacy `set_first_person(true)` still hides the whole body.
##
## Copied by `MimicEnemy` (which always uses a full non-first-person avatar). All setters are
## safe to call before the node enters the tree: configuration is stored and applied in `_ready()`.

const DEFAULT_SUIT_COLOR := Color(0.34, 0.43, 0.49, 1.0)
const VISOR_STYLES: Array[String] = ["standard", "split", "halo", "veteran"]
## Robot chassis variants (shared 13 part names, chest-lamp pivot/lens and material names).
const CHASSIS_DEFAULT := "recon"
const CHASSIS_STYLES: Array[String] = ["recon", "bulwark", "searcher"]

## Primitive-fallback visor colours (the GLB path uses ArtLibrary.VISOR_GLOW instead).
const VISOR_COLORS := {
	"standard": Color(0.35, 0.9, 1.0, 1.0),
	"split": Color(1.0, 0.62, 0.16, 1.0),
	"halo": Color(1.0, 0.88, 0.5, 1.0),
	"veteran": Color(1.0, 0.36, 0.2, 1.0),
}

const CROUCH_DROP := 0.42
## (Removed) NAME_HEIGHT for the old floating callsign nameplate - no world-space player tag exists.
## Local first-person body offset (relative to the normal standing pose): the body is lowered and
## nudged slightly forward so the collar sits well below the eye camera (eye 1.68) and the forward
## view stays clean at rest; looking down (~-0.5 rad) reads the chest lamp, chest and legs.
const FP_BODY_DROP := 0.16
const FP_BODY_FORWARD := 0.06
## Local first-person crouch (smooth blend driven by the controller from the camera eye height):
## total body drop = CROUCH_DROP + FP_CROUCH_EXTRA_DROP (0.42 + 0.38 = 0.80 m, slightly deeper than
## the 0.73 m eye drop 1.68 -> 0.95) plus a gentler FP-only forward lean, so the visible collar /
## shoulders stay >= ~0.18 m below the crouched eye at ALL times during crouch-down / hold /
## stand-up (even while the slower articulated crouch pose eases in) and ~0.35 m once settled -
## the camera never enters the torso / collar / arms. Remote / Mimic full-body crouch keeps
## CROUCH_DROP + 11 deg.
const FP_CROUCH_EXTRA_DROP := 0.38
const FP_CROUCH_LEAN_DEG := -8.0
## FP-only torso trim (narrower + shallower chest, height unchanged): the collar sits further back
## so the chest lamp clears it at normal look-down pitch, shoulders stay on the arms and no body
## part drops below the waist. Full-body / remote / Mimic avatars keep scale 1.
const FP_TORSO_SCALE := Vector3(0.92, 1.0, 0.88)
## FP-only chest-lamp stand-off + upward tilt. The art-pack chest lamp is a recessed caged headlamp
## flush with the chest plate, so seen from straight above the collar hides it. In first-person
## body view the lamp sits proud of the chest and tilts up toward the wearer, which puts the
## glowing lens in view when looking down (~-0.5 rad). The external beam origin
## (get_current_lamp_position) follows both the offset and the tilt.
const FP_LAMP_OFFSET := Vector3(0.0, -0.02, -0.20)
const FP_LAMP_TILT_DEG := 50.0

## ---- Procedural locomotion (Milestone 6.5 Animation Pass - grounded robot gait) -----------------
## Deterministic, headless-safe gait driven by ACTUAL horizontal displacement (distance -> phase,
## never wall-clock time) via the pure math helpers in scripts/art/rig_animator.gd. Every output is
## a bounded offset on top of the part's cached rest transform (never rest == 0 assumptions).
const LOCO_WALK_STRIDE := 1.25          # metres per full walk cycle (1.15-1.35)
const LOCO_SPRINT_STRIDE := 1.85        # metres per full sprint cycle (1.6-2.0)
const LOCO_CROUCH_STRIDE := 0.95        # shorter crouch-walk steps
const LOCO_SPEED_EPS := 0.08            # below this (m/s) the robot stands: phase frozen, no skating
const LOCO_SPRINT_MIN_SPEED := 5.0      # auto sprint detection (walk 4.0 / sprint 6.4 m/s)
const LOCO_TELEPORT_DIST := 1.5         # one-step displacement above this = teleport/respawn (no lunge)
const LOCO_MOVE_FADE_RATE := 9.0        # ease idle <-> moving limb amplitude
const LOCO_SPRINT_BLEND_RATE := 6.0     # ease walk <-> sprint amplitude/lean
const LOCO_CROUCH_BLEND_SPEED := 4.5    # RigAnimator.crouch_amount units/s (~0.22 s full crouch)
const LOCO_TURN_LEAN_RATE := 12.0       # ease of the applied turn lean
const LOCO_TURN_LEAN_GAIN := 0.55       # turn_lean gain (walk); sprint multiplies it
# Walk amplitudes
const LOCO_HIP_WALK := 0.48             # hip swing (rad, +/-)
const LOCO_KNEE_WALK := 0.85            # knee lift bend (rad, shin rotation.x non-positive)
const LOCO_ARM_WALK := 0.32             # opposite arm swing (rad, +/-)
const LOCO_ELBOW_WALK := 0.26           # slight elbow bend (rad)
const LOCO_ELBOW_SWING := 0.06          # extra elbow flex on the forward swing
const LOCO_BOB_WALK := 0.022            # pelvis vertical bob (m, double frequency)
const LOCO_SHIFT_WALK := 0.015          # lateral weight shift (m)
const LOCO_TORSO_LEAN_WALK := 0.05      # forward torso lean (rad)
const LOCO_TORSO_YAW_WALK := 0.06       # torso counter-rotation (rad)
const LOCO_TORSO_ROLL_WALK := 0.025     # torso roll with the weight shift (rad)
const LOCO_BACKPACK_SWAY := 0.07        # backpack lag sway (rad)
# Sprint: bigger swing / knee / arm, more lean, bob and turn roll
const LOCO_SPRINT_AMP := 1.35
const LOCO_SPRINT_KNEE_MULT := 1.45
const LOCO_SPRINT_ARM_MULT := 1.3
const LOCO_SPRINT_BOB := 0.03
const LOCO_SPRINT_LEAN := 0.14
const LOCO_SPRINT_ELBOW := 0.75
const LOCO_SPRINT_TURN_MULT := 1.6
const LOCO_SPRINT_YAW_MULT := 1.4
# Crouch pose offsets (multiplied by the smooth crouch blend)
const LOCO_CROUCH_PELVIS_DROP := 0.18   # pelvis lowered (0.16-0.22 m)
const LOCO_CROUCH_TORSO_DROP := 0.10
const LOCO_CROUCH_HIP_FLEX := 0.50      # hips flexed forward
const LOCO_CROUCH_KNEE_BEND := 1.05     # knees bent (shin rotation.x negative)
const LOCO_CROUCH_TORSO_PITCH := 0.16   # torso pitched forward
const LOCO_CROUCH_ARM_TUCK := 0.12
const LOCO_CROUCH_ELBOW := 0.55
const LOCO_CROUCH_AMP := 0.62           # crouch-walk amplitude scale
# Idle: servo breathing + head micro-sway (phase stays frozen)
const LOCO_IDLE_TORSO_BREATH := 0.014
const LOCO_IDLE_BREATH_RATE := 1.2
const LOCO_IDLE_BOB := 0.003
const LOCO_IDLE_HEAD_YAW := 0.028
const LOCO_IDLE_HEAD_ROLL := 0.012
## Worn dark olive-grey palette for the local first-person body (per-instance albedo overrides only,
## never shared): stops the visible jacket / torso reading as a pale smooth mass under the nearby
## camera fill light. Materials missing from the asset are skipped by ArtMaterials.restyle.
const FP_BODY_PALETTE := {
	"Suit_Base": Color(0.20, 0.22, 0.17, 1.0),
	"Suit_Dark": Color(0.11, 0.12, 0.10, 1.0),
	"M_Steel_Light": Color(0.30, 0.31, 0.27, 1.0),
	"M_Steel": Color(0.20, 0.21, 0.19, 1.0),
	"M_Steel_Dark": Color(0.11, 0.12, 0.11, 1.0),
	"M_Gunmetal": Color(0.19, 0.20, 0.18, 1.0),
	"M_Khaki": Color(0.26, 0.25, 0.19, 1.0),
	"M_Amber": Color(0.42, 0.31, 0.13, 1.0),
	"M_Teal_Paint": Color(0.14, 0.18, 0.16, 1.0),
	"M_Bare": Color(0.38, 0.35, 0.30, 1.0),
	"M_Rubber": Color(0.09, 0.095, 0.09, 1.0),
}

# ---- Flashlight (dim-bunker tuning per ART_DIRECTION §4.2 / §11.1) --------
## Chest-lamp beam tuning shared by remote / Mimic avatars (mirrors PlayerController's SPOT_*:
## tight 22 deg focused line, 4.1 energy, long-ish falloff 1.05, hot-centre angle attenuation 1.2).
const LIGHT_ENERGY := 4.1
const LIGHT_ANGLE := 22.0
const LIGHT_ATTENUATION := 1.05
const LIGHT_ANGLE_ATTENUATION := 1.2
const LIGHT_COLOR := Color(1.0, 0.88, 0.70, 1.0)

# ---- Art pack (Blender GLB) integration ----------------------------------
# Loaded dynamically so a missing / broken art script or GLB never breaks the avatar:
# the procedural primitive path is used instead.
const ART_LIBRARY_PATH := "res://scripts/art/asset_library.gd"
const ART_MATERIALS_PATH := "res://scripts/art/material_library.gd"
const ART_OPERATOR_ID := "operator_body"
const ART_VISOR_ENERGY := 1.15
const ART_NECK_PIVOT := Vector3(0.0, 1.6, 0.0)
## Chest-mounted flashlight: primary node `operator_chest_lamp` (lens local (0, 0, -0.25) =
## rest-pose avatar space (0, 1.37, -0.44)); legacy `operator_shoulder_lamp` only as fallback.
const ART_CHEST_LAMP := "operator_chest_lamp"
const ART_CHEST_LAMP_LEGACY := "operator_shoulder_lamp"
const ART_CHEST_LAMP_LENS_LOCAL := Vector3(0.0, 0.0, -0.035)
const ART_CHEST_LAMP_LENS_REST := Vector3(0.0, 1.37, -0.225)
const ART_SHOULDER_LAMP_LENS_LOCAL := Vector3(-0.04, 0.08, -0.177)
const ART_LENS_COLOR := Color(1.0, 0.74, 0.44, 1.0)
const ART_LENS_ON_ENERGY := 1.8
## FP-only domed lens cap on the chest lamp (see `_build_fp_lens_glow`).
const FP_LENS_GLOW_RADIUS := 0.054
const FP_LENS_GLOW_COLOR := Color(1.0, 0.64, 0.32, 1.0)
const FP_LENS_GLOW_ON_ENERGY := 1.15
const FP_LENS_GLOW_OFF_ALBEDO := Color(0.24, 0.22, 0.16, 1.0)
const FP_LENS_GLOW_ON_ALBEDO := Color(0.62, 0.46, 0.26, 1.0)
const FP_LENS_GLOW_SCALE := Vector3(1.0, 0.86, 0.56)   # flattened dome over the lens disc (lamp-local)
const ART_WARM_EMITTER_COLOR := Color(1.0, 0.70, 0.40, 1.0)
const ART_WARM_EMITTER_ON_ENERGY := 1.1
## ---- Chest-lamp beam cone + aim clamp (Expansion M1) -------------------------------------------
## Art FX helper (additive `chest_lamp_cone` shader wrapper); optional - the avatar falls back to a
## built-in subtle additive cone mesh when it is missing.
const ART_FX_PATH := "res://scripts/art/fx_library.gd"
const LAMP_CONE_ANGLE_DEG := 22.0            # full cone angle (matches the 22 deg SpotLight3D spot angle)
const LAMP_CONE_COLOR := Color(1.0, 0.84, 0.62, 1.0)
const LAMP_CONE_ALPHA := 0.10                # fallback cone opacity at the lens (very subtle)
const LAMP_CONE_RANGE_REF := 14.0            # reference range the fallback/art cone is modelled for
const LAMP_POWER_DEFAULT := 1.0              # battery lamp power 0..1 (1.0 = full-battery tuning unchanged)
## Remote / Mimic chest-lamp aim clamp (radians): -35 deg .. +42 deg, same as the local beam.
const LAMP_AIM_PITCH_MIN := -0.6108652381980153   # -35 deg (matches PlayerController.LIGHT_AIM_PITCH_MIN)
const LAMP_AIM_PITCH_MAX := 0.7330382858376184    # +42 deg (matches PlayerController.LIGHT_AIM_PITCH_MAX)
## ---- Listener feeding / dismemberment debris (victim side) -------------------------------------
## Piece definitions for `build_dismember_parts()`: one debris pivot per robot piece.
const DISMEMBER_PART_DEFS := [
	{"name": "Helmet", "kind": "helmet"},
	{"name": "Torso", "kind": "torso"},
	{"name": "Pelvis", "kind": "pelvis"},
	{"name": "Backpack", "kind": "backpack"},
	{"name": "ChestLamp", "kind": "lamp"},
	{"name": "ArmL", "kind": "arm_l"},
	{"name": "ArmR", "kind": "arm_r"},
	{"name": "LegL", "kind": "leg_l"},
	{"name": "LegR", "kind": "leg_r"},
]
## Art GLB part names per piece kind (first match wins; legacy shoulder lamp fallback).
const DISMEMBER_ART_PARTS := {
	"helmet": ["operator_helmet"],
	"torso": ["operator_torso"],
	"pelvis": ["operator_pelvis"],
	"backpack": ["operator_backpack"],
	"lamp": ["operator_chest_lamp", "operator_shoulder_lamp"],
	"arm_l": ["operator_arm_l"],
	"arm_r": ["operator_arm_r"],
	"leg_l": ["operator_leg_l"],
	"leg_r": ["operator_leg_r"],
}
## Procedural fallback body nodes (direct children of `_body`, plus `_head_pivot` children).
const DISMEMBER_PRIMITIVE_PARTS := {
	"torso": ["Torso", "ChestRig", "ChestPouchL", "ChestPouchR", "WaistSeal"],
	"pelvis": ["Pelvis", "Belt", "BeltBuckle"],
	"backpack": ["Backpack", "PackPanel", "PackStrip", "Bedroll", "Antenna"],
	"lamp": ["LampHousing", "LampLens"],
	"arm_l": ["ShoulderL", "ArmL", "GloveL", "CuffL"],
	"arm_r": ["ShoulderR", "ArmR", "GloveR", "CuffR"],
	"leg_l": ["LegL", "BootL", "KneePadL"],
	"leg_r": ["LegR", "BootR", "KneePadR"],
}
const DISMEMBER_PRIMITIVE_HEAD: Array[String] = ["Neck", "Helmet", "HelmetBrow", "HelmetRidge", "Visor", "RadioBody", "RadioLed"]
## Last-resort box stand-ins (body-space centre + size) when neither art nor primitive parts exist.
const DISMEMBER_FALLBACK_BOXES := {
	"helmet": {"centre": Vector3(0.0, 1.72, 0.0), "size": Vector3(0.30, 0.30, 0.32)},
	"torso": {"centre": Vector3(0.0, 1.30, 0.0), "size": Vector3(0.44, 0.56, 0.26)},
	"pelvis": {"centre": Vector3(0.0, 0.95, 0.0), "size": Vector3(0.36, 0.22, 0.24)},
	"backpack": {"centre": Vector3(0.0, 1.34, 0.25), "size": Vector3(0.34, 0.42, 0.18)},
	"lamp": {"centre": Vector3(0.0, 1.37, -0.21), "size": Vector3(0.12, 0.10, 0.10), "glow": true},
	"arm_l": {"centre": Vector3(-0.33, 1.16, 0.0), "size": Vector3(0.12, 0.64, 0.14)},
	"arm_r": {"centre": Vector3(0.33, 1.16, 0.0), "size": Vector3(0.12, 0.64, 0.14)},
	"leg_l": {"centre": Vector3(-0.115, 0.48, 0.0), "size": Vector3(0.16, 0.90, 0.18)},
	"leg_r": {"centre": Vector3(0.115, 0.48, 0.0), "size": Vector3(0.16, 0.90, 0.18)},
}
const ART_RADIO_IDLE_COLOR := Color(0.24, 0.62, 0.58, 1.0)
const ART_RADIO_IDLE_ENERGY := 0.8
const ART_RADIO_TX_COLOR := Color(0.36, 0.82, 0.34, 1.0)
const ART_RADIO_TX_ENERGY := 1.8
const PRIMITIVE_RIGHT_ARM_NODES: Array[String] = ["ShoulderR", "ArmR", "GloveR", "CuffR"]

static var _art_lib_cache: Script = null
static var _art_lib_checked: bool = false
static var _art_mats_cache: Script = null
static var _art_mats_checked: bool = false
static var _art_fx_cache: Script = null
static var _art_fx_checked: bool = false

var callsign: String = "Operator"
var suit_color: Color = DEFAULT_SUIT_COLOR
var visor_style: String = "standard"
var chassis: String = CHASSIS_DEFAULT      # robot body/frame: "recon" | "bulwark" | "searcher"
var _art_model_id: String = ""             # operator_body* GLB id actually loaded ("" = primitive)

var _flashlight_on: bool = false
var _flashlight_range: float = 12.0
var _crouched: bool = false
var _first_person: bool = false
var _alive: bool = true
var _radio_on: bool = false
var _look_pitch: float = 0.0
var _fp_crouch_blend: float = 0.0       # local FP body crouch blend 0..1 (driven by controller eye)
var _fp_body_view: bool = false        # local first-person: keep torso/legs, hide head + visors
var _viewmodel_active: bool = false    # local first-person: viewmodel hand replaces the body right arm
var _external_flashlight: bool = false # local: PlayerController owns the camera-aimed beam
var _shadows_off: bool = false
var _render_layer: int = 0             # != 0: local FP body render layer bit (2)

var _built: bool = false
var _body: Node3D = null
## (Removed) floating callsign nameplate. Kept as an always-null legacy field so any external
## null-safe introspection (`get("_nameplate")`) keeps working; nothing creates a Label3D here.
var _nameplate: Label3D = null
var _light: SpotLight3D = null

# Primitive path nodes / materials
var _head_pivot: Node3D = null
var _visor_container: Node3D = null
var _lens_mi: MeshInstance3D = null
var _radio_mi: MeshInstance3D = null
var _suit_mat: StandardMaterial3D = null
var _suit_dark_mat: StandardMaterial3D = null
var _trim_mat: StandardMaterial3D = null
var _visor_mat: StandardMaterial3D = null
var _lens_mat: StandardMaterial3D = null
var _radio_mat: StandardMaterial3D = null

# Art path nodes
var _art_root: Node3D = null
var _art_helmet: Node3D = null
var _art_helmet_rest: Transform3D = Transform3D.IDENTITY
var _art_arm_r: Node3D = null
var _art_torso: Node3D = null
var _art_lamp: Node3D = null
var _art_lamp_rest: Transform3D = Transform3D.IDENTITY
var _fp_mat_backup: Dictionary = {}     # FP palette material name -> original albedo (restore on FP exit)
## Chest-lamp beam cone (Expansion M1): additive volume following the lamp's -Z. Created lazily;
## child of `_light` for remote/Mimic avatars or of the local controller's chest light.
var _lamp_cone: Node3D = null
var _cone_is_art: bool = false          # true when the cone node comes from ArtFx.make_lamp_cone
var _lamp_cone_range_applied: float = -1.0   # last range the cone mesh/scale was rebuilt for
var _lamp_aim_pitch: float = 0.0        # clamped look pitch driving `_light` (remote / Mimic)
var _lamp_power: float = LAMP_POWER_DEFAULT  # 0..1 battery lamp output (light, cone, lens emissive)
# FP-only lens glow dome on the chest lamp (visible only in first-person body view).
var _fp_lens_glow: MeshInstance3D = null
var _fp_lens_glow_mat: StandardMaterial3D = null
var _art_visor_nodes: Dictionary = {}   # "operator_visor_<style>" -> Node3D
var _art_visor_rest: Dictionary = {}    # "operator_visor_<style>" -> rest Transform3D
# Flashlight origin in avatar space (rest pose): chest lamp lens, or legacy/fallback position.
var _lamp_lens_pos: Vector3 = ART_CHEST_LAMP_LENS_REST
var _lamp_lens_in_lamp: Vector3 = ART_CHEST_LAMP_LENS_LOCAL   # lens centre in lamp-node local space
var _lamp_source: String = "fallback"

# Locomotion state (Milestone 6.5 procedural gait; see advance_locomotion / _apply_locomotion_pose)
var _loc_rig: Dictionary = {}            # part name -> Node3D (operator_leg_l ... operator_forearm_r)
var _loc_rest_pos: Dictionary = {}       # part name -> Vector3 rest position (chassis-specific)
var _loc_rest_rot: Dictionary = {}       # part name -> Vector3 rest rotation (never assumed zero)
var _loc_has_rig: bool = false           # true when the art rig's articulated parts were cached
var _loc_phase: float = 0.0              # gait phase [0, TAU): advances ONLY with distance
var _loc_speed: float = 0.0              # last measured/override horizontal speed (m/s)
var _loc_move_amt: float = 0.0           # eased gait weight (0 idle .. 1 moving)
var _loc_sprint_amt: float = 0.0         # eased sprint blend (0 walk .. 1 sprint)
var _loc_sprint_target: bool = false     # sprint state of the last update
var _loc_crouch_b: float = 0.0           # eased crouch blend (RigAnimator.crouch_amount)
var _loc_time: float = 0.0               # animation clock (idle breathing / head micro-sway)
var _loc_idle_time: float = 0.0          # seconds standing still (phase frozen)
var _loc_prev_pos: Vector3 = Vector3.ZERO
var _loc_prev_yaw: float = 0.0
var _loc_has_prev: bool = false
var _loc_turn_lean: float = 0.0          # turn_lean target measured from the yaw change
var _loc_lean_applied: float = 0.0       # eased applied turn roll
var _loc_step_events: int = 0            # undrained foot-plant events (step_crossed)
var _loc_step_events_total: int = 0
var _loc_last_events: int = 0            # plants raised by the last update
var _loc_last_step_side: int = -1
var _loc_override_active: bool = false
var _loc_override_speed: float = 0.0
var _loc_override_sprint: bool = false
var _loc_override_crouched: bool = false
var _loc_active: bool = false
var _loc_last_teleport: bool = false
var _loc_helm_sway_y: float = 0.0
var _loc_helm_sway_z: float = 0.0
var _loc_helm_offset: Vector3 = Vector3.ZERO


func _ready() -> void:
	_ensure_built()
	_reset_locomotion(false)
	_apply_all()
	_anchor_locomotion()
	if _render_layer != 0 and _body != null:
		_set_layers_recursive(_body, _render_layer)


func _physics_process(delta: float) -> void:
	if not _built:
		return
	advance_locomotion(delta)


# ---------------------------------------------------------------------------
# Public API (all safe before add_child)
# ---------------------------------------------------------------------------

## info keys: `name` (or `callsign`), `suit_color` (Color or html string), `visor` (style id),
## `chassis` (robot body: "recon" default / "bulwark" / "searcher"; unknown -> "recon"), `alive`.
## Safe before add_child (stored, applied in _ready) and on a live avatar (chassis swap rebuilds
## the art root cleanly and re-applies every state).
func configure(info: Dictionary) -> void:
	if info == null:
		return
	if info.has("name"):
		var nm := str(info.get("name", ""))
		if nm != "":
			callsign = nm
	elif info.has("callsign"):
		var nm2 := str(info.get("callsign", ""))
		if nm2 != "":
			callsign = nm2
	if info.has("suit_color"):
		suit_color = _to_color(info.get("suit_color"), suit_color)
	if info.has("visor"):
		visor_style = _normalize_visor(str(info.get("visor", "standard")))
	chassis = _normalize_chassis(str(info.get("chassis", CHASSIS_DEFAULT)))
	if info.has("alive"):
		_alive = bool(info.get("alive", true))
	if not _built:
		return
	if _needs_art_rebuild():
		_rebuild_body_art()
	else:
		_apply_all()


## Current chassis key ("recon" / "bulwark" / "searcher").
func get_chassis() -> String:
	return chassis


## GLB id of the operator model actually loaded (`operator_body`, `operator_body_bulwark`,
## `operator_body_searcher`), or "" on the primitive fallback.
func get_art_model_id() -> String:
	return _art_model_id


## Live appearance update from a roster / profile dict (only present keys are applied):
## `name`/`callsign`, `suit_color`, `visor`, `chassis`, `alive`. Swaps the chassis model when it
## changed and re-applies tint, visor, flashlight, first-person trim/palette, radio, pitch and
## crouch without leaving stale nodes or breaking first-person view / shadows. Safe before build.
func apply_appearance(info: Dictionary) -> void:
	if info == null or info.is_empty():
		return
	if info.has("chassis"):
		chassis = _normalize_chassis(str(info.get("chassis", CHASSIS_DEFAULT)))
	if info.has("name"):
		var nm := str(info.get("name", ""))
		if nm != "":
			callsign = nm
	elif info.has("callsign"):
		var nm2 := str(info.get("callsign", ""))
		if nm2 != "":
			callsign = nm2
	if info.has("suit_color"):
		suit_color = _to_color(info.get("suit_color"), suit_color)
	if info.has("visor"):
		visor_style = _normalize_visor(str(info.get("visor", "standard")))
	if info.has("alive"):
		_alive = bool(info.get("alive", true))
	if not _built:
		return
	if _needs_art_rebuild():
		_rebuild_body_art()
	else:
		_apply_all()


## Switches the robot chassis live (`recon` / `bulwark` / `searcher`; unknown -> recon).
## Optionally also applies a suit colour and/or visor style in the same call. Returns true when a
## new art model was loaded (false when unchanged / primitive fallback).
func set_chassis(chassis_id: String, new_suit_color: Variant = null, new_visor_style: String = "") -> bool:
	chassis = _normalize_chassis(chassis_id)
	if new_suit_color != null:
		suit_color = _to_color(new_suit_color, suit_color)
	if new_visor_style != "":
		visor_style = _normalize_visor(new_visor_style)
	if not _built:
		return false
	if not _needs_art_rebuild():
		_apply_all()
		return false
	return _rebuild_body_art()


## Normalizes a chassis key or model id; unknown / empty input falls back to "recon".
func _normalize_chassis(raw: String) -> String:
	var s: String = raw.strip_edges().to_lower()
	if s.begins_with("operator_body"):
		s = s.substr("operator_body".length()).trim_prefix("_")
		if s == "":
			return CHASSIS_DEFAULT
	if CHASSIS_STYLES.has(s):
		return s
	return CHASSIS_DEFAULT


## GLB model id for a chassis key (ArtLibrary.operator_model_id when available).
func _chassis_model_id(chassis_key: String = "") -> String:
	var key: String = _normalize_chassis(chassis_key if chassis_key != "" else chassis)
	var lib: Script = _art_lib()
	if lib != null and lib.has_method("operator_model_id"):
		return str(lib.operator_model_id(key))
	if lib != null and not (lib.has_method("model")):
		return ART_OPERATOR_ID
	if key == CHASSIS_DEFAULT:
		return ART_OPERATOR_ID
	return "operator_body_" + key


## True when the loaded art root does not match the wanted chassis (or should be rebuilt).
func _needs_art_rebuild() -> bool:
	var lib: Script = _art_lib()
	if lib == null:
		return false   # art pack unavailable: stay on the primitive fallback
	if _art_root == null or not is_instance_valid(_art_root):
		return true
	return _art_model_id != _chassis_model_id(chassis)


func set_callsign(text: String) -> void:
	callsign = text
	if _built:
		_apply_callsign()


func set_suit_color(color: Variant, new_visor_style: String = "") -> void:
	suit_color = _to_color(color, suit_color)
	if new_visor_style != "":
		visor_style = _normalize_visor(new_visor_style)
	if _built:
		_apply_suit()
		_apply_visor()


func set_visor_style(style: String) -> void:
	visor_style = _normalize_visor(style)
	if _built:
		_apply_visor()


func set_flashlight(on: bool, range_m: float = 12.0) -> void:
	_flashlight_on = on
	_flashlight_range = maxf(1.0, range_m)
	if _built:
		_apply_flashlight()


## Battery lamp power 0..1 (clamped; non-finite -> 0). 1.0 keeps the full-battery tuning unchanged;
## lower values scale the avatar's own SpotLight3D energy, additive beam cone strength and lamp
## lens / warm-emitter emissives. `set_flashlight(on, range)` applies the current power.
func set_lamp_power(power: float) -> void:
	var p: float = clampf(power, 0.0, 1.0) if is_finite(power) else 0.0
	if is_equal_approx(p, _lamp_power):
		return
	_lamp_power = p
	if _built:
		_apply_flashlight()


func get_lamp_power() -> float:
	return _lamp_power


## Normalized brightness of this avatar's chest-lamp beam cone (0 = hidden/absent, 1 = full).
func get_lamp_cone_energy() -> float:
	var cone: Node3D = _lamp_cone
	if cone == null or not is_instance_valid(cone) or not cone.visible:
		return 0.0
	return _cone_brightness(cone)


## Current lamp lens emissive energy (active lens path: ArtFx LampLens / FP glow dome / primitive lens).
func get_lamp_lens_emission() -> float:
	if _art_root != null:
		if _fp_lens_glow_mat != null and _fp_body_view and not _first_person:
			return _fp_lens_glow_mat.emission_energy_multiplier
		var mats: Script = _art_mats()
		if mats != null:
			var m: Variant = mats.find_material(_art_root, "LampLens")
			if m is StandardMaterial3D:
				return (m as StandardMaterial3D).emission_energy_multiplier
		return 0.0
	if _lens_mat != null:
		return _lens_mat.emission_energy_multiplier
	return 0.0


## Current warm emitter dot emissive energy (ArtFx E_Warm; primitive falls back to the lens value).
func get_lamp_warm_emission() -> float:
	if _art_root != null:
		var mats: Script = _art_mats()
		if mats != null:
			var m: Variant = mats.find_material(_art_root, "E_Warm")
			if m is StandardMaterial3D:
				return (m as StandardMaterial3D).emission_energy_multiplier
		return 0.0
	return get_lamp_lens_emission()


## Current energy on this avatar's own chest SpotLight3D (hidden light is reported as its stored energy).
func get_lamp_light_energy() -> float:
	if _light != null and is_instance_valid(_light):
		return _light.light_energy
	return 0.0


## Compact lamp diagnostics snapshot for tests / HUD-free debugging.
func get_lamp_state() -> Dictionary:
	return {
		"power": _lamp_power,
		"on": _flashlight_on and _alive and _lamp_power > 0.0,
		"light_visible": _compute_light_visible(),
		"energy": get_lamp_light_energy(),
		"range": _flashlight_range,
		"cone_energy": get_lamp_cone_energy(),
		"lens_emission": get_lamp_lens_emission(),
		"warm_emission": get_lamp_warm_emission(),
	}


func set_crouched(crouched: bool) -> void:
	_crouched = crouched
	if _built:
		_apply_pose()


func set_first_person(hidden: bool) -> void:
	_first_person = hidden
	if _built:
		_apply_suit()
		_apply_pose()
		_apply_locomotion_pose(0.0)
		_apply_visibility()


func set_alive(alive: bool) -> void:
	var was: bool = _alive
	_alive = alive
	if _built:
		if alive != was or not alive:
			# Death / revive: stop the gait, drop to idle and settle the limbs at rest.
			_reset_locomotion(false)
			_apply_locomotion_pose(0.0)
		_apply_visibility()


func set_radio_indicator(on: bool) -> void:
	_radio_on = on
	if _built:
		_apply_radio()


## Optional helper used by remote proxies so the head follows network pitch.
func set_look_pitch(pitch: float) -> void:
	_look_pitch = clampf(pitch, -1.2, 1.2)
	_apply_head_pitch()


## Local first-person body view: keeps torso / pelvis / legs / left arm visible (so looking down
## reveals the suit and the chest lamp) while hiding the helmet and all visors that would clip the
## eye-level camera. The legacy `set_first_person(true)` still hides the whole body.
func set_first_person_view(enabled: bool) -> void:
	if _fp_body_view == enabled:
		return
	_fp_body_view = enabled
	if not _built:
		return
	if not enabled:
		_apply_visor()  # re-show the selected visor (fp view hides every visor mesh)
	_apply_suit()       # worn FP palette while in body view; suit colour again on exit
	_apply_pose()
	_apply_locomotion_pose(0.0)
	_apply_visibility()
	_apply_head_pitch()


func is_first_person_view() -> bool:
	return _fp_body_view


## Local first-person body crouch blend (0 = standing FP pose, 1 = crouched FP pose). The
## PlayerController drives this every frame from the camera eye progress so the visible FP body
## drops/leans in lockstep with the camera (no snap through the camera during crouch/stand).
## Only affects the local first-person body pose; remote / Mimic full-body crouch uses
## `set_crouched()` + the locomotion crouch blend.
func set_fp_crouch_blend(blend: float) -> void:
	var b: float = clampf(blend, 0.0, 1.0) if is_finite(blend) else 0.0
	if is_equal_approx(b, _fp_crouch_blend):
		return
	_fp_crouch_blend = b
	if _built:
		_apply_pose()


func get_fp_crouch_blend() -> float:
	return _fp_crouch_blend


## Local first-person: hide the body's right arm while the viewmodel hand holds the equipped item
## (avoids duplicating the arm on screen). With no item selected the natural body arms stay visible.
func set_viewmodel_active(active: bool) -> void:
	if _viewmodel_active == active:
		return
	_viewmodel_active = active
	if _built:
		_apply_visibility()


## Local player: the avatar's own SpotLight3D stays hidden; PlayerController owns the chest-origin
## beam aimed with the camera. Lamp-lens / emitter emissive still follows `set_flashlight()`.
func set_external_flashlight(enabled: bool) -> void:
	_external_flashlight = enabled
	if _built:
		_apply_flashlight()
		_apply_visibility()


## Rest-pose avatar-space position of the flashlight origin (chest lamp lens when available).
func get_lamp_lens_position() -> Vector3:
	return _lamp_lens_pos


## Current flashlight origin in avatar space: the live chest-lamp lens, transformed by the body
## pose (crouch drop/lean and the first-person body offset). In first-person body view the FP-only
## lamp stand-off and upward tilt are included, so the external beam origin stays on the lens.
func get_current_lamp_position() -> Vector3:
	if _body != null and is_instance_valid(_body):
		var local: Vector3 = _lamp_lens_pos
		if _art_lamp != null and is_instance_valid(_art_lamp) and _lamp_source == ART_CHEST_LAMP:
			local = _art_lamp.transform * _lamp_lens_in_lamp
		return _body.transform * local
	return _lamp_lens_pos


## "operator_chest_lamp" | "operator_shoulder_lamp" (legacy asset) | "fallback" (primitive/no lamp).
func get_lamp_source() -> String:
	return _lamp_source


func get_lamp_node() -> Node3D:
	return _art_lamp


func is_first_person() -> bool:
	return _first_person


func is_crouched() -> bool:
	return _crouched


func is_alive() -> bool:
	return _alive


func is_flashlight_on() -> bool:
	return _flashlight_on


func get_visor_style() -> String:
	return visor_style


func get_flashlight_node() -> SpotLight3D:
	return _light


## Legacy accessor kept for callers / tests: floating callsign nameplates were removed from
## players (local, remote and Mimic alike), so this always returns null. Never null-throws.
func get_nameplate_node() -> Label3D:
	return _nameplate


## True when the Blender `operator_body` GLB is driving the visuals (false = primitive fallback).
func is_using_art_model() -> bool:
	return _art_root != null and is_instance_valid(_art_root)


## The instantiated `operator_body` GLB root (child of `_body`), or null on the primitive fallback.
func get_art_root() -> Node3D:
	return _art_root


func get_body_node() -> Node3D:
	return _body


# ---------------------------------------------------------------------------
# Art pack script lookup (dynamic, cached, fails soft)
# ---------------------------------------------------------------------------

static func _art_lib() -> Script:
	if not _art_lib_checked:
		_art_lib_checked = true
		if ResourceLoader.exists(ART_LIBRARY_PATH):
			var res: Resource = load(ART_LIBRARY_PATH)
			if res is Script:
				_art_lib_cache = res as Script
	return _art_lib_cache


static func _art_mats() -> Script:
	if not _art_mats_checked:
		_art_mats_checked = true
		if ResourceLoader.exists(ART_MATERIALS_PATH):
			var res: Resource = load(ART_MATERIALS_PATH)
			if res is Script:
				_art_mats_cache = res as Script
	return _art_mats_cache


## Art FX library (`ArtFx` in scripts/art/fx_library.gd) - optional, fails soft (null -> the
## avatar uses its built-in additive cone mesh instead).
static func _art_fx() -> Script:
	if not _art_fx_checked:
		_art_fx_checked = true
		if ResourceLoader.exists(ART_FX_PATH):
			var res: Resource = load(ART_FX_PATH)
			if res is Script:
				_art_fx_cache = res as Script
	return _art_fx_cache


## Invokes a static ArtFx helper by matching its declared parameter names against `args_by_name`,
## so optional parameters / renamed extras in the FX library never break this bridge. Returns
## [called: bool, value: Variant] - `called` is true whenever the method was invoked (even if it
## returns void / null); false when the method is missing or a required argument is unknown.
static func _fx_call(fx: Script, method: String, args_by_name: Dictionary) -> Array:
	if fx == null:
		return [false, null]
	for md in fx.get_script_method_list():
		if str(md.get("name", "")) != method:
			continue
		var margs: Array = md.get("args", [])
		var defaults: Array = md.get("default_args", [])
		var required: int = margs.size() - defaults.size()
		var call_args: Array = []
		for i in margs.size():
			var aname: String = str((margs[i] as Dictionary).get("name", ""))
			if args_by_name.has(aname):
				call_args.append(args_by_name[aname])
			elif i < required:
				return [false, null]
			else:
				break
		return [true, fx.callv(method, call_args)]
	return [false, null]


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_build_materials()
	_build_body()


func _build_materials() -> void:
	# Primitive-path materials (unused when the GLB operator is active).
	_suit_mat = _make_mat(suit_color, 0.62, 0.18)
	_suit_dark_mat = _make_mat(suit_color.darkened(0.32), 0.7, 0.22)
	_trim_mat = _make_mat(Color(0.075, 0.085, 0.105), 0.78, 0.35)
	_visor_mat = _make_mat(Color(0.05, 0.08, 0.1), 0.2, 0.1, VISOR_COLORS["standard"], 2.6)
	_lens_mat = _make_mat(Color(0.28, 0.26, 0.2), 0.3, 0.1, Color(1.0, 0.93, 0.74), 0.0)
	_radio_mat = _make_mat(Color(0.08, 0.16, 0.1), 0.4, 0.1, Color(0.25, 1.0, 0.45), 0.0)


func _build_body() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	# Preferred visual: Blender art-pack operator GLB. Falls back to the primitive humanoid
	# when the art library or the model is unavailable.
	_art_root = _create_art_body()
	if _art_root != null:
		_build_art_rig()
	else:
		_build_primitive_body()
	# No floating nameplate is built: identity is visual-only (chassis / paint / visor / lamp).


## Instantiates the robot chassis GLB for `chassis` through ArtLibrary (dynamic). Tries
## `operator_model(chassis)` (or `model(operator_model_id(chassis))`), falls back to the recon
## `operator_body` when a variant GLB is missing/broken, and returns null (primitive fallback)
## when the art pack itself is unavailable. Sets `_art_model_id` to what was actually loaded.
func _create_art_body() -> Node3D:
	var lib: Script = _art_lib()
	if lib == null:
		return null
	var want_id: String = _chassis_model_id(chassis)
	var raw: Variant = null
	if lib.has_method("model"):
		raw = lib.model(want_id)
	elif lib.has_method("operator_model"):
		raw = lib.operator_model(chassis)
	if not (raw is Node3D) and want_id != ART_OPERATOR_ID and lib.has_method("model"):
		# Chassis GLB missing/broken -> fall back to the recon robot model.
		raw = lib.model(ART_OPERATOR_ID)
		want_id = ART_OPERATOR_ID
	if not (raw is Node3D):
		return null
	var model: Node3D = raw as Node3D
	model.position = Vector3.ZERO
	model.rotation = Vector3.ZERO
	model.scale = Vector3.ONE
	_art_model_id = want_id
	return model


## Rebuilds the body visuals for the current `chassis` (live chassis switch / appearance change).
## Frees the previous art root or primitive nodes, builds the matching model (or primitive
## fallback) and re-applies every state so nothing stale survives (tint, visor, flashlight + glow
## dome, FP trim/palette, radio LEDs, head pitch, crouch, visibility/shadows/render layers).
func _rebuild_body_art() -> bool:
	if not _built or _body == null:
		return false
	_free_body_visual_children()
	_reset_locomotion(false)
	_art_root = _create_art_body()
	if _art_root != null:
		_build_art_rig()
	else:
		_art_model_id = ""
		_build_primitive_body()
	_apply_all()
	_anchor_locomotion()
	# Fresh meshes default to render layer 1; restore the local first-person layer (2) when the
	# avatar is a local FP body so the new chassis is still lit by the camera fill light only.
	if _render_layer != 0:
		_set_layers_recursive(_body, _render_layer)
	return _art_root != null


## Frees the current visual children of `_body` (old art root, primitive limbs, head pivot, FP
## glow dome) while keeping the avatar-owned `_light` node (re-parented to `_body` if needed).
func _free_body_visual_children() -> void:
	if _body == null:
		return
	if _light != null and is_instance_valid(_light) and _light.get_parent() != null and _light.get_parent() != _body:
		var lp: Node = _light.get_parent()
		lp.remove_child(_light)
		_body.add_child(_light)
	for c in _body.get_children():
		if c == _light:
			continue
		if c is Node3D:
			(c as Node3D).visible = false
		c.queue_free()
	_art_root = null
	_art_helmet = null
	_art_arm_r = null
	_art_torso = null
	_art_lamp = null
	_art_lamp_rest = Transform3D.IDENTITY
	_fp_lens_glow = null
	_fp_lens_glow_mat = null
	_art_visor_nodes.clear()
	_art_visor_rest.clear()
	_fp_mat_backup.clear()
	_head_pivot = null
	_visor_container = null
	_lens_mi = null
	_radio_mi = null
	_shadows_off = false
	# The articulated art parts belonged to the freed root: drop the cached locomotion rig.
	_loc_rig.clear()
	_loc_rest_pos.clear()
	_loc_rest_rot.clear()
	_loc_has_rig = false
	_loc_helm_sway_y = 0.0
	_loc_helm_sway_z = 0.0
	_loc_helm_offset = Vector3.ZERO


## Ensures `_light` is a child of `parent` at `local_pos` with identity rotation (reused across
## chassis rebuilds so the SpotLight3D identity / tuning is preserved).
func _attach_light_to(parent: Node, local_pos: Vector3) -> void:
	if parent == null:
		return
	if _light == null or not is_instance_valid(_light):
		_light = _make_flashlight()
	var lp: Node = _light.get_parent()
	if lp != parent:
		if lp != null:
			lp.remove_child(_light)
		parent.add_child(_light)
	_light.position = local_pos
	_light.rotation = Vector3(_lamp_aim_pitch, 0.0, 0.0)


## ---- Chest-lamp beam cone + aim (Expansion M1) ------------------------------------------------
## Returns the chest-lamp additive beam cone (creating it on first use) and re-parents it under
## `anchor` when given - the node whose -Z axis is the beam direction (the avatar's own `_light`
## for remote / Mimic avatars, or the local player controller's camera-aimed chest light).
## Uses ArtFx.make_lamp_cone(length, angle, color) when the FX library provides a matching helper;
## otherwise builds the built-in subtle additive cone mesh. Returns null only if neither exists.
func get_lamp_cone(anchor: Node = null) -> Node3D:
	if _lamp_cone == null or not is_instance_valid(_lamp_cone):
		_lamp_cone = _create_lamp_cone()
	if _lamp_cone == null:
		return null
	var target: Node = anchor
	if target == null and _light != null and is_instance_valid(_light):
		target = _light
	if target != null and is_instance_valid(target) and _lamp_cone.get_parent() != target:
		var lp: Node = _lamp_cone.get_parent()
		if lp != null:
			lp.remove_child(_lamp_cone)
		target.add_child(_lamp_cone)
	if _lamp_cone is GeometryInstance3D:
		(_lamp_cone as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_apply_cone_shape(_lamp_cone, _flashlight_range)
	_lamp_cone_range_applied = maxf(1.0, _flashlight_range)
	return _lamp_cone


## True when the chest-lamp cone comes from ArtFx (false = built-in fallback mesh).
func is_using_art_lamp_cone() -> bool:
	return _cone_is_art and _lamp_cone != null and is_instance_valid(_lamp_cone)


## The chest-lamp cone node (or null before it has been created).
func get_lamp_cone_node() -> Node3D:
	return _lamp_cone


## Shows / hides the chest-lamp beam cone and scales its strength with the lamp power (ArtFx
## `energy` shader parameter/meta when the cone is an ArtFx cone, fallback albedo alpha otherwise;
## plus plain node visibility so every path toggles instantly). At power 1.0 the cone is identical
## to the original full-battery setup; at 0 it is hidden/zero.
func set_lamp_cone_enabled(enabled: bool, cone: Node3D = null) -> void:
	var c: Node3D = cone if cone != null else _lamp_cone
	if c == null or not is_instance_valid(c):
		return
	var energy: float = _lamp_power if enabled else 0.0
	if _cone_is_art:
		var fx: Script = _art_fx()
		_fx_call(fx, "set_lamp_cone_enabled", {
			"cone": c, "node": c, "mesh": c, "lamp_cone": c,
			"enabled": enabled, "on": enabled, "active": enabled, "visible": enabled, "value": enabled,
			"energy": energy, "intensity": energy, "power": energy,
		})
	else:
		var mi: MeshInstance3D = c as MeshInstance3D
		if mi != null and mi.material_override is StandardMaterial3D:
			var sm: StandardMaterial3D = mi.material_override as StandardMaterial3D
			sm.albedo_color = Color(LAMP_CONE_COLOR.r, LAMP_CONE_COLOR.g, LAMP_CONE_COLOR.b, LAMP_CONE_ALPHA * energy)
	c.visible = enabled


## Normalized cone brightness 0..1 from the live cone node (ArtFx `art_cone_energy` meta, or the
## fallback additive material's alpha relative to LAMP_CONE_ALPHA).
func _cone_brightness(cone: Node3D) -> float:
	if cone == null or not is_instance_valid(cone):
		return 0.0
	if _cone_is_art or bool(cone.get_meta("art_lamp_cone", false)):
		return clampf(float(cone.get_meta("art_cone_energy", 0.0)), 0.0, 4.0)
	var mi: MeshInstance3D = cone as MeshInstance3D
	if mi != null and mi.material_override is StandardMaterial3D:
		return clampf((mi.material_override as StandardMaterial3D).albedo_color.a / maxf(0.0001, LAMP_CONE_ALPHA), 0.0, 1.0)
	return 0.0


## Retunes the cone length / angle to the current lamp range (upgrades change the beam length).
## Skipped when the avatar's own cone was already built/scaled for `range_m` (only visibility /
## brightness need updating then - avoids rebuilding the ArtFx mesh on every state/battery tick).
func update_lamp_cone_range(range_m: float, cone: Node3D = null) -> void:
	var c: Node3D = cone if cone != null else _lamp_cone
	if c == null or not is_instance_valid(c):
		return
	if not is_finite(range_m):
		return
	var r: float = maxf(1.0, range_m)
	if c == _lamp_cone and is_equal_approx(r, _lamp_cone_range_applied):
		return
	_apply_cone_shape(c, r)
	if c == _lamp_cone:
		_lamp_cone_range_applied = r


## Aims the avatar's own chest lamp (and its cone, a child of `_light`) from a look pitch clamped
## to the same range as the local beam (-35..+42 deg). Remote proxies call this with the synced
## look pitch on every state apply; Mimic copies get the same API / cone with the default aim.
func set_light_aim(pitch: float) -> void:
	_lamp_aim_pitch = clampf(pitch, LAMP_AIM_PITCH_MIN, LAMP_AIM_PITCH_MAX) if is_finite(pitch) else 0.0
	if _light != null and is_instance_valid(_light):
		_light.rotation = Vector3(_lamp_aim_pitch, 0.0, 0.0)


func get_light_aim_pitch() -> float:
	return _lamp_aim_pitch


func _create_lamp_cone() -> Node3D:
	_cone_is_art = false
	var length: float = clampf(_flashlight_range, 1.0, 80.0)
	var fx: Script = _art_fx()
	if fx != null:
		var made_res: Array = _fx_call(fx, "make_lamp_cone", {
			"light_range": length, "length": length, "length_m": length, "range": length, "range_m": length,
			"max_range": length, "dist": length, "distance": length, "reach": length,
			"angle": LAMP_CONE_ANGLE_DEG, "angle_deg": LAMP_CONE_ANGLE_DEG,
			"cone_angle": LAMP_CONE_ANGLE_DEG, "cone_angle_deg": LAMP_CONE_ANGLE_DEG,
			"color": LAMP_CONE_COLOR, "tint": LAMP_CONE_COLOR, "warm": LAMP_CONE_COLOR,
			"energy": 1.0, "intensity": 1.0, "alpha": LAMP_CONE_ALPHA,
		})
		var made: Variant = made_res[1] if bool(made_res[0]) else null
		if made is Node3D:
			var art_cone: Node3D = made as Node3D
			art_cone.name = "ChestLampCone"
			art_cone.set_meta("lamp_cone_built_range", length)
			if art_cone is GeometryInstance3D:
				(art_cone as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_cone_is_art = true
			return art_cone
	var fb: MeshInstance3D = _build_fallback_lamp_cone()
	if fb != null:
		_apply_cone_shape(fb, length)
	return fb


## Built-in fallback cone (used when ArtFx / its chest-lamp cone helper is unavailable): a subtle
## additive frustum along -Z, unit length / unit far radius, vertex-alpha fading from the lens to
## the far end. Unshaded, no shadows, no depth write (never occludes); `_apply_cone_shape` scales
## it to (tan(angle/2)*range, tan(angle/2)*range, range).
func _build_fallback_lamp_cone() -> MeshInstance3D:
	var segs: int = 20
	var rings: Array = [
		{"z": -0.03, "r": 0.03, "a": 1.0},
		{"z": -0.55, "r": 0.56, "a": 0.5},
		{"z": -1.0, "r": 1.0, "a": 0.0},
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for ring in rings:
		var z: float = float((ring as Dictionary)["z"])
		var r: float = float((ring as Dictionary)["r"])
		var a: float = float((ring as Dictionary)["a"])
		for s in segs:
			var ang: float = TAU * float(s) / float(segs)
			var cx: float = cos(ang)
			var cy: float = sin(ang)
			verts.append(Vector3(cx * r, cy * r, z))
			norms.append(Vector3(cx, cy, 0.0).normalized())
			cols.append(Color(LAMP_CONE_COLOR.r, LAMP_CONE_COLOR.g, LAMP_CONE_COLOR.b, a))
	for ring_i in rings.size() - 1:
		var base0: int = ring_i * segs
		var base1: int = (ring_i + 1) * segs
		for s in segs:
			var s2: int = (s + 1) % segs
			idx.append(base0 + s)
			idx.append(base1 + s)
			idx.append(base1 + s2)
			idx.append(base0 + s)
			idx.append(base1 + s2)
			idx.append(base0 + s2)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.resource_name = "LampConeFallback"
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(LAMP_CONE_COLOR.r, LAMP_CONE_COLOR.g, LAMP_CONE_COLOR.b, LAMP_CONE_ALPHA)
	mat.disable_receive_shadows = true
	mat.disable_fog = true
	mat.metallic = 0.0
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.name = "ChestLampCone"
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = 2   # matches ArtFx.CONE_RENDER_LAYER (render layer 2: viewmodel-safe / no fill-light blowout)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.set_meta("lamp_cone_fallback", true)
	return mi


func _apply_cone_shape(cone: Node3D, range_m: float) -> void:
	var length: float = clampf(range_m, 1.0, 80.0)
	if _cone_is_art:
		var fx: Script = _art_fx()
		var upd: Array = _fx_call(fx, "update_lamp_cone", {
			"cone": cone, "node": cone, "mesh": cone, "lamp_cone": cone,
			"light_range": length, "length": length, "length_m": length, "range": length, "range_m": length, "max_range": length,
			"angle": LAMP_CONE_ANGLE_DEG, "angle_deg": LAMP_CONE_ANGLE_DEG,
			"cone_angle": LAMP_CONE_ANGLE_DEG, "cone_angle_deg": LAMP_CONE_ANGLE_DEG,
			"energy": 1.0, "intensity": 1.0, "alpha": LAMP_CONE_ALPHA,
			"color": LAMP_CONE_COLOR, "tint": LAMP_CONE_COLOR,
		})
		if bool(upd[0]):
			return
		if bool(cone.get_meta("art_lamp_cone", false)):
			# Built by ArtFx (it carries ArtFx's own metadata) but the update helper signature no
			# longer matches: leave its absolute-length mesh at the range it was built for.
			return
		# Non-ArtFx custom cone: scale uniformly relative to the range it was built for.
		var built_range: float = float(cone.get_meta("lamp_cone_built_range", LAMP_CONE_RANGE_REF))
		var s: float = maxf(0.05, length / maxf(0.1, built_range))
		cone.scale = Vector3.ONE * s
		return
	var radius: float = length * tan(deg_to_rad(LAMP_CONE_ANGLE_DEG * 0.5))
	cone.scale = Vector3(radius, radius, length)


## Remote / Mimic avatars: keep the additive cone in sync with the avatar's own chest light.
## (The local player's cone is driven by PlayerController under its camera-aimed chest light.)
func _apply_lamp_cone() -> void:
	if _external_flashlight:
		return
	var cone: Node3D = get_lamp_cone(null)
	if cone == null:
		return
	update_lamp_cone_range(_flashlight_range, cone)
	set_lamp_cone_enabled(_compute_light_visible(), cone)


## ---- Listener feeding / dismemberment debris (victim side) -------------------------------------
## Builds free-standing debris pieces for the robot's body under `parent` (in `parent_world_xf`
## space, so they appear exactly where the victim stood / crouched / faced): Helmet (with the
## selected visor), Torso, Pelvis, Backpack, ChestLamp, ArmL, ArmR, LegL, LegR. Each piece is a
## Node3D pivot at the piece's visual centre, geometry baked in place, meta "dismember_kind" +
## "dismember_radius". Art GLB parts are duplicated (procedural fallback body parts when the art
## pack is missing, box stand-ins when even those are absent) and every material is duplicated per
## debris piece - the live avatar's tinted / restyled look carries over, and changing the debris
## (fade / shrink) never touches the live avatar's materials. The source avatar is hidden
## (`set_alive(false)`) so no live duplicate remains; `set_alive(true)` restores it.
func build_dismember_parts(parent: Node3D, parent_world_xf: Transform3D = Transform3D.IDENTITY) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if parent == null or not is_instance_valid(parent):
		return out
	if not _built:
		_ensure_built()
	if _body == null:
		return out
	var p_world: Transform3D = parent_world_xf
	if parent.is_inside_tree():
		p_world = parent.global_transform
	var body_world: Transform3D = _body.global_transform if _body.is_inside_tree() else global_transform * _body.transform
	var body_to_parent: Transform3D = p_world.affine_inverse() * body_world
	var mat_cache: Dictionary = {}
	for def in DISMEMBER_PART_DEFS:
		var kind: String = str((def as Dictionary)["kind"])
		var piece_name: String = "Dismember_%s" % str((def as Dictionary)["name"])
		var sources: Array[Node3D] = _dismember_sources_for(kind)
		var piece: Node3D = null
		if not sources.is_empty():
			piece = _clone_dismember_piece(kind, piece_name, sources, body_to_parent, mat_cache)
		if piece == null:
			piece = _build_fallback_dismember_piece(kind, piece_name, body_to_parent)
		if piece == null:
			continue
		piece.name = piece_name
		parent.add_child(piece)
		out.append(piece)
	# Hide the source avatar: only the torn-apart debris stays on screen.
	set_alive(false)
	return out


## Source nodes (art GLB parts, or procedural body nodes) that make up piece `kind`.
func _dismember_sources_for(kind: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if _art_root != null and is_instance_valid(_art_root):
		var lib: Script = _art_lib()
		var names: Array = DISMEMBER_ART_PARTS.get(kind, []) as Array
		for nm_v in names:
			var found: Node3D = null
			if lib != null and lib.has_method("find_part"):
				var raw: Variant = lib.find_part(_art_root, str(nm_v))
				if raw is Node3D:
					found = raw as Node3D
			else:
				found = _art_root.find_child(str(nm_v), true, false) as Node3D
			if found != null:
				out.append(found)
				break
		if kind == "helmet":
			# Bundle the selected visor with the helmet (only the one that is on the live robot).
			var visors: Dictionary = {}
			if lib != null and lib.has_method("parts_with_prefix"):
				var raw_v: Variant = lib.parts_with_prefix(_art_root, "operator_visor_")
				if raw_v is Dictionary:
					visors = raw_v as Dictionary
			if visors.is_empty():
				for c in _art_root.get_children():
					if c is Node3D and str(c.name).begins_with("operator_visor_"):
						visors[str(c.name)] = c
			var picked: Node3D = null
			for key in visors.keys():
				var vn: Node3D = visors[key] as Node3D
				if vn != null and vn.visible:
					picked = vn
					break
			if picked == null:
				picked = visors.get("operator_visor_" + _normalize_visor(visor_style), null) as Node3D
			if picked == null and not visors.is_empty():
				picked = visors[visors.keys()[0]] as Node3D
			if picked != null:
				out.append(picked)
		return out
	# Procedural fallback body (no art pack): direct children of `_body`, head under `_head_pivot`.
	if kind == "helmet":
		if _head_pivot != null and is_instance_valid(_head_pivot):
			for nm in DISMEMBER_PRIMITIVE_HEAD:
				var hn: Node = _head_pivot.get_node_or_null(NodePath(nm))
				if hn is Node3D:
					out.append(hn as Node3D)
		return out
	var prim_names: Array = DISMEMBER_PRIMITIVE_PARTS.get(kind, []) as Array
	for nm_v in prim_names:
		var key: String = str(nm_v)
		var n: Node = null
		if _head_pivot != null and is_instance_valid(_head_pivot):
			n = _head_pivot.get_node_or_null(NodePath(key))
		if n == null:
			n = _body.get_node_or_null(NodePath(key))
		if n is Node3D:
			out.append(n as Node3D)
	return out


## Duplicates `sources` into one debris-pivot node at their combined visual centre.
func _clone_dismember_piece(kind: String, piece_name: String, sources: Array[Node3D], body_to_parent: Transform3D, mat_cache: Dictionary) -> Node3D:
	var clones: Array[Node3D] = []
	var xfs: Array[Transform3D] = []
	for src in sources:
		if src == null or not is_instance_valid(src):
			continue
		var dup: Node3D = src.duplicate() as Node3D
		if dup == null:
			continue
		_strip_dismember_clone(dup)
		clones.append(dup)
		xfs.append(body_to_parent * _local_xf_in(src, _body))
	if clones.is_empty():
		return null
	# Combined AABB in parent space -> pivot at the piece's visual centre so it tumbles naturally.
	var union_box := AABB()
	var has_box := false
	for i in clones.size():
		var local_boxes: Array = []
		_collect_clone_aabbs(clones[i], Transform3D.IDENTITY, local_boxes)
		for b in local_boxes:
			var box: AABB = xfs[i] * (b as AABB)
			if not has_box:
				union_box = box
				has_box = true
			else:
				union_box = union_box.merge(box)
	var pivot_pos: Vector3 = union_box.get_center() if has_box else xfs[0].origin
	var pivot_xf := Transform3D(Basis.IDENTITY, pivot_pos)
	var pivot_inv: Transform3D = pivot_xf.affine_inverse()
	var pivot := Node3D.new()
	pivot.name = piece_name
	pivot.transform = pivot_xf
	pivot.set_meta("dismember_kind", kind)
	pivot.set_meta("dismember_radius", clampf((union_box.size * 0.5).length() if has_box else 0.25, 0.08, 0.9))
	for i in clones.size():
		var clone: Node3D = clones[i]
		clone.transform = pivot_inv * xfs[i]
		clone.visible = true
		pivot.add_child(clone)
		_clone_materials_independent(clone, mat_cache)
	return pivot


## Removes helper nodes that must never be duplicated into debris (lamp cone, FP lens dome, light,
## nameplate).
func _strip_dismember_clone(dup: Node3D) -> void:
	for c in dup.get_children():
		var nm: String = str(c.name)
		if nm == "FPLensGlow" or nm == "Flashlight" or nm.begins_with("ChestLampCone") or c is Light3D or c is Label3D:
			dup.remove_child(c)
			c.free()


## Transform of `node` relative to ancestor `ancestor` (ancestor's own transform excluded).
func _local_xf_in(node: Node3D, ancestor: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	var guard := 0
	while cur != null and cur != ancestor and guard < 64:
		guard += 1
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## AABBs of all meshes under `node`, expressed in the coordinate space of `xf`'s origin (the clone
## root). `xf` starts as identity at the clone root and accumulates child transforms. The box is
## computed from the mesh vertex arrays (not MeshInstance3D.get_aabb, which queries the rendering
## server and is noisy under the headless dummy renderer).
func _collect_clone_aabbs(node: Node, xf: Transform3D, out: Array) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var box: AABB = _dismember_mesh_aabb(mi.mesh)
			if box.size.length_squared() > 0.0:
				out.append(xf * box)
	for c in node.get_children():
		if c is Node3D:
			_collect_clone_aabbs(c, xf * (c as Node3D).transform, out)


func _dismember_mesh_aabb(mesh: Mesh) -> AABB:
	if mesh == null:
		return AABB()
	var has_box := false
	var box := AABB()
	for s in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not (verts is PackedVector3Array):
			continue
		for v in (verts as PackedVector3Array):
			if not has_box:
				box = AABB(v, Vector3.ZERO)
				has_box = true
			else:
				box = box.expand(v)
	return box if has_box else AABB()


## Installs independent (duplicated) materials on every surface of the debris clone so the live
## avatar's overrides are untouched (tint preserved via get_active_material; shared per debris
## via `mat_cache` keyed by the source material instance).
func _clone_materials_independent(root: Node, mat_cache: Dictionary) -> void:
	for mi in _dismember_mesh_instances(root):
		if mi.material_override != null:
			# material_override supersedes per-surface materials: duplicate it (procedural body).
			var ov: Material = mi.material_override
			var okey: int = ov.get_instance_id()
			var dup_ov: Material = mat_cache.get(okey, null) as Material
			if dup_ov == null:
				dup_ov = ov.duplicate() as Material
				if dup_ov != null:
					dup_ov.resource_name = ov.resource_name
					mat_cache[okey] = dup_ov
			if dup_ov != null:
				mi.material_override = dup_ov
			continue
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var active: Material = mi.get_active_material(i)
			if active == null:
				continue
			var key: int = active.get_instance_id()
			var dup_mat: Material = mat_cache.get(key, null) as Material
			if dup_mat == null:
				dup_mat = active.duplicate() as Material
				if dup_mat != null:
					dup_mat.resource_name = active.resource_name
					mat_cache[key] = dup_mat
			if dup_mat != null:
				mi.set_surface_override_material(i, dup_mat)


func _dismember_mesh_instances(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for c in node.get_children():
		out.append_array(_dismember_mesh_instances(c))
	return out


## Procedural box stand-in for a piece (only when neither art nor primitive body parts exist).
func _build_fallback_dismember_piece(kind: String, piece_name: String, body_to_parent: Transform3D) -> Node3D:
	var spec: Dictionary = DISMEMBER_FALLBACK_BOXES.get(kind, {}) as Dictionary
	if spec.is_empty():
		return null
	var size: Vector3 = spec.get("size", Vector3(0.2, 0.2, 0.2)) as Vector3
	var centre: Vector3 = body_to_parent * (spec.get("centre", Vector3.ZERO) as Vector3)
	var mi := MeshInstance3D.new()
	mi.name = "FallbackPart"
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Suit_Base"
	var glow: bool = bool(spec.get("glow", false))
	mat.albedo_color = Color(1.0, 0.74, 0.44, 1.0) if glow else suit_color
	mat.roughness = 0.6
	mat.metallic = 0.2
	if glow:
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.72, 0.4, 1.0)
		mat.emission_energy_multiplier = 1.4
	mi.material_override = mat
	var pivot := Node3D.new()
	pivot.name = piece_name
	pivot.transform = Transform3D(Basis.IDENTITY, centre)
	pivot.set_meta("dismember_kind", kind)
	pivot.set_meta("dismember_radius", clampf(size.length() * 0.5, 0.08, 0.9))
	pivot.set_meta("dismember_fallback", true)
	pivot.add_child(mi)
	return pivot


## Sets the render layer bit(s) of every GeometryInstance3D in the avatar (local first-person body
## uses bit 2 so the camera's fill light lights it without brightening the world). Stored so a
## live chassis rebuild puts the fresh meshes on the same layer.
func set_render_layer(layer_bit: int) -> void:
	_render_layer = layer_bit
	if _body != null and is_instance_valid(_body):
		_set_layers_recursive(_body, layer_bit)


func _set_layers_recursive(node: Node, layer_bit: int) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).layers = layer_bit
	for c in node.get_children():
		_set_layers_recursive(c, layer_bit)


## Art path: attach the GLB under `_body`, cache head/visor pivots, attach the flashlight light
## at the chest lamp lens (`operator_chest_lamp`; legacy `operator_shoulder_lamp` fallback).
func _build_art_rig() -> void:
	_art_root.name = "ArtRoot"
	_body.add_child(_art_root)
	var lib: Script = _art_lib()

	# Head pitch is applied by rotating the helmet part (neck pivot) and the visible visor
	# meshes around the same neck pivot; cache their rest transforms.
	_art_helmet = null
	_art_arm_r = null
	_art_torso = null
	_art_lamp = null
	_art_lamp_rest = Transform3D.IDENTITY
	_fp_lens_glow = null
	_fp_lens_glow_mat = null
	_lamp_source = "fallback"
	_lamp_lens_pos = ART_CHEST_LAMP_LENS_REST
	_art_visor_nodes.clear()
	_art_visor_rest.clear()
	if lib != null:
		var helm_raw: Variant = lib.find_part(_art_root, "operator_helmet")
		if helm_raw is Node3D:
			_art_helmet = helm_raw as Node3D
			_art_helmet_rest = _art_helmet.transform
		var arm_raw: Variant = lib.find_part(_art_root, "operator_arm_r")
		if arm_raw is Node3D:
			_art_arm_r = arm_raw as Node3D
		var torso_raw: Variant = lib.find_part(_art_root, "operator_torso")
		if torso_raw is Node3D:
			_art_torso = torso_raw as Node3D
		var visors_raw: Variant = lib.parts_with_prefix(_art_root, "operator_visor_")
		if visors_raw is Dictionary:
			var visors: Dictionary = visors_raw as Dictionary
			for key in visors.keys():
				var v: Node3D = visors[key] as Node3D
				if v != null:
					_art_visor_nodes[str(key)] = v
					_art_visor_rest[str(key)] = v.transform
		# Primary lamp: chest-mounted `operator_chest_lamp`; fall back to the legacy shoulder lamp.
		var lamp_raw: Variant = lib.find_part(_art_root, ART_CHEST_LAMP)
		if lamp_raw is Node3D:
			_art_lamp = lamp_raw as Node3D
			_art_lamp_rest = _art_lamp.transform
			_lamp_source = ART_CHEST_LAMP
			_lamp_lens_in_lamp = _lamp_lens_local(lib, _art_lamp, ART_CHEST_LAMP)
			_lamp_lens_pos = _art_lamp.transform * _lamp_lens_in_lamp
			_build_fp_lens_glow(lib)
		else:
			var legacy_raw: Variant = lib.find_part(_art_root, ART_CHEST_LAMP_LEGACY)
			if legacy_raw is Node3D:
				_art_lamp = legacy_raw as Node3D
				_art_lamp_rest = _art_lamp.transform
				_lamp_source = ART_CHEST_LAMP_LEGACY
				_lamp_lens_in_lamp = _lamp_lens_local(lib, _art_lamp, ART_CHEST_LAMP_LEGACY)
				_lamp_lens_pos = _art_lamp.transform * _lamp_lens_in_lamp

	# SpotLight3D: origin at the chest lamp lens (avatar space, facing -Z). Remote proxies / Mimic
	# show this beam directly; the local player switches the avatar to external-flashlight mode
	# and owns the camera-aimed beam from the same chest lens. `_light` is created once and reused
	# across live chassis rebuilds.
	_attach_light_to(_body, _lamp_lens_pos)
	# Cache the articulated locomotion parts (legs + shin knees, arms + forearm elbows, torso,
	# pelvis, helmet, backpack) with their per-chassis rest transforms.
	_cache_locomotion_rig(lib)


## FP-only domed lens cap on the chest lamp. In first-person body view the real `LampLens` disc
## faces -Z (away from the wearer's eye), so the lit lens could never be seen when looking down.
## This flattened dome sits on the lamp's lens face and brightens with `set_flashlight`
## (dark glass when off, warm emissive when on). The FP lamp tilt/stand-off brings that face into
## view when looking down, so the lit chest lamp reads from above.
## Shown only in first-person body view; remote / Mimic full-body avatars never see it.
func _build_fp_lens_glow(lib: Script) -> void:
	if _art_lamp == null or not is_instance_valid(_art_lamp):
		return
	var lens_local: Vector3 = _lamp_lens_local(lib, _art_lamp, ART_CHEST_LAMP)
	_fp_lens_glow_mat = _make_mat(FP_LENS_GLOW_OFF_ALBEDO, 0.16, 0.0, FP_LENS_GLOW_COLOR, 0.0)
	_fp_lens_glow_mat.emission_enabled = true
	var sm := SphereMesh.new()
	sm.radius = FP_LENS_GLOW_RADIUS
	sm.height = FP_LENS_GLOW_RADIUS * 2.0
	sm.radial_segments = 14
	sm.rings = 7
	_fp_lens_glow = MeshInstance3D.new()
	_fp_lens_glow.name = "FPLensGlow"
	_fp_lens_glow.mesh = sm
	_fp_lens_glow.material_override = _fp_lens_glow_mat
	_fp_lens_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Flattened dome sitting on the lamp's lens face (proud of the caged housing front). Because
	# the FP lamp is tilted up toward the wearer, this face is what is seen when looking down.
	_fp_lens_glow.position = lens_local + Vector3(0.0, 0.0, -0.008)
	_fp_lens_glow.scale = FP_LENS_GLOW_SCALE
	_fp_lens_glow.visible = false
	_art_lamp.add_child(_fp_lens_glow)


## Lens-centre offset in lamp-node local space. Prefers ArtLibrary.chest_lamp_lens_local(), then
## measures the `LampLens` surface of the lamp mesh, then falls back to the documented constants.
func _lamp_lens_local(lib: Script, lamp: Node3D, source_name: String) -> Vector3:
	var fallback: Vector3 = ART_CHEST_LAMP_LENS_LOCAL
	if source_name == ART_CHEST_LAMP_LEGACY:
		fallback = ART_SHOULDER_LAMP_LENS_LOCAL
	if lib != null and lib.has_method("chest_lamp_lens_local"):
		var lens_v: Variant = lib.chest_lamp_lens_local(_art_root)
		if lens_v is Vector3:
			return lens_v as Vector3
	# Geometry fallback: centre of the lamp mesh's LampLens surface (lamp-local coordinates).
	if lamp is MeshInstance3D:
		var mi: MeshInstance3D = lamp as MeshInstance3D
		if mi.mesh != null:
			var box := AABB()
			var has_box := false
			for i in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(i)
				if mat == null:
					continue
				var base_name: String = mat.resource_name
				if base_name == "":
					continue
				base_name = base_name.get_slice(".", 0)
				if base_name != "LampLens":
					continue
				var arrays: Array = mi.mesh.surface_get_arrays(i)
				if arrays.size() <= Mesh.ARRAY_VERTEX:
					continue
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
				for vert in verts:
					if not has_box:
						box = AABB(vert, Vector3.ZERO)
						has_box = true
					else:
						box = box.expand(vert)
			if has_box:
				return box.get_center()
	return fallback


func _make_flashlight() -> SpotLight3D:
	var light := SpotLight3D.new()
	light.name = "Flashlight"
	light.spot_range = _flashlight_range
	light.spot_angle = LIGHT_ANGLE
	light.spot_angle_attenuation = LIGHT_ANGLE_ATTENUATION
	light.spot_attenuation = LIGHT_ATTENUATION
	light.light_energy = LIGHT_ENERGY
	light.light_color = LIGHT_COLOR
	light.shadow_enabled = false
	light.visible = false
	return light


## Primitive fallback humanoid (used only when the GLB operator cannot be loaded).
func _build_primitive_body() -> void:
	# ---- Legs / boots / pelvis ----
	for side in [-1.0, 1.0]:
		var sx: float = side
		_add_capsule(_body, 0.085, 0.84, Vector3(sx * 0.115, 0.45, 0.0), _suit_dark_mat, "Leg%s" % ("L" if sx < 0.0 else "R"))
		_add_box(_body, Vector3(0.19, 0.11, 0.30), Vector3(sx * 0.115, 0.055, -0.04), _trim_mat, Vector3.ZERO, "Boot%s" % ("L" if sx < 0.0 else "R"))
		_add_box(_body, Vector3(0.13, 0.14, 0.05), Vector3(sx * 0.115, 0.51, -0.09), _trim_mat, Vector3.ZERO, "KneePad%s" % ("L" if sx < 0.0 else "R"))
	_add_box(_body, Vector3(0.37, 0.2, 0.25), Vector3(0.0, 0.93, 0.0), _trim_mat, Vector3.ZERO, "Pelvis")
	_add_box(_body, Vector3(0.41, 0.075, 0.28), Vector3(0.0, 1.03, 0.0), _trim_mat, Vector3.ZERO, "Belt")
	_add_box(_body, Vector3(0.09, 0.07, 0.04), Vector3(0.0, 1.03, -0.15), _lens_mat, Vector3.ZERO, "BeltBuckle")

	# ---- Torso / chest rig ----
	_add_box(_body, Vector3(0.46, 0.56, 0.27), Vector3(0.0, 1.33, 0.0), _suit_mat, Vector3.ZERO, "Torso")
	_add_box(_body, Vector3(0.31, 0.24, 0.05), Vector3(0.0, 1.39, -0.145), _trim_mat, Vector3.ZERO, "ChestRig")
	_add_box(_body, Vector3(0.08, 0.09, 0.05), Vector3(-0.105, 1.43, -0.15), _trim_mat, Vector3.ZERO, "ChestPouchL")
	_add_box(_body, Vector3(0.08, 0.09, 0.05), Vector3(0.105, 1.43, -0.15), _trim_mat, Vector3.ZERO, "ChestPouchR")
	_add_box(_body, Vector3(0.44, 0.06, 0.29), Vector3(0.0, 1.09, 0.0), _trim_mat, Vector3.ZERO, "WaistSeal")

	# ---- Shoulders / arms / gloves ----
	for side in [-1.0, 1.0]:
		var sx2: float = side
		var tag := "L" if sx2 < 0.0 else "R"
		_add_box(_body, Vector3(0.15, 0.13, 0.26), Vector3(sx2 * 0.295, 1.56, 0.0), _suit_dark_mat, Vector3.ZERO, "Shoulder%s" % tag)
		_add_capsule(_body, 0.07, 0.66, Vector3(sx2 * 0.335, 1.2, 0.0), _suit_mat, "Arm%s" % tag)
		_add_sphere(_body, 0.078, Vector3(sx2 * 0.335, 0.84, -0.02), _trim_mat, "Glove%s" % tag)
		_add_box(_body, Vector3(0.11, 0.05, 0.11), Vector3(sx2 * 0.335, 0.98, 0.0), _trim_mat, Vector3.ZERO, "Cuff%s" % tag)

	# ---- Backpack / antenna ----
	_add_box(_body, Vector3(0.35, 0.43, 0.19), Vector3(0.0, 1.34, 0.23), _trim_mat, Vector3.ZERO, "Backpack")
	_add_box(_body, Vector3(0.27, 0.13, 0.05), Vector3(0.0, 1.43, 0.335), _suit_dark_mat, Vector3.ZERO, "PackPanel")
	_add_box(_body, Vector3(0.3, 0.05, 0.05), Vector3(0.0, 1.19, 0.335), _lens_mat, Vector3.ZERO, "PackStrip")
	_add_cylinder(_body, 0.072, 0.3, Vector3(0.0, 1.59, 0.24), _suit_dark_mat, Vector3(0.0, 0.0, deg_to_rad(90.0)), "Bedroll")
	_add_cylinder(_body, 0.012, 0.38, Vector3(0.14, 1.7, 0.26), _trim_mat, Vector3.ZERO, "Antenna")

	# ---- Head pivot (helmet, visor, lamp, radio indicator follow look pitch) ----
	_lamp_lens_pos = Vector3(0.2, 1.55, -0.165)   # primitive chest lamp lens (right chest)
	_lamp_source = "primitive"
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 1.62, 0.0)
	_body.add_child(_head_pivot)

	_add_cylinder(_head_pivot, 0.062, 0.12, Vector3(0.0, 0.03, 0.0), _trim_mat, Vector3.ZERO, "Neck")
	_add_sphere(_head_pivot, 0.168, Vector3(0.0, 0.17, 0.0), _suit_mat, "Helmet")
	_add_box(_head_pivot, Vector3(0.32, 0.045, 0.12), Vector3(0.0, 0.235, -0.105), _trim_mat, Vector3.ZERO, "HelmetBrow")
	_add_box(_head_pivot, Vector3(0.07, 0.6, 0.24), Vector3(0.0, 0.17, 0.01), _suit_dark_mat, Vector3.ZERO, "HelmetRidge")

	_visor_container = Node3D.new()
	_visor_container.name = "Visor"
	_visor_container.position = Vector3(0.0, 0.17, 0.0)
	_head_pivot.add_child(_visor_container)

	# Shoulder lamp housing + lens (front-right of the chest, facing -Z).
	_add_box(_head_pivot, Vector3(0.11, 0.09, 0.12), Vector3(0.2, -0.07, -0.11), _trim_mat, Vector3.ZERO, "LampHousing")
	_lens_mi = _add_sphere(_head_pivot, 0.042, Vector3(0.2, -0.07, -0.165), _lens_mat, "LampLens")
	_attach_light_to(_head_pivot, Vector3(0.2, -0.05, -0.2))

	# Radio handset on the left chest strap with an LED indicator.
	_add_box(_head_pivot, Vector3(0.075, 0.13, 0.055), Vector3(-0.165, -0.2, -0.14), _trim_mat, Vector3(0.0, 0.0, 0.08), "RadioBody")
	_radio_mi = _add_sphere(_head_pivot, 0.024, Vector3(-0.165, -0.155, -0.172), _radio_mat, "RadioLed")


# ---------------------------------------------------------------------------
# Apply state (art path + primitive fallback)
# ---------------------------------------------------------------------------

func _apply_all() -> void:
	if not _built:
		return
	_apply_suit()
	_apply_callsign()
	_apply_visor()
	_apply_pose()
	_apply_locomotion_pose(0.0)
	_apply_flashlight()
	_apply_radio()
	_apply_visibility()


func _apply_suit() -> void:
	if _art_root != null:
		# GLB operator: tint Suit_Base (primary) + darkened Suit_Dark. Per-instance
		# materials, so every player / mimic copy keeps its own colour.
		var lib: Script = _art_lib()
		if lib != null:
			lib.tint_operator(_art_root, suit_color)
		# Local first-person body: overwrite the visible jacket/torso pieces with the worn dark
		# olive-grey palette (per-instance) so the chest does not glow pale under the fill light.
		_apply_fp_body_palette(_fp_body_view and not _first_person)
		return
	if _suit_mat != null:
		_suit_mat.albedo_color = suit_color
	if _suit_dark_mat != null:
		_suit_dark_mat.albedo_color = suit_color.darkened(0.32)


## First-person body palette: per-instance albedo overrides only (never shared). Enabling first
## snapshots each material's current albedo (suit tint or imported GLB colour) so leaving the FP
## view restores the exact full-body colours. Remote proxies / Mimic copies never enter FP view.
func _apply_fp_body_palette(enabled: bool) -> void:
	if _art_root == null:
		return
	var mats: Script = _art_mats()
	if mats == null:
		return
	if enabled:
		for mat_key in FP_BODY_PALETTE.keys():
			var nm: String = str(mat_key)
			if not _fp_mat_backup.has(nm):
				var existing: Material = mats.find_material(_art_root, nm)
				if existing is StandardMaterial3D:
					_fp_mat_backup[nm] = (existing as StandardMaterial3D).albedo_color
			mats.restyle(_art_root, nm, FP_BODY_PALETTE[mat_key] as Color)
	elif not _fp_mat_backup.is_empty():
		# Restore GLB colours for the non-suit palette materials; the suit pieces always follow
		# the current `suit_color` via tint_operator (so a colour edit made while in FP view sticks).
		for mat_key in _fp_mat_backup.keys():
			var nm2: String = str(mat_key)
			if nm2 == "Suit_Base" or nm2 == "Suit_Dark":
				continue
			mats.restyle(_art_root, nm2, _fp_mat_backup[mat_key] as Color)
		_fp_mat_backup.clear()
		var lib2: Script = _art_lib()
		if lib2 != null:
			lib2.tint_operator(_art_root, suit_color)


## Callsign is data only now: no floating label exists above the avatar, so there is nothing to
## re-text or re-visibility here (HUD / roster read `callsign` through get_callsign()).
func _apply_callsign() -> void:
	pass


func _apply_visor() -> void:
	if _art_root != null:
		# GLB operator: show exactly one of the four visor meshes and colour its glow.
		var lib: Script = _art_lib()
		if lib != null:
			lib.set_operator_visor(_art_root, _normalize_visor(visor_style), ART_VISOR_ENERGY)
		_apply_part_visibility()
		_apply_head_pitch()
		return
	if _visor_container == null:
		return
	for child in _visor_container.get_children():
		# queue_free only (no remove_child): removing a MeshInstance3D from the tree
		# first trips a noisy null-mesh error in the headless dummy renderer.
		if child is Node3D:
			(child as Node3D).visible = false
		child.queue_free()
	var vc: Color = VISOR_COLORS.get(visor_style, VISOR_COLORS["standard"])
	_visor_mat = _make_mat(vc.darkened(0.6), 0.15, 0.2, vc, 2.8)
	match visor_style:
		"split":
			# Two-tone split visor: amber left half, cyan right half, thin dark seam.
			var left_col := Color(1.0, 0.6, 0.16, 1.0)
			var right_col := Color(0.2, 0.86, 1.0, 1.0)
			var left_mat := _make_mat(left_col.darkened(0.55), 0.15, 0.2, left_col, 2.9)
			var right_mat := _make_mat(right_col.darkened(0.55), 0.15, 0.2, right_col, 2.9)
			_add_box(_visor_container, Vector3(0.105, 0.08, 0.055), Vector3(-0.06, 0.0, -0.148), left_mat, Vector3.ZERO, "VisorHalfL")
			_add_box(_visor_container, Vector3(0.105, 0.08, 0.055), Vector3(0.06, 0.0, -0.148), right_mat, Vector3.ZERO, "VisorHalfR")
			_add_box(_visor_container, Vector3(0.018, 0.1, 0.05), Vector3(0.0, 0.0, -0.152), _trim_mat, Vector3.ZERO, "VisorSeam")
		"halo":
			# Slim visor with a glowing halo ring hovering above the helmet.
			_add_box(_visor_container, Vector3(0.2, 0.048, 0.055), Vector3(0.0, 0.0, -0.148), _visor_mat, Vector3.ZERO, "VisorSlim")
			_add_box(_visor_container, Vector3(0.06, 0.07, 0.05), Vector3(0.0, 0.0, -0.153), _visor_mat, Vector3.ZERO, "VisorNode")
			var torus := TorusMesh.new()
			torus.inner_radius = 0.155
			torus.outer_radius = 0.215
			torus.rings = 28
			torus.ring_segments = 10
			var mi := MeshInstance3D.new()
			mi.name = "HaloRing"
			mi.mesh = torus
			mi.material_override = _visor_mat
			mi.position = Vector3(0.0, 0.37, 0.02)
			mi.rotation = Vector3(deg_to_rad(90.0), 0.0, 0.0)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_visor_container.add_child(mi)
		"veteran":
			# Wide battle-worn visor with a heavy brow plate and a jagged scar notch.
			_add_box(_visor_container, Vector3(0.27, 0.06, 0.055), Vector3(0.0, 0.005, -0.146), _visor_mat, Vector3.ZERO, "VisorWide")
			_add_box(_visor_container, Vector3(0.3, 0.04, 0.075), Vector3(0.0, 0.085, -0.13), _trim_mat, Vector3.ZERO, "BrowPlate")
			var scar_mat := _make_mat(Color(0.16, 0.06, 0.05), 0.5, 0.3, Color(1.0, 0.3, 0.15), 1.4)
			_add_box(_visor_container, Vector3(0.022, 0.125, 0.06), Vector3(-0.078, 0.0, -0.149), scar_mat, Vector3(0.0, 0.0, deg_to_rad(14.0)), "ScarNotch")
			_add_box(_visor_container, Vector3(0.05, 0.03, 0.07), Vector3(0.118, -0.055, -0.12), _trim_mat, Vector3.ZERO, "CheekVent")
		_:
			# "standard": clean single-pane cyan visor.
			_add_box(_visor_container, Vector3(0.235, 0.075, 0.055), Vector3(0.0, 0.0, -0.148), _visor_mat, Vector3.ZERO, "VisorPane")
			_add_box(_visor_container, Vector3(0.27, 0.022, 0.065), Vector3(0.0, 0.055, -0.142), _trim_mat, Vector3.ZERO, "VisorFrame")


# ---------------------------------------------------------------------------
# Procedural locomotion (Milestone 6.5): grounded gait from actual displacement
# ---------------------------------------------------------------------------

## Caches the articulated rig parts + their chassis-specific rest transforms for the current art
## root (legs + knee shins, arms + elbow forearms, torso, pelvis, helmet, backpack).
func _cache_locomotion_rig(lib: Script) -> void:
	_loc_rig.clear()
	_loc_rest_pos.clear()
	_loc_rest_rot.clear()
	_loc_has_rig = false
	if _art_root == null or not is_instance_valid(_art_root):
		return
	var names: Array[String] = [
		"operator_leg_l", "operator_leg_r", "operator_shin_l", "operator_shin_r",
		"operator_arm_l", "operator_arm_r", "operator_forearm_l", "operator_forearm_r",
		"operator_torso", "operator_pelvis", "operator_helmet", "operator_backpack",
	]
	for nm in names:
		var n: Node3D = null
		if lib != null and lib.has_method("find_part"):
			var raw: Variant = lib.find_part(_art_root, nm)
			if raw is Node3D:
				n = raw as Node3D
		else:
			n = _art_root.find_child(nm, true, false) as Node3D
		if n != null:
			_loc_rig[nm] = n
			_loc_rest_pos[nm] = n.position
			_loc_rest_rot[nm] = n.rotation
	_loc_has_rig = _loc_rig.has("operator_leg_l") and _loc_rig.has("operator_pelvis") and _loc_rig.has("operator_torso")


func _world_yaw() -> float:
	if is_inside_tree():
		return global_rotation.y
	return rotation.y


func _anchor_locomotion() -> void:
	_loc_prev_pos = global_position if is_inside_tree() else position
	_loc_prev_yaw = _world_yaw()
	_loc_has_prev = true


## Resets the gait state to idle. `keep_blends = true` (teleport / death) keeps the current crouch
## blend; false (revive / chassis rebuild / reset) snaps the crouch blend to the crouch target.
func _reset_locomotion(keep_blends: bool = false) -> void:
	_loc_phase = 0.0
	_loc_speed = 0.0
	_loc_move_amt = 0.0
	_loc_sprint_amt = 0.0
	_loc_sprint_target = false
	_loc_turn_lean = 0.0
	_loc_lean_applied = 0.0
	_loc_step_events = 0
	_loc_step_events_total = 0
	_loc_last_events = 0
	_loc_last_step_side = -1
	_loc_idle_time = 0.0
	_loc_has_prev = false
	_loc_last_teleport = false
	if not keep_blends:
		var target_crouch: bool = _loc_override_crouched if _loc_override_active else _crouched
		_loc_crouch_b = 1.0 if target_crouch else 0.0


## Public: reset the gait to idle immediately (boot stand-up, respawn / revive helpers).
func reset_locomotion(keep_crouch: bool = false) -> void:
	if not _built:
		return
	_reset_locomotion(keep_crouch)
	_apply_locomotion_pose(0.0)
	_anchor_locomotion()


## Explicit gait override for tests / Mimic status feed: drives the locomotion state directly
## instead of measuring world displacement. `phase >= 0` sets the gait phase explicitly (e.g. to
## sample a specific point of the cycle). Auto mode (actual displacement) is the default; call
## `clear_locomotion_override()` to return to it.
func set_locomotion_override(speed: float, sprinting: bool = false, crouched: bool = false, phase: float = -1.0) -> void:
	if not _loc_override_active:
		_loc_has_prev = false   # re-anchor on the first override tick (no automatic lunge)
	_loc_override_active = true
	_loc_override_speed = maxf(0.0, speed) if is_finite(speed) else 0.0
	_loc_override_sprint = sprinting
	_loc_override_crouched = crouched
	if phase >= 0.0 and is_finite(phase):
		_loc_phase = RigAnimator.wrap_phase(phase)


func clear_locomotion_override() -> void:
	if not _loc_override_active:
		return
	_loc_override_active = false
	_loc_override_speed = 0.0
	_loc_override_sprint = false
	_loc_override_crouched = false
	_loc_has_prev = false   # re-anchor at the live transform on the next update (no jump)


func is_locomotion_override_active() -> bool:
	return _loc_override_active


## Current gait phase in [0, TAU). Advances only with distance travelled.
func get_anim_phase() -> float:
	return _loc_phase


## Undrained foot-plant (touch-down) events since the last reset / drain.
func get_step_events() -> int:
	return _loc_step_events


## Total foot-plant events since the last reset (for diagnostics / tests).
func get_step_events_total() -> int:
	return _loc_step_events_total


## Drains and returns the pending foot-plant events (for later footstep SFX sync).
func get_and_clear_step_events() -> int:
	var n: int = _loc_step_events
	_loc_step_events = 0
	return n


## Read-only locomotion snapshot (tests / HUD / Mimic integration).
func get_locomotion_state() -> Dictionary:
	var moving: bool = _loc_speed >= LOCO_SPEED_EPS
	var crouched_flag: bool = _loc_override_crouched if _loc_override_active else _crouched
	return {
		"phase": _loc_phase,
		"speed": _loc_speed,
		"stride": _loc_stride_for(_loc_sprint_amt, _loc_crouch_b),
		"walk_stride": LOCO_WALK_STRIDE,
		"sprint_stride": LOCO_SPRINT_STRIDE,
		"crouch_stride": LOCO_CROUCH_STRIDE,
		"moving": moving,
		"crouched": crouched_flag,
		"crouch": _loc_crouch_b,
		"sprinting": _loc_sprint_target and moving,
		"sprint": _loc_sprint_amt,
		"move": _loc_move_amt,
		"turn_lean": _loc_lean_applied,
		"step_events": _loc_step_events,
		"step_events_total": _loc_step_events_total,
		"last_step_events": _loc_last_events,
		"last_step_side": _loc_last_step_side,
		"active": _loc_active,
		"rig": _loc_has_rig,
		"parts": _loc_rig.size(),
		"override": _loc_override_active,
		"idle_time": _loc_idle_time,
		"teleport": _loc_last_teleport,
	}


## Current stride length for the given sprint / crouch blends (metres per full cycle).
func _loc_stride_for(sprint_amt: float, crouch_b: float) -> float:
	var s: float = lerpf(LOCO_WALK_STRIDE, LOCO_SPRINT_STRIDE, clampf(sprint_amt, 0.0, 1.0))
	s = lerpf(s, LOCO_CROUCH_STRIDE, clampf(crouch_b, 0.0, 1.0))
	return maxf(0.3, s)


## Advances the procedural gait by `delta` seconds (called every physics tick; tests may call it
## directly with fixed steps for deterministic checks). Auto mode measures the horizontal
## displacement since the previous update; override mode uses the fed speed/sprint/crouch.
func advance_locomotion(delta: float = 1.0 / 60.0) -> void:
	if not _built or not is_finite(delta) or delta <= 0.0:
		return
	_loc_last_teleport = false
	_loc_last_events = 0
	_loc_time += delta
	if not _alive:
		# Dead: hold idle (no gait, no phase advance), ease the limbs to rest and the crouch out.
		_loc_speed = 0.0
		_loc_crouch_b = RigAnimator.crouch_amount(_loc_crouch_b, 1.0 if _crouched else 0.0, LOCO_CROUCH_BLEND_SPEED, delta)
		_loc_move_amt = RigAnimator.damp(_loc_move_amt, 0.0, LOCO_MOVE_FADE_RATE, delta)
		_loc_sprint_amt = RigAnimator.damp(_loc_sprint_amt, 0.0, LOCO_SPRINT_BLEND_RATE, delta)
		_loc_sprint_target = false
		_loc_turn_lean = 0.0
		_apply_locomotion_pose(delta)
		return
	var yaw: float = _world_yaw()
	var speed: float = 0.0
	var sprinting_v: bool = false
	var crouch_target: bool = _crouched
	if _loc_override_active:
		speed = _loc_override_speed
		sprinting_v = _loc_override_sprint
		crouch_target = _loc_override_crouched
		if _loc_has_prev:
			_loc_turn_lean = RigAnimator.turn_lean(_loc_prev_yaw, yaw, delta, LOCO_TURN_LEAN_GAIN)
		else:
			_loc_turn_lean = 0.0
		_loc_prev_yaw = yaw
		_loc_prev_pos = global_position if is_inside_tree() else position
		_loc_has_prev = true
	else:
		var cur_pos: Vector3 = global_position if is_inside_tree() else position
		if not _loc_has_prev:
			_loc_prev_pos = cur_pos
			_loc_prev_yaw = yaw
			_loc_has_prev = true
		var dx: float = cur_pos.x - _loc_prev_pos.x
		var dz: float = cur_pos.z - _loc_prev_pos.z
		var moved: float = sqrt(dx * dx + dz * dz)
		if not is_finite(moved) or moved > LOCO_TELEPORT_DIST:
			# Teleport / respawn: never lunge. Drop the gait to idle and re-anchor.
			_reset_locomotion(true)
			_anchor_locomotion()
			_loc_last_teleport = true
			_apply_locomotion_pose(delta)
			return
		speed = moved / delta
		_loc_turn_lean = RigAnimator.turn_lean(_loc_prev_yaw, yaw, delta, LOCO_TURN_LEAN_GAIN)
		_loc_prev_pos = cur_pos
		_loc_prev_yaw = yaw
		sprinting_v = (speed >= LOCO_SPRINT_MIN_SPEED) and not crouch_target
	_loc_speed = speed
	# --- Blends (deterministic exponential / constant-speed easing) ---
	_loc_crouch_b = RigAnimator.crouch_amount(_loc_crouch_b, 1.0 if crouch_target else 0.0, LOCO_CROUCH_BLEND_SPEED, delta)
	_loc_sprint_target = sprinting_v and not crouch_target
	_loc_sprint_amt = RigAnimator.damp(_loc_sprint_amt, 1.0 if _loc_sprint_target else 0.0, LOCO_SPRINT_BLEND_RATE, delta)
	var moving: bool = speed >= LOCO_SPEED_EPS
	_loc_move_amt = RigAnimator.damp(_loc_move_amt, 1.0 if moving else 0.0, LOCO_MOVE_FADE_RATE, delta)
	# --- Phase: strictly distance-proportional while moving; frozen while standing ---
	if moving:
		var stride: float = _loc_stride_for(_loc_sprint_amt, _loc_crouch_b)
		var prev_phase: float = _loc_phase
		# advance_phase = wrap(phase + TAU * speed * delta / stride): speed * delta = distance moved.
		_loc_phase = RigAnimator.advance_phase(_loc_phase, speed, delta, stride)
		var crossed: int = RigAnimator.step_crossed(prev_phase, _loc_phase)
		if crossed > 0:
			_loc_step_events += crossed
			_loc_step_events_total += crossed
			_loc_last_events = crossed
			_loc_last_step_side = 0 if (int(floor(_loc_phase / PI)) % 2) == 0 else 1
		_loc_idle_time = 0.0
	else:
		_loc_idle_time += delta
	_apply_locomotion_pose(delta)


func _loc_part(part_name: String) -> Node3D:
	var raw: Variant = _loc_rig.get(part_name, null)
	if raw != null and is_instance_valid(raw as Object):
		return raw as Node3D
	return null


## Sets a rig part's rotation to its cached rest rotation + the gait offset (never assumes rest 0).
func _set_loc_rot(part_name: String, anim_euler: Vector3) -> void:
	var n: Node3D = _loc_part(part_name)
	if n == null:
		return
	var rest: Vector3 = _loc_rest_rot.get(part_name, Vector3.ZERO) as Vector3
	n.rotation = rest + anim_euler


## Sets a rig part's position to its cached rest position + the gait offset.
func _set_loc_pos(part_name: String, offset: Vector3) -> void:
	var n: Node3D = _loc_part(part_name)
	if n == null:
		return
	var rest: Vector3 = _loc_rest_pos.get(part_name, Vector3.ZERO) as Vector3
	n.position = rest + offset


## Applies the procedural pose for the current locomotion state on top of the cached rest
## transforms: walk / sprint / crouch gait, idle servo breathing + head micro-sway, turn lean.
func _apply_locomotion_pose(delta: float) -> void:
	_loc_active = false
	if _art_root == null or not _loc_has_rig:
		# No articulated rig (primitive fallback): no sway offsets, keep the plain look pitch.
		_loc_helm_sway_y = 0.0
		_loc_helm_sway_z = 0.0
		_loc_helm_offset = Vector3.ZERO
		_apply_head_pitch()
		return
	var g: float = clampf(_loc_move_amt, 0.0, 1.0)
	var c: float = clampf(_loc_crouch_b, 0.0, 1.0)
	var sp: float = clampf(_loc_sprint_amt, 0.0, 1.0)
	var idle_w: float = 1.0 - g
	var amp_mul: float = g * lerpf(1.0, LOCO_CROUCH_AMP, c)
	var ph: float = _loc_phase
	# Turn lean eased toward the measured yaw-rate roll (stronger while sprinting).
	var lean_k: float = 1.0 if delta <= 0.0 else (1.0 - exp(-LOCO_TURN_LEAN_RATE * delta))
	_loc_lean_applied = _loc_lean_applied + (_loc_turn_lean - _loc_lean_applied) * lean_k
	var turn_roll: float = clampf(_loc_lean_applied * lerpf(1.0, LOCO_SPRINT_TURN_MULT, sp), -RigAnimator.MAX_TURN_LEAN, RigAnimator.MAX_TURN_LEAN)
	# Shared curves: vertical bob (lowest at foot plants), lateral weight shift, forward lean.
	var bob_y: float = RigAnimator.bob(ph, lerpf(LOCO_BOB_WALK, LOCO_SPRINT_BOB, sp) * amp_mul)
	var shift_x: float = RigAnimator.weight_shift(ph, LOCO_SHIFT_WALK * amp_mul)
	var lean_fwd: float = lerpf(LOCO_TORSO_LEAN_WALK, LOCO_SPRINT_LEAN, sp) * g + LOCO_CROUCH_TORSO_PITCH * c
	var breath: float = RigAnimator.idle_breath(_loc_time, LOCO_IDLE_TORSO_BREATH, LOCO_IDLE_BREATH_RATE) * idle_w
	var idle_bob: float = RigAnimator.idle_breath(_loc_time, LOCO_IDLE_BOB, LOCO_IDLE_BREATH_RATE) * idle_w
	# --- Legs: alternating hip swing + crouch hip flexion; knees bend only on the lift half ---
	var hip_amp: float = LOCO_HIP_WALK * lerpf(1.0, LOCO_SPRINT_AMP, sp) * amp_mul
	var knee_amp: float = LOCO_KNEE_WALK * lerpf(1.0, LOCO_SPRINT_KNEE_MULT, sp) * amp_mul
	_set_loc_rot("operator_leg_l", Vector3(RigAnimator.step_swing(ph, 0, hip_amp) + LOCO_CROUCH_HIP_FLEX * c, 0.0, 0.0))
	_set_loc_rot("operator_leg_r", Vector3(RigAnimator.step_swing(ph, 1, hip_amp) + LOCO_CROUCH_HIP_FLEX * c, 0.0, 0.0))
	_set_loc_rot("operator_shin_l", Vector3(-(RigAnimator.step_lift(ph, 0, knee_amp) + LOCO_CROUCH_KNEE_BEND * c), 0.0, 0.0))
	_set_loc_rot("operator_shin_r", Vector3(-(RigAnimator.step_lift(ph, 1, knee_amp) + LOCO_CROUCH_KNEE_BEND * c), 0.0, 0.0))
	# --- Arms: opposite the same-side leg (arm_l opposite leg_l, arm_r opposite leg_r) + elbows ---
	var arm_amp: float = LOCO_ARM_WALK * lerpf(1.0, LOCO_SPRINT_ARM_MULT, sp) * amp_mul
	_set_loc_rot("operator_arm_l", Vector3(RigAnimator.step_swing(ph, 1, arm_amp) + LOCO_CROUCH_ARM_TUCK * c, 0.0, 0.0))
	_set_loc_rot("operator_arm_r", Vector3(RigAnimator.step_swing(ph, 0, arm_amp) + LOCO_CROUCH_ARM_TUCK * c, 0.0, 0.0))
	var elbow: float = lerpf(LOCO_ELBOW_WALK, LOCO_SPRINT_ELBOW, sp) * g + LOCO_CROUCH_ELBOW * c
	_set_loc_rot("operator_forearm_l", Vector3(elbow + LOCO_ELBOW_SWING * RigAnimator.step_lift(ph, 1, 1.0) * g, 0.0, 0.0))
	_set_loc_rot("operator_forearm_r", Vector3(elbow + LOCO_ELBOW_SWING * RigAnimator.step_lift(ph, 0, 1.0) * g, 0.0, 0.0))
	# --- Pelvis: bob + lateral weight shift + crouch lowering, slight roll with the turn ---
	_set_loc_pos("operator_pelvis", Vector3(shift_x, bob_y - LOCO_CROUCH_PELVIS_DROP * c, 0.0))
	_set_loc_rot("operator_pelvis", Vector3(0.0, 0.0, RigAnimator.weight_shift(ph, LOCO_TORSO_ROLL_WALK * 0.6 * amp_mul) + turn_roll * 0.35))
	# --- Torso: forward lean (speed / sprint / crouch), counter-yaw, roll + turn lean, breathing ---
	var torso_yaw: float = RigAnimator.step_swing(ph, 0, LOCO_TORSO_YAW_WALK * lerpf(1.0, LOCO_SPRINT_YAW_MULT, sp) * amp_mul)
	var torso_roll: float = -RigAnimator.weight_shift(ph, LOCO_TORSO_ROLL_WALK * amp_mul) + turn_roll
	_set_loc_rot("operator_torso", Vector3(-lean_fwd + breath, torso_yaw, torso_roll))
	_set_loc_pos("operator_torso", Vector3(shift_x * 0.55, bob_y * 0.9 - LOCO_CROUCH_TORSO_DROP * c + idle_bob, 0.0))
	# --- Backpack: rides the torso bob with a slightly delayed sway ---
	_set_loc_rot("operator_backpack", Vector3(
		lean_fwd * 0.9 + sin(ph * 2.0 - 0.9) * LOCO_BACKPACK_SWAY * 0.45 * amp_mul,
		torso_yaw * 0.5,
		sin(ph - 0.6) * LOCO_BACKPACK_SWAY * 0.5 * amp_mul + turn_roll * 0.5))
	_set_loc_pos("operator_backpack", Vector3(shift_x * 0.45, bob_y * 0.95 - LOCO_CROUCH_TORSO_DROP * c, 0.0))
	# --- Helmet: micro sway (idle yaw/roll, counter-yaw + turn roll while moving) via head pitch ---
	_loc_helm_sway_y = sin(_loc_time * 0.6) * LOCO_IDLE_HEAD_YAW * idle_w - torso_yaw * 0.45
	_loc_helm_sway_z = sin(_loc_time * 0.85 + 1.1) * LOCO_IDLE_HEAD_ROLL * idle_w + turn_roll * 0.55
	_loc_helm_offset = Vector3(shift_x * 0.35, bob_y * 0.9 - LOCO_CROUCH_TORSO_DROP * c + idle_bob, 0.0)
	_apply_head_pitch()
	# --- Chest lamp stays attached: follows the chest bob / crouch drop, keeps its FP tilt/stand-off ---
	if _art_lamp != null and is_instance_valid(_art_lamp) and _lamp_source == ART_CHEST_LAMP:
		var base_pos: Vector3 = _art_lamp_rest.origin
		if _fp_body_view and not _first_person:
			base_pos += FP_LAMP_OFFSET
		_art_lamp.position = base_pos + Vector3(0.0, bob_y * 0.85 - LOCO_CROUCH_TORSO_DROP * c, 0.0)
	_loc_active = (g > 0.01) or (c > 0.01) or (absf(turn_roll) > 0.005) or (absf(lean_fwd) > 0.005)


func _apply_pose() -> void:
	if _body == null:
		return
	var pos_y := 0.0
	var pos_z := 0.0
	var lean := 0.0
	var fp_body: bool = _fp_body_view and not _first_person
	if fp_body:
		# Local first-person body: lowered + nudged forward so the collar sits below the eye camera.
		# Crouch is a smooth blend (camera eye progress) so body and view move together and the
		# collar/arms always stay below the camera (deep drop + gentler lean than full-body crouch).
		var cb: float = clampf(_fp_crouch_blend, 0.0, 1.0)
		pos_y = -FP_BODY_DROP - (CROUCH_DROP + FP_CROUCH_EXTRA_DROP) * cb
		pos_z = -FP_BODY_FORWARD
		lean = deg_to_rad(FP_CROUCH_LEAN_DEG) * cb
	elif _crouched:
		pos_y = -CROUCH_DROP
		lean = deg_to_rad(-11.0)
	_body.position = Vector3(0.0, pos_y, pos_z)
	_body.rotation.x = lean
	# FP-only torso trim + chest-lamp stand-off (art rig only; remote / Mimic full bodies untouched).
	if _art_torso != null and is_instance_valid(_art_torso):
		_art_torso.scale = FP_TORSO_SCALE if fp_body else Vector3.ONE
	if _art_lamp != null and is_instance_valid(_art_lamp) and _lamp_source == ART_CHEST_LAMP:
		if fp_body:
			# First-person body view: lamp stood proud of the chest and tilted up toward the wearer
			# so its lens reads from above; full-body / remote / Mimic avatars keep the rest pose.
			var tilt := Basis(Vector3.RIGHT, deg_to_rad(FP_LAMP_TILT_DEG))
			_art_lamp.transform = Transform3D(tilt * _art_lamp_rest.basis, _art_lamp_rest.origin + FP_LAMP_OFFSET)
		else:
			_art_lamp.transform = _art_lamp_rest
	_apply_head_pitch()


## Head pitch: GLB helmet + visors rotate around the neck pivot; primitive path rotates HeadPivot.
func _apply_head_pitch() -> void:
	if not _built:
		return
	var a: float = _look_pitch * 0.6
	if _art_root != null:
		# Head pitch about X (look), composed YXZ with the locomotion micro sway (yaw / roll) so the
		# helmet's rotation.x stays exactly the look pitch at idle and its rest position is kept.
		var rx := Basis(Vector3.RIGHT, a)
		var rb: Basis = Basis(Vector3.UP, _loc_helm_sway_y) * rx * Basis(Vector3.BACK, _loc_helm_sway_z)
		if _art_helmet != null and is_instance_valid(_art_helmet):
			_art_helmet.transform = Transform3D(rb * _art_helmet_rest.basis, _art_helmet_rest.origin + _loc_helm_offset)
		for key in _art_visor_nodes.keys():
			var v: Node3D = _art_visor_nodes[key] as Node3D
			if v == null or not is_instance_valid(v):
				continue
			var rest: Transform3D = _art_visor_rest.get(key, v.transform)
			var pivot: Vector3 = ART_NECK_PIVOT
			v.transform = Transform3D(rb * rest.basis, pivot + rb * (rest.origin - pivot) + _loc_helm_offset)
		return
	if _head_pivot != null and is_instance_valid(_head_pivot):
		_head_pivot.rotation.x = a


func _lamp_albedo(on: bool, off_col: Color, on_col: Color) -> Color:
	if not on:
		return off_col
	if _lamp_power >= 0.9995:
		return on_col
	return off_col.lerp(on_col, _lamp_power)


## Applies the flashlight state AND the battery lamp power: own SpotLight3D energy =
## LIGHT_ENERGY * power, additive cone strength = power, lamp lens / warm emitter / FP glow dome
## emissive = full energy * power (dark at 0). At power 1.0 every value matches the original
## full-battery tuning exactly.
func _apply_flashlight() -> void:
	var lit: bool = _flashlight_on and _alive and _lamp_power > 0.0
	if _light != null:
		_light.spot_range = _flashlight_range
		_light.light_energy = (LIGHT_ENERGY * _lamp_power) if lit else 0.0
		_light.visible = _compute_light_visible()
	_apply_lamp_cone()   # additive beam cone follows lamp on/off + range + power (remote / Mimic avatars)
	if _art_root != null:
		# GLB operator: brighten the chest-lamp lens + warm emitter dot when on (scaled by battery
		# power), dead when off / empty.
		var mats: Script = _art_mats()
		if mats != null:
			var energy: float = (ART_LENS_ON_ENERGY * _lamp_power) if lit else 0.0
			mats.restyle(_art_root, "LampLens", ART_LENS_COLOR, energy, "emission")
			var warm_energy: float = (ART_WARM_EMITTER_ON_ENERGY * _lamp_power) if lit else 0.0
			mats.restyle(_art_root, "E_Warm", ART_WARM_EMITTER_COLOR, warm_energy, "emission")
		if _fp_lens_glow_mat != null:
			# FP-only lens dome: dark glass off, warm amber emissive lens on (tempered so it glows
			# amber instead of blowing out to white; dims with battery power).
			_fp_lens_glow_mat.albedo_color = _lamp_albedo(lit, FP_LENS_GLOW_OFF_ALBEDO, FP_LENS_GLOW_ON_ALBEDO)
			_fp_lens_glow_mat.emission = FP_LENS_GLOW_COLOR
			_fp_lens_glow_mat.emission_energy_multiplier = (FP_LENS_GLOW_ON_ENERGY * _lamp_power) if lit else 0.0
		return
	if _lens_mat != null:
		_lens_mat.emission_enabled = true
		_lens_mat.emission = Color(1.0, 0.93, 0.74)
		_lens_mat.emission_energy_multiplier = (3.2 * _lamp_power) if lit else 0.0
		_lens_mat.albedo_color = _lamp_albedo(lit, Color(0.26, 0.24, 0.19), Color(1.0, 0.93, 0.72))


func _apply_radio() -> void:
	if _art_root != null:
		# GLB operator: repurpose the pack/helmet E_Cyan status LEDs as radio transmit feedback
		# (dim teal when idle, sickly green while transmitting).
		var mats: Script = _art_mats()
		if mats != null:
			if _radio_on:
				mats.restyle(_art_root, "E_Cyan", ART_RADIO_TX_COLOR, ART_RADIO_TX_ENERGY, "both")
			else:
				mats.restyle(_art_root, "E_Cyan", ART_RADIO_IDLE_COLOR, ART_RADIO_IDLE_ENERGY, "both")
		return
	if _radio_mat != null:
		_radio_mat.emission_enabled = true
		_radio_mat.emission = Color(0.25, 1.0, 0.45)
		_radio_mat.emission_energy_multiplier = 3.4 if _radio_on else 0.0
		_radio_mat.albedo_color = Color(0.25, 1.0, 0.45) if _radio_on else Color(0.07, 0.13, 0.09)


func _apply_visibility() -> void:
	# Third person: whole body. Legacy set_first_person(true): whole body hidden.
	# Local first-person body view: torso/legs/left arm stay visible, head + visors hidden.
	var body_view: bool = _alive and (not _first_person or _fp_body_view)
	visible = _alive
	if _body != null:
		_body.visible = body_view
	if _light != null:
		_light.visible = _compute_light_visible()
	_apply_part_visibility()
	# First-person body parts must not cast weird self-shadows near the camera.
	var want_shadows_off: bool = _first_person or _fp_body_view
	if _body != null and want_shadows_off != _shadows_off:
		_shadows_off = want_shadows_off
		_set_shadow_recursive(_body, not want_shadows_off)
	_apply_lamp_cone()   # remote / Mimic beam cone follows alive / first-person visibility too


func _compute_light_visible() -> bool:
	if _external_flashlight:
		return false
	if not _flashlight_on or not _alive or _first_person or _fp_body_view:
		return false
	if _lamp_power <= 0.0:
		return false
	return true


## Per-part visibility for the GLB operator (or primitive fallback):
##  - first-person body view: hide helmet, every visor mesh (the selected visor is restored by
##    `_apply_visor()` when the view is left) and, while the viewmodel hand is shown, the right arm;
##  - everything else keeps its own visibility (visor selection / alive state on `_body`).
func _apply_part_visibility() -> void:
	if _body == null:
		return
	var fp_view: bool = _fp_body_view and not _first_person
	if _art_root != null:
		if _art_helmet != null and is_instance_valid(_art_helmet):
			_art_helmet.visible = not fp_view
		if fp_view:
			for key in _art_visor_nodes.keys():
				var v: Node3D = _art_visor_nodes[key] as Node3D
				if v != null and is_instance_valid(v):
					v.visible = false
		if _art_arm_r != null and is_instance_valid(_art_arm_r):
			_art_arm_r.visible = not (fp_view and _viewmodel_active)
		if _fp_lens_glow != null and is_instance_valid(_fp_lens_glow):
			_fp_lens_glow.visible = fp_view
		return
	# Primitive fallback body: HeadPivot carries head + visors + primitive lamp/radio.
	if _head_pivot != null and is_instance_valid(_head_pivot):
		_head_pivot.visible = not fp_view
	var hide_right_arm: bool = fp_view and _viewmodel_active
	for nm in PRIMITIVE_RIGHT_ARM_NODES:
		var n: Node = _body.get_node_or_null(nm)
		if n is Node3D:
			(n as Node3D).visible = not hide_right_arm


func _set_shadow_recursive(node: Node, enabled: bool) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in node.get_children():
		_set_shadow_recursive(c, enabled)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _to_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String:
		var s: String = value
		if s != "" and Color.html_is_valid(s):
			return Color.html(s)
	return fallback


func _normalize_visor(style: String) -> String:
	var s := style.strip_edges().to_lower()
	if VISOR_STYLES.has(s):
		return s
	return "standard"


func _make_mat(color: Color, roughness: float, metallic: float, emission: Color = Color(0, 0, 0), energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, mi_name: String = "Box") -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _attach_mesh(parent, bm, pos, mat, rot, mi_name)


func _attach_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3, mi_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = mi_name
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _add_capsule(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, mi_name: String = "Capsule") -> MeshInstance3D:
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	cm.radial_segments = 12
	cm.rings = 4
	return _attach_mesh(parent, cm, pos, mat, Vector3.ZERO, mi_name)


func _add_sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, mi_name: String = "Sphere") -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 14
	sm.rings = 7
	return _attach_mesh(parent, sm, pos, mat, Vector3.ZERO, mi_name)


func _add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, mi_name: String = "Cylinder") -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	return _attach_mesh(parent, cm, pos, mat, rot, mi_name)
