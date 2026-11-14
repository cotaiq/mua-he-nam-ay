"""tools/ui/measure_hud.py <capture.png> — per HUD element, the ink's bounding
box in the reference picture and in the capture (downscaled to 1672 x 940),
and the difference in reference px (dx0 dy0 dx1 dy1)."""
import sys
import numpy as np
from PIL import Image
ref = np.asarray(Image.open("artifacts/ui/hud_ref.png").convert("RGB")).astype(int)
cap = np.asarray(Image.open(sys.argv[1]).convert("RGB").resize((1672, 940), Image.LANCZOS)).astype(int)
def white(a): return a.min(2) > 205
def cream(a): return (a.mean(2) > 170) & (a[..., 0] - a[..., 2] > 12) & (a.min(2) > 150)
def gold(a): return (a[..., 0] > 200) & (a[..., 1] > 150) & (a[..., 2] < 130)
def redfill(a): return (a[..., 0] > 220) & (a[..., 1] < 130) & (a[..., 2] < 100)
def yellow(a): return (a[..., 0] > 230) & (a[..., 1] > 170) & (a[..., 2] < 110)
def cyan(a): return (a[..., 0] < 120) & (a[..., 1] > 200) & (a[..., 2] > 235)
def dark(a): return a.mean(2) < 60
E = [("title", (110, 10, 330, 56), white), ("hp text", (240, 58, 345, 79), white), ("hp fill", (100, 50, 460, 82), redfill),
     ("st fill", (100, 82, 460, 98), yellow), ("chi fill", (100, 99, 460, 116), cyan), ("badge digits", (64, 70, 104, 106), gold),
     ("swords", (18, 18, 70, 80), cream),
     ("gift", (1284, 24, 1340, 84), cream), ("shop", (1356, 24, 1414, 84), cream), ("bag", (1432, 24, 1488, 84), cream),
     ("bell", (1506, 24, 1560, 84), cream), ("menu", (1584, 24, 1640, 84), cream),
     ("287", (1480, 100, 1540, 130), white), ("4", (1600, 100, 1640, 130), white),
     ("q title", (1395, 160, 1615, 195), gold), ("q sub", (1380, 197, 1665, 226), white), ("q ring", (1615, 160, 1655, 195), white),
     ("trophy", (22, 212, 82, 272), cream), ("people", (20, 286, 82, 348), cream), ("pin", (28, 364, 70, 422), cream),
     ("chat text", (750, 860, 1050, 900), white), ("book", (552, 856, 600, 900), cream), ("bag small", (616, 856, 662, 900), cream),
     ("pause", (688, 856, 726, 900), cream), ("sun", (25, 675, 85, 735), lambda a: (a[..., 0] > 200) & (a[..., 1] > 160) & (a[..., 2] < 140)),
     ("joy rim", (30, 725, 215, 905), lambda a: a.min(2) > 150)]
for name, (x0, y0, x1, y1), f in E:
    out = []
    for a in (ref, cap):
        m = f(a[y0:y1, x0:x1])
        ys, xs = np.nonzero(m)
        out.append(None if len(xs) < 3 else (xs.min() + x0, ys.min() + y0, xs.max() + x0, ys.max() + y0))
    r, c = out
    if r is None or c is None:
        print(f"{name:12} ref {r} cap {c}")
        continue
    d = tuple(int(c[i] - r[i]) for i in range(4))
    print(f"{name:12} ref {tuple(int(v) for v in r)}  cap {tuple(int(v) for v in c)}  d {d}  w {r[2]-r[0]}->{c[2]-c[0]} h {r[3]-r[1]}->{c[3]-c[1]}")

# core colours (the brightest third of each mask)
for name, (x0, y0, x1, y1), f in [("q title gold", (1395, 160, 1615, 195), gold), ("badge gold", (64, 70, 104, 106), gold)]:
    for tag, a in (("ref", ref), ("cap", cap)):
        c = a[y0:y1, x0:x1]
        m = f(c)
        px = c[m]
        if len(px):
            lum = px.mean(1)
            top = px[lum >= np.percentile(lum, 66)]
            print(name, tag, top.mean(0).round())
