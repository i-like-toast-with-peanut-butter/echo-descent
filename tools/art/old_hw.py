"""Old analog hardware helpers for the 1970s-80s military / industrial consoles.

Used by assets_old_hw.py (terminal_hub, terminal_vending, console_coop, supply_cache, override_panel,
hub_console_bank, desk_terminal, server_rack). Every helper appends Blender objects to `parts`
(world coords, +Y front, +Z up) so the callers keep using join()/finish_asset() unchanged.

Panel convention: `c` is a reference point on the panel, `ang` its tilt about X (positive = top leans
back, away from the viewer), `pn(c, ang, x, dy, dz)` gives world coords for a lateral x, forward dy
(towards the viewer) and in-panel height dz.
"""
import math

from lib_art import (PI, TAU, add_box, add_cyl, add_sphere, add_torus, add_tube, join)
from mathutils import Vector


def rx(dy, dz, ang):
    return (0.0, dy * math.cos(ang) - dz * math.sin(ang), dy * math.sin(ang) + dz * math.cos(ang))


def pn(c, ang, x, dy, dz):
    o = rx(dy, dz, ang)
    return (c[0] + x, c[1] + o[1], c[2] + o[2])


def spread(a, b, n):
    if n <= 1:
        return [(a + b) * 0.5]
    return [a + (b - a) * i / float(n - 1) for i in range(n)]


def seq(a, b, step):
    out = []
    v = a
    while (step > 0 and v <= b + 1e-9) or (step < 0 and v >= b - 1e-9):
        out.append(v)
        v += step
    return out


# ---------------------------------------------------------------------------
# Fasteners
# ---------------------------------------------------------------------------

def rivet_list(name, pts, ang=0.0, radius=0.010, height=0.012, mat="M_Bare"):
    """Join a list of world-space rivet positions (already offset to the panel surface) into one object.
    Rivet axes follow the panel normal (ang)."""
    made = []
    for i, p in enumerate(pts):
        made.append(add_cyl(f"{name}_{i}", radius, height, p, mat, rot=(ang + PI * 0.5, 0.0, 0.0),
                            segs=6, radius_top=radius * 0.72, bevel=0.0))
    return join(made, name)


def panel_rivets(parts, name, c, ang, xs, dzs, dy=0.0, radius=0.010, height=0.012, mat="M_Bare"):
    """Rivet grid on a tilted panel (xs x dzs) sitting on the surface at forward offset dy."""
    pts = [pn(c, ang, x, dy + height * 0.20, dz) for x in xs for dz in dzs]
    if pts:
        parts.append(rivet_list(name, pts, ang, radius, height, mat))


def rect_rivets(parts, name, c, ang, w, h, nx=4, nz=3, dy=0.0, radius=0.009, height=0.012, mat="M_Bare",
                inset=0.035):
    """Rivet perimeter around a rectangular panel (w x h): nx per horizontal row, nz per vertical column."""
    xs = spread(-w * 0.5 + inset, w * 0.5 - inset, nx)
    dzs = spread(-h * 0.5 + inset, h * 0.5 - inset, nz)
    pts = []
    for x in xs:
        pts.append(pn(c, ang, x, dy + height * 0.20, dzs[0]))
        pts.append(pn(c, ang, x, dy + height * 0.20, dzs[-1]))
    for dz in dzs[1:-1]:
        pts.append(pn(c, ang, xs[0], dy + height * 0.20, dz))
        pts.append(pn(c, ang, xs[-1], dy + height * 0.20, dz))
    if pts:
        parts.append(rivet_list(name, pts, ang, radius, height, mat))


# ---------------------------------------------------------------------------
# Old CRT tube (thick worn bezel, deep dark glass, dim phosphor Screen)
# ---------------------------------------------------------------------------

def crt(parts, name, c, ang, w, h, bar=0.055, depth=0.055, dy=0.0, bezel="M_Steel_Light",
        inner="M_Steel_Dark", glass="M_DarkGlass", screen="Screen", glass_t=0.026, screen_inset=0.030,
        ui_rows=3, rivets=True, rivet_mat="M_Bare", corner=True, hood=False, hood_mat=None, bezel_bars=True):
    """Thick rounded-bezel CRT set into a panel. c = bezel opening centre reference; dy = forward offset
    of the panel surface. Returns the forward offset of the phosphor face (for extra UI blocks)."""
    gw = w - bar * 1.15
    gh = h - bar * 1.15
    g_off = dy - depth * 0.22
    parts.append(add_box(f"{name}_Glass", (gw, glass_t, gh), pn(c, ang, 0.0, g_off, 0.0), glass,
                         rot=(ang, 0.0, 0.0), bevel=min(bar * 0.42, 0.022)))
    sf = g_off + glass_t * 0.5
    sw = w - bar * 2.0 - screen_inset * 2.0
    sh = h - bar * 2.0 - screen_inset * 2.0
    if screen is not None and sw > 0.02 and sh > 0.02:
        sf += 0.007
        parts.append(add_box(f"{name}_Screen", (sw, 0.012, sh), pn(c, ang, 0.0, sf, 0.0), screen,
                             rot=(ang, 0.0, 0.0), bevel=0.008))
        sf += 0.008
        # dim phosphor read-out: a few dark text rows (never one flat glowing rectangle)
        fracs = [(0.84, 0.34), (0.56, 0.19), (0.70, 0.04), (0.38, -0.11), (0.62, -0.26), (0.26, -0.38)]
        for k, (frac, fz) in enumerate(fracs[:max(0, ui_rows) + 1]):
            bw = sw * frac
            parts.append(add_box(f"{name}_Ui{k}", (bw, 0.006, max(0.008, sh * 0.085)),
                                 pn(c, ang, -sw * 0.5 + bw * 0.5 + sw * 0.10, sf + 0.002, sh * fz),
                                 "M_Black", rot=(ang, 0.0, 0.0), bevel=0.0))
    if bezel_bars:
        fdy = dy + depth * 0.34
        parts.append(add_box(f"{name}_BezelT", (w, depth, bar), pn(c, ang, 0.0, fdy, (h - bar) * 0.5), bezel,
                             rot=(ang, 0.0, 0.0), bevel=bar * 0.30))
        parts.append(add_box(f"{name}_BezelB", (w, depth, bar), pn(c, ang, 0.0, fdy, -(h - bar) * 0.5), bezel,
                             rot=(ang, 0.0, 0.0), bevel=bar * 0.30))
        parts.append(add_box(f"{name}_BezelL", (bar, depth, h - 2.0 * bar), pn(c, ang, -(w - bar) * 0.5, fdy, 0.0), bezel,
                             rot=(ang, 0.0, 0.0), bevel=bar * 0.30))
        parts.append(add_box(f"{name}_BezelR", (bar, depth, h - 2.0 * bar), pn(c, ang, (w - bar) * 0.5, fdy, 0.0), bezel,
                             rot=(ang, 0.0, 0.0), bevel=bar * 0.30))
        if corner:
            cr = bar * 0.60
            for sx in (-1.0, 1.0):
                for sz in (-1.0, 1.0):
                    parts.append(add_cyl(f"{name}_Corner{sx}{sz}", cr, depth * 0.98,
                                         pn(c, ang, sx * (w - bar) * 0.5, fdy, sz * (h - bar) * 0.5), bezel,
                                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=10, bevel=bar * 0.18))
        if rivets:
            pts = []
            for x in (-(w * 0.5 - bar * 0.5), 0.0, (w * 0.5 - bar * 0.5)):
                for dz in (-(h * 0.5 - bar * 0.5), (h * 0.5 - bar * 0.5)):
                    pts.append(pn(c, ang, x, fdy + depth * 0.42, dz))
            for x in (-(w * 0.5 - bar * 0.5), (w * 0.5 - bar * 0.5)):
                pts.append(pn(c, ang, x, fdy + depth * 0.42, 0.0))
            parts.append(rivet_list(f"{name}_BezelRivets", pts, ang, 0.010, 0.013, rivet_mat))
    if inner is not None:
        lip = bar * 0.28
        idy = dy + depth * 0.06
        parts.append(add_box(f"{name}_LipT", (w - bar * 2.0, 0.018, lip), pn(c, ang, 0.0, idy, (h * 0.5 - bar * 0.86)), inner, rot=(ang, 0, 0), bevel=0.004))
        parts.append(add_box(f"{name}_LipB", (w - bar * 2.0, 0.018, lip), pn(c, ang, 0.0, idy, -(h * 0.5 - bar * 0.86)), inner, rot=(ang, 0, 0), bevel=0.004))
        parts.append(add_box(f"{name}_LipL", (lip, 0.018, h - bar * 2.0), pn(c, ang, -(w * 0.5 - bar * 0.86), idy, 0.0), inner, rot=(ang, 0, 0), bevel=0.004))
        parts.append(add_box(f"{name}_LipR", (lip, 0.018, h - bar * 2.0), pn(c, ang, (w * 0.5 - bar * 0.86), idy, 0.0), inner, rot=(ang, 0, 0), bevel=0.004))
    if hood:
        hm = hood_mat or bezel
        fdy = dy + depth * 0.34
        parts.append(add_box(f"{name}_Hood", (w + 0.06, 0.14, 0.030), pn(c, ang, 0.0, fdy + 0.065, h * 0.5 + bar * 0.30), hm, rot=(ang - 0.10, 0.0, 0.0), bevel=0.010))
        for sx in (-1.0, 1.0):
            parts.append(add_box(f"{name}_HoodBr{sx}", (0.034, 0.11, bar * 0.85), pn(c, ang, sx * (w * 0.5 - 0.03), fdy + 0.012, h * 0.5 - bar * 0.12), hm, rot=(ang, 0.0, 0.0), bevel=0.006))
    return sf


# ---------------------------------------------------------------------------
# Analog controls: gauges, toggles, knobs, lamps, Nixie / 7-seg display
# ---------------------------------------------------------------------------

def gauge(parts, name, pt, ang=0.0, r=0.05, rim="M_Steel_Light", face="M_Sheet", needle="M_RedPaint", roll=0.45):
    """Round analog moving-coil meter (rim ring, aged dial face, needle, hub, scale ticks)."""
    parts.append(add_cyl(f"{name}_Case", r * 1.02, 0.030, pn(pt, ang, 0.0, 0.004, 0.0), "M_Steel_Dark",
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=12, bevel=0.008))
    parts.append(add_torus(f"{name}_Rim", r, r * 0.15, pn(pt, ang, 0.0, 0.018, 0.0), rim,
                           rot=(ang + PI * 0.5, 0.0, 0.0), major_segs=14, minor_segs=4))
    parts.append(add_cyl(f"{name}_Face", r * 0.86, 0.012, pn(pt, ang, 0.0, 0.021, 0.0), face,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=12))
    nl = r * 0.60
    nx = math.sin(roll) * nl * 0.55
    nz = math.cos(roll) * nl * 0.55
    parts.append(add_box(f"{name}_Needle", (0.006, 0.005, nl), pn(pt, ang, nx, 0.030, nz), needle,
                         rot=(ang, roll, 0.0), bevel=0.0))
    parts.append(add_cyl(f"{name}_Hub", r * 0.16, 0.012, pn(pt, ang, 0.0, 0.031, 0.0), "M_Steel_Dark",
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=8))
    for k, tk in enumerate((-0.80, 0.0, 0.80)):
        parts.append(add_box(f"{name}_Tick{k}", (0.005, 0.004, r * 0.16),
                             pn(pt, ang, math.sin(tk) * r * 0.62, 0.028, math.cos(tk) * r * 0.62),
                             "M_Black", rot=(ang, tk, 0.0), bevel=0.0))


def toggle(parts, name, pt, ang=0.0, up=True, s=1.0, nut="M_Steel_Light", bat="M_Bare"):
    """Chunky bat-handle toggle switch (hex nut collar + steel bat lever)."""
    parts.append(add_cyl(f"{name}_Nut", 0.017 * s, 0.016 * s, pn(pt, ang, 0.0, 0.006 * s, 0.0), nut,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=6, bevel=0.003 * s))
    th = ang - (0.95 if up else 2.25)
    dzs = (0.008 if up else -0.008) * s
    parts.append(add_cyl(f"{name}_Bat", 0.0085 * s, 0.062 * s, pn(pt, ang, 0.0, 0.010 * s + 0.026 * s, dzs), bat,
                         rot=(th, 0.0, 0.0), segs=8, bevel=0.003 * s))
    fwd = 0.010 + (0.026 + 0.024) * s
    updn = (0.022 if up else -0.020) * s
    parts.append(add_sphere(f"{name}_Tip", 0.0105 * s, pn(pt, ang, 0.0, fwd, dzs + updn), bat, subdiv=1))


def toggle_guard(parts, name, pt, ang=0.0, w=0.072, h=0.064, mat="M_Bare", r=0.006):
    """U-shaped guard hoop around a toggle switch: two posts standing forward off the panel + top bar."""
    parts.append(add_cyl(f"{name}_PostL", r, h, pn(pt, ang, -w * 0.5, h * 0.45, 0.0), mat, rot=(ang + PI * 0.5, 0.0, 0.0), segs=6))
    parts.append(add_cyl(f"{name}_PostR", r, h, pn(pt, ang, w * 0.5, h * 0.45, 0.0), mat, rot=(ang + PI * 0.5, 0.0, 0.0), segs=6))
    parts.append(add_cyl(f"{name}_Bar", r, w + r, pn(pt, ang, 0.0, h * 0.90, 0.0), mat, rot=(ang, PI * 0.5, 0.0), segs=6))


def knob(parts, name, pt, ang=0.0, r=0.032, depth=0.036, body="M_Rubber", cap="M_Steel_Light", pointer=True,
         roll=0.3, segs=12):
    """Bakelite skirted rotary knob with pointer line and steel cap."""
    parts.append(add_cyl(f"{name}_Skirt", r * 1.20, 0.014, pn(pt, ang, 0.0, 0.006, 0.0), "M_Steel_Dark",
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=segs, bevel=0.004))
    parts.append(add_cyl(f"{name}_Body", r, depth, pn(pt, ang, 0.0, 0.010 + depth * 0.5, 0.0), body,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=segs, bevel=r * 0.26))
    cap_dy = 0.010 + depth + 0.004
    parts.append(add_cyl(f"{name}_Cap", r * 0.74, 0.012, pn(pt, ang, 0.0, cap_dy, 0.0), cap,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=segs, bevel=0.003))
    if pointer:
        px = math.sin(roll) * r * 0.48
        pz = math.cos(roll) * r * 0.48
        parts.append(add_box(f"{name}_Ptr", (0.007, 0.006, r * 0.84), pn(pt, ang, px, cap_dy + 0.010, pz), "M_White",
                             rot=(ang, roll, 0.0), bevel=0.0))


def lamp(parts, name, pt, ang=0.0, r=0.012, mat="E_Amber", bezel="M_Steel_Dark", hood=False):
    """Small panel indicator lamp in a dark collar (dome bulb in an emissive material)."""
    parts.append(add_cyl(f"{name}_Collar", r * 1.55, 0.014, pn(pt, ang, 0.0, 0.005, 0.0), bezel,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=8, bevel=0.003))
    parts.append(add_sphere(f"{name}_Bulb", r, pn(pt, ang, 0.0, 0.014, 0.0), mat, subdiv=1))
    if hood:
        parts.append(add_box(f"{name}_Hood", (r * 3.4, 0.018, 0.008), pn(pt, ang, 0.0, 0.016, r * 1.55), bezel,
                             rot=(ang, 0.0, 0.0), bevel=0.002))


def sevenseg(parts, name, pt, ang=0.0, digits=3, dw=0.028, dh=0.048, mat="E_Amber", win="M_Black",
             gap=0.016, bezel="M_Steel_Light"):
    """Old amber Nixie / 7-segment read-out window (dim emissive segments on black glass)."""
    total = digits * dw + (digits - 1) * gap + 0.028
    parts.append(add_box(f"{name}_Case", (total + 0.026, 0.022, dh + 0.042), pn(pt, ang, 0.0, 0.002, 0.0), bezel,
                         rot=(ang, 0.0, 0.0), bevel=0.008))
    parts.append(add_box(f"{name}_Window", (total, 0.012, dh + 0.016), pn(pt, ang, 0.0, 0.014, 0.0), win,
                         rot=(ang, 0.0, 0.0), bevel=0.004))
    t = max(0.0036, dw * 0.15)
    dy = 0.0215
    for d in range(digits):
        x0 = -total * 0.5 + 0.018 + dw * 0.5 + d * (dw + gap)
        for k, dz in enumerate((dh * 0.40, 0.0, -dh * 0.40)):
            parts.append(add_box(f"{name}_D{d}H{k}", (dw * 0.78, 0.005, t), pn(pt, ang, x0, dy, dz), mat,
                                 rot=(ang, 0.0, 0.0), bevel=0.0))
        for k, (sx, sz) in enumerate(((-1, 1), (1, 1), (-1, -1), (1, -1))):
            parts.append(add_box(f"{name}_D{d}V{k}", (t, 0.005, dh * 0.34), pn(pt, ang, x0 + sx * dw * 0.36, dy, sz * dh * 0.20), mat,
                                 rot=(ang, 0.0, 0.0), bevel=0.0))


# ---------------------------------------------------------------------------
# Vent louvers, handles, keyboards, reels, cables
# ---------------------------------------------------------------------------

def louvers(parts, name, c, ang, w, h, slats=5, dy=0.0, depth=0.042, frame="M_Steel_Dark", slat="M_Steel",
            backing="M_Black", bar=0.022, tilt=0.55, rivets=False):
    """Recessed louvered vent panel: dark throat, riveted steel frame, angled metal slats."""
    parts.append(add_box(f"{name}_Back", (w - bar * 0.6, 0.018, h - bar * 0.6), pn(c, ang, 0.0, dy, 0.0), backing,
                         rot=(ang, 0.0, 0.0), bevel=0.004))
    fdy = dy + depth * 0.42
    parts.append(add_box(f"{name}_FT", (w, depth, bar), pn(c, ang, 0.0, fdy, (h - bar) * 0.5), frame, rot=(ang, 0.0, 0.0), bevel=bar * 0.28))
    parts.append(add_box(f"{name}_FB", (w, depth, bar), pn(c, ang, 0.0, fdy, -(h - bar) * 0.5), frame, rot=(ang, 0.0, 0.0), bevel=bar * 0.28))
    parts.append(add_box(f"{name}_FL", (bar, depth, h - 2.0 * bar), pn(c, ang, -(w - bar) * 0.5, fdy, 0.0), frame, rot=(ang, 0.0, 0.0), bevel=bar * 0.28))
    parts.append(add_box(f"{name}_FR", (bar, depth, h - 2.0 * bar), pn(c, ang, (w - bar) * 0.5, fdy, 0.0), frame, rot=(ang, 0.0, 0.0), bevel=bar * 0.28))
    ih = h - bar * 2.2
    sp = ih / float(slats)
    for k in range(slats):
        dz = -ih * 0.5 + sp * (k + 0.5)
        parts.append(add_box(f"{name}_Slat{k}", (w - bar * 2.1, 0.014, sp * 0.80), pn(c, ang, 0.0, fdy + depth * 0.10, dz), slat,
                             rot=(ang + tilt, 0.0, 0.0), bevel=0.002))
    if rivets:
        pts = []
        for sx in (-1.0, 1.0):
            for sz in (-1.0, 1.0):
                pts.append(pn(c, ang, sx * (w * 0.5 - bar * 0.5), fdy + depth * 0.42, sz * (h * 0.5 - bar * 0.5)))
        parts.append(rivet_list(f"{name}_Riv", pts, ang, 0.009, 0.012, "M_Bare"))


def front_handle(parts, name, x0, x1, y, z, standoff=0.05, r=0.013, mat="M_Steel_Light", bracket="M_Steel_Dark"):
    """Horizontal U grab handle on a +Y facing surface at y."""
    for k, x in enumerate((x0, x1)):
        parts.append(add_cyl(f"{name}_Post{k}", r * 0.75, standoff, (x, y + standoff * 0.5, z), mat, rot=(PI * 0.5, 0.0, 0.0), segs=8))
        parts.append(add_box(f"{name}_Foot{k}", (r * 3.6, 0.022, r * 3.6), (x, y + 0.008, z), bracket, bevel=0.006))
    parts.append(add_cyl(f"{name}_Grip", r, (x1 - x0) + r * 2.0, ((x0 + x1) * 0.5, y + standoff, z), mat, rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=r * 0.3))


def side_handle(parts, name, x, y, z0, z1, direction=1.0, standoff=0.05, r=0.013, mat="M_Steel_Light", bracket="M_Steel_Dark"):
    """Vertical U grab handle on a +/-X facing side at x (direction +1 = +X face)."""
    xs = x + direction * standoff
    for k, z in enumerate((z0, z1)):
        parts.append(add_cyl(f"{name}_Post{k}", r * 0.75, standoff, (x + direction * standoff * 0.5, y, z), mat, rot=(0.0, PI * 0.5, 0.0), segs=8))
        parts.append(add_box(f"{name}_Foot{k}", (0.022, r * 3.6, r * 3.6), (x + direction * 0.008, y, z), bracket, bevel=0.006))
    parts.append(add_cyl(f"{name}_Grip", r, (z1 - z0) + r * 2.0, (xs, y, (z0 + z1) * 0.5), mat, rot=(0.0, 0.0, 0.0), segs=10, bevel=r * 0.3))


def key_bank(parts, name, c, ang, cols, rows, pitch_x, pitch_z, dy=0.0, dz=0.0, keys="M_White", alt="M_Steel_Dark",
             alt_idx=(), ambers=(), amber_mat="M_Amber", key_size=(0.036, 0.022, 0.030), slab=0.032,
             slab_mat="M_Steel_Dark", slab_pad=(0.03, 0.024), bevel=0.003, yaw_skew=0.0):
    """Chunky raised-key mechanical keyboard on a tilted deck. Row 0 = back (top) row."""
    w = cols * pitch_x + slab_pad[0] * 2.0
    d = rows * pitch_z + slab_pad[1] * 2.0
    if slab is not None and slab > 0.0:
        parts.append(add_box(f"{name}_Slab", (w, slab, d), pn(c, ang, 0.0, dy, dz), slab_mat, rot=(ang, 0.0, 0.0), bevel=0.012))
        dy2 = dy + slab * 0.5
    else:
        dy2 = dy
    for r in range(rows):
        for k in range(cols):
            idx = r * cols + k
            lx = (k - (cols - 1) * 0.5) * pitch_x
            lz = -(r - (rows - 1) * 0.5) * pitch_z
            m = amber_mat if idx in ambers else (alt if idx in alt_idx else keys)
            parts.append(add_box(f"{name}_{idx}", key_size, pn(c, ang, lx, dy2 + key_size[1] * 0.5, dz + lz), m,
                                 rot=(ang, 0.0, 0.0), bevel=bevel))
    return w, d


def tape_reel(parts, name, pt, ang=0.0, R=0.085, tape="M_Khaki", flange="M_Steel_Light", hub="M_Steel_Dark",
              spokes=3, roll0=0.0):
    """Reel-to-reel tape spool mounted on a front-facing panel (aluminium flange, tape pack, hub, slots)."""
    parts.append(add_cyl(f"{name}_Pack", R * 0.74, 0.032, pn(pt, ang, 0.0, 0.010, 0.0), tape, rot=(ang + PI * 0.5, 0.0, 0.0), segs=16))
    parts.append(add_cyl(f"{name}_Flange", R, 0.014, pn(pt, ang, 0.0, 0.032, 0.0), flange, rot=(ang + PI * 0.5, 0.0, 0.0), segs=16, bevel=0.004))
    parts.append(add_cyl(f"{name}_Hub", R * 0.30, 0.022, pn(pt, ang, 0.0, 0.044, 0.0), hub, rot=(ang + PI * 0.5, 0.0, 0.0), segs=10, bevel=0.004))
    for k in range(spokes):
        roll = roll0 + k * TAU / spokes
        parts.append(add_box(f"{name}_Spoke{k}", (0.016, 0.008, R * 0.42), pn(pt, ang, math.sin(roll) * R * 0.55, 0.043, math.cos(roll) * R * 0.55), "M_Black", rot=(ang, roll, 0.0), bevel=0.0))


def handset(parts, name, c, scale=1.0, mat="M_Rubber", cap="M_Steel_Dark"):
    """Old bakelite telephone handset hanging vertically (two cups + curved grip) centred at c (world)."""
    s = scale
    cx, cy, cz = c
    for k, dz in enumerate((-0.155 * s, 0.155 * s)):
        parts.append(add_cyl(f"{name}_Cup{k}", 0.052 * s, 0.060 * s, (cx, cy, cz + dz), mat, rot=(PI * 0.5, 0.0, 0.0), segs=12, bevel=0.014 * s))
        parts.append(add_cyl(f"{name}_Cap{k}", 0.040 * s, 0.022 * s, (cx + 0.024 * s, cy, cz + dz), cap, rot=(0.0, 0.0, PI * 0.5), segs=12, bevel=0.006 * s))
    parts.append(add_tube(f"{name}_Grip", [(cx, cy, cz - 0.135 * s), (cx + 0.055 * s, cy, cz - 0.09 * s), (cx + 0.070 * s, cy, cz), (cx + 0.055 * s, cy, cz + 0.09 * s), (cx, cy, cz + 0.135 * s)],
                          [0.030 * s, 0.028 * s, 0.026 * s, 0.028 * s, 0.030 * s], mat, sides=8, samples=3))


def coil_cord(parts, name, p0, p1, turns=6, coil_r=0.024, tube_r=0.007, mat="M_Rubber", sides=5, samples=2, phase=0.0):
    """Coiled handset/telephone cord between two world points."""
    a = Vector(p0)
    b = Vector(p1)
    d = b - a
    n = max(3, int(turns * 4))
    axis = d.normalized()
    ref = Vector((1.0, 0.0, 0.0)) if abs(axis.x) < 0.8 else Vector((0.0, 1.0, 0.0))
    u = axis.cross(ref).normalized()
    v = axis.cross(u).normalized()
    pts = []
    for i in range(n + 1):
        t = i / float(n)
        ang = phase + t * turns * TAU
        pts.append(a + d * t + u * (coil_r * math.cos(ang)) + v * (coil_r * math.sin(ang)))
    parts.append(add_tube(name, pts, tube_r, mat, sides=sides, samples=samples))


def stencil_row(parts, name, c, ang, dy, x0, dz, bars, mat="M_White", h=0.020, thick=0.008):
    """Faux stencilled lettering: bars = [(x_center_offset, width), ...] in panel coords."""
    for k, (xo, bw) in enumerate(bars):
        parts.append(add_box(f"{name}_{k}", (bw, thick, h), pn(c, ang, x0 + xo, dy, dz), mat, rot=(ang, 0.0, 0.0), bevel=0.0))
