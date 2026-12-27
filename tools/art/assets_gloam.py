"""The Gloam - original darkness stalker `enemy_gloam` (Milestone 6.5 roster expansion).

A tall, gaunt, hunched darkness-dweller built from scratch: charcoal-black sinewy hide
(`Gloam_Hide`, high roughness, near-zero specular so it dissolves into unlit corridors), tattered
hanging rag/ash strips (`Gloam_Rag`, `Gloam_Ash`), a bowed near-eyeless skull with a cluster of
small pale cold eyes (`E_Gloam`, dim 0.15 base emission that the game raises to ~2.8 when the chest
lamp reveals it), exposed dark slate spine/rib nubs (`Gloam_Bone`), long dangling arms with hooked
dark `Gloam_Claw` fingers reaching toward the floor, reverse-bent knock-kneed legs with splayed
toes, ash/soot drips and tiny dark rust/moss crust accents. No bright bones, no glowing veins -
only `E_Gloam` is emissive.

Articulated hierarchy (world pivots, Godot coords; origin at feet centre, faces -Z):
  Gloam_Body        (0, 0, 0)                 pelvis, hunched torso, hump, ribs, spine ridge, crust
  ├─ Gloam_Head     (0, 1.620, -0.335)        neck pivot: neck, wattle, bowed skull/brow/jaw/crest, eye sockets
  │  └─ Gloam_Eyes  (0, 1.935, -0.705)        eye cluster, E_Gloam ONLY
  ├─ Gloam_Rags     (0, 1.860, -0.060)        hanging tattered rag/ash strips (back curtain + waist strips)
  ├─ Gloam_Leg_L/R  (∓0.140, 1.045, 0.000)    hip pivots: thigh mass, sinews, folds, hip spur
  │  └─ Gloam_Shin_L/R (∓0.070, 0.590, -0.210) knee pivots: knee knob/spur, shin, hock, metatarsus, foot, splayed claws
  └─ Gloam_Arm_L/R  (∓0.300, 1.800, -0.220)   shoulder pivots: shoulder mass/knob, upper arm, tendons, folds
     └─ Gloam_Forearm_L/R (∓0.455, 1.310, -0.290) elbow pivots: elbow knob/spur, forearm, folds, wrist knob
        └─ Gloam_Claw_L/R (∓0.470, 0.800, -0.470) wrist pivots: palm, knuckles, 4 hooked fingers + thumb claw
"""
import math
import random

from mathutils import Vector

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_group, add_prism, add_raw, add_sphere,
                     add_streak, add_torus, add_tube, finish_asset, join, parent_to, reset)

# ---------------------------------------------------------------------------
# Joint pivots (pre-parent Blender world coords: +Y front, +Z up -> Godot (x, z, -y))
# ---------------------------------------------------------------------------
HIP = Vector((0.140, 0.000, 1.045))       # -> Godot (∓0.140, 1.045, 0.000)
KNEE = Vector((0.070, 0.210, 0.590))      # -> Godot (∓0.070, 0.590, -0.210)
SHOULDER = Vector((0.300, 0.220, 1.800))  # -> Godot (∓0.300, 1.800, -0.220)
ELBOW = Vector((0.455, 0.290, 1.310))     # -> Godot (∓0.455, 1.310, -0.290)
WRIST = Vector((0.470, 0.470, 0.800))     # -> Godot (∓0.470, 0.800, -0.470)
PALM = Vector((0.475, 0.505, 0.735))
NECK_PIVOT = Vector((0.000, 0.335, 1.620))   # -> Godot (0.0, 1.620, -0.335)
EYES_PIVOT = Vector((0.000, 0.705, 1.935))   # -> Godot (0.0, 1.935, -0.705)
RAGS_PIVOT = Vector((0.000, 0.060, 1.860))   # -> Godot (0.0, 1.860, -0.060)


def _svec(s, v):
    """Mirror a +X Blender vector for side s (-1 left, +1 right)."""
    return Vector((s * v.x, v.y, v.z))


def _spike(parts, name, base, tip, r_base, mat="Gloam_Bone", r_tip=0.004, sides=6, mid_bulge=None):
    base = Vector(base)
    tip = Vector(tip)
    if mid_bulge is not None:
        mid = base.lerp(tip, 0.45) + Vector(mid_bulge)
        parts.append(add_tube(name, [base, mid, tip], [r_base, r_base * 0.62, r_tip], mat, sides=sides, samples=2))
    else:
        parts.append(add_tube(name, [base, tip], [r_base, r_tip], mat, sides=sides, samples=1))


def _rag_strip(parts, name, top, length, w0, w1, mat, dx=0.0, dy=0.0, ph=0.0, thick=0.013, n=3):
    """Tattered hanging cloth/ash strip: thin 4-sided ribbon with taper, sway and ragged tip."""
    x0, y0, z0 = top
    verts = []
    for i in range(n + 1):
        u = float(i) / float(n)
        cx = x0 + dx * u + 0.020 * math.sin(u * 3.1 + ph) * u
        cy = y0 + dy * (u ** 1.35) + 0.012 * math.sin(u * 4.7 + ph) * u
        cz = z0 - length * u
        w = w0 + (w1 - w0) * u
        t = thick * (1.0 - 0.35 * u)
        verts.extend([(cx - w * 0.5, cy - t * 0.5, cz), (cx + w * 0.5, cy - t * 0.5, cz),
                      (cx + w * 0.5, cy + t * 0.5, cz), (cx - w * 0.5, cy + t * 0.5, cz)])
    faces = []
    for i in range(n):
        a = i * 4
        b = (i + 1) * 4
        faces.append((a + 0, b + 0, b + 1, a + 1))   # back (-Y)
        faces.append((a + 1, b + 1, b + 2, a + 2))   # right side
        faces.append((a + 2, b + 2, b + 3, a + 3))   # front (+Y)
        faces.append((a + 3, b + 3, b + 0, a + 0))   # left side
    e = n * 4
    faces.append((e + 0, e + 1, e + 2, e + 3))       # ragged bottom cap
    parts.append(add_raw(name, verts, faces, mat, recalc=True, smooth=False))


def _rag_strip_ragged(parts, name, top, length, w0, w1, mat, dx=0.0, dy=0.0, ph=0.0, thick=0.013):
    """Ribbon whose last segment splits into a longer spear and a shorter torn flap."""
    _rag_strip(parts, name, top, length * 0.72, w0, w1 * 1.35, mat, dx=dx * 0.72, dy=dy * 0.72, ph=ph, thick=thick, n=2)
    u = 0.72
    cx = top[0] + dx * u + 0.020 * math.sin(u * 3.1 + ph) * u
    cy = top[1] + dy * (u ** 1.35) + 0.012 * math.sin(u * 4.7 + ph) * u
    cz = top[2] - length * u
    w = w1 * 1.35
    _rag_strip(parts, name + "_TipA", (cx - w * 0.32, cy, cz), length * 0.34, w * 0.62, 0.018, mat,
               dx=dx * 0.2 + 0.012, dy=dy * 0.2, ph=ph + 1.1, thick=thick, n=1)
    _rag_strip(parts, name + "_TipB", (cx + w * 0.30, cy, cz + 0.012), length * 0.22, w * 0.52, 0.016, mat,
               dx=dx * 0.2 - 0.010, dy=dy * 0.2 + 0.015, ph=ph + 2.3, thick=thick, n=1)


# ---------------------------------------------------------------------------
# Gloam_Body
# ---------------------------------------------------------------------------

def _body(body):
    # ---- pelvis ----
    body.append(add_sphere("Pelvis", 1.0, (0.0, -0.020, 1.050), "Gloam_Hide", scale=(0.188, 0.150, 0.138), subdiv=2))
    for s in (-1.0, 1.0):
        body.append(add_sphere(f"HipKnob{s}", 0.046, (s * 0.158, 0.010, 1.078), "Gloam_Bone",
                               scale=(1.0, 1.1, 0.85), subdiv=2))
        body.append(add_tube(f"IliacCrest{s}", [(s * 0.055, 0.090, 1.120), (s * 0.140, 0.060, 1.104),
                                                 (s * 0.176, -0.020, 1.078)], [0.028, 0.024, 0.014],
                             "Gloam_Bone", sides=6, samples=2))

    # ---- hunched trunk: one curved spine mass leaning forward/up into the hump ----
    body.append(add_tube("TorsoCore", [(0.0, -0.020, 1.055), (0.0, 0.030, 1.220), (0.0, 0.085, 1.400),
                                       (0.0, 0.155, 1.580), (0.0, 0.205, 1.760), (0.0, 0.190, 1.880)],
                         [0.138, 0.176, 0.202, 0.218, 0.202, 0.152], "Gloam_Hide", sides=11, samples=4))
    body.append(add_sphere("Belly", 1.0, (0.0, 0.105, 1.245), "Gloam_Hide", scale=(0.158, 0.138, 0.190), subdiv=2))
    body.append(add_sphere("Chest", 1.0, (0.0, 0.205, 1.565), "Gloam_Hide", scale=(0.168, 0.118, 0.220), subdiv=2))
    body.append(add_sphere("BackHunch", 1.0, (0.0, 0.020, 1.700), "Gloam_Hide", scale=(0.238, 0.168, 0.205), subdiv=2))
    body.append(add_sphere("Hump", 1.0, (0.0, 0.125, 1.878), "Gloam_Hide", scale=(0.262, 0.238, 0.142), subdiv=3))

    # ---- layered hide folds across the belly / chest (sagging rolls) ----
    fold_specs = ((1.170, 0.148, 0.150, "Gloam_Rag"), (1.285, 0.172, 0.168, "Gloam_Hide"),
                  (1.400, 0.186, 0.178, "Gloam_Rag"), (1.515, 0.182, 0.172, "Gloam_Hide"),
                  (1.630, 0.158, 0.150, "Gloam_Rag"))
    for i, (fz, fw, fy, fmat) in enumerate(fold_specs):
        body.append(add_tube(f"BellyFold{i}", [(-fw, 0.050 + 0.02 * i, fz + 0.030), (-fw * 0.58, fy * 0.86, fz - 0.010),
                                               (0.0, fy + 0.040, fz - 0.030), (fw * 0.58, fy * 0.86, fz - 0.010),
                                               (fw, 0.050 + 0.02 * i, fz + 0.030)],
                             [0.018, 0.026, 0.031, 0.026, 0.018], fmat, sides=6, samples=2))
    # side flank creases
    for s in (-1.0, 1.0):
        for i, (fz, fy) in enumerate(((1.300, 0.060), (1.460, 0.080), (1.610, 0.110))):
            body.append(add_tube(f"FlankFold{s}_{i}", [(s * 0.095, -0.110 + 0.03 * i, fz + 0.010),
                                                        (s * 0.198 + 0.008 * i, fy - 0.05, fz - 0.014),
                                                        (s * 0.165, fy + 0.095, fz - 0.040)],
                                 [0.020, 0.028, 0.020], "Gloam_Rag" if i % 2 else "Gloam_Hide", sides=6, samples=2))
        # trapezius folds from neck base sweeping over each shoulder
        body.append(add_tube(f"TrapFold{s}A", [(0.0, 0.300, 1.745), (s * 0.130, 0.262, 1.800), (s * 0.245, 0.220, 1.808)],
                             [0.052, 0.056, 0.044], "Gloam_Hide", sides=8, samples=2))
        body.append(add_tube(f"TrapFold{s}B", [(0.0, 0.230, 1.690), (s * 0.140, 0.205, 1.748), (s * 0.255, 0.175, 1.742)],
                             [0.042, 0.046, 0.036], "Gloam_Rag", sides=7, samples=2))

    # ---- exposed dark slate ribs wrapping each flank (gaunt, visible nubs) ----
    for s in (-1.0, 1.0):
        for k in range(4):
            zb = 1.395 + 0.080 * k
            a = 0.208 + 0.006 * k
            yb = 0.015 + 0.018 * k
            yf = 0.245 + 0.010 * k
            pts = [(s * 0.085, yb, zb + 0.020), (s * a * 0.82, yb + 0.085, zb + 0.026), (s * a, yb + 0.140, zb),
                   (s * a * 0.78, yf - 0.050, zb - 0.040), (s * 0.070, yf, zb - 0.066)]
            body.append(add_tube(f"Rib{s}_{k}", pts, [0.027, 0.030, 0.029, 0.025, 0.018], "Gloam_Bone", sides=6, samples=3))
            body.append(add_sphere(f"RibNub{s}_{k}", 0.026, (s * (a + 0.010), yb + 0.140, zb), "Gloam_Bone",
                                   scale=(0.8, 1.1, 1.0), subdiv=1))
    # sternum ridge + short belly ribs (centre)
    body.append(add_tube("SternumRidge", [(0.0, 0.282, 1.660), (0.0, 0.296, 1.560), (0.0, 0.280, 1.455),
                                          (0.0, 0.226, 1.365)], [0.024, 0.030, 0.026, 0.016], "Gloam_Bone", sides=6, samples=2))

    # ---- spine ridge: dark slate nubs from pelvis up over the hump ----
    ridge = [(0.0, -0.150, 1.015, 0.048, 0.030), (0.0, -0.172, 1.115, 0.058, 0.034), (0.0, -0.178, 1.225, 0.068, 0.036),
             (0.0, -0.162, 1.340, 0.078, 0.038), (0.0, -0.122, 1.460, 0.086, 0.038), (0.0, -0.070, 1.572, 0.094, 0.038),
             (0.0, -0.012, 1.678, 0.100, 0.038), (0.0, 0.050, 1.772, 0.106, 0.036), (0.0, 0.104, 1.862, 0.110, 0.034),
             (0.0, 0.128, 1.945, 0.100, 0.032), (0.0, 0.110, 2.008, 0.086, 0.028), (0.0, 0.048, 2.048, 0.070, 0.024)]
    for i, (rx, ry, rz, h, rr) in enumerate(ridge):
        base = Vector((rx, ry, rz))
        tip = base + Vector((0.0, -0.034 - 0.010 * math.sin(i * 1.7), h))
        body.append(add_sphere(f"SpineKnob{i}", rr, base, "Gloam_Bone", scale=(0.9, 1.05, 0.9), subdiv=1))
        _spike(body, f"SpineNub{i}", base + Vector((0.0, 0.0, 0.012)), tip, rr * 0.86, "Gloam_Bone", sides=6)

    # ---- shoulders, clavicles, scapula fins ----
    for s in (-1.0, 1.0):
        sh = _svec(s, SHOULDER)
        body.append(add_sphere(f"ShoulderMass{s}", 1.0, sh + Vector((-s * 0.015, 0.000, 0.000)), "Gloam_Hide",
                               scale=(0.098, 0.108, 0.090), subdiv=2))
        body.append(add_sphere(f"ShoulderKnob{s}", 0.052, sh + Vector((s * 0.018, 0.012, 0.020)), "Gloam_Bone",
                               scale=(1.0, 0.92, 0.82), subdiv=1))
        body.append(add_tube(f"Clavicle{s}", [(s * 0.030, 0.262, 1.732), (s * 0.150, 0.250, 1.782), (s * 0.270, 0.228, 1.802)],
                             [0.044, 0.041, 0.036], "Gloam_Bone", sides=6, samples=2))
        # swept-back shoulder-blade fins
        _spike(body, f"ScapulaFin{s}A", (s * 0.165, 0.100, 1.860), (s * 0.275, -0.030, 1.995), 0.030, "Gloam_Bone",
               mid_bulge=(s * 0.012, -0.010, 0.012), sides=6)
        _spike(body, f"ScapulaFin{s}B", (s * 0.085, 0.070, 1.905), (s * 0.140, -0.050, 2.040), 0.026, "Gloam_Bone",
               sides=6)
        # gaunt flank tatter triangles
        body.append(add_raw(f"FlankTatter{s}", [(s * 0.190, 0.080, 1.180), (s * 0.218, 0.020, 1.090),
                                                 (s * 0.170, 0.105, 1.020)], [(0, 1, 2)], "Gloam_Rag", recalc=False))

    # ---- very dark rust / moss crust accents + soot drips ----
    body.append(add_clump("HumpCrustMoss", (0.100, 0.095, 1.978), (0.130, 0.100, 0.034), "Gloam_Moss", seed=9321, blobs=2))
    body.append(add_clump("HumpCrustRust", (-0.120, 0.060, 1.930), (0.110, 0.090, 0.030), "Gloam_Rust", seed=9322, blobs=2))
    body.append(add_clump("HipCrustRust", (0.140, -0.090, 1.100), (0.080, 0.080, 0.034), "Gloam_Rust", seed=9323, blobs=2))
    body.append(add_clump("FlankCrustMoss", (-0.168, 0.100, 1.340), (0.060, 0.100, 0.040), "Gloam_Moss", seed=9324, blobs=2))
    body.append(add_streak("ChestSoot", (0.050, 0.272, 1.500), 0.22, width=0.050, thick=0.016, mat="Gloam_Ash", seed=9331))
    body.append(add_streak("HumpSoot", (-0.070, 0.060, 1.955), 0.16, width=0.040, thick=0.016, mat="Gloam_Ash", seed=9332))


# ---------------------------------------------------------------------------
# Gloam_Rags
# ---------------------------------------------------------------------------

def _rags(parts):
    # back curtain hanging from the hump / shoulder blades (tattered, swaying backwards)
    back = [((-0.220, 0.000, 1.840), 0.92, 0.090, 0.036, "Gloam_Rag", -0.050, -0.105, 0.3, True),
            ((-0.120, -0.020, 1.865), 1.04, 0.104, 0.040, "Gloam_Rag", -0.020, -0.120, 1.1, True),
            ((-0.015, -0.030, 1.865), 0.86, 0.098, 0.032, "Gloam_Rag", 0.020, -0.140, 2.0, False),
            ((0.090, -0.020, 1.865), 1.06, 0.104, 0.040, "Gloam_Rag", 0.030, -0.120, 2.7, True),
            ((0.200, 0.000, 1.840), 0.90, 0.088, 0.036, "Gloam_Rag", 0.050, -0.105, 3.4, True),
            ((0.285, 0.050, 1.800), 0.70, 0.070, 0.030, "Gloam_Ash", 0.060, -0.080, 0.8, False),
            ((-0.290, 0.050, 1.795), 0.72, 0.070, 0.030, "Gloam_Ash", -0.060, -0.080, 1.7, False)]
    for i, (top, ln, w0, w1, mat, dx, dy, ph, ragged) in enumerate(back):
        if ragged:
            _rag_strip_ragged(parts, f"BackRag{i}", top, ln, w0, w1, mat, dx=dx, dy=dy, ph=ph)
        else:
            _rag_strip(parts, f"BackRag{i}", top, ln, w0, w1, mat, dx=dx, dy=dy, ph=ph, n=4)
    # waist / loin strips hanging from the pelvis (front and sides)
    waist = [((-0.150, 0.105, 1.060), 0.46, 0.078, 0.030, "Gloam_Rag", -0.010, 0.020, 0.5, False),
             ((-0.060, 0.142, 1.050), 0.54, 0.086, 0.030, "Gloam_Rag", 0.016, 0.026, 1.3, True),
             ((0.040, 0.144, 1.050), 0.40, 0.076, 0.028, "Gloam_Ash", -0.010, 0.026, 2.2, False),
             ((0.130, 0.112, 1.060), 0.52, 0.082, 0.030, "Gloam_Rag", 0.020, 0.020, 3.0, True),
             ((-0.238, 0.020, 1.080), 0.58, 0.080, 0.030, "Gloam_Rag", -0.040, -0.020, 1.9, False),
             ((0.238, 0.020, 1.080), 0.56, 0.080, 0.030, "Gloam_Ash", 0.040, -0.020, 0.2, False)]
    for i, (top, ln, w0, w1, mat, dx, dy, ph, ragged) in enumerate(waist):
        if ragged:
            _rag_strip_ragged(parts, f"WaistRag{i}", top, ln, w0, w1, mat, dx=dx, dy=dy, ph=ph)
        else:
            _rag_strip(parts, f"WaistRag{i}", top, ln, w0, w1, mat, dx=dx, dy=dy, ph=ph, n=3)
    # dark knots pinning the strips to the hide
    knots = [(-0.220, 0.000, 1.845), (-0.120, -0.020, 1.868), (-0.015, -0.030, 1.868), (0.090, -0.020, 1.868),
             (0.200, 0.000, 1.845), (0.285, 0.050, 1.803), (-0.290, 0.050, 1.798), (-0.238, 0.020, 1.083),
             (0.238, 0.020, 1.083)]
    for i, kp in enumerate(knots):
        parts.append(add_sphere(f"RagKnot{i}", 0.030, kp, "Gloam_Rag", scale=(1.35, 1.0, 0.65), subdiv=1))


# ---------------------------------------------------------------------------
# Legs: Gloam_Leg_L/R (hip) -> Gloam_Shin_L/R (knee)
# ---------------------------------------------------------------------------

def _leg(s, tag):
    thigh, shin = [], []
    hip = _svec(s, HIP)
    knee = _svec(s, KNEE)
    hock = Vector((s * 0.225, -0.070, 0.165))
    ball = Vector((s * 0.245, 0.095, 0.042))

    # ---- thigh (Gloam_Leg_L/R) ----
    thigh.append(add_tube(f"Thigh{s}", [hip, hip.lerp(knee, 0.40) + Vector((s * 0.006, 0.030, 0.020)),
                                        hip.lerp(knee, 0.74) + Vector((-s * 0.008, 0.016, 0.000)), knee],
                          [0.088, 0.080, 0.060, 0.050], "Gloam_Hide", sides=9, samples=3))
    thigh.append(add_sphere(f"ThighMass{s}", 1.0, hip.lerp(knee, 0.30) + Vector((s * 0.004, -0.012, 0.022)),
                            "Gloam_Hide", scale=(0.090, 0.098, 0.128), subdiv=2))
    thigh.append(add_tube(f"ThighSinewA{s}", [hip + Vector((s * 0.050, 0.030, -0.010)),
                                              hip.lerp(knee, 0.50) + Vector((s * 0.046, 0.042, 0.012)),
                                              knee + Vector((s * 0.018, 0.022, 0.020))],
                          [0.022, 0.018, 0.010], "Gloam_Ash", sides=5, samples=2))
    thigh.append(add_tube(f"ThighSinewB{s}", [hip + Vector((-s * 0.034, 0.046, -0.008)),
                                              hip.lerp(knee, 0.52) + Vector((s * 0.006, 0.058, 0.006)),
                                              knee + Vector((0.0, 0.036, 0.014))],
                          [0.020, 0.016, 0.008], "Gloam_Hide", sides=5, samples=2))
    thigh.append(add_sphere(f"ThighFold{s}A", 1.0, hip.lerp(knee, 0.34) + Vector((s * 0.004, 0.010, 0.000)),
                            "Gloam_Rag", scale=(0.084, 0.090, 0.030), subdiv=1))
    thigh.append(add_sphere(f"ThighFold{s}B", 1.0, hip.lerp(knee, 0.56) + Vector((s * 0.000, 0.020, 0.000)),
                            "Gloam_Hide", scale=(0.074, 0.080, 0.026), subdiv=1))
    # greater trochanter spur + hide cuff at the hip
    _spike(thigh, f"HipSpur{s}", hip + Vector((s * 0.052, 0.010, 0.012)), hip + Vector((s * 0.105, -0.020, 0.075)),
           0.028, "Gloam_Bone", sides=6)
    thigh.append(add_sphere(f"HipCuff{s}", 1.0, hip + Vector((-s * 0.004, -0.006, 0.012)), "Gloam_Rag",
                            scale=(0.088, 0.096, 0.040), subdiv=2))
    thigh.append(add_clump(f"ThighCrust{s}", hip.lerp(knee, 0.62) + Vector((s * 0.030, 0.030, 0.0)),
                           (0.060, 0.070, 0.028), "Gloam_Moss" if s < 0 else "Gloam_Rust", seed=9400 + int(s), blobs=2))

    # ---- knee + lower leg + foot (Gloam_Shin_L/R) ----
    shin.append(add_sphere(f"KneeKnob{s}", 1.0, knee, "Gloam_Hide", scale=(0.058, 0.060, 0.066), subdiv=2))
    shin.append(add_sphere(f"Patella{s}", 0.030, knee + Vector((0.0, 0.048, 0.018)), "Gloam_Bone",
                           scale=(0.85, 0.85, 1.15), subdiv=1))
    _spike(shin, f"KneeSpur{s}", knee + Vector((0.0, 0.030, 0.012)), knee + Vector((s * 0.020, 0.108, 0.090)),
           0.026, "Gloam_Bone", sides=6)
    shin.append(add_tube(f"Shin{s}", [knee, knee.lerp(hock, 0.36) + Vector((s * 0.020, 0.034, -0.004)),
                                      knee.lerp(hock, 0.72), hock], [0.050, 0.044, 0.034, 0.028],
                         "Gloam_Hide", sides=8, samples=3))
    shin.append(add_tube(f"ShinRidge{s}", [knee + Vector((0.0, 0.042, 0.016)),
                                           knee.lerp(hock, 0.45) + Vector((s * 0.014, 0.052, 0.008)),
                                           hock + Vector((0.0, 0.026, 0.022))], [0.017, 0.014, 0.008],
                         "Gloam_Bone", sides=5, samples=2))
    shin.append(add_tube(f"ShinSinew{s}", [knee + Vector((-s * 0.026, 0.016, -0.020)),
                                           knee.lerp(hock, 0.5) + Vector((s * 0.004, 0.006, -0.032)),
                                           hock + Vector((s * 0.016, 0.010, 0.020))], [0.016, 0.012, 0.007],
                         "Gloam_Ash", sides=5, samples=2))
    shin.append(add_sphere(f"ShinFold{s}", 1.0, knee.lerp(hock, 0.58), "Gloam_Rag", scale=(0.040, 0.042, 0.024),
                           subdiv=1))
    shin.append(add_sphere(f"HockKnob{s}", 1.0, hock, "Gloam_Hide", scale=(0.040, 0.046, 0.046), subdiv=1))
    _spike(shin, f"HockSpur{s}", hock + Vector((0.0, -0.022, 0.012)), hock + Vector((0.0, -0.125, 0.072)),
           0.024, "Gloam_Bone", sides=6)
    shin.append(add_tube(f"Metatarsus{s}", [hock, hock.lerp(ball, 0.5) + Vector((s * 0.004, 0.026, 0.010)), ball],
                         [0.034, 0.030, 0.042], "Gloam_Hide", sides=8, samples=2))
    shin.append(add_sphere(f"AnkleScute{s}", 1.0, hock.lerp(ball, 0.42) + Vector((0.0, 0.022, 0.016)),
                           "Gloam_Bone", scale=(0.036, 0.046, 0.026), subdiv=1))
    shin.append(add_sphere(f"BallJoint{s}", 1.0, ball, "Gloam_Hide", scale=(0.056, 0.050, 0.036), subdiv=1))
    # splayed toes: three forward + one rear spur, clawed
    toe_specs = ((-27.0 * s, 0.180), (3.0 * s, 0.220), (31.0 * s, 0.172))
    for j, (ang_deg, ln) in enumerate(toe_specs):
        a = math.radians(ang_deg)
        dv = Vector((s * math.sin(a), math.cos(a), 0.0)).normalized()
        base = ball + dv * 0.022 + Vector((0.0, 0.0, 0.004))
        t1 = base + dv * (ln * 0.44) + Vector((0.0, 0.0, 0.034))
        t2 = base + dv * (ln * 0.80) + Vector((0.0, 0.0, 0.006))
        t3 = base + dv * (ln * 1.00) + Vector((0.0, 0.0, -0.022))
        shin.append(add_tube(f"Toe{s}_{j}", [base, t1, t2, t3], [0.029, 0.025, 0.018, 0.011], "Gloam_Hide",
                             sides=7, samples=2))
        shin.append(add_sphere(f"ToeKnuckle{s}_{j}", 0.019, t1, "Gloam_Bone", subdiv=1))
        shin.append(add_tube(f"ToeClaw{s}_{j}", [t3 - dv * 0.010 + Vector((0.0, 0.0, 0.008)), t3,
                                                 t3 + dv * 0.048 + Vector((0.0, 0.0, -0.004)),
                                                 t3 + dv * 0.092 + Vector((0.0, 0.0, -0.020))],
                             [0.016, 0.014, 0.008, 0.002], "Gloam_Claw", sides=6, samples=1))
    # rear spur toe (no claw hook, short)
    dvd = Vector((s * 0.24, -0.97, 0.0)).normalized()
    sb = ball + dvd * 0.020 + Vector((0.0, 0.0, 0.008))
    shin.append(add_tube(f"SpurToe{s}", [sb, sb + dvd * 0.045 + Vector((0.0, 0.0, 0.026)),
                                         sb + dvd * 0.095 + Vector((0.0, 0.0, 0.010)),
                                         sb + dvd * 0.128 + Vector((0.0, 0.0, -0.016))],
                         [0.024, 0.020, 0.013, 0.004], "Gloam_Claw", sides=6, samples=1))
    shin.append(add_clump(f"FootSoot{s}", (s * 0.245, 0.128, 0.030), (0.128, 0.140, 0.034), "Gloam_Rust",
                          seed=9410 + int(s), blobs=2))
    return thigh, shin


# ---------------------------------------------------------------------------
# Arms: Gloam_Arm_L/R (shoulder) -> Gloam_Forearm_L/R (elbow) -> Gloam_Claw_L/R (wrist)
# ---------------------------------------------------------------------------

def _arm(s):
    arm, fore, claw = [], [], []
    sh = _svec(s, SHOULDER)
    el = _svec(s, ELBOW)
    wr = _svec(s, WRIST)
    palm = _svec(s, PALM)

    # ---- shoulder + upper arm (Gloam_Arm_L/R) ----
    arm.append(add_sphere(f"ArmShoulder{s}", 1.0, sh, "Gloam_Hide", scale=(0.090, 0.100, 0.086), subdiv=2))
    arm.append(add_tube(f"UpperArm{s}", [sh, sh.lerp(el, 0.42) + Vector((s * 0.022, 0.010, 0.006)),
                                         sh.lerp(el, 0.76) + Vector((s * 0.008, 0.008, 0.000)), el],
                        [0.066, 0.058, 0.048, 0.042], "Gloam_Hide", sides=9, samples=3))
    arm.append(add_tube(f"ArmSinewA{s}", [sh + Vector((s * 0.020, 0.048, 0.020)),
                                          sh.lerp(el, 0.5) + Vector((s * 0.040, 0.034, 0.006)),
                                          el + Vector((s * 0.016, 0.020, 0.012))], [0.020, 0.016, 0.009],
                        "Gloam_Ash", sides=5, samples=2))
    arm.append(add_tube(f"ArmSinewB{s}", [sh + Vector((-s * 0.026, -0.034, 0.010)),
                                          sh.lerp(el, 0.52) + Vector((s * 0.004, -0.040, 0.004)),
                                          el + Vector((s * 0.004, -0.026, 0.006))], [0.018, 0.015, 0.008],
                        "Gloam_Hide", sides=5, samples=2))
    arm.append(add_sphere(f"ArmFold{s}A", 1.0, sh.lerp(el, 0.32), "Gloam_Rag", scale=(0.062, 0.064, 0.026), subdiv=1))
    arm.append(add_sphere(f"ArmFold{s}B", 1.0, sh.lerp(el, 0.58), "Gloam_Hide", scale=(0.054, 0.056, 0.024), subdiv=1))
    _spike(arm, f"ShoulderSpur{s}", sh + Vector((s * 0.030, 0.010, 0.040)), sh + Vector((s * 0.070, -0.060, 0.112)),
           0.026, "Gloam_Bone", sides=6)

    # ---- elbow + forearm (Gloam_Forearm_L/R) ----
    fore.append(add_sphere(f"ElbowKnob{s}", 1.0, el, "Gloam_Hide", scale=(0.050, 0.054, 0.054), subdiv=1))
    _spike(fore, f"ElbowSpur{s}", el + Vector((s * 0.018, -0.028, 0.000)), el + Vector((s * 0.108, -0.140, 0.060)),
           0.026, "Gloam_Bone", sides=6)
    fore.append(add_tube(f"Forearm{s}", [el, el.lerp(wr, 0.34) + Vector((s * 0.014, 0.026, -0.004)),
                                         el.lerp(wr, 0.70) + Vector((s * 0.004, 0.012, 0.008)), wr],
                         [0.046, 0.054, 0.040, 0.031], "Gloam_Hide", sides=9, samples=3))
    fore.append(add_tube(f"ForearmSinewA{s}", [el + Vector((s * 0.014, 0.042, 0.008)),
                                               el.lerp(wr, 0.5) + Vector((s * 0.030, 0.034, 0.004)),
                                               wr + Vector((s * 0.012, 0.022, 0.008))], [0.017, 0.014, 0.008],
                         "Gloam_Ash", sides=5, samples=2))
    fore.append(add_tube(f"ForearmBone{s}", [el + Vector((-s * 0.020, -0.030, 0.000)),
                                             el.lerp(wr, 0.5) + Vector((-s * 0.010, -0.034, 0.008)),
                                             wr + Vector((-s * 0.008, -0.018, 0.004))], [0.016, 0.013, 0.007],
                         "Gloam_Bone", sides=5, samples=2))
    fore.append(add_sphere(f"ForearmFold{s}A", 1.0, el.lerp(wr, 0.30), "Gloam_Rag", scale=(0.048, 0.050, 0.024), subdiv=1))
    fore.append(add_sphere(f"ForearmFold{s}B", 1.0, el.lerp(wr, 0.60), "Gloam_Hide", scale=(0.038, 0.042, 0.022), subdiv=1))
    fore.append(add_sphere(f"WristKnob{s}", 1.0, wr, "Gloam_Hide", scale=(0.036, 0.038, 0.036), subdiv=1))
    fore.append(add_sphere(f"WristBone{s}", 0.024, wr + Vector((s * 0.014, 0.018, 0.004)), "Gloam_Bone",
                           scale=(0.9, 1.1, 0.9), subdiv=1))
    fore.append(add_clump(f"ForearmCrust{s}", el.lerp(wr, 0.42) + Vector((s * 0.020, 0.020, 0.0)),
                          (0.052, 0.060, 0.024), "Gloam_Rust" if s < 0 else "Gloam_Moss", seed=9420 + int(s), blobs=2))

    # ---- hand: palm + 4 long hooked fingers + thumb (Gloam_Claw_L/R) ----
    claw.append(add_sphere(f"Palm{s}", 1.0, palm, "Gloam_Hide", scale=(0.052, 0.074, 0.056), subdiv=2))
    claw.append(add_tube(f"PalmRidge{s}", [(palm.x - 0.050, palm.y + 0.020, palm.z + 0.026),
                                           (palm.x, palm.y + 0.058, palm.z + 0.036),
                                           (palm.x + 0.050, palm.y + 0.020, palm.z + 0.026)],
                         [0.018, 0.022, 0.018], "Gloam_Bone", sides=6, samples=2))
    finger_specs = ((-0.046, 0.350, 0.0), (-0.016, 0.430, 0.3), (0.016, 0.455, 0.6), (0.046, 0.390, 0.9))
    for j, (dx, ln, ph) in enumerate(finger_specs):
        base = Vector((palm.x + dx * 1.05, palm.y + 0.034, palm.z - 0.030))
        p1 = base + Vector((dx * 0.22, 0.058, -ln * 0.30))
        p2 = base + Vector((dx * 0.42, 0.108, -ln * 0.62))
        p3 = base + Vector((dx * 0.38, 0.078, -ln * 0.86))
        p4 = base + Vector((dx * 0.30 + 0.008 * math.sin(ph * 3.0), 0.004, -ln * 1.00))
        claw.append(add_tube(f"Finger{s}_{j}", [base, p1, p2, p3, p4], [0.022, 0.020, 0.016, 0.010, 0.003],
                             "Gloam_Claw", sides=7, samples=2))
        claw.append(add_sphere(f"Knuckle{s}_{j}", 0.021, base + Vector((dx * 0.2, 0.036, -0.016)), "Gloam_Bone",
                               scale=(0.95, 1.05, 0.95), subdiv=1))
        claw.append(add_sphere(f"FingerJoint{s}_{j}", 0.016, p1, "Gloam_Bone", scale=(0.95, 1.0, 1.0), subdiv=1))
    # thumb claw (hooks inward toward the body / floor)
    tb = palm + Vector((-s * 0.056, 0.040, -0.018))
    claw.append(add_tube(f"ThumbClaw{s}", [tb, tb + Vector((-s * 0.044, 0.052, -0.070)),
                                           tb + Vector((-s * 0.066, 0.060, -0.170)),
                                           tb + Vector((-s * 0.034, 0.016, -0.250))],
                         [0.024, 0.020, 0.014, 0.003], "Gloam_Claw", sides=7, samples=2))
    claw.append(add_sphere(f"ThumbKnuckle{s}", 0.020, tb + Vector((-s * 0.010, 0.012, -0.016)), "Gloam_Bone",
                           subdiv=1))
    return arm, fore, claw


# ---------------------------------------------------------------------------
# Gloam_Head (+ Gloam_Eyes)
# ---------------------------------------------------------------------------

EYE_SPECS = (
    ("EyeMainL", (-0.052, 0.700, 1.928, 0.024)), ("EyeMainR", (0.050, 0.704, 1.932, 0.026)),
    ("EyeTopL", (-0.020, 0.712, 1.962, 0.0135)), ("EyeTopR", (0.026, 0.710, 1.957, 0.012)),
    ("EyeSideR", (0.086, 0.672, 1.952, 0.012)), ("EyeSideL", (-0.082, 0.684, 1.902, 0.012)),
    ("EyeLowC", (0.006, 0.734, 1.888, 0.010)),
)


def _head(head, eyes):
    # ---- neck: forward/up from the hump to the bowed skull ----
    head.append(add_tube("NeckCore", [(0.0, 0.315, 1.600), (0.0, 0.360, 1.680), (0.0, 0.430, 1.770),
                                      (0.0, 0.500, 1.850)], [0.100, 0.088, 0.082, 0.092], "Gloam_Hide", sides=10, samples=4))
    head.append(add_sphere("NeckFoldA", 1.0, (0.0, 0.352, 1.668), "Gloam_Rag", scale=(0.094, 0.058, 0.042), subdiv=2))
    head.append(add_sphere("NeckFoldB", 1.0, (0.0, 0.424, 1.762), "Gloam_Hide", scale=(0.088, 0.054, 0.040), subdiv=2))
    for s in (-1.0, 1.0):
        head.append(add_tube(f"NeckTendon{s}", [(s * 0.060, 0.300, 1.600), (s * 0.074, 0.365, 1.695),
                                                (s * 0.076, 0.440, 1.790), (s * 0.068, 0.500, 1.848)],
                             [0.024, 0.020, 0.015, 0.009], "Gloam_Ash", sides=5, samples=3))
    # sagging throat wattle (dark, folded)
    head.append(add_sphere("ThroatWattle", 1.0, (0.0, 0.452, 1.705), "Gloam_Hide", scale=(0.074, 0.068, 0.088), subdiv=2))
    head.append(add_tube("WattleFoldA", [(-0.062, 0.420, 1.700), (0.0, 0.470, 1.652), (0.062, 0.420, 1.700)],
                         [0.016, 0.022, 0.016], "Gloam_Rag", sides=6, samples=2))
    head.append(add_tube("WattleFoldB", [(-0.050, 0.448, 1.742), (0.0, 0.500, 1.706), (0.050, 0.448, 1.742)],
                         [0.015, 0.020, 0.015], "Gloam_Hide", sides=6, samples=2))

    # ---- bowed skull: long cranium, heavy forward brow, short muzzle, open hanging jaw ----
    head.append(add_sphere("Cranium", 1.0, (0.0, 0.535, 1.915), "Gloam_Hide", scale=(0.118, 0.150, 0.120), subdiv=3))
    head.append(add_sphere("BrowPlate", 1.0, (0.0, 0.635, 1.968), "Gloam_Hide", scale=(0.106, 0.076, 0.060),
                           rot=(0.25, 0.0, 0.0), subdiv=2))
    head.append(add_sphere("Muzzle", 1.0, (0.0, 0.662, 1.876), "Gloam_Hide", scale=(0.074, 0.070, 0.060), subdiv=2))
    head.append(add_tube("BrowRidge", [(-0.096, 0.630, 1.974), (-0.046, 0.676, 1.996), (0.0, 0.692, 2.002),
                                       (0.046, 0.676, 1.996), (0.096, 0.630, 1.974)],
                         [0.022, 0.028, 0.030, 0.028, 0.022], "Gloam_Bone", sides=6, samples=3))
    # dark sunken eye sockets framing the E_Gloam cluster (stay on the head mesh, not in Gloam_Eyes)
    for ename, (ex, ey, ez, er) in EYE_SPECS:
        head.append(add_sphere(f"Socket{ename}", er + 0.011, (ex * 0.96, ey - 0.012, ez), "Gloam_Rag",
                               scale=(1.05, 0.55, 1.05), subdiv=1))
    # cheek hollows + dark slate cheek bones
    for s in (-1.0, 1.0):
        head.append(add_sphere(f"CheekHollow{s}", 1.0, (s * 0.086, 0.600, 1.862), "Gloam_Hide",
                               scale=(0.036, 0.060, 0.052), subdiv=1))
        head.append(add_tube(f"CheekBone{s}", [(s * 0.096, 0.585, 1.928), (s * 0.106, 0.630, 1.888),
                                               (s * 0.072, 0.664, 1.856)], [0.020, 0.022, 0.014], "Gloam_Bone",
                             sides=6, samples=2))
        head.append(add_tube(f"TempleBone{s}", [(s * 0.070, 0.560, 1.955), (s * 0.112, 0.585, 1.930),
                                                (s * 0.104, 0.625, 1.908)], [0.018, 0.020, 0.012], "Gloam_Bone",
                             sides=6, samples=2))
    # open maw: dark throat + hanging lower jaw + jaw sinew + chin barbels
    head.append(add_sphere("MawDark", 1.0, (0.0, 0.628, 1.790), "Gloam_Rag", scale=(0.060, 0.052, 0.036), subdiv=1))
    head.append(add_tube("Jaw", [(0.0, 0.500, 1.800), (0.0, 0.575, 1.748), (0.0, 0.648, 1.732),
                                 (0.0, 0.702, 1.746)], [0.070, 0.056, 0.036, 0.016], "Gloam_Hide", sides=9, samples=3))
    head.append(add_tube("JawSinew", [(0.0, 0.560, 1.744), (0.0, 0.622, 1.722), (0.0, 0.690, 1.736)],
                         [0.022, 0.016, 0.006], "Gloam_Ash", sides=5, samples=2))
    _spike(head, "JawSpurL", (-0.058, 0.560, 1.768), (-0.086, 0.612, 1.700), 0.018, "Gloam_Bone", sides=5)
    _spike(head, "JawSpurR", (0.058, 0.560, 1.768), (0.086, 0.612, 1.700), 0.018, "Gloam_Bone", sides=5)
    # chin + cheek barbels (thin rag tendrils dangling)
    barbels = (((0.000, 0.690, 1.730), (0.006, 0.702, 1.660), (0.000, 0.690, 1.596)),
               ((-0.034, 0.676, 1.738), (-0.042, 0.684, 1.676), (-0.036, 0.668, 1.622)),
               ((0.034, 0.676, 1.738), (0.043, 0.684, 1.680), (0.035, 0.666, 1.630)))
    for i, pts in enumerate(barbels):
        head.append(add_tube(f"ChinBarbel{i}", pts, [0.011, 0.008, 0.003], "Gloam_Rag", sides=5, samples=2))
    for s in (-1.0, 1.0):
        head.append(add_tube(f"CheekBarbelA{s}", [(s * 0.090, 0.532, 1.832), (s * 0.108, 0.546, 1.724),
                                                  (s * 0.094, 0.522, 1.620)], [0.015, 0.010, 0.003], "Gloam_Rag",
                             sides=5, samples=2))
        head.append(add_tube(f"CheekBarbelB{s}", [(s * 0.078, 0.588, 1.822), (s * 0.090, 0.606, 1.738),
                                                  (s * 0.078, 0.590, 1.662)], [0.012, 0.008, 0.003], "Gloam_Ash",
                             sides=5, samples=2))

    # ---- swept-back crown crest + side horns (dark slate, never bright) ----
    crest = (((0.000, 0.500, 2.020), (0.000, 0.340, 2.186), 0.026),
             ((0.000, 0.442, 1.998), (0.000, 0.252, 2.146), 0.024),
             ((0.000, 0.562, 2.032), (0.000, 0.440, 2.172), 0.022))
    for i, (b, t, r) in enumerate(crest):
        _spike(head, f"CrestSpine{i}", b, t, r, "Gloam_Bone", r_tip=0.004, sides=6)
    for s in (-1.0, 1.0):
        _spike(head, f"CrestHorn{s}A", (s * 0.070, 0.498, 2.002), (s * 0.162, 0.356, 2.128), 0.024, "Gloam_Bone",
               sides=6)
        _spike(head, f"CrestHorn{s}B", (s * 0.100, 0.552, 1.962), (s * 0.190, 0.470, 2.058), 0.021, "Gloam_Bone",
               sides=6)
        _spike(head, f"CrestHorn{s}C", (s * 0.078, 0.600, 1.996), (s * 0.128, 0.560, 2.086), 0.018, "Gloam_Bone",
               sides=5)
    # skull soot / moss
    head.append(add_clump("SkullMoss", (0.050, 0.452, 2.028), (0.090, 0.090, 0.026), "Gloam_Moss", seed=9511, blobs=2))
    head.append(add_streak("BrowSoot", (-0.036, 0.700, 1.986), 0.11, width=0.030, thick=0.012, mat="Gloam_Ash", seed=9512))
    head.append(add_clump("CrownRust", (-0.070, 0.470, 2.006), (0.060, 0.060, 0.024), "Gloam_Rust", seed=9513, blobs=2))

    # ---- eyes (Gloam_Eyes node, E_Gloam only; dim 0.15 base -> game raises on reveal) ----
    for ename, (ex, ey, ez, er) in EYE_SPECS:
        sub = 2 if er >= 0.020 else 1
        eyes.append(add_sphere(ename, er, (ex, ey, ez), "E_Gloam", scale=(1.0, 0.82, 1.0), subdiv=sub))


# ---------------------------------------------------------------------------
# Asset build
# ---------------------------------------------------------------------------

def _gloam():
    reset("enemy_gloam", meta={
        "category": "enemy",
        "description": "The Gloam: an original tall, gaunt, hunched darkness stalker (~2.19 m at the skull crest, "
                       "~2.05 m at the shoulder hump). Charcoal-black high-roughness hide (Gloam_Hide, imported "
                       "albedo ~#171a1c, roughness 0.96) with layered belly/flank/trap folds, an exposed dark-slate "
                       "rib and spine-nub ridge over the hunched hump (Gloam_Bone ~#14191d), swept-back "
                       "shoulder-blade fins, tattered hanging Gloam_Rag/Gloam_Ash strips from the back and waist, "
                       "a forward-bowed near-eyeless skull with heavy brow, hanging jaw, chin/cheek barbels and "
                       "swept-back crown spines, and a cluster of 7 small pale cold eyes (E_Gloam, dim 0.15 base "
                       "emission). Long dangling arms end in hooked dark Gloam_Claw fingers reaching toward the "
                       "floor; reverse-bent knock-kneed legs end in splayed clawed toes. Very dark Gloam_Rust / "
                       "Gloam_Moss crust accents and Gloam_Ash soot drips only - no bright bones, no glowing veins; "
                       "reads as a barely-there silhouette in unlit corridors and resolves only under the warm "
                       "chest lamp.",
        "height_m": 2.19,
        "notes": "Articulated 14-node hierarchy (world pivots, Godot): Gloam_Body (0,0,0) -> Gloam_Head (neck pivot "
                 "(0, 1.620, -0.335)) -> Gloam_Eyes (pivot (0, 1.935, -0.705); E_Gloam material ONLY, 7 small eyes); "
                 "Gloam_Rags (pivot (0, 1.860, -0.060)); Gloam_Leg_L/R (hip pivots (-/+0.140, 1.045, 0.000)) -> "
                 "Gloam_Shin_L/R (knee pivots (-/+0.070, 0.590, -0.210)); Gloam_Arm_L/R (shoulder pivots "
                 "(-/+0.300, 1.800, -0.220)) -> Gloam_Forearm_L/R (elbow pivots (-/+0.455, 1.310, -0.290)) -> "
                 "Gloam_Claw_L/R (wrist pivots (-/+0.470, 0.800, -0.470)). Imported Godot albedos all < 0.12 "
                 "(display sRGB): Gloam_Hide #171a1c (roughness 0.96), Gloam_Rag #0f1113 (0.98), Gloam_Ash #1b1c1c "
                 "(0.99), Gloam_Bone #14191d (roughness 0.62), Gloam_Claw #0d1012 (0.40), Gloam_Rust #1c110b "
                 "(0.95), Gloam_Moss #0f190e (0.97). E_Gloam = pale grey albedo (~#aaafac) with cold pale cyan-white "
                 "emission (linear 0.80, 0.90, 0.82 -> ~#e7f3ea) at 0.15 base energy (KHR_materials_emissive_strength) "
                 "- raise emission_energy_multiplier to ~2.8 (and optionally tint amber) when the chest lamp "
                 "reveals it. Only E_Gloam is emissive; no Eye_*/Gaze materials.",
    })
    body, rags, head, eyes = [], [], [], []
    legs = {-1.0: [[], []], 1.0: [[], []]}
    arms = {-1.0: [[], [], []], 1.0: [[], [], []]}
    _body(body)
    _rags(rags)
    _head(head, eyes)
    for s in (-1.0, 1.0):
        legs[s][0], legs[s][1] = _leg(s, "L" if s < 0 else "R")
        arms[s][0], arms[s][1], arms[s][2] = _arm(s)

    body_ob = join(body, "Gloam_Body", pivot=(0.0, 0.0, 0.0))
    head_ob = join(head, "Gloam_Head", pivot=tuple(NECK_PIVOT))
    parent_to(head_ob, body_ob)
    eyes_ob = join(eyes, "Gloam_Eyes", pivot=tuple(EYES_PIVOT))
    parent_to(eyes_ob, head_ob)
    rags_ob = join(rags, "Gloam_Rags", pivot=tuple(RAGS_PIVOT))
    parent_to(rags_ob, body_ob)
    for s, side in ((-1.0, "L"), (1.0, "R")):
        leg_ob = join(legs[s][0], f"Gloam_Leg_{side}", pivot=tuple(_svec(s, HIP)))
        parent_to(leg_ob, body_ob)
        shin_ob = join(legs[s][1], f"Gloam_Shin_{side}", pivot=tuple(_svec(s, KNEE)))
        parent_to(shin_ob, leg_ob)
        arm_ob = join(arms[s][0], f"Gloam_Arm_{side}", pivot=tuple(_svec(s, SHOULDER)))
        parent_to(arm_ob, body_ob)
        fore_ob = join(arms[s][1], f"Gloam_Forearm_{side}", pivot=tuple(_svec(s, ELBOW)))
        parent_to(fore_ob, arm_ob)
        claw_ob = join(arms[s][2], f"Gloam_Claw_{side}", pivot=tuple(_svec(s, WRIST)))
        parent_to(claw_ob, fore_ob)
    return finish_asset()


def build():
    return {"enemy_gloam": _gloam()}
