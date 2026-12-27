"""Render low-key, dark previews of the Echo Descent art pack (Blender 4.2, headless).

Mood: abandoned Cold-War bunker -> near-black studio, wet grimy floor, moss/rust,
one weak flashlight-like pool of light, dim cyan/amber practical rims, fog glow.

Usage:
  blender -b --factory-startup -P tools/art/render_previews.py
  blender -b --factory-startup -P tools/art/render_previews.py -- characters enemies

Cycles CPU, 1440x810 (<=1600 px), PNG -> assets/previews/.
"""
import math
import os
import random
import sys
import time

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
MODELS = os.path.join(REPO, "assets", "models")
OUT = os.path.join(REPO, "assets", "previews")

RES = (1440, 810)
SAMPLES = 64


# ---------------------------------------------------------------------------
# Studio framework
# ---------------------------------------------------------------------------

def _mat(name, base, metallic=0.0, roughness=0.5, emission=None, strength=0.0, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*base, 1.0)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = roughness
    if emission:
        b.inputs["Emission Color"].default_value = (*emission, 1.0)
        b.inputs["Emission Strength"].default_value = strength
    if alpha < 1.0:
        b.inputs["Alpha"].default_value = alpha
        m.blend_method = "BLEND"
    return m


def setup_scene(world_color=(0.0012, 0.0016, 0.0015), strength=0.35, floor=True, floor_kind="wet",
                samples=SAMPLES, res=RES, exposure=-0.15, glare_mix=-0.55):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_adaptive_sampling = True
    sc.cycles.adaptive_threshold = 0.06
    sc.cycles.use_denoising = True
    try:
        sc.cycles.denoiser = "OPENIMAGEDENOISE"
    except Exception:
        pass
    sc.cycles.max_bounces = 5
    sc.cycles.diffuse_bounces = 2
    sc.cycles.glossy_bounces = 3
    sc.cycles.transmission_bounces = 4
    sc.cycles.transparent_max_bounces = 8
    sc.cycles.volume_bounces = 0
    sc.render.resolution_x = res[0]
    sc.render.resolution_y = res[1]
    sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGB"
    sc.render.image_settings.compression = 75
    sc.render.threads_mode = "AUTO"
    try:
        sc.view_settings.view_transform = "AgX"
        sc.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    sc.view_settings.exposure = exposure
    w = bpy.data.worlds.new("PreviewWorld")
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (*world_color, 1.0)
    bg.inputs["Strength"].default_value = strength
    sc.world = w
    # Compositor: restrained fog-glow bloom only (keeps the darkness)
    sc.use_nodes = True
    tree = sc.node_tree
    for n in list(tree.nodes):
        tree.nodes.remove(n)
    rl = tree.nodes.new("CompositorNodeRLayers")
    glare = tree.nodes.new("CompositorNodeGlare")
    try:
        glare.glare_type = "FOG_GLOW"
        glare.quality = "HIGH"
        glare.threshold = 1.1
        glare.size = 7
        glare.mix = glare_mix
    except Exception:
        pass
    comp = tree.nodes.new("CompositorNodeComposite")
    tree.links.new(rl.outputs["Image"], glare.inputs["Image"])
    tree.links.new(glare.outputs["Image"], comp.inputs["Image"])

    if floor:
        if floor_kind == "wet":
            fm = _mat("StudioFloorWet", (0.045, 0.05, 0.046), 0.12, 0.42)
        elif floor_kind == "dry":
            fm = _mat("StudioFloorDry", (0.085, 0.088, 0.078), 0.02, 0.88)
        else:
            fm = _mat("StudioFloor", (0.07, 0.072, 0.062), 0.05, 0.8)
        bpy.ops.mesh.primitive_plane_add(size=60.0, location=(0.0, 0.0, 0.0))
        fl = bpy.context.active_object
        fl.name = "StudioFloor"
        fl.data.materials.append(fm)
    return sc


def look_at(obj, target):
    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def add_camera(loc, target, lens=50.0):
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = lens
    cam_data.sensor_width = 36.0
    cam_data.clip_start = 0.05
    cam_data.clip_end = 200.0
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = Vector(loc)
    look_at(cam, target)
    bpy.context.scene.camera = cam
    return cam


def add_area(name, loc, target, color, energy, size=2.0, size_y=None):
    ld = bpy.data.lights.new(name, type="AREA")
    ld.color = color
    ld.energy = energy
    if size_y is not None:
        ld.shape = "RECTANGLE"
        ld.size = size
        ld.size_y = size_y
    else:
        ld.size = size
    ob = bpy.data.objects.new(name, ld)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = Vector(loc)
    look_at(ob, target)
    return ob


def add_spot(name, loc, target, color, energy, angle_deg=40.0, blend=0.55, radius=0.08):
    ld = bpy.data.lights.new(name, type="SPOT")
    ld.color = color
    ld.energy = energy
    ld.spot_size = math.radians(angle_deg)
    ld.spot_blend = blend
    ld.shadow_soft_size = radius
    ob = bpy.data.objects.new(name, ld)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = Vector(loc)
    look_at(ob, target)
    return ob


def add_point(name, loc, color, energy, radius=0.08):
    ld = bpy.data.lights.new(name, type="POINT")
    ld.color = color
    ld.energy = energy
    ld.shadow_soft_size = radius
    ob = bpy.data.objects.new(name, ld)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = Vector(loc)
    return ob


def add_volume_haze(density=0.03, color=(0.55, 0.62, 0.55), center=(0.0, 2.7, 1.4), size=(2.3, 4.6, 2.8)):
    """Finite homogeneous fog box placed AHEAD of the camera (never enclosing it) so light shafts and
    pools catch haze without greying out the whole frame."""
    m = bpy.data.materials.new("HazeVolume")
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    vol = nt.nodes.new("ShaderNodeVolumeScatter")
    vol.inputs["Color"].default_value = (*color, 1.0)
    vol.inputs["Density"].default_value = density
    vol.inputs["Anisotropy"].default_value = 0.45
    nt.links.new(vol.outputs["Volume"], out.inputs["Volume"])
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=center)
    ob = bpy.context.active_object
    ob.name = "HazeVolume"
    ob.scale = size
    ob.data.materials.append(m)
    ob.visible_shadow = False
    return ob


def scatter_floor_dressing(seed=1, puddles=(), mosses=()):
    """puddles: [(x, y, rx, ry)]; mosses: [(x, y, sx, sy, sz)] in Blender coords (floor z=0)."""
    if puddles:
        pm = _mat("PreviewPuddle", (0.032, 0.04, 0.037), 0.05, 0.12)
        for i, (x, y, rx, ry) in enumerate(puddles):
            bpy.ops.mesh.primitive_circle_add(vertices=22, radius=1.0, fill_type="NGON", location=(x, y, 0.004))
            ob = bpy.context.active_object
            ob.name = f"Puddle{i}"
            ob.scale = (rx, ry, 1.0)
            ob.data.materials.append(pm)
    if mosses:
        mm = _mat("PreviewMoss", (0.075, 0.115, 0.045), 0.0, 0.96)
        ml = _mat("PreviewLichen", (0.24, 0.28, 0.16), 0.0, 0.96)
        rnd = random.Random(seed)
        for i, (x, y, sx, sy, sz) in enumerate(mosses):
            sx, sy, sz = sx * 0.8, sy * 0.8, sz * 0.70
            for k in range(4):
                f = 1.0 if k == 0 else rnd.uniform(0.4, 0.65)
                ox = 0.0 if k == 0 else rnd.uniform(-sx * 0.55, sx * 0.55)
                oy = 0.0 if k == 0 else rnd.uniform(-sy * 0.55, sy * 0.55)
                bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=1.0,
                                                      location=(x + ox, y + oy, sz * 0.16))
                ob = bpy.context.active_object
                ob.name = f"Moss{i}_{k}"
                ob.scale = (sx * 0.5 * f, sy * 0.5 * f, sz * 0.42 * f)
                ob.data.materials.append(mm if (i + k) % 3 else ml)


def _base_name(obj_or_mat):
    n = obj_or_mat if isinstance(obj_or_mat, str) else (obj_or_mat.name if hasattr(obj_or_mat, "name") else obj_or_mat)
    return n.split(".")[0]


def import_glb(asset_id, loc=(0.0, 0.0, 0.0), rot_z=0.0, rot=(0.0, 0.0, 0.0), scale=1.0,
               tint=None, hide=(), emissive=None, dim=None, suffix=""):
    """Import an asset GLB, parent it to a holder. tint/dim/emissive only touch THIS import's mats."""
    fp = os.path.join(MODELS, f"{asset_id}.glb")
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=fp)
    new = [o for o in bpy.data.objects if o not in before]
    holder = bpy.data.objects.new(f"Holder_{asset_id}{suffix}", None)
    bpy.context.scene.collection.objects.link(holder)
    holder.location = Vector(loc)
    holder.rotation_euler = (rot[0], rot[1], rot[2] + rot_z)
    holder.scale = (scale, scale, scale)
    roots = [o for o in new if o.parent is None or o.parent not in new]
    for o in roots:
        o.parent = holder
    for h in hide:
        for o in new:
            if _base_name(o) == h or (h.endswith("*") and _base_name(o).startswith(h[:-1])):
                o.hide_render = True
    seen = set()
    for o in new:
        if o.type != "MESH":
            continue
        for m in o.data.materials:
            if m is None or m.name in seen:
                continue
            seen.add(m.name)
            bn = _base_name(m)
            b = m.node_tree.nodes.get("Principled BSDF") if m.use_nodes else None
            if b is None:
                continue
            if tint and bn in tint:
                b.inputs["Base Color"].default_value = (*tint[bn], 1.0)
            if emissive and bn in emissive:
                col, strength = emissive[bn]
                b.inputs["Emission Color"].default_value = (*col, 1.0)
                b.inputs["Emission Strength"].default_value = strength
            if dim and bn in dim:
                b.inputs["Emission Strength"].default_value *= dim[bn]
    return holder, new


def add_box_prim(name, loc, size, mat, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = size
    ob.data.materials.append(mat)
    return ob


def add_cyl_prim(name, loc, radius, depth, mat, rot=(0.0, 0.0, 0.0), verts=16):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc, rotation=rot)
    ob = bpy.context.active_object
    ob.name = name
    ob.data.materials.append(mat)
    return ob


def render(name, samples=None):
    sc = bpy.context.scene
    if samples:
        sc.cycles.samples = samples
    os.makedirs(OUT, exist_ok=True)
    fp = os.path.join(OUT, name + ".png")
    sc.render.filepath = fp
    t0 = time.time()
    bpy.ops.render.render(write_still=True)
    print(f"[preview] {name}.png  {time.time() - t0:.1f}s  {os.path.getsize(fp) // 1024} KB")


# ---------------------------------------------------------------------------
# Preview scenes (low-key bunker mood)
# ---------------------------------------------------------------------------

ALL_VISORS = ["operator_visor_standard", "operator_visor_split", "operator_visor_halo", "operator_visor_veteran"]


def _tint_ops(base, dark):
    return {"Suit_Base": base, "Suit_Dark": dark}


def _visor_emissive(style, strength=1.0):
    e = {
        "standard": {"VisorGlow": ((0.24, 0.72, 0.68), 1.15)},
        "split": {"VisorGlow_A": ((0.95, 0.52, 0.14), 1.2), "VisorGlow_B": ((0.20, 0.66, 0.64), 1.2)},
        "halo": {"VisorGlow": ((0.92, 0.76, 0.42), 1.2)},
        "veteran": {"VisorGlow": ((0.92, 0.32, 0.14), 1.25)},
    }[style]
    return {k: (v[0], v[1] * strength) for k, v in e.items()}


def scene_characters():
    setup_scene(exposure=-0.1)
    scatter_floor_dressing(
        puddles=[(-1.5, 0.7, 0.9, 0.45), (1.8, 0.3, 0.7, 0.4), (0.2, 1.0, 0.6, 0.3)],
        mosses=[(-2.8, 0.3, 0.6, 0.4, 0.16), (2.9, 0.9, 0.5, 0.4, 0.14), (0.0, -0.9, 0.5, 0.3, 0.1), (-0.1, 1.15, 0.4, 0.3, 0.09)])
    # old autonomous recon robot chassis paint variants: field grey-blue, olive drab, khaki/sand, oxide red-brown
    variants = [
        ("standard", _tint_ops((0.26, 0.35, 0.40), (0.12, 0.16, 0.19))),
        ("split", _tint_ops((0.30, 0.31, 0.18), (0.14, 0.15, 0.09))),
        ("halo", _tint_ops((0.42, 0.36, 0.25), (0.20, 0.17, 0.12))),
        ("veteran", _tint_ops((0.36, 0.16, 0.12), (0.17, 0.075, 0.06))),
    ]
    xs = [-2.25, -0.75, 0.75, 2.25]
    for (style, tint), x, ry in zip(variants, xs, [0.22, 0.06, -0.06, -0.22]):
        keep = f"operator_visor_{style}"
        hide = [v for v in ALL_VISORS if v != keep]
        import_glb("operator_body", loc=(x, 0.0, 0.0), rot_z=ry, tint=tint, emissive=_visor_emissive(style), hide=hide)
    # dim failing practicals + one narrow warm "flashlight" pool raking across the line-up
    add_spot("FlashPool", (-2.2, 4.2, 3.0), (0.0, 0.0, 1.0), (1.0, 0.82, 0.62), 380.0, 52.0, 0.8, 0.2)
    add_area("RimTealL", (-3.4, -2.4, 2.6), (-0.6, 0.0, 1.2), (0.30, 0.62, 0.58), 260.0, 1.2)
    add_area("RimAmberR", (3.6, -2.2, 2.2), (0.8, 0.0, 1.1), (0.95, 0.50, 0.16), 230.0, 1.2)
    add_area("RimDimTop", (0.0, 1.2, 4.4), (0.0, 0.0, 1.0), (0.62, 0.68, 0.60), 55.0, 2.0)
    add_camera((0.0, 7.6, 1.4), (0.0, 0.0, 1.05), lens=42.0)
    render("preview_characters")


def scene_operator_back():
    """Rear three-quarter hero shot of the old recon robots: recorder / radio transmitter packs
    (tape reels, signal meter, cartridge slot, hazard stencil, whip antenna), webbing straps and
    weathered armour with the chest lamp glow spilling round the chassis edges."""
    setup_scene(world_color=(0.0012, 0.0016, 0.0015), floor_kind="wet", exposure=-0.05, glare_mix=-0.5)
    scatter_floor_dressing(
        puddles=[(-1.4, 1.5, 1.0, 0.45), (0.8, 1.2, 0.9, 0.40), (2.0, 0.9, 0.7, 0.35)],
        mosses=[(-2.7, 0.9, 0.6, 0.45, 0.16), (2.6, 1.1, 0.5, 0.4, 0.14), (-0.2, 1.7, 0.5, 0.35, 0.11), (1.3, 0.5, 0.5, 0.35, 0.11)])
    # dark wet bunker wall behind the camera side so the lit backs read against deep shadow
    wall = _mat("OpBackWall", (0.062, 0.066, 0.058), 0.08, 0.9)
    add_box_prim("OpBackWall", (0.0, -1.35, 2.2), (14.0, 0.3, 4.6), wall)
    add_box_prim("OpBackDado", (0.0, -1.19, 0.9), (14.0, 0.06, 0.9), _mat("OpBackDadoM", (0.10, 0.13, 0.115), 0.15, 0.84))
    # main unit: back three-quarter view (field grey-blue paint, split optics hidden behind head) — pack faces camera
    import_glb("operator_body", loc=(0.42, 0.02, 0.0), rot_z=math.pi - 0.52,
               tint=_tint_ops((0.26, 0.35, 0.40), (0.12, 0.16, 0.19)),
               emissive=_visor_emissive("standard"),
               hide=["operator_visor_split", "operator_visor_halo", "operator_visor_veteran"])
    # second unit further back-left, olive-drab chassis, turned the other way
    import_glb("operator_body", loc=(-1.42, 0.55, 0.0), rot_z=math.pi + 0.30, scale=0.97,
               tint=_tint_ops((0.30, 0.31, 0.18), (0.14, 0.15, 0.09)),
               emissive=_visor_emissive("halo"),
               hide=["operator_visor_standard", "operator_visor_split", "operator_visor_veteran"])
    # one warm work-lamp pool raking the main recorder pack, cool teal rim, faint amber edge
    add_spot("PackPool", (1.2, 4.9, 3.1), (0.30, 0.25, 1.22), (1.0, 0.82, 0.60), 760.0, 48.0, 0.78, 0.22)
    add_spot("SecondPool", (-2.6, 4.4, 2.9), (-1.4, 0.55, 1.18), (0.70, 0.78, 0.68), 360.0, 44.0, 0.82, 0.24)
    add_area("RimTealL", (-3.4, -1.8, 2.5), (-0.9, 0.4, 1.2), (0.28, 0.60, 0.56), 320.0, 1.4)
    add_area("RimAmberR", (3.4, -2.0, 2.2), (0.9, 0.2, 1.1), (0.95, 0.50, 0.16), 280.0, 1.4)
    add_area("FillDimTop", (0.0, 1.2, 4.6), (-0.2, 0.3, 1.1), (0.58, 0.64, 0.58), 85.0, 2.4)
    add_volume_haze(0.016, (0.55, 0.60, 0.55), center=(-0.1, 1.9, 1.25), size=(5.5, 4.6, 2.6))
    add_camera((0.68, 5.10, 1.52), (-0.16, 0.30, 1.10), lens=39.0)
    render("preview_operator_back", samples=88)


def scene_enemies():
    setup_scene(world_color=(0.001, 0.0014, 0.0012), exposure=0.05, glare_mix=-0.5)
    scatter_floor_dressing(
        puddles=[(-0.6, 1.1, 1.0, 0.5), (1.4, 0.9, 0.8, 0.45)],
        mosses=[(-2.6, 0.6, 0.8, 0.6, 0.18), (2.5, 1.0, 0.7, 0.5, 0.16), (0.4, 2.0, 0.6, 0.4, 0.12), (-0.4, -0.4, 0.5, 0.4, 0.1)])
    # Roster lineup (screen left -> right, i.e. Blender +X -> -X): The Tympanum blind acoustic
    # Listener (blooming ear-drum dish + tuning forks + mantis forelimbs), the Mimic tell prop
    # floating between the front pair, the sighted Watcher, the Gloam (gaunt darkness stalker, eyes
    # lit as if caught by the chest lamp) and the Lurker crawler.
    import_glb("enemy_listener", loc=(2.22, 0.36, 0.0), rot_z=0.20)
    import_glb("enemy_watcher", loc=(0.90, 0.46, 0.0), rot_z=-0.10)
    import_glb("enemy_gloam", loc=(-0.38, 0.34, 0.0), rot_z=0.10,
               emissive={"E_Gloam": ((0.80, 0.90, 0.82), 2.4)})
    import_glb("enemy_lurker", loc=(-1.95, 0.58, 0.0), rot_z=-0.50, dim={"Eye_Violet": 0.95})
    import_glb("mimic_tell_eye", loc=(1.56, 1.62, 1.30), rot_z=-0.08, scale=0.98, rot=(0.06, 0.0, 0.0),
               dim={"VisorGlow": 0.4, "M_Glass": 1.0, "E_Amber": 0.6})
    # near-black keep: one weak cold pool from high front-left, a little warm bounce, sickly rims
    add_spot("WeakTorch", (1.45, 4.9, 2.9), (0.05, 0.4, 0.85), (0.82, 0.84, 0.74), 430.0, 48.0, 0.85, 0.22)
    add_area("BounceWarm", (0.9, 3.8, 1.2), (0.1, 0.3, 0.7), (0.95, 0.76, 0.56), 60.0, 2.0)
    add_area("RimTeal", (-3.2, -2.0, 2.3), (-0.7, 0.2, 1.2), (0.24, 0.62, 0.58), 190.0, 1.0)
    add_area("RimBile", (0.4, -2.2, 1.1), (0.0, 0.3, 0.9), (0.34, 0.68, 0.30), 60.0, 1.0)
    add_area("RimViolet", (3.2, -1.4, 1.4), (0.6, 0.5, 1.0), (0.50, 0.24, 0.68), 140.0, 1.0)
    add_point("MimicGlint", (1.30, 2.2, 1.20), (0.62, 0.30, 0.74), 5.0, 0.06)
    add_camera((0.0, 7.25, 1.04), (0.0, 0.25, 0.94), lens=40.0)
    render("preview_enemies", samples=72)


def scene_gloam():
    """Hero preview: The Gloam revealed under a tight warm chest-lamp beam (1440 x 810)."""
    setup_scene(world_color=(0.0012, 0.0016, 0.0018), exposure=0.10, glare_mix=-0.55)
    scatter_floor_dressing(
        puddles=[(-0.7, 1.35, 0.85, 0.42), (1.1, 0.9, 0.55, 0.3)],
        mosses=[(-1.7, 0.8, 0.6, 0.5, 0.15), (1.5, 0.6, 0.5, 0.45, 0.13), (0.2, 2.2, 0.55, 0.4, 0.11)])
    # eyes raised to the in-game reveal level (~2.8) so the pale cluster glints under the beam
    import_glb("enemy_gloam", loc=(0.0, 0.28, 0.0), rot_z=0.10,
               emissive={"E_Gloam": ((0.80, 0.90, 0.82), 2.8)})
    # tight 24-degree warm beam from chest height in front-right (the player's lamp)
    add_spot("ChestLampBeam", (1.35, 5.1, 1.62), (-0.05, 0.35, 1.28), (1.0, 0.86, 0.64), 1250.0, 24.0, 0.55, 0.07)
    # cold rim carves the hunched silhouette out of the dark; faint amber kicker on the far side
    add_area("RimCold", (-2.9, -1.5, 2.4), (0.0, 0.22, 1.45), (0.36, 0.60, 0.68), 300.0, 1.4)
    add_area("RimAmber", (2.9, -1.3, 1.3), (0.0, 0.20, 1.05), (0.72, 0.38, 0.18), 95.0, 1.0)
    add_point("EyeGlint", (0.0, 0.95, 1.95), (0.62, 0.80, 0.72), 1.2, 0.04)
    add_camera((1.25, 5.35, 1.48), (0.0, 0.30, 1.12), lens=42.0)
    render("preview_gloam", samples=80)


def scene_terminals():
    setup_scene(exposure=0.05)
    scatter_floor_dressing(
        puddles=[(-1.2, 1.6, 1.1, 0.5), (0.9, 1.2, 1.0, 0.45), (2.2, 0.6, 0.6, 0.35)],
        mosses=[(-3.1, 1.1, 0.7, 0.5, 0.18), (1.4, 1.5, 0.6, 0.5, 0.16), (2.6, 1.2, 0.5, 0.4, 0.14), (-0.4, 1.7, 0.6, 0.35, 0.1)])
    wall = _mat("TermWall", (0.065, 0.068, 0.06), 0.08, 0.88)
    # camera sits at +Y looking -Y, so the back wall goes to negative Y behind the props
    add_box_prim("TermBackWall", (0.0, -1.45, 2.4), (14.0, 0.3, 4.8), wall)
    add_box_prim("TermWallBand", (0.0, -1.28, 1.05), (14.0, 0.05, 0.16), _mat("TermBand", (0.10, 0.13, 0.115), 0.2, 0.8))
    import_glb("terminal_hub", loc=(-2.55, 0.45, 0.0), rot_z=0.22)
    import_glb("console_coop", loc=(-1.12, 0.9, 0.0), rot_z=0.08)
    import_glb("supply_cache", loc=(0.12, 1.1, 0.0), rot_z=-0.2)
    import_glb("terminal_vending", loc=(1.32, 0.72, 0.0), rot_z=-0.15,
               emissive={"E_White": ((0.72, 0.80, 0.72), 1.8), "Screen": ((0.20, 0.66, 0.48), 1.2)})
    import_glb("tripwire_emitter", loc=(2.35, 0.65, 0.0), rot_z=-0.3, dim={"LaserLens": 0.6})
    import_glb("override_panel", loc=(2.62, -1.29, 1.18), rot_z=0.0)
    # single weak cold pool from the front-left + dim practical rims (CRT teal / amber beacon)
    add_spot("TorchPool", (-0.6, 5.4, 2.8), (-0.25, 0.9, 0.85), (0.82, 0.84, 0.74), 360.0, 66.0, 0.9, 0.25)
    add_area("RimTeal", (-3.8, -0.8, 2.6), (-1.8, 0.7, 1.0), (0.24, 0.58, 0.52), 300.0, 1.2)
    add_area("RimAmber", (3.9, -0.6, 2.3), (2.0, 0.8, 1.1), (0.92, 0.48, 0.15), 240.0, 1.2)
    add_area("FillDim", (0.6, 6.4, 3.4), (0.1, 0.9, 1.0), (0.50, 0.56, 0.52), 130.0, 2.8)
    add_camera((0.15, 9.3, 1.62), (0.32, 0.85, 1.0), lens=40.0)
    render("preview_terminals", samples=72)


def scene_airlock():
    """Rusted freight-lift bay: the arch on the left, a riveted blast door on the right, one dying
    overhead pool + teal ring / red beacon glints in thin haze."""
    setup_scene(world_color=(0.001, 0.0013, 0.0012), floor_kind="dry", exposure=0.2, glare_mix=-0.42)
    scatter_floor_dressing(
        puddles=[(-1.0, 1.5, 0.9, 0.42), (0.4, 1.9, 0.8, 0.4), (3.0, 1.5, 0.9, 0.4)],
        mosses=[(-2.5, 0.9, 0.5, 0.4, 0.16), (0.3, 0.8, 0.5, 0.4, 0.14), (4.8, 0.9, 0.5, 0.45, 0.16), (1.9, 0.8, 0.4, 0.3, 0.12)])
    wall = _mat("DioWall", (0.075, 0.078, 0.068), 0.08, 0.88)
    corr = _mat("Corrugated", (0.08, 0.082, 0.072), 0.5, 0.58)
    # concrete bunker backdrop with rusted ribs (camera at +Y looking -Y => wall behind props at -Y)
    add_box_prim("BackWall", (1.0, -1.55, 2.2), (16.0, 0.3, 4.4), wall)
    for x in (-4.0, -2.6, -0.25, 1.0, 2.25, 4.7, 5.9):
        add_box_prim(f"Rib{x}", (x, -1.36, 2.2), (0.24, 0.18, 4.4), corr)
    add_box_prim("BulkheadBand", (1.0, -1.30, 1.05), (16.0, 0.10, 0.18), _mat("BandMat", (0.10, 0.13, 0.115), 0.2, 0.8))
    # overhead pipe run above the arch
    pipe_m = _mat("PipeSteel", (0.12, 0.125, 0.115), 0.55, 0.5)
    for k, (y, z, r) in enumerate(((-0.95, 3.06, 0.06), (-1.06, 3.00, 0.04))):
        add_cyl_prim(f"OverheadPipe{k}", (1.0, y, z), r, 9.0, pipe_m, rot=(0.0, math.pi * 0.5, 0.0), verts=12)
    # props
    import_glb("elevator_arch", loc=(-1.05, 0.32, 0.0))
    import_glb("blast_door_frame", loc=(3.15, 0.32, 0.0))
    import_glb("blast_door", loc=(3.15, 0.35, 0.0))
    import_glb("override_panel", loc=(1.12, -1.39, 1.25), rot_z=0.0)
    import_glb("ceiling_light", loc=(-1.05, 1.55, 2.72), scale=1.5, dim={"E_White": 0.5})
    # light: one weak failing overhead pool, dim teal ring / red beacon / amber panel glints, thin haze
    add_spot("LiftPool", (-1.05, 1.55, 2.66), (-1.05, 0.55, 0.25), (0.72, 0.80, 0.72), 210.0, 96.0, 0.95, 0.2)
    add_spot("RedDoorPool", (3.15, 2.2, 2.75), (3.15, 0.45, 1.2), (0.86, 0.22, 0.10), 62.0, 82.0, 0.9, 0.2)
    add_point("ArchCyan", (-1.05, 0.78, 2.56), (0.22, 0.58, 0.56), 22.0, 0.25)
    add_point("PanelAmber", (0.98, 0.86, 1.42), (0.95, 0.55, 0.2), 14.0, 0.14)
    add_area("RimTeal", (-4.4, -1.2, 2.9), (-1.4, 0.4, 1.4), (0.22, 0.56, 0.52), 300.0, 1.5)
    add_area("RimRed", (0.0, -1.6, 2.3), (2.6, 0.2, 1.5), (0.85, 0.22, 0.1), 150.0, 1.4)
    add_area("FillCold", (1.4, 6.6, 3.2), (0.8, 0.4, 1.3), (0.50, 0.58, 0.6), 150.0, 2.8)
    add_camera((0.55, 8.5, 1.62), (0.85, 0.45, 1.42), lens=40.0)
    render("preview_airlock", samples=72)


def post_mat():
    return _mat("PostMatX", (0.055, 0.06, 0.05), 0.25, 0.72)


def scene_props():
    setup_scene(exposure=0.0)
    scatter_floor_dressing(
        puddles=[(-2.1, 0.9, 1.1, 0.5), (0.2, 0.8, 1.0, 0.45), (2.4, 0.7, 0.8, 0.4)],
        mosses=[(-3.6, 1.0, 0.6, 0.5, 0.18), (0.9, 0.6, 0.6, 0.4, 0.15), (1.8, 1.2, 0.6, 0.5, 0.15), (3.4, 0.6, 0.6, 0.5, 0.16)])
    import_glb("locker_bank", loc=(-3.05, 1.6, 0.0), rot_z=0.25)
    import_glb("desk_terminal", loc=(-1.55, 1.35, 0.0), rot_z=0.18)
    import_glb("server_rack", loc=(-0.15, 1.65, 0.0), rot_z=0.05, dim={"E_Cyan": 0.8, "E_Green": 0.8})
    import_glb("lab_tank", loc=(1.25, 1.6, 0.0), rot_z=-0.08)
    import_glb("bunk_bed", loc=(3.15, 1.55, 0.0), rot_z=-0.42)
    import_glb("crate_lab_a", loc=(-3.0, 0.15, 0.0), rot_z=0.35)
    import_glb("crate_lab_b", loc=(-1.9, 0.0, 0.0), rot_z=0.1)
    import_glb("crate_lab_c", loc=(-0.8, 0.25, 0.0), rot_z=-0.25)
    import_glb("barrel_hazard", loc=(0.15, 0.45, 0.0), rot_z=0.2)
    import_glb("pipe_elbow", loc=(0.86, -0.5, 0.0), rot_z=0.0)
    import_glb("vent_grate", loc=(1.95, -0.25, 0.045))
    add_box_prim("PipeWall", (2.85, 0.05, 0.82), (2.9, 0.14, 0.92), _mat("PipeWallM", (0.06, 0.065, 0.06), 0.15, 0.82))
    import_glb("wall_pipe_set", loc=(2.85, 0.18, 0.82), rot_z=0.0)
    add_spot("TorchPool", (-1.2, 5.0, 2.9), (-0.4, 0.7, 0.7), (0.82, 0.84, 0.74), 280.0, 64.0, 0.9, 0.25)
    add_area("RimTeal", (-4.2, -1.8, 2.5), (-1.6, 0.7, 0.9), (0.22, 0.56, 0.52), 170.0, 1.4)
    add_area("RimAmber", (4.2, -1.4, 2.3), (1.8, 0.7, 0.9), (0.92, 0.48, 0.15), 170.0, 1.4)
    add_area("RimGreen", (1.4, 0.6, 3.2), (1.25, 1.5, 0.9), (0.28, 0.62, 0.28), 45.0, 0.8)
    add_camera((0.05, 9.9, 2.1), (0.0, 0.7, 1.0), lens=36.0)
    render("preview_props", samples=72)


def scene_chassis_variants():
    """Lineup sheet of the three old autonomous recon-robot chassis variants (front + back view
    pairs): recon (grey-blue), bulwark Mk II (olive/brass, heavy siege frame) and searcher Mk III
    (khaki, lean scout frame with long whip antenna). Shows silhouettes, chest lamps and the
    recorder transmitter packs on the backs."""
    setup_scene(world_color=(0.0012, 0.0016, 0.0015), floor_kind="wet", exposure=-0.05, glare_mix=-0.45)
    scatter_floor_dressing(
        puddles=[(-3.4, 1.6, 1.1, 0.45), (0.2, 1.3, 1.0, 0.42), (3.4, 1.4, 1.0, 0.40)],
        mosses=[(-5.0, 1.1, 0.6, 0.45, 0.15), (5.1, 1.2, 0.6, 0.45, 0.15), (-1.2, 1.9, 0.5, 0.35, 0.11), (2.0, 1.7, 0.5, 0.35, 0.11)])
    wall = _mat("ChassisWall", (0.060, 0.064, 0.056), 0.08, 0.9)
    add_box_prim("ChassisBackWall", (0.0, -1.55, 2.3), (16.0, 0.3, 4.8), wall)
    add_box_prim("ChassisDado", (0.0, -1.38, 0.95), (16.0, 0.06, 0.9), _mat("ChassisDadoM", (0.10, 0.13, 0.115), 0.15, 0.84))

    def place(model_id, x, rot_z, style, tint, hide_back=False):
        keep = f"operator_visor_{style}"
        hide = [v for v in ALL_VISORS if v != keep]
        import_glb(model_id, loc=(x, 0.0, 0.0), rot_z=rot_z, tint=tint,
                   emissive=_visor_emissive(style), hide=hide)

    # colour stories: recon = worn field grey-blue, bulwark = old olive/brass, searcher = desert khaki
    t_recon = _tint_ops((0.26, 0.35, 0.40), (0.12, 0.16, 0.19))
    t_bulwark = _tint_ops((0.31, 0.30, 0.16), (0.15, 0.145, 0.075))
    t_searcher = _tint_ops((0.42, 0.36, 0.25), (0.20, 0.17, 0.12))
    # compact turnaround line (world +X appears left in camera; pairs front+back per chassis)
    place("operator_body", 4.05, 0.10, "standard", t_recon)
    place("operator_body", 2.55, math.pi - 0.36, "standard", t_recon)
    place("operator_body_bulwark", 1.03, 0.00, "veteran", t_bulwark)
    place("operator_body_bulwark", -0.66, math.pi + 0.34, "veteran", t_bulwark)
    place("operator_body_searcher", -2.28, -0.08, "halo", t_searcher)
    place("operator_body_searcher", -3.72, math.pi - 0.32, "halo", t_searcher)

    # studio key: three warm work-lamp pools across the line so every back pack + front lamp reads,
    # cool/amber rims behind, faint top fill
    add_spot("KeyPoolL", (3.6, 8.4, 3.8), (2.6, 0.0, 1.05), (1.0, 0.84, 0.64), 620.0, 52.0, 0.9, 0.30)
    add_spot("KeyPoolC", (0.0, 8.8, 4.0), (0.0, 0.0, 1.05), (1.0, 0.84, 0.64), 760.0, 54.0, 0.9, 0.30)
    add_spot("KeyPoolR", (-3.6, 8.4, 3.8), (-2.6, 0.0, 1.05), (0.86, 0.82, 0.68), 640.0, 52.0, 0.9, 0.30)
    add_area("RimTealL", (7.0, -2.8, 3.0), (2.4, 0.0, 1.2), (0.28, 0.60, 0.56), 520.0, 2.4)
    add_area("RimAmberR", (-7.0, -2.6, 2.8), (-2.4, 0.0, 1.2), (0.95, 0.50, 0.16), 460.0, 2.4)
    add_area("FillDimTop", (0.0, 2.0, 5.6), (0.0, 0.0, 1.1), (0.58, 0.64, 0.58), 260.0, 4.0)
    add_camera((0.0, 9.15, 1.58), (0.0, 0.0, 1.08), lens=35.0)
    render("preview_chassis_variants", samples=72)


def scene_hub():
    setup_scene(world_color=(0.001, 0.0013, 0.0012), floor_kind="dry", exposure=0.05, glare_mix=-0.5)
    scatter_floor_dressing(
        puddles=[(-1.6, 1.5, 1.0, 0.45), (0.6, 1.6, 0.9, 0.4), (2.4, 1.4, 0.8, 0.35)],
        mosses=[(-3.6, 1.0, 0.6, 0.5, 0.16), (-0.9, 0.9, 0.5, 0.4, 0.14), (1.9, 0.9, 0.5, 0.4, 0.14), (3.4, 1.2, 0.6, 0.5, 0.16)])
    wall = _mat("HubWall", (0.06, 0.064, 0.056), 0.08, 0.9)
    # camera at +Y looking -Y: cavernous bunker wall goes behind the props at -Y
    add_box_prim("HubBackWall", (0.0, -1.75, 2.3), (15.0, 0.3, 4.6), wall)
    for x in (-4.6, -2.3, 0.2, 2.4, 5.0):
        add_box_prim(f"HubPilaster{x}", (x, -1.56, 2.3), (0.34, 0.16, 4.6), _mat(f"HubPil{x}", (0.045, 0.048, 0.042), 0.25, 0.72))
    import_glb("hub_console_bank", loc=(-0.1, 0.2, 0.0), rot_z=0.0)
    import_glb("hub_signal_dish", loc=(-2.95, 0.75, 0.0), rot_z=0.55)
    import_glb("hub_generator", loc=(2.55, 0.55, 0.0), rot_z=-0.35)
    import_glb("operator_body", loc=(1.3, 1.5, 0.0), rot_z=-0.5,
               tint=_tint_ops((0.26, 0.35, 0.40), (0.12, 0.16, 0.19)), emissive=_visor_emissive("standard"),
               hide=["operator_visor_split", "operator_visor_halo", "operator_visor_veteran"])
    # dim cavernous hub: one weak pool on the console bank, localized lamp/beacon pools, low fill, haze
    add_spot("BankPool", (0.1, 2.2, 3.4), (-0.1, 0.2, 1.0), (0.74, 0.80, 0.72), 520.0, 78.0, 0.9, 0.3)
    add_spot("DishPool", (-3.3, 2.8, 3.6), (-3.0, 0.7, 1.9), (0.62, 0.74, 0.70), 300.0, 56.0, 0.9, 0.2)
    add_spot("GenPool", (3.3, 2.8, 3.3), (2.58, 0.5, 1.1), (0.95, 0.52, 0.20), 280.0, 60.0, 0.9, 0.2)
    add_area("RimTeal", (-5.0, -1.2, 3.0), (-2.0, 0.6, 1.3), (0.22, 0.54, 0.52), 420.0, 1.8)
    add_area("RimAmber", (5.0, -1.0, 2.8), (2.4, 0.5, 1.1), (0.92, 0.48, 0.15), 360.0, 1.8)
    add_area("FillDim", (0.5, 6.6, 3.8), (-0.2, 0.6, 1.2), (0.45, 0.52, 0.55), 170.0, 3.4)
    add_camera((0.25, 9.6, 2.2), (-0.1, 0.6, 1.2), lens=36.0)
    render("preview_hub", samples=72)


def scene_hub_round():
    """Hub centrepiece: 5 m ceiling-high round old-military mainframe/server - tall 3/4 view."""
    setup_scene(world_color=(0.001, 0.0014, 0.0012), floor_kind="wet", exposure=0.15, glare_mix=-0.5)
    scatter_floor_dressing(
        puddles=[(-1.9, 4.2, 1.0, 0.5), (2.4, 3.95, 0.9, 0.45), (-4.1, 1.4, 0.8, 0.4)],
        mosses=[(-3.3, 3.3, 0.55, 0.45, 0.15), (1.5, 4.35, 0.6, 0.45, 0.15), (4.1, 1.4, 0.55, 0.5, 0.15),
                (-4.3, -1.7, 0.65, 0.5, 0.16)])
    wall = _mat("HubRoundWall", (0.06, 0.064, 0.056), 0.08, 0.9)
    ceil = _mat("HubRoundCeil", (0.045, 0.048, 0.043), 0.12, 0.88)
    beam_m = _mat("HubRoundBeam", (0.038, 0.041, 0.037), 0.30, 0.70)
    # dark 5.0 m high cavernous hub shell: back wall + ceiling slab (underside exactly at 5.0 m) + ribs
    add_box_prim("HubRoundBackWall", (0.0, -4.4, 2.7), (16.0, 0.3, 5.6), wall)
    add_box_prim("HubRoundCeiling", (0.0, 0.5, 5.10), (16.0, 11.6, 0.20), ceil)
    for x in (-5.4, -2.7, 0.0, 2.7, 5.4):
        add_box_prim(f"HubRoundPilaster{x}", (x, -4.24, 2.7), (0.36, 0.18, 5.6),
                     _mat(f"HubRoundPil{x}", (0.045, 0.048, 0.042), 0.25, 0.72))
    for y in (-3.1, -0.2, 2.9):
        add_box_prim(f"HubRoundCeilBeam{y}", (0.0, y, 4.935), (15.6, 0.20, 0.13), beam_m)
    for x in (-3.3, 3.3):
        add_box_prim(f"HubRoundCeilJoist{x}", (x, 0.5, 4.94), (0.16, 10.6, 0.12), beam_m)
    import_glb("hub_round_computer", loc=(0.0, 0.0, 0.0),
               dim={"Screen": 0.95, "E_Warm": 1.0, "E_Teal": 0.85, "E_Amber": 0.85, "E_Green": 0.7,
                    "E_Red": 0.6, "E_White": 0.6})
    # low-key hub lighting: weak warm torch pool from high front-right, cool key from the left,
    # teal/amber rims from behind, low cool fill, faint warm glow near the reel/tube banks
    add_spot("RoundTorch", (-4.0, 7.3, 6.2), (0.0, 0.2, 2.35), (0.86, 0.82, 0.70), 1850.0, 54.0, 0.9, 0.35)
    add_spot("RoundKey", (5.2, 5.2, 5.1), (0.5, 0.4, 2.2), (0.58, 0.70, 0.64), 820.0, 58.0, 0.9, 0.35)
    add_area("RoundRimTeal", (5.4, -3.4, 4.6), (0.0, 0.0, 2.6), (0.22, 0.54, 0.52), 360.0, 1.8)
    add_area("RoundRimAmber", (-5.6, -3.0, 4.2), (0.0, 0.0, 2.3), (0.92, 0.50, 0.16), 360.0, 1.8)
    add_area("RoundFillDim", (0.0, 9.0, 3.2), (0.0, 0.0, 2.2), (0.42, 0.50, 0.54), 220.0, 3.6)
    add_point("RoundTapeGlow", (0.95, 1.15, 2.85), (1.0, 0.66, 0.36), 42.0, 0.25)
    add_point("RoundTapeGlowHi", (0.85, 0.85, 3.45), (1.0, 0.66, 0.36), 26.0, 0.25)
    add_point("RoundTubeGlow", (0.0, 1.05, 1.78), (1.0, 0.62, 0.30), 20.0, 0.25)
    add_camera((-3.95, 8.8, 3.05), (-0.05, 0.02, 2.36), lens=30.0)
    render("preview_hub_round_computer", samples=64)


def scene_items():
    """Dim tabletop of wet planks: items picked out by one warm torch pool + faint rims."""
    setup_scene(world_color=(0.001, 0.0013, 0.0012), floor_kind="wet", exposure=0.1)
    table_m = _mat("TableWood", (0.045, 0.04, 0.033), 0.02, 0.84)
    add_box_prim("Bench", (0.3, 0.25, -0.03), (4.2, 1.9, 0.08), table_m)
    # two rows of the 8 active pickups on a damp workbench, lit by one warm torch pool + faint rims
    # (Expansion M1 removed the handheld item_flashlight pickup; the chest lamp remains on the robot)
    items = [
        # back row
        ("item_walkie_talkie", (-1.46, 0.55, 0.0), 0.20, 2.1),
        ("item_battery_pack", (-0.47, 0.52, 0.02), 0.35, 2.2),
        ("item_research_data", (0.47, 0.54, 0.05), 0.20, 2.1),
        ("item_scrap", (1.42, 0.52, 0.03), 0.5, 2.1),
        # front row
        ("item_power_cell", (-1.25, -0.30, 0.12), 0.35, 2.3),
        ("item_keycard", (-0.42, -0.34, 0.06), 0.85, 2.9),
        ("item_stun_baton", (0.42, -0.30, 0.04), 0.32, 2.25),
        ("item_motion_sensor", (1.30, -0.32, 0.08), 0.10, 2.4),
    ]
    dims = {"PowerCore": 0.55, "PowerCore_Yellow": 0.6, "E_Green": 0.6, "E_Cyan": 0.55, "E_White": 0.55}
    for iid, (x, y, z), rz, sc in items:
        import_glb(iid, loc=(x, y, 0.02 + z), rot_z=rz, rot=(0.03, 0.0, 0.0), scale=sc, dim=dims)
    add_spot("TorchPool", (-0.3, 3.0, 3.2), (-0.25, 0.15, 0.1), (1.0, 0.80, 0.56), 190.0, 64.0, 0.9, 0.06)
    add_area("RimTeal", (-3.1, -0.8, 1.3), (-1.0, 0.2, 0.1), (0.22, 0.58, 0.52), 90.0, 1.2)
    add_area("RimAmber", (2.9, -0.7, 1.2), (0.8, 0.1, 0.1), (0.92, 0.48, 0.15), 85.0, 1.2)
    add_area("TopDim", (-0.2, 1.5, 3.4), (-0.2, 0.1, 0.1), (0.55, 0.62, 0.56), 34.0, 2.2)
    add_camera((-0.25, 5.9, 3.3), (-0.25, 0.15, 0.08), lens=46.0)
    render("preview_items", samples=80)


def scene_diorama():
    """Mock facility corridor: 2.3 m wide, 2.8 m ceiling, ribbed bulkheads, low pipes, failing lamp,
    flashlight cone from a lone operator, moss & standing water, Listener and Lurker silhouettes."""
    setup_scene(world_color=(0.0008, 0.001, 0.0009), floor_kind="dry", exposure=0.25, glare_mix=-0.45)
    hull_m = _mat("DioHull", (0.052, 0.055, 0.048), 0.12, 0.88)
    hull_d = _mat("DioHullDark", (0.03, 0.032, 0.028), 0.25, 0.74)
    rib_m = _mat("DioRib", (0.065, 0.066, 0.056), 0.5, 0.6)
    floor_m = _mat("DioFloor", (0.045, 0.048, 0.042), 0.22, 0.32)
    paint_g = _mat("DioPaintG", (0.10, 0.17, 0.14), 0.15, 0.8)
    paint_a = _mat("DioPaintA", (0.52, 0.34, 0.08), 0.05, 0.75)
    # corridor shell: width 2.3 (x -1.15..1.15), ceiling 2.8, long run in +Y from -3 to +5.5
    add_box_prim("Floor", (0.0, 1.2, -0.06), (2.44, 9.5, 0.12), floor_m)
    add_box_prim("Ceiling", (0.0, 1.2, 2.86), (2.44, 9.5, 0.12), hull_d)
    add_box_prim("WallL", (-1.22, 1.2, 1.4), (0.16, 9.5, 2.8), hull_m)
    add_box_prim("WallR", (1.22, 1.2, 1.4), (0.16, 9.5, 2.8), hull_m)
    # ribbed bulkhead frames every 1.35 m + dado band + fading paint stripe
    for i in range(7):
        y = -2.4 + i * 1.35
        for s in (-1.0, 1.0):
            add_box_prim(f"Rib{s}_{i}", (s * 1.13, y, 1.4), (0.10, 0.20, 2.8), rib_m)
            add_box_prim(f"Dado{s}_{i}", (s * 1.135, y + 0.675, 0.55), (0.05, 1.15, 0.9), hull_d)
        add_box_prim(f"RibTop{i}", (0.0, y, 2.78), (2.2, 0.20, 0.10), rib_m)
    for s in (-1.0, 1.0):
        add_box_prim(f"Stripe{s}", (s * 1.135, 0.6, 1.12), (0.02, 8.6, 0.10), paint_g)
        add_box_prim(f"StripeAmber{s}", (s * 1.135, 0.6, 0.16), (0.02, 8.6, 0.06), paint_a)
    # low overhead pipe runs + cable trays
    pipe_m = _mat("DioPipe", (0.11, 0.11, 0.10), 0.55, 0.52)
    pipe_r = _mat("DioPipeRust", (0.22, 0.10, 0.045), 0.2, 0.88)
    for k, (x, z, r, m) in enumerate(((-0.72, 2.62, 0.07, pipe_r), (-0.52, 2.66, 0.045, pipe_m), (0.62, 2.60, 0.06, pipe_m), (0.42, 2.68, 0.035, pipe_r))):
        add_cyl_prim(f"LowPipe{k}", (x, 1.0, z), r, 9.2, m, rot=(math.pi * 0.5, 0.0, 0.0), verts=12)
    for x in (-0.9, 0.0, 0.9):
        for z in (2.70, 2.72):
            add_box_prim(f"Cable{x}_{z}", (x, 1.0, z), (0.03, 9.2, 0.025), _mat(f"CableM{x}{z}", (0.025, 0.025, 0.022), 0.0, 0.9))
    # floor drain channel + standing water + wet patches
    add_box_prim("DrainChannel", (0.0, 1.0, 0.004), (0.16, 9.0, 0.008), hull_d)
    scatter_floor_dressing(
        puddles=[(-0.35, 1.6, 0.62, 0.85), (0.42, 0.2, 0.5, 0.6), (0.1, 3.4, 0.55, 0.5), (-0.3, -1.2, 0.5, 0.5)],
        mosses=[(-0.92, 1.35, 0.34, 0.42, 0.10), (0.94, 0.65, 0.30, 0.4, 0.10), (-0.95, 2.7, 0.32, 0.4, 0.12),
                (0.95, 2.0, 0.30, 0.36, 0.10), (-0.9, -0.3, 0.28, 0.34, 0.09), (0.6, 2.95, 0.3, 0.35, 0.09)])
    # dressing along the corridor walls: pipes, panel, terminal, crates, barrel, tank, hanging roots
    import_glb("wall_pipe_set", loc=(-1.13, 0.25, 1.62), rot_z=math.radians(90.0), scale=1.15)
    import_glb("override_panel", loc=(1.12, 1.75, 1.35), rot_z=math.radians(-90.0))
    import_glb("terminal_hub", loc=(-0.78, 2.65, 0.0), rot_z=math.radians(155.0), scale=0.95)
    import_glb("barrel_hazard", loc=(0.86, 2.45, 0.0), rot_z=0.4)
    import_glb("crate_lab_a", loc=(0.80, 3.05, 0.0), rot_z=-0.25, scale=1.0)
    import_glb("vent_grate", loc=(0.45, 1.05, 0.03))
    # a dead cable hanging from the ceiling in the mid-distance
    for k, (x, y, sway) in enumerate(((0.35, 2.2, 0.12), (-0.3, 2.9, -0.08), (0.5, 3.4, 0.05))):
        add_cyl_prim(f"HangCable{k}", (x + sway * 0.3, y, 2.45), 0.016, 0.75, _mat(f"HangM{k}", (0.02, 0.02, 0.018), 0.0, 0.9),
                     rot=(0.12 * k - 0.1, sway * 2.2, 0.0), verts=8)
    # failing ceiling fixtures: one nearly dead, one bulb dark
    import_glb("ceiling_light", loc=(0.0, -1.1, 2.80), scale=0.86, dim={"E_White": 0.22})
    import_glb("ceiling_light", loc=(0.0, 2.35, 2.80), scale=0.86, dim={"E_White": 0.75})
    # end of corridor: dark blast door silhouette
    import_glb("blast_door_frame", loc=(0.0, 4.9, 0.0), scale=0.84)
    import_glb("blast_door", loc=(0.0, 4.88, 0.0), scale=0.84, dim={"E_Red": 0.7})
    # operator in foreground (back to camera, facing down the corridor +Y) with flashlight
    import_glb("operator_body", loc=(0.40, -1.55, 0.0), rot_z=math.radians(4.0),
               tint=_tint_ops((0.20, 0.27, 0.30), (0.09, 0.12, 0.14)), emissive=_visor_emissive("standard"),
               hide=["operator_visor_split", "operator_visor_halo", "operator_visor_veteran"])
    # enemies: The Tympanum mid-corridor (blooming ear-dish facing the player), Lurker low on the left in the flashlight cone
    import_glb("enemy_listener", loc=(-0.34, 2.72, 0.0), rot_z=math.radians(190.0))
    import_glb("enemy_lurker", loc=(-0.50, 1.42, 0.0), rot_z=math.radians(150.0), scale=0.88, dim={"Eye_Violet": 0.9})
    # ---- lighting: deep darkness + flashlight cone + one failing lamp + dim red beacon - long shadows
    add_spot("Flashlight", (0.38, -1.32, 1.42), (-0.14, 2.7, 0.95), (1.0, 0.86, 0.66), 760.0, 32.0, 0.8, 0.05)
    add_area("BackFill", (0.1, -3.6, 2.1), (0.38, -1.5, 1.2), (0.46, 0.54, 0.56), 22.0, 1.0)
    add_spot("FailingLamp", (0.0, 2.35, 2.74), (0.0, 2.45, 0.0), (0.68, 0.78, 0.68), 95.0, 98.0, 0.95, 0.14)
    add_spot("DeadLampGlow", (0.0, -1.1, 2.74), (0.0, -0.8, 0.0), (0.64, 0.72, 0.66), 9.0, 100.0, 0.95, 0.1)
    add_point("VentTeal", (-0.9, 2.6, 1.25), (0.24, 0.58, 0.52), 12.0, 0.12)
    add_point("DoorRed", (0.0, 4.25, 1.35), (0.86, 0.15, 0.07), 13.0, 0.15)
    add_area("ExitHint", (0.0, 5.0, 1.9), (0.0, 1.8, 1.1), (0.40, 0.48, 0.46), 42.0, 1.2)
    # hazy air only ahead of the camera, inside the corridor walls (camera at y=-4.3 stays outside)
    add_volume_haze(0.04, (0.62, 0.68, 0.60), center=(0.0, 3.1, 1.4), size=(2.2, 4.2, 2.7))
    add_camera((0.0, -4.3, 1.60), (-0.02, 2.6, 1.15), lens=26.0)
    render("preview_corridor", samples=96)


def scene_hero_rooms():
    """Double-height hero room mock-up: dead reactor turbine + broken giant culture tank, operator for
    scale, a dim skylight shaft, red beacon glint, flashlight pool, thick darkness around."""
    setup_scene(world_color=(0.0008, 0.001, 0.0009), floor_kind="dry", exposure=0.25, glare_mix=-0.45)
    hull_m = _mat("HeroHull", (0.07, 0.073, 0.064), 0.1, 0.88)
    hull_d = _mat("HeroHullDark", (0.04, 0.042, 0.038), 0.2, 0.78)
    rib_m = _mat("HeroRib", (0.075, 0.076, 0.066), 0.45, 0.6)
    floor_m = _mat("HeroFloor", (0.055, 0.06, 0.052), 0.2, 0.34)
    add_box_prim("HeroFloor", (0.0, 1.0, -0.08), (19.0, 15.0, 0.16), floor_m)
    add_box_prim("HeroBackWall", (0.0, 3.0, 3.2), (19.0, 0.4, 6.4), hull_m)
    add_box_prim("HeroLeftWall", (-9.3, -2.0, 3.2), (0.4, 10.0, 6.4), hull_m)
    add_box_prim("HeroRightWall", (9.3, -2.0, 3.2), (0.4, 10.0, 6.4), hull_m)
    add_box_prim("HeroCeiling", (0.0, -1.0, 6.55), (19.0, 9.6, 0.3), hull_d)
    for x in (-7.2, -4.6, -2.0, 1.9, 4.4, 7.0):
        add_box_prim(f"HeroPilaster{x}", (x, 2.72, 3.2), (0.55, 0.32, 6.4), hull_d)
        add_box_prim(f"HeroPilasterCap{x}", (x, 2.62, 4.6), (1.0, 0.42, 0.32), rib_m)
    add_box_prim("HeroCeilingBeamA", (0.0, 0.4, 6.2), (18.6, 0.45, 0.45), rib_m)
    add_box_prim("HeroCeilingBeamB", (0.0, -4.2, 6.2), (18.6, 0.45, 0.45), rib_m)
    # collapsed ceiling gap above the broken tank -> weak cold "skylight" shaft
    for x in (-7.0, -6.0, -5.0, -4.0, 4.6, 5.8, 6.9):
        add_box_prim(f"Truss{x}", (x, 0.6, 6.15), (0.14, 8.6, 0.2), rib_m)
    # scattered hero-room dressing: crates, barrel, small tank, pipes
    import_glb("crate_lab_b", loc=(-1.0, 0.3, 0.0), rot_z=0.35)
    import_glb("crate_lab_a", loc=(-0.2, 0.55, 0.0), rot_z=-0.2)
    import_glb("crate_lab_c", loc=(-0.65, 0.42, 0.88), rot_z=0.1, scale=0.7)
    import_glb("barrel_hazard", loc=(0.75, 0.55, 0.0), rot_z=0.4)
    import_glb("lab_tank", loc=(0.25, 1.85, 0.0), rot_z=0.1, scale=0.82)
    import_glb("wall_pipe_set", loc=(-7.2, 2.2, 2.0), rot_z=0.0, scale=1.6)
    import_glb("wall_pipe_set", loc=(3.2, 2.3, 2.4), rot_z=0.0, scale=1.5)
    # landmarks (facing the camera)
    import_glb("hero_reactor_turbine", loc=(-4.2, 0.65, 0.0), rot_z=math.radians(155.0))
    import_glb("hero_culture_tank_broken", loc=(4.1, 0.75, 0.0), rot_z=math.radians(205.0),
               dim={"E_Bio_Green": 0.8, "Specimen": 0.75})
    # lone operator walking into the hall, flashlight ahead
    import_glb("operator_body", loc=(-0.35, -2.2, 0.0), rot_z=math.radians(6.0),
               tint=_tint_ops((0.26, 0.35, 0.40), (0.12, 0.16, 0.19)), emissive=_visor_emissive("standard"),
               hide=["operator_visor_split", "operator_visor_halo", "operator_visor_veteran"])
    scatter_floor_dressing(
        puddles=[(-5.0, 1.6, 1.4, 0.8), (-1.6, 0.2, 1.0, 0.6), (3.3, 0.1, 1.3, 0.7), (5.6, 2.2, 1.0, 0.6)],
        mosses=[(-6.4, 0.8, 0.8, 0.6, 0.2), (-2.4, 1.4, 0.7, 0.5, 0.16), (2.2, 1.3, 0.7, 0.5, 0.16),
                (6.6, 1.2, 0.8, 0.6, 0.18), (1.6, -0.4, 0.6, 0.4, 0.12), (-4.2, -2.5, 0.6, 0.4, 0.12)])
    # --- light: one weak cold skylight shaft on the broken tank, red reactor beacon glint,
    #     operator flashlight pool, low fill; haze catches the shafts ---
    add_spot("SkyShaft", (4.25, 1.5, 6.05), (4.2, 0.65, 0.8), (0.58, 0.68, 0.64), 950.0, 30.0, 0.85, 0.45)
    add_spot("DustShaftB", (-2.2, 1.2, 6.0), (-2.4, 0.9, 0.4), (0.5, 0.6, 0.6), 320.0, 36.0, 0.95, 0.5)
    add_point("ReactorBeacon", (-3.7, 0.55, 5.15), (0.88, 0.14, 0.07), 24.0, 0.2)
    add_point("ResidueGlow", (4.05, 0.55, 0.65), (0.30, 0.62, 0.30), 24.0, 0.25)
    add_spot("OperatorTorch", (-0.32, -1.95, 1.42), (0.6, 1.4, 1.1), (1.0, 0.86, 0.66), 420.0, 38.0, 0.8, 0.07)
    add_area("FillBack", (0.0, -7.4, 3.2), (0.0, 0.5, 2.6), (0.36, 0.44, 0.5), 300.0, 4.0)
    add_area("RimRedLow", (-7.6, -1.0, 2.0), (-4.5, 0.6, 1.4), (0.82, 0.24, 0.1), 130.0, 1.6)
    add_spot("FloorPoolMid", (0.2, -3.5, 6.0), (0.1, 0.4, 0.0), (0.55, 0.64, 0.62), 140.0, 44.0, 0.95, 0.5)
    # haze ahead of the camera (volume spans y -4.8..2.4; camera sits at y=-10.5 outside it)
    add_volume_haze(0.022, (0.6, 0.66, 0.6), center=(0.0, -1.2, 3.2), size=(18.0, 7.0, 6.4))
    add_camera((0.0, -10.5, 2.85), (-0.1, 0.6, 2.55), lens=24.0)
    render("preview_hero_rooms", samples=96)


def scene_fp_view():
    """First-person viewmodel mock: fp_hand_r robot gripper holding a primitive hand torch at
    camera-space (0.24, -0.24, -0.38), optional fp_hand_l support gripper, dim warm lamp bounce.
    (Expansion M1 removed item_flashlight.glb, so the preview torch is built from primitives.)"""
    setup_scene(world_color=(0.0015, 0.002, 0.002), floor=False, exposure=-0.15, glare_mix=-0.55,
                res=(1440, 810), samples=96)
    # dark wet bunker floor below camera eye height + out-of-focus concrete wall ahead (Blender +Y = Godot -Z)
    fp_floor = _mat("FpFloor", (0.05, 0.055, 0.05), 0.18, 0.34)
    add_box_prim("FpFloor", (0.0, 1.6, -0.72), (9.0, 8.0, 0.08), fp_floor)
    wall = _mat("FpWall", (0.08, 0.085, 0.075), 0.08, 0.9)
    add_box_prim("FpBackWall", (0.0, 3.6, 0.9), (9.0, 0.2, 4.0), wall)
    add_box_prim("FpWallDado", (0.0, 3.48, 0.1), (9.0, 0.06, 0.9), _mat("FpWallDadoM", (0.10, 0.14, 0.125), 0.15, 0.82))
    # hand placement: slightly further forward/lower than the suggested hold so the close-up
    # ultra-wide preview shows the robot gripper + held torch instead of an oversized forearm cuff
    hand_loc = (0.225, 0.485, -0.240)
    hand_rot = (0.05, -0.08, 0.19)
    # tuned robot-hand palette as Gameplay VM_HAND_PALETTE applies it (dark worn painted armour + steel)
    sleeve_tint = {
        "Suit_Base": (0.15, 0.19, 0.18), "Suit_Dark": (0.065, 0.085, 0.08),
        "M_Steel_Light": (0.16, 0.17, 0.155), "M_Steel": (0.09, 0.10, 0.09),
        "M_Steel_Dark": (0.04, 0.045, 0.043), "M_Gunmetal": (0.055, 0.064, 0.066),
        "M_Gunmetal_Light": (0.095, 0.105, 0.105), "M_Rubber": (0.022, 0.025, 0.023),
        "M_Amber": (0.22, 0.14, 0.032), "M_Khaki": (0.14, 0.125, 0.085),
        "M_Bare": (0.18, 0.165, 0.145), "M_Rust": (0.14, 0.065, 0.028), "M_Rust_Dark": (0.055, 0.032, 0.018),
    }
    import_glb("fp_hand_r", loc=hand_loc, rot=hand_rot, tint=sleeve_tint)
    # held hand torch (primitive stand-in since Expansion M1 removed item_flashlight.glb):
    # old steel body + rubber grip rings + flared bezel + warm dim lens, sitting at the grip centre
    item_loc = (hand_loc[0] + 0.008, hand_loc[1] + 0.075, hand_loc[2] + 0.004)
    tx_dx, tx_dy = -math.sin(0.19), math.cos(0.19)
    torch_rot = (-math.pi * 0.5, 0.0, 0.19)
    t_steel = _mat("PreviewTorchSteel", (0.042, 0.047, 0.043), 0.55, 0.48)
    t_light = _mat("PreviewTorchLight", (0.15, 0.16, 0.14), 0.6, 0.42)
    t_rubber = _mat("PreviewTorchRubber", (0.018, 0.020, 0.018), 0.05, 0.86)
    t_amber = _mat("PreviewTorchAmber", (0.24, 0.14, 0.035), 0.08, 0.72)
    t_lens = _mat("PreviewTorchLens", (0.32, 0.25, 0.14), 0.0, 0.26, emission=(1.0, 0.76, 0.46), strength=1.35)

    def tpt(along, up=0.0):
        return (item_loc[0] + tx_dx * along, item_loc[1] + tx_dy * along, item_loc[2] + up)

    add_cyl_prim("PreviewTorchBody", tpt(-0.025), 0.041, 0.275, t_steel, rot=torch_rot, verts=16)
    for k, gy in enumerate((-0.106, -0.056, -0.006)):
        add_cyl_prim(f"PreviewTorchGrip{k}", tpt(gy), 0.046, 0.026, t_rubber, rot=torch_rot, verts=16)
    add_cyl_prim("PreviewTorchTail", tpt(-0.186), 0.047, 0.050, t_light, rot=torch_rot, verts=16)
    add_cyl_prim("PreviewTorchCollar", tpt(0.106), 0.052, 0.028, t_amber, rot=torch_rot, verts=16)
    add_cyl_prim("PreviewTorchFlare", tpt(0.160), 0.058, 0.085, t_light, rot=torch_rot, verts=16)
    add_cyl_prim("PreviewTorchHead", tpt(0.208), 0.074, 0.055, t_light, rot=torch_rot, verts=16)
    add_cyl_prim("PreviewTorchBezel", tpt(0.242), 0.082, 0.034, t_steel, rot=torch_rot, verts=16)
    add_cyl_prim("PreviewTorchLens", tpt(0.262), 0.065, 0.014, t_lens, rot=torch_rot, verts=16)
    add_box_prim("PreviewTorchSwitch", tpt(-0.030, 0.045), (0.030, 0.080, 0.020), t_amber, rot=(0.0, 0.0, 0.19))
    # optional left support hand cradling the barrel further forward
    import_glb("fp_hand_l", loc=(0.175, 0.915, -0.215), rot=(-0.04, 0.05, -0.19), scale=0.90, tint=sleeve_tint)
    # --- light: a thin warm haze pool from the failing torch, dim bounce on the robot hand,
    #     faint cold glow on the far corridor wall so the scene reads (not a black void) ---
    lens = (0.155, 0.86, -0.215)
    add_point("LampBounce", lens, (1.0, 0.84, 0.58), 2.4, 0.045)
    add_area("GloveBounce", (-0.05, 0.18, 0.02), (0.20, 0.52, -0.25), (1.0, 0.84, 0.66), 2.6, 0.55)
    add_area("ColdKey", (-0.45, 0.35, 0.38), (0.21, 0.55, -0.24), (0.55, 0.66, 0.65), 6.0, 0.65)
    add_area("AmberRim", (0.75, 0.15, 0.18), (0.3, 0.50, -0.23), (0.92, 0.52, 0.22), 3.0, 0.55)
    add_spot("TorchOnWall", (0.13, 0.82, -0.215), (-0.08, 3.5, 0.35), (0.86, 0.82, 0.70), 95.0, 46.0, 0.9, 0.14)
    add_spot("TorchOnFloor", (0.13, 0.82, -0.215), (0.05, 1.7, -0.72), (0.82, 0.80, 0.70), 16.0, 48.0, 0.9, 0.14)
    add_volume_haze(0.022, (0.60, 0.66, 0.60), center=(0.1, 2.0, -0.1), size=(3.2, 2.6, 1.4))
    # 14.5 mm on a 36 mm sensor at 16:9 ≈ 70° vertical / 104° horizontal FOV - like a 75° FPS camera
    add_camera((0.0, 0.0, 0.0), (0.0, 1.0, -0.045), lens=14.5)
    bpy.context.scene.camera.data.clip_start = 0.02
    render("preview_fp_view", samples=96)


SCENES = {
    "characters": scene_characters,
    "operator_back": scene_operator_back,
    "chassis_variants": scene_chassis_variants,
    "fp_view": scene_fp_view,
    "enemies": scene_enemies,
    "gloam": scene_gloam,
    "terminals": scene_terminals,
    "airlock": scene_airlock,
    "props": scene_props,
    "hub": scene_hub,
"hub_round": scene_hub_round,
    "items": scene_items,
    "corridor": scene_diorama,
    "hero_rooms": scene_hero_rooms,
}


def main():
    argv = sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else []
    names = [a for a in args if not a.startswith("-")] or list(SCENES.keys())
    for n in names:
        if n not in SCENES:
            print(f"[preview] unknown scene '{n}' (available: {', '.join(SCENES)})")
            continue
        SCENES[n]()


if __name__ == "__main__":
    main()
