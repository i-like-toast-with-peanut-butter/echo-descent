"""The Watcher - sighted stalker built from the old eyed/ear-fan Listener asset (M1 expansion).

The original eyed Listener geometry is preserved here and adapted as a distinct sighted hunter:
leaner / more upright forward-stalking pose, reduced ribbed ear-fans repurposed as sensory crests,
prominent glowing eyes (amber E_Gaze_Amber primary pair + teal E_Cyan auxiliary pair, dark pupils
Eye_Dark), long hooked claws, pale worn flesh with moss/grime. Origin at feet, facing Godot -Z.

Milestone 6.5 Phase A articulated hierarchy (world pivots in Godot coords; GLB children use
parent-relative local transforms; rest pose / tris / bounds unchanged):
  Watcher_Body            (0, 0, 0)                 root: pelvis, spine, ribcage, chest core, harness, glow
  ├─ Watcher_Head         (0, 1.550, -0.192)       neck base: neck, skull, brow, mouth, ear cups
  │  ├─ Watcher_Eyes      (0, 1.757, -0.509)       amber + teal eye cluster (unchanged pivot)
  │  ├─ Watcher_Ear_L     (-0.111, 1.735, -0.284)  left fan crest (ribs, membrane, glow, moss)
  │  └─ Watcher_Ear_R     (0.111, 1.735, -0.284)   right fan crest
  ├─ Watcher_Leg_L        (-0.127, 0.990, 0.019)   hip pivot: thigh
  │  └─ Watcher_Shin_L    (-0.174, 0.620, -0.232)  knee pivot: knee, shin, ankle, foot, talons
  ├─ Watcher_Leg_R        (0.127, 0.990, 0.019)    (+ child Watcher_Shin_R)
  └─ Watcher_Claws        (0, 0, 0)                group node (no mesh) holding both arms
     ├─ Watcher_Arm_L     (-0.240, 1.500, -0.140)  shoulder pivot: shoulder, pauldron, upper arm
     │  └─ Watcher_Forearm_L (-0.343, 1.155, -0.204) elbow pivot: elbow/spike, forearm, wrist, palm
     │     └─ Watcher_Claw_L (-0.322, 0.655, -0.609) wrist/palm pivot: 4 hooked finger claws + thumb claw
     └─ Watcher_Arm_R / Watcher_Forearm_R / Watcher_Claw_R (mirrored +X)
"""
import math

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_group, add_prism, add_raw, add_sphere,
                     add_streak, add_torus, add_tube, finish_asset, get_mat, join, parent_to, reset,
                     set_pivot, _xform, _asset)
from mathutils import Matrix, Vector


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


EAR_HUB = (0.118, 0.335, 1.735)

# rest-pose shear applied to all Watcher geometry (leaner, slightly more upright forward-stalking pose)
WATCHER_XF = Matrix(((0.94, 0.0, 0.0, 0.0),
                     (0.0, 1.0, -0.070, 0.070),
                     (0.0, 0.0, 1.0, 0.0),
                     (0.0, 0.0, 0.0, 1.0)))

# joint pivots in pre-shear Blender space (transformed by WATCHER_XF into world pivots)
NECK_JOINT = (0.0, 0.230, 1.550)
HIP_JOINT = (0.135, -0.020, 0.990)
KNEE_JOINT = (0.185, 0.205, 0.620)
SHOULDER_JOINT = (0.255, 0.175, 1.500)
ELBOW_JOINT = (0.365, 0.215, 1.155)
WRIST_JOINT = (0.343, 0.585, 0.655)
EYES_PIVOT_POST = (0.0, 0.509, 1.757)   # already authored in post-shear space (unchanged)


def _jpt(j, s=1.0):
    """Post-shear world pivot (Blender coords) for a mirrored (+X) pre-shear joint."""
    v = WATCHER_XF @ Vector((j[0] * s, j[1], j[2]))
    return (v.x, v.y, v.z)


def _watcher():
    reset("enemy_watcher", meta={
        "category": "enemy",
        "description": "The Watcher: sighted stalker built from the old eyed/ear-fan Listener asset "
                       "(~2.0 m): leaner, more upright forward-stalking pose, reduced ribbed sensory crests, "
                       "prominent amber glowing eyes (E_Gaze_Amber) with dark pupils + teal auxiliary eyes, "
                       "long hooked claws, pale worn flesh, exposed ribs, grime and moss.",
        "height_m": 2.05,
        "notes": "Articulated nodes (world pivots Godot): Watcher_Body (origin at feet; pelvis/torso/ribs/"
                 "harness/chest core), child Watcher_Head (neck pivot (0, 1.550, -0.192); neck, skull, brow, "
                 "mouth, ear cups) with children Watcher_Eyes (unchanged face pivot (0, 1.757, -0.509); "
                 "amber E_Gaze_Amber + teal E_Cyan + Eye_Dark) and Watcher_Ear_L/R (fan crests, pivots "
                 "(-/+0.111, 1.735, -0.284)). Legacy name Watcher_Claws is a group node at origin holding "
                 "Watcher_Arm_L/R (shoulder pivots (-/+0.240, 1.500, -0.140)) -> Watcher_Forearm_L/R (elbow "
                 "pivots (-/+0.343, 1.155, -0.204)) -> Watcher_Claw_L/R (wrist/palm pivots (-/+0.322, 0.655, "
                 "-0.609); claws). Legs: Watcher_Leg_L/R (hip pivots (-/+0.127, 0.990, 0.019)) -> "
                 "Watcher_Shin_L/R (knee pivots (-/+0.174, 0.620, -0.232); knee, shin, foot, three-toed "
                 "talons). Child bones inherit the parent bone's transform.",
    })
    core, head, eyes = [], [], []
    ears = {-1.0: [], 1.0: []}
    thigh = {-1.0: [], 1.0: []}
    shin = {-1.0: [], 1.0: []}
    arm_up = {-1.0: [], 1.0: []}
    arm_fore = {-1.0: [], 1.0: []}
    arm_claw = {-1.0: [], 1.0: []}

    # ---- Legs (digitigrade): thigh -> Watcher_Leg_L/R, knee/shin/foot -> child Watcher_Shin_L/R ----
    for s in (-1.0, 1.0):
        th = thigh[s]
        sh = shin[s]
        hip = Vector((s * 0.135, -0.02, 0.99))
        knee = Vector((s * 0.185, 0.205, 0.62))
        ankle = Vector((s * 0.165, -0.075, 0.245))
        ball = Vector((s * 0.165, 0.125, 0.062))
        # thigh
        th.append(add_tube(f"Thigh{s}", [hip, hip.lerp(knee, 0.45) + Vector((s * 0.02, 0.02, 0.0)), knee],
                           [0.098, 0.08, 0.052], "Flesh_Pale", sides=10, samples=4))
        # shin
        sh.append(add_tube(f"Shin{s}", [knee, knee.lerp(ankle, 0.35) + Vector((s * 0.02, 0.03, 0.0)),
                                        knee.lerp(ankle, 0.72), ankle],
                           [0.054, 0.05, 0.038, 0.03], "Flesh_Pale", sides=10, samples=4))
        # knee cap + patella spike + shin bone ridge
        sh.append(add_sphere(f"KneeCap{s}", 0.058, knee, "Chitin_Dark", scale=(0.9, 1.1, 1.15), subdiv=2))
        sh.append(_spike(f"KneeSpike{s}", knee + Vector((0, 0.04, 0.02)),
                         knee + Vector((s * 0.03, 0.16, 0.10)), 0.03, "Bone", sides=7))
        sh.append(add_tube(f"ShinBone{s}", [knee + Vector((0, 0.045, -0.02)),
                                            knee.lerp(ankle, 0.4) + Vector((s * 0.02, 0.065, 0.0)),
                                            ankle + Vector((0, 0.03, 0.04))],
                           [0.018, 0.016, 0.011], "Bone", sides=6, samples=3))
        # ankle + foot
        sh.append(add_sphere(f"Ankle{s}", 0.042, ankle, "Chitin_Dark", subdiv=2))
        sh.append(add_tube(f"Foot{s}", [ankle, Vector((s * 0.165, 0.045, 0.13)), ball],
                           [0.032, 0.03, 0.036], "Flesh_Shadow", sides=8, samples=3))
        sh.append(add_sphere(f"Ball{s}", 0.045, ball, "Flesh_Pale", scale=(1.25, 1.0, 0.7), subdiv=2))
        for j, dx in enumerate((-0.06, 0.0, 0.06)):
            ln = 0.24 if j == 1 else 0.20
            base = ball + Vector((dx * 0.6, 0.02, 0.0))
            mid1 = base + Vector((dx * 0.4, 0.085, -0.004))
            mid2 = base + Vector((dx * 0.8, ln * 0.75, -0.022))
            tip = base + Vector((dx * 0.95, ln, -0.036))
            sh.append(add_tube(f"Toe{s}_{j}", [base, mid1, mid2, tip], [0.026, 0.022, 0.013, 0.003],
                               "Claw", sides=7, samples=3))

    # ---- Pelvis / spine / abdomen -> Watcher_Body ------------------------------------------
    core.append(add_sphere("Pelvis", 0.13, (0.0, -0.01, 1.02), "Flesh_Pale", scale=(1.12, 0.78, 0.82), subdiv=2))
    for s in (-1.0, 1.0):
        core.append(add_sphere(f"HipSocket{s}", 0.085, (s * 0.12, -0.02, 1.0), "Flesh_Shadow", subdiv=2))
        core.append(add_box(f"HipBone{s}", (0.05, 0.10, 0.13), (s * 0.195, -0.0, 1.03), "Bone",
                            rot=(0.0, s * 0.25, 0.0), bevel=0.02))
    core.append(add_tube("Spine", [(0.0, -0.04, 1.03), (0.0, 0.0, 1.18), (0.0, 0.07, 1.34),
                                   (0.0, 0.15, 1.48), (0.0, 0.235, 1.565)],
                         [0.105, 0.085, 0.08, 0.075, 0.062], "Flesh_Shadow", sides=10, samples=4))
    core.append(add_sphere("Gut", 0.075, (0.0, 0.075, 1.11), "Flesh_Pale", scale=(1.0, 0.9, 1.25), subdiv=2))
    # exposed vertebrae knobs along the back
    for i in range(7):
        t = i / 6.0
        z = 1.10 + t * 0.45
        y = -0.035 + t * t * 0.24
        core.append(add_sphere(f"Vertebra{i}", 0.03, (0.0, y - 0.075, z), "Bone", scale=(0.9, 1.0, 1.25), subdiv=1))

    # ---- Ribcage (pale bone arcs around glowing core) -----------------------
    core.append(add_sphere("ChestCore", 1.0, (0.0, 0.105, 1.36), "E_Bio_Green",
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
            core.append(add_tube(f"Rib{i}_{s}", pts, 0.0175, "Bone", sides=7, samples=3))
            # torn membrane webbing on the back half of each rib pair
            if i in (1, 2, 3):
                wv = [(s * a * 0.45, cy - b * 0.80, z + 0.018), (s * a * 0.92, cy - b * 0.20, z + 0.018),
                      (s * a * 0.92, cy - b * 0.20, z - 0.048), (s * a * 0.45, cy - b * 0.80, z - 0.030)]
                core.append(add_raw(f"RibWeb{i}_{s}", wv, [(0, 1, 2, 3)], "Membrane"))
    core.append(add_tube("Sternum", [(0.0, 0.185, 1.50), (0.0, 0.225, 1.40), (0.0, 0.195, 1.26)],
                         [0.022, 0.02, 0.016], "Bone", sides=7, samples=3))
    # dark torn flesh draped under the lower ribs
    core.append(add_tube("AbdominalTatter", [(-0.10, 0.10, 1.26), (-0.04, 0.15, 1.20), (0.0, 0.16, 1.17),
                                             (0.05, 0.15, 1.21), (0.10, 0.10, 1.26)],
                         [0.028, 0.024, 0.02, 0.024, 0.028], "Flesh_Shadow", sides=7, samples=3))

    # ---- Shoulder girdle, harness, fused tech module, cables ---------------
    for s in (-1.0, 1.0):
        core.append(add_tube(f"Clavicle{s}", [(0.0, 0.215, 1.545), (s * 0.13, 0.20, 1.545), (s * 0.25, 0.175, 1.50)],
                             [0.038, 0.035, 0.042], "Bone", sides=8, samples=3))
        core.append(add_sphere(f"Shoulder{s}", 0.068, (s * 0.255, 0.175, 1.50), "Flesh_Shadow", subdiv=2))
        # upward scapula spikes
        core.append(_spike(f"ScapulaSpike{s}", (s * 0.17, 0.125, 1.55), (s * 0.27, 0.03, 1.76), 0.034, "Bone", sides=7))
        core.append(_spike(f"ScapulaSpikeB{s}", (s * 0.08, 0.11, 1.53), (s * 0.12, -0.02, 1.68), 0.026, "Bone", sides=7))
    # rusty restraint harness ring + back module
    core.append(add_torus("HarnessRing", 0.205, 0.024, (0.0, 0.16, 1.50), "M_Steel_Dark",
                          rot=(0.30, 0.0, 0.0), major_segs=20, minor_segs=6, scale=(1.0, 0.82, 1.0)))
    core.append(add_box("HarnessModule", (0.18, 0.08, 0.135), (0.0, 0.03, 1.475), "M_Steel_Dark",
                        rot=(0.22, 0.0, 0.0), bevel=0.022))
    core.append(add_box("HarnessModuleCap", (0.13, 0.03, 0.04), (0.0, -0.005, 1.53), "M_Steel",
                        rot=(0.22, 0.0, 0.0), bevel=0.01))
    core.append(add_sphere("HarnessLed", 0.014, (0.055, -0.012, 1.505), "E_Bio_Green", subdiv=1))
    # spine cables: rubber + glowing conduit
    core.append(add_tube("CableA", [(0.045, 0.33, 1.73), (0.06, 0.22, 1.64), (0.075, 0.09, 1.52),
                                    (0.06, 0.01, 1.47)], 0.015, "M_Rubber", sides=6, samples=4))
    core.append(add_tube("CableB", [(-0.045, 0.33, 1.74), (-0.07, 0.24, 1.62), (-0.08, 0.10, 1.50),
                                    (-0.055, 0.01, 1.46)], 0.014, "M_Rubber", sides=6, samples=4))
    core.append(add_tube("CableDangleA", [(-0.07, 0.02, 1.44), (-0.12, -0.04, 1.34), (-0.11, -0.08, 1.22),
                                          (-0.15, -0.05, 1.12)], [0.016, 0.014, 0.011, 0.006], "Flesh_Sinew",
                         sides=6, samples=4))
    core.append(add_tube("CableDangleB", [(0.075, 0.015, 1.43), (0.13, -0.05, 1.32), (0.14, -0.06, 1.18)],
                         [0.015, 0.012, 0.006], "M_Rubber", sides=6, samples=4))
    core.append(add_tube("SpineConduit", [(0.0, 0.295, 1.70), (0.0, 0.17, 1.59), (0.0, 0.06, 1.51),
                                          (0.0, -0.005, 1.455)], [0.012, 0.014, 0.014, 0.011],
                         "E_Bio_Green", sides=6, samples=4))

    # ---- Neck + head -> Watcher_Head (child of Watcher_Body) ----------------
    head.append(add_tube("Neck", [(0.0, 0.22, 1.555), (0.0, 0.30, 1.63), (0.0, 0.385, 1.70)],
                         [0.075, 0.062, 0.068], "Flesh_Pale", sides=10, samples=4))
    head_c = Vector((0.0, 0.435, 1.752))
    head.append(add_sphere("Skull", 0.118, head_c, "Flesh_Pale", scale=(0.88, 1.14, 1.18), rot=(-0.18, 0.0, 0.0),
                           subdiv=3))
    # brow ridge
    head.append(add_tube("BrowRidge", [(-0.092, 0.515, 1.782), (-0.045, 0.545, 1.792), (0.0, 0.552, 1.79),
                                       (0.045, 0.545, 1.792), (0.092, 0.515, 1.782)],
                         [0.016, 0.02, 0.02, 0.02, 0.016], "Flesh_Shadow", sides=7, samples=3))
    # (Watcher) no stitched sockets: the old eye beds are replaced by sunken cheek/orbital ridges
    # that frame the prominent glowing eye clusters built below into the Watcher_Eyes node
    for s in (-1.0, 1.0):
        head.append(add_tube(f"Cheek{s}", [(s * 0.095, 0.50, 1.735), (s * 0.088, 0.530, 1.706),
                                           (s * 0.060, 0.545, 1.672)], [0.016, 0.018, 0.014], "Flesh_Pale",
                             sides=7, samples=3))
        head.append(add_tube(f"OrbitalBrow{s}", [(s * 0.020, 0.542, 1.792), (s * 0.050, 0.548, 1.800),
                                                 (s * 0.084, 0.525, 1.788)], [0.012, 0.015, 0.011],
                             "Flesh_Pale", sides=7, samples=3))
    # stitched mouth gash
    head.append(add_sphere("MouthGash", 0.05, (0.0, 0.538, 1.684), "Maw", scale=(1.35, 0.30, 0.72), subdiv=2))
    for i in range(7):
        x = -0.075 + i * 0.025
        head.append(add_box(f"MouthStitch{i}", (0.011, 0.014, 0.062 + (0.012 if i % 2 == 0 else 0.0)),
                            (x, 0.548, 1.684), "Bone", rot=(0.0, 0.0, 0.06 * (-1 if i % 2 else 1)), bevel=0.004))
    head.append(add_box("MouthSeam", (0.105, 0.01, 0.009), (0.0, 0.547, 1.684), "Flesh_Sinew", bevel=0.003))
    # small jagged teeth poking from the seam
    for i, (x, up) in enumerate(((-0.055, 1), (-0.028, -1), (0.0, 1), (0.03, -1), (0.058, 1))):
        head.append(_spike(f"SeamTooth{i}", (x, 0.548, 1.684), (x + 0.006, 0.56, 1.684 + up * 0.04), 0.009,
                           "Bone", sides=5))
    # cranial tech staples (fused electrodes)
    for i, (x, z) in enumerate(((-0.06, 1.83), (-0.02, 1.855), (0.03, 1.85), (0.068, 1.825))):
        head.append(add_cyl(f"CranialStaple{i}", 0.012, 0.05, (x, 0.42, z), "M_Steel_Light",
                            rot=(0.15, 0.0, 0.1 * i - 0.15), segs=6))

    # ---- Ears: huge ribbed fan membranes + sonar glow -> Watcher_Ear_L / Watcher_Ear_R -----------
    for s in (-1.0, 1.0):
        ear = ears[s]
        H = Vector((s * 0.118, 0.335, 1.735))
        dirs = [Vector((s * 0.05, -0.06, 1.0)), Vector((s * 0.36, -0.13, 0.92)),
                Vector((s * 0.68, -0.19, 0.72)), Vector((s * 0.90, -0.24, 0.42)),
                Vector((s * 0.98, -0.22, 0.08)), Vector((s * 0.86, -0.18, -0.28))]
        dirs = [d.normalized() for d in dirs]
        lens = [0.23, 0.31, 0.37, 0.40, 0.35, 0.27]

        def rib_pt(k, t):
            dn = dirs[k]
            p = H + dn * (lens[k] * t) + Vector((0.0, -0.075 * t * t, 0.022 * math.sin(math.pi * t)))
            return p

        # ribs
        for k in range(len(dirs)):
            pts = [rib_pt(k, t) for t in (0.0, 0.3, 0.62, 0.85, 1.0)]
            rr = [0.027, 0.022, 0.016, 0.011, 0.006] if k in (1, 2, 3, 4) else [0.024, 0.018, 0.013, 0.009, 0.005]
            ear.append(add_tube(f"EarRib{s}_{k}", pts, rr, "Bone" if k % 2 == 0 else "Flesh_Pale",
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
        ear.append(add_raw(f"EarMembrane{s}", verts, faces, "Membrane", recalc=False))
        # inner ear cup (head) + glowing sonar core (ear node)
        head.append(add_sphere(f"EarCup{s}", 0.068, H + Vector((s * 0.02, 0.02, 0.0)), "Flesh_Shadow",
                               scale=(0.8, 0.9, 1.25), subdiv=2))
        head.append(add_torus(f"EarCupRim{s}", 0.07, 0.018, H + Vector((s * 0.055, 0.03, 0.02)), "Flesh_Pale",
                              rot=(0.2, s * 0.9, s * 0.3), major_segs=14, minor_segs=6))
        ear.append(add_sphere(f"EarCore{s}", 0.05, H + Vector((s * 0.07, 0.045, 0.02)), "E_Bio_Green",
                              scale=(0.7, 0.85, 1.25), rot=(0.0, 0.0, s * 0.25), subdiv=2))
        # glowing veins running along two ribs
        for k in (2, 3):
            pts = []
            for t in (0.14, 0.3, 0.5, 0.72, 0.92):
                p = rib_pt(k, t) + Vector((0.0, 0.012, 0.004))
                pts.append(p)
            ear.append(add_tube(f"EarVein{s}_{k}", pts, [0.011, 0.010, 0.009, 0.007, 0.004],
                                "E_Bio_Green", sides=6, samples=2))

    # ---- Watcher glowing optics (Watcher_Eyes node, child of Watcher_Head): amber pair + teal aux ----
    for s in (-1.0, 1.0):
        ex = s * 0.047
        # dark wet orbital rim framing each enlarged amber eye
        eyes.append(add_torus(f"EyeRim{s}", 0.036, 0.008, (ex, 0.553, 1.757), "Flesh_Shadow",
                              rot=(PI * 0.5, 0.0, 0.0), major_segs=14, minor_segs=5))
        eyes.append(add_sphere(f"EyeGlobe{s}", 0.032, (ex, 0.563, 1.757), "E_Gaze_Amber",
                               scale=(1.05, 0.86, 0.95), subdiv=2))
        eyes.append(add_sphere(f"EyeIris{s}", 0.012, (ex, 0.589, 1.757), "Eye_Dark",
                               scale=(0.62, 0.45, 1.45), subdiv=1))
        eyes.append(add_sphere(f"EyeGlint{s}", 0.006, (ex - s * 0.007, 0.595, 1.765), "E_Gaze_Amber",
                               subdiv=1))
        # smaller teal auxiliary eyes set at the outer eye corners
        eyes.append(add_torus(f"EyeAuxRim{s}", 0.018, 0.005, (s * 0.089, 0.516, 1.776), "Flesh_Shadow",
                              rot=(PI * 0.5, 0.0, s * 0.55), major_segs=10, minor_segs=4))
        eyes.append(add_sphere(f"EyeAux{s}", 0.015, (s * 0.089, 0.519, 1.776), "E_Cyan",
                               scale=(1.0, 0.75, 0.95), subdiv=1))
        eyes.append(add_sphere(f"EyeAuxPupil{s}", 0.0065, (s * 0.089, 0.530, 1.776), "Eye_Dark",
                               subdiv=1))

    # ---- Arms + claws: shoulder -> elbow -> wrist (Watcher_Arm / Forearm / Claw _L/_R) ----------
    for s in (-1.0, 1.0):
        up = arm_up[s]
        fo = arm_fore[s]
        cl = arm_claw[s]
        sh = Vector((s * 0.255, 0.175, 1.50))
        el = Vector((s * 0.365, 0.215, 1.155))
        wr = Vector((s * 0.345, 0.545, 0.70))
        up.append(add_tube(f"UpperArm{s}", [sh, sh.lerp(el, 0.5) + Vector((s * 0.02, 0.0, 0.0)), el],
                           [0.065, 0.056, 0.046], "Flesh_Pale", sides=10, samples=4))
        fo.append(add_sphere(f"Elbow{s}", 0.052, el, "Chitin_Dark", subdiv=2))
        fo.append(_spike(f"ElbowSpike{s}", el + Vector((s * 0.02, -0.02, 0.01)),
                         el + Vector((s * 0.12, -0.16, 0.10)), 0.03, "Bone", sides=7))
        fo.append(add_tube(f"Forearm{s}", [el, Vector((s * 0.405, 0.35, 0.985)),
                                           Vector((s * 0.385, 0.47, 0.82)), wr],
                           [0.048, 0.062, 0.046, 0.036], "Flesh_Pale", sides=10, samples=4))
        fo.append(add_tube(f"ForearmBone{s}", [el + Vector((0, 0.02, 0.03)),
                                               Vector((s * 0.41, 0.35, 1.0)),
                                               Vector((s * 0.388, 0.47, 0.835))],
                           [0.018, 0.016, 0.009], "Bone", sides=6, samples=3))
        fo.append(add_tube(f"ForearmSinew{s}", [el + Vector((-s * 0.04, 0.02, 0.0)),
                                                Vector((s * 0.345, 0.36, 0.975)),
                                                Vector((s * 0.325, 0.475, 0.82))],
                           [0.015, 0.013, 0.008], "Flesh_Sinew", sides=6, samples=3))
        fo.append(add_sphere(f"Wrist{s}", 0.04, wr, "Flesh_Pale", subdiv=2))
        palm = Vector((s * 0.343, 0.585, 0.655))
        fo.append(add_sphere(f"Palm{s}", 0.072, palm, "Flesh_Pale", scale=(0.85, 1.25, 0.80), subdiv=2))
        # four long hooked claws + thumb claw (Watcher_Claw_L/R, wrist/palm pivot)
        for j, (dx, ln) in enumerate(((-0.052, 0.235), (-0.018, 0.31), (0.018, 0.32), (0.052, 0.27))):
            base = palm + Vector((dx, 0.045, -0.03))
            p1 = base + Vector((dx * 0.12, 0.07, -0.095))
            p2 = base + Vector((dx * 0.22, 0.105, -ln * 0.62))
            p3 = base + Vector((dx * 0.14, 0.085, -ln * 0.9))
            p4 = base + Vector((dx * 0.05, 0.02, -ln * 1.02))
            cl.append(add_tube(f"FingerClaw{s}_{j}", [base, p1, p2, p3, p4],
                               [0.03, 0.027, 0.021, 0.013, 0.003], "Claw", sides=8, samples=3))
            fo.append(add_sphere(f"Knuckle{s}_{j}", 0.026, base + Vector((dx * 0.1, 0.035, -0.025)),
                                 "Flesh_Shadow", subdiv=1))
        tb = palm + Vector((-s * 0.06, 0.03, 0.0))
        cl.append(add_tube(f"ThumbClaw{s}", [tb, tb + Vector((-s * 0.04, 0.06, -0.07)),
                                             tb + Vector((-s * 0.03, 0.075, -0.16)),
                                             tb + Vector((s * 0.015, 0.035, -0.22))],
                           [0.03, 0.025, 0.016, 0.003], "Claw", sides=8, samples=3))

    # ---- Bunker/cave growth: moss, lichen, rusted restraint ring, mud-caked feet ------
    core.append(add_clump("MossBack", (0.06, 0.05, 1.585), (0.17, 0.11, 0.04), "M_Moss_Dark", seed=1, blobs=4))
    core.append(add_clump("MossHip", (-0.195, -0.03, 1.085), (0.085, 0.10, 0.04), "M_Moss", seed=2, blobs=3))
    shin[-1.0].append(add_clump("MossKneeL", (-0.185, 0.215, 0.665), (0.075, 0.085, 0.035), "M_Moss_Dark", seed=3, blobs=2))
    shin[1.0].append(add_clump("MossKneeR", (0.19, 0.20, 0.655), (0.06, 0.08, 0.03), "M_Lichen", seed=8, blobs=2))
    head.append(add_clump("LichenSkull", (-0.055, 0.405, 1.862), (0.075, 0.085, 0.026), "M_Lichen", seed=4, blobs=2))
    shin[-1.0].append(add_clump("MudFootL", (-0.165, 0.13, 0.072), (0.15, 0.17, 0.04), "M_Rust_Dark", seed=6, blobs=3))
    shin[1.0].append(add_clump("MudFootR", (0.165, 0.12, 0.072), (0.15, 0.17, 0.04), "M_Rust_Dark", seed=7, blobs=3))
    core.append(add_streak("HarnessRust", (0.03, -0.012, 1.53), 0.10, width=0.036, thick=0.016, mat="M_Rust", seed=5))
    core.append(add_torus("HarnessRustRing", 0.212, 0.03, (0.0, 0.16, 1.49), "M_Rust", rot=(0.30, 0.0, 0.0),
                          arc=1.1, start=0.3, major_segs=10, minor_segs=6))
    for s in (-1.0, 1.0):
        ears[s].append(add_clump(f"EarMoss{s}", (s * 0.215, 0.33, 1.60), (0.075, 0.065, 0.075), "M_Moss_Dark",
                                 seed=10 + int(s), blobs=2))

    # leaner, slightly more upright forward-stalking pose (x 0.94, gentle upper-body shear)
    all_parts = (core + head + eyes + ears[-1.0] + ears[1.0] + thigh[-1.0] + thigh[1.0] + shin[-1.0] + shin[1.0]
                 + arm_up[-1.0] + arm_up[1.0] + arm_fore[-1.0] + arm_fore[1.0] + arm_claw[-1.0] + arm_claw[1.0])
    for ob in all_parts:
        ob.data.transform(WATCHER_XF)

    # ---- join into named nodes and build the articulated hierarchy -------------------------------
    body_ob = join(core, "Watcher_Body", pivot=(0.0, 0.0, 0.0))
    head_ob = join(head, "Watcher_Head", pivot=_jpt(NECK_JOINT))
    parent_to(head_ob, body_ob)
    eyes_ob = join(eyes, "Watcher_Eyes", pivot=EYES_PIVOT_POST)
    parent_to(eyes_ob, head_ob)
    for s, side in ((-1.0, "L"), (1.0, "R")):
        ear_ob = join(ears[s], f"Watcher_Ear_{side}", pivot=_jpt(EAR_HUB, s))
        parent_to(ear_ob, head_ob)
        leg_ob = join(thigh[s], f"Watcher_Leg_{side}", pivot=_jpt(HIP_JOINT, s))
        parent_to(leg_ob, body_ob)
        shin_ob = join(shin[s], f"Watcher_Shin_{side}", pivot=_jpt(KNEE_JOINT, s))
        parent_to(shin_ob, leg_ob)
    claws_grp = add_group("Watcher_Claws", pivot=(0.0, 0.0, 0.0))
    parent_to(claws_grp, body_ob)
    for s, side in ((-1.0, "L"), (1.0, "R")):
        arm_ob = join(arm_up[s], f"Watcher_Arm_{side}", pivot=_jpt(SHOULDER_JOINT, s))
        fore_ob = join(arm_fore[s], f"Watcher_Forearm_{side}", pivot=_jpt(ELBOW_JOINT, s))
        claw_ob = join(arm_claw[s], f"Watcher_Claw_{side}", pivot=_jpt(WRIST_JOINT, s))
        parent_to(arm_ob, claws_grp)
        parent_to(fore_ob, arm_ob)
        parent_to(claw_ob, fore_ob)
    return finish_asset()


def build():
    return {"enemy_watcher": _watcher()}
