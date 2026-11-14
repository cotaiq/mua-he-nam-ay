# Renders boy.blend from the front, three-quarter, side and back (Workbench, texture colours)
# into artifacts/blender/view_<name>.png.   blender -b boy.blend --python tools/blender/render_boy.py
import bpy, math, sys
from mathutils import Vector

ART = r"D:\game\artifacts\blender"
sc = bpy.context.scene
sc.render.engine = "BLENDER_WORKBENCH"
sc.render.resolution_x = 700
sc.render.resolution_y = 900
sc.render.film_transparent = False
sh = sc.display.shading
sh.light = "FLAT" if "--flat" in sys.argv else "STUDIO"
sh.color_type = "TEXTURE"
sh.show_specular_highlight = False
sc.world = bpy.data.worlds.new("w") if sc.world is None else sc.world
sc.world.color = (0.55, 0.62, 0.7)
for o in bpy.data.objects:
    if o.type == "EMPTY":
        o.hide_render = True
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
sc.collection.objects.link(cam)
sc.camera = cam
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
shots = {"front": (0, 0), "three_q": (40, 0), "side": (90, 0), "back": (180, 0), "face": (15, 0), "face_side": (70, 0)}
for name, (yaw, _) in shots.items():
    if args and name not in args:
        continue
    if name.startswith("face"):
        cam.data.type = "PERSP"
        cam.data.lens = 85
        target = Vector((0, -0.03, 1.07))
        dist = 1.3
    elif "--persp" in sys.argv:
        cam.data.type = "PERSP"
        cam.data.lens = 50
        target = Vector((0, 0, 0.66))
        dist = 3.1
    else:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = 1.55
        target = Vector((0, 0, 0.66))
        dist = 4.0
    a = math.radians(yaw)
    cam.location = target + Vector((math.sin(a) * dist, -math.cos(a) * dist, 0.0))
    direction = target - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = ART + r"\view_%s.png" % name
    bpy.ops.render.render(write_still=True)
print("RENDERED")
