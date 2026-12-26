"""Item pickup models (item_*.glb). Origin at visual centre, readable silhouette + emissive accent.

Scale is stylised ~1.3-1.6x real world so pickups read in dark corridors (0.2-0.5 m).
Blender +Y front / +Z up; see each builder's docstring for orientation notes.
"""
import math

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_prism, add_sphere, add_streak,
                     add_torus, add_tube, bolts, finish_asset, join, reset)


def _item_flashlight():
    reset("item_flashlight", meta={
        "category": "item", "description": "Flashlight, 0.37 m long, beam axis along Godot -Z "
        "(forward). Warm emissive lens (LampLens). Origin centre.",
    })
    p = []
    # body along Y
    p.append(add_cyl("Body", 0.033, 0.22, (0, -0.02, 0), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.008))
    for y in (-0.085, -0.045, -0.005):
        p.append(add_cyl(f"GripRing{y}", 0.037, 0.02, (0, y, 0), "M_Rubber", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.006))
    p.append(add_cyl("TailCap", 0.038, 0.045, (0, -0.145, 0), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.01))
    p.append(add_torus("LanyardRing", 0.026, 0.007, (0, -0.185, 0), "M_Steel_Dark", rot=(0, 0, 0), major_segs=12, minor_segs=5))
    p.append(add_cyl("HeadFlare", 0.033, 0.10, (0, 0.135, 0), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=14, radius_top=0.064, bevel=0.006))
    p.append(add_cyl("Bezel", 0.07, 0.035, (0, 0.195, 0), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=16, bevel=0.01))
    p.append(add_cyl("Lens", 0.056, 0.022, (0, 0.212, 0), "LampLens", rot=(PI * 0.5, 0, 0), segs=16))
    for k in range(4):
        a = k * PI * 0.5 + PI * 0.25
        p.append(add_box(f"BezelNotch{k}", (0.018, 0.03, 0.016), (math.cos(a) * 0.066, 0.205, math.sin(a) * 0.066), "M_Steel",
                         rot=(0, -a, 0), bevel=0.004))
    p.append(add_cyl("CollarRing", 0.044, 0.022, (0, 0.085, 0), "M_Amber", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.005))
    p.append(add_box("SwitchBase", (0.026, 0.07, 0.02), (0, -0.03, 0.036), "M_Steel", bevel=0.008))
    p.append(add_box("Switch", (0.018, 0.036, 0.016), (0, -0.03, 0.05), "M_Amber", bevel=0.006))
    p.append(add_sphere("ChargeLed", 0.011, (0, 0.025, 0.04), "E_Cyan", subdiv=1))
    # field wear: repair tape, rust blooming on the head, mud on the tail cap
    p.append(add_cyl("TapeBand", 0.0355, 0.03, (0, -0.112, 0), "M_Khaki", rot=(PI * 0.5, 0, 0), segs=14))
    p.append(add_clump("FlashRust", (0.018, 0.075, 0.028), (0.07, 0.11, 0.022), "M_Rust", seed=401, blobs=3))
    p.append(add_clump("FlashMud", (-0.02, -0.14, -0.02), (0.06, 0.07, 0.05), "M_Rust_Dark", seed=402, blobs=2))
    join(p, "Flashlight", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _item_walkie_talkie():
    reset("item_walkie_talkie", meta={
        "category": "item", "description": "Handheld radio with whip antenna, speaker grille, amber PTT, "
        "green status LEDs. 0.185 x 0.06 x 0.33 m, upright, front -Z, origin centre.",
    })
    p = []
    p.append(add_box("Body", (0.082, 0.046, 0.17), (0, 0, 0.0), "M_Olive", bevel=0.02))
    p.append(add_box("FacePanel", (0.064, 0.02, 0.12), (0, 0.026, 0.01), "M_Steel", bevel=0.01))
    p.append(add_box("SpeakerRecess", (0.054, 0.012, 0.068), (0, 0.035, 0.032), "M_Black", bevel=0.006))
    for i in range(4):
        p.append(add_box(f"SpeakerSlat{i}", (0.044, 0.01, 0.007), (0, 0.042, 0.012 + i * 0.014), "M_Steel_Light", bevel=0.002))
    p.append(add_box("HazardBand", (0.062, 0.014, 0.016), (0, 0.036, -0.044), "M_Amber", bevel=0.004))
    p.append(add_sphere("LedGreen", 0.009, (0.023, 0.038, 0.072), "E_Green", subdiv=1))
    p.append(add_sphere("LedAmber", 0.008, (0.004, 0.038, 0.072), "E_Amber", subdiv=1))
    p.append(add_box("PttButton", (0.02, 0.024, 0.05), (0.052, 0.004, 0.02), "M_Amber", bevel=0.008))
    p.append(add_box("SideGrip", (0.014, 0.04, 0.10), (-0.046, 0.0, -0.01), "M_Rubber", bevel=0.006))
    p.append(add_box("BeltClip", (0.034, 0.014, 0.115), (0, -0.032, 0.0), "M_Steel_Light", bevel=0.008))
    p.append(add_cyl("KnobA", 0.014, 0.03, (-0.022, 0.0, 0.1), "M_Steel_Light", segs=10, bevel=0.004))
    p.append(add_cyl("KnobB", 0.012, 0.026, (0.004, 0.0, 0.098), "M_Amber", segs=10, bevel=0.004))
    p.append(add_cyl("AntennaBase", 0.013, 0.03, (0.026, 0.0, 0.102), "M_Steel_Dark", segs=8, bevel=0.004))
    p.append(add_cyl("Antenna", 0.008, 0.135, (0.028, 0.0, 0.178), "M_Rubber", segs=8, radius_top=0.005))
    p.append(add_sphere("AntennaTip", 0.014, (0.028, 0.0, 0.248), "E_Green", subdiv=1))
    p.append(add_box("BottomCap", (0.086, 0.05, 0.022), (0, 0, -0.092), "M_Rubber", bevel=0.008))
    # field wear: repair tape wrapped round the shell, rust creeping up the bottom, grime on the side
    p.append(add_box("TapeFix", (0.09, 0.053, 0.022), (0, 0, 0.056), "M_Khaki", bevel=0.006))
    p.append(add_clump("WalkieRust", (-0.026, 0.0, -0.07), (0.055, 0.05, 0.03), "M_Rust", seed=403, blobs=2))
    p.append(add_clump("WalkieGrime", (0.03, 0.024, -0.06), (0.035, 0.02, 0.03), "M_Rust_Dark", seed=404, blobs=2))
    join(p, "Walkie_Talkie", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _item_battery_pack():
    reset("item_battery_pack", meta={
        "category": "item", "description": "Battery pack: teal cell with rubber bumpers, carry handle, "
        "3 amber charge bars (2 lit), terminals. 0.16 x 0.10 x 0.20 m, front -Z, origin centre.",
    })
    p = []
    p.append(add_box("Cell", (0.132, 0.078, 0.14), (0, 0, 0), "M_Olive", bevel=0.022))
    for z in (-0.072, 0.072):
        p.append(add_box(f"Bumper{z}", (0.146, 0.09, 0.032), (0, 0, z), "M_Rubber", bevel=0.012))
    p.append(add_box("AmberStripe", (0.136, 0.082, 0.018), (0, 0, 0.048), "M_Amber", bevel=0.008))
    p.append(add_box("ChargePlate", (0.10, 0.02, 0.075), (0, 0.043, -0.022), "M_Black", bevel=0.01))
    for i, m in enumerate(("E_Amber", "E_Amber", "M_Steel_Dark")):
        p.append(add_box(f"ChargeBar{i}", (0.082, 0.016, 0.016), (0, 0.053, 0.006 - i * 0.026), m, bevel=0.004))
    p.append(add_box("Label", (0.07, 0.012, 0.032), (-0.015, 0.05, -0.083), "M_White", bevel=0.004)) if False else None
    p.append(add_sphere("Led", 0.009, (0.048, 0.046, 0.052), "E_Green", subdiv=1)) if False else None
    for sx in (-1.0, 1.0):
        p.append(add_cyl(f"Terminal{sx}", 0.018, 0.03, (sx * 0.036, 0, 0.098), "M_Steel_Light", segs=8, bevel=0.005))
    p.append(add_tube("Handle", [(-0.044, 0, 0.088), (-0.038, 0, 0.124), (0, 0, 0.13), (0.038, 0, 0.124), (0.044, 0, 0.088)],
                      [0.011, 0.011, 0.011, 0.011, 0.011], "M_Rubber", sides=8, samples=3))
    p.append(add_box("SideLabel", (0.014, 0.048, 0.06), (0.072, 0, -0.01), "M_White", bevel=0.004))
    p.append(add_box("SideLabelBar", (0.008, 0.03, 0.01), (0.08, 0, 0.008), "M_Black", bevel=0.002))
    p.append(add_box("SideLabelBar2", (0.008, 0.02, 0.008), (0.08, 0, -0.014), "M_Black", bevel=0.002))
    p.append(add_clump("BattRust", (0.05, 0.0, -0.068), (0.085, 0.075, 0.05), "M_Rust_Dark", seed=405, blobs=2))
    p.append(add_box("BattTape", (0.10, 0.084, 0.02), (-0.02, 0, -0.052), "M_Khaki", rot=(0.0, 0.08, 0.0), bevel=0.005))
    join(p, "Battery_Pack", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _item_power_cell():
    reset("item_power_cell", meta={
        "category": "item", "description": "Power cell: hexagonal steel canister with amber hazard "
        "bands, caged cyan plasma ring glowing around a yellow hot core, carry loop. 0.19 x 0.19 x 0.36 m, "
        "upright, origin centre.",
        "notes": "Materials PowerCore (cyan halo), PowerCore_Yellow (hot core). Pulse for charge state.",
    })
    p = []
    # end caps + bands
    p.append(add_cyl("CapTop", 0.088, 0.06, (0, 0, 0.125), "M_Steel_Dark", segs=6, bevel=0.012))
    p.append(add_cyl("CapBottom", 0.088, 0.06, (0, 0, -0.125), "M_Steel_Dark", segs=6, bevel=0.012))
    p.append(add_cyl("BandTop", 0.094, 0.028, (0, 0, 0.086), "M_Amber", segs=6, bevel=0.006))
    p.append(add_cyl("BandBottom", 0.094, 0.028, (0, 0, -0.086), "M_Amber", segs=6, bevel=0.006))
    # plasma core
    p.append(add_cyl("CoreHalo", 0.062, 0.155, (0, 0, 0), "PowerCore", segs=14))
    p.append(add_cyl("CoreHot", 0.036, 0.168, (0, 0, 0), "PowerCore_Yellow", segs=12))
    p.append(add_torus("CoreRingTop", 0.068, 0.012, (0, 0, 0.055), "PowerCore", major_segs=18, minor_segs=6))
    p.append(add_torus("CoreRingBottom", 0.068, 0.012, (0, 0, -0.055), "PowerCore", major_segs=18, minor_segs=6))
    # cage bars
    for k in range(6):
        a = TAU * k / 6.0 + PI / 6.0
        p.append(add_box(f"CageBar{k}", (0.02, 0.02, 0.18), (math.cos(a) * 0.076, math.sin(a) * 0.076, 0.0), "M_Steel_Light",
                         rot=(0, 0, a), bevel=0.006))
    # terminals + carry loop
    p.append(add_cyl("Terminal", 0.05, 0.035, (0, 0, 0.17), "M_Steel_Light", segs=10, bevel=0.01))
    p.append(add_sphere("TerminalTip", 0.02, (0, 0, 0.192), "PowerCore_Yellow", subdiv=1))
    p.append(add_torus("CarryLoop", 0.058, 0.014, (0, 0, 0.185), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=16, minor_segs=6))
    for sx in (-1.0, 1.0):
        p.append(add_box(f"LoopMount{sx}", (0.03, 0.035, 0.045), (sx * 0.062, 0, 0.18), "M_Steel_Dark", bevel=0.008))
    # hazard triangle on front band
    p.append(add_prism("CellWarn", [(-0.05, 0.0), (0.0, 0.055), (0.05, 0.0)], 0.02, (-0.02, 0.086, 0.086), "M_Black",
                       axis="Y", rot=(0, 0, 0.0), bevel=0.004))
    p.append(add_cyl("BottomFoot", 0.06, 0.02, (0, 0, -0.163), "M_Steel", segs=6, bevel=0.005))
    p.append(add_clump("CellRust", (0.035, 0.045, -0.145), (0.09, 0.08, 0.035), "M_Rust", seed=406, blobs=3))
    p.append(add_clump("CellGrime", (-0.03, -0.04, 0.14), (0.08, 0.07, 0.03), "M_Rust_Dark", seed=407, blobs=2))
    join(p, "Power_Cell", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _item_keycard():
    reset("item_keycard", meta={
        "category": "item", "description": "Keycard: white/teal ID card with magnetic stripe, amber chip, "
        "cyan emissive lock strip, lanyard ring. 0.21 x 0.11 x 0.02 m, flat in XY plane (normal +Z), "
        "origin centre.",
    })
    p = []
    # card slab (X length, Y width, Z thin) with rounded ends look via bevel
    p.append(add_box("Card", (0.165, 0.108, 0.012), (0.0, 0.0, 0.0), "M_White", bevel=0.02))
    p.append(add_box("HeaderBand", (0.166, 0.032, 0.0145), (0.0, 0.036, 0.0), "M_Teal_Paint", bevel=0.008))
    p.append(add_box("HeaderText", (0.07, 0.010, 0.016), (-0.03, 0.036, 0.0), "M_White", bevel=0.003))
    p.append(add_box("MagStripe", (0.166, 0.02, 0.0145), (0.0, -0.036, 0.0), "M_Black", bevel=0.006))
    p.append(add_box("Chip", (0.034, 0.028, 0.017), (-0.045, -0.004, 0.0), "M_Amber", bevel=0.006))
    p.append(add_box("ChipLine", (0.034, 0.006, 0.018), (-0.045, -0.004, 0.0), "M_Steel_Dark", bevel=0.002))
    p.append(add_box("LockStrip", (0.052, 0.016, 0.017), (0.022, -0.006, 0.0), "E_Cyan", bevel=0.005))
    p.append(add_box("PhotoBox", (0.036, 0.046, 0.016), (0.05, 0.004, 0.0), "M_Steel_Dark", bevel=0.006))
    p.append(add_sphere("PhotoHead", 0.011, (0.128 - 0.078, 0.012, 0.01), "M_Steel_Light", scale=(1.0, 1.0, 0.5), subdiv=1))
    p.append(add_box("PhotoShoulders", (0.024, 0.016, 0.006), (0.05, -0.006, 0.009), "M_Steel_Light", bevel=0.004))
    p.append(add_torus("LanyardRing", 0.024, 0.007, (-0.102, 0.0, 0.0), "M_Steel_Light", major_segs=14, minor_segs=5))
    p.append(add_cyl("HoleReinforce", 0.016, 0.02, (-0.064, 0.0, 0.0), "M_Steel_Dark", segs=10, bevel=0.004))
    p.append(add_cyl("Hole", 0.009, 0.024, (-0.064, 0.0, 0.0), "M_Black", segs=10))
    p.append(add_clump("CardGrime", (-0.05, -0.04, 0.008), (0.055, 0.035, 0.006), "M_Rust_Dark", seed=408, blobs=2))
    p.append(add_clump("CardCornerWear", (0.06, -0.045, 0.008), (0.035, 0.025, 0.006), "M_Moss_Dark", seed=409, blobs=2)) if False else None
    p.append(add_box("CardCornerTape", (0.03, 0.042, 0.016), (0.064, -0.036, 0.0), "M_Khaki", rot=(0.0, 0.0, 0.55), bevel=0.004))
    join(p, "Keycard", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _item_stun_baton():
    reset("item_stun_baton", meta={
        "category": "item", "description": "Stun baton 0.48 m, axis along Godot -Z (prongs forward): "
        "rubber grip, amber band, guard ring, twin prongs with cyan arc (E_Cyan). Origin centre.",
    })
    p = []
    p.append(add_cyl("Shaft", 0.022, 0.26, (0, -0.02, 0), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=12, bevel=0.004))
    p.append(add_cyl("Grip", 0.031, 0.145, (0, -0.10, 0), "M_Rubber", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.008))
    for y in (-0.075, -0.11, -0.145):
        p.append(add_cyl(f"GripRib{y}", 0.034, 0.012, (0, y, 0), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=14))
    p.append(add_cyl("TailCap", 0.034, 0.04, (0, -0.185, 0), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.01))
    p.append(add_cyl("AmberBand", 0.036, 0.026, (0, -0.022, 0), "M_Amber", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.005))
    p.append(add_torus("LanyardRing", 0.022, 0.006, (0, -0.218, 0), "M_Steel_Light", major_segs=12, minor_segs=5))
    p.append(add_cyl("GuardRing", 0.058, 0.028, (0, 0.035, 0), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=16, bevel=0.01))
    p.append(add_cyl("EmitterHead", 0.046, 0.10, (0, 0.098, 0), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=12, bevel=0.01))
    for k in range(4):
        a = k * PI * 0.5
        p.append(add_box(f"Slot{k}", (0.014, 0.07, 0.014), (math.cos(a) * 0.045, 0.10, math.sin(a) * 0.045), "E_Cyan",
                         rot=(0, -a, 0), bevel=0.004))
    p.append(add_cyl("EmitterCollar", 0.052, 0.022, (0, 0.155, 0), "M_Amber", rot=(PI * 0.5, 0, 0), segs=12, bevel=0.006))
    for s in (-1.0, 1.0):
        p.append(add_tube(f"Prong{s}", [(s * 0.026, 0.16, 0), (s * 0.046, 0.205, 0), (s * 0.044, 0.25, 0), (s * 0.036, 0.275, 0)],
                          [0.016, 0.014, 0.011, 0.005], "M_Steel_Light", sides=8, samples=3))
        p.append(add_sphere(f"ProngTip{s}", 0.014, (s * 0.036, 0.278, 0), "E_Cyan", subdiv=1))
    p.append(add_tube("ArcA", [(-0.04, 0.248, 0), (-0.02, 0.238, 0.025), (0.0, 0.232, 0), (0.02, 0.238, -0.025), (0.04, 0.248, 0)],
                      0.008, "E_Cyan", sides=6, samples=3))
    p.append(add_tube("ArcB", [(-0.04, 0.248, 0), (-0.02, 0.238, -0.025), (0.0, 0.232, 0), (0.02, 0.238, 0.025), (0.04, 0.248, 0)],
                      0.006, "E_Cyan", sides=6, samples=3))
    p.append(add_cyl("GripTape", 0.0335, 0.035, (0, -0.05, 0), "M_Khaki", rot=(PI * 0.5, 0, 0), segs=14))
    p.append(add_clump("BatonRust", (0.0, 0.09, 0.025), (0.06, 0.09, 0.022), "M_Rust", seed=410, blobs=2))
    join(p, "Stun_Baton", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _item_motion_sensor():
    reset("item_motion_sensor", meta={
        "category": "item", "description": "Motion sensor: dark tablet unit with green radar screen "
        "(E_Green) + sweep/blip, rubber side grips, knob, antenna, carry loop. 0.21 x 0.10 x 0.25 m, "
        "screen faces -Z, origin centre.",
    })
    p = []
    p.append(add_box("Body", (0.15, 0.062, 0.115), (0, 0, 0.0), "M_Olive", bevel=0.024))
    p.append(add_box("ScreenBezel", (0.126, 0.03, 0.095), (0, 0.034, 0.008), "M_Black", bevel=0.016))
    p.append(add_box("RadarScreen", (0.104, 0.02, 0.072), (0, 0.05, 0.008), "E_Green", bevel=0.01))
    for r in (0.02, 0.034):
        p.append(add_torus(f"RadarRing{r}", r, 0.0035, (0, 0.062, 0.008), "M_Black", rot=(PI * 0.5, 0, 0), major_segs=18, minor_segs=4))
    p.append(add_box("SweepLine", (0.006, 0.008, 0.066), (0.012, 0.063, 0.01), "E_White", rot=(0.0, 0.55, 0.0), bevel=0.002))
    p.append(add_sphere("Blip", 0.008, (0.022, 0.064, 0.03), "E_Red", scale=(1, 0.7, 1), subdiv=1))
    p.append(add_sphere("Blip2", 0.006, (-0.018, 0.064, -0.006), "E_White", scale=(1, 0.7, 1), subdiv=1))
    for s in (-1.0, 1.0):
        p.append(add_box(f"Grip{s}", (0.03, 0.072, 0.13), (s * 0.078, 0.0, 0.0), "M_Rubber", bevel=0.014))
        p.append(add_box(f"GripRib{s}A", (0.034, 0.066, 0.012), (s * 0.078, 0.0, 0.03), "M_Steel_Dark", bevel=0.004))
        p.append(add_box(f"GripRib{s}B", (0.034, 0.066, 0.012), (s * 0.078, 0.0, -0.02), "M_Steel_Dark", bevel=0.004))
    p.append(add_cyl("Knob", 0.022, 0.028, (0.048, 0.0, 0.072), "M_Amber", segs=10, bevel=0.006))
    p.append(add_cyl("Knob2", 0.016, 0.024, (0.02, 0.0, 0.07), "M_Steel_Light", segs=8, bevel=0.004))
    p.append(add_cyl("AntennaBase", 0.016, 0.03, (-0.052, 0.0, 0.072), "M_Steel_Dark", segs=8, bevel=0.004))
    p.append(add_cyl("Antenna", 0.009, 0.09, (-0.056, 0.0, 0.125), "M_Steel_Light", segs=6))
    p.append(add_sphere("AntennaTip", 0.016, (-0.056, 0.0, 0.172), "E_Cyan", subdiv=1))
    p.append(add_tube("CarryLoop", [(-0.05, 0, -0.056), (-0.04, 0, -0.10), (0.04, 0, -0.10), (0.05, 0, -0.056)],
                      [0.012, 0.012, 0.012, 0.012], "M_Rubber", sides=8, samples=3))
    p.append(add_box("HazardTag", (0.05, 0.02, 0.018), (-0.035, 0.04, -0.062), "M_Amber", bevel=0.005))
    p.append(add_clump("SensorRust", (0.02, 0.0, -0.05), (0.11, 0.065, 0.03), "M_Rust_Dark", seed=411, blobs=2))
    p.append(add_box("SensorTape", (0.05, 0.068, 0.07), (0.06, 0.0, -0.03), "M_Khaki", rot=(0.0, 0.08, 0.0), bevel=0.008)) if False else None
    join(p, "Motion_Sensor", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _item_research_data():
    reset("item_research_data", meta={
        "category": "item", "description": "Research Data shard: glass crystal cartridge in a steel "
        "cradle with glowing cyan core (PowerCore), mint data ring (E_Green), amber contacts. "
        "0.17 x 0.13 x 0.25 m, upright, origin centre.",
        "notes": "Materials PowerCore + E_Green emissive.",
    })
    p = []
    # cradle
    p.append(add_box("Cradle", (0.135, 0.10, 0.055), (0, 0, -0.085), "M_Steel_Dark", bevel=0.018))
    p.append(add_box("CradleTop", (0.11, 0.08, 0.02), (0, 0, -0.052), "M_Steel", bevel=0.01))
    for k in range(3):
        p.append(add_box(f"Contact{k}", (0.024, 0.02, 0.016), (-0.036 + k * 0.036, 0.052, -0.085), "M_Amber", bevel=0.005))
    for s in (-1.0, 1.0):
        p.append(add_box(f"Clamp{s}", (0.024, 0.07, 0.075), (s * 0.062, 0.0, -0.04), "M_Steel_Light", bevel=0.008))
        p.append(add_sphere(f"ClampLed{s}", 0.01, (s * 0.062, 0.042, -0.025), "E_Green", subdiv=1))
    # crystal shard
    p.append(add_cyl("ShardCore", 0.036, 0.15, (0, 0, 0.03), "PowerCore", segs=6, radius_top=0.03))
    p.append(add_cyl("ShardShell", 0.058, 0.17, (0, 0, 0.03), "M_Glass", segs=6, radius_top=0.042))
    p.append(add_cyl("ShardTip", 0.042, 0.055, (0, 0, 0.143), "PowerCore", segs=6, radius_top=0.006))
    p.append(add_sphere("ShardSpark", 0.014, (0, 0, 0.178), "E_White", subdiv=1))
    p.append(add_cyl("ShardBase", 0.06, 0.03, (0, 0, -0.045), "M_Steel_Light", segs=6, bevel=0.006))
    # data rings
    p.append(add_torus("DataRingA", 0.078, 0.009, (0, 0, 0.03), "E_Green", major_segs=18, minor_segs=5))
    p.append(add_torus("DataRingB", 0.066, 0.007, (0, 0, 0.075), "PowerCore", major_segs=6, minor_segs=5, rot=(0.0, 0.0, 0.5)))
    for k in range(4):
        a = k * PI * 0.5 + 0.3
        p.append(add_box(f"Trace{k}", (0.012, 0.02, 0.07), (math.cos(a) * 0.057, math.sin(a) * 0.057, 0.03), "E_Cyan",
                         rot=(0, 0, a), bevel=0.003))
    p.append(add_clump("ShardCradleRust", (0.045, 0.03, -0.10), (0.08, 0.07, 0.035), "M_Rust", seed=412, blobs=2))
    p.append(add_box("ShardTape", (0.05, 0.03, 0.05), (-0.045, 0.045, -0.075), "M_Khaki", rot=(0.0, 0.1, -0.2), bevel=0.006))
    join(p, "Research_Data", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _item_scrap():
    reset("item_scrap", meta={
        "category": "item", "description": "Scrap pile: bent rusted plates, steel cog, pipe stub with "
        "copper wire coil, hex bolt, teal-painted fragment. 0.26 x 0.20 x 0.19 m, origin centre.",
    })
    p = []
    # base plates
    p.append(add_box("PlateRust", (0.22, 0.15, 0.022), (-0.02, -0.01, -0.07), "M_Rust", rot=(0.12, 0.08, 0.28), bevel=0.008))
    p.append(add_box("PlateSteel", (0.18, 0.12, 0.02), (0.035, 0.025, -0.032), "M_Steel_Dark", rot=(-0.28, 0.22, -0.45), bevel=0.008))
    p.append(add_box("PlateTeal", (0.12, 0.085, 0.018), (-0.06, -0.035, 0.038), "M_Teal_Paint", rot=(0.35, -0.2, 0.55), bevel=0.008))
    # cog
    gc = (0.07, 0.035, 0.075)
    grot = (PI * 0.5 - 0.45, 0.0, 0.35)
    p.append(add_torus("CogRing", 0.05, 0.017, gc, "M_Steel_Light", rot=grot, major_segs=16, minor_segs=6))
    p.append(add_cyl("CogHub", 0.024, 0.03, gc, "M_Steel_Light", rot=grot, segs=10, bevel=0.006))
    for k in range(8):
        a = TAU * k / 8.0
        p.append(add_box(f"CogTooth{k}", (0.02, 0.022, 0.02), (gc[0] + math.cos(a) * 0.068, gc[1] + math.sin(a) * 0.068 - 0.036, gc[2] + 0.02 * 0 + math.sin(a) * 0.0),
                         "M_Steel_Light", rot=grot, bevel=0.005)) if False else None
    # simpler readable cog teeth in cog plane
    for k in range(8):
        a = TAU * k / 8.0
        p.append(add_box(f"Tooth{k}", (0.018, 0.02, 0.018), (gc[0] + math.cos(a) * 0.066, 0.005 + math.sin(a) * 0.052 + 0.03, gc[2] + math.cos(a) * 0.0 - math.sin(a) * 0.0),
                         "M_Steel_Light", rot=(PI * 0.5 - 0.45, 0, 0), bevel=0.004))
    # pipe stub + copper coil
    p.append(add_cyl("PipeStub", 0.032, 0.17, (-0.075, 0.02, 0.06), "M_Steel", rot=(0.35, 0.55, 1.1), segs=12, bevel=0.008))
    for i in range(3):
        y = -0.02 + i * 0.03
        p.append(add_torus(f"WireCoil{i}", 0.041, 0.008, (-0.095 + i * 0.026, 0.0 + i * 0.014, 0.052 + i * 0.026), "M_Copper",
                           rot=(PI * 0.5 + 0.35, 0.55, 1.1), major_segs=14, minor_segs=5))
    p.append(add_tube("WireTail", [(-0.045, 0.035, 0.09), (-0.015, 0.065, 0.13), (0.03, 0.05, 0.12), (0.05, 0.02, 0.10)],
                      0.007, "M_Copper", sides=6, samples=4))
    # bolt + small nut
    p.append(add_cyl("Bolt", 0.024, 0.03, (0.0, -0.085, 0.04), "M_Steel_Light", rot=(0.4, 0.2, 0), segs=6, bevel=0.006))
    p.append(add_cyl("Nut", 0.018, 0.022, (0.075, -0.06, -0.005), "M_Amber", rot=(PI * 0.5, 0, 0.3), segs=6, bevel=0.004))
    p.append(add_tube("Spring", [(0.05, -0.06, 0.035), (0.065, -0.055, 0.06), (0.085, -0.045, 0.038), (0.10, -0.035, 0.06),
                                 (0.115, -0.03, 0.035)], 0.007, "M_Steel_Light", sides=6, samples=3))
    join(p, "Scrap", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def build():
    return {
        "item_flashlight": _item_flashlight(),
        "item_walkie_talkie": _item_walkie_talkie(),
        "item_battery_pack": _item_battery_pack(),
        "item_power_cell": _item_power_cell(),
        "item_keycard": _item_keycard(),
        "item_stun_baton": _item_stun_baton(),
        "item_motion_sensor": _item_motion_sensor(),
        "item_research_data": _item_research_data(),
        "item_scrap": _item_scrap(),
    }
