"""Large hero-room set-piece landmarks (decorative silhouettes for 14-18 m double-height rooms).

  hero_reactor_turbine.glb      dead rusted reactor vessel with a huge broken turbine wheel, catwalk
                                ring, coolant pipes, ladder, moss/rust/puddles (~4.4 x 3.6 x 5.4 m)
  hero_culture_tank_broken.glb  giant cracked culture tank: murky lower glass, jagged upper shards,
                                skeletal specimen ribs, hanging roots/cables, broken overhead gantry ring,
                                valve + dead control pedestal, algae (~3.5 x 3.5 x 4.9 m)

Both: Blender +Y front (Godot -Z), origin at floor centre. Suggested as non-colliding decoration in
unlit parts of hero rooms (collision remains the existing runtime blockers / hero prop kit).
"""
import math

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_prism, add_puddle, add_raw,
                     add_sphere, add_streak, add_torus, add_tube, bake_group, finish_asset, join, reset)
from assets_facility import _hazard, _keys


def _hero_reactor_turbine():
    reset("hero_reactor_turbine", meta={
        "category": "hero_room",
        "description": "Dead rusted reactor/turbine hall landmark: octagonal concrete plinth, 3.2 m dia "
                       "reactor vessel with institutional paint + rust, catwalk ring with railing, huge "
                       "front turbine wheel with missing blades, coolant pipes, ladder, stack, dim red "
                       "beacon (E_Red), moss/rust/puddles. ~4.4 x 3.6 x 5.45 m. Origin floor centre, front -Z.",
        "notes": "Non-colliding hero-room silhouette; add runtime blockers for the base. Pulse E_Red beacon.",
    })
    p = []
    # --- plinth (octagonal concrete + stepped steel collar) ---
    p.append(add_cyl("Plinth", 2.35, 0.50, (0, 0, 0.25), "M_Concrete_Dark", segs=8, bevel=0.06))
    p.append(add_cyl("PlinthStep", 1.95, 0.28, (0, 0, 0.62), "M_Steel_Dark", segs=20, bevel=0.04))
    p.append(add_cyl("PlinthRing", 2.02, 0.10, (0, 0, 0.52), "M_Steel", segs=20, bevel=0.02))
    _hazard(p, "PlinthHazardF", -0.9, 0.9, 2.13, 0.26, n=10, w=0.11, h=0.30, tilt=0.62, thick=0.03)
    p.append(add_box("PlinthHazardBack", (1.94, 0.03, 0.34), (0, 2.10, 0.26), "M_Black", bevel=0.01))
    p.append(add_box("PlinthPlate", (0.62, 0.04, 0.28), (-1.15, 1.84, 0.27), "M_White", rot=(0.0, 0.785, 0.0), bevel=0.014))
    p.append(add_box("PlinthPlateBar", (0.42, 0.02, 0.05), (-1.15, 1.86, 0.30), "M_Black", rot=(0.0, 0.785, 0.0), bevel=0.008)) if False else None
    p.append(bolts_ring("CollarBolts", 1.78, 0.70, 12, bolt_radius=0.045, height=0.04, mat="M_Steel_Light"))

    # --- reactor vessel (main cylinder + ribs + painted band + plating) ---
    p.append(add_cyl("Vessel", 1.55, 2.30, (0, -0.05, 1.90), "M_Steel_Dark", segs=24))
    for z in (0.92, 1.50, 2.28, 2.96):
        p.append(add_torus(f"VesselRib{z}", 1.585, 0.095, (0, -0.05, z), "M_Steel", major_segs=28, minor_segs=8))
    p.append(add_cyl("VesselPaintBand", 1.568, 0.46, (0, -0.05, 1.26), "M_Teal_Paint", segs=24, cap=False))
    p.append(add_cyl("VesselPaintUpper", 1.568, 0.24, (0, -0.05, 2.62), "M_Olive", segs=24, cap=False))
    for k in range(12):
        a = TAU * k / 12.0 + 0.13
        if abs(math.cos(a)) > 0.93 and math.sin(a) > -0.2:
            continue  # keep the front clear for the turbine
        p.append(add_box(f"VesselPlate{k}", (0.22, 0.10, 2.02), (math.cos(a) * 1.56, -0.05 + math.sin(a) * 1.56, 1.9),
                         "M_Steel_Dark", rot=(0.0, 0.0, a + PI * 0.5), bevel=0.03))
    # vessel domed cap + upper drum + stack
    p.append(add_cyl("VesselShoulder", 1.60, 0.16, (0, -0.05, 3.10), "M_Steel_Dark", segs=24, radius_top=1.26))
    p.append(add_cyl("VesselNeck", 0.95, 0.36, (0, -0.05, 3.34), "M_Steel_Dark", segs=20, bevel=0.04))
    p.append(add_cyl("VesselDrum", 0.80, 1.15, (0, -0.05, 4.05), "M_Steel_Dark", segs=20, bevel=0.04))
    p.append(add_cyl("VesselDrumBand", 0.83, 0.22, (0, -0.05, 4.22), "M_Teal_Paint", segs=20))
    p.append(add_cyl("VesselDrumRib", 0.86, 0.10, (0, -0.05, 3.72), "M_Steel", segs=20, bevel=0.02))
    p.append(add_cyl("VesselCap", 0.96, 0.20, (0, -0.05, 4.70), "M_Steel_Dark", segs=20, bevel=0.04))
    p.append(add_cyl("ExhaustStack", 0.34, 0.60, (0.36, -0.22, 4.98), "M_Steel_Dark", segs=14, bevel=0.03))
    p.append(add_cyl("ExhaustFlange", 0.42, 0.08, (0.36, -0.22, 5.24), "M_Steel", segs=14, bevel=0.02))
    p.append(add_cyl("ExhaustDark", 0.30, 0.06, (0.36, -0.22, 5.29), "M_Black", segs=14))
    p.append(add_cyl("BeaconStem", 0.07, 0.28, (-0.42, -0.12, 4.92), "M_Steel_Dark", segs=10))
    p.append(add_sphere("BeaconDome", 0.13, (-0.42, -0.12, 5.12), "E_Red", scale=(1.0, 1.0, 0.92), subdiv=2))
    p.append(add_torus("BeaconCageA", 0.14, 0.018, (-0.42, -0.12, 5.11), "M_Steel_Dark", major_segs=16, minor_segs=5))
    p.append(add_torus("BeaconCageB", 0.14, 0.018, (-0.42, -0.12, 5.11), "M_Steel_Dark", rot=(PI * 0.5, 0, 0), major_segs=16, minor_segs=5))
    # service hatches on vessel
    for k, (ang, z) in enumerate(((0.55, 1.72), (1.05, 2.42), (2.25, 1.62))):
        r = 1.60
        p.append(add_box(f"Hatch{k}", (0.42, 0.08, 0.56), (math.cos(ang) * r, -0.05 + math.sin(ang) * r, z), "M_Steel" if k % 2 else "M_Olive",
                         rot=(0.0, 0.0, ang + PI * 0.5), bevel=0.03))
        p.append(add_torus(f"HatchWheel{k}", 0.11, 0.022, (math.cos(ang) * (r + 0.06), -0.05 + math.sin(ang) * (r + 0.06), z), "M_Rust",
                           rot=(PI * 0.5, 0.0, ang + PI * 0.5), major_segs=14, minor_segs=5))

    # --- front turbine wheel (huge rusted fan in a shroud, two blades missing) ---
    wheel_c = (0.0, 1.72, 2.08)
    p.append(add_cyl("TurbineHub", 0.58, 0.55, wheel_c, "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), segs=18, bevel=0.05))
    p.append(add_cyl("TurbineHubCap", 0.34, 0.16, (0.0, 2.06, 2.08), "M_Rust", rot=(PI * 0.5, 0.0, 0.0), segs=14, bevel=0.03))
    p.append(add_cyl("TurbineHubBoss", 0.15, 0.12, (0.0, 2.15, 2.08), "M_Steel_Light", rot=(PI * 0.5, 0.0, 0.0), segs=12, bevel=0.02))
    p.append(add_torus("TurbineShroud", 1.20, 0.15, (0.0, 1.70, 2.08), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.0), major_segs=28, minor_segs=8))
    p.append(add_torus("TurbineShroudRust", 1.20, 0.165, (0.0, 1.74, 2.08), "M_Rust", rot=(PI * 0.5, 0.0, 0.0), arc=1.9, start=2.5, major_segs=14, minor_segs=8))
    missing = {3, 9}
    for k in range(12):
        if k in missing:
            continue
        a = TAU * k / 12.0 + 0.08
        # blade: long radial slab in XZ plane, pitched around its radial axis
        blade = add_box(f"TurbineBlade{k}", (0.30, 0.07, 0.72), (0.0, 0.0, 0.82), "M_Rust" if k % 3 else "M_Steel", bevel=0.025)
        bake_group([blade], rot=(0.0, 0.0, 0.42))
        # position: radial from hub; spin around Y axis by angle a (rot about Y maps +Z toward +X)
        blade.data.transform(_xform_rot_y((0.0, 1.74, 2.08), a))
        # rotate local (x, y, z) about Y by a: x' = x cos a + z sin a ; z' = -x sin a + z cos a
        p.append(blade)
    for k in (3, 9):
        a = TAU * k / 12.0 + 0.08
        # broken stub of the missing blade
        stub = add_box(f"TurbineStub{k}", (0.30, 0.075, 0.22), (0.0, 0.0, 0.72), "M_Rust_Dark", bevel=0.02)
        stub.data.transform(_xform_rot_y((0.0, 1.74, 2.08), a))
        p.append(stub)
    p.append(add_box("TurbineLink", (0.9, 0.42, 0.42), (0.0, 1.36, 2.08), "M_Steel_Dark", bevel=0.06))

    # --- catwalk ring + railing around the vessel ---
    p.append(add_cyl("CatwalkDeck", 2.10, 0.09, (0.0, 0.0, 1.02), "M_Steel_Dark", segs=28, bevel=0.02))
    p.append(add_torus("CatwalkFascia", 2.10, 0.07, (0.0, 0.0, 0.98), "M_Steel", major_segs=28, minor_segs=6))
    for k in range(12):
        a = TAU * k / 12.0 + 0.26
        if abs(math.sin(a) - 1.0) < 0.45 and abs(math.cos(a)) < 0.5:
            continue  # gap where the turbine sticks out
        p.append(add_box(f"RailPost{k}", (0.06, 0.06, 0.98), (math.cos(a) * 2.06, math.sin(a) * 2.06, 1.53), "M_Steel_Light", bevel=0.012))
    rail_arcs = [(0.76, 2.1), (3.25, 3.7), (0.0, 0.0)]
    for i, (start, arc) in enumerate(((0.72, 2.05), (3.18, 3.72))):
        p.append(add_torus(f"RailTop{i}", 2.06, 0.04, (0.0, 0.0, 2.0), "M_Steel_Light", arc=arc, start=start, major_segs=20, minor_segs=6))
        p.append(add_torus(f"RailMid{i}", 2.06, 0.03, (0.0, 0.0, 1.52), "M_Steel", arc=arc, start=start, major_segs=20, minor_segs=6))
    # catwalk support brackets
    for k in range(6):
        a = TAU * k / 6.0 + 0.5
        p.append(add_tube(f"CatwalkBrace{k}", [(math.cos(a) * 2.05, math.sin(a) * 2.05, 0.95),
                                               (math.cos(a) * 1.85, math.sin(a) * 1.85, 0.68),
                                               (math.cos(a) * 1.60, math.sin(a) * 1.60, 0.74)], 0.045, "M_Steel_Dark", sides=6, samples=2))

    # --- coolant pipes (big, arcing from vessel shoulder down to plinth) ---
    p.append(add_tube("CoolantPipeL", [(-1.25, 0.35, 3.05), (-1.95, 0.38, 3.45), (-2.38, 0.32, 2.75),
                                       (-2.36, 0.32, 1.35), (-2.30, 0.34, 0.62)], [0.19, 0.19, 0.18, 0.18, 0.18], "M_Steel_Dark", sides=12, samples=4))
    p.append(add_tube("CoolantPipeR", [(1.25, 0.25, 3.05), (2.02, 0.30, 3.35), (2.42, 0.24, 2.70),
                                       (2.42, 0.24, 1.45), (2.36, 0.26, 0.62)], [0.20, 0.20, 0.19, 0.19, 0.19], "M_Steel_Dark", sides=12, samples=4))
    for s, x in ((-1.0, -2.37), (1.0, 2.42)):
        for z in (2.35, 1.45):
            p.append(add_torus(f"PipeFlange{s}_{z}", 0.20, 0.05, (x, 0.0 + (0.33 if s < 0 else 0.24), z), "M_Rust",
                               rot=(PI * 0.5, 0.0, 0.0), major_segs=16, minor_segs=6))
    p.append(add_tube("CoolantBandL", [(-2.38, 0.32, 2.02), (-2.38, 0.32, 2.18), (-2.38, 0.32, 2.36)], 0.196, "M_Teal_Paint", sides=12, samples=2, caps=False))
    p.append(add_tube("CoolantBandR", [(2.42, 0.24, 1.90), (2.42, 0.24, 2.08), (2.42, 0.24, 2.26)], 0.206, "M_Rust", sides=12, samples=2, caps=False))
    p.append(add_tube("CoolantPipeTop", [(0.45, -0.50, 3.15), (0.75, -1.0, 3.72), (0.35, -1.35, 3.95), (-0.35, -1.35, 3.95),
                                         (-0.72, -1.0, 3.70), (-0.85, -0.45, 3.15)], 0.12, "M_Steel", sides=10, samples=4))

    # --- ladder on the right side ---
    for x in (1.78, 2.06):
        p.append(add_box(f"LadderRail{x}", (0.06, 0.06, 4.2), (x, 0.42, 2.5), "M_Steel_Light", rot=(0.0, 0.06, 0.0), bevel=0.012))
    for i in range(11):
        p.append(add_cyl(f"LadderRung{i}", 0.032, 0.30, (1.905 - 0.02 * (i - 5) * 0.0 + i * 0.0, 0.42, 0.62 + i * 0.36), "M_Steel_Light",
                         rot=(0.0, PI * 0.5, 0.0), segs=8))
    p.append(add_box("LadderTopBracket", (0.5, 0.08, 0.08), (1.92, 0.42, 4.62), "M_Steel_Dark", bevel=0.016))

    # --- big fresh-water/drain pipes at the base + valve wheel ---
    p.append(add_cyl("DrainPipe", 0.16, 1.9, (-0.95, 1.95, 0.34), "M_Copper", rot=(PI * 0.5, 0.0, 0.0), segs=12, bevel=0.02))
    p.append(add_torus("DrainFlange", 0.20, 0.05, (-0.95, 2.75, 0.34), "M_Verdigris", rot=(PI * 0.5, 0.0, 0.0), major_segs=16, minor_segs=6))
    p.append(add_torus("DrainValveWheel", 0.26, 0.045, (-0.95, 2.55, 0.68), "M_RedPaint", rot=(0.55, 0.0, 0.0), major_segs=18, minor_segs=6))
    p.append(add_cyl("DrainValveStem", 0.05, 0.36, (-0.95, 2.42, 0.52), "M_Steel_Light", rot=(0.55, 0.0, 0.0), segs=8))

    # --- bunker weathering: rust streaks down vessel/turbine, moss at base and catwalk, puddles -----
    p.append(add_streak("VesselRustA", (-0.62, 1.53, 2.95), 1.35, width=0.20, thick=0.07, mat="M_Rust", seed=501))
    p.append(add_streak("VesselRustB", (0.95, 1.22, 2.90), 1.10, width=0.16, thick=0.07, mat="M_Rust_Dark", seed=502))
    p.append(add_streak("VesselRustC", (-1.30, 0.80, 2.85), 0.85, width=0.15, thick=0.07, mat="M_Rust", seed=503))
    p.append(add_streak("DrumRust", (0.34, 0.78, 4.55), 0.90, width=0.13, thick=0.05, mat="M_Rust", seed=504))
    p.append(add_streak("PlinthRustA", (-0.30, 2.16, 0.44), 0.30, width=0.16, thick=0.06, mat="M_Rust_Dark", seed=505))
    p.append(add_clump("BaseMossA", (-1.85, 1.35, 0.52), (0.62, 0.46, 0.26), "M_Moss_Dark", seed=506, blobs=5))
    p.append(add_clump("BaseMossB", (1.75, 1.15, 0.52), (0.55, 0.50, 0.24), "M_Moss", seed=507, blobs=5))
    p.append(add_clump("BaseMossC", (0.95, -1.85, 0.52), (0.60, 0.40, 0.22), "M_Moss_Dark", seed=508, blobs=4))
    p.append(add_clump("CatwalkMossA", (-1.80, 0.95, 1.09), (0.40, 0.46, 0.10), "M_Moss_Dark", seed=509, blobs=4))
    p.append(add_clump("CatwalkMossB", (1.55, -1.25, 1.09), (0.42, 0.36, 0.10), "M_Moss", seed=510, blobs=3))
    p.append(add_clump("TurbineMoss", (-0.92, 1.80, 2.86), (0.30, 0.22, 0.10), "M_Moss_Dark", seed=511, blobs=3))
    p.append(add_clump("ShoulderLichen", (0.55, 0.35, 3.20), (0.34, 0.30, 0.08), "M_Lichen", seed=512, blobs=3))
    p.append(add_puddle("ReactorPuddleA", (0.6, 2.9, 0.01), 1.35, 0.45, "M_Puddle", seed=513))
    p.append(add_puddle("ReactorSlime", (-1.2, 2.75, 0.011), 0.85, 0.34, "M_Slime", seed=514))
    p.append(add_box("HazardPatch", (0.48, 0.04, 0.42), (0.95, 1.51, 1.62), "M_Amber", rot=(0.0, 0.62, 0.0), bevel=0.04)) if False else None
    join(p, "Hero_Reactor_Turbine", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def bolts_ring(name, ring_radius, ring_z, count, bolt_radius=0.04, height=0.03, mat="M_Steel_Light"):
    parts = []
    for k in range(count):
        a = TAU * k / count
        parts.append(add_cyl(f"{name}_{k}", bolt_radius, height, (math.cos(a) * ring_radius, math.sin(a) * ring_radius, ring_z), mat,
                             segs=6, radius_top=bolt_radius * 0.72))
    return join(parts, name)


def _xform_rot_y(center, ang):
    """4x4 matrix rotating about the Y axis through `center` (Blender coords)."""
    from mathutils import Matrix, Vector
    c = Vector(center)
    return Matrix.Translation(c) @ Matrix.Rotation(ang, 4, "Y") @ Matrix.Translation(-c)


def _hero_culture_tank_broken():
    reset("hero_culture_tank_broken", meta={
        "category": "hero_room",
        "description": "Giant broken culture tank landmark: octagonal concrete/steel plinth with algae, "
                       "murky lower glass cylinder (M_Glass + TankFluid) with jagged broken shards, grotesque "
                       "skeletal specimen ribs emerging from the fluid, hanging roots/cables from a broken "
                       "overhead gantry ring, rusted support columns, dead control pedestal + valve wheel, "
                       "moss/vines/puddles, a few dim E_Bio_Green residue specks. ~3.5 x 3.5 x 4.95 m. "
                       "Origin floor centre, front -Z.",
        "notes": "Non-colliding hero-room silhouette. Tint/pulse E_Bio_Green + Specimen for eerie residue.",
    })
    p = []
    # --- plinth + spill ---
    p.append(add_cyl("Plinth", 1.85, 0.44, (0, 0, 0.22), "M_Concrete_Dark", segs=8, bevel=0.05))
    p.append(add_cyl("PlinthCollar", 1.55, 0.34, (0, 0, 0.58), "M_Steel_Dark", segs=24, bevel=0.04))
    p.append(add_torus("CollarRing", 1.56, 0.075, (0, 0, 0.74), "M_Steel", major_segs=28, minor_segs=8))
    p.append(add_cyl("PaintBand", 1.50, 0.13, (0, 0, 0.45), "M_Teal_Paint", segs=24, cap=False)) if False else None
    _hazard(p, "PlinthTread", -0.55, 0.55, 1.60, 0.24, n=6, w=0.10, h=0.26, tilt=0.62, thick=0.03)
    p.append(add_cyl("BrokenCollar", 1.30, 0.18, (0, 0, 0.82), "M_Steel_Dark", segs=24, radius_top=1.24, bevel=0.03))

    # --- lower glass tank (murky) + fluid + broken shard rim ---
    p.append(add_cyl("TankGlass", 1.20, 2.15, (0, 0, 1.88), "M_Glass", segs=28))
    p.append(add_cyl("TankFluid", 1.06, 1.62, (0, 0, 1.60), "TankFluid", segs=24))
    p.append(add_cyl("FluidSurface", 1.07, 0.035, (0, 0, 2.40), "Specimen", segs=24))
    for k in range(4):
        a = TAU * k / 4.0 + 0.4
        p.append(add_torus(f"ClampBand{k}", 1.26, 0.055, (0, 0, 1.12 + k * 0.52), "M_Steel_Dark",
                           major_segs=28, minor_segs=7, arc=TAU, start=0.0))
    # cage ribs around glass (4, rusted), two bent/broken
    for k in range(4):
        a = TAU * k / 4.0 + PI * 0.25
        x, y = math.cos(a) * 1.27, math.sin(a) * 1.27
        if k == 2:
            p.append(add_tube(f"CageRibBroken{k}", [(x, y, 0.84), (x, y, 1.6), (x + 0.18, y + 0.18, 2.15), (x + 0.30, y + 0.34, 2.32)],
                              [0.055, 0.05, 0.045, 0.04], "M_Rust", sides=8, samples=3))
        else:
            p.append(add_box(f"CageRib{k}", (0.09, 0.09, 2.05), (x, y, 1.88), "M_Steel_Dark", rot=(0.0, 0.0, a), bevel=0.018))
    # jagged glass shards above the break line (z ~ 2.95..3.55), uneven heights
    shard_heights = [0.55, 0.22, 0.70, 0.34, 0.18, 0.62, 0.28, 0.48, 0.16, 0.74, 0.30, 0.44, 0.20, 0.58]
    n_sh = len(shard_heights)
    for k, h in enumerate(shard_heights):
        a = TAU * k / n_sh
        a0, a1 = a - (TAU / n_sh) * 0.52, a + (TAU / n_sh) * 0.52
        r = 1.20
        w0 = (math.cos(a0) * r, math.sin(a0) * r)
        w1 = (math.cos(a1) * r, math.sin(a1) * r)
        r1 = r * (0.86 if h > 0.4 else 0.95)
        mid = (math.cos(a) * (r * 0.97), math.sin(a) * (r * 0.97))
        tip = (math.cos(a + 0.03) * r1, math.sin(a + 0.03) * r1)
        z0 = 2.93
        verts = [(w0[0], w0[1], z0), (w1[0], w1[1], z0), (tip[0], tip[1], z0 + h),
                 (w0[0] * 0.96, w0[1] * 0.96, z0), (w1[0] * 0.96, w1[1] * 0.96, z0), (tip[0] * 0.96, tip[1] * 0.96, z0 + h)]
        faces = [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)]
        mat = "M_Glass" if k % 3 else "M_DarkGlass"
        p.append(add_raw(f"GlassShard{k}", verts, faces, mat, recalc=True))

    # --- grotesque specimen remains: huge skeletal ribs + spine rising out of the fluid ---
    p.append(add_tube("SpecimenSpine", [(0.0, -0.05, 1.10), (0.04, -0.10, 1.75), (0.0, -0.06, 2.35), (-0.03, 0.0, 2.86),
                                        (0.02, 0.06, 3.25)], [0.15, 0.16, 0.13, 0.10, 0.06], "Flesh_Shadow", sides=10, samples=4))
    rib_specs = [
        (-0.10, 2.15, 1.15, 0.52, 3.05, 0.10),
        (0.10, 2.28, -1.20, -0.42, 3.28, 0.085),
        (-0.06, 2.52, 0.92, 0.72, 3.52, 0.08),
        (0.05, 2.66, -0.86, -0.66, 3.72, 0.07),
        (-0.02, 2.82, 0.62, 0.86, 3.86, 0.06),
    ]
    for i, (sx, sz, ex, ey, ez, r) in enumerate(rib_specs):
        p.append(add_tube(f"SpecimenRib{i}", [(sx, 0.0, sz), ((sx + ex) * 0.5, -0.22, (sz + ez) * 0.5 + 0.10),
                                              (ex * 0.9, ey - 0.18, ez - 0.12), (ex, ey, ez)],
                          [r * 1.2, r, r * 0.85, r * 0.35], "Bone", sides=8, samples=4))
    p.append(add_tube("SpecimenJaw", [(-0.30, 0.35, 2.92), (-0.18, 0.62, 3.02), (0.0, 0.74, 2.95), (0.20, 0.62, 2.98),
                                      (0.30, 0.36, 2.90)], [0.06, 0.07, 0.08, 0.07, 0.055], "Bone", sides=8, samples=3))
    p.append(add_sphere("SpecimenSkull", 0.24, (0.0, 0.18, 3.44), "Flesh_Shadow", scale=(0.92, 1.25, 1.05), rot=(0.35, 0.0, 0.0), subdiv=2))
    p.append(add_tube("SpecimenTendrilA", [(-0.2, 0.30, 3.28), (-0.62, 0.42, 3.05), (-0.88, 0.30, 2.62), (-0.86, 0.36, 2.25)],
                      [0.055, 0.045, 0.032, 0.01], "Flesh_Sinew", sides=7, samples=3))
    p.append(add_tube("SpecimenTendrilB", [(0.24, 0.22, 3.20), (0.7, 0.32, 3.35), (1.0, 0.15, 3.05), (1.08, 0.22, 2.70)],
                      [0.05, 0.042, 0.028, 0.01], "Flesh_Sinew", sides=7, samples=3))
    # dim bioluminescent residue specks inside the murky tank
    for i, (x, y, z) in enumerate(((0.24, 0.34, 1.62), (-0.26, 0.30, 1.90), (0.10, 0.42, 2.14), (-0.36, -0.1, 1.42))):
        p.append(add_sphere(f"ResidueGlow{i}", 0.055, (x, y, z), "E_Bio_Green", subdiv=1))

    # --- overhead broken gantry ring + support columns ---
    col_angles = [0.62, 2.72, 4.62]
    col_xy = []
    for i, a in enumerate(col_angles):
        x, y = math.cos(a) * 1.62, math.sin(a) * 1.62
        col_xy.append((x, y))
        p.append(add_box(f"GantryColumn{i}", (0.20, 0.24, 4.45), (x, y, 2.62), "M_Steel_Dark", rot=(0.0, 0.0, a), bevel=0.03))
        p.append(add_box(f"GantryFoot{i}", (0.44, 0.44, 0.22), (x, y, 0.45), "M_Steel", rot=(0.0, 0.0, a), bevel=0.04))
        p.append(add_box(f"GantryBrace{i}", (0.14, 0.18, 1.15), (x * 0.86, y * 0.86, 3.25), "M_Steel_Dark",
                         rot=(0.22, 0.0, a), bevel=0.025))
        p.append(add_clump(f"GantryMoss{i}", (x * 0.96, y * 0.96, 1.05), (0.24, 0.22, 0.42), "M_Moss_Dark", seed=520 + i, blobs=3))
    # main gantry ring at z=4.78: one solid arc + one sagging broken arc
    p.append(add_torus("GantryRingA", 1.56, 0.11, (0.0, 0.0, 4.82), "M_Steel_Dark", arc=4.25, start=0.15, major_segs=24, minor_segs=8))
    p.append(add_torus("GantryRingB", 1.56, 0.10, (0.12, 0.10, 4.62), "M_Rust_Dark", arc=1.75, start=4.65, major_segs=12, minor_segs=8,
                       rot=(0.10, 0.20, 0.0)))
    p.append(add_box("GantryBeam", (2.6, 0.16, 0.16), (0.0, -0.82, 4.80), "M_Steel_Dark", bevel=0.025))
    p.append(add_clump("GantryRingMoss", (-1.15, 0.55, 4.92), (0.36, 0.28, 0.10), "M_Moss_Dark", seed=524, blobs=4))
    # hanging roots / cables from the gantry down into the tank and over the rim
    roots = [
        [(-1.32, 0.30, 4.80), (-1.18, 0.44, 4.20), (-0.96, 0.50, 3.50), (-0.80, 0.34, 2.95), (-0.62, 0.28, 2.52)],
        [(0.55, -1.22, 4.78), (0.62, -1.04, 4.10), (0.48, -0.82, 3.45), (0.34, -0.66, 2.85), (0.28, -0.52, 2.30)],
        [(-0.25, -1.35, 4.80), (-0.22, -1.10, 4.20), (-0.36, -0.86, 3.65), (-0.32, -0.70, 3.20)],
        [(1.25, 0.62, 4.82), (1.10, 0.74, 4.10), (0.92, 0.64, 3.35), (0.82, 0.50, 2.74), (0.86, 0.44, 2.20)],
    ]
    for i, pts in enumerate(roots):
        p.append(add_tube(f"HangingRoot{i}", pts, [0.07, 0.06, 0.05, 0.04, 0.018][:len(pts)], "M_Moss_Dark", sides=7, samples=4))
    p.append(add_tube("HangingCableA", [(0.95, -1.30, 4.72), (0.82, -1.16, 4.05), (0.62, -1.02, 3.40), (0.54, -0.90, 2.80)],
                      [0.04, 0.035, 0.03, 0.015], "M_Rubber", sides=6, samples=4))
    p.append(add_tube("HangingCableB", [(-1.05, -0.98, 4.74), (-1.0, -0.86, 4.15), (-0.86, -0.80, 3.60), (-0.9, -0.72, 3.25)],
                      [0.035, 0.03, 0.025, 0.012], "M_Rust", sides=6, samples=4))

    # --- vines creeping down the glass, algae clumps, plinth grime ---
    p.append(add_tube("VineA", [(-0.92, 0.72, 2.86), (-0.84, 0.86, 2.35), (-1.02, 0.68, 1.85), (-1.14, 0.42, 1.30),
                                (-1.12, 0.38, 0.90)], [0.07, 0.06, 0.05, 0.045, 0.03], "M_Moss_Dark", sides=7, samples=4))
    p.append(add_tube("VineB", [(0.80, -0.90, 2.82), (0.92, -0.74, 2.30), (0.86, -0.80, 1.75), (1.12, -0.46, 1.25),
                                (1.16, -0.34, 0.86)], [0.065, 0.055, 0.045, 0.04, 0.025], "M_Moss_Dark", sides=7, samples=4))
    p.append(add_clump("GlassAlgaeA", (-0.84, 0.80, 1.18), (0.50, 0.36, 0.62), "M_Moss_Dark", seed=531, blobs=5))
    p.append(add_clump("GlassAlgaeB", (0.86, -0.78, 1.55), (0.46, 0.36, 0.70), "M_Moss", seed=532, blobs=4))
    p.append(add_clump("GlassAlgaeC", (-0.30, -1.08, 2.20), (0.60, 0.34, 0.54), "M_Moss_Dark", seed=533, blobs=4))
    p.append(add_clump("PlinthMossA", (-1.42, 0.85, 0.42), (0.55, 0.46, 0.24), "M_Moss_Dark", seed=534, blobs=5))
    p.append(add_clump("PlinthMossB", (1.36, -0.82, 0.42), (0.50, 0.50, 0.22), "M_Moss", seed=535, blobs=4))
    p.append(add_clump("PlinthMossC", (0.30, 1.48, 0.42), (0.54, 0.36, 0.20), "M_Moss_Dark", seed=536, blobs=4))
    p.append(add_clump("PlinthLichen", (-0.65, 1.42, 0.44), (0.42, 0.30, 0.14), "M_Lichen", seed=537, blobs=4))
    p.append(add_streak("PlinthRustA", (0.66, 1.56, 0.48), 0.34, width=0.14, thick=0.055, mat="M_Rust", seed=538))
    p.append(add_streak("PlinthRustB", (-0.22, 1.60, 0.42), 0.26, width=0.11, thick=0.05, mat="M_Rust_Dark", seed=539))
    p.append(add_puddle("TankPuddleA", (0.55, 2.42, 0.008), 1.15, 0.42, "M_Slime", seed=540))
    p.append(add_puddle("TankPuddleB", (-1.05, 2.25, 0.007), 0.75, 0.34, "M_Puddle", seed=541))
    # glowing runnel leaking from plinth into the slime puddle
    p.append(add_box("ResidueRunnel", (0.08, 0.9, 0.02), (0.62, 2.05, 0.014), "E_Bio_Green", rot=(0.0, 0.0, 0.22), bevel=0.008))
    p.append(add_box("ResidueRunnelB", (0.05, 0.5, 0.018), (0.44, 2.62, 0.012), "E_Bio_Green", rot=(0.0, 0.0, -0.35), bevel=0.006))

    # --- dead control pedestal + big valve wheel on the front right ---
    p.append(add_box("ControlPedestal", (0.56, 0.42, 1.26), (1.02, 1.46, 0.72), "M_Steel_Dark", rot=(0.0, 0.0, -0.42), bevel=0.035))
    p.append(add_box("ControlFace", (0.48, 0.04, 0.34), (1.07, 1.62, 1.16), "M_Steel", rot=(-0.42, 0.0, -0.42), bevel=0.025))
    p.append(add_box("ControlScreenDead", (0.32, 0.03, 0.18), (1.10, 1.66, 1.18), "M_DarkGlass", rot=(-0.42, 0.0, -0.42), bevel=0.012))
    _keys(p, "CtrlKey", 1.04, 1.68, 0.95, 3, 2, 0.065, 0.05, "M_Steel_Light", "M_Rust", alt_idx=(1,), ang=-0.42,
          size=(0.045, 0.022, 0.032))
    p.append(add_clump("ControlMoss", (1.20, 1.52, 0.30), (0.40, 0.36, 0.20), "M_Moss_Dark", seed=542, blobs=4))
    # big valve wheel on the front left (pipe + wheel)
    p.append(add_cyl("ValvePipe", 0.16, 1.1, (-1.12, 1.42, 0.42), "M_Steel_Dark", rot=(PI * 0.5, 0.0, 0.35), segs=14, bevel=0.02))
    p.append(add_cyl("ValveStem", 0.055, 0.34, (-1.18, 1.86, 0.78), "M_Steel_Light", rot=(0.62, 0.0, 0.35), segs=8))
    p.append(add_torus("ValveWheel", 0.32, 0.05, (-1.26, 1.98, 0.90), "M_RedPaint", rot=(0.62, 0.0, 0.35), major_segs=20, minor_segs=7))
    for k in range(3):
        a = k * TAU / 3.0
        p.append(add_box(f"ValveSpoke{k}", (0.035, 0.035, 0.56), (-1.26, 1.98, 0.90), "M_RedPaint", rot=(0.62, a, 0.35), bevel=0.01))
    p.append(add_sphere("ValveHub", 0.085, (-1.26, 1.98, 0.90), "M_Steel_Dark", subdiv=2))
    # pipes from plinth around the back
    p.append(add_tube("BackPipeA", [(0.9, -1.25, 0.85), (1.30, -1.45, 1.15), (1.46, -1.20, 1.65), (1.44, -1.05, 2.2)],
                      0.085, "M_Steel_Light", sides=10, samples=3))
    p.append(add_tube("BackPipeB", [(-0.8, -1.30, 0.85), (-1.26, -1.48, 1.05), (-1.46, -1.30, 1.55), (-1.48, -1.14, 2.3)],
                      0.08, "M_Rust", sides=10, samples=3))
    p.append(add_clump("CableCoilBase", (-1.0, -1.35, 0.48), (0.42, 0.34, 0.2), "M_Rubber", seed=543, blobs=3))

    join(p, "Hero_Culture_Tank_Broken", pivot=(0.0, 0.0, 0.0))
    return finish_asset()


def build():
    return {
        "hero_reactor_turbine": _hero_reactor_turbine(),
        "hero_culture_tank_broken": _hero_culture_tank_broken(),
    }
