# Hair masks of the four axis views (dark, unsaturated pixels of the figure) for build_boy2.py, which uses
# them to say which part of the carved head is hair and which is skin.
#   python tools/blender/prep_hair.py   -> artifacts/blender/views/<name>_hair.npy (+ hair_check.png)
import numpy as np
from PIL import Image

A = r"D:\game\artifacts\blender\views"
row = []
for n in ("front", "left", "back", "right"):
    im = np.array(Image.open(A + r"\%s.png" % n).convert("RGBA")).astype(float)
    rgb, a = im[..., :3], im[..., 3]
    lum = rgb @ np.array([0.299, 0.587, 0.114])
    spread = rgb.max(-1) - rgb.min(-1)
    hair = (a > 128) & (lum < 118) & (spread < 60)
    np.save(A + r"\%s_hair.npy" % n, hair)
    vis = np.full(im.shape[:2] + (3,), 255, np.uint8)
    vis[a > 128] = (200, 200, 200)
    vis[hair] = (40, 30, 30)
    row.append(Image.fromarray(vis))
sheet = Image.new("RGB", (sum(r.width for r in row), row[0].height), "white")
x = 0
for r in row:
    sheet.paste(r, (x, 0))
    x += r.width
sheet.save(A + r"\hair_check.png")
print("hair masks written")
