"""Generate compact, seamlessly tileable bunker PBR-ish textures (no external assets).

Run:  blender -b --factory-startup -P tools/art/build_textures.py
Outputs (assets/textures/):
  tex_concrete_moss.png   512  grey board-formed concrete with damp patches, cracks, moss & lichen
  tex_steel_rust.png      512  weathered riveted-steel albedo with brushed grain, scratches, rust blooms & drips
  tex_wet_floor.png       512  dark grimy concrete floor with wet puddles, mossy seams (albedo)
  tex_wet_floor_orm.png   512  ORM for the wet floor (R=AO, G=roughness, B=metallic)
  tex_hazard_faded.png    256  chipped / faded ochre-black hazard stripes

Uses numpy only (bundled with Blender's Python) + a tiny built-in PNG encoder.
"""
import os
import struct
import zlib

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(os.path.join(HERE, "..", "..", "assets", "textures"))
os.makedirs(OUT, exist_ok=True)


def save_png(path, arr):
    a = np.clip(arr, 0.0, 1.0)
    if a.ndim == 2:
        a = np.stack([a, a, a], axis=-1)
    h, w, c = a.shape
    b = (a * 255.0 + 0.5).astype(np.uint8)
    raw = b"".join(b"\x00" + b[y].tobytes() for y in range(h))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)

    hdr = struct.pack(">IIBBBBB", w, h, 8, 2 if c == 3 else 6, 0, 0, 0)
    with open(path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", hdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    return os.path.getsize(path)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    return a * (1.0 - t) + b * t


def mixc(col_a, col_b, mask):
    """col_a/col_b: tuples or arrays (...,3); mask: 2D array."""
    a = np.asarray(col_a, dtype=np.float32)
    b = np.asarray(col_b, dtype=np.float32)
    return a + (b - a) * mask[..., None]


def tile_noise(res, cx, cy, rng):
    """Tileable smooth value noise by bilinear+smoothstep interpolation of a cyclic lattice."""
    lat = rng.random((max(1, int(cy)), max(1, int(cx)))).astype(np.float32)
    ys = np.linspace(0.0, lat.shape[0], res, endpoint=False)
    xs = np.linspace(0.0, lat.shape[1], res, endpoint=False)
    xi = np.floor(xs).astype(int)
    yi = np.floor(ys).astype(int)
    fx = xs - xi
    fy = ys - yi
    fx = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
    fy = fy * fy * fy * (fy * (fy * 6.0 - 15.0) + 10.0)
    x0, x1 = xi % lat.shape[1], (xi + 1) % lat.shape[1]
    y0, y1 = yi % lat.shape[0], (yi + 1) % lat.shape[0]
    v00 = lat[np.ix_(y0, x0)]
    v10 = lat[np.ix_(y0, x1)]
    v01 = lat[np.ix_(y1, x0)]
    v11 = lat[np.ix_(y1, x1)]
    fxr = fx[None, :]
    fyr = fy[:, None]
    return (v00 * (1.0 - fxr) + v10 * fxr) * (1.0 - fyr) + (v01 * (1.0 - fxr) + v11 * fxr) * fyr


def fbm(res, cx, cy, rng, octaves=4, gain=0.5):
    out = np.zeros((res, res), dtype=np.float32)
    amp = 1.0
    total = 0.0
    for o in range(octaves):
        out += amp * tile_noise(res, cx * (2 ** o), cy * (2 ** o), rng)
        total += amp
        amp *= gain
    out /= total
    # normalise to roughly 0..1
    lo, hi = float(out.min()), float(out.max())
    return (out - lo) / max(1e-6, hi - lo)


def grain(res, rng, amount=0.03):
    return (rng.random((res, res)).astype(np.float32) - 0.5) * 2.0 * amount


# ---------------------------------------------------------------------------
def concrete_moss(res=512, seed=7):
    rng = np.random.default_rng(seed)
    low = fbm(res, 3, 3, rng, 4)
    mid = fbm(res, 8, 8, rng, 4)
    fine = fbm(res, 48, 48, rng, 2)
    col = mixc((0.255, 0.25, 0.225), (0.355, 0.345, 0.31), smoothstep(0.25, 0.8, low))
    col = col * (0.86 + 0.26 * mid[..., None])
    # vertical damp/water streaks (stretched noise)
    streak = tile_noise(res, 26, 2, rng) * 0.6 + tile_noise(res, 52, 2, rng) * 0.4
    damp_m = smoothstep(0.58, 0.8, streak) * (0.45 + 0.55 * low)
    damp = np.array((0.115, 0.125, 0.115), dtype=np.float32)
    col = col * (1.0 - damp_m[..., None] * 0.72) + damp * (damp_m[..., None] * 0.72)
    # cracks (ridged high-freq noise gated by low mask)
    ridge = np.abs(2.0 * tile_noise(res, 7, 7, rng) - 1.0) * 0.55 + np.abs(2.0 * tile_noise(res, 16, 16, rng) - 1.0) * 0.45
    crack = smoothstep(0.085, 0.0, ridge) * smoothstep(0.42, 0.68, low)
    col *= (1.0 - 0.62 * crack[..., None])
    # moss & lichen bloom patches
    moss_src = fbm(res, 5, 5, rng, 4) * 0.72 + mid * 0.28
    moss_m = smoothstep(0.50, 0.72, moss_src)
    moss_m = np.clip(moss_m + 0.35 * smoothstep(0.62, 0.85, streak) * moss_m, 0.0, 1.0)
    moss_dark = np.array((0.075, 0.105, 0.045), dtype=np.float32)
    moss_mid = np.array((0.165, 0.215, 0.085), dtype=np.float32)
    moss_col = mixc(moss_dark, moss_mid, smoothstep(0.3, 0.8, mid))
    gran = smoothstep(0.52, 0.78, fbm(res, 56, 56, rng, 2))
    moss_col = mixc(moss_col, (0.30, 0.33, 0.17), gran * 0.45)
    col = lerp(col, moss_col, (moss_m * 0.92)[..., None])
    # pale lichen speckles on non-moss areas
    lich = smoothstep(0.70, 0.86, fbm(res, 22, 22, rng, 3)) * (1.0 - moss_m) * 0.55
    col = lerp(col, np.array((0.40, 0.42, 0.30), dtype=np.float32), lich[..., None])
    # speckle grain + dark pits
    col += grain(res, rng, 0.035)[..., None]
    pits = smoothstep(0.86, 0.95, fbm(res, 64, 64, rng, 2)) * 0.35
    col *= (1.0 - pits[..., None])
    return np.clip(col, 0.0, 1.0)


def steel_rust(res=512, seed=21):
    rng = np.random.default_rng(seed)
    brushed = tile_noise(res, 3, 96, rng) * 0.55 + tile_noise(res, 8, 160, rng) * 0.45
    low = fbm(res, 4, 4, rng, 4)
    mid = fbm(res, 12, 12, rng, 3)
    col = mixc((0.165, 0.175, 0.17), (0.30, 0.31, 0.29), smoothstep(0.25, 0.8, brushed))
    col = col * (0.88 + 0.22 * low[..., None])
    # rust blooms: patchy fbm + vertical drip extensions
    drip = tile_noise(res, 22, 2, rng) * 0.65 + tile_noise(res, 48, 3, rng) * 0.35
    rust_src = fbm(res, 5, 5, rng, 5) * 0.8 + mid * 0.2
    rust_m = smoothstep(0.47, 0.62, rust_src)
    rust_m = np.clip(rust_m + smoothstep(0.60, 0.82, drip) * smoothstep(0.36, 0.55, rust_src) * 0.85, 0.0, 1.0)
    rust_halo = smoothstep(0.40, 0.56, rust_src) * (1.0 - rust_m)
    rust_col = mixc((0.155, 0.062, 0.032), (0.40, 0.165, 0.065), smoothstep(0.3, 0.75, mid + 0.15 * brushed))
    rust_col = mixc(rust_col, (0.50, 0.24, 0.09), smoothstep(0.72, 0.92, fbm(res, 40, 40, rng, 2)) * 0.55)
    col = lerp(col, np.array((0.33, 0.22, 0.13), dtype=np.float32), (rust_halo * 0.55)[..., None])
    col = lerp(col, rust_col, (rust_m * 0.96)[..., None])
    # scratches (thin bright bare-metal lines, mostly horizontal / diagonal)
    scr = tile_noise(res, 2, 96, rng) * 0.5 + tile_noise(res, 96, 3, rng) * 0.5
    scr_m = smoothstep(0.80, 0.90, scr) * (1.0 - rust_m) * 0.55
    col = lerp(col, np.array((0.50, 0.51, 0.48), dtype=np.float32), scr_m[..., None])
    # pits / pitting corrosion dark dots
    pits = smoothstep(0.84, 0.94, fbm(res, 72, 72, rng, 2)) * (0.35 + 0.45 * rust_m)
    col *= (1.0 - pits[..., None] * 0.6)
    col += grain(res, rng, 0.03)[..., None]
    # verdigris hints in damp low spots
    verd = smoothstep(0.70, 0.86, fbm(res, 9, 9, rng, 3)) * 0.22 * (1.0 - rust_m)
    col = lerp(col, np.array((0.16, 0.28, 0.24), dtype=np.float32), verd[..., None])
    return np.clip(col, 0.0, 1.0)


def wet_floor(res=512, seed=33):
    rng = np.random.default_rng(seed)
    low = fbm(res, 4, 4, rng, 4)
    mid = fbm(res, 10, 10, rng, 4)
    fine = fbm(res, 52, 52, rng, 2)
    col = mixc((0.135, 0.14, 0.125), (0.235, 0.235, 0.21), smoothstep(0.25, 0.8, low))
    col = col * (0.82 + 0.32 * mid[..., None])
    # expansion joints: seams at tile edges (wrap) + one cross seam in the middle
    yy, xx = np.mgrid[0:res, 0:res].astype(np.float32) / res
    seam = np.zeros((res, res), dtype=np.float32)
    for pos in (0.0, 0.5):
        d1 = np.minimum(np.abs(xx - pos), 1.0 - np.abs(xx - pos)) * res
        d2 = np.minimum(np.abs(yy - pos), 1.0 - np.abs(yy - pos)) * res
        seam = np.maximum(seam, np.exp(-(d1 / 2.2) ** 2))
        seam = np.maximum(seam, np.exp(-(d2 / 2.2) ** 2))
    seam = seam * smoothstep(0.25, 0.65, fbm(res, 14, 14, rng, 2))
    col *= (1.0 - 0.55 * seam[..., None])
    # moss/grime growing out of seams and in patches
    seam_wide = np.zeros((res, res), dtype=np.float32)
    for pos in (0.0, 0.5):
        d1 = np.minimum(np.abs(xx - pos), 1.0 - np.abs(xx - pos)) * res
        d2 = np.minimum(np.abs(yy - pos), 1.0 - np.abs(yy - pos)) * res
        seam_wide = np.maximum(seam_wide, np.exp(-(d1 / 11.0) ** 2))
        seam_wide = np.maximum(seam_wide, np.exp(-(d2 / 11.0) ** 2))
    moss_src = fbm(res, 5, 5, rng, 4)
    moss_m = smoothstep(0.56, 0.74, moss_src) * 0.75 + smoothstep(0.42, 0.68, moss_src) * seam_wide * 0.85
    moss_m = np.clip(moss_m, 0.0, 1.0)
    moss_col = mixc((0.065, 0.095, 0.04), (0.155, 0.20, 0.08), smoothstep(0.3, 0.75, mid))
    col = lerp(col, moss_col, (moss_m * 0.9)[..., None])
    # puddles: threshold low-frequency noise, smooth boundary; sit on top of everything
    pud_src = fbm(res, 3, 3, rng, 4) * 0.84 + mid * 0.16
    puddle = smoothstep(0.55, 0.585, pud_src)
    rim = smoothstep(0.50, 0.55, pud_src) * (1.0 - puddle)
    wet_col = np.array((0.035, 0.048, 0.046), dtype=np.float32) * (0.85 + 0.4 * mid[..., None])
    # slightly lighter silty edges around puddles
    col = col * (1.0 - rim[..., None] * 0.35) + np.array((0.18, 0.17, 0.14), dtype=np.float32) * rim[..., None] * 0.35
    col = lerp(col, wet_col, (puddle * 0.94)[..., None])
    col += grain(res, rng, 0.025)[..., None] * (1.0 - puddle[..., None])
    albedo = np.clip(col, 0.0, 1.0)
    # ORM: R=AO, G=roughness, B=metallic
    ao = 1.0 - 0.45 * seam - 0.18 * smoothstep(0.6, 0.9, fine) * (1.0 - puddle)
    rough = 0.74 + 0.16 * (mid - 0.5) + 0.08 * (fine - 0.5) - 0.20 * moss_m
    rough = lerp(rough, 0.07 + 0.05 * (mid - 0.5), puddle)
    rough = np.clip(rough, 0.04, 0.97)
    metal = np.clip(0.05 + 0.22 * puddle - 0.10 * moss_m, 0.0, 0.35)
    orm = np.stack([np.clip(ao, 0.0, 1.0), rough, metal], axis=-1).astype(np.float32)
    return albedo, orm, puddle


def hazard_faded(res=256, seed=41):
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:res, 0:res].astype(np.float32) / res
    stripe = ((xx + yy) * 4.0) % 1.0
    amber_m = ((stripe > 0.5)).astype(np.float32)
    amber = np.array((0.615, 0.40, 0.09), dtype=np.float32)
    dark = np.array((0.055, 0.055, 0.05), dtype=np.float32)
    col = amber[None, None, :] * amber_m[..., None] + dark[None, None, :] * (1.0 - amber_m[..., None])
    fade = fbm(res, 4, 4, rng, 4)
    col = col * (0.72 + 0.45 * fade[..., None])
    # chipped paint revealing rusty steel
    chip_src = fbm(res, 7, 7, rng, 5) * 0.7 + fbm(res, 26, 26, rng, 3) * 0.3
    chip = smoothstep(0.60, 0.66, chip_src)
    rust = mixc((0.14, 0.06, 0.03), (0.36, 0.15, 0.06), smoothstep(0.3, 0.8, fbm(res, 30, 30, rng, 3)))
    col = lerp(col, rust, (chip * 0.94)[..., None])
    col += grain(res, rng, 0.035)[..., None]
    return np.clip(col, 0.0, 1.0)


def main():
    total = 0
    jobs = [
        ("tex_concrete_moss.png", concrete_moss()),
        ("tex_steel_rust.png", steel_rust()),
        ("tex_hazard_faded.png", hazard_faded()),
    ]
    alb, orm, _ = wet_floor()
    jobs.append(("tex_wet_floor.png", alb))
    jobs.append(("tex_wet_floor_orm.png", orm))
    for name, arr in jobs:
        size = save_png(os.path.join(OUT, name), arr)
        total += size
        print(f"[textures] {name}: {arr.shape[1]}x{arr.shape[0]} {size // 1024} KB")
    print(f"[textures] DONE {len(jobs)} textures, {total // 1024} KB")


if __name__ == "__main__":
    main()
