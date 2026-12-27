class_name RigAnimator
extends RefCounted
## Echo Descent - procedural gait / rig animation math (Milestone 6.5 Animation Pass, Phase A).
##
## Pure static, deterministic helpers for animating the articulated art-pack nodes (limbs, claws,
## tail, dish, reels, doors ...) without a skeleton or AnimationPlayer. No scene tree, autoload or
## engine time dependency: every function is a pure math function of its arguments, so it is
## headless-safe and testable (see tests/test_art.gd -> test_rig_animator).
##
## Gait conventions
## ----------------
## * `phase` is a wrapped walk-cycle angle in [0, TAU). It advances ONLY with distance travelled
##   (advance_phase): one full cycle = one stride length. A creature standing still (speed <= 0)
##   keeps its phase frozen - no moonwalking / foot-skating.
## * `side` selects the leg: 0 = first leg (left / tripod A), 1 = second leg (right / tripod B, half a
##   cycle later), 2 = third leg (same phase as 0 -> tripod gait for hexapods), ... i.e. a phase
##   offset of PI * side. For a biped use side 0 and 1; for a quadruped use 0,1,0,1 or 0,1,1,0 ...
## * step_swing(...) > 0 means the leg swings FORWARD. step_lift(...) >= 0 is the foot clearance curve:
##   the foot lifts only while that leg swings forward. Foot plants (touch-down) happen at
##   phase = k * PI; bob() is LOWEST there and highest at mid-stance (single support).
## * Every output is bounded by its amplitude argument (no NaN, no drift, no hidden state).
##
## Example - procedural leg cycle on a Watcher rig (call from _physics_process):
##     var phase := RigAnimator.advance_phase(_phase, _speed, delta, 1.35)
##     var planted := RigAnimator.step_crossed(_phase, phase)   # footstep SFX / noise hooks here
##     _phase = phase
##     _art_leg_l.rotation.x = RigAnimator.step_swing(phase, 0, 0.55)
##     _art_leg_r.rotation.x = RigAnimator.step_swing(phase, 1, 0.55)
##     _art_shin_l.rotation.x = -RigAnimator.step_lift(phase, 0, 0.9)   # knee bends during swing
##     _art_shin_r.rotation.x = -RigAnimator.step_lift(phase, 1, 0.9)
##     _visual_root.position.y = RigAnimator.bob(phase, 0.035)
##     _visual_root.rotation.z = RigAnimator.turn_lean(_prev_yaw, yaw, delta, 0.8)
##     _art_head.rotation.x = RigAnimator.idle_breath(_time, 0.03, 1.2)
##     _crouch = RigAnimator.crouch_amount(_crouch, 1.0, 4.0, delta)   # ease into a crouch
##     _art_torso.rotation.x = RigAnimator.damp(_art_torso.rotation.x, -0.2 * _crouch, 10.0, delta)

## Largest signed body roll (radians, ~20 deg) returned by turn_lean().
const MAX_TURN_LEAN := 0.35
## Smallest delta used for rate estimation in turn_lean() (avoids division by zero).
const MIN_TURN_DELTA := 0.001


# ---------------------------------------------------------------------------
# Phase / stride
# ---------------------------------------------------------------------------

## Wrap any phase into [0, TAU).
static func wrap_phase(phase: float) -> float:
	return fposmod(phase, TAU)


## Advance a gait phase strictly by distance travelled: phase += TAU * speed * delta / stride_length.
## Returns the wrapped phase in [0, TAU). While speed <= 0 (or delta <= 0 / invalid stride) the phase
## is held (only wrapped) - feet never skate on the spot. Splitting a move into any number of frames
## gives the same total advance (after `stride_length` metres the phase has advanced by exactly TAU).
static func advance_phase(phase: float, speed: float, delta: float, stride_length: float = 1.25) -> float:
	if speed <= 0.0 or delta <= 0.0 or stride_length <= 0.0:
		return wrap_phase(phase)
	if is_nan(speed) or is_nan(delta) or is_nan(stride_length) or is_inf(speed) or is_inf(stride_length):
		return wrap_phase(phase)
	return wrap_phase(phase + TAU * speed * delta / stride_length)


# ---------------------------------------------------------------------------
# Leg / body gait curves (all periodic in phase, bounded by their amplitude)
# ---------------------------------------------------------------------------

## Sine leg swing (radians if used as a rotation): positive = leg forward. side 0 and side 1 are
## exactly opposite in phase (offset PI * side; side 2 shares side 0's phase for a tripod gait).
static func step_swing(phase: float, side: int = 0, amplitude: float = 1.0) -> float:
	return sin(phase + PI * float(side)) * amplitude


## Non-negative foot-lift curve (metres / radians, caller's unit): the foot lifts while its leg swings
## forward (the positive half of step_swing) and is flat (0) during stance. Opposite sides alternate:
## step_lift(phase, 0) > 0 exactly while step_lift(phase, 1) == 0. Peak lift = amplitude at mid-swing.
static func step_lift(phase: float, side: int = 0, lift: float = 1.0) -> float:
	return maxf(0.0, sin(phase + PI * float(side))) * lift


## Double-frequency vertical body bob, range [-amplitude, +amplitude]: LOWEST at foot plants
## (phase = k * PI, where step_lift crosses to zero) and highest at mid-stance (phase = PI/2 + k*PI).
static func bob(phase: float, amplitude: float = 1.0) -> float:
	return -cos(2.0 * phase) * amplitude


## Lateral pelvis weight shift, range [-amount, +amount]: at phase PI/2 (side 0 mid-swing, side 1
## planted) it is -amount (toward side 1); at 3*PI/2 (side 0 planted) it is +amount (toward side 0).
## Positive values shift toward side 0's planted leg. Anti-phase between left and right stance.
static func weight_shift(phase: float, amount: float = 1.0) -> float:
	return -sin(phase) * amount


## Smoothed signed body roll / lean (radians, |result| < MAX_TURN_LEAN) from the yaw change over one
## frame. Positive yaw change (turning toward +yaw) gives a positive lean target. The yaw rate is
## saturated with x / (1 + |x|) so sharp turns stay bounded, and the result depends only on the yaw
## rate - splitting the same turn over more/fewer frames gives the same value (frame-rate
## independent). Wraps across the +-PI seam; delta is clamped to MIN_TURN_DELTA.
static func turn_lean(prev_yaw: float, yaw: float, delta: float, gain: float = 1.0) -> float:
	var dyaw := wrapf(yaw - prev_yaw, -PI, PI)
	var rate := dyaw / maxf(delta, MIN_TURN_DELTA)
	var x := rate * gain
	if is_nan(x) or is_inf(x):
		return 0.0
	return MAX_TURN_LEAN * (x / (1.0 + absf(x)))


## Idle breathing oscillation, range [-amplitude, +amplitude]: sin(time * rate) * amplitude.
## `rate` is in radians per second (1.2 -> ~5.2 s breath cycle).
static func idle_breath(time: float, amplitude: float = 1.0, rate: float = 1.2) -> float:
	return sin(time * rate) * amplitude


## Number of half-cycle foot plants crossed when moving from prev_phase to new_phase (foot plants
## occur every PI of phase = two per full stride, one per leg). Handles the 0/TAU wrap: e.g.
## prev 6.0 -> new 0.4 counts the plant at TAU. Returns 0 if no plant was crossed (or phases equal).
## Use it to trigger footstep SFX / noise events; call with (old_phase, advance_phase(old_phase, ...)).
static func step_crossed(prev_phase: float, new_phase: float) -> int:
	var a := wrap_phase(prev_phase)
	var b := new_phase
	if b < a:
		b += TAU
	var eps := 1e-6
	return int(floor(b / PI + eps)) - int(floor(a / PI + eps))


# ---------------------------------------------------------------------------
# Frame-rate independent smoothing / easing
# ---------------------------------------------------------------------------

## Frame-rate independent exponential approach toward target: rate is the decay constant (1/s).
## After time T the remaining error is exp(-rate * T) regardless of how T is split into frames.
## rate <= 0 or delta <= 0 returns current unchanged.
static func damp(current: float, target: float, rate: float, delta: float) -> float:
	if rate <= 0.0 or delta <= 0.0:
		return current
	var k := 1.0 - exp(-rate * delta)
	return current + (target - current) * k


## Vector3 version of damp() (component-wise exponential approach).
static func damp_vec(current: Vector3, target: Vector3, rate: float, delta: float) -> Vector3:
	if rate <= 0.0 or delta <= 0.0:
		return current
	var k := 1.0 - exp(-rate * delta)
	return current + (target - current) * k


## Angle version of damp() taking the shortest way around the circle (radians).
static func damp_angle(current: float, target: float, rate: float, delta: float) -> float:
	if rate <= 0.0 or delta <= 0.0:
		return current
	var k := 1.0 - exp(-rate * delta)
	return current + wrapf(target - current, -PI, PI) * k


## Crouch / stance blend: moves current toward target at a constant speed (units per second),
## clamped so it never overshoots. speed <= 0 or delta <= 0 returns current unchanged.
static func crouch_amount(current: float, target: float, speed: float, delta: float) -> float:
	if speed <= 0.0 or delta <= 0.0:
		return current
	return move_toward(current, target, speed * delta)
