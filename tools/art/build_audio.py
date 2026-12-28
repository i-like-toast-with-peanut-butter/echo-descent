#!/usr/bin/env python3
"""Echo Descent - complete original sound pack generator (Milestone 6.5 Phase B).

Synthesizes EVERY sound in the pack as 16 kHz mono 16-bit PCM WAV into `assets/audio/` using only
the Python standard library (math / random / array / wave). No samples, no downloads, no numpy.

Usage:
    python tools/art/build_audio.py                # rebuild all WAVs + print the level report
    python tools/art/build_audio.py -- list        # same (prints the full id table)
    blender -b --factory-startup -P tools/art/build_audio.py
    python tools/art/build_audio.py -- footstep_   # optional substring filter (debug / partial rebuild)

Sources (all in tools/art/):
    audio_dsp.py        shared stdlib DSP helpers + finish() / finish_loop()
    audio_boot.py       the 10 boot/intro ids (unchanged ids)
    audio_sfx.py        footsteps, player, items, radio, world/traps, monsters, UI
    audio_ambience.py   ambience beds, music tension/relief loops, environmental one-shots
    audio_sheet.py      optional waveform contact sheet -> assets/previews/preview_sound_pack.png
    build_audio.py      this orchestrator: registry, WAV writer, orphan pruning, level report

Pack contract (mirrored by scripts/art/audio_library.gd::SOUND_IDS / LOOP_SAFE_IDS):
    133 ids = 10 boot + 20 footsteps + 6 player + 12 items + 7 radio + 23 world + 31 monsters
              (Mimic 5, Tympanum 9, Watcher 5, Lurker 6, Gloam 6) + 8 UI + 14 ambience + 2 music.
    Footsteps (20): walk / metal / sprint / crouch / water x 4 variants - tight mechanical robot
    boot contacts (crisp taps, short plate rings, restrained low body, no booms) normalised to
    about -5..-4 dBFS peak.
    15 loop-safe ids: boot_psu_hum, boot_static_bed, player_servo_loop, radio_static_loop,
    elevator_motor_loop, tripwire_hum_loop, gas_hiss_loop, ghost_whisper_bed and 7 amb_*_loop ids.

All files: 16 kHz mono PCM16, DC-free, peak <= -1 dBFS (targets -6 .. -2.4 dBFS), audible RMS
(floor -24 .. -26 dBFS), short raised-cosine edge fades; loops additionally crossfade a tail into
the head (`finish_loop`) so the last sample flows into the first.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import audio_ambience  # noqa: E402
import audio_boot  # noqa: E402
import audio_dsp  # noqa: E402
import audio_sfx  # noqa: E402
import audio_sheet  # noqa: E402
from audio_dsp import SR, stats, write_wav  # noqa: E402

REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(REPO, "assets", "audio")

# Registry order = boot sequence, then gameplay families, then beds. Every generator returns an
# int16 array from finish()/finish_loop().
SOUNDS = list(audio_boot.SOUNDS) + list(audio_sfx.SOUNDS) + list(audio_ambience.SOUNDS)
SOUND_IDS = [name for name, _fn in SOUNDS]

# Loop-safe ids (must match ArtAudio.LOOP_SAFE_IDS).
LOOP_SAFE_IDS = {
    "boot_psu_hum", "boot_static_bed", "player_servo_loop", "radio_static_loop",
    "elevator_motor_loop", "tripwire_hum_loop", "gas_hiss_loop", "ghost_whisper_bed",
    "amb_hub_hum_loop", "amb_corridor_loop", "amb_hero_drone_loop", "amb_airlock_hum_loop",
    "amb_chase_tension_loop", "amb_airlock_relief_loop", "amb_electrical_buzz_loop",
}


def _cli_args():
    """User args after `--`; plain `python build_audio.py [filters]`; none for Blender `-P` runs."""
    argv = list(sys.argv)
    if "--" in argv:
        return argv[argv.index("--") + 1:]
    exe = os.path.basename(argv[0]).lower() if argv else ""
    if "blender" in exe:
        return []
    return argv[1:]


def main():
    args = _cli_args()
    filt = [a for a in args if not a.startswith("-")]
    os.makedirs(OUT_DIR, exist_ok=True)
    if len(set(SOUND_IDS)) != len(SOUND_IDS):
        raise RuntimeError("duplicate sound ids in registry")
    print("[build_audio] output:", OUT_DIR)
    total = 0
    total_dur = 0.0
    built = 0
    peak_max = -99.0
    for name, fn in SOUNDS:
        if filt and not any(f in name for f in filt):
            continue
        ints = fn()
        path = write_wav(OUT_DIR, name, ints)
        dur = len(ints) / float(SR)
        pk, rms = stats(ints)
        size = os.path.getsize(path)
        total += size
        total_dur += dur
        peak_max = max(peak_max, pk)
        built += 1
        tag = "loop" if name in LOOP_SAFE_IDS else "shot"
        print(f"[build_audio] {name:28s} {tag} {dur:5.2f}s {size/1024:6.1f} KB  peak {pk:5.2f} dBFS  rms {rms:6.2f} dBFS")
        if pk > -1.0:
            raise RuntimeError("peak too hot (%.2f dBFS): %s" % (pk, name))
        if rms < -30.0 or rms > -3.5:
            raise RuntimeError("rms out of range (%.2f dBFS): %s" % (rms, name))
        if len(ints) < int(0.05 * SR):
            raise RuntimeError("asset too short: %s" % name)
    if built == 0:
        raise RuntimeError("no sounds matched filter: %s" % ", ".join(filt))
    # loop-flag consistency: every *_loop id (and ghost_whisper_bed) must be in LOOP_SAFE_IDS
    for name in SOUND_IDS:
        want_loop = name.endswith("_loop") or name in ("boot_psu_hum", "boot_static_bed", "ghost_whisper_bed")
        if want_loop != (name in LOOP_SAFE_IDS):
            raise RuntimeError("loop-safe mismatch for " + name)
    # prune orphan WAVs (files in assets/audio without a registry id)
    orphans = []
    for fn in sorted(os.listdir(OUT_DIR)):
        if fn.lower().endswith(".wav") and fn[:-4] not in SOUND_IDS:
            os.remove(os.path.join(OUT_DIR, fn))
            orphans.append(fn)
    if orphans:
        print("[build_audio] pruned orphan WAVs:", ", ".join(orphans))
    if not filt:
        sheet_path = os.path.join(REPO, "assets", "previews", "preview_sound_pack.png")
        miss = audio_sheet.build_sheet(OUT_DIR, SOUND_IDS, LOOP_SAFE_IDS, sheet_path)
        print(f"[build_audio] waveform sheet -> assets/previews/preview_sound_pack.png ({'all %d ids' % len(SOUND_IDS) if miss == 0 else '%d missing' % miss})")
    print(f"[build_audio] DONE {built} files, {len(SOUND_IDS)} ids, {len(LOOP_SAFE_IDS)} loop-safe, "
          f"{total/1024:.1f} KB, {total_dur:.1f}s audio, hottest peak {peak_max:.2f} dBFS")


if __name__ == "__main__":
    main()
