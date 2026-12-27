#!/usr/bin/env python3
"""Echo Descent - procedural boot / intro audio pack (original synthesized WAVs, no downloads).

Generates ten 16-bit PCM mono 22,050 Hz WAV files into assets/audio/ using ONLY the Python
standard library (math / random / wave / struct / array): runs with system Python 3.8+ or
Blender's bundled Python, no numpy or third-party packages required.

Usage:
    python tools/art/build_audio.py            # or: blender -b --factory-startup -P tools/art/build_audio.py
    python tools/art/build_audio.py -- list    # no extra args needed; prints a size/level report

Sound list (see ART_DIRECTION.md §9.3 / §8.3 ArtAudio):
    boot_relay_click    heavy power relay clunk + electrical tick
    boot_psu_hum        old PSU hum (50 Hz + harmonics + hiss), fade-loopable
    boot_fan_spinup     old case fan / bearing spin-up settling to whirr
    boot_drive_seek     floppy / old HDD head chatter + rattles
    boot_tape_rewind    robot recorder pack tape spool whirr + faint clicks
    boot_post_beep      classic PC-speaker POST beep, slightly muted/old
    boot_crt_degauss    CRT degauss thump + descending wobble "bwong" + static crackle
    boot_static_bed     quiet CRT static / crackle / hum bed, fade-loopable
    boot_uplink_chirp   old modem / handshake chirps + data warble (Surface Command uplink)
    boot_servo_stand    robot stand-up: servo whines, gear whirr, hydraulic hiss, 2 joint clunks

All files are peak-normalised around -4 to -6 dBFS (never clipping), DC-free, short edge fades.
"""
import array
import math
import os
import random
import sys
import wave

SR = 22050
TAU = math.tau
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(REPO, "assets", "audio")


# ---------------------------------------------------------------------------
# tiny DSP helpers (stdlib only)
# ---------------------------------------------------------------------------

def sm(t):
    """Smoothstep clamped 0..1."""
    if t <= 0.0:
        return 0.0
    if t >= 1.0:
        return 1.0
    return t * t * (3.0 - 2.0 * t)


def env_ar(t, dur, atk=0.004, rel=0.05):
    """Attack / release envelope; t and dur seconds."""
    if t < 0.0 or t > dur:
        return 0.0
    a = sm(t / max(atk, 1e-6))
    r = sm((dur - t) / max(rel, 1e-6))
    return a * r


def lp_a(fc):
    return 1.0 - math.exp(-TAU * max(10.0, min(fc, SR * 0.45)) / SR)


def buf(dur):
    return [0.0] * int(round(dur * SR))


def add_tone(out, t0, dur, freq, amp, phase=0.0, harm=((1.0, 1.0),), fm=None, fm_amp=0.0, fm_ratio=2.0):
    """Phase-integrated sine / harmonic stack; freq, amp, fm may be callables of local time."""
    n0 = int(round(t0 * SR))
    n = int(round(dur * SR))
    ph = phase
    fm_ph = 0.0
    for k in range(n):
        i = n0 + k
        if i < 0 or i >= len(out):
            continue
        t = k / SR
        f = freq(t) if callable(freq) else freq
        if fm is not None:
            fm_ph += TAU * (fm(t) if callable(fm) else fm) / SR
            f = f + fm_amp * math.sin(fm_ph) * fm_ratio
        ph += TAU * f / SR
        a = amp(t) if callable(amp) else amp
        s = 0.0
        for h, g in harm:
            s += g * math.sin(ph * h)
        out[i] += a * s


def add_noise(out, t0, dur, amp, rnd, lpf=None, hpf=None, am=None, am_depth=0.0):
    """Filtered noise burst. lpf/hpf: cutoff float or callable(local t); am: LFO freq callable/float."""
    n0 = int(round(t0 * SR))
    n = int(round(dur * SR))
    lp = 0.0
    hp = 0.0
    am_ph = 0.0
    for k in range(n):
        i = n0 + k
        if i < 0 or i >= len(out):
            continue
        t = k / SR
        x = rnd.uniform(-1.0, 1.0)
        if lpf is not None:
            fc = lpf(t) if callable(lpf) else lpf
            a = lp_a(fc)
            lp += a * (x - lp)
            x = lp
        if hpf is not None:
            fc = hpf(t) if callable(hpf) else hpf
            a = lp_a(fc)
            hp += a * (x - hp)
            x = x - hp
        if am is not None:
            f = am(t) if callable(am) else am
            am_ph += TAU * f / SR
            x *= (1.0 - am_depth) + am_depth * (0.5 + 0.5 * math.sin(am_ph))
        a_t = amp(t) if callable(amp) else amp
        out[i] += x * a_t


def add_click(out, t, amp, rnd, f_lo=900.0, f_hi=2600.0, decay=0.010, noise=0.4, dur=None):
    """Short metallic click: damped sine cluster + band-limited noise tick."""
    dur = dur if dur is not None else max(0.02, decay * 5.0)
    n0 = int(round(t * SR))
    n = int(round(dur * SR))
    f1 = rnd.uniform(f_lo, f_hi)
    f2 = f1 * rnd.uniform(1.45, 1.9)
    ph1 = rnd.uniform(0.0, TAU)
    ph2 = rnd.uniform(0.0, TAU)
    hp = 0.0
    for k in range(n):
        i = n0 + k
        if i < 0 or i >= len(out):
            continue
        tt = k / SR
        e = math.exp(-tt / max(decay, 1e-4))
        s = 0.62 * math.sin(TAU * f1 * tt + ph1) + 0.28 * math.sin(TAU * f2 * tt + ph2)
        nx = rnd.uniform(-1.0, 1.0)
        hp += lp_a(f_lo * 0.9) * (nx - hp)
        tick = (nx - hp) * math.exp(-tt / 0.004)
        out[i] += amp * e * s + amp * noise * tick


def add_thud(out, t, amp, f_start=88.0, f_end=46.0, dur=0.16, decay=0.045):
    """Low damped body thump with pitch drop."""
    n0 = int(round(t * SR))
    n = int(round(dur * SR))
    ph = 0.0
    for k in range(n):
        i = n0 + k
        if i < 0 or i >= len(out):
            continue
        tt = k / SR
        f = f_end + (f_start - f_end) * math.exp(-tt / 0.03)
        ph += TAU * f / SR
        e = (1.0 - math.exp(-tt / 0.0025)) * math.exp(-tt / decay)
        out[i] += amp * e * math.sin(ph)


def finish(name, samples, peak_db=-4.0, fade_in_ms=3.0, fade_out_ms=4.0, highpass_dc=True):
    """DC-remove, peak-normalise to peak_db dBFS, apply short edge fades, return (int16 array, stats)."""
    n = len(samples)
    if highpass_dc:
        mean = sum(samples) / n
        samples = [s - mean for s in samples]
    # gentle DC blocker / subsonic remove (one-pole HP at 18 Hz) to keep int16 clean
    a = lp_a(18.0)
    lp = 0.0
    for i in range(n):
        x = samples[i]
        lp += a * (x - lp)
        samples[i] = x - lp
    peak = max(abs(s) for s in samples)
    if peak < 1e-9:
        raise RuntimeError("silent asset: " + name)
    target = 10.0 ** (peak_db / 20.0)
    g = target / peak
    for i in range(n):
        samples[i] *= g
    # short raised-cosine edge fades (guarantee click-free start/end and clean loops)
    fi = max(1, int(round(fade_in_ms * 0.001 * SR)))
    fo = max(1, int(round(fade_out_ms * 0.001 * SR)))
    for i in range(min(fi, n)):
        samples[i] *= 0.5 - 0.5 * math.cos(math.pi * i / fi)
    for i in range(min(fo, n)):
        samples[n - 1 - i] *= 0.5 - 0.5 * math.cos(math.pi * i / fo)
    ints = array.array("h")
    for s in samples:
        v = int(round(max(-0.999, min(0.999, s)) * 32767.0))
        if v > 32767:
            v = 32767
        elif v < -32768:
            v = -32768
        ints.append(v)
    return ints


def stats(ints):
    n = len(ints)
    peak = max(abs(v) for v in ints) / 32768.0
    rms = math.sqrt(sum((v / 32768.0) ** 2 for v in ints) / n)
    pk_db = 20.0 * math.log10(max(peak, 1e-9))
    rms_db = 20.0 * math.log10(max(rms, 1e-9))
    return pk_db, rms_db


def write_wav(name, ints):
    path = os.path.join(OUT_DIR, name + ".wav")
    arr = array.array("h", ints)
    if sys.byteorder == "big":
        arr.byteswap()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(arr.tobytes())
    return path


# ---------------------------------------------------------------------------
# sound generators
# ---------------------------------------------------------------------------

def make_relay_click():
    """~0.20 s: heavy power relay / switch clunk + tiny electrical tick + contact bounce."""
    dur = 0.20
    out = buf(dur)
    rnd = random.Random(101)
    # heavy solenoid thunk
    add_thud(out, 0.004, 1.0, f_start=96.0, f_end=44.0, dur=0.12, decay=0.030)
    add_tone(out, 0.004, 0.10, lambda t: 60.0 + 220.0 * math.exp(-t / 0.012), lambda t: math.exp(-t / 0.016) * math.sin(min(1.0, t / 0.002) * math.pi * 0.5), harm=((1.0, 1.0), (2.02, 0.35), (3.1, 0.18)))
    # metallic latch ring
    add_click(out, 0.006, 0.48, rnd, f_lo=1500.0, f_hi=2600.0, decay=0.014, noise=0.5)
    add_click(out, 0.008, 0.22, rnd, f_lo=3200.0, f_hi=5200.0, decay=0.008, noise=0.3)
    # tiny electrical tick right at make
    add_noise(out, 0.003, 0.006, 0.45, rnd, lpf=7000.0, hpf=2600.0)
    # contact bounce / spring rattle
    add_thud(out, 0.038, 0.32, f_start=120.0, f_end=70.0, dur=0.07, decay=0.018)
    add_click(out, 0.040, 0.22, rnd, f_lo=1200.0, f_hi=2400.0, decay=0.010, noise=0.4)
    add_click(out, 0.067, 0.10, rnd, f_lo=1800.0, f_hi=3400.0, decay=0.007, noise=0.4)
    # faint low hum tail from the latch coil collapsing
    add_tone(out, 0.05, 0.13, 100.0, lambda t: 0.06 * math.exp(-t / 0.055))
    return finish("boot_relay_click", out, peak_db=-4.0, fade_in_ms=1.0, fade_out_ms=12.0)


def make_psu_hum():
    """4.0 s: old PSU hum - 50 Hz fundamental + harmonics + soft hiss, slow swell/rise; fade-loopable."""
    dur = 4.0
    out = buf(dur)
    rnd = random.Random(202)
    # swell/rise envelope: slow power-up swell, steady, gentle end release (loop-friendly fades)
    def env(t):
        rise = sm((t - 0.08) / 1.1) * 0.72 + 0.28
        if t < 0.03:
            rise *= sm(t / 0.03)
        if t > dur - 0.42:
            rise *= sm((dur - t) / 0.42)
        wob = 1.0 + 0.05 * math.sin(TAU * 0.5 * t) + 0.025 * math.sin(TAU * 1.0 * t + 0.7)
        return rise * wob

    hums = ((50.0, 0.46), (100.0, 0.24), (150.0, 0.13), (200.0, 0.085), (250.0, 0.055),
            (300.0, 0.032), (350.0, 0.020), (400.0, 0.012), (25.0, 0.14))
    for f, g in hums:
        add_tone(out, 0.0, dur, f, (lambda gg: (lambda t: env(t) * gg))(g), phase=f * 0.013)
    # slow mechanical/capacitor rumble (sub amplitude wobble)
    add_tone(out, 0.0, dur, 50.0, lambda t: env(t) * 0.10 * (0.5 + 0.5 * math.sin(TAU * 0.25 * t)), harm=((1.0, 0.0), (2.0, 1.0)))
    # soft warm hiss / airflow
    add_noise(out, 0.0, dur, lambda t: env(t) * 0.085, rnd, lpf=lambda t: 2600.0 + 900.0 * sm(t / 2.4), hpf=110.0)
    # faint transformer buzz band + tiny rattle impulse early on
    add_noise(out, 0.6, 2.6, lambda t: 0.02 * env(0.6 + t), rnd, lpf=700.0)
    add_click(out, 0.16, 0.10, rnd, f_lo=1000.0, f_hi=1900.0, decay=0.012, noise=0.5)
    add_click(out, 0.22, 0.06, rnd, f_lo=1400.0, f_hi=2400.0, decay=0.009, noise=0.4)
    return finish("boot_psu_hum", out, peak_db=-5.0, fade_in_ms=30.0, fade_out_ms=40.0)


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

    # blade-pass motor pitch sweeps up 34 -> ~98 Hz with slight settle
    def blade_f(t):
        return 30.0 + 70.0 * spin(t) - 5.0 * sm((t - 1.8) / 0.6)

    add_tone(out, 0.0, dur, blade_f, lambda t: env(t) * (0.20 + 0.10 * spin(t)),
             harm=((1.0, 1.0), (2.0, 0.42), (3.0, 0.20), (4.0, 0.09)))
    # air noise band sweeping upward and widening, amplitude-modulated by blade pass (whirr)
    add_noise(out, 0.0, dur, lambda t: env(t) * (0.12 + 0.52 * spin(t)), rnd,
              lpf=lambda t: 260.0 + 1050.0 * spin(t), hpf=lambda t: 70.0 + 110.0 * spin(t),
              am=lambda t: blade_f(t) * 2.2, am_depth=0.38)
    # second noise layer: airy top whirr
    add_noise(out, 0.15, dur - 0.15, lambda t: env(0.15 + t) * (0.05 + 0.16 * spin(t + 0.15)), rnd,
              lpf=lambda t: 3800.0 + 1700.0 * spin(t), hpf=1300.0, am=lambda t: blade_f(t + 0.15) * 3.1, am_depth=0.5)
    # bearing rattle during spin-up (sparse high ticks slowing as it spins up)
    for tt, g in ((0.10, 0.10), (0.17, 0.09), (0.24, 0.075), (0.33, 0.06), (0.43, 0.05), (0.55, 0.035), (0.70, 0.025)):
        add_click(out, tt, g, rnd, f_lo=2400.0, f_hi=5200.0, decay=0.007, noise=0.55, dur=0.022)
    # tiny startup whine of dry bearing
    add_tone(out, 0.02, 0.7, lambda t: 420.0 + 620.0 * sm(t / 0.6), lambda t: 0.035 * sm(t / 0.05) * (1.0 - sm((t - 0.35) / 0.35)))
    return finish("boot_fan_spinup", out, peak_db=-5.0, fade_in_ms=4.0, fade_out_ms=10.0)


def make_drive_seek():
    """1.5 s: floppy / old HDD head chatter, stepper seeks, clicks and brief spindle rattle."""
    dur = 1.5
    out = buf(dur)
    rnd = random.Random(404)
    # spindle motor hum
    add_tone(out, 0.0, dur, 73.0, lambda t: 0.10 * env_ar(t, dur, 0.05, 0.15), harm=((1.0, 1.0), (2.0, 0.25), (3.01, 0.10)))
    add_tone(out, 0.0, dur, 146.0, lambda t: 0.05 * env_ar(t, dur, 0.05, 0.15))
    # background air/rattle
    add_noise(out, 0.0, dur, lambda t: 0.05 * env_ar(t, dur, 0.08, 0.2), rnd, lpf=1800.0, hpf=180.0)
    # seek/click pattern: (time, strength, pitch low, pitch high, decay, thunk?)
    pattern = [
        (0.04, 0.55, 1500, 2700, 0.008, False),
        (0.115, 0.45, 1900, 3100, 0.006, False),
        (0.185, 0.80, 950, 1800, 0.014, True),
        (0.225, 0.35, 1700, 2800, 0.006, False),
        (0.265, 0.42, 1500, 2500, 0.007, False),
        (0.36, 0.70, 1100, 2100, 0.012, True),
        (0.40, 0.32, 2000, 3200, 0.005, False),
        (0.52, 0.50, 1400, 2600, 0.008, False),
        (0.60, 0.36, 1700, 2900, 0.006, False),
        (0.68, 0.85, 900, 1700, 0.015, True),
        (0.72, 0.32, 1600, 2700, 0.006, False),
        (0.755, 0.30, 1800, 3000, 0.005, False),
        (0.88, 0.55, 1300, 2400, 0.009, False),
        (0.96, 0.42, 1600, 2800, 0.007, False),
        (1.04, 0.72, 1000, 1900, 0.013, True),
        (1.08, 0.30, 2000, 3200, 0.005, False),
        (1.20, 0.55, 1400, 2600, 0.008, False),
        (1.275, 0.45, 1800, 2900, 0.006, False),
        (1.34, 0.30, 1600, 2700, 0.006, False),
    ]
    for (t, g, flo, fhi, dec, thunk) in pattern:
        add_click(out, t, g * 0.55, rnd, f_lo=flo, f_hi=fhi, decay=dec, noise=0.65)
        if thunk:
            add_thud(out, t, g * 0.40, f_start=155.0, f_end=95.0, dur=0.055, decay=0.016)
    # brief stepper chatter rattles (4-pulse micro bursts)
    for t0, g in ((0.33, 0.26), (0.65, 0.30), (1.01, 0.26), (1.24, 0.22)):
        for k in range(4):
            add_click(out, t0 + k * 0.011, g * (1.0 - k * 0.14), rnd, f_lo=1200.0, f_hi=2200.0, decay=0.005, noise=0.5, dur=0.014)
    # end actuator release clunk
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

    # spool motor tone with harmonics + gentle wow/flutter
    add_tone(out, 0.0, dur, spool_f, lambda t: 0.26 * env(t) * sm(t / 0.03) * sm((dur - t) / 0.08),
             harm=((1.0, 1.0), (2.0, 0.45), (3.0, 0.22), (4.0, 0.10)),
             fm=11.0, fm_amp=2.2, fm_ratio=0.9)
    # band-limited whirr noise rising/falling with speed
    add_noise(out, 0.0, dur, lambda t: 0.34 * env(t) * sm(t / 0.025) * sm((dur - t) / 0.07), rnd,
              lpf=lambda t: 700.0 + 2900.0 * speed(t), hpf=lambda t: 240.0 + 500.0 * speed(t),
              am=lambda t: spool_f(t) * 0.55, am_depth=0.42)
    # airy tape hiss layer
    add_noise(out, 0.05, dur - 0.1, lambda t: 0.11 * speed(t + 0.05) * env_ar(t, dur - 0.1, 0.08, 0.15), rnd,
              lpf=6500.0, hpf=1500.0, am=lambda t: spool_f(t + 0.05) * 1.1, am_depth=0.35)
    # faint spool ticks (faster while rewinding, slower as it slows)
    t = 0.08
    while t < dur - 0.14:
        s = speed(t)
        if s > 0.08:
            add_click(out, t, 0.10 + 0.14 * s, rnd, f_lo=1600.0, f_hi=3400.0, decay=0.004, noise=0.45, dur=0.012)
        t += 1.0 / (14.0 + 26.0 * s)
    # head/guide clunk at start engage and end stop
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
    # old piezo/speaker: fundamental ~880 Hz slightly sagging, odd harmonics softened by low-pass
    add_tone(out, 0.0, dur, lambda t: 882.0 - 10.0 * (t / dur) + 1.5 * math.sin(TAU * 47.0 * t),
             lambda t: 0.62 * env_ar(t, dur, 0.004, 0.030),
             harm=((1.0, 1.0), (2.0, 0.10), (3.0, 0.26), (5.0, 0.10), (7.0, 0.035)))
    # soften edges slightly + small speaker click at start
    add_noise(out, 0.0, 0.005, 0.22, rnd, lpf=5500.0, hpf=1200.0)
    out = lowpass_list(out, 3600.0)
    return finish("boot_post_beep", out, peak_db=-4.0, fade_in_ms=2.0, fade_out_ms=5.0)


def lowpass_list(samples, fc):
    a = lp_a(fc)
    y = 0.0
    out = []
    for x in samples:
        y += a * (x - y)
        out.append(y)
    return out


def make_crt_degauss():
    """1.25 s: CRT degauss thump + descending wobble 'bwong' + static crackle."""
    dur = 1.25
    out = buf(dur)
    rnd = random.Random(707)
    # initial heavy thump / power surge
    add_thud(out, 0.012, 1.0, f_start=100.0, f_end=44.0, dur=0.24, decay=0.065)
    add_noise(out, 0.006, 0.035, 0.42, rnd, lpf=900.0, hpf=80.0)
    # descending wobbling coil tone (classic degauss bwong): pitch falls 142->86 + 2nd harmonic
    def wob_f(t):
        return 88.0 + 62.0 * math.exp(-t / 0.17) - 8.0 * sm(t / 1.2)

    wob_env = lambda t: (1.0 - math.exp(-t / 0.006)) * math.exp(-t / 0.34)
    add_tone(out, 0.015, 1.0, wob_f, lambda t: 0.60 * wob_env(t) * (1.0 + 0.18 * math.sin(TAU * 7.5 * t)),
             harm=((1.0, 1.0), (2.0, 0.42), (3.0, 0.16), (4.0, 0.06)),
             fm=5.2, fm_amp=7.5, fm_ratio=1.0)
    # secondary higher ring wobble
    add_tone(out, 0.03, 0.75, lambda t: 205.0 + 90.0 * math.exp(-t / 0.12), lambda t: 0.16 * math.exp(-t / 0.20) * (1 - math.exp(-t / 0.004)),
             harm=((1.0, 1.0), (2.02, 0.3)))
    # 50 Hz field hum riding the decay
    add_tone(out, 0.02, 0.9, 50.0, lambda t: 0.14 * math.exp(-t / 0.32), harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.2)))
    # static crackle bursts riding the degauss
    add_noise(out, 0.01, 0.24, lambda t: 0.30 * math.exp(-t / 0.07), rnd, lpf=6200.0, hpf=900.0)
    add_noise(out, 0.26, 0.30, lambda t: 0.11 * math.exp(-t / 0.12), rnd, lpf=5200.0, hpf=700.0)
    add_noise(out, 0.55, 0.45, lambda t: 0.035 * math.exp(-t / 0.22), rnd, lpf=4800.0, hpf=500.0)
    for tt, g in ((0.03, 0.26), (0.08, 0.20), (0.14, 0.18), (0.22, 0.12), (0.31, 0.10), (0.42, 0.07)):
        add_click(out, tt, g, rnd, f_lo=1800.0, f_hi=5200.0, decay=0.004, noise=0.8, dur=0.014)
    return finish("boot_crt_degauss", out, peak_db=-4.0, fade_in_ms=2.0, fade_out_ms=60.0)


def make_static_bed():
    """3.6 s: quiet CRT static / crackle / hum bed; fade-loopable."""
    dur = 3.6
    out = buf(dur)
    rnd = random.Random(808)

    def env(t):
        e = sm(t / 0.22) * sm((dur - t) / 0.22)
        return e * (0.86 + 0.09 * math.sin(TAU * 0.55 * t) + 0.05 * math.sin(TAU * 1.1 * t + 1.0))

    # low hum (50 + 100 + 150) and faint high CRT whistle
    for f, g in ((50.0, 0.20), (100.0, 0.075), (150.0, 0.032), (25.0, 0.06)):
        add_tone(out, 0.0, dur, f, (lambda gg: (lambda t: env(t) * gg))(g), phase=f * 0.011)
    add_tone(out, 0.0, dur, 9420.0, lambda t: env(t) * 0.012, fm=0.7, fm_amp=2.5, fm_ratio=1.0)
    # static hiss band with slow flutter + faint crackly upper band
    add_noise(out, 0.0, dur, lambda t: env(t) * 0.155, rnd, lpf=lambda t: 4200.0 + 700.0 * math.sin(TAU * 0.42 * t), hpf=420.0,
              am=lambda t: 3.1, am_depth=0.22)
    add_noise(out, 0.0, dur, lambda t: env(t) * 0.055, rnd, lpf=7400.0, hpf=2400.0)
    # sparse static crackles / pops
    t = 0.25
    while t < dur - 0.25:
        if rnd.random() < 0.68:
            g = rnd.uniform(0.08, 0.30)
            add_click(out, t, g, rnd, f_lo=rnd.uniform(1400.0, 2800.0), f_hi=rnd.uniform(3600.0, 6200.0),
                      decay=rnd.uniform(0.0025, 0.006), noise=0.9, dur=0.012)
        t += rnd.uniform(0.055, 0.16)
    # slow rolling crackle swell (tape-like flutter)
    add_noise(out, 0.4, 2.2, lambda t: 0.045 * env(0.4 + t) * (0.5 + 0.5 * math.sin(TAU * 1.6 * t)), rnd,
              lpf=3000.0, hpf=1100.0, am=6.3, am_depth=0.6)
    return finish("boot_static_bed", out, peak_db=-6.0, fade_in_ms=25.0, fade_out_ms=35.0)


def make_uplink_chirp():
    """0.95 s: old modem-like handshake chirps + data warble when Surface Command uplinks."""
    dur = 0.95
    out = buf(dur)
    rnd = random.Random(909)
    # 1) answer tone (warbled 2100 Hz-ish) at connect
    add_tone(out, 0.01, 0.15, lambda t: 2100.0 - 60.0 * sm(t / 0.14) + 25.0 * math.sin(TAU * 23.0 * t),
             lambda t: 0.34 * env_ar(t, 0.15, 0.008, 0.018),
             harm=((1.0, 1.0), (2.0, 0.12), (3.0, 0.05)))
    # 2) rising handshake chirp 950 -> 2450 Hz
    add_tone(out, 0.14, 0.13, lambda t: 950.0 + 1500.0 * sm(t / 0.13), lambda t: 0.32 * env_ar(t, 0.13, 0.005, 0.012),
             harm=((1.0, 1.0), (2.0, 0.18)))
    # 3) FSK warble alternating two tones at a baud-like rate (phase-continuous)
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

    add_fsk(0.25, 0.20, 2200.0, 1300.0, 58.0, 0.26, 911)
    # 4) falling chirp transition
    add_tone(out, 0.44, 0.11, lambda t: 2400.0 - 1250.0 * sm(t / 0.11), lambda t: 0.27 * env_ar(t, 0.11, 0.004, 0.012),
             harm=((1.0, 1.0), (2.0, 0.15)))
    # 5) low-speed data warble (1070/1270 Hz)
    add_fsk(0.545, 0.21, 1270.0, 1070.0, 44.0, 0.24, 913)
    # 6) quick acknowledgement chirp + tiny relay click/tail
    add_tone(out, 0.755, 0.10, lambda t: 1250.0 + 900.0 * sm(t / 0.09), lambda t: 0.26 * env_ar(t, 0.10, 0.004, 0.03),
             harm=((1.0, 1.0), (2.0, 0.16)))
    add_click(out, 0.012, 0.16, rnd, f_lo=1300.0, f_hi=2600.0, decay=0.008, noise=0.55)
    add_click(out, 0.86, 0.14, rnd, f_lo=1200.0, f_hi=2300.0, decay=0.008, noise=0.4)
    # faint carrier hiss / old-line noise under the chirps
    add_noise(out, 0.0, 0.90, lambda t: 0.035 * env_ar(t, 0.90, 0.02, 0.06), rnd, lpf=4500.0, hpf=500.0)
    # old telephone-line band-limiting + slight soft saturation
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
    # gear-tooth whine (upper harmonic amplitude-modulated by tooth rate)
    add_tone(out, t0, dur, lambda t: f_fn(t) * gear_harm, lambda t: gain * 0.10 * env(t),
             fm=lambda t: f_fn(t) * tooth_f, fm_amp=1.0, fm_ratio=1.0)
    # gearbox / motor noise AM'd by gear rotation
    add_noise(out, t0, dur, lambda t: gain * 0.48 * env(t), rnd,
              lpf=lambda t: min(5200.0, 500.0 + f_fn(t) * 7.0), hpf=lambda t: max(60.0, 120.0 + f_fn(t) * 0.6),
              am=lambda t: max(4.0, f_fn(t) / 9.0), am_depth=0.46)


def make_servo_stand():
    """3.2 s: robot stand-up - two servo whines, gear whirr, hydraulic hiss, two metallic joint clunks."""
    dur = 3.2
    out = buf(dur)
    rnd = random.Random(1010)

    def clunk(t, gain, heavy=True):
        # metallic joint clunk: low thud + bright ring partials + rattle tick
        add_thud(out, t, gain * 0.95, f_start=118.0 if heavy else 105.0, f_end=52.0, dur=0.20, decay=0.050)
        add_click(out, t + 0.002, gain * 0.55, rnd, f_lo=1050.0, f_hi=1900.0, decay=0.022, noise=0.55, dur=0.09)
        add_click(out, t + 0.004, gain * 0.25, rnd, f_lo=2600.0, f_hi=4200.0, decay=0.030, noise=0.3, dur=0.09)
        add_tone(out, t, 0.28, lambda tt: 560.0 + 60.0 * math.exp(-tt / 0.03),
                 lambda tt: gain * 0.15 * math.exp(-tt / 0.075) * (1 - math.exp(-tt / 0.002)),
                 harm=((1.0, 1.0), (1.58, 0.5), (2.71, 0.25)))
        # small secondary rattle
        add_click(out, t + 0.048, gain * 0.14, rnd, f_lo=1700.0, f_hi=3200.0, decay=0.008, noise=0.5, dur=0.03)

    # 1) first metallic lock/joint clunk as the unit unlocks from crouch
    clunk(0.04, 0.90, True)
    # 2) primary hip/knee servo rising whine (0.16 -> 1.80 s): pitch climbs then strains/levels
    servo_whine(out, 0.16, 1.66,
                lambda t: (150.0 + 190.0 * sm(t / 0.95) - 42.0 * sm((t - 1.12) / 0.5)) * (1.0 + 0.012 * math.sin(TAU * 9.0 * t)),
                0.52, rnd, gear_harm=9.0, tooth_f=15.0, buzz=0.06)
    # 3) secondary torso/arm stabiliser servo (1.05 -> 2.45 s), higher pitch, slightly quieter
    servo_whine(out, 1.05, 1.42,
                lambda t: 235.0 + 175.0 * sm(t / 0.62) - 150.0 * sm((t - 0.72) / 0.58),
                0.27, rnd, gear_harm=12.0, tooth_f=12.0, buzz=0.04)
    # 4) hydraulic pressure release hiss around the midpoint
    add_noise(out, 1.38, 0.72, lambda t: 0.36 * sm(t / 0.035) * math.exp(-t / 0.24) * (1.0 + 0.10 * math.sin(TAU * 31.0 * t)),
              rnd, lpf=lambda t: 5200.0 - 1900.0 * sm(t / 0.5), hpf=1700.0)
    add_tone(out, 1.40, 0.25, lambda t: 820.0 - 260.0 * sm(t / 0.22), lambda t: 0.055 * sm(t / 0.02) * sm((0.25 - t) / 0.12))
    # 5) second heavier joint clunk as the robot locks upright
    clunk(2.02, 0.84, True)
    # 6) final small settle servo + gyro/level trim chirp (2.22 -> 2.95 s)
    servo_whine(out, 2.24, 0.72,
                lambda t: 275.0 - 85.0 * sm(t / 0.55) + 12.0 * sm((t - 0.3) / 0.3),
                0.20, rnd, gear_harm=10.0, tooth_f=10.0)
    add_tone(out, 2.60, 0.16, lambda t: 1320.0 + 160.0 * sm(t / 0.10), lambda t: 0.07 * env_ar(t, 0.16, 0.008, 0.03), harm=((1.0, 1.0), (2.0, 0.2)))
    # 7) lock relay tick + quiet idling hum tail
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


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    total = 0
    print("[build_audio] output:", OUT_DIR)
    for name, fn in SOUNDS:
        ints = fn()
        path = write_wav(name, ints)
        dur = len(ints) / float(SR)
        pk, rms = stats(ints)
        size = os.path.getsize(path)
        total += size
        print(f"[build_audio] {name}.wav  {dur:5.3f}s  {size/1024:6.1f} KB  peak {pk:5.2f} dBFS  rms {rms:6.2f} dBFS")
        if pk > -0.9:
            raise RuntimeError("peak too hot: " + name)
    print(f"[build_audio] DONE {len(SOUNDS)} files, {total/1024:.1f} KB total")


if __name__ == "__main__":
    main()
