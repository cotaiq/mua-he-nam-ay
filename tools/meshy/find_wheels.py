"""tools/meshy/find_wheels.py <glb> [n_axles] — finds the wheels of a Meshy
vehicle (Godot axes, model units, long axis X): the ground contacts near the
lowest y form one cluster per axle; the cluster's width at two heights over
the ground gives the wheel radius (a circle: half-width w at height d means
r = (w^2 + d^2) / 2d). Prints axle x, radius, z span (left / right tyres)."""
import sys

import numpy as np

sys.path.insert(0, __file__.rsplit("\\", 1)[0].rsplit("/", 1)[0])
from glb_stats import positions  # noqa: E402


def clusters(xs, gap):
    xs = np.sort(xs)
    out = []
    start = xs[0]
    prev = xs[0]
    for x in xs[1:]:
        if x - prev > gap:
            out.append((start, prev))
            start = x
        prev = x
    out.append((start, prev))
    return out


v = positions(sys.argv[1])
ymin = v[:, 1].min()
H = v[:, 1].max() - ymin
print("ymin %.3f height %.3f" % (ymin, H))
for d in (0.01, 0.03, 0.06):
    band = v[v[:, 1] < ymin + d * H]
    cl = [c for c in clusters(band[:, 0], 0.04) if c[1] - c[0] > 0.005]
    desc = []
    for a, b in cl:
        sel = band[(band[:, 0] >= a) & (band[:, 0] <= b)]
        w = (b - a) / 2
        dd = d * H
        r = (w * w + dd * dd) / (2 * dd)
        desc.append("x %.3f..%.3f (c %.3f) z %.3f..%.3f r~%.3f" % (a, b, (a + b) / 2, sel[:, 2].min(), sel[:, 2].max(), r))
    print("d=%.2fH:" % d, " | ".join(desc))

# the tyre's outer face: vertices near the tyre's outermost z, close to the axle
print("tyre faces:")
band = v[v[:, 1] < ymin + 0.01 * H]
for a, b in [c for c in clusters(band[:, 0], 0.04) if c[1] - c[0] > 0.02]:
    c = (a + b) / 2
    sel0 = band[(band[:, 0] >= a) & (band[:, 0] <= b)]
    zt = np.abs(sel0[:, 2]).max()
    near = v[(np.abs(v[:, 0] - c) < 0.4) & (v[:, 1] < ymin + 0.7 * H)]
    for zlo in (0.0, 0.5):
        if zt < 0.06:  # a bike: the whole thin wheel
            face = near[np.abs(near[:, 2]) <= zt + 0.002]
        else:
            face = near[np.abs(near[:, 2]) >= zt * (0.9 if zlo == 0.0 else 0.95)]
        # keep the connected run of x round c: drop points far beyond the gap
        xs = np.sort(face[:, 0])
        print("  axle %.3f |z| %.3f: face x %.3f..%.3f y %.3f..%.3f -> r(x) %.3f r(y) %.3f centre y %.3f" % (
            c, zt, face[:, 0].min(), face[:, 0].max(), face[:, 1].min(), face[:, 1].max(),
            (face[:, 0].max() - face[:, 0].min()) / 2, (face[:, 1].max() - face[:, 1].min()) / 2,
            (face[:, 1].max() + face[:, 1].min()) / 2))
        break
