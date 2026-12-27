"""First-person viewmodel hands: old robot manipulator grippers (fp_hand_r required, fp_hand_l support).

Camera-space conventions (Godot): camera looks along -Z, +Y up, +X right. The model is authored
with Blender +Y = Godot -Z (forward), +X right, +Z up.
  * Origin (0, 0, 0) = palm / grip centre: the held item's grip sits at the origin with its long
    axis roughly along Godot Z, pointing forward along -Z (e.g. a hand torch lens or the hero end of an active item towards -Z; the old item_flashlight model was removed in Expansion M1).
  * Right hand (FP_HandR): articulated riveted steel fingers + thumb wrapping the grip bore
    (clear bore r ~0.034 for an implied 6-7 cm diameter handle); forearm runs back toward +Z
    (towards the camera), down (-Y) and slightly right (+X). Put it at roughly camera-local
    (0.24, -0.24, -0.38) with a slight inward yaw (~ +0.16 rad about Godot Y).
  * Left hand (FP_HandL): support gripper cupping from below-left around the same axis; put it
    further forward/lower-left, e.g. camera-local (-0.16, -0.26, -0.52) for two-handed holds.
Nodes: FP_HandR / FP_HandL (origin = grip), FP_Cuff + FP_Sleeve (pivot at the wrist).

Old 1970s-80s robot look: painted cast armour shell & back-of-hand plate use Suit_Base (tintable
via ArtLibrary.tint_operator / VM_HAND_PALETTE) and Suit_Dark; dark steel mechanical fingers,
knuckle pins, wrist servo, ribbed rubber flex bellows, hydraulic rod, khaki webbing strap, faded
amber hazard band, rust/grime. No emissive materials.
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
    """Four articulated steel fingers wrapping the grip bore: dark steel segments, knuckle balls,
    painted armour plates + bare-steel tip plates on the OUTSIDE of the wrap, rubber grip pads."""
    for i, (y, sc) in enumerate(zip(_FINGER_Y, _FINGER_SCALE)):
        pts = [(p[0], p[1] + y + (0.004 if 0 < j < 4 else 0.0), p[2]) for j, p in enumerate(wrist_points)]
        radii = [0.0230 * sc, 0.0220 * sc, 0.0200 * sc, 0.0168 * sc, 0.0118 * sc]
        hand.append(add_tube(f"Finger_{i}", pts, radii, "M_Steel_Dark", sides=8, samples=3))
        # base knuckle servo ball
        hand.append(add_sphere(f"Knuckle_{i}", 0.0252 * sc, (pts[0][0] - sgn * 0.004, pts[0][1], pts[0][2] + 0.004),
                               "M_Steel_Dark", subdiv=2))
        # armoured finger-back plate over the proximal phalanx (outside of the wrap)
        hand.append(add_box(f"FingerPlate_{i}", (0.022, 0.034, 0.030),
                            (pts[1][0] + sgn * 0.014, pts[1][1], pts[1][2] - 0.018), "Suit_Base",
                            rot=(0.0, sgn * 0.35, 0.0), bevel=0.006))
        # mid joint pin + bright steel distal plate
        hand.append(add_cyl(f"FingerPin_{i}", 0.010, 0.036, (pts[2][0] + sgn * 0.004, pts[2][1], pts[2][2] - 0.014),
                            "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=8, bevel=0.002))
        hand.append(add_box(f"FingerTipPlate_{i}", (0.020, 0.028, 0.028),
                            (pts[3][0] + sgn * 0.008, pts[3][1], pts[3][2] - 0.015), "M_Steel_Light",
                            rot=(0.0, sgn * 0.5, 0.0), bevel=0.004))
        hand.append(add_box(f"FingerPad_{i}", (0.018, 0.026, 0.016),
                            (pts[4][0], pts[4][1], pts[4][2] - 0.008), "M_Rubber",
                            rot=(0.0, sgn * 0.2, 0.0), bevel=0.003))


def _build_thumb(hand, side, thumb_pts, sgn):
    """Articulated steel thumb wrapping over the top of the grip toward the far side."""
    hand.append(add_tube("Thumb", thumb_pts, [0.0235, 0.0225, 0.0205, 0.0165, 0.0115], "M_Steel_Dark", sides=8, samples=3))
    hand.append(add_sphere("ThumbBase", 0.027, thumb_pts[0], "M_Steel_Dark", subdiv=2))
    hand.append(add_cyl("ThumbJoint", 0.013, 0.042, thumb_pts[1], "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=8, bevel=0.003))
    hand.append(add_box("ThumbArmor", (0.034, 0.050, 0.024),
                        (thumb_pts[1][0] - sgn * 0.004, thumb_pts[1][1], thumb_pts[1][2] + 0.018), "Suit_Dark",
                        rot=(0.0, 0.0, sgn * 0.25), bevel=0.006))
    hand.append(add_sphere("ThumbGuard", 0.018, (thumb_pts[2][0], thumb_pts[2][1], thumb_pts[2][2] + 0.012), "M_Steel_Light", subdiv=1))
    hand.append(add_sphere("ThumbTip", 0.0135, thumb_pts[-1], "M_Rubber", subdiv=1))


def _build_cuff_and_sleeve(cuff, sleeve, wrist, d, side_tag, sgn):
    """Exposed robot wrist servo + gear collar + ribbed flex bellows + painted armour forearm
    with gauntlet plate, hazard band, khaki webbing strap, hydraulic rod and hose."""
    W = Vector(wrist)
    dv = Vector(d).normalized()
    rot = _align_z(dv)
    rot_y = _rot_y_to(dv)
    # --- cuff (FP_Cuff): wrist servo joint + geared collar + rubber seals ---
    cuff.append(add_cyl("WristServo", 0.046, 0.066, tuple(W), "M_Steel_Dark", rot=rot, segs=12, bevel=0.008))
    cuff.append(add_torus("WristServoRing", 0.049, 0.009, tuple(W + dv * 0.004), "M_Steel_Light", rot=rot, major_segs=14, minor_segs=4))
    cuff.append(add_cyl("CuffGear", 0.055, 0.034, tuple(W + dv * 0.040), "M_Gunmetal_Light", rot=rot, segs=14, bevel=0.008))
    cuff.append(add_torus("CuffSealA", 0.053, 0.009, tuple(W + dv * 0.062), "M_Rubber", rot=rot, major_segs=14, minor_segs=4))
    cuff.append(add_torus("CuffSealB", 0.054, 0.009, tuple(W + dv * 0.080), "M_Rubber", rot=rot, major_segs=14, minor_segs=4))
    cuff.append(add_box("CuffKey", (0.026, 0.032, 0.014), tuple(W + dv * 0.040 + Vector((0.0, 0.0, 0.056))), "M_Amber",
                        rot=rot_y, bevel=0.004))
    cuff.append(add_sphere("CuffBoltA", 0.008, tuple(W + dv * 0.040 + Vector((sgn * 0.045, 0.0, 0.020))), "M_Bare", subdiv=1))
    cuff.append(add_sphere("CuffBoltB", 0.008, tuple(W + dv * 0.040 + Vector((sgn * 0.040, 0.0, -0.028))), "M_Bare", subdiv=1))
    cuff.append(add_clump("CuffRust", tuple(W + dv * 0.046 + Vector((sgn * 0.040, 0.0, -0.032))),
                          (0.048, 0.066, 0.026), "M_Rust", seed=61 + sgn, blobs=2))
    # --- sleeve (FP_Sleeve): ribbed rubber flex bellows -> painted cast forearm ---
    p0 = W + dv * 0.062
    p1 = W + dv * 0.16
    p2 = W + dv * 0.27
    p3 = W + dv * 0.42
    sleeve.append(add_tube("SleeveBellows", [tuple(p0), tuple(p0 + dv * 0.05), tuple(p1)], [0.042, 0.047, 0.052],
                           "M_Rubber", sides=12, samples=4))
    for k, t in enumerate((0.092, 0.118)):
        sleeve.append(add_torus(f"FlexRib{k}", 0.050 + k * 0.004, 0.010, tuple(W + dv * t), "M_Rubber", rot=rot,
                                major_segs=12, minor_segs=4))
    sleeve.append(add_tube("SleeveArmor", [tuple(p1 - dv * 0.004), tuple(p2), tuple(p3)], [0.054, 0.059, 0.062],
                           "Suit_Base", sides=12, samples=4))
    sleeve.append(add_cyl("ForearmCuff", 0.065, 0.036, tuple(W + dv * 0.404), "M_Steel_Dark", rot=rot, segs=14, bevel=0.006))
    sleeve.append(add_torus("ForearmCuffRim", 0.066, 0.008, tuple(W + dv * 0.424), "M_Steel_Light", rot=rot, major_segs=14, minor_segs=4))
    # armoured gauntlet plate on the outer/top side of the forearm
    A = W + dv * 0.215
    plate_c = A + Vector((sgn * 0.012, 0.0, 0.046))
    sleeve.append(add_box("GauntletPlate", (0.078, 0.200, 0.060), tuple(plate_c), "M_Gunmetal", rot=rot_y, bevel=0.016))
    sleeve.append(add_box("GauntletRidge", (0.030, 0.180, 0.024), tuple(A + Vector((sgn * 0.010, 0.0, 0.078))),
                          "M_Steel_Light", rot=rot_y, bevel=0.007))
    sleeve.append(add_box("GauntletEdge", (0.018, 0.150, 0.026), tuple(A + Vector((-sgn * 0.032, 0.0, 0.040))),
                          "M_Steel_Light", rot=rot_y, bevel=0.005))
    for k, t in enumerate((0.13, 0.30)):
        sleeve.append(add_sphere(f"GauntletRivet{k}", 0.010, tuple(W + dv * t + Vector((sgn * 0.026, 0.0, 0.072))), "M_Bare", subdiv=1))
    # faded amber hazard band + khaki webbing strap with steel keeper
    sleeve.append(add_cyl("SleeveBand", 0.061, 0.026, tuple(W + dv * 0.342), "M_Amber", rot=rot, segs=14, bevel=0.004))
    sleeve.append(add_cyl("SleeveStrap", 0.064, 0.034, tuple(W + dv * 0.302), "M_Khaki", rot=rot, segs=14, bevel=0.004))
    sleeve.append(add_box("SleeveStrapBuckle", (0.024, 0.038, 0.020), tuple(W + dv * 0.302 + Vector((sgn * 0.052, 0.0, 0.034))),
                          "M_Steel_Light", rot=rot_y, bevel=0.004))
    # exposed hydraulic rod + housing + rubber hose along the forearm
    sleeve.append(add_cyl("ArmPistonRod", 0.010, 0.170, tuple(W + dv * 0.255 + Vector((-sgn * 0.040, 0.0, 0.022))),
                          "M_Steel_Light", rot=rot, segs=8))
    sleeve.append(add_cyl("ArmPistonHouse", 0.016, 0.080, tuple(W + dv * 0.155 + Vector((-sgn * 0.036, 0.0, 0.020))),
                          "M_Steel_Dark", rot=rot, segs=8, bevel=0.003))
    sleeve.append(add_tube("ArmHose", [tuple(W + dv * 0.10 + Vector((-sgn * 0.044, 0.0, -0.012))),
                                       tuple(W + dv * 0.20 + Vector((-sgn * 0.055, 0.0, -0.020))),
                                       tuple(W + dv * 0.32 + Vector((-sgn * 0.048, 0.0, -0.014)))],
                           [0.008, 0.008, 0.008], "M_Rubber", sides=6, samples=3))
    # wear: plate scuff, rust bloom, grime
    sleeve.append(add_box("GauntletScratch", (0.048, 0.016, 0.010), tuple(plate_c + Vector((sgn * 0.014, -0.055, 0.032))),
                          "M_Bare", rot=(0.0, sgn * 0.4, 0.0), bevel=0.0))
    sleeve.append(add_clump("GauntletRust", tuple(A + Vector((-sgn * 0.024, -0.085, 0.028))),
                            (0.050, 0.090, 0.028), "M_Rust", seed=71 + sgn, blobs=3))
    sleeve.append(add_clump("SleeveGrime", tuple(W + dv * 0.34 + Vector((sgn * 0.028, 0.0, -0.040))),
                            (0.048, 0.110, 0.024), "M_Rust_Dark", seed=73 + sgn, blobs=2))


def _hand_r():
    reset("fp_hand_r", meta={
        "category": "viewmodel",
        "description": "First-person right robot manipulator hand: chunky articulated steel gripper "
                       "fingers + thumb wrapping the grip bore, painted cast back-of-hand armour plate, "
                       "rubber grip pad, wrist servo/gear cuff, ribbed rubber flex bellows, olive armour "
                       "forearm with gunmetal gauntlet plate, faded amber band, khaki webbing strap, "
                       "hydraulic rod/hose, rust/grime. ~0.25 x 0.37 x 0.56 m, forearm toward +Z.",
        "notes": "Origin = palm/grip centre (held item grip goes here; item long axis ~Godot Z pointing -Z). "
                 "Camera-space suggestion: (0.24, -0.24, -0.38), slight inward yaw ~ +0.16 rad about Y. "
                 "Nodes: FP_HandR (pivot origin), FP_Cuff + FP_Sleeve (pivot wrist Godot (0.058, -0.035, 0.082)). "
                 "Suit_Base armour is tintable with ArtLibrary.tint_operator / VM_HAND_PALETTE; no emissive materials.",
    })
    hand, cuff, sleeve = [], [], []
    # --- steel hand frame + painted cast armour back + rubber grip pad ---
    hand.append(add_box("HandFrame", (0.062, 0.122, 0.100), (0.084, 0.0, -0.004), "M_Steel_Dark", rot=(0.04, 0.0, -0.10), bevel=0.020))
    hand.append(add_box("HandBackArmor", (0.036, 0.118, 0.086), (0.112, -0.004, 0.000), "Suit_Base", rot=(0.04, 0.0, -0.10), bevel=0.018))
    hand.append(add_box("HandSidePlate", (0.030, 0.088, 0.048), (0.070, -0.002, 0.050), "Suit_Dark", rot=(0.04, 0.0, -0.10), bevel=0.012))
    hand.append(add_box("KnuckleBar", (0.028, 0.118, 0.036), (0.096, 0.0, 0.042), "M_Steel_Light", rot=(0.04, 0.0, -0.10), bevel=0.010))
    hand.append(add_box("PalmGripPad", (0.014, 0.102, 0.076), (0.055, 0.0, 0.000), "M_Rubber", rot=(0.04, 0.0, -0.10), bevel=0.006))
    hand.append(add_sphere("PalmHeel", 0.034, (0.066, -0.048, -0.032), "M_Steel_Dark", scale=(0.9, 1.1, 0.85), subdiv=2))
    hand.append(add_cyl("ThumbServo", 0.020, 0.036, (0.062, -0.038, 0.040), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=8, bevel=0.004))
    for i, y in enumerate(_FINGER_Y):
        hand.append(add_sphere(f"KnuckleRivet_{i}", 0.010, (0.112, y * 0.95, 0.040), "M_Bare", subdiv=1))
    hand.append(add_box("HandStripe", (0.012, 0.078, 0.018), (0.129, -0.028, -0.020), "M_Amber", rot=(0.04, 0.0, -0.10), bevel=0.003))
    hand.append(add_clump("HandGrime", (0.070, 0.030, -0.052), (0.045, 0.075, 0.026), "M_Rust_Dark", seed=81, blobs=2))
    # --- four articulated fingers wrapping under the grip (knuckle +X, under, tips curl up -X) ---
    _build_fingers(hand, "R", [(0.084, 0.0, 0.030), (0.073, 0.0, -0.032), (0.024, 0.0, -0.059),
                               (-0.030, 0.0, -0.046), (-0.056, 0.0, -0.011)], 1.0)
    # --- thumb wrapping over the top of the grip toward the left ---
    thumb_pts = [(0.070, -0.050, 0.040), (0.052, -0.008, 0.060), (0.002, 0.026, 0.059),
                 (-0.040, 0.040, 0.041), (-0.057, 0.036, 0.024)]
    _build_thumb(hand, "R", thumb_pts, 1.0)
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
        "description": "First-person left robot support gripper (optional companion to fp_hand_r): steel "
                       "articulated fingers/thumb cupping an implied handle from below-left, painted cast "
                       "back-of-hand plate, wrist servo/gear cuff, ribbed rubber flex bellows, olive armour "
                       "forearm with gunmetal gauntlet plate, faded amber band, khaki webbing strap, "
                       "hydraulic rod/hose. ~0.25 x 0.38 x 0.57 m, forearm toward +Z.",
        "notes": "Origin = support grip centre (sits under/left of the held item axis). Camera-space "
                 "suggestion for two-handed holds: (-0.16, -0.26, -0.52) with yaw ~ +0.20 rad. "
                 "Nodes: FP_HandL (pivot origin), FP_Cuff + FP_Sleeve (pivot wrist Godot (-0.060, -0.060, 0.082)).",
    })
    hand, cuff, sleeve = [], [], []
    hand.append(add_box("HandFrame", (0.062, 0.122, 0.100), (-0.094, 0.0, -0.024), "M_Steel_Dark", rot=(0.04, 0.0, 0.10), bevel=0.020))
    hand.append(add_box("HandBackArmor", (0.036, 0.118, 0.086), (-0.122, -0.004, -0.028), "Suit_Base", rot=(0.04, 0.0, 0.10), bevel=0.018))
    hand.append(add_box("HandSidePlate", (0.030, 0.088, 0.048), (-0.080, -0.002, 0.026), "Suit_Dark", rot=(0.04, 0.0, 0.10), bevel=0.012))
    hand.append(add_box("KnuckleBar", (0.028, 0.118, 0.036), (-0.106, 0.0, 0.016), "M_Steel_Light", rot=(0.04, 0.0, 0.10), bevel=0.010))
    hand.append(add_box("PalmGripPad", (0.014, 0.102, 0.076), (-0.065, 0.0, -0.024), "M_Rubber", rot=(0.04, 0.0, 0.10), bevel=0.006))
    hand.append(add_sphere("PalmHeel", 0.032, (-0.076, -0.046, -0.042), "M_Steel_Dark", scale=(0.9, 1.1, 0.85), subdiv=2))
    hand.append(add_cyl("ThumbServo", 0.020, 0.036, (-0.072, -0.038, 0.020), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=8, bevel=0.004))
    for i, y in enumerate(_FINGER_Y):
        hand.append(add_sphere(f"KnuckleRivet_{i}", 0.010, (-0.124, y * 0.95, 0.012), "M_Bare", subdiv=1))
    hand.append(add_box("HandStripe", (0.012, 0.078, 0.018), (-0.140, -0.028, -0.050), "M_Amber", rot=(0.04, 0.0, 0.10), bevel=0.003))
    hand.append(add_clump("HandGrime", (-0.078, 0.030, -0.072), (0.045, 0.075, 0.026), "M_Rust_Dark", seed=82, blobs=2))
    _build_fingers(hand, "L", [(-0.086, 0.0, 0.004), (-0.076, 0.0, -0.040), (-0.028, 0.0, -0.061),
                               (0.022, 0.0, -0.052), (0.050, 0.0, -0.024)], -1.0)
    thumb_pts = [(-0.070, -0.050, 0.034), (-0.052, -0.008, 0.056), (-0.002, 0.026, 0.060),
                 (0.036, 0.038, 0.043), (0.054, 0.034, 0.026)]
    _build_thumb(hand, "L", thumb_pts, -1.0)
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
