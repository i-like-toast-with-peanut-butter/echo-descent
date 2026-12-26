"""Facility / Hub kit assets: terminals, interactive props, doors, crates and industrial dressing.

All assets are built with Blender +Y as FRONT (= Godot -Z), origin at floor center unless
the manifest / docstring notes a wall or hinge pivot. See finish_asset()/asset_manifest.json.
"""
import math

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_prism, add_puddle, add_raw,
                     add_sphere, add_streak, add_torus, add_tube, bake_local, bolts, finish_asset,
                     join, reset, set_pivot)
from mathutils import Matrix, Vector


# ---------------------------------------------------------------------------
# local helpers
# ---------------------------------------------------------------------------

def _rx(off_y, off_z, ang):
    """Rotate a (y, z) offset about X by ang; returns (0, y, z)."""
    return (0.0, off_y * math.cos(ang) - off_z * math.sin(ang), off_y * math.sin(ang) + off_z * math.cos(ang))


def _keys(parts, name, cx, cy, cz, cols, rows, pitch_x, pitch_z, mat_keys, mat_alt=None, rot=(0.0, 0.0, 0.0),
          size=(0.04, 0.02, 0.03), alt_idx=(2,), plane="XZ", ang=-0.40):
    """Grid of keycap boxes on a deck plane. plane='XZ' => keys laid on a deck tilted by rot about X;
    plane='XY' => flat grid facing +Y."""
    idx = 0
    for r in range(rows):
        for c in range(cols):
            if plane == "XY":
                # keys face +Y, grid spans X (cols) and Z (rows, top row highest)
                x = cx + (c - (cols - 1) * 0.5) * pitch_x
                z = cz + (r - (rows - 1) * 0.5) * pitch_z
                m = mat_alt if (mat_alt and idx in alt_idx) else mat_keys
                parts.append(add_box(f"{name}{idx}", (size[0], 0.022, size[2]), (x, cy, z), m, bevel=0.005))
            else:
                lx = (c - (cols - 1) * 0.5) * pitch_x
                lz = (r - (rows - 1) * 0.5) * pitch_z
                # local deck plane (x, y small, z); tilt about X by ang
                oy = -lz * math.sin(ang) + 0.03 * math.cos(ang)
                oz = lz * math.cos(ang) + 0.03 * math.sin(ang)
                m = mat_alt if (mat_alt and idx in alt_idx) else mat_keys
                parts.append(add_box(f"{name}{idx}", (size[0], 0.03, size[2]), (cx + lx, cy + oy, cz + oz), m,
                                     rot=(ang, 0.0, 0.0), bevel=0.005))
            idx += 1


def _hazard(parts, name, x0, x1, y, z, n=8, w=0.055, h=0.16, tilt=0.6, mat="M_Amber", thick=0.022):
    step = (x1 - x0) / n
    for i in range(n):
        x = x0 + (i + 0.5) * step
        parts.append(add_box(f"{name}{i}", (w, thick, h), (x, y, z), mat, rot=(0.0, tilt, 0.0), bevel=0.008))


# ---------------------------------------------------------------------------
# terminal_hub
# ---------------------------------------------------------------------------

def _terminal_hub():
    reset("terminal_hub", meta={
        "category": "facility_kit",
        "description": "Bunker terminal kiosk: chunky worn steel pedestal, angled CRT screen (material "
                       "'Screen'), analog keypad deck, radio antenna + caged amber beacon, rust/moss. "
                       "~1.08 x 0.72 x 1.71 m, front -Z, origin floor centre.",
        "notes": "Tint/replace material 'Screen' for terminal state; dim E_Amber kick strip = power lamp.",
    })
    p = []
    # base + kick plinth
    p.append(add_box("BasePlate", (1.08, 0.72, 0.075), (0, 0, 0.0375), "M_Steel_Dark", bevel=0.022))
    p.append(add_box("Kick", (0.94, 0.60, 0.10), (0, -0.02, 0.125), "M_Black", bevel=0.02))
    p.append(add_box("KickStrip", (0.72, 0.03, 0.028), (0, 0.292, 0.118), "E_Amber", bevel=0.008))
    # pedestal
    p.append(add_box("Pedestal", (0.88, 0.52, 0.70), (0, -0.03, 0.52), "M_Steel_Dark", bevel=0.04))
    p.append(add_box("ServiceDoor", (0.68, 0.045, 0.48), (0, 0.225, 0.50), "M_Teal_Paint", bevel=0.025))
    p.append(add_box("ServiceKickRust", (0.68, 0.035, 0.055), (0, 0.235, 0.275), "M_Rust", bevel=0.012))
    for i in range(3):
        p.append(add_box(f"ServiceVent{i}", (0.44, 0.02, 0.022), (-0.04, 0.252, 0.40 + i * 0.045), "M_Black", bevel=0.006))
    p.append(add_box("ServiceHandle", (0.05, 0.035, 0.14), (0.26, 0.255, 0.56), "M_Steel_Light", bevel=0.012))
    p.append(add_sphere("ServiceLed", 0.016, (0.26, 0.258, 0.66), "E_Amber", subdiv=1))
    # side fins, vents and hazard panels
    for s in (-1.0, 1.0):
        p.append(add_box(f"SideFin{s}", (0.095, 0.44, 0.50), (s * 0.465, -0.05, 0.55), "M_Steel", bevel=0.028))
        p.append(add_box(f"SideFinStripe{s}", (0.03, 0.32, 0.045), (s * 0.517, -0.05, 0.70), "M_Amber", bevel=0.008))
        for i in range(4):
            p.append(add_box(f"SideVent{s}_{i}", (0.02, 0.30, 0.024), (s * 0.516, -0.05, 0.40 + i * 0.045), "M_Black", bevel=0.006))
    _hazard(p, "BaseHazard", -0.44, 0.44, 0.352, 0.037, n=8, w=0.05, h=0.05, tilt=0.6, thick=0.018)
    # deck (front edge tilted down: ang negative)
    ang = -0.40
    p.append(add_box("Deck", (0.98, 0.42, 0.075), (0, 0.13, 0.955), "M_Steel_Dark", rot=(ang, 0, 0), bevel=0.025))
    oy, oz = _rx(0.0, 0.045, ang)[1], _rx(0.0, 0.045, ang)[2]
    p.append(add_box("DeckPlate", (0.88, 0.32, 0.022), (0, 0.13 + oy, 0.955 + oz), "M_Rubber", rot=(ang, 0, 0), bevel=0.012))
    _keys(p, "Key", -0.22, 0.13, 0.955, 5, 3, 0.07, 0.062, "M_White", "M_Amber", alt_idx=(0, 14), ang=ang,
          size=(0.048, 0.02, 0.036))
    p.append(add_box("KeyCyan", (0.13, 0.03, 0.038), (-0.22 + 2 * 0.07, 0.13 + _rx(0, -0.062, ang)[1] + 0.02, 0.955 + _rx(0, -0.062, ang)[2]),
                     "E_Cyan", rot=(ang, 0, 0), bevel=0.008))
    # trackball + knobs on the right of the deck
    base_off = _rx(0.0, 0.05, ang)
    p.append(add_sphere("Trackball", 0.042, (0.33, 0.13 + base_off[1] + 0.01, 0.955 + base_off[2] + 0.02), "M_Steel_Light", subdiv=2))
    p.append(add_cyl("DeckKnobA", 0.028, 0.035, (0.24, 0.13 + base_off[1], 0.955 + base_off[2] + 0.01), "M_Steel_Dark",
                     rot=(ang + PI * 0.5, 0, 0), segs=10, bevel=0.006))
    p.append(add_cyl("DeckKnobB", 0.028, 0.035, (0.165, 0.13 + base_off[1] + 0.055, 0.955 + base_off[2] + 0.022), "M_Amber",
                     rot=(ang + PI * 0.5, 0, 0), segs=10, bevel=0.006))
    # speaker grille bars under deck
    for i in range(4):
        p.append(add_box(f"DeckGrille{i}", (0.62, 0.02, 0.018), (0, 0.30, 0.80 + i * 0.035), "M_Black", bevel=0.005))
    # CRT screen housing (leans back: ang positive)
    lean = 0.20
    hc = (0.0, -0.055, 1.305)
    p.append(add_box("ScreenHousing", (0.93, 0.21, 0.50), hc, "M_Steel_Dark", rot=(lean, 0, 0), bevel=0.045))
    # local offsets from housing centre rotated by lean
    def sc(off_y, off_z, x=0.0):
        o = _rx(off_y, off_z, lean)
        return (hc[0] + x, hc[1] + o[1], hc[2] + o[2])
    p.append(add_box("ScreenBezel", (0.84, 0.05, 0.415), sc(0.105, 0.0), "M_Black", rot=(lean, 0, 0), bevel=0.022))
    p.append(add_box("Screen", (0.74, 0.03, 0.335), sc(0.135, 0.005), "Screen", rot=(lean, 0, 0), bevel=0.012))
    # UI blocks on the CRT
    p.append(add_box("UiBarTop", (0.58, 0.012, 0.03), sc(0.153, 0.11, -0.05), "M_Black", rot=(lean, 0, 0), bevel=0.004))
    p.append(add_box("UiBarMid", (0.40, 0.012, 0.028), sc(0.153, 0.05, -0.14), "M_Black", rot=(lean, 0, 0), bevel=0.004))
    p.append(add_box("UiBarLow", (0.52, 0.012, 0.03), sc(0.153, -0.04, -0.08), "M_Black", rot=(lean, 0, 0), bevel=0.004))
    p.append(add_box("UiBarLow2", (0.24, 0.012, 0.028), sc(0.153, -0.115, 0.03), "M_Black", rot=(lean, 0, 0), bevel=0.004))
    p.append(add_box("UiCursor", (0.05, 0.014, 0.034), sc(0.155, -0.115, 0.20), "E_Cyan", rot=(lean, 0, 0), bevel=0.004))
    # hood / sun visor
    p.append(add_box("ScreenHood", (0.97, 0.15, 0.045), sc(0.14, 0.265), "M_Steel_Dark", rot=(lean, 0, 0), bevel=0.018))
    p.append(add_box("HoodAmber", (0.42, 0.03, 0.02), sc(0.212, 0.27), "M_Amber", rot=(lean, 0, 0), bevel=0.006))
    # painted screen side trims (worn ochre paint instead of neon bars)
    for s in (-1.0, 1.0):
        p.append(add_box(f"ScreenSideTrim{s}", (0.032, 0.035, 0.36), sc(0.06, 0.0, s * 0.482), "M_Amber", rot=(lean, 0, 0), bevel=0.01))
        p.append(add_box(f"HoodBracket{s}", (0.04, 0.12, 0.07), sc(0.10, 0.265, s * 0.44), "M_Steel", rot=(lean, 0, 0), bevel=0.012))
    # top radio gear: transmitter pod, whip antenna and caged failing amber beacon
    p.append(add_box("RadioPod", (0.42, 0.20, 0.075), (0.0, -0.16, 1.585), "M_Steel_Dark", rot=(0.15, 0, 0), bevel=0.025))
    p.append(add_box("RadioPodInset", (0.26, 0.03, 0.045), (0.0, -0.065, 1.585), "M_Olive", rot=(0.15, 0, 0), bevel=0.012))
    p.append(add_cyl("BeaconHousing", 0.068, 0.06, (0.14, -0.16, 1.632), "M_Steel_Dark", segs=12, bevel=0.012))
    p.append(add_sphere("BeaconDome", 0.055, (0.14, -0.16, 1.672), "E_Amber", scale=(1.0, 1.0, 0.92), subdiv=2))
    p.append(add_torus("BeaconCageA", 0.06, 0.008, (0.14, -0.16, 1.67), "M_Steel_Dark", major_segs=14, minor_segs=5))
    p.append(add_torus("BeaconCageB", 0.06, 0.008, (0.14, -0.16, 1.67), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=14, minor_segs=5))
    p.append(add_cyl("RadioAntennaBase", 0.028, 0.07, (-0.16, -0.22, 1.655), "M_Steel_Light", segs=8))
    p.append(add_tube("RadioAntenna", [(-0.16, -0.22, 1.68), (-0.175, -0.235, 1.76), (-0.185, -0.24, 1.83)],
                      [0.011, 0.007, 0.004], "M_Steel_Light", sides=6, samples=3))
    p.append(add_tube("RadioAntCable", [(0.02, -0.19, 1.63), (0.06, -0.25, 1.58), (0.10, -0.24, 1.52), (0.16, -0.19, 1.49)],
                      0.014, "M_Rubber", sides=6, samples=3))
    p.append(add_clump("BeaconRust", (0.14, -0.10, 1.60), (0.10, 0.07, 0.03), "M_Rust", seed=45, blobs=2))
    # back cable bundle + vent
    p.append(add_tube("BackCableA", [(0.20, 0.14, 0.72), (0.26, -0.02, 0.82), (0.30, -0.2, 1.02), (0.24, -0.2, 1.13)],
                      0.03, "M_Rubber", sides=8, samples=4))
    p.append(add_tube("BackCableB", [(-0.18, 0.14, 0.72), (-0.25, -0.04, 0.80), (-0.31, -0.2, 1.0), (-0.25, -0.2, 1.12)],
                      0.026, "M_Rubber", sides=8, samples=4))
    for i in range(4):
        p.append(add_box(f"BackVent{i}", (0.56, 0.02, 0.026), (0.0, -0.295, 0.42 + i * 0.048), "M_Black", bevel=0.006))
    p.append(add_box("BackPanel", (0.74, 0.035, 0.50), (0.0, -0.285, 0.56), "M_Steel", bevel=0.022))
    p.append(add_box("BackPanelTeal", (0.46, 0.03, 0.12), (0.0, -0.305, 0.78), "M_Teal_Paint", bevel=0.016))
    p.append(bolts("BaseBolt", [(-0.49, 0.33, 0.07), (0.49, 0.33, 0.07), (-0.49, -0.33, 0.07), (0.49, -0.33, 0.07)], "Z", radius=0.022, height=0.02))
    # --- bunker weathering: moss creeping over the base, rust drips, grime patches --------
    p.append(add_clump("BaseMossL", (-0.40, 0.27, 0.085), (0.24, 0.18, 0.075), "M_Moss_Dark", seed=41, blobs=4))
    p.append(add_clump("BaseMossR", (0.44, -0.24, 0.085), (0.18, 0.22, 0.06), "M_Moss", seed=42, blobs=3))
    p.append(add_clump("SideLichen", (0.50, -0.22, 1.02), (0.045, 0.16, 0.09), "M_Lichen", seed=46, blobs=3))
    p.append(add_streak("ServiceRust", (0.245, 0.253, 0.74), 0.22, width=0.05, thick=0.02, mat="M_Rust", seed=43))
    p.append(add_streak("PedRustR", (-0.30, 0.243, 0.86), 0.16, width=0.04, thick=0.018, mat="M_Rust_Dark", seed=44))
    p.append(add_box("HoodTape", (0.22, 0.025, 0.05), (-0.22, 0.30, 1.585), "M_Khaki", rot=(lean, 0.1, 0.0), bevel=0.008))
    join(p, "Terminal_Hub", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# terminal_vending
# ---------------------------------------------------------------------------

def _terminal_vending():
    reset("terminal_vending", meta={
        "category": "facility_kit",
        "description": "Old military/industrial supply dispenser: olive-drab cabinet, murky glass front "
                       "with dusty shelves and cans/vials, card reader + analog keypad, chipped hazard "
                       "band, failing amber header sign. ~1.0 x 0.86 x 1.95 m, front -Z, origin floor centre.",
        "notes": "Glass uses alpha-blended M_Glass; dim interior strips E_White; header sign E_Amber.",
    })
    p = []
    # skid + cabinet
    p.append(add_box("BaseSkid", (1.0, 0.78, 0.08), (0, 0.0, 0.04), "M_Steel_Dark", bevel=0.022))
    p.append(add_box("Cabinet", (0.96, 0.72, 1.78), (0, -0.02, 0.97), "M_Olive", bevel=0.05))
    p.append(add_box("TopCap", (1.0, 0.76, 0.085), (0, -0.02, 1.905), "M_Steel_Dark", bevel=0.03))
    # front pillar frame
    for s in (-1.0, 1.0):
        p.append(add_box(f"FrontPillar{s}", (0.075, 0.06, 1.46), (s * 0.443, 0.345, 1.09), "M_Steel_Dark", bevel=0.02))
    p.append(add_box("FrontHeader", (0.92, 0.06, 0.20), (0, 0.345, 1.76), "M_Steel_Dark", bevel=0.022))
    p.append(add_box("FrontBottomPanel", (0.92, 0.06, 0.50), (0, 0.345, 0.44), "M_Steel_Dark", bevel=0.022))
    # header sign + price display
    p.append(add_box("HeaderSign", (0.60, 0.03, 0.085), (-0.05, 0.382, 1.79), "E_Amber", bevel=0.012))
    p.append(add_box("HeaderPriceDisplay", (0.17, 0.03, 0.10), (0.33, 0.382, 1.78), "Screen", bevel=0.01))
    p.append(add_box("HeaderTrim", (0.76, 0.03, 0.022), (0, 0.385, 1.705), "M_Steel_Light", bevel=0.006))
    # display interior
    p.append(add_box("InteriorBack", (0.70, 0.04, 1.12), (-0.055, 0.19, 1.06), "M_Black", bevel=0.01))
    for s in (-1.0, 1.0):
        p.append(add_box(f"InteriorGlowBar{s}", (0.028, 0.035, 1.08), (-0.055 + s * 0.325, 0.23, 1.06), "E_White", bevel=0.008))
    shelf_z = [0.58, 0.82, 1.06, 1.30]
    for z in shelf_z:
        p.append(add_box("Shelf", (0.68, 0.20, 0.026), (-0.055, 0.255, z), "M_Steel_Light", bevel=0.008))
        p.append(add_box("ShelfTrim", (0.67, 0.02, 0.03), (-0.055, 0.355, z + 0.004), "M_Amber", bevel=0.006))
    # products on shelves (med canisters + boxes + glowing vials)
    prod_mats = ["M_White", "M_Amber", "M_Rust", "M_Teal_Paint", "M_Steel_Light", "E_Green"]
    for si, z in enumerate(shelf_z):
        for k in range(6):
            x = -0.32 + k * 0.107
            m = prod_mats[(si * 2 + k * 3) % len(prod_mats)]
            if (si + k) % 3 == 0:
                p.append(add_cyl(f"Canister{si}_{k}", 0.032, 0.13, (x, 0.24, z + 0.085), "M_White" if m == "E_Green" else m,
                                 segs=8, bevel=0.008))
                p.append(add_cyl(f"CanCap{si}_{k}", 0.026, 0.03, (x, 0.24, z + 0.16), "M_Steel_Light" if m == "E_Green" else "M_Steel_Dark",
                                 segs=8))
                if m == "E_Green":
                    p.append(add_cyl(f"CanGlow{si}_{k}", 0.034, 0.03, (x, 0.24, z + 0.10), "E_Green", segs=8))
            else:
                h = 0.13 + 0.03 * ((k + si) % 3) * 0.5
                p.append(add_box(f"Product{si}_{k}", (0.078, 0.10, h), (x, 0.24, z + 0.016 + h * 0.5), m, bevel=0.012))
                p.append(add_box(f"ProductLabel{si}_{k}", (0.05, 0.015, h * 0.5), (x, 0.295, z + 0.016 + h * 0.55),
                                 "M_Black" if m != "M_White" else "M_Amber", bevel=0.004))
    # glass pane + frame
    p.append(add_box("Glass", (0.70, 0.022, 1.16), (-0.055, 0.362, 1.07), "M_Glass", bevel=0.006))
    p.append(add_box("GlassFrameTop", (0.76, 0.05, 0.05), (-0.055, 0.372, 1.665), "M_Steel_Dark", bevel=0.015))
    p.append(add_box("GlassFrameBottom", (0.76, 0.05, 0.05), (-0.055, 0.372, 0.505), "M_Steel_Dark", bevel=0.015))
    for s in (-1.0, 1.0):
        p.append(add_box(f"GlassFrameSide{s}", (0.045, 0.05, 1.16), (-0.055 + s * 0.385, 0.372, 1.085), "M_Steel_Dark", bevel=0.014))
    # consumption flap below the window
    p.append(add_box("FlapRecess", (0.56, 0.05, 0.17), (-0.055, 0.365, 0.42), "M_Black", bevel=0.018))
    p.append(add_box("Flap", (0.48, 0.04, 0.12), (-0.055, 0.40, 0.415), "M_Steel", rot=(0.22, 0, 0), bevel=0.015))
    p.append(add_box("FlapLip", (0.60, 0.035, 0.026), (-0.055, 0.385, 0.505), "M_Steel_Light", bevel=0.008))
    # hazard band bottom
    _hazard(p, "Hazard", -0.40, 0.40, 0.397, 0.19, n=9, w=0.055, h=0.17, tilt=0.6)
    p.append(add_box("HazardBacking", (0.86, 0.02, 0.19), (0, 0.377, 0.19), "M_Black", bevel=0.01))
    # control column (right pillar): reader, keypad, LEDs
    p.append(add_box("ControlPlate", (0.098, 0.03, 0.62), (0.40, 0.39, 1.27), "M_Steel", bevel=0.014))
    p.append(add_box("ReaderSlot", (0.07, 0.02, 0.016), (0.40, 0.41, 1.50), "E_Amber", bevel=0.004))
    p.append(add_box("ReaderGlow", (0.07, 0.02, 0.06), (0.40, 0.41, 1.42), "Screen", bevel=0.008))
    _keys(p, "PadKey", 0.40, 0.408, 1.28, 3, 3, 0.032, 0.048, "M_Steel_Light", "M_Amber", alt_idx=(4,), plane="XY",
          size=(0.026, 0.02, 0.038))
    p.append(add_sphere("ColLedA", 0.012, (0.40, 0.412, 1.09), "E_Green", subdiv=1))
    p.append(add_sphere("ColLedB", 0.012, (0.40, 0.412, 1.06), "E_Red", subdiv=1))
    p.append(add_cyl("Handle", 0.018, 0.52, (0.465, 0.40, 1.08), "M_Steel_Light", segs=8, bevel=0.006))
    for z in (0.84, 1.32):
        p.append(add_box("HandleBracket", (0.05, 0.06, 0.05), (0.445, 0.385, z), "M_Steel_Dark", bevel=0.01))
    # side armor ribs + bolts
    for s in (-1.0, 1.0):
        p.append(add_box(f"SideArmor{s}", (0.04, 0.56, 0.74), (s * 0.487, -0.02, 0.56), "M_Steel_Dark", bevel=0.02))
        p.append(add_box(f"SideStripe{s}", (0.03, 0.44, 0.055), (s * 0.51, -0.02, 0.87), "M_Amber", bevel=0.01))
        p.append(add_box(f"SideVentPanel{s}", (0.03, 0.40, 0.42), (s * 0.493, -0.02, 1.32), "M_Steel_Dark", bevel=0.02))
        for i in range(4):
            p.append(add_box(f"SideVentSlat{s}_{i}", (0.02, 0.34, 0.03), (s * 0.512, -0.02, 1.18 + i * 0.09), "M_Black", bevel=0.006))
    # rear compressor bulge + vents
    p.append(add_box("RearBulge", (0.66, 0.10, 0.82), (0, -0.40, 0.60), "M_Steel_Dark", bevel=0.035))
    for i in range(5):
        p.append(add_box(f"RearVent{i}", (0.50, 0.02, 0.03), (0, -0.452, 0.30 + i * 0.06), "M_Black", rot=(0.35, 0, 0), bevel=0.008))
    p.append(add_tube("PowerCable", [(-0.22, -0.40, 0.25), (-0.30, -0.46, 0.12), (-0.42, -0.48, 0.04), (-0.55, -0.50, 0.02)],
                      0.026, "M_Rubber", sides=8, samples=4))
    # --- bunker weathering: moss at base, rust drips, fading stencil plate, grime -------------
    p.append(add_clump("BaseMossL", (-0.40, 0.33, 0.085), (0.21, 0.14, 0.075), "M_Moss_Dark", seed=51, blobs=4))
    p.append(add_clump("BaseMossR", (0.42, -0.20, 0.085), (0.15, 0.22, 0.06), "M_Moss", seed=52, blobs=3))
    p.append(add_streak("FlapRust", (-0.20, 0.392, 0.505), 0.20, width=0.055, thick=0.02, mat="M_Rust", seed=53))
    p.append(add_streak("PillarRust", (0.462, 0.378, 1.52), 0.30, width=0.045, thick=0.02, mat="M_Rust_Dark", seed=54))
    p.append(add_streak("HazardRust", (0.20, 0.395, 0.20), 0.11, width=0.05, thick=0.02, mat="M_Rust", seed=55))
    p.append(add_box("StencilPlate", (0.32, 0.02, 0.10), (0.14, 0.382, 0.63), "M_White", bevel=0.01))
    p.append(add_box("StencilBarA", (0.22, 0.012, 0.02), (0.14, 0.394, 0.65), "M_Black", bevel=0.004))
    p.append(add_box("StencilBarB", (0.15, 0.012, 0.02), (0.105, 0.394, 0.615), "M_Black", bevel=0.004))
    p.append(add_box("TopTape", (0.26, 0.03, 0.03), (-0.25, 0.30, 1.705), "M_Khaki", rot=(0.0, 0.06, 0.0), bevel=0.006))
    join(p, "Terminal_Vending", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# console_coop
# ---------------------------------------------------------------------------

def _console_coop():
    reset("console_coop", meta={
        "category": "facility_kit",
        "description": "Dual-handle co-op sync console pedestal: A (E_Cyan) and B (E_Amber) glowing "
                       "pads, twin grip levers per station, central sync orb (E_Teal), status screens "
                       "(material 'Screen'). ~1.1 x 0.72 x 1.42 m, front -Z, origin floor centre.",
        "notes": "Materials E_Cyan = station A glow, E_Amber = station B glow, E_Teal = sync core.",
    })
    p = []
    # base + hazard chevrons
    p.append(add_box("BasePlate", (1.1, 0.70, 0.10), (0, 0, 0.05), "M_Steel_Dark", bevel=0.028))
    _hazard(p, "BaseHazardL", -0.50, -0.08, 0.352, 0.05, n=2, w=0.075, h=0.07, tilt=0.62, thick=0.018)
    _hazard(p, "BaseHazardR", 0.08, 0.50, 0.352, 0.05, n=2, w=0.075, h=0.07, tilt=0.62, thick=0.018)
    p.append(add_box("BaseHazardBack", (0.14, 0.02, 0.06), (0.0, 0.352, 0.05), "M_Black", bevel=0.006))
    # pedestal column
    p.append(add_box("PedestalCore", (0.72, 0.50, 0.70), (0, -0.02, 0.47), "M_Steel_Dark", bevel=0.04))
    for s in (-1.0, 1.0):
        p.append(add_box(f"PedestalWing{s}", (0.10, 0.42, 0.58), (s * 0.385, -0.02, 0.45), "M_Teal_Paint", bevel=0.026))
        p.append(add_box(f"PedestalWingTrim{s}", (0.035, 0.30, 0.30), (s * 0.44, -0.02, 0.46), "M_Steel", bevel=0.016))
        p.append(add_box(f"StationStrip{s}", (0.042, 0.03, 0.52), (s * 0.10, 0.255, 0.50), "M_Teal_Paint" if s < 0 else "M_Amber",
                         bevel=0.01))
    p.append(add_box("PedestalSpine", (0.10, 0.05, 0.56), (0, 0.25, 0.48), "M_Steel", bevel=0.016))
    for i in range(4):
        p.append(add_box(f"PedVent{i}", (0.44, 0.02, 0.024), (0, 0.26, 0.20 + i * 0.042), "M_Black", bevel=0.006))
    # slanted control deck
    ang = -0.30
    deck_c = (0.0, 0.03, 0.925)
    p.append(add_box("Deck", (1.06, 0.58, 0.085), deck_c, "M_Steel_Dark", rot=(ang, 0, 0), bevel=0.03))
    po = _rx(0.0, 0.05, ang)
    p.append(add_box("DeckSurface", (0.99, 0.46, 0.022), (0, deck_c[1] + po[1], deck_c[2] + po[2]), "M_Rubber",
                     rot=(ang, 0, 0), bevel=0.014))
    lip_o = _rx(0.275, 0.0, ang)
    p.append(add_box("DeckFrontLip", (1.02, 0.05, 0.05), (0.0, deck_c[1] + lip_o[1], deck_c[2] + lip_o[2]), "M_Steel_Light",
                     rot=(ang, 0, 0), bevel=0.014))
    # A/B stations: glow pad (front), dual levers (behind)
    for s, glow, tag in ((-1.0, "E_Cyan", "A"), (1.0, "E_Amber", "B")):
        xc = s * 0.29
        # pad local offset on the deck: y_local = +0.12
        po_pad = _rx(0.13, 0.068, ang)
        pc = (xc, deck_c[1] + po_pad[1], deck_c[2] + po_pad[2])
        p.append(add_torus(f"PadBezel{tag}", 0.112, 0.022, pc, "M_Steel_Light", rot=(ang + PI * 0.5, 0, 0), major_segs=22, minor_segs=6))
        p.append(add_cyl(f"PadGlow{tag}", 0.098, 0.028, pc, glow, rot=(ang + PI * 0.5, 0, 0), segs=18, bevel=0.008))
        p.append(add_cyl(f"PadCenter{tag}", 0.042, 0.036, (pc[0], pc[1] + 0.004, pc[2] + 0.004), "M_Steel_Dark",
                         rot=(ang + PI * 0.5, 0, 0), segs=12, bevel=0.008))
        for k in range(4):
            a = k * PI * 0.5 + PI * 0.25
            p.append(add_box(f"PadTick{tag}{k}", (0.03, 0.015, 0.012),
                             (pc[0] + math.cos(a) * 0.146, pc[1] + math.sin(a) * 0.146 * math.cos(ang) + 0.006,
                              pc[2] + math.sin(a) * 0.146 * math.sin(ang) + 0.02),
                             "M_Steel_Light", rot=(ang, 0, a), bevel=0.004))
        # dual grip levers
        for li, lx in enumerate((-0.075, 0.075)):
            po_l = _rx(-0.10, 0.06, ang)
            base = Vector((xc + lx, deck_c[1] + po_l[1], deck_c[2] + po_l[2]))
            top = base + Vector((0.0, 0.075, 0.235))
            p.append(add_cyl(f"LeverBoot{tag}{li}", 0.042, 0.055, base + Vector((0, 0.0, 0.02)), "M_Steel_Dark",
                             rot=(0.30, 0, 0), segs=10, bevel=0.008))
            p.append(add_tube(f"LeverShaft{tag}{li}", [base + Vector((0, 0.02, 0.02)), base + Vector((0, 0.045, 0.13)), top],
                              [0.023, 0.022, 0.026], "M_Steel_Light", sides=8, samples=3))
            p.append(add_cyl(f"LeverGrip{tag}{li}", 0.034, 0.17, top, "M_Rubber", rot=(0.0, PI * 0.5, 0.0), segs=12, bevel=0.012))
            p.append(add_cyl(f"LeverCapIn{tag}{li}", 0.036, 0.03, top + Vector((-0.095, 0, 0)), "M_Steel_Dark",
                             rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.006))
            p.append(add_cyl(f"LeverCapOut{tag}{li}", 0.036, 0.03, top + Vector((0.095, 0, 0)), "M_Steel_Dark",
                             rot=(0.0, PI * 0.5, 0.0), segs=10, bevel=0.006))
            p.append(add_sphere(f"LeverLed{tag}{li}", 0.014, top + Vector((0.0, 0.0, 0.04)), glow, subdiv=1))
    # rear riser with status displays
    p.append(add_box("Riser", (0.98, 0.16, 0.30), (0, -0.20, 1.075), "M_Steel_Dark", rot=(0.16, 0, 0), bevel=0.03))
    for s, glow, tag in ((-1.0, "E_Cyan", "A"), (1.0, "E_Amber", "B")):
        p.append(add_box(f"StatusBezel{tag}", (0.27, 0.04, 0.135), (s * 0.32, -0.128, 1.14), "M_Black", rot=(0.16, 0, 0), bevel=0.014))
        p.append(add_box(f"StatusScreen{tag}", (0.225, 0.025, 0.095), (s * 0.32, -0.108, 1.143), "Screen", rot=(0.16, 0, 0), bevel=0.008))
        p.append(add_box(f"StatusLed{tag}", (0.16, 0.025, 0.022), (s * 0.32, -0.115, 1.035), glow, rot=(0.16, 0, 0), bevel=0.006))
        p.append(add_box(f"RiserStripe{tag}", (0.05, 0.03, 0.22), (s * 0.46, -0.17, 1.07), "M_Amber", rot=(0.16, 0, 0), bevel=0.008))
    # central sync orb on a rising post
    p.append(add_box("SyncPost", (0.11, 0.12, 0.34), (0, -0.14, 1.17), "M_Steel_Dark", rot=(0.16, 0, 0), bevel=0.025))
    p.append(add_cyl("SyncCradle", 0.07, 0.07, (0, -0.10, 1.345), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=12, bevel=0.01))
    p.append(add_sphere("SyncCore", 0.072, (0, -0.05, 1.36), "E_Teal", subdiv=3))
    p.append(add_torus("SyncHaloA", 0.105, 0.014, (0, -0.05, 1.36), "M_Steel_Light", rot=(0.35, 0.0, 0.0), major_segs=22, minor_segs=6))
    p.append(add_torus("SyncHaloB", 0.118, 0.012, (0, -0.05, 1.36), "E_White", rot=(PI * 0.5 + 0.2, 0.0, 0.4), major_segs=22, minor_segs=6))
    for k in range(3):
        a = k * TAU / 3.0
        p.append(add_box(f"SyncProng{k}", (0.02, 0.02, 0.085),
                         (math.cos(a) * 0.115, -0.05 + math.sin(a) * 0.115 * math.sin(0.35), 1.36 + math.sin(a) * 0.115 * math.cos(0.35)),
                         "M_Steel_Light", rot=(0.35, 0, a), bevel=0.005))
    # back cables + vents
    p.append(add_tube("CableA", [(-0.26, 0.18, 0.70), (-0.35, 0.02, 0.74), (-0.38, -0.24, 0.86), (-0.3, -0.3, 0.96)],
                      0.032, "M_Rubber", sides=8, samples=4))
    p.append(add_tube("CableB", [(0.26, 0.18, 0.68), (0.36, 0.0, 0.72), (0.4, -0.24, 0.84), (0.32, -0.3, 0.95)],
                      0.032, "M_Rubber", sides=8, samples=4))
    p.append(add_box("RearPanel", (0.66, 0.04, 0.42), (0, -0.275, 0.46), "M_Steel", bevel=0.022))
    for i in range(4):
        p.append(add_box(f"RearVent{i}", (0.5, 0.02, 0.028), (0, -0.30, 0.36 + i * 0.055), "M_Black", bevel=0.008))
    # --- bunker weathering: moss over the base, rust drips down the pedestal, slime puddle -----
    p.append(add_clump("BaseMossL", (-0.46, 0.25, 0.09), (0.20, 0.15, 0.07), "M_Moss_Dark", seed=61, blobs=4))
    p.append(add_clump("BaseMossR", (0.40, 0.24, 0.09), (0.18, 0.14, 0.06), "M_Moss", seed=62, blobs=3))
    p.append(add_streak("PedRustA", (0.31, 0.256, 0.78), 0.26, width=0.05, thick=0.02, mat="M_Rust", seed=63))
    p.append(add_streak("PedRustB", (-0.33, 0.235, 0.74), 0.20, width=0.04, thick=0.018, mat="M_Rust_Dark", seed=64))
    p.append(add_box("DeckTape", (0.18, 0.03, 0.05), (-0.36, 0.30, 0.845), "M_Khaki", rot=(0.0, 0.12, 0.1), bevel=0.008))
    p.append(add_puddle("CoopPuddle", (0.05, 0.40, 0.004), 0.24, 0.11, "M_Slime", seed=65))
    join(p, "Console_Coop", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# supply_cache (two nodes: Cache_Body + hinged Cache_Lid)
# ---------------------------------------------------------------------------

def _supply_cache():
    reset("supply_cache", meta={
        "category": "facility_kit",
        "description": "Olive-drab armoured keycard supply cache crate ~1.0 x 0.83 x 0.85 m with rusted "
                       "steel corners, hazard band and grime. Nodes: Cache_Body (origin floor centre) and "
                       "Cache_Lid (pivot at rear hinge, Godot (0, 0.665, 0.415)).",
        "notes": "Rotate Cache_Lid.rotation.x to -1.25 rad to open. Beacon E_Amber, reader E_Cyan, "
                 "inner E_Green plate revealed when opened.",
    })
    body, lid = [], []
    # body
    body.append(add_box("Skid", (1.0, 0.80, 0.07), (0, 0, 0.035), "M_Steel_Dark", bevel=0.02))
    for s in (-1.0, 1.0):
        body.append(add_box(f"SkidRail{s}", (0.12, 0.82, 0.035), (s * 0.36, 0, 0.0175), "M_Rubber", bevel=0.008))
    body.append(add_box("Shell", (0.94, 0.74, 0.56), (0, 0, 0.36), "M_Olive", bevel=0.045))
    for s in (-1.0, 1.0):
        body.append(add_box(f"SidePanel{s}", (0.045, 0.60, 0.44), (s * 0.475, 0, 0.36), "M_Teal_Paint", bevel=0.022))
        body.append(add_box(f"SideRib{s}", (0.03, 0.08, 0.46), (s * 0.497, 0, 0.36), "M_Steel", bevel=0.012))
        for sy in (-1.0, 1.0):
            body.append(add_box(f"CornerPost{s}_{sy}", (0.085, 0.085, 0.58), (s * 0.435, sy * 0.335, 0.36), "M_Steel", bevel=0.022))
    body.append(add_box("BandLow", (0.97, 0.77, 0.045), (0, 0, 0.15), "M_Steel", bevel=0.014))
    body.append(add_box("BandHigh", (0.97, 0.77, 0.045), (0, 0, 0.585), "M_Steel", bevel=0.014))
    # front lock panel
    body.append(add_box("LockPanel", (0.36, 0.055, 0.27), (0, 0.378, 0.40), "M_Steel_Dark", bevel=0.022))
    body.append(add_box("ReaderFace", (0.16, 0.03, 0.20), (-0.075, 0.408, 0.41), "M_Black", bevel=0.018))
    body.append(add_box("ReaderSlot", (0.108, 0.022, 0.022), (-0.075, 0.427, 0.462), "E_Cyan", bevel=0.006))
    body.append(add_box("ReaderScreen", (0.10, 0.02, 0.055), (-0.075, 0.427, 0.375), "Screen", bevel=0.008))
    _keys(body, "LockKey", 0.095, 0.436, 0.40, 3, 3, 0.038, 0.058, "M_Steel_Light", "M_Amber", alt_idx=(1, 5, 7), plane="XY",
          size=(0.03, 0.02, 0.042))
    for k, (x, z, m) in enumerate(((-0.17, 0.49, "E_Amber"), (-0.14, 0.49, "E_Cyan"), (0.17, 0.49, "E_Green"))):
        body.append(add_sphere(f"LockLed{k}", 0.013, (x, 0.415, z), m, subdiv=1))
    # front latches + hazard band
    for s in (-1.0, 1.0):
        body.append(add_box(f"Latch{s}", (0.07, 0.06, 0.13), (s * 0.31, 0.385, 0.605), "M_Steel_Light", bevel=0.016))
        body.append(add_box(f"LatchBase{s}", (0.11, 0.05, 0.05), (s * 0.31, 0.378, 0.555), "M_Steel_Dark", bevel=0.012))
    body.append(add_box("HazardBacking", (0.86, 0.02, 0.15), (0, 0.376, 0.275), "M_Black", bevel=0.008))
    _hazard(body, "Hazard", -0.39, 0.39, 0.392, 0.275, n=8, w=0.055, h=0.13, tilt=0.6, thick=0.02)
    # side handles
    for s in (-1.0, 1.0):
        body.append(add_cyl(f"SideHandle{s}", 0.02, 0.26, (s * 0.515, 0.0, 0.36), "M_Steel_Light", segs=8))
        for sy in (-0.11, 0.11):
            body.append(add_box(f"HandleBracket{s}_{sy}", (0.05, 0.045, 0.06), (s * 0.497, sy, 0.36), "M_Steel_Dark", bevel=0.01))
    # inner glow plate (visible when lid opens)
    body.append(add_box("InnerGlow", (0.76, 0.56, 0.02), (0, 0, 0.636), "E_Green", bevel=0.008))
    body.append(add_box("InnerRim", (0.88, 0.68, 0.03), (0, 0, 0.632), "M_Steel", bevel=0.01))
    # bunker weathering on the body: moss at the base, rust drip on the lock panel, mud on the skid
    body.append(add_clump("BaseMossL", (-0.42, 0.33, 0.08), (0.20, 0.14, 0.07), "M_Moss_Dark", seed=71, blobs=4))
    body.append(add_clump("BaseMossR", (0.43, -0.25, 0.08), (0.15, 0.22, 0.06), "M_Moss", seed=72, blobs=3))
    body.append(add_streak("LockRust", (-0.163, 0.408, 0.52), 0.13, width=0.035, thick=0.016, mat="M_Rust", seed=73))
    body.append(add_clump("SkidMud", (0.34, 0.40, 0.055), (0.15, 0.06, 0.06), "M_Rust_Dark", seed=74, blobs=2))
    body.append(add_box("CacheTape", (0.20, 0.03, 0.045), (0.30, 0.386, 0.36), "M_Khaki", rot=(0.0, -0.15, 0.0), bevel=0.006))
    # lid
    lid.append(add_box("LidRim", (1.0, 0.82, 0.04), (0, 0, 0.665), "M_Steel", bevel=0.014))
    lid.append(add_box("LidTop", (0.98, 0.80, 0.10), (0, 0, 0.725), "M_Olive", bevel=0.035))
    for x in (-0.29, 0.0, 0.29):
        lid.append(add_box(f"LidRib{x}", (0.075, 0.72, 0.036), (x, -0.02, 0.787), "M_Steel", bevel=0.012))
    lid.append(add_box("LidPlate", (0.84, 0.16, 0.03), (0, 0.27, 0.785), "M_Teal_Paint", bevel=0.012))
    lid.append(add_box("BeaconHousing", (0.30, 0.15, 0.05), (0, 0.10, 0.805), "M_Steel_Dark", bevel=0.014))
    lid.append(add_box("Beacon", (0.23, 0.085, 0.028), (0, 0.10, 0.84), "E_Amber", bevel=0.008))
    for x in (-0.30, 0.30):
        lid.append(add_cyl(f"Hinge{x}", 0.038, 0.13, (x, -0.405, 0.665), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=10, bevel=0.008))
    lid.append(add_cyl("LidHandle", 0.019, 0.26, (0, 0.425, 0.705), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=8))
    for x in (-0.12, 0.12):
        lid.append(add_box(f"LidHandleBracket{x}", (0.045, 0.05, 0.05), (x, 0.405, 0.70), "M_Steel_Dark", bevel=0.01))
    # hazard amber chevrons on lid front edge
    _hazard(lid, "LidHazard", -0.36, 0.36, 0.43, 0.655, n=8, w=0.05, h=0.035, tilt=0.6, thickness=0.02) if False else None
    for i in range(7):
        lid.append(add_box(f"LidHazard{i}", (0.05, 0.022, 0.032), (-0.33 + i * 0.11, 0.432, 0.655), "M_Amber",
                           rot=(0.0, 0.6, 0.0), bevel=0.006))
    lid.append(add_clump("LidMoss", (-0.28, 0.22, 0.778), (0.20, 0.16, 0.035), "M_Moss_Dark", seed=75, blobs=3))
    lid.append(add_streak("LidRust", (0.17, 0.402, 0.79), 0.11, width=0.045, thick=0.02, mat="M_Rust", seed=76))
    join(body, "Cache_Body", pivot=(0.0, 0.0, 0.0))
    join(lid, "Cache_Lid", pivot=(0.0, -0.405, 0.665))
    return finish_asset()


# ---------------------------------------------------------------------------
# elevator_arch
# ---------------------------------------------------------------------------

def _elevator_arch():
    reset("elevator_arch", meta={
        "category": "facility_kit",
        "description": "Rusted freight-lift / airlock portal frame: 3.2 m wide x 2.8 m high, 2.0 m x "
                       "2.25 m clear doorway, riveted steel pylons with chipped hazard paint, caged "
                       "amber beacons + dim red lamps, pitted teal status ring (E_Cyan) on header, "
                       "worn painted floor chevrons, moss/rust/puddles. Origin floor centre of doorway.",
        "notes": "Recolour E_Cyan status ring to green when unlocked; pulse E_Amber beacons (dim practicals).",
    })
    p = []
    # pylons
    for s in (-1.0, 1.0):
        cx = s * 1.31
        p.append(add_box(f"Foot{s}", (0.74, 0.88, 0.16), (s * 1.27, 0, 0.08), "M_Concrete_Dark", bevel=0.03))
        p.append(add_box(f"Pylon{s}", (0.58, 0.78, 2.66), (cx, 0, 1.42), "M_Steel_Dark", bevel=0.055))
        p.append(add_box(f"InnerPlate{s}", (0.055, 0.70, 2.28), (s * 1.005, 0, 1.25), "M_Steel", bevel=0.018))
        p.append(add_box(f"Track{s}", (0.02, 0.13, 2.22), (s * 0.992, 0, 1.20), "M_Black", bevel=0.006))
        # front armor + teal panel + hazard backing
        p.append(add_box(f"FrontArmorLow{s}", (0.54, 0.065, 0.86), (cx, 0.385, 0.56), "M_Steel_Dark", bevel=0.024))
        p.append(add_box(f"FrontArmorMid{s}", (0.50, 0.065, 0.62), (cx, 0.39, 1.62), "M_Teal_Paint", bevel=0.024))
        p.append(add_box(f"FrontArmorTop{s}", (0.54, 0.065, 0.62), (cx, 0.385, 2.36), "M_Steel", bevel=0.024))
        p.append(add_box(f"ArmorStripe{s}", (0.34, 0.03, 0.05), (cx, 0.43, 1.84), "M_Amber", bevel=0.008))
        p.append(add_box(f"HazardBacking{s}", (0.50, 0.03, 0.50), (cx, 0.415, 0.56), "M_Black", bevel=0.01))
        _hazard(p, f"PylonHazard{s}", cx - 0.24, cx + 0.24, 0.432, 0.56, n=4, w=0.07, h=0.46, tilt=0.62, thick=0.022)
        p.append(add_box(f"KickRust{s}", (0.58, 0.04, 0.14), (cx, 0.405, 0.10), "M_Rust", bevel=0.014))
        # rivets on armor corners
        p.append(bolts(f"FrontBolt{s}", [(cx - 0.21, 0.42, 2.58), (cx + 0.21, 0.42, 2.58), (cx - 0.21, 0.42, 2.14),
                                         (cx + 0.21, 0.42, 2.14), (cx - 0.21, 0.42, 1.34), (cx + 0.21, 0.42, 1.34)],
                       "Y", radius=0.022, height=0.022))
        # hydraulic piston on outer side
        p.append(add_cyl(f"RamCyl{s}", 0.06, 1.7, (s * 1.605, -0.12, 1.25), "M_Steel_Light", segs=12, bevel=0.012))
        p.append(add_cyl(f"RamRod{s}", 0.032, 0.86, (s * 1.605, -0.12, 0.56), "M_Steel", segs=10))
        p.append(add_cyl(f"RamCap{s}", 0.072, 0.09, (s * 1.605, -0.12, 2.14), "M_Steel_Dark", segs=12, bevel=0.01))
        p.append(add_cyl(f"RamFoot{s}", 0.072, 0.09, (s * 1.605, -0.12, 0.09), "M_Steel_Dark", segs=12, bevel=0.01))
        # side pipes
        p.append(add_cyl(f"SidePipe{s}", 0.038, 2.1, (s * 1.60, 0.12, 1.35), "M_Rust", segs=10))
        p.append(add_cyl(f"SidePipeBand{s}", 0.045, 0.08, (s * 1.60, 0.12, 1.65), "M_Steel", segs=10))
        # inner beacon on pillar face
        p.append(add_cyl(f"RedBeaconBase{s}", 0.05, 0.05, (s * 0.985, 0.22, 2.06), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=10))
        p.append(add_sphere(f"RedBeacon{s}", 0.042, (s * 0.958, 0.22, 2.06), "E_Red", subdiv=2))
        # top amber beacon with cage
        bx, by, bz = s * 1.24, 0.36, 2.735
        p.append(add_cyl(f"BeaconBase{s}", 0.075, 0.06, (bx, by, bz), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=12, bevel=0.01))
        p.append(add_sphere(f"BeaconDome{s}", 0.064, (bx, by + 0.045, bz), "E_Amber", scale=(1.0, 0.9, 1.0), subdiv=2))
        p.append(add_torus(f"BeaconCageA{s}", 0.07, 0.009, (bx, by + 0.04, bz), "M_Steel_Dark", rot=(0.0, 0.0, 0.0), major_segs=14, minor_segs=5))
        p.append(add_torus(f"BeaconCageB{s}", 0.07, 0.009, (bx, by + 0.04, bz), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), major_segs=14, minor_segs=5))
    # header / lintel
    p.append(add_box("Header", (3.2, 0.78, 0.62), (0, 0, 2.53), "M_Steel_Dark", bevel=0.06))
    p.append(add_box("LintelBeam", (2.06, 0.72, 0.10), (0, 0, 2.26), "M_Steel_Light", bevel=0.02))
    p.append(add_box("HeaderArmor", (2.86, 0.07, 0.42), (0, 0.385, 2.54), "M_Steel", bevel=0.03))
    p.append(add_box("HeaderTealBand", (2.86, 0.03, 0.075), (0, 0.425, 2.33), "M_Teal_Paint", bevel=0.012))
    p.append(add_box("HeaderRust", (0.30, 0.04, 0.44), (-1.28, 0.41, 2.54), "M_Rust", bevel=0.014))
    p.append(add_box("HeaderRustR", (0.30, 0.04, 0.44), (1.28, 0.41, 2.54), "M_Rust", bevel=0.014))
    _hazard(p, "HeaderHazard", 0.92, 1.44, 0.435, 2.54, n=4, w=0.06, h=0.30, tilt=0.62)
    _hazard(p, "HeaderHazardL", -1.44, -0.92, 0.435, 2.54, n=4, w=0.06, h=0.30, tilt=0.62)
    # status ring
    rc = Vector((0.0, 0.43, 2.55))
    p.append(add_cyl("RingBack", 0.30, 0.05, rc, "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=24, bevel=0.012))
    p.append(add_torus("StatusRingOuter", 0.245, 0.042, rc + Vector((0, 0.045, 0)), "E_Cyan", rot=(PI * 0.5, 0, 0), major_segs=28, minor_segs=8))
    p.append(add_torus("StatusRingInner", 0.165, 0.022, rc + Vector((0, 0.055, 0)), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=24, minor_segs=6))
    p.append(add_box("RingGlyphV", (0.045, 0.03, 0.17), rc + Vector((0, 0.05, 0)), "E_Cyan", bevel=0.008))
    p.append(add_box("RingGlyphH", (0.13, 0.03, 0.04), rc + Vector((0, 0.05, 0.0)), "E_Cyan", bevel=0.008))
    p.append(add_sphere("RingCore", 0.035, rc + Vector((0, 0.06, 0)), "M_Steel_Light", subdiv=2))
    # header top vents + conduit
    for i in range(3):
        p.append(add_box(f"HeaderVent{i}", (0.42, 0.03, 0.03), (-0.72, 0.30, 2.80 + 0.0 - i * 0.0), "M_Black")) if False else None
    p.append(add_tube("ConduitA", [(0.95, -0.20, 2.83), (1.18, -0.38, 2.76), (1.21, -0.42, 2.2), (1.20, -0.40, 1.6)],
                      0.04, "M_Rubber", sides=8, samples=4))
    p.append(add_tube("ConduitB", [(-0.95, -0.24, 2.83), (-1.18, -0.4, 2.72), (-1.21, -0.42, 2.1)], 0.034, "M_Rubber",
                      sides=8, samples=4))
    p.append(add_box("TopTray", (0.9, 0.42, 0.05), (0.0, -0.12, 2.845), "M_Steel_Dark", bevel=0.015))
    # floor threshold pad with forward arrows (E_Cyan chevrons)
    p.append(add_box("FloorPad", (2.0, 0.70, 0.024), (0, 0.02, 0.012), "M_Steel_Dark", bevel=0.008))
    p.append(add_box("FloorPadAmberL", (0.05, 0.64, 0.014), (-0.93, 0.02, 0.028), "M_Amber", bevel=0.004))
    p.append(add_box("FloorPadAmberR", (0.05, 0.64, 0.014), (0.93, 0.02, 0.028), "M_Amber", bevel=0.004))
    for i, y in enumerate((0.20, -0.05, -0.30)):
        for s in (-1.0, 1.0):
            # worn painted chevrons (old ochre floor paint, not neon)
            p.append(add_box(f"FloorArrow{i}{s}", (0.24, 0.05, 0.012), (s * 0.085, y, 0.031), "M_Amber",
                             rot=(0.0, 0.0, -s * 0.55), bevel=0.003))
    # riveted ribs on the pylon armor + inner lintel rivets
    for s in (-1.0, 1.0):
        p.append(bolts(f"ArmorRivets{s}", [(s * 1.31 - 0.22, 0.42, 2.62), (s * 1.31 + 0.22, 0.42, 2.62),
                                           (s * 1.31 - 0.22, 0.42, 2.10), (s * 1.31 + 0.22, 0.42, 2.10),
                                           (s * 1.31 - 0.22, 0.42, 1.70), (s * 1.31 + 0.22, 0.42, 1.70)],
                      "Y", radius=0.026, height=0.024))
    p.append(add_box("LiftGateTrack", (2.04, 0.10, 0.07), (0, -0.04, 2.225), "M_Steel_Dark", bevel=0.014))
    p.append(add_box("LiftGateRail", (2.04, 0.03, 0.035), (0, 0.02, 2.20), "M_Rust", bevel=0.008))
    # --- bunker weathering: moss at the feet, rust drips, standing water in the doorway --------
    p.append(add_clump("BaseMossL", (-1.50, 0.35, 0.20), (0.28, 0.22, 0.14), "M_Moss_Dark", seed=81, blobs=5))
    p.append(add_clump("BaseMossR", (1.48, -0.18, 0.20), (0.24, 0.28, 0.12), "M_Moss", seed=82, blobs=4))
    p.append(add_clump("BaseMossRFront", (1.52, 0.30, 0.20), (0.18, 0.16, 0.11), "M_Moss_Dark", seed=90, blobs=3))
    p.append(add_clump("PylonMossR", (1.57, 0.28, 1.30), (0.06, 0.12, 0.22), "M_Moss_Dark", seed=83, blobs=3))
    p.append(add_streak("PylonRustL", (-1.42, 0.436, 2.06), 0.45, width=0.075, thick=0.026, mat="M_Rust", seed=84))
    p.append(add_streak("PylonRustR", (1.22, 0.436, 1.32), 0.34, width=0.06, thick=0.024, mat="M_Rust", seed=85))
    p.append(add_streak("HeaderRustA", (0.56, 0.43, 2.74), 0.28, width=0.065, thick=0.024, mat="M_Rust", seed=86))
    p.append(add_streak("HeaderRustB", (-0.76, 0.43, 2.72), 0.20, width=0.05, thick=0.022, mat="M_Rust_Dark", seed=87))
    p.append(add_streak("PylonRustLow", (-1.52, 0.43, 1.10), 0.46, width=0.06, thick=0.024, mat="M_Rust_Dark", seed=88))
    p.append(add_puddle("DoorPuddle", (0.12, 0.26, 0.03), 0.56, 0.20, "M_Puddle", seed=89))
    p.append(add_puddle("DoorSlime", (-0.34, 0.08, 0.031), 0.32, 0.16, "M_Slime", seed=91))
    join(p, "Elevator_Arch", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# blast_door (origin centre)
# ---------------------------------------------------------------------------

def _blast_door():
    reset("blast_door", meta={
        "category": "facility_kit",
        "description": "Sliding lockdown blast door slab: thick riveted rusted steel, 3.0 m wide x 2.84 m "
                       "high x 0.39 m deep. Origin at slab centre (Godot (0, 1.42, 0)); front -Z. Chipped "
                       "ochre hazard stripes, oxide-red bands, dim red strips (E_Red), locking pins, "
                       "double-sided ribs, moss/rust streaks.",
        "notes": "Slide along +X/-X for opening animation; tint E_Red for lockdown/alarm states.",
    })
    p = []
    zc = 1.42
    # slab + roller seals
    p.append(add_box("Slab", (2.96, 0.20, 2.74), (0, 0, zc), "M_Steel_Dark", bevel=0.04))
    p.append(add_box("TopRoller", (2.98, 0.30, 0.14), (0, 0, 2.75), "M_Steel_Dark", bevel=0.03))
    p.append(add_box("BottomSeal", (2.98, 0.28, 0.14), (0, 0, 0.07), "M_Steel_Dark", bevel=0.03))
    p.append(add_box("TopRollerStripe", (2.2, 0.03, 0.035), (0, 0.155, 2.75), "M_Amber", bevel=0.008))
    # front armor plates per side
    for s in (-1.0, 1.0):
        cx = s * 0.83
        p.append(add_box(f"UpperPlate{s}", (1.10, 0.08, 0.80), (cx, 0.125, 2.02), "M_Steel_Dark", bevel=0.03))
        p.append(add_box(f"UpperInset{s}", (0.86, 0.04, 0.52), (cx, 0.165, 2.06), "M_Steel", bevel=0.02))
        p.append(add_box(f"MidBand{s}", (1.14, 0.08, 0.22), (cx, 0.13, 1.44), "M_RedPaint", bevel=0.028))
        p.append(add_box(f"RedStrip{s}", (1.04, 0.03, 0.038), (cx, 0.178, 1.44), "E_Red", bevel=0.01))
        p.append(add_box(f"LowerPlate{s}", (1.10, 0.08, 0.84), (cx, 0.125, 0.76), "M_Rust_Dark", bevel=0.035))
        p.append(add_box(f"LowerRib{s}", (0.92, 0.04, 0.07), (cx, 0.172, 1.05), "M_Steel_Dark", bevel=0.016))
        # riveted plate rows on the upper armor
        p.append(bolts(f"PlateRivets{s}", [(cx - 0.46, 0.17, 2.34), (cx + 0.46, 0.17, 2.34), (cx - 0.46, 0.17, 1.70),
                                           (cx + 0.46, 0.17, 1.70), (cx - 0.30, 0.17, 2.34), (cx + 0.30, 0.17, 2.34),
                                           (cx - 0.30, 0.17, 1.70), (cx + 0.30, 0.17, 1.70)],
                      "Y", radius=0.022, height=0.022))
        p.append(bolts(f"MidRivets{s}", [(cx - 0.44, 0.185, 1.50), (cx + 0.44, 0.185, 1.50),
                                         (cx - 0.44, 0.185, 1.38), (cx + 0.44, 0.185, 1.38)],
                      "Y", radius=0.02, height=0.02))
        p.append(add_box(f"LowerRibLow{s}", (0.92, 0.04, 0.07), (cx, 0.172, 0.47), "M_Steel_Dark", bevel=0.016))
        p.append(add_box(f"HazardBacking{s}", (0.96, 0.03, 0.34), (cx, 0.172, 0.76), "M_Steel_Dark", bevel=0.01))
        _hazard(p, f"Hazard{s}", cx - 0.45, cx + 0.45, 0.19, 0.76, n=7, w=0.085, h=0.30, tilt=0.62, thick=0.026)
        # vertical side ribs
        for z in (0.32, 1.02, 1.86, 2.52):
            p.append(add_box(f"SideRib{s}_{z}", (0.09, 0.05, 0.54), (s * 1.40, 0.155, z), "M_Steel_Dark", bevel=0.018)) if z in (0.32, 2.52) else None
        # locking pins on outer edges
        for z in (0.78, 1.42, 2.06):
            p.append(add_cyl(f"LockPin{s}_{z}", 0.055, 0.11, (s * 1.455, 0.0, z), "M_Steel_Light", rot=(0, PI * 0.5, 0),
                             segs=10, bevel=0.012))
            p.append(add_cyl(f"LockPinGlow{s}_{z}", 0.028, 0.02, (s * 1.462, 0.0, z), "E_Amber", rot=(0, PI * 0.5, 0), segs=8))
    # central spine + warning emblem
    p.append(add_box("CenterSpine", (0.46, 0.10, 2.72), (0, 0.13, zc), "M_Steel", bevel=0.03))
    p.append(add_box("CenterGroove", (0.035, 0.03, 2.50), (0, 0.186, zc), "M_Black", bevel=0.008))
    p.append(add_prism("WarnPlate", [(-0.17, -0.14), (0.17, -0.14), (0.0, 0.16)], 0.035, (0, 0.185, 2.24), "M_Amber",
                       axis="Y", bevel=0.01))
    p.append(add_prism("WarnInner", [(-0.105, -0.085), (0.105, -0.085), (0.0, 0.095)], 0.03, (0, 0.20, 2.235), "M_Black",
                       axis="Y", bevel=0.004))
    p.append(add_box("WarnExclaim", (0.03, 0.02, 0.085), (0, 0.218, 2.25), "M_Amber", bevel=0.006))
    p.append(add_sphere("WarnDot", 0.02, (0, 0.218, 2.145), "M_Amber", scale=(1.0, 0.7, 1.0), subdiv=1))
    p.append(add_cyl("CenterBeacon", 0.075, 0.05, (0, 0.19, 1.95), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=12, bevel=0.012))
    p.append(add_sphere("CenterBeaconLens", 0.06, (0, 0.215, 1.95), "E_Red", scale=(1, 0.7, 1), subdiv=2))
    p.append(add_torus("CenterBeaconCageA", 0.066, 0.009, (0, 0.215, 1.95), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=14, minor_segs=5))
    p.append(add_torus("CenterBeaconCageB", 0.066, 0.009, (0, 0.215, 1.95), "M_Steel_Dark", rot=(0.0, 0.0, 0.0), major_segs=14, minor_segs=5))
    p.append(add_box("SpineRedStripTop", (0.30, 0.03, 0.036), (0, 0.182, 2.62), "E_Red", bevel=0.008))
    p.append(add_box("SpineRedStripBot", (0.30, 0.03, 0.036), (0, 0.182, 1.62), "E_Red", bevel=0.008))
    # corner hazard chevrons
    for s in (-1.0, 1.0):
        _hazard(p, f"CornerHazard{s}", s * 0.93, s * 1.39, 0.185, 2.62, n=3, w=0.065, h=0.24, tilt=0.62, thick=0.022)
    # back face (double-sided readability)
    p.append(add_box("BackPlateUpper", (2.72, 0.05, 0.84), (0, -0.115, 2.04), "M_Steel_Dark", bevel=0.022))
    p.append(add_box("BackPlateMid", (2.72, 0.06, 0.24), (0, -0.12, 1.44), "M_RedPaint", bevel=0.022))
    p.append(add_box("BackPlateLower", (2.72, 0.05, 0.82), (0, -0.115, 0.76), "M_Steel_Dark", bevel=0.022))
    p.append(add_box("BackRedStripTop", (2.50, 0.03, 0.035), (0, -0.152, 2.30), "E_Red", bevel=0.01))
    p.append(add_box("BackRedStripMid", (2.50, 0.03, 0.04), (0, -0.155, 1.44), "E_Red", bevel=0.01))
    p.append(add_box("BackRedStripBot", (2.50, 0.03, 0.035), (0, -0.152, 0.80), "E_Red", bevel=0.01))
    for z in (0.55, 1.12, 1.76, 2.42):
        p.append(add_box(f"BackRib{z}", (2.82, 0.045, 0.075), (0, -0.135, z), "M_Steel", bevel=0.016))
    p.append(bolts("BackBolt", [(-1.25, -0.142, 2.66), (1.25, -0.142, 2.66), (-1.25, -0.142, 0.16), (1.25, -0.142, 0.16)],
                   "Y", radius=0.028, height=0.022))
    # --- bunker weathering: rust streaks bleeding from plates, moss creeping up bottom corners
    p.append(add_streak("DoorRustL", (-1.20, 0.172, 1.33), 0.50, width=0.10, thick=0.03, mat="M_Rust", seed=91))
    p.append(add_streak("DoorRustR", (1.06, 0.174, 2.30), 0.42, width=0.08, thick=0.03, mat="M_Rust", seed=92))
    p.append(add_streak("DoorRustC", (0.14, 0.188, 1.92), 0.30, width=0.07, thick=0.03, mat="M_Rust_Dark", seed=93))
    p.append(add_streak("DoorRustL2", (-0.52, 0.172, 0.98), 0.42, width=0.07, thick=0.028, mat="M_Rust_Dark", seed=96))
    p.append(add_clump("DoorMossL", (-1.26, 0.175, 0.25), (0.24, 0.10, 0.25), "M_Moss_Dark", seed=94, blobs=4))
    p.append(add_clump("DoorMossR", (1.18, 0.175, 0.21), (0.18, 0.10, 0.20), "M_Moss", seed=95, blobs=3))
    p.append(add_clump("DoorMossTop", (-1.05, 0.14, 2.58), (0.22, 0.08, 0.14), "M_Moss_Dark", seed=97, blobs=3))
    p.append(add_box("DoorPatch", (0.30, 0.03, 0.22), (0.62, 0.175, 0.92), "M_Rust", rot=(0.0, 0.08, 0.0), bevel=0.02))
    join(p, "Blast_Door", pivot=(0.0, 0.0, zc))
    return finish_asset()


# ---------------------------------------------------------------------------
# blast_door_frame (origin floor centre, clear opening 2.6 x 2.5 m)
# ---------------------------------------------------------------------------

def _blast_door_frame():
    reset("blast_door_frame", meta={
        "category": "facility_kit",
        "description": "Heavy blast-door surround frame: 3.4 m wide x 3.0 m high x 0.6 m deep, clear "
                       "opening 2.6 m x 2.5 m. Origin floor centre of opening; front -Z.",
        "notes": "Use together with blast_door.glb; red beacon lenses use E_Red.",
    })
    p = []
    for s in (-1.0, 1.0):
        cx = s * 1.50
        p.append(add_box(f"Foot{s}", (0.60, 0.68, 0.12), (cx, 0, 0.06), "M_Concrete_Dark", bevel=0.025))
        p.append(add_box(f"Column{s}", (0.40, 0.55, 2.86), (cx, 0, 1.51), "M_Steel_Dark", bevel=0.045))
        p.append(add_box(f"ColumnFace{s}", (0.34, 0.055, 1.60), (cx, 0.285, 1.10), "M_Steel", bevel=0.02))
        p.append(add_box(f"ColumnHazardBack{s}", (0.34, 0.03, 0.62), (cx, 0.30, 0.48), "M_Black", bevel=0.01))
        _hazard(p, f"ColumnHazard{s}", cx - 0.15, cx + 0.15, 0.32, 0.48, n=3, w=0.06, h=0.52, tilt=0.62)
        p.append(add_box(f"Seal{s}", (0.05, 0.12, 2.5), (s * 1.295, 0.04, 1.25), "M_Rubber", bevel=0.012))
        p.append(add_box(f"ColumnStripe{s}", (0.30, 0.03, 0.045), (cx, 0.32, 2.05), "M_Amber", bevel=0.008))
        # hinge lugs
        for z in (0.55, 1.45, 2.25):
            p.append(add_cyl(f"HingeLug{s}_{z}", 0.06, 0.09, (s * 1.33, 0.29, z), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=10, bevel=0.01))
        # side conduit
        p.append(add_cyl(f"SideConduit{s}", 0.04, 2.3, (s * 1.715, -0.08, 1.35), "M_Rubber", segs=8))
        p.append(add_box(f"ConduitClamp{s}", (0.07, 0.10, 0.06), (s * 1.70, -0.05, 1.7), "M_Steel_Dark", bevel=0.012))
        p.append(bolts(f"FootBolt{s}", [(cx - 0.2, 0.36, 0.09), (cx + 0.2, 0.36, 0.09), (cx - 0.2, -0.34, 0.09), (cx + 0.2, -0.34, 0.09)],
                       "Z", radius=0.025, height=0.02))
    # header
    p.append(add_box("Header", (3.4, 0.56, 0.50), (0, 0, 2.75), "M_Steel_Dark", bevel=0.05))
    p.append(add_box("HeaderFace", (3.0, 0.06, 0.34), (0, 0.29, 2.76), "M_Teal_Paint", bevel=0.025))
    p.append(add_box("HeaderHazardBack", (0.92, 0.03, 0.26), (0, 0.325, 2.76), "M_Black", bevel=0.01))
    _hazard(p, "HeaderHazard", -0.44, 0.44, 0.345, 2.76, n=5, w=0.07, h=0.22, tilt=0.62)
    p.append(add_box("RustL", (0.40, 0.04, 0.36), (-1.42, 0.31, 2.75), "M_Rust", bevel=0.014))
    p.append(add_box("RustR", (0.40, 0.04, 0.36), (1.42, 0.31, 2.75), "M_Rust", bevel=0.014))
    p.append(add_box("HeaderUnderSeal", (2.6, 0.14, 0.05), (0, 0.06, 2.485), "M_Rubber", bevel=0.012))
    for s in (-1.0, 1.0):
        bx = s * 1.42
        p.append(add_box(f"TopLampHousing{s}", (0.20, 0.10, 0.14), (bx, 0.33, 2.80), "M_Steel_Dark", bevel=0.02))
        p.append(add_sphere(f"TopLamp{s}", 0.055, (bx, 0.405, 2.80), "E_Red", scale=(1.0, 0.7, 1.0), subdiv=2))
    p.append(add_box("TopSignPlate", (0.56, 0.03, 0.16), (0, 0.325, 2.76), "M_Steel_Dark", bevel=0.014)) if False else None
    # riveted column face bolts
    for s in (-1.0, 1.0):
        p.append(bolts(f"ColRivets{s}", [(s * 1.50 - 0.12, 0.318, 1.74), (s * 1.50 + 0.12, 0.318, 1.74),
                                         (s * 1.50 - 0.12, 0.318, 1.30), (s * 1.50 + 0.12, 0.318, 1.30),
                                         (s * 1.50 - 0.12, 0.318, 0.86), (s * 1.50 + 0.12, 0.318, 0.86)],
                      "Y", radius=0.024, height=0.022))
    p.append(bolts("HeaderRivets", [(-0.50, 0.352, 2.90), (0.50, 0.352, 2.90), (-0.50, 0.352, 2.62), (0.50, 0.352, 2.62)],
                   "Y", radius=0.022, height=0.022))
    # --- bunker weathering: moss at feet and on top, rust streaks down header and columns -----
    p.append(add_clump("BaseMossL", (-1.62, 0.34, 0.15), (0.18, 0.16, 0.10), "M_Moss_Dark", seed=101, blobs=4))
    p.append(add_clump("BaseMossR", (1.56, -0.22, 0.15), (0.16, 0.20, 0.10), "M_Moss", seed=102, blobs=3))
    p.append(add_clump("HeaderMoss", (0.95, 0.22, 3.02), (0.34, 0.20, 0.05), "M_Moss_Dark", seed=106, blobs=4))
    p.append(add_streak("HeaderRustA", (0.86, 0.336, 2.90), 0.34, width=0.07, thick=0.024, mat="M_Rust", seed=103))
    p.append(add_streak("HeaderRustB", (-1.30, 0.35, 2.90), 0.28, width=0.06, thick=0.024, mat="M_Rust_Dark", seed=104))
    p.append(add_streak("ColRustR", (1.63, 0.335, 1.90), 0.54, width=0.06, thick=0.022, mat="M_Rust", seed=105))
    p.append(add_streak("ColRustL", (-1.38, 0.335, 1.20), 0.44, width=0.055, thick=0.022, mat="M_Rust_Dark", seed=107))
    p.append(add_puddle("FramePuddle", (0.05, 0.46, 0.004), 0.55, 0.14, "M_Puddle", seed=108))
    join(p, "Blast_Door_Frame", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# override_panel (wall mounted; origin on mounting plane centre; front +Y Blender)
# ---------------------------------------------------------------------------

def _override_panel():
    reset("override_panel", meta={
        "category": "facility_kit",
        "description": "Wall/post-mounted emergency hack panel 0.45 x 0.70 m, 0.26 m deep. Origin on "
                       "the mounting plane centre (back at Godot z=0, front faces -Z, extends to "
                       "z=-0.26; height -0.35..+0.35).",
        "notes": "MTG: place at wall surface + 0.02 m out. 'Screen' hack display, E_Amber beacon + strips.",
    })
    p = []
    # backplate + mounting ears
    p.append(add_box("BackPlate", (0.45, 0.06, 0.70), (0, 0.03, 0.0), "M_Steel_Dark", bevel=0.025))
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            p.append(add_box(f"MountEar{sx}_{sz}", (0.09, 0.045, 0.09), (sx * 0.175, 0.024, sz * 0.29), "M_Steel", bevel=0.014))
            p.append(add_cyl(f"MountBolt{sx}_{sz}", 0.022, 0.022, (sx * 0.175, 0.05, sz * 0.29), "M_Steel_Light",
                             rot=(PI * 0.5, 0, 0), segs=6))
    # housing
    p.append(add_box("Housing", (0.36, 0.11, 0.56), (0, 0.105, 0.01), "M_Teal_Paint", bevel=0.03))
    for s in (-1.0, 1.0):
        p.append(add_box(f"SideRail{s}", (0.035, 0.05, 0.50), (s * 0.178, 0.145, 0.0), "M_Steel_Dark", bevel=0.014))
        p.append(add_box(f"SideGlow{s}", (0.028, 0.035, 0.34), (s * 0.197, 0.152, 0.06), "E_Amber", bevel=0.01))
    # screen
    p.append(add_box("ScreenBezel", (0.28, 0.035, 0.165), (0, 0.172, 0.175), "M_Black", bevel=0.016))
    p.append(add_box("Screen", (0.235, 0.025, 0.12), (0, 0.19, 0.175), "Screen", bevel=0.008))
    p.append(add_box("ScreenBar", (0.16, 0.012, 0.018), (-0.025, 0.203, 0.20), "M_Black", bevel=0.004))
    p.append(add_box("ScreenBar2", (0.11, 0.012, 0.018), (-0.05, 0.203, 0.16), "M_Black", bevel=0.004))
    # keypad
    p.append(add_box("PadPlate", (0.26, 0.03, 0.17), (0, 0.172, -0.005), "M_Steel", bevel=0.014))
    _keys(p, "PadKey", 0.0, 0.196, -0.005, 3, 4, 0.068, 0.036, "M_Steel_Light", "M_Amber", alt_idx=(0, 11), plane="XY",
          size=(0.05, 0.022, 0.026))
    # beacon on top
    p.append(add_cyl("BeaconBase", 0.06, 0.06, (0, 0.12, 0.325), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=12, bevel=0.01))
    p.append(add_sphere("BeaconDome", 0.052, (0, 0.16, 0.325), "E_Amber", scale=(1.0, 0.9, 1.0), subdiv=2))
    p.append(add_torus("BeaconCage", 0.058, 0.008, (0, 0.155, 0.325), "M_Steel_Dark", rot=(0.0, 0.0, 0.0), major_segs=14, minor_segs=5))
    p.append(add_torus("BeaconCage2", 0.058, 0.008, (0, 0.155, 0.325), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=14, minor_segs=5))
    # pull handle / emergency lever
    p.append(add_cyl("LeverBoot", 0.032, 0.05, (0, 0.185, -0.23), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=10, bevel=0.008))
    p.append(add_cyl("LeverShaft", 0.02, 0.09, (0, 0.225, -0.23), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=8))
    p.append(add_cyl("LeverGrip", 0.023, 0.19, (0, 0.275, -0.23), "M_RedPaint", rot=(0, PI * 0.5, 0), segs=10, bevel=0.008))
    for s in (-1.0, 1.0):
        p.append(add_cyl(f"LeverCap{s}", 0.026, 0.028, (s * 0.10, 0.275, -0.23), "M_Amber", rot=(0, PI * 0.5, 0), segs=10, bevel=0.006))
    # junction box + cable below
    p.append(add_box("JunctionBox", (0.11, 0.09, 0.13), (0.20, 0.065, -0.21), "M_Steel_Dark", bevel=0.02))
    p.append(add_tube("PanelCable", [(0.20, 0.07, -0.275), (0.24, 0.09, -0.34), (0.29, 0.07, -0.41), (0.30, 0.04, -0.5)],
                      0.02, "M_Rubber", sides=6, samples=4))
    p.append(add_tube("PanelCableB", [(-0.13, 0.06, -0.335), (-0.16, 0.08, -0.40), (-0.23, 0.06, -0.45)], 0.016,
                      "M_Rubber", sides=6, samples=3))
    # weathered field panel: rust drips under the beacon, moss in the lower corner, tape patch
    p.append(add_streak("PanelRustA", (0.152, 0.158, -0.04), 0.19, width=0.035, thick=0.018, mat="M_Rust", seed=111))
    p.append(add_streak("PanelRustB", (-0.162, 0.166, -0.10), 0.13, width=0.03, thick=0.016, mat="M_Rust_Dark", seed=112))
    p.append(add_clump("PanelMoss", (-0.15, 0.09, -0.305), (0.09, 0.07, 0.055), "M_Moss_Dark", seed=113, blobs=3))
    p.append(add_box("PanelTape", (0.08, 0.02, 0.035), (0.105, 0.172, -0.115), "M_Khaki", rot=(0.0, 0.0, -0.3), bevel=0.006))
    join(p, "Override_Panel", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# crates, barrel
# ---------------------------------------------------------------------------

def _crate_lab_a():
    reset("crate_lab_a", meta={
        "category": "facility_kit", "description": "Stackable olive lab crate, 0.94 x 0.74 x 0.79 m, "
        "steel corners, latches, hazard band, white label. Origin floor centre.",
    })
    p = []
    for s in (-1.0, 1.0):
        p.append(add_box(f"Skid{s}", (0.09, 0.68, 0.06), (s * 0.29, 0, 0.03), "M_Rubber", bevel=0.012))
    p.append(add_box("Body", (0.90, 0.70, 0.56), (0, 0, 0.36), "M_Olive", bevel=0.04))
    p.append(add_box("BottomBand", (0.94, 0.74, 0.075), (0, 0, 0.125), "M_Steel_Dark", bevel=0.02))
    for s in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            p.append(add_box(f"CornerPost{s}_{sy}", (0.07, 0.07, 0.56), (s * 0.425, sy * 0.325, 0.37), "M_Steel_Dark", bevel=0.018))
    p.append(add_box("TopBand", (0.94, 0.74, 0.06), (0, 0, 0.635), "M_Steel_Dark", bevel=0.018))
    # lid
    p.append(add_box("Lid", (0.93, 0.73, 0.10), (0, 0, 0.70), "M_Steel_Dark", bevel=0.03))
    p.append(add_box("LidInset", (0.70, 0.50, 0.03), (0, 0, 0.76), "M_Olive", bevel=0.014))
    for x in (-0.32, 0.0, 0.32):
        p.append(add_box(f"LidRib{x}", (0.06, 0.62, 0.036), (x, 0, 0.775), "M_Steel", bevel=0.012))
    # front details
    p.append(add_box("ChestStripeTeal", (0.62, 0.03, 0.05), (0, 0.355, 0.52), "M_Teal_Paint", bevel=0.01))
    p.append(add_box("ChestHazardBack", (0.66, 0.02, 0.085), (0, 0.353, 0.28), "M_Black", bevel=0.008))
    _hazard(p, "ChestHazard", -0.30, 0.30, 0.367, 0.28, n=6, w=0.055, h=0.07, tilt=0.62, thick=0.018)
    p.append(add_box("LabelPlate", (0.20, 0.02, 0.13), (-0.23, 0.357, 0.42), "M_White", bevel=0.008))
    p.append(add_box("LabelBar", (0.13, 0.012, 0.018), (-0.23, 0.367, 0.45), "M_Black", bevel=0.003))
    p.append(add_box("LabelBar2", (0.10, 0.012, 0.016), (-0.25, 0.367, 0.415), "M_Black", bevel=0.003))
    p.append(add_sphere("StatusLed", 0.014, (0.14, 0.36, 0.44), "E_Green", subdiv=1))
    for s in (-1.0, 1.0):
        p.append(add_box(f"Latch{s}", (0.10, 0.045, 0.13), (s * 0.27, 0.372, 0.615), "M_Steel_Light", bevel=0.016))
        p.append(add_box(f"LatchClasp{s}", (0.12, 0.035, 0.035), (s * 0.27, 0.368, 0.685), "M_Steel", bevel=0.01))
        # side handles
        p.append(add_cyl(f"SideHandle{s}", 0.02, 0.24, (s * 0.475, 0.0, 0.40), "M_Steel_Light", segs=8))
        for sy in (-0.10, 0.10):
            p.append(add_box(f"SideHandleBracket{s}_{sy}", (0.045, 0.04, 0.055), (s * 0.458, sy, 0.40), "M_Steel_Dark", bevel=0.01))
    p.append(add_cyl("RearHingeA", 0.03, 0.16, (-0.26, -0.36, 0.645), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=8))
    p.append(add_cyl("RearHingeB", 0.03, 0.16, (0.26, -0.36, 0.645), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=8))
    # bunker wear: moss at base and lid, rust drips from latches, mud splash, tape patch
    p.append(add_clump("CrateMossL", (-0.38, 0.30, 0.095), (0.18, 0.14, 0.07), "M_Moss_Dark", seed=121, blobs=4))
    p.append(add_clump("CrateMossR", (0.34, 0.26, 0.095), (0.14, 0.12, 0.055), "M_Moss", seed=122, blobs=3))
    p.append(add_clump("CrateMossLid", (-0.25, -0.18, 0.795), (0.22, 0.18, 0.035), "M_Moss_Dark", seed=125, blobs=3))
    p.append(add_streak("LatchRustA", (-0.302, 0.39, 0.575), 0.15, width=0.04, thick=0.02, mat="M_Rust", seed=123))
    p.append(add_streak("LatchRustB", (0.33, 0.365, 0.56), 0.22, width=0.05, thick=0.02, mat="M_Rust_Dark", seed=124))
    p.append(add_box("CrateTape", (0.22, 0.03, 0.05), (0.14, 0.356, 0.67), "M_Khaki", rot=(0.0, 0.05, 0.0), bevel=0.008))
    join(p, "Crate_Lab_A", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _crate_lab_b():
    reset("crate_lab_b", meta={
        "category": "facility_kit", "description": "Stackable heavy teal/steel container, 1.14 x 0.82 x 0.94 m, "
        "corner castings, cross-braced lid, hazard triangle. Origin floor centre.",
    })
    p = []
    p.append(add_box("Skid", (1.12, 0.80, 0.08), (0, 0, 0.04), "M_Steel_Dark", bevel=0.022))
    p.append(add_box("Body", (1.10, 0.78, 0.64), (0, 0, 0.42), "M_Steel_Dark", bevel=0.045))
    for s in (-1.0, 1.0):
        p.append(add_box(f"SidePanel{s}", (0.035, 0.60, 0.42), (s * 0.555, 0, 0.42), "M_Olive", bevel=0.016))
        for sz in (-1.0, 1.0):
            p.append(add_box(f"CornerCasting{s}_{sz}", (0.105, 0.105, 0.105), (s * 0.525, sz * 0.365, 0.76 if sz > 0 else 0.10),
                             "M_Steel", bevel=0.02))
            p.append(add_box(f"CornerCastingLo{s}_{sz}", (0.105, 0.105, 0.105), (s * 0.525, sz * 0.365, 0.10),
                             "M_Steel_Light", bevel=0.02))
    p.append(add_box("FrontPanel", (0.88, 0.03, 0.44), (0, 0.39, 0.42), "M_Teal_Paint", bevel=0.016))
    p.append(add_box("RearPanel", (0.88, 0.03, 0.44), (0, -0.39, 0.42), "M_Olive", bevel=0.016))
    for x in (-0.38, 0.0, 0.38):
        p.append(add_box(f"FrontRib{x}", (0.07, 0.045, 0.70), (x, 0.395, 0.42), "M_Steel_Dark", bevel=0.016))
        p.append(add_box(f"RearRib{x}", (0.07, 0.045, 0.70), (x, -0.395, 0.42), "M_Steel_Dark", bevel=0.016))
    for s in (-1.0, 1.0):
        p.append(add_box(f"SideRib{s}", (0.045, 0.09, 0.70), (s * 0.565, 0, 0.42), "M_Steel", bevel=0.016))
    # hazard triangle front left + stencil bars right
    p.append(add_prism("HazardTri", [(-0.11, -0.085), (0.11, -0.085), (0.0, 0.105)], 0.03, (-0.19, 0.405, 0.45), "M_Amber",
                       axis="Y", bevel=0.008))
    p.append(add_prism("HazardTriInner", [(-0.065, -0.045), (0.065, -0.045), (0.0, 0.06)], 0.026, (-0.19, 0.42, 0.447), "M_Black",
                       axis="Y", bevel=0.004))
    p.append(add_box("StencilA", (0.17, 0.02, 0.03), (0.19, 0.407, 0.50), "M_White", bevel=0.006))
    p.append(add_box("StencilB", (0.12, 0.02, 0.025), (0.165, 0.407, 0.445), "M_White", bevel=0.006))
    p.append(add_box("StencilC", (0.08, 0.02, 0.025), (0.145, 0.407, 0.39), "M_White", bevel=0.006))
    p.append(add_sphere("StatusLed", 0.015, (0.19, 0.41, 0.31), "E_Green", subdiv=1))
    # top lid with cross braces
    p.append(add_box("TopLid", (1.14, 0.82, 0.11), (0, 0, 0.865), "M_Steel_Dark", bevel=0.035))
    p.append(add_box("LidInner", (0.94, 0.62, 0.03), (0, 0, 0.925), "M_Olive", bevel=0.012))
    for s in (-1.0, 1.0):
        p.append(add_box(f"LidBrace{s}", (0.66, 0.085, 0.04), (0, 0, 0.93), "M_Steel_Light", rot=(0, s * 0.60, 0), bevel=0.014))
    p.append(add_cyl("LidHub", 0.11, 0.04, (0, 0, 0.94), "M_Steel_Dark", segs=12, bevel=0.012))
    p.append(add_cyl("LidHubInset", 0.055, 0.03, (0, 0, 0.962), "M_Amber", segs=10, bevel=0.008))
    # side handles
    for s in (-1.0, 1.0):
        p.append(add_box(f"SideGrip{s}", (0.05, 0.24, 0.07), (s * 0.575, 0.16, 0.36), "M_Steel_Light", bevel=0.016))
        p.append(add_box(f"SideGripB{s}", (0.05, 0.24, 0.07), (s * 0.575, -0.16, 0.36), "M_Steel_Light", bevel=0.016))
    p.append(bolts("SkidBolt", [(-0.5, 0.36, 0.08), (0.5, 0.36, 0.08), (-0.5, -0.36, 0.08), (0.5, -0.36, 0.08)], "Z", radius=0.024, height=0.02))
    # bunker wear: moss along the base and across the lid, rust bleeding from the front ribs, mud corner
    p.append(add_clump("CrateMossL", (-0.46, 0.34, 0.10), (0.20, 0.16, 0.08), "M_Moss_Dark", seed=131, blobs=4))
    p.append(add_clump("CrateMossR", (0.47, -0.30, 0.10), (0.16, 0.20, 0.07), "M_Moss", seed=135, blobs=3))
    p.append(add_clump("CrateMossTop", (0.28, -0.16, 0.915), (0.30, 0.26, 0.04), "M_Moss_Dark", seed=132, blobs=4))
    p.append(add_streak("HazardRust", (0.06, 0.408, 0.62), 0.30, width=0.06, thick=0.022, mat="M_Rust", seed=133))
    p.append(add_streak("RearRust", (-0.20, 0.398, 0.95), 0.10, width=0.05, thick=0.02, mat="M_Rust_Dark", seed=136))
    p.append(add_clump("MudCorner", (0.36, 0.40, 0.13), (0.18, 0.08, 0.09), "M_Rust_Dark", seed=134, blobs=2))
    join(p, "Crate_Lab_B", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _crate_lab_c():
    reset("crate_lab_c", meta={
        "category": "facility_kit", "description": "Tall cryo/sample transport case, 0.82 x 0.82 x 1.12 m, "
        "teal shell, glowing cyan gauge strip, carry handle, hazard band. Origin floor centre.",
    })
    p = []
    p.append(add_box("Base", (0.82, 0.82, 0.10), (0, 0, 0.05), "M_Steel_Dark", bevel=0.026))
    for s in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            p.append(add_box(f"FootPad{s}_{sy}", (0.14, 0.14, 0.045), (s * 0.33, sy * 0.33, 0.0225), "M_Rubber", bevel=0.01))
    p.append(add_box("Shell", (0.74, 0.74, 0.86), (0, 0, 0.56), "M_Olive", bevel=0.07))
    for s in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            p.append(add_box(f"CornerRib{s}_{sy}", (0.075, 0.075, 0.88), (s * 0.355, sy * 0.355, 0.56), "M_Steel_Dark", bevel=0.02))
        p.append(add_box(f"SideBand{s}", (0.03, 0.46, 0.30), (s * 0.374, 0, 0.62), "M_Steel", bevel=0.014))
    p.append(add_box("MidBand", (0.78, 0.78, 0.055), (0, 0, 0.24), "M_Steel", bevel=0.018))
    p.append(add_box("HazardBandFront", (0.62, 0.025, 0.09), (0, 0.377, 0.235), "M_Black", bevel=0.008))
    _hazard(p, "HazardBand", -0.29, 0.29, 0.392, 0.235, n=6, w=0.055, h=0.075, tilt=0.62, thick=0.018)
    # front gauge recess
    p.append(add_box("GaugeRecess", (0.30, 0.04, 0.36), (0, 0.368, 0.72), "M_Black", bevel=0.02))
    p.append(add_box("GaugeBezel", (0.24, 0.03, 0.30), (0, 0.39, 0.72), "M_Steel_Dark", bevel=0.014))
    for i in range(3):
        p.append(add_box(f"GaugeBar{i}", (0.16, 0.02, 0.032), (0, 0.408, 0.63 + i * 0.075), "E_Cyan", bevel=0.008))
    p.append(add_box("GaugeReadout", (0.17, 0.02, 0.055), (0, 0.408, 0.815), "Screen", bevel=0.008))
    for s in (-1.0, 1.0):
        p.append(add_sphere(f"GaugeLed{s}", 0.014, (s * 0.105, 0.408, 0.565), "E_Amber" if s > 0 else "E_Green", subdiv=1))
        for i in range(4):
            p.append(add_box(f"SideVent{s}_{i}", (0.02, 0.30, 0.026), (s * 0.376, 0, 0.52 + i * 0.05), "M_Black", bevel=0.006)) if i < 2 else None
    # top lid + handle
    p.append(add_box("Lid", (0.80, 0.80, 0.10), (0, 0, 1.02), "M_Steel_Dark", bevel=0.03))
    p.append(add_box("LidPad", (0.60, 0.52, 0.03), (0, -0.04, 1.078), "M_Steel", bevel=0.012))
    for s in (-1.0, 1.0):
        p.append(add_box(f"HandlePost{s}", (0.045, 0.06, 0.075), (s * 0.17, 0.02, 1.075), "M_Steel_Light", bevel=0.014))
    p.append(add_cyl("HandleBar", 0.028, 0.42, (0, 0.02, 1.105), "M_Rubber", rot=(0, PI * 0.5, 0), segs=10, bevel=0.008))
    p.append(add_box("FrontClasp", (0.16, 0.04, 0.09), (0, 0.395, 0.955), "M_Steel_Light", bevel=0.016))
    p.append(add_box("FrontClaspAmber", (0.10, 0.03, 0.03), (0, 0.42, 0.955), "M_Amber", bevel=0.006))
    p.append(bolts("BaseBolt", [(-0.36, 0.36, 0.10), (0.36, 0.36, 0.10), (-0.36, -0.36, 0.10), (0.36, -0.36, 0.10)], "Z", radius=0.022, height=0.02))
    # bunker wear: moss at base and on lid, rust streaks running down from the gauge, grime
    p.append(add_clump("CaseMossL", (-0.33, 0.30, 0.105), (0.16, 0.14, 0.08), "M_Moss_Dark", seed=141, blobs=4))
    p.append(add_clump("CaseMossTop", (-0.16, -0.14, 1.085), (0.24, 0.22, 0.035), "M_Moss_Dark", seed=142, blobs=3))
    p.append(add_streak("CaseRustA", (0.185, 0.375, 0.52), 0.24, width=0.05, thick=0.02, mat="M_Rust", seed=143))
    p.append(add_streak("CaseRustB", (-0.235, 0.375, 0.50), 0.17, width=0.042, thick=0.02, mat="M_Rust_Dark", seed=144))
    p.append(add_box("CaseTape", (0.20, 0.03, 0.045), (0.12, 0.378, 0.36), "M_Khaki", rot=(0.0, -0.08, 0.0), bevel=0.006))
    join(p, "Crate_Lab_C", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def _barrel_hazard():
    reset("barrel_hazard", meta={
        "category": "facility_kit", "description": "Hazard drum r=0.30 m, 0.93 m tall: gunmetal drum, "
        "amber/black diagonal band, steel ribs, bung caps, rust base. Origin floor centre.",
    })
    p = []
    p.append(add_cyl("Drum", 0.285, 0.86, (0, 0, 0.46), "M_Steel_Dark", segs=18))
    p.append(add_cyl("RustBase", 0.289, 0.09, (0, 0, 0.095), "M_Rust", segs=18))
    p.append(add_torus("RimBottom", 0.283, 0.022, (0, 0, 0.045), "M_Steel", major_segs=22, minor_segs=6))
    p.append(add_torus("RimTop", 0.283, 0.022, (0, 0, 0.878), "M_Steel", major_segs=22, minor_segs=6))
    p.append(add_torus("RibMidA", 0.288, 0.015, (0, 0, 0.70), "M_Steel", major_segs=22, minor_segs=6))
    p.append(add_torus("RibMidB", 0.288, 0.015, (0, 0, 0.21), "M_Steel", major_segs=22, minor_segs=6))
    # amber band with black diagonal bars
    p.append(add_cyl("HazardBand", 0.2905, 0.22, (0, 0, 0.46), "M_Amber", segs=18, cap=False))
    for k in range(10):
        ang = k * TAU / 10.0
        R = 0.292
        p.append(add_box(f"BandSlash{k}", (0.052, 0.02, 0.225), (-math.sin(ang) * R, math.cos(ang) * R, 0.46),
                         "M_Black", rot=(0.0, 0.62, ang), bevel=0.006))
    # lid + bungs
    p.append(add_cyl("Lid", 0.30, 0.04, (0, 0, 0.905), "M_Steel_Light", segs=20, bevel=0.012))
    p.append(add_torus("LidRecess", 0.20, 0.014, (0, 0, 0.928), "M_Steel_Dark", major_segs=22, minor_segs=5))
    p.append(add_cyl("BungA", 0.045, 0.03, (0.15, -0.07, 0.935), "M_Steel_Dark", segs=10, bevel=0.008))
    p.append(add_cyl("BungB", 0.032, 0.03, (-0.13, 0.10, 0.935), "M_Amber", segs=10, bevel=0.008))
    # white hazard diamond label
    p.append(add_prism("Label", [(-0.075, 0.0), (0.0, 0.075), (0.075, 0.0), (0.0, -0.075)], 0.02, (0.0, 0.292, 0.755),
                       "M_White", axis="Y", rot=(0, 0, 0), bevel=0.004))
    p.append(add_prism("LabelRed", [(-0.048, 0.0), (0.0, 0.048), (0.048, 0.0), (0.0, -0.048)], 0.018, (0.0, 0.304, 0.755),
                       "M_RedPaint", axis="Y", bevel=0.003))
    p.append(add_box("LabelBar", (0.03, 0.012, 0.07), (0.0, 0.314, 0.76), "M_White", rot=(0, 0.0, 0.0), bevel=0.003))
    # bunker wear: rust weeping down the front, moss climbing the base and sitting on the lid, leaked slime
    p.append(add_streak("BarrelRustA", (0.10, 0.272, 0.87), 0.25, width=0.055, thick=0.022, mat="M_Rust", seed=153))
    p.append(add_streak("BarrelRustB", (-0.165, 0.238, 0.72), 0.20, width=0.045, thick=0.02, mat="M_Rust_Dark", seed=154))
    p.append(add_streak("BarrelRustC", (0.20, 0.21, 0.66), 0.34, width=0.05, thick=0.022, mat="M_Rust_Dark", seed=156))
    p.append(add_clump("BarrelMossL", (-0.24, 0.15, 0.085), (0.15, 0.15, 0.07), "M_Moss_Dark", seed=151, blobs=4))
    p.append(add_clump("BarrelMossTop", (0.06, -0.10, 0.935), (0.18, 0.16, 0.03), "M_Moss_Dark", seed=152, blobs=3))
    p.append(add_clump("BarrelDent", (0.20, 0.14, 0.30), (0.10, 0.14, 0.10), "M_Rust", seed=157, blobs=2))
    p.append(add_puddle("BarrelPuddle", (0.04, 0.16, 0.004), 0.30, 0.16, "M_Slime", seed=155))
    join(p, "Barrel_Hazard", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# lab_tank
# ---------------------------------------------------------------------------

def _lab_tank():
    reset("lab_tank", meta={
        "category": "facility_kit",
        "description": "Specimen tank: 0.82 x 0.82 m base, ~2.2 m tall. Glass cylinder (M_Glass) with "
                       "translucent TankFluid, floating foetal specimen, glowing rings (Specimen / "
                       "E_Bio_Green), cage ribs, gauge, valve wheel, pipes. Origin floor centre.",
        "notes": "Pulse Specimen / E_Bio_Green materials for the tank glow.",
    })
    p = []
    # base
    p.append(add_box("Base", (0.82, 0.82, 0.16), (0, 0, 0.08), "M_Steel_Dark", bevel=0.04))
    for s in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            p.append(add_box(f"FootPad{s}_{sy}", (0.16, 0.16, 0.05), (s * 0.33, sy * 0.33, 0.025), "M_Rubber", bevel=0.012))
    _hazard(p, "BaseHazard", -0.38, 0.38, 0.415, 0.08, n=8, w=0.055, h=0.10, tilt=0.62, thick=0.02)
    p.append(add_cyl("BaseStep", 0.36, 0.10, (0, 0, 0.21), "M_Steel", segs=20, bevel=0.02))
    p.append(add_cyl("BaseStepAmber", 0.365, 0.03, (0, 0, 0.235), "M_Amber", segs=20))
    # glass + fluid + specimen
    p.append(add_cyl("Glass", 0.30, 1.54, (0, 0, 1.03), "M_Glass", segs=24, cap=True))
    p.append(add_cyl("Fluid", 0.272, 1.44, (0, 0, 1.02), "TankFluid", segs=20))
    p.append(add_cyl("FluidRingBottom", 0.276, 0.025, (0, 0, 0.32), "Specimen", segs=20))
    p.append(add_cyl("FluidRingTop", 0.276, 0.025, (0, 0, 1.71), "Specimen", segs=20))
    # specimen (curled foetal silhouette)
    p.append(add_tube("SpecimenSpine", [(0.04, 0.02, 0.66), (-0.02, 0.06, 0.84), (-0.06, 0.06, 1.02),
                                        (-0.03, 0.02, 1.20), (0.03, 0.04, 1.33)],
                      [0.03, 0.042, 0.046, 0.046, 0.05], "Flesh_Shadow", sides=8, samples=4))
    p.append(add_sphere("SpecimenSkull", 0.088, (0.04, 0.05, 1.39), "Flesh_Shadow", scale=(1.08, 1.0, 0.95), subdiv=2))
    p.append(add_sphere("SpecimenBrow", 0.05, (0.07, 0.12, 1.44), "Flesh_Shadow", scale=(1.2, 0.7, 0.6), subdiv=1))
    for i, z in enumerate((0.90, 0.99, 1.08, 1.17)):
        for s in (-1.0, 1.0):
            p.append(add_tube(f"SpecimenRib{i}_{s}", [(-0.035, 0.0, z), (s * 0.085, 0.015, z - 0.012),
                                                      (s * 0.05, 0.095, z - 0.03)], [0.012, 0.014, 0.009],
                              "Bone", sides=6, samples=3))
    for s in (-1.0, 1.0):
        p.append(add_tube(f"SpecimenArm{s}", [(s * 0.06, 0.035, 1.23), (s * 0.135, 0.09, 1.06),
                                              (s * 0.105, 0.14, 0.90), (s * 0.03, 0.125, 0.83), (s * 0.01, 0.13, 0.88)],
                          [0.026, 0.023, 0.017, 0.011, 0.004], "Flesh_Shadow", sides=7, samples=3))
        p.append(add_tube(f"SpecimenLeg{s}", [(s * 0.03, 0.025, 0.72), (s * 0.12, 0.06, 0.66),
                                              (s * 0.15, 0.1, 0.76), (s * 0.09, 0.12, 0.86)],
                          [0.028, 0.024, 0.017, 0.005], "Flesh_Shadow", sides=7, samples=3))
    p.append(add_tube("SpecimenTail", [(0.04, 0.02, 0.67), (0.13, -0.03, 0.59), (0.19, 0.0, 0.71),
                                       (0.15, 0.05, 0.90), (0.09, 0.06, 1.0)],
                      [0.03, 0.026, 0.02, 0.013, 0.004], "Flesh_Shadow", sides=7, samples=3))
    for i, (x, y, z) in enumerate(((0.0, 0.09, 0.98), (-0.025, 0.085, 1.10), (0.0, 0.10, 1.22),
                                   (0.105, 0.12, 1.17), (0.12, 0.09, 0.74))):
        p.append(add_sphere(f"SpecimenGlow{i}", 0.022, (x, y, z), "E_Bio_Green", subdiv=1))
    # cage ribs + clamp rings
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            p.append(add_box(f"CageBar{sx}_{sy}", (0.036, 0.036, 1.56), (sx * 0.214, sy * 0.214, 1.03), "M_Steel_Dark",
                             bevel=0.01))
    for z in (0.32, 1.03, 1.74):
        p.append(add_torus(f"ClampRing{z}", 0.305, 0.026, (0, 0, z), "M_Steel_Dark", major_segs=24, minor_segs=6))
    for i, ang in enumerate((0.0, TAU / 3.0, 2.0 * TAU / 3.0)):
        p.append(add_sphere(f"ClampBolt{i}", 0.026, (math.cos(ang + 0.6) * 0.33, math.sin(ang + 0.6) * 0.33, 1.03),
                            "M_Steel_Light", subdiv=1))
    # top cap + dome + vents
    p.append(add_cyl("TopCap", 0.37, 0.17, (0, 0, 1.885), "M_Steel_Dark", segs=20, bevel=0.03))
    p.append(add_cyl("TopCapAmber", 0.375, 0.03, (0, 0, 1.825), "M_Amber", segs=20))
    p.append(add_cyl("TopDome", 0.23, 0.09, (0, 0, 2.01), "M_Steel", segs=16, bevel=0.02))
    p.append(add_cyl("TopDomeCap", 0.13, 0.05, (0, 0, 2.075), "M_Steel_Dark", segs=12, bevel=0.012))
    p.append(add_cyl("VentStack", 0.065, 0.16, (-0.2, -0.14, 2.08), "M_Steel_Dark", segs=10, bevel=0.012))
    p.append(add_cyl("VentStackCap", 0.085, 0.03, (-0.2, -0.14, 2.165), "M_Steel_Light", segs=10, bevel=0.008))
    p.append(add_sphere("TopLed", 0.022, (-0.2, -0.14, 2.195), "E_Amber", subdiv=1))
    # gauge (front right)
    p.append(add_cyl("GaugeBody", 0.095, 0.055, (0.23, 0.345, 1.885), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.012))
    p.append(add_cyl("GaugeFace", 0.078, 0.03, (0.23, 0.378, 1.885), "M_White", rot=(PI * 0.5, 0, 0), segs=14))
    p.append(add_torus("GaugeBezel", 0.086, 0.015, (0.23, 0.385, 1.885), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=18, minor_segs=5))
    p.append(add_box("GaugeNeedle", (0.014, 0.02, 0.07), (0.245, 0.398, 1.905), "M_RedPaint", rot=(0, 0.7, 0), bevel=0.003))
    p.append(add_box("GaugeReadout", (0.12, 0.03, 0.065), (0.0, 0.352, 1.885), "Screen", bevel=0.012))
    # valve wheel (front left)
    p.append(add_cyl("ValveStem", 0.024, 0.10, (-0.28, 0.355, 1.885), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=8))
    p.append(add_torus("ValveWheel", 0.085, 0.017, (-0.28, 0.41, 1.885), "M_RedPaint", rot=(PI * 0.5, 0, 0), major_segs=18, minor_segs=6))
    for k in range(3):
        a = k * TAU / 3.0
        p.append(add_box(f"ValveSpoke{k}", (0.022, 0.02, 0.15), (-0.28, 0.41, 1.885), "M_RedPaint", rot=(0, a, 0), bevel=0.006))
    p.append(add_cyl("ValveHub", 0.032, 0.05, (-0.28, 0.41, 1.885), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=10, bevel=0.008))
    # pipes running down the back
    p.append(add_tube("PipeA", [(0.12, -0.12, 2.03), (0.2, -0.3, 2.02), (0.27, -0.42, 1.88), (0.28, -0.44, 1.3),
                                (0.28, -0.44, 0.28), (0.28, -0.52, 0.12)], 0.042, "M_Steel_Light", sides=8, samples=4))
    p.append(add_tube("PipeB", [(-0.1, -0.14, 2.02), (-0.2, -0.32, 2.0), (-0.26, -0.42, 1.86), (-0.27, -0.44, 1.2),
                                (-0.27, -0.44, 0.3)], 0.034, "M_Copper", sides=8, samples=4))
    p.append(add_cyl("PipeClamp", 0.05, 0.06, (0.28, -0.44, 0.9), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=10))
    # --- bunker growth: murky algae/moss smeared over the glass, clumps at the base, rust streaks
    p.append(add_clump("TankAlgaeA", (0.23, 0.17, 0.40), (0.16, 0.16, 0.26), "M_Moss_Dark", seed=161, blobs=4))
    p.append(add_clump("TankAlgaeB", (-0.24, 0.11, 0.62), (0.14, 0.15, 0.30), "M_Moss", seed=162, blobs=3))
    p.append(add_clump("TankAlgaeC", (-0.11, -0.26, 0.90), (0.16, 0.13, 0.28), "M_Moss_Dark", seed=163, blobs=3))
    p.append(add_clump("TankAlgaeD", (0.20, -0.19, 1.30), (0.13, 0.13, 0.24), "M_Moss", seed=167, blobs=3))
    p.append(add_clump("TankBaseMoss", (-0.32, 0.30, 0.20), (0.24, 0.18, 0.11), "M_Moss_Dark", seed=164, blobs=4))
    p.append(add_clump("TankBaseMossR", (0.34, -0.24, 0.20), (0.18, 0.22, 0.09), "M_Moss", seed=168, blobs=3))
    p.append(add_streak("TankRustCap", (0.31, 0.345, 1.86), 0.30, width=0.055, thick=0.024, mat="M_Rust", seed=165))
    p.append(add_streak("TankRustCapB", (-0.08, 0.37, 1.80), 0.20, width=0.045, thick=0.02, mat="M_Rust_Dark", seed=169))
    p.append(add_puddle("TankPuddle", (0.04, 0.42, 0.004), 0.38, 0.18, "M_Slime", seed=166))
    join(p, "Lab_Tank", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# server_rack
# ---------------------------------------------------------------------------

def _server_rack():
    reset("server_rack", meta={
        "category": "facility_kit",
        "description": "Server rack cabinet 1.0 x 0.82 x 1.98 m: dark vented front with 8 blade bays, "
                       "cyan/green/amber LED clusters, door handle, cable bundle. Origin floor centre.",
        "notes": "LED meshes use E_Cyan / E_Green / E_Amber / E_Red materials.",
    })
    p = []
    p.append(add_box("Plinth", (1.0, 0.80, 0.08), (0, 0, 0.04), "M_Steel_Dark", bevel=0.022))
    p.append(add_box("Cabinet", (0.96, 0.72, 1.82), (0, -0.02, 0.99), "M_Olive", bevel=0.03))
    p.append(add_box("TopCap", (1.0, 0.76, 0.08), (0, -0.02, 1.93), "M_Steel", bevel=0.024))
    # front door frame + bays
    p.append(add_box("DoorBack", (0.86, 0.05, 1.70), (0, 0.345, 0.99), "M_Black", bevel=0.02))
    for s in (-1.0, 1.0):
        p.append(add_box(f"DoorRail{s}", (0.05, 0.06, 1.74), (s * 0.435, 0.352, 0.99), "M_Steel", bevel=0.016))
        p.append(add_box(f"SidePlate{s}", (0.025, 0.58, 1.40), (s * 0.489, -0.02, 1.0), "M_Steel", bevel=0.012))
        p.append(add_box(f"SideStripe{s}", (0.02, 0.46, 0.05), (s * 0.505, -0.02, 1.74), "M_Amber", bevel=0.008))
    p.append(add_box("DoorTopRail", (0.92, 0.06, 0.05), (0, 0.352, 1.845), "M_Steel", bevel=0.016))
    p.append(add_box("DoorBottomRail", (0.92, 0.06, 0.06), (0, 0.352, 0.135), "M_Steel", bevel=0.016))
    # Many indicator lamps are dead/dark; only a few dim LEDs still flicker on the old racks
    led_mats = ["E_Cyan", "M_Black", "E_Green", "M_Bare", "E_Green", "M_Black", "E_Amber", "E_Red", "M_Black", "E_Green", "M_Bare"]
    for i in range(8):
        z = 0.325 + i * 0.19
        bay = "M_Steel_Dark" if i % 2 == 0 else "M_Steel"
        p.append(add_box(f"Bay{i}", (0.80, 0.035, 0.15), (0, 0.372, z), bay, bevel=0.012))
        p.append(add_box(f"BaySlatA{i}", (0.42, 0.02, 0.016), (-0.16, 0.392, z + 0.035), "M_Black", bevel=0.004))
        p.append(add_box(f"BaySlatB{i}", (0.42, 0.02, 0.016), (-0.16, 0.392, z - 0.02), "M_Black", bevel=0.004))
        for k in range(4):
            m = led_mats[(i * 3 + k * 2) % len(led_mats)]
            p.append(add_box(f"Led{i}_{k}", (0.026, 0.014, 0.024), (-0.375 + k * 0.03, 0.394, z + 0.03),
                             m, bevel=0.005))
        # long activity strip (dead on odd bays)
        strip_m = led_mats[(i * 2) % len(led_mats)] if i % 2 == 0 else "M_Steel_Light"
        p.append(add_box(f"ActStrip{i}", (0.14, 0.014, 0.02), (0.28, 0.394, z + 0.035), strip_m, bevel=0.004))
        p.append(add_box(f"BayHandleA{i}", (0.022, 0.03, 0.11), (-0.405, 0.398, z), "M_Steel_Light", bevel=0.006))
        p.append(add_box(f"BayHandleB{i}", (0.022, 0.03, 0.11), (0.405, 0.398, z), "M_Steel_Light", bevel=0.006))
        p.append(add_box(f"BayLedDot{i}", (0.018, 0.014, 0.018), (0.17, 0.394, z - 0.035),
                         "E_Green" if i % 3 == 0 else "M_Steel_Light", bevel=0.004))
    # door handle + lock
    p.append(add_cyl("DoorHandle", 0.02, 0.34, (0.415, 0.415, 1.0), "M_Steel_Light", segs=8, bevel=0.006))
    for z in (0.86, 1.14):
        p.append(add_box(f"DoorHandleBracket{z}", (0.045, 0.055, 0.045), (0.405, 0.388, z), "M_Steel_Dark", bevel=0.01))
    p.append(add_cyl("DoorLock", 0.028, 0.03, (0.40, 0.40, 1.24), "E_Amber", rot=(PI * 0.5, 0, 0), segs=8, bevel=0.006))
    for z in (0.28, 0.99, 1.70):
        p.append(add_cyl(f"Hinge{z}", 0.03, 0.14, (-0.462, 0.385, z), "M_Steel_Light", segs=8, bevel=0.006))
    # top cable bundle arcing back
    for k, (x, r, m) in enumerate(((0.10, 0.036, "M_Rubber"), (-0.04, 0.032, "M_Rubber"), (-0.2, 0.028, "M_Copper"),
                                   (0.25, 0.024, "M_Rubber"))):
        p.append(add_tube(f"TopCable{k}", [(x, -0.10, 1.94), (x + 0.03, -0.3, 1.95), (x + 0.04, -0.42, 1.90),
                                           (x + 0.04, -0.46, 1.76), (x + 0.04, -0.44, 1.55)], r, m, sides=8, samples=4))
    p.append(add_box("TopTray", (0.72, 0.24, 0.035), (-0.02, -0.24, 1.955), "M_Steel_Dark", bevel=0.01))
    # rear vent
    for i in range(5):
        p.append(add_box(f"RearVent{i}", (0.56, 0.02, 0.03), (0.0, -0.385, 0.35 + i * 0.075), "M_Black", bevel=0.008))
    p.append(add_box("RearPanel", (0.72, 0.03, 0.60), (0.0, -0.378, 0.52), "M_Steel", bevel=0.02))
    # bunker wear: moss at the base and across the top, rust drips down live bays, dust/grime patches
    p.append(add_clump("RackMossL", (-0.43, 0.36, 0.13), (0.18, 0.12, 0.08), "M_Moss_Dark", seed=171, blobs=4))
    p.append(add_clump("RackMossR", (0.42, -0.30, 0.13), (0.15, 0.17, 0.07), "M_Moss", seed=175, blobs=3))
    p.append(add_clump("RackMossTop", (-0.20, 0.10, 1.975), (0.26, 0.20, 0.035), "M_Moss_Dark", seed=172, blobs=4))
    p.append(add_streak("RackRustA", (0.30, 0.395, 1.80), 0.36, width=0.05, thick=0.022, mat="M_Rust", seed=173))
    p.append(add_streak("RackRustB", (-0.24, 0.395, 0.22 + 0.0), 0.12, width=0.05, thick=0.02, mat="M_Rust_Dark", seed=174)) if False else None
    p.append(add_streak("RackRustC", (-0.26, 0.394, 1.52), 0.30, width=0.055, thick=0.022, mat="M_Rust_Dark", seed=174))
    p.append(add_box("RackTape", (0.24, 0.03, 0.05), (0.14, 0.392, 0.245), "M_Khaki", rot=(0.0, 0.05, 0.0), bevel=0.006))
    join(p, "Server_Rack", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# locker_bank (one door ajar)
# ---------------------------------------------------------------------------

def _locker_bank():
    reset("locker_bank", meta={
        "category": "facility_kit",
        "description": "Locker bank 1.24 x 0.56 x 1.97 m with 4 vented doors, number plates, "
                       "latches; right-hand door ajar. Origin floor centre.",
        "notes": "Door panel materials alternate M_Teal_Paint / M_Steel_Dark.",
    })
    p = []
    p.append(add_box("Plinth", (1.22, 0.56, 0.08), (0, 0, 0.04), "M_Steel_Dark", bevel=0.02))
    p.append(add_box("Cabinet", (1.20, 0.52, 1.82), (0, -0.015, 0.99), "M_Steel_Dark", bevel=0.025))
    p.append(add_box("TopCap", (1.24, 0.56, 0.07), (0, -0.015, 1.935), "M_Steel", bevel=0.02))
    p.append(add_box("Kick", (1.16, 0.05, 0.08), (0, 0.25, 0.11), "M_Black", bevel=0.01))
    p.append(add_box("TopStripe", (1.10, 0.03, 0.036), (0, 0.262, 1.885), "M_Amber", bevel=0.008))
    door_xs = (-0.435, -0.145, 0.145, 0.435)
    door_mats = ["M_Teal_Paint", "M_Olive", "M_Teal_Paint", "M_Steel_Dark"]
    for di, x in enumerate(door_xs):
        d = []
        m = door_mats[di]
        d.append(add_box("Door", (0.265, 0.04, 1.62), (x, 0.262, 1.0), m, bevel=0.018))
        d.append(add_box("DoorInset", (0.205, 0.02, 1.12), (x, 0.288, 0.92), "M_Steel_Dark" if m != "M_Steel_Dark" else "M_Steel",
                         bevel=0.012))
        for k in range(3):
            d.append(add_box(f"Vent{k}", (0.15, 0.025, 0.022), (x - 0.01, 0.302, 1.68 - k * 0.052), "M_Black", bevel=0.006))
            d.append(add_box(f"LowVent{k}", (0.15, 0.025, 0.022), (x - 0.01, 0.302, 0.345 + k * 0.042), "M_Black", bevel=0.006))
        d.append(add_box("NumPlate", (0.075, 0.02, 0.05), (x - 0.065, 0.30, 1.42), "M_Steel_Light", bevel=0.008))
        d.append(add_box("NumBar", (0.04, 0.012, 0.016), (x - 0.065, 0.312, 1.42), "M_Black", bevel=0.003))
        d.append(add_box("LatchPlate", (0.04, 0.035, 0.13), (x + 0.092, 0.30, 1.02), "M_Steel_Light", bevel=0.012))
        d.append(add_torus("LockRing", 0.026, 0.008, (x + 0.092, 0.325, 0.95), "M_Steel_Dark", rot=(PI * 0.5, 0, 0),
                           major_segs=12, minor_segs=5))
        if di == 1:
            d.append(add_box("WarningTag", (0.11, 0.018, 0.075), (x - 0.01, 0.303, 1.24), "M_Amber", bevel=0.008))
            d.append(add_box("WarningTagBar", (0.07, 0.014, 0.016), (x - 0.01, 0.315, 1.24), "M_Black", bevel=0.003))
        if di == 3:
            d.append(add_box("TornTape", (0.09, 0.02, 0.20), (x - 0.04, 0.303, 1.52), "M_White", rot=(0, 0.25, 0), bevel=0.004))
        # hinges
        for z in (0.35, 1.0, 1.65):
            d.append(add_cyl(f"DoorHinge{z}", 0.018, 0.09, (x - 0.132, 0.285, z), "M_Steel_Light", segs=8, bevel=0.004))
        if di == 3:
            # ajar: rotate door parts around its left hinge
            hinge = Vector((x - 0.133, 0.26, 1.0))
            M = Matrix.Translation(hinge) @ Matrix.Rotation(0.40, 4, "Z") @ Matrix.Translation(-hinge)
            for ob in d:
                ob.data.transform(M)
        p.extend(d)
    # interior visible behind the ajar door (dark cavity + shelf + hanging strap)
    p.append(add_box("AjarCavity", (0.24, 0.02, 1.60), (0.435, 0.245, 1.0), "M_Black", bevel=0.004))
    p.append(add_box("AjarShelf", (0.23, 0.30, 0.025), (0.435, 0.11, 1.55), "M_Steel", bevel=0.008))
    p.append(add_tube("AjarStrap", [(0.40, 0.24, 1.50), (0.42, 0.26, 1.38), (0.39, 0.27, 1.28), (0.41, 0.25, 1.20)],
                      [0.018, 0.016, 0.02, 0.008], "M_Rubber", sides=6, samples=3))
    # sides + top conduit
    for s in (-1.0, 1.0):
        p.append(add_box(f"SidePanel{s}", (0.025, 0.46, 1.64), (s * 0.608, -0.015, 1.0), "M_Steel", bevel=0.012))
        p.append(add_box(f"SideStripe{s}", (0.02, 0.34, 0.045), (s * 0.622, -0.015, 1.72), "M_Amber", bevel=0.008))
        p.append(bolts(f"SideBolt{s}", [(s * 0.622, -0.15, 0.32), (s * 0.622, 0.12, 0.32), (s * 0.622, -0.15, 1.62), (s * 0.622, 0.12, 1.62)],
                       "X", radius=0.022, height=0.022))
    p.append(add_cyl("TopConduit", 0.04, 1.1, (0, -0.12, 2.0 - 0.02), "M_Rubber", rot=(0, PI * 0.5, 0), segs=8))
    p.append(add_box("TopBox", (0.26, 0.22, 0.05), (-0.3, -0.1, 1.985), "M_Steel_Dark", bevel=0.014))
    # bunker wear: moss creeping up the base and over the top, rust drips bleeding down the doors
    p.append(add_clump("LockerMossL", (-0.46, 0.27, 0.13), (0.20, 0.12, 0.09), "M_Moss_Dark", seed=181, blobs=4))
    p.append(add_clump("LockerMossR", (0.24, 0.27, 0.13), (0.16, 0.12, 0.07), "M_Moss", seed=185, blobs=3))
    p.append(add_clump("LockerMossTop", (0.30, -0.06, 1.975), (0.26, 0.22, 0.035), "M_Moss_Dark", seed=182, blobs=4))
    p.append(add_streak("LockerRustA", (-0.48, 0.303, 1.62), 0.42, width=0.055, thick=0.022, mat="M_Rust", seed=183))
    p.append(add_streak("LockerRustB", (-0.06, 0.303, 1.32), 0.36, width=0.05, thick=0.02, mat="M_Rust_Dark", seed=184))
    p.append(add_streak("LockerRustC", (-0.20, 0.303, 0.62), 0.28, width=0.045, thick=0.02, mat="M_Rust", seed=186))
    join(p, "Locker_Bank", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# bunk_bed
# ---------------------------------------------------------------------------

def _bunk_bed():
    reset("bunk_bed", meta={
        "category": "facility_kit",
        "description": "Two-tier steel bunk bed 0.95 m wide (X) x 2.0 m long (Y in Blender / Z in "
                       "Godot) x 1.47 m tall, with mattresses, pillows, blankets, ladder on +X side, "
                       "under-bed crate. Origin floor centre.",
        "notes": "Head end at Godot z=-1 (Blender +Y).",
    })
    p = []
    # posts + top rails
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            p.append(add_box(f"Post{sx}_{sy}", (0.06, 0.06, 1.45), (sx * 0.445, sy * 0.97, 0.725), "M_Steel_Dark", bevel=0.012))
            p.append(add_box(f"PostFoot{sx}_{sy}", (0.09, 0.09, 0.05), (sx * 0.445, sy * 0.97, 0.025), "M_Rubber", bevel=0.012))
        p.append(add_box(f"TopRail{sx}", (0.05, 1.96, 0.05), (sx * 0.445, 0.0, 1.435), "M_Steel_Dark", bevel=0.012))
    for sy in (-1.0, 1.0):
        p.append(add_box(f"EndRailTop{sy}", (0.90, 0.05, 0.05), (0.0, sy * 0.97, 1.435), "M_Steel_Dark", bevel=0.012))
        p.append(add_box(f"EndRailMid{sy}", (0.90, 0.05, 0.055), (0.0, sy * 0.97, 0.96), "M_Steel_Dark", bevel=0.012))
        p.append(add_box(f"EndRailLow{sy}", (0.90, 0.05, 0.055), (0.0, sy * 0.97, 0.39), "M_Steel_Dark", bevel=0.012))
    # lower bunk
    for sx in (-1.0, 1.0):
        p.append(add_box(f"LowerRail{sx}", (0.055, 1.94, 0.075), (sx * 0.445, 0, 0.38), "M_Steel_Dark", bevel=0.014))
    p.append(add_box("LowerDeck", (0.86, 1.90, 0.055), (0, 0, 0.425), "M_Steel_Dark", bevel=0.012))
    p.append(add_box("LowerMattress", (0.82, 1.86, 0.135), (0, 0, 0.52), "M_Fabric", bevel=0.045))
    p.append(add_box("LowerPillow", (0.46, 0.30, 0.10), (-0.10, 0.72, 0.635), "M_Sheet", rot=(0.03, 0.04, 0.08), bevel=0.045))
    p.append(add_box("LowerBlanket", (0.85, 1.16, 0.065), (0.0, -0.30, 0.615), "M_Blanket", rot=(0, 0, 0.02), bevel=0.03))
    p.append(add_box("LowerBlanketFold", (0.84, 0.16, 0.085), (0.0, 0.255, 0.64), "M_Blanket", bevel=0.035))
    p.append(add_box("LowerBlanketDrape", (0.055, 1.05, 0.36), (-0.435, -0.30, 0.45), "M_Blanket", rot=(0, 0.06, 0), bevel=0.02))
    p.append(add_box("LowerBlanketDrapeEnd", (0.80, 0.05, 0.22), (0.0, -0.955, 0.46), "M_Blanket", bevel=0.02)) if False else None
    # upper bunk
    for sx in (-1.0, 1.0):
        p.append(add_box(f"UpperRail{sx}", (0.055, 1.94, 0.075), (sx * 0.445, 0, 0.955), "M_Steel_Dark", bevel=0.014))
    p.append(add_box("UpperDeck", (0.86, 1.90, 0.05), (0, 0, 0.995), "M_Steel_Dark", bevel=0.012))
    p.append(add_box("UpperMattress", (0.82, 1.86, 0.13), (0, 0, 1.085), "M_Fabric", bevel=0.045))
    p.append(add_box("UpperPillow", (0.46, 0.30, 0.10), (0.10, 0.72, 1.195), "M_Sheet", rot=(0.02, -0.03, -0.06), bevel=0.045))
    p.append(add_box("UpperBlanket", (0.85, 1.06, 0.06), (0.0, -0.34, 1.17), "M_Blanket", rot=(0, 0, -0.02), bevel=0.03))
    p.append(add_box("UpperBlanketLump", (0.56, 0.42, 0.11), (0.04, -0.1, 1.215), "M_Blanket", rot=(0.05, 0.06, 0.15), bevel=0.045))
    # guard rail on outer (+X) side
    p.append(add_box("GuardRailTop", (0.04, 1.24, 0.04), (0.445, -0.14, 1.285), "M_Steel_Dark", bevel=0.012))
    for y in (-0.70, -0.14, 0.42):
        p.append(add_box(f"GuardPost{y}", (0.035, 0.035, 0.26), (0.445, y, 1.19), "M_Steel_Dark", bevel=0.008))
    # ladder on +X side near foot end
    for y in (0.14, 0.58):
        p.append(add_box(f"LadderRail{y}", (0.04, 0.04, 1.36), (0.565, y, 0.70), "M_Steel_Light", bevel=0.012))
    for z in (0.26, 0.56, 0.86, 1.16):
        p.append(add_cyl(f"LadderRung{z}", 0.02, 0.44, (0.565, 0.36, z), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=8))
    # under-bed crate + amber inventory tag
    p.append(add_box("UnderCrate", (0.66, 0.86, 0.28), (-0.02, -0.38, 0.18), "M_Olive", bevel=0.03))
    for x in (-0.24, 0.20):
        p.append(add_box(f"UnderCrateBand{x}", (0.045, 0.88, 0.30), (x, -0.38, 0.18), "M_Steel_Dark", bevel=0.012))
    p.append(add_box("UnderCrateLabel", (0.18, 0.02, 0.10), (-0.02, 0.062, 0.20), "M_White", bevel=0.008))
    p.append(add_box("PostTag", (0.07, 0.02, 0.11), (0.475, 0.96, 1.24), "M_Amber", bevel=0.008))
    # bunker wear: moss at the foot, rust streak down the head post, damp grime stains on bedding
    p.append(add_clump("BunkMossFoot", (0.28, -0.96, 0.075), (0.28, 0.14, 0.09), "M_Moss_Dark", seed=191, blobs=4))
    p.append(add_clump("BunkMossTop", (-0.30, 0.82, 1.445), (0.24, 0.20, 0.035), "M_Moss_Dark", seed=195, blobs=3))
    p.append(add_streak("BunkRustPost", (0.475, 1.003, 1.26), 0.36, width=0.04, thick=0.02, mat="M_Rust", seed=192))
    p.append(add_clump("BlanketGrime", (0.06, -0.26, 0.648), (0.34, 0.30, 0.028), "M_Rust_Dark", seed=193, blobs=3))
    p.append(add_clump("UpperGrime", (-0.12, -0.38, 1.20), (0.30, 0.26, 0.028), "M_Moss_Dark", seed=194, blobs=3))
    p.append(add_puddle("BunkPuddle", (-0.20, 0.12, 0.004), 0.28, 0.16, "M_Slime", seed=196))
    join(p, "Bunk_Bed", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# desk_terminal
# ---------------------------------------------------------------------------

def _desk_terminal():
    reset("desk_terminal", meta={
        "category": "facility_kit",
        "description": "Lab desk with CRT terminal: 1.5 x 0.78 x 1.23 m. Drawer pedestal, CRT "
                       "(material 'Screen'), keyboard, papers, mug, desk lamp (E_Warm). Origin floor centre.",
    })
    p = []
    p.append(add_box("DeskTop", (1.5, 0.75, 0.06), (0, 0, 0.76), "M_Steel_Dark", bevel=0.02))
    p.append(add_box("DeskEdgeAmber", (1.36, 0.02, 0.025), (0, 0.378, 0.755), "M_Amber", bevel=0.006))
    # drawer pedestal (left)
    p.append(add_box("Pedestal", (0.42, 0.62, 0.72), (-0.50, -0.03, 0.37), "M_Olive", bevel=0.025))
    for i, z in enumerate((0.20, 0.42, 0.64)):
        p.append(add_box(f"Drawer{i}", (0.36, 0.035, 0.17), (-0.50, 0.285, z), "M_Steel_Dark", bevel=0.018))
        p.append(add_cyl(f"DrawerHandle{i}", 0.016, 0.17, (-0.50, 0.32, z), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=8))
    p.append(add_box("PedestalKick", (0.40, 0.55, 0.05), (-0.50, -0.03, 0.025), "M_Rubber", bevel=0.01))
    # right side legs + modesty panel + cable tray
    for sy in (-0.28, 0.28):
        p.append(add_box(f"Leg{sy}", (0.055, 0.055, 0.73), (0.68, sy, 0.365), "M_Steel_Dark", bevel=0.012))
    p.append(add_box("Modesty", (0.86, 0.03, 0.30), (0.14, -0.33, 0.56), "M_Steel_Dark", bevel=0.014))
    p.append(add_box("RightApron", (0.46, 0.55, 0.06), (0.46, 0.0, 0.70), "M_Steel_Dark", bevel=0.014))
    # CRT monitor
    p.append(add_box("CrtFoot", (0.36, 0.28, 0.035), (-0.14, -0.08, 0.808), "M_Steel_Dark", bevel=0.014))
    p.append(add_box("CrtNeck", (0.18, 0.16, 0.08), (-0.14, -0.08, 0.855), "M_Steel_Dark", bevel=0.02))
    lean = 0.05
    hc = (0.0, -0.08, 1.035)
    p.append(add_box("CrtHousing", (0.58, 0.42, 0.38), (-0.14, hc[1], hc[2]), "M_Steel_Dark", rot=(lean, 0, 0), bevel=0.04))
    p.append(add_box("CrtBezel", (0.50, 0.045, 0.315), (-0.14, -0.08 + 0.207, 1.045), "M_Black", rot=(lean, 0, 0), bevel=0.022))
    p.append(add_box("Screen", (0.40, 0.03, 0.24), (-0.155, -0.08 + 0.232, 1.06), "Screen", rot=(lean, 0, 0), bevel=0.014))
    p.append(add_box("UiBlockA", (0.28, 0.012, 0.024), (-0.20, -0.08 + 0.25, 1.10), "M_Black", rot=(lean, 0, 0), bevel=0.004))
    p.append(add_box("UiBlockB", (0.18, 0.012, 0.024), (-0.25, -0.08 + 0.25, 1.05), "M_Black", rot=(lean, 0, 0), bevel=0.004))
    p.append(add_box("UiBlockC", (0.24, 0.012, 0.022), (-0.22, -0.08 + 0.25, 1.005), "M_Black", rot=(lean, 0, 0), bevel=0.004))
    for i, (x, z) in enumerate(((0.085, 0.935), (0.04, 0.935))):
        p.append(add_cyl(f"CrtKnob{i}", 0.018, 0.025, (-0.14 + x, -0.08 + 0.235, z), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=8))
    p.append(add_sphere("CrtLed", 0.011, (0.10, -0.08 + 0.236, 0.965), "E_Green", subdiv=1))
    for i in range(3):
        p.append(add_box(f"CrtRearVent{i}", (0.36, 0.02, 0.022), (-0.14, hc[1] - 0.215, 0.95 + i * 0.045), "M_Black", bevel=0.005))
    p.append(add_tube("CrtCable", [(-0.24, hc[1] - 0.18, 0.95), (-0.30, -0.32, 0.86), (-0.38, -0.36, 0.80), (-0.42, -0.33, 0.70)],
                      0.022, "M_Rubber", sides=6, samples=4))
    # keyboard + mouse
    p.append(add_box("Keyboard", (0.46, 0.20, 0.035), (0.05, 0.23, 0.80), "M_Rubber", rot=(-0.10, 0, 0), bevel=0.012))
    _keys(p, "Key", 0.05, 0.23, 0.80, 8, 2, 0.05, 0.062, "M_Steel_Light", "M_Amber", alt_idx=(15,), ang=-0.10,
          size=(0.036, 0.022, 0.032))
    p.append(add_sphere("Mouse", 0.042, (0.42, 0.22, 0.802), "M_Steel_Light", scale=(0.72, 1.15, 0.42), subdiv=2))
    # papers + mug
    for i, (x, y, r) in enumerate(((0.30, -0.08, 0.16), (0.33, -0.05, -0.08), (0.26, -0.12, 0.34))):
        p.append(add_box(f"Paper{i}", (0.21, 0.29, 0.006), (x, y, 0.793 + i * 0.007), "M_White", rot=(0, 0, r), bevel=0.002))
    p.append(add_cyl("Mug", 0.042, 0.095, (0.56, 0.12, 0.84), "M_White", segs=12, bevel=0.008))
    p.append(add_torus("MugHandle", 0.03, 0.008, (0.61, 0.12, 0.84), "M_White", rot=(PI * 0.5, 0, 0), arc=PI * 1.2, start=-PI * 0.6,
                       major_segs=10, minor_segs=5))
    # desk lamp
    p.append(add_cyl("LampBase", 0.075, 0.028, (-0.62, -0.20, 0.804), "M_Steel_Dark", segs=14, bevel=0.01))
    p.append(add_tube("LampArmA", [(-0.62, -0.20, 0.82), (-0.62, -0.20, 0.98), (-0.56, -0.15, 1.09)], [0.022, 0.02, 0.018],
                      "M_Steel_Dark", sides=8, samples=3))
    p.append(add_tube("LampArmB", [(-0.56, -0.15, 1.09), (-0.50, -0.07, 1.12), (-0.43, 0.0, 1.07)], [0.018, 0.016, 0.016],
                      "M_Steel_Dark", sides=8, samples=3))
    p.append(add_cyl("LampHead", 0.085, 0.11, (-0.41, 0.02, 1.045), "M_Steel_Dark", rot=(-0.85, 0.0, 0.0), segs=14,
                     radius_top=0.045, bevel=0.012))
    p.append(add_sphere("LampBulb", 0.048, (-0.40, 0.055, 1.02), "E_Warm", subdiv=2)) if False else None
    p.append(add_cyl("LampLens", 0.05, 0.02, (-0.40, 0.055, 1.005), "E_Warm", rot=(-0.85, 0.0, 0.0), segs=12))
    p.append(add_sphere("LampJoint", 0.03, (-0.56, -0.15, 1.09), "M_Steel_Light", subdiv=2))
    # bunker wear: moss over the base, rust drips down the drawers, grime on the CRT, scribbled note
    p.append(add_clump("DeskMossL", (-0.68, 0.30, 0.075), (0.16, 0.14, 0.07), "M_Moss_Dark", seed=201, blobs=4))
    p.append(add_clump("DeskMossR", (0.70, -0.25, 0.07), (0.10, 0.12, 0.06), "M_Moss", seed=205, blobs=2))
    p.append(add_streak("DeskRustA", (-0.62, 0.31, 0.68), 0.28, width=0.05, thick=0.02, mat="M_Rust", seed=202))
    p.append(add_streak("DeskRustB", (-0.32, 0.305, 0.62), 0.22, width=0.04, thick=0.018, mat="M_Rust_Dark", seed=203))
    p.append(add_clump("CrtGrime", (-0.34, 0.13, 1.18), (0.16, 0.05, 0.12), "M_Moss_Dark", seed=206, blobs=2))
    p.append(add_puddle("DeskPuddle", (0.22, 0.38, 0.004), 0.30, 0.14, "M_Slime", seed=207))
    join(p, "Desk_Terminal", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# ceiling_light (origin at ceiling mount plane, hangs down 0.15 m)
# ---------------------------------------------------------------------------

def _ceiling_light():
    reset("ceiling_light", meta={
        "category": "facility_kit",
        "description": "Industrial ceiling fixture 1.4 x 0.36 x 0.15 m. Origin at TOP mount plane "
                       "(Godot y=0 at ceiling, fixture hangs to y=-0.15). Emissive strip uses E_White.",
        "notes": "Tint E_White for emergency lighting; attach OmniLight/SpotLight 0.25 m below fixture centre.",
    })
    p = []
    z_top = 0.0
    p.append(add_box("MountPlate", (1.28, 0.28, 0.025), (0, 0, z_top - 0.0125), "M_Steel_Dark", bevel=0.008))
    p.append(add_box("Housing", (1.36, 0.34, 0.085), (0, 0, -0.062), "M_Steel_Dark", bevel=0.022))
    for s in (-1.0, 1.0):
        p.append(add_box(f"EndCap{s}", (0.075, 0.30, 0.07), (s * 0.635, 0, -0.112), "M_Steel", bevel=0.02))
        p.append(add_box(f"MountStrap{s}", (0.10, 0.38, 0.03), (s * 0.42, 0, -0.02), "M_Steel", bevel=0.008))
        for sy in (-1.0, 1.0):
            p.append(add_cyl(f"MountBolt{s}_{sy}", 0.024, 0.02, (s * 0.42, sy * 0.16, -0.028), "M_Steel_Light",
                             rot=(PI, 0, 0), segs=6))
    p.append(add_box("LampStrip", (1.2, 0.2, 0.03), (0, 0, -0.112), "E_White", bevel=0.008))
    for x in (-0.4, 0.0, 0.4):
        p.append(add_box(f"CageBar{x}", (0.028, 0.30, 0.028), (x, 0, -0.133), "M_Steel_Dark", bevel=0.006))
    p.append(add_box("CageLong", (1.22, 0.02, 0.012), (0, 0, -0.143), "M_Steel_Dark", bevel=0.003))
    for s in (-1.0, 1.0):
        for k in range(3):
            p.append(add_box(f"HeatFin{s}_{k}", (0.50, 0.028, 0.035), (0, 0, 0), "M_Steel_Dark")) if False else None
    # hazard label + conduit stub
    p.append(add_box("Label", (0.16, 0.09, 0.012), (0.5, 0.0, -0.108), "M_Amber", bevel=0.004)) if False else None
    p.append(add_cyl("ConduitStub", 0.026, 0.10, (-0.52, -0.19, -0.045), "M_Rubber", rot=(PI * 0.5, 0, 0), segs=8))
    # old fixture: rust blooming across the housing, moss/grime clumped at one end, cracked end cap
    p.append(add_clump("LightRustA", (-0.56, 0.0, -0.085), (0.14, 0.30, 0.05), "M_Rust", seed=211, blobs=3))
    p.append(add_clump("LightRustB", (0.10, 0.10, -0.095), (0.30, 0.10, 0.035), "M_Rust_Dark", seed=213, blobs=3))
    p.append(add_clump("LightMoss", (0.58, -0.06, -0.09), (0.10, 0.18, 0.05), "M_Moss_Dark", seed=212, blobs=3))
    join(p, "Ceiling_Light", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# wall_pipe_set (origin at wall plane centre, geometry extends +Y out of wall)
# ---------------------------------------------------------------------------

def _wall_pipe_set():
    reset("wall_pipe_set", meta={
        "category": "facility_kit",
        "description": "Modular wall-mounted pipe bundle 1.86 m wide x 0.66 m high, 0.38 m stand-off. "
                       "Origin on the wall plane centre (back at Godot z=0, pipes extend to z=-0.38). "
                       "Thick main, medium, copper and conduit pipes with flanges, valve wheel, gauge.",
        "notes": "Place at wall surface + 0.01 m out; rotate yaw for any wall.",
    })
    p = []
    p.append(add_box("BackRail", (1.82, 0.05, 0.12), (0, 0.025, 0.0), "M_Steel_Dark", bevel=0.014))
    for x in (-0.72, 0.0, 0.72):
        p.append(add_box(f"Bracket{x}", (0.085, 0.26, 0.66), (x, 0.14, 0.0), "M_Steel_Dark", bevel=0.016))
        p.append(add_cyl(f"BracketStrapA{x}", 0.022, 0.20, (x, 0.17, 0.18), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=6))
        p.append(add_cyl(f"BracketStrapB{x}", 0.022, 0.20, (x, 0.21, -0.01), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=6))
        p.append(bolts(f"BracketBolt{x}", [(x - 0.025, 0.275, 0.27), (x + 0.025, 0.275, 0.27), (x - 0.025, 0.275, -0.28),
                                           (x + 0.025, 0.275, -0.28)], "Y", radius=0.018, height=0.018))
    # Pipe A: thick main at z=+0.18, y=0.17
    p.append(add_cyl("PipeA", 0.085, 1.86, (0, 0.17, 0.18), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=14))
    for x in (-0.52, 0.62):
        p.append(add_cyl(f"PipeAFlange{x}", 0.112, 0.055, (x, 0.17, 0.18), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=14, bevel=0.012))
    p.append(add_cyl("PipeATealBand", 0.089, 0.18, (0.24, 0.17, 0.18), "M_Teal_Paint", rot=(0, PI * 0.5, 0), segs=14))
    p.append(add_cyl("PipeARustBand", 0.088, 0.22, (-0.24, 0.17, 0.18), "M_Rust", rot=(0, PI * 0.5, 0), segs=14))
    # Pipe B: medium at z=-0.02, y=0.215
    p.append(add_cyl("PipeB", 0.055, 1.86, (0, 0.215, -0.03), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=12))
    p.append(add_cyl("PipeBAmberBand", 0.059, 0.12, (0.30, 0.215, -0.03), "M_Amber", rot=(0, PI * 0.5, 0), segs=12))
    p.append(add_cyl("PipeBFlange", 0.078, 0.05, (-0.72, 0.215, -0.03), "M_Steel", rot=(0, PI * 0.5, 0), segs=12, bevel=0.01))
    # valve wheel on pipe B
    p.append(add_cyl("ValveStem", 0.022, 0.09, (-0.32, 0.275, -0.03), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=8))
    p.append(add_torus("ValveWheel", 0.085, 0.017, (-0.32, 0.33, -0.03), "M_RedPaint", rot=(PI * 0.5, 0, 0), major_segs=18, minor_segs=6))
    for k in range(3):
        a = k * TAU / 3.0
        p.append(add_box(f"ValveSpoke{k}", (0.02, 0.02, 0.15), (-0.32, 0.33, -0.03), "M_RedPaint", rot=(0, a, 0), bevel=0.005))
    p.append(add_cyl("ValveHub", 0.03, 0.045, (-0.32, 0.33, -0.03), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=8, bevel=0.006))
    # gauge on pipe A
    p.append(add_cyl("GaugeBody", 0.085, 0.05, (0.40, 0.26, 0.18), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.012))
    p.append(add_cyl("GaugeFace", 0.07, 0.028, (0.40, 0.292, 0.18), "M_White", rot=(PI * 0.5, 0, 0), segs=14))
    p.append(add_torus("GaugeBezel", 0.077, 0.013, (0.40, 0.30, 0.18), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=18, minor_segs=5))
    p.append(add_box("GaugeNeedle", (0.012, 0.02, 0.062), (0.415, 0.31, 0.20), "M_RedPaint", rot=(0, 0.7, 0), bevel=0.003))
    # Pipe C: copper line low, y=0.105, z=-0.17
    p.append(add_cyl("PipeC", 0.034, 1.86, (0, 0.105, -0.17), "M_Copper", rot=(0, PI * 0.5, 0), segs=10))
    for x in (-0.4, 0.34):
        p.append(add_cyl(f"PipeCFitting{x}", 0.048, 0.05, (x, 0.105, -0.17), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=10, bevel=0.008))
    # Pipe D: thin rubber conduit high, y=0.215, z=0.30
    p.append(add_cyl("PipeD", 0.026, 1.86, (0, 0.215, 0.30), "M_Rubber", rot=(0, PI * 0.5, 0), segs=8))
    p.append(add_box("PipeDClipA", (0.07, 0.05, 0.09), (-0.5, 0.21, 0.30), "M_Steel_Dark", bevel=0.01))
    p.append(add_box("PipeDClipB", (0.07, 0.05, 0.09), (0.5, 0.21, 0.30), "M_Steel_Dark", bevel=0.01))
    # vertical drop stub off pipe A at x=+0.72
    p.append(add_tube("DropPipe", [(0.72, 0.17, 0.18), (0.80, 0.17, 0.10), (0.84, 0.17, -0.05), (0.84, 0.17, -0.30)],
                      [0.06, 0.058, 0.055, 0.055], "M_Steel", sides=10, samples=3))
    p.append(add_sphere("DropElbow", 0.068, (0.72, 0.17, 0.18), "M_Steel_Dark", subdiv=2))
    p.append(add_cyl("DropFlange", 0.08, 0.045, (0.84, 0.17, -0.26), "M_Steel_Dark", segs=12, bevel=0.01))
    # bunker wear: verdigris on the copper line, moss cushions on the upper pipes, rust below gauge
    p.append(add_cyl("PipeCVerdigris", 0.038, 0.26, (0.05, 0.105, -0.17), "M_Verdigris", rot=(0, PI * 0.5, 0), segs=10))
    p.append(add_cyl("PipeAVerdigris", 0.088, 0.13, (0.46, 0.17, 0.18), "M_Verdigris", rot=(0, PI * 0.5, 0), segs=14))
    p.append(add_clump("PipeMossA", (-0.30, 0.17, 0.27), (0.26, 0.14, 0.05), "M_Moss_Dark", seed=221, blobs=4))
    p.append(add_clump("PipeMossB", (0.64, 0.215, 0.33), (0.22, 0.10, 0.055), "M_Moss_Dark", seed=222, blobs=3))
    p.append(add_clump("PipeMossC", (-0.72, 0.16, 0.27), (0.16, 0.12, 0.05), "M_Moss", seed=225, blobs=2))
    p.append(add_clump("GaugeRust", (0.40, 0.225, 0.055), (0.10, 0.06, 0.10), "M_Rust", seed=223, blobs=3))
    p.append(add_clump("BracketGrime", (-0.72, 0.255, -0.17), (0.10, 0.045, 0.24), "M_Rust_Dark", seed=224, blobs=3))
    p.append(add_streak("DropRust", (0.84, 0.17, 0.05), 0.26, width=0.07, thick=0.03, mat="M_Rust", seed=226))
    join(p, "Wall_Pipe_Set", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# pipe_elbow (origin at corner floor point; legs extend +X and -Y Blender = +Z Godot)
# ---------------------------------------------------------------------------

def _pipe_elbow():
    reset("pipe_elbow", meta={
        "category": "facility_kit",
        "description": "Floor-laid heavy pipe elbow, 0.86 m legs (extends Godot +X and +Z from origin), "
                       "pipe radius 0.105 m at 0.17 m centre height, flanges, teal/rust bands, valve "
                       "wheel, floor saddles. Origin at corner floor point.",
        "notes": "Hugs a room corner; rotate 90 deg steps for other corners.",
    })
    p = []
    cz = 0.17
    pts = [(0.79, 0, cz), (0.58, 0, cz), (0.34, 0, cz), (0.16, -0.05, cz), (0.06, -0.14, cz),
           (0.0, -0.32, cz), (0.0, -0.56, cz), (0.0, -0.79, cz)]
    p.append(add_tube("Pipe", pts, 0.105, "M_Steel", sides=14, samples=3))
    p.append(add_tube("PipeRustBand", [(0.0, -0.47, cz), (0.0, -0.36, cz), (0.0, -0.26, cz)], 0.111, "M_Rust",
                      sides=14, samples=3, caps=False))
    p.append(add_tube("PipeTealBand", [(0.45, 0, cz), (0.56, 0, cz), (0.67, 0, cz)], 0.111, "M_Teal_Paint",
                      sides=14, samples=3, caps=False))
    # end flanges + bolts
    p.append(add_cyl("FlangeX", 0.145, 0.055, (0.76, 0, cz), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=16, bevel=0.012))
    p.append(add_cyl("FlangeY", 0.145, 0.055, (0, -0.76, cz), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=16, bevel=0.012))
    for k in range(6):
        a = k * TAU / 6.0
        p.append(add_cyl(f"FlangeBoltX{k}", 0.02, 0.03, (0.795, math.cos(a) * 0.118, cz + math.sin(a) * 0.118), "M_Steel_Light",
                         rot=(0, PI * 0.5, 0), segs=6))
        p.append(add_cyl(f"FlangeBoltY{k}", 0.02, 0.03, (math.cos(a) * 0.118, -0.795, cz + math.sin(a) * 0.118), "M_Steel_Light",
                         rot=(PI * 0.5, 0, 0), segs=6))
    for k in range(4):
        a = k * TAU / 4.0 + 0.4
        p.append(add_cyl(f"MidFlangeX{k}", 0.022, 0.03, (0.56, math.cos(a) * 0.125, cz + math.sin(a) * 0.125), "M_Steel_Dark",
                         rot=(0, PI * 0.5, 0), segs=6)) if False else None
    # mid flange rings
    p.append(add_cyl("MidFlangeX", 0.135, 0.05, (0.50, 0, cz), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=16, bevel=0.01))
    p.append(add_cyl("MidFlangeY", 0.135, 0.05, (0, -0.52, cz), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=16, bevel=0.01))
    # saddles
    for name, (x, y) in (("SaddleX", (0.46, 0.0)), ("SaddleY", (0.0, -0.48))):
        p.append(add_box(name, (0.30, 0.24, 0.065), (x, y, 0.0325), "M_Concrete_Dark", bevel=0.016))
        if name == "SaddleX":
            p.append(add_cyl("SaddleStrapX", 0.118, 0.05, (x, y, cz), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=16))
        else:
            p.append(add_cyl("SaddleStrapY", 0.118, 0.05, (x, y, cz), "M_Steel_Dark", rot=(0, PI * 0.5, 0), segs=16))
    # valve on top of X leg
    p.append(add_cyl("ValveStem", 0.03, 0.12, (0.27, 0.0, cz + 0.15), "M_Steel_Light", segs=8))
    p.append(add_torus("ValveWheel", 0.10, 0.02, (0.27, 0.0, cz + 0.22), "M_RedPaint", major_segs=18, minor_segs=6))
    for k in range(3):
        a = k * TAU / 3.0
        p.append(add_box(f"ValveSpoke{k}", (0.022, 0.17, 0.022), (0.27, 0.0, cz + 0.22), "M_RedPaint", rot=(0, 0, a), bevel=0.006))
    p.append(add_cyl("ValveHub", 0.036, 0.05, (0.27, 0.0, cz + 0.23), "M_Steel_Dark", segs=10, bevel=0.008))
    p.append(add_cyl("ValveCollar", 0.07, 0.055, (0.27, 0.0, cz + 0.10), "M_Steel_Dark", segs=12, bevel=0.01))
    # small bleed valve on Y leg
    p.append(add_cyl("BleedStem", 0.022, 0.09, (0.0, -0.34, cz + 0.125), "M_Steel_Light", segs=8))
    p.append(add_torus("BleedWheel", 0.055, 0.014, (0.0, -0.34, cz + 0.175), "M_Amber", major_segs=14, minor_segs=5))
    p.append(add_sphere("BleedHub", 0.028, (0.0, -0.34, cz + 0.18), "M_Steel_Dark", subdiv=1))
    # bunker wear: moss cushions on the pipe tops, rust blisters, leaked slime puddle
    p.append(add_clump("ElbowMossA", (0.46, 0.0, 0.30), (0.30, 0.18, 0.06), "M_Moss_Dark", seed=231, blobs=4))
    p.append(add_clump("ElbowMossB", (0.0, -0.62, 0.30), (0.16, 0.26, 0.06), "M_Moss", seed=232, blobs=3))
    p.append(add_clump("ElbowMossC", (0.06, -0.14, 0.29), (0.20, 0.16, 0.06), "M_Moss_Dark", seed=233, blobs=3))
    p.append(add_clump("ElbowRustA", (0.66, 0.06, 0.22), (0.10, 0.07, 0.18), "M_Rust", seed=235, blobs=3))
    p.append(add_clump("ElbowRustB", (0.06, -0.70, 0.21), (0.10, 0.16, 0.12), "M_Rust_Dark", seed=236, blobs=3))
    p.append(add_puddle("ElbowPuddle", (0.36, -0.30, 0.004), 0.26, 0.16, "M_Slime", seed=234))
    join(p, "Pipe_Elbow", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# vent_grate (origin centre, flat in XY plane, slats across X)
# ---------------------------------------------------------------------------

def _vent_grate():
    reset("vent_grate", meta={
        "category": "facility_kit",
        "description": "Vent grille 0.72 x 0.72 x 0.075 m, flat in the XY plane (top at Godot y=+0.035, "
                       "back cavity at y=-0.04). Origin at plate centre. Louvred slats, frame, bolts.",
        "notes": "For floor place at y=0.04; rotate 90 deg about X to mount on walls (front faces out).",
    })
    p = []
    p.append(add_box("Cavity", (0.66, 0.66, 0.03), (0, 0, -0.022), "M_Black", bevel=0.006))
    for s in (-1.0, 1.0):
        p.append(add_box(f"FrameY{s}", (0.74, 0.07, 0.065), (0, s * 0.335, 0.0), "M_Steel_Dark", bevel=0.016))
        p.append(add_box(f"FrameX{s}", (0.07, 0.60, 0.065), (s * 0.335, 0, 0.0), "M_Steel_Dark", bevel=0.016))
        for sy in (-1.0, 1.0):
            p.append(add_cyl(f"Bolt{s}_{sy}", 0.026, 0.022, (s * 0.335, sy * 0.335, 0.04), "M_Steel_Light", segs=6, bevel=0.004))
    for i in range(9):
        y = -0.27 + i * 0.0675
        p.append(add_box(f"Slat{i}", (0.60, 0.06, 0.018), (0, y, 0.008), "M_Steel", rot=(0.55, 0, 0), bevel=0.006))
    p.append(add_box("CrossBar", (0.05, 0.62, 0.03), (0, 0, 0.022), "M_Steel_Dark", bevel=0.008))
    # bunker growth: moss creeping in through the grille edges, rust eating one corner
    p.append(add_clump("GrateMossA", (-0.30, 0.335, 0.035), (0.15, 0.20, 0.045), "M_Moss_Dark", seed=241, blobs=4))
    p.append(add_clump("GrateMossB", (0.18, -0.34, 0.035), (0.22, 0.10, 0.04), "M_Moss", seed=242, blobs=3))
    p.append(add_clump("GrateRustA", (0.30, 0.08, 0.035), (0.08, 0.26, 0.035), "M_Rust", seed=243, blobs=3))
    p.append(add_clump("GrateMossC", (0.24, 0.16, 0.04), (0.10, 0.14, 0.045), "M_Moss_Dark", seed=244, blobs=2))
    join(p, "Vent_Grate", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


# ---------------------------------------------------------------------------
# tripwire_emitter
# ---------------------------------------------------------------------------

def _tripwire_emitter():
    reset("tripwire_emitter", meta={
        "category": "facility_kit",
        "description": "Laser tripwire emitter post ~1.24 m: weighted base with amber band, cable-wrapped "
                       "post, gimbal head with barrel + red lens (LaserLens) facing Godot -Z at "
                       "local (0, 1.02, -0.27). Origin floor centre.",
        "notes": "Beam start approx local (0, 1.02, -0.27) Godot; aim barrel at partner post.",
    })
    p = []
    p.append(add_box("Base", (0.40, 0.40, 0.07), (0, 0, 0.035), "M_Steel_Dark", bevel=0.022))
    for s in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            p.append(add_box(f"FootPad{s}_{sy}", (0.10, 0.10, 0.02), (s * 0.16, sy * 0.16, 0.01), "M_Rubber", bevel=0.006))
            p.append(add_cyl(f"FootBolt{s}_{sy}", 0.022, 0.02, (s * 0.13, sy * 0.13, 0.076), "M_Steel_Light", segs=6))
    p.append(add_cyl("BaseCollar", 0.165, 0.07, (0, 0, 0.105), "M_Steel", segs=16, bevel=0.014))
    p.append(add_cyl("BaseAmberBand", 0.17, 0.032, (0, 0, 0.105), "M_Amber", segs=16))
    p.append(add_cyl("Post", 0.045, 0.84, (0, 0, 0.55), "M_Steel_Dark", segs=12, radius_top=0.038))
    p.append(add_cyl("PostGrip", 0.052, 0.16, (0, 0, 0.48), "M_Rubber", segs=12, bevel=0.01))
    for z in (0.26, 0.68, 0.86):
        p.append(add_cyl(f"PostCollar{z}", 0.058, 0.04, (0, 0, z), "M_Steel_Light", segs=12, bevel=0.008))
    # coiled cable around post
    coil = []
    for i in range(17):
        t = i / 16.0
        a = t * TAU * 2.0
        coil.append((math.cos(a) * 0.068, math.sin(a) * 0.068, 0.32 + t * 0.24))
    p.append(add_tube("CableCoil", coil, 0.015, "M_Rubber", sides=6, samples=2))
    # gimbal + head
    p.append(add_sphere("GimbalBall", 0.075, (0, 0, 0.94), "M_Steel_Dark", subdiv=2))
    for s in (-1.0, 1.0):
        p.append(add_box(f"YokeArm{s}", (0.035, 0.10, 0.20), (s * 0.12, 0.02, 1.0), "M_Steel_Dark", bevel=0.012))
    p.append(add_sphere("YokeCross", 0.04, (0, 0.02, 1.02), "M_Steel_Light", subdiv=1)) if False else None
    p.append(add_box("Head", (0.21, 0.30, 0.155), (0, 0.03, 1.025), "M_Steel_Dark", bevel=0.032))
    p.append(add_cyl("Barrel", 0.065, 0.14, (0, 0.165, 1.025), "M_Steel_Light", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.012))
    p.append(add_cyl("Muzzle", 0.078, 0.05, (0, 0.245, 1.025), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), segs=14, bevel=0.01))
    p.append(add_cyl("Lens", 0.056, 0.028, (0, 0.275, 1.025), "LaserLens", rot=(PI * 0.5, 0, 0), segs=14))
    p.append(add_sphere("LensCore", 0.03, (0, 0.288, 1.025), "LaserLens", subdiv=2))
    # head armor, warning strip, side sensor pods, antenna
    p.append(add_box("HeadTopPlate", (0.19, 0.24, 0.03), (0, 0.02, 1.112), "M_Steel", bevel=0.01))
    p.append(add_box("HeadAmberStrip", (0.13, 0.025, 0.03), (0, 0.19, 1.108), "M_Amber", bevel=0.008))
    for s in (-1.0, 1.0):
        p.append(add_cyl(f"SidePod{s}", 0.038, 0.055, (s * 0.128, 0.03, 1.04), "M_Steel_Light", rot=(0, PI * 0.5, 0), segs=10, bevel=0.008))
        p.append(add_sphere(f"SideLed{s}", 0.014, (s * 0.158, 0.03, 1.055), "E_Amber", subdiv=1))
    for i in range(3):
        p.append(add_box(f"RearFin{i}", (0.012, 0.035, 0.12), (-0.05 + i * 0.05, -0.125, 1.035), "M_Steel", bevel=0.003))
    p.append(add_cyl("Antenna", 0.011, 0.18, (-0.08, -0.07, 1.19), "M_Steel_Light", segs=6))
    p.append(add_sphere("AntennaTip", 0.02, (-0.08, -0.07, 1.285), "E_Red", subdiv=1))
    p.append(add_tube("HeadCable", [(0.09, -0.11, 0.97), (0.12, -0.16, 0.88), (0.08, -0.1, 0.76), (0.05, -0.03, 0.66)],
                      0.016, "M_Rubber", sides=6, samples=3))
    # abandoned tripwire post: moss at the base, rust streaks on post and gimbal head, mud
    p.append(add_clump("EmitMossA", (-0.15, 0.10, 0.095), (0.18, 0.16, 0.07), "M_Moss_Dark", seed=251, blobs=4))
    p.append(add_clump("EmitMossB", (0.14, -0.10, 0.095), (0.12, 0.14, 0.06), "M_Moss", seed=254, blobs=3))
    p.append(add_streak("PostRust", (0.022, 0.044, 0.86), 0.32, width=0.035, thick=0.02, mat="M_Rust", seed=252))
    p.append(add_streak("PostRustB", (-0.02, -0.04, 0.62), 0.24, width=0.03, thick=0.018, mat="M_Rust_Dark", seed=255))
    p.append(add_clump("HeadRust", (0.045, 0.06, 1.13), (0.15, 0.20, 0.03), "M_Rust", seed=253, blobs=3))
    p.append(add_puddle("EmitPuddle", (-0.06, 0.18, 0.004), 0.20, 0.12, "M_Slime", seed=256))
    join(p, "Tripwire_Emitter", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def build_part1():
    return {
        "terminal_hub": _terminal_hub(),
        "terminal_vending": _terminal_vending(),
        "console_coop": _console_coop(),
        "supply_cache": _supply_cache(),
        "elevator_arch": _elevator_arch(),
        "blast_door": _blast_door(),
        "blast_door_frame": _blast_door_frame(),
        "override_panel": _override_panel(),
        "crate_lab_a": _crate_lab_a(),
        "crate_lab_b": _crate_lab_b(),
        "crate_lab_c": _crate_lab_c(),
        "barrel_hazard": _barrel_hazard(),
    }


def build():
    stats = {}
    stats.update(build_part1())
    stats.update({
        "lab_tank": _lab_tank(),
        "server_rack": _server_rack(),
        "locker_bank": _locker_bank(),
        "bunk_bed": _bunk_bed(),
        "desk_terminal": _desk_terminal(),
        "ceiling_light": _ceiling_light(),
        "wall_pipe_set": _wall_pipe_set(),
        "pipe_elbow": _pipe_elbow(),
        "vent_grate": _vent_grate(),
        "tripwire_emitter": _tripwire_emitter(),
    })
    return stats
