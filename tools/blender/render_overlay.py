# Renders boy.blend from the front at the reference picture's exact scale and writes
# artifacts/blender/overlay.png: grey = both, red = only the model, blue = only the picture.
#   blender -b artifacts/blender/boy.blend --python tools/blender/render_overlay.py
import bpy, math
from mathutils import Vector

ART = r"D:\game\artifacts\blender"
IMG_W, IMG_H, GROUND_ROW, S = 1086, 1448, 1388, 1.30 / 1321.0
sc = bpy.context.scene
sc.render.engine = "BLENDER_WORKBENCH"
sc.render.resolution_x, sc.render.resolution_y = IMG_W, IMG_H
sc.render.resolution_percentage = 100
sc.render.film_transparent = True
sc.display.shading.light = "FLAT"
sc.display.shading.color_type = "TEXTURE"
for o in bpy.data.objects:
    if o.type == "EMPTY":
        o.hide_render = True
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
sc.collection.objects.link(cam)
sc.camera = cam
cam.data.type = "ORTHO"
cam.data.ortho_scale = IMG_H * S
zc = IMG_H * S / 2 - (IMG_H - GROUND_ROW) * S
cam.location = Vector((0.0, -4.0, zc))
cam.rotation_euler = (math.pi / 2, 0, 0)
sc.render.filepath = ART + r"\front_exact.png"
bpy.ops.render.render(write_still=True)
print("RENDERED")
