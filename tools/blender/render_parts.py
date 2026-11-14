# Renders the boy with and without the school outfit and without the hair: artifacts/blender/parts_<name>.png
#   blender -b artifacts/blender/boy.blend --python tools/blender/render_parts.py
import bpy, math
from mathutils import Vector
A = r"D:\game\artifacts\blender"
sc = bpy.context.scene
try:
    sc.render.engine = "BLENDER_EEVEE"
except TypeError:
    sc.render.engine = "BLENDER_EEVEE_NEXT"
sc.render.resolution_x, sc.render.resolution_y = 700, 1000
sc.eevee.taa_render_samples = 32
sc.view_settings.view_transform = "Standard"
w = bpy.data.worlds.new("w"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.66, 0.74, 0.84, 1.0)
sc.world = w
for o in bpy.data.objects:
    if o.type == "EMPTY": o.hide_render = True
def light(name, kind, energy, rot):
    d = bpy.data.lights.new(name, kind); d.energy = energy
    o = bpy.data.objects.new(name, d); o.rotation_euler = [math.radians(x) for x in rot]; sc.collection.objects.link(o)
light("sun", "SUN", 3.0, (55, 0, -30)); light("fill", "SUN", 1.3, (70, 0, 150))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"; cam.data.ortho_scale = 1.5
target = Vector((0, 0, 0.66))
cam.location = target + Vector((math.sin(math.radians(25)) * 4, -math.cos(math.radians(25)) * 4, 0.05))
cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
def show(names_hidden, tag):
    for o in bpy.data.objects:
        if o.type == "MESH":
            col = o.users_collection[0].name if o.users_collection else ""
            o.hide_render = col in names_hidden
    sc.render.filepath = A + r"\parts_%s.png" % tag
    bpy.ops.render.render(write_still=True)
show((), "all")
show(("Outfit_School",), "body_hair")
show(("Outfit_School", "Boy_Hair"), "body_only")
print("RENDERED")
