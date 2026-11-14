# From the six masks of tools/blender/prep_views.py: per-view scale and registration, and the
# silhouette targets the body is fitted to. Writes artifacts/blender/views/<name>_mask.npy and targets.json.
#   python tools/blender/prep_targets.py
import json
import numpy as np
from PIL import Image

A = r"D:\game\artifacts\blender\views"
H_M = 1.30
info = json.load(open(A + r"\views.json"))
out = {"views": {}, "front": {}, "side": {}}

for name, i in info.items():
    m = np.array(Image.open(A + r"\%s_mask.png" % name)) > 128
    np.save(A + r"\%s_mask.npy" % name, m)
    s = H_M / (i["bottom"] - i["top"])

    def row(z):
        y = int(round(i["bottom"] - z / s))
        return np.where(m[y])[0] if 0 <= y < m.shape[0] else np.array([], int)

    if name in ("front", "back"):
        # the hands' tips: the widest row is the arm line
        widest = max(range(m.shape[0]), key=lambda y: m[y].sum() and (np.where(m[y])[0].max() - np.where(m[y])[0].min()))
        xs = np.where(m[widest])[0]
        u0 = (xs.min() + xs.max()) / 2.0
    else:
        # the torso's middle (front to back / across) at shirt height
        xs = np.concatenate([row(z) for z in (0.66, 0.68, 0.70, 0.72)])
        u0 = (np.percentile(xs, 2) + np.percentile(xs, 98)) / 2.0
    out["views"][name] = {"s": s, "u0": float(u0), "bottom": i["bottom"], "w": m.shape[1], "h": m.shape[0]}

# front: torso half width above the crotch, each leg's centre and half width below it
fi = out["views"]["front"]
fm = np.load(A + r"\front_mask.npy")
for k in range(0, 96):
    z = k * 0.01
    y = int(round(fi["bottom"] - z / fi["s"]))
    xs = np.where(fm[y])[0]
    if len(xs) == 0:
        continue
    # runs of the row
    runs = []
    start = xs[0]
    for a, b in zip(xs[:-1], xs[1:]):
        if b != a + 1:
            runs.append((start, a))
            start = b
    runs.append((start, xs[-1]))
    c = fi["u0"]
    mid = [r for r in runs if r[0] <= c <= r[1]]
    if mid and not (0.76 <= z <= 0.89):
        a, b = mid[0]
        out["front"][str(k)] = {"half": float((b - a) / 2 * fi["s"]), "centre": float(((a + b) / 2 - c) * fi["s"])}
    elif not mid and z < 0.5:
        left = [r for r in runs if r[1] < c]
        right = [r for r in runs if r[0] > c]
        if left and right:
            L = max(left, key=lambda r: r[1] - r[0])
            R = max(right, key=lambda r: r[1] - r[0])
            lc = ((R[0] + R[1]) / 2 - c) * fi["s"]  # +x = the character's left = image right
            rc = (c - (L[0] + L[1]) / 2) * fi["s"]
            out["front"][str(k)] = {"leg_centre": float((lc + rc) / 2), "leg_half": float(((L[1] - L[0]) + (R[1] - R[0])) / 4 * fi["s"])}

# side (left view, image u -> +y): front and back edge of the body
si = out["views"]["left"]
sm = np.load(A + r"\left_mask.npy")
for k in range(0, 96):
    z = k * 0.01
    if 0.76 <= z <= 0.89:
        continue  # the arm, seen end on, covers the shoulders
    y = int(round(si["bottom"] - z / si["s"]))
    xs = np.where(sm[y])[0]
    if len(xs) == 0:
        continue
    out["side"][str(k)] = {"front": float((xs.min() - si["u0"]) * si["s"]), "back": float((xs.max() - si["u0"]) * si["s"])}

json.dump(out, open(A + r"\targets.json", "w"), indent=1)
for n, v in out["views"].items():
    print(n, {k: round(x, 4) if isinstance(x, float) else x for k, x in v.items()})
for k in ("10", "20", "30", "40", "45", "50", "55", "60", "65", "70", "75", "92", "94"):
    print(k, out["front"].get(k), out["side"].get(k))

# carve masks: the ears cut off the front and back outlines (the head is carved narrower, the ears are added
# as their own pieces); the ear box for build_boy2.py
EAR_CLIP = [(0.945, 0.090), (0.97, 0.104), (1.00, 0.117), (1.03, 0.128), (1.055, 0.140), (1.075, 0.158), (1.095, 0.180)]
for name in ("front", "back"):
    v = out["views"][name]
    m = np.load(A + r"\%s_mask.npy" % name).copy()
    for y in range(m.shape[0]):
        z = (v["bottom"] - y) * v["s"]
        if 0.945 <= z <= 1.095:
            hw = float(np.interp(z, [a for a, _ in EAR_CLIP], [b for _, b in EAR_CLIP]))
            xs = np.arange(m.shape[1])
            m[y, np.abs((xs - v["u0"]) * v["s"]) > hw] = False
    np.save(A + r"\%s_carve.npy" % name, m)
out["ear"] = {"x_in": 0.112, "x_out": 0.166, "z0": 0.955, "z1": 1.038, "y": -0.012}
json.dump(out, open(A + r"\targets.json", "w"), indent=1)
print("carve masks written")
