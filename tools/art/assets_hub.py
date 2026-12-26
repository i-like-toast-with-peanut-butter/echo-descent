"""Hero props for the Surface Command Staging Hub: signal dish, generator, console bank.

All use Blender +Y as front (Godot -Z), origin at floor centre.
"""
import math

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_prism, add_puddle, add_raw,
                     add_sphere, add_streak, add_torus, add_tube, bake_group, bolts, finish_asset,
                     join, reset)
from assets_facility import _hazard, _keys, _rx

DISH_R = 0.94


def _dish_z(r):
    return 0.26 * (r / DISH_R) ** 2


def _hub_signal_dish():
    reset("hub_signal_dish", meta={
        "category": "hub_hero",
        "description": "Surface Command signal dish: decagonal teal pedestal, tilt yoke, 1.9 m parabolic "
                       "reflector (M_White front, steel ribs) aimed up-forward, feed horn with E_Cyan "
                       "receiver, rim warning beacon (E_Amber), operator console. ~2.0 x 1.9 x 2.44 m, "
                       "origin floor centre, front -Z.",
        "notes": "Hero landmark for the hub; place in a corner / podium. Pulse E_Cyan feed + E_Amber beacon.",
    })
    p = []
    # base plinth
    p.append(add_box("Base", (1.12, 1.12, 0.18), (0, 0, 0.09), "M_Concrete_Dark", bevel=0.05))
    p.append(add_box("BaseTrim", (1.16, 1.16, 0.055), (0, 0, 0.028), "M_Steel_Dark", bevel=0.016))
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            p.append(add_box(f"BaseCorner{sx}_{sy}", (0.20, 0.20, 0.10), (sx * 0.47, sy * 0.47, 0.155), "M_Steel", bevel=0.022))
            p.append(bolts(f"BaseBolt{sx}_{sy}", [(sx * 0.47, sy * 0.47, 0.206)], "Z", radius=0.03, height=0.02))
    _hazard(p, "BaseHazardF", -0.36, 0.36, 0.568, 0.09, n=6, w=0.06, h=0.09, tilt=0.62)
    p.append(add_box("BaseHazardBack", (0.76, 0.02, 0.10), (0, 0.553, 0.09), "M_Black", bevel=0.006))
    # pedestal
    p.append(add_cyl("Pedestal", 0.44, 0.56, (0, 0, 0.46), "M_Teal_Paint", segs=12, radius_top=0.30, bevel=0.022))
    p.append(add_cyl("PedestalRing", 0.47, 0.075, (0, 0, 0.215), "M_Steel_Dark", segs=16, bevel=0.016))
    p.append(add_cyl("PedestalBand", 0.375, 0.05, (0, 0, 0.50), "M_Steel", segs=14, bevel=0.012))
    for k in range(6):
        a = TAU * (k + 0.5) / 6.0
        p.append(add_box(f"PedRib{k}", (0.06, 0.10, 0.40), (math.cos(a) * 0.39, math.sin(a) * 0.39, 0.44), "M_Steel_Dark",
                         rot=(0.0, 0.0, a + PI * 0.5), bevel=0.014)) if k in (0, 1, 4, 5) else None
    # access panel on front
    p.append(add_box("AccessPanel", (0.32, 0.06, 0.32), (0, 0.365, 0.47), "M_Steel_Dark", rot=(-0.32, 0, 0), bevel=0.022))
    for i in range(3):
        p.append(add_box(f"AccessVent{i}", (0.20, 0.02, 0.022), (0.01, 0.40, 0.38 + i * 0.04), "M_Black", rot=(-0.32, 0, 0), bevel=0.006))
    p.append(add_sphere("AccessLedA", 0.016, (-0.09, 0.415, 0.56), "E_Cyan", subdiv=1)) if False else None
    p.append(add_box("AccessStrip", (0.16, 0.02, 0.024), (-0.03, 0.418, 0.565), "E_Cyan", rot=(-0.32, 0, 0), bevel=0.006))
    # turntable
    p.append(add_cyl("Turntable", 0.37, 0.14, (0, 0, 0.82), "M_Steel_Dark", segs=16, bevel=0.022))
    p.append(add_torus("TurntableRing", 0.37, 0.022, (0, 0, 0.895), "M_Steel_Light", major_segs=20, minor_segs=6))
    # yoke arms + axle
    for s in (-1.0, 1.0):
        p.append(add_box(f"YokeArm{s}", (0.125, 0.24, 0.78), (s * 0.31, -0.02, 1.27), "M_Steel_Dark",
                         rot=(0.0, s * -0.10, 0.0), bevel=0.032))
        p.append(add_box(f"YokeFoot{s}", (0.22, 0.34, 0.10), (s * 0.30, -0.02, 0.92), "M_Steel_Dark", bevel=0.024))
        p.append(add_cyl(f"Axle{s}", 0.115, 0.11, (s * 0.39, 0.0, 1.63), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=14, bevel=0.016))
        p.append(add_cyl(f"AxleCap{s}", 0.06, 0.04, (s * 0.45, 0.0, 1.63), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=10, bevel=0.008))
        p.append(add_box(f"YokeStripe{s}", (0.03, 0.17, 0.045), (s * 0.375, -0.02, 1.42), "M_Amber", rot=(0.0, s * -0.10, 0.0), bevel=0.008))
    p.append(add_box("YokeCross", (0.62, 0.12, 0.10), (0, -0.02, 0.90), "M_Steel_Dark", bevel=0.02))
    # counterweight behind dish
    p.append(add_box("Counterweight", (0.36, 0.24, 0.30), (0, -0.36, 1.24), "M_Steel_Dark", bevel=0.035))
    p.append(add_box("CounterweightStripe", (0.28, 0.03, 0.045), (0, -0.49, 1.30), "M_Amber", bevel=0.008))
    # ---- dish assembly in local frame (apex at origin, opening +Z) ----
    d = []
    rings = [0.09, 0.22, 0.38, 0.56, 0.72, 0.86, DISH_R]
    segs = 28
    verts = [(0.0, 0.0, 0.0)]
    faces = []
    ring_idx = []
    for r in rings:
        idx = []
        for k in range(segs):
            a = TAU * k / segs
            idx.append(len(verts))
            verts.append((math.cos(a) * r, math.sin(a) * r, _dish_z(r)))
        ring_idx.append(idx)
    for k in range(segs):
        faces.append((0, ring_idx[0][k], ring_idx[0][(k + 1) % segs]))
    for ri in range(len(rings) - 1):
        r0, r1 = ring_idx[ri], ring_idx[ri + 1]
        for k in range(segs):
            k2 = (k + 1) % segs
            faces.append((r0[k], r1[k], r1[k2], r0[k2]))
    d.append(add_raw("DishReflector", verts, faces, "M_White", smooth=True, recalc=True))
    # back skin
    bverts = []
    bfaces = []
    bring_idx = []
    for r in rings:
        idx = []
        for k in range(segs):
            a = TAU * k / segs
            idx.append(len(bverts))
            bverts.append((math.cos(a) * r, math.sin(a) * r, _dish_z(r) - 0.04))
        bring_idx.append(idx)
    for ri in range(len(rings) - 1):
        r0, r1 = bring_idx[ri], bring_idx[ri + 1]
        for k in range(segs):
            k2 = (k + 1) % segs
            bfaces.append((r0[k], r0[k2], r1[k2], r1[k]))
    bfaces.append(tuple(reversed(bring_idx[0])))
    d.append(add_raw("DishBack", bverts, bfaces, "M_Steel_Dark", smooth=True, recalc=True))
    d.append(add_torus("DishRim", DISH_R, 0.042, (0, 0, _dish_z(DISH_R) - 0.018), "M_Steel_Dark",
                       major_segs=28, minor_segs=8))
    d.append(add_torus("DishInnerRing", 0.55, 0.018, (0, 0, _dish_z(0.55) + 0.006), "M_Steel_Light",
                       major_segs=24, minor_segs=6))
    # back radial ribs + hub
    for k in range(8):
        a = TAU * k / 8.0
        pts = []
        for r in (0.13, 0.36, 0.60, 0.82, 0.92):
            pts.append((math.cos(a) * r, math.sin(a) * r, _dish_z(r) - 0.065))
        d.append(add_tube(f"DishRib{k}", pts, [0.034, 0.032, 0.028, 0.024, 0.018], "M_Steel_Light",
                          sides=8, samples=2))
    d.append(add_cyl("DishHub", 0.19, 0.26, (0, 0, -0.15), "M_Steel_Dark", segs=16, bevel=0.03))
    d.append(add_cyl("DishHubCap", 0.12, 0.06, (0, 0, -0.30), "M_Steel", segs=12, bevel=0.014))
    d.append(add_torus("DishHubRing", 0.19, 0.028, (0, 0, -0.06), "M_Steel_Light", major_segs=18, minor_segs=6))
    # feed struts + receiver horn
    for k, a in enumerate((PI * 0.5, PI * 7.0 / 6.0, PI * 11.0 / 6.0)):
        base = (math.cos(a) * 0.86, math.sin(a) * 0.86, _dish_z(0.86) + 0.015)
        mid = (math.cos(a) * 0.56, math.sin(a) * 0.56, 0.56)
        d.append(add_tube(f"FeedStrut{k}", [base, mid, (math.cos(a) * 0.09, math.sin(a) * 0.09, 0.70)],
                          [0.026, 0.022, 0.02], "M_Steel_Dark", sides=8, samples=3))
        d.append(add_sphere(f"FeedNode{k}", 0.045, mid, "M_Steel", subdiv=2))
    d.append(add_cyl("FeedMount", 0.07, 0.08, (0, 0, 0.66), "M_Steel_Dark", segs=12, bevel=0.012))
    d.append(add_cyl("FeedHorn", 0.085, 0.15, (0, 0, 0.75), "M_Steel_Dark", segs=14, radius_top=0.10, bevel=0.012))
    d.append(add_cyl("FeedHornRim", 0.105, 0.03, (0, 0, 0.83), "M_Steel_Light", segs=14, bevel=0.008))
    d.append(add_sphere("FeedLens", 0.058, (0, 0, 0.845), "E_Cyan", scale=(1.0, 1.0, 0.55), subdiv=2))
    # rim warning beacon (local top = -Y is world up after tilt)
    d.append(add_cyl("BeaconStem", 0.03, 0.10, (0, -DISH_R - 0.01, 0.265), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=8))
    d.append(add_sphere("DishBeacon", 0.05, (0, -DISH_R - 0.09, 0.265), "E_Amber", subdiv=2))
    # apply dish tilt + apex placement
    tilt = -0.55
    apex = (0.0, 0.03, 1.64)
    bake_group(d, loc=apex, rot=(tilt, 0.0, 0.0))
    p.extend(d)
    # cables from pedestal up to yoke + dish hub
    p.append(add_tube("CableA", [(-0.22, -0.26, 0.92), (-0.36, -0.36, 1.16), (-0.34, -0.34, 1.48), (-0.28, -0.24, 1.64)],
                      0.03, "M_Rubber", sides=8, samples=4))
    p.append(add_tube("CableB", [(0.22, -0.28, 0.92), (0.36, -0.4, 1.12), (0.42, -0.42, 1.34), (0.30, -0.32, 1.56)],
                      0.026, "M_Copper", sides=8, samples=4))
    # operator console on the front of the pedestal
    p.append(add_box("OpConsole", (0.40, 0.14, 0.24), (0, 0.40, 0.86), "M_Steel_Dark", rot=(-0.42, 0, 0), bevel=0.028))
    p.append(add_box("OpConsoleScreen", (0.26, 0.03, 0.13), (0, 0.468, 0.885), "Screen", rot=(-0.42, 0, 0), bevel=0.012))
    _keys(p, "OpKey", 0.0, 0.478, 0.795, 3, 1, 0.075, 0.045, "M_Steel_Light", "M_Amber", alt_idx=(1,), ang=-0.42,
          size=(0.05, 0.022, 0.032))
    p.append(add_box("OpConsoleBracket", (0.26, 0.10, 0.10), (0, 0.33, 0.76), "M_Steel_Dark", bevel=0.02))
    p.append(add_torus("OpLedRing", 0.035, 0.012, (0.115, 0.462, 0.90), "E_Amber", rot=(PI * 0.5 - 0.42, 0, 0),
                       major_segs=14, minor_segs=5))
    # --- abandoned bunker dress: moss around the plinth and dish rim, rust on the pedestal, puddle
    p.append(add_clump("DishBaseMossL", (-0.45, 0.42, 0.21), (0.26, 0.22, 0.10), "M_Moss_Dark", seed=301, blobs=5))
    p.append(add_clump("DishBaseMossR", (0.47, -0.30, 0.21), (0.22, 0.26, 0.09), "M_Moss", seed=302, blobs=4))
    p.append(add_clump("DishBaseMossF", (0.30, 0.48, 0.21), (0.16, 0.14, 0.08), "M_Lichen", seed=306, blobs=3))
    p.append(add_clump("DishRustPlinth", (0.36, 0.52, 0.30), (0.26, 0.06, 0.15), "M_Rust", seed=303, blobs=3))
    p.append(add_streak("DishPedRust", (0.05, 0.385, 0.66), 0.24, width=0.06, thick=0.03, mat="M_Rust", seed=304))
    p.append(add_streak("DishYokeRust", (-0.39, 0.05, 1.38), 0.34, width=0.06, thick=0.03, mat="M_Rust_Dark", seed=307))
    p.append(add_clump("DishRimMoss", (0.22, -0.72, 2.29), (0.22, 0.13, 0.055), "M_Moss_Dark", seed=308, blobs=3))
    p.append(add_puddle("DishPuddle", (0.30, 0.64, 0.004), 0.50, 0.24, "M_Slime", seed=305))
    join(p, "Hub_Signal_Dish", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _hub_generator():
    reset("hub_generator", meta={
        "category": "hub_hero",
        "description": "Bunker backup generator: 2.05 x 1.15 x 1.62 m. Olive-drab engine block with "
                       "rusted steel ribs, twin finned turbine drums (dim E_Amber heat strips), central "
                       "exhaust stack, coolant pipes, slanted analog control pedestal with CRT 'Screen', "
                       "caged amber warning beacon, moss/rust/puddle.",
        "notes": "Hero hub prop; pulse E_Amber heat strips/beacon; 'Screen' tintable.",
    })
    p = []
    # skid + hazard band
    p.append(add_box("Skid", (2.04, 1.0, 0.10), (0, 0, 0.05), "M_Steel_Dark", bevel=0.028))
    for s in (-1.0, 1.0):
        p.append(add_box(f"SkidFoot{s}", (0.16, 1.0, 0.06), (s * 0.80, 0, 0.10), "M_Steel", bevel=0.014))
    p.append(add_box("SkidHazardBack", (1.72, 0.02, 0.085), (0, 0.505, 0.085), "M_Black", bevel=0.006))
    _hazard(p, "SkidHazard", -0.84, 0.84, 0.52, 0.085, n=12, w=0.08, h=0.075, tilt=0.62)
    # engine block
    p.append(add_box("Block", (1.74, 0.82, 0.86), (0, -0.02, 0.62), "M_Olive", bevel=0.055))
    for x in (-0.80, -0.27, 0.27, 0.80):
        p.append(add_box(f"FrameRib{x}", (0.085, 0.88, 0.94), (x, -0.02, 0.60), "M_Steel_Dark", bevel=0.022))
    # front panels
    p.append(add_box("FrontPanelL", (0.44, 0.05, 0.60), (-0.535, 0.405, 0.62), "M_Steel", bevel=0.022))
    p.append(add_box("FrontPanelR", (0.44, 0.05, 0.60), (0.535, 0.405, 0.62), "M_Steel", bevel=0.022))
    p.append(add_box("FrontPanelC", (0.44, 0.05, 0.60), (0.0, 0.405, 0.62), "M_Steel_Dark", bevel=0.022))
    for i in range(4):
        p.append(add_box(f"VentL{i}", (0.30, 0.02, 0.03), (-0.535, 0.435, 0.48 + i * 0.06), "M_Black", bevel=0.008))
        p.append(add_box(f"VentR{i}", (0.30, 0.02, 0.03), (0.535, 0.435, 0.48 + i * 0.06), "M_Black", bevel=0.008))
    _hazard(p, "BlockHazard", -0.20, 0.20, 0.438, 0.37, n=3, w=0.055, h=0.10, tilt=0.62)
    p.append(add_box("CenterStrip", (0.32, 0.025, 0.03), (0.0, 0.438, 0.72), "E_Cyan", bevel=0.008))
    p.append(add_box("CenterPlate", (0.30, 0.02, 0.16), (0.0, 0.435, 0.84), "M_Steel_Light", bevel=0.014))
    for i in range(2):
        p.append(add_box(f"CenterSlat{i}", (0.24, 0.02, 0.022), (0.0, 0.447, 0.80 + i * 0.05), "M_Black", bevel=0.005))
    # side panels
    for s in (-1.0, 1.0):
        p.append(add_box(f"SidePanel{s}", (0.04, 0.56, 0.52), (s * 0.878, -0.02, 0.62), "M_Steel", bevel=0.02))
        p.append(add_box(f"SidePanelStripe{s}", (0.025, 0.40, 0.05), (s * 0.90, -0.02, 0.80), "M_Amber", bevel=0.008))
        for i in range(3):
            p.append(add_box(f"SideVent{s}_{i}", (0.02, 0.36, 0.028), (s * 0.90, -0.02, 0.52 + i * 0.05), "M_Black", bevel=0.006))
    # twin turbine drums on top
    for s in (-1.0, 1.0):
        cx = s * 0.43
        p.append(add_cyl(f"Drum{s}", 0.255, 0.52, (cx, -0.02, 1.17), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=18, bevel=0.02))
        for k in range(5):
            p.append(add_torus(f"DrumFin{s}_{k}", 0.262, 0.022, (cx - 0.19 + k * 0.095, -0.02, 1.17), "M_Steel",
                               rot=(0, PI * 0.5, 0), major_segs=20, minor_segs=6))
        p.append(add_cyl(f"DrumEndIn{s}", 0.275, 0.055, (cx - s * 0.285, -0.02, 1.17), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=18, bevel=0.012))
        p.append(add_cyl(f"DrumEndOut{s}", 0.275, 0.055, (cx + s * 0.285, -0.02, 1.17), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=18, bevel=0.012))
        p.append(add_sphere(f"DrumHub{s}", 0.085, (cx + s * 0.325, -0.02, 1.17), "M_Steel_Dark", scale=(0.55, 1.0, 1.0), subdiv=2))
        # glowing heat strip on front tangent of each drum
        p.append(add_box(f"HeatStrip{s}", (0.32, 0.03, 0.036), (cx, 0.238, 1.20), "E_Amber", rot=(-0.22, 0, 0), bevel=0.008))
        p.append(add_box(f"HeatStripLow{s}", (0.24, 0.03, 0.03), (cx, 0.245, 1.07), "E_Amber", rot=(-0.22, 0, 0), bevel=0.008))
        # drum saddles
        p.append(add_box(f"DrumSaddle{s}A", (0.10, 0.44, 0.10), (cx - 0.16, -0.02, 0.98), "M_Steel_Dark", bevel=0.02))
        p.append(add_box(f"DrumSaddle{s}B", (0.10, 0.44, 0.10), (cx + 0.16, -0.02, 0.98), "M_Steel_Dark", bevel=0.02))
    # exhaust stack between drums
    p.append(add_cyl("Stack", 0.16, 0.60, (0.0, -0.06, 1.33), "M_Steel_Dark", segs=16, bevel=0.02))
    p.append(add_cyl("StackCollar", 0.20, 0.07, (0, -0.06, 1.20), "M_Steel", segs=16, bevel=0.016))
    p.append(add_cyl("StackCap", 0.21, 0.06, (0, -0.06, 1.63), "M_Steel_Light", segs=16, bevel=0.016))
    p.append(add_torus("StackHeatRing", 0.166, 0.02, (0, -0.06, 1.50), "E_Amber", major_segs=18, minor_segs=6))
    for k in range(6):
        a = TAU * k / 6.0
        p.append(add_box(f"StackFin{k}", (0.05, 0.03, 0.22), (math.cos(a) * 0.185, -0.06 + math.sin(a) * 0.185, 1.33),
                         "M_Steel", rot=(0, 0, a + PI * 0.5), bevel=0.008)) if k in (0, 1, 2, 3) else None
    # coolant pipes
    p.append(add_tube("PipeR", [(0.30, -0.10, 1.36), (0.58, -0.24, 1.48), (0.72, -0.38, 1.36), (0.76, -0.44, 1.10),
                                (0.76, -0.44, 0.50), (0.76, -0.46, 0.22)], 0.052, "M_Steel_Light", sides=10, samples=4))
    p.append(add_tube("PipeL", [(-0.30, -0.10, 1.36), (-0.60, -0.26, 1.46), (-0.74, -0.38, 1.32), (-0.78, -0.42, 1.0),
                                (-0.78, -0.42, 0.45)], 0.048, "M_Copper", sides=10, samples=4))
    p.append(add_cyl("PipeCoupler", 0.066, 0.07, (0.76, -0.44, 0.82), "M_Steel_Dark", segs=12, bevel=0.012))
    p.append(add_cyl("PipeCouplerL", 0.06, 0.07, (-0.78, -0.42, 0.86), "M_Steel_Dark", segs=12, bevel=0.012))
    # warning beacon on left front corner of block
    p.append(add_cyl("BeaconBase", 0.075, 0.05, (-0.60, 0.22, 1.075), "M_Steel_Dark", segs=12, bevel=0.01))
    p.append(add_sphere("BeaconDome", 0.075, (-0.60, 0.22, 1.12), "E_Amber", scale=(1.0, 1.0, 0.9), subdiv=2))
    p.append(add_torus("BeaconCage", 0.078, 0.01, (-0.60, 0.22, 1.115), "M_Steel_Dark", major_segs=16, minor_segs=5))
    p.append(add_torus("BeaconCageV", 0.078, 0.01, (-0.60, 0.22, 1.115), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=16, minor_segs=5))
    # control pedestal (front right, angled toward user)
    p.append(add_box("CtrlBody", (0.44, 0.16, 0.46), (0.53, 0.45, 0.42), "M_Steel_Dark", rot=(-0.34, 0, 0), bevel=0.032))
    p.append(add_box("CtrlFace", (0.38, 0.04, 0.40), (0.53, 0.505, 0.43), "M_Steel", rot=(-0.34, 0, 0), bevel=0.022))
    p.append(add_box("CtrlScreen", (0.26, 0.03, 0.14), (0.53, 0.548, 0.50), "Screen", rot=(-0.34, 0, 0), bevel=0.012))
    _keys(p, "CtrlKey", 0.53, 0.558, 0.37, 4, 1, 0.075, 0.05, "M_Steel_Light", "M_Amber", alt_idx=(3,), ang=-0.34,
          size=(0.055, 0.022, 0.036))
    # pressure gauge left of control box
    p.append(add_cyl("GaugeBody", 0.09, 0.05, (0.20, 0.43, 0.52), "M_Steel_Light", rot=(PI * 0.5 - 0.25, 0, 0), segs=14, bevel=0.012))
    p.append(add_cyl("GaugeFace", 0.074, 0.028, (0.20, 0.462, 0.53), "M_White", rot=(PI * 0.5 - 0.25, 0, 0), segs=14))
    p.append(add_torus("GaugeBezel", 0.082, 0.014, (0.20, 0.468, 0.532), "M_Steel_Dark", rot=(PI * 0.5 - 0.25, 0, 0),
                       major_segs=18, minor_segs=5))
    p.append(add_box("GaugeNeedle", (0.014, 0.02, 0.068), (0.215, 0.488, 0.555), "M_RedPaint", rot=(-0.25, 0.7, 0), bevel=0.003))
    p.append(add_box("CtrlStand", (0.36, 0.30, 0.24), (0.51, 0.42, 0.17), "M_Steel_Dark", bevel=0.025))
    p.append(add_tube("CtrlCable", [(0.40, 0.40, 0.10), (0.30, 0.48, 0.06), (0.14, 0.52, 0.03), (-0.05, 0.55, 0.025)],
                      0.024, "M_Rubber", sides=6, samples=4))
    # --- abandoned bunker dress: moss on the skid and turbine drum, rust drips, slime puddle -----
    p.append(add_clump("GenMossL", (-0.92, 0.36, 0.15), (0.24, 0.18, 0.09), "M_Moss_Dark", seed=311, blobs=4))
    p.append(add_clump("GenMossR", (0.90, -0.30, 0.15), (0.20, 0.24, 0.08), "M_Moss", seed=316, blobs=3))
    p.append(add_clump("GenMossDrum", (0.42, -0.10, 1.435), (0.26, 0.20, 0.045), "M_Moss_Dark", seed=312, blobs=4))
    p.append(add_clump("GenRustDrum", (-0.42, 0.06, 1.44), (0.20, 0.18, 0.04), "M_Rust", seed=317, blobs=3))
    p.append(add_streak("GenRustL", (-0.535, 0.437, 0.72), 0.32, width=0.06, thick=0.024, mat="M_Rust", seed=313))
    p.append(add_streak("GenRustMid", (0.20, 0.438, 0.78), 0.26, width=0.05, thick=0.022, mat="M_Rust_Dark", seed=314))
    p.append(add_streak("GenRustR", (0.70, 0.436, 0.60), 0.24, width=0.055, thick=0.022, mat="M_Rust", seed=318))
    p.append(add_box("GenTape", (0.28, 0.03, 0.055), (-0.12, 0.437, 0.86), "M_Khaki", rot=(0.0, 0.06, 0.0), bevel=0.008))
    p.append(add_puddle("GenPuddle", (0.30, 0.56, 0.004), 0.42, 0.17, "M_Slime", seed=315))
    join(p, "Hub_Generator", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _hub_console_bank():
    reset("hub_console_bank", meta={
        "category": "hub_hero",
        "description": "Old command console bank: 2.52 x 0.98 x 1.44 m. Three analog CRT stations with "
                       "dim 'Screen' panels, chunky key decks, trackballs/knobs, peeling institutional-green "
                       "bay panels, olive cabinet, side LED equipment racks (many dead lamps), cable tray, "
                       "grime/rust/moss. Origin floor centre, front -Z.",
        "notes": "Hero hub prop; 'Screen' materials are runtime tintable, LED clusters E_Cyan/E_Green/E_Amber.",
    })
    p = []
    # plinth + cabinet
    p.append(add_box("Plinth", (2.32, 0.76, 0.10), (0, -0.02, 0.05), "M_Steel_Dark", bevel=0.026))
    p.append(add_box("Cabinet", (2.26, 0.68, 0.60), (0, -0.04, 0.46), "M_Olive", bevel=0.04))
    p.append(add_box("Kick", (2.10, 0.04, 0.085), (0, 0.295, 0.12), "M_Black", bevel=0.014))
    # lower front bay panels
    for i, x in enumerate((-0.76, 0.0, 0.76)):
        p.append(add_box(f"BayPanel{i}", (0.62, 0.045, 0.40), (x, 0.305, 0.44), "M_Teal_Paint", bevel=0.022))
        p.append(add_box(f"BayFrameT{i}", (0.66, 0.03, 0.035), (x, 0.325, 0.625), "M_Steel", bevel=0.01))
        p.append(add_box(f"BayFrameB{i}", (0.66, 0.03, 0.035), (x, 0.325, 0.255), "M_Steel", bevel=0.01))
        for k in range(3):
            p.append(add_box(f"BayVent{i}_{k}", (0.38, 0.02, 0.026), (x - 0.04, 0.333, 0.36 + k * 0.05), "M_Black", bevel=0.006))
        p.append(add_cyl(f"BayHandle{i}", 0.017, 0.15, (x + 0.23, 0.345, 0.44), "M_Steel_Light", segs=8))
        p.append(add_sphere(f"BayLed{i}", 0.014, (x - 0.24, 0.333, 0.57), "E_Green" if i == 1 else "E_Cyan", subdiv=1))
        p.append(add_box(f"BayStripe{i}", (0.20, 0.02, 0.026), (x - 0.16, 0.333, 0.295), "M_Amber", bevel=0.006))
    # slanted control deck
    ang = -0.14
    deck_c = (0.0, 0.03, 0.87)
    p.append(add_box("Deck", (2.28, 0.74, 0.09), deck_c, "M_Steel_Dark", rot=(ang, 0, 0), bevel=0.03))
    po = _rx(0.0, 0.052, ang)
    p.append(add_box("DeckTop", (2.16, 0.62, 0.024), (0, deck_c[1] + po[1], deck_c[2] + po[2]), "M_Rubber", rot=(ang, 0, 0), bevel=0.014))
    p.append(add_box("DeckFrontLip", (2.22, 0.05, 0.055), (0, deck_c[1] + 0.365, deck_c[2] - 0.085), "M_Steel_Light", bevel=0.016))
    for s, sx in enumerate((-0.76, 0.0, 0.76)):
        # keyboard slab + keys
        ky = deck_c[1] + 0.175
        kz = deck_c[2] + 0.052
        p.append(add_box(f"Keyboard{s}", (0.54, 0.21, 0.03), (sx, ky, kz), "M_Steel_Dark", rot=(ang, 0, 0), bevel=0.012))
        _keys(p, f"Key{s}_", sx, ky, kz, 8, 2, 0.058, 0.066, "M_White", "M_Amber", alt_idx=(3 + s, 12 + s), ang=ang,
              size=(0.042, 0.02, 0.036))
        # trackball + rotary knobs to the left/right of each keyboard
        tb_x = sx + 0.34 if s < 2 else sx - 0.36
        if s == 2:
            tb_x = sx + 0.36
        p.append(add_sphere(f"Trackball{s}", 0.042, (tb_x, ky + 0.02, kz + 0.025), "M_Steel_Light", subdiv=2))
        p.append(add_torus(f"TrackballBezel{s}", 0.048, 0.014, (tb_x, ky + 0.02, kz + 0.012), "M_Steel_Dark", major_segs=14, minor_segs=5))
        kn_x = sx - 0.36 if s > 0 else sx - 0.36
        if s == 0:
            kn_x = sx + 0.36
            p.append(add_cyl(f"Knob{s}A", 0.03, 0.04, (kn_x - 0.085, ky + 0.02, kz + 0.03), "M_Steel_Dark", rot=(ang - 0.2, 0, 0), segs=10, bevel=0.006))
            p.append(add_cyl(f"Knob{s}B", 0.03, 0.04, (kn_x, ky + 0.02, kz + 0.03), "M_Amber", rot=(ang - 0.2, 0, 0), segs=10, bevel=0.006))
        else:
            p.append(add_cyl(f"Knob{s}A", 0.03, 0.04, (kn_x - 0.08, ky + 0.02, kz + 0.03), "M_Steel_Dark", rot=(ang - 0.2, 0, 0), segs=10, bevel=0.006))
            p.append(add_cyl(f"Knob{s}B", 0.03, 0.04, (kn_x, ky + 0.02, kz + 0.03), "M_Amber", rot=(ang - 0.2, 0, 0), segs=10, bevel=0.006))
        # CRT monitors (centre one slightly larger + raised)
        mz = 1.20 if s == 1 else 1.165
        mw = 0.70 if s == 1 else 0.62
        mh = 0.44 if s == 1 else 0.39
        lean = 0.10
        p.append(add_box(f"MonFoot{s}", (0.38, 0.28, 0.04), (sx, -0.06, 0.945), "M_Steel_Dark", bevel=0.016))
        p.append(add_box(f"MonNeck{s}", (0.20, 0.18, 0.07), (sx, -0.06, 0.995), "M_Steel_Dark", bevel=0.02))
        p.append(add_box(f"MonHousing{s}", (mw, 0.42, mh), (sx, -0.075, mz), "M_Steel_Dark", rot=(lean, 0, 0), bevel=0.042))
        p.append(add_box(f"MonBezel{s}", (mw - 0.075, 0.045, mh - 0.07), (sx, -0.075 + 0.207, mz + 0.02), "M_Black", rot=(lean, 0, 0), bevel=0.022))
        p.append(add_box(f"Screen{s}", (mw - 0.165, 0.03, mh - 0.16), (sx, -0.075 + 0.232, mz + 0.028), "Screen", rot=(lean, 0, 0), bevel=0.014))
        # UI blocks
        sw = mw - 0.19
        for k, (dy, dz, frac, xoff) in enumerate(((0.085, 0.0, 0.72, -0.03), (0.02, 0.0, 0.50, -0.10), (-0.045, 0.0, 0.62, -0.06))):
            p.append(add_box(f"Ui{s}_{k}", (sw * frac, 0.012, 0.026), (sx + xoff, -0.075 + 0.250, mz + 0.028 + dy + 0.01),
                             "M_Black", rot=(lean, 0, 0), bevel=0.004))
        p.append(add_sphere(f"MonLed{s}", 0.012, (sx + mw * 0.36, -0.075 + 0.238, mz - mh * 0.36), "E_Green", subdiv=1))
        for k, kx in enumerate((mw * 0.30, mw * 0.39)):
            p.append(add_cyl(f"MonKnob{s}_{k}", 0.018, 0.026, (sx + kx, -0.075 + 0.236, mz - mh * 0.42 - k * 0.06), "M_Steel_Light",
                             rot=(PI * 0.5 + lean, 0, 0), segs=8))
        for k in range(3):
            p.append(add_box(f"MonRearVent{s}_{k}", (mw - 0.22, 0.02, 0.022), (sx, -0.075 - 0.215, mz - 0.06 + k * 0.05), "M_Black", bevel=0.005))
    # central antenna + cable loops
    p.append(add_cyl("Mast", 0.014, 0.34, (0.0, -0.16, 1.58), "M_Steel_Light", segs=6)) if False else None
    p.append(add_cyl("MastBase", 0.035, 0.05, (-0.26, -0.22, 1.445), "M_Steel_Dark", segs=8))
    p.append(add_cyl("Mast", 0.012, 0.20, (-0.26, -0.22, 1.565), "M_Steel_Light", segs=6))
    p.append(add_sphere("MastTip", 0.02, (-0.26, -0.22, 1.67), "E_Amber", subdiv=1))
    for k, x in enumerate((-0.42, -0.2, 0.16, 0.42)):
        p.append(add_tube(f"TopCable{k}", [(x, -0.14, 1.44), (x + 0.02, -0.30, 1.46), (x + 0.04, -0.40, 1.38),
                                           (x + 0.04, -0.42, 1.20), (x + 0.02, -0.38, 1.0)], 0.024, "M_Rubber", sides=8, samples=4))
    # side equipment racks
    for s in (-1.0, 1.0):
        rx = s * 1.145
        p.append(add_box(f"SideRack{s}", (0.24, 0.56, 0.90), (rx, -0.04, 0.55), "M_Steel_Dark", bevel=0.025))
        p.append(add_box(f"SideRackBase{s}", (0.26, 0.60, 0.07), (rx, -0.04, 0.08), "M_Steel", bevel=0.014))
        p.append(add_box(f"SideRackTop{s}", (0.22, 0.50, 0.08), (rx, -0.04, 1.045), "M_Teal_Paint", bevel=0.02))
        for k in range(6):
            z = 0.26 + k * 0.125
            p.append(add_box(f"RackUnit{s}_{k}", (0.20, 0.035, 0.10), (rx, 0.255, z), "M_Steel" if k % 2 else "M_Black", bevel=0.012))
            for j in range(3):
                m = ["E_Cyan", "M_Black", "E_Green", "M_Steel_Light", "E_Amber", "M_Black", "M_Steel_Light", "E_Red"][
                    (k * 2 + j + (2 if s < 0 else 0)) % 8]
                p.append(add_box(f"RackLed{s}_{k}_{j}", (0.024, 0.014, 0.022), (rx - 0.055 + j * 0.04, 0.276, z + 0.012), m, bevel=0.004))
            p.append(add_box(f"RackStrip{s}_{k}", (0.075, 0.012, 0.02), (rx + s * -0.045 + 0.0, 0.276, z - 0.02), "E_Cyan", bevel=0.004)) if False else None
        p.append(add_box(f"RackHandle{s}", (0.022, 0.035, 0.22), (rx + s * -0.06, 0.278, 0.64), "M_Steel_Light", bevel=0.008))
    # rear vent panel
    p.append(add_box("RearPanel", (1.9, 0.04, 0.44), (0, -0.385, 0.44), "M_Steel", bevel=0.02))
    for i in range(4):
        p.append(add_box(f"RearVent{i}", (1.5, 0.02, 0.03), (0, -0.41, 0.32 + i * 0.07), "M_Black", bevel=0.008))
    # --- abandoned bunker dress: moss on the base and right monitor, rust drips, tape, slime puddle
    p.append(add_clump("BankMossL", (-0.98, 0.34, 0.14), (0.24, 0.16, 0.09), "M_Moss_Dark", seed=321, blobs=4))
    p.append(add_clump("BankMossR", (0.72, 0.32, 0.14), (0.20, 0.15, 0.08), "M_Moss", seed=326, blobs=3))
    p.append(add_clump("BankMossTop", (0.74, -0.05, 1.378), (0.26, 0.20, 0.035), "M_Moss_Dark", seed=322, blobs=4))
    p.append(add_clump("BankRustTop", (-0.74, 0.02, 1.372), (0.22, 0.18, 0.03), "M_Rust", seed=327, blobs=3))
    p.append(add_streak("BankRustA", (-0.58, 0.334, 0.62), 0.28, width=0.06, thick=0.024, mat="M_Rust", seed=323))
    p.append(add_streak("BankRustB", (0.62, 0.33, 0.60), 0.22, width=0.05, thick=0.022, mat="M_Rust_Dark", seed=324))
    p.append(add_streak("BankRustC", (0.06, 0.334, 0.48), 0.24, width=0.055, thick=0.022, mat="M_Rust", seed=328))
    p.append(add_box("BankTape", (0.30, 0.03, 0.055), (-0.22, 0.332, 0.25), "M_Khaki", rot=(0.0, 0.04, 0.0), bevel=0.008))
    p.append(add_puddle("BankPuddle", (-0.12, 0.46, 0.004), 0.48, 0.15, "M_Slime", seed=325))
    join(p, "Hub_Console_Bank", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def build():
    return {
        "hub_signal_dish": _hub_signal_dish(),
        "hub_generator": _hub_generator(),
        "hub_console_bank": _hub_console_bank(),
    }
