extends RefCounted
## Milestone 6.5 — deterministic world animation math for Level / Hub / Airlock.
##
## Pure static, headless-safe, allocation-free helpers shared by `hub.gd`, `facility.gd`,
## `airlock.gd`, `supply_cache.gd` and `tests/test_level.gd`. No scene-tree, engine time or
## random state: callers own the accumulated local time and pass `delta` in, so re-entering a
## scene resets every phase and no animation can alter plan generation or gameplay state.
##
## All rotations are in radians, times in seconds. "Local axis" helpers return a signed angular
## velocity / offset that callers add to a stored rest rotation (never accumulate into the rest
## pose itself), so rest transforms stay intact when a scene is re-instantiated.

const REEL_COUNT := 12
## Tape reel base angular speeds (rad/s, sign = spin direction): slow archive reels vs fast
## capstan reels on the mainframe core/spire. Deterministic per index 0..11.
const REEL_SPEEDS: Array[float] = [1.05, -0.72, 0.48, -0.90, 1.85, -1.60, 0.62, -0.56, 0.52, -0.78, 1.35, -1.12]
## Fractional speed easing per reel (0 = constant, up to 0.62 = cautious reel that slows to ~38 %
## then picks back up). Capsules push/pull tape with hesitation; archive reels stay steadier.
const REEL_EASES: Array[float] = [0.18, 0.34, 0.62, 0.30, 0.16, 0.18, 0.40, 0.50, 0.55, 0.38, 0.22, 0.20]

## Generator flywheel base speeds (rad/s) / easing: generator 0 L,R then generator 1 L,R.
const FLYWHEEL_SPEEDS: Array[float] = [2.40, -2.15, 2.65, -2.35]
const FLYWHEEL_EASES: Array[float] = [0.12, 0.14, 0.16, 0.18]

## Supply cache hinge lid: swings open from 0 to -1.25 rad (art `Cache_Lid` rotation.x) in ~0.42 s.
const LID_OPEN_SECONDS := 0.42
const LID_OPEN_ANGLE := -1.25
const PRIMITIVE_LID_OPEN_ANGLE := -1.2915436   # deg_to_rad(-74.0), primitive fallback lid pivot

## Console accent pulse amplitudes (kept inside the Gameplay/CoopConsole energy envelopes so the
## online/offline brightness difference stays clearly readable).
const PAD_PULSE_AMP := 0.09
const ORB_PULSE_AMP := 0.07
const BEACON_PULSE_AMP := 0.12
const PRESS_DEPTH := 0.024
const PRESS_DURATION := 0.34


static func _is_ok(x: float) -> bool:
	return not (is_nan(x) or is_inf(x))


static func wrap_angle(angle: float) -> float:
	if not _is_ok(angle):
		return 0.0
	return wrapf(angle, -PI, PI)


## Deterministic reel angular velocity (rad/s, signed) at local time `time` for reel `index`.
static func reel_omega(index: int, time: float) -> float:
	var k: int = posmod(index, REEL_COUNT)
	var base: float = REEL_SPEEDS[k]
	var ease_k: float = REEL_EASES[k]
	var ph: float = float(k) * 0.73 + 0.2
	var mult: float = 1.0 - ease_k * (0.5 + 0.5 * sin(time * (0.32 + 0.05 * absf(base)) + ph))
	return base * mult


## Deterministic flywheel angular velocity (rad/s, signed) at local time `time`, index 0..3
## (generator 0 L/R = 0/1, generator 1 L/R = 2/3).
static func flywheel_omega(index: int, time: float) -> float:
	var k: int = posmod(index, FLYWHEEL_SPEEDS.size())
	var base: float = FLYWHEEL_SPEEDS[k]
	var ease_k: float = FLYWHEEL_EASES[k]
	var ph: float = float(k) * 1.31 + 0.45
	var mult: float = 1.0 - ease_k * (0.5 + 0.5 * sin(time * (0.45 + 0.07 * absf(base)) + ph))
	return base * mult


## Integrate one animation step with bounded wrapping (no unbounded angle drift).
static func spin_step(angle: float, omega: float, delta: float) -> float:
	if delta <= 0.0 or not _is_ok(omega) or not _is_ok(delta):
		return wrap_angle(angle)
	return wrap_angle(angle + omega * delta)


## Signal dish slow scan: local Y yaw (+-0.55 rad, ~37 s sweep) and small local X elevation nod.
static func dish_yaw(time: float) -> float:
	return 0.55 * sin(time * 0.17)


static func dish_pitch(time: float) -> float:
	return 0.10 * sin(time * 0.23 + 0.8)


## Elevator / lift arch ring angular velocity: slow idle, medium when armed/online, faster when
## unlocked (departure read). Matches the fixture fallback states.
static func lift_ring_omega(unlocked: bool, armed: bool) -> float:
	if unlocked:
		return 1.05
	if armed:
		return 0.55
	return 0.24


## Airlock exit hatch ring angular velocity: slow red idle, faster green ready, quick green while
## the countdown is departing, medium amber on host override.
static func hatch_ring_omega(state: String, departing: bool) -> float:
	if state == "ready":
		return 1.45 if departing else 0.65
	if state == "override":
		return 0.85
	return 0.20


## Generic bounded sinusoidal scale/energy factor: 1 + amplitude * sin(time * speed + phase).
static func pulse_factor(time: float, speed: float, phase: float, amplitude: float) -> float:
	return 1.0 + amplitude * sin(time * speed + phase)


## Co-op console per-part emissive factors around the online/offline base energies.
static func console_pad_factor(time: float, phase: float, online: bool, secondary: bool = false) -> float:
	var wave: float = sin(time * (2.2 if online else 1.4) + phase + (0.7 if secondary else 0.0))
	return 1.0 + PAD_PULSE_AMP * wave


static func console_orb_factor(time: float, phase: float, online: bool) -> float:
	return 1.0 + ORB_PULSE_AMP * sin(time * (1.55 if online else 1.15) + phase + 1.1)


static func console_beacon_factor(time: float, phase: float, online: bool) -> float:
	return 1.0 + BEACON_PULSE_AMP * sin(time * (3.1 if online else 2.4) + phase)


## Button press dip offset (negative = pressed down into the deck), returns 0 outside [0, duration).
static func press_dip(elapsed: float, duration: float = PRESS_DURATION, depth: float = PRESS_DEPTH) -> float:
	if elapsed <= 0.0 or elapsed >= duration or duration <= 0.0:
		return 0.0
	var k: float = clampf(elapsed / duration, 0.0, 1.0)
	return -depth * sin(PI * k)


## Cache lid opening curve: 0 at t=0 (closed) -> target at t>=duration (open), ease-out cubic.
static func lid_angle(elapsed: float, duration: float = LID_OPEN_SECONDS, target: float = LID_OPEN_ANGLE) -> float:
	if duration <= 0.0:
		return target
	return target * lid_open_progress(elapsed, duration)


static func lid_open_progress(elapsed: float, duration: float = LID_OPEN_SECONDS) -> float:
	if duration <= 0.0:
		return 1.0
	var k: float = clampf(elapsed / duration, 0.0, 1.0)
	var inv: float = 1.0 - k
	return 1.0 - inv * inv * inv
