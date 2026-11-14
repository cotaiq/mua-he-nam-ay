"""tools/meshy/blender_lods.py — the finishing half of the Meshy LODs, run by
tools/meshy/make_lods.py inside Blender (-b) after tools/meshy/SimplifyShapes.gd
(Godot, headless) has simplified each model's welded shape. For each shape it
takes the normals of the full model (Data Transfer, nearest face interpolated:
the simplified faces are tilted, their own normals would crumple), gives it UVs
of its own and bakes the full model's colour onto them: assets/meshy/<group>/
lod/<name>_l<i>.glb (no material) + <name>_l<i>.png, which
game/world/MeshyFit.gd `lod_mesh` puts on a copy of the full model's material.

Why not keep the model's UVs: Meshy's atlas puts ~95 % of the vertices on a UV
seam, so a decimation that keeps them either tears the model into flaps
(unwelded) or smears the texture across the seams (welded): the "crumpled" far
houses and boats.

A far level can instead be a proxy made here ("vox:<voxel>:<share>:<floor>:<px>"):
the model voxel-remeshed (voxel = that share of its diagonal) into one closed
skin and collapsed to <share> of its triangles (never under <floor>). Godot's
simplifier stops at ~20 % on Meshy's finned meshes; past 200 m a house is
~30 px tall and only its outline and colours count.

    blender -b --python tools/meshy/blender_lods.py -- <src.glb> <dst_dir> <shape.glb>:<px> | vox:... [...] [-- <src.glb> ...]
"""
import math
import os
import sys

import bmesh
import bpy

args = sys.argv[sys.argv.index("--") + 1:]
jobs = []
cur = []
for a in args:
    if a == "--":
        if cur:
            jobs.append(cur)
        cur = []
    else:
        cur.append(a)
if cur:
    jobs.append(cur)


def count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def imported(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    meshes = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    # world space, so the two imports line up whatever their node transforms
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return obj


def proxy(full, voxel, share, floor):
    """A closed, coarse copy of `full`: welded, voxel-remeshed, collapsed."""
    obj = full.copy()
    obj.data = full.data.copy()
    bpy.context.scene.collection.objects.link(obj)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(obj.data)
    bm.free()
    lo = [min(v.co[i] for v in obj.data.vertices) for i in range(3)]
    hi = [max(v.co[i] for v in obj.data.vertices) for i in range(3)]
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    rm = obj.modifiers.new("Remesh", "REMESH")
    rm.mode = "VOXEL"
    rm.voxel_size = math.dist(lo, hi) * voxel
    bpy.ops.object.modifier_apply(modifier=rm.name)
    dec = obj.modifiers.new("Decimate", "DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = min(1.0, max(share * count(full), floor) / max(1, count(obj)))
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=dec.name)
    bpy.ops.object.shade_flat()
    return obj


def bake(lod, full, px, png):
    """Fresh UVs on `lod` and the base colour of `full` (no light) baked onto
    them, saved to `png`."""
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 4
    bpy.ops.object.select_all(action="DESELECT")
    lod.select_set(True)
    bpy.context.view_layer.objects.active = lod
    for uv in list(lod.data.uv_layers):
        lod.data.uv_layers.remove(uv)
    lod.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=8.0 / px)
    bpy.ops.object.mode_set(mode="OBJECT")
    img = bpy.data.images.new("bake", px, px, alpha=False)
    mat = bpy.data.materials.new("lod")
    mat.use_nodes = True
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = img
    mat.node_tree.nodes.active = tex
    lod.data.materials.clear()
    lod.data.materials.append(mat)
    lo = [min(v[i] for v in full.bound_box) for i in range(3)]
    hi = [max(v[i] for v in full.bound_box) for i in range(3)]
    diag = math.dist(lo, hi)
    full.select_set(True)
    lod.select_set(True)
    bpy.context.view_layer.objects.active = lod
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, use_selected_to_active=True,
                        cage_extrusion=diag * 0.02, max_ray_distance=0.0, margin=8, target="IMAGE_TEXTURES")
    img.filepath_raw = png
    img.file_format = "PNG"
    img.save()
    lod.data.materials.clear()


for job in jobs:
    src, dst_dir = job[0], job[1]
    name = os.path.splitext(os.path.basename(src))[0]
    os.makedirs(dst_dir, exist_ok=True)
    for li, level in enumerate(job[2:]):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        full = imported(src)
        if level.startswith("vox:"):
            _, voxel, share, floor, px = level.split(":")
            lod = proxy(full, float(voxel), float(share), float(floor))
        else:
            shape, px = level.rsplit(":", 1)
            lod = imported(shape)
            for poly in lod.data.polygons:
                poly.use_smooth = True
            dt = lod.modifiers.new("Normals", "DATA_TRANSFER")
            dt.object = full
            dt.use_loop_data = True
            dt.data_types_loops = {"CUSTOM_NORMAL"}
            dt.loop_mapping = "POLYINTERP_NEAREST"
            bpy.context.view_layer.objects.active = lod
            bpy.ops.object.modifier_apply(modifier=dt.name)
        png = os.path.join(dst_dir, "%s_l%d.png" % (name, li + 1))
        bake(lod, full, int(px), png)
        bpy.ops.object.select_all(action="DESELECT")
        lod.select_set(True)
        dst = os.path.join(dst_dir, "%s_l%d.glb" % (name, li + 1))
        bpy.ops.export_scene.gltf(filepath=dst, use_selection=True, export_format="GLB", export_yup=True,
                                  export_apply=True, export_image_format="NONE", export_materials="NONE")
        print("LOD %s l%d tris %d -> %d (%d KB, %s px)" % (name, li + 1, count(full), count(lod), os.path.getsize(dst) // 1024, px))
