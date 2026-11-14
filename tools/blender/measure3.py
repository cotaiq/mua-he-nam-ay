import bpy
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=r"D:\game\assets\thirdparty\quaternius\characters\Superhero_Male_FullBody.gltf")
body = bpy.data.objects["SuperHero_Male"]
vs = [v.co for v in body.data.vertices if abs(v.co.x) < 0.012 and 1.56 < v.co.z < 1.78 and v.co.y < 0.0]
rows = {}
for p in vs:
    k = round(p.z / 0.006)
    rows[k] = min(rows.get(k, 9), p.y)
for k in sorted(rows):
    print("z=%.3f front_y=%.4f" % (k * 0.006, rows[k]))
