# Renders boy2.blend from the six turnaround cameras (orthographic, framed like the tiles) and writes
# artifacts/blender/views/cmp_<name>.png, a side-by-side sheet cmp_sheet.png (tile | render | outline overlay)
# and the outline IoU per view.   blender -b artifacts/blender/boy2.blend --python tools/blender/render_views2.py
import bpy, json, math, sys
import numpy as np
from mathutils import Vector

ART = r"D:\game\artifacts\blender"
VD = ART + r"\views"
T = json.load(open(VD + r"\targets.json"))
sc = bpy.context.scene
VV = json.loads(sc["views"])
Y_TC = float(sc["Y_TC"])
ORDER = ["front", "left_34", "left", "back", "right", "right_34"]
try:
    sc.render.engine = "BLENDER_EEVEE"
except TypeError:
    sc.render.engine = "BLENDER_EEVEE_NEXT"
sc.eevee.taa_render_samples = 24
sc.view_settings.view_transform = "Standard"
sc.render.film_transparent = True
w = bpy.data.worlds.new("w"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.8, 0.8, 0.82, 1.0)
w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.9
sc.world = w
for o in bpy.data.objects:
    if o.type == "EMPTY":
        o.hide_render = True


def light(name, energy, rot):
    d = bpy.data.lights.new(name, "SUN"); d.energy = energy
    o = bpy.data.objects.new(name, d); o.rotation_euler = [math.radians(x) for x in rot]; sc.collection.objects.link(o)


light("key", 2.4, (50, 0, -25))
light("fill", 1.0, (65, 0, 160))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"
for n in ORDER:
    v = T["views"][n]
    p = VV[n]["p"]
    u0 = VV[n]["u0"]
    r = (-p[1], p[0])
    sc.render.resolution_x, sc.render.resolution_y = v["w"], v["h"]
    cam.data.ortho_scale = max(v["w"], v["h"]) * v["s"]
    cu = (v["w"] / 2 - u0) * v["s"] + Y_TC * r[1]
    centre = Vector((r[0] * cu, r[1] * cu, (v["bottom"] - v["h"] / 2) * v["s"]))
    cam.location = centre + Vector((p[0], p[1], 0.0)) * 5.0
    cam.rotation_euler = (math.pi / 2, 0.0, math.atan2(p[0], -p[1]))
    sc.render.filepath = VD + r"\render_%s.png" % n
    bpy.ops.render.render(write_still=True)
print("RENDERED")
