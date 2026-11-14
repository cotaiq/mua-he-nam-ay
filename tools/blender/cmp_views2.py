# Puts each turnaround tile next to the render of boy2 from that camera and an outline overlay
# (grey both, red model only, blue picture only); prints the IoU per view.
import numpy as np
from PIL import Image

VD = r"D:\game\artifacts\blender\views"
ORDER = ["front", "left_34", "left", "back", "right", "right_34"]
rows = []
for n in ORDER:
    tile = Image.open(VD + r"\%s.png" % n).convert("RGBA")
    ren = Image.open(VD + r"\render_%s.png" % n).convert("RGBA")
    a = np.array(tile)[..., 3] > 128
    b = np.array(ren)[..., 3] > 128
    iou = (a & b).sum() / max((a | b).sum(), 1)
    # head only (top 30% of the figure)
    ys = np.where(a.any(1))[0]
    cut = int(ys.min() + 0.3 * (ys.max() - ys.min()))
    ih = (a[:cut] & b[:cut]).sum() / max((a[:cut] | b[:cut]).sum(), 1)
    print("%-9s IoU all %.3f head %.3f" % (n, iou, ih))
    ov = np.zeros(a.shape + (3,), np.uint8) + 255
    ov[a & b] = (170, 170, 170); ov[b & ~a] = (230, 60, 60); ov[a & ~b] = (60, 90, 230)
    bg = Image.new("RGBA", tile.size, (215, 218, 222, 255))
    t2 = bg.copy(); t2.alpha_composite(tile)
    r2 = bg.copy(); r2.alpha_composite(ren)
    row = Image.new("RGB", (tile.width * 3, tile.height))
    row.paste(t2.convert("RGB"), (0, 0)); row.paste(r2.convert("RGB"), (tile.width, 0)); row.paste(Image.fromarray(ov), (tile.width * 2, 0))
    rows.append(row)
W = max(r.width for r in rows)
sheet = Image.new("RGB", (W * 2, sum(r.height for r in rows[:3])), (255, 255, 255))
y = 0
for i, r in enumerate(rows):
    sheet.paste(r, ((i // 3) * W, y if i < 3 else y - sum(rr.height for rr in rows[:3])))
    y += r.height
sheet.save(VD + r"\cmp_sheet.png")
sheet.resize((sheet.width // 2, sheet.height // 2)).save(VD + r"\cmp_sheet_small.png")
