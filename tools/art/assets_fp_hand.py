"""First-person viewmodel hands (fp_hand_r.glb required, fp_hand_l.glb left support hand).

Camera-space conventions (Godot): camera looks along -Z, +Y up, +X right. The model is authored
with Blender +Y = Godot -Z (forward), +X right, +Z up.
  * Origin (0, 0, 0) = palm / grip centre: the held item's grip sits at the origin with its long
    axis roughly along Godot Z, pointing forward along -Z (e.g. item_flashlight lens towards -Z).
  * Right hand (FP_HandR): fingers + thumb curl around the grip axis (clear bore r ~0.034 for an
    implied 6-7 cm diameter handle); forearm sleeve runs back toward +Z (towards the camera),
    down (-Y) and slightly right (+X). Put it at roughly camera-local (0.24, -0.24, -0.38) with a
    slight inward yaw (~ +0.16 rad about Godot Y, turning the hand toward the screen centre).
  * Left hand (FP_HandL): support hand cupping from below-left around the same axis; put it
    further forward/lower-left, e.g. camera-local (-0.16, -0.26, -0.52) for two-handed holds.
Nodes: FP_HandR / FP_HandL (origin = grip), FP_Cuff + FP_Sleeve (pivot at the wrist).
Sleeve canvas uses Suit_Base (tintable via ArtLibrary.tint_operator); glove rubber, steel gauntlet,
khaki wrap, faded amber band, rust/grime. No emissive materials.
"""
import math

from mathutils import Vector

from lib_art import (PI, add_box, add_clump, add_cyl, add_sphere, add_torus, add_tube,
                     finish_asset, join, reset)

_FINGER_Y = [0.050, 0.016, -0.018, -0.050]
_FINGER_SCALE = [1.0, 1.0, 0.95, 0.86]


def _align_z(d):
    """Euler rotating local +Z onto direction d (for cylinders/tori along an arbitrary axis)."""
    return Vector((0.0, 0.0, 1.0)).rotation_difference(Vector(d).normalized()).to_euler()


def _rot_y_to(d):
    """Euler rotating local +Y onto direction d (for boxes whose long side is local Y)."""
    return Vector((0.0, 1.0, 0.0)).rotation_difference(Vector(d).normalized()).to_euler()


def _build_fingers(hand, side, wrist_points, sgn):
    """Four curled glove fingers + armour plates + knuckles around the grip bore.

    wrist_points: list of 5 Blender points from knuckle (back of hand) around the grip to the tip.
    sgn: +1 right hand wraps from +X under to -X; -1 left hand wraps from -X under to +X.
    """
    for i, (y, sc) in enumerate(zip(_FINGER_Y, _FINGER_SCALE)):
        pts = [(p[0], p[1] + y + (0.004 if 0 < j < 4 else 0.0), p[2]) for j, p in enumerate(wrist_points)]
        radii = [0.0245 * sc, 0.0235 * sc, 0.021 * sc, 0.018 * sc, 0.0125 * sc]
        hand.append(add_tube(f"Finger_{i}", pts, radii, "M_Rubber", sides=8, samples=3))
        hand.append(add_sphere(f"Knuckle_{i}", 0.0265 * sc, (pts[0][0] - sgn * 0.004, pts[0][1], pts[0][2] + 0.004),
                               "M_Rubber", subdiv=2))
        # small armoured finger-back plate over the proximal phalanx
        hand.append(add_box(f"FingerPlate_{i}", (0.024, 0.034, 0.03),
                            (pts[1][0] + sgn * 0.012, pts[1][1], pts[1][2] + 0.021), "M_Steel_Dark",
                            rot=(0.0, sgn * 0.35, 0.0), bevel=0.008))


def _build_cuff_and_sleeve(cuff, sleeve, wrist, d, side_tag, sgn):
    """Worn armoured cuff + canvas/gauntlet forearm running from wrist along direction d."""
    W = Vector(wrist)
    dv = Vector(d).normalized()
    rot = _align_z(dv)
    # --- cuff (FP_Cuff) - kept slim so the wrist ring does not crowd the lower-right of the frame ---
    cuff.append(add_sphere("WristJoint", 0.050, tuple(W), "M_Rubber", subdiv=2))
    cuff.append(add_cyl("CuffSeal", 0.051, 0.028, tuple(W + dv * 0.004), "M_Rubber", rot=rot, segs=14, bevel=0.008))
    cuff.append(add_cyl("CuffBarrel", 0.056, 0.060, tuple(W + dv * 0.036), "M_Steel_Light", rot=rot, segs=14, bevel=0.013))
    cuff.append(add_cyl("CuffStrap", 0.0585, 0.02, tuple(W + dv * 0.058), "M_Steel_Dark", rot=rot, segs=14, bevel=0.006))
    buckle_pos = W + dv * 0.058 + Vector((0.0, 0.0, 0.060))
    cuff.append(add_box("CuffBuckle", (0.030, 0.034, 0.016), tuple(buckle_pos), "M_Amber", bevel=0.006))
    cuff.append(add_clump("CuffRust", tuple(W + dv * 0.046 + Vector((sgn * 0.042, 0.0, -0.032))),
                          (0.050, 0.070, 0.028), "M_Rust", seed=61 + sgn, blobs=2))
    # --- sleeve (FP_Sleeve): slimmer worn canvas forearm with gauntlet, band and wrap ---
    p0 = W + dv * 0.062
    p1 = W + dv * 0.16
    p2 = W + dv * 0.27
    p3 = W + dv * 0.42
    sleeve.append(add_tube("SleeveCanvas", [tuple(p0), tuple(p1), tuple(p2), tuple(p3)],
                           [0.050, 0.056, 0.062, 0.068], "Suit_Base", sides=12, samples=4))
    # ribbed rubber seals near the wrist
    sleeve.append(add_torus("SleeveSealA", 0.053, 0.010, tuple(W + dv * 0.085), "M_Rubber", rot=rot,
                            major_segs=14, minor_segs=5))
    sleeve.append(add_torus("SleeveSealB", 0.0555, 0.011, tuple(W + dv * 0.118), "M_Rubber", rot=rot,
                            major_segs=14, minor_segs=5))
    # faded amber hazard band + khaki cloth wrap
    sleeve.append(add_cyl("SleeveBand", 0.064, 0.026, tuple(W + dv * 0.192), "M_Amber", rot=rot, segs=14, bevel=0.006))
    sleeve.append(add_cyl("SleeveWrap", 0.0665, 0.050, tuple(W + dv * 0.245), "M_Khaki", rot=rot, segs=14, bevel=0.006))
    sleeve.append(add_cyl("SleeveWrapStitch", 0.068, 0.011, tuple(W + dv * 0.262), "M_Rubber", rot=rot, segs=14))
    # armoured gauntlet plate on the outer/top side of the forearm
    rot_y = _rot_y_to(dv)
    A = W + dv * 0.185
    plate_c = A + Vector((sgn * 0.016, 0.0, 0.043))
    sleeve.append(add_box("GauntletPlate", (0.076, 0.195, 0.085), tuple(plate_c), "M_Steel_Dark", rot=rot_y, bevel=0.022))
    sleeve.append(add_box("GauntletRidge", (0.032, 0.175, 0.026), tuple(A + Vector((sgn * 0.012, 0.0, 0.049))),
                          "M_Steel", rot=rot_y, bevel=0.009))
    sleeve.append(add_box("GauntletEdge", (0.018, 0.15, 0.026), tuple(A + Vector((-sgn * 0.032, 0.0, 0.038))),
                          "M_Steel_Light", rot=rot_y, bevel=0.006))
    for k, t in enumerate((0.11, 0.27)):
        p = W + dv * t + Vector((sgn * 0.030, 0.0, 0.041))
        sleeve.append(add_sphere(f"GauntletRivet{k}", 0.010, tuple(p), "M_Steel_Light", subdiv=1))
    # bare-metal scratch, rust bloom on the plate edge, damp grime near the elbow
    sleeve.append(add_box("GauntletScratch", (0.050, 0.014, 0.012), tuple(plate_c + Vector((sgn * 0.016, -0.05, 0.044))),
                          "M_Bare", rot=(0.0, sgn * 0.4, 0.0), bevel=0.004))
    sleeve.append(add_clump("GauntletRust", tuple(A + Vector((-sgn * 0.018, -0.08, 0.040))),
                            (0.052, 0.09, 0.03), "M_Rust", seed=71 + sgn, blobs=3))
    sleeve.append(add_clump("SleeveGrime", tuple(W + dv * 0.33 + Vector((sgn * 0.026, 0.0, 0.028))),
                            (0.06, 0.12, 0.026), "M_Rust_Dark", seed=73 + sgn, blobs=3))


def _hand_r():
    reset("fp_hand_r", meta={
        "category": "viewmodel",
        "description": "First-person right hand viewmodel: worn rubber bunker glove gripping an implied "
                       "handle through the origin (bore r~0.034 along Godot Z), armoured finger backs + "
                       "knuckle bar, steel cuff, olive canvas sleeve with armoured gauntlet plate, faded "
                       "amber band, khaki wrap, rust/grime. ~0.25 x 0.21 x 0.50 m, forearm toward +Z.",
        "notes": "Origin = palm/grip centre (held item grip goes here; item long axis ~Godot Z pointing -Z). "
                 "Camera-space suggestion: (0.24, -0.24, -0.38), slight inward yaw ~ +0.16 rad about Y. "
                 "Nodes: FP_HandR (pivot origin), FP_Cuff + FP_Sleeve (pivot wrist Godot (0.058, -0.035, 0.082)). "
                 "Suit_Base sleeve is tintable with ArtLibrary.tint_operator; no emissive materials.",
    })
    hand, cuff, sleeve = [], [], []
    # --- glove palm + armoured back of hand ---
    hand.append(add_box("GlovePalm", (0.068, 0.125, 0.105), (0.081, 0.0, -0.002), "M_Rubber",
                        rot=(0.04, 0.0, -0.10), bevel=0.03))
    hand.append(add_sphere("PalmHeel", 0.038, (0.066, -0.048, -0.032), "M_Rubber", scale=(0.9, 1.1, 0.85), subdiv=2))
    hand.append(add_box("GloveBackPlate", (0.03, 0.102, 0.075), (0.109, -0.004, 0.002), "M_Steel_Dark",
                        rot=(0.04, 0.0, -0.10), bevel=0.014))
    hand.append(add_box("KnuckleBar", (0.03, 0.116, 0.034), (0.094, 0.0, 0.038), "M_Steel_Dark",
                        rot=(0.04, 0.0, -0.10), bevel=0.012))
    for i, y in enumerate(_FINGER_Y):
        hand.append(add_sphere(f"KnuckleRivet_{i}", 0.011, (0.110, y * 0.95, 0.034), "M_Steel_Light", subdiv=1))
    hand.append(add_box("GloveStrap", (0.012, 0.075, 0.012), (0.083, -0.03, -0.055), "M_Steel_Light",
                        rot=(0.04, 0.0, -0.10), bevel=0.004))
    hand.append(add_clump("GloveGrime", (0.066, 0.03, -0.05), (0.05, 0.08, 0.03), "M_Rust_Dark", seed=81, blobs=2))
    # --- four fingers wrapping under the grip (knuckle +X, over the bottom, tips curl up -X) ---
    _build_fingers(hand, "R", [(0.084, 0.0, 0.030), (0.073, 0.0, -0.032), (0.024, 0.0, -0.059),
                               (-0.030, 0.0, -0.046), (-0.056, 0.0, -0.011)], 1.0)
    # --- thumb wrapping over the top of the grip toward the left (kept low so the held item stays visible) ---
    thumb_pts = [(0.070, -0.050, 0.040), (0.052, -0.008, 0.060), (0.002, 0.026, 0.059),
                 (-0.040, 0.040, 0.041), (-0.057, 0.036, 0.024)]
    hand.append(add_tube("Thumb", thumb_pts, [0.028, 0.026, 0.023, 0.019, 0.012], "M_Rubber", sides=9, samples=3))
    hand.append(add_sphere("ThumbBase", 0.030, thumb_pts[0], "M_Rubber", subdiv=2))
    hand.append(add_sphere("ThumbGuard", 0.021, (0.050, -0.004, 0.064), "M_Steel_Dark", subdiv=2))
    hand.append(add_sphere("ThumbTip", 0.0135, thumb_pts[-1], "M_Rubber", subdiv=1))

    wrist = (0.058, -0.082, -0.035)
    d = (0.102 - wrist[0], -0.42 - wrist[1], -0.20 - wrist[2])     # toward elbow / camera
    _build_cuff_and_sleeve(cuff, sleeve, wrist, d, "R", 1.0)

    join(hand, "FP_HandR", pivot=(0.0, 0.0, 0.0))
    join(cuff, "FP_Cuff", pivot=wrist)
    join(sleeve, "FP_Sleeve", pivot=wrist)
    return finish_asset()


def _hand_l():
    reset("fp_hand_l", meta={
        "category": "viewmodel",
        "description": "First-person left support hand viewmodel (optional companion to fp_hand_r): worn "
                       "rubber glove cupping an implied handle from below-left around the origin, armoured "
                       "back, cuff + olive canvas sleeve with gauntlet plate, amber band, khaki wrap. "
                       "~0.25 x 0.21 x 0.50 m, forearm toward +Z.",
        "notes": "Origin = support grip centre (sits under/left of the held item axis). Camera-space "
                 "suggestion for two-handed holds: (-0.16, -0.26, -0.52) with yaw ~ +0.20 rad. "
                 "Nodes: FP_HandL (pivot origin), FP_Cuff + FP_Sleeve (pivot wrist Godot (-0.060, -0.060, 0.082)).",
    })
    hand, cuff, sleeve = [], [], []
    hand.append(add_box("GlovePalm", (0.068, 0.125, 0.10), (-0.094, 0.0, -0.024), "M_Rubber",
                        rot=(0.04, 0.0, 0.10), bevel=0.03))
    hand.append(add_sphere("PalmHeel", 0.036, (-0.076, -0.046, -0.040), "M_Rubber", scale=(0.9, 1.1, 0.85), subdiv=2))
    hand.append(add_box("GloveBackPlate", (0.03, 0.102, 0.075), (-0.122, -0.004, -0.026), "M_Steel_Dark",
                        rot=(0.04, 0.0, 0.10), bevel=0.014))
    hand.append(add_box("KnuckleBar", (0.03, 0.116, 0.034), (-0.104, 0.0, -0.046), "M_Steel_Dark",
                        rot=(0.04, 0.0, 0.10), bevel=0.012))
    for i, y in enumerate(_FINGER_Y):
        hand.append(add_sphere(f"KnuckleRivet_{i}", 0.011, (-0.124, y * 0.95, -0.050), "M_Steel_Light", subdiv=1))
    hand.append(add_clump("GloveGrime", (-0.078, 0.03, -0.072), (0.05, 0.08, 0.03), "M_Rust_Dark", seed=82, blobs=2))
    # four support fingers cupping under the grip from the left (-X) and curling up the right side
    _build_fingers(hand, "L", [(-0.086, 0.0, 0.004), (-0.076, 0.0, -0.040), (-0.028, 0.0, -0.061),
                               (0.022, 0.0, -0.052), (0.050, 0.0, -0.024)], -1.0)
    thumb_pts = [(-0.070, -0.050, 0.034), (-0.052, -0.008, 0.056), (-0.002, 0.026, 0.060),
                 (0.036, 0.038, 0.043), (0.054, 0.034, 0.026)]
    hand.append(add_tube("Thumb", thumb_pts, [0.028, 0.026, 0.023, 0.019, 0.012], "M_Rubber", sides=9, samples=3))
    hand.append(add_sphere("ThumbBase", 0.030, thumb_pts[0], "M_Rubber", subdiv=2))
    hand.append(add_sphere("ThumbGuard", 0.021, (-0.050, -0.004, 0.060), "M_Steel_Dark", subdiv=2))
    hand.append(add_sphere("ThumbTip", 0.0135, thumb_pts[-1], "M_Rubber", subdiv=1))

    wrist = (-0.060, -0.082, -0.060)
    d = (-0.112 - wrist[0], -0.42 - wrist[1], -0.21 - wrist[2])
    _build_cuff_and_sleeve(cuff, sleeve, wrist, d, "L", -1.0)

    join(hand, "FP_HandL", pivot=(0.0, 0.0, 0.0))
    join(cuff, "FP_Cuff", pivot=wrist)
    join(sleeve, "FP_Sleeve", pivot=wrist)
    return finish_asset()


def build():
    return {
        "fp_hand_r": _hand_r(),
        "fp_hand_l": _hand_l(),
    }
