import bpy, json, math
from mathutils import Vector
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=r"D:\game\assets\thirdparty\quaternius\characters\Superhero_Male_FullBody.gltf")
body = bpy.data.objects["SuperHero_Male"]
me = body.data
vs = [body.matrix_world @ v.co for v in me.vertices]
zs = [v.z for v in vs]
print("Z range", min(zs), max(zs))
print("X range", min(v.x for v in vs), max(v.x for v in vs), "Y range", min(v.y for v in vs), max(v.y for v in vs))
# head vertices: weight to Head/neck_01 > 0.5
gi = {g.index: g.name for g in body.vertex_groups}
def dom(v):
    best = max(v.groups, key=lambda g: g.weight)
    return gi[best.group]
head = [vs[v.index] for v in me.vertices if v.groups and dom(v) in ("Head",)]
print("Head verts", len(head), "z", min(p.z for p in head), max(p.z for p in head), "x", min(p.x for p in head), max(p.x for p in head), "y", min(p.y for p in head), max(p.y for p in head))
# width of body at several heights (excluding arms: |x|<0.3)
for z in (0.05, 0.3, 0.55, 0.8, 0.97, 1.1, 1.3, 1.45):
    row = [p for p in vs if abs(p.z - z) < 0.02 and abs(p.x) < 0.45]
    if row:
        print("z=%.2f x[%.3f..%.3f] y[%.3f..%.3f] n=%d" % (z, min(p.x for p in row), max(p.x for p in row), min(p.y for p in row), max(p.y for p in row), len(row)))
print("UV layers", [u.name for u in me.uv_layers], "polys", len(me.polygons), "mats", [m.name for m in me.materials])
print("tris", sum(len(p.vertices) - 2 for p in me.polygons))
# arm dims: hand tip x
print("hand tips x", min(p.x for p in vs), max(p.x for p in vs))
for o in bpy.data.objects:
    if o.type == "MESH":
        print(o.name, "tris", sum(len(p.vertices) - 2 for p in o.data.polygons), "dims", tuple(round(x, 3) for x in o.dimensions))
