"""Operator robot chassis variants: `operator_body_bulwark` (Bulwark Mk II) and
`operator_body_searcher` (Searcher Mk III).

Both are built from the accepted recon robot (`assets_operator.py`) with variant-specific
proportions + extra armor / sensor gear so all three read as the same old autonomous recon-robot
family. Every variant keeps the same 13 top-level node names, the same 13 logical part layout and
the EXACT same chest lamp node coordinates:
    operator_chest_lamp pivot (Godot): (0.0, 1.37, -0.19)
    lens front centre local (Godot):   (0.0, 0.0, -0.035)
    lens front centre rest (Godot):    (0.0, 1.37, -0.225)
Materials stay identical (Suit_Base / Suit_Dark tintable armour, LampLens + E_Warm + E_Cyan,
VisorGlow / VisorGlow_A / VisorGlow_B, M_Gunmetal / M_Steel* / M_Rubber / M_Khaki / M_Amber / ...).

Bulwark Mk II (heavy siege/recon frame, ~1.32 m wide, ~2.06 m with antennas):
  broader chest/collar plating + side gorget slabs, bigger layered shoulders (extra pauldron
  shells + hazard stripe), reinforced forearms/shins/thigh slabs, heavy tread boots (bigger
  sole/lugs/toe plates), larger boxier head housing at (1.14, 1.10, 1.08) scale around the neck
  (visors scaled + re-pivoted with it), bigger reinforced recorder pack (pack mesh scaled
  1.18 x 1.12 x 1.06, heavier guard rails/bars, aux canister, 2nd whip antenna, shoulder strap
  pads/buckles). Hip pivots ±0.145, shoulder pivots ±0.400; other pivots unchanged.
Searcher Mk III (lean long-range scout, ~0.89 m wide, ~2.14 m with antenna):
  narrower torso (x 0.78, z 1.03), slimmer pelvis/legs (legs x 0.84 / y 0.86) with lighter
  fins/cable/sensors, narrower shoulders with slim cap + forearm scanner + exposed cables,
  taller slimmer sensor head (0.86, 0.95, 1.09) with roof mast + rangefinder (visors scaled +
  re-pivoted), lightweight custom single-reel recorder pack with sensor canister + long whip
  antenna (top ~2.14 m). Hip pivots ±0.115 (same), shoulder pivots ±0.270; torso/helmet/backpack/
  visor/lamp pivots keep the standard layout.
"""
import math

from mathutils import Matrix, Vector

from lib_art import PI, reset, finish_asset, join, set_pivot, add_clump, add_streak
import assets_operator as base
from assets_operator import (add_box, add_cyl, add_sphere, add_torus, add_tube, _cable, _face_bolts,
                             _stencil_r07, _arrow, _hazard_band)


def _xform(obj, scale=(1.0, 1.0, 1.0), anchor=(0.0, 0.0, 0.0), shift=(0.0, 0.0, 0.0)):
    """Bake a scale about `anchor` + world translation into a joined object's mesh (world coords)."""
    a = Vector(anchor)
    m = (Matrix.Translation(Vector(shift)) @ Matrix.Translation(a)
         @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0)) @ Matrix.Translation(-a))
    obj.data.transform(m)
    return obj


def _base_parts():
    """Build the recon base parts into the currently-reset asset; returns dict name -> object."""
    leg_l, shin_l = base._leg(-1.0)
    leg_r, shin_r = base._leg(1.0)
    pelvis = base._pelvis()
    torso = base._torso()
    helmet = base._helmet()
    arm_l, fore_l = base._arm(-1.0)
    arm_r, fore_r = base._arm(1.0)
    visors = [base._visor_standard(), base._visor_split(), base._visor_halo(), base._visor_veteran()]
    lamp = base._chest_lamp()
    return {
        "leg_l": leg_l, "leg_r": leg_r, "shin_l": shin_l, "shin_r": shin_r,
        "pelvis": pelvis, "torso": torso, "helmet": helmet,
        "arm_l": arm_l, "arm_r": arm_r, "fore_l": fore_l, "fore_r": fore_r,
        "visors": visors, "lamp": lamp,
    }


def _scaled_pivot(pt, scale, anchor, shift=(0.0, 0.0, 0.0)):
    """Joint pivot after the same scale-about-anchor + shift used by _xform()."""
    return (shift[0] + anchor[0] + (pt[0] - anchor[0]) * scale[0],
            shift[1] + anchor[1] + (pt[1] - anchor[1]) * scale[1],
            shift[2] + anchor[2] + (pt[2] - anchor[2]) * scale[2])


# ---------------------------------------------------------------------------
# Bulwark Mk II - heavy siege/recon frame
# ---------------------------------------------------------------------------

def _bulwark():
    reset("operator_body_bulwark", meta={
        "category": "character",
        "description": "Bulwark Mk II: heavy siege/recon operator robot variant (same 13 part nodes "
                       "and chest lamp pivot/lens as recon). Broader layered breastplate/gorget + "
                       "collar armour, big layered shoulder pauldrons with hazard stripe, reinforced "
                       "forearm slabs, heavy thigh/shin slabs + knee blocks, heavy tread boots with "
                       "extended soles/toe plates, larger boxier armoured sensor head with all four "
                       "optic variants, bigger reinforced field-recorder pack (scaled-up twin reels, "
                       "guard rails/bars, aux canister, second whip antenna, heavier webbing straps). "
                       "Chipped olive-drab/gunmetal steel, rust/moss/tape, exposed servos/hydraulics.",
        "height_m": 2.04,
        "notes": "Root origin between feet; faces -Z in Godot. Same 13 legacy part node names as recon "
                 "plus the articulated child bones operator_shin_l/r (knee pivots (-/+0.145, 0.500, "
                 "-0.013) Godot) and operator_forearm_l/r (elbow pivots (-/+0.489, 1.218, 0.0) Godot) under "
                 "operator_leg_l/r and operator_arm_l/r. operator_chest_lamp pivot (0, 1.37, -0.19), lens "
                 "local (0, 0, -0.035) = rest (0, 1.37, -0.225) - identical to recon. Hip pivots ±0.145, "
                 "shoulder pivots ±0.400, visor pivot (0, 1.6896, -0.1672); all other pivots match recon.",
    })
    parts = _base_parts()
    # --- torso: broader (x1.26), slightly deeper (y1.03) ---
    torso = _xform(parts["torso"], (1.26, 1.03, 1.0), (0, 0, 1.06))
    ex = []
    for s in (-1.0, 1.0):
        ex.append(add_box(f"GorgetPlate{s}", (0.16, 0.075, 0.24), (s * 0.300, 0.162, 1.395), "Suit_Dark",
                          rot=(0.0, 0.0, s * 0.06), bevel=0.028))
        ex.append(add_box(f"GorgetRim{s}", (0.13, 0.026, 0.026), (s * 0.304, 0.204, 1.49), "M_Steel_Light", bevel=0.005))
        ex.append(add_box(f"ShoulderBrace{s}", (0.13, 0.24, 0.060), (s * 0.30, 0.0, 1.602), "M_Gunmetal",
                          rot=(0.0, 0.0, s * 0.18), bevel=0.016))
        ex.append(add_box(f"CollarGuard{s}", (0.12, 0.22, 0.055), (s * 0.248, 0.010, 1.592), "M_Gunmetal",
                          rot=(0.0, 0.0, s * 0.10), bevel=0.016))
    ex.append(add_box("CollarBack", (0.32, 0.06, 0.060), (0.0, -0.118, 1.600), "M_Gunmetal", bevel=0.016))
    _face_bolts(ex, "GorgetBolts", [(sx * 0.205, 0.203, 1.34) for sx in (-1, 1)] + [(sx * 0.205, 0.203, 1.45) for sx in (-1, 1)],
                "Y", 0.010, 0.012)
    join([torso] + ex, "operator_torso", pivot=(0, 0, 1.06))

    # --- pelvis wider ---
    pelvis = _xform(parts["pelvis"], (1.22, 1.04, 1.0), (0, 0, 0.95))
    ex = []
    for s in (-1.0, 1.0):
        ex.append(add_box(f"HipSkirt{s}", (0.10, 0.10, 0.16), (s * 0.235, 0.060, 0.915), "Suit_Dark",
                          rot=(0.0, 0.0, s * 0.12), bevel=0.024))
        ex.append(add_box(f"HipSkirtTrim{s}", (0.085, 0.03, 0.026), (s * 0.24, 0.114, 0.975), "M_Steel_Light", bevel=0.005))
        ex.append(add_box(f"HipSkirtStripe{s}", (0.06, 0.014, 0.022), (s * 0.238, 0.118, 0.94), "M_Amber", bevel=0.0))
    ex.append(add_box("BeltSkid", (0.40, 0.05, 0.04), (0.0, 0.14, 1.02), "M_Gunmetal", bevel=0.012))
    _face_bolts(ex, "SkirtBolts", [(sx * 0.24, y, z) for sx in (-1, 1) for y, z in ((0.116, 0.94), (0.072, 0.855))], "Y", 0.009, 0.011)
    join([pelvis] + ex, "operator_pelvis", pivot=(0, 0, 0.95))

    # --- legs: thicker (x1.22, y1.12), wider stance ±0.145, heavy boots/slabs ---
    # thigh (operator_leg) + child shin (operator_shin) are scaled about the hip anchor identically so the
    # knee pivot stays consistent: knee = _scaled_pivot((s*0.115, 0.012, 0.500), scale, hip anchor, shift).
    for s, key, nm in ((-1.0, "leg_l", "operator_leg_l"), (1.0, "leg_r", "operator_leg_r")):
        leg = parts[key]
        shin = parts["shin_" + key[-1]]
        anc = (s * 0.115, 0, 0.93)
        sc = (1.22, 1.12, 1.0)
        sh = (s * 0.030, 0, 0)
        _xform(leg, sc, anc, shift=sh)
        _xform(shin, sc, anc, shift=sh)
        x0 = s * 0.145
        knee_piv = _scaled_pivot((s * 0.115, 0.012, 0.500), sc, anc, sh)
        ex = []       # thigh extras -> operator_leg
        ex_shin = []  # shin/knee/boot extras -> operator_shin
        ex_shin.append(add_box("HeavySole", (0.27, 0.45, 0.070), (x0, 0.055, 0.035), "M_Steel_Dark", bevel=0.012))
        for k, ty in enumerate((-0.11, 0.0, 0.11, 0.22)):
            ex_shin.append(add_box(f"HeavyLug{k}", (0.275, 0.065, 0.030), (x0, ty, 0.015), "M_Rubber", bevel=0.004))
        ex_shin.append(add_box("HeavyToe", (0.24, 0.16, 0.12), (x0, 0.205, 0.105), "Suit_Dark", bevel=0.026))
        ex_shin.append(add_box("HeavyToePlate", (0.16, 0.04, 0.055), (x0, 0.285, 0.105), "M_Steel_Light", bevel=0.010))
        ex_shin.append(add_box("HeavyShinSlab", (0.20, 0.085, 0.24), (x0, 0.125, 0.425), "Suit_Base", bevel=0.028))
        ex_shin.append(add_box("HeavyShinRim", (0.15, 0.03, 0.03), (x0, 0.172, 0.535), "M_Steel_Light", bevel=0.005))
        ex_shin.append(add_box("HeavyShinStripe", (0.11, 0.016, 0.025), (x0, 0.174, 0.455), "M_Amber", bevel=0.004))
        ex_shin.append(add_box("HeavyKnee", (0.195, 0.10, 0.15), (x0, 0.118, 0.505), "Suit_Dark", rot=(-0.12, 0, 0), bevel=0.030))
        ex_shin.append(add_box("HeavyKneeCap", (0.13, 0.028, 0.07), (x0, 0.178, 0.520), "M_Steel_Light", rot=(-0.12, 0, 0), bevel=0.010))
        ex.append(add_box("HeavyThighSlab", (0.065, 0.19, 0.26), (x0 + s * 0.142, 0.02, 0.762), "Suit_Dark", bevel=0.022))
        _face_bolts(ex, "HeavyThighBolts", [(x0 + s * 0.176, y, z) for y in (-0.05, 0.06) for z in (0.67, 0.86)], "X", 0.010, 0.012)
        join([leg] + ex, nm, pivot=(x0, 0, 0.93))
        join([shin] + ex_shin, "operator_shin_" + key[-1], pivot=knee_piv)

    # --- arms: thicker (x/y 1.14), shoulders moved out to ±0.400 + big layered pauldrons/forearm slabs ---
    # operator_arm (shoulder) + child operator_forearm (elbow) are scaled about the shoulder anchor identically.
    for s, key, nm in ((-1.0, "arm_l", "operator_arm_l"), (1.0, "arm_r", "operator_arm_r")):
        arm = parts[key]
        fore = parts["fore_" + key[-1]]
        px = s * 0.315
        anc = (px, 0, 1.505)
        sc = (1.14, 1.14, 1.0)
        sh = (s * 0.085, 0, 0)
        _xform(arm, sc, anc, shift=sh)
        _xform(fore, sc, anc, shift=sh)
        px2 = s * 0.400
        fx2 = s * 0.498
        elbow_piv = _scaled_pivot((px + s * base.OP_ELBOW_DX, 0.0, base.OP_ELBOW_Z), sc, anc, sh)
        ex = []
        ex_fore = []
        ex.append(add_box("BulwarkPauldron", (0.17, 0.32, 0.20), (px2 + s * 0.14, 0.0, 1.60), "Suit_Base",
                          rot=(0.0, s * 0.20, s * 0.05), bevel=0.040))
        ex.append(add_box("BulwarkPauldronTop", (0.18, 0.26, 0.055), (px2 + s * 0.12, 0.0, 1.725), "Suit_Dark",
                          rot=(0.0, s * 0.20, 0.0), bevel=0.016))
        ex.append(add_box("BulwarkPauldronRim", (0.16, 0.03, 0.03), (px2 + s * 0.14, 0.135, 1.63), "M_Steel_Light",
                          rot=(0.0, s * 0.20, 0.0), bevel=0.005))
        ex.append(add_box("BulwarkPauldronStripe", (0.03, 0.18, 0.04), (px2 + s * 0.225, 0.01, 1.58), "M_Amber",
                          rot=(0.0, s * 0.20, 0.0), bevel=0.0))
        _face_bolts(ex, "BulwarkShBolts", [(px2 + s * 0.230, y, z) for y in (-0.07, 0.08) for z in (1.66, 1.54)], "X", 0.010, 0.012)
        ex_fore.append(add_box("BulwarkForearmSlab", (0.15, 0.19, 0.18), (fx2 + s * 0.085, 0.012, 1.085), "Suit_Dark", bevel=0.028))
        ex_fore.append(add_box("BulwarkForearmRim", (0.15, 0.03, 0.026), (fx2 + s * 0.090, 0.115, 1.155), "M_Steel_Light", bevel=0.005))
        ex_fore.append(add_box("BulwarkForearmStripe", (0.11, 0.014, 0.024), (fx2 + s * 0.085, 0.117, 1.06), "M_Amber", bevel=0.0))
        join([arm] + ex, nm, pivot=(px2, 0, 1.505))
        join([fore] + ex_fore, "operator_forearm_" + key[-1], pivot=elbow_piv)

    # --- head + visors scaled up (1.14, 1.10, 1.08) around neck; visors re-pivoted ---
    hs = (1.14, 1.10, 1.08)
    ha = (0, 0, 1.60)
    helmet = _xform(parts["helmet"], hs, ha)
    vis_piv = (0.0, 0.152 * 1.10, 1.60 + 0.083 * 1.08)
    for v in parts["visors"]:
        _xform(v, hs, ha)
        set_pivot(v, vis_piv)
    ex = []
    ex.append(add_box("BulwarkBrowSlab", (0.36, 0.11, 0.055), (0.0, 0.185, 1.805), "M_Gunmetal", rot=(0.20, 0, 0), bevel=0.020))
    ex.append(add_box("BulwarkBrowStripe", (0.14, 0.016, 0.018), (-0.085, 0.245, 1.812), "M_Amber", rot=(0.20, 0, 0), bevel=0.0))
    _face_bolts(ex, "BulwarkBrowBolts", [(sx * 0.14, 0.232, 1.80) for sx in (-1, 1)], "Y", 0.010, 0.013)
    for s in (-1.0, 1.0):
        ex.append(add_box(f"BulwarkCheek{s}", (0.055, 0.17, 0.17), (s * 0.205, 0.015, 1.735), "Suit_Dark", bevel=0.022))
        ex.append(add_box(f"BulwarkCheekRim{s}", (0.026, 0.15, 0.024), (s * 0.236, 0.015, 1.815), "M_Steel_Light", bevel=0.004))
        _face_bolts(ex, f"BulwarkCheekBolts{s}", [(s * 0.238, 0.04, 1.70), (s * 0.238, -0.05, 1.79)], "X", 0.009, 0.011)
    join([helmet] + ex, "operator_helmet", pivot=(0, 0, 1.60))

    # --- backpack: bigger reinforced recorder pack ---
    pack = _xform(base._backpack(), (1.18, 1.12, 1.06), (0, -0.15, 1.33))
    ex = []
    for s in (-1.0, 1.0):
        ex.append(add_box(f"PackRail{s}", (0.035, 0.17, 0.42), (s * 0.372, -0.28, 1.395), "M_Gunmetal_Light", bevel=0.010))
        ex.append(add_box(f"StrapPad{s}", (0.085, 0.045, 0.17), (s * 0.215, 0.132, 1.556), "M_Khaki", bevel=0.012))
        ex.append(add_box(f"StrapBuckle{s}", (0.095, 0.032, 0.050), (s * 0.215, 0.168, 1.535), "M_Steel_Light", bevel=0.008))
        _face_bolts(ex, f"PackRailBolts{s}", [(s * 0.391, y, z) for y in (-0.35, -0.21) for z in (1.26, 1.54)], "X", 0.010, 0.012)
    # tape bay guards (over the scaled-up twin reels)
    ex.append(add_box("TapeGuardTop", (0.26, 0.035, 0.024), (-0.057, -0.492, 1.565), "M_Gunmetal_Light", bevel=0.008))
    ex.append(add_box("TapeGuardBot", (0.26, 0.035, 0.024), (-0.057, -0.492, 1.305), "M_Gunmetal_Light", bevel=0.008))
    ex.append(add_box("PackRearBarTop", (0.52, 0.040, 0.035), (0.0, -0.495, 1.605), "M_Gunmetal_Light", bevel=0.010))
    ex.append(add_box("PackRearBarBot", (0.52, 0.040, 0.035), (0.0, -0.495, 1.175), "M_Gunmetal_Light", bevel=0.010))
    # extra aux canister + second whip antenna
    ex.append(add_cyl("AuxCanister", 0.055, 0.24, (-0.235, -0.345, 1.58), "M_Steel_Light", segs=10, bevel=0.010))
    ex.append(add_cyl("AuxCanBand", 0.060, 0.034, (-0.235, -0.345, 1.66), "M_Amber", segs=10))
    ex.append(add_cyl("AuxCanCap", 0.044, 0.032, (-0.235, -0.345, 1.71), "M_Steel_Dark", segs=8, bevel=0.006))
    ex.append(add_box("AuxCanBracket", (0.085, 0.10, 0.050), (-0.235, -0.30, 1.56), "M_Steel_Dark", bevel=0.010))
    ex.append(add_cyl("BulwarkAntBaseB", 0.026, 0.075, (-0.17, -0.34, 1.725), "M_Steel_Light", segs=8, bevel=0.006))
    ex.append(add_tube("BulwarkAntennaB", [(-0.17, -0.34, 1.76), (-0.18, -0.35, 1.86), (-0.19, -0.36, 2.00), (-0.196, -0.365, 2.055)],
                       [0.010, 0.007, 0.005, 0.004], "M_Steel_Light", sides=6, samples=3))
    ex.append(add_sphere("BulwarkAntTipB", 0.016, (-0.196, -0.365, 2.062), "E_Amber", subdiv=1))
    ex.append(add_clump("PackAuxMoss", (0.16, -0.30, 1.64), (0.12, 0.12, 0.04), "M_Moss_Dark", seed=91, blobs=2))
    join([pack] + ex, "operator_backpack", pivot=(0, -0.15, 1.33))

    stats = finish_asset(export=True)
    return stats


# ---------------------------------------------------------------------------
# Searcher Mk III - lean long-range scout frame
# ---------------------------------------------------------------------------

def _searcher_backpack():
    """Lightweight single-reel recorder/transmitter pack + sensor canister + long whip antenna."""
    p = []
    p.append(add_box("PackHull", (0.270, 0.185, 0.400), (0.0, -0.262, 1.385), "M_Gunmetal", bevel=0.030))
    for s in (-1.0, 1.0):
        p.append(add_box(f"PackShell{s}", (0.036, 0.175, 0.330), (s * 0.148, -0.260, 1.385), "Suit_Base", bevel=0.016))
        p.append(add_box(f"PackShellRim{s}", (0.022, 0.030, 0.040), (s * 0.158, -0.260, 1.535), "M_Steel_Light", bevel=0.005))
        _face_bolts(p, f"ShellBolts{s}", [(s * 0.168, y, z) for y in (-0.325, -0.195) for z in (1.245, 1.535)], "X", 0.009, 0.011)
    p.append(add_box("PackLid", (0.255, 0.180, 0.045), (0.0, -0.262, 1.610), "M_Gunmetal_Light", bevel=0.014))
    p.append(add_box("RecorderPanel", (0.224, 0.044, 0.340), (0.0, -0.365, 1.385), "M_Olive_Drab", bevel=0.018))
    _face_bolts(p, "PanelBolts", [(sx * 0.096, -0.390, 1.40 + sz * 0.145) for sx in (-1, 1) for sz in (-1, 1)], "Y", 0.009, 0.011)
    # single reel bay
    p.append(add_box("ReelRecess", (0.140, 0.016, 0.145), (-0.028, -0.391, 1.442), "M_Black", bevel=0.006))
    p.append(add_box("ReelFrameT", (0.154, 0.018, 0.016), (-0.028, -0.396, 1.523), "M_Steel_Light", bevel=0.004))
    p.append(add_box("ReelFrameB", (0.154, 0.018, 0.016), (-0.028, -0.396, 1.361), "M_Steel_Light", bevel=0.004))
    for sx in (-1.0, 1.0):
        p.append(add_box(f"ReelFrameS{sx}", (0.016, 0.018, 0.150), (-0.028 + sx * 0.076, -0.396, 1.442), "M_Steel_Light", bevel=0.004))
    p.append(add_cyl("ReelTape", 0.054, 0.016, (-0.028, -0.402, 1.442), "M_Khaki", rot=(PI * 0.5, 0.0, 0.0), segs=14))
    p.append(add_cyl("ReelFlange", 0.059, 0.009, (-0.028, -0.414, 1.442), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=14))
    p.append(add_cyl("ReelHub", 0.018, 0.016, (-0.028, -0.422, 1.442), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=8, bevel=0.003))
    for k, ang in enumerate((0.0, PI / 3.0, 2.0 * PI / 3.0)):
        p.append(add_box(f"ReelSpoke{k}", (0.008, 0.004, 0.076), (-0.028, -0.421, 1.442), "M_Black", rot=(0.0, ang, 0.0), bevel=0.0))
    p.append(add_box("TapeHead", (0.045, 0.020, 0.026), (-0.028, -0.402, 1.332), "M_Steel_Dark", bevel=0.004))
    # signal meter, cartridge slot, vents, lamps
    p.append(add_cyl("SignalMeterCase", 0.030, 0.020, (0.074, -0.396, 1.492), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=12))
    p.append(add_cyl("SignalMeterFace", 0.025, 0.010, (0.074, -0.408, 1.492), "M_Sheet", rot=(PI * 0.5, 0.0, 0.0), segs=12))
    p.append(add_torus("SignalMeterRim", 0.028, 0.005, (0.074, -0.410, 1.492), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=12, minor_segs=4))
    p.append(add_box("SignalMeterNeedle", (0.005, 0.004, 0.026), (0.079, -0.414, 1.501), "M_RedPaint", rot=(0.0, 0.5, 0.0), bevel=0.0))
    p.append(add_box("CartSlot", (0.048, 0.016, 0.030), (0.074, -0.398, 1.430), "M_Black", bevel=0.004))
    p.append(add_box("CartEject", (0.034, 0.014, 0.020), (0.074, -0.402, 1.398), "M_Amber", bevel=0.0))
    for k in range(3):
        p.append(add_box(f"PackVent{k}", (0.085, 0.014, 0.012), (0.074, -0.396, 1.352 - k * 0.022), "M_Black", bevel=0.0))
    p.append(add_sphere("PackLedCyan", 0.010, (0.050, -0.395, 1.575), "E_Cyan", subdiv=1))
    p.append(add_sphere("PackLedAmber", 0.009, (0.080, -0.395, 1.575), "E_Amber", subdiv=1))
    _hazard_band(p, "PackHazard", 0.0, -0.398, 1.225, width=0.200, n=5, sw=0.022, sh=0.032, mat="M_Amber")
    _stencil_r07(p, "PackR07", -0.048, -0.398, 1.292, s=0.62, t=0.005)
    _arrow(p, "PackArrow", 0.072, -0.398, 1.292, s=0.95)
    # extra sensor canister on the right side (amber band + glass sensor cap)
    p.append(add_cyl("SensorCanister", 0.043, 0.285, (0.188, -0.268, 1.360), "M_Steel_Light", segs=12, bevel=0.008))
    p.append(add_cyl("SensorCanBand", 0.047, 0.030, (0.188, -0.268, 1.455), "M_Amber", segs=12))
    p.append(add_cyl("SensorCanCap", 0.036, 0.028, (0.188, -0.268, 1.512), "M_Steel_Dark", segs=10, bevel=0.005))
    p.append(add_cyl("SensorCanFoot", 0.036, 0.022, (0.188, -0.268, 1.222), "M_Steel_Dark", segs=10, bevel=0.004))
    p.append(add_cyl("SensorCanLens", 0.020, 0.014, (0.188, -0.268, 1.206), "M_DarkGlass", segs=10))
    for z in (1.28, 1.47):
        p.append(add_box(f"SensorCanBracket{z}", (0.050, 0.110, 0.032), (0.152, -0.268, z), "M_Steel_Dark", bevel=0.008))
    # long-range whip antenna + stub antenna + top handle + cable loom
    p.append(add_cyl("AntennaBase", 0.024, 0.080, (0.100, -0.305, 1.605), "M_Steel_Light", segs=10, bevel=0.006))
    p.append(add_torus("AntennaSpringA", 0.017, 0.006, (0.100, -0.305, 1.648), "M_Rubber", major_segs=10, minor_segs=4))
    p.append(add_tube("SearcherAntenna", [(0.100, -0.305, 1.650), (0.108, -0.318, 1.820), (0.116, -0.330, 2.000), (0.122, -0.340, 2.115)],
                      [0.010, 0.006, 0.004, 0.003], "M_Steel_Light", sides=6, samples=3))
    p.append(add_sphere("AntennaTip", 0.014, (0.122, -0.340, 2.124), "E_Amber", subdiv=1))
    p.append(add_cyl("StubBase", 0.016, 0.045, (-0.105, -0.305, 1.635), "M_Steel_Light", segs=8))
    p.append(add_cyl("StubAntenna", 0.006, 0.160, (-0.105, -0.305, 1.735), "M_Steel_Light", segs=6))
    p.append(add_cyl("PackHandle", 0.012, 0.170, (0.0, -0.320, 1.655), "M_Rubber", rot=(0.0, PI * 0.5, 0.0), segs=8))
    for x in (-0.075, 0.075):
        p.append(add_box(f"HandlePost{x}", (0.024, 0.030, 0.032), (x, -0.320, 1.642), "M_Steel_Dark", bevel=0.005))
    _cable(p, "PackHose", [(-0.140, -0.330, 1.58), (-0.195, -0.350, 1.50), (-0.198, -0.340, 1.40), (-0.150, -0.320, 1.34)], 0.016, "M_Rubber", sides=7, samples=3)
    _cable(p, "PackCableNeck", [(-0.060, -0.300, 1.600), (-0.090, -0.240, 1.690), (-0.085, -0.160, 1.700), (-0.050, -0.130, 1.660)], 0.010, "M_Rubber", sides=6, samples=2)
    # khaki webbing straps + buckles + backplate brackets
    for s in (-1.0, 1.0):
        _cable(p, f"PackStrap{s}", [(s * 0.105, -0.150, 1.585), (s * 0.145, -0.020, 1.580), (s * 0.158, 0.095, 1.500),
                                   (s * 0.138, 0.168, 1.400), (s * 0.125, 0.185, 1.320)], 0.012, "M_Khaki", sides=7, samples=3)
        p.append(add_box(f"StrapBuckle{s}", (0.030, 0.020, 0.034), (s * 0.150, 0.152, 1.468), "M_Steel_Light", rot=(0.30, 0.0, s * 0.15), bevel=0.004))
        p.append(add_box(f"PackBracketTop{s}", (0.046, 0.055, 0.060), (s * 0.095, -0.182, 1.455), "M_Steel_Light", bevel=0.008))
        p.append(add_box(f"PackBracketLow{s}", (0.046, 0.055, 0.050), (s * 0.095, -0.182, 1.300), "M_Steel_Dark", bevel=0.008))
    # wear
    p.append(add_clump("PackMoss", (-0.070, -0.250, 1.642), (0.100, 0.110, 0.026), "M_Moss_Dark", seed=95, blobs=2))
    p.append(add_clump("PackLichen", (0.060, -0.220, 1.618), (0.080, 0.070, 0.022), "M_Lichen", seed=96, blobs=2))
    p.append(add_streak("PackRustA", (0.100, -0.392, 1.540), 0.16, width=0.040, thick=0.014, mat="M_Rust", seed=97))
    p.append(add_streak("PackRustB", (-0.104, -0.392, 1.330), 0.10, width=0.030, thick=0.014, mat="M_Rust_Dark", seed=98))
    p.append(add_box("PackTape", (0.075, 0.014, 0.034), (0.086, -0.398, 1.548), "M_Khaki", rot=(0.0, 0.18, 0.0), bevel=0.004))
    return join(p, "operator_backpack", pivot=(0, -0.15, 1.33))


def _searcher():
    reset("operator_body_searcher", meta={
        "category": "character",
        "description": "Searcher Mk III: lean long-range scout operator robot variant (same 13 part "
                       "nodes and chest lamp pivot/lens as recon). Narrower torso/pelvis/limbs with "
                       "slimmer armor plates and exposed joint/cable/sensor details (leg fins + ankle "
                       "sensors, forearm scanner + wrist sensor, shoulder caps), taller slimmer sensor "
                       "head with roof mast + rangefinder and all four optic variants, lightweight "
                       "single-reel recorder/transmitter pack with extra sensor canister and long "
                       "range whip antenna. Chipped olive-drab/gunmetal steel, rust/moss/tape.",
        "height_m": 2.00,
        "notes": "Root origin between feet; faces -Z in Godot. Same 13 legacy part node names as recon "
                 "plus the articulated child bones operator_shin_l/r (knee pivots (-/+0.115, 0.500, "
                 "-0.010) Godot) and operator_forearm_l/r (elbow pivots (-/+0.334, 1.218, 0.0) Godot) under "
                 "operator_leg_l/r and operator_arm_l/r. operator_chest_lamp pivot (0, 1.37, -0.19), lens "
                 "local (0, 0, -0.035) = rest (0, 1.37, -0.225) - identical to recon. Hip pivots ±0.115 "
                 "(same), shoulder pivots ±0.270, visor pivot (0, 1.6905, -0.1444); other pivots match "
                 "recon. Antenna tip reaches Godot y ~ 2.14.",
    })
    parts = _base_parts()

    # --- torso narrower (x0.78), slightly taller (z1.03); chest depth unchanged so the lamp seats flush ---
    torso = _xform(parts["torso"], (0.78, 1.0, 1.03), (0, 0, 1.06))
    ex = []
    for s in (-1.0, 1.0):
        ex.append(add_box(f"ScoutCollarBrace{s}", (0.070, 0.19, 0.060), (s * 0.115, -0.010, 1.600), "M_Gunmetal",
                          rot=(0.0, 0.0, s * 0.25), bevel=0.014))
        ex.append(add_torus(f"ScoutShoulderTrim{s}", 0.060, 0.010, (s * 0.215, 0.0, 1.535), "M_Steel_Light",
                            rot=(0.0, PI * 0.5, 0.0), major_segs=10, minor_segs=3))
    _cable(ex, "ScoutTorsoCable", [(0.145, -0.060, 1.20), (0.185, -0.030, 1.32), (0.178, 0.050, 1.47), (0.150, 0.090, 1.56)], 0.011, "M_Rubber")
    _cable(ex, "ScoutTorsoHose", [(0.130, 0.150, 1.28), (0.165, 0.160, 1.36), (0.150, 0.165, 1.44), (0.115, 0.170, 1.50)], 0.010, "M_Rubber")
    ex.append(add_box("ScoutChestTag", (0.052, 0.008, 0.026), (0.105, 0.203, 1.300), "M_Teal_Paint", bevel=0.0))
    ex.append(add_box("ScoutChestTagBar", (0.032, 0.005, 0.010), (0.105, 0.207, 1.300), "M_White", bevel=0.0))
    join([torso] + ex, "operator_torso", pivot=(0, 0, 1.06))

    # --- pelvis slimmer ---
    pelvis = _xform(parts["pelvis"], (0.86, 0.96, 1.0), (0, 0, 0.95))
    ex = [add_box("ScoutHipPack", (0.16, 0.055, 0.11), (0.0, 0.115, 0.952), "Suit_Dark", rot=(-0.10, 0, 0), bevel=0.016)]
    for s in (-1.0, 1.0):
        ex.append(add_box(f"ScoutHipSensor{s}", (0.045, 0.060, 0.075), (s * 0.108, 0.075, 0.970), "M_Gunmetal", bevel=0.012))
    join([pelvis] + ex, "operator_pelvis", pivot=(0, 0, 0.95))

    # --- legs slimmer (x0.84, y0.86), same hip pivots ±0.115, lightweight fins/cables/ankle sensors ---
    for s, key, nm in ((-1.0, "leg_l", "operator_leg_l"), (1.0, "leg_r", "operator_leg_r")):
        leg = _xform(parts[key], (0.84, 0.86, 1.0), (s * 0.115, 0, 0.93))
        shin = _xform(parts["shin_" + key[-1]], (0.84, 0.86, 1.0), (s * 0.115, 0, 0.93))
        x0 = s * 0.115
        knee_piv = _scaled_pivot((s * 0.115, 0.012, 0.500), (0.84, 0.86, 1.0), (s * 0.115, 0, 0.93))
        ex = []
        ex.append(add_box("ScoutShinFin", (0.032, 0.11, 0.18), (x0 + s * 0.078, 0.012, 0.30), "M_Gunmetal", bevel=0.010))
        ex.append(add_box("ScoutShinStripe", (0.045, 0.016, 0.022), (x0, 0.084, 0.375), "M_Amber", bevel=0.0))
        ex.append(add_cyl("ScoutAnkleSensor", 0.020, 0.036, (x0 + s * 0.070, 0.060, 0.16), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=8, bevel=0.004))
        _cable(ex, f"ScoutLegCable{s}", [(x0 - s * 0.052, 0.020, 0.84), (x0 - s * 0.080, -0.010, 0.72),
                                         (x0 - s * 0.072, -0.030, 0.58), (x0 - s * 0.056, -0.020, 0.50)], 0.008, "M_Rubber")
        join([leg], nm, pivot=(s * 0.115, 0, 0.93))
        join([shin] + ex, "operator_shin_" + key[-1], pivot=knee_piv)

    # --- arms slimmer (x/y 0.82), shoulder pivots ±0.270, slim caps/scanner/cables ---
    for s, key, nm in ((-1.0, "arm_l", "operator_arm_l"), (1.0, "arm_r", "operator_arm_r")):
        arm = parts[key]
        fore = parts["fore_" + key[-1]]
        px = s * 0.315
        anc = (px, 0, 1.505)
        sc = (0.82, 0.82, 1.0)
        sh = (-s * 0.045, 0, 0)
        _xform(arm, sc, anc, shift=sh)
        _xform(fore, sc, anc, shift=sh)
        px2 = s * 0.270
        fx = s * 0.3405
        elbow_piv = _scaled_pivot((px + s * base.OP_ELBOW_DX, 0.0, base.OP_ELBOW_Z), sc, anc, sh)
        ex = []
        ex_fore = []
        ex.append(add_box("ScoutPauldronCap", (0.095, 0.19, 0.045), (px2 + s * 0.045, 0.0, 1.625), "Suit_Base", rot=(0.0, s * 0.20, 0.0), bevel=0.014))
        ex.append(add_box("ScoutPauldronStripe", (0.022, 0.12, 0.024), (px2 + s * 0.085, 0.01, 1.605), "M_Amber", bevel=0.0))
        ex_fore.append(add_box("ScoutForearmSensor", (0.062, 0.085, 0.095), (fx + s * 0.072, 0.050, 1.12), "M_Gunmetal", bevel=0.014))
        ex_fore.append(add_cyl("ScoutSensorLens", 0.020, 0.024, (fx + s * 0.088, 0.098, 1.125), "M_DarkGlass", rot=(PI * 0.5, 0, 0), segs=10))
        ex_fore.append(add_sphere("ScoutSensorLed", 0.008, (fx + s * 0.076, 0.098, 1.155), "E_Amber", subdiv=1))
        _cable(ex, f"ScoutArmCable{s}", [(px2 + s * 0.085, -0.030, 1.54), (px2 + s * 0.120, -0.050, 1.43),
                                         (px2 + s * 0.105, -0.055, 1.30), (fx - s * 0.010, -0.050, 1.21)], 0.009, "M_Rubber")
        ex_fore.append(add_cyl("ScoutWristSensor", 0.022, 0.032, (fx + s * 0.060, 0.020, 0.98), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=8, bevel=0.004))
        join([arm] + ex, nm, pivot=(px2, 0, 1.505))
        join([fore] + ex_fore, "operator_forearm_" + key[-1], pivot=elbow_piv)

    # --- taller, slimmer sensor head (0.86, 0.95, 1.09) around neck; visors re-pivoted ---
    hs = (0.86, 0.95, 1.09)
    ha = (0, 0, 1.60)
    helmet = _xform(parts["helmet"], hs, ha)
    vis_piv = (0.0, 0.152 * 0.95, 1.60 + 0.083 * 1.09)
    for v in parts["visors"]:
        _xform(v, hs, ha)
        set_pivot(v, vis_piv)
    ex = []
    ex.append(add_box("ScoutMastBase", (0.070, 0.085, 0.055), (0.0, -0.055, 1.955), "M_Gunmetal", bevel=0.014))
    ex.append(add_cyl("ScoutMastStem", 0.016, 0.105, (0.0, -0.055, 2.020), "M_Steel_Light", segs=8, bevel=0.004))
    ex.append(add_cyl("ScoutMastCollar", 0.026, 0.024, (0.0, -0.055, 1.985), "M_Steel_Dark", segs=8, bevel=0.004))
    ex.append(add_sphere("ScoutMastTip", 0.015, (0.0, -0.055, 2.078), "E_Cyan", subdiv=1))
    for s in (-1.0, 1.0):
        ex.append(add_box(f"ScoutHeadFin{s}", (0.020, 0.075, 0.115), (s * 0.186, 0.0, 1.735), "M_Steel_Light", rot=(0.0, s * 0.12, 0.0), bevel=0.005))
        _face_bolts(ex, f"ScoutFinBolts{s}", [(s * 0.197, 0.016, 1.735)], "X", 0.008, 0.010)
    ex.append(add_box("ScoutRangeFinder", (0.050, 0.060, 0.050), (-0.115, -0.020, 1.900), "M_Gunmetal", bevel=0.010))
    ex.append(add_cyl("ScoutRangeLens", 0.018, 0.022, (-0.115, 0.022, 1.900), "M_DarkGlass", rot=(PI * 0.5, 0, 0), segs=10))
    join([helmet] + ex, "operator_helmet", pivot=(0, 0, 1.60))

    # --- custom lightweight single-reel recorder pack (replaces the recon pack mesh) ---
    _searcher_backpack()

    stats = finish_asset(export=True)
    return stats


def build():
    return {
        "operator_body_bulwark": _bulwark(),
        "operator_body_searcher": _searcher(),
    }
