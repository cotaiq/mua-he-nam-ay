"""tools/meshy/render_closeups.py — lit perspective renders of Meshy models in
Blender (-b, no window), for judging quality by eye:
  * `wheels <name>...`: a 3/4 shot of the whole vehicle and a close shot of its
    lower front quarter (the wheels), each 1024 px;
  * `lods <name>...`: the full model, LOD 1 and LOD 2 side by side from the
    same 3/4 camera, the LODs wearing the full model's material (as in game).
Writes artifacts/meshy_assets/closeup/<name>_<shot>.png.

    blender -b --python tools/meshy/render_closeups.py -- wheels bus truck
    blender -b --python tools/meshy/render_closeups.py -- lods fishing_boat village_2f
"""
import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "artifacts/meshy_assets/closeup"
OUT.mkdir(parents=True, exist_ok=True)
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["", ""]
mode = args[0]
names = args[1:]


def find(name):
    for g in (ROOT / "assets/meshy").iterdir():
        p = g / (name + ".glb")
        if p.exists():
            return p
    return None


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "CYCLES"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.render.resolution_x = 1024
    sc.render.resolution_y = 1024
    sc.render.film_transparent = False
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (0.75, 0.8, 0.86, 1.0)
    bg.inputs[1].default_value = 0.9
    sc.world = world
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), 0.0, math.radians(35))
    sc.collection.objects.link(sun)


def load(path, offset=Vector((0, 0, 0)), material=None):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    for o in objs:
        o.location += offset
        if material is not None:
            o.data.materials.clear()
            o.data.materials.append(material)
    return objs


def bbox(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = -lo
    bpy.context.view_layer.update()
    for o in objs:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def shoot(target, eye, lens, out):
    sc = bpy.context.scene
    cam = bpy.data.objects.get("cam")
    if cam is None:
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = lens
    cam.location = eye
    d = target - eye
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = str(out)
    bpy.ops.render.render(write_still=True)
    print("SHOT", out)


def kit_shots(name, spun):
    """A kit from tools/meshy/ExportKits.gd (the body and its cut pieces as the
    game fits them): Godot front +z lands as Blender -y, wheels sit along x."""
    tag = "_spun" if spun else ""
    path = ROOT / "artifacts/meshy_assets/kits" / (name + tag + ".glb")
    reset()
    objs = load(path)
    car = [o for o in objs if not o.name.startswith("GodotLod")]
    lo, hi = bbox(car)
    c = (lo + hi) * 0.5
    size = (hi - lo).length
    length = hi.y - lo.y
    h = hi.z - lo.z
    fwd = Vector((0, -1, 0))
    side = Vector((1, 0, 0)) if (hi.x - lo.x) < length else Vector((0, -1, 0))
    for sgn, t in ((1, "front"), (-1, "rear")):
        if spun or name.startswith("train"):
            p = Vector((c.x, c.y, lo.z + h * 0.2)) + fwd * length * 0.3 * sgn
            shoot(p, p + side * max(length * 0.38, 1.2) + Vector((0, 0, h * 0.1)), 50, OUT / ("kit_%s_wheel_%s%s.png" % (name, t, tag)))
    if spun:
        return
    shoot(c, c + side * size * 0.95 - fwd * size * 0.55 + Vector((0, 0, size * 0.35)), 50, OUT / ("kit_%s_whole.png" % name))
    lods = [o for o in objs if o.name.startswith("GodotLod")]
    if lods:
        # the body next to Godot's LOD (as drawn from ~20-40 m), from the same side
        allo, alhi = bbox(objs)
        cc = (allo + alhi) * 0.5
        shoot(cc, cc + Vector((0, -(alhi.x - allo.x) * 1.3, size * 0.4)), 50, OUT / ("kit_%s_godotlod.png" % name))


def shapes(out, files):
    """Grey side-by-side of several GLBs (the shape alone, no texture)."""
    reset()
    grey = bpy.data.materials.new("grey")
    x = 0.0
    allobj = []
    for f in files:
        objs = load(f, Vector((x, 0, 0)), grey)
        lo, hi = bbox(objs)
        for o in objs:
            o.location.x -= lo.x - x
        x += (hi.x - lo.x) * 1.15
        allobj += objs
    lo, hi = bbox(allobj)
    c = (lo + hi) * 0.5
    size = (hi - lo).length
    bpy.context.scene.render.resolution_x = 1600
    bpy.context.scene.render.resolution_y = 600
    shoot(c, c + Vector((size * 0.1, -size * 1.25, size * 0.45)), 50, out)


if mode == "shapes":
    shapes(names[0], names[1:])
    sys.exit(0)

if mode == "kits":
    for name in names:
        kit_shots(name, False)
        kit_shots(name, True)
    sys.exit(0)

for name in names:
    src = find(name)
    if src is None:
        print("no glb", name)
        continue
    reset()
    if mode == "wheels":
        objs = load(src)
        lo, hi = bbox(objs)
        c = (lo + hi) * 0.5
        size = (hi - lo).length
        # glTF +Y up lands as Blender +Z up; the long axis is whichever of X/Y is longer
        long_x = (hi.x - lo.x) >= (hi.y - lo.y)
        side = Vector((0, -1, 0)) if long_x else Vector((-1, 0, 0))
        fwd = Vector((1, 0, 0)) if long_x else Vector((0, 1, 0))
        shoot(c, c + side * size * 1.1 + fwd * size * 0.6 + Vector((0, 0, size * 0.35)), 50, OUT / ("%s_whole.png" % name))
        h = hi.z - lo.z
        length = (hi.x - lo.x) if long_x else (hi.y - lo.y)
        for tag, s in (("front", 0.32), ("rear", -0.32)):
            t = Vector((c.x, c.y, lo.z + h * 0.18)) + fwd * length * s
            shoot(t, t + side * length * 0.42 + fwd * length * 0.12 * (1 if s > 0 else -1) + Vector((0, 0, h * 0.12)), 50, OUT / ("%s_wheel_%s.png" % (name, tag)))
    elif mode == "lods":
        full = load(src)
        lo, hi = bbox(full)
        size = (hi - lo).length
        mat = full[0].data.materials[0] if full and full[0].data.materials else None
        step = Vector((size * 0.9, 0, 0))
        for lv in (1, 2):
            p = src.parent / "lod" / ("%s_l%d.glb" % (name, lv))
            if p.exists():
                png = p.with_suffix(".png")
                lm = mat
                if png.exists():  # its own baked colour (blender_lods.py)
                    lm = bpy.data.materials.new("lod%d" % lv)
                    lm.use_nodes = True
                    nt = lm.node_tree
                    tex = nt.nodes.new("ShaderNodeTexImage")
                    tex.image = bpy.data.images.load(str(png))
                    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
                    nt.links.new(tex.outputs[0], bsdf.inputs[0])
                    bsdf.inputs["Roughness"].default_value = 0.8
                load(p, step * lv, lm)
        allo, alhi = bbox([o for o in bpy.data.objects if o.type == "MESH"])
        c = (allo + alhi) * 0.5
        shoot(c, c + Vector((0, -size * 2.6, size * 0.9)), 50, OUT / ("%s_lods.png" % name))
        # and each one alone, close, as a player passing by at LOD distance would see its outline
        for i in range(3):
            ci = (lo + hi) * 0.5 + step * i
            shoot(ci, ci + Vector((size * 0.7, -size * 1.0, size * 0.45)), 50, OUT / ("%s_l%d.png" % (name, i)))
