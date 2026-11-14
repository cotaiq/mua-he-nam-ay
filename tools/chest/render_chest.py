"""Inspect the chest with Blender in background mode (never opens a window).

    blender -b --factory-startup --disable-autoexec --python tools/chest/render_chest.py -- model.glb output_dir
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
source, out = Path(args[0]).resolve(), Path(args[1]).resolve()
out.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(source))
objects = [o for o in bpy.context.scene.objects if o.type == "MESH"]
lo = Vector((math.inf, math.inf, math.inf))
hi = -lo
for obj in objects:
    for corner in obj.bound_box:
        point = obj.matrix_world @ Vector(corner)
        lo = Vector(map(min, lo, point))
        hi = Vector(map(max, hi, point))
print("BOUNDS", list(lo), list(hi), "SIZE", list(hi - lo), flush=True)
for obj in objects:
    print("MESH", obj.name, "vertices", len(obj.data.vertices), "faces", len(obj.data.polygons), flush=True)

scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 24
scene.cycles.use_denoising = True
scene.render.resolution_x = 800
scene.render.resolution_y = 800
scene.render.resolution_percentage = 100
scene.render.film_transparent = False
scene.view_settings.view_transform = "AgX"
world = bpy.data.worlds.new("Studio")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.4, 0.45, 0.5, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.5
scene.world = world
centre = (lo + hi) * 0.5
size = max(hi - lo)
for name, direction, power, scale in [
    ("Key", (1, -2, 3), 350, 2),
    ("Fill", (-2, -1, 1), 150, 2),
    ("Rim", (0, 2, 3), 250, 1.5),
]:
    light = bpy.data.objects.new(name, bpy.data.lights.new(name, "AREA"))
    scene.collection.objects.link(light)
    light.location = centre + Vector(direction) * size
    light.data.energy = power * size * size
    light.data.shape = "DISK"
    light.data.size = size * scale
    light.rotation_euler = (centre - light.location).to_track_quat("-Z", "Y").to_euler()

camera = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
scene.collection.objects.link(camera)
scene.camera = camera
camera.data.type = "ORTHO"
camera.data.ortho_scale = size * 1.32
shots = [
    ("front", (0, -3, 0)),
    ("back", (0, 3, 0)),
    ("side", (3, 0, 0)),
    ("closed", (1.5, -3, 1.4)),
]
if any(o.name == "ChestLid" for o in objects):
    shots += [("open", (1.5, -3, 1.4)), ("open_back", (1.5, 3, 1.4))]
for tag, direction in shots:
    lid = bpy.data.objects.get("ChestLid")
    if lid is not None:
        lid.rotation_mode = "XYZ"
        lid.rotation_euler.x = math.radians(-108) if tag.startswith("open") else 0
    bpy.context.view_layer.update()
    corners = [o.matrix_world @ Vector(c) for o in objects for c in o.bound_box]
    shot_lo = Vector(min(p[i] for p in corners) for i in range(3))
    shot_hi = Vector(max(p[i] for p in corners) for i in range(3))
    shot_centre = (shot_lo + shot_hi) * 0.5
    shot_size = max(shot_hi - shot_lo)
    camera.data.ortho_scale = shot_size * 1.6
    camera.location = shot_centre + Vector(direction) * shot_size
    camera.rotation_euler = (shot_centre - camera.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = str(out / (tag + ".png"))
    bpy.ops.render.render(write_still=True)
    print("SHOT", scene.render.filepath, flush=True)
