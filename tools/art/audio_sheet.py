#!/usr/bin/env python3
"""Echo Descent - waveform contact sheet for the 133-sound pack (stdlib only PNG writer).

Renders every WAV in the registry as a small oscilloscope tile (row-major in registry order),
colour-coded by category, with a white corner tick on loop-safe ids. Written to
`assets/previews/preview_sound_pack.png` (1600 x 1086, 12 x 12 tile grid) by `build_audio.py`.
"""
import array
import os
import struct
import sys
import wave
import zlib

COLS = 12
ROWS = 12
CELL_W = 124
CELL_H = 76
GAP_X = 6
GAP_Y = 10
MARGIN_X = 23
MARGIN_TOP = 22
MARGIN_BOTTOM = 42
W = MARGIN_X * 2 + COLS * CELL_W + (COLS - 1) * GAP_X      # 1600
H = MARGIN_TOP + ROWS * CELL_H + (ROWS - 1) * GAP_Y + MARGIN_BOTTOM   # 1086

COLORS = {
    "boot": (232, 156, 66),
    "footsteps": (122, 166, 210),
    "player": (226, 124, 72),
    "items": (186, 204, 96),
    "radio": (92, 196, 176),
    "world": (164, 178, 190),
    "monsters": (222, 84, 74),
    "ui": (112, 214, 226),
    "ambience": (116, 176, 118),
    "music": (176, 124, 216),
}
BG = (8, 12, 11)
TILE_BG = (19, 26, 24)
TILE_EDGE = (34, 44, 41)
LOOP_BG = (24, 34, 31)


def _category(sid):
    if sid.startswith("boot_"):
        return "boot"
    if sid.startswith("footstep_"):
        return "footsteps"
    if sid.startswith("player_") or sid.startswith("robot_"):
        return "player"
    if sid.startswith("item_") or sid.startswith("chest_lamp_") or sid in ("battery_pack_use", "stun_swing", "stun_zap", "motion_sensor_arm", "motion_sensor_ping"):
        return "items"
    if sid.startswith("walkie_") or sid.startswith("radio_"):
        return "radio"
    if sid.startswith("ui_"):
        return "ui"
    if sid.startswith(("mimic_", "listener_", "watcher_", "lurker_", "gloam_")):
        return "monsters"
    if sid in ("amb_chase_tension_loop", "amb_airlock_relief_loop"):
        return "music"
    if sid.startswith("amb_") or sid in ("ghost_whisper_bed", "gas_hiss_loop"):
        return "ambience"
    return "world"


def _png_bytes(pix, w, h):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        row = pix[y]
        for x in range(w):
            r, g, b = row[x]
            raw.append(r)
            raw.append(g)
            raw.append(b)

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b""))


def build_sheet(out_dir, ids, loops, path):
    pix = [[BG] * W for _ in range(H)]
    missing = []
    for idx, sid in enumerate(ids):
        fp = os.path.join(out_dir, sid + ".wav")
        if not os.path.exists(fp):
            missing.append(sid)
            continue
        w = wave.open(fp, "rb")
        n = w.getnframes()
        raw = w.readframes(n)
        w.close()
        a = array.array("h")
        a.frombytes(raw)
        if sys.byteorder == "big":
            a.byteswap()
        col = COLORS.get(_category(sid), (200, 200, 200))
        is_loop = sid in loops
        cx0 = MARGIN_X + (idx % COLS) * (CELL_W + GAP_X)
        cy0 = MARGIN_TOP + (idx // COLS) * (CELL_H + GAP_Y)
        # tile background + 1px edge + 4px category strip at the bottom
        for y in range(CELL_H):
            row = pix[cy0 + y]
            for x in range(CELL_W):
                c = TILE_BG if not is_loop else LOOP_BG
                if (x == 0 or x == CELL_W - 1 or y == 0 or y == CELL_H - 1):
                    c = TILE_EDGE
                row[cx0 + x] = c
        for x in range(4, CELL_W - 4):
            pix[cy0 + CELL_H - 4][cx0 + x] = col
        if is_loop:
            for y in range(4, 9):
                for x in range(CELL_W - 14, CELL_W - 9):
                    pix[cy0 + y][cx0 + x] = (230, 236, 232)
        # waveform columns: min/max per bucket, peak-normalised per tile
        pw = CELL_W - 12
        px0 = cx0 + 6
        mid = cy0 + (CELL_H - 6) // 2 + 1
        half = (CELL_H - 18) // 2
        peak = max(1, max(abs(v) for v in a)) if n > 0 else 1
        for x in range(pw):
            s0 = int(x * n / pw)
            s1 = max(s0 + 1, int((x + 1) * n / pw))
            seg = a[s0:min(s1, n)]
            if not seg:
                continue
            lo = min(seg) / float(peak)
            hi = max(seg) / float(peak)
            y_hi = mid - int(round(hi * half))
            y_lo = mid - int(round(lo * half))
            if y_lo - y_hi < 1:
                y_lo = y_hi + 1
            for y in range(max(cy0 + 2, y_hi), min(cy0 + CELL_H - 6, y_lo + 1)):
                pix[y][px0 + x] = col
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as fh:
        fh.write(_png_bytes(pix, W, H))
    return len(missing)


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    sys.path.insert(0, here)
    import audio_boot, audio_sfx, audio_ambience
    from build_audio import LOOP_SAFE_IDS, SOUND_IDS, OUT_DIR, REPO
    miss = build_sheet(OUT_DIR, SOUND_IDS, LOOP_SAFE_IDS, os.path.join(REPO, "assets", "previews", "preview_sound_pack.png"))
    print("missing:", miss)
