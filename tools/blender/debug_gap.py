import bpy
for n in ("SuperHero_Male", "Shorts", "Shirt"):
    o = bpy.data.objects[n]
    me = o.data
    cover = []
    for p in me.polygons:
        zs = [me.vertices[i].co.z for i in p.vertices]
        if min(zs) < 0.636 < max(zs):
            cover.append(p)
    print(n, "polys covering z=0.636:", len(cover))
    if cover:
        xs = []
        for p in cover:
            for i in p.vertices:
                xs.append(me.vertices[i].co.x)
        print("   x range of those", min(xs), max(xs), "normals y sample", [round(p.normal.y, 2) for p in cover[:8]])
