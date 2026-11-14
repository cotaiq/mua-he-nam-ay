# Lit EEVEE renders of boy.blend (front, three-quarter, side, back, face) into artifacts/blender/final_<name>.png
#   blender -b artifacts/blender/boy.blend --python tools/blender/render_final.py
import bpy, math
from mathutils import Vector
A = r"D:\game\artifacts\blender"
sc = bpy.context.scene
try:
    sc.render.engine = "BLENDER_EEVEE"
except TypeError:
    sc.render.engine = "BLENDER_EEVEE_NEXT"
sc.render.resolution_x, sc.render.resolution_y = 800, 1100
sc.eevee.taa_render_samples = 48
sc.view_settings.view_transform = "Standard"
w = bpy.data.worlds.new("w"); w.use_nodes = True
bg = w.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.66, 0.74, 0.84, 1.0); bg.inputs["Strength"].default_value = 0.9
sc.world = w
for o in bpy.data.objects:
    if o.type == "EMPTY": o.hide_render = True
def light(name, kind, energy, rot, color=(1, 1, 1)):
    d = bpy.data.lights.new(name, kind); d.energy = energy; d.color = color
    o = bpy.data.objects.new(name, d); o.rotation_euler = [math.radians(x) for x in rot]
    sc.collection.objects.link(o)
light("sun", "SUN", 3.2, (50, 0, -35), (1.0, 0.96, 0.9))
light("fill", "SUN", 1.2, (70, 0, 140), (0.8, 0.88, 1.0))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
shots = {"front": (0, 0.0), "three_q": (38, 0.0), "side": (90, 0.0), "back": (180, 0.0)}
for name, (yaw, _) in shots.items():
    cam.data.type = "PERSP"; cam.data.lens = 70
    target = Vector((0, 0, 0.66)); dist = 3.9
    a = math.radians(yaw)
    cam.location = target + Vector((math.sin(a) * dist, -math.cos(a) * dist, 0.05))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = A + r"\final_%s.png" % name
    bpy.ops.render.render(write_still=True)
cam.data.lens = 110
target = Vector((0, -0.03, 1.06)); a = math.radians(18)
cam.location = target + Vector((math.sin(a) * 1.9, -math.cos(a) * 1.9, 0.02))
cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
sc.render.resolution_x, sc.render.resolution_y = 800, 800
sc.render.filepath = A + r"\final_face.png"
bpy.ops.render.render(write_still=True)
print("RENDERED")
