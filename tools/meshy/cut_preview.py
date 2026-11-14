"""tools/meshy/cut_preview.py <name> — the cuts of a model in assets/meshy/fit.json
drawn the way game/world/MeshyFit.gd sorts the triangles (a triangle goes to
the first cut that holds its centre (a wheel: all three corners), the rest stay on the body): side (x-y)
and top (x-z) views in the model's own units, one colour per piece →
artifacts/meshy_assets/zoom/cuts_<name>.png. Used to check that a wheel takes
its tyre and spokes and nothing of the chain, a fork its mudguard, etc."""
import json
import math
import sys
from pathlib import Path

import numpy as np
import pygltflib
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parents[2]


def triangles(path):
    g = pygltflib.GLTF2().load(str(path))
    blob = g.binary_blob()
    out = []

    def acc_arr(i, comps, dtype):
        acc = g.accessors[i]
        bv = g.bufferViews[acc.bufferView]
        off = (bv.byteOffset or 0) + (acc.byteOffset or 0)
        return np.frombuffer(blob, dtype=dtype, count=acc.count * comps, offset=off).reshape(-1, comps) if comps > 1 else np.frombuffer(blob, dtype=dtype, count=acc.count, offset=off)

    for m in g.meshes:
        for p in m.primitives:
            pos = acc_arr(p.attributes.POSITION, 3, np.float32)
            if p.indices is not None:
                acc = g.accessors[p.indices]
                dt = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32}[acc.componentType]
                idx = acc_arr(p.indices, 1, dt).astype(np.int64)
            else:
                idx = np.arange(len(pos))
            out.append(pos[idx.reshape(-1, 3)])
    return np.concatenate(out)


def in_cut(p, cut, area=None, nrm=None):
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    if isinstance(cut, list):
        b = cut
        return (x >= b[0]) & (x <= b[1]) & (y >= b[2]) & (y <= b[3]) & (z >= b[4]) & (z <= b[5])
    ok = np.ones(len(p), bool)
    if "z" in cut:
        ok &= (z >= cut["z"][0]) & (z <= cut["z"][1])
    if "big" in cut:
        return ok & (area >= cut["big"]) & (np.abs(nrm[:, 0]) < 0.95) & (np.abs(nrm[:, 1]) < 0.95)
    if "any" in cut:
        hit = np.zeros(len(p), bool)
        for c in cut["any"]:
            hit |= in_cut(p, c, area, nrm)
        for c in cut.get("not", []):
            hit &= ~in_cut(p, c, area, nrm)
        return ok & hit
    if "cyl" in cut:
        c = cut["cyl"]
        vx, vy = x - c[0], y - c[1]
        r = np.hypot(vx, vy)
        m = (r <= c[2]) & (r >= cut.get("r0", 0.0))
        if "ang" in cut:
            a = np.degrees(np.arctan2(vy, vx))
            a0, a1 = cut["ang"]
            m &= np.mod(a - a0, 360.0) <= np.mod(a1 - a0, 360.0)
        return ok & m
    if "half" in cut:
        h = cut["half"]
        n = np.array(h[2:4], float)
        n /= np.linalg.norm(n)
        return ok & ((x - h[0]) * n[0] + (y - h[1]) * n[1] >= -cut.get("off", 0.0))
    if "seg" in cut:
        s = cut["seg"]
        a = np.array(s[0:2])
        b = np.array(s[2:4])
        q = np.c_[x, y]
        t = np.clip(((q - a) @ (b - a)) / max(((b - a) ** 2).sum(), 1e-9), 0, 1)
        d = np.linalg.norm(q - (a + t[:, None] * (b - a)), axis=1)
        return ok & (d <= s[4])
    return np.zeros(len(p), bool)


def main():
    name = sys.argv[1]
    spec = json.loads((ROOT / "assets/meshy/fit.json").read_text(encoding="utf-8"))[name]
    tris = triangles(ROOT / "assets/meshy" / spec["group"] / (name + ".glb"))
    cen = tris.mean(axis=1)
    cr = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    area = np.linalg.norm(cr, axis=1) * 0.5
    nrm = cr / (np.linalg.norm(cr, axis=1, keepdims=True) + 1e-12)
    owner = np.full(len(tris), -1)
    for i, c in enumerate(spec.get("cut", [])):
        m = (owner < 0) & in_cut(cen, c, area, nrm)
        if isinstance(c, dict) and "cyl" in c:  # a wheel takes a triangle only with all three corners inside
            for k in range(3):
                m &= in_cut(tris[:, k], c, area, nrm)
        owner[m] = i
    labels = spec.get("parts", [str(i) for i in range(len(spec.get("cut", [])))])
    cols = ["#d62728", "#1f77b4", "#2ca02c", "#9467bd", "#ff7f0e", "#e377c2", "#17becf", "#bcbd22"]
    fig, axs = plt.subplots(1, 2, figsize=(22, 9))
    for ax, (i, j, t) in zip(axs, ((0, 1, "side x-y"), (0, 2, "top x-z"))):
        b = tris[owner < 0]
        ax.scatter(b[:, :, i].ravel(), b[:, :, j].ravel(), s=0.2, c="#bbbbbb")
        for k in range(len(labels)):
            pk = tris[owner == k]
            if len(pk):
                ax.scatter(pk[:, :, i].ravel(), pk[:, :, j].ravel(), s=0.4, c=cols[k % len(cols)], label="%s (%d)" % (labels[k], len(pk)))
        ax.set_aspect("equal")
        ax.grid(True, lw=0.3)
        ax.set_title(t)
        ax.legend(markerscale=12, loc="upper right")
    out = ROOT / "artifacts/meshy_assets/zoom" / ("cuts_%s.png" % name)
    out.parent.mkdir(parents=True, exist_ok=True)
    plt.tight_layout()
    plt.savefig(out, dpi=75)
    print(out)


if __name__ == "__main__":
    main()
