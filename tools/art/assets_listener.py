"""The Tympanum - blind acoustic predator `enemy_listener` (original non-humanoid design).

Expansion M1 follow-up: completely new creature (the old eyed/ear-fan Listener lives on as
`enemy_watcher.glb`). The Tympanum is a forward-hunched, eyeless animal/alien sound-hunter:

  * giant blooming tympanic ear-drum dish facing forward: six overlapping cupped auricle petals
    (ribbed Membrane) flaring around a dark sinkhole acoustic aperture with concentric Bone/Pale
    ridges, plus a pair of asymmetrical tuning-fork antennae/barbels rising from the crown,
  * narrow keeled Chitin_Dark carapace over a wet pale blue-grey Hide_Blue torso, dorsal keel fins,
    flexible segmented neck, green-black veins, moss/mud/grime,
  * exposed throat sonar sac (E_Bio_Green gland bladders + resonant veins in Listener_SonarGlow),
  * crouched digitigrade hind legs (sinewy thighs, reverse-jointed shins, three-toed talons),
  * whip tail with bony club/rattle + resonant spines,
  * two pairs of folded mantis/sound-sensing forelimbs (upper pair larger, lower tucked under)
    ending in barbed chitin claws / tuning probes (Listener_Claws; unfold on attack/feed).

Articulated node hierarchy (Milestone 6.5 Phase A; Godot coords, Blender +Y front -> Godot -Z; origin at
feet centre on the floor). World pivots listed; child local transforms are parent-relative in the GLB:
  Listener_Body          (0, 0, 0)                    root: hunched torso, pelvis, neck, carapace, throat sac
  ├─ Listener_Tail       (0, 0.86, 0.15)              whip tail base: bands, club/rattle, resonant spines
  ├─ Listener_Hind_L     (-0.150, 0.845, 0.090)       left thigh at hip pivot (sinew, plates, scutes)
  │  └─ Listener_Shin_L  (-0.325, 0.500, -0.175)      left knee pivot: knee cap/spur, shin, hock, foot, talons
  ├─ Listener_Hind_R     (0.150, 0.845, 0.090)        right hind leg (mirror)
  │  └─ Listener_Shin_R  (0.325, 0.500, -0.175)
  ├─ Listener_Claws      (0, 0, 0)                    group node (no mesh) holding the 4 folded mantis forelimbs
  │  ├─ Listener_Forelimb_UL (-0.160, 1.115, -0.150)  upper-left shoulder pivot -> child Listener_Forearm_UL
  │  ├─ Listener_Forelimb_UR (0.160, 1.115, -0.150)   upper-right shoulder pivot -> child Listener_Forearm_UR
  │  ├─ Listener_Forelimb_LL (-0.135, 0.985, -0.095)  lower-left shoulder pivot -> child Listener_Forearm_LL
  │  └─ Listener_Forelimb_LR (0.135, 0.985, -0.095)   lower-right shoulder pivot -> child Listener_Forearm_LR
  │     (Listener_Forearm_* = elbow pivot, holds elbow, tibia, barbs, wrist, blade claw, tuning probe)
  Listener_Ears          (0, 1.24, -0.44)             root child: whole ear dish (petals, ribs, aperture, forks)
  Listener_SonarGlow     (0, 1.24, -0.44)             root child: E_Bio_Green only throat gland/veins + aperture rings
No eyes, no eye sockets, no Eye_* materials.
"""
import math

from mathutils import Euler, Matrix, Vector

from lib_art import (PI, TAU, add_box, add_clump, add_cyl, add_group, add_prism, add_raw, add_sphere,
                     add_streak, add_torus, add_tube, finish_asset, join, parent_to, reset)

# ---------------------------------------------------------------------------
# Dish / ear hub constants
# ---------------------------------------------------------------------------
DISH_HUB = Vector((0.0, 0.44, 1.24))
DISH_TILT = 0.10
DISH_R = 0.66
DISH_XF = Matrix.Translation(DISH_HUB) @ Euler((DISH_TILT, 0.0, 0.0), "XYZ").to_matrix().to_4x4()
EAR_PIVOT = tuple(DISH_HUB)        # shared pivot for Listener_Ears + Listener_SonarGlow (dish/neck hub)
SONAR_PIVOT = tuple(DISH_HUB)
PETAL_ANGLES = (90.0, 30.0, 330.0, 270.0, 210.0, 150.0)


def _smooth(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3.0 - 2.0 * x)


def _spike(parts, name, base, tip, r_base, r_tip=0.003, mat="Bone", sides=6):
    parts.append(add_tube(name, [Vector(base), Vector(tip)], [r_base, r_tip], mat, sides=sides, samples=1))


# ---------------------------------------------------------------------------
# Tympanic ear dish (dish-local coords: +Y = forward dish normal, X right, Z up)
# ---------------------------------------------------------------------------

def _petal_point(theta, u, v, layer, R=DISH_R):
    """Cupped auricle petal surface point (local dish coords). u 0..1 base->tip, v -1..1 across."""
    if u <= 0.55:
        ha = 0.36 + (0.76 - 0.36) * _smooth(u / 0.55)
    else:
        ha = 0.76 * (1.0 - 0.84 * _smooth((u - 0.55) / 0.45))
    ha *= 1.0 + 0.07 * math.sin(u * 9.0 + theta * 3.0)
    r0 = 0.125
    rr = r0 + (R - r0) * (u ** 0.92)
    th = theta + v * ha
    x = rr * math.cos(th)
    z = rr * math.sin(th)
    yb = -0.20 + 0.30 * (u ** 1.8)
    cup = 0.105 * (v * v) * (0.25 + 0.75 * u)
    ruffle = 0.018 * math.sin(v * 3.0 + u * 5.0 + theta) * u
    layer_dy = 0.024 if layer % 2 == 0 else -0.017
    curl = 0.050 * (u ** 4)
    return Vector((x, yb + cup + ruffle + layer_dy + curl, z))


def _petal(parts, name, theta, layer, R=DISH_R):
    # alternate petals slightly larger / layered front-back for a fuller bloom
    R_use = R * (1.0 + (0.035 if layer % 2 == 0 else -0.030))
    us = (0.02, 0.09, 0.19, 0.31, 0.44, 0.57, 0.70, 0.82, 0.92, 1.0)
    vs = (-1.0, -0.8, -0.6, -0.4, -0.2, 0.0, 0.2, 0.4, 0.6, 0.8, 1.0)
    verts = []
    for u in us:
        for v in vs:
            verts.append(tuple(_petal_point(theta, u, v, layer, R_use)))
    nv = len(vs)
    faces = []
    for iu in range(len(us) - 1):
        for iv in range(nv - 1):
            a = iu * nv + iv
            b = (iu + 1) * nv + iv
            faces.append((a, a + 1, b + 1, b))
    parts.append(add_raw(name, verts, faces, "Membrane", recalc=False, smooth=True))
    # central cartilage spine (extends slightly past the membrane tip like a thorn)
    spine_pts = []
    spine_radii = []
    for u, rr in ((0.03, 0.022), (0.22, 0.019), (0.45, 0.016), (0.70, 0.012), (0.90, 0.007)):
        spine_pts.append(_petal_point(theta, u, 0.0, layer, R_use) + Vector((0.0, 0.014, 0.0)))
        spine_radii.append(rr)
    tip = _petal_point(theta, 1.0, 0.0, layer, R_use)
    ext = tip + (tip - _petal_point(theta, 0.9, 0.0, layer, R_use)).normalized() * 0.085
    spine_pts.append(ext + Vector((0.0, 0.016, 0.0)))
    spine_radii.append(0.003)
    parts.append(add_tube(f"{name}_Spine", spine_pts, spine_radii, "Flesh_Pale", sides=5, samples=2))
    # four lateral bone/flesh ribs fanning across the cupped membrane
    for ri, (sv, rmat, rr) in enumerate(((-0.62, "Bone", 0.010), (-0.30, "Flesh_Pale", 0.009),
                                         (0.30, "Flesh_Pale", 0.009), (0.62, "Bone", 0.010))):
        pts = [_petal_point(theta, u, sv, layer, R_use) + Vector((0.0, 0.011, 0.0))
               for u in (0.12, 0.34, 0.58, 0.80, 0.93)]
        parts.append(add_tube(f"{name}_Rib{ri}", pts, [rr, rr * 0.85, rr * 0.65, rr * 0.42, 0.0025], rmat,
                              sides=5, samples=1))
    # green-black vein threads on the membrane between ribs
    for vi, vv in enumerate((-0.46, 0.46)):
        pts = [_petal_point(theta, u, vv, layer, R_use) + Vector((0.0, 0.012, 0.0))
               for u in (0.16, 0.34, 0.52, 0.68)]
        parts.append(add_tube(f"{name}_Vein{vi}", pts, [0.007, 0.006, 0.004, 0.002], "Vein_Green", sides=4,
                              samples=1))
    # fine ciliary sound bristles along the outer membrane edges
    for sv, side in ((-1.0, -1.0), (1.0, 1.0)):
        for bi, bu in enumerate((0.30, 0.46, 0.62, 0.78, 0.92)):
            p = _petal_point(theta, bu, sv, layer, R_use)
            # outward tangent direction in the dish plane
            p2 = _petal_point(theta, bu, sv, layer, R_use + 0.01)
            r_hat = p - _petal_point(theta, bu, 0.0, layer, R_use)
            dirv = Vector((r_hat.x, 0.0, r_hat.z))
            if dirv.length < 1e-5:
                dirv = Vector((side, 0.0, 0.0))
            dirv = dirv.normalized()
            ln = 0.050 + 0.018 * (bi % 2)
            tipb = p + dirv * ln + Vector((0.0, 0.026, 0.0))
            parts.append(add_tube(f"{name}_Cil{int(sv)}_{bi}", [p, tipb], [0.006, 0.0015], "Bone", sides=4,
                                  samples=1))
    # small hooked thorns along the two outer ribs
    for sv, side in ((-0.62, -1.0), (0.62, 1.0)):
        for tu in (0.48, 0.74):
            p = _petal_point(theta, tu, sv, layer, R_use)
            q = _petal_point(theta, tu, sv + side * 0.06, layer, R_use)
            d_t = q - p
            if d_t.length < 1e-5:
                d_t = Vector((side, 0.0, 0.0))
            d_t = d_t.normalized()
            parts.append(add_tube(f"{name}_Thorn{int(sv)}_{int(tu * 100)}",
                                  [p + Vector((0.0, 0.011, 0.0)),
                                   p + d_t * 0.070 + Vector((0.0, 0.032, 0.0))], [0.0075, 0.0015], "Bone",
                                  sides=4, samples=1))


def _ear_dish(ear_parts, glow_parts):
    """Build the whole ear dish in dish-local coords (caller applies DISH_XF to everything)."""
    # six overlapping cupped auricle petals arranged like a blooming flower / satellite dish
    for k, ang in enumerate(PETAL_ANGLES):
        _petal(ear_parts, f"TympanumPetal{k}", math.radians(ang), k)

    # base collar ring around the aperture (where the petals meet the throat funnel)
    ear_parts.append(add_torus("TympanumCollar", 0.152, 0.028, (0.0, -0.112, 0.0), "Flesh_Shadow",
                               rot=(PI * 0.5, 0.0, 0.0), major_segs=16, minor_segs=4))
    # concentric acoustic ridges descending into the dark sinkhole
    for i, (rr, yy, mm, mat) in enumerate(((0.170, -0.146, 0.013, "Bone"), (0.126, -0.172, 0.012, "Flesh_Pale"),
                                           (0.084, -0.192, 0.011, "Bone"))):
        ear_parts.append(add_torus(f"AcousticRidge{i}", rr, mm, (0.0, yy, 0.0), mat,
                                   rot=(PI * 0.5, 0.0, 0.0), major_segs=18 - 2 * i, minor_segs=4))
    # deep dark funnel / acoustic aperture (no mouth, just a resonant sinkhole)
    ear_parts.append(add_tube("ApertureFunnel", [(0.0, -0.13, 0.0), (0.0, -0.28, 0.0), (0.0, -0.44, 0.0)],
                              [0.108, 0.072, 0.030], "Maw", sides=10, samples=3))
    # two dim sonar glow rings deep inside the aperture (E_Bio_Green -> Listener_SonarGlow)
    glow_parts.append(add_torus("ApertureGlowOuter", 0.064, 0.010, (0.0, -0.232, 0.0), "E_Bio_Green",
                                rot=(PI * 0.5, 0.0, 0.0), major_segs=14, minor_segs=4))
    glow_parts.append(add_torus("ApertureGlowInner", 0.040, 0.008, (0.0, -0.318, 0.0), "E_Bio_Green",
                                rot=(PI * 0.5, 0.0, 0.0), major_segs=12, minor_segs=4))

    # ---------- asymmetrical tuning-fork antennae / barbels rising from the crown ----------
    # left fork (taller, wide two-tine fork) splayed out on the crown at local +X
    ear_parts.append(add_sphere("TuningCrownL", 0.032, (0.200, -0.140, 0.505), "Bone", subdiv=1))
    ear_parts.append(add_tube("TuningStemL", [(0.195, -0.142, 0.470), (0.210, -0.132, 0.560),
                                              (0.228, -0.118, 0.660)], [0.024, 0.020, 0.017], "Bone",
                              sides=6, samples=2))
    ear_parts.append(add_tube("TuningTineLa", [(0.228, -0.118, 0.660), (0.286, -0.110, 0.742),
                                               (0.335, -0.092, 0.792)], [0.014, 0.009, 0.003],
                              "Flesh_Pale", sides=5, samples=2))
    ear_parts.append(add_tube("TuningTineLb", [(0.216, -0.118, 0.660), (0.180, -0.106, 0.748),
                                               (0.150, -0.088, 0.806)], [0.013, 0.008, 0.003],
                              "Flesh_Pale", sides=5, samples=2))
    # right barbel (shorter, single bent prong + small secondary tine) splayed out at local -X
    ear_parts.append(add_sphere("TuningCrownR", 0.030, (-0.198, -0.140, 0.490), "Bone", subdiv=1))
    ear_parts.append(add_tube("TuningStemR", [(-0.193, -0.142, 0.455), (-0.212, -0.132, 0.545),
                                              (-0.238, -0.118, 0.640)], [0.023, 0.019, 0.015], "Bone",
                              sides=6, samples=2))
    ear_parts.append(add_tube("TuningTineRa", [(-0.238, -0.118, 0.640), (-0.292, -0.108, 0.712),
                                               (-0.345, -0.090, 0.752)], [0.013, 0.008, 0.003],
                              "Flesh_Pale", sides=5, samples=2))
    ear_parts.append(add_tube("TuningTineRb", [(-0.228, -0.118, 0.628), (-0.190, -0.106, 0.700),
                                               (-0.160, -0.088, 0.744)], [0.011, 0.007, 0.003],
                              "Flesh_Pale", sides=5, samples=2))
    # raised cartilage sockets on the crown behind the dish
    ear_parts.append(add_sphere("CrownBossL", 1.0, (0.202, -0.150, 0.492), "Chitin_Dark",
                                scale=(0.064, 0.056, 0.052), subdiv=1))
    ear_parts.append(add_sphere("CrownBossR", 1.0, (-0.200, -0.150, 0.478), "Chitin_Dark",
                                scale=(0.060, 0.054, 0.050), subdiv=1))


# ---------------------------------------------------------------------------
# Torso, carapace, neck, pelvis, tail, hind legs, throat sac
# ---------------------------------------------------------------------------

def _tail_pt(pts, radii, t):
    f = max(0.0, min(1.0, t)) * (len(pts) - 1)
    i = min(int(f), len(pts) - 2)
    u = f - i
    p = Vector(pts[i]).lerp(Vector(pts[i + 1]), u)
    rr = radii[i] + (radii[i + 1] - radii[i]) * u
    return p, rr


def _fin(name, pts_yz, thick=0.022, mat="Chitin_Dark"):
    """Thin dorsal keel fin plate: pts_yz = [(y,z) triangle base0, base1, peak] extruded +-X."""
    verts = []
    for sx in (-thick, thick):
        for (y, z) in pts_yz:
            verts.append((sx, y, z))
    faces = [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)]
    return add_raw(name, verts, faces, mat, recalc=False, smooth=False)


def _body(body, tail, hind, glow):
    # ---- torso core: narrow keeled carapace over wet blue-grey hide, leaning forward ----
    spine_pts = [(0.0, -0.10, 0.84), (0.0, -0.02, 0.96), (0.0, 0.08, 1.08), (0.0, 0.19, 1.18),
                 (0.0, 0.30, 1.24)]
    body.append(add_tube("TorsoSkin", spine_pts, [0.125, 0.145, 0.150, 0.125, 0.085], "Hide_Blue",
                         sides=10, samples=4))
    body.append(add_tube("BellyHide", [(0.0, 0.00, 0.94), (0.0, 0.10, 1.03), (0.0, 0.21, 1.11),
                                       (0.0, 0.30, 1.17)], [0.105, 0.100, 0.082, 0.058], "Flesh_Pale",
                         sides=9, samples=3))
    # overlapping dark chitin carapace shells along the dorsal ridge
    plates = (((0.0, -0.065, 0.955), (0.195, 0.155, 0.112)),
              ((0.0, 0.025, 1.065), (0.215, 0.175, 0.122)),
              ((0.0, 0.115, 1.155), (0.200, 0.172, 0.115)),
              ((0.0, 0.205, 1.225), (0.170, 0.150, 0.100)),
              ((0.0, 0.285, 1.265), (0.140, 0.120, 0.086)))
    for i, (loc, sc) in enumerate(plates):
        body.append(add_sphere(f"CarapacePlate{i}", 1.0, loc, "Chitin_Dark", scale=sc, subdiv=2))
        # lighter worn scute rim on the upper back of each plate
        body.append(add_sphere(f"CarapaceScute{i}", 1.0,
                               (loc[0], loc[1] - sc[1] * 0.26, loc[2] + sc[2] * 0.62),
                               "Chitin_Pale", scale=(sc[0] * 0.66, sc[1] * 0.46, sc[2] * 0.34), subdiv=1))
    # dorsal keel fins (noisily notched ridge silhouette)
    fins = [[(-0.150, 1.020), (-0.030, 1.105), (-0.105, 1.205)],
            [(-0.045, 1.115), (0.075, 1.195), (-0.005, 1.330)],
            [(0.065, 1.205), (0.170, 1.265), (0.095, 1.395)],
            [(0.165, 1.280), (0.262, 1.310), (0.200, 1.445)],
            [(0.250, 1.300), (0.335, 1.310), (0.292, 1.395)]]
    for i, tri in enumerate(fins):
        body.append(_fin(f"KeelFin{i}", tri, thick=0.022 if i < 4 else 0.016, mat="Chitin_Dark"))
    # green-black veins creeping over the hide / between plates
    vein_specs = [
        [(0.085, 0.00, 0.90), (0.135, 0.075, 1.00), (0.150, 0.155, 1.11), (0.118, 0.225, 1.20)],
        [(-0.075, -0.015, 0.89), (-0.130, 0.060, 0.99), (-0.140, 0.150, 1.10), (-0.100, 0.235, 1.19)],
        [(0.055, 0.065, 0.955), (0.120, 0.130, 1.045), (0.135, 0.200, 1.14)],
        [(-0.060, 0.080, 0.975), (-0.115, 0.145, 1.06), (-0.130, 0.215, 1.145)],
    ]
    for i, pts in enumerate(vein_specs):
        body.append(add_tube(f"FlankVein{i}", pts, [0.013, 0.011, 0.008, 0.004][:len(pts)], "Vein_Green",
                             sides=5, samples=2))

    # ---- flexible segmented neck arching forward/up to the dish hub ----
    body.append(add_tube("NeckCore", [(0.0, 0.255, 1.19), (0.0, 0.330, 1.228), (0.0, 0.425, 1.250)],
                         [0.090, 0.078, 0.086], "Hide_Blue", sides=10, samples=3))
    for i, (ny, nz, scl) in enumerate(((0.275, 1.205, (0.100, 0.062, 0.074)),
                                       (0.335, 1.232, (0.094, 0.060, 0.070)),
                                       (0.398, 1.250, (0.096, 0.062, 0.074)))):
        body.append(add_sphere(f"NeckCollar{i}", 1.0, (0.0, ny, nz), "Chitin_Dark", scale=scl, subdiv=2))
    # small neck sinew tendons
    for s in (-1.0, 1.0):
        body.append(add_tube(f"NeckTendon{s}", [(s * 0.060, 0.270, 1.195), (s * 0.070, 0.335, 1.255),
                                                (s * 0.080, 0.395, 1.295)], [0.018, 0.014, 0.009],
                             "Flesh_Sinew", sides=5, samples=2))

    # ---- throat / sonar sac (outer membrane sac + folds; glowing organs live in Listener_SonarGlow) ----
    body.append(add_sphere("ThroatSacOuter", 1.0, (0.0, 0.315, 0.985), "Flesh_Shadow",
                           scale=(0.112, 0.095, 0.145), subdiv=2))
    body.append(add_sphere("ThroatSacRim", 1.0, (0.0, 0.300, 1.095), "Flesh_Pale",
                           scale=(0.088, 0.070, 0.055), subdiv=2))
    for i, (fz, mat, fy) in enumerate(((1.058, "Flesh_Pale", 0.424), (0.988, "Membrane", 0.436),
                                       (0.918, "Flesh_Pale", 0.422))):
        body.append(add_tube(f"ThroatFold{i}", [(-0.102, 0.305, fz), (-0.052, fy - 0.020, fz - 0.012),
                                                (0.0, fy, fz - 0.018), (0.052, fy - 0.020, fz - 0.012),
                                                (0.102, 0.305, fz)], [0.011, 0.016, 0.018, 0.016, 0.011],
                             mat, sides=6, samples=2))

    # ---- pelvis ----
    body.append(add_sphere("Pelvis", 1.0, (0.0, -0.10, 0.84), "Chitin_Dark", scale=(0.165, 0.155, 0.120),
                           subdiv=2))
    for s in (-1.0, 1.0):
        body.append(add_sphere(f"HipJoint{s}", 0.082, (s * 0.145, -0.09, 0.845), "Flesh_Shadow", subdiv=2))

    # ---- whip tail with chitin bands, bony club and resonant spines (own node: Listener_Tail) ----
    tail_pts = [(0.0, -0.16, 0.86), (0.0, -0.22, 0.91), (0.0, -0.36, 0.94), (0.0, -0.52, 0.90),
                (0.0, -0.67, 0.80), (0.0, -0.81, 0.66), (0.0, -0.92, 0.54), (0.0, -0.985, 0.45)]
    tail_radii = [0.086, 0.082, 0.072, 0.058, 0.045, 0.033, 0.022, 0.010]
    tail.append(add_tube("TailWhip", tail_pts, tail_radii, "Hide_Blue", sides=8, samples=3))
    for i, (t0, t1) in enumerate(((0.08, 0.17), (0.24, 0.33), (0.40, 0.49), (0.56, 0.65), (0.70, 0.78))):
        p0, r0 = _tail_pt(tail_pts, tail_radii, t0)
        p1, r1 = _tail_pt(tail_pts, tail_radii, t1)
        tail.append(add_tube(f"TailBand{i}", [p0, p1], [r0 + 0.014, r1 + 0.012], "Chitin_Dark", sides=8,
                             samples=1))
    # tail vein along the top of the whip
    tvein = []
    for t in (0.08, 0.30, 0.52, 0.72, 0.86):
        p, _r = _tail_pt(tail_pts, tail_radii, t)
        tvein.append(p + Vector((0.0, 0.0, 0.045 - 0.030 * t)))
    tail.append(add_tube("TailVein", tvein, [0.012, 0.010, 0.008, 0.006, 0.003], "Vein_Green", sides=5,
                         samples=2))
    # bony club / rattle pods + three resonant spines near the tail end
    tail.append(add_sphere("TailClub", 1.0, (0.0, -0.845, 0.635), "Bone", scale=(0.052, 0.088, 0.058),
                           subdiv=2))
    tail.append(add_sphere("TailRattleA", 0.046, (0.0, -0.915, 0.565), "Chitin_Pale",
                           scale=(0.9, 1.25, 0.85), subdiv=2))
    tail.append(add_sphere("TailRattleB", 0.038, (0.0, -0.968, 0.492), "Chitin_Pale",
                           scale=(0.9, 1.25, 0.85), subdiv=2))
    _spike(tail, "TailSpineA", (0.0, -0.790, 0.665), (0.0, -0.885, 0.835), 0.026, 0.004, "Bone", sides=6)
    _spike(tail, "TailSpineB", (0.0, -0.860, 0.605), (0.0, -0.995, 0.692), 0.024, 0.004, "Bone", sides=6)
    _spike(tail, "TailSpineC", (0.0, -0.895, 0.545), (0.0, -1.008, 0.578), 0.020, 0.004, "Bone", sides=6)
    for i, (tt, tl) in enumerate(((0.30, 0.095), (0.45, 0.115), (0.60, 0.130))):
        tp, _tr = _tail_pt(tail_pts, tail_radii, tt)
        _spike(tail, f"TailDorsalSpine{i}", tp + Vector((0.0, 0.0, 0.030)),
               tp + Vector((0.0, -0.055 - 0.02 * i, 0.030 + tl)), 0.020, 0.003, "Chitin_Dark", sides=5)
    tail.append(add_clump("TailMoss", (0.030, -0.500, 0.930), (0.10, 0.12, 0.030), "M_Moss_Dark",
                          seed=923, blobs=2))

    # ---- hind legs: long reverse-jointed digitigrade, sinewy thighs, three-toed talons ----
    # Split into Listener_Hind_L/R (thigh, hip pivot) + child Listener_Shin_L/R (knee pivot, whole lower leg/foot).
    for s in (-1.0, 1.0):
        side = "L" if s < 0 else "R"
        th = hind[side]["thigh"]
        sh = hind[side]["shin"]
        hip = Vector((s * 0.150, -0.090, 0.845))
        knee = Vector((s * 0.325, 0.175, 0.500))
        hock = Vector((s * 0.315, -0.090, 0.235))
        ball = Vector((s * 0.320, 0.115, 0.060))
        # thigh
        th.append(add_tube(f"Thigh{s}", [hip, hip.lerp(knee, 0.48) + Vector((s * 0.025, 0.035, 0.02)), knee],
                           [0.096, 0.088, 0.055], "Hide_Blue", sides=9, samples=3))
        th.append(add_tube(f"ThighSinewA{s}", [hip + Vector((s * 0.040, 0.025, -0.02)),
                                               hip.lerp(knee, 0.5) + Vector((s * 0.070, 0.055, 0.01)),
                                               knee + Vector((s * 0.020, 0.030, 0.030))],
                           [0.026, 0.020, 0.011], "Flesh_Sinew", sides=5, samples=2))
        th.append(add_tube(f"ThighSinewB{s}", [hip + Vector((-s * 0.030, 0.055, -0.01)),
                                               hip.lerp(knee, 0.55) + Vector((s * 0.010, 0.070, 0.0)),
                                               knee + Vector((0.0, 0.050, 0.015))],
                           [0.024, 0.018, 0.009], "Flesh_Pale", sides=5, samples=2))
        th.append(add_tube(f"ThighVein{s}", [hip + Vector((s * 0.060, -0.020, -0.03)),
                                             hip.lerp(knee, 0.5) + Vector((s * 0.060, 0.030, 0.02)),
                                             knee + Vector((s * 0.030, -0.010, 0.05))],
                           [0.012, 0.010, 0.005], "Vein_Green", sides=5, samples=1))
        # hip armor plates / scutes (thigh), then knee cap + spur (shin)
        th.append(add_sphere(f"ThighPlate{s}", 1.0, hip.lerp(knee, 0.34) + Vector((s * 0.015, -0.015, 0.045)),
                             "Chitin_Dark", scale=(0.085, 0.105, 0.070), subdiv=2))
        th.append(add_sphere(f"ThighScuteA{s}", 1.0, hip.lerp(knee, 0.62) + Vector((s * 0.035, 0.035, 0.035)),
                             "Chitin_Pale", scale=(0.045, 0.060, 0.032), subdiv=1))
        th.append(add_sphere(f"ThighScuteB{s}", 1.0, hip.lerp(knee, 0.20) + Vector((s * 0.055, 0.015, 0.045)),
                             "Chitin_Dark", scale=(0.050, 0.070, 0.038), subdiv=1))
        sh.append(add_sphere(f"KneeCap{s}", 1.0, knee + Vector((0.0, 0.020, 0.005)), "Chitin_Dark",
                             scale=(0.062, 0.070, 0.078), subdiv=2))
        _spike(sh, f"KneeSpur{s}", knee + Vector((0.0, 0.045, 0.030)),
               knee + Vector((s * 0.025, 0.165, 0.125)), 0.028, 0.004, "Bone", sides=6)
        # shin (reverse-jointed, thin)
        sh.append(add_tube(f"Shin{s}", [knee, knee.lerp(hock, 0.36) + Vector((s * 0.018, 0.040, 0.0)),
                                        knee.lerp(hock, 0.72), hock], [0.050, 0.044, 0.033, 0.027],
                           "Hide_Blue", sides=8, samples=2))
        sh.append(add_tube(f"ShinRidge{s}", [knee + Vector((0.0, 0.040, 0.012)),
                                             knee.lerp(hock, 0.45) + Vector((s * 0.012, 0.062, 0.008)),
                                             hock + Vector((0.0, 0.028, 0.030))],
                           [0.018, 0.015, 0.010], "Chitin_Dark", sides=5, samples=2))
        sh.append(add_tube(f"ShinSinew{s}", [knee + Vector((-s * 0.035, 0.020, -0.015)),
                                             knee.lerp(hock, 0.5) + Vector((s * 0.010, 0.015, -0.035)),
                                             hock + Vector((s * 0.020, 0.015, 0.025))],
                           [0.015, 0.012, 0.007], "Flesh_Sinew", sides=5, samples=1))
        sh.append(add_sphere(f"HockJoint{s}", 1.0, hock, "Chitin_Dark", scale=(0.042, 0.050, 0.052),
                             subdiv=2))
        _spike(sh, f"HockSpur{s}", hock + Vector((0.0, -0.025, 0.010)),
               hock + Vector((0.0, -0.145, 0.070)), 0.026, 0.004, "Bone", sides=6)
        # metatarsus / foot
        sh.append(add_tube(f"Metatarsus{s}", [hock, hock.lerp(ball, 0.5) + Vector((0.0, 0.030, 0.012)),
                                              ball], [0.034, 0.030, 0.041], "Hide_Blue", sides=8,
                           samples=2))
        sh.append(add_sphere(f"AnkleScute{s}", 1.0, hock.lerp(ball, 0.42) + Vector((0.0, 0.024, 0.018)),
                             "Chitin_Dark", scale=(0.038, 0.050, 0.030), subdiv=1))
        sh.append(add_sphere(f"BallJoint{s}", 0.048, ball, "Flesh_Shadow", subdiv=2))
        # three toes with hooked talons planted wide
        for j, (ang_deg, ln, lift) in enumerate(((-24.0, 0.235, 0.0), (0.0, 0.300, 0.004), (24.0, 0.235, 0.0))):
            a = math.radians(ang_deg)
            dv = Vector((s * math.sin(a) * 0.95, math.cos(a), 0.0)).normalized()
            base = ball + dv * 0.025 + Vector((0.0, 0.0, 0.004 + lift))
            t1 = base + dv * (ln * 0.38) + Vector((0.0, 0.0, 0.036))
            t2 = base + dv * (ln * 0.76) + Vector((0.0, 0.0, 0.004 + lift))
            t3 = base + dv * (ln * 0.98) + Vector((0.0, 0.0, -0.026 + lift))
            sh.append(add_tube(f"Toe{s}_{j}", [base, t1, t2, t3], [0.031, 0.027, 0.019, 0.010],
                               "Hide_Blue", sides=7, samples=1))
            sh.append(add_sphere(f"ToeKnuckle{s}_{j}", 0.020, t1, "Chitin_Dark", subdiv=1))
            tal_tip = t3 + dv * 0.060 + Vector((0.0, 0.0, -0.014))
            sh.append(add_tube(f"Talon{s}_{j}", [t3 - dv * 0.012 + Vector((0.0, 0.0, 0.010)), t3,
                                                 t3 + dv * 0.035 + Vector((0.0, 0.0, -0.004)), tal_tip],
                               [0.017, 0.015, 0.010, 0.002], "Claw", sides=6, samples=1))
        # rear dewclaw spur
        dwb = ball + Vector((s * 0.012, -0.032, 0.018))
        sh.append(add_tube(f"Dewclaw{s}", [dwb, dwb + Vector((s * 0.018, -0.085, 0.026)),
                                           dwb + Vector((s * 0.028, -0.155, 0.016))],
                           [0.022, 0.014, 0.002], "Claw", sides=5, samples=1))
        # mud-caked foot + broken rusted shackle on the left hock
        sh.append(add_clump(f"FootMud{s}", (s * 0.325, 0.185, 0.030), (0.17, 0.18, 0.045), "M_Rust_Dark",
                            seed=910 + int(s), blobs=2))
        if s < 0:
            sh.append(add_torus("HockShackle", 0.044, 0.012, hock.lerp(knee, 0.16) + Vector((0.0, 0.006, 0.0)),
                                "M_Rust", rot=(0.95, 0.0, 0.0), major_segs=12, minor_segs=4))
            sh.append(add_tube("HockShackleLink", [hock + Vector((-0.045, 0.005, 0.045)),
                                                   hock + Vector((-0.085, -0.020, 0.000)),
                                                   hock + Vector((-0.070, -0.050, -0.070))],
                               [0.010, 0.008, 0.004], "M_Rust_Dark", sides=5, samples=2))

    # ---- grime: moss / lichen on the carapace and fins, membrane tatters ----
    body.append(add_clump("CarapaceMossA", (0.045, 0.060, 1.275), (0.15, 0.11, 0.035), "M_Moss_Dark",
                          seed=921, blobs=2))
    body.append(add_clump("CarapaceMossB", (-0.070, 0.170, 1.265), (0.11, 0.10, 0.032), "M_Lichen",
                          seed=922, blobs=2))
    for s in (-1.0, 1.0):
        body.append(add_raw(f"FlankTatter{s}",
                            [tuple(Vector((s * 0.150, 0.080, 1.080))),
                             tuple(Vector((s * 0.195, 0.030, 0.990))),
                             tuple(Vector((s * 0.165, 0.115, 0.930)))],
                            [(0, 1, 2)], "Membrane", recalc=False))

    # ---- sonar glow: throat sac bladders + vein network (E_Bio_Green only) ----
    glow.append(add_sphere("ThroatSonarGland", 1.0, (0.0, 0.388, 0.995), "E_Bio_Green",
                           scale=(0.070, 0.050, 0.105), subdiv=2))
    for s in (-1.0, 1.0):
        glow.append(add_sphere(f"ThroatBladder{s}", 1.0, (s * 0.074, 0.362, 0.962), "E_Bio_Green",
                               scale=(0.031, 0.034, 0.050), subdiv=1))
        glow.append(add_tube(f"ThroatVeinUp{s}", [(s * 0.046, 0.405, 1.060), (s * 0.070, 0.388, 1.150),
                                                  (s * 0.086, 0.386, 1.245)], [0.012, 0.010, 0.006],
                             "E_Bio_Green", sides=5, samples=2))
        glow.append(add_tube(f"ThroatVeinDown{s}", [(s * 0.052, 0.372, 0.918), (s * 0.090, 0.290, 0.878),
                                                    (s * 0.122, 0.198, 0.838)], [0.010, 0.008, 0.004],
                             "E_Bio_Green", sides=5, samples=2))
    glow.append(add_tube("ThroatVeinMid", [(0.0, 0.428, 0.980), (0.0, 0.412, 0.900),
                                           (0.0, 0.360, 0.800)], [0.008, 0.007, 0.004], "E_Bio_Green",
                         sides=5, samples=2))
    return glow


# ---------------------------------------------------------------------------
# Forelimbs: two pairs of folded mantis / sound-sensing limbs (Listener_Claws)
# ---------------------------------------------------------------------------

def _raptorial_limb(upper, lower, tag, s, base, elbow, wrist, tip, probe_tip, scale=1.0, barbs=4):
    """One folded forelimb split into `upper` (shoulder->elbow: femur segments/barbs/base) and `lower`
    (elbow->wrist->blade: elbow armor/spur, tibia + barbs, wrist, blade claw, blade barbs, probe)."""
    base = Vector(base)
    elbow = Vector(elbow)
    wrist = Vector(wrist)
    tip = Vector(tip)
    # coxa / femur (Hide_Blue core + dark chitin dorsal sheath) -> upper limb node
    upper.append(add_tube(f"{tag}_Femur{s}", [base, base.lerp(elbow, 0.5) + Vector((s * 0.02, 0.0, 0.03)),
                                              elbow], [0.060 * scale, 0.050 * scale, 0.038 * scale],
                          "Hide_Blue", sides=8, samples=3))
    upper.append(add_tube(f"{tag}_FemurSheath{s}", [base + Vector((0.0, -0.012, 0.030)),
                                                    base.lerp(elbow, 0.5) + Vector((s * 0.025, -0.010, 0.052)),
                                                    elbow + Vector((s * 0.010, 0.0, 0.030))],
                          [0.036 * scale, 0.046 * scale, 0.032 * scale], "Chitin_Dark", sides=7,
                          samples=2))
    upper.append(add_sphere(f"{tag}_Base{s}", 0.062 * scale, base, "Flesh_Shadow", subdiv=1))
    for k, t in enumerate((0.28, 0.60)):
        p = base.lerp(elbow, t) + Vector((s * 0.018, 0.0, 0.044)) * scale
        _spike(upper, f"{tag}_FemurBarb{s}_{k}", p,
               p + Vector((s * 0.065, -0.030, 0.090)) * scale, 0.018 * scale, 0.003, "Bone", sides=5)
    # elbow armor + outward spur (belongs to the forearm node, pivoted at the elbow)
    lower.append(add_sphere(f"{tag}_Elbow{s}", 0.046 * scale, elbow, "Chitin_Dark", subdiv=2))
    _spike(lower, f"{tag}_ElbowSpur{s}", elbow + Vector((s * 0.015, 0.0, 0.020)),
           elbow + Vector((s * 0.110, -0.045, 0.095)), 0.024 * scale, 0.003, "Bone", sides=5)
    mid = elbow.lerp(wrist, 0.48) + Vector((0.0, 0.030, -0.015))
    # tibia folded down/in/forward + inner serrated barbs
    lower.append(add_tube(f"{tag}_Tibia{s}", [elbow, mid, wrist], [0.040 * scale, 0.034 * scale, 0.024 * scale],
                          "Hide_Blue", sides=8, samples=3))
    lower.append(add_tube(f"{tag}_TibiaRidge{s}", [elbow + Vector((-s * 0.010, 0.020, -0.015)),
                                                   mid + Vector((-s * 0.020, 0.030, 0.0)),
                                                   wrist + Vector((-s * 0.010, 0.015, 0.010))],
                          [0.016 * scale, 0.015 * scale, 0.008 * scale], "Chitin_Dark", sides=5, samples=1))
    for k in range(barbs):
        t = 0.20 + 0.66 * (k / max(1, barbs - 1))
        p = elbow.lerp(wrist, t) + Vector((-s * 0.020, 0.010, 0.0))
        _spike(lower, f"{tag}_TibiaBarb{s}_{k}", p,
               p + Vector((-s * (0.080 - 0.012 * k) * scale, 0.050 * scale, -0.012 * scale)),
               0.019 * scale, 0.003, "Bone", sides=5)
    # wrist + raptorial blade claw curving inward with inner hooks
    lower.append(add_sphere(f"{tag}_Wrist{s}", 0.032 * scale, wrist, "Chitin_Dark", subdiv=1))
    c1 = wrist.lerp(tip, 0.38) + Vector((0.0, 0.030, 0.050)) * scale
    c2 = wrist.lerp(tip, 0.72) + Vector((0.0, 0.018, 0.030)) * scale
    lower.append(add_tube(f"{tag}_Blade{s}", [wrist, c1, c2, tip], [0.032 * scale, 0.028 * scale, 0.018 * scale, 0.003],
                          "Claw", sides=7, samples=2))
    for k, t in enumerate((0.34, 0.62)):
        p = wrist.lerp(tip, t) + Vector((0.0, 0.020, 0.020)) * scale
        _spike(lower, f"{tag}_BladeBarb{s}_{k}", p,
               p + Vector((-s * 0.040 * scale, 0.020 * scale, -0.075 * scale)),
               0.016 * scale, 0.003, "Bone", sides=5)
    # thin sound-sensing tuning probe filament from the wrist
    p1 = wrist + Vector((s * 0.060, 0.115, 0.075)) * scale
    lower.append(add_tube(f"{tag}_Probe{s}", [wrist + Vector((0.0, 0.015, 0.010)), p1, Vector(probe_tip)],
                          [0.013 * scale, 0.008 * scale, 0.003], "Bone", sides=5, samples=2))


# Limb spec table: (limb key, side s, base, elbow, wrist, tip, probe_tip, scale, barbs) with +X magnitudes
# (mirrored by s). Forelimb_UL = Upper-Left, UR = Upper-Right, LL = Lower-Left, LR = Lower-Right.
FORE_LIMBS = (
    ("UL", -1.0, (0.160, 0.150, 1.115), (0.455, 0.320, 1.225), (0.375, 0.500, 0.790),
     (0.115, 0.635, 0.755), (0.245, 0.670, 0.605), 1.0, 4),
    ("UR", 1.0, (0.160, 0.150, 1.115), (0.455, 0.320, 1.225), (0.375, 0.500, 0.790),
     (0.115, 0.635, 0.755), (0.245, 0.670, 0.605), 1.0, 4),
    ("LL", -1.0, (0.135, 0.095, 0.985), (0.355, 0.250, 0.960), (0.275, 0.415, 0.760),
     (0.095, 0.545, 0.695), (0.175, 0.600, 0.585), 0.72, 3),
    ("LR", 1.0, (0.135, 0.095, 0.985), (0.355, 0.250, 0.960), (0.275, 0.415, 0.760),
     (0.095, 0.545, 0.695), (0.175, 0.600, 0.585), 0.72, 3),
)


def _mirror(pt, s):
    return (s * pt[0], pt[1], pt[2])


# ---------------------------------------------------------------------------
# Asset build
# ---------------------------------------------------------------------------

def _listener():
    reset("enemy_listener", meta={
        "category": "enemy",
        "description": "The Tympanum: blind acoustic predator (~1.93 m at the ear dish, 2.03 m with "
                       "tuning forks), an original non-humanoid sound-hunter. No eyes/face: a giant "
                       "blooming tympanic ear-drum dish of 6 overlapping cupped auricle petals (ribbed "
                       "Membrane with pale cartilage spines + bone ribs) flares around a dark sinkhole "
                       "aperture with concentric Bone acoustic ridges, plus a pair of asymmetrical "
                       "tuning-fork antennae/barbels on the crown. Narrow forward-leaning keeled "
                       "Chitin_Dark carapace with dorsal keel fins over wet pale blue-grey Hide_Blue "
                       "hide, flexible segmented neck, exposed pulsing throat sonar sac (E_Bio_Green "
                       "gland bladders + resonant veins), crouched reverse-jointed digitigrade hind "
                       "legs with sinewy thighs and three-toed talons, whip tail ending in a bony club/"
                       "rattle with resonant spines, and two pairs of folded mantis/sound-sensing "
                       "forelimbs (upper larger, lower tucked) with barbed chitin blades and tuning "
                       "probes. Green-black veins, moss, mud/grime and a rusted hock shackle.",
        "height_m": 2.03,
        "notes": "Articulated hierarchy (world pivots Godot): Listener_Body (origin feet centre; hunched "
                 "torso, pelvis, neck, carapace, throat sac outer + folds) with children Listener_Tail "
                 "(tail base (0,0.86,0.15); whip, bands, club/rattle, resonant spines), Listener_Hind_L/R "
                 "(hip pivots (-/+0.150, 0.845, 0.090)) each with child Listener_Shin_L/R (knee pivots "
                 "(-/+0.325, 0.500, -0.175); knee, shin, hock, foot, three-toed talons), and Listener_Claws "
                 "(group node at origin) holding 4 folded mantis forelimbs Listener_Forelimb_UL/UR/LL/LR "
                 "(shoulder pivots (-/+0.160,1.115,-0.150) upper, (-/+0.135,0.985,-0.095) lower) each with "
                 "child Listener_Forearm_UL/UR/LL/LR (elbow pivots (-/+0.455,1.225,-0.320) upper, "
                 "(-/+0.355,0.960,-0.250) lower; tibia, barbs, wrist, blade claw, tuning probe). Root "
                 "children: Listener_Ears + Listener_SonarGlow (shared pivot (0, 1.24, -0.44); Ears = ear "
                 "dish petals/ribs/aperture/tuning forks, SonarGlow = E_Bio_Green only throat gland "
                 "bladders/veins/aperture glow rings). No eyes, sockets, Eye_* or Gaze materials.",
    })
    body, tail, ear_parts, glow = [], [], [], []
    hind = {"L": {"thigh": [], "shin": []}, "R": {"thigh": [], "shin": []}}
    dish_glow = []
    _ear_dish(ear_parts, dish_glow)
    _body(body, tail, hind, glow)

    # ---- clamp assembly: torso + pelvis + neck + carapace + throat sac (origin at the feet) ----
    body_ob = join(body, "Listener_Body", pivot=(0.0, 0.0, 0.0))

    # ---- tail (pivot at the tail base) ----
    TAIL_PIVOT = (0.0, -0.15, 0.86)
    tail_ob = join(tail, "Listener_Tail", pivot=TAIL_PIVOT)
    parent_to(tail_ob, body_ob)

    # ---- hind legs: thigh (hip pivot) -> shin (knee pivot) ----
    for s, side in ((-1.0, "L"), (1.0, "R")):
        hip_pv = (s * 0.150, -0.090, 0.845)
        knee_pv = (s * 0.325, 0.175, 0.500)
        hind_ob = join(hind[side]["thigh"], f"Listener_Hind_{side}", pivot=hip_pv)
        shin_ob = join(hind[side]["shin"], f"Listener_Shin_{side}", pivot=knee_pv)
        parent_to(hind_ob, body_ob)
        parent_to(shin_ob, hind_ob)

    # ---- forelimbs under the Listener_Claws group node (origin) ----
    claws_grp = add_group("Listener_Claws", pivot=(0.0, 0.0, 0.0))
    parent_to(claws_grp, body_ob)
    for key, s, base_p, elbow_p, wrist_p, tip_p, probe_p, scale, barbs in FORE_LIMBS:
        upper_parts, lower_parts = [], []
        _raptorial_limb(upper_parts, lower_parts, "ForeUpper" if key[0] == "U" else "ForeLower", s,
                        base=_mirror(base_p, s), elbow=_mirror(elbow_p, s), wrist=_mirror(wrist_p, s),
                        tip=_mirror(tip_p, s), probe_tip=_mirror(probe_p, s), scale=scale, barbs=barbs)
        limb_ob = join(upper_parts, f"Listener_Forelimb_{key}", pivot=_mirror(base_p, s))
        fore_ob = join(lower_parts, f"Listener_Forearm_{key}", pivot=_mirror(elbow_p, s))
        parent_to(limb_ob, claws_grp)
        parent_to(fore_ob, limb_ob)

    # transform the dish-local ear + aperture-glow geometry into world space
    for ob in ear_parts + dish_glow:
        ob.data.transform(DISH_XF)
    glow.extend(dish_glow)

    join(ear_parts, "Listener_Ears", pivot=EAR_PIVOT)
    join(glow, "Listener_SonarGlow", pivot=SONAR_PIVOT)
    return finish_asset()


def build():
    return {"enemy_listener": _listener()}
