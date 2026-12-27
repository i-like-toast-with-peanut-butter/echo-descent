"""Echo Descent - Art pack builder library (Blender 4.2+, headless).

Conventions
-----------
* All units are meters. Blender is Z-up, +Y is FRONT. The glTF exporter converts
  to Y-up, so a model that faces Blender +Y faces Godot -Z after import; Blender
  +X maps to Godot +X, Blender +Z maps to Godot +Y.
* Geometry helpers build vertices in WORLD space; object origins (pivots) are
  assigned at export time (mesh is shifted by -pivot, object.location = pivot).
* Materials are Principled BSDF (glTF metallic/roughness + emission) with stable
  names used by scripts/art/material_library.gd at runtime.
* One combined manifest (tools/art/asset_manifest.json) records triangles,
  bounds, pivots and materials for every exported asset.
"""
import json
import math
import os
import struct

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

TAU = math.tau
PI = math.pi

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODELS_DIR = os.path.join(REPO_ROOT, "assets", "models")
MANIFEST_PATH = os.path.join(REPO_ROOT, "tools", "art", "asset_manifest.json")

# ---------------------------------------------------------------------------
# Palette / materials
# ---------------------------------------------------------------------------
# name -> (base rgb, metallic, roughness, emission rgb or None, emission strength, alpha)
PALETTE = {
    # --- Bunker surfaces: dirty concrete, moss/lichen, weathered steel, olive paint, rust ---
    "M_Concrete_Dark": ((0.115, 0.115, 0.105), 0.0, 0.96, None, 0.0, 1.0),
    "M_Concrete": ((0.27, 0.265, 0.235), 0.0, 0.95, None, 0.0, 1.0),
    "M_Concrete_Wet": ((0.085, 0.09, 0.08), 0.0, 0.55, None, 0.0, 1.0),
    "M_Moss": ((0.125, 0.185, 0.065), 0.0, 0.95, None, 0.0, 1.0),
    "M_Moss_Dark": ((0.065, 0.095, 0.04), 0.0, 0.97, None, 0.0, 1.0),
    "M_Lichen": ((0.32, 0.36, 0.21), 0.0, 0.95, None, 0.0, 1.0),
    "M_Slime": ((0.06, 0.10, 0.04), 0.0, 0.22, None, 0.0, 0.72),
    "M_Puddle": ((0.025, 0.035, 0.03), 0.15, 0.04, None, 0.0, 0.55),
    "M_Steel_Dark": ((0.068, 0.072, 0.07), 0.45, 0.62, None, 0.0, 1.0),
    "M_Steel": ((0.185, 0.195, 0.185), 0.55, 0.56, None, 0.0, 1.0),
    "M_Steel_Light": ((0.36, 0.37, 0.335), 0.62, 0.44, None, 0.0, 1.0),
    "M_Bare": ((0.50, 0.50, 0.46), 0.80, 0.30, None, 0.0, 1.0),
    "M_Rust": ((0.33, 0.135, 0.058), 0.15, 0.90, None, 0.0, 1.0),
    "M_Rust_Dark": ((0.155, 0.065, 0.032), 0.10, 0.95, None, 0.0, 1.0),
    "M_Teal_Paint": ((0.125, 0.20, 0.175), 0.15, 0.80, None, 0.0, 1.0),
    "M_Olive": ((0.215, 0.225, 0.125), 0.08, 0.80, None, 0.0, 1.0),
    # heavy 1970s-80s military/industrial painted steel (old consoles, terminal cabinets, racks)
    "M_Gunmetal": ((0.072, 0.085, 0.088), 0.58, 0.56, None, 0.0, 1.0),
    "M_Gunmetal_Light": ((0.165, 0.182, 0.180), 0.62, 0.46, None, 0.0, 1.0),
    "M_Olive_Drab": ((0.128, 0.138, 0.078), 0.14, 0.84, None, 0.0, 1.0),
    "M_Khaki": ((0.34, 0.31, 0.21), 0.05, 0.85, None, 0.0, 1.0),
    "M_Amber": ((0.62, 0.40, 0.085), 0.05, 0.72, None, 0.0, 1.0),
    "M_RedPaint": ((0.34, 0.085, 0.055), 0.05, 0.78, None, 0.0, 1.0),
    "M_Black": ((0.022, 0.024, 0.022), 0.05, 0.88, None, 0.0, 1.0),
    "M_Rubber": ((0.038, 0.04, 0.036), 0.0, 0.94, None, 0.0, 1.0),
    "M_Copper": ((0.34, 0.23, 0.13), 0.62, 0.58, None, 0.0, 1.0),
    "M_Verdigris": ((0.16, 0.30, 0.25), 0.25, 0.80, None, 0.0, 1.0),
    "M_White": ((0.52, 0.50, 0.42), 0.05, 0.75, None, 0.0, 1.0),
    "M_Glass": ((0.16, 0.22, 0.17), 0.0, 0.22, None, 0.0, 0.42),
    "M_DarkGlass": ((0.012, 0.022, 0.02), 0.15, 0.12, None, 0.0, 1.0),
    "M_Fabric": ((0.21, 0.21, 0.17), 0.0, 0.95, None, 0.0, 1.0),
    "M_Sheet": ((0.40, 0.39, 0.33), 0.0, 0.95, None, 0.0, 1.0),
    "M_Blanket": ((0.13, 0.15, 0.10), 0.0, 0.96, None, 0.0, 1.0),
    "M_Burlap": ((0.30, 0.26, 0.18), 0.0, 0.96, None, 0.0, 1.0),
    "TankFluid": ((0.035, 0.16, 0.10), 0.0, 0.15, (0.18, 0.62, 0.36), 0.25, 0.42),
    # --- Emissives: sparse, sickly, low-intensity dying practicals ---
    "E_Cyan": ((0.03, 0.14, 0.13), 0.0, 0.35, (0.16, 0.60, 0.56), 1.0, 1.0),
    "E_Amber": ((0.22, 0.12, 0.025), 0.0, 0.35, (0.95, 0.48, 0.11), 1.15, 1.0),
    "E_Red": ((0.22, 0.03, 0.02), 0.0, 0.35, (0.88, 0.12, 0.06), 1.4, 1.0),
    "E_Green": ((0.05, 0.16, 0.05), 0.0, 0.35, (0.36, 0.82, 0.34), 1.0, 1.0),
    "E_Violet": ((0.14, 0.05, 0.22), 0.0, 0.35, (0.54, 0.26, 0.74), 1.2, 1.0),
    "E_Warm": ((0.26, 0.20, 0.11), 0.0, 0.35, (1.0, 0.70, 0.40), 1.2, 1.0),
    "E_Yellow": ((0.25, 0.20, 0.05), 0.0, 0.35, (0.88, 0.72, 0.30), 1.3, 1.0),
    "E_White": ((0.26, 0.28, 0.24), 0.0, 0.35, (0.70, 0.78, 0.70), 1.1, 1.0),
    "E_Teal": ((0.03, 0.13, 0.10), 0.0, 0.35, (0.22, 0.70, 0.50), 1.0, 1.0),
    "E_Bio_Green": ((0.05, 0.14, 0.05), 0.0, 0.35, (0.40, 0.82, 0.36), 1.25, 1.0),
    "E_Bio_Violet": ((0.15, 0.05, 0.24), 0.0, 0.35, (0.58, 0.28, 0.78), 1.35, 1.0),
    "E_Bio_Teal": ((0.03, 0.14, 0.13), 0.0, 0.35, (0.24, 0.72, 0.62), 1.0, 1.0),
    # --- Runtime-tintable / replaceable ---
    "Screen": ((0.02, 0.05, 0.04), 0.0, 0.28, (0.18, 0.62, 0.44), 1.0, 1.0),
    "Suit_Base": ((0.40, 0.40, 0.34), 0.10, 0.78, None, 0.0, 1.0),
    "Suit_Dark": ((0.21, 0.22, 0.19), 0.10, 0.85, None, 0.0, 1.0),
    "VisorGlow": ((0.02, 0.07, 0.07), 0.0, 0.2, (0.24, 0.76, 0.74), 1.1, 1.0),
    "VisorGlow_A": ((0.16, 0.07, 0.015), 0.0, 0.2, (0.95, 0.52, 0.14), 1.2, 1.0),
    "VisorGlow_B": ((0.02, 0.07, 0.08), 0.0, 0.2, (0.18, 0.68, 0.70), 1.2, 1.0),
    "LampLens": ((0.30, 0.25, 0.16), 0.0, 0.2, (1.0, 0.74, 0.44), 1.35, 1.0),
    "LaserLens": ((0.25, 0.03, 0.02), 0.0, 0.2, (0.95, 0.10, 0.05), 2.2, 1.0),
    "PowerCore": ((0.03, 0.14, 0.15), 0.0, 0.25, (0.22, 0.72, 0.68), 1.35, 1.0),
    "PowerCore_Yellow": ((0.22, 0.16, 0.03), 0.0, 0.25, (0.92, 0.70, 0.26), 1.5, 1.0),
    "Specimen": ((0.04, 0.16, 0.08), 0.0, 0.4, (0.32, 0.72, 0.36), 0.9, 1.0),
    # --- Creatures: pale, wet, grimy; muted bioluminescence ---
    "Flesh_Pale": ((0.37, 0.38, 0.34), 0.04, 0.55, None, 0.0, 1.0),
    "Flesh_Shadow": ((0.12, 0.14, 0.13), 0.04, 0.62, None, 0.0, 1.0),
    "Flesh_Sinew": ((0.26, 0.105, 0.09), 0.05, 0.42, None, 0.0, 1.0),
    "Membrane": ((0.20, 0.26, 0.21), 0.0, 0.42, (0.18, 0.36, 0.24), 0.25, 0.82),
    "Bone": ((0.47, 0.42, 0.32), 0.05, 0.5, None, 0.0, 1.0),
    "Chitin_Pale": ((0.33, 0.32, 0.26), 0.15, 0.34, None, 0.0, 1.0),
    "Chitin_Dark": ((0.04, 0.05, 0.05), 0.30, 0.30, None, 0.0, 1.0),
    "Claw": ((0.055, 0.05, 0.045), 0.20, 0.30, None, 0.0, 1.0),
    "Maw": ((0.06, 0.018, 0.02), 0.0, 0.6, None, 0.0, 1.0),
    "Eye_Green": ((0.05, 0.18, 0.06), 0.0, 0.25, (0.36, 0.86, 0.38), 1.6, 1.0),
    "Eye_Violet": ((0.14, 0.05, 0.22), 0.0, 0.25, (0.56, 0.26, 0.76), 1.75, 1.0),
    "Bone_White": ((0.52, 0.48, 0.38), 0.0, 0.38, None, 0.0, 1.0),
    # --- Tympanum Listener (Expansion M1 original design): wet blue-grey hide + green-black veins ---
    "Hide_Blue": ((0.24, 0.31, 0.35), 0.08, 0.48, None, 0.0, 1.0),
    "Vein_Green": ((0.05, 0.11, 0.07), 0.0, 0.45, (0.14, 0.30, 0.14), 0.35, 1.0),
    # --- Watcher (sighted hunter, Expansion M1): prominent amber gaze + dark pupils ---
    "E_Gaze_Amber": ((0.24, 0.13, 0.03), 0.0, 0.30, (1.0, 0.58, 0.16), 2.6, 1.0),
    "Eye_Dark": ((0.012, 0.014, 0.013), 0.0, 0.22, None, 0.0, 1.0),
    # --- The Gloam (Milestone 6.5 roster expansion): charcoal-black darkness stalker ---
    # Linear values are chosen so the IMPORTED Godot albedo (sRGB display value) stays < 0.12:
    # Gloam_Hide #171a1c, Gloam_Rag #0f1113, Gloam_Ash #1b1c1c, Gloam_Bone #14191d (dark slate),
    # Gloam_Claw #0d1012, Gloam_Rust #1c110b, Gloam_Moss #0f190e. High roughness hides specular so
    # only the tiny eye cluster (E_Gloam) shows in the dark. E_Gloam: pale grey albedo + cold pale
    # cyan-white emission at low 0.15 base strength (exported as KHR_materials_emissive_strength so
    # Godot's emission_energy_multiplier starts at ~0.15 and the game can raise it to ~2.8).
    "Gloam_Hide": ((0.0085, 0.0102, 0.0116), 0.0, 0.96, None, 0.0, 1.0),
    "Gloam_Rag": ((0.0048, 0.0058, 0.0066), 0.0, 0.98, None, 0.0, 1.0),
    "Gloam_Ash": ((0.0110, 0.0115, 0.0118), 0.0, 0.99, None, 0.0, 1.0),
    "Gloam_Bone": ((0.0070, 0.0096, 0.0126), 0.10, 0.62, None, 0.0, 1.0),
    "Gloam_Claw": ((0.0042, 0.0052, 0.0062), 0.18, 0.40, None, 0.0, 1.0),
    "Gloam_Rust": ((0.0115, 0.0058, 0.0034), 0.05, 0.95, None, 0.0, 1.0),
    "Gloam_Moss": ((0.0046, 0.0098, 0.0044), 0.0, 0.97, None, 0.0, 1.0),
    "E_Gloam": ((0.40, 0.43, 0.41), 0.0, 0.28, (0.80, 0.90, 0.82), 0.15, 1.0),
}


class _Asset:
    def __init__(self, asset_id):
        self.id = asset_id
        self.objects = []
        self.pivots = {}
        self.parents = {}      # child node name -> parent node name (glTF hierarchy)
        self.orients = {}      # node name -> world rotation about Blender Z (radians; = Godot Y rotation)
        self.groups = set()    # names of empty group nodes (no mesh)
        self.meta = {}


_asset = None
_mats = {}


def reset(asset_id, meta=None):
    """Start a new asset: wipes objects/meshes/materials from the scene."""
    global _asset, _mats
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me)
    for m in list(bpy.data.materials):
        bpy.data.materials.remove(m)
    _mats = {}
    _asset = _Asset(asset_id)
    if meta:
        _asset.meta.update(meta)
    return _asset


def get_mat(name):
    """Return (creating on demand) the shared Principled material for palette key."""
    if name in _mats:
        return _mats[name]
    base, metallic, roughness, emission, strength, alpha = PALETTE[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (base[0], base[1], base[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        try:
            m.blend_method = "BLEND"
        except Exception:
            pass
        try:
            m.surface_render_method = "BLENDED"
        except Exception:
            pass
    m.diffuse_color = (base[0], base[1], base[2], alpha)
    m.roughness = roughness
    m.metallic = metallic
    _mats[name] = m
    return m


# ---------------------------------------------------------------------------
# Low-level mesh creation
# ---------------------------------------------------------------------------

def _xform(loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0)):
    return (
        Matrix.Translation(Vector(loc))
        @ Euler(rot, "XYZ").to_matrix().to_4x4()
        @ Matrix.Diagonal(Vector((scale[0], scale[1], scale[2], 1.0)))
    )


def _to_obj(bm, name, material, smooth="keep"):
    if smooth == "all":
        for f in bm.faces:
            f.smooth = True
    bm.normal_update()
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(get_mat(material) if isinstance(material, str) else material)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    _asset.objects.append(ob)
    _asset.pivots[ob.name] = (0.0, 0.0, 0.0)
    return ob


def _finish(bm, name, material, loc, rot, scale, smooth="keep"):
    bmesh.ops.transform(bm, matrix=_xform(loc, rot, scale), verts=bm.verts)
    return _to_obj(bm, name, material, smooth)


# ---------------------------------------------------------------------------
# Geometry primitives
# ---------------------------------------------------------------------------

def add_box(name, size, loc, material, rot=(0.0, 0.0, 0.0), bevel=0.02, segs=1):
    """Beveled box. size=(sx,sy,sz), loc=world center."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel > 0.0:
        off = min(bevel, min(size) * 0.42)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=off, segments=segs, profile=0.7,
                        affect="EDGES", clamp_overlap=True)
    return _finish(bm, name, material, loc, rot, (1.0, 1.0, 1.0))


def add_cyl(name, radius, depth, loc, material, rot=(0.0, 0.0, 0.0), segs=12,
            radius_top=None, bevel=0.0, cap=True, scale=(1.0, 1.0, 1.0)):
    """Cylinder/cone along local Z (rotated by rot). radius_top=None => straight."""
    bm = bmesh.new()
    r2 = radius if radius_top is None else radius_top
    bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=segs,
                          radius1=radius, radius2=r2, depth=depth)
    if bevel > 0.0:
        hz = depth * 0.5
        rim = [e for e in bm.edges
               if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-5
               and abs(abs(e.verts[0].co.z) - hz) < 1e-4]
        if rim:
            bmesh.ops.bevel(bm, geom=rim, offset=min(bevel, radius * 0.4), segments=1,
                            profile=0.7, affect="EDGES", clamp_overlap=True)
    bm.normal_update()
    for f in bm.faces:
        f.smooth = abs(f.normal.z) < 0.8
    return _finish(bm, name, material, loc, rot, scale, smooth="keep")


def add_sphere(name, radius, loc, material, scale=(1.0, 1.0, 1.0), rot=(0.0, 0.0, 0.0),
               subdiv=2, ico=True, segs=12, rings=8):
    """Icosphere (default, organic) or UV sphere."""
    bm = bmesh.new()
    if ico:
        bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
    else:
        bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=radius)
    return _finish(bm, name, material, loc, rot, scale, smooth="all")


def add_torus(name, major, minor, loc, material, rot=(0.0, 0.0, 0.0), major_segs=18,
              minor_segs=8, arc=TAU, start=0.0, scale=(1.0, 1.0, 1.0)):
    """Torus in local XY plane around Z (use rot to reorient). arc<TAU => capped."""
    bm = bmesh.new()
    closed = abs(arc - TAU) < 1e-5
    n_major = major_segs if closed else major_segs + 1
    rings = []
    for i in range(n_major):
        a = start + arc * (i / major_segs)
        ca, sa = math.cos(a), math.sin(a)
        ring = []
        for j in range(minor_segs):
            b = TAU * (j / minor_segs)
            rr = major + minor * math.cos(b)
            ring.append(bm.verts.new((rr * ca, rr * sa, minor * math.sin(b))))
        rings.append(ring)
    for i in range(major_segs if closed else major_segs):
        r0 = rings[i]
        r1 = rings[(i + 1) % n_major]
        for j in range(minor_segs):
            j2 = (j + 1) % minor_segs
            bm.faces.new((r0[j], r1[j], r1[j2], r0[j2]))
    if not closed:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    return _finish(bm, name, material, loc, rot, scale, smooth="keep")


def _catmull(p0, p1, p2, p3, t):
    t2 = t * t
    t3 = t2 * t
    return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                  + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


def add_tube(name, pts, radii, material, sides=8, samples=4, closed=False, caps=True,
             loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0), twist=0.0):
    """Smooth tube along a Catmull-Rom spline through pts. radii: float or list."""
    pts = [Vector(p) for p in pts]
    n = len(pts)
    if isinstance(radii, (int, float)):
        radii = [float(radii)] * n
    path = []
    rads = []
    spans = n if closed else n - 1
    for i in range(spans):
        if closed:
            p0, p1, p2, p3 = pts[(i - 1) % n], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
            r1, r2 = radii[i], radii[(i + 1) % n]
        else:
            p0 = pts[max(i - 1, 0)]
            p1 = pts[i]
            p2 = pts[min(i + 1, n - 1)]
            p3 = pts[min(i + 2, n - 1)]
            r1, r2 = radii[i], radii[i + 1]
        steps = samples if (i < spans - 1 or closed) else samples + 1
        for s in range(steps):
            t = s / float(samples)
            path.append(_catmull(p0, p1, p2, p3, t))
            rads.append(r1 + (r2 - r1) * t)
    m = len(path)
    # Tangents
    tangents = []
    for i in range(m):
        if closed:
            a = path[(i - 1) % m]
            b = path[(i + 1) % m]
        else:
            a = path[max(i - 1, 0)]
            b = path[min(i + 1, m - 1)]
        t = (b - a)
        if t.length < 1e-8:
            t = Vector((0.0, 0.0, 1.0))
        tangents.append(t.normalized())
    # Parallel transport frames
    t0 = tangents[0]
    ref = Vector((0.0, 0.0, 1.0)) if abs(t0.z) < 0.9 else Vector((1.0, 0.0, 0.0))
    nrm = (ref - t0 * ref.dot(t0)).normalized()
    normals = [nrm]
    for i in range(1, m):
        prev_t, cur_t = tangents[i - 1], tangents[i]
        q = prev_t.rotation_difference(cur_t)
        nrm = (q @ normals[-1])
        nrm = (nrm - cur_t * nrm.dot(cur_t))
        if nrm.length < 1e-6:
            nrm = Vector((1.0, 0.0, 0.0))
        normals.append(nrm.normalized())
    bm = bmesh.new()
    rings = []
    for i in range(m):
        t = tangents[i]
        nn = normals[i]
        bb = t.cross(nn).normalized()
        tw = twist * (i / max(m - 1, 1))
        ring = []
        for j in range(sides):
            a = TAU * j / sides + tw
            off = nn * math.cos(a) + bb * math.sin(a)
            ring.append(bm.verts.new(path[i] + off * rads[i]))
        rings.append(ring)
    seg_count = m if closed else m - 1
    for i in range(seg_count):
        r0 = rings[i]
        r1 = rings[(i + 1) % m]
        for j in range(sides):
            j2 = (j + 1) % sides
            bm.faces.new((r0[j], r0[j2], r1[j2], r1[j]))
    if caps and not closed:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    return _finish(bm, name, material, loc, rot, scale, smooth="keep")


def add_prism(name, pts, depth, loc, material, rot=(0.0, 0.0, 0.0), axis="Z", bevel=0.0,
              scale=(1.0, 1.0, 1.0)):
    """Extrude a 2D polygon. pts=[(u,v)...]. axis='Z' => profile in XY, extruded Â±Z;
    axis='Y' => profile in XZ, extruded Â±Y (front/back)."""
    bm = bmesh.new()
    pts = [(float(u), float(v)) for u, v in pts]
    n = len(pts)
    if axis == "Z":
        lo = [bm.verts.new((u, v, -depth * 0.5)) for u, v in pts]
        hi = [bm.verts.new((u, v, depth * 0.5)) for u, v in pts]
    else:  # Y
        lo = [bm.verts.new((u, -depth * 0.5, v)) for u, v in pts]
        hi = [bm.verts.new((u, depth * 0.5, v)) for u, v in pts]
    bm.faces.new(list(reversed(lo)))
    bm.faces.new(hi)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel > 0.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, profile=0.7,
                        affect="EDGES", clamp_overlap=True)
    return _finish(bm, name, material, loc, rot, scale, smooth="keep")


def add_raw(name, verts, faces, material, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0),
            scale=(1.0, 1.0, 1.0), smooth=False, recalc=True):
    """Arbitrary mesh from vertex/face lists (local coords, then transformed)."""
    bm = bmesh.new()
    vs = [bm.verts.new(Vector(v)) for v in verts]
    for f in faces:
        try:
            bm.faces.new([vs[i] for i in f])
        except ValueError:
            pass
    if recalc:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if smooth:
        for f in bm.faces:
            f.smooth = True
    return _finish(bm, name, material, loc, rot, scale, smooth="keep")


# ---------------------------------------------------------------------------
# Composite helpers
# ---------------------------------------------------------------------------

def join(objs, name, pivot=(0.0, 0.0, 0.0)):
    """Join objects into one multi-material mesh; returns the new object."""
    if not isinstance(objs, (list, tuple)):
        objs = [objs]
    bm = bmesh.new()
    mats = []
    mat_names = []
    for ob in objs:
        me = ob.data
        mapping = []
        for m in me.materials:
            if m.name not in mat_names:
                mat_names.append(m.name)
                mats.append(m)
            mapping.append(mat_names.index(m.name))
        before = len(bm.faces)
        bm.from_mesh(me)
        bm.faces.ensure_lookup_table()
        for f in bm.faces[before:]:
            mi = f.material_index
            f.material_index = mapping[mi] if mi < len(mapping) else 0
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    for ob in objs:
        if ob in _asset.objects:
            _asset.objects.remove(ob)
        _asset.pivots.pop(ob.name, None)
        _asset.groups.discard(ob.name)
        if ob.name != name:
            _asset.parents.pop(ob.name, None)
            _asset.orients.pop(ob.name, None)
        old = ob.data
        bpy.data.objects.remove(ob, do_unlink=True)
        if old.users == 0:
            bpy.data.meshes.remove(old)
    nob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(nob)
    _asset.objects.append(nob)
    _asset.pivots[nob.name] = tuple(pivot)
    return nob


def set_pivot(ob, pivot):
    _asset.pivots[ob.name] = tuple(pivot)
    return ob


def _node_name(ob_or_name):
    return ob_or_name if isinstance(ob_or_name, str) else ob_or_name.name


def parent_to(child, parent):
    """Declare `child` as a glTF child node of `parent` (both objects or node names).

    Pivots stay world-space: the exporter converts them into parent-relative local transforms.
    """
    cname, pname = _node_name(child), _node_name(parent)
    if cname == pname:
        raise ValueError("parent_to: node cannot parent itself: %s" % cname)
    _asset.parents[cname] = pname
    return child


def set_orient(ob_or_name, rot_z=0.0):
    """World orientation of a node about Blender Z (= Godot Y) in radians; identity by default.

    Mesh data stays authored in world space - finish_asset bakes the inverse rotation into the
    mesh so the node basis carries the rotation (used for reel nodes whose local Z is the spin axis).
    """
    _asset.orients[_node_name(ob_or_name)] = float(rot_z)
    return ob_or_name


def add_group(name, pivot=(0.0, 0.0, 0.0)):
    """Create an empty group node (exported as a Node3D with no mesh) at world `pivot`."""
    ob = bpy.data.objects.new(name, None)
    ob.empty_display_size = 0.15
    bpy.context.scene.collection.objects.link(ob)
    _asset.objects.append(ob)
    _asset.pivots[name] = tuple(pivot)
    _asset.groups.add(name)
    return ob


def bolts(name, positions, normal_axis="Z", radius=0.018, height=0.014, material="M_Steel_Light",
          sides=6):
    """Small hex bolt heads at world positions, extruded along normal_axis."""
    rots = {"Z": (0.0, 0.0, 0.0), "Y": (-PI * 0.5, 0.0, 0.0), "X": (0.0, PI * 0.5, 0.0)}
    made = []
    for i, p in enumerate(positions):
        made.append(add_cyl(f"{name}_{i}", radius, height, p, material, rot=rots[normal_axis],
                            segs=sides, radius_top=radius * 0.72, bevel=0.0))
    # Join into a single object and return it so callers can append it to their parts list.
    return join(made, name)


def add_grille(name, loc, size, material, rot=(0.0, 0.0, 0.0), slats=6, frame_mat=None,
               frame_thickness=0.02, depth=0.03):
    """Vent grille facing local +Y... built as flat bars in local XY plane, depth along local Z.
    size=(width along X, height along Y)."""
    parts = []
    w, h = size
    base = add_box(name + "_Back", (w, h, depth * 0.5), (0, 0, 0), "M_Black", bevel=0.004)
    parts.append(base)
    for i in range(slats):
        t = (i + 0.5) / slats
        y = -h * 0.5 + t * h
        parts.append(add_box(f"{name}_Slat{i}", (w * 0.92, h / slats * 0.55, depth * 0.35),
                             (0.0, y, depth * 0.28), material, bevel=0.004))
    # Note: slats are horizontal bars (layered along Y) protruding forward (+Z local).
    if frame_mat is not None:
        ft = frame_thickness
        for sx in (-1.0, 1.0):
            parts.append(add_box(f"{name}_RailV{sx}", (ft, h + ft, depth), (sx * (w * 0.5), 0.0, depth * 0.35),
                                 frame_mat, bevel=0.006))
        for sy in (-1.0, 1.0):
            parts.append(add_box(f"{name}_RailH{sy}", (w + ft, ft, depth), (0.0, sy * (h * 0.5), depth * 0.35),
                                 frame_mat, bevel=0.006))
    for p in parts:
        _bake_local(p, loc, rot)
    return join(parts, name)


def _bake_local(ob, loc, rot):
    """Bake an extra rigid transform into an existing object's mesh (world coords)."""
    me = ob.data
    me.transform(_xform(loc, rot, (1.0, 1.0, 1.0)))
    return ob


def bake_local(ob, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0)):
    ob.data.transform(_xform(loc, rot, scale))
    return ob


def bake_group(objs, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0)):
    m = _xform(loc, rot, scale)
    for ob in objs:
        ob.data.transform(m)
    return objs


# ---------------------------------------------------------------------------
# Bunker weathering helpers (moss / lichen / rust / grime / puddles)
# ---------------------------------------------------------------------------
import random as _random  # noqa: E402


def add_clump(name, loc, size, mat="M_Moss", seed=0, rot=(0.0, 0.0, 0.0), blobs=3, subdiv=1):
    """Irregular low-poly weathering clump (moss, lichen, rust patch, grime). size=(sx,sy,sz)."""
    rnd = _random.Random(seed)
    sx, sy, sz = size
    parts = []
    for i in range(blobs):
        f = 1.0 if i == 0 else rnd.uniform(0.42, 0.7)
        ox = 0.0 if i == 0 else rnd.uniform(-sx * 0.55, sx * 0.55)
        oy = 0.0 if i == 0 else rnd.uniform(-sy * 0.55, sy * 0.55)
        oz = 0.0 if i == 0 else rnd.uniform(-sz * 0.14, sz * 0.1)
        parts.append(add_sphere(
            f"{name}_{i}", 1.0, (loc[0] + ox, loc[1] + oy, loc[2] + oz), mat,
            scale=(sx * f * 0.5, sy * f * 0.5, sz * f * 0.5),
            rot=(rot[0], rot[1], rot[2] + (0.0 if i == 0 else rnd.uniform(-0.5, 0.5))), subdiv=subdiv))
    return join(parts, name)


def add_moss(name, loc, size, mat="M_Moss", seed=0, rot=(0.0, 0.0, 0.0), blobs=4, subdiv=1):
    return add_clump(name, loc, size, mat, seed, rot, blobs, subdiv)


def add_puddle(name, loc, rx, ry, mat="M_Puddle", seed=0, sides=14, rot_z=0.0):
    """Flat irregular puddle polygon lying in the XY plane at loc (single ngon, facing +Z)."""
    rnd = _random.Random(seed)
    ca, sa = math.cos(rot_z), math.sin(rot_z)
    verts = []
    for k in range(sides):
        a = TAU * k / sides + rnd.uniform(-0.16, 0.16)
        r = 1.0 + rnd.uniform(-0.24, 0.24)
        x = math.cos(a) * rx * r
        y = math.sin(a) * ry * r
        verts.append((loc[0] + x * ca - y * sa, loc[1] + x * sa + y * ca, loc[2]))
    return add_raw(name, verts, [tuple(range(sides))], mat, recalc=False)


def add_streak(name, top, length, width=0.05, thick=0.025, mat="M_Rust", seed=0):
    """Vertical drip stain running down from `top` (front-facing solids: thick along Y)."""
    rnd = _random.Random(seed)
    parts = []
    parts.append(add_sphere(f"{name}_head", 1.0, (top[0], top[1], top[2] - length * 0.07), mat,
                            scale=(width * 0.62, thick, length * 0.14), subdiv=1))
    parts.append(add_box(f"{name}_stem", (width * 0.56, thick, length * 0.80),
                         (top[0] + rnd.uniform(-width * 0.12, width * 0.12), top[1], top[2] - length * 0.50),
                         mat, bevel=thick * 0.35))
    parts.append(add_sphere(f"{name}_tip", 1.0, (top[0], top[1], top[2] - length * 0.93), mat,
                            scale=(width * 0.36, thick * 0.8, length * 0.11), subdiv=1))
    return join(parts, name)


# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------

GODOT_FROM_BLENDER_ROT = None  # documentation only: glTF Y-up conversion


def _bl_to_godot(v):
    return (round(v.x, 4), round(v.z, 4), round(-v.y, 4))


def finish_asset(export=True, out_dir=None):
    """Apply pivots, export GLB (if export=True) and return stats dict."""
    if _asset is None:
        raise RuntimeError("No active asset")
    out_dir = out_dir or MODELS_DIR
    os.makedirs(out_dir, exist_ok=True)
    objs = list(_asset.objects)
    if not objs:
        raise RuntimeError(f"Asset {_asset.id} has no objects")
    byname = {ob.name: ob for ob in objs}
    # ---- world matrices: W = T(pivot) @ Rz(orient); mesh data is authored in world space ----
    world = {}
    pivs = {}
    for ob in objs:
        pivot = Vector(_asset.pivots.get(ob.name, (0.0, 0.0, 0.0)))
        rz = float(_asset.orients.get(ob.name, 0.0))
        rot = Matrix.Rotation(rz, 4, "Z") if abs(rz) > 1e-9 else Matrix.Identity(4)
        pivs[ob.name] = pivot
        world[ob.name] = Matrix.Translation(pivot) @ rot
    parent_of = {}
    children = {ob.name: [] for ob in objs}
    for ob in objs:
        par = _asset.parents.get(ob.name)
        if par and par in byname and par != ob.name:
            parent_of[ob.name] = par
            children[par].append(ob.name)
    # guard against parent cycles
    for nm in list(parent_of.keys()):
        seen = {nm}
        cur = parent_of.get(nm)
        while cur:
            if cur in seen:
                raise RuntimeError(f"parent cycle in {_asset.id} at {nm}")
            seen.add(cur)
            cur = parent_of.get(cur)
    # ---- bake inverse world transform into mesh data, then set local transforms ----
    for ob in objs:
        if ob.type == "MESH":
            ob.data.transform(world[ob.name].inverted())
    for ob in objs:
        ob.parent = None
        ob.matrix_parent_inverse = Matrix.Identity(4)
        ob.rotation_mode = "XYZ"
    for ob in objs:
        par = parent_of.get(ob.name)
        if par:
            ob.parent = byname[par]
            ob.matrix_parent_inverse = Matrix.Identity(4)
    for ob in objs:
        par = parent_of.get(ob.name)
        if par:
            local = world[par].inverted() @ world[ob.name]
            loc, rot_q, _scl = local.decompose()
            ob.location = loc
            ob.rotation_euler = rot_q.to_euler("XYZ")
        else:
            loc, rot_q, _scl = world[ob.name].decompose()
            ob.location = loc
            ob.rotation_euler = rot_q.to_euler("XYZ")
    bpy.context.view_layer.update()

    stats = {
        "id": _asset.id, "file": f"assets/models/{_asset.id}.glb",
        "tris": 0, "verts": 0, "objects": [], "materials": [],
        "origin": "pivot of top-level nodes; see objects[].pivot (Godot coords)",
        "hierarchy": "objects[].parent gives the glTF parent node (None = root child); objects[].pivot_godot is the WORLD pivot",
        "meta": dict(_asset.meta),
        "size_bytes": 0,
    }
    gmin = [1e9, 1e9, 1e9]
    gmax = [-1e9, -1e9, -1e9]
    all_mats = []
    own = {}
    for ob in objs:
        if ob.type != "MESH":
            own[ob.name] = None
            continue
        me = ob.data
        me.calc_loop_triangles()
        tris = len(me.loop_triangles)
        stats["tris"] += tris
        stats["verts"] += len(me.vertices)
        used = set()
        for poly in me.polygons:
            if poly.material_index < len(me.materials):
                used.add(me.materials[poly.material_index].name)
        for m in sorted(used):
            if m not in all_mats:
                all_mats.append(m)
        mw = ob.matrix_world
        omin = [1e9, 1e9, 1e9]
        omax = [-1e9, -1e9, -1e9]
        for v in me.vertices:
            w = mw @ v.co
            for k in range(3):
                omin[k] = min(omin[k], w[k])
                omax[k] = max(omax[k], w[k])
        # Blender (x,y,z) -> Godot (x,z,-y)
        g_omin = [omin[0], omin[2], -omax[1]]
        g_omax = [omax[0], omax[2], -omin[1]]
        for k in range(3):
            gmin[k] = min(gmin[k], g_omin[k])
            gmax[k] = max(gmax[k], g_omax[k])
        own[ob.name] = (tris, len(me.vertices), used, g_omin, g_omax)
    # aggregate subtree tris / bounds (bottom-up over the hierarchy)
    sub_tris = {}
    sub_bounds = {}

    def _subtree(name):
        if name in sub_bounds:
            return sub_tris[name][0], sub_tris[name][1], sub_bounds[name]
        tris = 0
        verts = 0
        bmin = None
        bmax = None
        if own.get(name) is not None:
            t, vc, _u, gmin_o, gmax_o = own[name]
            tris += t
            verts += vc
            bmin = list(gmin_o)
            bmax = list(gmax_o)
        for ch in children[name]:
            ct, cv, cb = _subtree(ch)
            tris += ct
            verts += cv
            if cb is not None:
                if bmin is None:
                    bmin, bmax = list(cb[0]), list(cb[1])
                else:
                    for k in range(3):
                        bmin[k] = min(bmin[k], cb[0][k])
                        bmax[k] = max(bmax[k], cb[1][k])
        sub_tris[name] = (tris, verts)
        sub_bounds[name] = None if bmin is None else (bmin, bmax)
        return tris, verts, sub_bounds[name]

    for ob in objs:
        _subtree(ob.name)
    for ob in objs:
        piv = pivs[ob.name]
        entry = {
            "name": ob.name,
            "kind": "group" if own.get(ob.name) is None else "mesh",
            "parent": parent_of.get(ob.name),
            "children": list(children[ob.name]),
            "tris": own[ob.name][0] if own.get(ob.name) is not None else 0,
            "subtree_tris": sub_tris[ob.name][0],
            "verts": own[ob.name][1] if own.get(ob.name) is not None else 0,
            "pivot_godot": _bl_to_godot(Vector(piv)),
            "orient_z_deg": round(math.degrees(_asset.orients.get(ob.name, 0.0)), 3),
            "materials": sorted(own[ob.name][2]) if own.get(ob.name) is not None else [],
        }
        sb = sub_bounds.get(ob.name)
        if own.get(ob.name) is not None:
            entry["bounds_godot_min"] = [round(x, 3) for x in own[ob.name][3]]
            entry["bounds_godot_max"] = [round(x, 3) for x in own[ob.name][4]]
        if sb is not None:
            entry["subtree_bounds_godot_min"] = [round(x, 3) for x in sb[0]]
            entry["subtree_bounds_godot_max"] = [round(x, 3) for x in sb[1]]
        stats["objects"].append({
            k: entry[k] for k in ("name", "kind", "parent", "children", "tris", "subtree_tris", "verts",
                                  "pivot_godot", "orient_z_deg", "materials", "bounds_godot_min",
                                  "bounds_godot_max", "subtree_bounds_godot_min", "subtree_bounds_godot_max")
            if k in entry
        })
    stats["materials"] = all_mats
    stats["bounds_godot"] = {
        "min": [round(x, 3) for x in gmin],
        "max": [round(x, 3) for x in gmax],
        "size": [round(gmax[k] - gmin[k], 3) for k in range(3)],
    }
    if export:
        fp = os.path.join(out_dir, f"{_asset.id}.glb")
        bpy.ops.object.select_all(action="DESELECT")
        for ob in objs:
            ob.select_set(True)
        active = next((o for o in objs if o.type == "MESH"), objs[0])
        bpy.context.view_layer.objects.active = active
        bpy.ops.export_scene.gltf(
            filepath=fp, export_format="GLB", use_selection=True, export_apply=True,
            export_yup=True, export_materials="EXPORT", export_image_format="NONE",
            export_texcoords=False, export_normals=True, export_tangents=False,
            export_cameras=False, export_lights=False, export_extras=False,
            export_animations=False, export_skins=False, export_morph=False,
            export_vertex_color="NONE", export_attributes=False,
        )
        _fix_low_emissive_strength(fp)
    stats["size_bytes"] = os.path.getsize(fp)
    return stats


def _fix_low_emissive_strength(glb_path):
    """Keep sub-1 emission strengths native: Blender's glTF exporter folds an Emission Strength < 1
    into emissiveFactor (core glTF has no strength < 1), which makes Godot import energy = 1.0 with a
    dimmed colour. Rewrite those materials to full-colour emissiveFactor + KHR_materials_emissive_strength
    so the runtime sees emission_energy_multiplier == the authored strength (e.g. E_Gloam 0.15) and can
    drive it up (e.g. to ~2.8 on reveal). Rendering is identical; only the split between colour and
    multiplier changes. Materials with strength >= 1 already export with the extension."""
    strengths = {}
    for m in bpy.data.materials:
        if not m.use_nodes:
            continue
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf is None:
            continue
        try:
            st = float(bsdf.inputs["Emission Strength"].default_value)
            col = bsdf.inputs["Emission Color"].default_value
        except Exception:
            continue
        if 1e-4 < st < 1.0 and (col[0] + col[1] + col[2]) > 1e-6:
            strengths[m.name] = (st, (float(col[0]), float(col[1]), float(col[2])))
    if not strengths:
        return
    with open(glb_path, "rb") as fh:
        blob = fh.read()
    if len(blob) < 20 or blob[:4] != b"glTF":
        return
    version, _total = struct.unpack_from("<II", blob, 4)
    jlen, jtype = struct.unpack_from("<II", blob, 12)
    if jtype != 0x4E4F534A:
        return
    doc = json.loads(blob[20:20 + jlen].decode("utf-8"))
    rest = blob[20 + jlen:]
    changed = False
    for mat in doc.get("materials", []):
        nm = mat.get("name", "")
        if nm not in strengths:
            continue
        st, col = strengths[nm]
        scale = max(1.0, max(col))
        mat["emissiveFactor"] = [round(c / scale, 6) for c in col]
        exts = mat.setdefault("extensions", {})
        exts["KHR_materials_emissive_strength"] = {"emissiveStrength": round(st * scale, 6)}
        changed = True
    if not changed:
        return
    used = doc.setdefault("extensionsUsed", [])
    if "KHR_materials_emissive_strength" not in used:
        used.append("KHR_materials_emissive_strength")
    jb = json.dumps(doc, separators=(",", ":")).encode("utf-8")
    while len(jb) % 4:
        jb += b" "
    total = 12 + 8 + len(jb) + len(rest)
    out = b"glTF" + struct.pack("<II", version, total) + struct.pack("<II", len(jb), 0x4E4F534A) + jb + rest
    with open(glb_path, "wb") as fh:
        fh.write(out)


def merge_manifest(stats_by_id):
    """Merge stats into tools/art/asset_manifest.json (sorted by id)."""
    existing = {}
    if os.path.exists(MANIFEST_PATH):
        try:
            with open(MANIFEST_PATH, "r", encoding="utf-8") as fh:
                existing = json.load(fh)
        except Exception:
            existing = {}
    assets = existing.get("assets", {})
    assets.update(stats_by_id)
    out = {
        "generator": "tools/art/build_all.py",
        "conventions": {
            "units": "meters",
            "godot_axes": "+Y up, models face -Z, origin at documented pivot (feet/base unless noted)",
            "materials": "Principled BSDF -> glTF metallic/roughness/emission",
        },
        "assets": {k: assets[k] for k in sorted(assets)},
    }
    with open(MANIFEST_PATH, "w", encoding="utf-8") as fh:
        json.dump(out, fh, indent=1)
    return out
