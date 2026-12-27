"""Old analog hardware builders (1970s-80s military / industrial bunker consoles).

Imported by assets_facility.py and assets_hub.py for:
  terminal_hub, terminal_vending, console_coop, supply_cache, override_panel,
  hub_console_bank, desk_terminal, server_rack

Every builder resets the asset, joins under the same primary node name, keeps the same origin/pivot
convention and keeps the material names referenced by runtime code (Screen, E_White, E_Cyan, E_Amber,
E_Teal, E_Red, E_Green, ...) so ArtLibrary tinting / ArtMaterials.restyle keep working unchanged.
"""
import math

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_puddle, add_sphere, add_streak, add_torus,
                     add_tube, bolts, finish_asset, join, parent_to, reset)
from old_hw import (coil_cord, crt, front_handle, gauge, handset, key_bank, knob, lamp, louvers, panel_rivets,
                    pn, rect_rivets, rivet_list, rx, sevenseg, side_handle, spread, stencil_row, tape_reel, toggle,
                    toggle_guard)


# ---------------------------------------------------------------------------
# local helpers
# ---------------------------------------------------------------------------

def _paint_hazard(parts, name, c, ang, x0, x1, dz, dy, n=8, w=0.046, h=0.12, thick=0.012, mat="M_Amber", tilt=0.62):
    """Faded painted diagonal hazard stripes on a panel (x from x0..x1, centred at local dz/dy)."""
    step = (x1 - x0) / float(n)
    for i in range(n):
        x = x0 + (i + 0.5) * step
        parts.append(add_box(f"{name}{i}", (w, thick, h), pn(c, ang, x, dy, dz), mat, rot=(ang, tilt, 0.0), bevel=0.004))


def _chip(parts, name, loc, size, mat="M_Bare", seed=1, blobs=2, rot=(0.0, 0.0, 0.0)):
    parts.append(add_clump(name, loc, size, mat, seed=seed, blobs=blobs, rot=rot))


def _drip(parts, name, top, length, width=0.045, thick=0.018, mat="M_Rust", seed=1):
    parts.append(add_streak(name, top, length, width=width, thick=thick, mat=mat, seed=seed))


def _label_bar(parts, name, c, ang, x, dz, w=0.10, h=0.022, dy=0.0, mat="M_White"):
    parts.append(add_box(name, (w, 0.007, h), pn(c, ang, x, dy, dz), mat, rot=(ang, 0.0, 0.0), bevel=0.0))


def _dial_marks(parts, name, pt, ang, r, rolls=(-0.7, 0.0, 0.7), mat="M_White"):
    for k, rl in enumerate(rolls):
        parts.append(add_box(f"{name}_{k}", (0.006, 0.006, 0.012), pn(pt, ang, math.sin(rl) * r * 1.5, 0.004, math.cos(rl) * r * 1.5),
                             mat, rot=(ang, rl, 0.0), bevel=0.0))


# ---------------------------------------------------------------------------
# terminal_hub - heavy riveted gunmetal / olive-drab steel cabinet, thick CRT, mechanical keys
# ---------------------------------------------------------------------------

def build_terminal_hub():
    reset("terminal_hub", meta={
        "category": "facility_kit",
        "description": "Old 1970s run-down bunker terminal kiosk: heavy riveted gunmetal / olive-drab "
                       "steel cabinet with a bolted service door (louver vent, stencilled plate, latch, "
                       "hinges, rust streaks), chunky mechanical keyboard with raised ivory keycaps, bat "
                       "toggles, bakelite knobs, analog gauges, small amber/red indicator lamps, thick "
                       "rounded-bezel CRT with deep dark glass and dim phosphor 'Screen', sun hood, "
                       "caged amber warning lamp and a side-hung bakelite telephone handset with coiled "
                       "cord. ~1.26 x 0.80 x 1.73 m, front -Z, origin floor centre.",
        "notes": "Tint/replace material 'Screen' for terminal state; E_Amber = caged lamp + tiny lamps, "
                 "E_Red/E_Green tiny panel lamps. Painted hazard band is M_Amber paint, not an emitter.",
    })
    p = []
    # ---- heavy skid base -------------------------------------------------
    p.append(add_box("BasePlate", (1.14, 0.76, 0.08), (0.0, -0.02, 0.04), "M_Steel_Dark", bevel=0.020))
    p.append(add_box("Kick", (1.02, 0.66, 0.075), (0.0, -0.04, 0.105), "M_Black", bevel=0.016))
    p.append(bolts("AnchorBolts", [(-0.51, 0.32, 0.085), (0.51, 0.32, 0.085), (-0.51, -0.34, 0.085), (0.51, -0.34, 0.085)], "Z",
                   radius=0.022, height=0.022, material="M_Bare"))
    p.append(add_box("HazardBacking", (0.80, 0.016, 0.065), (0.0, 0.300, 0.105), "M_Black", bevel=0.006))
    _paint_hazard(p, "Hazard", (0.0, 0.310, 0.0), 0.0, -0.40, 0.40, 0.105, 0.0, n=8, w=0.044, h=0.056, thick=0.010)
    # ---- cabinet ---------------------------------------------------------
    p.append(add_box("Cabinet", (1.04, 0.68, 0.74), (0.0, -0.03, 0.50), "M_Olive_Drab", bevel=0.030))
    p.append(add_box("CabinetTop", (1.10, 0.74, 0.05), (0.0, -0.03, 0.885), "M_Gunmetal", bevel=0.016))
    p.append(add_box("CabinetSeamL", (0.022, 0.014, 0.72), (-0.505, 0.292, 0.50), "M_Steel_Light", bevel=0.004))
    p.append(add_box("CabinetSeamR", (0.022, 0.014, 0.72), (0.505, 0.292, 0.50), "M_Steel_Light", bevel=0.004))
    # bolted front service door
    sd_c = (0.0, 0.352, 0.50)
    p.append(add_box("ServiceDoor", (0.86, 0.042, 0.56), (0.0, 0.332, 0.50), "M_Olive", bevel=0.020))
    rect_rivets(p, "DoorRivets", sd_c, 0.0, 0.86, 0.56, nx=6, nz=4, dy=0.0, radius=0.010, height=0.013, inset=0.034)
    # louver vent on the left of the door
    louvers(p, "DoorVent", (0.0, 0.352, 0.355), 0.0, 0.40, 0.23, slats=5, dy=0.004, depth=0.036, frame="M_Steel_Dark",
            slat="M_Gunmetal_Light", backing="M_Black", bar=0.020, tilt=0.55, rivets=True)
    # stencil plate + faux lettering on the right of the door
    sc = (0.215, 0.352, 0.60)
    p.append(add_box("StencilPlate", (0.30, 0.016, 0.115), pn(sc, 0.0, 0.0, 0.004, 0.0), "M_Steel_Dark", bevel=0.008))
    p.append(bolts("StencilBolts", [pn(sc, 0.0, -0.132, 0.014, -0.042), pn(sc, 0.0, 0.132, 0.014, 0.042)], "Y", radius=0.008, height=0.010, material="M_Bare"))
    stencil_row(p, "StencilA", sc, 0.0, 0.014, -0.115, 0.022, [(0.0, 0.024), (0.036, 0.016), (0.068, 0.022), (0.100, 0.014), (0.130, 0.022), (0.176, 0.018)])
    stencil_row(p, "StencilB", sc, 0.0, 0.014, -0.115, -0.022, [(0.0, 0.05), (0.068, 0.018), (0.100, 0.040), (0.156, 0.022), (0.190, 0.034)], h=0.014)
    # drop latch + hinges
    p.append(add_box("LatchPlate", (0.055, 0.020, 0.15), (0.398, 0.360, 0.50), "M_Steel_Dark", bevel=0.008))
    p.append(add_box("LatchLever", (0.036, 0.034, 0.11), (0.404, 0.384, 0.495), "M_Steel_Light", rot=(0.0, 0.22, 0.0), bevel=0.010))
    p.append(add_box("LatchStrike", (0.05, 0.03, 0.06), (0.398, 0.352, 0.60), "M_Gunmetal_Light", bevel=0.008))
    for k, hz in enumerate((0.32, 0.50, 0.68)):
        p.append(add_cyl(f"Hinge{k}", 0.020, 0.115, (-0.448, 0.345, hz), "M_Gunmetal_Light", segs=8, bevel=0.004))
        p.append(add_box(f"HingeBrA{k}", (0.045, 0.022, 0.05), (-0.452, 0.346, hz - 0.04), "M_Steel_Dark", bevel=0.005))
        p.append(add_box(f"HingeBrB{k}", (0.045, 0.022, 0.05), (-0.452, 0.346, hz + 0.04), "M_Steel_Dark", bevel=0.005))
    # dented riveted patch plate
    pp = pn(sc, 0.0, -0.27, 0.010, -0.155)
    p.append(add_box("PatchPlate", (0.15, 0.012, 0.095), pp, "M_Gunmetal", rot=(0.035, 0.0, 0.10), bevel=0.006))
    p.append(bolts("PatchBolts", [pn(sc, 0.0, -0.333, 0.018, -0.198), pn(sc, 0.0, -0.207, 0.018, -0.112)], "Y", radius=0.008, height=0.010, material="M_Bare"))
    # side armour plates, handles and vents
    for s in (-1.0, 1.0):
        p.append(add_box(f"SideArmor{s}", (0.035, 0.54, 0.58), (s * 0.53, -0.03, 0.50), "M_Gunmetal", bevel=0.016))
        p.append(bolts(f"SideBolts{s}", [(s * 0.549, y, z) for y in (-0.235, 0.175) for z in (0.25, 0.50, 0.75)], "X",
                       radius=0.011, height=0.014, material="M_Bare"))
        for k in range(4):
            p.append(add_box(f"SideVent{s}_{k}", (0.016, 0.30, 0.022), (s * 0.551, -0.03, 0.30 + k * 0.042), "M_Black", bevel=0.0))
    side_handle(p, "HandleL", -0.5475, -0.05, 0.42, 0.60, direction=-1.0, standoff=0.045, r=0.013)
    side_handle(p, "HandleR", 0.5475, -0.14, 0.40, 0.58, direction=1.0, standoff=0.045, r=0.013)
    # ---- slanted control deck + chunky mechanical keyboard ---------------
    ang = -0.34
    dc = (0.0, 0.13, 0.955)
    p.append(add_box("Deck", (1.10, 0.42, 0.075), dc, "M_Gunmetal", rot=(ang, 0.0, 0.0), bevel=0.022))
    p.append(add_box("DeckTop", (1.02, 0.34, 0.020), pn(dc, ang, 0.0, 0.046, 0.0), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.012))
    p.append(add_box("DeckLip", (1.12, 0.045, 0.060), pn(dc, ang, 0.0, 0.208, -0.034), "M_Steel_Light", rot=(ang, 0.0, 0.0), bevel=0.014))
    p.append(bolts("DeckLipBolts", [pn(dc, ang, x, 0.228, -0.034) for x in spread(-0.50, 0.50, 9)], "Y", radius=0.009, height=0.012, material="M_Bare"))
    kc = (-0.21, dc[1], dc[2])
    key_bank(p, "Key", kc, ang, 10, 4, 0.046, 0.045, dy=0.056, dz=0.0, keys="M_White", alt="M_Steel_Dark",
             alt_idx=(0, 1, 8, 9, 18, 27, 36, 37), ambers=(14, 35), key_size=(0.034, 0.024, 0.031), slab=0.030,
             slab_mat="M_Steel_Dark", slab_pad=(0.028, 0.022), bevel=0.003)
    # right-hand control cluster: toggles, knobs, gauges, lamps
    rc_x = 0.33
    p.append(add_box("TogglePlate", (0.30, 0.016, 0.070), pn(dc, ang, rc_x, 0.058, 0.110), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.008))
    for k, xo in enumerate((-0.105, -0.045, 0.015, 0.075)):
        toggle(p, f"Toggle{k}", pn(dc, ang, rc_x + xo, 0.068, 0.110), ang, up=(k % 2 == 0), s=1.05)
    for k, xo in enumerate((rc_x - 0.085, rc_x - 0.005)):
        knob(p, f"Knob{k}", pn(dc, ang, xo, 0.058, 0.025), ang, r=0.031, depth=0.036, body="M_Rubber", cap="M_Steel_Light", roll=0.5 - k * 0.9)
    knob(p, "Knob2", pn(dc, ang, rc_x + 0.075, 0.058, 0.025), ang, r=0.022, depth=0.030, body="M_Black", cap="M_Steel_Light", roll=0.3)
    gauge(p, "Gauge0", pn(dc, ang, rc_x - 0.070, 0.056, -0.085), ang, r=0.043, roll=0.55)
    gauge(p, "Gauge1", pn(dc, ang, rc_x + 0.065, 0.056, -0.085), ang, r=0.037, roll=-0.45)
    for k, (xo, mat) in enumerate(((-0.10, "E_Amber"), (-0.04, "E_Red"), (0.02, "E_Green"))):
        lamp(p, f"DeckLamp{k}", pn(dc, ang, rc_x + xo, 0.056, 0.163), ang, r=0.010, mat=mat)
    # ---- thick-bezel CRT housing -----------------------------------------
    lean = 0.10
    hc = (0.0, -0.07, 1.275)
    p.append(add_box("ScreenHousing", (0.98, 0.40, 0.62), hc, "M_Gunmetal", rot=(lean, 0.0, 0.0), bevel=0.035))
    for s in (-1.0, 1.0):
        p.append(add_box(f"HousingCheek{s}", (0.035, 0.31, 0.50), pn(hc, lean, s * 0.500, 0.015, 0.0), "M_Olive_Drab", rot=(lean, 0.0, 0.0), bevel=0.014))
        p.append(bolts(f"CheekBolts{s}", [(s * 0.524, hc[1] + 0.055, 1.16), (s * 0.524, hc[1] + 0.030, 1.31), (s * 0.524, hc[1] + 0.015, 1.45)], "X",
                       radius=0.011, height=0.014, material="M_Bare"))
    p.append(add_box("HousingTop", (1.02, 0.42, 0.038), (0.0, hc[1] - 0.025, 1.596), "M_Gunmetal", rot=(lean, 0.0, 0.0), bevel=0.014))
    c_crt = pn(hc, lean, 0.0, 0.0, 0.035)
    crt(p, "Crt", c_crt, lean, 0.78, 0.43, bar=0.062, depth=0.058, dy=0.204, bezel="M_Steel_Light",
        inner="M_Steel_Dark", glass="M_DarkGlass", screen="Screen", screen_inset=0.030, ui_rows=3, rivets=True,
        corner=True, hood=True, hood_mat="M_Gunmetal")
    # switch / lamp strip under the CRT on the housing face
    p.append(add_box("CrtControlPlate", (0.72, 0.016, 0.070), pn(hc, lean, 0.0, 0.190, -0.248), "M_Steel_Dark", rot=(lean, 0.0, 0.0), bevel=0.008))
    p.append(bolts("CrtPlateBolts", [pn(hc, lean, x, 0.200, -0.248) for x in (-0.345, 0.345)], "Y", radius=0.009, height=0.011, material="M_Bare"))
    for k, xo in enumerate((-0.295, -0.215, -0.135, -0.055)):
        toggle(p, f"CrtToggle{k}", pn(hc, lean, xo, 0.196, -0.248), lean, up=(k % 2 == 0), s=1.0)
    for k, (xo, mat) in enumerate(((0.110, "E_Amber"), (0.190, "E_Red"), (0.270, "E_Green"))):
        lamp(p, f"CrtLamp{k}", pn(hc, lean, xo, 0.196, -0.246), lean, r=0.011, mat=mat)
    p.append(add_box("CrtBrandBar", (0.20, 0.006, 0.018), pn(hc, lean, 0.0, 0.196, -0.288), "M_White", rot=(lean, 0.0, 0.0), bevel=0.0))
    # caged amber warning lamp on the top right (old rotating-beacon style, static)
    p.append(add_cyl("BeaconBase", 0.062, 0.052, (0.355, -0.10, 1.638), "M_Steel_Dark", segs=12, bevel=0.010))
    p.append(add_cyl("BeaconNeck", 0.040, 0.030, (0.355, -0.10, 1.676), "M_Gunmetal_Light", segs=10, bevel=0.006))
    p.append(add_sphere("BeaconDome", 0.047, (0.355, -0.10, 1.700), "E_Amber", scale=(1.0, 1.0, 1.06), subdiv=2))
    p.append(add_torus("BeaconCageA", 0.055, 0.007, (0.355, -0.10, 1.700), "M_Steel_Dark", major_segs=14, minor_segs=4))
    p.append(add_torus("BeaconCageB", 0.055, 0.007, (0.355, -0.10, 1.700), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), major_segs=14, minor_segs=4))
    p.append(add_cyl("BeaconCageTop", 0.050, 0.010, (0.355, -0.10, 1.748), "M_Steel_Dark", segs=12))
    # ---- side-hung bakelite field telephone handset + coiled cord ---------
    p.append(add_box("HandsetCradle", (0.024, 0.13, 0.36), (0.505, -0.02, 1.200), "M_Steel_Dark", bevel=0.010))
    handset(p, "Handset", (0.555, -0.02, 1.200), scale=0.92, mat="M_Black", cap="M_Steel_Dark")
    for k, dz in enumerate((-0.085, 0.085, 0.165)):
        p.append(add_box(f"CradleHook{k}", (0.045, 0.045, 0.022), (0.528, -0.02, 1.200 + dz), "M_Gunmetal_Light", bevel=0.006))
    coil_cord(p, "HandsetCord", (0.560, -0.02, 1.040), (0.548, 0.14, 0.74), turns=5, coil_r=0.024, tube_r=0.007, mat="M_Rubber", phase=0.4)
    p.append(add_box("CordSocket", (0.035, 0.07, 0.09), (0.540, 0.15, 0.715), "M_Steel_Dark", bevel=0.010))
    # ---- back panel, cable bundle, vents ---------------------------------
    p.append(add_box("BackPanel", (0.86, 0.03, 0.56), (0.0, -0.385, 0.50), "M_Gunmetal", bevel=0.016))
    louvers(p, "BackVent", (0.0, -0.402, 0.50), PI, 0.50, 0.30, slats=5, dy=0.0, depth=0.03, frame="M_Steel_Dark",
            slat="M_Steel", backing="M_Black", bar=0.018, tilt=0.5)
    p.append(add_tube("BackCableA", [(0.18, -0.06, 1.44), (0.24, -0.30, 1.46), (0.30, -0.40, 1.20), (0.28, -0.40, 0.84), (0.24, -0.36, 0.70)], 0.028, "M_Rubber", sides=8, samples=4))
    p.append(add_tube("BackCableB", [(-0.18, -0.06, 1.44), (-0.26, -0.30, 1.44), (-0.32, -0.40, 1.18), (-0.30, -0.40, 0.82), (-0.24, -0.36, 0.68)], 0.024, "M_Rubber", sides=8, samples=4))
    # ---- bunker weathering: rust drips, chipped paint, moss, tape --------
    p.append(add_clump("BaseMossL", (-0.42, 0.28, 0.085), (0.24, 0.18, 0.075), "M_Moss_Dark", seed=41, blobs=4))
    p.append(add_clump("BaseMossR", (0.44, -0.24, 0.085), (0.18, 0.22, 0.06), "M_Moss", seed=42, blobs=3))
    _drip(p, "DoorRustA", (-0.375, 0.356, 0.60), 0.24, width=0.045, thick=0.018, mat="M_Rust", seed=43)
    _drip(p, "DoorRustB", (0.24, 0.356, 0.535), 0.20, width=0.050, thick=0.018, mat="M_Rust_Dark", seed=44)
    _drip(p, "VentRust", (-0.30, 0.354, 0.245), 0.10, width=0.05, thick=0.016, mat="M_Rust", seed=45)
    _drip(p, "HoodRust", (-0.30, 0.255, 1.52), 0.14, width=0.04, thick=0.016, mat="M_Rust_Dark", seed=46)
    _chip(p, "ChipCornerL", (-0.53, 0.26, 0.86), (0.06, 0.05, 0.08), "M_Bare", seed=47, blobs=2)
    _chip(p, "ChipDoorEdge", (0.43, 0.356, 0.30), (0.035, 0.015, 0.10), "M_Bare", seed=48, blobs=2)
    _chip(p, "ChipHousing", (0.46, 0.11, 1.52), (0.06, 0.04, 0.06), "M_Bare", seed=49, blobs=2)
    _chip(p, "ChipDeckLip", (-0.46, 0.35, 0.905), (0.07, 0.03, 0.035), "M_Steel_Light", seed=50, blobs=2)
    _chip(p, "SideLichen", (0.552, -0.20, 0.88), (0.02, 0.10, 0.06), "M_Lichen", seed=51, blobs=2)
    p.append(add_box("HoodTape", (0.20, 0.02, 0.04), (-0.25, 0.225, 1.575), "M_Khaki", rot=(lean, 0.10, 0.0), bevel=0.006))
    p.append(add_box("DoorNote", (0.085, 0.006, 0.06), pn(sd_c, 0.0, -0.215, 0.024, 0.035), "M_Sheet", rot=(0.0, 0.0, -0.08), bevel=0.0))
    join(p, "Terminal_Hub", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# terminal_vending - old military stamped-steel supply dispenser (locker-style cabinet)
# ---------------------------------------------------------------------------

def build_terminal_vending():
    reset("terminal_vending", meta={
        "category": "facility_kit",
        "description": "Old military supply dispenser: heavy riveted stamped-steel locker-style cabinet in "
                       "worn drab olive paint with a hinged stamped door, thick-bezel recessed CRT ('Screen') "
                       "with dim phosphor rows, amber 7-segment price read-out, ration-card reader plate, "
                       "row of chunky bakelite selection buttons, louvered vents, hinged delivery hatch, "
                       "painted hazard band, stencil plates, side louvres, rear compressor bulge and power "
                       "cable. ~1.04 x 0.97 x 1.97 m, front -Z, origin floor centre.",
        "notes": "Runtime replaces 'Screen' (CRT) and 'E_White' (tiny hooded back-light strip under the header). "
                 "E_Amber = 7-seg digits + reader indicator + lamps, E_Green/E_Red = tiny panel lamps.",
    })
    p = []
    # ---- skid + cabinet ---------------------------------------------------
    p.append(add_box("BaseSkid", (1.04, 0.82, 0.08), (0.0, -0.02, 0.04), "M_Steel_Dark", bevel=0.020))
    for s in (-1.0, 1.0):
        p.append(add_box(f"SkidRail{s}", (0.13, 0.84, 0.035), (s * 0.37, -0.02, 0.0175), "M_Rubber", bevel=0.008))
    p.append(bolts("SkidBolts", [(-0.48, 0.35, 0.078), (0.48, 0.35, 0.078), (-0.48, -0.39, 0.078), (0.48, -0.39, 0.078)], "Z",
                   radius=0.022, height=0.020, material="M_Bare"))
    p.append(add_box("Cabinet", (0.98, 0.76, 1.80), (0.0, -0.02, 0.98), "M_Olive_Drab", bevel=0.035))
    p.append(add_box("TopCap", (1.02, 0.80, 0.07), (0.0, -0.02, 1.905), "M_Gunmetal", bevel=0.028))
    p.append(add_box("TopVentBox", (0.46, 0.36, 0.045), (-0.10, -0.14, 1.955), "M_Gunmetal_Light", bevel=0.016))
    for k in range(3):
        p.append(add_box(f"TopVentSlot{k}", (0.36, 0.022, 0.014), (-0.10, -0.26 + k * 0.06, 1.98), "M_Black", bevel=0.0))
    # ---- hinged stamped service door -------------------------------------
    dcp = (0.0, 0.408, 1.00)            # door front plane reference (x, y, z)
    p.append(add_box("ServiceDoor", (0.90, 0.050, 1.62), (0.0, 0.382, 1.00), "M_Olive", bevel=0.028))
    p.append(add_box("DoorEdgeL", (0.028, 0.060, 1.60), (-0.436, 0.386, 1.00), "M_Olive_Drab", bevel=0.010))
    p.append(add_box("DoorEdgeR", (0.028, 0.060, 1.60), (0.436, 0.386, 1.00), "M_Olive_Drab", bevel=0.010))
    rect_rivets(p, "DoorRivets", dcp, 0.0, 0.80, 1.54, nx=3, nz=7, dy=0.0, radius=0.010, height=0.013, inset=0.040)
    for k, hz in enumerate((0.36, 0.98, 1.62)):
        p.append(add_cyl(f"Hinge{k}", 0.026, 0.15, (-0.472, 0.404, hz), "M_Gunmetal_Light", segs=10, bevel=0.006))
        p.append(add_box(f"HingeBrA{k}", (0.052, 0.022, 0.055), (-0.464, 0.398, hz - 0.05), "M_Steel_Dark", bevel=0.006))
        p.append(add_box(f"HingeBrB{k}", (0.052, 0.022, 0.055), (-0.464, 0.398, hz + 0.05), "M_Steel_Dark", bevel=0.006))
    # chunky right-hand latch lever + padlock hasp
    p.append(add_box("LatchPlate", (0.060, 0.022, 0.18), (0.398, 0.412, 1.00), "M_Steel_Dark", bevel=0.008))
    p.append(add_box("LatchLever", (0.040, 0.040, 0.13), (0.406, 0.442, 0.99), "M_Steel_Light", rot=(0.0, 0.24, 0.0), bevel=0.010))
    p.append(add_box("LatchHasp", (0.050, 0.020, 0.08), (0.398, 0.420, 1.10), "M_Gunmetal_Light", bevel=0.006))
    # ---- header stencil plate + tiny hooded lamp strip --------------------
    hdr = (0.0, 0.408, 1.705)
    p.append(add_box("HeaderPlate", (0.80, 0.016, 0.115), pn(hdr, 0.0, 0.0, 0.004, 0.0), "M_Steel_Dark", bevel=0.010))
    p.append(bolts("HeaderBolts", [pn(hdr, 0.0, sx * 0.375, 0.014, sz * 0.042) for sx in (-1, 1) for sz in (-1, 1)], "Y", radius=0.009, height=0.011, material="M_Bare"))
    stencil_row(p, "HeaderStencilA", hdr, 0.0, 0.014, -0.30, 0.022, [(0.0, 0.055), (0.068, 0.022), (0.098, 0.016), (0.125, 0.040), (0.178, 0.018), (0.205, 0.052), (0.270, 0.030), (0.310, 0.018), (0.338, 0.040)], h=0.024)
    stencil_row(p, "HeaderStencilB", hdr, 0.0, 0.014, -0.28, -0.030, [(0.0, 0.09), (0.108, 0.034), (0.152, 0.06), (0.224, 0.022), (0.256, 0.075), (0.345, 0.03)], h=0.014)
    p.append(add_box("HoodLampHousing", (0.36, 0.045, 0.030), pn(hdr, 0.0, 0.0, 0.026, -0.064), "M_Steel_Dark", bevel=0.008))
    p.append(add_box("HoodLamp", (0.30, 0.020, 0.016), pn(hdr, 0.0, 0.0, 0.038, -0.062), "E_White", bevel=0.0))
    # ---- upper zone: thick-bezel CRT (left) + ration-card reader plate (right)
    crt(p, "DispCrt", (-0.190, 0.408, 1.470), 0.0, 0.40, 0.26, bar=0.050, depth=0.055, dy=0.0, bezel="M_Steel_Light",
        inner="M_Steel_Dark", glass="M_DarkGlass", screen="Screen", screen_inset=0.030, ui_rows=2, rivets=True, corner=True)
    # reader plate
    rp = (0.262, 0.408, 1.470)
    p.append(add_box("ReaderPlate", (0.215, 0.026, 0.33), pn(rp, 0.0, 0.0, 0.010, 0.0), "M_Steel_Light", bevel=0.012))
    p.append(bolts("ReaderBolts", [pn(rp, 0.0, sx * 0.088, 0.026, sz * 0.145) for sx in (-1, 1) for sz in (-1, 1)], "Y", radius=0.008, height=0.010, material="M_Bare"))
    p.append(add_box("ReaderSlotRecess", (0.160, 0.012, 0.024), pn(rp, 0.0, 0.0, 0.026, 0.120), "M_Black", bevel=0.004))
    p.append(add_box("ReaderSlotLip", (0.170, 0.016, 0.012), pn(rp, 0.0, 0.0, 0.030, 0.138), "M_Steel_Dark", bevel=0.004))
    p.append(add_box("ReaderSlot", (0.130, 0.008, 0.009), pn(rp, 0.0, 0.0, 0.033, 0.104), "E_Amber", bevel=0.0))
    sevenseg(p, "Price", pn(rp, 0.0, 0.0, 0.024, 0.032), 0.0, digits=3, dw=0.026, dh=0.042, mat="E_Amber", win="M_Black", gap=0.015, bezel="M_Steel_Dark")
    _label_bar(p, "ReaderLabelA", rp, 0.0, 0.0, -0.070, w=0.15, h=0.016, dy=0.026)
    for k, (xo, mat) in enumerate(((-0.048, "M_White"), (0.0, "M_Amber"), (0.048, "M_RedPaint"))):
        p.append(add_box(f"ReaderKey{k}", (0.040, 0.022, 0.034), pn(rp, 0.0, xo, 0.030, -0.120), mat, bevel=0.006))
    lamp(p, "ReaderLampG", pn(rp, 0.0, -0.036, 0.024, -0.152), 0.0, r=0.009, mat="E_Green")
    lamp(p, "ReaderLampR", pn(rp, 0.0, 0.036, 0.024, -0.152), 0.0, r=0.009, mat="E_Red")
    # ---- selection label + button bank -----------------------------------
    stencil_row(p, "SelectLabel", dcp, 0.0, 0.024, -0.24, 0.245, [(0.0, 0.028), (0.040, 0.020), (0.074, 0.028), (0.116, 0.018), (0.148, 0.030), (0.196, 0.022), (0.230, 0.026), (0.270, 0.018), (0.302, 0.028), (0.344, 0.020)], h=0.018)
    p.append(add_box("ButtonBank", (0.74, 0.022, 0.125), pn(dcp, 0.0, 0.0, 0.010, 0.125), "M_Steel_Dark", bevel=0.010))
    bm = ["M_White", "M_White", "M_Amber", "M_White", "M_White", "M_RedPaint"]
    for k, bx in enumerate(spread(-0.300, 0.300, 6)):
        p.append(add_box(f"SelectKey{k}", (0.086, 0.034, 0.064), pn(dcp, 0.0, bx, 0.030, 0.138), bm[k], bevel=0.008))
        _label_bar(p, f"SelectTag{k}", dcp, 0.0, bx, 0.086, w=0.062, h=0.015, dy=0.024)
    p.append(add_box("ButtonLip", (0.78, 0.030, 0.026), pn(dcp, 0.0, 0.0, 0.020, 0.052), "M_Steel_Light", bevel=0.006))
    # ---- delivery hatch (recessed, hinged steel flap) ---------------------
    hc2 = (0.0, 0.408, 0.640)
    p.append(add_box("HatchFrame", (0.52, 0.024, 0.30), pn(hc2, 0.0, 0.0, 0.010, 0.0), "M_Steel_Dark", bevel=0.012))
    p.append(add_box("HatchThroat", (0.44, 0.020, 0.22), pn(hc2, 0.0, 0.0, 0.022, 0.0), "M_Black", bevel=0.006))
    p.append(add_box("HatchFlap", (0.40, 0.030, 0.15), pn(hc2, 0.0, 0.0, 0.040, 0.010), "M_Gunmetal", rot=(0.28, 0.0, 0.0), bevel=0.014))
    p.append(add_box("HatchLip", (0.52, 0.030, 0.028), pn(hc2, 0.0, 0.0, 0.036, 0.140), "M_Steel_Light", bevel=0.008))
    rect_rivets(p, "HatchRivets", hc2, 0.0, 0.52, 0.30, nx=4, nz=3, dy=0.022, radius=0.009, height=0.012, inset=0.035)
    p.append(add_cyl("HatchHinge", 0.018, 0.44, pn(hc2, 0.0, 0.0, 0.028, -0.145), "M_Gunmetal_Light", rot=(0.0, PI * 0.5, 0.0), segs=8, bevel=0.004))
    # ---- lower zone: louver vent + stencil plate + painted hazard band ----
    louvers(p, "LowerVent", (-0.235, 0.408, 0.345), 0.0, 0.34, 0.15, slats=4, dy=0.004, depth=0.034, frame="M_Steel_Dark",
            slat="M_Gunmetal_Light", backing="M_Black", bar=0.018, tilt=0.55, rivets=True)
    lc = (0.200, 0.408, 0.345)
    p.append(add_box("LowerStencilPlate", (0.32, 0.014, 0.105), pn(lc, 0.0, 0.0, 0.004, 0.0), "M_Steel_Dark", bevel=0.008))
    stencil_row(p, "LowerStencilA", lc, 0.0, 0.013, -0.125, 0.022, [(0.0, 0.032), (0.046, 0.020), (0.080, 0.032), (0.130, 0.022), (0.166, 0.034), (0.214, 0.024)], h=0.022)
    stencil_row(p, "LowerStencilB", lc, 0.0, 0.013, -0.125, -0.022, [(0.0, 0.060), (0.080, 0.022), (0.114, 0.046), (0.176, 0.028), (0.214, 0.030)], h=0.014)
    p.append(add_box("HazardBacking", (0.80, 0.012, 0.075), pn(dcp, 0.0, 0.0, 0.004, -0.750), "M_Black", bevel=0.004))
    _paint_hazard(p, "Hazard", dcp, 0.0, -0.37, 0.37, -0.750, 0.010, n=9, w=0.042, h=0.066, thick=0.010)
    # ---- sides: stamped armour plates, ribs, vent louvres ----------------
    for s in (-1.0, 1.0):
        p.append(add_box(f"SideArmor{s}", (0.035, 0.58, 0.90), (s * 0.497, -0.02, 0.62), "M_Gunmetal", bevel=0.016))
        p.append(bolts(f"SideBolts{s}", [(s * 0.517, y, z) for y in (-0.25, 0.21) for z in (0.22, 0.62, 1.02)], "X",
                       radius=0.011, height=0.014, material="M_Bare"))
        for k, ry in enumerate((-0.28, 0.24)):
            p.append(add_box(f"SideRib{s}_{k}", (0.022, 0.042, 0.74), (s * 0.518, ry, 0.69), "M_Olive", bevel=0.006))
        for k in range(5):
            p.append(add_box(f"SideVentFrame{s}_{k}", (0.016, 0.36, 0.030), (s * 0.520, -0.02, 1.24 + k * 0.050), "M_Black", bevel=0.0))
        p.append(add_box(f"SideVentTop{s}", (0.028, 0.40, 0.032), (s * 0.522, -0.02, 1.505), "M_Steel_Dark", bevel=0.006))
        p.append(add_box(f"SideVentBot{s}", (0.028, 0.40, 0.032), (s * 0.522, -0.02, 1.200), "M_Steel_Dark", bevel=0.006))
    # ---- rear compressor bulge + vents + power cable ----------------------
    p.append(add_box("RearBulge", (0.66, 0.10, 0.82), (0.0, -0.42, 0.60), "M_Gunmetal", bevel=0.032))
    for i in range(5):
        p.append(add_box(f"RearVent{i}", (0.48, 0.020, 0.030), (0.0, -0.475, 0.32 + i * 0.062), "M_Black", rot=(0.35, 0.0, 0.0), bevel=0.004))
    p.append(add_tube("PowerCable", [(-0.22, -0.42, 0.25), (-0.31, -0.46, 0.12), (-0.44, -0.48, 0.04), (-0.56, -0.46, 0.025)],
                      0.026, "M_Rubber", sides=8, samples=4))
    p.append(add_tube("RearConduit", [(0.24, -0.46, 0.20), (0.30, -0.47, 0.55), (0.31, -0.46, 0.92), (0.26, -0.40, 1.10)],
                      0.022, "M_Copper", sides=8, samples=4))
    # ---- bunker weathering ------------------------------------------------
    p.append(add_clump("BaseMossL", (-0.40, 0.33, 0.085), (0.21, 0.14, 0.075), "M_Moss_Dark", seed=51, blobs=4))
    p.append(add_clump("BaseMossR", (0.42, -0.20, 0.085), (0.15, 0.22, 0.06), "M_Moss", seed=52, blobs=3))
    _drip(p, "HingeRust", (-0.448, 0.402, 0.34), 0.14, width=0.05, thick=0.018, mat="M_Rust", seed=53)
    _drip(p, "LatchRust", (0.398, 0.404, 1.02), 0.20, width=0.04, thick=0.016, mat="M_Rust_Dark", seed=54)
    _drip(p, "VentRust", (-0.14, 0.406, 0.275), 0.10, width=0.05, thick=0.016, mat="M_Rust", seed=55)
    _drip(p, "HatchRust", (-0.27, 0.404, 0.50), 0.14, width=0.04, thick=0.016, mat="M_Rust_Dark", seed=56)
    _chip(p, "ChipDoorTop", (0.36, 0.406, 1.77), (0.10, 0.016, 0.04), "M_Bare", seed=57, blobs=2)
    _chip(p, "ChipDoorMid", (-0.435, 0.408, 1.04), (0.02, 0.02, 0.12), "M_Bare", seed=58, blobs=2)
    _chip(p, "ChipTopCap", (-0.44, 0.30, 1.905), (0.06, 0.05, 0.035), "M_Bare", seed=59, blobs=2)
    _chip(p, "ChipFlap", (0.16, 0.452, 0.66), (0.08, 0.02, 0.03), "M_Steel_Light", seed=60, blobs=2)
    p.append(add_box("TopTape", (0.24, 0.03, 0.03), (-0.28, 0.28, 1.912), "M_Khaki", rot=(0.0, 0.06, 0.0), bevel=0.006))
    p.append(add_box("DoorNote", (0.09, 0.006, 0.07), pn(dcp, 0.0, 0.19, 0.008, 0.575), "M_Sheet", rot=(0.0, 0.0, 0.10), bevel=0.0))
    join(p, "Terminal_Vending", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# console_coop - old dual-station analog sync console (two recessed CRT tubes)
# ---------------------------------------------------------------------------

def build_console_coop():
    reset("console_coop", meta={
        "category": "facility_kit",
        "description": "Old dual-station syncing console: riveted heavy gunmetal / olive-drab desk pedestal, "
                       "two recessed thick-bezel round-corner CRT tubes ('Screen'), station A (E_Cyan) and "
                       "station B (E_Amber) big mushroom sync push-buttons + ivory paddles + guarded bat "
                       "toggles + bakelite knobs + analog gauges, cast central sync post with caged E_Teal "
                       "orb and small E_White beacon bulb, ribbed conduit, grime/rust/moss. ~1.08 x 0.80 x "
                       "1.47 m, front -Z, origin floor centre.",
        "notes": "Runtime restyle materials: E_Cyan = station A button/lamp, E_Amber = station B button/lamp, "
                 "Screen = both CRT phosphor faces, E_Teal = central sync orb, E_White = top beacon bulb.",
    })
    p = []
    # ---- base + pedestal --------------------------------------------------
    p.append(add_box("BasePlate", (1.12, 0.72, 0.09), (0.0, 0.0, 0.045), "M_Gunmetal", bevel=0.024))
    p.append(add_box("Kick", (1.00, 0.64, 0.060), (0.0, -0.02, 0.105), "M_Black", bevel=0.014))
    p.append(bolts("AnchorBolts", [(-0.50, 0.32, 0.092), (0.50, 0.32, 0.092), (-0.50, -0.34, 0.092), (0.50, -0.34, 0.092)], "Z",
                   radius=0.022, height=0.022, material="M_Bare"))
    p.append(add_box("HazardBacking", (0.46, 0.016, 0.056), (0.0, 0.305, 0.105), "M_Black", bevel=0.004))
    _paint_hazard(p, "Hazard", (0.0, 0.314, 0.0), 0.0, -0.22, 0.22, 0.105, 0.0, n=5, w=0.040, h=0.050, thick=0.010)
    p.append(add_box("PedestalCore", (0.90, 0.58, 0.66), (0.0, -0.02, 0.45), "M_Olive_Drab", bevel=0.030))
    p.append(add_box("CounterTop", (1.00, 0.66, 0.045), (0.0, -0.02, 0.800), "M_Gunmetal", bevel=0.016))
    # bolted front access door + louver + stencil + latch
    pd = (0.0, 0.290, 0.46)
    p.append(add_box("ServiceDoor", (0.82, 0.036, 0.50), (0.0, 0.275, 0.46), "M_Olive", bevel=0.020))
    rect_rivets(p, "DoorRivets", pd, 0.0, 0.82, 0.50, nx=5, nz=4, dy=0.0, radius=0.010, height=0.013, inset=0.034)
    louvers(p, "PedVent", (-0.155, 0.290, 0.32), 0.0, 0.38, 0.17, slats=4, dy=0.004, depth=0.034, frame="M_Steel_Dark",
            slat="M_Gunmetal_Light", backing="M_Black", bar=0.020, tilt=0.55, rivets=True)
    sc = (0.190, 0.290, 0.60)
    p.append(add_box("StencilPlate", (0.28, 0.014, 0.10), pn(sc, 0.0, 0.0, 0.004, 0.0), "M_Steel_Dark", bevel=0.008))
    stencil_row(p, "StencilA", sc, 0.0, 0.013, -0.115, 0.020, [(0.0, 0.030), (0.040, 0.018), (0.072, 0.030), (0.120, 0.022), (0.160, 0.020), (0.196, 0.026)], h=0.022)
    stencil_row(p, "StencilB", sc, 0.0, 0.013, -0.115, -0.020, [(0.0, 0.056), (0.074, 0.020), (0.106, 0.052), (0.174, 0.024), (0.206, 0.020)], h=0.014)
    p.append(add_box("LatchPlate", (0.050, 0.018, 0.13), (0.375, 0.300, 0.46), "M_Steel_Dark", bevel=0.006))
    p.append(add_box("LatchLever", (0.032, 0.030, 0.095), (0.380, 0.320, 0.455), "M_Steel_Light", rot=(0.0, 0.20, 0.0), bevel=0.008))
    for k, hz in enumerate((0.29, 0.46, 0.63)):
        p.append(add_cyl(f"DoorHinge{k}", 0.019, 0.10, (-0.430, 0.292, hz), "M_Gunmetal_Light", segs=8, bevel=0.004))
    # side wings + junction box / conduit
    for s in (-1.0, 1.0):
        p.append(add_box(f"PedestalWing{s}", (0.050, 0.48, 0.58), (s * 0.470, -0.02, 0.45), "M_Gunmetal", bevel=0.018))
        p.append(bolts(f"WingBolts{s}", [(s * 0.497, y, z) for y in (-0.22, 0.18) for z in (0.22, 0.45, 0.68)], "X",
                       radius=0.011, height=0.014, material="M_Bare"))
    p.append(add_box("JunctionBox", (0.10, 0.13, 0.16), (0.470, 0.14, 0.42), "M_Gunmetal_Light", bevel=0.014))
    p.append(add_tube("SideConduit", [(0.52, 0.14, 0.44), (0.56, 0.10, 0.62), (0.55, 0.02, 0.84), (0.46, -0.05, 0.97)], [0.030, 0.030, 0.028, 0.026], "M_Rubber", sides=8, samples=4))
    for k, (cy, cz) in enumerate(((0.555, 0.58), (0.548, 0.72))):
        p.append(add_torus(f"ConduitCollar{k}", 0.034, 0.008, (0.555 - k * 0.006, 0.10 - k * 0.02, cz), "M_Steel_Light", rot=(0.3, 0.0, 0.0), major_segs=12, minor_segs=5))
    # ---- slanted control deck --------------------------------------------
    ang = -0.26
    dc = (0.0, 0.05, 0.915)
    p.append(add_box("Deck", (1.08, 0.60, 0.085), dc, "M_Gunmetal", rot=(ang, 0.0, 0.0), bevel=0.028))
    p.append(add_box("DeckTop", (1.00, 0.48, 0.020), pn(dc, ang, 0.0, 0.048, 0.0), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.012))
    p.append(add_box("DeckLip", (1.10, 0.045, 0.058), pn(dc, ang, 0.0, 0.298, -0.036), "M_Steel_Light", rot=(ang, 0.0, 0.0), bevel=0.014))
    p.append(bolts("DeckLipBolts", [pn(dc, ang, x, 0.318, -0.036) for x in spread(-0.48, 0.48, 9)], "Y", radius=0.009, height=0.012, material="M_Bare"))
    # two identical analog stations (A = E_Cyan, B = E_Amber)
    for s, glow, tag in ((-1.0, "E_Cyan", "A"), (1.0, "E_Amber", "B")):
        xc = s * 0.285
        p.append(add_box(f"StationPlate{tag}", (0.44, 0.016, 0.36), pn(dc, ang, xc, 0.056, 0.005), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.010))
        c_sp = pn(dc, ang, xc, 0.060, 0.005)
        rect_rivets(p, f"StationRiv{tag}", c_sp, ang, 0.42, 0.34, nx=4, nz=3, dy=0.010, radius=0.008, height=0.010, inset=0.022)

        def pt(xo, dz):
            return pn(dc, ang, xc + xo, 0.064, dz)

        # big mushroom sync push-button (station glow material - restyled per instance)
        bp = pt(-0.075, -0.085)
        p.append(add_cyl(f"ButtonCollar{tag}", 0.064, 0.022, pn(bp, ang, 0.0, 0.006, 0.0), "M_Steel_Light", rot=(ang + PI * 0.5, 0.0, 0.0), segs=16, bevel=0.005))
        p.append(add_cyl(f"ButtonRing{tag}", 0.052, 0.012, pn(bp, ang, 0.0, 0.018, 0.0), "M_Black", rot=(ang + PI * 0.5, 0.0, 0.0), segs=16))
        p.append(add_cyl(f"PadGlow{tag}", 0.047, 0.026, pn(bp, ang, 0.0, 0.032, 0.0), glow, rot=(ang + PI * 0.5, 0.0, 0.0), segs=16, bevel=0.006))
        p.append(add_sphere(f"ButtonDome{tag}", 0.036, pn(bp, ang, 0.0, 0.046, 0.0), glow, scale=(1.0, 1.0, 0.72), subdiv=1))
        _label_bar(p, f"ButtonTag{tag}", pn(dc, ang, xc - 0.0, 0.064, 0.0), ang, -0.075, -0.155, w=0.085, h=0.020, dy=0.002)
        # chunky ivory hold paddle + red-off/steel base next to it
        pp2 = pt(0.085, -0.085)
        p.append(add_box(f"PaddleBase{tag}", (0.10, 0.020, 0.15), pn(pp2, ang, 0.0, 0.004, 0.0), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.008))
        p.append(add_box(f"PaddleLever{tag}", (0.060, 0.050, 0.118), pn(pp2, ang, 0.0, 0.034, 0.020), "M_White", rot=(ang - 0.42, 0.0, 0.0), bevel=0.012))
        p.append(add_box(f"PaddleTip{tag}", (0.064, 0.020, 0.022), pn(pp2, ang, 0.0, 0.078, 0.086), "M_Steel_Light", rot=(ang - 0.42, 0.0, 0.0), bevel=0.006))
        # back row: guarded toggles, knob, gauge
        for k, xo in enumerate((-0.045, 0.030)):
            tg = pt(xo, 0.112)
            toggle(p, f"Toggle{tag}{k}", tg, ang, up=(k == 0), s=1.0)
            toggle_guard(p, f"Guard{tag}{k}", tg, ang, w=0.064, h=0.060)
        knob(p, f"Knob{tag}", pt(-0.118, 0.075), ang, r=0.030, depth=0.034, body="M_Rubber", cap="M_Steel_Light", roll=0.6 if s < 0 else -0.5)
        gauge(p, f"Gauge{tag}", pt(0.108, 0.075), ang, r=0.036, roll=0.5 if s < 0 else -0.55)
        _dial_marks(p, f"KnobMarks{tag}", pt(-0.118, 0.075), ang, 0.030, rolls=(-0.6, 0.0, 0.6))
    # ---- rear riser + two recessed round-rect CRT tubes -------------------
    ris = (0.0, -0.205, 1.095)
    ra = 0.16
    p.append(add_box("Riser", (1.00, 0.18, 0.34), ris, "M_Gunmetal", rot=(ra, 0.0, 0.0), bevel=0.030))
    for s, glow, tag in ((-1.0, "E_Cyan", "A"), (1.0, "E_Amber", "B")):
        c_scr = pn(ris, ra, s * 0.285, 0.100, 0.035)
        crt(p, f"Crt{tag}", c_scr, ra, 0.40, 0.255, bar=0.050, depth=0.052, dy=0.000, bezel="M_Steel_Light",
            inner="M_Steel_Dark", glass="M_DarkGlass", screen="Screen", screen_inset=0.030, ui_rows=2, rivets=True, corner=True)
        # channel knob + indicator lamp + tiny gauge strip under each tube
        knob(p, f"ChanKnob{tag}", pn(ris, ra, s * 0.285 - 0.085, 0.104, -0.128), ra, r=0.017, depth=0.022, body="M_Rubber", cap="M_Steel_Light", roll=0.0, segs=10)
        lamp(p, f"StationLamp{tag}", pn(ris, ra, s * 0.285, 0.104, -0.126), ra, r=0.010, mat=glow)
        lamp(p, f"Pilot{tag}", pn(ris, ra, s * 0.285 + 0.085, 0.104, -0.126), ra, r=0.010, mat="E_Green" if s < 0 else "E_Red")
        _label_bar(p, f"RiserTag{tag}", pn(ris, ra, 0.0, 0.0, 0.0), ra, s * 0.285 - 0.015, 0.152, w=0.12, h=0.018, dy=0.100)
    # ---- cast central sync post, caged E_Teal orb, E_White beacon ---------
    p.append(add_box("SyncPost", (0.175, 0.17, 0.30), (0.0, -0.175, 1.255), "M_Gunmetal", rot=(0.08, 0.0, 0.0), bevel=0.026))
    p.append(bolts("SyncPostBolts", [(sx * 0.062, -0.085, 1.265 + sz * 0.095) for sx in (-1, 1) for sz in (-1, 1)], "Y",
                   radius=0.010, height=0.012, material="M_Bare"))
    p.append(add_cyl("SyncCradle", 0.076, 0.070, (0.0, -0.105, 1.375), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=14, bevel=0.010))
    p.append(add_sphere("SyncCore", 0.064, (0.0, -0.052, 1.375), "E_Teal", subdiv=2))
    p.append(add_torus("SyncCageA", 0.075, 0.0065, (0.0, -0.052, 1.375), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), major_segs=18, minor_segs=4))
    p.append(add_torus("SyncCageB", 0.075, 0.0065, (0.0, -0.052, 1.375), "M_Steel_Light", rot=(0.0, 0.0, 0.0), major_segs=18, minor_segs=4))
    p.append(add_torus("SyncCageC", 0.075, 0.0050, (0.0, -0.052, 1.375), "M_Steel_Light", rot=(0.0, PI * 0.5, 0.0), major_segs=18, minor_segs=4))
    for k, a in enumerate((PI * 0.25, PI * 0.75)):
        p.append(add_cyl(f"SyncProng{k}", 0.008, 0.12, (math.cos(a) * 0.09, -0.075, 1.32), "M_Steel_Dark", segs=6))
    # E_White beacon bulb on a small cast cup at the back of the sync post
    p.append(add_cyl("BeaconBase", 0.026, 0.036, (0.0, -0.185, 1.415), "M_Steel_Dark", segs=10, bevel=0.006))
    p.append(add_cyl("BeaconCollar", 0.032, 0.012, (0.0, -0.185, 1.435), "M_Gunmetal_Light", segs=10, bevel=0.003))
    p.append(add_sphere("BeaconDome", 0.026, (0.0, -0.185, 1.450), "E_White", scale=(1.0, 1.0, 1.12), subdiv=2))
    # ---- rear panel, vents, cables ---------------------------------------
    p.append(add_box("RearPanel", (0.68, 0.035, 0.42), (0.0, -0.300, 0.46), "M_Gunmetal", bevel=0.018))
    for i in range(4):
        p.append(add_box(f"RearVent{i}", (0.50, 0.018, 0.030), (0.0, -0.322, 0.36 + i * 0.058), "M_Black", bevel=0.0))
    p.append(add_tube("CableA", [(-0.27, -0.16, 0.86), (-0.36, -0.28, 0.92), (-0.36, -0.33, 1.10), (-0.26, -0.31, 1.14)], 0.028, "M_Rubber", sides=8, samples=4))
    p.append(add_tube("CableB", [(0.27, -0.16, 0.85), (0.37, -0.28, 0.90), (0.38, -0.33, 1.08), (0.27, -0.31, 1.13)], 0.028, "M_Rubber", sides=8, samples=4))
    # ---- bunker weathering ------------------------------------------------
    p.append(add_clump("BaseMossL", (-0.47, 0.25, 0.095), (0.20, 0.15, 0.07), "M_Moss_Dark", seed=61, blobs=4))
    p.append(add_clump("BaseMossR", (0.40, 0.24, 0.095), (0.18, 0.14, 0.06), "M_Moss", seed=62, blobs=3))
    _drip(p, "PedRustA", (0.30, 0.296, 0.72), 0.24, width=0.05, thick=0.018, mat="M_Rust", seed=63)
    _drip(p, "PedRustB", (-0.32, 0.294, 0.68), 0.20, width=0.04, thick=0.018, mat="M_Rust_Dark", seed=64)
    _drip(p, "RiserRust", (0.43, 0.10, 1.24), 0.20, width=0.035, thick=0.016, mat="M_Rust", seed=66)
    _chip(p, "ChipDeckCorner", (0.535, 0.22, 0.985), (0.025, 0.05, 0.05), "M_Bare", seed=67, blobs=2)
    _chip(p, "ChipDoorEdge", (-0.41, 0.296, 0.30), (0.025, 0.015, 0.10), "M_Bare", seed=68, blobs=2)
    p.append(add_box("DeckTape", (0.18, 0.03, 0.045), (-0.36, 0.30, 0.83), "M_Khaki", rot=(0.0, 0.12, 0.1), bevel=0.006))
    p.append(add_box("DoorNote", (0.08, 0.006, 0.06), pn(pd, 0.0, -0.30, 0.022, 0.10), "M_Sheet", rot=(0.0, 0.0, 0.10), bevel=0.0))
    p.append(add_puddle("CoopPuddle", (0.05, 0.42, 0.004), 0.22, 0.09, "M_Slime", seed=65))
    join(p, "Console_Coop", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# supply_cache (two nodes: Cache_Body + hinged Cache_Lid)
# ---------------------------------------------------------------------------

def build_supply_cache():
    reset("supply_cache", meta={
        "category": "facility_kit",
        "description": "Armoured old army supply crate ~1.02 x 0.84 x 0.84 m: olive-drab stamped shell with "
                       "riveted steel strapping, corner guards, two over-centre latches, heavy card-reader "
                       "box (amber beacon lamp, reader slot, chunky keys), painted stencil plates, faded "
                       "hazard chevrons, steel banding over the hinged lid, side grab handles. Nodes: "
                       "Cache_Body (origin floor centre) and Cache_Lid (pivot at rear hinge, Godot "
                       "(0, 0.665, 0.405)).",
        "notes": "Hierarchy: Cache_Body (origin floor centre) -> child Cache_Lid (rear-top hinge pivot Godot "
                 "(0, 0.665, 0.405); parent-relative local transform same value since Cache_Body is at the "
                 "origin). Rotate Cache_Lid.rotation.x to -1.25 rad to open. Beacon E_Amber, reader E_Cyan, "
                 "inner E_Green plate revealed when opened, tiny E_Green lock lamp.",
    })
    body, lid = [], []
    # ---- body -------------------------------------------------------------
    body.append(add_box("Skid", (1.02, 0.80, 0.07), (0.0, 0.0, 0.035), "M_Steel_Dark", bevel=0.020))
    for s in (-1.0, 1.0):
        body.append(add_box(f"SkidRail{s}", (0.13, 0.82, 0.035), (s * 0.36, 0.0, 0.0175), "M_Rubber", bevel=0.008))
    body.append(bolts("SkidBolts", [(sx * 0.47, sy * 0.37, 0.078) for sx in (-1, 1) for sy in (-1, 1)], "Z",
                      radius=0.020, height=0.018, material="M_Bare"))
    body.append(add_box("Shell", (0.94, 0.74, 0.56), (0.0, 0.0, 0.36), "M_Olive_Drab", bevel=0.035))
    # stamped side panels with horizontal ribs + corner guards
    for s in (-1.0, 1.0):
        body.append(add_box(f"SidePanel{s}", (0.030, 0.62, 0.46), (s * 0.478, 0.0, 0.36), "M_Olive", bevel=0.014))
        for k, z in enumerate((0.24, 0.36, 0.48)):
            body.append(add_box(f"SideRib{s}_{k}", (0.020, 0.60, 0.03), (s * 0.492, 0.0, z), "M_Olive_Drab", bevel=0.006))
        body.append(bolts(f"SideRivets{s}", [(s * 0.492, y, z) for y in (-0.285, 0.285) for z in (0.19, 0.53)], "X",
                          radius=0.010, height=0.013, material="M_Bare"))
        for sy in (-1.0, 1.0):
            body.append(add_box(f"CornerPost{s}_{sy}", (0.090, 0.090, 0.58), (s * 0.438, sy * 0.338, 0.36), "M_Gunmetal", bevel=0.020))
            body.append(bolts(f"CornerBolts{s}_{sy}", [(s * 0.438, sy * 0.382, 0.22), (s * 0.438, sy * 0.382, 0.50)], "Y",
                              radius=0.011, height=0.014, material="M_Bare"))
            body.append(bolts(f"CornerSideBolts{s}_{sy}", [(s * 0.483, sy * 0.338, 0.22), (s * 0.483, sy * 0.338, 0.50)], "X",
                              radius=0.011, height=0.014, material="M_Bare"))
    # steel strapping bands (body)
    body.append(add_box("BandLow", (0.99, 0.78, 0.050), (0.0, 0.0, 0.15), "M_Gunmetal", bevel=0.012))
    body.append(add_box("BandHigh", (0.99, 0.78, 0.045), (0.0, 0.0, 0.585), "M_Gunmetal", bevel=0.012))
    bandFrontY = 0.390
    body.append(bolts("BandBolts", [(x, bandFrontY, z) for x in spread(-0.40, 0.40, 6) for z in (0.15, 0.585)], "Y",
                      radius=0.010, height=0.013, material="M_Bare"))
    # vertical front straps
    for x in (-0.36, 0.36):
        body.append(add_box(f"Strap{x}", (0.060, 0.020, 0.50), (x, 0.376, 0.36), "M_Gunmetal", bevel=0.006))
    # ---- heavy card-reader box (front centre) -----------------------------
    lock_c = (0.0, 0.392, 0.405)
    body.append(add_box("LockBox", (0.34, 0.060, 0.27), (0.0, 0.378, 0.405), "M_Gunmetal", bevel=0.024))
    body.append(bolts("LockBoxBolts", [(-0.145, 0.408, 0.290), (0.145, 0.408, 0.290), (-0.145, 0.408, 0.520), (0.145, 0.408, 0.520)], "Y",
                      radius=0.011, height=0.014, material="M_Bare"))
    # raised cast frame around reader face
    body.append(add_box("ReaderFace", (0.18, 0.024, 0.185), (-0.058, 0.412, 0.415), "M_Steel_Dark", bevel=0.014))
    body.append(add_box("ReaderSlotRecess", (0.130, 0.012, 0.024), (-0.058, 0.428, 0.478), "M_Black", bevel=0.004))
    body.append(add_box("ReaderSlotLip", (0.140, 0.014, 0.012), (-0.058, 0.430, 0.497), "M_Steel_Light", bevel=0.004))
    body.append(add_box("ReaderSlot", (0.105, 0.010, 0.008), (-0.058, 0.430, 0.462), "E_Cyan", bevel=0.0))
    body.append(add_box("ReaderScreen", (0.11, 0.012, 0.060), (-0.058, 0.430, 0.395), "Screen", bevel=0.006))
    body.append(add_box("ReaderBarA", (0.075, 0.006, 0.009), (-0.070, 0.438, 0.408), "M_Black", bevel=0.0))
    body.append(add_box("ReaderBarB", (0.045, 0.006, 0.009), (-0.085, 0.438, 0.388), "M_Black", bevel=0.0))
    # amber beacon lamp in a hooded cast housing + tiny lamps
    body.append(add_cyl("BeaconHousing", 0.030, 0.030, (-0.058, 0.428, 0.535), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=10, bevel=0.005))
    body.append(add_sphere("Beacon", 0.021, (-0.058, 0.448, 0.535), "E_Amber", subdiv=2))
    body.append(add_box("BeaconHood", (0.078, 0.020, 0.010), (-0.058, 0.440, 0.558), "M_Gunmetal_Light", bevel=0.003))
    # chunky reader keys (3) + green ready lamp
    for k, (kx, kz, mk) in enumerate(((0.035, 0.356, "M_White"), (0.085, 0.356, "M_White"), (0.060, 0.308, "M_RedPaint"))):
        body.append(add_box(f"ReadKey{k}", (0.042, 0.022, 0.032), (kx, 0.420, kz), mk, bevel=0.006))
    body.append(add_sphere("LockLed", 0.010, (0.050, 0.428, 0.535), "E_Green", subdiv=1))
    body.append(add_sphere("LockLedB", 0.010, (0.082, 0.428, 0.535), "E_Amber", subdiv=1))
    # ---- heavy over-centre latches ---------------------------------------
    for s in (-1.0, 1.0):
        lx = s * 0.295
        body.append(add_box(f"LatchBase{s}", (0.12, 0.026, 0.14), (lx, 0.384, 0.545), "M_Gunmetal", bevel=0.012))
        body.append(add_box(f"LatchArm{s}", (0.070, 0.030, 0.145), (lx, 0.410, 0.590), "M_Steel_Light", rot=(0.10, 0.0, 0.0), bevel=0.010))
        body.append(add_cyl(f"LatchBail{s}", 0.013, 0.11, (lx, 0.418, 0.585), "M_Bare", rot=(0.0, PI * 0.5, 0.0), segs=8))
        body.append(add_box(f"LatchHood{s}", (0.115, 0.030, 0.030), (lx, 0.400, 0.672), "M_Gunmetal_Light", bevel=0.008))
        body.append(bolts(f"LatchBolts{s}", [(lx - 0.045, 0.398, 0.50), (lx + 0.045, 0.398, 0.50)], "Y", radius=0.009, height=0.012, material="M_Bare"))
    # painted hazard chevrons across the lower front + stencil plate
    body.append(add_box("HazardBacking", (0.72, 0.012, 0.085), (0.0, 0.378, 0.235), "M_Black", bevel=0.004))
    _paint_hazard(body, "Hazard", (0.0, 0.386, 0.0), 0.0, -0.34, 0.34, 0.235, 0.0, n=7, w=0.050, h=0.072, thick=0.010)
    st_c = (-0.03, 0.380, 0.0)
    stencil_row(body, "FrontStencilA", st_c, 0.0, 0.0, -0.22, 0.500, [(0.0, 0.030), (0.040, 0.018), (0.070, 0.026), (0.108, 0.020), (0.140, 0.030), (0.182, 0.018)], mat="M_White", h=0.028, thick=0.010)
    # side grab handles
    for s in (-1.0, 1.0):
        side_handle(body, f"SideHandle{s}", s * 0.495, 0.0, 0.29, 0.43, direction=s, standoff=0.046, r=0.014)
    # inner glow plate (visible when the lid opens) + rim
    body.append(add_box("InnerGlow", (0.76, 0.56, 0.020), (0.0, 0.0, 0.636), "E_Green", bevel=0.006))
    body.append(add_box("InnerRim", (0.88, 0.68, 0.030), (0.0, 0.0, 0.632), "M_Gunmetal", bevel=0.010))
    # ---- lid --------------------------------------------------------------
    lid.append(add_box("LidRim", (1.02, 0.84, 0.040), (0.0, 0.0, 0.665), "M_Gunmetal", bevel=0.014))
    lid.append(add_box("LidTop", (0.98, 0.80, 0.100), (0.0, 0.0, 0.725), "M_Olive_Drab", bevel=0.032))
    for x in (-0.31, 0.0, 0.31):
        lid.append(add_box(f"LidStrap{x}", (0.080, 0.82, 0.030), (x, 0.0, 0.785), "M_Gunmetal", bevel=0.008))
        lid.append(bolts(f"LidStrapBolts{x}", [(x - 0.022, y, 0.802) for y in (-0.30, -0.10, 0.10, 0.30)], "Z", radius=0.010, height=0.012, material="M_Bare"))
    # lid front edge hazards + stencil on lid top front
    lid.append(add_box("LidHazardBack", (0.78, 0.012, 0.034), (0.0, 0.432, 0.700), "M_Black", bevel=0.004))
    for i in range(8):
        lid.append(add_box(f"LidHazard{i}", (0.042, 0.014, 0.034), (-0.338 + i * 0.096, 0.438, 0.700), "M_Amber", rot=(0.0, 0.62, 0.0), bevel=0.004))
    stencil_row(lid, "LidStencil", (0.0, 0.11, 0.788), 0.0, 0.004, -0.17, 0.0, [(0.0, 0.034), (0.046, 0.020), (0.080, 0.030), (0.124, 0.022), (0.160, 0.036), (0.210, 0.018), (0.242, 0.030), (0.286, 0.022)], mat="M_White", h=0.034, thick=0.010)
    # top marker lamp/handle block at the front of the lid
    lid.append(add_box("LidPostBlock", (0.30, 0.12, 0.050), (0.0, 0.30, 0.778), "M_Gunmetal", bevel=0.014))
    lid.append(add_box("LidPostSlots", (0.24, 0.07, 0.020), (0.0, 0.30, 0.805), "M_Steel_Light", bevel=0.004))
    for x in (-0.30, 0.30):
        lid.append(add_cyl(f"Hinge{x}", 0.036, 0.14, (x, -0.405, 0.665), "M_Gunmetal_Light", rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.008))
        lid.append(add_box(f"HingeLeaf{x}", (0.11, 0.032, 0.06), (x, -0.395, 0.700), "M_Gunmetal", bevel=0.008))
    # chunky carry handle on lid front
    lid.append(add_box("LidHandleMount", (0.32, 0.060, 0.030), (0.0, 0.390, 0.742), "M_Steel_Dark", bevel=0.010))
    for x in (-0.12, 0.12):
        lid.append(add_box(f"LidHandlePost{x}", (0.035, 0.035, 0.075), (x, 0.438, 0.735), "M_Steel_Dark", bevel=0.008))
    lid.append(add_cyl("LidHandle", 0.019, 0.31, (0.0, 0.452, 0.742), "M_Rubber", rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.006))
    # ---- bunker weathering -------------------------------------------------
    body.append(add_clump("BaseMossL", (-0.43, 0.34, 0.085), (0.20, 0.14, 0.07), "M_Moss_Dark", seed=71, blobs=4))
    body.append(add_clump("BaseMossR", (0.43, -0.25, 0.085), (0.15, 0.22, 0.06), "M_Moss", seed=72, blobs=3))
    _drip(body, "LockRust", (0.150, 0.410, 0.54), 0.16, width=0.035, thick=0.014, mat="M_Rust", seed=73)
    _drip(body, "LatchRust", (-0.295, 0.398, 0.50), 0.12, width=0.045, thick=0.014, mat="M_Rust_Dark", seed=74)
    body.append(add_clump("SkidMud", (0.34, 0.40, 0.055), (0.15, 0.06, 0.06), "M_Rust_Dark", seed=75, blobs=2))
    _chip(body, "ChipShell", (0.46, 0.30, 0.60), (0.03, 0.06, 0.05), "M_Bare", seed=76, blobs=2)
    _chip(body, "ChipLockBox", (-0.165, 0.405, 0.52), (0.02, 0.015, 0.06), "M_Bare", seed=77, blobs=2)
    body.append(add_box("CacheTape", (0.18, 0.024, 0.042), (0.30, 0.392, 0.36), "M_Khaki", rot=(0.0, -0.15, 0.0), bevel=0.006))
    lid.append(add_clump("LidMoss", (-0.30, 0.22, 0.780), (0.20, 0.16, 0.035), "M_Moss_Dark", seed=78, blobs=3))
    _drip(lid, "LidRust", (0.20, 0.405, 0.740), 0.10, width=0.045, thick=0.016, mat="M_Rust", seed=79)
    _chip(lid, "ChipLidEdge", (0.47, 0.28, 0.728), (0.03, 0.08, 0.035), "M_Bare", seed=80, blobs=2)
    body_ob = join(body, "Cache_Body", pivot=(0.0, 0.0, 0.0))
    lid_ob = join(lid, "Cache_Lid", pivot=(0.0, -0.405, 0.665))
    parent_to(lid_ob, body_ob)
    return finish_asset()


# ---------------------------------------------------------------------------
# override_panel - heavy cast-metal override junction box (wall mounted)
# ---------------------------------------------------------------------------

def build_override_panel():
    reset("override_panel", meta={
        "category": "facility_kit",
        "description": "Heavy industrial wall-mounted override junction box 0.48 x 0.86 m, 0.34 m deep. "
                       "Origin on the mounting plane centre (back at Godot z=0, front faces -Z). Cast "
                       "gunmetal housing, thick bolted flanges, riveted backplate, thick-bezel small CRT "
                       "('Screen'), key switch, chunky red knife lever under a flip-up steel safety cover, "
                       "bat toggles, caged amber warning bulb, painted hazard stripes, exposed steel "
                       "conduit and rubber cables running down.",
        "notes": "MTG: place at wall surface + 0.02 m out. 'Screen' hack display, E_Amber beacon + lamp, "
                 "E_White status bulb, E_Red tiny pilot lamp.",
    })
    p = []
    # ---- backplate + mounting ears ---------------------------------------
    p.append(add_box("BackPlate", (0.44, 0.055, 0.70), (0.0, 0.0275, 0.0), "M_Gunmetal", bevel=0.022))
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            p.append(add_box(f"MountEar{sx}_{sz}", (0.085, 0.045, 0.085), (sx * 0.175, 0.0225, sz * 0.295), "M_Gunmetal_Light", bevel=0.014))
    p.append(bolts("MountBolts", [(sx * 0.175, 0.050, sz * 0.295) for sx in (-1, 1) for sz in (-1, 1)], "Y", radius=0.021, height=0.018, material="M_Bare"))
    # ---- cast housing + flanges ------------------------------------------
    p.append(add_box("Housing", (0.36, 0.145, 0.50), (0.0, 0.100, 0.02), "M_Gunmetal", bevel=0.036))
    p.append(add_box("TopFlange", (0.40, 0.165, 0.036), (0.0, 0.100, 0.262), "M_Gunmetal_Light", bevel=0.012))
    p.append(add_box("BottomFlange", (0.40, 0.165, 0.036), (0.0, 0.100, -0.222), "M_Gunmetal_Light", bevel=0.012))
    for s in (-1.0, 1.0):
        p.append(add_box(f"CastRib{s}", (0.028, 0.175, 0.44), (s * 0.170, 0.098, 0.02), "M_Gunmetal_Light", bevel=0.012))
        p.append(bolts(f"FlangeBolts{s}", [(s * 0.150, 0.188, 0.262), (s * 0.150, 0.188, -0.222), (s * 0.090, 0.188, 0.262), (s * 0.090, 0.188, -0.222)], "Y",
                       radius=0.009, height=0.012, material="M_Bare"))
    # painted hazard stripes on both flanges
    p.append(add_box("HazardTopBack", (0.22, 0.012, 0.044), (0.0, 0.186, 0.262), "M_Black", bevel=0.004))
    _paint_hazard(p, "HazardTop", (0.0, 0.194, 0.0), 0.0, -0.105, 0.105, 0.262, 0.0, n=5, w=0.028, h=0.038, thick=0.008)
    p.append(add_box("HazardBotBack", (0.22, 0.012, 0.044), (0.0, 0.186, -0.222), "M_Black", bevel=0.004))
    _paint_hazard(p, "HazardBot", (0.0, 0.194, 0.0), 0.0, -0.105, 0.105, -0.222, 0.0, n=5, w=0.028, h=0.038, thick=0.008)
    # ---- small thick-bezel CRT -------------------------------------------
    crt(p, "Crt", (0.0, 0.1725, 0.155), 0.0, 0.285, 0.160, bar=0.036, depth=0.040, dy=0.0, bezel="M_Steel_Light",
        inner="M_Steel_Dark", glass="M_DarkGlass", screen="Screen", screen_inset=0.024, ui_rows=1, rivets=False, corner=True)
    # ---- control plate: key switch, red knife lever, toggles, lamps -------
    p.append(add_box("ControlPlate", (0.29, 0.020, 0.25), (0.0, 0.182, -0.070), "M_Steel_Dark", bevel=0.012))
    p.append(bolts("ControlBolts", [(sx * 0.125, 0.194, -0.070 + sz * 0.108) for sx in (-1, 1) for sz in (-1, 1)], "Y",
                   radius=0.009, height=0.012, material="M_Bare"))
    # key switch (left)
    kp = (-0.078, 0.192, 0.005)
    p.append(add_cyl("KeyBarrel", 0.032, 0.024, pn(kp, 0.0, 0.0, 0.008, 0.0), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=12, bevel=0.005))
    p.append(add_cyl("KeyCore", 0.021, 0.028, pn(kp, 0.0, 0.0, 0.014, 0.0), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=12))
    p.append(add_box("KeySlot", (0.034, 0.008, 0.008), pn(kp, 0.0, 0.0, 0.030, 0.0), "M_Black", rot=(0.0, 0.55, 0.0), bevel=0.0))
    _dial_marks(p, "KeyMarks", pn(kp, 0.0, 0.0, 0.0, 0.0), 0.0, 0.018, rolls=(-1.0, 0.0, 1.0))
    # chunky red knife lever (right)
    p.append(add_box("LeverBase", (0.070, 0.030, 0.105), (0.078, 0.194, -0.045), "M_Steel_Dark", bevel=0.010))
    p.append(add_box("LeverBlade", (0.034, 0.150, 0.032), (0.078, 0.232, -0.018), "M_RedPaint", rot=(-0.42, 0.0, 0.0), bevel=0.008))
    p.append(add_sphere("LeverKnob", 0.023, (0.078, 0.266, 0.052), "M_Black", subdiv=2))
    p.append(add_cyl("LeverPivot", 0.016, 0.078, (0.078, 0.196, -0.085), "M_Bare", rot=(0.0, PI * 0.5, 0.0), segs=8, bevel=0.004))
    # two bat toggles between/below
    toggle(p, "Toggle0", (0.010, 0.194, -0.095), 0.0, up=True, s=1.0)
    toggle(p, "Toggle1", (0.040, 0.194, -0.095), 0.0, up=False, s=1.0)
    # lamps row along the bottom of the control plate
    lamp(p, "LampWhite", (-0.095, 0.194, -0.165), 0.0, r=0.011, mat="E_White")
    lamp(p, "LampRed", (-0.050, 0.194, -0.165), 0.0, r=0.011, mat="E_Red")
    lamp(p, "LampAmber", (-0.005, 0.194, -0.165), 0.0, r=0.011, mat="E_Amber")
    for k, (lx, lz) in enumerate(((-0.085, -0.138), (-0.040, -0.138))):
        _label_bar(p, f"PanelTag{k}", (0.0, 0.192, 0.0), 0.0, lx + 0.02, lz, w=0.040, h=0.010, dy=0.0)
    # ---- flip-up steel safety cover (opened ~75 deg over the controls) ----
    c_h = (0.0, 0.190, 0.082)
    p.append(add_cyl("CoverHingeL", 0.012, 0.040, (-0.070, 0.190, 0.082), "M_Bare", rot=(0.0, PI * 0.5, 0.0), segs=8))
    p.append(add_cyl("CoverHingeR", 0.012, 0.040, (0.070, 0.190, 0.082), "M_Bare", rot=(0.0, PI * 0.5, 0.0), segs=8))
    p.append(add_cyl("CoverHingePin", 0.006, 0.225, (0.0, 0.190, 0.082), "M_Steel_Dark", rot=(0.0, PI * 0.5, 0.0), segs=6))
    ca = 1.28
    cov_c = pn(c_h, ca, 0.0, 0.0, -0.072)
    p.append(add_box("SafetyCover", (0.215, 0.018, 0.165), cov_c, "M_Gunmetal_Light", rot=(ca, 0.0, 0.0), bevel=0.010))
    p.append(add_box("CoverStripe", (0.19, 0.006, 0.022), pn(c_h, ca, 0.0, 0.012, -0.138), "M_Amber", rot=(ca, 0.0, 0.0), bevel=0.0))
    p.append(add_box("CoverTab", (0.070, 0.022, 0.030), pn(c_h, ca, 0.0, 0.002, -0.162), "M_Steel_Dark", rot=(ca, 0.0, 0.0), bevel=0.006))
    p.append(rivet_list("CoverRivets", [pn(c_h, ca, -0.088, 0.014, -0.026), pn(c_h, ca, 0.088, 0.014, -0.026),
                                        pn(c_h, ca, -0.088, 0.014, -0.110), pn(c_h, ca, 0.088, 0.014, -0.110)], ca, 0.008, 0.011, "M_Bare"))
    # ---- caged amber warning bulb on the top flange -----------------------
    p.append(add_cyl("WarningBase", 0.044, 0.034, (-0.115, 0.100, 0.296), "M_Steel_Dark", segs=12, bevel=0.008))
    p.append(add_cyl("WarningNeck", 0.030, 0.022, (-0.115, 0.100, 0.322), "M_Gunmetal_Light", segs=10, bevel=0.005))
    p.append(add_sphere("WarningBulb", 0.034, (-0.115, 0.100, 0.338), "E_Amber", scale=(1.0, 1.0, 1.08), subdiv=2))
    p.append(add_torus("WarningCageA", 0.041, 0.0065, (-0.115, 0.100, 0.338), "M_Steel_Dark", major_segs=14, minor_segs=4))
    p.append(add_torus("WarningCageB", 0.041, 0.0065, (-0.115, 0.100, 0.338), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), major_segs=14, minor_segs=4))
    # second tiny red pilot on the top flange (right side)
    p.append(add_cyl("TopPilotBase", 0.022, 0.020, (0.115, 0.110, 0.290), "M_Steel_Dark", segs=8, bevel=0.004))
    p.append(add_sphere("TopPilotRed", 0.017, (0.115, 0.110, 0.306), "E_Red", subdiv=1))
    # ---- junction box + conduit + cables below ----------------------------
    p.append(add_box("JunctionBox", (0.115, 0.085, 0.135), (-0.115, 0.058, -0.315), "M_Olive_Drab", bevel=0.020))
    p.append(bolts("JunctionBolts", [(-0.155, 0.102, -0.255), (-0.075, 0.102, -0.255)], "Y", radius=0.009, height=0.012, material="M_Bare"))
    p.append(add_cyl("ConduitDown", 0.026, 0.20, (-0.115, 0.070, -0.35), "M_Gunmetal_Light", segs=10, bevel=0.005))
    p.append(add_cyl("ConduitCollarA", 0.034, 0.030, (-0.115, 0.070, -0.248), "M_Steel_Dark", segs=10, bevel=0.005))
    p.append(add_cyl("ConduitCollarB", 0.034, 0.030, (-0.115, 0.070, -0.435), "M_Steel_Dark", segs=10, bevel=0.005))
    p.append(add_cyl("SideConduit", 0.018, 0.58, (0.190, 0.060, -0.12), "M_Gunmetal_Light", segs=8, bevel=0.004))
    p.append(add_cyl("SideConduitClamp", 0.026, 0.040, (0.190, 0.060, -0.21), "M_Steel_Dark", segs=8, bevel=0.004))
    p.append(add_tube("PanelCable", [(-0.115, 0.070, -0.455), (-0.13, 0.085, -0.47), (-0.19, 0.075, -0.482), (-0.26, 0.060, -0.475)], 0.020, "M_Rubber", sides=6, samples=4))
    p.append(add_tube("PanelCableB", [(0.190, 0.060, -0.41), (0.205, 0.075, -0.45), (0.245, 0.062, -0.478), (0.285, 0.050, -0.475)], 0.016, "M_Rubber", sides=6, samples=3))
    # ---- weathered field panel --------------------------------------------
    _drip(p, "PanelRustA", (-0.115, 0.168, 0.240), 0.16, width=0.038, thick=0.014, mat="M_Rust", seed=111)
    _drip(p, "PanelRustB", (0.115, 0.170, 0.155), 0.14, width=0.032, thick=0.014, mat="M_Rust_Dark", seed=112)
    _drip(p, "LeverRust", (0.078, 0.204, -0.045), 0.10, width=0.035, thick=0.014, mat="M_Rust", seed=113)
    p.append(add_clump("PanelMoss", (-0.155, 0.110, -0.385), (0.09, 0.08, 0.065), "M_Moss_Dark", seed=114, blobs=3))
    _chip(p, "ChipHousingL", (-0.196, 0.130, 0.155), (0.03, 0.05, 0.07), "M_Bare", seed=115, blobs=2)
    _chip(p, "ChipHousingR", (0.196, 0.130, -0.095), (0.03, 0.05, 0.08), "M_Bare", seed=116, blobs=2)
    _chip(p, "ChipFlange", (0.170, 0.170, 0.262), (0.05, 0.03, 0.03), "M_Bare", seed=117, blobs=2)
    p.append(add_box("PanelTape", (0.085, 0.016, 0.032), (-0.105, 0.198, -0.136), "M_Khaki", rot=(0.0, 0.0, -0.25), bevel=0.006))
    join(p, "Override_Panel", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# hub_console_bank - old mainframe / control-room bank (wide command station)
# ---------------------------------------------------------------------------

def build_hub_console_bank():
    reset("hub_console_bank", meta={
        "category": "hub_hero",
        "description": "Old 1970s mainframe / control-room bank 2.56 x 1.02 x 1.58 m: riveted gunmetal and "
                       "olive-drab steel cabinet with three lower equipment bays (reel-to-reel tape drive "
                       "with two reels, analogue meter/switch panel, louvred vent door), sloped control "
                       "deck with three chunky ivory mechanical keyboards, guarded bat toggles, bakelite "
                       "knobs, analog dial gauges and small indicator lamps, three boxy round-corner CRT "
                       "monitors ('Screen') in heavy steel frames, two tall side relay racks with gauges/"
                       "switches/lamps/louvres, top cable loom, grime/rust/moss. Origin floor centre, "
                       "front -Z.",
        "notes": "Hero hub prop; 'Screen' = the three CRT phosphor faces (runtime tintable). Lamps use dim "
                 "E_Green/E_Amber/E_Red bulbs; dead lamps are M_Black/M_Bare.",
    })
    p = []
    # ---- plinth + lower cabinet -------------------------------------------
    p.append(add_box("Plinth", (2.36, 0.80, 0.10), (0.0, -0.02, 0.05), "M_Steel_Dark", bevel=0.026))
    p.append(add_box("Kick", (2.14, 0.035, 0.075), (0.0, 0.302, 0.10), "M_Black", bevel=0.012))
    p.append(bolts("PlinthBolts", [(x, 0.36, 0.092) for x in spread(-1.08, 1.08, 5)], "Z", radius=0.020, height=0.018, material="M_Bare"))
    p.append(add_box("Cabinet", (2.30, 0.72, 0.62), (0.0, -0.04, 0.46), "M_Olive_Drab", bevel=0.035))
    p.append(add_box("CounterLip", (2.36, 0.78, 0.045), (0.0, -0.03, 0.790), "M_Gunmetal", bevel=0.016))
    fc = (0.0, 0.338, 0.45)
    # --- left bay: reel-to-reel tape drive ---
    p.append(add_box("TapeBayPlate", (0.66, 0.036, 0.47), (-0.760, 0.334, 0.45), "M_Gunmetal", bevel=0.020))
    rect_rivets(p, "TapeBayRivets", (-0.760, 0.352, 0.45), 0.0, 0.66, 0.47, nx=4, nz=4, dy=0.0, radius=0.009, height=0.012, inset=0.032)
    p.append(add_box("TapeWindow", (0.55, 0.018, 0.245), (-0.760, 0.362, 0.535), "M_Black", bevel=0.008))
    tape_reel(p, "ReelL", (-0.910, 0.372, 0.538), 0.0, R=0.094, tape="M_Khaki", flange="M_Steel_Light", hub="M_Steel_Dark", roll0=0.3)
    tape_reel(p, "ReelR", (-0.610, 0.372, 0.538), 0.0, R=0.094, tape="M_Khaki", flange="M_Steel_Light", hub="M_Steel_Dark", roll0=1.1)
    p.append(add_box("TapePath", (0.22, 0.012, 0.016), (-0.760, 0.376, 0.438), "M_Khaki", bevel=0.0))
    p.append(add_box("TapeHead", (0.07, 0.03, 0.045), (-0.760, 0.372, 0.415), "M_Steel_Dark", bevel=0.008))
    for k, kx in enumerate((-0.955, -0.870, -0.785)):
        knob(p, f"TapeKnob{k}", (kx, 0.356, 0.322), 0.0, r=0.024, depth=0.028, body="M_Rubber", cap="M_Steel_Light", roll=0.3 + k * 0.7, segs=10)
    lamp(p, "TapeLampA", (-0.660, 0.356, 0.322), 0.0, r=0.011, mat="E_Amber")
    lamp(p, "TapeLampB", (-0.620, 0.356, 0.322), 0.0, r=0.011, mat="E_Green")
    _label_bar(p, "TapeLabel", (0.0, 0.352, 0.0), 0.0, -0.560, 0.322, w=0.10, h=0.022, dy=0.0)
    # --- centre bay: analog meter / switch panel ---
    p.append(add_box("MeterBayPlate", (0.66, 0.036, 0.47), (0.0, 0.334, 0.45), "M_Olive", bevel=0.020))
    rect_rivets(p, "MeterBayRivets", (0.0, 0.352, 0.45), 0.0, 0.66, 0.47, nx=4, nz=4, dy=0.0, radius=0.009, height=0.012, inset=0.032)
    gauge(p, "MeterGaugeL", (-0.170, 0.358, 0.575), 0.0, r=0.062, roll=0.55)
    gauge(p, "MeterGaugeR", (0.170, 0.358, 0.575), 0.0, r=0.062, roll=-0.50)
    _label_bar(p, "MeterLabelL", (0.0, 0.352, 0.0), 0.0, -0.170, 0.492, w=0.11, h=0.018, dy=0.0)
    _label_bar(p, "MeterLabelR", (0.0, 0.352, 0.0), 0.0, 0.170, 0.492, w=0.11, h=0.018, dy=0.0)
    p.append(add_box("SwitchStrip", (0.56, 0.016, 0.060), (0.0, 0.358, 0.405), "M_Steel_Dark", bevel=0.008))
    for k, sx in enumerate(spread(-0.225, 0.225, 6)):
        toggle(p, f"BayToggle{k}", (sx, 0.368, 0.405), 0.0, up=(k % 2 == 0), s=1.0)
    for k, (sx, mat) in enumerate(((-0.225, "E_Amber"), (-0.115, "M_Black"), (-0.005, "E_Green"), (0.105, "M_Bare"), (0.220, "E_Red"))):
        lamp(p, f"BayLamp{k}", (sx, 0.356, 0.305), 0.0, r=0.011, mat=mat)
    # --- right bay: louvred vent door + handle + stencil ---
    p.append(add_box("VentBayPlate", (0.66, 0.036, 0.47), (0.760, 0.334, 0.45), "M_Gunmetal", bevel=0.020))
    rect_rivets(p, "VentBayRivets", (0.760, 0.352, 0.45), 0.0, 0.66, 0.47, nx=4, nz=4, dy=0.0, radius=0.009, height=0.012, inset=0.032)
    louvers(p, "VentBayLouvres", (0.735, 0.352, 0.470), 0.0, 0.44, 0.28, slats=5, dy=0.002, depth=0.032, frame="M_Steel_Dark", slat="M_Steel_Light", backing="M_Black", bar=0.018, tilt=0.55)
    front_handle(p, "VentBayHandle", 0.975, 1.015, 0.354, 0.44, standoff=0.040, r=0.012)
    _label_bar(p, "VentBayTag", (0.0, 0.352, 0.0), 0.0, 0.760, 0.652, w=0.20, h=0.020, dy=0.0)
    # ---- sloped control deck ---------------------------------------------
    ang = -0.13
    dc = (0.0, 0.02, 0.875)
    p.append(add_box("Deck", (2.30, 0.82, 0.085), dc, "M_Gunmetal", rot=(ang, 0.0, 0.0), bevel=0.030))
    p.append(add_box("DeckTop", (2.20, 0.70, 0.020), pn(dc, ang, 0.0, 0.046, 0.0), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.012))
    p.append(add_box("DeckFrontLip", (2.34, 0.045, 0.060), pn(dc, ang, 0.0, 0.398, -0.036), "M_Steel_Light", rot=(ang, 0.0, 0.0), bevel=0.014))
    p.append(bolts("DeckLipBolts", [pn(dc, ang, x, 0.418, -0.036) for x in spread(-1.10, 1.10, 9)], "Y", radius=0.010, height=0.013, material="M_Bare"))
    # three keyboards + side control clusters
    for si, kx in enumerate((-0.760, 0.0, 0.760)):
        key_bank(p, f"Key{si}", (kx, dc[1], dc[2]), ang, 6, 3, 0.062, 0.050, dy=0.052, dz=0.015, keys="M_White", alt="M_Steel_Dark",
                 alt_idx=(0, 1, 4, 5, 12, 13, 16, 17), ambers=(8, 7 + si), key_size=(0.048, 0.024, 0.034), slab=0.030,
                 slab_mat="M_Steel_Dark", slab_pad=(0.028, 0.022), bevel=0.0)
    halfw = 0.212
    # cluster 1 (x = -0.37): guarded toggles + gauge
    c1 = -0.372
    p.append(add_box("ClusterPlateL", (0.25, 0.016, 0.40), pn(dc, ang, c1, 0.056, 0.04), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.010))
    for k, dz in enumerate((0.165, 0.095)):
        toggle(p, f"ClLToggle{k}", pn(dc, ang, c1, 0.066, dz), ang, up=(k == 0), s=1.05)
        toggle_guard(p, f"ClLGuard{k}", pn(dc, ang, c1, 0.066, dz), ang, w=0.070, h=0.062)
    gauge(p, "ClLGaugeA", pn(dc, ang, c1, 0.064, -0.015), ang, r=0.052, roll=0.50)
    gauge(p, "ClLGaugeB", pn(dc, ang, c1, 0.064, -0.140), ang, r=0.046, roll=-0.45)
    # cluster 2 (x = +0.37): knobs + lamps + guarded toggles
    c2 = 0.372
    p.append(add_box("ClusterPlateR", (0.25, 0.016, 0.40), pn(dc, ang, c2, 0.056, 0.04), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.010))
    for k, (xo, dz) in enumerate(((-0.055, 0.155), (0.055, 0.155), (0.0, 0.075))):
        knob(p, f"ClRKnob{k}", pn(dc, ang, c2 + xo, 0.066, dz), ang, r=0.030 if k < 2 else 0.024, depth=0.034, body="M_Rubber", cap="M_Steel_Light", roll=0.4 + k * 0.5)
    for k, (xo, mat) in enumerate(((-0.060, "E_Amber"), (0.0, "E_Green"), (0.060, "E_Red"))):
        lamp(p, f"ClRLamp{k}", pn(dc, ang, c2 + xo, 0.064, 0.0), ang, r=0.010, mat=mat)
    gauge(p, "ClRGauge", pn(dc, ang, c2, 0.064, -0.110), ang, r=0.050, roll=0.40)
    # edge strips (x = +/- 1.03): small relay toggles + lamps
    for s, cx in ((-1.0, -1.040), (1.0, 1.040)):
        p.append(add_box(f"EdgePlate{s}", (0.13, 0.016, 0.40), pn(dc, ang, cx, 0.056, 0.04), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.010))
        for k, dz in enumerate((0.16, 0.09, 0.02)):
            toggle(p, f"EdgeToggle{s}_{k}", pn(dc, ang, cx, 0.066, dz), ang, up=(k != 1), s=0.95)
        lamp(p, f"EdgeLamp{s}", pn(dc, ang, cx, 0.064, -0.075), ang, r=0.011, mat="E_Green" if s < 0 else "E_Amber")
    # ---- monitor rack: three boxy CRT monitors in heavy steel frames ------
    p.append(add_box("MonitorRack", (2.34, 0.16, 0.64), (0.0, -0.215, 1.205), "M_Gunmetal", bevel=0.030))
    p.append(add_box("MonitorRackCap", (2.38, 0.30, 0.050), (0.0, -0.180, 1.535), "M_Gunmetal", bevel=0.016))
    p.append(bolts("RackCapBolts", [(x, -0.03 - 0.0, 1.540) for x in spread(-1.10, 1.10, 5)], "Z", radius=0.012, height=0.014, material="M_Bare"))
    mlean = 0.08
    monitors = ((-0.790, 1.165, 0.60, 0.40, "M_Gunmetal"), (0.0, 1.225, 0.68, 0.47, "M_Gunmetal"), (0.790, 1.165, 0.60, 0.40, "M_Gunmetal"))
    for si, (mx, mz, mw, mh, hmat) in enumerate(monitors):
        hc = (mx, -0.060, mz)
        p.append(add_box(f"MonFoot{si}", (mw * 0.56, 0.30, 0.055), (mx, -0.070, 0.915), "M_Steel_Dark", bevel=0.014))
        p.append(add_box(f"MonNeck{si}", (mw * 0.34, 0.20, 0.070), (mx, -0.070, 0.965), "M_Steel_Dark", bevel=0.016))
        p.append(add_box(f"MonHousing{si}", (mw, 0.40, mh), hc, hmat, rot=(mlean, 0.0, 0.0), bevel=0.040))
        p.append(add_box(f"MonRearHump{si}", (mw * 0.62, 0.10, mh * 0.66), (mx, -0.290, mz), "M_Gunmetal", bevel=0.032))
        for k in range(3):
            p.append(add_box(f"MonVent{si}_{k}", (mw * 0.52, 0.020, 0.018), (mx, -0.345, mz - 0.08 + k * 0.045), "M_Black", bevel=0.0))
        # riveted cheek strips on the housing
        for s in (-1.0, 1.0):
            p.append(add_box(f"MonCheek{si}_{s}", (0.030, 0.34, mh * 0.86), pn(hc, mlean, s * (mw * 0.5 + 0.008), 0.012, 0.0), "M_Olive_Drab", rot=(mlean, 0.0, 0.0), bevel=0.010))
        c_scr = pn(hc, mlean, 0.0, 0.0, 0.010)
        crt(p, f"MonCrt{si}", c_scr, mlean, mw - 0.045, mh - 0.040, bar=0.052, depth=0.056, dy=0.198, bezel="M_Steel_Light",
            inner="M_Steel_Dark", glass="M_DarkGlass", screen="Screen", screen_inset=0.030, ui_rows=3, rivets=(si == 1), corner=True)
        # channel knobs + pilot lamp on the lower right of the monitor housing face
        kb_x = mw * 0.5 - 0.075
        knob(p, f"MonChanA{si}", pn(hc, mlean, kb_x - 0.035, 0.205, -mh * 0.5 + 0.020), mlean, r=0.013, depth=0.018, body="M_Black", cap="M_Steel_Light", pointer=False, segs=8)
        knob(p, f"MonChanB{si}", pn(hc, mlean, kb_x + 0.015, 0.205, -mh * 0.5 + 0.020), mlean, r=0.013, depth=0.018, body="M_Black", cap="M_Steel_Light", pointer=False, segs=8)
        lamp(p, f"MonLamp{si}", pn(hc, mlean, -mw * 0.5 + 0.070, 0.205, -mh * 0.5 + 0.020), mlean, r=0.009, mat="E_Green" if si != 1 else "E_Amber")
        _label_bar(p, f"MonTag{si}", (0.0, hc[1], hc[2]), mlean, -mw * 0.5 + 0.19, -mh * 0.5 + 0.103, w=0.10, h=0.014, dy=0.205)
    # two small top lamps on the rack cap
    for k, (lx, mat) in enumerate(((-1.05, "E_Amber"), (1.05, "E_Red"))):
        p.append(add_cyl(f"CapLampBase{k}", 0.030, 0.034, (lx, -0.18, 1.572), "M_Steel_Dark", segs=10, bevel=0.006))
        p.append(add_sphere(f"CapLamp{k}", 0.024, (lx, -0.18, 1.594), mat, subdiv=2))
    # ---- tall side relay racks --------------------------------------------
    for s in (-1.0, 1.0):
        rx0 = s * 1.165
        p.append(add_box(f"SideRack{s}", (0.245, 0.56, 1.10), (rx0, -0.04, 0.63), "M_Olive_Drab", bevel=0.025))
        p.append(add_box(f"SideRackBase{s}", (0.27, 0.62, 0.08), (rx0, -0.04, 0.04), "M_Steel_Dark", bevel=0.014))
        p.append(add_box(f"SideRackTop{s}", (0.265, 0.58, 0.07), (rx0, -0.04, 1.205), "M_Gunmetal", bevel=0.018))
        p.append(add_box(f"SideRackFace{s}", (0.195, 0.020, 1.02), (rx0, 0.252, 0.63), "M_Gunmetal", bevel=0.012))
        p.append(bolts(f"SideFaceBolts{s}", [(rx0 + sx * 0.078, 0.264, 0.63 + sz * 0.47) for sx in (-1, 1) for sz in (-1, 1)], "Y",
                       radius=0.009, height=0.012, material="M_Bare"))
        _label_bar(p, f"SideTag{s}", (0.0, 0.262, 0.0), 0.0, rx0, 1.150, w=0.11, h=0.018, dy=0.0)
        gauge(p, f"SideGauge{s}", (rx0, 0.262, 1.060), 0.0, r=0.054, roll=0.50 if s < 0 else -0.45)
        for k, (xo, dz) in enumerate(((-0.045, 0.925), (0.045, 0.925))):
            knob(p, f"SideKnob{s}_{k}", (rx0 + xo, 0.262, dz), 0.0, r=0.028, depth=0.030, body="M_Rubber", cap="M_Steel_Light", roll=0.3 + k * 0.8, segs=10)
        for k, xo in enumerate((-0.060, 0.0, 0.060)):
            toggle(p, f"SideToggle{s}_{k}", (rx0 + xo, 0.268, 0.825), 0.0, up=(k != 1), s=0.95)
        for k, (xo, mat) in enumerate(((-0.062, "E_Green"), (0.0, "M_Black"), (0.062, "E_Amber"))):
            lamp(p, f"SideLamp{s}_{k}", (rx0 + xo, 0.264, 0.745), 0.0, r=0.010, mat=mat)
        louvers(p, f"SideLouver{s}", (rx0, 0.262, 0.470), 0.0, 0.150, 0.25, slats=5, dy=0.0, depth=0.030, frame="M_Steel_Dark", slat="M_Steel_Light", backing="M_Black", bar=0.016, tilt=0.55)
    # ---- cable loom over the top and down the back ------------------------
    for k, x in enumerate((-1.02, -0.62, 0.60, 1.02)):
        p.append(add_tube(f"TopCable{k}", [(x * 0.9, -0.10, 1.545), (x, -0.28, 1.555), (x * 1.04, -0.42, 1.44), (x * 1.04, -0.46, 1.18), (x * 0.98, -0.42, 0.92)],
                          0.025 if k % 2 == 0 else 0.021, "M_Rubber", sides=8, samples=4))
    p.append(add_box("TopTray", (1.60, 0.22, 0.035), (0.0, -0.29, 1.560), "M_Steel_Dark", bevel=0.010))
    p.append(add_box("RearPanel", (2.0, 0.04, 0.46), (0.0, -0.405, 0.44), "M_Gunmetal", bevel=0.020))
    louvers(p, "RearVent", (0.0, -0.425, 0.44), PI, 1.30, 0.28, slats=4, dy=0.0, depth=0.03, frame="M_Steel_Dark", slat="M_Steel", backing="M_Black", bar=0.02, tilt=0.5)
    # ---- bunker dress: moss, rust drips, chipped paint, tape, puddle ------
    p.append(add_clump("BankMossL", (-1.00, 0.36, 0.115), (0.24, 0.16, 0.085), "M_Moss_Dark", seed=321, blobs=4))
    p.append(add_clump("BankMossR", (0.74, 0.34, 0.115), (0.20, 0.15, 0.080), "M_Moss", seed=326, blobs=3))
    p.append(add_clump("BankMossTop", (0.86, -0.16, 1.556), (0.26, 0.18, 0.030), "M_Moss_Dark", seed=322, blobs=4))
    p.append(add_clump("BankRustTop", (-0.72, -0.12, 1.556), (0.20, 0.16, 0.028), "M_Rust", seed=327, blobs=3))
    _drip(p, "BankRustA", (-0.56, 0.360, 0.66), 0.28, width=0.06, thick=0.022, mat="M_Rust", seed=323)
    _drip(p, "BankRustB", (0.88, 0.360, 0.64), 0.22, width=0.05, thick=0.020, mat="M_Rust_Dark", seed=324)
    _drip(p, "BankRustC", (-1.08, 0.262, 0.70), 0.26, width=0.045, thick=0.018, mat="M_Rust", seed=328)
    _drip(p, "BankRustD", (1.03, 0.360, 0.80), 0.20, width=0.045, thick=0.018, mat="M_Rust_Dark", seed=329)
    _chip(p, "BankChipA", (-1.16, 0.262, 1.32), (0.14, 0.03, 0.10), "M_Bare", seed=330, blobs=2)
    _chip(p, "BankChipB", (0.56, 0.36, 0.86), (0.10, 0.02, 0.06), "M_Bare", seed=331, blobs=2)
    _chip(p, "BankChipC", (1.30, -0.02, 0.98), (0.03, 0.06, 0.10), "M_Bare", seed=332, blobs=2)
    p.append(add_box("BankTape", (0.30, 0.03, 0.055), (-0.22, 0.36, 0.255), "M_Khaki", rot=(0.0, 0.04, 0.0), bevel=0.008))
    p.append(add_puddle("BankPuddle", (-0.12, 0.46, 0.004), 0.48, 0.13, "M_Slime", seed=325))
    join(p, "Hub_Console_Bank", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# desk_terminal - worn metal desk with old CRT computer terminal, keyboard, phone unit
# ---------------------------------------------------------------------------

def build_desk_terminal():
    reset("desk_terminal", meta={
        "category": "facility_kit",
        "description": "Worn riveted steel desk 1.53 x 0.84 x 1.26 m with an old military CRT computer "
                       "terminal: thick-bezel 'Screen' tube in an olive-drab housing with sun hood, chunky "
                       "ivory mechanical keyboard (raised keys + spacebar), side telephone / tape unit with "
                       "handset + coiled cord, analog desk lamp (E_Warm), papers, fan-fold printout and mug. "
                       "Rusted steel legs and modesty panel, bolted drawer pedestal. Origin floor centre.",
        "notes": "Runtime replaces 'Screen' (CRT phosphor). E_Warm = desk lamp lens, E_Green = CRT pilot lamp.",
    })
    p = []
    # ---- steel desk top with worn bolted edge ------------------------------
    p.append(add_box("DeskTop", (1.52, 0.78, 0.055), (0.0, 0.0, 0.765), "M_Gunmetal", bevel=0.018))
    p.append(add_box("DeskEdge", (1.44, 0.022, 0.030), (0.0, 0.390, 0.752), "M_Steel_Light", bevel=0.006))
    p.append(bolts("EdgeBolts", [(x, 0.398, 0.752) for x in spread(-0.68, 0.68, 9)], "Y", radius=0.009, height=0.012, material="M_Bare"))
    p.append(add_box("DeskBackLip", (1.46, 0.022, 0.026), (0.0, -0.388, 0.752), "M_Steel_Dark", bevel=0.006))
    # bolted steel corner plates
    for s in (-1.0, 1.0):
        p.append(add_box(f"DeskCorner{s}", (0.11, 0.11, 0.062), (s * 0.70, 0.335, 0.764), "M_Gunmetal", bevel=0.010))
        p.append(bolts(f"DeskCornerBolts{s}", [(s * 0.70 + sx * 0.032, 0.345 + sz * 0.032, 0.797) for sx in (-1, 1) for sz in (-1, 1)], "Z", radius=0.009, height=0.011, material="M_Bare"))
    # ---- bolted drawer pedestal (left) ------------------------------------
    p.append(add_box("Pedestal", (0.44, 0.64, 0.72), (-0.51, -0.03, 0.36), "M_Olive_Drab", bevel=0.024))
    p.append(add_box("PedestalKick", (0.42, 0.56, 0.05), (-0.51, -0.03, 0.025), "M_Black", bevel=0.010))
    for i, z in enumerate((0.20, 0.41, 0.62)):
        p.append(add_box(f"Drawer{i}", (0.38, 0.032, 0.165), (-0.51, 0.302, z), "M_Olive", bevel=0.016))
        p.append(add_box(f"DrawerLabel{i}", (0.10, 0.010, 0.034), (-0.51, 0.322, z + 0.045), "M_Steel_Dark", bevel=0.004))
        _label_bar(p, f"DrawerTag{i}", (-0.51, 0.327, z + 0.045), 0.0, 0.0, 0.0, w=0.07, h=0.016, dy=0.0)
        front_handle(p, f"DrawerPull{i}", -0.595, -0.425, 0.318, z - 0.025, standoff=0.036, r=0.011)
    p.append(bolts("PedBolts", [(-0.15, 0.32, z) for z in (0.15, 0.33, 0.54, 0.70)] + [(-0.31, 0.32, 0.33)], "Y", radius=0.009, height=0.012, material="M_Bare"))
    # ---- right-hand angle legs + modesty panel + cable tray ---------------
    for sy in (-0.30, 0.30):
        p.append(add_box(f"LegA{sy}", (0.050, 0.050, 0.74), (0.695, sy, 0.37), "M_Steel_Dark", bevel=0.010))
        p.append(add_box(f"LegB{sy}", (0.050, 0.050, 0.74), (0.695 + 0.035 * (1 if sy > 0 else -1) * 0.0, sy * 0.89, 0.37), "M_Steel", bevel=0.008))
        p.append(add_box(f"LegFoot{sy}", (0.085, 0.085, 0.035), (0.695, sy, 0.018), "M_Rust_Dark", bevel=0.010))
    p.append(add_box("RightApron", (0.46, 0.55, 0.060), (0.475, 0.0, 0.700), "M_Gunmetal", bevel=0.014))
    p.append(add_box("RightCrossRail", (0.48, 0.035, 0.05), (0.475, 0.0, 0.16), "M_Steel_Dark", bevel=0.010))
    p.append(add_box("Modesty", (0.86, 0.030, 0.30), (0.14, -0.345, 0.56), "M_Olive_Drab", bevel=0.012))
    p.append(add_box("ModestyRib", (0.86, 0.020, 0.035), (0.14, -0.362, 0.70), "M_Gunmetal", bevel=0.006))
    p.append(add_tube("CableTray", [(0.24, 0.05, 0.70), (0.32, -0.10, 0.66), (0.50, -0.20, 0.64), (0.66, -0.24, 0.50)], 0.024, "M_Rubber", sides=8, samples=4))
    # ---- CRT computer terminal (centre-left) ------------------------------
    hc = (-0.175, -0.075, 1.045)
    lean = 0.06
    p.append(add_box("CrtFoot", (0.42, 0.32, 0.040), (-0.175, -0.075, 0.812), "M_Gunmetal", bevel=0.014))
    p.append(add_box("CrtNeck", (0.22, 0.18, 0.070), (-0.175, -0.075, 0.862), "M_Steel_Dark", bevel=0.018))
    p.append(add_box("CrtHousing", (0.62, 0.44, 0.40), hc, "M_Olive_Drab", rot=(lean, 0.0, 0.0), bevel=0.038))
    p.append(add_box("CrtRearHump", (0.40, 0.12, 0.28), (-0.175, -0.335, 1.025), "M_Gunmetal", bevel=0.028))
    for k in range(4):
        p.append(add_box(f"CrtRearVent{k}", (0.32, 0.020, 0.020), (-0.175, -0.400, 0.93 + k * 0.045), "M_Black", bevel=0.0))
    for s in (-1.0, 1.0):
        p.append(add_box(f"CrtCheek{s}", (0.028, 0.34, 0.34), pn(hc, lean, s * 0.318, 0.015, 0.0), "M_Gunmetal", rot=(lean, 0.0, 0.0), bevel=0.010))
    crt(p, "Crt", hc, lean, 0.54, 0.315, bar=0.050, depth=0.052, dy=0.220, bezel="M_Steel_Light", inner="M_Steel_Dark",
        glass="M_DarkGlass", screen="Screen", screen_inset=0.030, ui_rows=3, rivets=True, corner=True, hood=True, hood_mat="M_Gunmetal")
    # small channel knobs + pilot lamp below the tube
    knob(p, "CrtKnobA", pn(hc, lean, 0.185, 0.226, -0.163), lean, r=0.016, depth=0.020, body="M_Black", cap="M_Steel_Light", roll=0.4, segs=10)
    knob(p, "CrtKnobB", pn(hc, lean, 0.228, 0.226, -0.163), lean, r=0.016, depth=0.020, body="M_Black", cap="M_Steel_Light", roll=-0.3, segs=10)
    lamp(p, "CrtLed", pn(hc, lean, -0.228, 0.226, -0.163), lean, r=0.009, mat="E_Green")
    _label_bar(p, "CrtBrand", (0.0, 0.0, 0.0), lean, 0.0, 0.0, w=0.12, h=0.016, dy=0.0)
    p.append(add_box("CrtBrandBar", (0.11, 0.006, 0.016), pn(hc, lean, -0.100, 0.226, -0.163), "M_White", rot=(lean, 0.0, 0.0), bevel=0.0))
    p.append(add_tube("CrtCable", [(-0.30, -0.24, 0.90), (-0.34, -0.33, 0.83), (-0.24, -0.36, 0.78), (-0.10, -0.34, 0.70)], 0.022, "M_Rubber", sides=6, samples=4))
    # ---- chunky ivory keyboard + spacebar ---------------------------------
    kang = -0.10
    kc = (0.045, 0.235, 0.795)
    key_bank(p, "Key", kc, kang, 10, 4, 0.046, 0.040, dy=0.030, dz=0.024, keys="M_White", alt="M_Steel_Dark",
             alt_idx=(0, 1, 8, 9, 17, 18, 26, 27, 36, 37), ambers=(14,), key_size=(0.036, 0.024, 0.031), slab=0.032,
             slab_mat="M_Gunmetal", slab_pad=(0.028, 0.048), bevel=0.003)
    p.append(add_box("SpaceBar", (0.20, 0.024, 0.028), pn(kc, kang, -0.02, 0.030 + 0.012 + 0.013, -0.088), "M_White", rot=(kang, 0.0, 0.0), bevel=0.005))
    p.append(add_box("KeyLabel", (0.08, 0.006, 0.014), pn(kc, kang, 0.18, 0.050, 0.088), "M_White", rot=(kang, 0.0, 0.0), bevel=0.0))
    # ---- side telephone / tape unit with handset + coiled cord -----------
    p.append(add_box("SideUnit", (0.26, 0.28, 0.16), (0.545, -0.10, 0.870), "M_Gunmetal", bevel=0.020))
    p.append(add_box("SideUnitFace", (0.22, 0.020, 0.13), (0.545, 0.045, 0.870), "M_Steel_Dark", bevel=0.010))
    gauge(p, "SideGauge", (0.508, 0.058, 0.885), 0.0, r=0.036, roll=0.45)
    toggle(p, "SideToggle", (0.578, 0.058, 0.905), 0.0, up=True, s=0.90)
    toggle(p, "SideToggleB", (0.614, 0.058, 0.905), 0.0, up=False, s=0.90)
    lamp(p, "SideLamp", (0.594, 0.056, 0.840), 0.0, r=0.009, mat="E_Amber")
    p.append(bolts("SideUnitBolts", [(0.545 + sx * 0.11, 0.055, 0.870 + sz * 0.06) for sx in (-1, 1) for sz in (-1, 1)], "Y", radius=0.008, height=0.010, material="M_Bare"))
    # handset resting on the unit (two bakelite cups + curved grip)
    for k, hx in enumerate((0.465, 0.625)):
        p.append(add_cyl(f"HandsetCup{k}", 0.033, 0.036, (hx, -0.10, 0.968), "M_Black", segs=12, bevel=0.010))
    p.append(add_tube("HandsetGrip", [(0.470, -0.10, 0.978), (0.490, -0.10, 0.992), (0.545, -0.10, 0.998), (0.600, -0.10, 0.992), (0.620, -0.10, 0.978)],
                      [0.022, 0.024, 0.022, 0.024, 0.022], "M_Black", sides=8, samples=3))
    coil_cord(p, "HandsetCord", (0.635, -0.10, 0.965), (0.335, -0.28, 0.82), turns=5, coil_r=0.022, tube_r=0.006, mat="M_Rubber", phase=0.3)
    # ---- papers, fan-fold printout, punch-tape reel, enamel mug -------------
    for i, (x, y, r, mk) in enumerate(((0.27, -0.13, 0.15, "M_Sheet"), (0.30, -0.10, -0.06, "M_White"), (0.25, -0.16, 0.30, "M_Sheet"))):
        p.append(add_box(f"Paper{i}", (0.21, 0.29, 0.006), (x, y, 0.796 + i * 0.007), mk, rot=(0.0, 0.0, r), bevel=0.002))
    p.append(add_box("PrintoutA", (0.11, 0.20, 0.005), (-0.365, 0.075, 0.798), "M_White", rot=(0.0, 0.0, 0.55), bevel=0.0))
    p.append(add_box("PrintoutB", (0.11, 0.16, 0.005), (-0.40, 0.14, 0.806), "M_White", rot=(0.045, 0.0, 0.42), bevel=0.0))
    p.append(add_cyl("TapeReel", 0.040, 0.026, (0.315, 0.030, 0.809), "M_Sheet", segs=14, bevel=0.004))
    p.append(add_cyl("TapeReelHub", 0.014, 0.030, (0.315, 0.030, 0.812), "M_Steel_Dark", segs=8))
    p.append(add_box("Folder", (0.24, 0.17, 0.016), (0.62, 0.17, 0.801), "M_Khaki", rot=(0.0, 0.0, -0.22), bevel=0.005))
    p.append(add_cyl("Mug", 0.042, 0.095, (0.60, 0.255, 0.840), "M_White", segs=12, bevel=0.008))
    p.append(add_torus("MugHandle", 0.030, 0.008, (0.648, 0.255, 0.840), "M_White", rot=(PI * 0.5, 0.0, 0.0), arc=PI * 1.2, start=-PI * 0.6, major_segs=10, minor_segs=5))
    # ---- old anglepoise desk lamp (olive shade, warm lens) ----------------
    p.append(add_cyl("LampBase", 0.078, 0.028, (-0.63, -0.24, 0.807), "M_Gunmetal", segs=14, bevel=0.010))
    p.append(add_tube("LampArmA", [(-0.63, -0.24, 0.82), (-0.63, -0.24, 0.98), (-0.57, -0.18, 1.09)], [0.022, 0.020, 0.018], "M_Steel_Dark", sides=8, samples=3))
    p.append(add_tube("LampArmB", [(-0.57, -0.18, 1.09), (-0.51, -0.10, 1.12), (-0.44, -0.02, 1.07)], [0.018, 0.016, 0.016], "M_Steel_Dark", sides=8, samples=3))
    p.append(add_cyl("LampHead", 0.088, 0.115, (-0.42, 0.005, 1.050), "M_Olive_Drab", rot=(-0.85, 0.0, 0.0), segs=14, radius_top=0.045, bevel=0.012))
    p.append(add_cyl("LampCollar", 0.070, 0.022, (-0.42, 0.005, 1.050), "M_Steel_Dark", rot=(-0.85, 0.0, 0.0), segs=14, radius_top=0.064, bevel=0.004))
    p.append(add_cyl("LampLens", 0.050, 0.020, (-0.398, 0.045, 1.006), "E_Warm", rot=(-0.85, 0.0, 0.0), segs=12))
    p.append(add_sphere("LampJoint", 0.030, (-0.57, -0.18, 1.09), "M_Steel_Light", subdiv=2))
    # ---- bunker wear ------------------------------------------------------
    p.append(add_clump("DeskMossL", (-0.68, 0.31, 0.080), (0.16, 0.14, 0.07), "M_Moss_Dark", seed=201, blobs=4))
    p.append(add_clump("DeskMossR", (0.70, -0.25, 0.075), (0.10, 0.12, 0.06), "M_Moss", seed=205, blobs=2))
    _drip(p, "DeskRustA", (-0.60, 0.322, 0.64), 0.32, width=0.05, thick=0.018, mat="M_Rust", seed=202)
    _drip(p, "DeskRustB", (-0.36, 0.322, 0.62), 0.26, width=0.04, thick=0.018, mat="M_Rust_Dark", seed=203)
    _drip(p, "LegRust", (0.695, 0.335, 0.56), 0.34, width=0.045, thick=0.018, mat="M_Rust", seed=204)
    _chip(p, "DeskChipEdge", (0.34, 0.392, 0.766), (0.12, 0.02, 0.025), "M_Bare", seed=208, blobs=2)
    _chip(p, "CrtChip", (-0.455, 0.10, 1.185), (0.03, 0.06, 0.05), "M_Bare", seed=206, blobs=2)
    p.append(add_clump("CrtGrime", (-0.30, 0.145, 1.205), (0.16, 0.05, 0.10), "M_Moss_Dark", seed=207, blobs=2))
    p.append(add_puddle("DeskPuddle", (0.20, 0.37, 0.004), 0.28, 0.095, "M_Slime", seed=209))
    p.append(add_box("PedTape", (0.10, 0.02, 0.04), (-0.51, 0.326, 0.31), "M_Khaki", rot=(0.0, 0.0, -0.18), bevel=0.005))
    join(p, "Desk_Terminal", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# server_rack - old relay / tape rack cabinet (no blade bays)
# ---------------------------------------------------------------------------

def build_server_rack():
    reset("server_rack", meta={
        "category": "facility_kit",
        "description": "Old relay / tape rack cabinet 1.0 x 0.82 x 1.99 m: open riveted gunmetal rack frame in "
                       "an olive-drab cabinet holding five analog equipment units - louvred vent door, relay "
                       "switch panel with gauges and lamps, reel-to-reel tape drive (two reels), analog meter "
                       "panel (three dial gauges + toggles), upper louvred vent door - plus side plates, latch "
                       "handle, hinges, top cable bundle, rear vent, moss/rust/grime. Origin floor centre.",
        "notes": "Lamps use E_Green / E_Amber / E_Red tiny bulbs; dead lamps use M_Black / M_Bare.",
    })
    p = []
    # ---- cabinet shell -----------------------------------------------------
    p.append(add_box("Plinth", (1.0, 0.80, 0.08), (0.0, 0.0, 0.04), "M_Steel_Dark", bevel=0.022))
    p.append(add_box("Cabinet", (0.96, 0.72, 1.82), (0.0, -0.02, 0.99), "M_Olive_Drab", bevel=0.030))
    p.append(add_box("TopCap", (1.0, 0.76, 0.08), (0.0, -0.02, 1.93), "M_Gunmetal", bevel=0.024))
    p.append(bolts("PlinthBolts", [(x, 0.385, 0.072) for x in spread(-0.44, 0.44, 5)], "Z", radius=0.018, height=0.016, material="M_Bare"))
    for s in (-1.0, 1.0):
        p.append(add_box(f"SidePlate{s}", (0.030, 0.58, 1.44), (s * 0.485, -0.02, 0.98), "M_Gunmetal", bevel=0.012))
        p.append(bolts(f"SideBolts{s}", [(s * 0.500, y, z) for y in (-0.26, 0.22) for z in (0.30, 0.62, 0.98, 1.36, 1.66)], "X",
                       radius=0.010, height=0.013, material="M_Bare"))
        p.append(add_box(f"SideHandleMount{s}", (0.026, 0.20, 0.09), (s * 0.505, -0.08, 1.34), "M_Olive", bevel=0.008))
    # ---- open rack frame ---------------------------------------------------
    p.append(add_box("RackBack", (0.86, 0.045, 1.70), (0.0, 0.318, 0.99), "M_Black", bevel=0.012))
    for s in (-1.0, 1.0):
        p.append(add_box(f"RackPost{s}", (0.060, 0.085, 1.75), (s * 0.445, 0.352, 0.99), "M_Gunmetal", bevel=0.016))
        p.append(bolts(f"PostBolts{s}", [(s * 0.445, 0.398, z) for z in spread(0.20, 1.78, 9)], "Y", radius=0.010, height=0.013, material="M_Bare"))
    p.append(add_box("RackTopRail", (0.94, 0.085, 0.055), (0.0, 0.352, 1.838), "M_Gunmetal", bevel=0.016))
    p.append(add_box("RackBottomRail", (0.94, 0.085, 0.060), (0.0, 0.352, 0.145), "M_Gunmetal", bevel=0.016))
    fy = 0.382            # front face plane of the equipment units
    pc0 = lambda z: (0.0, fy, z)
    # ---- Unit E (top, z 1.47..1.80): louvered door + stencil ----------------
    p.append(add_box("UpperDoor", (0.78, 0.034, 0.32), (0.0, 0.365, 1.640), "M_Olive", bevel=0.014))
    rect_rivets(p, "UpperDoorRivets", (0.0, fy, 1.640), 0.0, 0.78, 0.32, nx=4, nz=3, dy=0.0, radius=0.009, height=0.012, inset=0.026)
    louvers(p, "UpperVent", (0.0, fy, 1.662), 0.0, 0.64, 0.20, slats=4, dy=0.0, depth=0.032, frame="M_Steel_Dark", slat="M_Steel_Light", backing="M_Black", bar=0.018, tilt=0.55, rivets=False)
    stencil_row(p, "UpperStencil", (0.0, fy, 1.640), 0.0, 0.004, -0.27, -0.128, [(0.0, 0.030), (0.038, 0.016), (0.064, 0.026), (0.098, 0.018), (0.126, 0.028), (0.166, 0.016), (0.192, 0.026), (0.232, 0.018), (0.258, 0.024), (0.298, 0.016)], h=0.020, thick=0.008)
    # ---- Unit D (z 1.15..1.44): analog meter panel ----------------------------
    p.append(add_box("MeterPanel", (0.78, 0.034, 0.28), (0.0, 0.365, 1.300), "M_Gunmetal", bevel=0.014))
    rect_rivets(p, "MeterPanelRivets", (0.0, fy, 1.300), 0.0, 0.78, 0.28, nx=4, nz=3, dy=0.0, radius=0.009, height=0.012, inset=0.026)
    gauge(p, "MeterGaugeA", (-0.235, fy, 1.335), 0.0, r=0.058, roll=0.55)
    gauge(p, "MeterGaugeB", (0.0, fy, 1.335), 0.0, r=0.058, roll=-0.35)
    gauge(p, "MeterGaugeC", (0.235, fy, 1.335), 0.0, r=0.058, roll=0.40)
    _label_bar(p, "MeterTagA", (-0.235, fy, 1.205), 0.0, 0.0, 0.0, w=0.11, h=0.016, dy=0.002)
    _label_bar(p, "MeterTagB", (0.0, fy, 1.205), 0.0, 0.0, 0.0, w=0.11, h=0.016, dy=0.002)
    _label_bar(p, "MeterTagC", (0.235, fy, 1.205), 0.0, 0.0, 0.0, w=0.11, h=0.016, dy=0.002)
    for k, sx in enumerate((-0.29, -0.235, -0.18, 0.18, 0.235, 0.29)):
        toggle(p, f"MeterToggle{k}", (sx, fy, 1.205), 0.0, up=(k % 2 == 0), s=0.82)
    # ---- Unit C (z 0.79..1.13): reel-to-reel tape drive ----------------------
    p.append(add_box("TapePanel", (0.78, 0.034, 0.32), (0.0, 0.365, 0.955), "M_Olive", bevel=0.014))
    rect_rivets(p, "TapePanelRivets", (0.0, fy, 0.955), 0.0, 0.78, 0.32, nx=4, nz=3, dy=0.0, radius=0.009, height=0.012, inset=0.026)
    p.append(add_box("TapeWindow", (0.58, 0.016, 0.20), (0.0, fy + 0.004, 0.985), "M_Black", bevel=0.008))
    tape_reel(p, "TapeReelL", (-0.160, fy + 0.014, 0.985), 0.0, R=0.074, tape="M_Khaki", flange="M_Steel_Light", hub="M_Steel_Dark", roll0=0.2)
    tape_reel(p, "TapeReelR", (0.160, fy + 0.014, 0.985), 0.0, R=0.074, tape="M_Khaki", flange="M_Steel_Light", hub="M_Steel_Dark", roll0=0.9)
    p.append(add_box("TapeHead", (0.065, 0.028, 0.040), (0.0, fy + 0.012, 0.955), "M_Steel_Dark", bevel=0.006))
    p.append(add_box("TapeStrip", (0.20, 0.010, 0.012), (0.0, fy + 0.018, 0.915), "M_Khaki", bevel=0.0))
    for k, (kx, r) in enumerate(((-0.300, 0.022), (-0.238, 0.022), (0.300, 0.026))):
        knob(p, f"TapeKnob{k}", (kx, fy + 0.006, 0.838), 0.0, r=r, depth=0.026, body="M_Rubber" if k < 2 else "M_Black", cap="M_Steel_Light", roll=0.4 + k * 0.7, segs=10)
    lamp(p, "TapeLampA", (0.205, fy + 0.006, 0.838), 0.0, r=0.010, mat="E_Amber")
    lamp(p, "TapeLampB", (0.245, fy + 0.006, 0.838), 0.0, r=0.010, mat="E_Green")
    stencil_row(p, "TapeStencil", (0.0, fy, 0.955), 0.0, 0.006, -0.10, -0.108, [(0.0, 0.060), (0.070, 0.018), (0.096, 0.044), (0.148, 0.020)], h=0.014, thick=0.008)
    # ---- Unit B (z 0.50..0.78): relay / switch panel --------------------------
    p.append(add_box("RelayPanel", (0.78, 0.034, 0.26), (0.0, 0.365, 0.640), "M_Gunmetal", bevel=0.014))
    rect_rivets(p, "RelayPanelRivets", (0.0, fy, 0.640), 0.0, 0.78, 0.26, nx=4, nz=3, dy=0.0, radius=0.009, height=0.012, inset=0.026)
    gauge(p, "RelayGaugeL", (-0.262, fy, 0.685), 0.0, r=0.050, roll=0.45)
    gauge(p, "RelayGaugeR", (0.262, fy, 0.685), 0.0, r=0.050, roll=-0.50)
    p.append(add_box("RelaySwitchStrip", (0.30, 0.014, 0.062), (0.0, fy + 0.004, 0.585), "M_Steel_Dark", bevel=0.008))
    for k, sx in enumerate(spread(-0.115, 0.115, 4)):
        toggle(p, f"RelayToggle{k}", (sx, fy + 0.014, 0.585), 0.0, up=(k % 2 == 0), s=0.95)
    for k, (sx, mat) in enumerate(((-0.060, "E_Amber"), (0.0, "M_Black"), (0.060, "E_Green"), (0.0, None))):
        if mat is not None:
            lamp(p, f"RelayLamp{k}", (sx, fy + 0.006, 0.700), 0.0, r=0.010, mat=mat)
    _label_bar(p, "RelayTag", (0.0, fy, 0.640), 0.0, 0.0, 0.070, w=0.14, h=0.018, dy=0.004)
    # ---- Unit A (z 0.18..0.46): louvered vent door ----------------------------
    p.append(add_box("LowerDoor", (0.78, 0.034, 0.27), (0.0, 0.365, 0.325), "M_Olive", bevel=0.014))
    rect_rivets(p, "LowerDoorRivets", (0.0, fy, 0.325), 0.0, 0.78, 0.27, nx=4, nz=3, dy=0.0, radius=0.009, height=0.012, inset=0.026)
    louvers(p, "LowerVent", (0.0, fy, 0.325), 0.0, 0.64, 0.18, slats=4, dy=0.0, depth=0.032, frame="M_Steel_Dark", slat="M_Gunmetal_Light", backing="M_Black", bar=0.018, tilt=0.55)
    # ---- latch handle + hinges + lock ----------------------------------------
    p.append(add_box("HandleBar", (0.028, 0.040, 0.34), (0.420, 0.430, 1.00), "M_Steel_Light", bevel=0.010))
    for z in (0.865, 1.135):
        p.append(add_box(f"HandleBr{z}", (0.050, 0.055, 0.050), (0.425, 0.402, z), "M_Steel_Dark", bevel=0.010))
    p.append(add_box("RackLock", (0.080, 0.028, 0.12), (0.420, 0.398, 1.545), "M_Gunmetal_Light", bevel=0.010))
    p.append(add_cyl("RackLockCyl", 0.024, 0.030, (0.420, 0.420, 1.555), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=10, bevel=0.005))
    p.append(add_box("RackLockSlot", (0.036, 0.008, 0.008), (0.420, 0.438, 1.555), "M_Black", rot=(0.0, 0.5, 0.0), bevel=0.0))
    for k, hz in enumerate((0.34, 1.00, 1.66)):
        p.append(add_cyl(f"Hinge{k}", 0.026, 0.13, (-0.452, 0.398, hz), "M_Gunmetal_Light", segs=8, bevel=0.005))
    # ---- top cable bundle + tray + rear vent ---------------------------------
    for k, (x, r, m) in enumerate(((0.10, 0.036, "M_Rubber"), (-0.04, 0.032, "M_Rubber"), (-0.20, 0.028, "M_Copper"), (0.25, 0.024, "M_Rubber"))):
        p.append(add_tube(f"TopCable{k}", [(x, -0.10, 1.945), (x + 0.03, -0.30, 1.955), (x + 0.04, -0.42, 1.90), (x + 0.04, -0.46, 1.76), (x + 0.04, -0.44, 1.55)], r, m, sides=8, samples=4))
    p.append(add_box("TopTray", (0.72, 0.24, 0.035), (-0.02, -0.24, 1.958), "M_Steel_Dark", bevel=0.010))
    p.append(add_box("RearPanel", (0.72, 0.03, 0.60), (0.0, -0.378, 0.52), "M_Gunmetal", bevel=0.018))
    louvers(p, "RearVent", (0.0, -0.394, 0.52), PI, 0.56, 0.42, slats=5, dy=0.0, depth=0.03, frame="M_Steel_Dark", slat="M_Steel", backing="M_Black", bar=0.018, tilt=0.5)
    # ---- bunker wear ---------------------------------------------------------
    p.append(add_clump("RackMossL", (-0.43, 0.36, 0.125), (0.18, 0.12, 0.08), "M_Moss_Dark", seed=171, blobs=4))
    p.append(add_clump("RackMossR", (0.42, -0.30, 0.125), (0.15, 0.17, 0.07), "M_Moss", seed=175, blobs=3))
    p.append(add_clump("RackMossTop", (-0.20, 0.10, 1.972), (0.26, 0.20, 0.035), "M_Moss_Dark", seed=172, blobs=4))
    _drip(p, "RackRustA", (0.34, fy, 0.50), 0.16, width=0.05, thick=0.018, mat="M_Rust", seed=173)
    _drip(p, "RackRustB", (-0.30, fy, 1.46), 0.24, width=0.055, thick=0.020, mat="M_Rust_Dark", seed=174)
    _drip(p, "RackRustC", (0.28, fy, 1.15), 0.22, width=0.045, thick=0.018, mat="M_Rust", seed=176)
    _drip(p, "RackRustD", (-0.24, fy, 0.80), 0.20, width=0.045, thick=0.018, mat="M_Rust", seed=177)
    _chip(p, "RackChipA", (0.485, 0.22, 1.66), (0.03, 0.06, 0.07), "M_Bare", seed=178, blobs=2)
    _chip(p, "RackChipB", (-0.39, 0.386, 0.20), (0.05, 0.02, 0.04), "M_Bare", seed=179, blobs=2)
    _chip(p, "RackChipC", (0.42, 0.36, 1.10), (0.04, 0.03, 0.06), "M_Bare", seed=180, blobs=2)
    p.append(add_box("RackTape", (0.24, 0.03, 0.05), (0.16, 0.390, 0.455), "M_Khaki", rot=(0.0, 0.05, 0.0), bevel=0.006))
    p.append(add_box("RackNote", (0.085, 0.006, 0.065), (-0.20, 0.386, 1.458), "M_Sheet", rot=(0.0, 0.0, 0.08), bevel=0.0))
    join(p, "Server_Rack", pivot=(0.0, 0.0, 0.0))
    return finish_asset()
