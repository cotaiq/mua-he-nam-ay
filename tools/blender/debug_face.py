import bpy, math, sys
from mathutils import Vector
A = r"D:\game\artifacts\blender"
sc = bpy.context.scene
sc.render.engine = "BLENDER_WORKBENCH"
sc.render.resolution_x, sc.render.resolution_y = 600, 600
sc.display.shading.light = "FLAT"; sc.display.shading.color_type = "TEXTURE"
for o in bpy.data.objects:
    if o.type == "EMPTY": o.hide_render = True
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "PERSP"; cam.data.lens = 85
target = Vector((0, -0.03, 1.07)); a = math.radians(15)
cam.location = target + Vector((math.sin(a) * 1.3, -math.cos(a) * 1.3, 0))
cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
def shot(name, visible):
    for o in bpy.data.objects:
        if o.type == "MESH": o.hide_render = o.name not in visible
    sc.render.filepath = A + r"\dbg_%s.png" % name
    bpy.ops.render.render(write_still=True)
shot("body_only", {"SuperHero_Male"})
shot("body_eyes", {"SuperHero_Male", "Eyes"})
shot("body_eyes_cap", {"SuperHero_Male", "Eyes", "HairCap"})
shot("all_hair", {"SuperHero_Male", "Eyes", "HairCap", "HairLocks", "Ears"})
