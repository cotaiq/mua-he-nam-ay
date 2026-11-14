"""Decimate a textured GLB to a triangle budget (UVs and texture kept).

    blender -b --python tools/boy/decimate_glb.py -- in.glb out.glb 42000
"""
import os
import sys

import bpy

src, dst, budget = sys.argv[sys.argv.index("--") + 1:][:3]
budget = int(budget)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
mesh = [o for o in bpy.data.objects if o.type == "MESH"][0]
bpy.context.view_layer.objects.active = mesh
mesh.select_set(True)
tris = sum(len(p.vertices) - 2 for p in mesh.data.polygons)
mod = mesh.modifiers.new("Decimate", "DECIMATE")
mod.decimate_type = "COLLAPSE"
mod.ratio = min(1.0, budget / tris)
mod.use_collapse_triangulate = True
bpy.ops.object.modifier_apply(modifier=mod.name)
for p in mesh.data.polygons:
    p.use_smooth = True
print("DECIMATE tris %d -> %d" % (tris, sum(len(p.vertices) - 2 for p in mesh.data.polygons)))
bpy.ops.export_scene.gltf(filepath=dst, use_selection=True, export_format="GLB", export_yup=True,
                          export_apply=True, export_image_format="JPEG", export_jpeg_quality=92)
print("DECIMATE wrote %s %d KB" % (dst, os.path.getsize(dst) // 1024))
