"""Round military computer mainframe for the Surface Command hub: `hub_round_computer.glb`.

A circular / Old-Military mainframe installation centred on the world origin (floor z=0, Blender +Y front,
Godot -Z front, 4-fold radial layout so yaw does not matter):

  Ring_Desk      bolted gunmetal / olive-drab circular console desk ring (outer r 2.60, inner r 1.25, top z 1.08)
  Terminal_A..D  four outward-facing operator workstations at 45/135/225/315 deg (CRT Screen, chunky keys,
                 toggles, knobs, gauge, dim lamps, card slot, bakelite handset + coiled cord, fascia stencil)
  Core_Column    central old mainframe tower (plinth, drum, relay + vacuum-tube racks on 135/315 deg, top vent
                 cap, conduits, hazard bands, CMD-07 plate, beacon, rust/moss)
  Core_TapeBay   two reel-to-reel tape drive cabinets on the opposite core faces (45/225 deg)
  CableTrunk     thick cable bundles snaking from the core across the desk ring down to floor junction boxes

Emissive materials are strictly the existing dim pack names (<= 1.5 emission):
`Screen`, `E_Amber`, `E_Green`, `E_Red`, `E_Teal`, `E_Warm` (plus tiny `E_White` pilot). No neon strips.
All materials are shared standard lib_art.PALETTE names (per-instance restyle via ArtMaterials works as usual).
"""
import math

from mathutils import Matrix, Vector

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_puddle, add_raw, add_sphere, add_streak,
                     add_torus, add_tube, bolts, finish_asset, join, parent_to, reset, set_orient)
from old_hw import (coil_cord, crt, gauge, handset, knob, lamp, louvers, pn, sevenseg, stencil_row,
                    tape_reel, toggle, toggle_guard)

R_OUT = 2.60
R_IN = 1.25
DESK_Z = 1.08
TERM_R = 2.02
TERM_ANGLES = [45.0, 135.0, 225.0, 315.0]
TAPE_ANGLES = [45.0, 225.0]
RACK_ANGLES = [135.0, 315.0]
CABLE_ANGLES = [0.0, 90.0, 180.0, 270.0]

# ---------------------------------------------------------------------------
# Small bar-stencil font (used for the hero "CMD-07" markings)
# ---------------------------------------------------------------------------
_FONT = {
    "C": [(0.0, 0.14, 0.0, 1.0), (0.10, 1.0, 0.86, 1.0), (0.10, 1.0, 0.0, 0.14)],
    "M": [(0.0, 0.16, 0.0, 1.0), (0.44, 0.60, 0.0, 1.0), (0.16, 0.30, 0.28, 0.74), (0.30, 0.44, 0.28, 0.74)],
    "D": [(0.0, 0.16, 0.0, 1.0), (0.12, 0.72, 0.86, 1.0), (0.12, 0.72, 0.0, 0.14), (0.70, 0.88, 0.16, 0.84)],
    "-": [(0.0, 0.74, 0.42, 0.58)],
    "0": [(0.0, 0.16, 0.0, 1.0), (0.58, 0.74, 0.0, 1.0), (0.10, 0.64, 0.86, 1.0), (0.10, 0.64, 0.0, 0.14)],
    "7": [(0.0, 0.74, 0.86, 1.0), (0.46, 0.64, 0.0, 0.90)],
    "A": [(0.0, 0.16, 0.0, 1.0), (0.58, 0.74, 0.0, 1.0), (0.10, 0.64, 0.86, 1.0), (0.10, 0.64, 0.42, 0.58)],
    "B": [(0.0, 0.16, 0.0, 1.0), (0.60, 0.76, 0.54, 0.86), (0.60, 0.76, 0.14, 0.46), (0.10, 0.66, 0.86, 1.0),
          (0.10, 0.66, 0.43, 0.57), (0.10, 0.66, 0.0, 0.14)],
    "T": [(0.0, 0.74, 0.86, 1.0), (0.29, 0.45, 0.0, 0.88)],
    "E": [(0.0, 0.16, 0.0, 1.0), (0.10, 0.70, 0.86, 1.0), (0.10, 0.58, 0.43, 0.57), (0.10, 0.66, 0.0, 0.14)],
    "P": [(0.0, 0.16, 0.0, 1.0), (0.60, 0.76, 0.50, 0.86), (0.10, 0.66, 0.86, 1.0), (0.10, 0.66, 0.46, 0.58)],
    "1": [(0.26, 0.44, 0.0, 0.96), (0.10, 0.34, 0.80, 0.92)],
    "2": [(0.0, 0.74, 0.86, 1.0), (0.58, 0.74, 0.44, 0.88), (0.05, 0.68, 0.42, 0.56), (0.0, 0.16, 0.14, 0.46),
          (0.0, 0.74, 0.0, 0.14)],
    "3": [(0.0, 0.74, 0.86, 1.0), (0.58, 0.74, 0.0, 0.88), (0.08, 0.60, 0.43, 0.57), (0.0, 0.74, 0.0, 0.14)],
    "4": [(0.0, 0.16, 0.40, 1.0), (0.58, 0.74, 0.0, 1.0), (0.0, 0.74, 0.40, 0.56)],
    "I": [(0.29, 0.45, 0.0, 1.0)],
    "N": [(0.0, 0.15, 0.0, 1.0), (0.59, 0.74, 0.0, 1.0), (0.20, 0.34, 0.46, 0.72), (0.40, 0.54, 0.28, 0.54)],
    "F": [(0.0, 0.16, 0.0, 1.0), (0.10, 0.70, 0.86, 1.0), (0.10, 0.58, 0.43, 0.57)],
}


# ---------------------------------------------------------------------------
# Local-frame helpers
# ---------------------------------------------------------------------------

def _turn(parts, angle_deg):
    """Rotate freshly built objects (local +Y facing) around Z so local +Y faces world angle `angle_deg`."""
    m = Matrix.Rotation(math.radians(angle_deg - 90.0), 4, "Z")
    for ob in parts:
        ob.data.transform(m)
    return parts


def _tbox(name, r, a_deg, w, d, z, mat, bevel=0.0, h=0.03, rot_x=0.0):
    """Box tangent to a circle at radius r, angle a_deg: w = tangential width, d = radial depth."""
    a = math.radians(a_deg)
    return add_box(name, (w, d, h), (math.cos(a) * r, math.sin(a) * r, z), mat,
                   rot=(rot_x, 0.0, a - PI * 0.5), bevel=bevel)


def _annulus(name, r_in, r_out, z0, z1, mat, segs=48):
    """Closed rectangular-section ring (deck / plinth band) with outward-checked faces."""
    verts = []
    faces = []
    for k in range(segs):
        a = TAU * k / segs
        c, s = math.cos(a), math.sin(a)
        verts += [(c * r_in, s * r_in, z0), (c * r_out, s * r_out, z0),
                  (c * r_out, s * r_out, z1), (c * r_in, s * r_in, z1)]
    for k in range(segs):
        k2 = (k + 1) % segs
        b = k * 4
        n = k2 * 4
        faces.append((b + 3, b + 2, n + 2, n + 3))   # top
        faces.append((b + 0, n + 0, n + 1, b + 1))   # bottom
        faces.append((b + 1, n + 1, n + 2, b + 2))   # outer wall
        faces.append((b + 3, n + 3, n + 0, b + 0))   # inner wall
    return add_raw(name, verts, faces, mat, smooth=False, recalc=False)


def _keys_fast(parts, name, c, ang, cols, rows, pitch_x, pitch_z, x0, dz0, dy=0.0, keys="M_White",
               alt="M_Steel_Dark", alt_idx=(), ambers=(), amber_mat="M_Amber", key_size=(0.044, 0.022, 0.040),
               slab=0.032, slab_mat="M_Steel_Dark", slab_pad=(0.028, 0.024)):
    """Chunky mechanical key bank; keycaps are plain 12-tri boxes (slab is beveled) to stay in budget."""
    w = cols * pitch_x + slab_pad[0] * 2.0
    d = rows * pitch_z + slab_pad[1] * 2.0
    if slab and slab > 0.0:
        parts.append(add_box(f"{name}_Slab", (w, slab, d), pn(c, ang, x0, dy, dz0), slab_mat,
                             rot=(ang, 0.0, 0.0), bevel=0.010))
        dy2 = dy + slab * 0.5
    else:
        dy2 = dy
    for r in range(rows):
        for k in range(cols):
            idx = r * cols + k
            lx = x0 + (k - (cols - 1) * 0.5) * pitch_x
            lz = dz0 - (r - (rows - 1) * 0.5) * pitch_z
            m = amber_mat if idx in ambers else (alt if idx in alt_idx else keys)
            parts.append(add_box(f"{name}_{idx}", key_size, pn(c, ang, lx, dy2 + key_size[1] * 0.5, lz), m,
                                 rot=(ang, 0.0, 0.0), bevel=0.0))


def _stencil_text(parts, name, c, ang, dy, x0, dz, text, h=0.05, mat="M_White", thick=0.010,
                  tracking=0.018, cell_w=0.62):
    """Bar-stencil lettering in panel coords, reading left-to-right for a viewer facing the +Y panel
    (the viewer's left is +X, so text advances toward -X). x0 = left edge of the text in panel coords."""
    cw = cell_w * h
    x = x0
    idx = 0
    for ch in text:
        if ch == " ":
            x -= cw * 0.55 + tracking
            continue
        rects = _FONT.get(ch, _FONT["-"])
        wcell = max(r[1] for r in rects) * cw
        for (u0, u1, v0, v1) in rects:
            bw = max(0.006, (u1 - u0) * cw)
            bh = max(0.006, (v1 - v0) * h)
            px = x - (u0 + u1) * 0.5 * cw
            pz = dz - h * 0.5 + (v0 + v1) * 0.5 * h
            parts.append(add_box(f"{name}_{idx}", (bw, thick, bh), pn(c, ang, px, dy, pz), mat,
                                 rot=(ang, 0.0, 0.0), bevel=0.0))
            idx += 1
        x -= wcell + tracking


def _louver_fast(parts, name, c, ang, w, h, slats=4, depth=0.045, dy=0.0, frame="M_Steel_Dark",
                 slat="M_Gunmetal_Light", backing="M_Black", bar=0.022, tilt=0.55):
    """Recessed louvered vent built from plain boxes (budget-friendly 1970s-80s rack vent)."""
    parts.append(add_box(f"{name}_Back", (w - bar * 0.6, 0.018, h - bar * 0.6), pn(c, ang, 0.0, dy, 0.0),
                         backing, rot=(ang, 0.0, 0.0), bevel=0.0))
    fdy = dy + depth * 0.42
    parts.append(add_box(f"{name}_FT", (w, depth, bar), pn(c, ang, 0.0, fdy, (h - bar) * 0.5), frame,
                         rot=(ang, 0.0, 0.0), bevel=0.0))
    parts.append(add_box(f"{name}_FB", (w, depth, bar), pn(c, ang, 0.0, fdy, -(h - bar) * 0.5), frame,
                         rot=(ang, 0.0, 0.0), bevel=0.0))
    parts.append(add_box(f"{name}_FL", (bar, depth, h - 2.0 * bar), pn(c, ang, -(w - bar) * 0.5, fdy, 0.0), frame,
                         rot=(ang, 0.0, 0.0), bevel=0.0))
    parts.append(add_box(f"{name}_FR", (bar, depth, h - 2.0 * bar), pn(c, ang, (w - bar) * 0.5, fdy, 0.0), frame,
                         rot=(ang, 0.0, 0.0), bevel=0.0))
    ih = h - bar * 2.2
    sp = ih / float(slats)
    for k in range(slats):
        dz = -ih * 0.5 + sp * (k + 0.5)
        parts.append(add_box(f"{name}_Slat{k}", (w - bar * 2.1, 0.014, sp * 0.80),
                             pn(c, ang, 0.0, fdy + depth * 0.10, dz), slat, rot=(ang + tilt, 0.0, 0.0), bevel=0.0))


def _toggle_fast(parts, name, pt, ang=0.0, up=True, s=1.0, nut="M_Steel_Light", bat="M_Bare"):
    """Chunky bat-handle toggle switch (6-sided nut + lever + ball tip, no bevel loops)."""
    parts.append(add_cyl(f"{name}_Nut", 0.017 * s, 0.016 * s, pn(pt, ang, 0.0, 0.006 * s, 0.0), nut,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=6, bevel=0.0))
    th = ang - (0.95 if up else 2.25)
    dzs = (0.008 if up else -0.008) * s
    parts.append(add_cyl(f"{name}_Bat", 0.0085 * s, 0.062 * s, pn(pt, ang, 0.0, 0.010 * s + 0.026 * s, dzs), bat,
                         rot=(th, 0.0, 0.0), segs=6, bevel=0.0))
    parts.append(add_sphere(f"{name}_Tip", 0.0105 * s,
                            pn(pt, ang, 0.0, 0.010 + (0.026 + 0.024) * s, dzs + ((0.022 if up else -0.020) * s)),
                            bat, subdiv=1))


def _knob_fast(parts, name, pt, ang=0.0, r=0.030, depth=0.034, body="M_Rubber", cap="M_Steel_Light",
               roll=0.3, segs=8):
    """Bakelite skirted rotary knob with pointer (8-sided cylinders, no bevel loops)."""
    parts.append(add_cyl(f"{name}_Skirt", r * 1.20, 0.014, pn(pt, ang, 0.0, 0.006, 0.0), "M_Steel_Dark",
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=segs, bevel=0.0))
    parts.append(add_cyl(f"{name}_Body", r, depth, pn(pt, ang, 0.0, 0.010 + depth * 0.5, 0.0), body,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=segs, bevel=0.0))
    cap_dy = 0.010 + depth + 0.004
    parts.append(add_cyl(f"{name}_Cap", r * 0.74, 0.012, pn(pt, ang, 0.0, cap_dy, 0.0), cap,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=segs, bevel=0.0))
    parts.append(add_box(f"{name}_Ptr", (0.007, 0.006, r * 0.84),
                         pn(pt, ang, math.sin(roll) * r * 0.48, cap_dy + 0.010, math.cos(roll) * r * 0.48),
                         "M_White", rot=(ang, roll, 0.0), bevel=0.0))


def _lamp_fast(parts, name, pt, ang=0.0, r=0.011, mat="E_Amber", bezel="M_Steel_Dark"):
    """Small panel indicator lamp in a 6-sided collar."""
    parts.append(add_cyl(f"{name}_Collar", r * 1.55, 0.014, pn(pt, ang, 0.0, 0.005, 0.0), bezel,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=6, bevel=0.0))
    parts.append(add_sphere(f"{name}_Bulb", r, pn(pt, ang, 0.0, 0.014, 0.0), mat, subdiv=1))


def _gauge_fast(parts, name, pt, ang=0.0, r=0.045, rim="M_Steel_Light", face="M_Sheet",
                needle="M_RedPaint", roll=0.45):
    """Round analog moving-coil meter (lightweight: 10-sided case, 12x4 rim torus, 2 ticks)."""
    parts.append(add_cyl(f"{name}_Case", r * 1.02, 0.030, pn(pt, ang, 0.0, 0.004, 0.0), "M_Steel_Dark",
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=10, bevel=0.0))
    parts.append(add_torus(f"{name}_Rim", r, r * 0.15, pn(pt, ang, 0.0, 0.018, 0.0), rim,
                           rot=(ang + PI * 0.5, 0.0, 0.0), major_segs=12, minor_segs=4))
    parts.append(add_cyl(f"{name}_Face", r * 0.86, 0.012, pn(pt, ang, 0.0, 0.021, 0.0), face,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=8, bevel=0.0))
    nl = r * 0.60
    parts.append(add_box(f"{name}_Needle", (0.006, 0.005, nl),
                         pn(pt, ang, -math.sin(roll) * nl * 0.55, 0.030, math.cos(roll) * nl * 0.55), needle,
                         rot=(ang, roll, 0.0), bevel=0.0))
    parts.append(add_cyl(f"{name}_Hub", r * 0.16, 0.012, pn(pt, ang, 0.0, 0.031, 0.0), "M_Steel_Dark",
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=6, bevel=0.0))
    for k, tk in enumerate((-0.74, 0.74)):
        parts.append(add_box(f"{name}_Tick{k}", (0.005, 0.004, r * 0.16),
                             pn(pt, ang, math.sin(tk) * r * 0.62, 0.028, math.cos(tk) * r * 0.62), "M_Black",
                             rot=(ang, tk, 0.0), bevel=0.0))


def _handset_fast(parts, name, c, s=0.60, mat="M_Black", cap="M_Steel_Dark"):
    """Old bakelite telephone handset (8-sided cups + caps, 6-sided curved grip)."""
    cx, cy, cz = c
    for k, dz in enumerate((-0.155 * s, 0.155 * s)):
        parts.append(add_cyl(f"{name}_Cup{k}", 0.052 * s, 0.060 * s, (cx, cy, cz + dz), mat,
                             rot=(PI * 0.5, 0.0, 0.0), segs=8, bevel=0.0))
        parts.append(add_cyl(f"{name}_Cap{k}", 0.040 * s, 0.022 * s, (cx + 0.024 * s, cy, cz + dz), cap,
                             rot=(0.0, 0.0, PI * 0.5), segs=8, bevel=0.0))
    parts.append(add_tube(f"{name}_Grip", [(cx, cy, cz - 0.135 * s), (cx + 0.055 * s, cy, cz - 0.09 * s),
                                           (cx + 0.070 * s, cy, cz), (cx + 0.055 * s, cy, cz + 0.09 * s),
                                           (cx, cy, cz + 0.135 * s)],
                          [0.030 * s, 0.028 * s, 0.026 * s, 0.028 * s, 0.030 * s], mat, sides=6, samples=2))


def _reel_fast(parts, name, pt, ang=0.0, R=0.15, tape="M_Khaki", flange="M_Steel_Light", hub="M_Steel_Dark",
               spokes=3, roll0=0.0, pack_segs=14, flange_segs=16, hub_segs=8):
    """Reel-to-reel tape spool (unbeveled flat flanges / tape pack / hub / dark spokes)."""
    parts.append(add_cyl(f"{name}_Pack", R * 0.74, 0.032, pn(pt, ang, 0.0, 0.010, 0.0), tape,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=pack_segs, bevel=0.0))
    parts.append(add_cyl(f"{name}_Flange", R, 0.014, pn(pt, ang, 0.0, 0.032, 0.0), flange,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=flange_segs, bevel=0.0))
    parts.append(add_cyl(f"{name}_Hub", R * 0.30, 0.022, pn(pt, ang, 0.0, 0.044, 0.0), hub,
                         rot=(ang + PI * 0.5, 0.0, 0.0), segs=hub_segs, bevel=0.0))
    for k in range(spokes):
        roll = roll0 + k * TAU / spokes
        parts.append(add_box(f"{name}_Spoke{k}", (0.016, 0.008, R * 0.42),
                             pn(pt, ang, math.sin(roll) * R * 0.55, 0.043, math.cos(roll) * R * 0.55), "M_Black",
                             rot=(ang, roll, 0.0), bevel=0.0))


def _streak_local(name, angle_deg, r, z_top, length, width=0.06, thick=0.02, mat="M_Rust", seed=0):
    """Rust drip on a cylinder / fascia at world angle (built +Y-facing then rotated)."""
    st = [add_streak(name, (0.0, r, z_top), length, width=width, thick=thick, mat=mat, seed=seed)]
    _turn(st, angle_deg)
    return st[0]


# ---------------------------------------------------------------------------
# Ring_Desk - circular console desk ring
# ---------------------------------------------------------------------------

def _ring_desk():
    p = []
    # structural ring shells (raw annulus bands, 48 segs)
    p.append(_annulus("RingKick", 1.22, 2.67, 0.0, 0.12, "M_Concrete_Dark", segs=24))
    p.append(_annulus("RingDeck", R_IN, R_OUT, 0.98, DESK_Z, "M_Gunmetal", segs=24))
    p.append(_annulus("RingOuterWall", 2.50, 2.57, 0.14, 0.98, "M_Gunmetal", segs=24))
    p.append(_annulus("RingInnerWall", 1.25, 1.33, 0.13, 0.98, "M_Steel_Dark", segs=24))
    p.append(_annulus("RingOuterLip", 2.54, 2.61, 0.93, 1.035, "M_Steel_Dark", segs=24))

    # 16 outer deck plates (bolted segments) + 16 radial seam ribs
    plate_mats = ["M_Olive_Drab", "M_Gunmetal_Light", "M_Gunmetal_Light", "M_Steel_Dark"]
    for k in range(16):
        a = 11.25 + k * 22.5
        p.append(_tbox(f"DeckPlate{k}", 2.255, a, 0.78, 0.60, 1.093, plate_mats[k % 4], bevel=0.016, h=0.03))
        # small riveted patch / chipped-paint plate on a few segments
        if k % 4 == 1:
            p.append(_tbox(f"DeckPatch{k}", 2.34, a + 4.0, 0.16, 0.10, 1.111, "M_Bare", bevel=0.0, h=0.012))
        elif k % 4 == 3:
            p.append(_tbox(f"DeckTape{k}", 2.16, a - 5.0, 0.22, 0.05, 1.109, "M_Khaki", bevel=0.0, h=0.006))
    for k in range(16):
        a = k * 22.5
        p.append(_tbox(f"DeckSeam{k}", 1.92, a, 0.055, 1.30, 1.088, "M_Steel_Dark", bevel=0.0, h=0.022))
    bolt_pts = []
    for k in range(16):
        a = math.radians(11.25 + k * 22.5)
        rr = 2.44 if k % 2 == 0 else 2.07
        bolt_pts.append((math.cos(a) * rr, math.sin(a) * rr, 1.116))
    p.append(bolts("DeckBolts", bolt_pts, "Z", radius=0.022, height=0.018, material="M_Bare"))

    # 8 inner service hatches on the open deck around the core
    for k in range(8):
        a = 22.5 + k * 45.0
        p.append(_tbox(f"InnerHatch{k}", 1.63, a, 0.42, 0.52, 1.088, "M_Gunmetal_Light" if k % 2 == 0 else "M_Steel_Dark",
                       bevel=0.0, h=0.022))
        if k % 2 == 0:
            p.append(_tbox(f"InnerHatchStripe{k}", 1.78, a, 0.10, 0.05, 1.101, "M_Amber", bevel=0.0, h=0.008))

    # 16 outer fascia bay panels (alternating paint) + buttress ribs between them
    bay_mats = ["M_Olive_Drab", "M_Gunmetal_Light", "M_Gunmetal_Light", "M_Steel_Dark"]
    for k in range(16):
        a = 11.25 + k * 22.5
        p.append(_tbox(f"FasciaBay{k}", 2.545, a, 0.56, 0.075, 0.60, bay_mats[k % 4], bevel=0.016, h=0.62))
    for k in range(16):
        a = k * 22.5
        p.append(_tbox(f"FasciaRib{k}", 2.56, a, 0.075, 0.10, 0.58, "M_Steel_Dark", bevel=0.0, h=0.78))

    # bay details: 4 louver bays (k % 4 == 0), 4 hazard bays (k % 4 == 1), 4 stencil bays (k % 4 == 2)
    for k in range(16):
        a = 11.25 + k * 22.5
        tb = []
        if k % 4 == 0:
            _louver_fast(tb, f"BayLouver{k}", (0.0, 2.585, 0.62), 0.0, 0.40, 0.34, slats=4, dy=0.0, depth=0.05,
                         frame="M_Steel_Dark", slat="M_Gunmetal_Light", backing="M_Black", bar=0.022)
        elif k % 4 == 1:
            tb.append(add_box(f"BayHazBase{k}", (0.44, 0.018, 0.16), (0.0, 2.59, 0.34), "M_Black", bevel=0.0))
            for si, sx in enumerate((-0.15, 0.0, 0.15)):
                tb.append(add_box(f"BayHazStripe{k}_{si}", (0.085, 0.012, 0.175), (sx, 2.598, 0.34), "M_Amber",
                                  rot=(0.0, 0.62, 0.0), bevel=0.0))
            tb.append(add_box(f"BayHazPlate{k}", (0.30, 0.016, 0.10), (0.0, 2.59, 0.62), "M_Steel_Dark", bevel=0.0))
            stencil_row(tb, f"BayHazStencil{k}", (0.0, 2.592, 0.62), 0.0, 0.013, -0.115, 0.0,
                        [(0.0, 0.06), (0.075, 0.025), (0.115, 0.05), (0.175, 0.02), (0.205, 0.045)], h=0.026, thick=0.007)
        elif k % 8 == 2:
            tb.append(add_box(f"BayStencilPlate{k}", (0.38, 0.018, 0.13), (0.0, 2.59, 0.68), "M_Steel_Dark", bevel=0.0))
            stencil_row(tb, f"BayStencilTop{k}", (0.0, 2.592, 0.70), 0.0, 0.014, -0.15, 0.0,
                        [(0.0, 0.045), (0.062, 0.050), (0.130, 0.036), (0.186, 0.042), (0.246, 0.028)],
                        h=0.034, thick=0.008)
            stencil_row(tb, f"BayStencilBot{k}", (0.0, 2.592, 0.645), 0.0, 0.014, -0.12, 0.0,
                        [(0.0, 0.066), (0.085, 0.03), (0.132, 0.050), (0.20, 0.028)], h=0.022, thick=0.006)
        if tb:
            _turn(tb, a)
            p.extend(tb)

    # inner wall: 8 ribs + 4 bolted access panels with cable pass-through slots
    for k in range(8):
        a = k * 45.0
        p.append(_tbox(f"InnerRib{k}", 1.335, a, 0.07, 0.10, 0.58, "M_Steel_Dark", bevel=0.0, h=0.62))
    for k in (0, 2):
        a = 45.0 + k * 90.0
        tb = []
        tb.append(add_box(f"InnerPanel{k}", (0.46, 0.055, 0.46), (0.0, 1.325, 0.60), "M_Gunmetal_Light",
                          rot=(0.0, 0.0, 0.0), bevel=0.014))
        tb.append(add_box(f"InnerPanelSlot{k}", (0.30, 0.02, 0.045), (0.0, 1.352, 0.66), "M_Black", bevel=0.0))
        for sy in (-1.0, 1.0):
            tb.append(add_box(f"InnerPanelBolt{k}_{sy}", (0.035, 0.014, 0.035), (sy * 0.18, 1.356, 0.45), "M_Bare", bevel=0.0))
        _turn(tb, a)
        p.extend(tb)

    # rust drips on the fascia (between bays) + moss/lichen/puddles at the base
    for i, (ang, zt, ln) in enumerate(((28.0, 0.86, 0.46), (118.0, 0.84, 0.38), (202.0, 0.88, 0.50),
                                       (292.0, 0.85, 0.40))):
        p.append(_streak_local(f"RingRust{i}", ang, 2.585, zt, ln, width=0.065, thick=0.022,
                               mat="M_Rust" if i % 2 == 0 else "M_Rust_Dark", seed=40 + i))
    moss_specs = [(18.0, "M_Moss_Dark", 501), (74.0, "M_Moss", 502), (136.0, "M_Lichen", 503),
                  (198.0, "M_Moss_Dark", 505), (256.0, "M_Moss", 506), (316.0, "M_Lichen", 507)]
    for i, (ang, mat, seed) in enumerate(moss_specs):
        a = math.radians(ang)
        rr = 2.56 + 0.03 * (i % 2)
        p.append(add_clump(f"BaseMoss{i}", (math.cos(a) * rr, math.sin(a) * rr, 0.11),
                           (0.24, 0.16, 0.15), mat, seed=seed, rot=(0.0, 0.0, a), blobs=2))
    for i, (ang, rx, ry, mat) in enumerate(((38.0, 0.18, 0.11, "M_Slime"), (142.0, 0.17, 0.10, "M_Puddle"),
                                            (232.0, 0.19, 0.11, "M_Slime"), (318.0, 0.16, 0.10, "M_Puddle"))):
        a = math.radians(ang)
        p.append(add_puddle(f"BasePuddle{i}", (math.cos(a) * 2.70, math.sin(a) * 2.70, 0.006), rx, ry, mat,
                            seed=520 + i, rot_z=a))
    join(p, "Ring_Desk", pivot=(0.0, 0.0, 0.0))


# ---------------------------------------------------------------------------
# Terminals - four outward-facing operator workstations
# ---------------------------------------------------------------------------

_T_VARIANTS = [
    {"tag": "A", "lamps": ("E_Green", "E_Amber", "E_Red"), "toggles": (True, False, True), "gauge": 0.50,
     "knobs": (0.40, -0.60), "ui_rows": 3, "key_amber": (5, 15)},
    {"tag": "B", "lamps": ("E_Amber", "E_Green", "E_Amber"), "toggles": (False, True, False), "gauge": -0.35,
     "knobs": (-0.30, 0.55), "ui_rows": 2, "key_amber": (3, 13)},
    {"tag": "C", "lamps": ("E_Red", "E_Amber", "E_Green"), "toggles": (True, True, False), "gauge": 0.72,
     "knobs": (0.65, 0.10), "ui_rows": 3, "key_amber": (7, 17)},
    {"tag": "D", "lamps": ("E_Green", "E_Red", "E_Amber"), "toggles": (False, False, True), "gauge": 0.15,
     "knobs": (-0.55, 0.35), "ui_rows": 2, "key_amber": (1, 11)},
]


def _terminal_parts(v, vi):
    tag = v["tag"]
    P = f"T{tag}"
    t = []
    # ---- base plinth + sloped control deck sitting on the ring --------------------------------
    t.append(add_box(f"{P}_Base", (1.04, 0.90, 0.07), (0.0, 2.02, 1.135), "M_Gunmetal_Light", bevel=0.018))
    t.append(add_box(f"{P}_BaseSkirt", (1.00, 0.06, 0.045), (0.0, 2.475, 1.115), "M_Steel_Dark", bevel=0.0))
    t.append(add_box(f"{P}_Deck", (0.98, 0.40, 0.06), (0.0, 1.845, 1.235), "M_Steel_Dark",
                     rot=(-0.16, 0.0, 0.0), bevel=0.016))
    c_deck = (0.0, 1.845, 1.264)
    ang_deck = PI * 0.5 - 0.16

    # chunky key bank (8 cols x 3 rows) on the left of the deck
    _keys_fast(t, f"{P}_Key", c_deck, ang_deck, 8, 3, 0.056, 0.056, x0=-0.19, dz0=0.01, dy=0.0, keys="M_White",
               alt="M_Steel_Dark", alt_idx=(0, 7, 16, 23), ambers=v["key_amber"], amber_mat="M_Amber",
               key_size=(0.044, 0.022, 0.040), slab=0.032, slab_mat="M_Steel_Dark")

    # right-hand control pod on the deck: toggles (far), knobs + gauge (mid), 3 dim lamps (near)
    for k, x in enumerate((0.165, 0.255, 0.350)):
        pt = pn(c_deck, ang_deck, x, 0.0, 0.112)
        _toggle_fast(t, f"{P}_Toggle{k}", pt, ang_deck, up=v["toggles"][k], s=0.92)
        if k < 2:
            toggle_guard(t, f"{P}_Guard{k}", pt, ang_deck, w=0.066, h=0.058, mat="M_Bare", r=0.0055)
    _knob_fast(t, f"{P}_Knob0", pn(c_deck, ang_deck, 0.155, 0.0, 0.015), ang_deck, r=0.028, depth=0.032,
               body="M_Rubber", cap="M_Steel_Light", roll=v["knobs"][0], segs=8)
    _knob_fast(t, f"{P}_Knob1", pn(c_deck, ang_deck, 0.250, 0.0, 0.015), ang_deck, r=0.026, depth=0.030,
               body="M_Black", cap="M_Steel_Light", roll=v["knobs"][1], segs=8)
    _gauge_fast(t, f"{P}_Gauge", pn(c_deck, ang_deck, 0.378, 0.0, 0.015), ang_deck, r=0.038, roll=v["gauge"])
    for k, x in enumerate((0.135, 0.205, 0.275)):
        _lamp_fast(t, f"{P}_Lamp{k}", pn(c_deck, ang_deck, x, 0.0, -0.095), ang_deck, r=0.011,
                   mat=v["lamps"][k], bezel="M_Steel_Dark")

    # ---- monitor housing + recessed CRT (Screen) ----------------------------------------------
    t.append(add_box(f"{P}_MonSkirt", (0.80, 0.34, 0.10), (0.0, 2.24, 1.205), "M_Steel_Dark", bevel=0.0))
    t.append(add_box(f"{P}_MonBody", (0.74, 0.34, 0.46), (0.0, 2.25, 1.45), "M_Gunmetal", bevel=0.025))
    for sx in (-1.0, 1.0):
        t.append(add_box(f"{P}_MonCheek{sx}", (0.06, 0.40, 0.50), (sx * 0.40, 2.24, 1.45), "M_Olive_Drab",
                         bevel=0.016))
    t.append(add_box(f"{P}_MonHood", (0.88, 0.48, 0.06), (0.0, 2.30, 1.705), "M_Gunmetal_Light",
                     rot=(0.10, 0.0, 0.0), bevel=0.018))
    crt(t, f"{P}_CRT", (0.0, 2.42, 1.45), 0.16, 0.52, 0.34, bar=0.055, depth=0.075, dy=0.0,
        bezel="M_Gunmetal_Light", inner="M_Steel_Dark", glass="M_DarkGlass", screen="Screen",
        glass_t=0.026, screen_inset=0.028, ui_rows=v["ui_rows"], rivets=False, corner=False, hood=False)

    # ---- side card reader (+X) with slot, tiny lamp, paper card stub ---------------------------
    t.append(add_box(f"{P}_CardBox", (0.12, 0.22, 0.20), (0.475, 2.16, 1.34), "M_Steel_Dark", bevel=0.014))
    t.append(add_box(f"{P}_CardFace", (0.085, 0.02, 0.14), (0.475, 2.272, 1.34), "M_Steel", bevel=0.0))
    t.append(add_box(f"{P}_CardSlot", (0.075, 0.014, 0.016), (0.475, 2.283, 1.352), "M_Black", bevel=0.0))
    t.append(add_box(f"{P}_Card", (0.060, 0.010, 0.085), (0.475, 2.290, 1.395), "M_Khaki", bevel=0.0))
    _lamp_fast(t, f"{P}_CardLamp", (0.475, 2.278, 1.288), 0.0, r=0.011, mat="E_Amber", bezel="M_Steel_Dark")

    # ---- side bakelite handset (-X) + coiled cord down to the deck ------------------------------
    t.append(add_box(f"{P}_Cradle", (0.06, 0.20, 0.42), (-0.445, 2.16, 1.40), "M_Steel_Dark", bevel=0.014))
    t.append(add_box(f"{P}_CradleHook", (0.05, 0.07, 0.05), (-0.492, 2.13, 1.40), "M_Steel_Dark", bevel=0.0))
    _handset_fast(t, f"{P}_Handset", (-0.500, 2.13, 1.40), s=0.60, mat="M_Black", cap="M_Steel_Dark")
    coil_cord(t, f"{P}_Cord", (-0.50, 2.135, 1.31), (-0.465, 1.83, 1.24), turns=3, coil_r=0.020, tube_r=0.006,
              mat="M_Rubber", sides=4, samples=1, phase=0.3)

    # rear monitor cable looping down to the deck
    t.append(add_tube(f"{P}_MonCable", [(0.24, 2.12, 1.34), (0.31, 2.02, 1.25), (0.36, 1.86, 1.22),
                                        (0.30, 1.76, 1.24)], 0.022, "M_Rubber", sides=5, samples=2))

    # ---- fascia stencil plate on the ring face below this terminal ------------------------------
    t.append(add_box(f"{P}_StencilPlate", (0.46, 0.025, 0.16), (0.0, 2.625, 0.74), "M_Steel_Dark", bevel=0.0))
    stencil_row(t, f"{P}_StencilTop", (0.0, 2.625, 0.765), 0.0, 0.018, -0.185, 0.0,
                [(0.0, 0.050), (0.062, 0.022), (0.096, 0.044), (0.152, 0.020), (0.186, 0.036), (0.232, 0.038),
                 (0.284, 0.030)][:6], h=0.042, thick=0.008)
    stencil_row(t, f"{P}_StencilBot", (0.0, 2.625, 0.705), 0.0, 0.018, -0.185, 0.0,
                [(0.0, 0.060), (0.074, 0.028), (0.116, 0.050), (0.180, 0.022), (0.214, 0.030)], h=0.026, thick=0.007)
    t.append(add_box(f"{P}_StencilAmber", (0.050, 0.022, 0.130), (0.285, 2.620, 0.74), "M_Amber", bevel=0.0))

    # rust drip near the terminal's outer foot (alternating sides / two terminals only)
    if vi % 2 == 0:
        t.append(add_streak(f"{P}_RustDrip", (0.44 if vi == 0 else -0.44, 2.585, 0.88), 0.36,
                            width=0.055, thick=0.020, mat="M_Rust" if vi == 0 else "M_Rust_Dark", seed=60 + vi))
    return t


def _terminals():
    for vi, ang in enumerate(TERM_ANGLES):
        v = _T_VARIANTS[vi]
        t = _terminal_parts(v, vi)
        _turn(t, ang)
        a = math.radians(ang)
        join(t, f"Terminal_{v['tag']}", pivot=(math.cos(a) * TERM_R, math.sin(a) * TERM_R, 0.0))


# ---------------------------------------------------------------------------
# Core_Column + Core_TapeBay
# ---------------------------------------------------------------------------

def _core_shell(c):
    # stepped plinth (inside the ring hole / trench)
    c.append(add_cyl("CorePlinth", 1.24, 0.26, (0.0, 0.0, 0.13), "M_Gunmetal", segs=16, bevel=0.030))
    c.append(add_cyl("CorePlinthStep", 1.09, 0.20, (0.0, 0.0, 0.36), "M_Olive_Drab", segs=16, bevel=0.024))
    c.append(add_torus("CorePlinthBand", 1.20, 0.028, (0.0, 0.0, 0.255), "M_Steel_Dark", major_segs=20,
                       minor_segs=4))
    # faded hazard tabs around the step (visible in the trench from above)
    for k in range(10):
        a = 18.0 + k * 36.0
        c.append(_tbox(f"CorePlinthHaz{k}", 1.10, a, 0.26, 0.025, 0.375, "M_Amber" if k % 2 == 0 else "M_Black",
                       bevel=0.0, h=0.075))

    # main drum + bands + upper drum (the stacked mainframe spire continues above z 2.45)
    c.append(add_cyl("CoreDrum", 0.84, 1.62, (0.0, 0.0, 1.22), "M_Gunmetal", segs=16, bevel=0.030))
    c.append(add_cyl("CoreBandLow", 0.875, 0.09, (0.0, 0.0, 0.56), "M_Steel_Dark", segs=16, bevel=0.012))
    c.append(add_cyl("CoreBandMid", 0.872, 0.085, (0.0, 0.0, 1.265), "M_Gunmetal_Light", segs=16, bevel=0.010))
    c.append(add_cyl("CoreBandTop", 0.895, 0.10, (0.0, 0.0, 1.99), "M_Steel_Dark", segs=16, bevel=0.012))
    c.append(add_cyl("CoreUpper", 0.72, 0.42, (0.0, 0.0, 2.24), "M_Olive_Drab", segs=16, bevel=0.022))
    c.append(add_torus("CoreUpperRing", 0.735, 0.028, (0.0, 0.0, 2.045), "M_Steel_Dark", major_segs=18,
                       minor_segs=4))
    # faded hazard band around the upper drum
    for k in range(12):
        a = 15.0 + k * 30.0
        c.append(_tbox(f"CoreUpperHaz{k}", 0.728, a, 0.22, 0.024, 2.385, "M_Amber" if k % 2 == 0 else "M_Black",
                       bevel=0.0, h=0.065))

    # junction conduits + clamps at 0/90/180/270 deg (between the face modules)
    for ang in CABLE_ANGLES:
        tb = []
        for sx, mat, rr in ((-0.070, "M_Steel_Dark", 0.040), (0.070, "M_Copper", 0.034)):
            tb.append(add_tube(f"Conduit{int(ang)}_{sx}", [(sx, 0.885, 0.84), (sx * 1.04, 0.885, 1.44),
                                                           (sx, 0.885, 2.02)], rr, mat, sides=6, samples=2))
        for cz in (0.98, 1.92):
            tb.append(add_box(f"ConduitClamp{int(ang)}_{cz}", (0.25, 0.10, 0.055), (0.0, 0.885, cz), "M_Steel_Dark",
                              bevel=0.0))
        _turn(tb, ang)
        c.extend(tb)

    # rust streaks + moss/lichen on the core
    for i, (ang, zt, ln, mat) in enumerate(((70.0, 1.95, 0.46, "M_Rust"), (108.0, 1.80, 0.34, "M_Rust_Dark"),
                                            (250.0, 1.95, 0.42, "M_Rust"), (288.0, 1.78, 0.30, "M_Rust_Dark"))):
        c.append(_streak_local(f"CoreRust{i}", ang, 0.848, zt, ln, width=0.07, thick=0.024, mat=mat, seed=70 + i))
    for i, (ang, rr, zz, mat, seed) in enumerate(((100.0, 1.03, 0.47, "M_Moss_Dark", 601),
                                                  (176.0, 0.99, 0.47, "M_Moss", 602),
                                                  (264.0, 1.02, 0.47, "M_Lichen", 603),
                                                  (338.0, 0.98, 0.47, "M_Moss_Dark", 604))):
        a = math.radians(ang)
        c.append(add_clump(f"CoreMoss{i}", (math.cos(a) * rr, math.sin(a) * rr, zz), (0.17, 0.13, 0.09), mat,
                           seed=seed, rot=(0.0, 0.0, a), blobs=2))
    c.append(add_clump("CoreLedgeMoss", (0.38, 0.38, 2.455), (0.17, 0.13, 0.05), "M_Lichen", seed=605,
                       rot=(0.0, 0.0, 0.78), blobs=2))


def _rack_module(angle, idx, c):
    """Vacuum-tube bank + relay/breaker rack face module (into Core_Column)."""
    m = []
    P = f"Rack{'L' if idx == 0 else 'R'}"
    # protruding rack cabinet
    m.append(add_box(f"{P}_Body", (0.66, 0.26, 1.06), (0.0, 0.82, 1.45), "M_Gunmetal_Light", bevel=0.022))
    m.append(add_box(f"{P}_Cap", (0.70, 0.30, 0.05), (0.0, 0.82, 1.995), "M_Olive_Drab", bevel=0.012))
    # top stencil strip
    m.append(add_box(f"{P}_TopPlate", (0.36, 0.022, 0.065), (0.0, 0.958, 1.94), "M_Steel_Dark", bevel=0.0))
    stencil_row(m, f"{P}_TopStencil", (0.0, 0.958, 1.94), 0.0, 0.014, -0.145, 0.0,
                [(0.0, 0.056), (0.068, 0.030), (0.110, 0.050), (0.174, 0.036)], h=0.026, thick=0.007)
    # tube-bank window: dark cavity + steel frame + 6 big glass tubes with dim warm/teal filaments
    m.append(add_box(f"{P}_TubeCavity", (0.54, 0.03, 0.30), (0.0, 0.955, 1.755), "M_Black", bevel=0.0))
    m.append(add_box(f"{P}_FrameT", (0.60, 0.035, 0.034), (0.0, 0.966, 1.922), "M_Steel_Dark", bevel=0.0))
    m.append(add_box(f"{P}_FrameB", (0.60, 0.035, 0.034), (0.0, 0.966, 1.588), "M_Steel_Dark", bevel=0.0))
    for sx in (-1.0, 1.0):
        m.append(add_box(f"{P}_FrameS{sx}", (0.034, 0.035, 0.30), (sx * 0.283, 0.966, 1.755), "M_Steel_Dark",
                         bevel=0.0))
    tube_xs = (-0.140, 0.140)
    for row, tz in enumerate((1.672, 1.828)):
        for col, tx in enumerate(tube_xs):
            ti = row * 2 + col
            glow_mat = "E_Warm" if ti != 3 else "E_Teal"
            m.append(add_cyl(f"{P}_TubeBase{ti}", 0.051, 0.042, (tx, 0.985, tz - 0.060), "M_Steel_Dark", segs=8))
            m.append(add_cyl(f"{P}_TubeGlass{ti}", 0.046, 0.100, (tx, 0.985, tz - 0.005), "M_Glass", segs=8,
                             radius_top=0.038))
            m.append(add_cyl(f"{P}_TubeGlow{ti}", 0.020, 0.092, (tx, 0.985, tz - 0.002), glow_mat, segs=6))
    # gauge + lamp strip
    _gauge_fast(m, f"{P}_GaugeL", (-0.180, 0.95, 1.515), 0.0, r=0.048, roll=0.45 + 0.35 * idx)
    _gauge_fast(m, f"{P}_GaugeR", (0.180, 0.95, 1.515), 0.0, r=0.042, roll=-0.50 + 0.20 * idx)
    _lamp_fast(m, f"{P}_Lamp0", (-0.040, 0.95, 1.515), 0.0, r=0.011, mat="E_Teal", bezel="M_Steel_Dark")
    _lamp_fast(m, f"{P}_Lamp1", (0.040, 0.95, 1.515), 0.0, r=0.011, mat="E_Amber", bezel="M_Steel_Dark")
    # breaker panel + 3 lever breakers
    m.append(add_box(f"{P}_BreakerPlate", (0.50, 0.022, 0.15), (0.0, 0.958, 1.40), "M_Steel_Dark", bevel=0.008))
    for k, bx in enumerate((-0.15, 0.0, 0.15)):
        up = (k != 2)
        m.append(add_box(f"{P}_BreakerBase{k}", (0.075, 0.030, 0.085), (bx, 0.972, 1.40), "M_Black", bevel=0.0))
        m.append(add_box(f"{P}_BreakerLever{k}", (0.032, 0.080, 0.034), (bx, 0.994, 1.415 if up else 1.385),
                         "M_Bare" if k != 1 else "M_Amber", rot=(-0.52 if up else 0.55, 0.0, 0.0), bevel=0.0))
    # louver vent at the bottom
    _louver_fast(m, f"{P}_Louver", (0.0, 0.952, 1.14), 0.0, 0.46, 0.20, slats=3, dy=0.0, depth=0.042,
                 frame="M_Steel_Dark", slat="M_Gunmetal_Light", backing="M_Black", bar=0.020)
    _turn(m, angle)
    c.extend(m)


def _reel_nodes(reels, start_idx, parent_ob):
    """Join collected reel part lists into TapeReel_<n> child nodes.

    Each reel (parts, local centre pt, face angle deg) is authored in the face-local frame (+Y = normal).
    The mesh is rotated into world by Rz(angle - 90) and the node gets the same orientation, so the node's
    LOCAL Z AXIS is the reel spin axis / normal (the reel face points along local -Z, radially outward
    in Godot; spin with rotation.z += w * dt).
    """
    n = start_idx
    for parts, pt, angle in reels:
        rot = Matrix.Rotation(math.radians(angle - 90.0), 4, "Z")
        for ob in parts:
            ob.data.transform(rot)
        piv = rot @ Vector(pt)
        ob = join(parts, f"TapeReel_{n}", pivot=tuple(piv))
        set_orient(ob, math.radians(angle - 90.0))
        parent_to(ob, parent_ob)
        n += 1
    return n


def _tape_module(angle, idx, tb, reels):
    """Reel-to-reel tape drive cabinet module (cabinet shell into Core_TapeBay, reels into `reels`)."""
    m = []
    P = f"Tape{'L' if idx == 0 else 'R'}"
    m.append(add_box(f"{P}_Body", (0.66, 0.30, 1.10), (0.0, 0.82, 1.46), "M_Olive_Drab", bevel=0.022))
    m.append(add_box(f"{P}_Lid", (0.70, 0.34, 0.055), (0.0, 0.82, 2.00), "M_Gunmetal_Light", bevel=0.014))
    m.append(add_box(f"{P}_FacePlate", (0.56, 0.03, 0.78), (0.0, 0.975, 1.56), "M_Steel_Dark", bevel=0.0))
    # two big flanged tape reels -> TapeReel_0..3 (children of Core_TapeBay)
    for k, sx in enumerate((-0.162, 0.162)):
        rp = []
        _reel_fast(rp, f"{P}_Reel{k}", (sx, 0.99, 1.735), 0.0, R=0.150, tape="M_Khaki", flange="M_Steel_Light",
                   hub="M_Steel_Dark", spokes=3, roll0=0.5 + 0.8 * k + 0.4 * idx)
        reels.append((rp, (sx, 0.99, 1.735), angle))
    # tape ribbon running down to the read head + capstan rollers
    for sx in (-1.0, 1.0):
        m.append(add_box(f"{P}_Ribbon{sx}", (0.014, 0.006, 0.16), (sx * 0.060, 0.998, 1.545),
                         "M_Khaki", rot=(0.0, sx * 0.16, 0.0), bevel=0.0))
    m.append(add_box(f"{P}_HeadBlock", (0.26, 0.06, 0.10), (0.0, 1.00, 1.455), "M_Steel_Light", bevel=0.012))
    m.append(add_box(f"{P}_HeadWindow", (0.15, 0.012, 0.032), (0.0, 1.030, 1.455), "M_Black", bevel=0.0))
    for sx in (-1.0, 1.0):
        m.append(add_cyl(f"{P}_Capstan{sx}", 0.030, 0.055, (sx * 0.148, 1.005, 1.455), "M_Steel_Dark",
                         rot=(PI * 0.5, 0.0, 0.0), segs=8, bevel=0.0))
    # control strip: stencil plate + 2 dim lamps + knob
    m.append(add_box(f"{P}_StripPlate", (0.30, 0.02, 0.075), (0.0, 0.994, 1.30), "M_Steel_Dark", bevel=0.0))
    stencil_row(m, f"{P}_StripStencil", (0.0, 0.994, 1.30), 0.0, 0.013, -0.115, 0.0,
                [(0.0, 0.030), (0.045, 0.048), (0.105, 0.026), (0.155, 0.034), (0.200, 0.030)], h=0.028, thick=0.007)
    _lamp_fast(m, f"{P}_LampA", (-0.255, 0.99, 1.30), 0.0, r=0.011, mat="E_Amber", bezel="M_Steel_Dark")
    _lamp_fast(m, f"{P}_LampB", (0.255, 0.99, 1.30), 0.0, r=0.011, mat="E_Green", bezel="M_Steel_Dark")
    _knob_fast(m, f"{P}_Knob", (-0.255, 0.99, 1.415), 0.0, r=0.024, depth=0.028, body="M_Rubber",
               cap="M_Steel_Light", roll=0.4, segs=8)
    # bottom louver + handle
    _louver_fast(m, f"{P}_Louver", (0.0, 0.978, 1.135), 0.0, 0.44, 0.13, slats=2, dy=0.0, depth=0.036,
                 frame="M_Steel_Dark", slat="M_Gunmetal_Light", backing="M_Black", bar=0.018)
    m.append(add_box(f"{P}_Latch", (0.11, 0.035, 0.040), (0.0, 1.005, 1.125), "M_Bare", bevel=0.0))
    _turn(m, angle)
    tb.extend(m)


def _core_tower():
    c = []
    tb = []
    reels = []
    _core_shell(c)
    for idx, ang in enumerate(RACK_ANGLES):
        _rack_module(ang, idx, c)
    for idx, ang in enumerate(TAPE_ANGLES):
        _tape_module(ang, idx, tb, reels)
    join(c, "Core_Column", pivot=(0.0, 0.0, 0.0))
    tb_ob = join(tb, "Core_TapeBay", pivot=(0.0, 0.0, 0.0))
    _reel_nodes(reels, 0, tb_ob)


# ---------------------------------------------------------------------------
# Core_Spire + CeilingJunction - stacked 1970s mainframe cabinets up to the 5.0 m ceiling
# ---------------------------------------------------------------------------

SPIRE_TIERS = (2.80, 3.47, 4.14)   # tier centres; cabinets are 1.12 x 0.46 x 0.64, front face at local y 0.95
SPIRE_CAB_Y = 0.72
SPIRE_FRONT_Y = 0.95
CEILING_Z = 5.00


def _spire_tape_face(angle, idx, sp, reels):
    """Stacked reel-to-reel tape drive cabinets (tiers 0 & 1) + vented server door (tier 2).

    The 8 big spire reels are collected in `reels` and exported as TapeReel_4..11 (children of Core_Spire).
    """
    m = []
    P = f"SpireTape{idx}"
    for t, tz in enumerate(SPIRE_TIERS[:2]):
        m.append(add_box(f"{P}{t}_Panel", (1.00, 0.02, 0.56), (0.0, 0.962, tz), "M_Steel_Dark", bevel=0.0))
        for k, sx in enumerate((-0.245, 0.245)):
            rp = []
            _reel_fast(rp, f"{P}{t}_Reel{k}", (sx, 0.975, tz + 0.065), 0.0, R=0.178, tape="M_Khaki",
                       flange="M_Steel_Light", hub="M_Steel_Dark", spokes=2,
                       roll0=0.5 + 0.7 * k + 0.5 * t + 0.3 * idx, pack_segs=8, flange_segs=12, hub_segs=6)
            reels.append((rp, (sx, 0.975, tz + 0.065), angle))
        for sx in (-1.0, 1.0):
            m.append(add_box(f"{P}{t}_Ribbon{sx}", (0.013, 0.006, 0.115), (sx * 0.085, 1.006, tz - 0.075),
                             "M_Khaki", rot=(0.0, sx * 0.22, 0.0), bevel=0.0))
        m.append(add_box(f"{P}{t}_Head", (0.30, 0.05, 0.065), (0.0, 0.985, tz - 0.185), "M_Steel_Light",
                         bevel=0.0))
        m.append(add_box(f"{P}{t}_HeadWindow", (0.16, 0.012, 0.026), (0.0, 1.018, tz - 0.185), "M_Black",
                         bevel=0.0))
        m.append(add_cyl(f"{P}{t}_LedA", 0.015, 0.020, (0.40, 0.976, tz - 0.21),
                         "E_Amber" if (t + idx) % 2 == 0 else "E_Green", rot=(PI * 0.5, 0.0, 0.0), segs=6,
                         bevel=0.0))
    tz = SPIRE_TIERS[2]
    _louver_fast(m, f"{P}2_Louver", (0.0, 0.955, tz + 0.01), 0.0, 0.86, 0.40, slats=5, dy=0.0, depth=0.05,
                 frame="M_Steel_Dark", slat="M_Gunmetal_Light", backing="M_Black", bar=0.022)
    for k, (lx, mat) in enumerate(((-0.20, "E_Green"), (0.0, "E_Amber"), (0.20, "E_Red"))):
        m.append(add_cyl(f"{P}2_Led{k}", 0.016, 0.020, (lx, 0.972, tz + 0.27), mat,
                         rot=(PI * 0.5, 0.0, 0.0), segs=6, bevel=0.0))
    m.append(add_box(f"{P}2_TopPlate", (0.44, 0.02, 0.06), (0.0, 0.966, tz - 0.26), "M_Steel_Dark", bevel=0.0))
    stencil_row(m, f"{P}2_TopStencil", (0.0, 0.966, tz - 0.26), 0.0, 0.013, -0.18, 0.0,
                [(0.0, 0.070), (0.085, 0.040), (0.140, 0.058), (0.212, 0.050), (0.272, 0.044)], h=0.024,
                thick=0.007)
    _turn(m, angle)
    sp.extend(m)


def _spire_patch_face(angle, face_idx, sp):
    """Patch bay (tier 0), vented server cabinet (tier 1), MAINFRAME / CMD-07 nameplate tier (tier 2)."""
    m = []
    P = f"SpireBay{face_idx}"
    # tier 0: patch-bay field: rows of jack sockets + short sagging patch cables + label
    tz = SPIRE_TIERS[0]
    m.append(add_box(f"{P}_PatchPlate", (1.00, 0.02, 0.56), (0.0, 0.962, tz), "M_Steel_Dark", bevel=0.0))
    m.append(add_box(f"{P}_PatchField", (0.86, 0.022, 0.36), (0.0, 0.976, tz + 0.06), "M_Gunmetal_Light",
                     bevel=0.0))
    jx = (-0.24, 0.0, 0.24)
    jz = (tz + 0.15, tz - 0.01)
    for r, jz_v in enumerate(jz):
        for c, jx_v in enumerate(jx):
            m.append(add_cyl(f"{P}_Jack{r}{c}", 0.031, 0.038, (jx_v, 0.998, jz_v), "M_Bare",
                             rot=(PI * 0.5, 0.0, 0.0), segs=6, bevel=0.0))
            m.append(add_cyl(f"{P}_JackHole{r}{c}", 0.015, 0.014, (jx_v, 1.020, jz_v), "M_Black",
                             rot=(PI * 0.5, 0.0, 0.0), segs=4, bevel=0.0))
    patch_specs = [((jx[0], jz[0]), (jx[2], jz[1]), "M_Amber"),
                   ((jx[1], jz[0]), (jx[2], jz[0]), "M_RedPaint"),
                   ((jx[0], jz[1]), (jx[1], jz[1]), "M_Khaki")]
    for k, (pa, pb, mat) in enumerate(patch_specs):
        p0 = (pa[0], 1.020, pa[1])
        p1 = (pb[0], 1.020, pb[1])
        mid = ((pa[0] + pb[0]) * 0.5, 1.080, (pa[1] + pb[1]) * 0.5 - 0.035)
        m.append(add_tube(f"{P}_PatchCable{k}", [p0, mid, p1], 0.012, mat, sides=4, samples=1))
    m.append(add_box(f"{P}_PatchLabel", (0.42, 0.02, 0.065), (0.0, 0.964, tz - 0.225), "M_Steel_Dark",
                     bevel=0.0))
    stencil_row(m, f"{P}_PatchStencil", (0.0, 0.964, tz - 0.225), 0.0, 0.013, -0.17, 0.0,
                [(0.0, 0.060), (0.075, 0.028), (0.115, 0.050), (0.180, 0.040), (0.235, 0.030)], h=0.024,
                thick=0.007)
    # tier 1: vented server cabinet door + LED row + label
    tz = SPIRE_TIERS[1]
    _louver_fast(m, f"{P}_ServerLouver", (0.0, 0.955, tz - 0.03), 0.0, 0.84, 0.38, slats=5, dy=0.0, depth=0.05,
                 frame="M_Steel_Dark", slat="M_Gunmetal_Light", backing="M_Black", bar=0.022)
    for k, (lx, mat) in enumerate(((-0.24, "E_Green"), (-0.08, "E_Amber"), (0.08, "E_Green"),
                                   (0.24, "M_Black"))):
        m.append(add_cyl(f"{P}_ServerLed{k}", 0.015, 0.020, (lx, 0.972, tz + 0.215), mat,
                         rot=(PI * 0.5, 0.0, 0.0), segs=6, bevel=0.0))
    m.append(add_box(f"{P}_ServerPlate", (0.48, 0.02, 0.06), (0.0, 0.966, tz - 0.275), "M_Steel_Dark",
                     bevel=0.0))
    stencil_row(m, f"{P}_ServerStencil", (0.0, 0.966, tz - 0.275), 0.0, 0.013, -0.19, 0.0,
                [(0.0, 0.080), (0.095, 0.040), (0.150, 0.060), (0.230, 0.045), (0.290, 0.050)], h=0.026,
                thick=0.007)
    # tier 2: hero nameplate tier + card reader slots + breaker row
    tz = SPIRE_TIERS[2]
    if face_idx == 0:
        m.append(add_box(f"{P}_NamePlate", (1.02, 0.025, 0.24), (0.0, 0.966, tz + 0.095),
                         "M_Gunmetal_Light", bevel=0.0))
        _stencil_text(m, f"{P}_Mainframe", (0.0, 0.982, tz + 0.095), 0.0, 0.0, 0.32, 0.0, "MAINFRAME",
                      h=0.125, mat="M_White", thick=0.012, tracking=0.018, cell_w=0.66)
        for sx in (-1.0, 1.0):
            m.append(add_box(f"{P}_NameTab{sx}", (0.030, 0.018, 0.14), (sx * 0.415, 0.980, tz + 0.095),
                             "M_Amber", bevel=0.0))
    else:
        m.append(add_box(f"{P}_NamePlate", (0.74, 0.025, 0.21), (0.0, 0.966, tz + 0.10),
                         "M_Gunmetal_Light", bevel=0.0))
        _stencil_text(m, f"{P}_Cmd07", (0.0, 0.982, tz + 0.10), 0.0, 0.0, 0.19, 0.0, "CMD-07",
                      h=0.105, mat="M_White", thick=0.012, tracking=0.018, cell_w=0.66)
    for k, sx in enumerate((-0.32, 0.32)):
        m.append(add_box(f"{P}_CardBox{k}", (0.26, 0.035, 0.075), (sx, 0.972, tz - 0.235), "M_Steel_Dark",
                         bevel=0.0))
        m.append(add_box(f"{P}_CardSlot{k}", (0.17, 0.012, 0.020), (sx, 0.994, tz - 0.235), "M_Black",
                         bevel=0.0))
        m.append(add_cyl(f"{P}_CardLed{k}", 0.014, 0.020, (sx - 0.095 if k == 0 else sx + 0.095, 0.976,
                                                            tz - 0.235), "E_Amber",
                         rot=(PI * 0.5, 0.0, 0.0), segs=6, bevel=0.0))
    for k, bx in enumerate((-0.075, 0.0, 0.075)):
        m.append(add_box(f"{P}_Brk{k}", (0.050, 0.030, 0.065), (bx, 0.975, tz - 0.235), "M_Black", bevel=0.0))
        m.append(add_box(f"{P}_BrkLever{k}", (0.022, 0.050, 0.026),
                         (bx, 0.992, tz - 0.220 if k != 1 else tz - 0.250), "M_Bare",
                         rot=(-0.5 if k != 1 else 0.5, 0.0, 0.0), bevel=0.0))
    _turn(m, angle)
    sp.extend(m)


def _core_spire():
    sp = []
    cj = []
    reels = []
    # central support column (behind the cabinets)
    sp.append(add_cyl("SpireColumn", 0.52, 2.08, (0.0, 0.0, 3.48), "M_Gunmetal", segs=12, bevel=0.018))
    # 3 stacked cabinet tiers per face (4 faces at 45/135/225/315 deg)
    tier_mats = ["M_Olive_Drab", "M_Gunmetal", "M_Gunmetal_Light", "M_Olive_Drab"]
    for fi, ang in enumerate(TERM_ANGLES):
        for ti, tz in enumerate(SPIRE_TIERS):
            if ti == 1:
                mat = "M_Gunmetal" if fi % 2 == 0 else "M_Olive_Drab"
            else:
                mat = tier_mats[(ti + fi) % 4]
            tb = [add_box(f"SpireCab{fi}_{ti}", (1.12, 0.46, 0.64), (0.0, SPIRE_CAB_Y, tz), mat, bevel=0.0)]
            _turn(tb, ang)
            sp.extend(tb)
    # riveted corner posts + tie bands at 0/90/180/270 deg
    for ang in CABLE_ANGLES:
        tb = [add_box(f"SpirePost{int(ang)}", (0.15, 0.15, 2.06), (0.0, 1.035, 3.48), "M_Steel_Dark", bevel=0.0)]
        for bz in (2.66, 3.47, 4.28):
            tb.append(add_box(f"SpirePostBand{int(ang)}_{bz}", (0.19, 0.19, 0.07), (0.0, 1.035, bz),
                              "M_Gunmetal_Light", bevel=0.0))
        _turn(tb, ang)
        sp.extend(tb)
    # top header / cable-tray platform ring at z ~4.54 + hazard band + bolts
    sp.append(add_cyl("SpireHeader", 1.05, 0.14, (0.0, 0.0, 4.54), "M_Gunmetal_Light", segs=16, bevel=0.020))
    sp.append(add_cyl("SpireHeaderCollar", 0.66, 0.10, (0.0, 0.0, 4.64), "M_Steel_Dark", segs=12, bevel=0.012))
    for k in range(8):
        a = 22.5 + k * 45.0
        sp.append(_tbox(f"SpireHeaderHaz{k}", 1.055, a, 0.24, 0.025, 4.54, "M_Amber" if k % 2 == 0 else "M_Black",
                        bevel=0.0, h=0.07))
    sp.append(bolts("SpireHeaderBolts",
                    [(math.cos(math.radians(a)) * 0.89, math.sin(math.radians(a)) * 0.89, 4.62)
                     for a in (11.25, 78.75, 101.25, 168.75, 191.25, 258.75, 281.25, 348.75)],
                    "Z", radius=0.022, height=0.018, material="M_Bare"))
    # face hardware: tape stacks on 45/225, patch/server bays on 135/315
    _spire_tape_face(45.0, 0, sp, reels)
    _spire_tape_face(225.0, 1, sp, reels)
    _spire_patch_face(135.0, 0, sp)
    _spire_patch_face(315.0, 1, sp)
    # corner ladder cable trays (rails + rungs) with a thick cable running up into the ceiling junction
    for ang in CABLE_ANGLES:
        tb = []
        for sx in (-0.145, 0.145):
            tb.append(add_box(f"TrayRail{int(ang)}_{sx}", (0.035, 0.24, 2.02), (sx, 1.015, 3.52),
                              "M_Steel_Dark", bevel=0.0))
        for k in range(4):
            tb.append(add_box(f"TrayRung{int(ang)}_{k}", (0.33, 0.05, 0.032), (0.0, 1.015, 2.70 + k * 0.50),
                              "M_Steel_Dark", bevel=0.0))
        tb.append(add_tube(f"TrayCable{int(ang)}", [(0.0, 1.03, 4.56), (0.02, 1.06, 3.60), (0.0, 1.04, 2.56)],
                           0.045, "M_Rubber", sides=5, samples=1))
        _turn(tb, ang)
        sp.extend(tb)

    # CeilingJunction: mounting box + flange plate with top at z = 5.00 m (meets the 5.0 m hub ceiling)
    cj.append(add_box("CeilJunctionBox", (0.86, 0.86, 0.28), (0.0, 0.0, 4.76), "M_Olive_Drab", bevel=0.020))
    cj.append(add_box("CeilFlange", (1.50, 1.50, 0.06), (0.0, 0.0, 4.97), "M_Steel_Dark", bevel=0.012))
    cj.append(add_box("CeilFlangeStep", (1.16, 1.16, 0.05), (0.0, 0.0, 4.945), "M_Gunmetal", bevel=0.0))
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            cj.append(add_cyl(f"CeilRod{sx}_{sy}", 0.040, 0.46, (sx * 0.36, sy * 0.36, 4.70), "M_Steel_Dark",
                              segs=6, bevel=0.0))
            cj.append(add_cyl(f"CeilFlangeBolt{sx}_{sy}", 0.035, 0.022, (sx * 0.62, sy * 0.62, 4.935),
                              "M_Bare", segs=6, bevel=0.0))
    for k, hx in enumerate((-0.28, 0.0, 0.28)):
        cj.append(add_box(f"CeilHaz{k}", (0.22, 0.018, 0.065), (hx, 0.435, 4.70),
                          "M_Amber" if k != 1 else "M_Black", bevel=0.0))
    cj.append(add_box("CeilPlate", (0.46, 0.018, 0.085), (0.0, 0.435, 4.82), "M_Steel_Dark", bevel=0.0))
    stencil_row(cj, "CeilStencil", (0.0, 0.437, 4.82), 0.0, 0.013, -0.19, 0.0,
                [(0.0, 0.060), (0.075, 0.050), (0.140, 0.028), (0.185, 0.050), (0.250, 0.036)], h=0.030,
                thick=0.008)
    sp_ob = join(sp, "Core_Spire", pivot=(0.0, 0.0, 0.0))
    join(cj, "CeilingJunction", pivot=(0.0, 0.0, 0.0))
    _reel_nodes(reels, 4, sp_ob)


# ---------------------------------------------------------------------------
# CableTrunk - radial cable bundles from core across desk ring to floor junction boxes
# ---------------------------------------------------------------------------

def _cable_bundle(angle, idx, ct):
    m = []
    P = f"Cable{idx}"
    # main thick rubber bundle: core -> across desk deck -> over outer lip -> down fascia -> floor snake
    path_main = [(0.05, 0.86, 1.34), (0.07, 1.12, 1.21), (0.05, 1.58, 1.152), (0.08, 2.22, 1.152),
                 (0.05, 2.55, 1.145), (0.07, 2.66, 1.02), (0.08, 2.69, 0.62), (0.06, 2.71, 0.18),
                 (0.20, 2.79, 0.050), (0.36, 2.70, 0.040)]
    m.append(add_tube(f"{P}_Main", path_main, [0.050, 0.052, 0.050, 0.050, 0.048, 0.046, 0.046, 0.044,
                                               0.040, 0.034], "M_Rubber", sides=6, samples=1))
    path_b = [(-0.055, 0.86, 1.30), (-0.070, 1.14, 1.185), (-0.050, 1.60, 1.135), (-0.075, 2.20, 1.135),
              (-0.050, 2.54, 1.132), (-0.070, 2.665, 1.00), (-0.075, 2.69, 0.60), (-0.060, 2.72, 0.17),
              (-0.19, 2.80, 0.040), (-0.34, 2.71, 0.032)]
    m.append(add_tube(f"{P}_Side", path_b, [0.036, 0.038, 0.036, 0.036, 0.034, 0.032, 0.032, 0.030,
                                            0.028, 0.024], "M_Rubber", sides=5, samples=1))
    path_c = [(0.0, 0.86, 1.38), (0.015, 1.16, 1.22), (0.0, 1.62, 1.16), (0.015, 2.24, 1.16),
              (0.0, 2.56, 1.155), (0.015, 2.67, 1.01), (0.015, 2.70, 0.58), (0.0, 2.735, 0.16),
              (0.03, 2.80, 0.042), (0.05, 2.84, 0.038)]
    m.append(add_tube(f"{P}_Thin", path_c, 0.022, "M_Copper", sides=4, samples=1))
    # straps clamping the bundle on the deck and outer fascia
    for ry in (1.74, 2.30):
        m.append(add_box(f"{P}_Strap{ry}", (0.28, 0.075, 0.026), (0.02, ry, 1.172), "M_Steel_Dark", bevel=0.0))
    for cz in (0.80, 0.42):
        m.append(add_box(f"{P}_Clamp{cz}", (0.28, 0.075, 0.055), (0.01, 2.705, cz), "M_Steel_Dark", bevel=0.0))
    # tall spire drop: from the ceiling junction down the corner cable tray, slacking out over the
    # ring desk, down the fascia and pooling into a floor loop past the junction box
    drop_a = [(0.10, 0.44, 4.86), (0.12, 0.98, 4.60), (0.13, 1.10, 3.70), (0.12, 1.09, 2.72),
              (0.15, 1.36, 2.05), (0.20, 1.72, 1.42), (0.21, 2.05, 1.19), (0.20, 2.40, 1.174),
              (0.22, 2.62, 1.09), (0.22, 2.72, 0.72), (0.20, 2.76, 0.22), (0.25, 2.86, 0.052),
              (0.50, 2.94, 0.034), (0.76, 2.84, 0.032), (0.84, 2.60, 0.030), (0.72, 2.42, 0.030),
              (0.54, 2.46, 0.030)]
    m.append(add_tube(f"{P}_Drop", drop_a, [0.040, 0.046, 0.048, 0.046, 0.042, 0.038, 0.038, 0.038,
                                            0.036, 0.036, 0.036, 0.034, 0.032, 0.030, 0.028, 0.026, 0.022],
                      "M_Rubber", sides=5, samples=1))
    drop_b = [(-0.13, 1.05, 4.60), (-0.14, 1.11, 3.72), (-0.13, 1.10, 2.74), (-0.10, 1.42, 2.02),
              (-0.02, 1.80, 1.36), (-0.01, 2.12, 1.17), (-0.02, 2.44, 1.16), (0.0, 2.66, 1.06),
              (-0.03, 2.73, 0.66), (-0.02, 2.77, 0.18), (0.02, 2.92, 0.040), (0.30, 3.02, 0.032),
              (0.56, 2.90, 0.030)]
    m.append(add_tube(f"{P}_DropB", drop_b, 0.030, "M_Rubber", sides=4, samples=1))
    for cz in (0.84, 0.40):
        m.append(add_box(f"{P}_DropClamp{cz}", (0.22, 0.075, 0.055), (0.20, 2.735, cz), "M_Steel_Dark",
                         bevel=0.0))
    for ry in (1.88, 2.38):
        m.append(add_box(f"{P}_DeckStrap{ry}", (0.28, 0.08, 0.026), (0.05, ry, 1.186), "M_Steel_Dark",
                         bevel=0.0))
    # floor junction box at the end of the bundle
    m.append(add_box(f"{P}_Junction", (0.26, 0.19, 0.14), (0.36, 2.72, 0.070), "M_Steel_Dark", bevel=0.012))
    m.append(add_box(f"{P}_JunctionLid", (0.21, 0.14, 0.028), (0.36, 2.72, 0.150), "M_Olive_Drab", bevel=0.0))
    m.append(add_box(f"{P}_JunctionHaz", (0.10, 0.014, 0.045), (0.36, 2.818, 0.072), "M_Amber", bevel=0.0))
    m.append(add_cyl(f"{P}_JunctionLed", 0.013, 0.014, (0.30, 2.80, 0.150), "E_Green", segs=6))
    _turn(m, angle)
    ct.extend(m)


def _cable_trunks():
    ct = []
    for idx, ang in enumerate(CABLE_ANGLES):
        _cable_bundle(ang, idx, ct)
    join(ct, "CableTrunk", pivot=(0.0, 0.0, 0.0))


# ---------------------------------------------------------------------------
# Asset build
# ---------------------------------------------------------------------------

def _hub_round_computer():
    reset("hub_round_computer", meta={
        "category": "hub_hero",
        "description": "Round old-military mainframe / big old server computer for the hub centre, ceiling "
                       "high (~5.0 m): circular riveted gunmetal/olive-drab console desk ring (outer r 2.60, "
                       "inner r 1.25, desk top z 1.08) with four outward-facing operator terminals (recessed "
                       "CRT 'Screen', chunky keys, toggles, knobs, gauges, dim lamps, card slot, bakelite "
                       "handset) and bolted fascia bays (louvers, hazard stripes, stencils). The central "
                       "mainframe rises to the 5.0 m hub ceiling: lower drum with two reel-to-reel tape "
                       "drive cabinets, two vacuum-tube/relay/breaker racks, conduits and a CMD-07 plate, "
                       "then a stacked 1970s-80s server spire (3 cabinet tiers x 4 faces: reel-to-reel tape "
                       "drive stacks with 8 more visible reels on the 45/225 faces; patch-bay jack field "
                       "with patch cables, vented server door with LED rows, MAINFRAME nameplate, card "
                       "readers, breakers on the 135/315 faces), corner ladder cable trays, a hazard-banded "
                       "header platform and a CeilingJunction mounting box/flange whose top flange meets "
                       "the 5.0 m ceiling. Thick rubber/copper cable bundles drop from the ceiling junction "
                       "down the trays, drape over the desk ring past the terminals, run down the outer "
                       "fascia to floor junction boxes and pool into floor loops (r ~3.0 m max). Rust, moss, "
                       "grime and puddles at the base. No neon rings or bright cyan strips.",
        "height_m": 5.00,
        "notes": "Nodes: Ring_Desk, Terminal_A, Terminal_B, Terminal_C, Terminal_D (pivots at each terminal "
                 "centre, r 2.02), Core_Column, Core_TapeBay, Core_Spire, CeilingJunction (flange top z 5.00), "
                 "CableTrunk. Articulated reels: TapeReel_0..11 - TapeReel_0..3 are children of "
                 "Core_TapeBay (2 per lower cabinet, faces 45/225 deg), TapeReel_4..11 are children of "
                 "Core_Spire (4 per tape face 45/225 deg, tiers 0/1). Each reel node sits at its hub centre "
                 "and is oriented so its LOCAL Z AXIS is the reel spin axis / normal (reel face along local -Z = "
                 "radial outward): spin with rotation.z += omega * dt. Emissive materials only: Screen, E_Amber, E_Green, E_Red, "
                 "E_Teal, E_Warm (dim pack values <= 1.4; restyle per instance via ArtMaterials.restyle). "
                 "4-fold radial layout so yaw does not matter; origin exact centre at floor, no collision. "
                 "Cable floor runs / loops / puddles / moss stay low and non-colliding (max radius ~3.1 m).",
    })
    _ring_desk()
    _terminals()
    _core_tower()
    _core_spire()
    _cable_trunks()
    return finish_asset()


def build():
    return {"hub_round_computer": _hub_round_computer()}
