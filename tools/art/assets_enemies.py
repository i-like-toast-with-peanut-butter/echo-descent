"""Enemy models: Lurker (chitin crawler) and Mimic tell prop.

Expansion M1 history: the old eyed / ear-fan Listener became the sighted Watcher
(assets_watcher.py, `enemy_watcher.glb`). The blind Listener was then rebuilt from scratch as
"The Tympanum" in assets_listener.py (`enemy_listener.glb`: non-humanoid blooming ear-dish
sound-hunter, zero eyes). This module now only builds the Lurker and the Mimic tell prop:

  enemy_lurker.glb   : Lurker_Body (origin), Lurker_EyeCluster (emissive violet)
  mimic_tell_eye.glb : MimicTell_Visor, MimicTell_Eye (staring eyeball, pivot at eye center)

Blender coords: +Y front, +X right, +Z up. Godot: -Z front, +X right, +Y up, origin at feet.
Blender coords: +Y front, +X right, +Z up. Godot: -Z front, +X right, +Y up, origin at feet.
"""
import math

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_group, add_prism, add_raw, add_sphere,
                     add_streak, add_torus, add_tube, finish_asset, get_mat, join, parent_to, reset,
                     set_pivot, _xform, _asset)
from mathutils import Euler, Matrix, Vector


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
# LURKER
# ===========================================================================

LURKER_EYE_PIVOT = (0.0, 0.675, 0.605)


def _lurker_leg(s, hip_y, foot_y, foot_x, knee_z, knee_y, spread=1.0):
    """Four-segment spindly leg split into two articulated nodes:

    * `Lurker_Leg_{FL|FR|RL|RR}`  - HipJoint, Coxa, CoxaJoint, Femur, FemurRidge (pivot at the hip)
    * `Lurker_Shin_{FL|FR|RL|RR}` - child at the knee pivot: Knee, KneeSpur, Tibia, Ankle, Tarsus claw

    Returns (leg_obj, shin_obj, hip, knee, mid, foot, tag).
    """
    s = s
    hip = Vector((s * 0.135, hip_y, 0.585))
    coxa = Vector((s * 0.245, hip_y + 0.015 * (1 if foot_y > hip_y else -1), 0.615))
    knee = Vector((s * (0.36 * spread), knee_y, knee_z))
    mid = Vector((s * (0.56 * spread), foot_y + (0.07 if foot_y > 0 else -0.07), 0.47))
    foot = Vector((s * (foot_x), foot_y + (0.05 if foot_y > 0 else -0.05), 0.035))
    tag = f"{'F' if foot_y > 0 else 'R'}{'L' if s < 0 else 'R'}"
    leg, shin = [], []
    leg.append(add_tube(f"Coxa{tag}", [hip, coxa], [0.058, 0.05], "Flesh_Shadow", sides=8, samples=2))
    leg.append(add_sphere(f"HipJoint{tag}", 0.062, hip, "Chitin_Dark", subdiv=2))
    leg.append(add_sphere(f"CoxaJoint{tag}", 0.055, coxa, "Chitin_Dark", subdiv=2))
    leg.append(add_tube(f"Femur{tag}", [coxa, coxa.lerp(knee, 0.5) + Vector((s * 0.03, 0.0, 0.035)), knee],
                        [0.052, 0.045, 0.04], "Chitin_Pale", sides=8, samples=3))
    # pale armor ridge on femur
    leg.append(add_tube(f"FemurRidge{tag}", [coxa.lerp(knee, 0.2) + Vector((0, 0, 0.035)),
                                             coxa.lerp(knee, 0.65) + Vector((0, 0, 0.04)),
                                             knee + Vector((0, 0, 0.035))],
                        [0.012, 0.016, 0.01], "Bone", sides=5, samples=2))
    shin.append(add_sphere(f"Knee{tag}", 0.055, knee, "Chitin_Dark", scale=(1.0, 1.1, 1.0), subdiv=2))
    shin.append(_spike(f"KneeSpur{tag}", knee + Vector((0, 0, 0.02)), knee + Vector((s * 0.035, 0.01, 0.15)),
                       0.026, "Bone", sides=6))
    shin.append(add_tube(f"Tibia{tag}", [knee, knee.lerp(mid, 0.55) + Vector((s * 0.03, 0.0, 0.02)), mid],
                         [0.04, 0.034, 0.03], "Chitin_Pale", sides=8, samples=3))
    shin.append(add_sphere(f"Ankle{tag}", 0.038, mid, "Chitin_Dark", subdiv=2))
    shin.append(add_tube(f"Tarsus{tag}", [mid, mid.lerp(foot, 0.5) + Vector((s * 0.01, 0.0, 0.03)), foot],
                         [0.03, 0.022, 0.005], "Claw", sides=7, samples=3))
    leg_ob = join(leg, f"Lurker_Leg_{tag}", pivot=tuple(hip))
    shin_ob = join(shin, f"Lurker_Shin_{tag}", pivot=tuple(knee))
    return leg_ob, shin_ob, hip, knee, mid, foot, tag


def _lurker():
    reset("enemy_lurker", meta={
        "category": "enemy",
        "description": "Lurker: low spindly pale chitin crawler (~1.1 m tall, ~1.8 m long). Four "
                       "many-jointed legs with high knees, folded abdomen arch, spider-like cluster "
                       "of glowing violet eyes, dark maw with mandibles.",
        "height_m": 1.12,
        "notes": "Articulated nodes (world pivots Godot): Lurker_Body (origin at feet centre; thorax, "
                 "carapace, folded abdomen, telson, head, maw, eye sockets), root sibling "
                 "Lurker_EyeCluster (pivot (0, 0.605, -0.675) = eye cluster, emissive Eye_Violet; "
                 "pulse/scale for aggression). Legs (4): Lurker_Leg_FL/FR/RL/RR (hip pivots "
                 "(-/+0.135, 0.585, -0.235 front / +0.200 rear); coxa, femur, ridge) each with child "
                 "Lurker_Shin_FL/FR/RL/RR (knee pivots (-/+0.360, 0.885, -0.300) front, "
                 "(-/+0.374, 0.900, +0.440) rear; knee, spur, tibia, ankle, tarsus claw). "
                 "Lurker_Mandible_L/R (pivots (-/+0.115, 0.475, -0.575); upper/lower pincers + spur), "
                 "Lurker_Pedipalp_L/R (pivots (-/+0.135, 0.485, -0.415); pedipalp base/elbow/claw/spur).",
    })
    body, eyes = [], []
    mand = {-1.0: [], 1.0: []}
    palp = {-1.0: [], 1.0: []}
    leg_nodes = []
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
    # upper + lower mandibles (curved pincers) + spurs -> Lurker_Mandible_L / Lurker_Mandible_R
    for s in (-1.0, 1.0):
        mand[s].append(add_tube(f"MandibleUpper{s}", [(s * 0.115, 0.575, 0.475), (s * 0.135, 0.68, 0.465),
                                                      (s * 0.10, 0.775, 0.445), (s * 0.035, 0.825, 0.43),
                                                      (-s * 0.012, 0.80, 0.425)],
                                [0.042, 0.036, 0.028, 0.016, 0.004], "Chitin_Pale", sides=8, samples=3))
        mand[s].append(add_tube(f"MandibleLower{s}", [(s * 0.075, 0.565, 0.39), (s * 0.085, 0.665, 0.385),
                                                      (s * 0.045, 0.735, 0.385), (s * 0.0, 0.765, 0.39)],
                                [0.032, 0.026, 0.018, 0.004], "Claw", sides=8, samples=3))
        mand[s].append(_spike(f"MandibleSpur{s}", (s * 0.125, 0.62, 0.49), (s * 0.18, 0.65, 0.575), 0.02, "Bone", sides=6))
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

    # ---- Legs (4 walking, each its own hip-pivoted node + knee-pivoted shin child) + pedipalps ----
    # Front pair, rear pair (hip_y, foot_y, foot_x, knee_z, knee_y, spread)
    for s in (-1.0, 1.0):
        leg_nodes.append(_lurker_leg(s, hip_y=0.235, foot_y=0.33, foot_x=0.60, knee_z=0.885, knee_y=0.30, spread=1.0)[:2])
        leg_nodes.append(_lurker_leg(s, hip_y=-0.20, foot_y=-0.36, foot_x=0.63, knee_z=0.90, knee_y=-0.44, spread=1.04)[:2])
        # pedipalp arms flanking the maw -> Lurker_Pedipalp_L / Lurker_Pedipalp_R
        palp[s].append(add_tube(f"PedipalpBase{s}", [(s * 0.135, 0.415, 0.485), (s * 0.245, 0.54, 0.42),
                                                     (s * 0.235, 0.665, 0.335), (s * 0.165, 0.755, 0.285)],
                                [0.044, 0.04, 0.032, 0.026], "Chitin_Pale", sides=8, samples=3))
        palp[s].append(add_sphere(f"PedipalpElbow{s}", 0.044, (s * 0.245, 0.545, 0.42), "Chitin_Dark", subdiv=2))
        palp[s].append(add_tube(f"PedipalpClaw{s}", [(s * 0.235, 0.665, 0.335), (s * 0.19, 0.76, 0.295),
                                                     (s * 0.11, 0.82, 0.30), (s * 0.045, 0.83, 0.33)],
                                [0.03, 0.026, 0.018, 0.004], "Claw", sides=8, samples=3))
        palp[s].append(_spike(f"PedipalpSpur{s}", (s * 0.25, 0.58, 0.40), (s * 0.33, 0.60, 0.46), 0.022, "Bone", sides=6))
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

    body_ob = join(body, "Lurker_Body", pivot=(0.0, 0.0, 0.0))
    for leg_ob, shin_ob in leg_nodes:
        parent_to(leg_ob, body_ob)
        parent_to(shin_ob, leg_ob)
    for s, side in ((-1.0, "L"), (1.0, "R")):
        m_ob = join(mand[s], f"Lurker_Mandible_{side}", pivot=(s * 0.115, 0.575, 0.475))
        p_ob = join(palp[s], f"Lurker_Pedipalp_{side}", pivot=(s * 0.135, 0.415, 0.485))
        parent_to(m_ob, body_ob)
        parent_to(p_ob, body_ob)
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
        "enemy_lurker": _lurker(),
        "mimic_tell_eye": _mimic_tell(),
    }
