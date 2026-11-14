"""tools/meshy/glb_stats.py <glb> [y_below] — vertex positions of a Meshy glb
(Godot axes): bbox, and a histogram along X of the vertices under y_below
(where the bogies / wheels are)."""
import struct
import sys

import numpy as np
import pygltflib


def positions(path):
    g = pygltflib.GLTF2().load(path)
    blob = g.binary_blob()
    out = []
    for m in g.meshes:
        for p in m.primitives:
            acc = g.accessors[p.attributes.POSITION]
            bv = g.bufferViews[acc.bufferView]
            off = (bv.byteOffset or 0) + (acc.byteOffset or 0)
            arr = np.frombuffer(blob, dtype=np.float32, count=acc.count * 3, offset=off).reshape(-1, 3)
            out.append(arr)
    return np.concatenate(out)


if __name__ == "__main__":
    v = positions(sys.argv[1])
    print("bbox", v.min(0).round(3), v.max(0).round(3), "n", len(v))
    yb = float(sys.argv[2]) if len(sys.argv) > 2 else None
    if yb is not None:
        sel = v[v[:, 1] < yb]
        h, e = np.histogram(sel[:, 0], bins=38, range=(-0.95, 0.95))
        for c, a in zip(h, e):
            print("%6.2f %s" % (a, "#" * int(c / max(1, h.max()) * 60)))
