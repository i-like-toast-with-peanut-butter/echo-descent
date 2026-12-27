"""Operator (PlayerAvatar / Mimic) hero character + visor variants + shoulder lamp.

One combined GLB `operator_body.glb` with separately named top-level nodes:
  operator_torso, operator_pelvis, operator_leg_l, operator_leg_r,
  operator_arm_l, operator_arm_r, operator_helmet, operator_backpack,
  operator_visor_standard, operator_visor_split, operator_visor_halo,
  operator_visor_veteran, operator_chest_lamp

Tintable materials: Suit_Base (primary), Suit_Dark (secondary).
Emissive visor materials: VisorGlow (standard/halo/veteran), VisorGlow_A (split left/amber),
VisorGlow_B (split right/cyan). Lamp lens: LampLens.
Blender coords: +Y front, +X right, +Z up. Godot: -Z front, +X right, +Y up.
"""
import math

from lib_art import (PI, add_box, add_clump, add_cyl, add_prism, add_sphere, add_streak,
                     add_torus, add_tube, finish_asset, join, reset, set_pivot)

HIP_Z = 0.93
SHOULDER_Z = 1.505
TORSO_Z = 1.06
HELMET_PIVOT = (0.0, 0.0, 1.60)
VISOR_PIVOT = (0.0, 0.152, 1.683)


def _leg(side):
    s = side
    tag = "l" if s < 0 else "r"
    x0 = 0.115 * s
    parts = []
    # Hip joint
    parts.append(add_sphere("HipJoint", 0.088, (x0, 0.0, 0.925), "M_Rubber", subdiv=2))
    # Thigh (suit-dark undersuit)
    parts.append(add_cyl("Thigh", 0.093, 0.40, (x0, 0.005, 0.715), "Suit_Dark",
                         segs=12, radius_top=0.078, scale=(1.0, 1.06, 1.0)))
    # Thigh armor plate (tintable primary)
    parts.append(add_box("ThighPlate", (0.145, 0.055, 0.30), (x0 + s * 0.018, 0.083, 0.735),
                         "Suit_Base", rot=(-0.04, 0.0, s * 0.08), bevel=0.022))
    # Thigh strap + outer utility pouch
    parts.append(add_cyl("ThighStrap", 0.10, 0.035, (x0, 0.005, 0.635), "M_Rubber",
                         segs=12, scale=(1.0, 1.07, 1.0)))
    parts.append(add_box("ThighPouch", (0.055, 0.095, 0.12), (x0 + s * 0.108, 0.035, 0.665),
                         "M_Steel_Dark", bevel=0.016))
    parts.append(add_box("ThighPouchTab", (0.03, 0.03, 0.035), (x0 + s * 0.136, 0.05, 0.70),
                         "M_Amber", bevel=0.006))
    # Knee joint + armored knee pad
    parts.append(add_sphere("KneeJoint", 0.072, (x0, 0.012, 0.50), "M_Rubber", subdiv=2))
    parts.append(add_box("KneePad", (0.155, 0.095, 0.17), (x0, 0.078, 0.50), "M_Steel_Dark",
                         rot=(-0.16, 0.0, 0.0), bevel=0.032))
    parts.append(add_box("KneePlate", (0.105, 0.03, 0.085), (x0, 0.128, 0.515), "M_Steel_Light",
                         rot=(-0.16, 0.0, 0.0), bevel=0.012))
    parts.append(add_box("KneeStripe", (0.07, 0.018, 0.022), (x0, 0.140, 0.468), "M_Amber",
                         rot=(-0.16, 0.0, 0.0), bevel=0.004))
    # Shin (undersuit) + greave armor
    parts.append(add_cyl("Shin", 0.080, 0.37, (x0, -0.004, 0.305), "Suit_Dark",
                         segs=12, radius_top=0.064, scale=(1.0, 1.05, 1.0)))
    parts.append(add_box("Greave", (0.13, 0.065, 0.30), (x0, 0.068, 0.315), "Suit_Base",
                         rot=(0.035, 0.0, 0.0), bevel=0.026))
    parts.append(add_box("GreaveBand", (0.115, 0.022, 0.032), (x0, 0.102, 0.395), "M_Amber",
                         rot=(0.035, 0.0, 0.0), bevel=0.006))
    # Calf piston (steel rod + housing)
    parts.append(add_cyl("CalfPiston", 0.021, 0.27, (x0, -0.085, 0.32), "M_Steel_Light", segs=8))
    parts.append(add_cyl("CalfHousing", 0.032, 0.12, (x0, -0.085, 0.245), "M_Steel_Dark", segs=8))
    # Ankle
    parts.append(add_cyl("AnkleRing", 0.078, 0.065, (x0, 0.0, 0.115), "M_Rubber", segs=12))
    # Boot: sole, upper, toe cap, heel guard, straps
    parts.append(add_box("BootSole", (0.20, 0.33, 0.05), (x0, 0.05, 0.025), "M_Rubber", bevel=0.014))
    parts.append(add_box("BootUpper", (0.185, 0.285, 0.125), (x0, 0.04, 0.098), "M_Steel_Dark",
                         bevel=0.035))
    parts.append(add_box("BootToe", (0.175, 0.105, 0.085), (x0, 0.165, 0.088), "M_Steel_Light",
                         bevel=0.03))
    parts.append(add_box("BootHeel", (0.16, 0.06, 0.075), (x0, -0.085, 0.085), "M_Steel_Dark",
                         bevel=0.02))
    parts.append(add_box("BootStrapA", (0.19, 0.03, 0.028), (x0, 0.06, 0.16), "M_Amber", bevel=0.006))
    parts.append(add_box("BootStrapB", (0.19, 0.03, 0.028), (x0, -0.02, 0.155), "M_Rubber", bevel=0.006))
    # --- bunker wear: mud/moss caked on the boot, rust streaks, khaki cloth wrap, paint scratches ---
    parts.append(add_clump("BootMud", (x0 + s * 0.03, 0.115, 0.148), (0.15, 0.16, 0.06), "M_Rust_Dark", seed=3 + int(s), blobs=3))
    parts.append(add_clump("BootMoss", (x0 - s * 0.055, 0.015, 0.125), (0.085, 0.12, 0.045), "M_Moss_Dark", seed=7 + int(s), blobs=2))
    parts.append(add_streak("GreaveRust", (x0 + s * 0.03, 0.105, 0.455), 0.16, width=0.045, thick=0.022, mat="M_Rust", seed=2))
    parts.append(add_streak("GreaveRustB", (x0 - s * 0.035, 0.102, 0.405), 0.10, width=0.03, thick=0.018, mat="M_Rust_Dark", seed=5))
    parts.append(add_box("ThighClothWrap", (0.125, 0.03, 0.075), (x0, 0.107, 0.605), "M_Khaki", rot=(-0.02, 0.0, s * 0.06), bevel=0.012))
    parts.append(add_box("KneeScratch", (0.06, 0.012, 0.018), (x0 + s * 0.02, 0.147, 0.505), "M_Bare", rot=(-0.16, 0.0, s * 0.3), bevel=0.004))
    return join(parts, f"operator_leg_{tag}", pivot=(x0, 0.0, HIP_Z))


def _pelvis():
    parts = []
    parts.append(add_box("HipBlock", (0.33, 0.25, 0.19), (0.0, 0.0, 0.955), "Suit_Dark", bevel=0.055))
    parts.append(add_box("HipPlateFront", (0.20, 0.055, 0.16), (0.0, 0.118, 0.935), "Suit_Base",
                         rot=(-0.12, 0.0, 0.0), bevel=0.028))
    parts.append(add_box("HipPlateRear", (0.27, 0.055, 0.15), (0.0, -0.113, 0.955), "M_Steel_Dark",
                         bevel=0.024))
    # Belt + buckle
    parts.append(add_box("Belt", (0.39, 0.295, 0.075), (0.0, 0.0, 1.045), "M_Steel_Dark",
                         bevel=0.02))
    parts.append(add_box("Buckle", (0.095, 0.04, 0.065), (0.0, 0.152, 1.045), "M_Steel_Light",
                         bevel=0.014))
    parts.append(add_box("BuckleStripe", (0.045, 0.016, 0.028), (0.0, 0.172, 1.045), "M_Amber",
                         bevel=0.005))
    # Side pouches + canister
    for s in (-1.0, 1.0):
        parts.append(add_box(f"HipPouch{s}", (0.065, 0.115, 0.125), (s * 0.228, 0.025, 0.985),
                             "M_Steel_Dark", bevel=0.018))
        parts.append(add_box(f"HipPouchFlap{s}", (0.07, 0.12, 0.035), (s * 0.228, 0.025, 1.02),
                             "M_Rubber", bevel=0.01))
    parts.append(add_cyl("Canister", 0.042, 0.17, (0.245, -0.06, 0.94), "M_Steel", segs=10, bevel=0.008))
    parts.append(add_cyl("CanisterBand", 0.046, 0.035, (0.245, -0.06, 0.97), "M_Amber", segs=10))
    parts.append(add_cyl("CanisterCap", 0.036, 0.03, (0.245, -0.06, 1.02), "M_Steel_Dark", segs=10))
    # --- bunker wear: torn wool rag hanging off the belt, rust, pouch grime ---
    parts.append(add_prism("BeltRag", [(-0.07, 0.0), (0.07, 0.0), (0.055, -0.22), (0.02, -0.18), (-0.015, -0.25), (-0.06, -0.20)],
                           0.022, (-0.16, 0.142, 1.015), "M_Blanket", axis="Y", bevel=0.006))
    parts.append(add_streak("BeltRust", (0.13, 0.152, 1.075), 0.07, width=0.05, thick=0.02, mat="M_Rust", seed=2))
    parts.append(add_streak("BuckleRust", (-0.035, 0.172, 1.06), 0.05, width=0.028, thick=0.014, mat="M_Rust_Dark", seed=4))
    parts.append(add_clump("PouchGrime", (0.228, 0.03, 1.035), (0.08, 0.12, 0.035), "M_Moss_Dark", seed=11, blobs=2))
    parts.append(add_cyl("CanisterRustBand", 0.0445, 0.03, (0.245, -0.06, 0.905), "M_Rust", segs=10))
    return join(parts, "operator_pelvis", pivot=(0.0, 0.0, 0.95))


def _torso():
    parts = []
    # Waist seal + ribbed abdomen
    parts.append(add_cyl("WaistSeal", 0.195, 0.07, (0.0, 0.0, 1.09), "M_Rubber", segs=14,
                         scale=(1.0, 0.74, 1.0)))
    for i, z in enumerate((1.135, 1.19, 1.245)):
        parts.append(add_box(f"AbdomenRib{i}", (0.33 + i * 0.012, 0.235 + i * 0.008, 0.052),
                             (0.0, 0.0, z), "Suit_Dark" if i % 2 == 0 else "M_Rubber", bevel=0.022))
    # Main chest shell
    parts.append(add_box("ChestShell", (0.44, 0.30, 0.35), (0.0, 0.005, 1.375), "Suit_Base",
                         bevel=0.075, segs=2))
    # Side rib armor pads
    for s in (-1.0, 1.0):
        parts.append(add_box(f"SidePad{s}", (0.06, 0.24, 0.19), (s * 0.222, 0.005, 1.375),
                             "M_Steel_Dark", bevel=0.028))
        parts.append(add_box(f"SidePadStripe{s}", (0.02, 0.15, 0.028), (s * 0.252, 0.005, 1.46),
                             "M_Teal_Paint", bevel=0.005))
    # Front chest armor plate + status LEDs (chest centre is kept clear for operator_chest_lamp)
    parts.append(add_box("ChestPlate", (0.31, 0.06, 0.225), (0.0, 0.152, 1.40), "M_Steel_Dark",
                         bevel=0.03))
    parts.append(add_box("ChestPlateLower", (0.20, 0.03, 0.035), (0.0, 0.184, 1.52), "M_Steel_Light", bevel=0.01))
    parts.append(add_sphere("ChestLedCyan", 0.016, (0.085, 0.186, 1.468), "E_Cyan", subdiv=1))
    parts.append(add_sphere("ChestLedAmber", 0.014, (-0.085, 0.186, 1.468), "E_Amber", subdiv=1))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"ChestHazardMark{s}", (0.04, 0.02, 0.03), (s * 0.125, 0.186, 1.485),
                             "M_Amber", rot=(0.0, s * 0.5, 0.0), bevel=0.005))
    # Chest harness band + side pouches (shifted outward to leave the lamp mount clear)
    parts.append(add_box("Harness", (0.452, 0.318, 0.05), (0.0, 0.005, 1.275), "M_Rubber", bevel=0.018))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"HarnessPouch{s}", (0.09, 0.065, 0.10), (s * 0.127, 0.168, 1.30),
                             "M_Steel_Dark", bevel=0.02))
        parts.append(add_box(f"HarnessFlap{s}", (0.092, 0.03, 0.035), (s * 0.127, 0.195, 1.335),
                             "M_Rubber", bevel=0.01))
        parts.append(add_box(f"HarnessTab{s}", (0.03, 0.02, 0.04), (s * 0.127, 0.204, 1.30),
                             "M_Amber", bevel=0.006))
    # Shoulder yokes + collar
    for s in (-1.0, 1.0):
        parts.append(add_box(f"Yoke{s}", (0.14, 0.25, 0.095), (s * 0.19, 0.0, 1.548), "M_Steel_Dark",
                             rot=(0.0, s * 0.22, 0.0), bevel=0.035))
        parts.append(add_sphere(f"ShoulderSocket{s}", 0.088, (s * 0.296, 0.0, 1.505), "M_Rubber", subdiv=2))
    parts.append(add_torus("CollarRing", 0.155, 0.034, (0.0, 0.0, 1.578), "M_Steel_Dark",
                           major_segs=20, minor_segs=6))
    parts.append(add_cyl("CollarInner", 0.118, 0.085, (0.0, 0.0, 1.592), "M_Rubber", segs=14))
    # Back plate (backpack mount)
    parts.append(add_box("BackPlate", (0.34, 0.055, 0.30), (0.0, -0.148, 1.38), "M_Steel_Dark",
                         bevel=0.03))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"BackMount{s}", (0.05, 0.05, 0.09), (s * 0.13, -0.175, 1.46),
                             "M_Steel_Light", bevel=0.012))
    # Breathing hose from collar to upper-left chest (clear of the centre lamp mount)
    parts.append(add_tube("BreathHose", [(-0.125, 0.07, 1.565), (-0.185, 0.12, 1.52),
                                         (-0.175, 0.16, 1.47), (-0.115, 0.185, 1.43)],
                          0.023, "M_Rubber", sides=8, samples=4))
    parts.append(add_cyl("HosePortTop", 0.032, 0.03, (-0.135, 0.085, 1.565), "M_Steel_Light", segs=10))
    parts.append(add_cyl("HosePortChest", 0.032, 0.03, (-0.112, 0.182, 1.43), "M_Steel_Light",
                         rot=(-PI * 0.5, 0.0, 0.0), segs=10))
    # --- bunker wear: rust drips on the chest plate, moss on left yoke, tape patch, scratches ---
    parts.append(add_streak("ChestRustA", (0.135, 0.190, 1.50), 0.13, width=0.05, thick=0.024, mat="M_Rust", seed=1))
    parts.append(add_streak("ChestRustB", (-0.12, 0.188, 1.325), 0.085, width=0.04, thick=0.018, mat="M_Rust_Dark", seed=6))
    parts.append(add_box("ChestScratch", (0.07, 0.012, 0.018), (0.128, 0.188, 1.37), "M_Bare", rot=(0.0, 0.5, 0.0), bevel=0.004))
    parts.append(add_box("ChestTape", (0.14, 0.016, 0.045), (0.148, 0.176, 1.30), "M_Khaki", rot=(0.0, 0.3, 0.0), bevel=0.005))
    parts.append(add_clump("ShoulderMoss", (-0.235, 0.02, 1.592), (0.10, 0.15, 0.035), "M_Moss_Dark", seed=21, blobs=3))
    parts.append(add_box("AbdomenGrime", (0.29, 0.03, 0.045), (0.0, 0.131, 1.135), "M_Rust_Dark", bevel=0.012))
    return join(parts, "operator_torso", pivot=(0.0, 0.0, TORSO_Z))


def _helmet():
    parts = []
    # Neck + seal ring
    parts.append(add_cyl("Neck", 0.088, 0.11, (0.0, 0.0, 1.635), "M_Rubber", segs=14))
    parts.append(add_torus("NeckRing", 0.105, 0.024, (0.0, 0.0, 1.662), "M_Steel_Light",
                           major_segs=18, minor_segs=6))
    # Shell (tintable)
    parts.append(add_sphere("HelmetShell", 0.168, (0.0, 0.0, 1.682), "Suit_Base",
                            scale=(1.0, 1.05, 1.0), subdiv=3))
    # Chin / jaw guard
    parts.append(add_box("JawGuard", (0.225, 0.15, 0.10), (0.0, 0.10, 1.603), "M_Steel_Dark",
                         bevel=0.04))
    parts.append(add_box("JawVent", (0.11, 0.03, 0.035), (0.0, 0.172, 1.598), "M_Rubber", bevel=0.01))
    for i in range(3):
        parts.append(add_box(f"JawVentSlat{i}", (0.085, 0.012, 0.008), (0.0, 0.189, 1.589 + i * 0.011),
                             "M_Steel_Light", bevel=0.002))
    # Dark visor recess backing
    parts.append(add_box("VisorRecess", (0.305, 0.05, 0.15), (0.0, 0.128, 1.683), "M_Black",
                         bevel=0.02))
    # Brow ridge over visor
    parts.append(add_box("HelmetBrow", (0.31, 0.13, 0.058), (0.0, 0.122, 1.772), "M_Steel_Dark",
                         rot=(0.24, 0.0, 0.0), bevel=0.024))
    parts.append(add_box("BrowStripe", (0.20, 0.02, 0.022), (0.0, 0.182, 1.782), "M_Amber",
                         rot=(0.24, 0.0, 0.0), bevel=0.005))
    # Cheek guards
    for s in (-1.0, 1.0):
        parts.append(add_box(f"CheekGuard{s}", (0.05, 0.11, 0.13), (s * 0.148, 0.085, 1.66),
                             "M_Steel_Dark", rot=(0.0, s * -0.12, 0.0), bevel=0.022))
    # Side ear pods
    for s in (-1.0, 1.0):
        parts.append(add_cyl(f"EarPod{s}", 0.064, 0.06, (s * 0.168, 0.0, 1.672), "M_Steel_Dark",
                             rot=(0.0, PI * 0.5, 0.0), segs=12, bevel=0.012))
        parts.append(add_cyl(f"EarPodCap{s}", 0.042, 0.03, (s * 0.202, 0.0, 1.672), "M_Steel_Light",
                             rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.008))
        parts.append(add_sphere(f"EarPodLed{s}", 0.012, (s * 0.219, 0.015, 1.69), "E_Cyan", subdiv=1))
    # Top ridge fin + amber marker
    parts.append(add_box("TopFin", (0.058, 0.31, 0.075), (0.0, -0.005, 1.845), "M_Steel_Dark",
                         bevel=0.02))
    parts.append(add_box("TopFinStripe", (0.036, 0.14, 0.016), (0.0, 0.03, 1.884), "M_Amber",
                         bevel=0.004))
    # Rear breather box + vent stubs
    parts.append(add_box("RearBreather", (0.165, 0.095, 0.15), (0.0, -0.152, 1.67), "M_Steel_Dark",
                         bevel=0.03))
    for s in (-1.0, 1.0):
        parts.append(add_cyl(f"BreatherStub{s}", 0.03, 0.06, (s * 0.05, -0.205, 1.655),
                             "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), segs=8))
    parts.append(add_box("RearBreatherVent", (0.09, 0.02, 0.03), (0.0, -0.205, 1.715), "M_Rubber",
                         bevel=0.006))
    # --- bunker wear: rust drips under the brow, lichen on the crown, jaw rust, paint scuff ---
    parts.append(add_streak("BrowRust", (-0.10, 0.186, 1.805), 0.085, width=0.042, thick=0.018, mat="M_Rust", seed=3))
    parts.append(add_clump("HelmetLichen", (-0.07, -0.075, 1.832), (0.095, 0.10, 0.028), "M_Lichen", seed=9, blobs=3))
    parts.append(add_box("JawRust", (0.08, 0.02, 0.03), (0.085, 0.178, 1.60), "M_Rust_Dark", bevel=0.008))
    parts.append(add_box("ShellScuff", (0.06, 0.02, 0.018), (0.108, 0.112, 1.762), "M_Rust", rot=(0.4, 0.4, 0.5), bevel=0.005))
    return join(parts, "operator_helmet", pivot=HELMET_PIVOT)


def _visor_standard():
    parts = []
    y = 0.159
    z = 1.683
    parts.append(add_sphere("VisorPane", 0.06, (0.0, y, z), "VisorGlow",
                            scale=(2.02, 0.72, 0.86), subdiv=2, ico=True))
    # Frame bars
    parts.append(add_box("FrameTop", (0.285, 0.055, 0.032), (0.0, 0.151, z + 0.070), "M_Steel_Dark", bevel=0.012))
    parts.append(add_box("FrameBottom", (0.27, 0.055, 0.03), (0.0, 0.151, z - 0.068), "M_Steel_Dark", bevel=0.012))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"FrameSide{s}", (0.034, 0.06, 0.135), (s * 0.136, 0.150, z), "M_Steel_Dark", bevel=0.012))
    parts.append(add_box("FrameBrowAccent", (0.20, 0.03, 0.012), (0.0, 0.168, z + 0.083), "M_Steel_Light", bevel=0.004))
    for s in (-1.0, 1.0):
        parts.append(add_sphere(f"FrameBolt{s}", 0.011, (s * 0.136, 0.18, z + 0.058), "M_Steel_Light", subdiv=1))
    return join(parts, "operator_visor_standard", pivot=VISOR_PIVOT)


def _visor_split():
    parts = []
    z = 1.683
    parts.append(add_sphere("VisorHalfA", 0.06, (-0.066, 0.160, z), "VisorGlow_A",
                            scale=(1.02, 0.72, 0.90), subdiv=2))
    parts.append(add_sphere("VisorHalfB", 0.06, (0.066, 0.160, z), "VisorGlow_B",
                            scale=(1.02, 0.72, 0.90), subdiv=2))
    parts.append(add_box("SplitSeam", (0.024, 0.062, 0.135), (0.0, 0.153, z), "M_Steel_Dark", bevel=0.008))
    # Heavier angular brow + jaw rails
    parts.append(add_box("SplitBrow", (0.30, 0.062, 0.04), (0.0, 0.148, z + 0.074), "M_Steel_Dark",
                         rot=(0.12, 0.0, 0.0), bevel=0.014))
    parts.append(add_box("SplitJawRail", (0.27, 0.055, 0.03), (0.0, 0.148, z - 0.072), "M_Steel_Dark", bevel=0.012))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"SplitSide{s}", (0.03, 0.06, 0.125), (s * 0.139, 0.150, z), "M_Steel_Dark",
                             rot=(0.0, 0.0, s * 0.25), bevel=0.01))
    parts.append(add_box("SplitAntennaStub", (0.016, 0.03, 0.10), (0.118, 0.162, z + 0.10), "M_Steel_Light",
                         rot=(0.0, 0.3, 0.0), bevel=0.005))
    return join(parts, "operator_visor_split", pivot=VISOR_PIVOT)


def _visor_halo():
    parts = []
    z = 1.683
    parts.append(add_box("HaloVisorSlit", (0.235, 0.055, 0.052), (0.0, 0.159, z), "VisorGlow",
                         bevel=0.018))
    parts.append(add_box("HaloVisorNode", (0.07, 0.062, 0.07), (0.0, 0.158, z), "M_Steel_Dark", bevel=0.016))
    parts.append(add_sphere("HaloVisorNodeCore", 0.022, (0.0, 0.19, z), "VisorGlow", subdiv=1))
    parts.append(add_box("HaloFrameTop", (0.30, 0.06, 0.034), (0.0, 0.148, z + 0.058), "M_Steel_Dark", bevel=0.012))
    parts.append(add_box("HaloFrameBottom", (0.30, 0.06, 0.034), (0.0, 0.148, z - 0.056), "M_Steel_Dark", bevel=0.012))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"HaloFrameSide{s}", (0.036, 0.06, 0.135), (s * 0.14, 0.148, z), "M_Steel_Dark", bevel=0.012))
        parts.append(add_box(f"HaloFin{s}", (0.022, 0.05, 0.075), (s * 0.172, 0.10, z + 0.065), "M_Steel_Light",
                             rot=(0.0, s * -0.35, 0.0), bevel=0.007))
    # Hovering halo ring above the helmet (tilted forward slightly)
    parts.append(add_torus("HaloRing", 0.205, 0.014, (0.0, 0.0, 1.925), "VisorGlow",
                           rot=(0.10, 0.0, 0.0), major_segs=28, minor_segs=6))
    parts.append(add_torus("HaloRingInner", 0.17, 0.006, (0.0, 0.0, 1.925), "VisorGlow",
                           rot=(0.10, 0.0, 0.0), major_segs=24, minor_segs=5))
    return join(parts, "operator_visor_halo", pivot=VISOR_PIVOT)


def _visor_veteran():
    parts = []
    z = 1.680
    parts.append(add_sphere("VeteranLens", 0.06, (0.0, 0.159, z), "VisorGlow",
                            scale=(2.28, 0.72, 0.78), subdiv=2))
    # Heavy brow armor plate
    parts.append(add_box("VeteranBrow", (0.32, 0.085, 0.07), (0.0, 0.142, z + 0.086), "M_Steel_Dark",
                         rot=(0.22, 0.0, 0.0), bevel=0.022))
    parts.append(add_box("VeteranBrowLip", (0.30, 0.03, 0.026), (0.0, 0.184, z + 0.058), "M_Steel_Light",
                         rot=(0.22, 0.0, 0.0), bevel=0.008))
    parts.append(add_box("VeteranJawPlate", (0.25, 0.06, 0.06), (0.0, 0.142, z - 0.078), "M_Steel_Dark",
                         bevel=0.02))
    parts.append(add_box("VeteranSideL", (0.05, 0.065, 0.15), (-0.153, 0.138, z), "M_Steel_Dark", bevel=0.016))
    parts.append(add_box("VeteranSideR", (0.05, 0.065, 0.15), (0.153, 0.138, z), "M_Steel_Dark", bevel=0.016))
    parts.append(add_box("VeteranCheekVent", (0.065, 0.055, 0.042), (0.112, 0.150, z - 0.052), "M_Steel_Light", bevel=0.012))
    # Diagonal scar slash: dark cut with hot emissive core
    parts.append(add_box("VeteranScarCut", (0.052, 0.04, 0.165), (-0.072, 0.174, z), "M_Black",
                         rot=(0.0, 0.30, 0.0), bevel=0.008))
    parts.append(add_box("VeteranScarGlow", (0.02, 0.03, 0.15), (-0.072, 0.186, z), "VisorGlow",
                         rot=(0.0, 0.30, 0.0), bevel=0.006))
    for s in (-1.0, 1.0):
        parts.append(add_sphere(f"VeteranRivet{s}", 0.012, (s * 0.105, 0.208, z + 0.075), "M_Steel_Light", subdiv=1))
    return join(parts, "operator_visor_veteran", pivot=VISOR_PIVOT)


def _arm(side):
    s = side
    tag = "l" if s < 0 else "r"
    parts = []
    px = 0.315 * s
    # Shoulder joint + pauldron
    parts.append(add_sphere("ShoulderJoint", 0.088, (px, 0.0, 1.50), "M_Rubber", subdiv=2))
    parts.append(add_sphere("Pauldron", 0.118, (px + s * 0.018, 0.0, 1.525), "Suit_Base",
                            scale=(1.08, 1.02, 0.94), subdiv=2))
    parts.append(add_box("PauldronPlate", (0.075, 0.21, 0.15), (px + s * 0.072, 0.0, 1.505),
                         "M_Steel_Dark", rot=(0.0, s * 0.22, 0.0), bevel=0.028))
    parts.append(add_box("PauldronStripe", (0.028, 0.17, 0.03), (px + s * 0.098, 0.0, 1.565),
                         "M_Amber", rot=(0.0, s * 0.22, 0.0), bevel=0.007))
    # Upper arm (angled slightly outward)
    parts.append(add_cyl("UpperArm", 0.078, 0.27, (px + s * 0.033, 0.0, 1.36), "Suit_Dark",
                         rot=(0.0, s * 0.13, 0.0), segs=12, radius_top=0.07))
    # Elbow joint + pad
    ex = px + s * 0.070
    parts.append(add_sphere("ElbowJoint", 0.074, (ex, 0.0, 1.218), "M_Rubber", subdiv=2))
    parts.append(add_box("ElbowPad", (0.10, 0.095, 0.085), (ex + s * 0.005, -0.06, 1.22), "M_Steel_Dark",
                         bevel=0.026))
    # Forearm gauntlet
    fx = px + s * 0.078
    parts.append(add_cyl("ForearmSuit", 0.086, 0.27, (fx, 0.015, 1.07), "Suit_Base",
                         rot=(0.0, s * 0.02, 0.0), segs=12, radius_top=0.07))
    parts.append(add_box("GauntletPlate", (0.135, 0.155, 0.19), (fx + s * 0.005, 0.02, 1.075),
                         "M_Steel_Dark", bevel=0.035))
    parts.append(add_cyl("GauntletBand", 0.089, 0.032, (fx, 0.015, 1.012), "M_Amber", segs=12))
    parts.append(add_cyl("WristCuff", 0.094, 0.062, (fx, 0.02, 0.94), "M_Steel_Light", segs=12, bevel=0.012))
    if s < 0:
        # Wrist display on the left arm
        parts.append(add_box("WristComp", (0.055, 0.085, 0.095), (fx - 0.085, 0.035, 1.08),
                             "M_Steel_Dark", rot=(0.0, 0.18, 0.0), bevel=0.014))
        parts.append(add_box("WristCompScreen", (0.022, 0.055, 0.06), (fx - 0.108, 0.04, 1.085),
                             "E_Cyan", rot=(0.0, 0.18, 0.0), bevel=0.006))
    # Glove: palm, finger block, thumb, knuckle plate
    parts.append(add_box("GlovePalm", (0.108, 0.118, 0.125), (fx, 0.03, 0.862), "M_Rubber", bevel=0.036))
    parts.append(add_box("GloveFingers", (0.102, 0.10, 0.088), (fx, 0.048, 0.792), "M_Rubber",
                         rot=(-0.28, 0.0, 0.0), bevel=0.03))
    parts.append(add_box("GloveThumb", (0.042, 0.055, 0.085), (fx - s * 0.058, 0.072, 0.85), "M_Rubber",
                         rot=(0.35, 0.0, s * 0.25), bevel=0.02))
    parts.append(add_box("KnucklePlate", (0.098, 0.035, 0.06), (fx, 0.095, 0.882), "M_Steel_Dark",
                         rot=(-0.15, 0.0, 0.0), bevel=0.014))
    # --- bunker wear: gauntlet rust drip, khaki wrap, moss on pauldron, bare-metal scratch ---
    parts.append(add_streak("GauntletRust", (px + s * 0.07, 0.101, 1.135), 0.11, width=0.04, thick=0.02, mat="M_Rust", seed=4))
    parts.append(add_box("ForearmWrap", (0.105, 0.03, 0.06), (fx, 0.108, 1.045), "M_Khaki", bevel=0.01))
    parts.append(add_clump("PauldronMoss", (px + s * 0.115, -0.03, 1.63), (0.085, 0.115, 0.03), "M_Moss_Dark", seed=13 + int(s), blobs=2))
    parts.append(add_box("PauldronScratch", (0.06, 0.014, 0.018), (px + s * 0.092, 0.035, 1.575), "M_Bare", rot=(0.0, 0.3 * s, 0.3), bevel=0.004))
    return join(parts, f"operator_arm_{tag}", pivot=(px, 0.0, SHOULDER_Z))


def _backpack():
    parts = []
    # Main hull + tinted side shells
    parts.append(add_box("PackHull", (0.36, 0.21, 0.42), (0.0, -0.258, 1.36), "M_Steel_Dark", bevel=0.045))
    for s in (-1.0, 1.0):
        parts.append(add_box(f"PackShell{s}", (0.055, 0.20, 0.33), (s * 0.188, -0.252, 1.36),
                             "Suit_Base", bevel=0.02))
    parts.append(add_box("PackRearPanel", (0.275, 0.045, 0.29), (0.0, -0.368, 1.365), "Suit_Dark",
                         bevel=0.022))
    # Hazard stripe + LED status
    parts.append(add_box("PackHazardStripe", (0.255, 0.02, 0.048), (0.0, -0.393, 1.255), "M_Amber",
                         bevel=0.006))
    parts.append(add_box("PackHazardStripe2", (0.255, 0.02, 0.022), (0.0, -0.393, 1.212), "M_Amber",
                         bevel=0.005))
    parts.append(add_sphere("PackLedCyan", 0.017, (0.09, -0.392, 1.46), "E_Cyan", subdiv=1))
    parts.append(add_sphere("PackLedAmber", 0.015, (-0.09, -0.392, 1.46), "E_Amber", subdiv=1))
    for i in range(4):
        parts.append(add_box(f"PackVent{i}", (0.16, 0.02, 0.016), (0.0, -0.386, 1.42 + i * 0.024),
                             "M_Rubber", bevel=0.004))
    # Top lid
    parts.append(add_box("PackLid", (0.35, 0.19, 0.055), (0.0, -0.252, 1.588), "M_Steel", bevel=0.018))
    # Side canisters
    for s in (-1.0, 1.0):
        parts.append(add_cyl(f"Canister{s}", 0.056, 0.32, (s * 0.222, -0.29, 1.35), "M_Steel", segs=12, bevel=0.01))
        parts.append(add_cyl(f"CanisterTop{s}", 0.06, 0.055, (s * 0.222, -0.29, 1.525), "M_Amber", segs=12, bevel=0.008))
        parts.append(add_cyl(f"CanisterFoot{s}", 0.06, 0.045, (s * 0.222, -0.29, 1.178), "M_Steel_Dark", segs=12, bevel=0.008))
        parts.append(add_box(f"CanisterBracket{s}", (0.03, 0.12, 0.05), (s * 0.195, -0.29, 1.42), "M_Steel_Dark", bevel=0.008))
    # Bedroll strapped on top
    parts.append(add_cyl("Bedroll", 0.088, 0.46, (0.0, -0.275, 1.665), "M_Burlap", rot=(0.0, PI * 0.5, 0.0),
                         segs=14, bevel=0.02))
    for s in (-1.0, 1.0):
        parts.append(add_torus(f"BedrollStrap{s}", 0.091, 0.013, (s * 0.12, -0.275, 1.665), "M_Rubber",
                               rot=(0.0, PI * 0.5, 0.0), major_segs=14, minor_segs=5))
        parts.append(add_cyl(f"BedrollCap{s}", 0.074, 0.03, (s * 0.235, -0.275, 1.665), "M_Steel_Dark",
                             rot=(0.0, PI * 0.5, 0.0), segs=12))
    # Whip antenna with amber tip
    parts.append(add_cyl("AntennaBase", 0.026, 0.07, (0.155, -0.33, 1.615), "M_Steel_Light", segs=8))
    parts.append(add_tube("Antenna", [(0.155, -0.33, 1.64), (0.168, -0.345, 1.80), (0.18, -0.355, 1.96),
                                      (0.19, -0.36, 2.06)], [0.012, 0.008, 0.006, 0.005],
                          "M_Steel_Light", sides=6, samples=3))
    parts.append(add_sphere("AntennaTip", 0.02, (0.19, -0.36, 2.07), "E_Amber", subdiv=1))
    # Coiled hose loop on the left of the pack
    parts.append(add_tube("PackHose", [(-0.15, -0.36, 1.52), (-0.235, -0.40, 1.47),
                                       (-0.245, -0.405, 1.36), (-0.175, -0.37, 1.27)],
                          0.024, "M_Rubber", sides=8, samples=4))
    # Lashed tool (ice axe / pry bar) on the right side
    parts.append(add_cyl("ToolShaft", 0.014, 0.36, (0.262, -0.35, 1.345), "M_Steel_Light", segs=6))
    parts.append(add_box("ToolHead", (0.03, 0.11, 0.045), (0.262, -0.33, 1.54), "M_Steel", bevel=0.008))
    parts.append(add_box("ToolGrip", (0.03, 0.035, 0.11), (0.262, -0.35, 1.21), "M_Rubber", bevel=0.008))
    # --- bunker wear: moss growing on the lid, rust drips down the rear panel, tape patch ---
    parts.append(add_clump("PackMoss", (-0.11, -0.25, 1.598), (0.15, 0.17, 0.04), "M_Moss_Dark", seed=31, blobs=4))
    parts.append(add_clump("PackLichen", (0.06, -0.2, 1.70), (0.12, 0.10, 0.03), "M_Lichen", seed=33, blobs=2))
    parts.append(add_streak("PackRustA", (0.085, -0.396, 1.435), 0.15, width=0.05, thick=0.02, mat="M_Rust", seed=6))
    parts.append(add_streak("PackRustB", (-0.055, -0.395, 1.435), 0.10, width=0.032, thick=0.018, mat="M_Rust_Dark", seed=7))
    parts.append(add_box("PackTape", (0.17, 0.022, 0.05), (0.035, -0.392, 1.335), "M_Khaki", rot=(0.0, 0.18, 0.0), bevel=0.006))
    return join(parts, "operator_backpack", pivot=(0.0, -0.15, 1.33))


CHEST_LAMP_PIVOT = (0.0, 0.19, 1.37)   # Blender mount plane, chest centre -> Godot (0.0, 1.37, -0.19)


def _chest_lamp():
    """Primary chest-mounted flashlight / lamp unit (node `operator_chest_lamp`).

    Mounted on the centre of the chest plate, barrel pointing forward (+Y Blender = -Z Godot).
    Lens centre (Godot): world/rest-pose (0.0, 1.37, -0.44), local to the node (0.0, 0.0, -0.25).
    """
    parts = []
    lz = 1.37          # Blender z of the lamp axis (= Godot y)
    # --- mount: bolted bracket plate with clamp saddle + amber band ---
    parts.append(add_box("LampBracket", (0.15, 0.062, 0.21), (0.0, 0.196, lz), "M_Steel_Dark", bevel=0.022))
    parts.append(add_box("LampBracketLip", (0.165, 0.03, 0.03), (0.0, 0.226, lz + 0.095), "M_Steel", bevel=0.01))
    parts.append(add_box("LampBracketStripe", (0.095, 0.018, 0.026), (0.0, 0.224, lz - 0.085), "M_Amber", bevel=0.006))
    for sx in (-1.0, 1.0):
        for dz in (-0.068, 0.068):
            parts.append(add_cyl(f"LampBolt{sx}_{dz}", 0.016, 0.022, (sx * 0.055, 0.233, lz + dz), "M_Steel_Light",
                                 rot=(-PI * 0.5, 0.0, 0.0), segs=6))
    parts.append(add_cyl("LampSaddle", 0.068, 0.095, (0.0, 0.238, lz), "M_Steel_Dark", rot=(-PI * 0.5, 0.0, 0.0),
                         segs=14, bevel=0.012))
    # --- lamp body: worn steel barrel with grip rings, tape and rust collar ---
    parts.append(add_cyl("LampBody", 0.056, 0.17, (0.0, 0.275, lz), "M_Steel_Dark", rot=(-PI * 0.5, 0.0, 0.0),
                         segs=14, bevel=0.012))
    for i, y in enumerate((0.214, 0.242)):
        parts.append(add_cyl(f"LampGripRing{i}", 0.061, 0.02, (0.0, y, lz), "M_Rubber", rot=(-PI * 0.5, 0.0, 0.0), segs=14))
    parts.append(add_cyl("LampTape", 0.060, 0.046, (0.0, 0.305, lz), "M_Khaki", rot=(-PI * 0.5, 0.0, 0.0), segs=14))
    parts.append(add_cyl("LampRustRing", 0.059, 0.02, (0.0, 0.334, lz), "M_Rust", rot=(-PI * 0.5, 0.0, 0.0), segs=14))
    # --- head: flared bezel, dim warm lens, hot emitter dot, bezel tabs, protective brow ---
    parts.append(add_cyl("LampHead", 0.058, 0.058, (0.0, 0.368, lz), "M_Steel_Light", rot=(-PI * 0.5, 0.0, 0.0),
                         segs=16, radius_top=0.078, bevel=0.006))
    parts.append(add_cyl("LampBezel", 0.086, 0.036, (0.0, 0.412, lz), "M_Steel_Dark", rot=(-PI * 0.5, 0.0, 0.0),
                         segs=16, bevel=0.01))
    parts.append(add_cyl("LampLens", 0.066, 0.02, (0.0, 0.434, lz), "LampLens", rot=(-PI * 0.5, 0.0, 0.0), segs=16))
    parts.append(add_torus("LampLensRing", 0.055, 0.007, (0.0, 0.446, lz), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0),
                           major_segs=18, minor_segs=5))
    parts.append(add_sphere("LampEmitter", 0.024, (0.0, 0.4455, lz), "E_Warm", scale=(1.0, 0.35, 1.0), subdiv=2))
    for k in range(4):
        ang = k * PI * 0.5 + PI * 0.25
        parts.append(add_box(f"LampBezelTab{k}", (0.02, 0.036, 0.026),
                             (math.cos(ang) * 0.084, 0.418, lz + math.sin(ang) * 0.084), "M_Steel_Light",
                             rot=(0.0, -ang, 0.0), bevel=0.006))
    parts.append(add_box("LampBrow", (0.12, 0.06, 0.014), (0.0, 0.428, lz + 0.091), "M_Steel_Dark",
                         rot=(-0.18, 0.0, 0.0), bevel=0.005))
    # --- rear cap, side switch, status LED, strain-relief cable running down to the belt ---
    parts.append(add_cyl("LampRearCap", 0.05, 0.048, (0.0, 0.176, lz), "M_Steel_Light", rot=(-PI * 0.5, 0.0, 0.0),
                         segs=12, bevel=0.008))
    parts.append(add_box("LampSwitchBase", (0.02, 0.072, 0.046), (-0.06, 0.262, lz), "M_Steel_Dark", bevel=0.008))
    parts.append(add_box("LampSwitch", (0.03, 0.055, 0.032), (-0.07, 0.262, lz), "M_Amber", bevel=0.008))
    parts.append(add_sphere("LampLed", 0.012, (0.063, 0.228, lz + 0.062), "E_Cyan", subdiv=1))
    parts.append(add_tube("LampCable", [(0.03, 0.18, lz - 0.03), (0.078, 0.186, lz - 0.075),
                                        (0.108, 0.172, 1.24), (0.104, 0.118, 1.17), (0.09, 0.06, 1.145)],
                          [0.014, 0.014, 0.013, 0.012, 0.010], "M_Rubber", sides=7, samples=3))
    parts.append(add_cyl("LampStrainRelief", 0.02, 0.03, (0.032, 0.18, lz - 0.032), "M_Steel_Light",
                         rot=(0.25, 0.0, -0.35), segs=8))
    # --- bunker wear: rust bloom on the underside of the head, bare-metal scuff on the body ---
    parts.append(add_clump("LampRust", (0.034, 0.335, lz - 0.048), (0.085, 0.11, 0.032), "M_Rust", seed=41, blobs=3))
    parts.append(add_box("LampScuff", (0.055, 0.02, 0.014), (-0.012, 0.276, lz + 0.054), "M_Bare",
                         rot=(0.0, 0.2, 0.0), bevel=0.004))
    return join(parts, "operator_chest_lamp", pivot=CHEST_LAMP_PIVOT)


def build():
    reset("operator_body", meta={
        "category": "character",
        "description": "Hero operator exo-suit (PlayerAvatar / Mimic). 13 named part nodes; worn "
                       "olive-grey Suit_Base / Suit_Dark (runtime tintable); visor glow via VisorGlow / "
                       "VisorGlow_A / VisorGlow_B; primary chest-mounted flashlight node operator_chest_lamp.",
        "height_m": 1.88,
        "notes": "Root origin between feet. Part pivots: hips, shoulders, neck, visor socket, pack mount, "
                 "chest lamp mount (Godot 0.0, 1.37, -0.19). Chest lamp lens local (Godot) (0.0, 0.0, -0.25) "
                 "-> rest-pose root space (0.0, 1.37, -0.44), facing -Z. Facing -Z in Godot. Antenna tip "
                 "reaches Godot y=2.09.",
    })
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
        "chest_lamp_lens_local_godot": (0.0, 0.0, -0.25),
        "chest_lamp_lens_rest_world_godot": (0.0, 1.37, -0.44),
    }
