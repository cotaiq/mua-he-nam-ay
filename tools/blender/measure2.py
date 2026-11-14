import bpy
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=r"D:\game\assets\thirdparty\quaternius\characters\Superhero_Male_FullBody.gltf")
for n in ("Eyes", "Eyebrows"):
    o = bpy.data.objects[n]
    vs = [o.matrix_world @ v.co for v in o.data.vertices]
    print(n, "x", min(v.x for v in vs), max(v.x for v in vs), "y", min(v.y for v in vs), max(v.y for v in vs), "z", min(v.z for v in vs), max(v.z for v in vs))
body = bpy.data.objects["SuperHero_Male"]
vs = [body.matrix_world @ v.co for v in body.data.vertices]
# nose tip: most negative y among head verts; mouth: look at y extremes by z band
head = [v for v in vs if v.z > 1.576]
tip = min(head, key=lambda p: p.y)
print("nose tip", tuple(round(c, 3) for c in tip))
for z in [1.58, 1.62, 1.66, 1.70, 1.74, 1.78, 1.80]:
    row = [p for p in head if abs(p.z - z) < 0.01]
    if row:
        print("head z=%.2f x[%.3f..%.3f] y[%.3f..%.3f]" % (z, min(p.x for p in row), max(p.x for p in row), min(p.y for p in row), max(p.y for p in row)))
# boots: what is at foot level
foot = [p for p in vs if p.z < 0.1 and abs(p.x) < 0.3]
print("foot x", min(p.x for p in foot), max(p.x for p in foot), "y", min(p.y for p in foot), max(p.y for p in foot))
me = body.data
print("materials per poly", set(p.material_index for p in me.polygons))
