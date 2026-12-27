#!/usr/bin/env python3
"""Echo Descent - boot / intro sound family (10 original synthesized WAVs, 16 kHz mono PCM16).

Ids kept unchanged from Phase 1: boot_relay_click, boot_psu_hum (loop), boot_fan_spinup,
boot_drive_seek, boot_tape_rewind, boot_post_beep, boot_crt_degauss, boot_static_bed (loop),
boot_uplink_chirp, boot_servo_stand. Same synthesis recipes as before, re-rendered at 16 kHz
with true crossfaded loops (`finish_loop`).
"""
import math
import random

from audio_dsp import (SR, TAU, add_click, add_noise, add_thud, add_tone, buf, env_ar, finish,
                       finish_loop, lp_a, sm)


def lowpass_list(samples, fc):
    a = lp_a(fc)
    y = 0.0
    out = []
    for x in samples:
        y += a * (x - y)
        out.append(y)
    return out


def make_relay_click():
    """~0.20 s: heavy power relay / switch clunk + tiny electrical tick + contact bounce."""
    dur = 0.20
    out = buf(dur)
    rnd = random.Random(101)
    add_thud(out, 0.004, 1.0, f_start=96.0, f_end=44.0, dur=0.12, decay=0.030)
    add_tone(out, 0.004, 0.10, lambda t: 60.0 + 220.0 * math.exp(-t / 0.012),
             lambda t: math.exp(-t / 0.016) * math.sin(min(1.0, t / 0.002) * math.pi * 0.5),
             harm=((1.0, 1.0), (2.02, 0.35), (3.1, 0.18)))
    add_click(out, 0.006, 0.48, rnd, f_lo=1500.0, f_hi=2600.0, decay=0.014, noise=0.5)
    add_click(out, 0.008, 0.22, rnd, f_lo=3200.0, f_hi=5200.0, decay=0.008, noise=0.3)
    add_noise(out, 0.003, 0.006, 0.45, rnd, lpf=7000.0, hpf=2600.0)
    add_thud(out, 0.038, 0.32, f_start=120.0, f_end=70.0, dur=0.07, decay=0.018)
    add_click(out, 0.040, 0.22, rnd, f_lo=1200.0, f_hi=2400.0, decay=0.010, noise=0.4)
    add_click(out, 0.067, 0.10, rnd, f_lo=1800.0, f_hi=3400.0, decay=0.007, noise=0.4)
    add_tone(out, 0.05, 0.13, 100.0, lambda t: 0.06 * math.exp(-t / 0.055))
    return finish("boot_relay_click", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=12.0)


def make_psu_hum():
    """4.0 s loop: old PSU hum - 50 Hz + harmonics + soft hiss, slow breathing swell (crossfaded loop)."""
    dur = 4.0
    out = buf(dur + 0.14)
    rnd = random.Random(202)

    def env(t):
        rise = 0.90 + 0.10 * sm(t / 1.0)
        wob = 1.0 + 0.05 * math.sin(TAU * 0.25 * t) + 0.025 * math.sin(TAU * 0.5 * t + 0.7)
        return rise * wob

    hums = ((50.0, 0.46), (100.0, 0.24), (150.0, 0.13), (200.0, 0.085), (250.0, 0.055),
            (300.0, 0.032), (350.0, 0.020), (400.0, 0.012), (25.0, 0.14))
    for f, g in hums:
        add_tone(out, 0.0, dur + 0.14, f, (lambda gg: (lambda t: env(t) * gg))(g), phase=f * 0.013)
    add_tone(out, 0.0, dur + 0.14, 50.0, lambda t: env(t) * 0.10 * (0.5 + 0.5 * math.sin(TAU * 0.25 * t)),
             harm=((1.0, 0.0), (2.0, 1.0)))
    add_noise(out, 0.0, dur + 0.14, lambda t: env(t) * 0.085, rnd,
              lpf=lambda t: 2400.0 + 500.0 * (0.5 + 0.5 * math.sin(TAU * 0.25 * t)), hpf=110.0)
    add_noise(out, 0.4, 3.2, lambda t: 0.02 * env(0.4 + t), rnd, lpf=700.0)
    add_click(out, 0.16, 0.10, rnd, f_lo=1000.0, f_hi=1900.0, decay=0.012, noise=0.5)
    add_click(out, 0.22, 0.06, rnd, f_lo=1400.0, f_hi=2400.0, decay=0.009, noise=0.4)
    return finish_loop("boot_psu_hum", out, dur, peak_db=-5.0, rms_floor_db=-26.0)


def make_fan_spinup():
    """2.6 s: old case fan / bearing spin-up (rising pitch + whirr settling, small bearing rattle)."""
    dur = 2.6
    out = buf(dur)
    rnd = random.Random(303)

    def spin(t):
        return sm(t / 0.85) ** 0.8

    def env(t):
        e = sm(t / 0.10)
        if t < 0.12:
            e *= 0.55 + 0.45 * sm(t / 0.12)
        if t > dur - 0.42:
            e *= sm((dur - t) / 0.42)
        return e

    def blade_f(t):
        return 30.0 + 70.0 * spin(t) - 5.0 * sm((t - 1.8) / 0.6)

    add_tone(out, 0.0, dur, blade_f, lambda t: env(t) * (0.20 + 0.10 * spin(t)),
             harm=((1.0, 1.0), (2.0, 0.42), (3.0, 0.20), (4.0, 0.09)))
    add_noise(out, 0.0, dur, lambda t: env(t) * (0.12 + 0.52 * spin(t)), rnd,
              lpf=lambda t: 260.0 + 1050.0 * spin(t), hpf=lambda t: 70.0 + 110.0 * spin(t),
              am=lambda t: blade_f(t) * 2.2, am_depth=0.38)
    add_noise(out, 0.15, dur - 0.15, lambda t: env(0.15 + t) * (0.05 + 0.16 * spin(t + 0.15)), rnd,
              lpf=lambda t: 3800.0 + 1700.0 * spin(t), hpf=1300.0, am=lambda t: blade_f(t + 0.15) * 3.1, am_depth=0.5)
    for tt, g in ((0.10, 0.10), (0.17, 0.09), (0.24, 0.075), (0.33, 0.06), (0.43, 0.05), (0.55, 0.035), (0.70, 0.025)):
        add_click(out, tt, g, rnd, f_lo=2400.0, f_hi=5200.0, decay=0.007, noise=0.55, dur=0.022)
    add_tone(out, 0.02, 0.7, lambda t: 420.0 + 620.0 * sm(t / 0.6),
             lambda t: 0.035 * sm(t / 0.05) * (1.0 - sm((t - 0.35) / 0.35)))
    return finish("boot_fan_spinup", out, peak_db=-5.0, fade_in_ms=4.0, fade_out_ms=10.0)


def make_drive_seek():
    """1.5 s: floppy / old HDD head chatter, stepper seeks, clicks and brief spindle rattle."""
    dur = 1.5
    out = buf(dur)
    rnd = random.Random(404)
    add_tone(out, 0.0, dur, 73.0, lambda t: 0.10 * env_ar(t, dur, 0.05, 0.15), harm=((1.0, 1.0), (2.0, 0.25), (3.01, 0.10)))
    add_tone(out, 0.0, dur, 146.0, lambda t: 0.05 * env_ar(t, dur, 0.05, 0.15))
    add_noise(out, 0.0, dur, lambda t: 0.05 * env_ar(t, dur, 0.08, 0.2), rnd, lpf=1800.0, hpf=180.0)
    pattern = [
        (0.04, 0.55, 1500, 2700, 0.008, False), (0.115, 0.45, 1900, 3100, 0.006, False),
        (0.185, 0.80, 950, 1800, 0.014, True), (0.225, 0.35, 1700, 2800, 0.006, False),
        (0.265, 0.42, 1500, 2500, 0.007, False), (0.36, 0.70, 1100, 2100, 0.012, True),
        (0.40, 0.32, 2000, 3200, 0.005, False), (0.52, 0.50, 1400, 2600, 0.008, False),
        (0.60, 0.36, 1700, 2900, 0.006, False), (0.68, 0.85, 900, 1700, 0.015, True),
        (0.72, 0.32, 1600, 2700, 0.006, False), (0.755, 0.30, 1800, 3000, 0.005, False),
        (0.88, 0.55, 1300, 2400, 0.009, False), (0.96, 0.42, 1600, 2800, 0.007, False),
        (1.04, 0.72, 1000, 1900, 0.013, True), (1.08, 0.30, 2000, 3200, 0.005, False),
        (1.20, 0.55, 1400, 2600, 0.008, False), (1.275, 0.45, 1800, 2900, 0.006, False),
        (1.34, 0.30, 1600, 2700, 0.006, False),
    ]
    for (t, g, flo, fhi, dec, thunk) in pattern:
        add_click(out, t, g * 0.55, rnd, f_lo=flo, f_hi=fhi, decay=dec, noise=0.65)
        if thunk:
            add_thud(out, t, g * 0.40, f_start=155.0, f_end=95.0, dur=0.055, decay=0.016)
    for t0, g in ((0.33, 0.26), (0.65, 0.30), (1.01, 0.26), (1.24, 0.22)):
        for k in range(4):
            add_click(out, t0 + k * 0.011, g * (1.0 - k * 0.14), rnd, f_lo=1200.0, f_hi=2200.0, decay=0.005, noise=0.5, dur=0.014)
    add_thud(out, 1.38, 0.36, f_start=120.0, f_end=70.0, dur=0.08, decay=0.02)
    add_click(out, 1.383, 0.25, rnd, f_lo=1100.0, f_hi=2200.0, decay=0.010, noise=0.5)
    return finish("boot_drive_seek", out, peak_db=-4.0, fade_in_ms=3.0, fade_out_ms=15.0)


def make_tape_rewind():
    """1.65 s: recorder pack tape spool whirr spinning up/down + faint spool clicks."""
    dur = 1.65
    out = buf(dur)
    rnd = random.Random(505)

    def speed(t):
        up = sm((t - 0.03) / 0.28)
        down = 1.0 - sm((t - (dur - 0.55)) / 0.48)
        return max(0.0, up * down)

    def spool_f(t):
        return 95.0 + 165.0 * speed(t)

    def env(t):
        return 0.15 + 0.85 * speed(t)

    add_tone(out, 0.0, dur, spool_f, lambda t: 0.26 * env(t) * sm(t / 0.03) * sm((dur - t) / 0.08),
             harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.22), (4.0, 0.10)), fm=11.0, fm_amp=2.2, fm_ratio=0.9)
    add_noise(out, 0.0, dur, lambda t: 0.34 * env(t) * sm(t / 0.025) * sm((dur - t) / 0.07), rnd,
              lpf=lambda t: 700.0 + 2900.0 * speed(t), hpf=lambda t: 240.0 + 500.0 * speed(t),
              am=lambda t: spool_f(t) * 0.55, am_depth=0.42)
    add_noise(out, 0.05, dur - 0.1, lambda t: 0.11 * speed(t + 0.05) * env_ar(t, dur - 0.1, 0.08, 0.15), rnd,
              lpf=6500.0, hpf=1500.0, am=lambda t: spool_f(t + 0.05) * 1.1, am_depth=0.35)
    t = 0.08
    while t < dur - 0.14:
        s = speed(t)
        if s > 0.08:
            add_click(out, t, 0.10 + 0.14 * s, rnd, f_lo=1600.0, f_hi=3400.0, decay=0.004, noise=0.45, dur=0.012)
        t += 1.0 / (14.0 + 26.0 * s)
    add_click(out, 0.015, 0.30, rnd, f_lo=900.0, f_hi=2000.0, decay=0.012, noise=0.5)
    add_thud(out, 0.015, 0.26, f_start=120.0, f_end=70.0, dur=0.06, decay=0.018)
    add_click(out, dur - 0.13, 0.24, rnd, f_lo=1000.0, f_hi=2100.0, decay=0.012, noise=0.5)
    add_thud(out, dur - 0.13, 0.22, f_start=110.0, f_end=65.0, dur=0.06, decay=0.020)
    return finish("boot_tape_rewind", out, peak_db=-5.0, fade_in_ms=4.0, fade_out_ms=14.0)


def make_post_beep():
    """0.16 s: classic single PC-speaker POST beep, slightly muted / old."""
    dur = 0.16
    out = buf(dur)
    rnd = random.Random(606)
    add_tone(out, 0.0, dur, lambda t: 882.0 - 10.0 * (t / dur) + 1.5 * math.sin(TAU * 47.0 * t),
             lambda t: 0.62 * env_ar(t, dur, 0.004, 0.030),
             harm=((1.0, 1.0), (2.0, 0.10), (3.0, 0.26), (5.0, 0.10), (7.0, 0.035)))
    add_noise(out, 0.0, 0.005, 0.22, rnd, lpf=5500.0, hpf=1200.0)
    out = lowpass_list(out, 3600.0)
    return finish("boot_post_beep", out, peak_db=-4.0, fade_in_ms=2.0, fade_out_ms=5.0)


def make_crt_degauss():
    """1.25 s: CRT degauss thump + descending wobble 'bwong' + static crackle."""
    dur = 1.25
    out = buf(dur)
    rnd = random.Random(707)
    add_thud(out, 0.012, 1.0, f_start=100.0, f_end=44.0, dur=0.24, decay=0.065)
    add_noise(out, 0.006, 0.035, 0.42, rnd, lpf=900.0, hpf=80.0)

    def wob_f(t):
        return 88.0 + 62.0 * math.exp(-t / 0.17) - 8.0 * sm(t / 1.2)

    wob_env = lambda t: (1.0 - math.exp(-t / 0.006)) * math.exp(-t / 0.34)
    add_tone(out, 0.015, 1.0, wob_f, lambda t: 0.60 * wob_env(t) * (1.0 + 0.18 * math.sin(TAU * 7.5 * t)),
             harm=((1.0, 1.0), (2.0, 0.42), (3.0, 0.16), (4.0, 0.06)), fm=5.2, fm_amp=7.5, fm_ratio=1.0)
    add_tone(out, 0.03, 0.75, lambda t: 205.0 + 90.0 * math.exp(-t / 0.12),
             lambda t: 0.16 * math.exp(-t / 0.20) * (1 - math.exp(-t / 0.004)), harm=((1.0, 1.0), (2.02, 0.3)))
    add_tone(out, 0.02, 0.9, 50.0, lambda t: 0.14 * math.exp(-t / 0.32), harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.2)))
    add_noise(out, 0.01, 0.24, lambda t: 0.30 * math.exp(-t / 0.07), rnd, lpf=6200.0, hpf=900.0)
    add_noise(out, 0.26, 0.30, lambda t: 0.11 * math.exp(-t / 0.12), rnd, lpf=5200.0, hpf=700.0)
    add_noise(out, 0.55, 0.45, lambda t: 0.035 * math.exp(-t / 0.22), rnd, lpf=4800.0, hpf=500.0)
    for tt, g in ((0.03, 0.26), (0.08, 0.20), (0.14, 0.18), (0.22, 0.12), (0.31, 0.10), (0.42, 0.07)):
        add_click(out, tt, g, rnd, f_lo=1800.0, f_hi=5200.0, decay=0.004, noise=0.8, dur=0.014)
    return finish("boot_crt_degauss", out, peak_db=-4.0, fade_in_ms=2.0, fade_out_ms=60.0)


def make_static_bed():
    """4.0 s loop: quiet CRT static / crackle / hum bed (crossfaded loop)."""
    dur = 4.0
    out = buf(dur + 0.14)
    rnd = random.Random(808)

    def env(t):
        return 0.88 + 0.07 * math.sin(TAU * 0.5 * t) + 0.04 * math.sin(TAU * 1.0 * t + 1.0)

    for f, g in ((50.0, 0.20), (100.0, 0.075), (150.0, 0.032), (25.0, 0.06)):
        add_tone(out, 0.0, dur + 0.14, f, (lambda gg: (lambda t: env(t) * gg))(g), phase=f * 0.011)
    # faint high CRT whistle (kept below the 8 kHz Nyquist of the 16 kHz pack)
    add_tone(out, 0.0, dur + 0.14, 6100.0, lambda t: env(t) * 0.014, fm=0.7, fm_amp=2.5, fm_ratio=1.0)
    add_noise(out, 0.0, dur + 0.14, lambda t: env(t) * 0.155, rnd,
              lpf=lambda t: 3800.0 + 600.0 * math.sin(TAU * 0.5 * t), hpf=420.0, am=lambda t: 3.0, am_depth=0.22)
    add_noise(out, 0.0, dur + 0.14, lambda t: env(t) * 0.055, rnd, lpf=6800.0, hpf=2400.0)
    t = 0.25
    while t < dur - 0.25:
        if rnd.random() < 0.68:
            g = rnd.uniform(0.08, 0.30)
            add_click(out, t, g, rnd, f_lo=rnd.uniform(1400.0, 2400.0), f_hi=rnd.uniform(3000.0, 4200.0),
                      decay=rnd.uniform(0.0025, 0.006), noise=0.9, dur=0.012)
        t += rnd.uniform(0.055, 0.16)
    add_noise(out, 0.4, 3.2, lambda t: 0.045 * env(0.4 + t) * (0.5 + 0.5 * math.sin(TAU * 1.5 * t)), rnd,
              lpf=3000.0, hpf=1100.0, am=6.0, am_depth=0.6)
    return finish_loop("boot_static_bed", out, dur, peak_db=-6.0, rms_floor_db=-26.0)


def make_uplink_chirp():
    """0.95 s: old modem-like handshake chirps + data warble when Surface Command uplinks."""
    dur = 0.95
    out = buf(dur)
    rnd = random.Random(909)
    add_tone(out, 0.01, 0.15, lambda t: 2100.0 - 60.0 * sm(t / 0.14) + 25.0 * math.sin(TAU * 23.0 * t),
             lambda t: 0.34 * env_ar(t, 0.15, 0.008, 0.018), harm=((1.0, 1.0), (2.0, 0.12), (3.0, 0.05)))
    add_tone(out, 0.14, 0.13, lambda t: 950.0 + 1500.0 * sm(t / 0.13), lambda t: 0.32 * env_ar(t, 0.13, 0.005, 0.012),
             harm=((1.0, 1.0), (2.0, 0.18)))

    def add_fsk(t0, length, f_mark, f_space, baud, amp, seed_r):
        n = int(round(length * SR))
        rr = random.Random(seed_r)
        ph = 0.0
        bits_left = 0
        cur_f = f_mark
        for k in range(n):
            i = int(round(t0 * SR)) + k
            if i < 0 or i >= len(out):
                continue
            if bits_left <= 0:
                cur_f = f_mark if rr.random() < 0.5 else f_space
                bits_left = max(1, int(round(SR / baud)))
            bits_left -= 1
            t = k / SR
            ph += TAU * cur_f / SR
            e = env_ar(t, length, 0.005, 0.010)
            out[i] += amp * e * (math.sin(ph) + 0.20 * math.sin(2.0 * ph) + 0.08 * math.sin(3.0 * ph))

    add_fsk(0.25, 0.20, 2000.0, 1250.0, 58.0, 0.26, 911)
    add_tone(out, 0.44, 0.11, lambda t: 2400.0 - 1250.0 * sm(t / 0.11), lambda t: 0.27 * env_ar(t, 0.11, 0.004, 0.012),
             harm=((1.0, 1.0), (2.0, 0.15)))
    add_fsk(0.545, 0.21, 1270.0, 1070.0, 44.0, 0.24, 913)
    add_tone(out, 0.755, 0.10, lambda t: 1250.0 + 900.0 * sm(t / 0.09), lambda t: 0.26 * env_ar(t, 0.10, 0.004, 0.03),
             harm=((1.0, 1.0), (2.0, 0.16)))
    add_click(out, 0.012, 0.16, rnd, f_lo=1300.0, f_hi=2600.0, decay=0.008, noise=0.55)
    add_click(out, 0.86, 0.14, rnd, f_lo=1200.0, f_hi=2300.0, decay=0.008, noise=0.4)
    add_noise(out, 0.0, 0.90, lambda t: 0.035 * env_ar(t, 0.90, 0.02, 0.06), rnd, lpf=4500.0, hpf=500.0)
    out = lowpass_list(out, 3500.0)
    a = lp_a(120.0)
    lp = 0.0
    for i in range(len(out)):
        lp += a * (out[i] - lp)
        out[i] = math.tanh((out[i] - lp) * 1.15) * 0.94
    return finish("boot_uplink_chirp", out, peak_db=-4.0, fade_in_ms=3.0, fade_out_ms=18.0)


def servo_whine(out, t0, dur, f_fn, gain, rnd, gear_harm=11.0, tooth_f=18.0, buzz=0.0):
    """Servo motor whine + gear whirr + small noise layer."""
    def env(t):
        e = sm(t / 0.11) * sm((dur - t) / 0.16)
        if buzz > 0.0:
            e *= 0.84 + buzz * math.sin(TAU * 1.5 * t)
        return e

    add_tone(out, t0, dur, f_fn, lambda t: gain * env(t),
             harm=((1.0, 1.0), (2.0, 0.46), (3.0, 0.24), (4.01, 0.12), (5.0, 0.06)),
             fm=lambda t: f_fn(t) * 0.022, fm_amp=3.0, fm_ratio=1.0)
    add_tone(out, t0, dur, lambda t: f_fn(t) * gear_harm, lambda t: gain * 0.10 * env(t),
             fm=lambda t: f_fn(t) * tooth_f, fm_amp=1.0, fm_ratio=1.0)
    add_noise(out, t0, dur, lambda t: gain * 0.48 * env(t), rnd,
              lpf=lambda t: min(5200.0, 500.0 + f_fn(t) * 7.0), hpf=lambda t: max(60.0, 120.0 + f_fn(t) * 0.6),
              am=lambda t: max(4.0, f_fn(t) / 9.0), am_depth=0.46)


def make_servo_stand():
    """3.2 s: robot stand-up - two servo whines, gear whirr, hydraulic hiss, two metallic joint clunks."""
    dur = 3.2
    out = buf(dur)
    rnd = random.Random(1010)

    def clunk(t, gain, heavy=True):
        add_thud(out, t, gain * 0.95, f_start=118.0 if heavy else 105.0, f_end=52.0, dur=0.20, decay=0.050)
        add_click(out, t + 0.002, gain * 0.55, rnd, f_lo=1050.0, f_hi=1900.0, decay=0.022, noise=0.55, dur=0.09)
        add_click(out, t + 0.004, gain * 0.25, rnd, f_lo=2600.0, f_hi=4200.0, decay=0.030, noise=0.3, dur=0.09)
        add_tone(out, t, 0.28, lambda tt: 560.0 + 60.0 * math.exp(-tt / 0.03),
                 lambda tt: gain * 0.15 * math.exp(-tt / 0.075) * (1 - math.exp(-tt / 0.002)),
                 harm=((1.0, 1.0), (1.58, 0.5), (2.71, 0.25)))
        add_click(out, t + 0.048, gain * 0.14, rnd, f_lo=1700.0, f_hi=3200.0, decay=0.008, noise=0.5, dur=0.03)

    clunk(0.04, 0.90, True)
    servo_whine(out, 0.16, 1.66,
                lambda t: (150.0 + 190.0 * sm(t / 0.95) - 42.0 * sm((t - 1.12) / 0.5)) * (1.0 + 0.012 * math.sin(TAU * 9.0 * t)),
                0.52, rnd, gear_harm=9.0, tooth_f=15.0, buzz=0.06)
    servo_whine(out, 1.05, 1.42,
                lambda t: 235.0 + 175.0 * sm(t / 0.62) - 150.0 * sm((t - 0.72) / 0.58),
                0.27, rnd, gear_harm=12.0, tooth_f=12.0, buzz=0.04)
    add_noise(out, 1.38, 0.72, lambda t: 0.36 * sm(t / 0.035) * math.exp(-t / 0.24) * (1.0 + 0.10 * math.sin(TAU * 31.0 * t)),
              rnd, lpf=lambda t: 5200.0 - 1900.0 * sm(t / 0.5), hpf=1700.0)
    add_tone(out, 1.40, 0.25, lambda t: 820.0 - 260.0 * sm(t / 0.22), lambda t: 0.055 * sm(t / 0.02) * sm((0.25 - t) / 0.12))
    clunk(2.02, 0.84, True)
    servo_whine(out, 2.24, 0.72,
                lambda t: 275.0 - 85.0 * sm(t / 0.55) + 12.0 * sm((t - 0.3) / 0.3),
                0.20, rnd, gear_harm=10.0, tooth_f=10.0)
    add_tone(out, 2.60, 0.16, lambda t: 1320.0 + 160.0 * sm(t / 0.10), lambda t: 0.07 * env_ar(t, 0.16, 0.008, 0.03), harm=((1.0, 1.0), (2.0, 0.2)))
    add_click(out, 2.93, 0.22, rnd, f_lo=1300.0, f_hi=2400.0, decay=0.010, noise=0.5)
    add_thud(out, 2.94, 0.20, f_start=105.0, f_end=62.0, dur=0.08, decay=0.022)
    add_tone(out, 2.75, 0.42, 50.0, lambda t: 0.055 * sm(t / 0.08) * sm((0.42 - t) / 0.16), harm=((1.0, 1.0), (2.0, 0.4), (3.0, 0.15)))
    return finish("boot_servo_stand", out, peak_db=-4.0, fade_in_ms=2.0, fade_out_ms=60.0)


SOUNDS = [
    ("boot_relay_click", make_relay_click),
    ("boot_psu_hum", make_psu_hum),
    ("boot_fan_spinup", make_fan_spinup),
    ("boot_drive_seek", make_drive_seek),
    ("boot_tape_rewind", make_tape_rewind),
    ("boot_post_beep", make_post_beep),
    ("boot_crt_degauss", make_crt_degauss),
    ("boot_static_bed", make_static_bed),
    ("boot_uplink_chirp", make_uplink_chirp),
    ("boot_servo_stand", make_servo_stand),
]
