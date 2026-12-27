#!/usr/bin/env python3
"""Echo Descent - stdlib-only audio DSP helpers (Milestone 6.5 Phase B sound pack).

Mono 16 kHz 16-bit PCM pipeline shared by `audio_boot.py`, `audio_sfx.py`, `audio_ambience.py`
and driven by `build_audio.py`. Pure Python standard library (math / random / array / wave) so it
runs with system Python 3.8+ as well as Blender's bundled Python - no numpy, no samples/downloads.
"""
import array
import math
import wave
import sys

SR = 16000
TAU = math.tau


# ---------------------------------------------------------------------------
# Envelopes / filters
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


def bell(t, dur, peak_at=0.45):
    """Smooth swell envelope peaking at peak_at * dur."""
    u = t / max(dur, 1e-6)
    if u <= 0.0 or u >= 1.0:
        return 0.0
    pa = max(0.05, min(0.95, peak_at))
    if u < pa:
        return sm(u / pa)
    return sm((1.0 - u) / (1.0 - pa))


def lp_a(fc):
    """One-pole low-pass coefficient for cutoff fc (Hz) at SR."""
    return 1.0 - math.exp(-TAU * max(10.0, min(fc, SR * 0.45)) / SR)


def buf(dur):
    return [0.0] * int(round(dur * SR))


def db(x):
    return 10.0 ** (x / 20.0)


# ---------------------------------------------------------------------------
# Layer primitives (all add into `out`)
# ---------------------------------------------------------------------------

def add_tone(out, t0, dur, freq, amp, phase=0.0, harm=((1.0, 1.0),), fm=None, fm_amp=0.0, fm_ratio=1.0):
    """Phase-integrated sine / harmonic stack; freq, amp, fm may be constants or callables of local t."""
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
    """Filtered noise burst. lpf/hpf/am/amp: float or callable(local t)."""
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
    """Short metallic click: damped inharmonic sine cluster + high-passed noise tick."""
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


def add_thud(out, t, amp, f_start=88.0, f_end=46.0, dur=0.16, decay=0.045, drive=0.0):
    """Low damped body thump with pitch drop (optional soft saturation for heaviness)."""
    n0 = int(round(t * SR))
    n = int(round(dur * SR))
    ph = 0.0
    for k in range(n):
        i = n0 + k
        if i < 0 or i >= len(out):
            continue
        tt = k / SR
        f = f_end + (f_start - f_end) * math.exp(-tt / max(0.03, decay * 0.6))
        ph += TAU * f / SR
        e = (1.0 - math.exp(-tt / 0.0025)) * math.exp(-tt / max(decay, 1e-4))
        s = math.sin(ph)
        if drive > 0.0:
            s = math.tanh(s * (1.0 + drive)) / (1.0 + drive * 0.35)
        out[i] += amp * e * s


def add_ring(out, t, amp, partials, decay=0.18, spread=0.35, rnd=None, max_len=1.4):
    """Metallic inharmonic ring: partials = [(freq, gain), ...] each decaying at its own rate."""
    for k, (f, g) in enumerate(partials):
        ph = rnd.uniform(0.0, TAU) if rnd is not None else 0.0
        d = max(0.01, decay * (1.0 + spread * (k % 3) * 0.5))
        ln = min(max_len, d * 5.0)
        add_tone(out, t, ln, f, lambda tt, gg=g, dd=d: gg * math.exp(-tt / dd) * (1.0 - math.exp(-tt / 0.0015)), phase=ph)


def add_hiss(out, t0, dur, amp, rnd, lpf=4200.0, hpf=600.0, atk=0.01, decay=None, rel=0.05):
    """Convenience hiss / steam burst."""
    if decay is None:
        add_noise(out, t0, dur, lambda t: amp * sm(t / max(atk, 1e-5)) * sm((dur - t) / max(rel, 1e-5)), rnd, lpf=lpf, hpf=hpf)
    else:
        add_noise(out, t0, dur, lambda t: amp * sm(t / max(atk, 1e-5)) * math.exp(-t / decay), rnd, lpf=lpf, hpf=hpf)


def add_sweep(out, t0, dur, f0, f1, amp, harm=((1.0, 1.0),), atk=None, rel=None, exp=True, fm=None, fm_amp=0.0):
    """Gliding tone f0 -> f1 (exponential or linear) with attack/release envelope."""
    atk = min(0.01, dur * 0.12) if atk is None else atk
    rel = min(0.04, dur * 0.35) if rel is None else rel

    def fq(t):
        u = t / max(dur, 1e-6)
        return f0 * ((f1 / f0) ** u) if exp else f0 + (f1 - f0) * u

    add_tone(out, t0, dur, fq, lambda t: amp * env_ar(t, dur, atk, rel), harm=harm, fm=fm, fm_amp=fm_amp)


def add_whoosh(out, t0, dur, amp, rnd, f_start=600.0, f_peak=2400.0, f_end=500.0, hpf=250.0, peak_at=0.45):
    """Air-sweep whoosh: band noise whose low-pass cutoff rises to a peak then falls, bell amplitude."""
    pa = max(0.08, min(0.92, peak_at))

    def cutoff(t):
        u = t / max(dur, 1e-6)
        if u < pa:
            return f_start + (f_peak - f_start) * sm(u / pa)
        return f_peak + (f_end - f_peak) * sm((u - pa) / (1.0 - pa))

    add_noise(out, t0, dur, lambda t: amp * bell(t, dur, pa), rnd, lpf=cutoff, hpf=hpf)


def add_buzz(out, t0, dur, freq, amp, harm_count=9, odd_only=True, atk=0.006, rel=0.03):
    """Harsh square-ish buzz (odd harmonics 1/n by default) for alarms, relays, electric stutters."""
    harm = []
    for n in range(1, harm_count + 1):
        if odd_only and (n % 2 == 0):
            continue
        harm.append((float(n), 1.0 / n))
    add_tone(out, t0, dur, freq, lambda t: amp * env_ar(t, dur, atk, rel), harm=tuple(harm))


def add_growl(out, t0, dur, f0, f1, amp, rnd, rough=26.0, lpf=900.0, attack=0.04, release=0.12,
              harm=((1.0, 1.0), (2.0, 0.5), (3.0, 0.33), (4.0, 0.2), (5.0, 0.12)), noise_amt=0.45):
    """Rough voiced growl: saw-ish tone gliding f0 -> f1 with flutter AM + low-passed breath noise."""
    def fq(t):
        u = t / max(dur, 1e-6)
        return f0 + (f1 - f0) * u

    def env(t):
        return sm(t / max(attack, 1e-4)) * sm((dur - t) / max(release, 1e-4))

    add_tone(out, t0, dur, fq,
             lambda t: amp * env(t) * (0.72 + 0.28 * math.sin(TAU * rough * t + 0.4 * math.sin(TAU * 3.1 * t))),
             harm=harm, fm=lambda t: rough, fm_amp=1.3, fm_ratio=0.5)
    if noise_amt > 0.0:
        add_noise(out, t0, dur, lambda t: amp * noise_amt * env(t) * (0.6 + 0.4 * math.sin(TAU * rough * t)),
                  rnd, lpf=lpf, hpf=110.0)


def add_chitter(out, t0, dur, amp, rnd, rate=28.0, f_lo=1800.0, f_hi=4200.0, rise=0.0, accent=0.0, decay=0.006, noise=0.55):
    """Granular click train (insect / chitin chitter). rise = fractional rate increase over the burst."""
    t = 0.0
    while t < dur:
        u = min(1.0, t / max(dur, 1e-6))
        g = amp * (1.0 - 0.45 * u)
        if accent > 0.0:
            g *= (1.0 - accent + accent * (1.0 if rnd.random() < 0.28 else 0.35))
        add_click(out, t0 + t, g, rnd, f_lo=f_lo, f_hi=f_hi, decay=decay, noise=noise, dur=decay * 4.0)
        t += (1.0 / rate) * rnd.uniform(0.72, 1.3) * max(0.25, 1.0 - rise * u)


def add_wet_rip(out, t0, dur, amp, rnd, bursts=5, f_hi=3200.0):
    """Wet tearing / ripping: irregular band-noise bursts with sharp attack and short decays + sticky ticks."""
    span = dur * 0.82
    for b in range(bursts):
        tt = t0 + span * (b / max(1.0, bursts - 1.0)) + rnd.uniform(-0.015, 0.015)
        ln = rnd.uniform(0.05, 0.11)
        g = amp * rnd.uniform(0.55, 1.0) * (1.0 - 0.35 * b / max(1.0, bursts - 1.0))
        fc = rnd.uniform(f_hi * 0.45, f_hi)
        add_noise(out, tt, ln, lambda t, gg=g, ll=ln: gg * sm(t / 0.003) * math.exp(-t / (ll * 0.45)),
                  rnd, lpf=fc, hpf=rnd.uniform(260.0, 620.0), am=rnd.uniform(70.0, 130.0), am_depth=0.55)
        add_click(out, tt + 0.004, g * 0.35, rnd, f_lo=420.0, f_hi=1300.0, decay=0.006, noise=0.7, dur=0.03)


# ---------------------------------------------------------------------------
# Finishing (DC removal, normalisation, fades, loop crossfade)
# ---------------------------------------------------------------------------

def _to_int16(samples):
    ints = array.array("h")
    for s in samples:
        v = int(round(max(-0.999, min(0.999, s)) * 32767.0))
        if v > 32767:
            v = 32767
        elif v < -32768:
            v = -32768
        ints.append(v)
    return ints


def _dc_block(samples):
    n = len(samples)
    mean = sum(samples) / n
    samples = [s - mean for s in samples]
    a = lp_a(18.0)
    lp = 0.0
    for i in range(n):
        x = samples[i]
        lp += a * (x - lp)
        samples[i] = x - lp
    return samples


def _normalise(samples, peak_db, rms_floor_db, peak_cap_db=-1.6):
    """Peak-normalise to peak_db; if RMS is below rms_floor_db, lift gain (capped at peak_cap_db)."""
    peak = max(abs(s) for s in samples)
    if peak < 1e-9:
        raise RuntimeError("silent asset")
    g = db(peak_db) / peak
    n = len(samples)
    rms = math.sqrt(sum(s * s for s in samples) / n) * g
    floor = db(rms_floor_db)
    if rms < floor:
        cap = db(peak_cap_db) / (peak * g)
        g *= min(floor / max(rms, 1e-9), cap)
    return [s * g for s in samples]


def _fade_edges(samples, fade_in_ms, fade_out_ms):
    n = len(samples)
    fi = max(1, int(round(fade_in_ms * 0.001 * SR)))
    fo = max(1, int(round(fade_out_ms * 0.001 * SR)))
    for i in range(min(fi, n)):
        samples[i] *= 0.5 - 0.5 * math.cos(math.pi * i / fi)
    for i in range(min(fo, n)):
        samples[n - 1 - i] *= 0.5 - 0.5 * math.cos(math.pi * i / fo)
    return samples


def finish(name, samples, peak_db=-3.0, fade_in_ms=2.0, fade_out_ms=6.0, rms_floor_db=-24.0):
    """One-shot: DC-free, peak-normalised (<= -1.6 dBFS), RMS floor, short raised-cosine edge fades."""
    samples = _dc_block(samples)
    samples = _normalise(samples, peak_db, rms_floor_db)
    samples = _fade_edges(samples, fade_in_ms, fade_out_ms)
    return _to_int16(samples)


def finish_loop(name, samples, loop_sec, peak_db=-4.0, rms_floor_db=-24.0, xfade_ms=80.0, edge_ms=2.0):
    """Seamless loop: `samples` holds `loop_sec` + an extra tail (>= xfade) of continuous stream.

    The extra tail is equal-power crossfaded into the head, so the last sample flows into the first
    (periodic content stays periodic, noise stays continuous). A 2 ms edge taper keeps the very
    first/last samples near zero for a click-free start/stop as well.
    """
    L = int(round(loop_sec * SR))
    if len(samples) < L + 8:
        raise RuntimeError("finish_loop needs extra tail samples: " + name)
    X = min(len(samples) - L, int(round(xfade_ms * 0.001 * SR)))
    out = list(samples[:L])
    for i in range(X):
        a = 0.5 - 0.5 * math.cos(math.pi * i / max(1, X - 1))
        # i = 0 -> pure future tail sample (continues from the loop end); i = X-1 -> pure head sample
        out[i] = samples[i] * a + samples[L + i] * (1.0 - a)
    out = _dc_block(out)
    out = _normalise(out, peak_db, rms_floor_db)
    out = _fade_edges(out, edge_ms, edge_ms)
    return _to_int16(out)


def stats(ints):
    n = len(ints)
    peak = max(abs(v) for v in ints) / 32768.0
    rms = math.sqrt(sum((v / 32768.0) ** 2 for v in ints) / n)
    pk_db = 20.0 * math.log10(max(peak, 1e-9))
    rms_db = 20.0 * math.log10(max(rms, 1e-9))
    return pk_db, rms_db


def write_wav(out_dir, name, ints):
    import os
    path = os.path.join(out_dir, name + ".wav")
    arr = array.array("h", ints)
    if sys.byteorder == "big":
        arr.byteswap()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(arr.tobytes())
    return path
