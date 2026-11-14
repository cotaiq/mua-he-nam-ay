# Close-up checks of boy2.blend: head from the front, 3/4, side, back and the feet from the front-3/4 and
# the side, side by side in artifacts/blender/close_sheet.png (each 600 px).
#   blender -b artifacts/blender/boy2.blend --python tools/blender/render_close.py
import bpy, math
from mathutils import Vector
A = r"D:\game\artifacts\blender"
sc = bpy.context.scene
try:
    sc.render.engine = "BLENDER_EEVEE"
except TypeError:
    sc.render.engine = "BLENDER_EEVEE_NEXT"
sc.render.resolution_x, sc.render.resolution_y = 600, 600
sc.eevee.taa_render_samples = 32
sc.view_settings.view_transform = "Standard"
w = bpy.data.worlds.new("w"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.66, 0.74, 0.84, 1.0)
w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.9
sc.world = w
for o in bpy.data.objects:
    if o.type == "EMPTY":
        o.hide_render = True


def light(name, energy, rot, color=(1, 1, 1)):
    d = bpy.data.lights.new(name, "SUN"); d.energy = energy; d.color = color
    o = bpy.data.objects.new(name, d); o.rotation_euler = [math.radians(x) for x in rot]
    sc.collection.objects.link(o)


light("sun", 3.2, (50, 0, -35), (1.0, 0.96, 0.9))
light("fill", 1.2, (70, 0, 140), (0.8, 0.88, 1.0))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.lens = 120
SHOTS = [("head_front", (0, 1.09, 0), 1.7), ("head_q", (0, 1.09, 40), 1.7), ("head_side", (0, 1.09, 90), 1.7),
         ("head_back", (0, 1.09, 180), 1.7), ("feet_q", (0.0, 0.06, 30), 1.6), ("feet_side", (0.09, 0.06, 90), 1.2)]
files = []
for name, (x, z, yaw), dist in SHOTS:
    target = Vector((x, -0.01, z))
    a = math.radians(yaw)
    cam.location = target + Vector((math.sin(a) * dist, -math.cos(a) * dist, 0.12 if name.startswith("feet") else 0.0))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = A + r"\close_%s.png" % name
    bpy.ops.render.render(write_still=True)
    files.append(sc.render.filepath)
# the sheet (Blender's own image API: no PIL here)
W, H = 600, 600
sheet = bpy.data.images.new("sheet", W * 3, H * 2)
import numpy as np
buf = np.zeros((H * 2, W * 3, 4), np.float32)
for i, f in enumerate(files):
    im = bpy.data.images.load(f)
    px = np.array(im.pixels[:], np.float32).reshape(H, W, 4)
    r, c = 1 - i // 3, i % 3  # pixels run bottom-up
    buf[r * H:(r + 1) * H, c * W:(c + 1) * W] = px
sheet.pixels[:] = buf.ravel()
sheet.filepath_raw = A + r"\close_sheet.png"
sheet.file_format = "PNG"
sheet.save()
print("RENDERED")
