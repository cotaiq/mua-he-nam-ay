# Contact strip: overlay (grey both, red model only, blue picture only) + front, three-quarter, back, face.
from PIL import Image
import numpy as np
A = r"D:\game\artifacts\blender"
ref = Image.open(A + r"\reference_front.png").convert("RGBA")
ren = Image.open(A + r"\front_exact.png").convert("RGBA")
a = np.array(ref)[..., 3] > 128
b = np.array(ren)[..., 3] > 128
out = np.zeros(a.shape + (3,), np.uint8) + 255
out[a & b] = (170, 170, 170); out[b & ~a] = (230, 60, 60); out[a & ~b] = (60, 90, 230)
print("both", (a & b).sum(), "model only", (b & ~a).sum(), "ref only", (a & ~b).sum())
tiles = [Image.fromarray(out).resize((543, 724))]
for n in ("front", "three_q", "back", "face"):
    tiles.append(Image.open(A + r"\view_%s.png" % n).convert("RGB").resize((560, 720)))
s = Image.new("RGB", (543 + 560 * 4, 724), (255, 255, 255))
x = 0
for t in tiles:
    s.paste(t, (x, 0)); x += t.width
s.save(A + r"\detail.png")
