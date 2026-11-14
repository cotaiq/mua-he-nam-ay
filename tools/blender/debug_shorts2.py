import bpy
import numpy as np
o = bpy.data.objects["Shorts"]
v = np.array([list(x.co) for x in o.data.vertices])
print("shorts verts", len(v), "z", v[:,2].min(), v[:,2].max(), "x", v[:,0].min(), v[:,0].max(), "y", v[:,1].min(), v[:,1].max())
far = v[np.abs(v[:,0]) > 0.2]
print("far verts", len(far), far[:5])
b = bpy.data.objects["Body"]
bv = np.array([list(x.co) for x in b.data.vertices])
for z in (0.30, 0.32, 0.34, 0.36, 0.40):
    s = bv[np.abs(bv[:,2]-z) < 0.006]
    print("body z", z, "n", len(s), "x", s[:,0].min() if len(s) else None, s[:,0].max() if len(s) else None)
