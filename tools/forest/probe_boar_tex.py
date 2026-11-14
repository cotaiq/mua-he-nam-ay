"""Diagnostic only: what the Boar GLB texture actually contains, and the UV
range the mesh uses. Run: python -I tools/forest/probe_boar_tex.py
"""
import struct
import sys
import io

import numpy as np
from PIL import Image

path = sys.argv[1] if len(sys.argv) > 1 else "assets/characters/animals/Boar.glb"
d = open(path, "rb").read()
ln = struct.unpack("<I", d[12:16])[0]
j = __import__("json").loads(d[20:20 + ln])
bin_off = 20 + ln + 8
buf = d[bin_off:]

def acc(i):
    a = j["accessors"][i]
    bv = j["bufferViews"][a["bufferView"]]
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    n = a["count"]
    ct = a["componentType"]
    t = a["type"]
    comps = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[t]
    fmt = {5126: "f", 5125: "I", 5123: "H", 5121: "B"}[ct]
    size = struct.calcsize("<" + fmt)
    stride = bv.get("byteStride", comps * size)
    out = np.zeros((n, comps), dtype=np.float64 if fmt == "f" else np.int64)
    for k in range(n):
        vals = struct.unpack_from("<" + fmt * comps, buf, off + k * stride)
        out[k] = vals
    return out

for mi, mesh in enumerate(j["meshes"]):
    for pi, pr in enumerate(mesh["primitives"]):
        print("mesh", mi, "prim", pi, "attrs", sorted(pr["attributes"]), "mat", pr.get("material"))
pr = j["meshes"][0]["primitives"][0]
if "TEXCOORD_0" not in pr["attributes"]:
    sys.exit("no TEXCOORD_0 on mesh 0")
uv = acc(pr["attributes"]["TEXCOORD_0"])
pos = acc(pr["attributes"]["POSITION"])
print("uv min", uv.min(axis=0), "max", uv.max(axis=0), "n", len(uv))
print("pos min", pos.min(axis=0), "max", pos.max(axis=0))
img = j["images"][0]
bv = j["bufferViews"][img["bufferView"]]
off = bv.get("byteOffset", 0)
im = Image.open(io.BytesIO(buf[off:off + bv["byteLength"]])).convert("RGB")
a = np.asarray(im).astype(np.float32)
print("image", im.size, "mean", a.mean(axis=(0, 1)), "max", a.max(axis=(0, 1)))
# Is the texture mostly one flat colour? Histogram of luminance.
lum = a.mean(axis=2)
print("lum p1/p50/p99", np.percentile(lum, 1), np.percentile(lum, 50), np.percentile(lum, 99))
