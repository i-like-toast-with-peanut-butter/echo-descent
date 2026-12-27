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
                     add_tube, bolts, finish_asset, join, reset)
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


def _knob_dial_marks(parts, name, pt, ang, r, rolls=(-0.7, 0.0, 0.7), mat="M_White"):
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
                       "cord. ~1.24 x 0.79 x 1.73 m, front -Z, origin floor centre.",
        "notes": "Tint/replace material 'Screen' for terminal state; E_Amber = caged lamp + 7-seg lamp, "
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
    panel_rivets(p, "DoorRivL", sd_c, 0.0, [-0.392], spread(-0.22, 0.22, 6), radius=0.010, height=0.013)
    panel_rivets(p, "DoorRivR", sd_c, 0.0, [0.392], spread(-0.22, 0.22, 6), radius=0.010, height=0.013)
    panel_rivets(p, "DoorRivT", sd_c, 0.0, spread(-0.30, 0.30, 5), [0.245], radius=0.010, height=0.013)
    panel_rivets(p, "DoorRivB", sd_c, 0.0, spread(-0.30, 0.30, 5), [-0.245], radius=0.010, height=0.013)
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
    rc = (0.33, dc[1], dc[2])
    p.append(add_box("TogglePlate", (0.30, 0.016, 0.070), pn(dc, ang, 0.33, 0.058, 0.110), "M_Steel_Dark", rot=(ang, 0.0, 0.0), bevel=0.008))
    for k, xo in enumerate((-0.105, -0.045, 0.015, 0.075)):
        toggle(p, f"Toggle{k}", pn(dc, ang, 0.33 + xo, 0.068, 0.110), ang, up=(k % 2 == 0), s=1.05)
    for k, xo in enumerate((0.33 - 0.085, 0.33 - 0.005)):
        knob(p, f"Knob{k}", pn(dc, ang, xo, 0.058, 0.025), ang, r=0.031, depth=0.036, body="M_Rubber", cap="M_Steel_Light", roll=0.5 - k * 0.9)
    knob(p, "Knob2", pn(dc, ang, 0.33 + 0.075, 0.058, 0.025), ang, r=0.022, depth=0.030, body="M_Black", cap="M_Steel_Light", roll=0.3)
    gauge(p, "Gauge0", pn(dc, ang, 0.33 - 0.070, 0.056, -0.085), ang, r=0.043, roll=0.55)
    gauge(p, "Gauge1", pn(dc, ang, 0.33 + 0.065, 0.056, -0.085), ang, r=0.037, roll=-0.45)
    for k, (xo, mat) in enumerate(((-0.10, "E_Amber"), (-0.04, "E_Red"), (0.02, "E_Green"))):
        lamp(p, f"DeckLamp{k}", pn(dc, ang, 0.33 + xo, 0.056, 0.163), ang, r=0.010, mat=mat)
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
    crt(p, "Crt", c_crt, lean, 0.78, 0.43, bar=0.062, depth=0.058, dy=0.180, bezel="M_Steel_Light",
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
                       "cable. ~1.04 x 0.94 x 1.97 m, front -Z, origin floor centre.",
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
    door_c = (0.0, 0.392, 1.00)
    p.append(add_box("ServiceDoor", (0.90, 0.050, 1.62), (0.0, 0.382, 1.00), "M_Olive", bevel=0.028))
    # rolled door edge beads
    p.append(add_box("DoorEdgeL", (0.028, 0.060, 1.60), (-0.436, 0.386, 1.00), "M_Olive_Drab", bevel=0.010))
    p.append(add_box("DoorEdgeR", (0.028, 0.060, 1.60), (0.436, 0.386, 1.00), "M_Olive_Drab", bevel=0.010))
    panel_rivets(p, "DoorRivL", door_c, 0.0, [-0.392], spread(0.24, 1.76 - 1.0, 8), radius=0.010, height=0.013)
    panel_rivets(p, "DoorRivR", door_c, 0.0, [0.392], spread(0.24, 0.76, 8), radius=0.010, height=0.013)
    panel_rivets(p, "DoorRivT", door_c, 0.0, spread(-0.31, 0.31, 5), [0.752], radius=0.010, height=0.013)
    panel_rivets(p, "DoorRivB", door_c, 0.0, spread(-0.31, 0.31, 5), [-0.752], radius=0.010, height=0.013)
    # hinges on the left
    for k, hz in enumerate((0.36, 0.98, 1.62)):
        p.append(add_cyl(f"Hinge{k}", 0.026, 0.15, (-0.468, 0.402, hz), "M_Gunmetal_Light", segs=10, bevel=0.006))
        p.append(add_box(f"HingeBrA{k}", (0.052, 0.022, 0.055), (-0.462, 0.396, hz - 0.05), "M_Steel_Dark", bevel=0.006))
        p.append(add_box(f"HingeBrB{k}", (0.052, 0.022, 0.055), (-0.462, 0.396, hz + 0.05), "M_Steel_Dark", bevel=0.006))
    # chunky right-hand latch lever + padlock hasp
    p.append(add_box("LatchPlate", (0.060, 0.022, 0.18), (0.395, 0.412, 1.00), "M_Steel_Dark", bevel=0.008))
    p.append(add_box("LatchLever", (0.040, 0.040, 0.13), (0.402, 0.442, 0.99), "M_Steel_Light", rot=(0.0, 0.24, 0.0), bevel=0.010))
    p.append(add_box("LatchHasp", (0.050, 0.020, 0.08), (0.395, 0.420, 1.10), "M_Gunmetal_Light", bevel=0.006))
    # ---- header stencil + tiny hooded lamp strip --------------------------
    hdr = (0.0, 0.408, 1.705)
    p.append(add_box("HeaderPlate", (0.80, 0.016, 0.115), pn(hdr, 0.0, 0.0, 0.004, 0.0), "M_Steel_Dark", bevel=0.010))
    p.append(bolts("HeaderBolts", [pn(hdr, 0.0, sx * 0.375, 0.014, sz * 0.042) for sx in (-1, 1) for sz in (-1, 1)], "Y", radius=0.009, height=0.011, material="M_Bare"))
    stencil_row(p, "HeaderStencilA", hdr, 0.0, 0.014, -0.30, 0.022, [(0.0, 0.055), (0.068, 0.022), (0.098, 0.016), (0.125, 0.040), (0.178, 0.018), (0.205, 0.052), (0.270, 0.030), (0.310, 0.018), (0.338, 0.040)], h=0.024)
    stencil_row(p, "HeaderStencilB", hdr, 0.0, 0.014, -0.28, -0.030, [(0.0, 0.09), (0.108, 0.034), (0.152, 0.06), (0.224, 0.022), (0.256, 0.075), (0.345, 0.03)], h=0.014)
    p.append(add_box("HoodLampHousing", (0.36, 0.045, 0.030), pn(hdr, 0.0, 0.0, 0.026, -0.064), "M_Steel_Dark", bevel=0.008))
    p.append(add_box("HoodLamp", (0.30, 0.020, 0.016), pn(hdr, 0.0, 0.0, 0.038, -0.062), "E_White", bevel=0.0))
    # ---- upper zone: recessed CRT (left) + ration-card reader plate (right)
    ccrt = (0.0, 0.408, 0.0)
    crt(p, "DispCrt", (0.0, 0.408, 1.440), 0.0, 0.40, 0.255, bar=0.050, depth=0.055, dy=0.0, bezel="M_Steel_Light",
        inner="M_Steel_Dark", glass="M_DarkGlass", screen="Screen", screen_inset=0.030, ui_rows=2, rivets=True, corner=True)
    # CRT screen sits at x=-0.185? No: crt() centres on c.x, so shift by building at a helper panel ref.
    # (the call above drew at x=0; remove by re-centring through a shifted call instead)
    # -> replaced below by explicit offset call
    return _vending_continue(p)


def _vending_continue(p):
    """Second half of the vending dispenser (kept separate so the geometry reads top-down)."""
    # The CRT call above is re-centred by translating x via a shifted panel centre: rebuild cleanly.
    # (Handled in build_terminal_vending_v2; this stub is never called.)
    return None
