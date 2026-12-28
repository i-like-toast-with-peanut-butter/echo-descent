#!/usr/bin/env python3
"""Echo Descent - ambience beds, music tension/relief loops and environmental one-shots.

Original stdlib synthesis (`audio_dsp.py`), 16 kHz mono PCM16. Every `*_loop` id is built from
integer-cycle tones/LFOs with `finish_loop` crossfade so loops are click-free.
Ventilation is dead in the facility (the only fan in the pack is `boot_fan_spinup`, played once by
IntroCutscene at start-up): the five in-game ambience loops are pure electrical mains hum,
sub drones, glassy partials, a warm pad and sparse metallic ticks/relays - no filtered-noise beds.
Buses: amb_* / ghost_whisper_bed / gas_hiss_loop -> Ambience; amb_chase_tension_loop and
amb_airlock_relief_loop -> Music (see scripts/art/audio_library.gd::bus_for).
"""
import math
import random

from audio_dsp import (SR, TAU, add_buzz, add_click, add_hiss, add_noise, add_ring, add_sweep, add_thud,
                       add_tone, bell, buf, env_ar, finish, finish_loop, sm)


# ---------------------------------------------------------------------------
# Loops (Ambience / Music)
# ---------------------------------------------------------------------------

def make_amb_hub_hum_loop():
    """8 s loop: dead-bunker electrical mains hum - 50 Hz transformer hum + harmonics, 50.125 Hz slow beat, faint buzz partials + two soft relay ticks."""
    dur = 8.0
    out = buf(dur + 0.2)
    rnd = random.Random(8101)
    # 50 Hz mains / transformer hum with harmonics + slow 8 s swell
    add_tone(out, 0.0, dur + 0.2, 50.0, lambda t: 0.34 * (0.88 + 0.12 * math.sin(TAU * (1.0 / 8.0) * t)),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.26), (4.0, 0.14), (5.0, 0.08), (6.0, 0.05)))
    # 50.125 Hz partner -> slow 1 Hz beating across the loop (stays integer-cycle over 8 s)
    add_tone(out, 0.0, dur + 0.2, 50.125, lambda t: 0.10 * (0.82 + 0.18 * math.sin(TAU * (1.0 / 8.0) * t + 1.3)))
    add_tone(out, 0.0, dur + 0.2, 100.0, lambda t: 0.12 * (0.8 + 0.2 * math.sin(TAU * (2.0 / 8.0) * t + 0.6)),
             harm=((1.0, 1.0), (2.0, 0.35), (3.0, 0.15)))
    add_tone(out, 0.0, dur + 0.2, 25.0, lambda t: 0.16 * (0.85 + 0.15 * math.sin(TAU * (1.0 / 8.0) * t + 2.0)))
    # faint transformer buzz partials (150 / 200 Hz) with slow waver
    add_tone(out, 0.0, dur + 0.2, 150.0, lambda t: 0.038 * (0.55 + 0.45 * math.sin(TAU * (2.0 / 8.0) * t + 0.4) ** 2),
             harm=((1.0, 1.0), (2.0, 0.3)))
    add_tone(out, 0.0, dur + 0.2, 200.0, lambda t: 0.022 * (0.6 + 0.4 * math.sin(TAU * (1.0 / 8.0) * t + 2.6) ** 2))
    # two faint relay / contactor ticks per loop (tonal tick + short coil pulse)
    for t, g in ((2.0, 0.055), (6.0, 0.045)):
        add_click(out, t, g, rnd, f_lo=620.0, f_hi=1300.0, decay=0.012, noise=0.0, dur=0.04)
        add_tone(out, t, 0.09, 118.0, lambda tt, gg=g: gg * 0.9 * (1.0 - math.exp(-tt / 0.0015)) * math.exp(-tt / 0.028),
                 harm=((1.0, 1.0), (2.0, 0.3)))
    return finish_loop("amb_hub_hum_loop", out, dur, peak_db=-6.0, rms_floor_db=-25.0)


def make_amb_corridor_loop():
    """8 s loop: dry dead-corridor sub drone - 40 / 40.5 Hz slow beating + 60 / 80 / 120 Hz + sparse distant metallic ticks and one soft hull creak."""
    dur = 8.0
    out = buf(dur + 0.2)
    rnd = random.Random(8102)
    add_tone(out, 0.0, dur + 0.2, 40.0, lambda t: 0.085 * (0.85 + 0.15 * math.sin(TAU * (1.0 / 8.0) * t)),
             harm=((1.0, 1.0), (2.0, 0.4), (3.0, 0.18)))
    add_tone(out, 0.0, dur + 0.2, 40.5, lambda t: 0.05 * (0.8 + 0.2 * math.sin(TAU * (2.0 / 8.0) * t + 1.4)))
    add_tone(out, 0.0, dur + 0.2, 60.0, lambda t: 0.024 * (0.7 + 0.3 * math.sin(TAU * (1.0 / 8.0) * t + 0.5)))
    add_tone(out, 0.0, dur + 0.2, 80.0, lambda t: 0.013 * (0.6 + 0.4 * math.sin(TAU * (3.0 / 8.0) * t + 0.9) ** 2),
             harm=((1.0, 1.0), (2.0, 0.25)))
    add_tone(out, 0.0, dur + 0.2, 120.0, lambda t: 0.006 * (0.5 + 0.5 * math.sin(TAU * (2.0 / 8.0) * t + 1.7) ** 2))
    # sparse distant metallic ticks (damped inharmonic partials, purely tonal)
    for t, g, f in ((1.6, 0.24, 760.0), (3.9, 0.18, 620.0), (6.1, 0.21, 880.0)):
        add_click(out, t, g, rnd, f_lo=f, f_hi=f * 1.5, decay=0.012, noise=0.0, dur=0.05)
        add_ring(out, t + 0.005, 1.0, [(f, g * 0.7), (f * 1.61, g * 0.4), (f * 2.34, g * 0.2)], decay=0.16, spread=0.3, rnd=rnd, max_len=0.6)
    # one soft hull creak (dry pitch-bent tone)
    add_tone(out, 5.1, 0.7, lambda t: 165.0 - 32.0 * sm(t / 0.7), lambda t: 0.085 * env_ar(t, 0.7, 0.16, 0.3),
             harm=((1.0, 1.0), (1.5, 0.4), (2.3, 0.2)), fm=7.0, fm_amp=6.0, fm_ratio=1.0)
    return finish_loop("amb_corridor_loop", out, dur, peak_db=-6.2, rms_floor_db=-25.0)


def make_amb_hero_drone_loop():
    """10 s loop: deep tonal hero-room drone - 32 Hz sub + slow beating 48 / 47.5 Hz fifths + 64 / 96 Hz + glassy 720 Hz partial."""
    dur = 10.0
    out = buf(dur + 0.2)
    add_tone(out, 0.0, dur + 0.2, 32.0, lambda t: 0.38 * (0.84 + 0.16 * math.sin(TAU * (1.0 / 10.0) * t)),
             harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.22)))
    add_tone(out, 0.0, dur + 0.2, 48.0, lambda t: 0.26 * (0.8 + 0.2 * math.sin(TAU * (2.0 / 10.0) * t + 0.8)))
    add_tone(out, 0.0, dur + 0.2, 47.5, lambda t: 0.16 * (0.75 + 0.25 * math.sin(TAU * (1.0 / 10.0) * t + 2.0)))
    add_tone(out, 0.0, dur + 0.2, 64.0, lambda t: 0.12 * (0.7 + 0.3 * math.sin(TAU * (2.0 / 10.0) * t + 1.3)))
    add_tone(out, 0.0, dur + 0.2, 96.0, lambda t: 0.05 * (0.5 + 0.5 * math.sin(TAU * (3.0 / 10.0) * t + 0.4)), fm=3.0, fm_amp=1.5)
    add_tone(out, 0.0, dur + 0.2, 720.0, lambda t: 0.022 * (0.4 + 0.6 * math.sin(TAU * (1.0 / 10.0) * t + 1.0) ** 2), fm=2.0, fm_amp=4.0)
    return finish_loop("amb_hero_drone_loop", out, dur, peak_db=-5.5, rms_floor_db=-25.0)


def make_amb_airlock_hum_loop():
    """8 s loop: dead airlock electrical hum - 60 Hz mains hum + 120 / 180 Hz + faint 300 Hz fluorescent buzz (60 Hz flicker) + 600 Hz ballast whine, all tones."""
    dur = 8.0
    out = buf(dur + 0.2)
    add_tone(out, 0.0, dur + 0.2, 60.0, lambda t: 0.32 * (0.9 + 0.1 * math.sin(TAU * (1.0 / 8.0) * t)),
             harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.32), (4.0, 0.16), (5.0, 0.1), (7.0, 0.06)))
    add_tone(out, 0.0, dur + 0.2, 120.0, lambda t: 0.14 * (0.8 + 0.2 * math.sin(TAU * (2.0 / 8.0) * t + 0.7)),
             harm=((1.0, 1.0), (2.0, 0.4)))
    # fluorescent tube buzz: 300 Hz carrier FM-modulated at 60 Hz mains flicker, slow 4-cycle swell
    add_tone(out, 0.0, dur + 0.2, 300.0, lambda t: 0.055 * (0.6 + 0.4 * math.sin(TAU * (4.0 / 8.0) * t) ** 2), fm=60.0, fm_amp=14.0)
    # faint ballast whine an octave above the buzz + 180 Hz buzz harmonic
    add_tone(out, 0.0, dur + 0.2, 600.0, lambda t: 0.018 * (0.5 + 0.5 * math.sin(TAU * (2.0 / 8.0) * t + 1.1) ** 2), fm=120.0, fm_amp=6.0)
    add_tone(out, 0.0, dur + 0.2, 180.0, lambda t: 0.035 * (0.6 + 0.4 * math.sin(TAU * (4.0 / 8.0) * t + 0.2) ** 2))
    return finish_loop("amb_airlock_hum_loop", out, dur, peak_db=-6.0, rms_floor_db=-25.0)


def make_amb_chase_tension_loop():
    """8 s Music loop: driving low pulse ostinato + minor-second tension cluster + ticking urgency."""
    dur = 8.0
    out = buf(dur + 0.2)
    rnd = random.Random(8105)
    # pulsing bass (2 Hz pulses = 16 per loop): 55 Hz + octave above, sharp-ish pulse envelope
    pulse = lambda t: 0.25 + 0.75 * max(0.0, math.sin(TAU * 2.0 * t)) ** 2.2
    add_tone(out, 0.0, dur + 0.2, 55.0, lambda t: 0.34 * pulse(t), harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.32), (4.0, 0.16), (5.0, 0.1)))
    add_tone(out, 0.0, dur + 0.2, 110.0, lambda t: 0.16 * pulse(t) * (0.6 + 0.4 * math.sin(TAU * (1.0 / 8.0) * t)), harm=((1.0, 1.0), (2.0, 0.4), (3.0, 0.2)))
    # tritone / minor-second cluster swelling across the loop
    add_tone(out, 0.0, dur + 0.2, 58.0, lambda t: 0.14 * (0.35 + 0.65 * (0.5 + 0.5 * math.sin(TAU * (1.0 / 8.0) * t - 1.57))) * pulse(t),
             harm=((1.0, 1.0), (2.0, 0.55), (3.0, 0.3)))
    add_tone(out, 0.0, dur + 0.2, 155.6, lambda t: 0.08 * (0.3 + 0.7 * (0.5 + 0.5 * math.sin(TAU * (2.0 / 8.0) * t))) * (0.5 + 0.5 * math.sin(TAU * 2.0 * t)),
             fm=55.0, fm_amp=9.0)
    # ticking urgency (4 Hz = 32 ticks) + pulsing noise swell
    add_noise(out, 0.0, dur + 0.2, lambda t: 0.30 * pulse(t) * (0.7 + 0.3 * math.sin(TAU * (2.0 / 8.0) * t)),
              rnd, lpf=lambda t: 900.0 + 700.0 * max(0.0, math.sin(TAU * 2.0 * t)), hpf=160.0)
    add_noise(out, 0.0, dur + 0.2, lambda t: 0.10 * (0.4 + 0.6 * max(0.0, math.sin(TAU * 4.0 * t - 0.6)) ** 6), rnd, lpf=5200.0, hpf=1800.0)
    add_tone(out, 0.0, dur + 0.2, 440.0, lambda t: 0.035 * (0.5 + 0.5 * math.sin(TAU * 4.0 * t - 0.6)) ** 4 * (0.6 + 0.4 * math.sin(TAU * (1.0 / 8.0) * t)))
    return finish_loop("amb_chase_tension_loop", out, dur, peak_db=-4.5, rms_floor_db=-23.0)


def make_amb_airlock_relief_loop():
    """8 s Music loop: warm resolved A-major pad only - sine/partial chord with slow breathing swell and gentle FM shimmer (safe-room relief)."""
    dur = 8.0
    out = buf(dur + 0.2)
    swell = lambda t, ph=0.0: 0.72 + 0.28 * math.sin(TAU * (1.0 / 8.0) * t + ph)
    chord = ((110.0, 0.30, 0.0, ((1.0, 1.0), (2.0, 0.35), (3.0, 0.14), (4.0, 0.06))),
             (165.0, 0.22, 0.7, ((1.0, 1.0), (2.0, 0.28), (3.0, 0.1))),
             (220.0, 0.20, 1.4, ((1.0, 1.0), (2.0, 0.25), (3.0, 0.08))),
             (275.0, 0.13, 2.1, ((1.0, 1.0), (2.0, 0.2))),
             (330.0, 0.10, 2.8, ((1.0, 1.0), (2.0, 0.15))),
             (440.0, 0.05, 3.5, ((1.0, 1.0),)))
    for f, g, ph, harm in chord:
        add_tone(out, 0.0, dur + 0.2, f, (lambda gg, p: (lambda t: gg * swell(t, p) * (1.0 + 0.04 * math.sin(TAU * (2.0 / 8.0) * t + p * 1.7))))(g, ph),
                 harm=harm, fm=lambda t: 4.5 + 0.5 * math.sin(TAU * (1.0 / 8.0) * t), fm_amp=0.9)
    add_tone(out, 0.0, dur + 0.2, 660.0, lambda t: 0.022 * (0.4 + 0.6 * math.sin(TAU * (2.0 / 8.0) * t + 1.2) ** 2))
    return finish_loop("amb_airlock_relief_loop", out, dur, peak_db=-5.5, rms_floor_db=-24.0)


def make_amb_electrical_buzz_loop():
    """5 s loop: 100 Hz electrical buzz + crackle fizz + 4 Hz flicker flicker AM."""
    dur = 5.0
    out = buf(dur + 0.16)
    rnd = random.Random(8107)
    add_tone(out, 0.0, dur + 0.16, 100.0, lambda t: 0.30 * (0.72 + 0.28 * abs(math.sin(TAU * 2.0 * t))),
             harm=((1.0, 1.0), (2.0, 0.55), (3.0, 0.45), (4.0, 0.22), (5.0, 0.28), (7.0, 0.16), (9.0, 0.1)))
    add_tone(out, 0.0, dur + 0.16, 50.0, lambda t: 0.12 * (0.85 + 0.15 * math.sin(TAU * 0.4 * t)))
    add_noise(out, 0.0, dur + 0.16, lambda t: 0.26 * (0.5 + 0.5 * abs(math.sin(TAU * 2.0 * t))) * (0.75 + 0.25 * math.sin(TAU * 0.6 * t)),
              rnd, lpf=4200.0, hpf=1100.0)
    for k in range(10):
        t = 0.2 + k * 0.48 + rnd.uniform(-0.1, 0.1)
        add_click(out, t, rnd.uniform(0.08, 0.22), rnd, f_lo=1500.0, f_hi=3800.0, decay=0.003, noise=0.85, dur=0.012)
    return finish_loop("amb_electrical_buzz_loop", out, dur, peak_db=-5.0, rms_floor_db=-25.0)


# ---------------------------------------------------------------------------
# Environmental one-shots
# ---------------------------------------------------------------------------

def make_amb_beacon_tick():
    """Dull electrical beacon tick + low relay thump + faint buzz."""
    dur = 0.28
    out = buf(dur)
    rnd = random.Random(8201)
    add_click(out, 0.004, 0.5, rnd, f_lo=900.0, f_hi=1900.0, decay=0.012, noise=0.5, dur=0.04)
    add_thud(out, 0.004, 0.6, f_start=120.0, f_end=66.0, dur=0.09, decay=0.022)
    add_buzz(out, 0.01, 0.16, 100.0, 0.16, harm_count=7, atk=0.004, rel=0.09)
    add_tone(out, 0.01, 0.14, 220.0, lambda t: 0.1 * sm(t / 0.004) * math.exp(-t / 0.035), harm=((1.0, 1.0), (2.0, 0.4)))
    return finish("amb_beacon_tick", out, peak_db=-4.2, fade_in_ms=1.0, fade_out_ms=25.0)


def _drip(name, rnd, f0, f1, dur, double_at=None, echo_at=None, amp2=0.5):
    out = buf(dur)

    def drop(t0, a, fa, fb, ln):
        add_tone(out, t0, ln, lambda t: fa * (fb / fa) ** min(1.0, t / (ln * 0.35)),
                 lambda t: a * (1.0 - math.exp(-t / 0.0012)) * math.exp(-t / (ln * 0.3)),
                 harm=((1.0, 1.0), (2.0, 0.2), (3.0, 0.06)))
        add_noise(out, t0 - 0.006, ln * 0.8, lambda t: a * 0.35 * sm(t / 0.004) * math.exp(-t / (ln * 0.16)), rnd, lpf=5200.0, hpf=1500.0)

    drop(0.01, 1.0, f0, f1, 0.16)
    add_hiss(out, 0.0, 0.1, 0.22, rnd, lpf=2600.0, hpf=700.0, atk=0.004, decay=0.03)
    if double_at is not None:
        drop(double_at, amp2, f0 * 1.18, f1 * 1.14, 0.13)
    if echo_at is not None:
        drop(echo_at, 0.3, f0 * 0.96, f1 * 0.95, 0.2)
    return finish(name, out, peak_db=-4.5, fade_in_ms=1.0, fade_out_ms=70.0)


def make_amb_drip_1():
    """Single water drip: fast rising blip + tiny splash."""
    return _drip("amb_drip_1", random.Random(8202), 700.0, 1350.0, 0.5)


def make_amb_drip_2():
    """Double drip, lower and slower, with a longer tail."""
    return _drip("amb_drip_2", random.Random(8203), 520.0, 980.0, 0.62, double_at=0.19, amp2=0.62)


def make_amb_drip_3():
    """High quick drip with a soft echo."""
    return _drip("amb_drip_3", random.Random(8204), 1050.0, 1900.0, 0.56, echo_at=0.17)


def _groan(name, seed, f0, f1, f2, dur, parts, rough=9.0):
    """Slow metal hull groan: gliding fundamental f0 -> f1 -> f2 with inharmonic partials + creak AM."""
    out = buf(dur)
    rnd = random.Random(seed)

    def bend(t):
        u = t / dur
        if u < 0.45:
            return f0 + (f1 - f0) * sm(u / 0.45)
        return f1 + (f2 - f1) * sm((u - 0.45) / 0.55)

    env = lambda t: sm(t / 0.25) * sm((dur - t) / 0.45)
    harm = tuple((p, 0.7 ** k) for k, p in enumerate(parts))
    add_tone(out, 0.0, dur, bend, lambda t: 0.42 * env(t) * (0.55 + 0.45 * math.sin(TAU * rough * t + 0.6 * math.sin(TAU * 2.3 * t))),
             harm=harm, fm=lambda t: rough, fm_amp=3.2, fm_ratio=0.5)
    add_tone(out, 0.0, dur, lambda t: bend(t) * 2.02, lambda t: 0.16 * env(t), harm=((1.0, 1.0), (1.51, 0.5), (2.7, 0.3)))
    add_noise(out, 0.0, dur, lambda t: 0.3 * env(t) * (0.5 + 0.5 * math.sin(TAU * rough * t)), rnd,
              lpf=lambda t: 680.0 + 420.0 * bell(t, dur, 0.45), hpf=130.0)
    for t, g in ((dur * 0.18, 0.14), (dur * 0.55, 0.2), (dur * 0.8, 0.12)):
        add_click(out, t, g, rnd, f_lo=420.0, f_hi=1200.0, decay=0.02, noise=0.5, dur=0.06)
    return finish(name, out, peak_db=-4.5, fade_in_ms=40.0, fade_out_ms=120.0, rms_floor_db=-26.0)


def make_amb_metal_groan_1():
    """Long low downward hull groan (0.2 -> 0.1 scale)."""
    return _groan("amb_metal_groan_1", 8205, 150.0, 118.0, 72.0, 2.2, (1.0, 1.41, 2.13, 2.96, 4.1), rough=8.0)


def make_amb_metal_groan_2():
    """Rising-then-falling moan with brighter partials."""
    return _groan("amb_metal_groan_2", 8206, 82.0, 134.0, 68.0, 2.5, (1.0, 1.31, 1.93, 2.62, 3.4, 4.7), rough=10.5)


def make_amb_metal_groan_3():
    """Shorter sharper creak-groan with metallic ticks."""
    return _groan("amb_metal_groan_3", 8207, 172.0, 140.0, 104.0, 1.9, (1.0, 1.58, 2.4, 3.3), rough=13.0)


SOUNDS = [
    ("amb_hub_hum_loop", make_amb_hub_hum_loop),
    ("amb_corridor_loop", make_amb_corridor_loop),
    ("amb_hero_drone_loop", make_amb_hero_drone_loop),
    ("amb_airlock_hum_loop", make_amb_airlock_hum_loop),
    ("amb_chase_tension_loop", make_amb_chase_tension_loop),
    ("amb_airlock_relief_loop", make_amb_airlock_relief_loop),
    ("amb_beacon_tick", make_amb_beacon_tick),
    ("amb_drip_1", make_amb_drip_1),
    ("amb_drip_2", make_amb_drip_2),
    ("amb_drip_3", make_amb_drip_3),
    ("amb_metal_groan_1", make_amb_metal_groan_1),
    ("amb_metal_groan_2", make_amb_metal_groan_2),
    ("amb_metal_groan_3", make_amb_metal_groan_3),
    ("amb_electrical_buzz_loop", make_amb_electrical_buzz_loop),
]
