#!/usr/bin/env python3
"""Echo Descent - gameplay sound family (footsteps, player, items, radio, world, monsters, UI).

All original, synthesized with the Python standard library through `audio_dsp.py` (16 kHz mono
PCM16 WAV, deterministic seeds). Each maker returns the int16 sample array from `finish(...)`.
"""
import math
import random

from audio_dsp import (SR, TAU, add_buzz, add_chitter, add_click, add_growl, add_hiss, add_noise,
                       add_ring, add_sweep, add_thud, add_tone, add_wet_rip, add_whoosh, bell, buf,
                       env_ar, finish, finish_loop, sm)


# ===========================================================================
# FOOTSTEPS (20): walk / metal / sprint / crouch / water x 4 variants
# Metal-clack robot footsteps: a hard metal sole striking the floor. Metal deck = instant bright
# snap + dense inharmonic steel-plate ring; concrete = crisp short clack + damped sole ping;
# sprint = double-edge clack + brief higher ring; crouch = muted metal tick + hydraulic hush;
# water = clack + wet splash/squelch + droplets. No low thuds / booms.
# ===========================================================================

def _foot_snap(out, t, amp, rnd, hpf, dur=0.02, tau=0.0022, lpf=None, attack=0.00025):
    """Very fast bright broadband snap (hard metal-on-surface contact transient)."""
    add_noise(out, t, dur, lambda tt: amp * sm(tt / attack) * math.exp(-tt / tau), rnd, lpf=lpf, hpf=hpf)


def _foot_modes(out, t, base, ratios, gains, decay, rnd, max_len=0.6, high_damp=0.30, detune=0.005, attack=0.0005):
    """Dense inharmonic metallic ring: every mode is a detuned pair and higher modes decay faster."""
    for k in range(len(ratios)):
        f = base * ratios[k]
        if f > 7200.0:
            f = 7200.0 - 45.0 * k
        d = max(0.008, decay / (1.0 + high_damp * k))
        ln = min(max_len, d * 6.0)
        g = gains[k]
        for det, w in ((-detune * 0.5, 1.0), (detune * 0.5, 0.55)):
            add_tone(out, t, ln, f * (1.0 + det),
                     lambda tt, dd=d, gg=g * w: gg * (1.0 - math.exp(-tt / attack)) * math.exp(-tt / dd),
                     phase=rnd.uniform(0.0, TAU))


def _foot_squash(out, gain=1.0):
    """Soft tanh saturation: tames transient peaks so the metallic clack/ring carries more RMS at the same peak."""
    for i in range(len(out)):
        out[i] = math.tanh(out[i] * gain)


def _foot_mix_layer(out, layer, rms_rel):
    """Mix `layer` into `out` so its RMS equals rms_rel x the current peak of `out` (consistent ring energy)."""
    op = max(abs(x) for x in out)
    if op < 1e-9:
        return
    lr = math.sqrt(sum(x * x for x in layer) / max(1, len(layer)))
    if lr < 1e-9:
        return
    g = (rms_rel * op) / lr
    for i in range(min(len(out), len(layer))):
        out[i] += layer[i] * g


def _foot_round(layer, drive=1.5):
    """Peak-normalise a layer then soft-saturate it: lowers modal crest so ring peaks cannot out-shout the transient."""
    pk = max(abs(x) for x in layer)
    if pk < 1e-9:
        return
    k = drive / pk
    n = math.tanh(drive)
    for i in range(len(layer)):
        layer[i] = math.tanh(layer[i] * k) / n


def _foot_servo_settle(out, t, dur, f0, f1, amp, v=0):
    """Quiet actuator settle after the foot has landed."""
    add_tone(out, t, dur, lambda tt: f0 + (f1 - f0) * sm(tt / max(dur * 0.7, 1e-4)),
             lambda tt: amp * env_ar(tt, dur, 0.012, dur * 0.55),
             harm=((1.0, 1.0), (2.0, 0.42), (3.0, 0.2), (4.0, 0.09)), fm=26.0 + 2.0 * v, fm_amp=2.4, fm_ratio=1.0)


def _foot_walk(v):
    """Concrete / stone: hard metal sole clack - crisp mid-high snap + tiny dry grit + short damped sole ping."""
    rnd = random.Random(1100 + v)
    dur = 0.23 + 0.015 * v
    out = buf(dur)
    # crisp mid-high clack transient (1.2-4.5 kHz), hard 1-2 ms attack
    add_click(out, 0.0015, 0.46, rnd, f_lo=1040.0 + 20.0 * v, f_hi=2360.0 + 30.0 * v, decay=0.0050, noise=0.58, dur=0.024)
    _foot_snap(out, 0.0012, 0.30, rnd, hpf=600.0, lpf=3000.0, dur=0.024, tau=0.0028)
    _foot_snap(out, 0.0018, 0.08, rnd, hpf=1450.0, lpf=3100.0, dur=0.011, tau=0.0012)
    # short muted sole ping (damped ~15-25 ms, dry - no long ring)
    base = 1430.0 + 35.0 * v
    _foot_modes(out, 0.0015, base, (1.0, 1.45, 1.95, 2.55, 3.15), (0.55, 0.42, 0.20, 0.08, 0.04), 0.0125 + 0.0012 * v, rnd,
                max_len=0.14, high_damp=0.36, detune=0.004, attack=0.0006)
    # tiny dry stone grit ticks
    add_noise(out, 0.006 + 0.002 * v, 0.03, lambda t: 0.24 * sm(t / 0.0006) * math.exp(-t / 0.0055), rnd, lpf=2900.0, hpf=750.0)
    add_noise(out, 0.022 + 0.004 * v, 0.02, lambda t: 0.14 * sm(t / 0.0006) * math.exp(-t / 0.004), rnd, lpf=3100.0, hpf=1000.0)
    # small muted sole mass (mid 230-300 Hz only, ~6 ms decay: no boom)
    add_tone(out, 0.0015, 0.03, lambda t: 240.0 + 70.0 * math.exp(-t / 0.006),
             lambda t: 0.16 * (1.0 - math.exp(-t / 0.0008)) * math.exp(-t / 0.005), harm=((1.0, 1.0), (2.0, 0.3)))
    _foot_squash(out, 1.55)
    return finish("footstep_walk_%d" % (v + 1), out, peak_db=-4.4, fade_in_ms=0.25, fade_out_ms=20.0, rms_floor_db=-40.0)


def _foot_metal(v):
    """Steel deck / metal-on-metal: instant snap + dense inharmonic steel-plate ring (880-1180 Hz base) + latch click."""
    rnd = random.Random(1200 + v)
    dur = 0.32 + 0.02 * v
    out = buf(dur)
    # 1) immediate hard impact (first 1-3 ms): bright metallic click + broadband snap (peak anchor)
    add_click(out, 0.0010, 0.72, rnd, f_lo=3200.0 + 140.0 * v, f_hi=6200.0 + 150.0 * v, decay=0.0032, noise=0.85, dur=0.02)
    _foot_snap(out, 0.0012, 0.62, rnd, hpf=1400.0, dur=0.024, tau=0.0022)
    _foot_snap(out, 0.0018, 0.34, rnd, hpf=3000.0, dur=0.014, tau=0.0012)
    # 2) layered metal: dense inharmonic steel plate ring (fundamental ~880-1180 Hz, modes up to ~7 kHz)
    #    + tiny secondary latch/bounce click ~14-22 ms after impact + short metallic sizzle
    lay = buf(dur)
    base = (880.0, 972.0, 1064.0, 1176.0)[v]
    ratios = (1.0, 1.33, 1.71, 2.05, 2.42, 2.86, 3.31, 4.05, 4.62, 5.35, 6.18, 7.0)
    gains = (1.0, 0.52, 0.95, 0.62, 0.88, 0.64, 0.82, 0.68, 0.80, 0.70, 0.64, 0.52)
    decay = 0.074 + 0.008 * v
    _foot_modes(lay, 0.0015, base, ratios, gains, decay, rnd, max_len=0.6, high_damp=0.08, detune=0.007, attack=0.0012)
    tb = 0.014 + 0.0025 * v
    add_click(lay, tb, 0.24, rnd, f_lo=2500.0 + 180.0 * v, f_hi=4800.0 + 160.0 * v, decay=0.003, noise=0.7, dur=0.014)
    add_click(lay, tb + 0.006, 0.11, rnd, f_lo=3600.0, f_hi=6000.0, decay=0.002, noise=0.6, dur=0.01)
    add_noise(lay, 0.002, 0.08, lambda t: 0.34 * sm(t / 0.0008) * math.exp(-t / 0.016), rnd, lpf=7200.0, hpf=2200.0,
              am=320.0 + 24.0 * v, am_depth=0.45)
    _foot_round(lay, 1.6)
    _foot_mix_layer(out, lay, 0.212)
    _foot_squash(out, 0.92)
    return finish("footstep_metal_%d" % (v + 1), out, peak_db=-4.2, fade_in_ms=0.25, fade_out_ms=45.0, rms_floor_db=-40.0)


def _foot_sprint(v):
    """Faster harder metal clack on concrete: double-edge click + brief higher ring (35-60 ms) + tiny hydraulic puff."""
    rnd = random.Random(1300 + v)
    dur = 0.205 + 0.014 * v
    out = buf(dur)
    # double-edge click (two hard edges ~3 ms apart) + snap
    add_click(out, 0.001, 0.50, rnd, f_lo=2300.0 + 130.0 * v, f_hi=5200.0 + 160.0 * v, decay=0.0028, noise=0.85, dur=0.016)
    add_click(out, 0.0040, 0.28, rnd, f_lo=2700.0 + 150.0 * v, f_hi=5800.0 + 140.0 * v, decay=0.0022, noise=0.8, dur=0.012)
    _foot_snap(out, 0.0012, 0.30, rnd, hpf=1800.0, dur=0.016, tau=0.0016)
    # brief higher ring (decay ~20-30 ms -> ~40-60 ms audible ring)
    base = 1680.0 + 150.0 * v
    _foot_modes(out, 0.0012, base, (1.0, 1.58, 1.95, 2.45, 2.95, 3.9), (0.42, 0.35, 0.24, 0.24, 0.17, 0.10), 0.020 + 0.003 * v, rnd,
                max_len=0.24, high_damp=0.30, detune=0.006, attack=0.0008)
    # tiny hydraulic puff
    add_hiss(out, 0.02, 0.075, 0.11, rnd, lpf=4200.0, hpf=1600.0, atk=0.008, decay=0.022)
    add_tone(out, 0.0015, 0.025, 320.0 + 12.0 * v, lambda t: 0.08 * (1.0 - math.exp(-t / 0.0008)) * math.exp(-t / 0.005), harm=((1.0, 1.0),))
    _foot_squash(out, 1.28)
    return finish("footstep_sprint_%d" % (v + 1), out, peak_db=-4.3, fade_in_ms=0.25, fade_out_ms=18.0, rms_floor_db=-40.0)


def _foot_crouch(v):
    """Very quiet soft muted metal tick/clack + quiet hydraulic/servo hush (subtle, no thump)."""
    rnd = random.Random(1400 + v)
    dur = 0.245 + 0.015 * v
    out = buf(dur)
    # soft muted metal tick (damped low-mid click + short damped metallic ping)
    add_click(out, 0.006, 0.42, rnd, f_lo=700.0 + 80.0 * v, f_hi=1600.0 + 90.0 * v, decay=0.005, noise=0.35, dur=0.02)
    _foot_modes(out, 0.006, 720.0 + 60.0 * v, (1.0, 1.5, 2.15), (0.16, 0.10, 0.06), 0.010 + 0.0012 * v, rnd,
                max_len=0.10, high_damp=0.35, detune=0.004, attack=0.0008)
    # quiet hydraulic / servo hush (soft body, no low thud)
    add_tone(out, 0.004, 0.21, lambda t: 185.0 + 40.0 * sm(t / 0.16), lambda t: 0.032 * env_ar(t, 0.21, 0.04, 0.08),
             harm=((1.0, 1.0), (2.0, 0.4), (3.0, 0.2)), fm=24.0, fm_amp=2.2, fm_ratio=1.0)
    add_hiss(out, 0.004, 0.20, 0.030, rnd, lpf=2000.0, hpf=500.0, atk=0.04, decay=0.075)
    add_click(out, 0.092 + 0.008 * v, 0.06, rnd, f_lo=1400.0, f_hi=2400.0, decay=0.003, noise=0.4, dur=0.014)
    return finish("footstep_crouch_%d" % (v + 1), out, peak_db=-5.8, fade_in_ms=3.0, fade_out_ms=26.0, rms_floor_db=-28.8)


def _foot_water(v):
    """Wet concrete / shallow puddle: metal clack on boot contact + wet splash/squelch flutter + droplets/ripple tail."""
    rnd = random.Random(1500 + v)
    dur = 0.33 + 0.02 * v
    out = buf(dur)
    # metal clack at boot contact (clear, though softened by water)
    add_click(out, 0.003, 0.42, rnd, f_lo=1700.0 + 110.0 * v, f_hi=3800.0 + 140.0 * v, decay=0.0035, noise=0.8, dur=0.02)
    _foot_snap(out, 0.002, 0.28, rnd, hpf=1200.0, dur=0.018, tau=0.0018)
    _foot_modes(out, 0.003, 1180.0 + 95.0 * v, (1.0, 1.66, 2.4, 3.2, 4.1), (0.28, 0.22, 0.15, 0.09, 0.05), 0.022 + 0.002 * v, rnd,
                max_len=0.18, high_damp=0.32, detune=0.005, attack=0.0008)
    # wet splash (fast band-noise burst) + squelch flutter + rising bubble blip
    add_noise(out, 0.006, 0.07, lambda t: 0.40 * sm(t / 0.002) * math.exp(-t / 0.017), rnd, lpf=3000.0 + 160.0 * v, hpf=450.0, am=160.0 + 12.0 * v, am_depth=0.5)
    add_noise(out, 0.016, 0.17, lambda t: 0.34 * sm(t / 0.012) * math.exp(-t / 0.055) * (0.6 + 0.4 * math.sin(TAU * (32.0 + 4.0 * v) * t + 1.0)), rnd, lpf=2100.0, hpf=420.0)
    add_tone(out, 0.040 + 0.006 * v, 0.08, lambda t: 430.0 + 190.0 * sm(t / 0.05), lambda t: 0.11 * bell(t, 0.08, 0.3), harm=((1.0, 1.0), (2.0, 0.25)))
    # droplets + tiny ripple tail
    t1 = 0.15 + 0.022 * v
    add_tone(out, t1, 0.12, lambda t: (720.0 + 50.0 * v) * (1.0 + 0.55 * sm(t / 0.03)), lambda t: 0.10 * (1.0 - math.exp(-t / 0.0015)) * math.exp(-t / 0.03), harm=((1.0, 1.0), (2.0, 0.2)))
    add_tone(out, t1 + 0.08 + 0.01 * v, 0.10, lambda t: (980.0 + 60.0 * v) * (1.0 + 0.4 * sm(t / 0.025)), lambda t: 0.06 * (1.0 - math.exp(-t / 0.0015)) * math.exp(-t / 0.026), harm=((1.0, 1.0), (2.0, 0.18)))
    add_tone(out, t1 + 0.145 + 0.012 * v, 0.08, lambda t: (1240.0 + 70.0 * v) * (1.0 + 0.35 * sm(t / 0.02)), lambda t: 0.035 * (1.0 - math.exp(-t / 0.0015)) * math.exp(-t / 0.02), harm=((1.0, 1.0), (2.0, 0.15)))
    add_noise(out, 0.12, 0.22, lambda t: 0.075 * sm(t / 0.035) * math.exp(-t / 0.09), rnd, lpf=2600.0, hpf=700.0, am=28.0, am_depth=0.4)
    _foot_squash(out, 1.22)
    return finish("footstep_water_%d" % (v + 1), out, peak_db=-4.5, fade_in_ms=0.4, fade_out_ms=32.0, rms_floor_db=-40.0)


# ===========================================================================
# PLAYER / ROBOT (6)
# ===========================================================================

def make_player_gear_shift():
    """Chunky ratchet clicks + servo blip + small hydraulic puff (swapping gear / item)."""
    dur = 0.5
    out = buf(dur)
    rnd = random.Random(2101)
    for i, (t, g) in enumerate(((0.02, 0.5), (0.085, 0.4), (0.14, 0.55), (0.19, 0.35))):
        add_click(out, t, g, rnd, f_lo=900.0, f_hi=2200.0, decay=0.007, noise=0.55, dur=0.03)
    add_thud(out, 0.15, 0.7, f_start=130.0, f_end=74.0, dur=0.12, decay=0.03)
    add_sweep(out, 0.10, 0.22, 150.0, 250.0, 0.22, harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.22), (4.0, 0.1)), fm=24.0, fm_amp=3.0)
    add_hiss(out, 0.2, 0.22, 0.22, rnd, lpf=3600.0, hpf=1400.0, atk=0.01, decay=0.06)
    return finish("player_gear_shift", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=25.0)


def make_player_servo_loop():
    """4 s loop-safe subtle servo bed: 100 Hz motor hum + gear whine + 14 Hz cooling rattle."""
    dur = 4.0
    out = buf(dur + 0.14)
    rnd = random.Random(2102)
    add_tone(out, 0.0, dur + 0.14, 100.0, lambda t: 0.20 * (0.85 + 0.15 * math.sin(TAU * 0.25 * t)),
             harm=((1.0, 1.0), (2.0, 0.35), (3.0, 0.18), (4.0, 0.08)))
    add_tone(out, 0.0, dur + 0.14, 50.0, lambda t: 0.12 * (0.9 + 0.1 * math.sin(TAU * 0.5 * t + 0.7)))
    add_tone(out, 0.0, dur + 0.14, 640.0, lambda t: 0.045 * (0.7 + 0.3 * math.sin(TAU * 0.25 * t)),
             fm=lambda t: 1.5 + 0.5 * math.sin(TAU * 0.5 * t), fm_amp=9.0)
    add_noise(out, 0.0, dur + 0.14, lambda t: 0.20 * (0.85 + 0.15 * math.sin(TAU * 0.5 * t)), rnd, lpf=1500.0, hpf=220.0, am=14.0, am_depth=0.35)
    return finish_loop("player_servo_loop", out, dur, peak_db=-5.0, rms_floor_db=-26.0)


def make_robot_hurt():
    """Metal impact clank + falling servo whine + electric fizz."""
    dur = 0.55
    out = buf(dur)
    rnd = random.Random(2103)
    add_thud(out, 0.004, 0.95, f_start=140.0, f_end=62.0, dur=0.18, decay=0.04, drive=0.6)
    add_ring(out, 0.006, 0.42, [(330.0, 1.0), (547.0, 0.8), (889.0, 0.6), (1410.0, 0.4), (2260.0, 0.25)], decay=0.11, rnd=rnd)
    add_sweep(out, 0.03, 0.34, 460.0, 165.0, 0.28, harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.3), (4.0, 0.15)), fm=28.0, fm_amp=14.0)
    add_noise(out, 0.02, 0.25, lambda t: 0.32 * sm(t / 0.005) * math.exp(-t / 0.06), rnd, lpf=4200.0, hpf=1100.0, am=46.0, am_depth=0.7)
    return finish("robot_hurt", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=30.0)


def make_robot_stun():
    """Stuttering electric buzz + wobbling servo + spark ticks."""
    dur = 0.95
    out = buf(dur)
    rnd = random.Random(2104)
    for i, (t, ln, g) in enumerate(((0.02, 0.18, 0.5), (0.24, 0.12, 0.42), (0.40, 0.22, 0.5), (0.66, 0.14, 0.38))):
        add_buzz(out, t, ln, 118.0 + 11 * i, g, harm_count=11)
        add_noise(out, t, ln, lambda tt, gg=g: 0.3 * gg * (0.5 + 0.5 * math.sin(TAU * 38.0 * tt)), rnd, lpf=4500.0, hpf=1500.0)
    add_tone(out, 0.05, 0.8, lambda t: 300.0 - 90.0 * math.sin(TAU * 5.0 * t), lambda t: 0.16 * env_ar(t, 0.8, 0.03, 0.2),
             harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.25)), fm=35.0, fm_amp=18.0)
    for t in (0.12, 0.33, 0.55, 0.71, 0.84):
        add_click(out, t, 0.28, rnd, f_lo=1800.0, f_hi=4200.0, decay=0.004, noise=0.8, dur=0.016)
    return finish("robot_stun", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=35.0)


def make_robot_death_powerdown():
    """2.4 s: dying turbine/servo pitch dive + buckling PSU hum + relay pops + final heavy collapse thunk."""
    dur = 2.4
    out = buf(dur)
    rnd = random.Random(2105)
    add_tone(out, 0.0, 1.9, lambda t: 540.0 * (0.06 ** (min(1.0, t / 1.9))),
             lambda t: 0.34 * sm(t / 0.02) * (1.0 - 0.55 * t / 1.9) * sm((1.9 - t) / 0.22),
             harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.25), (4.0, 0.12)), fm=lambda t: 30.0 + 20.0 * (t / 1.9), fm_amp=4.0)
    add_tone(out, 0.0, 1.7, lambda t: 55.0 * (0.55 ** (t / 1.7)),
             lambda t: 0.30 * sm(t / 0.05) * (1.0 - sm((t - 1.2) / 0.5)), harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.2)))
    add_noise(out, 0.02, 1.5, lambda t: 0.22 * sm(t / 0.02) * math.exp(-t / 0.7), rnd,
              lpf=lambda t: 3600.0 - 2200.0 * sm(t / 1.5), hpf=300.0, am=lambda t: 25.0 - 10.0 * (t / 1.5), am_depth=0.5)
    add_click(out, 0.03, 0.35, rnd, f_lo=1100.0, f_hi=2400.0, decay=0.010, noise=0.5)
    add_click(out, 0.52, 0.26, rnd, f_lo=900.0, f_hi=2000.0, decay=0.012, noise=0.5)
    add_thud(out, 0.66, 0.30, f_start=110.0, f_end=62.0, dur=0.09, decay=0.025)
    add_hiss(out, 0.75, 0.6, 0.22, rnd, lpf=3400.0, hpf=1200.0, atk=0.02, decay=0.2)
    add_thud(out, 1.92, 0.85, f_start=96.0, f_end=38.0, dur=0.34, decay=0.09, drive=0.8)
    add_click(out, 1.93, 0.30, rnd, f_lo=380.0, f_hi=1100.0, decay=0.02, noise=0.6, dur=0.09)
    return finish("robot_death_powerdown", out, peak_db=-3.0, fade_in_ms=2.0, fade_out_ms=80.0)


def make_robot_reboot():
    """1.4 s: relay tick, rising servo, POST-like two-note chirp, lock clunk + ring."""
    dur = 1.4
    out = buf(dur)
    rnd = random.Random(2106)
    add_click(out, 0.01, 0.5, rnd, f_lo=900.0, f_hi=1900.0, decay=0.012, noise=0.5)
    add_thud(out, 0.01, 0.35, f_start=110.0, f_end=60.0, dur=0.08, decay=0.02)
    add_sweep(out, 0.08, 0.42, 95.0, 330.0, 0.34, harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.25), (4.0, 0.12)), fm=21.0, fm_amp=4.0)
    add_hiss(out, 0.45, 0.3, 0.2, rnd, lpf=4200.0, hpf=1600.0, atk=0.01, decay=0.09)
    add_tone(out, 0.62, 0.11, 880.0, lambda t: 0.22 * env_ar(t, 0.11, 0.004, 0.02), harm=((1.0, 1.0), (3.0, 0.25)))
    add_tone(out, 0.76, 0.12, 1175.0, lambda t: 0.22 * env_ar(t, 0.12, 0.004, 0.025), harm=((1.0, 1.0), (3.0, 0.25)))
    add_click(out, 0.98, 0.32, rnd, f_lo=1100.0, f_hi=2200.0, decay=0.012, noise=0.5)
    add_thud(out, 0.98, 0.45, f_start=120.0, f_end=62.0, dur=0.1, decay=0.025)
    add_ring(out, 1.0, 0.14, [(420.0, 1.0), (705.0, 0.6), (1180.0, 0.4)], decay=0.08, rnd=rnd)
    return finish("robot_reboot", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=30.0)


# ===========================================================================
# ITEMS / LAMP / USE (12)
# ===========================================================================

def make_item_pickup():
    """Soft metallic tink + short rising two-tone loot blip."""
    dur = 0.3
    out = buf(dur)
    rnd = random.Random(3101)
    add_click(out, 0.004, 0.5, rnd, f_lo=1500.0, f_hi=3000.0, decay=0.009, noise=0.45)
    add_ring(out, 0.006, 0.30, [(1180.0, 1.0), (1870.0, 0.6), (2740.0, 0.35)], decay=0.07, rnd=rnd)
    add_tone(out, 0.05, 0.085, 1108.0, lambda t: 0.30 * env_ar(t, 0.085, 0.004, 0.02), harm=((1.0, 1.0), (2.0, 0.25)))
    add_tone(out, 0.14, 0.12, 1661.0, lambda t: 0.30 * env_ar(t, 0.12, 0.004, 0.04), harm=((1.0, 1.0), (2.0, 0.2)))
    return finish("item_pickup", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=25.0)


def make_item_equip():
    """Slide + buckle click + small metallic settle ring."""
    dur = 0.36
    out = buf(dur)
    rnd = random.Random(3102)
    add_whoosh(out, 0.0, 0.16, 0.36, rnd, f_start=900.0, f_peak=2600.0, f_end=1500.0, hpf=600.0, peak_at=0.5)
    add_click(out, 0.17, 0.55, rnd, f_lo=800.0, f_hi=1900.0, decay=0.012, noise=0.55)
    add_thud(out, 0.17, 0.45, f_start=130.0, f_end=78.0, dur=0.09, decay=0.02)
    add_ring(out, 0.175, 0.16, [(640.0, 1.0), (1010.0, 0.6), (1650.0, 0.35)], decay=0.06, rnd=rnd)
    return finish("item_equip", out, peak_db=-3.5, fade_in_ms=2.0, fade_out_ms=25.0)


def make_item_swap():
    """Double quick click (out/in) + low blip + cloth swish."""
    dur = 0.3
    out = buf(dur)
    rnd = random.Random(3103)
    add_whoosh(out, 0.0, 0.14, 0.3, rnd, f_start=1200.0, f_peak=2800.0, f_end=900.0, hpf=700.0, peak_at=0.4)
    add_click(out, 0.03, 0.5, rnd, f_lo=1100.0, f_hi=2400.0, decay=0.008, noise=0.5)
    add_click(out, 0.13, 0.55, rnd, f_lo=800.0, f_hi=1900.0, decay=0.010, noise=0.5)
    add_tone(out, 0.12, 0.09, 330.0, lambda t: 0.22 * env_ar(t, 0.09, 0.004, 0.03), harm=((1.0, 1.0), (2.0, 0.3)))
    return finish("item_swap", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=20.0)


def make_item_drop():
    """Floor thud + two clattering bounces + small rattle."""
    dur = 0.42
    out = buf(dur)
    rnd = random.Random(3104)
    add_thud(out, 0.004, 0.9, f_start=120.0, f_end=58.0, dur=0.14, decay=0.032, drive=0.4)
    add_click(out, 0.006, 0.45, rnd, f_lo=700.0, f_hi=1800.0, decay=0.012, noise=0.55)
    add_ring(out, 0.008, 0.25, [(760.0, 1.0), (1230.0, 0.6), (1950.0, 0.35)], decay=0.06, rnd=rnd)
    for t, g in ((0.13, 0.42), (0.21, 0.26), (0.275, 0.14)):
        add_click(out, t, g, rnd, f_lo=900.0, f_hi=2400.0, decay=0.007, noise=0.55, dur=0.03)
        add_thud(out, t, g * 0.6, f_start=150.0, f_end=90.0, dur=0.05, decay=0.012)
    return finish("item_drop", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=25.0)


def make_chest_lamp_on():
    """Switch click + warm hum bloom + tiny filament ping."""
    dur = 0.32
    out = buf(dur)
    rnd = random.Random(3105)
    add_click(out, 0.004, 0.55, rnd, f_lo=1100.0, f_hi=2400.0, decay=0.010, noise=0.5)
    add_tone(out, 0.02, 0.24, 110.0, lambda t: 0.30 * sm(t / 0.03) * sm((0.24 - t) / 0.12), harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.3), (4.0, 0.15)))
    add_sweep(out, 0.02, 0.12, 240.0, 440.0, 0.16, harm=((1.0, 1.0), (2.0, 0.3)))
    add_tone(out, 0.05, 0.2, 1320.0, lambda t: 0.06 * sm(t / 0.01) * math.exp(-t / 0.06))
    return finish("chest_lamp_on", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=30.0)


def make_chest_lamp_off():
    """Click + falling hum cut."""
    dur = 0.26
    out = buf(dur)
    rnd = random.Random(3106)
    add_click(out, 0.004, 0.55, rnd, f_lo=900.0, f_hi=2100.0, decay=0.010, noise=0.5)
    add_tone(out, 0.006, 0.2, lambda t: 210.0 * (0.42 ** (t / 0.2)), lambda t: 0.30 * sm(t / 0.008) * sm((0.2 - t) / 0.13),
             harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.25)))
    return finish("chest_lamp_off", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=25.0)


def make_chest_lamp_flicker():
    """Three electrical crackle-buzz stutters + glass tink."""
    dur = 0.56
    out = buf(dur)
    rnd = random.Random(3107)
    for i, (t, ln, g) in enumerate(((0.01, 0.09, 0.5), (0.16, 0.05, 0.36), (0.26, 0.14, 0.48), (0.44, 0.06, 0.3))):
        add_buzz(out, t, ln, 104.0 + 9 * i, g, harm_count=9)
        add_noise(out, t, ln, lambda tt, gg=g: 0.42 * gg * sm(tt / 0.002) * math.exp(-tt / (ln * 0.5)), rnd, lpf=5200.0, hpf=1400.0)
        add_click(out, t, 0.3 * g + 0.1, rnd, f_lo=1600.0, f_hi=3400.0, decay=0.004, noise=0.7, dur=0.014)
    return finish("chest_lamp_flicker", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=25.0)


def make_battery_pack_use():
    """Latch click + slide + power-up whine + double beep + vent puff."""
    dur = 0.95
    out = buf(dur)
    rnd = random.Random(3108)
    add_click(out, 0.01, 0.5, rnd, f_lo=850.0, f_hi=1900.0, decay=0.012, noise=0.55)
    add_whoosh(out, 0.02, 0.14, 0.3, rnd, f_start=800.0, f_peak=2200.0, f_end=1200.0, hpf=500.0)
    add_thud(out, 0.15, 0.45, f_start=125.0, f_end=70.0, dur=0.09, decay=0.022)
    add_sweep(out, 0.17, 0.36, 150.0, 420.0, 0.34, harm=((1.0, 1.0), (2.0, 0.42), (3.0, 0.22), (4.0, 0.1)), fm=24.0, fm_amp=4.0)
    add_tone(out, 0.58, 0.08, 1175.0, lambda t: 0.26 * env_ar(t, 0.08, 0.004, 0.02), harm=((1.0, 1.0), (3.0, 0.2)))
    add_tone(out, 0.68, 0.10, 1568.0, lambda t: 0.26 * env_ar(t, 0.10, 0.004, 0.03), harm=((1.0, 1.0), (3.0, 0.2)))
    add_hiss(out, 0.74, 0.18, 0.22, rnd, lpf=4000.0, hpf=1500.0, atk=0.01, decay=0.06)
    return finish("battery_pack_use", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=30.0)


def make_stun_swing():
    """Baton swing whoosh + faint electric hum tail."""
    dur = 0.34
    out = buf(dur)
    rnd = random.Random(3109)
    add_whoosh(out, 0.0, 0.24, 0.8, rnd, f_start=520.0, f_peak=2300.0, f_end=480.0, hpf=260.0, peak_at=0.42)
    add_tone(out, 0.03, 0.2, 120.0, lambda t: 0.16 * bell(t, 0.2, 0.45), harm=((1.0, 1.0), (3.0, 0.4), (5.0, 0.22)))
    add_click(out, 0.11, 0.14, rnd, f_lo=1800.0, f_hi=3600.0, decay=0.005, noise=0.6, dur=0.018)
    return finish("stun_swing", out, peak_db=-3.5, fade_in_ms=2.0, fade_out_ms=25.0)


def make_stun_zap():
    """Sharp electric snap + harsh crackling buzz stutters + high sizzle."""
    dur = 0.65
    out = buf(dur)
    rnd = random.Random(3110)
    add_click(out, 0.004, 0.9, rnd, f_lo=1600.0, f_hi=4200.0, decay=0.006, noise=0.9, dur=0.02)
    add_noise(out, 0.0, 0.12, lambda t: 0.7 * sm(t / 0.001) * math.exp(-t / 0.03), rnd, lpf=6200.0, hpf=1800.0)
    for t, ln, f, g in ((0.02, 0.12, 96.0, 0.5), (0.16, 0.08, 118.0, 0.42), (0.27, 0.14, 88.0, 0.5), (0.45, 0.1, 130.0, 0.36)):
        add_buzz(out, t, ln, f, g, harm_count=13)
        add_noise(out, t, ln, lambda tt, gg=g: 0.5 * gg * (0.4 + 0.6 * abs(math.sin(TAU * 57.0 * tt))), rnd, lpf=5600.0, hpf=1300.0)
    add_tone(out, 0.02, 0.5, lambda t: 720.0 - 240.0 * (t / 0.5), lambda t: 0.14 * sm(t / 0.01) * sm((0.5 - t) / 0.2), fm=40.0, fm_amp=24.0)
    for t in (0.07, 0.14, 0.22, 0.34, 0.41, 0.53):
        add_click(out, t, 0.3, rnd, f_lo=2000.0, f_hi=4600.0, decay=0.003, noise=0.85, dur=0.012)
    return finish("stun_zap", out, peak_db=-2.6, fade_in_ms=1.0, fade_out_ms=30.0)


def make_motion_sensor_arm():
    """Two rising detector beeps + arming click + faint static tail."""
    dur = 0.55
    out = buf(dur)
    rnd = random.Random(3111)
    add_click(out, 0.01, 0.42, rnd, f_lo=1000.0, f_hi=2200.0, decay=0.010, noise=0.5)
    for t, f, ln in ((0.06, 1318.0, 0.085), (0.18, 1760.0, 0.105)):
        add_tone(out, t, ln, f, lambda tt, ll=ln: 0.34 * env_ar(tt, ll, 0.005, 0.025), harm=((1.0, 1.0), (2.0, 0.18), (3.0, 0.08)))
    add_noise(out, 0.28, 0.24, lambda t: 0.12 * sm(t / 0.01) * sm((0.24 - t) / 0.12), rnd, lpf=3600.0, hpf=1100.0)
    add_tone(out, 0.29, 0.16, 880.0, lambda t: 0.06 * sm(t / 0.01) * sm((0.16 - t) / 0.08))
    return finish("motion_sensor_arm", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=25.0)


def make_motion_sensor_ping():
    """Sonar-style detector ping with two echoes."""
    dur = 0.85
    out = buf(dur)
    rnd = random.Random(3112)
    for t, g, f in ((0.01, 0.8, 1480.0), (0.2, 0.34, 1480.0), (0.38, 0.16, 1470.0)):
        add_tone(out, t, 0.5, f, lambda tt, gg=g: gg * (1.0 - math.exp(-tt / 0.002)) * math.exp(-tt / 0.11),
                 harm=((1.0, 1.0), (2.0, 0.22), (3.0, 0.08)))
    add_hiss(out, 0.0, 0.08, 0.25, rnd, lpf=5000.0, hpf=1800.0, atk=0.002, decay=0.02)
    return finish("motion_sensor_ping", out, peak_db=-3.2, fade_in_ms=1.0, fade_out_ms=50.0)


# ===========================================================================
# WALKIE / RADIO (7)
# ===========================================================================

def make_walkie_on():
    """Switch click + static burst + short squelch tail."""
    dur = 0.46
    out = buf(dur)
    rnd = random.Random(4101)
    add_click(out, 0.008, 0.55, rnd, f_lo=850.0, f_hi=2000.0, decay=0.012, noise=0.5)
    add_noise(out, 0.03, 0.3, lambda t: 0.5 * sm(t / 0.01) * math.exp(-t / 0.1), rnd, lpf=3400.0, hpf=500.0, am=11.0, am_depth=0.3)
    add_tone(out, 0.2, 0.14, 2100.0, lambda t: 0.14 * bell(t, 0.14, 0.4), harm=((1.0, 1.0), (2.0, 0.12)))
    add_click(out, 0.36, 0.22, rnd, f_lo=1200.0, f_hi=2400.0, decay=0.008, noise=0.5)
    return finish("walkie_on", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=25.0)


def make_walkie_off():
    """Click + static cut (fast falling squelch)."""
    dur = 0.3
    out = buf(dur)
    rnd = random.Random(4102)
    add_click(out, 0.006, 0.55, rnd, f_lo=800.0, f_hi=1800.0, decay=0.012, noise=0.5)
    add_noise(out, 0.0, 0.16, lambda t: 0.42 * sm(t / 0.004) * math.exp(-t / 0.04), rnd, lpf=lambda t: 3400.0 - 1800.0 * sm(t / 0.16), hpf=450.0)
    return finish("walkie_off", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=25.0)


def make_walkie_ptt_down():
    """Push-to-talk: crisp click + low pop + tiny static chirp onset."""
    dur = 0.2
    out = buf(dur)
    rnd = random.Random(4103)
    add_click(out, 0.004, 0.7, rnd, f_lo=1300.0, f_hi=3000.0, decay=0.007, noise=0.55, dur=0.03)
    add_thud(out, 0.004, 0.45, f_start=170.0, f_end=95.0, dur=0.07, decay=0.018)
    add_noise(out, 0.02, 0.14, lambda t: 0.22 * sm(t / 0.01) * sm((0.14 - t) / 0.06), rnd, lpf=3200.0, hpf=600.0)
    add_tone(out, 0.02, 0.1, 1650.0, lambda t: 0.07 * bell(t, 0.1, 0.3))
    return finish("walkie_ptt_down", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=20.0)


def make_walkie_ptt_up():
    """Release: click + falling squelch noise burst."""
    dur = 0.26
    out = buf(dur)
    rnd = random.Random(4104)
    add_click(out, 0.004, 0.5, rnd, f_lo=1100.0, f_hi=2600.0, decay=0.007, noise=0.55, dur=0.03)
    add_noise(out, 0.0, 0.2, lambda t: 0.5 * sm(t / 0.005) * math.exp(-t / 0.055), rnd, lpf=lambda t: 3600.0 - 1600.0 * sm(t / 0.2), hpf=520.0, am=28.0, am_depth=0.4)
    return finish("walkie_ptt_up", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=25.0)


def make_radio_static_loop():
    """5 s loop: band-limited radio static hiss + crackles + faint carrier hum."""
    dur = 5.0
    out = buf(dur + 0.16)
    rnd = random.Random(4105)
    add_noise(out, 0.0, dur + 0.16, lambda t: 0.50 * (0.86 + 0.09 * math.sin(TAU * 0.4 * t) + 0.05 * math.sin(TAU * 1.0 * t + 0.5)),
              rnd, lpf=lambda t: 3300.0 + 500.0 * math.sin(TAU * 0.2 * t), hpf=480.0, am=7.0, am_depth=0.25)
    add_noise(out, 0.0, dur + 0.16, lambda t: 0.14 * (0.8 + 0.2 * math.sin(TAU * 0.6 * t)), rnd, lpf=6800.0, hpf=2400.0)
    add_tone(out, 0.0, dur + 0.16, 100.0, lambda t: 0.06 * (0.8 + 0.2 * math.sin(TAU * 0.4 * t)), harm=((1.0, 1.0), (2.0, 0.4)))
    t = 0.2
    while t < dur - 0.2:
        if rnd.random() < 0.6:
            add_click(out, t, rnd.uniform(0.10, 0.34), rnd, f_lo=rnd.uniform(1200.0, 2200.0), f_hi=rnd.uniform(3000.0, 4200.0),
                      decay=rnd.uniform(0.003, 0.007), noise=0.9, dur=0.014)
        t += rnd.uniform(0.08, 0.24)
    return finish_loop("radio_static_loop", out, dur, peak_db=-5.0, rms_floor_db=-25.0)


def make_radio_squelch():
    """Classic squelch tail: sharp noise burst falling away + relay click."""
    dur = 0.42
    out = buf(dur)
    rnd = random.Random(4106)
    add_click(out, 0.004, 0.55, rnd, f_lo=1000.0, f_hi=2300.0, decay=0.008, noise=0.5)
    add_noise(out, 0.0, 0.34, lambda t: 0.75 * sm(t / 0.004) * math.exp(-t / 0.085), rnd,
              lpf=lambda t: 4200.0 - 2200.0 * sm(t / 0.34), hpf=520.0, am=lambda t: 34.0 - 16.0 * (t / 0.34), am_depth=0.35)
    add_tone(out, 0.02, 0.16, lambda t: 1850.0 - 600.0 * sm(t / 0.16), lambda t: 0.12 * sm(t / 0.01) * math.exp(-t / 0.05))
    return finish("radio_squelch", out, peak_db=-3.6, fade_in_ms=1.0, fade_out_ms=30.0)


def make_radio_hijack_surge():
    """1.2 s: dissonant rising carriers + ring-mod growl + stutter gating + crackle."""
    dur = 1.2
    out = buf(dur)
    rnd = random.Random(4107)
    add_tone(out, 0.0, 1.1, lambda t: 520.0 + 900.0 * sm(t / 1.0), lambda t: 0.30 * sm(t / 0.04) * (1.0 - sm((t - 0.9) / 0.2)),
             harm=((1.0, 1.0), (2.0, 0.35), (3.0, 0.2)), fm=lambda t: 31.0 + 14.0 * t, fm_amp=22.0)
    add_tone(out, 0.05, 1.05, lambda t: 780.0 + 1400.0 * sm(t / 1.0), lambda t: 0.24 * sm(t / 0.05) * (1.0 - sm((t - 0.88) / 0.18)),
             harm=((1.0, 1.0), (1.5, 0.4), (2.5, 0.3)), fm=lambda t: 47.0, fm_amp=30.0)
    add_noise(out, 0.0, 1.12, lambda t: 0.36 * sm(t / 0.03) * (1.0 - sm((t - 0.95) / 0.2)) * (0.35 + 0.65 * (0.5 + 0.5 * math.sin(TAU * 9.0 * t))),
              rnd, lpf=lambda t: 1800.0 + 2600.0 * sm(t / 0.8), hpf=420.0, am=23.0, am_depth=0.5)
    for t, g in ((0.06, 0.3), (0.22, 0.24), (0.37, 0.32), (0.55, 0.26), (0.7, 0.34), (0.9, 0.24)):
        add_click(out, t, g, rnd, f_lo=1500.0, f_hi=3800.0, decay=0.004, noise=0.8, dur=0.015)
    return finish("radio_hijack_surge", out, peak_db=-2.8, fade_in_ms=2.0, fade_out_ms=60.0)


# ===========================================================================
# WORLD / INTERACTABLES / TRAPS (25)
# ===========================================================================

def make_keycard_swipe():
    """Card swish + two short reader beeps."""
    dur = 0.46
    out = buf(dur)
    rnd = random.Random(5101)
    add_whoosh(out, 0.0, 0.2, 0.5, rnd, f_start=1200.0, f_peak=2900.0, f_end=900.0, hpf=800.0, peak_at=0.5)
    add_tone(out, 0.22, 0.07, 1568.0, lambda t: 0.34 * env_ar(t, 0.07, 0.004, 0.02), harm=((1.0, 1.0), (2.0, 0.15)))
    add_tone(out, 0.33, 0.09, 1568.0, lambda t: 0.34 * env_ar(t, 0.09, 0.004, 0.03), harm=((1.0, 1.0), (2.0, 0.15)))
    add_click(out, 0.215, 0.2, rnd, f_lo=1400.0, f_hi=3000.0, decay=0.006, noise=0.4, dur=0.02)
    return finish("keycard_swipe", out, peak_db=-4.0, fade_in_ms=2.0, fade_out_ms=25.0)


def make_keycard_denied():
    """Low double buzzer."""
    dur = 0.42
    out = buf(dur)
    add_buzz(out, 0.01, 0.13, 166.0, 0.5, harm_count=9)
    add_buzz(out, 0.19, 0.16, 156.0, 0.5, harm_count=9)
    return finish("keycard_denied", out, peak_db=-4.5, fade_in_ms=2.0, fade_out_ms=25.0)


def make_power_cell_insert():
    """Slide click + latch clunk + rising power hum + lock tick."""
    dur = 0.82
    out = buf(dur)
    rnd = random.Random(5103)
    add_whoosh(out, 0.0, 0.14, 0.34, rnd, f_start=900.0, f_peak=2400.0, f_end=1400.0, hpf=600.0)
    add_thud(out, 0.16, 0.75, f_start=128.0, f_end=64.0, dur=0.12, decay=0.03, drive=0.4)
    add_click(out, 0.165, 0.45, rnd, f_lo=800.0, f_hi=1900.0, decay=0.012, noise=0.5)
    add_tone(out, 0.2, 0.5, lambda t: 80.0 + 90.0 * sm(t / 0.32), lambda t: 0.32 * sm(t / 0.06) * sm((0.5 - t) / 0.16),
             harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.25), (4.0, 0.12)))
    add_click(out, 0.7, 0.3, rnd, f_lo=1200.0, f_hi=2500.0, decay=0.008, noise=0.5)
    return finish("power_cell_insert", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=30.0)


def make_console_press():
    """Chunky mechanical key press: down click + spring return + tiny beep."""
    dur = 0.16
    out = buf(dur)
    rnd = random.Random(5104)
    add_click(out, 0.004, 0.6, rnd, f_lo=1300.0, f_hi=2900.0, decay=0.007, noise=0.5, dur=0.03)
    add_thud(out, 0.004, 0.42, f_start=180.0, f_end=98.0, dur=0.06, decay=0.016)
    add_click(out, 0.058, 0.26, rnd, f_lo=1700.0, f_hi=3400.0, decay=0.005, noise=0.5, dur=0.02)
    add_tone(out, 0.02, 0.07, 1320.0, lambda t: 0.10 * env_ar(t, 0.07, 0.004, 0.02), harm=((1.0, 1.0), (2.0, 0.12)))
    return finish("console_press", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=20.0)


def make_console_sync_confirm():
    """Rising two-note chime + soft relay tick + hum tail."""
    dur = 0.62
    out = buf(dur)
    rnd = random.Random(5105)
    add_click(out, 0.006, 0.26, rnd, f_lo=1100.0, f_hi=2400.0, decay=0.008, noise=0.45, dur=0.03)
    add_tone(out, 0.02, 0.2, 659.3, lambda t: 0.36 * env_ar(t, 0.2, 0.006, 0.08), harm=((1.0, 1.0), (2.0, 0.3), (3.0, 0.12)))
    add_tone(out, 0.17, 0.4, 987.8, lambda t: 0.4 * env_ar(t, 0.4, 0.006, 0.2), harm=((1.0, 1.0), (2.0, 0.3), (3.0, 0.12)))
    add_tone(out, 0.17, 0.4, 1318.5, lambda t: 0.1 * env_ar(t, 0.4, 0.01, 0.22))
    return finish("console_sync_confirm", out, peak_db=-3.8, fade_in_ms=1.0, fade_out_ms=40.0)


def make_console_error():
    """Two descending low buzzes."""
    dur = 0.46
    out = buf(dur)
    add_buzz(out, 0.01, 0.14, 208.0, 0.5, harm_count=9)
    add_buzz(out, 0.19, 0.18, 156.0, 0.5, harm_count=9)
    return finish("console_error", out, peak_db=-4.5, fade_in_ms=2.0, fade_out_ms=30.0)


def make_cache_latch():
    """Heavy metal latch clunk + spring click + small ring."""
    dur = 0.36
    out = buf(dur)
    rnd = random.Random(5107)
    add_thud(out, 0.006, 0.85, f_start=126.0, f_end=62.0, dur=0.14, decay=0.032, drive=0.5)
    add_click(out, 0.008, 0.5, rnd, f_lo=700.0, f_hi=1700.0, decay=0.014, noise=0.55)
    add_ring(out, 0.01, 0.24, [(520.0, 1.0), (845.0, 0.7), (1390.0, 0.4)], decay=0.08, rnd=rnd)
    add_click(out, 0.085, 0.3, rnd, f_lo=1500.0, f_hi=2900.0, decay=0.006, noise=0.55, dur=0.02)
    add_click(out, 0.125, 0.16, rnd, f_lo=1900.0, f_hi=3200.0, decay=0.005, noise=0.5, dur=0.02)
    return finish("cache_latch", out, peak_db=-3.3, fade_in_ms=1.0, fade_out_ms=25.0)


def make_cache_open():
    """Latch tick + hydraulic hiss + hinge creak + lid thump."""
    dur = 1.12
    out = buf(dur)
    rnd = random.Random(5108)
    add_click(out, 0.008, 0.5, rnd, f_lo=800.0, f_hi=1800.0, decay=0.012, noise=0.5)
    add_hiss(out, 0.05, 0.42, 0.42, rnd, lpf=lambda t: 4200.0 - 1500.0 * sm(t / 0.42), hpf=1700.0, atk=0.02, decay=0.16)
    add_tone(out, 0.3, 0.46, lambda t: 178.0 + 62.0 * sm(t / 0.46), lambda t: 0.2 * env_ar(t, 0.46, 0.06, 0.14) * (0.6 + 0.4 * math.sin(TAU * 17.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.3), (4.0, 0.15)), fm=23.0, fm_amp=6.0)
    add_thud(out, 0.86, 0.8, f_start=98.0, f_end=48.0, dur=0.2, decay=0.05, drive=0.5)
    add_click(out, 0.862, 0.35, rnd, f_lo=520.0, f_hi=1400.0, decay=0.016, noise=0.5, dur=0.06)
    add_ring(out, 0.87, 0.2, [(330.0, 1.0), (540.0, 0.7), (890.0, 0.4)], decay=0.09, rnd=rnd)
    return finish("cache_open", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=40.0)


def make_elevator_arrive():
    """1.4 s: settling low rumble + bright arrival bell + clunk."""
    dur = 1.4
    out = buf(dur)
    rnd = random.Random(5109)
    add_noise(out, 0.0, 0.7, lambda t: 0.5 * sm(t / 0.05) * (1.0 - sm((t - 0.3) / 0.38)), rnd, lpf=260.0, hpf=35.0)
    add_tone(out, 0.0, 0.62, 46.0, lambda t: 0.34 * sm(t / 0.05) * (1.0 - sm((t - 0.25) / 0.36)), harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.2)))
    add_thud(out, 0.48, 0.55, f_start=86.0, f_end=44.0, dur=0.2, decay=0.05, drive=0.4)
    add_click(out, 0.482, 0.3, rnd, f_lo=600.0, f_hi=1500.0, decay=0.014, noise=0.5)
    add_tone(out, 0.2, 0.9, 1046.5, lambda t: 0.42 * (1.0 - math.exp(-t / 0.002)) * math.exp(-t / 0.3),
             harm=((1.0, 1.0), (2.0, 0.5), (2.76, 0.32), (4.1, 0.16)))
    add_tone(out, 0.205, 0.8, 1570.0, lambda t: 0.12 * math.exp(-t / 0.16))
    return finish("elevator_arrive", out, peak_db=-3.4, fade_in_ms=2.0, fade_out_ms=60.0)


def make_elevator_door_open():
    """1.3 s: motor whine + sliding door hiss + rubber stop thud + latch click."""
    dur = 1.3
    out = buf(dur)
    rnd = random.Random(5110)
    add_tone(out, 0.02, 0.95, lambda t: 140.0 + 78.0 * sm(t / 0.25) - 30.0 * sm((t - 0.7) / 0.25),
             lambda t: 0.26 * env_ar(t, 0.95, 0.05, 0.14), harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.22), (4.0, 0.1)), fm=26.0, fm_amp=4.0)
    add_noise(out, 0.08, 0.85, lambda t: 0.34 * env_ar(t, 0.85, 0.08, 0.16), rnd, lpf=1900.0, hpf=320.0, am=22.0, am_depth=0.4)
    add_thud(out, 0.96, 0.75, f_start=104.0, f_end=52.0, dur=0.16, decay=0.04, drive=0.5)
    add_ring(out, 0.965, 0.22, [(360.0, 1.0), (590.0, 0.7), (960.0, 0.4)], decay=0.09, rnd=rnd)
    add_click(out, 1.06, 0.3, rnd, f_lo=1000.0, f_hi=2200.0, decay=0.010, noise=0.5)
    return finish("elevator_door_open", out, peak_db=-3.5, fade_in_ms=2.0, fade_out_ms=40.0)


def make_elevator_motor_loop():
    """6 s loop: elevator motor hum + gear-whirr noise + low rumble (all periodic)."""
    dur = 6.0
    out = buf(dur + 0.16)
    rnd = random.Random(5111)
    add_tone(out, 0.0, dur + 0.16, 46.0, lambda t: 0.30 * (0.9 + 0.1 * math.sin(TAU * (1.0 / 6.0) * t)),
             harm=((1.0, 1.0), (2.0, 0.55), (3.0, 0.3), (4.0, 0.16), (6.0, 0.08)))
    add_tone(out, 0.0, dur + 0.16, 92.0, lambda t: 0.12 * (0.8 + 0.2 * math.sin(TAU * (2.0 / 6.0) * t + 0.6)))
    add_tone(out, 0.0, dur + 0.16, 372.0, lambda t: 0.06 * (0.7 + 0.3 * math.sin(TAU * (3.0 / 6.0) * t)), fm=2.0, fm_amp=6.0)
    add_noise(out, 0.0, dur + 0.16, lambda t: 0.34 * (0.85 + 0.15 * math.sin(TAU * (2.0 / 6.0) * t)), rnd, lpf=1300.0, hpf=120.0, am=12.0, am_depth=0.45)
    add_noise(out, 0.0, dur + 0.16, lambda t: 0.10 * (0.7 + 0.3 * math.sin(TAU * (4.0 / 6.0) * t)), rnd, lpf=3200.0, hpf=1100.0)
    return finish_loop("elevator_motor_loop", out, dur, peak_db=-5.0, rms_floor_db=-25.0)


def make_door_open():
    """Pneumatic hiss + hinge creak + latch click."""
    dur = 0.9
    out = buf(dur)
    rnd = random.Random(5112)
    add_click(out, 0.008, 0.45, rnd, f_lo=900.0, f_hi=2100.0, decay=0.012, noise=0.5)
    add_hiss(out, 0.03, 0.36, 0.42, rnd, lpf=lambda t: 4800.0 - 1800.0 * sm(t / 0.36), hpf=1700.0, atk=0.012, decay=0.13)
    add_tone(out, 0.2, 0.62, lambda t: 122.0 + 58.0 * sm(t / 0.5) - 24.0 * sm((t - 0.38) / 0.22),
             lambda t: 0.22 * env_ar(t, 0.62, 0.07, 0.16) * (0.58 + 0.42 * math.sin(TAU * 15.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.52), (3.0, 0.3), (4.0, 0.14)), fm=21.0, fm_amp=5.0)
    add_click(out, 0.8, 0.22, rnd, f_lo=1100.0, f_hi=2400.0, decay=0.009, noise=0.5)
    return finish("door_open", out, peak_db=-3.8, fade_in_ms=1.0, fade_out_ms=40.0)


def make_door_close():
    """Pneumatic hiss + heavy door thud + latch clank."""
    dur = 0.86
    out = buf(dur)
    rnd = random.Random(5113)
    add_hiss(out, 0.02, 0.34, 0.34, rnd, lpf=4200.0, hpf=1500.0, atk=0.012, decay=0.12)
    add_noise(out, 0.05, 0.4, lambda t: 0.3 * bell(t, 0.4, 0.7), rnd, lpf=900.0, hpf=180.0)
    add_thud(out, 0.5, 1.0, f_start=104.0, f_end=46.0, dur=0.22, decay=0.055, drive=0.6)
    add_click(out, 0.503, 0.45, rnd, f_lo=650.0, f_hi=1600.0, decay=0.018, noise=0.55, dur=0.07)
    add_ring(out, 0.506, 0.3, [(340.0, 1.0), (565.0, 0.7), (930.0, 0.4)], decay=0.11, rnd=rnd)
    add_click(out, 0.62, 0.26, rnd, f_lo=1100.0, f_hi=2300.0, decay=0.010, noise=0.5)
    return finish("door_close", out, peak_db=-3.2, fade_in_ms=2.0, fade_out_ms=45.0)


def make_blast_door_slam():
    """1.6 s: massive low thud + steel boom ring + rattle + grit + dust hiss."""
    dur = 1.6
    out = buf(dur)
    rnd = random.Random(5114)
    add_thud(out, 0.008, 1.25, f_start=78.0, f_end=32.0, dur=0.5, decay=0.15, drive=0.9)
    add_thud(out, 0.012, 0.6, f_start=132.0, f_end=64.0, dur=0.16, decay=0.04, drive=0.5)
    add_noise(out, 0.0, 0.36, lambda t: 0.7 * sm(t / 0.004) * math.exp(-t / 0.08), rnd, lpf=1400.0, hpf=90.0)
    add_ring(out, 0.012, 0.5, [(92.0, 1.0), (146.0, 0.85), (233.0, 0.7), (371.0, 0.55), (604.0, 0.4), (980.0, 0.25)],
             decay=0.34, spread=0.45, rnd=rnd, max_len=1.4)
    add_click(out, 0.01, 0.7, rnd, f_lo=380.0, f_hi=1100.0, decay=0.03, noise=0.6, dur=0.12)
    for t, g in ((0.07, 0.34), (0.14, 0.24), (0.23, 0.16), (0.35, 0.1)):
        add_click(out, t, g, rnd, f_lo=700.0, f_hi=2100.0, decay=0.012, noise=0.6, dur=0.05)
    add_hiss(out, 0.3, 0.8, 0.16, rnd, lpf=2600.0, hpf=900.0, atk=0.08, decay=0.3)
    return finish("blast_door_slam", out, peak_db=-2.4, fade_in_ms=1.0, fade_out_ms=90.0)


def make_blast_door_release():
    """Hydraulic pressure release + heavy unlock clunk + metal slide groan."""
    dur = 1.1
    out = buf(dur)
    rnd = random.Random(5115)
    add_hiss(out, 0.01, 0.4, 0.5, rnd, lpf=lambda t: 5200.0 - 2000.0 * sm(t / 0.4), hpf=1600.0, atk=0.01, decay=0.14)
    add_tone(out, 0.03, 0.3, 148.0, lambda t: 0.16 * sm(t / 0.03) * math.exp(-t / 0.1), harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.3)))
    add_thud(out, 0.16, 0.9, f_start=112.0, f_end=48.0, dur=0.22, decay=0.05, drive=0.6)
    add_ring(out, 0.165, 0.35, [(186.0, 1.0), (305.0, 0.8), (498.0, 0.55), (820.0, 0.35)], decay=0.16, rnd=rnd)
    add_tone(out, 0.3, 0.6, lambda t: 64.0 + 22.0 * sm(t / 0.5), lambda t: 0.22 * env_ar(t, 0.6, 0.08, 0.2) * (0.55 + 0.45 * math.sin(TAU * 13.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.6), (3.0, 0.4), (5.0, 0.25)), fm=17.0, fm_amp=5.0)
    add_noise(out, 0.3, 0.6, lambda t: 0.2 * env_ar(t, 0.6, 0.1, 0.22), rnd, lpf=780.0, hpf=160.0, am=19.0, am_depth=0.5)
    return finish("blast_door_release", out, peak_db=-3.2, fade_in_ms=1.0, fade_out_ms=60.0)


def make_blast_door_hack_progress():
    """Rising digital override blips + fast relay ticks + climbing whine."""
    dur = 1.2
    out = buf(dur)
    rnd = random.Random(5116)
    notes = (659.3, 783.99, 987.8, 1174.7)
    for i, f in enumerate(notes):
        t = 0.03 + i * 0.24
        add_tone(out, t, 0.1, f, lambda tt: 0.34 * env_ar(tt, 0.1, 0.004, 0.03), harm=((1.0, 1.0), (2.0, 0.22), (3.0, 0.1)))
        add_click(out, t, 0.22, rnd, f_lo=1400.0, f_hi=3000.0, decay=0.006, noise=0.45, dur=0.02)
    for k in range(16):
        add_click(out, 0.05 + k * 0.062, 0.12 + 0.1 * (k / 16.0), rnd, f_lo=1800.0, f_hi=3600.0, decay=0.004, noise=0.55, dur=0.014)
    add_tone(out, 0.0, 1.05, lambda t: 180.0 + 220.0 * sm(t / 1.0), lambda t: 0.12 * sm(t / 0.06) * sm((1.05 - t) / 0.16),
             harm=((1.0, 1.0), (2.0, 0.4), (3.0, 0.2)), fm=31.0, fm_amp=5.0)
    return finish("blast_door_hack_progress", out, peak_db=-3.6, fade_in_ms=2.0, fade_out_ms=35.0)


def make_blast_door_override_done():
    """Rising three-note confirm arpeggio + heavy unlock clunk + pressure puff."""
    dur = 1.05
    out = buf(dur)
    rnd = random.Random(5117)
    for t, f in ((0.01, 659.3), (0.11, 880.0), (0.21, 1318.5)):
        add_tone(out, t, 0.22, f, lambda tt: 0.36 * env_ar(tt, 0.22, 0.005, 0.09), harm=((1.0, 1.0), (2.0, 0.28), (3.0, 0.1)))
    add_hiss(out, 0.3, 0.3, 0.3, rnd, lpf=4200.0, hpf=1500.0, atk=0.02, decay=0.11)
    add_thud(out, 0.46, 0.95, f_start=104.0, f_end=44.0, dur=0.26, decay=0.06, drive=0.6)
    add_ring(out, 0.465, 0.32, [(168.0, 1.0), (278.0, 0.8), (455.0, 0.55), (760.0, 0.35)], decay=0.16, rnd=rnd)
    add_click(out, 0.468, 0.4, rnd, f_lo=520.0, f_hi=1400.0, decay=0.016, noise=0.5, dur=0.06)
    return finish("blast_door_override_done", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=60.0)


def make_tripwire_hum_loop():
    """5 s loop: electric tripwire hum (120 Hz + odd harmonics) + faint high whine + flicker fizz."""
    dur = 5.0
    out = buf(dur + 0.16)
    rnd = random.Random(5118)
    add_tone(out, 0.0, dur + 0.16, 120.0, lambda t: 0.30 * (0.92 + 0.08 * math.sin(TAU * 0.4 * t)),
             harm=((1.0, 1.0), (2.0, 0.55), (3.0, 0.42), (4.0, 0.2), (5.0, 0.22), (7.0, 0.12)))
    add_tone(out, 0.0, dur + 0.16, 60.0, lambda t: 0.14 * (0.9 + 0.1 * math.sin(TAU * 0.2 * t)))
    add_tone(out, 0.0, dur + 0.16, 2400.0, lambda t: 0.035 * (0.6 + 0.4 * math.sin(TAU * 1.0 * t)), fm=6.0, fm_amp=14.0)
    add_noise(out, 0.0, dur + 0.16, lambda t: 0.14 * (0.7 + 0.3 * math.sin(TAU * 2.0 * t)) * (0.5 + 0.5 * math.sin(TAU * 50.0 * t)),
              rnd, lpf=5200.0, hpf=1800.0)
    for k in range(9):
        add_click(out, 0.35 + k * 0.51 + rnd.uniform(-0.08, 0.08), rnd.uniform(0.08, 0.2), rnd, f_lo=1400.0, f_hi=3600.0,
                  decay=0.003, noise=0.85, dur=0.012)
    return finish_loop("tripwire_hum_loop", out, dur, peak_db=-5.0, rms_floor_db=-25.0)


def make_tripwire_alarm():
    """Rapid two-tone klaxon (6 alternating beeps) + harsh edge."""
    dur = 1.3
    out = buf(dur)
    for i in range(6):
        t = 0.01 + i * 0.2
        f = 880.0 if i % 2 == 0 else 660.0
        add_buzz(out, t, 0.155, f, 0.42, harm_count=9, atk=0.008, rel=0.02)
    return finish("tripwire_alarm", out, peak_db=-3.6, fade_in_ms=2.0, fade_out_ms=40.0)


def make_tripwire_reset():
    """Descending power-down chirp + relay tick."""
    dur = 0.5
    out = buf(dur)
    rnd = random.Random(5120)
    add_click(out, 0.006, 0.4, rnd, f_lo=1000.0, f_hi=2200.0, decay=0.010, noise=0.5)
    add_sweep(out, 0.02, 0.34, 1350.0, 440.0, 0.36, harm=((1.0, 1.0), (2.0, 0.3), (3.0, 0.12)), fm=24.0, fm_amp=10.0)
    add_hiss(out, 0.02, 0.3, 0.14, rnd, lpf=3600.0, hpf=1200.0, atk=0.02, decay=0.1)
    add_thud(out, 0.4, 0.3, f_start=110.0, f_end=64.0, dur=0.08, decay=0.02)
    return finish("tripwire_reset", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=35.0)


def make_vent_open():
    """Latch click + metal scrape + short hinge squeak."""
    dur = 0.62
    out = buf(dur)
    rnd = random.Random(5121)
    add_click(out, 0.006, 0.55, rnd, f_lo=850.0, f_hi=2000.0, decay=0.011, noise=0.55)
    add_thud(out, 0.008, 0.4, f_start=132.0, f_end=72.0, dur=0.08, decay=0.02)
    add_noise(out, 0.04, 0.3, lambda t: 0.4 * bell(t, 0.3, 0.35), rnd, lpf=lambda t: 2600.0 + 900.0 * math.sin(TAU * 11.0 * t), hpf=520.0, am=41.0, am_depth=0.55)
    add_tone(out, 0.12, 0.34, lambda t: 760.0 + 240.0 * sm(t / 0.2) - 180.0 * sm((t - 0.2) / 0.14),
             lambda t: 0.14 * env_ar(t, 0.34, 0.04, 0.1), harm=((1.0, 1.0), (2.0, 0.35), (3.0, 0.15)), fm=37.0, fm_amp=12.0)
    return finish("vent_open", out, peak_db=-3.8, fade_in_ms=1.0, fade_out_ms=30.0)


def make_vent_gas_burst():
    """1.5 s: violent pressure hiss + low whoosh + sputter crackles."""
    dur = 1.5
    out = buf(dur)
    rnd = random.Random(5122)
    add_noise(out, 0.0, 1.35, lambda t: 0.85 * sm(t / 0.008) * math.exp(-t / 0.36), rnd,
              lpf=lambda t: 5600.0 - 2400.0 * sm(t / 1.2), hpf=900.0)
    add_noise(out, 0.0, 0.9, lambda t: 0.5 * sm(t / 0.02) * math.exp(-t / 0.24), rnd, lpf=1100.0, hpf=150.0)
    add_thud(out, 0.004, 0.55, f_start=92.0, f_end=46.0, dur=0.2, decay=0.045, drive=0.4)
    for k in range(10):
        t = 0.08 + k * 0.11 + rnd.uniform(-0.03, 0.03)
        add_noise(out, t, 0.05, lambda tt: 0.26 * sm(tt / 0.003) * math.exp(-tt / 0.015), rnd, lpf=3400.0, hpf=900.0)
    return finish("vent_gas_burst", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=80.0)


def make_vent_close():
    """Metal scrape + clank + latch."""
    dur = 0.5
    out = buf(dur)
    rnd = random.Random(5123)
    add_noise(out, 0.0, 0.2, lambda t: 0.32 * bell(t, 0.2, 0.4), rnd, lpf=2200.0, hpf=480.0, am=35.0, am_depth=0.5)
    add_thud(out, 0.2, 0.8, f_start=128.0, f_end=60.0, dur=0.14, decay=0.034, drive=0.5)
    add_ring(out, 0.205, 0.24, [(470.0, 1.0), (760.0, 0.7), (1240.0, 0.45)], decay=0.07, rnd=rnd)
    add_click(out, 0.208, 0.45, rnd, f_lo=800.0, f_hi=1900.0, decay=0.012, noise=0.55)
    add_click(out, 0.33, 0.25, rnd, f_lo=1300.0, f_hi=2600.0, decay=0.008, noise=0.5, dur=0.025)
    return finish("vent_close", out, peak_db=-3.5, fade_in_ms=1.0, fade_out_ms=25.0)


def make_gas_hiss_loop():
    """6 s loop: steady pressurized gas hiss with slow flutter."""
    dur = 6.0
    out = buf(dur + 0.16)
    rnd = random.Random(5124)
    add_noise(out, 0.0, dur + 0.16, lambda t: 0.80 * (0.85 + 0.15 * math.sin(TAU * (1.0 / 6.0) * t)),
              rnd, lpf=lambda t: 5400.0 + 500.0 * math.sin(TAU * (2.0 / 6.0) * t + 0.4), hpf=1300.0, am=9.0, am_depth=0.16)
    add_noise(out, 0.0, dur + 0.16, lambda t: 0.30 * (0.8 + 0.2 * math.sin(TAU * (3.0 / 6.0) * t)), rnd, lpf=1500.0, hpf=300.0)
    add_tone(out, 0.0, dur + 0.16, 300.0, lambda t: 0.05 * (0.7 + 0.3 * math.sin(TAU * (1.0 / 6.0) * t)), fm=4.0, fm_amp=18.0)
    return finish_loop("gas_hiss_loop", out, dur, peak_db=-5.0, rms_floor_db=-24.0)


def make_ghost_whisper_bed():
    """8 s loop: eerie formant whisper bed - sweeping band noises + breath pulses + faint shimmer."""
    dur = 8.0
    out = buf(dur + 0.2)
    rnd = random.Random(5125)
    # breathy vowel-ish bands sweeping around (integer cycles per loop)
    add_noise(out, 0.0, dur + 0.2, lambda t: 0.34 * (0.55 + 0.45 * math.sin(TAU * (2.0 / 8.0) * t)**2),
              rnd, lpf=lambda t: 820.0 + 420.0 * math.sin(TAU * (1.0 / 8.0) * t), hpf=320.0, am=lambda t: 3.5 + 1.2 * math.sin(TAU * (2.0 / 8.0) * t), am_depth=0.6)
    add_noise(out, 0.0, dur + 0.2, lambda t: 0.26 * (0.5 + 0.5 * math.sin(TAU * (3.0 / 8.0) * t + 1.2)),
              rnd, lpf=lambda t: 1750.0 + 650.0 * math.sin(TAU * (2.0 / 8.0) * t + 0.7), hpf=760.0, am=lambda t: 5.2 + 0.9 * math.sin(TAU * (3.0 / 8.0) * t), am_depth=0.55)
    add_noise(out, 0.0, dur + 0.2, lambda t: 0.12 * (0.5 + 0.5 * math.sin(TAU * (4.0 / 8.0) * t + 2.4)),
              rnd, lpf=lambda t: 3200.0 + 700.0 * math.sin(TAU * (1.0 / 8.0) * t + 1.9), hpf=1900.0, am=7.3, am_depth=0.5)
    # low uneasy drone + high shimmer, both integer-cycle periodic
    add_tone(out, 0.0, dur + 0.2, 72.0, lambda t: 0.16 * (0.8 + 0.2 * math.sin(TAU * (1.0 / 8.0) * t)), harm=((1.0, 1.0), (1.5, 0.4), (2.0, 0.25)))
    add_tone(out, 0.0, dur + 0.2, 1480.0, lambda t: 0.035 * (0.5 + 0.5 * math.sin(TAU * (2.0 / 8.0) * t + 0.5)), fm=lambda t: 4.2 + 0.8 * math.sin(TAU * (1.0 / 8.0) * t), fm_amp=9.0)
    return finish_loop("ghost_whisper_bed", out, dur, peak_db=-5.0, rms_floor_db=-26.0)


# ===========================================================================
# MONSTERS (25)
# ===========================================================================

# --- Mimic (5): a machine wearing a robot body ---

def make_mimic_creak():
    """Strained metal/body creak: slow rising saw bend with stutter + servo whisper."""
    dur = 0.85
    out = buf(dur)
    rnd = random.Random(6101)
    add_tone(out, 0.02, 0.75, lambda t: 84.0 + 72.0 * sm(t / 0.5) + 14.0 * math.sin(TAU * 3.1 * t),
             lambda t: 0.34 * env_ar(t, 0.75, 0.08, 0.2) * (0.55 + 0.45 * math.sin(TAU * 11.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.62), (3.0, 0.45), (4.0, 0.3), (5.0, 0.2), (7.0, 0.12)), fm=27.0, fm_amp=7.0)
    add_noise(out, 0.05, 0.7, lambda t: 0.24 * env_ar(t, 0.7, 0.1, 0.2) * (0.6 + 0.4 * math.sin(TAU * 13.0 * t)), rnd, lpf=1500.0, hpf=320.0)
    add_tone(out, 0.1, 0.55, lambda t: 430.0 + 210.0 * sm(t / 0.4), lambda t: 0.06 * env_ar(t, 0.55, 0.08, 0.16), fm=19.0, fm_amp=8.0)
    add_click(out, 0.62, 0.2, rnd, f_lo=600.0, f_hi=1500.0, decay=0.012, noise=0.5)
    return finish("mimic_creak", out, peak_db=-3.6, fade_in_ms=4.0, fade_out_ms=50.0)


def make_mimic_lunge():
    """Servo surge + distorted metallic shriek + fast whoosh."""
    dur = 0.72
    out = buf(dur)
    rnd = random.Random(6102)
    add_tone(out, 0.0, 0.5, lambda t: 170.0 + 420.0 * sm(t / 0.3), lambda t: 0.32 * env_ar(t, 0.5, 0.03, 0.14),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.35), (4.0, 0.2)), fm=34.0, fm_amp=10.0)
    add_tone(out, 0.06, 0.42, lambda t: 520.0 + 480.0 * sm(t / 0.25) - 180.0 * sm((t - 0.25) / 0.17),
             lambda t: 0.26 * env_ar(t, 0.42, 0.03, 0.12) * (0.6 + 0.4 * math.sin(TAU * 43.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.7), (3.0, 0.5), (5.0, 0.3), (7.0, 0.2)), fm=46.0, fm_amp=26.0)
    add_whoosh(out, 0.08, 0.34, 0.5, rnd, f_start=500.0, f_peak=2600.0, f_end=700.0, hpf=280.0, peak_at=0.55)
    add_click(out, 0.5, 0.32, rnd, f_lo=500.0, f_hi=1400.0, decay=0.016, noise=0.6, dur=0.06)
    return finish("mimic_lunge", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=35.0)


def make_mimic_hurt():
    """Clank + discordant descending saw squawk + spark fizz."""
    dur = 0.55
    out = buf(dur)
    rnd = random.Random(6103)
    add_thud(out, 0.004, 0.85, f_start=138.0, f_end=64.0, dur=0.16, decay=0.038, drive=0.5)
    add_ring(out, 0.006, 0.4, [(302.0, 1.0), (503.0, 0.8), (832.0, 0.6), (1340.0, 0.4), (2100.0, 0.25)], decay=0.1, rnd=rnd)
    add_tone(out, 0.02, 0.38, lambda t: 520.0 - 260.0 * sm(t / 0.3), lambda t: 0.30 * env_ar(t, 0.38, 0.01, 0.14) * (0.6 + 0.4 * math.sin(TAU * 39.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.75), (3.5, 0.5), (5.0, 0.3)), fm=42.0, fm_amp=30.0)
    add_noise(out, 0.02, 0.24, lambda t: 0.26 * math.exp(-t / 0.07), rnd, lpf=4600.0, hpf=1300.0, am=53.0, am_depth=0.65)
    return finish("mimic_hurt", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=30.0)


def make_mimic_stun():
    """Buzzing fizz + stuttering motor + sparks."""
    dur = 0.9
    out = buf(dur)
    rnd = random.Random(6104)
    for i, (t, ln, g) in enumerate(((0.01, 0.14, 0.48), (0.2, 0.1, 0.4), (0.36, 0.2, 0.48), (0.62, 0.12, 0.36))):
        add_buzz(out, t, ln, 104.0 + 13 * i, g, harm_count=13)
        add_noise(out, t, ln, lambda tt, gg=g: 0.34 * gg * (0.4 + 0.6 * abs(math.sin(TAU * 44.0 * tt))), rnd, lpf=5200.0, hpf=1500.0)
    add_tone(out, 0.04, 0.78, lambda t: 250.0 + 60.0 * math.sin(TAU * 4.0 * t), lambda t: 0.18 * env_ar(t, 0.78, 0.04, 0.2),
             harm=((1.0, 1.0), (2.0, 0.6), (3.0, 0.4), (5.0, 0.25)), fm=31.0, fm_amp=20.0)
    for t in (0.09, 0.28, 0.5, 0.69, 0.82):
        add_click(out, t, 0.26, rnd, f_lo=1800.0, f_hi=4200.0, decay=0.004, noise=0.85, dur=0.014)
    return finish("mimic_stun", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=35.0)


def make_mimic_death():
    """2.2 s: shrieking power-down whine + wet collapse noise + heavy clatter + dying relay tick."""
    dur = 2.2
    out = buf(dur)
    rnd = random.Random(6105)
    add_tone(out, 0.0, 1.5, lambda t: 560.0 * (0.07 ** (min(1.0, t / 1.5))),
             lambda t: 0.36 * sm(t / 0.02) * (1.0 - 0.5 * t / 1.5) * sm((1.5 - t) / 0.2),
             harm=((1.0, 1.0), (2.0, 0.6), (3.0, 0.4), (4.5, 0.25)), fm=lambda t: 36.0 + 18.0 * (t / 1.5), fm_amp=7.0)
    add_noise(out, 0.02, 1.2, lambda t: 0.28 * sm(t / 0.02) * math.exp(-t / 0.55), rnd,
              lpf=lambda t: 3800.0 - 2200.0 * sm(t / 1.2), hpf=280.0, am=lambda t: 29.0 - 12.0 * (t / 1.2), am_depth=0.55)
    add_wet_rip(out, 0.55, 0.5, 0.42, rnd, bursts=4, f_hi=2600.0)
    add_thud(out, 0.92, 0.95, f_start=102.0, f_end=40.0, dur=0.32, decay=0.085, drive=0.8)
    add_click(out, 0.925, 0.4, rnd, f_lo=420.0, f_hi=1300.0, decay=0.02, noise=0.6, dur=0.09)
    add_ring(out, 0.93, 0.3, [(216.0, 1.0), (364.0, 0.8), (602.0, 0.55), (1015.0, 0.35)], decay=0.14, rnd=rnd)
    add_click(out, 1.38, 0.26, rnd, f_lo=900.0, f_hi=1900.0, decay=0.012, noise=0.5)
    add_hiss(out, 1.4, 0.45, 0.16, rnd, lpf=3200.0, hpf=1300.0, atk=0.01, decay=0.14)
    return finish("mimic_death", out, peak_db=-2.8, fade_in_ms=2.0, fade_out_ms=80.0)


# --- Tympanum Listener (9): eyeless wet chitin sonar hunter ---

def _listener_gait_click(v):
    """Dry chitin talon clack + hollow knock + sticky wet tick."""
    rnd = random.Random(6200 + v)
    dur = 0.22 + 0.03 * v
    out = buf(dur)
    add_click(out, 0.004, 0.62, rnd, f_lo=1500.0 + 200 * v, f_hi=3200.0 + 250 * v, decay=0.006, noise=0.55, dur=0.025)
    add_click(out, 0.007, 0.3, rnd, f_lo=600.0, f_hi=1200.0, decay=0.012, noise=0.4, dur=0.04)
    add_thud(out, 0.006, 0.5, f_start=170.0 + 12 * v, f_end=104.0, dur=0.08, decay=0.02)
    add_ring(out, 0.008, 0.2, [(430.0 + 38 * v, 1.0), (690.0 + 62 * v, 0.6)], decay=0.035, rnd=rnd)
    add_noise(out, 0.008, 0.07, lambda t: 0.2 * sm(t / 0.003) * math.exp(-t / 0.02), rnd, lpf=1400.0 + 160 * v, hpf=300.0)
    return finish("listener_gait_click_%d" % (v + 1), out, peak_db=-3.6, fade_in_ms=1.0, fade_out_ms=25.0)


def make_listener_sonar_pulse():
    """1.6 s: deep bloomed acoustic sonar pulse - hollow two-tone ping with slow wobble + long echo."""
    dur = 1.6
    out = buf(dur)
    rnd = random.Random(6210)
    add_tone(out, 0.0, 1.5, lambda t: 228.0 - 26.0 * sm(t / 1.2), lambda t: 0.46 * (1.0 - math.exp(-t / 0.03)) * math.exp(-t / 0.48) * (0.78 + 0.22 * math.sin(TAU * 6.5 * t)),
             harm=((1.0, 1.0), (1.5, 0.55), (2.0, 0.36), (3.0, 0.2), (5.0, 0.1)), fm=5.5, fm_amp=3.2)
    add_tone(out, 0.04, 1.3, lambda t: 344.0 - 30.0 * sm(t / 1.0), lambda t: 0.2 * (1.0 - math.exp(-t / 0.04)) * math.exp(-t / 0.36),
             harm=((1.0, 1.0), (2.0, 0.4), (3.0, 0.16)))
    add_noise(out, 0.0, 0.5, lambda t: 0.34 * (1.0 - math.exp(-t / 0.01)) * math.exp(-t / 0.11), rnd, lpf=900.0, hpf=140.0)
    add_tone(out, 0.32, 0.9, lambda t: 172.0, lambda t: 0.14 * bell(t, 0.9, 0.2), harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.25)))
    return finish("listener_sonar_pulse", out, peak_db=-3.4, fade_in_ms=2.0, fade_out_ms=90.0)


def make_listener_ear_twitch():
    """Membrane flutter + thin rising chirp + soft wet click."""
    dur = 0.36
    out = buf(dur)
    rnd = random.Random(6211)
    add_noise(out, 0.0, 0.2, lambda t: 0.5 * sm(t / 0.01) * math.exp(-t / 0.07), rnd, lpf=3200.0, hpf=1100.0, am=38.0, am_depth=0.75)
    add_sweep(out, 0.03, 0.16, 760.0, 1480.0, 0.3, harm=((1.0, 1.0), (2.0, 0.3), (3.0, 0.12)), fm=44.0, fm_amp=14.0)
    add_click(out, 0.006, 0.35, rnd, f_lo=900.0, f_hi=2100.0, decay=0.007, noise=0.5, dur=0.025)
    add_thud(out, 0.08, 0.25, f_start=120.0, f_end=80.0, dur=0.06, decay=0.016)
    return finish("listener_ear_twitch", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=25.0)


def make_listener_attack_swipe():
    """Wet blade whoosh + chitin clatter + short rising shriek."""
    dur = 0.46
    out = buf(dur)
    rnd = random.Random(6212)
    add_whoosh(out, 0.0, 0.26, 0.6, rnd, f_start=480.0, f_peak=2500.0, f_end=640.0, hpf=240.0, peak_at=0.42)
    add_tone(out, 0.04, 0.26, lambda t: 620.0 + 560.0 * sm(t / 0.14) - 300.0 * sm((t - 0.14) / 0.12),
             lambda t: 0.24 * bell(t, 0.26, 0.35), harm=((1.0, 1.0), (2.0, 0.4), (3.0, 0.2)), fm=52.0, fm_amp=28.0)
    for t, g in ((0.1, 0.3), (0.15, 0.24), (0.21, 0.2), (0.27, 0.14)):
        add_click(out, t, g, rnd, f_lo=1300.0, f_hi=3200.0, decay=0.006, noise=0.6, dur=0.025)
    add_noise(out, 0.03, 0.22, lambda t: 0.26 * bell(t, 0.22, 0.5), rnd, lpf=1900.0, hpf=420.0, am=61.0, am_depth=0.6)
    return finish("listener_attack_swipe", out, peak_db=-3.2, fade_in_ms=1.0, fade_out_ms=30.0)


def make_listener_hurt():
    """Wet descending squelch-groan with membrane flutter."""
    dur = 0.62
    out = buf(dur)
    rnd = random.Random(6213)
    add_tone(out, 0.01, 0.5, lambda t: 430.0 - 220.0 * sm(t / 0.4), lambda t: 0.38 * env_ar(t, 0.5, 0.01, 0.2) * (0.62 + 0.38 * math.sin(TAU * 33.0 * t)),
             harm=((1.0, 1.0), (1.5, 0.5), (2.0, 0.4), (3.0, 0.25), (4.0, 0.12)), fm=37.0, fm_amp=21.0)
    add_noise(out, 0.02, 0.42, lambda t: 0.34 * bell(t, 0.42, 0.25), rnd, lpf=2400.0, hpf=520.0, am=29.0, am_depth=0.65)
    add_click(out, 0.008, 0.3, rnd, f_lo=800.0, f_hi=1900.0, decay=0.009, noise=0.55, dur=0.03)
    add_thud(out, 0.06, 0.3, f_start=120.0, f_end=74.0, dur=0.12, decay=0.03)
    return finish("listener_hurt", out, peak_db=-3.2, fade_in_ms=1.0, fade_out_ms=40.0)


def make_listener_stun():
    """Rapid sonar-click stutter + fluttering membrane + wavering tone."""
    dur = 1.0
    out = buf(dur)
    rnd = random.Random(6214)
    for i, t in enumerate((0.02, 0.13, 0.21, 0.34, 0.42, 0.58, 0.66, 0.82)):
        add_click(out, t, 0.42 - 0.03 * i, rnd, f_lo=1500.0, f_hi=3400.0, decay=0.006, noise=0.6, dur=0.025)
        add_tone(out, t, 0.07, 310.0 + 12 * (i % 3), lambda tt: 0.14 * env_ar(tt, 0.07, 0.004, 0.03), harm=((1.0, 1.0), (2.0, 0.4)))
    add_noise(out, 0.05, 0.88, lambda t: 0.26 * (0.55 + 0.45 * math.sin(TAU * 9.0 * t)), rnd, lpf=2600.0, hpf=760.0, am=31.0, am_depth=0.6)
    add_tone(out, 0.08, 0.84, lambda t: 560.0 - 90.0 * math.sin(TAU * 3.5 * t) * (t / 0.84), lambda t: 0.14 * env_ar(t, 0.84, 0.05, 0.22),
             harm=((1.0, 1.0), (2.0, 0.3), (3.0, 0.14)), fm=27.0, fm_amp=16.0)
    return finish("listener_stun", out, peak_db=-3.4, fade_in_ms=1.0, fade_out_ms=40.0)


def make_listener_death():
    """2.0 s: long hollow descending death-groan + wet collapse + rattle clicks."""
    dur = 2.0
    out = buf(dur)
    rnd = random.Random(6215)
    add_tone(out, 0.0, 1.7, lambda t: 320.0 * (0.2 ** (min(1.0, t / 1.7))), lambda t: 0.42 * env_ar(t, 1.7, 0.04, 0.45) * (0.66 + 0.34 * math.sin(TAU * 17.0 * t)),
             harm=((1.0, 1.0), (1.5, 0.55), (2.0, 0.4), (3.0, 0.22), (5.0, 0.1)), fm=lambda t: 15.0 - 6.0 * (t / 1.7), fm_amp=6.0)
    add_noise(out, 0.05, 1.4, lambda t: 0.28 * env_ar(t, 1.4, 0.08, 0.4) * (0.6 + 0.4 * math.sin(TAU * 14.0 * t)), rnd,
              lpf=lambda t: 2400.0 - 1200.0 * (t / 1.4), hpf=320.0)
    add_wet_rip(out, 1.0, 0.5, 0.36, rnd, bursts=4, f_hi=2300.0)
    add_thud(out, 1.3, 0.7, f_start=88.0, f_end=40.0, dur=0.28, decay=0.07, drive=0.6)
    for t, g in ((1.42, 0.24), (1.55, 0.18), (1.7, 0.12)):
        add_click(out, t, g, rnd, f_lo=1100.0, f_hi=2600.0, decay=0.008, noise=0.55, dur=0.03)
    return finish("listener_death", out, peak_db=-3.0, fade_in_ms=2.0, fade_out_ms=90.0)


def make_listener_feed_rip():
    """1.2 s: wet tearing bursts + low satisfied growl + sticky swallow thump."""
    dur = 1.2
    out = buf(dur)
    rnd = random.Random(6216)
    add_wet_rip(out, 0.02, 0.72, 0.62, rnd, bursts=6, f_hi=3300.0)
    add_growl(out, 0.05, 0.9, 118.0, 86.0, 0.26, rnd, rough=18.0, lpf=900.0, attack=0.08, release=0.25,
              harm=((1.0, 1.0), (1.5, 0.5), (2.0, 0.4), (3.0, 0.25)))
    add_noise(out, 0.12, 0.6, lambda t: 0.24 * (0.4 + 0.6 * abs(math.sin(TAU * 26.0 * t))) * sm(t / 0.05) * sm((0.6 - t) / 0.2), rnd, lpf=1800.0, hpf=420.0)
    add_thud(out, 0.86, 0.55, f_start=96.0, f_end=52.0, dur=0.16, decay=0.04)
    add_noise(out, 0.88, 0.16, lambda t: 0.2 * bell(t, 0.16, 0.3), rnd, lpf=900.0, hpf=220.0, am=24.0, am_depth=0.6)
    return finish("listener_feed_rip", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=50.0)


# --- Watcher (5): tall sighted hunter ---

def make_watcher_stalk_growl():
    """1.4 s low growl with formant breath and slow swell."""
    dur = 1.45
    out = buf(dur)
    rnd = random.Random(6301)
    add_growl(out, 0.02, 1.35, 74.0, 54.0, 0.5, rnd, rough=23.0, lpf=1100.0, attack=0.16, release=0.42)
    add_tone(out, 0.05, 1.25, lambda t: 148.0 - 26.0 * (t / 1.25), lambda t: 0.2 * bell(t, 1.25, 0.4) * (0.6 + 0.4 * math.sin(TAU * 11.5 * t)),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.28), (4.0, 0.14)), fm=23.0, fm_amp=5.0)
    add_noise(out, 0.05, 1.3, lambda t: 0.24 * bell(t, 1.3, 0.42), rnd, lpf=lambda t: 620.0 + 420.0 * bell(t, 1.3, 0.4), hpf=170.0, am=23.0, am_depth=0.5)
    return finish("watcher_stalk_growl", out, peak_db=-3.6, fade_in_ms=8.0, fade_out_ms=80.0)


def make_watcher_attack_swipe():
    """Claw whoosh + snarl burst + snap."""
    dur = 0.46
    out = buf(dur)
    rnd = random.Random(6302)
    add_whoosh(out, 0.0, 0.22, 0.62, rnd, f_start=520.0, f_peak=2700.0, f_end=700.0, hpf=260.0, peak_at=0.4)
    add_growl(out, 0.03, 0.3, 190.0, 96.0, 0.42, rnd, rough=37.0, lpf=1500.0, attack=0.012, release=0.12)
    add_click(out, 0.2, 0.45, rnd, f_lo=700.0, f_hi=1800.0, decay=0.010, noise=0.6, dur=0.04)
    add_hiss(out, 0.14, 0.22, 0.2, rnd, lpf=3600.0, hpf=1200.0, atk=0.04, decay=0.08)
    return finish("watcher_attack_swipe", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=30.0)


def make_watcher_hurt():
    """Guttural yelping snarl with falling pitch."""
    dur = 0.56
    out = buf(dur)
    rnd = random.Random(6303)
    add_growl(out, 0.01, 0.46, 285.0, 128.0, 0.52, rnd, rough=41.0, lpf=1800.0, attack=0.008, release=0.2)
    add_tone(out, 0.02, 0.34, lambda t: 560.0 - 290.0 * sm(t / 0.26), lambda t: 0.2 * env_ar(t, 0.34, 0.008, 0.16),
             harm=((1.0, 1.0), (2.0, 0.55), (3.0, 0.3)), fm=43.0, fm_amp=22.0)
    add_noise(out, 0.01, 0.3, lambda t: 0.3 * bell(t, 0.3, 0.2), rnd, lpf=2600.0, hpf=560.0, am=41.0, am_depth=0.55)
    add_click(out, 0.006, 0.3, rnd, f_lo=800.0, f_hi=1900.0, decay=0.009, noise=0.5, dur=0.03)
    return finish("watcher_hurt", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=35.0)


def make_watcher_stun():
    """Wheezing rasp + low wobbling tone + rattling clicks."""
    dur = 0.9
    out = buf(dur)
    rnd = random.Random(6304)
    add_noise(out, 0.02, 0.82, lambda t: 0.48 * env_ar(t, 0.82, 0.04, 0.2) * (0.45 + 0.55 * abs(math.sin(TAU * 9.5 * t))), rnd, lpf=2200.0, hpf=380.0)
    add_growl(out, 0.03, 0.78, 118.0, 92.0, 0.34, rnd, rough=17.0, lpf=900.0, attack=0.05, release=0.22)
    add_tone(out, 0.06, 0.74, lambda t: 190.0 - 40.0 * math.sin(TAU * 4.5 * t), lambda t: 0.14 * env_ar(t, 0.74, 0.05, 0.2), fm=31.0, fm_amp=11.0)
    for t in (0.15, 0.34, 0.52, 0.71):
        add_click(out, t, 0.2, rnd, f_lo=650.0, f_hi=1500.0, decay=0.01, noise=0.55, dur=0.04)
    return finish("watcher_stun", out, peak_db=-3.4, fade_in_ms=2.0, fade_out_ms=45.0)


def make_watcher_death():
    """2.1 s: gurgling falling rattle + wet collapse thud + last rattle."""
    dur = 2.1
    out = buf(dur)
    rnd = random.Random(6305)
    add_growl(out, 0.01, 1.5, 210.0, 48.0, 0.46, rnd, rough=25.0, lpf=1300.0, attack=0.02, release=0.45)
    add_tone(out, 0.02, 1.45, lambda t: 420.0 * (0.16 ** (t / 1.45)), lambda t: 0.22 * env_ar(t, 1.45, 0.02, 0.4) * (0.55 + 0.45 * math.sin(TAU * 26.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.3)), fm=lambda t: 24.0 - 8.0 * (t / 1.45), fm_amp=9.0)
    add_noise(out, 0.05, 1.3, lambda t: 0.3 * env_ar(t, 1.3, 0.05, 0.4) * (0.4 + 0.6 * abs(math.sin(TAU * 15.0 * t))), rnd, lpf=1700.0, hpf=320.0)
    add_wet_rip(out, 0.75, 0.5, 0.34, rnd, bursts=4, f_hi=2500.0)
    add_thud(out, 1.28, 0.95, f_start=96.0, f_end=38.0, dur=0.32, decay=0.085, drive=0.8)
    add_click(out, 1.285, 0.34, rnd, f_lo=380.0, f_hi=1100.0, decay=0.02, noise=0.6, dur=0.09)
    add_click(out, 1.62, 0.2, rnd, f_lo=700.0, f_hi=1600.0, decay=0.01, noise=0.5, dur=0.04)
    return finish("watcher_death", out, peak_db=-2.9, fade_in_ms=2.0, fade_out_ms=90.0)


# --- Lurker (6): skittering chitin crawler ---

def make_lurker_skitter():
    """Rapid chittering tap-and-click run (insect skitter)."""
    dur = 0.72
    out = buf(dur)
    rnd = random.Random(6401)
    add_chitter(out, 0.01, 0.62, 0.55, rnd, rate=27.0, f_lo=2200.0, f_hi=4600.0, rise=0.25, accent=0.45, decay=0.0045, noise=0.65)
    for k in range(9):
        t = 0.03 + k * 0.068 + rnd.uniform(-0.012, 0.012)
        add_click(out, t, rnd.uniform(0.18, 0.32), rnd, f_lo=950.0, f_hi=2000.0, decay=0.006, noise=0.5, dur=0.025)
        add_thud(out, t, 0.12, f_start=190.0, f_end=120.0, dur=0.04, decay=0.011)
    add_noise(out, 0.0, 0.66, lambda t: 0.14 * (0.6 + 0.4 * math.sin(TAU * 21.0 * t)), rnd, lpf=3200.0, hpf=900.0)
    return finish("lurker_skitter", out, peak_db=-3.6, fade_in_ms=1.0, fade_out_ms=30.0)


def make_lurker_hiss():
    """Sibilant hiss + dry clicks."""
    dur = 0.82
    out = buf(dur)
    rnd = random.Random(6402)
    add_hiss(out, 0.0, 0.72, 0.72, rnd, lpf=lambda t: 6400.0 - 1200.0 * (t / 0.72), hpf=2300.0, atk=0.09, decay=0.24)
    add_noise(out, 0.02, 0.66, lambda t: 0.26 * bell(t, 0.66, 0.3), rnd, lpf=3600.0, hpf=1100.0, am=47.0, am_depth=0.45)
    for t, g in ((0.04, 0.3), (0.14, 0.22), (0.29, 0.24), (0.5, 0.16)):
        add_click(out, t, g, rnd, f_lo=1500.0, f_hi=3300.0, decay=0.006, noise=0.6, dur=0.025)
    return finish("lurker_hiss", out, peak_db=-3.6, fade_in_ms=4.0, fade_out_ms=50.0)


def make_lurker_attack_swipe():
    """Quick snap + short hiss + claw clicks."""
    dur = 0.4
    out = buf(dur)
    rnd = random.Random(6403)
    add_click(out, 0.01, 0.55, rnd, f_lo=1300.0, f_hi=3200.0, decay=0.008, noise=0.65, dur=0.03)
    add_whoosh(out, 0.02, 0.2, 0.5, rnd, f_start=900.0, f_peak=3200.0, f_end=1100.0, hpf=500.0, peak_at=0.36)
    add_hiss(out, 0.04, 0.26, 0.36, rnd, lpf=5400.0, hpf=2100.0, atk=0.015, decay=0.09)
    for t, g in ((0.1, 0.26), (0.16, 0.2), (0.23, 0.16)):
        add_click(out, t, g, rnd, f_lo=1600.0, f_hi=3600.0, decay=0.005, noise=0.6, dur=0.02)
    add_thud(out, 0.15, 0.3, f_start=150.0, f_end=90.0, dur=0.06, decay=0.015)
    return finish("lurker_attack_swipe", out, peak_db=-3.2, fade_in_ms=1.0, fade_out_ms=25.0)


def make_lurker_hurt():
    """Chitter shriek: fast rising warble + click burst + hiss."""
    dur = 0.46
    out = buf(dur)
    rnd = random.Random(6404)
    add_tone(out, 0.01, 0.34, lambda t: 980.0 + 760.0 * sm(t / 0.2) - 280.0 * sm((t - 0.2) / 0.14),
             lambda t: 0.34 * env_ar(t, 0.34, 0.008, 0.14) * (0.55 + 0.45 * math.sin(TAU * 57.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.55), (3.0, 0.35), (4.5, 0.2)), fm=61.0, fm_amp=42.0)
    add_chitter(out, 0.02, 0.26, 0.3, rnd, rate=46.0, f_lo=2400.0, f_hi=5200.0, decay=0.004, noise=0.65)
    add_hiss(out, 0.02, 0.3, 0.24, rnd, lpf=5600.0, hpf=2200.0, atk=0.01, decay=0.09)
    return finish("lurker_hurt", out, peak_db=-3.2, fade_in_ms=1.0, fade_out_ms=30.0)


def make_lurker_stun():
    """Dry rattling clicks + thin wobbling tone + faint hiss."""
    dur = 0.82
    out = buf(dur)
    rnd = random.Random(6405)
    for k in range(11):
        t = 0.02 + k * 0.068 + rnd.uniform(-0.012, 0.012)
        add_click(out, t, rnd.uniform(0.26, 0.46), rnd, f_lo=1100.0, f_hi=2600.0, decay=0.007, noise=0.55, dur=0.03)
        add_thud(out, t, 0.12, f_start=180.0, f_end=110.0, dur=0.045, decay=0.012)
    add_tone(out, 0.03, 0.74, lambda t: 392.0 - 44.0 * math.sin(TAU * 4.2 * t), lambda t: 0.14 * env_ar(t, 0.74, 0.05, 0.22),
             harm=((1.0, 1.0), (2.0, 0.35), (3.0, 0.18)), fm=31.0, fm_amp=20.0)
    add_hiss(out, 0.04, 0.7, 0.16, rnd, lpf=4600.0, hpf=2000.0, atk=0.06, decay=0.3)
    return finish("lurker_stun", out, peak_db=-3.8, fade_in_ms=1.0, fade_out_ms=40.0)


def make_lurker_death():
    """1.5 s: slowing descending chitter + wet splat + hiss tail."""
    dur = 1.55
    out = buf(dur)
    rnd = random.Random(6406)
    # slowing chitter: two bursts, second slower/lower
    add_chitter(out, 0.01, 0.42, 0.5, rnd, rate=34.0, f_lo=1900.0, f_hi=4200.0, rise=0.35, accent=0.3, decay=0.005)
    for k in range(7):
        t = 0.4 + k * 0.055 + k * k * 0.004
        add_click(out, t, 0.34 - 0.035 * k, rnd, f_lo=1100.0 - 60 * k, f_hi=2900.0 - 150 * k, decay=0.006, noise=0.55, dur=0.03)
    add_tone(out, 0.02, 0.66, lambda t: 720.0 * (0.25 ** (t / 0.66)), lambda t: 0.2 * env_ar(t, 0.66, 0.02, 0.2),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.3)), fm=31.0, fm_amp=16.0)
    add_wet_rip(out, 0.42, 0.36, 0.34, rnd, bursts=3, f_hi=2400.0)
    add_thud(out, 0.78, 0.8, f_start=110.0, f_end=44.0, dur=0.22, decay=0.055, drive=0.7)
    add_noise(out, 0.77, 0.2, lambda t: 0.3 * math.exp(-t / 0.04), rnd, lpf=1500.0, hpf=260.0)
    add_hiss(out, 0.9, 0.5, 0.14, rnd, lpf=4200.0, hpf=1600.0, atk=0.04, decay=0.16)
    return finish("lurker_death", out, peak_db=-3.0, fade_in_ms=1.0, fade_out_ms=60.0)


# --- The Gloam (6): slow, dry, hollow darkness stalker ---

def make_gloam_wander_moan():
    """1.8 s low hollow moan / cold exhale: falling sub tone + breathy formant noise."""
    dur = 1.85
    out = buf(dur)
    rnd = random.Random(6501)
    add_tone(out, 0.02, 1.62, lambda t: 64.0 - 16.0 * sm(t / 1.5), lambda t: 0.40 * bell(t, 1.62, 0.42) * (0.72 + 0.28 * math.sin(TAU * 3.1 * t)),
             harm=((1.0, 1.0), (2.0, 0.42), (3.0, 0.20), (5.0, 0.07)), fm=2.6, fm_amp=1.6)
    add_tone(out, 0.10, 1.5, lambda t: 128.0 - 34.0 * sm(t / 1.4), lambda t: 0.18 * bell(t, 1.5, 0.40),
             harm=((1.0, 1.0), (1.5, 0.35), (2.0, 0.25)), fm=4.0, fm_amp=3.0)
    add_noise(out, 0.05, 1.72, lambda t: 0.30 * bell(t, 1.72, 0.36), rnd,
              lpf=lambda t: 640.0 + 280.0 * bell(t, 1.72, 0.4), hpf=150.0, am=lambda t: 18.0 + 4.0 * math.sin(TAU * 1.3 * t), am_depth=0.45)
    add_noise(out, 0.2, 1.45, lambda t: 0.12 * bell(t, 1.45, 0.35), rnd, lpf=2600.0, hpf=900.0, am=27.0, am_depth=0.5)
    return finish("gloam_wander_moan", out, peak_db=-4.2, fade_in_ms=30.0, fade_out_ms=160.0, rms_floor_db=-26.0)


def make_gloam_stalk_whisper():
    """1.1 s dry dragging whisper / rasp: formant-flickering noise + low creak + drag scrape."""
    dur = 1.1
    out = buf(dur)
    rnd = random.Random(6502)
    add_noise(out, 0.0, 1.0, lambda t: 0.42 * bell(t, 1.0, 0.40), rnd,
              lpf=lambda t: 1500.0 + 700.0 * math.sin(TAU * 2.3 * t) * bell(t, 1.0, 0.4), hpf=420.0,
              am=lambda t: 14.0 + 5.0 * math.sin(TAU * 1.9 * t), am_depth=0.7)
    add_noise(out, 0.04, 0.92, lambda t: 0.30 * bell(t, 0.92, 0.42), rnd, lpf=lambda t: 3400.0 - 1100.0 * (t / 0.92), hpf=1500.0, am=23.0, am_depth=0.65)
    add_tone(out, 0.06, 0.86, lambda t: 98.0 - 14.0 * (t / 0.86), lambda t: 0.20 * bell(t, 0.86, 0.4) * (0.5 + 0.5 * math.sin(TAU * 11.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.3), (5.0, 0.15)), fm=15.0, fm_amp=4.0)
    add_noise(out, 0.0, 0.95, lambda t: 0.22 * bell(t, 0.95, 0.35), rnd, lpf=700.0, hpf=180.0, am=9.0, am_depth=0.5)
    for t, g in ((0.16, 0.10), (0.4, 0.12), (0.68, 0.09)):
        add_click(out, t, g, rnd, f_lo=1100.0, f_hi=2400.0, decay=0.006, noise=0.7, dur=0.02)
    return finish("gloam_stalk_whisper", out, peak_db=-4.8, fade_in_ms=40.0, fade_out_ms=90.0, rms_floor_db=-26.0)


def make_gloam_attack():
    """0.62 s: sudden heavy claw swipe - fast whoosh + impact thud/clack + airy growl."""
    dur = 0.62
    out = buf(dur)
    rnd = random.Random(6503)
    add_whoosh(out, 0.0, 0.26, 0.72, rnd, f_start=420.0, f_peak=2900.0, f_end=520.0, hpf=220.0, peak_at=0.36)
    add_growl(out, 0.02, 0.42, 132.0, 64.0, 0.42, rnd, rough=29.0, lpf=1400.0, attack=0.012, release=0.18, noise_amt=0.55)
    add_thud(out, 0.175, 0.95, f_start=108.0, f_end=46.0, dur=0.22, decay=0.05, drive=0.7)
    add_click(out, 0.178, 0.55, rnd, f_lo=520.0, f_hi=1500.0, decay=0.014, noise=0.6, dur=0.06)
    add_ring(out, 0.18, 0.24, [(236.0, 1.0), (392.0, 0.7), (640.0, 0.45)], decay=0.08, rnd=rnd)
    add_hiss(out, 0.2, 0.26, 0.24, rnd, lpf=3600.0, hpf=1100.0, atk=0.02, decay=0.08)
    return finish("gloam_attack", out, peak_db=-2.8, fade_in_ms=1.0, fade_out_ms=40.0)


def make_gloam_hurt():
    """0.64 s dark wet grunt: falling rough growl + wet burst + dull body thud."""
    dur = 0.64
    out = buf(dur)
    rnd = random.Random(6504)
    add_growl(out, 0.01, 0.46, 196.0, 92.0, 0.5, rnd, rough=33.0, lpf=1300.0, attack=0.012, release=0.2, noise_amt=0.6)
    add_tone(out, 0.03, 0.36, lambda t: 392.0 - 190.0 * sm(t / 0.28), lambda t: 0.18 * env_ar(t, 0.36, 0.01, 0.16), harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.28)), fm=37.0, fm_amp=16.0)
    add_wet_rip(out, 0.03, 0.3, 0.32, rnd, bursts=3, f_hi=1900.0)
    add_thud(out, 0.02, 0.45, f_start=104.0, f_end=52.0, dur=0.18, decay=0.045)
    return finish("gloam_hurt", out, peak_db=-3.2, fade_in_ms=1.0, fade_out_ms=45.0)


def make_gloam_stun():
    """0.95 s choked hiss / daze: gated breathy hiss bursts + thin wobbling tone + dry clicks."""
    dur = 0.95
    out = buf(dur)
    rnd = random.Random(6505)
    for t, ln, g in ((0.01, 0.2, 0.5), (0.27, 0.12, 0.4), (0.45, 0.24, 0.48), (0.76, 0.12, 0.34)):
        add_noise(out, t, ln, lambda tt, gg=g, ll=ln: gg * env_ar(tt, ll, 0.02, ll * 0.4) * (0.45 + 0.55 * abs(math.sin(TAU * 13.0 * tt))), rnd, lpf=3400.0, hpf=900.0)
    add_tone(out, 0.03, 0.86, lambda t: 232.0 - 52.0 * math.sin(TAU * 4.6 * t) * (t / 0.86), lambda t: 0.16 * env_ar(t, 0.86, 0.06, 0.25),
             harm=((1.0, 1.0), (2.0, 0.35), (3.0, 0.15)), fm=23.0, fm_amp=12.0)
    add_growl(out, 0.06, 0.72, 104.0, 76.0, 0.22, rnd, rough=12.0, lpf=760.0, attack=0.06, release=0.26)
    for t, g in ((0.14, 0.2), (0.36, 0.16), (0.62, 0.18), (0.84, 0.12)):
        add_click(out, t, g, rnd, f_lo=900.0, f_hi=2100.0, decay=0.007, noise=0.6, dur=0.025)
    return finish("gloam_stun", out, peak_db=-3.8, fade_in_ms=2.0, fade_out_ms=50.0)


def make_gloam_death():
    """2.3 s: long collapsing exhale into dust - falling hollow moan, soft body thud, dust/rag scatter."""
    dur = 2.3
    out = buf(dur)
    rnd = random.Random(6506)
    add_tone(out, 0.02, 1.9, lambda t: 148.0 * (0.26 ** (t / 1.9)), lambda t: 0.36 * env_ar(t, 1.9, 0.05, 0.7) * (0.66 + 0.34 * math.sin(TAU * 4.0 * t)),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.26), (5.0, 0.1)), fm=lambda t: 7.0 - 3.0 * (t / 1.9), fm_amp=3.2)
    add_noise(out, 0.08, 1.85, lambda t: 0.42 * sm(t / 0.3) * math.exp(-t / 0.75), rnd,
              lpf=lambda t: 1700.0 - 1200.0 * sm(t / 1.8), hpf=220.0, am=lambda t: 11.0 - 6.0 * (t / 1.8), am_depth=0.4)
    # body collapses
    add_thud(out, 1.12, 0.85, f_start=92.0, f_end=38.0, dur=0.34, decay=0.09, drive=0.7)
    add_noise(out, 1.1, 0.24, lambda t: 0.34 * math.exp(-t / 0.05), rnd, lpf=1400.0, hpf=220.0)
    # collapse into dust: soft granular scatter + dry rag rustle
    add_noise(out, 1.18, 0.95, lambda t: 0.16 * sm(t / 0.06) * math.exp(-t / 0.36), rnd, lpf=lambda t: 5200.0 - 2200.0 * (t / 0.95), hpf=1700.0, am=17.0, am_depth=0.6)
    for k in range(12):
        t = 1.2 + k * 0.062 + rnd.uniform(-0.02, 0.02)
        add_click(out, t, rnd.uniform(0.05, 0.12) * (1.0 - k / 16.0), rnd, f_lo=1600.0, f_hi=3600.0, decay=0.004, noise=0.85, dur=0.014)
    add_hiss(out, 1.32, 0.7, 0.12, rnd, lpf=3000.0, hpf=900.0, atk=0.1, decay=0.28)
    return finish("gloam_death", out, peak_db=-3.0, fade_in_ms=4.0, fade_out_ms=140.0)


# ===========================================================================
# UI (8) - clean, short, tonal/clicky
# ===========================================================================

def make_ui_hover():
    """Very soft high tick: tiny sine blip + air."""
    dur = 0.09
    out = buf(dur)
    rnd = random.Random(7101)
    add_tone(out, 0.002, 0.07, 1930.0, lambda t: 0.5 * (1.0 - math.exp(-t / 0.0015)) * math.exp(-t / 0.014), harm=((1.0, 1.0), (2.0, 0.12)))
    add_click(out, 0.002, 0.24, rnd, f_lo=2600.0, f_hi=4200.0, decay=0.003, noise=0.6, dur=0.012)
    return finish("ui_hover", out, peak_db=-6.0, fade_in_ms=0.8, fade_out_ms=12.0)


def make_ui_click():
    """Crisp console relay tick: two damped partials + micro thud."""
    dur = 0.11
    out = buf(dur)
    rnd = random.Random(7102)
    add_click(out, 0.002, 0.62, rnd, f_lo=1250.0, f_hi=1400.0, decay=0.012, noise=0.45, dur=0.05)
    add_tone(out, 0.002, 0.07, 2450.0, lambda t: 0.26 * math.exp(-t / 0.012))
    add_thud(out, 0.003, 0.42, f_start=190.0, f_end=105.0, dur=0.05, decay=0.012)
    return finish("ui_click", out, peak_db=-4.0, fade_in_ms=0.8, fade_out_ms=15.0)


def make_ui_confirm():
    """Rising two-note soft square-ish blip."""
    dur = 0.3
    out = buf(dur)
    rnd = random.Random(7103)
    add_click(out, 0.002, 0.26, rnd, f_lo=1500.0, f_hi=2800.0, decay=0.004, noise=0.4, dur=0.016)
    add_tone(out, 0.008, 0.09, 739.99, lambda t: 0.34 * env_ar(t, 0.09, 0.004, 0.03), harm=((1.0, 1.0), (2.0, 0.2), (3.0, 0.18)))
    add_tone(out, 0.1, 0.17, 1108.7, lambda t: 0.38 * env_ar(t, 0.17, 0.004, 0.09), harm=((1.0, 1.0), (2.0, 0.2), (3.0, 0.16)))
    return finish("ui_confirm", out, peak_db=-4.0, fade_in_ms=0.8, fade_out_ms=25.0)


def make_ui_error():
    """Two low descending buzz pulses."""
    dur = 0.4
    out = buf(dur)
    add_buzz(out, 0.01, 0.12, 196.0, 0.46, harm_count=9, atk=0.004, rel=0.02)
    add_buzz(out, 0.16, 0.15, 155.6, 0.46, harm_count=9, atk=0.004, rel=0.03)
    add_tone(out, 0.01, 0.12, 392.0, lambda t: 0.1 * env_ar(t, 0.12, 0.004, 0.02))
    add_tone(out, 0.16, 0.15, 311.0, lambda t: 0.1 * env_ar(t, 0.15, 0.004, 0.03))
    return finish("ui_error", out, peak_db=-4.6, fade_in_ms=1.0, fade_out_ms=30.0)


def make_ui_modal_open():
    """Soft rising sweep + airy shimmer."""
    dur = 0.32
    out = buf(dur)
    rnd = random.Random(7105)
    add_sweep(out, 0.004, 0.24, 420.0, 900.0, 0.42, harm=((1.0, 1.0), (2.0, 0.22), (3.0, 0.1)), atk=0.02, rel=0.12)
    add_noise(out, 0.01, 0.24, lambda t: 0.14 * bell(t, 0.24, 0.45), rnd, lpf=lambda t: 1800.0 + 2200.0 * (t / 0.24), hpf=800.0)
    return finish("ui_modal_open", out, peak_db=-4.6, fade_in_ms=2.0, fade_out_ms=30.0)


def make_ui_modal_close():
    """Soft falling sweep + click."""
    dur = 0.28
    out = buf(dur)
    rnd = random.Random(7106)
    add_sweep(out, 0.004, 0.22, 880.0, 380.0, 0.42, harm=((1.0, 1.0), (2.0, 0.22), (3.0, 0.1)), atk=0.008, rel=0.11)
    add_click(out, 0.19, 0.2, rnd, f_lo=1200.0, f_hi=2400.0, decay=0.006, noise=0.4, dur=0.02)
    return finish("ui_modal_close", out, peak_db=-4.6, fade_in_ms=1.0, fade_out_ms=30.0)


def make_ui_typing_tick():
    """Tiny terminal typing tick."""
    dur = 0.075
    out = buf(dur)
    rnd = random.Random(7107)
    add_click(out, 0.002, 0.5, rnd, f_lo=2900.0, f_hi=4600.0, decay=0.0035, noise=0.7, dur=0.012)
    add_tone(out, 0.002, 0.04, 1560.0, lambda t: 0.2 * env_ar(t, 0.04, 0.002, 0.015))
    return finish("ui_typing_tick", out, peak_db=-6.0, fade_in_ms=0.6, fade_out_ms=10.0)


def make_ui_ready_confirm():
    """Three-note rising ready arpeggio + CRT shimmer + soft click."""
    dur = 0.72
    out = buf(dur)
    rnd = random.Random(7108)
    add_click(out, 0.004, 0.24, rnd, f_lo=1400.0, f_hi=2600.0, decay=0.005, noise=0.4, dur=0.02)
    for t, f, g in ((0.01, 659.25, 0.36), (0.12, 880.0, 0.38), (0.23, 1318.5, 0.42)):
        add_tone(out, t, 0.42, f, lambda tt, gg=g: gg * env_ar(tt, 0.42, 0.005, 0.24), harm=((1.0, 1.0), (2.0, 0.22), (3.0, 0.08)))
    add_tone(out, 0.23, 0.42, 1975.5, lambda t: 0.1 * env_ar(t, 0.42, 0.01, 0.26))
    add_noise(out, 0.02, 0.5, lambda t: 0.08 * sm(t / 0.04) * math.exp(-t / 0.18), rnd, lpf=3600.0, hpf=1400.0)
    return finish("ui_ready_confirm", out, peak_db=-3.8, fade_in_ms=1.0, fade_out_ms=60.0)


# ===========================================================================
# Registry
# ===========================================================================

SOUNDS = [
    # footsteps
    ("footstep_walk_1", lambda: _foot_walk(0)), ("footstep_walk_2", lambda: _foot_walk(1)),
    ("footstep_walk_3", lambda: _foot_walk(2)), ("footstep_walk_4", lambda: _foot_walk(3)),
    ("footstep_metal_1", lambda: _foot_metal(0)), ("footstep_metal_2", lambda: _foot_metal(1)),
    ("footstep_metal_3", lambda: _foot_metal(2)), ("footstep_metal_4", lambda: _foot_metal(3)),
    ("footstep_sprint_1", lambda: _foot_sprint(0)), ("footstep_sprint_2", lambda: _foot_sprint(1)),
    ("footstep_sprint_3", lambda: _foot_sprint(2)), ("footstep_sprint_4", lambda: _foot_sprint(3)),
    ("footstep_crouch_1", lambda: _foot_crouch(0)), ("footstep_crouch_2", lambda: _foot_crouch(1)),
    ("footstep_crouch_3", lambda: _foot_crouch(2)), ("footstep_crouch_4", lambda: _foot_crouch(3)),
    ("footstep_water_1", lambda: _foot_water(0)), ("footstep_water_2", lambda: _foot_water(1)),
    ("footstep_water_3", lambda: _foot_water(2)), ("footstep_water_4", lambda: _foot_water(3)),
    # player / robot
    ("player_gear_shift", make_player_gear_shift), ("player_servo_loop", make_player_servo_loop),
    ("robot_hurt", make_robot_hurt), ("robot_stun", make_robot_stun),
    ("robot_death_powerdown", make_robot_death_powerdown), ("robot_reboot", make_robot_reboot),
    # items / lamp / use
    ("item_pickup", make_item_pickup), ("item_equip", make_item_equip), ("item_swap", make_item_swap),
    ("item_drop", make_item_drop), ("chest_lamp_on", make_chest_lamp_on), ("chest_lamp_off", make_chest_lamp_off),
    ("chest_lamp_flicker", make_chest_lamp_flicker), ("battery_pack_use", make_battery_pack_use),
    ("stun_swing", make_stun_swing), ("stun_zap", make_stun_zap),
    ("motion_sensor_arm", make_motion_sensor_arm), ("motion_sensor_ping", make_motion_sensor_ping),
    # walkie / radio
    ("walkie_on", make_walkie_on), ("walkie_off", make_walkie_off),
    ("walkie_ptt_down", make_walkie_ptt_down), ("walkie_ptt_up", make_walkie_ptt_up),
    ("radio_static_loop", make_radio_static_loop), ("radio_squelch", make_radio_squelch),
    ("radio_hijack_surge", make_radio_hijack_surge),
    # world / interactables / traps
    ("keycard_swipe", make_keycard_swipe), ("keycard_denied", make_keycard_denied),
    ("power_cell_insert", make_power_cell_insert), ("console_press", make_console_press),
    ("console_sync_confirm", make_console_sync_confirm), ("console_error", make_console_error),
    ("cache_latch", make_cache_latch), ("cache_open", make_cache_open),
    ("elevator_arrive", make_elevator_arrive), ("elevator_door_open", make_elevator_door_open),
    ("elevator_motor_loop", make_elevator_motor_loop), ("door_open", make_door_open), ("door_close", make_door_close),
    ("blast_door_slam", make_blast_door_slam), ("blast_door_release", make_blast_door_release),
    ("blast_door_hack_progress", make_blast_door_hack_progress), ("blast_door_override_done", make_blast_door_override_done),
    ("tripwire_hum_loop", make_tripwire_hum_loop), ("tripwire_alarm", make_tripwire_alarm),
    ("tripwire_reset", make_tripwire_reset), ("vent_open", make_vent_open), ("vent_gas_burst", make_vent_gas_burst),
    ("vent_close", make_vent_close), ("gas_hiss_loop", make_gas_hiss_loop), ("ghost_whisper_bed", make_ghost_whisper_bed),
    # monsters
    ("mimic_creak", make_mimic_creak), ("mimic_lunge", make_mimic_lunge), ("mimic_hurt", make_mimic_hurt),
    ("mimic_stun", make_mimic_stun), ("mimic_death", make_mimic_death),
    ("listener_gait_click_1", lambda: _listener_gait_click(0)), ("listener_gait_click_2", lambda: _listener_gait_click(1)),
    ("listener_sonar_pulse", make_listener_sonar_pulse), ("listener_ear_twitch", make_listener_ear_twitch),
    ("listener_attack_swipe", make_listener_attack_swipe), ("listener_hurt", make_listener_hurt),
    ("listener_stun", make_listener_stun), ("listener_death", make_listener_death),
    ("listener_feed_rip", make_listener_feed_rip),
    ("watcher_stalk_growl", make_watcher_stalk_growl), ("watcher_attack_swipe", make_watcher_attack_swipe),
    ("watcher_hurt", make_watcher_hurt), ("watcher_stun", make_watcher_stun), ("watcher_death", make_watcher_death),
    ("lurker_skitter", make_lurker_skitter), ("lurker_hiss", make_lurker_hiss),
    ("lurker_attack_swipe", make_lurker_attack_swipe), ("lurker_hurt", make_lurker_hurt),
    ("lurker_stun", make_lurker_stun), ("lurker_death", make_lurker_death),
    # The Gloam
    ("gloam_wander_moan", make_gloam_wander_moan), ("gloam_stalk_whisper", make_gloam_stalk_whisper),
    ("gloam_attack", make_gloam_attack), ("gloam_hurt", make_gloam_hurt),
    ("gloam_stun", make_gloam_stun), ("gloam_death", make_gloam_death),
    # UI
    ("ui_hover", make_ui_hover), ("ui_click", make_ui_click), ("ui_confirm", make_ui_confirm),
    ("ui_error", make_ui_error), ("ui_modal_open", make_ui_modal_open), ("ui_modal_close", make_ui_modal_close),
    ("ui_typing_tick", make_ui_typing_tick), ("ui_ready_confirm", make_ui_ready_confirm),
]
