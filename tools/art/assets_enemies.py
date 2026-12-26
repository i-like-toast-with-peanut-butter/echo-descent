"""Enemy models: Listener (blind sonar humanoid), Lurker (chitin crawler), Mimic tell prop.

Enemy GLBs are single files with a few named child nodes:
  enemy_listener.glb : Listener_Body, Listener_Ears, Listener_Claws (origin), Listener_SonarGlow (emissive)
  enemy_lurker.glb   : Lurker_Body (origin), Lurker_EyeCluster (emissive violet)
  mimic_tell_eye.glb : MimicTell_Visor, MimicTell_Eye (staring eyeball, pivot at eye center)
Blender coords: +Y front, +X right, +Z up. Godot: -Z front, +X right, +Y up, origin at feet.
"""
import math

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_prism, add_raw, add_sphere,
                     add_streak, add_torus, add_tube, finish_asset, get_mat, join, reset,
                     set_pivot, _xform, _asset)
from mathutils import Vector


def _spike(name, base, tip, radius, material, sides=8, bulge=0.0):
    base = Vector(base)
    tip = Vector(tip)
    mid = base.lerp(tip, 0.45)
    if bulge:
        mid = mid + Vector((0.0, bulge, 0.0))
    return add_tube(name, [base, mid, tip], [radius, radius * 0.62, 0.004], material,
                    sides=sides, samples=2)


def _sgn(v):
    return 1.0 if v >= 0 else -1.0


# ===========================================================================
# LISTENER
# ===========================================================================

EAR_HUB = (0.0, 0.335, 1.735)


def _listener():
    reset("enemy_listener", meta={
        "category": "enemy",
        "description": "Listener: blind gaunt sonar-humanoid (~2.0 m). Huge ribbed ear-membranes "
                       "with glowing sonar cores, stitched eyeless face, long clawed arms, exposed "
                       "ribcage and spine cables.",
        "height_m": 2.05,
        "notes": "Nodes: Listener_Body (origin at feet), Listener_Ears + Listener_SonarGlow (pivot "
                 "between ear hubs, scale-pulse for sonar flare), Listener_Claws.",
    })
    body, claws, ears, glow = [], [], [], []

    # ---- Legs (digitigrade) -------------------------------------------------
    for s in (-1.0, 1.0):
        hip = Vector((s * 0.135, -0.02, 0.99))
        knee = Vector((s * 0.185, 0.205, 0.62))
        ankle = Vector((s * 0.165, -0.075, 0.245))
        ball = Vector((s * 0.165, 0.125, 0.062))
        # thigh
        body.append(add_tube(f"Thigh{s}", [hip, hip.lerp(knee, 0.45) + Vector((s * 0.02, 0.02, 0.0)), knee],
                             [0.098, 0.08, 0.052], "Flesh_Pale", sides=10, samples=4))
        # shin
        body.append(add_tube(f"Shin{s}", [knee, knee.lerp(ankle, 0.35) + Vector((s * 0.02, 0.03, 0.0)),
                                          knee.lerp(ankle, 0.72), ankle],
                             [0.054, 0.05, 0.038, 0.03], "Flesh_Pale", sides=10, samples=4))
        # knee cap + patella spike + shin bone ridge
        body.append(add_sphere(f"KneeCap{s}", 0.058, knee, "Chitin_Dark", scale=(0.9, 1.1, 1.15), subdiv=2))
        body.append(_spike(f"KneeSpike{s}", knee + Vector((0, 0.04, 0.02)),
                           knee + Vector((s * 0.03, 0.16, 0.10)), 0.03, "Bone", sides=7))
        body.append(add_tube(f"ShinBone{s}", [knee + Vector((0, 0.045, -0.02)),
                                              knee.lerp(ankle, 0.4) + Vector((s * 0.02, 0.065, 0.0)),
                                              ankle + Vector((0, 0.03, 0.04))],
                             [0.018, 0.016, 0.011], "Bone", sides=6, samples=3))
        # ankle + foot
        body.append(add_sphere(f"Ankle{s}", 0.042, ankle, "Chitin_Dark", subdiv=2))
        body.append(add_tube(f"Foot{s}", [ankle, Vector((s * 0.165, 0.045, 0.13)), ball],
                             [0.032, 0.03, 0.036], "Flesh_Shadow", sides=8, samples=3))
        body.append(add_sphere(f"Ball{s}", 0.045, ball, "Flesh_Pale", scale=(1.25, 1.0, 0.7), subdiv=2))
        for j, dx in enumerate((-0.06, 0.0, 0.06)):
            ln = 0.24 if j == 1 else 0.20
            base = ball + Vector((dx * 0.6, 0.02, 0.0))
            mid1 = base + Vector((dx * 0.4, 0.085, -0.004))
            mid2 = base + Vector((dx * 0.8, ln * 0.75, -0.022))
            tip = base + Vector((dx * 0.95, ln, -0.036))
            body.append(add_tube(f"Toe{s}_{j}", [base, mid1, mid2, tip], [0.026, 0.022, 0.013, 0.003],
                                 "Claw", sides=7, samples=3))

    # ---- Pelvis / spine / abdomen ------------------------------------------
    body.append(add_sphere("Pelvis", 0.13, (0.0, -0.01, 1.02), "Flesh_Pale", scale=(1.12, 0.78, 0.82), subdiv=2))
    for s in (-1.0, 1.0):
        body.append(add_sphere(f"HipSocket{s}", 0.085, (s * 0.12, -0.02, 1.0), "Flesh_Shadow", subdiv=2))
        body.append(add_box(f"HipBone{s}", (0.05, 0.10, 0.13), (s * 0.195, -0.0, 1.03), "Bone",
                            rot=(0.0, s * 0.25, 0.0), bevel=0.02))
    body.append(add_tube("Spine", [(0.0, -0.04, 1.03), (0.0, 0.0, 1.18), (0.0, 0.07, 1.34),
                                   (0.0, 0.15, 1.48), (0.0, 0.235, 1.565)],
                         [0.105, 0.085, 0.08, 0.075, 0.062], "Flesh_Shadow", sides=10, samples=4))
    body.append(add_sphere("Gut", 0.075, (0.0, 0.075, 1.11), "Flesh_Pale", scale=(1.0, 0.9, 1.25), subdiv=2))
    # exposed vertebrae knobs along the back
    for i in range(7):
        t = i / 6.0
        z = 1.10 + t * 0.45
        y = -0.035 + t * t * 0.24
        body.append(add_sphere(f"Vertebra{i}", 0.03, (0.0, y - 0.075, z), "Bone", scale=(0.9, 1.0, 1.25), subdiv=1))

    # ---- Ribcage (pale bone arcs around glowing core) -----------------------
    glow.append(add_sphere("ChestCore", 1.0, (0.0, 0.105, 1.36), "E_Bio_Green",
                           scale=(0.115, 0.105, 0.15), subdiv=2))
    for i in range(5):
        z = 1.265 + i * 0.053
        cy = 0.075 + i * 0.023
        a = 0.155 + 0.014 * i
        b = 0.128 + 0.013 * i
        for s in (-1.0, 1.0):
            pts = [(s * 0.018, cy - b * 0.70, z - 0.012),
                   (s * a * 0.60, cy - b * 0.95, z),
                   (s * a, cy - b * 0.10, z),
                   (s * a * 0.80, cy + b * 0.62, z - 0.004),
                   (s * 0.03, cy + b * 0.95, z - 0.03)]
            body.append(add_tube(f"Rib{i}_{s}", pts, 0.0175, "Bone", sides=7, samples=3))
            # torn membrane webbing on the back half of each rib pair
            if i in (1, 2, 3):
                wv = [(s * a * 0.45, cy - b * 0.80, z + 0.018), (s * a * 0.92, cy - b * 0.20, z + 0.018),
                      (s * a * 0.92, cy - b * 0.20, z - 0.048), (s * a * 0.45, cy - b * 0.80, z - 0.030)]
                body.append(add_raw(f"RibWeb{i}_{s}", wv, [(0, 1, 2, 3)], "Membrane"))
    body.append(add_tube("Sternum", [(0.0, 0.185, 1.50), (0.0, 0.225, 1.40), (0.0, 0.195, 1.26)],
                         [0.022, 0.02, 0.016], "Bone", sides=7, samples=3))
    # dark torn flesh draped under the lower ribs
    body.append(add_tube("AbdominalTatter", [(-0.10, 0.10, 1.26), (-0.04, 0.15, 1.20), (0.0, 0.16, 1.17),
                                             (0.05, 0.15, 1.21), (0.10, 0.10, 1.26)],
                         [0.028, 0.024, 0.02, 0.024, 0.028], "Flesh_Shadow", sides=7, samples=3))

    # ---- Shoulder girdle, harness, fused tech module, cables ---------------
    for s in (-1.0, 1.0):
        body.append(add_tube(f"Clavicle{s}", [(0.0, 0.215, 1.545), (s * 0.13, 0.20, 1.545), (s * 0.25, 0.175, 1.50)],
                             [0.038, 0.035, 0.042], "Bone", sides=8, samples=3))
        body.append(add_sphere(f"Shoulder{s}", 0.068, (s * 0.255, 0.175, 1.50), "Flesh_Shadow", subdiv=2))
        # upward scapula spikes
        body.append(_spike(f"ScapulaSpike{s}", (s * 0.17, 0.125, 1.55), (s * 0.27, 0.03, 1.76), 0.034, "Bone", sides=7))
        body.append(_spike(f"ScapulaSpikeB{s}", (s * 0.08, 0.11, 1.53), (s * 0.12, -0.02, 1.68), 0.026, "Bone", sides=7))
    # rusty restraint harness ring + back module
    body.append(add_torus("HarnessRing", 0.205, 0.024, (0.0, 0.16, 1.50), "M_Steel_Dark",
                          rot=(0.30, 0.0, 0.0), major_segs=20, minor_segs=6, scale=(1.0, 0.82, 1.0)))
    body.append(add_box("HarnessModule", (0.18, 0.08, 0.135), (0.0, 0.03, 1.475), "M_Steel_Dark",
                        rot=(0.22, 0.0, 0.0), bevel=0.022))
    body.append(add_box("HarnessModuleCap", (0.13, 0.03, 0.04), (0.0, -0.005, 1.53), "M_Steel",
                        rot=(0.22, 0.0, 0.0), bevel=0.01))
    body.append(add_sphere("HarnessLed", 0.014, (0.055, -0.012, 1.505), "E_Bio_Green", subdiv=1))
    # spine cables: rubber + glowing conduit
    body.append(add_tube("CableA", [(0.045, 0.33, 1.73), (0.06, 0.22, 1.64), (0.075, 0.09, 1.52),
                                    (0.06, 0.01, 1.47)], 0.015, "M_Rubber", sides=6, samples=4))
    body.append(add_tube("CableB", [(-0.045, 0.33, 1.74), (-0.07, 0.24, 1.62), (-0.08, 0.10, 1.50),
                                    (-0.055, 0.01, 1.46)], 0.014, "M_Rubber", sides=6, samples=4))
    body.append(add_tube("CableDangleA", [(-0.07, 0.02, 1.44), (-0.12, -0.04, 1.34), (-0.11, -0.08, 1.22),
                                          (-0.15, -0.05, 1.12)], [0.016, 0.014, 0.011, 0.006], "Flesh_Sinew",
                         sides=6, samples=4))
    body.append(add_tube("CableDangleB", [(0.075, 0.015, 1.43), (0.13, -0.05, 1.32), (0.14, -0.06, 1.18)],
                         [0.015, 0.012, 0.006], "M_Rubber", sides=6, samples=4))
    glow.append(add_tube("SpineConduit", [(0.0, 0.295, 1.70), (0.0, 0.17, 1.59), (0.0, 0.06, 1.51),
                                          (0.0, -0.005, 1.455)], [0.012, 0.014, 0.014, 0.011],
                         "E_Bio_Green", sides=6, samples=4))

    # ---- Neck + head --------------------------------------------------------
    body.append(add_tube("Neck", [(0.0, 0.22, 1.555), (0.0, 0.30, 1.63), (0.0, 0.385, 1.70)],
                         [0.075, 0.062, 0.068], "Flesh_Pale", sides=10, samples=4))
    head_c = Vector((0.0, 0.435, 1.752))
    body.append(add_sphere("Skull", 0.118, head_c, "Flesh_Pale", scale=(0.88, 1.14, 1.18), rot=(-0.18, 0.0, 0.0),
                           subdiv=3))
    # brow ridge
    body.append(add_tube("BrowRidge", [(-0.092, 0.515, 1.782), (-0.045, 0.545, 1.792), (0.0, 0.552, 1.79),
                                       (0.045, 0.545, 1.792), (0.092, 0.515, 1.782)],
                         [0.016, 0.02, 0.02, 0.02, 0.016], "Flesh_Shadow", sides=7, samples=3))
    # stitched-shut eye sockets (blind)
    for s in (-1.0, 1.0):
        ex, ey, ez = s * 0.047, 0.538, 1.757
        body.append(add_sphere(f"EyeSocket{s}", 0.031, (ex, ey, ez), "M_Black", scale=(1.25, 0.35, 0.75), subdiv=2))
        for k, ang in enumerate((0.62, -0.62)):
            body.append(add_box(f"EyeStitch{s}_{k}", (0.072, 0.012, 0.011), (ex, ey + 0.012, ez), "Bone",
                                rot=(0.0, ang, 0.0), bevel=0.004))
        # sunken cheek ridge
        body.append(add_tube(f"Cheek{s}", [(s * 0.095, 0.50, 1.735), (s * 0.085, 0.535, 1.70),
                                           (s * 0.052, 0.545, 1.672)], [0.016, 0.018, 0.014], "Flesh_Pale",
                             sides=7, samples=3))
    # stitched mouth gash
    body.append(add_sphere("MouthGash", 0.05, (0.0, 0.538, 1.684), "Maw", scale=(1.35, 0.30, 0.72), subdiv=2))
    for i in range(7):
        x = -0.075 + i * 0.025
        body.append(add_box(f"MouthStitch{i}", (0.011, 0.014, 0.062 + (0.012 if i % 2 == 0 else 0.0)),
                            (x, 0.548, 1.684), "Bone", rot=(0.0, 0.0, 0.06 * (-1 if i % 2 else 1)), bevel=0.004))
    body.append(add_box("MouthSeam", (0.105, 0.01, 0.009), (0.0, 0.547, 1.684), "Flesh_Sinew", bevel=0.003))
    # small jagged teeth poking from the seam
    for i, (x, up) in enumerate(((-0.055, 1), (-0.028, -1), (0.0, 1), (0.03, -1), (0.058, 1))):
        body.append(_spike(f"SeamTooth{i}", (x, 0.548, 1.684), (x + 0.006, 0.56, 1.684 + up * 0.04), 0.009,
                           "Bone", sides=5))
    # cranial tech staples (fused electrodes)
    for i, (x, z) in enumerate(((-0.06, 1.83), (-0.02, 1.855), (0.03, 1.85), (0.068, 1.825))):
        body.append(add_cyl(f"CranialStaple{i}", 0.012, 0.05, (x, 0.42, z), "M_Steel_Light",
                            rot=(0.15, 0.0, 0.1 * i - 0.15), segs=6))

    # ---- Ears: huge ribbed fan membranes + sonar glow -----------------------
    for s in (-1.0, 1.0):
        H = Vector((s * 0.118, 0.335, 1.735))
        dirs = [Vector((s * 0.05, -0.06, 1.0)), Vector((s * 0.36, -0.13, 0.92)),
                Vector((s * 0.68, -0.19, 0.72)), Vector((s * 0.90, -0.24, 0.42)),
                Vector((s * 0.98, -0.22, 0.08)), Vector((s * 0.86, -0.18, -0.28))]
        dirs = [d.normalized() for d in dirs]
        lens = [0.27, 0.36, 0.43, 0.46, 0.40, 0.31]

        def rib_pt(k, t):
            dn = dirs[k]
            p = H + dn * (lens[k] * t) + Vector((0.0, -0.075 * t * t, 0.022 * math.sin(math.pi * t)))
            return p

        # ribs
        for k in range(len(dirs)):
            pts = [rib_pt(k, t) for t in (0.0, 0.3, 0.62, 0.85, 1.0)]
            rr = [0.027, 0.022, 0.016, 0.011, 0.006] if k in (1, 2, 3, 4) else [0.024, 0.018, 0.013, 0.009, 0.005]
            ears.append(add_tube(f"EarRib{s}_{k}", pts, rr, "Bone" if k % 2 == 0 else "Flesh_Pale",
                                 sides=7, samples=3))
        # membrane sheet between ribs
        verts = []
        faces = []
        t_samples = [0.10, 0.26, 0.44, 0.62, 0.80, 1.0]
        u_samples = [0.0, 0.25, 0.5, 0.75, 1.0]
        cols = []
        for k in range(len(dirs) - 1):
            tlist = t_samples
            for ui, u in enumerate(u_samples):
                if k > 0 and ui == 0:
                    continue  # share column with previous interval boundary visually
                dn = dirs[k].lerp(dirs[k + 1], u).normalized()
                L = (lens[k] + (lens[k + 1] - lens[k]) * u) * (1.0 - 0.12 * math.sin(math.pi * u))
                col = []
                for t in tlist:
                    sag = 0.030 * math.sin(math.pi * u) * t
                    p = H + dn * (L * t) + Vector((0.0, -0.075 * t * t - sag, 0.022 * math.sin(math.pi * t) + 0.018 * math.sin(math.pi * u) * t * t))
                    col.append(len(verts))
                    verts.append(tuple(p))
                cols.append(col)
        for ci in range(len(cols) - 1):
            c0, c1 = cols[ci], cols[ci + 1]
            for ti in range(len(t_samples) - 1):
                faces.append((c0[ti], c1[ti], c1[ti + 1], c0[ti + 1]))
        ears.append(add_raw(f"EarMembrane{s}", verts, faces, "Membrane", recalc=False))
        # inner ear cup + glowing sonar core
        body.append(add_sphere(f"EarCup{s}", 0.068, H + Vector((s * 0.02, 0.02, 0.0)), "Flesh_Shadow",
                               scale=(0.8, 0.9, 1.25), subdiv=2))
        body.append(add_torus(f"EarCupRim{s}", 0.07, 0.018, H + Vector((s * 0.055, 0.03, 0.02)), "Flesh_Pale",
                              rot=(0.2, s * 0.9, s * 0.3), major_segs=14, minor_segs=6))
        glow.append(add_sphere(f"EarCore{s}", 0.05, H + Vector((s * 0.07, 0.045, 0.02)), "E_Bio_Green",
                               scale=(0.7, 0.85, 1.25), rot=(0.0, 0.0, s * 0.25), subdiv=2))
        # glowing veins running along two ribs
        for k in (2, 3):
            pts = []
            for t in (0.14, 0.3, 0.5, 0.72, 0.92):
                p = rib_pt(k, t) + Vector((0.0, 0.012, 0.004))
                pts.append(p)
            glow.append(add_tube(f"EarVein{s}_{k}", pts, [0.011, 0.010, 0.009, 0.007, 0.004],
                                 "E_Bio_Green", sides=6, samples=2))

    # ---- Arms + claws --------------------------------------------------------
    for s in (-1.0, 1.0):
        sh = Vector((s * 0.255, 0.175, 1.50))
        el = Vector((s * 0.365, 0.215, 1.155))
        wr = Vector((s * 0.345, 0.545, 0.70))
        body.append(add_tube(f"UpperArm{s}", [sh, sh.lerp(el, 0.5) + Vector((s * 0.02, 0.0, 0.0)), el],
                             [0.065, 0.056, 0.046], "Flesh_Pale", sides=10, samples=4))
        body.append(add_sphere(f"Elbow{s}", 0.052, el, "Chitin_Dark", subdiv=2))
        body.append(_spike(f"ElbowSpike{s}", el + Vector((s * 0.02, -0.02, 0.01)),
                           el + Vector((s * 0.12, -0.16, 0.10)), 0.03, "Bone", sides=7))
        body.append(add_tube(f"Forearm{s}", [el, Vector((s * 0.405, 0.35, 0.985)),
                                             Vector((s * 0.385, 0.47, 0.82)), wr],
                             [0.048, 0.062, 0.046, 0.036], "Flesh_Pale", sides=10, samples=4))
        body.append(add_tube(f"ForearmBone{s}", [el + Vector((0, 0.02, 0.03)),
                                                 Vector((s * 0.41, 0.35, 1.0)),
                                                 Vector((s * 0.388, 0.47, 0.835))],
                             [0.018, 0.016, 0.009], "Bone", sides=6, samples=3))
        body.append(add_tube(f"ForearmSinew{s}", [el + Vector((-s * 0.04, 0.02, 0.0)),
                                                  Vector((s * 0.345, 0.36, 0.975)),
                                                  Vector((s * 0.325, 0.475, 0.82))],
                             [0.015, 0.013, 0.008], "Flesh_Sinew", sides=6, samples=3))
        body.append(add_sphere(f"Wrist{s}", 0.04, wr, "Flesh_Pale", subdiv=2))
        palm = Vector((s * 0.343, 0.585, 0.655))
        body.append(add_sphere(f"Palm{s}", 0.072, palm, "Flesh_Pale", scale=(0.85, 1.25, 0.80), subdiv=2))
        # four long hooked claws + thumb claw
        for j, (dx, ln) in enumerate(((-0.052, 0.235), (-0.018, 0.31), (0.018, 0.32), (0.052, 0.27))):
            base = palm + Vector((dx, 0.045, -0.03))
            p1 = base + Vector((dx * 0.12, 0.07, -0.095))
            p2 = base + Vector((dx * 0.22, 0.105, -ln * 0.62))
            p3 = base + Vector((dx * 0.14, 0.085, -ln * 0.9))
            p4 = base + Vector((dx * 0.05, 0.02, -ln * 1.02))
            claws.append(add_tube(f"FingerClaw{s}_{j}", [base, p1, p2, p3, p4],
                                  [0.03, 0.027, 0.021, 0.013, 0.003], "Claw", sides=8, samples=3))
            body.append(add_sphere(f"Knuckle{s}_{j}", 0.026, base + Vector((dx * 0.1, 0.035, -0.025)),
                                   "Flesh_Shadow", subdiv=1))
        tb = palm + Vector((-s * 0.06, 0.03, 0.0))
        claws.append(add_tube(f"ThumbClaw{s}", [tb, tb + Vector((-s * 0.04, 0.06, -0.07)),
                                                tb + Vector((-s * 0.03, 0.075, -0.16)),
                                                tb + Vector((s * 0.015, 0.035, -0.22))],
                              [0.03, 0.025, 0.016, 0.003], "Claw", sides=8, samples=3))

    # ---- Bunker/cave growth: moss, lichen, rusted restraint ring, mud-caked feet ------
    body.append(add_clump("MossBack", (0.06, 0.05, 1.585), (0.17, 0.11, 0.04), "M_Moss_Dark", seed=1, blobs=4))
    body.append(add_clump("MossHip", (-0.195, -0.03, 1.085), (0.085, 0.10, 0.04), "M_Moss", seed=2, blobs=3))
    body.append(add_clump("MossKneeL", (-0.185, 0.215, 0.665), (0.075, 0.085, 0.035), "M_Moss_Dark", seed=3, blobs=2))
    body.append(add_clump("MossKneeR", (0.19, 0.20, 0.655), (0.06, 0.08, 0.03), "M_Lichen", seed=8, blobs=2))
    body.append(add_clump("LichenSkull", (-0.055, 0.405, 1.862), (0.075, 0.085, 0.026), "M_Lichen", seed=4, blobs=2))
    body.append(add_clump("MudFootL", (-0.165, 0.13, 0.072), (0.15, 0.17, 0.04), "M_Rust_Dark", seed=6, blobs=3))
    body.append(add_clump("MudFootR", (0.165, 0.12, 0.072), (0.15, 0.17, 0.04), "M_Rust_Dark", seed=7, blobs=3))
    body.append(add_streak("HarnessRust", (0.03, -0.012, 1.53), 0.10, width=0.036, thick=0.016, mat="M_Rust", seed=5))
    body.append(add_torus("HarnessRustRing", 0.212, 0.03, (0.0, 0.16, 1.49), "M_Rust", rot=(0.30, 0.0, 0.0),
                          arc=1.1, start=0.3, major_segs=10, minor_segs=6))
    for s in (-1.0, 1.0):
        ears.append(add_clump(f"EarMoss{s}", (s * 0.215, 0.33, 1.60), (0.075, 0.065, 0.075), "M_Moss_Dark",
                              seed=10 + int(s), blobs=2))

    join(body, "Listener_Body", pivot=(0.0, 0.0, 0.0))
    join(claws, "Listener_Claws", pivot=(0.0, 0.0, 0.0))
    join(ears, "Listener_Ears", pivot=EAR_HUB)
    join(glow, "Listener_SonarGlow", pivot=EAR_HUB)
    return finish_asset()


# ===========================================================================
# LURKER
# ===========================================================================

LURKER_EYE_PIVOT = (0.0, 0.675, 0.605)


def _lurker_leg(body, s, hip_y, foot_y, foot_x, knee_z, knee_y, spread=1.0):
    """Four-segment spindly leg: coxa -> femur (high knee) -> tibia -> tarsus claw."""
    s = s
    hip = Vector((s * 0.135, hip_y, 0.585))
    coxa = Vector((s * 0.245, hip_y + 0.015 * (1 if foot_y > hip_y else -1), 0.615))
    knee = Vector((s * (0.36 * spread), knee_y, knee_z))
    mid = Vector((s * (0.56 * spread), foot_y + (0.07 if foot_y > 0 else -0.07), 0.47))
    foot = Vector((s * (foot_x), foot_y + (0.05 if foot_y > 0 else -0.05), 0.035))
    tag = f"{'F' if foot_y > 0 else 'R'}{'L' if s < 0 else 'R'}"
    body.append(add_tube(f"Coxa{tag}", [hip, coxa], [0.058, 0.05], "Flesh_Shadow", sides=8, samples=2))
    body.append(add_sphere(f"HipJoint{tag}", 0.062, hip, "Chitin_Dark", subdiv=2))
    body.append(add_sphere(f"CoxaJoint{tag}", 0.055, coxa, "Chitin_Dark", subdiv=2))
    body.append(add_tube(f"Femur{tag}", [coxa, coxa.lerp(knee, 0.5) + Vector((s * 0.03, 0.0, 0.035)), knee],
                         [0.052, 0.045, 0.04], "Chitin_Pale", sides=8, samples=3))
    body.append(add_sphere(f"Knee{tag}", 0.055, knee, "Chitin_Dark", scale=(1.0, 1.1, 1.0), subdiv=2))
    body.append(_spike(f"KneeSpur{tag}", knee + Vector((0, 0, 0.02)), knee + Vector((s * 0.035, 0.01, 0.15)),
                       0.026, "Bone", sides=6))
    body.append(add_tube(f"Tibia{tag}", [knee, knee.lerp(mid, 0.55) + Vector((s * 0.03, 0.0, 0.02)), mid],
                         [0.04, 0.034, 0.03], "Chitin_Pale", sides=8, samples=3))
    body.append(add_sphere(f"Ankle{tag}", 0.038, mid, "Chitin_Dark", subdiv=2))
    body.append(add_tube(f"Tarsus{tag}", [mid, mid.lerp(foot, 0.5) + Vector((s * 0.01, 0.0, 0.03)), foot],
                         [0.03, 0.022, 0.005], "Claw", sides=7, samples=3))
    # pale armor ridge on femur
    body.append(add_tube(f"FemurRidge{tag}", [coxa.lerp(knee, 0.2) + Vector((0, 0, 0.035)),
                                              coxa.lerp(knee, 0.65) + Vector((0, 0, 0.04)),
                                              knee + Vector((0, 0, 0.035))],
                         [0.012, 0.016, 0.01], "Bone", sides=5, samples=2))


def _lurker():
    reset("enemy_lurker", meta={
        "category": "enemy",
        "description": "Lurker: low spindly pale chitin crawler (~1.1 m tall, ~1.8 m long). Four "
                       "many-jointed legs with high knees, folded abdomen arch, spider-like cluster "
                       "of glowing violet eyes, dark maw with mandibles.",
        "height_m": 1.12,
        "notes": "Nodes: Lurker_Body (origin at feet center), Lurker_EyeCluster (pivot at eye "
                 "cluster, emissive Eye_Violet; pulse/scale for aggression).",
    })
    body, eyes = [], []
    # ---- Thorax + carapace plates -------------------------------------------
    body.append(add_tube("Thorax", [(0.0, -0.34, 0.56), (0.0, -0.12, 0.585), (0.0, 0.14, 0.60),
                                    (0.0, 0.36, 0.555), (0.0, 0.46, 0.54)],
                         [0.13, 0.165, 0.175, 0.15, 0.125], "Flesh_Shadow", sides=12, samples=4))
    # peaked roof-shaped carapace plates (profile in XZ extruded along Y)
    roof = [(-0.19, 0.0), (-0.125, 0.075), (-0.04, 0.105), (0.04, 0.105), (0.125, 0.075), (0.19, 0.0),
            (0.15, -0.045), (-0.15, -0.045)]
    body.append(add_prism("CarapaceRear", roof, 0.27, (0.0, -0.235, 0.665), "Chitin_Pale",
                          rot=(0.10, 0.0, 0.0), axis="Y", bevel=0.022))
    body.append(add_prism("CarapaceMid", roof, 0.30, (0.0, 0.035, 0.695), "Chitin_Pale",
                          rot=(0.03, 0.0, 0.0), axis="Y", bevel=0.024, scale=(1.06, 1.0, 1.08)))
    body.append(add_prism("CarapaceFront", roof, 0.24, (0.0, 0.265, 0.675), "Chitin_Dark",
                          rot=(-0.16, 0.0, 0.0), axis="Y", bevel=0.022, scale=(0.95, 1.0, 0.96)))
    body.append(add_sphere("CarapaceBoss", 0.06, (0.0, 0.04, 0.80), "Chitin_Dark", scale=(0.9, 1.6, 0.55), subdiv=2))
    # dorsal ridge spikes along thorax
    for i, (y, z, h) in enumerate(((-0.30, 0.76, 0.10), (-0.10, 0.81, 0.14), (0.10, 0.80, 0.12), (0.28, 0.73, 0.09))):
        body.append(_spike(f"ThoraxSpike{i}", (0.0, y, z), (0.0, y - 0.05, z + h), 0.03, "Bone", sides=6))

    # ---- Folded abdomen arch -------------------------------------------------
    abd_pts = [(0.0, -0.36, 0.655), (0.0, -0.60, 0.75), (0.0, -0.79, 0.875), (0.0, -0.80, 0.975),
               (0.0, -0.61, 1.02), (0.0, -0.38, 0.97), (0.0, -0.24, 0.885)]
    body.append(add_tube("AbdomenCore", abd_pts, [0.105, 0.11, 0.105, 0.095, 0.085, 0.07, 0.035],
                         "Flesh_Shadow", sides=10, samples=4))
    seg_t = [(0.03, 0.115, "Chitin_Pale"), (0.18, 0.12, "Chitin_Pale"), (0.34, 0.118, "Chitin_Dark"),
             (0.50, 0.108, "Chitin_Pale"), (0.66, 0.095, "Chitin_Pale"), (0.82, 0.075, "Chitin_Dark"),
             (0.95, 0.045, "Claw")]

    def abd_point(t):
        # piecewise linear along abd_pts
        f = t * (len(abd_pts) - 1)
        i = min(int(f), len(abd_pts) - 2)
        u = f - i
        return Vector(abd_pts[i]).lerp(Vector(abd_pts[i + 1]), u)

    for i, (t, r, m) in enumerate(seg_t):
        p = abd_point(t)
        nxt = abd_point(min(t + 0.05, 1.0))
        tang = (nxt - p).normalized()
        rot = Vector((0, 0, 1)).rotation_difference(tang).to_euler()
        body.append(add_sphere(f"AbdomenShell{i}", r, p, m, scale=(1.22, 0.72, 1.0), rot=rot, subdiv=2))
        # dorsal spike perpendicular to the arch
        out = Vector((0.0, tang.z, -tang.y)).normalized()  # rotate tangent -90 in YZ -> points outward from arch
        if out.z < 0:
            out = -out
        if i < 6:
            body.append(_spike(f"AbdomenSpike{i}", p + out * (r * 0.7), p + out * (r + 0.095 + 0.018 * (i % 2)),
                               0.026, "Bone", sides=6, bulge=0.0))
    # rear telson / stinger hooking backward-down
    body.append(add_tube("Telson", [(0.0, -0.76, 0.86), (0.0, -0.89, 0.85), (0.0, -0.99, 0.80),
                                    (0.0, -1.03, 0.72)], [0.055, 0.045, 0.03, 0.004], "Chitin_Pale",
                         sides=8, samples=3))

    # ---- Head: wedge mask, maw, mandibles, teeth ----------------------------
    body.append(add_sphere("Cranium", 0.125, (0.0, 0.47, 0.575), "Chitin_Dark", scale=(1.12, 1.18, 0.90), subdiv=2))
    mask = [(-0.16, 0.0), (-0.125, 0.085), (-0.05, 0.125), (0.0, 0.135), (0.05, 0.125), (0.125, 0.085),
            (0.16, 0.0), (0.105, -0.07), (0.0, -0.10), (-0.105, -0.07)]
    body.append(add_prism("HeadMask", mask, 0.25, (0.0, 0.565, 0.555), "Chitin_Pale",
                          rot=(-0.24, 0.0, 0.0), axis="Y", bevel=0.022))
    body.append(add_prism("HeadRidge", [(-0.03, 0.0), (0.0, 0.055), (0.03, 0.0)], 0.26, (0.0, 0.57, 0.675),
                          "Chitin_Dark", rot=(-0.24, 0.0, 0.0), axis="Y", bevel=0.008))
    # dark maw cavity
    body.append(add_sphere("MawCavity", 0.085, (0.0, 0.615, 0.44), "Maw", scale=(1.0, 1.15, 0.85), subdiv=2))
    # upper mandibles (curved pincers)
    for s in (-1.0, 1.0):
        body.append(add_tube(f"MandibleUpper{s}", [(s * 0.115, 0.575, 0.475), (s * 0.135, 0.68, 0.465),
                                                   (s * 0.10, 0.775, 0.445), (s * 0.035, 0.825, 0.43),
                                                   (-s * 0.012, 0.80, 0.425)],
                             [0.042, 0.036, 0.028, 0.016, 0.004], "Chitin_Pale", sides=8, samples=3))
        body.append(add_tube(f"MandibleLower{s}", [(s * 0.075, 0.565, 0.39), (s * 0.085, 0.665, 0.385),
                                                   (s * 0.045, 0.735, 0.385), (s * 0.0, 0.765, 0.39)],
                             [0.032, 0.026, 0.018, 0.004], "Claw", sides=8, samples=3))
        body.append(_spike(f"MandibleSpur{s}", (s * 0.125, 0.62, 0.49), (s * 0.18, 0.65, 0.575), 0.02, "Bone", sides=6))
    # needle teeth in two rows
    for i in range(5):
        x = -0.052 + i * 0.026
        body.append(_spike(f"ToothUpper{i}", (x, 0.675, 0.485), (x * 0.8, 0.70, 0.415), 0.012, "Bone", sides=5))
        body.append(_spike(f"ToothLower{i}", (x * 0.85, 0.655, 0.40), (x * 0.75, 0.685, 0.455), 0.011, "Bone", sides=5))
    # small sensory palps / antennae above eyes
    for s in (-1.0, 1.0):
        body.append(add_tube(f"Antenna{s}", [(s * 0.06, 0.62, 0.66), (s * 0.11, 0.72, 0.74),
                                             (s * 0.16, 0.80, 0.70), (s * 0.19, 0.85, 0.62)],
                             [0.016, 0.012, 0.008, 0.003], "Chitin_Dark", sides=6, samples=3))

    # ---- Glowing eye cluster (separate node) ---------------------------------
    eye_specs = [
        (0.068, 0.688, 0.642, 0.034), (-0.068, 0.688, 0.642, 0.034),
        (0.026, 0.716, 0.652, 0.024), (-0.026, 0.716, 0.652, 0.024),
        (0.104, 0.648, 0.602, 0.017), (-0.104, 0.648, 0.602, 0.017),
        (0.043, 0.712, 0.588, 0.016), (-0.043, 0.712, 0.588, 0.016),
        (0.0, 0.724, 0.618, 0.014),
    ]
    for i, (x, y, z, r) in enumerate(eye_specs):
        body.append(add_sphere(f"EyeSocket{i}", r + 0.012, (x, y - 0.004, z), "M_Black", scale=(1.0, 0.6, 1.0), subdiv=1))
        eyes.append(add_sphere(f"Eye{i}", r, (x, y, z), "Eye_Violet", subdiv=2))
    # faint violet bioluminescence deep in the maw (part of eye cluster material set)
    eyes.append(add_sphere("MawGlow", 0.036, (0.0, 0.63, 0.448), "Eye_Violet", scale=(1.2, 0.8, 0.7), subdiv=1))

    # ---- Legs (4 walking) + pedipalp arms ------------------------------------
    # Front pair, rear pair (hip_y, foot_y, foot_x, knee_z, knee_y, spread)
    for s in (-1.0, 1.0):
        _lurker_leg(body, s, hip_y=0.235, foot_y=0.33, foot_x=0.60, knee_z=0.885, knee_y=0.30, spread=1.0)
        _lurker_leg(body, s, hip_y=-0.20, foot_y=-0.36, foot_x=0.63, knee_z=0.90, knee_y=-0.44, spread=1.04)
        # pedipalp arms flanking the maw
        body.append(add_tube(f"PedipalpBase{s}", [(s * 0.135, 0.415, 0.485), (s * 0.245, 0.54, 0.42),
                                                  (s * 0.235, 0.665, 0.335), (s * 0.165, 0.755, 0.285)],
                             [0.044, 0.04, 0.032, 0.026], "Chitin_Pale", sides=8, samples=3))
        body.append(add_sphere(f"PedipalpElbow{s}", 0.044, (s * 0.245, 0.545, 0.42), "Chitin_Dark", subdiv=2))
        body.append(add_tube(f"PedipalpClaw{s}", [(s * 0.235, 0.665, 0.335), (s * 0.19, 0.76, 0.295),
                                                  (s * 0.11, 0.82, 0.30), (s * 0.045, 0.83, 0.33)],
                             [0.03, 0.026, 0.018, 0.004], "Claw", sides=8, samples=3))
        body.append(_spike(f"PedipalpSpur{s}", (s * 0.25, 0.58, 0.40), (s * 0.33, 0.60, 0.46), 0.022, "Bone", sides=6))
        # abdominal flank plates / tattered membrane fins
        wv = [(s * 0.14, -0.02, 0.70), (s * 0.26, -0.10, 0.63), (s * 0.24, -0.25, 0.60), (s * 0.15, -0.20, 0.67)]
        body.append(add_raw(f"FlankMembrane{s}", wv, [(0, 1, 2, 3)], "Membrane"))

    # ---- Bunker growth: moss and lichen on the carapace, rusted cable dangling from the flank
    body.append(add_clump("MossCarapaceA", (-0.055, -0.06, 0.805), (0.17, 0.20, 0.045), "M_Moss_Dark", seed=11, blobs=4))
    body.append(add_clump("LichenCarapace", (0.065, 0.21, 0.785), (0.12, 0.14, 0.035), "M_Lichen", seed=12, blobs=3))
    body.append(add_clump("MossAbdomen", (0.015, -0.60, 1.00), (0.16, 0.17, 0.045), "M_Moss", seed=13, blobs=3))
    body.append(add_clump("MossHead", (-0.10, 0.50, 0.665), (0.08, 0.10, 0.03), "M_Moss_Dark", seed=15, blobs=2))
    body.append(add_clump("MudFootFL", (-0.61, 0.37, 0.085), (0.12, 0.11, 0.04), "M_Rust_Dark", seed=14, blobs=2))
    body.append(add_clump("MudFootRR", (0.63, -0.48, 0.085), (0.13, 0.11, 0.04), "M_Rust", seed=16, blobs=2))
    body.append(add_tube("RustedCable", [(0.17, 0.10, 0.60), (0.215, 0.06, 0.48), (0.20, 0.0, 0.36),
                                         (0.14, 0.03, 0.33), (0.11, 0.07, 0.38)],
                         [0.016, 0.015, 0.013, 0.011, 0.006], "M_Rust", sides=6, samples=3))

    join(body, "Lurker_Body", pivot=(0.0, 0.0, 0.0))
    join(eyes, "Lurker_EyeCluster", pivot=LURKER_EYE_PIVOT)
    return finish_asset()


# ===========================================================================
# MIMIC TELL PROP (cracked visor + staring eye)
# ===========================================================================

def _mimic_tell():
    reset("mimic_tell_eye", meta={
        "category": "prop",
        "description": "Mimic 'tell' prop: cracked operator visor shard with a single staring eye "
                       "and violet iris behind it (~0.34 x 0.14 x 0.22 m).",
        "notes": "Nodes: MimicTell_Visor (shell/origin center), MimicTell_Eye (pivot at eye centre; "
                 "pulse iris emission for the tell).",
    }, )
    visor, eye_parts = [], []
    # frame/cradle: helmet-front shaped shell with visor recess, slightly tilted
    tilt = -0.18
    visor.append(add_box("TellBackPlate", (0.34, 0.045, 0.19), (0.0, 0.0, 0.0), "M_Steel_Dark", rot=(tilt, 0.0, 0.0), bevel=0.03))
    visor.append(add_box("TellBezelTop", (0.32, 0.06, 0.036), (0.0, 0.04, 0.10), "M_Steel_Dark", rot=(tilt, 0.0, 0.0), bevel=0.014))
    visor.append(add_box("TellBezelBottom", (0.30, 0.06, 0.034), (0.0, 0.04, -0.10), "M_Steel_Dark", rot=(tilt, 0.0, 0.0), bevel=0.014))
    for s in (-1.0, 1.0):
        visor.append(add_box(f"TellBezelSide{s}", (0.04, 0.06, 0.20), (s * 0.15, 0.035, 0.0), "M_Steel_Dark",
                             rot=(tilt, 0.0, 0.0), bevel=0.014))
        visor.append(add_cyl(f"TellSidePod{s}", 0.05, 0.05, (s * 0.175, 0.0, 0.0), "M_Steel_Dark",
                             rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.01))
    visor.append(add_box("TellCrackCorePlate", (0.24, 0.03, 0.155), (0.0, 0.035, 0.0), "M_Black", rot=(tilt, 0.0, 0.0), bevel=0.012))
    # visor shards: mostly intact upper-left pane plus jagged detached shards
    def shard(name, pts, mat, y=0.062, thick=0.012):
        return add_prism(name, pts, thick, (0.0, y, 0.0), mat, rot=(tilt, 0.0, 0.0), axis="Y", bevel=0.004)
    visor.append(shard("TellShardA", [(-0.255, -0.055), (-0.10, -0.09), (-0.03, -0.01), (-0.11, 0.08), (-0.245, 0.06)], "VisorGlow"))
    visor.append(shard("TellShardB", [(-0.085, -0.092), (0.035, -0.075), (0.06, -0.005), (-0.015, -0.012)], "VisorGlow"))
    visor.append(shard("TellShardC", [(0.08, -0.088), (0.085, 0.01), (0.15, -0.11), (0.12, -0.085)], "M_Glass"))
    visor.append(shard("TellShardD", [(0.16, 0.02), (0.255, 0.055), (0.23, -0.045), (0.15, -0.02)], "VisorGlow"))
    visor.append(shard("TellShardE", [(0.10, 0.095), (0.235, 0.075), (0.20, 0.03), (0.12, 0.04)], "M_Glass"))
    # dark V-shaped crack lines across the opening (what remains of the lens)
    visor.append(add_box("TellCrackLineA", (0.012, 0.012, 0.17), (-0.06, 0.07, -0.005), "M_Black", rot=(tilt, 0.30, 0.0), bevel=0.003))
    visor.append(add_box("TellCrackLineB", (0.012, 0.012, 0.14), (0.02, 0.07, -0.03), "M_Black", rot=(tilt, -0.45, 0.0), bevel=0.003))
    # dangling cable + small LED
    visor.append(add_tube("TellCable", [(-0.14, -0.02, -0.085), (-0.19, -0.06, -0.12), (-0.21, -0.03, -0.19),
                                        (-0.16, 0.0, -0.23)], [0.014, 0.012, 0.009, 0.005], "M_Rubber", sides=6, samples=4))
    visor.append(add_sphere("TellLed", 0.012, (0.125, 0.062, 0.118), "E_Amber", subdiv=1))

    # staring eye behind the visor
    eye_c = Vector((0.012, 0.028, -0.006))
    eye_parts.append(add_sphere("Eyeball", 0.068, eye_c, "Bone_White", scale=(1.0, 0.72, 1.0), subdiv=3))
    eye_parts.append(add_sphere("Iris", 0.032, eye_c + Vector((0.0, 0.036, 0.0)), "Eye_Violet", scale=(1.0, 0.45, 1.0), subdiv=2))
    eye_parts.append(add_sphere("Pupil", 0.014, eye_c + Vector((0.0, 0.049, 0.0)), "M_Black", scale=(0.75, 0.4, 1.25), subdiv=2))
    # engorged optic nerve / veins wrapping the eyeball
    for k, ang in enumerate((0.4, 2.0, 3.6, 5.1)):
        dx, dz = math.cos(ang) * 0.052, math.sin(ang) * 0.052
        eye_parts.append(add_tube(f"EyeVein{k}", [eye_c + Vector((dx * 1.3, -0.01, dz * 1.3)),
                                                  eye_c + Vector((dx * 0.95, 0.03, dz * 0.95)),
                                                  eye_c + Vector((dx * 0.52, 0.044, dz * 0.52))],
                                  [0.011, 0.009, 0.004], "Flesh_Sinew", sides=6, samples=3))

    # Note: Bone_White material defined locally
    join(visor, "MimicTell_Visor", pivot=(0.0, 0.0, 0.0))
    join(eye_parts, "MimicTell_Eye", pivot=tuple(eye_c))
    return finish_asset()


def build():
    return {
        "enemy_listener": _listener(),
        "enemy_lurker": _lurker(),
        "mimic_tell_eye": _mimic_tell(),
    }
