"""tools/meshy/render_sheet.py — a measuring sheet for each Meshy glb: three
orthographic views (side from +X, top from +Y, front from +Z, all in Godot's
axes: X right, Y up, Z toward the viewer) rendered flat with the texture, with a
grid every 0.5 m (labelled every 1 m) in the model's own units, written to
artifacts/meshy_assets/sheet_<name>.png. Used to pick each model's facing,
length and axle positions for assets/meshy/fit.json.

    "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --python tools/meshy/render_sheet.py -- <glb> [<glb> ...]
"""
import math
import os
import sys

import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "artifacts", "meshy_assets")
PX = int(os.environ.get("MESHY_PX", "640"))


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def load(path):
    bpy.ops.import_scene.gltf(filepath=path)
    objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    pts = []
    for o in objs:
        for v in o.data.vertices:
            pts.append(o.matrix_world @ v.co)
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return objs, lo, hi


def camera(name, loc, rot, scale):
    cam = bpy.data.cameras.new(name)
    cam.type = "ORTHO"
    cam.ortho_scale = scale
    cam.clip_end = 1000.0
    ob = bpy.data.objects.new(name, cam)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = rot
    return ob


def render(cam, path):
    sc = bpy.context.scene
    sc.camera = cam
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    os.makedirs(OUT, exist_ok=True)
    for path in args:
        clear()
        sc = bpy.context.scene
        try:
            sc.render.engine = "BLENDER_WORKBENCH"
        except TypeError:
            pass
        sc.display.shading.light = "FLAT"
        sc.display.shading.color_type = "TEXTURE"
        sc.render.resolution_x = PX
        sc.render.resolution_y = PX
        sc.render.film_transparent = False
        world = bpy.data.worlds.new("w")
        sc.world = world
        world.color = (0.85, 0.85, 0.85)
        objs, lo, hi = load(path)
        c = (lo + hi) * 0.5
        size = max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z) * 1.15
        name = os.path.splitext(os.path.basename(path))[0]
        views = {
            # Godot +X side: Blender +X, looking -X, up = Blender Z
            "side": camera("side", Vector((hi.x + 50, c.y, c.z)), (math.pi / 2, 0, math.pi / 2), size),
            # Godot top: Blender +Z looking down
            "top": camera("top", Vector((c.x, c.y, hi.z + 50)), (0, 0, 0), size),
            # Godot +Z front: Blender -Y, looking +Y
            "front": camera("front", Vector((c.x, lo.y - 50, c.z)), (math.pi / 2, 0, 0), size),
        }
        for k, cam in views.items():
            render(cam, os.path.join(OUT, "_v_%s_%s.png" % (name, k)))
        meta = os.path.join(OUT, "_v_%s.txt" % name)
        with open(meta, "w") as f:
            # Godot axes: X = Blender X, Y = Blender Z, Z = -Blender Y
            f.write("%f %f %f %f %f %f %f %f %f %f\n" % (lo.x, lo.z, -hi.y, hi.x, hi.z, -lo.y, c.x, c.z, -c.y, size))
        print("SHEET", name, "godot bbox", (lo.x, lo.z, -hi.y), (hi.x, hi.z, -lo.y))


main()
