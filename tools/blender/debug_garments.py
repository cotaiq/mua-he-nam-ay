import bpy
for n in ("Shirt", "Shorts", "SuperHero_Male"):
    o = bpy.data.objects[n]
    vs = [v.co for v in o.data.vertices]
    print(n, "verts", len(vs), "z", round(min(v.z for v in vs), 3), round(max(v.z for v in vs), 3))
    for zc in (0.36, 0.40, 0.45, 0.50, 0.55, 0.60, 0.64, 0.66, 0.68, 0.70, 0.74, 0.80):
        row = [v for v in vs if abs(v.z - zc) < 0.008]
        if row:
            print("   z=%.2f x[%.3f..%.3f] n=%d" % (zc, min(v.x for v in row), max(v.x for v in row), len(row)))
