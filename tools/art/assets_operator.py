"""Operator (PlayerAvatar / Mimic): old autonomous recon robot (1970s-80s bunker tech).

One combined GLB `operator_body.glb` with separately named nodes (Milestone 6.5 Phase A adds the
knee/elbow child bones; every legacy node name and pivot is preserved):
  root children: operator_torso, operator_pelvis, operator_leg_l, operator_leg_r,
  operator_arm_l, operator_arm_r, operator_helmet, operator_backpack,
  operator_visor_standard, operator_visor_split, operator_visor_halo,
  operator_visor_veteran, operator_chest_lamp
  articulated child bones (glTF children, inherit the parent bone transform):
    operator_leg_l -> operator_shin_l      operator_leg_r -> operator_shin_r
    operator_arm_l -> operator_forearm_l   operator_arm_r -> operator_forearm_r
  (operator_leg_* is the hip-pivoted thigh segment - legacy name/pivot unchanged; operator_arm_* is
  the shoulder-pivoted upper-arm segment - legacy name/pivot unchanged. Knee pivots (x0, 0.500,
  -0.012) Godot; elbow pivots (+-0.393, 1.218, 0).)

The unit is a rugged old military recon robot sent into the derelict lab/bunker to gather and
transmit data before its power/parts fail; instructions are shown on its chest/screen hardware.
Painted chassis armour uses the runtime-tintable materials Suit_Base (primary plates) and Suit_Dark
(secondary plates); mechanical guts use M_Gunmetal / M_Gunmetal_Light / M_Steel_Dark / M_Steel_Light
/ M_Rubber / M_Bare, with faded hazard paint (M_Amber/M_Teal_Paint), khaki webbing/tape and rust,
moss, lichen. No organic cloth silhouette.

Optic variants (materials VisorGlow / VisorGlow_A / VisorGlow_B):
  standard = single round CRT/camera lens in a bolted cast bezel
  split    = twin round lenses (left Amber glow / right Cyan glow)
  halo     = wide sensor slit bar + rugged gunmetal/emissive halo ring on a gimbal above the head
  veteran  = heavy riveted brow armour with a clustered multi-optic array + scar slit

Backpack (MUST stay): `operator_backpack` is a prominent old military field-recorder / radio
transmitter pack: olive/gunmetal case, reel-to-reel tape bay, data cartridge slot, analog signal
meter, vents, hazard stripe + stencils, whip antenna, side canisters, cables and webbing straps.

Chest lamp (`operator_chest_lamp`): recessed circular caged headlamp seated flush in a reinforced
ring on the chest armour (no protruding barrel). Pivot (Godot) (0.0, 1.37, -0.19); lens front
centre (Godot) local (0.0, 0.0, -0.035) -> rest-pose root space (0.0, 1.37, -0.225), facing -Z.
Emissives: LampLens (warm lens), E_Warm (emitter dot), E_Cyan (status LED); visor glows.

Blender coords: +Y front, +X right, +Z up. Godot: -Z front, +X right, +Y up.
"""
import math

from lib_art import (PI, TAU, add_box as _art_box, add_clump, add_cyl as _art_cyl, add_sphere as _art_sphere,
                     add_streak, add_torus as _art_torus, add_tube as _art_tube, bolts, finish_asset, join,
                     parent_to, reset)

# Articulated joint pivots (Blender coords: +Y front, +Z up; Godot pivot = (x, z, -y))
OP_HIP_Z = 0.93        # hip servo axis height (operator_leg_l/r pivot)
OP_KNEE_Z = 0.500      # knee servo axis (operator_shin_l/r pivot, at x0, y 0.012)
OP_KNEE_Y = 0.012
OP_SHOULDER_Z = 1.505  # shoulder servo axis (operator_arm_l/r pivot)
OP_ELBOW_Z = 1.218     # elbow servo axis (operator_forearm_l/r pivot, at px + s*0.078, y 0.0)
OP_ELBOW_DX = 0.078

# Low-poly budget wrappers for this large multi-part robot: keep the old rugged silhouette but cap
# segment counts / drop micro-bevels on tiny parts so the whole avatar stays inside the 22k tri budget.
def add_box(name, size, loc, material, rot=(0.0, 0.0, 0.0), bevel=0.02, segs=1):
    if bevel <= 0.011 or min(size) < 0.040:
        bevel = 0.0
    return _art_box(name, size, loc, material, rot=rot, bevel=bevel, segs=1)


def add_cyl(name, radius, depth, loc, material, rot=(0.0, 0.0, 0.0), segs=12, radius_top=None, bevel=0.0,
            cap=True, scale=(1.0, 1.0, 1.0)):
    return _art_cyl(name, radius, depth, loc, material, rot=rot, segs=min(segs, 10), radius_top=radius_top,
                    bevel=0.0, cap=cap, scale=scale)


def add_sphere(name, radius, loc, material, scale=(1.0, 1.0, 1.0), rot=(0.0, 0.0, 0.0), subdiv=2, ico=True,
               segs=12, rings=8):
    return _art_sphere(name, radius, loc, material, scale=scale, rot=rot, subdiv=min(subdiv, 1), ico=ico,
                       segs=segs, rings=rings)


def add_torus(name, major, minor, loc, material, rot=(0.0, 0.0, 0.0), major_segs=18, minor_segs=8, arc=TAU,
              start=0.0, scale=(1.0, 1.0, 1.0)):
    return _art_torus(name, major, minor, loc, material, rot=rot, major_segs=min(major_segs, 12), minor_segs=min(minor_segs, 4),
                      arc=arc, start=start, scale=scale)


def add_tube(name, pts, radii, material, sides=8, samples=4, closed=False, caps=True, loc=(0.0, 0.0, 0.0),
             rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0), twist=0.0):
    return _art_tube(name, pts, radii, material, sides=min(sides, 6), samples=min(samples, 2), closed=closed, caps=caps,
                     loc=loc, rot=rot, scale=scale, twist=twist)

HIP_Z = 0.93
SHOULDER_Z = 1.505
TORSO_Z = 1.06
HELMET_PIVOT = (0.0, 0.0, 1.60)
VISOR_PIVOT = (0.0, 0.152, 1.683)
CHEST_LAMP_PIVOT = (0.0, 0.19, 1.37)       # Godot (0.0, 1.37, -0.19)
CHEST_LAMP_LENS_LOCAL_GODOT = (0.0, 0.0, -0.035)
CHEST_LAMP_LENS_REST_GODOT = (0.0, 1.37, -0.225)


# ---------------------------------------------------------------------------
# old stencil / hazard paint helpers (front-facing +Y panels)
# ---------------------------------------------------------------------------

def _stencil_r07(parts, name, cx, y, cz, s=1.0, mat="M_White", t=0.006):
    """Painted stencil unit mark 'R-07' (thin white bars on a +Y front panel at depth y)."""
    H = 0.052 * s
    T = 0.009 * s
    W = 0.026 * s
    gap = 0.013 * s
    x = cx - (W * 4.0 + gap * 3.0) * 0.5
    h2 = H * 0.5
    hb = 0.008 * s
    b = lambda nm, dx, dz, sx, sz, rot=(0.0, 0.0, 0.0): parts.append(
        add_box(nm, (sx, t, sz), (dx, y, dz), mat, rot=rot, bevel=0.0))
    # R
    x0 = x
    b(f"{name}_R0", x0, cz, T, H)
    b(f"{name}_R1", x0 + W * 0.5, cz + h2, W, hb)
    b(f"{name}_R2", x0 + W, cz + h2 * 0.5, T, h2)
    b(f"{name}_R3", x0 + W * 0.5, cz, W, hb)
    b(f"{name}_R4", x0 + W * 0.62, cz - h2 * 0.5, T, h2 * 0.95, rot=(0.0, s * 0.35, 0.0))
    # -
    x1 = x + W + gap
    b(f"{name}_D0", x1 + W * 0.5, cz, W, T)
    # 0
    x2 = x1 + W + gap
    b(f"{name}_Z0", x2, cz, T, H)
    b(f"{name}_Z1", x2 + W, cz, T, H)
    b(f"{name}_Z2", x2 + W * 0.5, cz + h2, W, hb)
    b(f"{name}_Z3", x2 + W * 0.5, cz - h2, W, hb)
    # 7
    x3 = x2 + W + gap
    b(f"{name}_S0", x3 + W * 0.5, cz + h2, W, T)
    b(f"{name}_S1", x3 + W * 0.78, cz + h2 * 0.35, T, h2 * 1.3)
    b(f"{name}_S2", x3 + W * 0.45, cz - h2 * 0.55, T, h2 * 0.9)


def _arrow(parts, name, cx, y, cz, s=1.0, mat="M_Amber", t=0.005):
    parts.append(add_box(f"{name}_Shaft", (0.050 * s, t, 0.012 * s), (cx, y, cz), mat, bevel=0.0))
    parts.append(add_box(f"{name}_TipA", (0.034 * s, t, 0.010 * s), (cx + 0.030 * s, y, cz + 0.012 * s), mat,
                         rot=(0.0, -0.62, 0.0), bevel=0.0))
    parts.append(add_box(f"{name}_TipB", (0.034 * s, t, 0.010 * s), (cx + 0.030 * s, y, cz - 0.012 * s), mat,
                         rot=(0.0, 0.62, 0.0), bevel=0.0))


def _hazard_band(parts, name, cx, y, cz, width=0.24, n=5, sw=0.026, sh=0.036, mat="M_Amber", back="M_Steel_Dark", t=0.006):
    parts.append(add_box(f"{name}_Back", (width + 0.018, t * 0.7, sh + 0.012), (cx, y - t * 0.2, cz), back, bevel=0.0))
    step = width / float(n)
    for i in range(n):
        dx = cx - width * 0.5 + (i + 0.5) * step
        parts.append(add_box(f"{name}{i}", (sw, t, sh), (dx, y + t * 0.35, cz), mat, rot=(0.0, 0.62, 0.0), bevel=0.0))


def _face_bolts(parts, name, pts, axis="Y", r=0.010, h=0.012, mat="M_Bare"):
    parts.append(bolts(name, pts, axis, radius=r, height=h, material=mat, sides=6))


def _cable(parts, name, pts, r, mat="M_Rubber", sides=7, samples=3):
    parts.append(add_tube(name, pts, r, mat, sides=sides, samples=samples))


# ---------------------------------------------------------------------------
# leg: servo hip / knee / ankle, painted armour plates, pistons, treaded boot
# ---------------------------------------------------------------------------

def _leg(side):
    """Leg split into two articulated nodes (child bones inherit the parent transform):

    * `operator_leg_{l|r}`   - hip-pivoted pelvis/thigh assembly (hip servo, thigh truss/plates/armour,
                               bellows, wear). Keeps the legacy node name + hip pivot (s*0.115, 0, 0.93).
    * `operator_shin_{l|r}`  - child at the knee pivot (x0, 0.012, 0.500): knee servo/armour, shin frame,
                               greave, calf hydraulics/hose, ankle servo, treaded boot, wear.

    Returns (leg_obj, shin_obj).
    """
    s = side
    tag = "l" if s < 0 else "r"
    x0 = 0.115 * s
    parts = []
    shin = []
    # --- hip servo joint (ribbed cylinder along X + cap + bolts) -> operator_leg (thigh) ---
    parts.append(add_cyl("HipServo", 0.080, 0.125, (x0, 0.0, 0.925), "M_Steel_Dark", rot=(0.0, PI * 0.5, 0.0), segs=14, bevel=0.012))
    parts.append(add_cyl(f"HipServoCap{s}", 0.056, 0.030, (x0 + s * 0.078, 0.0, 0.925), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=12, bevel=0.006))
    parts.append(add_torus("HipBoot", 0.074, 0.014, (x0 - s * 0.045, 0.0, 0.925), "M_Rubber", rot=(0.0, PI * 0.5, 0.0), major_segs=14, minor_segs=5))
    _face_bolts(parts, f"HipCapBolts{s}", [(x0 + s * 0.094, 0.034, 0.925 + 0.0), (x0 + s * 0.094, -0.034, 0.925), (x0 + s * 0.094, 0.0, 0.925 + 0.034), (x0 + s * 0.094, 0.0, 0.925 - 0.034)], "X", 0.009, 0.012)
    # --- thigh: dark inner truss + ribbed bellows + painted plates -> operator_leg ---
    parts.append(add_box("ThighFrame", (0.090, 0.125, 0.315), (x0, -0.008, 0.745), "M_Steel_Dark", bevel=0.020))
    for k, z in enumerate((0.842, 0.812)):
        parts.append(add_torus(f"ThighBellows{k}", 0.070, 0.014, (x0, -0.004, z), "M_Rubber", major_segs=14, minor_segs=5))
    parts.append(add_box("ThighArmor", (0.158, 0.085, 0.285), (x0 + s * 0.012, 0.064, 0.755), "Suit_Base", rot=(-0.04, 0.0, s * 0.05), bevel=0.028))
    parts.append(add_box("ThighSidePlate", (0.045, 0.150, 0.250), (x0 + s * 0.102, 0.0, 0.748), "Suit_Dark", bevel=0.020))
    parts.append(add_box("ThighRim", (0.150, 0.022, 0.030), (x0 + s * 0.012, 0.104, 0.858), "M_Steel_Light", rot=(-0.04, 0.0, s * 0.05), bevel=0.006))
    parts.append(add_box("ThighStripe", (0.095, 0.014, 0.026), (x0 + s * 0.012, 0.112, 0.822), "M_Amber", rot=(-0.04, 0.0, 0.0), bevel=0.004))
    _face_bolts(parts, f"ThighBolts{s}", [(x0 + s * 0.132, y, z) for y in (-0.052, 0.052) for z in (0.66, 0.868)], "X", 0.010, 0.012)
    parts.append(add_box("ThighMarkA", (0.010, 0.006, 0.040), (x0 + s * 0.116, 0.052, 0.70), "M_White", bevel=0.0))
    parts.append(add_box("ThighMarkB", (0.026, 0.006, 0.010), (x0 + s * 0.106, 0.052, 0.712), "M_White", bevel=0.0))
    # --- knee servo + armoured cap -> operator_shin (knee pivot) ---
    shin.append(add_cyl("KneeServo", 0.074, 0.132, (x0, 0.012, 0.500), "M_Steel_Dark", rot=(0.0, PI * 0.5, 0.0), segs=14, bevel=0.012))
    shin.append(add_cyl(f"KneeServoCap{s}", 0.050, 0.028, (x0 + s * 0.080, 0.012, 0.500), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=12, bevel=0.006))
    _face_bolts(shin, f"KneeCapBolts{s}", [(x0 + s * 0.096, 0.012, 0.500), (x0 + s * 0.096, 0.036, 0.512), (x0 + s * 0.096, -0.012, 0.512)], "X", 0.008, 0.010)
    shin.append(add_box("KneeArmor", (0.150, 0.085, 0.140), (x0, 0.090, 0.505), "Suit_Dark", rot=(-0.12, 0.0, 0.0), bevel=0.030))
    shin.append(add_box("KneeCapPlate", (0.105, 0.026, 0.070), (x0, 0.135, 0.518), "M_Steel_Light", rot=(-0.12, 0.0, 0.0), bevel=0.012))
    shin.append(add_box("KneeStripe", (0.075, 0.014, 0.022), (x0, 0.148, 0.462), "M_Amber", rot=(-0.12, 0.0, 0.0), bevel=0.004))
    # --- shin: tibia frame, bellows, painted greave, hydraulic pistons/hose ---
    shin.append(add_box("ShinFrame", (0.092, 0.095, 0.300), (x0, -0.008, 0.300), "M_Steel_Dark", bevel=0.020))
    for k, z in enumerate((0.445, 0.414, 0.176)):
        shin.append(add_torus(f"ShinBellows{k}", 0.066, 0.014, (x0, 0.0, z), "M_Rubber", major_segs=14, minor_segs=5))
    shin.append(add_box("ShinArmor", (0.142, 0.080, 0.265), (x0, 0.056, 0.315), "Suit_Base", rot=(0.03, 0.0, 0.0), bevel=0.028))
    shin.append(add_box("ShinSide", (0.036, 0.115, 0.190), (x0 + s * 0.086, 0.008, 0.305), "Suit_Dark", bevel=0.016))
    shin.append(add_box("ShinBand", (0.118, 0.016, 0.028), (x0, 0.099, 0.400), "M_Amber", rot=(0.03, 0.0, 0.0), bevel=0.004))
    _face_bolts(shin, f"ShinBolts{s}", [(x0 + s * 0.108, y, z) for y in (-0.036, 0.036) for z in (0.24, 0.36)], "X", 0.008, 0.010)
    # twin calf hydraulic pistons (housing + bright rod) + hose
    shin.append(add_cyl("CalfHousing", 0.026, 0.170, (x0, -0.082, 0.285), "M_Steel_Dark", segs=10, bevel=0.006))
    shin.append(add_cyl("CalfRod", 0.014, 0.180, (x0, -0.082, 0.430), "M_Steel_Light", segs=8))
    shin.append(add_cyl("CalfHousingB", 0.019, 0.120, (x0 - s * 0.062, -0.042, 0.275), "M_Steel_Dark", segs=8, bevel=0.005))
    shin.append(add_cyl("CalfRodB", 0.010, 0.150, (x0 - s * 0.062, -0.042, 0.395), "M_Steel_Light", segs=8))
    _cable(shin, "CalfHose", [(x0 - s * 0.050, -0.070, 0.458), (x0 - s * 0.072, -0.085, 0.392), (x0 - s * 0.066, -0.098, 0.300), (x0 - s * 0.050, -0.090, 0.210)], 0.010, "M_Rubber")
    # --- ankle servo + boot ---
    shin.append(add_cyl("AnkleServo", 0.062, 0.125, (x0, 0.0, 0.115), "M_Steel_Dark", rot=(0.0, PI * 0.5, 0.0), segs=12, bevel=0.010))
    shin.append(add_cyl(f"AnkleCap{s}", 0.042, 0.026, (x0 + s * 0.076, 0.0, 0.115), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.006))
    shin.append(add_box("BootBellows", (0.165, 0.215, 0.120), (x0, 0.012, 0.105), "M_Rubber", bevel=0.032))
    shin.append(add_box("BootSole", (0.212, 0.365, 0.055), (x0, 0.048, 0.0275), "M_Steel_Dark", bevel=0.012))
    for k, ty in enumerate((-0.085, 0.010, 0.105)):
        shin.append(add_box(f"BootLug{k}", (0.214, 0.060, 0.026), (x0, ty, 0.013), "M_Rubber", bevel=0.004))
    shin.append(add_box("BootToe", (0.190, 0.135, 0.095), (x0, 0.165, 0.086), "Suit_Base", bevel=0.028))
    shin.append(add_box("BootToePlate", (0.125, 0.032, 0.048), (x0, 0.232, 0.088), "M_Steel_Light", bevel=0.010))
    shin.append(add_box("BootHeel", (0.170, 0.070, 0.088), (x0, -0.092, 0.086), "Suit_Dark", bevel=0.022))
    shin.append(add_box("BootInstep", (0.175, 0.140, 0.052), (x0, 0.052, 0.152), "Suit_Dark", rot=(-0.20, 0.0, 0.0), bevel=0.018))
    shin.append(add_box("BootStrap", (0.188, 0.032, 0.026), (x0, 0.030, 0.160), "M_Amber", rot=(-0.18, 0.0, 0.0), bevel=0.005))
    shin.append(add_box("BootRustPlate", (0.060, 0.014, 0.028), (x0 - s * 0.045, 0.170, 0.150), "M_Rust", rot=(-0.1, 0.0, s * 0.2), bevel=0.004))
    _face_bolts(shin, f"BootBolts{s}", [(x0 + s * 0.075, 0.155, 0.105), (x0 - s * 0.075, 0.155, 0.105)], "Z", 0.009, 0.010)
    # --- wear: mud/moss, rust drips, chipped paint, khaki wrap tape ---
    shin.append(add_clump("BootMud", (x0 + s * 0.030, 0.110, 0.150), (0.150, 0.160, 0.055), "M_Rust_Dark", seed=3 + int(s), blobs=3))
    shin.append(add_clump("BootMoss", (x0 - s * 0.055, 0.015, 0.128), (0.085, 0.120, 0.045), "M_Moss_Dark", seed=7 + int(s), blobs=2))
    shin.append(add_streak("GreaveRust", (x0 + s * 0.030, 0.099, 0.452), 0.17, width=0.045, thick=0.018, mat="M_Rust", seed=2))
    shin.append(add_streak("GreaveRustB", (x0 - s * 0.038, 0.098, 0.400), 0.10, width=0.030, thick=0.016, mat="M_Rust_Dark", seed=5))
    parts.append(add_box("ThighTape", (0.120, 0.016, 0.050), (x0, 0.109, 0.678), "M_Khaki", rot=(-0.04, 0.0, s * 0.08), bevel=0.005))
    shin.append(add_box("KneeScuff", (0.060, 0.010, 0.016), (x0 + s * 0.020, 0.152, 0.505), "M_Bare", rot=(-0.12, 0.0, s * 0.3), bevel=0.0))
    parts.append(add_clump("ThighChip", (x0 + s * 0.070, 0.088, 0.862), (0.045, 0.030, 0.030), "M_Bare", seed=8 + int(s), blobs=2))
    leg_ob = join(parts, f"operator_leg_{tag}", pivot=(x0, 0.0, OP_HIP_Z))
    shin_ob = join(shin, f"operator_shin_{tag}", pivot=(x0, OP_KNEE_Y, OP_KNEE_Z))
    parent_to(shin_ob, leg_ob)
    return leg_ob, shin_ob


# ---------------------------------------------------------------------------
# pelvis: cast gearbox, armor plates, hip axle, canister, stencils
# ---------------------------------------------------------------------------

def _pelvis():
    parts = []
    parts.append(add_box("HipGearbox", (0.330, 0.235, 0.190), (0.0, 0.0, 0.955), "M_Gunmetal", bevel=0.040))
    parts.append(add_cyl("HipAxle", 0.038, 0.400, (0.0, 0.0, 0.925), "M_Steel", rot=(0.0, PI * 0.5, 0.0), segs=10))
    parts.append(add_box("PelvisArmor", (0.245, 0.065, 0.175), (0.0, 0.118, 0.940), "Suit_Base", rot=(-0.10, 0.0, 0.0), bevel=0.030))
    parts.append(add_box("PelvisArmorLower", (0.150, 0.040, 0.062), (0.0, 0.138, 0.852), "Suit_Dark", bevel=0.014))
    parts.append(add_box("PelvisRearArmor", (0.260, 0.050, 0.160), (0.0, -0.118, 0.955), "Suit_Dark", bevel=0.022))
    parts.append(add_box("PelvisRim", (0.220, 0.020, 0.026), (0.0, 0.139, 1.022), "M_Steel_Light", rot=(-0.10, 0.0, 0.0), bevel=0.005))
    _face_bolts(parts, "PelvisBolts", [(sx * 0.102, 0.150, 1.012) for sx in (-1, 1)] + [(0.0, 0.155, 0.965), (0.0, 0.145, 0.905)], "Y", 0.010, 0.012)
    parts.append(add_box("PelvisStripe", (0.070, 0.012, 0.022), (-0.060, 0.151, 0.985), "M_Amber", rot=(0.0, 0.55, 0.0), bevel=0.0))
    parts.append(add_box("PelvisTag", (0.050, 0.010, 0.026), (0.070, 0.150, 0.985), "M_Teal_Paint", bevel=0.0))
    parts.append(add_box("PelvisTagBar", (0.034, 0.006, 0.010), (0.070, 0.154, 0.985), "M_White", bevel=0.0))
    # hip joint sockets + rubber gaiters
    for s in (-1.0, 1.0):
        parts.append(add_torus(f"HipSocket{s}", 0.082, 0.016, (s * 0.160, 0.0, 0.925), "M_Rubber", rot=(0.0, PI * 0.5, 0.0), major_segs=16, minor_segs=5))
        parts.append(add_cyl(f"HipSocketPlate{s}", 0.058, 0.022, (s * 0.176, 0.0, 0.925), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=12, bevel=0.004))
    # right-hip power/coolant canister with bracket + hose to torso
    parts.append(add_cyl("SideCanister", 0.044, 0.180, (0.236, -0.055, 0.935), "M_Steel_Light", segs=12, bevel=0.008))
    parts.append(add_cyl("SideCanisterBand", 0.048, 0.034, (0.236, -0.055, 0.965), "M_Amber", segs=12))
    parts.append(add_cyl("SideCanisterCap", 0.036, 0.030, (0.236, -0.055, 1.030), "M_Steel_Dark", segs=10, bevel=0.006))
    parts.append(add_box("SideCanisterBracket", (0.055, 0.085, 0.045), (0.196, -0.050, 0.985), "M_Steel_Dark", bevel=0.010))
    _cable(parts, "SideCanisterHose", [(0.236, -0.055, 1.040), (0.222, -0.045, 1.085), (0.180, -0.020, 1.115)], 0.013, "M_Rubber")
    # left-hip webbing / tool loop (old khaki strap + steel keeper)
    parts.append(add_box("HipStrapL", (0.030, 0.100, 0.150), (-0.232, 0.015, 0.945), "M_Khaki", rot=(0.0, 0.12, 0.06), bevel=0.008))
    parts.append(add_box("HipStrapKeepL", (0.040, 0.040, 0.030), (-0.238, 0.020, 0.985), "M_Steel_Light", bevel=0.006))
    parts.append(add_box("HipPouchL", (0.050, 0.075, 0.100), (-0.236, -0.032, 0.900), "M_Gunmetal", bevel=0.014))
    # --- wear: rust streaks, chipped paint, grease, moss ---
    parts.append(add_streak("PelvisRust", (0.090, 0.152, 1.015), 0.14, width=0.05, thick=0.018, mat="M_Rust", seed=2))
    parts.append(add_streak("PelvisRustB", (-0.080, 0.150, 0.955), 0.09, width=0.04, thick=0.016, mat="M_Rust_Dark", seed=4))
    parts.append(add_clump("PelvisChip", (0.150, 0.060, 1.035), (0.055, 0.050, 0.028), "M_Bare", seed=6, blobs=2))
    parts.append(add_clump("PelvisMoss", (-0.170, -0.060, 0.880), (0.075, 0.090, 0.030), "M_Moss_Dark", seed=11, blobs=2))
    parts.append(add_cyl("SideCanisterRust", 0.0465, 0.024, (0.236, -0.055, 0.900), "M_Rust", segs=12))
    return join(parts, "operator_pelvis", pivot=(0.0, 0.0, 0.95))


# ---------------------------------------------------------------------------
# torso: ribbed waist bellows, cast frame, painted breastplate, flush lamp socket
# ---------------------------------------------------------------------------

def _torso():
    parts = []
    # --- waist joint: central spine + ribbed rubber bellows + side pistons ---
    parts.append(add_cyl("SpineCore", 0.108, 0.220, (0.0, -0.005, 1.150), "M_Steel_Dark", segs=14, bevel=0.012))
    for i, z in enumerate((1.085, 1.130, 1.175, 1.220)):
        parts.append(add_torus(f"WaistBellows{i}", 0.118, 0.022, (0.0, -0.002, z), "M_Rubber", scale=(1.0, 0.82, 1.0), major_segs=18, minor_segs=5))
    for s in (-1.0, 1.0):
        parts.append(add_cyl(f"WaistPistonRod{s}", 0.014, 0.150, (s * 0.128, -0.060, 1.145), "M_Steel_Light", rot=(0.18, s * 0.10, 0.0), segs=8))
        parts.append(add_cyl(f"WaistPistonHouse{s}", 0.023, 0.090, (s * 0.122, -0.052, 1.095), "M_Steel_Dark", rot=(0.18, s * 0.10, 0.0), segs=10, bevel=0.005))
    # segmented front abdominal lames (armoured ribs)
    parts.append(add_box("AbLameLow", (0.320, 0.060, 0.060), (0.0, 0.098, 1.130), "Suit_Dark", bevel=0.020))
    parts.append(add_box("AbLameHigh", (0.350, 0.065, 0.060), (0.0, 0.112, 1.200), "Suit_Base", bevel=0.020))
    parts.append(add_box("AbLameRim", (0.300, 0.016, 0.020), (0.0, 0.140, 1.226), "M_Steel_Light", bevel=0.004))
    # --- cast torso frame + tintable armour plates ---
    parts.append(add_box("TorsoFrame", (0.380, 0.280, 0.340), (0.0, 0.0, 1.395), "M_Gunmetal", bevel=0.055))
    parts.append(add_box("ChestPlate", (0.420, 0.085, 0.300), (0.0, 0.1535, 1.395), "Suit_Base", bevel=0.045))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"SidePlate{s}", (0.055, 0.300, 0.280), (s * 0.209, 0.012, 1.395), "Suit_Dark", bevel=0.024))
        parts.append(add_box(f"SideVentRib{s}", (0.020, 0.018, 0.180), (s * 0.240, 0.065, 1.390), "M_Steel_Light", bevel=0.004))
        parts.append(add_box(f"SideVentSlat{s}", (0.020, 0.014, 0.022), (s * 0.242, 0.070, 1.39), "M_Black", bevel=0.0))
    parts.append(add_box("CollarPlate", (0.340, 0.260, 0.075), (0.0, 0.020, 1.560), "M_Gunmetal", bevel=0.026))
    parts.append(add_box("LowerRibPlate", (0.360, 0.230, 0.055), (0.0, 0.040, 1.255), "Suit_Dark", bevel=0.018))
    # weld seams + bolts on the breastplate
    parts.append(add_box("ChestSeamL", (0.014, 0.012, 0.276), (-0.198, 0.194, 1.396), "M_Steel_Light", bevel=0.004))
    parts.append(add_box("ChestSeamR", (0.014, 0.012, 0.276), (0.198, 0.194, 1.396), "M_Steel_Light", bevel=0.004))
    _face_bolts(parts, "ChestBolts", [(-0.172, 0.198, 1.286), (0.172, 0.198, 1.286), (-0.172, 0.198, 1.504), (0.172, 0.198, 1.504),
                                      (-0.050, 0.198, 1.286), (0.050, 0.198, 1.286)], "Y", 0.011, 0.013)
    # lamp socket recess backing (lamp node overlays it)
    parts.append(add_cyl("LampSocket", 0.064, 0.018, (0.0, 0.190, 1.370), "M_Black", rot=(PI * 0.5, 0.0, 0.0), segs=18))
    # --- stencils, hazard band, status LEDs on the breastplate ---
    _hazard_band(parts, "ChestHazard", -0.118, 0.199, 1.508, width=0.135, n=4, sw=0.024, sh=0.038)
    _stencil_r07(parts, "ChestR07", 0.118, 0.201, 1.508, s=0.86)
    _arrow(parts, "ChestArrow", 0.118, 0.199, 1.286, s=1.15)
    parts.append(add_box("ChestIdPatch", (0.085, 0.012, 0.040), (0.130, 0.197, 1.386), "M_Teal_Paint", bevel=0.004))
    parts.append(add_box("ChestIdBarA", (0.050, 0.006, 0.008), (0.130, 0.203, 1.396), "M_White", bevel=0.0))
    parts.append(add_box("ChestIdBarB", (0.034, 0.006, 0.008), (0.122, 0.203, 1.380), "M_White", bevel=0.0))
    parts.append(add_sphere("ChestLedCyan", 0.012, (-0.148, 0.202, 1.362), "E_Cyan", subdiv=1))
    parts.append(add_sphere("ChestLedAmber", 0.011, (-0.118, 0.202, 1.362), "E_Amber", subdiv=1))
    for k in range(3):
        parts.append(add_box(f"ChestVent{k}", (0.052, 0.012, 0.010), (-0.132, 0.198, 1.318 - k * 0.022), "M_Black", bevel=0.0))
    # --- shoulder sockets + yokes + neck collar ---
    for s in (-1.0, 1.0):
        parts.append(add_sphere(f"ShoulderSocket{s}", 0.086, (s * 0.296, 0.0, 1.505), "M_Steel_Dark", subdiv=2))
        parts.append(add_torus(f"ShoulderBoot{s}", 0.078, 0.020, (s * 0.258, 0.0, 1.505), "M_Rubber", rot=(0.0, PI * 0.5, 0.0), major_segs=16, minor_segs=5))
        parts.append(add_box(f"Yoke{s}", (0.150, 0.250, 0.095), (s * 0.190, 0.0, 1.552), "Suit_Dark", rot=(0.0, s * 0.22, 0.0), bevel=0.032))
        parts.append(add_box(f"YokeRim{s}", (0.120, 0.026, 0.024), (s * 0.185, 0.118, 1.560), "M_Steel_Light", rot=(0.0, s * 0.22, 0.0), bevel=0.005))
        parts.append(add_box(f"YokeStripe{s}", (0.032, 0.020, 0.065), (s * 0.228, 0.020, 1.575), "M_Amber", rot=(0.0, s * 0.22, 0.0), bevel=0.004))
    parts.append(add_cyl("NeckCollar", 0.094, 0.080, (0.0, 0.0, 1.600), "M_Steel_Dark", segs=14, bevel=0.012))
    parts.append(add_torus("NeckRing", 0.104, 0.020, (0.0, 0.0, 1.636), "M_Steel_Light", major_segs=18, minor_segs=6))
    # --- back plate for the recorder pack mounts ---
    parts.append(add_box("BackPlate", (0.350, 0.055, 0.310), (0.0, -0.160, 1.385), "M_Gunmetal", bevel=0.030))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"BackMount{s}", (0.055, 0.055, 0.095), (s * 0.130, -0.190, 1.460), "M_Steel_Light", bevel=0.012))
        parts.append(add_box(f"BackMountLow{s}", (0.055, 0.055, 0.080), (s * 0.130, -0.190, 1.300), "M_Steel_Dark", bevel=0.012))
    # side cable looms + chest hydraulic lines
    for s in (-1.0, 1.0):
        _cable(parts, f"TorsoCableA{s}", [(s * 0.205, -0.060, 1.235), (s * 0.240, -0.030, 1.330), (s * 0.235, 0.050, 1.455), (s * 0.200, 0.090, 1.520)], 0.014, "M_Rubber")
        _cable(parts, f"TorsoCableB{s}", [(s * 0.150, -0.160, 1.470), (s * 0.205, -0.140, 1.430), (s * 0.228, -0.060, 1.360), (s * 0.215, 0.010, 1.250)], 0.011, "M_Rubber")
    _cable(parts, "ChestHoseL", [(-0.176, 0.170, 1.325), (-0.196, 0.178, 1.390), (-0.176, 0.186, 1.470), (-0.118, 0.190, 1.495)], 0.012, "M_Rubber")
    # --- bunker wear: rust drips, moss/lichen on yoke, chips, grease, tape ---
    parts.append(add_streak("ChestRustA", (0.140, 0.199, 1.500), 0.15, width=0.05, thick=0.016, mat="M_Rust", seed=1))
    parts.append(add_streak("ChestRustB", (-0.170, 0.198, 1.290), 0.075, width=0.04, thick=0.014, mat="M_Rust_Dark", seed=6))
    parts.append(add_box("ChestScratch", (0.075, 0.010, 0.016), (0.128, 0.201, 1.340), "M_Bare", rot=(0.0, 0.5, 0.0), bevel=0.0))
    parts.append(add_box("ChestTape", (0.105, 0.014, 0.040), (0.148, 0.201, 1.318), "M_Khaki", rot=(0.0, 0.22, 0.0), bevel=0.005))
    parts.append(add_clump("ShoulderMoss", (-0.225, 0.010, 1.596), (0.100, 0.150, 0.032), "M_Moss_Dark", seed=21, blobs=3))
    parts.append(add_clump("YokeChip", (0.230, 0.085, 1.586), (0.060, 0.055, 0.030), "M_Bare", seed=22, blobs=2))
    parts.append(add_box("TorsoGrease", (0.240, 0.026, 0.038), (0.0, 0.120, 1.102), "M_Rust_Dark", bevel=0.008))
    parts.append(add_clump("TorsoLichen", (0.105, -0.120, 1.566), (0.090, 0.080, 0.030), "M_Lichen", seed=23, blobs=2))
    return join(parts, "operator_torso", pivot=(0.0, 0.0, TORSO_Z))


# ---------------------------------------------------------------------------
# head: armoured old sensor head (camera housing, dark face glass, side pods)
# ---------------------------------------------------------------------------

def _helmet():
    parts = []
    # neck stalk + rubber bellows + steel ring
    parts.append(add_cyl("NeckStalk", 0.074, 0.105, (0.0, 0.0, 1.632), "M_Steel_Dark", segs=14, bevel=0.010))
    parts.append(add_torus("NeckGaiter", 0.080, 0.016, (0.0, 0.0, 1.655), "M_Rubber", major_segs=16, minor_segs=5))
    parts.append(add_torus("NeckCollarRing", 0.092, 0.018, (0.0, 0.0, 1.672), "M_Steel_Light", major_segs=18, minor_segs=5))
    # main armoured camera housing (tintable painted shell)
    parts.append(add_box("HeadHousing", (0.300, 0.285, 0.240), (0.0, 0.008, 1.752), "Suit_Base", bevel=0.050, segs=2))
    parts.append(add_box("HeadTopArmor", (0.262, 0.240, 0.050), (0.0, 0.000, 1.885), "Suit_Dark", bevel=0.020))
    parts.append(add_box("HeadTopRim", (0.200, 0.020, 0.022), (0.0, 0.116, 1.902), "M_Steel_Light", bevel=0.004))
    # roof lifting lug / sensor mast stub + gimbal plate for the halo variant
    parts.append(add_box("HeadRoofRail", (0.090, 0.170, 0.028), (0.0, -0.040, 1.912), "M_Gunmetal", bevel=0.006))
    parts.append(add_torus("HeadLiftEye", 0.030, 0.008, (0.0, -0.105, 1.930), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=12, minor_segs=4))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"HeadSide{s}", (0.042, 0.220, 0.175), (s * 0.160, 0.0, 1.742), "Suit_Dark", bevel=0.022))
        parts.append(add_box(f"HeadSideRim{s}", (0.020, 0.026, 0.140), (s * 0.184, 0.080, 1.752), "M_Steel_Light", bevel=0.005))
        _face_bolts(parts, f"HeadSideBolts{s}", [(s * 0.186, y, z) for y in (-0.070, 0.060) for z in (1.668, 1.820)], "X", 0.010, 0.012)
    # dark optic glass face + bolted frame (brow, jaw, side rails)
    parts.append(add_box("FaceGlass", (0.252, 0.045, 0.150), (0.0, 0.134, 1.683), "M_DarkGlass", bevel=0.020))
    parts.append(add_box("BrowArmor", (0.305, 0.130, 0.058), (0.0, 0.112, 1.776), "M_Gunmetal", rot=(0.20, 0.0, 0.0), bevel=0.020))
    parts.append(add_box("BrowStripe", (0.120, 0.015, 0.018), (-0.070, 0.172, 1.792), "M_Amber", rot=(0.20, 0.0, 0.0), bevel=0.0))
    _stencil_r07(parts, "HeadR07", 0.072, 0.180, 1.786, s=0.46, t=0.005)
    parts.append(add_box("JawArmor", (0.262, 0.095, 0.058), (0.0, 0.114, 1.602), "M_Steel_Dark", bevel=0.020))
    parts.append(add_box("JawVent", (0.120, 0.022, 0.026), (0.0, 0.162, 1.598), "M_Black", bevel=0.0))
    for i in range(3):
        parts.append(add_box(f"JawVentBar{i}", (0.096, 0.012, 0.008), (0.0, 0.170, 1.590 + i * 0.011), "M_Steel_Light", bevel=0.0))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"FaceRail{s}", (0.034, 0.065, 0.132), (s * 0.134, 0.134, 1.683), "M_Steel_Dark", bevel=0.012))
    _face_bolts(parts, "FaceBolts", [(-0.132, 0.180, 1.748), (0.132, 0.180, 1.748), (-0.132, 0.178, 1.622), (0.132, 0.178, 1.622)], "Y", 0.010, 0.012)
    # side sensor pods (old camera/ear cans) with caps, gaskets, LEDs, vents
    for s in (-1.0, 1.0):
        parts.append(add_cyl(f"EarPod{s}", 0.056, 0.055, (s * 0.186, 0.0, 1.702), "M_Gunmetal", rot=(0.0, PI * 0.5, 0.0), segs=14, bevel=0.012))
        parts.append(add_torus(f"EarPodSeal{s}", 0.048, 0.010, (s * 0.160, 0.0, 1.702), "M_Rubber", rot=(0.0, PI * 0.5, 0.0), major_segs=14, minor_segs=5))
        parts.append(add_cyl(f"EarPodCap{s}", 0.036, 0.032, (s * 0.224, 0.0, 1.702), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=12, bevel=0.008))
        for k in range(3):
            parts.append(add_box(f"EarVent{s}_{k}", (0.018, 0.030, 0.008), (s * 0.214, 0.0, 1.742 + k * 0.020), "M_Black", bevel=0.0))
    parts.append(add_sphere("EarLedR", 0.010, (0.242, 0.022, 1.722), "E_Cyan", subdiv=1))
    parts.append(add_sphere("EarLedL", 0.009, (-0.242, 0.022, 1.714), "E_Amber", subdiv=1))
    # rear housing: vents, cable glands, hoses to torso
    parts.append(add_box("HeadRear", (0.240, 0.080, 0.180), (0.0, -0.146, 1.742), "M_Gunmetal", bevel=0.026))
    for k in range(3):
        parts.append(add_box(f"HeadRearVent{k}", (0.140, 0.014, 0.014), (0.0, -0.190, 1.790 - k * 0.032), "M_Black", bevel=0.0))
    _face_bolts(parts, "RearBolts", [(-0.100, -0.188, 1.822), (0.100, -0.188, 1.822), (-0.100, -0.188, 1.664), (0.100, -0.188, 1.664)], "Y", 0.010, 0.012)
    _cable(parts, "HeadCableA", [(-0.070, -0.185, 1.690), (-0.112, -0.225, 1.650), (-0.140, -0.220, 1.590), (-0.150, -0.170, 1.540)], 0.013, "M_Rubber")
    _cable(parts, "HeadCableB", [(0.070, -0.185, 1.684), (0.105, -0.220, 1.642), (0.120, -0.205, 1.592), (0.118, -0.160, 1.545)], 0.011, "M_Rubber")
    parts.append(add_cyl("HeadCableGlandA", 0.020, 0.030, (-0.070, -0.182, 1.690), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=8))
    parts.append(add_cyl("HeadCableGlandB", 0.018, 0.028, (0.070, -0.182, 1.684), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=8))
    # --- wear: rust drips under brow bolts, lichen on crown, scuffs, tape tag ---
    parts.append(add_streak("BrowRust", (-0.105, 0.180, 1.786), 0.085, width=0.040, thick=0.016, mat="M_Rust", seed=3))
    parts.append(add_streak("JawRust", (0.095, 0.166, 1.606), 0.050, width=0.030, thick=0.014, mat="M_Rust_Dark", seed=12))
    parts.append(add_clump("HeadLichen", (-0.085, -0.060, 1.906), (0.095, 0.100, 0.026), "M_Lichen", seed=9, blobs=3))
    parts.append(add_clump("HeadMoss", (0.115, -0.120, 1.880), (0.075, 0.070, 0.026), "M_Moss_Dark", seed=10, blobs=2))
    parts.append(add_box("HeadScuff", (0.060, 0.014, 0.016), (0.152, 0.098, 1.842), "M_Bare", rot=(0.3, 0.3, 0.5), bevel=0.0))
    parts.append(add_box("HeadChip", (0.050, 0.030, 0.018), (-0.140, 0.118, 1.878), "M_Bare", rot=(0.2, 0.0, 0.2), bevel=0.0))
    parts.append(add_box("HeadTape", (0.095, 0.012, 0.034), (0.070, -0.190, 1.690), "M_Khaki", rot=(0.0, -0.15, 0.0), bevel=0.004))
    return join(parts, "operator_helmet", pivot=HELMET_PIVOT)


# ---------------------------------------------------------------------------
# visor variants: old robot optics (materials VisorGlow / _A / _B preserved)
# ---------------------------------------------------------------------------

def _visor_standard():
    """Single round CRT/camera lens in a bolted cast bezel."""
    parts = []
    y = 0.196
    z = 1.683
    parts.append(add_cyl("LensBarrel", 0.064, 0.052, (0.0, y, z), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=18, bevel=0.010))
    parts.append(add_torus("LensBezel", 0.070, 0.014, (0.0, y + 0.028, z), "M_Gunmetal_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=20, minor_segs=5))
    parts.append(add_cyl("LensFrontRing", 0.057, 0.022, (0.0, y + 0.036, z), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=18, bevel=0.004))
    parts.append(add_cyl("LensGlass", 0.044, 0.020, (0.0, y + 0.044, z), "VisorGlow", rot=(PI * 0.5, 0.0, 0.0), segs=18))
    parts.append(add_sphere("LensIris", 0.018, (0.0, y + 0.056, z), "M_Black", scale=(1.0, 0.35, 1.0), subdiv=2))
    parts.append(add_torus("LensIrisRing", 0.026, 0.005, (0.0, y + 0.053, z), "VisorGlow", rot=(PI * 0.5, 0.0, 0.0), major_segs=16, minor_segs=4))
    for k in range(4):
        a = k * PI / 2.0 + PI / 4.0
        parts.append(add_cyl(f"BezelBolt{k}", 0.010, 0.016, (math.cos(a) * 0.070, y + 0.036, z + math.sin(a) * 0.070), "M_Bare",
                             rot=(PI * 0.5, 0.0, 0.0), segs=6))
    parts.append(add_box("LensHoodTop", (0.135, 0.055, 0.016), (0.0, y + 0.030, z + 0.082), "M_Gunmetal", rot=(0.18, 0.0, 0.0), bevel=0.005))
    parts.append(add_box("LensHoodTab", (0.040, 0.016, 0.020), (-0.040, y + 0.048, z + 0.086), "M_Amber", rot=(0.18, 0.0, 0.0), bevel=0.0))
    parts.append(add_clump("LensRust", (0.052, y + 0.020, z - 0.056), (0.040, 0.035, 0.022), "M_Rust", seed=51, blobs=2))
    return join(parts, "operator_visor_standard", pivot=VISOR_PIVOT)


def _visor_split():
    """Twin round lenses: left A (amber), right B (cyan)."""
    parts = []
    z = 1.683
    for x, mat, tag in ((-0.066, "VisorGlow_A", "A"), (0.066, "VisorGlow_B", "B")):
        parts.append(add_cyl(f"SplitBarrel{tag}", 0.041, 0.050, (x, 0.194, z), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=16, bevel=0.008))
        parts.append(add_torus(f"SplitBezel{tag}", 0.043, 0.010, (x, 0.220, z), "M_Gunmetal_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=18, minor_segs=4))
        parts.append(add_cyl(f"SplitFront{tag}", 0.035, 0.018, (x, 0.226, z), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=16, bevel=0.003))
        parts.append(add_sphere(f"VisorHalf{tag}", 0.026, (x, 0.234, z), mat, scale=(1.0, 0.45, 1.0), subdiv=2))
        parts.append(add_sphere(f"SplitPupil{tag}", 0.010, (x, 0.242, z), "M_Black", scale=(1.0, 0.35, 1.0), subdiv=1))
        parts.append(add_clump(f"SplitRust{tag}", (x + 0.030, 0.214, z - 0.040), (0.034, 0.030, 0.020), "M_Rust", seed=52 + int(x * 10), blobs=2))
    parts.append(add_box("SplitBridge", (0.036, 0.060, 0.075), (0.0, 0.192, z), "M_Steel_Dark", bevel=0.010))
    parts.append(add_box("SplitBrow", (0.280, 0.065, 0.036), (0.0, 0.190, z + 0.074), "M_Gunmetal", rot=(0.14, 0.0, 0.0), bevel=0.012))
    parts.append(add_box("SplitJaw", (0.255, 0.060, 0.030), (0.0, 0.188, z - 0.074), "M_Steel_Dark", bevel=0.010))
    parts.append(add_box("SplitBrowStripe", (0.080, 0.014, 0.014), (-0.070, 0.224, z + 0.082), "M_Amber", rot=(0.14, 0.0, 0.0), bevel=0.0))
    parts.append(add_box("SplitRangefinder", (0.022, 0.030, 0.070), (0.128, 0.196, z + 0.090), "M_Steel_Light", rot=(0.0, 0.0, 0.28), bevel=0.005))
    for k, x in enumerate((-0.132, 0.132)):
        parts.append(add_box(f"SplitSide{k}", (0.026, 0.056, 0.120), (x, 0.186, z), "M_Steel_Dark", bevel=0.008))
    return join(parts, "operator_visor_split", pivot=VISOR_PIVOT)


def _visor_halo():
    """Wide slit sensor bar + rugged gunmetal halo search ring on a roof gimbal."""
    parts = []
    z = 1.683
    parts.append(add_box("HaloFrameTop", (0.300, 0.065, 0.036), (0.0, 0.180, z + 0.060), "M_Steel_Dark", bevel=0.012))
    parts.append(add_box("HaloFrameBottom", (0.300, 0.065, 0.036), (0.0, 0.180, z - 0.060), "M_Steel_Dark", bevel=0.012))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"HaloFrameSide{s}", (0.036, 0.062, 0.120), (s * 0.142, 0.180, z), "M_Steel_Dark", bevel=0.010))
        parts.append(add_box(f"HaloFin{s}", (0.020, 0.048, 0.070), (s * 0.166, 0.120, z + 0.072), "M_Steel_Light", rot=(0.0, s * -0.35, 0.0), bevel=0.006))
    parts.append(add_box("HaloVisorSlit", (0.248, 0.046, 0.058), (0.0, 0.204, z), "VisorGlow", bevel=0.016))
    parts.append(add_box("HaloSensorBar", (0.110, 0.054, 0.072), (0.0, 0.200, z), "M_Steel_Dark", bevel=0.014))
    parts.append(add_sphere("HaloSensorCore", 0.022, (0.0, 0.232, z), "VisorGlow", scale=(1.0, 0.45, 1.0), subdiv=2))
    # roof gimbal + rugged halo search ring (steel outer ring, thin emissive inner band)
    parts.append(add_cyl("HaloGimbalBase", 0.056, 0.050, (0.0, -0.040, 1.932), "M_Gunmetal", segs=12, bevel=0.008))
    parts.append(add_torus("HaloRingSteel", 0.196, 0.018, (0.0, -0.040, 1.966), "M_Gunmetal_Light", rot=(0.10, 0.0, 0.0), major_segs=26, minor_segs=5))
    parts.append(add_torus("HaloRingGlow", 0.176, 0.008, (0.0, -0.040, 1.966), "VisorGlow", rot=(0.10, 0.0, 0.0), major_segs=24, minor_segs=4))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"HaloRingClamp{s}", (0.036, 0.050, 0.050), (s * 0.185, -0.040, 1.950), "M_Steel_Dark", rot=(0.0, 0.0, s * 0.5), bevel=0.008))
    return join(parts, "operator_visor_halo", pivot=VISOR_PIVOT)


def _visor_veteran():
    """Heavy armoured brow with clustered multi-optic array + battle scar slit."""
    parts = []
    z = 1.680
    # clustered optics: main left lens + two smaller right lenses
    for x, r, tag in ((-0.050, 0.038, "Main"), (0.050, 0.024, "AuxA"), (0.100, 0.018, "AuxB")):
        parts.append(add_cyl(f"VetBarrel{tag}", r + 0.010, 0.046, (x, 0.194, z), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=16, bevel=0.007))
        parts.append(add_torus(f"VetBezel{tag}", r + 0.010, 0.008, (x, 0.218, z), "M_Gunmetal_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=18, minor_segs=4))
        parts.append(add_sphere(f"VetLens{tag}", r, (x, 0.228, z), "VisorGlow", scale=(1.0, 0.45, 1.0), subdiv=2))
        parts.append(add_sphere(f"VetPupil{tag}", r * 0.36, (x, 0.236, z), "M_Black", scale=(1.0, 0.35, 1.0), subdiv=1))
    # heavy riveted brow plate with overhang + cheek guards + jaw plate
    parts.append(add_box("VeteranBrow", (0.322, 0.098, 0.072), (0.0, 0.168, z + 0.086), "M_Gunmetal", rot=(0.22, 0.0, 0.0), bevel=0.022))
    parts.append(add_box("VeteranBrowLip", (0.300, 0.030, 0.024), (0.0, 0.214, z + 0.056), "M_Steel_Light", rot=(0.22, 0.0, 0.0), bevel=0.006))
    parts.append(add_box("VeteranJawPlate", (0.262, 0.070, 0.060), (0.0, 0.176, z - 0.080), "M_Steel_Dark", bevel=0.018))
    parts.append(add_box("VeteranSideL", (0.050, 0.070, 0.150), (-0.155, 0.166, z), "M_Steel_Dark", bevel=0.016))
    parts.append(add_box("VeteranSideR", (0.050, 0.070, 0.150), (0.155, 0.166, z), "M_Steel_Dark", bevel=0.016))
    parts.append(add_box("VeteranCheekVent", (0.060, 0.050, 0.038), (0.112, 0.182, z - 0.052), "M_Steel_Light", bevel=0.010))
    _face_bolts(parts, "VeteranRivets", [(-0.135, 0.220, z + 0.084), (0.135, 0.220, z + 0.084), (-0.135, 0.218, z + 0.070), (0.135, 0.218, z + 0.070)], "Y", 0.010, 0.012)
    # battle scar: dark cut with hot emissive core across the right cheek/brow
    parts.append(add_box("VeteranScarCut", (0.048, 0.038, 0.160), (0.088, 0.206, z), "M_Black", rot=(0.0, 0.30, 0.0), bevel=0.006))
    parts.append(add_box("VeteranScarGlow", (0.018, 0.030, 0.146), (0.088, 0.220, z), "VisorGlow", rot=(0.0, 0.30, 0.0), bevel=0.004))
    parts.append(add_box("VeteranStripe", (0.070, 0.014, 0.016), (-0.080, 0.224, z + 0.090), "M_Amber", rot=(0.22, 0.0, 0.0), bevel=0.0))
    parts.append(add_clump("VeteranRust", (-0.120, 0.206, z - 0.050), (0.040, 0.028, 0.026), "M_Rust", seed=55, blobs=2))
    return join(parts, "operator_visor_veteran", pivot=VISOR_PIVOT)


# ---------------------------------------------------------------------------
# arm: servo shoulder/elbow, painted cast plates, piston, gripper hand
# ---------------------------------------------------------------------------

def _arm(side):
    """Arm split into two articulated nodes (child bones inherit the parent transform):

    * `operator_arm_{l|r}`       - shoulder-pivoted assembly (shoulder servo, pauldron armour, upper arm
                                   frame/plates/piston, elbow servo/pad). Legacy name + shoulder pivot.
    * `operator_forearm_{l|r}`   - child at the elbow pivot (px + s*0.078, 0, 1.218): forearm frame/armour,
                                   wrist instrument, hand gripper. Note: the torso/chest lamp are NOT
                                   parented to the arm.

    Returns (arm_obj, forearm_obj).
    """
    s = side
    tag = "l" if s < 0 else "r"
    parts = []
    fore = []
    px = 0.315 * s
    ex = px + s * OP_ELBOW_DX
    fx = px + s * 0.086
    # shoulder servo (cylinder along X) + cap + rubber seal -> operator_arm (shoulder pivot)
    parts.append(add_cyl("ShoulderServo", 0.084, 0.120, (px, 0.0, 1.495), "M_Steel_Dark", rot=(0.0, PI * 0.5, 0.0), segs=14, bevel=0.012))
    parts.append(add_cyl(f"ShoulderCap{s}", 0.058, 0.030, (px + s * 0.076, 0.0, 1.495), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=12, bevel=0.006))
    parts.append(add_torus(f"ShoulderSeal{s}", 0.078, 0.018, (px - s * 0.050, 0.0, 1.495), "M_Rubber", rot=(0.0, PI * 0.5, 0.0), major_segs=16, minor_segs=5))
    _face_bolts(parts, f"ShoulderBolts{s}", [(px + s * 0.093, y, z) for y in (-0.034, 0.034) for z in (1.495 + 0.0,)] + [(px + s * 0.093, 0.0, 1.529), (px + s * 0.093, 0.0, 1.461)], "X", 0.009, 0.012)
    # cast shoulder armour (tintable) + rim + hazard + rivets
    parts.append(add_box("Pauldron", (0.160, 0.225, 0.145), (px + s * 0.036, 0.0, 1.556), "Suit_Base", rot=(0.0, s * 0.20, s * 0.06), bevel=0.038))
    parts.append(add_box("PauldronSide", (0.042, 0.190, 0.125), (px + s * 0.104, 0.0, 1.530), "Suit_Dark", rot=(0.0, s * 0.20, 0.0), bevel=0.020))
    parts.append(add_box("PauldronRim", (0.130, 0.026, 0.022), (px + s * 0.044, 0.108, 1.588), "M_Steel_Light", rot=(0.0, s * 0.20, s * 0.06), bevel=0.005))
    parts.append(add_box("PauldronStripe", (0.028, 0.150, 0.032), (px + s * 0.122, 0.012, 1.574), "M_Amber", rot=(0.0, s * 0.20, 0.0), bevel=0.004))
    _face_bolts(parts, f"PauldronBolts{s}", [(px + s * 0.126, y, z) for y in (-0.060, 0.070) for z in (1.494, 1.566)], "X", 0.009, 0.012)
    parts.append(add_box("PauldronMarkA", (0.010, 0.006, 0.040), (px + s * 0.116, 0.064, 1.535), "M_White", bevel=0.0))
    parts.append(add_box("PauldronMarkB", (0.022, 0.006, 0.010), (px + s * 0.108, 0.064, 1.520), "M_White", bevel=0.0))
    # upper arm: dark frame + bellows + painted plate + piston
    parts.append(add_box("UpperArmFrame", (0.092, 0.102, 0.250), (px + s * 0.044, 0.0, 1.356), "M_Steel_Dark", rot=(0.0, s * 0.12, 0.0), bevel=0.020))
    for k, z in enumerate((1.452, 1.420)):
        parts.append(add_torus(f"UpperBellows{k}", 0.062, 0.013, (px + s * 0.048, 0.0, z), "M_Rubber", rot=(0.0, s * 0.12, 0.0), major_segs=14, minor_segs=5))
    parts.append(add_box("UpperArmPlate", (0.112, 0.148, 0.175), (px + s * 0.060, 0.006, 1.372), "Suit_Base", rot=(0.0, s * 0.12, 0.0), bevel=0.026))
    parts.append(add_cyl("UpperPistonRod", 0.011, 0.170, (px + s * 0.046, -0.078, 1.368), "M_Steel_Light", rot=(0.0, s * 0.12, 0.0), segs=8))
    parts.append(add_cyl("UpperPistonHouse", 0.019, 0.085, (px + s * 0.040, -0.078, 1.310), "M_Steel_Dark", rot=(0.0, s * 0.12, 0.0), segs=10, bevel=0.004))
    # elbow servo + pad (belongs to the upper arm; the forearm pivots on it at ex, 0, 1.218)
    parts.append(add_cyl("ElbowServo", 0.064, 0.122, (ex, 0.0, 1.218), "M_Steel_Dark", rot=(0.0, PI * 0.5, 0.0), segs=14, bevel=0.010))
    parts.append(add_cyl(f"ElbowCap{s}", 0.044, 0.026, (ex + s * 0.074, 0.0, 1.218), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.005))
    parts.append(add_box("ElbowPad", (0.108, 0.118, 0.098), (ex + s * 0.004, -0.030, 1.236), "Suit_Dark", bevel=0.026))
    parts.append(add_box("ElbowPlate", (0.072, 0.028, 0.052), (ex + s * 0.004, -0.092, 1.236), "M_Steel_Light", bevel=0.010))
    _face_bolts(parts, f"ElbowBolts{s}", [(ex + s * 0.090, 0.0, 1.218), (ex + s * 0.090, 0.032, 1.218), (ex + s * 0.090, -0.032, 1.218)], "X", 0.008, 0.010)
    # forearm: dark actuator frame + painted armour shell + side plate + bands -> operator_forearm
    fore.append(add_box("ForearmFrame", (0.100, 0.112, 0.255), (fx, 0.010, 1.076), "M_Steel_Dark", bevel=0.020))
    fore.append(add_box("ForearmArmor", (0.142, 0.162, 0.205), (fx + s * 0.004, 0.012, 1.086), "Suit_Base", bevel=0.032))
    fore.append(add_box("ForearmSide", (0.040, 0.145, 0.175), (fx + s * 0.082, 0.010, 1.084), "Suit_Dark", bevel=0.018))
    fore.append(add_box("ForearmSideRim", (0.022, 0.130, 0.024), (fx + s * 0.096, 0.010, 1.168), "M_Steel_Light", bevel=0.004))
    fore.append(add_cyl("ForearmBand", 0.079, 0.030, (fx, 0.012, 1.002), "M_Amber", segs=14, bevel=0.004))
    fore.append(add_cyl("ForearmPistonRod", 0.011, 0.200, (fx, -0.078, 1.090), "M_Steel_Light", segs=8))
    fore.append(add_cyl("ForearmPistonHouse", 0.019, 0.090, (fx, -0.078, 1.000), "M_Steel_Dark", segs=10, bevel=0.004))
    _cable(fore, f"ForearmHose{s}", [(fx - s * 0.060, -0.060, 1.190), (fx - s * 0.088, -0.030, 1.150), (fx - s * 0.084, 0.020, 1.040), (fx - s * 0.060, 0.030, 0.965)], 0.011, "M_Rubber")
    for k, z in enumerate((0.988, 0.966)):
        fore.append(add_torus(f"WristBellows{k}", 0.068, 0.016, (fx, 0.020, z), "M_Rubber", major_segs=14, minor_segs=5))
    fore.append(add_cyl("WristCuff", 0.074, 0.052, (fx, 0.020, 0.938), "M_Steel_Light", segs=14, bevel=0.010))
    _face_bolts(fore, f"ForearmBolts{s}", [(fx + s * 0.100, 0.010, 1.120), (fx + s * 0.100, 0.010, 1.040), (fx + s * 0.100, 0.080, 1.090), (fx + s * 0.100, -0.050, 1.090)], "X", 0.009, 0.012)
    fore.append(add_box("ForearmTape", (0.055, 0.118, 0.045), (fx - s * 0.072, 0.012, 1.110), "M_Khaki", bevel=0.006))
    if s < 0:
        # old wrist instrument on the left arm (dim CRT read-out, E_Cyan)
        fore.append(add_box("WristComp", (0.060, 0.090, 0.105), (fx - 0.088, 0.040, 1.085), "M_Gunmetal", rot=(0.0, 0.18, 0.0), bevel=0.014))
        fore.append(add_box("WristCompScreen", (0.020, 0.055, 0.062), (fx - 0.114, 0.047, 1.090), "E_Cyan", rot=(0.0, 0.18, 0.0), bevel=0.004))
        fore.append(add_box("WristCompRim", (0.024, 0.065, 0.016), (fx - 0.112, 0.045, 1.132), "M_Steel_Light", rot=(0.0, 0.18, 0.0), bevel=0.003))
    # mechanical manipulator hand (steel gripper + rubber pads)
    fore.append(add_box("GripperPalm", (0.108, 0.118, 0.095), (fx, 0.026, 0.868), "M_Steel_Dark", bevel=0.026))
    fore.append(add_box("GripperBackPlate", (0.098, 0.042, 0.078), (fx, 0.088, 0.878), "Suit_Dark", bevel=0.018))
    fore.append(add_box("GripperPalmPad", (0.086, 0.030, 0.066), (fx, 0.050, 0.822), "M_Rubber", bevel=0.010))
    fore.append(add_cyl("GripperKnucklePin", 0.018, 0.108, (fx, 0.048, 0.808), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=8, bevel=0.004))
    _face_bolts(fore, f"HandBolts{s}", [(fx - s * 0.036, 0.104, 0.894), (fx + s * 0.036, 0.104, 0.894)], "Y", 0.008, 0.010)
    for k, xo in enumerate((-0.039, -0.013, 0.013, 0.039)):
        fore.append(add_box(f"GripperFingerA{k}", (0.024, 0.032, 0.070), (fx + xo, 0.044, 0.770), "M_Steel_Dark", rot=(-0.22, 0.0, 0.0), bevel=0.008))
        fore.append(add_box(f"GripperFingerB{k}", (0.022, 0.028, 0.062), (fx + xo, 0.072, 0.716), "M_Steel_Light", rot=(-0.55, 0.0, 0.0), bevel=0.007))
        fore.append(add_box(f"GripperPad{k}", (0.020, 0.014, 0.040), (fx + xo, 0.058, 0.728), "M_Rubber", rot=(-0.55, 0.0, 0.0), bevel=0.004))
    fore.append(add_box("GripperThumbA", (0.032, 0.040, 0.062), (fx - s * 0.062, 0.070, 0.852), "M_Steel_Dark", rot=(0.35, 0.0, s * 0.25), bevel=0.009))
    fore.append(add_box("GripperThumbB", (0.026, 0.034, 0.052), (fx - s * 0.076, 0.100, 0.806), "M_Steel_Light", rot=(0.55, 0.0, -s * 0.35), bevel=0.008))
    fore.append(add_box("GripperThumbPad", (0.020, 0.014, 0.034), (fx - s * 0.060, 0.112, 0.816), "M_Rubber", rot=(0.55, 0.0, -s * 0.35), bevel=0.004))
    # --- wear: rust drip, scuffs, moss on pauldron, chips ---
    fore.append(add_streak("GauntletRust", (px + s * 0.060, 0.100, 1.148), 0.11, width=0.040, thick=0.016, mat="M_Rust", seed=4))
    parts.append(add_clump("PauldronMoss", (px + s * 0.112, -0.030, 1.622), (0.080, 0.110, 0.028), "M_Moss_Dark", seed=13 + int(s), blobs=2))
    parts.append(add_box("PauldronScuff", (0.055, 0.012, 0.016), (px + s * 0.100, 0.048, 1.606), "M_Bare", rot=(0.0, 0.3 * s, 0.3), bevel=0.0))
    parts.append(add_clump("ArmChip", (ex + s * 0.060, -0.070, 1.278), (0.040, 0.035, 0.028), "M_Bare", seed=15 + int(s), blobs=2))
    arm_ob = join(parts, f"operator_arm_{tag}", pivot=(px, 0.0, OP_SHOULDER_Z))
    fore_ob = join(fore, f"operator_forearm_{tag}", pivot=(ex, 0.0, OP_ELBOW_Z))
    parent_to(fore_ob, arm_ob)
    return arm_ob, fore_ob


# ---------------------------------------------------------------------------
# backpack: old military field recorder / radio transmitter pack
# ---------------------------------------------------------------------------

def _backpack():
    parts = []
    # main rugged case (olive/gunmetal) + tinted side shells
    parts.append(add_box("PackHull", (0.400, 0.235, 0.470), (0.0, -0.286, 1.375), "M_Gunmetal", bevel=0.038))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"PackShell{s}", (0.052, 0.225, 0.390), (s * 0.214, -0.284, 1.375), "Suit_Base", bevel=0.020))
        parts.append(add_box(f"PackShellRim{s}", (0.026, 0.030, 0.050), (s * 0.224, -0.284, 1.552), "M_Steel_Light", bevel=0.005))
        _face_bolts(parts, f"PackShellBolts{s}", [(s * 0.242, y, z) for y in (-0.345, -0.225) for z in (1.215, 1.535)], "X", 0.010, 0.013)
    # rear recorder face panel (olive drab, riveted)
    parts.append(add_box("RecorderPanel", (0.335, 0.052, 0.415), (0.0, -0.416, 1.375), "M_Olive_Drab", bevel=0.022))
    _face_bolts(parts, "PanelBolts", [(sx * 0.150, -0.444, 1.375 + sz * 0.185) for sx in (-1, 1) for sz in (-1, 1)], "Y", 0.010, 0.013)
    # --- reel-to-reel tape bay (recessed dark window + 2 reels + tape path) ---
    parts.append(add_box("TapeBayRecess", (0.195, 0.018, 0.185), (-0.048, -0.444, 1.440), "M_Black", bevel=0.008))
    parts.append(add_box("TapeBayFrameT", (0.210, 0.020, 0.018), (-0.048, -0.448, 1.540), "M_Steel_Light", bevel=0.004))
    parts.append(add_box("TapeBayFrameB", (0.210, 0.020, 0.018), (-0.048, -0.448, 1.342), "M_Steel_Light", bevel=0.004))
    for sx in (-1.0, 1.0):
        parts.append(add_box(f"TapeBayFrameS{sx}", (0.018, 0.020, 0.185), (-0.048 + sx * 0.104, -0.448, 1.440), "M_Steel_Light", bevel=0.004))
    for x, tag, roll0 in ((-0.092, "L", 0.2), (-0.004, "R", 0.9)):
        parts.append(add_cyl(f"RecReel{tag}", 0.052, 0.020, (x, -0.455, 1.444), "M_Khaki", rot=(PI * 0.5, 0.0, 0.0), segs=16))
        parts.append(add_cyl(f"RecReelFlange{tag}", 0.056, 0.010, (x, -0.468, 1.444), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=16, bevel=0.002))
        parts.append(add_cyl(f"RecReelHub{tag}", 0.018, 0.018, (x, -0.476, 1.444), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=10, bevel=0.004))
    # 3 simple radial spokes per reel (bars rotated in the XZ plane)
    for k, ang in enumerate((0.0, PI / 3.0, 2.0 * PI / 3.0)):
        for x, tag in ((-0.092, "L"), (-0.004, "R")):
            parts.append(add_box(f"ReelSpoke{tag}{k}", (0.008, 0.004, 0.078), (x, -0.4755, 1.444), "M_Black",
                                 rot=(0.0, ang, 0.0), bevel=0.0))
    parts.append(add_box("ReelTapePath", (0.080, 0.008, 0.012), (-0.048, -0.470, 1.392), "M_Khaki", bevel=0.0))
    parts.append(add_box("ReelHeadBlock", (0.046, 0.016, 0.030), (-0.048, -0.464, 1.378), "M_Steel_Light", bevel=0.004))
    # --- right side of rear panel: cartridge slot, meter, vents, lamps, stencils ---
    parts.append(add_box("CartSlotRecess", (0.060, 0.016, 0.040), (0.098, -0.446, 1.522), "M_Black", bevel=0.004))
    parts.append(add_box("CartSlotLip", (0.074, 0.012, 0.012), (0.098, -0.450, 1.548), "M_Steel_Light", bevel=0.002))
    parts.append(add_box("CartEject", (0.042, 0.016, 0.026), (0.098, -0.452, 1.492), "M_Amber", bevel=0.004))
    # small analog signal meter
    parts.append(add_cyl("SignalMeterCase", 0.036, 0.022, (0.092, -0.452, 1.432), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=14, bevel=0.004))
    parts.append(add_cyl("SignalMeterFace", 0.030, 0.010, (0.092, -0.465, 1.432), "M_Sheet", rot=(PI * 0.5, 0.0, 0.0), segs=14))
    parts.append(add_torus("SignalMeterRim", 0.034, 0.006, (0.092, -0.467, 1.432), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=14, minor_segs=4))
    parts.append(add_box("SignalMeterNeedle", (0.006, 0.004, 0.032), (0.098, -0.471, 1.444), "M_RedPaint", rot=(0.0, 0.5, 0.0), bevel=0.0))
    for k in range(3):
        parts.append(add_box(f"PackVent{k}", (0.105, 0.016, 0.014), (0.098, -0.446, 1.380 - k * 0.024), "M_Black", bevel=0.0))
    parts.append(add_sphere("PackLedCyan", 0.012, (0.070, -0.448, 1.592), "E_Cyan", subdiv=1))
    parts.append(add_sphere("PackLedAmber", 0.011, (0.108, -0.448, 1.592), "E_Amber", subdiv=1))
    # hazard band + stencil + faded data arrow along the lower rear panel
    _hazard_band(parts, "PackHazard", 0.0, -0.452, 1.236, width=0.285, n=6, sw=0.028, sh=0.040, mat="M_Amber")
    _stencil_r07(parts, "PackR07", -0.060, -0.452, 1.298, s=0.82)
    _arrow(parts, "PackArrow", 0.098, -0.450, 1.298, s=1.25)
    parts.append(add_box("PackLabelBarA", (0.085, 0.006, 0.010), (-0.035, -0.448, 1.318), "M_White", bevel=0.0))
    parts.append(add_box("PackLabelBarB", (0.060, 0.006, 0.009), (-0.048, -0.448, 1.300), "M_White", bevel=0.0))
    # --- top lid, carry handle, whip antenna + stub antenna -----------------
    parts.append(add_box("PackLid", (0.380, 0.220, 0.052), (0.0, -0.286, 1.630), "M_Gunmetal_Light", bevel=0.016))
    for x in (-0.110, 0.110):
        parts.append(add_box(f"PackHandlePost{x}", (0.030, 0.036, 0.045), (x, -0.330, 1.672), "M_Steel_Dark", bevel=0.006))
    parts.append(add_cyl("PackHandle", 0.016, 0.280, (0.0, -0.330, 1.696), "M_Rubber", rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.005))
    parts.append(add_cyl("AntennaBase", 0.030, 0.085, (0.148, -0.320, 1.690), "M_Steel_Light", segs=10, bevel=0.008))
    parts.append(add_torus("AntennaSpringA", 0.020, 0.007, (0.148, -0.320, 1.735), "M_Rubber", major_segs=12, minor_segs=4))
    parts.append(add_torus("AntennaSpringB", 0.018, 0.006, (0.148, -0.320, 1.757), "M_Rubber", major_segs=12, minor_segs=4))
    parts.append(add_tube("RecorderAntenna", [(0.148, -0.320, 1.740), (0.156, -0.335, 1.840), (0.166, -0.345, 1.940), (0.172, -0.350, 1.998)],
                          [0.011, 0.008, 0.006, 0.004], "M_Steel_Light", sides=6, samples=3))
    parts.append(add_sphere("AntennaTip", 0.018, (0.172, -0.350, 2.005), "E_Amber", subdiv=1))
    parts.append(add_cyl("StubAntennaBase", 0.018, 0.050, (-0.148, -0.320, 1.675), "M_Steel_Light", segs=8))
    parts.append(add_cyl("StubAntenna", 0.008, 0.190, (-0.148, -0.320, 1.785), "M_Steel_Light", segs=6))
    parts.append(add_sphere("StubTipl", 0.012, (-0.148, -0.320, 1.884), "E_Amber", subdiv=1))
    # --- side canisters (power / tape storage), brackets, coast-loop hose ---
    for s in (-1.0, 1.0):
        parts.append(add_cyl(f"Canister{s}", 0.050, 0.310, (s * 0.262, -0.286, 1.360), "M_Steel_Light", segs=12, bevel=0.010))
        parts.append(add_cyl(f"CanisterBand{s}", 0.054, 0.032, (s * 0.262, -0.286, 1.430), "M_Amber", segs=12))
        parts.append(add_cyl(f"CanisterCap{s}", 0.042, 0.030, (s * 0.262, -0.286, 1.528), "M_Steel_Dark", segs=10, bevel=0.006))
        parts.append(add_cyl(f"CanisterFoot{s}", 0.042, 0.030, (s * 0.262, -0.286, 1.195), "M_Steel_Dark", segs=10, bevel=0.006))
        for z in (1.245, 1.475):
            parts.append(add_box(f"CanisterBracket{s}_{z}", (0.055, 0.120, 0.036), (s * 0.226, -0.286, z), "M_Steel_Dark", bevel=0.008))
    _cable(parts, "PackHoseL", [(-0.165, -0.360, 1.585), (-0.255, -0.390, 1.545), (-0.275, -0.400, 1.450), (-0.205, -0.370, 1.385)], 0.022, "M_Rubber", sides=8, samples=4)
    _cable(parts, "PackHoseR", [(0.165, -0.360, 1.560), (0.236, -0.380, 1.510), (0.248, -0.390, 1.420), (0.196, -0.360, 1.340)], 0.016, "M_Rubber", sides=7, samples=3)
    # webbing shoulder straps + buckles from pack top over the collar toward the chest
    for s in (-1.0, 1.0):
        _cable(parts, f"PackStrap{s}", [(s * 0.150, -0.170, 1.600), (s * 0.176, -0.040, 1.592), (s * 0.184, 0.085, 1.540), (s * 0.160, 0.168, 1.455), (s * 0.150, 0.180, 1.360)],
               0.015, "M_Khaki", sides=8, samples=4)
        parts.append(add_box(f"StrapBuckle{s}", (0.036, 0.022, 0.040), (s * 0.172, 0.150, 1.485), "M_Steel_Light", rot=(0.35, 0.0, s * 0.15), bevel=0.005))
    # bolted brackets to the torso backplate
    for s in (-1.0, 1.0):
        parts.append(add_box(f"PackBracketTop{s}", (0.060, 0.060, 0.070), (s * 0.130, -0.180, 1.460), "M_Steel_Light", bevel=0.010))
        parts.append(add_box(f"PackBracketLow{s}", (0.060, 0.060, 0.060), (s * 0.130, -0.180, 1.300), "M_Steel_Dark", bevel=0.010))
    # --- bunker wear: moss/lichen on lid, rust streaks down rear panel, tape, mud/scuffs ---
    parts.append(add_clump("PackMoss", (-0.110, -0.260, 1.664), (0.150, 0.150, 0.036), "M_Moss_Dark", seed=31, blobs=4))
    parts.append(add_clump("PackLichen", (0.080, -0.220, 1.662), (0.110, 0.090, 0.028), "M_Lichen", seed=33, blobs=2))
    parts.append(add_streak("PackRustA", (0.148, -0.444, 1.560), 0.18, width=0.050, thick=0.016, mat="M_Rust", seed=6))
    parts.append(add_streak("PackRustB", (-0.160, -0.444, 1.330), 0.12, width=0.036, thick=0.016, mat="M_Rust_Dark", seed=7))
    parts.append(add_streak("PackRustC", (0.020, -0.444, 1.205), 0.09, width=0.045, thick=0.014, mat="M_Rust", seed=8))
    parts.append(add_box("PackTapePatch", (0.120, 0.016, 0.042), (0.118, -0.448, 1.560), "M_Khaki", rot=(0.0, 0.18, 0.0), bevel=0.005))
    parts.append(add_clump("PackChip", (0.212, -0.305, 1.560), (0.050, 0.080, 0.028), "M_Bare", seed=34, blobs=2))
    return join(parts, "operator_backpack", pivot=(0.0, -0.15, 1.33))


# ---------------------------------------------------------------------------
# chest lamp: recessed circular caged headlamp seated flush in the chest armour
# ---------------------------------------------------------------------------

def _chest_lamp():
    """Recessed circular caged chest headlamp (node `operator_chest_lamp`).

    Pivot (Godot): (0.0, 1.37, -0.19) = Blender (0.0, 0.19, 1.37) on the chest armour plane.
    Lens front centre: local Godot (0.0, 0.0, -0.035) -> rest-pose root space (0.0, 1.37, -0.225),
    facing -Z (Blender +Y). Whole assembly protrudes only ~4 cm in front of the chest plate
    (chest plate front Godot z ~ -0.196; guard ring front ~ -0.238).
    """
    parts = []
    lz = 1.37
    # cast reinforcement ring + socket cup seated on the chest armour
    parts.append(add_cyl("LampCup", 0.062, 0.034, (0.0, 0.198, lz), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=18))
    parts.append(add_torus("LampReinforceRing", 0.084, 0.014, (0.0, 0.194, lz), "M_Gunmetal", rot=(PI * 0.5, 0.0, 0.0), major_segs=22, minor_segs=5))
    parts.append(add_torus("LampGasket", 0.067, 0.010, (0.0, 0.203, lz), "M_Rubber", rot=(PI * 0.5, 0.0, 0.0), major_segs=20, minor_segs=4))
    parts.append(add_torus("LampCollar", 0.076, 0.012, (0.0, 0.204, lz), "M_Gunmetal_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=22, minor_segs=5))
    # 6 hex bolts around the collar
    for k in range(6):
        a = k * PI / 3.0 + PI / 6.0
        parts.append(add_cyl(f"LampBolt{k}", 0.010, 0.016, (math.cos(a) * 0.086, 0.202, lz + math.sin(a) * 0.086), "M_Bare",
                             rot=(PI * 0.5, 0.0, 0.0), segs=6))
    # lens + reflector ring + warm emitter dot
    parts.append(add_cyl("LampLens", 0.055, 0.016, (0.0, 0.217, lz), "LampLens", rot=(PI * 0.5, 0.0, 0.0), segs=18))
    parts.append(add_torus("LampLensRing", 0.046, 0.006, (0.0, 0.226, lz), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=18, minor_segs=4))
    parts.append(add_sphere("LampEmitter", 0.022, (0.0, 0.225, lz), "E_Warm", scale=(1.0, 0.35, 1.0), subdiv=2))
    # protective cross cage + outer guard ring (front at y = 0.236 -> 4.0 cm proud of chest plate z=-0.196)
    parts.append(add_torus("LampGuardRing", 0.060, 0.007, (0.0, 0.228, lz), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=16, minor_segs=4))
    parts.append(add_box("LampGuardV", (0.013, 0.013, 0.128), (0.0, 0.229, lz), "M_Steel_Light", bevel=0.003))
    parts.append(add_box("LampGuardH", (0.128, 0.013, 0.013), (0.0, 0.229, lz), "M_Steel_Light", bevel=0.003))
    parts.append(add_cyl("LampGuardHub", 0.018, 0.012, (0.0, 0.230, lz), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=10, bevel=0.0))
    # painted hazard tabs + status LED + cable + strain relief
    for sx in (-1.0, 1.0):
        parts.append(add_box(f"LampHazardTab{sx}", (0.022, 0.012, 0.044), (sx * 0.088, 0.204, lz + 0.010), "M_Amber", rot=(0.0, 0.0, sx * 0.25), bevel=0.0))
    parts.append(add_sphere("LampLed", 0.010, (0.066, 0.213, lz + 0.062), "E_Cyan", subdiv=1))
    parts.append(add_cyl("LampLedCollar", 0.015, 0.012, (0.066, 0.206, lz + 0.062), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=8))
    parts.append(add_cyl("LampStrainRelief", 0.018, 0.036, (0.040, 0.194, lz - 0.076), "M_Steel_Light", rot=(0.30, 0.0, -0.30), segs=8, bevel=0.004))
    _cable(parts, "LampCable", [(0.036, 0.192, lz - 0.088), (0.066, 0.196, lz - 0.115), (0.086, 0.176, 1.255), (0.080, 0.140, 1.205), (0.066, 0.120, 1.180)], 0.011, "M_Rubber", sides=7)
    # wear: rust bloom under the collar, bare-metal scuff on the guard ring
    parts.append(add_clump("LampRust", (0.034, 0.206, lz - 0.074), (0.070, 0.030, 0.028), "M_Rust", seed=41, blobs=3))
    parts.append(add_box("LampScuff", (0.046, 0.010, 0.012), (-0.030, 0.234, lz + 0.060), "M_Bare", rot=(0.0, 0.2, 0.0), bevel=0.0))
    return join(parts, "operator_chest_lamp", pivot=CHEST_LAMP_PIVOT)


def build():
    reset("operator_body", meta={
        "category": "character",
        "description": "Old autonomous recon robot (PlayerAvatar / Mimic): chipped olive-drab / gunmetal "
                       "painted steel armour plates (runtime-tintable Suit_Base primary, Suit_Dark secondary) "
                       "over an exposed mechanical endoskeleton (servo joints, ribbed rubber bellows, "
                       "hydraulic pistons, cables, gripper hands, treaded boots). 13 named part nodes. "
                       "Old sensor-head with dark face glass and four optic variants (VisorGlow / "
                       "VisorGlow_A / VisorGlow_B). Prominent old military field-recorder/radio "
                       "transmitter backpack (reels, meter, cartridge slot, whip antenna, stencils). "
                       "Recessed circular caged chest headlamp node operator_chest_lamp.",
        "height_m": 1.90,
        "notes": "Root origin between feet. Story: autonomous recon robots sent into the derelict lab/bunker "
                 "to gather and transmit data before failing. Part pivots unchanged: hips, shoulders, neck, "
                 "visor socket, pack mount, chest lamp mount (Godot 0.0, 1.37, -0.19). Articulated child "
                 "bones (Phase A): operator_shin_l/r under operator_leg_l/r at knee pivots (-/+0.115, 0.500, "
                 "-0.012) Godot (knee servo/armour + shin + boot); operator_forearm_l/r under operator_arm_l/r "
                 "at elbow pivots (-/+0.393, 1.218, 0.0) Godot (forearm + wrist instrument + gripper hand). "
                 "operator_leg_l/r stays the hip-pivoted thigh mesh (legacy name) and operator_arm_l/r the "
                 "shoulder-pivoted upper-arm mesh (legacy name), both still direct root children. Chest lamp "
                 "lens front centre local (Godot) (0.0, 0.0, -0.035) -> rest-pose root space (0.0, 1.37, "
                 "-0.225), facing -Z; caged assembly protrudes ~4 cm in front of the chest plate (z ~ -0.196). "
                 "Facing -Z in Godot. Antenna tip reaches Godot y ~ 2.02.",
    })
    # legs: operator_leg_l/r (hip pivot, thigh) with child operator_shin_l/r (knee pivot, shin + boot)
    _leg(-1.0)
    _leg(1.0)
    _pelvis()
    _torso()
    _helmet()
    _backpack()
    _arm(-1.0)
    _arm(1.0)
    _visor_standard()
    _visor_split()
    _visor_halo()
    _visor_veteran()
    _chest_lamp()
    stats = finish_asset(export=True)
    return {"operator_body": stats}


def parts_for_manifest():
    """Static documentation of the node list / pivots (Godot coords)."""
    return {
        "operator_torso": {"pivot_godot": (0.0, 1.06, 0.0), "parent": "root"},
        "operator_pelvis": {"pivot_godot": (0.0, 0.95, 0.0)},
        "operator_leg_l": {"pivot_godot": (-0.115, 0.93, 0.0)},
        "operator_leg_r": {"pivot_godot": (0.115, 0.93, 0.0)},
        "operator_arm_l": {"pivot_godot": (-0.315, 1.505, 0.0)},
        "operator_arm_r": {"pivot_godot": (0.315, 1.505, 0.0)},
        "operator_helmet": {"pivot_godot": (0.0, 1.60, 0.0)},
        "operator_backpack": {"pivot_godot": (0.0, 1.33, 0.15)},
        "operator_visor_standard": {"pivot_godot": (0.0, 1.683, -0.152)},
        "operator_visor_split": {"pivot_godot": (0.0, 1.683, -0.152)},
        "operator_visor_halo": {"pivot_godot": (0.0, 1.683, -0.152)},
        "operator_visor_veteran": {"pivot_godot": (0.0, 1.683, -0.152)},
        "operator_chest_lamp": {"pivot_godot": (0.0, 1.37, -0.19)},
        "chest_lamp_lens_local_godot": CHEST_LAMP_LENS_LOCAL_GODOT,
        "chest_lamp_lens_rest_world_godot": CHEST_LAMP_LENS_REST_GODOT,
    }
